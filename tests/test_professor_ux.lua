local S = ((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./")
local ns, frames, hostEnv = dofile(S .. "host_fixture.lua")

local n = 0
local function check(ok, msg)
	n = n + 1
	if not ok then
		error("FAIL [" .. n .. "]: " .. tostring(msg), 2)
	end
end

local app = ns.app
local MP = ns.MP
local papp = MP.app

local function stripColors(s)
	return tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
end

local function btnText(b)
	if not b then return "" end
	local t = b.GetText and b:GetText() or ""
	if t ~= "" then return stripColors(t) end
	return stripColors((b.fs and b.fs.GetText and b.fs:GetText()) or "")
end

local function setupProfScrollTable(tbl)
	if not (tbl and tbl.scrollBox) then return nil end
	local box = tbl.scrollBox
	local pool = {}
	local capacity = 40
	box._frames = pool
	box.GetHeight = function() return capacity * 34 end
	local function render()
		local items = box._dp and box._dp:GetCollection() or {}
		for i = 1, math.max(capacity, #pool) do
			local r = pool[i]
			if i <= #items then
				if not r then
					r = CreateFrame("Button", nil, box)
					pool[i] = r
				end
				r:Show()
				box._view._initFn(r, items[i])
			elseif r then
				r:Hide()
			end
		end
	end
	function box:SetDataProvider(dp)
		self._dp = dp
		render()
	end
	function box:FullUpdate() render() end
	function box:ForEachFrame(fn)
		for _, r in ipairs(pool) do
			if r:IsShown() then fn(r) end
		end
	end
	return pool, render
end

setupProfScrollTable(papp.ui.pathTable)
setupProfScrollTable(papp.ui.browseTable)
setupProfScrollTable(app.ui.shopPanel.table)

local shiftHeld = false
_G.IsShiftKeyDown = function() return shiftHeld end

local function drainTimers()
	if hostEnv and hostEnv.drainTimers then
		hostEnv.drainTimers()
	elseif _G._mmFlushTimers then
		_G._mmFlushTimers()
	end
end

-- Seed deterministic synthetic Live AH prices so Professor solves 1->300 without external SnapshotData.lua
do
	local econ = ns.DetectActiveEconomy()
	MerchantMasterDB.ahPrices = MerchantMasterDB.ahPrices or {}
	local prices = { _scannedAt = time() - 60 }
	for id in pairs(ns.ALL_CATALOG_IDS or {}) do
		local base = (ns.VENDOR_SELL and ns.VENDOR_SELL[id]) or 100
		prices[id] = { price = math.max(50, math.min(300, base)), qty = 40, at = time() - 60 }
	end
	MerchantMasterDB.ahPrices[econ] = prices
	if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
end

-- Clean queues & set deterministic Alchemy 1->300 state
app.clearUnifiedShoppingList()
local profDB = MP.GetDB()
profDB.selectedProf = "alchemy"
profDB.profTargets.alchemy = { from = 1, to = 300 }
profDB.charLevelMode = 60
profDB.overtimeMode = 0
profDB.recipeFilter = "trainer_vendor"
profDB.goalMode = "smart"
profDB.useOwned = false
papp.activeBracket = "all"

app.panel:Show()
app.setTab("prof_path")

-- 1. Verify inline Cheapest / Smart / Max Profit segmented control (Requirement 3)
local goalSeg = papp.ui.goalSeg
check(goalSeg ~= nil and goalSeg.frame:IsShown(), "Inline goalSeg (Cheapest / Smart / Max Profit) is visible on bracketBar")
check(goalSeg.buttons.cheapest and goalSeg.buttons.smart and goalSeg.buttons.ah_max, "All 3 goal buttons exist on goalSeg")

goalSeg.buttons.cheapest:Click("LeftButton")
check(profDB.goalMode == "cheapest", "Clicking Cheapest sets goalMode='cheapest'")
check(btnText(papp.ui.goalBtn):find("Cheapest", 1, true) ~= nil, "Sidebar goalBtn stays synced with Cheapest")

goalSeg.buttons.ah_max:Click("LeftButton")
check(profDB.goalMode == "ah_max", "Clicking Max Profit sets goalMode='ah_max'")

goalSeg.buttons.smart:Click("LeftButton")
check(profDB.goalMode == "smart", "Clicking Smart sets goalMode='smart'")

-- 2. Verify 75-150 Journeyman bracket filter updates top KPI cards & partitions cleanly (Requirement 6)
check(papp.ui.kpiStrip ~= nil and papp.ui.kpiStrip:IsShown(), "Compact KPI strip is visible in top sub-strip on prof_path")
for i = 1, 3 do
	check(math.floor((papp.ui.kpiCards[i]:GetHeight() or 0) + 0.5) == 24, "Compact KPI pill " .. i .. " is 24px tall")
end
local fullStats = {}
for k, v in pairs(papp.lastFilteredStats or {}) do fullStats[k] = v end
check(fullStats.stepCount > 0 and fullStats.totalCrafts > 0, "Full 1-300 stats populated")
check(stripColors(papp.ui.kpiCards[2].lbl:GetText()) == "Est. Leveling Cost", "Default Card 2 title is Est. Leveling Cost")
check(stripColors(papp.ui.kpiCards[3].lbl:GetText()) == "Steps Remaining", "Default Card 3 title is Steps Remaining")

local sumSteps, sumCrafts, sumGross, sumTrain, sumResale, sumNet = 0, 0, 0, 0, 0, 0
local bracketByKey = {}
for _, pill in ipairs(papp.ui.bracketPills or {}) do
	bracketByKey[pill.bracket.key] = pill
end

for _, bKey in ipairs({ "apprentice", "journeyman", "expert", "artisan" }) do
	bracketByKey[bKey]:Click("LeftButton")
	check(papp.activeBracket == bKey, "Activated bracket " .. bKey)
	local st = papp.lastFilteredStats
	local bd = bracketByKey[bKey].bracket
	check(stripColors(papp.ui.kpiCards[2].lbl:GetText()) == string.format("Est. Leveling Cost (%d-%d)", bd.lo, bd.hi),
		"Card 2 title reflects bracket " .. bKey)
	check(stripColors(papp.ui.kpiCards[3].lbl:GetText()) == string.format("Steps (%d-%d)", bd.lo, bd.hi),
		"Card 3 title reflects bracket " .. bKey)
	check(stripColors(papp.ui.kpiCards[3].val:GetText()) == string.format("%d Steps", st.stepCount),
		"Card 3 step count matches filtered steps for " .. bKey)
	check(stripColors(papp.ui.kpiCards[3].unit:GetText()) == string.format("(%d Crafts)", st.totalCrafts),
		"Card 3 craft count matches filtered crafts for " .. bKey)

	-- Ensure no boundary steps leak from adjacent brackets
	for _, row in ipairs(papp.lastVisiblePathSteps or {}) do
		local s1, s2 = row.s1 or 1, row.s2 or row.s1 or 1
		if s2 > s1 then
			check(s2 > bd.lo and s1 < bd.hi, string.format("Range step %d->%d strictly inside %d-%d", s1, s2, bd.lo, bd.hi))
		else
			check(s1 >= bd.lo and (s1 < bd.hi or (bd.hi == 300 and s1 == 300)),
				string.format("Point step at %d strictly inside %d-%d", s1, bd.lo, bd.hi))
		end
	end

	sumSteps = sumSteps + st.stepCount
	sumCrafts = sumCrafts + st.totalCrafts
	sumGross = sumGross + st.totalGrossMats
	sumTrain = sumTrain + st.totalTrainUnlocks
	sumResale = sumResale + st.totalResale
	sumNet = sumNet + (st.netCost or 0)
end

check(sumSteps == fullStats.stepCount, string.format("Bracket step counts sum to full 1-300 (%d == %d)", sumSteps, fullStats.stepCount))
check(sumCrafts == fullStats.totalCrafts, string.format("Bracket craft counts sum to full 1-300 (%d == %d)", sumCrafts, fullStats.totalCrafts))
check(sumGross == fullStats.totalGrossMats, "Bracket gross mats sum to full 1-300")
check(sumTrain == fullStats.totalTrainUnlocks, "Bracket train unlocks sum to full 1-300")
check(sumResale == fullStats.totalResale, "Bracket resale sums to full 1-300")
check(sumNet == (fullStats.netCost or 0), "Bracket net costs sum to full 1-300")

-- 3. Verify "+ Add 75-150 to Cart" and "+ Add All to Cart" overview button (Requirement 2)
bracketByKey.journeyman:Click("LeftButton")
check(btnText(papp.ui.pathAddCartBtn) == "+ Add 75-150 to Cart", "Overview button adapts to 75-150 filter")
local jmCraftableCount = 0
for _, st in ipairs(papp.lastVisiblePathSteps or {}) do
	if not st.isMilestone and st.srcType ~= "gather" then jmCraftableCount = jmCraftableCount + 1 end
end
check(jmCraftableCount > 0, "Journeyman has craftable steps")
papp.ui.pathAddCartBtn:Click("LeftButton")
drainTimers()
app.syncUnifiedShoppingList()
check(#(MerchantMasterDB.craftOrderQueue or {}) > 0 and #(MerchantMasterDB.craftOrderQueue or {}) <= jmCraftableCount,
	"Clicking + Add 75-150 to Cart queues only Journeyman recipes")

app.clearUnifiedShoppingList()
bracketByKey.all:Click("LeftButton")
check(btnText(papp.ui.pathAddCartBtn) == "+ Add All to Cart", "Overview button resets to + Add All to Cart on All (1-300)")

-- 4. Verify per-item "+ Cart" button replacing AH/Mats column (Requirement 1)
check(MP.PATH_COLS[7].label == "Resale" and MP.PATH_COLS[8].label == "Sell",
	"Path columns 7-8 are Resale and Sell")
check(MP.PATH_COLS[12].label == "+ Cart", "Column 12 header is '+ Cart'")
local firstCraftRowFrame = nil
papp.ui.pathTable.forEachRow(function(rf)
	if not firstCraftRowFrame and rf.data and not rf.data.isMilestone and rf.data.srcType ~= "gather" then
		firstCraftRowFrame = rf
	end
end)
check(firstCraftRowFrame ~= nil, "Found rendered craftable row frame on Leveling Path")
check(btnText(firstCraftRowFrame.cells[12]) == "+ Cart", "Unqueued row action button displays '+ Cart'")

local targetStep = firstCraftRowFrame.data
local expectedStepCrafts = math.max(1, tonumber(targetStep.crafts) or 1)
firstCraftRowFrame.cells[12]:Click("LeftButton")
drainTimers()
app.syncUnifiedShoppingList()
check(btnText(firstCraftRowFrame.cells[12]):find("Cart: ", 1, true) ~= nil, "Queued row action button displays 'Cart: <qty>'")
check(app.getRecipeShoppingQty({ spellID = targetStep.spellID, outputItemID = targetStep.itemID, prof = "alchemy" }) >= expectedStepCrafts,
	"Per-row + Cart queues step crafts into craftOrderQueue")

-- Right-click removes from cart
firstCraftRowFrame.cells[12]:Click("RightButton")
drainTimers()
check(app.getRecipeShoppingQty({ spellID = targetStep.spellID, outputItemID = targetStep.itemID, prof = "alchemy" }) == 0,
	"Right-clicking per-row Cart button removes step from cart")
check(btnText(firstCraftRowFrame.cells[12]) == "+ Cart", "Row button returns to '+ Cart' after removal")

-- Add entire 1-300 overview
local addedAll = papp.addOverviewToCart()
drainTimers()
app.syncUnifiedShoppingList()
local totalCartMain = #(MerchantMasterDB.craftOrderQueue or {}) + #(MerchantMasterDB.shoppingList or {})
check(addedAll > 1 and totalCartMain >= addedAll, "addOverviewToCart queues all 1-300 craft steps and scrolls")
check(btnText(firstCraftRowFrame.cells[12]):find("Cart: ", 1, true) ~= nil, "All craft rows update to 'Cart: <qty>' after overview add")

app.clearUnifiedShoppingList()

-- 5. Verify Shift Quick-Add Mode & manual +/- stepper (Requirement 4)
shiftHeld = true
papp.SetShiftMode(true)
check(papp.ui.pathShiftBadge == nil or papp.ui.pathShiftBadge:IsShown(), "Quick-Add Mode badge shown when Shift held")
check(firstCraftRowFrame.shiftStepper ~= nil and firstCraftRowFrame.shiftStepper:IsShown(), "Shift stepper shown on craftable row")
check(not firstCraftRowFrame.cells[12]:IsShown(), "Rightmost + Cart cell hidden beneath Shift stepper to prevent overlap")

-- Milestone row must NOT show a dead stepper when non-item trainer milestone
local trainerMilestoneFrame = nil
papp.ui.pathTable.forEachRow(function(rf)
	if not trainerMilestoneFrame and rf.data and rf.data.isMilestone and (rf.data.itemID or 0) <= 0 then
		trainerMilestoneFrame = rf
	end
end)
if trainerMilestoneFrame then
	check(not (trainerMilestoneFrame.shiftStepper and trainerMilestoneFrame.shiftStepper:IsShown()),
		"Trainer milestone row does not show Shift stepper")
end

firstCraftRowFrame.shiftStepper.plusBtn:Click("LeftButton")
check(firstCraftRowFrame.shiftStepper.qtyFs:GetText() == "1", "Stepper + LeftClick sets qty to 1")
firstCraftRowFrame.shiftStepper.plusBtn:Click("RightButton")
check(firstCraftRowFrame.shiftStepper.qtyFs:GetText() == "6", "Stepper + RightClick adds 5 -> 6")
firstCraftRowFrame.shiftStepper.minusBtn:Click("LeftButton")
check(firstCraftRowFrame.shiftStepper.qtyFs:GetText() == "5", "Stepper - LeftClick subtracts 1 -> 5")

-- Shift-clicking row directly adjusts +1 / -1 without opening Quick Look
local hudBefore = app.superListProvider.GetQuickLookFrame and app.superListProvider.GetQuickLookFrame()
firstCraftRowFrame:Click("LeftButton")
check(firstCraftRowFrame.shiftStepper.qtyFs:GetText() == "6", "Shift+LeftClick on row adds 1 -> 6")
check(not (hudBefore and hudBefore:IsShown()), "Shift+LeftClick does not open Quick Look")
firstCraftRowFrame:Click("RightButton")
check(firstCraftRowFrame.shiftStepper.qtyFs:GetText() == "5", "Shift+RightClick on row subtracts 1 -> 5")

firstCraftRowFrame.shiftStepper.minusBtn:Click("RightButton")
check(firstCraftRowFrame.shiftStepper.qtyFs:GetText() == "0", "Stepper - RightClick clears qty to 0")

shiftHeld = false
papp.SetShiftMode(false)
check(not firstCraftRowFrame.shiftStepper:IsShown() and firstCraftRowFrame.cells[12]:IsShown(),
	"Releasing Shift hides stepper and restores + Cart cell")

-- 6. Verify Left Mouse Click opens Quick View on both item & Enchanting recipes (Requirement 5)
firstCraftRowFrame:Click("LeftButton")
local hud = app.superListProvider.GetQuickLookFrame()
check(hud ~= nil and hud:IsShown(), "Left-clicking Professor step row opens Quick View HUD")
check(hud.data and hud.data.kind == "recipe", "Quick View HUD displays recipe kind")

-- Clicking "+ Add to Cart" inside Quick View updates Professor row immediately
hud.addButton:Click("LeftButton")
drainTimers()
check(btnText(firstCraftRowFrame.cells[12]) == "Cart: 1", "Quick View '+ Add to Cart' updates Professor row to 'Cart: 1'")

-- Left-clicking the same row again toggles Quick View closed
firstCraftRowFrame:Click("LeftButton")
check(not hud:IsShown(), "Left-clicking same Professor row toggles Quick View closed")

-- Switch to Enchanting (zero-output ItemID=0 spells) and verify Left-Click Quick View + Cart work cleanly
app.clearUnifiedShoppingList()
_G.MerchantProfessorAPI.SelectProfession("enchanting")
profDB.profTargets.enchanting = { from = 1, to = 300 }
app.refresh()

local enchRowFrame = nil
papp.ui.pathTable.forEachRow(function(rf)
	if not enchRowFrame and rf.data and not rf.data.isMilestone and (rf.data.itemID or 0) == 0 and (rf.data.spellID or 0) > 0 then
		enchRowFrame = rf
	end
end)
check(enchRowFrame ~= nil, "Found zero-output Enchanting spell row on Leveling Path")
enchRowFrame:Click("LeftButton")
hud = app.superListProvider.GetQuickLookFrame()
check(hud ~= nil and hud:IsShown(), "Left-clicking zero-output Enchanting row opens Quick View HUD")
enchRowFrame:Click("LeftButton")
check(not hud:IsShown(), "Left-clicking same Enchanting row closes Quick View HUD")

-- Verify Book Milestone (+ Cart on Cooking Expert Cookbook 16072)
_G.MerchantProfessorAPI.SelectProfession("cooking")
profDB.profTargets.cooking = { from = 1, to = 300 }
app.refresh()
local bookRowFrame = nil
papp.ui.pathTable.forEachRow(function(rf)
	if not bookRowFrame and rf.data and rf.data.isMilestone and (rf.data.itemID or 0) > 0 then
		bookRowFrame = rf
	end
end)
if bookRowFrame then
	check(btnText(bookRowFrame.cells[12]) == "+ Cart", "Book milestone shows '+ Cart'")
	bookRowFrame.cells[12]:Click("LeftButton")
	drainTimers()
	check(btnText(bookRowFrame.cells[12]) == "Cart: 1", "Clicking '+ Cart' on Expert Cookbook adds book to Shopping Cart")
	bookRowFrame.cells[12]:Click("RightButton")
	drainTimers()
	check(btnText(bookRowFrame.cells[12]) == "+ Cart", "Right-clicking Book milestone removes book from Shopping Cart")
end

app.setTab("prof_shop")
check(not papp.ui.kpiStrip:IsShown(), "Compact KPI strip hides on prof_shop")
app.setTab("prof_path")
check(papp.ui.kpiStrip:IsShown(), "Compact KPI strip re-shows on prof_path")
app.setTab("dashboard")
check(not papp.ui.kpiStrip:IsShown(), "Compact KPI strip hides when leaving Professor")

-- 7. Verify cleaned-up Filters & Tools layout + per-screen Filters icon button
do
	local toggles = {
		app.ui.ahCutCheck,
		app.ui.bisOnlyCheck,
		app.ui.knownRecipesCheck,
		app.ui.knownAllCharsCheck,
	}
	local prevY = nil
	for idx, cb in ipairs(toggles) do
		check(cb ~= nil and cb._points and cb._points[1], "Toggle #" .. idx .. " exists and is positioned")
		local pt = cb._points[1]
		local x, y = pt[2], pt[3]
		check(x == 12, "Toggle #" .. idx .. " aligned at x=12, got " .. tostring(x))
		if prevY then
			check(y < prevY - 14, "Toggle #" .. idx .. " stacks strictly below previous toggle (" .. tostring(y) .. " < " .. tostring(prevY) .. ")")
		end
		prevY = y
	end
	check(app.ui.sidebarOptionsBtn ~= nil and app.ui.sidebarOptionsBtn._points[1][1] == "BOTTOMLEFT",
		"Options button is pinned to bottom of Filters & Tools")
	check(app.ui.uiSkinBtn ~= nil and app.ui.uiSkinBtn._points[1][1] == "BOTTOMLEFT"
		and app.ui.uiSkinBtn._points[1][2] == app.ui.sidebarOptionsBtn,
		"UI Theme button sits at the bottom directly above Options")
	check(app.ui.sidebarShopCard == nil and app.ui.sidebarOpenListBtn == nil and app.ui.sidebarAucBtn == nil,
		"Removed basket card, Open List, and Auctionator buttons from Filters & Tools")
	check(app.ui.quickCalcBtn == nil or not app.ui.quickCalcBtn:IsShown(),
		"Legacy Calc quick-link button is hidden")

	local screenFilterBtns = {
		{ tab = "dashboard",     btn = app.ui.dashFiltersBtn,            hasProfs = true },
		{ tab = "profit_spread", btn = app.ui.spreadFiltersBtn,          hasProfs = true },
		{ tab = "outliers",      btn = app.ui.outliersFiltersBtn,        hasProfs = true },
		{ tab = "recipes",       btn = app.ui.recipesView and app.ui.recipesView.filtersButton, hasProfs = true },
		{ tab = "crates",        btn = app.ui.cratesFiltersBtn,          hasProfs = true },
		{ tab = "writs",         btn = app.ui.writsFiltersBtn,           hasProfs = true },
		{ tab = "forged",        btn = app.ui.forgedFiltersBtn,          hasProfs = true },
		{ tab = "rep",           btn = app.ui.repFiltersBtn,             hasProfs = true },
		{ tab = "prof_path",     btn = papp.ui.pathFiltersBtn,           hasProfs = false },
		{ tab = "prof_shop",     btn = papp.ui.shopFiltersBtn,           hasProfs = false },
		{ tab = "prof_browse",   btn = papp.ui.browseFiltersBtn,         hasProfs = false },
	}
	local pop = app.ui.sidebarOptionsHost
	for _, entry in ipairs(screenFilterBtns) do
		app.setTab(entry.tab)
		check(entry.btn ~= nil, "Filters button exists on tab " .. entry.tab)
		check(btnText(entry.btn) == "Filters", "Filters button label is 'Filters' on tab " .. entry.tab)
		entry.btn:Click("LeftButton")
		check(pop:IsShown() and pop._mode == "filters", "Clicking Filters opens popover in filters mode on " .. entry.tab)
		check(app.ui.sidebarPopHdr:GetText() == "FILTERS", "Popover header is 'FILTERS' on " .. entry.tab)
		check(not app.ui.ahCutCheck:IsShown() and not app.ui.uiSkinBtn:IsShown() and not app.ui.sidebarOptionsBtn:IsShown(),
			"Global tools hidden in Filters-only mode on " .. entry.tab)
		check(app.ui.profBtns.all:IsShown() == entry.hasProfs,
			"Professions grid visibility matches tab applicability on " .. entry.tab)
		entry.btn:Click("LeftButton")
		check(not pop:IsShown(), "Clicking Filters again toggles popover closed on " .. entry.tab)
	end

	-- Verify switching tabs closes open Filters popover
	app.setTab("prof_path")
	papp.ui.pathFiltersBtn:Click("LeftButton")
	check(pop:IsShown() and pop._mode == "filters", "Filters popover opens on prof_path")
	app.setTab("dashboard")
	check(not pop:IsShown(), "Switching tabs closes tab-anchored Filters popover")

	-- Verify top cogwheel (Settings & Tools) hides all filters and shrinks cleanly
	app.openSidebarPopover("tools", app.ui.sidebarOptionsBtn)
	check(pop:IsShown() and pop._mode == "tools", "Cogwheel opens popover in tools mode")
	check(app.ui.sidebarPopHdr:GetText() == "SETTINGS & TOOLS", "Cogwheel header is 'SETTINGS & TOOLS'")
	check(pop:GetHeight() == 292, "Cogwheel popover compacts to 292px without filters, got " .. tostring(pop:GetHeight()))
	check(app.ui.ahCutCheck:IsShown() and app.ui.priceFmtBtn:IsShown() and app.ui.uiSkinBtn:IsShown() and app.ui.sidebarOptionsBtn:IsShown(),
		"Cogwheel shows global settings and tools")
	check(not app.ui.profBtns.all:IsShown() and not app.ui.unlockBtn:IsShown() and not app.ui.dashScopeBtn:IsShown(),
		"Cogwheel hides profession grid, Show dropdown, and tab-specific filters")
	pop:Hide()

	-- Verify opening Filters or Cogwheel never triggers a full app.refresh() and stays instant (<50ms)
	app.setTab("recipes")
	local origRefresh = app.refresh
	local refreshCalls = 0
	app.refresh = function(...)
		refreshCalls = refreshCalls + 1
		return origRefresh(...)
	end
	local t0 = os.clock()
	app.ui.recipesView.filtersButton:Click("LeftButton")
	local filtersMs = (os.clock() - t0) * 1000
	app.ui.recipesView.filtersButton:Click("LeftButton")
	local t1 = os.clock()
	app.openSidebarPopover("tools", app.ui.sidebarOptionsBtn)
	local toolsMs = (os.clock() - t1) * 1000
	pop:Hide()
	app.refresh = origRefresh
	check(refreshCalls == 0, "Opening Filters and Cogwheel triggers 0 app.refresh() calls, got " .. tostring(refreshCalls))
	check(filtersMs < 50 and toolsMs < 50, string.format("Popover open stays instant (<50ms): filters=%.3fms tools=%.3fms", filtersMs, toolsMs))
	print(string.format("POPOVER_PERF filters_ms=%.3f tools_ms=%.3f refresh_calls=%d", filtersMs, toolsMs, refreshCalls))

	-- 8. Verify crafting with 1-300 Leveling open triggers 0 synchronous refreshes and defers until casting ends
	app.setTab("prof_path")
	local origCast = _G.UnitCastingInfo
	local origAfter = _G.C_Timer.After
	local queued = {}
	_G.C_Timer.After = function(_, fn) queued[#queued + 1] = fn end
	local craftRefreshes = 0
	local savedRefresh = app.refresh
	app.refresh = function(...)
		craftRefreshes = craftRefreshes + 1
		return savedRefresh(...)
	end
	local function fireEvent(ev)
		for _, f in ipairs(frames) do
			if f._events and f._events[ev] and f._scripts and f._scripts.OnEvent then
				f._scripts.OnEvent(f, ev)
			end
		end
	end
	local function stepTimers()
		local batch = queued
		queued = {}
		for _, fn in ipairs(batch) do fn() end
	end
	_G.UnitCastingInfo = function() return "Rough Blasting Powder" end
	local tc0 = os.clock()
	fireEvent("TRADE_SKILL_UPDATE")
	fireEvent("TRADE_SKILL_UPDATE")
	fireEvent("SKILL_LINES_CHANGED")
	app.scheduleRecipeRefresh("bags")
	app.scheduleRecipeRefresh("skills")
	local craftEventMs = (os.clock() - tc0) * 1000
	check(craftRefreshes == 0, "Crafting events trigger 0 synchronous refreshes on prof_path, got " .. tostring(craftRefreshes))
	check(craftEventMs < 50, string.format("Crafting event storm stays instant (<50ms): %.3fms", craftEventMs))
	-- Drain one timer step while still casting -> must stay deferred (0 refreshes)
	stepTimers()
	check(craftRefreshes == 0, "Refresh stays deferred while player is still casting, got " .. tostring(craftRefreshes))
	-- Stop casting and drain timers -> exactly 1 coalesced refresh runs once idle
	_G.UnitCastingInfo = function() return nil end
	while #queued > 0 do stepTimers() end
	check(craftRefreshes == 1, "Exactly 1 coalesced refresh runs after crafting finishes, got " .. tostring(craftRefreshes))
	print(string.format("CRAFT_PROF_PERF event_ms=%.3f sync_refreshes=0 final_coalesced=%d", craftEventMs, craftRefreshes))
	_G.UnitCastingInfo = origCast
	_G.C_Timer.After = origAfter
	app.refresh = savedRefresh
end

-- 9. Engineering 1-75 Cheapest: Shopping Cart aligns with Leveling Route (no double-counting reused intermediates + exact mpR reagents)
do
	app.clearUnifiedShoppingList()
	profDB.selectedProf = "engineering"
	profDB.profTargets.engineering = { from = 1, to = 75 }
	profDB.goalMode = "cheapest"
	profDB.useOwned = false
	MerchantMasterDB.profFilter = "engineering"
	papp.activeBracket = "apprentice"
	app.setTab("prof_path")
	drainTimers()

	local pathRes = papp.lastPathResult
	check(pathRes ~= nil and #(pathRes.steps or {}) > 0, "Engineering 1-75 Cheapest route computed")

	-- Compute expected raw material buy totals from Professor's own shoppingList (non-scroll, buyQty > 0)
	local expectedRawByID = {}
	for _, it in ipairs(pathRes.shoppingList or {}) do
		if (it.buyQty or 0) > 0 and not (it.source and it.source:find("Scroll")) then
			expectedRawByID[it.itemID] = (expectedRawByID[it.itemID] or 0) + it.buyQty
		end
	end

	local added = papp.addOverviewToCart()
	drainTimers()
	check(added > 0, "addOverviewToCart added Engineering 1-75 steps")

	local shopRows, grandCost, _, meta = app.syncUnifiedShoppingList()
	check(#shopRows > 0, "Unified Shopping List populated for Engineering 1-75")

	-- Sum leaf buy quantities and cross-prof sub-craft quantities from the unified shopping list
	local actualBuyByID, actualCraftByID = {}, {}
	for _, r in ipairs((meta and meta.buyList) or {}) do
		if r.itemID and (r.qty or 0) > 0 then
			actualBuyByID[r.itemID] = (actualBuyByID[r.itemID] or 0) + r.qty
		end
	end
	for _, r in ipairs((meta and meta.craftQueue) or {}) do
		if r.itemID and (r.qty or 0) > 0 then
			actualCraftByID[r.itemID] = (actualCraftByID[r.itemID] or 0) + r.qty
		end
	end

	-- Verify Rough Stone (2835) is NOT double-counted and matches the leveling route exactly
	if expectedRawByID[2835] then
		check(actualBuyByID[2835] == expectedRawByID[2835],
			string.format("Rough Stone buy qty matches leveling route (%s == %s)", tostring(actualBuyByID[2835]), tostring(expectedRawByID[2835])))
	end
	for itemID, expQty in pairs(expectedRawByID) do
		local got = (actualBuyByID[itemID] or 0) + (actualCraftByID[itemID] or 0)
		check(got == expQty,
			string.format("Item %d total buy/sub-craft qty aligns with leveling route (%s == %s)", itemID, tostring(got), tostring(expQty)))
	end

	-- Verify reused intermediate sub-rows show Reused badge, qty=0, lineCost=0
	local reusedRowCount = 0
	for _, r in ipairs(shopRows) do
		if not r.isMainRow and (r.surplusUsed or 0) > 0 and (r.qty or 0) == 0 then
			reusedRowCount = reusedRowCount + 1
			check(tostring(r.action or ""):find("Reused (", 1, true) ~= nil,
				"Reused intermediate shows 'Reused (Nx)' action, got " .. tostring(r.action))
			check((r.lineCost or 0) == 0, "Reused intermediate has 0 lineCost")
		end
	end
	check(reusedRowCount > 0, "At least one reused intermediate row rendered with Reused badge in Engineering 1-75 cart")

	-- Verify removing Rough Blasting Powder (4357) from cart restores demand on downstream consumers
	local rbpQueueIdx = nil
	for idx, q in ipairs(MerchantMasterDB.craftOrderQueue or {}) do
		if q.outputItemID == 4357 then rbpQueueIdx = idx break end
	end
	if rbpQueueIdx then
		table.remove(MerchantMasterDB.craftOrderQueue, rbpQueueIdx)
		local afterRows = app.syncUnifiedShoppingList()
		local rbpDemandRestored = false
		for _, r in ipairs(afterRows) do
			if not r.isMainRow and r.itemID == 4357 and (r.qty or 0) > 0 then
				rbpDemandRestored = true
				break
			end
		end
		check(rbpDemandRestored, "Removing Rough Blasting Powder from cart restores downstream demand cleanly")
	end

	app.clearUnifiedShoppingList()
end

-- 10. Lock View button & "+ Add xxx to Cart" Lock Guide confirmation popup
do
	app.clearUnifiedShoppingList()
	papp.setViewLocked("engineering", false)
	papp.setViewLocked("alchemy", false)
	profDB.selectedProf = "engineering"
	profDB.profTargets.engineering = { from = 1, to = 75 }
	profDB.goalMode = "cheapest"
	MerchantMasterDB.profFilter = "engineering"
	papp.activeBracket = "apprentice"
	app.setTab("prof_path")
	drainTimers()

	check(papp.ui.pathLockBtn ~= nil, "Lock View button exists on pathHead")
	check(not papp.isViewLocked("engineering"), "Engineering starts unlocked")
	check(btnText(papp.ui.pathLockBtn) == "Lock View", "Unlocked button reads 'Lock View'")
	check(not (papp.ui.pathLockBadge and papp.ui.pathLockBadge:IsShown()), "Locked badge hidden when unlocked")

	local origSteps = papp.lastPathResult and papp.lastPathResult.steps or {}
	check(#origSteps > 0, "Engineering route has steps before locking")

	-- Clicking big "+ Add 1-75 to Cart" opens Lock Guide popup
	papp.ui.pathAddCartBtn:Click("LeftButton")
	drainTimers()
	local modal = papp.ui.lockPromptModal
	check(modal ~= nil and modal:IsShown(), "Clicking big + Add to Cart button opens Lock Guide popup")
	check(stripColors(modal.msgFs:GetText()) == "Do you want to lock the guide so crafts don't change on refresh?",
		"Lock Guide popup displays exact prompt question")

	-- Confirming "Lock Guide" locks Engineering and closes modal
	modal.lockBtn:Click("LeftButton")
	check(not modal:IsShown(), "Clicking Lock Guide hides popup")
	check(papp.isViewLocked("engineering"), "Engineering is now locked")
	check(btnText(papp.ui.pathLockBtn) == "Locked", "Locked button reads 'Locked'")
	check(papp.ui.pathLockBadge ~= nil and papp.ui.pathLockBadge:IsShown(), "Locked badge shown when locked")

	-- Refreshing with different AH prices / goal mode must NOT shift locked route
	local lockedRef = papp.lastPathResult
	profDB.goalMode = "ah_max"
	local solveCalls = 0
	local origSolve = MP.SolveProfessionPath
	MP.SolveProfessionPath = function(...)
		solveCalls = solveCalls + 1
		return origSolve(...)
	end
	app.refresh()
	MP.SolveProfessionPath = origSolve
	check(solveCalls == 0, "Locked view skips MP.SolveProfessionPath on refresh (got " .. tostring(solveCalls) .. ")")
	check(papp.lastPathResult == lockedRef, "Locked pathResult reference is preserved unchanged across refresh")

	-- Switching to Alchemy shows Alchemy unlocked; switching back to Engineering keeps Engineering locked
	profDB.selectedProf = "alchemy"
	MerchantMasterDB.profFilter = "alchemy"
	app.refresh()
	check(not papp.isViewLocked("alchemy"), "Lock is per-profession (Alchemy remains unlocked)")
	check(btnText(papp.ui.pathLockBtn) == "Lock View", "Button updates to 'Lock View' for unlocked Alchemy")

	profDB.selectedProf = "engineering"
	MerchantMasterDB.profFilter = "engineering"
	app.refresh()
	check(papp.isViewLocked("engineering"), "Engineering stays locked after switching professions")
	check(btnText(papp.ui.pathLockBtn) == "Locked", "Button returns to 'Locked' for Engineering")

	-- Clicking big + Add to Cart while already locked does NOT reopen popup
	app.clearUnifiedShoppingList()
	papp.ui.pathAddCartBtn:Click("LeftButton")
	drainTimers()
	check(not modal:IsShown(), "Popup does not re-open when guide is already locked")

	-- Clicking Lock button unlocks and resumes live recalculation
	papp.ui.pathLockBtn:Click("LeftButton")
	check(not papp.isViewLocked("engineering"), "Clicking Locked button unlocks Engineering")
	check(btnText(papp.ui.pathLockBtn) == "Lock View", "Button returns to 'Lock View' after unlocking")
	check(not (papp.ui.pathLockBadge and papp.ui.pathLockBadge:IsShown()), "Locked badge hidden after unlocking")

	app.clearUnifiedShoppingList()
end

-- 11. KPI Card 1 renamed to "Skill Filter" & Rank Training Milestones show Trainer Locations (0/75/150/225)
do
	check(stripColors(papp.ui.kpiCards[1].lbl:GetText()) == "Skill Filter",
		"KPI Card 1 title is 'Skill Filter', got " .. tostring(stripColors(papp.ui.kpiCards[1].lbl:GetText())))

	-- Verify MP.GetRankTrainerInfo covers all 9 ranked professions x 4 caps x both factions
	local rankedProfs = { "alchemy", "blacksmithing", "enchanting", "engineering", "leatherworking", "tailoring", "mining", "cooking", "firstaid" }
	for _, pk in ipairs(rankedProfs) do
		for _, cap in ipairs({ 75, 150, 225, 300 }) do
			for _, fac in ipairs({ "Alliance", "Horde" }) do
				local info = MP.GetRankTrainerInfo(pk, cap, fac)
				check(info ~= nil and type(info.short) == "string" and info.short ~= "" and type(info.detail) == "string" and info.detail ~= "",
					string.format("Trainer info present for %s cap %d (%s)", pk, cap, fac))
			end
		end
	end

	-- Verify Engineering 1-300 milestones include Expert (225) and Artisan (300) trainer locations in step name & metadata
	profDB.selectedProf = "engineering"
	profDB.profTargets.engineering = { from = 1, to = 300 }
	MerchantMasterDB.profFilter = "engineering"
	papp.activeBracket = "all"
	app.setTab("prof_path")
	drainTimers()

	local msByCap = {}
	for _, st in ipairs((papp.lastPathResult and papp.lastPathResult.steps) or {}) do
		if st.isMilestone and st.rankCap then
			msByCap[st.rankCap] = st
		end
	end
	check(msByCap[75] ~= nil and msByCap[75].name:find("Capital Cities", 1, true) ~= nil, "Engineering Apprentice milestone shows Capital Cities")
	check(msByCap[150] ~= nil and msByCap[150].name:find("Capital Cities", 1, true) ~= nil, "Engineering Journeyman milestone shows Capital Cities")
	check(msByCap[225] ~= nil and (msByCap[225].name:find("Orgrimmar", 1, true) ~= nil or msByCap[225].name:find("Ironforge", 1, true) ~= nil),
		"Engineering Expert milestone shows trainer city: " .. tostring(msByCap[225] and msByCap[225].name))
	check(msByCap[300] ~= nil and msByCap[300].name:find("Buzzek Bracketswing", 1, true) ~= nil and msByCap[300].name:find("Gadgetzan", 1, true) ~= nil,
		"Engineering Artisan milestone shows Buzzek Bracketswing, Gadgetzan: " .. tostring(msByCap[300] and msByCap[300].name))
end

-- 12. "Optimize for Me" button sets live skill as min filter, enables Use Owned Stock, unlocks, and refreshes
do
	check(papp.ui.pathOptimizeBtn ~= nil, "Optimize for Me button exists on pathHead")
	check(btnText(papp.ui.pathOptimizeBtn) == "Optimize for Me", "Button reads 'Optimize for Me'")

	profDB.selectedProf = "engineering"
	profDB.profTargets.engineering = { from = 1, to = 300 }
	profDB.useOwned = false
	MerchantMasterDB.profFilter = "engineering"
	papp.activeBracket = "apprentice"
	app.setTab("prof_path")
	drainTimers()
	papp.setViewLocked("engineering", true)
	check(papp.isViewLocked("engineering"), "Engineering locked prior to Optimize for Me")

	local origScan = MP.ScanPlayerProfessions
	MP.ScanPlayerProfessions = function()
		return { engineering = { learned = true, rank = 92, maxRank = 150 } }
	end
	papp.ui.pathOptimizeBtn:Click("LeftButton")
	drainTimers()
	MP.ScanPlayerProfessions = origScan

	check(profDB.profTargets.engineering.from == 92, "Optimize for Me sets skill filter start to live rank 92, got " .. tostring(profDB.profTargets.engineering.from))
	check(papp.ui.fromBox:GetText() == "92", "fromBox reflects live rank 92")
	check(profDB.useOwned == true, "Optimize for Me enables Use Owned Stock")
	check(papp.ui.ownedChk:GetChecked() == true, "ownedChk checkbox synced to checked")
	check(papp.activeBracket == "all", "Completed Apprentice bracket auto-switches to All when live skill is 92")
	check(not papp.isViewLocked("engineering"), "Optimize for Me unlocks locked view so route recomputes")
	check(papp.lastPathResult and papp.lastPathResult.startSkill == 92, "Recomputed path starts at skill 92")
end

-- 13. No auto-smelting without Mining & no 24h cooldown Transmute pricing in 1-300 Leveling
do
	-- Case A: Player has Engineering 225 + Alchemy 300, NO Mining
	local noMiningProfMap = { engineering = 225, alchemy = 300 }
	local smeltIronRec = nil
	for _, rec in ipairs(ns.RECIPES_BY_OUTPUT[3575] or {}) do
		if rec.prof == "mining" then smeltIronRec = rec break end
	end
	check(smeltIronRec ~= nil, "Found Smelt Iron recipe for Iron Bar (3575)")
	local sameP, canP = ns.GetRecipeCraftEligibility(smeltIronRec, noMiningProfMap, "engineering")
	check(sameP == false and canP == false, "Smelt Iron is NOT sameProf or craftable for Engineering without Mining")

	-- Shopping list for Iron Grenade (needs Iron Bar 3575) without Mining must default to Buy AH (not Smelt Iron Ore)
	local ironBarOpt = ns.GetItemCraftOption(3575, { parentProf = "engineering", profMap = noMiningProfMap, subCraftMode = "smart" })
	local ironRows = ns.BuildShoppingListRows({
		{ itemID = 3575, qty = 10, role = "Reagent", parentProf = "engineering" },
	}, { profMap = noMiningProfMap, subCraftMode = "smart" })
	local ironRow = ironRows and ironRows[1]
	check(ironRow ~= nil and ironRow.itemID == 3575 and ironRow.makeMyself == false,
		"Without Mining, Iron Bar defaults to Buy AH instead of auto-smelting Iron Ore")

	-- With Mining 225, Smelt Iron IS craftable
	local withMiningProfMap = { engineering = 225, mining = 225 }
	local _, canWithMining = ns.GetRecipeCraftEligibility(smeltIronRec, withMiningProfMap, "engineering")
	check(canWithMining == true, "With Mining 225, Smelt Iron is eligible for auto-smelt when cheaper")

	-- Gold Bar (3577) with Alchemy 300 (no Mining): Professor_Engine must NOT price Gold Power Core using 24h Transmute: Iron to Gold
	local origGetProfs = ns.GetPlayerProfessions
	ns.GetPlayerProfessions = function() return noMiningProfMap end
	local goldAH = ns.GetReagentUnitCost(3577)
	local gpcPath = MP.SolveProfessionPath("engineering", {
		startSkill = 150,
		targetSkill = 175,
		goalMode = "cheapest",
		subCraftMode = "smart",
		useOwned = false,
		liveProfs = { engineering = { learned = true, rank = 150, maxRank = 225 }, alchemy = { learned = true, rank = 300, maxRank = 300 } },
	})
	ns.GetPlayerProfessions = origGetProfs
	local gpcStep = nil
	for _, st in ipairs((gpcPath and gpcPath.steps) or {}) do
		if st.itemID == 10558 then gpcStep = st break end
	end
	if gpcStep and goldAH and goldAH > 0 then
		local goldRg = nil
		for _, rg in ipairs(gpcStep.reagentDetails or {}) do
			if rg.itemID == 3577 then goldRg = rg break end
		end
		check(goldRg ~= nil and goldRg.isSubCraft == false and goldRg.unitCost == goldAH,
			string.format("Gold Power Core prices Gold Bar at AH (%s) instead of 24h Transmute (%s)", tostring(goldAH), tostring(goldRg and goldRg.unitCost)))
	end
end

-- 11. Live WoW: Forever vendor sell/buy prices + Quick Look per-craft cost normalization
do
	-- 11a. Static catalog fallback reflects Nov 10, 2026 WoW: Forever Iron Grenade vendor nerf (500c -> 125c)
	check(ns.ITEM_VENDOR_SELL[4390] == 125 and MP.ITEM_INFO[4390].sell == 125,
		"Iron Grenade (4390) static fallback vendor sell updated to 125c (1s 25c)")

	-- 11b. Live C_Item.GetItemInfo overrides static MP.ITEM_INFO and ITEM_VENDOR_SELL (including 0c hotfixes)
	local origGetItemInfo = C_Item.GetItemInfo
	local origLiveSell = MerchantMasterDB.liveVendorSell
	local origInfoSell = MP.ITEM_INFO[4390].sell
	local origStaticSell = ns.ITEM_VENDOR_SELL[4390]
	MerchantMasterDB.liveVendorSell = {}
	MP.ITEM_INFO[4390].sell = 500
	ns.ITEM_VENDOR_SELL[4390] = 500

	C_Item.GetItemInfo = function(id)
		if id == 4390 then
			return "Iron Grenade", nil, 1, 35, 0, "Trade Goods", "Explosives", 10, "", 133709, 125, 7, 2, 0
		end
		return origGetItemInfo(id)
	end
	ns.ResetEval()
	ns.InvalidatePriceCache()
	ns.BeginEval()
	check(ns.GetVendorSellPrice(4390) == 125, "ns.GetVendorSellPrice prefers live C_Item.GetItemInfo (125c) over TSM/static (500c)")
	check(MP.GetVendorSell(4390) == 125, "MP.GetVendorSell prefers live C_Item.GetItemInfo (125c) over stale MP.ITEM_INFO (500c)")
	check(MerchantMasterDB.liveVendorSell[4390] == 125, "Live C_Item.GetItemInfo persists observed WoW: Forever sell price into liveVendorSell")

	-- Simulate /reload before client caches item: persisted liveVendorSell still beats stale TSM & static 500c
	C_Item.GetItemInfo = function(id)
		if id == 4390 then return nil end
		return origGetItemInfo(id)
	end
	ns.ResetEval()
	ns.InvalidatePriceCache()
	ns.BeginEval()
	check(ns.GetVendorSellPrice(4390) == 125 and MP.GetVendorSell(4390) == 125,
		"Persisted liveVendorSell (125c) beats stale TSM/static (500c) before async item load completes")

	-- Live 0c vendor price (unsellable hotfix) is honored as 0, never overwritten by stale 500c
	C_Item.GetItemInfo = function(id)
		if id == 4390 then
			return "Iron Grenade", nil, 1, 35, 0, "Trade Goods", "Explosives", 10, "", 133709, 0, 7, 2, 0
		end
		return origGetItemInfo(id)
	end
	ns.ResetEval()
	ns.InvalidatePriceCache()
	ns.BeginEval()
	check(ns.GetVendorSellPrice(4390) == 0 and MP.GetVendorSell(4390) == 0,
		"Live 0c vendor sell price is respected instead of falling back to stale 500c")

	-- GET_ITEM_INFO_RECEIVED refreshes liveVendorSell and clears stale uiPriceBank.vendorSell entry
	local bank = app.getUIPriceBank()
	bank.vendorSell[4390] = 500
	C_Item.GetItemInfo = function(id)
		if id == 4390 then
			return "Iron Grenade", nil, 1, 35, 0, "Trade Goods", "Explosives", 10, "", 133709, 125, 7, 2, 0
		end
		return origGetItemInfo(id)
	end
	for _, fr in ipairs(frames) do
		if fr._events and fr._events.GET_ITEM_INFO_RECEIVED and fr._scripts and fr._scripts.OnEvent then
			fr._scripts.OnEvent(fr, "GET_ITEM_INFO_RECEIVED", 4390, true)
		end
	end
	check(MerchantMasterDB.liveVendorSell[4390] == 125 and bank.vendorSell[4390] == nil,
		"GET_ITEM_INFO_RECEIVED syncs live WoW: Forever vendor sell (125c) and clears stale uiPriceBank.vendorSell")

	-- Restore sell mocks
	C_Item.GetItemInfo = origGetItemInfo
	MerchantMasterDB.liveVendorSell = origLiveSell
	MP.ITEM_INFO[4390].sell = origInfoSell
	ns.ITEM_VENDOR_SELL[4390] = origStaticSell
	ns.ResetEval()
	ns.InvalidatePriceCache()

	-- 11c. Live MERCHANT_SHOW vendor buy capture (unlimited reagents, limited scrolls, skip Favor/extended cost)
	local origNumItems = _G.GetMerchantNumItems
	local origMerchInfo = _G.GetMerchantItemInfo
	local origMerchLink = _G.GetMerchantItemLink
	local origMerchAPI = _G.C_MerchantFrame
	local origLiveBuy = MerchantMasterDB.liveVendorBuy
	local origLiveBuyGlob = MerchantMasterDB.liveVendorBuyGlobal
	MerchantMasterDB.liveVendorBuy = {}
	MerchantMasterDB.liveVendorBuyGlobal = {}
	_G.C_MerchantFrame = nil
	local mockShop = {
		{ id = 2320, price = 40, stack = 5, avail = -1, ext = false },   -- Coarse Thread: 8c/unit unlimited
		{ id = 3575, price = 100, stack = 1, avail = 1, ext = false },   -- Iron Bar: limited stock (1) -> must NOT spoof infinite reagent
		{ id = 16041, price = 18000, stack = 1, avail = 1, ext = false },-- Limited vendor schematic -> allowed for recipe scroll buy
		{ id = 2321, price = 999, stack = 1, avail = -1, ext = true },   -- Extended/Favor item -> must be skipped
	}
	_G.GetMerchantNumItems = function() return #mockShop end
	_G.GetMerchantItemInfo = function(slot)
		local m = mockShop[slot]
		return "Item", 134400, m.price, m.stack, m.avail, true, true, m.ext
	end
	_G.GetMerchantItemLink = function(slot) return "|cffffffff|Hitem:" .. tostring(mockShop[slot].id) .. "::::::::60:::::|h[Item]|h|r" end
	local capturedCount = ns.CaptureMerchantVendorPrices()
	check(capturedCount == 3, "CaptureMerchantVendorPrices captures 3 copper items and skips extended/Favor item (got " .. tostring(capturedCount) .. ")")
	local threadPrice, threadLive = ns.GetVendorBuyPrice(2320, 10, false)
	check(threadPrice == 8 and threadLive == true, "Live unlimited merchant unit price (40c / 5 = 8c) overrides static 10c")
	local limReagPrice = ns.GetVendorBuyPrice(3575, nil, false)
	check(limReagPrice == nil, "Limited-stock non-vendor item (Iron Bar, avail=1) does NOT spoof infinite vendor reagent price")
	local limScrollPrice, limScrollLive = ns.GetRecipeVendorBuyPrice(16041, 20000)
	check(limScrollPrice == 18000 and limScrollLive == true, "Limited-stock vendor schematic (avail=1) uses live observed 1g 80s price")
	local skipExtPrice, skipExtLive = ns.GetVendorBuyPrice(2321, 100, false)
	check(skipExtPrice == 100 and skipExtLive == false, "Extended-cost/Favor merchant entry does not overwrite copper vendor buy price")

	-- Restore merchant mocks
	_G.GetMerchantNumItems = origNumItems
	_G.GetMerchantItemInfo = origMerchInfo
	_G.GetMerchantItemLink = origMerchLink
	_G.C_MerchantFrame = origMerchAPI
	MerchantMasterDB.liveVendorBuy = origLiveBuy
	MerchantMasterDB.liveVendorBuyGlobal = origLiveBuyGlob
	ns.ResetEval()
	ns.InvalidatePriceCache()

	-- 11d. Quick Look buildRecipeQuickLookRow must NOT triple-count Professor per-craft grossPerCraft/profitCraft or mutate Browse row
	local igRec = nil
	for _, r in ipairs(ns.RECIPES) do
		if r.outputItemID == 4390 then igRec = r break end
	end
	check(igRec ~= nil and (igRec.numMade or 1) == 3, "Found Iron Grenade recipe (numMade=3)")
	local browseRow = {
		prof = "engineering",
		spellID = igRec.spellID,
		itemID = 4390,
		name = "Iron Grenade",
		craftCost = 875,
		profitCraft = -420,
		ev = { grossPerCraft = 875, ahGrossUnit = 160, vendorUnit = 125 },
	}
	local qlRow = app.buildRecipeQuickLookRow(browseRow)
	check(qlRow ~= nil and qlRow ~= browseRow, "buildRecipeQuickLookRow returns clean view copy without mutating source row")
	check(browseRow.craftCost == 875, "Original Professor Browse row craftCost (875c per craft) remains unmutated")
	local qlCraftPer3 = qlRow.craftCost and math.floor(qlRow.craftCost * 3 + 0.5) or nil
	check(qlCraftPer3 ~= nil and qlCraftPer3 < 1500,
		"Quick Look Craft cost (3x) is per-craft (~8s 75c), NOT triple-counted 26s 25c (got " .. tostring(qlCraftPer3) .. ")")
	local pathStep = {
		prof = "engineering",
		spellID = igRec.spellID,
		itemID = 4390,
		name = "Iron Grenade",
		ev = { grossPerCraft = 875, ahGrossUnit = 160, vendorUnit = 125 },
	}
	local qlPath = app.buildRecipeQuickLookRow(pathStep)
	local qlPathPer3 = qlPath and qlPath.craftCost and math.floor(qlPath.craftCost * 3 + 0.5) or nil
	check(qlPath ~= nil and qlPathPer3 ~= nil and qlPathPer3 < 1500 and pathStep.craftCost == nil,
		"Path step Quick Look normalizes ev.grossPerCraft to per-unit without mutating stepObj (3x=" .. tostring(qlPathPer3) .. ")")
end

-- 12. Persisted Lock across /reload, Reset Filters unlock, AH/Vendor/Sell Browse & Path columns,
--     Bracket-aware Auctionator/Buyer dispatch & Live Color Clamping
do
	-- 12a. Browse 14-col AH, Vendor, Sell layout & unlisted AH '-'
	check(MP.BROWSE_COLS[8].label == "AH" and MP.BROWSE_COLS[9].label == "Vendor" and MP.BROWSE_COLS[10].label == "Sell",
		"Browse columns 8-10 are AH, Vendor, and Sell")
	MerchantMasterDB.profFilter = "alchemy"
	_G.MerchantProfessorAPI.SelectProfession("alchemy")
	app.setTab("prof_path")
	papp.resetFilters()
	papp.sortState.browse = { col = "req", asc = true }
	MP.GetDB().recipeFilter = "trainer_vendor"
	local testAlchID = nil
	for _, r in ipairs(MP.RECIPES.alchemy or {}) do
		if (r.i or 0) > 0 and not r.ench and not r.bop then testAlchID = r.i break end
	end
	check(testAlchID ~= nil, "Found tradeable Alchemy output item for Browse test")
	app.setTab("prof_browse")
	local origMkt = ns.GetItemMarketPrice
	local origList = ns.GetNumListed
	ns.GetItemMarketPrice = function(id)
		if id == testAlchID then return nil, nil end
		return origMkt(id)
	end
	ns.GetNumListed = function(id)
		if id == testAlchID then return 0 end
		return origList(id)
	end
	app.refresh()
	local targetRowData = nil
	for _, r in ipairs(papp.lastBrowseRows or {}) do
		if r.itemID == testAlchID then targetRowData = r break end
	end
	check(targetRowData ~= nil and targetRowData.ahUnit == nil,
		"Unlisted Alchemy item in Browse model sets ahUnit == nil (id=" .. tostring(testAlchID) .. ", rows=" .. tostring(#(papp.lastBrowseRows or {})) .. ")")
	papp.ui.browseTable.setRows({ targetRowData })
	local minorRow = nil
	papp.ui.browseTable.forEachRow(function(rf)
		if rf.data and rf.data.itemID == testAlchID then minorRow = rf end
	end)
	check(minorRow ~= nil, "Found rendered unlisted Alchemy row in browseTable")
	check(stripColors(minorRow.cells[8]:GetText()) == "-", "Unlisted Browse item shows '-' in AH column")
	ns.GetItemMarketPrice = origMkt
	ns.GetNumListed = origList

	-- 12b. Persisted Lock across /reload & Reset Filters unlock (preserving Option A useOwned = false)
	app.setTab("prof_path")
	_G.MerchantProfessorAPI.SelectProfession("alchemy")
	app.refresh()
	papp.setViewLocked("alchemy", true)
	check(papp.isViewLocked("alchemy"), "Alchemy route locked cleanly")
	-- Simulate /reload wiping runtime memory
	papp.lockedRoutes = {}
	app.refresh()
	check(papp.isViewLocked("alchemy") and papp.getLockedSnapshot("alchemy") ~= nil,
		"Lock state rehydrates across simulated /reload from lockedRoutesByChar")
	check(btnText(papp.ui.pathLockBtn) == "Locked", "Lock button shows 'Locked' after rehydration")

	papp.resetFilters()
	check(not papp.isViewLocked("alchemy"), "Reset Filters unlocks active locked profession")
	check(MP.GetDB().useOwned == false, "Option A: Reset Filters leaves db.useOwned == false")

	-- 12c. Bracket-aware sendShoppingToBuyer
	local capturedTitle, capturedRows = nil, nil
	local origOpenBuyer = app.openCartBuyer
	app.openCartBuyer = function(rows, title)
		capturedRows, capturedTitle = rows, title
		return true
	end
	app.refresh()
	papp.activeBracket = "apprentice" -- 1-75
	local okApp = papp.sendShoppingToBuyer()
	local countApp = capturedRows and #capturedRows or 0
	papp.activeBracket = "all"
	local okAll = papp.sendShoppingToBuyer()
	local countAll = capturedRows and #capturedRows or 0
	app.openCartBuyer = origOpenBuyer
	check(okAll and countAll >= countApp and (okApp or countApp == 0),
		string.format("Bracket-aware shopping send respects active bracket (1-75=%d <= all=%d)", countApp, countAll))

	-- 12d. Live TradeSkill scan records color clamping
	local tsRec = MP.RECIPES.alchemy and MP.RECIPES.alchemy[1]
	check(tsRec ~= nil and tsRec.s ~= nil, "Found sample Alchemy recipe for live scan test")
	local origNumTS, origInfoTS, origLineTS = _G.GetNumTradeSkills, _G.GetTradeSkillInfo, _G.GetTradeSkillLine
	local origPlayerProfs, origLiveProfs, origModernTS = ns.GetPlayerProfessions, ns.GetLivePlayerProfessions, _G.C_TradeSkillUI
	ns.GetPlayerProfessions = function() return { alchemy = 120 } end
	ns.GetLivePlayerProfessions = function() return { alchemy = 120 } end
	_G.C_TradeSkillUI = nil
	_G.GetTradeSkillLine = function() return "Alchemy", 120 end
	_G.GetNumTradeSkills = function() return 1 end
	_G.GetTradeSkillInfo = function() return tsRec.n, "trivial" end
	papp.cacheOpenTradeSkills()
	_G.GetNumTradeSkills, _G.GetTradeSkillInfo, _G.GetTradeSkillLine = origNumTS, origInfoTS, origLineTS
	ns.GetPlayerProfessions, ns.GetLivePlayerProfessions, _G.C_TradeSkillUI = origPlayerProfs, origLiveProfs, origModernTS
	local pdb2 = MP.GetDB()
	check(pdb2.liveThresholds and pdb2.liveThresholds[tsRec.s] and (pdb2.liveThresholds[tsRec.s].maxGr or 999) <= 120,
		"cacheOpenTradeSkills records live color bounds via MP.RecordLiveRecipeColor")
	if pdb2.liveThresholds then pdb2.liveThresholds[tsRec.s] = nil end

	-- 12e. optimizeForMe invokes trainer/tradeskill scanners and refreshProfessor syncs deRecoveryChk
	local trainerChecks = 0
	local origCTFrame = _G.ClassTrainerFrame
	local origNumTrn = _G.GetNumTrainerServices
	_G.ClassTrainerFrame = { IsShown = function() return true end }
	_G.GetNumTrainerServices = function()
		trainerChecks = trainerChecks + 1
		return 0
	end
	papp.optimizeForMe("alchemy")
	_G.ClassTrainerFrame = origCTFrame
	_G.GetNumTrainerServices = origNumTrn
	check(trainerChecks > 0, "papp.optimizeForMe invokes open trainer cost scanner (checks=" .. tostring(trainerChecks) .. ")")

	local origDE = pdb2.useDisenchantRecovery
	pdb2.useDisenchantRecovery = true
	app.refresh()
	if papp.ui.deRecoveryChk and papp.ui.deRecoveryChk.GetChecked then
		check(papp.ui.deRecoveryChk:GetChecked() == true, "refreshProfessor syncs deRecoveryChk to db.useDisenchantRecovery=true")
	end
	pdb2.useDisenchantRecovery = false
	app.refresh()
	if papp.ui.deRecoveryChk and papp.ui.deRecoveryChk.GetChecked then
		check(papp.ui.deRecoveryChk:GetChecked() == false, "refreshProfessor syncs deRecoveryChk to db.useDisenchantRecovery=false")
	end
	pdb2.useDisenchantRecovery = origDE

	-- 12f. UIUX-22 / UIUX-23 / UIUX-38 / TRIAGE-SEAM-12
	papp.ui.pathTable.updateHeaders()
	local activeHdrTxt = papp.ui.pathTable.hdrBtns[2] and papp.ui.pathTable.hdrBtns[2].fs and papp.ui.pathTable.hdrBtns[2].fs:GetText() or ""
	check(activeHdrTxt:find(":%d+:%d+:%d+|t") ~= nil,
		"UIUX-22: active Professor sort chevron embeds :r:g:b tint for Light Mode visibility")

	papp.ui.pathTable.setRows({})
	check(papp.ui.pathTable.emptyFs ~= nil and papp.ui.pathTable.emptyFs:IsShown(),
		"UIUX-22: Professor table shows emptyFs when 0 rows")

	app.setTab("prof_shop")
	check(papp.ui.profPillBar ~= nil and papp.ui.profPillBar:GetParent() == papp.ui.body and papp.ui.profPillBar:GetParent() ~= papp.ui.pathView,
		"UIUX-38: profPillBar is parented to profBody so it stays visible across Path, Leveling List, and Browse")
	check(papp.ui.shopResetBtn ~= nil and btnText(papp.ui.shopResetBtn) == "Reset Filters",
		"UIUX-38: shopResetBtn preserves 'Reset Filters' label across compact widths")

	local origFrom = papp.ui.fromBox:GetText()
	papp.ui.fromBox:SetText("999")
	local onEsc = papp.ui.fromBox:GetScript("OnEscapePressed")
	check(type(onEsc) == "function", "UIUX-38: fromBox registers OnEscapePressed")
	if onEsc then onEsc(papp.ui.fromBox) end
	check(papp.ui.fromBox:GetText() == origFrom,
		"UIUX-38: fromBox OnEscapePressed restores saved bound (" .. tostring(origFrom) .. ")")

	local okSlashNum = pcall(SlashCmdList.MERCHANTPROFESSOR, 123)
	check(okSlashNum, "TRIAGE-SEAM-12: SlashCmdList.MERCHANTPROFESSOR guards non-string arguments")

	-- 12g. Cycle 3 (#601 / #578 Theme consolidation & #640 SetShiftMode narrow guard)
	app.setTab("prof_path")
	local origPW = papp.ui.pathView and papp.ui.pathView.GetWidth and papp.ui.pathView:GetWidth() or 100
	if papp.ui.pathView and papp.ui.pathView.SetWidth then
		papp.ui.pathView:SetWidth(960)
		papp.SetShiftMode(true)
		check(papp.ui.pathShiftBadge ~= nil and not papp.ui.pathShiftBadge:IsShown(),
			"#640: SetShiftMode(true) keeps pathShiftBadge hidden when pw < 1040")
		papp.ui.pathView:SetWidth(1200)
		papp.layoutProfessorBars()
		check(papp.ui.pathShiftBadge ~= nil and papp.ui.pathShiftBadge:IsShown(),
			"#640: layoutProfessorBars restores pathShiftBadge when widened >= 1040 while Shift active")
		papp.SetShiftMode(false)
		check(papp.ui.pathShiftBadge ~= nil and not papp.ui.pathShiftBadge:IsShown(),
			"#640: SetShiftMode(false) hides pathShiftBadge cleanly")
		papp.ui.pathView:SetWidth(origPW)
		papp.layoutProfessorBars()
	end
	local sbTestHolder = CreateFrame("Frame", nil, app.panel)
	sbTestHolder:SetSize(200, 120)
	local sbTest = papp._micro.createLightScrollbar(sbTestHolder, function() end, function() end, 28)
	check(sbTest ~= nil and sbTest:Update(0, 10, 5, false) == false and sbTest:Update(0, 5, 20, false) == true,
		"#601: papp._micro.createLightScrollbar delegates cleanly to Theme.CreateLightScrollbar")

	-- 12h. Cycle 4 (UIUX-54: UI_Console console_ui / console_currency fixed_4g meta + 960x540 geometry)
	if ns.UIConsole and ns.UIConsole._state and ns.Theme and ns.Theme.SetCurrencySectionConfig then
		local prevGlobal = ns.Theme.GetCurrencySectionState and ns.Theme.GetCurrencySectionState("global")
		local prevFmt = prevGlobal and prevGlobal.formatMode or "compact"
		app.panel:Show()
		app.setTab("console_ui")
		local cs = ns.UIConsole._state
		local uv = cs.uiView
		check(uv ~= nil and uv.vscroll ~= nil, "UIUX-54: console_ui builds vscroll")
		if uv then
			ns.Theme.SetCurrencySectionConfig("global", { formatMode = "fixed_4g" })
			uv.renderPreview()
			local meta = uv.pMetaFs and uv.pMetaFs:GetText() or ""
			check(meta:find("Price: fixed_4g", 1, true) ~= nil,
				"UIUX-54: console_ui preview meta reflects global formatMode (got " .. tostring(meta) .. ")")
			uv.leftCard:SetHeight(352)
			uv.miniWin:SetWidth(224)
			uv.layout()
			check(not uv.miniSide:IsShown() and not uv.miniToolbar.statFs:IsShown() and not uv.tblHeaders[2]:IsShown()
				and not uv.uiNote:IsShown() and uv.vscroll.maxOff > 0,
				"UIUX-54: console_ui collapses miniSide/Cost/stat/uiNote and enables leftCard vscroll at 960x540")
			uv.vscroll.scrollBy(-1)
			local _, _, _, _, yScrolled = uv.resetPosBtn:GetPoint(1)
			check(yScrolled == -444 + uv.vscroll.offset,
				"UIUX-54: console_ui leftCard vscroll shifts resetPosBtn upward cleanly")
			check(uv.minStyleBtns ~= nil and uv.minStyleBtns.strip ~= nil and uv.minStyleBtns.pill ~= nil,
				"Minimized HUD Style selector mounted cleanly inside console_ui")
			uv.minStyleBtns.pill:GetScript("OnEnter")(uv.minStyleBtns.pill)
			check(uv.pMetaFs and (uv.pMetaFs:GetText() or ""):find("Pill 512x48", 1, true) ~= nil
				and uv.pFooterFs and (uv.pFooterFs:GetText() or ""):find("Today's Profit", 1, true) ~= nil,
				"Hovering Pill HUD Style updates preview meta and Today's Profit footer caption")
			uv.minStyleBtns.pill:GetScript("OnLeave")(uv.minStyleBtns.pill)
			uv.leftCard:SetHeight(560)
			uv.miniWin:SetWidth(480)
			uv.layout()
			check(uv.miniSide:IsShown() and uv.tblHeaders[2]:IsShown() and uv.uiNote:IsShown() and uv.vscroll.maxOff == 0,
				"UIUX-54: console_ui restores full miniWin & clears vscroll when widened")
		end
		app.setTab("console_currency")
		local cv = cs.currencyView
		check(cv ~= nil and cv.vscroll ~= nil, "UIUX-54: console_currency builds vscroll")
		if cv then
			cv.leftCard:SetHeight(352)
			cv.layout()
			local rp1, _, _, _, ry1 = cv.resetSectionBtn:GetPoint(1)
			check(cv.vscroll.maxOff > 0 and rp1 == "TOPLEFT" and ry1 == -452,
				"UIUX-54: console_currency re-anchors reset footer into vertical scroll flow at 540px")
			cv.selectSection("global")
			cv.vscroll.scrollBy(-1)
			local ap, aRel, arp, ax, ay = cv.applyGroupBtn:GetPoint(1)
			local _, _, _, _, iy = cv.inheritBtn:GetPoint(1)
			check(ap == "TOPLEFT" and aRel == cv.inheritBtn and arp == "TOPLEFT" and ax == 0 and ay == 0 and iy == -142 + cv.vscroll.offset,
				"Cycle 5 (#754): console_currency global applyGroupBtn anchors to inheritBtn and tracks cv.vscroll")
			cv.leftCard:SetHeight(600)
			cv.layout()
			local rp2, _, _, _, ry2 = cv.resetSectionBtn:GetPoint(1)
			check(cv.vscroll.maxOff == 0 and rp2 == "BOTTOMLEFT" and ry2 == 14,
				"UIUX-54: console_currency restores BOTTOMLEFT reset footer at tall heights")
		end
		ns.Theme.SetCurrencySectionConfig("global", { formatMode = prevFmt })
		app.setTab("prof_path")
	end
end

-- Regression: 1-300 Leveling Filters popover parents directly to UIParent above catcher & keeps all controls/children clickable
do
	local db = ns.GetProfessorDB()
	local prevTab = app.activeTab
	local prevShown = app.panel:IsShown()
	local prevOwned = db.useOwned
	local prevDE = db.useDisenchantRecovery

	app.panel:Show()
	app.setTab("prof_path")
	local pop = app.ui.sidebarOptionsHost
	check(pop:GetParent() == UIParent and pop._catcher == nil,
		"Filters popover parents directly to UIParent with no blocking catcher (CORE-006)")

	papp.ui.pathFiltersBtn:Click("LeftButton")
	check(pop:IsShown(), "1-300 Filters opens popover")
	check(pop:GetFrameLevel() >= 60,
		"Filters popover sits on elevated DIALOG frame level")

	local shownControls = {
		papp.ui.scanRow, papp.ui.boundsRow, papp.ui.charLvBtn, papp.ui.overtimeBtn,
		papp.ui.goalBtn, papp.ui.recFilterBtn, papp.ui.horizonBtn, papp.ui.ownedChk,
		papp.ui.deRecoveryChk, app.ui.subCraftBtn,
	}
	for idx, w in ipairs(shownControls) do
		check(w ~= nil and w:IsShown() and w:GetParent() == pop and w:GetFrameLevel() > pop:GetFrameLevel(),
			"Professor filter control #" .. idx .. " is shown, parented to popover, and stacked above popover")
	end
	for _, pair in ipairs({
		{ papp.ui.scanBtn, papp.ui.scanRow },
		{ papp.ui.fullBtn, papp.ui.scanRow },
		{ papp.ui.fromBox, papp.ui.boundsRow },
		{ papp.ui.toBox, papp.ui.boundsRow },
	}) do
		local child, rowParent = pair[1], pair[2]
		check(child ~= nil and child:IsShown() and child:GetParent() == rowParent
			and (not pop.GetChildren or child:GetFrameLevel() > pop:GetFrameLevel()),
			"Nested Professor filter widget is shown under its popover row")
	end

	-- Verify controls respond to clicks while Filters popover is open
	db.useOwned = true
	papp.ui.ownedChk:SetChecked(false)
	papp.ui.ownedChk:Click("LeftButton")
	check(db.useOwned == false, "Use Owned Stock checkbox toggles cleanly inside Filters popover")

	db.useDisenchantRecovery = false
	papp.ui.deRecoveryChk:SetChecked(true)
	papp.ui.deRecoveryChk:Click("LeftButton")
	check(db.useDisenchantRecovery == true, "Include DE Recovery checkbox toggles cleanly inside Filters popover")

	local curProf = db.selectedProf or "alchemy"
	papp.ui.fromBox:SetText("150")
	papp.ui.fromBox:GetScript("OnEnterPressed")(papp.ui.fromBox)
	papp.ui.fullBtn:Click("LeftButton")
	local expectedStart = (MP.PROFESSIONS[curProf] and MP.PROFESSIONS[curProf].defaultStart) or 1
	check(papp.ui.fromBox:GetText() == tostring(expectedStart) and papp.ui.toBox:GetText() == "300",
		"1-300 button resets skill bounds cleanly inside Filters popover")

	-- Hiding MerchantMaster panel hides Filters popover too
	app.panel:Hide()
	check(not pop:IsShown(),
		"Hiding main MerchantMaster panel also closes Filters popover")

	db.useOwned = prevOwned
	db.useDisenchantRecovery = prevDE
	if prevShown then app.panel:Show() end
	app.setTab(prevTab or "prof_path")
end

-- Cycle 2 Regressions: Professor _G slash globals (0 SETGLOBAL) and scanBtn HookScript tooltip
do
	check(_G.SLASH_MERCHANTPROFESSOR1 == "/mp" and _G.SLASH_MERCHANTPROFESSOR2 == "/prof"
		and _G.SLASH_MERCHANTPROFESSOR3 == "/professor" and _G.SLASH_MERCHANTPROFESSOR4 == "/merchantprofessor",
		"Professor slash command globals registered cleanly via _G")
	local scanBtn = papp.ui and papp.ui.scanBtn
	check(scanBtn ~= nil and type(scanBtn:GetScript("OnEnter")) == "function" and type(scanBtn:GetScript("OnLeave")) == "function",
		"Professor scanBtn exposes hooked OnEnter/OnLeave tooltip scripts")
	scanBtn:GetScript("OnEnter")(scanBtn)
	check(GameTooltip:IsShown() and GameTooltip._lines and GameTooltip._lines[1] == "Scan Trainer, Character Skill & Legacy Perks",
		"Professor scanBtn OnEnter shows Scan Trainer tooltip")
	scanBtn:GetScript("OnLeave")(scanBtn)
	check(not GameTooltip:IsShown(), "Professor scanBtn OnLeave hides tooltip")
end

-- Wave 1 Regressions: Browse skips SolveProfessionPath & syncShopping, reuses liveProfs, monotonic cache, guarded _layoutDirty
do
	local origSolve = MP.SolveProfessionPath
	local origScanProfs = MP.ScanPlayerProfessions
	local origSetActiveShop = app.setActiveShoppingList
	local solveCalls, scanCalls, shopSyncCalls = 0, 0, 0
	MP.SolveProfessionPath = function(...)
		solveCalls = solveCalls + 1
		return origSolve(...)
	end
	MP.ScanPlayerProfessions = function(...)
		scanCalls = scanCalls + 1
		return origScanProfs(...)
	end
	app.setActiveShoppingList = function(...)
		shopSyncCalls = shopSyncCalls + 1
		return origSetActiveShop(...)
	end
	app.setTab("prof_browse")
	solveCalls, scanCalls, shopSyncCalls = 0, 0, 0
	app.refresh()
	check(solveCalls == 0, "prof_browse refresh skips MP.SolveProfessionPath (calls=" .. tostring(solveCalls) .. ")")
	check(shopSyncCalls == 0, "prof_browse refresh skips syncProfessorActiveShoppingList (calls=" .. tostring(shopSyncCalls) .. ")")
	check(scanCalls == 1, "prof_browse refresh reuses liveProfs with a single ScanPlayerProfessions call (calls=" .. tostring(scanCalls) .. ")")
	local cachedRowsRef = papp._browseCache and papp._browseCache.rows
	check(type(cachedRowsRef) == "table" and #cachedRowsRef > 0, "prof_browse populates _browseCache")
	app.refresh()
	check(papp._browseCache and papp._browseCache.rows == cachedRowsRef,
		"Repeated prof_browse refresh hits _browseCache cleanly")
	MP.SolveProfessionPath = origSolve
	MP.ScanPlayerProfessions = origScanProfs
	app.setActiveShoppingList = origSetActiveShop

	-- Guard pt._layoutDirty on unchanged width/columns
	app.setTab("prof_path")
	local pt = papp.ui.pathTable
	papp.layoutDetailPane()
	pt._layoutDirty = nil
	local origLayoutTable = ns.Window.LayoutTable
	local dirtyOnSecond = nil
	ns.Window.LayoutTable = function(tbl, ...)
		if tbl == pt then dirtyOnSecond = tbl._layoutDirty end
		return origLayoutTable(tbl, ...)
	end
	papp.layoutDetailPane()
	ns.Window.LayoutTable = origLayoutTable
	check(dirtyOnSecond ~= true, "layoutDetailPane does not set pt._layoutDirty when width and columns are unchanged")

	-- Round-2 Regressions: prof_browse/prof_shop LayoutTable, bracketBar 1036px single-row, browseCacheKey outlierPrices/rewards, dead code
	check(papp.selectedStepData == nil and MP.SHOP_COLS == nil,
		"R2: dead symbols papp.selectedStepData and MP.SHOP_COLS are removed")

	-- bracketBar single-row at 1036px Baron content width, wraps below 1020px
	local origBodyW = papp.ui.body.GetWidth
	papp.ui.body.GetWidth = function() return 1036 end
	local topAt1036 = papp.layoutProfessorBars()
	check(topAt1036 == -34 and papp.ui.bracketBar:GetHeight() == 28,
		"R2: bracketBar stays single-row (28px) at Baron 1036px content width (got h=" .. tostring(papp.ui.bracketBar:GetHeight()) .. ")")
	papp.ui.body.GetWidth = function() return 1010 end
	local topAt1010 = papp.layoutProfessorBars()
	check(topAt1010 == -64 and papp.ui.bracketBar:GetHeight() == 58,
		"R2: bracketBar wraps cleanly (58px) below 1020px (got h=" .. tostring(papp.ui.bracketBar:GetHeight()) .. ")")
	papp.ui.body.GetWidth = origBodyW

	-- professorProvider.layout lays out browseTable and shopTable at 1018px without overflow
	app.setTab("prof_browse")
	local bt = papp.ui.browseTable
	local origBvW = papp.ui.browseView.GetWidth
	local origBSbW = bt.scrollBox and bt.scrollBox.GetWidth
	papp.ui.browseView.GetWidth = function() return 1036 end
	if bt.scrollBox then bt.scrollBox.GetWidth = function() return 1018 end end
	bt._lastLayoutW = nil
	app.professorProvider.layout()
	local bLast = #bt.columns
	local bRight = (bt.colX[bLast] or 0) + (bt.columns[bLast].width or 0)
	check(bt._lastLayoutW == 1018 and bRight <= 1018,
		"R2: prof_browse Window.LayoutTable fits within 1018px Baron scrollBox (lastW=" .. tostring(bt._lastLayoutW) .. " lastRight=" .. tostring(bRight) .. ")")
	papp.ui.browseView.GetWidth = origBvW
	if bt.scrollBox then bt.scrollBox.GetWidth = origBSbW end

	app.setTab("prof_shop")
	local st = papp.ui.shopTable
	local origSvW = papp.ui.shopView.GetWidth
	local origSSbW = st.scrollBox and st.scrollBox.GetWidth
	papp.ui.shopView.GetWidth = function() return 1036 end
	if st.scrollBox then st.scrollBox.GetWidth = function() return 1018 end end
	st._lastLayoutW = nil
	app.professorProvider.layout()
	local sLast = #st.columns
	local sRight = (st.colX[sLast] or 0) + (st.columns[sLast].width or 0)
	check(st._lastLayoutW == 1018 and sRight <= 1018,
		"R2: prof_shop Window.LayoutTable fits within 1018px Baron scrollBox (lastW=" .. tostring(st._lastLayoutW) .. " lastRight=" .. tostring(sRight) .. ")")
	papp.ui.shopView.GetWidth = origSvW
	if st.scrollBox then st.scrollBox.GetWidth = origSSbW end

	-- browseCacheKey invalidates on MerchantMasterDB.outlierPrices and MerchantMasterDB.rewards changes
	app.setTab("prof_browse")
	app.refresh()
	local rowsBeforeOutlier = papp._browseCache and papp._browseCache.rows
	local savedOutliers = MerchantMasterDB.outlierPrices
	local savedRewards = MerchantMasterDB.rewards
	MerchantMasterDB.outlierPrices = { [999999] = 12345 }
	app.refresh()
	local rowsAfterOutlier = papp._browseCache and papp._browseCache.rows
	check(rowsAfterOutlier ~= nil and rowsAfterOutlier ~= rowsBeforeOutlier,
		"R2: prof_browse _browseCache invalidates when MerchantMasterDB.outlierPrices mutates")
	MerchantMasterDB.rewards = { ["Tier 1"] = { ["Uncommon"] = { tokens = 77, copper = 500 } } }
	app.refresh()
	local rowsAfterRewards = papp._browseCache and papp._browseCache.rows
	check(rowsAfterRewards ~= nil and rowsAfterRewards ~= rowsAfterOutlier,
		"R2: prof_browse _browseCache invalidates when MerchantMasterDB.rewards mutates")
	MerchantMasterDB.outlierPrices = savedOutliers
	MerchantMasterDB.rewards = savedRewards
end

-- 15. Cycle 3 Audit fixes (#15 visibility-gated MODIFIER_STATE_CHANGED + #16 async prof_path UI continuation)
do
	-- 15a. MODIFIER_STATE_CHANGED registered ONLY while profBody is visible (OnShow registers, OnHide unregisters)
	app.panel:Show()
	app.setTab("prof_path")
	local profBody = papp.ui.body
	check(profBody._events and profBody._events["MODIFIER_STATE_CHANGED"] == true,
		"C3 #15: profBody registers MODIFIER_STATE_CHANGED while visible on prof_path")

	app.setTab("recipes")
	check(not (profBody._events and profBody._events["MODIFIER_STATE_CHANGED"]),
		"C3 #15: profBody unregisters MODIFIER_STATE_CHANGED on OnHide when switching away from Professor")

	-- Firing MODIFIER_STATE_CHANGED while hidden must not activate ShiftMode
	shiftHeld = true
	if profBody._scripts and profBody._scripts.OnEvent then
		profBody._scripts.OnEvent(profBody, "MODIFIER_STATE_CHANGED")
	end
	check(papp.shiftActive ~= true, "C3 #15: MODIFIER_STATE_CHANGED while hidden does not trigger SetShiftMode")

	-- Re-showing profBody re-registers MODIFIER_STATE_CHANGED and syncs currently held Shift state
	app.setTab("prof_path")
	check(profBody._events and profBody._events["MODIFIER_STATE_CHANGED"] == true,
		"C3 #15: profBody re-registers MODIFIER_STATE_CHANGED on OnShow")
	check(papp.shiftActive == true, "C3 #15: OnShow syncs active Shift key state immediately")

	-- Hiding main panel also unregisters MODIFIER_STATE_CHANGED & resets Shift mode
	app.panel:Hide()
	check(not (profBody._events and profBody._events["MODIFIER_STATE_CHANGED"]),
		"C3 #15: Hiding main panel unregisters profBody MODIFIER_STATE_CHANGED")
	check(papp.shiftActive ~= true, "C3 #15: Hiding main panel resets shiftActive to false")
	shiftHeld = false
	app.panel:Show()
	app.setTab("prof_path")

	-- 15b. Cold prof_path with queued C_Timer.After solves incrementally without extra app.refresh calls
	MP.InvalidateSolveCache()
	profDB.selectedProf = "tailoring"
	profDB.profTargets.tailoring = { from = 1, to = 300 }
	MerchantMasterDB.profFilter = "tailoring"
	local origAfter = _G.C_Timer.After
	local origProfStop = _G.debugprofilestop
	local qP = {}
	_G.C_Timer.After = function(_, cb) qP[#qP + 1] = cb end
	_G.debugprofilestop = function() return os.clock() * 1000 end
	local extraRefresh = 0
	local origRef = app.refresh
	app.refresh = function(...) extraRefresh = extraRefresh + 1; return origRef(...) end
	app.refresh()
	local sliceTicks = 0
	while #qP > 0 and sliceTicks < 300 do
		sliceTicks = sliceTicks + 1
		table.remove(qP, 1)()
	end
	app.refresh = origRef
	_G.C_Timer.After = origAfter
	_G.debugprofilestop = origProfStop
	check(sliceTicks >= 1 and extraRefresh == 1,
		string.format("C3 #16: prof_path async UI solve completes across %d queued ticks with 0 extra app.refresh calls (refreshes=%d)",
			sliceTicks, extraRefresh))
	check(papp.lastPathResult and papp.lastPathResult.profKey == "tailoring" and #(papp.lastPathResult.steps or {}) > 0,
		"C3 #16: prof_path async UI solve populates lastPathResult and steps for tailoring")
end

-- Phase-1 P0 Regressions: AH-003, AH-014, AH-015, AH-016 (UI), AH-023 (UI_DisenchantHelper)
do
	local function findProfEventFrame()
		for _, f in ipairs(frames) do
			if f._events and f._events["SKILL_LINES_CHANGED"] and f._events["TRAIT_CONFIG_UPDATED"] and f._events["TRAINER_SHOW"] then
				return f
			end
		end
		return nil
	end

	-- AH-003: SKILL_LINES_CHANGED uses Professor-private papp._lastLiveProfRanks without ping-ponging host invalidations
	do
		local profEv = findProfEventFrame()
		check(profEv ~= nil and profEv._scripts and type(profEv._scripts.OnEvent) == "function",
			"AH-003: Found UI_Professor event frame")
		local origGetLive = ns.GetLivePlayerProfessions
		local origGetAll = ns.GetPlayerProfessions
		local origInvRS = app.invalidateRecipeStats
		local origCraftAll = MerchantMasterDB.craftableAllChars
		local liveRank = 150
		ns.GetLivePlayerProfessions = function() return { alchemy = liveRank } end
		ns.GetPlayerProfessions = function() return { alchemy = liveRank, engineering = 300 } end
		MerchantMasterDB.craftableAllChars = true

		profEv._scripts.OnEvent(profEv, "PLAYER_LOGIN")
		check(type(papp._lastLiveProfRanks) == "table" and papp._lastLiveProfRanks.alchemy == 150 and papp._lastLiveProfRanks.engineering == nil,
			"AH-003: PLAYER_LOGIN seeds private papp._lastLiveProfRanks from GetLivePlayerProfessions only")

		local invCount = 0
		app.invalidateRecipeStats = function(...) invCount = invCount + 1; return origInvRS(...) end
		app._lastSkillEventProfs = { sentinel = true }
		profEv._scripts.OnEvent(profEv, "SKILL_LINES_CHANGED")
		check(invCount == 0 and app._lastSkillEventProfs and app._lastSkillEventProfs.sentinel == true,
			"AH-003: Unchanged live rank triggers 0 duplicate host invalidations and never mutates app._lastSkillEventProfs")

		-- Hidden rank-up sets papp._dirtyWhileHidden even when host already updated its own snapshot
		app.panel:Hide()
		papp._dirtyWhileHidden = false
		liveRank = 151
		profEv._scripts.OnEvent(profEv, "SKILL_LINES_CHANGED")
		check(papp._dirtyWhileHidden == true and papp._lastLiveProfRanks.alchemy == 151 and invCount == 0,
			"AH-003: Hidden live rank-up marks papp._dirtyWhileHidden=true without duplicate host invalidation")

		app.invalidateRecipeStats = origInvRS
		ns.GetLivePlayerProfessions = origGetLive
		ns.GetPlayerProfessions = origGetAll
		MerchantMasterDB.craftableAllChars = origCraftAll
		app._lastSkillEventProfs = nil
		app.panel:Show()
		app.setTab("prof_path")
		drainTimers()
	end

	-- AH-014: Classic DoTradeSkill / DoCraft guarded by InCombatLockdown() and wrapped in pcall
	do
		local origInCombat = _G.InCombatLockdown
		local origTSFrame = _G.TradeSkillFrame
		local origNumTS = _G.GetNumTradeSkills
		local origTSInfo = _G.GetTradeSkillInfo
		local origDoTS = _G.DoTradeSkill
		local origCraftFrame = _G.CraftFrame
		local origNumCrafts = _G.GetNumCrafts
		local origCraftInfo = _G.GetCraftInfo
		local origDoCraft = _G.DoCraft
		local origSearchAH = app.searchAH

		local doTSCalls, doCraftCalls = 0, 0
		local inCombat = true
		_G.InCombatLockdown = function() return inCombat end
		_G.TradeSkillFrame = { IsShown = function() return true end }
		_G.GetNumTradeSkills = function() return 1 end
		_G.GetTradeSkillInfo = function() return "AH-014 Combat Recipe", "optimal" end
		_G.DoTradeSkill = function() doTSCalls = doTSCalls + 1; error("ts_protected_boom") end
		_G.CraftFrame = { IsShown = function() return true end }
		_G.GetNumCrafts = function() return 1 end
		_G.GetCraftInfo = function() return "AH-014 Combat Craft" end
		_G.DoCraft = function() doCraftCalls = doCraftCalls + 1; error("craft_protected_boom") end
		app.searchAH = function() end

		-- Right-click on a pathTable row name button invokes tryCraftOrSearchStep
		local nameColIdx = nil
		for ci, col in ipairs((papp.ui.pathTable and papp.ui.pathTable.columns) or {}) do
			if col.key == "name" then nameColIdx = ci; break end
		end
		local firstRow = nil
		papp.ui.pathTable.forEachRow(function(rf)
			if not firstRow and rf.data and rf.cells and nameColIdx and rf.cells[nameColIdx] then firstRow = rf end
		end)
		check(firstRow ~= nil and nameColIdx ~= nil and firstRow.cells[nameColIdx], "AH-014: Found pathTable name cell button")
		local nameBtn = firstRow.cells[nameColIdx]
		local savedRowData = firstRow.data
		firstRow.data = { name = "AH-014 Combat Recipe", rawRecipeName = "AH-014 Combat Recipe", crafts = 2, srcType = "gather" }
		local okC1, errC1 = pcall(function() nameBtn:GetScript("OnClick")(nameBtn, "RightButton") end)
		firstRow.data = { name = "AH-014 Combat Craft", rawRecipeName = "AH-014 Combat Craft", crafts = 1, srcType = "gather" }
		local okC2, errC2 = pcall(function() nameBtn:GetScript("OnClick")(nameBtn, "RightButton") end)
		check(okC1 and okC2 and doTSCalls == 0 and doCraftCalls == 0,
			"AH-014: InCombatLockdown blocks DoTradeSkill and DoCraft completely (ok=" .. tostring(okC1) .. "/" .. tostring(okC2) .. " err=" .. tostring(errC1 or errC2) .. " ts=" .. tostring(doTSCalls) .. " cr=" .. tostring(doCraftCalls) .. ")")

		-- Out of combat: pcall catches errors from DoTradeSkill / DoCraft cleanly
		inCombat = false
		firstRow.data = { name = "AH-014 Combat Recipe", rawRecipeName = "AH-014 Combat Recipe", crafts = 2, srcType = "gather" }
		local okO1, errO1 = pcall(function() nameBtn:GetScript("OnClick")(nameBtn, "RightButton") end)
		firstRow.data = { name = "AH-014 Combat Craft", rawRecipeName = "AH-014 Combat Craft", crafts = 1, srcType = "gather" }
		local okO2, errO2 = pcall(function() nameBtn:GetScript("OnClick")(nameBtn, "RightButton") end)
		check(okO1 and okO2 and doTSCalls == 1 and doCraftCalls == 1,
			"AH-014: Out-of-combat DoTradeSkill/DoCraft wrapped in pcall survive errors cleanly (ok=" .. tostring(okO1) .. "/" .. tostring(okO2) .. " err=" .. tostring(errO1 or errO2) .. " ts=" .. tostring(doTSCalls) .. " cr=" .. tostring(doCraftCalls) .. ")")

		firstRow.data = savedRowData
		_G.InCombatLockdown = origInCombat
		_G.TradeSkillFrame = origTSFrame
		_G.GetNumTradeSkills = origNumTS
		_G.GetTradeSkillInfo = origTSInfo
		_G.DoTradeSkill = origDoTS
		_G.CraftFrame = origCraftFrame
		_G.GetNumCrafts = origNumCrafts
		_G.GetCraftInfo = origCraftInfo
		_G.DoCraft = origDoCraft
		app.searchAH = origSearchAH
	end

	-- AH-015: prof_shop clears stale lastVisiblePathSteps + ignoreBracket on shop CTAs + locked snapshot serialization & effStart
	do
		profDB.selectedProf = "alchemy"
		profDB.profTargets.alchemy = { from = 1, to = 300 }
		MerchantMasterDB.profFilter = "alchemy"
		papp.activeBracket = "apprentice"
		app.setTab("prof_path")
		drainTimers()
		check(papp.lastVisiblePathSteps ~= nil and #papp.lastVisiblePathSteps > 0,
			"AH-015: prof_path populates lastVisiblePathSteps for active bracket")
		local appStepCount = #papp.lastVisiblePathSteps
		local fullStepCount = #(papp.lastPathResult and papp.lastPathResult.steps or {})
		check(fullStepCount > appStepCount, "AH-015: Full alchemy 1-300 route has more steps than apprentice bracket")

		-- Switching to prof_shop clears lastVisiblePathSteps and shopAllAucBtn ignores hidden bracket filter
		app.setTab("prof_shop")
		drainTimers()
		check(papp.lastVisiblePathSteps == nil, "AH-015: applySolvedPath resets lastVisiblePathSteps=nil on prof_shop")

		local sentBuyItems = nil
		local origOFSet = app.orderFlow and app.orderFlow.SetItems
		local origStartShop = app.openShoppingBuyer or app.startShoppingBuyer
		local sentViaSend = nil
		local origSendShop = papp.sendShoppingToBuyer
		papp.sendShoppingToBuyer = function(opts)
			sentViaSend = opts
			return origSendShop(opts)
		end
		papp.ui.shopAllAucBtn:Click("LeftButton")
		papp.sendShoppingToBuyer = origSendShop
		check(type(sentViaSend) == "table" and sentViaSend.ignoreBracket == true,
			"AH-015: shopAllAucBtn passes { ignoreBracket = true } to sendShoppingToBuyer")

		local addCartOpts = nil
		local origAddCart = papp.addOverviewToCart
		papp.addOverviewToCart = function(opts)
			addCartOpts = opts
			return 0
		end
		papp.ui.shopAddCartBtn:Click("LeftButton")
		papp.addOverviewToCart = origAddCart
		check(type(addCartOpts) == "table" and addCartOpts.ignoreBracket == true,
			"AH-015: shopAddCartBtn passes { ignoreBracket = true } to addOverviewToCart")

		-- Locked snapshot serialization preserves tooltip tables/fields + locked startSkill renders in Card 1 & shopHdrFs
		app.panel:Show()
		papp.activeBracket = "all"
		app.setTab("prof_path")
		drainTimers()
		local origRes = papp.lastPathResult
		local step1 = origRes and origRes.steps and origRes.steps[1]
		check(step1 ~= nil, "AH-015: Found step1 for locked snapshot serialization test")
		step1.consumedFromSteps = { [2447] = 4 }
		step1.consumedFromOwnedInterm = { [765] = 2 }
		step1.boughtDirectOnAH = { [2449] = true }
		step1.ev = step1.ev or {}
		step1.ev.afterCutUnit = 1234
		step1.ev.deNetUnit = 987
		step1.ev.conservativeCapped = true
		step1.ev.spotAHGrossUnit = 2500
		step1.ev.conservativeAnchorSrc = "7dMedian"
		origRes.startSkill = 42

		papp.setViewLocked("alchemy", true, true)
		local ck15 = MP.GetCharKey()
		local savedSnap = profDB.lockedRoutesByChar and profDB.lockedRoutesByChar[ck15] and profDB.lockedRoutesByChar[ck15].alchemy
		local savedSt1 = savedSnap and savedSnap.pathRes and savedSnap.pathRes.steps and savedSnap.pathRes.steps[1]
		check(savedSt1 ~= nil
			and savedSt1.consumedFromSteps and savedSt1.consumedFromSteps[2447] == 4
			and savedSt1.consumedFromOwnedInterm and savedSt1.consumedFromOwnedInterm[765] == 2
			and savedSt1.boughtDirectOnAH and savedSt1.boughtDirectOnAH[2449] == true,
			"AH-015: serializeLockedSnapshot preserves consumedFromSteps, consumedFromOwnedInterm, boughtDirectOnAH")
		check(savedSt1 and savedSt1.ev
			and savedSt1.ev.afterCutUnit == 1234
			and savedSt1.ev.deNetUnit == 987
			and savedSt1.ev.conservativeCapped == true
			and savedSt1.ev.spotAHGrossUnit == 2500
			and savedSt1.ev.conservativeAnchorSrc == "7dMedian",
			"AH-015: serializeLockedSnapshot preserves ev.afterCutUnit/deNetUnit/conservativeCapped/spotAHGrossUnit/conservativeAnchorSrc")

		-- Simulate /reload rehydration from SavedVariables and live fromSkill diverging from locked startSkill (42)
		papp.lockedRoutes.alchemy = nil
		profDB.profTargets.alchemy = { from = 120, to = 300 }
		app.setTab("prof_path")
		app.refresh()
		drainTimers()
		local card1Val = papp.ui.kpiCards and papp.ui.kpiCards[1] and papp.ui.kpiCards[1].val:GetText() or ""
		check(card1Val:find("42 ->", 1, true) ~= nil,
			string.format("AH-015: Locked route KPI Card 1 renders locked startSkill 42 instead of live 120 (got '%s', savedStart=%s, lastStart=%s, tab=%s, shown=%s, locked=%s)",
				card1Val, tostring(savedSnap and savedSnap.pathRes and savedSnap.pathRes.startSkill),
				tostring(papp.lastPathResult and papp.lastPathResult.startSkill),
				tostring(app.activeTab), tostring(app.panel:IsShown()), tostring(papp.isViewLocked("alchemy"))))
		app.setTab("prof_shop")
		drainTimers()
		local shopHdr = papp.ui.shopHdrFs and papp.ui.shopHdrFs:GetText() or ""
		check(shopHdr:find("(42 ->", 1, true) ~= nil,
			"AH-015: Locked route shopHdrFs renders locked startSkill 42 instead of live 120 (got '" .. shopHdr .. "')")

		papp.setViewLocked("alchemy", false, true)
		profDB.profTargets.alchemy = { from = 1, to = 300 }
		app.setTab("prof_path")
		drainTimers()
	end

	-- AH-016 (UI): hidden TRAIT_CONFIG_UPDATED marks dirty on Legacy perk change + browseCacheKey hashes masterChef/AHCut/craftableAllChars
	do
		local profEv = findProfEventFrame()
		local origDetect = MP.DetectLegacyPerks
		local curMC = 0
		MP.DetectLegacyPerks = function()
			return { detected = true, overtime = 1, bartering = 0, masterChef = curMC, perfBonus = 0, fieldGuide = 0 }
		end
		profEv._scripts.OnEvent(profEv, "PLAYER_LOGIN")
		app.setTab("prof_browse")
		drainTimers()
		local prevKey1 = papp._browseCache and papp._browseCache.key

		app.panel:Hide()
		papp._dirtyWhileHidden = false
		-- Unchanged trait event while hidden stays clean
		profEv._scripts.OnEvent(profEv, "TRAIT_CONFIG_UPDATED")
		check(papp._dirtyWhileHidden == false,
			"AH-016: Hidden TRAIT_CONFIG_UPDATED with unchanged legacy perks does not dirty Professor")

		-- Changing Master Chef while hidden sets _dirtyWhileHidden and clears _browseCache
		curMC = 3
		profEv._scripts.OnEvent(profEv, "TRAIT_CONFIG_UPDATED")
		check(papp._dirtyWhileHidden == true and papp._browseCache == nil,
			"AH-016: Hidden TRAIT_CONFIG_UPDATED with changed Master Chef marks _dirtyWhileHidden=true and clears _browseCache")

		app.panel:Show()
		app.setTab("prof_browse")
		drainTimers()
		local prevKey2 = papp._browseCache and papp._browseCache.key
		check(prevKey1 ~= nil and prevKey2 ~= nil and prevKey1 ~= prevKey2,
			"AH-016: browseCacheKey changes when legacy.masterChef changes")

		local origDynCut = ns.GetDynamicAHCut
		ns.GetDynamicAHCut = function() return 0.15 end
		app.refresh()
		local prevKey3 = papp._browseCache and papp._browseCache.key
		check(prevKey3 ~= nil and prevKey3 ~= prevKey2,
			"AH-016: browseCacheKey changes when GetDynamicAHCut() changes")

		ns.GetDynamicAHCut = origDynCut
		MP.DetectLegacyPerks = origDetect
		app.setTab("prof_path")
		drainTimers()
	end

	-- AH-023: UI_DisenchantHelper Soulbound Epic SelectAll, BoP tag, spotName quality color, combat repaint, uncached gear, applyAHCut ternary, locale REPLACE_ENCHANT
	do
		local DH = ns.DisenchantHelper
		check(DH ~= nil, "AH-023: DisenchantHelper loaded")
		local origNumBags = _G.NUM_BAG_SLOTS
		local origCont = _G.C_Container
		local origGetInfo = _G.GetItemInfo
		local origCItem = _G.C_Item
		local origInCombat = _G.InCombatLockdown
		local origBD = ns.GetItemDEBreakdown
		local origClearDE = ns.ClearDECache
		local origReplace = _G.REPLACE_ENCHANT
		local origStaticPopup1 = _G.StaticPopup1
		local origApplyCut = MerchantMasterDB.applyAHCut

		local inCbt = false
		_G.InCombatLockdown = function() return inCbt end
		local itemResolved = false
		local bagItems = {
			[1] = { itemID = 980001, stackCount = 1, iconFileID = 132641, isBound = true, hyperlink = "|cffa335ee|Hitem:980001|h[Soulbound Raid Blade]|h|r" },
			[2] = { itemID = 980002, stackCount = 1, iconFileID = 132641, isBound = false, hyperlink = "|cff1eff00|Hitem:980002|h[BoE Green Bracers]|h|r" },
			[3] = { itemID = 980003, stackCount = 1, iconFileID = 132641, isBound = true, hyperlink = nil }, -- uncached placeholder initially
		}
		_G.NUM_BAG_SLOTS = 0
		_G.C_Container = {
			GetContainerNumSlots = function(b) return b == 0 and 3 or 0 end,
			GetContainerItemInfo = function(b, s) return b == 0 and bagItems[s] or nil end,
			GetContainerItemLink = function(b, s) return (b == 0 and bagItems[s]) and bagItems[s].hyperlink or nil end,
		}
		_G.GetItemInfo = function(q)
			if q == 980003 and itemResolved then
				return "Hydrated Blue Helm", "|cff0070dd|Hitem:980003|h[Hydrated Blue Helm]|h|r", 3, 55, 50, "Armor", "Cloth", 1, "INVTYPE_HEAD", 132641, 100
			end
			return origGetInfo and origGetInfo(q) or nil
		end
		_G.C_Item = nil
		ns.GetItemDEBreakdown = function(id)
			if id == 980001 then
				return { name = "Soulbound Raid Blade", quality = 4, qualityName = "Epic", ilvl = 66, className = "Weapon", netCopper = 50000, outcomes = { { matRate = 1, minAmount = 1, maxAmount = 1, name = "Nexus Crystal", evNetRounded = 50000 } } }
			elseif id == 980002 then
				return { name = "BoE Green Bracers", quality = 2, qualityName = "Uncommon", ilvl = 45, className = "Armor", netCopper = 3000, outcomes = { { matRate = 1, minAmount = 1, maxAmount = 1, name = "Vision Dust", evNetRounded = 3000 } } }
			elseif id == 980003 then
				return { name = itemResolved and "Hydrated Blue Helm" or nil, quality = 3, qualityName = "Rare", ilvl = 55, className = "Armor", netCopper = 12000, outcomes = { { matRate = 1, minAmount = 1, maxAmount = 1, name = "Large Brilliant Shard", evNetRounded = 12000 } } }
			end
			return origBD(id)
		end

		DH.Show()
		DH.SelectAll()
		local st = DH.GetState()
		check(st.itemCount == 3 and st.selectedCount == 2,
			"AH-023: SelectAll excludes soulbound Epic (quality=4, isBound=true) while selecting BoE green + soulbound blue (selected=" .. tostring(st.selectedCount) .. ")")
		local f = st.frame
		local foundBoPTag = false
		for i = 1, 3 do
			local mTxt = f.rows[i] and f.rows[i].metaFs and f.rows[i].metaFs:GetText() or ""
			if mTxt:find("BoP", 1, true) then foundBoPTag = true end
		end
		check(foundBoPTag, "AH-023: Bound checklist rows show 'BoP' tag in metaFs")
		check(f._lastSpotQ == 2, "AH-023: spotName tracks quality color (f._lastSpotQ=" .. tostring(f._lastSpotQ) .. ")")

		-- PLAYER_REGEN_DISABLED registered on both window ev and state.eventFrame repaints deBtn to IN COMBAT
		check(f._eventFrame and f._eventFrame._events and f._eventFrame._events["PLAYER_REGEN_DISABLED"] == true,
			"AH-023: Window event frame registers PLAYER_REGEN_DISABLED while shown")
		check(st.eventFrame and st.eventFrame._events and st.eventFrame._events["PLAYER_REGEN_DISABLED"] == true,
			"AH-023: Persistent integration eventFrame registers PLAYER_REGEN_DISABLED")
		inCbt = true
		f._eventFrame:GetScript("OnEvent")(f._eventFrame, "PLAYER_REGEN_DISABLED")
		check(f.deBtn.label:GetText() == "IN COMBAT",
			"AH-023: PLAYER_REGEN_DISABLED immediately repaints deBtn to 'IN COMBAT'")
		inCbt = false
		st.eventFrame:GetScript("OnEvent")(st.eventFrame, "PLAYER_REGEN_ENABLED")

		-- Uncached bag gear resolves 'Item #980003' -> 'Hydrated Blue Helm' on Invalidate("items", { [980003] = true })
		local preName = nil
		for _, it in ipairs(st.items) do if it.itemID == 980003 then preName = it.name end end
		check(preName == "Item #980003", "AH-023: Uncached bag item starts as placeholder 'Item #980003'")
		itemResolved = true
		DH.Invalidate("items", { [980003] = true }, true)
		local postName = nil
		for _, it in ipairs(DH.GetState().items) do if it.itemID == 980003 then postName = it.name end end
		check(postName == "Hydrated Blue Helm",
			"AH-023: Invalidate('items', { [bagItemID] = true }) resolves placeholder to 'Hydrated Blue Helm' (got '" .. tostring(postName) .. "')")

		-- applyAHCut == false ternary fix: coinciding currency bump + applyAHCut flip still clears DE cache
		local clearCalls = 0
		ns.ClearDECache = function(...) clearCalls = clearCalls + 1; return origClearDE(...) end
		MerchantMasterDB.applyAHCut = true
		DH.Invalidate()
		clearCalls = 0
		MerchantMasterDB.applyAHCut = false
		if ns.Theme and ns.Theme.BumpCurrencyRevision then ns.Theme.BumpCurrencyRevision() end
		DH.Invalidate()
		check(clearCalls >= 1, "AH-023: Flipping db.applyAHCut to false alongside currency rev bump still runs ClearDECache (calls=" .. tostring(clearCalls) .. ")")

		-- Non-English numbered %1$s / %2$s REPLACE_ENCHANT matches via getReplaceEnchantTextPattern
		_G.REPLACE_ENCHANT = 'Möchtet Ihr "%1$s" durch "%2$s" ersetzen?'
		local clickedConfirm = false
		_G.StaticPopup1 = {
			which = "GENERIC_LOCALE_POPUP",
			IsShown = function() return true end,
			text = { GetText = function() return 'Möchtet Ihr "Kreuzfahrer" durch "Feurige Waffe" ersetzen?' end },
			button1 = { IsShown = function() return true end, IsEnabled = function() return true end, Click = function() clickedConfirm = true end },
		}
		if DH.AcceptReplaceEnchantPopup then
			local okAcc = DH.AcceptReplaceEnchantPopup()
			check(okAcc == true and clickedConfirm == true,
				"AH-023: Localized %1$s/%2$s REPLACE_ENCHANT pattern matches and accepts popup")
		end

		DH.Hide()
		MerchantMasterDB.applyAHCut = origApplyCut
		_G.StaticPopup1 = origStaticPopup1
		_G.REPLACE_ENCHANT = origReplace
		ns.ClearDECache = origClearDE
		ns.GetItemDEBreakdown = origBD
		_G.InCombatLockdown = origInCombat
		_G.C_Item = origCItem
		_G.GetItemInfo = origGetInfo
		_G.C_Container = origCont
		_G.NUM_BAG_SLOTS = origNumBags
	end

	-- Phase-2 AH-029 & AH-030 UI regressions
	do
		-- AH-029: fromBox/toBox commitBounds re-entrancy + unchanged skip + cancelBounds zero-refresh
		local fromBox = papp.ui.fromBox
		local toBox = papp.ui.toBox
		local origFromClear = fromBox.ClearFocus
		local origToClear = toBox.ClearFocus
		local origRefresh = app.refresh
		local refreshCount = 0
		-- Simulate real WoW ClearFocus firing OnEditFocusLost synchronously
		fromBox.ClearFocus = function(self)
			if origFromClear then origFromClear(self) end
			local fn = self:GetScript("OnEditFocusLost")
			if fn then fn(self) end
		end
		toBox.ClearFocus = function(self)
			if origToClear then origToClear(self) end
			local fn = self:GetScript("OnEditFocusLost")
			if fn then fn(self) end
		end
		app.refresh = function(...)
			refreshCount = refreshCount + 1
			return origRefresh(...)
		end
		profDB.selectedProf = "alchemy"
		profDB.profTargets.alchemy = { from = 1, to = 300 }
		fromBox:SetText("1")
		toBox:SetText("300")
		-- Unchanged focus-lost triggers 0 refreshes
		refreshCount = 0
		fromBox:GetScript("OnEditFocusLost")(fromBox)
		check(refreshCount == 0, "AH-029: Unchanged fromBox OnEditFocusLost triggers 0 refreshes (got " .. tostring(refreshCount) .. ")")
		-- Changed Enter triggers exactly 1 refresh (not 2 via ClearFocus -> OnEditFocusLost)
		refreshCount = 0
		fromBox:SetText("50")
		fromBox:GetScript("OnEnterPressed")(fromBox)
		check(refreshCount == 1 and profDB.profTargets.alchemy.from == 50,
			"AH-029: Changed fromBox OnEnterPressed triggers exactly 1 refresh despite ClearFocus->OnEditFocusLost (got " .. tostring(refreshCount) .. ")")
		-- Escape triggers 0 refreshes even when ClearFocus fires OnEditFocusLost
		refreshCount = 0
		fromBox:SetText("199")
		fromBox:GetScript("OnEscapePressed")(fromBox)
		check(refreshCount == 0 and fromBox:GetText() == "50",
			"AH-029: fromBox OnEscapePressed restores '50' with 0 refreshes (got " .. tostring(refreshCount) .. ")")
		fromBox.ClearFocus = origFromClear
		toBox.ClearFocus = origToClear
		app.refresh = origRefresh
		profDB.profTargets.alchemy = { from = 1, to = 300 }

		-- AH-029: prof_browse avoids redundant GetSkillUpChance / GetSkillColor / GetEffectiveRecipeReqs & tostring(fn)
		local origChance = MP.GetSkillUpChance
		local origColor = MP.GetSkillColor
		local origEffReqs = MP.GetEffectiveRecipeReqs
		local origEval = MP.EvaluateRecipeForSolver
		local chanceCalls, colorCalls, directReqCalls, evalCalls = 0, 0, 0, 0
		MP.GetSkillUpChance = function(...) chanceCalls = chanceCalls + 1; return origChance(...) end
		MP.GetSkillColor = function(...) colorCalls = colorCalls + 1; return origColor(...) end
		MP.GetEffectiveRecipeReqs = function(...) directReqCalls = directReqCalls + 1; return origEffReqs(...) end
		MP.EvaluateRecipeForSolver = function(...) evalCalls = evalCalls + 1; return origEval(...) end
		papp._browseCache = nil
		app.setTab("prof_browse")
		drainTimers()
		MP.GetSkillUpChance = origChance
		MP.GetSkillColor = origColor
		MP.GetEffectiveRecipeReqs = origEffReqs
		MP.EvaluateRecipeForSolver = origEval
		check(evalCalls > 0 and chanceCalls == 0 and colorCalls == 0,
			string.format("AH-029: prof_browse computes chance/color from ev thresholds without extra GetSkillUpChance/GetSkillColor calls (eval=%d chance=%d color=%d)",
				evalCalls, chanceCalls, colorCalls))
		local rawAlchCount = #(MP.RECIPES.alchemy or {})
		check(directReqCalls <= evalCalls + rawAlchCount,
			string.format("AH-029: prof_browse avoids 4x redundant GetEffectiveRecipeReqs calls (reqs=%d eval=%d)", directReqCalls, evalCalls))
		local bcKey = papp._browseCache and papp._browseCache.key or ""
		check(not bcKey:find("function:", 1, true),
			"AH-029: browseCacheKey drops tostring(fn) function address serialization")

		-- AH-030: TRAINER_UPDATE/TRAINER_SHOW gate invalidations on changed==true
		local profEv = findProfEventFrame()
		check(profEv ~= nil, "AH-030: Found UI_Professor event frame")
		local origNumTrn, origTrnInfo, origTrnCost, origTrnSkill, origTrnLvl, origIsTrade =
			_G.GetNumTrainerServices, _G.GetTrainerServiceInfo, _G.GetTrainerServiceCost, _G.GetTrainerServiceSkillReq, _G.GetTrainerServiceLevelReq, _G.IsTradeskillTrainer
		local origTip = _G.C_TooltipInfo
		local origInvRS = app.invalidateRecipeStats
		local trainerInvCalls = 0
		app.invalidateRecipeStats = function(reason, ...)
			if reason == "trainer" then trainerInvCalls = trainerInvCalls + 1 end
			return origInvRS(reason, ...)
		end
		local trnPrice = 1234
		local trnSample = nil
		for _, r in ipairs(MP.RECIPES.alchemy or {}) do
			if r.src == "trainer" and r.s then trnSample = r; break end
		end
		check(trnSample ~= nil, "AH-030: Found sample Alchemy trainer recipe")
		local savedCostPrev = profDB.trainerCosts and profDB.trainerCosts[trnSample.s]
		local savedCostNamePrev = profDB.trainerCosts and profDB.trainerCosts[trnSample.n]
		if profDB.trainerCosts then
			profDB.trainerCosts[trnSample.s] = nil
			profDB.trainerCosts[trnSample.n] = nil
		end
		_G.IsTradeskillTrainer = function() return true end
		_G.GetNumTrainerServices = function() return 1 end
		_G.GetTrainerServiceInfo = function() return trnSample.n, "", "available" end
		_G.GetTrainerServiceCost = function() return trnPrice end
		_G.GetTrainerServiceSkillReq = function() return "Alchemy", trnSample.req or 1 end
		_G.GetTrainerServiceLevelReq = function() return 1 end
		_G.C_TooltipInfo = { GetTrainerService = function() return { id = trnSample.s } end }

		local revBefore = papp._browseRev or 0
		profEv._scripts.OnEvent(profEv, "TRAINER_SHOW")
		check(trainerInvCalls == 1 and (papp._browseRev or 0) == revBefore + 1,
			"AH-030: First TRAINER_SHOW with new fee invalidates once and bumps _browseRev (inv=" .. tostring(trainerInvCalls) .. ")")

		-- Repeat unchanged TRAINER_UPDATE storm triggers 0 invalidations and 0 _browseRev bumps
		for _ = 1, 5 do
			profEv._scripts.OnEvent(profEv, "TRAINER_UPDATE")
		end
		check(trainerInvCalls == 1 and (papp._browseRev or 0) == revBefore + 1,
			"AH-030: 5 unchanged TRAINER_UPDATE events trigger 0 extra invalidations and 0 _browseRev bumps (inv=" .. tostring(trainerInvCalls) .. ")")

		-- Actual fee change triggers exactly 1 invalidation
		trnPrice = 1235
		profEv._scripts.OnEvent(profEv, "TRAINER_UPDATE")
		check(trainerInvCalls == 2 and (papp._browseRev or 0) == revBefore + 2,
			"AH-030: Changed trainer fee triggers 1 invalidation and 1 _browseRev bump (inv=" .. tostring(trainerInvCalls) .. ")")

		if profDB.trainerCosts then
			profDB.trainerCosts[trnSample.s] = savedCostPrev
			profDB.trainerCosts[trnSample.n] = savedCostNamePrev
		end
		app.invalidateRecipeStats = origInvRS
		_G.GetNumTrainerServices, _G.GetTrainerServiceInfo, _G.GetTrainerServiceCost, _G.GetTrainerServiceSkillReq, _G.GetTrainerServiceLevelReq, _G.IsTradeskillTrainer =
			origNumTrn, origTrnInfo, origTrnCost, origTrnSkill, origTrnLvl, origIsTrade
		_G.C_TooltipInfo = origTip

		-- AH-030: cacheOpenTradeSkills fallback uses GetLivePlayerProfessions (not alt-merged) and scans GetNumCrafts
		local enchRec = MP.RECIPES.enchanting and MP.RECIPES.enchanting[1]
		if enchRec and enchRec.s then
			local origScanTSW = app.scanTradeSkillWindow
			local origGetLive = ns.GetLivePlayerProfessions
			local origGetAll = ns.GetPlayerProfessions
			local origModern = _G.C_TradeSkillUI
			local origNumTS = _G.GetNumTradeSkills
			local origNumCrafts = _G.GetNumCrafts
			local origCraftInfo = _G.GetCraftInfo
			local origCraftLine = _G.GetCraftDisplaySkillLine
			local origCraftLink = _G.GetCraftItemLink
			local ck30 = MP.GetCharKey()
			local savedKnown = profDB.knownSpells and profDB.knownSpells[ck30] and profDB.knownSpells[ck30][enchRec.s]
			local savedLT = profDB.liveThresholds and profDB.liveThresholds[enchRec.s]
			if profDB.knownSpells and profDB.knownSpells[ck30] then profDB.knownSpells[ck30][enchRec.s] = nil end
			if profDB.liveThresholds then profDB.liveThresholds[enchRec.s] = nil end

			app.scanTradeSkillWindow = nil
			_G.C_TradeSkillUI = nil
			_G.GetNumTradeSkills = nil
			_G.GetNumCrafts = function() return 1 end
			_G.GetCraftInfo = function() return enchRec.n, "", "trivial" end
			_G.GetCraftDisplaySkillLine = function() return "Enchanting", 150 end
			_G.GetCraftItemLink = function() return "|cff71d5ff|Henchant:" .. tostring(enchRec.s) .. "|h[" .. enchRec.n .. "]|h|r" end

			-- Alt-only enchanting (not in GetLivePlayerProfessions) must be skipped!
			ns.GetLivePlayerProfessions = function() return { alchemy = 300 } end
			ns.GetPlayerProfessions = function() return { alchemy = 300, enchanting = 150 } end
			papp.cacheOpenTradeSkills()
			check(not (profDB.knownSpells and profDB.knownSpells[ck30] and profDB.knownSpells[ck30][enchRec.s]),
				"AH-030: cacheOpenTradeSkills ignores alt-only enchanting profession when GetLivePlayerProfessions lacks it")

			-- Live enchanting records both knownSpells[ck] and liveThresholds via GetNumCrafts
			ns.GetLivePlayerProfessions = function() return { enchanting = 150 } end
			local chgCraft = papp.cacheOpenTradeSkills()
			check(chgCraft == true
				and profDB.knownSpells and profDB.knownSpells[ck30] and profDB.knownSpells[ck30][enchRec.s] == true
				and profDB.liveThresholds and profDB.liveThresholds[enchRec.s] and (profDB.liveThresholds[enchRec.s].maxGr or 999) <= 150,
				"AH-030: cacheOpenTradeSkills scans GetNumCrafts and records knownSpells + liveThresholds")

			if profDB.knownSpells and profDB.knownSpells[ck30] then profDB.knownSpells[ck30][enchRec.s] = savedKnown end
			if profDB.liveThresholds then profDB.liveThresholds[enchRec.s] = savedLT end
			app.scanTradeSkillWindow = origScanTSW
			ns.GetLivePlayerProfessions = origGetLive
			ns.GetPlayerProfessions = origGetAll
			_G.C_TradeSkillUI = origModern
			_G.GetNumTradeSkills = origNumTS
			_G.GetNumCrafts = origNumCrafts
			_G.GetCraftInfo = origCraftInfo
			_G.GetCraftDisplaySkillLine = origCraftLine
			_G.GetCraftItemLink = origCraftLink
		end

		-- AH-030: Switching to prof_browse while _dirtyWhileHidden is true must not schedule a duplicate trailing refresh
		do
			app.setTab("dashboard")
			papp._dirtyWhileHidden = true
			local origSched = app.scheduleRecipeRefresh
			local trailingProfSched = 0
			app.scheduleRecipeRefresh = function(rsn, ...)
				if rsn == "professor" then trailingProfSched = trailingProfSched + 1 end
				return origSched(rsn, ...)
			end
			app.setTab("prof_browse")
			app.scheduleRecipeRefresh = origSched
			check(trailingProfSched == 0 and papp._dirtyWhileHidden == false,
				"AH-030: setTab('prof_browse') with _dirtyWhileHidden=true refreshes inline with 0 trailing scheduleRecipeRefresh('professor') calls (got " .. tostring(trailingProfSched) .. ")")
		end

		app.setTab("prof_path")
		drainTimers()
	end

	-- Phase-3 AH-038-Prof, AH-042(b,d,e,f), & AH-049 UI regressions
	do
		-- (1) AH-038-Prof (Browse) + AH-042(d) (Master Chef fractional yieldPerCraft in prof_browse)
		do
			local origDynCut = ns.GetDynamicAHCut
			local origDetect = MP.DetectLegacyPerks
			local origMkt = ns.GetItemMarketPrice
			local origReag = ns.GetReagentUnitCost
			local origCons = ns.GetConservativeSaleUnitPrice
			local origReal = ns.GetRealisticSaleUnitPrice
			local origListed = ns.GetNumListed
			local origVendSell = MP.GetVendorSell
			local prevProf = profDB.selectedProf
			local prevMMProf = MerchantMasterDB.profFilter
			local prevGoal = profDB.goalMode
			local prevMasterChefOv = profDB.masterChefOverride
			local prevFilterKnown = MerchantMasterDB.knownRecipesOnly
			local cookRec = nil
			for _, r in ipairs(MP.RECIPES.cooking or {}) do
				if (r.i or 0) > 0 and (r.c or 1) == 1 and not r.ench and not r.bop and r.src ~= "gather" and r.r and #r.r > 0 then
					cookRec = r
					break
				end
			end
			check(cookRec ~= nil, "AH-042(d): Found c=1 tradeable Cooking recipe for prof_browse yield test")
			local cookReagSet = {}
			for _, rg in ipairs(cookRec.r or {}) do cookReagSet[rg[1]] = true end

			local curMC = 0
			MP.DetectLegacyPerks = function()
				return { detected = true, overtime = 0, bartering = 0, masterChef = curMC, perfBonus = 0, fieldGuide = 0 }
			end
			ns.GetItemMarketPrice = function(id)
				if id == cookRec.i then return 10000, "Live AH" end
				return origMkt(id)
			end
			ns.GetReagentUnitCost = function(id)
				if cookReagSet[id] then return 100, "AH" end
				return origReag(id)
			end
			ns.GetConservativeSaleUnitPrice = function(_, p) return p, false, nil end
			ns.GetRealisticSaleUnitPrice = function(_, p) return p, false end
			ns.GetNumListed = function(id) if id == cookRec.i then return 5 end; return origListed(id) end
			MP.GetVendorSell = function(id)
				if id == cookRec.i then return 1000 end
				return origVendSell(id)
			end

			profDB.selectedProf = "cooking"
			MerchantMasterDB.profFilter = "cooking"
			profDB.goalMode = "ah_max"
			profDB.masterChefOverride = nil
			MerchantMasterDB.knownRecipesOnly = false

			local function findCookBrowseRow()
				for _, row in ipairs(papp.lastBrowseRows or {}) do
					if row.spellID == cookRec.s then return row end
				end
				return nil
			end

			-- 5% Faction AH cut, Master Chef 0/5 (yield = 1.0) -> ahUnit = 9500, vendorUnit = 1000
			ns.GetDynamicAHCut = function() return 0.05 end
			papp._browseCache = nil
			app.setTab("prof_browse")
			drainTimers()
			local row0 = findCookBrowseRow()
			check(row0 ~= nil and row0.ahUnit == 9500 and row0.vendorUnit == 1000,
				string.format("AH-038-Prof + AH-042(d): Browse MC 0/5 @ 5%% cut gives ahUnit=9500, vendorUnit=1000 (got ah=%s vend=%s)",
					tostring(row0 and row0.ahUnit), tostring(row0 and row0.vendorUnit)))

			-- 15% Neutral AH cut, Master Chef 0/5 (yield = 1.0) -> ahUnit = 8500
			ns.GetDynamicAHCut = function() return 0.15 end
			papp._browseCache = nil
			app.refresh()
			drainTimers()
			local row15 = findCookBrowseRow()
			check(row15 ~= nil and row15.ahUnit == 8500,
				string.format("AH-038-Prof: Browse respects 15%% Neutral AH cut -> ahUnit=8500 (got %s)", tostring(row15 and row15.ahUnit)))

			-- 5% Faction AH cut, Master Chef 3/5 (yield = 1.3) -> ahUnit = floor(1.3*9500+0.5)=12350, vendorUnit = 1300
			ns.GetDynamicAHCut = function() return 0.05 end
			curMC = 3
			papp._browseCache = nil
			app.refresh()
			drainTimers()
			local rowMC3 = findCookBrowseRow()
			check(rowMC3 ~= nil and rowMC3.ahUnit == 12350 and rowMC3.vendorUnit == 1300,
				string.format("AH-042(d): Browse MC 3/5 (1.3x) preserves fractional yield -> ahUnit=12350, vendorUnit=1300 (got ah=%s vend=%s)",
					tostring(rowMC3 and rowMC3.ahUnit), tostring(rowMC3 and rowMC3.vendorUnit)))

			-- Master Chef 5/5 (yield = 1.5) -> ahUnit = 14250 (NOT 2x=19000!), vendorUnit = 1500 (NOT 2000!)
			curMC = 5
			papp._browseCache = nil
			app.refresh()
			drainTimers()
			local rowMC5 = findCookBrowseRow()
			check(rowMC5 ~= nil and rowMC5.ahUnit == 14250 and rowMC5.vendorUnit == 1500,
				string.format("AH-042(d): Browse MC 5/5 (1.5x) avoids rounding to 2x -> ahUnit=14250, vendorUnit=1500 (got ah=%s vend=%s)",
					tostring(rowMC5 and rowMC5.ahUnit), tostring(rowMC5 and rowMC5.vendorUnit)))

			-- AH-042(f): showBrowseTooltip displays Disenchant Recovery (est.) when ev.deNetUnit > 0
			check(rowMC5 ~= nil and rowMC5.ev ~= nil, "AH-042(f): rowMC5.ev available for showBrowseTooltip test")
			local savedEvDE = rowMC5.ev.deNetUnit
			rowMC5.ev.deNetUnit = 4200
			papp.ui.browseTable.setRows({ rowMC5 })
			local browseRowFrame = nil
			papp.ui.browseTable.forEachRow(function(rf) if not browseRowFrame then browseRowFrame = rf end end)
			check(browseRowFrame ~= nil, "AH-042(f): Found rendered browseTable row frame")
			local onEnterB = browseRowFrame:GetScript("OnEnter")
			if onEnterB then onEnterB(browseRowFrame) end
			local tipTextB = table.concat(GameTooltip._lines or {}, "\n")
			check(tipTextB:find("Disenchant Recovery (est.):", 1, true) ~= nil,
				"AH-042(f): showBrowseTooltip renders Disenchant Recovery (est.) line when ev.deNetUnit > 0 (got:\n" .. tipTextB .. ")")
			GameTooltip:Hide()
			rowMC5.ev.deNetUnit = savedEvDE

			ns.GetDynamicAHCut = origDynCut
			MP.DetectLegacyPerks = origDetect
			ns.GetItemMarketPrice = origMkt
			ns.GetReagentUnitCost = origReag
			ns.GetConservativeSaleUnitPrice = origCons
			ns.GetRealisticSaleUnitPrice = origReal
			ns.GetNumListed = origListed
			MP.GetVendorSell = origVendSell
			profDB.selectedProf = prevProf
			MerchantMasterDB.profFilter = prevMMProf
			profDB.goalMode = prevGoal
			profDB.masterChefOverride = prevMasterChefOv
			MerchantMasterDB.knownRecipesOnly = prevFilterKnown
			papp._browseCache = nil
		end

		-- (2) AH-042(e) & AH-042(f): Zero-resale step renders '-' (no phantom resale); showStepTooltip uses afterCutUnit in ah_max & DE recovery label/value
		do
			app.setTab("prof_path")
			drainTimers()
			local pt = papp.ui.pathTable
			check(pt ~= nil and type(pt.setRows) == "function" and type(pt.forEachRow) == "function", "AH-042(e): pathTable ready")
			local prevPath = papp.lastPathResult

			-- Zero-resale reused step with non-zero ahResaleTotal/vendorResaleTotal MUST render '-'
			local zeroResaleStep = {
				stepNum = 1, s1 = 1, s2 = 10, skillRange = "1 -> 10", name = "Reused Intermediate",
				sourceLabel = "Trainer", crafts = 5, grossMats = 1000, unlockCost = 0,
				resale = 0, ahResaleTotal = 2500, vendorResaleTotal = 500,
				sellChannel = "-> #2", unitsMade = 5, unitsKeptForLater = 5, isPureInvestment = true,
				allocatedNetCost = 0, netCost = 1000,
			}
			-- showStepTooltip in ah_max mode uses ev.afterCutUnit (9500) rather than ev.ahNetUnit (8000) & labels DE recovery as Leftover Disenchanted at ev.deNetUnit (4500)
			local tooltipStep = {
				stepNum = 2, s1 = 10, s2 = 20, skillRange = "10 -> 20", name = "AH+DE Test Step",
				sourceLabel = "Trainer", crafts = 3, unitsMade = 3, itemID = 118,
				grossMats = 1000, unlockCost = 0, resale = 23500, netCost = -22500, allocatedNetCost = -22500,
				ahSold = 2, vendorSold = 1, sellChannel = "AH+DE", resaleTag = "AH 2 + DE 1",
				ev = {
					ahGrossUnit = 10000, ahCutUnit = 500, afterCutUnit = 9500, relistLossUnit = 1500, ahNetUnit = 8000,
					vendorUnit = 200, deNetUnit = 4500, canAH = true, ahPriceSource = "Live AH",
				},
			}
			papp.lastPathResult = { profKey = profDB.selectedProf or "alchemy", goalMode = "ah_max", startSkill = 1, targetSkill = 300 }
			pt.setRows({ zeroResaleStep, tooltipStep })
			local rZero, rTip = nil, nil
			pt.forEachRow(function(rf)
				if rf.data == zeroResaleStep then rZero = rf
				elseif rf.data == tooltipStep then rTip = rf end
			end)
			check(rZero ~= nil and rTip ~= nil, "AH-042(e): Found rendered pathTable rows for zero-resale & AH+DE tooltip checks")
			local resaleCellTxt = stripColors(rZero.cells[7]:GetText())
			check(resaleCellTxt == "-",
				"AH-042(e): Zero-resale reused step renders '-' instead of phantom ahResaleTotal/vendorResaleTotal (got '" .. resaleCellTxt .. "')")

			local onEnter = rTip:GetScript("OnEnter")
			if onEnter then onEnter(rTip) end
			local tipText = stripColors(table.concat(GameTooltip._lines or {}, "\n"))
			local expAH = stripColors(ns.FormatMoneyCompact(2 * 9500, false, "table_leveling"))
			local expDE = stripColors(ns.FormatMoneyCompact(1 * 4500, false, "table_leveling"))
			check(tipText:find("Leftover Sold on AH (2x): | +" .. expAH, 1, true) ~= nil,
				"AH-042(f): showStepTooltip uses afterCutUnit in ah_max mode (expected +" .. expAH .. " in:\n" .. tipText .. ")")
			check(tipText:find("Disenchant Recovery (est.):", 1, true) ~= nil
				and tipText:find("Leftover Disenchanted (1x): | +" .. expDE, 1, true) ~= nil
				and tipText:find("Leftover Sold to Vendor", 1, true) == nil,
				"AH-042(f): showStepTooltip displays DE recovery unit & 'Leftover Disenchanted' at deNetUnit (expected +" .. expDE .. " in:\n" .. tipText .. ")")
			GameTooltip:Hide()

			papp.lastPathResult = prevPath
			app.refresh()
			drainTimers()
		end

		-- (3) AH-042(b): Filtered bracket KPIs do NOT double-subtract owned savings when _ownedAppliedToSteps == true
		do
			local prevUseOwned = profDB.useOwned
			local prevProf = profDB.selectedProf
			local prevMMProf = MerchantMasterDB.profFilter
			local origGetOwnedByID = _G.MerchantMasterAPI and _G.MerchantMasterAPI.GetOwnedCountsByID
			local origGetOwned = _G.MerchantMasterAPI and _G.MerchantMasterAPI.GetOwnedCounts
			profDB.selectedProf = "alchemy"
			MerchantMasterDB.profFilter = "alchemy"
			profDB.profTargets.alchemy = { from = 1, to = 300 }
			profDB.useOwned = true
			if _G.MerchantMasterAPI then
				_G.MerchantMasterAPI.GetOwnedCountsByID = function() return { [2447] = 30, [765] = 30, [3371] = 30 } end
				_G.MerchantMasterAPI.GetOwnedCounts = function() return {} end
			end
			papp.activeBracket = "all"
			app.setTab("prof_path")
			drainTimers()
			local fullOwned = {}
			for k, v in pairs(papp.lastFilteredStats or {}) do fullOwned[k] = v end
			local sumG, sumT = 0, 0
			for _, bp in ipairs(papp.ui.bracketPills or {}) do
				if bp.bracket.key ~= "all" then
					bp:Click()
					drainTimers()
					local fst = papp.lastFilteredStats or {}
					sumG = sumG + (fst.totalGrossMats or 0)
					sumT = sumT + (fst.totalTrainUnlocks or 0)
				end
			end
			check(sumG == fullOwned.totalGrossMats and sumT == fullOwned.totalTrainUnlocks,
				string.format("AH-042(b): Bracket KPI sums with useOwned=true match full route without double-subtraction (gross %d==%d, unlocks %d==%d)",
					sumG, fullOwned.totalGrossMats or -1, sumT, fullOwned.totalTrainUnlocks or -1))

			if _G.MerchantMasterAPI then
				_G.MerchantMasterAPI.GetOwnedCountsByID = origGetOwnedByID
				_G.MerchantMasterAPI.GetOwnedCounts = origGetOwned
			end
			profDB.useOwned = prevUseOwned
			profDB.selectedProf = prevProf
			MerchantMasterDB.profFilter = prevMMProf
			papp.activeBracket = "all"
			app.setTab("prof_path")
			drainTimers()
		end

		-- (4) AH-049: KPI Card 1 progress meter scales to effTarget / cappedTarget, returns 0 on levelLocked, and survives layoutKpis & theme switch
		do
			local card1 = papp.ui.kpiCards and papp.ui.kpiCards[1]
			check(card1 ~= nil and card1.progressBar ~= nil and type(papp._updateSkillMeter) == "function",
				"AH-049: KPI Card 1 progressBar and _updateSkillMeter exist")
			local prevPath = papp.lastPathResult
			local prevProf = profDB.selectedProf
			profDB.selectedProf = "poisons"

			-- Case 1: Unlearned Rogue Poisons at Lv 10 (levelLocked = true, defaultStart = 100) -> pct MUST be 0 (not 100/300 = 0.333 or 0.02!)
			papp.lastPathResult = {
				profKey = "poisons", startSkill = 100, targetSkill = 300,
				levelLocked = true, levelCapInfo = { nextReqLv = 20, nextRankName = "Poisons" },
			}
			papp._updateSkillMeter(card1, 100, nil, papp.lastPathResult, 300)
			check(card1.progressBar._frac == 0,
				"AH-049: levelLocked Rogue Poisons sets progressBar._frac == 0 (got " .. tostring(card1.progressBar._frac) .. ")")
			papp.layoutKpis()
			check(card1.progressBar._frac == 0,
				"AH-049: layoutKpis() preserves progressBar._frac == 0 on levelLocked profession (got " .. tostring(card1.progressBar._frac) .. ")")

			-- Case 2: At level cap 150 / 150 Cap -> pct MUST be 1.0 (not 150/300 = 0.5!)
			profDB.selectedProf = "alchemy"
			papp.lastPathResult = {
				profKey = "alchemy", startSkill = 150, targetSkill = 150,
				alreadyAtLevelCap = true, levelCapInfo = { cappedTarget = 150, nextReqLv = 20, nextRankName = "Expert" },
			}
			papp._updateSkillMeter(card1, 150, nil, papp.lastPathResult, 150)
			check(math.abs((card1.progressBar._frac or 0) - 1.0) < 1e-6,
				"AH-049: alreadyAtLevelCap 150/150 sets progressBar._frac == 1.0 (got " .. tostring(card1.progressBar._frac) .. ")")
			papp.layoutKpis()
			check(math.abs((card1.progressBar._frac or 0) - 1.0) < 1e-6,
				"AH-049: layoutKpis() preserves progressBar._frac == 1.0 at level cap (got " .. tostring(card1.progressBar._frac) .. ")")

			-- Case 3: Custom target 30 -> 75 -> pct == 30 / 75 = 0.4 (not 30 / 300 = 0.1!)
			papp.lastPathResult = { profKey = "alchemy", startSkill = 30, targetSkill = 75 }
			papp._updateSkillMeter(card1, 30, nil, papp.lastPathResult, 75)
			check(math.abs((card1.progressBar._frac or 0) - 0.4) < 1e-6,
				"AH-049: Custom target 30->75 divides by effTarget (0.4, got " .. tostring(card1.progressBar._frac) .. ")")
			papp.layoutKpis()
			check(math.abs((card1.progressBar._frac or 0) - 0.4) < 1e-6,
				"AH-049: layoutKpis() preserves effTarget scaling (0.4, got " .. tostring(card1.progressBar._frac) .. ")")

			-- Restore
			profDB.selectedProf = prevProf
			papp.lastPathResult = prevPath
			app.setTab("prof_path")
			drainTimers()
		end
	end

	-- AH-061: sortProfRows numeric tiebreaker, BuildVendorStops consolidated list, shop emptyFs, browse reset knownRecipesOnly, paintPillState isDone
	do
		-- (a) sortProfRows uses activeCol = fallbackCol so numeric fallback sorts numerically (#2 before #10, 500 before 10000)
		check(type(papp._sortProfRows) == "function", "AH-061a: papp._sortProfRows exposed")
		local tieRows = {
			{ sourceLabel = "Trainer", stepNum = 10, lineCost = 10000 },
			{ sourceLabel = "Trainer", stepNum = 2,  lineCost = 500 },
			{ sourceLabel = "Trainer", stepNum = 1,  lineCost = 2000 },
		}
		papp._sortProfRows(tieRows, "sourceLabel", true, "stepNum", { name = true, sourceLabel = true })
		check(tieRows[1].stepNum == 1 and tieRows[2].stepNum == 2 and tieRows[3].stepNum == 10,
			string.format("AH-061a: numeric fallback stepNum sorts 1, 2, 10 (got %s, %s, %s)",
				tostring(tieRows[1].stepNum), tostring(tieRows[2].stepNum), tostring(tieRows[3].stepNum)))
		papp._sortProfRows(tieRows, "sourceLabel", true, "lineCost", { sourceLabel = true })
		check(tieRows[1].lineCost == 500 and tieRows[2].lineCost == 2000 and tieRows[3].lineCost == 10000,
			string.format("AH-061a: numeric fallback lineCost sorts 500, 2000, 10000 (got %s, %s, %s)",
				tostring(tieRows[1].lineCost), tostring(tieRows[2].lineCost), tostring(tieRows[3].lineCost)))

		-- (b) prof_shop passes consolidatedShop (not by_level activeShopList) to MP.BuildVendorStops
		local origBVS = MP.BuildVendorStops
		local capturedStopList = nil
		MP.BuildVendorStops = function(list, fac)
			capturedStopList = list
			return origBVS(list, fac)
		end
		app.setTab("prof_shop")
		if papp.ui.shopByLevelBtn and papp.ui.shopByLevelBtn:GetScript("OnClick") then
			papp.ui.shopByLevelBtn:GetScript("OnClick")(papp.ui.shopByLevelBtn)
		end
		drainTimers()
		local seenShopIDs, dupStopIDs = {}, 0
		for _, row in ipairs(capturedStopList or {}) do
			if row.itemID then
				if seenShopIDs[row.itemID] then dupStopIDs = dupStopIDs + 1 end
				seenShopIDs[row.itemID] = true
			end
		end
		check(capturedStopList ~= nil and dupStopIDs == 0,
			"AH-061b: prof_shop in by_level mode passes consolidatedShop without duplicate itemIDs to MP.BuildVendorStops (dups=" .. tostring(dupStopIDs) .. ")")
		MP.BuildVendorStops = origBVS
		if papp.ui.shopConsolidatedBtn and papp.ui.shopConsolidatedBtn:GetScript("OnClick") then
			papp.ui.shopConsolidatedBtn:GetScript("OnClick")(papp.ui.shopConsolidatedBtn)
		end
		drainTimers()

		-- (c) prof_shop emptyFs references Skill bounds or Reset Filters (not hidden All (1-300) pills)
		local shopEmptyTxt = papp.ui.shopTable and papp.ui.shopTable.emptyFs and papp.ui.shopTable.emptyFs:GetText() or ""
		check(shopEmptyTxt:find("Skill bounds or Reset Filters", 1, true) ~= nil and shopEmptyTxt:find("All (1-300)", 1, true) == nil,
			"AH-061c: prof_shop emptyFs references 'Skill bounds or Reset Filters' (got '" .. shopEmptyTxt .. "')")

		-- (d) prof_browse reset clears knownRecipesOnly (both db and MerchantMasterDB) and browse emptyFs surfaces Known Recipes Only
		local profDB = MP.GetDB()
		app.setTab("prof_browse")
		profDB.knownRecipesOnly = true
		MerchantMasterDB.knownRecipesOnly = true
		app.refresh()
		drainTimers()
		local browseEmptyKnown = papp.ui.browseTable and papp.ui.browseTable.emptyFs and papp.ui.browseTable.emptyFs:GetText() or ""
		check(browseEmptyKnown:find("Known Recipes Only", 1, true) ~= nil,
			"AH-061c: prof_browse emptyFs surfaces 'Known Recipes Only' when active (got '" .. browseEmptyKnown .. "')")
		papp.resetFilters()
		drainTimers()
		check(profDB.knownRecipesOnly == false and MerchantMasterDB.knownRecipesOnly == false,
			"AH-061c: prof_browse resetFilters() clears knownRecipesOnly on both profDB and MerchantMasterDB")

		-- (e) paintPillState styles isDone bracket pills (sets _isDone and dimmed alpha when inactive, resets text color on direct (false,true)->(false,false))
		local bp = papp.ui.bracketPills and papp.ui.bracketPills[2]
		check(bp ~= nil and type(papp._paintPillState) == "function", "AH-061d: bracket pill and _paintPillState exist")
		papp._paintPillState(bp, false, false)
		local baseCol = bp.fs and bp.fs._textColor and { bp.fs._textColor[1], bp.fs._textColor[2], bp.fs._textColor[3] } or nil
		papp._paintPillState(bp, false, true)
		local doneCol = bp.fs and bp.fs._textColor and { bp.fs._textColor[1], bp.fs._textColor[2], bp.fs._textColor[3] } or nil
		check(bp._isDone == true and (not bp.GetAlpha or math.abs((bp:GetAlpha() or 1) - 0.65) < 0.01),
			"AH-061d: inactive isDone bracket pill marks _isDone=true and dims alpha to 0.65")
		-- Direct (false, true) -> (false, false) must reset text color back from accentGreen (not no-op in SetActive)
		papp._paintPillState(bp, false, false)
		local resetCol = bp.fs and bp.fs._textColor and { bp.fs._textColor[1], bp.fs._textColor[2], bp.fs._textColor[3] } or nil
		check(bp._isDone == false and (not bp.GetAlpha or math.abs((bp:GetAlpha() or 0) - 1.0) < 0.01),
			"AH-061d: direct (false, true) -> (false, false) resets _isDone=false and alpha 1.0")
		if baseCol and doneCol and resetCol then
			local doneDiffers = math.abs(doneCol[1] - baseCol[1]) > 0.01 or math.abs(doneCol[2] - baseCol[2]) > 0.01 or math.abs(doneCol[3] - baseCol[3]) > 0.01
			local resetMatches = math.abs(resetCol[1] - baseCol[1]) < 0.01 and math.abs(resetCol[2] - baseCol[2]) < 0.01 and math.abs(resetCol[3] - baseCol[3]) < 0.01
			check(doneDiffers and resetMatches,
				string.format("AH-061d: direct (false,true)->(false,false) resets text color (base=%.2f,%.2f,%.2f done=%.2f,%.2f,%.2f reset=%.2f,%.2f,%.2f)",
					baseCol[1], baseCol[2], baseCol[3], doneCol[1], doneCol[2], doneCol[3], resetCol[1], resetCol[2], resetCol[3]))
		end
		papp._paintPillState(bp, true, true)
		check(bp._isDone == true and (not bp.GetAlpha or math.abs((bp:GetAlpha() or 0) - 1.0) < 0.01),
			"AH-061d: active isDone bracket pill keeps full alpha 1.0")
		papp._paintPillState(bp, false, false)

		app.setTab("prof_path")
		drainTimers()
	end

	-- AH-065: UI_DisenchantHelper 10-row pool, dynamic visibleRows from listCard height, (+N unpriced) summary, spotSub RIGHT anchor
	do
		local DH = ns.DisenchantHelper
		check(DH ~= nil, "AH-065: ns.DisenchantHelper loaded")
		local origCCont = _G.C_Container
		local origNumBags = _G.NUM_BAG_SLOTS
		local origCItem = _G.C_Item
		local origBD = ns.GetItemDEBreakdown
		_G.NUM_BAG_SLOTS = 0
		_G.C_Item = nil
		local bagItems65 = {}
		for s = 1, 9 do
			bagItems65[s] = {
				itemID = 990000 + s,
				iconFileID = 134400,
				hyperlink = "|cff1eff00|Hitem:" .. (990000 + s) .. "::::::::60:::::|h[DE Test Item " .. s .. "]|h|r",
				isBound = false,
			}
		end
		_G.C_Container = {
			GetContainerNumSlots = function(b) return b == 0 and 9 or 0 end,
			GetContainerItemInfo = function(b, s) return b == 0 and bagItems65[s] or nil end,
		}
		ns.GetItemDEBreakdown = function(id)
			local isUnpriced = (id == 990001 or id == 990002)
			local val = (not isUnpriced) and 2500 or nil
			return {
				name = "DE Test Item " .. tostring(id - 990000),
				quality = 2, qualityName = "Uncommon", ilvl = 45, className = "Armor",
				netCopper = val,
				outcomes = { { matRate = 1, minAmount = 1, maxAmount = 1, name = "Vision Dust", evNetRounded = val } },
			}
		end
		DH.Show()
		DH.ScanBags()
		DH.SelectAll()
		local st65 = DH.GetState()
		local f65 = st65.frame
		check(f65 and f65.rows and #f65.rows == 10,
			"AH-065: UI_DisenchantHelper pools 10 rows (got " .. tostring(f65 and f65.rows and #f65.rows) .. ")")
		local sumTxt65 = f65.summaryFs and f65.summaryFs:GetText() or ""
		check(sumTxt65:find("(+2 unpriced)", 1, true) ~= nil,
			"AH-065: summaryFs appends ' (+2 unpriced)' when 2 selected items are unpriced (got '" .. sumTxt65 .. "')")
		-- Dynamic visibleRows from listCard height: 312px -> floor((312-12)/30) = 10 rows -> 9 items fit without scroll
		local prevLcH = f65.listCard:GetHeight()
		f65.listCard:SetHeight(312)
		if f65.listCard:GetScript("OnSizeChanged") then
			f65.listCard:GetScript("OnSizeChanged")(f65.listCard, 380, 312)
		end
		local stTall = DH.GetState()
		check(stTall.visibleRows == 10 and stTall.maxScrollOffset == 0 and f65.rows[9]:IsShown() == true,
			string.format("AH-065: listCard height 312px computes visibleRows=10 and shows row 9 (vr=%s, maxOff=%s)",
				tostring(stTall.visibleRows), tostring(stTall.maxScrollOffset)))
		-- spotSub uses RIGHT anchor (no conflicting TOPRIGHT Y anchor)
		local hasRightAnchor, hasTopRightAnchor = false, false
		for _, pt in ipairs(f65.spotSub._points or {}) do
			if pt[1] == "RIGHT" and pt[2] == f65.spotCard and pt[3] == "RIGHT" and pt[4] == -12 and pt[5] == 0 then
				hasRightAnchor = true
			elseif pt[1] == "TOPRIGHT" then
				hasTopRightAnchor = true
			end
		end
		check(hasRightAnchor and not hasTopRightAnchor,
			"AH-065: spotSub replaces TOPRIGHT with SetPoint('RIGHT', spotCard, 'RIGHT', -12, 0)")
		f65.listCard:SetHeight(prevLcH)
		DH.Hide()
		_G.C_Container = origCCont
		_G.NUM_BAG_SLOTS = origNumBags
		_G.C_Item = origCItem
		ns.GetItemDEBreakdown = origBD
	end
end

print(string.format("PASS: Professor UX suite (%d assertions, 0 failures)", n))
