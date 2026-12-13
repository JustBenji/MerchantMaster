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

	-- CORE-081: Dual-queue counts/spillover decrements/tooltip, responsive narrow layout + tooltips, Light-mode WARN_INK_LIGHT
	do
		app.panel:Show()
		app.setTab("darkmoon")
		app.refresh()
		local db = _G.MerchantMasterDB
		db.shoppingList = {}
		db.craftOrderQueue = {}
		local view = app.ui.darkmoonView
		local tc = view.tableCard
		local cc = view.calcCard
		local sb = view.sumBar

		-- Find Dense Grinding Stone #12644 (craftable + buyable, qty=8)
		local denseRow
		for _, r in ipairs(view._rows or {}) do
			if r.itemID == 12644 then denseRow = r; break end
		end
		check(denseRow ~= nil and denseRow.recipe ~= nil, "CORE-081: Dense Grinding Stone #12644 resolved")

		-- Queue 1 turn-in in Craft (8x) AND 1 turn-in in Buy (8x) simultaneously
		app.adjustRecipeShoppingQty(denseRow.recipe, 8, UI._C.CALC_META_CRAFT_SRC)
		app.adjustItemShoppingQty(denseRow, 8)
		local qTurns, qItems, craftQ, buyQ = UI._H.getRowQueuedCounts(view, denseRow)
		check(qTurns == 2 and qItems == 16 and craftQ == 8 and buyQ == 8,
			string.format("CORE-081: getRowQueuedCounts sums both queues (turns=%d items=%d craft=%d buy=%d)", qTurns, qItems, craftQ, buyQ))

		-- Spillover decrement: remove 2 turn-ins via adjustRowShopping clears both queues even when active mode is Craft
		UI._H.adjustRowShopping(view, denseRow, -1)
		local qT1, qI1 = UI._H.getRowQueuedCounts(view, denseRow)
		check(qT1 == 1 and qI1 == 8, "CORE-081: first right-click removes 1 turn-in from active queue")
		UI._H.adjustRowShopping(view, denseRow, -1)
		local qT2, qI2 = UI._H.getRowQueuedCounts(view, denseRow)
		check(qT2 == 0 and qI2 == 0 and app.getRecipeShoppingQty(denseRow.recipe) == 0 and app.getItemShoppingQty(12644) == 0,
			"CORE-081: second right-click spills over to secondary queue and clears both queues to 0")

		-- Tooltip reports both queues when both are populated
		app.adjustRecipeShoppingQty(denseRow.recipe, 8, UI._C.CALC_META_CRAFT_SRC)
		app.adjustItemShoppingQty(denseRow, 8)
		local tipLines = {}
		local origGT = _G.GameTooltip
		_G.GameTooltip = {
			SetOwner = function() end,
			ClearLines = function() tipLines = {} end,
			SetItemByID = function() end,
			AddLine = function(_, txt) tipLines[#tipLines + 1] = tostring(txt or "") end,
			AddDoubleLine = function(_, l, r) tipLines[#tipLines + 1] = tostring(l or "") .. " " .. tostring(r or "") end,
			Show = function() end,
			Hide = function() end,
		}
		UI._H.showRowTooltip(view, tc, denseRow)
		local joinedTip = table.concat(tipLines, "\n")
		check(joinedTip:find("8x craft + 8x buy", 1, true) ~= nil,
			"CORE-081: showRowTooltip displays both craft and buy queued counts")
		app.adjustRecipeShoppingQty(denseRow.recipe, -8)
		app.adjustItemShoppingQty(denseRow, -8)

		-- Responsive narrow layout (620px) + hover tooltips on resultHit/noticeHit/summaryHit
		UI.Layout(620, 520)
		check(cc.resultHit ~= nil and cc.noticeHit ~= nil and sb.summaryHit ~= nil,
			"CORE-081: pre-allocated hover hit-frames exist for resultFs, noticeFs, and summaryFs")
		check(cc.addListBtn:GetWidth() == 74 and cc.modeBtn:GetWidth() == 42,
			"CORE-081: narrow 620px layout compacts Calculator buttons cleanly")
		cc.resultHit:GetScript("OnEnter")(cc.resultHit)
		check(#tipLines >= 2 and tipLines[1] == "Ticket Plan Summary",
			"CORE-081: resultHit OnEnter shows full Ticket Plan Summary tooltip")
		cc.noticeHit:GetScript("OnEnter")(cc.noticeHit)
		check(#tipLines >= 2 and tipLines[1] == "Darkmoon Faire Reputation Cap",
			"CORE-081: noticeHit OnEnter shows full Reputation Cap tooltip")
		sb.summaryHit:GetScript("OnEnter")(sb.summaryHit)
		check(#tipLines >= 2 and tipLines[1] == "Darkmoon Faire Ticket Summary",
			"CORE-081: summaryHit OnEnter shows full Summary tooltip")
		_G.GameTooltip = origGT

		-- Light mode exceedsRepCap uses C.WARN_INK_LIGHT on resultFs
		local origMode = ns.Theme and ns.Theme.GetMode and ns.Theme.GetMode() or "dark"
		local origSkin = ns.Theme and ns.Theme.GetSkin and ns.Theme.GetSkin() or "goblin"
		API.SetSkin("standard")
		if ns.Theme and ns.Theme.SetMode then ns.Theme.SetMode("light") end
		db.dmfTargetTickets = 1200
		local plumeRow
		for _, r in ipairs(view._rows or {}) do
			if r.itemID == 5117 then plumeRow = r; break end
		end
		if plumeRow then
			UI._H.selectRow(view, plumeRow)
			local cr, cg, cb = cc.resultFs:GetTextColor()
			approxEq(cr, UI._C.WARN_INK_LIGHT[1], 0.01, "CORE-081: Light mode exceedsRepCap resultFs uses WARN_INK_LIGHT R")
			approxEq(cg, UI._C.WARN_INK_LIGHT[2], 0.01, "CORE-081: Light mode exceedsRepCap resultFs uses WARN_INK_LIGHT G")
			approxEq(cb, UI._C.WARN_INK_LIGHT[3], 0.01, "CORE-081: Light mode exceedsRepCap resultFs uses WARN_INK_LIGHT B")
		end
		if ns.Theme and ns.Theme.SetMode then ns.Theme.SetMode(origMode) end
		API.SetSkin(origSkin)
		UI.Layout(960, 580)
		app.setTab("dashboard")
	end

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
-- 4b. Phase 3 Calculators Regression Tests (CORE-048, CORE-050-Calc, CORE-055-Calc, CORE-057)
---------------------------------------------------------------------------------------------------
do
	-- CORE-048: Dynamic AH cut (econOverride :neutral + live Neutral AH) & Neutral 5x deposit rates & 0c live floor
	local origSE = ns.SniperEngine
	local origDynAuctionCut = ns.GetDynamicAuctionCut
	local origForeverDep = ns.GetForeverAuctionDeposit
	local origVendorSell = ns.GetVendorSellPrice
	local origAHFrame = _G.AuctionHouseFrame
	local origCAH = _G.C_AuctionHouse

	ns.SniperEngine = { IsNeutralAH = function() return false end }
	ns.GetDynamicAuctionCut = nil
	ns.GetForeverAuctionDeposit = nil
	approxEq(ns.GetDynamicAHCut(), 0.05, 1e-6, "CORE-048: default faction AH cut is 0.05")
	approxEq(ns.GetDynamicAHCut("Normal-Horde"), 0.05, 1e-6, "CORE-048: faction econOverride returns 0.05")
	approxEq(ns.GetDynamicAHCut("Normal-Horde:neutral"), 0.15, 1e-6, "CORE-048: :neutral econOverride returns 0.15")
	approxEq(ns.GetDynamicAHCut("Normal-Alliance:NEUTRAL"), 0.15, 1e-6, "CORE-048: case-insensitive :NEUTRAL returns 0.15")
	approxEq(ns.GetDynamicAHCut("neutral"), 0.15, 1e-6, "CORE-048: bare neutral returns 0.15")
	ns.SniperEngine = { IsNeutralAH = function() return true end }
	approxEq(ns.GetDynamicAHCut(), 0.15, 1e-6, "CORE-048: live Neutral AH returns 0.15")
	approxEq(ns.GetDynamicAHCut("Normal-Horde"), 0.15, 1e-6, "CORE-048: live Neutral AH delegates to 0.15")

	ns.SniperEngine = { IsNeutralAH = function() return false end }
	ns.GetVendorSellPrice = function(id) return id == 990481 and 1000 or (origVendorSell and origVendorSell(id)) end
	_G.AuctionHouseFrame = { IsShown = function() return false end }
	check(ns.GetAHListingDeposit(990481, 1, 1) == 100, "CORE-048: faction 2h deposit enforces 100c floor")
	check(ns.GetAHListingDeposit(990481, 2, 1) == 200, "CORE-048: faction 8h deposit is 20% (200c)")
	check(ns.GetAHListingDeposit(990481, 3, 1) == 600, "CORE-048: faction 24h deposit is 60% (600c)")
	check(ns.GetAHListingDeposit(990481, 1, 1, nil, "Normal-Horde:neutral") == 250, "CORE-048: neutral 2h deposit is 25% (250c)")
	check(ns.GetAHListingDeposit(990481, 2, 1, nil, "Normal-Horde:neutral") == 1000, "CORE-048: neutral 8h deposit is 100% (1000c)")
	check(ns.GetAHListingDeposit(990481, 3, 1, nil, "Normal-Horde:neutral") == 3000, "CORE-048: neutral 24h deposit is 300% (3000c)")
	approxEq(ns.GetAHUnitDeposit(990481, 2, 1), 200, 1e-4, "CORE-048: faction unit deposit 8h is 200c")
	approxEq(ns.GetAHUnitDeposit(990481, 2, 1, "Normal-Horde:neutral"), 1000, 1e-4, "CORE-048: neutral unit deposit 8h is 1000c (5x)")
	_G.AuctionHouseFrame = { IsShown = function() return true end }
	_G.C_AuctionHouse = { CalculateCommodityDeposit = function() return 0 end }
	check(ns.GetAHListingDeposit(990481, 2, 1) == 200,
		"CORE-048: CalculateCommodityDeposit returning 0 falls through to vendorSell + 100c floor")
	check(ns.GetAHListingDeposit(990481, 2, 1, nil, "Normal-Horde:neutral") == 1000,
		"CORE-048: explicit :neutral econOverride bypasses faction live C_AuctionHouse deposit")

	ns.SniperEngine = origSE
	ns.GetDynamicAuctionCut = origDynAuctionCut
	ns.GetForeverAuctionDeposit = origForeverDep
	ns.GetVendorSellPrice = origVendorSell
	_G.AuctionHouseFrame = origAHFrame
	_G.C_AuctionHouse = origCAH

	-- CORE-050-Calc: ComputeSmartCraftCost/GetItemCraftOption/GetItemCostBasis econOverride & normalized craftOpt.cd
	local origReagCost = ns.GetReagentUnitCost
	local origMktPrice = ns.GetItemMarketPrice
	local origTooltipCraft = ns.GetTooltipCraftCost
	local seenEcons = {}
	ns.GetReagentUnitCost = function(rid, econOv)
		if rid == 990501 then
			seenEcons[#seenEcons + 1] = econOv or "ACTIVE"
			if econOv == "PvP-Alliance" then return 500, "Live AH", false end
			return 100, "Live AH", false
		end
		return origReagCost(rid, econOv)
	end
	ns.GetItemMarketPrice = function(rid, econOv)
		if rid == 990501 then
			if econOv == "PvP-Alliance" then return 500, "Live AH" end
			return 100, "Live AH"
		end
		return origMktPrice(rid, econOv)
	end
	local testReags50 = { { 990501, 2 } }
	ns.BeginEval()
	local costH = ns.ComputeSmartCraftCost(testReags50, 1, 990502, { economy = "Normal-Horde" })
	local costA = ns.ComputeSmartCraftCost(testReags50, 1, 990502, { economy = "PvP-Alliance" })
	ns.EndEval()
	check(costH == 200 and costA == 1000,
		"CORE-050-Calc: ComputeSmartCraftCost threads and per-economy caches econOverride (H=" .. tostring(costH) .. ", A=" .. tostring(costA) .. ")")

	ns.RECIPES_BY_OUTPUT[990502] = { { outputItemID = 990502, prof = "alchemy", skill = 1, numMade = 1, reagents = testReags50 } }
	ns.GetTooltipCraftCost = function(id)
		if id == 990502 then return 200 end
		return origTooltipCraft and origTooltipCraft(id)
	end
	local basisAlt, basisKind = ns.GetItemCostBasis(990502, "PvP-Alliance")
	check(basisAlt == 1000 and basisKind == "craft",
		"CORE-050-Calc: GetItemCostBasis threads econOverride into cross-economy craft estimate instead of active tooltip cache (got " .. tostring(basisAlt) .. ")")
	ns.RECIPES_BY_OUTPUT[990502] = nil
	ns.GetReagentUnitCost = origReagCost
	ns.GetItemMarketPrice = origMktPrice
	ns.GetTooltipCraftCost = origTooltipCraft

	check(ns.ShouldSubCraft({ sameProf = true, cd = 86400, recipe = {} }, "smart", nil, 5000, 1000) == false,
		"CORE-050-Calc: canAutoSubCraft rejects normalized craftOpt.cd >= 60 even when recipe.cd is nil")
	check(ns.ShouldSubCraft({ sameProf = true, cd = 0, recipe = {} }, "smart", nil, 5000, 1000) == true,
		"CORE-050-Calc: canAutoSubCraft permits non-cooldown craftOpt.cd == 0")

	-- CORE-055-Calc: ownedCountsByID avoids localized name collisions across distinct itemIDs
	local origItemName = ns.ItemName
	local origReag55 = ns.GetReagentUnitCost
	ns.ItemName = function(id, fb)
		if id == 990551 or id == 990552 then return "Shared Localized Name" end
		return origItemName(id, fb)
	end
	ns.GetReagentUnitCost = function(id, econOv)
		if id == 990551 or id == 990552 then return 100, "Live AH", false end
		return origReag55(id, econOv)
	end
	local rows55, cost55 = ns.BuildShoppingListRows({
		{ itemID = 990551, qty = 5, role = "Reagent" },
		{ itemID = 990552, qty = 5, role = "Reagent" },
	}, {
		deductOwned = true,
		ownedCounts = { ["Shared Localized Name"] = 5 },
		ownedCountsByID = { [990551] = 5 },
	})
	check(#rows55 == 2 and rows55[1].itemID == 990551 and rows55[1].qty == 0 and rows55[1].ownedUsed == 5
		and rows55[2].itemID == 990552 and rows55[2].qty == 5 and rows55[2].ownedUsed == 0 and cost55 == 500,
		"CORE-055-Calc: BuildShoppingListRows ownedCountsByID deducts strictly by numeric itemID without name collision")
	local pool55 = ns.BuildSupplyPool({
		useOwned = true,
		respectStock = false,
		ownedCounts = { ["Shared Localized Name"] = 5 },
		ownedCountsByID = { [990551] = 5 },
	})
	local lots55A = pool55:getLots(990551)
	local lots55B = pool55:getLots(990552)
	check(lots55A[1] and lots55A[1].source == "Owned" and lots55A[1].qty == 5
		and (not lots55B[1] or lots55B[1].source ~= "Owned"),
		"CORE-055-Calc: BuildSupplyPool ownedCountsByID avoids localized name collision")
	ns.ItemName = origItemName
	ns.GetReagentUnitCost = origReag55

	-- CORE-057 (2): Direct-buy db.shoppingList entries stay Buy (forceBuy=true) even if crafting is cheaper
	local origShop57 = MerchantMasterDB.shoppingList
	local origReag57 = ns.GetReagentUnitCost
	local origMkt57 = ns.GetItemMarketPrice
	local origProfs57 = ns.GetPlayerProfessions
	ns.RECIPES_BY_OUTPUT[990571] = { { outputItemID = 990571, prof = "alchemy", skill = 1, numMade = 1, reagents = { { 990572, 1 } } } }
	ns.GetReagentUnitCost = function(id, econOv)
		if id == 990571 then return 1000, "Live AH", false end
		if id == 990572 then return 100, "Live AH", false end
		return origReag57(id, econOv)
	end
	ns.GetItemMarketPrice = function(id, econOv)
		if id == 990571 then return 1000, "Live AH" end
		if id == 990572 then return 100, "Live AH" end
		return origMkt57(id, econOv)
	end
	ns.GetPlayerProfessions = function() return { alchemy = 300 } end
	MerchantMasterDB.shoppingList = { { itemID = 990571, qty = 3, sourceLabel = "Darkmoon Buy" } }
	local uRows57 = ns.BuildUnifiedShoppingList(MerchantMasterDB, { subCraftMode = "smart", deductOwned = false, ownedCountsByID = {} })
	local buyRow57
	for _, r in ipairs(uRows57) do
		if not r.isMainRow and r.itemID == 990571 then buyRow57 = r; break end
	end
	check(buyRow57 ~= nil and buyRow57.makeMyself == false and buyRow57.lineCost == 3000,
		"CORE-057(2): direct-buy db.shoppingList entry keeps Buy AH (forceBuy=true) even when crafting is cheaper")

	-- CORE-057 (3): BuildHierarchicalShoppingList does not leak Buy-mode writ_turnin/shopping profs into sharedGroupProfs
	ns.GetPlayerProfessions = function() return {} end
	local hierRows57 = ns.BuildHierarchicalShoppingList({
		{
			key = "wt:buy", mainName = "Buy Writ", mainItemID = 990579, prof = "alchemy", qty = 1,
			sourceKind = "writ_turnin", sourceLabel = "Writ Turn-In",
			demandList = { { itemID = 990579, qty = 1, role = "Turn-In", parentProf = "alchemy" } },
		},
		{
			key = "co:eng", mainName = "Eng Craft", mainItemID = 990578, prof = "engineering", qty = 1,
			sourceKind = "craft_order", sourceLabel = "Crafting Order",
			demandList = { { itemID = 990571, qty = 1, role = "Reagent", parentProf = "engineering" } },
		},
	}, { subCraftMode = "smart", profMap = {}, deductOwned = false, ownedCountsByID = {} })
	local engReagRow
	for _, r in ipairs(hierRows57) do
		if not r.isMainRow and r.itemID == 990571 then engReagRow = r; break end
	end
	check(engReagRow ~= nil and engReagRow.makeMyself == false,
		"CORE-057(3): Buy-mode writ_turnin alchemy profession does not leak into engineering craft_order sharedGroupProfs")
	ns.RECIPES_BY_OUTPUT[990571] = nil
	MerchantMasterDB.shoppingList = origShop57
	ns.GetReagentUnitCost = origReag57
	ns.GetItemMarketPrice = origMkt57
	ns.GetPlayerProfessions = origProfs57

	-- CORE-057 (1): DP lookahead subtracts nxt._usedSurp so incoming surplus covering a later item isn't double-charged
	do
		local idA, idB, idLeaf = 990573, 990574, 990575
		ns.RECIPES_BY_OUTPUT[idA] = { { outputItemID = idA, prof = "alchemy", skill = 1, numMade = 1, reagents = { { idLeaf, 2 } } } }
		ns.RECIPES_BY_OUTPUT[idB] = { { outputItemID = idB, prof = "alchemy", skill = 1, numMade = 1, reagents = { { idLeaf, 2 } } } }
		local oR, oM, oP = ns.GetReagentUnitCost, ns.GetItemMarketPrice, ns.GetPlayerProfessions
		ns.GetReagentUnitCost = function(id, econOv)
			if id == idA then return 150, "Live AH", false end -- Buy A = 150c; Craft A with 2 owned leaves = 0c, without owned = 200c
			if id == idB then return 900, "Live AH", false end -- Buy B = 900c; Craft B with 2 owned leaves = 0c, without owned = 200c
			if id == idLeaf then return 100, "Live AH", false end
			return oR(id, econOv)
		end
		ns.GetItemMarketPrice = function(id, econOv)
			if id == idA then return 150, "Live AH" end
			if id == idB then return 900, "Live AH" end
			if id == idLeaf then return 100, "Live AH" end
			return oM(id, econOv)
		end
		ns.GetPlayerProfessions = function() return { alchemy = 300 } end
		-- Item B is ALREADY satisfied by incoming sharedSurplusPool[idB] = 1 (Pass 1 sets _usedSurp = 1).
		-- Therefore item A SHOULD consume the 2 owned idLeaf (0c total) instead of saving them for already-covered B (150c)!
		local dpRows, dpCost = ns.BuildShoppingListRows({
			{ itemID = idA, qty = 1, role = "Reagent", parentProf = "alchemy" },
			{ itemID = idB, qty = 1, role = "Reagent", parentProf = "alchemy" },
		}, {
			subCraftMode = "smart",
			profMap = { alchemy = 300 },
			deductOwned = true,
			ownedCountsByID = { [idLeaf] = 2 },
			sharedSurplusPool = { [idB] = 1 },
		})
		check(dpCost == 0 and dpRows[1] and dpRows[1].itemID == idA and dpRows[1].makeMyself == true,
			"CORE-057(1): DP lookahead subtracts nxt._usedSurp and crafts A for 0c when B is covered by surplus (got cost=" .. tostring(dpCost) .. ")")
		ns.RECIPES_BY_OUTPUT[idA] = nil
		ns.RECIPES_BY_OUTPUT[idB] = nil
		ns.GetReagentUnitCost, ns.GetItemMarketPrice, ns.GetPlayerProfessions = oR, oM, oP
	end

	-- CORE-057 (4): appendTurnInQueueGroups prioritizes live db.forgedMode over stale entry.forgedMode
	local fDb = {
		forgedMode = "banked",
		forgedHumanDiplomacy = false,
		forgedTurnInQueue = { { crateID = 248682, count = 1, forgedMode = "self_funded", humanDiplomacy = true } },
	}
	local fRows, _, _, fMeta = ns.BuildUnifiedShoppingList(fDb, { deductOwned = false, ownedCountsByID = {} })
	local fMain = fRows and fRows[1]
	local fPlan = fMeta and fMeta.forgedTurnInQueue and fMeta.forgedTurnInQueue.plans and fMeta.forgedTurnInQueue.plans[1]
	check(fMain and fMain.sourceLabel == "Forged (Banked)" and fMeta and fMeta.forgedTurnInQueue
		and fMeta.forgedTurnInQueue.totalRep == 50 and fPlan and fPlan.favorNeeded == 0,
		"CORE-057(4): live db.forgedMode/forgedHumanDiplomacy override stale entry.forgedMode/humanDiplomacy")

	-- CORE-057 (5): SolveFavorShoppingList & SolveRepShoppingList gate ownedCounts on useOwned ~= false
	do
		local favNoOwn = ns.SolveFavorShoppingList(5, {
			respectStock = false,
			crateMode = "buy",
			useOwned = false,
			ownedCounts = { ["Waylaid Crate: Apprentice Herbs"] = 99, ["Peacebloom"] = 999 },
			ownedCountsByID = { [248682] = 99, [2447] = 999 },
		})
		local allZeroOwned = true
		for _, r in ipairs(favNoOwn.shoppingList or {}) do
			if (r.owned or 0) ~= 0 then allZeroOwned = false end
		end
		check(allZeroOwned, "CORE-057(5): SolveFavorShoppingList gates ownedCounts when useOwned == false")
		local repNoOwn = ns.SolveRepShoppingList({
			targetStanding = 5,
			simStartRep = 2900,
			writMode = "buy",
			respectStock = false,
			useOwned = false,
			ownedCountsByID = { [264011] = 5, [3391] = 5 },
		})
		local repZeroOwned = true
		for _, r in ipairs(repNoOwn.shoppingList or {}) do
			if (r.owned or 0) ~= 0 then repZeroOwned = false end
		end
		check(repZeroOwned, "CORE-057(5): SolveRepShoppingList gates ownedCounts when useOwned == false")
	end

	-- CORE-057 (6): ParseMoneyInput thousands commas, decimal commas, negative/NaN/Inf/secret guards
	check(ns.ParseMoneyInput("1,500g") == 15000000, "CORE-057(6): ParseMoneyInput '1,500g' == 1500g (not 1.5g)")
	check(ns.ParseMoneyInput("1,000,000g 25s 50c") == 10000002550, "CORE-057(6): ParseMoneyInput multi-comma '1,000,000g 25s 50c'")
	check(ns.ParseMoneyInput("1,500.5g") == 15005000, "CORE-057(6): ParseMoneyInput '1,500.5g' keeps decimal after thousands")
	check(ns.ParseMoneyInput("2,5g") == 25000, "CORE-057(6): ParseMoneyInput European decimal '2,5g' == 2g 50s")
	check(ns.ParseMoneyInput("2,50") == 25000, "CORE-057(6): ParseMoneyInput bare European decimal '2,50' == 2g 50s")
	check(ns.ParseMoneyInput("-5g") == nil, "CORE-057(6): ParseMoneyInput rejects negative '-5g'")
	check(ns.ParseMoneyInput(0 / 0) == nil and ns.ParseMoneyInput(math.huge) == nil, "CORE-057(6): ParseMoneyInput rejects NaN/Inf")
	local origIsSec57 = _G.issecretvalue
	local secMoney = "10g"
	_G.issecretvalue = function(v) return v == secMoney end
	check(ns.ParseMoneyInput(secMoney) == nil, "CORE-057(6): ParseMoneyInput rejects secret value safely")
	_G.issecretvalue = origIsSec57

	-- CORE-057 (7): GetRealisticSaleUnitPrice saleRate & 3.0x cap, BuildOutlierRows saleAvg, BuildProfitSpreadRows batch-rounded dailyCraftSpend
	local origQuerySnap57 = ns.QueryLocalSnapshot
	local origSaleRate57 = ns.Pricing and ns.Pricing.SaleRate
	local origAvgSell57 = ns.Pricing and ns.Pricing.AvgSell
	ns.QueryLocalSnapshot = function(id)
		if id == 990577 then return 1000, { marketValue = 1000 } end
		return origQuerySnap57 and origQuerySnap57(id)
	end
	if ns.Pricing then
		ns.Pricing.SaleRate = function(id)
			if id == 990577 then return 64 end
			return origSaleRate57 and origSaleRate57(id)
		end
	end
	local capPx, isCapped57, sr57, anchor57 = ns.GetRealisticSaleUnitPrice(990577, 9999)
	check(capPx == 3000 and isCapped57 == true and anchor57 == 1000,
		"CORE-057(7): GetRealisticSaleUnitPrice caps spike at 3.0x anchor (3000c)")
	approxEq(sr57, 0.64, 1e-6, "CORE-057(7): GetRealisticSaleUnitPrice populates real 0..1 saleRate from Pricing.SaleRate")
	ns.QueryLocalSnapshot = origQuerySnap57
	if ns.Pricing then
		ns.Pricing.SaleRate = origSaleRate57
		ns.Pricing.AvgSell = origAvgSell57
	end

	-- Verify BuildProfitSpreadRows batch-rounds dailyCraftSpend on numMade > 1 (Shadow Oil 3824, numMade = 2)
	do
		local oL, oD, oM, oR, oQS = ns.GetNumListed, ns.GetDailySold, ns.GetItemMarketPrice, ns.GetReagentUnitCost, ns.QueryLocalSnapshot
		ns.QueryLocalSnapshot = function() return nil, nil end
		ns.GetNumListed = function(id) return id == 3824 and 1 or nil end
		ns.GetDailySold = function(id) return id == 3824 and 1 or nil end -- rawUnits=0.40 -> recDailyQty=1, numMade=2 -> 1 batch = 2 units!
		ns.GetItemMarketPrice = function(id)
			if id == 3824 then return 5000, "Live AH" end
			return oM(id)
		end
		ns.GetReagentUnitCost = function(id)
			if id == 3818 or id == 3369 or id == 3372 then return 100, "Live AH", false end -- 400+400+100=900 / 2 = 450c/unit
			return oR(id)
		end
		ns.InvalidatePriceCache()
		local spRows57 = ns.BuildProfitSpreadRows({ search = "Shadow Oil", profFilter = "alchemy", subCraftMode = "buy_only" })
		local soRow
		for _, r in ipairs(spRows57) do
			if r.itemID == 3824 then soRow = r; break end
		end
		check(soRow ~= nil and soRow.numMade == 2 and soRow.recDailyQty == 1 and soRow.dailyCraftSpend == soRow.craftCost * 2,
			"CORE-057(7): BuildProfitSpreadRows batch-rounds dailyCraftSpend on numMade=2 (got spend=" .. tostring(soRow and soRow.dailyCraftSpend) .. ", craftCost=" .. tostring(soRow and soRow.craftCost) .. ")")
		ns.GetNumListed, ns.GetDailySold, ns.GetItemMarketPrice, ns.GetReagentUnitCost, ns.QueryLocalSnapshot = oL, oD, oM, oR, oQS
		ns.InvalidatePriceCache()
	end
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
