-- Disenchantment Crafter & Deep Analysis End-to-End Verification Suite (Pure Lua 5.1)
local testsDir = (debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./"

MerchantMasterDB = {
	superListColumns = { hidden = { wowheadURL = true }, order = { "name", "avgProfit" } },
}

local ns, frames, hostEnv = dofile(testsDir .. "host_fixture.lua")
local app = ns.app
local DC = ns.DisenchantCrafterModel
local Theme = ns.Theme

local n = 0
local function check(ok, msg)
	n = n + 1
	if not ok then
		error("DISENCHANT CRAFTER FAIL [" .. n .. "]: " .. tostring(msg), 2)
	end
end

local function approx(a, b, eps, msg)
	eps = eps or 1e-6
	check(type(a) == "number" and type(b) == "number" and math.abs(a - b) <= eps,
		string.format("%s (got %s, expected %s)", tostring(msg), tostring(a), tostring(b)))
end

check(type(DC) == "table" and type(DC.EvaluateRecipe) == "function"
	and type(DC.RepairItems) == "function" and type(DC.Start) == "function"
	and type(DC.FilterSort) == "function" and type(DC.OptimizePortfolio) == "function",
	"ns.DisenchantCrafterModel public API exported")

local origCItem = _G.C_Item
local origPriceSource = MerchantMasterDB.priceSource
local origApplyAHCut = MerchantMasterDB.applyAHCut
local econKey = ns.CurrentEconomyInfo().effectiveKey
local mockVendorSell = hostEnv.mockVendorSell

-- Pin deterministic live_ah pricing so local on-disk MerchantMaster_Snapshot.lua never overrides stubs
MerchantMasterDB.priceSource = "live_ah"
MerchantMasterDB.applyAHCut = true

local function setAHItem(itemID, minBuyout, marketVal, numListed, lots)
	MerchantMasterDB.ahPrices = MerchantMasterDB.ahPrices or {}
	MerchantMasterDB.ahPrices[econKey] = MerchantMasterDB.ahPrices[econKey] or { _scannedAt = time() }
	if minBuyout ~= nil then
		MerchantMasterDB.ahPrices[econKey][itemID] = { price = minBuyout, qty = numListed or 50, at = time() }
	else
		MerchantMasterDB.ahPrices[econKey][itemID] = nil
	end
	MerchantMasterDB.ahLots = MerchantMasterDB.ahLots or {}
	MerchantMasterDB.ahLots[econKey] = MerchantMasterDB.ahLots[econKey] or {}
	if lots ~= nil then
		MerchantMasterDB.ahLots[econKey][itemID] = { at = time(), lots = lots }
	else
		MerchantMasterDB.ahLots[econKey][itemID] = nil
	end
end

local function clearAHItem(itemID)
	setAHItem(itemID, nil, nil, nil, nil)
end

-- Synthetic IDs cleanly separated from real catalog items and test_de_and_pricing IDs
local OUT_ARMOR_GREEN = 997101 -- Uncommon ilvl 12 Armor: Strange Dust 80% (1.20) + Lesser Magic Essence 20% (0.30)
local OUT_WEAPON_ASTRAL = 997102 -- Uncommon ilvl 24 Weapon: Lesser Astral Essence 75% (1.10) + Strange Dust 15% (0.75) + Small Glimmering 10% (0.10)
local OUT_BOP_GREEN = 997103 -- BoP Uncommon ilvl 12 Armor (craftable -> DE eligible!)
local OUT_POLE_INELIG = 997104 -- Fishing Pole (ineligible for DE)
local OUT_SHIRT_INELIG = 997105 -- Shirt INVTYPE_BODY (ineligible for DE)
local OUT_UNCACHED = 997106 -- Uncached output item (not yet returned by GetItemInfo)

local REAG_BOLT = 997201
local REAG_DYE = 997202
local REAG_GEM = 997203

local stubItemInfo = {
	[OUT_ARMOR_GREEN]   = { "Synthetic Linen Robe", nil, 2, 12, 7, "Armor", "Cloth", 1, "INVTYPE_CHEST", 132641, 150, 4, 1 },
	[OUT_WEAPON_ASTRAL] = { "Synthetic Astral Edge", nil, 2, 24, 19, "Weapon", "Sword", 1, "INVTYPE_WEAPON", 135274, 250, 2, 7 },
	[OUT_BOP_GREEN]     = { "Synthetic Bound Jerkin", nil, 2, 12, 7, "Armor", "Leather", 1, "INVTYPE_CHEST", 132624, 140, 4, 2 },
	[OUT_POLE_INELIG]   = { "Synthetic Fishing Pole", nil, 2, 20, 15, "Weapon", "Fishing Poles", 1, "INVTYPE_2HWEAPON", 132931, 100, 2, 20 },
	[OUT_SHIRT_INELIG]  = { "Synthetic Linen Shirt", nil, 2, 20, 1, "Armor", "Cloth", 1, "INVTYPE_BODY", 132642, 25, 4, 1 },
	[38]                = { "Recruit's Shirt", nil, 2, 20, 15, "Armor", "Cloth", 1, "INVTYPE_CHEST", 132641, 1, 4, 1 }, -- TSM NonDisenchantable
	[10940]             = { "Strange Dust", nil, 1, 10, 0, "Trade Goods", "Enchanting", 20, "", 132858, 1, 7, 12 },
	[10938]             = { "Lesser Magic Essence", nil, 2, 10, 0, "Trade Goods", "Enchanting", 10, "", 132864, 1, 7, 12 },
	[10998]             = { "Lesser Astral Essence", nil, 2, 20, 0, "Trade Goods", "Enchanting", 10, "", 132865, 1, 7, 12 },
	[10978]             = { "Small Glimmering Shard", nil, 3, 20, 0, "Trade Goods", "Enchanting", 20, "", 132875, 1, 7, 12 },
	[REAG_BOLT]         = { "Synthetic Cloth Bolt", nil, 1, 10, 0, "Trade Goods", "Cloth", 20, "", 132889, 50, 7, 5 },
	[REAG_DYE]          = { "Synthetic Blue Dye", nil, 1, 10, 0, "Trade Goods", "Trade Goods", 20, "", 132456, 25, 7, 0 },
	[REAG_GEM]          = { "Synthetic Cut Gem", nil, 2, 20, 0, "Trade Goods", "Jewelcrafting", 20, "", 134101, 200, 7, 4 },
}

_G.C_Item = {
	GetItemInfo = function(arg)
		local id = type(arg) == "number" and arg or (type(arg) == "string" and tonumber(arg:match("item:(%d+)")))
		if id and stubItemInfo[id] then
			return unpack(stubItemInfo[id])
		end
		if id == OUT_UNCACHED then return nil end
		if origCItem and origCItem.GetItemInfo then return origCItem.GetItemInfo(arg) end
		return nil
	end,
	GetDetailedItemLevelInfo = origCItem and origCItem.GetDetailedItemLevelInfo or nil,
}

-- Seed deterministic market prices
setAHItem(10940, 1000, 1000, 200, { { price = 1000, qty = 200 } }) -- Strange Dust = 10s
setAHItem(10938, 2000, 2000, 100, { { price = 2000, qty = 100 } }) -- Lesser Magic Essence = 20s
setAHItem(10998, 5000, 5000, 100, { { price = 5000, qty = 100 } }) -- Lesser Astral Essence = 50s
setAHItem(10978, 8000, 8000, 100, { { price = 8000, qty = 100 } }) -- Small Glimmering Shard = 80s

-- Reagents: Bolt 500c (10 cheap @ 500c, 10 expensive @ 5000c); Dye vendor 50c; Gem 1200c
setAHItem(REAG_BOLT, 500, 500, 20, { { price = 500, qty = 10 }, { price = 5000, qty = 10 } })
setAHItem(REAG_GEM, 1200, 1200, 30, { { price = 1200, qty = 30 } })
ns.VENDOR_REAGENTS[REAG_DYE] = 50
mockVendorSell[OUT_ARMOR_GREEN] = 150
mockVendorSell[OUT_WEAPON_ASTRAL] = 250
mockVendorSell[OUT_BOP_GREEN] = 140
ns.InvalidatePriceCache()

---------------------------------------------------------------------------------------------------
-- 1. DisenchantCrafterModel Core Math, Eligibility, Buy Moat, Portfolio Planner, Repair & FilterSort
---------------------------------------------------------------------------------------------------
local recArmor = {
	spellID = 997501,
	outputItemID = OUT_ARMOR_GREEN,
	name = "Synthetic Linen Robe",
	prof = "tailoring",
	skill = 55,
	numMade = 1,
	reagents = { { REAG_BOLT, 2 }, { REAG_DYE, 2 } }, -- cost = 2*500 + 2*50 = 1100c
}
local recAstral = {
	spellID = 997502,
	outputItemID = OUT_WEAPON_ASTRAL,
	name = "Synthetic Astral Edge",
	prof = "blacksmithing",
	skill = 135,
	numMade = 1,
	reagents = { { REAG_GEM, 2 } }, -- cost = 2*1200 = 2400c
}
local recBoP = {
	spellID = 997503,
	outputItemID = OUT_BOP_GREEN,
	name = "Synthetic Bound Jerkin",
	prof = "leatherworking",
	skill = 60,
	numMade = 1,
	bop = true,
	reagents = { { REAG_BOLT, 1 }, { REAG_DYE, 2 } }, -- cost = 500 + 100 = 600c
}
local recBlacklist = {
	spellID = 997504,
	outputItemID = 38,
	name = "Recruit's Shirt",
	prof = "tailoring",
	skill = 10,
	numMade = 1,
	reagents = { { REAG_BOLT, 1 } },
}
local recPole = {
	spellID = 997505,
	outputItemID = OUT_POLE_INELIG,
	name = "Synthetic Fishing Pole",
	prof = "engineering",
	skill = 80,
	numMade = 1,
	reagents = { { REAG_BOLT, 1 } },
}
local recShirt = {
	spellID = 997506,
	outputItemID = OUT_SHIRT_INELIG,
	name = "Synthetic Linen Shirt",
	prof = "tailoring",
	skill = 20,
	numMade = 1,
	reagents = { { REAG_BOLT, 1 } },
}
local recEnchant = {
	spellID = 997507,
	outputItemID = OUT_ARMOR_GREEN,
	isEnchant = true,
	name = "Enchant Chest",
	prof = "enchanting",
	skill = 50,
	numMade = 1,
	reagents = { { REAG_BOLT, 1 } },
}
local recUncached = {
	spellID = 997508,
	outputItemID = OUT_UNCACHED,
	name = "Uncached Item",
	prof = "tailoring",
	skill = 70,
	numMade = 1,
	reagents = { { REAG_BOLT, 1 } },
}

local legacyBase = DC.ResolveLegacy({ barteringMode = 0, honoredDiscount = false })
local ctxCutOn = { economy = econKey, applyAHCut = true, subCraftMode = "buy" }
local ctxCutOff = { economy = econKey, applyAHCut = false, subCraftMode = "buy" }

-- Uncommon Armor ilvl 12:
-- Gross DE EV = 1.2 * 1000 + 0.3 * 2000 = 1200 + 600 = 1800c
-- Net DE EV (95%) = 1710c; minGross = 1*1000 = 1000 (net 950c); maxGross = 2*2000 = 4000 (net 3800c)
local rowA = DC.EvaluateRecipe(recArmor, ctxCutOn, legacyBase, {})
check(rowA ~= nil, "Uncommon armor craft evaluates profitably")
check(rowA.craftCost == 1100, "Armor craftCost == 1100, got " .. tostring(rowA.craftCost))
check(rowA.avgDE == 1710, "Armor avgDE (95% cut) == 1710, got " .. tostring(rowA.avgDE))
check(rowA.minDE == 950 and rowA.maxDE == 3800,
	string.format("Armor minDE/maxDE expected 950/3800, got %s/%s", tostring(rowA.minDE), tostring(rowA.maxDE)))
check(rowA.avgProfit == 610, "Armor avgProfit == 610, got " .. tostring(rowA.avgProfit))
check(rowA.minProfit == -150 and rowA.maxProfit == 2700,
	string.format("Armor minProfit/maxProfit expected -150/2700, got %s/%s", tostring(rowA.minProfit), tostring(rowA.maxProfit)))
approx(rowA.marginPct, (610 / 1100) * 100, 0.01, "Armor marginPct ~= 55.45%")
check(type(rowA.deSummary) == "string" and rowA.deSummary:find("80%% Strange Dust", 1, false) ~= nil,
	"deSummary identifies 80% Strange Dust, got " .. tostring(rowA.deSummary))
check(type(rowA.deOutcomes) == "table" and #rowA.deOutcomes == 2 and type(rowA.deBreakdown) == "table",
	"Row carries full deOutcomes & deBreakdown")

-- applyAHCut = false raises avgDE to 1800 and avgProfit to 700
local rowANoCut = DC.EvaluateRecipe(recArmor, ctxCutOff, legacyBase, {})
check(rowANoCut and rowANoCut.avgDE == 1800 and rowANoCut.avgProfit == 700,
	"applyAHCut=false computes gross DE EV (1800) and profit (700)")

-- Arcane Salvager (+20% bonus loot) computation & context toggle
check(rowA.avgDEAS == 2052 and rowA.arcaneSalvager == false,
	"Armor row exposes avgDEAS=2052 (1710*1.20) when Arcane Salvager inactive, got " .. tostring(rowA.avgDEAS))
local ctxASOn = { economy = econKey, applyAHCut = true, arcaneSalvager = true, subCraftMode = "buy" }
local rowAAS = DC.EvaluateRecipe(recArmor, ctxASOn, legacyBase, {})
check(rowAAS and rowAAS.arcaneSalvager == true and rowAAS.avgDE == 2052 and rowAAS.avgProfit == 952,
	"arcaneSalvager=true computes avgDE=2052 and avgProfit=952 (2052 - 1100)")
check(rowAAS.minDE == rowA.minDE and rowAAS.maxDE == rowA.maxDE,
	string.format("arcaneSalvager=true keeps minDE/maxDE invariant (%s/%s vs %s/%s)",
		tostring(rowAAS.minDE), tostring(rowAAS.maxDE), tostring(rowA.minDE), tostring(rowA.maxDE)))

-- Epic ilvl 61 Armor craft (fixed 1x Nexus Crystal): min/max/avg stay fixed at 95000 both with and without AS
do
	stubItemInfo[997108] = { "Synthetic Epic Legs", nil, 4, 61, 56, "Armor", "Leather", 1, "INVTYPE_LEGS", 132624, 1000, 4, 2 }
	setAHItem(20725, 100000, 100000, 20, { { price = 100000, qty = 20 } })
	ns.InvalidatePriceCache()
	local recEpicFixed = {
		spellID = 997510,
		outputItemID = 997108,
		name = "Synthetic Epic Legs",
		prof = "leatherworking",
		skill = 300,
		numMade = 1,
		reagents = { { REAG_BOLT, 1 } },
	}
	local rowEpOff = DC.EvaluateRecipe(recEpicFixed, ctxCutOn, legacyBase, {})
	local rowEpOn = DC.EvaluateRecipe(recEpicFixed, ctxASOn, legacyBase, {})
	check(rowEpOff ~= nil and rowEpOff.minDE == 95000 and rowEpOff.maxDE == 95000 and rowEpOff.avgDE == 95000,
		string.format("Epic ilvl 61 craft base minDE/maxDE/avgDE expected 95000/95000/95000, got %s/%s/%s",
			tostring(rowEpOff and rowEpOff.minDE), tostring(rowEpOff and rowEpOff.maxDE),
			tostring(rowEpOff and rowEpOff.avgDE)))
	check(rowEpOn ~= nil and rowEpOn.minDE == 95000 and rowEpOn.maxDE == 95000 and rowEpOn.avgDE == 95000,
		string.format("Epic ilvl 61 craft AS keeps fixed 1x minDE/maxDE/avgDE at 95000, got %s/%s/%s",
			tostring(rowEpOn and rowEpOn.minDE), tostring(rowEpOn and rowEpOn.maxDE),
			tostring(rowEpOn and rowEpOn.avgDE)))
	stubItemInfo[997108] = nil
	clearAHItem(20725)
	ns.InvalidatePriceCache()
end

-- Epic ranged craft (ilvl 52 Armor -> 2-4x Small Brilliant Shard 14343): min/max stay invariant while avg shifts with AS
do
	stubItemInfo[997109] = { "Synthetic Epic Bracers", nil, 4, 52, 47, "Armor", "Leather", 1, "INVTYPE_WRIST", 132624, 600, 4, 2 }
	setAHItem(14343, 20000, 20000, 20, { { price = 20000, qty = 20 } })
	ns.InvalidatePriceCache()
	local recEpicRanged = {
		spellID = 997511,
		outputItemID = 997109,
		name = "Synthetic Epic Bracers",
		prof = "leatherworking",
		skill = 285,
		numMade = 1,
		reagents = { { REAG_BOLT, 1 } },
	}
	local rowEpROff = DC.EvaluateRecipe(recEpicRanged, ctxCutOn, legacyBase, {})
	local rowEpROn = DC.EvaluateRecipe(recEpicRanged, ctxASOn, legacyBase, {})
	check(rowEpROff ~= nil and rowEpROff.minDE == 38000 and rowEpROff.maxDE == 76000 and rowEpROff.avgDE == 57000,
		string.format("Epic ranged ilvl 52 craft base minDE/maxDE/avgDE expected 38000/76000/57000, got %s/%s/%s",
			tostring(rowEpROff and rowEpROff.minDE), tostring(rowEpROff and rowEpROff.maxDE),
			tostring(rowEpROff and rowEpROff.avgDE)))
	check(rowEpROn ~= nil and rowEpROn.minDE == 38000 and rowEpROn.maxDE == 76000 and rowEpROn.avgDE == 68400
		and rowEpROff.avgDE < rowEpROn.avgDE and rowEpROn.avgDE <= rowEpROn.maxDE,
		string.format("Epic ranged ilvl 52 craft AS keeps minDE/maxDE (%s/%s) while shifting avgDE (%s -> %s)",
			tostring(rowEpROn and rowEpROn.minDE), tostring(rowEpROn and rowEpROn.maxDE),
			tostring(rowEpROff and rowEpROff.avgDE), tostring(rowEpROn and rowEpROn.avgDE)))
	stubItemInfo[997109] = nil
	clearAHItem(14343)
	ns.InvalidatePriceCache()
end

-- Weapon ilvl 24 Astral Essence fix:
-- Gross = 1.10*5000 + 0.75*1000 + 0.10*8000 = 5500 + 750 + 800 = 7050 -> net 95% = 6698
local rowW = DC.EvaluateRecipe(recAstral, ctxCutOn, legacyBase, {})
check(rowW ~= nil and rowW.avgDE == 6698 and rowW.deSummary:find("Lesser Astral Essence", 1, true) ~= nil,
	"Weapon ilvl 24 evaluates using Lesser Astral Essence (6698 net, got " .. tostring(rowW and rowW.avgDE) .. ")")

-- BoP crafted gear IS eligible for Disenchantment Crafter!
local rowBoP = DC.EvaluateRecipe(recBoP, ctxCutOn, legacyBase, {})
check(rowBoP ~= nil and rowBoP.isBoP == true and rowBoP.avgDE == 1710 and rowBoP.avgProfit == 1110,
	"BoP crafted gear is included and marked isBoP=true (profit 1110)")

-- Exclusions & Uncached handling
check(DC.EvaluateRecipe(recBlacklist, ctxCutOn, legacyBase, {}) == nil, "NonDisenchantable item 38 excluded")
check(DC.EvaluateRecipe(recPole, ctxCutOn, legacyBase, {}) == nil, "Fishing pole excluded")
check(DC.EvaluateRecipe(recShirt, ctxCutOn, legacyBase, {}) == nil, "Shirt INVTYPE_BODY excluded")
check(DC.EvaluateRecipe(recEnchant, ctxCutOn, legacyBase, {}) == nil, "isEnchant spell excluded")
local uncScratch = {}
local uncRow, uncErr = DC.EvaluateRecipe(recUncached, ctxCutOn, legacyBase, uncScratch)
check(uncRow == nil and uncErr == "uncached" and uncScratch.uncachedIDs and uncScratch.uncachedIDs[OUT_UNCACHED] == true,
	"Uncached item returns 'uncached' and records uncachedIDs")

-- Buy Moat & Portfolio Planner:
-- recArmor uses 2 Bolts/craft; cheap AH lot has 10 Bolts @ 500c -> 5 profitable crafts (at next lot 5000c, cost=10100 > 1710)
check(rowA.profitableCrafts == 5 and rowA.totalProfitCap == 5 * 610,
	string.format("Armor Buy Moat supports 5 crafts / 3050c profit cap (got %s / %s)",
		tostring(rowA.profitableCrafts), tostring(rowA.totalProfitCap)))
check(rowA.reagentBuyCaps and rowA.reagentBuyCaps[REAG_BOLT] and rowA.reagentBuyCaps[REAG_BOLT].maxBuyUnit == 500,
	"reagentBuyCaps records 500c maxBuyUnit for REAG_BOLT")

-- Shared bottleneck optimization across recArmor (305c/bolt -> 2*500+100 vs 1710 => 610/craft = 305c/bolt) and recBoP (1*500+100 vs 1710 => 1110/craft = 1110c/bolt)
local plan = DC.OptimizePortfolio({ rowA, rowBoP }, { topN = 10, budgetCopper = 0, maxCrafts = 0 })
check(type(plan) == "table" and type(plan.entries) == "table" and #plan.entries == 1,
	"Shared-bolt Portfolio Planner allocates cheap bolts to higher profit/bolt recBoP (" .. tostring(plan and #plan.entries) .. ")")
check(plan.entries[1].row == rowBoP and plan.entries[1].crafts == 10 and plan.totalCrafts == 10 and plan.recipeCount == 1
	and plan.totalProfit == 10 * 1110 and plan.byKey[rowA.key] == nil,
	"recBoP receives all 10 cheap-bolt crafts while recArmor gets 0 in shared allocation")

-- FilterSort tests
local sortedDesc = DC.FilterSort({ rowA, rowW, rowBoP }, {}, { key = "avgProfit", ascending = false })
check(#sortedDesc == 3 and sortedDesc[1] == rowW and sortedDesc[2] == rowBoP and sortedDesc[3] == rowA,
	"FilterSort sorts descending by avgProfit (Astral > BoP > Armor)")
local searchFiltered = DC.FilterSort({ rowA, rowW, rowBoP }, { search = "astral essence" }, { key = "avgProfit", ascending = false })
check(#searchFiltered == 1 and searchFiltered[1] == rowW,
	"FilterSort search matches DE outcome material name ('astral essence')")

-- RepairItems refreshes both reagent price changes and DE material price changes!
do
	local origGetCatalog = ns.RecipeStats.GetCatalog
	ns.RecipeStats.GetCatalog = function()
		return { { recipe = recArmor, key = "rA" }, { recipe = recAstral, key = "rW" } }
	end
	local rowsRep = { DC.EvaluateRecipe(recArmor, ctxCutOn, legacyBase, {}), DC.EvaluateRecipe(recAstral, ctxCutOn, legacyBase, {}) }
	local repairScratch = {}
	-- Bump Strange Dust price 1000c -> 2000c (recArmor avgDE increases from 1710 to 2850!)
	setAHItem(10940, 2000, 2000, 200, { { price = 2000, qty = 200 } })
	ns.InvalidatePriceCache()
	local nRepaired = DC.RepairItems(rowsRep, ctxCutOn, legacyBase, repairScratch, { [10940] = true })
	check(nRepaired == 2, "RepairItems refreshes both recipes affected by DE mat 10940 (got " .. tostring(nRepaired) .. ")")
	local foundArmor
	for _, rr in ipairs(rowsRep) do
		if rr.spellID == recArmor.spellID then foundArmor = rr; break end
	end
	check(foundArmor and foundArmor.avgDE == 2850 and foundArmor.avgProfit == 1750,
		"RepairItems updated recArmor avgDE to 2850 / avgProfit to 1750 (got " .. tostring(foundArmor and foundArmor.avgDE) .. ")")
	-- Revert Strange Dust to 1000c
	setAHItem(10940, 1000, 1000, 200, { { price = 1000, qty = 200 } })
	ns.InvalidatePriceCache()
	ns.RecipeStats.GetCatalog = origGetCatalog
end

---------------------------------------------------------------------------------------------------
-- 2. DisenchantCrafter UI View, Sidebar Controls, Columns, Slash Commands & Shopping Cart Queue
---------------------------------------------------------------------------------------------------
do
	local dcProv = app.disenchantCrafterProvider
	check(dcProv ~= nil and ns.DisenchantCrafter == dcProv, "disenchantCrafterProvider registered cleanly")

	app.panel:Show()
	local dcBtn = app.ui.navBtns and app.ui.navBtns.disenchant_crafter
	check(dcBtn ~= nil and dcBtn.labelFs:GetText() == "Disenchantment Crafter",
		"Sidebar nav button 'disenchant_crafter' labeled 'Disenchantment Crafter'")
	dcBtn:Click("LeftButton")
	check(app.activeTab == "disenchant_crafter" and app.ui.disenchantCrafterView and app.ui.disenchantCrafterView:IsShown(),
		"Clicking sidebar button switches activeTab to 'disenchant_crafter' and shows view")

	local view = app.ui.disenchantCrafterView
	check(view.masterChefBtn == nil, "Disenchantment Crafter Row 2 omits Master Chef control")
	check(view.arcaneSalvagerBtn ~= nil and view.barteringBtn ~= nil and view.honoredBtn ~= nil and view.moatFilterBtn ~= nil,
		"Disenchantment Crafter exposes Arcane Salvager, Bartering, Honored, and Buy Moat controls")

	-- Clicking Arcane Salvager pill toggles DB filter on/off cleanly
	MerchantMasterDB.disenchantCrafterArcaneSalvager = false
	view.arcaneSalvagerBtn:Click("LeftButton")
	check(MerchantMasterDB.disenchantCrafterArcaneSalvager == true,
		"Clicking arcaneSalvagerBtn enables disenchantCrafterArcaneSalvager")
	view.arcaneSalvagerBtn:Click("RightButton")
	check(MerchantMasterDB.disenchantCrafterArcaneSalvager == false,
		"Right-clicking arcaneSalvagerBtn resets disenchantCrafterArcaneSalvager to false")

	local tbl = app.ui.disenchantCrafterTable
	check(tbl and type(tbl.columns) == "table", "Disenchantment Crafter table initialized")
	local colKeys = {}
	for _, col in ipairs(tbl.columns) do colKeys[col.key] = col.label end
	for _, exp in ipairs({
		{ "deSummary", "Primary DE" },
		{ "minDE", "Min DE" },
		{ "avgDE", "Avg DE" },
		{ "avgDEAS", "Avg DE (AS)" },
		{ "maxDE", "Max DE" },
		{ "avgProfit", "Avg Profit" },
		{ "marginPct", "Margin" },
		{ "moatScore", "Buy Depth" },
		{ "profitableCrafts", "Max Crafts" },
		{ "buyCeiling", "Buy Up To" },
		{ "totalProfitCap", "Profit Cap" },
	}) do
		check(colKeys[exp[1]] == exp[2],
			string.format("Column %s labeled '%s', got '%s'", exp[1], exp[2], tostring(colKeys[exp[1]])))
	end

	-- Slash commands route to disenchant_crafter
	app.setTab("dashboard")
	SlashCmdList.MERCHANTMASTER("dc")
	check(app.activeTab == "disenchant_crafter" and view:IsShown(), "/mm dc opens disenchant_crafter")
	app.setTab("dashboard")
	SlashCmdList.MERCHANTMASTER("decraft")
	check(app.activeTab == "disenchant_crafter" and view:IsShown(), "/mm decraft opens disenchant_crafter")

	-- Queue Disenchantment Crafter plan into Shopping Cart (including BoP recipe!)
	MerchantMasterDB.craftOrderQueue = {}
	local qRecs, qCrafts = app.queueDisenchantCrafterPlan({
		{ row = rowBoP, crafts = 4, reagentBuyCaps = rowBoP.reagentBuyCaps },
	}, { replace = true, silent = true })
	check(qRecs == 1 and qCrafts == 4, "queueDisenchantCrafterPlan queued 1 recipe / 4 crafts")
	check(app.getRecipeShoppingQty(rowBoP) == 4 and app.hasUnifiedShoppingItems() == true,
		"Queued BoP DE craft reflects qty 4 in unified shopping basket")
	app.clearCraftingOrderQueue()
	check(app.getRecipeShoppingQty(rowBoP) == 0, "clearCraftingOrderQueue clears queued DE crafts cleanly")

	-- Theme & Warcraft skin switching on Disenchantment Crafter
	local prevSkin = Theme.GetSkin()
	Theme.SetSkin("standard", true)
	Theme.SetMode("light")
	app.refresh()
	check(Theme.GetMode() == "light" and view:IsShown(), "Light mode renders Disenchantment Crafter cleanly")
	Theme.SetMode("dark")
	app.refresh()
	check(Theme.GetMode() == "dark" and view:IsShown(), "Dark mode renders Disenchantment Crafter cleanly")
	if _G.MerchantMasterAPI and _G.MerchantMasterAPI.SetSkin then
		_G.MerchantMasterAPI.SetSkin("goblin")
		app.refresh()
		check(Theme.GetSkin() == "goblin" and view:IsShown(), "Goblin Warcraft skin renders Disenchantment Crafter cleanly")
		_G.MerchantMasterAPI.SetSkin(prevSkin)
	else
		Theme.SetSkin(prevSkin, true)
	end
end

---------------------------------------------------------------------------------------------------
-- 3. Deep Analysis Disenchanting Card, 3-Way Exit Comparison & Click-to-Inspect Material Drilldown
---------------------------------------------------------------------------------------------------
do
	local DA = ns.DeepAnalysis
	check(type(DA) == "table", "ns.DeepAnalysis table exported")

	app.setTab("disenchant_crafter")
	check(app.openDeepAnalysis({ kind = "recipe", recipe = recArmor, row = rowA }) == true,
		"openDeepAnalysis opens crafted armor recipe cleanly")
	check(DA.deCard ~= nil, "ns.DeepAnalysis.deCard constructed on first render")
	local st = DA.GetState()
	check(st.deShown == true and st.deOutcomeCount == 2,
		string.format("DeepAnalysis shows deCard with 2 outcomes (shown=%s, count=%s)",
			tostring(st.deShown), tostring(st.deOutcomeCount)))

	local deStats = {}
	for _, sr in ipairs(DA.deCard.statRows or {}) do
		if sr and sr:IsShown() and sr._label then
			deStats[sr._label] = sr._fullVal or (sr.valFs and sr.valFs:GetText()) or ""
		end
	end
	local exitTxt = deStats["Best Exit"] or ""
	check(deStats["Craft Cost"] ~= nil and deStats["DE Expected Value"] ~= nil and deStats["Arcane Salvager"] ~= nil
		and (deStats["Arcane Salvager"] or ""):find("+20%", 1, true) ~= nil,
		"DeepAnalysis deCard statRows include Craft Cost, DE Expected Value, and Arcane Salvager +20%: " .. tostring(deStats["Arcane Salvager"]))
	check(exitTxt ~= "" and exitTxt:find("DE", 1, true) ~= nil and exitTxt:find("Vendor", 1, true) ~= nil,
		"DeepAnalysis deCard Best Exit shows exit comparison (DE vs Vendor): " .. exitTxt)

	-- Find clickable material outcome row on deCard and drill into Deep Analysis for that material
	local matBtn
	for _, ch in ipairs(frames) do
		if ch._parent == DA.deCard and ch.IsShown and ch:IsShown() and ch.clickable and ch.itemID == 10940 then
			matBtn = ch
			break
		end
	end
	check(matBtn ~= nil, "deCard exposes clickable outcome row for Strange Dust (10940)")
	matBtn:Click("LeftButton")
	local stMat = DA.GetState()
	check(stMat.target and stMat.target.kind == "item" and stMat.target.itemID == 10940 and stMat.stackDepth == 1,
		"Clicking DE material outcome drills into Deep Analysis for item 10940 (stackDepth=1)")
	check(stMat.deShown == false and stMat.deOutcomeCount == 0,
		"Strange Dust (non-DE trade good) hides deCard cleanly with 0 outcomes")

	-- Back navigation pops stack cleanly and restores recipe deCard
	check(app.returnFromDeepAnalysis() == true, "returnFromDeepAnalysis pops back to armor recipe")
	local stBack = DA.GetState()
	check(stBack.deShown == true and stBack.deOutcomeCount == 2 and stBack.stackDepth == 0,
		"Back button restores armor recipe deCard cleanly (stackDepth=0)")

	-- Ineligible Fishing Pole hides deCard cleanly
	check(app.openDeepAnalysis({ kind = "item", itemID = OUT_POLE_INELIG }) == true,
		"openDeepAnalysis handles ineligible Fishing Pole cleanly")
	local stPole = DA.GetState()
	check(stPole.deShown == false and stPole.deOutcomeCount == 0,
		"Ineligible Fishing Pole hides deCard cleanly")
end

---------------------------------------------------------------------------------------------------
-- 4. Standalone Top-Bar Disenchant Helper (Checklist, AS +20%, Secure Macrotext, Skip & Advance)
---------------------------------------------------------------------------------------------------
do
	local DH = ns.DisenchantHelper
	check(type(DH) == "table" and type(DH.Toggle) == "function" and type(DH.ScanBags) == "function"
		and type(DH.RefreshProfessionButtons) == "function",
		"ns.DisenchantHelper API exported (including RefreshProfessionButtons)")

	-- First-open during combat defers frame build cleanly until PLAYER_REGEN_ENABLED
	do
		local stInit = DH.GetState()
		check(stInit.frame == nil and stInit.shown == false,
			"Disenchant Helper frame is lazily unbuilt before first open")
		local origCombat = _G.InCombatLockdown
		local origPrint = _G.print
		local printedMsgs = {}
		_G.InCombatLockdown = function() return true end
		_G.print = function(...)
			local parts = {}
			for i = 1, select("#", ...) do parts[i] = tostring(select(i, ...)) end
			printedMsgs[#printedMsgs + 1] = table.concat(parts, " ")
		end

		local openedInCombat = DH.Toggle()
		local stCombat = DH.GetState()
		check(openedInCombat == false and stCombat.frame == nil and stCombat.shown == false
			and stCombat.pendingOpenAfterCombat == true,
			"First-time Toggle() during combat defers build with pendingOpenAfterCombat=true")
		check(#printedMsgs >= 1 and printedMsgs[1]:find("Cannot open Disenchant Helper for the first time during combat", 1, true) ~= nil,
			"Combat first-open prints polite chat deferral notice: " .. tostring(printedMsgs[1]))

		local showInCombat = DH.Show()
		check(showInCombat == false and DH.GetState().frame == nil and DH.GetState().pendingOpenAfterCombat == true,
			"First-time Show() during combat also defers cleanly")

		_G.InCombatLockdown = function() return false end
		local evF = DH.GetState().eventFrame
		check(evF ~= nil and type(evF:GetScript("OnEvent")) == "function",
			"DisenchantHelper exposes persistent integration eventFrame")
		evF:GetScript("OnEvent")(evF, "PLAYER_REGEN_ENABLED")
		local stAfterCombat = DH.GetState()
		check(stAfterCombat.pendingOpenAfterCombat == false and stAfterCombat.frame ~= nil and stAfterCombat.shown == true,
			"PLAYER_REGEN_ENABLED flushes pendingOpenAfterCombat and opens Disenchant Helper cleanly")

		DH.Hide()
		_G.print = origPrint
		_G.InCombatLockdown = origCombat
	end

	local topDeBtn = app.ui and app.ui.topDisenchantBtn
	check(topDeBtn ~= nil and topDeBtn:IsShown(), "Top-right topDisenchantBtn exposed and visible")
	local expDeSz = (ns.Theme and ns.Theme.IsCustomSkin and ns.Theme.IsCustomSkin()) and 36 or 48
	check(math.floor((topDeBtn:GetWidth() or 0) + 0.5) == expDeSz and math.floor((topDeBtn:GetHeight() or 0) + 0.5) == expDeSz,
		"topDisenchantBtn matches skin medallion size (" .. expDeSz .. "x" .. expDeSz .. ")")
	check((topDeBtn:GetText() or "") == "" and topDeBtn.hl == nil, "topDisenchantBtn is icon-only without rectangular .hl highlight")

	-- Mock C_Container bags with 2 DE-eligible items + 1 blacklisted (38) + 1 non-DE reagent
	local origContainer = _G.C_Container
	local origNumBags = _G.NUM_BAG_SLOTS
	local bagContents = {
		[1] = { itemID = OUT_ARMOR_GREEN, stackCount = 1, iconFileID = 132641, hyperlink = "|cff1eff00|Hitem:" .. OUT_ARMOR_GREEN .. "|h[Synthetic Linen Robe]|h|r" },
		[2] = { itemID = OUT_WEAPON_ASTRAL, stackCount = 1, iconFileID = 135274, hyperlink = "|cff1eff00|Hitem:" .. OUT_WEAPON_ASTRAL .. "|h[Synthetic Astral Edge]|h|r" },
		[3] = { itemID = 38, stackCount = 1, iconFileID = 132641, hyperlink = "|cff1eff00|Hitem:38|h[Recruit's Shirt]|h|r" },
		[4] = { itemID = REAG_BOLT, stackCount = 5, iconFileID = 132889, hyperlink = "|cffffffff|Hitem:" .. REAG_BOLT .. "|h[Synthetic Cloth Bolt]|h|r" },
	}
	_G.NUM_BAG_SLOTS = 0
	_G.C_Container = {
		GetContainerNumSlots = function(b) return b == 0 and 4 or 0 end,
		GetContainerNumFreeSlots = origContainer and origContainer.GetContainerNumFreeSlots or function() return 10, 0 end,
		GetContainerItemInfo = function(b, s) return (b == 0) and bagContents[s] or nil end,
		GetContainerItemLink = function(b, s) return (b == 0 and bagContents[s]) and bagContents[s].hyperlink or nil end,
	}

	local origGetCVarBool = _G.GetCVarBool
	local origCSpell = _G.C_Spell
	local cvarDown = true
	_G.GetCVarBool = function(k)
		if k == "ActionButtonUseKeyDown" then return cvarDown end
		if origGetCVarBool then return origGetCVarBool(k) end
		return false
	end

	topDeBtn:Click("LeftButton")
	local dst = DH.GetState()
	local deActionBtn = dst.frame and dst.frame.deBtn
	check(dst.shown == true and dst.itemCount == 2 and dst.selectedCount == 0
		and dst.actionType == nil and dst.spell == nil and dst.targetBag == nil and dst.targetSlot == nil
		and dst.macrotext == "",
		string.format("Clicking topDisenchantBtn opens Disenchant Helper with 2 eligible items, 0 pre-selected (got count=%s, sel=%s, type=%s)",
			tostring(dst.itemCount), tostring(dst.selectedCount), tostring(dst.actionType)))

	local capturedClicks = {}
	local origRegClicks = deActionBtn.RegisterForClicks
	deActionBtn.RegisterForClicks = function(self, arg)
		capturedClicks[#capturedClicks + 1] = arg
		if origRegClicks then return origRegClicks(self, arg) end
	end
	dst.frame:Hide()
	dst.frame:Show()
	check(capturedClicks[#capturedClicks] == "LeftButtonDown",
		"DisenchantHelper registers LeftButtonDown when ActionButtonUseKeyDown is true (got " .. tostring(capturedClicks[#capturedClicks]) .. ")")
	cvarDown = false
	DH.ScanBags()
	check(capturedClicks[#capturedClicks] == "LeftButtonUp",
		"DisenchantHelper switches to LeftButtonUp when ActionButtonUseKeyDown is false (got " .. tostring(capturedClicks[#capturedClicks]) .. ")")
	cvarDown = true
	DH.ScanBags()

	DH.SelectByQuality(2)
	dst = DH.GetState()
	check(dst.selectedCount == 2 and dst.totalEstCopper == (1710 + 6698),
		"SelectByQuality(2) selects 2 items (totalEstCopper=" .. tostring(dst.totalEstCopper) .. ")")
	check(dst.actionType == "spell" and dst.spell == "Disenchant"
		and dst.targetBag == 0 and dst.targetSlot == 1 and dst.macrotext == ""
		and deActionBtn:GetAttribute("*type1") == "spell"
		and deActionBtn:GetAttribute("type") == "spell"
		and deActionBtn:GetAttribute("*spell1") == "Disenchant"
		and deActionBtn:GetAttribute("spell") == "Disenchant"
		and deActionBtn:GetAttribute("*target-bag1") == 0
		and deActionBtn:GetAttribute("target-bag") == 0
		and deActionBtn:GetAttribute("*target-slot1") == 1
		and deActionBtn:GetAttribute("target-slot") == 1
		and deActionBtn:GetAttribute("*macrotext1") == nil
		and deActionBtn:GetAttribute("macrotext") == nil,
		"Secure DISENCHANT button sets native *type1/type=spell, spell=Disenchant, target-bag=0, target-slot=1 and clears macrotext")

	-- PreClick refreshes localized spell attribute right before SecureActionButton_OnClick runs
	_G.C_Spell = { GetSpellName = function(id) return id == 13262 and "Entzaubern" or nil end }
	local preClickFn = deActionBtn.GetScript and deActionBtn:GetScript("PreClick")
	check(type(preClickFn) == "function", "Secure DISENCHANT button exposes PreClick script")
	if preClickFn then preClickFn(deActionBtn, "LeftButton", true) end
	check(deActionBtn:GetAttribute("*type1") == "spell"
		and deActionBtn:GetAttribute("*spell1") == "Entzaubern"
		and deActionBtn:GetAttribute("spell") == "Entzaubern"
		and deActionBtn:GetAttribute("*target-bag1") == 0
		and deActionBtn:GetAttribute("*target-slot1") == 1
		and deActionBtn:GetAttribute("*macrotext1") == nil
		and deActionBtn:GetAttribute("macrotext") == nil,
		"PreClick refreshes localized *spell1/spell ('Entzaubern') on target-bag=0, target-slot=1 with no macrotext, got: "
			.. tostring(deActionBtn:GetAttribute("*spell1")))
	_G.C_Spell = origCSpell

	-- Spam-click safety: active cast, locked bag slot, loot window, targeting cursor, or post-cast bag-update delay disarms deBtn safely
	do
		local origUnitCast = _G.UnitCastingInfo
		local origUnitChan = _G.UnitChannelInfo
		local origNumLoot = _G.GetNumLootItems
		local origTargeting = _G.SpellIsTargeting
		local origGetTime = _G.GetTime

		local mockCast, mockChan, mockLoot, mockTargeting, mockTime = nil, nil, 0, false, 100
		_G.UnitCastingInfo = function(u) return (u == "player") and mockCast or nil end
		_G.UnitChannelInfo = function(u) return (u == "player") and mockChan or nil end
		_G.GetNumLootItems = function() return mockLoot end
		_G.SpellIsTargeting = function() return mockTargeting end
		_G.GetTime = function() return mockTime end

		local evWin
		for _, fr in ipairs(frames) do
			if fr._parent == dst.frame and fr._events and fr._events["UNIT_SPELLCAST_SUCCEEDED"] then
				evWin = fr
				break
			end
		end
		check(evWin ~= nil and evWin._events["LOOT_CLOSED"] and evWin._events["ITEM_LOCK_CHANGED"],
			"Disenchant Helper window event frame registers cast, loot, and item lock events")

		local function assertDisarmed(expectedBtnLabel, contextMsg)
			check(deActionBtn:GetAttribute("type") == nil
				and deActionBtn:GetAttribute("*type1") == nil
				and deActionBtn:GetAttribute("spell") == nil
				and deActionBtn:GetAttribute("*spell1") == nil
				and deActionBtn:GetAttribute("target-bag") == nil
				and deActionBtn:GetAttribute("*target-bag1") == nil
				and deActionBtn:GetAttribute("target-slot") == nil
				and deActionBtn:GetAttribute("*target-slot1") == nil
				and deActionBtn:GetAttribute("macrotext") == nil
				and deActionBtn:GetAttribute("*macrotext1") == nil,
				contextMsg .. " clears all secure spell/target/macro attributes")
			if expectedBtnLabel then
				check(deActionBtn.label:GetText() == expectedBtnLabel,
					contextMsg .. " shows label '" .. expectedBtnLabel .. "', got: " .. tostring(deActionBtn.label:GetText()))
			end
		end

		local function assertArmed(expBag, expSlot, contextMsg)
			check(deActionBtn:GetAttribute("type") == "spell"
				and deActionBtn:GetAttribute("*type1") == "spell"
				and deActionBtn:GetAttribute("spell") == "Disenchant"
				and deActionBtn:GetAttribute("target-bag") == expBag
				and deActionBtn:GetAttribute("target-slot") == expSlot
				and deActionBtn:GetAttribute("macrotext") == nil,
				contextMsg .. " re-arms secure spell on bag " .. tostring(expBag) .. " slot " .. tostring(expSlot))
		end

		-- Active cast
		mockCast = "Disenchant"
		preClickFn(deActionBtn, "LeftButton", true)
		check(deActionBtn:GetAttribute("type") == nil and deActionBtn:GetAttribute("macrotext") == nil,
			"PreClick disarms secure attributes while UnitCastingInfo returns Disenchant")
		DH.ScanBags()
		assertDisarmed("DISENCHANTING...", "During active Disenchant cast")
		mockCast = nil
		preClickFn(deActionBtn, "LeftButton", true)
		assertArmed(0, 1, "After active cast clears")

		-- Locked bag slot
		bagContents[1].isLocked = true
		preClickFn(deActionBtn, "LeftButton", true)
		check(deActionBtn:GetAttribute("type") == nil, "PreClick disarms when active bag slot is locked")
		DH.ScanBags()
		assertDisarmed("WAITING...", "During locked bag slot")
		bagContents[1].isLocked = false
		DH.ScanBags()
		assertArmed(0, 1, "After bag slot unlocks")

		-- Open loot window
		mockLoot = 1
		preClickFn(deActionBtn, "LeftButton", true)
		check(deActionBtn:GetAttribute("type") == nil, "PreClick disarms while loot window has items")
		evWin:GetScript("OnEvent")(evWin, "LOOT_OPENED")
		assertDisarmed("LOOTING...", "During open loot window")
		mockLoot = 0
		evWin:GetScript("OnEvent")(evWin, "LOOT_CLOSED")
		assertArmed(0, 1, "After loot closes with item still eligible")

		-- Targeting cursor
		mockTargeting = true
		DH.ScanBags()
		assertDisarmed("FINISH TARGETING", "During active spell targeting cursor")
		mockTargeting = false
		preClickFn(deActionBtn, "LeftButton", true)
		assertArmed(0, 1, "After targeting cursor clears")

		-- UNIT_SPELLCAST_SUCCEEDED before BAG_UPDATE_DELAYED removes item
		evWin:GetScript("OnEvent")(evWin, "UNIT_SPELLCAST_SUCCEEDED", "player", "cast1", 13262)
		assertDisarmed("WAITING...", "Immediately after UNIT_SPELLCAST_SUCCEEDED before bag update")
		preClickFn(deActionBtn, "LeftButton", true)
		check(deActionBtn:GetAttribute("type") == nil,
			"PreClick keeps deBtn disarmed inside post-cast bag-update grace window")
		evWin:GetScript("OnEvent")(evWin, "BAG_UPDATE_DELAYED")
		assertArmed(0, 1, "After BAG_UPDATE_DELAYED clears pending window")

		_G.UnitCastingInfo = origUnitCast
		_G.UnitChannelInfo = origUnitChan
		_G.GetNumLootItems = origNumLoot
		_G.SpellIsTargeting = origTargeting
		_G.GetTime = origGetTime
	end

-- Mix of ranged (Armor 1710 -> 2052) + mixed ranged/fixed (Astral Weapon: 5500+750 ranged * 1.2 + 800 fixed Shard = 8300 gross -> 7885 net)
	DH.SetArcaneSalvager(true)
	dst = DH.GetState()
	local expAS = math.floor(1710 * 1.20 + 0.5) + math.floor((5500 * 1.20 + 750 * 1.20 + 800) * 0.95 + 0.5)
	check(dst.arcaneSalvager == true and dst.totalEstCopper == expAS,
		"AS +20% toggle scales ranged DE drops only (totalEstCopper=" .. tostring(expAS) .. "), got " .. tostring(dst.totalEstCopper))
	DH.SetArcaneSalvager(false)

	DH.SkipCurrent()
	dst = DH.GetState()
	check(dst.selectedCount == 1 and dst.actionType == "spell" and dst.spell == "Disenchant"
		and dst.targetBag == 0 and dst.targetSlot == 2 and dst.macrotext == ""
		and deActionBtn:GetAttribute("*target-bag1") == 0
		and deActionBtn:GetAttribute("*target-slot1") == 2
		and deActionBtn:GetAttribute("*macrotext1") == nil,
		"SkipCurrent advances Secure spell target to bag 0 slot 2 with no macrotext")

	-- Disenchanting slot 2 removes it from bags and ScanBags clears active spell attributes
	bagContents[2] = nil
	DH.ScanBags()
	dst = DH.GetState()
	check(dst.itemCount == 1 and dst.selectedCount == 0
		and dst.actionType == nil and dst.spell == nil and dst.targetBag == nil and dst.targetSlot == nil
		and deActionBtn:GetAttribute("*macrotext1") == nil and deActionBtn:GetAttribute("type") == nil,
		"Removing disenchanted bag slot updates checklist and resets secure spell attributes cleanly")

	-- Window alignment (spotCard anchored above footer), full random-enchant suffix name & >7 item scrolling
	local helperF = dst.frame
	check(math.floor((helperF:GetWidth() or 0) + 0.5) == 496 and math.floor((helperF:GetHeight() or 0) + 0.5) == 584,
		"Disenchant Helper resized cleanly to 496x584")
	local spotPts = helperF.spotCard and helperF.spotCard._points or {}
	local anchoredAboveFooter = false
	for _, pt in ipairs(spotPts) do
		if pt[1] == "BOTTOMRIGHT" and pt[2] == helperF.footer and pt[3] == "TOPRIGHT" and (tonumber(pt[5]) or 0) >= 8 then
			anchoredAboveFooter = true
		end
	end
	check(anchoredAboveFooter, "spotCard BOTTOMRIGHT anchors cleanly >=8px above footer so DISENCHANT button is never overlapped")

	for s = 1, 10 do
		local suffix = (s == 1) and " of the Owl" or (" #" .. s)
		bagContents[s] = {
			itemID = OUT_ARMOR_GREEN,
			stackCount = 1,
			iconFileID = 132641,
			hyperlink = "|cff1eff00|Hitem:" .. OUT_ARMOR_GREEN .. ":0:0:0:0:0:42:0|h[Synthetic Linen Robe" .. suffix .. "]|h|r",
		}
	end
	_G.C_Container.GetContainerNumSlots = function(b) return b == 0 and 10 or 0 end
	DH.ScanBags()
	DH.SelectAll()
	dst = DH.GetState()
	check(dst.itemCount == 10 and dst.items[1].name == "Synthetic Linen Robe of the Owl"
		and helperF.spotName:GetText() == "Synthetic Linen Robe of the Owl",
		"Disenchant Helper extracts and displays full suffix item name ('" .. tostring(dst.items[1] and dst.items[1].name) .. "')")
	check(helperF.scrollTrack and helperF.scrollTrack:IsShown() == true
		and helperF.scrollThumb and helperF.scrollThumb:IsShown() == true,
		"Visible scrollbar appears when >7 disenchantable items are queued")
	check((helperF.summaryFs:GetText() or ""):find("Showing 1-7", 1, true) ~= nil,
		"Summary header shows visible scroll range ('Showing 1-7'): " .. tostring(helperF.summaryFs:GetText()))

	-- Simulate mouse-wheel scroll directly over row 1 button and verify offset + clamping
	local firstRow = helperF.rows and helperF.rows[1]
	local rowWheel = firstRow and firstRow.GetScript and firstRow:GetScript("OnMouseWheel")
	check(type(rowWheel) == "function", "Checklist row buttons forward mouse wheel scrolling")
	if rowWheel then rowWheel(firstRow, -1) end
	dst = DH.GetState()
	check(dst.scrollOffset == 1 and (helperF.summaryFs:GetText() or ""):find("Showing 2-8", 1, true) ~= nil,
		"Mouse wheel down on checklist row scrolls to Showing 2-8 (offset=" .. tostring(dst.scrollOffset) .. ")")
	DH.ScrollBy(-1); DH.ScrollBy(-1); DH.ScrollBy(-1)
	dst = DH.GetState()
	check(dst.scrollOffset == 3 and dst.maxScrollOffset == 3
		and (helperF.summaryFs:GetText() or ""):find("Showing 4-10", 1, true) ~= nil,
		"Scroll clamps cleanly at maxScrollOffset=3 ('Showing 4-10')")
	DH.ScrollBy(1); DH.ScrollBy(1); DH.ScrollBy(1)

	SlashCmdList.MERCHANTMASTER("deh")
	check(DH.GetState().shown == false, "/mm deh toggles Disenchant Helper closed cleanly")

	deActionBtn.RegisterForClicks = origRegClicks
	_G.GetCVarBool = origGetCVarBool
	_G.NUM_BAG_SLOTS = origNumBags
	_G.C_Container = origContainer
end

---------------------------------------------------------------------------------------------------
-- 5. Collect Stage "ALT" vs "MAIL" Fix: AH Purchases Record Into Collect as MAIL Instead of ALT
---------------------------------------------------------------------------------------------------
do
	local OF = app.orderFlow
	local CB = app.cartBuyer
	check(type(OF) == "table" and type(CB) == "table" and type(CB.OnCommodityPurchaseConfirmed) == "function",
		"OrderFlow & CartBuyer APIs available for Collect Mail test")

	local origIncludeAlts = MerchantMasterDB.includeAlts
	MerchantMasterDB.chars["Normal-Horde-Forever-AltCollector"] = {
		name = "AltCollector",
		economy = app.char and app.char.economy or "Normal-Horde",
		bags = { ["Synthetic Cloth Bolt"] = 5 },
	}
	MerchantMasterDB.includeAlts = true
	if OF.Reset then OF.Reset() end

	OF.LoadFromShoppingRows({
		{
			isMainRow = true,
			mainGroupKey = "de_collect_test",
			name = "Synthetic Linen Robe",
			itemID = OUT_ARMOR_GREEN,
			spellID = recArmor.spellID,
			prof = recArmor.prof,
			qty = 1,
			sourceKind = "craft_order",
		},
		{
			mainGroupKey = "de_collect_test",
			indent = 1,
			name = "Synthetic Cloth Bolt",
			itemID = REAG_BOLT,
			qty = 3,
			ownedUsed = 2,
			unitPrice = 500,
			lineCost = 1500,
		},
	}, { title = "DE Mail Collect Test" })

	local stPre = OF.GetState()
	local preCur = stPre.stages.collect.items[stPre.stages.collect.activeIndex]
	check(preCur ~= nil and preCur.source == "alt",
		"Before AH purchase, Collect spotlight only sees Alt inventory (source=" .. tostring(preCur and preCur.source) .. ")")

	-- Simulate completing an AH commodity purchase for 3x Synthetic Cloth Bolt
	local origAHFrame = _G.AuctionHouseFrame
	_G.AuctionHouseFrame = { IsShown = function() return true end }
	if app.enterOrderFlowMode then app.enterOrderFlowMode("ah") end
	CB.OnCommodityPurchaseConfirmed(REAG_BOLT, 3)
	ns.MarketScan.HandleEvent("COMMODITY_PURCHASE_SUCCEEDED")

	local stPost = OF.GetState()
	local postCur = stPost.stages.collect.items[stPost.stages.collect.activeIndex]
	check(postCur ~= nil and postCur.source == "mail" and postCur.needed == 3 and postCur.remaining == 3,
		string.format("After AH purchase, Collect stage targets MAIL (source=%s, needed=%s, remaining=%s)",
			tostring(postCur and postCur.source), tostring(postCur and postCur.needed), tostring(postCur and postCur.remaining)))

	if app.ui and app.ui.cartBuyerModal and app.ui.cartBuyerModal.Hide then
		app.ui.cartBuyerModal:Hide()
	end
	if OF.Reset then OF.Reset() end
	_G.AuctionHouseFrame = origAHFrame
	MerchantMasterDB.chars["Normal-Horde-Forever-AltCollector"] = nil
	MerchantMasterDB.includeAlts = origIncludeAlts
end

---------------------------------------------------------------------------------------------------
-- 6. Pass 2: Full Craftable/DE Catalog Coverage, Nil/Negative Sorting, Row 2 Toggles, Live Capture
---------------------------------------------------------------------------------------------------
do
	-- 6A. Full catalog coverage in DisenchantCrafterModel (cold GetItemInfo cache -> static DE_ITEM_META)
	local savedCItem = _G.C_Item
	_G.C_Item = nil
	if ns.ClearDECache then ns.ClearDECache() end
	DC.ClearCache()

	local defRows, profRows, allRows
	local defScratch = {}
	local _, defState = DC.Start({
		economy = econKey,
		applyAHCut = true,
		onlyProfitable = false,
		showNonDE = false,
		subCraftMode = "buy",
		defer = false,
	}, nil, function(rows) defRows = rows end)
	check(type(defRows) == "table" and #defRows == 1268,
		"Default filter (onlyProfitable=false, showNonDE=false) returns all 1268 disenchantable craftables, got " .. tostring(defRows and #defRows))
	check(defState and defState.evalScratch and (defState.evalScratch.uncachedIDs == nil or next(defState.evalScratch.uncachedIDs) == nil),
		"Zero uncached craftable recipes under cold GetItemInfo cache")

	local hasNeg, hasNilCraft, hasNilDE = false, false, false
	for _, r in ipairs(defRows) do
		check(r.deEligible == true, "Default rows must all have deEligible == true")
		if type(r.avgProfit) == "number" and r.avgProfit <= 0 then hasNeg = true end
		if r.craftCost == nil then hasNilCraft = true end
		if r.avgDE == nil then hasNilDE = true end
	end
	check(hasNeg or hasNilCraft or hasNilDE,
		"Default DisenchantCrafter rows include unprofitable / unpriced craftable gear")

	DC.Start({
		economy = econKey,
		applyAHCut = true,
		onlyProfitable = true,
		showNonDE = false,
		subCraftMode = "buy",
		defer = false,
	}, nil, function(rows) profRows = rows end)
	check(type(profRows) == "table" and #profRows < #defRows,
		string.format("onlyProfitable=true returns strict profitable subset (%s < %s)",
			tostring(profRows and #profRows), tostring(#defRows)))
	for _, r in ipairs(profRows) do
		check(r.deEligible ~= false and type(r.avgProfit) == "number" and r.avgProfit > 0,
			"onlyProfitable=true rows must all have deEligible~=false and avgProfit > 0")
	end

	DC.Start({
		economy = econKey,
		applyAHCut = true,
		onlyProfitable = false,
		showNonDE = true,
		subCraftMode = "buy",
		defer = false,
	}, nil, function(rows) allRows = rows end)
	check(type(allRows) == "table" and #allRows == #ns.RECIPES and #allRows == 2212,
		string.format("showNonDE=true returns ALL %d craftable recipes (got %s)",
			#ns.RECIPES, tostring(allRows and #allRows)))
	local nonDECount, enchantCount = 0, 0
	for _, r in ipairs(allRows) do
		if r.deEligible == false then
			nonDECount = nonDECount + 1
			if r.deReason == "Enchant" then enchantCount = enchantCount + 1 end
			check(type(r.deReason) == "string" and r.deReason ~= "",
				"Non-DE rows must expose non-empty deReason")
			check(r.minDE == nil and r.avgDE == nil and r.avgDEAS == nil and r.maxDE == nil
				and r.avgProfit == nil and r.maxProfit == nil and r.marginPct == nil,
				"Non-DE rows must keep DE/profit/margin fields nil")
		end
	end
	check(nonDECount == (#allRows - #defRows) and enchantCount > 0,
		string.format("Non-DE rows count matches delta (%d == %d) with enchants (%d)",
			nonDECount, #allRows - #defRows, enchantCount))

	-- FilterSort consistency over allRows
	local fsDefault = DC.FilterSort(allRows, { onlyProfitable = false, showNonDE = false }, { key = "avgProfit", ascending = false })
	check(#fsDefault == #defRows, "FilterSort(showNonDE=false) matches default DE-eligible count (" .. tostring(#fsDefault) .. ")")
	local fsProf = DC.FilterSort(allRows, { onlyProfitable = true, showNonDE = false }, { key = "avgProfit", ascending = false })
	check(#fsProf == #profRows, "FilterSort(onlyProfitable=true) matches profitable count (" .. tostring(#fsProf) .. ")")
	print(string.format("DISENCHANT_CRAFTER_COUNTS default=%d profitable=%d all=%d nonDE=%d enchants=%d",
		#defRows, #profRows, #allRows, nonDECount, enchantCount))

	_G.C_Item = savedCItem
	if ns.ClearDECache then ns.ClearDECache() end
	DC.ClearCache()

	-- 6B. Negative profit, unpriced craftCost, non-DE evaluation, nil sorting safety & MOAT nil guard
	local recLoss = {
		spellID = 997509,
		outputItemID = OUT_ARMOR_GREEN,
		name = "Overpriced Linen Robe",
		prof = "tailoring",
		skill = 55,
		numMade = 1,
		reagents = { { REAG_GEM, 5 } }, -- cost = 5 * 1200 = 6000c > 1710c avgDE
	}
	local REAG_UNPRICED = 997299
	local recUnpriced = {
		spellID = 997510,
		outputItemID = OUT_ARMOR_GREEN,
		name = "Unpriced Reagent Robe",
		prof = "tailoring",
		skill = 55,
		numMade = 1,
		reagents = { { REAG_UNPRICED, 1 } },
	}
	local rowLoss = DC.EvaluateRecipe(recLoss, ctxCutOn, legacyBase, {})
	check(rowLoss ~= nil and rowLoss.deEligible == true and rowLoss.avgProfit < 0 and rowLoss.marginPct < 0,
		"Negative-profit DE recipe evaluates cleanly with negative avgProfit/marginPct")
	local rowUnpriced = DC.EvaluateRecipe(recUnpriced, ctxCutOn, legacyBase, {})
	check(rowUnpriced ~= nil and rowUnpriced.deEligible == true and rowUnpriced.craftCost == nil
		and rowUnpriced.avgProfit == nil and rowUnpriced.moat == nil,
		"Unpriced-reagent DE recipe evaluates with nil craftCost/avgProfit/moat")
	local rowNonDE = DC.EvaluateRecipe(recEnchant, { economy = econKey, applyAHCut = true, showNonDE = true }, legacyBase, {})
	check(rowNonDE ~= nil and rowNonDE.deEligible == false and rowNonDE.deReason == "Enchant" and rowNonDE.avgDE == nil,
		"Enchant evaluates under showNonDE=true with deEligible=false and deReason='Enchant'")

	-- EvaluateBuyMoat nil safety
	local safeNilMoat = ns.VendorCrafterModel.EvaluateBuyMoat({}, nil, nil, econKey, {}, nil)
	check(type(safeNilMoat) == "table" and safeNilMoat.tier == "unknown" and safeNilMoat.short == "n/a",
		"EvaluateBuyMoat handles nil craftCost/avgOutput without erroring")

	-- Nil numeric sorting always places nil at bottom regardless of sort direction
	local nilSortDesc = DC.FilterSort({ rowUnpriced, rowLoss, rowA, rowNonDE }, {}, { key = "avgProfit", ascending = false })
	check(#nilSortDesc == 4 and nilSortDesc[1] == rowA and nilSortDesc[2] == rowLoss
		and nilSortDesc[3].avgProfit == nil and nilSortDesc[4].avgProfit == nil,
		"Descending numeric sort puts nil avgProfit rows at bottom")
	local nilSortAsc = DC.FilterSort({ rowUnpriced, rowLoss, rowA, rowNonDE }, {}, { key = "avgProfit", ascending = true })
	check(#nilSortAsc == 4 and nilSortAsc[1] == rowLoss and nilSortAsc[2] == rowA
		and nilSortAsc[3].avgProfit == nil and nilSortAsc[4].avgProfit == nil,
		"Ascending numeric sort puts nil avgProfit rows at bottom")

	-- 6C. Row 2 toggle pills, resetDisenchantCrafterFilters & buildDisenchantCrafterContext
	app.setTab("disenchant_crafter")
	local dcView = app.ui.disenchantCrafterView
	check(dcView.onlyProfitableBtn ~= nil and dcView.showNonDEBtn ~= nil,
		"Disenchantment Crafter Row 2 exposes Profitable Only and All Craftable toggle pills")
	check(MerchantMasterDB.disenchantCrafterOnlyProfitable ~= true and MerchantMasterDB.disenchantCrafterShowNonDE ~= true,
		"onlyProfitable and showNonDE default to false")
	dcView.onlyProfitableBtn:Click("LeftButton")
	dcView.showNonDEBtn:Click("LeftButton")
	local ctxToggled = app.buildDisenchantCrafterContext()
	check(MerchantMasterDB.disenchantCrafterOnlyProfitable == true and MerchantMasterDB.disenchantCrafterShowNonDE == true
		and ctxToggled.onlyProfitable == true and ctxToggled.showNonDE == true,
		"Clicking Row 2 pills sets context onlyProfitable & showNonDE true")
	app.resetDisenchantCrafterFilters()
	local ctxReset = app.buildDisenchantCrafterContext()
	check(MerchantMasterDB.disenchantCrafterOnlyProfitable == false and MerchantMasterDB.disenchantCrafterShowNonDE == false
		and ctxReset.onlyProfitable == false and ctxReset.showNonDE == false,
		"resetDisenchantCrafterFilters resets onlyProfitable & showNonDE to false")

	-- Cell formatting & color checks for nil ('-'), negative profit/margin (red), Non-DE ('Non-DE' + '-'), and row tooltips
	do
		-- Ensure all DC columns are visible for cell checks
		local dcProv = app.disenchantCrafterProvider
		if dcProv and dcProv.ResetColumns then dcProv.ResetColumns() end
		local tbl = app.ui.disenchantCrafterTable
		local firstFrame = tbl and tbl.scrollBox and tbl.scrollBox._frames and tbl.scrollBox._frames[1]
		if not firstFrame and tbl and tbl.scrollBox and tbl.scrollBox.GetFrames then
			local fs = tbl.scrollBox:GetFrames()
			firstFrame = fs and fs[1]
		end
		check(firstFrame ~= nil and tbl.scrollBox and tbl.scrollBox._view and tbl.scrollBox._view._initFn,
			"DisenchantCrafter scrollBox exposes row frame and _initFn for cell rendering checks")

		-- Render negative-profit row -> red avgProfit/marginPct and '-xx.x%' margin format
		tbl.scrollBox._view._initFn(firstFrame, rowLoss)
		local byKey = firstFrame.cellGroup and firstFrame.cellGroup.cellsByKey
		check(byKey and byKey.marginPct and byKey.avgProfit, "Loss row renders avgProfit & marginPct cells")
		local lossMarginTxt = byKey.marginPct.fs:GetText() or ""
		local lossColor = byKey.marginPct._textColor
		local palRed = Theme.GetActivePalette().accentRed
		check(lossMarginTxt:sub(1, 1) == "-" and lossColor and palRed
			and math.abs(lossColor[1] - palRed[1]) < 0.02
			and math.abs(lossColor[2] - palRed[2]) < 0.02
			and math.abs(lossColor[3] - palRed[3]) < 0.02,
			"Negative margin renders with '-' prefix and active accentRed tint, got " .. tostring(lossMarginTxt))

		-- Render unpriced-reagent row -> '-' for nil craftCost/avgProfit/marginPct
		tbl.scrollBox._view._initFn(firstFrame, rowUnpriced)
		check(byKey.craftCost.fs:GetText() == "-" and byKey.avgProfit.fs:GetText() == "-" and byKey.marginPct.fs:GetText() == "-",
			"Nil numeric fields render cleanly as '-' in DisenchantCrafter")

		-- Render non-DE row -> 'Non-DE' in deSummary and '-' in DE/Profit columns + deReason in row tooltip
		tbl.scrollBox._view._initFn(firstFrame, rowNonDE)
		check(byKey.deSummary.fs:GetText() == "Non-DE" and byKey.avgDE.fs:GetText() == "-" and byKey.avgProfit.fs:GetText() == "-",
			"Non-DE row renders 'Non-DE' in Primary DE and '-' in DE/Profit columns")
		local nameCell = byKey.name
		if nameCell and nameCell:GetScript("OnEnter") then
			GameTooltip:ClearLines()
			nameCell:GetScript("OnEnter")(nameCell)
			local sawDeReason = false
			for _, ln in ipairs(GameTooltip._lines or {}) do
				local s = tostring(ln or "")
				if s:find("Enchant", 1, true) and s:find("Disenchant Eligible", 1, true) then
					sawDeReason = true
					break
				end
			end
			check(sawDeReason, "Non-DE row tooltip displays Disenchant Eligible + deReason")
		end
	end

	-- 6D. RecordDEObservation -> Bayesian blend -> DisenchantCrafterModel refresh + DeepAnalysis Learned casts
	MerchantMasterDB.deObservations = nil
	ns.ClearDECache()
	DC.ClearCache()
	local preObsRow = DC.EvaluateRecipe(recArmor, ctxCutOn, legacyBase, {})
	local v0 = ns.GetDEObservationVersion()
	for _ = 1, 3 do
		ns.RecordDEObservation(OUT_ARMOR_GREEN, { [10938] = 3 }, { source = "helper" })
	end
	local v1 = ns.GetDEObservationVersion()
	check(v1 == v0 + 3, "RecordDEObservation bumps GetDEObservationVersion")
	local postObsRow = DC.EvaluateRecipe(recArmor, ctxCutOn, legacyBase, {})
	check(postObsRow and postObsRow.deLearnedCasts == 3 and postObsRow.avgDE > preObsRow.avgDE,
		string.format("Bayesian blend increases OUT_ARMOR_GREEN avgDE (%s -> %s) with deLearnedCasts=3",
			tostring(preObsRow and preObsRow.avgDE), tostring(postObsRow and postObsRow.avgDE)))
	app.openDeepAnalysis({ kind = "recipe", recipe = recArmor, row = postObsRow })
	local daLearnedTxt = ""
	for _, sr in ipairs((ns.DeepAnalysis.deCard and ns.DeepAnalysis.deCard.statRows) or {}) do
		if sr and sr:IsShown() and sr._label == "Learned Data" then
			daLearnedTxt = sr._fullVal or (sr.valFs and sr.valFs:GetText()) or ""
			break
		end
	end
	check(daLearnedTxt:find("3 casts", 1, true) ~= nil,
		"DeepAnalysis deCard statRows display 'Learned Data: 3 casts': " .. daLearnedTxt)
	app.returnFromDeepAnalysis()

	-- Row tooltip on postObsRow displays 'Learned: 3 casts'
	do
		local tbl = app.ui.disenchantCrafterTable
		local firstFrame = tbl and tbl.scrollBox and tbl.scrollBox._frames and tbl.scrollBox._frames[1]
		if firstFrame and tbl.scrollBox._view and tbl.scrollBox._view._initFn then
			tbl.scrollBox._view._initFn(firstFrame, postObsRow)
			local nameCell = firstFrame.cellGroup and firstFrame.cellGroup.cellsByKey and firstFrame.cellGroup.cellsByKey.name
			if nameCell and nameCell:GetScript("OnEnter") then
				GameTooltip:ClearLines()
				nameCell:GetScript("OnEnter")(nameCell)
				local sawRowLearned = false
				for _, ln in ipairs(GameTooltip._lines or {}) do
					if tostring(ln or ""):find("Learned: 3 casts", 1, true) then
						sawRowLearned = true
						break
					end
				end
				check(sawRowLearned, "DisenchantCrafter row tooltip displays 'Learned: 3 casts'")
			end
		end
	end

	-- 6E. Live UNIT_SPELLCAST_SENT / SUCCEEDED / LOOT_OPENED / LOOT_CLOSED attribution & non-DE loot guard
	MerchantMasterDB.deObservations = nil
	ns.ClearDECache()
	local evFrame = hostEnv.eventFrame
	local onEv = evFrame:GetScript("OnEvent")
	local origNumLoot = _G.GetNumLootItems
	local origLootLink = _G.GetLootSlotLink
	local origLootInfo = _G.GetLootSlotInfo
	local origContainer2 = _G.C_Container

	local mockBag = {
		[1] = { itemID = OUT_ARMOR_GREEN, stackCount = 1, hyperlink = "|cff1eff00|Hitem:" .. OUT_ARMOR_GREEN .. "|h[Synthetic Linen Robe]|h|r" },
	}
	_G.C_Container = {
		GetContainerNumSlots = function(b) return b == 0 and 1 or 0 end,
		GetContainerItemInfo = function(b, s) return (b == 0) and mockBag[s] or nil end,
		GetContainerItemLink = function(b, s) return (b == 0 and mockBag[s]) and mockBag[s].hyperlink or nil end,
		UseContainerItem = function() end,
	}
	app.ensureDEContainerHooks()

	local mockLoot = {
		{ link = "|cffffffff|Hitem:10940|h[Strange Dust]|h|r", qty = 2 },
		{ link = "|cffffffff|Hitem:2589|h[Linen Cloth]|h|r", qty = 4 }, -- Non-DE item MUST be ignored
	}
	_G.GetNumLootItems = function() return #mockLoot end
	_G.GetLootSlotLink = function(i) return mockLoot[i] and mockLoot[i].link or nil end
	_G.GetLootSlotInfo = function(i) return nil, "Loot", mockLoot[i] and mockLoot[i].qty or 0 end

	-- Cast 1: Disenchant via UseContainerItem + UNIT_SPELLCAST_SENT + SUCCEEDED + LOOT_OPENED + LOOT_CLOSED
	_G.C_Container.UseContainerItem(0, 1)
	onEv(evFrame, "UNIT_SPELLCAST_SENT", "player", "Synthetic Linen Robe", "cast-de-1", 13262)
	onEv(evFrame, "UNIT_SPELLCAST_SUCCEEDED", "player", "cast-de-1", 13262)
	onEv(evFrame, "LOOT_OPENED")
	onEv(evFrame, "LOOT_CLOSED")

	local stLive1 = ns.GetDEObservationStats(OUT_ARMOR_GREEN)
	check(stLive1 and stLive1.casts == 1 and stLive1.mats[10940] and stLive1.mats[10940].totalQty == 2
		and stLive1.mats[2589] == nil,
		"Live DE event sequence records Strange Dust (2) and excludes non-DE Linen Cloth (2589)")

	-- Guard: non-DE spellcast / mob/chest loot must NOT record into deObservations
	onEv(evFrame, "UNIT_SPELLCAST_SENT", "player", "Chest", "cast-chest", 818)
	onEv(evFrame, "UNIT_SPELLCAST_SUCCEEDED", "player", "cast-chest", 818)
	onEv(evFrame, "LOOT_OPENED")
	onEv(evFrame, "CHAT_MSG_LOOT", "You receive loot: |cffffffff|Hitem:10940|h[Strange Dust]|hx5.")
	onEv(evFrame, "LOOT_CLOSED")
	local stAfterChest = ns.GetDEObservationStats(OUT_ARMOR_GREEN)
	check(stAfterChest and stAfterChest.casts == 1,
		"Non-DE spellcast/chest loot must not pollute deObservations (casts stays 1)")

	-- Guard: interrupted DE cast does not open a loot capture session
	_G.C_Container.UseContainerItem(0, 1)
	onEv(evFrame, "UNIT_SPELLCAST_SENT", "player", "Synthetic Linen Robe", "cast-de-int", 13262)
	onEv(evFrame, "UNIT_SPELLCAST_INTERRUPTED", "player", "cast-de-int", 13262)
	onEv(evFrame, "LOOT_OPENED")
	onEv(evFrame, "LOOT_CLOSED")
	local stAfterInt = ns.GetDEObservationStats(OUT_ARMOR_GREEN)
	check(stAfterInt and stAfterInt.casts == 1,
		"Interrupted Disenchant cast must not record loot (casts stays 1)")

	-- Fallback: CHAT_MSG_LOOT auto-loot when GetNumLootItems() == 0
	mockLoot = {}
	_G.C_Container.UseContainerItem(0, 1)
	onEv(evFrame, "UNIT_SPELLCAST_SENT", "player", "Synthetic Linen Robe", "cast-de-2", 13262)
	onEv(evFrame, "UNIT_SPELLCAST_SUCCEEDED", "player", "cast-de-2", 13262)
	onEv(evFrame, "LOOT_OPENED")
	onEv(evFrame, "CHAT_MSG_LOOT", "You receive loot: |cff1eff00|Hitem:10938|h[Lesser Magic Essence]|hx2.")
	onEv(evFrame, "CHAT_MSG_LOOT", "Otherplayer receives loot: |cff1eff00|Hitem:10938|h[Lesser Magic Essence]|hx9.")
	onEv(evFrame, "LOOT_CLOSED")
	local stLive2 = ns.GetDEObservationStats(OUT_ARMOR_GREEN)
	check(stLive2 and stLive2.casts == 2 and stLive2.mats[10938] and stLive2.mats[10938].totalQty == 2,
		"CHAT_MSG_LOOT auto-loot fallback records player's 2x Essence and ignores party loot")

	_G.GetNumLootItems = origNumLoot
	_G.GetLootSlotLink = origLootLink
	_G.GetLootSlotInfo = origLootInfo
	_G.C_Container = origContainer2
	MerchantMasterDB.deObservations = nil
	ns.ClearDECache()
end

---------------------------------------------------------------------------------------------------
-- 7. Pass 3 Polisher: All 6 Pass 2 Fixes (Loot >4s, Row 2 800px Layout, AS Detection, Attribution,
--    Status Wording, and Vendor Crafter Parity / DeepAnalysis AS Consistency)
---------------------------------------------------------------------------------------------------
do
	-- 7A. Row 2 non-overlap geometry at 800px and 1050px for DisenchantCrafter and VendorCrafter
	local function checkRow2NonOverlap(view, provider, width, label)
		provider.Layout(width)
		local btns = view.row2LeftBtns or {}
		local infoBtn = view.legacyInfoBtn
		check(#btns >= 5 and infoBtn ~= nil and infoBtn._layoutBox ~= nil,
			label .. " exposes row2LeftBtns and legacyInfoBtn._layoutBox at width=" .. tostring(width))
		for i, b in ipairs(btns) do
			local box = b._layoutBox
			check(box ~= nil and box.left < box.right, label .. " button " .. i .. " has valid _layoutBox")
			check(box.right <= width - 12,
				string.format("%s button %d right=%d fits within width=%d", label, i, box.right, width))
			if box.row == 1 then
				check(box.right <= infoBtn._layoutBox.left - 8,
					string.format("%s subrow 1 button %d (right=%d) leaves >=8px gap to legacyInfoBtn (left=%d) at width=%d",
						label, i, box.right, infoBtn._layoutBox.left, width))
			end
			for j = i + 1, #btns do
				local o = btns[j]._layoutBox
				if o.row == box.row then
					local separated = (box.right + 4 <= o.left) or (o.right + 4 <= box.left)
					check(separated, string.format("%s buttons %d and %d do not overlap on subrow %d at width=%d",
						label, i, j, box.row, width))
				end
			end
		end
		return view._row2Subrows, view._row2Height
	end

	app.setTab("disenchant_crafter")
	local dcView = app.ui.disenchantCrafterView
	local sr800, h800 = checkRow2NonOverlap(dcView, app.disenchantCrafterProvider, 800, "DisenchantCrafter")
	check(sr800 == 2 and h800 >= 60 and dcView.legacyBar:GetHeight() >= 60,
		string.format("DisenchantCrafter wraps cleanly to 2 subrows at 800px (subrows=%s, h=%s)", tostring(sr800), tostring(h800)))
	local sr1050, h1050 = checkRow2NonOverlap(dcView, app.disenchantCrafterProvider, 1050, "DisenchantCrafter")
	check(sr1050 == 1 and h1050 == 36 and dcView.legacyBar:GetHeight() == 36,
		string.format("DisenchantCrafter restores single Row 2 at 1050px (subrows=%s, h=%s)", tostring(sr1050), tostring(h1050)))

	app.setTab("vendor_crafter")
	checkRow2NonOverlap(app.ui.vendorCrafterView, app.vendorCrafterProvider, 800, "VendorCrafter")
	checkRow2NonOverlap(app.ui.vendorCrafterView, app.vendorCrafterProvider, 1050, "VendorCrafter")

	-- 7B. Status bar & warming wording when onlyProfitable=false vs true
	app.setTab("disenchant_crafter")
	MerchantMasterDB.disenchantCrafterOnlyProfitable = false
	MerchantMasterDB.disenchantCrafterShowNonDE = false
	app.refresh()
	local stDefaultTxt = app.ui.statusText and app.ui.statusText:GetText() or ""
	check(stDefaultTxt:find("disenchant crafts", 1, true) ~= nil and stDefaultTxt:find("profitable", 1, true) == nil,
		"onlyProfitable=false statusText uses 'disenchant crafts' without 'profitable': " .. tostring(stDefaultTxt))

	MerchantMasterDB.disenchantCrafterShowNonDE = true
	app.refresh()
	local stAllTxt = app.ui.statusText and app.ui.statusText:GetText() or ""
	check(stAllTxt:find("all crafts", 1, true) ~= nil and stAllTxt:find("profitable", 1, true) == nil,
		"showNonDE=true, onlyProfitable=false statusText uses 'all crafts' without 'profitable': " .. tostring(stAllTxt))

	MerchantMasterDB.disenchantCrafterOnlyProfitable = true
	MerchantMasterDB.disenchantCrafterShowNonDE = false
	app.refresh()
	local stProfTxt = app.ui.statusText and app.ui.statusText:GetText() or ""
	check(stProfTxt:find("profitable disenchant crafts", 1, true) ~= nil,
		"onlyProfitable=true statusText uses 'profitable disenchant crafts': " .. tostring(stProfTxt))

	-- 7B-2. Live Salvager: +20% click updates bound table rows (avgDE == avgDEAS, arcaneSalvager == true)
	MerchantMasterDB.disenchantCrafterOnlyProfitable = false
	MerchantMasterDB.disenchantCrafterShowNonDE = false
	MerchantMasterDB.disenchantCrafterArcaneSalvager = false
	app.refresh()
	local function findBoundRowWithDE(tbl)
		local dp = tbl and tbl.scrollBox and tbl.scrollBox._dp
		local rows = dp and dp.GetCollection and dp:GetCollection() or {}
		for _, r in ipairs(rows) do
			if r and r.deEligible == true and r.hasSalvagerBonus == true and type(r.avgDE) == "number" and r.avgDE > 0 and type(r.avgDEAS) == "number" then
				return r
			end
		end
		return nil
	end
	local dcTbl = app.ui.disenchantCrafterTable
	local preASRow = findBoundRowWithDE(dcTbl)
	check(preASRow ~= nil and preASRow.arcaneSalvager == false and preASRow.avgDE < preASRow.avgDEAS,
		string.format("Before clicking Salvager pill, bound row has arcaneSalvager=false and avgDE (%s) < avgDEAS (%s)",
			tostring(preASRow and preASRow.avgDE), tostring(preASRow and preASRow.avgDEAS)))
	dcView.arcaneSalvagerBtn:Click("LeftButton")
	local postASRow = findBoundRowWithDE(dcTbl)
	check(MerchantMasterDB.disenchantCrafterArcaneSalvager == true
		and postASRow ~= nil and postASRow.arcaneSalvager == true and postASRow.avgDE == postASRow.avgDEAS,
		string.format("Clicking Salvager: +20%% pill re-evaluates bound table row to avgDE==avgDEAS (%s == %s, as=%s)",
			tostring(postASRow and postASRow.avgDE), tostring(postASRow and postASRow.avgDEAS), tostring(postASRow and postASRow.arcaneSalvager)))
	dcView.arcaneSalvagerBtn:Click("RightButton")
	local postOffRow = findBoundRowWithDE(dcTbl)
	check(MerchantMasterDB.disenchantCrafterArcaneSalvager == false
		and postOffRow ~= nil and postOffRow.arcaneSalvager == false and postOffRow.avgDE < postOffRow.avgDEAS,
		"Right-clicking Salvager pill reverts bound table row back to baseline avgDE < avgDEAS")

	-- Fixed-drop Rare armor craft (Green Lens ilvl 49, 100% 1x Large Radiant Shard 11178) ignores AS +20%
	stubItemInfo[997107] = { "Synthetic Green Lens", nil, 3, 49, 44, "Armor", "Cloth", 1, "INVTYPE_HEAD", 133015, 500, 4, 1 }
	setAHItem(11178, 20000, 20000, 50, { { price = 20000, qty = 50 } })
	ns.InvalidatePriceCache()
	local recLensFixed = {
		spellID = 997509,
		outputItemID = 997107,
		name = "Synthetic Green Lens",
		prof = "engineering",
		skill = 245,
		numMade = 1,
		reagents = { { REAG_BOLT, 1 } },
	}
	local rowLensOff = DC.EvaluateRecipe(recLensFixed, ctxCutOn, legacyBase, {})
	local rowLensOn = DC.EvaluateRecipe(recLensFixed, ctxASOn, legacyBase, {})
	check(rowLensOff ~= nil and rowLensOff.hasSalvagerBonus == false and rowLensOff.avgDE == 19000 and rowLensOff.avgDEAS == 19000,
		"Fixed-drop Rare craft has hasSalvagerBonus=false and avgDE==avgDEAS==19000")
	check(rowLensOn ~= nil and rowLensOn.avgDE == 19000 and rowLensOn.maxDE == 19000,
		"arcaneSalvager=true leaves fixed-drop Rare craft avgDE and maxDE unchanged at 19000")
	stubItemInfo[997107] = nil
	clearAHItem(11178)
	ns.InvalidatePriceCache()

	-- 7C. vendor_crafter parity (resetCurrentViewFilters + returnFromDeepAnalysis) & DeepAnalysis AS consistency
	app.resetCurrentViewFilters()
	check(MerchantMasterDB.disenchantCrafterOnlyProfitable == false and MerchantMasterDB.disenchantCrafterArcaneSalvager == false,
		"app.resetCurrentViewFilters() on disenchant_crafter invokes resetDisenchantCrafterFilters")

	MerchantMasterDB.disenchantCrafterArcaneSalvager = true
	local rowASCheck = DC.EvaluateRecipe(recArmor, { economy = econKey, applyAHCut = true, arcaneSalvager = true, subCraftMode = "buy" }, legacyBase, {})
	app.openDeepAnalysis({ kind = "recipe", recipe = recArmor, row = rowASCheck })
	local function stripColors(s)
		return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
	end
	local asStats = {}
	for _, sr in ipairs((ns.DeepAnalysis.deCard and ns.DeepAnalysis.deCard.statRows) or {}) do
		if sr and sr:IsShown() and sr._label then
			asStats[sr._label] = stripColors(sr._fullVal or (sr.valFs and sr.valFs:GetText()) or "")
		end
	end
	local daEvTxt = asStats["DE Expected Value"] or ""
	local daProfitTxt = asStats["DE Profit / Craft"] or ""
	local daAsTxt = asStats["Arcane Salvager"] or ""
	local daRollTxt = asStats["Roll Range"] or ""
	local daExitTxt = asStats["Best Exit"] or ""
	check(daEvTxt:find("20s 52c", 1, true) ~= nil and daProfitTxt:find("+9s 52c", 1, true) ~= nil
		and daProfitTxt:find("86.5%", 1, true) ~= nil and daAsTxt:find("Active +20%", 1, true) ~= nil
		and daRollTxt:find("9s 50c - 38s", 1, true) ~= nil and daRollTxt:find("45s 60c", 1, true) == nil,
		"DeepAnalysis with disenchantCrafterArcaneSalvager=true uses AS EV/profit/margin while keeping Roll min..max unscaled: " .. daEvTxt .. " | " .. daProfitTxt .. " | " .. daAsTxt .. " | " .. daRollTxt)
	check(daExitTxt:find("20s 52c", 1, true) ~= nil,
		"DeepAnalysis Best Exit reflects active AS EV (20s 52c): " .. daExitTxt)
	app.returnFromDeepAnalysis()
	check(app.activeTab == "disenchant_crafter", "returnFromDeepAnalysis returns cleanly to disenchant_crafter")
	MerchantMasterDB.disenchantCrafterArcaneSalvager = false

	-- 7D. Live DE Capture fixes: LOOT_OPENED >4s -> LOOT_CLOSED, AS preservation, targetName matching,
	--     interrupted/non-DE clearing, and locale-safe CHAT_MSG_LOOT
	MerchantMasterDB.deObservations = nil
	MerchantMasterDB.disenchantHelperAS = false
	MerchantMasterDB.disenchantCrafterArcaneSalvager = false
	ns.ClearDECache()

	local evFrame = hostEnv.eventFrame
	local onEv = evFrame:GetScript("OnEvent")
	local origGetTime = _G.GetTime
	local origNumLoot = _G.GetNumLootItems
	local origLootLink = _G.GetLootSlotLink
	local origLootInfo = _G.GetLootSlotInfo
	local origContainer2 = _G.C_Container
	local origUnitBuff = _G.UnitBuff
	local origLootSelf = _G.LOOT_ITEM_SELF
	local origLootOther = _G.LOOT_ITEM

	local nowClock = 2000.0
	_G.GetTime = function() return nowClock end

	local BELT_ID = 997199
	local mockBag2 = {
		[1] = { itemID = OUT_ARMOR_GREEN, stackCount = 1, hyperlink = "|cff1eff00|Hitem:" .. OUT_ARMOR_GREEN .. "|h[Synthetic Linen Robe]|h|r" },
		[2] = { itemID = BELT_ID, stackCount = 1, hyperlink = "|cff1eff00|Hitem:" .. BELT_ID .. "|h[Random Green Belt]|h|r" },
	}
	_G.C_Container = {
		GetContainerNumSlots = function(b) return b == 0 and 2 or 0 end,
		GetContainerItemInfo = function(b, s) return (b == 0) and mockBag2[s] or nil end,
		GetContainerItemLink = function(b, s) return (b == 0 and mockBag2[s]) and mockBag2[s].hyperlink or nil end,
		UseContainerItem = function() end,
	}
	app.ensureDEContainerHooks()

	local mockLoot2 = { { link = "|cffffffff|Hitem:10940|h[Strange Dust]|h|r", qty = 3 } }
	_G.GetNumLootItems = function() return #mockLoot2 end
	_G.GetLootSlotLink = function(i) return mockLoot2[i] and mockLoot2[i].link or nil end
	_G.GetLootSlotInfo = function(i) return nil, "Loot", mockLoot2[i] and mockLoot2[i].qty or 0 end

	-- (1) LOOT_OPENED inside 4s + LOOT_CLOSED after 25s (>4s) still commits cleanly
	_G.C_Container.UseContainerItem(0, 1)
	onEv(evFrame, "UNIT_SPELLCAST_SENT", "player", "Synthetic Linen Robe", "cast-slow-1", 13262)
	onEv(evFrame, "UNIT_SPELLCAST_SUCCEEDED", "player", "cast-slow-1", 13262)
	nowClock = 2001.0
	onEv(evFrame, "LOOT_OPENED")
	nowClock = 2026.0 -- 25s later!
	onEv(evFrame, "LOOT_CLOSED")
	local stSlow = ns.GetDEObservationStats(OUT_ARMOR_GREEN)
	check(stSlow and stSlow.casts == 1 and stSlow.mats[10940] and stSlow.mats[10940].totalQty == 3,
		"LOOT_OPENED in-window + LOOT_CLOSED after 25s (>4s) commits DE loot cleanly")

	-- (2) LOOT_OPENED never fired + LOOT_CLOSED after 5s (>4s) discards cleanly
	_G.C_Container.UseContainerItem(0, 1)
	onEv(evFrame, "UNIT_SPELLCAST_SENT", "player", "Synthetic Linen Robe", "cast-expired-1", 13262)
	onEv(evFrame, "UNIT_SPELLCAST_SUCCEEDED", "player", "cast-expired-1", 13262)
	nowClock = 2032.0
	onEv(evFrame, "LOOT_CLOSED")
	local stExp = ns.GetDEObservationStats(OUT_ARMOR_GREEN)
	check(stExp and stExp.casts == 1, "Unopened DE loot session >4s is discarded on LOOT_CLOSED")

	-- (3) Explicit s.arcaneSalvager=false is NOT overwritten by disenchantHelperAS=true
	MerchantMasterDB.disenchantHelperAS = false
	ns.NotifyDisenchantTarget(0, 1, OUT_ARMOR_GREEN, mockBag2[1].hyperlink, "helper", false)
	onEv(evFrame, "UNIT_SPELLCAST_SENT", "player", "Synthetic Linen Robe", "cast-as-false", 13262)
	MerchantMasterDB.disenchantHelperAS = true -- flipped mid-cast; explicit false must hold
	onEv(evFrame, "UNIT_SPELLCAST_SUCCEEDED", "player", "cast-as-false", 13262)
	onEv(evFrame, "LOOT_OPENED")
	onEv(evFrame, "LOOT_CLOSED")
	local stNoOverwrite = ns.GetDEObservationStats(OUT_ARMOR_GREEN)
	check(stNoOverwrite and stNoOverwrite.casts == 2 and stNoOverwrite.asCasts == 0,
		"Explicit arcaneSalvager=false is preserved even when disenchantHelperAS=true (asCasts=" .. tostring(stNoOverwrite and stNoOverwrite.asCasts) .. ")")
	MerchantMasterDB.disenchantHelperAS = false

	-- (4) Manual cast WITH UnitBuff 'Arcane Salvager' records asCasts += 1 even when DB flags are false
	_G.UnitBuff = function(_, idx)
		if idx == 1 then return "Arcane Salvager", 132864, 1, nil, 0, 0, "player", false, false, 999985 end
		return nil
	end
	_G.C_Container.UseContainerItem(0, 1)
	onEv(evFrame, "UNIT_SPELLCAST_SENT", "player", "Synthetic Linen Robe", "cast-as-buff", 13262)
	onEv(evFrame, "UNIT_SPELLCAST_SUCCEEDED", "player", "cast-as-buff", 13262)
	onEv(evFrame, "LOOT_OPENED")
	onEv(evFrame, "LOOT_CLOSED")
	local stBuffAS = ns.GetDEObservationStats(OUT_ARMOR_GREEN)
	check(stBuffAS and stBuffAS.casts == 3 and stBuffAS.asCasts == 1,
		"Manual DE cast with 'Arcane Salvager' aura records asCasts=1 cleanly")
	_G.UnitBuff = origUnitBuff

	-- (5) Random prior UseContainerItem (slot 2 Random Green Belt) does NOT misattribute DE on Synthetic Linen Robe
	_G.C_Container.UseContainerItem(0, 2) -- equip/click unrelated item
	onEv(evFrame, "UNIT_SPELLCAST_SENT", "player", "Synthetic Linen Robe", "cast-mismatch", 13262)
	onEv(evFrame, "UNIT_SPELLCAST_SUCCEEDED", "player", "cast-mismatch", 13262)
	onEv(evFrame, "LOOT_OPENED")
	onEv(evFrame, "LOOT_CLOSED")
	local stRobe = ns.GetDEObservationStats(OUT_ARMOR_GREEN)
	local stBelt = ns.GetDEObservationStats(BELT_ID)
	check(stRobe and stRobe.casts == 4 and stBelt == nil,
		"targetName mismatch rejects unrelated prior UseContainerItem and resolves Synthetic Linen Robe")

	-- (6) Non-DE spell SENT/SUCCEEDED clears any lingering DE lootSession immediately (chest loot cannot attach)
	_G.C_Container.UseContainerItem(0, 1)
	onEv(evFrame, "UNIT_SPELLCAST_SENT", "player", "Synthetic Linen Robe", "cast-de-unlooted", 13262)
	onEv(evFrame, "UNIT_SPELLCAST_SUCCEEDED", "player", "cast-de-unlooted", 13262)
	-- Player opens a chest instead within 1s
	onEv(evFrame, "UNIT_SPELLCAST_SENT", "player", "Chest", "cast-chest-now", 818)
	onEv(evFrame, "UNIT_SPELLCAST_SUCCEEDED", "player", "cast-chest-now", 818)
	onEv(evFrame, "LOOT_OPENED")
	onEv(evFrame, "LOOT_CLOSED")
	local stChestClean = ns.GetDEObservationStats(OUT_ARMOR_GREEN)
	check(stChestClean and stChestClean.casts == 4,
		"Non-DE spell clears prior unlooted DE lootSession so chest loot cannot attach (casts stays 4)")

	-- (7) UNIT_SPELLCAST_INTERRUPTED clears lastBagTarget so an empty-target SENT cannot reuse it
	_G.C_Container.UseContainerItem(0, 1)
	onEv(evFrame, "UNIT_SPELLCAST_SENT", "player", "Synthetic Linen Robe", "cast-int-clear", 13262)
	onEv(evFrame, "UNIT_SPELLCAST_INTERRUPTED", "player", "cast-int-clear", 13262)
	onEv(evFrame, "UNIT_SPELLCAST_SENT", "player", "", "cast-empty-target", 13262)
	onEv(evFrame, "UNIT_SPELLCAST_SUCCEEDED", "player", "cast-empty-target", 13262)
	onEv(evFrame, "LOOT_OPENED")
	onEv(evFrame, "LOOT_CLOSED")
	local stAfterIntClear = ns.GetDEObservationStats(OUT_ARMOR_GREEN)
	check(stAfterIntClear and stAfterIntClear.casts == 4,
		"Interrupted cast clears lastBagTarget so subsequent empty-target cast does not misattribute")

	-- (8) Non-English LOOT_ITEM_SELF / LOOT_ITEM CHAT_MSG_LOOT matching (including spaced '|r xN' locales)
	mockLoot2 = {}
	_G.LOOT_ITEM_SELF = "Ihr erhaltet Beute: %s."
	_G.LOOT_ITEM = "%s erhaelt Beute: %s."
	_G.C_Container.UseContainerItem(0, 1)
	onEv(evFrame, "UNIT_SPELLCAST_SENT", "player", "Synthetic Linen Robe", "cast-de-locale", 13262)
	onEv(evFrame, "UNIT_SPELLCAST_SUCCEEDED", "player", "cast-de-locale", 13262)
	onEv(evFrame, "LOOT_OPENED")
	onEv(evFrame, "CHAT_MSG_LOOT", "Ihr erhaltet Beute: |cff1eff00|Hitem:10938|h[Lesser Magic Essence]|hx2.")
	onEv(evFrame, "CHAT_MSG_LOOT", "Ihr erhaltet Beute: |cff1eff00|Hitem:10938|h[Lesser Magic Essence]|h|r x3.")
	onEv(evFrame, "CHAT_MSG_LOOT", "Mitspieler erhaelt Beute: |cff1eff00|Hitem:10938|h[Lesser Magic Essence]|hx9.")
	onEv(evFrame, "LOOT_CLOSED")
	local stLocale = ns.GetDEObservationStats(OUT_ARMOR_GREEN)
	check(stLocale and stLocale.casts == 5 and stLocale.mats[10938] and stLocale.mats[10938].totalQty == 5,
		"Non-English LOOT_ITEM_SELF/LOOT_ITEM patterns capture player 2+3x and ignore party 9x")

	-- (9) Mid-cast UNIT_SPELLCAST_FAILED spam-click with distinct castGUID preserves active DE capture
	mockLoot2 = { { link = "|cffffffff|Hitem:10940|h[Strange Dust]|h|r", qty = 1 } }
	_G.C_Container.UseContainerItem(0, 1)
	onEv(evFrame, "UNIT_SPELLCAST_SENT", "player", "Synthetic Linen Robe", "cast-active-de", 13262)
	onEv(evFrame, "UNIT_SPELLCAST_FAILED", "player", "cast-spam-reject", 13262)
	onEv(evFrame, "UNIT_SPELLCAST_SUCCEEDED", "player", "cast-active-de", 13262)
	onEv(evFrame, "LOOT_OPENED")
	onEv(evFrame, "LOOT_CLOSED")
	local stAfterSpamFail = ns.GetDEObservationStats(OUT_ARMOR_GREEN)
	check(stAfterSpamFail and stAfterSpamFail.casts == 6 and stAfterSpamFail.mats[10940]
		and stAfterSpamFail.mats[10940].totalQty == 13,
		string.format("Rejected spam-click UNIT_SPELLCAST_FAILED with distinct castGUID keeps active DE capture intact (casts=%s, qty=%s)",
			tostring(stAfterSpamFail and stAfterSpamFail.casts),
			tostring(stAfterSpamFail and stAfterSpamFail.mats[10940] and stAfterSpamFail.mats[10940].totalQty)))

	_G.LOOT_ITEM_SELF = origLootSelf
	_G.LOOT_ITEM = origLootOther
	_G.GetTime = origGetTime
	_G.GetNumLootItems = origNumLoot
	_G.GetLootSlotLink = origLootLink
	_G.GetLootSlotInfo = origLootInfo
	_G.C_Container = origContainer2
	MerchantMasterDB.deObservations = nil
	ns.ClearDECache()
end

---------------------------------------------------------------------------------------------------
-- 8. Feature C: Spellbook Professions & Craft Window Launcher Buttons, Combat & Secret Safety
---------------------------------------------------------------------------------------------------
do
	local DH = ns.DisenchantHelper
	local makeWidget = hostEnv.makeWidget

	-- Save all globals we temporarily mock locally (never editing tests/host_fixture.lua)
	local origInCombat = _G.InCombatLockdown
	local origIsSecretValue = _G.issecretvalue
	local origContainer = _G.C_Container
	local origNumBags = _G.NUM_BAG_SLOTS
	local origCSpell = _G.C_Spell
	local origGetProfessions = _G.GetProfessions
	local origGetProfessionInfo = _G.GetProfessionInfo
	local origGetSpellBookItemInfo = _G.GetSpellBookItemInfo
	local origSpellBookFrame = _G.SpellBookFrame
	local origSpellBookProfFrame = _G.SpellBookProfessionFrame
	local origPrimary1 = _G.PrimaryProfession1
	local origPrimary2 = _G.PrimaryProfession2
	local origSBUpdateProfs = _G.SpellBook_UpdateProfessions
	local origSBFrameUpdate = _G.SpellBookFrame_Update
	local origCraftFrame = _G.CraftFrame
	local origTradeSkillFrame = _G.TradeSkillFrame
	local origProfessionsFrame = _G.ProfessionsFrame
	local origCraftUpdate = _G.CraftFrame_Update
	local origTSUpdate = _G.TradeSkillFrame_Update
	local origGetCraftSkill = _G.GetCraftDisplaySkillLine
	local origGetTSSkill = _G.GetTradeSkillLine
	local origCTradeSkillUI = _G.C_TradeSkillUI
	local origSkin = Theme.GetSkin()
	local origMode = Theme.GetMode()

	local inCombatFlag = false
	_G.InCombatLockdown = function() return inCombatFlag end

	-- 8A. Combat guard on secure deBtn:SetEnabled + hasSecret guard on bag/spell APIs
	do
		local bagItems = {
			[1] = { itemID = OUT_ARMOR_GREEN, stackCount = 1, iconFileID = 132641, hyperlink = "|cff1eff00|Hitem:" .. OUT_ARMOR_GREEN .. "|h[Synthetic Linen Robe]|h|r" },
			[2] = { itemID = "SECRET_SENTINEL", stackCount = 1, iconFileID = 132641, hyperlink = "SECRET_SENTINEL" },
		}
		_G.NUM_BAG_SLOTS = 0
		_G.C_Container = {
			GetContainerNumSlots = function(b) return b == 0 and 2 or 0 end,
			GetContainerItemInfo = function(b, s) return b == 0 and bagItems[s] or nil end,
			GetContainerItemLink = function(b, s) return (b == 0 and bagItems[s]) and bagItems[s].hyperlink or nil end,
		}
		_G.issecretvalue = function(v) return v == "SECRET_SENTINEL" end
		_G.C_Spell = { GetSpellName = function(id) return id == 13262 and "SECRET_SENTINEL" or nil end }

		DH.Show()
		DH.SelectAll()
		local stPre = DH.GetState()
		check(stPre.itemCount == 1 and stPre.selectedCount == 1,
			"hasSecret guard skips secret bag slot without error and keeps 1 real item (got " .. tostring(stPre.itemCount) .. ")")
		check(stPre.actionType == "spell" and stPre.spell == "Disenchant"
			and stPre.targetBag == 0 and stPre.targetSlot == 1 and stPre.macrotext == "",
			"hasSecret guard falls back to 'Disenchant' spell target on bag 0 slot 1 with no macrotext, got spell=" .. tostring(stPre.spell))

		local deActionBtn = stPre.frame.deBtn
		local setEnabledCalls = 0
		local origSetEnabled = deActionBtn.SetEnabled
		deActionBtn.SetEnabled = function(self, enabled)
			setEnabledCalls = setEnabledCalls + 1
			if origSetEnabled then return origSetEnabled(self, enabled) end
		end

		inCombatFlag = true
		DH.ScanBags()
		check(setEnabledCalls == 0 and deActionBtn.label:GetText() == "IN COMBAT",
			"updateUI skips secure deBtn:SetEnabled during combat lockdown (calls=" .. tostring(setEnabledCalls) .. ")")

		inCombatFlag = false
		stPre.eventFrame:GetScript("OnEvent")(stPre.eventFrame, "PLAYER_REGEN_ENABLED")
		check(setEnabledCalls >= 1 and deActionBtn:IsEnabled() == true
			and (deActionBtn.label:GetText() or ""):find("DISENCHANT (1 left)", 1, true) ~= nil,
			"PLAYER_REGEN_ENABLED re-syncs secure deBtn:SetEnabled(true) cleanly after combat")

		deActionBtn.SetEnabled = origSetEnabled
		DH.Hide()
		_G.issecretvalue = origIsSecretValue
		_G.C_Spell = origCSpell
		_G.C_Container = origContainer
		_G.NUM_BAG_SLOTS = origNumBags
	end

	-- Helper to assign deterministic horizontal geometry on local mock widgets
	local function setBoxX(w, left, width)
		w:SetWidth(width)
		w.GetLeft = function() return left end
		w.GetRight = function() return left + width end
	end

	local function snapshotKeys(tbl)
		local out = {}
		for k in pairs(tbl) do out[k] = true end
		return out
	end

	local function checkNoNewKeys(tbl, before, label)
		for k in pairs(tbl) do
			check(before[k] == true, label .. " must not be mutated with new field '" .. tostring(k) .. "'")
		end
	end

	-- 8B. Placement 1: SpellBookProfessionFrame (Enchanting vs non-Enchanting, General tab hide, zero overlap)
	local sbFrame = makeWidget("Frame", "SpellBookFrame", UIParent)
	sbFrame:SetSize(550, 525)
	sbFrame:Show()

	local sbProf = makeWidget("Frame", "SpellBookProfessionFrame", sbFrame)
	setBoxX(sbProf, 200, 500)
	sbProf:SetHeight(420)
	sbProf:Show()

	local p1Frame = makeWidget("Frame", "PrimaryProfession1", sbProf)
	setBoxX(p1Frame, 210, 480)
	p1Frame:SetHeight(100)
	p1Frame:Show()

	local topSpellBtn = makeWidget("Button", "PrimaryProfession1SpellButtonTop", p1Frame)
	setBoxX(topSpellBtn, 440, 37)
	topSpellBtn:SetHeight(37)
	topSpellBtn.GetID = function() return 1 end
	topSpellBtn.spellString = topSpellBtn:CreateFontString(nil, "OVERLAY")
	topSpellBtn.spellString:SetText("Enchanting")
	setBoxX(topSpellBtn.spellString, 483, 86)
	p1Frame.SpellButtonTop = topSpellBtn

	local botSpellBtn = makeWidget("Button", "PrimaryProfession1SpellButtonBottom", p1Frame)
	setBoxX(botSpellBtn, 440, 37)
	botSpellBtn:SetHeight(37)
	botSpellBtn.GetID = function() return 2 end
	botSpellBtn.spellString = botSpellBtn:CreateFontString(nil, "OVERLAY")
	botSpellBtn.spellString:SetText("Disenchant")
	setBoxX(botSpellBtn.spellString, 483, 86)
	p1Frame.SpellButtonBottom = botSpellBtn

	local p2Frame = makeWidget("Frame", "PrimaryProfession2", sbProf)
	setBoxX(p2Frame, 210, 480)
	p2Frame:SetHeight(100)
	p2Frame:Show()

	_G.SpellBookFrame = sbFrame
	_G.SpellBookProfessionFrame = sbProf
	_G.PrimaryProfession1 = p1Frame
	_G.PrimaryProfession2 = p2Frame
	_G.SpellBook_UpdateProfessions = function() end
	_G.SpellBookFrame_Update = function() end

	local sbProfKeysBefore = snapshotKeys(sbProf)
	local p1KeysBefore = snapshotKeys(p1Frame)
	local p2KeysBefore = snapshotKeys(p2Frame)

	-- Without Enchanting (host_fixture default is Leatherworking + Tailoring): button stays hidden
	DH.RefreshProfessionButtons()
	local stNoEnch = DH.GetState()
	check(stNoEnch.profBookShown == false,
		"Spellbook launcher stays hidden when player does not know Enchanting")

	-- With Enchanting (skillLine 333) + Disenchant (13262) in PrimaryProfession1
	_G.GetProfessions = function() return 1, 2, nil, nil, nil, nil end
	_G.GetProfessionInfo = function(idx)
		if idx == 1 then return "Enchanting", 136244, 300, 300, 2, 10, 333 end
		if idx == 2 then return "Tailoring", 136249, 300, 300, 1, 12, 197 end
	end
	_G.GetSpellBookItemInfo = function(slot, bookType)
		if slot == 11 then return "SPELL", 7411 end
		if slot == 12 then return "SPELL", 13262 end
	end

	-- Trigger via hooked SpellBook_UpdateProfessions
	_G.SpellBook_UpdateProfessions()
	local stEnch = DH.GetState()
	check(stEnch.profBookShown == true and stEnch.profBookBtn ~= nil,
		"Spellbook launcher appears when Enchanting + Disenchant are learned")
	check(stEnch.profBookBtn:GetWidth() == 30 and stEnch.profBookBtn:GetHeight() == 30,
		"Spellbook launcher button is 30x30")
	check(stEnch.profBookBtn:GetParent() == p1Frame and stEnch.profBookBtn:GetAttribute("type") == nil,
		"Spellbook launcher is a non-secure Button parented to PrimaryProfession1")

	-- Verify ZERO overlap with spellString (483..569) and ZERO overhang past SpellBookProfessionFrame (200..700)
	local ptAnchor, ptRel, ptRelAnchor, ptX = stEnch.profBookBtn:GetPoint(1)
	check(ptRel == botSpellBtn and ptAnchor == "LEFT" and ptRelAnchor == "RIGHT",
		"Wide Spellbook places launcher right of Disenchant button (got " .. tostring(ptAnchor) .. " -> " .. tostring(ptRelAnchor) .. ")")
	local renderedLeft = botSpellBtn:GetRight() + (ptX or 0)
	local renderedRight = renderedLeft + stEnch.profBookBtn:GetWidth()
	local labelRight = botSpellBtn.spellString:GetRight()
	check(renderedLeft >= labelRight + 4 and renderedRight <= sbProf:GetRight() - 4,
		string.format("Spellbook launcher clears spellString (left=%d >= %d) and stays inside frame (right=%d <= %d)",
			renderedLeft, labelRight + 4, renderedRight, sbProf:GetRight() - 4))

	-- Tight right border flips launcher cleanly to the LEFT of botSpellBtn with zero overhang
	setBoxX(sbProf, 200, 390) -- right=590 -> 569+8+30=607 > 582
	setBoxX(p1Frame, 210, 370) -- right=580
	DH.RefreshProfessionButtons()
	local tAnchor, tRel, tRelAnchor, tX = stEnch.profBookBtn:GetPoint(1)
	check(tAnchor == "RIGHT" and tRel == botSpellBtn and tRelAnchor == "LEFT" and (tX or 0) <= -6,
		"Tight Spellbook border flips launcher to LEFT of Disenchant button to avoid overhang")
	local tightRight = botSpellBtn:GetLeft() + (tX or 0)
	local tightLeft = tightRight - stEnch.profBookBtn:GetWidth()
	check(tightLeft >= p1Frame:GetLeft() + 4 and tightRight <= botSpellBtn:GetLeft() - 4,
		"Left-flipped Spellbook launcher fits cleanly inside bounds without overlapping Disenchant icon")
	setBoxX(sbProf, 200, 500)
	setBoxX(p1Frame, 210, 480)
	DH.RefreshProfessionButtons()

	-- Blizzard frames must have zero injected fields
	checkNoNewKeys(sbProf, sbProfKeysBefore, "SpellBookProfessionFrame")
	checkNoNewKeys(p1Frame, p1KeysBefore, "PrimaryProfession1")
	checkNoNewKeys(p2Frame, p2KeysBefore, "PrimaryProfession2")

	-- Switching Spellbook to General tab hides SpellBookProfessionFrame -> profBookBtn hides even while botSpellBtn._shown stays true
	sbProf:Hide()
	_G.SpellBookFrame_Update()
	check(botSpellBtn:IsShown() == true and DH.GetState().profBookShown == false,
		"Switching to General spellbook tab hides profBookBtn cleanly")
	sbProf:Show()
	check(DH.GetState().profBookShown == true,
		"Returning to Professions spellbook tab shows profBookBtn again")

	-- Hiding spell button itself also hides profBookBtn
	botSpellBtn:Hide()
	DH.RefreshProfessionButtons()
	check(DH.GetState().profBookShown == false,
		"Hidden Disenchant spell button hides profBookBtn")
	botSpellBtn:Show()
	DH.RefreshProfessionButtons()
	check(DH.GetState().profBookShown == true,
		"Visible Disenchant spell button restores profBookBtn")

	-- Exact Tooltip text & click toggle on Spellbook launcher
	GameTooltip:ClearLines()
	stEnch.profBookBtn:GetScript("OnEnter")(stEnch.profBookBtn)
	check(GameTooltip._lines[1] == "Disenchant Helper"
		and GameTooltip._lines[2] == "Scan bag gear and queue greens/blues for continuous 1-click Disenchanting."
		and GameTooltip._lines[3] == "Click to open or close Disenchant Helper.",
		"Launcher tooltip matches exact title/body/footer copy")
	stEnch.profBookBtn:GetScript("OnLeave")(stEnch.profBookBtn)

	DH.Hide()
	stEnch.profBookBtn:Click("LeftButton")
	check(DH.GetState().shown == true, "Clicking Spellbook launcher opens Disenchant Helper")
	stEnch.profBookBtn:Click("LeftButton")
	check(DH.GetState().shown == false, "Clicking Spellbook launcher again closes Disenchant Helper")

	-- 8C. Placement 2: CraftFrame, TradeSkillFrame & ProfessionsFrame (Enchanting vs Alchemy/Beast Training)
	local craftF = makeWidget("Frame", "CraftFrame", UIParent)
	craftF.CloseButton = makeWidget("Button", "CraftFrameCloseButton", craftF)
	craftF:Hide()
	local tsF = makeWidget("Frame", "TradeSkillFrame", UIParent)
	tsF.CloseButton = makeWidget("Button", "TradeSkillFrameCloseButton", tsF)
	tsF:Hide()
	local profF = makeWidget("Frame", "ProfessionsFrame", UIParent)
	profF.MaximizeMinimize = makeWidget("Button", "ProfessionsFrameMaxMin", profF)
	profF:Hide()

	_G.CraftFrame = craftF
	_G.TradeSkillFrame = tsF
	_G.ProfessionsFrame = profF
	_G.CraftFrame_Update = function() end
	_G.TradeSkillFrame_Update = function() end

	local craftKeysBefore = snapshotKeys(craftF)
	local tsKeysBefore = snapshotKeys(tsF)

	local mockCraftLine = "Enchanting"
	local mockTSLine = "Alchemy"
	local mockBaseProf = nil
	_G.GetCraftDisplaySkillLine = function() return mockCraftLine, 300, 300 end
	_G.GetTradeSkillLine = function() return mockTSLine, 300, 300 end
	_G.C_TradeSkillUI = {
		GetBaseProfessionInfo = function() return mockBaseProf end,
		GetAllRecipeIDs = origCTradeSkillUI and origCTradeSkillUI.GetAllRecipeIDs or function() return {} end,
		GetRecipeInfo = origCTradeSkillUI and origCTradeSkillUI.GetRecipeInfo or function() return nil end,
	}

	craftF:Show()
	DH.RefreshProfessionButtons()
	local stCraft = DH.GetState()
	local craftBtn = stCraft.craftWinBtn
	check(stCraft.craftWinShown == true and craftBtn ~= nil and craftBtn:GetParent() == craftF
		and craftBtn:GetWidth() == 28 and craftBtn:GetHeight() == 28,
		"CraftFrame Enchanting shows 28x28 launcher button parented to CraftFrame")
	local cAnc, cRel, cRelAnc, cX, cY = craftBtn:GetPoint(1)
	check(cAnc == "RIGHT" and cRel == craftF.CloseButton and cRelAnc == "LEFT" and cX == -6 and cY == 0,
		"CraftFrame launcher anchors RIGHT -> CloseButton LEFT (-6, 0)")
	checkNoNewKeys(craftF, craftKeysBefore, "CraftFrame")

	-- Beast Training (nil skill line) hides CraftFrame launcher via CraftFrame_Update hook
	mockCraftLine = nil
	_G.CraftFrame_Update()
	check(DH.GetState().craftWinShown == false,
		"CraftFrame hides launcher when skill line is not Enchanting (e.g. Beast Training)")
	mockCraftLine = "Enchanting"
	_G.CraftFrame_Update()
	check(DH.GetState().craftWinShown == true,
		"CraftFrame restores launcher when Enchanting is active again")
	craftF:Hide()
	check(DH.GetState().craftWinShown == false,
		"CraftFrame OnHide hides launcher cleanly")

	-- TradeSkillFrame: Alchemy stays hidden, Enchanting shows separate per-frame button (zero SetParent)
	tsF:Show()
	DH.RefreshProfessionButtons()
	check(DH.GetState().craftWinShown == false,
		"TradeSkillFrame Alchemy keeps launcher hidden")
	mockTSLine = "Enchanting"
	_G.TradeSkillFrame_Update()
	local stTS = DH.GetState()
	check(stTS.craftWinShown == true and stTS.craftWinBtn ~= nil and stTS.craftWinBtn ~= craftBtn
		and stTS.craftWinBtn:GetParent() == tsF,
		"TradeSkillFrame Enchanting uses its own per-frame launcher button without SetParent")
	mockTSLine = "Alchemy"
	_G.TradeSkillFrame_Update()
	check(DH.GetState().craftWinShown == false,
		"Switching TradeSkillFrame from Enchanting to Alchemy hides launcher immediately")
	checkNoNewKeys(tsF, tsKeysBefore, "TradeSkillFrame")
	tsF:Hide()

	-- ProfessionsFrame: C_TradeSkillUI.GetBaseProfessionInfo().professionID == 333 vs 171
	mockBaseProf = { professionID = 333, professionName = "Enchanting" }
	profF:Show()
	DH.RefreshProfessionButtons()
	local stPF = DH.GetState()
	check(stPF.craftWinShown == true and stPF.craftWinBtn ~= nil and stPF.craftWinBtn:GetParent() == profF,
		"ProfessionsFrame shows launcher when professionID == 333")
	local pfAnc, pfRel, pfRelAnc, pfX = stPF.craftWinBtn:GetPoint(1)
	check(pfAnc == "RIGHT" and pfRel == profF.MaximizeMinimize and pfRelAnc == "LEFT" and pfX == -6,
		"ProfessionsFrame launcher anchors left of MaximizeMinimize (-6, 0)")
	mockBaseProf = { professionID = 171, professionName = "Alchemy" }
	DH.RefreshProfessionButtons()
	check(DH.GetState().craftWinShown == false,
		"ProfessionsFrame hides launcher when professionID changes to Alchemy (171)")
	profF:Hide()
	mockBaseProf = nil

	-- Click toggles DisenchantHelper from CraftFrame launcher
	mockCraftLine = "Enchanting"
	craftF:Show()
	DH.RefreshProfessionButtons()
	DH.Hide()
	craftBtn:Click("LeftButton")
	check(DH.GetState().shown == true, "Clicking CraftFrame launcher opens Disenchant Helper")
	craftBtn:Click("LeftButton")
	check(DH.GetState().shown == false, "Clicking CraftFrame launcher again closes Disenchant Helper")

	-- 8D. Skin & Mode Repaint (Goblin, Standard Dark, Standard Light with always-white star)
	Theme.SetSkin("goblin", true)
	local expectedGoblinTex = Theme.GetSkinAsset("goblin", "de_btn")
	check(stEnch.profBookBtn.skinArt:IsShown() == true
		and stEnch.profBookBtn.skinArt:GetTexture() == expectedGoblinTex
		and stEnch.profBookBtn.iconTex:IsShown() == false,
		"Goblin skin renders de_btn skinArt and hides standard star icon on Spellbook launcher")
	check(craftBtn.skinArt:IsShown() == true
		and craftBtn.skinArt:GetTexture() == expectedGoblinTex
		and craftBtn.iconTex:IsShown() == false,
		"Goblin skin renders de_btn skinArt on CraftFrame launcher")

	Theme.SetSkin("standard", true)
	Theme.SetMode("dark")
	check(stEnch.profBookBtn.skinArt:IsShown() == false and stEnch.profBookBtn.iconTex:IsShown() == true,
		"Standard Dark renders purple pill + star icon on Spellbook launcher")
	local darkStar = stEnch.profBookBtn.iconTex._vertexColor
	check(darkStar and darkStar[1] == 1 and darkStar[2] == 1 and darkStar[3] == 1,
		"Standard Dark star icon stays pure white {1,1,1,1}")
	approx(stEnch.profBookBtn._fillColor[1], 0.36, 0.001, "Standard Dark purple fill R=0.36")
	approx(stEnch.profBookBtn._fillColor[2], 0.22, 0.001, "Standard Dark purple fill G=0.22")
	approx(stEnch.profBookBtn._fillColor[3], 0.66, 0.001, "Standard Dark purple fill B=0.66")

	Theme.SetMode("light")
	check(stEnch.profBookBtn.skinArt:IsShown() == false and stEnch.profBookBtn.iconTex:IsShown() == true,
		"Standard Light renders purple pill + star icon on Spellbook launcher")
	local lightStar = stEnch.profBookBtn.iconTex._vertexColor
	check(lightStar and lightStar[1] == 1 and lightStar[2] == 1 and lightStar[3] == 1,
		"Standard Light star icon stays pure white {1,1,1,1} (never black pal.textOnAccent)")
	local craftLightStar = craftBtn.iconTex._vertexColor
	check(craftLightStar and craftLightStar[1] == 1 and craftLightStar[2] == 1 and craftLightStar[3] == 1,
		"Standard Light CraftFrame star icon also stays pure white {1,1,1,1}")
	approx(stEnch.profBookBtn._fillColor[1], 0.34, 0.001, "Standard Light purple fill R=0.34")
	approx(stEnch.profBookBtn._fillColor[2], 0.20, 0.001, "Standard Light purple fill G=0.20")
	approx(stEnch.profBookBtn._fillColor[3], 0.64, 0.001, "Standard Light purple fill B=0.64")

	-- 8E. Combat-lockdown deferral for profession/craft button positioning -> PLAYER_REGEN_ENABLED
	sbProf:Hide()
	craftF:Hide()
	DH.RefreshProfessionButtons()
	check(DH.GetState().profBookShown == false and DH.GetState().craftWinShown == false,
		"Both launchers start hidden before combat deferral test")

	inCombatFlag = true
	sbProf:Show()
	craftF:Show()
	local combatRes = DH.RefreshProfessionButtons()
	local stDef = DH.GetState()
	check(combatRes == false and stDef.pendingButtonsRefresh == true
		and stDef.profBookShown == false and stDef.craftWinShown == false,
		"RefreshProfessionButtons defers cleanly during combat lockdown (pendingButtonsRefresh=true)")

	inCombatFlag = false
	stDef.eventFrame:GetScript("OnEvent")(stDef.eventFrame, "PLAYER_REGEN_ENABLED")
	local stFlushed = DH.GetState()
	check(stFlushed.pendingButtonsRefresh == false and stFlushed.profBookShown == true and stFlushed.craftWinShown == true,
		"PLAYER_REGEN_ENABLED flushes pendingButtonsRefresh and shows both launchers")

	-- 8F. WoW Forever 16001 ProfessionsFrame.BookPage live /fstack hierarchy & FrameLevel fix
	do
		local origProfBookUpdate = _G.ProfessionsBookFrame_Update
		local origEventRegistry = _G.EventRegistry
		sbProf:Hide()
		craftF:Hide()
		tsF:Hide()
		profF:Hide()

		-- Mock EventRegistry supporting RegisterCallback / TriggerEvent
		local erCallbacks = {}
		_G.EventRegistry = {
			RegisterCallback = function(_, eventName, fn, owner)
				erCallbacks[eventName] = erCallbacks[eventName] or {}
				erCallbacks[eventName][#erCallbacks[eventName] + 1] = { fn = fn, owner = owner }
			end,
			TriggerEvent = function(_, eventName, ...)
				for _, rec in ipairs(erCallbacks[eventName] or {}) do
					rec.fn(rec.owner, ...)
				end
			end,
		}
		_G.ProfessionsBookFrame_Update = function() end

		-- Build exact Forever 16001 hierarchy:
		-- ProfessionsFrame (1) -> BookPage (100) -> ProfessionsContentFrame (101)
		--   -> PrimaryProfession1 (102) -> SpellButton1 ("Enchanting", 103) & SpellButton2 ("Disenchant", 103)
		local fProf = makeWidget("Frame", "ProfessionsFrame", UIParent)
		fProf:SetFrameLevel(1)
		fProf.GetFrameStrata = function() return "HIGH" end
		fProf.MaximizeMinimize = makeWidget("Button", "ForeverProfMaxMin", fProf)
		fProf.MaximizeMinimize:SetFrameLevel(10)
		setBoxX(fProf, 100, 680)
		fProf:SetHeight(560)
		fProf:Hide()

		local bookPage = makeWidget("Frame", nil, fProf)
		bookPage:SetFrameLevel(100)
		bookPage.GetFrameStrata = function() return "HIGH" end
		setBoxX(bookPage, 110, 660)
		bookPage:SetHeight(500)
		bookPage:Hide()
		fProf.BookPage = bookPage

		local contentFrame = makeWidget("Frame", nil, bookPage)
		contentFrame:SetFrameLevel(101)
		setBoxX(contentFrame, 120, 640)
		contentFrame:SetHeight(480)
		contentFrame:Show()
		bookPage.ProfessionsContentFrame = contentFrame

		local fp1 = makeWidget("Frame", nil, contentFrame)
		fp1:SetFrameLevel(102)
		setBoxX(fp1, 130, 620)
		fp1:SetHeight(120)
		fp1:Show()
		fp1.professionName = fp1:CreateFontString(nil, "OVERLAY")
		fp1.professionName:SetText("Enchanting")
		contentFrame.PrimaryProfession1 = fp1

		local sb1 = makeWidget("Button", nil, fp1)
		sb1:SetFrameLevel(103)
		setBoxX(sb1, 350, 37)
		sb1:SetHeight(37)
		sb1.GetID = function() return 1 end
		sb1.spellID = 7411
		sb1.spellString = sb1:CreateFontString(nil, "OVERLAY")
		sb1.spellString:SetText("Enchanting")
		setBoxX(sb1.spellString, 393, 76)
		fp1.SpellButton1 = sb1

		local sb2 = makeWidget("Button", nil, fp1)
		sb2:SetFrameLevel(103)
		setBoxX(sb2, 350, 37)
		sb2:SetHeight(37)
		sb2.GetID = function() return 2 end
		sb2.spellID = 13262
		sb2.spellString = sb2:CreateFontString(nil, "OVERLAY")
		sb2.spellString:SetText("Disenchant")
		setBoxX(sb2.spellString, 393, 84)
		fp1.SpellButton2 = sb2

		local fp2 = makeWidget("Frame", nil, contentFrame)
		fp2:SetFrameLevel(102)
		setBoxX(fp2, 130, 620)
		fp2:SetHeight(120)
		fp2:Show()
		contentFrame.PrimaryProfession2 = fp2

		local craftingPage = makeWidget("Frame", nil, fProf)
		craftingPage:SetFrameLevel(100)
		craftingPage:Hide()
		fProf.CraftingPage = craftingPage

		local fProfKeys = snapshotKeys(fProf)
		local bookKeys = snapshotKeys(bookPage)
		local contentKeys = snapshotKeys(contentFrame)
		local fp1Keys = snapshotKeys(fp1)
		local fp2Keys = snapshotKeys(fp2)

		_G.ProfessionsFrame = fProf
		mockBaseProf = { professionID = 333, professionName = "Enchanting" }

		-- ADDON_LOADED ("Blizzard_Professions") + PLAYER_ENTERING_WORLD install BookPage & EventRegistry hooks
		local evF = DH.GetState().eventFrame
		evF:GetScript("OnEvent")(evF, "ADDON_LOADED", "Blizzard_Professions")
		evF:GetScript("OnEvent")(evF, "PLAYER_ENTERING_WORLD")
		check(erCallbacks["ProfessionsBookFrame.Show"] ~= nil and #erCallbacks["ProfessionsBookFrame.Show"] == 1
			and erCallbacks["ProfessionsBookFrame.Hide"] ~= nil and #erCallbacks["ProfessionsBookFrame.Hide"] == 1,
			"EventRegistry registers ProfessionsBookFrame.Show and ProfessionsBookFrame.Hide once cleanly")

		-- Show ProfessionsFrame + BookPage (triggers hooked OnShow!)
		fProf:Show()
		bookPage:Show()

		local stForever = DH.GetState()
		local fBtn = stForever.profBookBtn
		check(stForever.profBookShown == true and fBtn ~= nil,
			"Forever 16001 ProfessionsFrame.BookPage shows Disenchant Helper launcher beside Disenchant")
		check(fBtn:GetParent() == fp1 and fBtn:GetAttribute("type") == nil,
			"Forever 16001 launcher is a non-secure Button parented to PrimaryProfession1")
		check(fBtn:GetFrameLevel() >= 108,
			"Forever 16001 launcher frameLevel (" .. tostring(fBtn:GetFrameLevel()) .. ") is >= 108 (above BookPage 100 / SpellButton2 103)")

		-- Verify SetFrameStrata propagates BookPage strata
		local capturedStrata = nil
		local origSetStrata = fBtn.SetFrameStrata
		fBtn.SetFrameStrata = function(self, s)
			capturedStrata = s
			if origSetStrata then return origSetStrata(self, s) end
		end
		_G.ProfessionsBookFrame_Update()
		check(capturedStrata == "HIGH",
			"Forever 16001 launcher propagates BookPage strata ('HIGH'), got " .. tostring(capturedStrata))
		fBtn.SetFrameStrata = origSetStrata

		-- Verify clean anchoring right of Disenchant (350+37=387, spellString 393..477, gap 8 -> left >= 485, inside fp1 130..750)
		local fAnc, fRel, fRelAnc, fX = fBtn:GetPoint(1)
		check(fAnc == "LEFT" and fRel == sb2 and fRelAnc == "RIGHT",
			"Forever 16001 launcher anchors LEFT -> SpellButton2 RIGHT (got " .. tostring(fAnc) .. " -> " .. tostring(fRelAnc) .. ")")
		local fRenderedL = sb2:GetRight() + (fX or 0)
		local fRenderedR = fRenderedL + fBtn:GetWidth()
		check(fRenderedL >= sb2.spellString:GetRight() + 8 and fRenderedR <= fp1:GetRight() - 8,
			string.format("Forever 16001 launcher clears Disenchant label (left=%d >= %d) and fits inside PrimaryProfession1 (right=%d <= %d)",
				fRenderedL, sb2.spellString:GetRight() + 8, fRenderedR, fp1:GetRight() - 8))

		-- CRITICAL: While BookPage is visible, Craft-window titlebar button on ProfessionsFrame MUST stay hidden!
		check(stForever.craftWinShown == false,
			"ProfessionsFrame Craft titlebar button stays hidden while BookPage overview is visible")

		-- Zero injected fields on Blizzard frames
		checkNoNewKeys(fProf, fProfKeys, "Forever ProfessionsFrame")
		checkNoNewKeys(bookPage, bookKeys, "Forever ProfessionsFrame.BookPage")
		checkNoNewKeys(contentFrame, contentKeys, "Forever ProfessionsContentFrame")
		checkNoNewKeys(fp1, fp1Keys, "Forever PrimaryProfession1")
		checkNoNewKeys(fp2, fp2Keys, "Forever PrimaryProfession2")

		-- Switch from BookPage to Enchanting CraftingPage: BookPage OnHide hides profBookBtn, CraftingPage shows titlebar btn
		bookPage:Hide()
		craftingPage:Show()
		local stCraftPage = DH.GetState()
		check(stCraftPage.profBookShown == false and stCraftPage.craftWinShown == true,
			"Switching BookPage -> Enchanting CraftingPage hides BookPage icon and shows Craft titlebar icon")

		-- Switch CraftingPage to non-Enchanting (Alchemy 171): both buttons hidden
		mockBaseProf = { professionID = 171, professionName = "Alchemy" }
		evF:GetScript("OnEvent")(evF, "TRADE_SKILL_DATA_SOURCE_CHANGED")
		local stAlchPage = DH.GetState()
		check(stAlchPage.profBookShown == false and stAlchPage.craftWinShown == false,
			"Switching CraftingPage to Alchemy (171) hides both BookPage and Craft titlebar buttons")

		-- Switch back to BookPage via OnShow & EventRegistry: profBookBtn returns at level >= 108, craftWin stays hidden
		craftingPage:Hide()
		bookPage:Show()
		_G.EventRegistry:TriggerEvent("ProfessionsBookFrame.Show")
		local stBackBook = DH.GetState()
		check(stBackBook.profBookShown == true and stBackBook.profBookBtn:GetFrameLevel() >= 108 and stBackBook.craftWinShown == false,
			"Returning to BookPage restores launcher at level >= 108 and keeps Craft titlebar button hidden")

		-- 0-profession early return when GetProfessions() returns nil, nil
		local prevGetProfs = _G.GetProfessions
		local prevSpellID = sb2.spellID
		sb2.spellID = nil -- force label text detection
		_G.GetProfessions = function() return nil, nil end
		DH.RefreshProfessionButtons()
		check(DH.GetState().profBookShown == false,
			"0-profession GetProfessions() == (nil, nil) resolves API and early-returns with profBookShown=false")

		-- Safe visible-slot fallback when GetProfessions() API is unavailable + secret spellString guard
		_G.GetProfessions = nil
		DH.RefreshProfessionButtons()
		check(DH.GetState().profBookShown == true and DH.GetState().profBookBtn:GetFrameLevel() >= 108,
			"Visible-slot fallback finds Disenchant via spellString when GetProfessions API is unavailable")

		-- Secret value on spellString:GetText() is safely ignored without throwing
		_G.issecretvalue = function(v) return v == "SECRET_SPELL_TEXT" end
		sb2.spellString:SetText("SECRET_SPELL_TEXT")
		local prevGetSBInfo = _G.GetSpellBookItemInfo
		_G.GetSpellBookItemInfo = nil
		DH.RefreshProfessionButtons()
		check(DH.GetState().profBookShown == false,
			"Secret spellString text on BookPage button is safely guarded without error")
		sb2.spellID = prevSpellID
		sb2.spellString:SetText("Disenchant")
		_G.GetSpellBookItemInfo = prevGetSBInfo
		_G.GetProfessions = prevGetProfs
		_G.issecretvalue = origIsSecretValue
		DH.RefreshProfessionButtons()
		check(DH.GetState().profBookShown == true,
			"Launcher recovers cleanly after secret sentinel clears")

		-- Closing ProfessionsFrame hides BookPage launcher even if BookPage._shown remains true
		fProf:Hide()
		check(bookPage:IsShown() == true and DH.GetState().profBookShown == false,
			"Hiding ProfessionsFrame hides BookPage launcher even while BookPage._shown stays true")

		bookPage:Hide()
		craftingPage:Hide()
		mockBaseProf = nil
		_G.EventRegistry = origEventRegistry
		_G.ProfessionsBookFrame_Update = origProfBookUpdate
	end

	-- 8G. Disenchant Helper Smart Spawning Beside ProfessionsFrame + Saved Position Persistence
	do
		ns.Window.ClearSavedPosition(nil)
		DH.Hide()
		inCombatFlag = false
		local mockProfSpawn = makeWidget("Frame", "ProfessionsFrame", UIParent)
		setBoxX(mockProfSpawn, 100, 600) -- left=100, right=700, fits DH (496w + 12 gap = 1208 <= 1920)
		mockProfSpawn:SetHeight(600)
		mockProfSpawn:Show()
		_G.ProfessionsFrame = mockProfSpawn
		_G.CraftFrame = nil
		_G.TradeSkillFrame = nil
		_G.SpellBookFrame = nil

		check(DH.Show() == true, "DisenchantHelper.Show() opens cleanly for spawn/persistence check")
		local dhFrame = DH.GetState().frame
		check(dhFrame ~= nil and dhFrame.header ~= nil, "DisenchantHelper frame and draggable header exist")
		local pt1, rel1, rpt1, x1, y1 = dhFrame:GetPoint(1)
		check(pt1 == "TOPLEFT" and rel1 == mockProfSpawn and rpt1 == "TOPRIGHT" and x1 == 12 and y1 == 0,
			string.format("DisenchantHelper smart-spawns beside open ProfessionsFrame when no saved position exists (got %s -> %s, x=%s)",
				tostring(pt1), tostring(rpt1), tostring(x1)))

		-- Simulate user dragging DisenchantHelper header to custom screen position
		check(dhFrame.dockModeBtn ~= nil and ns.Window.GetMode("disenchant_helper", "snap") == "snap",
			"DisenchantHelper starts in Snap mode with dockModeBtn exposed")
		local origGetLeft, origGetTop = dhFrame.GetLeft, dhFrame.GetTop
		dhFrame.GetLeft = function() return 410 end
		dhFrame.GetTop = function() return 760 end
		dhFrame.header:GetScript("OnDragStart")(dhFrame.header)
		dhFrame.header:GetScript("OnDragStop")(dhFrame.header)
		check(ns.Window.GetMode("disenchant_helper", "snap") == "free"
			and ns.Window.HasSavedPosition("disenchant_helper")
			and MerchantMasterDB.windowPositions
			and MerchantMasterDB.windowPositions.disenchant_helper
			and MerchantMasterDB.windowPositions.disenchant_helper.x == 410
			and MerchantMasterDB.windowPositions.disenchant_helper.y == 760,
			"Dragging DisenchantHelper from Snap switches to Free and saves disenchant_helper position")

		-- Hide + Show in Free mode restores saved coordinates instead of snapping to ProfessionsFrame or CENTER
		DH.Hide()
		DH.Show()
		local rpt, rrel, rrp, rx, ry = dhFrame:GetPoint(1)
		check(rpt == "TOPLEFT" and rrel == UIParent and rrp == "BOTTOMLEFT"
			and math.abs((rx or 0) - 410) < 1 and math.abs((ry or 0) - 760) < 1,
			string.format("DisenchantHelper restores saved Free position across Hide/Show (got %s -> %s %s,%s)",
				tostring(rpt), tostring(rrp), tostring(rx), tostring(ry)))

		-- Clicking dockModeBtn in Free -> Snap re-docks beside ProfessionsFrame; Snap -> Lock blocks drag
		dhFrame.dockModeBtn:Click("LeftButton")
		check(ns.Window.GetMode("disenchant_helper", "snap") == "snap",
			"Clicking dockModeBtn in Free switches back to Snap")
		local dpt, drel, drp = dhFrame:GetPoint(1)
		check(dpt == "TOPLEFT" and drel == mockProfSpawn and drp == "TOPRIGHT",
			"Switching Free -> Snap immediately re-docks DisenchantHelper beside ProfessionsFrame")

		dhFrame.dockModeBtn:Click("LeftButton")
		check(ns.Window.GetMode("disenchant_helper", "snap") == "lock",
			"Clicking dockModeBtn in Snap switches to Lock")
		dhFrame.GetLeft = function() return 700 end
		dhFrame.header:GetScript("OnDragStart")(dhFrame.header)
		dhFrame.header:GetScript("OnDragStop")(dhFrame.header)
		local lpt, lrel = dhFrame:GetPoint(1)
		check(ns.Window.GetMode("disenchant_helper", "snap") == "lock" and lpt == "TOPLEFT" and lrel == mockProfSpawn,
			"Dragging DisenchantHelper in Lock mode keeps it locked to ProfessionsFrame")

		-- Clearing saved position restores smart default beside ProfessionsFrame
		ns.Window.ClearSavedPosition(nil)
		DH.ApplyPosition()
		local rpt2, rrel2, drp2 = dhFrame:GetPoint(1)
		check(rpt2 == "TOPLEFT" and rrel2 == mockProfSpawn and drp2 == "TOPRIGHT"
			and ns.Window.GetMode("disenchant_helper", "snap") == "snap",
			"Resetting positions returns DisenchantHelper beside ProfessionsFrame in Snap mode")

		dhFrame.GetLeft = origGetLeft
		dhFrame.GetTop = origGetTop
		mockProfSpawn:Hide()
		DH.Hide()
		ns.Window.ClearSavedPosition(nil)
	end

	-- 8H. Enchantment Helper Button Beside Enchant (Forever ProfessionsFrame & Classic CraftFrame)
	;(function()
		local origEHPopups = { _G.StaticPopup1, _G.StaticPopup2, _G.StaticPopup3, _G.StaticPopup4 }
		local origEHPopupBtns = {
			_G.StaticPopup1Button1, _G.StaticPopup2Button1,
			_G.StaticPopup3Button1, _G.StaticPopup4Button1,
		}
		local origNumDialogs = _G.STATICPOPUP_NUMDIALOGS
		local origFindVisible = _G.StaticPopup_FindVisible
		local origForEachShown = _G.StaticPopup_ForEachShownDialog
		local origPopupShow = _G.StaticPopup_Show
		local origPopupHide = _G.StaticPopup_Hide
		local origPopupOnClick = _G.StaticPopup_OnClick
		local origReplaceEnchant = _G.ReplaceEnchant
		local origReplaceTradeSkillEnchant = _G.ReplaceTradeSkillEnchant
		local origReplaceEnchantText = _G.REPLACE_ENCHANT
		local origCTimer = _G.C_Timer
		local origGetTime = _G.GetTime
		local origUnitCastingInfo = _G.UnitCastingInfo
		local origUnitChannelInfo = _G.UnitChannelInfo
		local origCraftCreateBtn = _G.CraftCreateButton
		local origEventRegistryEH = _G.EventRegistry

		local erEHCallbacks = {}
		_G.EventRegistry = {
			RegisterCallback = function(_, eventName, fn, owner)
				erEHCallbacks[eventName] = erEHCallbacks[eventName] or {}
				erEHCallbacks[eventName][#erEHCallbacks[eventName] + 1] = { fn = fn, owner = owner }
			end,
			TriggerEvent = function(_, eventName, ...)
				for _, rec in ipairs(erEHCallbacks[eventName] or {}) do
					rec.fn(rec.owner, ...)
				end
			end,
		}

		sbProf:Hide()
		craftF:Hide()
		tsF:Hide()
		profF:Hide()

		-- Build Forever 16001 ProfessionsFrame + BookPage + CraftingPage footer controls
		local fProfE = makeWidget("Frame", "ProfessionsFrame", UIParent)
		fProfE:SetFrameLevel(1)
		fProfE.GetFrameStrata = function() return "HIGH" end
		fProfE.MaximizeMinimize = makeWidget("Button", "ForeverEHMaxMin", fProfE)
		fProfE.MaximizeMinimize:SetFrameLevel(10)
		setBoxX(fProfE, 100, 680)
		fProfE:SetHeight(560)
		fProfE:Hide()

		local bookE = makeWidget("Frame", nil, fProfE)
		bookE:SetFrameLevel(100)
		bookE:Hide()
		fProfE.BookPage = bookE

		local craftPageE = makeWidget("Frame", nil, fProfE)
		craftPageE:SetFrameLevel(100)
		craftPageE.GetFrameStrata = function() return "HIGH" end
		setBoxX(craftPageE, 110, 660)
		craftPageE:SetHeight(500)
		craftPageE:Hide()
		fProfE.CraftingPage = craftPageE

		local createBtnE = makeWidget("Button", nil, craftPageE)
		createBtnE:SetSize(80, 22)
		createBtnE:SetFrameLevel(105)
		setBoxX(createBtnE, 660, 80)
		createBtnE:Show()
		craftPageE.CreateButton = createBtnE

		local createAllBtnE = makeWidget("Button", nil, craftPageE)
		createAllBtnE:SetSize(80, 22)
		createAllBtnE:SetFrameLevel(105)
		createAllBtnE:Hide()
		craftPageE.CreateAllButton = createAllBtnE

		local multiBoxE = makeWidget("Frame", nil, craftPageE)
		multiBoxE:SetSize(48, 22)
		multiBoxE:SetFrameLevel(105)
		multiBoxE:Hide()
		craftPageE.CreateMultipleInputBox = multiBoxE

		local kProfE = snapshotKeys(fProfE)
		local kPageE = snapshotKeys(craftPageE)
		local kCreateE = snapshotKeys(createBtnE)
		local kAllE = snapshotKeys(createAllBtnE)
		local kMultiE = snapshotKeys(multiBoxE)

		_G.ProfessionsFrame = fProfE
		mockBaseProf = { professionID = 333, professionName = "Enchanting" }

		local createClicks = 0
		local onCreateAction = nil
		createBtnE:SetScript("OnClick", function()
			createClicks = createClicks + 1
			if onCreateAction then onCreateAction() end
		end)

		local castingSpell = nil
		local channelSpell = nil
		_G.UnitCastingInfo = function(unit)
			if unit == "player" then return castingSpell end
			return nil
		end
		_G.UnitChannelInfo = function(unit)
			if unit == "player" then return channelSpell end
			return nil
		end

		local sp1 = makeWidget("Frame", "StaticPopup1", UIParent)
		local sp1Btn = makeWidget("Button", "StaticPopup1Button1", sp1)
		local sp1Clicks = 0
		sp1Btn:SetScript("OnClick", function() sp1Clicks = sp1Clicks + 1 end)
		sp1.GetButton1 = function() return sp1Btn end
		sp1.which = "DELETE_ITEM"
		sp1:Show()

		local sp2 = makeWidget("Frame", "StaticPopup2", UIParent)
		local sp2Btn = makeWidget("Button", "StaticPopup2Button1", sp2)
		local sp2Clicks = 0
		sp2Btn:SetScript("OnClick", function()
			sp2Clicks = sp2Clicks + 1
			sp2:Hide()
		end)
		sp2.GetButton1 = function() return sp2Btn end
		sp2.which = "REPLACE_ENCHANT"
		sp2:Hide()

		local sp3 = makeWidget("Frame", "StaticPopup3", UIParent)
		sp3.which = "REPLACE_ENCHANT"
		sp3:Hide()

		_G.STATICPOPUP_NUMDIALOGS = 4
		_G.StaticPopup1, _G.StaticPopup1Button1 = sp1, sp1Btn
		_G.StaticPopup2, _G.StaticPopup2Button1 = sp2, sp2Btn
		_G.StaticPopup3, _G.StaticPopup3Button1 = sp3, nil
		_G.StaticPopup4, _G.StaticPopup4Button1 = nil, nil

		local replaceApiCalls = 0
		local replaceTSApiCalls = 0
		local popupOnClickCalls = 0
		local hidePopupCalls = {}
		local pooledDialogs = {}
		local pendingTimers = {}
		local mockTime = 100
		_G.GetTime = function() return mockTime end
		_G.REPLACE_ENCHANT = 'Do you want to replace "%s" with "%s"?'
		_G.ReplaceEnchant = function() replaceApiCalls = replaceApiCalls + 1 end
		_G.ReplaceTradeSkillEnchant = function() replaceTSApiCalls = replaceTSApiCalls + 1 end
		_G.C_Timer = {
			After = function(_, fn)
				pendingTimers[#pendingTimers + 1] = fn
			end,
		}
		_G.StaticPopup_ForEachShownDialog = function(visitor)
			for _, d in ipairs(pooledDialogs) do
				if d and d:IsShown() then
					visitor(d)
				end
			end
		end
		_G.StaticPopup_OnClick = nil
		_G.StaticPopup_Show = function(which, textArg1, textArg2, data, insertedFrame)
			for _, d in ipairs({ sp2, sp3 }) do
				if d and not d:IsShown() then
					d.which = which
					d:Show()
					return d
				end
			end
			return sp2
		end
		_G.StaticPopup_Hide = function(which)
			hidePopupCalls[#hidePopupCalls + 1] = which
			for _, d in ipairs({ sp1, sp2, sp3 }) do
				if d and d:IsShown() and d.which == which then
					d:Hide()
				end
			end
		end
		_G.StaticPopup_FindVisible = function(which)
			for _, d in ipairs({ sp1, sp2, sp3 }) do
				if d and d:IsShown() and d.which == which then
					return d
				end
			end
			return nil
		end

		local evF = DH.GetState().eventFrame
		evF:GetScript("OnEvent")(evF, "ADDON_LOADED", "Blizzard_Professions")
		fProfE:Show()
		craftPageE:Show()
		DH.RefreshProfessionButtons()

		local stEH = DH.GetState()
		local ehBtn = stEH.enchantHelperBtn
		check(stEH.enchantHelperShown == true and ehBtn ~= nil and ns.EnchantHelper ~= nil,
			"Enchantment Helper button shows beside Forever Enchant button and exports ns.EnchantHelper")
		check(ehBtn:GetParent() == craftPageE and ehBtn:GetAttribute("type") == nil
			and ehBtn:GetHeight() == 22 and ehBtn:GetFrameLevel() >= createBtnE:GetFrameLevel() + 5,
			"Enchantment Helper button is a non-secure Button parented to CraftingPage matching 22px height and above CreateButton level")
		local ehAnc, ehRel, ehRelAnc, ehX, ehY = ehBtn:GetPoint(1)
		check(ehAnc == "RIGHT" and ehRel == createBtnE and ehRelAnc == "LEFT" and ehX == -6 and ehY == 0,
			"Enchantment Helper button anchors RIGHT -> CreateButton LEFT (-6, 0)")
		check(ehBtn.label:GetText() == "Auto-Enchant",
			"Enchantment Helper initial label is 'Auto-Enchant'")

		-- Zero new keys on Blizzard frames/controls
		checkNoNewKeys(fProfE, kProfE, "EH ProfessionsFrame")
		checkNoNewKeys(craftPageE, kPageE, "EH CraftingPage")
		checkNoNewKeys(createBtnE, kCreateE, "EH CreateButton")
		checkNoNewKeys(createAllBtnE, kAllE, "EH CreateAllButton")
		checkNoNewKeys(multiBoxE, kMultiE, "EH CreateMultipleInputBox")

		local function flushEHTimers()
			local guard = 0
			while #pendingTimers > 0 do
				guard = guard + 1
				assert(guard < 50, "EH pendingTimers loop")
				local cb = table.remove(pendingTimers, 1)
				if type(cb) == "function" then cb() end
			end
		end

		-- Hides automatically on stackable recipes (CreateAllButton / CreateMultipleInputBox shown)
		createAllBtnE:Show()
		flushEHTimers()
		check(DH.GetState().enchantHelperShown == false,
			"Enchantment Helper hides automatically when CreateAllButton is shown (e.g., Dust to Motes / Wands)")
		createAllBtnE:Hide()
		flushEHTimers()
		check(DH.GetState().enchantHelperShown == true,
			"Enchantment Helper restores when CreateAllButton hides")
		multiBoxE:Show()
		flushEHTimers()
		check(DH.GetState().enchantHelperShown == false,
			"Enchantment Helper hides when CreateMultipleInputBox is shown")
		multiBoxE:Hide()
		flushEHTimers()
		check(DH.GetState().enchantHelperShown == true,
			"Enchantment Helper restores when CreateMultipleInputBox hides")

		-- Hides when switching to BookPage, switching to Alchemy, or closing ProfessionsFrame
		craftPageE:Hide()
		bookE:Show()
		flushEHTimers()
		check(DH.GetState().enchantHelperShown == false,
			"Enchantment Helper hides when switching to ProfessionsFrame.BookPage")
		bookE:Hide()
		craftPageE:Show()
		flushEHTimers()
		check(DH.GetState().enchantHelperShown == true,
			"Enchantment Helper shows when returning to CraftingPage")
		mockBaseProf = { professionID = 171, professionName = "Alchemy" }
		evF:GetScript("OnEvent")(evF, "TRADE_SKILL_DATA_SOURCE_CHANGED")
		flushEHTimers()
		check(DH.GetState().enchantHelperShown == false,
			"Enchantment Helper hides when profession changes to Alchemy (171)")
		mockBaseProf = { professionID = 333, professionName = "Enchanting" }
		evF:GetScript("OnEvent")(evF, "TRADE_SKILL_DATA_SOURCE_CHANGED")
		flushEHTimers()
		check(DH.GetState().enchantHelperShown == true,
			"Enchantment Helper shows again when profession returns to Enchanting (333)")
		fProfE:Hide()
		flushEHTimers()
		check(DH.GetState().enchantHelperShown == false,
			"Enchantment Helper hides when ProfessionsFrame closes")
		fProfE:Show()
		DH.RefreshProfessionButtons()
		flushEHTimers()
		check(DH.GetState().enchantHelperShown == true,
			"Enchantment Helper restores when ProfessionsFrame reopens")

		-- Coalescing check: burst of profession update events schedules only 1 0s timer
		pendingTimers = {}
		evF:GetScript("OnEvent")(evF, "TRADE_SKILL_UPDATE")
		evF:GetScript("OnEvent")(evF, "TRADE_SKILL_LIST_UPDATE")
		evF:GetScript("OnEvent")(evF, "CRAFT_UPDATE")
		check(#pendingTimers == 1,
			"Burst of profession update events coalesces into 1 0s timer (got " .. tostring(#pendingTimers) .. ")")
		flushEHTimers()

		-- Theme repaint compatibility (dark, light, goblin)
		Theme.SetMode("light")
		check(ehBtn.label:GetText() == "Auto-Enchant", "Enchantment Helper survives Light theme repaint")
		Theme.SetSkin("goblin", true)
		check(ehBtn.label:GetText() == "Auto-Enchant", "Enchantment Helper survives Goblin skin repaint")
		Theme.SetSkin("standard", true)
		Theme.SetMode("dark")

		-- 1-click Enchant + synchronous REPLACE_ENCHANT auto-accept (leaving unrelated StaticPopup1 DELETE_ITEM untouched!)
		sp2.which = "REPLACE_ENCHANT"
		sp2:Hide()
		sp1:Show()
		onCreateAction = function()
			sp2.which = "REPLACE_ENCHANT"
			sp2:Show()
		end
		ehBtn:Click("LeftButton")
		check(createClicks == 1 and sp2Clicks == 1 and sp1Clicks == 0 and sp1:IsShown() == true and sp2:IsShown() == false,
			"Clicking Auto-Enchant clicks CreateButton + accepts StaticPopup2 REPLACE_ENCHANT while leaving StaticPopup1 DELETE_ITEM untouched")
		local trigOk, trigReason = DH.TriggerEnchantHelper()
		check(trigOk == true and trigReason == "enchant_and_replace" and createClicks == 2 and sp2Clicks == 2,
			"TriggerEnchantHelper returns ok=true, reason='enchant_and_replace' on synchronous popup")

		-- Fallback path when REPLACE_ENCHANT popup has no clickable button1 -> calls ReplaceEnchant() + StaticPopup_Hide
		onCreateAction = function()
			sp3.which = "REPLACE_ENCHANT"
			sp3:Show()
		end
		local fbOk, fbReason = DH.TriggerEnchantHelper()
		check(fbOk == true and fbReason == "enchant_and_replace" and replaceApiCalls == 1
			and hidePopupCalls[#hidePopupCalls] == "REPLACE_ENCHANT" and sp3:IsShown() == false,
			"Fallback calls ReplaceEnchant() + StaticPopup_Hide('REPLACE_ENCHANT') when button1 is absent")

		-- Safety guard: NEVER auto-confirm BIND_ENCHANT or TRADE_REPLACE_ENCHANT
		sp2.which = "BIND_ENCHANT"
		onCreateAction = function()
			sp2.which = "BIND_ENCHANT"
			sp2:Show()
		end
		local bindOk, bindReason = DH.TriggerEnchantHelper()
		check(bindOk == true and bindReason == "enchant" and sp2Clicks == 2 and replaceApiCalls == 1 and sp2:IsShown() == true,
			"BIND_ENCHANT popup is NEVER auto-confirmed")
		sp2:Hide()

		sp2.which = "TRADE_REPLACE_ENCHANT"
		onCreateAction = function()
			sp2.which = "TRADE_REPLACE_ENCHANT"
			sp2:Show()
		end
		local trdOk, trdReason = DH.TriggerEnchantHelper()
		check(trdOk == true and trdReason == "enchant" and sp2Clicks == 2 and replaceApiCalls == 1 and sp2:IsShown() == true,
			"TRADE_REPLACE_ENCHANT popup is NEVER auto-confirmed")
		sp2:Hide()
		sp2.which = "REPLACE_ENCHANT"
		onCreateAction = nil

		-- Pre-existing REPLACE_ENCHANT popup shows 'Replace' highlight and accepts without double-clicking CreateButton
		local clicksBeforePopup = createClicks
		sp2:Show()
		evF:GetScript("OnEvent")(evF, "REPLACE_ENCHANT")
		check(ehBtn.label:GetText() == "Replace",
			"Visible REPLACE_ENCHANT popup sets button label to 'Replace'")
		local popOk, popReason = DH.TriggerEnchantHelper()
		check(popOk == true and popReason == "accepted_popup" and createClicks == clicksBeforePopup
			and sp2Clicks == 3 and ehBtn.label:GetText() == "Auto-Enchant",
			"Clicking while REPLACE_ENCHANT popup is open accepts popup WITHOUT re-clicking CreateButton and restores 'Auto-Enchant'")

		-- Casting guard blocks spam-clicks cleanly
		castingSpell = "Enchant Chest - Inferior Stamina"
		evF:GetScript("OnEvent")(evF, "UNIT_SPELLCAST_START", "player")
		check(ehBtn.label:GetText() == "Enchanting...",
			"Active cast updates Enchantment Helper label to 'Enchanting...'")
		local castOk, castReason = DH.TriggerEnchantHelper()
		check(castOk == false and castReason == "casting" and createClicks == clicksBeforePopup,
			"Spam-click during active spellcast is blocked cleanly (reason='casting')")
		castingSpell = nil
		evF:GetScript("OnEvent")(evF, "UNIT_SPELLCAST_STOP", "player")
		check(ehBtn.label:GetText() == "Auto-Enchant",
			"Spellcast stop restores label to 'Auto-Enchant'")

		-- Combat lockdown guard
		inCombatFlag = true
		local cbtOk, cbtReason = DH.TriggerEnchantHelper()
		check(cbtOk == false and cbtReason == "in_combat" and createClicks == clicksBeforePopup
			and ehBtn.label:GetText() == "In Combat",
			"Combat lockdown blocks TriggerEnchantHelper cleanly with 'In Combat' label")
		inCombatFlag = false
		evF:GetScript("OnEvent")(evF, "PLAYER_REGEN_ENABLED")
		check(ehBtn.label:GetText() == "Auto-Enchant",
			"PLAYER_REGEN_ENABLED restores Enchantment Helper label to 'Auto-Enchant'")

		-- Disabled CreateButton guard
		createBtnE:SetEnabled(false)
		local disOk, disReason = DH.TriggerEnchantHelper()
		check(disOk == false and disReason == "not_ready" and createClicks == clicksBeforePopup,
			"Disabled CreateButton blocks TriggerEnchantHelper with reason='not_ready'")
		createBtnE:SetEnabled(true)

		fProfE:Hide()
		mockBaseProf = nil

		-- Classic CraftFrame (CraftCreateButton) fallback
		local cfClassic = makeWidget("Frame", "CraftFrame", UIParent)
		cfClassic:SetFrameLevel(5)
		cfClassic.CloseButton = makeWidget("Button", "CraftFrameCloseButton", cfClassic)
		local cfCreateBtn = makeWidget("Button", "CraftCreateButton", cfClassic)
		cfCreateBtn:SetSize(78, 22)
		cfCreateBtn:SetFrameLevel(8)
		local cfClicks = 0
		cfCreateBtn:SetScript("OnClick", function()
			cfClicks = cfClicks + 1
			sp2.which = "REPLACE_ENCHANT"
			sp2:Show()
		end)
		local kCF = snapshotKeys(cfClassic)
		local kCFCreate = snapshotKeys(cfCreateBtn)

		_G.CraftFrame = cfClassic
		_G.CraftCreateButton = cfCreateBtn
		mockCraftLine = "Enchanting"
		cfClassic:Show()
		DH.RefreshProfessionButtons()

		local stCF = DH.GetState()
		local cfEHBtn = stCF.enchantHelperBtn
		check(stCF.enchantHelperShown == true and cfEHBtn ~= nil and cfEHBtn ~= ehBtn
			and cfEHBtn:GetParent() == cfClassic,
			"Classic CraftFrame Enchanting creates its own Enchantment Helper button parented to CraftFrame")
		local cAnc, cRel, cRelAnc, cX = cfEHBtn:GetPoint(1)
		check(cAnc == "RIGHT" and cRel == cfCreateBtn and cRelAnc == "LEFT" and cX == -6,
			"Classic CraftFrame Enchantment Helper anchors RIGHT -> CraftCreateButton LEFT (-6, 0)")
		checkNoNewKeys(cfClassic, kCF, "EH CraftFrame")
		checkNoNewKeys(cfCreateBtn, kCFCreate, "EH CraftCreateButton")

		local cfOk, cfReason = DH.TriggerEnchantHelper()
		check(cfOk == true and cfReason == "enchant_and_replace" and cfClicks == 1 and sp2Clicks == 4,
			"Classic CraftFrame Enchantment Helper triggers CraftCreateButton + accepts REPLACE_ENCHANT")

		cfClassic:Hide()
		sp1:Hide()
		sp2:Hide()
		sp3:Hide()

		-- Expanded Forever 16001 / 11.2+ cases on ProfessionsFrame
		_G.ProfessionsFrame = fProfE
		mockBaseProf = { professionID = 333, professionName = "Enchanting" }
		fProfE:Show()
		craftPageE:Show()
		createAllBtnE:Hide()
		multiBoxE:Hide()
		DH.RefreshProfessionButtons()
		local ehBtn2 = DH.GetState().enchantHelperBtn

		-- Case 1: Pooled dialog without StaticPopup1..4 globals (StaticPopup_ForEachShownDialog + ButtonContainer.Button1 + REPLACE_TRADESKILL_ENCHANT)
		_G.StaticPopup1, _G.StaticPopup2, _G.StaticPopup3, _G.StaticPopup4 = nil, nil, nil, nil
		_G.StaticPopup1Button1, _G.StaticPopup2Button1, _G.StaticPopup3Button1, _G.StaticPopup4Button1 = nil, nil, nil, nil
		local pooledDlg = makeWidget("Frame", nil, UIParent)
		pooledDlg.which = "REPLACE_TRADESKILL_ENCHANT"
		local pooledBtn1 = makeWidget("Button", nil, pooledDlg)
		local pooledClicks = 0
		pooledBtn1:SetScript("OnClick", function()
			pooledClicks = pooledClicks + 1
			pooledDlg:Hide()
		end)
		pooledDlg.ButtonContainer = { Button1 = pooledBtn1 }
		pooledDlg:Hide()
		pooledDialogs = { pooledDlg }

		onCreateAction = function()
			pooledDlg.which = "REPLACE_TRADESKILL_ENCHANT"
			pooledDlg:Show()
		end
		local poolOk, poolReason = DH.TriggerEnchantHelper()
		check(poolOk == true and poolReason == "enchant_and_replace" and pooledClicks == 1 and pooledDlg:IsShown() == false,
			"Pooled dialog via StaticPopup_ForEachShownDialog + ButtonContainer.Button1 + REPLACE_TRADESKILL_ENCHANT accepts in 1 click")
		pooledDialogs = {}

		-- Case 2: Text-match fallback for custom dialog key (GENERIC_CONFIRMATION) while deny-listing BIND/TRADE_REPLACE even with matching text
		local textDlg = makeWidget("Frame", nil, UIParent)
		textDlg.which = "GENERIC_CONFIRMATION"
		textDlg.text = textDlg:CreateFontString(nil, "OVERLAY")
		textDlg.text:SetText('Do you want to replace "Stamina +2" with "Stamina +2"?')
		local textBtn1 = makeWidget("Button", nil, textDlg)
		local textBtnClicks = 0
		textBtn1:SetScript("OnClick", function()
			textBtnClicks = textBtnClicks + 1
			textDlg:Hide()
		end)
		textDlg.GetButton1 = function() return textBtn1 end
		textDlg:Hide()
		pooledDialogs = { textDlg }

		onCreateAction = function()
			textDlg.which = "GENERIC_CONFIRMATION"
			textDlg:Show()
		end
		local txtOk, txtReason = DH.TriggerEnchantHelper()
		check(txtOk == true and txtReason == "enchant_and_replace" and textBtnClicks == 1 and textDlg:IsShown() == false,
			"Localized text-match accepts custom which='GENERIC_CONFIRMATION' replace-enchant prompt")

		for _, forbidWhich in ipairs({ "BIND_ENCHANT", "TRADE_REPLACE_ENCHANT", "DELETE_ITEM" }) do
			onCreateAction = function()
				textDlg.which = forbidWhich
				textDlg:Show()
			end
			local fOk, fReason = DH.TriggerEnchantHelper()
			check(fOk == true and fReason == "enchant" and textBtnClicks == 1 and textDlg:IsShown() == true,
				"Forbidden popup which='" .. forbidWhich .. "' is NEVER auto-confirmed even if text matches")
			textDlg:Hide()
		end

		-- Case 3: StaticPopup_OnClick fallback when button1 has no Click() or fails to close dialog
		local noClickDlg = makeWidget("Frame", nil, UIParent)
		noClickDlg.which = "REPLACE_ENCHANT"
		noClickDlg.button1 = makeWidget("Button", nil, noClickDlg)
		noClickDlg.button1.Click = nil
		noClickDlg:Hide()
		pooledDialogs = { noClickDlg }
		_G.StaticPopup_OnClick = function(dialog, index)
			if index == 1 and dialog == noClickDlg then
				popupOnClickCalls = popupOnClickCalls + 1
				dialog:Hide()
			end
		end
		onCreateAction = function()
			noClickDlg:Show()
		end
		local ocOk, ocReason = DH.TriggerEnchantHelper()
		check(ocOk == true and ocReason == "enchant_and_replace" and popupOnClickCalls == 1 and noClickDlg:IsShown() == false,
			"Fallback calls StaticPopup_OnClick(popup, 1) when button1 has no Click")
		_G.StaticPopup_OnClick = nil
		pooledDialogs = {}

		-- Case 4: Async REPLACE_TRADESKILL_ENCHANT + StaticPopup_Show armed flow, single-use disarm, and StaticPopup_Hide label reset
		_G.StaticPopup1, _G.StaticPopup1Button1 = sp1, sp1Btn
		_G.StaticPopup2, _G.StaticPopup2Button1 = sp2, sp2Btn
		_G.StaticPopup3, _G.StaticPopup3Button1 = sp3, nil
		sp2.which = "REPLACE_TRADESKILL_ENCHANT"
		sp2:Hide()
		onCreateAction = nil -- Click does NOT show popup synchronously
		local armedOk, armedReason = DH.TriggerEnchantHelper()
		check(armedOk == true and armedReason == "enchant" and sp2Clicks == 4,
			"Async Click without immediate popup returns ok=true, reason='enchant' and arms window")

		-- Now async REPLACE_TRADESKILL_ENCHANT fires before StaticPopup is open -> schedules C_Timer.After(0); then StaticPopup_Show opens sp2
		pendingTimers = {}
		evF:GetScript("OnEvent")(evF, "REPLACE_TRADESKILL_ENCHANT", "Stamina +2", "Stamina +2")
		check(#pendingTimers == 1, "Async REPLACE_TRADESKILL_ENCHANT schedules single C_Timer.After(0) when popup opens next")
		_G.StaticPopup_Show("REPLACE_TRADESKILL_ENCHANT", "Stamina +2", "Stamina +2")
		check(sp2Clicks == 5 and sp2:IsShown() == false,
			"Hooked StaticPopup_Show while armed automatically accepts REPLACE_TRADESKILL_ENCHANT popup (sp2Clicks=" .. tostring(sp2Clicks) .. ")")
		if pendingTimers[1] then pendingTimers[1]() end

		-- Armed state is now cleared, so manual StaticPopup_Show does NOT auto-accept and instead highlights 'Replace'
		_G.StaticPopup_Show("REPLACE_ENCHANT", "Stamina +2", "Stamina +2")
		check(sp2Clicks == 5 and sp2:IsShown() == true and ehBtn2.label:GetText() == "Replace",
			"Unarmed manual StaticPopup_Show is NOT auto-accepted and turns button green with 'Replace' label")
		_G.StaticPopup_Hide("REPLACE_ENCHANT")
		check(sp2:IsShown() == false and ehBtn2.label:GetText() == "Auto-Enchant",
			"Hooked StaticPopup_Hide restores button label back to 'Auto-Enchant'")

		-- Case 5: Re-arm + UNIT_SPELLCAST_START disarms armed window
		onCreateAction = nil
		local arm2Ok, arm2Reason = DH.TriggerEnchantHelper()
		check(arm2Ok == true and arm2Reason == "enchant", "Second async trigger arms window")
		castingSpell = "Enchant Chest - Inferior Stamina"
		evF:GetScript("OnEvent")(evF, "UNIT_SPELLCAST_START", "player")
		castingSpell = nil
		_G.StaticPopup_Show("REPLACE_ENCHANT", "Stamina +2", "Stamina +2")
		check(sp2Clicks == 5 and sp2:IsShown() == true and ehBtn2.label:GetText() == "Replace",
			"UNIT_SPELLCAST_START clears armed state so post-cast popup does not fire blindly")
		_G.StaticPopup_Hide("REPLACE_ENCHANT")
		evF:GetScript("OnEvent")(evF, "UNIT_SPELLCAST_STOP", "player")

		-- Case 6: Armed window expires automatically after 2 seconds
		onCreateAction = nil
		local arm3Ok = DH.TriggerEnchantHelper()
		check(arm3Ok == true, "Third async trigger arms window at mockTime=" .. tostring(mockTime))
		mockTime = mockTime + 2.5
		_G.StaticPopup_Show("REPLACE_ENCHANT", "Stamina +2", "Stamina +2")
		check(sp2Clicks == 5 and sp2:IsShown() == true and ehBtn2.label:GetText() == "Replace",
			"Armed auto-accept expires cleanly after 2 seconds without accepting stale popup")
		_G.StaticPopup_Hide("REPLACE_ENCHANT")

		fProfE:Hide()
		sp1:Hide()
		sp2:Hide()
		sp3:Hide()
		_G.StaticPopup1, _G.StaticPopup2, _G.StaticPopup3, _G.StaticPopup4 = origEHPopups[1], origEHPopups[2], origEHPopups[3], origEHPopups[4]
		_G.StaticPopup1Button1, _G.StaticPopup2Button1, _G.StaticPopup3Button1, _G.StaticPopup4Button1 = origEHPopupBtns[1], origEHPopupBtns[2], origEHPopupBtns[3], origEHPopupBtns[4]
		_G.STATICPOPUP_NUMDIALOGS = origNumDialogs
		_G.StaticPopup_FindVisible = origFindVisible
		_G.StaticPopup_ForEachShownDialog = origForEachShown
		_G.StaticPopup_Show = origPopupShow
		_G.StaticPopup_Hide = origPopupHide
		_G.StaticPopup_OnClick = origPopupOnClick
		_G.ReplaceEnchant = origReplaceEnchant
		_G.ReplaceTradeSkillEnchant = origReplaceTradeSkillEnchant
		_G.REPLACE_ENCHANT = origReplaceEnchantText
		_G.C_Timer = origCTimer
		_G.GetTime = origGetTime
		_G.UnitCastingInfo = origUnitCastingInfo
		_G.UnitChannelInfo = origUnitChannelInfo
		_G.CraftCreateButton = origCraftCreateBtn
		_G.EventRegistry = origEventRegistryEH
	end)()

	-- Restore ALL local mocks & theme cleanly
	sbProf:Hide()
	craftF:Hide()
	tsF:Hide()
	profF:Hide()
	_G.SpellBookFrame = origSpellBookFrame
	_G.SpellBookProfessionFrame = origSpellBookProfFrame
	_G.PrimaryProfession1 = origPrimary1
	_G.PrimaryProfession2 = origPrimary2
	_G.SpellBook_UpdateProfessions = origSBUpdateProfs
	_G.SpellBookFrame_Update = origSBFrameUpdate
	_G.CraftFrame = origCraftFrame
	_G.TradeSkillFrame = origTradeSkillFrame
	_G.ProfessionsFrame = origProfessionsFrame
	_G.CraftFrame_Update = origCraftUpdate
	_G.TradeSkillFrame_Update = origTSUpdate
	_G.GetCraftDisplaySkillLine = origGetCraftSkill
	_G.GetTradeSkillLine = origGetTSSkill
	_G.GetProfessions = origGetProfessions
	_G.GetProfessionInfo = origGetProfessionInfo
	_G.GetSpellBookItemInfo = origGetSpellBookItemInfo
	_G.C_TradeSkillUI = origCTradeSkillUI
	_G.InCombatLockdown = origInCombat
	_G.issecretvalue = origIsSecretValue
	Theme.SetSkin(origSkin, true)
	Theme.SetMode(origMode)
	DH.RefreshProfessionButtons()
	DH.Hide()
end

-- 9. Performance Regression: 1 scan per disenchant burst & selective DE cache invalidation
do
	local DH = ns.DisenchantHelper
	local origNumBags = _G.NUM_BAG_SLOTS
	local origContainer = _G.C_Container
	local origBD = ns.GetItemDEBreakdown
	local origGetTime = _G.GetTime
	local origObs = MerchantMasterDB and MerchantMasterDB.deObservations

	local bagContents = {
		[1] = { itemID = OUT_ARMOR_GREEN, stackCount = 1, iconFileID = 132641, hyperlink = "|cff1eff00|Hitem:" .. OUT_ARMOR_GREEN .. "|h[Synthetic Linen Robe]|h|r" },
		[2] = { itemID = OUT_WEAPON_ASTRAL, stackCount = 1, iconFileID = 135274, hyperlink = "|cff1eff00|Hitem:" .. OUT_WEAPON_ASTRAL .. "|h[Synthetic Astral Edge]|h|r" },
	}
	_G.NUM_BAG_SLOTS = 0
	_G.C_Container = {
		GetContainerNumSlots = function(b) return b == 0 and 2 or 0 end,
		GetContainerNumFreeSlots = origContainer and origContainer.GetContainerNumFreeSlots or function() return 10, 0 end,
		GetContainerItemInfo = function(b, s) return (b == 0) and bagContents[s] or nil end,
		GetContainerItemLink = function(b, s) return (b == 0 and bagContents[s]) and bagContents[s].hyperlink or nil end,
	}
	local simT = 5000
	_G.GetTime = function() return simT end

	DH.Show()
	DH.SelectAll()
	local dst = DH.GetState()
	local evWin
	for _, fr in ipairs(frames) do
		if fr._parent == dst.frame and fr._events and fr._events["UNIT_SPELLCAST_SUCCEEDED"] then
			evWin = fr
			break
		end
	end
	check(evWin ~= nil, "8: Found DisenchantHelper window event frame")

	local bdCalls = 0
	ns.GetItemDEBreakdown = function(...)
		bdCalls = bdCalls + 1
		return origBD(...)
	end

	-- UNIT_SPELLCAST_SUCCEEDED must NOT run a full bag/breakdown scan; LOOT_CLOSED scans once; BAG_UPDATE_DELAYED skips duplicate scan
	evWin:GetScript("OnEvent")(evWin, "UNIT_SPELLCAST_SUCCEEDED", "player", "cast-perf-1", 13262)
	check(bdCalls == 0, "8a: UNIT_SPELLCAST_SUCCEEDED runs 0 GetItemDEBreakdown scans (got " .. tostring(bdCalls) .. ")")
	local dstAfterCast = DH.GetState()
	check(dstAfterCast.actionType == nil, "8a: deBtn still disarmed immediately after cast finish before bag update")

	bagContents[1] = nil
	evWin:GetScript("OnEvent")(evWin, "LOOT_CLOSED")
	check(bdCalls == 1, "8b: LOOT_CLOSED scans remaining 1 item once (got bdCalls=" .. tostring(bdCalls) .. ")")

	evWin:GetScript("OnEvent")(evWin, "BAG_UPDATE_DELAYED")
	check(bdCalls == 1, "8c: BAG_UPDATE_DELAYED immediately after LOOT_CLOSED skips redundant breakdown rebuild (bdCalls=" .. tostring(bdCalls) .. ")")

	-- Selective invalidation on RecordDEObservation preserves unrelated cached breakdowns
	ns.GetItemDEBreakdown = origBD
	ns.ClearDECache()
	local bdArmor1 = origBD(OUT_ARMOR_GREEN, nil, true)
	local bdWeapon1 = origBD(OUT_WEAPON_ASTRAL, nil, true)
	check(bdArmor1 ~= nil and bdWeapon1 ~= nil, "8d: Both DE breakdowns cached cleanly")

	MerchantMasterDB.deObservations = nil
	for i = 1, 3 do
		ns.RecordDEObservation(OUT_ARMOR_GREEN, { [10938] = 2 }, { source = "helper" })
	end
	local bdWeapon2 = origBD(OUT_WEAPON_ASTRAL, nil, true)
	local bdArmor2 = origBD(OUT_ARMOR_GREEN, nil, true)
	check(rawequal(bdWeapon1, bdWeapon2),
		"8e: RecordDEObservation preserves cached deBreakdownMemo table for unrelated bucket")
	check(not rawequal(bdArmor1, bdArmor2) and bdArmor2.learnedCasts == 3 and bdArmor2.learnedBlended == true,
		"8e: RecordDEObservation selectively refreshes observed armor item/bucket to learnedCasts=3")

	-- 8f. DisenchantHelper.Show() single-scan on open (hidden -> shown scans bags ONCE, not twice)
	DH.Hide()
	local origScanBags = DH.ScanBags
	local showScanCalls = 0
	DH.ScanBags = function(...)
		showScanCalls = showScanCalls + 1
		return origScanBags(...)
	end
	DH.Show()
	check(showScanCalls == 1,
		"8f: DisenchantHelper.Show() from hidden runs ScanBags once via OnShow (got " .. tostring(showScanCalls) .. ")")

	-- SPELLS_CHANGED / SKILL_LINES_CHANGED while hidden does NOT scan bags or call updateUI
	DH.Hide()
	showScanCalls = 0
	local intEv = DH.GetState().eventFrame
	local dhFrame = DH.GetState().frame
	local origSummarySetText = dhFrame and dhFrame.summaryFs and dhFrame.summaryFs.SetText
	local hiddenUiCalls = 0
	if dhFrame and dhFrame.summaryFs and origSummarySetText then
		dhFrame.summaryFs.SetText = function(self, ...)
			hiddenUiCalls = hiddenUiCalls + 1
			return origSummarySetText(self, ...)
		end
	end
	intEv:GetScript("OnEvent")(intEv, "SPELLS_CHANGED")
	intEv:GetScript("OnEvent")(intEv, "SKILL_LINES_CHANGED")
	if dhFrame and dhFrame.summaryFs and origSummarySetText then
		dhFrame.summaryFs.SetText = origSummarySetText
	end
	check(showScanCalls == 0 and hiddenUiCalls == 0,
		"8f: SPELLS_CHANGED/SKILL_LINES_CHANGED while hidden skip ScanBags and updateUI (scans=" .. tostring(showScanCalls) .. ", ui=" .. tostring(hiddenUiCalls) .. ")")
	DH.ScanBags = origScanBags

	-- 8g. Targeted ns.InvalidateDEItem(itemID), permanent deProfileMemo across ClearDECache, single IsItemDisenchantable, novel AS rounding & edge item 24358
	ns.ClearDECache()
	local prof1 = ns.GetItemDEProfile(OUT_ARMOR_GREEN)
	ns.ClearDECache()
	local prof2 = ns.GetItemDEProfile(OUT_ARMOR_GREEN)
	check(prof1 ~= nil and rawequal(prof1, prof2),
		"8g: ClearDECache preserves static deProfileMemo table reference")

	MerchantMasterDB.deObservations = nil
	ns.ClearDECache()
	local bdInvA1 = origBD(OUT_ARMOR_GREEN, nil, true)
	local bdInvW1 = origBD(OUT_WEAPON_ASTRAL, nil, true)
	check(ns.InvalidateDEItem(OUT_ARMOR_GREEN) == true, "8g: InvalidateDEItem returns true for valid itemID")
	local bdInvW2 = origBD(OUT_WEAPON_ASTRAL, nil, true)
	local bdInvA2 = origBD(OUT_ARMOR_GREEN, nil, true)
	check(rawequal(bdInvW1, bdInvW2),
		"8g: InvalidateDEItem(armor) preserves cached breakdown for unrelated weapon")
	check(not rawequal(bdInvA1, bdInvA2),
		"8g: InvalidateDEItem(armor) invalidates target armor breakdown")
	check(ns.InvalidateDEItem(10940) == true, "8g: InvalidateDEItem(matID) clears breakdown cache cleanly")
	local bdInvW3 = origBD(OUT_WEAPON_ASTRAL, nil, true)
	check(not rawequal(bdInvW2, bdInvW3),
		"8g: InvalidateDEItem(matID) refreshes breakdowns that embed enchanting material names")
	check(ns.InvalidateDEItem(nil) == false and ns.InvalidateDEItem(-5) == false,
		"8g: InvalidateDEItem rejects invalid itemIDs without error")

	-- Single IsItemDisenchantable call on GetItemDEBreakdown miss even with active observations
	ns.RecordDEObservation(OUT_ARMOR_GREEN, { [11083] = 1 }, { arcaneSalvager = true, source = "helper" })
	ns.RecordDEObservation(OUT_ARMOR_GREEN, { [11083] = 1 }, { arcaneSalvager = true, source = "helper" })
	ns.RecordDEObservation(OUT_ARMOR_GREEN, { [11083] = 1 }, { arcaneSalvager = true, source = "helper" })
	ns.ClearDECache()
	local origIsDE = ns.IsItemDisenchantable
	local isDECalls = 0
	ns.IsItemDisenchantable = function(...)
		isDECalls = isDECalls + 1
		return origIsDE(...)
	end
	local bdSingleCheck = origBD(OUT_ARMOR_GREEN, nil, true)
	ns.IsItemDisenchantable = origIsDE
	check(isDECalls == 1,
		"8g: GetItemDEBreakdown calls IsItemDisenchantable only once on cache miss (got " .. tostring(isDECalls) .. ")")
	local novelASRow
	for _, o in ipairs((bdSingleCheck and bdSingleCheck.outcomes) or {}) do
		if o.matID == 11083 then novelASRow = o; break end
	end
	check(novelASRow ~= nil and novelASRow.minAmount == 1 and novelASRow.maxAmount == 1,
		"8g: Novel Arcane Salvager qty=1 rounds minAmount/maxAmount to integer 1 instead of 0.83333333333333 (got "
			.. tostring(novelASRow and novelASRow.minAmount) .. "/" .. tostring(novelASRow and novelASRow.maxAmount) .. ")")
	approx(novelASRow.amountOfMats, 3 / 13, 1e-6,
		"8g: Novel fixed-1x AS drop is NOT deflated -16.7% (expected exact 3/13 = 0.230769)")
	check(bdSingleCheck.learnedWeight == nil
		and novelASRow.baselineMatRate == nil
		and novelASRow.observedAmountOfMats == nil
		and novelASRow.observedMatRate == nil
		and novelASRow.minRollGross == nil
		and novelASRow.maxRollGross == nil,
		"8g: Dead breakdown/outcome fields removed cleanly")

	-- 8h. Round-2 regressions: IsArcaneSalvagerActive GetItemSpell cache + no UnitBuff fallthrough,
	--     DisenchantHelper ScanBags single IsItemDisenchantable, skipIfUnchanged early return,
	--     SPELLS_CHANGED/SKILL_LINES_CHANGED burst coalescing, cached row anchors, and currency-only Invalidate
	do
		local origCUA, origUB, origGIS = _G.C_UnitAuras, _G.UnitBuff, _G.C_Item and _G.C_Item.GetItemSpell
		local origDBHelperAS, origDBCrafterAS = MerchantMasterDB.disenchantHelperAS, MerchantMasterDB.disenchantCrafterArcaneSalvager
		MerchantMasterDB.disenchantHelperAS = false
		MerchantMasterDB.disenchantCrafterArcaneSalvager = false
		local gisCalls, cuaCalls, ubCalls = 0, 0, 0
		_G.C_Item.GetItemSpell = function(id)
			gisCalls = gisCalls + 1
			return "Arcane Salvager", 279985
		end
		_G.C_UnitAuras = {
			GetBuffDataByIndex = function(_, idx)
				cuaCalls = cuaCalls + 1
				if idx <= 2 then return { name = "Arcane Intellect", spellId = 1459 } end
				return nil
			end,
		}
		_G.UnitBuff = function(_, idx)
			ubCalls = ubCalls + 1
			return nil
		end
		ns.ClearDECache()
		check(ns.IsArcaneSalvagerActive() == false, "8h: IsArcaneSalvagerActive returns false when buff absent")
		check(ns.IsArcaneSalvagerActive() == false, "8h: Second IsArcaneSalvagerActive call returns false")
		check(gisCalls == 1, "8h: GetItemSpell(279985) cached across calls (got " .. tostring(gisCalls) .. ")")
		check(ubCalls == 0, "8h: C_UnitAuras scan does not fall through to UnitBuff (ubCalls=" .. tostring(ubCalls) .. ")")
		_G.C_UnitAuras = origCUA
		_G.UnitBuff = origUB
		_G.C_Item.GetItemSpell = origGIS
		MerchantMasterDB.disenchantHelperAS = origDBHelperAS
		MerchantMasterDB.disenchantCrafterArcaneSalvager = origDBCrafterAS
		ns.ClearDECache()

		-- Single IsItemDisenchantable call per item in cold DisenchantHelper.ScanBags
		bagContents[1] = { itemID = OUT_ARMOR_GREEN, stackCount = 1, iconFileID = 132641, hyperlink = "|cff1eff00|Hitem:" .. OUT_ARMOR_GREEN .. "|h[Synthetic Linen Robe]|h|r" }
		bagContents[2] = { itemID = OUT_WEAPON_ASTRAL, stackCount = 1, iconFileID = 135274, hyperlink = "|cff1eff00|Hitem:" .. OUT_WEAPON_ASTRAL .. "|h[Synthetic Astral Edge]|h|r" }
		ns.ClearDECache()
		local origIsDE2 = ns.IsItemDisenchantable
		local scanIsDECalls = 0
		ns.IsItemDisenchantable = function(...)
			scanIsDECalls = scanIsDECalls + 1
			return origIsDE2(...)
		end
		DH.Show()
		ns.IsItemDisenchantable = origIsDE2
		check(scanIsDECalls == 2,
			"8h: Cold ScanBags calls IsItemDisenchantable once per bag item (expected 2, got " .. tostring(scanIsDECalls) .. ")")

		-- skipIfUnchanged skips updateUI when nothing changed
		local hf = DH.GetState().frame
		local sumSetCalls = 0
		local origSumSet = hf.summaryFs.SetText
		hf.summaryFs.SetText = function(self, ...)
			sumSetCalls = sumSetCalls + 1
			return origSumSet(self, ...)
		end
		DH.ScanBags({ skipIfUnchanged = true })
		check(sumSetCalls == 0,
			"8h: ScanBags({ skipIfUnchanged = true }) skips updateUI when unchanged (got " .. tostring(sumSetCalls) .. ")")
		hf.summaryFs.SetText = origSumSet

		-- Cached row anchors in updateUI() when hasScroll is unchanged
		local rowClearCalls = 0
		local r1 = hf.rows[1]
		local origRowClear = r1.ClearAllPoints
		r1.ClearAllPoints = function(self, ...)
			rowClearCalls = rowClearCalls + 1
			return origRowClear(self, ...)
		end
		DH.SelectAll()
		DH.SelectNone()
		r1.ClearAllPoints = origRowClear
		check(rowClearCalls == 0,
			"8h: updateUI caches row anchors when hasScroll is unchanged (ClearAllPoints calls=" .. tostring(rowClearCalls) .. ")")

		-- Coalesce rapid SPELLS_CHANGED / SKILL_LINES_CHANGED bursts via C_Timer.After
		local origTimer = _G.C_Timer
		local queuedTimers = {}
		_G.C_Timer = {
			After = function(_, fn) queuedTimers[#queuedTimers + 1] = fn end,
		}
		local burstScanCalls = 0
		local origScan2 = DH.ScanBags
		DH.ScanBags = function(...)
			burstScanCalls = burstScanCalls + 1
			return origScan2(...)
		end
		local intEv2 = DH.GetState().eventFrame
		for _ = 1, 10 do
			intEv2:GetScript("OnEvent")(intEv2, "SPELLS_CHANGED")
			intEv2:GetScript("OnEvent")(intEv2, "SKILL_LINES_CHANGED")
		end
		check(burstScanCalls == 0, "8h: SPELLS_CHANGED/SKILL_LINES_CHANGED burst defers ScanBags (got " .. tostring(burstScanCalls) .. ")")
		while #queuedTimers > 0 do
			local fn = table.remove(queuedTimers, 1)
			fn()
		end
		DH.ScanBags = origScan2
		_G.C_Timer = origTimer
		check(burstScanCalls == 1,
			"8h: 20x SPELLS_CHANGED/SKILL_LINES_CHANGED burst coalesces to 1 ScanBags (got " .. tostring(burstScanCalls) .. ")")

		-- DisenchantHelper.Invalidate skips ClearDECache() on currency-only redraws
		local origClearDE = ns.ClearDECache
		local clearDECalls = 0
		ns.ClearDECache = function(...)
			clearDECalls = clearDECalls + 1
			return origClearDE(...)
		end
		DH.Invalidate("currency")
		check(clearDECalls == 0, "8h: DisenchantHelper.Invalidate('currency') skips ClearDECache()")
		if Theme and Theme.BumpCurrencyRevision then
			Theme.BumpCurrencyRevision()
			DH.Invalidate()
			check(clearDECalls == 0,
				"8h: DisenchantHelper.Invalidate() skips ClearDECache() on currency-only revision bump")
		end
		ns.ClearDECache = origClearDE
	end

	-- Edge item 24358 (ilvl 6 QA epic ring) is cleanly rejected as blacklisted instead of out_of_band
	local ok24358, err24358 = ns.IsItemDisenchantable(24358)
	local bd24358, bdErr24358 = origBD(24358, nil, true)
	check(ok24358 == false and err24358 == "blacklisted" and bd24358 == nil and bdErr24358 == "blacklisted",
		"8g: Edge item 24358 is blacklisted cleanly instead of failing out_of_band (err=" .. tostring(bdErr24358) .. ")")

	-- 8i. #15 Hidden frame event gating: OnHide unregisters open-window events, OnShow re-registers them
	do
		check(evWin._mmEventsActive == true and evWin._events and evWin._events["BAG_UPDATE_DELAYED"] ~= nil,
			"8i: DisenchantHelper open-window events registered while visible")
		DH.Hide()
		check(evWin._mmEventsActive == false and (not evWin._events or evWin._events["BAG_UPDATE_DELAYED"] == nil),
			"8i: DisenchantHelper unregisters open-window events on OnHide")
		DH.Show()
		check(evWin._mmEventsActive == true and evWin._events and evWin._events["BAG_UPDATE_DELAYED"] ~= nil,
			"8i: DisenchantHelper re-registers open-window events on OnShow")
	end

	-- 8j. Phase 3 AH-045: DisenchantHelper PreClick passes nil (not preview toggle state.arcaneSalvager) to NotifyDisenchantTarget
	do
		local origNotify = ns.NotifyDisenchantTarget
		local capturedNotify = nil
		ns.NotifyDisenchantTarget = function(bag, slot, id, link, src, asArg)
			capturedNotify = { bag = bag, slot = slot, id = id, link = link, src = src, asArg = asArg }
			return origNotify and origNotify(bag, slot, id, link, src, asArg)
		end
		bagContents[1] = { itemID = OUT_ARMOR_GREEN, stackCount = 1, iconFileID = 132641, hyperlink = "|cff1eff00|Hitem:" .. OUT_ARMOR_GREEN .. "|h[Synthetic Linen Robe]|h|r" }
		DH.Show()
		if DH.SetArcaneSalvager then DH.SetArcaneSalvager(true) end
		DH.ScanBags()
		DH.SelectAll()
		local deBtn = _G.MerchantMasterDEActionBtn
		local preClickFn = deBtn and deBtn.GetScript and deBtn:GetScript("PreClick")
		check(type(preClickFn) == "function",
			"8j (AH-045): DisenchantHelper exposes MerchantMasterDEActionBtn PreClick script")
		if type(preClickFn) == "function" then
			preClickFn(deBtn)
		end
		check(capturedNotify ~= nil and capturedNotify.id == OUT_ARMOR_GREEN and capturedNotify.src == "helper" and capturedNotify.asArg == nil,
			string.format("8j (AH-045): DisenchantHelper PreClick passes nil as 6th arg to NotifyDisenchantTarget (id=%s, src=%s, asArg=%s)",
				tostring(capturedNotify and capturedNotify.id), tostring(capturedNotify and capturedNotify.src), tostring(capturedNotify and capturedNotify.asArg)))
		if DH.SetArcaneSalvager then DH.SetArcaneSalvager(false) end
		ns.NotifyDisenchantTarget = origNotify
	end

	MerchantMasterDB.deObservations = origObs
	ns.ClearDECache()
	_G.NUM_BAG_SLOTS = origNumBags
	_G.C_Container = origContainer
	_G.GetTime = origGetTime
	DH.Hide()
end

-- 9. LIST-023: DC.Start WarmStep(skipPersonal=true) + DC.RepairItems eligibility pre-filter & craftAbility preservation
do
	local warmCalls, evalStarted = {}, false
	local origWarm = ns.RecipeStats.WarmStep
	local origDCEval = DC.EvaluateRecipe
	ns.RecipeStats.WarmStep = function(c, b, skipP)
		warmCalls[#warmCalls + 1] = { budget = b, skipPersonal = skipP, beforeEval = not evalStarted }
		return #warmCalls < 2
	end
	DC.EvaluateRecipe = function(r, ...)
		evalStarted = true
		return origDCEval(r, ...)
	end
	local dcQ = {}
	DC.ClearCache()
	local _, dcSt = DC.Start({
		dataset = "dc_warm_test_023",
		economy = econKey,
		subCraftMode = "buy",
		defer = function(fn) dcQ[#dcQ + 1] = fn end,
	})
	table.remove(dcQ, 1)()
	check(dcSt.scanned == 0, "LIST-023: DC.Start yields during WarmStep before scanning recipes")
	table.remove(dcQ, 1)()
	check(dcSt.scanned > 0, "LIST-023: DC.Start scans recipes after WarmStep completes")
	if dcSt.cancel then dcSt.cancel() end
	ns.RecipeStats.WarmStep = origWarm
	DC.EvaluateRecipe = origDCEval
	check(#warmCalls == 2 and warmCalls[1].skipPersonal == true and warmCalls[1].beforeEval == true,
		"LIST-023: DC.Start invokes WarmStep with skipPersonal=true before EvaluateRecipe")

	-- DC.RepairItems pre-filters non-DE recipes when showNonDE ~= true and passes existing row with craftAbility
	local origGetCat = ns.RecipeStats.GetCatalog
	local origRip = ns.RecipeStats.RepairItemsInPlace
	local seenTargetCount, seenFirstTarget, seenMetaOnly, seenRepaired = nil, nil, nil, nil
	ns.RecipeStats.RepairItemsInPlace = function(tRows, c, ids, mOnly)
		seenTargetCount = #tRows
		seenFirstTarget = tRows[1]
		seenMetaOnly = mOnly
		local rep, nf = origRip(tRows, c, ids, mOnly)
		seenRepaired = rep
		return rep, nf
	end
	local nonDEConsumable = { spellID = 996601, outputItemID = 118, name = "Minor Healing Potion", prof = "alchemy", reagents = { { 996699, 1 } } }
	local synthEnchDC = { spellID = 996602, outputItemID = nil, isEnchant = true, name = "Enchant Bracer", prof = "enchanting", reagents = { { 996699, 1 } } }
	ns.RecipeStats.GetCatalog = function()
		return {
			{ recipe = nonDEConsumable, key = "dc:pot" },
			{ recipe = synthEnchDC, key = "dc:ench" },
			{ recipe = recArmor, key = "dc:armor" },
		}
	end
	local cSkip = DC.RepairItems({}, ctxCutOn, legacyBase, {}, { [996699] = true })
	check(cSkip == 0 and seenTargetCount == nil,
		"LIST-023: DC.RepairItems skips non-DE/enchant recipes and avoids RepairItemsInPlace when none are eligible")

	local existingDCRow = { key = "dc:armor", recipe = recArmor, craftAbility = { vendorFavorCost = 15 } }
	local dcRowsPass = { existingDCRow }
	DC.RepairItems(dcRowsPass, ctxCutOn, legacyBase, {}, { [REAG_BOLT] = true })
	check(seenTargetCount == 1 and seenFirstTarget == existingDCRow and seenMetaOnly == true and seenRepaired == 1,
		"LIST-023: DC.RepairItems passes existing row carrying craftAbility with metaOnly=true")
	ns.RecipeStats.GetCatalog = origGetCat
	ns.RecipeStats.RepairItemsInPlace = origRip
end

-- Cleanup / restore stubs
app._deepAnalysisStack = nil
app._deepAnalysisTarget = nil
app._deepAnalysisReturn = nil
MerchantMasterDB.craftOrderQueue = {}
MerchantMasterDB.priceSource = origPriceSource
MerchantMasterDB.applyAHCut = origApplyAHCut
for _, id in ipairs({ 10940, 10938, 10998, 10978, REAG_BOLT, REAG_GEM }) do
	clearAHItem(id)
end
ns.VENDOR_REAGENTS[REAG_DYE] = nil
mockVendorSell[OUT_ARMOR_GREEN] = nil
mockVendorSell[OUT_WEAPON_ASTRAL] = nil
mockVendorSell[OUT_BOP_GREEN] = nil
_G.C_Item = origCItem
ns.InvalidatePriceCache()
DC.ClearCache()

print(string.format("PASS: Disenchantment Crafter (%d assertions, 0 failures)", n))
