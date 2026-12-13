local addonName, host = ...
host.Analytics = host.Analytics or {}
local ns = host.Analytics
_G.MerchantMasterAnalytics = ns
local function H()
    return host
end

local UI = { controls = {}, views = {}, tables = {}, auxTables = {}, _styledTables = {}, _actionButtons = {} }
ns.UI = UI
local function readable(value)
    if type(_G.issecretvalue) == "function" then
        local ok, secret = pcall(_G.issecretvalue, value)
        if not ok or secret then return false end
    end
    if type(value) == "table" and type(_G.issecrettable) == "function" then
        local ok, secret = pcall(_G.issecrettable, value)
        if not ok or secret then return false end
    end
    return true
end
local dateFn = _G.date or (os and os.date)
local APPLE_ASSET = "Interface\\AddOns\\" .. tostring(addonName or "MerchantMaster") .. "\\Assets\\apple\\"

local FALLBACK_PALETTES = (host._uiHelpers and host._uiHelpers.FALLBACK_PALETTES) or {
    dark = {
        mode = "dark",
        winBg = { 0.110, 0.110, 0.118, 1.0 },
        cardBg = { 0.173, 0.173, 0.180, 1.0 },
        cardAltBg = { 0.133, 0.133, 0.141, 1.0 },
        cardHover = { 1.0, 1.0, 1.0, 0.06 },
        pillTrack = { 1.0, 1.0, 1.0, 0.08 },
        pillThumb = { 1.0, 1.0, 1.0, 0.17 },
        navActiveBg = { 1.0, 1.0, 1.0, 0.13 },
        border = { 1.0, 1.0, 1.0, 0.14 },
        borderStrong = { 1.0, 1.0, 1.0, 0.24 },
        specular = { 1.0, 1.0, 1.0, 0.24 },
        separator = { 0.329, 0.329, 0.345, 0.55 },
        text = { 1.0, 1.0, 1.0, 1.0 },
        textSecondary = { 0.922, 0.922, 0.961, 0.62 },
        textMuted = { 0.596, 0.596, 0.616, 1.0 },
        accentBlue = { 0.000, 0.569, 1.000, 1.0 },
        accentGreen = { 0.188, 0.820, 0.345, 1.0 },
        accentOrange = { 1.000, 0.573, 0.188, 1.0 },
        accentRed = { 1.000, 0.271, 0.227, 1.0 },
        accentPurple = { 0.749, 0.353, 0.949, 1.0 },
        textBlue = { 0.361, 0.722, 1.000, 1.0 },
        gold = { 1.000, 0.820, 0.200, 1.0 },
        hexText = "ffffff",
        hexMuted = "98989d",
        hexGreen = "30d158",
        hexRed = "ff453a",
        hexOrange = "ff9230",
        hexBlue = "0091ff",
    },
    light = {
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
        specular = { 1.0, 1.0, 1.0, 0.80 },
        separator = { 0.235, 0.235, 0.263, 0.26 },
        text = { 0.0, 0.0, 0.0, 1.0 },
        textSecondary = { 0.235, 0.235, 0.263, 0.76 },
        textMuted = { 0.431, 0.431, 0.451, 1.0 },
        accentBlue = { 0.000, 0.533, 1.000, 1.0 },
        accentGreen = { 0.000, 0.478, 0.169, 1.0 },
        accentOrange = { 0.702, 0.290, 0.000, 1.0 },
        accentRed = { 0.839, 0.141, 0.161, 1.0 },
        accentPurple = { 0.686, 0.322, 0.871, 1.0 },
        textBlue = { 0.000, 0.384, 0.800, 1.0 },
        gold = { 0.740, 0.520, 0.040, 1.0 },
        hexText = "000000",
        hexMuted = "6e6e73",
        hexGreen = "007a2b",
        hexRed = "d62429",
        hexOrange = "b34a00",
        hexBlue = "0088ff",
    },
}

local function getPalette()
    local uih = host._uiHelpers
    if uih and uih.getPalette then
        local out, mode = uih.getPalette()
        UI._palCacheOut = out
        return out, mode
    end
    local h = H()
    local theme = h and h.Theme
    local mode = (theme and theme.GetMode and theme.GetMode()) or "dark"
    if mode ~= "light" then mode = "dark" end
    local pal = (theme and theme.GetActivePalette and theme.GetActivePalette()) or (theme and theme.PALETTES and theme.PALETTES[mode])
    local fb = FALLBACK_PALETTES[mode]
    if not pal then return fb, mode end
    local out = {}
    for k, v in pairs(pal) do out[k] = v end
    for k, v in pairs(fb) do if out[k] == nil then out[k] = v end end
    out.mode = mode
    return out, mode
end

local function assetPath(name)
    local uih = host._uiHelpers
    if uih and uih.assetPath then return uih.assetPath(name) end
    local h = H()
    local assets = h and h.Theme and h.Theme.ASSETS
    if assets and assets[name] then return assets[name] end
    return APPLE_ASSET .. name
end

local function applyFont(fs, size, weight, flags)
    local uih = host._uiHelpers
    if uih and uih.applyFont then uih.applyFont(fs, size, weight, flags); return end
    if type(fs) ~= "table" then return end
    local h = H()
    local theme = h and h.Theme
    if theme and theme.ApplyFont then theme.ApplyFont(fs, size, weight, flags); return end
    if fs.SetFont then
        local fonts = theme and theme.FONTS
        local fallbackFont = (fonts and fonts.fallback) or _G.STANDARD_TEXT_FONT or "Fonts\\ARIALN.TTF"
        fs:SetFont(fallbackFont, tonumber(size) or 12, flags or "")
    end
end

local function setFontSize(fs, size, weight)
    applyFont(fs, size, weight or "regular")
end

local function setTextColor(fs, col, fallbackA)
    local uih = host._uiHelpers
    if uih and uih.setTextColor then uih.setTextColor(fs, col, fallbackA); return end
    if fs and fs.SetTextColor and col then
        fs:SetTextColor(col[1], col[2], col[3], col[4] or fallbackA or 1)
    end
end

local function applySurface(frame, kind, fillCol, strokeCol)
    local h = H()
    local theme = h and h.Theme
    local sc = (type(strokeCol) == "table") and strokeCol or false
    if not frame._appleSurf then
        if theme and theme.NineApple then
            frame._appleSurf = theme.NineApple(frame, kind or "glass_r10", fillCol, sc, { noSpecular = true })
        elseif theme and theme.Card then
            local radius = kind == "glass_r16" and 16 or (kind == "glass_r12" and 12 or (kind == "glass_r8" and 8 or 10))
            frame._appleSurf = theme.Card(frame, frame, radius, sc or { 0, 0, 0, 0 }, fillCol)
        end
    end
    local surf = frame._appleSurf
    if surf then
        if surf.SetFill and fillCol then surf:SetFill(fillCol[1], fillCol[2], fillCol[3], fillCol[4] or 1) end
        if sc then
            if surf.SetBorder then surf:SetBorder(sc[1], sc[2], sc[3], sc[4] or 1) end
            if surf.SetColors then surf:SetColors(fillCol, sc) end
        else
            if surf.stroke and surf.stroke.SetShown then surf.stroke:SetShown(false) end
            if surf.border and surf.border.SetShown then surf.border:SetShown(false) end
        end
    end
end

local function groupThousands(n)
    local uih = host._uiHelpers
    if uih and uih.formatInt then return uih.formatInt(n) end
    local rounded = math.floor((tonumber(n) or 0) + 0.5)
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

local function formatMoneyApple(v, signed, sectionKey, marketDir)
    if not readable(v) then return "-" end
    local uih = host._uiHelpers
    if uih and uih.formatMoney then
        return uih.formatMoney(v, signed, sectionKey, marketDir)
    end
    local copper = tonumber(v)
    if not copper or copper ~= copper or copper == math.huge or copper == -math.huge then return "-" end
    local h = H()
    local sec = sectionKey or "overview_portfolio"
    if h and h.Theme and h.Theme.FormatMoneyFable then
        return h.Theme.FormatMoneyFable(copper, signed, { section = sec, marketDir = marketDir })
    elseif h and h.Theme and h.Theme.FormatMoneyParts then
        local parts = h.Theme.FormatMoneyParts(copper, signed, true, nil, sec, marketDir)
        if type(parts) == "table" and parts.text then return parts.text end
    end
    return tostring(math.floor(copper + 0.5))
end

local PERIODS = { { key = "today", label = "Today" }, { key = "3d", label = "3 Days" }, { key = "7d", label = "7 Days" }, { key = "14d", label = "14 Days" },
    { key = "30d", label = "30 Days" }, { key = "60d", label = "60 Days" }, { key = "90d", label = "90 Days" }, { key = "all", label = "All Time" } }
local TYPES = { { key = "all", label = "All Types" }, { key = "buys", label = "Buys" },
    { key = "sells", label = "Sells" }, { key = "auctions", label = "Auctions" },
    { key = "vendor", label = "Vendor" }, { key = "trade", label = "Trade" }, { key = "loot", label = "Loot & Gather" },
    { key = "craft", label = "Crafting" }, { key = "quests", label = "Quests & Writs" }, { key = "favor", label = "Favor" },
    { key = "TRAINER_FEE", label = "Trainer Fee" }, { key = "GUILD_DEPOSIT", label = "Guild Deposit" },
    { key = "GUILD_WITHDRAW", label = "Guild Withdraw" }, { key = "AH_BID", label = "AH Bid" },
    { key = "AH_OUTBID", label = "AH Outbid" } }
local MODES = { { key = "profit", label = "View: Best Profit", col = "profit" },
    { key = "sales", label = "View: Sales", col = "gross" },
    { key = "purchases", label = "View: Purchases", col = "spent" },
    { key = "turnaround", label = "View: High Turnaround", col = "daysToSell", asc = true },
    { key = "slowing", label = "View: Slowing Sales", col = "slowRatio", asc = true },
    { key = "relists", label = "View: Constant Relists", col = "relists" } }
local GROUP_BY_LABELS = { base = "Base", level = "Level", specific = "Specific" }
local INV_PRICE_LABELS = { market = "Market", vendor = "Vendor", basis = "Basis", avgSell = "Avg Sell" }
local PORTFOLIO_VIEWS = { { key = "breakdown", label = "View: Wealth Breakdown" },
    { key = "chars", label = "View: By Character" }, { key = "inventory", label = "View: Item Inventory" } }

local function db() return _G.MerchantMasterDB or {} end
local function ledger() return _G.MerchantMasterLedgerDB or {} end
local function app() return H() and H().app end
local function money(v, signed, sectionKey, marketDir) return formatMoneyApple(v, signed, sectionKey, marketDir) end
local function num(v)
    local n = tonumber(v)
    if not n or n ~= n or n == math.huge or n == -math.huge then return "0" end
    return groupThousands(math.floor(n + 0.5))
end
local function decimal(v)
    local n = tonumber(v)
    if not n or n ~= n or n == math.huge or n == -math.huge then return "-" end
    return string.format("%.2f", n)
end
local function percent(v)
    local n = tonumber(v)
    if not n or n ~= n or n == math.huge or n == -math.huge then return "-" end
    return string.format("%.1f%%", n * 100)
end
local function when(t) return t and dateFn and dateFn("%m/%d %H:%M", t) or "-" end

local function formatRelativeTime(t)
    t = tonumber(t)
    if not t or t <= 0 then return "-" end
    local now = (_G.time and _G.time()) or (os and os.time and os.time()) or t
    local diff = math.max(0, math.floor(now - t))
    if diff < 60 then
        return tostring(diff) .. " Sec"
    elseif diff < 3600 then
        local m = math.floor(diff / 60)
        local s = diff % 60
        return tostring(m) .. " Min " .. tostring(s) .. " Sec"
    elseif diff < 86400 then
        local h = math.floor(diff / 3600)
        local m = math.floor((diff % 3600) / 60)
        return tostring(h) .. " Hr " .. tostring(m) .. " Min"
    else
        local d = math.floor(diff / 86400)
        local h = math.floor((diff % 86400) / 3600)
        return tostring(d) .. (d == 1 and " Day " or " Days ") .. tostring(h) .. " Hr"
    end
end

local QUALITY_HEX_DARK = {
    [0] = "9d9d9d", [1] = "ffffff", [2] = "1eff00", [3] = "0070dd",
    [4] = "a335ee", [5] = "ff8000", [6] = "e6cc80", [7] = "00ccff",
}
local QUALITY_HEX_LIGHT = {
    [0] = "6e6e73", [1] = "000000", [2] = "007a2b", [3] = "005bb5",
    [4] = "7c22b8", [5] = "b34a00", [6] = "8a6d3b", [7] = "007799",
}

local function itemQualityHex(itemID, quality)
    local pal = getPalette()
    local q = readable(quality) and tonumber(quality) or nil
    local id = readable(itemID) and tonumber(itemID) or nil
    if q == nil and id and id > 0 then
        if _G.C_Item and _G.C_Item.GetItemQualityByID then
            local ok, v = pcall(_G.C_Item.GetItemQualityByID, id)
            if ok and readable(v) then q = tonumber(v) end
        end
        if q == nil and _G.GetItemInfo then
            local ok, _, _, iq = pcall(_G.GetItemInfo, id)
            if ok and readable(iq) then q = tonumber(iq) end
        end
    end
    if q == nil then return nil end
    local tbl = (pal.mode == "light") and QUALITY_HEX_LIGHT or QUALITY_HEX_DARK
    return tbl[q]
end

local function formatItemDisplay(itemID, name, icon, quality)
    local text = name or (itemID and ("Item " .. tostring(itemID))) or "-"
    local qHex = itemQualityHex(itemID, quality)
    if qHex and text ~= "-" and not tostring(text):find("|cff", 1, true) then
        text = "|cff" .. qHex .. tostring(text) .. "|r"
    end
    if icon then
        return "|T" .. tostring(icon) .. ":15:15:0:0:64:64:4:60:4:60|t " .. tostring(text)
    end
    return tostring(text)
end

local function item(row, field)
    local text = row[field or "name"] or row.itemName or (row.itemID and ("Item " .. row.itemID)) or "-"
    return formatItemDisplay(row.itemID, text, row.icon or row.itemIcon, row.quality)
end
local function mfield(key, signed, sectionKey)
    local sec = sectionKey or "table_analytics"
    return function(row) return money(row[key], signed, sec) end
end
local function pricefield(key, signed, sectionKey)
    local sec = sectionKey or "table_analytics"
    return function(row) return row[key] ~= nil and money(row[key], signed, sec) or "-" end
end
local function column(key, title, width, align, render, nonMoney, minWidth)
    local coin={profit=true,unit=true,total=true,avgBuy=true,avgSell=true,avgCost=true,gold=true,bags=true,bank=true,mail=true,gear=true,listed=true,
        unitValue=true,totalValue=true,grossCost=true,refunds=true,pendingRefund=true,netCost=true,costPerRep=true,investCost=true,realizedProfit=true,netPayback=true,perRep=true,
        curBasis=true,avgProfit=true,market=true,craftCost=true}
    local isCoin = (not nonMoney) and (coin[key] == true)
    local signedCoin = isCoin and (key == "profit" or key == "realizedProfit" or key == "avgProfit" or key == "netPayback") or nil
    local resolvedMinW = minWidth or (isCoin and math.max(90, width) or width)
    return { key = key, label = title, width = width, minWidth = resolvedMinW, align = isCoin and "RIGHT" or (align or "RIGHT"), money = isCoin or nil, moneySigned = signedCoin, currencySection = isCoin and "table_analytics" or nil, defaultAsc = false, render = render }
end
local function slowing(r)
    local pal = getPalette()
    return r.isSlowing and ("|cff" .. pal.hexOrange .. "Slow " .. decimal(r.slowRatio) .. "x|r")
        or ("|cff" .. pal.hexGreen .. "OK|r")
end

local function ledgerTypeBadge(r)
    local pal = getPalette()
    local lbl = r.typeLabel or (ns.Model and ns.Model.TYPE_LABELS and ns.Model.TYPE_LABELS[r.type]) or r.type or "-"
    if r.type == "DISENCHANT_BROKEN" then
        local purple = pal.hexPurple or (pal.mode == "light" and "7c22b8" or "b07cff")
        return "|cff" .. purple .. lbl .. "|r"
    elseif r.type == "DISENCHANT_RECEIVE" then
        return "|cff" .. pal.hexGreen .. "+ " .. lbl .. "|r"
    elseif r.type == "MAIL_ITEM" then
        if r.extra and r.extra.direction == "in" then
            return "|cff" .. pal.hexGreen .. "+ " .. lbl .. "|r"
        end
        return "|cff" .. pal.hexMuted .. "- " .. lbl .. "|r"
    end
    local t = r.total
    local isPos = (type(t) == "number" and t > 0) or r.type == "AH_SELL" or r.type == "VENDOR_SELL" or r.type == "COD_SELL" or r.type == "TRADE_SELL" or r.type == "LOOT" or r.type == "QUEST_MONEY" or r.type == "POUCH_MONEY" or r.type == "GUILD_WITHDRAW" or r.type == "AH_OUTBID"
    local isNeg = (type(t) == "number" and t < 0) or r.type == "AH_BUY" or r.type == "VENDOR_BUY" or r.type == "COD_BUY" or r.type == "TRADE_BUY" or r.type == "VENDOR_BUYBACK" or r.type == "AH_EXPIRE" or r.type == "AH_CANCEL" or r.type == "REPAIR" or r.type == "POSTAGE" or r.type == "TRAINER_FEE" or r.type == "GUILD_DEPOSIT" or r.type == "AH_BID"
    if isPos and (t == nil or t >= 0) then
        return "|cff" .. pal.hexGreen .. "+ " .. lbl .. "|r"
    elseif isNeg and (t == nil or t <= 0) then
        return "|cff" .. pal.hexRed .. "- " .. lbl .. "|r"
    end
    return "|cff" .. pal.hexMuted .. lbl .. "|r"
end

local function formatDeQty(q)
    local n = tonumber(q) or 0
    local r = math.floor(n + 0.5)
    if math.abs(n - r) < 1e-6 then return num(r) end
    return string.format("%.1f", n)
end

local function renderLedgerTotal(r)
    local pal = getPalette()
    if r.type == "DISENCHANT_BROKEN" then
        local cost = tonumber(r.cogs) or tonumber(r.extra and r.extra.deSrcCost) or 0
        return "|cff" .. pal.hexMuted .. "Cost|r " .. money(cost, false, "table_analytics")
    elseif r.type == "DISENCHANT_RECEIVE" then
        local basis = (r.extra and r.extra.allocBasis ~= nil) and tonumber(r.extra.allocBasis) or 0
        return "|cff" .. pal.hexMuted .. "Cost|r " .. money(basis, false, "table_analytics")
    elseif r.type == "MAIL_ITEM" then
        local mailCogs = tonumber(r.cogs) or 0
        if mailCogs > 0 then
            return "|cff" .. pal.hexMuted .. "Cost|r " .. money(mailCogs, false, "table_analytics")
        end
        return "|cff" .. pal.hexMuted .. "Custody|r"
    elseif r.type == "CRAFT" and r.extra and r.extra.serviceGroup and r.extra.serviceGroup ~= "" then
        return "|cff" .. pal.hexMuted .. "Cost|r " .. money(r.cogs or 0, false, "table_analytics")
    end
    return money(r.total, true, "table_analytics")
end

local function renderLedgerWhere(r)
    local w = r.where or ""
    local out = w ~= "" and w or "-"
    local deOrigin = r.extra and r.extra.deOrigin
    if type(deOrigin) == "table" and type(deOrigin.srcName) == "string" and deOrigin.srcName ~= "" then
        local pal = getPalette()
        local tag = "|cff" .. pal.hexMuted .. "via DE: " .. deOrigin.srcName .. "|r"
        out = (w ~= "" and (w .. " ") or "") .. tag
    end
    if r.extra and r.extra.serviceGroup and r.extra.serviceGroup ~= "" then
        local pal = getPalette()
        out = out .. " |cff" .. pal.hexBlue .. "[Service]|r"
    end
    return out
end

local TOP_COLS = {
    column("name", "Item", 250, "LEFT", item),
    column("profit", "Profit", 115, nil, mfield("profit", true)),
}
local LEDGER_COLS = {
    column("time", "Time Frame", 98, "LEFT", function(r) return formatRelativeTime(r.time) end),
    column("char", "Character", 96, "LEFT", function(r) return r.charShort or r.char or "-" end),
    column("type", "Type", 94, "LEFT", ledgerTypeBadge),
    column("where", "Where", 100, "LEFT", renderLedgerWhere),
    column("itemName", "Item", 184, "LEFT", function(r) return item(r, "itemName") end),
    column("qty", "Qty", 46),
    column("unit", "Per Item", 80, nil, mfield("unit")),
    column("total", "Total", 88, nil, renderLedgerTotal),
    column("counterparty", "Player", 108, "LEFT"),
}
local ITEM_COLS = {
    column("name", "Item", 180, "LEFT", item), column("profit", "Profit", 76, nil, mfield("profit", true)),
    column("bought", "Bought", 50), column("sold", "Sold", 45),
    column("avgBuy", "Avg Buy", 65, nil, pricefield("avgBuy")), column("avgSell", "Avg Sell", 65, nil, pricefield("avgSell")),
    column("profitPct", "Profit %", 60, nil, function(r) return percent(r.profitPct) end),
    column("saleRate", "Sale Rate", 66, nil, function(r) return percent(r.saleRate) end),
    column("expSinceSale", "Exp/Sale", 60), column("avgCost", "Avg Cost", 75, nil, function(r)
        local pal = getPalette()
        return money(r.avgCost or ((r.sold or 0) > 0 and (r.cogs or 0) / r.sold or 0), false, "table_analytics") .. (r.est and (" |cff" .. pal.hexOrange .. "(est.)|r") or "")
    end),
    column("slowRatio", "Slowing", 72, "CENTER", slowing), column("relists", "Relists", 55),
}
local function renderWealthLabel(r)
    local pal = getPalette()
    if r.isCategory then
        local mark = r.expanded and ("|cff" .. pal.hexBlue .. "[-]|r ") or ("|cff" .. pal.hexBlue .. "[+]|r ")
        local cnt = (r.itemCount or 0) > 0 and (" |cff" .. pal.hexMuted .. "(" .. r.itemCount .. ")|r") or (" |cff" .. pal.hexMuted .. "(empty)|r")
        return mark .. "|cff" .. pal.hexText .. (r.title or r.label or "-") .. "|r" .. cnt
    end
    local iconTxt = (r.icon or r.itemIcon) and ("|T" .. (r.icon or r.itemIcon) .. ":15:15:0:0:64:64:4:60:4:60|t ") or ""
    return "    " .. iconTxt .. (r.label or r.name or "-")
end
local WEALTH_COLS = {
    column("label", "Category / Item", 320, "LEFT", renderWealthLabel, nil, 200),
    column("owner", "Character", 150, "LEFT", function(r)
        local pal = getPalette()
        return r.owner or (r.isCategory and ("|cff" .. pal.hexMuted .. "Click to expand|r") or "-")
    end, nil, 110),
    column("basis", "Source / Basis", 156, "LEFT", function(r) return r.basis or "-" end, nil, 110),
    column("qty", "Qty", 74, "RIGHT", function(r) return r.qty ~= nil and num(r.qty) or "-" end, nil, 56),
    column("unit", "Unit Value", 140, "RIGHT", function(r) return r.unit ~= nil and money(r.unit, false, "overview_portfolio") or "-" end, nil, 100),
    column("total", "Total Value", 168, "RIGHT", mfield("total", false, "overview_portfolio"), nil, 116),
}
local PORTFOLIO_COLS = {
    column("char", "Character", 142, "LEFT", function(r) return r.charShort or r.char end),
    column("gold", "Gold", 98, nil, mfield("gold", false, "overview_portfolio")), column("bags", "Bags", 86, nil, mfield("bags", false, "overview_portfolio")),
    column("bank", "Bank", 86, nil, mfield("bank", false, "overview_portfolio")), column("mail", "Mail", 86, nil, mfield("mail", false, "overview_portfolio")),
    column("gear", "Gear", 86, nil, mfield("gear", false, "overview_portfolio")), column("listed", "Listed on AH", 102, nil, mfield("listed", false, "overview_portfolio")),
    column("total", "Total Wealth", 118, nil, mfield("total", false, "overview_portfolio")), column("lastDay", "Last Seen", 76, nil, function(r) return r.lastDay or "-" end),
}
local INVENTORY_COLS = {
    column("name", "Item", 220, "LEFT", item, nil, 140),
    column("bags", "Bags", 62, nil, nil, true, 46), column("bank", "Bank", 62, nil, nil, true, 46),
    column("mail", "Mail", 62, nil, nil, true, 46), column("inTransit", "Transit", 62, nil, nil, true, 46), column("ah", "AH", 62, nil, nil, true, 46),
    column("gear", "Gear", 62, nil, nil, true, 46), column("guild", "Guild", 62, nil, nil, true, 46), column("totalQty", "Total", 70, nil, nil, true, 52),
    column("unitValue", "Unit Value", 110, nil, mfield("unitValue"), nil, 90), column("totalValue", "Value", 120, nil, mfield("totalValue"), nil, 96),
}
local DETAIL_TX_COLS = {
    column("time", "Time", 98, "LEFT", function(r) return when(r.time) end),
    column("type", "Type", 82, "LEFT", ledgerTypeBadge),
    column("counterparty", "Buyer / Seller", 118, "LEFT"),
    column("qty", "Qty", 48), column("unit", "Unit", 80, nil, mfield("unit")),
    column("total", "Total", 88, nil, renderLedgerTotal), column("profit", "Profit", 82, nil, mfield("profit", true)),
}
local PUSH_COLS = {
    column("char", "Character", 136, "LEFT", function(r) return r.charShort or r.char end),
    column("startedAt", "Standing Push", 168, "LEFT", function(r)
        return tostring(r.fromStanding or "-") .. " -> " .. tostring(r.toStanding or "-") .. (r.active and " (active)" or "")
    end), column("writsDone", "Writs", 58), column("grossCost", "Gross Cost", 104, nil, mfield("grossCost")),
    column("refunds", "Quest + Pouch", 116, nil, function(r) return money((r.questCash or 0) + (r.pouchRefund or 0), false, "table_analytics") end),
    column("pendingRefund", "Pending Pouch", 104, nil, mfield("pendingRefund")), column("netCost", "Net Cost", 104, nil, mfield("netCost")),
    column("repGained", "Rep Gained", 84), column("costPerRep", "Net / Rep", 96, nil, mfield("costPerRep")),
}
local RECIPE_COLS = {
    column("recipeName", "Recipe", 214, "LEFT", function(r) return item(r, "recipeName") end, nil, 150),
    column("source", "Source", 96, "LEFT", nil, nil, 76), column("investCost", "Invest Cost", 108, nil, function(r)
        if (r.favorSpent or 0)>0 then return tostring(r.favorSpent).." Favor"..((r.copperSpent or 0)>0 and (" + "..money(r.copperSpent, false, "table_analytics")) or "") end
        return money(r.investCost, false, "table_analytics")
    end, nil, 90),
    column("outputName", "Crafted Output", 190, "LEFT", nil, nil, 130), column("unitsSold", "Sold", 60, nil, nil, nil, 48),
    column("realizedProfit", "Realized Profit", 112, nil, mfield("realizedProfit", true), nil, 92),
    column("netPayback", "Net Payback", 112, nil, mfield("netPayback", true), nil, 92),
    column("paidBackPct", "Status", 92, nil, function(r)
        local pal = getPalette()
        return r.isPaidBack and ("|cff" .. pal.hexGreen .. "Paid Back|r") or percent(r.paidBackPct)
    end, nil, 76),
}
local WRIT_COLS = {
    column("tierOrder", "Tier", 160, "LEFT", function(r) return r.tier end), column("writs", "Turn-Ins", 90),
    column("rep", "Total Rep / Favor", 140), column("grossCost", "Gross Spend", 140, nil, mfield("grossCost")),
    column("refunds", "Cash + Pouch Refunds", 160, nil, mfield("refunds")), column("netCost", "Net Cost", 140, nil, mfield("netCost")),
    column("perRep", "Avg Cost / Unit", 140, nil, mfield("perRep")),
}
UI.Columns = { an_overview = TOP_COLS, an_ledger = LEDGER_COLS, an_items = ITEM_COLS,
    an_portfolio = PORTFOLIO_COLS, an_wealth = WEALTH_COLS, an_pushes = PUSH_COLS, an_recipes = RECIPE_COLS, an_writs = WRIT_COLS }

function UI.Filters()
    local d, a = db(), app()
    local ledgerRoute = a and a.activeTab == "an_ledger"
    local itemsRoute = a and a.activeTab == "an_items"
    local routeProf = d.anProf
    local routeRarities = d.anRarities
    local routeRarity = d.anRarity
    local routeMinRarity = d.anMinRarity
    local routeGroup = d.anGroup
    if ledgerRoute then
        routeProf = nil
        routeRarities, routeRarity = nil, d.anLedgerMinRarity
        routeMinRarity, routeGroup = d.anLedgerMinRarity, d.anLedgerGroup
    end
    local preset = d.anLedgerPreset or "all"
    local types
    if preset == "sales" then types = { AH_SELL=true, VENDOR_SELL=true, COD_SELL=true, TRADE_SELL=true }
    elseif preset == "purchases" then types = { AH_BUY=true, VENDOR_BUY=true, VENDOR_BUYBACK=true, COD_BUY=true, TRADE_BUY=true }
    elseif preset == "craft" then types = { CRAFT=true, DESTROY=true, DISENCHANT_BROKEN=true, DISENCHANT_RECEIVE=true }
    elseif preset == "trade" then types = { TRADE_BUY=true, TRADE_SELL=true }
    elseif preset == "loot" then types = { LOOT=true, GATHER=true, MONEY_LOOT=true }
    elseif preset == "expired" then types = { AH_EXPIRE=true }
    elseif preset == "cancelled" then types = { AH_CANCEL=true }
    elseif preset == "expiredCancelled" then types = { AH_EXPIRE=true, AH_CANCEL=true }
    elseif preset == "services" then types = nil
    elseif preset == "other" then types = { OTHER_INCOME=true, OTHER_EXPENSE=true, REPAIR=true, POSTAGE=true,
        MONEY_TRANSFER=true, QUEST_MONEY=true, POUCH_MONEY=true, MONEY_LOOT=true,
        TRAINER_FEE=true, GUILD_DEPOSIT=true, GUILD_WITHDRAW=true, AH_BID=true, AH_OUTBID=true } end
    return { char = d.anChar or "all", period = d.anPeriod or "30d", type = d.anType or "all",
        zone = d.anZone or "all", search = a and a.ui.searchBox and a.ui.searchBox:GetText() or "",
        knownCostOnly = d.anKnownCostOnly == true, chars = d.anChars and next(d.anChars) and d.anChars or nil, faction = itemsRoute and d.anFaction or "all",
        source = itemsRoute and d.anSource or nil, groupBy = d.anGroupBy or "base", prof = routeProf, rarities = routeRarities,
        rarity = routeRarity, minRarity = routeMinRarity, group = routeGroup, page = d.anLedgerOffset or 0,
        limit = d.anLedgerLimit or 500, coalesce = d.anCoalesce == true, types=types, ledgerPreset=preset }
end

local function refresh()
    if app() and app().refresh then app().refresh() end
end

local function distinct(list, seen, value, display)
    if value and value ~= "" and not seen[value] then
        seen[value] = true; list[#list + 1] = { key = value, label = display or value }
    end
end

local function shortChar(c)
    return (ns.Model and ns.Model.CharShort and ns.Model.CharShort(c)) or c
end

local function charOptions()
    local list, seen = { { key = "all", label = "Char: All" } }, { all = true }
    local l = ledger(); local stats = l.stats or {}
    for char, info in pairs(db().chars or {}) do
        distinct(list, seen, char, "Char: " .. (type(info) == "table" and info.name or shortChar(char)))
    end
    for char in pairs(stats.chars or {}) do distinct(list, seen, char, "Char: " .. shortChar(char)) end
    for char in pairs(stats.firstLive or {}) do distinct(list, seen, char, "Char: " .. shortChar(char)) end
    for char in pairs(l.snaps or {}) do
        if type(char) == "string" and not char:match("^%d%d%d%d%-%d%d%-%d%d$") then distinct(list, seen, char, "Char: " .. shortChar(char)) end
    end
    table.sort(list, function(a, b) if a.key == "all" then return true elseif b.key == "all" then return false end return a.label < b.label end)
    return list
end

local function zoneOptions()
    local list, seen = { { key = "all", label = "All Zones" } }, { all = true }
    local l = ledger(); local stats = l.stats or {}
    for z in pairs(stats.zones or {}) do distinct(list, seen, z) end
    table.sort(list, function(a, b) if a.key == "all" then return true elseif b.key == "all" then return false end return a.label < b.label end)
    return list
end

local function selectedLabel(options, key, fallback)
    for _, option in ipairs(options) do if option.key == key then return option.label end end
    return fallback or key
end

function UI.ResetFilters()
    local d, a = db(), app()
    local tab = a and a.activeTab
    d.anChar, d.anPeriod, d.anChars = "all", "30d", nil
    if tab ~= "an_ledger" then d.anProf = nil end
    if a then
        a.resetSearchBox(a.ui.searchBox)
    end

    if tab == "an_overview" then
        d.anShowActivity, d.anKnownCostOnly = false, false
        d.anWealthSeries = { total = true, gold = true, items = true, listed = true }
        if UI.seriesMenu then UI.seriesMenu:Hide() end
    elseif tab == "an_ledger" then
        d.anType, d.anZone = "all", "all"
        d.anLedgerOffset, d.anLedgerLimit, d.anCoalesce, d.anLedgerPreset = 0, 500, false, "all"
        d.anLedgerGroup, d.anLedgerMinRarity = nil, nil
        UI._ledgerScope = nil
        local view = UI.views.an_ledger
        if view then
            if view.preset then view.preset:SetText("Preset: All") end
            if view.prof then view.prof:SetText("Prof") end
            if view.rarity then view.rarity:SetText("Rarity") end
        end
    elseif tab == "an_items" then
        for _, key in ipairs({ "anSource", "anRarities", "anRarity", "anMinRarity", "anGroup" }) do d[key] = nil end
        d.anFaction, d.anGroupBy, d.anKnownCostOnly, d.anItemMode = "all", "base", false, "profit"
        if UI.detailKey then UI.detailKey = nil end
        local view = UI.views.an_items
        if view and view.detail then view.detail:Hide() end
        if a then
            a.sortState.an_items = { col = "profit", asc = false }
            d.sort = d.sort or {}
            d.sort.an_items = { col = "profit", asc = false }
        end
        if view then
            if view.group then view.group:SetText("Group: " .. (GROUP_BY_LABELS.base or "Base")) end
            if view.source then view.source:SetText("Source: All") end
            if view.faction then view.faction:SetText("Faction: All") end
        end
    elseif tab == "an_portfolio" then
        d.anPortfolioView, d.anInvPriceSource, d.anInvIncludeGuild = "breakdown", "market", false
        local view = UI.views.an_portfolio
        if view then
            if view.inventorySearch then
                view.inventorySearch._mmSuppressSearch = true
                view.inventorySearch._searchSeq = (view.inventorySearch._searchSeq or 0) + 1
                a.resetSearchBox(view.inventorySearch)
                view.inventorySearch._mmSuppressSearch = nil
            end
            if view.inventoryPrice then view.inventoryPrice:SetText("Price: " .. (INV_PRICE_LABELS.market or "Market")) end
            if view.inventoryGuild then view.inventoryGuild:SetText("Guild: Off") end
        end
    end

    if UI.choiceMenu then UI.choiceMenu:Hide() end
    if UI._charPickerMenu then UI._charPickerMenu:Hide() end
    local h = H()
    if h and h.Theme and h.Theme.CloseDropDown then h.Theme.CloseDropDown() end
    if UI.charBtn then UI.GetSidebarControls(a and a.activeTab) end
    return refresh()
end

local function createControls()
    local hostUI = app().ui
    local function drop(name, options, field, initial, tip, onSet)
        local button = hostUI.makeSidebarDrop(options, function() return db()[field] or initial end,
            function(k) db()[field] = k; if onSet then onSet(k) end end,
            function() db()[field] = initial; if onSet then onSet(initial) end end, tip, "Right-click to reset.")
        UI[name] = button; UI.controls[#UI.controls + 1] = button
    end
    drop("charBtn", charOptions, "anChar", "all", "Character", function()
        db().anChars = nil
    end)
    drop("periodBtn", PERIODS, "anPeriod", "30d", "Period")
    drop("typeBtn", TYPES, "anType", "all", "Transaction Type", function(k)
        if k ~= "all" then db().anLedgerPreset = "all"; db().anLedgerOffset = 0 end
    end)
    drop("zoneBtn", zoneOptions, "anZone", "all", "Zone")
    drop("portfolioViewBtn", PORTFOLIO_VIEWS, "anPortfolioView", "breakdown", "Portfolio View")
    UI.itemModeBtn = hostUI.makeSidebarDrop(MODES, function() return db().anItemMode or "profit" end, function(k)
        db().anItemMode = k
        for _, mode in ipairs(MODES) do
            if mode.key == k then
                app().sortState.an_items = { col = mode.col, asc = mode.asc == true }
                db().sort = db().sort or {}; db().sort.an_items = { col = mode.col, asc = mode.asc == true }
            end
        end
    end, function()
        db().anItemMode = "profit"
        app().sortState.an_items = { col = "profit", asc = false }
        db().sort = db().sort or {}
        db().sort.an_items = { col = "profit", asc = false }
    end,
        "Item View", "Choose a ranking or show slowing sales and repeated relists.")
    UI.knownCostCheck = hostUI.makeSidebarCheck("Known Cost Only", function(self)
        db().anKnownCostOnly = self:GetChecked() == true; refresh()
    end, "Known Cost Only", "Exclude estimated or missing cost basis from performance totals.")
    UI.controls[#UI.controls + 1] = UI.itemModeBtn
    UI.controls[#UI.controls + 1] = UI.knownCostCheck
    UI.resetFiltersBtn = hostUI.makeSidebarBtn("Reset Filters", false, UI.ResetFilters)
    UI.controls[#UI.controls + 1] = UI.resetFiltersBtn
end

function UI.GetSidebarControls(tab)
    if not UI.charBtn then return {} end
    UI.charBtn:SetText(db().anChar and db().anChar ~= "all" and ("Char: " .. shortChar(db().anChar)) or "Char: All")
    UI.periodBtn:SetText(selectedLabel(PERIODS, db().anPeriod or "30d"))
    UI.typeBtn:SetText(selectedLabel(TYPES, db().anType or "all"))
    UI.zoneBtn:SetText(db().anZone and db().anZone ~= "all" and db().anZone or "All Zones")
    UI.itemModeBtn:SetText(selectedLabel(MODES, db().anItemMode or "profit"))
    if UI.portfolioViewBtn then UI.portfolioViewBtn:SetText(selectedLabel(PORTFOLIO_VIEWS, db().anPortfolioView or "breakdown")) end
    UI.knownCostCheck:SetChecked(db().anKnownCostOnly == true)
    local controls = { UI.charBtn, UI.periodBtn }
    if tab == "an_ledger" then
        controls[#controls + 1] = UI.typeBtn; controls[#controls + 1] = UI.zoneBtn
    elseif tab == "an_items" then
        controls[#controls + 1] = UI.itemModeBtn; controls[#controls + 1] = UI.knownCostCheck
    elseif tab == "an_portfolio" and UI.portfolioViewBtn then
        controls[#controls + 1] = UI.portfolioViewBtn
    elseif tab == "an_overview" then controls[#controls + 1] = UI.knownCostCheck end
    controls[#controls + 1] = UI.resetFiltersBtn
    return controls
end

function UI.SendToShopping(row)
    local h = H(); local a = h and h.app
    if not row or not a or not a.setActiveShoppingList then return false end
    local qty = math.max(1, tonumber(row.bought) or 1)
    if a.addUnifiedShoppingItem then
        a.addUnifiedShoppingItem({
            key = "acct:" .. tostring(row.itemID or row.id or row.name or 1),
            itemID = row.itemID or row.id,
            name = row.name or row.itemName,
            qty = qty,
            sourceLabel = "Accounting Restock",
        }, true)
    end
    a.setActiveShoppingList({ { itemID = row.itemID or row.id, name = row.name or row.itemName,
        qty = qty, buyQty = qty, lineCost = row.avgBuy or 0, role = "Accounting Restock", isVendor = false } },
        "Accounting restock suggestion", "MM Accounting")
    if a.toggleShoppingWindow then a.toggleShoppingWindow(true) end
    return true
end

function UI._sanitizeWowText(value, maxLen)
    local s = tostring(value or "")
    s = s:gsub("[%z\1-\31\127]", " ")
    s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    s = s:gsub("|T.-|t", ""):gsub("|A.-|a", "")
    s = s:gsub("|H.-|h(.-)|h", "%1")
    s = s:gsub("|", "||")
    if maxLen and #s > maxLen then
        s = s:sub(1, maxLen)
    end
    return s
end

local function tooltip(owner, row)
    if not GameTooltip or not row then return end
    local isCharRow = (row.charShort ~= nil and row.gold ~= nil and not row.catKey and not row.isCategory and not row.time)
    local title = (isCharRow and row.charShort) or row.title or row.itemName or row.name or row.recipeName or row.label
    if not title or title == "" or title == "-" then return end
    title = UI._sanitizeWowText(title, 200)
    if title == "" then return end
    local pal = getPalette()
    local extra = row.extra or {}
    local h = H()
    local liftTip = h and h.Theme and h.Theme.LiftTooltip
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine(title, pal.accentBlue[1], pal.accentBlue[2], pal.accentBlue[3])
    if isCharRow then
        GameTooltip:AddDoubleLine("Total Wealth", money(row.total or 0))
        GameTooltip:AddDoubleLine("Liquid Gold", money(row.gold or 0))
        if (tonumber(row.soldPendingGold) or 0) > 0 then
            GameTooltip:AddDoubleLine("AH Sold (1h Mail)", money(row.soldPendingGold))
        end
        if (tonumber(row.ahMailGold) or 0) > 0 then
            GameTooltip:AddDoubleLine("AH Sales in Mail", money(row.ahMailGold))
        end
        GameTooltip:AddDoubleLine("Mail Value", money(row.mail or 0))
        GameTooltip:AddDoubleLine("Listed on AH", money(row.listed or 0))
        if row.mailPaginated then
            GameTooltip:AddLine(string.format("Mailbox overflow (%d/%d shown). Collect mail to reveal hidden items.",
                tonumber(row.mailVisible) or 0, tonumber(row.mailTotal) or 0), 0.96, 0.80, 0.33, true)
        elseif row.hasUnreadHint then
            GameTooltip:AddLine("Unread mail pending: open mailbox to settle cleared AH listings.", 0.72, 0.86, 1, true)
        end
        if liftTip then liftTip(GameTooltip) end
        GameTooltip:Show()
        return
    end
    if row.isCategory then
        GameTooltip:AddDoubleLine("Category Total", money(row.total or 0))
        if row.catKey == "listed" and (row.rawAskTotal or 0) > 0 and row.rawAskTotal ~= (row.total or 0) then
            GameTooltip:AddDoubleLine("Your Listed Ask", money(row.rawAskTotal))
            GameTooltip:AddLine("Valued at conservative market price so inflated listings do not skew wealth.", 0.96, 0.80, 0.33, true)
        elseif row.catKey == "mail" then
            if type(row.mailOverflow) == "table" and #row.mailOverflow > 0 then
                for _, ov in ipairs(row.mailOverflow) do
                    GameTooltip:AddLine(string.format("Mailbox overflow (%d/%d shown) on %s. Collect mail to reveal hidden items.",
                        tonumber(ov.visible) or 0, tonumber(ov.total) or 0, UI._sanitizeWowText(ov.charShort or ov.char or "", 80)), 0.96, 0.80, 0.33, true)
                end
            end
            if type(row.mailUnreadHints) == "table" and #row.mailUnreadHints > 0 then
                for _, uh in ipairs(row.mailUnreadHints) do
                    GameTooltip:AddLine(string.format("Unread mail on %s: open mailbox to settle cleared AH listings.",
                        UI._sanitizeWowText(uh.charShort or uh.char or "", 80)), 0.72, 0.86, 1, true)
                end
            end
        end
        GameTooltip:AddDoubleLine("Entries", num(row.itemCount or 0))
        if row.sharePct ~= nil then GameTooltip:AddDoubleLine("Portfolio Share", percent(row.sharePct)) end
        GameTooltip:AddLine(row.expanded and "Click to collapse this category." or "Click to expand individual items.", 0.72, 0.86, 1)
        if liftTip then liftTip(GameTooltip) end
        GameTooltip:Show()
        return
    end
    if row.catKey or row.isGoldRow or row.basis then
        if row.owner then GameTooltip:AddDoubleLine("Character", UI._sanitizeWowText(row.owner, 80)) end
        if row.basis then GameTooltip:AddDoubleLine("Valuation Basis", UI._sanitizeWowText(row.basis, 80)) end
        if row.qty ~= nil then GameTooltip:AddDoubleLine("Quantity", num(row.qty)) end
        if row.unit ~= nil then
            GameTooltip:AddDoubleLine(row.catKey == "listed" and "Est. Unit Value" or "Unit Value", money(row.unit))
        end
        GameTooltip:AddDoubleLine(row.catKey == "listed" and "Est. Total Value" or "Total Value", money(row.total or 0))
        if row.catKey == "listed" then
            if (row.buyoutQty or 0) > 0 then
                GameTooltip:AddDoubleLine("Your Listed Ask", money(row.listedUnit or 0))
                if row.listedTotal ~= nil and row.listedTotal ~= row.total then
                    GameTooltip:AddDoubleLine("Total Listed Ask", money(row.listedTotal))
                end
            elseif row.listedUnit ~= nil then
                GameTooltip:AddDoubleLine("Your Listed Ask", "Bid only")
            end
            if row.basis == "Market (Capped)" then
                GameTooltip:AddLine("Spot AH price was capped to historical market value to ignore price spikes.", 0.96, 0.80, 0.33, true)
            elseif row.basis == "Vendor (Self-Listed)" or row.basis == "Self-Listed" then
                GameTooltip:AddLine("Only your own listing was seen with no market history; excluded to avoid self-inflated wealth.", 0.96, 0.80, 0.33, true)
            elseif row.basis == "Vendor (No Mkt)" or row.basis == "Unpriced (No Mkt)" then
                GameTooltip:AddLine("No AH market data yet; listed ask is not counted as wealth. Scan AH to price.", 0.96, 0.80, 0.33, true)
            elseif (row.listedTotal or 0) > (row.total or 0) then
                GameTooltip:AddLine("Valued at conservative market price instead of your higher ask.", 0.96, 0.80, 0.33, true)
            end
        end
        if row.bound then GameTooltip:AddLine("Soulbound item: strictly valued at vendor sell price.", 1, 0.80, 0.33) end
        if row.itemID then GameTooltip:AddLine("Click for Deep Analysis. Shift-click to search AH.", 0.72, 0.86, 1) end
        if liftTip then liftTip(GameTooltip) end
        GameTooltip:Show()
        return
    end
    if row.time then GameTooltip:AddLine(when(row.time) .. "  " .. (row.typeLabel or row.type or "")) end
    if row.type == "DISENCHANT_BROKEN" then
        GameTooltip:AddDoubleLine("Transferred Cost", money(row.cogs or extra.deSrcCost or 0, false))
        GameTooltip:AddDoubleLine("Realized Profit", money(0, true))
    elseif row.type == "DISENCHANT_RECEIVE" then
        GameTooltip:AddDoubleLine("Carried-Over Cost", money(extra.allocBasis or 0, false))
        if extra.srcName and extra.srcName ~= "" then
            GameTooltip:AddDoubleLine("Disenchanted From", UI._sanitizeWowText(extra.srcName, 160))
        end
        GameTooltip:AddDoubleLine("Realized Profit", money(0, true))
    else
        for _, field in ipairs({ { "total", "Cash Flow" }, { "gross", "Gross" }, { "fee", "AH Fee" },
            { "deposit", "Deposit" }, { "depositReturned", "Returned Deposit" }, { "cogs", "COGS" }, { "depLost", "Deposits Lost" }, { "profit", "Realized Profit" } }) do
            local v = row[field[1]]
            if v == nil then v = extra[field[1]] end
            if v ~= nil then GameTooltip:AddDoubleLine(field[2], money(v, true)) end
        end
    end
    if type(extra.deOrigin) == "table" and extra.deOrigin.srcName and extra.deOrigin.srcName ~= "" then
        GameTooltip:AddDoubleLine("Origin", "via DE: " .. UI._sanitizeWowText(extra.deOrigin.srcName, 160))
        if type(extra.deOrigins) == "table" and #extra.deOrigins > 1 then
            for i, orig in ipairs(extra.deOrigins) do
                if i > 4 then break end
                GameTooltip:AddDoubleLine("  " .. UI._sanitizeWowText(orig.srcName or ("Item #" .. tostring(orig.srcItemID or 0)), 140) .. " x" .. formatDeQty(orig.qty),
                    "Cost " .. money(orig.srcCost or 0, false))
            end
        end
    end
    if (tonumber(row.deBrokenQty) or 0) > 0 or (tonumber(row.deIndirectProfit) or 0) ~= 0 then
        GameTooltip:AddDoubleLine("Indirect via DE", money(row.deIndirectProfit or 0, true))
        GameTooltip:AddDoubleLine("DE'd / Sold Mats", num(row.deBrokenQty or 0) .. "x / " .. formatDeQty(row.deSoldMatsQty or 0) .. "x")
        if type(row.deSoldOutputs) == "table" then
            for i, out in ipairs(row.deSoldOutputs) do
                if i > 3 then break end
                GameTooltip:AddDoubleLine("  " .. UI._sanitizeWowText(out.name or ("Item #" .. tostring(out.itemID or 0)), 140) .. " x" .. formatDeQty(out.qty),
                    money(out.profit or 0, true))
            end
        end
        GameTooltip:AddLine("Already counted on sold mat (not double-counted).", 0.70, 0.70, 0.70)
    end
    if row.reprices ~= nil then GameTooltip:AddDoubleLine("Repriced Units", num(row.reprices)) end
    if row.relists ~= nil then GameTooltip:AddDoubleLine("Relisted Units", num(row.relists)) end
    if row.est or extra.est then GameTooltip:AddLine("(est.) Estimated COGS", 1, 0.80, 0.33) end
    if row.unconfirmed or extra.unconfirmed then GameTooltip:AddLine("Unconfirmed money change", 1, 0.60, 0.33) end
    if row.tsm or extra.tsm or extra.source == "tsm" then GameTooltip:AddLine("TSM history import", 0.70, 0.70, 0.70) end
    if row.where then GameTooltip:AddLine(UI._sanitizeWowText(row.where, 200)) end
    if liftTip then liftTip(GameTooltip) end
    GameTooltip:Show()
end

function UI.OpenItemRow(r, tabKey, button)
    if not r or not r.itemID then return false end
    if tabKey=="an_items" then UI.selectedItem=r end
    if button=="RightButton" and tabKey=="an_ledger" and IsShiftKeyDown and IsShiftKeyDown() then
        UI.ShowCorrection(r); return true
    end
    if tabKey=="an_ledger" and _G.MerchantMasterAPI and _G.MerchantMasterAPI.SetTab then
        _G.MerchantMasterAPI.SetTab("an_items")
    end
    local extra=r.extra or {}
    local variant=r.variant or extra.variant or r.itemString or extra.itemString
    local level=r.itemLevel or extra.itemLevel or extra.level
    local detailKey=(variant or level) and {itemID=r.itemID,variant=variant,itemLevel=level,itemString=r.itemString or extra.itemString} or r.itemID
    UI.ShowItemDetail(detailKey)
    return true
end

local function hideInsetTemplates(inset)
    if not inset or inset._appleHidden then return end
    inset._appleHidden = true
    for _, r in ipairs(inset.GetRegions and { inset:GetRegions() } or {}) do
        if r.GetObjectType and r:GetObjectType() == "Texture" and r.SetAlpha then r:SetAlpha(0) end
    end
    for _, k in ipairs({ "NineSlice", "Bg", "TopLeftCorner", "TopRightCorner", "BotLeftCorner", "BotRightCorner",
        "TopBorder", "BottomBorder", "LeftBorder", "RightBorder", "InsetBorderTop", "InsetBorderBottom",
        "InsetBorderLeft", "InsetBorderRight", "InsetBorderTopLeft", "InsetBorderTopRight",
        "InsetBorderBottomLeft", "InsetBorderBottomRight" }) do
        if type(inset[k]) == "table" and inset[k].SetAlpha then inset[k]:SetAlpha(0) end
    end
end

local styleActionButton

local function syncTableChromeVisibility(tbl)
    if not tbl then return end
    local h = H()
    local isCustom = (h and h.Theme and h.Theme.IsCustomSkin and h.Theme.IsCustomSkin()) == true
    local visible = not tbl._hiddenByParent
    local showOrnate = visible and (not tbl._transparentChrome) and isCustom
    if tbl.wellBgFrame and tbl.wellBgFrame.SetShown then
        tbl.wellBgFrame:SetShown(showOrnate)
    end
    if tbl.skinFrame and tbl.skinFrame.SetShown then
        tbl.skinFrame:SetShown(showOrnate)
    end
    if tbl.headerBar and tbl.headerBar.SetFrameLevel then
        local p = tbl.analyticsParent or (tbl.headerBar.GetParent and tbl.headerBar:GetParent())
        local base = (p and p.GetFrameLevel and p:GetFrameLevel()) or 0
        local wellLvl = (tbl.wellBgFrame and tbl.wellBgFrame.GetFrameLevel and tbl.wellBgFrame:GetFrameLevel()) or base
        local targetLvl = math.max(base + 2, wellLvl + 2)
        tbl.headerBar:SetFrameLevel(targetLvl)
        if tbl.inset and tbl.inset.SetFrameLevel then
            tbl.inset:SetFrameLevel(math.max(base + 2, wellLvl + 1))
        end
    end
end

local function styleTableChrome(tbl, pal)
    if tbl.headerBar then
        if not tbl._transparentChrome then
            applySurface(tbl.headerBar, "glass_r8", pal.cardBg, false)
        end
        if not tbl.headerBar._appleLine then
            local line = tbl.headerBar:CreateTexture(nil, "BORDER")
            line:SetPoint("BOTTOMLEFT", 0, 0)
            line:SetPoint("BOTTOMRIGHT", 0, 0)
            line:SetHeight(1)
            tbl.headerBar._appleLine = line
        end
        tbl.headerBar._appleLine:SetColorTexture(pal.separator[1], pal.separator[2], pal.separator[3], (pal.separator[4] or 0.45) * 0.65)
    end
    if tbl.inset then
        local inset = tbl.inset
        hideInsetTemplates(inset)
        if not tbl._transparentChrome then
            applySurface(inset, "glass_r10", pal.cardBg, false)
        end
    end
    syncTableChromeVisibility(tbl)
    if tbl.emptyState then
        if tbl.emptyState.msgFs then setTextColor(tbl.emptyState.msgFs, pal.textMuted) end
        if tbl.emptyState.resetBtn then styleActionButton(tbl.emptyState.resetBtn, pal) end
    end
end

local function setTableEmptyState(tbl, msg, showResetBtn)
    if not tbl or not tbl.inset then return end
    local show = (type(msg) == "string" and msg ~= "") and (not tbl._hiddenByParent)
    if not show then
        if tbl.emptyState and tbl.emptyState.Hide then tbl.emptyState:Hide() end
        return
    end
    local pal = getPalette()
    if not tbl.emptyState then
        local overlay = CreateFrame("Frame", nil, tbl.inset)
        overlay:SetAllPoints(tbl.inset)
        if tbl.inset.GetFrameLevel and overlay.SetFrameLevel then
            overlay:SetFrameLevel(tbl.inset:GetFrameLevel() + 4)
        end
        local fs = overlay:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("CENTER", overlay, "CENTER", 0, 8)
        fs:SetWidth(420)
        fs:SetJustifyH("CENTER")
        fs:SetWordWrap(true)
        applyFont(fs, 12, "regular")
        setTextColor(fs, pal.textMuted)
        overlay.msgFs = fs
        tbl.emptyState = overlay
    end
    local ov = tbl.emptyState
    if tbl.inset.GetWidth then
        local iw = tbl.inset:GetWidth() or 0
        if iw > 60 then ov.msgFs:SetWidth(math.min(440, iw - 32)) end
    end
    ov.msgFs:SetText(msg)
    setTextColor(ov.msgFs, pal.textMuted)
    if showResetBtn then
        if not ov.resetBtn then
            local btn = CreateFrame("Button", nil, ov, "UIPanelButtonTemplate")
            btn:SetSize(108, 24)
            btn:SetPoint("TOP", ov.msgFs, "BOTTOM", 0, -10)
            btn:SetText("Reset Filters")
            btn:SetScript("OnClick", function() UI.ResetFilters() end)
            UI._actionButtons[#UI._actionButtons + 1] = btn
            ov.resetBtn = btn
        end
        if styleActionButton then styleActionButton(ov.resetBtn, pal) end
        ov.resetBtn:Show()
        ov.msgFs:ClearAllPoints()
        ov.msgFs:SetPoint("CENTER", ov, "CENTER", 0, 14)
    else
        if ov.resetBtn then ov.resetBtn:Hide() end
        ov.msgFs:ClearAllPoints()
        ov.msgFs:SetPoint("CENTER", ov, "CENTER", 0, 0)
    end
    ov:Show()
end

local function resolveOverviewIcon(data)
    if data.icon or data.itemIcon then return data.icon or data.itemIcon end
    local h = H()
    if h and h.ItemIcon and data.itemID then
        local ok, ic = pcall(h.ItemIcon, data.itemID)
        if ok and ic then return ic end
    end
    return assetPath("icon_flask")
end

local function styleRow(row, data, tableUI, pal)
    local isOverview = (tableUI and tableUI.tabKey == "an_overview")
    if not row._appleRowInit then
        row._appleRowInit = true
        local div = row:CreateTexture(nil, "BORDER")
        if isOverview then
            div:SetPoint("BOTTOMLEFT", 54, 0)
            div:SetPoint("BOTTOMRIGHT", 0, 0)
        else
            div:SetPoint("BOTTOMLEFT", 16, 0)
            div:SetPoint("BOTTOMRIGHT", -16, 0)
        end
        div:SetHeight(1)
        row.divider = div
        if isOverview then
            local gbg = row:CreateTexture(nil, "BACKGROUND", nil, 1)
            gbg:SetSize(20, 20)
            gbg:SetPoint("LEFT", row, "LEFT", 14, 0)
            gbg:SetTexture(assetPath("circle_fill"))
            row.glyphBg = gbg
            local gic = row:CreateTexture(nil, "ARTWORK")
            gic:SetSize(15, 15)
            gic:SetPoint("CENTER", gbg, "CENTER", 0, 0)
            if gic.SetTexCoord then gic:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
            row.glyphIcon = gic
        end
    end
    row.divider:SetColorTexture(pal.separator[1], pal.separator[2], pal.separator[3], (pal.separator[4] or 0.4) * 0.55)
    if row.glyphBg and row.glyphIcon then
        local alpha = (pal.mode == "light") and 0.12 or 0.24
        row.glyphBg:SetVertexColor(0.463, 0.463, 0.502, alpha)
        row.glyphIcon:SetTexture(resolveOverviewIcon(data))
    end
    if row.stripe then
        if data.isCategory then
            row.stripe:SetColorTexture(pal.accentBlue[1], pal.accentBlue[2], pal.accentBlue[3], 0.10)
        else
            row.stripe:SetColorTexture(0, 0, 0, 0)
        end
    end
    for _, cell in ipairs(row.cells or {}) do
        setTextColor(cell, pal.text)
    end
end

local TOOLTIP_COLUMNS = {
    an_overview = "name",
    an_ledger = "itemName",
    an_items = "name",
    an_wealth = { label = true, basis = true, unit = true, total = true },
    an_portfolio = { char = true, mail = true, total = true },
    an_inventory_matrix = "name",
    an_recipes = "recipeName",
}

local function createTable(parent, y, key, cols, bottom, auxiliary, transparentChrome)
    -- Layout mutates widths; keep the catalog's default widths for future rebuilds.
    local copies={}; for i,col in ipairs(cols) do local c={}; for k,v in pairs(col) do c[k]=v end; copies[i]=c end; cols=copies
    local tooltipColumn = TOOLTIP_COLUMNS[key]
    local isHistory = key == "an_item_history"
    if not app().sortState[key] then
        if key == "an_overview" then
            app().sortState[key] = { col = "profit", asc = false }
        elseif key == "an_wealth" then
            app().sortState[key] = { col = "total", asc = false }
        else
            app().sortState[key] = { col = cols[1].key, asc = true }
        end
    end
    local tbl = app().ui.createSortableTable(parent, y, key, cols, function(row, data, tableUI)
        local pal = getPalette()
        if not row.cells then
            app().ui.applyRowHighlight(row)
            row.cells = {}
            for i, col in ipairs(cols) do
                local hasTooltip = (type(tooltipColumn) == "table" and tooltipColumn[col.key] == true) or (col.key == tooltipColumn)
                if hasTooltip or (isHistory and i == 1) then
                    local cell = CreateFrame("Button", nil, row)
                    cell:SetPoint("LEFT", tableUI.colX[i], 0)
                    cell:SetSize(col.width, app().ui.ROW_H or 22)
                    local fs = cell:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                    local textInset = (key == "an_overview" and i == 1) and 40 or 0
                    fs:SetPoint("LEFT", cell, "LEFT", textInset, 0)
                    fs:SetPoint("RIGHT", cell, "RIGHT", 0, 0)
                    fs:SetHeight(app().ui.ROW_H or 22)
                    fs:SetJustifyH(col.align); fs:SetWordWrap(false)
                    applyFont(fs, 12, "regular")
                    cell.fs = fs
                    function cell:SetText(t) self.fs:SetText(t) end
                    function cell:GetText() return self.fs:GetText() end
                    function cell:SetTextColor(...) return self.fs:SetTextColor(...) end
                    function cell:SetFont(...) return self.fs:SetFont(...) end
                    function cell:GetFont() return self.fs:GetFont() end
                    function cell:SetJustifyH(...) return self.fs:SetJustifyH(...) end
                    function cell:SetWordWrap(...) return self.fs:SetWordWrap(...) end
                    cell:RegisterForClicks("LeftButtonUp", "RightButtonUp")
                    if hasTooltip then
                        cell:SetScript("OnEnter", function(self)
                            tooltip(self, self:GetParent().data)
                        end)
                        cell:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
                    end
                    cell:SetScript("OnClick", function(self, button)
                        local parent = self:GetParent()
                        local onClick = parent and parent:GetScript("OnClick")
                        if onClick then onClick(parent, button) end
                    end)
                    row.cells[i] = cell
                else
                    local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                    fs:SetPoint("LEFT", tableUI.colX[i], 0)
                    fs:SetSize(col.width, app().ui.ROW_H or 22)
                    fs:SetJustifyH(col.align); fs:SetWordWrap(false)
                    applyFont(fs, 12, "regular")
                    row.cells[i] = fs
                end
            end
            if row.RegisterForClicks then row:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
            row:SetScript("OnClick", function(self, button)
                local r = self.data
                if r and r.isCategory and r.catKey then
                    UI.expandedWealth = UI.expandedWealth or { bags = true }
                    UI.expandedWealth[r.catKey] = not UI.expandedWealth[r.catKey]
                    refresh()
                elseif r and isHistory then
                    if button == "RightButton" and IsShiftKeyDown and IsShiftKeyDown() then UI.ShowCorrection(r) end
                elseif r and button == "RightButton" and tableUI.tabKey == "an_ledger" and IsShiftKeyDown and IsShiftKeyDown() then
                    UI.ShowCorrection(r)
                elseif r and r.itemID and button == "RightButton" then
                    local a = app()
                    if a and type(a.openDeepAnalysis) == "function" then
                        local subTabMap = {
                            an_wealth = "an_portfolio",
                            an_inventory_matrix = "an_portfolio",
                            an_recipes = "an_invest",
                            an_pushes = "an_invest",
                        }
                        local rawTab = (a and a.activeTab) or tableUI.tabKey
                        local returnTab = subTabMap[rawTab] or rawTab
                        a.openDeepAnalysis({
                            kind = "item",
                            itemID = r.itemID,
                            name = r.itemName or r.name or r.recipeName,
                            icon = r.icon,
                        }, { tab = returnTab, wasQuickLookOpen = false })
                    elseif tableUI.tabKey == "an_items" or tableUI.tabKey == "an_ledger" then
                        UI.OpenItemRow(r, tableUI.tabKey, button)
                    end
                elseif r and r.itemID and (tableUI.tabKey == "an_wealth" or tableUI.tabKey == "an_inventory_matrix" or tableUI.tabKey == "an_portfolio") then
                    if IsShiftKeyDown and IsShiftKeyDown() then
                        _G.MerchantMasterAPI.SearchAH(r.itemName or r.name or r.recipeName or ("Item " .. r.itemID), 1, r.itemID)
                    else
                        local a = app()
                        if a and type(a.openDeepAnalysis) == "function" then
                            a.openDeepAnalysis({
                                kind = "item",
                                itemID = r.itemID,
                                name = r.itemName or r.name or r.recipeName,
                                icon = r.icon,
                            }, { tab = "an_portfolio", wasQuickLookOpen = false })
                        else
                            UI.OpenItemRow(r, tableUI.tabKey, button)
                        end
                    end
                elseif r and r.itemID and (tableUI.tabKey == "an_items" or tableUI.tabKey == "an_ledger") then
                    UI.OpenItemRow(r,tableUI.tabKey,button)
                elseif r and r.itemID then
                    _G.MerchantMasterAPI.SearchAH(r.itemName or r.name or r.recipeName or ("Item " .. r.itemID), 1, r.itemID)
                end
            end)
        end
        row.data = data
        for i, col in ipairs(cols) do
            if key == "an_overview" and i == 1 then
                local nm = data.name or data.itemName or (data.itemID and ("Item " .. data.itemID)) or "-"
                local qHex = itemQualityHex(data.itemID, data.quality)
                row.cells[i]:SetText((qHex and nm ~= "-") and ("|cff" .. qHex .. tostring(nm) .. "|r") or nm)
            else
                row.cells[i]:SetText(col.render and col.render(data) or data[col.key] or "-")
            end
        end
        styleRow(row, data, tableUI, pal)
    end, bottom, transparentChrome and { transparentInset = true } or nil)
    tbl._transparentChrome = transparentChrome == true
    tbl._hiddenByParent = false

    -- Honor transparentInset: prevent ornate Warcraft chrome from leaking inside already-framed cards
    if tbl._transparentChrome then
        for _, chrome in ipairs({ tbl.wellBgFrame, tbl.skinFrame }) do
            if chrome then
                if chrome.Hide then chrome:Hide() end
                if chrome.HookScript then
                    chrome:HookScript("OnShow", function(self)
                        if tbl._transparentChrome or tbl._hiddenByParent then self:Hide() end
                    end)
                end
            end
        end
    else
        for _, chrome in ipairs({ tbl.wellBgFrame, tbl.skinFrame }) do
            if chrome and chrome.HookScript then
                chrome:HookScript("OnShow", function(self)
                    if tbl._hiddenByParent then self:Hide() end
                end)
            end
        end
    end

    function tbl:SetShown(on)
        local show = on == true
        self._hiddenByParent = not show
        if self.headerBar and self.headerBar.SetShown then self.headerBar:SetShown(show) end
        if self.inset and self.inset.SetShown then self.inset:SetShown(show) end
        syncTableChromeVisibility(self)
        if not show and self.emptyState and self.emptyState.Hide then
            self.emptyState:Hide()
        end
    end

    local origUpdateHeaders = tbl.updateHeaders
    tbl.updateHeaders = function()
        if origUpdateHeaders then origUpdateHeaders() end
        local pal = getPalette()
        local h = H()
        local isCustom = (h and h.Theme and h.Theme.IsCustomSkin and h.Theme.IsCustomSkin()) == true
        local st = key and app().sortState[key] or nil
        for i, col in ipairs(tbl.columns or cols) do
            local btn = tbl.headerBtns and tbl.headerBtns[i]
            if btn then
                local active = st and col.key == st.col
                if type(btn.sep) == "table" and btn.sep.Hide then
                    btn.sep:Hide()
                end
                if btn.bg then
                    btn.bg:SetColorTexture(0, 0, 0, 0)
                end
                if btn.fs then
                    applyFont(btn.fs, 11, active and "semibold" or "regular")
                    local chev = assetPath("icon_chevron_down")
                    local tint = (pal.mode == "light") and ":110:110:115" or ":220:200:130"
                    local arrow = active and (st.asc
                        and (" |T" .. chev .. ":9:9:1:0:16:16:0:16:16:0" .. tint .. "|t")
                        or (" |T" .. chev .. ":9:9:1:0:16:16:0:16:0:16" .. tint .. "|t")) or ""
                    local hex, inkCol
                    if isCustom then
                        hex = active and (pal.hexGold or pal.hexText) or (tbl._transparentChrome and (pal.hexSecondary or pal.hexText) or (pal.hexGold or pal.hexText))
                        inkCol = active and (pal.gold or pal.text) or (tbl._transparentChrome and (pal.textSecondary or pal.text) or (pal.gold or pal.text))
                    else
                        hex = active and pal.hexText or pal.hexMuted
                        inkCol = active and pal.text or pal.textMuted
                    end
                    local labelTxt = isCustom and tostring(col.label or ""):upper() or tostring(col.label or "")
                    btn.fs:SetText("|cff" .. hex .. labelTxt .. "|r" .. arrow)
                    setTextColor(btn.fs, inkCol)
                end
            end
        end
    end
    styleTableChrome(tbl, getPalette())
    tbl.updateHeaders()
    UI._styledTables[#UI._styledTables + 1] = tbl

    if auxiliary then UI.auxTables[key] = tbl else UI.tables[key] = tbl end
    cols = tbl.columns or cols; tbl.columns = cols
    tbl.proportional = true
    tbl.analyticsParent = parent; tbl.analyticsY = y; tbl.analyticsBottom = bottom or 0
    if key == "an_items" then
        for _, header in ipairs(tbl.headerBtns or {}) do
            if header.RegisterForClicks then header:RegisterForClicks("LeftButtonUp") end
            if header.HookScript then
                header:HookScript("OnMouseUp", function(_, button) if button == "RightButton" then UI.ShowColumnPicker() end end)
            else
                header:SetScript("OnMouseUp", function(_, button) if button == "RightButton" then UI.ShowColumnPicker() end end)
            end
        end
    end
    return tbl
end

local function setRows(tbl, rows, predicate, limit, reuseCopies)
    local sorted = {}
    for _, row in ipairs(rows or {}) do
        if not predicate or predicate(row) then
            local copy
            if reuseCopies then
                copy = row
            else
                copy = {}; for k, v in pairs(row) do copy[k] = v end
            end
            if copy.avgCost == nil and copy.sold and copy.sold > 0 then copy.avgCost = (copy.cogs or 0) / copy.sold end
            copy.refunds = copy.refunds or ((copy.questCash or 0) + (copy.pouchRefund or 0))
            copy._order = #sorted + 1; sorted[#sorted + 1] = copy
        end
    end
    local st = app().sortState[tbl.tabKey]
    if st then table.sort(sorted, function(a, b)
        local av, bv = a[st.col], b[st.col]
        if av == bv then return a._order < b._order end
        if av == nil then return false elseif bv == nil then return true end
        if type(av) ~= type(bv) then av, bv = tostring(av), tostring(bv) end
        if st.asc then return av < bv end
        return av > bv
    end) end
    if limit then for i = #sorted, limit + 1, -1 do sorted[i] = nil end end
    tbl.setRows(sorted); tbl.updateHeaders()
    return sorted
end

local function text(parent, title, y, size, muted)
    local pal = getPalette()
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    fs:SetPoint("TOPLEFT", 12, y); fs:SetText(title)
    local sz = size or 13
    setFontSize(fs, sz, sz >= 14 and "semibold" or "regular")
    setTextColor(fs, muted and pal.textSecondary or pal.text)
    fs._isMutedLabel = muted == true
    UI._textLabels = UI._textLabels or {}
    UI._textLabels[#UI._textLabels + 1] = fs
    return fs
end

local function styleKpiCard(card, pal)
    applySurface(card, "glass_r10", pal.cardBg, false)
    setTextColor(card.title, pal.textSecondary)
    setTextColor(card.value, pal.text)
    if card.sub then setTextColor(card.sub, pal.textMuted or pal.textSecondary) end
    if card.badge and card.badge.SetVariant and card._badgeVariant then
        card.badge.SetVariant(card._badgeVariant, card._badgeText)
    end
end

local function kpis(parent, specs, height, valueSize)
    local pal = getPalette()
    local h = H()
    local theme = h and h.Theme
    local cards, gap = {}, #specs > 4 and 10 or 12
    local cardH = height or 72
    local padX = #specs > 4 and 10 or 14
    local width = (1068 - (#specs - 1) * gap) / #specs
    for i, spec in ipairs(specs) do
        local title = type(spec) == "table" and spec.title or spec
        local card = CreateFrame("Button", nil, parent)
        card:SetSize(width, cardH)
        card:SetPoint("TOPLEFT", (i - 1) * (width + gap), -4)
        card._padX = padX
        card._valueSize = valueSize or (#specs > 4 and 12 or 18)
        applySurface(card, "glass_r10", pal.cardBg, false)

        card.title = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        card.title:SetPoint("TOPLEFT", padX, -10)
        card.title:SetWidth(math.max(1, width - padX * 2))
        card.title:SetJustifyH("LEFT")
        card.title:SetWordWrap(false)
        setFontSize(card.title, #specs > 4 and 11 or 12, "regular")
        card.title:SetText(tostring(title))

        card.value = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        card.value:SetPoint("TOPLEFT", padX, -26)
        card.value:SetWidth(math.max(1, width - padX * 2))
        if #specs > 4 or cardH >= 80 then card.value:SetHeight(44) end
        card.value:SetJustifyH("LEFT")
        card.value:SetWordWrap(#specs > 4 or cardH >= 80)
        setFontSize(card.value, card._valueSize, "semibold")
        card.value:SetText("-")

        card.sub = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        card.sub:SetPoint("BOTTOMLEFT", padX, 8)
        card.sub:SetWidth(math.max(1, width - padX * 2))
        card.sub:SetJustifyH("LEFT")
        card.sub:SetWordWrap(false)
        setFontSize(card.sub, 11, "regular")
        card.sub:SetText("")

        if theme and theme.CreateBadgePill then
            card.badge = theme.CreateBadgePill(card, "", "neutral")
            card.badge.frame:ClearAllPoints()
            card.badge.frame:SetPoint("TOPRIGHT", -12, -10)
            card.badge.frame:Hide()
        end

        styleKpiCard(card, pal)
        card:SetScript("OnEnter", function(self)
            local p = getPalette()
            local h = H()
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(title, p.accentBlue[1], p.accentBlue[2], p.accentBlue[3])
            if self.tip then GameTooltip:AddLine(self.tip, 1, 1, 1, true) end
            if h and h.Theme and h.Theme.LiftTooltip then h.Theme.LiftTooltip(GameTooltip) end
            GameTooltip:Show()
        end)
        card:SetScript("OnLeave", function() GameTooltip:Hide() end)
        cards[i] = card
    end
    return cards
end

local function line(parent, width, height, title, y)
    local c = ns.Chart.CreateLineChart(parent, width, height, { title = title, deferThemeRedraw = true })
    c:SetPoint("TOPLEFT", 0, y); return c
end

styleActionButton = function(btn, pal)
    local h = H()
    local theme = h and h.Theme
    if not btn._appleBtnInit then
        btn._appleBtnInit = true
        for _, k in ipairs({ "Left", "Middle", "Right" }) do
            if type(btn[k]) == "table" and btn[k].SetAlpha then btn[k]:SetAlpha(0) end
        end
        for _, fn in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture" }) do
            local t = btn[fn] and btn[fn](btn)
            if t and t.SetAlpha then t:SetAlpha(0) end
        end
        if theme and theme.RoundRect and theme.ASSETS and theme.ASSETS.pill_fill then
            btn._appleBgPill = theme.RoundRect(btn, btn, "BACKGROUND", 0, 12, 0, pal.pillTrack[1], pal.pillTrack[2], pal.pillTrack[3], pal.pillTrack[4] or 0.12, theme.ASSETS.pill_fill)
        else
            local bg = btn:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints()
            bg:SetTexture(assetPath("pill_fill"))
            btn._appleBg = bg
        end
        if not (theme and theme.RoundRect) then
            local hl = btn:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints()
            hl:SetTexture(assetPath("pill_fill"))
            btn._appleHl = hl
        end
        local fs = (btn.GetFontString and btn:GetFontString()) or btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        if btn.SetFontString then btn:SetFontString(fs) end
        fs:ClearAllPoints(); fs:SetPoint("CENTER", 0, 0)
        setFontSize(fs, 11, "semibold")
        fs:SetWordWrap(false)
        btn._appleFs = fs
        if btn.SetEnabled then
            local origEnable = btn.SetEnabled
            btn.SetEnabled = function(self, on)
                origEnable(self, on)
                local p = getPalette()
                setTextColor(self._appleFs, on and p.text or p.textMuted)
                if self._appleBg and self._appleBg.SetAlpha then self._appleBg:SetAlpha(on and 1 or 0.45) end
            end
        end
    end
    if btn._appleBgPill and btn._appleBgPill.SetColor then
        btn._appleBgPill:SetColor(pal.pillTrack[1], pal.pillTrack[2], pal.pillTrack[3], pal.pillTrack[4] or 0.12)
    elseif btn._appleBg then
        btn._appleBg:SetVertexColor(pal.pillTrack[1], pal.pillTrack[2], pal.pillTrack[3], pal.pillTrack[4] or 0.08)
    end
    if btn._appleHl then
        btn._appleHl:SetVertexColor(pal.cardHover[1], pal.cardHover[2], pal.cardHover[3], pal.cardHover[4] or 0.08)
    end
    local enabled = not btn.IsEnabled or btn:IsEnabled()
    setTextColor(btn._appleFs, enabled and pal.text or pal.textMuted)
end

local function action(parent, label, x, y, callback, width)
    parent._actionPool = parent._actionPool or {}
    parent._actionUsed = (parent._actionUsed or 0) + 1
    local index = parent._actionUsed
    local b = parent._actionPool[index]
    if not b then
        b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
        parent._actionPool[index] = b
        UI._actionButtons[#UI._actionButtons + 1] = b
    end
    b:ClearAllPoints(); b:SetSize(width or math.max(58, #label * 6 + 16), 24); b:SetPoint("TOPLEFT", x, y)
    b:SetText(label); b:SetScript("OnClick", callback)
    styleActionButton(b, getPalette())
    b:Show()
    return b
end

local function attachModalEscape(box, onHideExtra)
    if not box then return end
    if box.EnableMouse then box:EnableMouse(true) end
    if box.SetClampedToScreen then box:SetClampedToScreen(true) end
    local function inCombat()
        if type(_G.InCombatLockdown) ~= "function" then return false end
        local ok, v = pcall(_G.InCombatLockdown)
        return (not ok) or (not readable(v)) or (v == true)
    end
    local function enableEscape(self)
        if inCombat() then return end
        self._pendingKeyDisable = false
        if self.SetPropagateKeyboardInput then self:SetPropagateKeyboardInput(true) end
        if self.EnableKeyboard then self:EnableKeyboard(true) end
    end
    local function disableEscape(self, resetPropagate)
        if inCombat() then
            self._pendingKeyDisable = true
            if self.RegisterEvent then pcall(self.RegisterEvent, self, "PLAYER_REGEN_ENABLED") end
            return
        end
        self._pendingKeyDisable = false
        if resetPropagate and self.SetPropagateKeyboardInput then self:SetPropagateKeyboardInput(true) end
        if self.EnableKeyboard then self:EnableKeyboard(false) end
    end
    if box.SetScript then
        box:SetScript("OnShow", function(self)
            self._escConsumed = false
            self._pendingKeyDisable = false
            if self.RegisterEvent then
                pcall(self.RegisterEvent, self, "PLAYER_REGEN_DISABLED")
                pcall(self.RegisterEvent, self, "PLAYER_REGEN_ENABLED")
            end
            enableEscape(self)
        end)
        box:SetScript("OnKeyDown", function(self, key)
            local isEsc = readable(key) and key == "ESCAPE"
            if isEsc then self._escConsumed = true end
            if self.SetPropagateKeyboardInput and not inCombat() then
                self:SetPropagateKeyboardInput(not isEsc)
            end
            if isEsc then self:Hide() end
        end)
        box:SetScript("OnHide", function(self)
            if onHideExtra then onHideExtra(self) end
            local resetPropagate = not self._escConsumed
            self._escConsumed = false
            disableEscape(self, resetPropagate)
            if not self._pendingKeyDisable and self.UnregisterEvent then
                pcall(self.UnregisterEvent, self, "PLAYER_REGEN_DISABLED")
                pcall(self.UnregisterEvent, self, "PLAYER_REGEN_ENABLED")
            elseif self.UnregisterEvent then
                pcall(self.UnregisterEvent, self, "PLAYER_REGEN_DISABLED")
            end
        end)
        box:SetScript("OnEvent", function(self, ev)
            if ev == "PLAYER_REGEN_DISABLED" then
                if not inCombat() then
                    self._pendingKeyDisable = false
                    if self.SetPropagateKeyboardInput then self:SetPropagateKeyboardInput(true) end
                    if self.EnableKeyboard then self:EnableKeyboard(false) end
                else
                    self._pendingKeyDisable = true
                end
            elseif ev == "PLAYER_REGEN_ENABLED" then
                if inCombat() then return end
                local shownNow = (self.IsShown and self:IsShown()) and true or false
                if self._pendingKeyDisable or not shownNow then
                    self._pendingKeyDisable = false
                    if self.SetPropagateKeyboardInput then self:SetPropagateKeyboardInput(true) end
                    if self.EnableKeyboard then self:EnableKeyboard(false) end
                    if not shownNow and self.UnregisterEvent then
                        pcall(self.UnregisterEvent, self, "PLAYER_REGEN_DISABLED")
                        pcall(self.UnregisterEvent, self, "PLAYER_REGEN_ENABLED")
                    elseif shownNow then
                        enableEscape(self)
                    end
                elseif shownNow then
                    enableEscape(self)
                end
            end
        end)
    end
end

local function editModal(title, value, hint)
    local pal = getPalette()
    local box = UI.modal
    if not box then
        box = CreateFrame("Frame", nil, UI.content, "BackdropTemplate")
        UI.modal = box
        if box.EnableMouse then box:EnableMouse(true) end
        if box.SetClampedToScreen then box:SetClampedToScreen(true) end
        attachModalEscape(box)
    end
    box._actionUsed = 0
    for _, b in ipairs(box._actionPool or {}) do b:Hide() end
    box:SetFrameStrata("DIALOG"); box:SetSize(600, 236); box:ClearAllPoints(); box:SetPoint("CENTER")
    applySurface(box, "glass_r16", pal.cardBg, pal.borderStrong)
    if not box.title then
        box.title = text(box, "", -14, 14)
        box.title:SetPoint("TOPLEFT", 18, -14)
        box.title:SetPoint("RIGHT", box, "TOPRIGHT", -96, -14)
        if box.title.SetJustifyH then box.title:SetJustifyH("LEFT") end
        if box.title.SetWordWrap then box.title:SetWordWrap(false) end
    end
    box.title:SetText(title)
    setTextColor(box.title, pal.text)
    if not box.hintFs then
        box.hintFs = text(box, "", -38, 11, true)
        box.hintFs:ClearAllPoints()
        box.hintFs:SetPoint("TOPLEFT", 18, -38)
        box.hintFs:SetPoint("RIGHT", box, "TOPRIGHT", -18, -38)
        if box.hintFs.SetJustifyH then box.hintFs:SetJustifyH("LEFT") end
    end
    local hasHint = type(hint) == "string" and hint ~= ""
    if hasHint then
        box.hintFs:SetText(hint)
        setTextColor(box.hintFs, pal.textSecondary or pal.text)
        box.hintFs:Show()
    else
        box.hintFs:SetText("")
        box.hintFs:Hide()
    end
    local edit = box.edit
    if not edit then
        edit = CreateFrame("EditBox", nil, box, "InputBoxTemplate")
        box.edit = edit
        if H() and H().Theme and H().Theme.StyleEditBox then
            H().Theme.StyleEditBox(edit, { pill = false, border = true, fontSize = 12, leftInset = 10, rightInset = 10 })
        end
        if edit.SetScript then
            edit:SetScript("OnEscapePressed", function(self)
                if self.ClearFocus then self:ClearFocus() end
                box:Hide()
            end)
        end
    end
    edit:SetAutoFocus(false); if edit.SetMultiLine then edit:SetMultiLine(true) end
    if edit.SetTextInsets then edit:SetTextInsets(10, 10, 8, 8) end
    edit:ClearAllPoints()
    if hasHint then
        edit:SetSize(564, 104); edit:SetPoint("TOPLEFT", 18, -62)
    else
        edit:SetSize(564, 126); edit:SetPoint("TOPLEFT", 18, -42)
    end
    edit:SetText(value or ""); if edit.HighlightText then edit:HighlightText() end
    action(box, "Close", 512, -12, function() box:Hide() end, 72)
    box:Show()
    return box, edit
end

local function copyCsv(kind)
    local filters = UI.Filters()
    local rows, cols
    if kind == "ledger" then
        cols = LEDGER_COLS
        -- QueryLedger is the canonical filtered source: Store.Export does not
        -- include every synthetic row or all UI filters (notably zone).
        local result = ns.Model.QueryLedger(filters, 0, math.huge)
        rows = result.rows or {}
    else
        cols = UI.tables.an_items and UI.tables.an_items.columns or ITEM_COLS
        local mode = db().anItemMode or "profit"
        local result = ns.Model.Compute("items", filters)
        local optional = db().anItemOptional or {}
        local hostApi = H()
        local hasCol = {}
        for _, col in ipairs(cols) do if col and col.key then hasCol[col.key] = true end end
        rows = {}
        for _, row in ipairs(result.rows or {}) do
            if (mode ~= "slowing" or row.isSlowing) and (mode ~= "relists" or (row.expired or 0) + (row.cancelled or 0) > 0)
                and (mode ~= "sales" or (row.sold or 0) > 0) and (mode ~= "purchases" or (row.bought or 0) > 0) then
                local copy = {}
                for k, v in pairs(row) do copy[k] = v end
                if copy.avgCost == nil and (copy.sold or 0) > 0 then
                    copy.avgCost = (copy.cogs or 0) / copy.sold
                end
                if (optional.market or hasCol.market) and copy.market == nil and hostApi and hostApi.GetItemMarketPrice then
                    local ok, value = pcall(hostApi.GetItemMarketPrice, copy.itemID)
                    if ok then copy.market = value end
                end
                if (optional.craftCost or hasCol.craftCost) and copy.craftCost == nil and hostApi and hostApi.RECIPES_BY_OUTPUT and hostApi.ComputeCraftCost then
                    local list = hostApi.RECIPES_BY_OUTPUT[copy.itemID]
                    local recipe = list and (list.reagents and list or list[1])
                    if recipe then
                        local ok, value = pcall(hostApi.ComputeCraftCost, recipe.reagents, recipe.numMade, copy.itemID)
                        if ok then copy.craftCost = value end
                    end
                end
                rows[#rows + 1] = copy
            end
        end
    end
    local lines = {}
    for i, col in ipairs(cols) do lines[i] = '"' .. tostring(col.label):gsub('"', '""') .. '"' end
    local out = { table.concat(lines, ",") }
    for _, row in ipairs(rows) do
        local cells = {}
        for i, col in ipairs(cols) do
            local val = row[col.key]
            if col.key == "counterparty" then val = row.counterparty or (row.extra and (row.extra.buyer or row.extra.seller or row.extra.counterparty)) end
            local sVal = tostring(val or "")
            if type(val) == "string" and sVal:match("^%s*[=+%-%@\t\r\n]") then sVal = "'" .. sVal end
            cells[i] = '"' .. sVal:gsub('"', '""') .. '"'
        end
        out[#out + 1] = table.concat(cells, ",")
    end
    local box, edit = editModal("Copy CSV", table.concat(out, "\n"))
    if edit.HighlightText then edit:HighlightText() end
    if edit.SetFocus then edit:SetFocus() end
    UI.lastModalEdit = edit
    return box
end

local QUICK_PERIODS = {
    { key = "today", label = "1D" },
    { key = "7d", label = "1W" },
    { key = "30d", label = "1M" },
    { key = "90d", label = "3M" },
    { key = "all", label = "All" },
}

local LEDGER_PRESETS = {
    { key = "all", label = "All" },
    { key = "sales", label = "Sales" },
    { key = "purchases", label = "Purchases" },
    { key = "craft", label = "Craft" },
    { key = "trade", label = "Trade" },
    { key = "loot", label = "Loot" },
    { key = "other", label = "Other" },
    { key = "expired", label = "Expired" },
    { key = "cancelled", label = "Cancelled" },
}

local LEDGER_PRESET_NAMES = {
    all = "All",
    sales = "Sales",
    purchases = "Purchases",
    craft = "Craft",
    trade = "Trade",
    loot = "Loot & Gather",
    other = "Other Income / Expense",
    expired = "Expired",
    cancelled = "Cancelled",
    expiredCancelled = "Expired / Cancelled",
    services = "Services",
}

local function stylePillToggle(btn, active, pal)
    styleActionButton(btn, pal)
    local h = H()
    local isCustom = (h and h.Theme and h.Theme.IsCustomSkin and h.Theme.IsCustomSkin()) == true
    local activeFill = pal.activePillBg
        or (isCustom and (pal.pillBuyBg or pal.pillThumb or pal.accentGreen) or pal.accentBlue)
    local fill = active and activeFill or pal.pillTrack
    if btn._appleBgPill and btn._appleBgPill.SetColor then
        btn._appleBgPill:SetColor(fill[1], fill[2], fill[3], active and (fill[4] or 0.92) or (fill[4] or 0.10))
    elseif btn._appleBg then
        btn._appleBg:SetVertexColor(fill[1], fill[2], fill[3], active and (fill[4] or 0.92) or (fill[4] or 0.08))
    end
    if btn._appleFs then
        if active then
            local ink = pal.activePillText or (isCustom and pal.text or pal.textOnAccent or pal.text)
            setTextColor(btn._appleFs, ink)
        else
            setTextColor(btn._appleFs, pal.textSecondary)
        end
    end
end

local function createCenteredFooterBar(parent)
    local pal = getPalette()
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetHeight(26)
    bar:SetPoint("BOTTOMLEFT", 0, 2)
    bar:SetPoint("BOTTOMRIGHT", 0, 2)
    applySurface(bar, "glass_r8", pal.cardAltBg or pal.cardBg, pal.border)
    local fs = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("CENTER", bar, "CENTER", 0, 0)
    fs:SetJustifyH("CENTER")
    fs:SetWordWrap(false)
    applyFont(fs, 12, "semibold")
    setTextColor(fs, pal.text)
    bar.text = fs
    function bar:ApplyTheme(p)
        p = p or getPalette()
        applySurface(self, "glass_r8", p.cardAltBg or p.cardBg, p.border)
        setTextColor(self.text, p.text)
    end
    return bar
end

local function createTsmOverviewSummary(parent)
    local pal = getPalette()
    local panel = CreateFrame("Frame", nil, parent)
    panel._stats = {}
    panel._rows = {}
    panel._headers = {}

    local statSpecs = {
        { key = "high52w", label = "52W HIGH", col = 1, row = 1 },
        { key = "low52w", label = "52W LOW", col = 1, row = 2 },
        { key = "avgDailySalesQty", label = "AVG SALES/D", col = 2, row = 1 },
        { key = "dailyChange", label = "DAILY CHANGE", col = 2, row = 2 },
        { key = "topSale", label = "TOP SALE", col = 3, row = 1 },
        { key = "topBuy", label = "TOP PURCHASE", col = 3, row = 2 },
    }
    for _, spec in ipairs(statSpecs) do
        local lbl = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        applyFont(lbl, 10, "semibold")
        setTextColor(lbl, pal.textMuted)
        lbl:SetJustifyH("LEFT")
        lbl:SetWordWrap(false)
        lbl:SetText(spec.label)

        local val = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        applyFont(val, 11, "semibold")
        setTextColor(val, pal.accentOrange)
        val:SetJustifyH("RIGHT")
        val:SetWordWrap(false)
        val:SetText("-")

        panel._stats[spec.key] = { spec = spec, label = lbl, value = val }
    end

    local sep = panel:CreateTexture(nil, "BORDER")
    sep:SetHeight(1)
    sep:SetColorTexture(pal.separator[1], pal.separator[2], pal.separator[3], (pal.separator[4] or 0.45) * 0.60)
    panel._sep = sep

    local sections = {
        { id = "sales", heading = "SALES", totalLabel = "Total Gold Earned:", avgLabel = "Average Earned per Day:", hasTop = true },
        { id = "expenses", heading = "EXPENSES", totalLabel = "Total Gold Spent:", avgLabel = "Average Spent per Day:", hasTop = true },
        { id = "profit", heading = "PROFIT", totalLabel = "Total Profit:", avgLabel = "Average Profit per Day:", hasTop = false },
    }
    for _, sec in ipairs(sections) do
        local hdr = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        applyFont(hdr, 10, "semibold")
        setTextColor(hdr, pal.textMuted)
        hdr:SetJustifyH("LEFT")
        hdr:SetText(sec.heading)
        panel._headers[sec.id] = hdr

        local function makeLine(lblText)
            local l = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            applyFont(l, 11, "regular")
            setTextColor(l, pal.textSecondary)
            l:SetJustifyH("LEFT")
            l:SetWordWrap(false)
            l:SetText(lblText)
            local v = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            applyFont(v, 11, "semibold")
            setTextColor(v, pal.text)
            v:SetJustifyH("RIGHT")
            v:SetWordWrap(false)
            v:SetText("-")
            return { label = l, value = v }
        end

        panel._rows[sec.id] = {
            total = makeLine(sec.totalLabel),
            avg = makeLine(sec.avgLabel),
            top = sec.hasTop and makeLine("Top Item:") or nil,
        }
    end

    function panel:Layout(w, h)
        w = math.max(260, tonumber(w) or 500)
        local pad = 14
        local innerW = w - pad * 2
        local colGap = 10
        local colW = (innerW - colGap * 2) / 3
        for _, entry in pairs(self._stats) do
            local col = entry.spec.col
            local row = entry.spec.row
            local x = pad + (col - 1) * (colW + colGap)
            local y = -12 - (row - 1) * 18
            entry.label:ClearAllPoints()
            entry.label:SetPoint("TOPLEFT", self, "TOPLEFT", x, y)
            entry.label:SetWidth(colW * 0.58)
            entry.value:ClearAllPoints()
            entry.value:SetPoint("TOPRIGHT", self, "TOPLEFT", x + colW, y)
            entry.value:SetWidth(colW * 0.40)
        end

        self._sep:ClearAllPoints()
        self._sep:SetPoint("TOPLEFT", self, "TOPLEFT", pad, -54)
        self._sep:SetPoint("TOPRIGHT", self, "TOPRIGHT", -pad, -54)

        local y = -64
        for _, sec in ipairs(sections) do
            local hdr = self._headers[sec.id]
            hdr:ClearAllPoints()
            hdr:SetPoint("TOPLEFT", self, "TOPLEFT", pad, y)
            y = y - 16
            local grp = self._rows[sec.id]
            for _, ln in ipairs({ grp.total, grp.avg, grp.top }) do
                if ln then
                    ln.label:ClearAllPoints()
                    ln.label:SetPoint("TOPLEFT", self, "TOPLEFT", pad, y)
                    ln.label:SetWidth(innerW * 0.48)
                    ln.value:ClearAllPoints()
                    ln.value:SetPoint("TOPRIGHT", self, "TOPRIGHT", -pad, y)
                    ln.value:SetWidth(innerW * 0.52)
                    y = y - 17
                end
            end
            y = y - 6
        end
    end

    function panel:ApplyTheme(p)
        p = p or getPalette()
        self._sep:SetColorTexture(p.separator[1], p.separator[2], p.separator[3], (p.separator[4] or 0.45) * 0.60)
        for _, entry in pairs(self._stats) do
            setTextColor(entry.label, p.textMuted)
            setTextColor(entry.value, p.accentOrange)
        end
        for _, hdr in pairs(self._headers) do setTextColor(hdr, p.textMuted) end
        for _, grp in pairs(self._rows) do
            for _, ln in ipairs({ grp.total, grp.avg, grp.top }) do
                if ln then
                    setTextColor(ln.label, p.textSecondary)
                    setTextColor(ln.value, p.text)
                end
            end
        end
    end

    function panel:Update(data, p)
        p = p or getPalette()
        local m = (data and data.kpis) or data or {}
        local sale, buy = (data and data.topSingleSale) or {}, (data and data.topSingleBuy) or {}
        local topSaleItem = data and data.topSaleItem
        local topBuyItem = data and data.topBuyItem

        self._stats.high52w.value:SetText(money(m.high52w or 0))
        self._stats.low52w.value:SetText(money(m.low52w or 0))
        local dailySalesQty = tonumber(m.avgDailySalesQty)
        self._stats.avgDailySalesQty.value:SetText(dailySalesQty ~= nil and string.format("%.1f/d", dailySalesQty) or "-")
        self._stats.dailyChange.value:SetText(money(m.dailyChange or 0, true))
        self._stats.topSale.value:SetText((sale.total or 0) > 0 and money(sale.total) or "-")
        self._stats.topBuy.value:SetText((buy.total or 0) > 0 and money(buy.total) or "-")

        local function trendTag(deltaPct, invert)
            if deltaPct == nil or math.abs(deltaPct) < 0.5 then return "" end
            local good = (invert and (deltaPct < 0)) or ((not invert) and (deltaPct > 0))
            local hex = good and p.hexGreen or p.hexRed
            local arrow = deltaPct > 0 and "+" or ""
            return "|cff" .. hex .. "(" .. arrow .. string.format("%.0f%%", deltaPct) .. ")|r  "
        end

        self._rows.sales.total.value:SetText(trendTag(m.salesDeltaPct, false) .. money(m.sales or 0))
        self._rows.sales.avg.value:SetText(money(m.avgDailySales or 0))
        self._rows.sales.top.value:SetText(topSaleItem and formatItemDisplay(topSaleItem.itemID, topSaleItem.name, topSaleItem.icon, topSaleItem.quality) or "-")

        self._rows.expenses.total.value:SetText(trendTag(m.purchasesDeltaPct, true) .. money(m.purchases or 0))
        self._rows.expenses.avg.value:SetText(money(m.avgDailyPurchases or 0))
        self._rows.expenses.top.value:SetText(topBuyItem and formatItemDisplay(topBuyItem.itemID, topBuyItem.name, topBuyItem.icon, topBuyItem.quality) or "-")

        self._rows.profit.total.value:SetText(trendTag(m.profitDeltaPct, false) .. money(m.profit or 0, true))
        self._rows.profit.avg.value:SetText(money(m.avgDailyProfit or 0, true))
    end

    return panel
end

local function ensureView(tab)
    if UI.views[tab] then return UI.views[tab] end
    local pal = getPalette()
    local view = CreateFrame("Frame", nil, UI.content); view:SetAllPoints(UI.content)
    UI.views[tab] = view
    if tab == "an_overview" then
        view.kpis = kpis(view, { "Realized Profit", "Sales", "Purchases", "Wealth Change" }, 84, 16)
        view.kpis[4]._valueSize = 18
        if view.kpis[4].value then setFontSize(view.kpis[4].value, 18, "semibold") end
        view.kpis[4].tip = "Total net wealth change over the selected period."
        view.profit = ns.Chart.CreateBarChart(view, 528, 174, { title = "Daily Realized Profit", deferThemeRedraw = true })
        view.profit:SetPoint("TOPLEFT", 0, -96)
        view.wealth = line(view, 528, 174, "Total Wealth", -96)
        view.wealth:ClearAllPoints(); view.wealth:SetPoint("TOPLEFT", 540, -96)

        -- Quick time-range buttons (1D, 1W, 1M, 3M, All) + Series picker right in the Wealth chart header
        if view.wealth.summary then view.wealth.summary:Hide() end
        view.periodBtns = {}
        local rx = -14
        for i = #QUICK_PERIODS, 1, -1 do
            local spec = QUICK_PERIODS[i]
            local key = spec.key
            local b = action(view.wealth, spec.label, 0, -13, function()
                db().anPeriod = key
                refresh()
            end, 30)
            b:SetHeight(20)
            b:ClearAllPoints()
            b:SetPoint("TOPRIGHT", view.wealth, "TOPRIGHT", rx, -13)
            rx = rx - 34
            b._periodKey = key
            view.periodBtns[i] = b
        end
        view.seriesButton = action(view.wealth, "Series", 0, -13, function() UI.ShowWealthSeriesMenu(true) end, 58)
        view.seriesButton:SetHeight(20)
        view.seriesButton:ClearAllPoints()
        view.seriesButton:SetPoint("TOPRIGHT", view.wealth, "TOPRIGHT", rx - 4, -13)

        -- Inline 4-series color swatch legend tucked cleanly below Wealth chart title
        view.wealthLegend = CreateFrame("Frame", nil, view.wealth)
        view.wealthLegend:SetPoint("TOPLEFT", view.wealth, "TOPLEFT", 16, -35)
        view.wealthLegend:SetSize(320, 12)
        view.wealthLegendItems = {}
        local lx = 0
        for i, spec in ipairs({
            { key = "total",  label = "Total",  colorKey = "blue" },
            { key = "gold",   label = "Gold",   colorKey = "green" },
            { key = "items",  label = "Inv",    colorKey = "orange" },
            { key = "listed", label = "Listed", colorKey = "purple" },
        }) do
            local dot = view.wealthLegend:CreateTexture(nil, "OVERLAY")
            dot:SetSize(7, 7)
            dot:SetPoint("LEFT", view.wealthLegend, "LEFT", lx, 0)
            dot:SetTexture(assetPath("circle_fill"))
            local fs = view.wealthLegend:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            applyFont(fs, 10, "regular")
            fs:SetPoint("LEFT", dot, "RIGHT", 4, 0)
            fs:SetText(spec.label)
            view.wealthLegendItems[i] = { key = spec.key, colorKey = spec.colorKey, dot = dot, label = fs }
            lx = lx + 12 + (#spec.label * 6) + 12
        end
        local function layoutWealthHeader(chart, chartWidth)
            local cw = tonumber(chartWidth) or (chart.GetWidth and chart:GetWidth()) or 528
            if view.periodBtns then
                local prx = -14
                for i = #view.periodBtns, 1, -1 do
                    local b = view.periodBtns[i]
                    b:ClearAllPoints()
                    b:SetPoint("TOPRIGHT", chart, "TOPRIGHT", prx, -13)
                    prx = prx - (b:GetWidth() or 30) - 4
                end
                if view.seriesButton then
                    view.seriesButton:ClearAllPoints()
                    view.seriesButton:SetPoint("TOPRIGHT", chart, "TOPRIGHT", prx - 4, -13)
                end
            end
            if chart.summary then chart.summary:Hide() end
            if chart.title and view.seriesButton then
                chart.title:ClearAllPoints()
                chart.title:SetPoint("TOPLEFT", chart, "TOPLEFT", 16, -15)
                chart.title:SetPoint("TOPRIGHT", view.seriesButton, "TOPLEFT", -6, 1)
                if chart._fullTitle then
                    if cw < 420 then
                        if chart._fullTitle == "Today's Wealth (Intraday)" then chart:SetTitle("Intraday")
                        elseif chart._fullTitle == "Total Wealth" then chart:SetTitle("Wealth")
                        else chart:SetTitle(chart._fullTitle) end
                    else
                        chart:SetTitle(chart._fullTitle)
                    end
                end
            end
            if view.wealthLegend then
                view.wealthLegend:ClearAllPoints()
                view.wealthLegend:SetPoint("TOPLEFT", chart, "TOPLEFT", 16, -35)
                view.wealthLegend:SetSize(math.max(80, math.min(320, cw - 28)), 12)
            end
        end
        view.wealth._fullTitle = "Total Wealth"
        view.wealth._afterLayout = layoutWealthHeader
        layoutWealthHeader(view.wealth, view.wealth:GetWidth())

        view.topCard = CreateFrame("Frame", nil, view)
        view.topCard:SetPoint("TOPLEFT", 0, -282)
        view.topCard:SetPoint("BOTTOMRIGHT", 0, 0)
        if view.GetFrameLevel and view.topCard.SetFrameLevel then
            view.topCard:SetFrameLevel(view:GetFrameLevel())
        end
        applySurface(view.topCard, "glass_r10", pal.cardBg, false)

        view.tsmSummary = createTsmOverviewSummary(view.topCard)
        view.tsmSummary:SetPoint("TOPLEFT", view.topCard, "TOPLEFT", 0, 0)
        view.tsmSummary:SetPoint("BOTTOMLEFT", view.topCard, "BOTTOMLEFT", 0, 0)
        view.tsmSummary:SetWidth(520)

        view.cardDivider = view.topCard:CreateTexture(nil, "BORDER")
        view.cardDivider:SetWidth(1)
        view.cardDivider:SetPoint("TOPLEFT", view.tsmSummary, "TOPRIGHT", 0, -12)
        view.cardDivider:SetPoint("BOTTOMLEFT", view.tsmSummary, "BOTTOMRIGHT", 0, 12)
        view.cardDivider:SetColorTexture(pal.separator[1], pal.separator[2], pal.separator[3], (pal.separator[4] or 0.45) * 0.55)

        view.topTablePane = CreateFrame("Frame", nil, view.topCard)
        view.topTablePane:SetPoint("TOPLEFT", view.tsmSummary, "TOPRIGHT", 6, 0)
        view.topTablePane:SetPoint("BOTTOMRIGHT", view.topCard, "BOTTOMRIGHT", 0, 0)

        view.secHdr = text(view.topTablePane, "Top 5 Running Items", -15, 14)
        view.secHdr:SetPoint("TOPLEFT", 14, -15)
        view.table = createTable(view.topTablePane, -44, tab, TOP_COLS, 0, false, true)
        syncTableChromeVisibility(view.table)
    elseif tab == "an_ledger" then
        view.kpis = kpis(view, { "Total Revenue", "Realized Profit", "Expenses & Mats", "Net Margin / ROI" }, 78)
        view.kpis[1].tip = "Gross positive inflow across matched transactions in the active period."
        view.kpis[2].tip = "Net realized profit (or net cashflow where COGS is unallocated)."
        view.kpis[3].tip = "Total purchases, deposits, repairs and fees across matched transactions."
        view.kpis[4].tip = "Realized profit relative to sales COGS (ROI), or net margin on sales revenue when COGS is unavailable."
        view.toolbar = CreateFrame("Frame", nil, view)
        view.toolbar:SetPoint("TOPLEFT", 0, -90); view.toolbar:SetPoint("TOPRIGHT", 0, -90); view.toolbar:SetHeight(58)
        applySurface(view.toolbar, "glass_r8", pal.cardBg, false)

        -- Row 1: TSM-style quick Ledger section pills (All | Sales | Purchases | Craft | Trade | Loot | Other | Expired | Cancelled)
        view.presetBtns = {}
        local prevPreset
        for i, spec in ipairs(LEDGER_PRESETS) do
            local pKey = spec.key
            local bw = math.max(50, #spec.label * 6 + 16)
            local b = action(view.toolbar, spec.label, 8, -4, function()
                db().anLedgerPreset = pKey
                db().anType = "all"
                db().anLedgerOffset = 0
                refresh()
            end, bw)
            b:ClearAllPoints()
            if prevPreset then
                b:SetPoint("LEFT", prevPreset, "RIGHT", 4, 0)
            else
                b:SetPoint("TOPLEFT", view.toolbar, "TOPLEFT", 8, -4)
            end
            b._presetKey = pKey
            view.presetBtns[i] = b
            prevPreset = b
        end
        view.pageLabel = text(view.toolbar, "Page 1", -9, 11, true)
        view.pageLabel:ClearAllPoints()
        view.pageLabel:SetPoint("TOPRIGHT", view.toolbar, "TOPRIGHT", -12, -9)
        view.pageLabel:SetJustifyH("RIGHT")

        view.table = createTable(view, -154, tab, LEDGER_COLS, 32)
        view.footerBar = createCenteredFooterBar(view)
        view.footer = view.footerBar.text
        -- Row 2: Pagination & Filter actions (relatively anchored so nothing clips)
        view.prev = action(view.toolbar, "Prev Page", 8, -31, function() db().anLedgerOffset = math.max(0, (db().anLedgerOffset or 0) - (db().anLedgerLimit or 500)); refresh() end, 70)
        view.next = action(view.toolbar, "Next Page", 8, -31, function()
            local lim = math.max(1, tonumber(db().anLedgerLimit) or 500)
            local cur = math.max(0, tonumber(db().anLedgerOffset) or 0)
            local total = tonumber(view._ledgerTotalMatched)
            if total ~= nil then
                local maxOffset = total > 0 and (math.floor((total - 1) / lim) * lim) or 0
                db().anLedgerOffset = math.min(maxOffset, cur + lim)
            else
                db().anLedgerOffset = cur + lim
            end
            refresh()
        end, 72)
        view.group = action(view.toolbar, "5m Group", 8, -31, function() db().anCoalesce = not db().anCoalesce; refresh() end, 70)
        view.csv = action(view.toolbar, "Copy CSV", 8, -31, function() copyCsv("ledger") end, 68)
        view.settings = action(view.toolbar, "Settings", 8, -31, function()
            local a = app()
            if a and type(a.setTab) == "function" and (H() and H().UIConsole) then
                a.setTab("console_data")
            else
                UI.ShowSettings()
            end
        end, 66)
        view.prof = action(view.toolbar, "Prof", 8, -31, function() UI.ShowGroupPicker(view.prof) end, 48)
        view.rarity = action(view.toolbar, "Rarity", 8, -31, function() UI.ShowRarityPicker(view.rarity) end, 54)
        view.chars = action(view.toolbar, "Characters", 8, -31, function() UI.ShowCharPicker(view.chars) end, 80)
        view.preset = action(view.toolbar, "Preset: All", 8, -31, function()
            local modes={"all","sales","purchases","craft","trade","loot","other","expired","cancelled","expiredCancelled","services"}; local current=db().anLedgerPreset or "all"
            for i,key in ipairs(modes) do if key==current then db().anLedgerPreset=modes[i%#modes+1]; break end end
            db().anType="all"; db().anLedgerOffset=0
            view.preset:SetText("Preset: " .. (LEDGER_PRESET_NAMES[db().anLedgerPreset or "all"] or "All"))
            if view.servicesBtn then stylePillToggle(view.servicesBtn, db().anLedgerPreset == "services", getPalette()) end
            refresh()
        end, 126)
        view.servicesBtn = action(view.toolbar, "Services", 8, -31, function()
            db().anLedgerPreset = (db().anLedgerPreset == "services") and "all" or "services"
            db().anType = "all"
            db().anLedgerOffset = 0
            view.preset:SetText("Preset: " .. (LEDGER_PRESET_NAMES[db().anLedgerPreset or "all"] or "All"))
            stylePillToggle(view.servicesBtn, db().anLedgerPreset == "services", getPalette())
            refresh()
        end, 68)
        view.pendingServicesBtn = action(view.toolbar, "Pending Services (0)", 8, -31, function()
            UI.ShowPendingServices()
        end, 136)
        local ledgerRow2 = { view.prev, view.next, view.group, view.csv, view.settings, view.prof, view.rarity, view.chars, view.preset, view.servicesBtn, view.pendingServicesBtn }
        view.ledgerRow2 = ledgerRow2
        for i, b in ipairs(ledgerRow2) do
            b:ClearAllPoints()
            if i == 1 then
                b:SetPoint("TOPLEFT", view.toolbar, "TOPLEFT", 8, -31)
            else
                b:SetPoint("LEFT", ledgerRow2[i - 1], "RIGHT", 4, 0)
            end
        end
        view.preset:SetText("Preset: " .. (LEDGER_PRESET_NAMES[db().anLedgerPreset or "all"] or "All"))
    elseif tab == "an_items" then
        view.toolbar = CreateFrame("Frame", nil, view)
        view.toolbar:SetPoint("TOPLEFT", 0, -2); view.toolbar:SetPoint("TOPRIGHT", 0, -2); view.toolbar:SetHeight(58)
        applySurface(view.toolbar, "glass_r8", pal.cardBg, false)
        view.table = createTable(view, -66, tab, ITEM_COLS, 32)
        view.footerBar = createCenteredFooterBar(view)
        view.footer = view.footerBar.text
        -- Row 1: Mode pills + Copy CSV + Columns (fits comfortably inside <= 620px)
        view.preset = action(view.toolbar, "Resale / All", 6, -4, function() db().anItemMode = "profit"; refresh() end, 82)
        view.sales = action(view.toolbar, "Sales", 6, -4, function() db().anItemMode = "sales"; refresh() end, 54)
        view.purchases = action(view.toolbar, "Purchases", 6, -4, function() db().anItemMode = "purchases"; refresh() end, 72)
        view.expired = action(view.toolbar, "Expired / Cancelled", 6, -4, function() db().anItemMode = "relists"; refresh() end, 114)
        view.slow = action(view.toolbar, "Slowing", 6, -4, function() db().anItemMode = "slowing"; refresh() end, 64)
        view.columns = action(view.toolbar, "Columns", 6, -4, function() UI.ShowColumnPicker(view.columns) end, 64)
        view.csv = action(view.toolbar, "Copy CSV", 6, -4, function() copyCsv("items") end, 68)
        local itemRow1 = { view.preset, view.sales, view.purchases, view.expired, view.slow, view.columns, view.csv }
        view.itemRow1 = itemRow1
        for i, b in ipairs(itemRow1) do
            b:ClearAllPoints()
            if i == 1 then
                b:SetPoint("TOPLEFT", view.toolbar, "TOPLEFT", 6, -4)
            else
                b:SetPoint("LEFT", itemRow1[i - 1], "RIGHT", 4, 0)
            end
        end
        -- Row 2: Scoped filters + Shopping List sends (fits cleanly inside <= 695px, zero overflow)
        view.source = action(view.toolbar, "Source: All", 6, -31, function() UI.ShowSourcePicker(view.source) end, 88)
        view.faction = action(view.toolbar, "Faction: All", 6, -31, function()
            local f=db().anFaction or "all"; db().anFaction=f=="all" and "Alliance" or (f=="Alliance" and "Horde" or "all"); refresh()
        end, 86)
        view.chars = action(view.toolbar, "Characters", 6, -31, function() UI.ShowCharPicker(view.chars) end, 78)
        view.filters = action(view.toolbar, "Category / Prof", 6, -31, function() UI.ShowGroupPicker(view.filters) end, 94)
        view.rarity = action(view.toolbar, "Rarity", 6, -31, function() UI.ShowRarityPicker(view.rarity) end, 54)
        view.group = action(view.toolbar, "Group: Base", 6, -31, function() local g=db().anGroupBy or "base"; db().anGroupBy=g=="base" and "level" or (g=="level" and "specific" or "base"); refresh() end, 86)
        view.shop = action(view.toolbar, "Send Top", 6, -31, function()
            UI.SendToShopping(UI.lastItemRows and UI.lastItemRows[1])
        end, 68)
        view.shopSelected = action(view.toolbar, "Send Selected", 6, -31, function() UI.SendToShopping(UI.selectedItem) end, 88)
        local itemRow2 = { view.source, view.faction, view.chars, view.filters, view.rarity, view.group, view.shop, view.shopSelected }
        view.itemRow2 = itemRow2
        for i, b in ipairs(itemRow2) do
            b:ClearAllPoints()
            if i == 1 then
                b:SetPoint("TOPLEFT", view.toolbar, "TOPLEFT", 6, -31)
            else
                b:SetPoint("LEFT", itemRow2[i - 1], "RIGHT", 4, 0)
            end
        end
        view.detail = CreateFrame("Frame", nil, view, "BackdropTemplate"); view.detail:SetPoint("TOPLEFT", 150, -42); view.detail:SetPoint("BOTTOMRIGHT", -20, 24)
        view.detail:SetFrameStrata("DIALOG"); attachModalEscape(view.detail); applySurface(view.detail, "glass_r16", pal.cardBg, pal.borderStrong); view.detail:Hide()
        view.detail.title = text(view.detail, "Item Detail", -12, 14)
        view.detail.body = text(view.detail, "", -36, 12, true); view.detail.body:SetSize(900, 164); view.detail.body:SetJustifyH("LEFT")
        if view.detail.body.SetJustifyV then view.detail.body:SetJustifyV("TOP") end
        view.detail.body:SetWordWrap(true)
        action(view.detail, "Search AH", 12, -208, function() if UI.detailItem then _G.MerchantMasterAPI.SearchAH(UI.detailItem.name, 1, UI.detailItem.itemID) end end, 84)
        view.detail.deepAnalysisBtn = action(view.detail, "Deep Analysis >", 102, -208, function()
            if UI.detailItem and UI.detailItem.itemID and _G.MerchantMasterAPI and _G.MerchantMasterAPI.OpenDeepAnalysis then
                _G.MerchantMasterAPI.OpenDeepAnalysis(
                    { kind = "item", itemID = UI.detailItem.itemID, name = UI.detailItem.name, icon = UI.detailItem.icon },
                    { tab = "an_items", wasQuickLookOpen = false, analyticsDetailKey = UI.detailKey }
                )
            end
        end, 122)
        action(view.detail, "Close", 230, -208, function() view.detail:Hide() end, 64)
        view.detail.history = createTable(view.detail, -238, "an_item_history", DETAIL_TX_COLS, 8, true, true)
    elseif tab == "an_portfolio" then
        view.kpis = kpis(view, { "Total Portfolio Wealth", "Liquid Gold", "Inventory Value", "Listed AH Value" }, 64)
        view.kpis[1].tip = "Liquid Gold + Inventory Value + Est. Listed AH Value.\nListed auctions use conservative market value (not raw ask)."
        view.kpis[3].tip = "Combined value of Bags, Bank, Mail, and Equipped Gear (soulbound and equipped items are strictly valued at vendor sell price)."
        view.kpis[4].tip = "Estimated market value of active AH listings (capped against price spikes so inflated listings do not skew wealth)."
        view.wealth = line(view, 1056, 175, "Personal Portfolio & Wealth", -74)
        view.breakdownPane = CreateFrame("Frame", nil, view)
        view.breakdownPane:SetPoint("TOPLEFT", 0, 0); view.breakdownPane:SetPoint("BOTTOMRIGHT", 0, 0)
        view.charsPane = CreateFrame("Frame", nil, view)
        view.charsPane:SetPoint("TOPLEFT", 0, 0); view.charsPane:SetPoint("BOTTOMRIGHT", 0, 0)
        view.breakdownTable = createTable(view.breakdownPane, -256, "an_wealth", WEALTH_COLS, 12)
        view.table = createTable(view.charsPane, -256, tab, PORTFOLIO_COLS, 12)
        view.inventoryPane = CreateFrame("Frame", nil, view); view.inventoryPane:SetPoint("TOPLEFT", 0, 0); view.inventoryPane:SetPoint("BOTTOMRIGHT", 0, 0)
        view.inventoryTable = createTable(view.inventoryPane, -34, "an_inventory_matrix", INVENTORY_COLS, 32, true)
        view.inventoryFooterBar = createCenteredFooterBar(view.inventoryPane)
        view.inventorySearch = CreateFrame("EditBox", nil, view.inventoryPane, "InputBoxTemplate")
        view.inventorySearch:SetAutoFocus(false); view.inventorySearch:SetSize(188, 24); view.inventorySearch:SetPoint("TOPLEFT", 4, -3)
        if H() and H().Theme and H().Theme.StyleEditBox then H().Theme.StyleEditBox(view.inventorySearch) end
        view.inventorySearch:SetScript("OnTextChanged", function(self)
            local box = self or view.inventorySearch
            if box._mmSuppressSearch then return end
            box._searchSeq = (box._searchSeq or 0) + 1
            if _G.C_Timer and _G.C_Timer.After then
                local seq = box._searchSeq
                _G.C_Timer.After(0.15, function()
                    if box._searchSeq ~= seq then return end
                    local curApp = app()
                    if (not curApp or not curApp.activeTab or curApp.activeTab == "an_portfolio")
                        and (db().anPortfolioView or "breakdown") == "inventory" then
                        refresh()
                    end
                end)
            else
                refresh()
            end
        end)
        view.inventoryPrice = action(view.inventoryPane, "Price: Market", 200, -3, function() local p=db().anInvPriceSource or "market"; db().anInvPriceSource=p=="market" and "vendor" or (p=="vendor" and "basis" or (p=="basis" and "avgSell" or "market")); refresh() end, 112)
        view.inventoryGuild = action(view.inventoryPane, "Include Guild Bank", 316, -3, function() db().anInvIncludeGuild=not db().anInvIncludeGuild; refresh() end, 134)
    elseif tab == "an_invest" then
        local top = CreateFrame("Frame", nil, view); top:SetPoint("TOPLEFT", 0, 0); top:SetPoint("TOPRIGHT", 0, 0); top:SetHeight(216)
        view.topPane = top
        view.pushHdr = text(top, "Reputation Push Tracker", -4, 13)
        view.pushes = createTable(top, -24, "an_pushes", PUSH_COLS)
        view.recipeHdr = text(view, "Recipe Investment & Payback Tracker", -224, 13)
        view.recipes = createTable(view, -244, "an_recipes", RECIPE_COLS, 12)
    elseif tab == "an_writs" then
        view.kpis = kpis(view, { "Actual Avg Writ Cost / Rep", "Actual Avg Favor Cost / Token", "Total Writs Logged", "Pending Coin Pouches" }, 68)
        view.trend = line(view, 1056, 172, "Writ Cost/Rep & Favor Cost/Token - 30 Days", -78)
        view.table = createTable(view, -258, tab, WRIT_COLS, 12)
    end
    return view
end

function UI.ShowItemDetail(itemKey)
    local view = UI.views.an_items or ensureView("an_items")
    local detail = ns.Model.GetItemDetail and ns.Model.GetItemDetail(itemKey, UI.Filters())
    if not detail then return end
    if type(itemKey)=="table" then
        UI.detailKey={itemID=itemKey.itemID,variant=itemKey.variant,itemLevel=itemKey.itemLevel,itemString=itemKey.itemString}
    else UI.detailKey=itemKey end
    UI.detailItem = detail
    view.detail.title:SetText(detail.name or ("Item " .. tostring(detail.itemID)))
    local function windowLine(name, w)
        w = w or {}
        return name .. ": Sold " .. num(w.sold) .. " @ " .. money(w.avgSell, false, "table_analytics") .. " (" .. money(w.totalSales, false, "table_analytics") ..
            ") | Bought " .. num(w.bought) .. " @ " .. money(w.avgBuy, false, "table_analytics") .. " (" .. money(w.totalSpent, false, "table_analytics") ..
            ") | Profit " .. money(w.profit, true, "table_analytics") .. " / unit " .. money(w.avgProfit, true, "table_analytics")
    end
    local lines = { windowLine("7 Days", detail.windows and detail.windows.d7),
        windowLine("30 Days", detail.windows and detail.windows.d30),
        windowLine("All Time", detail.windows and detail.windows.all),
        "Cur Basis " .. money(detail.curBasis or 0, false, "table_analytics") .. " | Smart Avg Buy " .. money(detail.smartAvgBuy or 0, false, "table_analytics"),
        "Buy " .. money(detail.minBuy or 0, false, "table_analytics") .. " - " .. money(detail.maxBuy or 0, false, "table_analytics") ..
        " | Sell " .. money(detail.minSell or 0, false, "table_analytics") .. " - " .. money(detail.maxSell or 0, false, "table_analytics"),
        "180d Sale Rate " .. percent(detail.saleRate) .. " | Expires " .. num(detail.expSinceSale) .. " | Cancels " .. num(detail.canSinceSale) }
    if (tonumber(detail.deBrokenQty) or 0) > 0 or (tonumber(detail.deIndirectProfit) or 0) ~= 0 then
        lines[#lines + 1] = "Indirect via DE: " .. money(detail.deIndirectProfit or 0, true, "table_analytics")
            .. " (DE'd " .. num(detail.deBrokenQty or 0) .. "x -> Sold mats: " .. formatDeQty(detail.deSoldMatsQty or 0)
            .. "x; already counted on sold mat, not double-counted)"
        if type(detail.deSoldOutputs) == "table" and #detail.deSoldOutputs > 0 then
            local outs = {}
            for i, out in ipairs(detail.deSoldOutputs) do
                if i > 3 then break end
                outs[#outs + 1] = tostring(out.name or ("Item #" .. tostring(out.itemID or 0)))
                    .. " x" .. formatDeQty(out.qty) .. ": " .. money(out.profit or 0, true, "table_analytics")
            end
            lines[#lines + 1] = "DE Sold Outputs: " .. table.concat(outs, ", ")
        end
    end
    local inv = detail.inventory or {}
    lines[#lines + 1] = "Cross-Alt Inventory: Bags " .. num(inv.bags) .. " | Bank " .. num(inv.bank) .. " | Mail " ..
        num(inv.mail) .. " | In-Transit " .. num(inv.inTransit) .. " | AH " .. num(inv.ah) .. " | Total " .. num(inv.total)
    local byChar = inv.byChar or {}
    local maxAlts = math.min(3, #byChar)
    for idx = 1, maxAlts do
        local alt = byChar[idx]
        lines[#lines + 1] = tostring(alt.shortName or alt.char) .. ": Bags " .. num(alt.bags) .. " | Bank " .. num(alt.bank) ..
            " | Mail " .. num(alt.mail) .. " | Transit " .. num(alt.inTransit) .. " | AH " .. num(alt.ah) .. (alt.stale and " (stale)" or "")
    end
    if #byChar > 3 then
        lines[#lines + 1] = "+" .. tostring(#byChar - 3) .. " more alts"
    end
    view.detail.history.setRows(detail.transactions or {}); view.detail.history.updateHeaders()
    if detail.topBuyers and #detail.topBuyers > 0 then
        local names = {}; for i, r in ipairs(detail.topBuyers) do if i > 3 then break end; names[#names + 1] = UI._sanitizeWowText(r.name, 96) .. " x" .. num(r.qty) end
        lines[#lines + 1] = "Top Buyers: " .. table.concat(names, ", ")
    end
    if detail.topSellers and #detail.topSellers > 0 then
        local names = {}; for i, r in ipairs(detail.topSellers) do if i > 3 then break end; names[#names + 1] = UI._sanitizeWowText(r.name, 96) .. " x" .. num(r.qty) end
        lines[#lines + 1] = "Top Sellers: " .. table.concat(names, ", ")
    end
    view.detail.body:SetText(table.concat(lines, "\n")); view.detail:Show()
end

function UI._parseItemSpec(specText)
    if not readable(specText) or type(specText) ~= "string" then return nil, nil end
    local s = specText:match("^%s*(.-)%s*$") or ""
    if s == "" then return nil, nil end
    local function resolvedModelName(id)
        if not id or id <= 0 then return nil end
        local nm = ns.Model and ns.Model.ItemName and ns.Model.ItemName(id)
        if readable(nm) and type(nm) == "string" and nm ~= "" and not nm:match("^Item #%d+$") then
            return UI._sanitizeWowText(nm, 128)
        end
        return nil
    end
    local linkID = tonumber(s:match("item:(%d+)"))
    if linkID and linkID > 0 and linkID < 2147483647 then
        local id = math.floor(linkID + 0.5)
        local linkName = s:match("%[([^%]]+)%]")
        if type(linkName) == "string" then linkName = UI._sanitizeWowText(linkName:match("^%s*(.-)%s*$") or "", 128) end
        if not linkName or linkName == "" then linkName = resolvedModelName(id) end
        return id, linkName
    end
    local idStr, restName = s:match("^(%d+)%s*(.-)%s*$")
    if idStr then
        local id = tonumber(idStr)
        if id and id > 0 and id < 2147483647 then
            id = math.floor(id + 0.5)
            local cleanRest = (type(restName) == "string" and restName ~= "") and UI._sanitizeWowText(restName, 128) or nil
            local nm = (cleanRest and cleanRest ~= "") and cleanRest or resolvedModelName(id)
            return id, nm
        end
        return nil, nil
    end
    if ns.Store and ns.Store.ResolveItemIDByName then
        local curChar = ns.Store.CurrentCharAndEcon and ns.Store.CurrentCharAndEcon() or nil
        local id = ns.Store.ResolveItemIDByName(curChar, s)
        if id and id > 0 and id < 2147483647 then
            return id, resolvedModelName(id) or UI._sanitizeWowText(s, 128)
        end
    end
    return nil, nil
end

function UI.ShowCorrection(row)
    if type(row) ~= "table" then return end
    local eidRaw = row.eid or (row.extra and row.extra.eid) or "?"
    local eidSafe = UI._sanitizeWowText(eidRaw, 64)
    local grouped = type(row.rawEventIDs)=="table" and #row.rawEventIDs>1
    local unknownItem = not grouped and (tonumber(row.itemID) or 0) <= 0
    local title = grouped and "Grouped transactions" or ("Correct transaction #" .. eidSafe)
    local hintText = grouped
        and "Expand the 5-minute group in an ungrouped ledger view before correcting individual events."
        or (unknownItem
            and "Enter itemID (e.g. 11178), item link, or item name below and click Set Item, or click Delete."
            or "Edit itemID/name below and click Set Item, or click Delete to remove this transaction.")
    local initialInput = grouped and "" or (unknownItem and "" or tostring(tonumber(row.itemID) or ""))
    local box = editModal(title, initialInput, hintText)
    UI.correctionConfirm = action(box, "Delete", 426, -200, function()
        local eid = row.eid or (row.extra and row.extra.eid)
        if not grouped and eid and ns.Store.Correct then
            local result = ns.Store.Correct(eid, { action = "delete" })
            if result and result.ok ~= false then box:Hide(); refresh()
            else box.edit:SetText(tostring(result and result.err or "Correction failed")) end
        end
    end, 76)
    UI.correctionConfirm:SetEnabled(not grouped)
    if not grouped then
        local pal = getPalette()
        local dCol = pal.danger or { 1.0, 0.27, 0.23, 1.0 }
        if UI.correctionConfirm._appleBgPill and UI.correctionConfirm._appleBgPill.SetColor then
            UI.correctionConfirm._appleBgPill:SetColor(dCol[1], dCol[2], dCol[3], 0.20)
        end
        if UI.correctionConfirm._appleFs then setTextColor(UI.correctionConfirm._appleFs, dCol) end
    end
    UI.correctionCancel = action(box, "Cancel", 510, -200, function() box:Hide() end, 72)
    UI.correctionCancel:SetEnabled(true)
    UI.correctionSetItem = nil
    UI.correctionUnlinkService = nil
    UI.correctionLinkService = nil
    if not grouped then
        UI.correctionSetItem = action(box, "Set Item", 18, -200, function()
            local eid = row.eid or (row.extra and row.extra.eid)
            local spec = (box.edit and box.edit.GetText) and box.edit:GetText() or ""
            local targetID, targetName = UI._parseItemSpec(spec)
            if not eid or not targetID or targetID <= 0 then
                local pal = getPalette()
                if box.hintFs then
                    box.hintFs:SetText("Enter a valid itemID (e.g. 11178), item link, or known item name.")
                    setTextColor(box.hintFs, pal.warning or pal.danger or pal.text)
                    box.hintFs:Show()
                end
                return
            end
            if ns.Store and ns.Store.Correct then
                local result = ns.Store.Correct(eid, {
                    action = "edit",
                    itemID = targetID,
                    extra = targetName and { name = targetName } or nil,
                })
                if result and result.ok ~= false then box:Hide(); refresh()
                elseif box.edit and box.edit.SetText then box.edit:SetText(tostring(result and result.err or "Correction failed")) end
            end
        end, 92)
        UI.correctionSetItem:SetEnabled(true)
        local svcGroup = row.extra and row.extra.serviceGroup
        if svcGroup and svcGroup ~= "" then
            UI.correctionUnlinkService = action(box, "Unlink Service", 118, -200, function()
                if ns.Store and ns.Store.UnlinkServiceGroup then
                    local res = ns.Store.UnlinkServiceGroup(svcGroup)
                    if res and res.ok == false then
                        box.edit:SetText(tostring(res.err or "Unlink failed"))
                        return
                    end
                    box:Hide()
                    refresh()
                end
            end, 124)
            UI.correctionUnlinkService:SetEnabled(true)
        else
            UI.correctionLinkService = action(box, "Link as Service", 118, -200, function()
                box:Hide()
                if UI.ShowManualServiceLink then UI.ShowManualServiceLink(row) end
            end, 124)
            UI.correctionLinkService:SetEnabled(true)
        end
        if unknownItem and box.edit and box.edit.SetFocus then box.edit:SetFocus() end
    end
end

local function openPooledDropDown(owner, options, currentKey, onPick, minWidth, ddOpts, forceOpen)
    local h = H()
    local theme = h and h.Theme
    if theme and type(theme.OpenDropDown) == "function" then
        local existing = theme.GetDropDownMenu and theme.GetDropDownMenu()
        if forceOpen and existing and existing:IsShown() and existing.owner == owner then
            existing:Hide()
        end
        theme.OpenDropDown(owner, options, currentKey, onPick, minWidth, ddOpts)
        return theme.GetDropDownMenu and theme.GetDropDownMenu() or nil
    end
    return nil
end

function UI.ShowColumnPicker(anchor)
    if UI._charPickerMenu then UI._charPickerMenu:Hide() end
    local opts = {}
    for _, col in ipairs(ITEM_COLS) do
        if col.key ~= "name" then opts[#opts + 1] = { col.label, col.key, col.width, col.render, true } end
    end
    local extras = {
        { "Cur Basis", "curBasis", 72, pricefield("curBasis") }, { "Avg Profit", "avgProfit", 72, pricefield("avgProfit") },
        { "Last Sold", "lastSoldTs", 90, function(r) return when(r.lastSoldTs) end },
        { "Market", "market", 76, mfield("market") }, { "Craft Cost", "craftCost", 76, mfield("craftCost") },
        { "Last Buy", "lastBuyTs", 90, function(r) return when(r.lastBuyTs) end },
    }
    for _, entry in ipairs(extras) do opts[#opts + 1] = entry end

    local ddOptions = {}
    for _, opt in ipairs(opts) do
        local choice = opt
        ddOptions[#ddOptions + 1] = {
            key = choice[2],
            label = choice[1],
            isCore = choice[5] == true,
            checked = function()
                if choice[5] then
                    return not (db().anItemHidden and db().anItemHidden[choice[2]])
                end
                return (db().anItemOptional and db().anItemOptional[choice[2]]) == true
            end,
        }
    end
    ddOptions[#ddOptions + 1] = {
        key = "__width_mode__",
        label = "Width: " .. tostring(db().anItemWidthMode or "Normal"),
        checked = function() return false end,
    }
    ddOptions[#ddOptions + 1] = {
        key = "__reset_cols__",
        label = "Reset Columns",
        closeOnPick = true,
        checked = function() return false end,
    }

    local view = UI.views.an_items
    local owner = anchor or (view and (view.columns or view.toolbar or view)) or UI.content
    local dd = openPooledDropDown(owner, ddOptions, nil, function(pickedKey, _, opt)
        if pickedKey == "__width_mode__" then
            local m = db().anItemWidthMode or "Normal"
            db().anItemWidthMode = m == "Normal" and "Wide" or (m == "Wide" and "Narrow" or "Normal")
            opt.label = "Width: " .. db().anItemWidthMode
            if UI.widthModeButton and UI.widthModeButton.text and UI.widthModeButton.text.SetText then
                UI.widthModeButton.text:SetText(opt.label)
            end
            UI.RebuildItemColumns()
            return
        elseif pickedKey == "__reset_cols__" then
            db().anItemOptional = nil
            db().anItemHidden = nil
            db().anItemWidthMode = nil
            UI.RebuildItemColumns()
            return
        end
        if opt and opt.isCore then
            local hidden = db().anItemHidden or {}; db().anItemHidden = hidden
            hidden[pickedKey] = not hidden[pickedKey]
        else
            local set = db().anItemOptional or {}; db().anItemOptional = set
            set[pickedKey] = not set[pickedKey]
        end
        UI.RebuildItemColumns()
    end, 212, { multiSelect = true }, anchor == nil)

    UI.choiceMenu = dd
    UI.columnChoices = {}
    if dd and dd.rows then
        for i, opt in ipairs(opts) do
            UI.columnChoices[opt[2]] = dd.rows[i]
        end
        UI.widthModeButton = dd.rows[#opts + 1]
        UI.resetColumnButton = dd.rows[#opts + 2]
    end
end

local function itemColSig(cols)
    local keys = {}
    for i = 1, #(cols or {}) do keys[i] = tostring(cols[i].key or i) end
    return table.concat(keys, "|")
end

local EXTRA_ITEM_COLS = {
    { key = "curBasis", col = column("curBasis", "Cur Basis", 72, nil, pricefield("curBasis")) },
    { key = "avgProfit", col = column("avgProfit", "Avg Profit", 72, nil, pricefield("avgProfit")) },
    { key = "market", col = column("market", "MM Market", 76, nil, mfield("market")) },
    { key = "craftCost", col = column("craftCost", "Craft Cost", 76, nil, mfield("craftCost")) },
    { key = "lastSoldTs", col = column("lastSoldTs", "Last Sold", 90, "LEFT", function(r) return when(r.lastSoldTs) end) },
    { key = "lastBuyTs", col = column("lastBuyTs", "Last Buy", 90, "LEFT", function(r) return when(r.lastBuyTs) end) },
}

local function computeItemColumns(targetWidth)
    local cols, hidden = {}, db().anItemHidden or {}
    for _, col in ipairs(ITEM_COLS) do
        if col.key=="name" or not hidden[col.key] then local copy={}; for k,v in pairs(col) do copy[k]=v end; cols[#cols + 1]=copy end
    end
    local selected = db().anItemOptional or {}
    for _, entry in ipairs(EXTRA_ITEM_COLS) do
        if selected[entry.key] then
            local copy = {}; for k, v in pairs(entry.col) do copy[k] = v end
            cols[#cols + 1] = copy
        end
    end
    local factor=({Narrow=0.85,Normal=1,Wide=1.12})[db().anItemWidthMode or "Normal"] or 1
    local gaps=4+#cols*5
    local colSum=0; for _, col in ipairs(cols) do colSum=colSum+col.width end
    local availCols=math.max(1,targetWidth-gaps)
    factor=math.min(factor,availCols/math.max(colSum,1))
    if factor~=1 then
        local minColW=(targetWidth<900) and 28 or 36
        for _, col in ipairs(cols) do col.width=math.max(minColW,math.floor(col.width*factor)) end
        local afterSum=0; for _, col in ipairs(cols) do afterSum=afterSum+col.width end
        if afterSum>availCols then
            local excess=afterSum-availCols
            for _, col in ipairs(cols) do
                if excess<=0 then break end
                local spare=math.max(0,col.width-minColW)
                if spare>0 then
                    local cut=math.min(spare,excess)
                    col.width=col.width-cut
                    excess=excess-cut
                end
            end
        end
    end
    for _, col in ipairs(cols) do col.minWidth = col.width end
    return cols
end

function UI.RebuildItemColumns(silent)
    local view = UI.views.an_items; if not view then return end
    local availW = tonumber(view._layoutWidth) or (view.GetWidth and tonumber(view:GetWidth())) or 0
    local targetWidth = (availW >= 520) and (availW - 22) or 1048
    local tblY = (view.toolbar and view.toolbar.GetHeight) and -(8 + math.max(58, tonumber(view.toolbar:GetHeight()) or 58)) or -66
    local cols = computeItemColumns(targetWidth)
    local sig = itemColSig(cols)
    local old = UI.tables.an_items
    view._tablesByColSig = view._tablesByColSig or {}
    if old then
        local oldSig = itemColSig(old.columns)
        if not view._tablesByColSig[oldSig] then view._tablesByColSig[oldSig] = old end
        if oldSig == sig then
            old.baseWidths = old.baseWidths or {}
            for i = 1, #cols do
                old.columns[i].width = cols[i].width
                old.columns[i].minWidth = cols[i].minWidth
                old.baseWidths[i] = cols[i].width
            end
            old.analyticsY = tblY
            old._layoutDirty = true
            if silent then
                setRows(old, UI.lastItemRows or {})
            else
                view._layoutSubMode = nil
                refresh()
            end
            return
        end
        old.headerBar:Hide(); old.inset:Hide()
        if old.scrollBox and old.scrollBox.Hide then old.scrollBox:Hide() end
        if old.scrollBar and old.scrollBar.Hide then old.scrollBar:Hide() end
        if old.setRows then old.setRows({}) end
        if old.emptyState and old.emptyState.Hide then old.emptyState:Hide() end
        if old.wellBgFrame and old.wellBgFrame.Hide then old.wellBgFrame:Hide() end
        if old.skinFrame and old.skinFrame.Hide then old.skinFrame:Hide() end
        local registered = app().ui.resizeTables or {}
        for i = #registered, 1, -1 do if registered[i] == old then table.remove(registered, i) end end
        for i = #UI._styledTables, 1, -1 do if UI._styledTables[i] == old then table.remove(UI._styledTables, i) end end
    end
    local cached = view._tablesByColSig[sig]
    if cached then
        cached.baseWidths = cached.baseWidths or {}
        for i = 1, #cols do
            cached.columns[i].width = cols[i].width
            cached.columns[i].minWidth = cols[i].minWidth
            cached.baseWidths[i] = cols[i].width
        end
        cached.analyticsY = tblY
        cached._layoutDirty = true
        cached.headerBar:Show(); cached.inset:Show()
        if cached.scrollBox and cached.scrollBox.Show then cached.scrollBox:Show() end
        if cached.scrollBar and cached.scrollBar.Show then cached.scrollBar:Show() end
        syncTableChromeVisibility(cached)
        local registered = app().ui.resizeTables
        if type(registered) == "table" then
            local found = false
            for i = 1, #registered do if registered[i] == cached then found = true; break end end
            if not found then registered[#registered + 1] = cached end
        end
        local foundStyled = false
        for i = 1, #UI._styledTables do if UI._styledTables[i] == cached then foundStyled = true; break end end
        if not foundStyled then UI._styledTables[#UI._styledTables + 1] = cached end
        UI.tables.an_items = cached
        view.table = cached
        styleTableChrome(cached, getPalette())
        cached.updateHeaders()
    else
        view.table = createTable(view, tblY, "an_items", cols, 32)
        view._tablesByColSig[sig] = view.table
    end
    if silent then
        setRows(view.table, UI.lastItemRows or {})
    else
        view._layoutSubMode = nil
        refresh()
    end
end

local function layoutSubModeFor(tab)
    local d = db()
    local bannerOn = (UI.banner and UI.banner.IsShown and UI.banner:IsShown()) and "1" or "0"
    if tab == "an_portfolio" then
        return tostring(d.anPortfolioView or "breakdown") .. "|" .. bannerOn
    elseif tab == "an_overview" then
        return (d.anShowActivity == true and "activity" or "top5") .. "|" .. bannerOn
    end
    return bannerOn
end

function UI.Layout(width,height)
    width=tonumber(width) or 0; height=tonumber(height) or (UI.content and UI.content:GetHeight()) or 0
    if width<=0 then return end
    local window=H() and H().Window
    local function visible(frame)
        return frame and ((frame.IsVisible and frame:IsVisible()) or (not frame.IsVisible and frame:IsShown()))
    end
    for key,view in pairs(UI.views) do if visible(view) then
        local changed=view._layoutWidth~=width
        local viewHeight=height>0 and height or view:GetHeight()
        view._layoutWidth=width; view._layoutHeight=viewHeight; view._layoutSubMode=layoutSubModeFor(key)
        view:SetSize(width,viewHeight)
        if key=="an_items" and changed then
            local tbl = view.table
            local tblW = (width >= 520) and (width - 22) or 1048
            local cols = computeItemColumns(tblW)
            local sameKeys = tbl and tbl.columns and (#tbl.columns == #cols)
            if sameKeys then
                for i = 1, #cols do
                    if tbl.columns[i].key ~= cols[i].key then sameKeys = false; break end
                end
            end
            if sameKeys then
                tbl.baseWidths = tbl.baseWidths or {}
                for i = 1, #cols do
                    tbl.columns[i].width = cols[i].width
                    tbl.columns[i].minWidth = cols[i].minWidth
                    tbl.baseWidths[i] = cols[i].width
                end
                tbl._layoutDirty = true
            else
                UI.RebuildItemColumns(true)
            end
        end
        for _,pane in ipairs({view.breakdownPane,view.charsPane,view.inventoryPane}) do pane:SetSize(width,viewHeight) end
        if view.toolbar then view.toolbar:SetWidth(width) end
        if key == "an_ledger" and view.toolbar and (view.presetBtns or view.ledgerRow2) then
            local curY = -4
            if view.presetBtns and #view.presetBtns > 0 then
                local curX = 8
                local row1MaxX = math.max(180, width - 96)
                for i, b in ipairs(view.presetBtns) do
                    local bw = (b.GetWidth and tonumber(b:GetWidth())) or 56
                    if i > 1 and (curX + bw > row1MaxX) then
                        curX = 8
                        curY = curY - 27
                    end
                    b:ClearAllPoints()
                    b:SetPoint("TOPLEFT", view.toolbar, "TOPLEFT", curX, curY)
                    curX = curX + bw + 4
                end
                curY = curY - 27
            else
                curY = -31
            end
            if view.ledgerRow2 and #view.ledgerRow2 > 0 then
                local curX = 8
                local maxX = math.max(240, width - 8)
                for i, b in ipairs(view.ledgerRow2) do
                    local bw = (b.GetWidth and tonumber(b:GetWidth())) or 68
                    if i > 1 and (curX + bw > maxX) then
                        curX = 8
                        curY = curY - 28
                    end
                    b:ClearAllPoints()
                    b:SetPoint("TOPLEFT", view.toolbar, "TOPLEFT", curX, curY)
                    curX = curX + bw + 4
                end
            end
            local tbH = math.max(58, -curY + 27)
            view.toolbar:SetHeight(tbH)
            if view.table then view.table.analyticsY = -(96 + tbH) end
        elseif key == "an_items" and view.toolbar and (view.itemRow1 or view.itemRow2) then
            local curY = -4
            local maxX = math.max(240, width - 6)
            if view.itemRow1 and #view.itemRow1 > 0 then
                local curX = 6
                for i, b in ipairs(view.itemRow1) do
                    local bw = (b.GetWidth and tonumber(b:GetWidth())) or 68
                    if i > 1 and (curX + bw > maxX) then
                        curX = 6
                        curY = curY - 27
                    end
                    b:ClearAllPoints()
                    b:SetPoint("TOPLEFT", view.toolbar, "TOPLEFT", curX, curY)
                    curX = curX + bw + 4
                end
                curY = curY - 27
            else
                curY = -31
            end
            if view.itemRow2 and #view.itemRow2 > 0 then
                local curX = 6
                for i, b in ipairs(view.itemRow2) do
                    local bw = (b.GetWidth and tonumber(b:GetWidth())) or 68
                    if i > 1 and (curX + bw > maxX) then
                        curX = 6
                        curY = curY - 27
                    end
                    b:ClearAllPoints()
                    b:SetPoint("TOPLEFT", view.toolbar, "TOPLEFT", curX, curY)
                    curX = curX + bw + 4
                end
            end
            local tbH = math.max(58, -curY + 27)
            view.toolbar:SetHeight(tbH)
            if view.table then view.table.analyticsY = -(8 + tbH) end
        end
        if view.feed then view.feed:SetWidth(math.max(1,width-16)) end
        if view.detail then
            view.detail:SetSize(math.max(1,width-170),math.max(1,viewHeight-66))
            view.detail.body:SetWidth(math.max(1,width-202))
        end
        local chartTop = (key == "an_overview") and 96 or 78
        for _,name in ipairs({"profit","wealth","trend"}) do
            local chart=view[name]
            if chart then
                local chartWidth=view.profit and (width-12)/2 or width
                local targetH = (key == "an_overview" or key == "an_writs") and math.max(168, math.min(220, math.floor((viewHeight > 0 and viewHeight or 560) * 0.30))) or chart:GetHeight()
                if chart.SetHeight and (key == "an_overview" or key == "an_writs") then chart:SetHeight(targetH) end
                if chart.Layout then chart:Layout(chartWidth,targetH) else chart:SetWidth(chartWidth) end
                chart:ClearAllPoints()
                if view.profit and name=="wealth" then
                    chart:SetPoint("TOPLEFT",chartWidth+12,-chartTop)
                else
                    chart:SetPoint("TOPLEFT",0,-chartTop)
                end
            end
        end
        if key == "an_overview" and view.seriesButton then
            local chartH = view.profit and view.profit:GetHeight() or 174
            local secY = -(chartTop + chartH + 12)
            local topCardH = math.max(120, viewHeight + secY)
            if view.periodBtns and view.wealth and view.wealth._afterLayout then
                view.wealth._afterLayout(view.wealth, view.wealth:GetWidth())
            end
            if view.topCard then
                view.topCard:ClearAllPoints()
                view.topCard:SetPoint("TOPLEFT", view, "TOPLEFT", 0, secY)
                view.topCard:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", 0, 0)
            end
            local leftW = math.floor(width * 0.52)
            local rightW = math.max(200, width - leftW - 6)
            if view.tsmSummary then
                view.tsmSummary:SetSize(leftW, topCardH)
                view.tsmSummary:Layout(leftW, topCardH)
            end
            if view.topTablePane then
                view.topTablePane:ClearAllPoints()
                view.topTablePane:SetPoint("TOPLEFT", view.topCard, "TOPLEFT", leftW + 6, 0)
                view.topTablePane:SetPoint("BOTTOMRIGHT", view.topCard, "BOTTOMRIGHT", 0, 0)
                view.topTablePane:SetSize(rightW, topCardH)
            end
            if view.activityBtn then
                view.activityBtn:ClearAllPoints()
                view.activityBtn:SetPoint("TOPRIGHT", view.topTablePane or view.topCard or view, "TOPRIGHT", -14, -12)
            end
            if view.secHdr then
                view.secHdr:ClearAllPoints()
                view.secHdr:SetPoint("TOPLEFT", view.topTablePane or view.topCard or view, "TOPLEFT", 14, -15)
            end
            if view.feed then
                view.feed:ClearAllPoints()
                view.feed:SetPoint("TOPLEFT", view.topTablePane or view.topCard or view, "TOPLEFT", 14, -48)
                view.feed:SetWidth(math.max(1, rightW - 28))
            end
            if view.table then view.table.analyticsY = -44 end
        elseif key == "an_writs" and view.trend and view.table then
            view.table.analyticsY = -(78 + view.trend:GetHeight() + 12)
        end
        local cards=view.kpis or {}; local gap = #cards > 4 and 10 or 12
        local cardWidth=#cards>0 and (width-(#cards-1)*gap)/#cards or 0
        for i,card in ipairs(cards) do
            local padX = card._padX or 14
            card:SetWidth(cardWidth); card:ClearAllPoints(); card:SetPoint("TOPLEFT",(i-1)*(cardWidth+gap),-4)
            card.title:SetWidth(math.max(1,cardWidth-padX*2)); card.value:SetWidth(math.max(1,cardWidth-padX*2))
            if card.sub then card.sub:SetWidth(math.max(1,cardWidth-padX*2)) end
        end
    end end
    local function layoutTables(tables)
        for _,tbl in pairs(tables) do if visible(tbl.analyticsParent) and visible(tbl.headerBar) then
            local parent=tbl.analyticsParent; local tblWidth=parent:GetWidth()
            if not tblWidth or tblWidth<=0 then tblWidth=width end
            local padL = tbl._transparentChrome and 0 or 6
            local padR = tbl._transparentChrome and 0 or 24
            tbl.headerBar:ClearAllPoints(); tbl.headerBar:SetPoint("TOPLEFT",parent,"TOPLEFT",padL,tbl.analyticsY or 0); tbl.headerBar:SetWidth(math.max(1,tblWidth-padR))
            local insetHeight=math.max(1,parent:GetHeight()+(tbl.analyticsY or 0)-26-(tbl.analyticsBottom or 0))
            if tbl.inset then
                tbl.inset:ClearAllPoints(); tbl.inset:SetPoint("TOPLEFT",parent,"TOPLEFT",0,(tbl.analyticsY or 0)-26); tbl.inset:SetSize(tblWidth,insetHeight)
            end
            if tbl.scrollBox then
                tbl.scrollBox:ClearAllPoints(); tbl.scrollBox:SetPoint("TOPLEFT",tbl.inset,"TOPLEFT",6,-5); tbl.scrollBox:SetSize(math.max(1,tblWidth-22),math.max(1,insetHeight-10))
            end
            if window and window.LayoutTable then window.LayoutTable(tbl,tblWidth,1) end
        end end
    end
    layoutTables(UI.tables); layoutTables(UI.auxTables)
end

function UI.ShowGroupPicker(anchor)
    if UI._charPickerMenu then UI._charPickerMenu:Hide() end
    local vals, seen = { { key="", label="All Categories" } }, { [""]=true }
    local h = H()
    for _, r in pairs(h and h.RECIPES or {}) do
        local val = r.prof or r.profession or r.category
        if type(val)=="string" and val~="" and not seen[val] then seen[val]=true; vals[#vals+1]={key=val,label=val} end
    end
    for _, wr in pairs((ns.Model.GetIndexes and ns.Model.GetIndexes().WRIT_BY_ITEM) or {}) do
        local val = wr.prof or wr.category or "Writ Items"
        if not seen[val] then seen[val]=true; vals[#vals+1]={key=val,label=val} end
    end
    local a = app()
    local view = UI.views[a and a.activeTab] or UI.views.an_items
    local owner = anchor or (view and (view.filters or view.prof or view.toolbar or view)) or UI.content
    local curKey = (a and a.activeTab == "an_ledger") and (db().anLedgerGroup or "") or (db().anProf or "")
    UI.choiceMenu = openPooledDropDown(owner, vals, curKey, function(pickedKey)
        local d, curApp = db(), app()
        if curApp and curApp.activeTab == "an_ledger" then
            d.anLedgerGroup = pickedKey ~= "" and pickedKey or nil
        else
            d.anProf = pickedKey ~= "" and pickedKey or nil
            d.anGroup = d.anProf
        end
        refresh()
    end, 196, nil, anchor == nil)
end

function UI.ShowRarityPicker(anchor)
    if UI._charPickerMenu then UI._charPickerMenu:Hide() end
    local names = { "Any Rarity", "Common+", "Uncommon+", "Rare+", "Epic+", "Legendary+", "Artifact+" }
    local opts = {}
    for quality = 0, 6 do
        opts[#opts + 1] = { key = quality, label = names[quality + 1] }
    end
    local a = app()
    local view = UI.views[a and a.activeTab] or UI.views.an_items
    local owner = anchor or (view and (view.rarity or view.toolbar or view)) or UI.content
    local curKey = (a and a.activeTab == "an_ledger") and (db().anLedgerMinRarity or 0) or (db().anMinRarity or 0)
    UI.choiceMenu = openPooledDropDown(owner, opts, curKey, function(pickedQuality)
        local d, curApp = db(), app()
        local value = (tonumber(pickedQuality) or 0) > 0 and tonumber(pickedQuality) or nil
        if curApp and curApp.activeTab == "an_ledger" then
            d.anLedgerMinRarity = value
        else
            d.anMinRarity, d.anRarity = value, value
        end
        refresh()
    end, 180, nil, anchor == nil)
end

function UI.ShowCharPicker(anchor)
    local h = H()
    if h and h.Theme and h.Theme.CloseDropDown then h.Theme.CloseDropDown() end
    local pal = getPalette()
    local a = app()
    local parent = UI.views[a and a.activeTab] or UI.views.an_items or UI.content
    local owner = anchor or (parent and parent.chars) or parent
    local opts = charOptions()
    local box = UI._charPickerMenu
    if not box then
        local catcher = CreateFrame("Button", nil, UIParent)
        catcher:SetAllPoints(UIParent)
        catcher:SetFrameStrata("FULLSCREEN_DIALOG")
        catcher:SetFrameLevel(1)
        if catcher.RegisterForClicks then catcher:RegisterForClicks("AnyUp") end
        catcher:Hide()
        UI._charPickerCatcher = catcher

        box = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
        box:SetFrameStrata("FULLSCREEN_DIALOG")
        box:SetFrameLevel(25)
        box._titleFs = text(box, "Characters (multi-select)", -10, 12)
        local sf = CreateFrame("ScrollFrame", nil, box)
        sf:SetPoint("TOPLEFT", box, "TOPLEFT", 0, -28)
        sf:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", 0, 8)
        if sf.SetClipsChildren then sf:SetClipsChildren(true) end
        local sc = CreateFrame("Frame", nil, sf)
        sc:SetSize(226, 1)
        if sf.SetScrollChild then sf:SetScrollChild(sc) end
        sc._actionPool = {}
        box._scrollFrame = sf
        box._scrollChild = sc
        box._scrollOffset = 0
        if sf.EnableMouseWheel then sf:EnableMouseWheel(true) end
        if sf.SetScript then
            sf:SetScript("OnMouseWheel", function(_, delta)
                local maxScroll = math.max(0, (box._contentHeight or 0) - (box._viewportHeight or 0))
                local nextOff = math.max(0, math.min(maxScroll, (box._scrollOffset or 0) - (tonumber(delta) or 0) * 26))
                box._scrollOffset = nextOff
                if sf.SetVerticalScroll then sf:SetVerticalScroll(nextOff) end
            end)
        end
        catcher:SetScript("OnClick", function() box:Hide() end)
        attachModalEscape(box, function() catcher:Hide() end)
        UI._charPickerMenu = box
    end
    if anchor and box:IsShown() and box._owner == owner then
        box:Hide()
        return
    end
    box._owner = owner
    UI.choiceMenu = box
    local sc = box._scrollChild or box
    local sf = box._scrollFrame
    sc._actionUsed = 0
    for _, oldBtn in ipairs(sc._actionPool or {}) do oldBtn:Hide() end
    local contentH = math.max(26, #opts * 26)
    local boxH = math.min(360, 36 + contentH)
    box._contentHeight = contentH
    box._viewportHeight = math.max(26, boxH - 36)
    box._scrollOffset = 0
    box:SetSize(226, boxH)
    sc:SetSize(226, contentH)
    if sf and sf.SetVerticalScroll then sf:SetVerticalScroll(0) end
    if sf and sf.UpdateScrollChildRect then sf:UpdateScrollChildRect() end
    box:ClearAllPoints()
    if owner and owner ~= parent then
        box:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -4)
    else
        box:SetPoint("TOPLEFT", parent, "TOPLEFT", 190, -54)
    end
    applySurface(box, "glass_r12", pal.cardBg, pal.borderStrong)
    if box._titleFs then setTextColor(box._titleFs, pal.text) end
    local selected = {}
    for k, v in pairs(db().anChars or {}) do
        if v == true then selected[k] = true end
    end
    local rowEntries = {}
    local function syncPickerLabels()
        local hasAny = next(selected) ~= nil
        for _, entry in ipairs(rowEntries) do
            local isChecked = (entry.opt.key == "all" and not hasAny) or (selected[entry.opt.key] == true)
            entry.btn:SetText((isChecked and "[x] " or "[ ] ") .. entry.opt.label)
        end
    end
    for i, opt in ipairs(opts) do
        local choice = opt
        local checked = choice.key == "all" and not next(selected) or selected[choice.key] == true
        local btn = action(sc, (checked and "[x] " or "[ ] ") .. choice.label, 8, -(i - 1) * 26, function()
            db().anChar = "all"
            if choice.key == "all" then
                for k in pairs(selected) do selected[k] = nil end
                db().anChars = nil
            else
                selected[choice.key] = not selected[choice.key] or nil
                if not next(selected) then db().anChars = nil else db().anChars = selected end
            end
            syncPickerLabels()
            if UI.charBtn then UI.GetSidebarControls(app() and app().activeTab) end
            refresh()
        end, 210)
        rowEntries[#rowEntries + 1] = { opt = choice, btn = btn }
    end
    if UI._charPickerCatcher then UI._charPickerCatcher:Show() end
    box:Show()
end

function UI.ShowSourcePicker(anchor)
    if UI._charPickerMenu then UI._charPickerMenu:Hide() end
    local vals = { "all", "AH", "Vendor", "Guild", "Craft", "COD", "Trade", "Mail", "Quest/Loot" }
    local opts = {}
    for _, v in ipairs(vals) do
        opts[#opts + 1] = { key = v, label = v == "all" and "All Sources" or v }
    end
    local a = app()
    local view = UI.views[a and a.activeTab] or UI.views.an_items
    local owner = anchor or (view and (view.source or view.toolbar or view)) or UI.content
    UI.choiceMenu = openPooledDropDown(owner, opts, db().anSource or "all", function(selectedSource)
        db().anSource = selectedSource ~= "all" and selectedSource or nil
        refresh()
    end, 176, nil, anchor == nil)
end

function UI.ShowSettings()
    local box = editModal("Accounting Settings", "Tooltip accounting: " .. (db().anTooltips == false and "Off" or "On") ..
        " | Alt inventory: " .. (db().anTooltipInventory == false and "Off" or "On") ..
        " | Trade tracking: " .. (db().anTrackTrades == "off" and "Off" or "Auto") ..
        " | Retention: " .. tostring(db().anRetentionDays or 180) .. " days")
    UI.settingsActions = { box = box }
    local function syncTooltipPref(key, val)
        local h = H()
        if h and h.TooltipPrefs and type(h.TooltipPrefs.Set) == "function" then
            h.TooltipPrefs.Set(key, val)
        else
            db()[key] = val
            if ns.Tooltips and ns.Tooltips.InvalidateAll then ns.Tooltips.InvalidateAll() end
        end
        if h and h.UIConsole and type(h.UIConsole.SyncSettings) == "function" then
            h.UIConsole.SyncSettings()
        end
    end
    UI.settingsActions.tooltips = action(box, "Toggle Tooltips", 12, -174, function() syncTooltipPref("anTooltips", db().anTooltips == false); box:Hide() end, 100)
    UI.settingsActions.inventory = action(box, "Toggle Alt Inventory", 118, -174, function() syncTooltipPref("anTooltipInventory", db().anTooltipInventory == false); box:Hide() end, 116)
    UI.settingsActions.trades = action(box, "Toggle Trades", 240, -174, function()
        db().anTrackTrades = db().anTrackTrades == "off" and "auto" or "off"; box:Hide()
    end, 82)
    local retention = tonumber(db().anRetentionDays) or 180
    UI.settingsActions.retention = action(box, "Retention: " .. tostring(retention) .. "d", 12, -204, function(self)
        local current = tonumber(db().anRetentionDays) or 180
        db().anRetentionDays = current == 90 and 180 or (current == 180 and 365 or 90)
        self:SetText("Retention: " .. tostring(db().anRetentionDays) .. "d")
    end, 116)
    UI.settingsActions.prune = action(box, "Prune Preview", 330, -174, function()
        local days = tonumber(db().anRetentionDays) or 180
        local cutoff = dateFn and dateFn("%Y-%m-%d", (time and time() or os.time()) - days * 86400)
        local preview = cutoff and ns.Store.PreviewPrune and ns.Store.PreviewPrune(cutoff)
        local summary = preview and preview.ok ~= false and ("Cutoff: " .. cutoff .. " | Rows: " .. num(preview.rowsToPrune) ..
            " | Days: " .. num(preview.daysToPrune) .. " | Estimated bytes after: " .. num(preview.estBytesAfter)) or "Preview unavailable"
        if preview and preview.ok == false then summary = tostring(preview.err or "Prune preview failed") end
        local confirm = editModal("Prune Preview", summary)
        UI.prunePreview = preview
        UI.pruneConfirm = action(confirm, "Confirm Prune", 300, -200, function()
            if not cutoff or not preview or preview.ok==false or not ns.Store.PruneBefore then return end
            local result=ns.Store.PruneBefore(cutoff)
            if result and result.ok~=false then confirm:Hide(); refresh()
            else confirm.edit:SetText(tostring(result and result.err or "Prune failed")) end
        end, 104)
        UI.pruneConfirm:SetEnabled(cutoff~=nil and preview~=nil and preview.ok~=false)
        UI.pruneCancel = action(confirm, "Cancel", 410, -200, function() confirm:Hide() end, 60)
    end, 100)
    UI.settingsActions.restoreDismissed = action(box, "Restore Dismissed", 436, -174, function()
        if ns.Store and ns.Store.ClearDismissedServices then
            ns.Store.ClearDismissedServices()
            refresh()
        end
        box:Hide()
    end, 144)
    UI.settingsActions.export = action(box, "Export Bundle", 134, -204, function()
        local bundle, err
        if ns.Transfer and ns.Transfer.ExportBundle then
            bundle, err = ns.Transfer.ExportBundle()
        end
        if bundle then
            editModal("Cross-Account Export", tostring(bundle), "Copy this MMX1 bundle to import on another account.")
        else
            local modal = editModal("Cross-Account Export", "", tostring(err or "Export unavailable"))
            if modal and modal.hintFs then setTextColor(modal.hintFs, getPalette().accentRed or getPalette().text) end
        end
    end, 104)
    UI.settingsActions.import = action(box, "Import Bundle", 244, -204, function()
        local modal, edit = editModal("Cross-Account Import", "", "Paste a MerchantMaster MMX1 bundle here")
        if edit.SetFocus then edit:SetFocus() end; UI.lastModalEdit = edit
        UI.importConfirm = action(modal, "Validate and Import", 270, -200, function()
            local result = ns.Transfer and ns.Transfer.Import and ns.Transfer.Import(edit:GetText())
            local msg = result and result.ok and ("Imported " .. num(result.imported) .. "; skipped " .. num(result.skipped))
                or tostring((result and result.err) or "Import unavailable")
            if modal.hintFs then
                local p = getPalette()
                modal.hintFs:SetText(msg)
                setTextColor(modal.hintFs, (result and result.ok) and (p.accentGreen or p.text) or (p.accentRed or p.text))
                modal.hintFs:Show()
            end
        end, 150)
    end, 96)
    UI.settingsActions.csv = action(box, "Store CSV", 346, -204, function() editModal("Copy Ledger CSV", ns.Store.Export(UI.Filters())) end, 84)
    UI.settingsActions.openConsole = action(box, "Console Settings ->", 436, -204, function()
        box:Hide()
        local a = app()
        if a and type(a.setTab) == "function" then a.setTab("console_settings") end
    end, 144)
end

local function series(rows, field, name, colorKey, keepGaps)
    local points = {}
    if keepGaps then
        local hasAny = false
        for _, row in ipairs(rows or {}) do
            if row[field] ~= nil then hasAny = true; break end
        end
        if hasAny then
            for _, row in ipairs(rows or {}) do
                points[#points + 1] = { day = row.day, label = row.label, value = row[field], sortKey = row.sortKey }
            end
        end
    else
        for _, row in ipairs(rows or {}) do
            if row[field] ~= nil then points[#points + 1] = { day = row.day, label = row.label, value = row[field], sortKey = row.sortKey } end
        end
    end
    local colors = ns.Chart and ns.Chart.SeriesColors and ns.Chart.SeriesColors() or {}
    return { name = name, colorKey = colorKey, color = colors[colorKey], points = points }
end

local WEALTH_SERIES = {
    { key = "total", field = "total", name = "Total", colorKey = "blue" },
    { key = "gold", field = "gold", name = "Gold", colorKey = "green" },
    { key = "items", field = "items", name = "Inventory", colorKey = "orange" },
    { key = "listed", field = "listed", name = "Listed", colorKey = "purple" },
}

local function wealthData(chart, rows, title)
    local enabled = db().anWealthSeries or { total = true, gold = true, items = true, listed = true }
    local data = {}
    for _, spec in ipairs(WEALTH_SERIES) do
        if enabled[spec.key] then data[#data + 1] = series(rows, spec.field, spec.name, spec.colorKey) end
    end
    title = title or "Total Wealth"
    chart:SetTitle(title)
    chart:SetData(data, { title = title, preserveColor = true })
end

local function intradayRows(points)
    if type(points)~="table" then return nil end
    if type(points.points)=="table" then points=points.points end
    local rows={}
    for _, point in pairs(points) do
        if type(point)=="table" then
            local stamp=tonumber(point.timestamp or point.ts or point.time)
            local label=type(point.label)=="string" and point.label or (stamp and dateFn and dateFn("%H:%M",stamp))
            if not label and stamp then label=string.format("%02d:%02d",math.floor(stamp/3600)%24,math.floor(stamp/60)%60) end
            if not label and type(point.time)=="string" then label=point.time end
            if label then
                local inv=tonumber(point.items or point.inventory or point.itemValue) or 0
                local gold=tonumber(point.gold or point.money) or 0
                local listed=tonumber(point.listed or point.ah or point.listedValue) or 0
                rows[#rows+1]={day=label,label=label,sortKey=stamp,total=tonumber(point.total or point.wealth) or (gold+inv+listed),gold=gold,items=inv,listed=listed,_stamp=stamp}
            end
        end
    end
    table.sort(rows,function(a,b) if a._stamp and b._stamp then return a._stamp<b._stamp end return a.label<b.label end)
    for _,row in ipairs(rows) do row._stamp=nil end
    return #rows>0 and rows or nil
end

function UI.ShowWealthSeriesMenu(fromButton)
    if UI._charPickerMenu then UI._charPickerMenu:Hide() end
    local parent = UI.views.an_overview
    local owner = (parent and parent.seriesButton) or parent or UI.content
    local ddOptions = {}
    for _, spec in ipairs(WEALTH_SERIES) do
        local k = spec.key
        ddOptions[#ddOptions + 1] = {
            key = k,
            label = spec.name,
            checked = function()
                local sel = db().anWealthSeries or { total = true, gold = true, items = true, listed = true }
                return sel[k] == true
            end,
        }
    end
    local dd = openPooledDropDown(owner, ddOptions, nil, function(pickedKey)
        local selected = db().anWealthSeries or { total = true, gold = true, items = true, listed = true }
        db().anWealthSeries = selected
        selected[pickedKey] = not selected[pickedKey]
        refresh()
    end, 168, { multiSelect = true }, fromButton ~= true)
    UI.seriesMenu = dd
    UI.seriesChoices = {}
    if dd and dd.rows then
        for i, spec in ipairs(WEALTH_SERIES) do
            UI.seriesChoices[spec.key] = dd.rows[i]
        end
    end
end

local function styleSubBar(pal)
    local a = app()
    local bar = a and a.ui and a.ui.analyticsSubBar
    if not bar then return end
    if bar.UpdateTheme then
        bar.UpdateTheme(pal.mode, pal)
    else
        for _, btn in pairs(bar.buttons or {}) do
            if btn and btn._mmLabel then setTextColor(btn._mmLabel, pal.text) end
        end
    end
end

local function paintWealthLegend(view, pal)
    if not (view and view.wealthLegendItems) then return end
    local enabled = db().anWealthSeries or { total = true, gold = true, items = true, listed = true }
    local colors = (ns.Chart and ns.Chart.SeriesColors and ns.Chart.SeriesColors()) or {}
    local fallbackMap = {
        blue = pal.accentBlue,
        green = pal.accentGreen,
        orange = pal.accentOrange,
        purple = pal.accentPurple,
    }
    for _, item in ipairs(view.wealthLegendItems) do
        local on = enabled[item.key] == true
        local col = colors[item.colorKey] or fallbackMap[item.colorKey] or pal.accentBlue
        if item.dot and item.dot.SetVertexColor then
            item.dot:SetVertexColor(col[1], col[2], col[3], on and 0.95 or 0.30)
        end
        if item.label then
            setTextColor(item.label, on and pal.textSecondary or pal.textMuted, on and 0.95 or 0.45)
        end
    end
end

function UI.ApplyTheme()
    if UI._applyingTheme then return end
    UI._applyingTheme = true
    local pal = getPalette()
    if UI.banner then
        applySurface(UI.banner, "glass_r8", { pal.accentOrange[1], pal.accentOrange[2], pal.accentOrange[3], 0.16 }, false)
        setTextColor(UI.banner.label, pal.text)
    end
    if UI.filterSummaryFs then
        setTextColor(UI.filterSummaryFs, pal.textSecondary)
    end
    for _, fs in ipairs(UI._textLabels or {}) do
        setTextColor(fs, fs._isMutedLabel and pal.textSecondary or pal.text)
    end
    for _, view in pairs(UI.views) do
        for _, card in ipairs(view.kpis or {}) do styleKpiCard(card, pal) end
        if view.topCard then applySurface(view.topCard, "glass_r10", pal.cardBg, false) end
        if view.tsmSummary and view.tsmSummary.ApplyTheme then view.tsmSummary:ApplyTheme(pal) end
        if view.wealthLegendItems then paintWealthLegend(view, pal) end
        if view.cardDivider then
            view.cardDivider:SetColorTexture(pal.separator[1], pal.separator[2], pal.separator[3], (pal.separator[4] or 0.45) * 0.55)
        end
        if view.footerBar and view.footerBar.ApplyTheme then view.footerBar:ApplyTheme(pal) end
        if view.inventoryFooterBar and view.inventoryFooterBar.ApplyTheme then view.inventoryFooterBar:ApplyTheme(pal) end
        if view.toolbar then applySurface(view.toolbar, "glass_r8", pal.cardBg, false) end
        if view.pageLabel then setTextColor(view.pageLabel, pal.textSecondary) end
        if view.footer then setTextColor(view.footer, pal.textSecondary) end
        if view.feed then setTextColor(view.feed, pal.textSecondary) end
        if view.secHdr then setTextColor(view.secHdr, pal.text) end
        if view.pushHdr then setTextColor(view.pushHdr, pal.text) end
        if view.recipeHdr then setTextColor(view.recipeHdr, pal.text) end
        if view.detail then
            applySurface(view.detail, "glass_r16", pal.cardBg, pal.borderStrong)
            setTextColor(view.detail.title, pal.text)
            setTextColor(view.detail.body, pal.textSecondary)
        end
    end
    for _, tbl in ipairs(UI._styledTables) do
        styleTableChrome(tbl, pal)
        if tbl.updateHeaders then tbl.updateHeaders() end
        if tbl.scrollBox and tbl.scrollBox.ForEachFrame then
            tbl.scrollBox:ForEachFrame(function(r)
                if r.data then styleRow(r, r.data, tbl, pal) end
            end)
        end
    end
    for _, btn in ipairs(UI._actionButtons) do styleActionButton(btn, pal) end
    if UI.modal then
        applySurface(UI.modal, "glass_r16", pal.cardBg, pal.borderStrong)
        setTextColor(UI.modal.title, pal.text)
    end
    if UI.ApplyPortfolioAuditTheme then UI.ApplyPortfolioAuditTheme(pal) end
    if UI.ApplyLegacyLedgerMergeTheme then UI.ApplyLegacyLedgerMergeTheme(pal) end
    if UI.ApplyServiceModalsTheme then UI.ApplyServiceModalsTheme(pal) end
    local ledView = UI.views.an_ledger
    if ledView then
        local activePreset = db().anLedgerPreset or "all"
        for _, b in ipairs(ledView.presetBtns or {}) do
            stylePillToggle(b, b._presetKey == activePreset, pal)
        end
        if ledView.servicesBtn then
            stylePillToggle(ledView.servicesBtn, activePreset == "services", pal)
        end
        if ledView.pendingServicesBtn then
            stylePillToggle(ledView.pendingServicesBtn, ledView.pendingServicesBtn._hasPending == true, pal)
        end
    end
    if UI._charPickerMenu then
        applySurface(UI._charPickerMenu, "glass_r12", pal.cardBg, pal.borderStrong)
        if UI._charPickerMenu._titleFs then setTextColor(UI._charPickerMenu._titleFs, pal.text) end
    end
    styleSubBar(pal)
    local a = app()
    UI._applyingTheme = false
    local pVis = a and a.panel and ((a.panel.IsVisible and a.panel:IsVisible()) or (not a.panel.IsVisible and a.panel.IsShown and a.panel:IsShown()))
    if pVis and type(a.activeTab) == "string" and a.activeTab:sub(1, 3) == "an_" then
        UI.Refresh(a.activeTab, UI.content, a.ui and a.ui.statusText)
    end
end

local function registerContentWidget()
    if UI._widgetRegistered or not UI.content then return end
    UI._themeHooked = true
    local h = H()
    if h and h.Theme and type(h.Theme.RegisterWidget) == "function" then
        UI._widgetRegistered = true
        h.Theme.RegisterWidget(UI.content, function() UI.ApplyTheme() end)
    end
    if not UI._currencyHooked and h and h.Theme and type(h.Theme.OnCurrencyChanged) == "function" then
        UI._currencyHooked = true
        h.Theme.OnCurrencyChanged(function()
            local a = app()
            local activeTab = a and a.activeTab
            local isAnTab = type(activeTab) == "string" and activeTab:sub(1, 3) == "an_"
            local pVis = a and a.panel and ((a.panel.IsVisible and a.panel:IsVisible()) or (not a.panel.IsVisible and a.panel.IsShown and a.panel:IsShown()))
            if isAnTab and pVis then
                refresh()
            else
                for key, v in pairs(UI.views) do
                    if v and ((v.IsVisible and v:IsVisible()) or (not v.IsVisible and v.IsShown and v:IsShown())) then
                        UI.Refresh(key, UI.content and UI.content:GetParent())
                        break
                    end
                end
            end
            if UI.pendingServiceModal and UI.pendingServiceModal.IsShown and UI.pendingServiceModal:IsShown() then
                if UI.ShowPendingServices then UI.ShowPendingServices() end
            end
            if UI.manualServiceModal and UI.manualServiceModal.IsShown and UI.manualServiceModal:IsShown() then
                if UI.ShowManualServiceLink then UI.ShowManualServiceLink(UI.manualServiceModal._seedRow) end
            end
            local itView = UI.views.an_items
            if itView and itView.detail and itView.detail.IsShown and itView.detail:IsShown() and UI.detailKey then
                if UI.ShowItemDetail then UI.ShowItemDetail(UI.detailKey) end
            end
        end)
    end
end

local function notice(tab, data)
    local disabled = {}
    for kind, paused in pairs(ledger().stats and ledger().stats.disabled or {}) do if paused then disabled[#disabled + 1] = kind end end
    table.sort(disabled)
    local warning
    if #disabled > 0 then warning = "Capture paused: " .. table.concat(disabled, ", ") .. " (click to reset)"
    elseif ns.Store.EstimateBytes() >= 3 * 1024 * 1024 then warning = "Ledger size > 3 MB"
    elseif tab == "an_portfolio" and type(data) == "table" then
        if type(data.mailOverflow) == "table" and #data.mailOverflow > 0 then
            local ov = data.mailOverflow[1]
            local more = (#data.mailOverflow > 1) and (" (+" .. tostring(#data.mailOverflow - 1) .. " more)") or ""
            warning = string.format("Mailbox overflow (%d/%d shown) on %s%s - collect mail to restore full visibility",
                tonumber(ov.visible) or 0, tonumber(ov.total) or 0, tostring(ov.charShort or ov.char or ""), more)
        elseif type(data.mailUnreadHints) == "table" and #data.mailUnreadHints > 0 then
            local uh = data.mailUnreadHints[1]
            local more = (#data.mailUnreadHints > 1) and (" (+" .. tostring(#data.mailUnreadHints - 1) .. " more)") or ""
            warning = string.format("Unread mail pending on %s%s - open mailbox to settle cleared AH listings",
                tostring(uh.charShort or uh.char or ""), more)
        end
    end
    UI.banner:SetShown(warning ~= nil); UI.banner.label:SetText(warning or "")
    UI.resetBar:ClearAllPoints()
    UI.resetBar:SetPoint("TOPLEFT", 0, warning and -26 or 0)
    UI.resetBar:SetPoint("TOPRIGHT", 0, warning and -26 or 0)
    UI.content:ClearAllPoints(); UI.content:SetPoint("TOPLEFT", 0, warning and -56 or -30); UI.content:SetPoint("BOTTOMRIGHT", 0, 0)
    return warning
end

function UI.Refresh(tab, container, status)
    local pal = getPalette()
    if not UI.content then
        UI.content = CreateFrame("Frame", nil, container)
        UI.resetBar = CreateFrame("Frame", nil, container)
        UI.resetBar:SetHeight(30)
        UI.resetButton = H().Theme.CreatePlateButton(UI.resetBar, "Reset Filters", 106, 24,
            { variant = "secondary", pill = true, fontSize = 11 })
        UI.resetButton:SetPoint("RIGHT", -6, 0)
        UI.resetButton:SetScript("OnClick", UI.ResetFilters)
        UI.filtersButton = H().Theme.CreatePlateButton(UI.resetBar, "Filters", 78, 24, {
            variant = "secondary",
            pill = true,
            fontSize = 11,
            icon = H().Theme.ASSETS and H().Theme.ASSETS.icon_bars,
            iconSize = 11,
        })
        UI.filtersButton:SetPoint("RIGHT", UI.resetButton, "LEFT", -6, 0)
        UI.filtersButton:SetScript("OnClick", function(self)
            local a = H() and H().app
            if a and a.toggleScreenFilters then a.toggleScreenFilters(self) end
        end)
        if H() and H().Theme and H().Theme.CreatePlateButton then
            UI.portfolioAuditBtn = H().Theme.CreatePlateButton(UI.resetBar, "Audit & Sync", 98, 24,
                { variant = "secondary", pill = true, fontSize = 11 })
            UI.portfolioAuditBtn:SetPoint("RIGHT", UI.filtersButton, "LEFT", -6, 0)
            UI.portfolioAuditBtn:SetScript("OnClick", function()
                if UI.ShowPortfolioAudit then UI.ShowPortfolioAudit() end
            end)
            UI.portfolioAuditBtn:Hide()
        end
        UI.banner = CreateFrame("Button", nil, container)
        UI.banner:SetPoint("TOPLEFT", 0, 0); UI.banner:SetPoint("TOPRIGHT", 0, 0); UI.banner:SetHeight(22)
        applySurface(UI.banner, "glass_r8", { pal.accentOrange[1], pal.accentOrange[2], pal.accentOrange[3], 0.16 }, false)
        UI.banner.label = text(UI.banner, "", -5, 11)
        UI.banner:SetScript("OnClick", function() ns.Store.ResetErrors(); refresh() end)
        UI.filterSummaryFs = UI.resetBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        UI.filterSummaryFs:SetPoint("LEFT", UI.resetBar, "LEFT", 8, 0)
        UI.filterSummaryFs:SetJustifyH("LEFT")
        UI.filterSummaryFs:SetWordWrap(false)
        applyFont(UI.filterSummaryFs, 11, "regular")
        setTextColor(UI.filterSummaryFs, pal.textSecondary)
        UI.filterSummaryFs:SetText("")
        registerContentWidget()
    end
    styleSubBar(pal)
    local warning = notice()
    if UI.portfolioAuditBtn then UI.portfolioAuditBtn:SetShown(tab == "an_portfolio") end
    if UI._lastRefreshTab ~= tab then
        if UI.modal and UI.modal.Hide then UI.modal:Hide() end
        if UI.pendingServiceModal and UI.pendingServiceModal.Hide then UI.pendingServiceModal:Hide() end
        if UI.manualServiceModal and UI.manualServiceModal.Hide then UI.manualServiceModal:Hide() end
        UI._lastRefreshTab = tab
    end
    for key, view in pairs(UI.views) do view:SetShown(key == tab) end
    if not ({ an_overview = true, an_ledger = true, an_items = true, an_portfolio = true, an_invest = true, an_writs = true })[tab] then return end
    local wasNew = (UI.views[tab] == nil)
    local view, filters = ensureView(tab), UI.Filters()
    view:Show()
    if UI.filterSummaryFs then
        local parts = {}
        local hasSingleChar = (filters.char and filters.char ~= "all")
        local charSummary = hasSingleChar and ("Char: " .. shortChar(filters.char)) or "Char: All"
        if type(filters.chars) == "table" and next(filters.chars) then
            local n = 0
            for _, v in pairs(filters.chars) do if v == true then n = n + 1 end end
            if n > 0 then
                charSummary = hasSingleChar and (charSummary .. " (+" .. tostring(n) .. " multi)") or ("Chars: " .. tostring(n) .. " selected")
            end
        end
        parts[#parts + 1] = charSummary
        parts[#parts + 1] = selectedLabel(PERIODS, filters.period)
        if filters.knownCostOnly then
            if tab == "an_items" then
                parts[#parts + 1] = "Known Cost Only"
            elseif tab == "an_overview" then
                parts[#parts + 1] = "Top Items: Known Cost Only"
            end
        end
        if tab == "an_items" and filters.source then
            parts[#parts + 1] = "Src: " .. tostring(filters.source)
        end
        if tab == "an_ledger" and filters.ledgerPreset and filters.ledgerPreset ~= "all" then
            parts[#parts + 1] = LEDGER_PRESET_NAMES[filters.ledgerPreset] or tostring(filters.ledgerPreset)
        end
        setTextColor(UI.filterSummaryFs, pal.textSecondary)
        UI.filterSummaryFs:SetText(table.concat(parts, "  ·  "))
    end
    -- Transaction type and zone controls apply to the ledger only.
    if tab ~= "an_ledger" then filters.type, filters.zone = "all", "all" end
    if tab ~= "an_overview" and tab ~= "an_items" then filters.knownCostOnly = false end
    local data
    if tab == "an_ledger" and ns.Model.QueryLedger then
        local selectedChars = {}
        for char, selected in pairs(filters.chars or {}) do if selected == true then selectedChars[#selectedChars + 1] = char end end
        table.sort(selectedChars)
        local scope = table.concat({ tostring(filters.char), table.concat(selectedChars, ","), tostring(filters.period), tostring(filters.type), tostring(filters.zone),
            tostring(filters.search), tostring(filters.source), tostring(filters.faction), tostring(filters.prof), tostring(filters.group),
            tostring(filters.minRarity), tostring(filters.coalesce), tostring(filters.ledgerPreset), tostring(filters.limit) }, "|")
        if UI._ledgerScope ~= scope then db().anLedgerOffset = 0; filters.page = 0; UI._ledgerScope = scope end
        data = ns.Model.QueryLedger(filters, filters.page, filters.limit)
        data.rows = data.rows or {}
        local totalMatched = tonumber(data.totalMatched) or 0
        local lim = math.max(1, tonumber(data.limit) or tonumber(filters.limit) or 500)
        local curPage = tonumber(filters.page) or 0
        if curPage > 0 and #data.rows == 0 and (curPage >= totalMatched or (filters.coalesce == true and data.cursor ~= nil)) then
            local clamped = totalMatched > 0 and math.max(0, math.floor((totalMatched - 1) / lim) * lim) or 0
            if clamped >= curPage then clamped = 0 end
            db().anLedgerOffset = clamped
            filters.page = clamped
            if totalMatched > 0 then
                data = ns.Model.QueryLedger(filters, filters.page, filters.limit)
                data.rows = data.rows or {}
                if #data.rows == 0 and clamped > 0 then
                    db().anLedgerOffset = 0
                    filters.page = 0
                    data = ns.Model.QueryLedger(filters, 0, filters.limit)
                    data.rows = data.rows or {}
                end
            else
                data.cursor = 0
            end
        end
    elseif tab == "an_portfolio" and (db().anPortfolioView or "breakdown") == "inventory" then
        data = {}
    else data = ns.Model.Compute(tab:sub(4), filters) end

    if tab == "an_overview" then
        local metrics = data.kpis or data
        for i, key in ipairs({ "profit", "sales", "purchases", "wealthChange" }) do
            local signed = (key == "profit" or key == "wealthChange")
            local val = tonumber(metrics[key]) or 0
            view.kpis[i].value:SetJustifyH("RIGHT")
            view.kpis[i].value:SetText(money(val, signed))
            local dailyKey = ({ profit="avgDailyProfit", sales="avgDailySales", purchases="avgDailyPurchases" })[key]
            if dailyKey then
                local dv = tonumber(metrics[dailyKey]) or 0
                view.kpis[i].value:SetText(view.kpis[i].value:GetText() .. "|n|cff" .. pal.hexMuted .. "Avg/Day|r " .. money(dv))
                if view.kpis[i].sub then view.kpis[i].sub:SetText("") end
            elseif view.kpis[i].sub then
                view.kpis[i].sub:SetText(selectedLabel(PERIODS, filters.period))
            end
        end
        local sale, buy = data.topSingleSale or {}, data.topSingleBuy or {}
        local function delta(val) return val == nil and "n/a" or string.format("%+.1f%%", val) end
        view.kpis[1].tip = "Previous period: " .. money(metrics.prevProfit or 0) .. " | Change: " .. delta(metrics.profitDeltaPct) ..
            " | Top Sale: " .. tostring(sale.name or "-") .. " " .. money(sale.total or 0) ..
            " | Deposits Lost: " .. money(metrics.depLost or 0)
        view.kpis[2].tip = "Previous period: " .. money(metrics.prevSales or 0) .. " | Change: " .. delta(metrics.salesDeltaPct) ..
            " | Top Sale: " .. tostring(sale.name or "-") .. " to " .. tostring(sale.buyer or "-")
        view.kpis[3].tip = "Previous period: " .. money(metrics.prevPurchases or 0) .. " | Change: " .. delta(metrics.purchasesDeltaPct) ..
            " | Top Buy: " .. tostring(buy.name or "-") .. " from " .. tostring(buy.seller or "-")
        view.kpis[4].tip = "52-week high: " .. money(metrics.high52w or 0) .. " | low: " .. money(metrics.low52w or 0) ..
            " | Deposits Lost: " .. money(metrics.depLost or 0) ..
            " | Loot Value: " .. money(metrics.lootValue or 0) ..
            " | Unexplained Gold: " .. money(metrics.unexplained or 0, true)
        view.profit:SetData(data.profitByDay)
        local todayPoints = filters.period == "today" and intradayRows(data.intradayWealth) or nil
        local wTitle = todayPoints and "Today's Wealth (Intraday)" or "Total Wealth"
        view.wealth._fullTitle = wTitle
        wealthData(view.wealth, todayPoints or data.wealth, wTitle)
        if view.wealth._afterLayout then view.wealth._afterLayout(view.wealth, view.wealth:GetWidth()) end
        paintWealthLegend(view, pal)
        if view.periodBtns then
            local activeP = filters.period or "30d"
            for _, b in ipairs(view.periodBtns) do
                stylePillToggle(b, b._periodKey == activeP, pal)
            end
        end
        if view.tsmSummary and view.tsmSummary.Update then
            view.tsmSummary:Update(data, pal)
        end
        local hasNonZeroProfit = false
        for _, r in ipairs(data.top or {}) do
            if (tonumber(r.profit) or 0) ~= 0 then hasNonZeroProfit = true; break end
        end
        local topPredicate = hasNonZeroProfit and function(r) return (tonumber(r.profit) or 0) ~= 0 end or nil
        local topShown = setRows(view.table, data.top, topPredicate, 5)
        local feedHost = view.topTablePane or view.topCard or view
        local feedW = math.max(200, ((feedHost.GetWidth and feedHost:GetWidth()) or 508) - 28)
        view.feed = view.feed or text(feedHost, "", -48, 12); view.feed:ClearAllPoints(); view.feed:SetPoint("TOPLEFT", feedHost, "TOPLEFT", 14, -48)
        view.feed:SetSize(feedW, 220); view.feed:SetJustifyH("LEFT")
        local feedLines = {}
        local showingFeed = db().anShowActivity == true
        if showingFeed then
            for i, entry in ipairs(data.activityFeed or {}) do
                if i > 7 then break end
                feedLines[#feedLines + 1] = tostring(entry.day) .. " " .. tostring(entry.charShort or entry.char) ..
                    " sold " .. num(entry.soldQty) .. " / bought " .. num(entry.boughtQty) .. " / net " ..
                    (entry.netGold ~= nil and money(entry.netGold, true) or "-")
            end
            local hintLines = {}
            for i,row in ipairs(data.top or {}) do
                if i>3 then break end
                if row.itemID and ns.Model.GetSaleHint then
                    local ok,hint=pcall(ns.Model.GetSaleHint,row.itemID)
                    if ok and hint then hintLines[#hintLines+1]=tostring(row.name or row.itemName or row.itemID)..": "..
                        tostring(hint.action or "hold").." - "..tostring(hint.reason or "").." (expires "..num(hint.expSinceSale)..
                        (hint.isSlowing and ", slowing" or "")..")" end
                end
            end
            if #hintLines > 0 then
                feedLines[#feedLines+1]="Sale Hints:"
                for _, ln in ipairs(hintLines) do feedLines[#feedLines+1] = ln end
            end
            local logLines = {}
            if ns.Model.QueryLedger then
                local logFilters={}; for k,v in pairs(filters) do logFilters[k]=v end
                logFilters.types={AUCTION_LOG=true}; logFilters.coalesce=false
                local ok,result=pcall(ns.Model.QueryLedger,logFilters,0,5)
                for i,row in ipairs(ok and result and result.rows or {}) do
                    if i>5 then break end
                    local extra=row.extra or {}; local actionText=extra.action or extra.operation or row.type or "Auction"
                    local reason=extra.reason or extra.message or ""
                    logLines[#logLines+1]=tostring(row.charShort or row.char or "").." "..tostring(actionText)..
                        (reason~="" and (": "..tostring(reason)) or "")
                end
            end
            if #logLines > 0 then
                feedLines[#feedLines+1]="Recent Auctioning Activity:"
                for _, ln in ipairs(logLines) do feedLines[#feedLines+1] = ln end
            end
            if #feedLines == 0 then
                feedLines[1] = "No session activity recorded for " .. selectedLabel(PERIODS, filters.period) .. "."
            end
        end
        view.feed:SetText(showingFeed and ("Session Activity\n" .. table.concat(feedLines, "\n")) or "")
        if view.feed.Show and view.feed.Hide then
            if showingFeed then view.feed:Show() else view.feed:Hide() end
        end
        if view.secHdr then
            view.secHdr:SetText(showingFeed and "Session Activity" or "Top 5 Running Items")
        end
        view.table:SetShown(not showingFeed)
        setTableEmptyState(view.table, (not showingFeed and #(topShown or {}) == 0)
            and ("No profitable items recorded for " .. selectedLabel(PERIODS, filters.period) .. ".") or nil, false)
        if not view.activityBtn then
            view.activityBtn = action(view.topTablePane or view.topCard or view, "Session Activity", 300, -12, function() db().anShowActivity = not db().anShowActivity; refresh() end, 112)
            view.activityBtn:ClearAllPoints()
            view.activityBtn:SetPoint("TOPRIGHT", view.topTablePane or view.topCard or view, "TOPRIGHT", -14, -12)
        end
        stylePillToggle(view.activityBtn, showingFeed, pal)
    elseif tab == "an_ledger" then
        UI.lastLedgerRows = data.rows
        setRows(view.table, data.rows)
        setTableEmptyState(view.table, (#(data.rows or {}) == 0)
            and ("No ledger entries match the current filters for " .. selectedLabel(PERIODS, filters.period) .. ".") or nil, true)
        local totals = data.totals or {}
        local presetKey = filters.ledgerPreset or "all"
        local inflow = tonumber(totals.inflow) or 0
        local outflow = tonumber(totals.outflow) or 0
        local purchaseSpend = outflow + (tonumber(totals.bidWonSpend) or 0)
        local realized = totals.profit ~= nil and tonumber(totals.profit) or (tonumber(totals.net) or 0)
        local netFlow = tonumber(totals.net) or 0
        local fee = tonumber(totals.fee) or 0
        local salesCogs = tonumber(totals.salesCogs) or 0
        local salesGross = tonumber(totals.salesGross) or 0
        view.kpis[1].value:SetJustifyH("RIGHT")
        view.kpis[1].value:SetText(money(inflow))
        view.kpis[1].sub:SetText(num(data.totalMatched) .. " matched entries")
        view.kpis[2].value:SetJustifyH("RIGHT")
        view.kpis[2].value:SetText(money(realized, true))
        view.kpis[2].sub:SetJustifyH("RIGHT")
        view.kpis[2].sub:SetText("Net cashflow " .. money(netFlow, true))
        view.kpis[3].value:SetJustifyH("RIGHT")
        view.kpis[3].value:SetText(money(presetKey == "purchases" and purchaseSpend or outflow))
        view.kpis[3].sub:SetJustifyH("RIGHT")
        view.kpis[3].sub:SetText("AH fees " .. money(fee))
        if salesCogs > 0 then
            local roi = realized / salesCogs * 100
            local hex = roi >= 0 and pal.hexGreen or pal.hexRed
            view.kpis[4].value:SetText("|cff" .. hex .. string.format("%+.1f%%", roi) .. "|r")
            view.kpis[4].sub:SetText("Return on COGS")
            if view.kpis[4].badge and view.kpis[4].badge.SetVariant then
                view.kpis[4]._badgeVariant = roi >= 0 and "pos" or "hot"
                view.kpis[4]._badgeText = roi >= 0 and "+ROI" or "-ROI"
                view.kpis[4].badge.SetVariant(view.kpis[4]._badgeVariant, view.kpis[4]._badgeText)
                view.kpis[4].badge.frame:Show()
            end
        elseif salesGross > 0 then
            local margin = realized / salesGross * 100
            local hex = margin >= 0 and pal.hexGreen or pal.hexRed
            view.kpis[4].value:SetText("|cff" .. hex .. string.format("%+.1f%%", margin) .. "|r")
            view.kpis[4].sub:SetText("Net margin")
            if view.kpis[4].badge and view.kpis[4].badge.SetVariant then
                view.kpis[4]._badgeVariant = margin >= 0 and "pos" or "hot"
                view.kpis[4]._badgeText = margin >= 0 and "+MARGIN" or "-MARGIN"
                view.kpis[4].badge.SetVariant(view.kpis[4]._badgeVariant, view.kpis[4]._badgeText)
                view.kpis[4].badge.frame:Show()
            end
        else
            view.kpis[4].value:SetText("|cff" .. pal.hexMuted .. "-|r")
            view.kpis[4].sub:SetText("No sales in period")
            if view.kpis[4].badge then view.kpis[4].badge.frame:Hide() end
        end

        local offset, limit = tonumber(data.cursor) or (filters.page or 0), tonumber(data.limit) or filters.limit or 500
        local totalCount = tonumber(data.totalMatched) or 0
        view._ledgerTotalMatched = totalCount
        local pageNum=math.floor(offset/math.max(1,limit))+1
        local pageTotal=math.max(1,math.ceil(totalCount/math.max(1,limit)))
        view.pageLabel:SetText("Page " .. tostring(pageNum) .. " of " .. tostring(pageTotal) .. " · Total " .. num(totalCount))
        view.prev:SetEnabled(offset > 0); view.next:SetEnabled(data.hasMore == true)
        if view.presetBtns then
            for _, b in ipairs(view.presetBtns) do
                stylePillToggle(b, b._presetKey == presetKey, pal)
            end
        end
        local pending = (ns.Model and ns.Model.FindPendingServices) and ns.Model.FindPendingServices() or {}
        if view.servicesBtn then
            stylePillToggle(view.servicesBtn, presetKey == "services", pal)
        end
        if view.pendingServicesBtn then
            view.pendingServicesBtn._hasPending = (#pending > 0)
            view.pendingServicesBtn:SetText("Pending Services (" .. tostring(#pending) .. ")")
            stylePillToggle(view.pendingServicesBtn, #pending > 0, pal)
        end
        local goldHex = (pal.mode == "light") and "9a6700" or "ffd100"
        if presetKey == "sales" then
            view.footer:SetText("|cff" .. goldHex .. num(totals.qty) .. "|r Items Sold:  " .. money(inflow))
        elseif presetKey == "purchases" then
            view.footer:SetText("|cff" .. goldHex .. num(totals.qty) .. "|r Items Bought:  " .. money(purchaseSpend))
        elseif presetKey == "craft" then
            local craftQty = totals.craftQty ~= nil and (tonumber(totals.craftQty) or 0) or (tonumber(totals.qty) or 0)
            local craftCost = totals.craftCogs ~= nil and (tonumber(totals.craftCogs) or 0) or (tonumber(totals.cogs) or 0)
            local deBroken = tonumber(totals.deBrokenQty) or 0
            local deRecv = tonumber(totals.deReceiveQty) or 0
            local destroyQty = tonumber(totals.destroyQty) or 0
            local craftParts = { "|cff" .. goldHex .. num(craftQty) .. "|r Crafted  |  Craft Cost: " .. money(craftCost) }
            if deBroken > 0 or deRecv > 0 then
                craftParts[#craftParts + 1] = "DE: |cff" .. goldHex .. num(deBroken) .. "|r broken -> |cff" .. goldHex .. num(deRecv) .. "|r mats"
            end
            if destroyQty > 0 then
                craftParts[#craftParts + 1] = "Destroyed: |cff" .. goldHex .. num(destroyQty) .. "|r"
            end
            view.footer:SetText(table.concat(craftParts, "  |  "))
        elseif presetKey == "trade" then
            view.footer:SetText("Trades: |cff" .. goldHex .. num(data.totalMatched) .. "|r  ·  Qty: " .. num(totals.qty) ..
                "  ·  Inflow: " .. money(inflow, true) .. "  ·  Outflow: " .. money(-outflow, true) .. "  ·  Net: " .. money(netFlow, true))
        elseif presetKey == "services" then
            view.footer:SetText("Services: |cff" .. goldHex .. num(data.totalMatched) .. "|r  |  Fees: " .. money(inflow) ..
                "  |  Costs: " .. money(totals.cogs or 0) .. "  |  Profit: " .. money(realized, true) .. "  |  Net: " .. money(netFlow, true))
        elseif presetKey == "loot" then
            view.footer:SetText("|cff" .. goldHex .. num(totals.qty) .. "|r Items Looted / Gathered")
        elseif presetKey == "expired" then
            view.footer:SetText("|cff" .. goldHex .. num(totals.qty) .. "|r Items Expired")
        elseif presetKey == "cancelled" then
            view.footer:SetText("|cff" .. goldHex .. num(totals.qty) .. "|r Items Cancelled")
        elseif presetKey == "expiredCancelled" then
            view.footer:SetText("|cff" .. goldHex .. num(totals.qty) .. "|r Items Expired / Cancelled")
        else
            view.footer:SetText("Matched: |cff" .. goldHex .. num(data.totalMatched) .. "|r  ·  Qty: " .. num(totals.qty) ..
                "  ·  Inflow: " .. money(inflow, true) .. "  ·  Outflow: " .. money(-outflow, true) .. "  ·  Net: " .. money(netFlow, true))
        end
        view.preset:SetText("Preset: " .. (LEDGER_PRESET_NAMES[presetKey] or "All"))
    elseif tab == "an_items" then
        if wasNew and (next(db().anItemOptional or {}) or next(db().anItemHidden or {})) then
            UI.RebuildItemColumns(true)
        end
        local mode = db().anItemMode or "profit"
        local visible, totals = {}, {qtySold=0,qtyBought=0,gross=0,spent=0,fee=0,cogs=0,depLost=0,profit=0}
        for _, r in ipairs(data.rows or {}) do
            if (mode ~= "slowing" or r.isSlowing) and (mode ~= "relists" or (r.expired or 0) + (r.cancelled or 0) > 0)
                and (mode ~= "sales" or (r.sold or 0) > 0) and (mode ~= "purchases" or (r.bought or 0) > 0) then
                local display={}; for k,v in pairs(r) do display[k]=v end
                visible[#visible+1]=display
                totals.qtySold=totals.qtySold+(r.sold or 0); totals.qtyBought=totals.qtyBought+(r.bought or 0)
                for _,k in ipairs({"gross","spent","fee","cogs","depLost","profit"}) do totals[k]=totals[k]+(r[k] or 0) end
            end
        end
        local activeCols = {}
        if view.table and view.table.columns then
            for _, c in ipairs(view.table.columns) do
                if c and c.key then activeCols[c.key] = true end
            end
        end
        local hostApi = H()
        local needMarket = (activeCols.market == true) and hostApi and (hostApi.GetCanonicalItemPrice or hostApi.GetItemMarketPrice)
        local needCraft = (activeCols.craftCost == true) and hostApi and hostApi.RECIPES_BY_OUTPUT and hostApi.ComputeCraftCost
        if (needMarket or needCraft) and #visible > 0 then
            local evalStarted = false
            if type(hostApi.BeginEval) == "function" then
                evalStarted = pcall(hostApi.BeginEval, hostApi.app and hostApi.app.getUIPriceBank and hostApi.app.getUIPriceBank())
            end
            local econKey = filters.econ
            pcall(function()
                for _, r in ipairs(visible) do
                    if needMarket then
                        if hostApi.GetCanonicalItemPrice then
                            local ok, can = pcall(hostApi.GetCanonicalItemPrice, r.itemID, econKey)
                            if ok and type(can) == "table" and can.price then
                                r.market = can.price
                            elseif hostApi.GetItemMarketPrice and not (ok and type(can) == "table" and can.isAbsent) then
                                local okM, value = pcall(hostApi.GetItemMarketPrice, r.itemID)
                                if okM then r.market = value end
                            end
                        elseif hostApi.GetItemMarketPrice then
                            local ok, value = pcall(hostApi.GetItemMarketPrice, r.itemID)
                            if ok then r.market = value end
                        end
                    end
                    if needCraft then
                        local list = hostApi.RECIPES_BY_OUTPUT[r.itemID]
                        local recipe = list and (list.reagents and list or list[1])
                        if recipe then
                            local ok, value = pcall(hostApi.ComputeCraftCost, recipe.reagents, recipe.numMade, r.itemID)
                            if ok then r.craftCost = value end
                        end
                    end
                end
            end)
            if evalStarted and type(hostApi.EndEval) == "function" then
                pcall(hostApi.EndEval)
            end
        end
        UI.lastItemRows=setRows(view.table, visible, nil, nil, true)
        if view.preset then stylePillToggle(view.preset, mode == "profit" or mode == "turnaround", pal) end
        if view.sales then stylePillToggle(view.sales, mode == "sales", pal) end
        if view.purchases then stylePillToggle(view.purchases, mode == "purchases", pal) end
        if view.expired then stylePillToggle(view.expired, mode == "relists", pal) end
        if view.slow then stylePillToggle(view.slow, mode == "slowing", pal) end
        local emptyMsg = nil
        if #visible == 0 then
            if filters.knownCostOnly then
                emptyMsg = "No items with known cost basis in this period.\nUncheck 'Known Cost Only' in Filters or click 'Reset Filters' to show all items."
            else
                emptyMsg = "No items match the current filters for " .. selectedLabel(PERIODS, filters.period) .. "."
            end
        end
        setTableEmptyState(view.table, emptyMsg, true)
        local goldHex = (pal.mode == "light") and "9a6700" or "ffd100"
        view.footer:SetText("Sold: |cff" .. goldHex .. num(totals.qtySold) .. "|r  ·  Bought: |cff" .. goldHex .. num(totals.qtyBought) .. "|r  ·  Gross: " ..
            money(totals.gross) .. "  ·  Spent: " .. money(totals.spent) .. "  ·  Profit: " .. money(totals.profit, true))
        local gKey = db().anGroupBy or "base"
        view.group:SetText("Group: " .. (GROUP_BY_LABELS[gKey] or tostring(gKey)))
        view.source:SetText("Source: " .. tostring(db().anSource or "All"))
        view.faction:SetText("Faction: " .. tostring(db().anFaction or "All"))
        if UI.detailKey and view.detail and view.detail:IsShown() then UI.ShowItemDetail(UI.detailKey) end
    elseif tab == "an_portfolio" then
        warning = notice("an_portfolio", data)
        local pMode = db().anPortfolioView or "breakdown"
        local showSummaryTop = (pMode ~= "inventory")
        for _, card in ipairs(view.kpis or {}) do card:SetShown(showSummaryTop) end
        if view.wealth then view.wealth:SetShown(showSummaryTop) end
        if showSummaryTop then
            for i, key in ipairs({ "latestTotal", "latestGold", "latestItems", "latestListed" }) do
                view.kpis[i].value:SetJustifyH("RIGHT")
                view.kpis[i].value:SetText(money(data[key]))
                if view.kpis[i].sub then view.kpis[i].sub:SetText(selectedLabel(PORTFOLIO_VIEWS, pMode)) end
            end
            local invTip = string.format("Bags: %s | Bank: %s | Mail: %s | Gear: %s\nSoulbound and equipped items are valued at vendor sell price.",
                money(data.latestBags or 0), money(data.latestBank or 0), money(data.latestMail or 0), money(data.latestGear or 0))
            if type(data.mailOverflow) == "table" and #data.mailOverflow > 0 then
                local ov = data.mailOverflow[1]
                invTip = invTip .. string.format("\nMailbox overflow (%d/%d shown) on %s.", tonumber(ov.visible) or 0, tonumber(ov.total) or 0, tostring(ov.charShort or ov.char or ""))
            end
            view.kpis[3].tip = invTip
            if (data.latestListedAsk or 0) > 0 then
                view.kpis[4].tip = string.format("Est. Market Value: %s | Your Listed Ask: %s\nAuctions are valued at conservative market price (capped against spikes) so inflated listings do not skew wealth.",
                    money(data.latestListed or 0), money(data.latestListedAsk or 0))
            else
                view.kpis[4].tip = "Auctions are valued at conservative market price (capped against spikes) so inflated listings do not skew wealth."
            end
            wealthData(view.wealth, data.series)
        end
        view.breakdownPane:SetShown(pMode == "breakdown")
        view.charsPane:SetShown(pMode == "chars")
        view.inventoryPane:SetShown(pMode == "inventory")
        if pMode == "breakdown" then
            UI.expandedWealth = UI.expandedWealth or { bags = true }
            local st = app().sortState.an_wealth or { col = "total", asc = false }
            local flat = {}
            local grand = math.max(1, data.latestTotal or 0)
            for _, cat in ipairs(data.categories or {}) do
                local exp = UI.expandedWealth[cat.catKey] == true
                local basisSummary = (data.latestTotal or 0) > 0 and (percent((cat.total or 0) / grand) .. " of wealth") or "-"
                flat[#flat + 1] = {
                    isCategory = true, catKey = cat.catKey, title = cat.title, label = cat.title,
                    expanded = exp, itemCount = cat.itemCount or 0,
                    qty = cat.catKey ~= "gold" and (cat.unitCount or 0) or nil,
                    basis = basisSummary, total = cat.total or 0,
                    rawAskTotal = cat.rawAskTotal,
                    mailOverflow = (cat.catKey == "mail") and data.mailOverflow or nil,
                    mailUnreadHints = (cat.catKey == "mail") and data.mailUnreadHints or nil,
                    sharePct = (data.latestTotal or 0) > 0 and ((cat.total or 0) / grand) or nil,
                    rowIndex = #flat + 1,
                }
                if exp and #(cat.items or {}) > 0 then
                    local children = {}
                    for idx, child in ipairs(cat.items) do
                        local copy = {}; for k, v in pairs(child) do copy[k] = v end
                        copy._order = idx; children[#children + 1] = copy
                    end
                    table.sort(children, function(a, b)
                        local av, bv = a[st.col], b[st.col]
                        if av == bv then return a._order < b._order end
                        if av == nil then return false elseif bv == nil then return true end
                        if type(av) ~= type(bv) then av, bv = tostring(av), tostring(bv) end
                        if st.asc then return av < bv end
                        return av > bv
                    end)
                    for _, child in ipairs(children) do
                        child.rowIndex = #flat + 1
                        flat[#flat + 1] = child
                    end
                end
            end
            view.breakdownTable.setRows(flat); view.breakdownTable.updateHeaders()
            setTableEmptyState(view.breakdownTable, (#flat == 0) and "No portfolio wealth snapshot captured yet. Visit bags, bank, or mailbox to populate." or nil, false)
        elseif pMode == "chars" then
            setRows(view.table, data.byChar)
            setTableEmptyState(view.table, (#(data.byChar or {}) == 0) and "No characters captured for the active filters." or nil, true)
        else
            local valSource = db().anInvPriceSource or "market"
            local matrix = ns.Model.GetInventoryMatrix and ns.Model.GetInventoryMatrix({ char = filters.char, chars = filters.chars,
                faction = filters.faction, econ = filters.econ, valSource = valSource,
                wealthMode = (valSource == "market"),
                includeGuild = db().anInvIncludeGuild == true, search = view.inventorySearch:GetText() }) or { rows = {}, totals = {} }
            setRows(view.inventoryTable, matrix.rows)
            setTableEmptyState(view.inventoryTable, (#(matrix.rows or {}) == 0) and "No inventory items match the current search or filters." or nil, true)
            if view.inventoryFooterBar and view.inventoryFooterBar.text then
                local invVal = (matrix.totals and matrix.totals.value) or 0
                local invUnits = (matrix.totals and matrix.totals.units) or 0
                view.inventoryFooterBar.text:SetText("Total Value:  " .. money(invVal) .. "   |cff" .. pal.hexMuted .. "(" .. num(invUnits) .. " items)|r")
            end
            view.inventoryPrice:SetText("Price: " .. (INV_PRICE_LABELS[valSource] or tostring(valSource)))
            view.inventoryGuild:SetText(db().anInvIncludeGuild and "Guild: On" or "Guild: Off")
        end
    elseif tab == "an_invest" then
        setRows(view.pushes, data.pushes)
        setTableEmptyState(view.pushes, (#(data.pushes or {}) == 0) and "No reputation pushes logged yet." or nil, false)
        setRows(view.recipes, data.recipes)
        setTableEmptyState(view.recipes, (#(data.recipes or {}) == 0) and "No recipe investments tracked for the active filters." or nil, true)
    elseif tab == "an_writs" then
        view.kpis[1].value:SetJustifyH("RIGHT")
        view.kpis[1].value:SetText(data.perRep and money(data.perRep) or "No turn-ins logged")
        view.kpis[2].value:SetJustifyH("RIGHT")
        view.kpis[2].value:SetText((data.favorPrice and data.favorPrice > 0) and money(data.favorPrice) or "No crates logged")
        view.kpis[3].value:SetText(num(data.totalWrits)); view.kpis[4].value:SetText(num(data.pendingPouches))
        view.kpis[4].tip = "Estimated pending refunds: " .. money(data.pendingRefundEst)
        local trend = data.trend or {}
        view.trend:SetData(
            { series(trend, "perRep", "Cost / Rep", "blue", true), series(trend, "favorPrice", "Cost / Favor", "green", true) },
            { preserveColor = true, dualAxis = true }
        )
        local tiers = {}; for _, row in ipairs(data.perRepByTier or {}) do tiers[#tiers + 1] = row end
        if (data.totalCrates or 0) > 0 then tiers[#tiers + 1] = { tier = "Waylaid Crates", tierOrder = 999,
            writs = data.totalCrates, rep = data.totalFavor, grossCost = data.totalFavorNetCost,
            refunds = 0, netCost = data.totalFavorNetCost, perRep = data.favorPrice } end
        setRows(view.table, tiers)
        setTableEmptyState(view.table, (#tiers == 0) and "No Craftsman's Writs or Waylaid Crates logged in this period." or nil, true)
    end
    if UI.content and UI.content.GetWidth then
        local cw = tonumber(UI.content:GetWidth()) or 0
        local ch = tonumber(UI.content:GetHeight()) or 0
        local subMode = layoutSubModeFor(tab)
        if cw > 0 and (wasNew or view._layoutWidth ~= cw or view._layoutHeight ~= ch or view._layoutSubMode ~= subMode) then
            UI.Layout(cw, ch)
        end
    end
    if status then status:SetText(warning or ("Analytics | " .. selectedLabel(PERIODS, filters.period) ..
        (data.totalMatched and (" | " .. data.totalMatched .. " matched (latest 500)") or ""))) end
end

function UI.ScheduleRefresh()
    local a = app()
    if a and a._minimized and a.activeTab ~= "bags" then
        local h = H()
        if h and h.MinimizedBar and type(h.MinimizedBar.MarkDirty) == "function" then
            pcall(h.MinimizedBar.MarkDirty)
        end
        return
    end
    local p = a and a.panel
    local pVis = p and ((p.IsVisible and p:IsVisible()) or (not p.IsVisible and p.IsShown and p:IsShown()))
    if not (pVis and type(a.activeTab) == "string" and a.activeTab:sub(1, 3) == "an_") then return end
    UI.refreshGeneration = (UI.refreshGeneration or 0) + 1
    local generation = UI.refreshGeneration
    local function isBusy(aRef)
        return aRef and ((aRef.isBusyDeferringRefresh and aRef.isBusyDeferringRefresh())
            or (aRef.isAuctionCancelBusy and aRef.isAuctionCancelBusy())) and true or false
    end
    local busyNow = isBusy(a)
    local delay = busyNow and 1.5 or 0.5
    local function run(attempts)
        if generation ~= UI.refreshGeneration then return end
        local a2 = app()
        if a2 and a2._minimized and a2.activeTab ~= "bags" then return end
        if isBusy(a2) and (attempts or 0) < 20 then
            if C_Timer and C_Timer.After then
                C_Timer.After(0.5, function() run((attempts or 0) + 1) end)
            end
            return
        end
        local p2 = a2 and a2.panel
        local p2Vis = p2 and ((p2.IsVisible and p2:IsVisible()) or (not p2.IsVisible and p2.IsShown and p2:IsShown()))
        if p2Vis and type(a2.activeTab) == "string" and a2.activeTab:sub(1, 3) == "an_" then refresh() end
    end
    if C_Timer and C_Timer.After then C_Timer.After(delay, function() run(0) end) end
end

function UI.Register()
    if UI.registered or not H() or not app() or not app().ui.makeSidebarDrop then return false end
    createControls()
    styleSubBar(getPalette())
    UI.provider = { controls = UI.controls, sidebarControls = UI.GetSidebarControls, refresh = UI.Refresh, resetFilters = UI.ResetFilters,
        Invalidate = function(kind) if ns.Model and ns.Model.Invalidate then ns.Model.Invalidate(kind) end end,
        Layout = UI.Layout,
        getAverages = function() return ns.Model.Compute("averages", { char = "all", period = "all" }) end,
        GetPriceSource = function(source, itemID, filters) return ns.Model.GetPriceSource(source, itemID, filters) end,
        GetItemStats = function(itemID, filters) return ns.Model.GetItemStats(itemID, filters) end }
    UI.registered = _G.MerchantMasterAPI.RegisterAnalytics(UI.provider)
    ns.Store.onChange = function(row,kind)
        ns.Model.Invalidate(kind)
        local h = H()
        local a = h and h.app
        if a and a._minimized and h.MinimizedBar and type(h.MinimizedBar.MarkDirty) == "function" then
            pcall(h.MinimizedBar.MarkDirty)
        end
        UI.ScheduleRefresh()
        if kind ~= "snapshot" then
            if ns.Inventory and type(ns.Inventory.NotifyOwnershipChange) == "function" then
                pcall(ns.Inventory.NotifyOwnershipChange, "ownership")
            else
                if h then
                    if h.StockBookModel and type(h.StockBookModel.Invalidate) == "function" then
                        pcall(h.StockBookModel.Invalidate)
                    end
                    if h.StockPortfolioModel and type(h.StockPortfolioModel.Invalidate) == "function" then
                        pcall(h.StockPortfolioModel.Invalidate)
                    end
                    if a then
                        if a.stockBookProvider and type(a.stockBookProvider.Invalidate) == "function" then
                            pcall(a.stockBookProvider.Invalidate, "ownership")
                        end
                        if a.stockPortfolioProvider and type(a.stockPortfolioProvider.Invalidate) == "function" then
                            pcall(a.stockPortfolioProvider.Invalidate, "ownership")
                        end
                        if a.watchlistProvider and type(a.watchlistProvider.Invalidate) == "function" then
                            pcall(a.watchlistProvider.Invalidate, "ownership")
                        end
                        if a.armoryProvider and type(a.armoryProvider.OnWearContextChanged) == "function" then
                            pcall(a.armoryProvider.OnWearContextChanged, "ownership")
                        end
                        local p = a.panel
                        local pVis = p and ((p.IsVisible and p:IsVisible()) or (not p.IsVisible and p.IsShown and p:IsShown()))
                        if pVis and not a._minimized and (a.activeTab == "stock_book" or a.activeTab == "stock_portfolio" or a.activeTab == "watchlist") and type(a.scheduleRefresh) == "function" then
                            pcall(a.scheduleRefresh, "ownership")
                        end
                    end
                end
            end
        end
    end
    return UI.registered
end

local function say(message)
    print("|cffffcc55MerchantMaster Analytics:|r " .. message)
end

function UI.Slash(message)
    local rawMsg = (readable(message) and type(message) == "string") and message or ""
    local command = rawMsg:lower():match("^%s*(%S+)") or ""
    if command == "probe" then
        local d = ledger(); d.probe = d.probe or { log = {} }; d.probe.enabled = not d.probe.enabled
        say("Probe " .. (d.probe.enabled and "on" or "off") .. "; " .. #(d.probe.log or {}) .. " entries")
    elseif command == "snapshot" then ns.Capture.QueueWealthSnapshot()
    elseif command == "audit" then if UI.ShowPortfolioAudit then UI.ShowPortfolioAudit() end
    elseif command == "reseterrors" then ns.Store.ResetErrors(); refresh()
    elseif command == "fixitem" then
        local rest = rawMsg:match("^%s*%S+%s+(.+)$") or ""
        local eid, itemSpec = rest:match("^(%S+)%s+(.+)$")
        local targetID, targetName = UI._parseItemSpec(itemSpec)
        if not eid or eid == "" or not targetID or targetID <= 0 then
            say("Usage: /mm fixitem <eid> <itemID|itemLink|itemName> [itemName] (or /mma fixitem)")
            return
        end
        local result = ns.Store.Correct and ns.Store.Correct(eid, {
            action = "edit",
            itemID = targetID,
            extra = targetName and { name = targetName } or nil,
        })
        if result and result.ok ~= false then
            refresh()
            say(string.format("Updated %s -> %s (itemID %d) and rebuilt ledger.", UI._sanitizeWowText(eid, 64), UI._sanitizeWowText(targetName or ("Item #" .. targetID), 128), targetID))
        else
            say("Fixitem failed: " .. UI._sanitizeWowText(result and result.err or "unknown error", 160))
        end
    elseif command == "status" then
        local rows, days = 0, 0
        for _ in pairs(ledger().days or {}) do days = days + 1 end
        local result = ns.Model.Compute("ledger", { char = "all", type = "all", zone = "all", period = "all" })
        rows = result.totalMatched or #(result.rows or {})
        local avg = ns.Model.Compute("averages", { char = "all", period = "all" })
        say(string.format("%d rows / %d days; %.1f KB; writ / rep %s; favor / token %s", rows, days,
            ns.Store.EstimateBytes() / 1024, avg.perRep and money(avg.perRep) or "-", avg.favorPrice and money(avg.favorPrice) or "-"))
    elseif _G.MerchantMasterAPI then _G.MerchantMasterAPI.TogglePanel(command == "ledger" and "an_ledger" or "analytics") end
end

_G.SLASH_MERCHANTMASTERANALYTICS1 = "/mma"
SlashCmdList.MERCHANTMASTERANALYTICS = UI.Slash
local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_LOGIN" then
        if UI.Register() and self.UnregisterEvent then
            pcall(self.UnregisterEvent, self, "PLAYER_LOGIN")
        end
    end
end)

-- Portfolio Audit & Sync Modal (scoped to consume 0 top-level locals)
do
    local function paintAuditModal(box, pal)
        if not box then return end
        pal = pal or getPalette()
        applySurface(box, "glass_r16", pal.cardBg, pal.borderStrong)
        if box.title then setTextColor(box.title, pal.text) end
        if box.statusFs then setTextColor(box.statusFs, pal.textSecondary) end
        if box.summaryFs then setTextColor(box.summaryFs, pal.text) end
        if box.reportCard then applySurface(box.reportCard, "glass_r10", pal.cardAltBg or pal.cardBg, pal.border) end
        if box.edit and box.edit.SetTextColor then setTextColor(box.edit, pal.text) end
    end

    local function renderAuditResult(box, report, syncResult)
        local pal = getPalette()
        local active = (syncResult and syncResult.after) or report
        if not active then
            box.statusFs:SetText("|cff" .. pal.hexOrange .. "Inventory analyzer unavailable.|r")
            box.summaryFs:SetText("")
            box.edit:SetText("Portfolio Audit & Sync requires Analytics.Inventory.")
            return
        end
        local bankColor = active.bankOpen and pal.hexGreen or pal.hexOrange
        box.statusFs:SetText("|cff" .. bankColor .. "Bank: " .. tostring(active.bankStatus or "-") .. "|r")
        local s = active.summary or {}
        if syncResult and syncResult.before then
            local b = syncResult.before.summary or {}
            local deltaHex = (s.totalIssues or 0) <= (b.totalIssues or 0) and pal.hexGreen or pal.hexOrange
            box.summaryFs:SetText(string.format(
                "|cff%sSynced: %d -> %d issues|r  |  Duplicates: %d  |  Drift: %d  |  Stale: %d  |  Basis/Ledger: %d",
                deltaHex, b.totalIssues or 0, s.totalIssues or 0,
                s.duplicates or 0, s.drift or 0, s.stale or 0, s.ledger or 0))
            box.edit:SetText(syncResult.summaryText or active.text or "")
        else
            local countHex = (s.totalIssues or 0) == 0 and pal.hexGreen or pal.hexOrange
            box.summaryFs:SetText(string.format(
                "|cff%sIssues: %d|r  |  Duplicates: %d  |  Bag/Bank Drift: %d  |  Stale AH/Transit: %d  |  Basis/Ledger: %d",
                countHex, s.totalIssues or 0,
                s.duplicates or 0, s.drift or 0, s.stale or 0, s.ledger or 0))
            box.edit:SetText(active.text or "")
        end
        if box.edit.SetCursorPosition then pcall(box.edit.SetCursorPosition, box.edit, 0) end
        box._lastReport = active
        box._lastSync = syncResult
    end

    function UI.ApplyPortfolioAuditTheme(pal)
        paintAuditModal(UI.portfolioAuditModal, pal)
        if UI.portfolioAuditModal and UI.portfolioAuditModal:IsShown() and UI.portfolioAuditModal._lastReport then
            renderAuditResult(UI.portfolioAuditModal, UI.portfolioAuditModal._lastReport, UI.portfolioAuditModal._lastSync)
        end
    end

    function UI.ShowPortfolioAudit(opts)
        local pal = getPalette()
        local box = UI.portfolioAuditModal
        if not box then
            box = CreateFrame("Frame", nil, UI.content or _G.UIParent, "BackdropTemplate")
            UI.portfolioAuditModal = box
            box:SetFrameStrata("DIALOG")
            attachModalEscape(box)
            box:SetSize(680, 440)
            box:SetPoint("CENTER")
            box.title = text(box, "Portfolio Audit & Sync", -14, 14)
            box.statusFs = text(box, "", -36, 11, true)
            box.statusFs:SetWidth(648); box.statusFs:SetJustifyH("LEFT")
            box.summaryFs = text(box, "", -54, 11, false)
            box.summaryFs:SetWidth(648); box.summaryFs:SetJustifyH("LEFT")

            local card = CreateFrame("Frame", nil, box)
            card:SetPoint("TOPLEFT", 14, -76)
            card:SetPoint("BOTTOMRIGHT", -14, 48)
            box.reportCard = card

            local scroll = CreateFrame("ScrollFrame", nil, card, "UIPanelScrollFrameTemplate")
            scroll:SetPoint("TOPLEFT", 8, -8)
            scroll:SetPoint("BOTTOMRIGHT", -24, 8)
            if scroll.ScrollBar and H() and H().Theme and H().Theme.SlimScrollBar then
                H().Theme.SlimScrollBar(scroll.ScrollBar)
            end
            box.scroll = scroll

            local edit = CreateFrame("EditBox", nil, scroll)
            edit:SetAutoFocus(false)
            if edit.SetMultiLine then edit:SetMultiLine(true) end
            edit:SetSize(610, 300)
            applyFont(edit, 11, "regular")
            if edit.SetScript then
                edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
            end
            if scroll.SetScrollChild then scroll:SetScrollChild(edit) end
            box.edit = edit

            box.analyzeBtn = action(box, "Analyze", 14, -404, function()
                local rep = ns.Inventory and ns.Inventory.AnalyzePortfolio and ns.Inventory.AnalyzePortfolio(box._opts)
                renderAuditResult(box, rep, nil)
            end, 92)
            box.syncBtn = action(box, "Sync Snapshots", 114, -404, function()
                if not (ns.Inventory and ns.Inventory.SyncPortfolio) then return end
                local syncOpts = { reconcileBasis = false }
                if type(box._opts) == "table" then
                    for k, v in pairs(box._opts) do syncOpts[k] = v end
                    syncOpts.reconcileBasis = false
                end
                local res = ns.Inventory.SyncPortfolio(syncOpts)
                renderAuditResult(box, res and res.after, res)
                refresh()
            end, 126)
            box.alignBasisBtn = action(box, "Sync + Align Basis", 248, -404, function()
                if not (ns.Inventory and ns.Inventory.SyncPortfolio) then return end
                local syncOpts = { reconcileBasis = true }
                if type(box._opts) == "table" then
                    for k, v in pairs(box._opts) do syncOpts[k] = v end
                    syncOpts.reconcileBasis = true
                end
                local res = ns.Inventory.SyncPortfolio(syncOpts)
                renderAuditResult(box, res and res.after, res)
                refresh()
            end, 146)
            box.mergeLedgersBtn = action(box, "Merge Ledgers", 402, -404, function()
                if UI.ShowLegacyLedgerMergeModal then
                    UI.ShowLegacyLedgerMergeModal({ includeDismissed = true })
                end
            end, 118)
            box.closeBtn = action(box, "Close", 594, -404, function() box:Hide() end, 72)
        end
        box._opts = opts
        paintAuditModal(box, pal)
        local report = ns.Inventory and ns.Inventory.AnalyzePortfolio and ns.Inventory.AnalyzePortfolio(opts)
        renderAuditResult(box, report, nil)
        box:Show()
        return box, report
    end

    function UI.RefreshPortfolioAudit()
        local box = UI.portfolioAuditModal
        if box and box:IsShown() and ns.Inventory and ns.Inventory.AnalyzePortfolio then
            local report = ns.Inventory.AnalyzePortfolio(box._opts)
            renderAuditResult(box, report, nil)
        end
    end
end

-- Legacy First-Name Ledger Merge Modal (scoped to consume 0 top-level locals)
do
    local DROPDOWN_PLACEHOLDER = "Select one of your characters..."
    local EDITBOX_PLACEHOLDER = "Or enter full name (First Last)..."
    local MODAL_W = 480
    local MODAL_H_COMPACT = 196
    local MODAL_H_EXPANDED = 342
    local combatDeferFrame = CreateFrame("Frame")
    local pendingCombatShow = false
    local pendingCombatOpts = nil

    local function inCombatLockdown()
        if type(_G.InCombatLockdown) ~= "function" then return false end
        local ok, v = pcall(_G.InCombatLockdown)
        return (not ok) or (not readable(v)) or (v == true)
    end

    combatDeferFrame:SetScript("OnEvent", function(self, ev)
        if ev == "PLAYER_REGEN_ENABLED" and pendingCombatShow and not inCombatLockdown() then
            local savedOpts = pendingCombatOpts
            pendingCombatShow = false
            pendingCombatOpts = nil
            UI._legacyMergePendingCombat = false
            if self.UnregisterEvent then pcall(self.UnregisterEvent, self, "PLAYER_REGEN_ENABLED") end
            if UI.ShowLegacyLedgerMergeModal then
                UI.ShowLegacyLedgerMergeModal(savedOpts)
            end
        end
    end)

    local function trimStr(s)
        if type(s) ~= "string" then return "" end
        return (s:match("^%s*(.-)%s*$") or "")
    end

    local function safeText(v, maxLen)
        if UI._sanitizeWowText then return UI._sanitizeWowText(v, maxLen or 96) end
        return tostring(v or "")
    end

    local function showMergeToast(msg, kind)
        local textMsg = tostring(msg or "")
        if textMsg == "" then return end
        local a = app()
        local toast = a and a.ui and a.ui.toast
        if toast and type(toast.ShowToast) == "function" then
            pcall(toast.ShowToast, textMsg, kind or "info", 3.2)
            return
        end
        local chat = _G.DEFAULT_CHAT_FRAME
        if chat and readable(chat) and type(chat) == "table" and readable(chat.AddMessage) and type(chat.AddMessage) == "function" then
            pcall(chat.AddMessage, chat, "|cffffd200MerchantMaster:|r " .. textMsg)
        end
    end

    local function makePlateButton(parent, label, w, h, opts, onClick)
        local hm = H()
        local theme = hm and hm.Theme
        local btn
        if theme and type(theme.CreatePlateButton) == "function" then
            btn = theme.CreatePlateButton(parent, label, w, h, opts)
            btn._isThemePlateBtn = true
        else
            btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
            btn:SetSize(w or 96, h or 26)
            btn:SetText(label or "")
            UI._actionButtons[#UI._actionButtons + 1] = btn
            styleActionButton(btn, getPalette())
        end
        if onClick and btn.SetScript then
            btn:SetScript("OnClick", onClick)
        end
        return btn
    end

    local function setButtonLabel(btn, label)
        if not btn then return end
        local txt = tostring(label or "")
        if btn.SetText then btn:SetText(txt) end
        if btn.fs and btn.fs.SetText then btn.fs:SetText(txt) end
        if btn._appleFs and btn._appleFs.SetText then btn._appleFs:SetText(txt) end
    end

    local function buildContextLine(entry)
        local parts = {}
        local rc = tonumber(entry and entry.rowCount) or 0
        if rc > 0 then
            parts[#parts + 1] = string.format("%d ledger row%s", rc, rc == 1 and "" or "s")
        end
        if entry and entry.hasInventory then
            parts[#parts + 1] = "saved inventory"
        end
        if #parts == 0 then
            parts[#parts + 1] = "saved character history"
        end
        local summary = table.concat(parts, " & ")
        if entry and type(entry.econ) == "string" and entry.econ ~= "" then
            summary = summary .. " (" .. entry.econ:gsub("%-", " / ") .. ")"
        end
        if entry and entry.isAmbiguous then
            summary = summary .. " - Multiple characters share this first name; verify target."
        elseif entry and entry.isOrphan then
            summary = summary .. " - No matching full name found yet; pick or enter a target."
        end
        return summary
    end

    local function normalizeCharOptions(entry)
        local out = {}
        local raw = entry and entry.allCharOptions
        if type(raw) == "table" and #raw > 0 then
            for _, item in ipairs(raw) do
                if type(item) == "table" then
                    local key = item.key or item.charKey
                    local name = item.name or item.label or (type(key) == "string" and (key:match("^[^%-]+%-[^%-]+%-[^%-]*%-(.+)$") or key:match("%-([^%-]+)$") or key)) or ""
                    if type(key) == "string" and key ~= "" and name ~= "" then
                        out[#out + 1] = {
                            key = key,
                            name = name,
                            label = name,
                            isMatchingFirst = item.isMatchingFirst == true,
                        }
                    end
                elseif type(item) == "string" and item ~= "" then
                    local name = item:match("^[^%-]+%-[^%-]+%-[^%-]*%-(.+)$") or item:match("%-([^%-]+)$") or item
                    out[#out + 1] = { key = item, name = name, label = name, isMatchingFirst = false }
                end
            end
        elseif type(entry and entry.candidates) == "table" then
            for i, key in ipairs(entry.candidates) do
                if type(key) == "string" and key ~= "" then
                    local name = (type(entry.candidateNames) == "table" and entry.candidateNames[i])
                        or key:match("^[^%-]+%-[^%-]+%-[^%-]*%-(.+)$")
                        or key:match("%-([^%-]+)$")
                        or key
                    out[#out + 1] = { key = key, name = name, label = name, isMatchingFirst = true }
                end
            end
        end
        return out
    end

    local function paintLegacyMergeModal(box, pal)
        if not box then return end
        pal = pal or getPalette()
        applySurface(box, "glass_r16", pal.cardBg, pal.borderStrong)
        if box.backdrop and box.backdrop._dimTex and box.backdrop._dimTex.SetColorTexture then
            box.backdrop._dimTex:SetColorTexture(0, 0, 0, pal.mode == "light" and 0.25 or 0.45)
        end
        if box.title then setTextColor(box.title, pal.text) end
        if box.counterText then setTextColor(box.counterText, pal.textSecondary) end
        if box.promptText then setTextColor(box.promptText, pal.text) end
        if box.contextText then setTextColor(box.contextText, pal.textSecondary) end
        if box.chooserFrame then
            applySurface(box.chooserFrame, "glass_r10", pal.cardAltBg or pal.cardBg, pal.border)
        end
        if box.customEditBox then
            if box.customEditBox.SetTextColor then setTextColor(box.customEditBox, pal.text) end
            if box.customEditBox._placeholder then setTextColor(box.customEditBox._placeholder, pal.textMuted) end
            if not box.customEditBox._mmStyled then
                applySurface(box.customEditBox, "glass_r8", pal.cardBg, pal.border)
            end
        end
        if box.errorText then
            setTextColor(box.errorText, pal.accentRed or pal.danger or pal.accentOrange)
        end
        for _, btn in ipairs({ box.yesBtn, box.noBtn, box.chooseBtn, box.charDropdown, box.confirmBtn, box.closeBtn }) do
            if btn and not btn._isThemePlateBtn then
                styleActionButton(btn, pal)
            end
        end
    end

    local function applyLegacyMerge(oldKey, targetRef, mergeOpts)
        local hm = H()
        local ok, res
        if hm and type(hm.ApplyLegacyCharMerge) == "function" then
            ok, res = hm.ApplyLegacyCharMerge(oldKey, targetRef, mergeOpts)
        elseif hm and hm.app and type(hm.app.applyLegacyCharMerge) == "function" then
            ok, res = hm.app.applyLegacyCharMerge(oldKey, targetRef, mergeOpts)
        elseif ns.Store and type(ns.Store.MergeCharKey) == "function" then
            local hostChars = type(_G.MerchantMasterDB) == "table" and _G.MerchantMasterDB.chars or nil
            ok, res = ns.Store.MergeCharKey(oldKey, targetRef, hostChars, mergeOpts)
        else
            return false, "Ledger merge helper unavailable."
        end
        if ok == true or (type(ok) == "table" and ok.ok == true) then
            return true, res
        end
        local err = (type(res) == "string" and res ~= "" and res)
            or (type(ok) == "table" and type(ok.err) == "string" and ok.err ~= "" and ok.err)
            or "Could not merge ledgers. Enter a valid \"First Last\" character name."
        return false, err
    end

    local function fetchPendingQueue(box)
        local opts = box._opts or {}
        if type(opts.entries) == "table" then
            local filtered = {}
            for _, entry in ipairs(opts.entries) do
                if type(entry) == "table" and entry.oldKey and not (box._sessionSkipped and box._sessionSkipped[entry.oldKey]) then
                    filtered[#filtered + 1] = entry
                end
            end
            return filtered
        end
        local store = ns.Store
        local listFn = store and (store.ListPendingCharMerges or store.ListLegacyMergeCandidates)
        if type(listFn) ~= "function" then return {} end
        local hostChars = type(_G.MerchantMasterDB) == "table" and _G.MerchantMasterDB.chars or nil
        local raw = listFn(hostChars, { includeDismissed = opts.includeDismissed == true }) or {}
        local filtered = {}
        for _, entry in ipairs(raw) do
            if type(entry) == "table" and entry.oldKey and not (box._sessionSkipped and box._sessionSkipped[entry.oldKey]) then
                filtered[#filtered + 1] = entry
            end
        end
        return filtered
    end

    local function setErrorMessage(box, msg)
        if not box or not box.errorText then return end
        local txt = trimStr(msg or "")
        if txt == "" then
            box.errorText:SetText("")
            box.errorText:Hide()
        else
            box.errorText:SetText(safeText(txt, 180))
            box.errorText:Show()
        end
    end

    local function updateChooserLayout(box)
        if not box then return end
        local expanded = box.chooserExpanded == true
        if box.chooserFrame then
            if expanded then box.chooserFrame:Show() else box.chooserFrame:Hide() end
        end
        box:SetSize(MODAL_W, expanded and MODAL_H_EXPANDED or MODAL_H_COMPACT)
    end

    local function updatePlaceholder(edit)
        if not edit or not edit._placeholder then return end
        local txt = edit.GetText and edit:GetText() or ""
        if txt == "" then edit._placeholder:Show() else edit._placeholder:Hide() end
    end

    local function renderCurrentEntry(box)
        local entry = box.queue and box.queue[1] or nil
        if not entry then
            box.currentEntry = nil
            box:Hide()
            return false
        end
        box.currentEntry = entry
        box.selectedTargetKey = nil
        box.selectedTargetName = nil
        setErrorMessage(box, "")

        local totalN = math.max(box._sessionInitialTotal or 1, (box._sessionStep or 1) - 1 + #(box.queue or {}))
        box._sessionInitialTotal = totalN
        local stepIdx = math.min(box._sessionStep or 1, totalN)
        if totalN > 1 then
            box.counterText:SetText(string.format("%d of %d", stepIdx, totalN))
            box.counterText:Show()
        else
            box.counterText:SetText("")
            box.counterText:Hide()
        end

        local shortName = safeText(entry.shortName or entry.oldKey, 48)
        local hasSuggested = (not entry.isOrphan) and type(entry.suggestedName) == "string" and entry.suggestedName ~= "" and type(entry.suggestedKey) == "string" and entry.suggestedKey ~= ""
        if hasSuggested then
            local sugName = safeText(entry.suggestedName, 48)
            box.promptText:SetText(string.format('Merge old ledgers "%s" with "%s"?', shortName, sugName))
            box.yesBtn:Show()
            box.yesBtn:ClearAllPoints()
            box.yesBtn:SetPoint("TOPLEFT", box, "TOPLEFT", 18, -138)
            box.noBtn:ClearAllPoints()
            box.noBtn:SetPoint("LEFT", box.yesBtn, "RIGHT", 10, 0)
            box.chooseBtn:ClearAllPoints()
            box.chooseBtn:SetPoint("LEFT", box.noBtn, "RIGHT", 10, 0)
            box.chooserExpanded = false
        else
            box.promptText:SetText(string.format('Merge old ledgers "%s" into a full "First Last" character name?', shortName))
            box.yesBtn:Hide()
            box.noBtn:ClearAllPoints()
            box.noBtn:SetPoint("TOPLEFT", box, "TOPLEFT", 18, -138)
            box.chooseBtn:ClearAllPoints()
            box.chooseBtn:SetPoint("LEFT", box.noBtn, "RIGHT", 10, 0)
            box.chooserExpanded = true
        end

        box.contextText:SetText(safeText(buildContextLine(entry), 180))
        box._charOptions = normalizeCharOptions(entry)
        setButtonLabel(box.charDropdown, #box._charOptions > 0 and DROPDOWN_PLACEHOLDER or "No existing two-word characters found")
        box._settingFromDropdown = true
        if box.customEditBox and box.customEditBox.SetText then
            box.customEditBox:SetText("")
        end
        box._settingFromDropdown = false
        updatePlaceholder(box.customEditBox)
        updateChooserLayout(box)
        paintLegacyMergeModal(box, getPalette())
        return true
    end

    local function advanceQueue(box)
        box._sessionStep = (box._sessionStep or 1) + 1
        box.queue = fetchPendingQueue(box)
        if not box.queue or #box.queue == 0 then
            box.currentEntry = nil
            box:Hide()
            return
        end
        renderCurrentEntry(box)
    end

    local function ensureModal()
        local box = UI._legacyMergeModal
        if box then return box end

        local parentFrame = _G.UIParent
        local backdrop = CreateFrame("Frame", nil, parentFrame)
        backdrop:SetAllPoints(parentFrame)
        backdrop:SetFrameStrata("DIALOG")
        backdrop:SetFrameLevel(1)
        if backdrop.EnableMouse then backdrop:EnableMouse(true) end
        local dim = backdrop:CreateTexture(nil, "BACKGROUND")
        dim:SetAllPoints(backdrop)
        dim:SetColorTexture(0, 0, 0, 0.45)
        backdrop._dimTex = dim
        backdrop:Hide()

        box = CreateFrame("Frame", nil, parentFrame, "BackdropTemplate")
        box:SetFrameStrata("DIALOG")
        box:SetFrameLevel(20)
        box:SetSize(MODAL_W, MODAL_H_COMPACT)
        box:SetPoint("CENTER")
        if box.EnableMouse then box:EnableMouse(true) end
        if box.SetClampedToScreen then box:SetClampedToScreen(true) end
        box.panel = box
        box.backdrop = backdrop

        local function setModalKey(self, on, resetProp)
            if inCombatLockdown() then
                if not on then self._pendingKeyDisable = true end
                return
            end
            self._pendingKeyDisable = false
            if on then
                if self.SetPropagateKeyboardInput then pcall(self.SetPropagateKeyboardInput, self, true) end
                if self.EnableKeyboard then pcall(self.EnableKeyboard, self, true) end
            else
                if resetProp ~= false and self.SetPropagateKeyboardInput then
                    pcall(self.SetPropagateKeyboardInput, self, true)
                end
                if self.EnableKeyboard then pcall(self.EnableKeyboard, self, false) end
            end
        end

        if box.SetScript then
            box:SetScript("OnShow", function(self)
                self._escConsumed = false
                self._pendingKeyDisable = false
                if self.backdrop and self.backdrop.Show then self.backdrop:Show() end
                if self.RegisterEvent then
                    pcall(self.RegisterEvent, self, "PLAYER_REGEN_DISABLED")
                    pcall(self.RegisterEvent, self, "PLAYER_REGEN_ENABLED")
                end
                setModalKey(self, true)
            end)
            box:SetScript("OnKeyDown", function(self, key)
                if not readable(key) or type(key) ~= "string" then
                    if not inCombatLockdown() and self.SetPropagateKeyboardInput then
                        pcall(self.SetPropagateKeyboardInput, self, true)
                    end
                    return
                end
                if key == "ESCAPE" then
                    self._escConsumed = true
                    if not inCombatLockdown() and self.SetPropagateKeyboardInput then
                        pcall(self.SetPropagateKeyboardInput, self, false)
                    end
                    self:Hide()
                elseif not inCombatLockdown() and self.SetPropagateKeyboardInput then
                    pcall(self.SetPropagateKeyboardInput, self, true)
                end
            end)
            box:SetScript("OnHide", function(self)
                local hm = H()
                if hm and hm.Theme and type(hm.Theme.CloseDropDown) == "function" then
                    pcall(hm.Theme.CloseDropDown)
                end
                if self.backdrop and self.backdrop.Hide then self.backdrop:Hide() end
                if self.UnregisterEvent then
                    pcall(self.UnregisterEvent, self, "PLAYER_REGEN_DISABLED")
                end
                local resetProp = not self._escConsumed
                self._escConsumed = false
                setModalKey(self, false, resetProp)
                if not self._pendingKeyDisable and self.UnregisterEvent then
                    pcall(self.UnregisterEvent, self, "PLAYER_REGEN_ENABLED")
                end
            end)
            box:SetScript("OnEvent", function(self, ev)
                if ev == "PLAYER_REGEN_DISABLED" then
                    if not inCombatLockdown() then
                        setModalKey(self, false, true)
                    else
                        self._pendingKeyDisable = true
                    end
                elseif ev == "PLAYER_REGEN_ENABLED" then
                    if inCombatLockdown() then return end
                    local shownNow = (self.IsShown and self:IsShown()) and true or false
                    if self._pendingKeyDisable or not shownNow then
                        setModalKey(self, false, true)
                        if not shownNow and self.UnregisterEvent then
                            pcall(self.UnregisterEvent, self, "PLAYER_REGEN_DISABLED")
                            pcall(self.UnregisterEvent, self, "PLAYER_REGEN_ENABLED")
                        elseif shownNow then
                            setModalKey(self, true)
                        end
                    elseif shownNow then
                        setModalKey(self, true)
                    end
                end
            end)
        end

        local titleFs = box:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        titleFs:SetPoint("TOPLEFT", box, "TOPLEFT", 18, -16)
        applyFont(titleFs, 15, "semibold")
        titleFs:SetText("Merge Old Ledgers")
        box.title = titleFs
        box.titleText = titleFs

        local hm = H()
        local closeIcon = hm and hm.Theme and hm.Theme.ASSETS and hm.Theme.ASSETS.icon_close
        local closeBtn = makePlateButton(box, closeIcon and "" or "X", 24, 24, {
            icon = closeIcon,
            iconSize = 10,
            variant = "ghost",
            pill = true,
        }, function()
            box:Hide()
        end)
        closeBtn:SetPoint("TOPRIGHT", box, "TOPRIGHT", -14, -12)
        box.closeBtn = closeBtn

        local counterFs = box:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        counterFs:SetPoint("RIGHT", closeBtn, "LEFT", -10, 0)
        applyFont(counterFs, 11, "semibold")
        counterFs:SetJustifyH("RIGHT")
        counterFs:Hide()
        box.counterText = counterFs

        local promptFs = box:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        promptFs:SetPoint("TOPLEFT", box, "TOPLEFT", 18, -48)
        promptFs:SetWidth(MODAL_W - 36)
        promptFs:SetJustifyH("LEFT")
        if promptFs.SetWordWrap then promptFs:SetWordWrap(true) end
        applyFont(promptFs, 13, "semibold")
        box.promptText = promptFs
        box.prompt = promptFs

        local contextFs = box:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        contextFs:SetPoint("TOPLEFT", box, "TOPLEFT", 18, -88)
        contextFs:SetWidth(MODAL_W - 36)
        contextFs:SetJustifyH("LEFT")
        if contextFs.SetWordWrap then contextFs:SetWordWrap(true) end
        applyFont(contextFs, 11, "regular")
        box.contextText = contextFs

        local yesBtn = makePlateButton(box, "Yes", 88, 28, { variant = "primary" }, function()
            local entry = box.currentEntry
            if not entry or not entry.suggestedKey then return end
            setErrorMessage(box, "")
            local ok, res = applyLegacyMerge(entry.oldKey, entry.suggestedKey)
            if not ok then
                setErrorMessage(box, res)
                return
            end
            box._sessionSkipped[entry.oldKey] = true
            local targetLabel = safeText(entry.suggestedName or entry.suggestedKey, 48)
            showMergeToast(string.format('Merged "%s" into "%s".', safeText(entry.shortName or entry.oldKey, 48), targetLabel), "success")
            refresh()
            if UI.RefreshPortfolioAudit then UI.RefreshPortfolioAudit() end
            advanceQueue(box)
        end)
        yesBtn:SetPoint("TOPLEFT", box, "TOPLEFT", 18, -138)
        box.yesBtn = yesBtn

        local noBtn = makePlateButton(box, "No", 88, 28, { variant = "secondary" }, function()
            local entry = box.currentEntry
            if not entry then return end
            if ns.Store and type(ns.Store.SetCharMergeDeclined) == "function" then
                ns.Store.SetCharMergeDeclined(entry.oldKey, true)
            end
            box._sessionSkipped[entry.oldKey] = true
            refresh()
            if UI.RefreshPortfolioAudit then UI.RefreshPortfolioAudit() end
            advanceQueue(box)
        end)
        noBtn:SetPoint("LEFT", yesBtn, "RIGHT", 10, 0)
        box.noBtn = noBtn

        local chooseBtn = makePlateButton(box, "Choose other name", 160, 28, { variant = "secondary" }, function()
            box.chooserExpanded = not box.chooserExpanded
            setErrorMessage(box, "")
            updateChooserLayout(box)
        end)
        chooseBtn:SetPoint("LEFT", noBtn, "RIGHT", 10, 0)
        box.chooseBtn = chooseBtn

        local chooser = CreateFrame("Frame", nil, box)
        chooser:SetPoint("TOPLEFT", box, "TOPLEFT", 18, -178)
        chooser:SetSize(MODAL_W - 36, 128)
        chooser:Hide()
        box.chooserFrame = chooser

        local chevIcon = hm and hm.Theme and hm.Theme.ASSETS and hm.Theme.ASSETS.icon_chevron_down
        local charDropdown = makePlateButton(chooser, DROPDOWN_PLACEHOLDER, MODAL_W - 60, 26, {
            variant = "secondary",
            align = "LEFT",
            iconRight = chevIcon,
        }, function(self)
            local opts = box._charOptions or {}
            if #opts == 0 then return end
            local ddItems = {}
            for _, opt in ipairs(opts) do
                ddItems[#ddItems + 1] = {
                    key = opt.key,
                    label = opt.name,
                    name = opt.name,
                }
            end
            openPooledDropDown(self, ddItems, box.selectedTargetKey, function(key, idx, opt)
                local optTbl = (type(opt) == "table" and opt) or (type(idx) == "table" and idx) or nil
                if not optTbl then
                    for _, item in ipairs(ddItems) do
                        if item.key == key then optTbl = item; break end
                    end
                end
                local pickedName = (optTbl and (optTbl.name or optTbl.label))
                    or (type(key) == "string" and (key:match("^[^%-]+%-[^%-]+%-[^%-]*%-(.+)$") or key:match("%-([^%-]+)$") or key))
                    or tostring(key or "")
                box.selectedTargetKey = key
                box.selectedTargetName = pickedName
                setButtonLabel(self, pickedName)
                setErrorMessage(box, "")
                box._settingFromDropdown = true
                if box.customEditBox and box.customEditBox.SetText then
                    box.customEditBox:SetText(pickedName)
                end
                box._settingFromDropdown = false
                updatePlaceholder(box.customEditBox)
            end, MODAL_W - 60)
        end)
        charDropdown:SetPoint("TOPLEFT", chooser, "TOPLEFT", 12, -12)
        box.charDropdown = charDropdown

        local edit = CreateFrame("EditBox", nil, chooser)
        edit:SetSize(MODAL_W - 60, 26)
        edit:SetPoint("TOPLEFT", chooser, "TOPLEFT", 12, -46)
        edit:SetAutoFocus(false)
        if edit.SetMaxLetters then edit:SetMaxLetters(64) end
        if hm and hm.Theme and type(hm.Theme.StyleEditBox) == "function" then
            hm.Theme.StyleEditBox(edit, { pill = false, border = true, fontSize = 12 })
        else
            applyFont(edit, 12, "regular")
            if edit.SetTextInsets then edit:SetTextInsets(8, 8, 0, 0) end
        end
        local ph = edit:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        ph:SetPoint("LEFT", edit, "LEFT", 10, 0)
        applyFont(ph, 11, "regular")
        ph:SetText(EDITBOX_PLACEHOLDER)
        edit._placeholder = ph
        if edit.SetScript then
            edit:SetScript("OnTextChanged", function(self)
                updatePlaceholder(self)
                setErrorMessage(box, "")
                if not box._settingFromDropdown then
                    box.selectedTargetKey = nil
                    box.selectedTargetName = nil
                    setButtonLabel(box.charDropdown, #(box._charOptions or {}) > 0 and DROPDOWN_PLACEHOLDER or "No existing two-word characters found")
                end
            end)
            edit:SetScript("OnEnterPressed", function()
                if box.confirmBtn and box.confirmBtn.GetScript then
                    local fn = box.confirmBtn:GetScript("OnClick")
                    if type(fn) == "function" then fn(box.confirmBtn, "LeftButton") end
                end
            end)
            edit:SetScript("OnEscapePressed", function(self)
                if self.ClearFocus then self:ClearFocus() end
            end)
        end
        box.customEditBox = edit

        local confirmBtn = makePlateButton(chooser, "Confirm Merge", 136, 28, { variant = "primary" }, function()
            local entry = box.currentEntry
            if not entry then return end
            setErrorMessage(box, "")
            local typed = trimStr((box.customEditBox and box.customEditBox.GetText) and box.customEditBox:GetText() or "")
            local targetRef
            local displayTarget
            if typed ~= "" then
                if box.selectedTargetKey and box.selectedTargetName and typed:lower() == box.selectedTargetName:lower() then
                    targetRef = box.selectedTargetKey
                    displayTarget = box.selectedTargetName
                else
                    targetRef = typed
                    displayTarget = typed
                end
            elseif box.selectedTargetKey then
                targetRef = box.selectedTargetKey
                displayTarget = box.selectedTargetName or box.selectedTargetKey
            else
                setErrorMessage(box, 'Select a character or enter a full name ("First Last").')
                return
            end
            local ok, res = applyLegacyMerge(entry.oldKey, targetRef, { allowNewTarget = true })
            if not ok then
                setErrorMessage(box, res)
                return
            end
            box._sessionSkipped[entry.oldKey] = true
            local finalTarget = (type(res) == "table" and res.newKey and (res.newKey:match("^[^%-]+%-[^%-]+%-[^%-]*%-(.+)$") or res.newKey)) or displayTarget
            showMergeToast(string.format('Merged "%s" into "%s".', safeText(entry.shortName or entry.oldKey, 48), safeText(finalTarget, 48)), "success")
            refresh()
            if UI.RefreshPortfolioAudit then UI.RefreshPortfolioAudit() end
            advanceQueue(box)
        end)
        confirmBtn:SetPoint("TOPLEFT", chooser, "TOPLEFT", 12, -84)
        box.confirmBtn = confirmBtn

        local errorFs = box:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        errorFs:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT", 18, 12)
        errorFs:SetWidth(MODAL_W - 36)
        errorFs:SetJustifyH("LEFT")
        if errorFs.SetWordWrap then errorFs:SetWordWrap(true) end
        applyFont(errorFs, 11, "semibold")
        errorFs:Hide()
        box.errorText = errorFs

        box:Hide()
        UI._legacyMergeModal = box
        paintLegacyMergeModal(box, getPalette())
        return box
    end

    function UI.ApplyLegacyLedgerMergeTheme(pal)
        paintLegacyMergeModal(UI._legacyMergeModal, pal)
    end

    function UI.ShowLegacyLedgerMergeModal(opts)
        opts = type(opts) == "table" and opts or {}
        if inCombatLockdown() then
            pendingCombatShow = true
            pendingCombatOpts = opts
            UI._legacyMergePendingCombat = true
            if combatDeferFrame.RegisterEvent then
                pcall(combatDeferFrame.RegisterEvent, combatDeferFrame, "PLAYER_REGEN_ENABLED")
            end
            return nil, "deferred_combat"
        end
        pendingCombatShow = false
        pendingCombatOpts = nil
        UI._legacyMergePendingCombat = false

        local box = ensureModal()
        box._opts = opts
        box._sessionSkipped = {}
        box._sessionStep = 1
        local queue = fetchPendingQueue(box)
        box.queue = queue
        box._sessionInitialTotal = #queue
        if #queue == 0 then
            box.currentEntry = nil
            box:Hide()
            if opts.includeDismissed then
                showMergeToast("No legacy first-name ledgers need merging.", "info")
            end
            return nil, 0
        end
        renderCurrentEntry(box)
        box:Show()
        return box, #queue
    end
end

-- Pending Services & Manual Service Link Modals (scoped to consume 0 top-level locals)
do
    local ROLE_ORDER = { "mat_in", "craft", "output_out", "fee" }
    local ROLE_LABELS = {
        mat_in = "Mat In",
        craft = "Craft",
        output_out = "Output",
        fee = "Fee",
    }

    local function inferServiceRole(r)
        if type(r) ~= "table" then return "mat_in" end
        local explicit = r.role or r.serviceRole or (r.extra and r.extra.serviceRole)
        if explicit and ROLE_LABELS[explicit] then return explicit end
        local typ = r.type
        if typ == "CRAFT" then
            return "craft"
        elseif typ == "MONEY_TRANSFER" then
            return "fee"
        elseif typ == "MAIL_ITEM" then
            if r.extra and r.extra.direction == "in" then return "mat_in" end
            return "output_out"
        elseif typ == "COD_SELL" then
            return ((tonumber(r.itemID) or 0) > 0) and "output_out" or "fee"
        elseif typ == "TRADE_BUY" or typ == "AH_BUY" or typ == "VENDOR_BUY" or typ == "COD_BUY" or typ == "VENDOR_BUYBACK" then
            return "mat_in"
        elseif typ == "TRADE_SELL" or typ == "AH_SELL" or typ == "VENDOR_SELL" then
            return "output_out"
        end
        return ((tonumber(r.total) or 0) > 0) and "fee" or "mat_in"
    end

    local function resolveEventID(obj)
        if type(obj) ~= "table" then return nil end
        local eid = obj.eid or (obj.extra and obj.extra.eid)
        if eid and eid ~= "" then return tostring(eid) end
        if obj.row and type(obj.row) == "table" then
            local reid = obj.row.eid or (obj.row.extra and obj.row.extra.eid)
            if reid and reid ~= "" then return tostring(reid) end
            if ns.Store and ns.Store.EventID then
                local computed = ns.Store.EventID(obj.row)
                if computed and computed ~= "" then return tostring(computed) end
            end
        end
        if ns.Store and ns.Store.EventID and obj.type then
            local computed = ns.Store.EventID(obj)
            if computed and computed ~= "" then return tostring(computed) end
        end
        return nil
    end

    local function extractCandidateEntries(cand)
        if type(cand) ~= "table" then return {}, "" end
        local entries, seen, eids = {}, {}, {}
        local roleMap = cand.roles or cand.roleByEid or {}
        local sourceList = nil
        for _, k in ipairs({ "entries", "legs", "members", "rows" }) do
            if type(cand[k]) == "table" and #cand[k] > 0 then
                sourceList = cand[k]
                break
            end
        end
        for _, itemObj in ipairs(sourceList or {}) do
            local eid = resolveEventID(itemObj)
            if eid and not seen[eid] then
                seen[eid] = true
                local rowRef = itemObj.row or itemObj
                local role = itemObj.role or itemObj.serviceRole or roleMap[eid] or inferServiceRole(rowRef)
                if not ROLE_LABELS[role] then role = inferServiceRole(rowRef) end
                entries[#entries + 1] = { eid = eid, role = role }
                eids[#eids + 1] = eid
            end
        end
        local sig = cand.sig
        if type(sig) ~= "string" or sig == "" then
            table.sort(eids)
            sig = table.concat(eids, ",")
        end
        return entries, sig
    end

    local function rowItemLabel(r)
        if type(r) ~= "table" then return nil end
        local extra = r.extra or {}
        if type(extra.serviceSpell) == "string" and extra.serviceSpell ~= "" then
            return extra.serviceSpell
        end
        local id = tonumber(r.itemID) or 0
        local nm = r.itemName or r.name or (id > 0 and ns.Model and ns.Model.ItemName and ns.Model.ItemName(id)) or (id > 0 and ("Item #" .. tostring(id))) or nil
        if nm and nm ~= "" then
            local q = tonumber(r.qty) or 0
            return q > 1 and (tostring(nm) .. " x" .. tostring(q)) or tostring(nm)
        end
        return nil
    end

    local function formatCandidateSummary(cand, entries)
        if type(cand.summary) == "string" and cand.summary ~= "" then return cand.summary end
        if type(cand.description) == "string" and cand.description ~= "" then return cand.description end
        local list = cand.legs or cand.rows or cand.entries or cand.members or {}
        local mats, crafts, outs = {}, {}, {}
        for _, leg in ipairs(list) do
            local r = leg.row or leg
            local role = leg.role or leg.serviceRole or inferServiceRole(r)
            local lbl = rowItemLabel(r)
            if lbl then
                if role == "mat_in" and #mats < 2 then mats[#mats + 1] = lbl
                elseif role == "craft" and #crafts < 2 then crafts[#crafts + 1] = lbl
                elseif role == "output_out" and #outs < 2 then outs[#outs + 1] = lbl end
            end
        end
        local parts = {}
        if #mats > 0 then parts[#parts + 1] = "In: " .. table.concat(mats, ", ") end
        if #crafts > 0 then parts[#crafts + 1] = "Craft: " .. table.concat(crafts, ", ") end
        if #outs > 0 then parts[#parts + 1] = "Out: " .. table.concat(outs, ", ") end
        if #parts > 0 then return table.concat(parts, " -> ") end
        return tostring(#(entries or {})) .. " service legs"
    end

    local function makeModalButton(parent, label, width, onClick)
        local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
        b:SetSize(width or 84, 22)
        b:SetText(label)
        b:SetScript("OnClick", onClick)
        UI._actionButtons[#UI._actionButtons + 1] = b
        styleActionButton(b, getPalette())
        return b
    end

    local function paintPendingModal(box, pal)
        if not box then return end
        pal = pal or getPalette()
        applySurface(box, "glass_r16", pal.cardBg, pal.borderStrong)
        if box.title then setTextColor(box.title, pal.text) end
        if box.statusFs then setTextColor(box.statusFs, pal.textSecondary) end
        if box.listCard then applySurface(box.listCard, "glass_r10", pal.cardAltBg or pal.cardBg, pal.border) end
        if box.emptyFs then setTextColor(box.emptyFs, pal.textMuted) end
        for _, rf in ipairs(box._rowPool or {}) do
            applySurface(rf, "glass_r8", pal.cardBg, pal.border)
            if rf.titleFs then setTextColor(rf.titleFs, pal.text) end
            if rf.metricsFs then setTextColor(rf.metricsFs, pal.textSecondary) end
            if rf.confirmBtn then styleActionButton(rf.confirmBtn, pal) end
            if rf.dismissBtn then styleActionButton(rf.dismissBtn, pal) end
        end
    end

    local renderPendingModal

    local function ensurePendingRow(box, index)
        box._rowPool = box._rowPool or {}
        local rf = box._rowPool[index]
        if rf then return rf end
        local pal = getPalette()
        rf = CreateFrame("Frame", nil, box.scrollChild or box.listCard)
        rf:SetHeight(48)
        applySurface(rf, "glass_r8", pal.cardBg, pal.border)

        rf.titleFs = rf:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        rf.titleFs:SetPoint("TOPLEFT", 10, -7)
        rf.titleFs:SetWidth(434)
        rf.titleFs:SetJustifyH("LEFT")
        rf.titleFs:SetWordWrap(false)
        applyFont(rf.titleFs, 12, "semibold")
        setTextColor(rf.titleFs, pal.text)
        rf.counterpartyFs = rf.titleFs

        rf.metricsFs = rf:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        rf.metricsFs:SetPoint("BOTTOMLEFT", 10, 7)
        rf.metricsFs:SetWidth(434)
        rf.metricsFs:SetJustifyH("LEFT")
        rf.metricsFs:SetWordWrap(false)
        applyFont(rf.metricsFs, 11, "regular")
        setTextColor(rf.metricsFs, pal.textSecondary)

        rf.dismissBtn = makeModalButton(rf, "Dismiss", 74, function()
            local sig = rf.sig
            if sig and sig ~= "" and ns.Store and ns.Store.DismissServiceCandidate then
                ns.Store.DismissServiceCandidate(sig)
            end
            local rem = (ns.Model and ns.Model.FindPendingServices) and ns.Model.FindPendingServices() or {}
            renderPendingModal(box, rem)
            refresh()
        end)
        rf.dismissBtn:SetPoint("RIGHT", rf, "RIGHT", -8, 0)
        rf.dismiss = rf.dismissBtn

        rf.confirmBtn = makeModalButton(rf, "Confirm Service", 114, function()
            local entries = rf.entries or {}
            if #entries == 0 or not (ns.Store and ns.Store.LinkServiceGroup) then return end
            local res = ns.Store.LinkServiceGroup(entries)
            if res and res.ok == false then
                box.statusFs:SetText("|cff" .. getPalette().hexRed .. tostring(res.err or "Failed to link service") .. "|r")
                return
            end
            local rem = (ns.Model and ns.Model.FindPendingServices) and ns.Model.FindPendingServices() or {}
            renderPendingModal(box, rem)
            if #rem == 0 then box:Hide() end
            refresh()
        end)
        rf.confirmBtn:SetPoint("RIGHT", rf.dismissBtn, "LEFT", -6, 0)
        rf.confirm = rf.confirmBtn

        box._rowPool[index] = rf
        return rf
    end

    renderPendingModal = function(box, candidates)
        local pal = getPalette()
        candidates = type(candidates) == "table" and candidates or {}
        box._candidates = candidates
        box.rows = {}
        local rowStep = 52
        for i, cand in ipairs(candidates) do
            local rf = ensurePendingRow(box, i)
            local entries, sig = extractCandidateEntries(cand)
            local cp = cand.counterparty or cand.customer or cand.partner or cand.normCp or "Customer"
            local summary = formatCandidateSummary(cand, entries)
            local feeVal = tonumber(cand.feeCopper) or tonumber(cand.fee) or 0
            local cogsVal = tonumber(cand.ownCogsCopper) or tonumber(cand.ownCogs) or tonumber(cand.cogs) or 0
            local netVal = cand.netProfitCopper ~= nil and tonumber(cand.netProfitCopper)
                or (cand.netProfit ~= nil and tonumber(cand.netProfit) or (cand.profit ~= nil and tonumber(cand.profit) or (feeVal - cogsVal)))

            rf.candidate = cand
            rf.data = cand
            rf.entries = entries
            rf.sig = sig
            rf:ClearAllPoints()
            rf:SetPoint("TOPLEFT", box.scrollChild, "TOPLEFT", 4, -(i - 1) * rowStep - 4)
            rf:SetWidth(654)
            applySurface(rf, "glass_r8", pal.cardBg, pal.border)
            rf.titleFs:SetText("|cff" .. pal.hexBlue .. tostring(cp) .. "|r  |cff" .. pal.hexMuted .. "·|r " .. tostring(summary))
            rf.metricsFs:SetText("Fee: " .. money(feeVal, false, "table_analytics") .. "  |  Own COGS: " .. money(cogsVal, false, "table_analytics") .. "  |  Net Profit: " .. money(netVal, true, "table_analytics"))
            rf.confirmBtn:SetEnabled(#entries > 0)
            rf.dismissBtn:SetEnabled(sig ~= "")
            rf:Show()
            box.rows[i] = rf
        end
        for i = #candidates + 1, #(box._rowPool or {}) do
            box._rowPool[i]:Hide()
        end
        if box.scrollChild then
            box.scrollChild:SetHeight(math.max(280, #candidates * rowStep + 8))
        end
        if #candidates == 0 then
            box.statusFs:SetText("0 pending service candidates in the last 14 days.")
            box.emptyFs:SetText("No pending player services detected.")
            box.emptyFs:Show()
        else
            box.statusFs:SetText(tostring(#candidates) .. (#candidates == 1 and " pending service candidate ready for review." or " pending service candidates ready for review."))
            box.emptyFs:Hide()
        end
        if box.confirmAllBtn then
            box.confirmAllBtn:SetEnabled(#candidates > 0)
        end
        local ledView = UI.views.an_ledger
        if ledView and ledView.pendingServicesBtn then
            ledView.pendingServicesBtn._hasPending = (#candidates > 0)
            ledView.pendingServicesBtn:SetText("Pending Services (" .. tostring(#candidates) .. ")")
            stylePillToggle(ledView.pendingServicesBtn, #candidates > 0, pal)
        end
    end

    function UI.ShowPendingServices()
        local pal = getPalette()
        local box = UI.pendingServiceModal
        if not box then
            box = CreateFrame("Frame", nil, UI.content or _G.UIParent, "BackdropTemplate")
            UI.pendingServiceModal = box
            box:SetFrameStrata("DIALOG")
            attachModalEscape(box)
            box:SetSize(720, 420)
            box:SetPoint("CENTER")
            box.title = text(box, "Pending Services", -14, 14)
            box.statusFs = text(box, "", -36, 11, true)
            box.statusFs:SetWidth(688); box.statusFs:SetJustifyH("LEFT")

            local card = CreateFrame("Frame", nil, box)
            card:SetPoint("TOPLEFT", 14, -58)
            card:SetPoint("BOTTOMRIGHT", -14, 48)
            box.listCard = card

            local scroll = CreateFrame("ScrollFrame", nil, card, "UIPanelScrollFrameTemplate")
            scroll:SetPoint("TOPLEFT", 6, -6)
            scroll:SetPoint("BOTTOMRIGHT", -24, 6)
            if scroll.ScrollBar and H() and H().Theme and H().Theme.SlimScrollBar then
                H().Theme.SlimScrollBar(scroll.ScrollBar)
            end
            box.scroll = scroll

            local scrollChild = CreateFrame("Frame", nil, scroll)
            scrollChild:SetSize(662, 280)
            if scroll.SetScrollChild then scroll:SetScrollChild(scrollChild) end
            box.scrollChild = scrollChild

            local emptyFs = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            emptyFs:SetPoint("CENTER", card, "CENTER", 0, 0)
            emptyFs:SetWidth(480)
            emptyFs:SetJustifyH("CENTER")
            applyFont(emptyFs, 12, "regular")
            setTextColor(emptyFs, pal.textMuted)
            emptyFs:Hide()
            box.emptyFs = emptyFs

            box.rows = {}
            box._rowPool = {}

            box.confirmAllBtn = action(box, "Confirm All", 14, -384, function()
                if not (ns.Store and ns.Store.LinkServiceGroup) then return end
                local list = (ns.Model and ns.Model.FindPendingServices) and ns.Model.FindPendingServices() or (box._candidates or {})
                local lastErr = nil
                for _, cand in ipairs(list) do
                    local entries = extractCandidateEntries(cand)
                    if #entries > 0 then
                        local res = ns.Store.LinkServiceGroup(entries)
                        if res and res.ok == false then lastErr = res.err end
                    end
                end
                local rem = (ns.Model and ns.Model.FindPendingServices) and ns.Model.FindPendingServices() or {}
                renderPendingModal(box, rem)
                if lastErr then
                    box.statusFs:SetText("|cff" .. getPalette().hexRed .. tostring(lastErr) .. "|r")
                elseif #rem == 0 then
                    box:Hide()
                end
                refresh()
            end, 104)

            box.restoreDismissedBtn = action(box, "Restore Dismissed", 124, -384, function()
                if not (ns.Store and ns.Store.ClearDismissedServices) then return end
                local ok = ns.Store.ClearDismissedServices()
                local rem = (ns.Model and ns.Model.FindPendingServices) and ns.Model.FindPendingServices() or {}
                renderPendingModal(box, rem)
                if ok then
                    box.statusFs:SetText(#rem > 0
                        and ("Restored dismissed service candidates (" .. tostring(#rem) .. " pending).")
                        or "Cleared dismissed service list (no matching pending candidates).")
                else
                    box.statusFs:SetText("|cff" .. getPalette().hexRed .. "Unable to restore dismissed services (store read-only).|r")
                end
                refresh()
            end, 128)

            box.closeBtn = action(box, "Close", 634, -384, function() box:Hide() end, 72)
        end
        paintPendingModal(box, pal)
        local candidates = (ns.Model and ns.Model.FindPendingServices) and ns.Model.FindPendingServices() or {}
        renderPendingModal(box, candidates)
        box:Show()
        return box, candidates
    end

    local function normalizeCp(name)
        if ns.Model and ns.Model.NormalizeCounterparty then
            return ns.Model.NormalizeCounterparty(name)
        end
        if type(name) ~= "string" then return "" end
        local trimmed = name:match("^%s*(.-)%s*$") or ""
        local short = trimmed:match("^([^%-]+)") or trimmed
        return short:lower()
    end

    local function rowCounterparty(r)
        if type(r) ~= "table" then return "" end
        local e = r.extra or {}
        return r.counterparty or e.counterparty or e.buyer or e.seller or ""
    end

    local function isEligibleManualRow(r)
        if type(r) ~= "table" then return false end
        local e = r.extra or {}
        if e.serviceGroup and e.serviceGroup ~= "" then return false end
        if e.internal == true then return false end
        local t = r.type
        return t == "TRADE_BUY" or t == "TRADE_SELL" or t == "MAIL_ITEM"
            or t == "COD_SELL" or t == "CRAFT"
            or (t == "MONEY_TRANSFER" and (r.where == "Trade" or r.where == "Mail"))
    end

    local function collectManualCandidates(seedRow)
        local out, seen = {}, {}
        local seedEid = resolveEventID(seedRow)
        local seedChar = type(seedRow) == "table" and seedRow.char or nil
        local seedCpNorm = normalizeCp(rowCounterparty(seedRow))

        local function tryAdd(r, isSeed)
            if type(r) ~= "table" then return end
            local e = r.extra or {}
            if not isSeed and e.serviceGroup and e.serviceGroup ~= "" then return end
            local eid = resolveEventID(r)
            if not eid or seen[eid] then return end
            if not isSeed then
                if seedChar and r.char and r.char ~= seedChar then return end
                if not isEligibleManualRow(r) then return end
                if seedCpNorm ~= "" and r.type ~= "CRAFT" then
                    if normalizeCp(rowCounterparty(r)) ~= seedCpNorm then return end
                end
            end
            seen[eid] = true
            out[#out + 1] = { row = r, eid = eid, isSeed = isSeed == true }
        end

        if seedRow then tryAdd(seedRow, true) end

        if ns.Store and ns.Store.IterDays and ns.Store.DayKey and ns.Store.Now then
            local nowTs = tonumber(seedRow and seedRow.time) or ns.Store.Now()
            local fromDay = ns.Store.DayKey(nowTs - 14 * 86400)
            local toDay = ns.Store.DayKey(math.max(nowTs, ns.Store.Now()) + 86400)
            ns.Store.IterDays(fromDay, toDay, function(_, list)
                for _, r in ipairs(list or {}) do
                    tryAdd(r, resolveEventID(r) == seedEid)
                end
            end, { desc = true })
        end
        for _, r in ipairs(UI.lastLedgerRows or {}) do
            tryAdd(r, resolveEventID(r) == seedEid)
        end

        table.sort(out, function(a, b)
            if a.isSeed ~= b.isSeed then return a.isSeed end
            local ta = tonumber(a.row.time) or 0
            local tb = tonumber(b.row.time) or 0
            if ta ~= tb then return ta > tb end
            return tostring(a.eid) > tostring(b.eid)
        end)
        while #out > 24 do out[#out] = nil end
        return out
    end

    local function paintManualModal(box, pal)
        if not box then return end
        pal = pal or getPalette()
        applySurface(box, "glass_r16", pal.cardBg, pal.borderStrong)
        if box.title then setTextColor(box.title, pal.text) end
        if box.statusFs then setTextColor(box.statusFs, pal.textSecondary) end
        if box.listCard then applySurface(box.listCard, "glass_r10", pal.cardAltBg or pal.cardBg, pal.border) end
        if box.emptyFs then setTextColor(box.emptyFs, pal.textMuted) end
        for _, rf in ipairs(box._rowPool or {}) do
            applySurface(rf, "glass_r8", pal.cardBg, pal.border)
            if rf.summaryFs then setTextColor(rf.summaryFs, pal.text) end
            if rf.checkBtn then stylePillToggle(rf.checkBtn, rf.selected == true, pal) end
            if rf.roleBtn then styleActionButton(rf.roleBtn, pal) end
        end
    end

    local function ensureManualRow(box, index)
        box._rowPool = box._rowPool or {}
        local rf = box._rowPool[index]
        if rf then return rf end
        local pal = getPalette()
        rf = CreateFrame("Frame", nil, box.scrollChild or box.listCard)
        rf:SetHeight(32)
        applySurface(rf, "glass_r8", pal.cardBg, pal.border)

        rf.checkBtn = makeModalButton(rf, "[ ]", 38, function()
            rf.selected = not rf.selected
            rf.checkBtn:SetText(rf.selected and "[x]" or "[ ]")
            stylePillToggle(rf.checkBtn, rf.selected, getPalette())
        end)
        rf.checkBtn:SetPoint("LEFT", rf, "LEFT", 6, 0)

        rf.roleBtn = makeModalButton(rf, "Role: Mat In", 104, function()
            local cur = rf.role or "mat_in"
            local nextRole = ROLE_ORDER[1]
            for i, rk in ipairs(ROLE_ORDER) do
                if rk == cur then
                    nextRole = ROLE_ORDER[(i % #ROLE_ORDER) + 1]
                    break
                end
            end
            rf.role = nextRole
            rf.roleBtn:SetText("Role: " .. (ROLE_LABELS[nextRole] or nextRole))
        end)
        rf.roleBtn:SetPoint("RIGHT", rf, "RIGHT", -6, 0)

        rf.summaryFs = rf:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        rf.summaryFs:SetPoint("LEFT", rf.checkBtn, "RIGHT", 8, 0)
        rf.summaryFs:SetPoint("RIGHT", rf.roleBtn, "LEFT", -8, 0)
        rf.summaryFs:SetJustifyH("LEFT")
        rf.summaryFs:SetWordWrap(false)
        applyFont(rf.summaryFs, 11, "regular")
        setTextColor(rf.summaryFs, pal.text)

        box._rowPool[index] = rf
        return rf
    end

    function UI.ShowManualServiceLink(seedRow)
        local pal = getPalette()
        local box = UI.manualServiceModal
        if not box then
            box = CreateFrame("Frame", nil, UI.content or _G.UIParent, "BackdropTemplate")
            UI.manualServiceModal = box
            box:SetFrameStrata("DIALOG")
            attachModalEscape(box)
            box:SetSize(700, 420)
            box:SetPoint("CENTER")
            box.title = text(box, "Link Rows as Service", -14, 14)
            box.statusFs = text(box, "", -36, 11, true)
            box.statusFs:SetWidth(668); box.statusFs:SetJustifyH("LEFT")

            local card = CreateFrame("Frame", nil, box)
            card:SetPoint("TOPLEFT", 14, -58)
            card:SetPoint("BOTTOMRIGHT", -14, 48)
            box.listCard = card

            local scroll = CreateFrame("ScrollFrame", nil, card, "UIPanelScrollFrameTemplate")
            scroll:SetPoint("TOPLEFT", 6, -6)
            scroll:SetPoint("BOTTOMRIGHT", -24, 6)
            if scroll.ScrollBar and H() and H().Theme and H().Theme.SlimScrollBar then
                H().Theme.SlimScrollBar(scroll.ScrollBar)
            end
            box.scroll = scroll

            local scrollChild = CreateFrame("Frame", nil, scroll)
            scrollChild:SetSize(642, 280)
            if scroll.SetScrollChild then scroll:SetScrollChild(scrollChild) end
            box.scrollChild = scrollChild

            local emptyFs = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            emptyFs:SetPoint("CENTER", card, "CENTER", 0, 0)
            emptyFs:SetWidth(460)
            emptyFs:SetJustifyH("CENTER")
            applyFont(emptyFs, 12, "regular")
            setTextColor(emptyFs, pal.textMuted)
            emptyFs:Hide()
            box.emptyFs = emptyFs

            box.rows = {}
            box._rowPool = {}

            box.confirmBtn = action(box, "Confirm Link", 14, -384, function()
                local entries = {}
                for _, rf in ipairs(box.rows or {}) do
                    if rf.selected and rf.eid and rf.eid ~= "" then
                        entries[#entries + 1] = { eid = rf.eid, role = rf.role or "mat_in" }
                    end
                end
                if #entries < 2 then
                    box.statusFs:SetText("|cff" .. getPalette().hexRed .. "Select at least 2 unlinked rows to link as a service.|r")
                    return
                end
                if not (ns.Store and ns.Store.LinkServiceGroup) then return end
                local res = ns.Store.LinkServiceGroup(entries)
                if res and res.ok == false then
                    box.statusFs:SetText("|cff" .. getPalette().hexRed .. tostring(res.err or "Failed to link service") .. "|r")
                    return
                end
                box:Hide()
                refresh()
            end, 110)

            box.closeBtn = action(box, "Cancel", 614, -384, function() box:Hide() end, 72)
            box.cancelBtn = box.closeBtn
        end

        box._seedRow = seedRow
        paintManualModal(box, pal)
        local items = collectManualCandidates(seedRow)
        box.rows = {}
        local rowStep = 36
        for i, entry in ipairs(items) do
            local rf = ensureManualRow(box, i)
            local r = entry.row
            local role = inferServiceRole(r)
            local cp = rowCounterparty(r)
            local itemTxt = rowItemLabel(r) or ((tonumber(r.total) or 0) ~= 0 and money(r.total, true, "table_analytics") or (r.type or "-"))
            local cashSuffix = ((tonumber(r.total) or 0) ~= 0 and rowItemLabel(r)) and ("  " .. money(r.total, true, "table_analytics")) or ""
            local cpSuffix = (cp ~= "") and ("  |cff" .. pal.hexBlue .. tostring(cp) .. "|r") or ""
            rf.data = r
            rf.eid = entry.eid
            rf.role = role
            rf.selected = entry.isSeed == true
            rf:ClearAllPoints()
            rf:SetPoint("TOPLEFT", box.scrollChild, "TOPLEFT", 4, -(i - 1) * rowStep - 4)
            rf:SetWidth(634)
            applySurface(rf, "glass_r8", pal.cardBg, pal.border)
            rf.checkBtn:SetText(rf.selected and "[x]" or "[ ]")
            stylePillToggle(rf.checkBtn, rf.selected, pal)
            rf.roleBtn:SetText("Role: " .. (ROLE_LABELS[role] or role))
            rf.summaryFs:SetText(when(r.time) .. "  [" .. tostring(r.type or "-") .. "]  " .. tostring(itemTxt) .. cashSuffix .. cpSuffix)
            rf:Show()
            box.rows[i] = rf
        end
        for i = #items + 1, #(box._rowPool or {}) do
            box._rowPool[i]:Hide()
        end
        if box.scrollChild then
            box.scrollChild:SetHeight(math.max(280, #items * rowStep + 8))
        end
        if #items == 0 then
            box.statusFs:SetText("No unlinked rows found.")
            box.emptyFs:SetText("No recent unlinked trade, mail, or craft rows available.")
            box.emptyFs:Show()
        else
            box.statusFs:SetText("Check the service legs and verify each role, then click Confirm Link.")
            box.emptyFs:Hide()
        end
        box.confirmBtn:SetEnabled(#items >= 2)
        box:Show()
        return box, items
    end

    function UI.ApplyServiceModalsTheme(pal)
        pal = pal or getPalette()
        paintPendingModal(UI.pendingServiceModal, pal)
        if UI.pendingServiceModal and UI.pendingServiceModal:IsShown() then
            local candidates = (ns.Model and ns.Model.FindPendingServices) and ns.Model.FindPendingServices() or (UI.pendingServiceModal._candidates or {})
            renderPendingModal(UI.pendingServiceModal, candidates)
        end
        paintManualModal(UI.manualServiceModal, pal)
    end
end

---------------------------------------------------------------------------------------------------
-- Unified Deep Analysis Screen (host.DeepAnalysis)
-- Lazy-built on first open; supports recipe, writ, crate, forged, and market item drill-downs.
---------------------------------------------------------------------------------------------------
;(function()
    local DeepAnalysis = {}
    host.DeepAnalysis = DeepAnalysis
    ns.DeepAnalysis = DeepAnalysis

    local TAB_RETURN_LABELS = {
        dashboard = "Dashboard",
        recipes = "Super List",
        vendor_crafter = "Vendor Crafter",
        disenchant_crafter = "Disenchantment Crafter",
        profit_spread = "Profit Spread",
        outliers = "Outliers",
        writs = "Writs",
        crates = "Crates",
        forged = "Forged",
        rep = "Reputation",
        all_items = "All Items",
        watchlist = "Watchlist",
        calc = "Calculator",
        calc_favor = "Favor Calc",
        calc_rep = "Rep Calc",
        an_overview = "Ledger",
        an_ledger = "Ledger",
        an_items = "Item Ledger",
        an_portfolio = "Portfolio",
        an_invest = "Investments",
        an_writs = "Writ Ledger",
        prof_path = "Leveling",
        prof_shop = "Leveling",
        prof_browse = "Leveling",
    }

    local state = {
        built = false,
        root = nil,
        target = nil,
        data = nil,
        window = "7d",
        scrollOffset = 0,
        lastDrillSection = nil,
        sectionAnchorY = {},
        studioCards = {},
        viewportW = 1060,
        viewportH = 620,
        contentH = 920,
        reagentRows = {},
        reagentUsedCount = 0,
        hasCraftBreakdown = false,
        craftSectionActive = false,
        craftSourceKind = nil,
        craftSourceText = nil,
        usedInRows = {},
        usedInShownCount = 0,
        usedInTotalCount = 0,
        usedInExpanded = false,
        usedInTargetItemID = nil,
        _recipeIndexCount = 0,
        _recipesByOutput = nil,
        _usedInByItem = nil,
        vcRow = nil,
        vcCapRows = {},
        vcCapUsed = 0,
        vcHistBuckets = {},
        vcHistMaxCount = 0,
        deRow = nil,
        deOutcomeRows = {},
        deOutcomeUsed = 0,
        allAhCard = nil,
        allAhFilter = "faction8",
        allAhSortCol = "min",
        allAhSortAsc = true,
        allAhData = nil,
        allAhRows = {},
        allAhUsedCount = 0,
        dirtyThemeRender = false,
        qlDualCache = nil,
        chartsRow = nil,
        chart24h = nil,
        chart7d = nil,
        baselineCard = nil,
        chartsCollapsed = true,
        charts24Pts = 0,
        charts7dPts = 0,
        _inSizeChanged = false,
    }

    local function daTheme()
        local h = H() or host
        return h and h.Theme or nil
    end

    local function hasSnapshotUI()
        local h = H() or host
        if not h then return false end
        if h.HasSnapshots and h.HasSnapshots() then return true end
        if h.app and h.app.snapshotExtension ~= nil then return true end
        return false
    end

    local function daPal()
        return (getPalette())
    end

    local function daLinkColor(pal)
        local T = daTheme()
        if (pal and pal.mode ~= "light") and (T and T.IsCustomSkin and T.IsCustomSkin()) then
            return { 0.42, 0.84, 1.00, 1.0 }
        end
        return (pal and (pal.textBlue or pal.accentBlue or pal.text)) or { 0.42, 0.84, 1.00, 1.0 }
    end

    local function daHex(pal, key, fallbackKey)
        local T = daTheme()
        if T and T.PalHex then
            local fb = (fallbackKey and pal and pal[fallbackKey]) or nil
            return T.PalHex(key, fb, pal)
        end
        local v = pal and (pal[key] or (fallbackKey and pal[fallbackKey]) or pal.hexText)
        return "|cff" .. tostring(v or "ffffff")
    end

    local function daMoney(copper, signed, sectionKey)
        if not readable(copper) or copper == nil then return "-" end
        local n = tonumber(copper)
        if not n or n ~= n or n == math.huge or n == -math.huge then return "-" end
        local sec = sectionKey or "table_analytics"
        local T = daTheme()
        if T and T.FormatMoneyParts then
            local parts = T.FormatMoneyParts(n, signed, true, nil, sec)
            if type(parts) == "table" and parts.text then return parts.text end
        end
        local h = H() or host
        if h and h.FormatMoneyCompact then
            local s = h.FormatMoneyCompact(math.abs(n), false, sec)
            if signed then
                local pal = daPal()
                if n > 0 then return daHex(pal, "hexGreen") .. "+|r" .. s
                elseif n < 0 then return daHex(pal, "hexRed") .. "-|r" .. s end
            elseif n < 0 then
                local pal = daPal()
                return daHex(pal, "hexRed") .. "-|r" .. s
            end
            return s
        end
        return formatMoneyApple(n, signed, sec)
    end

    local function daNum(v)
        local n = tonumber(v)
        if not n or n ~= n or n == math.huge or n == -math.huge then return "-" end
        return groupThousands(math.floor(n + 0.5))
    end

    local function daRate(v)
        local n = tonumber(v)
        if not n or n ~= n or n == math.huge or n == -math.huge then return "-" end
        local T = daTheme()
        if T and T.FormatSalesPerDay then return T.FormatSalesPerDay(n) end
        if n >= 10 then return string.format("%.0f", n) end
        if n >= 1 then return string.format("%.1f", n) end
        return string.format("%.2f", n)
    end

    local function daPct(v, showPlus)
        local n = tonumber(v)
        if not n or n ~= n or n == math.huge or n == -math.huge then return "-" end
        if showPlus then return string.format("%+.1f%%", n) end
        return string.format("%.1f%%", n)
    end

    local function stripCodes(str)
        if type(str) ~= "string" then return "" end
        local s = str:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "")
        return s
    end

    local function truncateText(str, maxLen)
        local s = stripCodes(tostring(str or ""))
        if #s <= maxLen then return s end
        return s:sub(1, math.max(1, maxLen - 3)) .. "..."
    end

    local function makeCard(parent, kind, fillKey, strokeKey, accentKey)
        local f = CreateFrame("Frame", nil, parent)
        local T = daTheme()
        f._daFillKey = fillKey or "cardBg"
        f._daAccentKey = accentKey
        if T and T.NineApple then
            f._daSurf = T.NineApple(f, kind or "glass_r10", fillKey or "cardBg", strokeKey or "border", { noSpecular = true })
        else
            local pal = daPal()
            applySurface(f, kind or "glass_r10", pal[fillKey or "cardBg"] or pal.cardBg, pal[strokeKey or "border"] or pal.border)
        end
        local uih = host._uiHelpers
        if uih and uih.ensureStudioChrome then
            uih.ensureStudioChrome(f, "_daStudioBg", "_daBorderEdges", "_daTopEdge")
        else
            local studioBg = f:CreateTexture(nil, "BACKGROUND", nil, 2)
            studioBg:SetPoint("TOPLEFT", 1, -1)
            studioBg:SetPoint("BOTTOMRIGHT", -1, 1)
            studioBg:Hide()
            f._daStudioBg = studioBg
            local topEdge = f:CreateTexture(nil, "BORDER", nil, 3)
            topEdge:SetPoint("TOPLEFT", 1, -1)
            topEdge:SetPoint("TOPRIGHT", -1, -1)
            topEdge:SetHeight(2)
            topEdge:Hide()
            f._daTopEdge = topEdge
            local edges = {}
            for _, side in ipairs({ "top", "bottom", "left", "right" }) do
                local e = f:CreateTexture(nil, "BORDER", nil, 2)
                if side == "top" then e:SetPoint("TOPLEFT", 0, 0); e:SetPoint("TOPRIGHT", 0, 0); e:SetHeight(1)
                elseif side == "bottom" then e:SetPoint("BOTTOMLEFT", 0, 0); e:SetPoint("BOTTOMRIGHT", 0, 0); e:SetHeight(1)
                elseif side == "left" then e:SetPoint("TOPLEFT", 0, 0); e:SetPoint("BOTTOMLEFT", 0, 0); e:SetWidth(1)
                else e:SetPoint("TOPRIGHT", 0, 0); e:SetPoint("BOTTOMRIGHT", 0, 0); e:SetWidth(1) end
                e:Hide(); edges[#edges + 1] = e
            end
            f._daBorderEdges = edges
        end
        state.studioCards[#state.studioCards + 1] = f
        return f
    end

    local function makeFs(parent, size, weight, justify, colorKey)
        local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        applyFont(fs, size or 11, weight or "regular")
        fs:SetJustifyH(justify or "LEFT")
        if fs.SetJustifyV then fs:SetJustifyV("MIDDLE") end
        local pal = daPal()
        setTextColor(fs, pal[colorKey or "text"] or pal.text)
        fs._daColorKey = colorKey or "text"
        fs._daFontSize = size or 11
        fs._daFontWeight = weight or "regular"
        return fs
    end

    local function showItemTooltip(owner, itemID)
        local id = tonumber(itemID)
        if not id or id <= 0 or not _G.GameTooltip then return end
        local tip = _G.GameTooltip
        tip:SetOwner(owner, "ANCHOR_RIGHT")
        if tip.SetItemByID then
            tip:SetItemByID(id)
        elseif tip.SetHyperlink then
            tip:SetHyperlink("item:" .. tostring(id))
        end
        local h = H() or host
        if h and h.AppendCrateTooltip then h.AppendCrateTooltip(tip, id) end
        local T = daTheme()
        if T and T.LiftTooltip then T.LiftTooltip(tip) end
        tip:Show()
    end

    local function hideTooltip()
        if _G.GameTooltip and _G.GameTooltip.Hide then _G.GameTooltip:Hide() end
    end

    local function getActiveEcon()
        local h = H() or host
        local info = (h and h.CurrentEconomyInfo) and h.CurrentEconomyInfo() or nil
        local resolveFn = (h and h.ResolveEconKey) or (ns and ns.ResolveEconKey)
        if type(resolveFn) == "function" then
            local ok, ek = pcall(resolveFn, info)
            if ok and type(ek) == "string" and ek ~= "" then
                return ek, type(info) == "table" and info or nil
            end
        end
        if type(info) == "table" then return info.effectiveKey, info end
        return nil, nil
    end

    local function getOwnedTotal(itemID)
        local id = tonumber(itemID)
        if not id or id <= 0 then return 0 end
        if _G.MerchantMasterAPI and _G.MerchantMasterAPI.GetOwnedCountByID then
            return tonumber(_G.MerchantMasterAPI.GetOwnedCountByID(id)) or 0
        end
        return 0
    end

    local function getTargetItemID(target)
        if type(target) ~= "table" then return nil end
        local r = target.row
        local rec = target.recipe or (r and r.recipe)
        return tonumber(target.itemID
            or (r and (r.outputItemID or r.writID or r.crateID or r.itemID))
            or (rec and rec.outputItemID))
    end

    local function isPlaceholderItemName(s)
        return type(s) == "string" and (s == "" or s:match("^Item #%d+$") ~= nil or s:match("^Item %d+$") ~= nil)
    end

    local function getTargetTitle(target, data)
        local h = H() or host
        local id = getTargetItemID(target)
        local r = target and target.row
        if data and data.title and not isPlaceholderItemName(data.title) then return data.title end
        if r then
            local rn = r.name or r.writFullName or r.crateFullName or r.crateName
            if rn and not isPlaceholderItemName(rn) then return rn end
        end
        if target and target.name and not isPlaceholderItemName(target.name) then return target.name end
        if id and h and h.ItemName then
            local resolved = h.ItemName(id)
            if type(resolved) == "string" and resolved ~= "" then
                if target and isPlaceholderItemName(target.name) and not isPlaceholderItemName(resolved) then
                    target.name = resolved
                end
                return resolved
            end
        end
        if target and type(target.name) == "string" and target.name ~= "" then return target.name end
        return id and ("Item #" .. tostring(id)) or "Deep Analysis"
    end

    local function getTargetIcon(target, data)
        local h = H() or host
        local id = getTargetItemID(target)
        local r = target and target.row
        local ic = (data and data.icon) or (r and (r.icon or r.crateIcon)) or (target and target.icon)
        if not ic and id and h and h.ItemIcon then ic = h.ItemIcon(id) end
        return ic or (h and h.QUESTION_ICON) or 134400
    end

    local function resolveDemandRate(md)
        if type(md) ~= "table" then return nil end
        if md.effectiveDailySold ~= nil then return tonumber(md.effectiveDailySold) end
        if md.dailySold ~= nil then return tonumber(md.dailySold) end
        return tonumber(md.snapDailySold or md.localClearsPerDay or md.personalDailySold)
    end

    local function resolveDemandSource(md)
        if type(md) ~= "table" then return nil end
        if type(md.displayScopeLabel) == "string" and md.displayScopeLabel ~= "" then
            return md.displayScopeLabel
        end
        if type(md.scopeLabel) == "string" and md.scopeLabel ~= "" then
            return md.scopeLabel
        end
        local raw = md.demandSource or md.source or nil
        if raw == "Blizz" then return "AH Snapshots (Est.)"
        elseif raw == "Blizz+You" then return "AH Snapshots + You"
        elseif raw == "Local" then return "Local AH Scans (Est.)"
        elseif raw == "Local+You" then return "Local Scans + You"
        elseif raw == "TSM" then return "TSM Region (Opt-In)"
        elseif raw == "TSM+You" then return "TSM Region + You"
        elseif raw == "Personal" then return "Your AH Sales (Floor)"
        end
        return raw
    end

    local function paintMutedFs(fs, color, mutedFlag, alphaFactor)
        if not fs then return end
        if color then
            setTextColor(fs, { color[1], color[2], color[3], (color[4] or 1) * (mutedFlag and (alphaFactor or 0.60) or 1) })
        end
        if fs.SetAlpha then
            fs:SetAlpha(mutedFlag and (alphaFactor or 0.60) or 1.0)
        end
    end

    local function formatProfLabel(profKey)
        if not profKey or profKey == "" then return nil end
        local key = tostring(profKey)
        local h = H() or host
        if h and h.PROF_LABELS and h.PROF_LABELS[key] then
            return tostring(h.PROF_LABELS[key])
        end
        if h and h.PROF_META and h.PROF_META[key] and h.PROF_META[key].label then
            return tostring(h.PROF_META[key].label)
        end
        local formatted = key:gsub("_", " "):gsub("(%a)([%w']*)", function(a, b)
            return a:upper() .. b:lower()
        end)
        return formatted
    end

    local function ensureRecipeIndexes()
        local h = H() or host
        local recs = (h and h.RECIPES) or {}
        local count = #recs
        if state._recipesByOutput and state._usedInByItem and state._recipeIndexCount == count then
            return state._recipesByOutput, state._usedInByItem
        end
        local byOut, usedBy = {}, {}
        for _, rec in ipairs(recs) do
            local outID = tonumber(rec.outputItemID)
            if outID and outID > 0 and type(rec.reagents) == "table" and #rec.reagents > 0 then
                local list = byOut[outID]
                if not list then list = {}; byOut[outID] = list end
                list[#list + 1] = rec
            end
            local reqQtyByID = {}
            for _, rg in ipairs(rec.reagents or {}) do
                local rid = tonumber(rg.itemID or rg.id or rg[1])
                local rqty = tonumber(rg.qty or rg[2]) or 1
                if rid and rid > 0 and rid ~= outID and rqty > 0 then
                    reqQtyByID[rid] = (reqQtyByID[rid] or 0) + rqty
                end
            end
            for rid, q in pairs(reqQtyByID) do
                local uList = usedBy[rid]
                if not uList then uList = {}; usedBy[rid] = uList end
                uList[#uList + 1] = { recipe = rec, qty = q }
            end
        end
        state._recipeIndexCount = count
        state._recipesByOutput = byOut
        state._usedInByItem = usedBy
        return byOut, usedBy
    end

    local function chooseBestCraftRecipe(itemID, target)
        local r = target and target.row or nil
        local rec = (target and target.recipe) or (r and r.recipe) or nil
        if type(rec) == "table" and type(rec.reagents) == "table" and #rec.reagents > 0 then
            return rec
        end
        if not itemID or itemID <= 0 then return nil end
        local byOut = ensureRecipeIndexes()
        local list = byOut and byOut[itemID]
        if not list or #list == 0 then return nil end
        local best = nil
        for _, cand in ipairs(list) do
            if not best then
                best = cand
            else
                local aCd = (cand.cd ~= nil and cand.cd ~= false and cand.cd ~= 0) and 1 or 0
                local bCd = (best.cd ~= nil and best.cd ~= false and best.cd ~= 0) and 1 or 0
                if aCd ~= bCd then
                    if aCd < bCd then best = cand end
                else
                    local aSk = tonumber(cand.skill) or 9999
                    local bSk = tonumber(best.skill) or 9999
                    if aSk ~= bSk then
                        if aSk < bSk then best = cand end
                    elseif (tonumber(cand.spellID) or 999999) < (tonumber(best.spellID) or 999999) then
                        best = cand
                    end
                end
            end
        end
        return best
    end

    local function classifyNonCraftableSource(itemID, target)
        if not itemID or itemID <= 0 then
            return "not_craftable", "Not craftable"
        end
        local h = H() or host
        local r = target and target.row or nil
        local g = h and h.GATHER_BY_ITEM and h.GATHER_BY_ITEM[itemID] or nil
        if g then
            local profLbl = formatProfLabel(g.prof) or "Gather"
            local sk = tonumber(g.skill)
            return "drop", "Not craftable  |  Drop (" .. profLbl .. (sk and (" " .. tostring(sk)) or "") .. ")"
        end
        local item = h and h.ITEMS and h.ITEMS[itemID] or nil
        local vBuy = (h and h.VENDOR_REAGENTS and h.VENDOR_REAGENTS[itemID])
            or (item and tonumber(item.vendorPrice))
            or (r and tonumber(r.vendorBuy))
            or (h and h.GetVendorBuyPrice and h.GetVendorBuyPrice(itemID, nil, false))
        if (vBuy and vBuy > 0) or (r and r.itemType == "vendor") then
            return "vendor", "Not craftable  |  Vendor"
                .. ((vBuy and vBuy > 0) and (" (" .. daMoney(vBuy, false) .. ")") or "")
        end
        local deMeta = h and h.DE_ITEM_META and h.DE_ITEM_META[itemID] or nil
        if item or deMeta or (r and (r.itemType == "material" or r.itemType == "scroll" or r.itemType == "turnin" or r.itemType == "gather")) then
            local sl = (r and type(r.sourceLabel) == "string" and r.sourceLabel ~= "") and stripCodes(r.sourceLabel) or ""
            if sl ~= "" and sl ~= "-" then
                if sl:find("Drop", 1, true) then
                    return "drop", "Not craftable  |  " .. sl
                end
                return "drop", "Not craftable  |  Drop (" .. sl .. ")"
            end
            return "drop", "Not craftable  |  Drop"
        end
        return "not_craftable", "Not craftable"
    end

    local function collectUsedInEntries(itemID, econKey)
        if not itemID or itemID <= 0 then return {} end
        local _, usedBy = ensureRecipeIndexes()
        local rawList = usedBy and usedBy[itemID]
        if not rawList or #rawList == 0 then return {} end
        local h = H() or host
        local out = {}
        local evalStarted = false
        if h and type(h.BeginEval) == "function" then
            evalStarted = pcall(h.BeginEval, h.app and h.app.getUIPriceBank and h.app.getUIPriceBank())
        end
        pcall(function()
            for _, e in ipairs(rawList) do
                local rec = e.recipe
                local oid = tonumber(rec.outputItemID)
                local rName = rec.name or (oid and h and h.ItemName and h.ItemName(oid)) or "Recipe"
                local outPrice = nil
                if oid and h then
                    if type(h.GetCanonicalItemPrice) == "function" then
                        local can = h.GetCanonicalItemPrice(oid, econKey)
                        if type(can) == "table" and tonumber(can.price) and tonumber(can.price) > 0 then
                            outPrice = tonumber(can.price)
                        elseif not (type(can) == "table" and can.isAbsent) and type(h.GetItemMarketPrice) == "function" then
                            outPrice = h.GetItemMarketPrice(oid)
                        end
                    elseif type(h.GetItemMarketPrice) == "function" then
                        outPrice = h.GetItemMarketPrice(oid)
                    end
                    if (not outPrice or outPrice <= 0) and type(h.GetFallbackMarketPrice) == "function" then
                        outPrice = h.GetFallbackMarketPrice(oid)
                    end
                end
                out[#out + 1] = {
                    recipe = rec,
                    qty = e.qty or 1,
                    outID = oid,
                    name = rName,
                    price = (outPrice and outPrice > 0) and outPrice or nil,
                }
            end
        end)
        if evalStarted and h and type(h.EndEval) == "function" then
            pcall(h.EndEval)
        end
        table.sort(out, function(a, b)
            local ap = a.price or -1
            local bp = b.price or -1
            if ap ~= bp then return ap > bp end
            if a.qty ~= b.qty then return a.qty > b.qty end
            return tostring(a.name or "") < tostring(b.name or "")
        end)
        return out
    end

    local function resolveCraftBundle(target, itemID, econKey, win, applyAHCut)
        local h = H() or host
        local a = app()
        local kind = target.kind or "recipe"
        local r = target.row or {}
        local rec = target.recipe or r.recipe
        if kind ~= "recipe" and kind ~= "item" then
            return nil, nil, nil, nil
        end
        local craftRec = (kind == "recipe") and rec or chooseBestCraftRecipe(itemID, target)
        if not craftRec then
            return nil, nil, nil, nil
        end
        local craftRow = (kind == "recipe" and target.row) or nil
        local ctx = {}
        if a and a.getRecipeStatsContext then
            for k, v in pairs(a.getRecipeStatsContext()) do ctx[k] = v end
        end
        for k, v in pairs(target.context or {}) do ctx[k] = v end
        ctx.kind = "recipe"
        local priceVer = (h and h.GetPriceDataRevision and h.GetPriceDataRevision()) or (h and h.priceCacheEpoch) or 0
        local d = db()
        local tCtx = target.context
        local craftRouteSig = tostring((tCtx and tCtx.subCraftMode) or d.subCraftMode or "smart") .. "|"
            .. tostring((a and a._subCraftOverrideEpoch) or 0) .. "|"
            .. tostring((tCtx and tCtx.crateMode) or d.crateMode or "cheapest") .. "|"
            .. tostring((tCtx and tCtx.writMode) or d.writMode or "cheapest") .. "|"
            .. tostring((tCtx and tCtx.forgedMode) or d.forgedMode or "self_funded")
        local isVcDc = (craftRow ~= nil) and (craftRow.avgVendor ~= nil or craftRow.avgDE ~= nil)
        local qlRow = craftRow
        if isVcDc then
            local origRow = craftRow
            local origFresh = (origRow._daPriceVer == nil or origRow._daPriceVer == priceVer)
                and (origRow._daRouteSig == nil or origRow._daRouteSig == craftRouteSig)
            local cached = origRow._daRecipeRow
            if type(cached) == "table" and cached.recipe == craftRec
                and cached._daPriceVer == priceVer and cached._daRouteSig == craftRouteSig then
                qlRow = cached
            else
                local rebuilt = nil
                if h and h.RecipeStats and h.RecipeStats.Get then
                    rebuilt = h.RecipeStats.Get(craftRec, ctx)
                elseif h and h.BuildRecipeRow then
                    rebuilt = h.BuildRecipeRow(craftRec, ctx)
                end
                if rebuilt then
                    rebuilt._daPriceVer = priceVer
                    rebuilt._daRouteSig = craftRouteSig
                    origRow._daRecipeRow = rebuilt
                    qlRow = rebuilt
                end
            end
            if origFresh then
                origRow._daPriceVer = priceVer
                origRow._daRouteSig = craftRouteSig
                craftRow = origRow
            else
                craftRow = qlRow
            end
        elseif kind == "item" and type(target._daItemCraftRow) == "table"
            and target._daItemCraftRow.recipe == craftRec
            and target._daItemCraftRow._daPriceVer == priceVer
            and target._daItemCraftRow._daRouteSig == craftRouteSig then
            craftRow = target._daItemCraftRow
            qlRow = craftRow
        elseif not craftRow or not craftRow.recipe then
            if h and h.RecipeStats and h.RecipeStats.Get then
                craftRow = h.RecipeStats.Get(craftRec, ctx)
            elseif h and h.BuildRecipeRow then
                craftRow = h.BuildRecipeRow(craftRec, ctx)
            end
            if craftRow then
                if kind == "recipe" then
                    target.row = craftRow
                elseif kind == "item" then
                    target._daItemCraftRow = craftRow
                end
            end
            qlRow = craftRow
        elseif (craftRow._daPriceVer ~= nil and craftRow._daPriceVer ~= priceVer)
            or (craftRow._daRouteSig ~= nil and craftRow._daRouteSig ~= craftRouteSig) then
            local rebuilt = nil
            if h and h.RecipeStats and h.RecipeStats.Get then
                rebuilt = h.RecipeStats.Get(craftRec, ctx)
            elseif h and h.BuildRecipeRow then
                rebuilt = h.BuildRecipeRow(craftRec, ctx)
            end
            if rebuilt then
                craftRow = rebuilt
                if kind == "recipe" then target.row = rebuilt end
            end
            qlRow = craftRow
        end
        if craftRow then
            craftRow._daPriceVer = priceVer
            craftRow._daRouteSig = craftRouteSig
        end
        if not qlRow or not (h and h.RecipeStats and h.RecipeStats.BuildQuickLook) then
            return nil, craftRow, craftRec, nil
        end
        local cacheKey = tostring(kind) .. "|" .. tostring(itemID or 0) .. "|"
            .. tostring(craftRec.spellID or 0) .. "|" .. tostring(econKey or "") .. "|"
            .. tostring(priceVer) .. "|" .. tostring(applyAHCut) .. "|" .. craftRouteSig
        local function buildWin(w)
            local wCtx = {}
            for k, v in pairs(ctx) do wCtx[k] = v end
            wCtx.kind = "recipe"
            wCtx.window = w
            return h.RecipeStats.BuildQuickLook(qlRow, wCtx)
        end
        local q24, q7
        if state.qlDualCache and state.qlDualCache.key == cacheKey then
            q24 = state.qlDualCache.ql24
            q7 = state.qlDualCache.ql7d
            if win == "24h" and not q24 then q24 = buildWin("24h"); state.qlDualCache.ql24 = q24 end
            if win ~= "24h" and not q7 then q7 = buildWin("7d"); state.qlDualCache.ql7d = q7 end
        else
            q24 = buildWin("24h")
            q7 = buildWin("7d")
            state.qlDualCache = { key = cacheKey, ql24 = q24, ql7d = q7 }
        end
        local qActive = (win == "24h") and (q24 or q7) or (q7 or q24)
        return qActive, craftRow, craftRec, { ql24 = q24, ql7d = q7 }
    end

    local function buildItemDeepData(target, itemID, econKey)
        local h = H() or host
        local win = (db().quickLookWindow == "24h") and "24h" or "7d"
        local canon = (itemID and h and h.GetCanonicalItemPrice) and h.GetCanonicalItemPrice(itemID, econKey) or nil
        local livePrice = (canon and canon.price)
            or (not (canon and canon.isAbsent) and itemID and h and h.GetItemMarketPrice and h.GetItemMarketPrice(itemID))
            or nil
        local snapPrice, snapRec = nil, nil
        if h and h.QueryLocalSnapshot then
            snapPrice, snapRec = h.QueryLocalSnapshot(itemID, econKey)
        end
        local val7d = (itemID and h and h.GetItemMarketValue7d and h.GetItemMarketValue7d(itemID, econKey)) or nil
        local vendorSell = (h and h.GetVendorSellPrice and h.GetVendorSellPrice(itemID)) or nil
        local dep24 = (h and h.GetAHListingDeposit and h.GetAHListingDeposit(itemID, 3, 1, nil, econKey)) or nil
        local listed = (canon and canon.listed ~= nil and canon.listed)
            or (h and h.GetNumListed and h.GetNumListed(itemID))
            or (snapRec and (snapRec.numAuctions or snapRec.quantity or snapRec.qty)) or nil
        local md = (h and h.GetMultiSourceDemand and h.GetMultiSourceDemand(itemID, econKey)) or nil
        local salesPerDay = resolveDemandRate(md)
        local demandSrc = resolveDemandSource(md)
        local demandInfo = (h and h.EvaluateMarketDemand and h.EvaluateMarketDemand(listed, salesPerDay, true)) or nil
        local hm = (h and h.Pricing and h.Pricing.GetItemHeatmap and h.Pricing.GetItemHeatmap(itemID, econKey)) or nil
        local overall = hm and hm.overall or nil
        local tName = (target and type(target.name) == "string" and not isPlaceholderItemName(target.name)) and target.name or nil
        local resolvedName = (not tName and itemID and h and h.ItemName) and h.ItemName(itemID) or nil
        local name = tName or resolvedName or (target and target.name) or ("Item #" .. tostring(itemID))
        if target and isPlaceholderItemName(target.name) and type(resolvedName) == "string" and not isPlaceholderItemName(resolvedName) then
            target.name = resolvedName
        end
        local icon = (target and target.icon) or (h and h.ItemIcon and h.ItemIcon(itemID)) or (h and h.QUESTION_ICON) or 134400

        -- Build window-aware fallback output series (24h trend/hourly vs 7d trend/daily) so 24h/7d toggle visibly updates non-craft items
        local ms = h and h.MarketScan
        local seriesVals, seriesCount, seriesPct, seriesUnit = {}, 0, nil, (win == "24h" and "h" or "d")
        if win == "24h" and itemID and ms and type(ms.GetItemTrend24h) == "function" then
            local ok, t24 = pcall(ms.GetItemTrend24h, itemID, econKey)
            if ok and type(t24) == "table" and type(t24.points) == "table" then
                seriesPct = tonumber(t24.trendPct)
                for _, pt in ipairs(t24.points) do
                    local p = tonumber(pt.price)
                    if p and p > 0 then
                        seriesCount = seriesCount + 1
                        seriesVals[seriesCount] = p
                    end
                end
            end
        elseif win ~= "24h" and itemID and ms and type(ms.GetItemTrend7d) == "function" then
            local ok, t7 = pcall(ms.GetItemTrend7d, itemID, econKey)
            if ok and type(t7) == "table" and type(t7.points) == "table" then
                seriesPct = tonumber(t7.trendPct)
                for _, pt in ipairs(t7.points) do
                    local p = tonumber(pt.price)
                    if p and p > 0 then
                        seriesCount = seriesCount + 1
                        seriesVals[seriesCount] = p
                    end
                end
            end
        end
        if seriesCount < 2 and win ~= "24h" and hm and hm.daily then
            seriesVals, seriesCount, seriesUnit = {}, 0, "d"
            for dow = 1, 7 do
                local dv = hm.daily[dow]
                if dv and dv.avgPrice and dv.avgPrice > 0 then
                    seriesCount = seriesCount + 1
                    seriesVals[seriesCount] = dv.avgPrice
                end
            end
        end
        local seriesPoints = nil
        if seriesCount < 2 and hm and hm.hourly then
            seriesVals, seriesCount, seriesUnit = {}, 0, "h"
            seriesPoints = {}
            for hr = 0, 23 do
                local hv = hm.hourly[hr]
                if hv and hv.avgPrice and hv.avgPrice > 0 then
                    seriesCount = seriesCount + 1
                    seriesVals[seriesCount] = hv.avgPrice
                    local lbl = string.format("%02d:00", hr)
                    seriesPoints[seriesCount] = { day = lbl, label = lbl, value = hv.avgPrice, sortKey = hr }
                end
            end
        end
        if seriesPct == nil and seriesCount >= 2 then
            local firstP, lastP = seriesVals[1], seriesVals[seriesCount]
            if firstP and firstP > 0 and lastP then
                seriesPct = ((lastP - firstP) / firstP) * 100
            end
        end
        if seriesCount == 0 and livePrice and livePrice > 0 then
            seriesVals[1] = livePrice
            seriesCount = 1
        end
        local outputSeries = {
            values = seriesVals,
            points = seriesPoints,
            count = seriesCount,
            last = livePrice or (overall and overall.avgPrice) or nil,
            pct = seriesPct,
            days = seriesCount,
            unit = seriesUnit,
        }

        local wowheadURL, wowheadCA = nil, nil
        if h and h.GetRecipeWowheadURL then
            local url, label, kind = h.GetRecipeWowheadURL({ itemID = itemID, name = name })
            if url then
                wowheadURL = url
                wowheadCA = { wowheadURL = url, wowheadLabel = label or name, wowheadKind = kind or "item", recipeName = name }
            end
        end

        local hasSnaps = hasSnapshotUI()
        local overviewRows = {
            { key = "sellPrice", label = "Market price", qtyText = "1x", liveValue = livePrice, valueKind = "money", series = outputSeries, lowerIsBetter = false },
            hasSnaps
                and { key = "snapValue", label = "Snapshot 7d value", qtyText = "7d", liveValue = val7d or (snapRec and snapRec.marketValue) or (overall and overall.avgPrice) or snapPrice, valueKind = "money", fixed = true }
                or  { key = "liveAvg", label = "Live AH history", qtyText = win, liveValue = outputSeries.last, valueKind = "money", series = outputSeries, lowerIsBetter = false },
            { key = "vendorFloor", label = "Vendor sell floor", qtyText = "Vendor", liveValue = vendorSell, valueKind = "money", fixed = true },
            { key = "deposit24", label = "24h AH deposit", qtyText = "24h", liveValue = dep24, valueKind = "money", fixed = true },
            { key = "salesPerDay", label = "Sales per day", qtyText = "1d", liveValue = salesPerDay, valueKind = "rate", salesSource = demandSrc },
            { key = "ahListed", label = "AH listed", qtyText = "AH", liveValue = listed, valueKind = "int", lowerIsBetter = true },
        }

        return {
            kind = "item",
            itemID = itemID,
            title = name,
            icon = icon,
            window = win,
            output = outputSeries,
            liveListed = listed,
            liveSalesPerDay = salesPerDay,
            salesSource = demandSrc,
            demandInfo = demandInfo,
            marketDemand = md,
            snapPrice = snapPrice,
            snapRec = snapRec,
            vendorSell = vendorSell,
            dep24 = dep24,
            overviewRows = overviewRows,
            movers = {},
            sourceInfo = { wowheadURL = wowheadURL, wowheadCA = wowheadCA },
        }
    end

    local function scrollTopInset()
        local hdrH = (state.header and state.header.GetHeight and tonumber(state.header:GetHeight())) or 54
        return hdrH + ((state.macroStrip and state.macroStrip:IsShown()) and 36 or 6)
    end

    local function syncBodyTopOffset()
        if not state.root then return end
        local hdrH = (state.header and state.header.GetHeight and tonumber(state.header:GetHeight())) or 54
        if state.macroStrip then
            state.macroStrip:ClearAllPoints()
            state.macroStrip:SetPoint("TOPLEFT", state.root, "TOPLEFT", 0, -(hdrH + 4))
            state.macroStrip:SetPoint("TOPRIGHT", state.root, "TOPRIGHT", 0, -(hdrH + 4))
        end
        local bodyTop = scrollTopInset()
        if state.scrollFrame then
            state.scrollFrame:ClearAllPoints()
            state.scrollFrame:SetPoint("TOPLEFT", 0, -bodyTop)
            state.scrollFrame:SetPoint("BOTTOMRIGHT", -12, 0)
        end
        if state.scrollBar then
            state.scrollBar:ClearAllPoints()
            state.scrollBar:SetPoint("TOPRIGHT", -2, -(bodyTop + 2))
            state.scrollBar:SetPoint("BOTTOMRIGHT", -2, 4)
        end
        if state.emptyCard then
            state.emptyCard:ClearAllPoints()
            state.emptyCard:SetPoint("TOPLEFT", state.root, "TOPLEFT", 0, -(hdrH + 6))
            state.emptyCard:SetPoint("BOTTOMRIGHT", state.root, "BOTTOMRIGHT", 0, 0)
        end
    end

    local function resolveMacroMood(ms, palM)
        local hh = H()
        local rmm = hh and hh.RealmMarketModel
        local moodNum = tonumber(ms and ms.mood)
        local rawM = tostring((ms and ms.mLbl) or "Balanced")
        local plain
        if rmm and type(rmm.PlainMoodText) == "function" then
            plain = rmm.PlainMoodText(moodNum, rawM)
        else
            local lowerM = rawM:lower()
            if (moodNum and moodNum <= -0.15) or (not moodNum and (lowerM:find("buyer") or lowerM:find("flood") or lowerM:find("cheap") or lowerM:find("buy"))) then
                plain = "Good to Buy"
            elseif (moodNum and moodNum >= 0.15) or (not moodNum and (lowerM:find("seller") or lowerM:find("drain") or lowerM:find("spike") or lowerM:find("sell"))) then
                plain = "Good to Sell"
            else
                plain = "Balanced"
            end
        end
        local col = (palM and palM.accentBlue) or { 0.26, 0.62, 0.98, 1 }
        local tipLabel = plain
        if plain == "Good to Buy" then
            col = (palM and palM.accentGreen) or { 0.16, 0.84, 0.48, 1 }
            tipLabel = "Good to Buy (Buyer's Market)"
        elseif plain == "Good to Sell" then
            col = (palM and palM.accentRed) or { 0.95, 0.32, 0.30, 1 }
            tipLabel = "Good to Sell (Seller's Market)"
        end
        return plain, tipLabel, col
    end

    local function updateScrollMetrics()
        if not state.built or not state.scrollFrame or not state.scrollChild then return end
        local vpH = math.max(120, state.viewportH - (scrollTopInset() + 4))
        local maxScroll = math.max(0, state.contentH - vpH)
        state.scrollOffset = math.max(0, math.min(state.scrollOffset or 0, maxScroll))
        state.scrollChild:SetHeight(math.max(state.contentH, vpH))
        if state.scrollFrame.SetVerticalScroll then
            state.scrollFrame:SetVerticalScroll(state.scrollOffset)
        end
        if state.scrollFrame.UpdateScrollChildRect then
            state.scrollFrame:UpdateScrollChildRect()
        end
        local bar = state.scrollBar
        if bar then
            if maxScroll > 1 then
                if bar.SetMinMaxValues then bar:SetMinMaxValues(0, maxScroll) end
                if bar.SetValue then bar:SetValue(state.scrollOffset) end
                bar:Show()
            else
                if bar.SetMinMaxValues then bar:SetMinMaxValues(0, 0) end
                if bar.SetValue then bar:SetValue(0) end
                bar:Hide()
            end
        end
    end

    local function setScrollOffset(v)
        local vpH = math.max(120, state.viewportH - (scrollTopInset() + 4))
        local maxScroll = math.max(0, state.contentH - vpH)
        state.scrollOffset = math.max(0, math.min(tonumber(v) or 0, maxScroll))
        if state.scrollFrame and state.scrollFrame.SetVerticalScroll then
            state.scrollFrame:SetVerticalScroll(state.scrollOffset)
        end
        if state.scrollBar and state.scrollBar.SetValue then
            state.scrollBar:SetValue(state.scrollOffset)
        end
    end

    local function bindScrollWheel(f)
        if not f or f._daWheelBound then return end
        f._daWheelBound = true
        if f.EnableMouseWheel then f:EnableMouseWheel(true) end
        local fn = function(_, delta)
            setScrollOffset((state.scrollOffset or 0) - (tonumber(delta) or 0) * 48)
        end
        if f.HookScript and f.GetScript and f:GetScript("OnMouseWheel") then
            f:HookScript("OnMouseWheel", fn)
        elseif f.SetScript then
            f:SetScript("OnMouseWheel", fn)
        end
    end

    local function ensureReagentRow(index)
        if state.reagentRows[index] then return state.reagentRows[index] end
        local parent = state.leftCard
        local btn = CreateFrame("Button", nil, parent)
        btn:SetHeight(26)
        btn:EnableMouse(true)
        btn:RegisterForClicks("LeftButtonUp")
        btn.bg = btn:CreateTexture(nil, "BACKGROUND")
        btn.bg:SetAllPoints(btn)
        btn.bg:Hide()
        btn.sep = btn:CreateTexture(nil, "BORDER")
        btn.sep:SetPoint("TOPLEFT", 4, 0)
        btn.sep:SetPoint("TOPRIGHT", -4, 0)
        btn.sep:SetHeight(1)
        btn.icon = btn:CreateTexture(nil, "ARTWORK")
        btn.icon:SetSize(18, 18)
        btn.icon:SetPoint("LEFT", 6, 0)
        btn.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        btn.nameFs = makeFs(btn, 11, "semibold", "LEFT", "text")
        if btn.nameFs.SetWordWrap then btn.nameFs:SetWordWrap(false) end
        btn.qtyFs = makeFs(btn, 11, "regular", "RIGHT", "textSecondary")
        btn.unitFs = makeFs(btn, 11, "regular", "RIGHT", "text")
        btn.extFs = makeFs(btn, 11, "semibold", "RIGHT", "text")
        btn.tagFs = makeFs(btn, 10, "semibold", "RIGHT", "textMuted")
        btn.stockFs = makeFs(btn, 10, "regular", "RIGHT", "textSecondary")
        btn.shareTrack = btn:CreateTexture(nil, "BORDER")
        btn.shareTrack:SetHeight(3)
        btn.shareTrack:Hide()
        btn.shareFill = btn:CreateTexture(nil, "ARTWORK")
        btn.shareFill:SetHeight(3)
        btn.shareFill:Hide()
        btn._hasShareBar = false
        btn._shareRatio = nil
        btn._shareColorKey = "accentBlue"

        btn:SetScript("OnEnter", function(self)
            local pal = daPal()
            if self.clickable and self.bg then
                local hc = pal.cardHover or { 1, 1, 1, 0.06 }
                self.bg:SetColorTexture(hc[1], hc[2], hc[3], hc[4] or 0.08)
                self.bg:Show()
            end
            if self.itemID and self.itemID > 0 then
                showItemTooltip(self, self.itemID)
            end
        end)
        btn:SetScript("OnLeave", function(self)
            if self.bg then self.bg:Hide() end
            hideTooltip()
        end)
        btn:SetScript("OnClick", function(self)
            local a = app()
            if not (a and a.openDeepAnalysis) then return end
            state.lastDrillSection = "crafting"
            if self.drillRecipe then
                a.openDeepAnalysis({ kind = "recipe", recipe = self.drillRecipe })
            elseif self.clickable and self.itemID and self.itemID > 0 then
                a.openDeepAnalysis({ kind = "item", itemID = self.itemID, name = self.itemName, icon = self.itemIcon })
            end
        end)
        bindScrollWheel(btn)
        btn:Hide()
        state.reagentRows[index] = btn
        return btn
    end

    local function ensureUsedInRow(index)
        if state.usedInRows[index] then return state.usedInRows[index] end
        local parent = state.leftCard
        local btn = CreateFrame("Button", nil, parent)
        btn:SetHeight(26)
        btn:EnableMouse(true)
        btn:RegisterForClicks("LeftButtonUp")
        btn.bg = btn:CreateTexture(nil, "BACKGROUND")
        btn.bg:SetAllPoints(btn)
        btn.bg:Hide()
        btn.sep = btn:CreateTexture(nil, "BORDER")
        btn.sep:SetPoint("TOPLEFT", 4, 0)
        btn.sep:SetPoint("TOPRIGHT", -4, 0)
        btn.sep:SetHeight(1)
        btn.icon = btn:CreateTexture(nil, "ARTWORK")
        btn.icon:SetSize(18, 18)
        btn.icon:SetPoint("LEFT", 6, 0)
        btn.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        btn.nameFs = makeFs(btn, 11, "semibold", "LEFT", "text")
        if btn.nameFs.SetWordWrap then btn.nameFs:SetWordWrap(false) end
        btn.qtyFs = makeFs(btn, 11, "regular", "RIGHT", "textSecondary")
        btn.unitFs = makeFs(btn, 11, "regular", "RIGHT", "text")
        btn.extFs = makeFs(btn, 10, "regular", "RIGHT", "textSecondary")
        btn.tagFs = makeFs(btn, 10, "semibold", "RIGHT", "textMuted")
        btn.stockFs = makeFs(btn, 10, "regular", "RIGHT", "textSecondary")

        btn:SetScript("OnEnter", function(self)
            local pal = daPal()
            if self.clickable and self.bg then
                local hc = pal.cardHover or { 1, 1, 1, 0.06 }
                self.bg:SetColorTexture(hc[1], hc[2], hc[3], hc[4] or 0.08)
                self.bg:Show()
            end
            if self.itemID and self.itemID > 0 then
                showItemTooltip(self, self.itemID)
            end
        end)
        btn:SetScript("OnLeave", function(self)
            if self.bg then self.bg:Hide() end
            hideTooltip()
        end)
        btn:SetScript("OnClick", function(self)
            local a = app()
            if not (a and a.openDeepAnalysis) then return end
            state.lastDrillSection = "used_in"
            if self.drillRecipe then
                a.openDeepAnalysis({ kind = "recipe", recipe = self.drillRecipe })
            elseif self.clickable and self.itemID and self.itemID > 0 then
                a.openDeepAnalysis({ kind = "item", itemID = self.itemID, name = self.itemName, icon = self.itemIcon })
            end
        end)
        bindScrollWheel(btn)
        btn:Hide()
        state.usedInRows[index] = btn
        return btn
    end

    local function ensureVcCapRow(index)
        if state.vcCapRows[index] then return state.vcCapRows[index] end
        local parent = state.vcCard
        local btn = CreateFrame("Button", nil, parent)
        btn:SetHeight(24)
        btn:EnableMouse(true)
        btn:RegisterForClicks("LeftButtonUp")
        btn.bg = btn:CreateTexture(nil, "BACKGROUND")
        btn.bg:SetAllPoints(btn)
        btn.bg:Hide()
        btn.sep = btn:CreateTexture(nil, "BORDER")
        btn.sep:SetPoint("TOPLEFT", 2, 0)
        btn.sep:SetPoint("TOPRIGHT", -2, 0)
        btn.sep:SetHeight(1)
        btn.icon = btn:CreateTexture(nil, "ARTWORK")
        btn.icon:SetSize(16, 16)
        btn.icon:SetPoint("LEFT", 4, 0)
        btn.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        btn.nameFs = makeFs(btn, 10, "semibold", "LEFT", "text")
        if btn.nameFs.SetWordWrap then btn.nameFs:SetWordWrap(false) end
        btn.capFs = makeFs(btn, 10, "regular", "RIGHT", "text")
        if btn.capFs.SetWordWrap then btn.capFs:SetWordWrap(false) end
        btn.statusFs = makeFs(btn, 10, "semibold", "RIGHT", "accentGreen")
        if btn.statusFs.SetWordWrap then btn.statusFs:SetWordWrap(false) end

        btn:SetScript("OnEnter", function(self)
            local pal = daPal()
            if self.clickable and self.bg then
                local hc = pal.cardHover or { 1, 1, 1, 0.06 }
                self.bg:SetColorTexture(hc[1], hc[2], hc[3], hc[4] or 0.08)
                self.bg:Show()
            end
            if self.itemID and self.itemID > 0 then
                showItemTooltip(self, self.itemID)
            end
        end)
        btn:SetScript("OnLeave", function(self)
            if self.bg then self.bg:Hide() end
            hideTooltip()
        end)
        btn:SetScript("OnClick", function(self)
            local a = app()
            if a and a.openDeepAnalysis and self.clickable and self.itemID and self.itemID > 0 then
                state.lastDrillSection = "vc"
                a.openDeepAnalysis({ kind = "item", itemID = self.itemID, name = self.itemName, icon = self.itemIcon })
            end
        end)
        bindScrollWheel(btn)
        btn:Hide()
        state.vcCapRows[index] = btn
        return btn
    end

    local function ensureDeOutcomeRow(index)
        if state.deOutcomeRows[index] then return state.deOutcomeRows[index] end
        local parent = state.deCard
        local btn = CreateFrame("Button", nil, parent)
        btn:SetHeight(24)
        btn:EnableMouse(true)
        btn:RegisterForClicks("LeftButtonUp")
        btn.bg = btn:CreateTexture(nil, "BACKGROUND")
        btn.bg:SetAllPoints(btn)
        btn.bg:Hide()
        btn.sep = btn:CreateTexture(nil, "BORDER")
        btn.sep:SetPoint("TOPLEFT", 2, 0)
        btn.sep:SetPoint("TOPRIGHT", -2, 0)
        btn.sep:SetHeight(1)
        btn.icon = btn:CreateTexture(nil, "ARTWORK")
        btn.icon:SetSize(16, 16)
        btn.icon:SetPoint("LEFT", 4, 0)
        btn.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        btn.nameFs = makeFs(btn, 10, "semibold", "LEFT", "textBlue")
        if btn.nameFs.SetWordWrap then btn.nameFs:SetWordWrap(false) end
        btn.chanceFs = makeFs(btn, 10, "regular", "RIGHT", "textSecondary")
        if btn.chanceFs.SetWordWrap then btn.chanceFs:SetWordWrap(false) end
        btn.unitFs = makeFs(btn, 10, "regular", "RIGHT", "text")
        if btn.unitFs.SetWordWrap then btn.unitFs:SetWordWrap(false) end
        btn.evFs = makeFs(btn, 10, "semibold", "RIGHT", "text")
        if btn.evFs.SetWordWrap then btn.evFs:SetWordWrap(false) end

        btn:SetScript("OnEnter", function(self)
            local pal = daPal()
            if self.clickable and self.bg then
                local hc = pal.cardHover or { 1, 1, 1, 0.06 }
                self.bg:SetColorTexture(hc[1], hc[2], hc[3], hc[4] or 0.08)
                self.bg:Show()
            end
            if self.itemID and self.itemID > 0 then
                showItemTooltip(self, self.itemID)
            end
        end)
        btn:SetScript("OnLeave", function(self)
            if self.bg then self.bg:Hide() end
            hideTooltip()
        end)
        btn:SetScript("OnClick", function(self)
            local a = app()
            if a and a.openDeepAnalysis and self.clickable and self.itemID and self.itemID > 0 then
                state.lastDrillSection = "de"
                a.openDeepAnalysis({ kind = "item", itemID = self.itemID, name = self.itemName, icon = self.itemIcon })
            end
        end)
        bindScrollWheel(btn)
        btn:Hide()
        state.deOutcomeRows[index] = btn
        return btn
    end

    local ALL_AH_FILTERS = {
        { key = "faction8", label = "Faction", width = 62 },
        { key = "all", label = "All", width = 42 },
        { key = "Horde", label = "Horde", width = 54 },
        { key = "Alliance", label = "Alliance", width = 64 },
        { key = "Blackwater", label = "Blackwater", width = 78 },
    }

    local ALL_AH_COLS = {
        { key = "label", label = "AUCTION HOUSE", align = "LEFT" },
        { key = "min", label = "MIN BUYOUT", align = "RIGHT" },
        { key = "mkt", label = "MARKET", align = "RIGHT" },
        { key = "diff", label = "VS HOME", align = "RIGHT" },
        { key = "qty", label = "QTY", align = "RIGHT" },
    }

    local function ensureAllAhRow(index)
        if state.allAhRows[index] then return state.allAhRows[index] end
        local parent = state.allAhCard
        local row = CreateFrame("Frame", nil, parent)
        row:SetHeight(24)
        row.bg = row:CreateTexture(nil, "BACKGROUND")
        row.bg:SetAllPoints(row)
        row.bg:Hide()
        row.sep = row:CreateTexture(nil, "BORDER")
        row.sep:SetPoint("TOPLEFT", 0, 0)
        row.sep:SetPoint("TOPRIGHT", 0, 0)
        row.sep:SetHeight(1)
        row.nameFs = makeFs(row, 11, "semibold", "LEFT", "text")
        if row.nameFs.SetWordWrap then row.nameFs:SetWordWrap(false) end
        row.minFs = makeFs(row, 11, "semibold", "RIGHT", "text")
        if row.minFs.SetWordWrap then row.minFs:SetWordWrap(false) end
        row.mktFs = makeFs(row, 11, "regular", "RIGHT", "textSecondary")
        if row.mktFs.SetWordWrap then row.mktFs:SetWordWrap(false) end
        row.diffFs = makeFs(row, 11, "semibold", "RIGHT", "textMuted")
        if row.diffFs.SetWordWrap then row.diffFs:SetWordWrap(false) end
        row.barTrack = row:CreateTexture(nil, "BORDER")
        row.barTrack:SetSize(64, 5)
        row.barFill = row:CreateTexture(nil, "ARTWORK")
        row.barFill:SetSize(4, 5)
        row.qtyFs = makeFs(row, 11, "semibold", "RIGHT", "text")
        if row.qtyFs.SetWordWrap then row.qtyFs:SetWordWrap(false) end
        row:Hide()
        state.allAhRows[index] = row
        return row
    end

    local function paintAllAhRows()
        local allAh = state.allAhCard
        local ahData = state.allAhData
        if not allAh or not ahData then
            state.allAhUsedCount = 0
            return
        end
        local pal = daPal()
        local sep = pal.separator or pal.border or { 1, 1, 1, 0.14 }
        local barCol = pal.accentBlue or { 0.0, 0.57, 1.0, 1.0 }
        local trackCol = { sep[1], sep[2], sep[3], (sep[4] or 0.4) * 0.55 }
        local homeBgCol = pal.cardHover or { barCol[1], barCol[2], barCol[3], 0.12 }

        for _, spec in ipairs(ALL_AH_FILTERS) do
            local btn = allAh.filterBtns and allAh.filterBtns[spec.key]
            if btn and btn.SetActive then
                btn:SetActive(state.allAhFilter == spec.key)
            end
        end

        for i, cs in ipairs(ALL_AH_COLS) do
            local cbtn = allAh.colBtns and allAh.colBtns[i]
            if cbtn and cbtn.fs then
                local ind = ""
                if state.allAhSortCol == cs.key then
                    ind = state.allAhSortAsc and " ^" or " v"
                end
                cbtn.fs:SetText(cs.label .. ind)
                setTextColor(cbtn.fs, (state.allAhSortCol == cs.key) and pal.text or pal.textMuted)
            end
        end

        local filtered = {}
        local fKey = state.allAhFilter or "faction8"
        for _, r in ipairs(ahData.rows or {}) do
            if fKey == "all" then
                filtered[#filtered + 1] = r
            elseif fKey == "faction8" then
                if r.faction ~= "Blackwater" then
                    filtered[#filtered + 1] = r
                end
            elseif r.faction == fKey then
                filtered[#filtered + 1] = r
            end
        end

        local sCol = state.allAhSortCol or "min"
        local sAsc = (state.allAhSortAsc ~= false)
        table.sort(filtered, function(a, b)
            if sCol == "label" then
                if sAsc then return a.economy < b.economy end
                return a.economy > b.economy
            end
            if sCol == "qty" then
                if a.qty ~= b.qty then
                    if sAsc then return a.qty < b.qty end
                    return a.qty > b.qty
                end
                return a.economy < b.economy
            end
            local va = (sCol == "min" and a.minBuyout) or (sCol == "mkt" and a.marketValue) or (sCol == "diff" and a.diffPct) or nil
            local vb = (sCol == "min" and b.minBuyout) or (sCol == "mkt" and b.marketValue) or (sCol == "diff" and b.diffPct) or nil
            local aMissing = (va == nil)
            local bMissing = (vb == nil)
            if aMissing ~= bMissing then return not aMissing end
            if not aMissing and va ~= vb then
                if sAsc then return va < vb end
                return va > vb
            end
            return a.economy < b.economy
        end)

        local maxQty = 1
        local listedCount, totalUnits = 0, 0
        local lowRow, highRow = nil, nil
        for _, r in ipairs(filtered) do
            if (r.qty or 0) > maxQty then maxQty = r.qty end
            if r.listed then
                listedCount = listedCount + 1
                totalUnits = totalUnits + (tonumber(r.qty) or 0)
                if r.minBuyout then
                    if not lowRow or r.minBuyout < lowRow.minBuyout then lowRow = r end
                    if not highRow or r.minBuyout > highRow.minBuyout then highRow = r end
                end
            end
        end
        if allAh.summaryFs then
            local parts = {
                string.format("Listed %d/%d", listedCount, #filtered),
            }
            if lowRow then
                parts[#parts + 1] = "Low " .. daMoney(lowRow.minBuyout, false) .. " (" .. tostring(lowRow.economy) .. ")"
            end
            if highRow then
                parts[#parts + 1] = "High " .. daMoney(highRow.minBuyout, false) .. " (" .. tostring(highRow.economy) .. ")"
            end
            parts[#parts + 1] = "Total " .. daNum(totalUnits) .. " units"
            allAh.summaryFs:SetText(table.concat(parts, "  ·  "))
        end

        local used = 0
        for _, r in ipairs(filtered) do
            used = used + 1
            local row = ensureAllAhRow(used)
            row._qtyRatio = (r.listed and r.qty > 0) and math.max(0.04, math.min(1, r.qty / maxQty)) or 0
            row.nameFs:SetText(r.economy .. (r.isHome and "  [HOME]" or ""))
            row.minFs:SetText(r.listed and daMoney(r.minBuyout, false) or "-")
            row.mktFs:SetText((r.listed and r.marketValue) and daMoney(r.marketValue, false) or "-")
            local diffTxt, diffColKey = "-", "textMuted"
            if r.isHome and r.listed then
                diffTxt = "Home"
                diffColKey = "textMuted"
            elseif r.diffPct ~= nil then
                diffTxt = (math.abs(r.diffPct) < 0.05) and "0.0%" or string.format("%+.1f%%", r.diffPct)
                if r.diffPct < -0.05 then
                    diffColKey = "accentGreen"
                elseif r.diffPct > 0.05 then
                    diffColKey = "accentRed"
                end
            end
            row.diffFs:SetText(diffTxt)
            row.qtyFs:SetText(r.listed and daNum(r.qty) or "0")

            setTextColor(row.nameFs, pal.text)
            setTextColor(row.minFs, r.listed and pal.text or pal.textMuted)
            setTextColor(row.mktFs, (r.listed and r.marketValue) and pal.textSecondary or pal.textMuted)
            setTextColor(row.diffFs, pal[diffColKey] or pal.textMuted)
            setTextColor(row.qtyFs, r.listed and pal.text or pal.textMuted)
            row.sep:SetColorTexture(sep[1], sep[2], sep[3], (sep[4] or 0.4) * 0.55)
            row.barTrack:SetColorTexture(trackCol[1], trackCol[2], trackCol[3], trackCol[4])
            row.barFill:SetColorTexture(barCol[1], barCol[2], barCol[3], barCol[4] or 0.85)
            local ratio = tonumber(row._qtyRatio) or 0
            if ratio > 0 then
                local trackW = (row.barTrack.GetWidth and tonumber(row.barTrack:GetWidth())) or 64
                if trackW <= 0 then trackW = 64 end
                row.barTrack:Show()
                row.barFill:ClearAllPoints()
                row.barFill:SetPoint("LEFT", row.barTrack, "LEFT", 0, 0)
                row.barFill:SetSize(math.max(3, math.floor(trackW * ratio + 0.5)), 5)
                row.barFill:Show()
            else
                row.barTrack:Hide()
                row.barFill:Hide()
            end
            if r.isHome then
                row.bg:SetColorTexture(homeBgCol[1], homeBgCol[2], homeBgCol[3], math.min(0.28, homeBgCol[4] or 0.14))
                row.bg:Show()
            else
                row.bg:Hide()
            end
            row:Show()
        end
        state.allAhUsedCount = used
        for i = used + 1, #state.allAhRows do
            state.allAhRows[i]:Hide()
        end
        if allAh.emptyFs then
            allAh.emptyFs:SetShown(used == 0)
        end
    end

    local function renderAllAhCard(itemID, econKey)
        local allAh = state.allAhCard
        if not allAh then return end
        if not hasSnapshotUI() then
            state.allAhData = nil
            state.allAhUsedCount = 0
            allAh:Hide()
            return
        end
        local h = H() or host
        local fn = h and h.Pricing and h.Pricing.GetAllAuctionHousesForItem
        local ahData = (itemID and itemID > 0 and fn) and fn(itemID, econKey) or nil
        if not ahData or (ahData.totalHouses or 0) == 0 then
            state.allAhData = nil
            state.allAhUsedCount = 0
            allAh:Hide()
            return
        end
        state.allAhData = ahData
        paintAllAhRows()
        allAh:Show()
    end

    local function isTargetWatchlisted(target)
        local h = H() or host
        local wl = h and h.Watchlist
        if not wl or not target then return false end
        if type(wl.IsFavorite) == "function" then
            local ok, res = pcall(wl.IsFavorite, target)
            if ok then return res and true or false end
        elseif type(wl.IsWatched) == "function" then
            local ok, res = pcall(wl.IsWatched, target)
            if ok then return res and true or false end
        elseif type(wl.Has) == "function" then
            local ok, res = pcall(wl.Has, target)
            if ok then return res and true or false end
        elseif type(wl.Contains) == "function" then
            local ok, res = pcall(wl.Contains, target)
            if ok then return res and true or false end
        end
        return false
    end

    local function syncFavButton()
        local btn = state.header and state.header.favBtn
        if not btn then return end
        local h = H() or host
        local wl = h and h.Watchlist
        if wl and type(wl.RegisterListener) == "function" and not state._wlListenerBound then
            state._wlListenerBound = true
            pcall(wl.RegisterListener, function()
                if state.built and state.header and state.header.favBtn then
                    syncFavButton()
                end
            end)
        end
        local pal = daPal()
        local watched = isTargetWatchlisted(state.target)
        btn._watched = watched
        local ic = btn._mmIcon
        if ic and ic.SetVertexColor then
            if watched then
                ic:SetVertexColor(1.0, 0.82, 0.18, 1.0)
            else
                local mc = pal.textMuted or { 0.6, 0.6, 0.62, 1.0 }
                ic:SetVertexColor(mc[1], mc[2], mc[3], mc[4] or 1.0)
            end
        end
    end

    local function countMaxPoints(seriesList)
        local best = 0
        for _, s in ipairs(seriesList or {}) do
            local pts = s and (s.points or s.data)
            if type(pts) == "table" and #pts > best then
                best = #pts
            end
        end
        return best
    end

    local function extractDualChartSeries(ql)
        local Chart = ns.Chart
        if type(ql) ~= "table" or not (Chart and Chart.BuildQuickLookSeries) then return nil end
        local all = Chart.BuildQuickLookSeries(ql)
        if type(all) ~= "table" or #all == 0 then return nil end
        local out = {}
        for _, s in ipairs(all) do
            if s.name == "Sell Price" or s.name == "Craft Cost" then
                out[#out + 1] = s
            end
        end
        if #out == 0 then
            out[#out + 1] = all[1]
        end
        return out
    end

    local function buildItemChartSeries(itemID, econKey)
        local h = H() or host
        local ms = h and h.MarketScan
        local dateFn = _G.date or (os and os.date)
        local pts24, pct24 = {}, nil
        local pts7d, pct7d = {}, nil

        if itemID and itemID > 0 then
            local strip24 = (h and h.Pricing and type(h.Pricing.GetItemHeatStrip24h) == "function")
                and h.Pricing.GetItemHeatStrip24h(itemID, econKey) or nil
            local tzSpec = (state and (state.hm or state.strip24h)) or strip24
            local function formatChartHour(ts, fallbackIdx)
                local hr = nil
                local dayKey = nil
                if h and h.Pricing and type(h.Pricing.ResolveDowHour) == "function" then
                    local okR, _, resolvedHr = pcall(h.Pricing.ResolveDowHour, ts, tzSpec)
                    if okR and type(resolvedHr) == "number" then hr = resolvedHr end
                end
                if type(tzSpec) == "table" and type(tzSpec.tzOffsetMin) == "number" then
                    local shifted = ts + tzSpec.tzOffsetMin * 60
                    if dateFn then
                        dayKey = dateFn("!%Y-%m-%d %H:00", shifted)
                        if hr == nil then hr = tonumber(dateFn("!%H", shifted)) end
                    end
                elseif type(tzSpec) == "table" and type(tzSpec.tz) == "string"
                    and (tzSpec.tz:lower() == "utc" or tzSpec.tz:lower() == "gmt") then
                    if dateFn then
                        dayKey = dateFn("!%Y-%m-%d %H:00", ts)
                        if hr == nil then hr = tonumber(dateFn("!%H", ts)) end
                    end
                elseif dateFn then
                    dayKey = dateFn("%Y-%m-%d %H:00", ts)
                    if hr == nil then hr = tonumber(dateFn("%H", ts)) end
                end
                local lbl = (hr ~= nil) and string.format("%02d:00", hr) or (dayKey or string.format("H%d", fallbackIdx))
                return dayKey or lbl, lbl
            end

            -- 24h series: prefer MarketScan.GetItemTrend24h, fallback to Pricing hourly / ReadHistory
            if ms and type(ms.GetItemTrend24h) == "function" then
                local ok, t24 = pcall(ms.GetItemTrend24h, itemID, econKey)
                if ok and type(t24) == "table" and type(t24.points) == "table" then
                    pct24 = tonumber(t24.trendPct)
                    for _, pt in ipairs(t24.points) do
                        local p = tonumber(pt.price)
                        if p and p > 0 then
                            local ts = tonumber(pt.at) or ((tonumber(pt.h) or 0) * 3600)
                            local dayKey, lbl = formatChartHour(ts, #pts24 + 1)
                            pts24[#pts24 + 1] = { day = dayKey, label = lbl, value = p, sortKey = ts }
                        end
                    end
                end
            end
            if #pts24 < 2 and h and h.Pricing then
                local strip = strip24
                local hm = (not strip or not strip.hourly) and type(h.Pricing.GetItemHeatmap) == "function" and h.Pricing.GetItemHeatmap(itemID, econKey) or nil
                local hourly = (strip and strip.hourly) or (hm and hm.hourly)
                if type(hourly) == "table" then
                    local clockSpec = tzSpec or strip or hm
                    local nowHour = 23
                    if type(h.Pricing.ResolveDowHour) == "function" then
                        local okH, _, resolvedNow = pcall(h.Pricing.ResolveDowHour, nil, clockSpec)
                        if okH and type(resolvedNow) == "number" and resolvedNow >= 0 and resolvedNow <= 23 then
                            nowHour = resolvedNow
                        end
                    elseif dateFn then
                        local okT, t = pcall(dateFn, "*t")
                        if okT and type(t) == "table" and type(t.hour) == "number" then nowHour = t.hour end
                    end
                    pts24 = {}
                    for offset = 1, 24 do
                        local hr = (nowHour + offset) % 24
                        local rec = hourly[hr]
                        local p = type(rec) == "table" and tonumber(rec.avgPrice) or tonumber(rec)
                        if p and p > 0 then
                            local lbl = string.format("%02d:00", hr)
                            pts24[#pts24 + 1] = { day = lbl, label = lbl, value = p, sortKey = offset }
                        end
                    end
                end
            end
            if #pts24 < 2 and ms and type(ms.ReadHistory) == "function" then
                local raw = db().ahHistory and db().ahHistory[econKey] and db().ahHistory[econKey][itemID]
                local ring = raw and ms.ReadHistory(raw) or nil
                if type(ring) == "table" then
                    local now = (time and time()) or 0
                    local cutoff = now - 86400
                    pts24 = {}
                    for _, e in ipairs(ring) do
                        local ts = type(e) == "table" and tonumber(e.t)
                        local p = type(e) == "table" and tonumber(e.p)
                        if ts and p and p > 0 and (now == 0 or ts >= cutoff) then
                            local dayKey, lbl = formatChartHour(ts, #pts24 + 1)
                            pts24[#pts24 + 1] = { day = dayKey, label = lbl, value = p, sortKey = ts }
                        end
                    end
                end
            end

            -- 7d series: prefer MarketScan.GetItemTrend7d, fallback to ReadDaily
            if ms and type(ms.GetItemTrend7d) == "function" then
                local ok, t7 = pcall(ms.GetItemTrend7d, itemID, econKey)
                if ok and type(t7) == "table" and type(t7.points) == "table" then
                    pct7d = tonumber(t7.trendPct)
                    for _, pt in ipairs(t7.points) do
                        local p = tonumber(pt.price)
                        local d = tonumber(pt.d)
                        if p and p > 0 and d then
                            local ts = d * 86400
                            local dayKey = dateFn and dateFn("!%Y-%m-%d", ts) or ("D" .. tostring(d))
                            pts7d[#pts7d + 1] = { day = dayKey, label = dayKey, value = p, sortKey = d }
                        end
                    end
                end
            end
            if #pts7d < 2 and ms and type(ms.ReadDaily) == "function" then
                local raw = db().ahDaily and db().ahDaily[econKey] and db().ahDaily[econKey][itemID]
                local buckets = raw and ms.ReadDaily(raw) or nil
                if type(buckets) == "table" then
                    pts7d = {}
                    for _, b in ipairs(buckets) do
                        local d = type(b) == "table" and tonumber(b.d)
                        local p = type(b) == "table" and (tonumber(b.lastP) or tonumber(b.obsP))
                        if d and p and p > 0 then
                            local ts = d * 86400
                            local dayKey = dateFn and dateFn("!%Y-%m-%d", ts) or ("D" .. tostring(d))
                            pts7d[#pts7d + 1] = { day = dayKey, label = dayKey, value = p, sortKey = d }
                        end
                    end
                end
            end
        end

        local s24 = (#pts24 >= 2) and { { name = "Market Price", colorKey = "blue", points = pts24 } } or {}
        local s7d = (#pts7d >= 2) and { { name = "Market Price", colorKey = "blue", points = pts7d } } or {}
        return s24, pct24, s7d, pct7d
    end

    local HEAT_TIERS = {
        { label = "Cold",     colorKey = "accentBlue" },
        { label = "Steady",   colorKey = "accentGreen" },
        { label = "Hot",      colorKey = "accentOrange" },
        { label = "Monopoly", colorKey = "accentPurple" },
    }

    local function resolveHeatTier(heatLabel, demandInfo, liveSales)
        local raw = tostring(heatLabel or ""):lower()
        if demandInfo and demandInfo.tier then
            local t = tostring(demandInfo.tier):lower()
            raw = raw .. " " .. t
        end
        if raw:find("monopoly", 1, true) or raw:find("dominat", 1, true) or raw:find("corner", 1, true) then
            return 4
        elseif raw:find("hot", 1, true) or raw:find("fast", 1, true) or raw:find("high", 1, true) or raw:find("strong", 1, true) or raw:find("booming", 1, true) then
            return 3
        elseif raw:find("steady", 1, true) or raw:find("moderate", 1, true) or raw:find("fair", 1, true) or raw:find("normal", 1, true) or raw:find("med", 1, true) then
            return 2
        elseif raw:find("cold", 1, true) or raw:find("slow", 1, true) or raw:find("dead", 1, true) or raw:find("low", 1, true) then
            return 1
        end
        local s = tonumber(liveSales) or 0
        if s >= 15 then return 3
        elseif s >= 2 then return 2 end
        return 1
    end

    local function paintStudioCard(card, pal, overrideAccent)
        if not (card and card._daStudioBg) then return end
        if overrideAccent ~= nil then card._daAccentKey = overrideAccent end
        local T = daTheme()
        local isLight = pal and (pal.mode == "light")
        local custom = T and T.IsCustomSkin and T.IsCustomSkin()
        local ak = card._daAccentKey or "neutral"
        local accentMap = {
            gold    = isLight and { 0.80, 0.48, 0.06, 0.85 } or (pal and (pal.gold or pal.headGold) or { 0.96, 0.74, 0.22, 0.94 }),
            orange  = isLight and { 0.84, 0.40, 0.04, 0.85 } or (pal and pal.accentOrange or { 0.98, 0.58, 0.16, 0.94 }),
            blue    = isLight and { 0.06, 0.48, 0.88, 0.85 } or (pal and pal.accentBlue or { 0.20, 0.74, 0.98, 0.95 }),
            green   = isLight and { 0.08, 0.58, 0.28, 0.85 } or (pal and pal.accentGreen or { 0.19, 0.82, 0.35, 0.92 }),
            red     = isLight and { 0.78, 0.16, 0.16, 0.85 } or (pal and pal.accentRed or { 1.00, 0.32, 0.30, 0.92 }),
            purple  = isLight and { 0.56, 0.24, 0.82, 0.85 } or (pal and pal.accentPurple or { 0.78, 0.42, 0.96, 0.90 }),
            neutral = isLight and { 0.18, 0.22, 0.28, 0.16 } or (pal and pal.border or { 0.46, 0.56, 0.68, 0.48 }),
        }
        local ac = accentMap[ak] or accentMap.neutral
        if not isLight then
            local baseBg = (card._daFillKey == "cardAltBg")
                and (pal and (pal.cardAltBg or pal.winBg) or { 0.05, 0.08, 0.08, 1 })
                or  (pal and (pal.cardBg or pal.winBg) or { 0.06, 0.09, 0.09, 1 })
            local bgA = (card._daFillKey == "cardAltBg")
                and (custom and 0.92 or 0.80)
                or  (custom and 0.88 or 0.74)
            card._daStudioBg:SetColorTexture((baseBg[1] or 0.05) * 0.45, (baseBg[2] or 0.08) * 0.45, (baseBg[3] or 0.08) * 0.45, bgA)
            card._daStudioBg:Show()
            card._daTopEdge:SetColorTexture(ac[1], ac[2], ac[3], 0.94)
            card._daTopEdge:Show()
            local edgeThick = (ak == "blue") and 2 or 1
            local edgeCol = ac
            local edgeA = (ak == "blue") and (custom and 0.74 or 0.54)
                or ((ak == "gold" or ak == "red") and (custom and 0.56 or 0.42) or (custom and 0.46 or 0.30))
            if ak == "green" then
                edgeCol = (pal and pal.border) or { 0.44, 0.54, 0.66, 1.0 }
                edgeA = custom and 0.48 or 0.34
            end
            local uih = host._uiHelpers
            if uih and uih.paintStudioEdges then
                uih.paintStudioEdges(card._daBorderEdges, edgeThick, edgeCol, edgeA)
            else
                for idx, e in ipairs(card._daBorderEdges or {}) do
                    if idx <= 2 then e:SetHeight(edgeThick) else e:SetWidth(edgeThick) end
                    e:SetColorTexture(edgeCol[1], edgeCol[2], edgeCol[3], edgeA)
                    e:Show()
                end
            end
        else
            card._daStudioBg:Hide()
            for _, e in ipairs(card._daBorderEdges or {}) do e:Hide() end
            card._daTopEdge:SetColorTexture(ac[1], ac[2], ac[3], (ak ~= "neutral") and 0.76 or 0.14)
            card._daTopEdge:Show()
        end
    end

    local function paintVisualCards(pal)
        local sep = pal.separator or pal.border or { 1, 1, 1, 0.14 }
        local isLight = (pal.mode == "light")
        local trackAlpha = isLight and 0.14 or 0.16
        local trackCol = { sep[1], sep[2], sep[3], math.max(trackAlpha, (sep[4] or 0.4) * 0.55) }

        for _, sc in ipairs(state.studioCards or {}) do
            paintStudioCard(sc, pal)
        end

        local function paintFsLocal(fs, overrideCol)
            if not fs then return end
            applyFont(fs, fs._daFontSize or 11, fs._daFontWeight or "regular")
            local col = overrideCol or pal[fs._daColorKey or "text"] or pal.text
            setTextColor(fs, col)
        end

        if state.baselineCard then
            paintFsLocal(state.baselineCard.titleFs, pal.textMuted)
            paintFsLocal(state.baselineCard.stripFs, pal.text)
            paintFsLocal(state.baselineCard.hintFs, pal.textSecondary)
        end

        local ec = state.leftCard and state.leftCard.econBarCard
        if ec then
            for _, slot in ipairs(ec.craftBars or {}) do
                paintFsLocal(slot.lblFs, pal.textSecondary)
                local col = (slot._colorKey and pal[slot._colorKey]) or pal.accentBlue
                paintFsLocal(slot.valFs, slot._valColorKey and pal[slot._valColorKey] or pal.text)
                if slot.trackTex then
                    slot.trackTex:SetColorTexture(trackCol[1], trackCol[2], trackCol[3], trackCol[4])
                end
                if slot.fillTex and col then
                    slot.fillTex:SetColorTexture(col[1], col[2], col[3], col[4] or 0.90)
                end
            end
            if ec.rangeTrack then
                ec.rangeTrack:SetColorTexture(trackCol[1], trackCol[2], trackCol[3], trackCol[4])
            end
            if ec.rangeSpan then
                local scCol = pal.accentBlue or { 0.0, 0.57, 1.0, 1.0 }
                ec.rangeSpan:SetColorTexture(scCol[1], scCol[2], scCol[3], isLight and 0.25 or 0.30)
            end
            for i, lbl in ipairs(ec.rangeLabels or {}) do
                paintFsLocal(lbl, i == 2 and pal.text or pal.textSecondary)
            end
            local mkKeys = ec._markerColorKeys or { "textMuted", "accentBlue", "accentOrange" }
            for i, mk in ipairs(ec.rangeMarkers or {}) do
                local col = pal[mkKeys[i]] or pal.accentBlue
                mk:SetColorTexture(col[1], col[2], col[3], 1.0)
            end
        end

        for _, r in ipairs(state.reagentRows or {}) do
            if r.shareTrack then
                r.shareTrack:SetColorTexture(trackCol[1], trackCol[2], trackCol[3], trackCol[4])
            end
            if r.shareFill then
                local sk = r._shareColorKey or "accentBlue"
                local col = pal[sk] or pal.accentBlue
                r.shareFill:SetColorTexture(col[1], col[2], col[3], col[4] or 0.85)
            end
        end

        local cc = state.compCard
        if cc and cc.heatTiers then
            local activeIdx = cc._activeTier or 1
            for i, tier in ipairs(cc.heatTiers) do
                local spec = HEAT_TIERS[i]
                local col = pal[spec.colorKey] or pal.accentBlue
                if i == activeIdx then
                    tier.bgTex:SetColorTexture(col[1], col[2], col[3], isLight and 0.20 or 0.26)
                    paintFsLocal(tier.lblFs, col)
                else
                    tier.bgTex:SetColorTexture(trackCol[1], trackCol[2], trackCol[3], isLight and 0.10 or 0.12)
                    paintFsLocal(tier.lblFs, pal.textMuted)
                end
            end
        end
        local function paintSpectrum(segs, marker, halo, heatFrac)
            if not segs then return end
            local stops = isLight and {
                { 0.10, 0.45, 0.88 }, { 0.08, 0.56, 0.88 }, { 0.06, 0.65, 0.82 }, { 0.08, 0.68, 0.64 },
                { 0.12, 0.68, 0.42 }, { 0.28, 0.70, 0.28 }, { 0.56, 0.70, 0.16 }, { 0.78, 0.64, 0.10 },
                { 0.88, 0.54, 0.08 }, { 0.90, 0.40, 0.10 }, { 0.86, 0.26, 0.14 }, { 0.80, 0.16, 0.18 },
            } or {
                { 0.18, 0.56, 0.96 }, { 0.14, 0.68, 0.94 }, { 0.14, 0.78, 0.88 }, { 0.16, 0.80, 0.70 },
                { 0.20, 0.82, 0.48 }, { 0.40, 0.84, 0.32 }, { 0.68, 0.84, 0.22 }, { 0.90, 0.76, 0.16 },
                { 0.96, 0.64, 0.16 }, { 0.98, 0.48, 0.14 }, { 0.96, 0.34, 0.18 }, { 0.94, 0.22, 0.24 },
            }
            local frac = math.max(0, math.min(1, tonumber(heatFrac) or 0.12))
            local activeSeg = math.max(1, math.min(#stops, math.floor(frac * #stops) + 1))
            for i, seg in ipairs(segs) do
                local c = stops[i] or stops[#stops]
                local a = (i == activeSeg) and 1.0 or (isLight and 0.82 or 0.78)
                seg:SetColorTexture(c[1], c[2], c[3], a)
            end
            if halo then
                if isLight then
                    halo:SetColorTexture(1.0, 1.0, 1.0, 0.90)
                else
                    halo:SetColorTexture(0.02, 0.03, 0.04, 0.92)
                end
            end
            if marker then
                if isLight then
                    marker:SetColorTexture(0.08, 0.10, 0.14, 1.0)
                else
                    marker:SetColorTexture(1.0, 1.0, 1.0, 0.98)
                end
            end
        end
        if cc and cc.velocityGauge then
            local vg = cc.velocityGauge
            paintFsLocal(vg.captionFs, pal.textSecondary)
            paintSpectrum(vg.segs, vg.marker, vg.markerHalo, vg._heatFrac)
        end
        if cc and cc.heatStripFrame then
            local hsf = cc.heatStripFrame
            paintFsLocal(hsf.captionFs, pal.textSecondary)
            for _, tk in ipairs(hsf.stripTicks or {}) do
                paintFsLocal(tk, pal.textMuted)
            end
            if hsf._mode == "snapshot" and hsf.strip24h and hsf._stripData then
                hsf.strip24h:Bind(hsf._stripData, pal, hsf._nowHour)
            else
                paintSpectrum(hsf.spectrumSegs, hsf.spectrumMarker, hsf.spectrumMarkerHalo, hsf._heatFrac)
            end
        end

        local lc = state.ledgerCard
        if lc then
            paintFsLocal(lc.emptyTradesFs, pal.textMuted)
            for _, colFrame in ipairs(lc.horizonCols or {}) do
                local col = pal[colFrame._colorKey or "accentGreen"] or pal.accentGreen
                paintFsLocal(colFrame.valFs, colFrame._valColorKey and pal[colFrame._valColorKey] or pal.text)
                paintFsLocal(colFrame.lblFs, pal.textMuted)
                if colFrame.barTrack then
                    if isLight then
                        colFrame.barTrack:SetColorTexture(trackCol[1], trackCol[2], trackCol[3], trackCol[4])
                    else
                        colFrame.barTrack:SetColorTexture(sep[1], sep[2], sep[3], math.max(0.24, (sep[4] or 0.4) * 0.45))
                    end
                end
                if colFrame.barFill then
                    colFrame.barFill:SetColorTexture(col[1], col[2], col[3], isLight and (col[4] or 0.88) or 0.92)
                end
            end
            if lc.saleRateRow then
                paintFsLocal(lc.saleRateRow.lblFs, pal.textSecondary)
                if lc.saleRateRow.fallbackTrack then
                    lc.saleRateRow.fallbackTrack:SetColorTexture(trackCol[1], trackCol[2], trackCol[3], trackCol[4])
                end
                if lc.saleRateRow.fallbackFill then
                    local fc = pal[lc.saleRateRow._colorKey or "accentGreen"] or pal.accentGreen
                    lc.saleRateRow.fallbackFill:SetColorTexture(fc[1], fc[2], fc[3], fc[4] or 0.90)
                end
                if lc.saleRateRow.bar and lc.saleRateRow.bar.SetColor then
                    local fc = pal[lc.saleRateRow._colorKey or "accentGreen"] or pal.accentGreen
                    lc.saleRateRow.bar:SetColor(fc)
                end
            end
            for _, chip in ipairs(lc.stockChips or {}) do
                local hasQty = (chip._qty or 0) > 0
                if hasQty then
                    local ac = pal.accentBlue or { 0.0, 0.57, 1.0, 1.0 }
                    chip.bgTex:SetColorTexture(ac[1], ac[2], ac[3], isLight and 0.14 or 0.20)
                    paintFsLocal(chip.lblFs, pal.text)
                else
                    chip.bgTex:SetColorTexture(trackCol[1], trackCol[2], trackCol[3], isLight and 0.10 or 0.12)
                    paintFsLocal(chip.lblFs, pal.textMuted)
                end
            end
        end
    end

    local function isRootVisible()
        if not state.root then return false end
        if state.root.IsVisible and not state.root:IsVisible() then return false end
        if state.root.IsShown and not state.root:IsShown() then return false end
        local p = state.root.GetParent and state.root:GetParent() or nil
        if p then
            if p.IsVisible and not p:IsVisible() then return false end
            if p.IsShown and not p:IsShown() then return false end
        end
        return true
    end

    local QR = {}

    function QR.isAHOpen()
        local h = H() or host
        local ms = h and h.MarketScan
        if ms and type(ms.IsAHOpen) == "function" then
            local ok, open, hasModern = pcall(ms.IsAHOpen)
            if not ok then return false, false, false end
            local rawOpen = (readable(open) and open == true) and true or false
            local modern = (readable(hasModern) and hasModern == true) and true or false
            return rawOpen and modern, rawOpen, modern
        end
        local rawCAH = _G.C_AuctionHouse
        if rawCAH ~= nil and not readable(rawCAH) then return false, false, false end
        local modern = (type(rawCAH) == "table") and true or false
        local ah = _G.AuctionHouseFrame
        if ah ~= nil then
            if not readable(ah) then return false, false, false end
            if (type(ah) == "table" or type(ah) == "userdata") and readable(ah.IsShown) and type(ah.IsShown) == "function" then
                local ok, vis = pcall(ah.IsShown, ah)
                if ok and readable(vis) and vis == true then return modern, true, modern end
            end
        end
        return false, false, modern
    end

    function QR.notify(msg)
        local textMsg = tostring(msg or "")
        if textMsg == "" then return end
        local btn = state.header and state.header.quickRefreshBtn
        if btn then btn._qrLastNotice = textMsg end
        local a = app()
        local toast = a and a.ui and a.ui.toast
        if toast and type(toast.ShowToast) == "function" then
            pcall(toast.ShowToast, textMsg, "info", 2.8)
        end
        local chat = _G.DEFAULT_CHAT_FRAME
        if chat and readable(chat) and type(chat) == "table" and readable(chat.AddMessage) and type(chat.AddMessage) == "function" then
            pcall(chat.AddMessage, chat, "|cffffd200MerchantMaster:|r " .. textMsg)
        end
    end

    function DeepAnalysis.CollectQuickRefreshItems(forceRefresh)
        local target = state.target
        local data = state.data
        if not target and not data then return {} end
        local h = H() or host
        local priceVer = (h and h.GetPriceDataRevision and h.GetPriceDataRevision()) or (h and h.priceCacheEpoch) or 0
        local r = (target and target.row) or {}
        local rec = (target and target.recipe) or r.recipe
        local crec = state.craftRec or rec
        local curReags = (readable(crec) and type(crec) == "table" and readable(crec.reagents)) and crec.reagents or nil
        local curMovers = (readable(data) and type(data) == "table" and readable(data.movers)) and data.movers or nil
        local curEcon = getActiveEcon()
        if not forceRefresh and state._qrCachedIDs
            and state._qrCacheTarget == target
            and state._qrCacheData == data
            and state._qrCacheRev == priceVer
            and state._qrCacheEcon == curEcon
            and state._qrCacheReagents == curReags
            and state._qrCacheMovers == curMovers then
            return state._qrCachedIDs
        end
        local ids, seen = {}, {}
        local vendorTbl = h and h.VENDOR_REAGENTS
        local function addID(rawID)
            if not readable(rawID) then return end
            local id = tonumber(rawID)
            if not id or id <= 0 or id >= 1e9 or id ~= id or math.floor(id) ~= id then return end
            if seen[id] then return end
            if vendorTbl and vendorTbl[id] ~= nil then return end
            seen[id] = true
            ids[#ids + 1] = id
        end

        local visitedRecs = {}
        local function walkRecipeReagents(recObj, depth)
            if not readable(recObj) or type(recObj) ~= "table" or visitedRecs[recObj] then return end
            visitedRecs[recObj] = true
            local rList = nil
            if h and type(h.ResolveRecipeReagents) == "function" then
                local okR, resR = pcall(h.ResolveRecipeReagents, recObj)
                if okR and readable(resR) and type(resR) == "table" then rList = resR end
            end
            if not rList then rList = recObj.reagents end
            for _, rg in ipairs(readable(rList) and type(rList) == "table" and rList or {}) do
                if readable(rg) and type(rg) == "table" and readable(rg.isVendor) and not rg.isVendor then
                    local rawRid = (readable(rg.itemID) and rg.itemID)
                        or (readable(rg.id) and rg.id)
                        or (readable(rg[1]) and rg[1])
                    local rid = readable(rawRid) and tonumber(rawRid) or nil
                    if rid and rid > 0 then
                        addID(rid)
                        if depth < 4 then
                            local subRec = chooseBestCraftRecipe(rid, nil)
                            if subRec then walkRecipeReagents(subRec, depth + 1) end
                        end
                    end
                end
            end
        end

        local targetID = getTargetItemID(target)
        addID(targetID)
        if rec and rec.outputItemID then addID(rec.outputItemID) end
        if crec and crec.outputItemID then addID(crec.outputItemID) end

        -- Tradeable recipe scroll (skip pure vendor / favor / trainer / BoP)
        local scrollID = (data and data.scrollInfo and data.scrollInfo.itemID)
            or (data and data.scrollID)
            or (rec and rec.recipeItemID)
            or (crec and crec.recipeItemID)
        if scrollID then
            local ab = r.craftAbility or {}
            local locked = (data and data.canTradeScroll == false)
                or (data and data.scrollFixed == true)
                or (data and data.scrollInfo and data.scrollInfo.pureVendor == true)
                or ab.vendorFavorCost ~= nil
                or r.sourceLabel == "Merchant" or r.sourceLabel == "Vendor"
                or ab.howCategory == "vendor" or ab.howCategory == "trainer"
                or (h and h.IsItemSellable and not h.IsItemSellable(scrollID))
            if not locked then addID(scrollID) end
        end

        -- Direct & recursive sub-craft reagents shown in composition / cost breakdown
        for _, m in ipairs((data and readable(data.movers) and type(data.movers) == "table" and data.movers) or {}) do
            if readable(m) and type(m) == "table"
                and readable(m.pureVendor) and not m.pureVendor
                and readable(m.fixed) and not m.fixed then
                local rawMid = (readable(m.itemID) and m.itemID)
                    or (readable(m.item) and type(m.item) == "table" and readable(m.item.itemID) and m.item.itemID)
                local mid = readable(rawMid) and tonumber(rawMid) or nil
                if mid and mid > 0 then
                    addID(mid)
                    local subRec = chooseBestCraftRecipe(mid, nil)
                    if subRec then walkRecipeReagents(subRec, 1) end
                end
            end
        end
        if crec then walkRecipeReagents(crec, 0) end
        if rec and rec ~= crec then walkRecipeReagents(rec, 0) end
        for i = 1, (state.reagentUsedCount or 0) do
            local rRow = state.reagentRows and state.reagentRows[i]
            if rRow and rRow.clickable and rRow.itemID then
                addID(rRow.itemID)
            end
        end
        if state.vcRow then
            if type(state.vcRow.moat) == "table" and type(state.vcRow.moat.reagents) == "table" then
                for _, rg in ipairs(state.vcRow.moat.reagents) do
                    if readable(rg) and type(rg) == "table" and readable(rg.isVendor) and not rg.isVendor then addID(rg.itemID) end
                end
            elseif type(state.vcRow.reagentBuyCaps) == "table" then
                for rid in pairs(state.vcRow.reagentBuyCaps) do addID(rid) end
            end
        end

        -- Disenchant output items shown in deCard
        for i = 1, (state.deOutcomeUsed or 0) do
            local drow = state.deOutcomeRows and state.deOutcomeRows[i]
            if drow and drow.itemID then addID(drow.itemID) end
        end
        if state.deRow and type(state.deRow.deOutcomes) == "table" then
            for _, oc in ipairs(state.deRow.deOutcomes) do
                if readable(oc) and type(oc) == "table" then
                    addID((readable(oc.matID) and oc.matID) or (readable(oc.itemID) and oc.itemID) or (readable(oc.id) and oc.id))
                end
            end
        end
        local cachedDeBD = state.deBD
        if readable(cachedDeBD) and type(cachedDeBD) == "table" and readable(cachedDeBD.outcomes) and type(cachedDeBD.outcomes) == "table"
            and (cachedDeBD.itemID == nil or tonumber(cachedDeBD.itemID) == targetID) then
            for _, oc in ipairs(cachedDeBD.outcomes) do
                if readable(oc) and type(oc) == "table" then
                    addID((readable(oc.matID) and oc.matID) or (readable(oc.itemID) and oc.itemID) or (readable(oc.id) and oc.id))
                end
            end
        elseif targetID and cachedDeBD ~= false
            and not (state._deBDCheckedTarget == target and state._deBDCheckedItemID == targetID)
            and (state.deOutcomeUsed or 0) == 0 and h and h.GetItemDEBreakdown then
            local deLink = (target and target.link) or r.outputLink or (rec and rec.outputLink)
            local applyAHCut = (db().applyAHCut ~= false)
            local ok, deBD = pcall(h.GetItemDEBreakdown, targetID, deLink, applyAHCut)
            if ok and readable(deBD) and type(deBD) == "table" and readable(deBD.outcomes) and type(deBD.outcomes) == "table" then
                for _, oc in ipairs(deBD.outcomes) do
                    if readable(oc) and type(oc) == "table" then
                        addID((readable(oc.matID) and oc.matID) or (readable(oc.itemID) and oc.itemID) or (readable(oc.id) and oc.id))
                    end
                end
            end
        end

        -- Every recipe listed in "Used In" (output + companion reagents)
        local function addUsedInRecipe(uRec, explicitOutID)
            addID(explicitOutID or (readable(uRec) and type(uRec) == "table" and uRec.outputItemID))
            if readable(uRec) and type(uRec) == "table" then
                local rList = nil
                if h and type(h.ResolveRecipeReagents) == "function" then
                    local okR, resR = pcall(h.ResolveRecipeReagents, uRec)
                    if okR and readable(resR) and type(resR) == "table" then rList = resR end
                end
                if not rList then rList = uRec.reagents end
                for _, rg in ipairs(readable(rList) and type(rList) == "table" and rList or {}) do
                    if readable(rg) and type(rg) == "table" and readable(rg.isVendor) and not rg.isVendor then
                        addID((readable(rg.itemID) and rg.itemID) or (readable(rg.id) and rg.id) or (readable(rg[1]) and rg[1]))
                    end
                end
            end
        end
        if targetID and targetID > 0 then
            local _, usedBy = ensureRecipeIndexes()
            local rawUsed = usedBy and usedBy[targetID]
            if readable(rawUsed) and type(rawUsed) == "table" then
                for _, entry in ipairs(rawUsed) do
                    if readable(entry) and type(entry) == "table" then
                        local uRec = entry.recipe
                        local oid = readable(uRec) and type(uRec) == "table" and tonumber(uRec.outputItemID) or nil
                        addUsedInRecipe(uRec, oid)
                    end
                end
            end
            if h and type(h.GetUsedInRecipes) == "function" then
                local ok, extList = pcall(h.GetUsedInRecipes, targetID)
                if ok and readable(extList) and type(extList) == "table" then
                    for _, entry in ipairs(extList) do
                        if readable(entry) and type(entry) == "table" then
                            addUsedInRecipe(entry.recipe or entry, entry.outID or entry.outputItemID)
                        end
                    end
                end
            end
        end
        for i = 1, (state.usedInShownCount or 0) do
            local uRow = state.usedInRows and state.usedInRows[i]
            if uRow then
                addUsedInRecipe(uRow.drillRecipe, uRow.itemID)
            end
        end

        state._qrCachedIDs = ids
        state._qrCacheTarget = target
        state._qrCacheData = data
        state._qrCacheRev = priceVer
        state._qrCacheEcon = curEcon
        state._qrCacheReagents = curReags
        state._qrCacheMovers = curMovers
        return ids
    end

    function QR.syncBtn()
        state._qrDirty = false
        local btn = state.header and state.header.quickRefreshBtn
        if not btn then return nil, false, 0, false, false end
        local h = H() or host
        local ms = h and h.MarketScan
        local st = (ms and type(ms.GetQuickRefreshState) == "function") and ms.GetQuickRefreshState("deep") or nil
        local scanning = (readable(st) and type(st) == "table" and readable(st.active) and st.active == true)
        local ahOpen, rawOpen, hasModern = QR.isAHOpen()
        local ids = DeepAnalysis.CollectQuickRefreshItems()
        local count = #ids
        local pal = daPal()
        local ic = btn._mmIcon
        btn._qrAHOpen = ahOpen
        btn._qrItemCount = count
        if scanning then
            btn._qrState = "scanning"
            if btn.SetAlpha then btn:SetAlpha(1.0) end
            if btn.SetActive then btn:SetActive(true) end
            if ic and ic.SetDesaturated then ic:SetDesaturated(false) end
            if ic and ic.SetVertexColor then
                local ac = (pal and (pal.accentBlue or pal.gold)) or { 0.36, 0.72, 1.0, 1.0 }
                ic:SetVertexColor(ac[1], ac[2], ac[3], 1.0)
            end
        elseif ahOpen and count > 0 then
            btn._qrState = "ready"
            if btn.SetAlpha then btn:SetAlpha(1.0) end
            if btn.SetActive then btn:SetActive(false) end
            if ic and ic.SetDesaturated then ic:SetDesaturated(false) end
            if ic and ic.SetVertexColor then
                local tc = (pal and pal.text) or { 1.0, 1.0, 1.0, 1.0 }
                ic:SetVertexColor(tc[1], tc[2], tc[3], tc[4] or 1.0)
            end
        else
            btn._qrState = ahOpen and "empty" or "ah_closed"
            if btn.SetAlpha then btn:SetAlpha(0.55) end
            if btn.SetActive then btn:SetActive(false) end
            if ic and ic.SetDesaturated then ic:SetDesaturated(true) end
            if ic and ic.SetVertexColor then
                local mc = (pal and pal.textMuted) or { 0.60, 0.60, 0.62, 1.0 }
                ic:SetVertexColor(mc[1], mc[2], mc[3], 1.0)
            end
        end
        return st, ahOpen, count, rawOpen, hasModern
    end

    function QR.showTooltip(self, st, ahOpen, count, rawOpen, hasModern)
        local tip = _G.GameTooltip
        if not tip or not self then return end
        if ahOpen == nil then
            st, ahOpen, count, rawOpen, hasModern = QR.syncBtn()
        end
        count = tonumber(count) or 0
        local unitWord = (count == 1) and "item" or "items"
        tip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
        if readable(st) and type(st) == "table" and readable(st.active) and st.active then
            local done = (readable(st.done) and tonumber(st.done)) or 0
            local total = (readable(st.total) and tonumber(st.total)) or count
            tip:AddLine("Quick Refresh (Deep Analysis)", 1, 0.85, 0.25)
            tip:AddLine(string.format("Scanning %d/%d... (click to cancel)", done, total), 1, 1, 1, true)
        elseif not ahOpen then
            tip:AddLine(string.format("Quick Refresh (%d %s)", count, unitWord), 1, 0.85, 0.25)
            tip:AddLine("Scans live AH prices for target, reagents, DE outputs, and Used In recipes.", 0.80, 0.80, 0.84, true)
            tip:AddLine((rawOpen and not hasModern) and "Quick Refresh requires the modern Auction House." or "Open the Auction House to scan these items.", 0.80, 0.80, 0.84, true)
        elseif count <= 0 then
            tip:AddLine("Quick Refresh (0 items)", 1, 0.85, 0.25)
            tip:AddLine("No AH-scannable items in Deep Analysis.", 0.80, 0.80, 0.84, true)
        else
            tip:AddLine(string.format("Quick Refresh (%d %s)", count, unitWord), 1, 0.85, 0.25)
            tip:AddLine(string.format("Scans live AH prices for target, reagents, DE outputs, and Used In recipes (%d %s).", count, unitWord), 1, 1, 1, true)
        end
        local TT = daTheme()
        if TT and TT.LiftTooltip then TT.LiftTooltip(tip) end
        tip:Show()
    end

    function QR.onClick(self)
        local h = H() or host
        local ms = h and h.MarketScan
        local st = (ms and type(ms.GetQuickRefreshState) == "function") and ms.GetQuickRefreshState("deep") or nil
        if readable(st) and type(st) == "table" and readable(st.active) and st.active then
            if ms and type(ms.CancelQuickRefresh) == "function" then
                ms.CancelQuickRefresh("deep")
            elseif ms and type(ms.StartScopedQuickRefresh) == "function" then
                ms.StartScopedQuickRefresh({}, { scopeKey = "deep" })
            end
            local s1, a1, c1, r1, m1 = QR.syncBtn()
            if _G.GameTooltip and _G.GameTooltip.IsOwned and _G.GameTooltip:IsOwned(self) then
                QR.showTooltip(self, s1, a1, c1, r1, m1)
            end
            return
        end
        local ahOpen, rawOpen, hasModern = QR.isAHOpen()
        if not ahOpen then
            local s1, a1, c1, r1, m1 = QR.syncBtn()
            QR.notify((rawOpen and not hasModern) and "Quick Refresh requires the modern Auction House." or "Open the Auction House to run Quick Refresh.")
            if _G.GameTooltip and _G.GameTooltip.IsOwned and _G.GameTooltip:IsOwned(self) then
                QR.showTooltip(self, s1, a1, c1, r1, m1)
            end
            return
        end
        local ids = DeepAnalysis.CollectQuickRefreshItems()
        if #ids == 0 then
            local s1, a1, c1, r1, m1 = QR.syncBtn()
            QR.notify("No AH-scannable items in Deep Analysis.")
            if _G.GameTooltip and _G.GameTooltip.IsOwned and _G.GameTooltip:IsOwned(self) then
                QR.showTooltip(self, s1, a1, c1, r1, m1)
            end
            return
        end
        if ms and type(ms.StartScopedQuickRefresh) == "function" then
            local okStart, reason = ms.StartScopedQuickRefresh(ids, {
                scopeKey = "deep",
                label = "Deep Analysis",
                onProgress = function()
                    local s1, a1, c1, r1, m1 = QR.syncBtn()
                    if _G.GameTooltip and _G.GameTooltip.IsOwned and _G.GameTooltip:IsOwned(self) then
                        QR.showTooltip(self, s1, a1, c1, r1, m1)
                    end
                end,
                onComplete = function()
                    state._qrCachedIDs = nil
                    local s1, a1, c1, r1, m1 = QR.syncBtn()
                    if _G.GameTooltip and _G.GameTooltip.IsOwned and _G.GameTooltip:IsOwned(self) then
                        QR.showTooltip(self, s1, a1, c1, r1, m1)
                    end
                    if isRootVisible() and state.target then
                        state.qlDualCache = nil
                        DeepAnalysis.Refresh()
                    end
                end,
            })
            if okStart == false and reason == "busy" then
                QR.notify("Auction House channel is busy. Try again shortly.")
            end
        end
        local s1, a1, c1, r1, m1 = QR.syncBtn()
        if _G.GameTooltip and _G.GameTooltip.IsOwned and _G.GameTooltip:IsOwned(self) then
            QR.showTooltip(self, s1, a1, c1, r1, m1)
        end
    end

    local function resolveViewportSize(width, height)
        local a = app()
        local ui = a and a.ui
        local dv = ui and ui.deepAnalysisView
        local ma = ui and ui.mainArea
        local mainW = tonumber(width)
        if not mainW or mainW <= 100 then
            mainW = (dv and dv.GetWidth and tonumber(dv:GetWidth())) or nil
        end
        if not mainW or mainW <= 100 then
            mainW = (ma and ma.GetWidth and tonumber(ma:GetWidth())) or nil
        end
        if not mainW or mainW <= 100 then
            local sw = tonumber(state.viewportW)
            mainW = (sw and sw > 100) and sw or 1060
        end

        local mainH = tonumber(height)
        if not mainH or mainH <= 100 then
            mainH = (dv and dv.GetHeight and tonumber(dv:GetHeight())) or nil
        end
        if not mainH or mainH <= 100 then
            mainH = (ma and ma.GetHeight and tonumber(ma:GetHeight())) or nil
        end
        if not mainH or mainH <= 100 then
            local sh = tonumber(state.viewportH)
            mainH = (sh and sh > 100) and sh or 620
        end
        return mainW, mainH
    end

    local function computeChartStripGeometry(W)
        local sideBySide = (W >= 860)
        local chartGap = 10
        if sideBySide then
            local leftW = math.floor((W - chartGap) / 2)
            local rightW = W - leftW - chartGap
            return true, chartGap, 152, leftW, rightW
        end
        return false, chartGap, 314, W, W
    end

    local function applyTheme()
        if not state.built or not state.root then return end
        local willRerender = (state.target ~= nil) and isRootVisible()
        local T = daTheme()
        local pal = daPal()
        local sep = pal.separator or pal.border or { 1, 1, 1, 0.14 }
        local isLight = pal and (pal.mode == "light")
        local custom = T and T.IsCustomSkin and T.IsCustomSkin()
        if state.root._studioCanvasBg then
            if custom and not isLight then
                state.root._studioCanvasBg:SetColorTexture(0.006, 0.010, 0.016, 0.64)
                state.root._studioCanvasBg:Show()
            else
                state.root._studioCanvasBg:Hide()
            end
        end

        local function paintFs(fs, overrideCol)
            if not fs then return end
            applyFont(fs, fs._daFontSize or 11, fs._daFontWeight or "regular")
            local col = overrideCol or pal[fs._daColorKey or "text"] or pal.text
            setTextColor(fs, col)
        end

        if state.header then
            paintFs(state.header.titleFs, pal.text)
            paintFs(state.header.subtitleFs, pal.textSecondary)
            if state.header.itemSearchWrap then
                local sw = state.header.itemSearchWrap
                local bg = pal.glassFill or pal.inputBg or pal.cardAltBg or { 0.10, 0.12, 0.16, 0.92 }
                if sw.bgTex then sw.bgTex:SetColorTexture(bg[1], bg[2], bg[3], bg[4] or 0.92) end
                if sw.borderEdges then
                    local bc = pal.border or sep
                    for _, e in ipairs(sw.borderEdges) do
                        e:SetColorTexture(bc[1], bc[2], bc[3], math.min(1, (bc[4] or 0.3) * 1.15))
                    end
                end
                if sw.iconTex and pal.textMuted then
                    sw.iconTex:SetVertexColor(pal.textMuted[1], pal.textMuted[2], pal.textMuted[3], 1)
                end
                if state.header.itemSearchBox and state.header.itemSearchBox.SetTextColor and pal.text then
                    state.header.itemSearchBox:SetTextColor(pal.text[1], pal.text[2], pal.text[3], 1)
                end
                if state.header.itemSearchPlaceholder then
                    paintFs(state.header.itemSearchPlaceholder, pal.textMuted or pal.textSecondary)
                end
                if state.header.itemSearchClearBtn and state.header.itemSearchClearBtn.textFs then
                    paintFs(state.header.itemSearchClearBtn.textFs, pal.textMuted or pal.textSecondary)
                end
            end
            if state.header.itemSearchDrop then
                local dr = state.header.itemSearchDrop
                local dbg = pal.cardBg or pal.winBg or { 0.08, 0.10, 0.14, 0.97 }
                local hlCol = pal.cardHover or (isLight and { 0, 0, 0, 0.06 } or { 1, 1, 1, 0.08 })
                if dr.bgTex then dr.bgTex:SetColorTexture(dbg[1], dbg[2], dbg[3], 0.98) end
                if dr.borderEdges then
                    local bc = pal.border or sep
                    for _, e in ipairs(dr.borderEdges) do
                        e:SetColorTexture(bc[1], bc[2], bc[3], math.min(1, (bc[4] or 0.35) * 1.2))
                    end
                end
                if dr.emptyFs then paintFs(dr.emptyFs, pal.textMuted) end
                for _, rr in ipairs(dr.rows or {}) do
                    paintFs(rr.nameFs, pal.text)
                    paintFs(rr.metaFs, pal.textSecondary)
                    if rr.hlTex then rr.hlTex:SetColorTexture(hlCol[1], hlCol[2], hlCol[3], hlCol[4] or 0.08) end
                    if rr.sep then rr.sep:SetColorTexture(sep[1], sep[2], sep[3], (sep[4] or 0.35) * 0.5) end
                end
            end
            syncFavButton()
            if not willRerender then QR.syncBtn() end
        end
        if state.emptyCard then
            local hlCol = pal.cardHover or (isLight and { 0, 0, 0, 0.06 } or { 1, 1, 1, 0.08 })
            paintFs(state.emptyCard.titleFs, pal.text)
            paintFs(state.emptyCard.subFs, pal.textSecondary)
            paintFs(state.emptyCard.pickHdrFs, pal.gold or pal.textMuted)
            for _, pb in ipairs(state.emptyCard.pickBtns or {}) do
                paintFs(pb.nameFs, pal.text)
                paintFs(pb.metaFs, pal.textSecondary)
                local pbg = pal.cardAltBg or pal.glassFill or { 0.12, 0.14, 0.18, 0.85 }
                if pb.bgTex then pb.bgTex:SetColorTexture(pbg[1], pbg[2], pbg[3], pbg[4] or 0.85) end
                if pb.hlTex then pb.hlTex:SetColorTexture(hlCol[1], hlCol[2], hlCol[3], hlCol[4] or 0.08) end
            end
        end
        if state.macroStrip then
            paintFs(state.macroStrip.textFs, pal.textSecondary)
        end
        for _, card in ipairs(state.kpiCards or {}) do
            paintFs(card.titleFs, pal.textMuted)
            local col = (custom and not isLight and card._valColorKey == "textBlue")
                and { 0.38, 0.82, 1.00, 1.0 }
                or (card._valColorKey and pal[card._valColorKey] or pal.text)
            paintFs(card.valueFs, col)
            paintFs(card.subFs, pal.textSecondary)
        end
        if state.chart24h and state.chart24h.ApplyTheme then
            state.chart24h:ApplyTheme()
        end
        if state.chart7d and state.chart7d.ApplyTheme then
            state.chart7d:ApplyTheme()
        end
        if state.timingDrawer and state.timingDrawer.ApplyTheme then
            state.timingDrawer:ApplyTheme(willRerender)
        end
        if state.vcCard then
            local vc = state.vcCard
            paintFs(vc.titleFs, pal.accentOrange or pal.textMuted)
            paintFs(vc.badgeFs, vc._badgeColKey and pal[vc._badgeColKey] or pal.accentGreen or pal.text)
            paintFs(vc.spreadFs, pal.text)
            paintFs(vc.capHdrFs, pal.textMuted)
            paintFs(vc.capEmptyFs, pal.textMuted)
            paintFs(vc.histHdrFs, pal.textMuted)
            paintFs(vc.histMetaFs, pal.textSecondary)
            paintFs(vc.histEmptyFs, pal.textMuted)
            if vc.div then vc.div:SetColorTexture(sep[1], sep[2], sep[3], sep[4] or 0.4) end
            if vc.vDiv then vc.vDiv:SetColorTexture(sep[1], sep[2], sep[3], (sep[4] or 0.4) * 0.7) end
            for _, r in ipairs(state.vcCapRows or {}) do
                paintFs(r.nameFs, r.clickable and daLinkColor(pal) or pal.text)
                paintFs(r.capFs, pal.text)
                paintFs(r.statusFs, r._statusColKey and pal[r._statusColKey] or pal.accentGreen or pal.text)
                if r.sep then r.sep:SetColorTexture(sep[1], sep[2], sep[3], (sep[4] or 0.4) * 0.55) end
            end
            local peakCol = pal.accentGreen or pal.positive or { 0.18, 0.85, 0.45, 1 }
            local baseBarCol = pal.mode == "light"
                and { peakCol[1], peakCol[2], peakCol[3], 0.55 }
                or { peakCol[1], peakCol[2], peakCol[3], 0.48 }
            for i, b in ipairs(vc.histBars or {}) do
                paintFs(b.countFs, b._isPeak and peakCol or pal.textSecondary)
                paintFs(b.lblFs, pal.textMuted)
                if b.barTex then
                    local col = b._isPeak and peakCol or baseBarCol
                    b.barTex:SetColorTexture(col[1], col[2], col[3], col[4] or 1)
                end
            end
        end
        if state.deCard then
            local de = state.deCard
            paintFs(de.titleFs, pal.accentPurple or pal.textMuted)
            paintFs(de.badgeFs, de._badgeColKey and pal[de._badgeColKey] or pal.textBlue or pal.text)
            for _, sr in ipairs(de.statRows or {}) do
                paintFs(sr.lblFs, pal.textSecondary)
                paintFs(sr.valFs, sr._valColKey and pal[sr._valColKey] or pal.text)
                if sr.sep then sr.sep:SetColorTexture(sep[1], sep[2], sep[3], (sep[4] or 0.4) * 0.45) end
            end
            paintFs(de.matHdrFs, pal.textMuted)
            paintFs(de.matEmptyFs, pal.textMuted)
            if de.div then de.div:SetColorTexture(sep[1], sep[2], sep[3], sep[4] or 0.4) end
            for _, r in ipairs(state.deOutcomeRows or {}) do
                paintFs(r.nameFs, r.clickable and daLinkColor(pal) or pal.text)
                paintFs(r.chanceFs, pal.textSecondary)
                paintFs(r.unitFs, pal.text)
                paintFs(r.evFs, pal.text)
                if r.sep then r.sep:SetColorTexture(sep[1], sep[2], sep[3], (sep[4] or 0.4) * 0.55) end
            end
        end
        if state.gphCard then
            local gph = state.gphCard
            paintFs(gph.titleFs, pal.accentGreen or pal.gold or pal.textMuted)
            paintFs(gph.badgeFs, gph._badgeColKey and pal[gph._badgeColKey] or pal.accentGreen or pal.text)
            paintFs(gph.metaFs, pal.textSecondary)
            if gph.div then gph.div:SetColorTexture(sep[1], sep[2], sep[3], sep[4] or 0.4) end
            for _, hfs in ipairs(gph.colHeaders or {}) do paintFs(hfs, pal.textMuted) end
            local bestCol = pal.accentGreen or pal.positive or { 0.18, 0.85, 0.45, 1 }
            for _, row in ipairs(gph.rows or {}) do
                paintFs(row.routeFs, row._isBest and (pal.accentGreen or pal.text)
                    or (row._isPotentialMax and (pal.gold or pal.textSecondary)
                        or (row._isPerk and (pal.textBlue or pal.textSecondary) or pal.text)))
                paintFs(row.cycleFs, pal.textSecondary)
                paintFs(row.craftsFs, pal.text)
                paintFs(row.qtyFs, pal.textSecondary)
                paintFs(row.profitFs, row._profitColKey and pal[row._profitColKey] or pal.text)
                paintFs(row.gphFs, row._gphColKey and pal[row._gphColKey] or pal.text)
                if row.bestBg then
                    if row._isBest then
                        row.bestBg:SetColorTexture(bestCol[1], bestCol[2], bestCol[3], isLight and 0.10 or 0.12)
                        row.bestBg:Show()
                    else
                        row.bestBg:Hide()
                    end
                end
                if row.sep then row.sep:SetColorTexture(sep[1], sep[2], sep[3], (sep[4] or 0.4) * 0.55) end
            end
        end
        if state.leftCard then
            paintFs(state.leftCard.hdrTitle, pal.gold or pal.accentOrange or pal.textMuted)
            paintMutedFs(state.leftCard.reagTitle, pal.gold or pal.accentOrange or pal.textMuted, not state.craftSectionActive, 0.58)
            paintMutedFs(state.leftCard.reagEmptyFs, pal.textMuted, not state.craftSectionActive, 0.62)
            for _, hfs in ipairs(state.leftCard.colHeaders or {}) do paintFs(hfs, pal.textMuted) end
            if state.leftCard.divider then
                state.leftCard.divider:SetColorTexture(sep[1], sep[2], sep[3], sep[4] or 0.4)
            end
            for _, r in ipairs(state.leftCard.overviewRows or {}) do
                paintFs(r.labelFs, pal.text)
                paintFs(r.qtyFs, pal.textMuted)
                paintFs(r.valueFs, pal.text)
                paintFs(r.deltaFs, r._deltaColKey and pal[r._deltaColKey] or pal.textMuted)
                paintFs(r.covFs, pal.textMuted)
                if r.sep then r.sep:SetColorTexture(sep[1], sep[2], sep[3], (sep[4] or 0.4) * 0.55) end
            end
            for _, r in ipairs(state.reagentRows or {}) do
                paintFs(r.nameFs, r.clickable and daLinkColor(pal) or pal.text)
                paintFs(r.qtyFs, pal.textSecondary)
                paintFs(r.unitFs, pal.text)
                paintFs(r.extFs, pal.text)
                paintFs(r.tagFs, r._tagColKey and pal[r._tagColKey] or pal.textMuted)
                paintFs(r.stockFs, pal.textSecondary)
                if r.sep then r.sep:SetColorTexture(sep[1], sep[2], sep[3], (sep[4] or 0.4) * 0.55) end
            end
            if state.leftCard.usedInDivider then
                state.leftCard.usedInDivider:SetColorTexture(sep[1], sep[2], sep[3], sep[4] or 0.4)
            end
            local usedInMuted = (state.usedInShownCount or 0) == 0
            paintMutedFs(state.leftCard.usedInTitle, daLinkColor(pal), usedInMuted, 0.58)
            paintMutedFs(state.leftCard.usedInEmptyFs, pal.textMuted, true, 0.62)
            for _, hfs in ipairs(state.leftCard.usedInColHeaders or {}) do paintFs(hfs, pal.textMuted) end
            for _, r in ipairs(state.usedInRows or {}) do
                paintFs(r.nameFs, r.clickable and daLinkColor(pal) or pal.text)
                paintFs(r.qtyFs, pal.textSecondary)
                paintFs(r.unitFs, pal.text)
                paintFs(r.extFs, pal.textSecondary)
                paintFs(r.tagFs, r._tagColKey and pal[r._tagColKey] or pal.textMuted)
                paintFs(r.stockFs, pal.textSecondary)
                if r.sep then r.sep:SetColorTexture(sep[1], sep[2], sep[3], (sep[4] or 0.4) * 0.55) end
            end
        end
        if state.compCard then
            local sbCol = (custom and not isLight) and { 0.36, 0.80, 1.00, 1.0 } or (pal.accentBlue or pal.textBlue or pal.textMuted)
            paintFs(state.compCard.titleFs, sbCol)
            paintFs(state.compCard.bodyFs, pal.text)
        end
        if state.ledgerCard then
            paintFs(state.ledgerCard.titleFs, pal.accentGreen or pal.textMuted)
            paintFs(state.ledgerCard.bodyFs, pal.text)
        end
        if state.acqCard then
            paintFs(state.acqCard.titleFs, pal.accentPurple or pal.gold or pal.textMuted)
            paintFs(state.acqCard.bodyFs, pal.text)
        end
        paintVisualCards(pal)
        if state.allAhCard then
            local allAh = state.allAhCard
            paintFs(allAh.titleFs, pal.accentBlue or pal.textMuted)
            paintFs(allAh.summaryFs, pal.textSecondary)
            paintFs(allAh.emptyFs, pal.textMuted)
            if allAh.div then allAh.div:SetColorTexture(sep[1], sep[2], sep[3], sep[4] or 0.4) end
            if state.allAhData and not willRerender then
                paintAllAhRows()
            end
        end
        if state.target then
            if willRerender then
                state.dirtyThemeRender = false
                DeepAnalysis.Render(state.target, true)
            else
                state.dirtyThemeRender = true
            end
        end
    end

    local ensureBuilt
    local paintReturnButton
    local ITEM_SEARCH_MAX_ROWS = 10
    local EMPTY_PICK_MAX_BTNS = 8
    local DEFAULT_QUICK_PICK_IDS = { 13512, 1728, 7912, 13468, 16204, 14344, 2840, 12359 }

    local function extractLinkOrID(query)
        if type(query) ~= "string" then return nil end
        local trimmed = query:match("^%s*(.-)%s*$") or ""
        if trimmed == "" then return nil end
        local linkID = trimmed:match("item:(%d+)")
        if linkID then
            local n = tonumber(linkID)
            if n and n > 0 then return math.floor(n) end
        end
        local pureID = trimmed:match("^#?(%d+)$")
        if pureID then
            local n = tonumber(pureID)
            if n and n > 0 and n < 10000000 then return math.floor(n) end
        end
        return nil
    end

    function DeepAnalysis.SearchItems(query, limit)
        local maxOut = tonumber(limit) or ITEM_SEARCH_MAX_ROWS
        if maxOut < 1 then maxOut = 1 end
        if type(query) ~= "string" then return {} end
        local trimmed = query:match("^%s*(.-)%s*$") or ""
        if trimmed == "" then return {} end

        local h = H() or host
        local exactID = extractLinkOrID(trimmed)
        if not exactID and #trimmed < 2 then return {} end
        local needle = trimmed:lower()
        local numStr = exactID and tostring(exactID) or nil

        local results = {}
        local seen = {}

        local function itemPriceHint(id)
            if not (id and h) then return nil end
            local p = h.GetItemMarketPrice and h.GetItemMarketPrice(id) or nil
            if (not p or p <= 0) and h.QueryLocalSnapshot then
                local sp = h.QueryLocalSnapshot(id)
                if sp and sp > 0 then p = sp end
            end
            return (type(p) == "number" and p > 0) and p or nil
        end

        local function itemIconHint(id, entryIcon)
            if entryIcon and type(entryIcon) == "number" and entryIcon > 0 then return entryIcon end
            if h and h.ItemIcon then
                local ic = h.ItemIcon(id)
                if ic then return ic end
            end
            return (h and h.QUESTION_ICON) or 134400
        end

        if exactID then
            seen[exactID] = true
            local it = h and h.ITEMS and h.ITEMS[exactID]
            local ar = h and h.ArmoryData and h.ArmoryData.GetItem and h.ArmoryData.GetItem(exactID) or nil
            local nm = (type(it) == "table" and it.name)
                or (type(ar) == "table" and ar.name)
                or (h and h.ITEM_NAMES_BY_ID and h.ITEM_NAMES_BY_ID[exactID])
                or (h and h.ItemName and h.ItemName(exactID))
                or ("Item #" .. tostring(exactID))
            local cat = (type(ar) == "table" and ((ar.cid == 2 and "Weapon") or (ar.cid == 4 and "Armor") or "Equipment"))
                or (type(it) == "table" and "Item") or "Item ID"
            results[#results + 1] = {
                itemID = exactID,
                name = nm,
                _rawIcon = type(ar) == "table" and ar.icon or nil,
                categoryLabel = cat,
                _score = 10000,
                _isExact = true,
            }
        end

        local catalog = (h and h.AllItemsModel and h.AllItemsModel.GetCatalog and h.AllItemsModel.GetCatalog()) or nil
        if type(catalog) == "table" then
            for i = 1, #catalog do
                local e = catalog[i]
                if type(e) == "table" and e.itemID and not seen[e.itemID] then
                    local nm = e.name
                    if type(nm) == "string" and nm ~= "" then
                        local nl = e._daNameLower
                        if not nl or e._daNameSrc ~= nm then
                            nl = nm:lower()
                            e._daNameLower = nl
                            e._daNameSrc = nm
                        end
                        local score = nil
                        if numStr then
                            local idS = tostring(e.itemID)
                            if idS:sub(1, #numStr) == numStr then
                                score = 800 - #idS
                            elseif nl:find(needle, 1, true) then
                                score = 300
                            end
                        else
                            if nl == needle then
                                score = 1000
                            elseif nl:sub(1, #needle) == needle then
                                score = 700
                            elseif nl:find(" " .. needle, 1, true) then
                                score = 500
                            elseif nl:find(needle, 1, true) then
                                score = 300
                            end
                        end
                        if score then
                            seen[e.itemID] = true
                            results[#results + 1] = {
                                itemID = e.itemID,
                                name = nm,
                                _rawIcon = e.icon,
                                categoryLabel = e.categoryLabel or e.sourceLabel or "Item",
                                recipe = e.bestRecipe,
                                _score = score - math.min(60, #nm),
                            }
                        end
                    end
                end
            end
        end

        if h and h.ArmoryData and type(h.ArmoryData.GetAllItems) == "function"
            and not (h.AllItemsModel and h.AllItemsModel.IsEquipmentIncluded and h.AllItemsModel.IsEquipmentIncluded()) then
            local okArm, armItems = pcall(h.ArmoryData.GetAllItems)
            if okArm and type(armItems) == "table" then
                state._armoryLowerCache = state._armoryLowerCache or {}
                local armLower = state._armoryLowerCache
                for id, ar in pairs(armItems) do
                    if type(id) == "number" and not seen[id] and type(ar) == "table" and type(ar.name) == "string" and ar.name ~= "" then
                        local nm = ar.name
                        local nl = armLower[nm]
                        if not nl then nl = nm:lower(); armLower[nm] = nl end
                        local score = nil
                        if numStr then
                            local idS = tostring(id)
                            if idS:sub(1, #numStr) == numStr then
                                score = 780 - #idS
                            elseif nl:find(needle, 1, true) then
                                score = 280
                            end
                        else
                            if nl == needle then
                                score = 980
                            elseif nl:sub(1, #needle) == needle then
                                score = 680
                            elseif nl:find(" " .. needle, 1, true) then
                                score = 480
                            elseif nl:find(needle, 1, true) then
                                score = 280
                            end
                        end
                        if score then
                            seen[id] = true
                            results[#results + 1] = {
                                itemID = id,
                                name = nm,
                                _rawIcon = ar.icon,
                                categoryLabel = (ar.cid == 2 and "Weapon") or (ar.cid == 4 and "Armor") or "Equipment",
                                _score = score - math.min(60, #nm),
                            }
                        end
                    end
                end
            end
        end

        if h and type(h.ITEM_NAMES_BY_ID) == "table" and not numStr then
            state._itemNameLowerCache = state._itemNameLowerCache or {}
            local nmLower = state._itemNameLowerCache
            for id, nm in pairs(h.ITEM_NAMES_BY_ID) do
                if type(id) == "number" and id > 0 and not seen[id] and type(nm) == "string" and nm ~= "" then
                    local nl = nmLower[nm]
                    if not nl then nl = nm:lower(); nmLower[nm] = nl end
                    local score = nil
                    if nl == needle then
                        score = 980
                    elseif nl:sub(1, #needle) == needle then
                        score = 680
                    elseif nl:find(" " .. needle, 1, true) then
                        score = 480
                    elseif nl:find(needle, 1, true) then
                        score = 280
                    end
                    if score then
                        seen[id] = true
                        results[#results + 1] = {
                            itemID = id,
                            name = nm,
                            _rawIcon = nil,
                            categoryLabel = "Item",
                            _score = score - math.min(60, #nm),
                        }
                    end
                end
            end
        end

        local function cmpCandidates(a, b)
            if a._score ~= b._score then return a._score > b._score end
            if a.name ~= b.name then return a.name < b.name end
            return (a.itemID or 0) < (b.itemID or 0)
        end
        table.sort(results, cmpCandidates)

        local topCap = math.min(#results, math.max(40, maxOut * 4))
        if #results > topCap then
            for i = #results, topCap + 1, -1 do
                results[i] = nil
            end
        end

        if topCap > 0 then
            local evalStarted = false
            if h and type(h.BeginEval) == "function" then
                evalStarted = pcall(h.BeginEval, h.app and h.app.getUIPriceBank and h.app.getUIPriceBank())
            end
            pcall(function()
                for i = 1, topCap do
                    local c = results[i]
                    local pr = itemPriceHint(c.itemID)
                    c.price = pr
                    c.icon = itemIconHint(c.itemID, c._rawIcon)
                    c._rawIcon = nil
                    if pr and not c._isExact then c._score = c._score + 80 end
                    c._isExact = nil
                end
            end)
            if evalStarted and h and type(h.EndEval) == "function" then
                pcall(h.EndEval)
            end
            table.sort(results, cmpCandidates)
        end

        if #results > maxOut then
            for i = #results, maxOut + 1, -1 do
                results[i] = nil
            end
        end
        return results
    end

    function DeepAnalysis.CloseItemSearchDrop()
        local dr = state.header and state.header.itemSearchDrop
        if dr and dr.Hide then dr:Hide() end
    end

    local function selectSearchCandidate(cand)
        if type(cand) ~= "table" or not cand.itemID then return false end
        local cur = app()
        local hdr = state.header
        DeepAnalysis.CloseItemSearchDrop()
        if hdr and hdr.itemSearchBox then
            hdr.itemSearchBox._daSuppress = true
            hdr.itemSearchBox:SetText("")
            hdr.itemSearchBox._daSuppress = false
            if hdr.itemSearchPlaceholder then hdr.itemSearchPlaceholder:Show() end
            if hdr.itemSearchClearBtn then hdr.itemSearchClearBtn:Hide() end
            if hdr.itemSearchBox.ClearFocus then hdr.itemSearchBox:ClearFocus() end
        end
        if cur and cur.openDeepAnalysis then
            return cur.openDeepAnalysis({
                kind = "item",
                itemID = cand.itemID,
                name = cand.name,
                icon = cand.icon,
            })
        end
        return DeepAnalysis.ShowTarget({
            kind = "item",
            itemID = cand.itemID,
            name = cand.name,
            icon = cand.icon,
        })
    end

    local function updateItemSearchDropdown(queryText)
        local hdr = state.header
        local dr = hdr and hdr.itemSearchDrop
        if not dr then return {} end
        local trimmed = (type(queryText) == "string") and (queryText:match("^%s*(.-)%s*$") or "") or ""
        if trimmed == "" or (not extractLinkOrID(trimmed) and #trimmed < 2) then
            state._itemSearchResults = {}
            dr:Hide()
            return state._itemSearchResults
        end
        local matches = DeepAnalysis.SearchItems(trimmed, ITEM_SEARCH_MAX_ROWS)
        state._itemSearchResults = matches
        local rowH = 26
        local pad = 6
        local shown = #matches
        if shown == 0 then
            for i = 1, ITEM_SEARCH_MAX_ROWS do
                if dr.rows[i] then dr.rows[i]:Hide() end
            end
            if dr.emptyFs then
                dr.emptyFs:SetText("No items matched '" .. truncateText(trimmed, 24) .. "'")
                dr.emptyFs:Show()
            end
            dr:SetHeight(34)
            dr:Show()
            return matches
        end
        if dr.emptyFs then dr.emptyFs:Hide() end
        for i = 1, ITEM_SEARCH_MAX_ROWS do
            local rr = dr.rows[i]
            local m = matches[i]
            if rr and m then
                rr._cand = m
                if rr.iconTex then rr.iconTex:SetTexture(m.icon or 134400) end
                if rr.nameFs then rr.nameFs:SetText(truncateText(m.name or ("Item #" .. tostring(m.itemID)), 30)) end
                local metaParts = {}
                if m.categoryLabel and m.categoryLabel ~= "" then metaParts[#metaParts + 1] = m.categoryLabel end
                if m.price and m.price > 0 then
                    metaParts[#metaParts + 1] = stripCodes(daMoney(m.price, false))
                else
                    metaParts[#metaParts + 1] = "#" .. tostring(m.itemID)
                end
                if rr.metaFs then rr.metaFs:SetText(table.concat(metaParts, " | ")) end
                if rr.sep then rr.sep:SetShown(i < shown) end
                rr:Show()
            elseif rr then
                rr._cand = nil
                rr:Hide()
            end
        end
        dr:SetHeight(shown * rowH + pad * 2)
        dr:Show()
        return matches
    end

    function DeepAnalysis.ApplyExternalSearch(query, autoJump)
        if not DeepAnalysis.frame then
            if not ensureBuilt() then return false end
        end
        local hdr = state.header
        local txt = type(query) == "string" and query or ""
        if hdr and hdr.itemSearchBox then
            hdr.itemSearchBox._daSuppress = true
            hdr.itemSearchBox:SetText(txt)
            hdr.itemSearchBox._daSuppress = false
            local empty = (txt == "")
            if hdr.itemSearchPlaceholder then hdr.itemSearchPlaceholder:SetShown(empty) end
            if hdr.itemSearchClearBtn then hdr.itemSearchClearBtn:SetShown(not empty) end
        end
        local matches = updateItemSearchDropdown(txt)
        if autoJump and matches and matches[1] then
            return selectSearchCandidate(matches[1])
        end
        return (#matches > 0)
    end

    local function collectQuickPickItems()
        local h = H() or host
        local a = app()
        local picks = {}
        local seen = {}
        local evalStarted = false
        if h and type(h.BeginEval) == "function" then
            local bank = (a and a.getUIPriceBank and a.getUIPriceBank())
                or (h.app and h.app.getUIPriceBank and h.app.getUIPriceBank())
            evalStarted = pcall(h.BeginEval, bank)
        end
        local okPick, errPick = pcall(function()
            local function addPick(id, nameHint, iconHint, badgeText)
                id = tonumber(id)
                if not id or id <= 0 or seen[id] or #picks >= EMPTY_PICK_MAX_BTNS then return end
                seen[id] = true
                local it = h and h.ITEMS and h.ITEMS[id]
                local ar = h and h.ArmoryData and h.ArmoryData.GetItem and h.ArmoryData.GetItem(id) or nil
                local nm = (type(nameHint) == "string" and not isPlaceholderItemName(nameHint) and nameHint)
                    or (type(it) == "table" and it.name)
                    or (type(ar) == "table" and ar.name)
                    or (h and h.ITEM_NAMES_BY_ID and h.ITEM_NAMES_BY_ID[id])
                    or (h and h.ItemName and h.ItemName(id))
                    or ("Item #" .. tostring(id))
                local ic = iconHint
                    or (type(ar) == "table" and ar.icon)
                    or (h and h.ItemIcon and h.ItemIcon(id))
                    or (h and h.QUESTION_ICON) or 134400
                local price = nil
                if not badgeText then
                    price = h and h.GetItemMarketPrice and h.GetItemMarketPrice(id) or nil
                    if (not price or price <= 0) and h and h.QueryLocalSnapshot then
                        local sp = h.QueryLocalSnapshot(id)
                        if sp and sp > 0 then price = sp end
                    end
                end
                picks[#picks + 1] = {
                    itemID = id,
                    name = nm,
                    icon = ic,
                    badge = badgeText or ((price and price > 0) and stripCodes(daMoney(price, false)) or ("#" .. tostring(id))),
                }
            end
            local wl = h and h.Watchlist
            if wl and type(wl.GetEntries) == "function" then
                local okW, entries = pcall(wl.GetEntries)
                if okW and type(entries) == "table" then
                    for _, entry in ipairs(entries) do
                        if #picks >= EMPTY_PICK_MAX_BTNS then break end
                        if type(entry) == "table" and entry.itemID then
                            addPick(entry.itemID, entry.name, entry.icon, "Watchlist")
                        end
                    end
                end
            end
            if #picks < EMPTY_PICK_MAX_BTNS then
                for _, id in ipairs(DEFAULT_QUICK_PICK_IDS) do
                    if #picks >= EMPTY_PICK_MAX_BTNS then break end
                    addPick(id, nil, nil, nil)
                end
            end
        end)
        if evalStarted and h and type(h.EndEval) == "function" then
            pcall(h.EndEval)
        end
        if not okPick then error(errPick, 0) end
        return picks
    end

    local function anchorHeaderRightChain(hasTarget, wrapSearch)
        local hdr = state.header
        if not hdr then return end
        local anchor = nil
        local function attachRight(btn, gap)
            if not (btn and btn.IsShown and btn:IsShown()) then return end
            btn:ClearAllPoints()
            if anchor then
                btn:SetPoint("RIGHT", anchor, "LEFT", -(gap or 6), 0)
            else
                btn:SetPoint("TOPRIGHT", hdr, "TOPRIGHT", -10, -13)
            end
            anchor = btn
        end
        if hasTarget then
            attachRight(hdr.wowheadBtn, 6)
            attachRight(hdr.searchBtn, 6)
            attachRight(hdr.addBtn, 6)
            attachRight(hdr.quickRefreshBtn, 6)
            attachRight(hdr.favBtn, 6)
        end
        if hdr.itemSearchWrap then
            hdr.itemSearchWrap:ClearAllPoints()
            if hasTarget and wrapSearch then
                hdr.itemSearchWrap:SetPoint("BOTTOMLEFT", hdr, "BOTTOMLEFT", 10, 6)
                hdr.itemSearchWrap:SetPoint("BOTTOMRIGHT", hdr, "BOTTOMRIGHT", -10, 6)
            elseif anchor then
                hdr.itemSearchWrap:SetPoint("RIGHT", anchor, "LEFT", -8, 0)
            else
                hdr.itemSearchWrap:SetPoint("TOPRIGHT", hdr, "TOPRIGHT", -10, -13)
            end
        end
        local titleRightTarget = (hasTarget and wrapSearch) and anchor or hdr.itemSearchWrap
        if hdr.titleFs then
            hdr.titleFs:ClearAllPoints()
            hdr.titleFs:SetPoint("TOPLEFT", hdr.icon, "TOPRIGHT", 10, 0)
            if titleRightTarget then
                hdr.titleFs:SetPoint("RIGHT", titleRightTarget, "LEFT", -10, 0)
            else
                hdr.titleFs:SetPoint("RIGHT", hdr, "RIGHT", -10, 0)
            end
            hdr.titleFs:SetHeight(20)
        end
        if hdr.subtitleFs then
            hdr.subtitleFs:ClearAllPoints()
            hdr.subtitleFs:SetPoint("TOPLEFT", hdr.titleFs, "BOTTOMLEFT", 0, -1)
            if titleRightTarget then
                hdr.subtitleFs:SetPoint("RIGHT", titleRightTarget, "LEFT", -10, 0)
            else
                hdr.subtitleFs:SetPoint("RIGHT", hdr, "RIGHT", -10, 0)
            end
            hdr.subtitleFs:SetHeight(15)
        end
    end

    local function syncHeaderMode(hasTarget)
        local hdr = state.header
        if not hdr then return end
        if hdr.addBtn then hdr.addBtn:SetShown(hasTarget and state.targetCanAddCart ~= false) end
        if hdr.searchBtn then hdr.searchBtn:SetShown(hasTarget and state.targetCanSearchAH ~= false) end
        if hdr.favBtn then hdr.favBtn:SetShown(hasTarget) end
        if hdr.quickRefreshBtn then hdr.quickRefreshBtn:SetShown(hasTarget) end
        if not hasTarget and hdr.wowheadBtn then hdr.wowheadBtn:Hide() end
        anchorHeaderRightChain(hasTarget, state._hdrSearchWrapped == true)
    end

    local function buildHeaderItemSearch(hdr, root, T, pal)
        local wrap = CreateFrame("Frame", nil, hdr)
        wrap:SetSize(210, 28)
        wrap:SetPoint("RIGHT", hdr.favBtn, "LEFT", -8, 0)
        local bg = (pal and (pal.glassFill or pal.inputBg or pal.cardAltBg)) or { 0.10, 0.12, 0.16, 0.92 }
        local bgTex = wrap:CreateTexture(nil, "BACKGROUND", nil, 0)
        bgTex:SetAllPoints(wrap)
        bgTex:SetColorTexture(bg[1], bg[2], bg[3], bg[4] or 0.92)
        wrap.bgTex = bgTex
        local bc = (pal and (pal.border or pal.separator)) or { 1, 1, 1, 0.20 }
        local edges = {}
        for _, side in ipairs({ "top", "bottom", "left", "right" }) do
            local e = wrap:CreateTexture(nil, "BORDER", nil, 1)
            if side == "top" then
                e:SetPoint("TOPLEFT", 0, 0); e:SetPoint("TOPRIGHT", 0, 0); e:SetHeight(1)
            elseif side == "bottom" then
                e:SetPoint("BOTTOMLEFT", 0, 0); e:SetPoint("BOTTOMRIGHT", 0, 0); e:SetHeight(1)
            elseif side == "left" then
                e:SetPoint("TOPLEFT", 0, 0); e:SetPoint("BOTTOMLEFT", 0, 0); e:SetWidth(1)
            else
                e:SetPoint("TOPRIGHT", 0, 0); e:SetPoint("BOTTOMRIGHT", 0, 0); e:SetWidth(1)
            end
            e:SetColorTexture(bc[1], bc[2], bc[3], bc[4] or 0.20)
            edges[#edges + 1] = e
        end
        wrap.borderEdges = edges

        local sIcon = (T and T.AppleIcon) and T.AppleIcon(wrap, "search", 12, pal and pal.textMuted) or nil
        if sIcon then
            sIcon:SetPoint("LEFT", wrap, "LEFT", 8, 0)
            wrap.iconTex = sIcon
        end

        local box = CreateFrame("EditBox", nil, wrap, "InputBoxTemplate")
        box:SetHeight(22)
        if sIcon then
            box:SetPoint("LEFT", sIcon, "RIGHT", 6, 0)
        else
            box:SetPoint("LEFT", wrap, "LEFT", 8, 0)
        end
        box:SetPoint("RIGHT", wrap, "RIGHT", -22, 0)
        box:SetAutoFocus(false)
        for _, k in ipairs({ "Left", "Middle", "Right" }) do
            if box[k] and box[k].Hide then box[k]:Hide() end
        end
        if box.SetTextInsets then box:SetTextInsets(0, 0, 0, 0) end
        applyFont(box, 11, "regular")
        if box.SetTextColor and pal and pal.text then
            box:SetTextColor(pal.text[1], pal.text[2], pal.text[3], 1)
        end

        local ph = makeFs(box, 11, "regular", "LEFT", "textMuted")
        ph:SetPoint("LEFT", box, "LEFT", 1, 0)
        ph:SetText("Jump to item or ID...")

        local clr = CreateFrame("Button", nil, wrap)
        clr:SetSize(16, 16)
        clr:SetPoint("RIGHT", wrap, "RIGHT", -4, 0)
        local clrFs = makeFs(clr, 10, "semibold", "CENTER", "textMuted")
        clrFs:SetAllPoints(clr)
        clrFs:SetText("x")
        clr.textFs = clrFs
        clr:SetScript("OnClick", function()
            box:SetText("")
            if box.ClearFocus then box:ClearFocus() end
            DeepAnalysis.CloseItemSearchDrop()
        end)
        clr:Hide()

        local drop = CreateFrame("Frame", nil, root)
        drop:SetPoint("TOPRIGHT", wrap, "BOTTOMRIGHT", 0, -4)
        drop:SetSize(340, 40)
        if drop.SetFrameStrata then drop:SetFrameStrata("DIALOG") end
        if drop.SetFrameLevel and root.GetFrameLevel then
            drop:SetFrameLevel((root:GetFrameLevel() or 10) + 40)
        end
        drop:EnableMouse(true)
        local dbg = (pal and (pal.cardBg or pal.winBg)) or { 0.08, 0.10, 0.14, 0.98 }
        local dBgTex = drop:CreateTexture(nil, "BACKGROUND", nil, 0)
        dBgTex:SetAllPoints(drop)
        dBgTex:SetColorTexture(dbg[1], dbg[2], dbg[3], 0.98)
        drop.bgTex = dBgTex
        local dEdges = {}
        for _, side in ipairs({ "top", "bottom", "left", "right" }) do
            local e = drop:CreateTexture(nil, "BORDER", nil, 1)
            if side == "top" then
                e:SetPoint("TOPLEFT", 0, 0); e:SetPoint("TOPRIGHT", 0, 0); e:SetHeight(1)
            elseif side == "bottom" then
                e:SetPoint("BOTTOMLEFT", 0, 0); e:SetPoint("BOTTOMRIGHT", 0, 0); e:SetHeight(1)
            elseif side == "left" then
                e:SetPoint("TOPLEFT", 0, 0); e:SetPoint("BOTTOMLEFT", 0, 0); e:SetWidth(1)
            else
                e:SetPoint("TOPRIGHT", 0, 0); e:SetPoint("BOTTOMRIGHT", 0, 0); e:SetWidth(1)
            end
            e:SetColorTexture(bc[1], bc[2], bc[3], math.min(1, (bc[4] or 0.3) * 1.2))
            dEdges[#dEdges + 1] = e
        end
        drop.borderEdges = dEdges

        drop.emptyFs = makeFs(drop, 11, "regular", "CENTER", "textMuted")
        drop.emptyFs:SetPoint("LEFT", drop, "LEFT", 10, 0)
        drop.emptyFs:SetPoint("RIGHT", drop, "RIGHT", -10, 0)
        drop.emptyFs:Hide()

        drop.rows = {}
        local rowH = 26
        local dropHl = (pal and pal.cardHover) or { 1, 1, 1, 0.08 }
        for i = 1, ITEM_SEARCH_MAX_ROWS do
            local rb = CreateFrame("Button", nil, drop)
            rb:SetHeight(rowH)
            rb:SetPoint("TOPLEFT", drop, "TOPLEFT", 6, -(6 + (i - 1) * rowH))
            rb:SetPoint("TOPRIGHT", drop, "TOPRIGHT", -6, -(6 + (i - 1) * rowH))
            local hl = rb:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints(rb)
            hl:SetColorTexture(dropHl[1], dropHl[2], dropHl[3], dropHl[4] or 0.08)
            rb.hlTex = hl
            local ic = rb:CreateTexture(nil, "ARTWORK")
            ic:SetSize(18, 18)
            ic:SetPoint("LEFT", rb, "LEFT", 4, 0)
            ic:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            rb.iconTex = ic
            local metaFs = makeFs(rb, 10, "regular", "RIGHT", "textSecondary")
            metaFs:SetPoint("RIGHT", rb, "RIGHT", -6, 0)
            metaFs:SetWidth(116)
            if metaFs.SetWordWrap then metaFs:SetWordWrap(false) end
            rb.metaFs = metaFs
            local nameFs = makeFs(rb, 11, "medium", "LEFT", "text")
            nameFs:SetPoint("LEFT", ic, "RIGHT", 6, 0)
            nameFs:SetPoint("RIGHT", metaFs, "LEFT", -6, 0)
            if nameFs.SetWordWrap then nameFs:SetWordWrap(false) end
            rb.nameFs = nameFs
            local sep = rb:CreateTexture(nil, "ARTWORK", nil, 0)
            sep:SetPoint("BOTTOMLEFT", rb, "BOTTOMLEFT", 4, 0)
            sep:SetPoint("BOTTOMRIGHT", rb, "BOTTOMRIGHT", -4, 0)
            sep:SetHeight(1)
            sep:SetColorTexture(bc[1], bc[2], bc[3], (bc[4] or 0.25) * 0.5)
            rb.sep = sep
            rb:SetScript("OnClick", function(self)
                if self._cand then selectSearchCandidate(self._cand) end
            end)
            rb:SetScript("OnEnter", function(self)
                if self._cand and self._cand.itemID then
                    showItemTooltip(self, self._cand.itemID)
                end
            end)
            rb:SetScript("OnLeave", hideTooltip)
            rb:Hide()
            drop.rows[i] = rb
        end
        drop:Hide()

        box:SetScript("OnTextChanged", function(self, userInput)
            local txt = self:GetText() or ""
            local empty = (txt == "")
            ph:SetShown(empty)
            clr:SetShown(not empty)
            if self._daSuppress then return end
            self._searchSeq = (self._searchSeq or 0) + 1
            if empty then
                updateItemSearchDropdown("")
                return
            end
            if userInput and _G.C_Timer and _G.C_Timer.After then
                local seq = self._searchSeq
                _G.C_Timer.After(0.08, function()
                    if self._searchSeq == seq and isRootVisible() then
                        updateItemSearchDropdown(self:GetText() or "")
                    end
                end)
            else
                updateItemSearchDropdown(txt)
            end
        end)
        box:SetScript("OnEnterPressed", function(self)
            local txt = self:GetText() or ""
            local matches = updateItemSearchDropdown(txt)
            if matches and matches[1] then
                selectSearchCandidate(matches[1])
            elseif self.ClearFocus then
                self:ClearFocus()
            end
        end)
        box:SetScript("OnEscapePressed", function(self)
            DeepAnalysis.CloseItemSearchDrop()
            if self.ClearFocus then self:ClearFocus() end
        end)
        box:SetScript("OnEditFocusGained", function(self)
            local txt = self:GetText() or ""
            if txt ~= "" then updateItemSearchDropdown(txt) end
        end)

        hdr.itemSearchWrap = wrap
        hdr.itemSearchBox = box
        hdr.itemSearchPlaceholder = ph
        hdr.itemSearchClearBtn = clr
        hdr.itemSearchDrop = drop
        if not DeepAnalysis._closeDropSeqWrapped then
            DeepAnalysis._closeDropSeqWrapped = true
            local origCloseDrop = DeepAnalysis.CloseItemSearchDrop
            DeepAnalysis.CloseItemSearchDrop = function()
                local sb = state.header and state.header.itemSearchBox
                if sb then
                    sb._searchSeq = (sb._searchSeq or 0) + 1
                end
                if origCloseDrop then return origCloseDrop() end
            end
        end
    end

    local function buildEmptyPickerCard(root, pal)
        local card = makeCard(root, "glass_r12", "cardBg", "border", "gold")
        card:SetPoint("TOPLEFT", root, "TOPLEFT", 0, -60)
        card:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", 0, 0)
        card.titleFs = makeFs(card, 18, "semibold", "LEFT", "text")
        card.titleFs:SetPoint("TOPLEFT", card, "TOPLEFT", 24, -24)
        card.titleFs:SetPoint("TOPRIGHT", card, "TOPRIGHT", -24, -24)
        card.titleFs:SetText("Deep Analysis")

        card.subFs = makeFs(card, 12, "regular", "LEFT", "textSecondary")
        card.subFs:SetPoint("TOPLEFT", card.titleFs, "BOTTOMLEFT", 0, -6)
        card.subFs:SetPoint("TOPRIGHT", card, "TOPRIGHT", -24, -52)
        card.subFs:SetText("Search any realm item by name or itemID in the bar above (or sidebar Search), or pick a quick item below.")

        card.pickHdrFs = makeFs(card, 11, "semibold", "LEFT", "gold")
        card.pickHdrFs:SetPoint("TOPLEFT", card.subFs, "BOTTOMLEFT", 0, -20)
        card.pickHdrFs:SetText("QUICK PICK")

        card.pickBtns = {}
        local pbg = (pal and (pal.cardAltBg or pal.glassFill)) or { 0.12, 0.14, 0.18, 0.85 }
        local pickHl = (pal and pal.cardHover) or { 1, 1, 1, 0.08 }
        for i = 1, EMPTY_PICK_MAX_BTNS do
            local pb = CreateFrame("Button", nil, card)
            pb:SetSize(260, 42)
            local bgTex = pb:CreateTexture(nil, "BACKGROUND", nil, 0)
            bgTex:SetAllPoints(pb)
            bgTex:SetColorTexture(pbg[1], pbg[2], pbg[3], pbg[4] or 0.85)
            pb.bgTex = bgTex
            local hl = pb:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints(pb)
            hl:SetColorTexture(pickHl[1], pickHl[2], pickHl[3], pickHl[4] or 0.08)
            pb.hlTex = hl
            local ic = pb:CreateTexture(nil, "ARTWORK")
            ic:SetSize(26, 26)
            ic:SetPoint("LEFT", pb, "LEFT", 10, 0)
            ic:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            pb.iconTex = ic
            local nameFs = makeFs(pb, 12, "medium", "LEFT", "text")
            nameFs:SetPoint("TOPLEFT", ic, "TOPRIGHT", 8, 1)
            nameFs:SetPoint("RIGHT", pb, "RIGHT", -10, 0)
            if nameFs.SetWordWrap then nameFs:SetWordWrap(false) end
            pb.nameFs = nameFs
            local metaFs = makeFs(pb, 10, "regular", "LEFT", "textSecondary")
            metaFs:SetPoint("TOPLEFT", nameFs, "BOTTOMLEFT", 0, -2)
            metaFs:SetPoint("RIGHT", pb, "RIGHT", -10, 0)
            if metaFs.SetWordWrap then metaFs:SetWordWrap(false) end
            pb.metaFs = metaFs
            pb:SetScript("OnClick", function(self)
                if self._pick then selectSearchCandidate(self._pick) end
            end)
            pb:SetScript("OnEnter", function(self)
                if self._pick and self._pick.itemID then
                    showItemTooltip(self, self._pick.itemID)
                end
            end)
            pb:SetScript("OnLeave", hideTooltip)
            pb:Hide()
            card.pickBtns[i] = pb
        end
        card:Hide()
        state.emptyCard = card
        DeepAnalysis.emptyCard = card
    end

    function DeepAnalysis.ShowEmptyPicker()
        if not ensureBuilt() then return false end
        local h = H() or host
        state.dirtyThemeRender = false
        state.lastCurrencyRev = (h and h.Theme and h.Theme.GetCurrencyRevision and h.Theme.GetCurrencyRevision()) or 0
        state.target = nil
        state.data = nil
        state.deRow = nil
        state.deBD = nil
        state._deBDCheckedTarget = nil
        state._deBDCheckedItemID = nil
        state._usedInEntries = nil
        state._usedInCacheKey = nil
        state._usedInRecsRef = nil
        state.titleText = "Deep Analysis"
        DeepAnalysis.CloseItemSearchDrop()
        local hdr = state.header
        if hdr then
            paintReturnButton()
            hdr.icon:SetTexture((h and h.ADDON_ICON_SMALL) or (h and h.QUESTION_ICON) or 134400)
            hdr.titleFs:SetText("Deep Analysis")
            hdr.subtitleFs:SetText("Search any item or ID to inspect prices, 7x24 heatmaps, and crafting.")
            syncHeaderMode(false)
        end
        if state.scrollFrame then state.scrollFrame:Hide() end
        if state.scrollBar then state.scrollBar:Hide() end
        if state.macroStrip then state.macroStrip:Hide() end
        if state.emptyCard then
            local picks = collectQuickPickItems()
            for i = 1, EMPTY_PICK_MAX_BTNS do
                local pb = state.emptyCard.pickBtns[i]
                local p = picks[i]
                if pb and p then
                    pb._pick = p
                    if pb.iconTex then pb.iconTex:SetTexture(p.icon or 134400) end
                    if pb.nameFs then pb.nameFs:SetText(truncateText(p.name or ("Item #" .. tostring(p.itemID)), 32)) end
                    if pb.metaFs then pb.metaFs:SetText(p.badge or ("#" .. tostring(p.itemID))) end
                    pb:Show()
                elseif pb then
                    pb._pick = nil
                    pb:Hide()
                end
            end
            state.emptyCard:Show()
            local palNow = daPal()
            paintStudioCard(state.emptyCard, palNow)
            if state.header then paintStudioCard(state.header, palNow) end
        end
        syncBodyTopOffset()
        DeepAnalysis.Layout()
        local a = app()
        if a and a.ui and a.ui.statusText then
            a.ui.statusText:SetText("Deep Analysis | Search any item or ID")
        end
        return true
    end

    ensureBuilt = function()
        if state.built then return state.root end
        local a = app()
        local parent = a and a.ui and a.ui.deepAnalysisView
        if not parent then return nil end
        local T = daTheme()
        local pal = daPal()

        local root = CreateFrame("Frame", nil, parent)
        root:SetPoint("TOPLEFT", 0, 0)
        root:SetPoint("BOTTOMRIGHT", 0, 0)
        local studioCanvasBg = root:CreateTexture(nil, "BACKGROUND", nil, -3)
        studioCanvasBg:SetAllPoints(root)
        studioCanvasBg:Hide()
        root._studioCanvasBg = studioCanvasBg
        state.root = root
        DeepAnalysis.frame = root

        -- 1. Sticky Top Header (54px, glass_r12)
        local hdr = makeCard(root, "glass_r12", "cardBg", "border", "gold")
        hdr:SetPoint("TOPLEFT", 0, 0)
        hdr:SetPoint("TOPRIGHT", 0, 0)
        hdr:SetHeight(54)
        state.header = hdr
        DeepAnalysis.header = hdr

        local mkBtn = (T and T.CreatePlateButton) or function(p, lbl, w, h)
            local b = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
            b:SetSize(w, h)
            b:SetText(lbl)
            return b
        end

        hdr.returnBtn = mkBtn(hdr, "< Return", 136, 28, { variant = "secondary", pill = true, border = true, fontSize = 11, weight = "semibold" })
        hdr.returnBtn:SetPoint("TOPLEFT", hdr, "TOPLEFT", 10, -13)
        hdr.returnBtn:SetScript("OnClick", function()
            local cur = app()
            if cur and cur.returnFromDeepAnalysis then cur.returnFromDeepAnalysis() end
        end)

        hdr.icon = hdr:CreateTexture(nil, "ARTWORK")
        hdr.icon:SetSize(34, 34)
        hdr.icon:SetPoint("LEFT", hdr.returnBtn, "RIGHT", 10, 0)
        hdr.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

        hdr.wowheadBtn = mkBtn(hdr, "Wowhead", 86, 28, { variant = "secondary", pill = true, border = true, fontSize = 11, icon = T and T.ASSETS and T.ASSETS.icon_send, iconSize = 11 })
        hdr.wowheadBtn:SetPoint("TOPRIGHT", hdr, "TOPRIGHT", -10, -13)
        hdr.wowheadBtn:SetScript("OnClick", function()
            local cur = app()
            if cur and cur.openWowheadPopup and state.wowheadCA then
                cur.openWowheadPopup(state.wowheadCA, state.titleText or "Item", hdr.icon and hdr.icon:GetTexture())
            end
        end)
        hdr.wowheadBtn:Hide()

        hdr.searchBtn = mkBtn(hdr, "Search AH", 92, 28, { variant = "secondary", pill = true, border = true, fontSize = 11, icon = T and T.ASSETS and T.ASSETS.icon_search, iconSize = 11 })
        hdr.searchBtn:SetPoint("RIGHT", hdr.wowheadBtn, "LEFT", -6, 0)
        hdr.searchBtn:SetScript("OnClick", function()
            if state.targetCanSearchAH == false then return end
            local cur = app()
            local id = getTargetItemID(state.target)
            if cur and cur.searchAH and id then
                cur.searchAH(state.titleText or "", 1, id)
            end
        end)

        hdr.addBtn = mkBtn(hdr, "+ Add to Cart", 118, 28, { variant = "primary", fontSize = 11, weight = "semibold" })
        hdr.addBtn:SetPoint("RIGHT", hdr.searchBtn, "LEFT", -6, 0)
        hdr.addBtn:SetScript("OnClick", function(self)
            if state.targetCanAddCart == false then return end
            local cur = app()
            local tgt = state.target
            if not (cur and tgt) then return end
            local kind = tgt.kind or "recipe"
            if kind == "recipe" and tgt.row and cur.adjustRecipeShoppingQty then
                local before = cur.getRecipeShoppingQty and cur.getRecipeShoppingQty(tgt.row) or 0
                local isVcOrigin = (tgt.row.avgVendor ~= nil and tgt.row.avgDE == nil)
                    or (tgt.context and tgt.context.tab == "vendor_crafter")
                local isDeOrigin = (tgt.row.avgDE ~= nil)
                    or (tgt.context and tgt.context.tab == "disenchant_crafter")
                local caps = tgt.row.reagentBuyCaps
                    or (isVcOrigin and state.vcRow and state.vcRow.reagentBuyCaps)
                    or (isDeOrigin and state.deRow and state.deRow.reagentBuyCaps)
                    or nil
                local after = cur.adjustRecipeShoppingQty(tgt.row, 1, caps and { buyCaps = caps } or nil) or 0
                if after > before then
                    self._fullLabel = "Added (" .. tostring(after) .. ")"
                    self._compactLabel = "Added (" .. tostring(after) .. ")"
                    self:SetText(self._fullLabel)
                end
            elseif (kind == "writ" or kind == "crate" or kind == "forged") and tgt.row and cur.addQuickLookItem then
                if cur.addQuickLookItem(kind, tgt.row) then
                    local lbl = kind == "writ" and "Queued" or "Added"
                    self._fullLabel = lbl
                    self._compactLabel = lbl
                    self:SetText(lbl)
                end
            elseif kind == "item" and cur.addUnifiedShoppingItem then
                local id = getTargetItemID(tgt)
                if id and id > 0 then
                    cur.addUnifiedShoppingItem({
                        key = "item:" .. tostring(id),
                        name = state.titleText or ("Item " .. tostring(id)),
                        itemID = id,
                        qty = 1,
                        demandList = { { itemID = id, qty = 1, role = "Market Item" } },
                        sourceLabel = "Deep Analysis",
                    })
                    self._fullLabel = "Added"
                    self._compactLabel = "Added"
                    self:SetText("Added")
                end
            end
        end)

        hdr.quickRefreshBtn = mkBtn(hdr, "", 28, 28, {
            icon = (T and T.ASSETS and T.ASSETS.icon_refresh) or "refresh",
            iconSize = 13,
            variant = "secondary",
            pill = true,
            border = true,
        })
        hdr.quickRefreshBtn:SetPoint("RIGHT", hdr.addBtn, "LEFT", -6, 0)
        hdr.quickRefreshBtn:SetScript("OnClick", function(self)
            QR.onClick(self)
        end)
        local qrEnterFn = function(self) QR.showTooltip(self) end
        if hdr.quickRefreshBtn.HookScript then
            hdr.quickRefreshBtn:HookScript("OnEnter", qrEnterFn)
            hdr.quickRefreshBtn:HookScript("OnLeave", hideTooltip)
        else
            hdr.quickRefreshBtn:SetScript("OnEnter", qrEnterFn)
            hdr.quickRefreshBtn:SetScript("OnLeave", hideTooltip)
        end

        hdr.favBtn = mkBtn(hdr, "", 28, 28, {
            icon = (T and T.ASSETS and T.ASSETS.icon_star) or "star",
            iconSize = 13,
            variant = "secondary",
            pill = true,
            border = true,
        })
        hdr.favBtn:SetPoint("RIGHT", hdr.quickRefreshBtn, "LEFT", -6, 0)
        hdr.favBtn:SetScript("OnClick", function()
            local h = H() or host
            local wl = h and h.Watchlist
            if wl and type(wl.Toggle) == "function" and state.target then
                pcall(wl.Toggle, state.target)
            end
            syncFavButton()
        end)
        local favEnterFn = function(self)
            if not _G.GameTooltip then return end
            local tip = _G.GameTooltip
            tip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
            local kind = state.target and state.target.kind
            local label
            if kind == "item" then
                label = self._watched and "Remove Item from Watchlist" or "Add Item to Watchlist"
            elseif kind == "recipe" then
                label = self._watched and "Remove Recipe from Watchlist" or "Add Recipe to Watchlist"
            else
                label = self._watched and "Remove from Watchlist" or "Add to Watchlist"
            end
            tip:SetText(label, 1, 1, 1)
            local TT = daTheme()
            if TT and TT.LiftTooltip then TT.LiftTooltip(tip) end
            tip:Show()
        end
        if hdr.favBtn.HookScript then
            hdr.favBtn:HookScript("OnEnter", favEnterFn)
            hdr.favBtn:HookScript("OnLeave", hideTooltip)
        else
            hdr.favBtn:SetScript("OnEnter", favEnterFn)
            hdr.favBtn:SetScript("OnLeave", hideTooltip)
        end

        buildHeaderItemSearch(hdr, root, T, pal)

        hdr.titleFs = makeFs(hdr, 16, "semibold", "LEFT", "text")
        if hdr.titleFs.SetWordWrap then hdr.titleFs:SetWordWrap(false) end
        hdr.titleFs:SetPoint("TOPLEFT", hdr.icon, "TOPRIGHT", 10, 0)
        hdr.titleFs:SetPoint("RIGHT", hdr.itemSearchWrap, "LEFT", -10, 0)
        hdr.titleFs:SetHeight(20)

        hdr.subtitleFs = makeFs(hdr, 11, "regular", "LEFT", "textSecondary")
        if hdr.subtitleFs.SetWordWrap then hdr.subtitleFs:SetWordWrap(false) end
        hdr.subtitleFs:SetPoint("TOPLEFT", hdr.titleFs, "BOTTOMLEFT", 0, -1)
        hdr.subtitleFs:SetPoint("RIGHT", hdr.itemSearchWrap, "LEFT", -10, 0)
        hdr.subtitleFs:SetHeight(15)

        hdr.titleHover = CreateFrame("Frame", nil, hdr)
        hdr.titleHover:SetPoint("TOPLEFT", hdr.icon, "TOPLEFT", 0, 2)
        hdr.titleHover:SetPoint("BOTTOMRIGHT", hdr.subtitleFs, "BOTTOMRIGHT", 0, -2)
        hdr.titleHover:EnableMouse(true)
        hdr.titleHover:SetScript("OnEnter", function(self)
            showItemTooltip(self, getTargetItemID(state.target))
        end)
        hdr.titleHover:SetScript("OnLeave", hideTooltip)

        buildEmptyPickerCard(root, pal)

        local macroStrip = makeCard(root, "glass_r12", "cardAltBg", "border", "gold")
        macroStrip:SetPoint("TOPLEFT", root, "TOPLEFT", 0, -58)
        macroStrip:SetPoint("TOPRIGHT", root, "TOPRIGHT", 0, -58)
        macroStrip:SetHeight(28)
        local mDot = macroStrip:CreateTexture(nil, "ARTWORK")
        mDot:SetSize(8, 8)
        mDot:SetPoint("LEFT", macroStrip, "LEFT", 12, 0)
        if T and T.ASSETS and T.ASSETS.circle_fill then
            mDot:SetTexture(T.ASSETS.circle_fill)
        else
            mDot:SetColorTexture(0.26, 0.62, 0.98, 1.0)
        end
        macroStrip.dotTex = mDot
        macroStrip.openBtn = mkBtn(macroStrip, "Open Realm Market >", 156, 20, { variant = "secondary", pill = true, border = true, fontSize = 10, weight = "semibold" })
        macroStrip.openBtn:SetPoint("RIGHT", macroStrip, "RIGHT", -8, 0)
        macroStrip.openBtn:SetScript("OnClick", function()
            local a = app()
            if a and a.openRealmMarket then
                a.openRealmMarket(macroStrip._segKey or "all")
            end
        end)
        macroStrip.textFs = makeFs(macroStrip, 11, "regular", "LEFT", "textSecondary")
        macroStrip.textFs:SetPoint("LEFT", mDot, "RIGHT", 8, 0)
        macroStrip.textFs:SetPoint("RIGHT", macroStrip.openBtn, "LEFT", -10, 0)
        if macroStrip.textFs.SetWordWrap then macroStrip.textFs:SetWordWrap(false) end
        macroStrip:Hide()
        macroStrip:EnableMouse(true)
        macroStrip:SetScript("OnEnter", function(self)
            local ms = self._macroSummary
            if not ms or not _G.GameTooltip then return end
            local tip = _G.GameTooltip
            local hh = H()
            local cm = (hh and hh.Analytics and hh.Analytics.Chart) or ns.Chart
            local palM = (cm and cm.TooltipPalette and cm.TooltipPalette()) or daPal()
            local sw = (cm and cm.TooltipSwatch) or function() return "" end
            local blue = palM.accentBlue or { 0.26, 0.62, 0.98, 1 }
            local orange = palM.accentOrange or { 0.96, 0.66, 0.22, 1 }
            local green = palM.accentGreen or { 0.16, 0.84, 0.48, 1 }
            local goldCol = palM.gold or palM.accentOrange or { 1.0, 0.82, 0.20, 1 }
            local _, plainM, mCol = resolveMacroMood(ms, palM)
            local hdrSeg = (ms.fallbackToAll == true) and "All Realm" or tostring(ms.segLabel or "All Realm")
            tip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
            tip:AddLine(hdrSeg .. " Market Overview", goldCol[1], goldCol[2], goldCol[3])
            tip:AddDoubleLine(sw(blue) .. "Price Index (100 = Normal):", string.format("%.1f (%s)", tonumber(ms.idx) or 100, tostring(ms.pReg or "Normal")), blue[1], blue[2], blue[3], 1, 1, 1)
            tip:AddDoubleLine(sw(orange) .. "Active Lots (AH Stock):", num(ms.lots or 0), orange[1], orange[2], orange[3], 1, 1, 1)
            tip:AddDoubleLine(sw(green) .. "Est. Sold / Hr:", string.format("%.1f/h", tonumber(ms.vel) or 0), green[1], green[2], green[3], 1, 1, 1)
            tip:AddDoubleLine(sw(mCol) .. "Market Mood:", string.format("%s (%+.2f)", plainM, tonumber(ms.mood) or 0), mCol[1], mCol[2], mCol[3], mCol[1], mCol[2], mCol[3])
            local Tt = daTheme()
            if Tt and Tt.LiftTooltip then Tt.LiftTooltip(tip) end
            tip:Show()
        end)
        macroStrip:SetScript("OnLeave", hideTooltip)
        state.macroStrip = macroStrip
        DeepAnalysis.macroStrip = macroStrip

        -- 2. Scrollable Body (ScrollFrame + Theme.SlimScrollBar)
        local sf = CreateFrame("ScrollFrame", nil, root)
        sf:SetPoint("TOPLEFT", 0, -60)
        sf:SetPoint("BOTTOMRIGHT", -12, 0)
        if sf.SetClipsChildren then sf:SetClipsChildren(true) end
        if sf.EnableMouseWheel then sf:EnableMouseWheel(true) end
        sf:SetScript("OnMouseWheel", function(_, delta)
            setScrollOffset((state.scrollOffset or 0) - (tonumber(delta) or 0) * 48)
        end)
        state.scrollFrame = sf
        DeepAnalysis.scrollFrame = sf

        local sc = CreateFrame("Frame", nil, sf)
        sc:SetSize(1040, 920)
        if sf.SetScrollChild then sf:SetScrollChild(sc) end
        state.scrollChild = sc
        DeepAnalysis.scrollChild = sc

        local sb = CreateFrame("Slider", nil, root)
        sb:SetPoint("TOPRIGHT", -2, -62)
        sb:SetPoint("BOTTOMRIGHT", -2, 4)
        sb:SetWidth(8)
        if sb.SetOrientation then sb:SetOrientation("VERTICAL") end
        if sb.SetMinMaxValues then sb:SetMinMaxValues(0, 0) end
        if sb.SetValueStep then sb:SetValueStep(1) end
        if sb.SetObeyStepOnDrag then sb:SetObeyStepOnDrag(false) end
        if sb.SetValue then sb:SetValue(0) end
        if (not sb.GetThumbTexture or not sb:GetThumbTexture()) and sb.SetThumbTexture then
            sb:SetThumbTexture("Interface\\Buttons\\WHITE8X8")
            local th = sb.GetThumbTexture and sb:GetThumbTexture()
            if th then
                if th.SetSize then th:SetSize(6, 36) end
                if th.SetVertexColor then th:SetVertexColor(0.85, 0.88, 0.92, 0.45) end
            end
        end
        if T and T.SlimScrollBar then T.SlimScrollBar(sb) end
        sb:SetScript("OnValueChanged", function(_, value)
            if math.abs((state.scrollOffset or 0) - (tonumber(value) or 0)) >= 0.5 then
                state.scrollOffset = tonumber(value) or 0
                if sf.SetVerticalScroll then sf:SetVerticalScroll(state.scrollOffset) end
            end
        end)
        if sb.EnableMouseWheel then sb:EnableMouseWheel(true) end
        sb:SetScript("OnMouseWheel", function(_, delta)
            setScrollOffset((state.scrollOffset or 0) - (tonumber(delta) or 0) * 48)
        end)
        sb:Hide()
        state.scrollBar = sb
        DeepAnalysis.scrollBar = sb

        -- Row 1: 5 KPI Cards (68px, glass_r10)
        state.kpiCards = {}
        local kpiAccents = { "gold", "gold", "orange", "blue", "purple" }
        for i = 1, 5 do
            local card = makeCard(sc, "glass_r10", "cardBg", "border", kpiAccents[i])
            card:SetHeight(68)
            card.titleFs = makeFs(card, 10, "semibold", "LEFT", "textMuted")
            card.titleFs:SetPoint("TOPLEFT", 12, -9)
            card.titleFs:SetPoint("TOPRIGHT", -10, -9)
            card.titleFs:SetHeight(13)
            card.valueFs = makeFs(card, 15, "semibold", "LEFT", "text")
            if card.valueFs.SetWordWrap then card.valueFs:SetWordWrap(false) end
            card.valueFs:SetPoint("TOPLEFT", 12, -25)
            card.valueFs:SetPoint("TOPRIGHT", -10, -25)
            card.valueFs:SetHeight(20)
            card.subFs = makeFs(card, 10, "regular", "LEFT", "textSecondary")
            if card.subFs.SetWordWrap then card.subFs:SetWordWrap(false) end
            card.subFs:SetPoint("BOTTOMLEFT", 12, 8)
            card.subFs:SetPoint("BOTTOMRIGHT", -10, 8)
            card.subFs:SetHeight(13)
            state.kpiCards[i] = card
        end
        DeepAnalysis.kpiCards = state.kpiCards

        -- Row 1.5: Dual Side-by-Side 24h & 7d Charts Strip (DA.chartsRow) + 44px Baseline Fallback
        local chartsFrame = CreateFrame("Frame", nil, sc)
        chartsFrame:SetHeight(152)
        local Chart = ns.Chart
        local chart24h = Chart and Chart.CreateLineChart and Chart.CreateLineChart(chartsFrame, 480, 152, {
            title = "24h Price Trend",
            preserveColor = true,
            preserveOrder = true,
            compact = true,
            borderKey = "border",
            studioAccent = "blue",
            emptyText = "Need 2+ AH scans for 24h trend",
            deferThemeRedraw = true,
        }) or nil
        local chart7d = Chart and Chart.CreateLineChart and Chart.CreateLineChart(chartsFrame, 480, 152, {
            title = "7d Price Trend",
            preserveColor = true,
            preserveOrder = true,
            compact = true,
            borderKey = "border",
            studioAccent = "blue",
            emptyText = "Need 2+ daily scans for 7d trend",
            deferThemeRedraw = true,
        }) or nil

        local baselineCard = makeCard(chartsFrame, "glass_r10", "cardBg", "border", "blue")
        baselineCard:SetHeight(44)
        baselineCard.titleFs = makeFs(baselineCard, 9, "semibold", "LEFT", "textMuted")
        baselineCard.titleFs:SetPoint("TOPLEFT", 12, -6)
        baselineCard.titleFs:SetText("PRICE BASELINE")
        baselineCard.stripFs = makeFs(baselineCard, 11, "semibold", "LEFT", "text")
        if baselineCard.stripFs.SetWordWrap then baselineCard.stripFs:SetWordWrap(false) end
        baselineCard.stripFs:SetPoint("BOTTOMLEFT", 12, 7)
        baselineCard.hintFs = makeFs(baselineCard, 10, "regular", "RIGHT", "textSecondary")
        if baselineCard.hintFs.SetWordWrap then baselineCard.hintFs:SetWordWrap(false) end
        baselineCard.hintFs:SetPoint("RIGHT", -12, 0)
        baselineCard.hintFs:SetText("Run 2+ AH scans over time to plot 24h & 7d trends")
        baselineCard:Hide()

        state.chart24h = chart24h
        state.chart7d = chart7d
        if chart24h then
            bindScrollWheel(chart24h)
            bindScrollWheel(chart24h.plot)
        end
        if chart7d then
            bindScrollWheel(chart7d)
            bindScrollWheel(chart7d.plot)
        end
        state.baselineCard = baselineCard
        state.chartsRow = {
            frame = chartsFrame,
            chart24h = chart24h,
            chart7d = chart7d,
            baselineCard = baselineCard,
        }
        DeepAnalysis.chart24h = chart24h
        DeepAnalysis.chart7d = chart7d
        DeepAnalysis.baselineCard = baselineCard
        DeepAnalysis.chartsRow = state.chartsRow

        -- Row 2: Concept B Split Timing Drawer (415px, mounted only when Snapshots / Snapshot Extension active)
        state.ensureTimingDrawer = function()
            if not hasSnapshotUI() then return nil end
            if state.timingDrawer then return state.timingDrawer end
            local h = H() or host
            local ext = h and h.app and h.app.snapshotExtension
            local Chart = ns.Chart
            local factory = (ext and type(ext.CreateHeatmapDrawer) == "function" and ext.CreateHeatmapDrawer)
                or (Chart and Chart.CreateHeatmapTimingDrawer)
            if factory then
                local drawer = factory(sc, 1020, 415, { compact = false, showCurve = true, skipInitialRedraw = true, deferThemeRedraw = true })
                state.timingDrawer = drawer
                DeepAnalysis.timingDrawer = drawer
                local df = drawer and (drawer.frame or drawer)
                if df and df.SetPoint then
                    df:SetPoint("TOPLEFT", sc, "TOPLEFT", 0, -78)
                end
                bindScrollWheel(df)
                if type(drawer) == "table" then
                    bindScrollWheel(drawer.banner)
                    bindScrollWheel(drawer.controls)
                    bindScrollWheel(drawer.matrixFrame)
                    bindScrollWheel(drawer.gridArea)
                    bindScrollWheel(drawer.hitOverlay)
                    bindScrollWheel(drawer.curveFrame)
                    bindScrollWheel(drawer.curvePlot)
                    bindScrollWheel(drawer.curveHitOverlay)
                    bindScrollWheel(drawer.emptyFrame)
                end
                return drawer
            end
            return nil
        end
        if hasSnapshotUI() then
            state.ensureTimingDrawer()
        end

        -- Vendor Yield & Material Buy Caps Card (Proposal A, shown for recipes with buy caps / variable or measured yield)
        local sep = pal.separator or pal.border or { 1, 1, 1, 0.14 }
        local vc = makeCard(sc, "glass_r10", "cardBg", "border", "orange")
        vc.titleFs = makeFs(vc, 10, "semibold", "LEFT", "textMuted")
        vc.titleFs:SetPoint("TOPLEFT", 12, -10)
        vc.titleFs:SetText("VENDOR YIELD & MATERIAL BUY CAPS")

        vc.badgeFs = makeFs(vc, 10, "semibold", "RIGHT", "accentGreen")
        if vc.badgeFs.SetWordWrap then vc.badgeFs:SetWordWrap(false) end
        vc.badgeFs:SetPoint("LEFT", vc.titleFs, "RIGHT", 8, 0)
        vc.badgeFs:SetPoint("TOPRIGHT", -12, -10)
        vc.badgeFs:SetText("")

        vc.spreadFs = makeFs(vc, 11, "regular", "LEFT", "text")
        if vc.spreadFs.SetWordWrap then vc.spreadFs:SetWordWrap(false) end
        vc.spreadFs:SetPoint("TOPLEFT", 12, -28)
        vc.spreadFs:SetPoint("TOPRIGHT", -12, -28)
        vc.spreadFs:SetHeight(16)

        vc.div = vc:CreateTexture(nil, "BORDER")
        vc.div:SetHeight(1)
        vc.div:SetPoint("TOPLEFT", 12, -50)
        vc.div:SetPoint("TOPRIGHT", -12, -50)
        vc.div:SetColorTexture(sep[1], sep[2], sep[3], sep[4] or 0.4)

        vc.vDiv = vc:CreateTexture(nil, "BORDER")
        vc.vDiv:SetWidth(1)
        vc.vDiv:SetColorTexture(sep[1], sep[2], sep[3], (sep[4] or 0.4) * 0.7)

        vc.capHdrFs = makeFs(vc, 9, "semibold", "LEFT", "textMuted")
        vc.capHdrFs:SetText("MATERIAL BUY CAPS (AH LIMITS)")

        vc.capEmptyFs = makeFs(vc, 10, "regular", "LEFT", "textMuted")
        vc.capEmptyFs:SetText("No AH material buy caps for this recipe.")
        vc.capEmptyFs:Hide()

        vc.histHdrFs = makeFs(vc, 9, "semibold", "LEFT", "textMuted")
        vc.histHdrFs:SetText("LEDGER ROLL DISTRIBUTION")

        vc.histMetaFs = makeFs(vc, 10, "semibold", "RIGHT", "textSecondary")
        vc.histMetaFs:SetText("")

        vc.histEmptyFs = makeFs(vc, 10, "regular", "CENTER", "textMuted")
        if vc.histEmptyFs.SetWordWrap then vc.histEmptyFs:SetWordWrap(true) end
        vc.histEmptyFs:SetText("Craft this recipe to measure real rolls (auto-switches at 10 casts).")
        vc.histEmptyFs:Hide()

        vc.histBars = {}
        for i = 1, 12 do
            local slot = CreateFrame("Frame", nil, vc)
            slot:SetSize(24, 68)
            slot.countFs = makeFs(slot, 9, "semibold", "CENTER", "textSecondary")
            slot.countFs:SetPoint("BOTTOMLEFT", slot, "BOTTOMLEFT", 0, 14)
            slot.countFs:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", 0, 14)
            slot.countFs:SetHeight(12)
            slot.barTex = slot:CreateTexture(nil, "ARTWORK")
            slot.barTex:SetPoint("BOTTOMLEFT", slot, "BOTTOMLEFT", 2, 14)
            slot.barTex:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", -2, 14)
            slot.barTex:SetHeight(8)
            slot.barTex:SetColorTexture(0.18, 0.85, 0.45, 0.72)
            slot.lblFs = makeFs(slot, 9, "semibold", "CENTER", "textMuted")
            slot.lblFs:SetPoint("BOTTOMLEFT", slot, "BOTTOMLEFT", 0, 0)
            slot.lblFs:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", 0, 0)
            slot.lblFs:SetHeight(12)
            slot:Hide()
            vc.histBars[i] = slot
        end

        vc:Hide()
        state.vcCard = vc
        DeepAnalysis.vcCard = vc

        -- Disenchanting Analysis Card (shown for disenchantable items and crafted gear)
        local de = makeCard(sc, "glass_r10", "cardBg", "border", "purple")
        de.titleFs = makeFs(de, 10, "semibold", "LEFT", "textMuted")
        de.titleFs:SetPoint("TOPLEFT", 12, -10)
        de.titleFs:SetText("DISENCHANTING ANALYSIS")

        de.badgeFs = makeFs(de, 10, "semibold", "RIGHT", "textBlue")
        if de.badgeFs.SetWordWrap then de.badgeFs:SetWordWrap(false) end
        de.badgeFs:SetPoint("LEFT", de.titleFs, "RIGHT", 8, 0)
        de.badgeFs:SetPoint("TOPRIGHT", -12, -10)
        de.badgeFs:SetText("")

        de.statRows = {}
        for i = 1, 8 do
            local sr = CreateFrame("Frame", nil, de)
            sr:SetHeight(18)
            sr:EnableMouse(true)
            bindScrollWheel(sr)
            sr.lblFs = makeFs(sr, 11, "regular", "LEFT", "textSecondary")
            if sr.lblFs.SetWordWrap then sr.lblFs:SetWordWrap(false) end
            sr.valFs = makeFs(sr, 11, "semibold", "RIGHT", "text")
            if sr.valFs.SetWordWrap then sr.valFs:SetWordWrap(false) end
            sr.sep = sr:CreateTexture(nil, "BORDER")
            sr.sep:SetPoint("BOTTOMLEFT", 0, 0)
            sr.sep:SetPoint("BOTTOMRIGHT", 0, 0)
            sr.sep:SetHeight(1)
            sr:SetScript("OnEnter", function(self)
                local gt = _G.GameTooltip
                if not gt or not self._label then return end
                gt:SetOwner(self, "ANCHOR_RIGHT")
                gt:AddLine(tostring(self._label), 1, 0.85, 0.25)
                gt:AddLine(tostring(self._fullVal or (self.valFs and self.valFs:GetText()) or "-"), 0.92, 0.94, 0.98, true)
                local TT = daTheme()
                if TT and TT.LiftTooltip then TT.LiftTooltip(gt) end
                gt:Show()
            end)
            sr:SetScript("OnLeave", hideTooltip)
            sr:Hide()
            de.statRows[i] = sr
        end

        de.div = de:CreateTexture(nil, "BORDER")
        de.div:SetHeight(1)
        de.div:SetPoint("TOPLEFT", 12, -66)
        de.div:SetPoint("TOPRIGHT", -12, -66)
        de.div:SetColorTexture(sep[1], sep[2], sep[3], sep[4] or 0.4)

        de.matHdrFs = makeFs(de, 9, "semibold", "LEFT", "textMuted")
        de.matHdrFs:SetText("MATERIAL OUTCOMES (CLICK TO INSPECT)")

        de.matEmptyFs = makeFs(de, 10, "regular", "LEFT", "textMuted")
        de.matEmptyFs:SetText("No priced disenchant outcomes available.")
        de.matEmptyFs:Hide()

        de:Hide()
        state.deCard = de
        DeepAnalysis.deCard = de

        -- Craft Speed & Profit / Hour Card (shown for craftable recipes)
        local gph = makeCard(sc, "glass_r10", "cardBg", "border", "green")
        gph.titleFs = makeFs(gph, 10, "semibold", "LEFT", "textMuted")
        gph.titleFs:SetPoint("TOPLEFT", 12, -10)
        gph.titleFs:SetText("CRAFT SPEED & PROFIT / HOUR")

        gph.badgeFs = makeFs(gph, 10, "semibold", "RIGHT", "accentGreen")
        if gph.badgeFs.SetWordWrap then gph.badgeFs:SetWordWrap(false) end
        gph.badgeFs:SetPoint("LEFT", gph.titleFs, "RIGHT", 8, 0)
        gph.badgeFs:SetPoint("TOPRIGHT", -12, -10)
        gph.badgeFs:SetText("")

        gph.metaFs = makeFs(gph, 10, "regular", "LEFT", "textSecondary")
        if gph.metaFs.SetWordWrap then gph.metaFs:SetWordWrap(false) end
        gph.metaFs:SetPoint("TOPLEFT", 12, -28)
        gph.metaFs:SetPoint("TOPRIGHT", -12, -28)
        gph.metaFs:SetHeight(16)

        gph.div = gph:CreateTexture(nil, "BORDER")
        gph.div:SetHeight(1)
        gph.div:SetPoint("TOPLEFT", 12, -48)
        gph.div:SetPoint("TOPRIGHT", -12, -48)
        gph.div:SetColorTexture(sep[1], sep[2], sep[3], sep[4] or 0.4)

        local gphColDefs = {
            { "ROUTE",          "LEFT" },
            { "CYCLE TIME",     "RIGHT" },
            { "CRAFTS / HR",    "RIGHT" },
            { "QTY / HR",       "RIGHT" },
            { "PROFIT / CRAFT", "RIGHT" },
            { "PROFIT / HR",    "RIGHT" },
        }
        gph.colHeaders = {}
        for i, cd in ipairs(gphColDefs) do
            local hfs = makeFs(gph, 9, "semibold", cd[2], "textMuted")
            hfs:SetText(cd[1])
            gph.colHeaders[i] = hfs
        end

        gph.rows = {}
        for i = 1, 9 do
            local gr = CreateFrame("Frame", nil, gph)
            gr:SetHeight(24)
            gr.bestBg = gr:CreateTexture(nil, "BACKGROUND")
            gr.bestBg:SetAllPoints(gr)
            gr.bestBg:Hide()
            gr.sep = gr:CreateTexture(nil, "BORDER")
            gr.sep:SetPoint("TOPLEFT", 0, 0)
            gr.sep:SetPoint("TOPRIGHT", 0, 0)
            gr.sep:SetHeight(1)
            gr.routeFs = makeFs(gr, 11, "semibold", "LEFT", "text")
            if gr.routeFs.SetWordWrap then gr.routeFs:SetWordWrap(false) end
            gr.cycleFs = makeFs(gr, 11, "regular", "RIGHT", "textSecondary")
            if gr.cycleFs.SetWordWrap then gr.cycleFs:SetWordWrap(false) end
            gr.craftsFs = makeFs(gr, 11, "semibold", "RIGHT", "text")
            if gr.craftsFs.SetWordWrap then gr.craftsFs:SetWordWrap(false) end
            gr.qtyFs = makeFs(gr, 11, "regular", "RIGHT", "textSecondary")
            if gr.qtyFs.SetWordWrap then gr.qtyFs:SetWordWrap(false) end
            gr.profitFs = makeFs(gr, 11, "semibold", "RIGHT", "text")
            if gr.profitFs.SetWordWrap then gr.profitFs:SetWordWrap(false) end
            gr.gphFs = makeFs(gr, 11, "semibold", "RIGHT", "text")
            if gr.gphFs.SetWordWrap then gr.gphFs:SetWordWrap(false) end
            gr:EnableMouse(true)
            bindScrollWheel(gr)
            gr:SetScript("OnEnter", function(self)
                if not self._spec then return end
                local sp = self._spec
                local gt = _G.GameTooltip
                if not gt then return end
                gt:SetOwner(self, "ANCHOR_RIGHT")
                gt:AddLine(tostring(sp.label or ""):gsub("^%s+", ""), 1, 0.85, 0.25)
                gt:AddLine(string.format("Cycle: %s  |  Crafts/hr: %s  |  Qty/hr: %s",
                    tostring(self.cycleFs:GetText() or "-"),
                    tostring(self.craftsFs:GetText() or "-"),
                    tostring(self.qtyFs:GetText() or "-")), 0.9, 0.92, 0.96, true)
                gt:AddLine(string.format("Profit/craft: %s  |  Profit/hr: %s",
                    tostring(self.profitFs:GetText() or "-"),
                    tostring(self.gphFs:GetText() or "-")), 0.9, 0.92, 0.96, true)
                local TT = daTheme()
                if TT and TT.LiftTooltip then TT.LiftTooltip(gt) end
                gt:Show()
            end)
            gr:SetScript("OnLeave", hideTooltip)
            gr:Hide()
            gph.rows[i] = gr
        end

        gph:Hide()
        state.gphCard = gph
        DeepAnalysis.gphCard = gph

        -- Row 3 Left Card: Overview + Full Reagents & Movers Breakdown
        local left = makeCard(sc, "glass_r10", "cardBg", "border", "gold")
        state.leftCard = left
        DeepAnalysis.leftCard = left

        left.hdrTitle = makeFs(left, 10, "semibold", "LEFT", "textMuted")
        left.hdrTitle:SetPoint("TOPLEFT", 12, -11)
        left.hdrTitle:SetText("CRAFT & MARKET OVERVIEW")

        local pillOpts = { variant = "secondary", pill = true, border = true, fontSize = 10, weight = "semibold" }
        left.win7dBtn = mkBtn(left, "7d", 42, 22, pillOpts)
        left.win7dBtn:SetPoint("TOPRIGHT", left, "TOPRIGHT", -10, -7)
        left.win24Btn = mkBtn(left, "24h", 44, 22, pillOpts)
        left.win24Btn:SetPoint("RIGHT", left.win7dBtn, "LEFT", -4, 0)
        local function switchWindow(win)
            win = (win == "24h") and "24h" or "7d"
            if state.window == win and _G.MerchantMasterDB and _G.MerchantMasterDB.quickLookWindow == win then
                return
            end
            _G.MerchantMasterDB = _G.MerchantMasterDB or {}
            _G.MerchantMasterDB.quickLookWindow = win
            state.window = win
            if state.target then
                state.target.window = win
                if state.target.context then state.target.context.window = win end
                if DeepAnalysis._updateWindowWidgets and DeepAnalysis._updateWindowWidgets(win) then
                    return
                end
                DeepAnalysis.Render(state.target, true)
            end
        end
        left.win24Btn:SetScript("OnClick", function() switchWindow("24h") end)
        left.win7dBtn:SetScript("OnClick", function() switchWindow("7d") end)
        bindScrollWheel(left.win24Btn)
        bindScrollWheel(left.win7dBtn)

        -- Visual Economy Bar Card (54px at y=-36 inside leftCard)
        local econCard = makeCard(left, "glass_r10", "cardAltBg", "border", "neutral")
        econCard:SetHeight(42)
        econCard.craftFrame = CreateFrame("Frame", nil, econCard)
        econCard.craftFrame:SetAllPoints(econCard)
        econCard.craftBars = {}
        local craftDefs = {
            { label = "Craft Cost",  colorKey = "accentOrange" },
            { label = "Net AH Sale", colorKey = "accentBlue" },
            { label = "Net Profit",  colorKey = "accentGreen" },
        }
        for i, cd in ipairs(craftDefs) do
            local slot = CreateFrame("Frame", nil, econCard.craftFrame)
            slot:SetHeight(12)
            slot.lblFs = makeFs(slot, 9, "semibold", "LEFT", "textSecondary")
            if slot.lblFs.SetWordWrap then slot.lblFs:SetWordWrap(false) end
            slot.lblFs:SetText(cd.label)
            slot.trackTex = slot:CreateTexture(nil, "BORDER")
            slot.trackTex:SetHeight(5)
            slot.fillTex = slot:CreateTexture(nil, "ARTWORK")
            slot.fillTex:SetHeight(5)
            slot.valFs = makeFs(slot, 10, "semibold", "RIGHT", "text")
            if slot.valFs.SetWordWrap then slot.valFs:SetWordWrap(false) end
            slot._ratio = 0
            slot._colorKey = cd.colorKey
            slot._valColorKey = "text"
            econCard.craftBars[i] = slot
        end

        econCard.rangeFrame = CreateFrame("Frame", nil, econCard)
        econCard.rangeFrame:SetAllPoints(econCard)
        econCard.rangeLabels = {
            makeFs(econCard.rangeFrame, 10, "regular", "LEFT", "textSecondary"),
            makeFs(econCard.rangeFrame, 10, "semibold", "CENTER", "text"),
            makeFs(econCard.rangeFrame, 10, "regular", "RIGHT", "textSecondary"),
        }
        for _, rlbl in ipairs(econCard.rangeLabels) do
            if rlbl.SetWordWrap then rlbl:SetWordWrap(false) end
        end
        econCard.rangeTrack = econCard.rangeFrame:CreateTexture(nil, "BORDER")
        econCard.rangeTrack:SetHeight(5)
        econCard.rangeSpan = econCard.rangeFrame:CreateTexture(nil, "ARTWORK", nil, 0)
        econCard.rangeSpan:SetHeight(5)
        econCard.rangeMarkers = {}
        econCard._markerFracs = { 0, 0.5, 1 }
        econCard._markerColorKeys = { "textMuted", "accentBlue", "accentOrange" }
        for i = 1, 3 do
            local mk = econCard.rangeFrame:CreateTexture(nil, "OVERLAY")
            mk:SetSize(7, 9)
            econCard.rangeMarkers[i] = mk
        end
        econCard.rangeFrame:Hide()
        left.econBarCard = econCard

        left.overviewRows = {}
        for i = 1, 6 do
            local r = CreateFrame("Frame", nil, left)
            r:SetHeight(19)
            r.sep = r:CreateTexture(nil, "BORDER")
            r.sep:SetPoint("TOPLEFT", 0, 0)
            r.sep:SetPoint("TOPRIGHT", 0, 0)
            r.sep:SetHeight(1)
            r.sep:SetColorTexture(sep[1], sep[2], sep[3], (sep[4] or 0.4) * 0.55)
            r.labelFs = makeFs(r, 11, "semibold", "LEFT", "text")
            r.qtyFs = makeFs(r, 10, "regular", "RIGHT", "textMuted")
            r.valueFs = makeFs(r, 11, "semibold", "RIGHT", "text")
            r.deltaFs = makeFs(r, 10, "semibold", "RIGHT", "textMuted")
            r.covFs = makeFs(r, 10, "regular", "RIGHT", "textMuted")
            left.overviewRows[i] = r
        end

        left.divider = left:CreateTexture(nil, "BORDER")
        left.divider:SetHeight(1)
        left.divider:SetColorTexture(sep[1], sep[2], sep[3], sep[4] or 0.4)

        left.reagTitle = makeFs(left, 10, "semibold", "LEFT", "textMuted")
        if left.reagTitle.SetWordWrap then left.reagTitle:SetWordWrap(false) end
        left.reagTitle:SetText("CRAFTING BREAKDOWN")

        left.colHeaders = {}
        local hdrSpecs = {
            { "ITEM", "LEFT" },
            { "QTY", "RIGHT" },
            { "UNIT", "RIGHT" },
            { "EXTENDED", "RIGHT" },
            { "TREND / SRC", "RIGHT" },
            { "OWN / AH", "RIGHT" },
        }
        for i, hs in ipairs(hdrSpecs) do
            local fs = makeFs(left, 9, "semibold", hs[2], "textMuted")
            fs:SetText(hs[1])
            left.colHeaders[i] = fs
        end

        left.reagEmptyFs = makeFs(left, 11, "regular", "LEFT", "textMuted")
        left.reagEmptyFs:SetText("Not craftable")
        left.reagEmptyFs:Hide()

        left.usedInDivider = left:CreateTexture(nil, "BORDER")
        left.usedInDivider:SetHeight(1)
        left.usedInDivider:SetColorTexture(sep[1], sep[2], sep[3], sep[4] or 0.4)

        left.usedInTitle = makeFs(left, 10, "semibold", "LEFT", "textMuted")
        if left.usedInTitle.SetWordWrap then left.usedInTitle:SetWordWrap(false) end
        left.usedInTitle:SetText("USED IN")

        left.usedInToggleBtn = mkBtn(left, "Show all", 88, 18, pillOpts)
        left.usedInToggleBtn:SetScript("OnClick", function()
            state.usedInExpanded = not state.usedInExpanded
            state.usedInPage = 1
            if state.target then
                if DeepAnalysis._rerenderUsedIn then
                    DeepAnalysis._rerenderUsedIn()
                else
                    DeepAnalysis.Render(state.target, true)
                end
            end
        end)
        bindScrollWheel(left.usedInToggleBtn)
        left.usedInToggleBtn:Hide()

        left.usedInPrevBtn = mkBtn(left, "< Prev", 64, 18, pillOpts)
        left.usedInPrevBtn:SetScript("OnClick", function()
            if not state.usedInExpanded then return end
            local cur = tonumber(state.usedInPage) or 1
            if cur > 1 then
                state.usedInPage = cur - 1
                if state.target and DeepAnalysis._rerenderUsedIn then
                    DeepAnalysis._rerenderUsedIn()
                end
            end
        end)
        bindScrollWheel(left.usedInPrevBtn)
        left.usedInPrevBtn:Hide()

        left.usedInNextBtn = mkBtn(left, "Next >", 64, 18, pillOpts)
        left.usedInNextBtn:SetScript("OnClick", function()
            if not state.usedInExpanded then return end
            local cur = tonumber(state.usedInPage) or 1
            local totalP = tonumber(state.usedInTotalPages) or 1
            if cur < totalP then
                state.usedInPage = cur + 1
                if state.target and DeepAnalysis._rerenderUsedIn then
                    DeepAnalysis._rerenderUsedIn()
                end
            end
        end)
        bindScrollWheel(left.usedInNextBtn)
        left.usedInNextBtn:Hide()

        left.usedInPageFs = makeFs(left, 10, "semibold", "CENTER", "textSecondary")
        if left.usedInPageFs.SetWordWrap then left.usedInPageFs:SetWordWrap(false) end
        left.usedInPageFs:SetText("")
        left.usedInPageFs:Hide()

        left.usedInColHeaders = {}
        local usedInHdrSpecs = {
            { "RECIPE", "LEFT" },
            { "USES", "RIGHT" },
            { "SELL PRICE", "RIGHT" },
            { "PROFESSION", "RIGHT" },
            { "TREND", "RIGHT" },
            { "OWN / AH", "RIGHT" },
        }
        for i, hs in ipairs(usedInHdrSpecs) do
            local fs = makeFs(left, 9, "semibold", hs[2], "textMuted")
            fs:SetText(hs[1])
            left.usedInColHeaders[i] = fs
        end

        left.usedInEmptyFs = makeFs(left, 10, "regular", "LEFT", "textMuted")
        left.usedInEmptyFs:SetText("Not used in any crafting recipes.")
        left.usedInEmptyFs:Hide()
        DeepAnalysis.usedInRows = state.usedInRows

        -- Row 3 Right Column: 3 Stacked Cards
        local rightCardAccents = {
            ["COMPETITION, VELOCITY & QUALITY"] = "blue",
            ["PERSONAL LEDGER & CROSS-ALT INVENTORY"] = "green",
            ["ACQUISITION, SCROLL, SKILL & COOLDOWN"] = "purple",
        }
        local function makeInfoCard(title)
            local c = makeCard(sc, "glass_r10", "cardBg", "border", rightCardAccents[title] or "neutral")
            c.titleFs = makeFs(c, 10, "semibold", "LEFT", "textMuted")
            c.titleFs:SetPoint("TOPLEFT", 12, -10)
            c.titleFs:SetPoint("TOPRIGHT", -12, -10)
            c.titleFs:SetHeight(14)
            c.titleFs:SetText(title)
            c.bodyFs = makeFs(c, 11, "regular", "LEFT", "text")
            if c.bodyFs.SetJustifyV then c.bodyFs:SetJustifyV("TOP") end
            if c.bodyFs.SetWordWrap then c.bodyFs:SetWordWrap(true) end
            if c.bodyFs.SetSpacing then c.bodyFs:SetSpacing(3) end
            c.bodyFs:SetPoint("TOPLEFT", 12, -28)
            c.bodyFs:SetPoint("TOPRIGHT", -12, -28)
            return c
        end

        state.compCard = makeInfoCard("COMPETITION, VELOCITY & QUALITY")
        if state.compCard.EnableMouse then state.compCard:EnableMouse(true) end
        bindScrollWheel(state.compCard)
        state.compCard:SetScript("OnEnter", function(self)
            local gt = _G.GameTooltip
            local TT = daTheme()
            if gt and self._salesItemID and TT and TT.AddSalesPerDayBlock then
                TT.AddSalesPerDayBlock(gt, self._salesItemID, {
                    owner = self,
                    anchor = "ANCHOR_LEFT",
                    mode = "detailed",
                    econKey = self._salesEconKey,
                    row = self._salesRow,
                })
            end
        end)
        state.compCard:SetScript("OnLeave", hideTooltip)
        state.compCard.heatBar = CreateFrame("Frame", nil, state.compCard)
        state.compCard.heatBar:SetHeight(24)
        state.compCard.heatTiers = {}
        state.compCard._activeTier = 1
        for i, spec in ipairs(HEAT_TIERS) do
            local tf = CreateFrame("Frame", nil, state.compCard.heatBar)
            tf:SetHeight(22)
            tf.bgTex = tf:CreateTexture(nil, "BACKGROUND")
            tf.bgTex:SetAllPoints(tf)
            tf.lblFs = makeFs(tf, 10, "semibold", "CENTER", "textMuted")
            tf.lblFs:SetAllPoints(tf)
            tf.lblFs:SetText(spec.label)
            state.compCard.heatTiers[i] = tf
        end
        -- Dedicated velocity spectrum gauge shown in snapshot mode so 24h price strip never replaces velocity
        local vg = CreateFrame("Frame", nil, state.compCard)
        vg:SetHeight(24)
        vg.captionFs = makeFs(vg, 9, "semibold", "LEFT", "textSecondary")
        if vg.captionFs.SetWordWrap then vg.captionFs:SetWordWrap(false) end
        vg.captionFs:SetHeight(12)
        vg.captionFs:SetText("Sales Heat")
        vg.bar = CreateFrame("Frame", nil, vg)
        vg.bar:SetHeight(8)
        vg.segs = {}
        for i = 1, 12 do
            local seg = vg.bar:CreateTexture(nil, "ARTWORK", nil, 0)
            seg:SetHeight(8)
            vg.segs[i] = seg
        end
        vg.markerHalo = vg.bar:CreateTexture(nil, "OVERLAY", nil, 1)
        vg.markerHalo:SetSize(6, 14)
        vg.marker = vg.bar:CreateTexture(nil, "OVERLAY", nil, 2)
        vg.marker:SetSize(4, 12)
        vg._heatFrac = 0.12
        vg:Hide()
        state.compCard.velocityGauge = vg

        local hsf = CreateFrame("Frame", nil, state.compCard)
        hsf:SetHeight(26)
        hsf.captionFs = makeFs(hsf, 9, "semibold", "LEFT", "textSecondary")
        if hsf.captionFs.SetWordWrap then hsf.captionFs:SetWordWrap(false) end
        hsf.captionFs:SetHeight(12)
        hsf.captionFs:SetText("Sales Heat")
        hsf.strip24h = (ns.Chart and ns.Chart.CreateHeatStrip24h)
            and ns.Chart.CreateHeatStrip24h(hsf, { height = 8, showNowTick = true })
            or nil
        hsf.stripTicks = {}
        for i, tkLbl in ipairs({ "00", "06", "12", "18", "23" }) do
            local tk = makeFs(hsf, 8, "regular", i == 1 and "LEFT" or (i == 5 and "RIGHT" or "CENTER"), "textMuted")
            tk:SetText(tkLbl)
            tk:SetHeight(10)
            tk:Hide()
            hsf.stripTicks[i] = tk
        end
        hsf.spectrumBar = CreateFrame("Frame", nil, hsf)
        hsf.spectrumBar:SetHeight(8)
        hsf.spectrumSegs = {}
        for i = 1, 12 do
            local seg = hsf.spectrumBar:CreateTexture(nil, "ARTWORK", nil, 0)
            seg:SetHeight(8)
            hsf.spectrumSegs[i] = seg
        end
        hsf.spectrumMarkerHalo = hsf.spectrumBar:CreateTexture(nil, "OVERLAY", nil, 1)
        hsf.spectrumMarkerHalo:SetSize(6, 14)
        hsf.spectrumMarker = hsf.spectrumBar:CreateTexture(nil, "OVERLAY", nil, 2)
        hsf.spectrumMarker:SetSize(4, 12)
        hsf._mode = "spectrum"
        hsf._heatFrac = 0.12
        state.compCard.heatStripFrame = hsf

        state.ledgerCard = makeInfoCard("PERSONAL LEDGER & CROSS-ALT INVENTORY")
        local lc = state.ledgerCard
        lc.horizonFrame = CreateFrame("Frame", nil, lc)
        lc.horizonFrame:SetHeight(56)
        lc.horizonCols = {}
        for i, hLbl in ipairs({ "7d", "30d", "All-Time" }) do
            local cf = CreateFrame("Frame", nil, lc.horizonFrame)
            cf:SetHeight(56)
            cf.valFs = makeFs(cf, 10, "semibold", "CENTER", "text")
            if cf.valFs.SetWordWrap then cf.valFs:SetWordWrap(false) end
            cf.barTrack = cf:CreateTexture(nil, "BORDER")
            cf.barTrack:SetHeight(20)
            cf.barFill = cf:CreateTexture(nil, "ARTWORK")
            cf.barFill:SetHeight(6)
            cf.lblFs = makeFs(cf, 9, "semibold", "CENTER", "textMuted")
            cf.lblFs:SetText(hLbl)
            cf._ratio = 0
            cf._colorKey = "accentGreen"
            cf._valColorKey = "text"
            lc.horizonCols[i] = cf
        end
        lc.emptyTradesFs = makeFs(lc, 10, "regular", "LEFT", "textMuted")
        lc.emptyTradesFs:SetText("No personal AH trades recorded yet")
        lc.emptyTradesFs:Hide()

        lc.saleRateRow = CreateFrame("Frame", nil, lc)
        lc.saleRateRow:SetHeight(24)
        lc.saleRateRow.lblFs = makeFs(lc.saleRateRow, 10, "semibold", "LEFT", "textSecondary")
        if lc.saleRateRow.lblFs.SetWordWrap then lc.saleRateRow.lblFs:SetWordWrap(false) end
        if T and T.CreateProgressBar then
            lc.saleRateRow.bar = T.CreateProgressBar(lc.saleRateRow, 6, { width = 200 })
        else
            lc.saleRateRow.fallbackTrack = lc.saleRateRow:CreateTexture(nil, "BORDER")
            lc.saleRateRow.fallbackTrack:SetHeight(6)
            lc.saleRateRow.fallbackFill = lc.saleRateRow:CreateTexture(nil, "ARTWORK")
            lc.saleRateRow.fallbackFill:SetHeight(6)
        end
        lc.saleRateRow._frac = 0
        lc.saleRateRow._colorKey = "accentGreen"
        lc.saleRateRow:Hide()

        lc.stockRow = CreateFrame("Frame", nil, lc)
        lc.stockRow:SetHeight(22)
        lc.stockChips = {}
        for i, sLbl in ipairs({ "Bags", "Bank", "Mail", "AH" }) do
            local ch = CreateFrame("Frame", nil, lc.stockRow)
            ch:SetHeight(20)
            ch.bgTex = ch:CreateTexture(nil, "BACKGROUND")
            ch.bgTex:SetAllPoints(ch)
            ch.lblFs = makeFs(ch, 10, "semibold", "CENTER", "textMuted")
            if ch.lblFs.SetWordWrap then ch.lblFs:SetWordWrap(false) end
            ch.lblFs:SetAllPoints(ch)
            ch.lblFs:SetText(sLbl .. " 0")
            ch._qty = 0
            lc.stockChips[i] = ch
        end

        state.acqCard = makeInfoCard("ACQUISITION, SCROLL, SKILL & COOLDOWN")
        local ac = state.acqCard
        ac.pillRow = CreateFrame("Frame", nil, ac)
        ac.pillRow:SetHeight(22)
        ac.pills = {}
        for i = 1, 6 do
            local p
            if T and T.CreateBadgePill then
                p = T.CreateBadgePill(ac.pillRow, "", "neutral", { height = 20, fontSize = 10, padX = 12 })
                p.frame:Hide()
            else
                local pf = CreateFrame("Frame", nil, ac.pillRow)
                pf:SetSize(72, 20)
                local bg = pf:CreateTexture(nil, "BACKGROUND")
                bg:SetAllPoints(pf)
                bg:SetColorTexture(0.3, 0.3, 0.35, 0.25)
                local lbl = makeFs(pf, 10, "semibold", "CENTER", "text")
                lbl:SetAllPoints(pf)
                p = {
                    frame = pf,
                    label = lbl,
                    SetVariant = function(self, _, txt)
                        self.label:SetText(tostring(txt or ""))
                        self.frame:SetWidth(math.max(44, #tostring(txt or "") * 6 + 14))
                    end,
                }
                pf:Hide()
            end
            ac.pills[i] = p
        end

        DeepAnalysis.compCard = state.compCard
        DeepAnalysis.ledgerCard = state.ledgerCard
        DeepAnalysis.acqCard = state.acqCard
        DeepAnalysis.rightCol = { state.compCard, state.ledgerCard, state.acqCard }

        -- Row 4 Full Width: All Auction Houses (Latest-Only Price & Qty Comparison)
        local allAh = makeCard(sc, "glass_r10", "cardBg", "border", "blue")
        allAh.titleFs = makeFs(allAh, 10, "semibold", "LEFT", "textMuted")
        allAh.titleFs:SetText("ALL AUCTION HOUSES (LATEST)")
        allAh.summaryFs = makeFs(allAh, 11, "regular", "LEFT", "textSecondary")
        if allAh.summaryFs.SetWordWrap then allAh.summaryFs:SetWordWrap(false) end
        allAh.div = allAh:CreateTexture(nil, "BORDER")
        allAh.div:SetHeight(1)
        allAh.div:SetColorTexture(sep[1], sep[2], sep[3], sep[4] or 0.4)

        allAh.filterBtns = {}
        local ahPillOpts = { variant = "secondary", pill = true, border = true, fontSize = 10, weight = "semibold" }
        for _, spec in ipairs(ALL_AH_FILTERS) do
            local fKey = spec.key
            local fBtn = mkBtn(allAh, spec.label, spec.width, 22, ahPillOpts)
            fBtn:SetScript("OnClick", function()
                state.allAhFilter = fKey
                paintAllAhRows()
                DeepAnalysis.Layout(nil, nil, true)
            end)
            bindScrollWheel(fBtn)
            allAh.filterBtns[fKey] = fBtn
        end

        allAh.colBtns = {}
        for i, cs in ipairs(ALL_AH_COLS) do
            local cKey = cs.key
            local cBtn = CreateFrame("Button", nil, allAh)
            cBtn:EnableMouse(true)
            cBtn:RegisterForClicks("LeftButtonUp")
            cBtn.fs = makeFs(cBtn, 9, "semibold", cs.align, "textMuted")
            cBtn.fs:SetAllPoints(cBtn)
            cBtn.fs:SetText(cs.label)
            cBtn:SetScript("OnClick", function()
                if state.allAhSortCol == cKey then
                    state.allAhSortAsc = not state.allAhSortAsc
                else
                    state.allAhSortCol = cKey
                    state.allAhSortAsc = (cKey ~= "qty")
                end
                paintAllAhRows()
            end)
            bindScrollWheel(cBtn)
            allAh.colBtns[i] = cBtn
        end

        allAh.emptyFs = makeFs(allAh, 11, "regular", "CENTER", "textMuted")
        allAh.emptyFs:SetText("No houses match the selected faction filter.")
        allAh.emptyFs:Hide()
        allAh:Hide()
        state.allAhCard = allAh
        DeepAnalysis.allAhCard = allAh

        if T and T.RegisterWidget then T.RegisterWidget(root, applyTheme) end
        if not state._currencyHooked and T and type(T.OnCurrencyChanged) == "function" then
            state._currencyHooked = true
            T.OnCurrencyChanged(function()
                state.dirtyThemeRender = true
                if isRootVisible() then
                    if state.target then
                        DeepAnalysis.Refresh()
                    elseif state.emptyCard and state.emptyCard:IsShown() then
                        state.dirtyThemeRender = false
                        DeepAnalysis.ShowEmptyPicker()
                    end
                end
            end)
        end
        local function flushDirtyTheme()
            if not isRootVisible() then return end
            local cur = app()
            if cur and cur._openingDeepAnalysis then return end
            if state.target and (isPlaceholderItemName(state.target.name) or isPlaceholderItemName(state.titleText)) then
                local tid = getTargetItemID(state.target)
                local h = H() or host
                local resolved = (tid and h and h.ItemName) and h.ItemName(tid) or nil
                if type(resolved) == "string" and not isPlaceholderItemName(resolved) then
                    state.target.name = resolved
                    state.qlDualCache = nil
                    state.dirtyThemeRender = true
                end
            end
            local curRev = (T and T.GetCurrencyRevision and T.GetCurrencyRevision()) or 0
            if state.dirtyThemeRender or state.lastCurrencyRev ~= curRev then
                if state.target then
                    state.dirtyThemeRender = false
                    DeepAnalysis.Render(state.target, true)
                    return
                elseif state.emptyCard and state.emptyCard:IsShown() then
                    state.dirtyThemeRender = false
                    state.lastCurrencyRev = curRev
                    DeepAnalysis.ShowEmptyPicker()
                    return
                end
            end
            if state.built and (state.target or (state.emptyCard and state.emptyCard:IsShown())) then
                local liveW, liveH = resolveViewportSize(nil, nil)
                if math.abs(liveW - (state.viewportW or 0)) >= 2 or math.abs(liveH - (state.viewportH or 0)) >= 2 then
                    DeepAnalysis.Layout(liveW, liveH, false)
                end
            end
            local qrBtn = state.header and state.header.quickRefreshBtn
            if state._qrDirty or not (qrBtn and qrBtn._qrState) then
                state._qrDirty = false
                QR.syncBtn()
            end
        end
        if root.RegisterEvent then
            pcall(root.RegisterEvent, root, "AUCTION_HOUSE_SHOW")
            pcall(root.RegisterEvent, root, "AUCTION_HOUSE_CLOSED")
            pcall(root.RegisterEvent, root, "GET_ITEM_INFO_RECEIVED")
        end
        root:SetScript("OnEvent", function(_, ev, arg1, arg2)
            if ev == "AUCTION_HOUSE_SHOW" or ev == "AUCTION_HOUSE_CLOSED" then
                if isRootVisible() then
                    state._qrDirty = false
                    QR.syncBtn()
                else
                    state._qrDirty = true
                end
            elseif ev == "GET_ITEM_INFO_RECEIVED" then
                if not isRootVisible() then return end
                if readable(arg1) and readable(arg2) and arg2 == true and type(arg1) == "number" and arg1 > 0 and state.target then
                    local tid = getTargetItemID(state.target)
                    if tid and tid == arg1 then
                        local h = H() or host
                        local resolved = (h and h.ItemName) and h.ItemName(tid) or nil
                        if type(resolved) == "string" and not isPlaceholderItemName(resolved) then
                            if isPlaceholderItemName(state.target.name) or isPlaceholderItemName(state.titleText) then
                                state.target.name = resolved
                                state.qlDualCache = nil
                                DeepAnalysis.Render(state.target, true)
                            end
                        end
                    end
                end
            end
        end)
        if root.HookScript then
            root:HookScript("OnShow", flushDirtyTheme)
        else
            root:SetScript("OnShow", flushDirtyTheme)
        end
        local function onRootHide()
            hideTooltip()
            DeepAnalysis.CloseItemSearchDrop()
        end
        if root.HookScript then
            root:HookScript("OnHide", onRootHide)
        else
            root:SetScript("OnHide", onRootHide)
        end
        root:SetScript("OnSizeChanged", function(_, w, h)
            if state._inSizeChanged then return end
            if not isRootVisible() then return end
            w = tonumber(w) or 0
            h = tonumber(h) or 0
            if w <= 100 or h <= 100 then return end
            if math.abs(w - (state.viewportW or 0)) < 2 and math.abs(h - (state.viewportH or 0)) < 2 then
                return
            end
            state._inSizeChanged = true
            local ok, err = pcall(DeepAnalysis.Layout, w, h, false)
            state._inSizeChanged = false
            if not ok then error(err) end
        end)
        if parent and parent.HookScript then
            parent:HookScript("OnShow", flushDirtyTheme)
        end

        state.built = true
        applyTheme()
        return root
    end

    local function estimateWrappedHeight(str, widthPx, lineHeight)
        local w = math.max(180, tonumber(widthPx) or 360)
        local charsPerLine = math.max(20, math.floor(w / 6.8))
        local totalLines = 0
        local raw = tostring(str or "")
        for rawLine in (raw .. "\n"):gmatch("([^\n]*)\n") do
            local iconCount = 0
            local noIcons = rawLine:gsub("|T.-|t", function()
                iconCount = iconCount + 1
                return "   "
            end)
            local clean = stripCodes(noIcons)
            if #clean == 0 then
                totalLines = totalLines + 1
            else
                local lineLen = 0
                local linesForPara = 1
                for word in clean:gmatch("%S+") do
                    local wl = #word
                    if lineLen == 0 then
                        if wl > charsPerLine then
                            linesForPara = linesForPara + math.floor((wl - 1) / charsPerLine)
                            lineLen = ((wl - 1) % charsPerLine) + 1
                        else
                            lineLen = wl
                        end
                    elseif lineLen + 1 + wl <= charsPerLine then
                        lineLen = lineLen + 1 + wl
                    else
                        linesForPara = linesForPara + 1
                        if wl > charsPerLine then
                            linesForPara = linesForPara + math.floor((wl - 1) / charsPerLine)
                            lineLen = ((wl - 1) % charsPerLine) + 1
                        else
                            lineLen = wl
                        end
                    end
                end
                if iconCount > 0 and lineLen == 0 then
                    linesForPara = math.max(1, math.ceil((iconCount * 3) / charsPerLine))
                end
                totalLines = totalLines + linesForPara
            end
        end
        return math.max(40, totalLines * (lineHeight or 16))
    end

    function DeepAnalysis.layoutDeCard(cardW)
        local de = state.deCard
        if not de then return 0 end
        local innerW = math.max(240, cardW - 24)
        local compactDe = (innerW < 520)
        local statUsed = state.deStatUsed or 0
        local lblW = compactDe and 124 or math.max(96, math.min(148, math.floor(innerW * 0.40)))
        local valW = math.max(100, innerW - lblW - 8)
        for i = 1, statUsed do
            local sr = de.statRows and de.statRows[i]
            if sr then
                sr:ClearAllPoints()
                sr:SetPoint("TOPLEFT", de, "TOPLEFT", 12, -28 - (i - 1) * 19)
                sr:SetSize(innerW, 19)
                sr.lblFs:ClearAllPoints(); sr.lblFs:SetPoint("LEFT", sr, "LEFT", 0, 0); sr.lblFs:SetSize(lblW, 16)
                sr.valFs:ClearAllPoints(); sr.valFs:SetPoint("RIGHT", sr, "RIGHT", 0, 0); sr.valFs:SetSize(valW, 16)
                if sr._fullVal ~= nil then
                    sr.valFs:SetText((compactDe and sr._compactVal) or sr._fullVal)
                end
            end
        end

        local divY = (statUsed > 0) and (-28 - statUsed * 19 - 5) or -32
        if de.div then
            de.div:ClearAllPoints()
            de.div:SetPoint("TOPLEFT", de, "TOPLEFT", 12, divY)
            de.div:SetPoint("TOPRIGHT", de, "TOPRIGHT", -12, divY)
        end

        local deUsed = state.deOutcomeUsed or 0
        local matTopY = divY - 8
        de.matHdrFs:ClearAllPoints()
        de.matHdrFs:SetPoint("TOPLEFT", de, "TOPLEFT", 12, matTopY)
        de.matHdrFs:SetSize(innerW, 13)

        local rowsTopY = matTopY - 18
        local gap = compactDe and 6 or 8
        local evW = compactDe and 84 or 104
        local unitW = compactDe and 70 or 96
        local chanceW = compactDe and 96 or 132
        local nameW = math.max(92, innerW - 24 - evW - unitW - chanceW - gap * 3 - 4)
        for i = 1, deUsed do
            local dr = state.deOutcomeRows[i]
            if dr then
                dr:ClearAllPoints()
                dr:SetPoint("TOPLEFT", de, "TOPLEFT", 12, rowsTopY - (i - 1) * 24)
                dr:SetSize(innerW, 24)
                dr.nameFs:ClearAllPoints(); dr.nameFs:SetPoint("LEFT", 24, 0); dr.nameFs:SetWidth(nameW)
                dr.evFs:ClearAllPoints(); dr.evFs:SetPoint("RIGHT", dr, "RIGHT", -2, 0); dr.evFs:SetWidth(evW)
                dr.unitFs:ClearAllPoints(); dr.unitFs:SetPoint("RIGHT", dr.evFs, "LEFT", -gap, 0); dr.unitFs:SetWidth(unitW)
                dr.chanceFs:ClearAllPoints(); dr.chanceFs:SetPoint("RIGHT", dr.unitFs, "LEFT", -gap, 0); dr.chanceFs:SetWidth(chanceW)
            end
        end
        if deUsed == 0 and de.matEmptyFs then
            de.matEmptyFs:ClearAllPoints()
            de.matEmptyFs:SetPoint("TOPLEFT", de, "TOPLEFT", 12, rowsTopY - 2)
            de.matEmptyFs:SetSize(innerW, 20)
        end

        return math.abs(rowsTopY) + math.max(1, deUsed) * 24 + 10
    end

    function DeepAnalysis.layoutGphCard(cardW)
        local gph = state.gphCard
        if not gph then return 0 end
        local innerW = math.max(300, cardW - 24)
        local compactGph = (innerW < 620)
        local colGap = compactGph and 6 or 8
        local gphW = compactGph and 96 or 126
        local profW = compactGph and 78 or 114
        local qtyW = compactGph and 48 or 78
        local cphW = compactGph and 50 or 84
        local cycW = compactGph and 62 or 96
        local routeW = math.max(82, innerW - gphW - profW - qtyW - cphW - cycW - colGap * 5 - 4)
        local xGph = 0
        local xProf = gphW + colGap
        local xQty = xProf + profW + colGap
        local xCph = xQty + qtyW + colGap
        local xCyc = xCph + cphW + colGap

        local hdrLabels = compactGph
            and { "ROUTE", "CYCLE", "C/HR", "QTY/HR", "PROFIT", "PROFIT/HR" }
            or  { "ROUTE", "CYCLE TIME", "CRAFTS / HR", "QTY / HR", "PROFIT / CRAFT", "PROFIT / HR" }
        local hdrs = gph.colHeaders or {}
        if hdrs[1] then hdrs[1]:SetText(hdrLabels[1]); hdrs[1]:ClearAllPoints(); hdrs[1]:SetPoint("TOPLEFT", gph, "TOPLEFT", 14, -56); hdrs[1]:SetSize(routeW, 13) end
        if hdrs[2] then hdrs[2]:SetText(hdrLabels[2]); hdrs[2]:ClearAllPoints(); hdrs[2]:SetPoint("TOPRIGHT", gph, "TOPRIGHT", -(14 + xCyc), -56); hdrs[2]:SetSize(cycW, 13) end
        if hdrs[3] then hdrs[3]:SetText(hdrLabels[3]); hdrs[3]:ClearAllPoints(); hdrs[3]:SetPoint("TOPRIGHT", gph, "TOPRIGHT", -(14 + xCph), -56); hdrs[3]:SetSize(cphW, 13) end
        if hdrs[4] then hdrs[4]:SetText(hdrLabels[4]); hdrs[4]:ClearAllPoints(); hdrs[4]:SetPoint("TOPRIGHT", gph, "TOPRIGHT", -(14 + xQty), -56); hdrs[4]:SetSize(qtyW, 13) end
        if hdrs[5] then hdrs[5]:SetText(hdrLabels[5]); hdrs[5]:ClearAllPoints(); hdrs[5]:SetPoint("TOPRIGHT", gph, "TOPRIGHT", -(14 + xProf), -56); hdrs[5]:SetSize(profW, 13) end
        if hdrs[6] then hdrs[6]:SetText(hdrLabels[6]); hdrs[6]:ClearAllPoints(); hdrs[6]:SetPoint("TOPRIGHT", gph, "TOPRIGHT", -(14 + xGph), -56); hdrs[6]:SetSize(gphW, 13) end

        local used = state.gphUsedCount or 0
        local rowY0 = -74
        for i = 1, used do
            local gr = gph.rows and gph.rows[i]
            if gr then
                gr:ClearAllPoints()
                gr:SetPoint("TOPLEFT", gph, "TOPLEFT", 12, rowY0 - (i - 1) * 24)
                gr:SetSize(innerW, 24)
                if gr.routeFs then
                    local dispLbl = compactGph and (gr._shortLabel or gr._fullLabel) or gr._fullLabel
                    if dispLbl then gr.routeFs:SetText(dispLbl) end
                    gr.routeFs:ClearAllPoints(); gr.routeFs:SetPoint("LEFT", gr, "LEFT", 2, 0); gr.routeFs:SetWidth(routeW)
                end
                gr.gphFs:ClearAllPoints(); gr.gphFs:SetPoint("RIGHT", gr, "RIGHT", -(2 + xGph), 0); gr.gphFs:SetWidth(gphW)
                gr.profitFs:ClearAllPoints(); gr.profitFs:SetPoint("RIGHT", gr, "RIGHT", -(2 + xProf), 0); gr.profitFs:SetWidth(profW)
                gr.qtyFs:ClearAllPoints(); gr.qtyFs:SetPoint("RIGHT", gr, "RIGHT", -(2 + xQty), 0); gr.qtyFs:SetWidth(qtyW)
                gr.craftsFs:ClearAllPoints(); gr.craftsFs:SetPoint("RIGHT", gr, "RIGHT", -(2 + xCph), 0); gr.craftsFs:SetWidth(cphW)
                gr.cycleFs:ClearAllPoints(); gr.cycleFs:SetPoint("RIGHT", gr, "RIGHT", -(2 + xCyc), 0); gr.cycleFs:SetWidth(cycW)
            end
        end

        return math.abs(rowY0) + math.max(1, used) * 24 + 12
    end

    function DeepAnalysis.Layout(width, height, skipDrawerRedraw)
        local mainW, mainH = resolveViewportSize(width, height)
        state.viewportW, state.viewportH = mainW, mainH
        if not state.built or not state.root then return end
        local a = app()
        if a and a._openingDeepAnalysis then return end

        local W = math.max(480, math.floor(mainW - 18))
        state.scrollChild:SetWidth(W)

        local hdr = state.header
        if hdr then
            local compactHdr = (W < 1080)
            local narrowHdr = (W < 720)
            local wrapSearch = (state.target ~= nil) and (W < 620)
            state._hdrSearchWrapped = wrapSearch
            hdr:SetHeight(wrapSearch and 86 or 54)
            if hdr.wowheadBtn then
                hdr.wowheadBtn:SetText(compactHdr and "WH" or "Wowhead")
                hdr.wowheadBtn:SetWidth(compactHdr and 46 or 86)
            end
            if hdr.searchBtn then
                hdr.searchBtn:SetText(compactHdr and "AH" or "Search AH")
                hdr.searchBtn:SetWidth(compactHdr and 54 or 92)
            end
            if hdr.addBtn then
                local fullLbl = hdr.addBtn._fullLabel or "+ Add to Cart"
                local shortLbl = hdr.addBtn._compactLabel or "+ Cart"
                if narrowHdr then
                    hdr.addBtn:SetText(shortLbl)
                    hdr.addBtn:SetWidth(math.max(62, math.min(84, #shortLbl * 7 + 16)))
                else
                    hdr.addBtn:SetText(fullLbl)
                    hdr.addBtn:SetWidth(118)
                end
            end
            if hdr.returnBtn then
                local maxRetW = narrowHdr and 112 or (compactHdr and 140 or 196)
                local curW = tonumber(hdr.returnBtn._fullWidth) or (hdr.returnBtn.GetWidth and tonumber(hdr.returnBtn:GetWidth())) or 136
                hdr.returnBtn:SetWidth(math.max(88, math.min(maxRetW, curW)))
            end
            if hdr.itemSearchWrap then
                if wrapSearch then
                    hdr.itemSearchWrap:SetWidth(math.max(180, W - 20))
                else
                    local swW = (state.target == nil) and math.min(320, math.max(180, math.floor(W * 0.34)))
                        or (narrowHdr and 104 or (compactHdr and 154 or 210))
                    hdr.itemSearchWrap:SetWidth(swW)
                end
            end
            anchorHeaderRightChain(state.target ~= nil, wrapSearch)
            if hdr.itemSearchDrop then
                hdr.itemSearchDrop:SetWidth(math.min(360, math.max(220, W - 20)))
            end
            syncBodyTopOffset()
        end

        if state.emptyCard and state.emptyCard.pickBtns then
            local cols = (W >= 620) and 2 or 1
            local gapX, gapY = 12, 10
            local innerW = math.max(220, W - 48)
            local btnW = math.floor((innerW - gapX * (cols - 1)) / cols)
            for i, pb in ipairs(state.emptyCard.pickBtns) do
                local col = (i - 1) % cols
                local rowIdx = math.floor((i - 1) / cols)
                pb:ClearAllPoints()
                pb:SetSize(btnW, 42)
                pb:SetPoint("TOPLEFT", state.emptyCard, "TOPLEFT", 24 + col * (btnW + gapX), -(106 + rowIdx * (42 + gapY)))
            end
        end

        -- Row 1: 5 KPI Cards
        local kpiGap = 8
        local kpiW = math.floor((W - kpiGap * 4) / 5)
        for i = 1, 5 do
            local card = state.kpiCards[i]
            local x = (i - 1) * (kpiW + kpiGap)
            local cw = (i == 5) and (W - x) or kpiW
            card:ClearAllPoints()
            card:SetPoint("TOPLEFT", state.scrollChild, "TOPLEFT", x, 0)
            card:SetSize(cw, 68)
        end

        -- Row 1.5: Dual Side-by-Side 24h & 7d Charts Strip (or 44px Baseline Fallback)
        local nextY = -78
        if state.chartsRow and state.chartsRow.frame then
            local cf = state.chartsRow.frame
            local c24 = state.chart24h
            local c7 = state.chart7d
            local bc = state.baselineCard
            local chartsRowH = 0
            if state.chartsCollapsed then
                chartsRowH = 44
                if c24 then c24:Hide() end
                if c7 then c7:Hide() end
                if bc then
                    bc:ClearAllPoints()
                    bc:SetPoint("TOPLEFT", cf, "TOPLEFT", 0, 0)
                    bc:SetSize(W, 44)
                    bc.titleFs:ClearAllPoints()
                    bc.titleFs:SetPoint("TOPLEFT", bc, "TOPLEFT", 12, -6)
                    bc.titleFs:SetSize(120, 12)
                    bc.stripFs:ClearAllPoints()
                    bc.stripFs:SetPoint("BOTTOMLEFT", bc, "BOTTOMLEFT", 12, 7)
                    if W >= 740 then
                        local hintW = math.min(310, math.floor(W * 0.42))
                        bc.hintFs:ClearAllPoints()
                        bc.hintFs:SetPoint("RIGHT", bc, "RIGHT", -12, 0)
                        bc.hintFs:SetSize(hintW, 16)
                        bc.hintFs:Show()
                        bc.stripFs:SetSize(math.max(180, W - hintW - 36), 16)
                    else
                        bc.hintFs:ClearAllPoints()
                        bc.hintFs:SetPoint("TOPRIGHT", bc, "TOPRIGHT", -12, -6)
                        bc.hintFs:SetSize(math.max(160, W - 144), 12)
                        bc.hintFs:Show()
                        bc.stripFs:SetSize(math.max(200, W - 24), 16)
                    end
                    bc:Show()
                end
            else
                if bc then bc:Hide() end
                local sideBySide, chartGap, rowH, w24, w7 = computeChartStripGeometry(W)
                chartsRowH = rowH
                if c24 then
                    local skipC24 = skipDrawerRedraw and (c24.GetWidth and math.abs((tonumber(c24:GetWidth()) or 0) - w24) < 1)
                    c24:ClearAllPoints()
                    c24:SetPoint("TOPLEFT", cf, "TOPLEFT", 0, 0)
                    c24:Show()
                    c24:Layout(w24, 152, skipC24)
                end
                if c7 then
                    local skipC7 = skipDrawerRedraw and (c7.GetWidth and math.abs((tonumber(c7:GetWidth()) or 0) - w7) < 1)
                    c7:ClearAllPoints()
                    if sideBySide then
                        c7:SetPoint("TOPLEFT", cf, "TOPLEFT", w24 + chartGap, 0)
                    else
                        c7:SetPoint("TOPLEFT", cf, "TOPLEFT", 0, -162)
                    end
                    c7:Show()
                    c7:Layout(w7, 152, skipC7)
                end
            end
            cf:ClearAllPoints()
            cf:SetPoint("TOPLEFT", state.scrollChild, "TOPLEFT", 0, nextY)
            cf:SetSize(W, chartsRowH)
            cf:Show()
            nextY = nextY - chartsRowH - 10
        end

        -- Row 2 (optional, above Timing Drawer so Proposal A shows above the fold): Vendor Yield & Material Buy Caps Card
        local vc = state.vcCard
        if vc and vc.IsShown and vc:IsShown() then
            local twoColVC = (W >= 820)
            local innerW = W - 24
            local capW = twoColVC and math.floor((innerW - 18) * 0.58) or innerW
            local histW = twoColVC and (innerW - 18 - capW) or innerW
            local capRowsH = math.max(1, state.vcCapUsed or 0) * 24 + 22
            local histH = 92
            local bodyTopY = -58

            vc.capHdrFs:ClearAllPoints()
            vc.capHdrFs:SetPoint("TOPLEFT", vc, "TOPLEFT", 12, bodyTopY)
            vc.capHdrFs:SetSize(capW, 13)

            local capTopY = bodyTopY - 18
            local capUsed = state.vcCapUsed or 0
            for i = 1, capUsed do
                local cr = state.vcCapRows[i]
                if cr then
                    cr:ClearAllPoints()
                    cr:SetPoint("TOPLEFT", vc, "TOPLEFT", 12, capTopY - (i - 1) * 24)
                    cr:SetSize(capW, 24)
                    cr.nameFs:ClearAllPoints(); cr.nameFs:SetPoint("LEFT", 24, 0); cr.nameFs:SetWidth(math.max(96, capW - 306))
                    cr.statusFs:ClearAllPoints(); cr.statusFs:SetPoint("RIGHT", cr, "RIGHT", -2, 0); cr.statusFs:SetWidth(40)
                    cr.capFs:ClearAllPoints(); cr.capFs:SetPoint("RIGHT", cr.statusFs, "LEFT", -6, 0); cr.capFs:SetWidth(234)
                end
            end
            if capUsed == 0 and vc.capEmptyFs then
                vc.capEmptyFs:ClearAllPoints()
                vc.capEmptyFs:SetPoint("TOPLEFT", vc, "TOPLEFT", 12, capTopY - 2)
                vc.capEmptyFs:SetSize(capW, 20)
            end

            local histX = twoColVC and (12 + capW + 18) or 12
            local histTopY = twoColVC and bodyTopY or (bodyTopY - capRowsH - 12)
            if vc.vDiv then
                if twoColVC then
                    vc.vDiv:ClearAllPoints()
                    vc.vDiv:SetPoint("TOPLEFT", vc, "TOPLEFT", 12 + capW + 9, bodyTopY + 2)
                    vc.vDiv:SetSize(1, math.max(capRowsH, histH) - 4)
                    vc.vDiv:Show()
                else
                    vc.vDiv:Hide()
                end
            end
            vc.histHdrFs:ClearAllPoints()
            vc.histHdrFs:SetPoint("TOPLEFT", vc, "TOPLEFT", histX, histTopY)
            vc.histHdrFs:SetWidth(math.floor(histW * 0.48))
            vc.histHdrFs:SetHeight(13)
            vc.histMetaFs:ClearAllPoints()
            vc.histMetaFs:SetPoint("TOPRIGHT", vc, "TOPLEFT", histX + histW, histTopY)
            vc.histMetaFs:SetWidth(math.ceil(histW * 0.52))
            vc.histMetaFs:SetHeight(13)

            local barsTopY = histTopY - 18
            local nBars = #(state.vcHistBuckets or {})
            local maxCnt = math.max(1, tonumber(state.vcHistMaxCount) or 1)
            if nBars > 0 then
                vc.histEmptyFs:Hide()
                local gap = math.max(4, math.min(10, math.floor(histW / (nBars * 6))))
                local barW = math.max(18, math.floor((histW - gap * (nBars - 1)) / nBars))
                for i = 1, 12 do
                    local b = vc.histBars[i]
                    local spec = (i <= nBars) and state.vcHistBuckets[i] or nil
                    if b and spec then
                        local bx = histX + (i - 1) * (barW + gap)
                        local barH = (spec.count > 0) and math.max(6, math.floor((spec.count / maxCnt) * 44 + 0.5)) or 3
                        b:ClearAllPoints()
                        b:SetPoint("TOPLEFT", vc, "TOPLEFT", bx, barsTopY)
                        b:SetSize(barW, 72)
                        b.barTex:ClearAllPoints()
                        b.barTex:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 2, 14)
                        b.barTex:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -2, 14)
                        b.barTex:SetHeight(barH)
                        b.countFs:ClearAllPoints()
                        b.countFs:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 15 + barH)
                        b.countFs:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 15 + barH)
                        b.countFs:SetHeight(12)
                        b:Show()
                    elseif b then
                        b:Hide()
                    end
                end
            else
                for i = 1, 12 do
                    if vc.histBars[i] then vc.histBars[i]:Hide() end
                end
                vc.histEmptyFs:ClearAllPoints()
                vc.histEmptyFs:SetPoint("TOPLEFT", vc, "TOPLEFT", histX, barsTopY - 10)
                vc.histEmptyFs:SetSize(histW, 44)
                vc.histEmptyFs:Show()
            end

            local bodyH = twoColVC and math.max(capRowsH, histH) or (capRowsH + 12 + histH)
            local vcH = math.abs(bodyTopY) + bodyH + 12
            state.sectionAnchorY.vc = math.abs(nextY)
            vc:ClearAllPoints()
            vc:SetPoint("TOPLEFT", state.scrollChild, "TOPLEFT", 0, nextY)
            vc:SetSize(W, vcH)
            nextY = nextY - vcH - 10
        end

        local de = state.deCard
        local gph = state.gphCard
        local deShown = (de and de.IsShown and de:IsShown()) and true or false
        local gphShown = (gph and gph.IsShown and gph:IsShown()) and true or false
        if deShown and gphShown and W >= 960 then
            local pairGap = 10
            local deW = math.floor((W - pairGap) * 0.46)
            local gphW = W - pairGap - deW
            local deH = DeepAnalysis.layoutDeCard(deW)
            local gphH = DeepAnalysis.layoutGphCard(gphW)
            local pairH = math.max(deH, gphH)
            state.sectionAnchorY.de = math.abs(nextY)
            state.sectionAnchorY.gph = math.abs(nextY)
            de:ClearAllPoints()
            de:SetPoint("TOPLEFT", state.scrollChild, "TOPLEFT", 0, nextY)
            de:SetSize(deW, pairH)
            gph:ClearAllPoints()
            gph:SetPoint("TOPLEFT", state.scrollChild, "TOPLEFT", deW + pairGap, nextY)
            gph:SetSize(gphW, pairH)
            nextY = nextY - pairH - 10
        else
            if deShown then
                local deH = DeepAnalysis.layoutDeCard(W)
                state.sectionAnchorY.de = math.abs(nextY)
                de:ClearAllPoints()
                de:SetPoint("TOPLEFT", state.scrollChild, "TOPLEFT", 0, nextY)
                de:SetSize(W, deH)
                nextY = nextY - deH - 10
            end
            if gphShown then
                local gphH = DeepAnalysis.layoutGphCard(W)
                state.sectionAnchorY.gph = math.abs(nextY)
                gph:ClearAllPoints()
                gph:SetPoint("TOPLEFT", state.scrollChild, "TOPLEFT", 0, nextY)
                gph:SetSize(W, gphH)
                nextY = nextY - gphH - 10
            end
        end

        -- Row 2.5 / Row 2: Concept B Timing Drawer (hidden in standalone Live AH mode)
        local showTiming = hasSnapshotUI()
        local row3Y = nextY
        if showTiming and state.timingDrawer then
            local drawerH = 415
            local df = state.timingDrawer.frame or state.timingDrawer
            if df and df.Show then df:Show() end
            if df and df.ClearAllPoints and df.SetPoint then
                df:ClearAllPoints()
                df:SetPoint("TOPLEFT", state.scrollChild, "TOPLEFT", 0, nextY)
            end
            if state.timingDrawer.Layout then
                state.timingDrawer:Layout(W, drawerH, skipDrawerRedraw)
            elseif df and df.SetSize then
                df:SetSize(W, drawerH)
            end
            row3Y = nextY - drawerH - 10
        else
            if state.timingDrawer then
                local df = state.timingDrawer.frame or state.timingDrawer
                if df and df.Hide then df:Hide() end
            end
        end

        -- Row 3: 2-Column at W >= 960, stacked below
        local twoCol = (W >= 960)
        local colGap = 10
        local leftW = twoCol and math.floor((W - colGap) * 0.56) or W
        local rightW = twoCol and (W - colGap - leftW) or W

        -- Left Card internal layout
        local left = state.leftCard
        local rw = leftW - 24
        if left.econBarCard then
            local ec = left.econBarCard
            ec:ClearAllPoints()
            ec:SetPoint("TOPLEFT", left, "TOPLEFT", 12, -32)
            ec:SetSize(rw, 42)
            local innerW = math.max(180, rw - 20)
            if ec.craftFrame and ec.craftFrame:IsShown() then
                local lblW = 72
                local valW = math.min(148, math.max(96, math.floor(innerW * 0.34)))
                local barW = math.max(40, innerW - lblW - valW - 16)
                for i, slot in ipairs(ec.craftBars or {}) do
                    slot:ClearAllPoints()
                    slot:SetPoint("TOPLEFT", ec, "TOPLEFT", 10, -2 - (i - 1) * 13)
                    slot:SetSize(innerW, 12)
                    slot.lblFs:ClearAllPoints()
                    slot.lblFs:SetPoint("LEFT", slot, "LEFT", 0, 0)
                    slot.lblFs:SetSize(lblW, 12)
                    slot.valFs:ClearAllPoints()
                    slot.valFs:SetPoint("RIGHT", slot, "RIGHT", 0, 0)
                    slot.valFs:SetSize(valW, 12)
                    slot.trackTex:ClearAllPoints()
                    slot.trackTex:SetPoint("LEFT", slot, "LEFT", lblW + 8, 0)
                    slot.trackTex:SetSize(barW, 5)
                    local ratio = math.max(0, math.min(1, tonumber(slot._ratio) or 0))
                    slot.fillTex:ClearAllPoints()
                    slot.fillTex:SetPoint("LEFT", slot.trackTex, "LEFT", 0, 0)
                    if ratio > 0 then
                        slot.fillTex:SetSize(math.max(3, math.floor(barW * ratio + 0.5)), 5)
                        slot.fillTex:Show()
                    else
                        slot.fillTex:Hide()
                    end
                end
            elseif ec.rangeFrame and ec.rangeFrame:IsShown() then
                local thirdW = math.floor(innerW / 3)
                for i, rlbl in ipairs(ec.rangeLabels or {}) do
                    rlbl:ClearAllPoints()
                    rlbl:SetPoint("TOPLEFT", ec, "TOPLEFT", 10 + (i - 1) * thirdW, -5)
                    rlbl:SetSize(i == 3 and (innerW - 2 * thirdW) or thirdW, 13)
                end
                ec.rangeTrack:ClearAllPoints()
                ec.rangeTrack:SetPoint("TOPLEFT", ec, "TOPLEFT", 10, -27)
                ec.rangeTrack:SetSize(innerW, 5)
                DeepAnalysis._layoutEconRangeMarkers(ec, innerW)
            end
        end

        local ovY = -78
        for i = 1, 6 do
            local r = left.overviewRows[i]
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", left, "TOPLEFT", 12, ovY - (i - 1) * 19)
            r:SetSize(rw, 19)
            r.labelFs:ClearAllPoints(); r.labelFs:SetPoint("LEFT", 2, 0); r.labelFs:SetWidth(math.max(96, rw - 270))
            r.qtyFs:ClearAllPoints(); r.qtyFs:SetPoint("RIGHT", r, "RIGHT", -212, 0); r.qtyFs:SetWidth(52)
            r.valueFs:ClearAllPoints(); r.valueFs:SetPoint("RIGHT", r, "RIGHT", -104, 0); r.valueFs:SetWidth(104)
            r.deltaFs:ClearAllPoints(); r.deltaFs:SetPoint("RIGHT", r, "RIGHT", -44, 0); r.deltaFs:SetWidth(56)
            r.covFs:ClearAllPoints(); r.covFs:SetPoint("RIGHT", r, "RIGHT", -2, 0); r.covFs:SetWidth(40)
        end

        local divY = ovY - 6 * 19 - 5
        left.divider:ClearAllPoints()
        left.divider:SetPoint("TOPLEFT", left, "TOPLEFT", 12, divY)
        left.divider:SetPoint("TOPRIGHT", left, "TOPRIGHT", -12, divY)

        local reagTitleY = divY - 8
        left.reagTitle:ClearAllPoints()
        left.reagTitle:SetPoint("TOPLEFT", left, "TOPLEFT", 12, reagTitleY)
        left.reagTitle:SetPoint("TOPRIGHT", left, "TOPRIGHT", -12, reagTitleY)
        state.sectionAnchorY.crafting = math.abs(row3Y) + math.abs(reagTitleY)

        local hdrY = reagTitleY - 14
        local compactLeft = (leftW < 520)
        local colDefs = compactLeft and {
            { x = 26,   w = math.max(76, rw - 314) },
            { r = -258, w = 28 },
            { r = -196, w = 58 },
            { r = -114, w = 78 },
            { r = -54,  w = 56 },
            { r = -2,   w = 48 },
        } or {
            { x = 28, w = math.max(96, rw - 392) },
            { r = -324, w = 34 },
            { r = -244, w = 74 },
            { r = -134, w = 104 },
            { r = -62, w = 66 },
            { r = -2, w = 54 },
        }
        local used = state.reagentUsedCount or 0
        local craftBottomY
        if state.craftSectionActive ~= false then
            for i, fs in ipairs(left.colHeaders) do
                local cd = colDefs[i]
                fs:ClearAllPoints()
                if cd.x then
                    fs:SetPoint("TOPLEFT", left, "TOPLEFT", 12 + cd.x, hdrY)
                else
                    fs:SetPoint("TOPRIGHT", left, "TOPRIGHT", -12 + cd.r, hdrY)
                end
                fs:SetSize(cd.w, 13)
                fs:Show()
            end

            local rowsTopY = hdrY - 18
            for i = 1, used do
                local row = state.reagentRows[i]
                if row then
                    row:ClearAllPoints()
                    row:SetPoint("TOPLEFT", left, "TOPLEFT", 12, rowsTopY - (i - 1) * 26)
                    row:SetSize(rw, 26)
                    row.nameFs:ClearAllPoints()
                    if row._hasShareBar and row._shareRatio then
                        row.nameFs:SetPoint("LEFT", 28, 3)
                        row.nameFs:SetWidth(colDefs[1].w)
                        local trackW = math.max(32, colDefs[1].w - 6)
                        row.shareTrack:ClearAllPoints()
                        row.shareTrack:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 28, 3)
                        row.shareTrack:SetSize(trackW, 3)
                        row.shareTrack:Show()
                        row.shareFill:ClearAllPoints()
                        row.shareFill:SetPoint("LEFT", row.shareTrack, "LEFT", 0, 0)
                        row.shareFill:SetSize(math.max(3, math.floor(trackW * row._shareRatio + 0.5)), 3)
                        row.shareFill:Show()
                    else
                        row.nameFs:SetPoint("LEFT", 28, 0)
                        row.nameFs:SetWidth(colDefs[1].w)
                        if row.shareTrack then row.shareTrack:Hide() end
                        if row.shareFill then row.shareFill:Hide() end
                    end
                    row.qtyFs:ClearAllPoints(); row.qtyFs:SetPoint("RIGHT", row, "RIGHT", colDefs[2].r, 0); row.qtyFs:SetWidth(colDefs[2].w)
                    row.unitFs:ClearAllPoints(); row.unitFs:SetPoint("RIGHT", row, "RIGHT", colDefs[3].r, 0); row.unitFs:SetWidth(colDefs[3].w)
                    row.extFs:ClearAllPoints(); row.extFs:SetPoint("RIGHT", row, "RIGHT", colDefs[4].r, 0); row.extFs:SetWidth(colDefs[4].w)
                    row.tagFs:ClearAllPoints(); row.tagFs:SetPoint("RIGHT", row, "RIGHT", colDefs[5].r, 0); row.tagFs:SetWidth(colDefs[5].w)
                    row.stockFs:ClearAllPoints(); row.stockFs:SetPoint("RIGHT", row, "RIGHT", colDefs[6].r, 0); row.stockFs:SetWidth(colDefs[6].w)
                end
            end
            if used == 0 then
                left.reagEmptyFs:ClearAllPoints()
                left.reagEmptyFs:SetPoint("TOPLEFT", left, "TOPLEFT", 12, rowsTopY - 4)
                left.reagEmptyFs:SetSize(rw, 22)
            end
            craftBottomY = rowsTopY - math.max(1, used) * 26 - 10
        else
            for _, fs in ipairs(left.colHeaders) do fs:Hide() end
            left.reagEmptyFs:ClearAllPoints()
            left.reagEmptyFs:SetPoint("TOPLEFT", left, "TOPLEFT", 12, reagTitleY - 17)
            left.reagEmptyFs:SetSize(rw, 20)
            craftBottomY = reagTitleY - 42
        end

        if left.usedInDivider then
            left.usedInDivider:ClearAllPoints()
            left.usedInDivider:SetPoint("TOPLEFT", left, "TOPLEFT", 12, craftBottomY)
            left.usedInDivider:SetPoint("TOPRIGHT", left, "TOPRIGHT", -12, craftBottomY)
        end

        local usedInTitleY = craftBottomY - 10
        local showUsedInToggle = (left.usedInToggleBtn and left.usedInToggleBtn:IsShown()) and true or false
        if showUsedInToggle then
            left.usedInToggleBtn:ClearAllPoints()
            left.usedInToggleBtn:SetPoint("TOPRIGHT", left, "TOPRIGHT", -12, usedInTitleY + 4)
        end
        if left.usedInTitle then
            left.usedInTitle:ClearAllPoints()
            left.usedInTitle:SetPoint("TOPLEFT", left, "TOPLEFT", 12, usedInTitleY)
            if showUsedInToggle then
                left.usedInTitle:SetPoint("RIGHT", left.usedInToggleBtn, "LEFT", -8, 0)
            else
                left.usedInTitle:SetPoint("TOPRIGHT", left, "TOPRIGHT", -12, usedInTitleY)
            end
        end
        state.sectionAnchorY.used_in = math.abs(row3Y) + math.abs(usedInTitleY)

        local uUsed = state.usedInShownCount or 0
        local usedInBottomY
        local showPager = (uUsed > 0 and state.usedInExpanded == true and (state.usedInTotalPages or 1) > 1)
        if uUsed > 0 then
            local uHdrY = usedInTitleY - 16
            for i, fs in ipairs(left.usedInColHeaders or {}) do
                local cd = colDefs[i]
                fs:ClearAllPoints()
                if cd.x then
                    fs:SetPoint("TOPLEFT", left, "TOPLEFT", 12 + cd.x, uHdrY)
                else
                    fs:SetPoint("TOPRIGHT", left, "TOPRIGHT", -12 + cd.r, uHdrY)
                end
                fs:SetSize(cd.w, 13)
                fs:Show()
            end
            local uRowsTopY = uHdrY - 18
            for i = 1, uUsed do
                local row = state.usedInRows[i]
                if row then
                    row:ClearAllPoints()
                    row:SetPoint("TOPLEFT", left, "TOPLEFT", 12, uRowsTopY - (i - 1) * 26)
                    row:SetSize(rw, 26)
                    row.nameFs:ClearAllPoints()
                    row.nameFs:SetPoint("LEFT", 28, 0)
                    row.nameFs:SetWidth(colDefs[1].w)
                    row.qtyFs:ClearAllPoints(); row.qtyFs:SetPoint("RIGHT", row, "RIGHT", colDefs[2].r, 0); row.qtyFs:SetWidth(colDefs[2].w)
                    row.unitFs:ClearAllPoints(); row.unitFs:SetPoint("RIGHT", row, "RIGHT", colDefs[3].r, 0); row.unitFs:SetWidth(colDefs[3].w)
                    row.extFs:ClearAllPoints(); row.extFs:SetPoint("RIGHT", row, "RIGHT", colDefs[4].r, 0); row.extFs:SetWidth(colDefs[4].w)
                    row.tagFs:ClearAllPoints(); row.tagFs:SetPoint("RIGHT", row, "RIGHT", colDefs[5].r, 0); row.tagFs:SetWidth(colDefs[5].w)
                    row.stockFs:ClearAllPoints(); row.stockFs:SetPoint("RIGHT", row, "RIGHT", colDefs[6].r, 0); row.stockFs:SetWidth(colDefs[6].w)
                end
            end
            usedInBottomY = uRowsTopY - uUsed * 26 - 12
            if showPager and left.usedInPrevBtn and left.usedInNextBtn and left.usedInPageFs then
                local pagerY = uRowsTopY - uUsed * 26 - 6
                left.usedInPrevBtn:ClearAllPoints()
                left.usedInPrevBtn:SetPoint("TOPLEFT", left, "TOPLEFT", 12, pagerY)
                left.usedInPrevBtn:SetSize(64, 18)
                left.usedInNextBtn:ClearAllPoints()
                left.usedInNextBtn:SetPoint("TOPRIGHT", left, "TOPRIGHT", -12, pagerY)
                left.usedInNextBtn:SetSize(64, 18)
                left.usedInPageFs:ClearAllPoints()
                left.usedInPageFs:SetPoint("LEFT", left.usedInPrevBtn, "RIGHT", 8, 0)
                left.usedInPageFs:SetPoint("RIGHT", left.usedInNextBtn, "LEFT", -8, 0)
                left.usedInPageFs:SetHeight(18)
                usedInBottomY = pagerY - 24
            end
        else
            for _, fs in ipairs(left.usedInColHeaders or {}) do fs:Hide() end
            if left.usedInPrevBtn then left.usedInPrevBtn:Hide() end
            if left.usedInNextBtn then left.usedInNextBtn:Hide() end
            if left.usedInPageFs then left.usedInPageFs:Hide() end
            if left.usedInEmptyFs then
                left.usedInEmptyFs:ClearAllPoints()
                left.usedInEmptyFs:SetPoint("TOPLEFT", left, "TOPLEFT", 12, usedInTitleY - 17)
                left.usedInEmptyFs:SetSize(rw, 20)
            end
            usedInBottomY = usedInTitleY - 42
        end

        local leftH = math.max(340, math.abs(usedInBottomY) + 8)
        left:ClearAllPoints()
        left:SetPoint("TOPLEFT", state.scrollChild, "TOPLEFT", 0, row3Y)
        left:SetSize(leftW, leftH)

        -- Right Column: 3 Stacked Visual Cards
        local rightX = twoCol and (leftW + colGap) or 0
        local curY = twoCol and row3Y or (row3Y - leftH - colGap)
        local rightTotalH = 0
        local bodyW = math.max(180, rightW - 24)
        local cards = { state.compCard, state.ledgerCard, state.acqCard }
        for idx, card in ipairs(cards) do
            local visualH = 28
            if card == state.compCard and card.heatBar then
                card.heatBar:ClearAllPoints()
                card.heatBar:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -28)
                card.heatBar:SetSize(bodyW, 24)
                local tGap = 4
                local tW = math.floor((bodyW - tGap * 3) / 4)
                for i, tf in ipairs(card.heatTiers or {}) do
                    local tx = (i - 1) * (tW + tGap)
                    local w = (i == 4) and (bodyW - tx) or tW
                    tf:ClearAllPoints()
                    tf:SetPoint("TOPLEFT", card.heatBar, "TOPLEFT", tx, 0)
                    tf:SetSize(math.max(24, w), 22)
                end
                local hsfTop = 56
                if card.velocityGauge and card.velocityGauge:IsShown() then
                    local vg = card.velocityGauge
                    vg:ClearAllPoints()
                    vg:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -hsfTop)
                    vg:SetSize(bodyW, 24)
                    if vg.captionFs then
                        vg.captionFs:ClearAllPoints()
                        vg.captionFs:SetPoint("TOPLEFT", vg, "TOPLEFT", 0, 0)
                        vg.captionFs:SetSize(bodyW, 12)
                    end
                    if vg.bar then
                        vg.bar:ClearAllPoints()
                        vg.bar:SetPoint("TOPLEFT", vg, "TOPLEFT", 0, -14)
                        vg.bar:SetSize(bodyW, 8)
                        local nSeg = #(vg.segs or {})
                        for i, seg in ipairs(vg.segs or {}) do
                            local x0 = math.floor((i - 1) * bodyW / nSeg)
                            local x1 = math.floor(i * bodyW / nSeg)
                            seg:ClearAllPoints()
                            seg:SetPoint("TOPLEFT", vg.bar, "TOPLEFT", x0, 0)
                            seg:SetSize(math.max(1, x1 - x0), 8)
                        end
                        local frac = math.max(0.02, math.min(0.98, tonumber(vg._heatFrac) or 0.12))
                        local mx = math.max(0, math.min(bodyW - 4, math.floor(bodyW * frac - 2 + 0.5)))
                        if vg.markerHalo then
                            vg.markerHalo:ClearAllPoints()
                            vg.markerHalo:SetPoint("TOPLEFT", vg.bar, "TOPLEFT", math.max(0, mx - 1), 3)
                            vg.markerHalo:SetSize(6, 14)
                        end
                        if vg.marker then
                            vg.marker:ClearAllPoints()
                            vg.marker:SetPoint("TOPLEFT", vg.bar, "TOPLEFT", mx, 2)
                            vg.marker:SetSize(4, 12)
                        end
                    end
                    hsfTop = hsfTop + 28
                end
                if card.heatStripFrame then
                    local hsf = card.heatStripFrame
                    local isSnap = (hsf._mode == "snapshot")
                    local hsfH = isSnap and 36 or 26
                    hsf:ClearAllPoints()
                    hsf:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -hsfTop)
                    hsf:SetSize(bodyW, hsfH)
                    if hsf.captionFs then
                        hsf.captionFs:ClearAllPoints()
                        hsf.captionFs:SetPoint("TOPLEFT", hsf, "TOPLEFT", 0, 0)
                        hsf.captionFs:SetSize(bodyW, 12)
                    end
                    if hsf.strip24h and hsf.strip24h.frame then
                        hsf.strip24h.frame:ClearAllPoints()
                        hsf.strip24h.frame:SetPoint("TOPLEFT", hsf, "TOPLEFT", 0, -14)
                        hsf.strip24h:Layout(bodyW)
                    end
                    if hsf.stripTicks then
                        local tickFracs = { 0.5 / 24, 6.5 / 24, 12.5 / 24, 18.5 / 24, 23.5 / 24 }
                        for i, tk in ipairs(hsf.stripTicks) do
                            if isSnap then
                                tk:ClearAllPoints()
                                if i == 1 then
                                    tk:SetPoint("TOPLEFT", hsf, "TOPLEFT", 0, -24)
                                elseif i == 5 then
                                    tk:SetPoint("TOPRIGHT", hsf, "TOPRIGHT", 0, -24)
                                else
                                    local tx = math.floor(bodyW * tickFracs[i] + 0.5)
                                    tk:SetPoint("TOP", hsf, "TOPLEFT", tx, -24)
                                end
                                tk:SetSize(22, 10)
                                tk:Show()
                            else
                                tk:Hide()
                            end
                        end
                    end
                    if hsf.spectrumBar then
                        hsf.spectrumBar:ClearAllPoints()
                        hsf.spectrumBar:SetPoint("TOPLEFT", hsf, "TOPLEFT", 0, -15)
                        hsf.spectrumBar:SetSize(bodyW, 8)
                        local nSeg = #(hsf.spectrumSegs or {})
                        for i, seg in ipairs(hsf.spectrumSegs or {}) do
                            local x0 = math.floor((i - 1) * bodyW / nSeg)
                            local x1 = math.floor(i * bodyW / nSeg)
                            seg:ClearAllPoints()
                            seg:SetPoint("TOPLEFT", hsf.spectrumBar, "TOPLEFT", x0, 0)
                            seg:SetSize(math.max(1, x1 - x0), 8)
                        end
                        local frac = math.max(0.02, math.min(0.98, tonumber(hsf._heatFrac) or 0.12))
                        local mx = math.max(0, math.min(bodyW - 4, math.floor(bodyW * frac - 2 + 0.5)))
                        if hsf.spectrumMarkerHalo then
                            hsf.spectrumMarkerHalo:ClearAllPoints()
                            hsf.spectrumMarkerHalo:SetPoint("TOPLEFT", hsf.spectrumBar, "TOPLEFT", math.max(0, mx - 1), 3)
                            hsf.spectrumMarkerHalo:SetSize(6, 14)
                        end
                        if hsf.spectrumMarker then
                            hsf.spectrumMarker:ClearAllPoints()
                            hsf.spectrumMarker:SetPoint("TOPLEFT", hsf.spectrumBar, "TOPLEFT", mx, 2)
                            hsf.spectrumMarker:SetSize(4, 12)
                        end
                    end
                    visualH = hsfTop + hsfH + 4
                else
                    visualH = hsfTop + 2
                end
            elseif card == state.ledgerCard then
                local yOff = 28
                if card._hasTrades and card.horizonFrame then
                    card.horizonFrame:ClearAllPoints()
                    card.horizonFrame:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -yOff)
                    card.horizonFrame:SetSize(bodyW, 56)
                    local cGap = 8
                    local cW = math.floor((bodyW - cGap * 2) / 3)
                    for i, cf in ipairs(card.horizonCols or {}) do
                        local cx = (i - 1) * (cW + cGap)
                        local w = (i == 3) and (bodyW - cx) or cW
                        cf:ClearAllPoints()
                        cf:SetPoint("TOPLEFT", card.horizonFrame, "TOPLEFT", cx, 0)
                        cf:SetSize(math.max(40, w), 56)
                        cf.valFs:ClearAllPoints()
                        cf.valFs:SetPoint("TOPLEFT", cf, "TOPLEFT", 0, 0)
                        cf.valFs:SetSize(math.max(40, w), 14)
                        cf.lblFs:ClearAllPoints()
                        cf.lblFs:SetPoint("BOTTOMLEFT", cf, "BOTTOMLEFT", 0, 0)
                        cf.lblFs:SetSize(math.max(40, w), 12)
                        cf.barTrack:ClearAllPoints()
                        cf.barTrack:SetPoint("BOTTOMLEFT", cf, "BOTTOMLEFT", 4, 15)
                        cf.barTrack:SetSize(math.max(24, w - 8), 18)
                        local ratio = math.max(0.10, math.min(1, tonumber(cf._ratio) or 0))
                        local fillH = math.max(3, math.floor(18 * ratio + 0.5))
                        cf.barFill:ClearAllPoints()
                        cf.barFill:SetPoint("BOTTOMLEFT", cf.barTrack, "BOTTOMLEFT", 0, 0)
                        cf.barFill:SetSize(math.max(24, w - 8), fillH)
                    end
                    yOff = yOff + 60
                    if card.saleRateRow and card.saleRateRow:IsShown() then
                        card.saleRateRow:ClearAllPoints()
                        card.saleRateRow:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -yOff)
                        card.saleRateRow:SetSize(bodyW, 24)
                        card.saleRateRow.lblFs:ClearAllPoints()
                        card.saleRateRow.lblFs:SetPoint("TOPLEFT", card.saleRateRow, "TOPLEFT", 0, 0)
                        card.saleRateRow.lblFs:SetSize(bodyW, 13)
                        if card.saleRateRow.bar and card.saleRateRow.bar.frame then
                            local bf = card.saleRateRow.bar.frame
                            bf:ClearAllPoints()
                            bf:SetPoint("TOPLEFT", card.saleRateRow, "TOPLEFT", 0, -16)
                            bf:SetSize(bodyW, 6)
                            card.saleRateRow.bar:SetValue(card.saleRateRow._frac or 0)
                        elseif card.saleRateRow.fallbackTrack then
                            card.saleRateRow.fallbackTrack:ClearAllPoints()
                            card.saleRateRow.fallbackTrack:SetPoint("TOPLEFT", card.saleRateRow, "TOPLEFT", 0, -16)
                            card.saleRateRow.fallbackTrack:SetSize(bodyW, 6)
                            local fw = math.max(2, math.floor(bodyW * (card.saleRateRow._frac or 0) + 0.5))
                            card.saleRateRow.fallbackFill:ClearAllPoints()
                            card.saleRateRow.fallbackFill:SetPoint("LEFT", card.saleRateRow.fallbackTrack, "LEFT", 0, 0)
                            card.saleRateRow.fallbackFill:SetSize(fw, 6)
                        end
                        yOff = yOff + 28
                    end
                elseif card.emptyTradesFs then
                    card.emptyTradesFs:ClearAllPoints()
                    card.emptyTradesFs:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -yOff)
                    card.emptyTradesFs:SetSize(bodyW, 16)
                    yOff = yOff + 20
                end
                if card.stockRow then
                    card.stockRow:ClearAllPoints()
                    card.stockRow:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -yOff)
                    card.stockRow:SetSize(bodyW, 22)
                    local sGap = 6
                    local sW = math.floor((bodyW - sGap * 3) / 4)
                    for i, ch in ipairs(card.stockChips or {}) do
                        local sx = (i - 1) * (sW + sGap)
                        local w = (i == 4) and (bodyW - sx) or sW
                        ch:ClearAllPoints()
                        ch:SetPoint("TOPLEFT", card.stockRow, "TOPLEFT", sx, 0)
                        ch:SetSize(math.max(36, w), 20)
                    end
                    yOff = yOff + 26
                end
                visualH = yOff + 2
            elseif card == state.acqCard and card.pillRow then
                local px, py, rowCount, shownPills = 0, 0, 1, 0
                for _, p in ipairs(card.pills or {}) do
                    if p and p.frame and p.frame:IsShown() then
                        shownPills = shownPills + 1
                        local pw = math.max(32, p.frame:GetWidth() or 60)
                        if px > 0 and (px + pw) > bodyW then
                            px = 0
                            py = py - 24
                            rowCount = rowCount + 1
                        end
                        p.frame:ClearAllPoints()
                        p.frame:SetPoint("TOPLEFT", card.pillRow, "TOPLEFT", px, py)
                        px = px + pw + 6
                    end
                end
                if shownPills > 0 then
                    local prH = rowCount * 20 + (rowCount - 1) * 4
                    card.pillRow:ClearAllPoints()
                    card.pillRow:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -28)
                    card.pillRow:SetSize(bodyW, prH)
                    card.pillRow:Show()
                    visualH = 28 + prH + 8
                else
                    card.pillRow:Hide()
                    visualH = 28
                end
            end

            card.bodyFs:ClearAllPoints()
            card.bodyFs:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -visualH)
            card.bodyFs:SetPoint("TOPRIGHT", card, "TOPRIGHT", -12, -visualH)
            card.bodyFs:SetWidth(bodyW)
            local textH = estimateWrappedHeight(card.bodyFs:GetText(), bodyW, 16)
            local actualH = (card.bodyFs.GetStringHeight and tonumber(card.bodyFs:GetStringHeight())) or 0
            if actualH > textH then textH = actualH end
            local cardH = math.max(visualH + 30, visualH + textH + 12)
            card.bodyFs:SetHeight(math.max(22, cardH - visualH - 8))
            card:ClearAllPoints()
            card:SetPoint("TOPLEFT", state.scrollChild, "TOPLEFT", rightX, curY)
            card:SetSize(rightW, cardH)
            curY = curY - cardH - colGap
            rightTotalH = rightTotalH + cardH + (idx < #cards and colGap or 0)
        end

        local row3H = twoCol and math.max(leftH, rightTotalH) or (leftH + colGap + rightTotalH)
        local nextBottomY = row3Y - row3H

        -- Row 4: Full-Width All Auction Houses Comparison Card
        local allAh = state.allAhCard
        if allAh and allAh.IsShown and allAh:IsShown() then
            local row4Y = nextBottomY - colGap
            local ahUsed = state.allAhUsedCount or 0
            local aw = W - 24

            local fx = -10
            local leftmostBtn = nil
            local filterOrder = { "Blackwater", "Alliance", "Horde", "all", "faction8" }
            for _, fKey in ipairs(filterOrder) do
                local btn = allAh.filterBtns and allAh.filterBtns[fKey]
                if btn then
                    btn:ClearAllPoints()
                    btn:SetPoint("TOPRIGHT", allAh, "TOPRIGHT", fx, -7)
                    fx = fx - (btn:GetWidth() or 60) - 4
                    leftmostBtn = btn
                end
            end

            allAh.titleFs:ClearAllPoints()
            allAh.titleFs:SetPoint("TOPLEFT", allAh, "TOPLEFT", 12, -10)
            if leftmostBtn then
                allAh.titleFs:SetPoint("RIGHT", leftmostBtn, "LEFT", -8, 0)
            else
                allAh.titleFs:SetWidth(math.max(120, aw))
            end
            allAh.titleFs:SetHeight(14)
            if allAh.titleFs.SetWordWrap then allAh.titleFs:SetWordWrap(false) end

            allAh.summaryFs:ClearAllPoints()
            allAh.summaryFs:SetPoint("TOPLEFT", allAh, "TOPLEFT", 12, -31)
            allAh.summaryFs:SetPoint("TOPRIGHT", allAh, "TOPRIGHT", -12, -31)
            allAh.summaryFs:SetHeight(14)

            if allAh.div then
                allAh.div:ClearAllPoints()
                allAh.div:SetPoint("TOPLEFT", allAh, "TOPLEFT", 12, -50)
                allAh.div:SetPoint("TOPRIGHT", allAh, "TOPRIGHT", -12, -50)
            end

            local hdrY = -57
            local compactAh = (W < 620)
            local qtyW = compactAh and 44 or 58
            local barW = compactAh and 34 or 64
            local ahColDefs = compactAh and {
                { x = 6,    w = math.max(92, aw - 328) },
                { r = -242, w = 78 },
                { r = -160, w = 78 },
                { r = -102, w = 54 },
                { r = -4,   w = 92 },
            } or {
                { x = 8,    w = math.max(150, aw - 446) },
                { r = -326, w = 110 },
                { r = -212, w = 110 },
                { r = -146, w = 62 },
                { r = -4,   w = 136 },
            }
            for i, cbtn in ipairs(allAh.colBtns or {}) do
                local cd = ahColDefs[i]
                cbtn:ClearAllPoints()
                if cd.x then
                    cbtn:SetPoint("TOPLEFT", allAh, "TOPLEFT", 12 + cd.x, hdrY)
                else
                    cbtn:SetPoint("TOPRIGHT", allAh, "TOPRIGHT", -12 + cd.r, hdrY)
                end
                cbtn:SetSize(cd.w, 15)
            end

            local rowsTopY = hdrY - 19
            for i = 1, ahUsed do
                local row = state.allAhRows[i]
                if row then
                    row:ClearAllPoints()
                    row:SetPoint("TOPLEFT", allAh, "TOPLEFT", 12, rowsTopY - (i - 1) * 24)
                    row:SetSize(aw, 24)
                    row.nameFs:ClearAllPoints(); row.nameFs:SetPoint("LEFT", ahColDefs[1].x, 0); row.nameFs:SetWidth(ahColDefs[1].w)
                    row.minFs:ClearAllPoints(); row.minFs:SetPoint("RIGHT", row, "RIGHT", ahColDefs[2].r, 0); row.minFs:SetWidth(ahColDefs[2].w)
                    row.mktFs:ClearAllPoints(); row.mktFs:SetPoint("RIGHT", row, "RIGHT", ahColDefs[3].r, 0); row.mktFs:SetWidth(ahColDefs[3].w)
                    row.diffFs:ClearAllPoints(); row.diffFs:SetPoint("RIGHT", row, "RIGHT", ahColDefs[4].r, 0); row.diffFs:SetWidth(ahColDefs[4].w)
                    row.qtyFs:ClearAllPoints(); row.qtyFs:SetPoint("RIGHT", row, "RIGHT", ahColDefs[5].r, 0); row.qtyFs:SetWidth(qtyW)
                    row.barTrack:ClearAllPoints()
                    row.barTrack:SetPoint("RIGHT", row.qtyFs, "LEFT", -6, 0)
                    row.barTrack:SetSize(barW, 5)
                    local ratio = tonumber(row._qtyRatio) or 0
                    if ratio > 0 then
                        row.barTrack:Show()
                        row.barFill:ClearAllPoints()
                        row.barFill:SetPoint("LEFT", row.barTrack, "LEFT", 0, 0)
                        row.barFill:SetSize(math.max(3, math.floor(barW * ratio + 0.5)), 5)
                        row.barFill:Show()
                    else
                        row.barTrack:Hide()
                        row.barFill:Hide()
                    end
                end
            end
            if ahUsed == 0 and allAh.emptyFs then
                allAh.emptyFs:ClearAllPoints()
                allAh.emptyFs:SetPoint("TOPLEFT", allAh, "TOPLEFT", 12, rowsTopY - 4)
                allAh.emptyFs:SetSize(aw, 24)
            end

            local ahH = math.abs(rowsTopY) + math.max(1, ahUsed) * 24 + 12
            allAh:ClearAllPoints()
            allAh:SetPoint("TOPLEFT", state.scrollChild, "TOPLEFT", 0, row4Y)
            allAh:SetSize(W, ahH)
            nextBottomY = row4Y - ahH
        end

        state.contentH = math.abs(nextBottomY) + 20
        updateScrollMetrics()
    end

    paintReturnButton = function()
        local a = app()
        local btn = state.header and state.header.returnBtn
        if not btn then return end
        local stack = a and a._deepAnalysisStack
        local lbl
        if stack and #stack > 0 then
            local parentTarget = stack[#stack]
            local pTitle = truncateText(getTargetTitle(parentTarget, nil), 18)
            lbl = "< Back to " .. pTitle
        else
            local ret = a and a._deepAnalysisReturn
            local tabName = ret and ret.tab and TAB_RETURN_LABELS[ret.tab]
            lbl = tabName and ("< Back to " .. tabName) or "< Return"
        end
        btn:SetText(lbl)
        local w = math.max(96, math.min(196, #lbl * 7 + 26))
        btn._fullWidth = w
        local effW = state.viewportW and (state.viewportW - 18) or 1080
        local maxRetW = (effW < 720) and 112 or ((effW < 1080) and 140 or 196)
        btn:SetWidth(math.max(88, math.min(maxRetW, w)))
    end

    local function paintWindowButtons(win)
        local left = state.leftCard
        if not left then return end
        local is24 = (win == "24h")
        if left.win24Btn and left.win24Btn.SetActive then left.win24Btn:SetActive(is24) end
        if left.win7dBtn and left.win7dBtn.SetActive then left.win7dBtn:SetActive(not is24) end
    end

    local function formatRepLabel(r, rec)
        local lbl = r and (r.repLabel or r.repText)
        if type(lbl) == "string" then
            lbl = stripCodes(lbl):match("^%s*(.-)%s*$")
            if lbl ~= "" and lbl ~= "-" and lbl ~= "0" then
                local fac = r and type(r.repFactionName) == "string" and stripCodes(r.repFactionName) or nil
                if fac and fac ~= "" and not lbl:find(fac, 1, true) then
                    return fac .. " (" .. lbl .. ")"
                end
                return lbl
            end
        end
        local repVal = rec and rec.rep
        if type(repVal) == "number" and repVal > 0 then
            local h = H() or host
            local standing = (h and h.REP_LABELS and h.REP_LABELS[repVal])
                or (h and h.STANDING_NAMES and h.STANDING_NAMES[repVal])
            return standing and tostring(standing) or tostring(repVal)
        elseif type(repVal) == "string" and repVal ~= "" and repVal ~= "0" and repVal ~= "-" then
            return stripCodes(repVal)
        end
        return nil
    end

    local function buildSubtitle(target, data, craftRow, craftRec)
        local kind = target.kind or "recipe"
        local r = craftRow or target.row or {}
        local rec = craftRec or target.recipe or r.recipe
        local parts = {}
        if rec and (kind == "recipe" or kind == "item") then
            local prof = formatProfLabel(r.prof or rec.prof)
            if prof and prof ~= "" then
                local sk = tonumber(r.skill or rec.skill)
                parts[#parts + 1] = sk and (prof .. " (" .. tostring(sk) .. ")") or prof
            end
            local sy, sg, sgr = tonumber(r.skillYellow or rec.yellow), tonumber(r.skillGreen or rec.green), tonumber(r.skillGray or rec.gray)
            if sy or sg or sgr then
                parts[#parts + 1] = "Y/G/Gr " .. tostring(sy or "-") .. "/" .. tostring(sg or "-") .. "/" .. tostring(sgr or "-")
            end
            local h = H() or host
            local lo, hi
            if h and h.ResolveRecipeYieldRange then
                lo, hi = h.ResolveRecipeYieldRange(rec)
            end
            local made = tonumber(r.numMade or rec.numMade) or 1
            local ys = (rec.spellID and ns.Store and ns.Store.GetCraftYieldStats) and ns.Store.GetCraftYieldStats(rec.spellID) or nil
            if lo and hi and hi > lo then
                local rng = string.format("Makes %d-%dx", lo, hi)
                if ys and (tonumber(ys.casts) or 0) > 0 then
                    rng = rng .. string.format(" · Measured %.2fx (%d)", ys.avg or 0, ys.casts or 0)
                end
                parts[#parts + 1] = rng
            elseif ys and (tonumber(ys.casts) or 0) > 0 then
                parts[#parts + 1] = string.format("Makes %dx · Measured %.2fx (%d)", made, ys.avg or 0, ys.casts or 0)
            else
                parts[#parts + 1] = "Makes " .. tostring(made) .. "x"
            end
            local ab = r.craftAbility
            if ab then
                if ab.known then parts[#parts + 1] = "Known"
                elseif ab.knownAltName then parts[#parts + 1] = "Alt: " .. tostring(ab.knownAltName)
                elseif ab.knownOnAlt then parts[#parts + 1] = "Known on Alt"
                else parts[#parts + 1] = "Unlearned" end
            elseif r.known then
                parts[#parts + 1] = "Known"
            end
            if r.cdText and r.cdText ~= "" and r.cdText ~= "-" then
                parts[#parts + 1] = "CD: " .. stripCodes(r.cdText)
            end
            local repDisplay = formatRepLabel(r, rec)
            if repDisplay then
                parts[#parts + 1] = "Rep: " .. repDisplay
            end
        elseif data and data.subtitle and data.subtitle ~= "" then
            parts[#parts + 1] = stripCodes(data.subtitle)
            if data.badge and data.badge ~= "" then
                table.insert(parts, 1, stripCodes(data.badge))
            end
        else
            local id = getTargetItemID(target)
            parts[#parts + 1] = "Market Item"
            if id then parts[#parts + 1] = "Item #" .. tostring(id) end
            local own = getOwnedTotal(id)
            parts[#parts + 1] = "Owned " .. daNum(own)
        end
        return table.concat(parts, " · ")
    end

    local function formatOverviewValue(row)
        local kind = row.valueKind
        if kind == "signed_money" then return daMoney(row.liveValue, true)
        elseif kind == "money" or kind == "cost_money" then
            local suffix = row.valueSuffix or ""
            return daMoney(row.liveValue, false) .. suffix
        elseif kind == "rate" then return daRate(row.liveValue)
        elseif kind == "int" then return row.liveValue ~= nil and daNum(row.liveValue) or "-"
        elseif kind == "demand" then
            return stripCodes(row.badgeText or row.stateLabel or (row.liveValue and string.format("%.2fx", row.liveValue) or "-"))
        end
        return row.liveValue ~= nil and tostring(row.liveValue) or "-"
    end

    local USED_IN_INITIAL_LIMIT = 10
    local USED_IN_PAGE_SIZE = 25

    local function renderUsedInSection(itemID, econKey, win, pal, preserveExpanded)
        local left = state.leftCard
        if not left then return end
        if preserveExpanded ~= nil then
            state.usedInExpanded = (preserveExpanded == true)
            if state.usedInTargetItemID ~= itemID then
                state.usedInPage = 1
            end
            state.usedInTargetItemID = itemID
        elseif state.usedInTargetItemID ~= itemID then
            state.usedInExpanded = false
            state.usedInPage = 1
            state.usedInTargetItemID = itemID
        end
        if not state.usedInExpanded then
            state.usedInPage = 1
        end

        local h = H() or host
        local priceVer = (h and h.GetPriceDataRevision and h.GetPriceDataRevision()) or (h and h.priceCacheEpoch) or 0
        local recsRef = h and h.RECIPES or nil
        local recsCount = (type(recsRef) == "table") and #recsRef or 0
        local usedInCacheKey = tostring(itemID or 0) .. "|" .. tostring(econKey or "") .. "|"
            .. tostring(priceVer) .. "|" .. tostring(recsCount)
        local usedInList
        if state._usedInEntries and state._usedInCacheKey == usedInCacheKey and state._usedInRecsRef == recsRef then
            usedInList = state._usedInEntries
        else
            usedInList = collectUsedInEntries(itemID, econKey)
            state._usedInEntries = usedInList
            state._usedInCacheKey = usedInCacheKey
            state._usedInRecsRef = recsRef
        end
        local total = #usedInList
        state.usedInTotalCount = total
        if total == 0 then
            state.usedInShownCount = 0
            state.usedInPage = 1
            state.usedInTotalPages = 1
            state.usedInPageStart = 0
            state.usedInPageEnd = 0
            for i = 1, #(state.usedInRows or {}) do
                state.usedInRows[i]:Hide()
            end
            for _, hfs in ipairs(left.usedInColHeaders or {}) do hfs:Hide() end
            if left.usedInToggleBtn then left.usedInToggleBtn:Hide() end
            if left.usedInPrevBtn then left.usedInPrevBtn:Hide() end
            if left.usedInNextBtn then left.usedInNextBtn:Hide() end
            if left.usedInPageFs then left.usedInPageFs:Hide() end
            if left.usedInTitle then
                left.usedInTitle:SetText("USED IN")
                paintMutedFs(left.usedInTitle, pal.textMuted, true, 0.58)
            end
            if left.usedInEmptyFs then
                left.usedInEmptyFs:SetText("Not used in any crafting recipes.")
                paintMutedFs(left.usedInEmptyFs, pal.textMuted, true, 0.62)
                left.usedInEmptyFs:Show()
            end
            return
        end

        local ms = h and h.MarketScan
        local trendFn = (win == "24h") and (ms and ms.GetItemTrend24h) or (ms and ms.GetItemTrend7d)
        local totalPages = math.max(1, math.ceil(total / USED_IN_PAGE_SIZE))
        local page = 1
        local startIdx, endIdx, showCount
        if state.usedInExpanded then
            page = math.max(1, math.min(totalPages, math.floor(tonumber(state.usedInPage) or 1)))
            startIdx = (page - 1) * USED_IN_PAGE_SIZE + 1
            endIdx = math.min(total, startIdx + USED_IN_PAGE_SIZE - 1)
            showCount = math.max(0, endIdx - startIdx + 1)
        else
            startIdx = 1
            endIdx = math.min(USED_IN_INITIAL_LIMIT, total)
            showCount = endIdx
        end
        state.usedInPage = page
        state.usedInTotalPages = totalPages
        state.usedInPageStart = startIdx
        state.usedInPageEnd = endIdx
        state.usedInShownCount = showCount

        if left.usedInTitle then
            local titleStr
            if total > USED_IN_INITIAL_LIMIT then
                if state.usedInExpanded then
                    titleStr = (totalPages > 1)
                        and ("USED IN (" .. tostring(startIdx) .. "-" .. tostring(endIdx) .. " of " .. tostring(total) .. " recipes | highest price first | click to inspect)")
                        or ("USED IN (" .. tostring(total) .. " recipes | highest price first | click to inspect)")
                else
                    titleStr = "USED IN (top " .. tostring(showCount) .. " of " .. tostring(total) .. " recipes | highest price first | click to inspect)"
                end
            else
                titleStr = "USED IN (" .. tostring(total) .. (total == 1 and " recipe" or " recipes") .. " | click to inspect)"
            end
            left.usedInTitle:SetText(titleStr)
            paintMutedFs(left.usedInTitle, daLinkColor(pal), false, 1.0)
        end
        if left.usedInToggleBtn then
            if total > USED_IN_INITIAL_LIMIT then
                local toggleTxt = state.usedInExpanded and "Show top 10" or ("Show all " .. tostring(total))
                left.usedInToggleBtn:SetText(toggleTxt)
                left.usedInToggleBtn:SetWidth(math.max(82, #toggleTxt * 6 + 22))
                left.usedInToggleBtn:Show()
            else
                left.usedInToggleBtn:Hide()
            end
        end
        local showPager = (state.usedInExpanded == true and totalPages > 1)
        if left.usedInPrevBtn then
            if showPager then
                if left.usedInPrevBtn.SetAlpha then left.usedInPrevBtn:SetAlpha(page > 1 and 1.0 or 0.45) end
                left.usedInPrevBtn:Show()
            else
                left.usedInPrevBtn:Hide()
            end
        end
        if left.usedInNextBtn then
            if showPager then
                if left.usedInNextBtn.SetAlpha then left.usedInNextBtn:SetAlpha(page < totalPages and 1.0 or 0.45) end
                left.usedInNextBtn:Show()
            else
                left.usedInNextBtn:Hide()
            end
        end
        if left.usedInPageFs then
            if showPager then
                applyFont(left.usedInPageFs, 10, "semibold")
                setTextColor(left.usedInPageFs, pal.textSecondary)
                left.usedInPageFs:SetText("Page " .. tostring(page) .. " / " .. tostring(totalPages)
                    .. " (" .. tostring(startIdx) .. "-" .. tostring(endIdx) .. " of " .. tostring(total) .. ")")
                left.usedInPageFs:Show()
            else
                left.usedInPageFs:Hide()
            end
        end
        for _, hfs in ipairs(left.usedInColHeaders or {}) do hfs:Show() end
        if left.usedInEmptyFs then left.usedInEmptyFs:Hide() end

        local trendKey = (win == "24h") and "_trend24" or "_trend7d"
        for i = 1, showCount do
            local entry = usedInList[startIdx + i - 1]
            local row = ensureUsedInRow(i)
            local urec = entry.recipe
            local oid = entry.outID
            local rIcon = (oid and h and h.ItemIcon and h.ItemIcon(oid)) or (h and h.QUESTION_ICON) or 134400
            local ownOut = oid and getOwnedTotal(oid) or 0
            local listedOut = oid and h and h.GetNumListed and h.GetNumListed(oid)
            local profLbl = formatProfLabel(urec.prof) or "-"
            local sk = tonumber(urec.skill)
            local tPct = nil
            local cachedTrend = entry[trendKey]
            if cachedTrend ~= nil then
                if cachedTrend ~= false then tPct = cachedTrend end
            elseif oid and oid > 0 and type(trendFn) == "function" then
                local ok, tObj = pcall(trendFn, oid, econKey)
                if ok and type(tObj) == "table" and tObj.trendPct ~= nil then
                    tPct = tonumber(tObj.trendPct)
                end
                entry[trendKey] = (tPct ~= nil) and tPct or false
            end

            row.itemID = oid
            row.itemName = entry.name
            row.itemIcon = rIcon
            row.drillRecipe = urec
            row.clickable = true
            row.icon:SetTexture(rIcon)
            row.nameFs:SetText(tostring(entry.name) .. " >")
            setTextColor(row.nameFs, daLinkColor(pal))
            row.qtyFs:SetText(tostring(entry.qty) .. "x")
            row.unitFs:SetText(daMoney(entry.price, false))
            row.extFs:SetText(sk and (profLbl .. " (" .. tostring(sk) .. ")") or profLbl)
            setTextColor(row.extFs, pal.textSecondary)
            if tPct ~= nil then
                row.tagFs:SetText(daPct(tPct, true))
                row._tagColKey = (tPct > 0) and "accentGreen" or ((tPct < 0) and "accentRed" or "textMuted")
            else
                row.tagFs:SetText("-")
                row._tagColKey = "textMuted"
            end
            setTextColor(row.tagFs, pal[row._tagColKey] or pal.textMuted)
            row.stockFs:SetText(daNum(ownOut) .. " / " .. (listedOut ~= nil and daNum(listedOut) or "-"))
            if row.sep then
                local sep = pal.separator or pal.border or { 1, 1, 1, 0.14 }
                row.sep:SetColorTexture(sep[1], sep[2], sep[3], (sep[4] or 0.4) * 0.55)
            end
            row:Show()
        end
        for i = showCount + 1, #(state.usedInRows or {}) do
            state.usedInRows[i]:Hide()
        end
    end

    function DeepAnalysis._rerenderUsedIn()
        if not state.target or not state.leftCard then return false end
        local h = H() or host
        local a = app()
        local pal = daPal()
        local econKey = getActiveEcon()
        local itemID = getTargetItemID(state.target)
        local win = state.window or ((db().quickLookWindow == "24h") and "24h" or "7d")
        local evalStarted = false
        if h and type(h.BeginEval) == "function" then
            local bank = (a and a.getUIPriceBank and a.getUIPriceBank())
                or (h.app and h.app.getUIPriceBank and h.app.getUIPriceBank())
            evalStarted = pcall(h.BeginEval, bank)
        end
        local ok, err = pcall(renderUsedInSection, itemID, econKey, win, pal, state.usedInExpanded == true)
        if evalStarted and h and type(h.EndEval) == "function" then
            pcall(h.EndEval)
        end
        if not ok then error(err, 0) end
        DeepAnalysis.Layout(nil, nil, true)
        return true
    end

    local DA = {
        ensureBuilt = ensureBuilt,
        daPal = daPal,
        getActiveEcon = getActiveEcon,
        getTargetItemID = getTargetItemID,
        resolveCraftBundle = resolveCraftBundle,
        buildItemDeepData = buildItemDeepData,
        getTargetTitle = getTargetTitle,
        getTargetIcon = getTargetIcon,
        paintReturnButton = paintReturnButton,
        syncHeaderMode = syncHeaderMode,
        anchorHeaderRightChain = anchorHeaderRightChain,
        syncBodyTopOffset = syncBodyTopOffset,
        resolveMacroMood = resolveMacroMood,
        buildSubtitle = buildSubtitle,
        syncFavButton = syncFavButton,
        syncQuickRefreshBtn = QR.syncBtn,
        getOwnedTotal = getOwnedTotal,
        resolveDemandRate = resolveDemandRate,
        stripCodes = stripCodes,
        resolveDemandSource = resolveDemandSource,
        hasSnapshotUI = hasSnapshotUI,
        daMoney = daMoney,
        setTextColor = setTextColor,
        daPct = daPct,
        daNum = daNum,
        daRate = daRate,
        daTheme = daTheme,
        buildItemChartSeries = buildItemChartSeries,
        extractDualChartSeries = extractDualChartSeries,
        countMaxPoints = countMaxPoints,
        resolveViewportSize = resolveViewportSize,
        computeChartStripGeometry = computeChartStripGeometry,
        ensureVcCapRow = ensureVcCapRow,
        daLinkColor = daLinkColor,
        ensureDeOutcomeRow = ensureDeOutcomeRow,
        paintWindowButtons = paintWindowButtons,
        formatOverviewValue = formatOverviewValue,
        formatProfLabel = formatProfLabel,
        paintMutedFs = paintMutedFs,
        ensureReagentRow = ensureReagentRow,
        classifyNonCraftableSource = classifyNonCraftableSource,
        renderUsedInSection = renderUsedInSection,
        resolveHeatTier = resolveHeatTier,
        HEAT_TIERS = HEAT_TIERS,
        dateFn = dateFn,
        daHex = daHex,
        decimal = decimal,
        percent = percent,
        formatDeQty = formatDeQty,
        truncateText = truncateText,
        formatRepLabel = formatRepLabel,
        paintVisualCards = paintVisualCards,
        renderAllAhCard = renderAllAhCard,
        setScrollOffset = setScrollOffset,
    }

    function DA.resolveAHCut(applyAHCut, econKey)
        if applyAHCut == false then return 0 end
        local h = H() or host
        if h and type(h.GetDynamicAHCut) == "function" then
            local ok, val = pcall(h.GetDynamicAHCut, econKey)
            if ok and type(val) == "number" and val == val and val >= 0 and val < 1 then
                return val
            end
        end
        return 0.05
    end

    function DA.formatCutPct(cutRate)
        local pct = (tonumber(cutRate) or 0) * 100
        if math.abs(pct - math.floor(pct + 0.5)) < 0.05 then
            return string.format("%d%%", math.floor(pct + 0.5))
        end
        return string.format("%.1f%%", pct)
    end

    function DA.isPerCraftRow(row)
        local h = H() or host
        if h and type(h.IsPerCraftCostRow) == "function" then
            return h.IsPerCraftCostRow(row) == true
        end
        if type(row) ~= "table" then return false end
        if row.craftCostIsPerCraft ~= nil then return row.craftCostIsPerCraft == true end
        if row._craftCostBasis == "per_unit" then return false end
        return row.avgVendor ~= nil or row.avgDE ~= nil or row.moat ~= nil
    end

    function DA.resolveBatchCraftCost(row, made, qlData)
        local m = math.max(1, tonumber(made) or 1)
        local h = H() or host
        if type(row) == "table" then
            if h and type(h.ResolveRecipeBatchCraftCost) == "function" then
                local c = h.ResolveRecipeBatchCraftCost(row, m)
                if type(c) == "number" and c == c and c >= 0 then return c end
            end
            local raw = tonumber(row.craftCost)
            if raw and raw == raw and raw >= 0 then
                return DA.isPerCraftRow(row) and raw or (raw * m)
            end
        end
        local qCost = qlData and qlData.cost and tonumber(qlData.cost.last)
        if qCost and qCost == qCost and qCost >= 0 then return qCost end
        return nil
    end

    function DA.computeEconRangeFracs(vFloor, vLive, vAvg)
        local vals = { vFloor, vLive, vAvg }
        local minV, maxV = nil, nil
        for i = 1, 3 do
            local v = vals[i]
            if v then
                minV = minV and math.min(minV, v) or v
                maxV = maxV and math.max(maxV, v) or v
            end
        end
        local span = (minV and maxV and maxV > minV) and (maxV - minV) or nil
        local function norm(v, fallbackFrac)
            if not v then return nil end
            if not span then return fallbackFrac end
            return (v - minV) / span
        end
        return { norm(vFloor, 0.1), norm(vLive, 0.5), norm(vAvg, 0.9) }
    end

    function DA.extractDualChartSeries(ql, kindHint)
        local Chart = ns.Chart
        if type(ql) ~= "table" or not (Chart and Chart.BuildQuickLookSeries) then return nil end
        local all = Chart.BuildQuickLookSeries(ql)
        if type(all) ~= "table" or #all == 0 then return nil end
        local qlKind = ql.kind or kindHint or "recipe"
        local isTurnIn = (qlKind == "writ" or qlKind == "crate" or qlKind == "forged")
        local out = {}
        local outSeries, costSeries = nil, nil
        for _, s in ipairs(all) do
            if type(s) == "table" and type(s.points) == "table" and #s.points > 0 then
                local nm = tostring(s.name or "")
                if not outSeries and (s.role == "output" or s.colorKey == "blue"
                    or nm == "Sell Price" or nm == "Net Cost" or nm == "Market Price") then
                    outSeries = s
                elseif not costSeries and (s.role == "cost" or s.colorKey == "orange"
                    or nm == "Craft Cost" or nm == "Turn-In Cost" or nm == "Bundle Cost" or nm == "Favor Cost") then
                    costSeries = s
                end
            end
        end
        if outSeries then
            if isTurnIn and outSeries.name == "Sell Price" then
                local cp = {}
                for k, v in pairs(outSeries) do cp[k] = v end
                cp.name = "Net Cost"
                outSeries = cp
            end
            out[#out + 1] = outSeries
        end
        if costSeries then
            local made = (qlKind == "recipe") and math.max(1, tonumber(ql.made) or 1) or 1
            local alreadyUnit = (costSeries.basis == "per_unit" or costSeries.perUnit == true)
            if made > 1 and not alreadyUnit then
                local needsDiv = true
                local rawCost = type(ql.cost) == "table" and ql.cost or nil
                local rawFirst = nil
                if rawCost and type(rawCost.points) == "table" and rawCost.points[1] then
                    rawFirst = tonumber(rawCost.points[1].value)
                elseif rawCost and type(rawCost.values) == "table" then
                    local maxI = #rawCost.values
                    for k in pairs(rawCost.values) do
                        if type(k) == "number" and k > maxI then maxI = k end
                    end
                    for i = 1, maxI do
                        local rv = tonumber(rawCost.values[i])
                        if rv and rv == rv and rv ~= math.huge and rv ~= -math.huge then
                            rawFirst = rv
                            break
                        end
                    end
                end
                local ptFirst = costSeries.points[1] and tonumber(costSeries.points[1].value) or nil
                if rawFirst and rawFirst > 0 and ptFirst then
                    if math.abs(ptFirst - (rawFirst / made)) < math.abs(ptFirst - rawFirst) then
                        needsDiv = false
                    end
                end
                if needsDiv then
                    local normPts = {}
                    for i, pt in ipairs(costSeries.points) do
                        local pv = tonumber(pt.value)
                        local np = {}
                        for pk, pv2 in pairs(pt) do np[pk] = pv2 end
                        if pv ~= nil then
                            np.value = math.floor((pv / made) + 0.5)
                        end
                        normPts[i] = np
                    end
                    local cp = {}
                    for k, v in pairs(costSeries) do cp[k] = v end
                    cp.points = normPts
                    cp.basis = "per_unit"
                    costSeries = cp
                end
            elseif isTurnIn and costSeries.name == "Craft Cost" then
                local cp = {}
                for k, v in pairs(costSeries) do cp[k] = v end
                cp.name = "Component Cost"
                costSeries = cp
            end
            out[#out + 1] = costSeries
        end
        if #out == 0 then
            out[#out + 1] = all[1]
        end
        return out
    end

    local DE_SPELL_ID = 13262
    local DE_FALLBACK_CAST_SEC = 3.0
    local DE_BUFFER_SEC = 1.0

    function DA.getDisenchantPerItemSec()
        local castSec = DE_FALLBACK_CAST_SEC
        if _G.C_Spell and type(_G.C_Spell.GetSpellInfo) == "function" then
            local ok, info = pcall(_G.C_Spell.GetSpellInfo, DE_SPELL_ID)
            if ok and type(info) == "table" and readable(info) and readable(info.castTime) then
                local ms = tonumber(info.castTime)
                if ms and ms > 0 and ms < math.huge then
                    castSec = ms / 1000
                end
            end
        elseif type(_G.GetSpellInfo) == "function" then
            local ok, _, _, _, castTime = pcall(_G.GetSpellInfo, DE_SPELL_ID)
            if ok and readable(castTime) then
                local ms = tonumber(castTime)
                if ms and ms > 0 and ms < math.huge then
                    castSec = ms / 1000
                end
            end
        end
        return castSec + DE_BUFFER_SEC, castSec, DE_BUFFER_SEC
    end

    function DA.formatCycleSec(sec, cdCapped)
        local n = tonumber(sec)
        if not n or n <= 0 or n >= math.huge then return "-" end
        local txt
        if n >= 3600 then
            local hrs = n / 3600
            txt = (math.abs(hrs - math.floor(hrs + 0.5)) < 0.05)
                and string.format("%dh", math.floor(hrs + 0.5))
                or string.format("%.1fh", hrs)
        elseif n >= 60 then
            local m = math.floor(n / 60)
            local s = math.floor(n - m * 60 + 0.5)
            if s == 60 then m = m + 1; s = 0 end
            txt = string.format("%dm %02ds", m, s)
        elseif math.abs(n - math.floor(n + 0.5)) < 0.05 then
            txt = string.format("%ds", math.floor(n + 0.5))
        else
            txt = string.format("%.1fs", n)
        end
        return cdCapped and (txt .. " (CD)") or txt
    end

    function DA.formatRate(val)
        local n = tonumber(val)
        if not n or n <= 0 or n >= math.huge then return "-" end
        if n >= 10 then
            return string.format("%.1f", n)
        end
        return string.format("%.2f", n)
    end

    function DA.populateDeStatRows(p)
        local de = p and p.de
        if not de then return end
        local pal = p.pal or DA.daPal()
        local sep = pal.separator or pal.border or { 1, 1, 1, 0.14 }
        local specs = {}
        local function push(lbl, val, colKey)
            specs[#specs + 1] = { label = lbl, value = val, colKey = colKey or "text" }
        end

        if not p.hasNet then
            push("DE Expected Value", "Unpriced (awaiting mat prices)", "textMuted")
        else
            if p.craftC ~= nil then
                push("Craft Cost", DA.daMoney(p.craftC, false), "text")
            end
            local cutRate = (p.applyAHCut ~= false)
                and ((type(p.ahCutRate) == "number") and p.ahCutRate or DA.resolveAHCut(true, p.econKey))
                or 0
            push("DE Expected Value", DA.daMoney(p.netDE, false)
                .. ((p.applyAHCut and cutRate > 0) and (" (net " .. DA.formatCutPct(cutRate) .. " AH)") or " (gross)"), "text")
            if p.craftC ~= nil and p.deProfit ~= nil then
                local pctTxt = p.deMargin and (" (" .. DA.daPct(p.deMargin, false) .. ")") or ""
                push("DE Profit / Craft", DA.daMoney(p.deProfit, true) .. pctTxt, (p.deProfit > 0) and "accentGreen" or "accentRed")
            end
            if not p.asEligibleDE then
                push("Arcane Salvager", "Fixed qty (no bonus)", "textMuted")
            elseif p.asActive then
                local baseTxt = p.baseNetDE and (" (Base " .. DA.daMoney(p.baseNetDE, false) .. ")") or ""
                push("Arcane Salvager", "Active +20%" .. baseTxt, "accentGreen")
            else
                push("Arcane Salvager", "Off (+20%: " .. (p.asDE and DA.daMoney(p.asDE, false) or "-") .. ")", "textSecondary")
            end
            if p.minDE and p.maxDE then
                push("Roll Range", DA.daMoney(p.minDE, false) .. " - " .. DA.daMoney(p.maxDE, false), "textSecondary")
            end
            if p.deRow and p.deRow.profitableCrafts and p.deRow.profitableCrafts > 0 and p.deRow.totalProfitCap then
                local capCrafts = (p.deRow.profitableCrafts == math.huge) and "Inf" or (DA.daNum(p.deRow.profitableCrafts) .. "x")
                push("Optimal Cap", capCrafts .. " (" .. DA.daMoney(p.deRow.totalProfitCap, true) .. ")", "accentGreen")
            end
        end

        local exitValStr = (p.bestVal and p.bestVal >= 0) and DA.daMoney(p.bestVal, false) or "-"
        local exitParts = { tostring(p.bestLabel or "None") .. " (" .. exitValStr .. ")" }
        if p.vSell and p.bestLabel ~= "Vendor" then
            exitParts[#exitParts + 1] = "Vendor " .. DA.daMoney(p.vSell, false)
        end
        if p.ahNet and p.bestLabel ~= "AH" then
            exitParts[#exitParts + 1] = "AH " .. DA.daMoney(p.ahNet, false)
        elseif p.isBoP and p.bestLabel ~= "AH" then
            exitParts[#exitParts + 1] = "AH BoP"
        end
        local fullExitStr = table.concat(exitParts, " | ")
        local compactExitStr = (#exitParts > 2) and (exitParts[1] .. " | " .. exitParts[2]) or fullExitStr
        specs[#specs + 1] = {
            label = "Best Exit",
            value = fullExitStr,
            compactValue = compactExitStr,
            colKey = (p.bestLabel == "DE") and "accentGreen" or "textSecondary",
        }

        if p.deBD and p.deBD.learnedCasts and p.deBD.learnedCasts > 0 then
            push("Learned Data", tostring(p.deBD.learnedCasts) .. " casts", "textBlue")
        end

        local used = math.min(#specs, #(de.statRows or {}))
        state.deStatUsed = used
        for i = 1, #(de.statRows or {}) do
            local sr = de.statRows[i]
            local sp = specs[i]
            if sr and sp and i <= used then
                sr._label = sp.label
                sr._fullVal = sp.value
                sr._compactVal = sp.compactValue
                sr._valColKey = sp.colKey
                sr.lblFs:SetText(sp.label)
                sr.valFs:SetText(sp.value)
                DA.setTextColor(sr.lblFs, pal.textSecondary)
                DA.setTextColor(sr.valFs, pal[sp.colKey] or pal.text)
                if sr.sep then
                    sr.sep:SetColorTexture(sep[1], sep[2], sep[3], (sep[4] or 0.4) * 0.45)
                    sr.sep:SetShown(i < used)
                end
                sr:Show()
            elseif sr then
                sr._label = nil
                sr._fullVal = nil
                sr._compactVal = nil
                sr:Hide()
            end
        end
    end

    function DA.buildCraftSpeedModel(params)
        params = params or {}
        local crec = params.crec
        if type(crec) ~= "table" then return nil end
        local h = H() or host
        local craftMs = (h and h.GetRecipeCastTimeMs and h.GetRecipeCastTimeMs(crec.spellID, crec))
            or tonumber(crec.castTimeMs) or tonumber(crec.ct) or 2000
        local craftSec = (type(craftMs) == "number" and craftMs > 0 and craftMs < math.huge) and (craftMs / 1000) or 1.5
        local dePerItemSec, deCastSec, deBufSec = DA.getDisenchantPerItemSec()
        local cr = params.cr or {}
        local qlData = params.qlData
        local made = math.max(1, tonumber(qlData and qlData.made or cr.numMade or crec.numMade) or 1)
        local craftCost = DA.resolveBatchCraftCost(cr, made, qlData)

        local validDeRow = (type(params.deRow) == "table" and tonumber(params.deRow.avgDE) ~= nil) and params.deRow or nil
        local validVcRow = (type(params.vcRow) == "table" and tonumber(params.vcRow.avgVendor) ~= nil and params.vcRow.avgDE == nil) and params.vcRow or nil

        local cdSec = nil
        if h and type(h.GetRecipeCooldownInfo) == "function" then
            local ok, cdInfo = pcall(h.GetRecipeCooldownInfo, crec)
            if ok and type(cdInfo) == "table" and cdInfo.hasCooldown then
                cdSec = tonumber(cdInfo.nominalSeconds)
            end
        elseif tonumber(crec.cd) and tonumber(crec.cd) > 0 then
            cdSec = tonumber(crec.cd)
        end

        local sfID = crec.spellFocusID or crec.sf
        local station = (sfID and h and h.SPELL_FOCUS_INFO) and h.SPELL_FOCUS_INFO[sfID] or nil
        local isCampStation = (type(station) == "table" and station.camp == true) and true or false
        local fgRank = tonumber(params.fieldGuideRank)
        if fgRank == nil and h and h.MP and type(h.MP.GetEffectiveLegacy) == "function" then
            local okFg, leg = pcall(h.MP.GetEffectiveLegacy)
            if okFg and type(leg) == "table" and tonumber(leg.fieldGuide) then
                fgRank = tonumber(leg.fieldGuide)
            end
        end
        fgRank = math.max(0, math.min(3, math.floor(fgRank or 0)))
        local FG_CD_SEC = { [0] = 3600, [1] = 3312, [2] = 2988, [3] = 2700 }
        local winSec = isCampStation and (tonumber(station.windowSec) or 900) or nil
        local baseCdSec = isCampStation and (tonumber(station.baseCdSec) or 3600) or nil
        local craftsPerWindow = isCampStation and math.max(1, math.floor(winSec / craftSec)) or nil

        local rows = {}
        local function fmtStationMin(sec)
            local m = (tonumber(sec) or 0) / 60
            if math.abs(m - math.floor(m + 0.5)) < 0.05 then
                return string.format("%dm", math.floor(m + 0.5))
            end
            return string.format("%.1fm", m)
        end
        local function addStationWindowRow(key, label, isDE, effYield, profitPerCraft, stCdSec, cycleText, isPerkRow)
            local maxPerCycle = craftsPerWindow
            if cdSec and cdSec > 0 then
                if cdSec > craftSec then
                    local perWinByCd = 1 + math.floor(math.max(0, winSec - craftSec) / cdSec)
                    maxPerCycle = math.min(maxPerCycle, perWinByCd, stCdSec / cdSec)
                else
                    maxPerCycle = math.min(maxPerCycle, stCdSec / cdSec)
                end
            end
            if isDE then
                maxPerCycle = math.min(maxPerCycle, math.floor(stCdSec / (craftSec + effYield * dePerItemSec)))
            end
            local craftsPerHr = maxPerCycle * (3600 / stCdSec)
            local qtyPerHr = craftsPerHr * effYield
            local profitPerHr = (profitPerCraft ~= nil) and math.floor(profitPerCraft * craftsPerHr + 0.5) or nil
            rows[#rows + 1] = {
                key = key,
                label = label,
                cycleSec = stCdSec,
                rawCycleSec = winSec,
                cycleText = cycleText,
                cdCapped = true,
                stationCapped = true,
                isPerkRow = isPerkRow == true,
                craftsPerWindow = craftsPerWindow,
                effYield = effYield,
                craftsPerHr = craftsPerHr,
                qtyPerHr = qtyPerHr,
                profitPerCraft = profitPerCraft,
                profitPerHr = profitPerHr,
                isBest = false,
            }
        end

        local function addRoute(key, label, rawCycleSec, effYield, profitPerCraft)
            if isCampStation and key ~= "enchant" then
                local isDE = (key == "de")
                local winLbl = fmtStationMin(winSec)
                if fgRank >= 1 and fgRank <= 3 then
                    local fgCdSec = FG_CD_SEC[fgRank]
                    addStationWindowRow(
                        key,
                        label .. " (FG " .. tostring(fgRank) .. "/3)",
                        isDE, effYield, profitPerCraft,
                        fgCdSec,
                        winLbl .. "/" .. fmtStationMin(fgCdSec),
                        false
                    )
                else
                    addStationWindowRow(
                        key,
                        label,
                        isDE, effYield, profitPerCraft,
                        baseCdSec,
                        winLbl .. "/" .. fmtStationMin(baseCdSec),
                        false
                    )
                end
                if fgRank < 3 then
                    addStationWindowRow(
                        key .. "_fg3",
                        "  + Field Guide 3/3",
                        isDE, effYield, profitPerCraft,
                        2700,
                        winLbl .. "/45m",
                        true
                    )
                end
                local cdCappedEx = (cdSec and cdSec > rawCycleSec) and true or false
                local effSecEx = cdCappedEx and cdSec or rawCycleSec
                local craftsPerHrEx = (effSecEx > 0) and (3600 / effSecEx) or nil
                local qtyPerHrEx = (craftsPerHrEx and effYield) and (craftsPerHrEx * effYield) or nil
                local profitPerHrEx = (profitPerCraft ~= nil and craftsPerHrEx) and math.floor(profitPerCraft * craftsPerHrEx + 0.5) or nil
                rows[#rows + 1] = {
                    key = key .. "_ex_station",
                    label = "  Ex " .. tostring(station.name or "station") .. " req",
                    cycleSec = effSecEx,
                    rawCycleSec = rawCycleSec,
                    cycleText = DA.formatCycleSec(effSecEx, cdCappedEx),
                    cdCapped = cdCappedEx,
                    stationCapped = false,
                    isPerkRow = true,
                    isPotentialMax = true,
                    effYield = effYield,
                    craftsPerHr = craftsPerHrEx,
                    qtyPerHr = qtyPerHrEx,
                    profitPerCraft = profitPerCraft,
                    profitPerHr = profitPerHrEx,
                    isBest = false,
                }
                return
            end
            local cdCapped = (cdSec and cdSec > rawCycleSec) and true or false
            local effectiveSec = cdCapped and cdSec or rawCycleSec
            local craftsPerHr = (effectiveSec > 0) and (3600 / effectiveSec) or nil
            local qtyPerHr = (craftsPerHr and effYield) and (craftsPerHr * effYield) or nil
            local profitPerHr = (profitPerCraft ~= nil and craftsPerHr) and math.floor(profitPerCraft * craftsPerHr + 0.5) or nil
            rows[#rows + 1] = {
                key = key,
                label = label,
                cycleSec = effectiveSec,
                rawCycleSec = rawCycleSec,
                cdCapped = cdCapped,
                stationCapped = false,
                isPerkRow = false,
                effYield = effYield,
                craftsPerHr = craftsPerHr,
                qtyPerHr = qtyPerHr,
                profitPerCraft = profitPerCraft,
                profitPerHr = profitPerHr,
                isBest = false,
            }
        end

        if crec.isEnchant == true then
            addRoute("enchant", "Enchant Craft", craftSec, made, nil)
        else
            local ahCutRate = (params.applyAHCut ~= false) and DA.resolveAHCut(true, params.econKey) or 0
            local ahNetMult = 1 - ahCutRate
            local sellUnit = tonumber(params.sellUnit)
            if not params.isBoP and sellUnit and sellUnit > 0 and craftCost ~= nil then
                local ahYield = (validVcRow and tonumber(validVcRow.effYield or validVcRow.yieldAvg))
                    or (validDeRow and tonumber(validDeRow.effYield or validDeRow.yieldAvg))
                    or tonumber(cr.effYield or cr.yieldAvg)
                    or made
                if not ahYield or ahYield <= 0 then ahYield = made end
                local gross = sellUnit * ahYield
                local netSale = (ahCutRate > 0) and math.floor(gross * ahNetMult + 0.5) or math.floor(gross + 0.5)
                addRoute("ah", "AH Sell", craftSec, ahYield, netSale - craftCost)
            end

            local deBD = params.deBD
            if type(deBD) == "table" and type(deBD.outcomes) == "table" and #deBD.outcomes > 0
                and deBD.netCopper ~= nil and deBD.netCopper > 0 then
                local deCost = (validDeRow and tonumber(validDeRow.craftCost)) or craftCost
                if deCost ~= nil then
                    local deYield = (validDeRow and tonumber(validDeRow.effYield or validDeRow.yieldAvg)) or made
                    local asActive = (params.asActive == true)
                    local asEligible = (deBD.hasSalvagerBonus ~= false)
                    local baseUnitDE = deBD.netCopper or deBD.grossCopper
                    local asUnitDE = deBD.asNetCopper
                    if asUnitDE == nil and baseUnitDE ~= nil then
                        asUnitDE = asEligible and math.floor(baseUnitDE * 1.20 + 0.5) or baseUnitDE
                        local maxCap = tonumber(deBD.maxNetCopper or (params.applyAHCut == false and deBD.maxGrossCopper or nil))
                        if maxCap and asUnitDE > maxCap then asUnitDE = maxCap end
                    end
                    local unitDE = (asActive and asEligible and asUnitDE) or baseUnitDE
                    local deProfit = (unitDE and deCost ~= nil) and (math.floor(unitDE * deYield + 0.5) - deCost)
                        or (validDeRow and tonumber(validDeRow.avgProfit))
                    local deLabel = (asActive and asEligible) and "Disenchant (AS +20%)" or "Disenchant"
                    addRoute("de", deLabel, craftSec + deYield * dePerItemSec, deYield, deProfit)
                end
            end

            local vendorUnit = tonumber(params.vendorFloor)
            local vcCost = (validVcRow and tonumber(validVcRow.craftCost)) or (validDeRow and tonumber(validDeRow.craftCost)) or craftCost
            if vendorUnit and vendorUnit > 0 and vcCost ~= nil then
                local vcYield = (validVcRow and tonumber(validVcRow.effYield or validVcRow.yieldAvg)) or made
                local vcProfit = (validVcRow and tonumber(validVcRow.avgProfit)) or (math.floor(vendorUnit * vcYield + 0.5) - vcCost)
                addRoute("vendor", "Vendor", craftSec, vcYield, vcProfit)
            end
        end

        local bestRow = nil
        for _, row in ipairs(rows) do
            if not row.isPotentialMax and not row.isPerkRow and row.profitPerHr ~= nil and row.profitPerHr > 0
                and (not bestRow or row.profitPerHr > bestRow.profitPerHr) then
                bestRow = row
            end
        end
        if bestRow then bestRow.isBest = true end

        local stationInfo = isCampStation and {
            name = station.name,
            windowSec = winSec,
            baseCdSec = baseCdSec,
            craftsPerWindow = craftsPerWindow,
            fieldGuideRank = fgRank,
            activeCdSec = FG_CD_SEC[fgRank],
            maxPerkCdSec = 2700,
        } or nil

        return {
            craftSec = craftSec,
            dePerItemSec = dePerItemSec,
            deCastSec = deCastSec,
            deBufSec = deBufSec,
            made = made,
            cdSec = cdSec,
            stationInfo = stationInfo,
            rows = rows,
            bestRow = bestRow,
        }
    end
    DeepAnalysis.BuildCraftSpeedModel = DA.buildCraftSpeedModel

    function DA.renderCraftSpeedCard(params)
        local gph = state.gphCard
        if not gph then return end
        local model = (params and params.hasCraftBreakdown and params.crec)
            and DA.buildCraftSpeedModel(params) or nil
        if not model or #(model.rows or {}) == 0 then
            state.gphModel = nil
            state.gphRows = {}
            state.gphUsedCount = 0
            gph:Hide()
            return
        end

        local pal = params.pal or DA.daPal()
        state.gphModel = model
        state.gphRows = model.rows
        state.gphUsedCount = math.min(#model.rows, #(gph.rows or {}))

        local hasDE = false
        for _, r in ipairs(model.rows) do
            if r.key == "de" or r.key == "de_fg3" or r.key == "de_ex_station" then hasDE = true; break end
        end
        local metaParts
        if model.stationInfo then
            local function fmtMinLbl(sec)
                local m = (tonumber(sec) or 0) / 60
                if math.abs(m - math.floor(m + 0.5)) < 0.05 then
                    return string.format("%dm", math.floor(m + 0.5))
                end
                return string.format("%.1fm", m)
            end
            local stInfo = model.stationInfo
            local stFgRank = tonumber(stInfo.fieldGuideRank) or 0
            local winLbl = fmtMinLbl(stInfo.windowSec or 900)
            local cdLbl = fmtMinLbl(stInfo.activeCdSec or stInfo.baseCdSec or 3600)
            local maxLbl = fmtMinLbl(stInfo.maxPerkCdSec or 2700)
            local fgSuffix = (stFgRank >= 3) and "; FG 3/3"
                or ((stFgRank > 0) and string.format("; FG %d/3, 3/3: %s", stFgRank, maxLbl)
                    or string.format("; FG 3/3: %s", maxLbl))
            metaParts = {
                string.format("Cast %s | %s %s/%s (%d/win%s)",
                    DA.formatCycleSec(model.craftSec, false),
                    tostring(stInfo.name or "Station"),
                    winLbl, cdLbl,
                    tonumber(stInfo.craftsPerWindow) or 0,
                    fgSuffix),
            }
            if hasDE then
                metaParts[#metaParts + 1] = string.format("DE +%.1fs", model.dePerItemSec)
            end
        else
            metaParts = { "Direct cast " .. DA.formatCycleSec(model.craftSec, false) }
            if hasDE then
                metaParts[#metaParts + 1] = string.format("DE +%.1fs/item (%.1fs cast + %.1fs loot/bag)",
                    model.dePerItemSec, model.deCastSec, model.deBufSec)
            end
        end
        if model.cdSec and model.cdSec > 0 then
            metaParts[#metaParts + 1] = "Cooldown capped (" .. DA.formatCycleSec(model.cdSec, false) .. ")"
        end
        gph.metaFs:SetText(table.concat(metaParts, "  |  "))
        DA.setTextColor(gph.metaFs, pal.textSecondary)

        if model.bestRow then
            gph._badgeColKey = "accentGreen"
            gph.badgeFs:SetText("Best: " .. model.bestRow.label .. " (" .. DA.daMoney(model.bestRow.profitPerHr, true) .. "/hr)")
        elseif model.rows[1] and model.rows[1].key == "enchant" then
            gph._badgeColKey = "textMuted"
            gph.badgeFs:SetText("Craft Speed Only")
        else
            gph._badgeColKey = "accentRed"
            gph.badgeFs:SetText("No Profitable Route /hr")
        end
        DA.setTextColor(gph.badgeFs, pal[gph._badgeColKey] or pal.textSecondary)

        local sep = pal.separator or pal.border or { 1, 1, 1, 0.14 }
        local bestCol = pal.accentGreen or pal.positive or { 0.18, 0.85, 0.45, 1 }
        local isLight = (pal.mode == "light")
        for i = 1, #(gph.rows or {}) do
            local rowFrame = gph.rows[i]
            local spec = model.rows[i]
            if spec and i <= state.gphUsedCount then
                rowFrame._spec = spec
                rowFrame._isBest = spec.isBest == true
                rowFrame._isPerk = spec.isPerkRow == true
                rowFrame._isPotentialMax = spec.isPotentialMax == true
                rowFrame._fullLabel = spec.label
                rowFrame._shortLabel = tostring(spec.label or "")
                    :gsub("Disenchant %(AS %+20%%%)", "DE (+20%% AS)")
                    :gsub("Disenchant", "DE")
                    :gsub("%(FG (%d)/3%)", "FG%1")
                    :gsub("Tanning Rack", "Tan Rack")
                    :gsub("Sewing Machine", "Sew Mach")
                rowFrame.routeFs:SetText(spec.label)
                rowFrame.cycleFs:SetText(spec.cycleText or DA.formatCycleSec(spec.cycleSec, spec.cdCapped))
                rowFrame.craftsFs:SetText(DA.formatRate(spec.craftsPerHr))
                rowFrame.qtyFs:SetText(DA.formatRate(spec.qtyPerHr))
                rowFrame.profitFs:SetText(spec.profitPerCraft ~= nil and DA.daMoney(spec.profitPerCraft, true) or "-")
                rowFrame.gphFs:SetText(spec.profitPerHr ~= nil and (DA.daMoney(spec.profitPerHr, true) .. "/hr") or "-")

                rowFrame._profitColKey = (spec.profitPerCraft and spec.profitPerCraft > 0) and "accentGreen"
                    or ((spec.profitPerCraft and spec.profitPerCraft < 0) and "accentRed" or "textMuted")
                rowFrame._gphColKey = (spec.profitPerHr and spec.profitPerHr > 0) and "accentGreen"
                    or ((spec.profitPerHr and spec.profitPerHr < 0) and "accentRed" or "textMuted")

                DA.setTextColor(rowFrame.routeFs, rowFrame._isBest and bestCol
                    or (rowFrame._isPotentialMax and (pal.gold or pal.textSecondary)
                        or (rowFrame._isPerk and (pal.textBlue or pal.textSecondary) or pal.text)))
                DA.setTextColor(rowFrame.cycleFs, pal.textSecondary)
                DA.setTextColor(rowFrame.craftsFs, pal.text)
                DA.setTextColor(rowFrame.qtyFs, pal.textSecondary)
                DA.setTextColor(rowFrame.profitFs, pal[rowFrame._profitColKey] or pal.text)
                DA.setTextColor(rowFrame.gphFs, pal[rowFrame._gphColKey] or pal.text)
                if rowFrame.bestBg then
                    if rowFrame._isBest then
                        rowFrame.bestBg:SetColorTexture(bestCol[1], bestCol[2], bestCol[3], isLight and 0.10 or 0.12)
                        rowFrame.bestBg:Show()
                    else
                        rowFrame.bestBg:Hide()
                    end
                end
                if rowFrame.sep then
                    rowFrame.sep:SetColorTexture(sep[1], sep[2], sep[3], (sep[4] or 0.4) * 0.55)
                end
                rowFrame:Show()
            else
                rowFrame._spec = nil
                rowFrame._fullLabel = nil
                rowFrame._shortLabel = nil
                rowFrame._isBest = false
                rowFrame._isPerk = false
                rowFrame._isPotentialMax = false
                rowFrame:Hide()
            end
        end
        gph:Show()
    end

    function DA.buildRecipeRequirements(crec, r, mutedHex, textHex)
        local out = { lines = {}, pills = {} }
        if type(crec) ~= "table" then return out end
        local h = H() or host
        local profName = DA.formatProfLabel(crec.prof) or tostring(crec.prof or "")
        local sk = tonumber(crec.skill)
        local rlv = tonumber(crec.reqCharLevel or (r and r.reqCharLevel))
        if (not rlv or rlv <= 0) and sk and h and h.MP and h.MP.PROFESSIONS and crec.prof then
            local pt = h.MP.PROFESSIONS[crec.prof]
            if type(pt) == "table" and type(pt.ranks) == "table" then
                for _, rk in ipairs(pt.ranks) do
                    if rk.cap and sk <= rk.cap then
                        rlv = rk.rlv
                        break
                    end
                end
                if (not rlv or rlv <= 0) and pt.minLv then
                    rlv = pt.minLv
                end
            end
        end
        local elv = tonumber(crec.equipLevel or crec.elv)

        out.lines[#out.lines + 1] = mutedHex .. "Requirements:|r"
        if profName ~= "" or sk then
            local skParts = {}
            if profName ~= "" and sk then
                skParts[#skParts + 1] = profName .. " " .. tostring(sk)
            elseif profName ~= "" then
                skParts[#skParts + 1] = profName
            else
                skParts[#skParts + 1] = "Skill " .. tostring(sk)
            end
            local lvParts = {}
            if rlv and rlv > 0 then lvParts[#lvParts + 1] = "Char Lv " .. tostring(rlv) .. "+" end
            if elv and elv > 0 then lvParts[#lvParts + 1] = "Equip Lv " .. tostring(elv) end
            if #lvParts > 0 then
                skParts[#skParts + 1] = "(" .. table.concat(lvParts, " | ") .. ")"
            end
            out.lines[#out.lines + 1] = mutedHex .. "  Skill:|r " .. textHex .. table.concat(skParts, " ") .. "|r"
        end

        local sfID = crec.spellFocusID or crec.sf
        local station = (sfID and h and h.SPELL_FOCUS_INFO) and h.SPELL_FOCUS_INFO[sfID] or nil
        if type(station) == "table" and station.name then
            if station.camp then
                out.lines[#out.lines + 1] = mutedHex .. "  Station:|r " .. textHex .. station.name .. " (Camp: 15m active / 60m CD; FG 3/3: 45m)|r"
                out.pills[#out.pills + 1] = { "warning", DA.truncateText(station.name, 18) }
            else
                out.lines[#out.lines + 1] = mutedHex .. "  Station:|r " .. textHex .. station.name .. "|r"
                out.pills[#out.pills + 1] = { "neutral", DA.truncateText(station.name, 18) }
            end
        end

        local tools, seenTool = {}, {}
        local function addTool(nm)
            if type(nm) == "string" and nm ~= "" and not seenTool[nm] then
                seenTool[nm] = true
                tools[#tools + 1] = nm
            end
        end
        local tc = crec.reqToolCats or crec.tcat
        if type(tc) == "number" then
            addTool(h and h.CRAFT_TOOL_NAMES and h.CRAFT_TOOL_NAMES[tc])
        elseif type(tc) == "table" then
            for _, cid in ipairs(tc) do
                addTool(h and h.CRAFT_TOOL_NAMES and h.CRAFT_TOOL_NAMES[cid])
            end
        end
        if crec.rod and h and h.MP and h.MP.ENCHANTING_RODS and h.MP.ENCHANTING_RODS[crec.rod] then
            addTool(h.MP.ENCHANTING_RODS[crec.rod].name)
        end
        if crec.toolItemID and h and h.ItemName then
            addTool(h.ItemName(crec.toolItemID))
        end
        if #tools > 0 then
            out.lines[#out.lines + 1] = mutedHex .. "  Tools:|r " .. textHex .. table.concat(tools, ", ") .. "|r"
        end

        if crec.spec and h and h.MP and h.MP.PROF_SPECS and h.MP.PROF_SPECS[crec.spec] then
            local spName = h.MP.PROF_SPECS[crec.spec].name
            if spName and spName ~= "" then
                out.lines[#out.lines + 1] = mutedHex .. "  Specialization:|r " .. textHex .. spName .. "|r"
                out.pills[#out.pills + 1] = { "purple", DA.truncateText(spName, 18) }
            end
        end

        local repDisplay = DA.formatRepLabel(r or {}, crec)
        local fav = tonumber(crec.favorCost) or 0
        if repDisplay or fav > 0 then
            local repParts = {}
            if repDisplay then repParts[#repParts + 1] = repDisplay end
            if fav > 0 then repParts[#repParts + 1] = tostring(fav) .. " Favor" end
            out.lines[#out.lines + 1] = mutedHex .. "  Reputation:|r " .. textHex .. table.concat(repParts, " | ") .. "|r"
        end

        local cdStr = (r and r.cdText and r.cdText ~= "" and r.cdText ~= "-") and DA.stripCodes(r.cdText) or nil
        if not cdStr and tonumber(crec.cd) and tonumber(crec.cd) > 0 then
            cdStr = DA.formatCycleSec(tonumber(crec.cd), false)
        end
        if cdStr then
            out.lines[#out.lines + 1] = mutedHex .. "  Cooldown:|r " .. textHex .. cdStr .. "|r"
        end

        return out
    end

    local function renderTargetBody(target, preserveScroll, restoreOpts)
        local h = H() or host
        local a = app()
        local pal = DA.daPal()
        local econKey, econInfo = DA.getActiveEcon()

        state.dirtyThemeRender = false
        state._qrCachedIDs = nil
        state.deBD = nil
        state._deBDCheckedTarget = nil
        state._deBDCheckedItemID = nil
        state.lastCurrencyRev = (h and h.Theme and h.Theme.GetCurrencyRevision and h.Theme.GetCurrencyRevision()) or 0
        state.lastDrillSection = nil
        state.sectionAnchorY = {}
        local win = (db().quickLookWindow == "24h") and "24h" or "7d"
        state.window = win
        state.target = target
        local kind = target.kind or "recipe"
        local itemID = DA.getTargetItemID(target)

        local r = target.row or {}
        local rec = target.recipe or r.recipe
        local applyAHCut = not _G.MerchantMasterDB or _G.MerchantMasterDB.applyAHCut ~= false
        local ahCutRate = DA.resolveAHCut(applyAHCut, econKey)
        local priceVer = (h and h.GetPriceDataRevision and h.GetPriceDataRevision()) or (h and h.priceCacheEpoch) or 0
        local dRef = db()
        local tCtx = target.context
        local routeSig = tostring((tCtx and tCtx.subCraftMode) or dRef.subCraftMode or "smart") .. "|"
            .. tostring((a and a._subCraftOverrideEpoch) or 0) .. "|"
            .. tostring((tCtx and tCtx.crateMode) or dRef.crateMode or "cheapest") .. "|"
            .. tostring((tCtx and tCtx.writMode) or dRef.writMode or "cheapest") .. "|"
            .. tostring((tCtx and tCtx.forgedMode) or dRef.forgedMode or "self_funded")
        local dualCacheKey = tostring(kind) .. "|" .. tostring(itemID or 0) .. "|"
            .. tostring(rec and rec.spellID or 0) .. "|" .. tostring(econKey or "") .. "|"
            .. tostring(priceVer) .. "|" .. tostring(applyAHCut) .. "|" .. tostring(ahCutRate) .. "|" .. routeSig

        local qlData, ql24, ql7d
        local craftRow, craftRec, hasCraftBreakdown = nil, nil, false
        if kind == "recipe" or kind == "item" then
            local dualTbl
            qlData, craftRow, craftRec, dualTbl = DA.resolveCraftBundle(target, itemID, econKey, win, applyAHCut)
            if qlData and craftRec then
                hasCraftBreakdown = true
                ql24 = dualTbl and dualTbl.ql24
                ql7d = dualTbl and dualTbl.ql7d
            else
                qlData = DA.buildItemDeepData(target, itemID, econKey)
            end
        elseif h and h.RecipeStats and h.RecipeStats.BuildQuickLook and target.row then
            local function buildForWin(w)
                local ctx = {}
                for k, v in pairs(target.context or {}) do ctx[k] = v end
                ctx.kind = kind
                ctx.window = w
                return h.RecipeStats.BuildQuickLook(target.row, ctx)
            end
            if state.qlDualCache and state.qlDualCache.key == dualCacheKey then
                ql24 = state.qlDualCache.ql24
                ql7d = state.qlDualCache.ql7d
                if win == "24h" then
                    if not ql24 then ql24 = buildForWin("24h"); state.qlDualCache.ql24 = ql24 end
                    qlData = ql24
                else
                    if not ql7d then ql7d = buildForWin("7d"); state.qlDualCache.ql7d = ql7d end
                    qlData = ql7d
                end
            else
                ql24 = buildForWin("24h")
                ql7d = buildForWin("7d")
                state.qlDualCache = { key = dualCacheKey, ql24 = ql24, ql7d = ql7d }
                qlData = (win == "24h") and ql24 or ql7d
            end
        end
        if not qlData and itemID then
            qlData = DA.buildItemDeepData(target, itemID, econKey)
        end
        state.data = qlData

        local cr = craftRow or r
        local crec = craftRec or rec
        state.craftRec = crec

        local title = DA.getTargetTitle(target, qlData)
        local icon = DA.getTargetIcon(target, qlData)
        state.titleText = title

        -- Header
        if state.emptyCard then state.emptyCard:Hide() end
        if state.macroStrip then
            local rmm = h and h.RealmMarketModel
            local ms = (rmm and rmm.GetDeepAnalysisMacroSummary) and rmm.GetDeepAnalysisMacroSummary(itemID, econKey) or nil
            local hideEmptyFallback = (ms and ms.isFallback == true and (tonumber(ms.lots) or 0) <= 0)
            if ms and ms.hasData and not hideEmptyFallback then
                local palM = daPal()
                local plainMood, _, dCol = DA.resolveMacroMood(ms, palM)
                if state.macroStrip.dotTex then
                    state.macroStrip.dotTex:SetVertexColor(dCol[1], dCol[2], dCol[3], 1.0)
                end
                local segLabel = (ms.fallbackToAll == true) and "All Realm" or tostring(ms.segLabel or "All Realm")
                state.macroStrip._segKey = (ms.fallbackToAll == true) and "all" or (ms.segKey or "all")
                state.macroStrip._macroSummary = ms
                if state.macroStrip.textFs then
                    local hexCol = string.format("%02x%02x%02x", math.floor(dCol[1] * 255 + 0.5), math.floor(dCol[2] * 255 + 0.5), math.floor(dCol[3] * 255 + 0.5))
                    state.macroStrip.textFs:SetText(string.format(
                        "%s%s: Index %.1f (%s)  |  Lots %s  |  Sold ~%.1f/h  |  |cff%s%s|r",
                        segLabel,
                        ms.isFallback and " [Live Scan]" or "",
                        tonumber(ms.idx) or 100,
                        tostring(ms.pReg or "Normal"),
                        num(ms.lots or 0),
                        tonumber(ms.vel) or 0,
                        hexCol,
                        plainMood
                    ))
                end
                state.macroStrip:Show()
            else
                state.macroStrip:Hide()
            end
            DA.syncBodyTopOffset()
        end
        if state.scrollFrame then state.scrollFrame:Show() end
        DeepAnalysis.CloseItemSearchDrop()
        local hdr = state.header
        local isTargetEnchant = (crec and crec.isEnchant == true) or (cr and cr.isEnchant == true)
            or (r and r.isEnchant == true) or (rec and rec.isEnchant == true) or false
        local isTargetBoP = (crec and crec.bop == true) or (rec and rec.bop == true)
            or (cr and cr.isBoP == true) or (r and r.isBoP == true)
            or (itemID and itemID > 0 and h and h.ITEM_BOP and h.ITEM_BOP[itemID] == true) or false
        local isTargetUnsellable = (crec and crec.sellable == false) or (rec and rec.sellable == false)
            or (cr and cr.sellable == false) or (r and r.sellable == false)
            or (itemID and itemID > 0 and h and h.IsItemSellable and h.IsItemSellable(itemID, crec and crec.sellable, isTargetEnchant) == false)
            or false
        local isRestrictedTarget = isTargetBoP or isTargetUnsellable or isTargetEnchant
        state.targetCanSearchAH = (itemID ~= nil and itemID > 0) and (not isRestrictedTarget)
        state.targetCanAddCart = not (kind == "item" and isRestrictedTarget)

        -- Right action buttons
        if kind == "writ" then
            hdr.addBtn._fullLabel = "+ Queue Writ"
            hdr.addBtn._compactLabel = "+ Writ"
        elseif kind == "forged" then
            hdr.addBtn._fullLabel = "+ Queue Forged"
            hdr.addBtn._compactLabel = "+ Forged"
        else
            local curQty = (kind == "recipe" and target.row and a and a.getRecipeShoppingQty and a.getRecipeShoppingQty(target.row)) or 0
            hdr.addBtn._fullLabel = curQty > 0 and ("+ Add (" .. tostring(curQty) .. ")") or "+ Add to Cart"
            hdr.addBtn._compactLabel = curQty > 0 and ("+ (" .. tostring(curQty) .. ")") or "+ Cart"
        end
        hdr.addBtn:SetText(hdr.addBtn._fullLabel)

        local srcInfo = qlData and (qlData.scrollInfo or qlData.sourceInfo)
        state.wowheadCA = srcInfo and srcInfo.wowheadCA or nil
        local hasWowhead = (srcInfo and srcInfo.wowheadURL and srcInfo.wowheadURL ~= "") and true or false
        hdr.wowheadBtn:SetShown(hasWowhead)
        DA.syncHeaderMode(true)
        DA.paintReturnButton()
        hdr.icon:SetTexture(icon)
        hdr.titleFs:SetText(title)
        hdr.subtitleFs:SetText(DA.buildSubtitle(target, qlData, craftRow, craftRec))
        DA.syncFavButton()

        -- Gather shared market metrics for KPIs + right cards
        local dep24 = (itemID and h and h.GetAHListingDeposit) and h.GetAHListingDeposit(itemID, 3, 1, nil, econKey) or (qlData and qlData.dep24)
        local vendorFloor = (itemID and h and h.GetVendorSellPrice) and h.GetVendorSellPrice(itemID) or (qlData and qlData.vendorSell)
        local snapPrice, snapRec = nil, nil
        if itemID and h and h.QueryLocalSnapshot then
            snapPrice, snapRec = h.QueryLocalSnapshot(itemID, econKey)
        end
        local sellerInfo = (itemID and h and h.SellerStats and h.SellerStats.Get)
            and h.SellerStats.Get(itemID, econKey)
            or { status = "unavailable", display = "n/a", reason = "No seller search recorded." }
        local ownedOut = DA.getOwnedTotal(itemID)
        local scrollID = (qlData and qlData.scrollID) or (crec and crec.recipeItemID)
        local ownedScroll = (hasCraftBreakdown and scrollID and scrollID > 0) and DA.getOwnedTotal(scrollID) or 0
        local md = r.marketDemand or (qlData and qlData.marketDemand)
            or (itemID and h and h.GetMultiSourceDemand and h.GetMultiSourceDemand(itemID, econKey))
        local mdPrimary = md and (md.effectiveDailySold ~= nil and tonumber(md.effectiveDailySold)
            or (md.dailySold ~= nil and tonumber(md.dailySold) or nil)) or nil
        local canonRec = (itemID and h and h.GetCanonicalItemPrice) and h.GetCanonicalItemPrice(itemID, econKey) or nil
        local val7d = (itemID and h and h.GetItemMarketValue7d) and h.GetItemMarketValue7d(itemID, econKey) or nil
        local liveSpot = (canonRec and canonRec.price)
            or (not (canonRec and canonRec.isAbsent) and itemID and h and h.GetItemMarketPrice and h.GetItemMarketPrice(itemID))
            or nil
        local liveListed = (canonRec and canonRec.listed ~= nil and canonRec.listed)
            or (itemID and h and h.GetNumListed and h.GetNumListed(itemID))
            or (qlData and qlData.liveListed) or r.listed
        local liveSales = mdPrimary
        if liveSales == nil then liveSales = (qlData and qlData.liveSalesPerDay) or r.salesPerDay or DA.resolveDemandRate(md) end
        local demandInfo = (qlData and qlData.demandInfo) or r.demand
        local heatLabel = demandInfo and DA.stripCodes(demandInfo.heatShort or demandInfo.heatBadge or demandInfo.stateLabel or "") or "No signal"
        local salesSrc = DA.resolveDemandSource(md) or (qlData and qlData.salesSource) or r.demandSource or r.salesScope or r.salesSource or "Market"

        local hmFetched, hmCached = false, nil
        local function getRenderHeatmap()
            if not hmFetched then
                hmFetched = true
                hmCached = (itemID and h and h.Pricing and type(h.Pricing.GetItemHeatmap) == "function")
                    and h.Pricing.GetItemHeatmap(itemID, econKey) or nil
            end
            return hmCached
        end

        -- Row 1: 5 KPI Cards
        local hasSnaps = DA.hasSnapshotUI()
        local isTurnIn = (kind == "writ" or kind == "crate" or kind == "forged")
        local craftMade, craftIsPerCraft, craftCostVal, craftProfitVal = 1, false, nil, nil
        local k1, k2, k3, k4, k5 = state.kpiCards[1], state.kpiCards[2], state.kpiCards[3], state.kpiCards[4], state.kpiCards[5]
        if hasCraftBreakdown then
            local made = math.max(1, tonumber(qlData and qlData.made or cr.numMade or (crec and crec.numMade)) or 1)
            local crIsPerCraft = DA.isPerCraftRow(cr)
            local profitVal = (tonumber(cr.profit) and (crIsPerCraft and tonumber(cr.profit) or (tonumber(cr.profit) * made))) or (qlData and qlData.net and qlData.net.last)
            local costVal = DA.resolveBatchCraftCost(cr, made, qlData)
            craftMade, craftIsPerCraft, craftCostVal, craftProfitVal = made, crIsPerCraft, costVal, profitVal
            local rowSpot = tonumber(cr.unitAH or cr.ahPrice or cr.targetPrice)
            local sellVal
            if cr.usedVendorFloor == true then
                sellVal = tonumber(cr.ahValue) or (vendorFloor and vendorFloor > 0 and vendorFloor) or rowSpot
            elseif cr.isCustomPrice == true then
                sellVal = tonumber(cr.ahValue or cr.unitAH or cr.ahPrice or cr.targetPrice)
            else
                sellVal = liveSpot or rowSpot or (not (canonRec and canonRec.isAbsent) and qlData and qlData.output and qlData.output.last) or nil
            end
            local marginPct = (profitVal ~= nil)
                and (((costVal and costVal > 0) and (profitVal / costVal * 100)) or tonumber(cr.marginPct))
                or nil
            k1.titleFs:SetText("NET PROFIT / CRAFT")
            k1.valueFs:SetText(DA.daMoney(profitVal, true))
            k1._valColorKey = (profitVal and profitVal > 0) and "accentGreen" or ((profitVal and profitVal < 0) and "accentRed" or "text")
            k1._daAccentKey = (profitVal and profitVal > 0) and "green" or ((profitVal and profitVal < 0) and "red" or "gold")
            DA.setTextColor(k1.valueFs, pal[k1._valColorKey] or pal.text)
            k1.subFs:SetText("Margin " .. (marginPct and DA.daPct(marginPct, false) or "-")
                .. " · AH " .. (applyAHCut and DA.formatCutPct(ahCutRate) or "Off")
                .. " · Dep " .. (dep24 and DA.daMoney(dep24) or "-"))

            k2.titleFs:SetText("SELL PRICE")
            k2.valueFs:SetText(DA.daMoney(sellVal, false))
            k2._valColorKey = "text"
            DA.setTextColor(k2.valueFs, pal.text)
            if hasSnaps then
                local snapVal = (snapRec and snapRec.marketValue) or snapPrice
                k2.subFs:SetText("Vendor " .. (vendorFloor and DA.daMoney(vendorFloor) or "-")
                    .. " · Snap " .. (snapVal and DA.daMoney(snapVal) or "-"))
            else
                k2.subFs:SetText("Vendor " .. (vendorFloor and DA.daMoney(vendorFloor) or "-")
                    .. " · Live AH")
            end

            k3.titleFs:SetText("CRAFT COST")
            k3.valueFs:SetText(DA.daMoney(costVal, false))
            k3._valColorKey = "text"
            DA.setTextColor(k3.valueFs, pal.text)
            local costPct = qlData and qlData.cost and qlData.cost.pct
            local reagCount = qlData and qlData.movers and #qlData.movers or (crec and crec.reagents and #crec.reagents or 0)
            k3.subFs:SetText(win .. " " .. (costPct and DA.daPct(costPct, true) or "-")
                .. " · " .. tostring(reagCount) .. (reagCount == 1 and " reagent" or " reagents"))
        elseif kind == "writ" or kind == "crate" or kind == "forged" then
            local kpis = (qlData and qlData.kpis) or {}
            local netVal = (kpis[1] and kpis[1].value) or (qlData and qlData.net and qlData.net.last)
            local refundVal = (kpis[2] and kpis[2].value) or 0
            local scrollVal = qlData and qlData.scrollCost
            k1.titleFs:SetText((kpis[1] and kpis[1].label or "NET COST"):upper())
            k1.valueFs:SetText(DA.daMoney(netVal, false))
            k1._valColorKey = "text"
            k1._daAccentKey = "gold"
            DA.setTextColor(k1.valueFs, pal.text)
            k1.subFs:SetText(DA.stripCodes((kpis[1] and kpis[1].sub) or ("Mode: " .. tostring(qlData and qlData.meta and qlData.meta.mode or "-"))))

            k2.titleFs:SetText(kind == "writ" and "WRIT SCROLL" or "EMPTY CRATE")
            k2.valueFs:SetText(DA.daMoney(scrollVal, false))
            k2._valColorKey = "text"
            DA.setTextColor(k2.valueFs, pal.text)
            k2.subFs:SetText("Refund +" .. DA.daMoney(refundVal, false))

            k3.titleFs:SetText("COMPONENT COST")
            local compVal = qlData and qlData.cost and qlData.cost.last
            k3.valueFs:SetText(DA.daMoney(compVal, false))
            k3._valColorKey = "text"
            DA.setTextColor(k3.valueFs, pal.text)
            local moverCount = qlData and qlData.movers and #qlData.movers or 0
            k3.subFs:SetText((kpis[3] and DA.stripCodes(kpis[3].sub) or win) .. " · " .. tostring(moverCount) .. " parts")
        else
            local livePrice = liveSpot or (not (canonRec and canonRec.isAbsent) and qlData and qlData.output and qlData.output.last) or nil
            k1.titleFs:SetText("MARKET PRICE")
            k1.valueFs:SetText(DA.daMoney(livePrice, false))
            k1._valColorKey = "text"
            k1._daAccentKey = "gold"
            DA.setTextColor(k1.valueFs, pal.text)
            k1.subFs:SetText("Dep 24h " .. (dep24 and DA.daMoney(dep24) or "-") .. " · " .. (econInfo and econInfo.label or "Active AH"))

            if hasSnaps then
                local snapVal = (snapRec and snapRec.marketValue) or snapPrice
                local snapMin = snapRec and snapRec.minBuyout
                k2.titleFs:SetText("SNAPSHOT & VENDOR")
                k2.valueFs:SetText(DA.daMoney(snapVal, false))
                k2._valColorKey = "text"
                DA.setTextColor(k2.valueFs, pal.text)
                k2.subFs:SetText("Vendor " .. (vendorFloor and DA.daMoney(vendorFloor) or "-")
                    .. " · Min " .. (snapMin and DA.daMoney(snapMin) or "-"))

                local hmLocal = getRenderHeatmap()
                local ov = hmLocal and hmLocal.overall
                k3.titleFs:SetText("WEEKLY AVERAGE")
                k3.valueFs:SetText(DA.daMoney(ov and ov.avgPrice or livePrice, false))
                k3._valColorKey = "text"
                DA.setTextColor(k3.valueFs, pal.text)
                k3.subFs:SetText(ov and ("CV " .. DA.daPct(ov.cvPct, false) .. " · " .. DA.daNum(ov.totalSamples) .. " samples")
                    or "No 7x24 snapshot range yet")
            else
                k2.titleFs:SetText("VENDOR & DEPOSIT")
                k2.valueFs:SetText(DA.daMoney(vendorFloor, false))
                k2._valColorKey = "text"
                DA.setTextColor(k2.valueFs, pal.text)
                k2.subFs:SetText("24h Dep " .. (dep24 and DA.daMoney(dep24) or "-") .. " · Live AH")

                local obsCount = qlData and qlData.output and qlData.output.count or 0
                k3.titleFs:SetText("LIVE AH HISTORY")
                k3.valueFs:SetText(DA.daMoney(livePrice, false))
                k3._valColorKey = "text"
                DA.setTextColor(k3.valueFs, pal.text)
                k3.subFs:SetText(obsCount > 0 and (DA.daNum(obsCount) .. " scan points · Live AH")
                    or "Scan AH to build history")
            end
        end

        k4.titleFs:SetText("SALES / DAY")
        k4.valueFs:SetText(DA.daRate(liveSales))
        k4._valColorKey = (liveSales and liveSales > 0) and "textBlue" or "text"
        local k4T = DA.daTheme()
        local k4CustomDark = (pal and pal.mode ~= "light") and (k4T and k4T.IsCustomSkin and k4T.IsCustomSkin())
        local k4Col = (k4CustomDark and k4._valColorKey == "textBlue")
            and { 0.38, 0.82, 1.00, 1.0 }
            or (pal[k4._valColorKey] or pal.text)
        DA.setTextColor(k4.valueFs, k4Col)
        k4.subFs:SetText(heatLabel .. " · " .. salesSrc)

        k5.titleFs:SetText("COMPETITION")
        k5.valueFs:SetText(liveListed ~= nil and (DA.daNum(liveListed) .. " listed") or "No AH count")
        k5._valColorKey = "text"
        DA.setTextColor(k5.valueFs, pal.text)
        local ownSub = "Own " .. DA.daNum(ownedOut) .. (ownedScroll > 0 and (" · Scrolls " .. DA.daNum(ownedScroll)) or "")
        k5.subFs:SetText("Sellers " .. tostring(sellerInfo.display or "n/a") .. " · " .. ownSub)

        -- Row 1.5: Dual Side-by-Side 24h & 7d Charts Strip (DA.chartsRow)
        local series24, series7d = {}, {}
        local pct24, pct7d = nil, nil
        local title24, title7d = "24h Price Trend", "7d Price Trend"
        if kind == "item" and not hasCraftBreakdown then
            series24, pct24, series7d, pct7d = DA.buildItemChartSeries(itemID, econKey)
            title24 = "24h Market Price"
            title7d = "7d Market Price"
        else
            local q24Src = ql24 or ((qlData and qlData.window == "24h") and qlData or nil)
            local q7dSrc = ql7d or ((qlData and qlData.window == "7d") and qlData or nil)
            series24 = DA.extractDualChartSeries(q24Src, kind) or {}
            series7d = DA.extractDualChartSeries(q7dSrc, kind) or {}
            pct24 = (q24Src and ((q24Src.output and q24Src.output.pct) or (q24Src.cost and q24Src.cost.pct))) or nil
            pct7d = (q7dSrc and ((q7dSrc.output and q7dSrc.output.pct) or (q7dSrc.cost and q7dSrc.cost.pct))) or nil
            if kind == "item" and (DA.countMaxPoints(series24) < 2 or DA.countMaxPoints(series7d) < 2) then
                local i24, ip24, i7d, ip7d = DA.buildItemChartSeries(itemID, econKey)
                if DA.countMaxPoints(series24) < 2 and DA.countMaxPoints(i24) >= 2 then series24, pct24 = i24, ip24 end
                if DA.countMaxPoints(series7d) < 2 and DA.countMaxPoints(i7d) >= 2 then series7d, pct7d = i7d, ip7d end
            end
            local hasDual24 = (#series24 >= 2)
            local hasDual7d = (#series7d >= 2)
            if isTurnIn then
                title24 = hasDual24 and "24h Net vs Component Cost" or "24h Net Cost"
                title7d = hasDual7d and "7d Net vs Component Cost" or "7d Net Cost"
            else
                title24 = hasDual24 and "24h Price vs Cost" or (kind == "item" and "24h Market Price" or "24h Trend")
                title7d = hasDual7d and "7d Price vs Cost" or (kind == "item" and "7d Market Price" or "7d Trend")
            end
        end
        local pts24 = DA.countMaxPoints(series24)
        local pts7d = DA.countMaxPoints(series7d)
        state.charts24Pts = pts24
        state.charts7dPts = pts7d

        local liveRefPrice = (hasCraftBreakdown and not cr.isCustomPrice and not cr.usedVendorFloor and liveSpot)
            or (hasCraftBreakdown and tonumber(cr.unitAH or cr.ahPrice or cr.targetPrice))
            or liveSpot
            or (not (canonRec and canonRec.isAbsent) and qlData and qlData.output and tonumber(qlData.output.last))
            or (not (canonRec and canonRec.isAbsent) and snapPrice)
        local dualSummaryPrefix = isTurnIn and "Net / Parts  " or "Sell / Cost  "
        if pts24 >= 2 or pts7d >= 2 then
            state.chartsCollapsed = false
            local mainW = DA.resolveViewportSize(nil, nil)
            local contentW = math.max(480, math.floor(mainW - 18))
            local _, _, _, w24, w7 = DA.computeChartStripGeometry(contentW)
            if state.chart24h and state.chart24h.Layout then
                state.chart24h:Layout(w24, 152, true)
            end
            if state.chart7d and state.chart7d.Layout then
                state.chart7d:Layout(w7, 152, true)
            end
            if state.chart24h then
                if state.chart24h.SetAlpha then state.chart24h:SetAlpha(win == "24h" and 1.0 or 0.72) end
                if pts24 >= 2 then
                    local sum24 = (pct24 ~= nil and DA.daPct(pct24, true) or (tostring(pts24) .. " pts"))
                    if #series24 >= 2 then sum24 = dualSummaryPrefix .. sum24 end
                    state.chart24h:SetData(series24, {
                        title = (win == "24h") and (title24 .. " (Selected)") or title24,
                        summary = sum24,
                        preserveColor = true,
                        preserveOrder = true,
                    })
                else
                    state.chart24h:SetData({}, {
                        title = (win == "24h") and (title24 .. " (Selected)") or title24,
                        emptyText = "Need 2+ AH scans for 24h trend",
                    })
                end
            end
            if state.chart7d then
                if state.chart7d.SetAlpha then state.chart7d:SetAlpha(win == "7d" and 1.0 or 0.72) end
                if pts7d >= 2 then
                    local sum7d = (pct7d ~= nil and DA.daPct(pct7d, true) or (tostring(pts7d) .. " pts"))
                    if #series7d >= 2 then sum7d = dualSummaryPrefix .. sum7d end
                    state.chart7d:SetData(series7d, {
                        title = (win == "7d") and (title7d .. " (Selected)") or title7d,
                        summary = sum7d,
                        preserveColor = true,
                        preserveOrder = true,
                    })
                else
                    state.chart7d:SetData({}, {
                        title = (win == "7d") and (title7d .. " (Selected)") or title7d,
                        emptyText = "Need 2+ daily scans for 7d trend",
                    })
                end
            end
        else
            state.chartsCollapsed = true
            if state.chart24h then state.chart24h:Clear() end
            if state.chart7d then state.chart7d:Clear() end
            if state.baselineCard then
                state.baselineCard.stripFs:SetText(
                    "Vendor Floor " .. DA.daMoney(vendorFloor, false)
                    .. " -> Live AH " .. DA.daMoney(liveRefPrice, false)
                    .. " -> 24h Deposit " .. DA.daMoney(dep24, false)
                )
                state.baselineCard.hintFs:SetText("Run 2+ AH scans over time to plot 24h & 7d trends")
            end
        end

        -- Row 2: Concept B Split Timing Drawer (only when snapshots / snapshot extension active)
        if hasSnaps then
            if state.ensureTimingDrawer then state.ensureTimingDrawer() end
            if state.timingDrawer and state.timingDrawer.SetItem then
                local df = state.timingDrawer.frame or state.timingDrawer
                if df and df.Show then df:Show() end
                if state.timingDrawer.Layout then
                    local mainW = DA.resolveViewportSize(nil, nil)
                    local drawerW = math.max(480, math.floor(mainW - 18))
                    state.timingDrawer:Layout(drawerW, 415, true)
                end
                local hm = getRenderHeatmap()
                state.timingDrawer:SetItem(itemID, hm, qlData, econKey)
            end
        else
            if state.timingDrawer then
                local df = state.timingDrawer.frame or state.timingDrawer
                if df and df.Hide then df:Hide() end
            end
        end

        -- Row 2.5 (optional): Proposal A Vendor Yield & Material Buy Caps Card
        local vc = state.vcCard
        state.vcRow = nil
        state.vcCapUsed = 0
        state.vcHistBuckets = {}
        state.vcHistMaxCount = 0
        local loMade = tonumber(cr.minMade or (crec and crec.numMade) or 1) or 1
        local hiMade = tonumber(cr.maxMade or (crec and crec.numMade) or 1) or 1
        local ys = (crec and crec.spellID and ns.Store and ns.Store.GetCraftYieldStats)
            and ns.Store.GetCraftYieldStats(crec.spellID) or nil
        if hasCraftBreakdown and crec then
            if h and h.ResolveRecipeYieldRange then
                local rLo, rHi = h.ResolveRecipeYieldRange(crec)
                if rLo and rHi then loMade, hiMade = rLo, rHi end
            end
            if type(ys) == "table" and tonumber(ys.minSeen) and ys.minSeen > 0 and crec.prof ~= "cooking" then
                loMade = math.min(loMade, math.floor(ys.minSeen + 0.5))
            end
            if type(ys) == "table" and tonumber(ys.maxSeen) and ys.maxSeen > 0 and crec.prof ~= "cooking" then
                hiMade = math.max(hiMade, math.floor(ys.maxSeen + 0.5))
            end
            local vcSig = tostring(priceVer) .. "|" .. tostring(econKey or "") .. "|" .. routeSig .. "|"
                .. tostring(dRef.vendorCrafterYieldMode or "auto") .. "|"
                .. tostring(dRef.vendorCrafterMasterChef) .. "|"
                .. tostring(dRef.vendorCrafterBartering) .. "|"
                .. tostring(dRef.vendorCrafterHonored)
            local canReuseVc = cr and cr.avgVendor ~= nil and cr.avgDE == nil
                and (cr.moat ~= nil or cr.reagentBuyCaps ~= nil or cr.yieldSource ~= nil)
                and (cr._daVcSig == nil or cr._daVcSig == vcSig)
            local vcRow = canReuseVc and cr or nil
            if vcRow then
                vcRow._daVcSig = vcSig
            elseif h and h.VendorCrafterModel and h.VendorCrafterModel.EvaluateRecipe then
                vcRow = h.VendorCrafterModel.EvaluateRecipe(crec, {
                    economy = econKey,
                    subCraftMode = dRef.subCraftMode or "smart",
                    subCraftOverrides = dRef.subCraftOverrides,
                    yieldMode = dRef.vendorCrafterYieldMode or "auto",
                    masterChefMode = dRef.vendorCrafterMasterChef,
                    barteringMode = dRef.vendorCrafterBartering,
                    honoredDiscount = dRef.vendorCrafterHonored,
                    profMap = target.context and target.context.profMap,
                    ownedCounts = target.context and target.context.ownedCounts,
                }, nil, {})
                if vcRow then vcRow._daVcSig = vcSig end
            end
            local hasHist = (type(ys) == "table" and (tonumber(ys.casts) or 0) > 0)
            local isVar = (hiMade > loMade) or (vcRow and vcRow.isVariableYield == true)
            if vc and (vcRow ~= nil or isVar or hasHist) then
                state.vcRow = vcRow
                local src = (vcRow and vcRow.yieldSource) or (hasHist and "measured" or (isVar and "uniform" or "fixed"))
                local badgeTxt, badgeKey
                if hasHist and src == "measured" then
                    badgeTxt = string.format("Measured Ledger Avg (%.2fx, %d casts)", ys.avg or 0, ys.casts or 0)
                    badgeKey = "accentGreen"
                elseif isVar then
                    badgeTxt = (src == "min")
                        and string.format("Conservative Min (%d-%dx range)", loMade, hiMade)
                        or string.format("Uniform Midpoint (%d-%dx%s)", loMade, hiMade, hasHist and string.format(" · %d/10 casts", ys.casts or 0) or "")
                    badgeKey = "textBlue"
                else
                    badgeTxt = hasHist and string.format("Ledger Measured (%d casts)", ys.casts or 0) or "Vendor Arbitrage Active"
                    badgeKey = "accentGreen"
                end
                vc._badgeColKey = badgeKey
                vc.badgeFs:SetText(badgeTxt)
                DA.setTextColor(vc.badgeFs, pal[badgeKey] or pal.accentGreen or pal.text)

                if vcRow then
                    local costTxt = DA.daMoney(vcRow.craftCost, false)
                    local minTxt = DA.daMoney(vcRow.minVendor, false) .. " (" .. DA.daMoney(vcRow.minProfit, true) .. ")"
                    local avgTxt = DA.daMoney(vcRow.avgVendor, false) .. " (" .. DA.daMoney(vcRow.avgProfit, true) .. ")"
                    local maxTxt = DA.daMoney(vcRow.maxVendor, false) .. " (" .. DA.daMoney(vcRow.maxProfit, true) .. ")"
                    local capCrafts = (vcRow.profitableCrafts == math.huge) and "Inf"
                        or (vcRow.profitableCrafts and (DA.daNum(vcRow.profitableCrafts) .. "x") or "-")
                    local capProf = (vcRow.totalProfitCap == math.huge) and "Unlimited" or DA.daMoney(vcRow.totalProfitCap, true)
                    vc.spreadFs:SetText(string.format("Craft %s  ·  Min %s  ·  Avg %s  ·  Max %s  ·  Optimal %s (%s)",
                        costTxt, minTxt, avgTxt, maxTxt, capCrafts, capProf))
                else
                    local vSell = vendorFloor or (h and h.GetVendorSellPrice and h.GetVendorSellPrice(itemID)) or 0
                    vc.spreadFs:SetText(string.format("Output %d-%dx  ·  Vendor %s ea (%s .. %s/craft)  ·  Vendor sell below AH cost",
                        loMade, hiMade, DA.daMoney(vSell, false), DA.daMoney(loMade * vSell, false), DA.daMoney(hiMade * vSell, false)))
                end

                local capEntries = {}
                if vcRow and type(vcRow.moat) == "table" and type(vcRow.moat.reagents) == "table" then
                    for _, rg in ipairs(vcRow.moat.reagents) do
                        if type(rg) == "table" and not rg.isVendor and tonumber(rg.itemID) and rg.itemID > 0 then
                            capEntries[#capEntries + 1] = {
                                itemID = rg.itemID,
                                name = rg.name,
                                qty = rg.qty or 1,
                                maxBuy = rg.maxProfitableUnitPrice or rg.unitCost,
                                breakEven = rg.breakEvenPrice,
                                wall = rg.wallUnitPrice,
                            }
                        end
                    end
                elseif vcRow and type(vcRow.reagentBuyCaps) == "table" then
                    local recQtyByID = {}
                    if crec and type(crec.reagents) == "table" then
                        for _, rr in ipairs(crec.reagents) do
                            local rrid = tonumber(rr and (rr.itemID or rr.id or rr[1]))
                            local rrq = tonumber(rr and (rr.qty or rr.count or rr[2]))
                            if rrid and rrid > 0 and rrq and rrq > 0 then
                                recQtyByID[rrid] = (recQtyByID[rrid] or 0) + rrq
                            end
                        end
                    end
                    for rid, cp in pairs(vcRow.reagentBuyCaps) do
                        local numRid = tonumber(rid)
                        if numRid and numRid > 0 and type(cp) == "table" then
                            capEntries[#capEntries + 1] = {
                                itemID = numRid,
                                name = h and h.ItemName and h.ItemName(numRid) or ("Item #" .. tostring(numRid)),
                                qty = tonumber(cp.qty) or recQtyByID[numRid] or 1,
                                maxBuy = cp.maxBuyUnit,
                                breakEven = cp.breakEvenUnit,
                                wall = cp.wallUnit,
                            }
                        end
                    end
                    table.sort(capEntries, function(x, y) return tostring(x.name or "") < tostring(y.name or "") end)
                end

                local capUsed = 0
                for _, ce in ipairs(capEntries) do
                    capUsed = capUsed + 1
                    local crow = DA.ensureVcCapRow(capUsed)
                    local mid = tonumber(ce.itemID)
                    local mIcon = (mid and h and h.ItemIcon and h.ItemIcon(mid)) or (h and h.QUESTION_ICON) or 134400
                    local mName = ce.name or (mid and h and h.ItemName and h.ItemName(mid)) or "Reagent"
                    crow.itemID = mid
                    crow.itemName = mName
                    crow.itemIcon = mIcon
                    crow.clickable = (mid and mid > 0) and true or false
                    crow.icon:SetTexture(mIcon)
                    crow.nameFs:SetText(string.format("%s (%gx)", mName, tonumber(ce.qty) or 1))
                    DA.setTextColor(crow.nameFs, crow.clickable and DA.daLinkColor(pal) or pal.text)
                    local wallStr = (ce.wall and ce.wall > 0) and (" · Wall " .. DA.daMoney(ce.wall, false)) or ""
                    local beStr = (ce.breakEven and ce.breakEven > 0) and (" · BE " .. DA.daMoney(ce.breakEven, false)) or ""
                    crow.capFs:SetText("Max <= " .. DA.daMoney(ce.maxBuy, false) .. beStr .. wallStr)
                    local rawLiveP = mid and h and h.GetItemMarketPrice and h.GetItemMarketPrice(mid) or nil
                    local liveP = tonumber(rawLiveP)
                    if liveP and liveP <= 0 then liveP = nil end
                    local maxBuy = tonumber(ce.maxBuy)
                    if liveP == nil or maxBuy == nil then
                        crow._statusColKey = "textMuted"
                        crow.statusFs:SetText("-")
                    elseif maxBuy <= 0 or liveP > maxBuy then
                        crow._statusColKey = "accentRed"
                        crow.statusFs:SetText("OVER")
                    else
                        crow._statusColKey = "accentGreen"
                        crow.statusFs:SetText("OK")
                    end
                    DA.setTextColor(crow.statusFs, pal[crow._statusColKey] or pal.textMuted or pal.text)
                    crow:Show()
                end
                state.vcCapUsed = capUsed
                for i = capUsed + 1, #(state.vcCapRows or {}) do
                    state.vcCapRows[i]:Hide()
                end
                if capUsed == 0 then
                    vc.capEmptyFs:SetText((vcRow and vcRow.isAllVendor)
                        and "Vendor-only craft (unlimited NPC supply with Bartering/Honored discounts)."
                        or "No profitable vendor buy caps (vendor sell below current craft cost).")
                    vc.capEmptyFs:Show()
                else
                    vc.capEmptyFs:Hide()
                end

                local histTbl = (hasHist and type(ys.hist) == "table") and ys.hist
                    or (vcRow and type(vcRow.yieldHist) == "table" and vcRow.yieldHist) or nil
                local uAvg = (vcRow and vcRow.yieldUniformAvg) or ((loMade + hiMade) / 2)
                if hasHist and histTbl then
                    local bMin, bMax = loMade, hiMade
                    for k, cnt in pairs(histTbl) do
                        local kn = tonumber(k)
                        if kn and (tonumber(cnt) or 0) > 0 then
                            bMin = math.min(bMin, math.floor(kn + 0.5))
                            bMax = math.max(bMax, math.floor(kn + 0.5))
                        end
                    end
                    local buckets, maxCnt = {}, 0
                    if (bMax - bMin + 1) <= 12 then
                        for b = bMin, bMax do
                            local rawC = histTbl[b]
                            if rawC == nil then rawC = histTbl[tostring(b)] end
                            local c = tonumber(rawC) or 0
                            if c > maxCnt then maxCnt = c end
                            buckets[#buckets + 1] = { val = b, count = c }
                        end
                    else
                        local keys, seenKey = {}, {}
                        for k, cnt in pairs(histTbl) do
                            local kn = tonumber(k)
                            if kn and (tonumber(cnt) or 0) > 0 then
                                local b = math.floor(kn + 0.5)
                                if not seenKey[b] then
                                    seenKey[b] = true
                                    keys[#keys + 1] = b
                                end
                            end
                        end
                        table.sort(keys)
                        for idx = 1, math.min(12, #keys) do
                            local b = keys[idx]
                            local rawC = histTbl[b]
                            if rawC == nil then rawC = histTbl[tostring(b)] end
                            local c = tonumber(rawC) or 0
                            if c > maxCnt then maxCnt = c end
                            buckets[#buckets + 1] = { val = b, count = c }
                        end
                    end
                    state.vcHistBuckets = buckets
                    state.vcHistMaxCount = maxCnt
                    local peakCol = pal.accentGreen or pal.positive or { 0.18, 0.85, 0.45, 1 }
                    local baseBarCol = pal.mode == "light"
                        and { peakCol[1], peakCol[2], peakCol[3], 0.55 }
                        or { peakCol[1], peakCol[2], peakCol[3], 0.48 }
                    for i = 1, 12 do
                        local barSlot = vc.histBars[i]
                        local bSpec = buckets[i]
                        if barSlot and bSpec then
                            local isPeak = (maxCnt > 0 and bSpec.count == maxCnt)
                            barSlot._isPeak = isPeak
                            barSlot.countFs:SetText(tostring(bSpec.count))
                            barSlot.lblFs:SetText(tostring(bSpec.val) .. "x")
                            DA.setTextColor(barSlot.countFs, isPeak and peakCol or pal.textSecondary)
                            DA.setTextColor(barSlot.lblFs, pal.textMuted)
                            local col = isPeak and peakCol or baseBarCol
                            barSlot.barTex:SetColorTexture(col[1], col[2], col[3], col[4] or 1)
                        end
                    end
                    vc.histMetaFs:SetText(string.format("Avg %.2fx (%d) vs %.2fx uniform", ys.avg or 0, ys.casts or 0, uAvg))
                else
                    state.vcHistBuckets = {}
                    state.vcHistMaxCount = 0
                    vc.histMetaFs:SetText(string.format("Uniform %.2fx (0 casts)", uAvg))
                end

                vc:Show()
            elseif vc then
                vc:Hide()
            end
        elseif vc then
            vc:Hide()
        end

        -- Disenchanting Analysis Card (disenchantable gear + crafted items)
        local de = state.deCard
        local deTargetLink = target.link or cr.outputLink or (crec and crec.outputLink)
        local deChecked = (de ~= nil and itemID ~= nil and itemID > 0 and h ~= nil and type(h.GetItemDEBreakdown) == "function")
        local deBD = deChecked and h.GetItemDEBreakdown(itemID, deTargetLink, applyAHCut, nil, econKey) or nil
        if deChecked then
            state._deBDCheckedTarget = target
            state._deBDCheckedItemID = itemID
        else
            state._deBDCheckedTarget = nil
            state._deBDCheckedItemID = nil
        end
        if de and type(deBD) == "table" and type(deBD.outcomes) == "table" and #deBD.outcomes > 0 then
            local deRow = nil
            local hasNet = (deBD.netCopper ~= nil and deBD.netCopper > 0)
            if hasCraftBreakdown and crec and hasNet then
                local deSig = tostring(priceVer) .. "|" .. tostring(econKey or "") .. "|" .. routeSig .. "|"
                    .. (applyAHCut and "1" or "0") .. "|" .. tostring(ahCutRate) .. "|"
                    .. ((dRef.disenchantCrafterArcaneSalvager == true) and "1" or "0") .. "|"
                    .. tostring(dRef.disenchantCrafterBartering) .. "|"
                    .. tostring(dRef.disenchantCrafterHonored) .. "|"
                    .. tostring((h and h.GetDEObservationVersion and h.GetDEObservationVersion()) or 0)
                if cr and cr.avgDE ~= nil and type(cr.deOutcomes) == "table"
                    and (cr._daDeSig == nil or cr._daDeSig == deSig) then
                    deRow = cr
                    deRow._daDeSig = deSig
                elseif crec and h and h.DisenchantCrafterModel and h.DisenchantCrafterModel.EvaluateRecipe then
                    deRow = h.DisenchantCrafterModel.EvaluateRecipe(crec, {
                        economy = econKey,
                        applyAHCut = applyAHCut,
                        arcaneSalvager = (dRef.disenchantCrafterArcaneSalvager == true),
                        subCraftMode = dRef.subCraftMode or "smart",
                        subCraftOverrides = dRef.subCraftOverrides,
                        barteringMode = dRef.disenchantCrafterBartering,
                        honoredDiscount = dRef.disenchantCrafterHonored,
                        profMap = target.context and target.context.profMap,
                        ownedCounts = target.context and target.context.ownedCounts,
                    }, nil, {})
                    if deRow then deRow._daDeSig = deSig end
                end
            end
            state.deRow = deRow
            state.deBD = deBD

            local asActive = (db().disenchantCrafterArcaneSalvager == true)
            local deCutRate = (type(deBD.ahCutRate) == "number") and deBD.ahCutRate or ahCutRate
            local deMade = math.max(1, tonumber(qlData and qlData.made or cr.numMade or (crec and crec.numMade)) or 1)
            local craftC = (deRow and DA.resolveBatchCraftCost(deRow, deMade, nil))
                or (hasCraftBreakdown and DA.resolveBatchCraftCost(cr, deMade, qlData))
                or nil
            local deYield = (craftC ~= nil)
                and ((deRow and tonumber(deRow.effYield or deRow.yieldAvg)) or deMade)
                or 1
            if not deYield or deYield <= 0 then deYield = 1 end
            local function scaleDE(v)
                if v == nil then return nil end
                if deYield == 1 then return v end
                return math.floor(v * deYield + 0.5)
            end
            local unitBaseNetDE = hasNet and (deBD.netCopper or deBD.grossCopper) or nil
            local asEligibleDE = (deBD.hasSalvagerBonus ~= false)
            local unitAsDE = nil
            if hasNet then
                unitAsDE = deBD.asNetCopper
                if unitAsDE == nil and unitBaseNetDE ~= nil then
                    unitAsDE = asEligibleDE and math.floor(unitBaseNetDE * 1.20 + 0.5) or unitBaseNetDE
                    local maxCap = tonumber(deBD.maxNetCopper or (not applyAHCut and deBD.maxGrossCopper or nil))
                    if maxCap and unitAsDE > maxCap then unitAsDE = maxCap end
                end
            end
            local unitMinDE = hasNet and (deBD.minNetCopper or deBD.minGrossCopper or unitBaseNetDE) or nil
            local unitMaxDE = hasNet and (deBD.maxNetCopper or deBD.maxGrossCopper or unitBaseNetDE) or nil
            local baseNetDE = hasNet and scaleDE(unitBaseNetDE) or nil
            local asDE = hasNet and scaleDE(unitAsDE) or nil
            local netDE = (asActive and asDE) or baseNetDE
            local minDE = hasNet and scaleDE(unitMinDE) or nil
            local maxDE = hasNet and scaleDE(unitMaxDE) or nil
            local deProfit = (craftC and netDE) and (netDE - craftC) or (deRow and tonumber(deRow.avgProfit)) or nil
            local deMargin = (deProfit and craftC and craftC > 0) and (deProfit / craftC * 100) or (deRow and tonumber(deRow.marginPct)) or nil

            local qualPrefix = tostring(deBD.qualityName or "Uncommon")
            local ilvlStr = (deBD.ilvl and deBD.ilvl > 0) and ("iLvl " .. tostring(deBD.ilvl) .. " ") or ""
            local classStr = tostring(deBD.className or "Gear")
            if deProfit ~= nil then
                de._badgeColKey = (deProfit > 0) and "accentGreen" or "accentRed"
                de.badgeFs:SetText(qualPrefix .. " · " .. ilvlStr .. classStr .. " · " .. (deProfit > 0 and "Profitable DE" or "DE Loss"))
            elseif not hasNet then
                de._badgeColKey = "textMuted"
                de.badgeFs:SetText(qualPrefix .. " · " .. ilvlStr .. classStr .. " · Unpriced")
            else
                de._badgeColKey = "textBlue"
                de.badgeFs:SetText(qualPrefix .. " · " .. ilvlStr .. classStr)
            end
            DA.setTextColor(de.badgeFs, pal[de._badgeColKey] or pal.textBlue or pal.text)

            local isBoP = (crec and crec.bop) or (crec and crec.sellable == false) or (deRow and deRow.isBoP)
                or (itemID and itemID > 0 and h and h.ITEM_BOP and h.ITEM_BOP[itemID])
                or (itemID and itemID > 0 and h and h.IsItemSellable and h.IsItemSellable(itemID, crec and crec.sellable, crec and crec.isEnchant) == false)
                or false
            local rawAH = (not isBoP) and (liveSpot or ((hasCraftBreakdown and tonumber(cr.unitAH or cr.ahPrice or cr.targetPrice)) or (not (canonRec and canonRec.isAbsent) and qlData and qlData.output and tonumber(qlData.output.last)))) or nil
            local ahGross = (rawAH and rawAH > 0) and (rawAH * deYield) or nil
            local ahNet = ahGross and ((applyAHCut and ahCutRate > 0) and math.floor(ahGross * (1 - ahCutRate) + 0.5) or math.floor(ahGross + 0.5)) or nil
            local vSell = (vendorFloor and vendorFloor > 0) and math.floor(vendorFloor * deYield + 0.5) or nil
            local bestLabel, bestVal = netDE and "DE" or "None", netDE or -1
            if ahNet and ahNet > bestVal then
                bestLabel, bestVal = "AH", ahNet
            end
            if vSell and vSell > bestVal then
                bestLabel, bestVal = "Vendor", vSell
            end
            DA.populateDeStatRows({
                de = de,
                hasNet = hasNet,
                craftC = craftC,
                netDE = netDE,
                baseNetDE = baseNetDE,
                asDE = asDE,
                asActive = asActive,
                asEligibleDE = asEligibleDE,
                deProfit = deProfit,
                deMargin = deMargin,
                minDE = minDE,
                maxDE = maxDE,
                applyAHCut = applyAHCut,
                ahCutRate = deCutRate,
                econKey = econKey,
                deRow = deRow,
                deBD = deBD,
                bestLabel = bestLabel,
                bestVal = bestVal,
                ahNet = ahNet,
                isBoP = isBoP,
                vSell = vSell,
                pal = pal,
            })

            local deUsed = 0
            for _, oc in ipairs(deBD.outcomes) do
                deUsed = deUsed + 1
                local drow = DA.ensureDeOutcomeRow(deUsed)
                local mid = tonumber(oc.matID)
                local mIcon = (mid and h and h.ItemIcon and h.ItemIcon(mid)) or (h and h.QUESTION_ICON) or 134400
                local mName = oc.name or (mid and h and h.ItemName and h.ItemName(mid)) or "Material"
                drow.itemID = mid
                drow.itemName = mName
                drow.itemIcon = mIcon
                drow.clickable = (mid ~= nil and mid > 0) and true or false
                drow.icon:SetTexture(mIcon)
                drow.nameFs:SetText(drow.clickable and (mName .. " >") or mName)
                DA.setTextColor(drow.nameFs, drow.clickable and DA.daLinkColor(pal) or pal.text)
                local minA = tonumber(oc.minAmount) or 1
                local maxA = tonumber(oc.maxAmount) or minA
                local amtSpan = (minA == maxA) and (tostring(minA) .. "x") or (tostring(minA) .. "-" .. tostring(maxA) .. "x")
                local pctStr = (h and h.FormatDEChancePct) and h.FormatDEChancePct(oc.matRate) or string.format("%.1f", (tonumber(oc.matRate) or 0) * 100)
                local matAmt = (asActive and tonumber(oc.asAmountOfMats)) or tonumber(oc.amountOfMats) or minA
                drow.chanceFs:SetText((minA == maxA)
                    and string.format("%s%%  %s", pctStr, amtSpan)
                    or string.format("%s%%  %s (%.2f)", pctStr, amtSpan, matAmt))
                DA.setTextColor(drow.chanceFs, pal.textSecondary)
                drow.unitFs:SetText("@ " .. DA.daMoney(oc.unitPrice, false))
                DA.setTextColor(drow.unitFs, pal.text)
                local evVal = asActive and (oc.evAsNet or oc.evAsGross or oc.evNet or oc.evGross) or (oc.evNet or oc.evGross)
                drow.evFs:SetText(evVal and ("EV " .. DA.daMoney(evVal, false)) or "-")
                DA.setTextColor(drow.evFs, pal.text)
                if drow.sep then
                    local sep = pal.separator or pal.border or { 1, 1, 1, 0.14 }
                    drow.sep:SetColorTexture(sep[1], sep[2], sep[3], (sep[4] or 0.4) * 0.55)
                end
                drow:Show()
            end
            state.deOutcomeUsed = deUsed
            for i = deUsed + 1, #(state.deOutcomeRows or {}) do
                state.deOutcomeRows[i]:Hide()
            end
            if de.matEmptyFs then
                de.matEmptyFs:SetShown(deUsed == 0)
            end
            de:Show()
        elseif de then
            state.deRow = nil
            state.deBD = deChecked and false or nil
            state.deOutcomeUsed = 0
            de:Hide()
        end

        -- Craft Speed & Profit / Hour Card
        DA.renderCraftSpeedCard({
            crec = crec,
            cr = cr,
            qlData = qlData,
            hasCraftBreakdown = hasCraftBreakdown,
            itemID = itemID,
            econKey = econKey,
            applyAHCut = applyAHCut,
            sellUnit = (not cr.isCustomPrice and not cr.usedVendorFloor and liveSpot)
                or tonumber(cr.unitAH or cr.ahPrice or cr.targetPrice)
                or (not (canonRec and canonRec.isAbsent) and qlData and qlData.output and tonumber(qlData.output.last))
                or nil,
            isBoP = (crec and crec.bop) or (crec and crec.sellable == false) or (state.deRow and state.deRow.isBoP)
                or (itemID and itemID > 0 and h and h.ITEM_BOP and h.ITEM_BOP[itemID])
                or (itemID and itemID > 0 and h and h.IsItemSellable and h.IsItemSellable(itemID, crec and crec.sellable, crec and crec.isEnchant) == false)
                or false,
            vendorFloor = vendorFloor,
            vcRow = state.vcRow,
            deRow = state.deRow,
            deBD = (type(state.deBD) == "table") and state.deBD or nil,
            asActive = (db().disenchantCrafterArcaneSalvager == true),
            pal = pal,
        })

        -- Row 3 Left Card: Economy Bar Card + Overview + Permanent Crafting Breakdown + Used In
        DA.paintWindowButtons(win)
        local left = state.leftCard
        left.hdrTitle:SetText((hasCraftBreakdown or kind ~= "item") and "CRAFT & MARKET OVERVIEW" or "MARKET OVERVIEW")

        if left.econBarCard then
            local ec = left.econBarCard
            local b1, b2, b3 = ec.craftBars[1], ec.craftBars[2], ec.craftBars[3]
            if hasCraftBreakdown then
                local made = craftMade
                local costVal = craftCostVal
                local usedVendor = (cr.usedVendorFloor == true)
                local isEnchantCraft = (crec and crec.isEnchant == true)
                local isCraftUnsellable = isEnchantCraft
                    or (crec and crec.bop == true)
                    or (crec and crec.sellable == false)
                    or (cr and cr.sellable == false)
                    or (state.deRow and state.deRow.isBoP == true)
                    or (itemID and itemID > 0 and h and h.ITEM_BOP and h.ITEM_BOP[itemID] == true)
                    or (itemID and itemID > 0 and h and h.IsItemSellable and h.IsItemSellable(itemID, crec and crec.sellable, isEnchantCraft) == false)
                    or false
                local sellUnit = nil
                if usedVendor then
                    sellUnit = tonumber(cr.ahValue) or (vendorFloor and vendorFloor > 0 and vendorFloor) or nil
                elseif not isCraftUnsellable then
                    sellUnit = (cr.isCustomPrice and tonumber(cr.ahValue or cr.unitAH or cr.ahPrice or cr.targetPrice))
                        or liveSpot
                        or tonumber(cr.unitAH or cr.ahPrice or cr.targetPrice)
                        or (not (canonRec and canonRec.isAbsent) and qlData and qlData.output and tonumber(qlData.output.last))
                        or nil
                end
                if sellUnit and sellUnit <= 0 then sellUnit = nil end
                local netSale = nil
                if sellUnit ~= nil then
                    local grossSale = sellUnit * made
                    if usedVendor then
                        netSale = math.floor(grossSale + 0.5)
                    else
                        netSale = (applyAHCut and ahCutRate > 0)
                            and math.floor(grossSale * (1 - ahCutRate) + 0.5)
                            or math.floor(grossSale + 0.5)
                    end
                end
                local profitVal = nil
                if not (isCraftUnsellable and not usedVendor) then
                    if craftProfitVal ~= nil then
                        profitVal = craftProfitVal
                    elseif netSale ~= nil and costVal ~= nil then
                        profitVal = netSale - costVal
                    end
                end
                local marginPct = (profitVal ~= nil)
                    and (((costVal and costVal > 0) and (profitVal / costVal * 100)) or tonumber(cr.marginPct))
                    or nil
                local showSaleProfit = (not (isCraftUnsellable and not usedVendor)) and (netSale ~= nil or profitVal ~= nil)

                b1.lblFs:SetText("Craft Cost")
                b1._colorKey = "accentOrange"
                b1._valColorKey = "text"
                b1.valFs:SetText(DA.daMoney(costVal, false))
                b1:Show()

                if showSaleProfit then
                    local maxBar = math.max(1, costVal or 0, netSale or 0, math.abs(profitVal or 0))
                    b1._ratio = (costVal and costVal > 0) and (costVal / maxBar) or 0

                    b2.lblFs:SetText(usedVendor and "Vendor Sale" or (applyAHCut and "Net AH Sale" or "Gross AH Sale"))
                    b2._ratio = (netSale and netSale > 0) and (netSale / maxBar) or 0
                    b2._colorKey = "accentBlue"
                    b2._valColorKey = "text"
                    b2.valFs:SetText(DA.daMoney(netSale, false))
                    b2:Show()

                    b3.lblFs:SetText("Net Profit")
                    b3._ratio = (profitVal and profitVal ~= 0) and (math.abs(profitVal) / maxBar) or 0
                    b3._colorKey = (profitVal and profitVal < 0) and "accentRed" or "accentGreen"
                    b3._valColorKey = b3._colorKey
                    b3.valFs:SetText(DA.daMoney(profitVal, true) .. (marginPct and (" (" .. DA.daPct(marginPct, false) .. ")") or ""))
                    b3:Show()
                else
                    b1._ratio = (costVal and costVal > 0) and 1 or 0
                    b2._ratio = 0
                    b2:Hide()
                    b3._ratio = 0
                    b3:Hide()
                end

                ec.craftFrame:Show()
                ec.rangeFrame:Hide()
            elseif isTurnIn then
                local kpis = (qlData and qlData.kpis) or {}
                local scrollVal = qlData and tonumber(qlData.scrollCost) or nil
                local compVal = qlData and qlData.cost and tonumber(qlData.cost.last) or nil
                local netVal = (kpis[1] and tonumber(kpis[1].value)) or (qlData and qlData.net and tonumber(qlData.net.last)) or nil
                local maxBar = math.max(1, math.abs(scrollVal or 0), math.abs(compVal or 0), math.abs(netVal or 0))

                b1.lblFs:SetText((kind == "writ") and "Writ Scroll" or "Empty Crate")
                b1._ratio = (scrollVal and scrollVal > 0) and (scrollVal / maxBar) or 0
                b1._colorKey = "accentBlue"
                b1._valColorKey = "text"
                b1.valFs:SetText(DA.daMoney(scrollVal, false))
                b1:Show()

                b2.lblFs:SetText((kind == "forged") and "Favor Cost" or "Components")
                b2._ratio = (compVal and compVal > 0) and (compVal / maxBar) or 0
                b2._colorKey = "accentOrange"
                b2._valColorKey = "text"
                b2.valFs:SetText(DA.daMoney(compVal, false))
                b2:Show()

                b3.lblFs:SetText("Net Turn-In")
                b3._ratio = (netVal and netVal ~= 0) and (math.abs(netVal) / maxBar) or 0
                b3._colorKey = (netVal and netVal < 0) and "accentGreen" or "accentOrange"
                b3._valColorKey = (netVal and netVal < 0) and "accentGreen" or "text"
                b3.valFs:SetText(DA.daMoney(netVal, false))
                b3:Show()

                ec.craftFrame:Show()
                ec.rangeFrame:Hide()
            else
                local activeSeries = (win == "24h" and series24 and series24[1] and series24[1].points and #series24[1].points > 0)
                    and series24 or series7d
                local avgWin = nil
                if activeSeries and activeSeries[1] and activeSeries[1].points and #activeSeries[1].points > 0 then
                    local sum, cnt = 0, 0
                    for _, pt in ipairs(activeSeries[1].points) do
                        local pv = tonumber(pt.value)
                        if pv and pv > 0 then sum = sum + pv; cnt = cnt + 1 end
                    end
                    if cnt > 0 then avgWin = math.floor(sum / cnt + 0.5) end
                end
                if not avgWin then
                    avgWin = val7d or (snapRec and snapRec.marketValue) or snapPrice or liveRefPrice
                end
                local vFloor = (vendorFloor and vendorFloor > 0) and vendorFloor or nil
                local vLive = (liveRefPrice and liveRefPrice > 0) and liveRefPrice or nil
                local vAvg = (avgWin and avgWin > 0) and avgWin or nil
                ec.rangeLabels[1]:SetText("Vendor " .. (vFloor and DA.daMoney(vFloor, false) or "-"))
                ec.rangeLabels[2]:SetText("Live AH " .. (vLive and DA.daMoney(vLive, false) or "-"))
                ec.rangeLabels[3]:SetText((win == "24h" and "24h Avg " or "7d Avg ") .. (vAvg and DA.daMoney(vAvg, false) or "-"))

                ec._markerFracs = DA.computeEconRangeFracs(vFloor, vLive, vAvg)
                ec._markerColorKeys = { "textMuted", "accentBlue", "accentOrange" }

                ec.craftFrame:Hide()
                ec.rangeFrame:Show()
            end
        end

        local ovList = (qlData and qlData.overviewRows) or {}
        for i = 1, 6 do
            local rowFrame = left.overviewRows[i]
            local spec = ovList[i]
            if spec then
                rowFrame.labelFs:SetText(tostring(spec.label or "-"))
                rowFrame.qtyFs:SetText(tostring(spec.qtyText or ""))
                if hasCraftBreakdown and craftIsPerCraft and spec.key == "craftCost" and craftCostVal ~= nil then
                    rowFrame.valueFs:SetText(DA.daMoney(craftCostVal, false))
                elseif hasCraftBreakdown and craftIsPerCraft and spec.key == "profit" and craftProfitVal ~= nil then
                    rowFrame.valueFs:SetText(DA.daMoney(craftProfitVal, true))
                else
                    rowFrame.valueFs:SetText(DA.formatOverviewValue(spec))
                end
                local pct = spec.series and spec.series.pct
                if spec.fixed then
                    rowFrame.deltaFs:SetText(spec.tag or "FIXED")
                    rowFrame._deltaColKey = "textMuted"
                elseif pct ~= nil then
                    rowFrame.deltaFs:SetText(DA.daPct(pct, true))
                    local good = spec.lowerIsBetter and (pct < 0) or (not spec.lowerIsBetter and pct > 0)
                    local bad = spec.lowerIsBetter and (pct > 0) or (not spec.lowerIsBetter and pct < 0)
                    rowFrame._deltaColKey = good and "accentGreen" or (bad and "accentRed" or "textMuted")
                else
                    rowFrame.deltaFs:SetText("-")
                    rowFrame._deltaColKey = "textMuted"
                end
                DA.setTextColor(rowFrame.deltaFs, pal[rowFrame._deltaColKey] or pal.textMuted)
                local days = spec.series and (spec.series.days or spec.series.count)
                local unit = (spec.series and spec.series.unit) or (win == "24h" and "h" or "d")
                rowFrame.covFs:SetText((days and days > 0) and (tostring(days) .. unit) or "-")
                rowFrame:Show()
            else
                rowFrame:Hide()
            end
        end

        local movers = (qlData and qlData.movers) or {}
        local used = 0
        if hasCraftBreakdown or kind == "writ" or kind == "crate" or kind == "forged" then
            state.hasCraftBreakdown = hasCraftBreakdown
            state.craftSectionActive = true
            state.craftSourceKind = hasCraftBreakdown and "crafted" or "turnin"
            state.craftSourceText = nil
            if hasCraftBreakdown then
                local profLbl = DA.formatProfLabel(crec and crec.prof or cr.prof)
                local sk = tonumber((cr and cr.skill) or (crec and crec.skill))
                local profSuffix = profLbl and (" - " .. profLbl .. (sk and (" (" .. tostring(sk) .. ")") or "")) or ""
                left.reagTitle:SetText("CRAFTING BREAKDOWN" .. profSuffix .. " (" .. tostring(#movers) .. " | click reagent to inspect)")
            else
                left.reagTitle:SetText("COMPONENTS BREAKDOWN (" .. tostring(#movers) .. " | click item to inspect)")
            end
            DA.paintMutedFs(left.reagTitle, pal.gold or pal.accentOrange or pal.textMuted, false, 1.0)
            for _, hfs in ipairs(left.colHeaders or {}) do hfs:Show() end
            local totalExt = 0
            if hasCraftBreakdown then
                for _, m in ipairs(movers) do
                    local mQty = tonumber(m.qty) or 1
                    local mUnit = tonumber(m.unitPrice) or (m.series and m.series.last)
                    if mUnit and mUnit > 0 and mQty > 0 then
                        totalExt = totalExt + (mUnit * mQty)
                    end
                end
            end
            for idx, m in ipairs(movers) do
                used = used + 1
                local row = DA.ensureReagentRow(used)
                local mid = tonumber(m.itemID or (m.item and m.item.itemID))
                local mQty = tonumber(m.qty) or 1
                local mUnit = tonumber(m.unitPrice) or (m.series and m.series.last)
                local mExt = (mUnit and mQty) and (mUnit * mQty) or nil
                local isVendor = (m.pureVendor == true) or (m.fixed == true)
                local mName = m.name or (mid and h and h.ItemName and h.ItemName(mid)) or "Reagent"
                local mIcon = m.icon or (mid and h and h.ItemIcon and h.ItemIcon(mid)) or (h and h.QUESTION_ICON) or 134400
                local mOwn = mid and DA.getOwnedTotal(mid) or 0
                local mListed = mid and h and h.GetNumListed and h.GetNumListed(mid)

                row.itemID = mid
                row.itemName = mName
                row.itemIcon = mIcon
                row.drillRecipe = nil
                row.clickable = (mid ~= nil and mid > 0 and not m.pureVendor) and true or false
                row.icon:SetTexture(mIcon)
                row.nameFs:SetText(row.clickable and (mName .. " >") or mName)
                DA.setTextColor(row.nameFs, row.clickable and DA.daLinkColor(pal) or pal.text)
                row.qtyFs:SetText(tostring(mQty) .. "x")
                row.unitFs:SetText(DA.daMoney(mUnit, false))

                if hasCraftBreakdown and mExt and mExt > 0 and totalExt > 0 then
                    local sharePct = math.max(0, math.min(100, math.floor((mExt / totalExt) * 100 + 0.5)))
                    row._hasShareBar = true
                    row._shareRatio = math.max(0.03, math.min(1, mExt / totalExt))
                    row._shareColorKey = isVendor and "textMuted" or (sharePct >= 45 and "accentOrange" or "accentBlue")
                    row.extFs:SetText(DA.daMoney(mExt, false) .. " (" .. tostring(sharePct) .. "%)")
                else
                    row._hasShareBar = false
                    row._shareRatio = nil
                    if row.shareTrack then row.shareTrack:Hide() end
                    if row.shareFill then row.shareFill:Hide() end
                    row.extFs:SetText(DA.daMoney(mExt, false))
                end

                if isVendor then
                    row.tagFs:SetText("VENDOR")
                    row._tagColKey = "textMuted"
                elseif m.deltaPct ~= nil then
                    row.tagFs:SetText(DA.daPct(m.deltaPct, true))
                    row._tagColKey = (m.deltaPct < 0) and "accentGreen" or ((m.deltaPct > 0) and "accentRed" or "textMuted")
                else
                    row.tagFs:SetText(m.role or "-")
                    row._tagColKey = "textMuted"
                end
                DA.setTextColor(row.tagFs, pal[row._tagColKey] or pal.textMuted)
                row.stockFs:SetText(DA.daNum(mOwn) .. " / " .. (mListed ~= nil and DA.daNum(mListed) or "-"))
                row:Show()
            end
            state.reagentUsedCount = used
            for i = used + 1, #state.reagentRows do
                state.reagentRows[i]:Hide()
            end
            left.reagEmptyFs:SetShown(used == 0)
            if used == 0 then
                left.reagEmptyFs:SetText("No reagents listed.")
                DA.paintMutedFs(left.reagEmptyFs, pal.textMuted, true, 0.62)
            end
        else
            local srcKind, srcText = DA.classifyNonCraftableSource(itemID, target)
            state.hasCraftBreakdown = false
            state.craftSectionActive = false
            state.craftSourceKind = srcKind
            state.craftSourceText = srcText
            state.reagentUsedCount = 0
            for i = 1, #state.reagentRows do
                state.reagentRows[i]:Hide()
            end
            for _, hfs in ipairs(left.colHeaders or {}) do hfs:Hide() end
            left.reagTitle:SetText("CRAFTING BREAKDOWN")
            DA.paintMutedFs(left.reagTitle, pal.textMuted, true, 0.58)
            left.reagEmptyFs:SetText(srcText)
            DA.paintMutedFs(left.reagEmptyFs, pal.textMuted, true, 0.62)
            left.reagEmptyFs:Show()
        end

        local preserveExpanded = (type(restoreOpts) == "table" and restoreOpts.usedInExpanded ~= nil)
            and (restoreOpts.usedInExpanded == true) or nil
        DA.renderUsedInSection(itemID, econKey, win, pal, preserveExpanded)
        DA.syncQuickRefreshBtn()

        -- Row 3 Right Column Card 1: Competition, Velocity & Quality
        state.compCard._activeTier = DA.resolveHeatTier(heatLabel, demandInfo, liveSales)
        if state.compCard.heatStripFrame then
            local hsf = state.compCard.heatStripFrame
            local strip24h = (itemID and h and h.Pricing and type(h.Pricing.GetItemHeatStrip24h) == "function")
                and h.Pricing.GetItemHeatStrip24h(itemID, econKey) or nil
            if (not strip24h or type(strip24h.hourly) ~= "table") then
                local hmObj = getRenderHeatmap()
                if type(hmObj) == "table" and type(hmObj.hourly) == "table" then
                    local ov = type(hmObj.overall) == "table" and hmObj.overall or nil
                    local cachedFb = state._fallbackHeatStrip
                    if cachedFb and cachedFb._srcHm == hmObj and cachedFb.updatedAt == hmObj.updatedAt
                        and cachedFb.hasLiveOverlay == hmObj.hasLiveOverlay
                        and cachedFb.tz == hmObj.tz and cachedFb.tzOffsetMin == hmObj.tzOffsetMin then
                        strip24h = cachedFb
                    else
                        strip24h = {
                            _srcHm = hmObj,
                            hourly = hmObj.hourly,
                            avgPrice = (ov and ov.avgPrice) or hmObj.avgPrice,
                            medianPrice = (ov and ov.medianPrice) or hmObj.medianPrice,
                            updatedAt = hmObj.updatedAt,
                            hasLiveOverlay = hmObj.hasLiveOverlay,
                            tz = hmObj.tz,
                            tzOffsetMin = hmObj.tzOffsetMin,
                        }
                        state._fallbackHeatStrip = strip24h
                    end
                end
            end
            local hasHourlyData = false
            if type(strip24h) == "table" and type(strip24h.hourly) == "table" then
                for hr = 0, 23 do
                    local raw = strip24h.hourly[hr]
                    local v = (type(raw) == "table") and tonumber(raw.avgPrice) or tonumber(raw)
                    if v and v > 0 then hasHourlyData = true; break end
                end
            end
            local tierIdx = state.compCard._activeTier or 1
            local sRate = tonumber(liveSales)
            local frac
            if tierIdx >= 4 then
                frac = 0.88
            elseif tierIdx == 3 then
                frac = (sRate and sRate > 0) and (0.62 + math.min(0.20, math.log(1 + sRate / 15) * 0.14)) or 0.72
            elseif tierIdx == 2 then
                frac = (sRate and sRate > 0) and (0.34 + math.min(0.22, (sRate / 15) * 0.22)) or 0.45
            else
                frac = (sRate and sRate > 0) and (0.10 + math.min(0.18, (sRate / 2) * 0.18)) or 0.10
            end
            local tierSpec = DA.HEAT_TIERS[tierIdx] or DA.HEAT_TIERS[1]
            local rateTxt = (sRate ~= nil) and (DA.daRate(sRate) .. "/day") or "Unscanned"
            local velCaption = "Sales Heat | " .. tierSpec.label .. " (" .. rateTxt .. ")"

            if hasHourlyData and hsf.strip24h then
                local nowHr = nil
                if h and h.Pricing and type(h.Pricing.ResolveDowHour) == "function" then
                    local okHr, _, resolvedHr = pcall(h.Pricing.ResolveDowHour, nil, strip24h)
                    if okHr and type(resolvedHr) == "number" and resolvedHr >= 0 and resolvedHr <= 23 then
                        nowHr = resolvedHr
                    end
                end
                if nowHr == nil then
                    nowHr = tonumber(DA.dateFn and DA.dateFn("%H")) or 12
                end
                hsf._mode = "snapshot"
                hsf._stripData = strip24h
                hsf._nowHour = nowHr
                hsf._heatFrac = frac
                hsf.strip24h:Bind(strip24h, pal, nowHr)
                hsf.spectrumBar:Hide()
                local srcLbl = (salesSrc and salesSrc ~= "") and tostring(salesSrc) or "Snapshot"
                hsf.captionFs:SetText("24h Heatmap | Cold (Buy) -> Hot (Sell) | " .. srcLbl)
                if state.compCard.velocityGauge then
                    state.compCard.velocityGauge._heatFrac = frac
                    state.compCard.velocityGauge.captionFs:SetText(velCaption)
                    state.compCard.velocityGauge:Show()
                end
            else
                hsf._mode = "spectrum"
                hsf._stripData = nil
                if hsf.strip24h then hsf.strip24h:Clear() end
                hsf.spectrumBar:Show()
                hsf._heatFrac = frac
                hsf.captionFs:SetText(velCaption)
                if state.compCard.velocityGauge then
                    state.compCard.velocityGauge:Hide()
                end
            end
            hsf:Show()
        end
        local compLines = {}
        local mutedHex = DA.daHex(pal, "hexMuted")
        local textHex = DA.daHex(pal, "hexText")
        local blueHex = DA.daHex(pal, "hexBlue")

        local whyText = DA.stripCodes(cr.goodFull or cr.goodPlain or (crec and (crec.goodFull or crec.good)) or "")
        if whyText ~= "" then
            compLines[#compLines + 1] = mutedHex .. "Why It Sells:|r " .. textHex .. whyText .. "|r"
        end
        local bisText = DA.stripCodes(cr.bisInfo or (crec and crec.bis) or "")
        if bisText ~= "" then
            compLines[#compLines + 1] = mutedHex .. "BiS / Rank:|r " .. blueHex .. bisText .. "|r"
        end
        local effText = DA.stripCodes(cr.effectText or (crec and crec.effect) or "")
        if effText ~= "" then
            compLines[#compLines + 1] = mutedHex .. "Forever Effect:|r " .. textHex .. effText .. "|r"
        end
        state.compCard._salesItemID = itemID
        state.compCard._salesEconKey = econKey
        state.compCard._salesRow = cr
        local velInfo = (itemID and h and h.GetSalesDisplayInfo and h.GetSalesDisplayInfo(itemID, econKey)) or nil
        local velParts = {}
        if velInfo then
            local rateTxt = (velInfo.salesPerDay ~= nil) and DA.daRate(velInfo.salesPerDay)
                or (velInfo.isCollecting and "Collecting" or DA.daRate(liveSales))
            local srcTag = (velInfo.scopeLabel and velInfo.scopeLabel ~= "") and velInfo.scopeLabel or salesSrc
            local winTag = (velInfo.windowTag and velInfo.windowTag ~= "" and velInfo.windowTag ~= "No data") and velInfo.windowTag or nil
            local paren = srcTag and (winTag and (srcTag .. ", " .. winTag) or srcTag) or winTag
            velParts[#velParts + 1] = "Sales/Day " .. rateTxt .. (paren and (" (" .. tostring(paren) .. ")") or "")
            if velInfo.has24h and tonumber(velInfo.est24hSold) ~= nil then
                velParts[#velParts + 1] = "24h: " .. DA.daRate(velInfo.est24hSold) .. "/d"
            end
            local personalRate = tonumber(velInfo.personalDailySold)
            if personalRate and personalRate > 0 then
                velParts[#velParts + 1] = "Personal " .. DA.daRate(personalRate) .. "/d"
            end
        else
            velParts[#velParts + 1] = "Sales/Day " .. DA.daRate(liveSales) .. (salesSrc and salesSrc ~= "" and (" (" .. tostring(salesSrc) .. ")") or "")
            if md then
                local personalRate = tonumber(md.personalDailySold)
                if personalRate and personalRate > 0 then
                    velParts[#velParts + 1] = "Personal " .. DA.daRate(personalRate) .. "/d"
                end
                local snapRate = tonumber(md.snapDailySold)
                if snapRate ~= nil then
                    local obsH = tonumber(md.itemObsHours) or tonumber(md.snapObsHours)
                    velParts[#velParts + 1] = "Realm " .. DA.daRate(snapRate) .. ((obsH and obsH > 0) and (" (" .. DA.daNum(obsH) .. "h)") or "")
                end
            end
        end
        compLines[#compLines + 1] = mutedHex .. "Velocity:|r " .. textHex .. table.concat(velParts, " | ") .. "|r"
        local sellerDisplay = tostring(sellerInfo.display or "")
        if sellerDisplay == "" or sellerDisplay:lower() == "n/a" then
            sellerDisplay = "Unscanned"
        end
        local sellerStatus = tostring(sellerInfo.status or "unscanned")
        if sellerStatus == "unavailable" then sellerStatus = "unscanned" end
        local statusSuffix = (sellerDisplay:lower() == sellerStatus:lower()) and "" or (" (" .. sellerStatus .. ")")
        compLines[#compLines + 1] = mutedHex .. "Seller Stats:|r " .. textHex .. sellerDisplay
            .. statusSuffix
            .. (liveListed ~= nil and (" | " .. DA.daNum(liveListed) .. " listed on AH") or "") .. "|r"
        state.compCard.bodyFs:SetText(table.concat(compLines, "\n"))

        -- Row 3 Right Column Card 2: Personal Ledger & Cross-Alt Inventory
        local lc = state.ledgerCard
        local detail = (itemID and ns.Model and ns.Model.GetItemDetail)
            and ns.Model.GetItemDetail(itemID, { char = "all", period = "all", faction = "all", source = "all", skipTransactions = true })
            or nil
        local w7 = (detail and detail.windows and detail.windows.d7) or {}
        local w30 = (detail and detail.windows and detail.windows.d30) or {}
        local wAll = (detail and detail.windows and detail.windows.all) or {}
        local allSold = tonumber(wAll.sold) or 0
        local allBought = tonumber(wAll.bought) or 0
        local hasTrades = (detail ~= nil) and (allSold > 0 or allBought > 0)
        lc._hasTrades = hasTrades

        if hasTrades then
            local p7 = tonumber(w7.profit) or 0
            local p30 = tonumber(w30.profit) or 0
            local pAll = tonumber(wAll.profit) or 0
            local maxAbs = math.max(1, math.abs(p7), math.abs(p30), math.abs(pAll))
            local horizons = {
                { profit = p7,   sold = tonumber(w7.sold) or 0 },
                { profit = p30,  sold = tonumber(w30.sold) or 0 },
                { profit = pAll, sold = allSold },
            }
            for i, hz in ipairs(horizons) do
                local cf = lc.horizonCols[i]
                if cf then
                    cf._ratio = math.abs(hz.profit) / maxAbs
                    cf._colorKey = (hz.profit < 0) and "accentRed" or "accentGreen"
                    cf._valColorKey = (hz.profit ~= 0) and cf._colorKey or "textSecondary"
                    cf.valFs:SetText(DA.daMoney(hz.profit, true))
                end
            end
            lc.horizonFrame:Show()
            lc.emptyTradesFs:Hide()

            local rawSr = tonumber(detail.saleRate)
            local isSlowing = (detail.isSlowing == true)
            local expSince = tonumber(detail.expSinceSale) or 0
            local canSince = tonumber(detail.canSinceSale) or 0
            if rawSr ~= nil then
                local srClamped = math.max(0, math.min(1, rawSr))
                local slowStr = isSlowing and ("Slowing (" .. DA.decimal(detail.slowRatio or 0) .. "x)") or "Healthy"
                lc.saleRateRow._frac = srClamped
                lc.saleRateRow._colorKey = isSlowing and "accentOrange" or "accentGreen"
                lc.saleRateRow.lblFs:SetText("180d Sale Rate: " .. DA.percent(rawSr)
                    .. " | Exp " .. DA.daNum(expSince)
                    .. " | Can " .. DA.daNum(canSince)
                    .. " | " .. slowStr)
                if lc.saleRateRow.bar then
                    lc.saleRateRow.bar:SetValue(srClamped, pal[lc.saleRateRow._colorKey] or pal.accentGreen)
                end
                lc.saleRateRow:Show()
            elseif isSlowing or expSince > 0 or canSince > 0 then
                local slowStr = isSlowing and ("Slowing (" .. DA.decimal(detail.slowRatio or 0) .. "x)") or "-"
                lc.saleRateRow._frac = 0
                lc.saleRateRow._colorKey = isSlowing and "accentOrange" or "textMuted"
                lc.saleRateRow.lblFs:SetText("180d Sale Rate: -"
                    .. " | Exp " .. DA.daNum(expSince)
                    .. " | Can " .. DA.daNum(canSince)
                    .. " | " .. slowStr)
                if lc.saleRateRow.bar then
                    lc.saleRateRow.bar:SetValue(0, pal[lc.saleRateRow._colorKey] or pal.textMuted)
                end
                lc.saleRateRow:Show()
            else
                lc.saleRateRow._frac = 0
                lc.saleRateRow._colorKey = "textMuted"
                lc.saleRateRow.lblFs:SetText("180d Sale Rate: -")
                lc.saleRateRow:Hide()
            end
        else
            lc.horizonFrame:Hide()
            lc.saleRateRow:Hide()
            lc.emptyTradesFs:SetText("No personal AH trades recorded yet")
            lc.emptyTradesFs:Show()
        end

        local inv = (detail and type(detail.inventory) == "table") and detail.inventory or nil
        local qBags = inv and (tonumber(inv.bags) or 0) or (tonumber(ownedOut) or 0)
        local qBank = inv and (tonumber(inv.bank) or 0) or 0
        local qMail = inv and (tonumber(inv.mail) or 0) or 0
        local qAH = inv and (tonumber(inv.ah) or 0) or 0
        local qTotal = inv and (tonumber(inv.total) or (qBags + qBank + qMail + qAH)) or (qBags + qBank + qMail + qAH)
        local stockSpecs = {
            { "Bags", qBags },
            { "Bank", qBank },
            { "Mail", qMail },
            { "AH",   qAH },
        }
        for i, sp in ipairs(stockSpecs) do
            local ch = lc.stockChips[i]
            if ch then
                ch._qty = sp[2]
                ch.lblFs:SetText(sp[1] .. " " .. DA.daNum(sp[2]))
            end
        end
        local ledgerLines = {
            mutedHex .. "Owned:|r " .. textHex
                .. "Bags " .. DA.daNum(qBags) .. " | Bank " .. DA.daNum(qBank)
                .. " | Mail " .. DA.daNum(qMail) .. " | AH " .. DA.daNum(qAH)
                .. " (Total " .. DA.daNum(qTotal) .. ")"
                .. (hasTrades and (" | Sold 7d " .. DA.daNum(w7.sold or 0) .. " / All " .. DA.daNum(allSold)) or "")
                .. (ownedScroll > 0 and (" | Scrolls " .. DA.daNum(ownedScroll)) or "") .. "|r"
        }
        local deBrokenQty = detail and (tonumber(detail.deBrokenQty) or 0) or 0
        local deSoldMatsQty = detail and (tonumber(detail.deSoldMatsQty) or 0) or 0
        local deIndirectProfit = detail and (tonumber(detail.deIndirectProfit) or 0) or 0
        if deBrokenQty > 0 or deIndirectProfit ~= 0 then
            local deLine = mutedHex .. "Indirect via Disenchant:|r " .. textHex
                .. "DE'd " .. DA.daNum(deBrokenQty) .. "x -> Sold mats"
                .. (deSoldMatsQty > 0 and (" (" .. DA.formatDeQty(deSoldMatsQty) .. "x)") or "")
                .. ":|r " .. DA.daMoney(deIndirectProfit, true)
                .. mutedHex .. " (counted on sold mat)|r"
            ledgerLines[#ledgerLines + 1] = deLine
        end
        lc.bodyFs:SetText(table.concat(ledgerLines, "\n"))

        -- Row 3 Right Column Card 3: Acquisition, Scroll, Skill & Cooldown
        local ac = state.acqCard
        local pillSpecs = {}
        local acqLines = {}
        if kind == "recipe" then
            ac.titleFs:SetText("REQUIREMENTS & ACQUISITION")
            local whereStr = DA.stripCodes((qlData and qlData.scrollInfo and qlData.scrollInfo.whereToBuy) or r.sourceLabel or "Trainer / AH")
            local srcShort = DA.truncateText(r.sourceLabel or whereStr, 18)
            pillSpecs[#pillSpecs + 1] = { "neutral", srcShort }

            local ab = r.craftAbility or {}
            if ab.known then
                pillSpecs[#pillSpecs + 1] = { "positive", "Known" }
            elseif ab.knownAltName then
                pillSpecs[#pillSpecs + 1] = { "blue", "Alt: " .. DA.truncateText(ab.knownAltName, 14) }
            elseif ab.knownOnAlt then
                pillSpecs[#pillSpecs + 1] = { "blue", "Alt Known" }
            else
                pillSpecs[#pillSpecs + 1] = { "warning", "Unlearned" }
            end
            local repDisplay = DA.formatRepLabel(r, rec)
            if repDisplay then
                pillSpecs[#pillSpecs + 1] = { "purple", "Rep: " .. DA.truncateText(repDisplay, 18) }
            end
            if r.cdText and r.cdText ~= "" and r.cdText ~= "-" then
                pillSpecs[#pillSpecs + 1] = { "warning", "CD: " .. DA.truncateText(DA.stripCodes(r.cdText), 14) }
            end

            local reqInfo = DA.buildRecipeRequirements(crec, r, mutedHex, textHex)
            for _, pl in ipairs(reqInfo.pills) do
                pillSpecs[#pillSpecs + 1] = pl
            end
            for _, ln in ipairs(reqInfo.lines) do
                acqLines[#acqLines + 1] = ln
            end

            acqLines[#acqLines + 1] = mutedHex .. "Source:|r " .. textHex .. whereStr .. "|r"
            local sCost = qlData and qlData.scrollCost
            local sListed = qlData and qlData.scrollLiveListed
            local sFixed = qlData and qlData.scrollFixed
            local sBreak = qlData and qlData.scrollInfo and qlData.scrollInfo.breakEvenText
            acqLines[#acqLines + 1] = mutedHex .. "Recipe Scroll:|r " .. textHex
                .. (sCost and DA.daMoney(sCost) or "Not tradeable")
                .. (sFixed and " (VENDOR)" or "")
                .. (sListed ~= nil and (" | " .. DA.daNum(sListed) .. " AH") or "")
                .. (sBreak and (" | " .. sBreak) or "") .. "|r"
        elseif kind == "writ" or kind == "crate" or kind == "forged" then
            ac.titleFs:SetText("TURN-IN & MECHANICS")
            local meta = qlData and qlData.meta
            if meta then
                if meta.rep then pillSpecs[#pillSpecs + 1] = { "purple", "+" .. tostring(meta.rep) .. " Rep" } end
                if meta.tokens then pillSpecs[#pillSpecs + 1] = { "positive", "+" .. tostring(meta.tokens) .. " Favor" } end
                if meta.cdText then pillSpecs[#pillSpecs + 1] = { "warning", "CD " .. tostring(meta.cdText) } end
                if meta.mode then pillSpecs[#pillSpecs + 1] = { "neutral", tostring(meta.mode) } end
            end
            local whereStr = DA.stripCodes((qlData and qlData.sourceInfo and qlData.sourceInfo.whereToBuy) or "")
            if whereStr ~= "" then
                acqLines[#acqLines + 1] = mutedHex .. "Mechanics:|r " .. textHex .. whereStr .. "|r"
            end
            if qlData and qlData.breakdown and qlData.breakdown ~= "" then
                acqLines[#acqLines + 1] = mutedHex .. "Breakdown:|r " .. textHex .. DA.stripCodes(qlData.breakdown) .. "|r"
            end
            if #acqLines == 0 then
                acqLines[#acqLines + 1] = mutedHex .. "Source:|r " .. textHex .. "Turn-in objective|r"
            end
        else
            ac.titleFs:SetText(hasSnaps and "ITEM & SNAPSHOT METADATA" or "ITEM & MARKET METADATA")
            pillSpecs[#pillSpecs + 1] = { "neutral", "ID #" .. tostring(itemID or "-") }
            pillSpecs[#pillSpecs + 1] = { "neutral", "Vendor " .. (vendorFloor and DA.stripCodes(DA.daMoney(vendorFloor, false)) or "-") }
            pillSpecs[#pillSpecs + 1] = { "neutral", "Dep " .. (dep24 and DA.stripCodes(DA.daMoney(dep24, false)) or "-") }
            pillSpecs[#pillSpecs + 1] = { "blue", hasSnaps and "Snapshot" or "Live AH" }
            if hasSnaps then
                local sm = (h and h.Pricing and h.Pricing.GetSnapshotMeta) and h.Pricing.GetSnapshotMeta(econKey) or nil
                if sm then
                    acqLines[#acqLines + 1] = mutedHex .. "Source:|r " .. textHex .. tostring(sm.source or "local")
                        .. " | " .. tostring(sm.windowDays or "-") .. "d window | "
                        .. DA.daNum(sm.itemCount) .. " items (" .. DA.daNum(sm.heatmapCount) .. " heatmaps)|r"
                else
                    acqLines[#acqLines + 1] = mutedHex .. "Source:|r " .. mutedHex .. "No snapshot pack loaded for this economy yet.|r"
                end
            else
                acqLines[#acqLines + 1] = mutedHex .. "Source:|r " .. textHex .. "Live AH Scans (scan at an Auctioneer to build local history)|r"
            end
            if hasCraftBreakdown and crec then
                local reqInfo = DA.buildRecipeRequirements(crec, cr, mutedHex, textHex)
                for _, pl in ipairs(reqInfo.pills) do
                    pillSpecs[#pillSpecs + 1] = pl
                end
                for _, ln in ipairs(reqInfo.lines) do
                    acqLines[#acqLines + 1] = ln
                end
            end
        end
        for i = 1, 6 do
            local p = ac.pills and ac.pills[i]
            local sp = pillSpecs[i]
            if p then
                if sp then
                    p:SetVariant(sp[1], sp[2])
                    p.frame:Show()
                else
                    p.frame:Hide()
                end
            end
        end
        ac.bodyFs:SetText(table.concat(acqLines, "\n"))

        DA.paintVisualCards(pal)
        DA.renderAllAhCard(itemID, econKey)

        if not preserveScroll then
            state.scrollOffset = 0
        end
        DeepAnalysis.Layout(nil, nil, true)
        if not preserveScroll then
            local targetScroll = 0
            if type(restoreOpts) == "table" then
                local saved = tonumber(restoreOpts.scrollOffset) or 0
                if saved > 0 then
                    targetScroll = saved
                elseif restoreOpts.section and state.sectionAnchorY and state.sectionAnchorY[restoreOpts.section] then
                    local anchorY = state.sectionAnchorY[restoreOpts.section]
                    local viewH = (state.scrollFrame and state.scrollFrame.GetHeight and state.scrollFrame:GetHeight()) or state.viewportH or 500
                    if anchorY > viewH * 0.45 then
                        targetScroll = math.max(0, anchorY - 28)
                    end
                end
            end
            DA.setScrollOffset(targetScroll)
        end

        state.lastWindowCtx = {
            target = target,
            itemID = itemID,
            econKey = econKey,
            kind = kind,
            hasCraftBreakdown = hasCraftBreakdown,
            craftIsPerCraft = craftIsPerCraft,
            craftCostVal = craftCostVal,
            craftProfitVal = craftProfitVal,
            ql24 = ql24,
            ql7d = ql7d,
            series24 = series24,
            series7d = series7d,
            title24 = title24,
            title7d = title7d,
            vendorFloor = vendorFloor,
            liveRefPrice = liveRefPrice,
            val7d = val7d,
            snapRec = snapRec,
            snapPrice = snapPrice,
        }

        if a and a.ui and a.ui.statusText then
            a.ui.statusText:SetText("Deep Analysis | " .. DA.stripCodes(title)
                .. (econInfo and econInfo.label and (" | " .. econInfo.label) or ""))
        end
        return true
    end

    function DeepAnalysis.Render(target, preserveScroll, restoreOpts)
        if not DA.ensureBuilt() then return false end
        if not target then return false end
        local h = H() or host
        local a = app()
        local evalStarted = false
        if h and type(h.BeginEval) == "function" then
            local bank = (a and a.getUIPriceBank and a.getUIPriceBank())
                or (h.app and h.app.getUIPriceBank and h.app.getUIPriceBank())
            evalStarted = pcall(h.BeginEval, bank)
        end
        local ok, res = pcall(renderTargetBody, target, preserveScroll, restoreOpts)
        if evalStarted and h and type(h.EndEval) == "function" then
            pcall(h.EndEval)
        end
        if not ok then error(res, 0) end
        return res
    end

    function DeepAnalysis._layoutEconRangeMarkers(ec, innerW)
        if not ec or not ec.rangeTrack then return end
        local trackW = tonumber(innerW) or (ec.rangeTrack.GetWidth and tonumber(ec.rangeTrack:GetWidth())) or 0
        if trackW <= 0 then return end
        local fracs = ec._markerFracs or { 0, 0.5, 1 }
        local minF, maxF = 1, 0
        local anyShown = false
        for i, mk in ipairs(ec.rangeMarkers or {}) do
            local f = fracs[i]
            if f ~= nil then
                anyShown = true
                local cf = math.max(0, math.min(1, f))
                if cf < minF then minF = cf end
                if cf > maxF then maxF = cf end
                local mx = math.floor(cf * math.max(1, trackW - 7) + 0.5)
                mk:ClearAllPoints()
                mk:SetPoint("LEFT", ec.rangeTrack, "LEFT", mx, 0)
                mk:SetSize(7, 9)
                mk:Show()
            else
                mk:Hide()
            end
        end
        if ec.rangeSpan then
            if anyShown and maxF > minF then
                local sx = math.floor(minF * trackW + 0.5)
                local sw = math.max(4, math.floor((maxF - minF) * trackW + 0.5))
                ec.rangeSpan:ClearAllPoints()
                ec.rangeSpan:SetPoint("LEFT", ec.rangeTrack, "LEFT", sx, 0)
                ec.rangeSpan:SetSize(sw, 5)
                ec.rangeSpan:Show()
            else
                ec.rangeSpan:Hide()
            end
        end
    end

    local function updateWindowWidgetsBody(win)
        local ctx = state.lastWindowCtx
        local left = state.leftCard
        if not ctx or ctx.target ~= state.target or not left then return false end
        local nextQl
        if ctx.hasCraftBreakdown or ctx.kind ~= "item" then
            nextQl = (win == "24h") and ctx.ql24 or ctx.ql7d
            if not nextQl then return false end
        else
            nextQl = DA.buildItemDeepData(state.target, ctx.itemID, ctx.econKey)
            if not nextQl then return false end
        end
        local pal = DA.daPal()
        state.data = nextQl
        DA.paintWindowButtons(win)

        local k3 = state.kpiCards and state.kpiCards[3]
        if k3 and k3.subFs then
            if ctx.hasCraftBreakdown then
                local costPct = nextQl and nextQl.cost and nextQl.cost.pct
                local reagCount = nextQl and nextQl.movers and #nextQl.movers or (state.reagentUsedCount or 0)
                k3.subFs:SetText(win .. " " .. (costPct and DA.daPct(costPct, true) or "-")
                    .. " · " .. tostring(reagCount) .. (reagCount == 1 and " reagent" or " reagents"))
            elseif ctx.kind == "writ" or ctx.kind == "crate" or ctx.kind == "forged" then
                local kpis = (nextQl and nextQl.kpis) or {}
                local moverCount = nextQl and nextQl.movers and #nextQl.movers or 0
                k3.subFs:SetText((kpis[3] and DA.stripCodes(kpis[3].sub) or win) .. " · " .. tostring(moverCount) .. " parts")
            elseif not DA.hasSnapshotUI() and ctx.kind == "item" then
                local obsCount = nextQl and nextQl.output and nextQl.output.count or 0
                k3.subFs:SetText(obsCount > 0 and (DA.daNum(obsCount) .. " scan points · Live AH")
                    or "Scan AH to build history")
            end
        end

        if not state.chartsCollapsed then
            if state.chart24h then
                if state.chart24h.SetAlpha then state.chart24h:SetAlpha(win == "24h" and 1.0 or 0.72) end
                if state.chart24h.SetTitle and ctx.title24 then
                    state.chart24h:SetTitle((win == "24h") and (ctx.title24 .. " (Selected)") or ctx.title24)
                end
            end
            if state.chart7d then
                if state.chart7d.SetAlpha then state.chart7d:SetAlpha(win == "7d" and 1.0 or 0.72) end
                if state.chart7d.SetTitle and ctx.title7d then
                    state.chart7d:SetTitle((win == "7d") and (ctx.title7d .. " (Selected)") or ctx.title7d)
                end
            end
        end

        if left.econBarCard and not ctx.hasCraftBreakdown and ctx.kind == "item" then
            local ec = left.econBarCard
            local activeSeries = (win == "24h" and ctx.series24 and ctx.series24[1] and ctx.series24[1].points and #ctx.series24[1].points > 0)
                and ctx.series24 or ctx.series7d
            local avgWin = nil
            if activeSeries and activeSeries[1] and activeSeries[1].points and #activeSeries[1].points > 0 then
                local sum, cnt = 0, 0
                for _, pt in ipairs(activeSeries[1].points) do
                    local pv = tonumber(pt.value)
                    if pv and pv > 0 then sum = sum + pv; cnt = cnt + 1 end
                end
                if cnt > 0 then avgWin = math.floor(sum / cnt + 0.5) end
            end
            if not avgWin then
                avgWin = ctx.val7d or (ctx.snapRec and ctx.snapRec.marketValue) or ctx.snapPrice or ctx.liveRefPrice
            end
            local vFloor = (ctx.vendorFloor and ctx.vendorFloor > 0) and ctx.vendorFloor or nil
            local vLive = (ctx.liveRefPrice and ctx.liveRefPrice > 0) and ctx.liveRefPrice or nil
            local vAvg = (avgWin and avgWin > 0) and avgWin or nil
            if ec.rangeLabels and ec.rangeLabels[3] then
                ec.rangeLabels[3]:SetText((win == "24h" and "24h Avg " or "7d Avg ") .. (vAvg and DA.daMoney(vAvg, false) or "-"))
            end
            ec._markerFracs = DA.computeEconRangeFracs(vFloor, vLive, vAvg)
            DeepAnalysis._layoutEconRangeMarkers(ec)
            DA.paintVisualCards(pal)
        end

        local ovList = nextQl.overviewRows or {}
        for i = 1, 6 do
            local rowFrame = left.overviewRows and left.overviewRows[i]
            local spec = ovList[i]
            if rowFrame then
                if spec then
                    rowFrame.labelFs:SetText(tostring(spec.label or "-"))
                    rowFrame.qtyFs:SetText(tostring(spec.qtyText or ""))
                    if ctx.hasCraftBreakdown and ctx.craftIsPerCraft and spec.key == "craftCost" and ctx.craftCostVal ~= nil then
                        rowFrame.valueFs:SetText(DA.daMoney(ctx.craftCostVal, false))
                    elseif ctx.hasCraftBreakdown and ctx.craftIsPerCraft and spec.key == "profit" and ctx.craftProfitVal ~= nil then
                        rowFrame.valueFs:SetText(DA.daMoney(ctx.craftProfitVal, true))
                    else
                        rowFrame.valueFs:SetText(DA.formatOverviewValue(spec))
                    end
                    local pct = spec.series and spec.series.pct
                    if spec.fixed then
                        rowFrame.deltaFs:SetText(spec.tag or "FIXED")
                        rowFrame._deltaColKey = "textMuted"
                    elseif pct ~= nil then
                        rowFrame.deltaFs:SetText(DA.daPct(pct, true))
                        local good = spec.lowerIsBetter and (pct < 0) or (not spec.lowerIsBetter and pct > 0)
                        local bad = spec.lowerIsBetter and (pct > 0) or (not spec.lowerIsBetter and pct < 0)
                        rowFrame._deltaColKey = good and "accentGreen" or (bad and "accentRed" or "textMuted")
                    else
                        rowFrame.deltaFs:SetText("-")
                        rowFrame._deltaColKey = "textMuted"
                    end
                    DA.setTextColor(rowFrame.deltaFs, pal[rowFrame._deltaColKey] or pal.textMuted)
                    local days = spec.series and (spec.series.days or spec.series.count)
                    local unit = (spec.series and spec.series.unit) or (win == "24h" and "h" or "d")
                    rowFrame.covFs:SetText((days and days > 0) and (tostring(days) .. unit) or "-")
                    rowFrame:Show()
                else
                    rowFrame:Hide()
                end
            end
        end

        local movers = nextQl.movers or {}
        local usedReagents = state.reagentUsedCount or 0
        if #movers > 0 and usedReagents > 0 then
            local moversByID, moversByName = {}, {}
            for _, m in ipairs(movers) do
                local mid = tonumber(m.itemID or (m.item and m.item.itemID))
                if mid and mid > 0 and not moversByID[mid] then moversByID[mid] = m end
                if type(m.name) == "string" and m.name ~= "" and not moversByName[m.name] then moversByName[m.name] = m end
            end
            for idx = 1, usedReagents do
                local row = state.reagentRows and state.reagentRows[idx]
                local m = row and ((row.itemID and moversByID[row.itemID]) or (row.itemName and moversByName[row.itemName]) or movers[idx]) or nil
                if row and m then
                    local isVendor = (m.pureVendor == true) or (m.fixed == true)
                    if isVendor then
                        row.tagFs:SetText("VENDOR")
                        row._tagColKey = "textMuted"
                    elseif m.deltaPct ~= nil then
                        row.tagFs:SetText(DA.daPct(m.deltaPct, true))
                        row._tagColKey = (m.deltaPct < 0) and "accentGreen" or ((m.deltaPct > 0) and "accentRed" or "textMuted")
                    else
                        row.tagFs:SetText(m.role or "-")
                        row._tagColKey = "textMuted"
                    end
                    DA.setTextColor(row.tagFs, pal[row._tagColKey] or pal.textMuted)
                end
            end
        end

        local usedInShown = state.usedInShownCount or 0
        if usedInShown > 0 and state.usedInRows then
            local h = H() or host
            local ms = h and h.MarketScan
            local trendFn = (win == "24h") and (ms and ms.GetItemTrend24h) or (ms and ms.GetItemTrend7d)
            local trendKey = (win == "24h") and "_trend24" or "_trend7d"
            local uStart = tonumber(state.usedInPageStart) or 1
            local uEntries = state._usedInEntries
            for i = 1, usedInShown do
                local row = state.usedInRows[i]
                if row and row.tagFs then
                    local oid = tonumber(row.itemID)
                    local entry = (type(uEntries) == "table") and uEntries[uStart + i - 1] or nil
                    local tPct = nil
                    local cachedTrend = (entry and entry.outID == oid) and entry[trendKey] or nil
                    if cachedTrend ~= nil then
                        if cachedTrend ~= false then tPct = cachedTrend end
                    elseif oid and oid > 0 and type(trendFn) == "function" then
                        local ok, tObj = pcall(trendFn, oid, ctx.econKey)
                        if ok and type(tObj) == "table" and tObj.trendPct ~= nil then
                            tPct = tonumber(tObj.trendPct)
                        end
                        if entry and entry.outID == oid then
                            entry[trendKey] = (tPct ~= nil) and tPct or false
                        end
                    end
                    if tPct ~= nil then
                        row.tagFs:SetText(DA.daPct(tPct, true))
                        row._tagColKey = (tPct > 0) and "accentGreen" or ((tPct < 0) and "accentRed" or "textMuted")
                    else
                        row.tagFs:SetText("-")
                        row._tagColKey = "textMuted"
                    end
                    DA.setTextColor(row.tagFs, pal[row._tagColKey] or pal.textMuted)
                end
            end
        end
        return true
    end

    function DeepAnalysis._updateWindowWidgets(win)
        local h = H() or host
        local a = app()
        local evalStarted = false
        if h and type(h.BeginEval) == "function" then
            local bank = (a and a.getUIPriceBank and a.getUIPriceBank())
                or (h.app and h.app.getUIPriceBank and h.app.getUIPriceBank())
            evalStarted = pcall(h.BeginEval, bank)
        end
        local ok, res = pcall(updateWindowWidgetsBody, win)
        if evalStarted and h and type(h.EndEval) == "function" then
            pcall(h.EndEval)
        end
        if not ok then error(res, 0) end
        return res
    end

    function DeepAnalysis.ShowTarget(target, restoreOpts)
        return DeepAnalysis.Render(target, false, restoreOpts)
    end

    function DeepAnalysis.Invalidate()
        state.qlDualCache = nil
        state.lastWindowCtx = nil
        state._qrCachedIDs = nil
        state.deBD = nil
        state._deBDCheckedTarget = nil
        state._deBDCheckedItemID = nil
        state._usedInEntries = nil
        state._usedInCacheKey = nil
        state._usedInRecsRef = nil
        state.dirtyThemeRender = true
    end

    function DeepAnalysis.Refresh()
        local a = app()
        if a and a._openingDeepAnalysis then return false end
        local tgt = (a and a._deepAnalysisTarget) or state.target
        if not tgt then
            if a and a.activeTab == "deep_analysis" then
                return DeepAnalysis.ShowEmptyPicker()
            end
            return false
        end
        if state.built and not isRootVisible() then
            state.dirtyThemeRender = true
            return false
        end
        return DeepAnalysis.Render(tgt, true)
    end

    function DeepAnalysis.GetState()
        local a = app()
        return {
            built = state.built,
            target = state.target,
            data = state.data,
            window = state.window,
            scrollOffset = state.scrollOffset,
            lastDrillSection = state.lastDrillSection,
            sectionAnchorY = state.sectionAnchorY,
            dirtyThemeRender = state.dirtyThemeRender == true,
            emptyPickerShown = (state.emptyCard and state.emptyCard:IsShown()) and true or false,
            itemSearchDropShown = (state.header and state.header.itemSearchDrop and state.header.itemSearchDrop:IsShown()) and true or false,
            itemSearchCount = state._itemSearchResults and #state._itemSearchResults or 0,
            favWatched = (state.header and state.header.favBtn and state.header.favBtn._watched) and true or false,
            chartsCollapsed = state.chartsCollapsed == true,
            charts24Pts = state.charts24Pts or 0,
            charts7dPts = state.charts7dPts or 0,
            vcShown = (state.vcCard and state.vcCard:IsShown()) and true or false,
            vcRow = state.vcRow,
            vcCapUsed = state.vcCapUsed or 0,
            vcHistBuckets = state.vcHistBuckets,
            deShown = (state.deCard and state.deCard:IsShown()) and true or false,
            deStatUsed = state.deStatUsed or 0,
            deOutcomeCount = state.deOutcomeUsed or 0,
            gphShown = (state.gphCard and state.gphCard:IsShown()) and true or false,
            gphRows = state.gphRows or {},
            gphCraftSec = state.gphModel and state.gphModel.craftSec or nil,
            gphDePerItemSec = state.gphModel and state.gphModel.dePerItemSec or nil,
            gphStationInfo = state.gphModel and state.gphModel.stationInfo or nil,
            hasCraftBreakdown = state.hasCraftBreakdown == true,
            craftSourceKind = state.craftSourceKind,
            craftSourceText = state.craftSourceText,
            reagentUsedCount = state.reagentUsedCount or 0,
            usedInTotalCount = state.usedInTotalCount or 0,
            usedInShownCount = state.usedInShownCount or 0,
            usedInExpanded = state.usedInExpanded == true,
            usedInPage = state.usedInPage or 1,
            usedInTotalPages = state.usedInTotalPages or 1,
            usedInPageSize = USED_IN_PAGE_SIZE,
            allAhShown = (state.allAhCard and state.allAhCard:IsShown()) and true or false,
            allAhUsed = state.allAhUsedCount or 0,
            allAhFilter = state.allAhFilter,
            allAhSortCol = state.allAhSortCol,
            allAhSortAsc = state.allAhSortAsc,
            allAhRows = state.allAhRows,
            stackDepth = (a and a._deepAnalysisStack) and #a._deepAnalysisStack or 0,
        }
    end
end)()
