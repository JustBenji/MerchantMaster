-- Offline Lua 5.1 verification suite for Feature G: Watchlist (UI_Watchlist.lua)
local ns, _, host = dofile("host_fixture.lua")
local check = host.check

if not ns.Watchlist then
	local chunk = assert(loadfile(host.addonDir .. "UI_Watchlist.lua"))
	chunk("MerchantMaster", ns)
end

local W = ns.Watchlist
local app = ns.app
local Theme = ns.Theme

local function approx(a, b, eps)
	return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (eps or 0.005)
end

local function stripColor(s)
	if type(s) ~= "string" then return "" end
	return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function stripFmt(s)
	if type(s) ~= "string" then return "" end
	local clean = stripColor(s)
	clean = clean:gsub("|TInterface\\MoneyFrame\\UI%-GoldIcon:[^|]+|t", "g")
	clean = clean:gsub("|TInterface\\MoneyFrame\\UI%-SilverIcon:[^|]+|t", "s")
	clean = clean:gsub("|TInterface\\MoneyFrame\\UI%-CopperIcon:[^|]+|t", "c")
	return clean
end

-- 1. Exports & NormalizeKey
check(type(W) == "table", "ns.Watchlist exported")
for _, fn in ipairs({
	"NormalizeKey", "Toggle", "Add", "Remove", "IsFavorite", "IsWatched",
	"FindFavoriteForItem", "GetEntries", "GetCount", "GetVersion",
	"RegisterListener", "EvaluateRows", "GetRows", "GetFilteredRows",
	"FilterSort", "Create", "Refresh", "Layout", "SetShiftMode",
	"CloseHeatPopover", "GetSidebarControls", "GetColumnConfig",
	"SetColumnVisible", "MoveColumn", "ResetColumns", "ToggleColumnSettings",
}) do
	check(type(W[fn]) == "function", "ns.Watchlist." .. fn .. " exported")
end

check(W.NormalizeKey({ kind = "recipe", spellID = 2657, outputItemID = 2840 }) == "recipe:2657",
	"NormalizeKey prefers recipe:<spellID> for recipe tables")
check(W.NormalizeKey({ kind = "recipe", outputItemID = 2840 }) == "item:2840",
	"NormalizeKey falls back to item:<outputItemID> when spellID missing")
check(W.NormalizeKey({ kind = "item", itemID = 4304 }) == "item:4304",
	"NormalizeKey returns item:<itemID> for standalone item tables")
check(W.NormalizeKey(4304) == "item:4304", "NormalizeKey normalizes bare number to item:<id>")
check(W.NormalizeKey("4304") == "item:4304", "NormalizeKey normalizes numeric string to item:<id>")
check(W.NormalizeKey("recipe:2657") == "recipe:2657", "NormalizeKey preserves recipe:<id> string")
check(W.NormalizeKey("item:7912") == "item:7912", "NormalizeKey preserves item:<id> string")
check(W.NormalizeKey(nil) == nil and W.NormalizeKey("") == nil, "NormalizeKey returns nil for empty targets")
do
	local itemKey, itemMeta = W.NormalizeKey({
		kind = "item",
		itemID = 7082,
		row = { recipe = { spellID = 17562, outputItemID = 7082 } },
	})
	check(itemKey == "item:7082" and itemMeta and itemMeta.kind == "item"
		and itemMeta.itemID == 7082 and itemMeta.spellID == nil,
		"NormalizeKey honors explicit kind='item' even when row.recipe.spellID is present")
	local recKey, recMeta = W.NormalizeKey({
		kind = "recipe",
		spellID = 17562,
		outputItemID = 7082,
	})
	check(recKey == "recipe:17562" and recMeta and recMeta.kind == "recipe"
		and recMeta.spellID == 17562 and recMeta.itemID == 7082,
		"NormalizeKey returns recipe:17562 for explicit kind='recipe'")
end

-- Safe behavior when MerchantMasterDB is temporarily nil
do
	local savedDB = _G.MerchantMasterDB
	_G.MerchantMasterDB = nil
	local okNil, errNil = pcall(function()
		check(W.GetCount() == 0, "GetCount safe when MerchantMasterDB is nil")
		W.Add(4304)
		check(W.IsFavorite(4304) == true, "Fallback store works when MerchantMasterDB is nil")
		W.Remove(4304)
		check(W.GetCount() == 0, "Fallback store remove works cleanly")
	end)
	_G.MerchantMasterDB = savedDB
	check(okNil, "Watchlist must be safe when MerchantMasterDB is nil: " .. tostring(errNil))
end

-- 2. Find two real recipes from ns.RECIPES (one we will make profitable, one unprofitable)
local profRecipe, lossRecipe
for _, r in ipairs(ns.RECIPES or {}) do
	if type(r) == "table" and r.spellID and r.spellID > 0 and r.outputItemID and r.outputItemID > 0
		and not r.isEnchant and type(r.reagents) == "table" and #r.reagents > 0
		and (r.numMade or 1) == 1 then
		local canTrade = not ns.IsItemSellable or ns.IsItemSellable(r.outputItemID, r.sellable, r.isEnchant)
		if canTrade then
			local firstRg = r.reagents[1]
			local rgID = firstRg and (firstRg[1] or firstRg.itemID or firstRg.id)
			if rgID and rgID ~= r.outputItemID and rgID ~= 4304 and rgID ~= 7912 then
				if not profRecipe then
					profRecipe = r
				elseif not lossRecipe and r.outputItemID ~= profRecipe.outputItemID then
					lossRecipe = r
					break
				end
			end
		end
	end
end
check(profRecipe ~= nil and lossRecipe ~= nil, "Found two tradeable test recipes in ns.RECIPES")

