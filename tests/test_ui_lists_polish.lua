-- UI Lists, Professor, Sniper, DisenchantHelper & AHRefresh Polish Regression Suite (Lua 5.1)
-- Verifies P0 #5, P0 #7 (AHRefresh), P0 #11 (Professor 12-col + pooled scrollbar),
-- P0 #13 & P2 (All Items density, commas, dropdown, Brisk/Warm), P1 (Watchlist polarity,
-- Sniper rails + calm CTAs, DisenchantHelper check glyph + compact spotlight), and micro-UX.

local S = ((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./")
local ns, _, _ = dofile(S .. "host_fixture.lua")
local app = ns.app
local ui = app.ui
local Theme = ns.Theme
local MP = ns.MP
local db = MerchantMasterDB

local assertions = 0
local function check(ok, msg)
	assertions = assertions + 1
	if not ok then
		error("UI_LISTS_POLISH FAIL [" .. assertions .. "]: " .. tostring(msg), 2)
	end
end

local function stripColors(s)
	if type(s) ~= "string" then return "" end
	return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function findPoint(region, wantPoint)
	if not region or type(region.GetNumPoints) ~= "function" then return nil end
	local n = region:GetNumPoints() or 0
	for i = 1, n do
		local p, rel, rp, x, y = region:GetPoint(i)
		if p == wantPoint then
			return p, rel, rp, x or 0, y or 0
		end
	end
	return nil
end

local function getFirstPoint(region)
	if not region or type(region.GetNumPoints) ~= "function" then return nil end
	if (region:GetNumPoints() or 0) < 1 then return nil end
	return region:GetPoint(1)
end

local function findBoundRow(tbl, keyVal)
	local frames = tbl and tbl.scrollBox and tbl.scrollBox._frames or {}
	for _, fr in ipairs(frames) do
		if fr:IsShown() and fr.data and (fr.data.key == keyVal or fr.data.itemID == keyVal) then
			return fr
		end
	end
	return nil
end

Theme.SetMode("dark", true)
app.panel:Show()

-- Helper stub for 24h heatstrip data (used to test P0 #5 on All Items + Watchlist)
local sampleHourly = {}
for h = 0, 23 do
	sampleHourly[h] = 1000 + (h * 45)
end
local sampleHeatStrip = {
	hourly = sampleHourly,
	avgPrice = 1500, medianPrice = 1480, minPrice = 1000, maxPrice = 2035, count = 24,
}
local origHasSnaps = ns.HasSnapshots
local origGetStrip = ns.Pricing and ns.Pricing.GetItemHeatStrip24h
local fakeHeatIDs = { [90001] = true, [90002] = true, [90003] = true, [90004] = true, [99001] = true, [99002] = true, [99003] = true, [99004] = true }

local function enableFakeHeat()
	ns.HasSnapshots = function() return true end
	if ns.Pricing then
		ns.Pricing.GetItemHeatStrip24h = function(id, econ)
			if fakeHeatIDs[id] then return sampleHeatStrip end
			return origGetStrip and origGetStrip(id, econ) or nil
		end
	end
end

local function restoreFakeHeat()
	ns.HasSnapshots = origHasSnaps
	if ns.Pricing then ns.Pricing.GetItemHeatStrip24h = origGetStrip end
end

---------------------------------------------------------------------------------------------------
-- 1. P0 #5 + P0 #13 + P2: All Items & SuperList (UI_SuperList.lua)
---------------------------------------------------------------------------------------------------
do
	enableFakeHeat()
	app.setTab("all_items")
	local view = ui.allItemsView
	local tbl = ui.allItemsTable
	check(view ~= nil and tbl ~= nil, "All Items view and table built")

	-- 1a. Header renames & widened Rating column
	local colByKey = {}
	for _, c in ipairs(tbl.columns or {}) do colByKey[c.key] = c end
	check(colByKey.vendorSell and colByKey.vendorSell.label == "Vendor",
		"All Items vendorSell header renamed to 'Vendor', got " .. tostring(colByKey.vendorSell and colByKey.vendorSell.label))
	check(colByKey.goodScore and (colByKey.goodScore.width or 0) >= 82,
		"All Items Rating column widened >= 82px, got " .. tostring(colByKey.goodScore and colByKey.goodScore.width))

	-- 1b. Profession dropdown replaces 14 tiny visible pills
	check(view.profDropdownBtn ~= nil and view.profDropdownBtn:IsShown(),
		"All Items renders clean visible Profession dropdown button")
	local dropTxt = stripColors((view.profDropdownBtn.GetText and view.profDropdownBtn:GetText()) or "")
	check(dropTxt:find("Profession:", 1, true) ~= nil,
		"Profession dropdown displays 'Profession: ...', got '" .. dropTxt .. "'")
	local visibleLegacyPills = 0
	local frameLegacyPills = 0
	for _, btn in ipairs(view.profOrder or {}) do
		if btn and btn.IsShown and btn:IsShown() then
			visibleLegacyPills = visibleLegacyPills + 1
		end
		if btn and btn.GetObjectType ~= nil then
			frameLegacyPills = frameLegacyPills + 1
		end
	end
	check(visibleLegacyPills == 0, "All 14 legacy profession pills stay hidden (visible=" .. tostring(visibleLegacyPills) .. ")")
	check(frameLegacyPills == 0, "LIST-023: All 14 legacy profession proxies allocate 0 WoW Button frames (frames=" .. tostring(frameLegacyPills) .. ")")
	-- Selecting a profession via profDropdownBtn updates dropdown label
	local origOpenDD = Theme.OpenDropDown
	local function pickProfDropdown(targetKey)
		Theme.OpenDropDown = function(_, _, _, onSelect) onSelect(targetKey) end
		view.profDropdownBtn:Click("LeftButton")
		Theme.OpenDropDown = origOpenDD
	end
	pickProfDropdown("alchemy")
	local dropAlch = stripColors((view.profDropdownBtn.GetText and view.profDropdownBtn:GetText()) or "")
	check(dropAlch:find("Alchemy", 1, true) ~= nil,
		"Selecting Alchemy updates Profession dropdown label, got '" .. dropAlch .. "'")
	pickProfDropdown("all")

	-- 1c. 3px header inset on All Items
	local firstHdr = tbl.headerBtns and tbl.headerBtns[1]
	check(firstHdr and firstHdr.fs, "All Items header button 1 exists")
	local _, _, _, hlx = findPoint(firstHdr.fs, "LEFT")
	local _, _, _, hrx = findPoint(firstHdr.fs, "RIGHT")
	check(hlx == 3 and hrx == -3, "All Items header fs uses 3px inset (got L=" .. tostring(hlx) .. ", R=" .. tostring(hrx) .. ")")

	-- 1d. Inject synthetic All Items rows covering P0 #5, P0 #13 & P2
	local fakeRows = {
		{
			key = "item:90001", itemID = 90001, name = "Alpha Empty Badge", quality = 2, kind = "item",
			unitAH = 25641234, vendorSell = 1500, salesPerDay = 12.4, turnoverPerDay = 25641234, listed = 4,
			demand = { shortBadge = "", score = 0 }, goodScore = 88, goodShort = "High Buyer Vol (Top)",
		},
		{
			key = "item:90002", itemID = 90002, name = "Beta Brisk Badge", quality = 3, kind = "item",
			unitAH = 50000, vendorSell = 500, salesPerDay = 6.4, turnoverPerDay = 320000, listed = 10,
			demand = { shortBadge = "|cffff5533Hot 0.64x|r", ratio = 0.64 }, goodScore = 72, goodShort = "Writ Turn-In",
		},
		{
			key = "item:90003", itemID = 90003, name = "Gamma Warm Badge", quality = 1, kind = "item",
			unitAH = 12000, vendorSell = 200, salesPerDay = 4.5, turnoverPerDay = 54000, listed = 10,
			demand = { shortBadge = "|cffff5533Hot 0.45x|r", ratio = 0.45 }, goodScore = 60, goodShort = "Active Buyers",
		},
		{
			key = "item:90004", itemID = 90004, name = "Delta True Hot", quality = 4, kind = "item",
			unitAH = 100000, vendorSell = 2000, salesPerDay = 12.5, turnoverPerDay = 1250000, listed = 10,
			demand = { shortBadge = "|cffff5533Hot 1.25x|r", ratio = 1.25 }, goodScore = 95, goodShort = "Crate Mat",
		},
	}

	tbl.setRows(fakeRows)
	local r1 = findBoundRow(tbl, "item:90001")
	local r2 = findBoundRow(tbl, "item:90002")
	local r3 = findBoundRow(tbl, "item:90003")
	local r4 = findBoundRow(tbl, "item:90004")
	check(r1 and r2 and r3 and r4, "All Items bound all 4 synthetic test rows")

	-- P0 #5 Row 1: empty badge + heatstrip => text cleared to "" (NO "-"), centered 6px framed strip
	local dCell1 = r1.cellGroup.cellsByKey.demandSort
	check(dCell1 ~= nil, "Row 1 demandSort cell exists")
	check(stripColors(dCell1.fs:GetText()) == "",
		"P0 #5: Empty demand badge with 24h heatstrip clears fs text to '', got '" .. stripColors(dCell1.fs:GetText()) .. "'")
	local hsFrame1 = dCell1.heatStrip and (dCell1.heatStrip.frame or dCell1.heatStrip)
	check(dCell1.heatStrip and hsFrame1:IsShown(), "P0 #5: Row 1 24h heatstrip is shown")
	check(dCell1.heatStrip._height == 6, "P0 #5: Centered empty-badge heatstrip height is 6px, got " .. tostring(dCell1.heatStrip._height))
	local hp1 = getFirstPoint(hsFrame1)
	check(hp1 == "CENTER" or hp1 == "LEFT", "P0 #5: Empty-badge heatstrip is vertically centered, got " .. tostring(hp1))
	local _, _, _, _, hy1 = getFirstPoint(hsFrame1)
	check((hy1 or 0) == 0, "P0 #5: Empty-badge heatstrip centered at y=0, got " .. tostring(hy1))
	check(hsFrame1._mmStripBorder ~= nil and #hsFrame1._mmStripBorder == 4, "P0 #5: Heatstrip 4-edge border frame created")

	-- P0 #5 & P2 Row 2: "Hot 0.64x" -> "Brisk 0.64x", TOP label + BOTTOM 5px strip
	local dCell2 = r2.cellGroup.cellsByKey.demandSort
	local txt2 = stripColors(dCell2.fs:GetText())
	check(txt2 == "Brisk 0.64x", "P2: 'Hot 0.64x' (< 1.0x) normalized to 'Brisk 0.64x', got '" .. txt2 .. "'")
	local hsFrame2 = dCell2.heatStrip and (dCell2.heatStrip.frame or dCell2.heatStrip)
	check(dCell2.heatStrip and hsFrame2:IsShown() and dCell2.heatStrip._height == 5,
		"P0 #5: Badge+heatstrip uses 5px heatstrip, got " .. tostring(dCell2.heatStrip and dCell2.heatStrip._height))
	local hp2 = getFirstPoint(hsFrame2)
	check(hp2 == "BOTTOMLEFT" or hp2 == "BOTTOM", "P0 #5: Badge+heatstrip anchors heatstrip BOTTOM, got " .. tostring(hp2))
	local fp2 = getFirstPoint(dCell2.fs)
	check(fp2 == "TOPLEFT" or fp2 == "TOP", "P0 #5: Badge+heatstrip anchors label TOP, got " .. tostring(fp2))
	check(dCell2._fsOffsetY == 2, "P0 #5: Badge+heatstrip preserves _fsOffsetY == 2")

	-- P2 Row 3 & Row 4: "Hot 0.45x" -> "Warm 0.45x"; "Hot 1.25x" stays "Hot 1.25x"
	local txt3 = stripColors(r3.cellGroup.cellsByKey.demandSort.fs:GetText())
	local txt4 = stripColors(r4.cellGroup.cellsByKey.demandSort.fs:GetText())
	check(txt3 == "Warm 0.45x", "P2: 'Hot 0.45x' normalized to 'Warm 0.45x', got '" .. txt3 .. "'")
	check(txt4 == "Hot 1.25x", "P2: 'Hot 1.25x' (>= 1.0x) stays 'Hot 1.25x', got '" .. txt4 .. "'")

	-- P0 #13 compact rating tags
	check(stripColors(r1.cellGroup.cellsByKey.goodScore.fs:GetText()) == "High Vol",
		"P0 #13: Rating compacts 'High Buyer Vol (Top)' -> 'High Vol', got '" .. stripColors(r1.cellGroup.cellsByKey.goodScore.fs:GetText()) .. "'")
	check(stripColors(r2.cellGroup.cellsByKey.goodScore.fs:GetText()) == "Writ",
		"P0 #13: Rating compacts 'Writ Turn-In' -> 'Writ'")

	-- P0 #13 GOLD/D formatting: commas + omit copper >= 1g
	local goldDCell = r1.cellGroup.cellsByKey.turnoverPerDay
	check(goldDCell ~= nil, "Row 1 GOLD/D cell exists")
	local gdTxt = stripColors(goldDCell.fs:GetText())
	check(gdTxt:find("2,564g", 1, true) ~= nil and gdTxt:find("34c", 1, true) == nil,
		"P0 #13: GOLD/D formats thousands commas and omits copper >= 1g, got '" .. gdTxt .. "'")

	-- P0 #13 3px cell inset on All Items numeric cells
	local _, _, _, clx = findPoint(goldDCell.fs, "LEFT")
	local _, _, _, crx = findPoint(goldDCell.fs, "RIGHT")
	check(clx == 3 and crx == -3, "All Items data cell fs uses 3px inset (got L=" .. tostring(clx) .. ", R=" .. tostring(crx) .. ")")
	restoreFakeHeat()
end

---------------------------------------------------------------------------------------------------
-- 2. P0 #5 + P1: Watchlist (UI_Watchlist.lua)
---------------------------------------------------------------------------------------------------
do
	enableFakeHeat()
	app.setTab("watchlist")
	local wv = ui.watchlistView
	local wt = ui.watchlistTable
	check(wv ~= nil and wt ~= nil, "Watchlist view and table built")
	check(wv.GetScript and wv:GetScript("OnUpdate") == nil,
		"Watchlist has ZERO idle OnUpdate (uses MODIFIER_STATE_CHANGED)")

	-- Header check: Vendor rename (optional column check via SetColumnVisible)
	ns.Watchlist.SetColumnVisible("vendorSell", true)
	local wColByKey = {}
	for _, c in ipairs(wt.columns or {}) do wColByKey[c.key] = c end
	check(wColByKey.vendorSell and wColByKey.vendorSell.label == "Vendor",
		"Watchlist vendorSell column renamed to 'Vendor', got " .. tostring(wColByKey.vendorSell and wColByKey.vendorSell.label))
	ns.Watchlist.ResetColumns()

	local pal = Theme.GetActivePalette()
	local okHex = (pal.hexPositive or "34c759"):lower()
	local badHex = (pal.hexDanger or "ff3b30"):lower()

	wt.setRows({
		{
			key = "recipe:99001", kind = "recipe", spellID = 99001, itemID = 99001, outputItemID = 99001,
			name = "Crafted Rising Output", quality = 3,
			unitAH = 25641234, craftCost = 10000000, profit = 15641234, marginPct = 156,
			trendPct = 18.5, trend7dDelta = 350000, trend24hPct = 9.0, trend24hDelta = 150000,
			salesPerDay = 8.0, demand = { shortBadge = "" },
		},
		{
			key = "recipe:99002", kind = "recipe", spellID = 99002, itemID = 99002, outputItemID = 99002,
			name = "Crafted Falling Output", quality = 2,
			unitAH = 80000, craftCost = 90000, profit = -10000, marginPct = -11,
			trendPct = -16.0, trend7dDelta = -20000, trend24hPct = -7.0, trend24hDelta = -8000,
			salesPerDay = 4.0, demand = { shortBadge = "|cffff5533Hot 0.64x|r", ratio = 0.64 },
		},
		{
			key = "item:99003", kind = "item", itemID = 99003,
			name = "Standalone Dip Deal", quality = 2,
			unitAH = 40000,
			trendPct = -18.0, trend7dDelta = -10000, trend24hPct = -8.0, trend24hDelta = -4000,
			salesPerDay = 12.0, demand = { shortBadge = "|cffff5533Hot 0.45x|r", ratio = 0.45 },
		},
		{
			key = "item:99004", kind = "item", itemID = 99004,
			name = "Standalone Overpriced", quality = 2,
			unitAH = 65000,
			trendPct = 22.0, trend7dDelta = 12000, trend24hPct = 10.0, trend24hDelta = 5000,
			salesPerDay = 6.0, demand = { shortBadge = "|cffff5533Hot 1.15x|r", ratio = 1.15 },
		},
	})

	local wr1 = findBoundRow(wt, "recipe:99001")
	local wr2 = findBoundRow(wt, "recipe:99002")
	local wr3 = findBoundRow(wt, "item:99003")
	local wr4 = findBoundRow(wt, "item:99004")
	check(wr1 and wr2 and wr3 and wr4, "Watchlist bound all 4 synthetic rows")

	-- Watchlist 7D TREND polarity: price UP = green, price DOWN = red across both recipes and items
	local t1 = wr1.cellGroup.cellsByKey.trendPct.fs:GetText() or ""
	local t2 = wr2.cellGroup.cellsByKey.trendPct.fs:GetText() or ""
	local t3 = wr3.cellGroup.cellsByKey.trendPct.fs:GetText() or ""
	local t4 = wr4.cellGroup.cellsByKey.trendPct.fs:GetText() or ""
	check(t1:lower():find("|cff" .. okHex, 1, true) ~= nil,
		"Watchlist crafted recipe +7D trend is GREEN (" .. okHex .. "), got " .. tostring(t1))
	check(t2:lower():find("|cff" .. badHex, 1, true) ~= nil,
		"Watchlist crafted recipe -7D trend is RED (" .. badHex .. "), got " .. tostring(t2))
	check(t3:lower():find("|cff" .. badHex, 1, true) ~= nil,
		"Watchlist standalone item -7D trend (price drop) is RED (" .. badHex .. "), got " .. tostring(t3))
	check(t4:lower():find("|cff" .. okHex, 1, true) ~= nil,
		"Watchlist standalone item +7D trend (price up) is GREEN (" .. okHex .. "), got " .. tostring(t4))

	-- Watchlist default (market + coin icons + 0g00s00c) formats thousands commas and padded silver/copper with icons
	local mp1Raw = wr1.cellGroup.cellsByKey.unitAH.fs:GetText() or ""
	local mp1Fmt = stripColors(mp1Raw)
		:gsub("|TInterface\\MoneyFrame\\UI%-GoldIcon:[^|]+|t", "g")
		:gsub("|TInterface\\MoneyFrame\\UI%-SilverIcon:[^|]+|t", "s")
		:gsub("|TInterface\\MoneyFrame\\UI%-CopperIcon:[^|]+|t", "c")
	check(mp1Raw:find("UI-GoldIcon", 1, true) ~= nil and mp1Fmt:find("2,564g12s34c", 1, true) ~= nil,
		"Watchlist default unitAH renders '2,564g12s34c' with coin icons, got '" .. mp1Raw .. "'")

	-- P0 #5 in Watchlist: empty badge clears fs text "" & centers 6px framed strip; badge splits TOP/BOTTOM
	local wd1 = wr1.cellGroup.cellsByKey.demandSort
	local whs1 = wd1.heatStrip and (wd1.heatStrip.frame or wd1.heatStrip)
	check(stripColors(wd1.fs:GetText()) == "" and wd1.heatStrip and whs1:IsShown() and wd1.heatStrip._height == 6,
		"Watchlist P0 #5: empty demand clears text and renders 6px heatstrip")
	local _, _, _, _, why1 = getFirstPoint(whs1)
	check((why1 or 0) == 0, "Watchlist P0 #5: empty-badge heatstrip vertically centered at y=0")
	local wd2 = wr2.cellGroup.cellsByKey.demandSort
	check(stripColors(wd2.fs:GetText()) == "Brisk 0.64x",
		"Watchlist P2: 'Hot 0.64x' normalized to 'Brisk 0.64x', got '" .. stripColors(wd2.fs:GetText()) .. "'")
	local whs2 = wd2.heatStrip and (wd2.heatStrip.frame or wd2.heatStrip)
	local whp2 = getFirstPoint(whs2)
	local wfp2 = getFirstPoint(wd2.fs)
	check((whp2 == "BOTTOMLEFT" or whp2 == "BOTTOM") and (wfp2 == "TOPLEFT" or wfp2 == "TOP"),
		"Watchlist P0 #5: badge+heatstrip splits TOP label / BOTTOM heatstrip")
	restoreFakeHeat()

	-- Switching Watchlist section override to text + compact omits copper >= 1g and preserves commas
	local rowDataCopy = wr1.data
	Theme.SetCurrencySectionConfig("table_watchlist", { unitStyle = "text", formatMode = "compact" })
	wt.setRows({ rowDataCopy })
	local wr1Text = findBoundRow(wt, "recipe:99001")
	local mp1Compact = stripColors(wr1Text.cellGroup.cellsByKey.unitAH.fs:GetText() or "")
	check(mp1Compact:find("2,564g", 1, true) ~= nil and mp1Compact:find("12s", 1, true) ~= nil and mp1Compact:find("34c", 1, true) == nil,
		"Watchlist text+compact override formats commas and omits copper >= 1g, got '" .. mp1Compact .. "'")
	Theme.ClearCurrencySectionOverride("table_watchlist")
end

---------------------------------------------------------------------------------------------------
-- 3. P0 #11: Professor 1-300 Consolidation, Pooled Rows, Visible Scrollbar, Zero Idle OnUpdate
---------------------------------------------------------------------------------------------------
do
	app.setTab("prof_path")
	local papp = MP and MP.app
	check(papp ~= nil and papp.ui ~= nil, "Professor app & UI built")

	-- 3a. 12 balanced columns with name >= 210px and + Cart at index 12
	check(#MP.PATH_COLS == 12, "P0 #11: MP.PATH_COLS consolidated to 12 columns, got " .. tostring(#MP.PATH_COLS))
	local pColByKey = {}
	for idx, c in ipairs(MP.PATH_COLS) do pColByKey[c.key] = { col = c, idx = idx } end
	check(pColByKey.name and pColByKey.name.col.width >= 210 and pColByKey.name.col.minWidth >= 210,
		"P0 #11: Professor name col width/minWidth >= 210px (got w=" .. tostring(pColByKey.name and pColByKey.name.col.width)
		.. ", min=" .. tostring(pColByKey.name and pColByKey.name.col.minWidth) .. ")")
	check(MP.PATH_COLS[12].key == "action" and MP.PATH_COLS[12].label == "+ Cart",
		"P0 #11: Column 12 is '+ Cart' action column")

	-- 3b. Zero idle OnUpdate on profBody
	local profBody = papp.ui.profBody or papp.ui.body
	if profBody and profBody.GetScript then
		check(profBody:GetScript("OnUpdate") == nil,
			"P0 #11: Professor profBody has ZERO idle OnUpdate")
	end

	-- 3c. Investment/Reuse & 12-col cell rendering
	local tbl = papp.ui.pathTable
	check(tbl ~= nil, "Professor pathTable exists")
	local invRows = {
		{
			stepNum = 1, skillRange = "1 -> 30", name = "Iron Strut",
			sourceLabel = "Trainer", crafts = 22, chanceRange = "100%",
			unlockCost = 0, grossMats = 14300, resale = 0, netCost = 14300,
			unitsMade = 22, unitsKeptForLater = 22, isPureInvestment = true,
			rolledOutCost = 14300, allocatedNetCost = 0, itemID = 4387, spellID = 3930,
			keptForSteps = { { stepNum = 4, name = "Advanced Target Dummy", qty = 22, rolledCost = 14300 } },
		},
		{
			stepNum = 2, skillRange = "195 -> 205", name = "Gyrochronatom",
			sourceLabel = "Known", crafts = 31, chanceRange = "46%->23%",
			unlockCost = 0, grossMats = 10075, resale = 6750, netCost = 3325,
			unitsMade = 31, unitsKeptForLater = 22, isPureInvestment = false,
			rolledOutCost = 7150, allocatedNetCost = -3825, itemID = 4389, spellID = 3932,
			keptForSteps = { { stepNum = 4, name = "Advanced Target Dummy", qty = 22, rolledCost = 7150 } },
			heatBadge = "Hot 0.64x",
		},
		{
			stepNum = 4, skillRange = "205 -> 215", name = "Advanced Target Dummy",
			sourceLabel = "Trainer", crafts = 22, chanceRange = "100%",
			unlockCost = 0, grossMats = 42400, resale = 38200, netCost = 4200,
			reusedInputMats = 42400, fullRecipeMats = 59200, fullRecipeNet = 4200,
			rolledInSteps = { { stepNum = 1, name = "Iron Strut", qty = 22, cost = 14300 } },
			unitsMade = 22, itemID = 4392, spellID = 3953,
		},
	}
	tbl.setRows(invRows)
	local byStep = {}
	tbl.forEachRow(function(rf) if rf.data and rf.data.stepNum then byStep[rf.data.stepNum] = rf end end)
	check(byStep[1] and byStep[2] and byStep[4], "12-col Professor pathTable populated all 3 rows")
	local invSell = stripColors(byStep[1].cellsByKey.sellChannel:GetText())
	local invResale = stripColors(byStep[1].cellsByKey.resale:GetText())
	local invNet = stripColors(byStep[1].cellsByKey.netCost:GetText())
	check(invSell == "-> #4", "Pure investment sellChannel cell shows '-> #4', got '" .. invSell .. "'")
	check(invResale == "-", "Pure investment resale cell shows '-', got '" .. invResale .. "'")
	check(invNet == "—" or invNet == "-", "Pure investment netCost shows dash, got '" .. invNet .. "'")
	local partNet = stripColors(byStep[2].cellsByKey.netCost:GetText())
	check(partNet:find("+", 1, true) ~= nil and partNet:find("Profit", 1, true) ~= nil,
		"Partial reuse netCost shows +Profit, got '" .. partNet .. "'")
	local partDemand = stripColors(byStep[2].cellsByKey.heatBadge:GetText())
	check(partDemand == "Brisk 0.64x", "Professor demand cell normalizes 'Hot 0.64x' -> 'Brisk 0.64x', got '" .. partDemand .. "'")
	local consNet = stripColors(byStep[4].cellsByKey.netCost:GetText())
	check(consNet:find("42s", 1, true) ~= nil and consNet:find("Profit", 1, true) == nil,
		"Losing consumer step shows real rolled-in loss '-42s', got '" .. consNet .. "'")

	-- 3d. Classic fallback pooled rows + visible draggable scrollbar (or ScrollBox thumb check)
	local manyRows = {}
	for i = 1, 45 do
		manyRows[i] = {
			stepNum = i, skillRange = string.format("%d -> %d", i, i + 5),
			name = "Test Recipe #" .. i, sourceLabel = "Trainer",
			crafts = 5, chanceRange = "100%", unlockCost = 0, grossMats = 1000 * i,
			resale = 500 * i, netCost = 500 * i, itemID = 50000 + i, spellID = 60000 + i,
		}
	end
	tbl.setRows(manyRows)
	if (not tbl.scrollBox) and tbl.scrollBar then
		-- Classic fallback branch
		check(tbl.pool ~= nil and #tbl.pool < #manyRows,
			"P0 #11: Professor Classic fallback pools visible rows (pool=" .. tostring(tbl.pool and #tbl.pool) .. " < " .. #manyRows .. ")")
		local st0 = tbl.getScrollState and tbl.getScrollState()
		check(st0 and st0.total == 45 and st0.maxOffset > 0 and st0.offset == 0,
			"P0 #11: Initial scrollbar state has offset=0 and maxOffset>0")
		check(tbl.scrollBar:IsShown(), "P0 #11: Scrollbar is shown when rows exceed viewport")
		tbl.stepScroll(-1)
		local st1 = tbl.getScrollState()
		check(st1.offset > 0, "P0 #11: Wheel/step scroll advances visible row offset (offset=" .. tostring(st1.offset) .. ")")
		tbl.scrollTo(st1.maxOffset)
		local st2 = tbl.getScrollState()
		check(st2.offset == st2.maxOffset, "P0 #11: scrollTo(maxOffset) reaches bottom cleanly")
	else
		-- Modern ScrollBox branch: verify thumb & verify Classic fallback light scrollbar helper directly
		check(tbl.scrollBar ~= nil, "P0 #11: Professor ScrollBox exposes scrollbar")
		check(papp._micro and type(papp._micro.createLightScrollbar) == "function",
			"P0 #11: Professor exports createLightScrollbar fallback helper")
		local mockHolder = CreateFrame("Frame", nil, app.panel)
		mockHolder:SetSize(400, 200)
		local lastRatio = nil
		local sb = papp._micro.createLightScrollbar(mockHolder, function(r) lastRatio = r end)
		sb:Update(0, 20, 45)
		check(sb:IsShown() and sb.thumb and sb.thumb:IsShown(), "P0 #11: Classic fallback scrollbar & thumb visible on overflow")
		sb:Update(0, 45, 20)
		check(not sb:IsShown(), "P0 #11: Classic fallback scrollbar hides cleanly when rows fit")
	end
end

---------------------------------------------------------------------------------------------------
-- 4. P1: Sniper Input Rail Alignment & Calm CTA Hierarchy (UI_Sniper.lua)
---------------------------------------------------------------------------------------------------
do
	app.setTab("sniper_gap")
	local SUI = ns.UISniper
	check(SUI ~= nil and SUI.GetViews, "UISniper loaded with GetViews")
	local views = SUI.GetViews()
	local gv = views and views.gap
	local dv = views and views.de
	check(gv ~= nil and gv.filters ~= nil, "Gap Sniper view & filters built")

	-- 4a. Aligned 4-rail input geometry (Row 1 and Row 2 box X-positions match identically on Rails 1..3)
	local function railBoxX(field)
		local _, _, _, wrapX = getFirstPoint(field.wrap)
		return (wrapX or 0) + (field._railLabelW or 0) + 6
	end
	local r1_1, r2_1 = railBoxX(gv.filters.minGapPct), railBoxX(gv.filters.maxBuyShareDailyPct)
	local r1_2, r2_2 = railBoxX(gv.filters.minRoiPct), railBoxX(gv.filters.minDailySales)
	local r1_3, r2_3 = railBoxX(gv.filters.minProfitGold), railBoxX(gv.filters.minQty)
	check(r1_1 == r2_1, "Sniper Rail 1 inputs aligned identically (" .. r1_1 .. " == " .. r2_1 .. ")")
	check(r1_2 == r2_2, "Sniper Rail 2 inputs aligned identically (" .. r1_2 .. " == " .. r2_2 .. ")")
	check(r1_3 == r2_3, "Sniper Rail 3 inputs aligned identically (" .. r1_3 .. " == " .. r2_3 .. ")")
	check(r1_1 < r1_2 and r1_2 < r1_3, "Sniper rails progress cleanly left-to-right")

	-- 4b. Calm CTA hierarchy: scopeBtn, qualBtn, and passive row Buy buttons are "secondary"
	check(gv.filters.scopeBtn._sniperVariant == "secondary",
		"Sniper Gap scopeBtn calmed to secondary variant, got " .. tostring(gv.filters.scopeBtn._sniperVariant))
	if dv and dv.filters and dv.filters.qualBtn then
		check(dv.filters.qualBtn._sniperVariant == "secondary",
			"Sniper DE qualBtn calmed to secondary variant, got " .. tostring(dv.filters.qualBtn._sniperVariant))
	end
	local fakeDeals = {
		{
			kind = "commodity", itemID = 13464, name = "Golden Sansam", quality = 1,
			buyQty = 20, avgBuyPrice = 10000, nextTierPrice = 18000, relistPrice = 17999,
			gapPct = 80, roiPct = 70, netProfit = 140000, estHoursToSell = 4, dailySold = 120,
		},
		{
			kind = "commodity", itemID = 13465, name = "Mountain Silversage", quality = 1,
			buyQty = 15, avgBuyPrice = 15000, nextTierPrice = 24000, relistPrice = 23999,
			gapPct = 60, roiPct = 52, netProfit = 115000, estHoursToSell = 6, dailySold = 90,
		},
	}
	gv.table:Render(fakeDeals, { col = "netProfit", asc = false }, "None")
	local rowBtn1 = gv.table.rows[1].cells[8].btn
	local rowBtn2 = gv.table.rows[2].cells[8].btn
	check(rowBtn1._sniperVariant == "secondary" and rowBtn2._sniperVariant == "secondary",
		"Passive Sniper row Buy buttons calmed to secondary (got " .. tostring(rowBtn1._sniperVariant) .. ", " .. tostring(rowBtn2._sniperVariant) .. ")")
	check(gv.scanBtn._sniperVariant == "primary", "Primary Start Gap Scan CTA stays primary")
end

---------------------------------------------------------------------------------------------------
-- 5. P1: DisenchantHelper Check Glyph, Compact Empty Spotlight & Combat-Safe Micro-UX
---------------------------------------------------------------------------------------------------
do
	local DH = ns.DisenchantHelper
	check(DH ~= nil, "DisenchantHelper loaded")
	DH.Show()
	local st = DH.GetState()
	local f = st.frame
	check(f ~= nil, "DisenchantHelper frame created")
	check(f:GetWidth() == 496 and f:GetHeight() == 584, "DisenchantHelper window stays 496x584")

	-- Empty spotlight height must be compacted to 78px (no 150px empty void)
	DH.SelectNone()
	check(f.spotCard:GetHeight() == 78,
		"DisenchantHelper empty spotlight compacted to 78px, got " .. tostring(f.spotCard:GetHeight()))
	local _, brRel, brPoint, _, brY = findPoint(f.spotCard, "BOTTOMRIGHT")
	check(brRel == f.footer and brPoint == "TOPRIGHT" and brY >= 8,
		"DisenchantHelper spotCard remains anchored cleanly above footer")

	-- Active spotlight & check glyph check (never "X")
	local row1 = f.rows and f.rows[1]
	check(row1 and row1.checkMark:GetText() ~= "X" and row1.checkTex ~= nil,
		"DisenchantHelper row uses clean checkTex (never inverted 'X' glyph)")
	if (st.itemCount or 0) > 0 then
		DH.SelectAll()
		check(f.spotCard:GetHeight() == 144,
			"DisenchantHelper active spotlight expands to 144px, got " .. tostring(f.spotCard:GetHeight()))
		check(row1.checkMark:GetText() ~= "X" and row1.checkTex:IsShown(),
			"DisenchantHelper selected row shows clean check texture and never 'X'")
		DH.SelectNone()
		check(not row1.checkTex:IsShown() and row1.checkMark:GetText() == "",
			"DisenchantHelper unselected row hides check glyph")
	end

	-- Combat-safe tactile press on SecureActionButtonTemplate deBtn shifts ONLY label, never deBtn itself
	local origCombat = _G.InCombatLockdown
	_G.InCombatLockdown = function() return false end
	-- Disabled button must not depress
	local _, _, _, _, btnY0 = getFirstPoint(f.deBtn)
	local _, _, _, _, lblY0 = getFirstPoint(f.deBtn.label)
	f.deBtn:GetScript("OnMouseDown")(f.deBtn)
	local _, _, _, _, lblYDis = getFirstPoint(f.deBtn.label)
	check(lblYDis == (lblY0 or 0), "Disabled deBtn does not depress on click")
	f.deBtn:GetScript("OnMouseUp")(f.deBtn)

	-- Enabled deBtn depresses ONLY child label by -1px (never moves protected SecureActionButtonTemplate frame)
	if f.deBtn.SetEnabled then f.deBtn:SetEnabled(true) end
	f.deBtn:GetScript("OnMouseDown")(f.deBtn)
	local _, _, _, _, btnY1 = getFirstPoint(f.deBtn)
	local _, _, _, _, lblY1 = getFirstPoint(f.deBtn.label)
	check(btnY1 == btnY0, "Protected deBtn frame never shifts on press")
	check(lblY1 == (lblY0 or 0) - 1, "deBtn child label shifts -1px on tactile press (got " .. tostring(lblY1) .. ")")
	f.deBtn:GetScript("OnMouseUp")(f.deBtn)
	local _, _, _, _, lblY2 = getFirstPoint(f.deBtn.label)
	check(lblY2 == (lblY0 or 0), "deBtn child label restores on OnMouseUp")

	-- During InCombatLockdown() == true, press shift must be blocked safely
	_G.InCombatLockdown = function() return true end
	f.deBtn:GetScript("OnMouseDown")(f.deBtn)
	local _, _, _, _, lblYCombat = getFirstPoint(f.deBtn.label)
	check(lblYCombat == (lblY0 or 0), "Combat lockdown blocks tactile anchor shift on deBtn")
	f.deBtn:GetScript("OnMouseUp")(f.deBtn)
	_G.InCombatLockdown = origCombat
	DH.Hide()
end

---------------------------------------------------------------------------------------------------
-- 6. P0 #7: AHRefresh Width Stability, Snapshot Guard, statusSyncFs Anchor & NineApple Pill
---------------------------------------------------------------------------------------------------
do
	local origTime = _G.time
	local nowTs = 1795400000
	_G.time = function() return nowTs end

	local refresh = ui.winChrome and ui.winChrome.ahRefresh
	check(refresh ~= nil and refresh.button ~= nil, "AHRefresh controller & button exist")

	-- 6a. No scan, no snapshot -> stable 78px "Scan AH" pill, statusSyncFs anchored to button LEFT -8, capsule widened
	db.ahPrices = {}
	ns.snapshotRaw = {}
	ns.snapshotParsed = {}
	db.lastRefreshAt = nil
	app.refresh()
	check(refresh.button:GetWidth() == 78,
		"P0 #7: Never-scanned AHRefresh button has stable 78px width, got " .. tostring(refresh.button:GetWidth()))
	local _, rRel, rPt, rx = findPoint(ui.statusSyncFs, "RIGHT")
	check(rRel == ui.statusCapsule and rPt == "RIGHT" and rx == -(78 + 13)
		and ui.statusSyncFs._rightAnchorBtn == refresh.button and ui.statusSyncFs._rightGap == -8,
		"P0 #7: statusSyncFs RIGHT maintains 8px clearance left of 78px ahRefresh.button (got relCaps="
		.. tostring(rRel == ui.statusCapsule) .. ", pt=" .. tostring(rPt) .. ", x=" .. tostring(rx) .. ")")
	check(ui.statusCapsule:GetWidth() >= 250,
		"P0 #7: statusCapsule widens cleanly to fit 'Scan AH' without clipping statusSyncFs (w=" .. tostring(ui.statusCapsule:GetWidth()) .. ")")

	-- 6b. Snapshot loaded (Blizz 12m, curStamp still nil) -> collapses to 24px icon button (no "Scan AH" overlap!)
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS(
		"META",
		"Normal-Horde",
		string.format([[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=3661,heatmapCount=1240}]], nowTs - 720)
	)
	app.refresh()
	check(refresh.state and refresh.state.isSnapshot == true and refresh.button:GetWidth() == 24,
		"P0 #7: Snapshot state ('Blizz 12m') keeps AHRefresh compact at 24px (got " .. tostring(refresh.button:GetWidth()) .. ")")

	-- 6c. NineApple("pill") hover surface + tactile 1px icon press
	check(refresh.button._mmFreshnessPlate ~= nil and refresh.button._mmFreshnessPlate.kind == "pill",
		"P0 #7: AHRefresh uses NineApple('pill') hover surface")
	local _, _, _, _, icY0 = getFirstPoint(refresh.icon)
	refresh.button:GetScript("OnMouseDown")(refresh.button)
	local _, _, _, _, icY1 = getFirstPoint(refresh.icon)
	check(icY1 == (icY0 or 0) - 1, "AHRefresh icon shifts -1px on press")
	refresh.button:GetScript("OnMouseUp")(refresh.button)
	local _, _, _, _, icY2 = getFirstPoint(refresh.icon)
	check(icY2 == (icY0 or 0), "AHRefresh icon restores on release")

	-- 6d. Hiding panel clears AHRefresh button OnUpdate cleanly
	app.panel:Hide()
	check(refresh.button:GetScript("OnUpdate") == nil, "AHRefresh button has nil OnUpdate when panel hidden")
	app.panel:Show()

	-- 6e. Scanning state keeps NineApple halo at 0.16 (never 1.0 opaque) with visible spinning icon
	do
		local plate = refresh.button._mmFreshnessPlate
		local origPlateSetAlpha = plate.SetAlpha
		local plateAlphas = {}
		local maxPlateAlpha = 0
		plate.SetAlpha = function(self, a)
			plateAlphas[#plateAlphas + 1] = a
			if a > maxPlateAlpha then maxPlateAlpha = a end
			return origPlateSetAlpha(self, a)
		end
		local origIsScanning = MerchantMasterAPI.IsScanning
		local origGetScanStatus = MerchantMasterAPI.GetScanStatus
		MerchantMasterAPI.IsScanning = function() return true end
		MerchantMasterAPI.GetScanStatus = function() return "Scanning page 1" end
		refresh:Update()
		local onUpd = refresh.button:GetScript("OnUpdate")
		check(type(onUpd) == "function", "AHRefresh OnUpdate active while scanning")
		for _ = 1, 3 do onUpd(refresh.button, 0.05) end
		check(refresh.scanning == true, "AHRefresh entered scanning state")
		check(maxPlateAlpha <= 0.16 + 1e-6 and maxPlateAlpha < 1.0,
			"AHRefresh scanning plate alpha never reaches 1.0 opaque (max=" .. tostring(maxPlateAlpha) .. ")")
		check(#plateAlphas > 0 and math.abs((plate._mmFadeAlpha or -1) - 0.16) < 1e-4,
			"AHRefresh scanning plate alpha settles at 0.16, got " .. tostring(plate._mmFadeAlpha))
		check(refresh.icon:IsShown() and refresh.icon._vertexColor and refresh.icon._vertexColor[4] == 1,
			"AHRefresh icon stays visible at alpha 1 while scanning")
		check(type(refresh.icon._rotation) == "number" and refresh.icon._rotation ~= 0,
			"AHRefresh icon rotates cleanly while scanning")
		MerchantMasterAPI.IsScanning = origIsScanning
		MerchantMasterAPI.GetScanStatus = origGetScanStatus
		plate.SetAlpha = origPlateSetAlpha
		refresh:Update()
	end

	_G.time = origTime
end

---------------------------------------------------------------------------------------------------
-- 7. Cross-Panel Micro-UX Runtime Exercise (OnMouseDown/Up/Enter/Leave on all 6 panels)
---------------------------------------------------------------------------------------------------
do
	local function exerciseButton(btn, label)
		check(btn ~= nil, "Micro-UX target exists: " .. label)
		local md = btn.GetScript and btn:GetScript("OnMouseDown")
		local mu = btn.GetScript and btn:GetScript("OnMouseUp")
		local en = btn.GetScript and btn:GetScript("OnEnter")
		local lv = btn.GetScript and btn:GetScript("OnLeave")
		if en then en(btn) end
		if md then md(btn) end
		if mu then mu(btn) end
		if lv then lv(btn) end
		check(btn._mmPressed ~= true, "Micro-UX button released cleanly: " .. label)
	end

	-- UI_SuperList (All Items header + dropdown)
	app.setTab("all_items")
	exerciseButton(ui.allItemsView.profDropdownBtn, "AllItems profDropdownBtn")
	exerciseButton(ui.allItemsTable.headerBtns[1], "AllItems headerBtn[1]")

	-- UI_Watchlist (Watchlist header)
	app.setTab("watchlist")
	exerciseButton(ui.watchlistTable.headerBtns[1], "Watchlist headerBtn[1]")

	-- UI_Professor (path header CTA + header sort button)
	app.setTab("prof_path")
	exerciseButton(MP.app.ui.pathAddCartBtn, "Professor pathAddCartBtn")
	if MP.app.ui.pathTable and MP.app.ui.pathTable.headerBtns and MP.app.ui.pathTable.headerBtns[1] then
		exerciseButton(MP.app.ui.pathTable.headerBtns[1], "Professor pathTable headerBtn[1]")
	end

	-- UI_Sniper (scanBtn + scopeBtn + table header)
	app.setTab("sniper_gap")
	local gv = ns.UISniper.GetViews().gap
	exerciseButton(gv.scanBtn, "Sniper scanBtn")
	exerciseButton(gv.filters.scopeBtn, "Sniper scopeBtn")
	exerciseButton(gv.table.headers[1], "Sniper table header[1]")

	-- UI_AHRefresh (hover/press cycle)
	exerciseButton(ui.winChrome.ahRefresh.button, "AHRefresh button")
end

print(string.format("PASS: test_ui_lists_polish (%d assertions, 0 failures)", assertions))
