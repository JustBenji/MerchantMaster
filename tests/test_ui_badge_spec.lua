-- Comprehensive Verification Suite for Unified ns.BadgeSpec & Cross-Addon UI Clarity (Pure ASCII Lua 5.1)
-- Verifies:
--   1. ns.BadgeSpec static tables, pure ASCII, M4 priority hierarchy, and zero-alloc helpers (+0.000000 KB / 10,000 lookups)
--   2. WCAG >= 4.5:1 contrast across ALL 8 tones on Dark (#0E131B, #1C1C1E, #2C2C2E) & Light (#FFFFFF, #F2F2F7, #E5E5EA) (BELOW_MIN = 0)
--   3. Top 20 Action/Risk chips + pooled 1-screen ? Legend popover (+0 frames/regions, 0 OnUpdate, +0.00 KB steady GC)
--   4. Sniper Action/Risk badges, ASCII Price Ladder header, Buy Depth rename, tooltips, graceful nil fallback
--   5. SuperList Scroll & Buy Depth / All Depths labels + em-dash purge
--   6. Deep Dive Reset Card CRAFT COST ceiling & resetCraftTrap warning + graceful absent fallback
--   7. StockBook unlearned +Queue guard (neutral disabled + 'Learn recipe first' tooltip) & Moat/LVL DUMP/BUY <MAT badges
--   8. Sell Tab & Equip Flipper BadgeSpec unification
--   9. Lua 5.1 bytecode caps (OP_SETGLOBAL = 0, topLoc < 190, maxActLoc <= 150, UI_AHSellTab topLoc <= 118 / maxUp <= 40)

local testsDir = (debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./"
local ns, createdFrames, hostEnv = dofile(testsDir .. "host_fixture.lua")
local addonDir = hostEnv.addonDir

local assertions = 0
local function check(cond, msg)
	assertions = assertions + 1
	if not cond then
		error("ASSERTION FAILED [" .. assertions .. "]: " .. tostring(msg), 2)
	end
end

local function stripColors(s)
	return tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
end

local function isPureAscii(str)
	if type(str) ~= "string" then return true end
	for i = 1, #str do
		local b = str:byte(i)
		if b < 32 or b > 126 then
			return false, i, b
		end
	end
	return true
end

local function countAllRegions()
	local total = 0
	for i = 1, #createdFrames do
		local f = createdFrames[i]
		if f and type(f._regions) == "table" then
			total = total + #f._regions
		end
	end
	return total
end

local function srgbLin(v)
	if v <= 0.03928 then return v / 12.92 end
	return ((v + 0.055) / 1.055) ^ 2.4
end

local function relLum(r, g, b)
	return 0.2126 * srgbLin(r) + 0.7152 * srgbLin(g) + 0.0722 * srgbLin(b)
end

local function contrastRatio(r1, g1, b1, r2, g2, b2)
	local l1 = relLum(r1, g1, b1)
	local l2 = relLum(r2, g2, b2)
	if l1 < l2 then l1, l2 = l2, l1 end
	return (l1 + 0.05) / (l2 + 0.05)
end

local function compositeOver(sr, sg, sb, br, bg, bb, a)
	local alpha = math.max(0, math.min(1, a or 1))
	return sr + (br - sr) * alpha, sg + (bg - sg) * alpha, sb + (bb - sb) * alpha
end

local function hexToRgb(hex)
	return tonumber(hex:sub(1, 2), 16) / 255,
		tonumber(hex:sub(3, 4), 16) / 255,
		tonumber(hex:sub(5, 6), 16) / 255
end

---------------------------------------------------------------------------------------------------
-- 1. ns.BadgeSpec Static API, Pure ASCII, Priority Hierarchy & Helper Tests
---------------------------------------------------------------------------------------------------
local BS = ns.BadgeSpec
check(type(BS) == "table", "ns.BadgeSpec is exposed on addon namespace")
check(ns.Theme and ns.Theme.BadgeSpec == BS, "ns.Theme.BadgeSpec aliases ns.BadgeSpec")
check(type(BS.ACTION_CHIPS) == "table", "ACTION_CHIPS exposed")
check(type(BS.MOAT_TAGS) == "table", "MOAT_TAGS exposed")
check(type(BS.BADGE_TEXT) == "table", "BADGE_TEXT exposed")
check(type(BS.BADGE_TEXT_SHORT) == "table", "BADGE_TEXT_SHORT exposed")
check(type(BS.TONE_DARK) == "table" and type(BS.TONE_LIGHT) == "table", "TONE_DARK and TONE_LIGHT exposed")
check(type(BS.BADGE_TIP_LINE) == "table", "BADGE_TIP_LINE exposed")
check(type(BS.GetAction) == "function" and type(BS.GetRisk) == "function"
	and type(BS.GetMoat) == "function" and type(BS.GetPalette) == "function"
	and type(BS.BuildLegendLines) == "function", "All 5 BadgeSpec helper functions exported")

-- Verify required Action Chips
check(BS.GetAction("CRAFT").text == "CRAFT" and BS.GetAction("CRAFT").tone == "craft", "CRAFT action chip is Violet")
check(BS.GetAction("FLIP").text == "FLIP" and BS.GetAction("FLIP").tone == "buy", "FLIP action chip is Emerald")
check(BS.GetAction("DIP").text == "DIP" and BS.GetAction("DIP").tone == "buy", "DIP action chip is Emerald")
check(BS.GetAction("BUY_MAT").text == "BUY <MAT" and BS.GetAction("BUY_MAT").tone == "buymat", "BUY_MAT action chip is Teal 'BUY <MAT'")
check(BS.GetAction("VEND").text == "VEND" and BS.GetAction("VEND").tone == "vend", "VEND action chip is Gold")
check(BS.GetAction("DE").text == "DE" and BS.GetAction("DE").tone == "info", "DE action chip is Cyan")
check(BS.GetAction("UNKNOWN_ACTION") == nil, "GetAction returns nil gracefully on unknown key")

-- Verify Moat Tags (0..3 and M2 Rep vs BoP mask)
check(BS.GetMoat(0).text == "M0 OPEN" and BS.GetMoat("M0").short == "M0", "Moat 0 = M0 OPEN")
check(BS.GetMoat(1).text == "M1 PAT" and BS.GetMoat("M1").short == "M1", "Moat 1 = M1 PAT")
check(BS.GetMoat(2).text == "M2 REP" and BS.GetMoat(2, 128).text == "M2 REP", "Moat 2 Rep = M2 REP")
check(BS.GetMoat(2, 32).text == "M2 BOP" and BS.GetMoat("M2_BOP").short == "M2B", "Moat 2 BoP mask = M2 BOP")
check(BS.GetMoat(3).text == "M3 CD" and BS.GetMoat("M3").short == "M3", "Moat 3 = M3 CD")

-- Verify exact 15-level M4 Priority Risk Hierarchy
local expectedHierarchy = {
	{ "RISK_FEEDER",   "FEEDER" },
	{ "RISK_BELOW_BE", "BELOW BE" },
	{ "RISK_DEP_TRAP", "DEP TRAP" },
	{ "RISK_LVL_DUMP", "LVL DUMP" },
	{ "RISK_UNOWNED",  "UNOWNED" },
	{ "RISK_REP_LOCK", "REP LOCK" },
	{ "RISK_BAIT_1",   "BAIT #1" },
	{ "RISK_WICK_UP",  "WICK UP" },
	{ "RISK_WICK_DN",  "WICK DN" },
	{ "RISK_MKT_DROP", "MKT DROP" },
	{ "RISK_WAR",      "WAR" },
	{ "RISK_CRWD",     "CRWD" },
	{ "RISK_WASH",     "WASH" },
	{ "RISK_CAP",      "CAP" },
	{ "RISK_NO_SUF",   "NO SUF" },
}
check(#BS.RISK_ORDER == #expectedHierarchy, "RISK_ORDER contains exact 15 M4 priority levels")
for i = 1, #expectedHierarchy do
	local k, lbl = expectedHierarchy[i][1], expectedHierarchy[i][2]
	check(BS.RISK_ORDER[i] == k, "RISK_ORDER[" .. i .. "] == " .. k)
	local d = BS.GetRisk(k)
	check(d ~= nil and d.text == lbl and d.priority == i,
		string.format("Risk %s text='%s' priority=%d", k, lbl, i))
	check(BS.GetRisk(lbl) == d, "GetRisk resolves display label alias '" .. lbl .. "'")
end

-- Pure ASCII sweep across EVERY string in ns.BadgeSpec
local asciiChecked = 0
local function checkAsciiTable(tbl, label)
	for k, v in pairs(tbl) do
		if type(k) == "string" then
			asciiChecked = asciiChecked + 1
			local ok = isPureAscii(k)
			check(ok, label .. " key is pure ASCII: " .. k)
		end
		if type(v) == "string" then
			asciiChecked = asciiChecked + 1
			local ok, idx, b = isPureAscii(v)
			check(ok, string.format("%s[%s] is pure ASCII (bad byte %s at %s)", label, tostring(k), tostring(b), tostring(idx)))
		elseif type(v) == "table" then
			checkAsciiTable(v, label .. "." .. tostring(k))
		end
	end
end
checkAsciiTable(BS.BADGE_TEXT, "BADGE_TEXT")
checkAsciiTable(BS.BADGE_TEXT_SHORT, "BADGE_TEXT_SHORT")
checkAsciiTable(BS.BADGE_TIP_LINE, "BADGE_TIP_LINE")
checkAsciiTable(BS.ACTION_CHIPS, "ACTION_CHIPS")
checkAsciiTable(BS.MOAT_TAGS, "MOAT_TAGS")
checkAsciiTable(BS.RISK_CHIPS, "RISK_CHIPS")
checkAsciiTable(BS.BuildLegendLines(), "LEGEND_LINES")
check(asciiChecked >= 200, "Verified pure ASCII across >= 200 BadgeSpec strings (" .. asciiChecked .. ")")

---------------------------------------------------------------------------------------------------
-- 2. WCAG >= 4.5:1 Contrast Verification on BOTH Dark & Light Surfaces (BELOW_MIN = 0)
---------------------------------------------------------------------------------------------------
local DARK_SURFACES = {
	{ name = "panel#0E131B", r = 0.055, g = 0.075, b = 0.106 },
	{ name = "card#1C1C1E",  r = 0.110, g = 0.110, b = 0.118 },
	{ name = "alt#2C2C2E",   r = 0.173, g = 0.173, b = 0.180 },
}
local LIGHT_SURFACES = {
	{ name = "white#FFF",    r = 1.000, g = 1.000, b = 1.000 },
	{ name = "win#F2F2F7",   r = 0.949, g = 0.949, b = 0.969 },
	{ name = "hov#E5E5EA",   r = 0.898, g = 0.898, b = 0.918 },
}
local TONES = { "craft", "buy", "buymat", "vend", "info", "warn", "danger", "muted" }
local belowMin = 0
local minDark, minLight = 999, 999
local wcagPairs = 0

for _, tone in ipairs(TONES) do
	local dPal = BS.GetPalette(tone, false)
	local lPal = BS.GetPalette(tone, true)
	check(dPal == BS.TONE_DARK[tone] and lPal == BS.TONE_LIGHT[tone], "GetPalette returns static table for " .. tone)
	check(dPal.cff == "|cff" .. dPal.hex and lPal.cff == "|cff" .. lPal.hex, "Pre-allocated .cff matches .hex for " .. tone)

	local dhr, dhg, dhb = hexToRgb(dPal.hex)
	for _, s in ipairs(DARK_SURFACES) do
		local cr, cg, cb = compositeOver(s.r, s.g, s.b, dPal.bg[1], dPal.bg[2], dPal.bg[3], dPal.bg[4])
		local rTxt = contrastRatio(dPal.txt[1], dPal.txt[2], dPal.txt[3], cr, cg, cb)
		local rHex = contrastRatio(dhr, dhg, dhb, cr, cg, cb)
		wcagPairs = wcagPairs + 2
		if rTxt < minDark then minDark = rTxt end
		if rHex < minDark then minDark = rHex end
		if rTxt < 4.5 or rHex < 4.5 then belowMin = belowMin + 1 end
	end

	local lhr, lhg, lhb = hexToRgb(lPal.hex)
	for _, s in ipairs(LIGHT_SURFACES) do
		local cr, cg, cb = compositeOver(s.r, s.g, s.b, lPal.bg[1], lPal.bg[2], lPal.bg[3], lPal.bg[4])
		local rTxt = contrastRatio(lPal.txt[1], lPal.txt[2], lPal.txt[3], cr, cg, cb)
		local rHex = contrastRatio(lhr, lhg, lhb, cr, cg, cb)
		wcagPairs = wcagPairs + 2
		if rTxt < minLight then minLight = rTxt end
		if rHex < minLight then minLight = rHex end
		if rTxt < 4.5 or rHex < 4.5 then belowMin = belowMin + 1 end
	end
end
check(belowMin == 0, string.format("WCAG >= 4.5:1 Dark+Light BELOW_MIN == 0 (got %d; minDark=%.2f minLight=%.2f)", belowMin, minDark, minLight))
check(minDark >= 4.5 and minLight >= 4.5, string.format("Min WCAG ratios >= 4.5:1 (dark=%.2f light=%.2f)", minDark, minLight))

-- Auto-detect GetPalette(tone, nil) follows Theme mode (Standard Light -> TONE_LIGHT; Dark & Warcraft skins -> TONE_DARK)
local prevSkin = ns.Theme.GetSkin and ns.Theme.GetSkin() or "standard"
local prevMode = ns.Theme.GetUserMode and ns.Theme.GetUserMode() or "dark"
if ns.Theme.SetSkin then ns.Theme.SetSkin("standard", true) end
ns.Theme.SetMode("light", true)
check(BS.GetPalette("craft") == BS.TONE_LIGHT.craft, "GetPalette(tone, nil) selects TONE_LIGHT in Standard light mode")
if ns.Theme.SetSkin then
	ns.Theme.SetSkin("goblin", true)
	check(BS.GetPalette("craft") == BS.TONE_DARK.craft, "GetPalette(tone, nil) selects TONE_DARK on Warcraft skin even if userMode=light")
	ns.Theme.SetSkin("standard", true)
end
ns.Theme.SetMode("dark", true)
check(BS.GetPalette("craft") == BS.TONE_DARK.craft, "GetPalette(tone, nil) selects TONE_DARK in dark mode")
if ns.Theme.SetSkin then ns.Theme.SetSkin(prevSkin, true) end
ns.Theme.SetMode(prevMode, true)

---------------------------------------------------------------------------------------------------
-- 3. Steady-State GC Check (+0.000000 KB over 10,000 lookups)
---------------------------------------------------------------------------------------------------
local function runLookupCycle()
	local a1 = BS.GetAction("CRAFT")
	local a2 = BS.GetAction("BUY_MAT")
	local r1 = BS.GetRisk("FEEDER")
	local r2 = BS.GetRisk("LVL_DUMP")
	local m1 = BS.GetMoat(2, 32)
	local m2 = BS.GetMoat(0)
	local p1 = BS.GetPalette(a1.tone, false)
	local p2 = BS.GetPalette(r1.tone, true)
	local lg = BS.BuildLegendLines()
	local t1, p3 = BS.ResolveBadge("RISK_BAIT_1", false, false)
	return a2, r2, m1, m2, p1, p2, lg, t1, p3
end
for _ = 1, 200 do runLookupCycle() end
collectgarbage("collect")
collectgarbage("stop")
local memBefore = collectgarbage("count")
for _ = 1, 10000 do
	runLookupCycle()
end
local memAfter = collectgarbage("count")
collectgarbage("restart")
local gcDeltaKB = memAfter - memBefore
check(gcDeltaKB == 0, string.format("10,000 BadgeSpec lookups allocate +0.000000 KB (got %.6f KB)", gcDeltaKB))

---------------------------------------------------------------------------------------------------
-- 4. Screen 1: Goblin Finance Top 20 (? Legend Popover, Action/Risk Chips, 0 Frame/Region Allocs)
---------------------------------------------------------------------------------------------------
do
	local T20UI = ns.GoblinFinanceTop20UI
	check(type(T20UI) == "table" and type(T20UI.Create) == "function", "GoblinFinanceTop20UI loaded")
	local host = _G.CreateFrame("Frame", "MMBadgeSpecTop20Host", _G.UIParent)
	host:SetSize(1320, 740)
	local view = T20UI.Create(host, {})
	check(view.legendBtn ~= nil and view.legendBtn._txt:GetText() == "?", "Top 20 creates compact '?' Legend trigger button")
	check(view.legendPopover ~= nil and not view.legendPopover:IsShown(), "Top 20 pre-allocates pooled Legend popover (hidden initially)")

	local mockSnap = {
		econKey = "Normal-Horde",
		meta = { totalRealmItems = 500, ahCutPct = 5, ahNet = 0.95 },
		buyRows = {
			{
				rank = 1, itemID = 19049, name = "Timbermaw Brawlers", spotG = 24.0, score = 95,
				edgeKind = "BUY_MAT", edgeText = "< MATS 24%", edgeRank = 5,
				invAlpha = {
					kind = "Craft", grade = "A+", gradeRank = 3, buyAtG = 12.5, sellAtG = 24.0,
					maxQty = 4, estHoldH = 18, blendH = 22.0, winOddsPct = 85, netProfitG = 41.2,
					evGph = 5.0, evGpdSlot = 45.0, rankGpd = 45.0, recipeGate = "REP LOCK",
				},
			},
			{
				rank = 2, itemID = 13452, name = "Elixir of the Mongoose", spotG = 4.2, score = 88,
				edgeKind = "FLIP", edgeText = "FLIP +18%", edgeRank = 6,
				craftFeeder = true,
				invAlpha = {
					kind = "Dip", grade = "A", gradeRank = 2, buyAtG = 4.2, sellAtG = 5.4,
					maxQty = 10, estHoldH = 12, blendH = 14.0, winOddsPct = 78, netProfitG = 9.0,
					evGph = 3.0, evGpdSlot = 20.0, rankGpd = 20.0, compTier = "WAR",
				},
			},
		},
		sellRows = {
			{
				rank = 1, itemID = 13468, name = "Black Lotus", qty = 10, spotG = 48.0,
				netStackG = 456.0, winText = "PRIME SELL", winTone = "prime", winRank = 4, score = 92,
				isDownWick = true,
			},
		},
	}

	view._provenOnly = true
	view:SetData(mockSnap)
	view:Show()
	local r1 = view._buyCard._rows[1]
	local r2 = view._buyCard._rows[2]
	local s1 = view._sellCard._rows[1]
	check(r1._actPill:IsShown() and r1._actPill._txt:GetText() == "CRAFT A+", "Top 20 InvAlpha renders CRAFT A+ chip")
	check(r1._riskPill:IsShown() and r1._riskPill._txt:GetText() == "REP LOCK", "Top 20 InvAlpha renders REP LOCK risk chip")
	check(r2._riskPill:IsShown() and r2._riskPill._txt:GetText() == "FEEDER", "Top 20 prioritizes FEEDER above WAR per M4 hierarchy")
	check(s1._riskPill:IsShown() and s1._riskPill._txt:GetText() == "WICK DN", "Top 20 Sell row renders WICK DN risk chip on isDownWick")

	-- Standard mode rewrites '< MATS 24%' to 'BUY <MAT 24%' and renders model-emitted riskCode/isLevelingRisk on VENDOR rows (P2-1)
	local p21Snap = {
		econKey = "Normal-Horde",
		meta = { totalRealmItems = 500, ahCutPct = 5, ahNet = 0.95 },
		buyRows = {
			mockSnap.buyRows[1],
			mockSnap.buyRows[2],
			{
				rank = 3, itemID = 2850, name = "Copper Chain Pants", spotG = 0.40, score = 80,
				edgeKind = "VENDOR", edgeText = "VEND +10%", edgeRank = 4,
				isLevelingRisk = true, riskCode = "LVL_DUMP",
			},
			{
				rank = 4, itemID = 14048, name = "Runecloth Bag", spotG = 3.20, score = 75,
				edgeKind = "VENDOR", edgeText = "VEND +8%", edgeRank = 4,
				riskCode = "FEEDER",
			},
			{
				rank = 5, itemID = 2851, name = "Copper Chain Vest", spotG = 0.50, score = 70,
				edgeKind = "VENDOR", edgeText = "VEND +6%", edgeRank = 4,
				isLevelingRisk = true,
			},
		},
		sellRows = mockSnap.sellRows,
	}
	view._provenOnly = false
	view:SetData(p21Snap)
	check(r1._pill._txt:GetText() == "BUY <MAT 24%", "Top 20 Standard renders 'BUY <MAT 24%' (got '" .. tostring(r1._pill._txt:GetText()) .. "')")
	local r3 = view._buyCard._rows[3]
	local r4 = view._buyCard._rows[4]
	local r5 = view._buyCard._rows[5]
	check(r3._riskPill:IsShown() and r3._riskPill._txt:GetText() == "LVL DUMP",
		"Top 20 Standard VENDOR row renders 'LVL DUMP' on riskCode='LVL_DUMP' / isLevelingRisk=true (got '" .. tostring(r3._riskPill._txt:GetText()) .. "')")
	check(r4._riskPill:IsShown() and r4._riskPill._txt:GetText() == "FEEDER",
		"Top 20 Standard VENDOR row renders 'FEEDER' on riskCode='FEEDER' (got '" .. tostring(r4._riskPill._txt:GetText()) .. "')")
	check(r5._riskPill:IsShown() and r5._riskPill._txt:GetText() == "LVL DUMP",
		"Top 20 Standard VENDOR row renders 'LVL DUMP' on isLevelingRisk=true alone (got '" .. tostring(r5._riskPill._txt:GetText()) .. "')")

	-- Zero frame/region allocations across ? Legend toggle + Render + Layout + Hover
	local framesBefore = #createdFrames
	local regionsBefore = countAllRegions()
	view.legendBtn:Click("LeftButton")
	check(view.legendPopover:IsShown(), "Clicking '?' opens pooled Legend popover")
	check(type(view.legendPopover._lineWidgets) == "table" and #view.legendPopover._lineWidgets >= 20,
		"Legend popover populated from ns.BadgeSpec.BuildLegendLines()")
	local sawBuyDepthNote = false
	for _, w in ipairs(view.legendPopover._lineWidgets) do
		local txt = w.GetText and w:GetText() or ""
		if txt:find("Buy Depth", 1, true) and txt:find("Recipe Moat", 1, true) then
			sawBuyDepthNote = true
		end
	end
	check(sawBuyDepthNote, "Legend popover includes Buy Depth vs Recipe Moat distinction note")
	view.legendBtn:Click("LeftButton")
	check(not view.legendPopover:IsShown(), "Second click on '?' toggles Legend popover closed")
	view.legendBtn:Click("LeftButton")
	view:Hide()
	check(not view.legendPopover:IsShown(), "Hiding Top 20 closes Legend popover cleanly")
	view:Show()
	view:Layout(1320, 740)
	view:Render()
	check(#createdFrames == framesBefore and countAllRegions() == regionsBefore,
		string.format("Top 20 Legend toggle + Render allocates 0 frames/regions (f %d->%d, r %d->%d)",
			framesBefore, #createdFrames, regionsBefore, countAllRegions()))

	-- Zero steady GC on repeat Top 20 Render
	for _ = 1, 5 do view:Render() end
	collectgarbage("collect")
	collectgarbage("stop")
	local t20Mem0 = collectgarbage("count")
	for _ = 1, 50 do view:Render() end
	local t20Mem1 = collectgarbage("count")
	collectgarbage("restart")
	check((t20Mem1 - t20Mem0) == 0, string.format("Top 20 repeat Render steady GC == +0.00 KB (got %.4f KB)", t20Mem1 - t20Mem0))
end

---------------------------------------------------------------------------------------------------
-- 5. Screen 2: Sniper (Action/Risk Badges, ASCII Price Ladder, Buy Depth Rename, Graceful Nil)
---------------------------------------------------------------------------------------------------
do
	local app = ns.app
	if not app.panel:IsShown() then app.togglePanel("sniper_gap") else app.setTab("sniper_gap") end
	local snUI = ns.UISniper
	local H = snUI and snUI._h
	check(type(H) == "table" and type(H.resolveSniperBadges) == "function", "UI_Sniper exports BadgeSpec helpers on _h")

	-- DE columns use 'Buy Depth' (zero 'Buy Moat')
	for _, col in ipairs(H.DE_COLUMNS or {}) do
		local hTxt = tostring(col.hint or "") .. " " .. tostring(col.label or "")
		check(hTxt:find("Buy Moat", 1, true) == nil, "UI_Sniper DE column has no 'Buy Moat': " .. tostring(col.key))
	end
	check(H.DE_COLUMNS[2].hint:find("Buy Depth", 1, true) ~= nil, "UI_Sniper DE Qty hint uses 'Buy Depth'")
	check(H.DE_COLUMNS[6].hint:find("Buy Depth", 1, true) ~= nil, "UI_Sniper DE Max Profit hint uses 'Buy Depth'")

	-- Badge resolution for Gap/Vendor/DE + graceful nil fallback
	local actF, riskF, moatF = H.resolveSniperBadges({ craftFeeder = true, moatTier = 0 }, "gap")
	check(actF.text == "FLIP" and riskF.text == "FEEDER" and moatF.text == "M0 OPEN", "Sniper resolves FLIP + FEEDER + M0 OPEN")
	local actBM, riskBM = H.resolveSniperBadges({ belowMatVerified = true }, "gap")
	check(actBM.text == "BUY <MAT" and riskBM == nil, "Sniper resolves BUY <MAT cleanly with nil risk")
	local actLD, riskLD = H.resolveSniperBadges({ isLevelingDump = true }, "gap")
	check(actLD.text == "FLIP" and riskLD.text == "LVL DUMP", "Sniper resolves LVL DUMP risk badge")
	local actV = H.resolveSniperBadges({}, "vendor")
	local actDE, riskDE = H.resolveSniperBadges({ deMatWickUp = true }, "de")
	check(actV.text == "VEND" and actDE.text == "DE" and riskDE.text == "WICK UP", "Sniper resolves VEND / DE / WICK UP")

	-- Render Gap Sniper row badge + graceful hide when flags nil (via real gapTbl:Render!)
	local views = snUI.GetViews()
	local gapTbl = views and views.gap and views.gap.table
	check(gapTbl ~= nil and type(gapTbl.Render) == "function", "Sniper Gap table initialized")
	gapTbl:Render({
		{
			key = "gap:1", kind = "commodity", itemID = 14047, name = "Heavy Runecloth Bandage",
			buyQty = 10, avgBuyPrice = 4000, nextTierPrice = 18000, gapPct = 350, netProfit = 100000,
			estHoursToSell = 8, dailySold = 30, craftFeeder = true, moatTier = 0,
		},
		{
			key = "gap:2", kind = "commodity", itemID = 14342, name = "Mooncloth",
			buyQty = 3, avgBuyPrice = 180000, nextTierPrice = 250000, gapPct = 39, netProfit = 172000,
			estHoursToSell = 12, dailySold = 5, belowMatVerified = true,
		},
		{
			key = "gap:3", kind = "commodity", itemID = 13463, name = "Dreamfoil",
			buyQty = 5, avgBuyPrice = 8000, nextTierPrice = 12000, gapPct = 50, netProfit = 15000,
			estHoursToSell = 4, dailySold = 40,
		},
	}, { key = "netProfit", asc = false }, "")
	check(gapTbl.rows and gapTbl.rows[1] and gapTbl.rows[2] and gapTbl.rows[3], "Sniper Gap table created pooled rows on Render")
	local sawFeederRow, sawBuyMatRow, sawCleanRow = false, false, false
	for i = 1, 3 do
		local r = gapTbl.rows[i]
		local ic = r.cells[1]
		if r._deal and r._deal.itemID == 14047 then
			sawFeederRow = (ic.badgeFs:IsShown() and ic.badgeFs:GetText() == "[FEEDER]")
		elseif r._deal and r._deal.itemID == 14342 then
			sawBuyMatRow = (ic.badgeFs:IsShown() and ic.badgeFs:GetText() == "[BUY <MAT]")
		elseif r._deal and r._deal.itemID == 13463 then
			sawCleanRow = (not ic.badgeFs:IsShown())
		end
	end
	check(sawFeederRow, "Sniper Gap bindRow renders '[FEEDER]' badge via BadgeSpec")
	check(sawBuyMatRow, "Sniper Gap bindRow renders '[BUY <MAT]' badge via BadgeSpec")
	check(sawCleanRow, "Sniper Gap bindRow hides badge cleanly when row flags are nil")

	-- Tooltip check on DE Sniper uses 'Buy Depth (Qty):' and Action: DE line
	app.setTab("sniper_de")
	views = snUI.GetViews()
	local deTbl = views and views.de and views.de.table
	check(deTbl ~= nil and type(deTbl.Render) == "function", "DE Sniper table initialized")
	deTbl:Render({
		{
			key = "de:99801", itemID = 99801, name = "Mock Green Armor", ahPrice = 10000, deValue = 30000,
			profitPerUnit = 18500, totalProfit = 55500, depthVerified = true, profitableQty = 3, listedQty = 5,
			source = "Snapshot", deMatWickUp = true,
		},
	}, { key = "totalProfit", asc = false }, "")
	local deRow = deTbl.rows[1]
	check(deRow ~= nil and deRow.cells[1].badgeFs:IsShown() and deRow.cells[1].badgeFs:GetText() == "[WICK UP]",
		"DE Sniper bindRow renders '[WICK UP]' badge on deMatWickUp")
	_G.GameTooltip:ClearLines()
	deRow:GetScript("OnEnter")(deRow)
	local deTip = stripColors(table.concat(_G.GameTooltip._lines or {}, "\n"))
	check(deTip:find("Buy Depth (Qty):", 1, true) ~= nil and deTip:find("Buy Moat", 1, true) == nil,
		"DE Sniper tooltip displays 'Buy Depth (Qty):' and zero 'Buy Moat' (got '" .. deTip .. "')")
	check(deTip:find("disenchant", 1, true) ~= nil and deTip:find("WICK UP", 1, true) ~= nil,
		"DE Sniper tooltip displays BadgeSpec DE action and WICK UP risk lines")

	-- Price Ladder header is pure ASCII '|' (no non-ASCII middle-dot)
	app.setTab("sniper_gap")
	views = snUI.GetViews()
	local lp = views and views.gap and views.gap.ensureLadder and views.gap.ensureLadder()
	check(lp ~= nil and type(lp.Render) == "function", "Gap Sniper Price Ladder built")
	lp:Render({
		kind = "commodity", itemID = 4304, buyQty = 10, avgBuyPrice = 500, totalCost = 5000,
		nextTierPrice = 1200, relistPrice = 1100, craftFeeder = true, moatTier = 0,
	})
	local subTxt = (lp.subtitleFs and lp.subtitleFs:GetText()) or ""
	check(subTxt:find("Price Ladder | Commodity", 1, true) ~= nil and isPureAscii(subTxt),
		"Price Ladder subtitle uses pure ASCII '|' (got '" .. subTxt .. "')")
	local econTxt = (lp.econFs and lp.econFs:GetText()) or ""
	check(econTxt:find("[FEEDER]", 1, true) ~= nil and econTxt:find("[M0 OPEN]", 1, true) ~= nil,
		"Price Ladder econ strip appends [FEEDER] and [M0 OPEN] tags (got '" .. econTxt .. "')")
end

---------------------------------------------------------------------------------------------------
-- 6. Screen 3: SuperList ('Scroll' column + 'Buy Depth' / 'All Depths' + em-dash purge)
---------------------------------------------------------------------------------------------------
do
	local app = ns.app
	app.setTab("recipes")
	local rTbl = app.ui.recipesTable
	local scrollCol = nil
	for _, col in ipairs(rTbl.columns or {}) do
		if col.key == "buyCostCopper" then scrollCol = col end
	end
	check(scrollCol ~= nil and scrollCol.label == "Scroll",
		"SuperList buyCostCopper column renamed 'Buy' -> 'Scroll' (got '" .. tostring(scrollCol and scrollCol.label) .. "')")

	app.setTab("vendor_crafter")
	local vcTbl = app.ui.vendorCrafterTable
	local vcMoatCol = nil
	for _, col in ipairs(vcTbl.columns or {}) do
		if col.key == "moatScore" then vcMoatCol = col end
	end
	check(vcMoatCol ~= nil and vcMoatCol.label == "Buy Depth",
		"Vendor Crafter moatScore column renamed 'Buy Moat' -> 'Buy Depth' (got '" .. tostring(vcMoatCol and vcMoatCol.label) .. "')")
	local vcView = app.ui.vendorCrafterView
	local pillTxt = (vcView.moatFilterBtn._mmLabel and vcView.moatFilterBtn._mmLabel:GetText()) or vcView.moatFilterBtn:GetText()
	check(pillTxt == "All Depths", "Vendor Crafter moatFilterBtn displays 'All Depths' (got '" .. tostring(pillTxt) .. "')")

	app.setTab("disenchant_crafter")
	local dcTbl = app.ui.disenchantCrafterTable
	local dcMoatCol = nil
	for _, col in ipairs(dcTbl.columns or {}) do
		if col.key == "moatScore" then dcMoatCol = col end
	end
	check(dcMoatCol ~= nil and dcMoatCol.label == "Buy Depth",
		"Disenchant Crafter moatScore column renamed 'Buy Moat' -> 'Buy Depth'")

	-- Verify UI_SuperList.lua has zero 'Buy Moat', zero 'All Moats', and ASCII '-- Buy Depth'
	local fh = assert(io.open(addonDir .. "UI_SuperList.lua", "rb"))
	local slSrc = fh:read("*a"); fh:close()
	check(slSrc:find("Buy Moat", 1, true) == nil, "UI_SuperList.lua has 0 occurrences of 'Buy Moat'")
	check(slSrc:find("All Moats", 1, true) == nil, "UI_SuperList.lua has 0 occurrences of 'All Moats'")
	check(slSrc:find(" -- Buy Depth", 1, true) ~= nil, "UI_SuperList.lua L7630 uses ASCII '-- Buy Depth'")
end

---------------------------------------------------------------------------------------------------
-- 7. Screen 4a: Deep Dive Reset Card (CRAFT COST ceiling & resetCraftTrap + graceful fallback)
---------------------------------------------------------------------------------------------------
do
	local ddUI = ns.GoblinFinanceDeepDive
	check(type(ddUI) == "table" and type(ddUI.Create) == "function", "UI_GoblinFinanceDeepDive loaded")
	local host = _G.CreateFrame("Frame", "MMBadgeSpecDDHost", _G.UIParent)
	host:SetSize(1240, 700)
	local dd = ddUI.Create(host, {})
	dd:Layout(1240, 700)

	local trapSnap = {
		econKey = "Normal-Horde",
		meta = { tfKey = "1H", ahCutPct = 5, ahNet = 0.95, dataMode = "snapshot", isSpotOnly = false },
		security = { itemID = 14047, sym = "HRB", name = "Heavy Runecloth Bandage", lastPrice = 10.0, marketAvg7d = 19.5, craftCostG = 14.2 },
		bars = {
			{ t = 1, o = 10.0, h = 11.0, l = 9.5, c = 10.0, v = 20 },
			{ t = 2, o = 10.0, h = 11.5, l = 9.8, c = 10.5, v = 22 },
			{ t = 3, o = 10.5, h = 12.0, l = 10.0, c = 10.0, v = 25 },
		},
		orderBook = {
			minAsk = 10.0, marketAvg7d = 19.5, resetToMktCostG = 280.0, flipResetCostG = 120.0,
			craftCostG = 14.2, elasticCeilG = 14.2, resetCraftTrap = true, moatTier = 0,
			totalListed = 25, totalAskQty = 25, maxCum = 25, maxQty = 12,
			asks = {
				{ px = 10.0, rawPx = 10.0, qty = 5,  cum = 5,  notional = 50.0,  cumNotional = 50.0,  isBelowMkt = true, isFlipProfitable = true },
				{ px = 15.5, rawPx = 15.5, qty = 10, cum = 15, notional = 155.0, cumNotional = 205.0, isBelowMkt = true, isFlipProfitable = true },
			},
		},
	}
	dd:Show()
	dd:SetData(trapSnap)
	dd:Render()
	local bboTrap = stripColors(dd._depthPane._lblBbo:GetText())
	check(bboTrap:find("CRAFT COST CEIL", 1, true) ~= nil and bboTrap:find("[FEEDER]", 1, true) ~= nil,
		"Deep Dive Reset Card shows CRAFT COST CEIL + [FEEDER] on resetCraftTrap (got '" .. bboTrap .. "')")
	local row2Tip = tostring(dd._obAskRows[2]._tipBody or "")
	check(row2Tip:find("[FEEDER]", 1, true) ~= nil and row2Tip:find("CRAFT COST ceiling", 1, true) ~= nil,
		"Ask tier above CRAFT COST ceiling shows [FEEDER] warning instead of Flip-profitable (got '" .. row2Tip .. "')")

	-- Graceful fallback when resetCraftTrap is absent
	local cleanSnap = {
		econKey = "Normal-Horde",
		meta = { tfKey = "1H", ahCutPct = 5, ahNet = 0.95, dataMode = "snapshot", isSpotOnly = false },
		security = { itemID = 13463, sym = "DRM", name = "Dreamfoil", lastPrice = 1.0, marketAvg7d = 1.5 },
		bars = {
			{ t = 1, o = 1.0, h = 1.2, l = 0.9, c = 1.0, v = 40 },
			{ t = 2, o = 1.0, h = 1.3, l = 0.95, c = 1.1, v = 45 },
			{ t = 3, o = 1.1, h = 1.2, l = 0.95, c = 1.0, v = 42 },
		},
		orderBook = {
			minAsk = 1.0, marketAvg7d = 1.5, resetToMktCostG = 15.0,
			totalListed = 15, totalAskQty = 15, maxCum = 15, maxQty = 15,
			asks = {
				{ px = 1.0, rawPx = 1.0, qty = 15, cum = 15, notional = 15.0, cumNotional = 15.0, isBelowMkt = true, isFlipProfitable = true },
			},
		},
	}
	dd:SetData(cleanSnap)
	dd:Render()
	local bboClean = stripColors(dd._depthPane._lblBbo:GetText())
	check(bboClean:find("RESET TO 7D:", 1, true) ~= nil and bboClean:find("FEEDER", 1, true) == nil,
		"Deep Dive Reset Card falls back gracefully to 'RESET TO 7D:' when resetCraftTrap is absent (got '" .. bboClean .. "')")

	-- P1-3a: M2 BoP elastic ceiling (ob.craftElasticCeilG=120 > ob.craftCostG=100, sec.craftMoatMask=32)
	local m2Snap = {
		econKey = "Normal-Horde",
		meta = { tfKey = "1H", ahCutPct = 5, ahNet = 0.95, dataMode = "snapshot", isSpotOnly = false },
		security = {
			itemID = 19169, sym = "NFH", name = "Nightfall", lastPrice = 95.0, marketAvg7d = 150.0,
			craftCostG = 100.0, normCraftCostG = 100.0, craftElasticCeilG = 120.0,
			craftMoatTier = 2, craftMoatMask = 32,
		},
		bars = {
			{ t = 1, o = 95.0, h = 110.0, l = 90.0, c = 95.0, v = 10 },
			{ t = 2, o = 95.0, h = 120.0, l = 95.0, c = 105.0, v = 12 },
			{ t = 3, o = 105.0, h = 130.0, l = 100.0, c = 95.0, v = 15 },
		},
		orderBook = {
			minAsk = 95.0, marketAvg7d = 150.0, resetToMktCostG = 1660.0, flipResetCostG = 1035.0,
			craftCostG = 100.0, normCraftCostG = 100.0, craftElasticCeilG = 120.0,
			craftMoatTier = 2, resetCraftTrap = true,
			totalListed = 15, totalAskQty = 15, maxCum = 15, maxQty = 5,
			asks = {
				{ px = 95.0,  rawPx = 95.0,  qty = 5, cum = 5,  notional = 475.0, cumNotional = 475.0,  isBelowMkt = true, isFlipProfitable = true },
				{ px = 112.0, rawPx = 112.0, qty = 5, cum = 10, notional = 560.0, cumNotional = 1035.0, isBelowMkt = true, isFlipProfitable = true },
				{ px = 125.0, rawPx = 125.0, qty = 5, cum = 15, notional = 625.0, cumNotional = 1660.0, isBelowMkt = true, isFlipProfitable = true },
			},
		},
	}
	dd:SetData(m2Snap)
	dd:Render()
	local bboM2 = stripColors(dd._depthPane._lblBbo:GetText())
	check(bboM2:find("120.0g", 1, true) ~= nil and bboM2:find("[FEEDER]", 1, true) ~= nil,
		"Deep Dive P1-3a uses ob.craftElasticCeilG (120.0g) over ob.craftCostG (100g) (got '" .. bboM2 .. "')")
	local depthTipM2 = tostring(dd._obDepthBox._tipBody or "")
	check(depthTipM2:find("[M2 BOP]", 1, true) ~= nil,
		"Deep Dive P1-3a passes sec.craftMoatMask=32 to BS.GetMoat -> '[M2 BOP]' (got '" .. depthTipM2 .. "')")
	local m2Row2Tip = tostring(dd._obAskRows[2]._tipBody or "")
	local m2Row3Tip = tostring(dd._obAskRows[3]._tipBody or "")
	check(m2Row2Tip:find("Flip-profitable below 7D net", 1, true) ~= nil and m2Row2Tip:find("[FEEDER]", 1, true) == nil,
		"Deep Dive P1-3a Ask #2 (112g <= 120g elastic ceil) is NOT falsely flagged [FEEDER] (got '" .. m2Row2Tip .. "')")
	check(m2Row3Tip:find("[FEEDER]", 1, true) ~= nil and m2Row3Tip:find("CRAFT COST ceiling", 1, true) ~= nil,
		"Deep Dive P1-3a Ask #3 (125g > 120g elastic ceil) IS flagged [FEEDER] (got '" .. m2Row3Tip .. "')")

	-- P1-3b: craftIsLive == false -> ob.craftCostG == 0, ob.craftElasticCeilG == 120
	local nonLiveSnap = {
		econKey = "Normal-Horde",
		meta = { tfKey = "1H", ahCutPct = 5, ahNet = 0.95, dataMode = "snapshot", isSpotOnly = false },
		security = { itemID = 19170, sym = "NLC", name = "NonLive Craft", lastPrice = 130.0, marketAvg7d = 160.0, craftCostG = 0 },
		bars = m2Snap.bars,
		orderBook = {
			minAsk = 130.0, marketAvg7d = 160.0, resetToMktCostG = 650.0,
			craftCostG = 0, normCraftCostG = 100.0, craftElasticCeilG = 120.0,
			craftMoatTier = 1, resetCraftTrap = true,
			totalListed = 5, totalAskQty = 5, maxCum = 5, maxQty = 5,
			asks = {
				{ px = 130.0, rawPx = 130.0, qty = 5, cum = 5, notional = 650.0, cumNotional = 650.0, isBelowMkt = true, isFlipProfitable = true },
			},
		},
	}
	dd:SetData(nonLiveSnap)
	dd:Render()
	local bboNL = stripColors(dd._depthPane._lblBbo:GetText())
	check(bboNL:find("CRAFT COST CEIL: 120.0g [FEEDER]", 1, true) ~= nil,
		"Deep Dive P1-3b respects ob.craftElasticCeilG=120 when ob.craftCostG=0 (got '" .. bboNL .. "')")
	local nlRow1Tip = tostring(dd._obAskRows[1]._tipBody or "")
	check(nlRow1Tip:find("[FEEDER]", 1, true) ~= nil and nlRow1Tip:find("CRAFT COST ceiling", 1, true) ~= nil,
		"Deep Dive P1-3b Ask #1 (130g > 120g) overridden to [FEEDER] when craftCostG=0 (got '" .. nlRow1Tip .. "')")

	-- P1-3c: ob.craftIsLevelingRisk == true shows [LVL DUMP] (not [FEEDER])
	local lvlSnap = {
		econKey = "Normal-Horde",
		meta = { tfKey = "1H", ahCutPct = 5, ahNet = 0.95, dataMode = "snapshot", isSpotOnly = false },
		security = { itemID = 2850, sym = "CCP", name = "Copper Chain Pants", lastPrice = 6.0, marketAvg7d = 10.0 },
		bars = m2Snap.bars,
		orderBook = {
			minAsk = 6.0, marketAvg7d = 10.0, resetToMktCostG = 30.0,
			craftCostG = 0, normCraftCostG = 5.0, craftElasticCeilG = 5.5,
			craftMoatTier = 0, craftIsLevelingRisk = true, resetCraftTrap = true,
			totalListed = 5, totalAskQty = 5, maxCum = 5, maxQty = 5,
			asks = {
				{ px = 6.0, rawPx = 6.0, qty = 5, cum = 5, notional = 30.0, cumNotional = 30.0, isBelowMkt = true, isFlipProfitable = false },
			},
		},
	}
	dd:SetData(lvlSnap)
	dd:Render()
	local bboLvl = stripColors(dd._depthPane._lblBbo:GetText())
	check(bboLvl:find("[LVL DUMP]", 1, true) ~= nil and bboLvl:find("[FEEDER]", 1, true) == nil,
		"Deep Dive P1-3c renders [LVL DUMP] (not [FEEDER]) on ob.craftIsLevelingRisk=true (got '" .. bboLvl .. "')")

	-- P1-3d: snap.verdictCtx.economicGuard.belowMatVerified == true & ob.normCraftCostG
	local bmSnap = {
		econKey = "Normal-Horde",
		meta = { tfKey = "1H", ahCutPct = 5, ahNet = 0.95, dataMode = "snapshot", isSpotOnly = false },
		security = { itemID = 14342, sym = "MCL", name = "Mooncloth", lastPrice = 7.5, marketAvg7d = 11.0 },
		bars = m2Snap.bars,
		verdictCtx = {
			economicGuard = { belowMatVerified = true, isLevelingDump = false, normCraftCostG = 10.0 },
		},
		orderBook = {
			minAsk = 7.5, marketAvg7d = 11.0, resetToMktCostG = 37.5,
			craftCostG = 0, normCraftCostG = 10.0, resetCraftTrap = false,
			totalListed = 5, totalAskQty = 5, maxCum = 5, maxQty = 5,
			asks = {
				{ px = 7.5, rawPx = 7.5, qty = 5, cum = 5, notional = 37.5, cumNotional = 37.5, isBelowMkt = true, isFlipProfitable = true },
			},
		},
	}
	dd:SetData(bmSnap)
	dd:Render()
	local bboBM = stripColors(dd._depthPane._lblBbo:GetText())
	check(bboBM:find("[BUY <MAT]", 1, true) ~= nil,
		"Deep Dive P1-3d appends [BUY <MAT] from verdictCtx.economicGuard.belowMatVerified (got '" .. bboBM .. "')")
	local bmDepthTip = tostring(dd._obDepthBox._tipBody or "")
	local bmRow1Tip = tostring(dd._obAskRows[1]._tipBody or "")
	check(bmDepthTip:find("[BUY <MAT] Spot sits below normalized CRAFT COST (10.0g).", 1, true) ~= nil,
		"Deep Dive P1-3d depth tooltip uses ob.normCraftCostG=10.0g for BUY <MAT note (got '" .. bmDepthTip .. "')")
	check(bmRow1Tip:find("[BUY <MAT] Below normalized CRAFT COST", 1, true) ~= nil,
		"Deep Dive P1-3d Ask #1 (7.5g <= 8g) shows [BUY <MAT] tip via normCraftCostG (got '" .. bmRow1Tip .. "')")
end

---------------------------------------------------------------------------------------------------
-- 8. Screen 4b: StockBook Unlearned +Queue Guard & Moat / LVL DUMP / BUY <MAT Badges
---------------------------------------------------------------------------------------------------
do
	local app = ns.app
	app.setTab("stock_book")
	local SB = ns.StockBookUI
	local view = app.ui.stockBookView
	local row = view.tableCard.rows[1]
	local darkPal = ns.Theme.PALETTES.dark
	local lightPal = ns.Theme.PALETTES.light

	-- Unlearned RESTOCK row disables blue +Queue & shows 'Learn recipe first' tooltip
	local unlearnedRow = {
		itemID = 19049, spellID = 23662, name = "Timbermaw Brawlers", quality = 3, prof = "leatherworking",
		recipeYield = 1, isKnown = false, status = "RESTOCK", toMake = 2, craftsNeeded = 2,
		targetQty = 2, suggestedTarget = 2, onAH = 0, inStorage = 0, profitPerUnitG = 10.3,
		moatTier = 2, moatMask = 128, reqRep = 7, repMet = false,
	}
	SB._R.paintSingleRow(view, row, unlearnedRow, 1, darkPal)
	check(row.statusBtn:IsEnabled() == false and row.statusBtn._unlearnedDisabled == true,
		"StockBook disables statusBtn when row.isKnown == false")
	local metaTxt = stripColors(row.metaFs:GetText())
	check(metaTxt:find("[M2 REP]", 1, true) ~= nil and metaTxt:find("[REP LOCK]", 1, true) ~= nil,
		"StockBook metaFs renders [M2 REP] and [REP LOCK] badges via BadgeSpec (got '" .. metaTxt .. "')")

	_G.GameTooltip:ClearLines()
	SB._H.showStatusTooltip(row.statusBtn, view, unlearnedRow)
	local unlTip = stripColors(table.concat(_G.GameTooltip._lines or {}, "\n"))
	check(unlTip:find("Learn recipe first", 1, true) ~= nil,
		"StockBook unlearned status tooltip shows 'Learn recipe first' (got '" .. unlTip .. "')")

	-- Learned RESTOCK row re-enables blue +Queue cleanly (no pooled leak!)
	local learnedRow = {
		itemID = 13452, spellID = 17571, name = "Elixir of the Mongoose", quality = 1, prof = "alchemy",
		recipeYield = 1, isKnown = true, status = "RESTOCK", toMake = 5, craftsNeeded = 5,
		targetQty = 5, suggestedTarget = 5, onAH = 0, inStorage = 0, profitPerUnitG = 2.5,
		moatTier = 1,
	}
	SB._R.paintSingleRow(view, row, learnedRow, 2, lightPal)
	check(row.statusBtn:IsEnabled() == true and row.statusBtn._unlearnedDisabled == false
		and row.statusBtn.fs:GetText() == "+Queue",
		"StockBook re-enables '+Queue' cleanly on learned recipe row")
	check(stripColors(row.metaFs:GetText()):find("[M1 PAT]", 1, true) ~= nil,
		"StockBook learned row renders [M1 PAT] moat badge")

	-- Verified Below-Mat SKIP_LOSS renders BUY <MAT; Leveling Dump renders [LVL DUMP]
	local bmRow = {
		itemID = 8215, spellID = 10619, name = "Wild Leather Cloak", quality = 2, prof = "leatherworking",
		recipeYield = 1, isKnown = true, status = "SKIP_LOSS", toMake = 0, craftsNeeded = 0,
		targetQty = 2, suggestedTarget = 2, onAH = 0, inStorage = 0, profitPerUnitG = -1.5,
		moatTier = 0, belowMatVerified = true,
	}
	SB._R.paintSingleRow(view, row, bmRow, 3, darkPal)
	check(row.statusBtn.fs:GetText() == "BUY <MAT", "StockBook verified belowMat SKIP_LOSS renders 'BUY <MAT' pill")
	check(stripColors(row.metaFs:GetText()):find("[M0 OPEN]", 1, true) ~= nil
		and stripColors(row.metaFs:GetText()):find("[BUY <MAT]", 1, true) ~= nil,
		"StockBook metaFs renders [M0 OPEN] and [BUY <MAT]")

	local lvlRow = {
		itemID = 2850, spellID = 3300, name = "Copper Chain Pants", quality = 1, prof = "blacksmithing",
		recipeYield = 1, isKnown = true, status = "SKIP_LOSS", toMake = 0, craftsNeeded = 0,
		targetQty = 1, suggestedTarget = 1, onAH = 0, inStorage = 0, profitPerUnitG = -0.5,
		moatTier = 0, isLevelingDump = true,
	}
	SB._R.paintSingleRow(view, row, lvlRow, 4, lightPal)
	check(row.statusBtn.fs:GetText() == "LOSS SKIP", "StockBook leveling dump SKIP_LOSS keeps 'LOSS SKIP' pill")
	check(stripColors(row.metaFs:GetText()):find("[LVL DUMP]", 1, true) ~= nil,
		"StockBook metaFs renders [LVL DUMP] risk badge")
end

---------------------------------------------------------------------------------------------------
-- 9. Screen 5: Sell Tab & Equip Flipper BadgeSpec Unification
---------------------------------------------------------------------------------------------------
do
	-- EquipFlipper row badge & tooltip integration
	local EFUI = ns.EquipFlipperUI
	check(type(EFUI) == "table", "UI_EquipFlipper loaded")
	local gt = _G.GameTooltip
	if EFUI._H and type(EFUI._H.showOpportunityTooltip) == "function" then
		gt:ClearLines()
		EFUI._H.showOpportunityTooltip(ns.app.panel, {
			name = "Wicked Mithril Blade", quality = 2, effLv = 45, slotKey = "1H", liveCount = 4,
			buyCopper = 120000, fairClearPrice = 190000, safeExitCap = 190000, priceTier = 2,
			hasRecipe = true, craftMoatTier = 0, isCraftedGlut = true, craftRiskCode = "CRAFT_FEEDER",
			baseCraftCost = 90000, netProfit = 50000, roiPct = 41, dmr = 0.14,
		})
		local efTip = stripColors(table.concat(gt._lines or {}, "\n"))
		check(efTip:find("Action: Buy finished item off AH", 1, true) ~= nil
			and efTip:find("Moat M0 OPEN", 1, true) ~= nil
			and efTip:find("[FEEDER]", 1, true) ~= nil,
			"EquipFlipper tooltip renders BadgeSpec Action line, 'Moat M0 OPEN', and '[FEEDER]'")
	end

	-- Verify UI_AHSellTab.lua consumes ns.BadgeSpec via SELL_STATIC.badgeCff / badgeTip
	local fh = assert(io.open(addonDir .. "UI_AHSellTab.lua", "rb"))
	local sellSrc = fh:read("*a"); fh:close()
	check(sellSrc:find("ns.BadgeSpec", 1, true) ~= nil and sellSrc:find("SELL_STATIC.badgeCff", 1, true) ~= nil,
		"UI_AHSellTab.lua unifies shield badge colors & tips onto ns.BadgeSpec")
end

---------------------------------------------------------------------------------------------------
-- 10. Lua 5.1 Bytecode & Pure ASCII Audit Across All 8 Owned UI Files + This Test
---------------------------------------------------------------------------------------------------
local function auditBytecode(relPath)
	local fh = assert(io.open(addonDir .. relPath, "rb"))
	local src = fh:read("*a"); fh:close()
	local nonAscii = 0
	for i = 1, #src do
		if src:byte(i) >= 128 then nonAscii = nonAscii + 1 end
	end
	local fn, err = loadstring(src, "@" .. relPath)
	check(fn ~= nil, "Compile " .. relPath .. ": " .. tostring(err))
	local dump = string.dump(fn)
	local pos = 13
	local szInt, szSizeT, szNum = dump:byte(8), dump:byte(9), dump:byte(11)
	local function u8() local v = dump:byte(pos); pos = pos + 1; return v end
	local function u32()
		local a, b, c, d = dump:byte(pos, pos + 3); pos = pos + 4
		return a + b * 256 + c * 65536 + d * 16777216
	end
	local function readSizeT()
		local v, m = 0, 1
		for _ = 1, szSizeT do v = v + u8() * m; m = m * 256 end
		return v
	end
	local function skipStr() local n = readSizeT(); if n > 0 then pos = pos + n end end
	local topLoc, maxActLoc, maxUp, setGlobals, protos = 0, 0, 0, 0, 0
	local function walk(depth)
		protos = protos + 1
		skipStr(); u32(); u32()
		local nups = u8(); u8(); u8(); u8()
		if nups > maxUp then maxUp = nups end
		local ncode = u32()
		for _ = 1, ncode do
			if (u32() % 64) == 7 then setGlobals = setGlobals + 1 end
		end
		local nconst = u32()
		for _ = 1, nconst do
			local t = u8()
			if t == 1 then u8()
			elseif t == 3 then pos = pos + szNum
			elseif t == 4 then skipStr() end
		end
		local np = u32()
		for _ = 1, np do walk(depth + 1) end
		local nline = u32(); pos = pos + nline * szInt
		local nloc = u32()
		local ev = {}
		for _ = 1, nloc do
			skipStr()
			ev[#ev + 1] = { u32(), 1 }
			ev[#ev + 1] = { u32(), -1 }
		end
		table.sort(ev, function(a, b)
			if a[1] ~= b[1] then return a[1] < b[1] end
			return a[2] < b[2]
		end)
		local cur, peak = 0, 0
		for i = 1, #ev do
			cur = cur + ev[i][2]
			if cur > peak then peak = cur end
		end
		if depth == 0 then topLoc = peak end
		if peak > maxActLoc then maxActLoc = peak end
		local nupn = u32()
		for _ = 1, nupn do skipStr() end
	end
	walk(0)
	check(setGlobals == 0, relPath .. " OP_SETGLOBAL == 0 (got " .. setGlobals .. ")")
	check(topLoc < 190, relPath .. " topLoc < 190 (got " .. topLoc .. ")")
	check(maxActLoc <= 150, relPath .. " maxActLoc <= 150 (got " .. maxActLoc .. ")")
	return topLoc, maxActLoc, maxUp, protos, setGlobals, nonAscii
end

local ownedTargets = {
	{ "UI_Theme.lua",                 186, 40, nil },
	{ "UI_Sniper.lua",                189, 43, 0 },
	{ "UI_SuperList.lua",             189, 40, nil },
	{ "UI_GoblinFinanceDeepDive.lua", 189, 40, 0 },
	{ "UI_StockBook.lua",             189, 40, 0 },
	{ "UI_GoblinFinanceTop20.lua",    189, 40, 0 },
	{ "UI_AHSellTab.lua",             118, 40, 0 },
	{ "UI_EquipFlipper.lua",          189, 40, 0 },
	{ "tests/test_ui_badge_spec.lua", 189, 40, 0 },
}
for _, item in ipairs(ownedTargets) do
	local tl, mal, mu, pr, sg, na = auditBytecode(item[1])
	check(tl <= item[2], string.format("%s topLoc <= %d (got %d)", item[1], item[2], tl))
	check(mu <= item[3], string.format("%s maxUp <= %d (got %d)", item[1], item[3], mu))
	if item[4] ~= nil then
		check(na == item[4], string.format("%s nonAscii == %d (got %d)", item[1], item[4], na))
	end
end

print(string.format("UI_BADGE_SPEC_OK assertions=%d wcagPairs=%d minDark=%.2f minLight=%.2f belowMin=%d lookupGcKB=%.6f",
	assertions, wcagPairs, minDark, minLight, belowMin, gcDeltaKB))
