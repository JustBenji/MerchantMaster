local addonName, host = ...
host.Analytics = host.Analytics or {}
local ns = host.Analytics

local Tooltips = {}
ns.Tooltips = Tooltips
local seen = setmetatable({}, { __mode = "k" })
local clearHooked = setmetatable({}, { __mode = "k" })
local origHostFormatMoney = host and host.FormatMoneyCompact or nil

local function secret(value)
    if _G.issecretvalue then
        local ok, result = pcall(_G.issecretvalue, value)
        return not ok or result == true
    end
    return false
end

local function secretTable(value)
    if _G.issecrettable then
        local ok, result = pcall(_G.issecrettable, value)
        return not ok or result == true
    end
    return false
end

local function number(value)
    if secret(value) then return nil end
    local n = tonumber(value)
    return (n and n == n and n ~= math.huge and n ~= -math.huge) and n or nil
end

local function field(tbl, name)
    if type(tbl) ~= "table" or secretTable(tbl) then return nil end
    local ok, value = pcall(function() return tbl[name] end)
    if ok and not secret(value) then return value end
end

local TooltipPrefs = { _rev = 0 }
host.TooltipPrefs = TooltipPrefs
ns.TooltipPrefs = TooltipPrefs

local DEFAULTS = {
    -- Global
    ttEnabled = true,
    ttPriceFormat = "colored",
    ttModifier = "none",
    ttShiftDetails = false,
    -- Market & Pricing
    ttMarketEnabled = true,
    ttMinBuyout = true,
    ttMarketValue = true,
    ttListedCount = true,
    ttVendorSell = false,
    -- Crafting & Disenchant
    tooltipCraftCost = false,
    ttCraftProfit = true,
    tooltipDEValue = true,
    ttDEArcaneSalvager = true,
    tooltipDEBreakdown = true,
    crateTooltips = true,
    -- Accounting
    anTooltips = true,
    ttAccSell = true,
    ttAccBasis = true,
    ttAccBreakEven = true,
    ttAccProfit = true,
    ttAccLastSold = true,
    ttAccSaleRate = true,
    ttAccSlowing = true,
    ttHideEmpty = true,
    -- Inventory
    anTooltipInventory = true,
    ttInvByChar = true,
    ttInvHideZero = true,
    ttInvCompact = true,
}
TooltipPrefs.DEFAULTS = DEFAULTS

local VALID_MODIFIERS = {
    none = true,
    shift = true,
    alt = true,
    ctrl = true,
}

local COLORS = {
    header      = { 1.00, 0.82, 0.00 },
    headerRight = { 0.62, 0.66, 0.72 },
    label       = { 0.90, 0.92, 0.95 },
    value       = { 0.96, 0.97, 0.99 },
    alt         = { 0.86, 0.72, 0.54 },
    breakdown   = { 0.84, 0.86, 0.90 },
    positive    = { 0.28, 0.88, 0.45 },
    negative    = { 1.00, 0.38, 0.36 },
    arcane      = { 0.78, 0.64, 1.00 },
    slowing     = { 1.00, 0.68, 0.18 },
    muted       = { 0.62, 0.66, 0.72 },
    dimmed      = { 0.42, 0.45, 0.50 },
}
TooltipPrefs.COLORS = COLORS

local ICON_GOLD   = "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:2:0|t"
local ICON_SILVER = "|TInterface\\MoneyFrame\\UI-SilverIcon:12:12:2:0|t"
local ICON_COPPER = "|TInterface\\MoneyFrame\\UI-CopperIcon:12:12:2:0|t"

local LETTER_GOLD   = "|cffffd100g|r"
local LETTER_SILVER = "|cffc7c7ccs|r"
local LETTER_COPPER = "|cffeda55fc|r"

local DIM_HEX = "|cff6b7380"

local COMPACT_PRESET = {
    ttEnabled = true,
    ttShiftDetails = true,
    ttMarketEnabled = true,
    ttMinBuyout = true,
    ttMarketValue = true,
    ttListedCount = false,
    ttVendorSell = false,
    tooltipCraftCost = false,
    ttCraftProfit = false,
    tooltipDEValue = true,
    ttDEArcaneSalvager = false,
    tooltipDEBreakdown = false,
    crateTooltips = true,
    anTooltips = true,
    ttAccSell = true,
    ttAccBasis = false,
    ttAccBreakEven = true,
    ttAccProfit = true,
    ttAccLastSold = false,
    ttAccSaleRate = false,
    ttAccSlowing = true,
    ttHideEmpty = true,
    anTooltipInventory = true,
    ttInvByChar = false,
    ttInvHideZero = true,
    ttInvCompact = true,
}

function TooltipPrefs.EnsureNewInstallDefaults(db)
    db = db or _G.MerchantMasterDB
    if type(db) ~= "table" or secretTable(db) then return false end
    if db.ttDefaultsVersion ~= nil then return false end
    -- Only seed compact defaults on truly unconfigured installs (preserve existing users/tests)
    if db.anTooltips ~= nil or db.ttEnabled ~= nil or db.ttMarketEnabled ~= nil
        or db.tooltipDEBreakdown ~= nil or db.ttInvByChar ~= nil then
        db.ttDefaultsVersion = 1
        return false
    end
    for k, v in pairs(COMPACT_PRESET) do
        if db[k] == nil then
            db[k] = v
        end
    end
    db.ttDefaultsVersion = 2
    TooltipPrefs._rev = (TooltipPrefs._rev or 0) + 1
    return true
end

function TooltipPrefs.Get(key)
    local db = _G.MerchantMasterDB
    local raw = nil
    if type(db) == "table" and not secretTable(db) then
        if db.ttDefaultsVersion == nil then
            TooltipPrefs.EnsureNewInstallDefaults(db)
        end
        raw = db[key]
        if secret(raw) then raw = nil end
    end
    if key == "ttPriceFormat" then
        if raw == "icons" then return "icons" end
        return "colored"
    elseif key == "ttModifier" then
        if type(raw) == "string" then
            local low = raw:lower()
            if VALID_MODIFIERS[low] then return low end
        end
        return "none"
    end
    if raw ~= nil then
        return raw
    end
    return DEFAULTS[key]
end

local function normalizePrefValue(key, val)
    if key == "ttPriceFormat" then
        return (val == "icons") and "icons" or "colored"
    elseif key == "ttModifier" then
        if type(val) == "string" then
            local low = val:lower()
            if VALID_MODIFIERS[low] then return low end
        end
        return "none"
    elseif type(DEFAULTS[key]) == "boolean" then
        return val and true or false
    end
    return val
end

local function syncExternalControls(key, val)
    local app = host and host.app
    local ui = app and app.ui
    if key == "crateTooltips" and ui then
        if ui.optCrateTooltipCheck and ui.optCrateTooltipCheck.SetChecked then
            pcall(ui.optCrateTooltipCheck.SetChecked, ui.optCrateTooltipCheck, val and true or false)
        end
        if ui.crateTooltipCheck and ui.crateTooltipCheck.SetChecked then
            pcall(ui.crateTooltipCheck.SetChecked, ui.crateTooltipCheck, val and true or false)
        end
    end
end

function TooltipPrefs.Set(key, val)
    if type(_G.MerchantMasterDB) ~= "table" then
        _G.MerchantMasterDB = {}
    end
    local normalized = normalizePrefValue(key, val)
    _G.MerchantMasterDB[key] = normalized
    TooltipPrefs._rev = (TooltipPrefs._rev or 0) + 1
    syncExternalControls(key, normalized)
    TooltipPrefs.InvalidateAll()
    return normalized
end

