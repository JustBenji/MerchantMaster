-- Offline Lua 5.1 verification suite for Personalized Currency Display System
-- Covers color modes (market, currency, mono), unit styles (text g/s/c, coin icons),
-- 7 format modes & custom patterns, 3-tier inheritance, legacy sync, and per-section rendering.
-- Pure ASCII only (BAD_GLYPHS=0).

local testsDir = (debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./"
local ns, _, host = dofile(testsDir .. "host_fixture.lua")
local check = host.check

local Theme = assert(ns.Theme, "ns.Theme loaded")
local app = assert(ns.app, "ns.app loaded")

if not app.charKey and host.eventFrame and host.eventFrame._scripts.OnEvent then
	host.eventFrame._scripts.OnEvent(host.eventFrame, "ADDON_LOADED", "MerchantMaster")
	host.eventFrame._scripts.OnEvent(host.eventFrame, "PLAYER_LOGIN")
end

local assertions = 0
local function assertCheck(cond, msg)
	assertions = assertions + 1
	check(cond, msg)
end

local function stripColor(s)
	if type(s) ~= "string" then return "" end
	return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function stripIconsToLetters(s)
	if type(s) ~= "string" then return "" end
	local clean = stripColor(s)
	clean = clean:gsub("|TInterface\\MoneyFrame\\UI%-GoldIcon:[^|]+|t", "g")
	clean = clean:gsub("|TInterface\\MoneyFrame\\UI%-SilverIcon:[^|]+|t", "s")
	clean = clean:gsub("|TInterface\\MoneyFrame\\UI%-CopperIcon:[^|]+|t", "c")
	return clean
end

local function hasHex(raw, hex)
	if type(raw) ~= "string" or type(hex) ~= "string" or hex == "" then return false end
	return raw:lower():find("|cff" .. hex:lower(), 1, true) ~= nil
end

Theme.ResetAllCurrencyConfig()
Theme.SetMode("dark", true)

---------------------------------------------------------------------------------------------------
-- 1. Constants, Color Modes (Dark + Light), Unit Styles (text vs icons)
---------------------------------------------------------------------------------------------------
assertCheck(type(Theme.CURRENCY_COLOR_MODES) == "table" and #Theme.CURRENCY_COLOR_MODES == 3,
	"Theme.CURRENCY_COLOR_MODES exposes 3 modes")
assertCheck(type(Theme.CURRENCY_UNIT_STYLES) == "table" and #Theme.CURRENCY_UNIT_STYLES == 2,
	"Theme.CURRENCY_UNIT_STYLES exposes 2 unit styles")
assertCheck(type(Theme.CURRENCY_FORMAT_MODES) == "table" and #Theme.CURRENCY_FORMAT_MODES == 7,
	"Theme.CURRENCY_FORMAT_MODES exposes 7 format modes")
assertCheck(type(Theme.CURRENCY_SECTIONS) == "table" and #Theme.CURRENCY_SECTIONS >= 20,
	"Theme.CURRENCY_SECTIONS exposes full global/group/child hierarchy")

for _, mode in ipairs({ "dark", "light" }) do
	Theme.SetMode(mode, true)
	local pal = Theme.GetActivePalette()
	local hexGold = pal.hexGold or "ffd60a"
	local hexSilver = pal.hexSilver or "c7c7cc"
	local hexCopper = pal.hexCopper or "e08a5e"
	local hexText = pal.hexText or "ffffff"
	local hexPos = pal.hexPositive or "30d158"
	local hexRed = pal.hexRed or "ff4245"

	-- currency colorMode: gold/silver/copper digits even when marketDir is set
	local curOut = Theme.FormatCurrency(12345, {
		marketDir = 1,
		styleOverride = { colorMode = "currency", unitStyle = "text", formatMode = "zero_padded" },
	})
	assertCheck(hasHex(curOut, hexGold) and hasHex(curOut, hexSilver) and hasHex(curOut, hexCopper)
		and stripColor(curOut) == "1g23s45c",
		mode .. " currency colorMode uses gold/silver/copper hex codes, got: " .. tostring(curOut))

	-- mono colorMode: white (dark) / dark ink (light), unaffected by marketDir or signed
	local monoUp = Theme.FormatCurrency(20000, {
		signed = true,
		marketDir = 1,
		styleOverride = { colorMode = "mono", unitStyle = "text", formatMode = "zero_padded" },
	})
	local monoDown = Theme.FormatCurrency(-20000, {
		signed = true,
		marketDir = -1,
		styleOverride = { colorMode = "mono", unitStyle = "text", formatMode = "zero_padded" },
	})
	assertCheck(monoUp:lower():find("|cff" .. hexText:lower() .. "%+?2") ~= nil
		and monoUp:lower():find("|cff" .. hexGold:lower() .. "2") == nil
		and not hasHex(monoUp, hexPos)
		and stripColor(monoUp) == "+2g00s00c",
		mode .. " mono colorMode uses hexText for rising signed digits, got: " .. tostring(monoUp))
	assertCheck(monoDown:lower():find("|cff" .. hexText:lower() .. "%-2") ~= nil
		and monoDown:lower():find("|cff" .. hexGold:lower() .. "2") == nil
		and not hasHex(monoDown, hexRed)
		and stripColor(monoDown) == "-2g00s00c",
		mode .. " mono colorMode uses hexText for falling signed digits, got: " .. tostring(monoDown))

	-- market colorMode: green up, red down, neutral text
	local mktUp = Theme.FormatCurrency(20000, {
		marketDir = 1,
		styleOverride = { colorMode = "market", unitStyle = "text", formatMode = "zero_padded" },
	})
	local mktDown = Theme.FormatCurrency(20000, {
		marketDir = -1,
		styleOverride = { colorMode = "market", unitStyle = "text", formatMode = "zero_padded" },
	})
	local mktFlat = Theme.FormatCurrency(20000, {
		marketDir = 0,
		styleOverride = { colorMode = "market", unitStyle = "text", formatMode = "zero_padded" },
	})
	assertCheck(hasHex(mktUp, hexPos), mode .. " marketDir=1 renders positive green")
	assertCheck(hasHex(mktDown, hexRed), mode .. " marketDir=-1 renders negative red")
	assertCheck(hasHex(mktFlat, hexText) and not hasHex(mktFlat, hexPos) and not hasHex(mktFlat, hexRed),
		mode .. " marketDir=0 renders neutral theme text")
end
Theme.SetMode("dark", true)

-- unitStyle: text vs icons
local txtStyle = Theme.FormatCurrency(10203, {
	styleOverride = { colorMode = "currency", unitStyle = "text", formatMode = "zero_padded" },
})
local icoStyle = Theme.FormatCurrency(10203, {
	styleOverride = { colorMode = "currency", unitStyle = "icons", formatMode = "zero_padded" },
})
assertCheck(txtStyle:find("UI-GoldIcon", 1, true) == nil and stripColor(txtStyle) == "1g02s03c",
	"text unitStyle renders g/s/c letters without icon texture tags")
assertCheck(icoStyle:find("UI-GoldIcon", 1, true) ~= nil
	and icoStyle:find("UI-SilverIcon", 1, true) ~= nil
	and icoStyle:find("UI-CopperIcon", 1, true) ~= nil
	and stripIconsToLetters(icoStyle) == "1g02s03c",
	"icons unitStyle renders WoW coin icon textures with no bare letters, got: " .. tostring(icoStyle))

---------------------------------------------------------------------------------------------------
-- 2. All 7 Format Modes & Custom Pattern Parser
---------------------------------------------------------------------------------------------------
local function fmtText(copper, fmtMode, pattern, noCopperGold, signed)
	return stripColor(Theme.FormatCurrency(copper, {
		signed = signed,
		noCopperWhenGold = noCopperGold,
		styleOverride = {
			colorMode = "mono",
			unitStyle = "text",
			formatMode = fmtMode,
			customPattern = pattern,
		},
	}))
end

assertCheck(fmtText(20000, "compact") == "2g 00s", "compact 20000 -> '2g 00s'")
assertCheck(fmtText(4000, "compact") == "40s 00c", "compact 4000 -> '40s 00c'")
assertCheck(fmtText(85, "compact") == "85c", "compact 85 -> '85c'")
assertCheck(fmtText(25641234, "compact", nil, true) == "2,564g 12s", "compact noCopperWhenGold omits copper >= 1g")

assertCheck(fmtText(20000, "zero_padded") == "2g00s00c", "zero_padded 20000 -> '2g00s00c'")
assertCheck(fmtText(502, "zero_padded") == "0g05s02c", "zero_padded 502 -> '0g05s02c'")
assertCheck(fmtText(85, "zero_padded") == "0g00s85c", "zero_padded 85 -> '0g00s85c'")
assertCheck(fmtText(25641234, "zero_padded") == "2,564g12s34c", "zero_padded 25641234 -> '2,564g12s34c'")

assertCheck(fmtText(20000, "fixed_4g") == "0002g00s00c", "fixed_4g 20000 preserves leading zeros '0002g00s00c'")
assertCheck(fmtText(502, "fixed_4g") == "0000g05s02c", "fixed_4g 502 preserves leading zeros '0000g05s02c'")
assertCheck(fmtText(-20000, "fixed_4g", nil, nil, true) == "-0002g00s00c", "fixed_4g negative keeps sign in front")

assertCheck(fmtText(10510, "unpadded_all") == "1g5s10c", "unpadded_all 10510 -> '1g5s10c'")
assertCheck(fmtText(502, "unpadded_all") == "0g5s2c", "unpadded_all 502 -> '0g5s2c'")

assertCheck(fmtText(123456, "no_copper") == "12g 35s", "no_copper 123456 rounds copper to '12g 35s'")
assertCheck(fmtText(49, "no_copper") == "0s", "no_copper 49 rounds to '0s'")

assertCheck(fmtText(20500, "full_fixed") == "02g 05s 00c", "full_fixed 20500 -> '02g 05s 00c'")

assertCheck(fmtText(20503, "custom", "0g 00s 00c") == "2g 05s 03c", "custom '0g 00s 00c'")
assertCheck(fmtText(20503, "custom", "000g00s00c") == "002g05s03c", "custom '000g00s00c'")
assertCheck(fmtText(25641234, "custom", "0,000g00s00c") == "2,564g12s34c", "custom '0,000g00s00c'")
assertCheck(fmtText(20599, "custom", "0g 00s") == "2g 06s", "custom '0g 00s' rounds silver cleanly")
assertCheck(fmtText(25000, "custom", "0g") == "3g", "custom '0g' rounds gold cleanly")

for _, badPat in ipairs({ "", "xyz", "0s0g", "123" }) do
	local spec, ok = Theme.ParseCurrencyPattern(badPat)
	assertCheck(ok == false and type(spec) == "table" and spec.showG == true and spec.minS == 2,
		"Invalid pattern '" .. tostring(badPat) .. "' returns valid=false and falls back to 0g00s00c spec")
end
local goodSpec, goodOk = Theme.ParseCurrencyPattern("0000g00s00c")
assertCheck(goodOk == true and goodSpec.minG == 4 and goodSpec.minS == 2 and goodSpec.minC == 2,
	"Valid pattern '0000g00s00c' parses minG=4, minS=2, minC=2")

-- Hide Leading Zeros (Indented Look) policy + all toggleable/fixed formats
assertCheck(Theme.GetCurrencyLeadingZeroPolicy("compact") == "always"
	and Theme.GetCurrencyLeadingZeroPolicy("no_copper") == "always"
	and Theme.GetCurrencyLeadingZeroPolicy("fixed_4g") == "fixed"
	and Theme.GetCurrencyLeadingZeroPolicy("zero_padded") == "toggle"
	and Theme.GetCurrencyLeadingZeroPolicy("full_fixed") == "toggle"
	and Theme.GetCurrencyLeadingZeroPolicy("unpadded_all") == "toggle"
	and Theme.GetCurrencyLeadingZeroPolicy("custom") == "toggle",
	"GetCurrencyLeadingZeroPolicy returns always/fixed/toggle per formatMode")

local function fmtTextHide(copper, fmtMode, pattern, signed, hideLead, unitStyle)
	return stripIconsToLetters(Theme.FormatCurrency(copper, {
		signed = signed,
		styleOverride = {
			colorMode = "mono",
			unitStyle = unitStyle or "text",
			formatMode = fmtMode,
			customPattern = pattern,
			hideLeadingZeros = hideLead,
		},
	}))
end

-- full_fixed (00g 00s 00c): indented ON vs OFF
assertCheck(fmtTextHide(50000, "full_fixed", nil, false, false) == "05g 00s 00c", "full_fixed hideLead=false 50000 -> '05g 00s 00c'")
assertCheck(fmtTextHide(5000, "full_fixed", nil, false, false) == "00g 50s 00c", "full_fixed hideLead=false 5000 -> '00g 50s 00c'")
assertCheck(fmtTextHide(50000, "full_fixed", nil, false, true) == "5g 00s 00c", "full_fixed hideLead=true 50000 -> '5g 00s 00c'")
assertCheck(fmtTextHide(5000, "full_fixed", nil, false, true) == "50s 00c", "full_fixed hideLead=true 5000 -> '50s 00c'")
assertCheck(fmtTextHide(500, "full_fixed", nil, false, true) == "5s 00c", "full_fixed hideLead=true 500 -> '5s 00c'")
assertCheck(fmtTextHide(85, "full_fixed", nil, false, true) == "85c", "full_fixed hideLead=true 85 -> '85c'")
assertCheck(fmtTextHide(5, "full_fixed", nil, false, true) == "5c", "full_fixed hideLead=true 5 -> '5c'")
assertCheck(fmtTextHide(0, "full_fixed", nil, false, true) == "0c", "full_fixed hideLead=true 0 -> '0c'")
assertCheck(fmtTextHide(-5000, "full_fixed", nil, true, true) == "-50s 00c", "full_fixed hideLead=true signed -5000 -> '-50s 00c'")

-- zero_padded (0g00s00c) text + icons
assertCheck(fmtTextHide(50000, "zero_padded", nil, false, true) == "5g00s00c", "zero_padded hideLead=true 50000 -> '5g00s00c'")
assertCheck(fmtTextHide(5000, "zero_padded", nil, false, true) == "50s00c", "zero_padded hideLead=true 5000 -> '50s00c'")
assertCheck(fmtTextHide(500, "zero_padded", nil, false, true) == "5s00c", "zero_padded hideLead=true 500 -> '5s00c'")
assertCheck(fmtTextHide(85, "zero_padded", nil, false, true) == "85c", "zero_padded hideLead=true 85 -> '85c'")
assertCheck(fmtTextHide(0, "zero_padded", nil, false, true) == "0c", "zero_padded hideLead=true 0 -> '0c'")
local zpIconsHide = Theme.FormatCurrency(5000, {
	styleOverride = { colorMode = "currency", unitStyle = "icons", formatMode = "zero_padded", hideLeadingZeros = true },
})
assertCheck(zpIconsHide:find("UI-GoldIcon", 1, true) == nil
	and zpIconsHide:find("UI-SilverIcon", 1, true) ~= nil
	and zpIconsHide:find("UI-CopperIcon", 1, true) ~= nil
	and stripIconsToLetters(zpIconsHide) == "50s00c",
	"zero_padded hideLead=true with coin icons drops gold icon cleanly -> '50s00c', got: " .. tostring(zpIconsHide))

-- unpadded_all (0g0s0c)
assertCheck(fmtTextHide(50000, "unpadded_all", nil, false, true) == "5g0s0c", "unpadded_all hideLead=true 50000 -> '5g0s0c'")
assertCheck(fmtTextHide(5000, "unpadded_all", nil, false, true) == "50s0c", "unpadded_all hideLead=true 5000 -> '50s0c'")
assertCheck(fmtTextHide(502, "unpadded_all", nil, false, true) == "5s2c", "unpadded_all hideLead=true 502 -> '5s2c'")
assertCheck(fmtTextHide(85, "unpadded_all", nil, false, true) == "85c", "unpadded_all hideLead=true 85 -> '85c'")

-- custom patterns with hideLeadingZeros=true
assertCheck(fmtTextHide(50000, "custom", "0g 00s 00c", false, true) == "5g 00s 00c", "custom '0g 00s 00c' hideLead=true 50000 -> '5g 00s 00c'")
assertCheck(fmtTextHide(5000, "custom", "0g 00s 00c", false, true) == "50s 00c", "custom '0g 00s 00c' hideLead=true 5000 -> '50s 00c'")
assertCheck(fmtTextHide(500, "custom", "0g 00s 00c", false, true) == "5s 00c", "custom '0g 00s 00c' hideLead=true 500 -> '5s 00c'")
assertCheck(fmtTextHide(85, "custom", "0g 00s 00c", false, true) == "85c", "custom '0g 00s 00c' hideLead=true 85 -> '85c'")
assertCheck(fmtTextHide(0, "custom", "0g 00s 00c", false, true) == "0c", "custom '0g 00s 00c' hideLead=true 0 -> '0c'")
assertCheck(fmtTextHide(50000, "custom", "000g00s00c", false, true) == "5g00s00c", "custom '000g00s00c' hideLead=true 50000 -> '5g00s00c'")
assertCheck(fmtTextHide(5000, "custom", "000g00s00c", false, true) == "50s00c", "custom '000g00s00c' hideLead=true 5000 -> '50s00c'")
assertCheck(fmtTextHide(85, "custom", "000g00s00c", false, true) == "85c", "custom '000g00s00c' hideLead=true 85 -> '85c'")
assertCheck(fmtTextHide(5000, "custom", "0g 00s", false, true) == "50s", "custom '0g 00s' hideLead=true 5000 -> '50s'")
assertCheck(fmtTextHide(50000, "custom", "0g 00s", false, true) == "5g 00s", "custom '0g 00s' hideLead=true 50000 -> '5g 00s'")
assertCheck(fmtTextHide(0, "custom", "0g", false, true) == "0g", "custom '0g' hideLead=true 0 -> '0g'")

-- fixed_4g ignores hideLeadingZeros
assertCheck(fmtTextHide(5000, "fixed_4g", nil, false, true) == "0000g50s00c", "fixed_4g stays '0000g50s00c' even when hideLead=true")

---------------------------------------------------------------------------------------------------
-- 3. 3-Tier Inheritance, Built-in Defaults, ApplyToGroup, Clear & Legacy Sync
---------------------------------------------------------------------------------------------------
Theme.ResetAllCurrencyConfig()
local gDef = Theme.GetCurrencySectionState("global")
local wDef = Theme.GetCurrencySectionState("table_watchlist")
local sDef = Theme.GetCurrencySectionState("mm_sell")
local rDef = Theme.GetCurrencySectionState("table_recipes")
assertCheck(gDef.colorMode == "market" and gDef.unitStyle == "text" and gDef.formatMode == "compact" and gDef.source == "builtin",
	"global default is market + text + compact [builtin]")
assertCheck(wDef.colorMode == "market" and wDef.unitStyle == "icons" and wDef.formatMode == "zero_padded" and wDef.source == "builtin",
	"Watchlist default is market + icons + zero_padded [builtin]")
assertCheck(sDef.colorMode == "currency" and sDef.unitStyle == "icons" and sDef.formatMode == "compact" and sDef.source == "builtin",
	"MM Sell default is currency + icons + compact [builtin]")
assertCheck(rDef.colorMode == "market" and rDef.unitStyle == "text" and rDef.formatMode == "compact"
	and rDef.source == "inherited" and rDef.inheritedFrom == "global",
	"table_recipes initially inherits global default")

-- Global override reaches children unless blocked by closer group/child override or built-in default
Theme.SetCurrencySectionConfig("global", { colorMode = "currency", unitStyle = "icons", formatMode = "fixed_4g" })
local mMerch = Theme.GetCurrencySectionState("mm_merchant")
local wAfterGlobal = Theme.GetCurrencySectionState("table_watchlist")
local sAfterGlobal = Theme.GetCurrencySectionState("mm_sell")
assertCheck(mMerch.colorMode == "currency" and mMerch.unitStyle == "icons" and mMerch.formatMode == "fixed_4g"
	and mMerch.inheritedFrom == "global",
	"global override inherits down to mm_merchant")
assertCheck(wAfterGlobal.colorMode == "market" and wAfterGlobal.unitStyle == "icons" and wAfterGlobal.formatMode == "zero_padded",
	"Watchlist built-in default stays intact when only global is changed")
assertCheck(sAfterGlobal.colorMode == "currency" and sAfterGlobal.unitStyle == "icons" and sAfterGlobal.formatMode == "compact",
	"MM Sell built-in default stays intact when only global is changed")

-- Group override beats global; child override beats both group and global
Theme.SetCurrencySectionConfig("tables", { colorMode = "mono", unitStyle = "text", formatMode = "zero_padded" })
local rUnderTables = Theme.GetCurrencySectionState("table_recipes")
assertCheck(rUnderTables.colorMode == "mono" and rUnderTables.unitStyle == "text"
	and rUnderTables.formatMode == "zero_padded" and rUnderTables.inheritedFrom == "tables",
	"All Tables override beats global for table_recipes")

Theme.SetCurrencySectionConfig("table_recipes", { colorMode = "market", unitStyle = "icons", formatMode = "unpadded_all" })
local rCustom = Theme.GetCurrencySectionState("table_recipes")
assertCheck(rCustom.colorMode == "market" and rCustom.unitStyle == "icons"
	and rCustom.formatMode == "unpadded_all" and rCustom.source == "custom",
	"Child override on table_recipes beats both All Tables and Global")

-- ApplyCurrencyToGroup("tables") overrides children including Watchlist, leaving overviews & mm_sell untouched
Theme.ApplyCurrencyToGroup("tables")
local rAfterGrp = Theme.GetCurrencySectionState("table_recipes")
local wAfterGrp = Theme.GetCurrencySectionState("table_watchlist")
local oAfterTblGrp = Theme.GetCurrencySectionState("overview_today")
assertCheck(rAfterGrp.inheritedFrom == "tables" and rAfterGrp.formatMode == "zero_padded"
	and wAfterGrp.inheritedFrom == "tables" and wAfterGrp.colorMode == "mono" and wAfterGrp.unitStyle == "text",
	"ApplyCurrencyToGroup('tables') clears child overrides and forces Watchlist to inherit Tables")
assertCheck(oAfterTblGrp.inheritedFrom == "global" and oAfterTblGrp.formatMode == "fixed_4g",
	"ApplyCurrencyToGroup('tables') leaves Overviews inheriting global")

-- ApplyCurrencyToGroup("overviews") propagates to today, goblintv, portfolio
Theme.SetCurrencySectionConfig("overviews", { colorMode = "currency", unitStyle = "text", formatMode = "unpadded_all" })
Theme.ApplyCurrencyToGroup("overviews")
for _, ovKey in ipairs({ "overview_today", "overview_goblintv", "overview_portfolio" }) do
	local st = Theme.GetCurrencySectionState(ovKey)
	assertCheck(st.inheritedFrom == "overviews" and st.formatMode == "unpadded_all" and st.colorMode == "currency",
		"ApplyCurrencyToGroup('overviews') propagates to " .. ovKey)
end

-- ClearCurrencySectionOverride(true vs false)
Theme.ClearCurrencySectionOverride("table_watchlist", false)
local wBuiltinAgain = Theme.GetCurrencySectionState("table_watchlist")
assertCheck(wBuiltinAgain.source == "builtin" and wBuiltinAgain.unitStyle == "icons" and wBuiltinAgain.formatMode == "zero_padded",
	"ClearCurrencySectionOverride('table_watchlist', false) restores built-in Watchlist default")
Theme.ClearCurrencySectionOverride("table_watchlist", true)
local wForcedInherit = Theme.GetCurrencySectionState("table_watchlist")
assertCheck(wForcedInherit.source == "inherited" and wForcedInherit.inheritedFrom == "tables"
	and wForcedInherit.formatMode == "zero_padded" and wForcedInherit.unitStyle == "text",
	"ClearCurrencySectionOverride('table_watchlist', true) forces inheritance from parent group")

-- ResetAllCurrencyConfig + revision bump + legacy priceDisplayMode sync
local revBefore = Theme.GetCurrencyRevision()
Theme.ResetAllCurrencyConfig()
assertCheck(Theme.GetCurrencyRevision() > revBefore
	and Theme.GetCurrencySectionState("table_watchlist").source == "builtin"
	and Theme.GetCurrencySectionState("global").formatMode == "compact",
	"ResetAllCurrencyConfig bumps currency revision and restores all defaults")

local revLegacy = Theme.GetCurrencyRevision()
MerchantMasterDB.priceDisplayMode = "no_copper"
assertCheck(Theme.GetPriceDisplayMode() == "no_copper" and Theme.GetCurrencyRevision() > revLegacy,
	"Direct legacy MerchantMasterDB.priceDisplayMode='no_copper' syncs cleanly")
MerchantMasterDB.priceDisplayMode = "compact"
assertCheck(Theme.GetPriceDisplayMode() == "compact",
	"Restoring MerchantMasterDB.priceDisplayMode='compact' syncs back cleanly")

-- hideLeadingZeros inheritance, explicit child false override, ApplyCurrencyToGroup, HasEffectiveCurrencyOverride
Theme.ResetAllCurrencyConfig()
Theme.SetCurrencySectionConfig("global", { formatMode = "zero_padded", hideLeadingZeros = true })
assertCheck(Theme.HasEffectiveCurrencyOverride("global") == true,
	"HasEffectiveCurrencyOverride('global') detects global hideLeadingZeros=true change")
local recInhHide = Theme.GetCurrencySectionState("table_recipes")
assertCheck(recInhHide.hideLeadingZeros == true and recInhHide.inheritedFrom == "global",
	"global hideLeadingZeros=true inherits down to child section")
Theme.SetCurrencySectionConfig("tables", { formatMode = "zero_padded", hideLeadingZeros = true })
Theme.SetCurrencySectionConfig("table_recipes", { hideLeadingZeros = false })
local recExplicitFalse = Theme.GetCurrencySectionState("table_recipes")
assertCheck(recExplicitFalse.hideLeadingZeros == false and recExplicitFalse.source == "custom",
	"Explicit child hideLeadingZeros=false overrides parent hideLeadingZeros=true without Lua falsy clobbering")
local fakeFalseOverride = Theme.FormatCurrency(5000, { section = "tables", styleOverride = { hideLeadingZeros = false } })
assertCheck(stripColor(fakeFalseOverride) == "0g50s00c",
	"FormatCurrency honors explicit styleOverride.hideLeadingZeros=false over section true")
Theme.ApplyCurrencyToGroup("tables")
local recAfterGrpHide = Theme.GetCurrencySectionState("table_recipes")
assertCheck(recAfterGrpHide.hideLeadingZeros == true and recAfterGrpHide.inheritedFrom == "tables",
	"ApplyCurrencyToGroup('tables') propagates hideLeadingZeros=true and resets child explicit false")
Theme.ResetAllCurrencyConfig()

---------------------------------------------------------------------------------------------------
-- 4. End-to-End Section Rendering Checks
---------------------------------------------------------------------------------------------------
Theme.ResetAllCurrencyConfig()

-- Watchlist section default vs fixed_4g override (verifying addGoldCommas removal preserves 0002g)
do
	local wlDefault = Theme.FormatCurrency(20000, { section = "table_watchlist", marketDir = 1 })
	assertCheck(wlDefault:find("UI-GoldIcon", 1, true) ~= nil and stripIconsToLetters(wlDefault) == "2g00s00c",
		"Watchlist section renders 2g00s00c with coin icons by default, got: " .. tostring(wlDefault))

	Theme.SetCurrencySectionConfig("table_watchlist", { colorMode = "mono", unitStyle = "text", formatMode = "fixed_4g" })
	local wt = assert(app.ui.watchlistTable, "watchlistTable present")
	local origDpSet = wt.scrollBox.SetDataProvider
	local capturedRow
	if not wt.scrollBox._frames then wt.scrollBox._frames = {} end
	wt.scrollBox.SetDataProvider = function(self, dp)
		origDpSet(self, dp)
		local fr = self._frames[1]
		if not fr then
			fr = CreateFrame("Button", nil, self)
			self._frames[1] = fr
		end
		local items = dp:GetCollection()
		if items[1] and self._view and self._view._initFn then
			fr:Show()
			self._view._initFn(fr, items[1])
			capturedRow = fr
		end
	end
	wt.setRows({
		{
			key = "item:4304", kind = "item", itemID = 4304, name = "Thick Leather", quality = 1,
			unitAH = 20000, profit = 5000, trendPct = 5, trend24hDelta = 1000, trend24hPct = 5, salesPerDay = 4,
		},
	})
	local rawAH = capturedRow and capturedRow.cellGroup and capturedRow.cellGroup.cellsByKey.unitAH.fs:GetText() or ""
	assertCheck(stripColor(rawAH) == "0002g00s00c",
		"Watchlist live table row preserves fixed_4g leading zeros ('0002g00s00c'), got: " .. tostring(rawAH))
	wt.scrollBox.SetDataProvider = origDpSet
	Theme.ClearCurrencySectionOverride("table_watchlist")
end

-- All Recipes (table_recipes) & All Items (table_all_items) follow their own section configs + fixed_4g
do
	local superList = assert(ns.SuperList, "ns.SuperList loaded")
	local allItems = assert(ns.AllItems, "ns.AllItems loaded")
	Theme.SetCurrencySectionConfig("table_recipes", { colorMode = "mono", unitStyle = "text", formatMode = "fixed_4g" })
	Theme.SetCurrencySectionConfig("table_all_items", { colorMode = "currency", unitStyle = "icons", formatMode = "zero_padded" })

	local rTbl = assert(app.ui.recipesTable, "recipesTable present")
	if not rTbl.scrollBox._frames then rTbl.scrollBox._frames = {} end
	local rRow = CreateFrame("Button", nil, rTbl.scrollBox)
	local rec = assert(ns.RECIPES_BY_OUTPUT and next(ns.RECIPES_BY_OUTPUT), "recipe exists")
	local firstRec = ns.RECIPES_BY_OUTPUT[rec][1]
	rTbl.scrollBox._view._initFn(rRow, {
		key = "recipe:" .. tostring(firstRec.spellID), kind = "recipe", spellID = firstRec.spellID,
		outputItemID = firstRec.outputItemID, name = firstRec.name or "Test", quality = 2,
		prof = firstRec.prof or "tailoring", requiredSkill = 1,
		unitAH = 20000, craftCost = 10000, profit = 10000, buyCostCopper = 10000, turnoverPerDay = 20000,
		salesPerDay = 1, known = true, _ver = 1,
	})
	local recAH = rRow.cellGroup and rRow.cellGroup.cellsByKey.unitAH.fs:GetText() or ""
	assertCheck(stripColor(recAH) == "0002g00s00c",
		"All Recipes live cell preserves table_recipes fixed_4g ('0002g00s00c'), got: " .. tostring(recAH))

	local aTbl = assert(app.ui.allItemsTable, "allItemsTable present")
	if not aTbl.scrollBox._frames then aTbl.scrollBox._frames = {} end
	local aRow = CreateFrame("Button", nil, aTbl.scrollBox)
	aTbl.scrollBox._view._initFn(aRow, {
		key = "item:4304", itemID = 4304, name = "Thick Leather", quality = 1,
		unitAH = 20000, vendorSell = 500, marketValue = 20000, salesPerDay = 3, turnoverPerDay = 60000,
	})
	local aiAH = aRow.cellGroup and aRow.cellGroup.cellsByKey.unitAH.fs:GetText() or ""
	assertCheck(aiAH:find("UI-GoldIcon", 1, true) ~= nil and stripIconsToLetters(aiAH) == "2g00s00c",
		"All Items live cell reflects table_all_items currency+icons+zero_padded, got: " .. tostring(aiAH))

	assertCheck(superList ~= nil and allItems ~= nil, "SuperList and AllItems controllers verified")
	Theme.ResetAllCurrencyConfig()
end

-- MM Sell (mm_sell) default vs custom override
if ns.AHSellTab and type(ns.AHSellTab.FormatCoinMoney) == "function" then
	local sDefault = ns.AHSellTab.FormatCoinMoney(20500)
	assertCheck(sDefault:find("UI-GoldIcon", 1, true) ~= nil and stripIconsToLetters(sDefault) == "2g 05s",
		"AHSellTab.FormatCoinMoney defaults to currency + coin icons + compact, got: " .. tostring(sDefault))

	Theme.SetCurrencySectionConfig("mm_sell", { colorMode = "mono", unitStyle = "text", formatMode = "zero_padded" })
	local sCustom = ns.AHSellTab.FormatCoinMoney(20500)
	assertCheck(sCustom:find("UI-GoldIcon", 1, true) == nil and stripColor(sCustom) == "2g05s00c",
		"AHSellTab.FormatCoinMoney reflects mm_sell override ('2g05s00c' text), got: " .. tostring(sCustom))
	Theme.ResetAllCurrencyConfig()
end

-- Disenchant, Crafting Strip, MM Merchant, Sniper, Leveling via FormatMoneyCompact / FormatCurrency
for _, secKey in ipairs({ "mm_merchant", "crafting_strip", "disenchant", "table_sniper", "table_leveling", "table_writs", "table_crates", "table_forged", "table_daily_crafts", "table_monopolies" }) do
	Theme.SetCurrencySectionConfig(secKey, { colorMode = "currency", unitStyle = "icons", formatMode = "zero_padded" })
	local out = ns.FormatMoneyCompact(10203, false, secKey)
	assertCheck(out:find("UI-GoldIcon", 1, true) ~= nil and stripIconsToLetters(out) == "1g02s03c",
		secKey .. " section routes cleanly through FormatMoneyCompact/UI_Theme")
	Theme.ClearCurrencySectionOverride(secKey)
end

-- Overviews: DashboardBrief (overview_today) & DashboardBloomberg (overview_goblintv)
if ns.DashboardBrief and type(ns.DashboardBrief.FormatCopper) == "function" then
	assertCheck(ns.DashboardBrief.FormatCopper(40000000, false) == "4,000g"
		and ns.DashboardBrief.FormatCopper(1600, false) == "16s",
		"DashboardBrief.FormatCopper keeps clean summary text when overview_today has no override")

	Theme.SetCurrencySectionConfig("overview_today", { colorMode = "currency", unitStyle = "icons", formatMode = "zero_padded" })
	local ovCustom = ns.DashboardBrief.FormatCopper(20500, false, "overview_today")
	assertCheck(ovCustom:find("UI-GoldIcon", 1, true) ~= nil and stripIconsToLetters(ovCustom) == "2g05s00c",
		"DashboardBrief.FormatCopper delegates to Theme.FormatCurrency when overview_today is customized")

	Theme.SetCurrencySectionConfig("overview_goblintv", { colorMode = "market", unitStyle = "icons", formatMode = "zero_padded" })
	local pal = Theme.GetActivePalette()
	local gtvUp = ns.DashboardBrief.FormatCopper(20500, false, "overview_goblintv", 1)
	assertCheck(gtvUp:find("UI-GoldIcon", 1, true) ~= nil
		and hasHex(gtvUp, pal.hexPositive or "30d158")
		and stripIconsToLetters(gtvUp) == "2g05s00c",
		"GoblinTV overview_goblintv renders market-colored icons + 0g00s00c when customized")
	Theme.ResetAllCurrencyConfig()
end

-- Portfolio & Analytics Tables (overview_portfolio, table_analytics) + Item Tooltips (tooltips)
do
	local pOut = Theme.FormatCurrency(500000, { section = "overview_portfolio", signed = true, marketDir = 1 })
	assertCheck(stripColor(pOut) == "+50g 00s", "overview_portfolio defaults cleanly to compact market format")
	Theme.SetCurrencySectionConfig("table_analytics", { colorMode = "currency", unitStyle = "icons", formatMode = "fixed_4g" })
	local aOut = Theme.FormatCurrency(500000, { section = "table_analytics" })
	assertCheck(aOut:find("UI-GoldIcon", 1, true) ~= nil and stripIconsToLetters(aOut) == "0050g00s00c",
		"table_analytics renders custom currency+icons+fixed_4g override")

	if ns.Analytics and ns.Analytics.TooltipPrefs and type(ns.Analytics.TooltipPrefs.FormatMoney) == "function" then
		Theme.SetCurrencySectionConfig("tooltips", { colorMode = "currency", unitStyle = "icons", formatMode = "zero_padded" })
		local ttOut = ns.Analytics.TooltipPrefs.FormatMoney(20503, false, false)
		assertCheck(ttOut:find("UI-GoldIcon", 1, true) ~= nil and stripIconsToLetters(ttOut) == "2g05s03c",
			"TooltipPrefs.FormatMoney delegates to Theme.FormatCurrency when tooltips section has override, got: " .. tostring(ttOut))
	end
	Theme.ResetAllCurrencyConfig()
end

-- GetCurrencyColumnWidth & Window.LayoutTable integration
do
	assertCheck(type(Theme.GetCurrencyColumnWidth) == "function", "Theme.GetCurrencyColumnWidth exported")
	Theme.SetCurrencySectionConfig("table_disenchant_crafter", {
		colorMode = "currency", unitStyle = "icons", formatMode = "full_fixed", hideLeadingZeros = true,
	})
	local wIconsFull = Theme.GetCurrencyColumnWidth("table_disenchant_crafter", false)
	local wIconsFullSigned = Theme.GetCurrencyColumnWidth("table_disenchant_crafter", true)
	assertCheck(wIconsFullSigned > wIconsFull, "signed currency width exceeds unsigned width")

	Theme.SetCurrencySectionConfig("table_disenchant_crafter", {
		colorMode = "currency", unitStyle = "text", formatMode = "full_fixed", hideLeadingZeros = true,
	})
	local wTextFull = Theme.GetCurrencyColumnWidth("table_disenchant_crafter", false)
	assertCheck(wIconsFull > wTextFull, "icon currency width exceeds text g/s/c width")

	Theme.SetCurrencySectionConfig("table_disenchant_crafter", {
		colorMode = "currency", unitStyle = "icons", formatMode = "zero_padded", hideLeadingZeros = false,
	})
	local wIconsZero = Theme.GetCurrencyColumnWidth("table_disenchant_crafter", false)
	assertCheck(wIconsFull > wIconsZero, "full_fixed (00g 00s 00c) width exceeds zero_padded (0g00s00c)")

	Theme.SetCurrencySectionConfig("table_disenchant_crafter", {
		colorMode = "currency", unitStyle = "icons", formatMode = "fixed_4g", hideLeadingZeros = false,
	})
	local wIcons4g = Theme.GetCurrencyColumnWidth("table_disenchant_crafter", false)
	assertCheck(wIcons4g > wIconsZero, "fixed_4g (0000g00s00c) width exceeds zero_padded")

	Theme.SetCurrencySectionConfig("table_disenchant_crafter", {
		colorMode = "currency", unitStyle = "text", formatMode = "no_copper", hideLeadingZeros = false,
	})
	local wNoCopper = Theme.GetCurrencyColumnWidth("table_disenchant_crafter", false)
	assertCheck(wIconsZero > wNoCopper, "zero_padded with copper exceeds no_copper width")

	Theme.SetCurrencySectionConfig("table_disenchant_crafter", {
		colorMode = "currency", unitStyle = "icons", formatMode = "custom", customPattern = "0g",
	})
	local wCustomG = Theme.GetCurrencyColumnWidth("table_disenchant_crafter", false)
	Theme.SetCurrencySectionConfig("table_disenchant_crafter", {
		colorMode = "currency", unitStyle = "icons", formatMode = "custom", customPattern = "0g 00s 00c",
	})
	local wCustomGSC = Theme.GetCurrencyColumnWidth("table_disenchant_crafter", false)
	assertCheck(wCustomGSC > wCustomG, "custom 0g 00s 00c width exceeds custom 0g")

	Theme.SetCurrencySectionConfig("table_disenchant_crafter", {
		colorMode = "currency", unitStyle = "icons", formatMode = "full_fixed", hideLeadingZeros = true,
	})
	if ns.Window and type(ns.Window.LayoutTable) == "function" then
		local cols = {
			{ key = "name", label = "Name", width = 128, minWidth = 104, grow = 420 },
			{ key = "craftCost", label = "Craft Cost", width = 66, minWidth = 60, grow = 14, money = true, currencySection = "table_disenchant_crafter" },
			{ key = "deSummary", label = "Primary DE", width = 112, minWidth = 92, grow = 160 },
			{ key = "minDE", label = "Min DE", width = 66, minWidth = 60, grow = 14, money = true, currencySection = "table_disenchant_crafter" },
			{ key = "avgDE", label = "Avg DE", width = 68, minWidth = 62, grow = 14, money = true, currencySection = "table_disenchant_crafter" },
			{ key = "avgProfit", label = "Avg Profit", width = 70, minWidth = 64, grow = 18, money = true, moneySigned = true, currencySection = "table_disenchant_crafter" },
			{ key = "totalProfitCap", label = "Profit Cap", width = 70, minWidth = 62, grow = 14, money = true, moneySigned = true, currencySection = "table_disenchant_crafter" },
		}
		local hdrBar = CreateFrame("Frame")
		local tbl = { columns = cols, colX = {}, headerBtns = {}, headerBar = hdrBar, proportional = true }
		ns.Window.LayoutTable(tbl, 1500, 1)
		assertCheck(cols[2].width >= wIconsFull and cols[4].width >= wIconsFull and cols[5].width >= wIconsFull,
			"wide viewport expands unsigned money cols to full GetCurrencyColumnWidth")
		assertCheck(cols[6].width >= wIconsFullSigned and cols[7].width >= wIconsFullSigned,
			"wide viewport expands signed money cols to full GetCurrencyColumnWidth")
		assertCheck(cols[1].width > 104 and cols[3].width > 92,
			"excess viewport after money cols still expands grow text cols")

		-- Switching section currency mode to narrower no_copper at identical width invalidates cache
		Theme.SetCurrencySectionConfig("table_disenchant_crafter", {
			colorMode = "currency", unitStyle = "text", formatMode = "no_copper", hideLeadingZeros = false,
		})
		ns.Window.LayoutTable(tbl, 1500, 1)
		assertCheck(cols[2].width < wIconsFull and cols[1].width > 200,
			"switching to narrower no_copper mode invalidates colSig and redistributes width to name")
	end
	Theme.ResetAllCurrencyConfig()
end

print(string.format("CURRENCY_DISPLAY_TESTS: PASS (%d assertions)", assertions))
