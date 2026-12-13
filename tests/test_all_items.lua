local ns, _, host = dofile("host_fixture.lua")
local check = host.check

local AI = ns.AllItemsModel
local app = ns.app
local Theme = ns.Theme

check(type(AI) == "table", "ns.AllItemsModel exported")
check(type(ns.AllItems) == "table", "ns.AllItems UI provider exported")

-- 1. Catalog Completeness (includes non-recipe gather goods like Solid Stone 7912)
local catalog = AI.GetCatalog()
check(type(catalog) == "table" and #catalog >= 1000,
	"AllItems catalog includes full catalog entries, got " .. tostring(catalog and #catalog))

local byID = {}
local dupes = 0
local blanks = 0
local typeCounts = {}
for _, entry in ipairs(catalog) do
	if type(entry.itemID) ~= "number" or entry.itemID <= 0 then
		blanks = blanks + 1
	end
	if type(entry.name) ~= "string" or entry.name == "" then
		blanks = blanks + 1
	end
	if byID[entry.itemID] then
		dupes = dupes + 1
	else
		byID[entry.itemID] = entry
	end
	typeCounts[entry.itemType] = (typeCounts[entry.itemType] or 0) + 1
end
check(dupes == 0, "AllItems catalog has 0 duplicate itemIDs, got " .. tostring(dupes))
check(blanks == 0, "AllItems catalog has 0 missing IDs or blank names, got " .. tostring(blanks))
check((typeCounts.gather or 0) >= 30, "Catalog has >=30 gathering items, got " .. tostring(typeCounts.gather))
check((typeCounts.crafted or 0) >= 500, "Catalog has >=500 crafted items, got " .. tostring(typeCounts.crafted))
check((typeCounts.material or 0) >= 50, "Catalog has >=50 material items, got " .. tostring(typeCounts.material))
check((typeCounts.scroll or 0) >= 10, "Catalog has >=10 scroll items, got " .. tostring(typeCounts.scroll))
check((typeCounts.turnin or 0) >= 10, "Catalog has >=10 crate/writ turn-in items, got " .. tostring(typeCounts.turnin))
check((typeCounts.vendor or 0) >= 10, "Catalog has >=10 vendor items, got " .. tostring(typeCounts.vendor))

local solidStone = byID[7912]
check(solidStone ~= nil, "Solid Stone (7912) is present in AllItems catalog")
check(solidStone and solidStone.name == "Solid Stone", "Item 7912 is named 'Solid Stone', got " .. tostring(solidStone and solidStone.name))
check(solidStone and solidStone.prof == "mining" and solidStone.itemType == "gather",
	"Solid Stone is classified under Mining gathering goods")
check(solidStone and (solidStone.usedInCount or 0) > 0,
	"Solid Stone tracks Used In crafting recipes, count=" .. tostring(solidStone and solidStone.usedInCount))

local copperBar = byID[2840]
check(copperBar ~= nil and copperBar.prof == "mining" and copperBar.itemType == "crafted",
	"Copper Bar (2840) is Mining crafted (smelted) item")

-- Check Herbalism & Skinning representation
local hasHerb, hasSkin = false, false
for _, e in ipairs(catalog) do
	if e.prof == "herbalism" and e.itemType == "gather" then hasHerb = true end
	if e.prof == "skinning" and e.itemType == "gather" then hasSkin = true end
end
check(hasHerb, "Catalog contains Herbalism gathering goods")
check(hasSkin, "Catalog contains Skinning gathering goods")

-- 2. Standalone Blizzard Snapshot Evaluation, Pricing & Filtering (zero TSM dependency)
MerchantMasterDB.enableLegacyPriceAddons = false
do
	local b32 = "0123456789ABCDEFGHIJKLMNOPQRSTUV"
	local function enc32(num)
		num = math.floor(tonumber(num) or 0)
		if num <= 0 then return "0" end
		local d = {}
		while num > 0 do
			local rem = num % 32
			d[#d + 1] = b32:sub(rem + 1, rem + 1)
			num = math.floor(num / 32)
		end
		local out = {}
		for i = #d, 1, -1 do out[#out + 1] = d[i] end
		return table.concat(out)
	end
	local econ = (ns.CurrentEconomyInfo and ns.CurrentEconomyInfo().effectiveKey) or "Normal-Horde"
	local snapTs = ((_G.time and _G.time()) or 1794360000) - 300
	local function snapLine(id, minBuyout, marketVal, hist, qty, recent)
		return string.format("%d:%s,%s,%s,%s,%s,%s",
			id, enc32(minBuyout), enc32(marketVal), enc32(hist), enc32(qty), enc32(snapTs), enc32(recent))
	end
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("META", econ,
		string.format([[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=3,heatmapCount=0}]], snapTs))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("LATEST", econ, table.concat({
		snapLine(7912, 1200, 1400, 1350, 85, 1300),
		snapLine(2840, 2500, 2700, 2600, 40, 2600),
		snapLine(2447, 300,  350,  320,  120, 310),
	}, ";"))
	if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
end
check(MerchantMasterDB.enableLegacyPriceAddons == false, "All Items tests run in strict standalone mode")

local evalRows
local completed = false
AI.Start({
	db = MerchantMasterDB,
	econInfo = ns.CurrentEconomyInfo and ns.CurrentEconomyInfo() or {},
	defer = false,
	applyAHCut = true,
}, nil, function(rows)
	evalRows = rows
	completed = true
end)
check(completed and type(evalRows) == "table" and #evalRows == #catalog,
	"AllItemsModel.Start(defer=false) synchronously evaluates all catalog items")

local rowMap = {}
for _, r in ipairs(evalRows) do rowMap[r.itemID] = r end
local ssRow = rowMap[7912]
check(ssRow ~= nil and ssRow.unitAH == 1200 and ssRow.marketValue == 1400 and ssRow.listed == 85,
	string.format("Solid Stone reflects standalone Blizzard snapshot (unitAH=%s, marketValue=%s, listed=%s)",
		tostring(ssRow and ssRow.unitAH), tostring(ssRow and ssRow.marketValue), tostring(ssRow and ssRow.listed)))

-- Mining filter includes both Solid Stone & Copper Bar
local miningAll = AI.FilterSort(evalRows, { profFilter = "mining" }, { key = "name", ascending = true })
local sawSS, sawCB = false, false
for _, r in ipairs(miningAll) do
	check(r.prof == "mining" or (r.profSet and r.profSet.mining), "Mining filter matches only mining items: " .. tostring(r.name))
	if r.itemID == 7912 then sawSS = true end
	if r.itemID == 2840 then sawCB = true end
end
check(sawSS and sawCB, "Mining filter includes both Solid Stone (7912) and Copper Bar (2840)")

-- Mining + Gathering filter keeps Solid Stone, excludes smelted Copper Bar
local miningGather = AI.FilterSort(evalRows, { profFilter = "mining", itemTypes = { gather = true } }, { key = "name", ascending = true })
local sawSSG, sawCBG = false, false
for _, r in ipairs(miningGather) do
	check(r.itemType == "gather", "Gathering type filter excludes non-gather items: " .. tostring(r.name))
	if r.itemID == 7912 then sawSSG = true end
	if r.itemID == 2840 then sawCBG = true end
end
check(sawSSG and not sawCBG, "Mining + Gathering keeps Solid Stone (7912) and excludes smelted Copper Bar (2840)")

-- Herbalism & Skinning filters
local herbRows = AI.FilterSort(evalRows, { profFilter = "herbalism" }, { key = "name", ascending = true })
local skinRows = AI.FilterSort(evalRows, { profFilter = "skinning" }, { key = "name", ascending = true })
check(#herbRows >= 5, "Herbalism filter returns herb items, count=" .. tostring(#herbRows))
check(#skinRows >= 5, "Skinning filter returns skinning items, count=" .. tostring(#skinRows))
for _, r in ipairs(skinRows) do
	check(r.prof == "skinning" or (r.profSet and r.profSet.skinning), "Skinning filter excludes non-skinning items: " .. tostring(r.name))
end

-- Role, sellable, skill range, and search filters
local reagentRows = AI.FilterSort(evalRows, { roleFilter = "reagent" }, { key = "usedInCount", ascending = false })
check(#reagentRows >= 20, "Role='reagent' returns crafting reagents")
for _, r in ipairs(reagentRows) do check((r.usedInCount or 0) > 0, "Role='reagent' requires usedInCount > 0") end

local ahRows = AI.FilterSort(evalRows, { sellableFilter = "yes" }, { key = "itemID", ascending = true })
local bopRows = AI.FilterSort(evalRows, { sellableFilter = "no" }, { key = "itemID", ascending = true })
check(#ahRows > 0 and #bopRows > 0, "Sellable filter partitions AH sellable (" .. #ahRows .. ") and BoP (" .. #bopRows .. ") items")
for _, r in ipairs(bopRows) do check(not r.sellable, "sellableFilter='no' shows non-sellable/BoP items only") end

local searchSS = AI.FilterSort(evalRows, { search = "Solid Stone" }, { key = "itemID", ascending = true })
check(#searchSS == 1 and searchSS[1].itemID == 7912, "Search 'Solid Stone' isolates item 7912")

local skillSub = AI.FilterSort(evalRows, { profFilter = "mining", itemTypes = { gather = true }, skillMin = 125, skillMax = 200 }, { key = "requiredSkill", ascending = true })
check(#skillSub >= 1, "Skill range filter matches Iron/Mithril/Solid Stone tier")
for _, r in ipairs(skillSub) do
	check(r.requiredSkill and r.requiredSkill >= 125 and r.requiredSkill <= 200, "Skill bounds enforced cleanly")
end

-- 3. UI Navigation, Header Fit, Filters, Columns, QuickLook, Stepper & Isolation
app.panel:Show()
if _G.SlashCmdList and _G.SlashCmdList.MERCHANTMASTER then
	_G.SlashCmdList.MERCHANTMASTER("items")
end
check(app.activeTab == "all_items", "/mm items opens the all_items tab, got " .. tostring(app.activeTab))

local ui = app.ui
local view = ui.allItemsView
local tbl = ui.allItemsTable
check(view ~= nil and view:IsShown(), "app.ui.allItemsView is shown on all_items tab")
check(tbl ~= nil and tbl.scrollBox ~= nil, "app.ui.allItemsTable created")

-- Verify 14 header pills including All, Mine, Herb, Skin, Others
check(type(view.profOrder) == "table" and #view.profOrder == 14,
	"Header renders 14 profession pills, got " .. tostring(view.profOrder and #view.profOrder))
for _, key in ipairs({ "all", "mining", "herbalism", "skinning", "others" }) do
	check(view.profBtns[key] ~= nil, "Header pill exists for " .. key)
end

-- Verify 1320px header pill + right button span does not exceed Goblin min width (1036px mainArea)
local pillRightSum = 6
for _, b in ipairs(view.profOrder) do pillRightSum = pillRightSum + b:GetWidth() + 3 end
local rightCtrlSpan = 4 + view.colSettingsBtn:GetWidth() + 6 + view.shopButton:GetWidth() + 6 + view.resetButton:GetWidth() + 6 + view.filtersButton:GetWidth() + 16
check(pillRightSum + rightCtrlSpan < 900,
	string.format("14 pills (%dpx) + right controls (%dpx) leave >=136px gap at Goblin 1036px mainArea", pillRightSum, rightCtrlSpan))

-- Clicking Mine pill filters All Items WITHOUT touching MerchantMasterDB.profFilter (All Recipes)
MerchantMasterDB.profFilter = "alchemy"
MerchantMasterDB.superListColumns = { order = { "name", "profit" }, hidden = { listed = true } }
view.profBtns.mining:Click("LeftButton")
check(MerchantMasterDB.allItemsProfFilter == "mining", "Clicking Mine pill sets db.allItemsProfFilter = 'mining'")
check(MerchantMasterDB.profFilter == "alchemy", "All Items pill click does not mutate All Recipes db.profFilter")

local aiFiltered = ns.AllItems.GetFilteredRows()
check(type(aiFiltered) == "table" and #aiFiltered > 0, "Filtered Mining rows populated after Mine click")
local foundSSInTable = false
for _, r in ipairs(aiFiltered) do
	if r.itemID == 7912 then foundSSInTable = true end
end
check(foundSSInTable, "Mining table view includes Solid Stone (7912)")

-- Column customization isolation & toggle
ns.AllItems.SetColumnVisible("marketValue", true)
check(type(MerchantMasterDB.allItemsColumns) == "table"
	and MerchantMasterDB.allItemsColumns.hidden.marketValue == nil,
	"SetColumnVisible('marketValue', true) updates db.allItemsColumns")
check(MerchantMasterDB.superListColumns.hidden.listed == true
	and #MerchantMasterDB.superListColumns.order == 2,
	"All Items column customization never modifies db.superListColumns")
ns.AllItems.ResetColumns()

-- Sidebar Controls & Filters Popover (must show All Items filters without global recipe Prof grid)
local sbCtrls = ns.AllItems.GetSidebarControls()
check(type(sbCtrls) == "table" and #sbCtrls == 7, "GetSidebarControls returns 7 filter widgets")
check(sbCtrls[1] == view.categoryButton, "GetSidebarControls puts categoryButton first")
view.filtersButton:Click("LeftButton")
check(ui.sidebarOptionsHost and ui.sidebarOptionsHost:IsShown() and ui.sidebarOptionsHost._mode == "filters",
	"Clicking Filters button opens sidebarOptionsHost in filters mode")
if ui.unlockBtn then
	check(not ui.unlockBtn:IsShown(), "All Items Filters popover hides global All Recipes unlockBtn")
end
ui.sidebarOptionsHost:Hide()

-- Quick Look (kind='item') for Solid Stone + "+ Add to Cart"
MerchantMasterDB.shoppingList = {}
app.openQuickLook("item", ssRow, { toggle = false })
local hud = app.superListProvider and app.superListProvider.GetQuickLookFrame()
check(hud ~= nil and hud:IsShown(), "Item Quick Look HUD opens for Solid Stone")
check(hud.kind == "item", "Quick Look kind is 'item', got " .. tostring(hud.kind))
check(hud.title and hud.title:GetText() == "Solid Stone", "Quick Look title is 'Solid Stone'")
check(hud.whereToBuy and (hud.whereToBuy:GetText() or ""):find("^Source:") ~= nil,
	"Item Quick Look displays 'Source:' line, got " .. tostring(hud.whereToBuy and hud.whereToBuy:GetText()))
check(hud.moverEmpty and not hud.moverEmpty:IsShown(),
	"Solid Stone displays Used In recipe movers in Quick Look")

hud.addButton:Click("LeftButton")
check(app.getItemShoppingQty(ssRow) == 1, "Clicking '+ Add to Cart' in Item Quick Look adds Solid Stone qty=1")
local basketEntry
for _, entry in ipairs(MerchantMasterDB.shoppingList or {}) do
	if entry.key == "item:7912" then basketEntry = entry end
end
check(basketEntry ~= nil and basketEntry.itemID == 7912 and basketEntry.qty == 1,
	"Shopping List records direct buy entry key='item:7912', qty=1")

-- Shift Stepper +1 / -1 adjustments
check(app.adjustItemShoppingQty(ssRow, 2) == 3 and app.getItemShoppingQty(ssRow) == 3,
	"adjustItemShoppingQty(+2) increments Solid Stone to 3")
check(app.adjustItemShoppingQty(ssRow, -3) == 0 and app.getItemShoppingQty(ssRow) == 0,
	"adjustItemShoppingQty(-3) removes Solid Stone cleanly when qty reaches 0")

-- Reset button restores All
view.resetButton:Click("LeftButton")
check(MerchantMasterDB.allItemsProfFilter == "all", "Reset button resets db.allItemsProfFilter to 'all'")

-- Theme switch Light -> Dark renders cleanly without error
local prevSkin = Theme.GetSkin()
Theme.SetSkin("standard", true)
Theme.SetMode("light")
check(Theme.GetMode() == "light" and view:IsShown(), "Light mode renders All Items cleanly")
Theme.SetMode("dark")
check(Theme.GetMode() == "dark" and view:IsShown(), "Dark mode renders All Items cleanly")
Theme.SetSkin(prevSkin, true)

-- 4. Craft completion (ownership + cooldown + skills) updates ONLY affected row(s) without restarting load or scroll
do
	-- Ensure All Items is active and fully built in default non-ownedQty sort
	view.resetButton:Click("LeftButton")
	app.refresh()
	local sortState = app.sortState.all_items
	check(sortState and sortState.col == "turnoverPerDay", "Default All Items sort is turnoverPerDay")

	local startCalls, filterSortCalls, setRowsCalls = 0, 0, 0
	local origStart = AI.Start
	local origFilterSort = AI.FilterSort
	local origSetRows = tbl.setRows
	AI.Start = function(...)
		startCalls = startCalls + 1
		return origStart(...)
	end
	AI.FilterSort = function(...)
		filterSortCalls = filterSortCalls + 1
		return origFilterSort(...)
	end
	tbl.setRows = function(...)
		setRowsCalls = setRowsCalls + 1
		return origSetRows(...)
	end

	-- Simulate bag state gaining 17 Solid Stone (7912) from a craft via real BAG_UPDATE_DELAYED + cooldown/skills events
	local origNumSlots = C_Container.GetContainerNumSlots
	local origItemInfo = C_Container.GetContainerItemInfo
	local craftedQty = 17
	C_Container.GetContainerNumSlots = function(b)
		if b == 0 then return 3 end
		return origNumSlots(b)
	end
	C_Container.GetContainerItemInfo = function(b, s)
		if b == 0 and s == 3 then
			return {
				itemID = 7912,
				stackCount = craftedQty,
				iconFileID = 135232,
				hyperlink = "|cffffffff|Hitem:7912::::::::20:::::|h[Solid Stone]|h|r",
			}
		end
		return origItemInfo(b, s)
	end

	host.eventFrame._scripts.OnEvent(host.eventFrame, "BAG_UPDATE_DELAYED")
	app.invalidateRecipeStats("cooldown", { [999111] = true })
	app.invalidateRecipeStats("skills")
	app.refresh()

	check(startCalls == 0, "Craft completion does NOT restart AllItemsModel.Start, calls=" .. tostring(startCalls))
	check(filterSortCalls == 0, "Craft completion on default sort does NOT re-run FilterSort, calls=" .. tostring(filterSortCalls))
	check(setRowsCalls == 0, "Craft completion on default sort does NOT call tbl.setRows (preserves scroll), calls=" .. tostring(setRowsCalls))

	local ssUpdated
	for _, r in ipairs(ns.AllItems.GetRows()) do
		if r.itemID == 7912 then ssUpdated = r; break end
	end
	check(ssUpdated ~= nil and ssUpdated.ownedQty == 17,
		"Targeted craft update sets Solid Stone ownedQty == 17 in place, got " .. tostring(ssUpdated and ssUpdated.ownedQty))

	-- Sorting by ownedQty still avoids restarting Start, while allowing FilterSort to re-order cleanly
	app.sortState.all_items = { col = "ownedQty", asc = false }
	craftedQty = 23
	host.eventFrame._scripts.OnEvent(host.eventFrame, "BAG_UPDATE_DELAYED")
	app.refresh()
	check(startCalls == 0, "Craft update while sorted by ownedQty still avoids restarting AllItemsModel.Start")
	check(filterSortCalls >= 1, "Craft update while sorted by ownedQty re-sorts cleanly via FilterSort")
	check(ssUpdated.ownedQty == 23, "Solid Stone ownedQty updates to 23 when sorting by ownedQty")

	-- Mid-load craft completion must NOT reset incremental build index back to 1
	app.sortState.all_items = { col = "turnoverPerDay", asc = false }
	ns.AllItems.Invalidate() -- full reset for fresh incremental load test
	local origAfter = _G.C_Timer.After
	local timerQ = {}
	_G.C_Timer.After = function(_, fn)
		if type(fn) == "function" then timerQ[#timerQ + 1] = fn end
	end
	startCalls, filterSortCalls, setRowsCalls = 0, 0, 0
	local okMid, errMid = pcall(function()
		app.refresh()
		local _, st = nil, nil
		-- Drain first 4 deferred ticks to advance partway through incremental load
		for step = 1, 4 do
			local batch = timerQ
			timerQ = {}
			for _, fn in ipairs(batch) do fn() end
		end
		check(startCalls == 1, "Incremental mid-load triggered exactly 1 Start, got " .. tostring(startCalls))
		local rowsMid = ns.AllItems.GetRows()
		local loadedBeforeCraft = #(rowsMid or {})
		check(loadedBeforeCraft > 0 and loadedBeforeCraft < #catalog,
			string.format("Mid-load partially evaluated (%d / %d rows) before finishing", loadedBeforeCraft, #catalog))

		-- Finish craft mid-load while still loading
		craftedQty = 31
		host.eventFrame._scripts.OnEvent(host.eventFrame, "BAG_UPDATE_DELAYED")
		app.invalidateRecipeStats("cooldown", { [999112] = true })
		app.refresh()

		check(startCalls == 1, "Craft mid-load did NOT restart AllItemsModel.Start, calls=" .. tostring(startCalls))
		local loadedRightAfterCraft = #(ns.AllItems.GetRows() or {})
		check(loadedRightAfterCraft >= loadedBeforeCraft,
			string.format("Craft mid-load kept loaded rows (%d >= %d)", loadedRightAfterCraft, loadedBeforeCraft))

		-- Finish draining all remaining deferred steps
		local guard = 0
		while #timerQ > 0 and guard < 2000 do
			guard = guard + 1
			local fn = table.remove(timerQ, 1)
			fn()
		end
		check(#timerQ == 0, "Incremental load + mid-load patch completed cleanly")
		local ssMidDone
		for _, r in ipairs(ns.AllItems.GetRows()) do
			if r.itemID == 7912 then ssMidDone = r; break end
		end
		check(ssMidDone ~= nil and ssMidDone.ownedQty == 31,
			"Mid-load craft update yields final ownedQty == 31, got " .. tostring(ssMidDone and ssMidDone.ownedQty))

		-- Background warm -> foreground switch does not restart completed warm build
		ns.AllItems.Invalidate()
		_G.C_Timer.After = origAfter
		app.setTab("dashboard")
		ns.AllItems.WarmInBackground(app.buildAllItemsContext({ defer = false }))
		check(ns.AllItems.HasWarmData(), "WarmInBackground completes warm dataset cleanly")
		startCalls = 0
		app.setTab("all_items")
		check(startCalls == 0, "Opening All Items after WarmInBackground avoids restarting Start, calls=" .. tostring(startCalls))
	end)

	-- Restore stubs & bag state cleanly
	_G.C_Timer.After = origAfter
	AI.Start = origStart
	AI.FilterSort = origFilterSort
	tbl.setRows = origSetRows
	C_Container.GetContainerNumSlots = origNumSlots
	C_Container.GetContainerItemInfo = origItemInfo
	app.bagsDirty = true
	app.bagCountsDirty = true
	if not okMid then error(errMid, 0) end
end

app.superListProvider.CloseQuickLook()

-- 5. Exhaustive filter, column sort, stepper parity, Deep Analysis & performance checks
do
	view.resetButton:Click("LeftButton")
	app.refresh()

	local allRows = ns.AllItems.GetRows()
	local totalCount = #allRows
	check(totalCount == #catalog, string.format("Full All Items load matches catalog (%d == %d)", totalCount, #catalog))

	-- 5a. Every one of the 14 header profession pills filters live UI without touching db.profFilter
	local pillCounts = {}
	MerchantMasterDB.profFilter = "tailoring"
	for _, btn in ipairs(view.profOrder or {}) do
		btn:Click("LeftButton")
		check(MerchantMasterDB.allItemsProfFilter == btn.profKey,
			"Header pill sets db.allItemsProfFilter = " .. tostring(btn.profKey))
		local fRows = ns.AllItems.GetFilteredRows()
		pillCounts[btn.profKey] = #fRows
		if btn.profKey == "all" then
			check(#fRows == totalCount, "'All' pill restores full catalog rows")
		else
			check(#fRows > 0 and #fRows < totalCount,
				string.format("Pill '%s' filters to subset (%d / %d)", tostring(btn.profKey), #fRows, totalCount))
		end
	end
	check(MerchantMasterDB.profFilter == "tailoring", "14-pill sweep preserves All Recipes db.profFilter")
	check(pillCounts.mining < 200 and pillCounts.herbalism < 200 and pillCounts.skinning < 200 and pillCounts.others < 1000,
		"Gathering and Others pills stay cleanly scoped")
	view.profBtns.all:Click("LeftButton")
	check(#ns.AllItems.GetFilteredRows() == totalCount, "Clicking All restores all rows")

	-- 5b. Sidebar filter modes (itemTypes single/multi/clear, 6 roles, 3 trade modes, 7 demand modes, skill bounds, searchBox + Reset)
	local gatherOnly = AI.FilterSort(allRows, { profFilter = "all", itemTypes = { gather = true } }, { key = "turnoverPerDay", ascending = false }, {})
	local gatherAndMat = AI.FilterSort(allRows, { profFilter = "all", itemTypes = { gather = true, material = true } }, { key = "turnoverPerDay", ascending = false }, {})
	check(#gatherOnly > 0 and #gatherAndMat > #gatherOnly and #gatherAndMat < totalCount,
		string.format("Multi-select itemTypes accumulates cleanly (%d < %d < %d)", #gatherOnly, #gatherAndMat, totalCount))

	for _, role in ipairs({ "all", "gather", "reagent", "craftable", "crate_writ", "priced" }) do
		local res = AI.FilterSort(allRows, { profFilter = "all", roleFilter = role }, { key = "turnoverPerDay", ascending = false }, {})
		check(type(res) == "table" and #res <= totalCount, "Role filter '" .. role .. "' executes cleanly")
		if role ~= "all" and role ~= "priced" then
			check(#res > 0 and #res < totalCount,
				string.format("Role '%s' produces strict subset (%d)", role, #res))
		end
	end

	local tradeAll = AI.FilterSort(allRows, { profFilter = "all", sellableFilter = "all" }, { key = "turnoverPerDay", ascending = false }, {})
	local tradeYes = AI.FilterSort(allRows, { profFilter = "all", sellableFilter = "yes" }, { key = "turnoverPerDay", ascending = false }, {})
	local tradeNo = AI.FilterSort(allRows, { profFilter = "all", sellableFilter = "no" }, { key = "turnoverPerDay", ascending = false }, {})
	check(#tradeYes > 0 and #tradeNo > 0 and (#tradeYes + #tradeNo == #tradeAll),
		string.format("Sellable filter exact partition (%d + %d == %d)", #tradeYes, #tradeNo, #tradeAll))

	for _, dem in ipairs({ "all", "monopoly", "high_turn", "hot", "unlisted", "listed", "cold" }) do
		local res = AI.FilterSort(allRows, { profFilter = "all", demandFilter = dem }, { key = "turnoverPerDay", ascending = false }, {})
		check(type(res) == "table" and #res <= totalCount, "Demand filter '" .. dem .. "' executes cleanly")
	end

	-- Sidebar skill min/max EditBox wiring + invalid input normalization
	local minBox = view.skillControl and view.skillControl.minBox
	local maxBox = view.skillControl and view.skillControl.maxBox
	check(minBox ~= nil and maxBox ~= nil, "Sidebar skillControl exposes minBox and maxBox")
	minBox:SetText("125")
	maxBox:SetText("200")
	minBox._scripts.OnEnterPressed(minBox)
	check(MerchantMasterDB.allItemsSkillMin == 125 and MerchantMasterDB.allItemsSkillMax == 200,
		"Skill EditBoxes store db.allItemsSkillMin/Max cleanly")
	local skillRows = ns.AllItems.GetFilteredRows()
	check(#skillRows > 0 and #skillRows < totalCount, "Skill range UI filter narrows table rows")
	for _, r in ipairs(skillRows) do
		check(r.requiredSkill and r.requiredSkill >= 125 and r.requiredSkill <= 200, "UI skill bounds hold for every visible row")
	end
	minBox:SetText("abc")
	minBox._scripts.OnEnterPressed(minBox)
	check(MerchantMasterDB.allItemsSkillMin == nil, "Invalid skill input normalizes bound to nil")

	-- Global searchBox live filter + Reset button
	local sb = ui.searchBox
	check(sb ~= nil, "Global ui.searchBox exists")
	sb:SetText("Solid Stone")
	app.onOverviewSearchChanged(sb, false)
	local searchedRows = ns.AllItems.GetFilteredRows()
	check(#searchedRows == 1 and searchedRows[1].itemID == 7912,
		"Global searchBox 'Solid Stone' narrows All Items live view to item 7912")
	view.resetButton:Click("LeftButton")
	check((sb:GetText() or "") == "" and MerchantMasterDB.allItemsProfFilter == "all"
		and MerchantMasterDB.allItemsSkillMin == nil and MerchantMasterDB.allItemsSkillMax == nil,
		"Reset button clears searchBox, prof pill, and skill bounds")
	check(#ns.AllItems.GetFilteredRows() == totalCount, "Reset button restores all catalog rows")

	-- 5c. All 17 columns sort cleanly (both desc and asc) with empty workspace table
	local colKeys = {
		"name", "categoryLabel", "ownedQty", "listed", "goodScore",
		"unitAH", "vendorSell", "salesPerDay", "turnoverPerDay", "demandSort",
		"usedInCount", "sourceLabel", "marketValue", "craftCost", "profit",
		"requiredSkill", "wowheadURL",
	}
	for _, ck in ipairs(colKeys) do
		local dRes = AI.FilterSort(allRows, { profFilter = "all" }, { key = ck, ascending = false }, {})
		local aRes = AI.FilterSort(allRows, { profFilter = "all" }, { key = ck, ascending = true }, {})
		check(#dRes == totalCount and #aRes == totalCount,
			string.format("Sort column '%s' preserves all %d rows desc+asc", ck, totalCount))
	end

	-- 5d. Shift Quick-Add stepper & row click parity (+1, +5, -1, remove all, Shift+RightButton)
	MerchantMasterDB.shoppingList = {}
	ns.AllItems.SetShiftMode(true)
	check(view.shiftBadge and view.shiftBadge:IsShown(), "Shift mode shows header shiftBadge")
	local boundFrame
	for _, fr in ipairs((tbl.scrollBox and tbl.scrollBox._frames) or {}) do
		if fr.data and fr.shiftStepper then boundFrame = fr; break end
	end
	check(boundFrame ~= nil and boundFrame.shiftStepper:IsShown(),
		"Shift mode renders row stepper on visible row")
	local rowData = boundFrame.data
	boundFrame.shiftStepper.plusBtn:Click("LeftButton")
	check(app.getItemShoppingQty(rowData) == 1, "Stepper '+' LeftButton adds +1")
	boundFrame.shiftStepper.plusBtn:Click("RightButton")
	check(app.getItemShoppingQty(rowData) == 6, "Stepper '+' RightButton adds +5 (1 -> 6)")
	boundFrame.shiftStepper.minusBtn:Click("LeftButton")
	check(app.getItemShoppingQty(rowData) == 5, "Stepper '-' LeftButton removes -1 (6 -> 5)")
	boundFrame.shiftStepper.minusBtn:Click("RightButton")
	check(app.getItemShoppingQty(rowData) == 0, "Stepper '-' RightButton removes all (5 -> 0)")

	local origIsShift = _G.IsShiftKeyDown
	_G.IsShiftKeyDown = function() return true end
	boundFrame:Click("LeftButton")
	check(app.getItemShoppingQty(rowData) == 1, "Shift+LeftClick row adds +1")
	boundFrame:Click("LeftButton")
	check(app.getItemShoppingQty(rowData) == 2, "Second Shift+LeftClick row increments to 2")
	boundFrame:Click("RightButton")
	check(app.getItemShoppingQty(rowData) == 1, "Shift+RightClick row decrements -1 (2 -> 1)")
	_G.IsShiftKeyDown = origIsShift
	ns.AllItems.SetShiftMode(false)
	MerchantMasterDB.shoppingList = {}
	ns.AllItems.RepaintShoppingQty()

	-- 5e. Deep Analysis round-trip from All Items row
	local okDA = app.openDeepAnalysis({ kind = "item", row = ssRow, itemID = 7912 })
	check(okDA == true and app.activeTab == "deep_analysis"
		and app._deepAnalysisReturn and app._deepAnalysisReturn.tab == "all_items",
		"Deep Analysis opens from All Items item row and records return tab = all_items")
	app.setTab("all_items")

	-- 5f. Performance budget verification (chunked cold build + fast warm refresh + targeted craft patch)
	local perfClock = os and os.clock
	local ciScale = (os and os.getenv and (os.getenv("CI") == "true" or os.getenv("GITHUB_ACTIONS") == "true")) and 2.5 or 1.0
	if perfClock then
		ns.AllItems.Invalidate()
		local origAfter = _G.C_Timer.After
		local q = {}
		_G.C_Timer.After = function(_, fn)
			if type(fn) == "function" then q[#q + 1] = fn end
		end
		local okPerf, errPerf = pcall(function()
			app.refresh()
			local batches, maxCbMs = 0, 0
			local guard = 0
			while #q > 0 and guard < 2000 do
				guard = guard + 1
				local cur = q
				q = {}
				for _, fn in ipairs(cur) do
					local t0 = perfClock()
					fn()
					local dt = (perfClock() - t0) * 1000
					batches = batches + 1
					if dt > maxCbMs then maxCbMs = dt end
				end
			end
			check(batches >= 10, "Cold async All Items load yields across multiple batches (" .. tostring(batches) .. ")")
			check(maxCbMs <= 25.0 * ciScale, string.format("Cold All Items max single callback %.3fms <= 25.0ms", maxCbMs))
		end)
		_G.C_Timer.After = origAfter
		if not okPerf then error(errPerf, 0) end

		local ctxWarm = app.buildAllItemsContext()
		local tWarm = perfClock()
		for _ = 1, 5 do
			ns.AllItems.Refresh(ctxWarm)
		end
		local avgWarmMs = ((perfClock() - tWarm) * 1000) / 5
		check(avgWarmMs <= 3.0 * ciScale, string.format("Warm All Items Refresh avg %.3fms <= 3.0ms", avgWarmMs))

		local tPatch = perfClock()
		local patched = ns.AllItems.PatchMeta(nil, { ids = { [7912] = true }, hasOwnership = true })
		local patchMs = (perfClock() - tPatch) * 1000
		check(patched == 1 and patchMs <= 5.0 * ciScale,
			string.format("Targeted craft PatchMeta patched=%d in %.3fms <= 5.0ms", patched, patchMs))
	end
end

-- 6. Feature A: Row dividers, lighter top bar, aligned headers/cells, and Quick Look favButton
do
	local function approx(a, b, eps)
		return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (eps or 0.005)
	end

	view.resetButton:Click("LeftButton")
	app.refresh()

	-- 6a. Lighter top bar, card surface, barSep on headerBar (not top of view), uniform heights & tooltips
	check(view._mmCard ~= nil, "All Items view has NineApple glass_r10 cardBg surface")
	check(view.headerBar and view.headerBar:GetHeight() == 40, "All Items headerBar stays single 40px height")
	check(view.barSep ~= nil and view.barSep:GetHeight() == 1 and view.barSep._parent == view.headerBar,
		"All Items barSep is 1px anchored on headerBar (never directly on view top edge)")
	local barSepPts = view.barSep and view.barSep._points or {}
	check(#barSepPts >= 2 and barSepPts[1][1] == "BOTTOMLEFT" and barSepPts[2][1] == "BOTTOMRIGHT",
		"barSep spans BOTTOMLEFT to BOTTOMRIGHT of headerBar")

	for idx, btn in ipairs(view.profOrder or {}) do
		local expectedW = math.max(28, #(btn.fs and btn.fs:GetText() or "") * 6 + 12)
		check(btn:GetHeight() == 22, "Prof pill #" .. idx .. " height is uniform 22px, got " .. tostring(btn:GetHeight()))
		check(btn:GetWidth() == expectedW,
			string.format("Prof pill #%d width matches formula (%d == %d)", idx, btn:GetWidth(), expectedW))
	end

	local rightBtns = {
		{ btn = view.colSettingsBtn, w = 54, h = 26, name = "Cols" },
		{ btn = view.shopButton,     w = 62, h = 26, name = "Shop" },
		{ btn = view.resetButton,    w = 58, h = 26, name = "Reset" },
		{ btn = view.filtersButton,  w = 78, h = 26, name = "Filters" },
	}
	for _, spec in ipairs(rightBtns) do
		check(spec.btn and spec.btn:GetWidth() == spec.w and spec.btn:GetHeight() == spec.h,
			string.format("%s button is %dx%d", spec.name, spec.w, spec.h))
		GameTooltip:Hide()
		check(spec.btn._scripts and type(spec.btn._scripts.OnEnter) == "function",
			spec.name .. " button registers OnEnter tooltip handler")
		spec.btn._scripts.OnEnter(spec.btn)
		check(GameTooltip:IsShown(), spec.name .. " button hover shows GameTooltip")
		spec.btn._scripts.OnLeave(spec.btn)
		check(not GameTooltip:IsShown(), spec.name .. " button leave hides GameTooltip")
	end

	check(view.shiftBadge and view.shiftBadge._pill and view.shiftBadge._pill.label ~= nil,
		"shiftBadge upgraded to Theme.CreateBadgePill with ._pill.label")
	check(view.shiftBadge:GetHeight() == 22, "shiftBadge height is 22px")
	view.shiftBadge._scripts.OnEnter(view.shiftBadge)
	check(GameTooltip:IsShown(), "shiftBadge hover shows Quick-Add tooltip")
	view.shiftBadge._scripts.OnLeave(view.shiftBadge)
	check(not GameTooltip:IsShown(), "shiftBadge leave hides tooltip")

	ns.AllItems.SetShiftMode(true)
	local sumRightWhenShift = view.summary and view.summary._points and view.summary._points[2]
	check(sumRightWhenShift and sumRightWhenShift[2] == view.shiftBadge,
		"summary anchors left of shiftBadge while Shift Quick-Add mode is active")
	ns.AllItems.SetShiftMode(false)
	local sumRightNormal = view.summary and view.summary._points and view.summary._points[2]
	check(sumRightNormal and sumRightNormal[2] == view.equipmentToggleBtn,
		"summary anchors left of equipmentToggleBtn when Shift Quick-Add mode is off")

	-- 6b. Row divider deduplication & Theme.RegisterWidget callback race across all skins & modes
	local sampleRow
	for _, fr in ipairs((tbl.scrollBox and tbl.scrollBox._frames) or {}) do
		if fr.data and fr.cellGroup then sampleRow = fr; break end
	end
	check(sampleRow ~= nil and sampleRow.sep ~= nil and sampleRow.stripe ~= nil,
		"Sample visible All Items row exposes sep and stripe textures")

	local origSep = sampleRow.sep
	local origStripe = sampleRow.stripe
	local origHl = sampleRow.hl
	local origRegionCount = #{ sampleRow:GetRegions() }
	for _ = 1, 5 do
		ns.AllItems.RepaintVisible()
	end
	check(sampleRow.sep == origSep and sampleRow.stripe == origStripe and sampleRow.hl == origHl,
		"Rebinding pooled row never recreates sep/stripe/hl textures")
	check(#{ sampleRow:GetRegions() } == origRegionCount,
		string.format("Rebinding pooled row does not stack regions (%d == %d)", #{ sampleRow:GetRegions() }, origRegionCount))
	check(sampleRow._sepAnchored == true and sampleRow.sep:GetHeight() == 1,
		"Row separator is anchored once at 1px height")
	local sepPts = sampleRow.sep._points or {}
	check(#sepPts >= 2 and sepPts[1][1] == "BOTTOMLEFT" and sepPts[1][4] == 16
		and sepPts[2][1] == "BOTTOMRIGHT" and sepPts[2][4] == -16,
		"Row separator spans BOTTOMLEFT (+16) to BOTTOMRIGHT (-16)")
	check(sampleRow.stripe._colorTexture and approx(sampleRow.stripe._colorTexture[4], 0),
		"Row stripe texture is cleared to transparent on row bind")

	-- Check cell height matches rowH (22)
	local rowH = tbl.rowHeight or 22
	for _, cell in ipairs(sampleRow.cells or {}) do
		check(cell:GetHeight() == rowH, "Row cell height matches table rowHeight (" .. tostring(rowH) .. ")")
	end

	-- Sweep Standard Light/Dark + all 5 Warcraft skins to confirm soft separator wins callback race & headers style cleanly
	local savedSkin = Theme.GetSkin()
	local savedMode = Theme.GetMode()
	local skinSweep = {
		{ skin = "standard",  mode = "dark",  styled = false },
		{ skin = "standard",  mode = "light", styled = false },
		{ skin = "goblin",    mode = "dark",  styled = true  },
		{ skin = "human",     mode = "dark",  styled = true  },
		{ skin = "night_elf", mode = "dark",  styled = true  },
		{ skin = "orc",       mode = "dark",  styled = true  },
		{ skin = "undead",    mode = "dark",  styled = true  },
	}
	ns.AllItems.SetColumnVisible("wowheadURL", true)
	for _, sw in ipairs(skinSweep) do
		Theme.SetSkin(sw.skin, true)
		if sw.skin == "standard" then Theme.SetMode(sw.mode) end
		local pal = Theme.GetActivePalette and Theme.GetActivePalette() or Theme.PALETTE
		local expectedSepA = ((pal and pal.separator and pal.separator[4]) or 0.45) * 0.45
		local sc = sampleRow.sep._colorTexture
		check(sc ~= nil and approx(sc[4], expectedSepA, 0.01),
			string.format("Row sep stays soft under %s/%s (alpha=%.3f expected=%.3f)",
				sw.skin, sw.mode, tonumber(sc and sc[4]) or -1, expectedSepA))
		local expectedBarSepA = ((pal and pal.separator and pal.separator[4]) or 0.45) * 0.65
		local bsc = view.barSep._colorTexture
		check(bsc ~= nil and approx(bsc[4], expectedBarSepA, 0.01),
			string.format("headerBar barSep stays soft under %s/%s (alpha=%.3f expected=%.3f)",
				sw.skin, sw.mode, tonumber(bsc and bsc[4]) or -1, expectedBarSepA))
		-- Verify styled headers: 26px height, sep hidden, bg cleared, uppercase on custom skins, chevron on active sort, CENTER align honored
		local activeSort = app.sortState.all_items
		for i, col in ipairs(tbl.columns or {}) do
			local hbtn = tbl.headerBtns and tbl.headerBtns[i]
			check(hbtn and hbtn:GetHeight() == 26, "Header btn height is 26 under " .. sw.skin)
			if hbtn.sep then
				check(not hbtn.sep:IsShown(), "Header btn.sep hidden under " .. sw.skin)
			end
			if hbtn.bg and hbtn.bg._colorTexture then
				check(approx(hbtn.bg._colorTexture[4], 0), "Header btn.bg cleared under " .. sw.skin)
			end
			if col.key == "wowheadURL" and hbtn.fs then
				check(hbtn.fs._justifyH == "CENTER", "Header honors col.align='CENTER' for wowheadURL")
			end
			if activeSort and col.key == activeSort.col and hbtn.fs then
				local txt = hbtn.fs:GetText() or ""
				check(txt:find("icon_chevron_down", 1, true) ~= nil,
					"Active sort header uses inline icon_chevron_down texture under " .. sw.skin)
				if sw.styled then
					check(txt:find(string.upper(col.label), 1, true) ~= nil,
						"Styled skin uppercases active header label under " .. sw.skin)
				end
			end
		end
	end
	ns.AllItems.ResetColumns()
	Theme.SetSkin(savedSkin, true)
	if savedSkin == "standard" then Theme.SetMode(savedMode) end

	-- 6c. Quick Look HUD Favorite Star Button (hud.favButton)
	local origWatchlist = ns.Watchlist
	local okQL, errQL = pcall(function()
		ns.Watchlist = nil
		app.openQuickLook("item", ssRow, { toggle = false })
		local hud = app.superListProvider and app.superListProvider.GetQuickLookFrame()
		check(hud ~= nil and hud:IsShown(), "Quick Look opens for favButton geometry check")
		check(hud.title and hud.title:GetWidth() == 418,
			"Quick Look hud.title narrowed to 418px, got " .. tostring(hud.title and hud.title:GetWidth()))
		check(hud.favButton ~= nil and hud.favButton:GetWidth() == 25 and hud.favButton:GetHeight() == 25,
			"Quick Look hud.favButton created at 25x25")
		local favPt = hud.favButton._points and hud.favButton._points[1]
		check(favPt and favPt[4] == 484 and favPt[5] == -20,
			string.format("hud.favButton anchored at x=484, y=-20 (got x=%s, y=%s)", tostring(favPt and favPt[4]), tostring(favPt and favPt[5])))
		local thPt = hud.titleHover and hud.titleHover._points and hud.titleHover._points[1]
		check(hud.titleHover and thPt and (thPt[4] + hud.titleHover:GetWidth()) < 484,
			"titleHover right edge clears hud.favButton at x=484")
		-- Footer buttons untouched
		local addPt = hud.addButton and hud.addButton._points and hud.addButton._points[1]
		local daPt = hud.deepAnalysisButton and hud.deepAnalysisButton._points and hud.deepAnalysisButton._points[1]
		local srchPt = hud.searchButton and hud.searchButton._points and hud.searchButton._points[1]
		check(addPt and addPt[4] == 0 and daPt and daPt[4] == 389 and srchPt and srchPt[4] == 535,
			"Quick Look footer button x positions remain untouched (0, 389, 535)")

		-- Safe no-op click when ns.Watchlist is nil
		hud.favButton:Click("LeftButton")
		check(hud.favButton._isFavorite == false, "Clicking hud.favButton safely no-ops when ns.Watchlist is nil")

		-- Local mock Watchlist to verify toggle, gold/muted tint, tooltip text, theme switch & reopen refresh
		local favStore = {}
		local toggleCount = 0
		ns.Watchlist = {
			IsFavorite = function(target)
				local k = target and (target.key or (tostring(target.kind or "item") .. ":" .. tostring(target.itemID or target.spellID)))
				return k ~= nil and favStore[k] == true
			end,
			Toggle = function(target)
				toggleCount = toggleCount + 1
				local k = target and (target.key or (tostring(target.kind or "item") .. ":" .. tostring(target.itemID or target.spellID)))
				if k then favStore[k] = not favStore[k] end
				return k ~= nil and favStore[k] == true
			end,
		}
		app.superListProvider.RefreshQuickLook()
		check(hud.favButton._isFavorite == false, "Unfavorited item starts unfavorited in hud.favButton")
		hud.favButton._scripts.OnEnter(hud.favButton)
		check(GameTooltip:IsShown() and GameTooltip._lines and GameTooltip._lines[1] == "Add Item to Watchlist",
			"Unfavorited item star tooltip shows 'Add Item to Watchlist'")
		hud.favButton._scripts.OnLeave(hud.favButton)

		hud.favButton:Click("LeftButton")
		check(toggleCount == 1 and hud.favButton._isFavorite == true,
			"Clicking hud.favButton calls ns.Watchlist.Toggle and marks favorite=true")
		local vc = hud.favButton._mmIcon and hud.favButton._mmIcon._vertexColor
		check(vc and approx(vc[1], 1) and approx(vc[2], 0.82) and approx(vc[3], 0.18),
			"Favorited star icon uses gold vertex color {1, 0.82, 0.18, 1}")
		hud.favButton._scripts.OnEnter(hud.favButton)
		check(GameTooltip:IsShown() and GameTooltip._lines and GameTooltip._lines[1] == "Remove Item from Watchlist",
			"Favorited item star tooltip shows 'Remove Item from Watchlist'")
		hud.favButton._scripts.OnLeave(hud.favButton)

		-- Theme switch preserves gold star tint on favorited Quick Look
		Theme.SetSkin("goblin", true)
		vc = hud.favButton._mmIcon and hud.favButton._mmIcon._vertexColor
		check(vc and approx(vc[1], 1) and approx(vc[2], 0.82) and approx(vc[3], 0.18),
			"Theme switch keeps favorited star icon gold")
		Theme.SetSkin(savedSkin, true)
		if savedSkin == "standard" then Theme.SetMode(savedMode) end

		-- Opening a different unfavorited item refreshes star back to muted
		local cbRow = rowMap[2840]
		app.openQuickLook("item", cbRow, { toggle = false })
		check(hud.favButton._isFavorite == false, "Opening unfavorited Copper Bar refreshes favButton to unfavorited")
		local palNow = Theme.GetActivePalette and Theme.GetActivePalette() or Theme.PALETTE
		local muted = (palNow and palNow.textMuted) or { 0.60, 0.60, 0.65, 1 }
		vc = hud.favButton._mmIcon and hud.favButton._mmIcon._vertexColor
		check(vc and approx(vc[1], muted[1], 0.02) and approx(vc[2], muted[2], 0.02) and approx(vc[3], muted[3], 0.02),
			"Unfavorited star icon uses pal.textMuted tint")

		-- Re-opening Solid Stone restores gold star state
		app.openQuickLook("item", ssRow, { toggle = false })
		check(hud.favButton._isFavorite == true, "Re-opening favorited Solid Stone restores gold star state")
		hud.favButton:Click("LeftButton")
		check(toggleCount == 2 and hud.favButton._isFavorite == false, "Second click unfavorites Solid Stone cleanly")
		app.superListProvider.CloseQuickLook()
	end)
	ns.Watchlist = origWatchlist
	if not okQL then error(errQL, 0) end

	-- 6d. Starring a craftable item from All Items Quick Look adds item:<id> (NOT recipe:<spellID>)
	if ns.Watchlist then
		local W = ns.Watchlist
		W.Clear()
		local craftableRow = rowMap[7082] or rowMap[2840]
		check(craftableRow ~= nil, "Found craftable item row in All Items catalog")
		local targetID = craftableRow.itemID
		local targetSpellID = (craftableRow.recipe and (craftableRow.recipe.spellID or craftableRow.recipe.recipeID))
			or (targetID == 7082 and 17562 or 2657)
		-- Ensure row carries a recipe table to prove All Items Quick Look never lets row.recipe.spellID hijack key
		local craftableCopy = {}
		for k, v in pairs(craftableRow) do craftableCopy[k] = v end
		if not craftableCopy.recipe then
			craftableCopy.recipe = { spellID = targetSpellID, outputItemID = targetID }
		end

		app.openQuickLook("item", craftableCopy, { toggle = false })
		local hud = app.superListProvider and app.superListProvider.GetQuickLookFrame()
		check(hud ~= nil and hud:IsShown() and hud.kind == "item",
			"Quick Look opens with kind='item' for craftable All Items row")
		hud.favButton:Click("LeftButton")
		check(W.IsFavorite("item:" .. tostring(targetID)) == true,
			"Starring craftable item from All Items Quick Look adds item:" .. tostring(targetID))
		check(W.IsFavorite("recipe:" .. tostring(targetSpellID)) == false,
			"Starring craftable item from All Items Quick Look does NOT add recipe:" .. tostring(targetSpellID))
		check(hud.favButton._isFavorite == true,
			"Quick Look favButton syncs to favorited for standalone item:" .. tostring(targetID))

		-- Recipe Quick Look for the same output item targets recipe:<spellID> and shows Recipe tooltips
		app.openQuickLook("recipe", {
			key = "recipe:" .. tostring(targetSpellID),
			kind = "recipe",
			spellID = targetSpellID,
			outputItemID = targetID,
			itemID = targetID,
			name = craftableRow.name,
			recipe = craftableCopy.recipe,
		}, { toggle = false })
		check(hud.kind == "recipe" and hud.favButton._isFavorite == false,
			"Recipe Quick Look stays unfavorited when only standalone item:<id> is watched")
		hud.favButton._scripts.OnEnter(hud.favButton)
		check(GameTooltip:IsShown() and GameTooltip._lines and GameTooltip._lines[1] == "Add Recipe to Watchlist",
			"Unfavorited recipe star tooltip shows 'Add Recipe to Watchlist'")
		hud.favButton._scripts.OnLeave(hud.favButton)
		hud.favButton:Click("LeftButton")
		check(W.IsFavorite("recipe:" .. tostring(targetSpellID)) == true
			and W.IsFavorite("item:" .. tostring(targetID)) == true,
			"Starring Recipe Quick Look adds recipe:<spellID> alongside standalone item:<id>")
		hud.favButton._scripts.OnEnter(hud.favButton)
		check(GameTooltip:IsShown() and GameTooltip._lines and GameTooltip._lines[1] == "Remove Recipe from Watchlist",
			"Favorited recipe star tooltip shows 'Remove Recipe from Watchlist'")
		hud.favButton._scripts.OnLeave(hud.favButton)

		app.superListProvider.CloseQuickLook()
		W.Clear()
	end
end

-- 7. Item Category Filter in All Items (Equipment, Armor, Weapons, Consumables, Trade Goods, Recipes, Bags, Quest, Misc)
do
	local function hasAny(list, id)
		for _, r in ipairs(list or {}) do if r.itemID == id then return true end end
		return false
	end
	local uiBaseRows = ns.AllItems.GetRows() or evalRows
	local eqRows = AI.FilterSort(uiBaseRows, { itemCategory = "equipment" }, { key = "name", ascending = true }, {})
	check(#eqRows > 50, "Equipment category returns armor + weapon items, got " .. tostring(#eqRows))
	for _, r in ipairs(eqRows) do
		local cls = ns.ResolveItemClassID(r.itemID)
		check(cls == 2 or cls == 4, "Equipment filter includes only Armor(4) or Weapon(2), got cls=" .. tostring(cls) .. " for " .. tostring(r.name))
	end
	check(not hasAny(eqRows, 13512) and not hasAny(eqRows, 13468), "Equipment excludes Consumables and Trade Goods")

	local consRows = AI.FilterSort(uiBaseRows, { itemCategory = "consumable" }, { key = "name", ascending = true }, {})
	check(#consRows > 50 and hasAny(consRows, 13512) and not hasAny(consRows, 13468),
		"Consumables category includes Flask of Supreme Power (13512) and excludes Black Lotus (13468)")

	local tgRows = AI.FilterSort(uiBaseRows, { itemCategory = "trade_goods" }, { key = "name", ascending = true }, {})
	check(#tgRows > 50 and hasAny(tgRows, 13468) and hasAny(tgRows, 7912),
		"Trade Goods category includes Black Lotus (13468) and Solid Stone (7912)")

	local recRows = AI.FilterSort(uiBaseRows, { itemCategory = "recipe" }, { key = "name", ascending = true }, {})
	check(#recRows > 50, "Recipes & Plans category returns recipe scrolls, got " .. tostring(#recRows))
	for _, r in ipairs(recRows) do
		check(ns.ResolveItemClassID(r.itemID) == 9, "Recipe category includes only ClassID=9")
	end

	local bagRows = AI.FilterSort(uiBaseRows, { itemCategory = "bags" }, { key = "name", ascending = true }, {})
	check(#bagRows >= 20, "Bags & Quivers category returns bags/quivers, got " .. tostring(#bagRows))

	-- Live UI DB integration + Reset Filters restoration
	MerchantMasterDB.allItemsItemCategory = "consumable"
	ns.AllItems.Refresh(app.buildAllItemsContext())
	check(view.categoryButton and (view.categoryButton:GetText() or "") == "Category: Consumables",
		"All Items categoryButton reflects active Category: Consumables")
	local uiShown = ns.AllItems.GetFilteredRows() or {}
	check(#uiShown > 0 and #uiShown < #uiBaseRows and #uiShown == #consRows,
		"All Items view renders filtered Consumables subset (" .. tostring(#uiShown) .. ")")

	app.resetAllItemsFilters()
	check(MerchantMasterDB.allItemsItemCategory == "all"
		and (view.categoryButton:GetText() or "") == "Category: All",
		"resetAllItemsFilters resets allItemsItemCategory and button label back to Category: All")
	check(#(ns.AllItems.GetFilteredRows() or {}) == #uiBaseRows,
		"resetAllItemsFilters restores full catalog count")

	-- Cycle 1 UI regressions: All Items categoryButton tooltip + reset/filters tooltips mention category
	view.categoryButton:GetScript("OnEnter")(view.categoryButton)
	local catTip = table.concat(GameTooltip._lines or {}, "\n")
	check(GameTooltip:IsShown() and catTip:find("Item Category", 1, true) ~= nil
		and catTip:find("Right-click: Category: All", 1, true) ~= nil,
		"All Items categoryButton shows Item Category tooltip with right-click hint")
	view.categoryButton:GetScript("OnLeave")(view.categoryButton)
	check(not GameTooltip:IsShown(), "All Items categoryButton OnLeave hides GameTooltip")

	view.resetButton:GetScript("OnEnter")(view.resetButton)
	local resetTip = table.concat(GameTooltip._lines or {}, "\n"):lower()
	check(resetTip:find("category", 1, true) ~= nil, "All Items resetButton tooltip mentions category")
	view.resetButton:GetScript("OnLeave")(view.resetButton)

	view.filtersButton:GetScript("OnEnter")(view.filtersButton)
	local filtersTip = table.concat(GameTooltip._lines or {}, "\n"):lower()
	check(filtersTip:find("category", 1, true) ~= nil, "All Items filtersButton tooltip mentions category")
	view.filtersButton:GetScript("OnLeave")(view.filtersButton)

	-- Cycle 2 UI regressions: Item Quick Look marks Market value (7D AVG) and Vendor sell (NPC) fixed=true
	local qlData = ns.RecipeStats and ns.RecipeStats.BuildItemQuickLook and ns.RecipeStats.BuildItemQuickLook({ itemID = 13512, name = "Flask of Supreme Power" }, { db = MerchantMasterDB, window = "7d" })
	check(qlData and qlData.overviewRows and qlData.overviewRows[2].key == "marketValue"
		and qlData.overviewRows[2].fixed == true and qlData.overviewRows[2].tag == "7D AVG",
		"Item Quick Look Market value row marked fixed=true with tag '7D AVG'")
	check(qlData and qlData.overviewRows and qlData.overviewRows[3].key == "vendorSell"
		and qlData.overviewRows[3].fixed == true and qlData.overviewRows[3].tag == "NPC",
		"Item Quick Look Vendor sell row marked fixed=true with tag 'NPC'")
end

-- 8. Fast Default Mode vs Equipment Toggle & Non-Recipe Snapshot Union (Teebu's 1728)
do
	-- Reset toggle back to default OFF state
	MerchantMasterDB.includeEquipmentInAllItems = false
	AI.InvalidateCatalog()
	local leanCat = AI.GetCatalog()
	local leanByID = {}
	for _, entry in ipairs(leanCat) do leanByID[entry.itemID] = entry end
	check(not AI.IsEquipmentIncluded(), "Equipment toggle defaults to OFF for fast All Items load")
	check(ns.ArmoryData and ns.ArmoryData.IsLoaded and not ns.ArmoryData.IsLoaded(),
		"With Equipment OFF, ArmoryData (~13,000 items) is NOT decoded during AllItemsModel.GetCatalog()")
	check(#leanCat < 5000 and leanByID[1728] == nil,
		"With Equipment OFF, All Items stays lean (<5000 items, got " .. tostring(#leanCat) .. ") and omits Armory-only Teebu (1728)")

	-- Clicking view.equipmentToggleBtn flips Equipment ON cleanly
	check(view.equipmentToggleBtn ~= nil, "All Items header exposes equipmentToggleBtn toggle")
	view.equipmentToggleBtn:Click("LeftButton")
	check(AI.IsEquipmentIncluded() == true, "Clicking equipmentToggleBtn enables Equipment in All Items")

	local fullCat = AI.GetCatalog()
	local fullByID = {}
	local fullDupes = 0
	for _, entry in ipairs(fullCat) do
		if fullByID[entry.itemID] then
			fullDupes = fullDupes + 1
		else
			fullByID[entry.itemID] = entry
		end
	end
	check(fullDupes == 0 and #fullCat >= 10000,
		"Full interactive AllItems catalog (Equipment ON) has >=10000 unique items and 0 duplicates, got "
			.. tostring(#fullCat) .. " dupes=" .. tostring(fullDupes))

	local teebu = fullByID[1728]
	check(teebu ~= nil, "Armory equipment Teebu's Blazing Longsword (1728) is included when Equipment is ON")
	check(teebu and teebu.name == "Teebu's Blazing Longsword"
		and teebu.itemType == "equipment" and teebu.prof == "equipment" and teebu.categoryLabel == "Weapon",
		"Teebu (1728) maps cleanly to equipment/Weapon in AllItems catalog, got "
			.. tostring(teebu and teebu.name) .. "/" .. tostring(teebu and teebu.itemType) .. "/" .. tostring(teebu and teebu.categoryLabel))

	-- Inject a non-recipe, non-Armory snapshot-only item and verify catalog + evaluation
	local econ = (ns.CurrentEconomyInfo and ns.CurrentEconomyInfo().effectiveKey) or "Normal-Horde"
	local snapTs = ((_G.time and _G.time()) or 1794360000) - 180
	local synthID = 990001
	local origSnapRawEcon = ns.snapshotRaw and ns.snapshotRaw[econ]
	local origSnapParsedEcon = ns.snapshotParsed and ns.snapshotParsed[econ]
	local origName = ns.ITEM_NAMES_BY_ID and ns.ITEM_NAMES_BY_ID[synthID]
	local origClass = ns.ITEM_CLASS and ns.ITEM_CLASS[synthID]
	local b32 = "0123456789ABCDEFGHIJKLMNOPQRSTUV"
	local function enc32(num)
		num = math.floor(tonumber(num) or 0)
		if num <= 0 then return "0" end
		local d = {}
		while num > 0 do
			local rem = num % 32
			d[#d + 1] = b32:sub(rem + 1, rem + 1)
			num = math.floor(num / 32)
		end
		local out = {}
		for i = #d, 1, -1 do out[#out + 1] = d[i] end
		return table.concat(out)
	end
	if ns.ITEM_NAMES_BY_ID then ns.ITEM_NAMES_BY_ID[synthID] = "Synthetic World Drop" end
	if ns.ITEM_CLASS then ns.ITEM_CLASS[synthID] = 0 end
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("META", econ,
		string.format([[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=1,heatmapCount=0}]], snapTs))
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("LATEST", econ,
		string.format("%d:%s,%s,%s,%s,%s,%s",
			synthID, enc32(5500), enc32(6200), enc32(6000), enc32(19), enc32(snapTs), enc32(5800)))
	if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
	if AI.ClearCache then AI.ClearCache("catalog") end

	local withSnapCat = AI.GetCatalog()
	local withSnapByID = {}
	local snapDupes = 0
	for _, entry in ipairs(withSnapCat) do
		if withSnapByID[entry.itemID] then
			snapDupes = snapDupes + 1
		else
			withSnapByID[entry.itemID] = entry
		end
	end
	local synthEntry = withSnapByID[synthID]
	check(snapDupes == 0 and synthEntry ~= nil and synthEntry.name == "Synthetic World Drop",
		"Non-recipe snapshot item (990001) appears in AllItemsModel.GetCatalog() with 0 duplicates")
	check(synthEntry and synthEntry.itemType == "material" and synthEntry.prof == "market",
		"Non-recipe snapshot consumable item maps cleanly into market category")

	local snapEvalRows
	AI.Start({
		db = MerchantMasterDB,
		econInfo = ns.CurrentEconomyInfo and ns.CurrentEconomyInfo() or {},
		defer = false,
		applyAHCut = true,
	}, nil, function(rows)
		snapEvalRows = rows
	end)
	local snapEvalByID = {}
	for _, r in ipairs(snapEvalRows or {}) do snapEvalByID[r.itemID] = r end
	check(snapEvalByID[1728] ~= nil, "AllItemsModel.Start evaluates Teebu (1728) when Equipment is ON")
	check(snapEvalByID[synthID] ~= nil and snapEvalByID[synthID].unitAH == 5500 and snapEvalByID[synthID].listed == 19,
		"AllItemsModel.Start evaluates non-recipe snapshot item (990001) prices and supply")

	-- Toggle back OFF cleanly restores lean state
	view.equipmentToggleBtn:Click("LeftButton")
	check(AI.IsEquipmentIncluded() == false and #AI.GetCatalog() < 5000,
		"Toggling Equipment back OFF restores lean catalog (<5000 items)")

	-- Restore snapshot & catalog state cleanly
	if ns.ITEM_NAMES_BY_ID then ns.ITEM_NAMES_BY_ID[synthID] = origName end
	if ns.ITEM_CLASS then ns.ITEM_CLASS[synthID] = origClass end
	if ns.snapshotRaw then ns.snapshotRaw[econ] = origSnapRawEcon end
	if ns.snapshotParsed then ns.snapshotParsed[econ] = origSnapParsedEcon end
	if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
	if AI.ClearCache then AI.ClearCache("catalog") end
end

-- 11. Wave 1 Regressions: Equip=OFF stability, includeEquipment downgrade, header non-overlap, empty hint & GetDynamicAHCut()
do
	-- 11a. SetEquipmentIncluded is idempotent no-op when value is unchanged
	AI.SetEquipmentIncluded(false)
	local leanCat1 = AI.GetCatalog()
	check(#leanCat1 > 0 and #leanCat1 < 5000, "Lean catalog built with Equipment=OFF")
	AI.SetEquipmentIncluded(false)
	local leanCat2 = AI.GetCatalog()
	check(leanCat2 == leanCat1, "SetEquipmentIncluded(false) no-op preserves cached lean catalog reference")

	-- 11b. Downgrade cleanly from opts={includeEquipment=true} back to Equipment=OFF
	local armoryCat = AI.GetCatalog({ includeEquipment = true })
	check(#armoryCat >= 10000 and armoryCat ~= leanCat1,
		"GetCatalog({includeEquipment=true}) upgrades to full Armory catalog (" .. tostring(#armoryCat) .. ")")
	local downgradedCat = AI.GetCatalog()
	check(#downgradedCat < 5000 and downgradedCat ~= armoryCat,
		"GetCatalog() with Equipment=OFF cleanly downgrades from includeEquipment=true (" .. tostring(#downgradedCat) .. ")")
	local hasTeebuAfterDowngrade = false
	for _, e in ipairs(downgradedCat) do
		if e.itemID == 1728 then hasTeebuAfterDowngrade = true; break end
	end
	check(not hasTeebuAfterDowngrade, "Downgraded Equipment=OFF catalog excludes Armory weapon Teebu (1728)")

	-- 11c. Equip=OFF stability across priceCacheEpoch bumps with dynamic equipment & placeholder IDs in ahPrices
	local dynEquipID = 990077
	local phID = 990078
	local origAh = ns.ahPrices
	local origClsEq = ns.ITEM_CLASS and ns.ITEM_CLASS[dynEquipID]
	local origNmEq = ns.ITEM_NAMES_BY_ID and ns.ITEM_NAMES_BY_ID[dynEquipID]
	local origNmPh = ns.ITEM_NAMES_BY_ID and ns.ITEM_NAMES_BY_ID[phID]
	if ns.ITEM_CLASS then ns.ITEM_CLASS[dynEquipID] = 2 end
	if ns.ITEM_NAMES_BY_ID then
		ns.ITEM_NAMES_BY_ID[dynEquipID] = "Dynamic World Sword"
		ns.ITEM_NAMES_BY_ID[phID] = "[PH] Debug Blade"
	end
	ns.ahPrices = type(ns.ahPrices) == "table" and ns.ahPrices or {}
	local prevEqPrice, prevPhPrice = ns.ahPrices[dynEquipID], ns.ahPrices[phID]
	ns.ahPrices[dynEquipID] = 12345
	ns.ahPrices[phID] = 54321
	AI.InvalidateCatalog()
	local stableCat1 = AI.GetCatalog()
	local foundSkipped = false
	for _, e in ipairs(stableCat1) do
		if e.itemID == dynEquipID or e.itemID == phID then foundSkipped = true; break end
	end
	check(not foundSkipped, "Skipped dynamic equipment & placeholder IDs are excluded when Equipment=OFF")
	ns.priceCacheEpoch = (ns.priceCacheEpoch or 0) + 1
	local stableCat2 = AI.GetCatalog()
	check(stableCat2 == stableCat1,
		"priceCacheEpoch bump with skipped dynamic equipment/placeholder IDs does not rebuild catalog when Equipment=OFF")
	ns.ahPrices[dynEquipID] = prevEqPrice
	ns.ahPrices[phID] = prevPhPrice
	ns.ahPrices = origAh
	if ns.ITEM_CLASS then ns.ITEM_CLASS[dynEquipID] = origClsEq end
	if ns.ITEM_NAMES_BY_ID then
		ns.ITEM_NAMES_BY_ID[dynEquipID] = origNmEq
		ns.ITEM_NAMES_BY_ID[phID] = origNmPh
	end
	AI.InvalidateCatalog()

	-- 11d. Header non-overlap (400px right budget) & duplicate tbl.emptyFs suppressed + Equipment: Off empty hint
	check(tbl.emptyFs == nil, "All Items suppresses duplicate tbl.emptyFs because view.emptyText owns empty state")
	local origW = view:GetWidth()
	view:SetWidth(600)
	ns.AllItems.SetShiftMode(true)
	ns.AllItems.SetShiftMode(false)
	check(view.summary:IsShown() == false,
		"All Items summary hides at 600px width (600 - 168 - 400 = 32 < 64) to prevent header overlap")
	view:SetWidth(700)
	ns.AllItems.SetShiftMode(true)
	ns.AllItems.SetShiftMode(false)
	check(view.summary:IsShown() == true,
		"All Items summary shows at 700px width (700 - 168 - 400 = 132 >= 64)")
	local sumPt = view.summary._points and view.summary._points[2]
	check(sumPt and sumPt[2] == view.equipmentToggleBtn,
		"All Items summary RIGHT anchor stays attached to equipmentToggleBtn when Shift is off")
	if origW and origW > 0 then view:SetWidth(origW) end

	ui.searchBox:SetText("zzz_impossible_no_match_999")
	app.refresh()
	check(view.emptyText and view.emptyText:IsShown() == true, "All Items shows view.emptyText when 0 items match")
	check(tostring(view.emptyText:GetText() or ""):find("Equipment: Off (~13k items hidden)", 1, true) ~= nil,
		"Empty All Items shows Equipment: Off (~13k items hidden) hint when equipment is disabled")
	ui.searchBox:SetText("")
	app.refresh()

	-- 11e. AI.EvaluateItem respects ns.GetDynamicAHCut() (with 0.95 fallback)
	local craftEntry
	for _, e in ipairs(AI.GetCatalog()) do
		if e.bestRecipe and not e.bop then
			local r = (ns.ResolveRecipeReagents and ns.ResolveRecipeReagents(e.bestRecipe)) or e.bestRecipe.reagents
			if type(r) == "table" and #r > 0 then craftEntry = e; break end
		end
	end
	check(craftEntry ~= nil, "Found sellable craftable catalog entry for GetDynamicAHCut test")
	if craftEntry then
		local origGetCut = ns.GetDynamicAHCut
		local origGetPrice = ns.GetItemMarketPrice
		local origSmartCost = ns.ComputeSmartCraftCost
		ns.GetItemMarketPrice = function(id)
			if id == craftEntry.itemID then return 10000, "test" end
			return origGetPrice and origGetPrice(id)
		end
		ns.ComputeSmartCraftCost = function() return 4000 end
		ns.GetDynamicAHCut = function() return 0.15 end
		local row15 = AI.EvaluateItem(craftEntry, { applyAHCut = true }, { econ = "Normal-Horde" })
		check(row15 and row15.profit == 4500,
			"AI.EvaluateItem applies 15% GetDynamicAHCut (10000*0.85 - 4000 = 4500, got " .. tostring(row15 and row15.profit) .. ")")
		ns.GetDynamicAHCut = nil
		local rowFallback = AI.EvaluateItem(craftEntry, { applyAHCut = true }, { econ = "Normal-Horde" })
		check(rowFallback and rowFallback.profit == 5500,
			"AI.EvaluateItem falls back to 0.95 net multiplier when GetDynamicAHCut is nil (got " .. tostring(rowFallback and rowFallback.profit) .. ")")
		ns.GetDynamicAHCut = origGetCut
		ns.GetItemMarketPrice = origGetPrice
		ns.ComputeSmartCraftCost = origSmartCost
	end

	-- 12. R2 AllItems memory & perf regressions (state.bank clear, EMPTY_USED_IN, interned profSet, lazy wowheadURL, dead AI.Invalidate, incremental EnsureLoadedStep, yieldable >1500 mergesort)
	check(AI.Invalidate == nil, "Dead AI.Invalidate export is removed")
	local catR2 = AI.GetCatalog()
	local emptyA, emptyB, profA, profB
	for _, e in ipairs(catR2) do
		if e.usedInCount == 0 then
			if not emptyA then emptyA = e elseif not emptyB then emptyB = e end
		end
		if e.prof == "others" and e.profSet and e.profSet.others then
			if not profA then profA = e elseif not profB then profB = e end
		end
		check(e.wowheadURL == nil, "Catalog entry omits eager wowheadURL string allocation")
		if emptyA and emptyB and profA and profB then break end
	end
	check(emptyA and emptyB and emptyA.usedInRecipes == emptyB.usedInRecipes,
		"Non-reagent catalog entries share single EMPTY_USED_IN table")
	check(profA and profB and profA.profSet == profB.profSet,
		"Same-profession catalog entries share interned profSet table")

	-- state.bank is cleared when AI.Start completes, and evaluated rows omit eager wowheadURL
	local doneRows, doneState
	local _, stR2 = AI.Start({
		db = MerchantMasterDB,
		econInfo = ns.CurrentEconomyInfo and ns.CurrentEconomyInfo() or {},
		defer = false,
	}, nil, function(rows) doneRows = rows end)
	doneState = stR2
	check(doneState and doneState.completed == true and doneState.bank == nil,
		"AI.Start clears state.bank = nil on completion")
	check(doneRows and doneRows[1] and doneRows[1].wowheadURL == nil,
		"Evaluated AllItems row omits eager wowheadURL string")

	-- Lazy wowheadURL renders 'Link' and opens wowhead popup with item URL on click
	ns.AllItems.SetColumnVisible("wowheadURL", true)
	app.refresh()
	local whRowFrame
	for _, fr in ipairs(tbl.scrollBox._frames or {}) do
		if fr.data and fr.cellGroup and fr.cellGroup.cellsByKey and fr.cellGroup.cellsByKey.wowheadURL then
			whRowFrame = fr; break
		end
	end
	check(whRowFrame ~= nil and whRowFrame.cellGroup.cellsByKey.wowheadURL.fs:GetText() == "Link",
		"Lazy wowheadURL column renders 'Link' for item rows")
	if whRowFrame then
		local openedWH
		local origOpenWH = app.openWowheadPopup
		app.openWowheadPopup = function(ca) openedWH = ca end
		whRowFrame.cellGroup.cellsByKey.wowheadURL:Click("LeftButton")
		app.openWowheadPopup = origOpenWH
		check(openedWH and openedWH.wowheadURL == ("https://www.wowhead.com/classic/item=" .. tostring(whRowFrame.data.itemID)),
			"Clicking lazy wowheadURL cell constructs Classic Wowhead item URL on demand")
	end
	ns.AllItems.SetColumnVisible("wowheadURL", false)

	-- Incremental ArmoryData.EnsureLoadedStep drives async Equipment: On without blocking 1 frame
	do
		local origIsLoaded = ns.ArmoryData.IsLoaded
		local origStep = ns.ArmoryData.EnsureLoadedStep
		local origGetAll = ns.ArmoryData.GetAllItems
		local stepCalls, getAllCalls = 0, 0
		local fakeLoaded = false
		ns.ArmoryData.IsLoaded = function() return fakeLoaded end
		ns.ArmoryData.EnsureLoadedStep = function()
			stepCalls = stepCalls + 1
			if stepCalls >= 3 then fakeLoaded = true; return true, 1 end
			return false, stepCalls / 3
		end
		ns.ArmoryData.GetAllItems = function()
			getAllCalls = getAllCalls + 1
			return origGetAll()
		end
		AI.InvalidateCatalog()
		local qStep = {}
		local finishedAsync = false
		AI.Start({
			db = MerchantMasterDB,
			includeEquipment = true,
			econInfo = ns.CurrentEconomyInfo and ns.CurrentEconomyInfo() or {},
			defer = function(fn) qStep[#qStep + 1] = fn end,
		}, nil, function() finishedAsync = true end)
		check(getAllCalls == 0 and stepCalls == 0,
			"Async AI.Start with unloaded ArmoryData does NOT block synchronously on GetAllItems()")
		-- Run first 2 frames: EnsureLoadedStep runs incrementally, GetAllItems still 0
		for _ = 1, 2 do
			local fn = table.remove(qStep, 1)
			if fn then fn() end
		end
		check(stepCalls == 2 and getAllCalls == 0,
			"First 2 deferred frames step ArmoryData.EnsureLoadedStep without calling GetAllItems()")
		-- Run 3rd frame: EnsureLoadedStep finishes, 4th builds catalog
		for _ = 1, 2 do
			local fn = table.remove(qStep, 1)
			if fn then fn() end
		end
		check(stepCalls == 3 and getAllCalls == 1 and not finishedAsync,
			"ArmoryData.EnsureLoadedStep completes on step 3 and builds catalog on step 4")
		ns.ArmoryData.IsLoaded = origIsLoaded
		ns.ArmoryData.EnsureLoadedStep = origStep
		ns.ArmoryData.GetAllItems = origGetAll
		AI.InvalidateCatalog()
	end

	-- AI.FilterSort yields during mergesort when rCount > 1500 and matches table.sort order
	do
		local bigRows = {}
		for i = 1, 1600 do
			bigRows[i] = {
				itemID = i,
				name = "Item " .. tostring(2000 - i),
				prof = "others",
				itemType = "material",
				sellable = true,
				turnoverPerDay = (i % 9 == 0) and nil or ((i * 73) % 10000),
			}
		end
		local yCount = 0
		local syncBig = AI.FilterSort(bigRows, {}, { key = "turnoverPerDay", ascending = false }, {})
		local yieldBig = AI.FilterSort(bigRows, {}, { key = "turnoverPerDay", ascending = false }, {}, function() yCount = yCount + 1 end)
		check(yCount > 15 and #syncBig == #yieldBig,
			"AI.FilterSort yieldable mergesort yields across rCount > 1500 (" .. tostring(yCount) .. " checks)")
		local sameBig = true
		for i = 1, #syncBig do
			if syncBig[i] ~= yieldBig[i] then sameBig = false; break end
		end
		check(sameBig, "AI.FilterSort yieldable mergesort matches table.sort order on 1600 items")
	end

	-- 13. Audit #7: All Items heatPopover Esc + outside-click dismiss without swallowing WASD + safe OnHide cleanup
	do
		local origGetHeatStrip = ns.Pricing and ns.Pricing.GetItemHeatStrip24h
		local origGetHeatmap = ns.Pricing and ns.Pricing.GetItemHeatmap
		local origHasSnaps = ns.HasSnapshots
		local origInCombat = _G.InCombatLockdown
		ns.HasSnapshots = function() return true end
		if ns.Pricing then
			ns.Pricing.GetItemHeatStrip24h = function()
				return { bins = { 1, 2, 3, 4 }, min = 100, max = 400, current = 250 }
			end
			ns.Pricing.GetItemHeatmap = function() return nil end
		end

		ns.AllItems.SetColumnVisible("demandSort", true)
		app.refresh()
		local heatCell
		for _, fr in ipairs(tbl.scrollBox._frames or {}) do
			if fr.data and fr.cellGroup and fr.cellGroup.cellsByKey and fr.cellGroup.cellsByKey.demandSort then
				heatCell = fr.cellGroup.cellsByKey.demandSort
				break
			end
		end
		check(heatCell ~= nil, "Found visible All Items demandSort cell for heatPopover test")
		if heatCell then
			heatCell:Click("LeftButton")
			local pop = ns.AllItems.GetHeatPopover()
			check(pop ~= nil and pop:IsShown() == true, "Clicking demandSort cell opens All Items heatPopover")
			check(pop._events and pop._events.GLOBAL_MOUSE_DOWN == true, "heatPopover registers GLOBAL_MOUSE_DOWN on Show")
			check(pop._events and pop._events.PLAYER_REGEN_DISABLED == true, "heatPopover registers PLAYER_REGEN_DISABLED on Show")
			check(pop.keyboard == true and pop.propagate == true, "heatPopover enables keyboard with propagate=true on Show")

			-- Non-Escape keys (WASD) keep propagate=true and do not close popover
			local onKey = pop:GetScript("OnKeyDown")
			check(type(onKey) == "function", "heatPopover wires OnKeyDown")
			onKey(pop, "W")
			check(pop:IsShown() == true and pop.propagate == true, "heatPopover OnKeyDown('W') does not swallow WASD or close")

			-- ESCAPE consumes key (propagate=false), closes popover, and cleans up safely on OnHide
			onKey(pop, "ESCAPE")
			check(pop:IsShown() == false, "heatPopover OnKeyDown('ESCAPE') hides popover")
			check(pop.propagate == false, "heatPopover ESCAPE sets propagate=false without OnHide resetting it")
			check(pop.keyboard == false, "heatPopover OnHide disables keyboard capture")
			check(pop._events.GLOBAL_MOUSE_DOWN == nil and pop._events.PLAYER_REGEN_DISABLED == nil
				and pop._events.PLAYER_REGEN_ENABLED == nil, "heatPopover OnHide unregisters dismiss/combat events")
			check(pop.ownerCell == nil and pop.itemID == nil and pop.row == nil, "heatPopover OnHide clears owner/item/row refs")

			-- Reopen and verify inside-click keeps open while outside-click dismisses
			heatCell:Click("LeftButton")
			check(pop:IsShown() == true and pop.keyboard == true and pop.propagate == true,
				"Reopening heatPopover restores keyboard=true and propagate=true")
			local onEvent = pop:GetScript("OnEvent")
			check(type(onEvent) == "function", "heatPopover wires OnEvent")
			pop.mouseOver = true
			heatCell.mouseOver = false
			onEvent(pop, "GLOBAL_MOUSE_DOWN")
			check(pop:IsShown() == true, "GLOBAL_MOUSE_DOWN over heatPopover keeps it open")
			pop.mouseOver = false
			heatCell.mouseOver = true
			onEvent(pop, "GLOBAL_MOUSE_DOWN")
			check(pop:IsShown() == true, "GLOBAL_MOUSE_DOWN over ownerCell keeps heatPopover open")
			heatCell.mouseOver = false
			onEvent(pop, "GLOBAL_MOUSE_DOWN")
			check(pop:IsShown() == false and pop._events.GLOBAL_MOUSE_DOWN == nil and pop.keyboard == false,
				"GLOBAL_MOUSE_DOWN outside heatPopover and ownerCell dismisses and cleans up")

			-- Combat lockdown deferral on OnHide finishes cleanly on PLAYER_REGEN_ENABLED
			heatCell:Click("LeftButton")
			check(pop:IsShown() == true, "Reopened heatPopover for combat cleanup test")
			_G.InCombatLockdown = function() return true end
			pop:Hide()
			check(pop._pendingKeyDisable == true and pop._events.PLAYER_REGEN_ENABLED == true,
				"Hiding heatPopover during combat defers keyboard disable to PLAYER_REGEN_ENABLED")
			_G.InCombatLockdown = function() return false end
			onEvent(pop, "PLAYER_REGEN_ENABLED")
			check(pop._pendingKeyDisable == false and pop.keyboard == false and pop.propagate == true
				and pop._events.PLAYER_REGEN_ENABLED == nil,
				"PLAYER_REGEN_ENABLED completes deferred heatPopover keyboard cleanup and unregisters")
		end

		_G.InCombatLockdown = origInCombat
		ns.HasSnapshots = origHasSnaps
		if ns.Pricing then
			ns.Pricing.GetItemHeatStrip24h = origGetHeatStrip
			ns.Pricing.GetItemHeatmap = origGetHeatmap
		end
	end

	-- 14. Audit #15: All Items MODIFIER_STATE_CHANGED registered only when shown and guarded by IsVisible()
	do
		local origIsShift = _G.IsShiftKeyDown
		local origIsVisible = view.IsVisible
		local onEvent = view:GetScript("OnEvent")

		view:Hide()
		check(view._events and view._events.MODIFIER_STATE_CHANGED == nil,
			"All Items unregisters MODIFIER_STATE_CHANGED on Hide")

		view:Show()
		check(view._events and view._events.MODIFIER_STATE_CHANGED == true,
			"All Items registers MODIFIER_STATE_CHANGED on Show")

		-- Simulate minimized/hidden parent: shown=true, IsVisible()=false -> no shift repaint
		local setShiftCalls = 0
		local origSetShift = ns.AllItems.SetShiftMode
		ns.AllItems.SetShiftMode = function(on)
			setShiftCalls = setShiftCalls + 1
			return origSetShift(on)
		end
		view.IsVisible = function() return false end
		_G.IsShiftKeyDown = function() return true end
		if onEvent then onEvent(view, "MODIFIER_STATE_CHANGED") end
		check(setShiftCalls == 0, "All Items skips SetShiftMode repaint when IsVisible() is false")

		view.IsVisible = origIsVisible
		if onEvent then onEvent(view, "MODIFIER_STATE_CHANGED") end
		check(setShiftCalls == 1, "All Items fires SetShiftMode when visible")

		_G.IsShiftKeyDown = function() return false end
		if onEvent then onEvent(view, "MODIFIER_STATE_CHANGED") end
		ns.AllItems.SetShiftMode = origSetShift
		_G.IsShiftKeyDown = origIsShift
	end

	-- 15. Phase-1 P0 regressions (LIST-002, LIST-003, LIST-007, LIST-013)
	do
		-- LIST-013(c): All 7 previously nil Data_Recipes.lua item entries now have static names
		for _, id in ipairs({ 2665, 10647, 10648, 18240, 238786, 238787, 238788 }) do
			local nm = ns.ITEM_NAMES_BY_ID and ns.ITEM_NAMES_BY_ID[id]
			check(type(nm) == "string" and nm ~= "" and not nm:match("^Item #"),
				"LIST-013: Static name populated in Data_Recipes.lua for item " .. tostring(id) .. " (got " .. tostring(nm) .. ")")
		end

		-- LIST-013(b): aiProvider.GetColumnConfig returns a defensive copy (mutating it does not mutate db.allItemsColumns)
		local colCfg1 = ns.AllItems.GetColumnConfig()
		check(type(colCfg1) == "table" and type(colCfg1.order) == "table" and type(colCfg1.hidden) == "table",
			"LIST-013: AllItems.GetColumnConfig returns { order, hidden } table")
		local origFirst = colCfg1.order[1]
		colCfg1.order[1] = "__mutated__"
		colCfg1.hidden.__bogus__ = true
		local colCfg2 = ns.AllItems.GetColumnConfig()
		check(colCfg2.order[1] == origFirst and colCfg2.hidden.__bogus__ == nil,
			"LIST-013: Mutating AllItems.GetColumnConfig() copy does not corrupt SavedVariables")

		-- LIST-002(b): AI.GetCatalog increments catalogVersion when rebuilding on newly discovered ahPrices item
		local prevEquip = MerchantMasterDB.includeEquipmentInAllItems
		MerchantMasterDB.includeEquipmentInAllItems = false
		AI.InvalidateCatalog()
		AI.GetCatalog()
		local sigBeforeDyn = AI.GetCatalogSig()
		local syntheticDynID = 987654
		local origAh = ns.ahPrices
		ns.ahPrices = ns.ahPrices or {}
		local prevDynPrice = ns.ahPrices[syntheticDynID]
		local origItemName = ns.ITEM_NAMES_BY_ID[syntheticDynID]
		ns.ITEM_NAMES_BY_ID[syntheticDynID] = "Synthetic AH Herb"
		ns.ITEM_CLASS[syntheticDynID] = 7
		ns.ahPrices[syntheticDynID] = { price = 500, qty = 5, at = time() }
		ns.priceCacheEpoch = (ns.priceCacheEpoch or 1) + 1
		AI.GetCatalog()
		local sigAfterDyn = AI.GetCatalogSig()
		check(sigAfterDyn ~= sigBeforeDyn,
			"LIST-002: AI.GetCatalog increments catalogVersion on dynamic ahPrices rebuild so GetCatalogSig changes")
		ns.ahPrices[syntheticDynID] = prevDynPrice
		ns.ITEM_NAMES_BY_ID[syntheticDynID] = origItemName
		ns.ITEM_CLASS[syntheticDynID] = nil
		ns.ahPrices = origAh
		MerchantMasterDB.includeEquipmentInAllItems = prevEquip
		AI.InvalidateCatalog()

		-- LIST-002(a) & LIST-013(a): AI.Start resets non-Armory resumeState when asyncArmory=true and validates context signature + invokes onComplete on completed state
		local origIsLoaded = ns.ArmoryData.IsLoaded
		local origStep = ns.ArmoryData.EnsureLoadedStep
		local fakeLoaded = false
		ns.ArmoryData.IsLoaded = function() return fakeLoaded end
		ns.ArmoryData.EnsureLoadedStep = function() fakeLoaded = true; return true, 1 end
		MerchantMasterDB.includeEquipmentInAllItems = true
		AI.InvalidateCatalog()
		local bgCtx = { dataset = "arm_upgrade_test", background = true, defer = false, includeEquipment = true, applyAHCut = true, subCraftMode = "smart" }
		local bgDoneCount = 0
		local _, bgSt = AI.Start(bgCtx, nil, function() bgDoneCount = bgDoneCount + 1 end)
		check(bgSt.completed == true and bgSt.armoryPending == false and bgDoneCount == 1,
			"LIST-002: Background warm builds non-Armory state with armoryPending=false")
		-- Calling AI.Start again on completed state invokes onComplete synchronously (LIST-013a)
		AI.Start(bgCtx, nil, function() bgDoneCount = bgDoneCount + 1 end, bgSt)
		check(bgDoneCount == 2, "LIST-013: Completed AI.Start invokes onComplete synchronously")
		-- Foreground open with asyncArmory=true must reset non-Armory bgSt instead of reusing it
		local fgQ = {}
		local fgCtx = { dataset = "arm_upgrade_test", background = false, defer = function(fn) fgQ[#fgQ + 1] = fn end, includeEquipment = true, applyAHCut = true, subCraftMode = "smart" }
		local fgCancel, fgSt = AI.Start(fgCtx, nil, nil, bgSt)
		check(fgSt ~= bgSt and fgSt.armoryPending == true,
			"LIST-002: Foreground asyncArmory=true resets non-Armory resumeState instead of hiding Armory items")
		if fgCancel then fgCancel() end
		-- Context signature mismatch (applyAHCut flip) resets completed state
		local cutCtx = { dataset = "arm_upgrade_test", background = true, defer = false, includeEquipment = true, applyAHCut = false, subCraftMode = "smart" }
		local _, cutSt = AI.Start(cutCtx, nil, nil, bgSt)
		check(cutSt ~= bgSt, "LIST-013: AI.Start resets state when applyAHCut/context signature changes")
		ns.ArmoryData.IsLoaded = origIsLoaded
		ns.ArmoryData.EnsureLoadedStep = origStep
		MerchantMasterDB.includeEquipmentInAllItems = prevEquip
		AI.InvalidateCatalog()

		-- LIST-002(provider): WarmInBackground (unloaded Armory) -> foreground AllItems.Refresh (async Armory upgrade) -> second Refresh causes 0 extra Start rebuilds
		do
			local origIsLoaded2 = ns.ArmoryData.IsLoaded
			local origStep2 = ns.ArmoryData.EnsureLoadedStep
			local origGetAll2 = ns.ArmoryData.GetAllItems
			local origStart2 = AI.Start
			local origAfter2 = _G.C_Timer.After
			local prevTab2 = app.activeTab
			local fakeLoaded2 = false
			local stepCalls2 = 0
			local startCalls2 = 0
			local q2 = {}
			local okProv, errProv = pcall(function()
				ns.ArmoryData.IsLoaded = function() return fakeLoaded2 end
				ns.ArmoryData.EnsureLoadedStep = function()
					stepCalls2 = stepCalls2 + 1
					if stepCalls2 >= 2 then
						fakeLoaded2 = true
						return true, 1
					end
					return false, 0.5
				end
				ns.ArmoryData.GetAllItems = function()
					return {
						[990777] = { id = 990777, name = "Synthetic Armory Blade", c = 2, sc = 7, q = 3, ilvl = 60, bop = false },
					}
				end
				MerchantMasterDB.includeEquipmentInAllItems = true
				app.setTab("dashboard")
				AI.InvalidateCatalog()
				ns.AllItems.Invalidate()

				-- Startup background warm while on another tab builds non-Armory catalog
				ns.AllItems.WarmInBackground(app.buildAllItemsContext({ defer = false }))
				check(fakeLoaded2 == false and ns.AllItems.HasWarmData() == true,
					string.format("LIST-002: AllItems.WarmInBackground finishes non-Armory warm while Armory stays unloaded (fakeLoaded=%s hasWarm=%s steps=%d)",
						tostring(fakeLoaded2), tostring(ns.AllItems.HasWarmData()), stepCalls2))

				-- Spy on AI.Start and capture async deferred ticks for foreground open
				AI.Start = function(...)
					startCalls2 = startCalls2 + 1
					return origStart2(...)
				end
				_G.C_Timer.After = function(_, fn)
					if type(fn) == "function" then q2[#q2 + 1] = fn end
				end

				-- Opening foreground All Items triggers exactly 1 async Armory upgrade build
				app.setTab("all_items")
				check(startCalls2 == 1 and fakeLoaded2 == false,
					"LIST-002: Foreground AllItems.Refresh starts 1 async Armory build (calls=" .. tostring(startCalls2) .. ", loaded=" .. tostring(fakeLoaded2) .. ")")

				-- Drain async Armory EnsureLoadedStep + catalog upgrade + row evaluation
				local guard2 = 0
				while #q2 > 0 and guard2 < 4000 do
					guard2 = guard2 + 1
					local fn = table.remove(q2, 1)
					fn()
				end
				check(#q2 == 0 and fakeLoaded2 == true and stepCalls2 == 2,
					"LIST-002: Foreground async Armory build drained cleanly (steps=" .. tostring(stepCalls2) .. ")")

				local foundArmoryRow = false
				for _, r in ipairs(ns.AllItems.GetRows() or {}) do
					if r.itemID == 990777 then foundArmoryRow = true; break end
				end
				check(foundArmoryRow == true,
					"LIST-002: Upgraded foreground All Items catalog contains decoded Armory item 990777")

				-- Subsequent foreground AllItems.Refresh must NOT bump catalogVersion or trigger a second Start rebuild
				ns.AllItems.Refresh(app.buildAllItemsContext())
				local guard3 = 0
				while #q2 > 0 and guard3 < 200 do
					guard3 = guard3 + 1
					local fn = table.remove(q2, 1)
					fn()
				end
				check(startCalls2 == 1,
					"LIST-002: Second foreground AllItems.Refresh after async Armory upgrade triggers 0 extra Start rebuilds (calls=" .. tostring(startCalls2) .. ")")
			end)
			_G.C_Timer.After = origAfter2
			AI.Start = origStart2
			ns.ArmoryData.IsLoaded = origIsLoaded2
			ns.ArmoryData.EnsureLoadedStep = origStep2
			ns.ArmoryData.GetAllItems = origGetAll2
			MerchantMasterDB.includeEquipmentInAllItems = prevEquip
			AI.InvalidateCatalog()
			ns.AllItems.Invalidate()
			if prevTab2 then app.setTab(prevTab2) end
			if not okProv then error(errProv, 0) end
		end

		-- LIST-003(a): AI.RepairItems evicts replaced rows from idx.byName so PatchMetaTargeted patches only 1 live row
		local repRows
		local repCtx = { dataset = "list003_test", defer = false, db = MerchantMasterDB, econInfo = ns.CurrentEconomyInfo and ns.CurrentEconomyInfo() or {}, ownedCounts = { ["Solid Stone"] = 10 } }
		AI.Start(repCtx, nil, function(r) repRows = r end)
		for _ = 1, 3 do
			AI.RepairItems(repRows, repCtx, { [7912] = true })
		end
		local patchedAfterRepairs = AI.PatchMetaTargeted(repRows, repCtx, { names = { ["Solid Stone"] = true } })
		check(patchedAfterRepairs == 1,
			"LIST-003: Repeated AI.RepairItems evicts stale rows from idx.byName (PatchMetaTargeted patched=" .. tostring(patchedAfterRepairs) .. ")")
	end

	-- 16. Phase-2 P1 regressions (LIST-017, LIST-022, LIST-023)
	do
		-- LIST-023(a): Lazy AllItems column popover starts unbuilt (0 row frames), builds 17 themed check-pill rows on first open, and refreshes only ONCE
		local pop = view.colSettingsPopover
		check(pop ~= nil and pop._built == false and #(pop.rows or {}) == 0,
			"LIST-023: AllItems colSettingsPopover starts unbuilt at boot (0 eager row frames)")
		local opened = ns.AllItems.ToggleColumnSettings(true)
		check(opened == true and pop:IsShown() and pop._built == true and #pop.rows == 17,
			"LIST-023: ToggleColumnSettings(true) lazily builds all 17 AllItems column rows (got " .. tostring(pop and pop.rows and #pop.rows) .. ")")
		local firstRow = pop.rows[1]
		local secondRow = pop.rows[2]
		check(firstRow and firstRow.checkBtn ~= nil and firstRow.checkBtn.bg ~= nil and firstRow.checkBtn.tick ~= nil,
			"LIST-023: Lazy AllItems column popover uses themed check pills (bg + tick)")
		check(secondRow and secondRow.colKey ~= nil, "LIST-023: Second popover row bound to toggleable column key")
		local toggleKey = secondRow.colKey
		secondRow.checkBtn:Click("LeftButton")
		check(MerchantMasterDB.allItemsColumns and MerchantMasterDB.allItemsColumns.hidden[toggleKey] == true,
			"LIST-023: Clicking themed check pill toggles column hidden state cleanly")
		secondRow.checkBtn:Click("LeftButton")
		check(MerchantMasterDB.allItemsColumns and MerchantMasterDB.allItemsColumns.hidden[toggleKey] == nil,
			"LIST-023: Clicking themed check pill again restores column visibility")
		ns.AllItems.ToggleColumnSettings(false)
		check(not pop:IsShown(), "LIST-023: ToggleColumnSettings(false) hides AllItems column popover")
		local lblSetCalls = 0
		local origLblSetText = firstRow.lbl.SetText
		firstRow.lbl.SetText = function(self, ...)
			lblSetCalls = lblSetCalls + 1
			return origLblSetText(self, ...)
		end
		ns.AllItems.ToggleColumnSettings(true)
		firstRow.lbl.SetText = origLblSetText
		check(lblSetCalls == 1,
			"LIST-023: ToggleColumnSettings(true) runs refreshColumnPopover once instead of twice (calls=" .. tostring(lblSetCalls) .. ")")
		ns.AllItems.ToggleColumnSettings(false)

		-- LIST-023(b): view.profBtns / view.profOrder are pure-Lua proxies (zero hidden WoW Button/FontString frames) and profDropdownBtn filters directly
		for idx, proxy in ipairs(view.profOrder or {}) do
			check(proxy.GetObjectType == nil and not proxy:IsShown(),
				"LIST-023: AllItems profOrder[" .. idx .. "] is a pure-Lua proxy with 0 WoW frame allocation")
		end
		local origOpenDD = Theme.OpenDropDown
		local ddPicked
		Theme.OpenDropDown = function(_, opts, _, onSelect)
			check(type(opts) == "table" and #opts == 14, "LIST-023: profDropdownBtn lists all 14 profession options")
			ddPicked = "herbalism"
			onSelect(ddPicked)
		end
		view.profDropdownBtn:Click("LeftButton")
		Theme.OpenDropDown = origOpenDD
		check(MerchantMasterDB.allItemsProfFilter == "herbalism",
			"LIST-023: Selecting Herbalism via profDropdownBtn sets db.allItemsProfFilter='herbalism'")
		view.resetButton:Click("LeftButton")

		-- LIST-022: Steady RepaintVisible & Refresh skip applyColumnConfig; column mutators and direct table swap trigger it
		app.setTab("all_items")
		app.refresh()
		local origColsRef = tbl.columns
		local colCountBefore = #tbl.columns
		local origLayout = ns.AllItems.Layout
		local layoutFromColApply = 0
		ns.AllItems.Layout = function(...)
			layoutFromColApply = layoutFromColApply + 1
			return origLayout(...)
		end
		ns.AllItems.RepaintVisible()
		ns.AllItems.Refresh(app.buildAllItemsContext())
		check(layoutFromColApply == 0 and tbl.columns == origColsRef and #tbl.columns == colCountBefore,
			"LIST-022: Steady AllItems RepaintVisible + Refresh skip redundant applyColumnConfig (layoutCalls=" .. tostring(layoutFromColApply) .. ")")
		ns.AllItems.SetColumnVisible("marketValue", true)
		check(layoutFromColApply >= 1, "LIST-022: SetColumnVisible bumps column counter and applies new column layout")
		ns.AllItems.ResetColumns()
		ns.AllItems.Layout = origLayout

		-- Direct db.allItemsColumns table swap is detected on next Refresh
		local savedAICols = MerchantMasterDB.allItemsColumns
		MerchantMasterDB.allItemsColumns = { order = { "name", "unitAH", "listed" }, hidden = { categoryLabel = true } }
		ns.AllItems.Refresh(app.buildAllItemsContext())
		check(tbl.columns[2] and tbl.columns[2].key == "unitAH",
			"LIST-022: Direct db.allItemsColumns swap is detected on Refresh via table ref check")
		MerchantMasterDB.allItemsColumns = savedAICols
		ns.AllItems.ResetColumns()

		-- LIST-017(a): AllItems Invalidate('items') reconcile honors ns.app.isBusyDeferringRefresh() fallback
		local origAfter17 = _G.C_Timer.After
		local q17 = {}
		local origBusy17 = app.isBusyDeferringRefresh
		local origSched17 = app.scheduleRefresh
		local origAIRefresh17 = ns.AllItems.Refresh
		local sched17, direct17 = {}, 0
		local ok17, err17 = pcall(function()
			_G.C_Timer.After = function(_, fn) if type(fn) == "function" then q17[#q17 + 1] = fn end end
			app.isBusyDeferringRefresh = function() return true end
			app.scheduleRefresh = function(reason) sched17[#sched17 + 1] = reason end
			ns.AllItems.Refresh = function(...)
				direct17 = direct17 + 1
				return origAIRefresh17(...)
			end
			ns.AllItems.Invalidate("items", { [7912] = true })
			while #q17 > 0 do table.remove(q17, 1)() end
			check(direct17 == 0 and #sched17 == 1 and sched17[1] == "provider_reconcile",
				string.format("LIST-017(a): AllItems items reconcile defers via ns.app.isBusyDeferringRefresh fallback (direct=%d sched=%d)", direct17, #sched17))
		end)
		_G.C_Timer.After = origAfter17
		app.isBusyDeferringRefresh = origBusy17
		app.scheduleRefresh = origSched17
		ns.AllItems.Refresh = origAIRefresh17
		if not ok17 then error(err17, 0) end
	end
end

print(string.format("OK: test_all_items (%d assertions)", host.assertions()))