local PRESETS = {
    all = {
        ttEnabled = true,
        ttShiftDetails = false,
        ttMarketEnabled = true,
        ttMinBuyout = true,
        ttMarketValue = true,
        ttListedCount = true,
        ttVendorSell = true,
        tooltipCraftCost = true,
        ttCraftProfit = true,
        tooltipDEValue = true,
        ttDEArcaneSalvager = true,
        tooltipDEBreakdown = true,
        crateTooltips = true,
        anTooltips = true,
        ttAccSell = true,
        ttAccBasis = true,
        ttAccBreakEven = true,
        ttAccProfit = true,
        ttAccLastSold = true,
        ttAccSaleRate = true,
        ttAccSlowing = true,
        ttHideEmpty = false,
        anTooltipInventory = true,
        ttInvByChar = true,
        ttInvHideZero = false,
        ttInvCompact = true,
    },
    compact = COMPACT_PRESET,
}

function TooltipPrefs.ApplyPreset(name)
    if type(name) ~= "string" then return false end
    local presetKey = name:lower()
    local source
    if presetKey == "reset" then
        source = DEFAULTS
    else
        source = PRESETS[presetKey]
    end
    if not source then return false end
    if type(_G.MerchantMasterDB) ~= "table" then
        _G.MerchantMasterDB = {}
    end
    local db = _G.MerchantMasterDB
    for k, v in pairs(source) do
        db[k] = v
        syncExternalControls(k, v)
    end
    TooltipPrefs._rev = (TooltipPrefs._rev or 0) + 1
    TooltipPrefs.InvalidateAll()
    return true
end

function TooltipPrefs.IsModifierSatisfied()
    local mod = TooltipPrefs.Get("ttModifier")
    if mod == "shift" then
        if _G.IsShiftKeyDown then
            local ok, v = pcall(_G.IsShiftKeyDown)
            return ok and not secret(v) and v == true
        end
        return false
    elseif mod == "alt" then
        if _G.IsAltKeyDown then
            local ok, v = pcall(_G.IsAltKeyDown)
            return ok and not secret(v) and v == true
        end
        return false
    elseif mod == "ctrl" then
        if _G.IsControlKeyDown then
            local ok, v = pcall(_G.IsControlKeyDown)
            return ok and not secret(v) and v == true
        end
        return false
    end
    return true
end

