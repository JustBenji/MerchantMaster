local S = ((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./")
local ns, frames, hostEnv = dofile(S .. "host_fixture.lua")
local app = ns.app
local db = MerchantMasterDB

local n = 0
local function check(ok, msg)
	n = n + 1
	if not ok then
		error("FAIL [" .. n .. "]: " .. tostring(msg), 2)
	end
end

local function reagentSig(list)
	local map = {}
	for _, rg in ipairs(list or {}) do
		local id, qty = tonumber(rg[1]), tonumber(rg[2])
		if id and qty then map[id] = (map[id] or 0) + qty end
	end
	local ks = {}
	for id in pairs(map) do ks[#ks + 1] = id end
	table.sort(ks)
	local parts = {}
	for i, id in ipairs(ks) do parts[i] = tostring(id) .. ":" .. tostring(map[id]) end
	return table.concat(parts, ",")
end

-- 1. Recipe reagent parity (ns.RECIPES vs MP.RECIPES) + EZ-Thro Dynamite regression
local mpBySpell = ns.MP and ns.MP.RECIPES_BY_SPELL or {}
local mismatched, missingCatalog, missingNames = 0, 0, 0
local ezThro1, ezThro2
for _, rec in ipairs(ns.RECIPES or {}) do
	if rec.spellID == 8339 then ezThro1 = rec end
	if rec.spellID == 23069 then ezThro2 = rec end
	local mpRec = rec.spellID and mpBySpell[rec.spellID]
	if mpRec and mpRec.r and rec.reagents and #rec.reagents > 0 then
		if reagentSig(rec.reagents) ~= reagentSig(mpRec.r) then
			mismatched = mismatched + 1
		end
	end
	for _, rg in ipairs(rec.reagents or {}) do
		local rid = rg[1]
		if not ns.ALL_CATALOG_IDS[rid] then missingCatalog = missingCatalog + 1 end
		if not ns.ITEM_NAMES_BY_ID[rid] then missingNames = missingNames + 1 end
	end
end
check(mismatched == 0, "Zero ns.RECIPES vs MP.RECIPES reagent mismatches (got " .. tostring(mismatched) .. ")")
check(missingCatalog == 0, "All recipe reagent IDs registered in ALL_CATALOG_IDS (missing=" .. tostring(missingCatalog) .. ")")
check(ezThro1 and reagentSig(ezThro1.reagents) == "2589:1,4364:3,260794:1",
	"EZ-Thro Dynamite requires Linen Cloth x1, Coarse Blasting Powder x3, EZ-Thro Wrap x1 (got " .. tostring(ezThro1 and reagentSig(ezThro1.reagents)) .. ")")
check(ezThro2 and reagentSig(ezThro2.reagents) == "4306:1,10505:1,260801:1",
	"EZ-Thro Dynamite II requires Silk Cloth x1, Solid Blasting Powder x1, EZ-Thro Fireproof Fuse x1")

-- Runtime live reagent sync self-healing
local savedEzRg = ezThro1.reagents
local changed = ns.SyncLiveRecipeReagents(8339, { { 4364, 2 }, { 2589, 1 }, { 260794, 1 } }, app.uiPriceBank)
check(changed == true, "SyncLiveRecipeReagents detects live server change")
check(reagentSig(ezThro1.reagents) == "2589:1,4364:2,260794:1", "SyncLiveRecipeReagents updates ns.RECIPES")
check(reagentSig(mpBySpell[8339].r) == "2589:1,4364:2,260794:1", "SyncLiveRecipeReagents updates MP.RECIPES_BY_SPELL")
-- Restore EZ-Thro Dynamite
ns.SyncLiveRecipeReagents(8339, savedEzRg, app.uiPriceBank)
db.liveRecipeReagents = nil

-- 2. Shopping List performance & price-cache preservation on Buy/Craft toggle
local econ = ns.CurrentEconomyInfo().effectiveKey
db.ahPrices = db.ahPrices or {}
db.ahPrices[econ] = db.ahPrices[econ] or {}
for id in pairs(ns.ALL_CATALOG_IDS) do
	db.ahPrices[econ][id] = { price = 1000 + (id % 50) * 100, listed = 50, at = time() }
end
db.craftOrderQueue = {
	{ idx = ezThro1.idx, spellID = ezThro1.spellID, outputItemID = ezThro1.outputItemID, prof = "engineering", qty = 10 },
}
app.panel:Show()
app.setTab("recipes")
app.refresh()
local bankBefore = app.getUIPriceBank()
local epochBefore = ns.priceCacheEpoch
bankBefore.mktPrice[4364] = 1234

-- Opening shopping list when already synced skips redundant BuildUnifiedShoppingList
local buildCalls = 0
local origBuild = ns.BuildUnifiedShoppingList
ns.BuildUnifiedShoppingList = function(...)
	buildCalls = buildCalls + 1
	return origBuild(...)
end
app.toggleShoppingWindow(true)
check(buildCalls == 0, "Opening already-synced shopping list skips redundant rebuild (calls=" .. tostring(buildCalls) .. ")")
ns.BuildUnifiedShoppingList = origBuild

-- Clicking Buy/Craft toggle preserves priceCacheEpoch and raw mktPrice cache
local box = app.ui.shopPanel.table.scrollBox
local items = box._dp and box._dp:GetCollection() or {}
local toggleBtn
for _, it in ipairs(items) do
	if it.canToggleCraft then
		local r = CreateFrame("Button", nil, box)
		box._view._initFn(r, it)
		toggleBtn = r.cells[8]
		break
	end
end
check(toggleBtn ~= nil, "Found toggleable Buy/Craft row for EZ-Thro Dynamite sub-reagent")
toggleBtn:GetScript("OnClick")(toggleBtn, "LeftButton")
check(ns.priceCacheEpoch == epochBefore, "Buy/Craft toggle does not wipe global priceCacheEpoch")
check(app.uiPriceBank == bankBefore and app.uiPriceBank.mktPrice[4364] == 1234,
	"Buy/Craft toggle preserves warm uiPriceBank raw prices")
app.toggleShoppingWindow(false)

-- 3. SuperList selected row & Quick View hover tooltip
local provider = app.superListProvider
local slBox = app.ui.superListView and app.ui.superListView.table and app.ui.superListView.table.scrollBox
local slPool = slBox and slBox._frames
if slBox and slBox._dp and slBox._dp:GetCollection() and #slBox._dp:GetCollection() > 0 then
	local firstRowData = slBox._dp:GetCollection()[1]
	local rowFrame = (slPool and slPool[1]) or CreateFrame("Button", nil, slBox)
	if not (slPool and slPool[1]) then slBox._view._initFn(rowFrame, firstRowData) end
	provider.OpenQuickLook(rowFrame.data or firstRowData, true, nil, { kind = "recipe", owner = rowFrame })
	local hud = provider.GetQuickLookFrame()
	check(hud and hud:IsShown(), "QuickLook opens for selected SuperList recipe")

	-- Hovering the selected SuperList row's name cell while QuickLook is open MUST show GameTooltip
	GameTooltip:Hide()
	local nameCell = rowFrame.cellGroup and rowFrame.cellGroup.cellsByKey and rowFrame.cellGroup.cellsByKey.name
	check(nameCell ~= nil, "SuperList row has name cell")
	nameCell:GetScript("OnEnter")(nameCell)
	check(GameTooltip:IsShown(), "Hovering selected SuperList item name shows tooltip while QuickLook is open")
	nameCell:GetScript("OnLeave")(nameCell)
	check(not GameTooltip:IsShown(), "Leaving SuperList item name hides tooltip")

	-- Hovering the QuickLook title itself ALSO shows GameTooltip
	check(hud.titleHover ~= nil, "QuickLook header has titleHover hit frame")
	hud.titleHover:GetScript("OnEnter")(hud.titleHover)
	check(GameTooltip:IsShown(), "Hovering QuickLook item title shows tooltip")
	hud.titleHover:GetScript("OnLeave")(hud.titleHover)
	check(not GameTooltip:IsShown(), "Leaving QuickLook item title hides tooltip")
	provider.CloseQuickLook()
end

-- 4. Bag/Bank/Mail ownership accuracy (no phantom bought leak, standalone native counts only)
db.includeMail = true
db.includeBank = true
db.includeAlts = false
app.char.bags = {}
app.char.mail = { ["Wool Cloth"] = 12 }
app.char.bank = { ["Wool Cloth"] = 20 }
app.char.bought = { ["Wool Cloth"] = 55 }
app.invalidateRecipeStats("ownership")
local ownedNative = (_G.MerchantMasterAPI and _G.MerchantMasterAPI.GetOwnedCounts and _G.MerchantMasterAPI.GetOwnedCounts()) or {}
check((ownedNative["Wool Cloth"] or 0) == 32,
	"Phantom char.bought=55 is excluded from ownedCounts (expected 12+20=32, got " .. tostring(ownedNative["Wool Cloth"]) .. ")")

-- Even if _G.TSM_API is present, standalone MerchantMaster ignores it and uses native counts
local prevTSM = _G.TSM_API
_G.TSM_API = {
	GetMailQuantity = function() return 0 end,
	GetBankQuantity = function() return 5 end,
}
app.invalidateRecipeStats("ownership")
local ownedIgnoreTSM = (_G.MerchantMasterAPI and _G.MerchantMasterAPI.GetOwnedCounts and _G.MerchantMasterAPI.GetOwnedCounts()) or {}
check((ownedIgnoreTSM["Wool Cloth"] or 0) == 32,
	"Standalone ownedCounts ignores _G.TSM_API (expected 12+20=32, got " .. tostring(ownedIgnoreTSM["Wool Cloth"]) .. ")")
_G.TSM_API = prevTSM

-- 5. Cycle 2 Core/MarketScan/UI regressions (H-CORE-12/16/19/21/22, H-WF-13..17/26, #553, H-LIST-15/16, UIUX-15/16/19/20/21)
do
	local nan = 0 / 0
	local inf = math.huge
	local secTbl = setmetatable({}, {
		__index = function() error("secret tbl index") end,
		__newindex = function() error("secret tbl newindex") end,
	})
	local secVal = {}
	local prevSecT, prevSecV = _G.issecrettable, _G.issecretvalue
	_G.issecrettable = function(v) return v == secTbl end
	_G.issecretvalue = function(v) return v == secVal end

	-- H-CORE-16: SlashCmdList.MERCHANTMASTER survives non-string & secret inputs
	local okSl1 = pcall(SlashCmdList.MERCHANTMASTER, 123)
	local okSl2 = pcall(SlashCmdList.MERCHANTMASTER, true)
	local okSl3 = pcall(SlashCmdList.MERCHANTMASTER, secVal)
	check(okSl1 and okSl2 and okSl3, "H-CORE-16: /mm slash handler survives non-string & secret inputs")

	-- H-CORE-21: Shopping List APIs reject secret tables & non-finite qty/delta/itemID
	local savedSL = db.shoppingList
	db.shoppingList = {}
	local okAddSec, rAddSec = pcall(app.addUnifiedShoppingItem, secTbl, true)
	check(okAddSec and rAddSec == false, "H-CORE-21: addUnifiedShoppingItem rejects secret table")
	local okAddInf = pcall(app.addUnifiedShoppingItem, { key = "item:2840", itemID = 2840, qty = inf, numMade = nan, demandList = { secTbl } }, true)
	check(okAddInf and #db.shoppingList == 1 and db.shoppingList[1].qty == 1 and db.shoppingList[1].numMade == 1,
		"H-CORE-21: addUnifiedShoppingItem sanitizes Inf qty, NaN numMade, and secret demandList entry")
	local okAdjSec, rAdjSec = pcall(app.adjustItemShoppingQty, secTbl, 1)
	check(okAdjSec and rAdjSec == 0, "H-CORE-21: adjustItemShoppingQty rejects secret table")
	app.adjustItemShoppingQty(2840, inf)
	check(app.getItemShoppingQty(2840) == 1, "H-CORE-21: adjustItemShoppingQty ignores Inf delta")
	app.adjustItemShoppingQty(inf, 1)
	check(#db.shoppingList == 1, "H-CORE-21: adjustItemShoppingQty rejects Inf itemID")
	db.shoppingList = savedSL

	-- H-CORE-22: forEachBagItem / resyncBags survive secret container item info
	local origGetInfo = C_Container and C_Container.GetContainerItemInfo
	local origGetSlots = C_Container and C_Container.GetContainerNumSlots
	if C_Container then
		C_Container.GetContainerNumSlots = function(b) return b == 0 and 1 or 0 end
		C_Container.GetContainerItemInfo = function() return secTbl end
		local okBags = pcall(app.resyncBags, false)
		check(okBags, "H-CORE-22: resyncBags skips secret container item info safely")
		C_Container.GetContainerItemInfo = origGetInfo
		C_Container.GetContainerNumSlots = origGetSlots
	end

	-- H-CORE-19: MultiSearchBuyer survives secret rows & non-finite qty/itemID
	local okMSB = pcall(app.multiSearchBuyer, "Test", { { itemID = nan, qty = inf, name = secVal }, secTbl })
	check(okMSB, "H-CORE-19: multiSearchBuyer survives secret & NaN/Inf entries")

	-- H-WF-13 & H-WF-15: OrderFlow.LoadFromShoppingRows rejects Inf qty, aligns rowUnit to addQ, and folds mixed-case nil-ID rows
	local of = ns.MarketScan and ns.MarketScan.OrderFlow
	if of and of.LoadFromShoppingRows then
		of.LoadFromShoppingRows({
			{ itemID = 10939, name = "Greater Magic Essence", qty = inf, unitPrice = 0, lineCost = 0 },
			{ itemID = 10940, name = "Strange Dust", qty = 0.2, unitPrice = 0, lineCost = 100 },
			{ name = "Custom Dust", qty = 2, ownedUsed = 1 },
			{ name = "custom dust", qty = 3, ownedUsed = 2 },
		}, "Cycle2Test")
		local st = of.GetState()
		local ahItems = st and st.stages and st.stages.ah and st.stages.ah.items or {}
		local colItems = st and st.stages and st.stages.collect and st.stages.collect.items or {}
		check(#ahItems == 2, "H-WF-13/15: Inf qty skipped and mixed-case nil-ID AH rows coalesced (got " .. tostring(#ahItems) .. ")")
		check(ahItems[1].unitPrice == 100 and ahItems[1].totalPrice == 100,
			"H-WF-13: fractional qty=0.2 with lineCost=100 computes unitPrice=100 (got " .. tostring(ahItems[1].unitPrice) .. ")")
		check(ahItems[2].needed == 5, "H-WF-15: mixed-case nil-ID AH quantities summed to 5 (got " .. tostring(ahItems[2].needed) .. ")")
		check(#colItems == 1 and colItems[1].needed == 3,
			"H-WF-15: mixed-case nil-ID Collect rows coalesced to 3 (got " .. tostring(#colItems) .. "/" .. tostring(colItems[1] and colItems[1].needed) .. ")")

		-- H-WF-17: RefreshCollectForCurrentChar refuses to wipe active pendingTake unless forced
		st.stages.collect.pendingTake = { mailIndex = 1, attachIndex = 1 }
		local refOk, refErr = of.RefreshCollectForCurrentChar()
		check(refOk == false and refErr == "take_in_flight" and st.stages.collect.pendingTake ~= nil,
			"H-WF-17: RefreshCollectForCurrentChar protects in-flight pendingTake")
		st.stages.collect.pendingTake = nil

		-- H-CORE-12 & H-WF-26: SelectSellListingPrice secret table & SetSellItemQty Inf on vendor channel
		of.AddBagItemToSell(10940, 2, { channel = "vendor" })
		local sl = st.stages.sell
		local okSelSec, rSelSec = pcall(of.SelectSellListingPrice, secTbl, false)
		check(okSelSec and rSelSec == false, "H-CORE-12: SelectSellListingPrice rejects secret table")
		of.SetSellItemQty(1, inf)
		check(sl.items[1].remaining == 1 and sl.items[1].postQty == 1,
			"H-WF-26: SetSellItemQty rejects math.huge on vendor channel (got " .. tostring(sl.items[1].postQty) .. ")")
	end

	-- UIUX-21: forgedTierBtn widened to 140
	check(app.ui.forgedTierBtn and app.ui.forgedTierBtn:GetWidth() == 140,
		"UIUX-21: forgedTierBtn widened to 140px (got " .. tostring(app.ui.forgedTierBtn and app.ui.forgedTierBtn:GetWidth()) .. ")")

	-- H-LIST-16: WRIT_COLS / CRATE_COLS / UNLOCK_COLS minWidth budgets fit default & narrow widths
	local function colMinSum(tbl)
		local s = 4
		for i, c in ipairs(tbl.columns) do
			s = s + (c.minWidth or c.width)
			if i > 1 then s = s + 5 end
		end
		return s
	end
	check(colMinSum(app.ui.writsTable) <= 1052, "H-LIST-16: writsTable minSum <= 1052 (got " .. tostring(colMinSum(app.ui.writsTable)) .. ")")
	check(colMinSum(app.ui.cratesTable) <= 756, "H-LIST-16: cratesTable minSum <= 756 (got " .. tostring(colMinSum(app.ui.cratesTable)) .. ")")
	check(colMinSum(app.ui.repTable) <= 756, "H-LIST-16: repTable minSum <= 756 (got " .. tostring(colMinSum(app.ui.repTable)) .. ")")

	_G.issecrettable = prevSecT
	_G.issecretvalue = prevSecV
end

-- Cycle 3 regressions: UIUX-46..49, #601 Theme adoption, #626 safeCastMs, #663 ClearDECache, H-CORE-25..27
;(function()
	local nan = 0 / 0
	local inf = math.huge
	local secTbl = setmetatable({}, {
		__index = function() error("secret tbl index") end,
		__newindex = function() error("secret tbl newindex") end,
	})
	local secVal = {}
	local prevSecT = _G.issecrettable
	local prevSecV = _G.issecretvalue
	_G.issecrettable = function(v) return v == secTbl end
	_G.issecretvalue = function(v) return v == secVal end

	-- #626: GetRecipeCastTimeMs rejects math.huge and secret values cleanly
	local origCSpell = _G.C_Spell
	local origGetSpellInfo = _G.GetSpellInfo
	_G.C_Spell = { GetSpellInfo = function() return { castTime = inf } end }
	_G.GetSpellInfo = function() return "Test", nil, nil, inf end
	local castInf = ns.GetRecipeCastTimeMs(999991)
	check(castInf ~= inf and (castInf == nil or castInf < inf), "#626: GetRecipeCastTimeMs rejects math.huge castTime")
	local okSecCast = pcall(ns.GetRecipeCastTimeMs, secVal, secTbl)
	check(okSecCast, "#626: GetRecipeCastTimeMs survives secret spellID and recipe table")
	_G.C_Spell = origCSpell
	_G.GetSpellInfo = origGetSpellInfo

	-- #663: GET_ITEM_INFO_RECEIVED calls ns.InvalidateDEItem(id) (or ns.ClearDECache fallback) even for non-catalog/non-pending items
	local origClearDE = ns.ClearDECache
	local origInvDE = ns.InvalidateDEItem
	local deClearCount = 0
	local deInvCount, deInvID = 0, nil
	ns.ClearDECache = function()
		deClearCount = deClearCount + 1
		if origClearDE then origClearDE() end
	end
	if type(origInvDE) == "function" then
		ns.InvalidateDEItem = function(itemID)
			deInvCount = deInvCount + 1
			deInvID = itemID
			return origInvDE(itemID)
		end
	end
	hostEnv.eventFrame._scripts.OnEvent(hostEnv.eventFrame, "GET_ITEM_INFO_RECEIVED", 987654, true)
	check(deInvCount >= 1 or deClearCount >= 1, "#663: GET_ITEM_INFO_RECEIVED(id, true) invokes ns.InvalidateDEItem or ns.ClearDECache()")
	if type(origInvDE) == "function" then
		check(deInvID == 987654, "#663: GET_ITEM_INFO_RECEIVED(id, true) forwards itemID to ns.InvalidateDEItem()")
	end
	local prevClear, prevInv = deClearCount, deInvCount
	hostEnv.eventFrame._scripts.OnEvent(hostEnv.eventFrame, "GET_ITEM_INFO_RECEIVED", 987654, false)
	check(deInvCount == prevInv and deClearCount == prevClear, "#663: GET_ITEM_INFO_RECEIVED(id, false) does not wipe DE cache")
	ns.ClearDECache = origClearDE
	ns.InvalidateDEItem = origInvDE

	-- UIUX-46: createSortableTable emptyFs toggles on empty vs populated rows
	local ct = app.ui.cratesTable
	check(ct and ct.emptyFs ~= nil, "UIUX-46: core tables expose emptyFs")
	ct.setRows({})
	check(ct.emptyFs:IsShown() == true, "UIUX-46: emptyFs shown when setRows({})")
	local crateRows = ns.BuildCrateRows({})
	check(crateRows and #crateRows > 0, "UIUX-46: BuildCrateRows produces sample rows")
	ct.setRows({ crateRows[1] })
	check(ct.emptyFs:IsShown() == false, "UIUX-46: emptyFs hidden when rows non-empty")

	-- UIUX-47: Outliers priceBar, repView filter bar, and calcView controls adapt cleanly to narrow widths
	if app.ui.outliersView and app.layoutOutliersPriceBar then
		app.ui.outliersView:SetWidth(900)
		app.layoutOutliersPriceBar()
		check(app.ui.outliersPriceBar:GetHeight() == 64, "UIUX-47: outliers priceBar wraps to 64px at 900px")
		app.ui.outliersView:SetWidth(1300)
		app.layoutOutliersPriceBar()
		check(app.ui.outliersPriceBar:GetHeight() == 42, "UIUX-47: outliers priceBar restores 42px at 1300px")
	end
	if app.ui.repView and app.layoutRepFilterBar then
		app.ui.repView:SetWidth(1000)
		app.layoutRepFilterBar()
		check(app.ui.repHintFs and app.ui.repHintFs._justifyH ~= "RIGHT", "UIUX-47: repHintFs wraps below rank buttons at 1000px")
		app.ui.repView:SetWidth(1240)
		app.layoutRepFilterBar()
	end
	if app.ui.calcView and app.layoutCalcControls then
		app.ui.calcView:SetWidth(940)
		app.layoutCalcControls()
		check(app.ui.calcCrateModeBtn:GetWidth() == 144 and app.ui.calcSimBtn:GetWidth() == 126 and app.ui.calcWritModeBtn:GetWidth() == 126,
			"UIUX-47: calc dropdowns compact at 940px")
		app.ui.calcView:SetWidth(800)
		app.layoutCalcControls()
		check(app.ui.calcBanner:GetHeight() == 86, "UIUX-47: calc banner wraps to 86px at 800px")
		app.ui.calcView:SetWidth(1100)
		app.layoutCalcControls()
		check(app.ui.calcBanner:GetHeight() == 58 and app.ui.calcCrateModeBtn:GetWidth() == 164, "UIUX-47: calc banner restores wide widths at 1100px")
	end

	-- UIUX-48 / CORE-006: sidebarOptionsHost uses GLOBAL_MOUSE_DOWN click-outside dismissal (no blocking catcher) & secret-safe ESCAPE dismissal
	local pop = app.ui.sidebarOptionsHost
	check(pop and pop._catcher == nil and pop.closeIcon ~= nil, "UIUX-48/CORE-006: sidebarOptionsHost has no blocking catcher and keeps closeIcon")
	pop:Show()
	check(pop:IsShown(), "UIUX-48/CORE-006: showing sidebarOptionsHost opens popover")
	local onKey = pop:GetScript("OnKeyDown")
	check(type(onKey) == "function", "UIUX-48/CORE-006: sidebarOptionsHost has OnKeyDown")
	local okSecKey = pcall(onKey, pop, secVal)
	check(okSecKey and pop:IsShown(), "UIUX-48/CORE-006: secret key does not crash or close popover")
	onKey(pop, "ESCAPE")
	check(not pop:IsShown(), "UIUX-48/CORE-006: ESCAPE closes sidebarOptionsHost")
	pop:Show()
	local onEv = pop:GetScript("OnEvent")
	check(type(onEv) == "function", "UIUX-48/CORE-006: sidebarOptionsHost has OnEvent for GLOBAL_MOUSE_DOWN")
	onEv(pop, "GLOBAL_MOUSE_DOWN")
	check(not pop:IsShown(), "UIUX-48/CORE-006: GLOBAL_MOUSE_DOWN outside closes sidebarOptionsHost")

	-- Extended dropdown click-outside guard: clicking rows extending outside FILTERS frame (e.g. Master Chef 5/5) must work
	local mcBtn = app.ui.superListMasterChefBtn
	check(mcBtn ~= nil, "FILTERS dropdown: superListMasterChefBtn exists")
	local origMCVal = MerchantMasterDB.superListMasterChef
	local origPopOver = pop.IsMouseOver
	local origAnchorOver = pop._anchorBtn and pop._anchorBtn.IsMouseOver or nil
	pop.IsMouseOver = function() return false end
	if pop._anchorBtn then pop._anchorBtn.IsMouseOver = function() return false end end
	if app.openSidebarPopover then app.openSidebarPopover("filters", nil) else pop:Show() end
	local mcClick = mcBtn:GetScript("OnClick")
	check(type(mcClick) == "function", "FILTERS dropdown: superListMasterChefBtn has OnClick")
	mcClick(mcBtn, "LeftButton")
	local dd = ns.Theme and ns.Theme.GetDropDownMenu and ns.Theme.GetDropDownMenu()
	check(dd and dd:IsShown() and dd.rows and dd.rows[7], "FILTERS dropdown: Master Chef menu opened with 7th row (5/5)")
	local row7 = dd.rows[7]
	local origDdOver = dd.IsMouseOver
	local origBgOver = dd._appleBg and dd._appleBg.IsMouseOver or nil
	local origRowOver = row7.IsMouseOver
	dd.IsMouseOver = function() return false end
	if dd._appleBg then dd._appleBg.IsMouseOver = function() return false end end
	row7.IsMouseOver = function() return true end
	onEv(pop, "GLOBAL_MOUSE_DOWN")
	check(pop:IsShown() and dd:IsShown(), "FILTERS dropdown: clicking extended row 5/5 (only row hovered) keeps popover and menu open")
	dd.IsMouseOver = function() return true end
	row7.IsMouseOver = function() return false end
	onEv(pop, "GLOBAL_MOUSE_DOWN")
	check(pop:IsShown() and dd:IsShown(), "FILTERS dropdown: clicking extended dropdown frame keeps popover and menu open")
	row7:GetScript("OnClick")(row7, "LeftButton")
	check(MerchantMasterDB.superListMasterChef == 5 and mcBtn:GetText() == "Master Chef: 5/5 (+50%)",
		"FILTERS dropdown: clicking 5/5 row updates DB and button text (got " .. tostring(MerchantMasterDB.superListMasterChef) .. " / " .. tostring(mcBtn:GetText()) .. ")")
	-- Clicking outside BOTH popover and dropdown still closes both cleanly
	mcClick(mcBtn, "LeftButton")
	check(dd:IsShown(), "FILTERS dropdown: re-opened menu for outside-click test")
	dd.IsMouseOver = function() return false end
	row7.IsMouseOver = function() return false end
	onEv(pop, "GLOBAL_MOUSE_DOWN")
	check(not pop:IsShown() and not dd:IsShown(), "FILTERS dropdown: GLOBAL_MOUSE_DOWN outside both popover and menu closes both")
	-- Restore mocks and DB
	pop.IsMouseOver = origPopOver
	if pop._anchorBtn then pop._anchorBtn.IsMouseOver = origAnchorOver end
	dd.IsMouseOver = origDdOver
	if dd._appleBg then dd._appleBg.IsMouseOver = origBgOver end
	row7.IsMouseOver = origRowOver
	MerchantMasterDB.superListMasterChef = origMCVal
	if app.syncSuperListLegacyControls then app.syncSuperListLegacyControls() end

	-- UIUX-49: outlierSelectedIcon cropped to 0.08..0.92
	local tc = app.ui.outlierSelectedIcon and app.ui.outlierSelectedIcon._texCoord
	if tc then
		check(math.abs(tc[1] - 0.08) < 0.001 and math.abs(tc[2] - 0.92) < 0.001, "UIUX-49: outlierSelectedIcon cropped to 0.08..0.92")
	end

	-- H-CORE-25: BuildWritRows / BuildRecipeRow / BuildForgedDeliveryRows sanitize secTbl opts & zero evalDepth leak
	ns.ResetEval()
	local okBW = pcall(ns.BuildWritRows, secTbl)
	check(okBW and ns._evalCache == nil, "H-CORE-25: BuildWritRows(secTbl) succeeds with zero evalDepth leak")
	ns.ResetEval()
	ns.BeginEval()
	pcall(ns.BuildWritRows, secTbl)
	ns.EndEval()
	check(ns._evalCache == nil, "H-CORE-25: nested BuildWritRows(secTbl) unwinds evalDepth cleanly")
	local sampleRec = ns.RECIPES and ns.RECIPES[1]
	if sampleRec then
		ns.ResetEval()
		local okBR = pcall(ns.BuildRecipeRow, sampleRec, secTbl, secTbl)
		check(okBR and ns._evalCache == nil, "H-CORE-25: BuildRecipeRow(rec, secTbl, secTbl) succeeds with zero evalDepth leak")
	end
	ns.ResetEval()
	local okBF = pcall(ns.BuildForgedDeliveryRows, secTbl)
	check(okBF and ns._evalCache == nil, "H-CORE-25: BuildForgedDeliveryRows(secTbl) succeeds with zero evalDepth leak")

	-- H-CORE-26: QueryLiveAH guards scalar, secret, and math.huge entries
	local origAHP = MerchantMasterDB.ahPrices
	MerchantMasterDB.ahPrices = {
		["Normal-Horde"] = {
			[2840] = 500,
			[2841] = secTbl,
			[2770] = { price = inf, at = time() },
			[2771] = { price = 1234, at = time() },
		},
	}
	local okQ1, pQ1 = pcall(ns.QueryLiveAH, 2840, "Normal-Horde")
	local okQ2, pQ2 = pcall(ns.QueryLiveAH, 2841, "Normal-Horde")
	local okQ3, pQ3 = pcall(ns.QueryLiveAH, 2770, "Normal-Horde")
	local okQ4, pQ4 = pcall(ns.QueryLiveAH, 2771, "Normal-Horde")
	check(okQ1 and pQ1 == nil and okQ2 and pQ2 == nil and okQ3 and pQ3 == nil and okQ4 and pQ4 == 1234,
		"H-CORE-26: QueryLiveAH rejects scalar/secret/Inf and returns valid finite prices")
	MerchantMasterDB.ahPrices = origAHP

	-- H-CORE-27: SortRows handles mixed types, NaN, Inf, and secret values without crashing
	local sortRows = {
		{ name = "A", val = nan, tie = 5 },
		{ name = "B", val = 20, tie = "str" },
		{ name = "C", val = 10, tie = 2 },
		{ name = "D", val = "bad", tie = secVal },
		{ name = "E", val = secVal, tie = inf },
		{ name = "F", val = 10, tie = 1 },
	}
	local okSort = pcall(ns.SortRows, sortRows, "val", true, "tie", { name = true })
	check(okSort and sortRows[1].name == "F" and sortRows[2].name == "C" and sortRows[3].name == "B",
		"H-CORE-27: SortRows orders finite numbers first with strict weak ordering and survives NaN/mixed/secret values")

	-- H-CORE-28: inTransitItemsForTarget survives scalar e.items / corrupt inTransitMail
	local origLedgerDB = _G.MerchantMasterLedgerDB
	local curCharKey = (app.charKey) or "Normal-Horde-TestRealm-Player"
	_G.MerchantMasterLedgerDB = {
		inTransitMail = {
			"scalar_entry",
			{ toChar = curCharKey, items = 42, expiresAt = time() + 600 },
			{ toChar = curCharKey, items = secTbl, expiresAt = time() + 600 },
			{ toChar = curCharKey, items = { [2447] = inf, [2449] = 3 }, expiresAt = time() + 600 },
		},
	}
	local okOwn, ownRes = pcall(MerchantMasterAPI.GetOwnedCountByID, 2447)
	check(okOwn and type(ownRes) == "number", "H-CORE-28: GetOwnedCountByID survives scalar/secret inTransitMail.items")
	_G.MerchantMasterLedgerDB = origLedgerDB

	-- H-LIST-22: scopeSeg/charScopeSeg removed and statusCapsule clamps cleanly at narrow toolbar widths
	if app.ui.toolbar and app.ui._updateStatusCapsuleWidth then
		local prevSkin = ns.Theme and ns.Theme.GetSkin and ns.Theme.GetSkin() or "standard"
		if ns.Theme and ns.Theme.SetSkin then ns.Theme.SetSkin("standard") end
		local prevTab = app.activeTab
		if app.setTab then app.setTab("crates") end
		check(app.ui.scopeSeg == nil and app.ui.charScopeSeg == nil,
			"H-LIST-22: top-left scopeSeg and charScopeSeg are removed cleanly")
		local prevTbW = app.ui.toolbar:GetWidth()
		app.ui.toolbar:SetWidth(724)
		local w724 = app.ui._updateStatusCapsuleWidth("Normal - Horde", "AH Ready")
		check(w724 <= (724 - 240), "H-LIST-22: statusCapsule fits within tbW=724 (got " .. tostring(w724) .. ")")
		app.ui.toolbar:SetWidth(450)
		local w450 = app.ui._updateStatusCapsuleWidth("Normal - Horde", "AH Ready")
		check(w450 <= (450 - 240),
			"H-LIST-22: narrow toolbar clamps statusCapsule cleanly (got " .. tostring(w450) .. ")")
		app.ui.toolbar:SetWidth(prevTbW > 200 and prevTbW or 920)
		app.ui._updateStatusCapsuleWidth("Normal - Horde", "AH Ready")
		if app.setTab and prevTab then app.setTab(prevTab) end
		if ns.Theme and ns.Theme.SetSkin and prevSkin then ns.Theme.SetSkin(prevSkin) end
	end

	-- UIUX-53: detached shopModal refreshes on Table Style change; MM host tabs retint in Light mode
	if app.ui.shopModal and ns.Theme and ns.Theme.SetTableStyle and app.refreshUnifiedShoppingDisplay then
		local prevStyle = ns.Theme.GetTableStyle()
		local nextStyle = (prevStyle == "t5_ruled") and "t3_strips" or "t5_ruled"
		local origRefreshShop = app.refreshUnifiedShoppingDisplay
		local shopRefreshes = 0
		app.refreshUnifiedShoppingDisplay = function(...)
			shopRefreshes = shopRefreshes + 1
			return origRefreshShop(...)
		end
		local panelWasShown = app.panel and app.panel:IsShown()
		if app.panel then app.panel:Hide() end
		app.ui.shopModal:Show()
		ns.Theme.SetTableStyle(nextStyle)
		check(shopRefreshes >= 1, "UIUX-53: Table Style change refreshes shown shopModal while panel hidden (got " .. tostring(shopRefreshes) .. ")")
		app.ui.shopModal:Hide()
		ns.Theme.SetTableStyle(prevStyle)
		app.refreshUnifiedShoppingDisplay = origRefreshShop
		if app.panel and panelWasShown then app.panel:Show() end
	end

	-- UIUX-53(b): Prof & AH MerchantMaster tabs retint their plate fill in Light mode & live on mode toggle
	if app.ensureProfessionsMMTab and app.ensureAuctionHouseMMTab and ns.Theme and ns.Theme.SetMode then
		local prevSkin = ns.Theme.GetSkin and ns.Theme.GetSkin() or "standard"
		local prevMode = ns.Theme.GetMode()
		local origPF = _G.ProfessionsFrame
		_G.ProfessionsFrame = hostEnv.makeWidget("Frame", "ProfessionsFrame", UIParent)
		if ns.Theme.SetSkin then ns.Theme.SetSkin("standard") end
		ns.Theme.SetMode("dark")
		local pTab = app.ensureProfessionsMMTab()
		local aTab = app.ensureAuctionHouseMMTab()
		local pLightR, aLightR = 0, 0
		if pTab and pTab.plate and pTab.plate.SetFill then
			local origPFill = pTab.plate.SetFill
			pTab.plate.SetFill = function(self, r, g, b, a) pLightR = r or 0; return origPFill(self, r, g, b, a) end
		end
		if aTab and aTab.plate and aTab.plate.SetFill then
			local origAFill = aTab.plate.SetFill
			aTab.plate.SetFill = function(self, r, g, b, a) aLightR = r or 0; return origAFill(self, r, g, b, a) end
		end
		ns.Theme.SetMode("light")
		check(pLightR > 0.85, "UIUX-53: Professions MM tab retints plate fill for Light mode (got r=" .. tostring(pLightR) .. ")")
		check(aLightR > 0.85, "UIUX-53: AuctionHouse MM tab retints plate fill for Light mode (got r=" .. tostring(aLightR) .. ")")
		ns.Theme.SetMode(prevMode)
		if ns.Theme.SetSkin then ns.Theme.SetSkin(prevSkin) end
		_G.ProfessionsFrame = origPF
	end

	-- H-CORE-29: RequestItemDataLoad bounds requestedItemIDs / ns.pendingItemLoads at <= 4096
	local origCItem = _G.C_Item
	_G.C_Item = { RequestLoadItemDataByID = function() end }
	local pendingRefBefore = ns.pendingItemLoads
	for id = 900001, 905500 do
		ns.RequestItemDataLoad(id)
	end
	local pendingCount = 0
	for _ in pairs(ns.pendingItemLoads) do pendingCount = pendingCount + 1 end
	check(ns.pendingItemLoads == pendingRefBefore and pendingCount <= 4096,
		"H-CORE-29: ns.pendingItemLoads preserves table ref and stays <= 4096 (got " .. tostring(pendingCount) .. ")")
	for k in pairs(ns.pendingItemLoads) do ns.pendingItemLoads[k] = nil end
	_G.C_Item = origCItem

	-- H-CORE-30: computeFallbackMarketPrice & computeLastKnownAHPrice reject Inf and secret tables
	local origAHP2 = MerchantMasterDB.ahPrices
	local origPS = MerchantMasterDB.priceSource
	MerchantMasterDB.priceSource = "live_ah"
	MerchantMasterDB.ahPrices = {
		["Normal-Horde"] = {
			[2840] = { absent = true, lastPrice = inf, at = time() },
			[2841] = secTbl,
			[2842] = { price = inf, lastPrice = inf, at = 0 },
			[2843] = { absent = true, lastPrice = 4321, at = time() },
		},
	}
	ns.InvalidatePriceCache()
	local okL1, pL1 = pcall(ns.GetLastKnownAHPrice, 2840)
	local okL2, pL2 = pcall(ns.GetLastKnownAHPrice, 2841)
	local okL3, pL3 = pcall(ns.GetLastKnownAHPrice, 2842)
	local okL4, pL4 = pcall(ns.GetLastKnownAHPrice, 2843)
	local okF1, pF1 = pcall(ns.GetFallbackMarketPrice, 2840)
	check(okL1 and pL1 == nil and okL2 and pL2 == nil and okL3 and pL3 == nil and okL4 and pL4 == 4321
		and okF1 and pF1 == nil,
		"H-CORE-30: GetLastKnownAHPrice & GetFallbackMarketPrice reject Inf/secret and preserve valid lastPrice")
	MerchantMasterDB.ahPrices = origAHP2
	MerchantMasterDB.priceSource = origPS
	ns.InvalidatePriceCache()

	-- H-CORE-31: ns.GetDB() / ns.CurrentEconomyInfo() survive scalar or secret _G.MerchantMasterDB
	local savedGlobalDB = _G.MerchantMasterDB
	_G.MerchantMasterDB = 42
	local okDB1, econ1 = pcall(ns.CurrentEconomyInfo)
	_G.MerchantMasterDB = secTbl
	local okDB2, econ2 = pcall(ns.CurrentEconomyInfo)
	_G.MerchantMasterDB = savedGlobalDB
	check(okDB1 and type(econ1) == "table" and okDB2 and type(econ2) == "table",
		"H-CORE-31: CurrentEconomyInfo survives scalar and secret _G.MerchantMasterDB")

	_G.issecrettable = prevSecT
	_G.issecretvalue = prevSecV
end)()

-- Cycle 5 regression coverage audit: H-CORE-15, H-WF-14, H-WF-16, H-LIST-13, H-LIST-15, UIUX-19, UIUX-49
;(function()
	local nan = 0 / 0
	local inf = math.huge

	-- H-CORE-15: ADDON_LOADED & PLAYER_LOGIN repair corrupted scalar SavedVariables & app.char sub-tables cleanly
	local savedAHP = MerchantMasterDB.ahPrices
	local savedSL = MerchantMasterDB.shoppingList
	MerchantMasterDB.ahPrices = 42
	MerchantMasterDB.shoppingList = "corrupt_scalar"
	local okLoaded = pcall(hostEnv.eventFrame._scripts.OnEvent, hostEnv.eventFrame, "ADDON_LOADED", "MerchantMaster")
	check(okLoaded and type(MerchantMasterDB.ahPrices) == "table" and type(MerchantMasterDB.shoppingList) == "table",
		"H-CORE-15: ADDON_LOADED repairs scalar MerchantMasterDB sub-tables cleanly")
	MerchantMasterDB.ahPrices = savedAHP
	MerchantMasterDB.shoppingList = savedSL
	local savedCharBags = app.char and app.char.bags
	if app.char then app.char.bags = 99 end
	local okLogin = pcall(hostEnv.eventFrame._scripts.OnEvent, hostEnv.eventFrame, "PLAYER_LOGIN")
	check(okLogin and app.char and type(app.char.bags) == "table",
		"H-CORE-15: PLAYER_LOGIN repairs scalar app.char sub-tables cleanly")
	if app.char and type(savedCharBags) == "table" then app.char.bags = savedCharBags end

	-- H-WF-14 & H-WF-16: OrderFlow.CraftActiveTask finite qty guard & CartBuyer.OpenInAH directBuy preservation
	local of = ns.MarketScan and ns.MarketScan.OrderFlow
	local cb = ns.MarketScan and ns.MarketScan.CartBuyer
	if of and of.CraftActiveTask then
		local st = of.GetState()
		local cr = st and st.stages and st.stages.craft
		if cr then
			local prevTasks, prevIdx = cr.tasks, cr.activeIndex
			local origOpen, origReady, origFind = of.GetOpenProfession, of.ComputeTaskReadiness, of.FindRecipeIndexInOpenWindow
			local origCraftFn = C_TradeSkillUI and C_TradeSkillUI.CraftRecipe
			local lastCraftQty = nil
			cr.tasks = { { key = "c5:t1", spellID = 2657, name = "Smelt Copper", profKey = "mining", remainingCrafts = 3, needed = 3, done = 0 } }
			cr.activeIndex = 1
			of.GetOpenProfession = function() return "mining", "modern" end
			of.ComputeTaskReadiness = function() return { canCraftNow = 3 } end
			of.FindRecipeIndexInOpenWindow = function() return { api = "modern", spellID = 2657 } end
			if C_TradeSkillUI then C_TradeSkillUI.CraftRecipe = function(_, q) lastCraftQty = q end end
			for _, badQ in ipairs({ 0, -3, nan, inf, "bad" }) do
				local okC, errC = of.CraftActiveTask(1, badQ)
				check(okC == false and errC == "invalid_qty",
					"H-WF-14: CraftActiveTask rejects invalid qty (" .. tostring(badQ) .. ")")
			end
			local okGood = of.CraftActiveTask(1, 2.6)
			check(okGood == true and lastCraftQty == 2,
				"H-WF-14: CraftActiveTask floors fractional qty 2.6 -> 2 (got " .. tostring(lastCraftQty) .. ")")
			if C_TradeSkillUI then C_TradeSkillUI.CraftRecipe = origCraftFn end
			of.GetOpenProfession, of.ComputeTaskReadiness, of.FindRecipeIndexInOpenWindow = origOpen, origReady, origFind
			cr.tasks, cr.activeIndex = prevTasks, prevIdx
		end
	end
	if of and cb and cb.OpenInAH then
		local st = of.GetState()
		local ah = st and st.stages and st.stages.ah
		if ah and ah.items and ah.items[1] then
			local prevDB = ah.directBuy
			local prevOpen = AuctionHouseFrame and AuctionHouseFrame:IsShown()
			if AuctionHouseFrame then AuctionHouseFrame:Show() end
			ah.directBuy = { state = "awaiting_confirm", index = 1, serial = 999 }
			cb.OpenInAH(1)
			check(ah.directBuy and ah.directBuy.state == "awaiting_confirm" and ah.directBuy.serial == 999,
				"H-WF-16: CartBuyer.OpenInAH(1) preserves active awaiting_confirm directBuy on same index")
			ah.directBuy = prevDB
			if AuctionHouseFrame and not prevOpen then AuctionHouseFrame:Hide() end
		end
	end

	-- H-LIST-13: scopeSeg/charScopeSeg removed and statusCapsule accounts for expanded Scan AH refresh button width
	if app.ui.toolbar and app.ui.statusCapsule and app.ui._updateStatusCapsuleWidth then
		local prevSkin = ns.Theme and ns.Theme.GetSkin and ns.Theme.GetSkin() or "standard"
		if ns.Theme and ns.Theme.SetSkin then ns.Theme.SetSkin("standard") end
		local prevTbW = app.ui.toolbar:GetWidth()
		local origGetRBW = app.ui.statusCapsule._getRefreshButtonWidth
		app.ui.toolbar:SetWidth(920)
		app.ui.statusCapsule._getRefreshButtonWidth = function() return 24 end
		local w24 = app.ui._updateStatusCapsuleWidth("Normal - Horde", "AH Ready")
		app.ui.statusCapsule._getRefreshButtonWidth = function() return 78 end
		local w78 = app.ui._updateStatusCapsuleWidth("Normal - Horde", "AH Ready")
		app.ui.statusCapsule._getRefreshButtonWidth = origGetRBW
		app.ui.toolbar:SetWidth(prevTbW > 200 and prevTbW or 920)
		if ns.Theme and ns.Theme.SetSkin then ns.Theme.SetSkin(prevSkin) end
		check(app.canFitToolbarCharScope == nil and app.ui.charScopeSeg == nil and w78 > w24,
			"H-LIST-13: removed charScopeSeg cleanly and statusCapsule widens for rbW=78 vs rbW=24")
	end

	-- H-LIST-15: UNLOCK_COLS money columns carry currencySection == "table_writs"
	local foundFavor, foundProfit = false, false
	for _, c in ipairs(app.ui.repTable and app.ui.repTable.columns or {}) do
		if c.key == "favorGoldCost" and c.money == true and c.currencySection == "table_writs" then foundFavor = true end
		if c.key == "craftProfit" and c.money == true and c.currencySection == "table_writs" then foundProfit = true end
	end
	check(foundFavor and foundProfit, "H-LIST-15: repTable favorGoldCost & craftProfit carry currencySection='table_writs'")

	-- UIUX-19: shopModal legendPill hides at narrow width (<1040px) and restores at wide width
	if app.ui.shopModal and app.ui.shopModal.layoutShopHeader and app.ui.shopModal.legendPill then
		local sm = app.ui.shopModal
		local prevW = sm:GetWidth()
		sm:SetWidth(980)
		sm.layoutShopHeader()
		local hiddenNar = not sm.legendPill:IsShown()
		sm:SetWidth(1120)
		sm.layoutShopHeader()
		local shownWide = sm.legendPill:IsShown()
		sm:SetWidth(prevW > 200 and prevW or 1100)
		sm.layoutShopHeader()
		check(hiddenNar and shownWide, "UIUX-19: shopModal legendPill auto-hides <1040px and restores >=1100px")
	end

	-- UIUX-49: removing the last shopping item passes themeText(EMPTY_SHOPPING_SUMMARY) in Light mode
	if app.addUnifiedShoppingItem and app.removeUnifiedShoppingItem and ns.Theme and ns.Theme.SetMode then
		local prevSkin = ns.Theme.GetSkin and ns.Theme.GetSkin() or "standard"
		local prevMode = ns.Theme.GetMode()
		local origSL = MerchantMasterDB.shoppingList
		MerchantMasterDB.shoppingList = {}
		if ns.Theme.SetSkin then ns.Theme.SetSkin("standard") end
		ns.Theme.SetMode("light")
		app.addUnifiedShoppingItem({ key = "uiux49:2840", itemID = 2840, name = "Copper Bar", qty = 1 }, true)
		app.removeUnifiedShoppingItem("uiux49:2840")
		local sumTxt = (app.ui.shopModal and app.ui.shopModal.hdrSubFs and app.ui.shopModal.hdrSubFs:GetText()) or ""
		check(sumTxt ~= "" and not sumTxt:find("|cffaaaaaa", 1, true),
			"UIUX-49: removing last shopping item translates EMPTY_SHOPPING_SUMMARY in Light mode")
		MerchantMasterDB.shoppingList = origSL
		ns.Theme.SetMode(prevMode)
		if ns.Theme.SetSkin then ns.Theme.SetSkin(prevSkin) end
	end

	-- H-CORE-32: app.getUIPriceBank() survives scalar _G.MerchantMasterDB = 42
	local savedDB32 = _G.MerchantMasterDB
	_G.MerchantMasterDB = 42
	local okBank32, bank32 = pcall(app.getUIPriceBank)
	_G.MerchantMasterDB = savedDB32
	check(okBank32 and type(bank32) == "table", "H-CORE-32: app.getUIPriceBank() survives scalar _G.MerchantMasterDB = 42")
end)()

print(string.format("PASS: bugfixes_20261120 (%d assertions, 0 failures)", n))