-- 3. Persistence, Toggle, IsFavorite, FindFavoriteForItem & RegisterListener notifications
W.Clear()
local events = {}
local unreg = W.RegisterListener(function(ev, key, entry)
	events[#events + 1] = { ev = ev, key = key, entry = entry }
end)
local v0 = W.GetVersion()

local fav1, k1 = W.Toggle({ kind = "item", itemID = 4304 }) -- Thick Leather
check(fav1 == true and k1 == "item:4304", "Toggle adds Thick Leather (4304)")
check(W.IsFavorite(4304) == true and W.IsWatched({ kind = "item", itemID = 4304 }) == true,
	"IsFavorite and IsWatched return true for favorited item")
check(W.GetCount() == 1 and W.GetVersion() == v0 + 1, "Count=1 and version incremented")
check(type(MerchantMasterDB.watchlist) == "table" and MerchantMasterDB.watchlist.version == 1
	and type(MerchantMasterDB.watchlist.items["item:4304"]) == "table",
	"Persisted in MerchantMasterDB.watchlist = { version = 1, items = { ... } }")
check(#events == 1 and events[1].ev == "add" and events[1].key == "item:4304",
	"Listener notified on Add")

local favRec, kRec = W.Toggle({ kind = "recipe", recipe = profRecipe })
check(favRec == true and kRec == ("recipe:" .. tostring(profRecipe.spellID)),
	"Toggle adds recipe by spellID")
local foundItem, foundItemKey = W.FindFavoriteForItem(4304)
check(foundItem ~= nil and foundItemKey == "item:4304", "FindFavoriteForItem finds standalone item 4304")
local foundRec, foundRecKey = W.FindFavoriteForItem(profRecipe.outputItemID)
check(foundRec ~= nil and foundRecKey == kRec,
	"FindFavoriteForItem finds favorited recipe via its outputItemID")

local favOff = W.Toggle(4304)
check(favOff == false and W.IsFavorite(4304) == false and W.GetCount() == 1,
	"Second Toggle removes Thick Leather cleanly")
check(#events == 3 and events[3].ev == "remove" and events[3].key == "item:4304",
	"Listener notified on Remove")

unreg()
W.Add(4304)
check(#events == 3, "Unregistered listener receives no further notifications")

-- 4. Mixed Recipe + Standalone Item Evaluation, 7d Trend, and nil-last Sorting
MerchantMasterDB.enableLegacyPriceAddons = false
W.Clear()
W.Add({ kind = "recipe", recipe = profRecipe })
W.Add({ kind = "recipe", recipe = lossRecipe })
W.Add({ kind = "item", itemID = 4304 }) -- Thick Leather (standalone item)
W.Add({ kind = "item", itemID = 7912 }) -- Solid Stone (standalone item)
check(W.GetCount() == 4, "Watchlist seeded with 2 recipes + 2 standalone items")

-- Configure deterministic prices & 7d baselines via synthetic snapshot + MarketScan trend override
local snapItems = {
	[4304] = { minBuyout = 780,  marketValue = 1000, historical = 1000, qty = 45, dailySold = 18.5 }, -- -22% price drop
	[7912] = { minBuyout = 960,  marketValue = 1000, historical = 1000, qty = 80, dailySold = 12.0 }, -- -4% minor dip
	[profRecipe.outputItemID] = { minBuyout = 50000, marketValue = 45000, historical = 45000, qty = 6, dailySold = 3.5 }, -- +11.1%
	[lossRecipe.outputItemID] = { minBuyout = 1000,  marketValue = 1400,  historical = 1400,  qty = 14, dailySold = 2.0 }, -- -28.6% price drop
}
for _, rg in ipairs(profRecipe.reagents or {}) do
	local rid = rg[1] or rg.itemID or rg.id
	if rid and not snapItems[rid] then
		snapItems[rid] = { minBuyout = 500, marketValue = 500, historical = 500, qty = 100, dailySold = 20 }
	end
end
for _, rg in ipairs(lossRecipe.reagents or {}) do
	local rid = rg[1] or rg.itemID or rg.id
	if rid and not snapItems[rid] then
		snapItems[rid] = { minBuyout = 10000, marketValue = 10000, historical = 10000, qty = 30, dailySold = 5 }
	end
end

host.loadSyntheticSnapshots({ items = snapItems })
if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end

local evalRows = W.EvaluateRows(app.buildSuperListContext and app.buildSuperListContext() or { db = MerchantMasterDB })
check(type(evalRows) == "table" and #evalRows == 4, "EvaluateRows returns all 4 watched entries, got " .. tostring(#evalRows))

local byKey = {}
for _, r in ipairs(evalRows) do byKey[r.key] = r end

local tlRow = byKey["item:4304"]
local ssRow = byKey["item:7912"]
local profRow = byKey["recipe:" .. tostring(profRecipe.spellID)]
local lossRow = byKey["recipe:" .. tostring(lossRecipe.spellID)]

check(tlRow ~= nil and tlRow.kind == "item" and tlRow.kindLabel == "Item",
	"Thick Leather evaluated as standalone Item")
check(tlRow.craftCost == nil and tlRow.profit == nil and tlRow.marginPct == nil and tlRow.knownSort == nil,
	"Standalone Thick Leather has craftCost=nil, profit=nil, marginPct=nil, knownSort=nil")
check(tlRow.unitAH == 780 and tlRow.listed == 45,
	string.format("Thick Leather carries live snapshot AH price & qty (unitAH=%s, listed=%s)",
		tostring(tlRow.unitAH), tostring(tlRow.listed)))
check(type(tlRow.trendPct) == "number" and approx(tlRow.trendPct, -22.0, 0.2),
	"Thick Leather 7d trend reflects -22% drop, got " .. tostring(tlRow.trendPct))

check(ssRow ~= nil and ssRow.kind == "item" and ssRow.craftCost == nil and ssRow.profit == nil,
	"Solid Stone evaluated as standalone item with nil craft metrics")
check(type(ssRow.trendPct) == "number" and approx(ssRow.trendPct, -4.0, 0.2),
	"Solid Stone 7d trend reflects -4% dip, got " .. tostring(ssRow.trendPct))

check(profRow ~= nil and profRow.kind == "recipe" and type(profRow.craftCost) == "number"
	and type(profRow.profit) == "number" and profRow.profit > 0
	and type(profRow.marginPct) == "number" and profRow.marginPct > 0
	and (profRow.knownSort == 0 or profRow.knownSort == 1),
	string.format("Profitable recipe evaluated cleanly (craftCost=%s, profit=%s, margin=%s, known=%s)",
		tostring(profRow and profRow.craftCost), tostring(profRow and profRow.profit),
		tostring(profRow and profRow.marginPct), tostring(profRow and profRow.knownSort)))
check(type(profRow.trendPct) == "number" and profRow.trendPct > 0,
	"Profitable recipe shows positive 7d trend, got " .. tostring(profRow.trendPct))

check(lossRow ~= nil and lossRow.kind == "recipe" and type(lossRow.craftCost) == "number"
	and type(lossRow.profit) == "number" and lossRow.profit < 0,
	string.format("Unprofitable recipe evaluated cleanly (craftCost=%s, profit=%s)",
		tostring(lossRow and lossRow.craftCost), tostring(lossRow and lossRow.profit)))
check(type(lossRow.trendPct) == "number" and lossRow.trendPct <= -10,
	"Unprofitable recipe shows >=10% price drop, got " .. tostring(lossRow.trendPct))

-- 5. Verify nil-last numeric sorting in BOTH ascending & descending!
for _, colKey in ipairs({ "craftCost", "profit", "marginPct", "knownSort" }) do
	for _, asc in ipairs({ true, false }) do
		local sorted = W.FilterSort(evalRows, { filter = "all" }, { key = colKey, ascending = asc })
		check(#sorted == 4, "Sort preserves all 4 rows for " .. colKey)
		-- First 2 rows must be the recipes (non-nil), last 2 rows must be standalone items (nil)
		check(sorted[1][colKey] ~= nil and sorted[2][colKey] ~= nil,
			string.format("Non-nil values come first for %s (asc=%s)", colKey, tostring(asc)))
		check(sorted[3][colKey] == nil and sorted[4][colKey] == nil,
			string.format("Nil values pushed to bottom for %s (asc=%s)", colKey, tostring(asc)))
		if asc then
			check(sorted[1][colKey] <= sorted[2][colKey], "Ascending order holds for " .. colKey)
		else
			check(sorted[1][colKey] >= sorted[2][colKey], "Descending order holds for " .. colKey)
		end
	end
end

-- 6. Mount Watchlist UI View, verify Chrome, Filter Pills, Star Removal, Interactions & Theme Sweep
local qlCalls, daCalls, shopCalls = {}, {}, {}
local sortState = { col = "profit", asc = false }

local function testApplyRowHighlight(r)
	local p = Theme.PALETTE
	r.stripe = r:CreateTexture(nil, "BACKGROUND")
	r.stripe:SetAllPoints()
	r.sep = r:CreateTexture(nil, "BORDER")
	r.sep:SetPoint("BOTTOMLEFT", 16, 0)
	r.sep:SetPoint("BOTTOMRIGHT", -16, 0)
	r.sep:SetHeight(1)
	local sc = (p and (p.glassSep or p.separator)) or { 1, 1, 1, 0.08 }
	r.sep:SetColorTexture(sc[1], sc[2], sc[3], sc[4] or 0.08)
	r.hl = r:CreateTexture(nil, "HIGHLIGHT")
	r.hl:SetAllPoints()
	local hc = p and p.glassHover or { 1, 1, 1, 0.06 }
	r.hl:SetColorTexture(hc[1], hc[2], hc[3], hc[4] or 0.06)
	-- Register harsh sep callback on r to test the RegisterWidget callback race fix!
	Theme.RegisterWidget(r, function()
		local pal = Theme.PALETTE
		local nsc = pal and (pal.glassSep or pal.separator)
		if r.sep and nsc then
			r.sep:SetColorTexture(nsc[1], nsc[2], nsc[3], nsc[4] or 0.08)
		end
	end)
end

local hostContainer = CreateFrame("Frame", "TestWatchlistHost", app.panel)
hostContainer:SetSize(1040, 620)
app.activeTab = "watchlist"
app.panel:Show()
hostContainer:Show()

local wlCtx = {
	theme = Theme,
	parent = hostContainer,
	db = MerchantMasterDB,
	rowHeight = 22,
	isActive = function() return hostContainer:IsShown() end,
	getSort = function() return sortState end,
	applyRowHighlight = testApplyRowHighlight,
	openQuickLook = function(kind, row, opts)
		qlCalls[#qlCalls + 1] = { kind = kind, row = row, opts = opts }
		return true
	end,
	openDeepAnalysis = function(spec, ret)
		daCalls[#daCalls + 1] = { spec = spec, ret = ret }
		return true
	end,
	getItemShoppingQty = function(row) return app.getItemShoppingQty and app.getItemShoppingQty(row) or 0 end,
	adjustItemShoppingQty = function(row, delta)
		shopCalls[#shopCalls + 1] = { kind = "item", key = row.key, delta = delta }
		return app.adjustItemShoppingQty and app.adjustItemShoppingQty(row, delta) or 0
	end,
	getRecipeShoppingQty = function(row) return app.getRecipeShoppingQty and app.getRecipeShoppingQty(row) or 0 end,
	adjustRecipeShoppingQty = function(row, delta)
		shopCalls[#shopCalls + 1] = { kind = "recipe", key = row.key or (row.recipe and row.recipe.spellID), delta = delta }
		return app.adjustRecipeShoppingQty and app.adjustRecipeShoppingQty(row, delta) or 0
	end,
}

local view = W.Create(hostContainer, wlCtx)
view:Show()
W.Layout(1040, 620)
W.Refresh(wlCtx)

local tbl = view.table
check(view ~= nil and view:IsShown(), "Watchlist view created and shown")
check(tbl ~= nil and tbl.scrollBox ~= nil, "Watchlist sortable table created")
check(view._mmCard ~= nil, "Watchlist view has NineApple glass_r10 cardBg surface")
check(view.headerBar and view.headerBar:GetHeight() == 40, "Watchlist headerBar height is 40px")
check(view.barSep ~= nil and view.barSep:GetHeight() == 1 and view.barSep._parent == view.headerBar,
	"Watchlist barSep is 1px anchored on headerBar bottom edge (not view top edge)")
local barSepPts = view.barSep._points or {}
check(#barSepPts >= 2 and barSepPts[1][1] == "BOTTOMLEFT" and barSepPts[2][1] == "BOTTOMRIGHT",
	"barSep spans BOTTOMLEFT to BOTTOMRIGHT of headerBar")

-- Verify 5 filter pills (24px per UIUX-03)
check(type(view.filterOrder) == "table" and #view.filterOrder == 5,
	"Header renders 5 filter pills, got " .. tostring(view.filterOrder and #view.filterOrder))
for idx, key in ipairs({ "all", "recipes", "items", "profitable", "price_drop" }) do
	local btn = view.filterBtns[key]
	check(btn ~= nil and btn:GetHeight() == 24, "Filter pill '" .. key .. "' exists at 24px height")
	check(view.filterOrder[idx] == btn, "Filter pill order matches spec at index " .. idx)
end

-- Verify 4 right buttons (26px) + ASCII tooltips + shiftBadge CreateBadgePill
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
	spec.btn._scripts.OnEnter(spec.btn)
	check(GameTooltip:IsShown(), spec.name .. " tooltip shows on hover")
	spec.btn._scripts.OnLeave(spec.btn)
	check(not GameTooltip:IsShown(), spec.name .. " tooltip hides on leave")
end

check(view.shiftBadge and view.shiftBadge._pill and view.shiftBadge._pill.label ~= nil
	and view.shiftBadge:GetHeight() == 22,
	"shiftBadge uses Theme.CreateBadgePill at 22px height")
W.SetShiftMode(true)
check(view.shiftBadge:IsShown(), "SetShiftMode(true) reveals shiftBadge")
W.SetShiftMode(false)
check(not view.shiftBadge:IsShown(), "SetShiftMode(false) hides shiftBadge")

-- Verify 18 default visible columns + minWidth budget <= 996 + Cols popover toggle
check(#tbl.columns == 18, "Watchlist defaults to 18 visible columns, got " .. tostring(#tbl.columns))
local expectedDefaultCols = {
	"fav", "name", "kindLabel", "knownSort", "ownedQty", "listed",
	"unitAH", "portfolioQty", "portfolioValue", "portfolioChangePct",
	"craftCost", "profit", "marginPct", "salesPerDay", "demandSort", "trend24hDelta", "trend24hPct", "trendPct",
}
local minBudget = 4
for i, k in ipairs(expectedDefaultCols) do
	check(tbl.columns[i] and tbl.columns[i].key == k,
		string.format("Default column #%d is %s (got %s)", i, k, tostring(tbl.columns[i] and tbl.columns[i].key)))
	minBudget = minBudget + ((tbl.columns[i] and (tbl.columns[i].minWidth or tbl.columns[i].width)) or 0) + 5
end
check(minBudget <= 996,
	string.format("18 default columns fit cleanly inside 1020px viewport (minBudget=%d <= 996)", minBudget))
W.SetColumnVisible("vendorSell", true)
check(#tbl.columns == 19 and MerchantMasterDB.watchlistColumns.hidden.vendorSell == nil,
	"SetColumnVisible('vendorSell', true) shows optional column and persists in watchlistColumns")
check(W.ToggleColumnSettings(true) == true and view.colSettingsPopover:IsShown(), "Cols popover opens")
do
	local popLabels = {}
	for _, r in ipairs((view.colSettingsPopover and view.colSettingsPopover.rows) or {}) do
		if r.colKey and r.lbl then
			popLabels[r.colKey] = r.lbl:GetText()
		end
	end
	check(popLabels.portfolioQty == "Portfolio Amount"
		and popLabels.portfolioValue == "Portfolio"
		and popLabels.portfolioChangePct == "Portfolio Change",
		"Cols popover labels portfolioQty='Portfolio Amount', portfolioValue='Portfolio', portfolioChangePct='Portfolio Change'")
end
check(W.ToggleColumnSettings(false) == false and not view.colSettingsPopover:IsShown(), "Cols popover closes")
W.ResetColumns()
check(#tbl.columns == 18, "ResetColumns restores 18 default columns")

-- Verify standalone Thick Leather renders muted "-" for craftCost, profit, marginPct, knownSort
local tlFrame
for _, fr in ipairs(tbl.scrollBox._frames or {}) do
	if fr:IsShown() and fr.data and fr.data.key == "item:4304" then
		tlFrame = fr
		break
	end
end
check(tlFrame ~= nil and tlFrame.cellGroup ~= nil, "Thick Leather row frame bound in Watchlist table")
for _, dashCol in ipairs({ "craftCost", "profit", "marginPct", "knownSort" }) do
	local cell = tlFrame.cellGroup.cellsByKey[dashCol]
	check(cell ~= nil and cell.fs ~= nil, "Thick Leather cell exists for " .. dashCol)
	local txt = stripColor(cell.fs:GetText() or "")
	check(txt == "-", string.format("Standalone Thick Leather renders '-' for %s (got %q)", dashCol, txt))
end

-- 7. Filter Pill Clicks (All, Recipes, Items, Profitable, Price Drop) + Reset
view.filterBtns.recipes:Click("LeftButton")
check(#W.GetFilteredRows() == 2, "Recipes pill shows 2 recipes, got " .. tostring(#W.GetFilteredRows()))
for _, r in ipairs(W.GetFilteredRows()) do check(r.kind == "recipe", "Recipes filter excludes standalone items") end

view.filterBtns.items:Click("LeftButton")
check(#W.GetFilteredRows() == 2, "Items pill shows 2 standalone items, got " .. tostring(#W.GetFilteredRows()))
for _, r in ipairs(W.GetFilteredRows()) do check(r.kind == "item", "Items filter excludes recipes") end

view.filterBtns.profitable:Click("LeftButton")
local profFiltered = W.GetFilteredRows()
check(#profFiltered == 1 and profFiltered[1].key == ("recipe:" .. tostring(profRecipe.spellID)),
	"Profitable pill isolates the 1 profitable recipe, got " .. tostring(#profFiltered))

view.filterBtns.price_drop:Click("LeftButton")
local dropFiltered = W.GetFilteredRows()
check(#dropFiltered == 2, "Price Drop pill shows the 2 entries with <= -10% drop (Thick Leather & lossRecipe), got " .. tostring(#dropFiltered))
local dropKeys = {}
for _, r in ipairs(dropFiltered) do dropKeys[r.key] = true end
check(dropKeys["item:4304"] == true and dropKeys["recipe:" .. tostring(lossRecipe.spellID)] == true
	and not dropKeys["item:7912"] and not dropKeys["recipe:" .. tostring(profRecipe.spellID)],
	"Price Drop pill includes -22% Thick Leather and -28.6% lossRecipe, excludes -4% Solid Stone and +11% profRecipe")

view.resetButton:Click("LeftButton")
check(MerchantMasterDB.watchlistFilter == "all" and #W.GetFilteredRows() == 4,
	"Reset button restores All pill and all 4 watched entries")

-- 8. Row Clicks: Left-Click -> Quick Look, Right-Click -> Deep Analysis, Shift-Click -> Shopping List
local nameCell = tlFrame.cellGroup.cellsByKey.name
nameCell:Click("LeftButton")
check(#qlCalls == 1 and qlCalls[1].kind == "item" and qlCalls[1].row.itemID == 4304,
	"Left-clicking standalone item row opens Item Quick Look")

nameCell:Click("RightButton")
check(#daCalls == 1 and daCalls[1].spec.kind == "item" and daCalls[1].spec.itemID == 4304
	and daCalls[1].ret and daCalls[1].ret.tab == "watchlist",
	"Right-clicking standalone item row opens Deep Analysis with return tab = watchlist")

local origIsShift = _G.IsShiftKeyDown
_G.IsShiftKeyDown = function() return true end
nameCell:Click("LeftButton")
check(#shopCalls == 1 and shopCalls[1].delta == 1, "Shift+LeftClick adds +1 to Shopping List")
_G.IsShiftKeyDown = origIsShift

-- 9. Light/Dark + All 5 Warcraft Skins (including Goblin Baron) Repaint & RegisterWidget Race Check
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
for _, sw in ipairs(skinSweep) do
	Theme.SetSkin(sw.skin, true)
	if sw.skin == "standard" then Theme.SetMode(sw.mode) end
	local pal = Theme.GetActivePalette and Theme.GetActivePalette() or Theme.PALETTE
	local expectedSepA = ((pal and pal.separator and pal.separator[4]) or 0.45) * 0.45
	local sc = tlFrame.sep and tlFrame.sep._colorTexture
	check(sc ~= nil and approx(sc[4], expectedSepA, 0.01),
		string.format("Watchlist row sep wins RegisterWidget race under %s/%s (alpha=%.3f expected=%.3f)",
			sw.skin, sw.mode, tonumber(sc and sc[4]) or -1, expectedSepA))
	local expectedBarSepA = ((pal and pal.separator and pal.separator[4]) or 0.45) * 0.65
	local bsc = view.barSep and view.barSep._colorTexture
	check(bsc ~= nil and approx(bsc[4], expectedBarSepA, 0.01),
		string.format("Watchlist barSep stays soft under %s/%s (alpha=%.3f expected=%.3f)",
			sw.skin, sw.mode, tonumber(bsc and bsc[4]) or -1, expectedBarSepA))
	for i, col in ipairs(tbl.columns or {}) do
		local hbtn = tbl.headerBtns and tbl.headerBtns[i]
		check(hbtn and hbtn:GetHeight() == 26, "Header btn height is 26 under " .. sw.skin)
		if col.key == sortState.col and hbtn.fs then
			local txt = hbtn.fs:GetText() or ""
			check(txt:find("icon_chevron_down", 1, true) ~= nil,
				"Active sort header renders chevron under " .. sw.skin)
			if sw.styled then
				check(txt:find(string.upper(col.label), 1, true) ~= nil,
					"Styled skin uppercases header label under " .. sw.skin)
			end
		end
	end
end
Theme.SetSkin(savedSkin, true)
if savedSkin == "standard" then Theme.SetMode(savedMode) end

-- 10. Clicking Star Cell Removes Item from Watchlist View, 3-Way Quick Look Sync & Empty State
local favCell = tlFrame.cellGroup.cellsByKey.fav
check(favCell ~= nil and favCell.starIcon ~= nil, "Star column cell renders starIcon texture")
favCell:Click("LeftButton")
check(W.IsFavorite(4304) == false and W.GetCount() == 3 and #W.GetFilteredRows() == 3,
	"Clicking star column removes Thick Leather from Watchlist and refreshes view immediately")

-- Verify 3-way sync with real Quick Look hud.favButton
do
	app.panel:Show()
	view:Show()
	local ssEvalRow = { key = "item:4304", itemID = 4304, outputItemID = 4304, name = "Thick Leather", sellable = true, unitAH = 780, listed = 45 }
	app.openQuickLook("item", ssEvalRow, { toggle = false })
	local hud = app.superListProvider and app.superListProvider.GetQuickLookFrame and app.superListProvider.GetQuickLookFrame()
	if hud and hud.favButton then
		check(hud.favButton._isFavorite == false, "Quick Look favButton reflects unfavorited Thick Leather")
		hud.favButton:Click("LeftButton")
		check(hud.favButton._isFavorite == true and W.IsFavorite(4304) == true and W.GetCount() == 4 and #W.GetFilteredRows() == 4,
			"Clicking Quick Look favButton adds Thick Leather to Watchlist and live-refreshes Watchlist table")
		W.Remove(4304)
		check(W.IsFavorite(4304) == false and W.GetCount() == 3,
			"Removing Thick Leather from Watchlist keeps count synced")
		if app.superListProvider.CloseQuickLook then app.superListProvider.CloseQuickLook() end
	end
	app.panel:Show()
end

-- Verify MarketScan.GetItemTrend7d prior-day mean baseline fallback for trendPct
do
	local origGetTrend7d = ns.MarketScan and ns.MarketScan.GetItemTrend7d
	if ns.MarketScan then
		local curDay = math.floor((host.getFixtureNow and host.getFixtureNow() or time()) / 86400)
		ns.MarketScan.GetItemTrend7d = function(id)
			if id == 7912 then
				return {
					source = "ahDaily",
					daysCollected = 4,
					startPrice7d = 1200,
					points = {
						{ d = curDay - 3, price = 1200 },
						{ d = curDay - 2, price = 1200 },
						{ d = curDay - 1, price = 1200 },
						{ d = curDay,     price = 960 },
					},
				}
			end
			return origGetTrend7d and origGetTrend7d(id) or nil
		end
		local rows7d = W.EvaluateRows(wlCtx)
		local ss7d
		for _, r in ipairs(rows7d) do if r.key == "item:7912" then ss7d = r; break end end
		check(ss7d ~= nil and type(ss7d.trendPct) == "number" and approx(ss7d.trendPct, -20.0, 0.2),
			"GetItemTrend7d prior-day mean baseline computes -20% drop cleanly, got " .. tostring(ss7d and ss7d.trendPct))
		ns.MarketScan.GetItemTrend7d = origGetTrend7d
	end
end

-- Verify 24h Trend (%) and 24h Value Change (copper delta) on Dreamfoil (60s -> 20s drop),
-- plus Price Drop pill coverage, nil-last sorting, and SavedVariables column migration
do
	local origGetTrend24h = ns.MarketScan and ns.MarketScan.GetItemTrend24h
	local origGetTrend7d = ns.MarketScan and ns.MarketScan.GetItemTrend7d
	local dreamID = 13463
	snapItems[dreamID] = { minBuyout = 2000, marketValue = 2000, historical = 2000, qty = 32, dailySold = 40.0 }
	host.loadSyntheticSnapshots({ items = snapItems })
	if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end

	W.Add({ kind = "item", itemID = dreamID })
	if ns.MarketScan then
		ns.MarketScan.GetItemTrend24h = function(id)
			if id == dreamID then
				return {
					source = "ahSnapshots",
					hoursCollected = 12,
					startPrice24h = 6000,
					currentPrice = 2000,
					trendPct = -66.6667,
				}
			end
			return nil
		end
		ns.MarketScan.GetItemTrend7d = function(id)
			if id == dreamID then
				return {
					source = "ahDaily",
					daysCollected = 2,
					startPrice7d = 2000,
					trendPct = 0,
				}
			end
			return origGetTrend7d and origGetTrend7d(id) or nil
		end
	end

	W.Invalidate()
	W.Refresh(wlCtx)
	local dreamRow
	for _, r in ipairs(W.GetRows()) do
		if r.key == ("item:" .. tostring(dreamID)) then dreamRow = r; break end
	end
	check(dreamRow ~= nil, "Dreamfoil evaluated in Watchlist")
	check(dreamRow.unitAH == 2000 and dreamRow.trend24hStart == 6000
		and dreamRow.trend24hDelta == -4000 and approx(dreamRow.trend24hPct, -66.67, 0.2),
		string.format("Dreamfoil 24h trend computes start=6000, cur=2000, delta=-4000 (-40s), pct=-66.7%% (got delta=%s, pct=%s)",
			tostring(dreamRow.trend24hDelta), tostring(dreamRow.trend24hPct)))

	-- Find bound Dreamfoil table row frame and inspect 24h Chg, 24h Trend cells & hover tooltip
	local dreamFrame
	for _, fr in ipairs(tbl.scrollBox._frames or {}) do
		if fr:IsShown() and fr.data and fr.data.key == ("item:" .. tostring(dreamID)) then
			dreamFrame = fr
			break
		end
	end
	check(dreamFrame ~= nil and dreamFrame.cellGroup ~= nil, "Dreamfoil row frame bound in Watchlist table")
	local ahCell = dreamFrame.cellGroup.cellsByKey.unitAH
	local d24Cell = dreamFrame.cellGroup.cellsByKey.trend24hDelta
	local p24Cell = dreamFrame.cellGroup.cellsByKey.trend24hPct
	check(ahCell ~= nil and d24Cell ~= nil and p24Cell ~= nil, "AH Price, 24h Chg, and 24h Trend cells bound")
	local ahRaw = ahCell.fs:GetText() or ""
	local d24Raw = d24Cell.fs:GetText() or ""
	local p24Raw = p24Cell.fs:GetText() or ""
	local d24Txt = stripFmt(d24Raw)
	local p24Txt = stripColor(p24Raw)
	check(ahRaw:find("UI-GoldIcon", 1, true) ~= nil and ahRaw:find("UI-SilverIcon", 1, true) ~= nil and ahRaw:find("UI-CopperIcon", 1, true) ~= nil,
		"Watchlist default renders coin icons on AH Price, got: " .. tostring(ahRaw))
	check(d24Txt:find("-0g40s00c", 1, true) ~= nil and d24Raw:find("UI-SilverIcon", 1, true) ~= nil,
		"24h Chg cell displays '-0g40s00c' with coin icons, got: " .. tostring(d24Raw))
	local pal = (ns.Theme and ns.Theme.GetActivePalette and ns.Theme.GetActivePalette()) or {}
	local function hasRedInk(rawStr)
		local low = tostring(rawStr or ""):lower()
		if low:find("|cffb8141a", 1, true) or low:find("|cffff453a", 1, true)
			or low:find("|cffff8a9a", 1, true) or low:find("|cffff6165", 1, true) then
			return true
		end
		for _, k in ipairs({ "hexDanger", "hexNegative", "hexRed" }) do
			local hv = pal[k]
			if type(hv) == "string" and hv ~= "" and low:find("|cff" .. hv:lower(), 1, true) then
				return true
			end
		end
		return false
	end
	local function hasGreenInk(rawStr)
		local low = tostring(rawStr or ""):lower()
		if low:find("|cff34c759", 1, true) or low:find("|cff30d158", 1, true)
			or low:find("|cff007a2b", 1, true) or low:find("|cff5ff9ad", 1, true) then
			return true
		end
		for _, k in ipairs({ "hexPositive", "hexGreen", "hexSuccess" }) do
			local hv = pal[k]
			if type(hv) == "string" and hv ~= "" and low:find("|cff" .. hv:lower(), 1, true) then
				return true
			end
		end
		return false
	end
	check(hasRedInk(ahRaw), "AH Price renders red when price drops, got: " .. tostring(ahRaw))
	check(hasRedInk(d24Raw), "24h Chg renders red when price drops, got: " .. tostring(d24Raw))
	check(hasRedInk(p24Raw), "24h Trend renders red when price drops, got: " .. tostring(p24Raw))
	check(p24Txt == "-67%", "24h Trend cell displays '-67%', got: " .. tostring(p24Txt))

	GameTooltip:Hide()
	dreamFrame._scripts.OnEnter(dreamFrame)
	check(GameTooltip:IsShown(), "Hovering Dreamfoil row displays tooltip")
	local found24hLine = false
	for _, line in ipairs(GameTooltip._lines or {}) do
		local rawLine = type(line) == "table" and (tostring(line.left or "") .. " " .. tostring(line.right or "")) or tostring(line or "")
		local txt = stripFmt(rawLine)
		if txt:find("24h Trend", 1, true) and txt:find("-66.7%", 1, true) and txt:find("-0g40s00c", 1, true)
			and txt:find("0g60s00c", 1, true) and txt:find("->", 1, true) and txt:find("0g20s00c", 1, true)
			and rawLine:find("UI-SilverIcon", 1, true) ~= nil then
			found24hLine = true
			break
		end
	end
	check(found24hLine, "Hover tooltip includes '24h Trend' with '-66.7%', '-0g40s00c', and '0g60s00c -> 0g20s00c'")
	dreamFrame._scripts.OnLeave(dreamFrame)

	-- Price Drop pill catches 24h drop even when Dreamfoil 7d baseline is 0%
	view.filterBtns.price_drop:Click("LeftButton")
	local foundDreamInDrop = false
	for _, r in ipairs(W.GetFilteredRows()) do
		if r.key == ("item:" .. tostring(dreamID)) then foundDreamInDrop = true; break end
	end
	check(foundDreamInDrop, "Price Drop filter includes Dreamfoil via its 24h -66.7% drop even when 7d trend is 0%")
	view.resetButton:Click("LeftButton")

	-- Nil-last numeric sorting works on trend24hDelta and trend24hPct (ascending & descending)
	local allRowsNow = W.GetRows()
	for _, sortKey in ipairs({ "trend24hDelta", "trend24hPct" }) do
		for _, asc in ipairs({ true, false }) do
			local sorted = W.FilterSort(allRowsNow, { filter = "all" }, { key = sortKey, ascending = asc })
			check(#sorted == #allRowsNow and sorted[1].key == ("item:" .. tostring(dreamID)),
				string.format("Single non-nil 24h item (%s asc=%s) sorts first while nils stay at bottom", sortKey, tostring(asc)))
			check(sorted[#sorted][sortKey] == nil,
				string.format("Nil %s rows pushed to bottom (asc=%s)", sortKey, tostring(asc)))
		end
	end

	-- Existing SavedVariables column order migration inserts portfolio columns after unitAH and 24h trend before trendPct
	MerchantMasterDB.watchlistColumns = {
		order = {
			"fav", "name", "kindLabel", "knownSort", "ownedQty", "listed",
			"unitAH", "craftCost", "profit", "marginPct", "salesPerDay", "demandSort", "trendPct",
		},
		hidden = {},
	}
	local migCfg = W.GetColumnConfig()
	local unitIdx, pQtyIdx, pValIdx, pChgIdx, trendIdx, chg24Idx, pct24Idx
	for idx, k in ipairs(migCfg.order or {}) do
		if k == "unitAH" then unitIdx = idx end
		if k == "portfolioQty" then pQtyIdx = idx end
		if k == "portfolioValue" then pValIdx = idx end
		if k == "portfolioChangePct" then pChgIdx = idx end
		if k == "trend24hDelta" then chg24Idx = idx end
		if k == "trend24hPct" then pct24Idx = idx end
		if k == "trendPct" then trendIdx = idx end
	end
	check(unitIdx and pQtyIdx and pValIdx and pChgIdx
		and unitIdx + 1 == pQtyIdx and pQtyIdx + 1 == pValIdx and pValIdx + 1 == pChgIdx,
		"Legacy SavedVariables order inserts Portfolio Amt, Portfolio, and Portfolio Chg immediately after AH Price")
	check(migCfg.hidden.portfolioQty == nil and migCfg.hidden.portfolioValue == nil and migCfg.hidden.portfolioChangePct == nil,
		"Migrated portfolio columns remain visible by default")
	check(chg24Idx and pct24Idx and trendIdx and chg24Idx + 1 == pct24Idx and pct24Idx + 1 == trendIdx,
		"Legacy SavedVariables order inserts 24h Chg & 24h Trend immediately before 7d Trend")
	check(migCfg.hidden.trend24hDelta == nil and migCfg.hidden.trend24hPct == nil,
		"Migrated 24h Chg & 24h Trend remain visible by default")

	W.ResetColumns()
	if ns.MarketScan then
		ns.MarketScan.GetItemTrend24h = origGetTrend24h
		ns.MarketScan.GetItemTrend7d = origGetTrend7d
	end
	snapItems[dreamID] = nil
	W.Remove(dreamID)

	-- Positive price move renders green across AH Price, 24h Chg, 24h Trend, 7d Trend, and 7d Chg on live table rows
	local riseID = 12363
	snapItems[riseID] = { minBuyout = 420000, marketValue = 420000, historical = 420000, qty = 10, dailySold = 5.0 }
	host.loadSyntheticSnapshots({ items = snapItems })
	if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
	if ns.MarketScan then
		ns.MarketScan.GetItemTrend24h = function(id)
			if id == riseID then
				return { source = "ahSnapshots", hoursCollected = 12, startPrice24h = 360000, currentPrice = 420000, trendPct = 16.6667 }
			end
			return origGetTrend24h and origGetTrend24h(id) or nil
		end
		ns.MarketScan.GetItemTrend7d = function(id)
			if id == riseID then
				return { source = "ahDaily", daysCollected = 5, startPrice7d = 330000, trendPct = 27.2727 }
			end
			return origGetTrend7d and origGetTrend7d(id) or nil
		end
	end
	if type(MerchantMasterDB.watchlistColumns) == "table" and type(MerchantMasterDB.watchlistColumns.hidden) == "table" then
		MerchantMasterDB.watchlistColumns.hidden.trend7dDelta = nil
		if view._applyColumnConfig then view._applyColumnConfig(MerchantMasterDB) end
	end
	W.Add({ kind = "item", itemID = riseID })
	W.Refresh(wlCtx)
	local riseFrame
	for _, fr in ipairs(tbl.scrollBox._frames or {}) do
		if fr:IsShown() and fr.data and fr.data.key == ("item:" .. tostring(riseID)) then
			riseFrame = fr
			break
		end
	end
	check(riseFrame ~= nil and riseFrame.cellGroup ~= nil, "Arcane Crystal row frame bound in Watchlist table")
	local palUp = (ns.Theme and ns.Theme.GetActivePalette and ns.Theme.GetActivePalette()) or {}
	local function checkUpGreen(cell, label)
		check(cell ~= nil and cell.fs ~= nil, label .. " cell bound")
		local rawStr = cell.fs:GetText() or ""
		local low = tostring(rawStr):lower()
		local ok = low:find("|cff34c759", 1, true) ~= nil
			or low:find("|cff30d158", 1, true) ~= nil
			or low:find("|cff007a2b", 1, true) ~= nil
			or low:find("|cff5ff9ad", 1, true) ~= nil
		for _, k in ipairs({ "hexPositive", "hexGreen", "hexSuccess" }) do
			local hv = palUp[k]
			if type(hv) == "string" and hv ~= "" and low:find("|cff" .. hv:lower(), 1, true) ~= nil then
				ok = true
			end
		end
		check(ok, label .. " renders green when price increases, got: " .. tostring(rawStr))
	end
	checkUpGreen(riseFrame.cellGroup.cellsByKey.unitAH, "Standalone AH Price")
	checkUpGreen(riseFrame.cellGroup.cellsByKey.trend24hDelta, "Standalone 24h Chg")
	checkUpGreen(riseFrame.cellGroup.cellsByKey.trend24hPct, "Standalone 24h Trend")
	checkUpGreen(riseFrame.cellGroup.cellsByKey.trendPct, "Standalone 7d Trend")
	checkUpGreen(riseFrame.cellGroup.cellsByKey.trend7dDelta, "Standalone 7d Chg")
	if ns.MarketScan then
		ns.MarketScan.GetItemTrend24h = origGetTrend24h
		ns.MarketScan.GetItemTrend7d = origGetTrend7d
	end
	snapItems[riseID] = nil
	W.Remove(riseID)
	W.ResetColumns()
end

-- Clear remaining favorites to verify empty state
W.Clear()
check(W.GetCount() == 0 and #W.GetFilteredRows() == 0, "Clear removes all remaining favorites")
check(view.emptyText ~= nil and view.emptyText:IsShown()
	and (view.emptyText:GetText() or ""):find("Watchlist is empty", 1, true) ~= nil,
	"Clean empty state message displayed when 0 favorites saved")

-- 11. Coexisting standalone item:7082 + recipe:17562 (Essence of Air / Transmute: Water to Air),
-- search by outputItemName, tooltip Tracking/Output lines, and DashboardBloombergModel independence
do
	W.Clear()
	local airSnap = {
		[7082] = { minBuyout = 220000, marketValue = 210000, historical = 210000, qty = 9, dailySold = 12.0 },
		[7080] = { minBuyout = 55000,  marketValue = 55000,  historical = 55000,  qty = 24, dailySold = 16.0 },
	}
	host.loadSyntheticSnapshots({ items = airSnap })
	if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end

	local okItem, keyItem = W.Add({
		kind = "item",
		itemID = 7082,
		row = { recipe = { spellID = 17562, outputItemID = 7082 } },
	})
	local okRec, keyRec = W.Add({
		kind = "recipe",
		spellID = 17562,
		outputItemID = 7082,
	})
	check(okItem ~= nil and keyItem == "item:7082", "Coexisting standalone item:7082 added cleanly")
	check(okRec ~= nil and keyRec == "recipe:17562", "Coexisting recipe:17562 added cleanly")
	check(W.GetCount() == 2, "Watchlist stores both item:7082 and recipe:17562 simultaneously")

	W.Refresh(wlCtx)
	local coRows = W.EvaluateRows(wlCtx)
	check(#coRows == 2, "EvaluateRows returns both coexisting entries (got " .. tostring(#coRows) .. ")")
	local byCoKey = {}
	for _, r in ipairs(coRows) do byCoKey[r.key] = r end
	local airItemRow = byCoKey["item:7082"]
	local airRecRow = byCoKey["recipe:17562"]
	check(airItemRow ~= nil and airItemRow.kind == "item" and airItemRow.kindLabel == "Item"
		and airItemRow.craftCost == nil and airItemRow.profit == nil,
		"Coexisting item:7082 evaluates as standalone Item with craftCost=nil, profit=nil, kindLabel='Item'")
	check(airRecRow ~= nil and airRecRow.kind == "recipe" and airRecRow.kindLabel == "Alch"
		and type(airRecRow.craftCost) == "number" and type(airRecRow.profit) == "number",
		"Coexisting recipe:17562 evaluates as Alch recipe with numeric craftCost and profit")
	check(type(airRecRow.outputItemName) == "string" and airRecRow.outputItemName == "Essence of Air",
		"Evaluated recipe row resolves outputItemName to 'Essence of Air' (got " .. tostring(airRecRow.outputItemName) .. ")")

	-- FilterSort pills: all=2, items=1, recipes=1
	local fAll = W.FilterSort(coRows, { filter = "all" }, { key = "name", ascending = true })
	local fItems = W.FilterSort(coRows, { filter = "items" }, { key = "name", ascending = true })
	local fRecipes = W.FilterSort(coRows, { filter = "recipes" }, { key = "name", ascending = true })
	check(#fAll == 2 and #fItems == 1 and fItems[1].key == "item:7082"
		and #fRecipes == 1 and fRecipes[1].key == "recipe:17562",
		string.format("FilterSort pills partition coexisting pair cleanly (all=%d, items=%d, recipes=%d)",
			#fAll, #fItems, #fRecipes))

	-- Search by output item name finds BOTH item:7082 and recipe:17562
	local searchNeedle = airItemRow.name
	local fSearch = W.FilterSort(coRows, { filter = "all", search = searchNeedle }, { key = "name", ascending = true })
	check(#fSearch == 2,
		string.format("Searching by output item name %q finds both standalone item and transmute recipe (got %d)",
			tostring(searchNeedle), #fSearch))

	-- Tooltip Tracking & Output lines for both item and recipe rows
	local itemFrame, recFrame
	for _, fr in ipairs(tbl.scrollBox._frames or {}) do
		if fr:IsShown() and fr.data then
			if fr.data.key == "item:7082" then itemFrame = fr end
			if fr.data.key == "recipe:17562" then recFrame = fr end
		end
	end
	check(itemFrame ~= nil and recFrame ~= nil, "Both coexisting rows bound in Watchlist table")

	local function tooltipHasText(needle)
		for _, line in ipairs(GameTooltip._lines or {}) do
			local txt = stripColor(type(line) == "table"
				and (tostring(line.left or "") .. " " .. tostring(line.right or ""))
				or tostring(line or ""))
			if txt:find(needle, 1, true) then return true end
		end
		return false
	end

	GameTooltip:Hide()
	itemFrame._scripts.OnEnter(itemFrame)
	check(GameTooltip:IsShown() and tooltipHasText("Standalone Item (AH Market Price)"),
		"Standalone item tooltip shows Tracking: Standalone Item (AH Market Price)")
	itemFrame._scripts.OnLeave(itemFrame)

	GameTooltip:Hide()
	recFrame._scripts.OnEnter(recFrame)
	check(GameTooltip:IsShown() and tooltipHasText("Recipe (Craft Cost & Profit)"),
		"Recipe tooltip shows Tracking: Recipe (Craft Cost & Profit)")
	if airRecRow.outputItemName ~= airRecRow.name then
		check(tooltipHasText("Output") and tooltipHasText(airRecRow.outputItemName),
			"Recipe tooltip shows Output: " .. tostring(airRecRow.outputItemName))
	end
	recFrame._scripts.OnLeave(recFrame)

	-- Uncached output item placeholder ("Item #<id>") is cleared and never printed in tooltip
	do
		local origItemName = ns.ItemName
		local origGetCatalog = ns.AllItemsModel and ns.AllItemsModel.GetCatalog
		local savedRecData = recFrame.data
		ns.ItemName = function(id) return "Item #" .. tostring(id) end
		if ns.AllItemsModel then
			ns.AllItemsModel.GetCatalog = function() return {} end
		end
		-- Force fresh evaluation with placeholder outputItemName
		local uncachedRows = W.EvaluateRows(wlCtx)
		local uncachedRec
		for _, r in ipairs(uncachedRows) do
			if r.key == "recipe:17562" then uncachedRec = r; break end
		end
		check(uncachedRec ~= nil and uncachedRec.outputItemName == nil,
			"Uncached placeholder 'Item #7082' cleared to nil on evaluated recipe row (got " .. tostring(uncachedRec and uncachedRec.outputItemName) .. ")")
		recFrame.data = uncachedRec
		GameTooltip:Hide()
		recFrame._scripts.OnEnter(recFrame)
		check(GameTooltip:IsShown() and not tooltipHasText("Item #7082") and not tooltipHasText("Output"),
			"Recipe tooltip suppresses uncached 'Output: Item #7082' placeholder")
		recFrame._scripts.OnLeave(recFrame)
		-- Defensive guard even if a stale row carries placeholder outputItemName directly
		local staleCopy = {}
		for k, v in pairs(uncachedRec) do staleCopy[k] = v end
		staleCopy.outputItemName = "Item #7082"
		recFrame.data = staleCopy
		GameTooltip:Hide()
		recFrame._scripts.OnEnter(recFrame)
		check(GameTooltip:IsShown() and not tooltipHasText("Item #7082") and not tooltipHasText("Output"),
			"Recipe tooltip defensively suppresses direct 'Item #7082' placeholder")
		recFrame._scripts.OnLeave(recFrame)
		recFrame.data = savedRecData
		ns.ItemName = origItemName
		if ns.AllItemsModel and origGetCatalog then
			ns.AllItemsModel.GetCatalog = origGetCatalog
		end
	end

	-- DashboardBloombergModel.IsWatchedStock + BuildSnapshot explicit item: vs recipe: independence
	if not ns.DashboardBloombergModel then
		local bmChunk = assert(loadfile(host.addonDir .. "DashboardBloombergModel.lua"))
		bmChunk("MerchantMaster", ns)
	end
	local BM = ns.DashboardBloombergModel
	check(type(BM) == "table" and type(BM.IsWatchedStock) == "function",
		"DashboardBloombergModel.IsWatchedStock available")
	W.Clear()
	W.Add({ kind = "item", itemID = 7082 })
	check(BM.IsWatchedStock("item:7082", 7082, nil) == true,
		"Bloomberg IsWatchedStock returns true for watched item:7082")
	check(BM.IsWatchedStock("recipe:17562", 7082, 17562) == false,
		"Watching item:7082 does NOT falsely mark recipe:17562 as watched in Bloomberg")
	check(BM.IsWatchedStock(nil, 7082, nil) == true,
		"Unprefixed fallback still resolves watched item via FindFavoriteForItem")

	W.Clear()
	W.Add({ kind = "recipe", spellID = 17562, outputItemID = 7082 })
	check(BM.IsWatchedStock("recipe:17562", 7082, 17562) == true,
		"Bloomberg IsWatchedStock returns true for watched recipe:17562")
	check(BM.IsWatchedStock("item:7082", 7082, nil) == false,
		"Watching recipe:17562 does NOT falsely mark item:7082 as watched in Bloomberg")
	check(BM.IsWatchedStock(nil, 7082, nil) == true,
		"Unprefixed fallback still resolves watched recipe via FindFavoriteForItem")

	-- BuildSnapshot with ledger CRAFT (spellID=17562, itemID=7082): watched item:7082 stays standalone
	-- and never suppresses crafted recipe:17562 or breaks Spotlight star toggling
	if ns.Analytics and ns.Analytics.Store then
		local Store = ns.Analytics.Store
		local savedLedger = _G.MerchantMasterLedgerDB
		local econ = (ns.CurrentEconomyInfo and ns.CurrentEconomyInfo().effectiveKey) or "Normal-Horde"
		local nowTs = (host.getFixtureNow and host.getFixtureNow()) or time()
		local priceBank = {
			[7082] = { price = 220000, source = "AH Scan" },
			[7080] = { price = 55000,  source = "AH Scan" },
		}
		_G.MerchantMasterLedgerDB = {}
		Store.Init()
		Store.Append({
			time = nowTs - 1800,
			type = "CRAFT",
			char = econ .. "-Forever-Orin Vale",
			econ = econ,
			itemID = 7082,
			qty = 5,
			unit = 55000,
			total = 0,
			cogs = 275000,
			extra = { spellID = 17562, name = "Transmute: Water to Air" },
		})

		-- Case A: ONLY item:7082 watched + ledger craft of recipe:17562
		W.Clear()
		W.Add({ kind = "item", itemID = 7082, name = "Essence of Air" })
		if BM.InvalidateCache then BM.InvalidateCache() end
		local snapItemOnly = BM.BuildSnapshot(econ, "7d", "all", "item:7082", nowTs, { priceBank = priceBank })
		local stItemA = snapItemOnly.stocksByKey["item:7082"]
		local stRecA = snapItemOnly.stocksByKey["recipe:17562"]
		check(stItemA ~= nil and stItemA.kind == "item" and stItemA.spellID == nil
			and stItemA.name == "Essence of Air" and stItemA.isWatched == true
			and stItemA.craftCost == nil and stItemA.netProfit == nil,
			"BuildSnapshot keeps watched item:7082 standalone ('Essence of Air', kind='item', spellID=nil) even with ledger craft")
		check(stRecA ~= nil and stRecA.kind == "recipe" and stRecA.spellID == 17562
			and stRecA.isWatched == false and stRecA.craftCount == 5,
			"Watched standalone item:7082 does NOT suppress crafted ledger recipe:17562 (isWatched=false, craftCount=5)")

		-- Case B: BOTH item:7082 and recipe:17562 watched + ledger craft of recipe:17562
		W.Add({ kind = "recipe", spellID = 17562, outputItemID = 7082 })
		if BM.InvalidateCache then BM.InvalidateCache() end
		local snapBoth = BM.BuildSnapshot(econ, "7d", "all", "item:7082", nowTs, { priceBank = priceBank })
		local stItemB = snapBoth.stocksByKey["item:7082"]
		local stRecB = snapBoth.stocksByKey["recipe:17562"]
		check(stItemB ~= nil and stItemB.kind == "item" and stItemB.spellID == nil
			and stItemB.name == "Essence of Air" and stItemB.isWatched == true,
			"Coexisting BuildSnapshot keeps item:7082 as standalone 'Essence of Air'")
		check(stRecB ~= nil and stRecB.kind == "recipe" and stRecB.spellID == 17562
			and stRecB.name == "Transmute: Water to Air" and stRecB.isWatched == true,
			"Coexisting BuildSnapshot keeps recipe:17562 as 'Transmute: Water to Air'")

		-- Case C: Spotlight star click payload on item:7082 toggles ONLY item:7082 without touching recipe:17562
		local toggledOn, toggledKey = W.Toggle({
			key = stItemB.key,
			kind = stItemB.kind,
			itemID = stItemB.itemID,
			spellID = stItemB.spellID,
			name = stItemB.name,
		})
		check(toggledOn == false and toggledKey == "item:7082"
			and W.IsFavorite("item:7082") == false and W.IsFavorite("recipe:17562") == true,
			"Spotlight star toggle on item:7082 unwatches item:7082 cleanly without touching recipe:17562")

		_G.MerchantMasterLedgerDB = savedLedger
		Store.Init()
		if BM.InvalidateCache then BM.InvalidateCache() end
	end

	W.Clear()
end

-- 12. Watchlist Portfolio Columns: Amount, Value, and 24h Portfolio Change
do
	W.Clear()
	local palP = (ns.Theme and ns.Theme.GetActivePalette and ns.Theme.GetActivePalette()) or {}
	local function cellIsGreen(rawStr)
		local low = tostring(rawStr or ""):lower()
		if low:find("|cff34c759", 1, true) or low:find("|cff30d158", 1, true)
			or low:find("|cff007a2b", 1, true) or low:find("|cff5ff9ad", 1, true) then
			return true
		end
		for _, k in ipairs({ "hexPositive", "hexGreen", "hexSuccess" }) do
			local hv = palP[k]
			if type(hv) == "string" and hv ~= "" and low:find("|cff" .. hv:lower(), 1, true) then
				return true
			end
		end
		return false
	end
	local function cellIsRed(rawStr)
		local low = tostring(rawStr or ""):lower()
		if low:find("|cffb8141a", 1, true) or low:find("|cffff453a", 1, true)
			or low:find("|cffff8a9a", 1, true) or low:find("|cffff6165", 1, true) then
			return true
		end
		for _, k in ipairs({ "hexDanger", "hexNegative", "hexRed" }) do
			local hv = palP[k]
			if type(hv) == "string" and hv ~= "" and low:find("|cff" .. hv:lower(), 1, true) then
				return true
			end
		end
		return false
	end
	local function tooltipContains(needle)
		for _, line in ipairs(GameTooltip._lines or {}) do
			local txt = stripColor(type(line) == "table"
				and (tostring(line.left or "") .. " " .. tostring(line.right or ""))
				or tostring(line or ""))
			if txt:find(needle, 1, true) then return true end
		end
		return false
	end
	local function findFrameByKey(key)
		for _, fr in ipairs(tbl.scrollBox._frames or {}) do
			if fr:IsShown() and fr.data and fr.data.key == key then
				return fr
			end
		end
		return nil
	end

	local stockItemID = 4304   -- Thick Leather: hold 100 @ 2g, +50s 24h change -> 200g, +50g impact
	local dipItemID = 7912     -- Solid Stone: hold 40 @ 1g, -20s 24h change -> 40g, -8g impact
	local unheldItemID = 7077  -- Elemental Fire: hold 0 -> muted '-'
	local stockOutID = profRecipe.outputItemID

	local pSnap = {
		[stockItemID] = { minBuyout = 20000, marketValue = 15000, historical = 15000, qty = 20, dailySold = 12.0 },
		[dipItemID] = { minBuyout = 10000, marketValue = 12000, historical = 12000, qty = 15, dailySold = 10.0 },
		[unheldItemID] = { minBuyout = 30000, marketValue = 25000, historical = 25000, qty = 8, dailySold = 5.0 },
		[stockOutID] = { minBuyout = 50000, marketValue = 40000, historical = 40000, qty = 5, dailySold = 3.0 },
	}
	for _, rg in ipairs(profRecipe.reagents or {}) do
		local rid = rg[1] or rg.itemID or rg.id
		if rid and not pSnap[rid] then
			pSnap[rid] = { minBuyout = 500, marketValue = 500, historical = 500, qty = 50, dailySold = 15.0 }
		end
	end
	host.loadSyntheticSnapshots({ items = pSnap })
	if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end

	local origTrend24 = ns.MarketScan and ns.MarketScan.GetItemTrend24h
	local origGetBreakdown = ns.Analytics and ns.Analytics.Inventory and ns.Analytics.Inventory.GetItemBreakdown
	if ns.MarketScan then
		ns.MarketScan.GetItemTrend24h = function(id)
			if id == stockItemID then
				return { source = "ahSnapshots", hoursCollected = 12, startPrice24h = 15000, currentPrice = 20000, trendPct = 33.3333 }
			elseif id == dipItemID then
				return { source = "ahSnapshots", hoursCollected = 12, startPrice24h = 12000, currentPrice = 10000, trendPct = -16.6667 }
			elseif id == unheldItemID then
				return { source = "ahSnapshots", hoursCollected = 12, startPrice24h = 25000, currentPrice = 30000, trendPct = 20.0 }
			elseif id == stockOutID then
				return { source = "ahSnapshots", hoursCollected = 12, startPrice24h = 40000, currentPrice = 50000, trendPct = 25.0 }
			end
			return origTrend24 and origTrend24(id) or nil
		end
	end
	if ns.Analytics and ns.Analytics.Inventory then
		ns.Analytics.Inventory.GetItemBreakdown = function(itemID)
			if itemID == stockOutID then
				return { bags = 7, ah = 3, bank = 0, mail = 0, inTransit = 0, gear = 0, guild = 0, total = 10 }
			end
			return nil
		end
	end

	W.Add({ kind = "item", itemID = stockItemID })
	W.Add({ kind = "item", itemID = dipItemID })
	W.Add({ kind = "item", itemID = unheldItemID })
	W.Add({ kind = "recipe", recipe = profRecipe })

	local pCtx = {}
	for k, v in pairs(wlCtx) do pCtx[k] = v end
	pCtx.ownedCountsByID = {
		[stockItemID] = 100,
		[dipItemID] = 40,
		[unheldItemID] = 0,
		[stockOutID] = 7,
	}
	pCtx.totalPortfolioValue = 100000000 -- 10,000g total portfolio

	W.Refresh(pCtx)
	local pRows = W.GetRows()
	local pByKey = {}
	for _, r in ipairs(pRows) do pByKey[r.key] = r end

	-- 12a: User's 100 @ 2g = 200g example (+50s per item = +50g on 10,000g total portfolio)
	-- Sum of 24h deltas across distinct held items: (100*5000) + (40*-2000) + (10*10000) = 520,000 -> base = 99,480,000
	local expectedBase = 100000000 - ((100 * 5000) + (40 * -2000) + (10 * 10000))
	local expectedStockPct = (500000 / expectedBase) * 100 -- +0.5026%
	local stRow = pByKey["item:" .. tostring(stockItemID)]
	check(stRow ~= nil and stRow.portfolioQty == 100 and stRow.portfolioValue == 2000000
		and stRow.portfolioDelta24h == 500000
		and approx(stRow.portfolioChangePct, expectedStockPct, 0.005),
		string.format("100 owned @ 2g computes portfolioQty=100, portfolioValue=2000000 (200g), pct=%.4f%%",
			tonumber(stRow and stRow.portfolioChangePct) or -999))

	local stFr = findFrameByKey("item:" .. tostring(stockItemID))
	check(stFr ~= nil, "Stock item frame bound for 100 @ 2g check")
	local qtyTxt = stripColor(stFr.cellGroup.cellsByKey.portfolioQty.fs:GetText() or "")
	local valRaw = stFr.cellGroup.cellsByKey.portfolioValue.fs:GetText() or ""
	local valTxt = stripFmt(valRaw)
	local chgRaw = stFr.cellGroup.cellsByKey.portfolioChangePct.fs:GetText() or ""
	local chgTxt = stripColor(chgRaw)
	check(qtyTxt == "100", "Portfolio Amt cell renders '100', got: " .. tostring(qtyTxt))
	check(valTxt:find("200g00s00c", 1, true) ~= nil
		and valRaw:find("UI-GoldIcon", 1, true) ~= nil
		and valRaw:find("UI-SilverIcon", 1, true) ~= nil
		and valRaw:find("UI-CopperIcon", 1, true) ~= nil,
		"Portfolio cell renders '200g00s00c' with coin icons, got: " .. tostring(valRaw))
	check(chgTxt == "+0.50%" and cellIsGreen(chgRaw),
		"Portfolio Chg cell renders '+0.50%' in green, got: " .. tostring(chgRaw))

	local function tooltipFmtContains(substr)
		for _, line in ipairs(GameTooltip._lines or {}) do
			local txt = stripFmt(type(line) == "table" and (tostring(line.left or "") .. " " .. tostring(line.right or "")) or tostring(line or ""))
			if txt:find(substr, 1, true) then return true end
		end
		return false
	end

	GameTooltip:Hide()
	stFr._scripts.OnEnter(stFr)
	check(GameTooltip:IsShown()
		and tooltipFmtContains("Portfolio") and tooltipFmtContains("200g00s00c") and tooltipFmtContains("100 held")
		and tooltipFmtContains("Portfolio 24h Chg") and tooltipFmtContains("+0.50%") and tooltipFmtContains("+50g00s00c"),
		"Row hover tooltip shows Portfolio (200g00s00c, 100 held) and Portfolio 24h Chg (+0.50%, +50g00s00c)")
	stFr._scripts.OnLeave(stFr)

	-- 12b: Negative 24h price move renders negative % in red
	local dpRow = pByKey["item:" .. tostring(dipItemID)]
	local dpFr = findFrameByKey("item:" .. tostring(dipItemID))
	check(dpRow ~= nil and dpRow.portfolioQty == 40 and dpRow.portfolioValue == 400000
		and dpRow.portfolioChangePct < 0,
		"Negative 24h move yields negative portfolioChangePct")
	local dpChgRaw = dpFr.cellGroup.cellsByKey.portfolioChangePct.fs:GetText() or ""
	check(stripColor(dpChgRaw):sub(1, 1) == "-" and cellIsRed(dpChgRaw),
		"Negative Portfolio Chg renders with '-' prefix in red, got: " .. tostring(dpChgRaw))

	-- 12c: Recipe holding its output item via Analytics.Inventory sums bags + AH lots strictly for output item
	local recKeyP = "recipe:" .. tostring(profRecipe.spellID)
	local rpRow = pByKey[recKeyP]
	local rpFr = findFrameByKey(recKeyP)
	check(rpRow ~= nil and rpRow.portfolioQty == 10 and rpRow.portfolioValue == 500000
		and rpRow.portfolioDelta24h == 100000,
		string.format("Recipe uses output item Inventory breakdown (7 bags + 3 AH = 10 -> 50g portfolio, got qty=%s val=%s)",
			tostring(rpRow and rpRow.portfolioQty), tostring(rpRow and rpRow.portfolioValue)))
	local rpQtyTxt = stripColor(rpFr.cellGroup.cellsByKey.portfolioQty.fs:GetText() or "")
	local rpValRaw = rpFr.cellGroup.cellsByKey.portfolioValue.fs:GetText() or ""
	local rpValTxt = stripFmt(rpValRaw)
	local rpChgRaw = rpFr.cellGroup.cellsByKey.portfolioChangePct.fs:GetText() or ""
	check(rpQtyTxt == "10" and rpValTxt:find("50g00s00c", 1, true) ~= nil
		and rpValRaw:find("UI-GoldIcon", 1, true) ~= nil and cellIsGreen(rpChgRaw),
		string.format("Recipe row renders qty='10', val='50g00s00c' with icons, positive green Portfolio Chg (got %q, %q, %q)",
			rpQtyTxt, rpValRaw, rpChgRaw))

	-- 12d: Unheld item renders muted '-' for portfolioQty, portfolioValue, and portfolioChangePct
	local uhRow = pByKey["item:" .. tostring(unheldItemID)]
	local uhFr = findFrameByKey("item:" .. tostring(unheldItemID))
	check(uhRow ~= nil and uhRow.portfolioQty == 0 and uhRow.portfolioValue == nil and uhRow.portfolioChangePct == nil,
		"Unheld item keeps portfolioQty=0, portfolioValue=nil, portfolioChangePct=nil")
	for _, pCol in ipairs({ "portfolioQty", "portfolioValue", "portfolioChangePct" }) do
		local txt = stripColor(uhFr.cellGroup.cellsByKey[pCol].fs:GetText() or "")
		check(txt == "-", string.format("Unheld item renders '-' for %s (got %q)", pCol, txt))
	end

	-- 12e: Nil-last numeric sorting on portfolioValue & portfolioChangePct (asc & desc), plus portfolioQty
	for _, sKey in ipairs({ "portfolioValue", "portfolioChangePct" }) do
		for _, asc in ipairs({ true, false }) do
			local sorted = W.FilterSort(pRows, { filter = "all" }, { key = sKey, ascending = asc })
			check(#sorted == 4 and sorted[4][sKey] == nil and sorted[1][sKey] ~= nil,
				string.format("%s nil-last sorting (asc=%s) keeps unheld item at bottom", sKey, tostring(asc)))
		end
	end
	local qDesc = W.FilterSort(pRows, { filter = "all" }, { key = "portfolioQty", ascending = false })
	check(#qDesc == 4 and qDesc[1].portfolioQty == 100 and qDesc[4].portfolioQty == 0,
		"portfolioQty descending sort orders 100 -> 40 -> 10 -> 0")

	-- 12f: Single-stock -50% crash & coexisting item:7082 + recipe:17562 deduplication
	W.Clear()
	local crashID = 7082
	local crashSnap = {
		[crashID] = { minBuyout = 50000, marketValue = 100000, historical = 100000, qty = 4, dailySold = 6.0 },
		[7080] = { minBuyout = 20000, marketValue = 20000, historical = 20000, qty = 10, dailySold = 10.0 },
	}
	host.loadSyntheticSnapshots({ items = crashSnap })
	if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
	if ns.MarketScan then
		ns.MarketScan.GetItemTrend24h = function(id)
			if id == crashID then
				return { source = "ahSnapshots", hoursCollected = 12, startPrice24h = 100000, currentPrice = 50000, trendPct = -50.0 }
			end
			return origTrend24 and origTrend24(id) or nil
		end
	end
	if ns.Analytics and ns.Analytics.Inventory then
		ns.Analytics.Inventory.GetItemBreakdown = function() return nil end
	end
	W.Add({ kind = "item", itemID = crashID })
	W.Add({ kind = "recipe", spellID = 17562, outputItemID = crashID })
	local crashRows = W.EvaluateRows({
		db = MerchantMasterDB,
		ownedCountsByID = { [crashID] = 1 },
		totalPortfolioValue = 50000, -- 5g current value (was 10g 24h ago -> -50% crash)
	})
	check(#crashRows == 2, "Coexisting crash test returns both item:7082 and recipe:17562")
	for _, r in ipairs(crashRows) do
		check(approx(r.portfolioBase24h, 100000, 1) and approx(r.portfolioChangePct, -50.0, 0.05),
			string.format("Coexisting %s deduplicates 24h baseline (base=%s, chg=%.2f%% vs -50%%)",
				tostring(r.key), tostring(r.portfolioBase24h), tonumber(r.portfolioChangePct) or 0))
	end

	if ns.MarketScan then ns.MarketScan.GetItemTrend24h = origTrend24 end
	if ns.Analytics and ns.Analytics.Inventory then ns.Analytics.Inventory.GetItemBreakdown = origGetBreakdown end
	W.Clear()
end

-- 13. Cycle 2 Regressions: UIUX-28 (chevron tint, icon texcoord, 2-col Esc popover), H-LIST-05, #553 ternaries
do
	W.Clear()
	W.Add({ kind = "item", itemID = 4304 })
	W.Add({ kind = "recipe", spellID = profRecipe.spellID })
	W.Refresh(wlCtx)

	-- UIUX-28(1): Active sort header chevron includes :r:g:b vertex tint
	local sawTintedChev = false
	for _, hbtn in ipairs(tbl.headerBtns or {}) do
		local txt = hbtn and hbtn.fs and hbtn.fs:GetText() or ""
		if txt:find("icon_chevron_down", 1, true) and txt:match(":%d+:%d+:%d+|t") then
			sawTintedChev = true
			break
		end
	end
	check(sawTintedChev, "UIUX-28: Active Watchlist sort header chevron includes :r:g:b vertex tint")

	-- UIUX-28(2): Column popover uses 2-column compact height <= 360px, clamps to screen, closes on ESC
	W.ToggleColumnSettings(true)
	local pop = view.colSettingsPopover
	check(pop and pop:IsShown() and pop:GetHeight() <= 360,
		"UIUX-28: Watchlist 2-col column popover fits <= 360px height (got " .. tostring(pop and pop:GetHeight()) .. ")")
	check(pop._catcher ~= nil and pop._catcher:IsShown(), "UIUX-28: Click-outside catcher shows when popover opens")
	if pop._scripts and pop._scripts.OnKeyDown then
		pop._scripts.OnKeyDown(pop, "ESCAPE")
	end
	check(not pop:IsShown() and not pop._catcher:IsShown(), "UIUX-28: ESC dismisses Watchlist column popover and catcher")

	-- UIUX-28(3): Row name icon uses cropped texcoords (0.08, 0.92, 0.08, 0.92)
	local capturedCrop
	local origCreateFrame = _G.CreateFrame
	_G.CreateFrame = function(...)
		local fr = origCreateFrame(...)
		local origCT = fr and fr.CreateTexture
		if type(origCT) == "function" then
			fr.CreateTexture = function(self, ...)
				local tex = origCT(self, ...)
				local origTC = tex and tex.SetTexCoord
				if type(origTC) == "function" then
					tex.SetTexCoord = function(t, l, r, top, bot)
						t._capturedTexCoord = { l, r, top, bot }
						if approx(l, 0.08, 0.001) and approx(r, 0.92, 0.001)
							and approx(top, 0.08, 0.001) and approx(bot, 0.92, 0.001) then
							capturedCrop = t._capturedTexCoord
						end
						return origTC(t, l, r, top, bot)
					end
				end
				return tex
			end
		end
		return fr
	end
	local existingFrames = #(tbl.scrollBox._frames or {})
	for idx = 1, existingFrames + 2 do
		W.Add({ kind = "item", itemID = 900000 + idx })
	end
	W.Refresh(wlCtx)
	_G.CreateFrame = origCreateFrame
	check(capturedCrop ~= nil, "UIUX-28: Watchlist row icon applies (0.08, 0.92, 0.08, 0.92) texcoords")

	-- H-LIST-20: Secret-table & secret-value safety in posInt, parseKeyString, and W.NormalizeKey / Add / Toggle / Contains
	local secretTbl = setmetatable({}, {
		__index = function() error("attempt to index secret table") end,
		__newindex = function() error("attempt to index secret table") end,
	})
	local secretVal = setmetatable({}, {
		__tostring = function() error("attempt to stringify secret value") end,
	})
	local origIsSecretVal = _G.issecretvalue
	local origIsSecretTbl = _G.issecrettable
	_G.issecretvalue = function(v) return v == secretVal or v == secretTbl end
	_G.issecrettable = function(v) return v == secretTbl end
	local okS1, kS1 = pcall(W.Add, secretTbl)
	local okS2, kS2 = pcall(W.NormalizeKey, { recipe = secretTbl })
	local okS3, kS3 = pcall(W.NormalizeKey, { row = secretTbl })
	local okS4, kS4 = pcall(W.NormalizeKey, { row = { recipe = secretTbl } })
	local okS5, kS5 = pcall(W.NormalizeKey, { itemID = secretVal, spellID = secretVal, key = secretVal, kind = secretVal })
	local okS6, kS6 = pcall(W.NormalizeKey, { kind = secretVal, itemID = 4304 })
	local okS7, rS7 = pcall(W.Contains, secretTbl)
	local okS8, rS8 = pcall(W.Toggle, secretTbl)
	_G.issecretvalue = origIsSecretVal
	_G.issecrettable = origIsSecretTbl
	check(okS1 and kS1 == nil, "H-LIST-20: W.Add(SECRET_TBL) returns nil safely without crashing")
	check(okS2 and kS2 == nil, "H-LIST-20: W.NormalizeKey({ recipe = SECRET_TBL }) returns nil safely")
	check(okS3 and kS3 == nil, "H-LIST-20: W.NormalizeKey({ row = SECRET_TBL }) returns nil safely")
	check(okS4 and kS4 == nil, "H-LIST-20: W.NormalizeKey({ row = { recipe = SECRET_TBL } }) returns nil safely")
	check(okS5 and kS5 == nil, "H-LIST-20: W.NormalizeKey with secret scalar fields returns nil safely")
	check(okS6 and kS6 == "item:4304", "H-LIST-20: W.NormalizeKey with secret kind still resolves safe itemID")
	check(okS7 and rS7 == false, "H-LIST-20: W.Contains(SECRET_TBL) returns false safely")
	check(okS8 and rS8 == false, "H-LIST-20: W.Toggle(SECRET_TBL) returns false safely")

	-- H-LIST-05: Watchlist default money columns have >= 70px minWidth inside <= 996px budget
	for _, mKey in ipairs({ "unitAH", "portfolioValue", "craftCost", "profit", "trend24hDelta" }) do
		local foundCol
		for _, c in ipairs(tbl.columns or {}) do
			if c.key == mKey then foundCol = c; break end
		end
		check(foundCol and (foundCol.minWidth or 0) >= 70,
			"H-LIST-05: Watchlist money column '" .. mKey .. "' has minWidth >= 70 (got " .. tostring(foundCol and foundCol.minWidth) .. ")")
	end

	-- #553: W.Toggle removal returns (false, key, nil) and applyAHCut=false overrides db.applyAHCut=true
	local togAdded, togKey, togEntry = W.Toggle({ kind = "item", itemID = 4304 })
	check(togAdded == false and togKey == "item:4304" and togEntry == nil,
		"#553: W.Toggle removal returns (false, key, nil) without stale entry")
	local cutSnap = {
		[profRecipe.outputItemID] = { minBuyout = 100000, marketValue = 100000, historical = 100000, qty = 5, dailySold = 5.0 },
	}
	for _, rg in ipairs(profRecipe.reagents or {}) do
		local rgID = rg and (rg[1] or rg.itemID or rg.id)
		if rgID then
			cutSnap[rgID] = { minBuyout = 5000, marketValue = 5000, historical = 5000, qty = 20, dailySold = 10.0 }
		end
	end
	host.loadSyntheticSnapshots({ items = cutSnap })
	if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
	local prevCut = MerchantMasterDB.applyAHCut
	MerchantMasterDB.applyAHCut = true
	local rowsNoCut = W.EvaluateRows({ db = MerchantMasterDB, applyAHCut = false })
	local rowsWithCut = W.EvaluateRows({ db = MerchantMasterDB, applyAHCut = true })
	MerchantMasterDB.applyAHCut = prevCut
	local pNoCut, pWithCut
	for _, r in ipairs(rowsNoCut) do if r.kind == "recipe" then pNoCut = r.profit end end
	for _, r in ipairs(rowsWithCut) do if r.kind == "recipe" then pWithCut = r.profit end end
	check(pNoCut ~= nil and pWithCut ~= nil and pNoCut > pWithCut,
		"#553: Watchlist EvaluateRows honors explicit context.applyAHCut=false over db.applyAHCut=true (noCut="
		.. tostring(pNoCut) .. ", withCut=" .. tostring(pWithCut) .. ")")
	W.Clear()
end

-- 14. Cycle 3 Regressions: #601/#578 Theme consolidation, Light-mode hover scrim, 960/1024px 0-overflow geometry
do
	check(view.shopButton and view.shopButton._mmTactileMicroUX == true and view.shopButton._mmHoverTint ~= nil,
		"Cycle 3 #601: Watchlist buttons adopt shared Theme.AttachTactileMicroUX")

	if Theme and Theme.SetMode and Theme.GetMode then
		local prevSkin = Theme.GetSkin and Theme.GetSkin()
		local prevMode = Theme.GetMode()
		if Theme.SetSkin then Theme.SetSkin("standard") end
		Theme.SetMode("light")
		local lc = view.shopButton._mmHoverTint and view.shopButton._mmHoverTint._colorTexture
		check(type(lc) == "table" and lc[1] == 0 and lc[2] == 0 and lc[3] == 0,
			"Cycle 3 Light Mode: Watchlist hover tint switches to dark scrim (0,0,0)")
		Theme.SetMode("dark")
		local dc = view.shopButton._mmHoverTint and view.shopButton._mmHoverTint._colorTexture
		check(type(dc) == "table" and dc[1] == 1 and dc[2] == 1 and dc[3] == 1,
			"Cycle 3 Dark Mode: Watchlist hover tint restores white lift (1,1,1)")
		if Theme.SetSkin and prevSkin then Theme.SetSkin(prevSkin) end
		Theme.SetMode(prevMode)
	end

	local prevVW = view:GetWidth()
	local prevHBW = tbl.headerBar and tbl.headerBar:GetWidth()
	for _, spec in ipairs({ { mainW = 716, tblW = 692, tag = "960px" }, { mainW = 780, tblW = 756, tag = "1024px" } }) do
		view:SetWidth(spec.mainW)
		if tbl.headerBar then tbl.headerBar:SetWidth(spec.tblW) end
		W.Layout(spec.mainW, 540)
		local sumW = 4
		for i, col in ipairs(tbl.columns or {}) do
			sumW = sumW + (col.width or 0) + (i > 1 and 5 or 0)
		end
		check(sumW <= spec.tblW,
			string.format("Cycle 3 Geometry: Watchlist fits %s with 0px overflow (sumW=%d <= %d)", spec.tag, sumW, spec.tblW))
	end

	view:SetWidth(716)
	W.Layout(716, 540)
	W.SetShiftMode(true)
	check(view.summary and not view.summary:IsShown(),
		"Cycle 3 Geometry: Watchlist hides summary under Shift Quick-Add at 960px to prevent overlap")
	W.SetShiftMode(false)
	check(view.summary and view.summary:IsShown(),
		"Cycle 3 Geometry: Watchlist restores summary when Shift Quick-Add releases at 960px")

	view:SetWidth(prevVW or 1076)
	if tbl.headerBar and prevHBW then tbl.headerBar:SetWidth(prevHBW) end
	W.Layout(prevVW or 1076, 730)
	for _, mKey in ipairs({ "unitAH", "portfolioValue", "craftCost", "profit", "trend24hDelta" }) do
		local foundCol
		for _, c in ipairs(tbl.columns or {}) do if c.key == mKey then foundCol = c; break end end
		check(foundCol and (foundCol.minWidth or 0) >= 70,
			"Cycle 3 Geometry: Watchlist restores money col '" .. mKey .. "' minWidth >= 70 after wide relayout")
	end

	-- UIUX-51(a): Watchlist heatPopover clamps to screen and closes cleanly on ESCAPE
	local hPop = W.GetHeatPopover and W.GetHeatPopover()
	if hPop then
		hPop:Show()
		if hPop._scripts and hPop._scripts.OnKeyDown then
			hPop._scripts.OnKeyDown(hPop, "ESCAPE")
		end
		check(not hPop:IsShown(), "UIUX-51: Watchlist heatPopover dismisses on ESCAPE")
	end

	-- Scoped Quick Refresh icon-only button in Watchlist toolbar (scopeKey = "watchlist")
	local origStart = ns.MarketScan and ns.MarketScan.StartScopedQuickRefresh
	local origCancel = ns.MarketScan and ns.MarketScan.CancelQuickRefresh
	local origGetState = ns.MarketScan and ns.MarketScan.GetQuickRefreshState
	local origVendor = ns.VENDOR_REAGENTS
	local origRecipes = ns.RECIPES
	local origFilter = MerchantMasterDB.watchlistFilter
	local origAHShown = AuctionHouseFrame and AuctionHouseFrame:IsShown()

	local qrBtn = view.quickRefreshBtn
	check(qrBtn ~= nil and qrBtn:IsShown(), "Watchlist view.quickRefreshBtn exists and is shown")
	check(qrBtn:GetWidth() == 26 and qrBtn:GetHeight() == 26, "Watchlist view.quickRefreshBtn is 26x26")
	check((qrBtn.fs and qrBtn.fs:GetText() or "") == "", "Watchlist view.quickRefreshBtn is icon-only (no text label)")
	check(qrBtn._mmIcon ~= nil and tostring(qrBtn._mmIcon._texture or ""):find("icon_refresh", 1, true) ~= nil,
		"Watchlist view.quickRefreshBtn uses T.ASSETS.icon_refresh")

	local qrLeftOfFilters, badgeLeftOfQR = false, false
	for _, pt in ipairs(qrBtn._points or {}) do
		if pt[1] == "RIGHT" and pt[2] == view.filtersButton and pt[3] == "LEFT" and pt[4] == -6 then
			qrLeftOfFilters = true
		end
	end
	for _, pt in ipairs(view.shiftBadge._points or {}) do
		if pt[1] == "RIGHT" and pt[2] == qrBtn and pt[3] == "LEFT" and pt[4] == -8 then
			badgeLeftOfQR = true
		end
	end
	check(qrLeftOfFilters and badgeLeftOfQR,
		"Watchlist quickRefreshBtn sits left of filtersButton (-6,0) and shiftBadge anchors left of quickRefreshBtn (-8,0)")

	-- Collect ALL Watchlist favorites (standalone items + recipe outputs + direct & sub-craft reagents), ignoring active filters!
	W.Clear()
	local wlStandaloneID, wlRecOutID, wlDirectReagID, wlSubCraftID, wlSubRawID, wlVendorID =
		920001, 920002, 920003, 920004, 920005, 920006
	local wlMainRec = {
		spellID = 920901, name = "Watchlist QR Main Recipe", prof = "alchemy", skill = 300,
		outputItemID = wlRecOutID, numMade = 1,
		reagents = {
			{ itemID = wlDirectReagID, qty = 2 },
			{ itemID = wlSubCraftID, qty = 1 },
			{ itemID = wlVendorID, qty = 1 },
		},
	}
	local wlSubRec = {
		spellID = 920902, name = "Watchlist QR Sub Recipe", prof = "alchemy", skill = 250,
		outputItemID = wlSubCraftID, numMade = 1,
		reagents = {
			{ itemID = wlSubRawID, qty = 3 },
			{ itemID = wlVendorID, qty = 1 },
		},
	}
	ns.VENDOR_REAGENTS = setmetatable({ [wlVendorID] = 100 }, { __index = origVendor or {} })
	local recCopy = {}
	for i, r in ipairs(origRecipes or {}) do recCopy[i] = r end
	recCopy[#recCopy + 1] = wlMainRec
	recCopy[#recCopy + 1] = wlSubRec
	ns.RECIPES = recCopy

	W.Add({ kind = "item", itemID = wlStandaloneID })
	W.Add({ kind = "item", itemID = wlVendorID }) -- pure vendor favorite must be skipped
	W.Add({ kind = "recipe", spellID = 920901, itemID = wlRecOutID })
	-- Apply restrictive filter ("items") so filtered view hides the recipe!
	MerchantMasterDB.watchlistFilter = "items"
	W.Refresh()
	check(#W.GetFilteredRows() < W.GetCount(),
		"Watchlist filter restricts visible rows before testing full-favorites Quick Refresh collection")

	local wlIDs = W.CollectQuickRefreshItems()
	local wlSet = {}
	for _, id in ipairs(wlIDs) do wlSet[id] = (wlSet[id] or 0) + 1 end
	check(wlSet[wlStandaloneID] == 1 and wlSet[wlRecOutID] == 1 and wlSet[wlDirectReagID] == 1
		and wlSet[wlSubCraftID] == 1 and wlSet[wlSubRawID] == 1 and wlSet[wlVendorID] == nil
		and #wlIDs == 5,
		"W.CollectQuickRefreshItems collects ALL Watchlist favorites (incl. filtered-out recipes + sub-reagents) deduped & skips pure vendor (count=" .. tostring(#wlIDs) .. ")")

	local startCalls, cancelCalls, mockState = {}, {}, nil
	ns.MarketScan = ns.MarketScan or {}
	ns.MarketScan.StartScopedQuickRefresh = function(ids, opts)
		startCalls[#startCalls + 1] = { ids = ids, opts = opts }
		mockState = { active = true, scopeKey = opts and opts.scopeKey, done = 1, total = #(ids or {}), label = opts and opts.label }
		return true, "started"
	end
	ns.MarketScan.CancelQuickRefresh = function(scopeKey)
		cancelCalls[#cancelCalls + 1] = scopeKey
		mockState = nil
		return true
	end
	ns.MarketScan.GetQuickRefreshState = function(scopeKey)
		if mockState and mockState.scopeKey == scopeKey then return mockState end
		return nil
	end

	-- AH closed -> visible, dimmed, informative tooltip (incl. favorites + reagents scope), chat notice on click
	local origChat = _G.DEFAULT_CHAT_FRAME
	local chatMsgs = {}
	_G.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) chatMsgs[#chatMsgs + 1] = tostring(m) end }
	if AuctionHouseFrame then AuctionHouseFrame:Hide() end
	W.Refresh()
	check(qrBtn:IsShown() and qrBtn._qrState == "ah_closed" and (qrBtn:GetAlpha() or 1) < 0.8,
		"Watchlist quickRefreshBtn stays visible & dimmed when AH is closed")
	qrBtn:GetScript("OnEnter")(qrBtn)
	local closedTip = table.concat(GameTooltip._lines or {}, "\n")
	check(closedTip:find("Quick Refresh (5 items)", 1, true) ~= nil
		and closedTip:find("all Watchlist favorites and reagents", 1, true) ~= nil
		and closedTip:find("Open the Auction House to scan these items.", 1, true) ~= nil,
		"Watchlist AH-closed tooltip shows item count, scope (all favorites + reagents), and AH prompt (got: " .. closedTip .. ")")
	qrBtn:Click("LeftButton")
	check(#startCalls == 0 and #chatMsgs == 1 and chatMsgs[1]:find("Open the Auction House", 1, true) ~= nil,
		"Clicking Watchlist quickRefreshBtn while AH closed does not scan and emits chat notice")

	-- Classic AH (AuctionFrame open without C_AuctionHouse) stays dimmed & emits modern-AH notice
	local origCAH = _G.C_AuctionHouse
	local origAF = _G.AuctionFrame
	_G.C_AuctionHouse = nil
	_G.AuctionFrame = { IsShown = function() return true end }
	qrBtn:GetScript("OnEnter")(qrBtn)
	check(qrBtn._qrState == "ah_closed" and qrBtn._qrAHOpen == false,
		"Watchlist quickRefreshBtn stays dimmed on Classic AuctionFrame without C_AuctionHouse")
	qrBtn:Click("LeftButton")
	check(#startCalls == 0 and #chatMsgs == 2 and chatMsgs[2]:find("modern Auction House", 1, true) ~= nil,
		"Clicking Watchlist quickRefreshBtn on Classic AH emits modern-AH notice")
	_G.C_AuctionHouse = origCAH
	_G.AuctionFrame = origAF

	-- AH open -> ready tooltip, start scan, progress tooltip, cancel, onComplete refresh
	if AuctionHouseFrame then AuctionHouseFrame:Show() end
	qrBtn:GetScript("OnEnter")(qrBtn)
	local openTip = table.concat(GameTooltip._lines or {}, "\n")
	check(qrBtn._qrState == "ready" and (qrBtn:GetAlpha() or 0) == 1
		and openTip:find("Scans live AH prices for all Watchlist favorites and reagents (5 items).", 1, true) ~= nil,
		"Watchlist AH-open tooltip explains full Watchlist favorites scope and count")

	-- Empty Watchlist click while AH open emits clear notice instead of silent no-op
	W.Clear()
	qrBtn:Click("LeftButton")
	check(#startCalls == 0 and qrBtn._qrState == "empty" and #chatMsgs == 3
		and chatMsgs[3]:find("Add recipes or items to your Watchlist", 1, true) ~= nil,
		"Clicking Watchlist quickRefreshBtn when empty emits clear notice")
	W.Add({ kind = "item", itemID = wlStandaloneID })
	W.Add({ kind = "item", itemID = wlVendorID })
	W.Add({ kind = "recipe", spellID = 920901, itemID = wlRecOutID })
	W.Refresh()

	qrBtn:Click("LeftButton")
	check(#startCalls == 1 and startCalls[1].opts.scopeKey == "watchlist"
		and startCalls[1].opts.label == "Watchlist" and #startCalls[1].ids == 5,
		"Clicking Watchlist quickRefreshBtn calls StartScopedQuickRefresh with scopeKey='watchlist'")
	check(qrBtn._qrState == "scanning", "Watchlist quickRefreshBtn enters scanning state")
	mockState.done = 2
	qrBtn:GetScript("OnEnter")(qrBtn)
	local scanTip = table.concat(GameTooltip._lines or {}, "\n")
	check(scanTip:find("Scanning 2/5... (click to cancel)", 1, true) ~= nil,
		"Watchlist scanning tooltip shows progress and cancel hint (got: " .. scanTip .. ")")

	qrBtn:Click("LeftButton")
	check(#cancelCalls == 1 and cancelCalls[1] == "watchlist" and qrBtn._qrState == "ready",
		"Second click on Watchlist quickRefreshBtn cancels 'watchlist' scope")

	local origWRefresh = W.Refresh
	local wlRefreshed = 0
	W.Refresh = function(...)
		wlRefreshed = wlRefreshed + 1
		return origWRefresh(...)
	end
	startCalls[1].opts.onComplete()
	W.Refresh = origWRefresh
	check(wlRefreshed == 1, "Watchlist onComplete triggers W.Refresh() immediately")

	-- Secret-value / secret-table AuctionHouseFrame regression (Bug #2a)
	local origIsSecretVal, origIsSecretTbl = _G.issecretvalue, _G.issecrettable
	local origAHFrame = _G.AuctionHouseFrame
	local secretTbl = setmetatable({}, { __index = function() error("secret table indexed") end })
	_G.issecrettable = function(v) return v == secretTbl end
	_G.AuctionHouseFrame = secretTbl
	local okSecTbl = pcall(function()
		qrBtn:GetScript("OnEnter")(qrBtn)
		qrBtn:Click("LeftButton")
	end)
	check(okSecTbl and qrBtn._qrState == "ah_closed" and qrBtn._qrAHOpen == false and #startCalls == 1,
		"Watchlist quickRefreshBtn handles secret-table AuctionHouseFrame without crashing or treating AH as open")

	local secretBool = {}
	_G.issecrettable = function() return false end
	_G.issecretvalue = function(v) return v == secretBool end
	_G.AuctionHouseFrame = { IsShown = function() return secretBool end }
	local okSecVal = pcall(function()
		qrBtn:GetScript("OnEnter")(qrBtn)
		qrBtn:Click("LeftButton")
	end)
	check(okSecVal and qrBtn._qrState == "ah_closed" and qrBtn._qrAHOpen == false and #startCalls == 1,
		"Watchlist quickRefreshBtn handles secret IsShown() return without crashing or treating AH as open")

	_G.AuctionHouseFrame = origAHFrame
	_G.issecretvalue, _G.issecrettable = origIsSecretVal, origIsSecretTbl
	_G.DEFAULT_CHAT_FRAME = origChat

	if AuctionHouseFrame then AuctionHouseFrame:SetShown(origAHShown == true) end
	MerchantMasterDB.watchlistFilter = origFilter
	ns.RECIPES = origRecipes
	ns.VENDOR_REAGENTS = origVendor
	ns.MarketScan.StartScopedQuickRefresh = origStart
	ns.MarketScan.CancelQuickRefresh = origCancel
	ns.MarketScan.GetQuickRefreshState = origGetState
end

-- 15. Cycle 1 Regressions: recipeIndexRef swap, tradeable scroll ID collection, QR memoization, double-alpha fix, hidden AH skip, OnHide tooltip cleanup
do
	local origRecipes = ns.RECIPES
	local origVendor = ns.VENDOR_REAGENTS
	local origAHShown = AuctionHouseFrame and AuctionHouseFrame:IsShown()
	ns.VENDOR_REAGENTS = {}
	W.Clear()

	-- (a) Swapping ns.RECIPES with an equal-length table invalidates H.ensureRecipeIndex()
	local recListA = {
		{ spellID = 930101, outputItemID = 930201, reagents = { { 930301, 1 } } },
	}
	local recListB = {
		{ spellID = 930101, outputItemID = 930201, reagents = { { 930302, 1 } } },
	}
	ns.RECIPES = recListA
	W.Add({ kind = "recipe", spellID = 930101, itemID = 930201 })
	local idsA = W.CollectQuickRefreshItems()
	local idsA2 = W.CollectQuickRefreshItems()
	check(idsA == idsA2, "CollectQuickRefreshItems memoizes result table when state unchanged")
	local setA = {}
	for _, id in ipairs(idsA) do setA[id] = true end
	check(setA[930301] == true and not setA[930302], "Recipe list A resolves reagent 930301")

	ns.RECIPES = recListB
	local idsB = W.CollectQuickRefreshItems()
	local setB = {}
	for _, id in ipairs(idsB) do setB[id] = true end
	check(setB[930302] == true and not setB[930301],
		"Equal-length ns.RECIPES table swap rebuilds recipeIndex via reference check")

	-- (b) Tradeable AH Enchant formula scroll collected; vendor/favor scrolls excluded
	ns.RECIPES = {
		{ spellID = 930401, isEnchant = true, recipeItemID = 16252, acqType = "ah", reagents = { { 14344, 2 } } },
		{ spellID = 930402, isEnchant = true, recipeItemID = 930999, acqType = "vendor", recipeVendorPrice = 5000, reagents = { { 10940, 1 } } },
	}
	W.Clear()
	W.Add({ kind = "recipe", spellID = 930401 })
	W.Add({ kind = "recipe", spellID = 930402 })
	local scrollIDs = W.CollectQuickRefreshItems()
	local scrollSet = {}
	for _, id in ipairs(scrollIDs) do scrollSet[id] = true end
	check(scrollSet[16252] == true and scrollSet[14344] == true and scrollSet[10940] == true,
		"Watchlist Quick Refresh collects tradeable Enchant formula recipeItemID and reagents")
	check(not scrollSet[930999], "Watchlist Quick Refresh excludes vendor-only recipeItemID")

	-- (c) Disabled Quick Refresh icon alpha=1.0 (no 0.3025 double-alpha) + OnHide tooltip cleanup + hidden AH event skip
	if AuctionHouseFrame then AuctionHouseFrame:Hide() end
	view:Show()
	local qrBtn = view.quickRefreshBtn
	local icAlpha
	if qrBtn and qrBtn._mmIcon then
		local ic = qrBtn._mmIcon
		local origVC = ic.SetVertexColor
		ic.SetVertexColor = function(self, r, g, b, a)
			icAlpha = a
			if origVC then return origVC(self, r, g, b, a) end
		end
	end
	qrBtn:GetScript("OnEnter")(qrBtn)
	check(qrBtn._qrState == "ah_closed" and (qrBtn:GetAlpha() or 1) == 0.55 and (icAlpha == nil or icAlpha == 1.0),
		"Watchlist disabled quickRefreshBtn avoids double-alpha (btn=0.55, icon alpha=1.0)")
	check(GameTooltip:IsShown(), "Hovering Watchlist quickRefreshBtn shows tooltip")

	view:Hide()
	check(not GameTooltip:IsShown(), "Hiding Watchlist view clears quickRefreshBtn GameTooltip")

	-- Hidden view skips AUCTION_HOUSE_SHOW sync until OnShow
	if AuctionHouseFrame then AuctionHouseFrame:Show() end
	local onEv = view:GetScript("OnEvent")
	if onEv then onEv(view, "AUCTION_HOUSE_SHOW") end
	check(qrBtn._qrState == "ah_closed", "Hidden Watchlist skips AUCTION_HOUSE_SHOW quickRefreshBtn sync")
	view:Show()
	check(qrBtn._qrState == "ready", "Showing Watchlist syncs quickRefreshBtn to ready on OnShow")

	W.Clear()
	if AuctionHouseFrame then AuctionHouseFrame:SetShown(origAHShown == true) end
	ns.RECIPES = origRecipes
	ns.VENDOR_REAGENTS = origVendor
end

-- 16. Cycle 2 Regressions: Combat-safe colSettingsPopover keyboard capture & deferred PLAYER_REGEN_ENABLED flush
do
	local origCombat = _G.InCombatLockdown
	local inCombat = false
	_G.InCombatLockdown = function() return inCombat end

	view:Show()
	W.ToggleColumnSettings(true)
	local pop = view.colSettingsPopover
	check(pop and pop:IsShown() and pop.keyboard == true, "Watchlist colSettingsPopover enables keyboard out of combat")
	pop:GetScript("OnEvent")(pop, "PLAYER_REGEN_DISABLED")
	check(pop.keyboard == false and pop.propagate == true, "Watchlist colSettingsPopover pre-disables keyboard on PLAYER_REGEN_DISABLED")
	pop:GetScript("OnEvent")(pop, "PLAYER_REGEN_ENABLED")
	check(pop.keyboard == true, "Watchlist colSettingsPopover restores keyboard on PLAYER_REGEN_ENABLED while shown")

	local combatKbCalls = 0
	local origEnableKb = pop.EnableKeyboard
	pop.EnableKeyboard = function(self, v)
		if inCombat then combatKbCalls = combatKbCalls + 1 end
		return origEnableKb(self, v)
	end
	inCombat = true
	W.ToggleColumnSettings(false)
	check(combatKbCalls == 0 and pop._pendingKeyDisable == true and pop._events.PLAYER_REGEN_ENABLED == true,
		"Closing Watchlist colSettingsPopover in combat makes 0 EnableKeyboard calls and defers cleanup")
	inCombat = false
	pop:GetScript("OnEvent")(pop, "PLAYER_REGEN_ENABLED")
	check(pop.keyboard == false and pop._pendingKeyDisable == false and not pop._events.PLAYER_REGEN_ENABLED,
		"Leaving combat flushes deferred Watchlist colSettingsPopover keyboard disable")
	pop.EnableKeyboard = origEnableKb
	_G.InCombatLockdown = origCombat
end

-- 17. Wave 1 Fixes: Hidden-tab rebuild guard, S.evalSig caching, scoped ownership Invalidate, qrCacheIDs clear, ownedQty==0 guard
do
	W.Clear()
	W.Add({ kind = "item", itemID = 4304 })
	W.Add({ kind = "item", itemID = 7912 })
	W.Add({ kind = "recipe", recipe = profRecipe })
	view:Show()
	hostContainer:Show()
	W.Refresh(wlCtx)
	check(#W.GetFilteredRows() == 3, "Wave 1: Watchlist seeded with 3 watched entries")

	-- (a) Hidden-tab rebuilds: W.Add while hidden skips W.Refresh, invalidates S.rows, and refreshes on OnShow
	local evalCalls = 0
	local origEvalRows = W.EvaluateRows
	W.EvaluateRows = function(...)
		evalCalls = evalCalls + 1
		return origEvalRows(...)
	end

	view:Hide()
	evalCalls = 0
	W.Add({ kind = "item", itemID = 13463 })
	check(evalCalls == 0, "Wave 1: W.Add while Watchlist hidden skips EvaluateRows (got " .. tostring(evalCalls) .. ")")
	check(#W.GetFilteredRows() == 0, "Wave 1: W.Add while Watchlist hidden invalidates stale filteredRows")
	view:Show()
	check(evalCalls == 1 and #W.GetFilteredRows() == 4,
		"Wave 1: Watchlist OnShow refreshes invalidated rows once (evalCalls=" .. tostring(evalCalls) .. ", rows=" .. tostring(#W.GetFilteredRows()) .. ")")

	-- (b) S.evalSig skips EvaluateRows on filter/search/sort when eval inputs are unchanged
	evalCalls = 0
	MerchantMasterDB.watchlistFilter = "items"
	W.Refresh(wlCtx)
	MerchantMasterDB.watchlistFilter = "all"
	W.Refresh(wlCtx)
	MerchantMasterDB.watchlistSearch = "thick"
	W.Refresh(wlCtx)
	MerchantMasterDB.watchlistSearch = ""
	sortState.col = "unitAH"
	sortState.asc = true
	W.Refresh(wlCtx)
	sortState.col = "profit"
	sortState.asc = false
	W.Refresh(wlCtx)
	check(evalCalls == 0, "Wave 1: filter/search/sort reuse cached S.rows via S.evalSig (evalCalls=" .. tostring(evalCalls) .. ")")

	-- Changing applyAHCut or subCraftMode busts S.evalSig; raw app.ownershipRev does NOT defeat isOwnershipRelevant
	local cutCtx = {}
	for k, v in pairs(wlCtx) do cutCtx[k] = v end
	cutCtx.applyAHCut = false
	W.Refresh(cutCtx)
	check(evalCalls == 1, "Wave 1: changing applyAHCut busts S.evalSig and re-evaluates")
	local subCtx = {}
	for k, v in pairs(cutCtx) do subCtx[k] = v end
	subCtx.subCraftMode = "buy"
	W.Refresh(subCtx)
	check(evalCalls == 2, "Wave 1: changing subCraftMode busts S.evalSig and re-evaluates")
	local prevOwnRev = app.ownershipRev
	app.ownershipRev = (prevOwnRev or 0) + 1
	subCtx.statsContext = { ownershipRev = app.ownershipRev }
	W.Refresh(subCtx)
	check(evalCalls == 2, "R2: bumping raw ownershipRev alone does NOT bust S.evalSig (evalCalls=" .. tostring(evalCalls) .. ")")
	app.ownershipRev = prevOwnRev
	W.Refresh(wlCtx)

	-- (c) W.Invalidate("ownership", itemIDs) filters against watched IDs & clears S.qrCacheIDs when invalidating
	evalCalls = 0
	local qrBefore = W.CollectQuickRefreshItems()
	app.ownershipRev = (app.ownershipRev or 0) + 1
	W.Invalidate("ownership", { ids = { [999991] = true }, names = { ["Unwatched Trash Item"] = true } })
	W.Invalidate("ownership", { [999992] = true })
	W.Invalidate("ownership", { 999993 })
	W.Refresh(wlCtx)
	check(evalCalls == 0, "R2: unwatched ownership invalidations + ownershipRev bump skip EvaluateRows (evalCalls=" .. tostring(evalCalls) .. ")")
	check(W.CollectQuickRefreshItems() == qrBefore, "Wave 1: unwatched ownership invalidation preserves qrCacheIDs")

	app.ownershipRev = (app.ownershipRev or 0) + 1
	W.Invalidate("ownership", { ids = { [4304] = true } })
	check(W.CollectQuickRefreshItems() ~= qrBefore, "Wave 1: watched ownership invalidation clears qrCacheIDs")
	W.Refresh(wlCtx)
	check(evalCalls == 1, "R2: watched ownership invalidation bumps S.ownershipEpoch and re-evaluates")
	app.ownershipRev = prevOwnRev

	local qrAfter = W.CollectQuickRefreshItems()
	W.Invalidate()
	check(W.CollectQuickRefreshItems() ~= qrAfter, "Wave 1: unscoped W.Invalidate() clears S.qrCacheIDs")
	W.EvaluateRows = origEvalRows

	-- (d) ownedQty guard: explicit ownedCountsByID[id] == 0 is NOT masked by stale RecipeStats.ownedOutputQty
	local origRSGet = ns.RecipeStats and ns.RecipeStats.Get
	if ns.RecipeStats then
		ns.RecipeStats.Get = function(rec, sc)
			local res = origRSGet and origRSGet(rec, sc) or {}
			local copy = {}
			for k, v in pairs(res) do copy[k] = v end
			copy.ownedOutputQty = 9
			return copy
		end
		local zeroCtx = {}
		for k, v in pairs(wlCtx) do zeroCtx[k] = v end
		zeroCtx.ownedCountsByID = { [profRecipe.outputItemID] = 0 }
		local zeroRows = W.EvaluateRows(zeroCtx)
		local profZeroRow
		for _, r in ipairs(zeroRows) do
			if r.key == ("recipe:" .. tostring(profRecipe.spellID)) then profZeroRow = r; break end
		end
		check(profZeroRow ~= nil and profZeroRow.ownedQty == 0 and profZeroRow.ownedOutputQty == 0,
			"Wave 1: explicit ownedCountsByID[outID]==0 overrides stale RecipeStats.ownedOutputQty=9 (got "
			.. tostring(profZeroRow and profZeroRow.ownedQty) .. ")")
		ns.RecipeStats.Get = origRSGet
	end

	W.Clear()
end

-- 18. R2 Fixes: Hour/Store.version evalSig invalidation, hidden/minimized skip + deferred flush, 1136px 26-col minWidth bound
do
	W.Clear()
	W.Add({ kind = "item", itemID = 4304 })
	W.Add({ kind = "item", itemID = 7912 })
	app.panel:Show()
	app._minimized = false
	hostContainer:Show()
	view:Show()
	W.Refresh(wlCtx)

	local evalCalls = 0
	local origEvalRows = W.EvaluateRows
	W.EvaluateRows = function(...)
		evalCalls = evalCalls + 1
		return origEvalRows(...)
	end

	-- (a) Hour boundary rollover & Analytics.Store.version bust S.evalSig
	local baseNow = (host.getFixtureNow and host.getFixtureNow()) or time()
	if host.setFixtureNow then
		host.setFixtureNow(baseNow)
		W.Refresh(wlCtx)
		evalCalls = 0
		host.setFixtureNow(baseNow + 1200)
		W.Refresh(wlCtx)
		check(evalCalls == 0, "R2: same-hour refresh keeps Watchlist S.evalSig cached (evalCalls=" .. tostring(evalCalls) .. ")")
		host.setFixtureNow(baseNow + 3600)
		W.Refresh(wlCtx)
		check(evalCalls == 1, "R2: +3600s hour transition busts Watchlist S.evalSig (evalCalls=" .. tostring(evalCalls) .. ")")
		host.setFixtureNow(baseNow)
		W.Refresh(wlCtx)
	end

	local Store = ns.Analytics and ns.Analytics.Store
	if Store then
		evalCalls = 0
		local origStoreVer = Store.version or 0
		Store.version = origStoreVer + 1
		W.Refresh(wlCtx)
		check(evalCalls == 1, "R2: Analytics.Store.version bump busts Watchlist S.evalSig (evalCalls=" .. tostring(evalCalls) .. ")")
		Store.version = origStoreVer
		W.Refresh(wlCtx)
	end

	-- (b) Hidden app.panel or minimized app skips rebuilds and flushes on next show
	evalCalls = 0
	app.panel:Hide()
	W.Add({ kind = "item", itemID = 13463 })
	W.Refresh(wlCtx)
	check(evalCalls == 0, "R2: hidden app.panel skips Watchlist rebuilds (evalCalls=" .. tostring(evalCalls) .. ")")
	app.panel:Show()
	check(evalCalls == 1 and #W.GetFilteredRows() == 3,
		"R2: app.panel:Show() flushes deferred Watchlist rebuild once (evalCalls=" .. tostring(evalCalls) .. ", rows=" .. tostring(#W.GetFilteredRows()) .. ")")

	evalCalls = 0
	app._minimized = true
	W.Add({ kind = "item", itemID = 13464 })
	W.Refresh(wlCtx)
	check(evalCalls == 0, "R2: app._minimized skips Watchlist rebuilds (evalCalls=" .. tostring(evalCalls) .. ")")
	app._minimized = false
	W.Refresh(wlCtx)
	check(evalCalls == 1 and #W.GetFilteredRows() == 4,
		"R2: restoring from app._minimized rebuilds Watchlist with deferred entry (evalCalls=" .. tostring(evalCalls) .. ", rows=" .. tostring(#W.GetFilteredRows()) .. ")")

	W.EvaluateRows = origEvalRows

	-- (c) 26 enabled columns keep setMinimumWidth bounded for 1136px/1140px collapsed windows
	local allColKeys = {
		"trend7dDelta", "subCraftLabel", "vendorSell", "turnoverPerDay",
		"categoryLabel", "sourceLabel", "requiredSkill", "wowheadURL",
	}
	for _, k in ipairs(allColKeys) do
		W.SetColumnVisible(k, true)
	end
	check(#tbl.columns == 26, "R2: all 26 Watchlist columns enabled (got " .. tostring(#tbl.columns) .. ")")

	local capturedMinW = nil
	local origSetMin = wlCtx.setMinimumWidth
	local origPad = wlCtx.windowPadding
	wlCtx.setMinimumWidth = function(w) capturedMinW = w end

	wlCtx.windowPadding = 268
	W.Layout(1036, 620)
	check(capturedMinW ~= nil and capturedMinW <= 1320,
		"R2: 26-col Watchlist setMinimumWidth bounded <= 1320 with expanded windowPadding=268 (got " .. tostring(capturedMinW) .. ")")

	wlCtx.windowPadding = 84
	capturedMinW = nil
	W.Layout(1036, 620)
	check(capturedMinW ~= nil and capturedMinW <= 1136,
		"R2: 26-col Watchlist setMinimumWidth bounded <= 1136 with collapsed windowPadding=84 (got " .. tostring(capturedMinW) .. ")")

	local packedSum = 4
	for _, col in ipairs(tbl.columns or {}) do
		packedSum = packedSum + (col.minWidth or 0) + 5
	end
	check(packedSum <= 1012,
		"R2: 26-col Watchlist packs cleanly into <= 1012px table width (got " .. tostring(packedSum) .. ")")

	wlCtx.setMinimumWidth = origSetMin
	wlCtx.windowPadding = origPad
	W.ResetColumns()
	W.Clear()
end

-- 19. R3 #15: Unregister MODIFIER_STATE_CHANGED & AH events while Watchlist or panel is hidden + re-register on Show
do
	app.panel:Show()
	app._minimized = false
	hostContainer:Show()
	view:Show()
	check(view._events.MODIFIER_STATE_CHANGED == true
		and view._events.AUCTION_HOUSE_SHOW == true
		and view._events.AUCTION_HOUSE_CLOSED == true,
		"R3 #15: Visible Watchlist registers MODIFIER_STATE_CHANGED & AH events")

	view:Hide()
	check(not view._events.MODIFIER_STATE_CHANGED
		and not view._events.AUCTION_HOUSE_SHOW
		and not view._events.AUCTION_HOUSE_CLOSED,
		"R3 #15: Hidden Watchlist unregisters MODIFIER_STATE_CHANGED & AH events")

	view:Show()
	check(view._events.MODIFIER_STATE_CHANGED == true,
		"R3 #15: Re-showing Watchlist re-registers MODIFIER_STATE_CHANGED")

	app.panel:Hide()
	check(not view._events.MODIFIER_STATE_CHANGED
		and not view._events.AUCTION_HOUSE_SHOW
		and not view._events.AUCTION_HOUSE_CLOSED,
		"R3 #15: Hiding app.panel unregisters Watchlist events even while view:IsShown()")

	app.panel:Show()
	check(view._events.MODIFIER_STATE_CHANGED == true
		and view._events.AUCTION_HOUSE_SHOW == true
		and view._events.AUCTION_HOUSE_CLOSED == true,
		"R3 #15: Showing app.panel re-registers Watchlist events and syncs state")
end

-- 20. Phase-1 P0 regressions (LIST-008, LIST-015c)
do
	-- LIST-015(c): parseKeyString rejects unknown prefixes
	local badKey, badMeta = W.NormalizeKey("bogus:12345")
	check(badKey == nil and badMeta == nil, "LIST-015: W.NormalizeKey rejects unknown 'bogus:12345' prefix")
	local okKey, okMeta = W.NormalizeKey("item:4304")
	check(okKey == "item:4304" and okMeta and okMeta.kind == "item", "LIST-015: W.NormalizeKey still accepts valid 'item:4304'")

	-- LIST-008(a): EvaluateRows shallow-copies host statsContext and overrides economy without mutating shared host table
	W.Clear()
	W.Add({ kind = "recipe", spellID = profRecipe.spellID })
	local sharedHostCtx = { economy = "Normal-Horde", applyAHCut = true, now = 111111 }
	local origGetSC = app.getRecipeStatsContext
	local seenStatsCtx = nil
	local origRSGet = ns.RecipeStats and ns.RecipeStats.Get
	app.getRecipeStatsContext = function() return sharedHostCtx end
	if ns.RecipeStats and origRSGet then
		ns.RecipeStats.Get = function(rec, sc)
			seenStatsCtx = sc
			return origRSGet(rec, sc)
		end
	end
	W.EvaluateRows({ db = MerchantMasterDB, econInfo = { effectiveKey = "Hardcore-Alliance" }, applyAHCut = true, now = 222222 })
	app.getRecipeStatsContext = origGetSC
	if ns.RecipeStats and origRSGet then ns.RecipeStats.Get = origRSGet end
	check(seenStatsCtx ~= nil and seenStatsCtx ~= sharedHostCtx
		and seenStatsCtx.economy == "Hardcore-Alliance" and seenStatsCtx.now == 222222,
		"LIST-008: Watchlist buildStatsContext passes shallow copy with overridden economy and now")
	check(sharedHostCtx.economy == "Normal-Horde" and sharedHostCtx.now == 111111,
		"LIST-008: Watchlist buildStatsContext does not mutate host's shared getRecipeStatsContext table")

	-- LIST-008(b): W.Refresh re-evaluates when Analytics.Inventory.version or GetDynamicAHCut() changes
	local evalCount = 0
	local origEval = W.EvaluateRows
	W.EvaluateRows = function(...)
		evalCount = evalCount + 1
		return origEval(...)
	end
	local inv = ns.Analytics and ns.Analytics.Inventory
	local origInvVer = inv and inv.version
	local origDynCut = ns.GetDynamicAHCut
	local dynCutVal = 0.05
	ns.GetDynamicAHCut = function() return dynCutVal end
	W.Invalidate()
	W.Refresh(wlCtx)
	W.Refresh(wlCtx)
	check(evalCount == 1, "LIST-008: Watchlist Refresh hits evalSig cache when unchanged (evals=" .. tostring(evalCount) .. ")")
	if inv then
		inv.version = (origInvVer or 0) + 1
		W.Refresh(wlCtx)
		check(evalCount == 2, "LIST-008: Watchlist evalSig invalidates on Analytics.Inventory.version change")
		inv.version = origInvVer
	end
	local beforeCutEvals = evalCount
	dynCutVal = 0.15
	W.Refresh(wlCtx)
	check(evalCount == beforeCutEvals + 1, "LIST-008: Watchlist evalSig invalidates on GetDynamicAHCut() change")
	ns.GetDynamicAHCut = origDynCut
	W.EvaluateRows = origEval
	W.Clear()
end

-- 21. Phase-2 P1 Performance Regressions (LIST-018 Watchlist half, LIST-022 Watchlist half)
do
	-- LIST-018(b): CollectQuickRefreshItems enforces IsItemSellable, collects vellum/enchantItemID, and uses depth-aware visitedDepth + inStack
	local origRecipes = ns.RECIPES
	local origVendor = ns.VENDOR_REAGENTS
	local origSellable = ns.IsItemSellable
	local origBop = ns.ITEM_BOP
	ns.VENDOR_REAGENTS = ns.VENDOR_REAGENTS or {}
	ns.ITEM_BOP = ns.ITEM_BOP or {}

	local wlBopOut, wlBopReag, wlTradeReag, wlVellum, wlEnchItem = 981001, 981002, 981003, 981004, 981005
	local dagRoot, dagA1, dagA2, dagA3, dagShared, dagSub1, dagSub2, dagSub3, dagSub4, dagCyc1, dagCyc2 =
		981100, 981101, 981102, 981103, 981104, 981105, 981106, 981107, 981108, 981109, 981110

	ns.IsItemSellable = function(id)
		if id == wlBopOut or id == wlBopReag then return false end
		if origSellable then return origSellable(id) end
		return true
	end
	ns.RECIPES = {
		{ spellID = 982001, outputItemID = wlBopOut, reagents = { { wlBopReag, 1 }, { wlTradeReag, 2 } } },
		{ spellID = 982002, isEnchant = true, vellumItemID = wlVellum, recipeItemID = 981099, acqType = "ah", reagents = { { wlTradeReag, 1 } } },
		{ spellID = 982003, isEnchant = true, enchantItemID = wlEnchItem, acqType = "trainer", reagents = { { wlTradeReag, 1 } } },
		-- DAG: dagRoot reaches dagShared at depth 4 via A1->A2->A3->dagShared FIRST, then at depth 1 directly!
		{ spellID = 982100, outputItemID = dagRoot, reagents = { { dagA1, 1 }, { dagShared, 1 }, { dagCyc1, 1 } } },
		{ spellID = 982101, outputItemID = dagA1, reagents = { { dagA2, 1 } } },
		{ spellID = 982102, outputItemID = dagA2, reagents = { { dagA3, 1 } } },
		{ spellID = 982103, outputItemID = dagA3, reagents = { { dagShared, 1 } } },
		{ spellID = 982104, outputItemID = dagShared, reagents = { { dagSub1, 1 } } },
		{ spellID = 982105, outputItemID = dagSub1, reagents = { { dagSub2, 1 } } },
		{ spellID = 982106, outputItemID = dagSub2, reagents = { { dagSub3, 1 } } },
		{ spellID = 982107, outputItemID = dagSub3, reagents = { { dagSub4, 1 } } },
		-- Cycle: dagCyc1 <-> dagCyc2 must terminate cleanly
		{ spellID = 982109, outputItemID = dagCyc1, reagents = { { dagCyc2, 1 } } },
		{ spellID = 982110, outputItemID = dagCyc2, reagents = { { dagCyc1, 1 } } },
	}
	W.Clear()
	W.Add({ kind = "item", itemID = wlBopOut })
	W.Add({ kind = "recipe", spellID = 982001, itemID = wlBopOut })
	W.Add({ kind = "recipe", spellID = 982002 })
	W.Add({ kind = "recipe", spellID = 982003 })
	W.Add({ kind = "recipe", spellID = 982100, itemID = dagRoot })
	local qr18 = W.CollectQuickRefreshItems()
	local set18 = {}
	for _, id in ipairs(qr18) do set18[id] = true end
	check(not set18[wlBopOut] and not set18[wlBopReag] and set18[wlTradeReag] == true,
		"LIST-018: Watchlist CollectQuickRefreshItems skips BoP/unsellable outputs & reagents while keeping tradeable reagents")
	check(set18[wlVellum] == true and set18[wlEnchItem] == true and set18[981099] == true,
		"LIST-018: Watchlist CollectQuickRefreshItems collects vellumItemID, enchantItemID, and tradeable recipe scroll")
	check(set18[dagShared] == true and set18[dagSub1] == true and set18[dagSub2] == true and set18[dagSub3] == true and set18[dagSub4] == true,
		"LIST-018: Watchlist visitedDepth re-expands shared sub-recipe at shallower depth 1 after initial depth-4 hit")
	check(set18[dagCyc1] == true and set18[dagCyc2] == true,
		"LIST-018: Watchlist inStack terminates cyclic recipes cleanly")

	W.Clear()
	ns.RECIPES = origRecipes
	ns.VENDOR_REAGENTS = origVendor
	ns.IsItemSellable = origSellable
	ns.ITEM_BOP = origBop

	-- LIST-022: Watchlist avoids GetRegions / AttachTactileMicroUX / cell re-anchoring / uncached HeatStrip / border churn on repeat repaints
	W.Add({ kind = "item", itemID = 4304 })
	view:Show()
	hostContainer:Show()
	W.Refresh(wlCtx)

	local getRegCalls, microCalls = 0, 0
	local origGetReg = tbl.headerBar and tbl.headerBar.GetRegions
	if tbl.headerBar and origGetReg then
		tbl.headerBar.GetRegions = function(self, ...)
			getRegCalls = getRegCalls + 1
			return origGetReg(self, ...)
		end
	end
	local origMicro = ns.Theme and ns.Theme.AttachTactileMicroUX
	if ns.Theme and origMicro then
		ns.Theme.AttachTactileMicroUX = function(...)
			microCalls = microCalls + 1
			return origMicro(...)
		end
	end

	-- Seed a mock heat strip to verify cellValueCache caching + border texture skip on repeat bindRow
	local stripCalls, borderCalls = 0, 0
	local origGetStrip = ns.Pricing and ns.Pricing.GetItemHeatStrip24h
	local fakeStrip = { hourly = {}, tz = "UTC", obsHours = 24 }
	for h = 0, 23 do fakeStrip.hourly[h] = 10000 + h * 100 end
	if ns.Pricing then
		ns.Pricing.GetItemHeatStrip24h = function(...)
			stripCalls = stripCalls + 1
			return fakeStrip
		end
	end
	local origHasSnaps = ns.HasSnapshots
	ns.HasSnapshots = function() return true end

	-- First RepaintVisible warms cellValueCache heatStrip & border palette state
	W.Invalidate()
	W.Refresh(wlCtx)
	local boundFrame
	for _, fr in ipairs(tbl.scrollBox._frames or {}) do
		if fr:IsShown() and fr.data and fr.data.itemID == 4304 then
			boundFrame = fr
			break
		end
	end
	check(boundFrame ~= nil and boundFrame.cellGroup ~= nil, "LIST-022: Watchlist row frame bound for churn checks")

	-- Wrap cell geometry & heatStrip border textures on the bound row
	local anchorCalls, sizeCalls, parentCalls = 0, 0, 0
	local savedCellFns = {}
	for _, c in ipairs(boundFrame.cells or {}) do
		local oSP, oCA, oPt, oSz = c.SetParent, c.ClearAllPoints, c.SetPoint, c.SetSize
		savedCellFns[c] = { oSP, oCA, oPt, oSz }
		c.SetParent = function(self, ...) parentCalls = parentCalls + 1; return oSP(self, ...) end
		c.ClearAllPoints = function(self, ...) anchorCalls = anchorCalls + 1; return oCA(self, ...) end
		c.SetPoint = function(self, ...) anchorCalls = anchorCalls + 1; return oPt(self, ...) end
		c.SetSize = function(self, ...) sizeCalls = sizeCalls + 1; return oSz(self, ...) end
	end
	local savedEdgeFns = {}
	local dmCell = boundFrame.cellGroup.cellsByKey and boundFrame.cellGroup.cellsByKey.demandSort
	local dmFrame = dmCell and dmCell.heatStrip and (dmCell.heatStrip.frame or dmCell.heatStrip)
	for _, tex in ipairs((dmFrame and dmFrame._mmStripBorder) or {}) do
		local oCT = tex.SetColorTexture
		savedEdgeFns[tex] = oCT
		tex.SetColorTexture = function(self, ...) borderCalls = borderCalls + 1; return oCT(self, ...) end
	end

	getRegCalls, microCalls, stripCalls, borderCalls = 0, 0, 0, 0
	W.Refresh(wlCtx)
	W.RepaintVisible()
	W.RepaintVisible()

	-- Restore wrapped methods immediately
	if tbl.headerBar and origGetReg then tbl.headerBar.GetRegions = origGetReg end
	if ns.Theme and origMicro then ns.Theme.AttachTactileMicroUX = origMicro end
	if ns.Pricing then ns.Pricing.GetItemHeatStrip24h = origGetStrip end
	ns.HasSnapshots = origHasSnaps
	for c, fns in pairs(savedCellFns) do
		c.SetParent, c.ClearAllPoints, c.SetPoint, c.SetSize = fns[1], fns[2], fns[3], fns[4]
	end
	for tex, oCT in pairs(savedEdgeFns) do
		tex.SetColorTexture = oCT
	end

	check(getRegCalls == 0, "LIST-022: styleHeaders caches headerBar textures (0 GetRegions calls, got " .. tostring(getRegCalls) .. ")")
	check(microCalls == 0, "LIST-022: styleHeaders guards AttachTactileMicroUX with _wlMicroUX (0 calls, got " .. tostring(microCalls) .. ")")
	check(parentCalls == 0 and anchorCalls == 0 and sizeCalls == 0,
		string.format("LIST-022: bindRow skips unchanged cell re-anchoring/resizing (parent=%d anchor=%d size=%d)", parentCalls, anchorCalls, sizeCalls))
	check(stripCalls == 0, "LIST-022: bindRow reuses cached heatStrip from cellValueCache (0 GetItemHeatStrip24h calls, got " .. tostring(stripCalls) .. ")")
	check(borderCalls == 0, "LIST-022: applyDemandHeatLayout skips border SetColorTexture when palette unchanged (0 calls, got " .. tostring(borderCalls) .. ")")

	-- External direct DB mutation on watchlistColumns is still detected cleanly without fingerprint()
	MerchantMasterDB.watchlistColumns.hidden.vendorSell = nil
	W.RepaintVisible()
	check(#tbl.columns == 19, "LIST-022: Direct DB watchlistColumns.hidden change is detected cleanly on RepaintVisible")
	W.ResetColumns()
	check(#tbl.columns == 18, "LIST-022: ResetColumns restores 18 default columns cleanly")
	W.Clear()
end

-- 16. Phase-3 P2/P3 Regressions (LIST-034, LIST-045-WL)
do
	W.Clear()

	-- 16a (LIST-034a): Cross-economy GetCanonicalItemPrice (respecting isAbsent), econKey on GetItemMarketValue7d & GetDailySold, dynamic GetDynamicAHCut
	do
		local origCanon = ns.GetCanonicalItemPrice
		local origMV7 = ns.GetItemMarketValue7d
		local origDaily = ns.GetDailySold
		local origSalesInfo = ns.GetSalesDisplayInfo
		local origMultiDemand = ns.GetMultiSourceDemand
		local origSnap = ns.QueryLocalSnapshot
		local origRSGet = ns.RecipeStats and ns.RecipeStats.Get
		local origDynCut = ns.GetDynamicAHCut

		local seenCanonEcon, seenMV7Econ, seenDailyEcon = nil, nil, nil
		ns.GetCanonicalItemPrice = function(id, ek)
			seenCanonEcon = ek
			if id == 4304 then
				return { price = nil, listed = 0, isAbsent = true, source = "Live AH" }
			elseif id == 2589 then
				return { price = 10000, listed = 12, isAbsent = false, source = "CrossEconAH" }
			end
			return { price = 20000, listed = 5, isAbsent = false, source = "CrossEconAH" }
		end
		ns.GetItemMarketValue7d = function(id, ek)
			seenMV7Econ = ek
			return 12000
		end
		ns.GetDailySold = function(id, ek)
			seenDailyEcon = ek
			return 4.5
		end
		ns.GetSalesDisplayInfo = function() return nil end
		ns.GetMultiSourceDemand = function() return nil end
		ns.QueryLocalSnapshot = function() return 99999, { minBuyout = 99999, marketValue = 12000, qty = 9 } end

		W.Add({ kind = "item", itemID = 4304 }) -- absent -> unitAH MUST remain nil
		W.Add({ kind = "item", itemID = 2589 }) -- priced in cross-econ
		local crossRows = W.EvaluateRows({
			db = MerchantMasterDB,
			econInfo = { effectiveKey = "OtherRealm-Alliance:neutral" },
			totalPortfolioValue = 100000,
		})
		local byID = {}
		for _, r in ipairs(crossRows) do byID[r.itemID] = r end
		check(seenCanonEcon == "OtherRealm-Alliance:neutral" and seenMV7Econ == "OtherRealm-Alliance:neutral" and seenDailyEcon == "OtherRealm-Alliance:neutral",
			string.format("LIST-034a: Cross-economy econKey forwarded to GetCanonicalItemPrice/GetItemMarketValue7d/GetDailySold (%s/%s/%s)",
				tostring(seenCanonEcon), tostring(seenMV7Econ), tostring(seenDailyEcon)))
		check(byID[4304] and byID[4304].unitAH == nil and byID[4304].listed == 0,
			"LIST-034a: can.isAbsent == true keeps unitAH nil without snapshot fallback")
		check(byID[2589] and byID[2589].unitAH == 10000 and byID[2589].listed == 12 and byID[2589].ahSource == "CrossEconAH",
			"LIST-034a: Cross-economy item reads canonical price/listed/source")

		-- Recipe fallback profit honors dynamic 15% Neutral AH cut (10000 * 0.85 - 5000 = 3500, NOT 4500)
		W.Clear()
		W.Add({ kind = "recipe", spellID = profRecipe.spellID })
		if ns.RecipeStats then
			ns.RecipeStats.Get = function()
				return { craftCost = 5000, unitAH = 10000, profit = nil, sellable = true }
			end
		end
		ns.GetDynamicAHCut = function() return 0.15 end
		local recRows = W.EvaluateRows({
			db = MerchantMasterDB,
			econInfo = { effectiveKey = "OtherRealm-Alliance:neutral" },
			applyAHCut = true,
			totalPortfolioValue = 100000,
		})
		check(recRows[1] and recRows[1].profit == 3500,
			"LIST-034a: Watchlist recipe fallback profit uses dynamic 15% AH cut (expected 3500, got " .. tostring(recRows[1] and recRows[1].profit) .. ")")

		ns.GetCanonicalItemPrice = origCanon
		ns.GetItemMarketValue7d = origMV7
		ns.GetDailySold = origDaily
		ns.GetSalesDisplayInfo = origSalesInfo
		ns.GetMultiSourceDemand = origMultiDemand
		ns.QueryLocalSnapshot = origSnap
		if ns.RecipeStats then ns.RecipeStats.Get = origRSGet end
		ns.GetDynamicAHCut = origDynCut
		W.Clear()
	end

	-- 16b (LIST-034b): resolveTotalPortfolioValue prefers Model.PortfolioSeries & gates _G.GetMoney() on active economy; evalPortfolioMetrics stays 100% gross
	do
		local Model = ns.Analytics and ns.Analytics.Model
		local origPS = Model and Model.PortfolioSeries
		local origComp = Model and Model.Compute
		local origGetMoney = _G.GetMoney
		local origDetect = ns.DetectActiveEconomy
		local origCanon = ns.GetCanonicalItemPrice
		local origTrend24 = ns.MarketScan and ns.MarketScan.GetItemTrend24h
		local psCalls, compCalls, moneyCalls = 0, 0, 0
		if Model then
			Model.PortfolioSeries = function(args)
				psCalls = psCalls + 1
				if args and args.econ == "Normal-Horde" then return { latestTotal = 750000 } end
				return { latestTotal = 0 }
			end
			Model.Compute = function(...)
				compCalls = compCalls + 1
				return { latestTotal = 999999 }
			end
		end
		_G.GetMoney = function()
			moneyCalls = moneyCalls + 1
			return 555555
		end
		ns.DetectActiveEconomy = function() return "Normal-Horde" end
		ns.GetCanonicalItemPrice = function() return { price = 10000, listed = 5, isAbsent = false, source = "Live AH" } end
		if ns.MarketScan then
			ns.MarketScan.GetItemTrend24h = function()
				return { startPrice24h = 9500, currentPrice = 10000, hoursCollected = 8, trendPct = 5.263 }
			end
		end

		W.Clear()
		W.Add({ kind = "item", itemID = 2589 })
		local activeRows = W.EvaluateRows({
			db = MerchantMasterDB,
			econInfo = { effectiveKey = "Normal-Horde" },
			ownedCountsByID = { [2589] = 10 },
		})
		-- 10 held @ 10000c = 100000c gross (Guardrail #6), delta24h = +5000c; portfolioBase24h = 750000 - 5000 = 745000
		check(psCalls == 1 and compCalls == 0 and activeRows[1]
			and activeRows[1].portfolioValue == 100000 and activeRows[1].portfolioDelta24h == 5000
			and activeRows[1].portfolioBase24h == 745000,
			string.format("LIST-034b/Guardrail-6: EvaluateRows uses Model.PortfolioSeries (ps=%d comp=%d) and keeps 100%% gross portfolioValue=100000 (got val=%s base=%s)",
				psCalls, compCalls, tostring(activeRows[1] and activeRows[1].portfolioValue), tostring(activeRows[1] and activeRows[1].portfolioBase24h)))

		-- Cross-economy with PortfolioSeries.latestTotal==0 MUST NOT fall back to logged-in _G.GetMoney()
		local crossPortRows = W.EvaluateRows({
			db = MerchantMasterDB,
			econInfo = { effectiveKey = "OtherRealm-Alliance:neutral" },
			ownedCountsByID = { [2589] = 10 },
		})
		check(moneyCalls == 0 and crossPortRows[1] and crossPortRows[1].portfolioValue == 100000,
			string.format("LIST-034b: Cross-economy skips _G.GetMoney() fallback (moneyCalls=%d) and keeps 100%% gross on neutral", moneyCalls))

		if Model then
			Model.PortfolioSeries = origPS
			Model.Compute = origComp
		end
		_G.GetMoney = origGetMoney
		ns.DetectActiveEconomy = origDetect
		ns.GetCanonicalItemPrice = origCanon
		if ns.MarketScan then ns.MarketScan.GetItemTrend24h = origTrend24 end
		W.Clear()
	end

	-- 16c (LIST-034c & 034d): ResolveDowHour in computeTrend24h, nil live unitAH skips trend24h, BoP skips trends
	do
		local origCanon = ns.GetCanonicalItemPrice
		local origTrend24 = ns.MarketScan and ns.MarketScan.GetItemTrend24h
		local origTrend7 = ns.MarketScan and ns.MarketScan.GetItemTrend7d
		local origStrip = ns.Pricing and ns.Pricing.GetItemHeatStrip24h
		local origResolveDow = ns.Pricing and ns.Pricing.ResolveDowHour

		-- Live unitAH == nil (absent) MUST yield trend24hPct == nil even when t24.currentPrice > 0
		ns.GetCanonicalItemPrice = function() return { price = nil, listed = 0, isAbsent = true, source = "Live AH" } end
		if ns.MarketScan then
			ns.MarketScan.GetItemTrend24h = function()
				return { startPrice24h = 10000, currentPrice = 15000, hoursCollected = 6, trendPct = 50 }
			end
		end
		W.Clear()
		W.Add({ kind = "item", itemID = 2589 })
		local absentRows = W.EvaluateRows({ db = MerchantMasterDB, now = 1700000000, totalPortfolioValue = 100000 })
		check(absentRows[1] and absentRows[1].unitAH == nil and absentRows[1].trend24hPct == nil,
			"LIST-034d: Absent live unitAH skips 24h trend instead of falling back to stale t24.currentPrice")

		-- HeatStrip fallback resolves hour via Pricing.ResolveDowHour(tNow, strip) honoring context.now
		local capturedNow, capturedStrip = nil, nil
		ns.GetCanonicalItemPrice = function() return { price = 10000, listed = 4, isAbsent = false, source = "Live AH" } end
		if ns.MarketScan then ns.MarketScan.GetItemTrend24h = function() return nil end end
		local mockStrip = { hourly = { [4] = 8000, [5] = 9000 }, tz = "America/New_York" }
		if ns.Pricing then
			ns.Pricing.GetItemHeatStrip24h = function() return mockStrip end
			ns.Pricing.ResolveDowHour = function(ts, spec)
				capturedNow = ts
				capturedStrip = spec
				return 2, 3
			end
		end
		local stripRows = W.EvaluateRows({ db = MerchantMasterDB, now = 1700012345, totalPortfolioValue = 100000 })
		check(capturedNow == 1700012345 and capturedStrip == mockStrip
			and stripRows[1] and stripRows[1].trend24hStart == 8000 and stripRows[1].trend24hSource == "heat24"
			and approx(stripRows[1].trend24hPct, 25.0, 0.01),
			string.format("LIST-034c: computeTrend24h uses Pricing.ResolveDowHour(tNow, strip) (ts=%s start=%s pct=%s)",
				tostring(capturedNow), tostring(stripRows[1] and stripRows[1].trend24hStart), tostring(stripRows[1] and stripRows[1].trend24hPct)))

		-- BoP item skips trends completely
		local origSellable = ns.IsItemSellable
		local t24Calls, t7Calls = 0, 0
		ns.IsItemSellable = function(id) if id == 98765 then return false end; return origSellable and origSellable(id) end
		if ns.MarketScan then
			ns.MarketScan.GetItemTrend24h = function() t24Calls = t24Calls + 1; return { startPrice24h = 100, currentPrice = 200, trendPct = 100 } end
			ns.MarketScan.GetItemTrend7d = function() t7Calls = t7Calls + 1; return { startPrice7d = 100, trendPct = 100 } end
		end
		W.Clear()
		W.Add({ kind = "item", itemID = 98765 })
		local bopRows = W.EvaluateRows({ db = MerchantMasterDB, totalPortfolioValue = 100000 })
		check(bopRows[1] and bopRows[1].sellable == false and bopRows[1].trendPct == nil and bopRows[1].trend24hPct == nil and t24Calls == 0 and t7Calls == 0,
			"LIST-034d: BoP/unsellable item skips 7d and 24h trend computation")

		ns.GetCanonicalItemPrice = origCanon
		ns.IsItemSellable = origSellable
		if ns.MarketScan then
			ns.MarketScan.GetItemTrend24h = origTrend24
			ns.MarketScan.GetItemTrend7d = origTrend7
		end
		if ns.Pricing then
			ns.Pricing.GetItemHeatStrip24h = origStrip
			ns.Pricing.ResolveDowHour = origResolveDow
		end
		W.Clear()
	end

	-- 16d (LIST-045-WL): Watchlist heat popover uses 580x360 with showCurve=true & skipInitialRedraw=true
	do
		local origHasSnaps = ns.HasSnapshots
		local origGetStrip = ns.Pricing and ns.Pricing.GetItemHeatStrip24h
		local origCreateDrawer = ns.Analytics and ns.Analytics.Chart and ns.Analytics.Chart.CreateHeatmapTimingDrawer
		local capturedOpts = nil
		ns.HasSnapshots = function() return true end
		local mockStripPop = { hourly = {}, tz = "UTC", obsHours = 24 }
		for hh = 0, 23 do mockStripPop.hourly[hh] = 10000 + hh * 100 end
		if ns.Pricing then
			ns.Pricing.GetItemHeatStrip24h = function() return mockStripPop end
		end
		if ns.Analytics and ns.Analytics.Chart and origCreateDrawer then
			ns.Analytics.Chart.CreateHeatmapTimingDrawer = function(parent, w, h, opts)
				capturedOpts = opts
				return origCreateDrawer(parent, w, h, opts)
			end
		end
		W.Clear()
		W.Add({ kind = "item", itemID = 4304 })
		W.Invalidate()
		W.Refresh({
			db = MerchantMasterDB,
			econInfo = { effectiveKey = "Normal-Horde" },
			totalPortfolioValue = 100000,
		})
		local targetCell = nil
		for _, fr in ipairs(tbl.scrollBox._frames or {}) do
			if fr:IsShown() and fr.data and fr.data.itemID == 4304 then
				targetCell = fr.cellGroup and fr.cellGroup.cellsByKey and fr.cellGroup.cellsByKey.demandSort
				break
			end
		end
		if targetCell and targetCell:GetScript("OnClick") then
			targetCell:Click("LeftButton")
		end
		if ns.Analytics and ns.Analytics.Chart and origCreateDrawer then
			ns.Analytics.Chart.CreateHeatmapTimingDrawer = origCreateDrawer
		end
		if ns.Pricing then ns.Pricing.GetItemHeatStrip24h = origGetStrip end
		ns.HasSnapshots = origHasSnaps

		local hPop = W.GetHeatPopover and W.GetHeatPopover()
		check(hPop ~= nil and hPop:IsShown() and hPop:GetWidth() == 580 and hPop:GetHeight() == 360,
			string.format("LIST-045-WL: Watchlist heat popover opens at 580x360 (got shown=%s %sx%s)",
				tostring(hPop and hPop:IsShown()), tostring(hPop and hPop:GetWidth()), tostring(hPop and hPop:GetHeight())))
		check(hPop and hPop.drawer and hPop.drawer._showCurve == true,
			"LIST-045-WL: Watchlist heat popover keeps showCurve=true")
		if capturedOpts then
			check(capturedOpts.skipInitialRedraw == true,
				"LIST-045-WL: Watchlist heat popover passes skipInitialRedraw=true to CreateHeatmapTimingDrawer")
		end
		if hPop and hPop.drawer then
			local gridH = hPop.drawer._gridH or 0
			local cf = hPop.drawer.curveFrame
			local cfTop = cf and cf._points and cf._points[1] and -(cf._points[1][5] or 0) or 0
			local cfBot = cfTop + (cf and cf:GetHeight() or 0)
			check(gridH >= 126 and cfBot >= 346 and cfBot <= 360,
				string.format("LIST-045-WL: 360px height gives gridH>=126 (%d) and curveBottom in [346,360] (%d)", gridH, cfBot))
		end
		if W.CloseHeatPopover then W.CloseHeatPopover() end
		W.Clear()
	end

	-- 16e (LIST-059): Narrow summary visibility (< 400px + live shiftBadge width), softSep row highlight, heatStrip justifyV preservation
	do
		W.Layout(360)
		check(view.summary and not view.summary:IsShown(),
			"LIST-059c: W.Layout(360) hides v.summary cleanly without vw >= 400 guard")
		W.Layout(960)
		check(view.summary and view.summary:IsShown(),
			"LIST-059c: W.Layout(960) shows v.summary when header has >= 64px gap")

		-- Shift badge live width check: at w=760, gap = 760 - 324 - (318 + shiftW) = 118 - shiftW; shiftBadge width 60 -> shiftW=68 -> gap=50 < 64 -> hidden
		if view.shiftBadge and view.shiftBadge.SetWidth then
			local prevBW = view.shiftBadge:GetWidth()
			view.shiftBadge:SetWidth(60)
			W.SetShiftMode(true)
			W.Layout(760)
			check(not view.summary:IsShown(),
				"LIST-059c: W.Layout uses live shiftBadge:GetWidth()+8 when computing summary clearance")
			W.SetShiftMode(false)
			if prevBW and prevBW > 0 then view.shiftBadge:SetWidth(prevBW) end
		end
		W.Layout(960)

		-- Soft separator flag set on bound Watchlist rows
		W.Add({ kind = "item", itemID = 4304 })
		W.Refresh({ db = MerchantMasterDB, econInfo = { effectiveKey = "Normal-Horde" }, totalPortfolioValue = 100000 })
		local boundFrame = tbl.scrollBox._frames and tbl.scrollBox._frames[1]
		check(boundFrame and boundFrame._mmSoftSep == true,
			"LIST-059d: Watchlist bound rows set _mmSoftSep = true for CORE-076 soft separator unification")
		W.Clear()
	end
end

-- Cleanup
host.clearSyntheticSnapshots()
MerchantMasterDB.shoppingList = {}
hostContainer:Hide()
app.panel:Hide()

print(string.format("PASS: test_watchlist (%d assertions)", host.assertions()))