function TooltipPrefs.FormatMoney(copper, dimmed, signed)
    if secret(copper) or type(copper) ~= "number" or copper ~= copper or copper == math.huge or copper == -math.huge then
        return dimmed and (DIM_HEX .. "-|r") or "|cff9ea8b8-|r"
    end
    local fmt = TooltipPrefs.Get("ttPriceFormat")
    if not dimmed and host and host.Theme and type(host.Theme.HasEffectiveCurrencyOverride) == "function"
        and host.Theme.HasEffectiveCurrencyOverride("tooltips") and type(host.Theme.FormatCurrency) == "function" then
        return host.Theme.FormatCurrency(copper, { section = "tooltips", signed = signed })
    end
    if not dimmed and fmt ~= "icons" and host and type(host.FormatMoneyCompact) == "function"
        and host.FormatMoneyCompact ~= origHostFormatMoney then
        local ok, result = pcall(host.FormatMoneyCompact, copper)
        if ok and not secret(result) and result ~= nil then
            return tostring(result)
        end
    end
    local val = math.floor(math.abs(copper) + 0.5)
    local neg = copper < 0 and val > 0
    local gold = math.floor(val / 10000)
    local silver = math.floor((val % 10000) / 100)
    local cop = val % 100
    local sign = neg and "-" or ((signed and val > 0) and "+" or "")

    local gUnit, sUnit, cUnit
    if fmt == "icons" then
        gUnit, sUnit, cUnit = ICON_GOLD, ICON_SILVER, ICON_COPPER
    elseif dimmed then
        gUnit, sUnit, cUnit = "g", "s", "c"
    else
        gUnit, sUnit, cUnit = LETTER_GOLD, LETTER_SILVER, LETTER_COPPER
    end

    local parts = {}
    if gold > 0 then
        parts[#parts + 1] = string.format("%d%s", gold, gUnit)
        if silver > 0 or cop > 0 then
            parts[#parts + 1] = string.format("%02d%s", silver, sUnit)
        end
        if cop > 0 then
            parts[#parts + 1] = string.format("%02d%s", cop, cUnit)
        end
    elseif silver > 0 then
        parts[#parts + 1] = string.format("%d%s", silver, sUnit)
        if cop > 0 then
            parts[#parts + 1] = string.format("%02d%s", cop, cUnit)
        end
    else
        parts[#parts + 1] = string.format("%d%s", cop, cUnit)
    end

    local out = sign .. table.concat(parts, " ")
    if dimmed then
        return DIM_HEX .. out .. "|r"
    end
    return out
end

local function money(value, signed)
    return TooltipPrefs.FormatMoney(value, false, signed)
end

local function makePreviewRow(left, right, colL, colR, enabled, isHeader)
    local d = COLORS.dimmed
    local cL = enabled and (colL or COLORS.label) or d
    local cR = enabled and (colR or COLORS.value) or d
    return {
        left = left or "",
        right = right or "",
        rL = cL[1], gL = cL[2], bL = cL[3],
        rR = cR[1], gR = cR[2], bR = cR[3],
        enabled = enabled and true or false,
        isHeader = isHeader and true or false,
    }
end

local function formatInvCounts(bags, bank, mail, inTransit, ah, compact, gear)
    gear = gear or 0
    local charTotal = bags + bank + mail + inTransit + ah + gear
    if compact then
        local extra = ""
        if inTransit > 0 then extra = extra .. ", " .. tostring(inTransit) .. " transit" end
        if gear > 0 then extra = extra .. ", " .. tostring(gear) .. " gear" end
        return string.format("%d (%d bags, %d bank, %d mail, %d AH%s)", charTotal, bags, bank, mail, ah, extra)
    end
    local extra = gear > 0 and (", Gear " .. tostring(gear)) or ""
    return string.format("Bags %d, Bank %d, Mail %d, In-Transit %d, AH %d%s", bags, bank, mail, inTransit, ah, extra)
end

function TooltipPrefs.BuildPreviewLines(sampleKey)
    local key = (sampleKey == "silk_cloth" or sampleKey == "waylaid_crate") and sampleKey or "green_lens"
    local master = TooltipPrefs.Get("ttEnabled") ~= false
    local mktOn = master and TooltipPrefs.Get("ttMarketEnabled") ~= false
    local showMin = mktOn and TooltipPrefs.Get("ttMinBuyout") ~= false
    local showMktVal = mktOn and TooltipPrefs.Get("ttMarketValue") ~= false
    local showListed = mktOn and TooltipPrefs.Get("ttListedCount") ~= false
    local showVendor = mktOn and TooltipPrefs.Get("ttVendorSell") == true

    local showCraft = master and TooltipPrefs.Get("tooltipCraftCost") == true
    local showCraftProfit = showCraft and TooltipPrefs.Get("ttCraftProfit") ~= false
    local showDE = master and TooltipPrefs.Get("tooltipDEValue") ~= false
    local showDEAS = showDE and TooltipPrefs.Get("ttDEArcaneSalvager") ~= false
    local showDEBD = showDE and TooltipPrefs.Get("tooltipDEBreakdown") ~= false
    local showCrate = master and TooltipPrefs.Get("crateTooltips") ~= false

    local accOn = master and TooltipPrefs.Get("anTooltips") ~= false
    local showAccSell = accOn and TooltipPrefs.Get("ttAccSell") ~= false
    local showAccBasis = accOn and TooltipPrefs.Get("ttAccBasis") ~= false
    local showAccBE = accOn and TooltipPrefs.Get("ttAccBreakEven") ~= false
    local showAccProfit = accOn and TooltipPrefs.Get("ttAccProfit") ~= false
    local showAccLast = accOn and TooltipPrefs.Get("ttAccLastSold") ~= false
    local showAccRate = accOn and TooltipPrefs.Get("ttAccSaleRate") ~= false
    local showAccSlow = accOn and TooltipPrefs.Get("ttAccSlowing") ~= false
    local hideEmpty = TooltipPrefs.Get("ttHideEmpty") ~= false

    local invOn = master and TooltipPrefs.Get("anTooltipInventory") ~= false
    local invByChar = invOn and TooltipPrefs.Get("ttInvByChar") ~= false
    local invHideZero = TooltipPrefs.Get("ttInvHideZero") ~= false
    local invCompact = TooltipPrefs.Get("ttInvCompact") ~= false
    local showShiftHint = master and TooltipPrefs.Get("ttShiftDetails") == true and TooltipPrefs.Get("ttModifier") == "none"

    local fmt = TooltipPrefs.FormatMoney
    local rows = {}
    local function push(left, right, colL, colR, enabled, isHeader)
        rows[#rows + 1] = makePreviewRow(left, right, colL, colR, enabled, isHeader)
    end

    if key == "waylaid_crate" then
        local header = {
            name = "Waylaid Crate: Journeyman Ore",
            qualityRGB = { 0.12, 1.00, 0.00 },
            subtitle = "Quest Item  Waylaid Supplies",
            sellPrice = "",
        }
        -- Waylaid Crate section
        push("MerchantMaster Waylaid Crate", "+40 Favor", COLORS.header, COLORS.positive, showCrate, true)
        push("  * 20x Iron Ore (Ready)", fmt(42000, not showCrate) .. " (" .. fmt(2100, not showCrate) .. " ea)", COLORS.label, COLORS.value, showCrate, false)
        push("    20x Mithril Ore", fmt(64000, not showCrate) .. " (" .. fmt(3200, not showCrate) .. " ea)", COLORS.alt, COLORS.headerRight, showCrate, false)
        push("  Fill Cost", fmt(42000, not showCrate), COLORS.label, COLORS.value, showCrate, false)
        push("  Net Cost", fmt(27000, not showCrate), COLORS.label, COLORS.value, showCrate, false)
        push("  Price / Favor", fmt(675, not showCrate), COLORS.header, COLORS.value, showCrate, false)
        push("  Reputation", "+50 Rep", COLORS.label, COLORS.headerRight, showCrate, false)
        push("  Cost / Rep (inc. crate)", fmt(540, not showCrate), COLORS.label, COLORS.value, showCrate, false)

        -- Market section
        push("MerchantMaster Market", "5m ago", COLORS.header, COLORS.headerRight, mktOn, true)
        push("  Min Buyout", fmt(18500, not showMin), COLORS.label, COLORS.value, showMin, false)
        local trendStr = showMktVal and " |cffff615c(-3.6%)|r" or (" " .. DIM_HEX .. "(-3.6%)|r")
        push("  Market Value (7d)", fmt(19200, not showMktVal) .. trendStr, COLORS.label, COLORS.value, showMktVal, false)
        push("  Listed Supply", "6 auctions", COLORS.label, COLORS.value, showListed, false)

        -- Inventory section
        push("MerchantMaster Inventory", "", COLORS.header, COLORS.headerRight, invOn, true)
        push("  Total Inventory", "2 total", COLORS.label, COLORS.value, invOn, false)
        push("    Mainbank", formatInvCounts(2, 0, 0, 0, 0, invCompact), COLORS.alt, COLORS.headerRight, invByChar, false)
        push("    Bankalt", formatInvCounts(0, 0, 0, 0, 0, invCompact), COLORS.alt, COLORS.headerRight, invByChar and not invHideZero, false)
        if showShiftHint and invOn and not invByChar then
            push("  Hold Shift for details", "", COLORS.muted, COLORS.muted, true, false)
        end

        return { header = header, rows = rows }
    elseif key == "silk_cloth" then
        local header = {
            name = "Silk Cloth",
            qualityRGB = { 1.00, 1.00, 1.00 },
            subtitle = "Trade Goods  Cloth (Stack of 20)",
            sellPrice = "Sell Price: " .. fmt(150, false),
        }
        -- Market section
        push("MerchantMaster Market", "3m ago", COLORS.header, COLORS.headerRight, mktOn, true)
        push("  Min Buyout", fmt(450, not showMin), COLORS.label, COLORS.value, showMin, false)
        local trendStr = showMktVal and " |cffff615c(-8.2%)|r" or (" " .. DIM_HEX .. "(-8.2%)|r")
        push("  Market Value (7d)", fmt(490, not showMktVal) .. trendStr, COLORS.label, COLORS.value, showMktVal, false)
        push("  Listed Supply", "1840 auctions", COLORS.label, COLORS.value, showListed, false)
        push("  Vendor Sell Price", fmt(150, not showVendor), COLORS.label, COLORS.value, showVendor, false)

        -- Accounting section
        push("MerchantMaster Accounting", "(per 1)", COLORS.header, COLORS.headerRight, accOn, true)
        push("  Avg Sell", fmt(480, not showAccSell), COLORS.label, COLORS.value, showAccSell, false)
        push("  Avg Buy", fmt(390, not showAccBasis), COLORS.label, COLORS.value, showAccBasis, false)
        local showZeroBasis = showAccBasis and not hideEmpty
        push("  Current Basis", fmt(0, not showZeroBasis), COLORS.label, COLORS.value, showZeroBasis, false)
        if showAccBE then
            push("  Your Buy Cost", fmt(390, not showAccBE) .. " |cff9ea8b8(BE " .. fmt(411, not showAccBE) .. ")|r", COLORS.label, COLORS.value, showAccBE, false)
        end
        push("  Avg Profit", fmt(66, not showAccProfit, true), COLORS.label, COLORS.positive, showAccProfit, false)
        push("  Last Sold", fmt(475, not showAccLast), COLORS.label, COLORS.value, showAccLast, false)
        push("  Sale Rate / Expires", "84% / 1", COLORS.label, COLORS.value, showAccRate, false)
        push("  Slowing", "Review price or listing", COLORS.slowing, COLORS.slowing, showAccSlow, false)

        -- Inventory section
        if not accOn and invOn then
            push("MerchantMaster Inventory", "", COLORS.header, COLORS.headerRight, invOn, true)
        end
        push("  Total Inventory", "120 total", COLORS.label, COLORS.value, invOn, false)
        push("    Mainbank", formatInvCounts(40, 40, 0, 0, 0, invCompact), COLORS.alt, COLORS.headerRight, invByChar, false)
        push("    Tailor", formatInvCounts(20, 0, 0, 0, 20, invCompact), COLORS.alt, COLORS.headerRight, invByChar, false)
        push("    Herbalt", formatInvCounts(0, 0, 0, 0, 0, invCompact), COLORS.alt, COLORS.headerRight, invByChar and not invHideZero, false)
        if showShiftHint and (accOn or invOn) then
            push("  Hold Shift for details", "", COLORS.muted, COLORS.muted, true, false)
        end

        return { header = header, rows = rows }
    end

    -- Default: "green_lens"
    local header = {
        name = "Green Lens",
        qualityRGB = { 0.00, 0.44, 0.87 },
        subtitle = "Item Level 48  Head (Cloth)",
        sellPrice = "Sell Price: " .. fmt(8425, false),
    }

    -- 1. Market & Pricing
    push("MerchantMaster Market", "12m ago", COLORS.header, COLORS.headerRight, mktOn, true)
    push("  Min Buyout", fmt(485000, not showMin), COLORS.label, COLORS.value, showMin, false)
    local trendStr = showMktVal and " |cff47e073(+6.2%)|r" or (" " .. DIM_HEX .. "(+6.2%)|r")
    push("  Market Value (7d)", fmt(520000, not showMktVal) .. trendStr, COLORS.label, COLORS.value, showMktVal, false)
    push("  Listed Supply", "14 auctions", COLORS.label, COLORS.value, showListed, false)
    push("  Vendor Sell Price", fmt(8425, not showVendor), COLORS.label, COLORS.value, showVendor, false)

    -- 2. Crafting & Disenchant
    local econOn = showCraft or showDE
    push("MerchantMaster Crafting & DE", "", COLORS.header, COLORS.headerRight, econOn, true)
    push("  Craft Cost (est.)", fmt(342000, not showCraft), COLORS.label, COLORS.value, showCraft, false)
    push("  Craft Profit (est.)", fmt(118750, not showCraftProfit, true), COLORS.label, COLORS.positive, showCraftProfit, false)
    push("  DE Value (est.)", fmt(195000, not showDE), COLORS.label, COLORS.value, showDE, false)
    push("  DE Value (AS +20%)", fmt(234000, not showDEAS), COLORS.arcane, COLORS.arcane, showDEAS, false)
    push("  DE Learning", "Learned: 12 casts", COLORS.label, COLORS.positive, showDE, false)
    local shardLbl = showDEBD and "    75% |cff0070ddSmall Radiant Shard|r x1.0 |cffffd100[1]|r"
        or "    75% Small Radiant Shard x1.0 [1]"
    local dustLbl = showDEBD and "    25% |cffffffffVision Dust|r x2.5 |cffffd100[2-3]|r"
        or "    25% Vision Dust x2.5 [2-3]"
    push(shardLbl, fmt(165000, not showDEBD), COLORS.breakdown, COLORS.value, showDEBD, false)
    push(dustLbl, fmt(30000, not showDEBD), COLORS.breakdown, COLORS.value, showDEBD, false)

    -- 3. Accounting
    push("MerchantMaster Accounting", "(per 1)", COLORS.header, COLORS.headerRight, accOn, true)
    push("  Avg Sell", fmt(510000, not showAccSell), COLORS.label, COLORS.value, showAccSell, false)
    push("  Min / Max Sell", fmt(475000, not showAccSell) .. " / " .. fmt(560000, not showAccSell), COLORS.label, COLORS.value, showAccSell, false)
    local lensBasisRight = fmt(342000, not showAccBasis)
    if showAccBE and showAccBasis then
        lensBasisRight = lensBasisRight .. " |cff9ea8b8(Craft, BE " .. fmt(360000, not showAccBasis) .. ")|r"
    end
    push("  Current Basis", lensBasisRight, COLORS.label, COLORS.value, showAccBasis, false)
    if showAccBE and not showAccBasis then
        push("  Your Craft Cost", fmt(342000, false) .. " |cff9ea8b8(BE " .. fmt(360000, false) .. ")|r", COLORS.label, COLORS.value, true, false)
    end
    push("  Avg Profit", fmt(142500, not showAccProfit, true), COLORS.label, COLORS.positive, showAccProfit, false)
    push("  Last Sold", fmt(495000, not showAccLast), COLORS.label, COLORS.value, showAccLast, false)
    push("  Sale Rate / Expires", "68% / 2", COLORS.label, COLORS.value, showAccRate, false)
    push("  Slowing", "Review price or listing", COLORS.slowing, COLORS.slowing, showAccSlow, false)

    -- 4. Inventory (includes zero-count alt row so ttInvHideZero visibly dims/shows it)
    if not accOn and invOn then
        push("MerchantMaster Inventory", "", COLORS.header, COLORS.headerRight, invOn, true)
    end
    push("  Total Inventory", "3 total", COLORS.label, COLORS.value, invOn, false)
    push("    Mainbank", formatInvCounts(1, 1, 0, 0, 0, invCompact), COLORS.alt, COLORS.headerRight, invByChar, false)
    push("    Crafter", formatInvCounts(0, 0, 0, 0, 1, invCompact), COLORS.alt, COLORS.headerRight, invByChar, false)
    push("    Bankalt", formatInvCounts(0, 0, 0, 0, 0, invCompact), COLORS.alt, COLORS.headerRight, invByChar and not invHideZero, false)
    if showShiftHint and (accOn or invOn) then
        push("  Hold Shift for details", "", COLORS.muted, COLORS.muted, true, false)
    end

    return { header = header, rows = rows }
end

local function add(tooltip, left, right, rL, gL, bL, rR, gR, bR)
    if right ~= nil and type(tooltip.AddDoubleLine) == "function" then
        if rL ~= nil then
            pcall(tooltip.AddDoubleLine, tooltip, left, right, rL, gL, bL, rR, gR, bR)
        else
            pcall(tooltip.AddDoubleLine, tooltip, left, right)
        end
    elseif type(tooltip.AddLine) == "function" then
        local txt = right ~= nil and (left .. "  " .. right) or left
        if rL ~= nil then
            pcall(tooltip.AddLine, tooltip, txt, rL, gL, bL)
        else
            pcall(tooltip.AddLine, tooltip, txt)
        end
    end
end

local function discoverItem(tooltip, itemID, stackCount)
    local link, count
    if secret(itemID) then return nil end
    local explicitID = number(itemID)
    if not explicitID and type(itemID) == "string" then explicitID = tonumber(itemID:match("item:(%d+)")) end
    itemID = explicitID
    local data
    if tooltip.GetTooltipData then
        local ok, result = pcall(tooltip.GetTooltipData, tooltip)
        if ok and type(result) == "table" and not secretTable(result) and not secret(result) then data = result end
    end
    if data then
        if not itemID then
            local raw = not secret(data.itemID) and data.itemID or (not secret(data.id) and data.id)
            itemID = number(raw)
            link = not secret(data.hyperlink) and data.hyperlink or (not secret(data.link) and data.link)
        end
        count = number(data.stackCount) or number(data.quantity) or number(data.count)
        if not count and type(data.args) == "table" and not secretTable(data.args) then
            for _, value in pairs(data.args) do
                if type(value) == "string" and not secret(value) then
                    link = link or value:match("item:%d+[^|]*") and value
                    if link then break end
                end
            end
        end
    end
    if tooltip.GetItem then
        local ok, _, gotLink = pcall(tooltip.GetItem, tooltip)
        if ok and not secret(gotLink) then link = link or gotLink end
    end
    if not itemID and type(link) == "string" then itemID = tonumber(link:match("item:(%d+)")) end
    count = number(stackCount) or count
    if not count or not itemID then
        local owner
        if tooltip.GetOwner then
            local ok, result = pcall(tooltip.GetOwner, tooltip)
            if ok and not secret(result) and not secretTable(result) then owner = result end
        end
        if owner then
            local bag, slot, parent
            local verifiedContainer = false
            local verifiedPaperDoll = false
            if owner.GetBagID then
                local ok, value = pcall(owner.GetBagID, owner)
                if ok then
                    bag = number(value)
                    if bag ~= nil then verifiedContainer = true end
                end
            elseif type(owner.bagID) == "number" and not secret(owner.bagID) then
                bag = number(owner.bagID)
                if bag ~= nil then verifiedContainer = true end
            end
            if owner.GetSlotID then
                local ok, value = pcall(owner.GetSlotID, owner)
                if ok then
                    slot = number(value)
                    if slot ~= nil then verifiedContainer = true end
                end
            end
            if not slot and owner.GetID then local ok, value = pcall(owner.GetID, owner); if ok then slot = number(value) end end
            if owner.GetParent then
                local ok, p = pcall(owner.GetParent, owner)
                if ok and p and not secret(p) and not secretTable(p) then parent = p end
            end
            local ownerName
            if owner.GetName then
                local ok, nm = pcall(owner.GetName, owner)
                if ok and type(nm) == "string" and not secret(nm) then ownerName = nm end
            end
            local parentName
            if parent and parent.GetName then
                local ok, nm = pcall(parent.GetName, parent)
                if ok and type(nm) == "string" and not secret(nm) then parentName = nm end
            end
            if not verifiedContainer and ownerName then
                if ownerName:match("^ContainerFrame%d+Item%d+") or ownerName:match("^BankFrameItem%d+") or ownerName:match("^ReagentBankFrameItem%d+")
                    or ownerName:find("Bagnon", 1, true) or ownerName:find("Baganator", 1, true) or ownerName:find("ElvUI_Container", 1, true)
                    or ownerName:find("AdiBags", 1, true) or ownerName:find("BetterBags", 1, true) or ownerName:find("ArkInventory", 1, true)
                    or ownerName:find("Combuctor", 1, true) or ownerName:find("OneBag", 1, true) then
                    verifiedContainer = true
                end
            end
            if not verifiedContainer and parent then
                if parent.GetBagID then
                    local ok, value = pcall(parent.GetBagID, parent)
                    if ok and number(value) ~= nil then bag = bag or number(value); verifiedContainer = true end
                elseif parentName and (parentName:match("^ContainerFrame%d+") or parentName:match("^BankFrame") or parentName:match("^ReagentBankFrame")
                    or parentName:find("Bagnon", 1, true) or parentName:find("Baganator", 1, true) or parentName:find("ElvUI_Container", 1, true)
                    or parentName:find("AdiBags", 1, true) or parentName:find("BetterBags", 1, true) or parentName:find("ArkInventory", 1, true)
                    or parentName:find("Combuctor", 1, true) or parentName:find("OneBag", 1, true)) then
                    verifiedContainer = true
                end
            end
            if verifiedContainer and not bag and parent and parent.GetID then
                local got, value = pcall(parent.GetID, parent); if got then bag = number(value) end
            end
            if not verifiedContainer then
                if (ownerName and ownerName:match("^Character.+Slot$"))
                    or (parent and parent == _G.PaperDollItemsFrame)
                    or (parentName and parentName:match("^PaperDoll")) then
                    verifiedPaperDoll = true
                end
            end
            local container = _G.C_Container
            if verifiedContainer and bag and slot and container and container.GetContainerItemInfo then
                local ok, info = pcall(container.GetContainerItemInfo, bag, slot)
                if ok and type(info) == "table" and not secretTable(info) and not secret(info) then
                    local infoID = number(field(info, "itemID"))
                    if itemID then
                        if infoID and infoID == itemID then
                            count = count or number(field(info, "stackCount")) or number(field(info, "quantity")) or 1
                        end
                    elseif infoID then
                        itemID = infoID
                        count = count or number(field(info, "stackCount")) or number(field(info, "quantity")) or 1
                    end
                end
            elseif verifiedPaperDoll and not itemID and slot and slot >= 1 and slot <= 19 and _G.GetInventoryItemID then
                local ok, equipped = pcall(_G.GetInventoryItemID, "player", slot)
                if ok and not secret(equipped) then itemID = number(equipped); count = itemID and 1 end
            end
        end
    end
    return itemID, count or 1
end

local function cancelTooltipTween(tooltip)
    if not tooltip or secret(tooltip) or secretTable(tooltip) then return end
    local theme = (host and host.Theme) or (ns and ns.Theme)
    if theme and type(theme.StopAnimation) == "function" then
        local ok, stopped = pcall(theme.StopAnimation, tooltip)
        if ok and stopped and tooltip.SetAlpha then
            pcall(tooltip.SetAlpha, tooltip, 1)
        end
    end
end

local function onCleared(tooltip)
    seen[tooltip] = nil
    cancelTooltipTween(tooltip)
end

local function onHide(tooltip)
    seen[tooltip] = nil
    cancelTooltipTween(tooltip)
end

local function installClearHook(tooltip)
    if clearHooked[tooltip] or not tooltip.HookScript then return end
    local okClear = pcall(tooltip.HookScript, tooltip, "OnTooltipCleared", onCleared)
    local okHide = pcall(tooltip.HookScript, tooltip, "OnHide", onHide)
    if okClear or okHide then clearHooked[tooltip] = true end
end

local PREPARED_MAX = 512
local SIG_NIL = {}
local prepared, pending, waiters = {}, {}, {}
local preparedRing, preparedRingPos = {}, 0
local generation, generationSeq, entryCount, breakdownCtx = nil, 0, 0, nil
local formatJobs, formatHead, formatTail, formatQueued, formatDrainToken = {}, 1, 0, false, 0
local sigParts, sigPrev = {}, {}

local function sigPref(options, key)
    local raw = options and options[key]
    if raw ~= nil and not secret(raw) then return raw end
    return DEFAULTS[key]
end

local function resolveActiveEcon()
    local store = ns.Store or {}
    local app = host.app
    local econ
    if app and app.charKey ~= nil and type(store.CurrentCharAndEcon) == "function" then
        local _, resolved = store.CurrentCharAndEcon()
        if not secret(resolved) and type(resolved) == "string" and resolved ~= "" then econ = resolved end
    end
    if not econ and type(host.ResolveEconKey) == "function" then
        local okE, resolved = pcall(host.ResolveEconKey)
        if okE and not secret(resolved) and type(resolved) == "string" and resolved ~= "" then econ = resolved end
    end
    if not econ and app and app.char and not secretTable(app.char) and not secret(app.char.economy) then
        if type(app.char.economy) == "string" and app.char.economy ~= "" then
            econ = app.char.economy
        end
    end
    if not econ and app and app.charKey and store.DeriveEcon then
        local derived = store.DeriveEcon(app.charKey)
        if not secret(derived) and type(derived) == "string" and derived ~= "" then econ = derived end
    end
    if not econ and type(store.CurrentCharAndEcon) == "function" then
        local _, resolved = store.CurrentCharAndEcon()
        if not secret(resolved) and type(resolved) == "string" and resolved ~= "" then econ = resolved end
    end
    return econ
end

local function updateGenerationState()
    local store = ns.Store or {}
    local inv = ns.Inventory or {}
    local rawDB = _G.MerchantMasterDB
    local options = (type(rawDB) == "table" and not secretTable(rawDB)) and rawDB or nil
    if options and options.ttDefaultsVersion == nil then
        TooltipPrefs.EnsureNewInstallDefaults(options)
    end
    local econ = resolveActiveEcon()
    local rawOptEcon = options and options.economy
    if secret(rawOptEcon) then rawOptEcon = nil end
    sigParts[1] = ns.Model or SIG_NIL
    sigParts[2] = (ns.Model and ns.Model.generation) or SIG_NIL
    sigParts[3] = (host.GetPriceDataRevision and host.GetPriceDataRevision()) or host.priceCacheEpoch or 0
    sigParts[4] = (host.Theme and host.Theme.GetCurrencyRevision and host.Theme.GetCurrencyRevision()) or 0
    sigParts[5] = (host.GetBackgroundPriceMode and host.GetBackgroundPriceMode()) or ""
    sigParts[6] = inv
    sigParts[7] = store.accountingVersion or store.version or 0
    sigParts[8] = inv.version or 0
    sigParts[9] = econ or SIG_NIL
    sigParts[10] = rawOptEcon or SIG_NIL
    sigParts[11] = TooltipPrefs._rev or 0
    sigParts[12] = sigPref(options, "ttEnabled")
    sigParts[13] = sigPref(options, "ttPriceFormat")
    sigParts[14] = sigPref(options, "ttModifier")
    sigParts[15] = sigPref(options, "ttShiftDetails")
    sigParts[16] = sigPref(options, "anTooltips")
    sigParts[17] = sigPref(options, "ttAccSell")
    sigParts[18] = sigPref(options, "ttAccBasis")
    sigParts[19] = sigPref(options, "ttAccProfit")
    sigParts[20] = sigPref(options, "ttAccLastSold")
    sigParts[21] = sigPref(options, "ttAccSaleRate")
    sigParts[22] = sigPref(options, "ttAccSlowing")
    sigParts[23] = sigPref(options, "ttHideEmpty")
    sigParts[24] = sigPref(options, "anTooltipInventory")
    sigParts[25] = sigPref(options, "ttInvByChar")
    sigParts[26] = sigPref(options, "ttInvHideZero")
    sigParts[27] = sigPref(options, "ttInvCompact")
    sigParts[28] = (type(store.DayKey) == "function" and store.DayKey()) or math.floor((number(_G.time and _G.time()) or 0) / 86400)
    sigParts[29] = sigPref(options, "ttAccBreakEven")
    sigParts[30] = (host.StockPortfolioModel and host.StockPortfolioModel._mutationRev) or 0
    sigParts[31] = host.recipeStateEpoch or 0
    sigParts[32] = (options and options.applyAHCut ~= false) and 1 or 0
    sigParts[33] = sigPref(options, "tooltipCraftCost")
    sigParts[34] = (host.GetDynamicAHCut and number(host.GetDynamicAHCut())) or 0.05

    local changedSig = (generation == nil)
    if not changedSig then
        for i = 1, 34 do
            local a, b = sigParts[i], sigPrev[i]
            if a ~= b and not (a ~= a and b ~= b) then
                changedSig = true
                break
            end
        end
    end
    if changedSig then
        Tooltips.Invalidate()
        generationSeq = generationSeq + 1
        generation = generationSeq
        for i = 1, 34 do
            sigPrev[i] = sigParts[i]
        end
    end
    return generation
end

function Tooltips.Invalidate()
    generation = nil
    breakdownCtx = nil
    prepared = {}
    pending = {}
    waiters = {}
    preparedRing = {}
    preparedRingPos = 0
    formatJobs = {}
    formatHead, formatTail = 1, 0
    formatQueued = false
    formatDrainToken = formatDrainToken + 1
    entryCount = 0
    seen = setmetatable({}, { __mode = "k" })
end

function Tooltips.InvalidateAll()
    TooltipPrefs._rev = (TooltipPrefs._rev or 0) + 1
    Tooltips.Invalidate()
    if host then
        if type(host.InvalidateMarketTooltipCache) == "function" then
            pcall(host.InvalidateMarketTooltipCache)
        end
        if type(host.InvalidateEconTooltipCache) == "function" then
            pcall(host.InvalidateEconTooltipCache)
        end
        if type(host.InvalidateCrateTooltipCache) == "function" then
            pcall(host.InvalidateCrateTooltipCache)
        end
        if type(host.InvalidateWritTooltipCache) == "function" then
            pcall(host.InvalidateWritTooltipCache)
        end
    end
end
TooltipPrefs.InvalidateAll = Tooltips.InvalidateAll

local function currentGeneration()
    return updateGenerationState()
end

local function presentation(id, qty, shift)
    return id .. ":" .. (shift and math.max(1, qty) or 1) .. ":" .. tostring(shift)
end

local INDEXED_PRICE_FIELDS = {
    AvgSell = "avgSell",
    AvgBuy = "avgBuy",
    CurBasis = "curBasis",
    AvgProfit = "avgProfit",
    SaleRate = "saleRate",
    NumExpires = "expSinceSale",
}

local function prepare(id, qty, shift)
    local lines = {}
    local tooltip = {
        AddDoubleLine = function(_, left, right, rL, gL, bL, rR, gR, bR)
            lines[#lines + 1] = { left, right, rL, gL, bL, rR, gR, bR }
        end,
        AddLine = function(_, left, rL, gL, bL)
            lines[#lines + 1] = { left, nil, rL, gL, bL }
        end,
    }
    local accOn = TooltipPrefs.Get("anTooltips") ~= false
    local invOn = TooltipPrefs.Get("anTooltipInventory") ~= false
    if not accOn and not invOn then return lines end
    local analytics = ns.Model
    if accOn and not analytics and not invOn then return false end

    local cH = COLORS.header
    local cHR = COLORS.headerRight
    local cL = COLORS.label
    local cV = COLORS.value
    local cAlt = COLORS.alt
    local cPos = COLORS.positive
    local cNeg = COLORS.negative
    local cSlow = COLORS.slowing
    local cMuted = COLORS.muted

    local shiftDetailsMode = (TooltipPrefs.Get("ttShiftDetails") == true) and (TooltipPrefs.Get("ttModifier") == "none")
    local expandDetails = shiftDetailsMode and shift
    local hideEmpty = TooltipPrefs.Get("ttHideEmpty") ~= false

    local multiplier = shift and math.max(1, qty) or 1
    local accLines, invLines = {}, {}
    local hasHiddenDetails = false
    local function pushTo(buf, left, right, rL, gL, bL, rR, gR, bR)
        buf[#buf + 1] = { left, right, rL, gL, bL, rR, gR, bR }
    end

    if accOn and analytics then
        local indexedStats, indexedHint, indexed
        if analytics.GetPreparedTooltipStats then
            indexedStats, indexedHint, indexed = analytics.GetPreparedTooltipStats(id)
        end
        local get = analytics.GetPriceSource
        local function price(key)
            if indexed then
                local value = number(field(indexedStats, INDEXED_PRICE_FIELDS[key]))
                if key == "SaleRate" and value then value = math.floor(value * 100 + 0.5) end
                return value
            end
            if not get then return nil end
            local ok, value = pcall(get, key, id)
            if ok then return number(value) end
        end

        local avgSell, avgBuy = price("AvgSell"), price("AvgBuy")
        local curBasis, avgProfit = price("CurBasis"), price("AvgProfit")
        local saleRate, expired = price("SaleRate"), price("NumExpires")
        local stats = indexedStats
        if not indexed and analytics.GetItemStats then
            local ok, value = pcall(analytics.GetItemStats, id)
            if ok and type(value) == "table" and not secretTable(value) and not secret(value) then stats = value end
        end
        local hint = indexedHint
        if not indexed and analytics.GetSaleHint then
            local ok, value = pcall(analytics.GetSaleHint, id)
            if ok and type(value) == "table" and not secretTable(value) and not secret(value) then hint = value end
        end

        local showSell = TooltipPrefs.Get("ttAccSell") ~= false
        local showBasis = (TooltipPrefs.Get("ttAccBasis") ~= false) or expandDetails
        local showBreakEven = TooltipPrefs.Get("ttAccBreakEven") ~= false
        local showProfit = TooltipPrefs.Get("ttAccProfit") ~= false
        local showLastSold = (TooltipPrefs.Get("ttAccLastSold") ~= false) or expandDetails
        local showSaleRate = (TooltipPrefs.Get("ttAccSaleRate") ~= false) or expandDetails
        local showSlowing = TooltipPrefs.Get("ttAccSlowing") ~= false

        local rawOpts = _G.MerchantMasterDB
        local applyCut = not (type(rawOpts) == "table" and not secretTable(rawOpts) and field(rawOpts, "applyAHCut") == false)
        local costUnit, costKind, costBE, costMeta = nil, nil, nil, nil
        if showBreakEven and host and type(host.GetItemCostBasis) == "function" then
            local okC, cu, ck, cbe, cmeta = pcall(host.GetItemCostBasis, id, nil, {
                applyAHCut = applyCut,
                skipCraftEstimate = (TooltipPrefs.Get("tooltipCraftCost") == true),
            })
            if okC then
                costUnit = number(cu)
                costKind = ck
                costBE = number(cbe)
                costMeta = type(cmeta) == "table" and cmeta or nil
            end
        end
        local function calcBreakEvenForCost(c)
            if not c or c <= 0 then return 0 end
            if not applyCut then return math.floor(c + 0.5) end
            local cut = (host and type(host.GetDynamicAHCut) == "function" and number(host.GetDynamicAHCut())) or 0.05
            if cut <= 0 or cut >= 0.99 then cut = 0.05 end
            local mult = 1 - cut
            local be = math.max(1, math.ceil(c / mult))
            if math.floor(be * mult + 1e-9) < c then be = be + 1 end
            if be > 1 and math.floor((be - 1) * mult + 1e-9) >= c then be = be - 1 end
            return be
        end

        if showSell then
            if avgSell then
                pushTo(accLines, "  Avg Sell", money(avgSell * multiplier),
                    cL[1], cL[2], cL[3], cV[1], cV[2], cV[3])
            end
            local minSell, maxSell = number(field(stats, "minSell")), number(field(stats, "maxSell"))
            if minSell and maxSell and math.floor(minSell * multiplier + 0.5) ~= math.floor(maxSell * multiplier + 0.5) then
                pushTo(accLines, "  Min / Max Sell", money(minSell * multiplier) .. " / " .. money(maxSell * multiplier),
                    cL[1], cL[2], cL[3], cV[1], cV[2], cV[3])
            end
        end

        local beHandled = false
        if showBasis then
            if avgBuy then
                pushTo(accLines, "  Avg Buy", money(avgBuy * multiplier),
                    cL[1], cL[2], cL[3], cV[1], cV[2], cV[3])
            end
            if curBasis and (not hideEmpty or curBasis ~= 0) then
                local basisRight = money(curBasis * multiplier)
                if showBreakEven and curBasis > 0 and costKind ~= "manual" then
                    local beVal
                    if multiplier > 1 then
                        beVal = calcBreakEvenForCost(curBasis * multiplier)
                    else
                        beVal = (costKind and costKind ~= "craft" and costBE and costBE > 0) and costBE or calcBreakEvenForCost(curBasis)
                    end
                    if beVal and beVal > 0 then
                        local allowShort = (costKind ~= "craft" and costKind ~= "loot" and costKind ~= "manual" and not (costMeta and costMeta.isEstimate))
                        local srcShort = (allowShort and costMeta and type(costMeta.shortLabel) == "string" and costMeta.shortLabel ~= "" and costMeta.shortLabel ~= "Cost")
                            and (costMeta.shortLabel .. ", ") or ""
                        basisRight = basisRight .. " |cff9ea8b8(" .. srcShort .. "BE " .. money(beVal) .. ")|r"
                        beHandled = true
                    end
                end
                pushTo(accLines, "  Current Basis", basisRight,
                    cL[1], cL[2], cL[3], cV[1], cV[2], cV[3])
            end
        end
        if showBreakEven and not beHandled and costUnit and costUnit > 0 and costBE and costBE > 0 then
            local costLabel = (costMeta and type(costMeta.label) == "string" and costMeta.label ~= "") and costMeta.label or "Your Cost"
            local beStack = multiplier > 1 and calcBreakEvenForCost(costUnit * multiplier) or costBE
            pushTo(accLines, "  " .. costLabel,
                money(costUnit * multiplier) .. " |cff9ea8b8(BE " .. money(beStack) .. ")|r",
                cL[1], cL[2], cL[3], cV[1], cV[2], cV[3])
            beHandled = true
        end
        if (not showBasis) and shiftDetailsMode and (avgBuy or ((curBasis and curBasis ~= 0) and not beHandled)) then
            hasHiddenDetails = true
        end

        if showProfit then
            avgProfit = avgProfit or number(field(stats, "avgProfit"))
            if avgProfit then
                local pc = avgProfit >= 0 and cPos or cNeg
                pushTo(accLines, "  Avg Profit", money(avgProfit * multiplier, true),
                    cL[1], cL[2], cL[3], pc[1], pc[2], pc[3])
            end
        end

        local lastSoldUnit = number(field(stats, "lastSoldUnit"))
        if showLastSold then
            if lastSoldUnit then
                pushTo(accLines, "  Last Sold", money(lastSoldUnit * multiplier),
                    cL[1], cL[2], cL[3], cV[1], cV[2], cV[3])
            end
        elseif shiftDetailsMode and lastSoldUnit then
            hasHiddenDetails = true
        end

        if showSaleRate and (saleRate ~= nil or expired ~= nil) then
            if not hideEmpty or saleRate ~= nil or (expired or 0) ~= 0 then
                local rate = saleRate and (tostring(math.floor(saleRate + 0.5)) .. "%") or "-"
                pushTo(accLines, "  Sale Rate / Expires", rate .. " / " .. tostring(expired or 0),
                    cL[1], cL[2], cL[3], cV[1], cV[2], cV[3])
            end
        elseif shiftDetailsMode and (saleRate ~= nil or (expired or 0) ~= 0) then
            hasHiddenDetails = true
        end

        if showSlowing and hint and (field(hint, "isSlowing") == true or (number(field(hint, "expSinceSale")) or 0) >= 5) then
            pushTo(accLines, "  Slowing", "Review price or listing",
                cSlow[1], cSlow[2], cSlow[3], cSlow[1], cSlow[2], cSlow[3])
        end
    end

    if invOn and ns.Inventory and ns.Inventory.GetItemBreakdown then
        local liveNow = number(_G.time and _G.time()) or (os and os.time and number(os.time())) or 0
        local activeEcon = resolveActiveEcon()
        if breakdownCtx and (breakdownCtx.econFilter ~= activeEcon or (breakdownCtx.nextTransitExpiry and liveNow > 0 and liveNow >= breakdownCtx.nextTransitExpiry)) then
            breakdownCtx = nil
        end
        if not breakdownCtx and ns.Inventory.PrepareBreakdownContext then
            local okCtx, ctx = pcall(ns.Inventory.PrepareBreakdownContext, activeEcon, liveNow > 0 and liveNow or nil)
            if okCtx and type(ctx) == "table" then breakdownCtx = ctx end
        end
        if breakdownCtx and liveNow > 0 then
            breakdownCtx.ts = liveNow
        end
        local ok, breakdown = pcall(ns.Inventory.GetItemBreakdown, id, activeEcon, breakdownCtx, liveNow > 0 and liveNow or nil)
        local byChar = field(breakdown, "byChar")
        if ok and type(byChar) == "table" and not secretTable(byChar) then
            local total = number(field(breakdown, "total")) or 0
            local guild = number(field(breakdown, "guild")) or 0
            local guildUpdatedAt = number(field(breakdown, "guildUpdatedAt"))
            local showByChar = (TooltipPrefs.Get("ttInvByChar") ~= false) or expandDetails
            local invHideZero = TooltipPrefs.Get("ttInvHideZero") ~= false
            local invCompact = TooltipPrefs.Get("ttInvCompact") ~= false
            local charLines = {}
            local hasCharDetails = false
            local now = liveNow
            for _, entry in ipairs(byChar) do
                if type(entry) == "table" and not secret(entry) and not secretTable(entry) then
                    local shortName, fullName = field(entry, "shortName"), field(entry, "char")
                    local char = type(shortName) == "string" and shortName or fullName
                    if type(char) == "string" and not secret(char) then
                        local bags = number(field(entry, "bags")) or 0
                        local bank = number(field(entry, "bank")) or 0
                        local mail = number(field(entry, "mail")) or 0
                        local inTransit = number(field(entry, "inTransit")) or 0
                        local ah = number(field(entry, "ah")) or 0
                        local gear = number(field(entry, "gear")) or 0
                        local charTotal = bags + bank + mail + inTransit + ah + gear
                        if not invHideZero or charTotal > 0 then
                            hasCharDetails = true
                            if showByChar then
                                local counts = formatInvCounts(bags, bank, mail, inTransit, ah, invCompact, gear)
                                local stamp = number(field(entry, "updatedAt"))
                                local staleFlag = field(entry, "stale") == true
                                local stale = staleFlag or (stamp and (now - stamp) > 7 * 86400)
                                pushTo(charLines, "    " .. char .. (stale and " (stale)" or ""), counts,
                                    cAlt[1], cAlt[2], cAlt[3], cHR[1], cHR[2], cHR[3])
                            end
                        end
                    end
                end
            end
            if guild > 0 then
                hasCharDetails = true
                if showByChar then
                    local gStale = guildUpdatedAt and guildUpdatedAt > 0 and now > 0 and (now - guildUpdatedAt) > 7 * 86400
                    pushTo(charLines, "    Guild Bank" .. (gStale and " (stale)" or ""), tostring(guild) .. " guild",
                        cAlt[1], cAlt[2], cAlt[3], cHR[1], cHR[2], cHR[3])
                end
            end
            if not showByChar and shiftDetailsMode and hasCharDetails then
                hasHiddenDetails = true
            end
            if total > 0 or #charLines > 0 or not hideEmpty then
                pushTo(invLines, "  Total Inventory", tostring(total) .. " total",
                    cL[1], cL[2], cL[3], cV[1], cV[2], cV[3])
                for _, cl in ipairs(charLines) do
                    invLines[#invLines + 1] = cl
                end
            end
        end
    end

    -- Emit section headers ONLY when buffered lines exist (prevents empty "MerchantMaster Accounting" headers)
    if #accLines > 0 then
        add(tooltip, "MerchantMaster Accounting", shift and ("(x" .. tostring(multiplier) .. ")") or "(per 1)",
            cH[1], cH[2], cH[3], cHR[1], cHR[2], cHR[3])
        for _, ln in ipairs(accLines) do
            add(tooltip, ln[1], ln[2], ln[3], ln[4], ln[5], ln[6], ln[7], ln[8])
        end
    end
    if #invLines > 0 then
        if #accLines == 0 then
            add(tooltip, "MerchantMaster Inventory", "", cH[1], cH[2], cH[3], cHR[1], cHR[2], cHR[3])
        end
        for _, ln in ipairs(invLines) do
            add(tooltip, ln[1], ln[2], ln[3], ln[4], ln[5], ln[6], ln[7], ln[8])
        end
    end
    if shiftDetailsMode and not shift and #lines > 0 and hasHiddenDetails then
        add(tooltip, "  Hold Shift for details", "", cMuted[1], cMuted[2], cMuted[3], cMuted[1], cMuted[2], cMuted[3])
    end

    return lines
end

local function liftAndRevealTooltip(tooltip, isAsync)
    if not tooltip or secret(tooltip) or secretTable(tooltip) then return end
    local theme = (host and host.Theme) or (ns and ns.Theme)
    if theme and type(theme.LiftTooltip) == "function" then
        pcall(theme.LiftTooltip, tooltip)
    end
    if isAsync and tooltip.SetAlpha then
        local disabled = false
        if theme and type(theme.AnimationsDisabled) == "function" then
            local ok, v = pcall(theme.AnimationsDisabled)
            if ok and v == true then disabled = true end
        end
        if not disabled and theme and type(theme.Animate) == "function" then
            pcall(theme.Animate, tooltip, 0.09, function() return 0.88, 1.0 end, function(v)
                if tooltip.SetAlpha then pcall(tooltip.SetAlpha, tooltip, v) end
            end)
        else
            pcall(tooltip.SetAlpha, tooltip, 1)
        end
    end
end

local function appendPrepared(tooltip, key, lines)
    if seen[tooltip] == key then return false end
    for _, line in ipairs(lines) do
        add(tooltip, line[1], line[2], line[3], line[4], line[5], line[6], line[7], line[8])
    end
    seen[tooltip] = key
    return #lines > 0
end

local function ownerOf(tooltip)
    if tooltip.GetOwner then
        local ok, value = pcall(tooltip.GetOwner, tooltip)
        if ok and not secret(value) then return value end
    end
end

local function enqueueFormatting(job)
    formatTail = formatTail + 1
    formatJobs[formatTail] = job
    if formatQueued then return end
    formatQueued = true
    local token = formatDrainToken
    local function drain()
        if token ~= formatDrainToken then return end
        local ran = 0
        while ran < 4 and formatHead <= formatTail do
            local run = formatJobs[formatHead]
            formatJobs[formatHead] = nil
            formatHead = formatHead + 1
            ran = ran + 1
            if run then
                pcall(run)
                if token ~= formatDrainToken then return end
            end
        end
        if formatHead > formatTail then
            formatJobs = {}
            formatHead, formatTail = 1, 0
            formatQueued = false
        elseif _G.C_Timer and _G.C_Timer.After then
            _G.C_Timer.After(0.01, drain)
        else
            drain()
        end
    end
    if _G.C_Timer and _G.C_Timer.After then
        _G.C_Timer.After(0.01, drain)
    else
        drain()
    end
end

local function isStackShiftActive()
    if TooltipPrefs.Get("ttModifier") == "shift" then return false end
    if _G.IsShiftKeyDown then
        local ok, value = pcall(_G.IsShiftKeyDown)
        return ok and not secret(value) and value == true
    end
    return false
end

local function queue(id, qty, shift, gen)
    gen = gen or currentGeneration()
    local key = presentation(id, qty, shift)
    if prepared[key] or pending[key] then return key end
    pending[key] = true
    local function ready(success)
        if currentGeneration() ~= gen then return end
        if success == false then
            pending[key] = nil
            waiters[key] = nil
            return
        end
        -- Bound formatting/inventory work as well as the aggregate scan.
        local function build()
            if currentGeneration() ~= gen then return end
            local okPrep, lines = pcall(prepare, id, qty, shift)
            if not okPrep then
                pending[key] = nil
                waiters[key] = nil
                return
            end
            if prepared[key] == nil then
                preparedRingPos = (preparedRingPos % PREPARED_MAX) + 1
                local evicted = preparedRing[preparedRingPos]
                if evicted ~= nil and prepared[evicted] ~= nil then
                    prepared[evicted] = nil
                    entryCount = entryCount - 1
                end
                preparedRing[preparedRingPos] = key
                entryCount = entryCount + 1
            end
            prepared[key] = lines or {}
            pending[key] = nil
            local waiting = waiters[key]
            waiters[key] = nil
            for tooltip, request in pairs(waiting or {}) do
                if request.gen == generation and ownerOf(tooltip) == request.owner and seen[tooltip] == request.marker then
                    if TooltipPrefs.Get("ttEnabled") ~= false and TooltipPrefs.IsModifierSatisfied() then
                        local actual, quantity = discoverItem(tooltip, request.itemID, request.stackCount)
                        local isShift = isStackShiftActive()
                        if actual == id and presentation(id, quantity, isShift) == key then
                            local added = appendPrepared(tooltip, key, prepared[key])
                            if added then
                                local wasVisible = false
                                if tooltip.IsVisible then
                                    local okVis, vis = pcall(tooltip.IsVisible, tooltip)
                                    if okVis and vis == true then wasVisible = true end
                                end
                                if tooltip.Show then pcall(tooltip.Show, tooltip) end
                                liftAndRevealTooltip(tooltip, not wasVisible)
                            end
                        end
                    end
                end
            end
        end
        enqueueFormatting(build)
    end
    if ns.Model and ns.Model.PrepareTooltipIndexes then
        ns.Model.PrepareTooltipIndexes(ready)
    else
        ready()
    end
    return key
end

function Tooltips.PrimeItems(itemIDs, isCurrent)
    currentGeneration()
    local ids = {}
    for _, id in ipairs(itemIDs or {}) do
        id = number(id)
        if id and id > 0 then ids[id] = true end
    end
    local list = {}
    for id in pairs(ids) do list[#list + 1] = id end
    local index = 1
    local gen = generation
    local function step()
        if (isCurrent and not isCurrent()) or currentGeneration() ~= gen then return end
        local stop = math.min(#list, index + 7)
        while index <= stop do
            queue(list[index], 1, false, gen)
            index = index + 1
        end
        if index <= #list and _G.C_Timer and _G.C_Timer.After then
            _G.C_Timer.After(0.01, step)
        end
    end
    step()
end

function Tooltips.OnTooltipItem(tooltip, itemID, stackCount)
    if not tooltip or secret(tooltip) or secretTable(tooltip) then return false end
    if TooltipPrefs.Get("ttEnabled") == false then return false end
    if not TooltipPrefs.IsModifierSatisfied() then return false end
    local accOn = TooltipPrefs.Get("anTooltips") ~= false
    local invOn = TooltipPrefs.Get("anTooltipInventory") ~= false
    if not accOn and not invOn then return false end
    installClearHook(tooltip)
    local explicitID = itemID
    if explicitID == nil then
        explicitID = field(tooltip, "_mmExplicitItemID")
    end
    local id, qty = discoverItem(tooltip, explicitID, stackCount)
    if not id or id <= 0 or (not ns.Model and not ns.Inventory) then return false end
    local shift = isStackShiftActive()
    local gen = currentGeneration()
    local key = queue(id, qty, shift, gen)
    local lines = prepared[key]
    if lines then
        if appendPrepared(tooltip, key, lines) then
            liftAndRevealTooltip(tooltip, false)
        end
    else
        local marker = "pending:" .. key
        seen[tooltip] = marker
        waiters[key] = waiters[key] or setmetatable({}, { __mode = "k" })
        waiters[key][tooltip] = {
            gen = generation,
            owner = ownerOf(tooltip),
            marker = marker,
            itemID = explicitID,
            stackCount = stackCount,
        }
    end
    return true
end

return Tooltips
