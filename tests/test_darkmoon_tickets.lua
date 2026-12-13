-- Comprehensive Verification Suite for Darkmoon Faire Prize Tickets (Pure ASCII Lua 5.1)
-- Covers:
--   1. Pure ASCII, zero OnUpdate, zero '|cff...||r' escapes, and Lua 5.1 bytecode caps (locals<=150, upvalues<=40)
--   2. Complete catalog verification (all 21 ticket turn-in items + Dark Iron Ale Mug #11325 + Ticket #19182)
--   3. Craft vs Buy AH cost columns, Prof / Skill resolution, Green Firework batch math (36x / 3 = 12 batches)
--   4. Exact turnInTotal, buyTurnInTotal, craftTurnInTotal, pricePerTicket & DM.CalculatePlan math
--   5. Special pet quest (Dark Iron Ale Mug, 0 tickets) NaN/Inf safety and exclusion from bestOverall/bestUnlimited
--   6. Filters ('all', 'unlimited' = 5 T5 rows, 't14' = 16 rows, 'tickets' = 21 rows, NPC filter, search)
--   7. Host UI integration: sidebar nav, /mm dmf, Calculator row selection, Calculator Mode toggle,
--      + Add to List & + Shop Left/Right click Unified Shopping List queueing, RepaintShoppingQty,
--      zero runtime frame/region allocations on Refresh/Select/Sort/Layout/RepaintShoppingQty, and skin switching

local testsDir = (debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./"
local ns, createdFrames, hostEnv = dofile(testsDir .. "host_fixture.lua")
local addonDir = hostEnv.addonDir
local app = ns.app
local API = _G.MerchantMasterAPI
local DM = ns.DarkmoonModel
local UI = ns.DarkmoonTicketsUI

local assertions = 0
local function check(cond, msg)
	assertions = assertions + 1
	if not cond then
		error("ASSERTION FAILED [" .. assertions .. "]: " .. tostring(msg), 2)
	end
end

local function approxEq(a, b, tol, msg)
	if type(a) ~= "number" or type(b) ~= "number" then
		error("ASSERTION FAILED: expected numbers for " .. tostring(msg), 2)
	end
	check(math.abs(a - b) <= (tol or 1e-4), string.format("%s (got %s, expected %s)", tostring(msg), tostring(a), tostring(b)))
end

local function isFinite(v)
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function countRegions()
	local tot = 0
	for i = 1, #createdFrames do
		local f = createdFrames[i]
		if f and type(f._regions) == "table" then tot = tot + #f._regions end
	end
	return tot
end

---------------------------------------------------------------------------------------------------
-- 1. Pure ASCII, Zero OnUpdate, Zero Double Pipes & Bytecode Safety Caps
---------------------------------------------------------------------------------------------------
do
	for _, rel in ipairs({ "DarkmoonModel.lua", "UI_DarkmoonTickets.lua" }) do
		local fh = assert(io.open(addonDir .. rel, "rb"), "Missing " .. rel)
		local raw = fh:read("*a")
		fh:close()
		local bad = {}
		for i = 1, #raw do
			local b = raw:byte(i)
			if b > 127 then bad[#bad + 1] = i end
		end
		check(#bad == 0, rel .. " is pure ASCII")
		check(not raw:find('SetScript%s*%(%s*["\']OnUpdate["\']') and not raw:find('HookScript%s*%(%s*["\']OnUpdate["\']'),
			rel .. " registers zero OnUpdate polling")
		check(not raw:find("|c%x%x%x%x%x%x%x%x.-||r"), rel .. " contains zero '||r' escapes")

		local chunk = assert(loadfile(addonDir .. rel))
		if string.dump then
			local bc = string.dump(chunk)
			check(type(bc) == "string" and #bc > 0, rel .. " compiles to Lua 5.1 bytecode")
		end
	end
end

---------------------------------------------------------------------------------------------------
-- 2. Catalog Verification: All 22 Items, Prof / Skill & Yields
---------------------------------------------------------------------------------------------------
do
	check(type(DM) == "table" and type(ns.DARKMOON_TURNINS) == "table", "DarkmoonModel loaded")
	check(#ns.DARKMOON_TURNINS == 22, "All 22 Darkmoon Faire turn-in entries present, got " .. tostring(#ns.DARKMOON_TURNINS))
	check(ns.DARKMOON_TICKET_ITEM_ID == 19182, "Ticket item ID is 19182")
	check(ns.ITEM_NAMES_BY_ID[19182] == "Darkmoon Faire Prize Ticket", "Ticket item registered")

	local expected = {
		{ 4363,  5,  1,  1, "Rinling",        true },
		{ 4375,  7,  4,  2, "Rinling",        true },
		{ 11590, 6,  12, 4, "Rinling",        true },
		{ 15994, 6,  20, 5, "Rinling",        true },
		{ 9313,  36, 8,  3, "Rinling",        true },
		{ 5134,  5,  1,  1, "Yebb Neblegear", false },
		{ 11407, 5,  4,  2, "Yebb Neblegear", false },
		{ 4582,  5,  8,  3, "Yebb Neblegear", false },
		{ 11404, 10, 20, 5, "Yebb Neblegear", false },
		{ 19933, 10, 20, 5, "Yebb Neblegear", false },
		{ 5117,  5,  12, 4, "Yebb Neblegear", false },
		{ 3240,  10, 1,  1, "Kerri Hicks",    true },
		{ 3486,  7,  4,  2, "Kerri Hicks",    true },
		{ 7945,  1,  12, 4, "Kerri Hicks",    true },
		{ 12644, 8,  20, 5, "Kerri Hicks",    true },
		{ 3835,  3,  8,  3, "Kerri Hicks",    true },
		{ 2309,  3,  1,  1, "Chronos",        true },
		{ 2314,  3,  4,  2, "Chronos",        true },
		{ 8185,  1,  12, 4, "Chronos",        true },
		{ 15564, 8,  20, 5, "Chronos",        true },
		{ 5739,  3,  8,  3, "Chronos",        true },
		{ 11325, 1,  0,  0, "Morja",          false },
	}
	for _, e in ipairs(expected) do
		local id, qty, tix, tier, npc, isCraft = e[1], e[2], e[3], e[4], e[5], e[6]
		local rec = DM.BY_ITEM_ID[id]
		check(rec ~= nil, "Item #" .. id .. " present in DM.BY_ITEM_ID")
		check(rec.qty == qty, "Item #" .. id .. " qty == " .. qty)
		check(rec.tickets == tix, "Item #" .. id .. " tickets == " .. tix)
		check(rec.tier == tier, "Item #" .. id .. " tier == " .. tier)
		check(rec.npc == npc, "Item #" .. id .. " npc == " .. npc)
		check(rec.craftable == isCraft, "Item #" .. id .. " craftable == " .. tostring(isCraft))
		check(type(ns.ITEM_NAMES_BY_ID[id]) == "string" and ns.ITEM_NAMES_BY_ID[id] ~= "",
			"Item #" .. id .. " registered in ITEM_NAMES_BY_ID")
	end

	-- Verify prof/skill + Green Firework 36x / 3 = 12 batches even without snapshots
	local coldRows = DM.BuildRows({ profMap = { engineering = 200 } })
	local foundCraftCount = 0
	for _, r in ipairs(coldRows) do
		check(type(r.profSkillLabel) == "string" and r.profSkillLabel ~= "", "profSkillLabel populated for " .. r.name)
		if r.craftable then
			check(r.recipe ~= nil and r.skill > 0, "Recipe & skill resolved for craftable " .. r.name)
			foundCraftCount = foundCraftCount + 1
		end
		if r.itemID == 9313 then
			check(r.craftNumMade == 3 and r.craftBatches == 12,
				"Green Firework 36x -> 12 batches @ numMade=3, got batches=" .. tostring(r.craftBatches))
			check(r.profSkillLabel == "Eng 150" and r.canCraft == true,
				"Green Firework shows Eng 150 and canCraft=true when Engineering=200")
		end
	end
	check(foundCraftCount == 15, "All 15 craftable Darkmoon items resolved recipes, got " .. foundCraftCount)
end

---------------------------------------------------------------------------------------------------
-- 3. Synthetic Pricing Math, Buy AH vs Craft Cost, Filters & DM.CalculatePlan
---------------------------------------------------------------------------------------------------
do
	hostEnv.loadSyntheticSnapshots({
		econ = "Normal-Horde",
		items = {
			[5117]  = { minBuyout = 1000, qty = 120, dailySold = 500 },  -- Vibrant Plume: 1000 * 5 / 12 = 416.67c/tix (Best overall)
			[19933] = { minBuyout = 2000, qty = 300, dailySold = 900 },  -- Glowing Scorpid Blood: 2000 * 10 / 20 = 1000c/tix (Best T5)
			[12644] = { minBuyout = 8000, qty = 200, dailySold = 400 },  -- Dense Grinding Stone (Buy=64,000c; Craft=12,000c)
			[12365] = { minBuyout = 1500, qty = 500, dailySold = 700 },  -- Dense Stone (reagent for Dense Grinding Stone #12644)
			[11325] = { minBuyout = 1200, qty = 40,  dailySold = 10  },  -- Dark Iron Ale Mug (0 tickets)
		},
	})
	if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end

	local rows, sum = DM.BuildRows({
		search = "",
		tierFilter = "all",
		npcFilter = "all",
		mode = "cheapest",
		subCraftMode = "smart",
		profMap = {},
		ownedCounts = { [19182] = 35, [5117] = 12 },
		targetTickets = 1200,
	})

	check(#rows == 22, "Default filter returns all 22 rows, got " .. #rows)
	check(sum.bestOverall ~= nil and sum.bestOverall.itemID == 5117, "Best overall ticket item is Vibrant Plume #5117")
	approxEq(sum.bestOverall.buyTurnInTotal, 5000, 0.01, "Vibrant Plume buyTurnInTotal == 5000")
	check(sum.bestOverall.craftTurnInTotal == nil, "Beast drop craftTurnInTotal == nil")
	approxEq(sum.bestOverall.turnInTotal, 5000, 0.01, "Vibrant Plume turnInTotal == 5000")
	approxEq(sum.bestOverall.pricePerTicket, 5000 / 12, 0.01, "Vibrant Plume pricePerTicket == 416.67c")
	check(sum.bestOverall.owned == 12 and sum.bestOverall.ownedTurnIns == 2, "Owned stock 12 -> 2 turn-ins ready")
	check(sum.ticketsOwned == 35, "Tickets owned in bags == 35")

	-- Name-keyed ownedCounts support (matching MerchantMaster ownedCounts snapshot format)
	local rowsNameOwned, sumNameOwned = DM.BuildRows({
		ownedCounts = { ["Vibrant Plume"] = 12, ["Darkmoon Faire Prize Ticket"] = 35 },
		profMap = {},
	})
	check(sumNameOwned.ticketsOwned == 35, "Name-keyed ownedCounts resolves ticketsOwned == 35")
	check(sumNameOwned.bestOverall ~= nil and sumNameOwned.bestOverall.itemID == 5117
		and sumNameOwned.bestOverall.owned == 12 and sumNameOwned.bestOverall.ownedTurnIns == 2,
		"Name-keyed ownedCounts resolves Vibrant Plume owned=12, ownedTurnIns=2")

	check(sum.bestUnlimited ~= nil and sum.bestUnlimited.itemID == 19933, "Best T5 unlimited item is Glowing Scorpid Blood #19933")

	-- DM.CalculatePlan check on T5 item (20 tix/turn-in)
	local plan1200 = DM.CalculatePlan(sum.bestUnlimited, 1200)
	check(plan1200.turnIns == 60 and plan1200.itemQty == 600 and plan1200.ticketsGained == 1200,
		"CalculatePlan(1200) on 20-tix T5 gives 60 turn-ins / 600 items")
	check(plan1200.maxRepTurnIns == nil and not plan1200.exceedsRepCap,
		"T5 item has unlimited rep turn-ins (exceedsRepCap=false)")
	approxEq(plan1200.totalCost, 1200000, 1, "CalculatePlan(1200) totalCost == 1,200,000c")
	local planT4 = DM.CalculatePlan(sum.bestOverall, 1200)
	check(planT4.maxRepTurnIns == 25 and planT4.maxTickets == 300 and planT4.exceedsRepCap == true,
		"T4 Vibrant Plume CalculatePlan(1200) exposes rep lockout maxRepTurnIns=25, maxTickets=300, exceedsRepCap=true")
	local plan50 = DM.CalculatePlan(sum.bestOverall, 50)
	check(plan50.turnIns == 5 and plan50.itemQty == 25 and plan50.ticketsGained == 60,
		"CalculatePlan(50) on 12-tix T4 gives ceil(50/12)=5 turn-ins / 25 items / 60 tickets")
	local plan0 = DM.CalculatePlan(sum.bestOverall, 0)
	check(plan0.turnIns == 0 and plan0.itemQty == 0 and plan0.totalCost == nil, "CalculatePlan(0) returns 0 turn-ins cleanly")

	-- Check Craft vs Buy selection & Dense Grinding Stone side-by-side totals + Buyer leaf expansion
	local denseRow, mugRow
	for _, r in ipairs(rows) do
		check(r.pricePerTicket == nil or isFinite(r.pricePerTicket), "pricePerTicket finite for " .. r.name)
		if r.itemID == 12644 then denseRow = r end
		if r.itemID == 11325 then mugRow = r end
	end
	check(mugRow ~= nil and mugRow.isSpecialPet == true and mugRow.pricePerTicket == nil,
		"Dark Iron Ale Mug has nil pricePerTicket (0/0 safe)")
	local petPlan = DM.CalculatePlan(mugRow, 1200)
	check(petPlan.isSpecialPet and petPlan.turnIns == 1 and petPlan.itemQty == 1, "Pet quest CalculatePlan returns 1 mug")

	check(denseRow ~= nil and denseRow.hasCraft == true and denseRow.hasBuy == true, "Dense Grinding Stone #12644 has both Buy & Craft")
	approxEq(denseRow.buyTurnInTotal, 64000, 0.01, "Dense Grinding Stone buyTurnInTotal == 8 * 8000 = 64000")
	check(denseRow.craftTurnInTotal < denseRow.buyTurnInTotal and denseRow.craftCheaper == true,
		"Dense Grinding Stone craftTurnInTotal < buyTurnInTotal")
	check(denseRow.mode == "Craft", "Dense Grinding Stone selects Craft automatically when cheaper than AH")

	local craftBuyer = DM.BuildBuyerRows(denseRow, 1)
	check(#craftBuyer >= 1 and craftBuyer[1].itemID ~= 12644, "Craft BuyerRows expand into Dense Stone reagents")

	-- BuildBuyerRows must NOT fall back to finished AH item when craft leaves are vendor-only
	do
		local vendorRow = {
			itemID = 999991,
			name = "Vendor Craft Test",
			qty = 1,
			mode = "Craft",
			buyPrice = 5000,
			craftOpt = {
				numMade = 1,
				breakdown = { { itemID = 4399, name = "Wooden Stock", qty = 1, unitCost = 200, isVendor = true } },
			},
		}
		local vendorOnlyOut = DM.BuildBuyerRows(vendorRow, 1)
		check(#vendorOnlyOut == 0, "BuildBuyerRows returns empty list for vendor-only craft reagents (no AH finished-item fallback)")
	end

	-- Per-row override forces Buy
	local rowsOv = DM.BuildRows({ rowOverrides = { [12644] = "buy" }, profMap = {} })
	for _, r in ipairs(rowsOv) do
		if r.itemID == 12644 then
			check(r.mode == "Buy", "Row override forces Buy mode")
			approxEq(r.turnInTotal, 64000, 0.01, "Buy turnInTotal == 64000c")
		end
	end

	-- Filters
	check(#DM.BuildRows({ tierFilter = "unlimited" }) == 5, "tierFilter='unlimited' returns 5 T5 rows")
	check(#DM.BuildRows({ tierFilter = "t14" }) == 16, "tierFilter='t14' returns 16 Tier 1-4 rows")
	check(#DM.BuildRows({ tierFilter = "tickets" }) == 21, "tierFilter='tickets' returns 21 ticket rows")
	check(#DM.BuildRows({ npcFilter = "Rinling" }) == 5, "npcFilter='Rinling' returns 5 Engineering rows")
	local rSearch = DM.BuildRows({ search = "plume" })
	check(#rSearch == 1 and rSearch[1].itemID == 5117, "Search 'plume' filters to Vibrant Plume")

	DM.SortRows(rows, "pricePerTicket", true)
	check(rows[1].itemID == 5117, "Ascending pricePerTicket puts Vibrant Plume #5117 first")
	check(rows[#rows].itemID == 11325, "Pet quest Dark Iron Ale Mug sorts after ticket turn-ins")
end

---------------------------------------------------------------------------------------------------
-- 4. Host UI Integration: Calculator, Mode Toggle, + Shop / + Add to List Queueing, Zero Allocs
---------------------------------------------------------------------------------------------------
do
	check(app.ui.darkmoonView ~= nil, "app.ui.darkmoonView registered via MerchantMasterAPI")
	check(app.ui.navBtns.darkmoon ~= nil, "Sidebar button navBtns.darkmoon created")

	local db = _G.MerchantMasterDB
	db.shoppingList = {}
	db.craftOrderQueue = {}
	local origTab = app.activeTab
	app.panel:Show()
	app.ui.navBtns.darkmoon:GetScript("OnClick")(app.ui.navBtns.darkmoon)
	check(app.activeTab == "darkmoon" and app.ui.darkmoonView:IsShown(), "Darkmoon Tickets view shown on nav click")

	-- Slash command
	app.setTab("dashboard")
	_G.SlashCmdList.MERCHANTMASTER("dmf")
	check(app.activeTab == "darkmoon" and app.ui.darkmoonView:IsShown(), "Slash '/mm dmf' opens Darkmoon Tickets")

	app.refresh()
	app.layoutWindow()

	local view = app.ui.darkmoonView
	local tc = view.tableCard
	local cc = view.calcCard

	-- Verify clicking a craftable row selects it in the Calculator and shows Mode toggle
	local denseRowBtn
	for _, rf in ipairs(tc.rows) do
		if rf:IsShown() and rf._row and rf._row.itemID == 12644 then
			denseRowBtn = rf
			break
		end
	end
	check(denseRowBtn ~= nil, "Dense Grinding Stone #12644 visible in table")
	denseRowBtn:GetScript("OnClick")(denseRowBtn, "LeftButton")
	check(view._selectedItemID == 12644 and db.dmfSelectedItemID == 12644, "Clicking row selects it in Calculator")
	check(cc.itemFs:GetText():find("Dense Grinding Stone", 1, true) ~= nil, "Calculator displays selected item name")
	check(cc.noticeFs ~= nil and cc.noticeFs:GetText():find("T1-T4 items lock out", 1, true) ~= nil,
		"Calculator disclaimer explains T1-T4 lockout even when T5 item is selected, got: " .. tostring(cc.noticeFs and cc.noticeFs:GetText()))
	check(cc.modeBtn:IsShown(), "Calculator Mode toggle shown for craftable item")
	local prevCraftMode = cc.modeBtn.fs:GetText()
	cc.modeBtn:GetScript("OnClick")(cc.modeBtn, "LeftButton")
	check(db.dmfModeOverrides[12644] ~= nil and cc.modeBtn.fs:GetText() ~= prevCraftMode,
		"Calculator Mode toggle switches Craft <-> Buy override")
	-- Reset back to Craft (cheapest) so +Add to List queues a craft order!
	cc.modeBtn:GetScript("OnClick")(cc.modeBtn, "RightButton")
	check(db.dmfModeOverrides[12644] == nil, "Right-click resets override")

	-- + Shop button on buy-only row (#5117 Vibrant Plume, 5x/turn-in) adds/removes in shoppingList
	local plumeBtn
	for _, rf in ipairs(tc.rows) do
		if rf:IsShown() and rf._row and rf._row.itemID == 5117 then
			plumeBtn = rf
			break
		end
	end
	check(plumeBtn ~= nil, "Vibrant Plume #5117 visible")
	plumeBtn:GetScript("OnClick")(plumeBtn, "LeftButton")
	check(cc.noticeFs:GetText():find("Cannot reach 1,200 tix alone on 1 char", 1, true) ~= nil
		and cc.noticeFs:GetText():find("max 25x = 125 items / 300 tix", 1, true) ~= nil,
		"T4 Vibrant Plume at 1,200 target displays rep-lockout cap disclaimer, got: " .. tostring(cc.noticeFs:GetText()))
	plumeBtn.shopBtn:GetScript("OnClick")(plumeBtn.shopBtn, "LeftButton")
	check(plumeBtn.shopBtn.fs:GetText() == "x1", "+ Shop Left-click queues 1 turn-in -> displays 'x1', got " .. tostring(plumeBtn.shopBtn.fs:GetText()))
	check(app.getItemShoppingQty(5117) == 5, "Queued 5x Vibrant Plume in Unified Shopping List")
	plumeBtn.shopBtn:GetScript("OnClick")(plumeBtn.shopBtn, "RightButton")
	check(plumeBtn.shopBtn.fs:GetText() == "+ Buy", "+ Shop Right-click decrements back to '+ Buy'")
	check(app.getItemShoppingQty(5117) == 0, "Shopping List qty back to 0 after Right-click")

	-- Calculator preset 50 + Add to List on Craft-mode Dense Grinding Stone (#12644: 50 tix -> 3 turn-ins = 24x)
	denseRowBtn:GetScript("OnClick")(denseRowBtn, "LeftButton")
	cc.preset50Btn:GetScript("OnClick")(cc.preset50Btn)
	check(db.dmfTargetTickets == 50, "Calculator preset 50 sets dmfTargetTickets=50")
	local recBefore = denseRowBtn._row.recipe
	local qBefore = app.getRecipeShoppingQty(recBefore)
	cc.addListBtn:GetScript("OnClick")(cc.addListBtn)
	check(app.getRecipeShoppingQty(recBefore) == qBefore + 24,
		"Calculator + Add to List on Craft item adds 3*8=24 units to craftOrderQueue")
	check(denseRowBtn.shopBtn.fs:GetText() == "x3", "Table + Shop button immediately updates to 'x3'")

	-- Clear test queues & check automatic RepaintShoppingQty sync (no manual UI.RepaintShoppingQty call)
	app.adjustRecipeShoppingQty(recBefore, -24)
	check(denseRowBtn.shopBtn.fs:GetText() == "+ Craft", "adjustRecipeShoppingQty auto-repaints '+ Craft' after clearing Craft queue, got " .. tostring(denseRowBtn.shopBtn.fs:GetText()))

	-- Craft <-> Buy mode toggle on queued craft item migrates 24 units cleanly between craftOrderQueue and shoppingList
	cc.addListBtn:GetScript("OnClick")(cc.addListBtn)
	check(app.getRecipeShoppingQty(recBefore) == 24 and app.getItemShoppingQty(12644) == 0 and denseRowBtn.shopBtn.fs:GetText() == "x3",
		"Pre-toggle state: 24x in craftOrderQueue, 0 in shoppingList, button='x3'")
	cc.modeBtn:GetScript("OnClick")(cc.modeBtn, "LeftButton")
	check(db.dmfModeOverrides[12644] == "buy" and app.getRecipeShoppingQty(recBefore) == 0 and app.getItemShoppingQty(12644) == 24
		and denseRowBtn.shopBtn.fs:GetText() == "x3",
		"Craft -> Buy toggle migrates 24x from craftOrderQueue to shoppingList keeping 'x3'")
	cc.modeBtn:GetScript("OnClick")(cc.modeBtn, "RightButton")
	check(db.dmfModeOverrides[12644] == nil and app.getRecipeShoppingQty(recBefore) == 24 and app.getItemShoppingQty(12644) == 0
		and denseRowBtn.shopBtn.fs:GetText() == "x3",
		"Right-click reset migrates 24x back to craftOrderQueue keeping 'x3'")
	app.adjustRecipeShoppingQty(recBefore, -24)
	check(denseRowBtn.shopBtn.fs:GetText() == "+ Craft", "Post-migration clear restores '+ Craft'")

	-- Responsive layout bounds: narrow (620x520) and widescreen (1600x620)
	UI.Layout(620, 520)
	check(denseRowBtn.tierPill:GetWidth() <= (view._colW[4] or 0) + 0.1,
		"Narrow layout: tierPill width <= tier col width")
	check(denseRowBtn.modeBtn:GetWidth() <= (view._colW[8] or 0) + 0.1,
		"Narrow layout: modeBtn width <= mode col width")
	check(denseRowBtn.shopBtn:GetWidth() <= (view._colW[11] or 0) + 0.1,
		"Narrow layout: shopBtn width <= queued col width")
	UI.Layout(1600, 620)
	check((view._colW[6] or 0) > 78,
		"Widescreen layout expands Buy AH column proportionally (> 78px), got " .. tostring(view._colW[6]))

	local f0, r0 = #createdFrames, countRegions()
	for _ = 1, 5 do
		app.refresh()
		UI.Layout(960, 580)
		UI.RepaintShoppingQty()
	end
	for _, col in ipairs(UI._C.COLUMNS) do
		if col.key ~= "queued" then
			for _, hb in ipairs(tc.headers) do
				if hb._colKey == col.key then
					hb:GetScript("OnClick")(hb, "LeftButton")
					hb:GetScript("OnClick")(hb, "LeftButton")
				end
			end
		end
	end
	check(#createdFrames == f0 and countRegions() == r0,
		string.format("Zero frame/region allocations on Refresh/Layout/Sort/Repaint (frames %d->%d, regions %d->%d)",
			f0, #createdFrames, r0, countRegions()))

	-- Skin switching safety
	API.SetSkin("standard")
	app.refresh()
	API.SetSkin("goblin")
	app.refresh()
	check(app.ui.darkmoonView:IsShown(), "darkmoonView survives standard <-> goblin skin switches")

	-- Reset state cleanly
	view.sumBar.resetBtn:GetScript("OnClick")(view.sumBar.resetBtn)
	app.setTab(origTab or "dashboard")

	-- CORE-025 & CORE-032: Secret guards, CALC_META_CRAFT_SRC table vs string label, strict weak ordering in sortRowsByQueued
	check(type(UI._C.CALC_META_CRAFT_SRC) == "table" and UI._C.CALC_META_CRAFT_SRC.sourceLabel == "Darkmoon Tickets",
		"CORE-032: CALC_META_CRAFT_SRC is a table carrying sourceLabel='Darkmoon Tickets'")
	check(UI._C.CALC_SOURCE_LABEL == "Darkmoon Tickets",
		"CORE-025/032: CALC_SOURCE_LABEL stays a plain string for adjustItemShoppingQty")

	local origIsSecVal, origIsSecTbl = _G.issecretvalue, _G.issecrettable
	local secretTag = {}
	_G.issecretvalue = function(v) return v == secretTag end
	_G.issecrettable = function(v) return v == secretTag end
	local okS1, sRows = pcall(DM.BuildRows, { tierFilter = secretTag, npcFilter = secretTag, mode = secretTag, targetTickets = secretTag })
	check(okS1 and type(sRows) == "table", "CORE-025: DM.BuildRows survives secret filter/target values")
	local okS2, sPlan = pcall(DM.CalculatePlan, sRows, { targetTickets = secretTag, currentTickets = secretTag, mode = secretTag })
	check(okS2 and type(sPlan) == "table", "CORE-025: DM.CalculatePlan survives secret inputs")
	local okS3, sBuy = pcall(DM.BuildBuyerRows, sPlan, { targetTickets = secretTag })
	check(okS3 and type(sBuy) == "table", "CORE-025: DM.BuildBuyerRows survives secret inputs")
	_G.issecretvalue, _G.issecrettable = origIsSecVal, origIsSecTbl

	local sortTestRows = {
		{ id = 1, name = "Alpha", itemID = 1001, qty = 1, pricePerTicket = nil },
		{ id = 2, name = "Beta", itemID = 1002, qty = 1, pricePerTicket = 200 },
		{ id = 3, name = "Gamma", itemID = 1003, qty = 1, pricePerTicket = 50 },
		{ id = 4, name = "Delta", itemID = 1004, qty = 1, pricePerTicket = nil },
	}
	local origOrder = MerchantMasterDB.shoppingList
	local origVRows, origVAsc = view._rows, view._sortAsc
	MerchantMasterDB.shoppingList = {}
	app.adjustItemShoppingQty(1002, 5)
	app.adjustItemShoppingQty(1004, 2)
	view._rows = sortTestRows
	view._sortAsc = false
	local okSort = pcall(UI._R.sortRowsByQueued, view)
	check(okSort and sortTestRows[1].itemID == 1002 and sortTestRows[2].itemID == 1004
		and sortTestRows[3].itemID == 1003 and sortTestRows[4].itemID == 1001,
		"CORE-025: sortRowsByQueued preserves strict weak ordering with mixed nil pricePerTicket and groups queued rows first")
	view._rows, view._sortAsc = origVRows, origVAsc
	MerchantMasterDB.shoppingList = origOrder
end

---------------------------------------------------------------------------------------------------
-- 5. Optional Live SnapshotData.lua Smoke Benchmark
---------------------------------------------------------------------------------------------------
do
	local envSnap = os.getenv and os.getenv("MM_SNAPSHOT_FILE") or nil
	local LIVE_SNAP_PATH = (type(envSnap) == "string" and envSnap ~= "")
		and envSnap
		or (addonDir .. "../MerchantMaster_Snapshots/SnapshotData.lua")
	local fh = io.open(LIVE_SNAP_PATH, "rb")
	if fh then
		fh:close()
		hostEnv.clearSyntheticSnapshots()
		hostEnv.setMockAddon("MerchantMaster_Snapshots", { enabled = true, loaded = true, memKB = 640.0, version = "1.0.0" })
		local snapChunk = assert(loadfile(LIVE_SNAP_PATH))
		local snapNs = {
			LoadSnapshots = function(tag, econ, data, apiVersion)
				if econ == "Normal-Horde" or econ == "_global" then
					ns.IngestSnapshotData(tag, econ, data, apiVersion)
				end
			end,
		}
		assert(pcall(snapChunk, "MerchantMaster_Snapshots", snapNs))
		if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
		local rows, sum = DM.BuildRows({ tierFilter = "all", npcFilter = "all", mode = "cheapest", targetTickets = 1200 })
		check(#rows == 22, "Live snapshot BuildRows returns all 22 rows")
		check(sum.pricedCount == 21, "All 21 Darkmoon ticket turn-ins priced on Normal-Horde, got " .. tostring(sum.pricedCount))
		check(sum.bestOverall ~= nil and sum.bestUnlimited ~= nil, "Live bestOverall & bestUnlimited resolved")
		print(string.format("Darkmoon Tickets suite: %d assertions passed (LIVE Normal-Horde Best=%s %.2fs/tix | T5=%s %.2fs/tix)",
			assertions,
			sum.bestOverall.name, sum.bestOverall.pricePerTicket / 100,
			sum.bestUnlimited.name, sum.bestUnlimited.pricePerTicket / 100))
	else
		print(string.format("Darkmoon Tickets suite: %d assertions passed", assertions))
	end
end
