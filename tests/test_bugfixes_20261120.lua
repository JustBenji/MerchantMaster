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

print(string.format("PASS: bugfixes_20261120 (%d assertions, 0 failures)", n))
