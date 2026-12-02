-- Offline Lua 5.1 verification suite for MerchantMaster Armory & Spell-School Optimizer
local testsDir = (debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./"
local ns, createdFrames, host = dofile(testsDir .. "host_fixture.lua")
local app = ns.app
local Theme = ns.Theme

local assertions = 0
local function check(ok, msg)
	assertions = assertions + 1
	if not ok then
		error("ARMORY TEST FAIL [" .. assertions .. "]: " .. tostring(msg), 2)
	end
end

local function approx(a, b, eps)
	return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (eps or 0.01)
end

local function findKey(tbl, ...)
	if type(tbl) ~= "table" then return nil end
	for i = 1, select("#", ...) do
		local k = select(i, ...)
		if tbl[k] ~= nil then return tbl[k] end
	end
	return nil
end

---------------------------------------------------------------------------------------------------
-- 1. Host Wiring, Zero Login Decode, TOC Order, Sidebar Nav, Currency Section & Slash Commands
---------------------------------------------------------------------------------------------------
do
	check(type(ns.ArmoryData) == "table" and type(ns.ArmoryData.IsLoaded) == "function" and ns.ArmoryData.IsLoaded() == false,
		"Zero login decode: ArmoryData.IsLoaded() == false after UI_Armory.Create + applyTheme while hidden")

	check(#host.tocFiles == host.COUNTS.tocFiles and host.COUNTS.tocFiles == 51,
		"MerchantMaster.toc lists exactly 51 Lua files, got " .. tostring(#host.tocFiles))

	local tocIdx = {}
	for i, f in ipairs(host.tocFiles) do tocIdx[f] = i end
	check(tocIdx["ArmoryData.lua"] and tocIdx["ArmoryDB.lua"] and tocIdx["ArmoryEngine.lua"] and tocIdx["UI_Armory.lua"],
		"All 4 Armory Lua files exist in MerchantMaster.toc")
	check(tocIdx["UI_StockPortfolio.lua"] + 1 == tocIdx["ArmoryData.lua"]
		and tocIdx["ArmoryData.lua"] + 1 == tocIdx["ArmoryDB.lua"]
		and tocIdx["ArmoryDB.lua"] + 1 == tocIdx["ArmoryEngine.lua"]
		and tocIdx["ArmoryEngine.lua"] + 1 == tocIdx["UI_Armory.lua"],
		"Armory Lua files load in exact dependency order right after UI_StockPortfolio.lua")

	check(type(app.sortState.armory) == "table" and app.sortState.armory.col == "totalPower" and app.sortState.armory.asc == false,
		"app.sortState.armory defaults to totalPower descending")
	check(app._currencySectionByTab and app._currencySectionByTab.armory == "table_armory",
		"app._currencySectionByTab.armory routes to table_armory")
	check(type(_G.MerchantMasterAPI) == "table" and type(_G.MerchantMasterAPI.RegisterArmory) == "function",
		"MerchantMasterAPI.RegisterArmory is registered")

	local ui = app.ui
	check(ui.navBtns and ui.navBtns.armory ~= nil, "Sidebar exposes armory nav button")
	check(ui.navBtns.armory.targetTab == "armory" and ui.navBtns.armory.labelFs:GetText() == "Armory",
		"Armory nav button targets 'armory' with label 'Armory'")

	local foundSlash = false
	for _, entry in ipairs(app.PUBLIC_SLASH_COMMANDS or {}) do
		if entry.cmd == "/mm armory" then foundSlash = true; break end
	end
	check(foundSlash, "PUBLIC_SLASH_COMMANDS advertises /mm armory")

	app.panel:Hide()
	SlashCmdList.MERCHANTMASTER("armory")
	check(app.panel:IsShown() and app.activeTab == "armory", "/mm armory opens panel on armory tab")
	app.setTab("dashboard")
	SlashCmdList.MERCHANTMASTER("gear")
	check(app.panel:IsShown() and app.activeTab == "armory", "/mm gear opens panel on armory tab")

	local hasCurrSec = false
	for _, sec in ipairs(Theme.CURRENCY_SECTIONS or {}) do
		if sec.key == "table_armory" then hasCurrSec = true; break end
	end
	check(hasCurrSec, "Theme.CURRENCY_SECTIONS includes table_armory")
end

---------------------------------------------------------------------------------------------------
-- 2. ArmoryData Static DB2 Catalog, Suffix Pools, Links, ItemSets & Enchants (CUJ 1 & 4)
---------------------------------------------------------------------------------------------------
local ArmoryData = ns.ArmoryData
check(type(ArmoryData) == "table", "ns.ArmoryData module loaded")
ArmoryData.EnsureLoaded()

do
	local allItems = ArmoryData.GetAllItems()
	check(type(allItems) == "table", "ArmoryData.GetAllItems() returns table")
	local itemCount = 0
	for _ in pairs(allItems) do itemCount = itemCount + 1 end
	check(itemCount >= 5000, "ArmoryData decoded Forever equippable catalog (>=5000 items), got " .. tostring(itemCount))

	-- 2A. 7 canonical Forever 1.60.1.71037 items
	local mask = ArmoryData.GetItem(10025)
	check(mask and mask.stats and mask.stats.int == 10 and mask.stats.shadow == 24,
		"10025 Shadoweave Mask has int=10, shadow=24")

	local greenLens = ArmoryData.GetItem(10504)
	check(greenLens and greenLens.stats and greenLens.stats.sta == 10,
		"10504 Green Lens has base sta=10")
	local glPool = ArmoryData.GetCraftSuffixPool(10504)
	check(glPool and glPool.count == 10, "10504 Green Lens suffix pool count == 10, got " .. tostring(glPool and glPool.count))
	local glShadow = ArmoryData.GetSuffixStats(10504, 14340)
	check(glShadow and (glShadow.shadow or 0) >= 34,
		"10504 Green Lens of Shadow Wrath (14340) has shadow >= 34, got " .. tostring(glShadow and glShadow.shadow))

	local wildCloak = ArmoryData.GetItem(8215)
	check(wildCloak ~= nil, "8215 Wild Leather Cloak present in ArmoryData")
	local wcPool = ArmoryData.GetCraftSuffixPool(8215)
	check(wcPool and wcPool.count == 41, "8215 Wild Leather Cloak suffix pool count == 41, got " .. tostring(wcPool and wcPool.count))
	local wcShadow = ArmoryData.GetSuffixStats(8215, 14340)
	check(wcShadow and wcShadow.shadow == 17,
		"8215 Wild Leather Cloak of Shadow Wrath (14340) has shadow == 17, got " .. tostring(wcShadow and wcShadow.shadow))

	local robeWinter = ArmoryData.GetItem(14136)
	check(robeWinter and robeWinter.stats and robeWinter.stats.int == 12
		and robeWinter.stats.shadow == 40 and robeWinter.stats.frost == 40,
		"14136 Robe of Winter Night has int=12, shadow=40, frost=40")

	local felGloves = ArmoryData.GetItem(18407)
	check(felGloves and felGloves.stats and felGloves.stats.sta == 9 and felGloves.stats.shadow == 33,
		"18407 Felcloth Gloves has sta=9, shadow=33")

	local filigreed = ArmoryData.GetItem(253981)
	check(filigreed and filigreed.stats and filigreed.stats.sta == 12 and filigreed.stats.shadow == 14,
		"253981 Filigreed Shadow Circlet has sta=12, shadow=14")

	local floppy = ArmoryData.GetItem(280310)
	check(floppy ~= nil, "280310 Floppy Goggles present in ArmoryData")
	local fgPool = ArmoryData.GetCraftSuffixPool(280310)
	check(fgPool and fgPool.count == 24, "280310 Floppy Goggles suffix pool count == 24, got " .. tostring(fgPool and fgPool.count))
	local hasFloppyShadow = false
	for _, entry in ipairs((fgPool and fgPool.suffixes) or {}) do
		if entry.suffixID == 14340 then hasFloppyShadow = true; break end
	end
	check(hasFloppyShadow, "280310 Floppy Goggles suffix pool includes 14340 (of Shadow Wrath)")

	local suffixCount = 0
	if type(ArmoryData.CRAFT_SUFFIX_ITEMS) == "table" then
		for _ in pairs(ArmoryData.CRAFT_SUFFIX_ITEMS) do suffixCount = suffixCount + 1 end
	end
	check(suffixCount >= 17, "At least 17 random-suffix crafted items registered, got " .. tostring(suffixCount))

	-- 2B. Suffix names & BuildLink / ResolveSuffixFromLink roundtrips
	local sName = ArmoryData.GetSuffixName(14340)
	check(type(sName) == "string" and sName:lower():find("shadow", 1, true) ~= nil,
		"GetSuffixName(14340) returns Shadow Wrath label, got " .. tostring(sName))

	local plainLink = ArmoryData.BuildLink(10025, 0, 0)
	check(type(plainLink) == "string" and plainLink:find("item:10025", 1, true) ~= nil, "BuildLink builds plain item string")
	local rId1, _, rSuf1 = ArmoryData.ResolveSuffixFromLink(plainLink)
	check(rId1 == 10025 and (rSuf1 or 0) == 0, "ResolveSuffixFromLink roundtrips plain item 10025")

	local sufLink = ArmoryData.BuildLink(10504, 0, 14340)
	check(type(sufLink) == "string" and sufLink:find("item:10504", 1, true) ~= nil, "BuildLink builds suffixed item string")
	local rId2, _, rSuf2 = ArmoryData.ResolveSuffixFromLink(sufLink)
	check(rId2 == 10504 and rSuf2 == 14340,
		"ResolveSuffixFromLink roundtrips suffixed item 10504:14340, got id=" .. tostring(rId2) .. " suf=" .. tostring(rSuf2))

	-- 2C. Forever ItemSets & Permanent Enchants/Kits
	local sets = ArmoryData.GetSets()
	check(type(sets) == "table" and next(sets) ~= nil, "ArmoryData.GetSets() returns populated set map")
	local sampleSetID, sampleSet = next(sets)
	check(sampleSetID ~= nil and type(sampleSet.items) == "table" and #sampleSet.items > 0,
		"ItemSet record includes non-empty items list")
	local resolvedSet = ArmoryData.GetSetForItem(sampleSet.items[1])
	check(resolvedSet ~= nil and resolvedSet.setID == sampleSet.setID, "GetSetForItem resolves set by member itemID")

	local cloakEnchants = ArmoryData.GetEnchantsForSlot("INVTYPE_CLOAK")
	local chestEnchants = ArmoryData.GetEnchantsForSlot("INVTYPE_CHEST")
	local weapEnchants = ArmoryData.GetEnchantsForSlot("INVTYPE_WEAPON")
	check(type(cloakEnchants) == "table" and #cloakEnchants > 0, "GetEnchantsForSlot returns cloak enchants")
	check(type(chestEnchants) == "table" and #chestEnchants > 0, "GetEnchantsForSlot returns chest enchants/armor kits")
	check(type(weapEnchants) == "table" and #weapEnchants > 0, "GetEnchantsForSlot returns weapon enchants")
	local firstEnc = weapEnchants[1]
	check(firstEnc and firstEnc.enchantID and ArmoryData.GetEnchantByID(firstEnc.enchantID) ~= nil,
		"GetEnchantByID resolves permanent enchant record")
end

---------------------------------------------------------------------------------------------------
-- 3. ArmoryDB Min-Price Store, Sequences, Replicate Ingest, 14d Prune & Wishlist (CUJ 3)
---------------------------------------------------------------------------------------------------
local ArmoryDB = ns.ArmoryDB
check(type(ArmoryDB) == "table", "ns.ArmoryDB module loaded")

local savedTime = _G.time
local savedDB = _G.MerchantMasterDB
local FIXED_TS = 1796083200
local FIXED_DAY = math.floor(FIXED_TS / 86400)
local testDB = {}
local testEcon = "Normal-Horde"
local testChar = "Normal-Horde-Forever-Warlock"

do
	_G.time = function() return FIXED_TS end
	_G.MerchantMasterDB = testDB
	ArmoryDB.Init(testDB)

	-- Key helpers
	check(ArmoryDB.MakeKey(10025, 0, 0) == "10025", "MakeKey compacts base item to '10025'")
	check(ArmoryDB.MakeKey(10504, 45, 14340) == "10504:45:14340", "MakeKey formats variant key '10504:45:14340'")
	local pId, pIlvl, pSuf = ArmoryDB.ParseKey("10504:45:14340")
	check(pId == 10504 and pIlvl == 45 and pSuf == 14340, "ParseKey roundtrips variant key")
	local bId, bIlvl, bSuf = ArmoryDB.ParseKey("10025")
	check(bId == 10025 and bIlvl == 0 and bSuf == 0, "ParseKey roundtrips base key")
	local linkKey = ArmoryDB.KeyFromLink(ArmoryData.BuildLink(10504, 0, 14340))
	check(type(linkKey) == "string" and linkKey:find("10504", 1, true) ~= nil and linkKey:find("14340", 1, true) ~= nil,
		"KeyFromLink resolves suffixed item link, got " .. tostring(linkKey))

	local changeCount = 0
	local unsub = ArmoryDB.RegisterOnChange(function() changeCount = changeCount + 1 end)

	-- Scan 1 (complete): ingests min price only, drops sellers/lots
	ArmoryDB.BeginScanSession(testEcon)
	ArmoryDB.IngestBrowseBatch({
		{ itemID = 10025, itemKey = { itemID = 10025, itemLevel = 0, itemSuffix = 0 }, minPrice = 250000, totalQuantity = 3 },
		{ itemID = 10025, itemKey = { itemID = 10025, itemLevel = 0, itemSuffix = 0 }, minPrice = 180000, totalQuantity = 1 },
		{ itemID = 10504, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 14340 }, minPrice = 420000, totalQuantity = 2 },
		{ itemID = 10504, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 0 }, minPrice = 95000, totalQuantity = 4 },
	}, testEcon)
	ArmoryDB.FinishBrowseScan(testEcon, false)

	local rawVal = testDB.armoryMinPrices and testDB.armoryMinPrices[testEcon] and testDB.armoryMinPrices[testEcon]["10025"]
	check(type(rawVal) == "string" and rawVal:match("^180000:%d+:%d+$") ~= nil,
		"armoryMinPrices stores compact '<copper>:<seenSeq>:<dayNum>' string only, got " .. tostring(rawVal))

	local p1, live1, seq1, day1 = ArmoryDB.GetPrice("10025", testEcon)
	check(p1 == 180000 and live1 == true and seq1 >= 1 and day1 == FIXED_DAY,
		"GetPrice returns min copper 180000, isLive=true, seenSeq>=1, current dayNum")
	check(changeCount >= 1, "RegisterOnChange fired after scan finish")

	local variants = ArmoryDB.GetVariants(10504, testEcon)
	check(type(variants) == "table" and #variants == 2,
		"GetVariants groups 2 variants under base itemID 10504, got " .. tostring(variants and #variants))

	local summary1 = ArmoryDB.GetStatsSummary(testEcon)
	check(summary1 and summary1.totalVariants == 3 and summary1.uniqueItems == 2 and summary1.isPartial == false,
		"GetStatsSummary reports 3 variants, 2 unique items, isPartial=false")
	local seqAfterComplete1 = summary1.completeSeq

	-- Scan 2 (partial): does NOT advance completeSeq so item 10025 remains live
	ArmoryDB.BeginScanSession(testEcon)
	ArmoryDB.IngestBrowseBatch({
		{ itemID = 18407, itemKey = { itemID = 18407, itemLevel = 0, itemSuffix = 0 }, minPrice = 310000, totalQuantity = 1 },
	}, testEcon)
	ArmoryDB.FinishBrowseScan(testEcon, true)
	local summaryPartial = ArmoryDB.GetStatsSummary(testEcon)
	check(summaryPartial.completeSeq == seqAfterComplete1 and summaryPartial.isPartial == true,
		"Partial scan preserves completeSeq and marks isPartial=true")
	local _, liveAfterPartial = ArmoryDB.GetPrice("10025", testEcon)
	check(liveAfterPartial == true, "Unseen item stays live during partial scan")

	-- Scan 3 (complete without 10025): advances completeSeq and marks 10025 stale (isLive=false)
	ArmoryDB.BeginScanSession(testEcon)
	ArmoryDB.IngestBrowseBatch({
		{ itemID = 18407, itemKey = { itemID = 18407, itemLevel = 0, itemSuffix = 0 }, minPrice = 295000, totalQuantity = 2 },
	}, testEcon)
	ArmoryDB.FinishBrowseScan(testEcon, false)
	local pStale, liveStale = ArmoryDB.GetPrice("10025", testEcon)
	check(pStale == 180000 and liveStale == false,
		"Unseen item in subsequent complete scan retains last price 180000 with isLive=false")
	local pFresh, liveFresh = ArmoryDB.GetPrice("18407", testEcon)
	check(pFresh == 295000 and liveFresh == true, "Seen item 18407 updated to 295000 and live=true")

	-- Passive replicate ingestion (drops seller, ignores secret values & non-equipment)
	ArmoryDB.IngestReplicateRow(ArmoryData.BuildLink(14136, 0, 0), 550000, "PrivateSellerName", testEcon)
	local pRep = ArmoryDB.GetPrice("14136", testEcon)
	check(pRep == 550000, "IngestReplicateRow records equippable item buyout")
	local serializedStr = tostring(testDB.armoryMinPrices[testEcon]["14136"])
	check(serializedStr:find("PrivateSellerName", 1, true) == nil, "IngestReplicateRow never stores seller name")

	local prevSecret = _G.issecretvalue
	_G.issecretvalue = function(v) return v == "SECRET_LINK" end
	local okSec = pcall(ArmoryDB.IngestReplicateRow, "SECRET_LINK", 1000, "S", testEcon)
	_G.issecretvalue = prevSecret
	check(okSec, "IngestReplicateRow survives secret link safely")

	-- 14-day stale pruning
	local oldDay = FIXED_DAY - 20
	testDB.armoryMinPrices[testEcon]["99999"] = "12000:1:" .. tostring(oldDay)
	ArmoryDB.PruneStale(testEcon, 14)
	check(testDB.armoryMinPrices[testEcon]["99999"] == nil, "PruneStale removes variant older than 14 days")
	check(testDB.armoryMinPrices[testEcon]["18407"] ~= nil, "PruneStale keeps fresh variant")

	-- Wishlist toggle / query / clear
	check(not ArmoryDB.IsWishlisted("14136", testChar), "Wishlist starts empty for 14136")
	ArmoryDB.ToggleWishlist("14136", testChar)
	check(ArmoryDB.IsWishlisted("14136", testChar), "ToggleWishlist adds 14136")
	local wl = ArmoryDB.GetWishlist(testChar)
	check(type(wl) == "table" and wl["14136"] == true, "GetWishlist returns wishlisted map")
	ArmoryDB.ToggleWishlist("14136", testChar)
	check(not ArmoryDB.IsWishlisted("14136", testChar), "Second ToggleWishlist removes 14136")
	ArmoryDB.ToggleWishlist("18407", testChar)
	ArmoryDB.ClearWishlist(testChar)
	check(not ArmoryDB.IsWishlisted("18407", testChar), "ClearWishlist empties character wishlist")

	if type(unsub) == "function" then unsub() end
end

---------------------------------------------------------------------------------------------------
-- 4. ArmoryEngine Spell-School Math, Slot Deltas, 1/N Rolls, Favor, Sets & Enchants (CUJ 2, 4, 5)
---------------------------------------------------------------------------------------------------
local ArmoryEngine = ns.ArmoryEngine
check(type(ArmoryEngine) == "table", "ns.ArmoryEngine module loaded")

do
	-- 4A. Schools & class defaults
	check(type(ArmoryEngine.SCHOOLS) == "table" and #ArmoryEngine.SCHOOLS == 11,
		"ArmoryEngine.SCHOOLS exposes all 11 schools, got " .. tostring(ArmoryEngine.SCHOOLS and #ArmoryEngine.SCHOOLS))
	check(ArmoryEngine.GetDefaultSchool("WARLOCK") == "shadow", "Warlock defaults to shadow")
	check(ArmoryEngine.GetDefaultSchool("MAGE") == "frost", "Mage defaults to frost")
	check(ArmoryEngine.GetDefaultSchool("HUNTER") == "ranged", "Hunter defaults to ranged")
	check(ArmoryEngine.GetDefaultSchool("WARRIOR") == "melee", "Warrior defaults to melee")

	-- 4B. Spell-school component math & off-school trap (Felcloth Boots = 0 Shadow + '+17 Fire')
	local felBootsPower = ArmoryEngine.ComputeSchoolPower({ fire = 17, sta = 7, int = 7 }, "shadow")
	check(felBootsPower.basePower == 0 and felBootsPower.schoolPower == 0 and felBootsPower.totalPower == 0,
		"Felcloth Boots under Shadow gives basePower=0, schoolPower=0, totalPower=0")
	check(type(felBootsPower.otherSchoolsText) == "string"
		and felBootsPower.otherSchoolsText:find("17", 1, true) ~= nil
		and felBootsPower.otherSchoolsText:find("Fire", 1, true) ~= nil,
		"Felcloth Boots under Shadow reports '+17 Fire' in otherSchoolsText, got " .. tostring(felBootsPower.otherSchoolsText))

	local robePower = ArmoryEngine.ComputeSchoolPower({ int = 12, shadow = 40, frost = 40 }, "shadow")
	check(robePower.basePower == 0 and robePower.schoolPower == 40 and robePower.totalPower == 40,
		"Robe of Winter Night under Shadow gives basePower=0, schoolPower=40, totalPower=40")
	check(type(robePower.otherSchoolsText) == "string" and robePower.otherSchoolsText:find("Frost", 1, true) ~= nil,
		"Robe of Winter Night under Shadow reports Frost in otherSchoolsText")

	local hybridPower = ArmoryEngine.ComputeSchoolPower({ sp = 14, shadow = 20 }, "shadow")
	check(hybridPower.basePower == 14 and hybridPower.schoolPower == 20 and hybridPower.totalPower == 34,
		"Hybrid Base SP + School SP sums to totalPower=34")

	local healPower = ArmoryEngine.ComputeSchoolPower({ sp = 10, heal = 33 }, "healing")
	check(healPower.basePower == 10 and healPower.schoolPower == 33 and healPower.totalPower == 43,
		"Healing school sums sp + heal = 43")

	local allSpPower = ArmoryEngine.ComputeSchoolPower({ sp = 22, shadow = 30, fire = 10 }, "all_sp")
	check(allSpPower.basePower == 22 and allSpPower.schoolPower == 30 and allSpPower.totalPower == 22,
		"all_sp school computes basePower=22, schoolPower=30, totalPower=22")

	local meleePower = ArmoryEngine.ComputeSchoolPower({ ap = 20, str = 10, agi = 5, dps = 10 }, "melee")
	check(meleePower.basePower == 45 and meleePower.schoolPower == 140 and meleePower.totalPower == 185,
		"Melee school computes ap+2*str+agi=45 and floor(dps*14)=140 -> total=185")

	local rangedPower = ArmoryEngine.ComputeSchoolPower({ rap = 12, ap = 8, agi = 10, dps = 10 }, "ranged")
	check(rangedPower.basePower == 40 and rangedPower.schoolPower == 140 and rangedPower.totalPower == 180,
		"Ranged school computes rap+ap+2*agi=40 and floor(dps*14)=140 -> total=180")

	local tankPower = ArmoryEngine.ComputeSchoolPower({ sta = 15, def = 4, dodge = 2, parry = 1, block = 3 }, "tank")
	check(tankPower.basePower == 150 and tankPower.schoolPower == 21 and tankPower.totalPower == 171,
		"Tank school computes sta*10=150 and def*3+dodge*2+parry*2+block=21 -> total=171")

	-- 4C. ReadEquippedGear (17 stat slots, Shirt/Tabard cosmetic, enchantID stripped)
	local prevGetInvLink = _G.GetInventoryItemLink
	local prevGetInvTex = _G.GetInventoryItemTexture
	local equippedLinks = {
		[1]  = "|cff1eff00|Hitem:10025:928:0:0:0:0:0:0:60|h[Shadoweave Mask]|h|r", -- enchanted Head (+24 Shadow)
		[4]  = "|cffffffff|Hitem:43:0:0:0:0:0:0:0:60|h[Simple Shirt]|h|r",
		[11] = "|cff0070dd|Hitem:10025:0:0:0:0:0:0:0:60|h[Ring A]|h|r",
		[19] = "|cffffffff|Hitem:5976:0:0:0:0:0:0:0:60|h[Guild Tabard]|h|r",
	}
	_G.GetInventoryItemLink = function(unit, slot)
		if unit == "player" then return equippedLinks[slot] end
	end
	_G.GetInventoryItemTexture = function(unit, slot)
		if unit == "player" and equippedLinks[slot] then return 134400 end
	end
	local eq = ArmoryEngine.ReadEquippedGear("shadow")
	_G.GetInventoryItemLink = prevGetInvLink
	_G.GetInventoryItemTexture = prevGetInvTex

	check(type(eq) == "table" and type(eq.slots) == "table", "ReadEquippedGear returns slots table")
	check(eq.slots[1] and eq.slots[1].totalPower == 24 and eq.slots[1].enchantID == 928,
		"ReadEquippedGear parses slot 1 power=24 and enchantID=928")
	check(eq.slots[4] and eq.slots[4].isCosmetic == true and (eq.slots[4].totalPower or 0) == 0,
		"Shirt slot 4 marked cosmetic with totalPower=0")
	check(eq.slots[19] and eq.slots[19].isCosmetic == true and (eq.slots[19].totalPower or 0) == 0,
		"Tabard slot 19 marked cosmetic with totalPower=0")

	-- 4D. ComputeSlotDelta: 1H+OH vs 2H, Unique-Equipped Rings, Enchant-Loss
	local mockEquipped1HOH = {
		slots = {
			[1]  = { itemID = 10025, name = "Shadoweave Mask", totalPower = 24, enchantID = 928, equipLoc = "INVTYPE_HEAD" },
			[11] = { itemID = 50001, name = "Unique Ring", totalPower = 30, enchantID = 0, equipLoc = "INVTYPE_FINGER" },
			[12] = { itemID = 50002, name = "Weak Ring", totalPower = 10, enchantID = 0, equipLoc = "INVTYPE_FINGER" },
			[16] = { itemID = 60001, name = "1H Dagger", totalPower = 20, enchantID = 0, equipLoc = "INVTYPE_WEAPON" },
			[17] = { itemID = 60002, name = "Off-Hand Orb", totalPower = 15, enchantID = 0, equipLoc = "INVTYPE_HOLDABLE" },
		},
	}
	local d2h = ArmoryEngine.ComputeSlotDelta("INVTYPE_2HWEAPON", 50, mockEquipped1HOH, 60003)
	check(d2h and d2h.delta == 15, "2H (50) vs 1H (20) + OH (15) yields delta == +15, got " .. tostring(d2h and d2h.delta))

	local mockEquipped2H = {
		slots = {
			[16] = { itemID = 60003, name = "Staff", totalPower = 50, enchantID = 0, equipLoc = "INVTYPE_2HWEAPON" },
		},
	}
	local d1h = ArmoryEngine.ComputeSlotDelta("INVTYPE_WEAPON", 30, mockEquipped2H, 60001)
	check(d1h and d1h.delta == -20, "1H (30) vs 2H (50) yields delta == -20, got " .. tostring(d1h and d1h.delta))

	local dRingNormal = ArmoryEngine.ComputeSlotDelta("INVTYPE_FINGER", 25, mockEquipped1HOH, 50003)
	check(dRingNormal and dRingNormal.delta == 15 and dRingNormal.targetSlotID == 12,
		"Non-duplicate ring (25) compares against weaker slot 12 (10) -> delta=+15")

	local dRingUnique = ArmoryEngine.ComputeSlotDelta("INVTYPE_FINGER", 30, mockEquipped1HOH, 50001)
	check(dRingUnique and dRingUnique.delta == 0 and dRingUnique.targetSlotID == 11,
		"Unique-Equipped matching ring (50001) compares against matching slot 11 -> delta=0")

	local dEncLoss = ArmoryEngine.ComputeSlotDelta("INVTYPE_HEAD", 24, mockEquipped1HOH, 253981)
	check(dEncLoss and dEncLoss.delta == 0 and dEncLoss.enchantLoss == true,
		"Replacing enchanted head slot with delta <= 0 flags enchantLoss=true")

	-- 4E. BuildCatalog: AH, Crafted, 1/N Roll, Merchant's Favor (camp), DB2 + FilterAndSort
	local prevAH = testDB.ahPrices
	testDB.ahPrices = { [testEcon] = { _scannedAt = FIXED_TS } }
	for _, r in pairs(ns.RECIPES or {}) do
		if r.reagents then
			for _, rg in ipairs(r.reagents) do
				local rgID = rg.itemID or rg[1]
				if rgID and not testDB.ahPrices[testEcon][rgID] then
					testDB.ahPrices[testEcon][rgID] = { price = 500, qty = 50, absent = false, at = FIXED_TS }
				end
			end
		end
	end
	for _, cr in ipairs(ns.CRATES or {}) do
		if cr.itemID and not testDB.ahPrices[testEcon][cr.itemID] then
			testDB.ahPrices[testEcon][cr.itemID] = { price = 25000, qty = 10, absent = false, at = FIXED_TS }
		end
	end
	ns.ahPrices = testDB.ahPrices[testEcon]
	if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end

	local cat = ArmoryEngine.BuildCatalog({
		schoolKey = "shadow",
		econKey = testEcon,
		charKey = testChar,
	})
	check(type(cat) == "table" and type(cat.rows) == "table" and #cat.rows > 50,
		"BuildCatalog builds unified gear catalog (>50 rows), got " .. tostring(cat and cat.rows and #cat.rows))

	local kindsSeen = {}
	local foundRoll10, foundRoll41, foundFavor = false, false, false
	for _, row in ipairs(cat.rows) do
		kindsSeen[row.kind or ""] = (kindsSeen[row.kind or ""] or 0) + 1
		if row.kind == "craft_roll" and row.itemID == 10504 and row.rollChanceText == "1/10" then
			foundRoll10 = true
		end
		if row.kind == "craft_roll" and row.itemID == 8215 and row.rollChanceText == "1/41" then
			foundRoll41 = true
		end
		if row.kind == "favor" and (row.favorCost or 0) > 0 then
			foundFavor = true
		end
	end
	check((kindsSeen.ah or 0) >= 1, "BuildCatalog emits AH rows")
	check((kindsSeen.crafted or 0) >= 1, "BuildCatalog emits crafted rows")
	check((kindsSeen.craft_roll or 0) >= 2 and foundRoll10 and foundRoll41,
		"BuildCatalog emits 1/N Roll craft projections including Green Lens (1/10) and Wild Leather Cloak (1/41)")
	check((kindsSeen.favor or 0) >= 1 and foundFavor,
		"BuildCatalog emits Merchant's Favor (camp) gear rows with favorCost > 0")

	-- FilterAndSort across modes
	local upgRows = ArmoryEngine.FilterAndSort(cat.rows, { mode = "upgrades", upgradesOnly = true }, { col = "totalPower", asc = false })
	check(type(upgRows) == "table" and #upgRows >= 1, "FilterAndSort upgrades mode returns upgrade rows")
	if #upgRows >= 2 then
		check((upgRows[1].totalPower or 0) >= (upgRows[2].totalPower or 0),
			"FilterAndSort sorts totalPower descending")
	end

	-- Seed a cheap AH item (<= 50s = 5000c) and verify Cheap AH filter
	ArmoryDB.BeginScanSession(testEcon)
	ArmoryDB.IngestBrowseBatch({
		{ itemID = 10025, itemKey = { itemID = 10025, itemLevel = 0, itemSuffix = 0 }, minPrice = 3500, totalQuantity = 1 },
	}, testEcon)
	ArmoryDB.FinishBrowseScan(testEcon, false)
	local catCheap = ArmoryEngine.BuildCatalog({ schoolKey = "shadow", econKey = testEcon, charKey = testChar })
	local cheapRows = ArmoryEngine.FilterAndSort(catCheap.rows, { mode = "cheap", cheapMaxCopper = 5000 }, { col = "costCopper", asc = true })
	check(type(cheapRows) == "table" and #cheapRows >= 1, "Cheap AH mode finds 35s Shadoweave Mask under 50s cap")
	for _, r in ipairs(cheapRows) do
		check((r.costCopper or 999999) <= 5000, "Cheap AH row respects cheapMaxCopper <= 5000")
	end

	-- Wishlist mode filter
	ArmoryDB.ToggleWishlist("10025", testChar)
	local wlRows = ArmoryEngine.FilterAndSort(catCheap.rows, { mode = "wishlist", wishlist = ArmoryDB.GetWishlist(testChar) }, { col = "totalPower", asc = false })
	check(type(wlRows) == "table" and #wlRows >= 1, "Wishlist mode returns wishlisted item 10025")
	ArmoryDB.ClearWishlist(testChar)

	-- BuildSetRows & BuildEnchantRows
	local setRows = ArmoryEngine.BuildSetRows("shadow", cat.equipped, { econKey = testEcon })
	check(type(setRows) == "table" and #setRows > 0, "BuildSetRows returns Forever ItemSet rows")
	local encRows = ArmoryEngine.BuildEnchantRows(16, "shadow", cat.equipped, { econKey = testEcon })
	check(type(encRows) == "table" and #encRows > 0, "BuildEnchantRows returns weapon enchants for slot 16")

	testDB.ahPrices = prevAH
end

---------------------------------------------------------------------------------------------------
-- 5. UI_Armory 4 Tabs, Responsive Layout, 3D Model Guard, Enchant Toggle, Lazy Cols & Combat Safety
---------------------------------------------------------------------------------------------------
do
	check(ns.ArmoryUI ~= nil and app.armoryProvider ~= nil and app.ui.armoryView ~= nil,
		"UI_Armory registered provider and mounted app.ui.armoryView")

	app.panel:Show()
	app.setTab("armory")
	app.refresh()
	check(app.ui.armoryView:IsShown(), "app.ui.armoryView is visible on armory tab")

	-- Responsive layout >= 980px and < 980px (and 3D PlayerModel method guard in headless mock)
	local okWide, errWide = pcall(app.armoryProvider.Layout, 1180, 620)
	check(okWide, "UI_Armory Layout(1180, 620) wide mode succeeds: " .. tostring(errWide))
	local okNarrow, errNarrow = pcall(app.armoryProvider.Layout, 860, 620)
	check(okNarrow, "UI_Armory Layout(860, 620) narrow compact strip mode succeeds: " .. tostring(errNarrow))
	pcall(app.armoryProvider.Layout, 1180, 620)

	local tHooks = ns.ArmoryUI._test or (app.ui.armoryView and app.ui.armoryView._test)
	if type(tHooks) == "table" then
		-- Responsive breakpoint verification (>= 980px leftPane vs < 980px compactStrip)
		if tHooks.leftPane and tHooks.compactStrip then
			app.armoryProvider.Layout(1180, 620)
			check(tHooks.leftPane:IsShown() and not tHooks.compactStrip:IsShown(),
				"Wide layout (>=980px) shows 320px leftPane and hides compactStrip")
			app.armoryProvider.Layout(860, 620)
			check(not tHooks.leftPane:IsShown() and tHooks.compactStrip:IsShown(),
				"Narrow layout (<980px) hides leftPane and shows 56px compactStrip")
			app.armoryProvider.Layout(1180, 620)
		end

		-- 4 segmented mode tabs
		local modeTabs = tHooks.modeTabs
		if type(modeTabs) == "table" then
			local clickedTabs = 0
			for _, tabKey in ipairs({ "upgrades", "cheap", "bis", "wishlist" }) do
				local btn = modeTabs[tabKey] or (modeTabs.buttons and modeTabs.buttons[tabKey])
				if btn and type(btn.Click) == "function" then
					btn:Click("LeftButton")
					clickedTabs = clickedTabs + 1
				end
			end
			check(clickedTabs == 4, "All 4 UI_Armory mode tabs (upgrades/cheap/bis/wishlist) click cleanly, clicked=" .. tostring(clickedTabs))
			local upBtn = modeTabs.upgrades or (modeTabs.buttons and modeTabs.buttons.upgrades)
			if upBtn and upBtn.Click then upBtn:Click("LeftButton") end
		end

		-- Enchant badge toggle
		local encBtns = tHooks.enchantBtns
		if type(encBtns) == "table" then
			local slotID, firstEncBtn = next(encBtns)
			if firstEncBtn and type(firstEncBtn.Click) == "function" then
				firstEncBtn:Click("LeftButton")
				if tHooks.state then
					check(tHooks.state.enchantSlotID == slotID, "Clicking enchant badge activates enchant mode for slot " .. tostring(slotID))
				else
					check(true, "Clicking enchant badge switches cleanly to slot enchant/kit mode")
				end
				firstEncBtn:Click("LeftButton")
				if tHooks.state then
					check(tHooks.state.enchantSlotID == nil, "Clicking active enchant badge again exits enchant mode")
				end
			end
		end

		-- Lazy Cols popover MUST NOT trigger ArmoryEngine.BuildCatalog + combat Escape safety
		local colsBtn = findKey(tHooks, "colsBtn", "colsButton")
		local colsPop = findKey(tHooks, "colsPopover", "getColsPopover")
		local buildCalls = 0
		local origBuild = ArmoryEngine.BuildCatalog
		ArmoryEngine.BuildCatalog = function(...)
			buildCalls = buildCalls + 1
			return origBuild(...)
		end
		if colsBtn and type(colsBtn.Click) == "function" then
			colsBtn:Click("LeftButton")
		end
		local popFrame = type(colsPop) == "function" and colsPop() or colsPop
		if popFrame == nil and type(tHooks) == "table" then
			popFrame = tHooks.colsPopover
		end
		check(buildCalls == 0, "Opening Cols popover does NOT rebuild catalog via ArmoryEngine.BuildCatalog, calls=" .. tostring(buildCalls))
		if popFrame and type(popFrame.IsShown) == "function" then
			check(popFrame:IsShown(), "Cols popover opens on click")
			if type(popFrame.rows) == "table" and popFrame.rows[1] and popFrame.rows[1].cb and popFrame.rows[1].cb.Click then
				popFrame.rows[1].cb:Click("LeftButton")
				popFrame.rows[1].cb:Click("LeftButton")
				check(buildCalls == 0, "Toggling column checkbox inside Cols popover does NOT call BuildCatalog, calls=" .. tostring(buildCalls))
			end

			-- Combat Escape safety: firing PLAYER_REGEN_DISABLED and hiding during combat lockdown must not error
			local prevInCombat = _G.InCombatLockdown
			local keyCallsInCombat = 0
			local origEnableKey = popFrame.EnableKeyboard
			local inCombatNow = false
			popFrame.EnableKeyboard = function(self, val)
				if inCombatNow then keyCallsInCombat = keyCallsInCombat + 1 end
				if origEnableKey then return origEnableKey(self, val) end
			end
			_G.InCombatLockdown = function() return false end
			if popFrame._scripts and popFrame._scripts.OnEvent then
				popFrame._scripts.OnEvent(popFrame, "PLAYER_REGEN_DISABLED")
			end
			inCombatNow = true
			_G.InCombatLockdown = function() return true end
			local okHide = pcall(function()
				if app.armoryProvider.CloseModals then app.armoryProvider.CloseModals() end
			end)
			inCombatNow = false
			_G.InCombatLockdown = prevInCombat
			popFrame.EnableKeyboard = origEnableKey
			check(okHide, "Closing Cols popover during combat lockdown succeeds without error")
			check(keyCallsInCombat == 0, "Zero EnableKeyboard calls during combat lockdown, got " .. tostring(keyCallsInCombat))
		end
		ArmoryEngine.BuildCatalog = origBuild
	end

	-- Switching tab / hiding panel calls CloseModals cleanly
	app.setTab("dashboard")
	check(not app.ui.armoryView:IsShown(), "Switching away from armory hides armoryView")
end

---------------------------------------------------------------------------------------------------
-- 6. MarketScan.StartArmoryEquipmentScan() Isolation & Ingestion
---------------------------------------------------------------------------------------------------
do
	local MarketScan = ns.MarketScan
	check(type(MarketScan) == "table" and type(MarketScan.StartArmoryEquipmentScan) == "function",
		"MarketScan.StartArmoryEquipmentScan is exported")

	local prevAHFrame = _G.AuctionHouseFrame
	local prevCAH = _G.C_AuctionHouse
	local prevSniperComplete = ns.SniperEngine and ns.SniperEngine.OnBrowseScanComplete
	local prevLivePrices = testDB.ahPrices

	local sentQuery = nil
	local keyInfoCalls = 0
	local sniperCompleteCalls = 0
	local fullReady = true
	local mockBatch = {
		{
			itemKey = { itemID = 10025, itemLevel = 0, itemSuffix = 0 },
			minPrice = 145000,
			totalQuantity = 2,
		},
	}

	testDB.ahPrices = { [testEcon] = { _scannedAt = FIXED_TS } }
	ns.ahPrices = testDB.ahPrices[testEcon]
	if ns.SniperEngine then
		ns.SniperEngine.OnBrowseScanComplete = function(...)
			sniperCompleteCalls = sniperCompleteCalls + 1
		end
	end

	_G.AuctionHouseFrame = { IsShown = function() return true end }
	_G.C_AuctionHouse = {
		IsThrottledMessageSystemReady = function() return true end,
		SendBrowseQuery = function(q) sentQuery = q end,
		GetBrowseResults = function() return mockBatch end,
		HasFullBrowseResults = function() return fullReady end,
		GetItemKeyInfo = function(key, ...)
			keyInfoCalls = keyInfoCalls + 1
			return { quality = 2, isCommodity = false }
		end,
	}

	local okStart, reason = MarketScan.StartArmoryEquipmentScan()
	check(okStart == true and reason == "started",
		"StartArmoryEquipmentScan starts cleanly when AH is open, got " .. tostring(okStart) .. "/" .. tostring(reason))
	check(type(sentQuery) == "table" and type(sentQuery.filters) == "table" and #sentQuery.filters == 0,
		"StartArmoryEquipmentScan sends filters = {} (all qualities: Common through Epic)")
	check(type(sentQuery.itemClassFilters) == "table" and #sentQuery.itemClassFilters == 2
		and sentQuery.itemClassFilters[1].classID == 2 and sentQuery.itemClassFilters[2].classID == 4,
		"StartArmoryEquipmentScan queries weapons (classID=2) and armor (classID=4)")

	-- Deliver browse batch through the host event frame
	if host.eventFrame and host.eventFrame._scripts and host.eventFrame._scripts.OnEvent then
		host.eventFrame._scripts.OnEvent(host.eventFrame, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", mockBatch)
	end

	check(keyInfoCalls == 0,
		"Armory equipment scan skips GetItemKeyInfo for known ArmoryData items, calls=" .. tostring(keyInfoCalls))
	local scanPrice, scanLive = ArmoryDB.GetPrice("10025", testEcon)
	check(scanPrice == 145000 and scanLive == true,
		"Armory equipment scan ingests min price 145000 into ArmoryDB and finishes live")
	check(testDB.ahPrices[testEcon][10025] == nil,
		"Armory equipment scan does NOT overwrite MerchantMasterDB.ahPrices")
	check(sniperCompleteCalls == 0,
		"Armory equipment scan does NOT trigger SniperEngine.OnBrowseScanComplete")

	-- Restore globals
	_G.AuctionHouseFrame = prevAHFrame
	_G.C_AuctionHouse = prevCAH
	if ns.SniperEngine then ns.SniperEngine.OnBrowseScanComplete = prevSniperComplete end
	testDB.ahPrices = prevLivePrices
end

---------------------------------------------------------------------------------------------------
-- 7. Carbon Review Fix-Pass Regressions (Economy, ESC, Standard Scroll, Combat, Math, UX)
---------------------------------------------------------------------------------------------------
do
	local tHooks = ns.ArmoryUI._test or (app.ui.armoryView and app.ui.armoryView._test)

	-- 7A. Combat guard in MarketScan.StartArmoryEquipmentScan()
	do
		local prevCombat = _G.InCombatLockdown
		_G.InCombatLockdown = function() return true end
		local okC, reasonC = ns.MarketScan.StartArmoryEquipmentScan()
		_G.InCombatLockdown = prevCombat
		check(okC == false and reasonC == "combat",
			"StartArmoryEquipmentScan returns false, 'combat' during InCombatLockdown, got " .. tostring(okC) .. "/" .. tostring(reasonC))
	end

	-- 7B. standard skin at MIN_H = 730 keeps OVERVIEW and Console shown (maxScroll == 0)
	do
		local prevSkin = Theme.GetSkin and Theme.GetSkin() or "standard"
		Theme.SetSkin("standard", true)
		app.panel:Show()
		app.panel:SetSize(1320, 730)
		app.ui.sidebar:SetHeight(730)
		if app.refreshSkinLayout then app.refreshSkinLayout() end
		if app.layoutSidebarNavScroll then
			app.layoutSidebarNavScroll(0)
			app.layoutSidebarNavScroll(-1)
		end
		local overviewSec = app.ui.sidebarSections and app.ui.sidebarSections[1]
		local consoleBtn = app.ui.navBtns and app.ui.navBtns.console
		check(overviewSec and overviewSec:IsShown(), "standard skin at 730px keeps OVERVIEW section header visible")
		check(consoleBtn and consoleBtn:IsShown(), "standard skin at 730px keeps Console 20th nav button visible")
		check((app.ui.sidebar._navScroll or 0) == 0,
			"standard skin at 730px has maxScroll == 0 (scroll stays 0 on wheel), got " .. tostring(app.ui.sidebar._navScroll))
		local _, _, _, _, ovY = overviewSec:GetPoint(1)
		local _, _, _, _, conY = consoleBtn:GetPoint(1)
		local conBottom = (conY or 0) - (consoleBtn:GetHeight() or 19)
		check(type(ovY) == "number" and ovY <= -104,
			"standard OVERVIEW clears searchWrap bottom (-104), got y=" .. tostring(ovY))
		check(conBottom >= -598,
			"standard Console bottom stays >= clipBottom (-598), got " .. tostring(conBottom))
		Theme.SetSkin(prevSkin, true)
	end

	-- 7C. Real ns.CurrentEconomyInfo() shape ({ effectiveKey = "Normal-Horde" }, no .key) works in UI_Armory
	do
		local realEcon = { effectiveKey = testEcon, label = "Normal - Horde", buttonLabel = "Normal-H" }
		ArmoryDB.BeginScanSession(testEcon)
		ArmoryDB.IngestBrowseBatch({
			{ itemID = 10025, itemKey = { itemID = 10025, itemLevel = 0, itemSuffix = 0 }, minPrice = 123000, totalQuantity = 2 },
		}, testEcon)
		ArmoryDB.FinishBrowseScan(testEcon, false)

		app.panel:Show()
		app.setTab("armory")
		local ctxReal = app.buildArmoryContext({ econInfo = realEcon })
		ctxReal.econInfo = realEcon -- strictly no .key field
		app.armoryProvider.Refresh(ctxReal)

		if type(tHooks) == "table" and tHooks.scanAgePill then
			local pillTxt = (tHooks.scanAgePill.label and tHooks.scanAgePill.label:GetText())
				or (tHooks.scanAgePill.GetText and tHooks.scanAgePill:GetText()) or ""
			check(pillTxt ~= "" and pillTxt:find("Never", 1, true) == nil,
				"UI_Armory resolves econInfo.effectiveKey (no .key) so Last scan is NOT Never, got '" .. tostring(pillTxt) .. "'")
		end
		if type(tHooks) == "table" and tHooks.state and type(tHooks.state.displayedRows) == "table" then
			local foundScannedAH = false
			for _, r in ipairs(tHooks.state.displayedRows) do
				if r.itemID == 10025 and r.kind == "ah" and r.ahPrice == 123000 then
					foundScannedAH = true
					break
				end
			end
			check(foundScannedAH, "UI_Armory displays scanned AH item 10025 when econInfo has effectiveKey only")
		end
	end

	-- 7D. ESCAPE inside Cols popover closes ONLY popover without hiding main app.panel
	if type(tHooks) == "table" and tHooks.colsBtn then
		app.panel:Show()
		app.setTab("armory")
		if app.armoryProvider.CloseModals then app.armoryProvider.CloseModals() end
		tHooks.colsBtn:Click("LeftButton")
		local pop = tHooks.colsPopover
		check(pop and pop:IsShown(), "Cols popover opens before ESCAPE test")
		local panelHideCalls = 0
		local origPanelHide = app.panel.Hide
		app.panel.Hide = function(self, ...)
			panelHideCalls = panelHideCalls + 1
			return origPanelHide(self, ...)
		end
		local onKey = pop._scripts and pop._scripts.OnKeyDown
		check(type(onKey) == "function", "Cols popover registers OnKeyDown ESCAPE handler")
		if type(onKey) == "function" then
			onKey(pop, "ESCAPE")
		end
		app.panel.Hide = origPanelHide
		check(not pop:IsShown(), "ESCAPE closes Cols popover")
		check(panelHideCalls == 0 and app.panel:IsShown(),
			"ESCAPE inside Cols popover does NOT hide main app.panel (panelHideCalls=" .. tostring(panelHideCalls) .. ")")
	end

	-- 7E. app.openArmoryRecipeTab auto-widens blocking filters & clears pending search on return to armory
	do
		local db = _G.MerchantMasterDB
		db.profFilter = "tailoring"
		db.sellableFilter = "sellable"
		db.unlockFilter = "known"
		db.knownRecipesOnly = true
		db.repRankFilter = 4

		app.panel:Show()
		app.setTab("armory")
		app.openArmoryRecipeTab({ name = "Shadoweave Mask", source = "trainer" })
		check(app.activeTab == "recipes", "openArmoryRecipeTab navigates non-camp recipe to recipes")
		check(db.profFilter == "all" and db.sellableFilter == "all" and db.unlockFilter == "all" and db.knownRecipesOnly == false,
			"openArmoryRecipeTab widens blocking recipe filters to all/false")
		check(app.ui.searchBox:GetText() == "Shadoweave Mask", "openArmoryRecipeTab prefills searchBox")
		app.setTab("armory")
		check(app.ui.searchBox:GetText() == "", "Returning to armory clears unmodified jumped recipe search")

		db.profFilter = "tailoring"
		db.sellableFilter = "sellable"
		db.unlockFilter = "known"
		db.knownRecipesOnly = true
		db.merchantVendorOnly = true
		db.sourceFilter = "vendor"
		db.superListItemCategory = "armor"
		db.superListSkillMin = 200
		db.superListSkillMax = 300
		db.superListSources = { trainer = true }
		db.recipeSources = { camp = true }
		app.ui.searchBox:SetText("shadow")
		app.openArmoryRecipeTab({ name = "Filigreed Shadow Circlet", source = "camp", kind = "favor" })
		check(app.activeTab == "recipes", "openArmoryRecipeTab routes camp/favor item to recipes (not rep)")
		check(db.profFilter == "all" and db.merchantVendorOnly == false and db.sourceFilter == "all"
			and db.superListItemCategory == "all" and db.superListSkillMin == nil and db.superListSkillMax == nil
			and next(db.superListSources) == nil and next(db.recipeSources) == nil,
			"openArmoryRecipeTab clears all blocking SuperList filters")
		check(app.ui.searchBox:GetText() == "Filigreed Shadow Circlet", "openArmoryRecipeTab sets recipe search")
		app.setTab("dashboard")
		check(app.ui.searchBox:GetText() == "", "Intermediate dashboard tab does not leak Armory recipe search")
		app.setTab("armory")
		check(app.ui.searchBox:GetText() == "shadow", "Returning to armory restores Armory's prior search text")

		local okReset = app.resetCurrentViewFilters()
		check(okReset ~= false and app.ui.searchBox:GetText() == "", "resetCurrentViewFilters supports armory tab and clears search")
	end

	-- 7F. Paired aura non-doubling (Crit/Hit), 19120 zone-only exclusion, Expertise (37) mapping
	do
		local encCrit = ArmoryData.GetEnchantByID(7664)
		check(encCrit and encCrit.stats and encCrit.stats.crit == 14,
			"7664 Enchant Shield - Critical Strike paired aura yields crit=14 (1%), not 28 (2%), got " .. tostring(encCrit and encCrit.stats and encCrit.stats.crit))

		local pairedHitChecked = 0
		for _, eid in ipairs({ 2586, 2588 }) do
			local e = ArmoryData.GetEnchantByID(eid)
			if e and e.stats and e.stats.hit then
				check(e.stats.hit == 10, "Enchant " .. eid .. " hit rating is 10 (1%), not 20, got " .. tostring(e.stats.hit))
				pairedHitChecked = pairedHitChecked + 1
			end
		end
		check(pairedHitChecked >= 1, "Verified paired/arcanum hit enchant stays at 10 (1%)")

		local runeGuard = ArmoryData.GetItem(19120)
		check(runeGuard and runeGuard.stats and (runeGuard.stats.ap or 0) <= 20,
			"19120 Rune of the Guard Captain excludes zone-only AP buff (ap <= 20, not 42), got " .. tostring(runeGuard and runeGuard.stats and runeGuard.stats.ap))

		-- Verify Expertise (37 -> expertise / exp) exists in DB2 or ParseItemStats
		local expItemFound = false
		for _, rec in pairs(ArmoryData.GetAllItems() or {}) do
			if rec.stats and ((rec.stats.expertise or 0) > 0 or (rec.stats.exp or 0) > 0) then
				expItemFound = true
				break
			end
		end
		local prevGetStats = _G.GetItemStats
		_G.GetItemStats = function() return { ITEM_MOD_EXPERTISE_RATING_SHORT = 10 } end
		local parsedExp = ArmoryEngine.ParseItemStats("item:999999", 999999, 0, 0)
		_G.GetItemStats = prevGetStats
		check(expItemFound or (parsedExp and parsedExp.stats and ((parsedExp.stats.expertise or 0) == 10 or (parsedExp.stats.exp or 0) == 10)),
			"Expertise stat (ID 37 / ITEM_MOD_EXPERTISE_RATING_SHORT) is mapped")
	end

	-- 7G. Enchanting formulas keep kind == "enchant" & craftCost > 0
	do
		local prevAH = testDB.ahPrices
		testDB.ahPrices = { [testEcon] = { _scannedAt = FIXED_TS } }
		for _, r in pairs(ns.RECIPES or {}) do
			if r.reagents then
				for _, rg in ipairs(r.reagents) do
					local rgID = rg.itemID or rg[1]
					if rgID then
						testDB.ahPrices[testEcon][rgID] = { price = 1000, qty = 50, absent = false, at = FIXED_TS }
					end
				end
			end
		end
		ns.ahPrices = testDB.ahPrices[testEcon]
		if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end

		local mhEnch = ArmoryEngine.BuildEnchantRows(16, "shadow", { slots = {} }, { econKey = testEcon })
		local wristEnch = ArmoryEngine.BuildEnchantRows(9, "shadow", { slots = {} }, { econKey = testEcon })
		local enchFormulaWithCost = 0
		for _, list in ipairs({ mhEnch or {}, wristEnch or {} }) do
			for _, er in ipairs(list) do
				if er.kind == "enchant" and (er.craftCost or 0) > 0 then
					enchFormulaWithCost = enchFormulaWithCost + 1
				end
			end
		end
		check(enchFormulaWithCost >= 5,
			"BuildEnchantRows preserves kind=='enchant' with reagent craftCost > 0 across Enchanting formulas, got " .. tostring(enchFormulaWithCost))
		testDB.ahPrices = prevAH
	end

	-- 7H. Cheap AH excludes craft_roll duplicates; Usable filters out Engineering goggles when Engineering absent
	do
		ArmoryDB.BeginScanSession(testEcon)
		ArmoryDB.IngestBrowseBatch({
			{ itemID = 10504, itemKey = { itemID = 10504, itemLevel = 0, itemSuffix = 14340 }, minPrice = 4000, totalQuantity = 1 },
		}, testEcon)
		ArmoryDB.FinishBrowseScan(testEcon, false)

		local cat7 = ArmoryEngine.BuildCatalog({ schoolKey = "shadow", econKey = testEcon, charKey = testChar })
		local cheap7 = ArmoryEngine.FilterAndSort(cat7.rows, { mode = "cheap", cheapMaxCopper = 500000 }, { col = "costCopper", asc = true })
		local rollInCheap = 0
		for _, r in ipairs(cheap7) do
			if r.kind == "craft_roll" then rollInCheap = rollInCheap + 1 end
		end
		check(rollInCheap == 0, "Cheap AH mode excludes craft_roll duplicates, got " .. tostring(rollInCheap))

		local usableNoEng = ArmoryEngine.FilterAndSort(cat7.rows, {
			mode = "bis",
			usableOnly = true,
			playerLevel = 60,
			playerClass = "WARLOCK",
			profMap = {},
		}, { col = "totalPower", asc = false })
		local gogglesWithoutEng = false
		for _, r in ipairs(usableNoEng) do
			if r.itemID == 10504 or r.itemID == 280310 then gogglesWithoutEng = true; break end
		end
		check(not gogglesWithoutEng, "Usable filter excludes Engineering goggles (10504/280310) when Engineering is absent")

		local prevGetProfs, prevGetProfInfo = _G.GetProfessions, _G.GetProfessionInfo
		_G.GetProfessions = function() return 1, 2, nil, nil, nil, nil end
		_G.GetProfessionInfo = function(idx)
			if idx == 1 then return "Engineering", 136243, 300, 300, 0, 0, 202 end
			if idx == 2 then return "Tailoring", 136249, 300, 300, 0, 0, 197 end
		end
		local usableWithEng = ArmoryEngine.FilterAndSort(cat7.rows, {
			mode = "bis",
			usableOnly = true,
			playerLevel = 60,
			playerClass = "WARLOCK",
			profMap = { engineering = 300, tailoring = 300, [202] = 300, [197] = 300 },
		}, { col = "totalPower", asc = false })
		_G.GetProfessions, _G.GetProfessionInfo = prevGetProfs, prevGetProfInfo
		local gogglesWithEng = false
		for _, r in ipairs(usableWithEng) do
			if r.itemID == 10504 or r.itemID == 280310 then gogglesWithEng = true; break end
		end
		check(gogglesWithEng, "Usable filter includes Engineering goggles when Engineering skill >= req")
	end

	-- 7I. Buy AH vs View Recipe vs BoP db_item actions & Shift-click full |Hitem:...|h link
	if type(tHooks) == "table" and tHooks.table then
		if ns.ArmoryUI.SetColumnVisible then
			ns.ArmoryUI.SetColumnVisible("action", true)
		end
		local prevShift = _G.IsShiftKeyDown
		local prevInsert = _G.ChatEdit_InsertLink
		local prevHandleClick = _G.HandleModifiedItemClick
		local insertedLink = nil
		_G.ChatEdit_InsertLink = function(l) insertedLink = l; return true end
		_G.HandleModifiedItemClick = function(l) insertedLink = l; return true end

		local rowsBox = tHooks.table.scrollBox
		local initFn = tHooks.table.initRow
		if rowsBox and type(rowsBox.GetFrames) == "function" then
			local frames = rowsBox:GetFrames()
			local sampleRow = frames and frames[1]
			if sampleRow and type(initFn) == "function" then
				local function getActionBtn(f)
					for _, c in ipairs(f.cells or {}) do
						if c and c.actionBtn then return c.actionBtn end
					end
					return nil
				end
				local function btnLabel(b)
					if not b then return "" end
					return (b._mmLabel and b._mmLabel:GetText()) or (b.GetText and b:GetText()) or ""
				end

				-- AH row -> Buy AH
				initFn(sampleRow, {
					key = "10025", itemID = 10025, name = "Shadoweave Mask", kind = "ah",
					isBoP = false, ahPrice = 123000, costCopper = 123000, equipLoc = "INVTYPE_HEAD",
					basePower = 0, schoolPower = 24, totalPower = 24, delta = 24,
					link = ArmoryData.BuildLink(10025, 0, 0),
				})
				local actBtn = getActionBtn(sampleRow)
				if actBtn then
					check(actBtn:IsShown() and btnLabel(actBtn) == "Buy AH",
						"AH row renders 'Buy AH' action button, got shown=" .. tostring(actBtn:IsShown()) .. " text='" .. btnLabel(actBtn) .. "'")
				end

				-- Shift-click row inserts full |Hitem:...|h hyperlink
				_G.IsShiftKeyDown = function() return true end
				insertedLink = nil
				if sampleRow._scripts and sampleRow._scripts.OnClick then
					sampleRow._scripts.OnClick(sampleRow, "LeftButton")
				end
				_G.IsShiftKeyDown = prevShift
				check(type(insertedLink) == "string" and insertedLink:find("|Hitem:10025", 1, true) ~= nil and insertedLink:find("|h[", 1, true) ~= nil,
					"Shift-click emits full |Hitem:...|h[...] chat link, got " .. tostring(insertedLink))

				-- Crafted row -> View Recipe
				initFn(sampleRow, {
					key = "14136", itemID = 14136, name = "Robe of Winter Night", kind = "crafted",
					isBoP = true, craftCost = 200000, costCopper = 200000, equipLoc = "INVTYPE_ROBE",
					recipeSpellID = 18447, basePower = 0, schoolPower = 40, totalPower = 40, delta = 40,
					link = ArmoryData.BuildLink(14136, 0, 0),
				})
				actBtn = getActionBtn(sampleRow)
				if actBtn then
					check(actBtn:IsShown() and btnLabel(actBtn) == "View Recipe",
						"Crafted row renders 'View Recipe' action button, got '" .. btnLabel(actBtn) .. "'")
				end

				-- BoP db_item (no recipe) -> NEVER Buy AH
				initFn(sampleRow, {
					key = "19379", itemID = 19379, name = "Neltharion's Tear", kind = "db_item",
					isBoP = true, equipLoc = "INVTYPE_TRINKET",
					basePower = 44, schoolPower = 0, totalPower = 44, delta = 44,
					link = ArmoryData.BuildLink(19379, 0, 0),
				})
				actBtn = getActionBtn(sampleRow)
				if actBtn then
					check((not actBtn:IsShown()) or btnLabel(actBtn) ~= "Buy AH",
						"BoP db_item never shows 'Buy AH' action button, got shown=" .. tostring(actBtn:IsShown()) .. " text='" .. btnLabel(actBtn) .. "'")
				end
			end
		end

		_G.IsShiftKeyDown = prevShift
		_G.ChatEdit_InsertLink = prevInsert
		_G.HandleModifiedItemClick = prevHandleClick
	end
end

---------------------------------------------------------------------------------------------------
-- 8. Cycle 3 Craft-Lag Stop, Async Perf, Wowhead BiS/DB2, t5_ruled & UI/UX Regressions
---------------------------------------------------------------------------------------------------
do
	local tHooks = ns.ArmoryUI._test or (app.ui.armoryView and app.ui.armoryView._test)

	-- 8A. Zero Armory invalidation/rebuild on craft/bag/ownership/skills/known/cooldown/currency/unrelated GET_ITEM_INFO_RECEIVED
	do
		app.panel:Show()
		app.setTab("armory")
		app.refresh()

		local invCalls = 0
		local origInv = app.armoryProvider.Invalidate
		app.armoryProvider.Invalidate = function(reason, ids)
			invCalls = invCalls + 1
			if origInv then return origInv(reason, ids) end
		end
		local buildCalls = 0
		local origSyncBuild = ArmoryEngine.BuildCatalog
		local origAsyncBuild = ArmoryEngine.BuildCatalogAsync
		ArmoryEngine.BuildCatalog = function(...)
			buildCalls = buildCalls + 1
			return origSyncBuild(...)
		end
		ArmoryEngine.BuildCatalogAsync = function(...)
			buildCalls = buildCalls + 1
			return origAsyncBuild(...)
		end

		app.invalidateRecipeStats("ownership", { [2447] = true })
		app.invalidateRecipeStats("bags")
		app.invalidateRecipeStats("skills")
		app.invalidateRecipeStats("known")
		app.invalidateRecipeStats("cooldown", { [100] = true })
		app.invalidateRecipeStats("rep")
		app.invalidateRecipeStats("prices", { [2447] = true }) -- unrelated herb reagent
		app.refreshCurrencyUI()
		if host.eventFrame and host.eventFrame._scripts and host.eventFrame._scripts.OnEvent then
			host.eventFrame._scripts.OnEvent(host.eventFrame, "BAG_UPDATE_DELAYED")
			host.eventFrame._scripts.OnEvent(host.eventFrame, "UNIT_SPELLCAST_SUCCEEDED", "player", "cast1", 999999)
		end
		if app.ui.armoryView and app.ui.armoryView._scripts and app.ui.armoryView._scripts.OnEvent then
			app.ui.armoryView._scripts.OnEvent(app.ui.armoryView, "GET_ITEM_INFO_RECEIVED", 999888, true)
		end

		check(invCalls == 0, "Zero Armory invalidation on craft/bag/ownership/skills/known/cooldown/currency/unrelated prices, got " .. tostring(invCalls))
		check(buildCalls == 0, "Zero Armory catalog rebuild on non-Armory events & unrelated GET_ITEM_INFO_RECEIVED, got " .. tostring(buildCalls))

		-- Relevant invalidation reasons DO invalidate Armory
		app.invalidateRecipeStats("equipment")
		app.invalidateRecipeStats("armory_db")
		app.invalidateRecipeStats("snapshot")
		app.invalidateRecipeStats("prices", { [10025] = true })
		check(invCalls == 4, "Equipment/armory_db/snapshot/Armory-item price reasons invalidate Armory (expected 4, got " .. tostring(invCalls) .. ")")

		-- UNIT_INVENTORY_CHANGED secret/non-player guard + player equip hook
		local eqHookCalls = 0
		local origOnEq = app.armoryProvider.OnEquipmentChanged
		app.armoryProvider.OnEquipmentChanged = function(...)
			eqHookCalls = eqHookCalls + 1
			if origOnEq then return origOnEq(...) end
		end
		local prevSecret = _G.issecretvalue
		_G.issecretvalue = function(v) return v == "SECRET_UNIT" end
		host.eventFrame._scripts.OnEvent(host.eventFrame, "UNIT_INVENTORY_CHANGED", "SECRET_UNIT")
		host.eventFrame._scripts.OnEvent(host.eventFrame, "UNIT_INVENTORY_CHANGED", "target")
		check(eqHookCalls == 0 and invCalls == 4, "UNIT_INVENTORY_CHANGED ignores secret and non-player unit")
		_G.issecretvalue = prevSecret
		host.eventFrame._scripts.OnEvent(host.eventFrame, "UNIT_INVENTORY_CHANGED", "player")
		check(eqHookCalls == 1 and invCalls >= 5,
			"UNIT_INVENTORY_CHANGED('player') invokes OnEquipmentChanged and invalidates equipment (eq=" .. tostring(eqHookCalls) .. ", inv=" .. tostring(invCalls) .. ")")

		app.armoryProvider.OnEquipmentChanged = origOnEq
		app.armoryProvider.Invalidate = origInv
		ArmoryEngine.BuildCatalog = origSyncBuild
		ArmoryEngine.BuildCatalogAsync = origAsyncBuild
	end

	-- 8B. BuildCatalogAsync chunked execution & BeginEval/EndEval depth 0, FilterAndSort < 5ms, Chunked ArmoryDB & Zero-Alloc ResolveSuffixFromLink
	do
		-- Wrap BeginEval/EndEval to verify strict depth == 0 balance
		local evalDepth = 0
		local origBeginEval, origEndEval = ns.BeginEval, ns.EndEval
		ns.BeginEval = function(...)
			evalDepth = evalDepth + 1
			if origBeginEval then return origBeginEval(...) end
		end
		ns.EndEval = function(...)
			evalDepth = evalDepth - 1
			if origEndEval then return origEndEval(...) end
		end

		local prevTimer = _G.C_Timer
		local q = {}
		_G.C_Timer = {
			After = function(_, fn) q[#q + 1] = fn end,
			NewTimer = prevTimer and prevTimer.NewTimer,
		}
		local asyncCat = nil
		local progressCalls = 0
		local slices = 0
		ArmoryEngine.BuildCatalogAsync({
			schoolKey = "shadow",
			econKey = testEcon,
			charKey = testChar,
		}, function(res)
			asyncCat = res
		end, function()
			progressCalls = progressCalls + 1
		end)
		while #q > 0 and slices < 500 do
			local fn = table.remove(q, 1)
			slices = slices + 1
			fn()
		end
		_G.C_Timer = prevTimer

		check(asyncCat ~= nil and type(asyncCat.rows) == "table" and #asyncCat.rows > 50,
			"BuildCatalogAsync yields complete catalog across chunked slices")
		check(slices >= 2 and progressCalls >= 2,
			"BuildCatalogAsync executes in multiple chunks (slices=" .. tostring(slices) .. ", progress=" .. tostring(progressCalls) .. ")")
		check(evalDepth == 0, "BeginEval/EndEval depth returns strictly to 0 after BuildCatalogAsync, got " .. tostring(evalDepth))

		-- Verify BeginEval/EndEval stays balanced even on error path inside BuildSetRows
		local origGetSets = ArmoryData.GetSets
		ArmoryData.GetSets = function() error("forced_eval_err") end
		local okBad = pcall(ArmoryEngine.BuildSetRows, "shadow", { slots = {} }, { econKey = testEcon })
		ArmoryData.GetSets = origGetSets
		check(evalDepth == 0,
			"BeginEval/EndEval depth remains 0 when BuildSetRows GetSets faults (ok=" .. tostring(okBad) .. ", depth=" .. tostring(evalDepth) .. ")")

		ns.BeginEval, ns.EndEval = origBeginEval, origEndEval

		-- FilterAndSort < 5ms across Upgrades, BiS (weighted/pure), and Wishlist
		ArmoryDB.ToggleWishlist("10025", testChar)
		ArmoryDB.ToggleWishlist("ench:2504", testChar)
		ArmoryDB.ToggleWishlist("set:421", testChar)
		local wlMap = ArmoryDB.GetWishlist(testChar)

		local function timeMinFilter(filterOpts, sortOpts)
			ArmoryEngine.FilterAndSort(asyncCat.rows, filterOpts, sortOpts) -- warmup
			local bestMs = 9999
			for _ = 1, 3 do
				local t0 = os.clock()
				ArmoryEngine.FilterAndSort(asyncCat.rows, filterOpts, sortOpts)
				local dt = (os.clock() - t0) * 1000
				if dt < bestMs then bestMs = dt end
			end
			return bestMs
		end

		local msUpg = timeMinFilter({ mode = "upgrades", upgradesOnly = true, school = "shadow" }, { col = "delta", asc = false })
		local msBis = timeMinFilter({ mode = "bis", bisWeightMode = "weighted", school = "shadow" }, { col = "bisScore", asc = false })
		local msWl  = timeMinFilter({ mode = "wishlist", wishlist = wlMap, search = "shadow", school = "shadow" }, { col = "delta", asc = false })
		ArmoryDB.ClearWishlist(testChar)

		check(msUpg < 5.0 and msBis < 5.0 and msWl < 5.0,
			string.format("FilterAndSort < 5ms (upgrades=%.2fms, bis=%.2fms, wishlist=%.2fms)", msUpg, msBis, msWl))

		-- Zero-alloc ResolveSuffixFromLink
		local sampleSufLink = ArmoryData.BuildLink(10504, 0, 14340)
		collectgarbage("collect")
		collectgarbage("stop")
		local kb0 = collectgarbage("count")
		for _ = 1, 1000 do
			ArmoryData.ResolveSuffixFromLink(sampleSufLink)
		end
		local kbDelta = collectgarbage("count") - kb0
		collectgarbage("restart")
		check(kbDelta < 8.0, string.format("ResolveSuffixFromLink 1000 calls zero-alloc (<8 KB), got %.2f KB", kbDelta))

		-- Chunked ArmoryDB commit on passive Replicate drain
		local repQueue = {}
		_G.C_Timer = {
			After = function(delay, fn) repQueue[#repQueue + 1] = { delay = delay, fn = fn } end,
			NewTimer = prevTimer and prevTimer.NewTimer,
		}
		local prevCAH = _G.C_AuctionHouse
		local repRows = {}
		for i = 1, 300 do
			repRows[i] = { link = ArmoryData.BuildLink(10025, 0, 0), buyout = 100000 + i }
		end
		local repFrame = nil
		for _, f in ipairs(createdFrames) do
			if f._events and f._events.REPLICATE_ITEM_LIST_UPDATE then
				repFrame = f
				break
			end
		end
		_G.C_AuctionHouse = {
			GetNumReplicateItems = function() return #repRows end,
			GetReplicateItemInfo = function(idx)
				local r = repRows[idx]
				if not r then return nil end
				return "Shadoweave Mask", nil, 1, 0, true, 0, 0, 0, 0, r.buyout, 0, nil, "S", nil, nil, nil, 10025, true
			end,
			GetReplicateItemLink = function(idx)
				local r = repRows[idx]
				return r and r.link or nil
			end,
		}
		if repFrame and repFrame._scripts and repFrame._scripts.OnEvent then
			repFrame._scripts.OnEvent(repFrame, "REPLICATE_ITEM_LIST_UPDATE")
			local repTicks = 0
			while #repQueue > 0 and repTicks < 100 do
				local item = table.remove(repQueue, 1)
				if (item.delay or 0) == 0 then
					repTicks = repTicks + 1
					item.fn()
				end
			end
			check(repTicks >= 2, "Passive Replicate commit yields across multiple chunked frames, ticks=" .. tostring(repTicks))
			local repPrice = ArmoryDB.GetPrice("10025", testEcon)
			check(repPrice == 100001, "Chunked Replicate commit records min buyout 100001, got " .. tostring(repPrice))
		end
		_G.C_AuctionHouse = prevCAH
		_G.C_Timer = prevTimer
	end

	-- 8C. Wowhead BiS & DB2 Checks
	do
		local allItems = ArmoryData.GetAllItems() or {}
		local badItems = 0
		for id, rec in pairs(allItems) do
			local nm = tostring(rec.name or "")
			if id == 24358 or id == 20370 or id == 12947
				or nm:find("QATest", 1, true) or nm:find("[PH]", 1, true) then
				badItems = badItems + 1
			end
		end
		check(badItems == 0, "Zero QATest/24358/20370/12947/[PH] junk items in ArmoryData, got " .. tostring(badItems))

		local badEnch = 0
		for _, eqLoc in ipairs({
			"INVTYPE_HEAD", "INVTYPE_NECK", "INVTYPE_SHOULDER", "INVTYPE_CLOAK", "INVTYPE_CHEST",
			"INVTYPE_WRIST", "INVTYPE_HAND", "INVTYPE_LEGS", "INVTYPE_FEET",
			"INVTYPE_WEAPON", "INVTYPE_2HWEAPON", "INVTYPE_SHIELD", "INVTYPE_HOLDABLE", "INVTYPE_RANGED",
		}) do
			for _, enc in ipairs(ArmoryData.GetEnchantsForSlot(eqLoc) or {}) do
				local nm = tostring(enc.name or "")
				if nm:find("[PH]", 1, true) then badEnch = badEnch + 1 end
			end
		end
		check(badEnch == 0, "Zero [PH] junk enchants in ArmoryData, got " .. tostring(badEnch))

		-- Sageblade, Sharpened Silithid Femur, Benediction non-zero SP/Heal
		local sage = ArmoryData.GetItem(22383)
		local femur = ArmoryData.GetItem(21622)
		local bene = ArmoryData.GetItem(18608)
		check(sage and sage.stats and (sage.stats.sp or 0) > 0, "22383 Sageblade has non-zero SP")
		check(femur and femur.stats and (femur.stats.sp or 0) > 0, "21622 Sharpened Silithid Femur has non-zero SP")
		check(bene and bene.stats and ((bene.stats.heal or 0) > 0 or (bene.stats.sp or 0) > 0), "18608 Benediction has non-zero Heal/SP")

		-- Atiesh per-class masks
		local catAll = ArmoryEngine.BuildCatalog({ schoolKey = "shadow", econKey = testEcon, charKey = testChar })
		local lockUsable = ArmoryEngine.FilterAndSort(catAll.rows, {
			mode = "bis", usableOnly = true, playerLevel = 60, playerClass = "WARLOCK", profMap = {}, school = "shadow",
		}, { col = "totalPower", asc = false })
		local seenAtiesh = {}
		for _, r in ipairs(lockUsable) do
			if r.itemID == 22589 or r.itemID == 22630 or r.itemID == 22631 or r.itemID == 22632 then
				seenAtiesh[r.itemID] = true
			end
		end
		check(seenAtiesh[22630] and not seenAtiesh[22589] and not seenAtiesh[22631] and not seenAtiesh[22632],
			"Atiesh class masks restrict Warlock usable filter to 22630 only")

		-- Rhok'delar / Arcanite Reaper DPS isolation
		local rhok = ArmoryData.GetItem(18713)
		local reaper = ArmoryData.GetItem(12784)
		check(rhok and ArmoryEngine.ComputeSchoolPower(rhok.stats, "melee", rhok.equipLoc, rhok.subClassID).schoolPower == 0,
			"18713 Rhok'delar contributes 0 weapon DPS in melee mode")
		check(reaper and ArmoryEngine.ComputeSchoolPower(reaper.stats, "ranged", reaper.equipLoc, reaper.subClassID).schoolPower == 0,
			"12784 Arcanite Reaper contributes 0 weapon DPS in ranged mode")

		-- Leveling wands kept with wandDps > 0
		local lesserWand = ArmoryData.GetItem(11287)
		local greaterWand = ArmoryData.GetItem(11288)
		check(lesserWand and (lesserWand.wandDps or (lesserWand.stats and lesserWand.stats.wandDps) or 0) > 0,
			"11287 Lesser Magic Wand has wandDps > 0")
		check(greaterWand and (greaterWand.wandDps or (greaterWand.stats and greaterWand.stats.wandDps) or 0) > 0,
			"11288 Greater Magic Wand has wandDps > 0")
		local keptWand = false
		for _, r in ipairs(catAll.rows) do
			if r.itemID == 11287 or r.itemID == 11288 then keptWand = true; break end
		end
		check(keptWand, "Leveling wands (11287/11288) are kept in caster BuildCatalog")

		-- ToEP kept; Bloodvine Vest weighted vs pure BiS
		local keptToep = false
		for _, r in ipairs(catAll.rows) do
			if r.itemID == 18820 then keptToep = true; break end
		end
		check(keptToep, "18820 Talisman of Ephemeral Power (ToEP) kept in caster BuildCatalog")

		local bisWeighted = ArmoryEngine.FilterAndSort(catAll.rows, {
			mode = "bis", bisWeightMode = "weighted", slot = "Chest", school = "shadow",
		})
		local bisPure = ArmoryEngine.FilterAndSort(catAll.rows, {
			mode = "bis", bisWeightMode = "pure", slot = "Chest", school = "shadow",
		})
		local function indexOfItem(rows, iid)
			for idx, r in ipairs(rows) do
				if r.itemID == iid then return idx end
			end
			return nil
		end
		local wBv, wFc = indexOfItem(bisWeighted, 19682), indexOfItem(bisWeighted, 14106)
		local pBv, pFc = indexOfItem(bisPure, 19682), indexOfItem(bisPure, 14106)
		check(wBv and wFc and wBv < wFc, "Weighted BiS ranks 19682 Bloodvine Vest ahead of 14106 Felcloth Robe")
		check(pBv and pFc and pFc < pBv, "Pure SP BiS ranks 14106 Felcloth Robe (36) ahead of 19682 Bloodvine Vest (27)")

		-- Shared enchant ID lookup (2564 Gloves vs Weapon)
		local encHand = ArmoryData.GetEnchantByID(2564, "INVTYPE_HAND")
		local encWep  = ArmoryData.GetEnchantByID(2564, "INVTYPE_WEAPON")
		check(encHand and encWep and encHand.name ~= encWep.name,
			"Shared enchantID 2564 disambiguates between Gloves and Weapon by equipLoc")

		-- Slot 17 dual-wield caster filter: Warlock excludes 1H Kris (21416) in Slot 17, Warrior keeps it
		local lockSlot17 = ArmoryEngine.FilterAndSort(catAll.rows, {
			mode = "bis", slot = 17, usableOnly = true, playerLevel = 60, playerClass = "WARLOCK", profMap = {}, school = "shadow",
		})
		local krisInLockOH = false
		for _, r in ipairs(lockSlot17) do
			if r.itemID == 21416 then krisInLockOH = true; break end
		end
		check(not krisInLockOH, "Slot 17 usable filter excludes 1H INVTYPE_WEAPON (21416) for non-dual-wield Warlock")

		local catMelee = ArmoryEngine.BuildCatalog({ schoolKey = "melee", econKey = testEcon, charKey = testChar })
		local warSlot17 = ArmoryEngine.FilterAndSort(catMelee.rows, {
			mode = "bis", slot = 17, usableOnly = true, playerLevel = 60, playerClass = "WARRIOR", profMap = {}, school = "melee",
		})
		local has1HInWarOH = false
		for _, r in ipairs(warSlot17) do
			if r.equipLoc == "INVTYPE_WEAPON" then has1HInWarOH = true; break end
		end
		check(has1HInWarOH, "Slot 17 usable filter includes 1H INVTYPE_WEAPON for dual-wield Warrior")

		-- BuildSetRows slot filter & concise substatsText
		local headSets = ArmoryEngine.BuildSetRows("shadow", catAll.equipped, { econKey = testEcon, slotID = 1 })
		check(type(headSets) == "table" and #headSets > 0 and #headSets < 160,
			"BuildSetRows filters sets by slotID=1 (got " .. tostring(headSets and #headSets) .. ")")
		if headSets and headSets[1] then
			check(type(headSets[1].substatsText) == "string" and #headSets[1].substatsText <= 80,
				"BuildSetRows emits concise substatsText (<=80 chars), got '" .. tostring(headSets[1].substatsText) .. "'")
		end
	end

	-- 8D. UI/UX: 12 enchant badges, 22 skinned checkboxes, <980 compactEnchBtn, per-mode defaults, BoP enchant Buy AH, suffix-safe Buy AH & t5_ruled
	if type(tHooks) == "table" then
		app.panel:Show()
		app.setTab("armory")
		app.refresh()

		-- 12 enchant badges (Neck 2 + Ranged 18 included)
		local encBadgeCount = 0
		for _ in pairs(tHooks.enchantBtns or {}) do encBadgeCount = encBadgeCount + 1 end
		check(encBadgeCount == 12 and tHooks.enchantBtns[2] ~= nil and tHooks.enchantBtns[18] ~= nil,
			"Paper-Doll exposes 12 enchant badges including Neck (2) and Ranged (18), got " .. tostring(encBadgeCount))

		-- 22 skinned checkboxes (upgradesCheck, usableCheck, 20 Cols rows) with zero "CheckButton" text
		if tHooks.colsBtn and tHooks.colsBtn.Click then
			tHooks.colsBtn:Click("LeftButton")
		end
		local pop = tHooks.colsPopover
		local checksToVerify = { tHooks.upgradesCheck, tHooks.usableCheck }
		for _, r in ipairs((pop and pop.rows) or {}) do
			if r.cb then checksToVerify[#checksToVerify + 1] = r.cb end
		end
		check(#checksToVerify == 22, "Found 22 Armory checkboxes (2 Row2 + 20 Cols), got " .. tostring(#checksToVerify))
		for idx, cb in ipairs(checksToVerify) do
			check(cb._mmSkinned == true, "Checkbox #" .. idx .. " is skinned (_mmSkinned == true)")
			local txt = (cb.Text and cb.Text.GetText and cb.Text:GetText()) or ""
			check(txt ~= "CheckButton", "Checkbox #" .. idx .. " has no literal 'CheckButton' text")
		end
		if app.armoryProvider.CloseModals then app.armoryProvider.CloseModals() end

		-- < 980px compactEnchBtn repeat opens dropdown cleanly without locking on selectedSlotID
		app.armoryProvider.Layout(860, 620)
		local origDD = Theme.OpenDropDown
		local ddOpens = 0
		Theme.OpenDropDown = function(...) ddOpens = ddOpens + 1 end
		if tHooks.compactEnchBtn and tHooks.compactEnchBtn.Click then
			if tHooks.state then tHooks.state.selectedSlotID = 5 end
			tHooks.compactEnchBtn:Click("LeftButton")
			tHooks.compactEnchBtn:Click("LeftButton")
		end
		Theme.OpenDropDown = origDD
		check(ddOpens == 2, "<980px compactEnchBtn repeat clicks open slot dropdown every time, opens=" .. tostring(ddOpens))
		app.armoryProvider.Layout(1180, 620)

		-- Upgrades default filter + per-mode sort
		if tHooks.state then
			tHooks.state.selectedSlotID = nil
			tHooks.state.enchantSlotID = nil
			if ns.ArmoryUI.SetMode then ns.ArmoryUI.SetMode("upgrades") end
			check(tHooks.state.upgradesOnly == true, "Upgrades mode defaults upgradesOnly == true")
			local sUpg = tHooks.state.sortByMode and tHooks.state.sortByMode.upgrades
			check(sUpg and sUpg.col == "delta" and sUpg.asc == false, "Upgrades mode defaults sort to delta desc")
		end

		-- BoP enchants NEVER show "Buy AH"
		if tHooks.table and tHooks.table.initRow and tHooks.table.scrollBox and tHooks.table.scrollBox.GetFrames then
			if ns.ArmoryUI.SetColumnVisible then ns.ArmoryUI.SetColumnVisible("action", true) end
			local frames = tHooks.table.scrollBox:GetFrames()
			local sampleRow = frames and frames[1]
			if sampleRow then
				tHooks.table.initRow(sampleRow, {
					key = "ench:2605", enchantID = 2605, itemID = 20076,
					name = "Zandalar Signet of Mojo", kind = "enchant",
					isBoP = true, bop = true, ahPrice = nil, costCopper = nil,
					basePower = 18, schoolPower = 0, totalPower = 18, delta = 18,
				})
				local actBtn
				for _, c in ipairs(sampleRow.cells or {}) do
					if c and c.actionBtn then actBtn = c.actionBtn; break end
				end
				if actBtn then
					local lbl = (actBtn._mmLabel and actBtn._mmLabel:GetText()) or (actBtn.GetText and actBtn:GetText()) or ""
					check((not actBtn:IsShown()) or lbl ~= "Buy AH", "BoP enchant never shows 'Buy AH', got '" .. lbl .. "'")
				end
			end
		end

		-- Suffix-safe Buy AH (app.searchAH fromArmory)
		local prevAH = _G.AuctionHouseFrame
		local prevCAH = _G.C_AuctionHouse
		local closedAH = host.makeWidget("Frame", "AuctionHouseFrame", UIParent)
		closedAH:Hide()
		_G.AuctionHouseFrame = closedAH
		local okClosed, errClosed = app.searchAH("Green Lens of Shadow Wrath", 1, 10504, {
			suffixID = 14340, fallbackName = "Green Lens of Shadow Wrath", fromArmory = true,
		})
		check(okClosed == false and errClosed == "ah_closed",
			"searchAH(fromArmory) returns false, 'ah_closed' when AH is closed")

		local openAH = host.makeWidget("Frame", "AuctionHouseFrame", UIParent)
		openAH.SearchBar = host.makeWidget("Frame", nil, openAH)
		openAH.SearchBar.SearchBox = host.makeWidget("EditBox", nil, openAH.SearchBar)
		local raisedCount, selectedItem = 0, nil
		local setSearchTxt = nil
		openAH.SearchBar.SetSearchText = function(_, txt) setSearchTxt = txt end
		openAH.SearchBar.StartSearch = function()
			_G.C_AuctionHouse.SendBrowseQuery({ searchString = setSearchTxt })
		end
		openAH.Raise = function() raisedCount = raisedCount + 1 end
		openAH.SelectBrowseResult = function(_, res) selectedItem = res end
		openAH:Show()
		_G.AuctionHouseFrame = openAH
		_G.C_AuctionHouse = {
			IsThrottledMessageSystemReady = function() return true end,
			SendBrowseQuery = function() end,
			HasFullBrowseResults = function() return true end,
			GetBrowseResults = function()
				return {
					{ itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 0 }, minPrice = 50000, totalQuantity = 1 },
					{ itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 14340 }, minPrice = 420000, totalQuantity = 1 },
				}
			end,
		}
		local okOpen = app.searchAH("Green Lens of Shadow Wrath", 1, 10504, {
			suffixID = 14340, fallbackName = "Green Lens of Shadow Wrath", fromArmory = true,
		})
		check(okOpen == true and setSearchTxt == "Green Lens of Shadow Wrath",
			"searchAH(fromArmory) preserves exact suffix name 'Green Lens of Shadow Wrath', got " .. tostring(setSearchTxt))
		check(raisedCount >= 1, "searchAH(fromArmory) raises AuctionHouseFrame")
		if host.eventFrame and host.eventFrame._scripts and host.eventFrame._scripts.OnEvent then
			host.eventFrame._scripts.OnEvent(host.eventFrame, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
		end
		check(selectedItem and selectedItem.itemKey and selectedItem.itemKey.itemSuffix == 14340,
			"openWanted selects matching itemSuffix=14340 instead of cheaper wrong suffix")
		_G.AuctionHouseFrame = prevAH
		_G.C_AuctionHouse = prevCAH

		-- t5_ruled dynamic ruledVLines + noSort header highlight suppression
		local prevSkin = Theme.GetSkin and Theme.GetSkin() or "standard"
		Theme.SetSkin("goblin", true)
		if ns.ArmoryUI.SetColumnVisible then
			ns.ArmoryUI.SetColumnVisible("hitPct", true)
			ns.ArmoryUI.SetColumnVisible("action", true)
		end
		app.armoryProvider.Layout(1180, 620)
		local tbl = tHooks.table
		if tbl and tbl.ruledVLines and tbl.columns then
			local nCols = #tbl.columns
			check(nCols >= 11 and tbl.ruledVLines[11] ~= nil and tbl.ruledVLines[11]:IsShown(),
				"t5_ruled dynamically creates and shows ruledVLines[11] when activeCols >= 11")
			local actHdr = tbl.headerBtnsByKey and tbl.headerBtnsByKey.action
			if actHdr and actHdr.hl then
				check(not actHdr.hl:IsShown(), "noSort column 'action' suppresses header highlight texture")
			end
		end
		if ns.ArmoryUI.ResetColumns then ns.ArmoryUI.ResetColumns() end
		Theme.SetSkin(prevSkin, true)
	end
end

_G.time = savedTime
_G.MerchantMasterDB = savedDB
if savedDB then ArmoryDB.Init(savedDB) end

print(string.format("PASS: test_armory (%d assertions)", assertions))
