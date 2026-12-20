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

	-- F18: Zero-login-decode GetSellPriceIfLoaded & static SELL_PRICE_MEDIANS before EnsureLoaded()
	check(type(ns.ArmoryData.GetSellPriceIfLoaded) == "function", "F18: ArmoryData.GetSellPriceIfLoaded exported")
	local preSp, preDyn = ns.ArmoryData.GetSellPriceIfLoaded(10504)
	check(preSp == nil and preDyn == nil and ns.ArmoryData.IsLoaded() == false,
		"F18: GetSellPriceIfLoaded returns nil, nil without triggering synchronous EnsureLoaded()")
	check(type(ns.ArmoryData.SELL_PRICE_MEDIANS) == "table", "F18: ArmoryData.SELL_PRICE_MEDIANS static table exported")
	local expectedBrackets = { "1_19", "20_29", "30_39", "40_49", "50_59", "60" }
	local expectedKinds = { "weapon_2h", "weapon_1h", "armor_heavy", "jewelry", "armor_std" }
	for _, brk in ipairs(expectedBrackets) do
		local brow = ns.ArmoryData.SELL_PRICE_MEDIANS[brk]
		check(type(brow) == "table", "F18: SELL_PRICE_MEDIANS has bracket " .. brk)
		for _, kind in ipairs(expectedKinds) do
			check(type(brow[kind]) == "number" and brow[kind] > 0,
				"F18: SELL_PRICE_MEDIANS[" .. brk .. "][" .. kind .. "] > 0, got " .. tostring(brow[kind]))
		end
	end

	check(#host.tocFiles == host.COUNTS.tocFiles,
		"MerchantMaster.toc lists exactly " .. tostring(host.COUNTS.tocFiles) .. " Lua files, got " .. tostring(#host.tocFiles))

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

	check(ArmoryData.CRAFT_SUFFIX_ITEMS == nil, "AH-054: Dead ArmoryData.CRAFT_SUFFIX_ITEMS table removed")
	local suffixCount = 0
	for id in pairs(ArmoryData.GetAllItems()) do
		if ArmoryData.GetCraftSuffixPool(id) ~= nil then suffixCount = suffixCount + 1 end
	end
	check(suffixCount >= 17, "At least 17 random-suffix crafted items registered, got " .. tostring(suffixCount))

	-- 2A2. F18 DB2 SellPrice baking (>0, explicit 0c, nil absent Forever custom BoEs) & GetSellPriceIfLoaded
	local glSp, glDyn = ArmoryData.GetSellPriceIfLoaded(10504)
	check(greenLens and type(greenLens.sellPrice) == "number" and greenLens.sellPrice > 0
		and glSp == greenLens.sellPrice and glDyn == 0,
		"F18: 10504 Green Lens has positive DB2 sellPrice=" .. tostring(glSp) .. " dynFlags=" .. tostring(glDyn))
	local soj = ArmoryData.GetItem(873)
	local sojSp, sojDyn = ArmoryData.GetSellPriceIfLoaded(873)
	check(soj and type(soj.sellPrice) == "number" and soj.sellPrice > 0 and sojSp == soj.sellPrice and sojDyn == 3,
		"F18: 873 Staff of Jordan Classic Era fallback preserves DB2 sellPrice & dynFlags=3")
	local customEpic = ArmoryData.GetItem(273884)
	local ceSp, ceDyn = ArmoryData.GetSellPriceIfLoaded(273884)
	check(customEpic and customEpic.sellPrice == nil and ceSp == nil and ceDyn == 1,
		"F18: 273884 Forever custom crafted BoE absent from ItemSparse decodes sellPrice=nil (not 0)")
	local badSp1, badDyn1 = ArmoryData.GetSellPriceIfLoaded(nil)
	local badSp2, badDyn2 = ArmoryData.GetSellPriceIfLoaded(999999999)
	check(badSp1 == nil and badDyn1 == nil and badSp2 == nil and badDyn2 == nil,
		"F18: GetSellPriceIfLoaded returns nil, nil on invalid/unknown IDs")

	local boePos, boeZero, boeNil, sampleZeroID = 0, 0, 0, nil
	for id, rec in pairs(allItems) do
		if not rec.bop and (rec.q or 0) >= 2 then
			if rec.sellPrice == nil then
				boeNil = boeNil + 1
			elseif rec.sellPrice == 0 then
				boeZero = boeZero + 1
				if not sampleZeroID then sampleZeroID = id end
			elseif rec.sellPrice > 0 then
				boePos = boePos + 1
			end
		end
	end
	check(boePos >= 4000 and boeZero >= 100 and boeNil >= 60,
		string.format("F18: BoE q>=2 DB2 SellPrice distribution (pos=%d zero=%d nil=%d)", boePos, boeZero, boeNil))
	check(sampleZeroID ~= nil, "F18: Found genuine 0c DB2 BoE sample")
	local zSp, zDyn = ArmoryData.GetSellPriceIfLoaded(sampleZeroID)
	check(zSp == 0 and type(zDyn) == "number",
		"F18: Genuine 0c DB2 BoE (" .. tostring(sampleZeroID) .. ") decodes sellPrice==0 (not nil)")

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

	_G.Enum = _G.Enum or {}
	local prevAHFilter7 = _G.Enum.AuctionHouseFilter
	_G.Enum.AuctionHouseFilter = {
		UncommonQuality = 3,
		RareQuality = 4,
		EpicQuality = 5,
		LegendaryQuality = 6,
	}
	local okStart, reason = MarketScan.StartArmoryEquipmentScan()
	_G.Enum.AuctionHouseFilter = prevAHFilter7
	check(okStart == true and reason == "started",
		"StartArmoryEquipmentScan starts cleanly when AH is open, got " .. tostring(okStart) .. "/" .. tostring(reason))
	check(type(sentQuery) == "table" and type(sentQuery.filters) == "table" and #sentQuery.filters == 4
		and sentQuery.filters[1] == 3 and sentQuery.filters[2] == 4 and sentQuery.filters[3] == 5 and sentQuery.filters[4] == 6,
		"StartArmoryEquipmentScan sends Uncommon/Rare/Epic/Legendary quality filters (no Poor/Common)")
	check(type(sentQuery.itemClassFilters) == "table" and #sentQuery.itemClassFilters == 2
		and sentQuery.itemClassFilters[1].classID == 2 and sentQuery.itemClassFilters[2].classID == 4,
		"StartArmoryEquipmentScan queries weapons (classID=2) and armor (classID=4)")

	-- Deliver mid-scan browse batch, verify scanned item count (not 0 matchedCount), then finish
	local prevMinimized7 = app._minimized
	app._minimized = false
	fullReady = false
	if host.eventFrame and host.eventFrame._scripts and host.eventFrame._scripts.OnEvent then
		host.eventFrame._scripts.OnEvent(host.eventFrame, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", mockBatch)
	end
	local midSt = MarketScan.GetState()
	check(midSt.active == true and midSt.armoryEquipmentOnly == true
		and midSt.page == 1 and midSt.seen == 1 and midSt.matchedCount == 0,
		"Armory mid-scan state tracks page=1, seen=1 even while matchedCount==0")
	check(app.formatScanStatus(midSt) == "Scanning page 1 · 1 items scanned",
		"formatScanStatus reports scanned count during equipment scan, got " .. tostring(app.formatScanStatus(midSt)))
	check(app.ui and app.ui.statusSyncFs and app.ui.statusSyncFs:GetText() == "Scanning p.1 · 1 items",
		"Header statusSyncFs shows 'Scanning p.1 · 1 items' during equipment scan, got "
		.. tostring(app.ui and app.ui.statusSyncFs and app.ui.statusSyncFs:GetText()))
	fullReady = true
	if host.eventFrame and host.eventFrame._scripts and host.eventFrame._scripts.OnEvent then
		host.eventFrame._scripts.OnEvent(host.eventFrame, "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", {})
	end
	app._minimized = prevMinimized7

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

		-- Relevant invalidation reasons DO invalidate Armory (queue C_Timer like real WoW so CORE-007 auto-refresh coalesces)
		local origTimerAfter8A = _G.C_Timer and _G.C_Timer.After
		local queued8A = {}
		if _G.C_Timer then
			_G.C_Timer.After = function(_, fn) queued8A[#queued8A + 1] = fn end
		end
		app.invalidateRecipeStats("equipment")
		app.invalidateRecipeStats("armory_db")
		app.invalidateRecipeStats("snapshot")
		app.invalidateRecipeStats("prices", { [10025] = true })
		if _G.C_Timer and origTimerAfter8A then
			_G.C_Timer.After = origTimerAfter8A
		end
		check(invCalls == 4, "Equipment/armory_db/snapshot/Armory-item price reasons invalidate Armory (expected 4, got " .. tostring(invCalls) .. ")")

		-- Single initial catalog build after invalidation -> builds == 1 (queued coalesced timers do 0 extra builds)
		local builds = 0
		ArmoryEngine.BuildCatalog = function(...)
			builds = builds + 1
			return origSyncBuild(...)
		end
		ArmoryEngine.BuildCatalogAsync = function(...)
			builds = builds + 1
			return origAsyncBuild(...)
		end
		app.refresh()
		for _, fn in ipairs(queued8A) do fn() end
		check(builds == 1, "Initial Armory refresh after invalidation performs exactly 1 catalog build, got " .. tostring(builds))

		-- Sync baseline equipped signature so subsequent bag/craft UNIT_INVENTORY_CHANGED('player') sees identical gear
		app._lastEquipSig = app.getEquippedGearSig()

		-- UNIT_INVENTORY_CHANGED secret/non-player guard + bag-edit/craft-finish no-op + priceItemRevision + in-place gear swap
		local eqHookCalls = 0
		local origOnEq = app.armoryProvider.OnEquipmentChanged
		app.armoryProvider.OnEquipmentChanged = function(...)
			eqHookCalls = eqHookCalls + 1
			if origOnEq then return origOnEq(...) end
		end
		local recomputeCalls = 0
		local origRecompute = ArmoryEngine.RecomputeEquippedDeltas
		ArmoryEngine.RecomputeEquippedDeltas = function(...)
			recomputeCalls = recomputeCalls + 1
			return origRecompute(...)
		end

		local prevSecret = _G.issecretvalue
		_G.issecretvalue = function(v) return v == "SECRET_UNIT" end
		host.eventFrame._scripts.OnEvent(host.eventFrame, "UNIT_INVENTORY_CHANGED", "SECRET_UNIT")
		host.eventFrame._scripts.OnEvent(host.eventFrame, "UNIT_INVENTORY_CHANGED", "target")
		check(eqHookCalls == 0 and invCalls == 4 and builds == 1,
			"UNIT_INVENTORY_CHANGED ignores secret and non-player unit (builds=" .. tostring(builds) .. ")")
		_G.issecretvalue = prevSecret

		-- Bag edit / craft finish while equipped gear slots stay identical -> 0 rebuilds, 0 OnEquipmentChanged
		host.eventFrame._scripts.OnEvent(host.eventFrame, "UNIT_INVENTORY_CHANGED", "player")
		check(eqHookCalls == 0 and invCalls == 4 and builds == 1,
			"UNIT_INVENTORY_CHANGED('player') with unchanged gear triggers 0 rebuilds (eq=" .. tostring(eqHookCalls) .. ", inv=" .. tostring(invCalls) .. ", builds=" .. tostring(builds) .. ")")

		-- AH-018: GetPriceDataRevision() (priceItemRevision bump) updates base catalog sig on explicit refresh without spurious Invalidate on metadata-only "items"
		local prevPriceItemRev = ns.priceItemRevision or 0
		app.invalidateRecipeStats("items", { [10025] = true })
		app.refresh()
		check((ns.priceItemRevision or 0) > prevPriceItemRev and invCalls == 4 and builds == 2,
			"AH-018: priceItemRevision bump updates GetPriceDataRevision() catalog sig on refresh without calling Invalidate on 'items' (inv=" .. tostring(invCalls) .. ", builds=" .. tostring(builds) .. ")")

		-- Actual equipped-gear swap updates deltas in-place via RecomputeEquippedDeltas without rebuilding catalog
		local prevGetLink = _G.GetInventoryItemLink
		local prevGetID = _G.GetInventoryItemID
		_G.GetInventoryItemLink = function(unit, slot)
			if unit == "player" and slot == 1 then
				return "|cff1eff00|Hitem:10025:0:0:0:0:0:0:0:60|h[Shadoweave Mask]|h|r"
			end
			return prevGetLink and prevGetLink(unit, slot) or nil
		end
		_G.GetInventoryItemID = function(unit, slot)
			if unit == "player" and slot == 1 then return 10025 end
			return prevGetID and prevGetID(unit, slot) or nil
		end
		host.eventFrame._scripts.OnEvent(host.eventFrame, "UNIT_INVENTORY_CHANGED", "player")
		check(eqHookCalls == 1 and recomputeCalls == 1 and invCalls == 4 and builds == 2,
			"Actual gear swap calls OnEquipmentChanged & RecomputeEquippedDeltas in-place with 0 catalog rebuilds (eq=" .. tostring(eqHookCalls) .. ", recompute=" .. tostring(recomputeCalls) .. ", builds=" .. tostring(builds) .. ")")
		check(tHooks and tHooks.state and tHooks.state.catalogResult and tHooks.state.catalogResult.equipped
			and tHooks.state.catalogResult.equipped.slots and tHooks.state.catalogResult.equipped.slots[1]
			and tHooks.state.catalogResult.equipped.slots[1].itemID == 10025,
			"In-place RecomputeEquippedDeltas updates equipped slot 1 to 10025")

		_G.GetInventoryItemLink = prevGetLink
		_G.GetInventoryItemID = prevGetID
		app._lastEquipSig = app.getEquippedGearSig()
		ArmoryEngine.RecomputeEquippedDeltas = origRecompute
		app.armoryProvider.OnEquipmentChanged = origOnEq
		app.armoryProvider.Invalidate = origInv
		ArmoryEngine.BuildCatalog = origSyncBuild
		ArmoryEngine.BuildCatalogAsync = origAsyncBuild
		app.armoryProvider.OnEquipmentChanged()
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

		-- 22 skinned checkboxes (upgradesCheck + includeEnchantsCheck + 20 Cols rows) with zero "CheckButton" text, plus wearScopeBtn (92x22)
		if tHooks.colsBtn and tHooks.colsBtn.Click then
			tHooks.colsBtn:Click("LeftButton")
		end
		local pop = tHooks.colsPopover
		local checksToVerify = { tHooks.upgradesCheck, tHooks.includeEnchantsCheck }
		for _, r in ipairs((pop and pop.rows) or {}) do
			if r.cb then checksToVerify[#checksToVerify + 1] = r.cb end
		end
		check(#checksToVerify == 22, "Found 22 Armory checkboxes (2 Row2 checks + 20 Cols), got " .. tostring(#checksToVerify))
		check(tHooks.includeEnchantsCheck ~= nil and tHooks.includeEnchantsLbl and tHooks.includeEnchantsLbl:GetText() == "Incl. Enchants",
			"Row 2 exposes includeEnchantsCheck and label 'Incl. Enchants'")
		for idx, cb in ipairs(checksToVerify) do
			check(cb._mmSkinned == true, "Checkbox #" .. idx .. " is skinned (_mmSkinned == true)")
			local txt = (cb.Text and cb.Text.GetText and cb.Text:GetText()) or ""
			check(txt ~= "CheckButton", "Checkbox #" .. idx .. " has no literal 'CheckButton' text")
		end
		check(tHooks.usableCheck == nil and tHooks.wearScopeBtn ~= nil,
			"wearScopeBtn replaces usableCheck")
		if tHooks.wearScopeBtn then
			check(tHooks.wearScopeBtn:GetWidth() == 92 and tHooks.wearScopeBtn:GetHeight() == 22,
				"wearScopeBtn is sized 92x22, got " .. tostring(tHooks.wearScopeBtn:GetWidth()) .. "x" .. tostring(tHooks.wearScopeBtn:GetHeight()))
			local origDrop = Theme.OpenDropDown
			local ddItems, ddSelectFn = nil, nil
			Theme.OpenDropDown = function(_, items, _, onSelect)
				ddItems = items
				ddSelectFn = onSelect
			end
			tHooks.wearScopeBtn:Click("LeftButton")
			Theme.OpenDropDown = origDrop
			check(type(ddItems) == "table" and #ddItems == 3 and type(ddSelectFn) == "function",
				"wearScopeBtn opens dropdown with 3 Wear Scope options")
			if type(ddSelectFn) == "function" then
				local function btnLabel(b)
					return (b.fs and b.fs.GetText and b.fs:GetText()) or (b.GetText and b:GetText()) or ""
				end
				ddSelectFn("able")
				check(tHooks.state.wearScope == "able" and btnLabel(tHooks.wearScopeBtn) == "Wear: Able",
					"wearScopeBtn selects 'Wear: Able', got '" .. btnLabel(tHooks.wearScopeBtn) .. "'")
				ddSelectFn("now")
				check(tHooks.state.wearScope == "now" and btnLabel(tHooks.wearScopeBtn) == "Wear: Now",
					"wearScopeBtn selects 'Wear: Now', got '" .. btnLabel(tHooks.wearScopeBtn) .. "'")
				ddSelectFn("all")
				check(tHooks.state.wearScope == "all" and btnLabel(tHooks.wearScopeBtn) == "Wear: All",
					"wearScopeBtn selects 'Wear: All', got '" .. btnLabel(tHooks.wearScopeBtn) .. "'")
				ddSelectFn("able")
			end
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

---------------------------------------------------------------------------------------------------
-- 9. Wear Scopes (Able / Now / All) & Level Filter Regressions
---------------------------------------------------------------------------------------------------
do
	local tHooks = ns.ArmoryUI._test or (app.ui.armoryView and app.ui.armoryView._test)
	local function hasItemID(rows, targetID)
		for _, r in ipairs(rows or {}) do
			if r.itemID == targetID then return true end
		end
		return false
	end

	-- 9A. Wear Scopes: Mail (Lv 40 Hunter), Plate/Shield (Lv 25/Lv 1 Warrior), 10504 Green Lens (Lv 25 Warlock),
	--     Relics (Paladin/Druid/Shaman only), Slot 17 Dual-Wield gate, Specialization -> Parent Prof mapping,
	--     Monotonic scope cache & BuildSetRows off-class filtering
	do
		-- Lv 25 Hunter includes Mail (14727) in 'able', excludes Mail in 'now' (unlocks Lv 40)
		local catHunter = ArmoryEngine.BuildCatalog({
			wearScope = "able", schoolKey = "ranged", playerClass = "HUNTER", playerLevel = 25,
			econKey = testEcon, charKey = testChar,
		})
		local hunterAble = ArmoryEngine.FilterAndSort(catHunter.rows, {
			mode = "bis", wearScope = "able", playerLevel = 25, playerClass = "HUNTER", profMap = {}, school = "ranged",
		})
		local hunterNow25 = ArmoryEngine.FilterAndSort(catHunter.rows, {
			mode = "bis", wearScope = "now", playerLevel = 25, playerClass = "HUNTER", profMap = {}, school = "ranged",
		})
		local hunterNow40 = ArmoryEngine.FilterAndSort(catHunter.rows, {
			mode = "bis", wearScope = "now", playerLevel = 40, playerClass = "HUNTER", profMap = {}, school = "ranged",
		})
		check(hasItemID(hunterAble, 14727), "Lv 25 Hunter 'able' includes Mail item 14727 (War Paint Legguards)")
		check(not hasItemID(hunterNow25, 14727), "Lv 25 Hunter 'now' excludes Mail item 14727 (< Lv 40)")
		check(hasItemID(hunterNow40, 14727), "Lv 40 Hunter 'now' includes Mail item 14727")

		-- Lv 25 Warrior includes Plate (15795 / 7930) in 'able', excludes Plate in 'now'; Shield at Lv 1 in both
		local catWar = ArmoryEngine.BuildCatalog({
			wearScope = "able", schoolKey = "tank", playerClass = "WARRIOR", playerLevel = 25,
			econKey = testEcon, charKey = testChar,
		})
		local warAble = ArmoryEngine.FilterAndSort(catWar.rows, {
			mode = "bis", wearScope = "able", playerLevel = 25, playerClass = "WARRIOR", profMap = {}, school = "tank",
		})
		local warNow25 = ArmoryEngine.FilterAndSort(catWar.rows, {
			mode = "bis", wearScope = "now", playerLevel = 25, playerClass = "WARRIOR", profMap = {}, school = "tank",
		})
		check(hasItemID(warAble, 15795) and hasItemID(warAble, 7930),
			"Lv 25 Warrior 'able' includes Plate items (15795/7930)")
		check(not hasItemID(warNow25, 15795) and not hasItemID(warNow25, 7930),
			"Lv 25 Warrior 'now' excludes Plate items (< Lv 40)")

		local lv1Plate = { itemID = 999101, classID = 4, subClassID = 4, equipLoc = "INVTYPE_CHEST", reqLv = 1, ilvl = 5, totalPower = 12 }
		local lv1Shield = { itemID = 6078, classID = 4, subClassID = 6, equipLoc = "INVTYPE_SHIELD", reqLv = 1, ilvl = 5, totalPower = 12 }
		check(ArmoryEngine.IsClassAble(lv1Plate, "WARRIOR") and not ArmoryEngine.IsWearableNow(lv1Plate, 25, "WARRIOR"),
			"Synthetic Lv 1 Plate is 'able' for Warrior but excluded in 'now' at Lv 25")
		check(ArmoryEngine.IsWearableNow(lv1Plate, 40, "WARRIOR"),
			"Synthetic Lv 1 Plate is 'now' for Warrior at Lv 40")
		local shieldAble = ArmoryEngine.FilterAndSort({ lv1Shield }, {
			mode = "bis", wearScope = "able", playerLevel = 1, playerClass = "WARRIOR", profMap = {}, school = "tank",
		})
		local shieldNow = ArmoryEngine.FilterAndSort({ lv1Shield }, {
			mode = "bis", wearScope = "now", playerLevel = 1, playerClass = "WARRIOR", profMap = {}, school = "tank",
		})
		check(#shieldAble == 1 and #shieldNow == 1,
			"Lv 1 Warrior includes Shield in both 'able' and 'now'")

		-- Lv 25 Warlock includes 10504 Green Lens in 'able', excludes in 'now' without Engineering
		local catLock = ArmoryEngine.BuildCatalog({
			wearScope = "able", schoolKey = "shadow", playerClass = "WARLOCK", playerLevel = 25,
			econKey = testEcon, charKey = testChar,
		})
		local lockAble25 = ArmoryEngine.FilterAndSort(catLock.rows, {
			mode = "bis", wearScope = "able", playerLevel = 25, playerClass = "WARLOCK", profMap = {}, school = "shadow",
		})
		local lockNow25 = ArmoryEngine.FilterAndSort(catLock.rows, {
			mode = "bis", wearScope = "now", playerLevel = 25, playerClass = "WARLOCK", profMap = {}, school = "shadow",
		})
		check(hasItemID(lockAble25, 10504), "Lv 25 Warlock 'able' includes 10504 Green Lens")
		check(not hasItemID(lockNow25, 10504), "Lv 25 Warlock 'now' excludes 10504 Green Lens without Engineering")

		-- Wear: All includes off-class items (e.g. Mail 250516 for Warlock)
		local catAllScope = ArmoryEngine.BuildCatalog({
			wearScope = "all", schoolKey = "shadow", playerClass = "WARLOCK", playerLevel = 60,
			econKey = testEcon, charKey = testChar,
		})
		local allScopeRows = ArmoryEngine.FilterAndSort(catAllScope.rows, {
			mode = "bis", wearScope = "all", playerLevel = 25, playerClass = "WARLOCK", profMap = {}, school = "shadow",
		})
		check(not hasItemID(lockAble25, 250516) and hasItemID(allScopeRows, 250516),
			"Wear 'all' includes off-class Mail 250516 while Warlock 'able' excludes it")

		-- Relics enforced strictly to Paladin (Libram 228175), Druid (Idol 22399), Shaman (Totem 23199)
		local libram = ArmoryData.GetItem(228175)
		local idol = ArmoryData.GetItem(22399)
		local totem = ArmoryData.GetItem(23199)
		check(libram ~= nil and idol ~= nil and totem ~= nil, "Relic records 228175/22399/23199 exist in ArmoryData")
		local allClasses = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
		for _, cf in ipairs(allClasses) do
			check(ArmoryEngine.IsClassAble(libram, cf) == (cf == "PALADIN"),
				"Libram 228175 IsClassAble strictly PALADIN only, got " .. tostring(ArmoryEngine.IsClassAble(libram, cf)) .. " for " .. cf)
			check(ArmoryEngine.IsClassAble(idol, cf) == (cf == "DRUID"),
				"Idol 22399 IsClassAble strictly DRUID only, got " .. tostring(ArmoryEngine.IsClassAble(idol, cf)) .. " for " .. cf)
			check(ArmoryEngine.IsClassAble(totem, cf) == (cf == "SHAMAN"),
				"Totem 23199 IsClassAble strictly SHAMAN only, got " .. tostring(ArmoryEngine.IsClassAble(totem, cf)) .. " for " .. cf)
		end

		-- Slot 17 dual-wield gate respected (WARRIOR/HUNTER Lv20, ROGUE Lv10, casters never)
		local oneHandRow = { itemID = 999102, classID = 2, subClassID = 15, equipLoc = "INVTYPE_WEAPON", reqLv = 5, ilvl = 10, totalPower = 15 }
		local ohOnlyRow = { itemID = 999103, classID = 2, subClassID = 15, equipLoc = "INVTYPE_WEAPONOFFHAND", reqLv = 5, ilvl = 10, totalPower = 15 }
		check(not ArmoryEngine.IsClassAble(oneHandRow, "MAGE", 17) and not ArmoryEngine.IsClassAble(ohOnlyRow, "PRIEST", 17),
			"Slot 17 dual-wield excludes 1H/OH weapons for non-dual-wield casters")
		check(ArmoryEngine.IsClassAble(oneHandRow, "WARRIOR", 17) and not ArmoryEngine.IsWearableNow(oneHandRow, 15, "WARRIOR", {}, 17),
			"Lv 15 Warrior Slot 17 allows 1H in 'able' but gates it in 'now' (< Lv 20)")
		check(ArmoryEngine.IsWearableNow(oneHandRow, 20, "WARRIOR", {}, 17)
			and ArmoryEngine.IsWearableNow(oneHandRow, 20, "HUNTER", {}, 17)
			and not ArmoryEngine.IsWearableNow(oneHandRow, 9, "ROGUE", {}, 17)
			and ArmoryEngine.IsWearableNow(oneHandRow, 10, "ROGUE", {}, 17),
			"Slot 17 dual-wield level gate enforced: Warrior/Hunter >=20, Rogue >=10")
		local warSlot17Now15 = ArmoryEngine.FilterAndSort(catWar.rows, {
			mode = "bis", slot = 17, wearScope = "now", playerLevel = 15, playerClass = "WARRIOR", profMap = {}, school = "tank",
		})
		local warSlot17Able15 = ArmoryEngine.FilterAndSort(catWar.rows, {
			mode = "bis", slot = 17, wearScope = "able", playerLevel = 15, playerClass = "WARRIOR", profMap = {}, school = "tank",
		})
		local has1HNow15, has1HAble15 = false, false
		for _, r in ipairs(warSlot17Now15) do if r.equipLoc == "INVTYPE_WEAPON" then has1HNow15 = true; break end end
		for _, r in ipairs(warSlot17Able15) do if r.equipLoc == "INVTYPE_WEAPON" then has1HAble15 = true; break end end
		check(has1HAble15 and not has1HNow15,
			"FilterAndSort Slot 17 includes 1H in 'able' and excludes in 'now' for Lv 15 Warrior")

		-- Specialization skill-line -> parent profession rank mapping (e.g. Gnomish/Goblin Eng -> 202, Armorsmith -> 164, Tribal LW -> 165)
		local gnomishLens = ArmoryEngine.FilterAndSort(catLock.rows, {
			mode = "bis", wearScope = "now", playerLevel = 60, playerClass = "WARLOCK", profMap = { [20219] = 300 }, school = "shadow",
		})
		local goblinLens = ArmoryEngine.FilterAndSort(catLock.rows, {
			mode = "bis", wearScope = "now", playerLevel = 60, playerClass = "WARLOCK", profMap = { [20222] = 300 }, school = "shadow",
		})
		check(hasItemID(gnomishLens, 10504) and hasItemID(goblinLens, 10504),
			"Specialization skillLines 20219 (Gnomish) & 20222 (Goblin) map to parent Engineering (202) for 10504")
		local bsSpec = ArmoryEngine.FilterAndSort({
			{ itemID = 999104, itemProfSkill = 164, profSkill = 164, profReq = 250, reqLv = 50, ilvl = 55, totalPower = 20 },
		}, { mode = "bis", wearScope = "now", playerLevel = 60, playerClass = "WARRIOR", profMap = { [9788] = 300 } })
		local lwSpec = ArmoryEngine.FilterAndSort({
			{ itemID = 999105, itemProfSkill = 165, profSkill = 165, profReq = 250, reqLv = 50, ilvl = 55, totalPower = 20 },
		}, { mode = "bis", wearScope = "now", playerLevel = 60, playerClass = "HUNTER", profMap = { [10660] = 300 } })
		check(#bsSpec == 1 and #lwSpec == 1,
			"Armorsmithing (9788->164) and Tribal Leatherworking (10660->165) map to parent professions")

		-- Monotonic scope cache & BuildSetRows off-class filtering
		if type(tHooks) == "table" then
			app.panel:Show()
			app.setTab("armory")
			app.armoryProvider.Invalidate()
			local scopeBuilds = 0
			local origSyncB = ArmoryEngine.BuildCatalog
			local origAsyncB = ArmoryEngine.BuildCatalogAsync
			ArmoryEngine.BuildCatalog = function(...) scopeBuilds = scopeBuilds + 1; return origSyncB(...) end
			ArmoryEngine.BuildCatalogAsync = function(...) scopeBuilds = scopeBuilds + 1; return origAsyncB(...) end

			ns.ArmoryUI.SetWearScope("able")
			check(scopeBuilds == 1, "Initial 'able' scope builds catalog once, builds=" .. tostring(scopeBuilds))
			ns.ArmoryUI.SetWearScope("now")
			check(scopeBuilds == 1, "Switching 'able' -> 'now' reuses 'able' catalog (0 rebuilds)")
			ns.ArmoryUI.SetWearScope("all")
			check(scopeBuilds == 2, "Widening 'able' -> 'all' rebuilds catalog once, builds=" .. tostring(scopeBuilds))
			ns.ArmoryUI.SetWearScope("able")
			ns.ArmoryUI.SetWearScope("now")
			ns.ArmoryUI.SetWearScope("all")
			check(scopeBuilds == 2, "Monotonic 'all' cache serves 'able' -> 'now' -> 'all' with 0 rebuilds, builds=" .. tostring(scopeBuilds))
			ns.ArmoryUI.SetWearScope("able")

			ArmoryEngine.BuildCatalog = origSyncB
			ArmoryEngine.BuildCatalogAsync = origAsyncB
		end

		local setsAll = ArmoryEngine.BuildSetRows("shadow", { slots = {} }, { wearScope = "all", playerClass = "WARLOCK", econKey = testEcon })
		local setsAble = ArmoryEngine.BuildSetRows("shadow", { slots = {} }, { wearScope = "able", playerClass = "WARLOCK", econKey = testEcon })
		check(type(setsAll) == "table" and type(setsAble) == "table" and #setsAble > 0 and #setsAble < #setsAll,
			string.format("BuildSetRows off-class filtering reduces Warlock sets (%d able < %d all)", #setsAble, #setsAll))
		local setInAll, setInAble = {}, {}
		for _, sr in ipairs(setsAll) do setInAll[sr.setID] = true end
		for _, sr in ipairs(setsAble) do setInAble[sr.setID] = true end
		check(setInAll[526] == true and setInAble[526] == nil and setInAll[501] == true and setInAble[501] == nil,
			"BuildSetRows 'able' excludes Mage (526 Frostfire) & Shaman (501 Stormcaller) sets while 'all' keeps them")
		local warlockBadSet = false
		for _, sr in ipairs(setsAble) do
			if type(sr.pieces) == "table" and #sr.pieces > 0 then
				local checkedCount, ableCount = 0, 0
				for _, p in ipairs(sr.pieces) do
					local rec = ArmoryData.GetItem(p.itemID)
					if rec then
						checkedCount = checkedCount + 1
						if ArmoryEngine.IsClassAble(rec, "WARLOCK") then ableCount = ableCount + 1; break end
					end
				end
				if checkedCount > 0 and ableCount == 0 then warlockBadSet = true; break end
			end
		end
		check(not warlockBadSet, "BuildSetRows 'able' excludes every checked off-class set for Warlock")
	end

	-- 9B. Level Filter Regressions: live OnTextChanged, My Lvl (1..25) high-ilvl reqLv=0 exclusion via GetEffectiveReqLevel, All Lv restore
	do
		check(ArmoryEngine.GetEffectiveReqLevel(ArmoryData.GetItem(23207)) == 60,
			"23207 Mark of the Champion (reqLv=0, ilvl=90) effectiveReqLevel == 60")
		check(ArmoryEngine.GetEffectiveReqLevel(ArmoryData.GetItem(20033)) == 60,
			"20033 Zandalar Demoniac's Robe (reqLv=0, ilvl=65) effectiveReqLevel == 60")
		check(ArmoryEngine.GetEffectiveReqLevel(ArmoryData.GetItem(21186)) == 57,
			"21186 Rockfury Bracers (reqLv=0, ilvl=62) effectiveReqLevel == 57")
		check(ArmoryEngine.GetEffectiveReqLevel(ArmoryData.GetItem(15109)) == 20,
			"15109 Staff of Soran'ruk (reqLv=0, ilvl=25) effectiveReqLevel == 20")
		check(ArmoryEngine.GetEffectiveReqLevel(ArmoryData.GetItem(5244)) == 25,
			"5244 Consecrated Wand (reqLv=0, ilvl=30) effectiveReqLevel == 25")

		if type(tHooks) == "table" and tHooks.minLvBox and tHooks.maxLvBox then
			local prevLv = _G.UnitLevel
			local prevCls = _G.UnitClass
			_G.UnitLevel = function() return 25 end
			_G.UnitClass = function() return "Warlock", "WARLOCK" end

			app.panel:Show()
			app.setTab("armory")
			ns.ArmoryUI.SetWearScope("able")
			ns.ArmoryUI.SetMode("bis")
			if tHooks.bisItemsBtn and tHooks.bisItemsBtn.Click then tHooks.bisItemsBtn:Click("LeftButton") end
			if tHooks.allSlotsBtn and tHooks.state and tHooks.state.selectedSlotID ~= nil then
				tHooks.allSlotsBtn:Click("LeftButton")
			end
			if tHooks.allLvlBtn and tHooks.allLvlBtn.Click then tHooks.allLvlBtn:Click("LeftButton") end
			local fullCount = #(tHooks.state.displayedRows or {})

			-- Typing into minLvBox / maxLvBox via OnTextChanged updates live WITHOUT Enter
			tHooks.minLvBox:SetText("10")
			if tHooks.minLvBox._scripts and tHooks.minLvBox._scripts.OnTextChanged then
				tHooks.minLvBox._scripts.OnTextChanged(tHooks.minLvBox, true)
			end
			tHooks.maxLvBox:SetText("25")
			if tHooks.maxLvBox._scripts and tHooks.maxLvBox._scripts.OnTextChanged then
				tHooks.maxLvBox._scripts.OnTextChanged(tHooks.maxLvBox, true)
			end
			check(tHooks.state.minLv == 10 and tHooks.state.maxLv == 25,
				"Typing into minLvBox/maxLvBox via OnTextChanged commits 10..25 live without Enter")
			local liveRows = tHooks.state.displayedRows or {}
			check(#liveRows > 0 and #liveRows < fullCount,
				string.format("Live OnTextChanged level filter narrows results (%d < %d)", #liveRows, fullCount))
			local outOfRange = 0
			for _, r in ipairs(liveRows) do
				local eff = ArmoryEngine.GetEffectiveReqLevel(r)
				if eff < 10 or eff > 25 then outOfRange = outOfRange + 1 end
			end
			check(outOfRange == 0, "All rows after live OnTextChanged 10..25 have effectiveReqLevel in 10..25, bad=" .. tostring(outOfRange))

			-- My Lvl (1..25 on Lv 25 char) excludes reqLv=0 high-ilvl quest/raid rewards while keeping ilvl <= 30 & reqLv <= 25 items
			if tHooks.myLvlBtn and tHooks.myLvlBtn.Click then tHooks.myLvlBtn:Click("LeftButton") end
			check(tHooks.state.minLv == 1 and tHooks.state.maxLv == 25
				and tHooks.minLvBox:GetText() == "1" and tHooks.maxLvBox:GetText() == "25",
				"My Lvl sets minLv=1, maxLv=25 on Lv 25 character")
			local myLvRows = tHooks.state.displayedRows or {}
			check(not hasItemID(myLvRows, 23207) and not hasItemID(myLvRows, 20033) and not hasItemID(myLvRows, 21186),
				"My Lvl (1..25) excludes reqLv=0 high-ilvl rewards 23207/20033/21186")
			check(hasItemID(myLvRows, 15109) and hasItemID(myLvRows, 5244) and hasItemID(myLvRows, 11287),
				"My Lvl (1..25) keeps genuine low-level ilvl<=30 quest rewards (15109/5244) and reqLv<=25 items (11287)")

			-- All Lv button clears level filters and restores full list
			if tHooks.allLvlBtn and tHooks.allLvlBtn.Click then tHooks.allLvlBtn:Click("LeftButton") end
			check(tHooks.state.minLv == nil and tHooks.state.maxLv == nil
				and tHooks.minLvBox:GetText() == "" and tHooks.maxLvBox:GetText() == "",
				"All Lv clears minLvBox/maxLvBox and state minLv/maxLv")
			local restoredRows = tHooks.state.displayedRows or {}
			check(#restoredRows == fullCount and hasItemID(restoredRows, 20033) and hasItemID(restoredRows, 23207),
				"All Lv restores full BiS list including high-ilvl items (20033/23207)")

			_G.UnitLevel = prevLv
			_G.UnitClass = prevCls
			if ns.ArmoryUI.ResetFilters then ns.ArmoryUI.ResetFilters() end
			ns.ArmoryUI.SetMode("upgrades")
		end
	end
end

---------------------------------------------------------------------------------------------------
-- 10. Item Name, Column Layout, Prepared Cells, Cached Name & Performance Budget Regressions
---------------------------------------------------------------------------------------------------
do
	local tHooks = ns.ArmoryUI._test or (app.ui.armoryView and app.ui.armoryView._test)

	-- 10A. 1080px Layout name column width >= 172px, clean name formatting, prepared cell properties
	if type(tHooks) == "table" and tHooks.table then
		local tbl = tHooks.table
		local prevSbW = tbl.scrollBox and tbl.scrollBox._width
		local rightW = 1080 - 320 - 12 -- C.LEFT_PANE_W (320) + C.PANE_GAP (12)
		if tbl.scrollBox then
			tbl.scrollBox._width = rightW - 24
		end
		app.armoryProvider.Layout(1080, 620)
		local nameCol = tbl.columns and tbl.columns[1]
		local costCol = nil
		for _, c in ipairs(tbl.columns or {}) do
			if c.key == "costCopper" then costCol = c; break end
		end
		check(nameCol and nameCol.key == "name" and nameCol.width >= 138,
			"Layout(1080, 620) with scrollBox._width=rightW-24 keeps name column >= 138px, got " .. tostring(nameCol and nameCol.width))
		check(costCol and costCol.width >= 104,
			"Layout(1080, 620) with scrollBox._width=rightW-24 keeps Min Cost column >= 104px, got " .. tostring(costCol and costCol.width))
		if tbl.scrollBox then
			tbl.scrollBox._width = prevSbW
		end
		app.armoryProvider.Layout(1180, 620)

		-- Clean name formatting without [AH*] [BoP] [Tailor ...] mash, preserving [Roll 1/N], [Worn], [<School>] off-school warning
		if ns.ArmoryUI.SetMode then ns.ArmoryUI.SetMode("bis") end
		local framesList = tbl.scrollBox and ((tbl.scrollBox.GetFrames and tbl.scrollBox:GetFrames()) or tbl.scrollBox._frames)
		local sampleRow = framesList and framesList[1]
		local initRowFn = tbl.initRow or (tbl.scrollBox and tbl.scrollBox._view and tbl.scrollBox._view._initFn)
		check(sampleRow ~= nil and type(initRowFn) == "function", "Table exposes sampleRow and initRowFn for name cell formatting tests")
		if sampleRow and initRowFn then
			local function getNameText()
				local nc = sampleRow.cellGroup and sampleRow.cellGroup.cellsByKey and sampleRow.cellGroup.cellsByKey.name
				return (nc and nc.fs and nc.fs:GetText()) or ""
			end

			initRowFn(sampleRow, {
				key = "14136", itemID = 14136, name = "Robe of Winter Night", kind = "crafted",
				quality = 3, isLive = true, isBoP = true, prof = "tailoring", profReq = 285,
				basePower = 0, schoolPower = 40, totalPower = 40, delta = 40,
			})
			local cleanTxt = getNameText()
			check(cleanTxt:find("Robe of Winter Night", 1, true) ~= nil
				and cleanTxt:find("|cff", 1, true) ~= nil
				and cleanTxt:find("[AH", 1, true) == nil
				and cleanTxt:find("[BoP]", 1, true) == nil
				and cleanTxt:find("[Tailor", 1, true) == nil,
				"Name cell renders quality-colored name without [AH*] [BoP] [Tailor ...] mash, got '" .. cleanTxt .. "'")

			initRowFn(sampleRow, {
				key = "10504:14340", itemID = 10504, suffixID = 14340, name = "Green Lens of Shadow Wrath",
				kind = "craft_roll", rollChanceText = "1/10", quality = 2,
				basePower = 0, schoolPower = 34, totalPower = 34, delta = 34,
			})
			local rollTxt = getNameText()
			check(rollTxt:find("[Roll 1/10]", 1, true) ~= nil,
				"Name cell preserves [Roll 1/10] tag, got '" .. rollTxt .. "'")

			initRowFn(sampleRow, {
				key = "ench:2564", enchantID = 2564, name = "Enchant Gloves - Fire Power",
				kind = "enchant", isEquipped = true, quality = 1,
				basePower = 0, schoolPower = 20, totalPower = 20, delta = 0,
			})
			local wornTxt = getNameText()
			check(wornTxt:find("[Worn]", 1, true) ~= nil,
				"Name cell preserves [Worn] tag on equipped enchant, got '" .. wornTxt .. "'")

			initRowFn(sampleRow, {
				key = "9492", itemID = 9492, name = "Electromagnetic Gigaflux Reactivator",
				kind = "ah", quality = 3, schoolPower = 0, otherMax = 17, otherSchoolsText = "+17 Fire",
				basePower = 0, totalPower = 0, delta = 0,
			})
			local offTxt = getNameText()
			check(offTxt:find("[+17 Fire]", 1, true) ~= nil,
				"Name cell preserves off-school warning [+17 Fire] when schoolPower == 0, got '" .. offTxt .. "'")
		end

		-- Prepared cells: DoesClipChildren() == true, hidden before first attach, cell.fs maxLines == 1
		if initRowFn and tbl.scrollBox then
			local freshRow = host.makeWidget("Button", nil, tbl.scrollBox)
			local savedPrepared = tHooks.state.prepared
			tHooks.state.prepared = {}
			local origCreateFrame = _G.CreateFrame
			local preparedCells = {}
			_G.CreateFrame = function(ft, n, p, tpl)
				local f = origCreateFrame(ft, n, p, tpl)
				if ft == "Button" and p == tbl.scrollBox then
					local origSetParent = f.SetParent
					f._attachedOnce = false
					f.SetParent = function(self, newP)
						if not self._attachedOnce then
							self._attachedOnce = true
							self._hiddenBeforeAttach = (not self:IsShown())
						end
						return origSetParent(self, newP)
					end
					local origCFS = f.CreateFontString
					f.CreateFontString = function(self, fsName, layer, inherits)
						local fs = origCFS(self, fsName, layer, inherits)
						fs.SetMaxLines = function(s, ml) s._maxLines = ml end
						return fs
					end
					preparedCells[#preparedCells + 1] = f
				end
				return f
			end
			initRowFn(freshRow, {
				key = "10025", itemID = 10025, name = "Shadoweave Mask", kind = "ah", quality = 2,
				basePower = 0, schoolPower = 24, totalPower = 24, delta = 24,
			})
			_G.CreateFrame = origCreateFrame
			tHooks.state.prepared = savedPrepared

			check(#preparedCells >= 20, "Prepared cells created for all columns, count=" .. tostring(#preparedCells))
			local badClip, badHidden, badLines, fsChecked = 0, 0, 0, 0
			for _, cell in ipairs(preparedCells) do
				if cell:DoesClipChildren() ~= true then badClip = badClip + 1 end
				if cell._attachedOnce and cell._hiddenBeforeAttach ~= true then badHidden = badHidden + 1 end
				if (not cell._attachedOnce) and cell:IsShown() then badHidden = badHidden + 1 end
				if cell.fs then
					fsChecked = fsChecked + 1
					if cell.fs._maxLines ~= 1 then badLines = badLines + 1 end
				end
			end
			check(badClip == 0 and badHidden == 0 and fsChecked >= 19 and badLines == 0,
				string.format("Prepared cells clip=true (bad=%d), hidden-before-attach (bad=%d), maxLines==1 (fs=%d, bad=%d)",
					badClip, badHidden, fsChecked, badLines))
		end
	end

	-- 10B. Cached GetItemInfo / C_Item.GetItemNameByID with noServerQuery=true & in-place GET_ITEM_INFO_RECEIVED
	do
		local prevCItem = _G.C_Item
		local prevGetItemInfo = _G.GetItemInfo
		local prevGetInst = _G.GetItemInfoInstant
		local prevGetStats = _G.GetItemStats
		local prevAH = testDB.ahPrices
		local prevArmoryPrices = testDB.armoryMinPrices

		local idCached = 990001
		local idNameByID = 990002
		local idPending = 990003
		local uncachedGetInfoCalls = 0
		local resolvedPending = false

		local function mockGetItemInfo(id)
			local nid = tonumber(id) or tonumber(tostring(id):match("item:(%d+)"))
			if nid == idCached then
				return "Cached Shadow Mantle", "|cff0070dd|Hitem:990001::::::::60:::::::|h[Cached Shadow Mantle]|h|r", 3, 55, 50,
					"Armor", "Cloth", 1, "INVTYPE_SHOULDER", 135000, 0, 4, 1
			elseif nid == idNameByID then
				uncachedGetInfoCalls = uncachedGetInfoCalls + 1
				return nil
			elseif nid == idPending and resolvedPending then
				return "Bracers of Instant Cache", "|cff0070dd|Hitem:990003::::::::60:::::::|h[Bracers of Instant Cache]|h|r", 3, 52, 47,
					"Armor", "Cloth", 1, "INVTYPE_WRIST", 132601, 0, 4, 1
			end
			return prevGetItemInfo and prevGetItemInfo(id)
		end

		_G.GetItemInfo = mockGetItemInfo
		_G.C_Item = {
			IsItemDataCachedByID = function(id)
				if id == idCached then return true end
				if id == idNameByID then return false end
				if id == idPending then return resolvedPending end
				return prevCItem and prevCItem.IsItemDataCachedByID and prevCItem.IsItemDataCachedByID(id) or false
			end,
			GetItemInfo = mockGetItemInfo,
			GetItemNameByID = function(id)
				if id == idNameByID then return "NameByID Arcane Ring" end
				if id == idPending and resolvedPending then return "Bracers of Instant Cache" end
				return prevCItem and prevCItem.GetItemNameByID and prevCItem.GetItemNameByID(id) or nil
			end,
			GetItemInfoInstant = function(id)
				if id == idCached then return idCached, "Armor", "Cloth", "INVTYPE_SHOULDER", 135000, 4, 1 end
				if id == idNameByID then return idNameByID, "Armor", "Miscellaneous", "INVTYPE_FINGER", 133333, 4, 0 end
				if id == idPending then return idPending, "Armor", "Cloth", "INVTYPE_WRIST", 132600, 4, 1 end
				return prevGetInst and prevGetInst(id)
			end,
			RequestLoadItemDataByID = prevCItem and prevCItem.RequestLoadItemDataByID or function() end,
		}
		_G.GetItemInfoInstant = _G.C_Item.GetItemInfoInstant
		_G.GetItemStats = function(lnk)
			if type(lnk) == "string" and (lnk:find("990001", 1, true) or lnk:find("990002", 1, true) or lnk:find("990003", 1, true)) then
				return { ITEM_MOD_SPELL_POWER_SHORT = 15 }
			end
			return prevGetStats and prevGetStats(lnk) or nil
		end

		ArmoryDB.BeginScanSession(testEcon)
		ArmoryDB.IngestBrowseBatch({
			{ itemID = idCached, itemKey = { itemID = idCached, itemLevel = 55, itemSuffix = 0 }, minPrice = 50000, totalQuantity = 1 },
			{ itemID = idNameByID, itemKey = { itemID = idNameByID, itemLevel = 55, itemSuffix = 0 }, minPrice = 60000, totalQuantity = 1 },
			{ itemID = idPending, itemKey = { itemID = idPending, itemLevel = 52, itemSuffix = 0 }, minPrice = 70000, totalQuantity = 1 },
		}, testEcon)
		ArmoryDB.FinishBrowseScan(testEcon, false)

		local catRes = ArmoryEngine.BuildCatalog({ schoolKey = "shadow", econKey = testEcon, charKey = testChar })
		local rowCached, rowNameByID, rowPending
		for _, r in ipairs(catRes.rows or {}) do
			if r.itemID == idCached then rowCached = r
			elseif r.itemID == idNameByID then rowNameByID = r
			elseif r.itemID == idPending then rowPending = r end
		end
		check(rowCached and rowCached.name == "Cached Shadow Mantle",
			"Cached GetItemInfo resolves non-ArmoryData AH item with noServerQuery=true, got " .. tostring(rowCached and rowCached.name))
		check(rowNameByID and rowNameByID.name == "NameByID Arcane Ring" and uncachedGetInfoCalls == 0,
			"C_Item.GetItemNameByID resolves uncached AH item without calling GetItemInfo, got " .. tostring(rowNameByID and rowNameByID.name) .. " calls=" .. tostring(uncachedGetInfoCalls))
		check(rowPending and rowPending.name == "Item #990003",
			"Uncached item 990003 starts with 'Item #990003' placeholder, got " .. tostring(rowPending and rowPending.name))

		-- Bind rowPending into UI_Armory and fire GET_ITEM_INFO_RECEIVED to verify in-place replacement with 0 rebuilds
		if type(tHooks) == "table" and tHooks.table and tHooks.table.scrollBox and app.ui.armoryView then
			app.panel:Show()
			app.setTab("armory")
			if ns.ArmoryUI.SetMode then ns.ArmoryUI.SetMode("bis") end
			app.armoryProvider.Invalidate()
			app.refresh()
			local frames = (tHooks.table.scrollBox.GetFrames and tHooks.table.scrollBox:GetFrames()) or tHooks.table.scrollBox._frames
			local targetFrame = frames and frames[1]
			local initFn = tHooks.table.initRow or (tHooks.table.scrollBox and tHooks.table.scrollBox._view and tHooks.table.scrollBox._view._initFn)
			check(targetFrame ~= nil and type(initFn) == "function" and rowPending ~= nil,
				"Prepared targetFrame and rowPending for GET_ITEM_INFO_RECEIVED test")
			if targetFrame and initFn and rowPending then
				initFn(targetFrame, rowPending)
				check(tHooks.state.requestedItemIDs[idPending] == true,
					"Binding 'Item #990003' row registers 990003 in requestedItemIDs")

				local rebuilds = 0
				local origS, origA = ArmoryEngine.BuildCatalog, ArmoryEngine.BuildCatalogAsync
				ArmoryEngine.BuildCatalog = function(...) rebuilds = rebuilds + 1; return origS(...) end
				ArmoryEngine.BuildCatalogAsync = function(...) rebuilds = rebuilds + 1; return origA(...) end

				resolvedPending = true
				app.ui.armoryView._scripts.OnEvent(app.ui.armoryView, "GET_ITEM_INFO_RECEIVED", idPending, true)

				ArmoryEngine.BuildCatalog = origS
				ArmoryEngine.BuildCatalogAsync = origA

				local nameCell = targetFrame.cellGroup and targetFrame.cellGroup.cellsByKey and targetFrame.cellGroup.cellsByKey.name
				local cellTxt = (nameCell and nameCell.fs and nameCell.fs:GetText()) or ""
				check(rebuilds == 0, "GET_ITEM_INFO_RECEIVED triggers 0 catalog rebuilds, got " .. tostring(rebuilds))
				check(rowPending.name == "Bracers of Instant Cache" and cellTxt:find("Bracers of Instant Cache", 1, true) ~= nil and cellTxt:find("Item #", 1, true) == nil,
					"GET_ITEM_INFO_RECEIVED replaces 'Item #990003' in-place, cell='" .. cellTxt .. "'")
			end
		end

		_G.C_Item = prevCItem
		_G.GetItemInfo = prevGetItemInfo
		_G.GetItemInfoInstant = prevGetInst
		_G.GetItemStats = prevGetStats
		testDB.ahPrices = prevAH
		testDB.armoryMinPrices = prevArmoryPrices
		ArmoryDB.Init(testDB)
	end

	-- 10C. Performance Budget Assertions: EnsureLoaded + BuildCatalog("able") fast;
	--      syncFirstSlice=true <= 5 slices warm; default BuildCatalogAsync multi-slice & BeginEval/EndEval depth == 0
	do
		local evalDepth = 0
		local origBeginEval, origEndEval = ns.BeginEval, ns.EndEval
		ns.BeginEval = function(...) evalDepth = evalDepth + 1; if origBeginEval then return origBeginEval(...) end end
		ns.EndEval = function(...) evalDepth = evalDepth - 1; if origEndEval then return origEndEval(...) end end

		local t0 = os.clock()
		ArmoryData.EnsureLoaded()
		local t1 = os.clock()
		local warmCat = ArmoryEngine.BuildCatalog({
			wearScope = "able", schoolKey = "shadow", playerClass = "WARLOCK", playerLevel = 60,
			econKey = testEcon, charKey = testChar,
		})
		local t2 = os.clock()
		local loadMs = (t1 - t0) * 1000
		local buildMs = (t2 - t1) * 1000
		check(warmCat and type(warmCat.rows) == "table" and #warmCat.rows > 50 and loadMs < 200 and buildMs < 250,
			string.format("ArmoryData.EnsureLoaded (%.2fms) + BuildCatalog('able') (%.2fms) within budget, rows=%d",
				loadMs, buildMs, warmCat and warmCat.rows and #warmCat.rows or 0))
		check(evalDepth == 0, "BeginEval/EndEval depth == 0 after BuildCatalog('able'), got " .. tostring(evalDepth))

		local prevProf = _G.debugprofilestop
		local prevTimer = _G.C_Timer
		_G.debugprofilestop = function() return os.clock() * 1000 end
		local syncQ = {}
		_G.C_Timer = {
			After = function(_, fn) syncQ[#syncQ + 1] = fn end,
			NewTimer = prevTimer and prevTimer.NewTimer,
		}
		local syncCat = nil
		local syncSlices = 1
		ArmoryEngine.BuildCatalogAsync({
			wearScope = "able", schoolKey = "shadow", playerClass = "WARLOCK", playerLevel = 60,
			econKey = testEcon, charKey = testChar, syncFirstSlice = true,
		}, function(res)
			syncCat = res
		end)
		while #syncQ > 0 and syncSlices < 50 do
			local fn = table.remove(syncQ, 1)
			syncSlices = syncSlices + 1
			fn()
		end
		_G.debugprofilestop = prevProf
		check(syncCat ~= nil and type(syncCat.rows) == "table" and #syncCat.rows > 50 and syncSlices <= 10,
			"BuildCatalogAsync(syncFirstSlice=true) finishes in <= 10 slices warm, slices=" .. tostring(syncSlices))
		check(evalDepth == 0, "BeginEval/EndEval depth == 0 after syncFirstSlice BuildCatalogAsync, got " .. tostring(evalDepth))

		-- Default BuildCatalogAsync (headless without debugprofilestop) executes across multiple slices and balances BeginEval/EndEval
		local defQ = {}
		_G.C_Timer = {
			After = function(_, fn) defQ[#defQ + 1] = fn end,
			NewTimer = prevTimer and prevTimer.NewTimer,
		}
		local defCat = nil
		local defSlices = 0
		ArmoryEngine.BuildCatalogAsync({
			wearScope = "able", schoolKey = "shadow", playerClass = "WARLOCK", playerLevel = 60,
			econKey = testEcon, charKey = testChar,
		}, function(res)
			defCat = res
		end)
		while #defQ > 0 and defSlices < 500 do
			local fn = table.remove(defQ, 1)
			defSlices = defSlices + 1
			fn()
		end
		_G.C_Timer = prevTimer
		check(defCat ~= nil and defSlices >= 2 and evalDepth == 0,
			string.format("Default BuildCatalogAsync executes across multiple slices (slices=%d) and returns BeginEval/EndEval depth to 0 (depth=%d)",
				defSlices, evalDepth))

		ns.BeginEval, ns.EndEval = origBeginEval, origEndEval
	end

	-- 10D. Classic Era Fallback (873 Staff of Jordan etc.), Live Forever Hydration, Companion MarketData AH Pricing,
	--      ArmoryDB Replicate Uncached Fixed-Stat Guard, DressUpModel 3D Preview & Rogue 1H Axes
	do
		-- (1) ArmoryData includes untouched Classic Era epics (dynFlags == 3) and excludes SoD 200k-249k items
		local rec873 = ArmoryData.GetItem(873)
		check(type(rec873) == "table" and rec873.name == "Staff of Jordan" and rec873.q == 4
			and rec873.reqLv == 35 and rec873.ilvl == 40 and rec873.bop == false and rec873.dynFlags == 3
			and rec873.stats and (rec873.stats.sp or 0) >= 26,
			"873 Staff of Jordan present in ArmoryData with Classic Era fallback (reqLv=35, ilvl=40, dynFlags=3, sp>=26)")
		for _, eraID in ipairs({ 18842, 19356, 1980, 942, 2244, 14551 }) do
			local r = ArmoryData.GetItem(eraID)
			check(type(r) == "table" and r.dynFlags == 3,
				"Classic Era epic " .. tostring(eraID) .. " present in ArmoryData with dynFlags=3")
		end
		check(ArmoryEngine.IsClassAble(rec873, "WARLOCK") == true,
			"Warlock can wield 873 Staff of Jordan (Staves subClass=10)")

		-- Rogue 1H Axe proficiency (WoW: Forever allows Rogues to wield 1H Axes, subClass=0)
		check(ArmoryEngine.IsClassAble({ classID = 2, subClassID = 0, equipLoc = "INVTYPE_WEAPON", allowClass = -1 }, "ROGUE") == true,
			"Rogue IsClassAble allows 1H Axes (subClassID=0)")

		-- (2) Live Forever GetItemStats override for dynFlags=3 + school-specific keys + RefreshRowLiveStats
		local prevCItem = _G.C_Item
		local prevGetItemInfo = _G.GetItemInfo
		local prevGetStats = _G.GetItemStats
		local prevQueryLive = ns.QueryLiveAH
		local prevQuerySnap = ns.QueryLocalSnapshot
		local prevArmoryPrices = testDB.armoryMinPrices
		local cached873 = false
		local hydratedReqIDs = {}

		local function mockInfo873(q)
			local nid = tonumber(q) or tonumber(tostring(q):match("item:(%d+)"))
			if nid == 873 and cached873 then
				return "Staff of Jordan", "|cffa335ee|Hitem:873::::::::35:::::::|h[Staff of Jordan]|h|r", 4, 40, 35,
					"Weapon", "Staves", 1, "INVTYPE_2HWEAPON", 135150, 0, 2, 10
			end
			return prevGetItemInfo and prevGetItemInfo(q)
		end
		_G.GetItemInfo = mockInfo873
		_G.C_Item = {
			IsItemDataCachedByID = function(id)
				if id == 873 then return cached873 end
				return prevCItem and prevCItem.IsItemDataCachedByID and prevCItem.IsItemDataCachedByID(id) or false
			end,
			GetItemInfo = mockInfo873,
			GetItemNameByID = function(id)
				if id == 873 then return "Staff of Jordan" end
				return prevCItem and prevCItem.GetItemNameByID and prevCItem.GetItemNameByID(id) or nil
			end,
			GetItemInfoInstant = prevCItem and prevCItem.GetItemInfoInstant or _G.GetItemInfoInstant,
			GetItemStats = function(lnk)
				if type(lnk) == "string" and lnk:find("item:873", 1, true) and cached873 then
					return {
						ITEM_MOD_INTELLECT_SHORT = 20,
						ITEM_MOD_SPIRIT_SHORT = 10,
						ITEM_MOD_HIT_RATING_SHORT = 15,
						ITEM_MOD_SPELL_POWER_SHORT = 60,
						ITEM_MOD_SHADOW_DAMAGE_DONE_SHORT = 5,
						ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 29.9,
					}
				end
				return prevGetStats and prevGetStats(lnk) or nil
			end,
			RequestLoadItemDataByID = function(id)
				hydratedReqIDs[id] = true
			end,
		}
		_G.GetItemStats = _G.C_Item.GetItemStats

		-- Companion MarketData snapshot prices fixed-stat BoE 873 at 90g 95s (909500c) without Armory scan
		ArmoryDB.Init(testDB)
		testDB.armoryMinPrices = {}
		ns.QueryLiveAH = function() return nil, nil end
		ns.QueryLocalSnapshot = function(itemID, econ)
			if itemID == 873 and econ == testEcon then
				return 909500, { updatedAt = _G.time() - 300, qty = 12 }
			end
			return nil, nil
		end

		local catMarket = ArmoryEngine.BuildCatalog({
			wearScope = "able", schoolKey = "shadow", playerClass = "WARLOCK", playerLevel = 60,
			econKey = testEcon, charKey = testChar,
		})
		local r873 = nil
		for _, r in ipairs(catMarket.rows or {}) do
			if r.itemID == 873 then r873 = r; break end
		end
		check(r873 ~= nil and r873.ahPrice == 909500 and r873.costCopper == 909500 and r873._needsLiveStats == true,
			"Uncached 873 Staff of Jordan built with companion MarketData ahPrice=909500 and _needsLiveStats=true")

		local upg873 = ArmoryEngine.FilterAndSort(catMarket.rows, {
			mode = "upgrades", source = "all", upgradesOnly = false, wearScope = "able",
			playerClass = "WARLOCK", playerLevel = 60, school = "shadow", search = "jordan",
		})
		local ahSrc873 = ArmoryEngine.FilterAndSort(catMarket.rows, {
			mode = "upgrades", source = "ah", upgradesOnly = false, wearScope = "able",
			playerClass = "WARLOCK", playerLevel = 60, school = "shadow", search = "jordan",
		})
		local bis873 = ArmoryEngine.FilterAndSort(catMarket.rows, {
			mode = "bis", source = "all", wearScope = "able",
			playerClass = "WARLOCK", playerLevel = 60, school = "shadow", search = "jordan",
		})
		check(#upg873 >= 1 and upg873[1].itemID == 873, "Staff of Jordan (873) appears in Upgrades from MarketData price")
		check(#ahSrc873 >= 1 and ahSrc873[1].itemID == 873, "Staff of Jordan (873) matches Src: AH filter")
		check(#bis873 >= 1 and bis873[1].itemID == 873, "Staff of Jordan (873) appears in BiS & Sets")

		-- Level 34 Warlock vs Level 35 Warlock under Wear: Now vs Wear: Able
		local nowLv34 = ArmoryEngine.FilterAndSort(catMarket.rows, {
			mode = "bis", wearScope = "now", playerClass = "WARLOCK", playerLevel = 34, school = "shadow", search = "jordan",
		})
		local ableLv34 = ArmoryEngine.FilterAndSort(catMarket.rows, {
			mode = "bis", wearScope = "able", playerClass = "WARLOCK", playerLevel = 34, school = "shadow", search = "jordan",
		})
		local nowLv35 = ArmoryEngine.FilterAndSort(catMarket.rows, {
			mode = "bis", wearScope = "now", playerClass = "WARLOCK", playerLevel = 35, school = "shadow", search = "jordan",
		})
		check(#nowLv34 == 0 and #ableLv34 >= 1 and #nowLv35 >= 1,
			string.format("873 hidden in Wear: Now at Lv 34 (%d), shown in Wear: Able at Lv 34 (%d) & Wear: Now at Lv 35 (%d)",
				#nowLv34, #ableLv34, #nowLv35))

		-- Simulate server caching Forever stats for 873 and verify RefreshRowLiveStats hydrates SP=60+5=65
		cached873 = true
		local didChange = ArmoryEngine.RefreshRowLiveStats(r873, catMarket.equipped, "shadow", "WARLOCK", 35)
		check(didChange == true and r873.basePower == 60 and r873.schoolPower == 5 and r873.totalPower == 65
			and r873.stats.int == 20 and r873.stats.spi == 10 and r873.stats.hit == 15 and r873._needsLiveStats == false,
			string.format("RefreshRowLiveStats hydrates live Forever 873 stats (total=%s base=%s shadow=%s int=%s hit=%s)",
				tostring(r873.totalPower), tostring(r873.basePower), tostring(r873.schoolPower),
				tostring(r873.stats and r873.stats.int), tostring(r873.stats and r873.stats.hit)))

		-- (3) ArmoryDB passive Replicate scan keeps uncached (link=nil, hasAllInfo=false) fixed-stat 873 without marking partial
		do
			local prevCAH = _G.C_AuctionHouse
			local prevTimer = _G.C_Timer
			local prevCF = _G.CreateFrame
			local freshNS = { ArmoryData = ArmoryData, DetectActiveEconomy = function() return testEcon end }
			local repChunk, repErr = loadfile(testsDir .. "../ArmoryDB.lua")
			check(repChunk ~= nil, "Load fresh ArmoryDB.lua chunk: " .. tostring(repErr))
			if repChunk then
				repChunk("MerchantMaster", freshNS)
				local freshDB = { armoryMinPrices = {}, armoryMeta = {}, armoryWishlist = {} }
				freshNS.ArmoryDB.Init(freshDB)
				local capturedListener = nil
				_G.CreateFrame = function(ft, n, p, tpl)
					local f = prevCF(ft, n, p, tpl)
					capturedListener = f
					return f
				end
				freshNS.ArmoryDB.InstallPassiveReplicateListener()
				_G.CreateFrame = prevCF

				_G.C_Timer = { After = function(_, fn) if type(fn) == "function" then fn() end end }
				_G.C_AuctionHouse = {
					GetNumReplicateItems = function() return 1 end,
					GetReplicateItemInfo = function(idx)
						if idx == 0 then
							return "Staff of Jordan", 135150, 1, 4, true, 35, 0, 900000, 1000, 909500, 0, nil, nil, "Seller", nil, 0, 873, false
						end
					end,
					GetReplicateItemLink = function(_) return nil end,
				}
				check(capturedListener ~= nil and capturedListener._scripts and type(capturedListener._scripts.OnEvent) == "function",
					"Captured fresh ArmoryDB Replicate listener frame")
				if capturedListener and capturedListener._scripts and capturedListener._scripts.OnEvent then
					capturedListener._scripts.OnEvent(capturedListener, "AUCTION_HOUSE_SHOW")
					capturedListener._scripts.OnEvent(capturedListener, "REPLICATE_ITEM_LIST_UPDATE")
				end
				local gotRepPrice = freshNS.ArmoryDB.GetPrice("873", testEcon)
				local gotMeta = freshNS.ArmoryDB.GetScanMeta(testEcon)
				check(gotRepPrice == 909500 and gotMeta and gotMeta.isPartial == false,
					"Passive Replicate scan commits uncached fixed-stat 873 (909500) with isPartial=false")
			end
			_G.C_AuctionHouse = prevCAH
			_G.C_Timer = prevTimer
			_G.CreateFrame = prevCF
		end

		-- (4) DressUpModel 3D Preview: left-click uses Dress() + TryOn without spamming SetUnit, uncached retries on GET_ITEM_INFO_RECEIVED, ResetPreview resets
		if type(tHooks) == "table" and tHooks.model and app.ui and app.ui.armoryView then
			local m = tHooks.model
			local logCalls = {}
			local origSetUnit, origTryOn, origClear, origDress = m.SetUnit, m.TryOn, m.ClearModel, m.Dress
			m.SetUnit = function(self, unit)
				logCalls[#logCalls + 1] = { fn = "SetUnit", arg = unit }
				if type(origSetUnit) == "function" then return origSetUnit(self, unit) end
			end
			m.Dress = function(self)
				logCalls[#logCalls + 1] = { fn = "Dress" }
				if type(origDress) == "function" then return origDress(self) end
			end
			m.TryOn = function(self, lnk)
				logCalls[#logCalls + 1] = { fn = "TryOn", arg = lnk }
				if type(origTryOn) == "function" then return origTryOn(self, lnk) end
			end
			m.ClearModel = function(self)
				logCalls[#logCalls + 1] = { fn = "ClearModel" }
				if type(origClear) == "function" then return origClear(self) end
			end

			-- Check DressUpModel frame creation preference in UI_Armory source / object type if mocked
			if type(m.GetObjectType) == "function" then
				local ot = m:GetObjectType()
				check(ot == "DressUpModel" or ot == "PlayerModel" or ot == "Frame",
					"Armory model frame objectType valid: " .. tostring(ot))
			end

			app.panel:Show()
			app.setTab("armory")
			app.refresh()
			tHooks.state.modelUnitLoaded = true
			logCalls = {}

			-- Click uncached item 873 first -> Dress + TryOn("item:873") + requests item load, 0 extra SetUnit calls
			cached873 = false
			hydratedReqIDs = {}
			local fakeRowWidget = { data = { key = "873", itemID = 873, name = "Staff of Jordan", link = "item:873", kind = "db_item" } }
			local handleClickOk = pcall(function()
				if tHooks.table and tHooks.table.scrollBox then
					local frames = (tHooks.table.scrollBox.GetFrames and tHooks.table.scrollBox:GetFrames()) or tHooks.table.scrollBox._frames
					local f1 = frames and frames[1]
					local cell1 = f1 and f1.cellGroup and f1.cellGroup.cellsByKey and f1.cellGroup.cellsByKey.name
					if f1 and cell1 and cell1._scripts and cell1._scripts.OnClick then
						f1.data = fakeRowWidget.data
						cell1._scripts.OnClick(cell1, "LeftButton")
					end
				end
			end)
			check(handleClickOk, "Row cell LeftButton OnClick preview executes cleanly")

			local setUnitClicks, dressClicks, tryOnClicks = 0, 0, 0
			for _, c in ipairs(logCalls) do
				if c.fn == "SetUnit" then setUnitClicks = setUnitClicks + 1
				elseif c.fn == "Dress" then dressClicks = dressClicks + 1
				elseif c.fn == "TryOn" then tryOnClicks = tryOnClicks + 1 end
			end
			check(setUnitClicks == 0 and dressClicks >= 1 and tryOnClicks >= 1
				and tHooks.state.pendingPreviewItemID == 873 and hydratedReqIDs[873] == true,
				string.format("3D preview uses Dress+TryOn (SetUnit=%d Dress=%d TryOn=%d) & queues uncached 873 load",
					setUnitClicks, dressClicks, tryOnClicks))

			-- When GET_ITEM_INFO_RECEIVED fires for 873, pendingPreviewItemID clears & retries TryOn with full hyperlink
			logCalls = {}
			cached873 = true
			local prevPrevTimer = _G.C_Timer
			_G.C_Timer = { After = function(_, fn) if type(fn) == "function" then fn() end end }
			app.ui.armoryView._scripts.OnEvent(app.ui.armoryView, "GET_ITEM_INFO_RECEIVED", 873, true)
			_G.C_Timer = prevPrevTimer
			local retryTryOnLink = nil
			for _, c in ipairs(logCalls) do
				if c.fn == "TryOn" then retryTryOnLink = c.arg end
			end
			check(tHooks.state.pendingPreviewItemID == nil and type(retryTryOnLink) == "string" and retryTryOnLink:find("Staff of Jordan", 1, true) ~= nil,
				"GET_ITEM_INFO_RECEIVED retries 3D TryOn with full cached link: " .. tostring(retryTryOnLink))

			-- ResetPreview restores worn gear cleanly and clears overlay/text
			logCalls = {}
			ns.ArmoryUI.ResetPreview()
			check(tHooks.state.previewLink == nil and tHooks.state.pendingPreviewItemID == nil
				and (not tHooks.previewOverlay or not tHooks.previewOverlay:IsShown()),
				"ResetPreview clears previewLink, pendingPreviewItemID, and hides overlay")

			m.SetUnit, m.TryOn, m.ClearModel, m.Dress = origSetUnit, origTryOn, origClear, origDress
		end

		_G.C_Item = prevCItem
		_G.GetItemInfo = prevGetItemInfo
		_G.GetItemStats = prevGetStats
		ns.QueryLiveAH = prevQueryLive
		ns.QueryLocalSnapshot = prevQuerySnap
		testDB.armoryMinPrices = prevArmoryPrices
		ArmoryDB.Init(testDB)
	end
end

---------------------------------------------------------------------------------------------------
-- 16. Blizzard-Armory Visual Overhaul: 13 TGA Assets, Profile/Stats Engine, Left Pane & Zero-Rebuild Events
---------------------------------------------------------------------------------------------------
do
	local addonRoot = testsDir .. "../"

	-- 16A. Verify all 13 Assets/armory/*.tga files exist, valid TGA 2.0 32-bit BGRA headers & non-zero alpha
	local expectedAssets = {
		{ file = "stat_frame.tga",     w = 128, h = 128 },
		{ file = "stat_heart.tga",     w = 128, h = 128 },
		{ file = "stat_mana.tga",      w = 128, h = 128 },
		{ file = "stat_rage.tga",      w = 128, h = 128 },
		{ file = "stat_energy.tga",    w = 128, h = 128 },
		{ file = "stat_str.tga",       w = 128, h = 128 },
		{ file = "stat_int.tga",       w = 128, h = 128 },
		{ file = "stat_agi.tga",       w = 128, h = 128 },
		{ file = "stat_sta.tga",       w = 128, h = 128 },
		{ file = "stat_crit.tga",      w = 128, h = 128 },
		{ file = "stat_spi.tga",       w = 128, h = 128 },
		{ file = "slot_border.tga",    w = 64,  h = 64  },
		{ file = "enchant_socket.tga", w = 64,  h = 64  },
	}
	check(#expectedAssets == 13, "Armory asset manifest validates all 13 TGA files")
	for _, spec in ipairs(expectedAssets) do
		local path = addonRoot .. "Assets/armory/" .. spec.file
		local fh = io.open(path, "rb")
		check(fh ~= nil, "Assets/armory/" .. spec.file .. " exists")
		if fh then
			local data = fh:read("*a")
			fh:close()
			local expectedBytes = 18 + (spec.w * spec.h * 4) + 26
			check(#data == expectedBytes,
				string.format("%s exact TGA 2.0 size=%d (got %d)", spec.file, expectedBytes, #data))
			local idLen = data:byte(1)
			local cmapType = data:byte(2)
			local imgType = data:byte(3)
			local w = data:byte(13) + data:byte(14) * 256
			local h = data:byte(15) + data:byte(16) * 256
			local bpp = data:byte(17)
			local desc = data:byte(18)
			local footerSig = data:sub(#data - 17, #data)
			check(idLen == 0 and cmapType == 0 and imgType == 2 and bpp == 32 and desc == 0x08,
				string.format("%s valid TGA 2.0 uncompressed 32-bit BGRA header (type=%d bpp=%d desc=0x%02x)",
					spec.file, imgType, bpp, desc))
			check(w == spec.w and h == spec.h,
				string.format("%s dimensions %dx%d (got %dx%d)", spec.file, spec.w, spec.h, w, h))
			check(footerSig == "TRUEVISION-XFILE.\0",
				spec.file .. " carries valid TGA 2.0 TRUEVISION-XFILE footer")
			local maxAlpha, nonZeroAlpha = 0, 0
			local pixelBytesEnd = 18 + (w * h * 4)
			for i = 22, pixelBytesEnd, 4 do
				local a = data:byte(i)
				if a > 0 then
					nonZeroAlpha = nonZeroAlpha + 1
					if a > maxAlpha then maxAlpha = a end
				end
			end
			check(maxAlpha == 255 and nonZeroAlpha > 0,
				string.format("%s has crisp non-zero alpha pixels (max=%d count=%d)", spec.file, maxAlpha, nonZeroAlpha))
			if spec.file == "slot_border.tga" then
				local function alphaAt(px, py)
					return data:byte(18 + (py * 64 + px) * 4 + 4)
				end
				check(alphaAt(0, 0) == 255 and alphaAt(2, 2) == 255 and alphaAt(61, 61) == 255 and alphaAt(63, 63) == 255,
					"slot_border.tga has solid alpha=255 across 3px outer border ring")
				check(alphaAt(3, 3) == 0 and alphaAt(32, 32) == 0,
					"slot_border.tga interior (3,3) and center (32,32) are transparent (alpha=0)")
			elseif spec.file == "enchant_socket.tga" then
				local function alphaAt(px, py)
					return data:byte(18 + (py * 64 + px) * 4 + 4)
				end
				check(alphaAt(0, 0) == 0 and alphaAt(63, 0) == 0 and alphaAt(0, 63) == 0 and alphaAt(63, 63) == 0,
					"enchant_socket.tga outer corners are transparent (alpha=0)")
				check(alphaAt(31, 31) == 0 and alphaAt(32, 32) == 0 and alphaAt(32, 16) == 0,
					"enchant_socket.tga interior circular cutout is transparent (alpha=0)")
				-- Ring sits around r=27 from center (31.5, 31.5), so cardinal points (31, 4)/(32, 4)/(4, 31)/(59, 31) have solid alpha=255
				check(alphaAt(31, 4) == 255 and alphaAt(31, 59) == 255 and alphaAt(4, 31) == 255 and alphaAt(59, 31) == 255,
					"enchant_socket.tga circular ring has solid alpha=255 at all 4 cardinal ring points")
				check(alphaAt(31, 4) == alphaAt(32, 4) and alphaAt(31, 59) == alphaAt(32, 59),
					"enchant_socket.tga circular ring maintains clean symmetry")
			end
		end
	end

	-- 16A-2. Verify all 4 Concept J BLP2 wardrobe assets (magic, DXT1/DXT5, dimensions, full mipmaps)
	do
		local function readU32LE(buf, pos)
			local b1, b2, b3, b4 = buf:byte(pos, pos + 3)
			return b1 + b2 * 256 + b3 * 65536 + b4 * 16777216
		end
		local expectedBlps = {
			{ file = "wardrobe_bg.blp",      w = 512, h = 1024, alphaDepth = 0, alphaEnc = 0, blockBytes = 8,  mips = 11, kind = "DXT1" },
			{ file = "wardrobe_frame.blp",   w = 512, h = 1024, alphaDepth = 8, alphaEnc = 7, blockBytes = 16, mips = 11, kind = "DXT5" },
			{ file = "wardrobe_slot.blp",    w = 64,  h = 64,   alphaDepth = 8, alphaEnc = 7, blockBytes = 16, mips = 7,  kind = "DXT5" },
			{ file = "wardrobe_divider.blp", w = 512, h = 32,   alphaDepth = 8, alphaEnc = 7, blockBytes = 16, mips = 10, kind = "DXT5" },
		}
		check(#expectedBlps == 4, "Concept J asset manifest validates all 4 BLP2 wardrobe files")
		for _, spec in ipairs(expectedBlps) do
			local path = addonRoot .. "Assets/armory/" .. spec.file
			local fh = io.open(path, "rb")
			check(fh ~= nil, "Assets/armory/" .. spec.file .. " exists")
			if fh then
				local fileSize = fh:seek("end") or 0
				fh:seek("set", 0)
				local hdr = fh:read(148) or ""
				fh:seek("set", 1172)
				local mip0Sample = fh:read(64) or ""
				fh:close()
				check(fileSize >= 1172 and #hdr == 148,
					string.format("%s size >= 1172B header+palette (got %d, hdr=%d)", spec.file, fileSize, #hdr))
				local magic = hdr:sub(1, 4)
				local btype = readU32LE(hdr, 5)
				local enc = hdr:byte(9)
				local aDepth = hdr:byte(10)
				local aEnc = hdr:byte(11)
				local hasMips = hdr:byte(12)
				local w = readU32LE(hdr, 13)
				local h = readU32LE(hdr, 17)
				check(magic == "BLP2" and btype == 1,
					string.format("%s has valid BLP2 magic and type=1 (magic=%q type=%d)", spec.file, magic, btype))
				check(enc == 2 and aDepth == spec.alphaDepth and aEnc == spec.alphaEnc,
					string.format("%s uses %s encoding (enc=%d aDepth=%d aEnc=%d)",
						spec.file, spec.kind, enc, aDepth, aEnc))
				check(hasMips == 1, string.format("%s enables mipmaps (hasMips=%d)", spec.file, hasMips))
				check(w == spec.w and h == spec.h,
					string.format("%s dimensions %dx%d (got %dx%d)", spec.file, spec.w, spec.h, w, h))

				local expectedOff = 1172 -- 148-byte BLP2 header + 1024-byte palette
				local mw, mh = w, h
				for m = 1, 16 do
					local mOff = readU32LE(hdr, 21 + (m - 1) * 4)
					local mLen = readU32LE(hdr, 85 + (m - 1) * 4)
					if m <= spec.mips then
						local blocksX = math.max(1, math.ceil(mw / 4))
						local blocksY = math.max(1, math.ceil(mh / 4))
						local expLen = blocksX * blocksY * spec.blockBytes
						check(mOff == expectedOff and mLen == expLen and (mOff + mLen) <= fileSize,
							string.format("%s mip %d (%dx%d) offset=%d len=%d (expected off=%d len=%d)",
								spec.file, m - 1, mw, mh, mOff, mLen, expectedOff, expLen))
						expectedOff = expectedOff + expLen
						mw = math.max(1, math.floor(mw / 2))
						mh = math.max(1, math.floor(mh / 2))
					else
						check(mOff == 0 and mLen == 0,
							string.format("%s unused mip slot %d is zeroed (off=%d len=%d)", spec.file, m - 1, mOff, mLen))
					end
				end
				check(fileSize == expectedOff and #mip0Sample == 64,
					string.format("%s exact BLP2 file size=%d with full %d-level mipmap chain (got %d)",
						spec.file, expectedOff, spec.mips, fileSize))
			end
		end
	end

	-- Save WoW API globals before profile/stats/UI checks
	local savedGlobals = {
		UnitName = _G.UnitName,
		UnitLevel = _G.UnitLevel,
		UnitRace = _G.UnitRace,
		UnitClass = _G.UnitClass,
		GetGuildInfo = _G.GetGuildInfo,
		GetRealmName = _G.GetRealmName,
		UnitHealthMax = _G.UnitHealthMax,
		UnitPowerType = _G.UnitPowerType,
		UnitPowerMax = _G.UnitPowerMax,
		UnitStat = _G.UnitStat,
		GetCritChance = _G.GetCritChance,
		GetRangedCritChance = _G.GetRangedCritChance,
		GetSpellCritChance = _G.GetSpellCritChance,
		GetSpellBonusDamage = _G.GetSpellBonusDamage,
		GetSpellBonusHealing = _G.GetSpellBonusHealing,
		UnitAttackPower = _G.UnitAttackPower,
		UnitRangedAttackPower = _G.UnitRangedAttackPower,
		UnitArmor = _G.UnitArmor,
		GetHitModifier = _G.GetHitModifier,
		GetSpellHitModifier = _G.GetSpellHitModifier,
		GetInventoryItemLink = _G.GetInventoryItemLink,
		GetInventoryItemTexture = _G.GetInventoryItemTexture,
		GetInventoryItemQuality = _G.GetInventoryItemQuality,
		RAID_CLASS_COLORS = _G.RAID_CLASS_COLORS,
		ITEM_QUALITY_COLORS = _G.ITEM_QUALITY_COLORS,
	}

	local function restoreSavedGlobals()
		for k, v in pairs(savedGlobals) do _G[k] = v end
	end

	-- 16B. ArmoryEngine.ReadCharacterProfile() & ReadCharacterStats()
	check(type(ArmoryEngine.ReadCharacterProfile) == "function", "ArmoryEngine.ReadCharacterProfile is exported")
	check(type(ArmoryEngine.ReadCharacterStats) == "function", "ArmoryEngine.ReadCharacterStats is exported")

	-- (i) Headless fallback (all unit stat APIs nil)
	_G.UnitHealthMax = nil
	_G.UnitPowerType = nil
	_G.UnitPowerMax = nil
	_G.UnitStat = nil
	_G.GetCritChance = nil
	_G.GetRangedCritChance = nil
	_G.GetSpellCritChance = nil
	_G.GetSpellBonusDamage = nil
	_G.GetSpellBonusHealing = nil
	_G.UnitAttackPower = nil
	_G.UnitRangedAttackPower = nil
	_G.UnitArmor = nil
	_G.GetHitModifier = nil
	_G.GetSpellHitModifier = nil
	local fbStats = ArmoryEngine.ReadCharacterStats("shadow", { slots = {} })
	check(type(fbStats) == "table" and fbStats.source == "fallback" and type(fbStats.tiles) == "table" and #fbStats.tiles == 8,
		"Headless ReadCharacterStats returns source='fallback' with 8 tiles, got source=" .. tostring(fbStats and fbStats.source))

	-- (i-b) Partial-live fallback: live UnitHealthMax while combat APIs are nil still derives gear SP/Armor
	_G.UnitHealthMax = function() return 358 end
	local partialEq = { slots = { [1] = { itemID = 10025, stats = { shadow = 24, int = 10, armor = 65 } } } }
	local partialStats = ArmoryEngine.ReadCharacterStats("shadow", partialEq)
	check(partialStats and partialStats.source == "live" and partialStats.health.total == 358
		and (partialStats.combat.spellPower or 0) >= 24 and (partialStats.combat.armor or 0) >= 65,
		string.format("Partial-live ReadCharacterStats preserves gear fallback (SP=%s Armor=%s)",
			tostring(partialStats and partialStats.combat and partialStats.combat.spellPower),
			tostring(partialStats and partialStats.combat and partialStats.combat.armor)))

	-- (ii) Warrior Rage
	_G.UnitName = function() return "Grommash" end
	_G.UnitLevel = function() return 60 end
	_G.UnitRace = function() return "Orc", "Orc" end
	_G.UnitClass = function() return "Warrior", "WARRIOR", 1 end
	_G.UnitHealthMax = function() return 4120 end
	_G.UnitPowerType = function() return 1, "RAGE" end
	_G.UnitPowerMax = function() return 100 end
	_G.UnitStat = function(_, idx) local t = { 210, 95, 198, 35, 50 }; return t[idx] or 0, t[idx] or 0, 0, 0 end
	_G.GetCritChance = function() return 18.4 end
	_G.UnitAttackPower = function() return 740, 0, 0 end
	_G.UnitArmor = function() return 5420, 5420, 5420, 0, 0 end
	local warProf = ArmoryEngine.ReadCharacterProfile()
	local warStats = ArmoryEngine.ReadCharacterStats("melee", { slots = {} })
	check(warProf.classFile == "WARRIOR" and approx(warProf.classColor.r, 0.78, 0.02),
		"ReadCharacterProfile returns Warrior classColor")
	check(warStats.source == "live" and warStats.resourceKey == "rage" and warStats.resourceLabel == "RAGE"
		and warStats.tiles[2].iconName == "stat_rage" and warStats.tiles[2].valueText == "100",
		"Warrior ReadCharacterStats exposes Rage resource (100, stat_rage)")

	-- (iii) Rogue Energy
	_G.UnitClass = function() return "Rogue", "ROGUE", 4 end
	_G.UnitPowerType = function() return 3, "ENERGY" end
	_G.UnitPowerMax = function() return 100 end
	local rogStats = ArmoryEngine.ReadCharacterStats("melee", { slots = {} })
	check(rogStats.source == "live" and rogStats.resourceKey == "energy" and rogStats.resourceLabel == "ENERGY"
		and rogStats.tiles[2].iconName == "stat_energy" and rogStats.tiles[2].valueText == "100",
		"Rogue ReadCharacterStats exposes Energy resource (100, stat_energy)")

	-- (iv) Vex Shadow Warlock Mana (synthetic fixture)
	local nineHealthMax = 358
	local nineStats = { 24, 30, 31, 44, 46 }
	local nineGear = {
		[15] = { id = 2241,  q = 2, icon = "Interface\\Icons\\INV_Misc_Cape_14",  link = "|cff1eff00|Hitem:2241::::::::17:::::|h[Desperado Cape]|h|r" },
		[5]  = { id = 6527,  q = 2, icon = "Interface\\Icons\\INV_Chest_Cloth_24", link = "|cff1eff00|Hitem:6527::::::::17:::::|h[Ancestral Robe]|h|r" },
		[9]  = { id = 14087, q = 1, icon = "Interface\\Icons\\INV_Bracer_05",      link = "|cffffffff|Hitem:14087::::::::17:::::|h[Beaded Cuffs]|h|r" },
		[10] = { id = 14089, q = 1, icon = "Interface\\Icons\\INV_Gauntlets_18",   link = "|cffffffff|Hitem:14089::::::::17:::::|h[Beaded Gloves]|h|r" },
		[6]  = { id = 6539,  q = 2, icon = "Interface\\Icons\\INV_Belt_06",        link = "|cff1eff00|Hitem:6539::::::::17:::::|h[Willow Belt]|h|r" },
		[7]  = { id = 14090, q = 2, icon = "Interface\\Icons\\INV_Pants_02",       link = "|cff1eff00|Hitem:14090::::::::17:::::|h[Beaded Britches]|h|r" },
		[8]  = { id = 202,   q = 1, icon = "Interface\\Icons\\INV_Boots_05",       link = "|cffffffff|Hitem:202::::::::17:::::|h[Thick Cloth Shoes]|h|r" },
		[16] = { id = 15109, q = 3, icon = "Interface\\Icons\\INV_Staff_13",       link = "|cff0070dd|Hitem:15109::::::::17:::::|h[Staff of Soran'ruk]|h|r" },
		[18] = { id = 5252,  q = 2, icon = "Interface\\Icons\\INV_Wand_07",        link = "|cff1eff00|Hitem:5252::::::::17:::::|h[Wand of Decay]|h|r" },
	}
	_G.UnitName = function() return "Vex Shadow" end
	_G.UnitLevel = function() return 17 end
	_G.UnitRace = function() return "Undead", "Scourge" end
	_G.UnitClass = function() return "Warlock", "WARLOCK", 9 end
	_G.GetGuildInfo = function() return "Trade Syndicate", "Member", 3 end
	_G.GetRealmName = function() return "Normal" end
	_G.UnitHealthMax = function() return nineHealthMax end
	_G.UnitPowerType = function() return 0, "MANA" end
	_G.UnitPowerMax = function() return 722 end
	_G.UnitStat = function(_, idx) local v = nineStats[idx] or 0; return v, v, 0, 0 end
	_G.GetCritChance = function() return 3.1 end
	_G.GetRangedCritChance = function() return 3.1 end
	_G.GetSpellCritChance = function() return 3.4 end
	_G.GetSpellBonusDamage = function() return 12 end
	_G.GetSpellBonusHealing = function() return 12 end
	_G.UnitAttackPower = function() return 26, 0, 0 end
	_G.UnitRangedAttackPower = function() return 30, 0, 0 end
	_G.UnitArmor = function() return 184, 184, 184, 0, 0 end
	_G.GetHitModifier = function() return 0 end
	_G.GetSpellHitModifier = function() return 0 end
	_G.GetInventoryItemLink = function(u, slot) return (u == "player" and nineGear[slot]) and nineGear[slot].link or nil end
	_G.GetInventoryItemTexture = function(u, slot) return (u == "player" and nineGear[slot]) and nineGear[slot].icon or nil end
	_G.GetInventoryItemQuality = function(u, slot) return (u == "player" and nineGear[slot]) and nineGear[slot].q or nil end

	local nsProf = ArmoryEngine.ReadCharacterProfile()
	check(nsProf.name == "Vex Shadow" and nsProf.level == 17 and nsProf.race == "Undead"
		and nsProf.className == "Warlock" and nsProf.classFile == "WARLOCK"
		and nsProf.guildName == "Trade Syndicate" and nsProf.realmName == "Normal",
		"ReadCharacterProfile matches Vex Shadow (Lv 17 Undead Warlock <Trade Syndicate> - Normal)")
	local nsStats = ArmoryEngine.ReadCharacterStats("shadow", { slots = {} })
	check(nsStats.source == "live" and nsStats.resourceKey == "mana" and nsStats.health.total == 358 and nsStats.resource.total == 722
		and nsStats.attributes.str.total == 24 and nsStats.attributes.agi.total == 30 and nsStats.attributes.sta.total == 31
		and nsStats.attributes.int.total == 44 and nsStats.attributes.spi.total == 46
		and nsStats.combat.spellPower == 12 and nsStats.combat.armor == 184,
		"ReadCharacterStats matches Vex Shadow live stats (HP 358, Mana 722, Str 24, Agi 30, Sta 31, Int 44, Spi 46, SP 12, Armor 184)")

	-- 16C. Verify Armory Left Pane UI: header, 19 slots, 8 stat tiles, zero overlap, hover tooltips, zero-rebuild events, zero idle OnUpdate
	local tHooks = ns.ArmoryUI._test or (app.ui.armoryView and app.ui.armoryView._test)
	check(type(tHooks) == "table", "UI_Armory exposes _test handles for Round 1 UI assertions")
	if type(tHooks) == "table" then
		-- Spy on SetDesaturated across all 19 slot icons so we verify real saturation state
		local desatState = {}
		local savedDesatFns = {}
		for slotID, btn in pairs(tHooks.slotButtons or {}) do
			if btn.icon then
				savedDesatFns[slotID] = btn.icon.SetDesaturated
				btn.icon.SetDesaturated = function(self, flag)
					desatState[slotID] = flag and true or false
					if savedDesatFns[slotID] then return savedDesatFns[slotID](self, flag) end
				end
			end
		end

		app.panel:Show()
		app.setTab("armory")
		if ns.ArmoryUI and ns.ArmoryUI.SetSchool then ns.ArmoryUI.SetSchool("shadow") end
		if app.armoryProvider and app.armoryProvider.OnEquipmentChanged then app.armoryProvider.OnEquipmentChanged() end
		app.armoryProvider.Layout(1180, 660)
		app.refresh()

		-- Header checks
		check(tHooks.charHeaderFs and tHooks.charHeaderFs:GetText() == "Vex Shadow",
			"Armory header displays 'Vex Shadow', got '" .. tostring(tHooks.charHeaderFs and tHooks.charHeaderFs:GetText()) .. "'")
		local subRaw = tHooks.charSubFs and tHooks.charSubFs:GetText() or ""
		local subClean = subRaw:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
		check(subClean == "17 Undead Warlock <Trade Syndicate> - Normal",
			"Armory subtitle displays '17 Undead Warlock <Trade Syndicate> - Normal', got '" .. tostring(subClean) .. "'")

		-- 19 equipment slots: equipped quality border colors + full saturation vs empty desaturated slots
		local slotCount = 0
		for slotID, btn in pairs(tHooks.slotButtons or {}) do
			slotCount = slotCount + 1
			local vc = btn.qualityBorder and btn.qualityBorder._vertexColor
			check(type(vc) == "table", "Slot " .. tostring(slotID) .. " sets qualityBorder vertexColor")
			local g = nineGear[slotID]
			if g then
				check(desatState[slotID] == false, "Equipped slot " .. tostring(slotID) .. " has SetDesaturated(false)")
				if g.q == 2 then
					check(vc[2] >= 0.90 and vc[1] <= 0.25, "Green equipped slot " .. tostring(slotID) .. " has vivid green border")
				elseif g.q == 3 then
					check(vc[3] >= 0.80 and vc[1] <= 0.15, "Blue equipped slot " .. tostring(slotID) .. " has vivid blue border")
				elseif g.q == 1 then
					check(vc[1] >= 0.90 and vc[2] >= 0.90 and vc[3] >= 0.90, "White equipped slot " .. tostring(slotID) .. " has crisp white border")
				end
			else
				check(desatState[slotID] == true, "Empty slot " .. tostring(slotID) .. " has SetDesaturated(true)")
				check(vc[1] <= 0.40 and vc[2] <= 0.40 and vc[3] <= 0.45,
					"Empty slot " .. tostring(slotID) .. " has muted charcoal border")
			end
		end
		check(slotCount == 19, "Paper-doll creates exactly 19 equipment slots, got " .. tostring(slotCount))

		-- Restore slot SetDesaturated spies
		for slotID, fn in pairs(savedDesatFns) do
			if tHooks.slotButtons[slotID] and tHooks.slotButtons[slotID].icon then
				tHooks.slotButtons[slotID].icon.SetDesaturated = fn
			end
		end

		-- 8 Stat Badge Tiles exact labels & values
		local expectedTiles = {
			{ label = "HEALTH",          val = "358", icon = "stat_heart" },
			{ label = "MANA",            val = "722", icon = "stat_mana"  },
			{ label = "STRENGTH",        val = "24",  icon = "stat_str"   },
			{ label = "INTELLECT",       val = "44",  icon = "stat_int"   },
			{ label = "AGILITY",         val = "30",  icon = "stat_agi"   },
			{ label = "STAMINA",         val = "31",  icon = "stat_sta"   },
			{ label = "CRITICAL STRIKE", val = "3%",  icon = "stat_crit"  },
			{ label = "SPIRIT",          val = "46",  icon = "stat_spi"   },
		}
		check(type(tHooks.statTiles) == "table" and #tHooks.statTiles == 8,
			"Stats panel creates exactly 8 stat badge tiles, got " .. tostring(tHooks.statTiles and #tHooks.statTiles))
		for i, exp in ipairs(expectedTiles) do
			local tile = tHooks.statTiles[i]
			check(tile ~= nil and tile.lblFs and tile.valFs and tile.frameTex and tile.glyphTex,
				"Stat tile #" .. i .. " exposes frameTex, glyphTex, valFs, lblFs")
			check(tile.lblFs:GetText() == exp.label,
				string.format("Stat tile #%d label='%s' (got '%s')", i, exp.label, tostring(tile.lblFs:GetText())))
			local gotVal = tostring(tile.valFs:GetText() or "")
			check(gotVal == exp.val or (exp.label == "CRITICAL STRIKE" and gotVal:find("3", 1, true) ~= nil and gotVal:find("%", 1, true) ~= nil),
				string.format("Stat tile #%d value='%s' (got '%s')", i, exp.val, gotVal))
			local gTex = tostring(tile.glyphTex:GetTexture() or ""):lower()
			check(gTex:find(exp.icon, 1, true) ~= nil,
				string.format("Stat tile #%d glyph uses %s (got '%s')", i, exp.icon, gTex))
		end

		-- Zero-overlap geometry verification for slots, model, stage, statsPanel & 8 stat tiles
		local function boxOverlaps(a, b)
			return a.l < b.r and a.r > b.l and a.t < b.b and a.b > b.t
		end
		local stageW = 340 - 8
		local stageH = tHooks.modelStage:GetHeight() or 320
		check(stageH >= 262, "modelStage height >= 262px, got " .. tostring(stageH))
		check(tHooks.weaponPanel ~= nil, "UI_Armory exposes dedicated weaponPanel below modelStage")
		local weaponH = tHooks.weaponPanel and tHooks.weaponPanel:GetHeight() or 0
		check(weaponH >= 38 and weaponH <= 50, "weaponPanel compact carved shelf height 38..50px, got " .. tostring(weaponH))
		if tHooks.weaponPanel then
			local wpPt, wpRel, wpRelPt, _, wpOy = tHooks.weaponPanel:GetPoint(1)
			check(wpPt == "TOPLEFT" and wpRel == tHooks.modelStage and wpRelPt == "BOTTOMLEFT" and (wpOy or 0) == 0,
				"weaponPanel anchors cleanly directly below modelStage")
		end

		local stageSlotBoxes = {}
		local weaponSlotBoxes = {}
		for slotID, btn in pairs(tHooks.slotButtons or {}) do
			local pt, rel, relPt, ox, oy = btn:GetPoint(1)
			local bw, bh = btn:GetWidth() or 32, btn:GetHeight() or 32
			local l, t
			if pt == "TOPLEFT" and relPt == "TOPLEFT" then
				l, t = ox, -oy
			elseif pt == "TOPRIGHT" and relPt == "TOPRIGHT" then
				l, t = stageW + ox - bw, -oy
			else
				l, t = ox or 0, -(oy or 0)
			end
			if slotID == 16 or slotID == 17 or slotID == 18 then
				check(btn:GetParent() == tHooks.weaponPanel and rel == tHooks.weaponPanel,
					string.format("Weapon slot %d lives inside weaponPanel (not inside modelStage mirror)", slotID))
				weaponSlotBoxes[slotID] = { id = slotID, l = l, t = t, r = l + bw, b = t + bh }
				local eb = tHooks.enchantBtns and tHooks.enchantBtns[slotID]
				if eb then
					check(eb:GetParent() == tHooks.weaponPanel,
						string.format("Weapon slot %d enchant badge lives inside weaponPanel", slotID))
					local ePt, eRel, eRelPt = eb:GetPoint(1)
					check(ePt == "LEFT" and eRel == btn and eRelPt == "RIGHT",
						string.format("Weapon slot %d enchant badge sits to the RIGHT inside weaponPanel", slotID))
				end
			else
				stageSlotBoxes[slotID] = { id = slotID, l = l, t = t, r = l + bw, b = t + bh }
			end
		end
		for idA, boxA in pairs(stageSlotBoxes) do
			for idB, boxB in pairs(stageSlotBoxes) do
				if idA < idB then
					check(not boxOverlaps(boxA, boxB),
						string.format("Paper-doll slots %d and %d do not overlap", idA, idB))
				end
			end
		end
		for idA, boxA in pairs(weaponSlotBoxes) do
			for idB, boxB in pairs(weaponSlotBoxes) do
				if idA < idB then
					check(not boxOverlaps(boxA, boxB),
						string.format("Weapon shelf slots %d and %d do not overlap", idA, idB))
				end
			end
		end

		-- Model frame clears all 16 side slots and grounds near mirror arch bottom sill
		if tHooks.model then
			local _, _, _, ml, mt = tHooks.model:GetPoint(1)
			local _, _, _, mr, mb = tHooks.model:GetPoint(2)
			local modelTopPad = -(mt or -22)
			local modelBotPad = mb or 6
			check(modelTopPad >= 22, "3D model clears upper arch crest (topPad >= 22px, got " .. tostring(modelTopPad) .. ")")
			check(modelBotPad <= 12, "3D model grounded near mirror bottom sill (botPad <= 12px, got " .. tostring(modelBotPad) .. ")")
			local mBox = { l = ml or 64, t = modelTopPad, r = stageW + (mr or -64), b = stageH - modelBotPad }
			for slotID, sBox in pairs(stageSlotBoxes) do
				check(not boxOverlaps(mBox, sBox),
					string.format("3D model frame does not overlap side slot %d", slotID))
			end
		end

		-- statsPanel sits cleanly below weaponPanel (TOPLEFT -> weaponPanel BOTTOMLEFT, y <= 0)
		local spPt, spRel, spRelPt, _, spOy = tHooks.statsPanel:GetPoint(1)
		check(spPt == "TOPLEFT" and spRel == tHooks.weaponPanel and spRelPt == "BOTTOMLEFT" and (spOy or 0) <= 0,
			"statsPanel anchors cleanly below weaponPanel with zero overlap")

		-- All 8 stat tiles have zero pairwise overlap
		local tileBoxes = {}
		for i = 1, 8 do
			local tile = tHooks.statTiles[i]
			local _, _, _, ox, oy = tile:GetPoint(1)
			local tw, th = tile:GetWidth() or 152, tile:GetHeight() or 44
			tileBoxes[i] = { l = ox or 0, t = -(oy or 0), r = (ox or 0) + tw, b = -(oy or 0) + th }
		end
		for i = 1, 8 do
			for j = i + 1, 8 do
				check(not boxOverlaps(tileBoxes[i], tileBoxes[j]),
					string.format("Stat tiles #%d and #%d do not overlap", i, j))
			end
		end

		-- Hover tooltips on stat tile & equipped slot
		local gt = _G.GameTooltip
		local tileOnEnter = tHooks.statTiles[1] and tHooks.statTiles[1]._scripts and tHooks.statTiles[1]._scripts.OnEnter
		local tileOnLeave = tHooks.statTiles[1] and tHooks.statTiles[1]._scripts and tHooks.statTiles[1]._scripts.OnLeave
		check(type(tileOnEnter) == "function" and type(tileOnLeave) == "function", "Stat tile registers OnEnter/OnLeave tooltip handlers")
		if tileOnEnter and tileOnLeave then
			local okHover = pcall(tileOnEnter, tHooks.statTiles[1])
			check(okHover and gt and gt:IsShown(), "Hovering stat tile shows GameTooltip cleanly")
			tileOnLeave(tHooks.statTiles[1])
			check(not gt:IsShown(), "Leaving stat tile hides GameTooltip cleanly")
		end
		local slotEnter = tHooks.slotButtons[16] and tHooks.slotButtons[16]._scripts and tHooks.slotButtons[16]._scripts.OnEnter
		local slotLeave = tHooks.slotButtons[16] and tHooks.slotButtons[16]._scripts and tHooks.slotButtons[16]._scripts.OnLeave
		if slotEnter and slotLeave then
			local okSlotTip = pcall(slotEnter, tHooks.slotButtons[16])
			check(okSlotTip and gt and gt:IsShown(), "Hovering equipped Main Hand slot shows GameTooltip cleanly")
			slotLeave(tHooks.slotButtons[16])
		end

		-- Firing UNIT_STATS / UNIT_MAXHEALTH updates stats in place with 0 BuildCatalog calls, 0 anchor churn, and 0 idle OnUpdate!
		local evBuildCalls = 0
		local origBuildEv = ArmoryEngine.BuildCatalog
		ArmoryEngine.BuildCatalog = function(...)
			evBuildCalls = evBuildCalls + 1
			return origBuildEv(...)
		end
		local anchorChurnCalls = 0
		local savedTileAnchorFns = {}
		for i = 1, 8 do
			local tile = tHooks.statTiles[i]
			if tile and tile.valFs and tile.lblFs then
				savedTileAnchorFns[i] = {
					vClear = tile.valFs.ClearAllPoints, vSet = tile.valFs.SetPoint,
					lClear = tile.lblFs.ClearAllPoints, lSet = tile.lblFs.SetPoint,
				}
				tile.valFs.ClearAllPoints = function(self, ...) anchorChurnCalls = anchorChurnCalls + 1; return savedTileAnchorFns[i].vClear(self, ...) end
				tile.valFs.SetPoint = function(self, ...) anchorChurnCalls = anchorChurnCalls + 1; return savedTileAnchorFns[i].vSet(self, ...) end
				tile.lblFs.ClearAllPoints = function(self, ...) anchorChurnCalls = anchorChurnCalls + 1; return savedTileAnchorFns[i].lClear(self, ...) end
				tile.lblFs.SetPoint = function(self, ...) anchorChurnCalls = anchorChurnCalls + 1; return savedTileAnchorFns[i].lSet(self, ...) end
			end
		end
		local epochBefore = tHooks.state and tHooks.state.dataEpoch
		nineHealthMax = 412
		nineStats[1] = 29
		local onEv = app.ui.armoryView._scripts and app.ui.armoryView._scripts.OnEvent
		check(type(onEv) == "function", "armoryView registers OnEvent handler for live stat updates")
		if onEv then
			onEv(app.ui.armoryView, "UNIT_MAXHEALTH", "player")
			onEv(app.ui.armoryView, "UNIT_STATS", "player")
		end
		for i, fns in pairs(savedTileAnchorFns) do
			local tile = tHooks.statTiles[i]
			tile.valFs.ClearAllPoints, tile.valFs.SetPoint = fns.vClear, fns.vSet
			tile.lblFs.ClearAllPoints, tile.lblFs.SetPoint = fns.lClear, fns.lSet
		end
		ArmoryEngine.BuildCatalog = origBuildEv
		check(evBuildCalls == 0, "UNIT_MAXHEALTH + UNIT_STATS fire 0 BuildCatalog calls, got " .. tostring(evBuildCalls))
		check(anchorChurnCalls == 0, "UNIT_MAXHEALTH + UNIT_STATS perform 0 stat-tile ClearAllPoints/SetPoint calls, got " .. tostring(anchorChurnCalls))
		check((tHooks.state and tHooks.state.dataEpoch) == epochBefore,
			"UNIT_MAXHEALTH + UNIT_STATS do not bump S.dataEpoch")
		check(tHooks.statTiles[1].valFs:GetText() == "412" and tHooks.statTiles[3].valFs:GetText() == "29",
			string.format("Live stat events updated HP=412 (got %s) and Str=29 (got %s)",
				tostring(tHooks.statTiles[1].valFs:GetText()), tostring(tHooks.statTiles[3].valFs:GetText())))

		-- Zero idle OnUpdate on Armory containers & stat tiles
		local onUpdateOwners = { app.ui.armoryView, tHooks.leftPane, tHooks.modelStage, tHooks.weaponPanel, tHooks.statsPanel }
		for i = 1, 8 do onUpdateOwners[#onUpdateOwners + 1] = tHooks.statTiles[i] end
		local activeOnUpdates = 0
		for _, f in ipairs(onUpdateOwners) do
			if f and f._scripts and f._scripts.OnUpdate ~= nil then
				activeOnUpdates = activeOnUpdates + 1
			end
		end
		check(activeOnUpdates == 0, "Zero idle OnUpdate scripts on Armory view/leftPane/stage/stats/tiles, got " .. tostring(activeOnUpdates))

		-- 16D. Round 2 & 3 Visual Polish & Skin Parity Checks
		-- (a) resetPreviewBtn relocated to header BOTTOMRIGHT (off Row 8 / modelStage) and clears powerReadoutFs
		check(tHooks.resetPreviewBtn ~= nil and tHooks.resetPreviewBtn:GetParent() ~= tHooks.modelStage,
			"resetPreviewBtn is anchored in header (not inside modelStage Row 8)")
		local rpPt, rpRel, rpRelPt, rpOx, rpOy = tHooks.resetPreviewBtn:GetPoint(1)
		check(rpPt == "BOTTOMRIGHT" and rpRelPt == "BOTTOMRIGHT" and (rpOy or 0) >= 0,
			string.format("resetPreviewBtn anchored BOTTOMRIGHT of header (pt=%s relPt=%s oy=%s)",
				tostring(rpPt), tostring(rpRelPt), tostring(rpOy)))
		local _, _, _, prRightX = tHooks.powerReadoutFs:GetPoint(2)
		check(type(prRightX) == "number" and prRightX <= -(tHooks.resetPreviewBtn:GetWidth() or 46),
			"powerReadoutFs right inset clears resetPreviewBtn cleanly, got rightX=" .. tostring(prRightX))

		-- (b) CRITICAL STRIKE 2-line wrap & optical vertical centering against 38x38 emblems
		local critTile, spiTile = tHooks.statTiles[7], tHooks.statTiles[8]
		check(critTile and critTile.lblFs and (critTile.lblFs:GetWidth() or 999) <= 82,
			"CRITICAL STRIKE label constrains width <= 82 for clean 2-line wrap, got " .. tostring(critTile and critTile.lblFs and critTile.lblFs:GetWidth()))
		local _, _, _, _, critValY = critTile.valFs:GetPoint(1)
		local _, _, _, _, spiValY = spiTile.valFs:GetPoint(1)
		check(type(critValY) == "number" and type(spiValY) == "number"
			and critValY >= spiValY and critValY >= -1 and critValY <= 2 and spiValY >= -5 and spiValY <= -2,
			string.format("Stat tile optical centering bounds hold (critY=%s in [-1,2], spiY=%s in [-5,-2])",
				tostring(critValY), tostring(spiValY)))

		-- (c) Rounded obsidian backdrop + Standard Dark / Standard Light (dark hover/press plate) / Goblin theme parity
		check(tHooks.obsidianBg ~= nil, "Left pane exposes concentric rounded obsidianBg handle")
		local prevSkinR2 = Theme.GetSkin and Theme.GetSkin() or "standard"
		local prevModeR2 = (Theme.GetUserMode and Theme.GetUserMode()) or (Theme.GetMode and Theme.GetMode()) or "dark"
		local function checkThemeSwitch(skinKey, modeKey)
			if Theme.SetSkin then Theme.SetSkin(skinKey, true) end
			if skinKey == "standard" and Theme.SetMode then Theme.SetMode(modeKey, true) end
			local okRef = pcall(app.refresh)
			check(okRef, "Armory renders cleanly under skin=" .. skinKey .. " mode=" .. tostring(modeKey))
			check(tHooks.schoolBtn and tHooks.schoolBtn:IsShown() and tHooks.resetPreviewBtn and tHooks.resetPreviewBtn:IsShown(),
				"schoolBtn & resetPreviewBtn remain visible under skin=" .. skinKey .. " mode=" .. tostring(modeKey))
			if skinKey == "standard" and modeKey == "light" then
				for _, btnInfo in ipairs({ { name = "schoolBtn", btn = tHooks.schoolBtn }, { name = "resetPreviewBtn", btn = tHooks.resetPreviewBtn } }) do
					local plate = btnInfo.btn and (btnInfo.btn._mmPlate or btnInfo.btn._plate or btnInfo.btn._bg)
					if type(plate) == "table" and type(plate._hoverFill) == "table" and type(plate._pressedFill) == "table" then
						check(plate._hoverFill[1] <= 0.30 and plate._hoverFill[2] <= 0.32 and plate._hoverFill[3] <= 0.38,
							btnInfo.name .. " Light-mode _hoverFill stays dark behind white text")
						check(plate._pressedFill[1] <= 0.20 and plate._pressedFill[2] <= 0.22 and plate._pressedFill[3] <= 0.28,
							btnInfo.name .. " Light-mode _pressedFill stays dark behind white text")
					else
						check(false, btnInfo.name .. " missing Light-mode dark _hoverFill/_pressedFill on plate")
					end
				end
			end
		end
		checkThemeSwitch("standard", "light")
		checkThemeSwitch("goblin", "dark")
		checkThemeSwitch("standard", "dark")
		if Theme.SetSkin then Theme.SetSkin(prevSkinR2, true) end
		if prevSkinR2 == "standard" and Theme.SetMode then Theme.SetMode(prevModeR2, true) end

		-- 16E. Round 4 All-Fields 10-Point UI Polish Assertions
		do
			local function isShownObj(obj)
				if not obj then return false end
				if type(obj.IsShown) == "function" then return obj:IsShown() and true or false end
				if type(obj.pieces) == "table" and obj.pieces[1] and type(obj.pieces[1].IsShown) == "function" then
					return obj.pieces[1]:IsShown() and true or false
				end
				return false
			end

			app.panel:Show()
			app.setTab("armory")
			local tbl = tHooks.table
			local prevSbW = tbl and tbl.scrollBox and tbl.scrollBox:GetWidth()
			if tbl and tbl.scrollBox and tbl.scrollBox.SetWidth then tbl.scrollBox:SetWidth(760) end
			app.armoryProvider.Layout(1180, 660)
			app.refresh()

			-- Point 1 & 2: Full Item column width (zero premature truncation) + reqLv/slotLabel text widths + all 9 Goblin headers without ".."
			check(type(tbl) == "table" and type(tbl.columns) == "table", "Armory table exposes columns")
			local function mapColsByKey(list)
				local m = {}
				for _, c in ipairs(list or {}) do m[c.key] = c end
				return m
			end
			local function cellTextBoxWidth(colKey, colW)
				local frames = tbl.scrollBox and ((tbl.scrollBox.GetFrames and tbl.scrollBox:GetFrames()) or tbl.scrollBox._frames)
				local f1 = frames and frames[1]
				local cell = f1 and f1.cellGroup and f1.cellGroup.cellsByKey and f1.cellGroup.cellsByKey[colKey]
				local fs = cell and cell.fs
				if fs and fs.GetPoint then
					local leftPad, rightPad = 0, 0
					for pi = 1, (fs.GetNumPoints and fs:GetNumPoints() or 2) do
						local pt, _, _, ox = fs:GetPoint(pi)
						if pt == "LEFT" then leftPad = tonumber(ox) or 0
						elseif pt == "RIGHT" then rightPad = -(tonumber(ox) or 0) end
					end
					return (colW or 0) - leftPad - rightPad
				end
				return colW or 0
			end
			local colByKey = mapColsByKey(tbl.columns)
			local totalTblW = 0
			for _, col in ipairs(tbl.columns or {}) do totalTblW = totalTblW + (col.width or 0) end
			check(colByKey.name and (colByKey.name.width or 0) >= 185 and (colByKey.name.width or 0) <= math.ceil(totalTblW * 0.45),
				string.format("Wide mode Item column stays balanced (width=%s <= 45%% of %s)",
					tostring(colByKey.name and colByKey.name.width), tostring(totalTblW)))
			check(colByKey.costCopper and (colByKey.costCopper.width or 0) >= 104,
				"748px pane Min Cost column receives >= 104px, got " .. tostring(colByKey.costCopper and colByKey.costCopper.width))
			check(colByKey.reqLv and (colByKey.reqLv.width or 0) >= 32 and cellTextBoxWidth("reqLv", colByKey.reqLv.width) >= 29,
				string.format("Standard reqLv width >= 32 (got %s) and textBox >= 29px (got %s)",
					tostring(colByKey.reqLv and colByKey.reqLv.width),
					tostring(colByKey.reqLv and cellTextBoxWidth("reqLv", colByKey.reqLv.width))))
			check(colByKey.slotLabel and (colByKey.slotLabel.width or 0) >= 46 and cellTextBoxWidth("slotLabel", colByKey.slotLabel.width) >= 42,
				string.format("Standard slotLabel width >= 46 (got %s) and textBox >= 42px (got %s)",
					tostring(colByKey.slotLabel and colByKey.slotLabel.width),
					tostring(colByKey.slotLabel and cellTextBoxWidth("slotLabel", colByKey.slotLabel.width))))
			check(colByKey.basePower and (colByKey.basePower.width or 0) >= 54
				and colByKey.schoolPower and (colByKey.schoolPower.width or 0) >= 64
				and colByKey.totalPower and (colByKey.totalPower.width or 0) >= 56
				and colByKey.delta and (colByKey.delta.width or 0) >= 44,
				string.format("Power/Delta columns meet Round 4 widths (base=%s sch=%s tot=%s delta=%s)",
					tostring(colByKey.basePower and colByKey.basePower.width),
					tostring(colByKey.schoolPower and colByKey.schoolPower.width),
					tostring(colByKey.totalPower and colByKey.totalPower.width),
					tostring(colByKey.delta and colByKey.delta.width)))

			-- Verify Goblin skin cell widths + ALL 9 uppercase headers have zero ".." truncation
			local prevSkinR4 = Theme.GetSkin and Theme.GetSkin() or "standard"
			local prevModeR4 = (Theme.GetUserMode and Theme.GetUserMode()) or (Theme.GetMode and Theme.GetMode()) or "dark"
			if Theme.SetSkin then Theme.SetSkin("goblin", true) end
			if tbl and tbl.scrollBox and tbl.scrollBox.SetWidth then tbl.scrollBox:SetWidth(720) end
			app.armoryProvider.Layout(1140, 660)
			app.refresh()
			local goblinCols = mapColsByKey(tbl.columns)
			check(goblinCols.reqLv and (goblinCols.reqLv.width or 0) >= 32 and cellTextBoxWidth("reqLv", goblinCols.reqLv.width) >= 29,
				string.format("Goblin reqLv width >= 32 (got %s) and textBox >= 29px (got %s)",
					tostring(goblinCols.reqLv and goblinCols.reqLv.width),
					tostring(goblinCols.reqLv and cellTextBoxWidth("reqLv", goblinCols.reqLv.width))))
			check(goblinCols.slotLabel and (goblinCols.slotLabel.width or 0) >= 46 and cellTextBoxWidth("slotLabel", goblinCols.slotLabel.width) >= 42,
				string.format("Goblin slotLabel width >= 46 (got %s) and textBox >= 42px (got %s)",
					tostring(goblinCols.slotLabel and goblinCols.slotLabel.width),
					tostring(goblinCols.slotLabel and cellTextBoxWidth("slotLabel", goblinCols.slotLabel.width))))
			local goblinHeaderExpect = {
				name = "ITEM",
				slotLabel = "SLOT",
				reqLv = "LV",
				basePower = "BASE",
				schoolPower = "SHADOW",
				totalPower = "TOTAL",
				delta = "+/-",
				costCopper = "MIN COST",
				costPerPower = "G / PWR",
			}
			for key, expectedPrefix in pairs(goblinHeaderExpect) do
				local hbtn = tbl.headerBtnsByKey and tbl.headerBtnsByKey[key]
				local htxt = hbtn and hbtn.fs and hbtn.fs.GetText and tostring(hbtn.fs:GetText() or "") or ""
				local cleanH = htxt:gsub("|T[^|]+|t", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("%s+$", "")
				check(cleanH:find("..", 1, true) == nil and cleanH:upper():find(expectedPrefix, 1, true) ~= nil,
					string.format("Goblin header '%s' is not truncated (expected '%s', got '%s')", key, expectedPrefix, cleanH))
			end
			if Theme.SetSkin then Theme.SetSkin(prevSkinR4, true) end
			if prevSkinR4 == "standard" and Theme.SetMode then Theme.SetMode(prevModeR4, true) end
			if tbl and tbl.scrollBox and tbl.scrollBox.SetWidth then tbl.scrollBox:SetWidth(976) end
			app.armoryProvider.Layout(1332, 660)
			app.refresh()
			do
				local wideCols = mapColsByKey(tbl.columns)
				local wideTotal = 0
				for _, col in ipairs(tbl.columns or {}) do wideTotal = wideTotal + (col.width or 0) end
				check(wideCols.costCopper and (wideCols.costCopper.width or 0) >= 104,
					"1000px pane Min Cost column receives >= 104px, got " .. tostring(wideCols.costCopper and wideCols.costCopper.width))
				check(wideCols.name and (wideCols.name.width or 0) <= math.ceil(wideTotal * 0.45),
					string.format("1000px pane Item column stays <= 45%% of total width (%s vs %s)",
						tostring(wideCols.name and wideCols.name.width), tostring(wideTotal)))
			end
			if tbl and tbl.scrollBox and tbl.scrollBox.SetWidth then tbl.scrollBox:SetWidth(760) end
			app.armoryProvider.Layout(1180, 660)
			app.refresh()

			-- Point 3: Zero bottom-row clipping past scrollBox bottom (exact multiple of rowHeight + SetClipsChildren)
			local sb = tbl.scrollBox
			local inset = tbl.inset
			check(sb ~= nil and inset ~= nil, "Armory table exposes scrollBox and inset")
			if sb and inset then
				if inset.SetHeight then inset:SetHeight(545) end -- intentionally non-multiple of 22 (545 -> 24*22 = 528)
				app.armoryProvider.Layout(1180, 660)
				local rowH = tbl.rowHeight or 22
				local topPad = sb._armorySnapTopPad or 0
				local botPad = sb._armorySnapBottomPad or 0
				local visRows = sb._armoryVisibleRows or 0
				local snappedH = 545 - topPad - botPad
				check(visRows == math.floor((545 - topPad - 6) / rowH) and snappedH == visRows * rowH and (snappedH % rowH) == 0,
					string.format("scrollBox snaps to exact multiple of rowHeight=%d (visRows=%d snappedH=%d topPad=%d botPad=%d)",
						rowH, visRows, snappedH, topPad, botPad))
				if sb.DoesClipChildren then
					check(sb:DoesClipChildren() == true, "scrollBox enables SetClipsChildren(true)")
				end
				local p1, _, rp1, _, py1 = sb:GetPoint(1)
				local p2, _, rp2, _, py2 = sb:GetPoint(2)
				check(p1 == "TOPLEFT" and rp1 == "TOPLEFT" and py1 == -topPad
					and p2 == "BOTTOMRIGHT" and rp2 == "BOTTOMRIGHT" and py2 == botPad,
					"scrollBox TOPLEFT/BOTTOMRIGHT points match snapped pads cleanly")
			end

			-- Point 4: Row 2 controls (22px height, Min/Max placeholders, My Lvl/All Lv active styling, Upgrades label, 92x22 wearScopeBtn)
			local row2Controls = {
				{ name = "minLvBox",     f = tHooks.minLvBox,     w = 32, h = 22 },
				{ name = "maxLvBox",     f = tHooks.maxLvBox,     w = 32, h = 22 },
				{ name = "myLvlBtn",     f = tHooks.myLvlBtn,     w = 48, h = 22 },
				{ name = "allLvlBtn",    f = tHooks.allLvlBtn,    w = 44, h = 22 },
				{ name = "sourceBtn",    f = tHooks.sourceBtn,    w = nil, h = 22 },
				{ name = "wearScopeBtn", f = tHooks.wearScopeBtn, w = 92, h = 22 },
			}
			for _, ctrl in ipairs(row2Controls) do
				check(ctrl.f ~= nil, "Row 2 control '" .. ctrl.name .. "' exists")
				if ctrl.f then
					check(ctrl.f:GetHeight() == ctrl.h,
						string.format("Row 2 %s height == %d, got %s", ctrl.name, ctrl.h, tostring(ctrl.f:GetHeight())))
					if ctrl.w then
						check(ctrl.f:GetWidth() == ctrl.w,
							string.format("Row 2 %s width == %d, got %s", ctrl.name, ctrl.w, tostring(ctrl.f:GetWidth())))
					end
				end
			end
			check(tHooks.upgradesLbl and tHooks.upgradesLbl:GetText() == "Upgrades",
				"Row 2 upgradesLbl displays full word 'Upgrades', got '" .. tostring(tHooks.upgradesLbl and tHooks.upgradesLbl:GetText()) .. "'")

			-- Min/Max placeholders auto-hide on text or focus without altering GetText()
			for _, pInfo in ipairs({ { box = tHooks.minLvBox, text = "Min" }, { box = tHooks.maxLvBox, text = "Max" } }) do
				local eb = pInfo.box
				check(eb and eb.placeholderFs and eb.placeholderFs:GetText() == pInfo.text,
					pInfo.text .. " EditBox exposes placeholderFs='" .. pInfo.text .. "'")
				if eb and eb.placeholderFs then
					eb:SetText("")
					if eb._scripts and eb._scripts.OnEditFocusLost then eb._scripts.OnEditFocusLost(eb) end
					check(eb:GetText() == "" and eb.placeholderFs:IsShown() == true,
						pInfo.text .. " placeholder shows when empty & unfocused without altering GetText()")
					if eb._scripts and eb._scripts.OnEditFocusGained then eb._scripts.OnEditFocusGained(eb) end
					check(eb:GetText() == "" and eb.placeholderFs:IsShown() == false,
						pInfo.text .. " placeholder hides on focus while GetText() remains empty")
					if eb._scripts and eb._scripts.OnEditFocusLost then eb._scripts.OnEditFocusLost(eb) end
					check(eb.placeholderFs:IsShown() == true, pInfo.text .. " placeholder restores on focus lost when empty")
					eb:SetText("17")
					check(eb:GetText() == "17" and eb.placeholderFs:IsShown() == false,
						pInfo.text .. " placeholder hides when value '17' is entered")
					eb:SetText("")
					check(eb:GetText() == "" and eb.placeholderFs:IsShown() == true,
						pInfo.text .. " placeholder reappears when cleared back to empty")
				end
			end

			-- My Lvl / All Lv active-preset styling
			if tHooks.myLvlBtn and tHooks.allLvlBtn then
				tHooks.allLvlBtn:Click("LeftButton")
				check(tHooks.allLvlBtn._isActivePreset == true and tHooks.myLvlBtn._isActivePreset == false,
					"All Lv click activates allLvlBtn preset styling and deactivates myLvlBtn")
				tHooks.myLvlBtn:Click("LeftButton")
				check(tHooks.myLvlBtn._isActivePreset == true and tHooks.allLvlBtn._isActivePreset == false,
					"My Lvl click activates myLvlBtn preset styling and deactivates allLvlBtn")
				tHooks.allLvlBtn:Click("LeftButton")
			end

			-- Point 5: Row 1 vertical separator (1x16) visible in wide mode, hidden in compact <980px mode
			check(tHooks.row1NavSep ~= nil, "Row 1 exposes vertical separator row1NavSep")
			if tHooks.row1NavSep then
				check(tHooks.row1NavSep:GetWidth() == 1 and tHooks.row1NavSep:GetHeight() == 16,
					string.format("row1NavSep is 1x16, got %sx%s", tostring(tHooks.row1NavSep:GetWidth()), tostring(tHooks.row1NavSep:GetHeight())))
				app.armoryProvider.Layout(1180, 660)
				check(tHooks.row1NavSep:IsShown() == true, "row1NavSep is visible in wide layout (>=980px)")
				app.armoryProvider.Layout(860, 660)
				check(tHooks.row1NavSep:IsShown() == false, "row1NavSep hides cleanly in compact layout (<980px)")
				app.armoryProvider.Layout(1180, 660)
			end

			-- Point 6: Slot power badge scrim ("+N") + 12 circular enchant_socket rings
			-- Equip Shadoweave Mask (10025, +24 Shadow) in slot 1 to assert live "+24" power scrim
			local prevSlot1 = nineGear[1]
			nineGear[1] = { id = 10025, q = 2, icon = "Interface\\Icons\\INV_Helmet_27", link = "|cff1eff00|Hitem:10025:0:0:0:0:0:0:0:60|h[Shadoweave Mask]|h|r" }
			if app.armoryProvider and app.armoryProvider.OnEquipmentChanged then app.armoryProvider.OnEquipmentChanged() end
			app.refresh()
			local headBtn = tHooks.slotButtons and tHooks.slotButtons[1]
			local emptyNeckBtn = tHooks.slotButtons and tHooks.slotButtons[2]
			check(headBtn and headBtn.pwrBadge and headBtn.pwrBg and headBtn.pwrFs,
				"Equipped Head slot exposes pwrBadge scrim, pwrBg, and pwrFs")
			check(headBtn and headBtn.pwrBadge:IsShown() == true and headBtn.pwrFs:GetText() == "+24",
				"Equipped Head slot power scrim shows '+24', got '" .. tostring(headBtn and headBtn.pwrFs and headBtn.pwrFs:GetText()) .. "'")
			check(emptyNeckBtn and emptyNeckBtn.pwrBadge and emptyNeckBtn.pwrBadge:IsShown() == false,
				"Empty Neck slot hides pwrBadge scrim cleanly")
			nineGear[1] = prevSlot1
			if app.armoryProvider and app.armoryProvider.OnEquipmentChanged then app.armoryProvider.OnEquipmentChanged() end
			app.refresh()

			local ringCount = 0
			for slotID, eb in pairs(tHooks.enchantBtns or {}) do
				ringCount = ringCount + 1
				check(eb:GetWidth() == 16 and eb:GetHeight() == 16,
					"enchantBtn slot " .. tostring(slotID) .. " is 16x16, got " .. tostring(eb:GetWidth()) .. "x" .. tostring(eb:GetHeight()))
				local rTex = tostring((eb.ring and eb.ring.GetTexture and eb.ring:GetTexture()) or ""):lower()
				check(rTex:find("enchant_socket", 1, true) ~= nil,
					"enchantBtn slot " .. tostring(slotID) .. " ring uses enchant_socket texture, got '" .. rTex .. "'")
			end
			check(ringCount == 12, "All 12 enchantBtns verified with enchant_socket circular rings, got " .. tostring(ringCount))

			-- Point 7: combatStatsBtn pill + two-tone pure-ASCII metrics + ArmoryEngine.BuildCombatSummaryLines + preview-aware resetPreviewBtn
			check(tHooks.combatStatsBtn ~= nil and tHooks.combatStatsFs ~= nil, "Left pane exposes combatStatsBtn pill and combatStatsFs")
			if tHooks.combatStatsBtn and tHooks.combatStatsFs then
				check(tHooks.combatStatsBtn:GetHeight() >= 20 and tHooks.combatStatsBtn:GetHeight() <= 28,
					"combatStatsBtn pill height in [20,28], got " .. tostring(tHooks.combatStatsBtn:GetHeight()))
				local cTxt = tostring(tHooks.combatStatsFs:GetText() or "")
				check(cTxt:find("|c", 1, true) ~= nil and cTxt:find("SP", 1, true) ~= nil and cTxt:find("Armor", 1, true) ~= nil,
					"combatStatsFs renders two-tone metrics containing SP and Armor, got '" .. cTxt .. "'")
				check(cTxt:find("[\128-\255]") == nil, "combatStatsFs uses pure ASCII (zero broken glyphs)")
				-- Hover plate on combatStatsBtn
				local cbEnter = tHooks.combatStatsBtn._scripts and tHooks.combatStatsBtn._scripts.OnEnter
				local cbLeave = tHooks.combatStatsBtn._scripts and tHooks.combatStatsBtn._scripts.OnLeave
				check(type(cbEnter) == "function" and type(cbLeave) == "function" and tHooks.combatStatsBtn.hoverPlate ~= nil,
					"combatStatsBtn exposes hoverPlate and OnEnter/OnLeave handlers")
				if cbEnter and cbLeave then
					check(isShownObj(tHooks.combatStatsBtn.hoverPlate) == false, "combatStatsBtn hoverPlate starts hidden")
					cbEnter(tHooks.combatStatsBtn)
					check(isShownObj(tHooks.combatStatsBtn.hoverPlate) == true, "combatStatsBtn OnEnter shows hoverPlate")
					cbLeave(tHooks.combatStatsBtn)
					check(isShownObj(tHooks.combatStatsBtn.hoverPlate) == false, "combatStatsBtn OnLeave hides hoverPlate")
				end
				check((tHooks.combatStatsBtn._scripts and tHooks.combatStatsBtn._scripts.OnUpdate) == nil,
					"Zero idle OnUpdate on combatStatsBtn")
			end

			check(type(ArmoryEngine.BuildCombatSummaryLines) == "function", "ArmoryEngine.BuildCombatSummaryLines is exported")
			if type(ArmoryEngine.BuildCombatSummaryLines) == "function" then
				local cLines = ArmoryEngine.BuildCombatSummaryLines(nsStats, "shadow", "WARLOCK")
				check(type(cLines) == "table" and #cLines >= 3, "BuildCombatSummaryLines returns structured tooltip lines for Warlock")
			end

			-- Preview-aware resetPreviewBtn styling
			if tHooks.resetPreviewBtn then
				ns.ArmoryUI.ResetPreview()
				check(tHooks.resetPreviewBtn._isPreviewActive == false,
					"resetPreviewBtn is calm/inactive when no item is previewed")
				tHooks.state.previewLink = "|cff0070dd|Hitem:10504::::::::60:::::|h[Green Lens]|h|r"
				app.refresh()
				check(tHooks.resetPreviewBtn._isPreviewActive == true,
					"resetPreviewBtn switches to active accent styling while previewing an item")
				ns.ArmoryUI.ResetPreview()
				check(tHooks.resetPreviewBtn._isPreviewActive == false,
					"resetPreviewBtn returns to calm idle styling after ResetPreview()")
			end

			-- Point 8: Stat tile hoverPlate OnEnter/OnLeave on all 8 statTiles + zero layout churn / BuildCatalog
			for i = 1, 8 do
				local tile = tHooks.statTiles[i]
				local tEnter = tile and tile._scripts and tile._scripts.OnEnter
				local tLeave = tile and tile._scripts and tile._scripts.OnLeave
				check(tile and tile.hoverPlate ~= nil and type(tEnter) == "function" and type(tLeave) == "function",
					"Stat tile #" .. i .. " exposes hoverPlate + OnEnter/OnLeave")
				if tile and tile.hoverPlate and tEnter and tLeave then
					check(isShownObj(tile.hoverPlate) == false, "Stat tile #" .. i .. " hoverPlate starts hidden")
					tEnter(tile)
					check(isShownObj(tile.hoverPlate) == true, "Stat tile #" .. i .. " OnEnter shows hoverPlate")
					tLeave(tile)
					check(isShownObj(tile.hoverPlate) == false, "Stat tile #" .. i .. " OnLeave hides hoverPlate")
				end
			end

			-- 16F. Round 4b Equipped Enchant Comparison (Moo Mongoose +15 Agi, Green-Line Tooltip Fallback, Incl. Enchants Toggle)
			do
				-- (i) Moo Mongoose (enchantID=2564, +15 Agility) on a 0-base 2H staff vs 10 Agi candidate
				local prevInvLink = _G.GetInventoryItemLink
				local prevInvTex = _G.GetInventoryItemTexture
				local prevInvQual = _G.GetInventoryItemQuality
				local prevScanTip = _G.MerchantMasterArmoryScanTooltip
				local prevTipLines = {}
				for li = 1, 6 do
					prevTipLines[li] = _G["MerchantMasterArmoryScanTooltipTextLeft" .. tostring(li)]
				end

				-- Synthetic 0-base 2H staff link carrying enchantID=2564 (+15 Agility)
				local mongooseLink = "|cff0070dd|Hitem:999901:2564:0:0:0:0:0:0:60|h[Plain Practice Staff]|h|r"
				local customEnchLink = "|cff1eff00|Hitem:10025:88888:0:0:0:0:0:0:60|h[Shadoweave Mask]|h|r"
				local prevGetInfo = _G.GetItemInfo
				local prevCItemInfo = _G.C_Item and _G.C_Item.GetItemInfo
				local function enchTestGetItemInfo(arg)
					local id = tonumber(arg) or tonumber(tostring(arg or ""):match("item:(%d+)"))
					if id == 999901 then
						return "Plain Practice Staff", mongooseLink, 3, 40, 35, "Weapon", "Staves", 1, "INVTYPE_2HWEAPON", 135150, 1000, 2, 10, 0
					end
					if prevGetInfo then return prevGetInfo(arg) end
				end
				_G.GetItemInfo = enchTestGetItemInfo
				if _G.C_Item then _G.C_Item.GetItemInfo = enchTestGetItemInfo end

				_G.GetInventoryItemLink = function(u, slot)
					if u == "player" and slot == 16 then return mongooseLink end
					return nil
				end
				_G.GetInventoryItemTexture = function(u, slot)
					if u == "player" and slot == 16 then return 135150 end
					return nil
				end
				_G.GetInventoryItemQuality = function(u, slot)
					if u == "player" and slot == 16 then return 3 end
					return nil
				end

				local eqMelee = ArmoryEngine.ReadEquippedGear("melee")
				local eqRanged = ArmoryEngine.ReadEquippedGear("ranged")
				local s16M = eqMelee and eqMelee.slots and eqMelee.slots[16]
				local s16R = eqRanged and eqRanged.slots and eqRanged.slots[16]
				check(s16M and s16M.enchantID == 2564 and s16M.enchantPower == 15
					and s16M.totalPower == 0 and s16M.totalPowerWithEnchant == 15
					and eqMelee.totalEnchantPower == 15 and eqMelee.totalPowerWithEnchants == 15,
					string.format("Moo Mongoose (2564) Melee: enchantPower=%s total=%s withEnch=%s",
						tostring(s16M and s16M.enchantPower), tostring(s16M and s16M.totalPower),
						tostring(s16M and s16M.totalPowerWithEnchant)))
				check(s16R and s16R.enchantID == 2564 and s16R.enchantPower == 30
					and s16R.totalPower == 0 and s16R.totalPowerWithEnchant == 30
					and eqRanged.totalEnchantPower == 30 and eqRanged.totalPowerWithEnchants == 30,
					string.format("Moo Mongoose (2564) Ranged: enchantPower=%s total=%s withEnch=%s",
						tostring(s16R and s16R.enchantPower), tostring(s16R and s16R.totalPower),
						tostring(s16R and s16R.totalPowerWithEnchant)))

				-- Candidate: 2H weapon with 10 Agi (10 Melee / 20 Ranged)
				local dMeleeOn = ArmoryEngine.ComputeUpgradeDelta({ equipLoc = "INVTYPE_2HWEAPON", stats = { agi = 10 }, itemID = 999902 }, eqMelee, "melee", { includeEnchants = true })
				local dMeleeOff = ArmoryEngine.ComputeUpgradeDelta({ equipLoc = "INVTYPE_2HWEAPON", stats = { agi = 10 }, itemID = 999902 }, eqMelee, "melee", { includeEnchants = false })
				local dRangedOn = ArmoryEngine.ComputeUpgradeDelta({ equipLoc = "INVTYPE_2HWEAPON", stats = { agi = 10 }, itemID = 999902 }, eqRanged, "ranged", { includeEnchants = true })
				local dRangedOff = ArmoryEngine.ComputeUpgradeDelta({ equipLoc = "INVTYPE_2HWEAPON", stats = { agi = 10 }, itemID = 999902 }, eqRanged, "ranged", { includeEnchants = false })
				check(dMeleeOn and dMeleeOn.delta == -5 and dMeleeOn.replacedEnchantPower == 15 and dMeleeOn.replacedBasePower == 0,
					"Moo Mongoose Melee includeEnchants=true vs 10 Agi -> delta=-5, got " .. tostring(dMeleeOn and dMeleeOn.delta))
				check(dMeleeOff and dMeleeOff.delta == 10 and dMeleeOff.enchantLoss == true and dMeleeOff.replacedEnchantPower == 15,
					"Moo Mongoose Melee includeEnchants=false vs 10 Agi -> delta=+10*, got " .. tostring(dMeleeOff and dMeleeOff.delta) .. " loss=" .. tostring(dMeleeOff and dMeleeOff.enchantLoss))
				check(dRangedOn and dRangedOn.delta == -10 and dRangedOn.replacedEnchantPower == 30,
					"Moo Mongoose Ranged includeEnchants=true vs 10 Agi -> delta=-10, got " .. tostring(dRangedOn and dRangedOn.delta))
				check(dRangedOff and dRangedOff.delta == 20 and dRangedOff.enchantLoss == true and dRangedOff.replacedEnchantPower == 30,
					"Moo Mongoose Ranged includeEnchants=false vs 10 Agi -> delta=+20*, got " .. tostring(dRangedOff and dRangedOff.delta) .. " loss=" .. tostring(dRangedOff and dRangedOff.enchantLoss))

				-- (ii) Tier (c) live green-line tooltip scan fallback for unknown custom Forever enchantID=88888
				local mockLines = {
					{ text = "Shadoweave Mask", r = 0.12, g = 1.0, b = 0.0 },
					{ text = "+28 Shadow Power", r = 0.0, g = 1.0, b = 0.0 },
					{ text = "Equip: Increases damage done by Shadow spells by up to 24.", r = 0.0, g = 1.0, b = 0.0 },
				}
				_G.MerchantMasterArmoryScanTooltip = {
					GetName = function() return "MerchantMasterArmoryScanTooltip" end,
					SetOwner = function() end,
					ClearLines = function() end,
					SetInventoryItem = function(_, unit, slot) return unit == "player" and slot == 1 end,
					NumLines = function() return #mockLines end,
				}
				for li, ldef in ipairs(mockLines) do
					_G["MerchantMasterArmoryScanTooltipTextLeft" .. tostring(li)] = {
						GetText = function() return ldef.text end,
						GetTextColor = function() return ldef.r, ldef.g, ldef.b, 1.0 end,
					}
				end
				_G.GetInventoryItemLink = function(u, slot)
					if u == "player" and slot == 1 then return customEnchLink end
					return nil
				end
				_G.GetInventoryItemTexture = function(u, slot)
					if u == "player" and slot == 1 then return 134400 end
					return nil
				end
				local eqCustom = ArmoryEngine.ReadEquippedGear("shadow")
				local s1Custom = eqCustom and eqCustom.slots and eqCustom.slots[1]
				check(s1Custom and s1Custom.totalPower == 24 and s1Custom.enchantPower == 28 and s1Custom.totalPowerWithEnchant == 52,
					string.format("Live green-line tooltip fallback scores custom +28 Shadow Power excluding Equip: (base=%s ench=%s total=%s)",
						tostring(s1Custom and s1Custom.totalPower), tostring(s1Custom and s1Custom.enchantPower),
						tostring(s1Custom and s1Custom.totalPowerWithEnchant)))

				-- Restore tooltip & inventory globals before UI toggle check
				_G.MerchantMasterArmoryScanTooltip = prevScanTip
				for li = 1, 6 do
					_G["MerchantMasterArmoryScanTooltipTextLeft" .. tostring(li)] = prevTipLines[li]
				end
				_G.GetItemInfo = prevGetInfo
				if _G.C_Item then _G.C_Item.GetItemInfo = prevCItemInfo end
				_G.GetInventoryItemLink = prevInvLink
				_G.GetInventoryItemTexture = prevInvTex
				_G.GetInventoryItemQuality = prevInvQual

				-- (iii) Live UI includeEnchantsCheck toggle: 0 BuildCatalog calls, persists db.armoryIncludeEnchants, updates deltas in place
				local cb = tHooks.includeEnchantsCheck
				check(cb ~= nil and cb:GetChecked() == true and tHooks.state.includeEnchants == true,
					"includeEnchantsCheck defaults ON (true)")
				if cb then
					local prevHeadGear = nineGear[1]
					-- Equip Shadoweave Mask (10025, +24 Shadow) with +20 Shadow enchant (2504 = +30 SP -> +30 Shadow)
					nineGear[1] = { id = 10025, q = 2, icon = "Interface\\Icons\\INV_Helmet_27", link = "|cff1eff00|Hitem:10025:2504:0:0:0:0:0:0:60|h[Shadoweave Mask]|h|r" }
					if app.armoryProvider and app.armoryProvider.OnEquipmentChanged then app.armoryProvider.OnEquipmentChanged() end
					app.refresh()

					local function findDeltaFor(itemID)
						local cat = tHooks.state.catalogResult
						for _, r in ipairs((cat and cat.rows) or {}) do
							if r.itemID == itemID and (r.suffixID or 0) == 0 then return r.delta, r.enchantLoss end
						end
						return nil, nil
					end
					local dOn, _ = findDeltaFor(10025)

					local toggleBuildCalls = 0
					local origBuildToggle = ArmoryEngine.BuildCatalog
					ArmoryEngine.BuildCatalog = function(...)
						toggleBuildCalls = toggleBuildCalls + 1
						return origBuildToggle(...)
					end

					cb:SetChecked(false)
					cb:Click("LeftButton")
					local dOff, lossOff = findDeltaFor(10025)
					check(toggleBuildCalls == 0,
						"Toggling includeEnchantsCheck OFF fires 0 BuildCatalog calls, got " .. tostring(toggleBuildCalls))
					check(tHooks.state.includeEnchants == false and testDB.armoryIncludeEnchants == false,
						"Toggling includeEnchantsCheck OFF persists db.armoryIncludeEnchants == false")
					check(type(dOn) == "number" and type(dOff) == "number" and dOn < dOff and dOff == 0 and lossOff == true,
						string.format("Toggling includeEnchants recomputes row delta in place (ON=%s OFF=%s loss=%s)",
							tostring(dOn), tostring(dOff), tostring(lossOff)))

					cb:SetChecked(true)
					cb:Click("LeftButton")
					local dBack, _ = findDeltaFor(10025)
					ArmoryEngine.BuildCatalog = origBuildToggle
					check(toggleBuildCalls == 0 and tHooks.state.includeEnchants == true and testDB.armoryIncludeEnchants == true and dBack == dOn,
						string.format("Toggling includeEnchantsCheck back ON fires 0 BuildCatalog calls & restores delta=%s (got %s)",
							tostring(dOn), tostring(dBack)))

					nineGear[1] = prevHeadGear
					if app.armoryProvider and app.armoryProvider.OnEquipmentChanged then app.armoryProvider.OnEquipmentChanged() end
					app.refresh()
				end
			end

			-- 16G. Concept J Wardrobe Handles, Layering, Palette Harmony, Keyhole Divider Seam & Multi-Skin/Tight/Compact Parity
			do
				local function readObjColor(obj)
					if type(obj) ~= "table" then return nil end
					if type(obj._vertexColor) == "table" then return obj._vertexColor end
					if type(obj._colorTexture) == "table" then return obj._colorTexture end
					if type(obj.pieces) == "table" and obj.pieces[1] and type(obj.pieces[1]._vertexColor) == "table" then
						return obj.pieces[1]._vertexColor
					end
					return nil
				end
				local function isWarmGold(col)
					return type(col) == "table"
						and (col[1] or 0) >= 0.55 and (col[2] or 0) >= 0.40 and (col[3] or 1) <= 0.42
						and (col[1] or 0) > (col[2] or 0) and (col[2] or 0) > (col[3] or 0)
				end
				local function isWarmWalnut(col, maxR)
					return type(col) == "table"
						and (col[1] or 0) <= (maxR or 0.24) and (col[2] or 0) <= (maxR or 0.24) and (col[3] or 0) <= (maxR or 0.24)
						and (col[1] or 0) > (col[2] or 0) and (col[2] or 0) > (col[3] or 0)
				end

				app.panel:Show()
				app.setTab("armory")
				app.armoryProvider.Layout(1180, 660)
				app.refresh()

				-- (a) Wardrobe BLP2 textures, draw layers/sublevels, anchors & zero idle OnUpdate
				check(tHooks.wardrobeBg ~= nil and tHooks.wardrobeFrame ~= nil and tHooks.wardrobeDivider ~= nil,
					"UI_Armory exposes wardrobeBg, wardrobeFrame, and wardrobeDivider handles")
				check(tHooks.wardrobeFrameOverlay ~= nil, "UI_Armory exposes wardrobeFrameOverlay container")
				if tHooks.wardrobeBg then
					local bgTex = tostring(tHooks.wardrobeBg:GetTexture() or ""):lower()
					local bgLayer, bgSub = tHooks.wardrobeBg:GetDrawLayer()
					local bp1, br1, brp1, bx1, by1 = tHooks.wardrobeBg:GetPoint(1)
					local bp2, br2, brp2, bx2, by2 = tHooks.wardrobeBg:GetPoint(2)
					check(bgTex:find("wardrobe_bg", 1, true) ~= nil,
						"wardrobeBg uses Assets/armory/wardrobe_bg texture, got '" .. bgTex .. "'")
					check(bgLayer == "BACKGROUND" and bgSub == 2,
						string.format("wardrobeBg layer/sublevel is BACKGROUND/2 (got %s/%s)", tostring(bgLayer), tostring(bgSub)))
					check(bp1 == "TOPLEFT" and br1 == tHooks.leftPane and brp1 == "TOPLEFT" and bx1 == 4 and by1 == -4
						and bp2 == "BOTTOMRIGHT" and br2 == tHooks.leftPane and brp2 == "BOTTOMRIGHT" and bx2 == -4 and by2 == 4,
						"wardrobeBg anchors cleanly (4,-4) to (-4,4) inside leftPane")
					check(tHooks.wardrobeBg._colorTexture == nil, "wardrobeBg is a BLP texture (not a flat color texture)")
				end
				if tHooks.wardrobeFrame then
					local frTex = tostring(tHooks.wardrobeFrame:GetTexture() or ""):lower()
					local frLayer, frSub = tHooks.wardrobeFrame:GetDrawLayer()
					local fp1, fr1, frp1, fx1, fy1 = tHooks.wardrobeFrame:GetPoint(1)
					local fp2, fr2, frp2, fx2, fy2 = tHooks.wardrobeFrame:GetPoint(2)
					check(frTex:find("wardrobe_frame", 1, true) ~= nil,
						"wardrobeFrame uses Assets/armory/wardrobe_frame texture, got '" .. frTex .. "'")
					check(frLayer == "OVERLAY" and frSub == 0,
						string.format("wardrobeFrame layer/sublevel is OVERLAY/0 (got %s/%s)", tostring(frLayer), tostring(frSub)))
					check(fp1 == "TOPLEFT" and fr1 == tHooks.leftPane and frp1 == "TOPLEFT" and fx1 == 4 and fy1 == -4
						and fp2 == "BOTTOMRIGHT" and fr2 == tHooks.leftPane and frp2 == "BOTTOMRIGHT" and fx2 == -4 and fy2 == 4,
						"wardrobeFrame anchors cleanly (4,-4) to (-4,4) over leftPane")
					check(tHooks.wardrobeFrame._colorTexture == nil, "wardrobeFrame is a BLP texture (not a flat color texture)")
					check((tHooks.wardrobeFrameOverlay._scripts and tHooks.wardrobeFrameOverlay._scripts.OnUpdate) == nil,
						"Zero idle OnUpdate on wardrobeFrameOverlay")
					if tHooks.wardrobeFrameOverlay.GetFrameLevel and tHooks.leftPane.GetFrameLevel then
						check(tHooks.wardrobeFrameOverlay:GetFrameLevel() > tHooks.leftPane:GetFrameLevel(),
							"wardrobeFrameOverlay sits above leftPane base frameLevel")
					end
				end
				if tHooks.wardrobeDivider then
					local dvTex = tostring(tHooks.wardrobeDivider:GetTexture() or ""):lower()
					local dvLayer, dvSub = tHooks.wardrobeDivider:GetDrawLayer()
					check(dvTex:find("wardrobe_divider", 1, true) ~= nil,
						"wardrobeDivider uses Assets/armory/wardrobe_divider texture, got '" .. dvTex .. "'")
					check(dvLayer == "ARTWORK" and dvSub == 0,
						string.format("wardrobeDivider layer/sublevel is ARTWORK/0 (got %s/%s)", tostring(dvLayer), tostring(dvSub)))
					check(tHooks.wardrobeDivider:GetHeight() == 22,
						"wardrobeDivider height == 22, got " .. tostring(tHooks.wardrobeDivider:GetHeight()))
					check(tHooks.wardrobeDivider._colorTexture == nil,
						"wardrobeDivider is a BLP texture (satisfies checkNoFlatHighlight)")
				end

				-- (b) All equipment slotButtons[1..18] (and slot 19) expose outset wardrobe_slot slotBg + compact strip slotBg
				for slotID = 1, 19 do
					local btn = tHooks.slotButtons and tHooks.slotButtons[slotID]
					local sbg = btn and btn.slotBg
					check(sbg ~= nil, "slotButtons[" .. tostring(slotID) .. "] exposes slotBg")
					if sbg then
						local sTex = tostring(sbg:GetTexture() or ""):lower()
						local sLayer, sSub = sbg:GetDrawLayer()
						local sp1, _, srp1, sx1, sy1 = sbg:GetPoint(1)
						local sp2, _, srp2, sx2, sy2 = sbg:GetPoint(2)
						check(sTex:find("wardrobe_slot", 1, true) ~= nil,
							"slotButtons[" .. tostring(slotID) .. "].slotBg uses wardrobe_slot, got '" .. sTex .. "'")
						check(sLayer == "BORDER" and sSub == -1,
							string.format("slotButtons[%d].slotBg layer/sublevel is BORDER/-1 (got %s/%s)", slotID, tostring(sLayer), tostring(sSub)))
						check(sp1 == "TOPLEFT" and srp1 == "TOPLEFT" and sx1 == -2 and sy1 == 2
							and sp2 == "BOTTOMRIGHT" and srp2 == "BOTTOMRIGHT" and sx2 == 2 and sy2 == -2,
							string.format("slotButtons[%d].slotBg outsets (-2,2)/(2,-2) behind flush 32x32 quality border", slotID))
					end
				end
				if type(tHooks.compactSlotButtons) == "table" then
					local compactSlotCount = 0
					for slotID, cbtn in pairs(tHooks.compactSlotButtons) do
						compactSlotCount = compactSlotCount + 1
						local csbg = cbtn and cbtn.slotBg
						local csTex = csbg and tostring(csbg:GetTexture() or ""):lower() or ""
						check(csbg ~= nil and csTex:find("wardrobe_slot", 1, true) ~= nil,
							"compactSlotButtons[" .. tostring(slotID) .. "].slotBg uses wardrobe_slot")
					end
					check(compactSlotCount == 17, "Compact strip verified wardrobe_slot across all 17 stat slots, got " .. tostring(compactSlotCount))
				end

				-- (c) Warm antique-gold idle enchant sockets (all 12) + vivid emerald when enchanted
				local idleGoldCount = 0
				for slotID, eb in pairs(tHooks.enchantBtns or {}) do
					idleGoldCount = idleGoldCount + 1
					local bgCol = readObjColor(eb.bg)
					local ringCol = readObjColor(eb.ring)
					local tr, tg, tb = 0, 0, 0
					if eb.fs and eb.fs.GetTextColor then tr, tg, tb = eb.fs:GetTextColor() end
					check(isWarmWalnut(bgCol, 0.14),
						"Idle enchantBtn slot " .. tostring(slotID) .. " bg uses deep espresso-walnut fill")
					check(isWarmGold(ringCol),
						"Idle enchantBtn slot " .. tostring(slotID) .. " ring uses tarnished antique-gold tint")
					check(tr >= 0.85 and tg >= 0.70 and tb <= 0.55 and tr > tg and tg > tb,
						string.format("Idle enchantBtn slot %d '+' glyph uses warm gold (r=%.2f g=%.2f b=%.2f)", slotID, tr, tg, tb))
				end
				check(idleGoldCount == 12, "All 12 idle enchant sockets verified warm antique-gold, got " .. tostring(idleGoldCount))

				local prevHeadEnchTest = nineGear[1]
				nineGear[1] = { id = 10025, q = 2, icon = "Interface\\Icons\\INV_Helmet_27", link = "|cff1eff00|Hitem:10025:2504:0:0:0:0:0:0:60|h[Shadoweave Mask]|h|r" }
				if app.armoryProvider and app.armoryProvider.OnEquipmentChanged then app.armoryProvider.OnEquipmentChanged() end
				app.refresh()
				local headEnchRing = tHooks.enchantBtns and tHooks.enchantBtns[1] and readObjColor(tHooks.enchantBtns[1].ring)
				check(type(headEnchRing) == "table" and (headEnchRing[2] or 0) >= 0.85 and (headEnchRing[1] or 1) <= 0.35,
					"Enchanted slot 1 enchantBtn switches from antique gold to vivid emerald")
				nineGear[1] = prevHeadEnchTest
				if app.armoryProvider and app.armoryProvider.OnEquipmentChanged then app.armoryProvider.OnEquipmentChanged() end
				app.refresh()
				local headRestoredRing = tHooks.enchantBtns and tHooks.enchantBtns[1] and readObjColor(tHooks.enchantBtns[1].ring)
				check(isWarmGold(headRestoredRing), "Unenchanted slot 1 enchantBtn restores tarnished antique-gold ring")

				-- (d) Warm walnut/gold header pills, combatStatsBtn pill & statTiles hover plates
				local function checkWarmHeaderPills(ctxLabel)
					ns.ArmoryUI.ResetPreview()
					for _, info in ipairs({ { name = "schoolBtn", btn = tHooks.schoolBtn }, { name = "resetPreviewBtn", btn = tHooks.resetPreviewBtn } }) do
						local btn = info.btn
						local plate = btn and (btn._mmPlate or btn._plate or btn._bg)
						check(type(plate) == "table", ctxLabel .. " " .. info.name .. " exposes button plate")
						if type(plate) == "table" then
							check(isWarmWalnut(plate._baseFill, 0.20) and (plate._baseFill[4] or 0) >= 0.90,
								ctxLabel .. " " .. info.name .. " _baseFill is opaque warm espresso-walnut")
							check(isWarmGold(plate._baseStroke),
								ctxLabel .. " " .. info.name .. " _baseStroke is tarnished antique gold")
							check(isWarmWalnut(plate._hoverFill, 0.28),
								ctxLabel .. " " .. info.name .. " _hoverFill is dark warm walnut")
							check(isWarmWalnut(plate._pressedFill, 0.16),
								ctxLabel .. " " .. info.name .. " _pressedFill is deep warm walnut")
						end
						if btn and btn.fs and btn.fs.GetTextColor then
							local fr, fg, fb = btn.fs:GetTextColor()
							check(fr >= 0.82 and fg >= 0.74 and fb >= 0.58 and fr >= fg and fg >= fb,
								string.format("%s %s text uses warm parchment ink (%.2f, %.2f, %.2f)", ctxLabel, info.name, fr, fg, fb))
						end
					end
				end
				checkWarmHeaderPills("Standard Dark")

				if tHooks.combatStatsBtn then
					local pBgCol = readObjColor(tHooks.combatStatsBtn.pillBg)
					local pStrokeCol = readObjColor(tHooks.combatStatsBtn.pillStroke)
					check(isWarmWalnut(pBgCol, 0.12), "combatStatsBtn pillBg uses deep espresso-walnut fill")
					if pStrokeCol then
						check(isWarmGold(pStrokeCol), "combatStatsBtn pillStroke uses tarnished antique-gold hairline")
					end
					if tHooks.combatStatsFs and tHooks.combatStatsFs.GetTextColor then
						local cr, cg, cb = tHooks.combatStatsFs:GetTextColor()
						check(cr >= 0.75 and cg >= 0.65 and cb <= 0.60 and cr > cg and cg > cb,
							string.format("combatStatsFs base ink is warm parchment (%.2f, %.2f, %.2f)", cr, cg, cb))
					end
				end
				for i = 1, 8 do
					local tile = tHooks.statTiles and tHooks.statTiles[i]
					local hpCol = tile and readObjColor(tile.hoverPlate)
					local hsCol = tile and readObjColor(tile.hoverStroke)
					check(isWarmGold(hpCol), "Stat tile #" .. i .. " hoverPlate uses warm walnut/gold glow")
					if hsCol then
						check(isWarmGold(hsCol), "Stat tile #" .. i .. " hoverStroke uses warm antique-gold rim")
					end
					if tile and tile.valFs and tile.valFs.GetTextColor then
						local vr, vg, vb = tile.valFs:GetTextColor()
						check(vr >= 0.94 and vg >= 0.92 and vb >= 0.86,
							string.format("Stat tile #%d valFs uses high-contrast Concept J warm ivory (%.2f, %.2f, %.2f)", i, vr, vg, vb))
					end
				end

				-- (d2) Header clearance: charSubFs ('Normal') clears resetPreviewBtn top edge by >= 4px
				if tHooks.charSubFs and tHooks.resetPreviewBtn then
					local hdrFrame = tHooks.resetPreviewBtn:GetParent()
					local hdrH = (hdrFrame and hdrFrame:GetHeight()) or 57
					local _, _, _, _, subOy = tHooks.charSubFs:GetPoint(1)
					local _, _, _, _, rstOy = tHooks.resetPreviewBtn:GetPoint(1)
					local rstH = tHooks.resetPreviewBtn:GetHeight() or 17
					local subBottom = (-(tonumber(subOy) or -21)) + 11
					local rstTop = hdrH - (tonumber(rstOy) or 2) - rstH
					check((rstTop - subBottom) >= 4,
						string.format("charSubFs bottom (%d) clears resetPreviewBtn top (%d) by >= 4px (gap=%d, hdrH=%d)",
							subBottom, rstTop, rstTop - subBottom, hdrH))
				end

				-- (e) Non-overlapping keyhole divider seam in Normal (660px) and Tight (520px) viewports
				local function checkDividerSeam(label, viewH, expectTight)
					app.armoryProvider.Layout(1180, viewH)
					check(tHooks.state.leftPaneTight == expectTight,
						string.format("%s (h=%d) sets leftPaneTight=%s (got %s)",
							label, viewH, tostring(expectTight), tostring(tHooks.state.leftPaneTight)))
					local stageHCur = tHooks.modelStage:GetHeight() or 0
					local weaponHCur = (tHooks.weaponPanel and tHooks.weaponPanel:GetHeight()) or 0
					local dPt, dRel, dRelPt, _, dOy = tHooks.wardrobeDivider:GetPoint(1)
					local dH = tHooks.wardrobeDivider:GetHeight() or 0
					check(dPt == "TOPLEFT" and dRel == tHooks.statsPanel and dRelPt == "TOPLEFT" and dH == 22,
						string.format("%s wardrobeDivider anchors TOPLEFT on statsPanel with h=22 (pt=%s oy=%s h=%s)",
							label, tostring(dPt), tostring(dOy), tostring(dH)))
					local divY = tonumber(dOy) or 0
					-- Measure weaponPanel slot bottoms (16,17,18) in weaponPanel space
					local maxWeaponBottom = 0
					for _, sid in ipairs({ 16, 17, 18 }) do
						local b = tHooks.slotButtons and tHooks.slotButtons[sid]
						if b then
							local _, _, _, _, by = b:GetPoint(1)
							local bBot = (-(tonumber(by) or 0)) + (b:GetHeight() or 32)
							if bBot > maxWeaponBottom then maxWeaponBottom = bBot end
						end
					end
					-- Row 1 stat tiles top in statsPanel space (y downwards from statsPanel TOP)
					local _, _, _, _, t1Oy = tHooks.statTiles[1]:GetPoint(1)
					local _, _, _, _, t2Oy = tHooks.statTiles[2]:GetPoint(1)
					local row1Top = math.min(-(tonumber(t1Oy) or 0), -(tonumber(t2Oy) or 0))

					if not expectTight then
						-- Normal height: entire 22px divider rect strictly clears both weaponPanel slots and Row 1 stat tiles
						local divTopInWeapon = weaponHCur - divY
						local divBotInStats = dH - divY
						check(maxWeaponBottom <= divTopInWeapon,
							string.format("%s weaponPanel slots bottom (%d) clears wardrobeDivider top (%d)", label, maxWeaponBottom, divTopInWeapon))
						check(divBotInStats <= row1Top,
							string.format("%s wardrobeDivider bottom (%d) clears Row 1 stat tiles top (%d)", label, divBotInStats, row1Top))
					else
						-- Tight height: solid wood rail (y 6..26 of 32px -> 4.125..17.875 of 22px) & keyhole top (4/32 -> 2.75) clear weaponPanel & Row 1
						local keyholeTopInWeapon = weaponHCur - divY + (4 / 32) * dH
						local woodBotInStats = (26 / 32) * dH - divY
						check(maxWeaponBottom <= keyholeTopInWeapon,
							string.format("%s weaponPanel slots bottom (%.1f) clears wardrobeDivider keyhole top (%.2f)", label, maxWeaponBottom, keyholeTopInWeapon))
						check(woodBotInStats <= row1Top,
							string.format("%s wardrobeDivider walnut rail bottom (%.2f) clears Row 1 stat tiles top (%d)", label, woodBotInStats, row1Top))
					end

					-- All 8 stat tiles remain pairwise non-overlapping in both normal & tight heights
					local boxes = {}
					for i = 1, 8 do
						local tile = tHooks.statTiles[i]
						local _, _, _, ox, oy = tile:GetPoint(1)
						local tw, th = tile:GetWidth() or 150, tile:GetHeight() or 34
						boxes[i] = { l = ox or 0, t = -(oy or 0), r = (ox or 0) + tw, b = -(oy or 0) + th }
					end
					for i = 1, 8 do
						for j = i + 1, 8 do
							check(not boxOverlaps(boxes[i], boxes[j]),
								string.format("%s stat tiles #%d and #%d do not overlap", label, i, j))
						end
					end

					-- Row 4 statTiles[7]/[8] clear combatStatsBtn and stay strictly inside statsPanel bottom
					if tHooks.combatStatsBtn then
						local actualStatsH = (viewH - 4) - (4 + 62 + stageHCur + weaponHCur)
						local _, _, _, _, cbOy = tHooks.combatStatsBtn:GetPoint(1)
						local cbH = tHooks.combatStatsBtn:GetHeight() or 20
						local cbBot = actualStatsH - (tonumber(cbOy) or 0)
						local cbTop = cbBot - cbH
						check(boxes[7].b <= cbTop and boxes[8].b <= cbTop,
							string.format("%s Row 4 statTiles[7..8] bottom (%d/%d) <= combatStatsBtn top (%d)",
								label, boxes[7].b, boxes[8].b, cbTop))
						check(cbBot <= actualStatsH and cbTop >= 0,
							string.format("%s combatStatsBtn (%d..%d) fits cleanly inside statsPanel height (%d)",
								label, cbTop, cbBot, actualStatsH))
					end
				end
				checkDividerSeam("Normal viewport", 660, false)
				checkDividerSeam("Tight viewport", 520, true)

				-- (f) Dark / Light / Goblin / Human / Undead -> Dark + Tight + Compact (<980px) compatibility matrix
				local prevSkinCJ = Theme.GetSkin and Theme.GetSkin() or "standard"
				local prevModeCJ = (Theme.GetUserMode and Theme.GetUserMode()) or (Theme.GetMode and Theme.GetMode()) or "dark"
				local skinMatrix = {
					{ skin = "standard", mode = "dark",  label = "Standard Dark" },
					{ skin = "standard", mode = "light", label = "Standard Light" },
					{ skin = "goblin",   mode = "dark",  label = "Goblin" },
					{ skin = "human",    mode = "dark",  label = "Human" },
					{ skin = "undead",   mode = "dark",  label = "Undead" },
					{ skin = "standard", mode = "dark",  label = "Standard Dark (return)" },
				}
				for _, entry in ipairs(skinMatrix) do
					if Theme.SetSkin then Theme.SetSkin(entry.skin, true) end
					if entry.skin == "standard" and Theme.SetMode then Theme.SetMode(entry.mode, true) end
					local okRefCJ = pcall(app.refresh)
					check(okRefCJ, "Concept J refreshes cleanly under " .. entry.label)
					app.armoryProvider.Layout(1180, 660)
					check(tHooks.leftPane:IsShown() and not tHooks.compactStrip:IsShown(),
						entry.label .. " wide mode shows leftPane with Concept J wardrobe")
					check(tHooks.wardrobeBg:IsShown() and tHooks.wardrobeFrame:IsShown() and tHooks.wardrobeDivider:IsShown() and (tHooks.weaponPanel and tHooks.weaponPanel:IsShown()),
						entry.label .. " keeps wardrobeBg, wardrobeFrame, weaponPanel, and wardrobeDivider visible")
					for _, texInfo in ipairs({
						{ name = "wardrobeBg",      t = tHooks.wardrobeBg },
						{ name = "wardrobeFrame",   t = tHooks.wardrobeFrame },
						{ name = "wardrobeDivider", t = tHooks.wardrobeDivider },
					}) do
						local vc = texInfo.t and texInfo.t._vertexColor
						check(type(vc) == "table" and vc[1] == 1 and vc[2] == 1 and vc[3] == 1 and vc[4] == 1,
							entry.label .. " keeps neutral white vertexColor on " .. texInfo.name)
					end
					-- leftPane._card uses harmonized dark espresso-walnut plinth (zero white Light halo or emerald Goblin rim)
					local lCard = tHooks.leftPane and tHooks.leftPane._card
					if type(lCard) == "table" then
						local lFill = readObjColor(lCard.fill)
						local lStroke = readObjColor(lCard.border or lCard.stroke)
						check(isWarmWalnut(lFill, 0.14) and (lFill[4] or 0) >= 0.95,
							entry.label .. " leftPane._card fill stays dark espresso-walnut (no Light halo / Goblin green rim)")
						if lStroke then
							check(isWarmWalnut(lStroke, 0.34),
								entry.label .. " leftPane._card stroke stays muted bronze-walnut")
						end
					end
					-- Filter box placeholders maintain readable contrast alpha (>= 0.85) in Dark & Light
					if entry.skin == "standard" then
						for _, pBox in ipairs({ tHooks.minLvBox, tHooks.maxLvBox, tHooks.cheapMaxBox }) do
							local pfs = pBox and pBox.placeholderFs
							if pfs and pfs.GetTextColor then
								local _, _, _, pa = pfs:GetTextColor()
								check((pa or 0) >= 0.85,
									string.format("%s placeholderFs alpha >= 0.85 for >= 3.0:1 contrast (got %.2f)", entry.label, pa or 0))
							end
						end
					end
					checkWarmHeaderPills(entry.label)

					-- Tight viewport under each theme
					app.armoryProvider.Layout(1180, 520)
					check(tHooks.leftPane:IsShown() and tHooks.state.leftPaneTight == true and tHooks.wardrobeDivider:IsShown(),
						entry.label .. " tight mode (520px) keeps Concept J wardrobe clean")

					-- Compact <980px mode under each theme
					app.armoryProvider.Layout(860, 660)
					check(not tHooks.leftPane:IsShown() and tHooks.compactStrip:IsShown(),
						entry.label .. " compact mode (<980px) hides leftPane and shows compactStrip")
					check(tHooks.row1NavSep and tHooks.row1NavSep:IsShown() == false,
						entry.label .. " compact mode (<980px) hides row1NavSep")
				end

				-- Restore skin, mode & wide layout cleanly
				if Theme.SetSkin then Theme.SetSkin(prevSkinCJ, true) end
				if prevSkinCJ == "standard" and Theme.SetMode then Theme.SetMode(prevModeCJ, true) end
				app.refresh()
				app.armoryProvider.Layout(1180, 660)
			end

			if tbl and tbl.scrollBox and tbl.scrollBox.SetWidth and prevSbW then
				tbl.scrollBox:SetWidth(prevSbW)
			end
		end
	end

	restoreSavedGlobals()
end

---------------------------------------------------------------------------------------------------
-- Wave 1 Regression Suite: Suffix Pool Export, ArmoryDB Safety, Dead Code, Layout/Tags/Row2/Sort
---------------------------------------------------------------------------------------------------
do
	local W1_NOW = 1796083200
	local W1_DAY = math.floor(W1_NOW / 86400)
	local prevW1Time = _G.time
	_G.time = function() return W1_NOW end
	-- W1.1: ArmoryData.GetItemSuffixPool export & random-suffix isolation
	check(type(ArmoryData.GetItemSuffixPool) == "function",
		"W1.1: ArmoryData.GetItemSuffixPool is exported")
	local pool10504 = ArmoryData.GetItemSuffixPool(10504) -- Green Lens (random suffix)
	local pool8215 = ArmoryData.GetItemSuffixPool(8215)   -- Wild Leather Cloak (random suffix)
	local pool10025 = ArmoryData.GetItemSuffixPool(10025) -- Shadoweave Mask (fixed stats)
	check(type(pool10504) == "table" and next(pool10504) ~= nil,
		"W1.1: GetItemSuffixPool(10504) returns non-empty suffix pool table")
	check(type(pool8215) == "table" and next(pool8215) ~= nil,
		"W1.1: GetItemSuffixPool(8215) returns non-empty suffix pool table")
	check(pool10025 == nil and ArmoryData.GetItemSuffixPool(0) == nil and ArmoryData.GetItemSuffixPool("bad") == nil,
		"W1.1: GetItemSuffixPool returns nil for fixed-stat or invalid items")

	-- Verify ArmoryEngine skips unsuffixed Live AH fallback for random-suffix items while keeping fixed-stat BoEs
	do
		local w1DB = { armoryMinPrices = {}, armoryMeta = {}, armoryWishlist = {} }
		ArmoryDB.Init(w1DB)
		-- Pick a non-crafted random-suffix world-drop item so it hits buildWorldDropRow directly
		local randDropID = nil
		for id, rec in pairs(ArmoryData.GetAllItems()) do
			if not rec.bop and ArmoryData.GetItemSuffixPool(id) and not ArmoryData.GetCraftSuffixPool(id) then
				randDropID = id
				break
			end
		end
		check(randDropID ~= nil, "W1.1: Found non-crafted random-suffix world-drop item in catalog")
		local prevQLive = ns.QueryLiveAH
		ns.QueryLiveAH = function(id)
			if id == randDropID or id == 10504 then return 123456, { at = W1_NOW } end
			if id == 873 then return 234567, { at = W1_NOW } end
			return nil
		end
		local cat = ArmoryEngine.BuildCatalog({
			wearScope = "all", schoolKey = "shadow", playerClass = "WARLOCK", playerLevel = 60,
			econKey = "W1-Econ",
		})
		ns.QueryLiveAH = prevQLive
		local foundRandBasePrice = false
		local found873LivePrice = false
		for _, r in ipairs(cat.rows or {}) do
			if (r.itemID == randDropID or r.itemID == 10504) and (r.suffixID or 0) == 0 and r.costCopper == 123456 then
				foundRandBasePrice = true
			end
			if r.itemID == 873 and r.costCopper == 234567 then
				found873LivePrice = true
			end
		end
		check(not foundRandBasePrice, "W1.1: Random-suffix item never leaks unsuffixed Live AH base price")
		check(found873LivePrice, "W1.1: Fixed-stat BoE 873 still receives Live AH price fallback")
	end

	-- W1.2a: IngestBrowseBatch minPrice == 0 fallback to buyoutAmount / unitPrice
	do
		local w1DB = { armoryMinPrices = {}, armoryMeta = {}, armoryWishlist = {} }
		ArmoryDB.Init(w1DB)
		ArmoryDB.BeginScanSession("W1-Browse")
		local nIng = ArmoryDB.IngestBrowseBatch({
			{ itemID = 10025, itemKey = { itemID = 10025, itemLevel = 0, itemSuffix = 0 }, minPrice = 0, buyoutAmount = 77000 },
			{ itemID = 18407, itemKey = { itemID = 18407, itemLevel = 0, itemSuffix = 0 }, minPrice = 0, buyoutAmount = 0, unitPrice = 66000 },
		}, "W1-Browse")
		ArmoryDB.FinishBrowseScan("W1-Browse", false)
		check(nIng == 2, "W1.2a: IngestBrowseBatch ingests both minPrice==0 rows via buyoutAmount/unitPrice fallback")
		check(ArmoryDB.GetPrice("10025", "W1-Browse") == 77000, "W1.2a: minPrice==0 falls back to buyoutAmount (77000)")
		check(ArmoryDB.GetPrice("18407", "W1-Browse") == 66000, "W1.2a: minPrice==0, buyoutAmount==0 falls back to unitPrice (66000)")
	end

	-- W1.2b: GetPrice canonical isLive merge matches GetVariants
	do
		local baseIlvl10504 = ArmoryData.GetBaseItemLevel(10504) or 49
		local rawIlvlKey = "10504:" .. tostring(baseIlvl10504) .. ":0"
		local w1DB = {
			armoryMinPrices = {
				["W1-Merge"] = {
					["10504"] = "95000:1:" .. tostring(W1_DAY),
					[rawIlvlKey] = "110000:2:" .. tostring(W1_DAY),
				},
			},
			armoryMeta = {
				["W1-Merge"] = { completeSeq = 2, lastScanAt = W1_NOW, isPartial = false },
			},
			armoryWishlist = {},
		}
		ArmoryDB.Init(w1DB)
		local vars = ArmoryDB.GetVariants(10504, "W1-Merge")
		local pBase, liveBase = ArmoryDB.GetPrice("10504", "W1-Merge")
		local pIlvl, liveIlvl = ArmoryDB.GetPrice(rawIlvlKey, "W1-Merge")
		check(#vars == 1 and vars[1].price == 110000 and vars[1].isLive == true,
			"W1.2b: GetVariants merges canonical live variant (110000, live=true)")
		check(pBase == 110000 and liveBase == true,
			"W1.2b: GetPrice('10504') prefers canonical live variant matching GetVariants, got " .. tostring(pBase) .. "/" .. tostring(liveBase))
		check(pIlvl == 110000 and liveIlvl == true,
			"W1.2b: GetPrice(rawIlvlKey) matches canonical live variant, got " .. tostring(pIlvl) .. "/" .. tostring(liveIlvl))
	end

	-- W1.2c: stepPrune survives new key insertions mid-prune across timer yields (no 'invalid key to next' crash)
	do
		local prevTimer = _G.C_Timer
		local queued = {}
		_G.C_Timer = {
			After = function(_, fn)
				queued[#queued + 1] = fn
			end,
		}
		local w1DB = { armoryMinPrices = { ["W1-Prune"] = {} }, armoryMeta = { ["W1-Prune"] = { completeSeq = 1 } }, armoryWishlist = {} }
		local oldDay = W1_DAY - 20
		for i = 1, 320 do
			w1DB.armoryMinPrices["W1-Prune"][tostring(50000 + i)] = "1000:1:" .. tostring(oldDay)
		end
		w1DB.armoryMinPrices["W1-Prune"]["10025"] = "50000:1:" .. tostring(W1_DAY)
		ArmoryDB.Init(w1DB)
		-- Trigger FinishBrowseScan which calls scheduleDeferredPrune
		ArmoryDB.BeginScanSession("W1-Prune")
		ArmoryDB.IngestBrowseBatch({
			{ itemID = 10025, itemKey = { itemID = 10025, itemLevel = 0, itemSuffix = 0 }, minPrice = 49000 },
		}, "W1-Prune")
		ArmoryDB.FinishBrowseScan("W1-Prune", false)
		check(#queued >= 1, "W1.2c: scheduleDeferredPrune queued startPrune timer")
		-- Run first chunk (250 keys), then insert 30 brand-new keys mid-prune before running remaining ticks!
		local firstFn = table.remove(queued, 1)
		local ok1, err1 = pcall(firstFn)
		check(ok1, "W1.2c: stepPrune tick 1 succeeded: " .. tostring(err1))
		for j = 1, 30 do
			w1DB.armoryMinPrices["W1-Prune"][tostring(90000 + j)] = "7000:2:" .. tostring(W1_DAY)
		end
		local okRest, errRest = true, nil
		local safety = 0
		while #queued > 0 and safety < 20 do
			safety = safety + 1
			local fn = table.remove(queued, 1)
			local ok, err = pcall(fn)
			if not ok then okRest, errRest = false, err; break end
		end
		_G.C_Timer = prevTimer
		check(okRest, "W1.2c: stepPrune completed after mid-prune key insertions without 'invalid key to next': " .. tostring(errRest))
		check(w1DB.armoryMinPrices["W1-Prune"]["50001"] == nil and w1DB.armoryMinPrices["W1-Prune"]["50320"] == nil,
			"W1.2c: stepPrune removed all 320 stale entries")
		check(w1DB.armoryMinPrices["W1-Prune"]["90001"] ~= nil and w1DB.armoryMinPrices["W1-Prune"]["10025"] ~= nil,
			"W1.2c: stepPrune preserved fresh and mid-prune inserted entries")
	end

	-- W1.2d: commitMinMapAsync aborted mid-commit rolls back uncommitted nextSeq keys (no phantom isLive)
	--        + random-suffix item with nil replicate link awaits link instead of leaking base price
	do
		local prevTimer = _G.C_Timer
		local prevCAH = _G.C_AuctionHouse
		local prevCombat = _G.InCombatLockdown
		local prevProf = _G.debugprofilestop
		local prevCF = _G.CreateFrame
		local queued = {}
		local inCombatFlag = false
		_G.C_Timer = { After = function(_, fn) queued[#queued + 1] = fn end }
		_G.InCombatLockdown = function() return inCombatFlag end
		_G.debugprofilestop = nil

		local freshNS = { ArmoryData = ArmoryData, DetectActiveEconomy = function() return "W1-Abort" end }
		local repChunk = assert(loadfile(testsDir .. "../ArmoryDB.lua"))
		repChunk("MerchantMaster", freshNS)
		local freshDBMod = freshNS.ArmoryDB

		local w1DB = {
			armoryMinPrices = { ["W1-Abort"] = { ["10025"] = "80000:1:" .. tostring(W1_DAY) } },
			armoryMeta = { ["W1-Abort"] = { completeSeq = 1, lastScanAt = W1_NOW - 60, isPartial = false } },
			armoryWishlist = {},
		}
		freshDBMod.Init(w1DB)

		local repFrame = nil
		_G.CreateFrame = function(ft, n, p, tpl)
			local f = prevCF(ft, n, p, tpl)
			repFrame = f
			return f
		end
		freshDBMod.InstallPassiveReplicateListener()
		_G.CreateFrame = prevCF
		check(repFrame ~= nil and repFrame._scripts and type(repFrame._scripts.OnEvent) == "function",
			"W1.2d: fresh ArmoryDB replicate listener frame captured")

		-- Build >260 distinct equippable items so commitMinMapAsync spans >=2 chunks
		local allItems = ArmoryData.GetAllItems()
		local equipIDs = {}
		for id in pairs(allItems) do
			if id ~= 10025 and not ArmoryData.GetItemSuffixPool(id) then
				equipIDs[#equipIDs + 1] = id
				if #equipIDs >= 280 then break end
			end
		end
		table.sort(equipIDs)
		_G.C_AuctionHouse = {
			GetNumReplicateItems = function() return #equipIDs end,
			GetReplicateItemInfo = function(idx)
				local iid = equipIDs[idx + 1]
				return "Item", 0, 1, 2, false, 1, 0, 1000, 1000, 55000, 0, nil, nil, nil, nil, nil, iid
			end,
			GetReplicateItemLink = function(idx)
				local iid = equipIDs[idx + 1]
				return "|Hitem:" .. tostring(iid) .. "|h[Item]|h"
			end,
		}
		repFrame._scripts.OnEvent(repFrame, "AUCTION_HOUSE_SHOW")
		repFrame._scripts.OnEvent(repFrame, "REPLICATE_ITEM_LIST_UPDATE")
		-- Drain step() until commitMinMapAsync writes tick 1 (first 250 keys), then trigger combat abort!
		local aborted = false
		local guard = 0
		while #queued > 0 and guard < 20 do
			guard = guard + 1
			local fn = table.remove(queued, 1)
			fn()
			local cnt = 0
			for _ in pairs(w1DB.armoryMinPrices["W1-Abort"]) do cnt = cnt + 1 end
			if cnt > 10 and not aborted then
				aborted = true
				inCombatFlag = true
				repFrame._scripts.OnEvent(repFrame, "PLAYER_REGEN_DISABLED")
				break
			end
		end
		check(aborted, "W1.2d: Aborted commitMinMapAsync mid-commit after chunk 1")
		-- Every uncommitted chunk-1 key must be rolled back (only original 10025 remains, completeSeq still 1)
		local remainCount = 0
		for _ in pairs(w1DB.armoryMinPrices["W1-Abort"]) do remainCount = remainCount + 1 end
		check(remainCount == 1 and w1DB.armoryMinPrices["W1-Abort"]["10025"] ~= nil,
			"W1.2d: Aborted commitMinMapAsync rolled back all uncommitted nextSeq keys, remaining=" .. tostring(remainCount))
		check(w1DB.armoryMeta["W1-Abort"].completeSeq == 1, "W1.2d: completeSeq stays 1 after abort")

		-- Also verify a pre-existing orphaned seenSeq > completeSeq entry is never treated as isLive=true
		w1DB.armoryMinPrices["W1-Abort"][tostring(equipIDs[1])] = "55000:2:" .. tostring(W1_DAY)
		freshDBMod.Init(w1DB)
		local _, orphanLive = freshDBMod.GetPrice(tostring(equipIDs[1]), "W1-Abort")
		check(orphanLive == false, "W1.2d: Orphaned seenSeq > completeSeq never reports isLive=true")
		-- Subsequent complete scan skips aborted highSeq=2 and advances to seq 3 so orphan stays stale
		freshDBMod.BeginScanSession("W1-Abort")
		freshDBMod.IngestBrowseBatch({
			{ itemID = 10025, itemKey = { itemID = 10025, itemLevel = 0, itemSuffix = 0 }, minPrice = 79000 },
		}, "W1-Abort")
		freshDBMod.FinishBrowseScan("W1-Abort", false)
		local _, orphanAfterNext = freshDBMod.GetPrice(tostring(equipIDs[1]), "W1-Abort")
		check(orphanAfterNext == false, "W1.2d: Next complete scan advances past aborted highSeq so orphan never becomes live")

		-- Random-suffix item (10504) with nil link during replicate awaits link (never leaks unsuffixed base key "10504")
		inCombatFlag = false
		queued = {}
		local linkReady = false
		_G.C_AuctionHouse = {
			GetNumReplicateItems = function() return 1 end,
			GetReplicateItemInfo = function(idx)
				if idx == 0 then
					return "Green Lens", 0, 1, 2, false, 40, 0, 1000, 1000, 150000, 0, nil, nil, nil, nil, nil, 10504
				end
			end,
			GetReplicateItemLink = function()
				return linkReady and ArmoryData.BuildLink(10504, 0, 14340) or nil
			end,
		}
		repFrame._scripts.OnEvent(repFrame, "AUCTION_HOUSE_SHOW")
		repFrame._scripts.OnEvent(repFrame, "REPLICATE_ITEM_LIST_UPDATE")
		-- Run step() while linkReady == false -> should queue pendingLinks and NOT write unsuffixed "10504"
		if #queued > 0 then table.remove(queued, 1)() end
		check(w1DB.armoryMinPrices["W1-Abort"]["10504"] == nil,
			"W1.1: Replicate drain awaits link for random-suffix 10504 instead of recording unsuffixed base price")
		-- Now link arrives and pending resolver finishes -> records suffixed key, still no unsuffixed "10504"
		linkReady = true
		local g2 = 0
		while #queued > 0 and g2 < 20 do
			g2 = g2 + 1
			table.remove(queued, 1)()
		end
		check(w1DB.armoryMinPrices["W1-Abort"]["10504"] == nil
			and freshDBMod.GetPrice(freshDBMod.MakeKey(10504, 0, 14340), "W1-Abort") == 150000,
			"W1.1: Once link resolves, replicate records suffixed variant 10504:0:14340 (150000) without base leak")

		_G.C_Timer = prevTimer
		_G.C_AuctionHouse = prevCAH
		_G.InCombatLockdown = prevCombat
		_G.debugprofilestop = prevProf
		_G.CreateFrame = prevCF
	end

	-- W1.3: Dead code removals
	check(ArmoryDB.StepRawPrices == nil, "W1.3: Dead ArmoryDB.StepRawPrices removed")
	check(ArmoryEngine.ComputeSlotDeltaValues == nil, "W1.3: Dead ArmoryEngine.ComputeSlotDeltaValues removed")

	-- W1.4a: H.layoutTable prevents horizontal overflow when ALL columns are enabled while keeping name>=96 and costCopper>=72
	local tHooks = ns.ArmoryUI and ns.ArmoryUI._test
	if tHooks and tHooks.table then
		local tbl = tHooks.table
		local allColKeys = {
			"slotLabel", "reqLv", "basePower", "schoolPower", "totalPower", "delta",
			"costCopper", "costPerPower", "substatsText", "favorCost", "otherSchoolsText",
			"hitPct", "critPct", "hastePct", "sta", "int", "variantCount", "setName", "action",
		}
		for _, k in ipairs(allColKeys) do
			ns.ArmoryUI.SetColumnVisible(k, true)
		end
		local prevSbW = tbl.scrollBox and tbl.scrollBox.GetWidth and tbl.scrollBox:GetWidth() or nil
		if tbl.scrollBox and tbl.scrollBox.SetWidth then tbl.scrollBox:SetWidth(700) end
		ns.ArmoryUI.Layout(1072, 660) -- rightW = 724 -> tblW = 700
		local rightEdge = 4
		local nameW, costW = 0, 0
		for _, col in ipairs(tbl.columns or {}) do
			rightEdge = rightEdge + (col.width or 0) + 5
			if col.key == "name" then nameW = col.width or 0 end
			if col.key == "costCopper" then costW = col.width or 0 end
		end
		check(rightEdge <= 700,
			string.format("W1.4a: All-columns layout never overflows tblW=700 (rightEdge=%d)", rightEdge))
		check(nameW >= 96 and costW >= 72,
			string.format("W1.4a: Protected floors preserved with all columns enabled (name=%d>=96, costCopper=%d>=72)", nameW, costW))

		-- W1.4b: Long item name truncates before right-side [Roll]/[Worn]/[School] tags so tags never clip
		local framesList = tbl.scrollBox and ((tbl.scrollBox.GetFrames and tbl.scrollBox:GetFrames()) or tbl.scrollBox._frames)
		local sampleRow = framesList and framesList[1]
		local initRowFn = tbl.initRow or (tbl.scrollBox and tbl.scrollBox._view and tbl.scrollBox._view._initFn)
		if sampleRow and initRowFn then
			local nc = sampleRow.cellGroup and sampleRow.cellGroup.cellsByKey and sampleRow.cellGroup.cellsByKey.name
			local availPx = math.max(24, nameW - 31)
			initRowFn(sampleRow, {
				key = "10504:14340", itemID = 10504, suffixID = 14340,
				name = "Super Extremely Long Green Lens of Shadow Wrath",
				kind = "craft_roll", rollChanceText = "1/10", quality = 2,
				basePower = 0, schoolPower = 34, totalPower = 34, delta = 34,
			})
			local txtRoll = nc and nc.fs and nc.fs:GetText() or ""
			check(txtRoll:find("[Roll 1/10]", 1, true) ~= nil and txtRoll:find("..", 1, true) ~= nil,
				"W1.4b: Long item name truncates while preserving [Roll 1/10] tag, got '" .. txtRoll .. "'")
			check(nc.fs:GetStringWidth() <= availPx + 24,
				"W1.4b: Truncated name + [Roll] fits cleanly in narrow name column")

			initRowFn(sampleRow, {
				key = "ench:2564", enchantID = 2564,
				name = "Super Extremely Long Enchant Gloves Fire Power Formula",
				kind = "enchant", isEquipped = true, quality = 1,
				basePower = 0, schoolPower = 20, totalPower = 20, delta = 0,
			})
			local txtWorn = nc and nc.fs and nc.fs:GetText() or ""
			check(txtWorn:find("[Worn]", 1, true) ~= nil and txtWorn:find("..", 1, true) ~= nil,
				"W1.4b: Long enchant name truncates while preserving [Worn] tag, got '" .. txtWorn .. "'")
		end

		ns.ArmoryUI.ResetColumns()
		if prevSbW and tbl.scrollBox and tbl.scrollBox.SetWidth then tbl.scrollBox:SetWidth(prevSbW) end

		-- W1.4c: Row 2 wraps cleanly at narrower widths in BiS mode to prevent toolbar overlap
		ns.ArmoryUI.SetMode("bis")
		ns.ArmoryUI.Layout(1060, 660) -- rightW = 712 < 802 -> wraps cleanly to 2 bands
		check(tHooks.state.row2Wrapped == true and tHooks.row2 and tHooks.row2:GetHeight() >= 54,
			"W1.4c: Row 2 wraps to 2 sub-rows at narrow BiS width (rightW=712) to prevent toolbar overlap")
		ns.ArmoryUI.Layout(1240, 660) -- rightW = 892 >= 802 -> single row
		check(tHooks.state.row2Wrapped == false and tHooks.row2 and tHooks.row2:GetHeight() == 32,
			"W1.4c: Row 2 returns to single 32px row at wide width (rightW=892)")
		ns.ArmoryUI.SetMode("upgrades")
		ns.ArmoryUI.Layout(1180, 660)

		-- W1.4d: H.sortLocalRows lowercase + lazy field resolution + deterministic key tiebreaker
		if type(tHooks.sortLocalRows) == "function" then
			local testRows = {
				{ key = "b-key", itemID = 200, name = "beta Robe", stats = { crit = 14 } },
				{ key = "a-key", itemID = 100, name = "Alpha Robe", stats = { hit = 10 } },
				{ key = "c-key", itemID = 200, name = "Beta Robe", stats = { crit = 14 } },
			}
			local sortedName = tHooks.sortLocalRows(testRows, "name", true)
			check(sortedName[1].key == "a-key" and sortedName[2].key == "b-key" and sortedName[3].key == "c-key",
				"W1.4d: sortLocalRows sorts case-insensitively with deterministic key tiebreaker")
			local sortedSub = tHooks.sortLocalRows(testRows, "substatsText", true)
			check(#sortedSub == 3 and sortedSub[1].key == "b-key" and sortedSub[2].key == "c-key" and sortedSub[3].key == "a-key",
				"W1.4d: sortLocalRows lazily resolves substatsText and breaks ties by key")
		end
	end

	------------------------------------------------------------------------------------------------
	-- R2 Regression Suite (Tasks 1-4)
	------------------------------------------------------------------------------------------------
	local function isValidUtf8(s)
		local i, len = 1, #s
		while i <= len do
			local b = string.byte(s, i)
			if b < 128 then
				i = i + 1
			elseif b >= 194 and b <= 223 then
				local b2 = string.byte(s, i + 1)
				if not (b2 and b2 >= 128 and b2 < 192) then return false end
				i = i + 2
			elseif b >= 224 and b <= 239 then
				local b2, b3 = string.byte(s, i + 1), string.byte(s, i + 2)
				if not (b2 and b2 >= 128 and b2 < 192 and b3 and b3 >= 128 and b3 < 192) then return false end
				i = i + 3
			elseif b >= 240 and b <= 244 then
				local b2, b3, b4 = string.byte(s, i + 1), string.byte(s, i + 2), string.byte(s, i + 3)
				if not (b2 and b2 >= 128 and b2 < 192 and b3 and b3 >= 128 and b3 < 192 and b4 and b4 >= 128 and b4 < 192) then return false end
				i = i + 4
			else
				return false
			end
		end
		return true
	end

	local r2Hooks = ns.ArmoryUI and ns.ArmoryUI._test
	if r2Hooks then
		-- R2.1a: fitNameWithTags & truncateHeaderFS prefer GetUnboundedStringWidth and stay UTF-8 safe
		local function makeMockWidthFS(initialText, clampedW)
			local cur = initialText or ""
			local function strippedLen(s)
				local clean = tostring(s):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T[^|]+|t", "XX")
				return #clean
			end
			return {
				SetText = function(_, t) cur = tostring(t or "") end,
				GetText = function() return cur end,
				GetStringWidth = function() return clampedW end,
				GetUnboundedStringWidth = function() return strippedLen(cur) * 7 end,
			}
		end

		if type(r2Hooks.fitNameWithTags) == "function" then
			-- Multi-byte UTF-8 name: "\195\137p\195\169e \195\169ternelle d'Ombre" (leading 2-byte + internal 2-byte chars)
			local utfName = "\195\137p\195\169e \195\169ternelle d'Ombre"
			local suffix = " |cff8e8e93[Roll 1/10]|r"
			local fs1 = makeMockWidthFS("", 40)
			r2Hooks.fitNameWithTags(fs1, "0070dd", utfName, suffix, 120)
			local out1 = fs1:GetText()
			check(isValidUtf8(out1), "R2.1a: fitNameWithTags output is valid UTF-8 (no split multi-byte sequences)")
			check(out1:find("[Roll 1/10]", 1, true) ~= nil and out1:find("...", 1, true) ~= nil,
				"R2.1a: fitNameWithTags uses GetUnboundedStringWidth over clamped GetStringWidth and preserves [Roll 1/10]")
			check(fs1:GetUnboundedStringWidth() <= 120,
				"R2.1a: fitNameWithTags fits within availW via GetUnboundedStringWidth")

			-- Extreme narrow fallback (best == 0): must NOT split leading 2-byte UTF-8 character with name:sub(1, 1)
			local fs2 = makeMockWidthFS("", 10)
			r2Hooks.fitNameWithTags(fs2, "0070dd", utfName, suffix, 10)
			local out2 = fs2:GetText()
			check(isValidUtf8(out2) and out2:find("\195\137..", 1, true) ~= nil,
				"R2.1a: fitNameWithTags fallback keeps full leading UTF-8 character instead of splitting byte 1")
		end

		if type(r2Hooks.truncateHeaderFS) == "function" then
			local hdrFS = makeMockWidthFS("\195\137p\195\169e Magique |T123:12|t", 10)
			r2Hooks.truncateHeaderFS(hdrFS, 56)
			local hOut = hdrFS:GetText()
			check(isValidUtf8(hOut) and hOut:find(" |T123:12|t", 1, true) ~= nil,
				"R2.1a: truncateHeaderFS uses GetUnboundedStringWidth and preserves UTF-8 + sort icon")

			local hdrTiny = makeMockWidthFS("\195\137p\195\169e |T123:12|t", 5)
			r2Hooks.truncateHeaderFS(hdrTiny, 5)
			local hTiny = hdrTiny:GetText()
			check(isValidUtf8(hTiny) and hTiny == "\195\137 |T123:12|t",
				"R2.1a: truncateHeaderFS narrow fallback keeps full first UTF-8 character")
		end

		-- R2.1b: Live resize re-runs fitNameWithTags on visible rows even when Window.LayoutTable overwrites t.layoutRow
		if r2Hooks.table then
			local tbl = r2Hooks.table
			local framesList = tbl.scrollBox and ((tbl.scrollBox.GetFrames and tbl.scrollBox:GetFrames()) or tbl.scrollBox._frames)
			local sampleRow = framesList and framesList[1]
			local initRowFn = tbl.initRow or (tbl.scrollBox and tbl.scrollBox._view and tbl.scrollBox._view._initFn)
			if sampleRow and initRowFn then
				local nc = sampleRow.cellGroup and sampleRow.cellGroup.cellsByKey and sampleRow.cellGroup.cellsByKey.name
				local prevSbW = tbl.scrollBox and tbl.scrollBox.GetWidth and tbl.scrollBox:GetWidth() or nil
				if tbl.scrollBox and tbl.scrollBox.SetWidth then tbl.scrollBox:SetWidth(900) end
				ns.ArmoryUI.Layout(1280, 660)
				initRowFn(sampleRow, {
					key = "10504:14340", itemID = 10504, suffixID = 14340,
					name = "Extremely Long Shadowcraft Spectacles of Shadow Wrath",
					kind = "craft_roll", rollChanceText = "1/10", quality = 2,
					basePower = 0, schoolPower = 34, totalPower = 34, delta = 34,
				})
				local wideTxt = nc and nc.fs and nc.fs:GetText() or ""
				-- Now shrink table live so Window.LayoutTable overwrites t.layoutRow and narrows name column
				if tbl.scrollBox and tbl.scrollBox.SetWidth then tbl.scrollBox:SetWidth(420) end
				ns.ArmoryUI.Layout(1000, 660)
				local narrowTxt = nc and nc.fs and nc.fs:GetText() or ""
				check(narrowTxt:find("[Roll 1/10]", 1, true) ~= nil and narrowTxt:find("..", 1, true) ~= nil
					and #narrowTxt < #wideTxt,
					"R2.1b: Live resize immediately re-runs fitNameWithTags on visible rows after Window.LayoutTable")
				-- Restore wide width and confirm name expands back
				if tbl.scrollBox and tbl.scrollBox.SetWidth then tbl.scrollBox:SetWidth(900) end
				ns.ArmoryUI.Layout(1280, 660)
				local restoredTxt = nc and nc.fs and nc.fs:GetText() or ""
				check(restoredTxt == wideTxt,
					"R2.1b: Widening live resize restores full untruncated name on visible rows")
				if prevSbW and tbl.scrollBox and tbl.scrollBox.SetWidth then tbl.scrollBox:SetWidth(prevSbW) end
			end
		end

		-- R2.1c: updatePaperDoll reads ArmoryData.GetItem(id).q (not nil rec.quality)
		if type(r2Hooks.updatePaperDoll) == "function" and r2Hooks.slotButtons and r2Hooks.slotButtons[1] then
			local prevGetID = _G.GetInventoryItemID
			local prevGetQual = _G.GetInventoryItemQuality
			local prevGetItem = ArmoryData.GetItem
			local prevEq = r2Hooks.state.equipped
			r2Hooks.state.equipped = { slots = {}, totalPower = 0, totalBase = 0, totalSchool = 0 }
			_G.GetInventoryItemID = function(_, slot) return slot == 1 and 999123 or nil end
			_G.GetInventoryItemQuality = function() return nil end
			ArmoryData.GetItem = function(id)
				if id == 999123 then return { id = 999123, q = 4, name = "Epic Test Helm" } end
				return prevGetItem(id)
			end
			if app.ui and app.ui.armoryView and not app.ui.armoryView:IsShown() then app.ui.armoryView:Show() end
			r2Hooks.updatePaperDoll()
			check(r2Hooks.slotButtons[1]._quality == 4,
				"R2.1c: updatePaperDoll resolves rec.q (4) from ArmoryData.GetItem instead of falling back to 1")
			_G.GetInventoryItemID = prevGetID
			_G.GetInventoryItemQuality = prevGetQual
			ArmoryData.GetItem = prevGetItem
			r2Hooks.state.equipped = prevEq
			r2Hooks.updatePaperDoll()
		end

		-- R2.1d: Wishlist need1Line bumped 626 -> 642 + 1136px Baron & 1140px Apple layout safety
		ns.ArmoryUI.SetMode("wishlist")
		ns.ArmoryUI.Layout(1084, 660) -- rightW = 736 (< 642 + 92 + 14 = 748 -> must wrap)
		check(r2Hooks.state.row2Wrapped == true,
			"R2.1d: Wishlist Row 2 wraps at rightW=736 (< 748) preventing Clear Wishlist overlap")
		ns.ArmoryUI.Layout(1100, 660) -- rightW = 752 (>= 748 -> single line)
		check(r2Hooks.state.row2Wrapped == false,
			"R2.1d: Wishlist Row 2 stays single-line at rightW=752 (>= 748)")
		for _, safeW in ipairs({ 1136, 1140 }) do
			ns.ArmoryUI.Layout(safeW, 660)
			check(r2Hooks.state.isCompact == false and r2Hooks.state.row2Wrapped == false,
				"R2.1d: Armory " .. tostring(safeW) .. "px stays split with single-line Wishlist Row 2")
		end
		ns.ArmoryUI.SetMode("upgrades")
		ns.ArmoryUI.Layout(1180, 660)

		-- R2.3b: Slot selection updates selRing without running full updatePaperDoll/updateCharacterStats
		if app.ui and app.ui.armoryView then
			app.ui.armoryView:Show()
			r2Hooks.state.paperDollDirty = false
			local prevUHM = _G.UnitHealthMax
			local prevGID = _G.GetInventoryItemID
			local statCalls, dollCalls = 0, 0
			_G.UnitHealthMax = function(...) statCalls = statCalls + 1; return prevUHM and prevUHM(...) or 3200 end
			_G.GetInventoryItemID = function(...) dollCalls = dollCalls + 1; return prevGID and prevGID(...) or nil end
			ns.ArmoryUI.SelectSlot(1)
			check(r2Hooks.slotButtons[1].selRing:IsShown() == true, "R2.3b: SelectSlot(1) shows Head selRing")
			ns.ArmoryUI.SelectSlot(5)
			check(r2Hooks.slotButtons[1].selRing:IsShown() == false and r2Hooks.slotButtons[5].selRing:IsShown() == true,
				"R2.3b: SelectSlot(5) moves selRing from Head to Chest")
			ns.ArmoryUI.SelectSlot(5)
			check(r2Hooks.slotButtons[5].selRing:IsShown() == false, "R2.3b: Re-clicking Chest clears selRing")
			check(statCalls == 0 and dollCalls == 0,
				string.format("R2.3b: Slot selection runs 0 updateCharacterStats (%d) and 0 full updatePaperDoll (%d)", statCalls, dollCalls))
			_G.UnitHealthMax = prevUHM
			_G.GetInventoryItemID = prevGID

			-- R2.3c: STAT_EVENTS and GET_ITEM_INFO_RECEIVED register in OnShow and unregister in OnHide
			local av = app.ui.armoryView
			av:Hide()
			check(av._events and not av._events.UNIT_STATS and not av._events.GET_ITEM_INFO_RECEIVED,
				"R2.3c: OnHide unregisters STAT_EVENTS and GET_ITEM_INFO_RECEIVED")
			av:Show()
			check(av._events and av._events.UNIT_STATS == true and av._events.GET_ITEM_INFO_RECEIVED == true,
				"R2.3c: OnShow re-registers STAT_EVENTS and GET_ITEM_INFO_RECEIVED")
		end
	end

	-- R2.2a: ArmoryDB async/sync commit race (FinishBrowseScan mid-commitMinMapAsync) + partial-only mid-commit epoch bump
	do
		local freshNS = { ArmoryData = ArmoryData, DetectActiveEconomy = function() return "R2-Race" end }
		local freshDBChunk = assert(loadfile(testsDir .. "../ArmoryDB.lua"))
		freshDBChunk("MerchantMaster", freshNS)
		local freshDBMod = freshNS.ArmoryDB
		local queued = {}
		local prevTimer = _G.C_Timer
		local prevCAH = _G.C_AuctionHouse
		local prevCombat = _G.InCombatLockdown
		local prevProf = _G.debugprofilestop
		local prevCF = _G.CreateFrame
		local repFrame = nil
		_G.CreateFrame = function()
			repFrame = {
				_scripts = {},
				_events = {},
				RegisterEvent = function(self, ev) self._events[ev] = true end,
				UnregisterEvent = function(self, ev) self._events[ev] = nil end,
				SetScript = function(self, name, fn) self._scripts[name] = fn end,
			}
			return repFrame
		end
		_G.C_Timer = { After = function(_, fn) queued[#queued + 1] = fn end }
		_G.InCombatLockdown = function() return false end
		_G.debugprofilestop = nil

		local raceDB = {
			armoryMinPrices = { ["R2-Race"] = { ["10025"] = "80000:1:" .. tostring(W1_DAY) } },
			armoryMeta = { ["R2-Race"] = { completeSeq = 1, lastScanAt = W1_NOW - 60, isPartial = false } },
			armoryWishlist = {},
		}
		freshDBMod.Init(raceDB)
		freshDBMod.InstallPassiveReplicateListener()

		-- Build >260 valid non-suffix equipment IDs so commitMinMapAsync takes >=2 chunks (COMMIT_CHUNK_SIZE=250)
		local allItems = ArmoryData.GetAllItems()
		local equipIDs = {}
		for id in pairs(allItems) do
			if id ~= 10025 and not ArmoryData.GetItemSuffixPool(id) then
				equipIDs[#equipIDs + 1] = id
				if #equipIDs >= 320 then break end
			end
		end
		table.sort(equipIDs)
		_G.C_AuctionHouse = {
			GetNumReplicateItems = function() return #equipIDs end,
			GetReplicateItemInfo = function(idx)
				local id = equipIDs[idx + 1]
				return "Item", 0, 1, 2, false, 40, 0, 1000, 1000, 120000 + idx, 0, nil, nil, nil, nil, nil, id
			end,
			GetReplicateItemLink = function(idx)
				local id = equipIDs[idx + 1]
				return "|Hitem:" .. tostring(id) .. "|h[Item]|h"
			end,
		}
		local epochBefore = freshDBMod.GetPricesEpoch("R2-Race")
		repFrame._scripts.OnEvent(repFrame, "AUCTION_HOUSE_SHOW")
		repFrame._scripts.OnEvent(repFrame, "REPLICATE_ITEM_LIST_UPDATE")
		local midCommitHit = false
		local guard = 0
		while #queued > 0 and guard < 40 do
			guard = guard + 1
			table.remove(queued, 1)()
			local cnt = 0
			for _ in pairs(raceDB.armoryMinPrices["R2-Race"]) do cnt = cnt + 1 end
			if cnt > 10 then
				midCommitHit = true
				break
			end
		end
		check(midCommitHit, "R2.2a: Replicate entered commitMinMapAsync chunk 1")
		check(freshDBMod.GetPricesEpoch("R2-Race") == epochBefore,
			"R2.2a: Non-partial commitMinMapAsync does NOT bump pricesEpoch mid-commit before finalize")

		-- Now run synchronous FinishBrowseScan mid-async-commit
		freshDBMod.BeginScanSession("R2-Race")
		freshDBMod.IngestBrowseBatch({
			{ itemID = 10025, itemKey = { itemID = 10025, itemLevel = 0, itemSuffix = 0 }, minPrice = 77777 },
		}, "R2-Race")
		freshDBMod.FinishBrowseScan("R2-Race", false)

		-- Drain any stale queued async callbacks: must all be cancelled no-ops!
		local staleDrain = 0
		while #queued > 0 and staleDrain < 40 do
			staleDrain = staleDrain + 1
			table.remove(queued, 1)()
		end
		local remainCnt = 0
		for _ in pairs(raceDB.armoryMinPrices["R2-Race"]) do remainCnt = remainCnt + 1 end
		local p10025, live10025 = freshDBMod.GetPrice("10025", "R2-Race")
		check(remainCnt == 1 and p10025 == 77777 and live10025 == true,
			"R2.2a: Sync FinishBrowseScan rolls back mid-flight async commit and cancels stale chunks (remain="
				.. tostring(remainCnt) .. ", p=" .. tostring(p10025) .. ")")

		_G.C_Timer = prevTimer
		_G.C_AuctionHouse = prevCAH
		_G.InCombatLockdown = prevCombat
		_G.debugprofilestop = prevProf
		_G.CreateFrame = prevCF
	end

	-- R2.2b: ArmoryEngine seenSeq == completeSeq (not >=) & prefers live price over cheaper stale price
	do
		local r2DB = {
			armoryMinPrices = {
				["R2-Live"] = {
					-- Stale cheap entry (seq 1) vs live pricier entry (seq 2) collapsing to canonical 10025 (ilvl 55)
					["10025"] = "40000:1:" .. tostring(W1_DAY),
					["10025:55:0"] = "90000:2:" .. tostring(W1_DAY),
					-- Orphaned future entry (seq 5 > completeSeq 2) must NOT be treated as live!
					["10026"] = "60000:5:" .. tostring(W1_DAY),
				},
			},
			armoryMeta = { ["R2-Live"] = { completeSeq = 2, lastScanAt = W1_NOW, isPartial = false } },
			armoryWishlist = {},
		}
		ArmoryDB.Init(r2DB)
		local cat = ArmoryEngine.BuildCatalog({
			school = "shadow",
			econKey = "R2-Live",
			playerClass = "WARLOCK",
			playerLevel = 60,
			wearScope = "all",
			equipped = { slots = {}, totalPower = 0, totalBase = 0, totalSchool = 0 },
		})
		local row10025, row10026 = nil, nil
		for _, r in ipairs(cat.rows or {}) do
			if r.itemID == 10025 and (r.suffixID or 0) == 0 then row10025 = r end
			if r.itemID == 10026 and (r.suffixID or 0) == 0 then row10026 = r end
		end
		check(row10025 ~= nil and row10025.ahPrice == 90000 and row10025.isLive == true,
			"R2.2b: ArmoryEngine prefers live AH price (90000) over cheaper stale price (40000)")
		check(row10026 ~= nil and row10026.isLive == false,
			"R2.2b: ArmoryEngine treats seenSeq > completeSeq (5 > 2) as isLive=false (== not >=)")
	end

	-- R2.3a: ArmoryEngine filterSortCache hits for default upgradesOnly=true + minLv/maxLv without colliding
	do
		local synthRows = {}
		for i = 1, 80 do
			local slotID = (i % 2 == 0) and 1 or 5
			synthRows[i] = {
				key = "synth:" .. i,
				itemID = 800000 + i,
				name = "Synth Upgrade " .. i,
				kind = "ah",
				slotIDs = { slotID },
				targetSlotID = slotID,
				reqLv = (i <= 40) and 35 or 55,
				totalPower = 20 + i,
				delta = (i % 3 == 0) and -5 or (10 + i),
				costCopper = 50000 + i * 100,
				ahPrice = 50000 + i * 100,
				classID = 4,
				subClassID = 1,
				equipLoc = (slotID == 1) and "INVTYPE_HEAD" or "INVTYPE_CHEST",
			}
		end
		local upg1 = ArmoryEngine.FilterAndSort(synthRows, {
			mode = "upgrades", school = "shadow", upgradesOnly = true, minLv = 1, maxLv = 60, wearScope = "all",
		})
		-- Mutate a middle row's delta WITHOUT changing first/last/len/epoch; a cache HIT returns cached rows!
		local savedDelta = synthRows[15].delta
		synthRows[15].delta = -999
		local upg2 = ArmoryEngine.FilterAndSort(synthRows, {
			mode = "upgrades", school = "shadow", upgradesOnly = true, minLv = 1, maxLv = 60, wearScope = "all",
		})
		check(#upg2 == #upg1 and #upg1 > 0,
			"R2.3a: Default Upgrades filter (upgradesOnly=true, minLv=1, maxLv=60) populates and hits filterSortCache")
		-- Slot filtering also hits the cached upgradesOnly+minLv/maxLv slice
		local upgSlot1 = ArmoryEngine.FilterAndSort(synthRows, {
			mode = "upgrades", school = "shadow", upgradesOnly = true, minLv = 1, maxLv = 60, slot = 1, wearScope = "all",
		})
		check(#upgSlot1 > 0 and #upgSlot1 < #upg1,
			"R2.3a: Slot filter slices cached upgradesOnly+level base cleanly")
		-- Distinct maxLv=40 must NOT collide with cached maxLv=60
		synthRows[15].delta = savedDelta
		local upgLv40 = ArmoryEngine.FilterAndSort(synthRows, {
			mode = "upgrades", school = "shadow", upgradesOnly = true, minLv = 1, maxLv = 40, wearScope = "all",
		})
		check(#upgLv40 > 0 and #upgLv40 < #upg1,
			"R2.3a: minLv/maxLv in modeCacheKey prevents level-range cache collisions")
		ArmoryEngine.InvalidateFilterCache(synthRows)
	end

	-- R2.4: Verified dead code removed & GetItemSuffixPool / EnsureLoadedStep preserved
	check(ArmoryData.BUILD == nil, "R2.4: Dead ArmoryData.BUILD removed")
	check(ArmoryData.EnsureSetsLoaded == nil and ArmoryData.EnsureEnchantsLoaded == nil,
		"R2.4: Dead ArmoryData.EnsureSetsLoaded / EnsureEnchantsLoaded removed")
	check(type(ArmoryData.EnsureLoadedStep) == "function" and type(ArmoryData.GetItemSuffixPool) == "function",
		"R2.4: Public contracts ArmoryData.EnsureLoadedStep and GetItemSuffixPool preserved")

	-- C3 #16.3 & #20: BuildCatalogAsync defers onDone to next C_Timer.After(0) frame + Invalidate guard + ns.ResolveEconKey
	do
		local prevTimer = _G.C_Timer
		local q = {}
		_G.C_Timer = {
			After = function(_, fn) q[#q + 1] = fn end,
			NewTimer = prevTimer and prevTimer.NewTimer,
		}
		local doneTick, finalProgTick, tick = 0, 0, 0
		local doneCat = nil
		ArmoryEngine.BuildCatalogAsync({
			wearScope = "able",
			schoolKey = "shadow",
			playerClass = "WARLOCK",
			playerLevel = 60,
			econKey = testEcon,
			charKey = testChar,
		}, function(res)
			doneTick = tick
			doneCat = res
		end, function(pct, phase)
			if phase == "done" and pct == 1 then
				finalProgTick = tick
			end
		end)
		while #q > 0 and tick < 500 do
			tick = tick + 1
			table.remove(q, 1)()
		end
		check(doneCat ~= nil and finalProgTick > 0 and doneTick == finalProgTick + 1,
			string.format("C3 #16.3: BuildCatalogAsync defers onDone to next frame (finalBuildTick=%d, doneTick=%d)",
				finalProgTick, doneTick))

		-- Invalidate() before deferred onDone tick suppresses stale callback
		local staleDone = false
		local sawFinalProg = false
		ArmoryEngine.BuildCatalogAsync({
			wearScope = "able",
			schoolKey = "shadow",
			playerClass = "WARLOCK",
			playerLevel = 60,
			econKey = testEcon,
			charKey = testChar,
		}, function()
			staleDone = true
		end, function(pct, phase)
			if phase == "done" and pct == 1 then
				sawFinalProg = true
				ArmoryEngine.Invalidate()
			end
		end)
		local guard = 0
		while #q > 0 and guard < 500 do
			guard = guard + 1
			table.remove(q, 1)()
		end
		_G.C_Timer = prevTimer
		check(sawFinalProg and not staleDone,
			"C3 #16.3: ArmoryEngine.Invalidate() suppresses deferred BuildCatalogAsync onDone callback")

		-- #20 resolveActiveEconKey delegates to ns.ResolveEconKey when ctx.econKey omitted
		local origRes = ns.ResolveEconKey
		local resCalled = false
		ns.ResolveEconKey = function()
			resCalled = true
			return testEcon
		end
		local catViaShared = ArmoryEngine.BuildCatalog({
			wearScope = "able",
			schoolKey = "shadow",
			playerClass = "WARLOCK",
			playerLevel = 60,
			charKey = testChar,
		})
		ns.ResolveEconKey = origRes
		check(resCalled and catViaShared and catViaShared.summary and catViaShared.summary.econKey == testEcon,
			"C3 #20: ArmoryEngine delegates to ns.ResolveEconKey when ctx.econKey is omitted")
	end

	-- Phase-1 P0 Regressions: AH-017, AH-018, AH-019, AH-020
	do
		local ui = ns.ArmoryUI
		local th = ui and ui._test
		local st = th and th.state
		check(ui ~= nil and st ~= nil, "AH-017..020: ArmoryUI test state available")

		-- AH-019: Unified charKey (<Econ>-<Realm>-<FullName>) across ArmoryDB, ArmoryEngine, UI_Armory + no pre-login caching
		do
			local origAppCK = ns.app and ns.app.charKey
			local origUnitName = _G.UnitName
			local origRealm = _G.GetRealmName
			local origFullName = ns.GetPlayerFullName
			local origHost = st.host
			local origLatest = st.latest
			local origCachedCK = st.cachedCharKey
			local origDetect = ns.DetectActiveEconomy

			if ns.app then ns.app.charKey = nil end
			ns.GetPlayerFullName = function() return "Aldric Vance" end
			_G.UnitName = function() return "Aldric" end
			_G.GetRealmName = function() return "Forever" end
			ns.DetectActiveEconomy = function() return "Normal-Alliance" end
			st.host = {}
			st.latest = nil
			st.cachedCharKey = nil

			local dbCK = ArmoryDB.ResolveCharKey(nil)
			local dynKey = "Normal-Alliance-Forever-Aldric Vance"
			check(dbCK == dynKey, "AH-019: ArmoryDB.ResolveCharKey fallback uses <Econ>-<Realm>-<FullName> (got '" .. tostring(dbCK) .. "')")

			-- Dynamic ctx.getCharKey takes precedence
			local dynCtx = { getCharKey = function() return "Hardcore-Horde-Forever-Thrall" end }
			check(ArmoryDB.ResolveCharKey(dynCtx) == "Hardcore-Horde-Forever-Thrall",
				"AH-019: ArmoryDB.ResolveCharKey honors ctx.getCharKey()")

			-- Pre-login fallback in UI_Armory must NOT latch into S.cachedCharKey
			ui.Refresh({})
			check(st.cachedCharKey == nil, "AH-019: Pre-login fallback does not cache into S.cachedCharKey")

			-- Once getCharKey returns authoritative post-login key, UI_Armory adopts it
			st.host = { getCharKey = function() return "Normal-Horde-Forever-PostLogin" end }
			ui.Refresh({})
			check(st.cachedCharKey == "Normal-Horde-Forever-PostLogin",
				"AH-019: Authoritative ctx.getCharKey() updates S.cachedCharKey cleanly")

			ns.DetectActiveEconomy = origDetect
			ns.GetPlayerFullName = origFullName
			_G.UnitName = origUnitName
			_G.GetRealmName = origRealm
			if ns.app then ns.app.charKey = origAppCK end
			st.host = origHost
			st.latest = origLatest
			st.cachedCharKey = origCachedCK
		end

		-- AH-017: Saved armorySchool & armoryColumns survive pre-ADDON_LOADED init once DB + charKey arrive
		do
			local origSchool = st.school
			local origLoadedKey = st.schoolLoadedKey
			local origUserSet = st.schoolUserSet
			local origAppliedDB = st.appliedColDB
			local origAppliedSchool = st.appliedSchool
			local origCachedCK = st.cachedCharKey
			local origHost = st.host
			local origLatest = st.latest

			local postLoginDB = {
				armorySchool = { ["Normal-Horde-Forever-ReloadChar"] = "frost" },
				armoryColumns = { order = { "name", "costCopper", "ilvl" }, hidden = { ilvl = true } },
			}
			-- Simulate pre-ADDON_LOADED latched state from .toc load time
			st.school = "shadow"
			st.appliedSchool = "shadow"
			st.schoolLoadedKey = nil
			st.schoolUserSet = false
			st.appliedColDB = nil
			st.cachedCharKey = nil
			st.host = { getCharKey = function() return "Normal-Horde-Forever-ReloadChar" end }
			st.latest = nil

			ui.ReloadSavedPrefs(postLoginDB, "Normal-Horde-Forever-ReloadChar")
			check(st.school == "frost" and st.schoolLoadedKey == "Normal-Horde-Forever-ReloadChar",
				"AH-017: ReloadSavedPrefs restores saved db.armorySchool[charKey] ('frost'), got '" .. tostring(st.school) .. "'")
			check(st.appliedColDB == postLoginDB,
				"AH-017: ReloadSavedPrefs applies saved db.armoryColumns once DB transitions nil -> table")
			local ilvlVisible = false
			for _, col in ipairs((st.tbl and st.tbl.columns) or {}) do
				if col.key == "ilvl" then ilvlVisible = true end
			end
			check(not ilvlVisible, "AH-017: Saved hidden column 'ilvl' stays hidden after post-ADDON_LOADED apply")

			-- Explicit SetSchool sets schoolUserSet so subsequent Refresh keeps user selection
			local origMMDB = _G.MerchantMasterDB
			_G.MerchantMasterDB = postLoginDB
			ui.SetSchool("fire")
			check(st.school == "fire" and st.schoolUserSet == true and postLoginDB.armorySchool["Normal-Horde-Forever-ReloadChar"] == "fire",
				"AH-017: A.SetSchool persists school and latches schoolUserSet=true")

			_G.MerchantMasterDB = origMMDB
			st.school = origSchool
			st.schoolLoadedKey = origLoadedKey
			st.schoolUserSet = origUserSet
			st.appliedColDB = origAppliedDB
			st.appliedSchool = origAppliedSchool
			st.cachedCharKey = origCachedCK
			st.host = origHost
			st.latest = origLatest
		end

		-- AH-018: SetIncludeEnchants clears setRowsCache; GET_ITEM_INFO_RECEIVED failure clears requestedLiveStatIDs; pendingItemInfoIDs preserved across OnHide -> OnShow; scheduleDeferredPrune fires OnChange
		do
			st.setRowsCache = { sig = "stale", bySlot = { all = {} } }
			ui.SetIncludeEnchants(false)
			check(st.setRowsCache == nil, "AH-018: A.SetIncludeEnchants clears S.setRowsCache")
			ui.SetIncludeEnchants(true)

			-- Failure clears requestedLiveStatIDs so item can be retried
			local av = ui.GetView()
			av:Show()
			local origHostActive = st.host and st.host.isActive
			local origLatestActive = st.latest and st.latest.isActive
			local isAct = true
			st.host = st.host or {}
			st.host.isActive = function() return isAct end
			if st.latest then st.latest.isActive = function() return isAct end end
			st.requestedItemIDs[994411] = true
			st.requestedLiveStatIDs[994411] = true
			av._scripts.OnEvent(av, "GET_ITEM_INFO_RECEIVED", 994411, false)
			check(st.requestedLiveStatIDs[994411] == nil and st.requestedItemIDs[994411] == nil,
				"AH-018: GET_ITEM_INFO_RECEIVED(id, false) clears requestedLiveStatIDs & requestedItemIDs")

			-- Hide during 0.2s debounce keeps pendingItemInfoIDs and flushes on OnShow
			local prevT = _G.C_Timer
			local q18 = {}
			_G.C_Timer = { After = function(_, fn) q18[#q18 + 1] = fn end }
			st.pendingItemInfoIDs = {}
			st.itemInfoPending = false
			st.requestedItemIDs[994412] = true
			av._scripts.OnEvent(av, "GET_ITEM_INFO_RECEIVED", 994412, true)
			check(st.pendingItemInfoIDs[994412] == true, "AH-018: GET_ITEM_INFO_RECEIVED queues 994412 in pendingItemInfoIDs")
			isAct = false
			av:Hide()
			while #q18 > 0 do table.remove(q18, 1)() end
			check(st.pendingItemInfoIDs[994412] == true,
				"AH-018: Debounce firing while hidden preserves S.pendingItemInfoIDs instead of dropping it")
			isAct = true
			av:Show()
			check(next(st.pendingItemInfoIDs) == nil,
				"AH-018: Re-showing Armory flushes preserved S.pendingItemInfoIDs on OnShow")
			_G.C_Timer = prevT
			st.host.isActive = origHostActive
			if st.latest then st.latest.isActive = origLatestActive end

			-- ArmoryDB scheduleDeferredPrune fires OnChange when entries are deleted
			local p18DB = {
				armoryMinPrices = { ["P18-Prune"] = { ["10025:0:0"] = "5000:1:10" } },
				armoryMeta = { ["P18-Prune"] = { completeSeq = 1, lastScanAt = W1_NOW - 60, isPartial = false } },
				armoryWishlist = {},
			}
			ArmoryDB.Init(p18DB)
			local changeCalls = 0
			local unsub = ArmoryDB.RegisterOnChange(function(ek)
				if ek == "P18-Prune" then changeCalls = changeCalls + 1 end
			end)
			local prevT2 = _G.C_Timer
			local qPrune = {}
			_G.C_Timer = { After = function(_, fn) qPrune[#qPrune + 1] = fn end }
			ArmoryDB.BeginScanSession("P18-Prune")
			ArmoryDB.IngestBrowseBatch({ { itemKey = { itemID = 10026, itemLevel = 0, itemSuffix = 0 }, minPrice = 9000 } }, "P18-Prune")
			ArmoryDB.FinishBrowseScan("P18-Prune", false)
			local callsBeforePrune = changeCalls
			local guard = 0
			while #qPrune > 0 and guard < 100 do
				guard = guard + 1
				table.remove(qPrune, 1)()
			end
			_G.C_Timer = prevT2
			if unsub then unsub() end
			check(p18DB.armoryMinPrices["P18-Prune"]["10025:0:0"] == nil and changeCalls > callsBeforePrune,
				"AH-018: scheduleDeferredPrune calls fireOnChange(econ) after deleting >14d stale entries")
			ArmoryDB.Init(testDB)
		end

		-- AH-020: Replicate drain filters unrelated GET_ITEM_INFO_RECEIVED and never downgrades full drain to isPartial=true
		do
			local repFrame20 = nil
			for _, f in ipairs(createdFrames) do
				if f._events and f._events.REPLICATE_ITEM_LIST_UPDATE then repFrame20 = f; break end
			end
			check(repFrame20 ~= nil, "AH-020: Found ArmoryDB passive replicate frame")
			if repFrame20 then
				local p20DB = {
					armoryMinPrices = { ["P20-Rep"] = { ["873:0:0"] = "50000:1:" .. tostring(math.floor(W1_NOW / 86400)) } },
					armoryMeta = { ["P20-Rep"] = { completeSeq = 1, lastScanAt = W1_NOW - 60, isPartial = false } },
					armoryWishlist = {},
				}
				ArmoryDB.Init(p20DB)
				local prevCah = _G.C_AuctionHouse
				local prevDet = ns.DetectActiveEconomy
				local prevCur = ns.CurrentEconomyInfo
				local prevT = _G.C_Timer
				local prevGetTime = _G.GetTime
				local prevCItem = _G.C_Item
				local prevAdPool = ns.ArmoryData and ns.ArmoryData.GetItemSuffixPool

				local simClock = 100.0
				_G.GetTime = function() return simClock end
				local wasPanelShown20 = app.panel and app.panel:IsShown()
				if wasPanelShown20 then app.panel:Hide() end
				ns.DetectActiveEconomy = function() return "P20-Rep" end
				ns.CurrentEconomyInfo = nil
				local q20 = {}
				_G.C_Timer = { After = function(delay, fn) q20[#q20 + 1] = { d = delay, fn = fn } end }
				_G.C_Item = { RequestLoadItemDataByID = function() end }
				-- Item 873 = Staff of Jordan (fixed), Item 10025 = forced random-suffix item that never resolves its link
				ns.ArmoryData.GetItemSuffixPool = function(id)
					if id == 10025 then return { 1 } end
					return prevAdPool and prevAdPool(id) or nil
				end
				local repCalls = 0
				_G.C_AuctionHouse = {
					GetNumReplicateItems = function() repCalls = repCalls + 1; return 2 end,
					GetReplicateItemInfo = function(idx)
						if idx == 0 then return nil, nil, 1, nil, nil, nil, nil, nil, nil, 120000, nil, nil, nil, nil, nil, nil, 873 end
						return nil, nil, 1, nil, nil, nil, nil, nil, nil, 80000, nil, nil, nil, nil, nil, nil, 10025
					end,
					GetReplicateItemLink = function(idx)
						if idx == 0 then return "|cffa335ee|Hitem:873::::::::|h[Staff of Jordan]|h|r" end
						return nil -- stays unresolved
					end,
				}

				repFrame20._scripts.OnEvent(repFrame20, "AUCTION_HOUSE_SHOW")
				repFrame20._scripts.OnEvent(repFrame20, "REPLICATE_ITEM_LIST_UPDATE")
				-- Drain step() until awaitPendingLinks registers GET_ITEM_INFO_RECEIVED
				local stepGuard = 0
				while #q20 > 0 and stepGuard < 20 do
					local entry = q20[1]
					if entry.d > 0 then break end
					table.remove(q20, 1)
					stepGuard = stepGuard + 1
					entry.fn()
				end
				-- Fire 15 unrelated GET_ITEM_INFO_RECEIVED events -> must NOT queue resolvePending or prematurely expire at ticks>=12
				local beforeUnrel = #q20
				for k = 1, 15 do
					repFrame20._scripts.OnEvent(repFrame20, "GET_ITEM_INFO_RECEIVED", 995000 + k, true)
				end
				check(#q20 == beforeUnrel,
					"AH-020: 15 unrelated GET_ITEM_INFO_RECEIVED events are filtered out (timers=" .. tostring(#q20) .. ")")

				-- Advance to deadline and drain all remaining timers
				simClock = 106.0
				local dGuard = 0
				while #q20 > 0 and dGuard < 200 do
					dGuard = dGuard + 1
					table.remove(q20, 1).fn()
				end
				local m20 = ArmoryDB.GetScanMeta("P20-Rep")
				local p873 = ArmoryDB.GetPrice("873:0:0", "P20-Rep")
				check(m20.isPartial == true and m20.completeSeq == 1 and m20.unresolvedCount == 1,
					string.format("AH-020/P0-4: Unresolved suffix keeps replicate scan partial and completeSeq unadvanced (isPartial=%s, completeSeq=%s, unresolved=%s)",
						tostring(m20.isPartial), tostring(m20.completeSeq), tostring(m20.unresolvedCount)))
				check(p873 == 50000,
					"AH-020/P0-4: Partial same-day replicate retains lower existing min (50000, got " .. tostring(p873) .. ")")

				-- Now resolve 10025 link and re-run replicate: complete scan advances completeSeq=2, updates 873 -> 120000, and caches lastReplicateSig
				_G.C_AuctionHouse.GetReplicateItemLink = function(idx)
					if idx == 0 then return "|cffa335ee|Hitem:873::::::::|h[Staff of Jordan]|h|r" end
					return "|cff1eff00|Hitem:10025::::::::|h[Shadoweave Mask]|h|r"
				end
				repFrame20._scripts.OnEvent(repFrame20, "REPLICATE_ITEM_LIST_UPDATE")
				local dGuard2 = 0
				while #q20 > 0 and dGuard2 < 200 do
					dGuard2 = dGuard2 + 1
					table.remove(q20, 1).fn()
				end
				local m20Done = ArmoryDB.GetScanMeta("P20-Rep")
				local p873Done = ArmoryDB.GetPrice("873:0:0", "P20-Rep")
				check(m20Done.isPartial == false and m20Done.completeSeq == 2 and m20Done.unresolvedCount == 0,
					string.format("AH-020: Resolved full replicate scan advances completeSeq=2 (isPartial=%s, completeSeq=%s, unresolved=%s)",
						tostring(m20Done.isPartial), tostring(m20Done.completeSeq), tostring(m20Done.unresolvedCount)))
				check(p873Done == 120000,
					"AH-020: Complete replicate scan updates 873 to 120000 (got " .. tostring(p873Done) .. ")")

				-- Second identical REPLICATE_ITEM_LIST_UPDATE hits saved lastReplicateSig without re-draining
				local qBeforeDup = #q20
				repFrame20._scripts.OnEvent(repFrame20, "REPLICATE_ITEM_LIST_UPDATE")
				check(#q20 == qBeforeDup, "AH-020: Identical replicate scan skipped via saved lastReplicateSig")

				ns.ArmoryData.GetItemSuffixPool = prevAdPool
				_G.C_Item = prevCItem
				_G.GetTime = prevGetTime
				_G.C_Timer = prevT
				ns.CurrentEconomyInfo = prevCur
				ns.DetectActiveEconomy = prevDet
				if wasPanelShown20 then app.panel:Show() end
				_G.C_AuctionHouse = prevCah
				ArmoryDB.Init(testDB)
			end
		end

		-- AH-032: Cancel superseded Armory async catalog builds, strip statless q<=1 items, reject q==0 in ArmoryDB
		do
			-- (a) Statless q<=1 non-pool/non-set/non-recipe items omitted from ArmoryData while recipe/q>=2 kept
			check(ArmoryData.GetItem(40) == nil and ArmoryData.GetItem(43) == nil and ArmoryData.GetItem(85) == nil,
				"AH-032: Statless q<=1 vendor trash (40/43/85) stripped from ArmoryData")
			check(ArmoryData.GetItem(2302) ~= nil and ArmoryData.GetItem(10025) ~= nil,
				"AH-032: Craftable q<=1 recipe (2302) and q>=2 gear (10025) retained in ArmoryData")
			local allAD32 = ArmoryData.GetAllItems() or {}
			local badStatlessQ0 = 0
			for id32, rec32 in pairs(allAD32) do
				if (rec32.q or 0) == 0
					and (not rec32.stats or next(rec32.stats) == nil)
					and (not rec32.useText or rec32.useText == "")
					and (rec32.dynFlags or 0) == 0
					and (rec32.setID or 0) == 0
					and not ArmoryData.GetItemSuffixPool(id32) then
					badStatlessQ0 = badStatlessQ0 + 1
				end
			end
			check(badStatlessQ0 == 0, "AH-032: Zero statless q==0 items left in ArmoryData, got " .. tostring(badStatlessQ0))

			-- (b) ArmoryDB rejects q==0 items (even those with dps stats like 1411 Withered Staff)
			local q0Rec = ArmoryData.GetItem(1411)
			check(q0Rec ~= nil and q0Rec.q == 0, "AH-032: 1411 Withered Staff is q==0 in ArmoryData")
			local q0DB = { armoryMinPrices = {}, armoryMeta = {}, armoryWishlist = {} }
			ArmoryDB.Init(q0DB)
			local ingestedQ0 = ArmoryDB.IngestBrowseBatch({
				{ itemID = 1411, minPrice = 5000 },
				{ itemID = 10025, minPrice = 95000 },
			}, "P32-Econ")
			check(ingestedQ0 == 1 and ArmoryDB.GetPrice("1411", "P32-Econ") == nil and ArmoryDB.GetPrice("10025", "P32-Econ") == 95000,
				"AH-032: ArmoryDB rejects q==0 item (1411) while tracking q>=2 item (10025), ingested=" .. tostring(ingestedQ0))

			-- (b2) Stripped/unloaded q<=1 grey/white items rejected in fallback via qualityHint, C_Item.GetItemQualityByID, or grey/white link (with 0 GetItemInfo calls)
			local prevInst32 = _G.GetItemInfoInstant
			local prevCItem32 = _G.C_Item
			_G.GetItemInfoInstant = function(id)
				if id == 40 or id == 998140 or id == 998142 or id == 998143 then return id, "Armor", "Cloth", "INVTYPE_FEET", 132540, 4, 1 end
				return prevInst32 and prevInst32(id) or nil
			end
			_G.C_Item = {
				GetItemInfoInstant = _G.GetItemInfoInstant,
				GetItemQualityByID = function(id)
					if id == 40 then return 0 end
					if id == 998143 then return 1 end
					return nil
				end,
			}
			local ingFallback32 = ArmoryDB.IngestBrowseBatch({
				{ itemID = 40, minPrice = 100, quality = 0 },
				{ itemID = 40, minPrice = 120 }, -- nil qualityHint -> C_Item.GetItemQualityByID q==0 rejects
				{ itemID = 998142, minPrice = 200, quality = 1 }, -- qualityHint q==1 rejects
				{ itemID = 998143, minPrice = 250 }, -- nil qualityHint -> C_Item.GetItemQualityByID q==1 rejects
				{ itemID = 998140, minPrice = 7500, quality = 2 }, -- uncatalogued green -> tracked
			}, "P32-Econ")
			local okRepQ0 = ArmoryDB.IngestReplicateRow("|cff9d9d9d|Hitem:40::::::::|h[Recruit's Boots]|h|r", 150, nil, "P32-Econ", 0)
			local okRepLinkQ0 = ArmoryDB.IngestReplicateRow("|cff9d9d9d|Hitem:998141::::::::|h[Junk]|h|r", 150, nil, "P32-Econ")
			local okRepQ1 = ArmoryDB.IngestReplicateRow("|cffffffff|Hitem:998142::::::::|h[Common Shirt]|h|r", 200, nil, "P32-Econ", 1)
			local okRepLinkQ1 = ArmoryDB.IngestReplicateRow("|cffffffff|Hitem:998144::::::::|h[White Boots]|h|r", 250, nil, "P32-Econ")
			_G.GetItemInfoInstant = prevInst32
			_G.C_Item = prevCItem32
			check(ingFallback32 == 1 and ArmoryDB.GetPrice("40", "P32-Econ") == nil
				and ArmoryDB.GetPrice("998142", "P32-Econ") == nil and ArmoryDB.GetPrice("998143", "P32-Econ") == nil
				and ArmoryDB.GetPrice("998140", "P32-Econ") == 7500
				and okRepQ0 == false and okRepLinkQ0 == false and okRepQ1 == false and okRepLinkQ1 == false,
				"AH-032: Stripped/uncatalogued q<=1 grey/white items rejected in Step 4 fallback (qualityHint + GetItemQualityByID + grey/white link) while q==2 tracks")
			ArmoryDB.Init(testDB)

			-- (c) UI_Armory calls ArmoryEngine.Invalidate() whenever catalogBuildToken is invalidated/cancelled
			if ns.UI_Armory and type(ns.UI_Armory.Invalidate) == "function" then
				local invCalls = 0
				local origEngInv = ArmoryEngine.Invalidate
				ArmoryEngine.Invalidate = function(...)
					invCalls = invCalls + 1
					return origEngInv(...)
				end
				ns.UI_Armory.Invalidate()
				ArmoryEngine.Invalidate = origEngInv
				check(invCalls == 1, "AH-032: UI_Armory.Invalidate cancels active engine async build via ArmoryEngine.Invalidate (calls=" .. tostring(invCalls) .. ")")
			end
		end

		-- Phase 3 regressions: AH-043 (melee OH 50% DPS, dual-slot delta projection, uncatalogued enchant power, crafted-BoE Craft / AH)
		-- and AH-044 (FALLBACK_SUBCLASSES/empty-slot enchants, suffix wishlist isolation, cross-econ pricing, negative allowClass, expertise key,
		-- suffix stat IDs [46,51,52,54,55,56], decimal %, comma green enchants, dodge/parry/block %, enchantStats sum, fallback AP/RAP, 2567 spi=22, cloak sub=5)
		do
			-- AH-043a: Melee Off-Hand DPS uses 50% penalty (dps * 7) vs Main-Hand (dps * 14)
			local mhPwr = ArmoryEngine.ComputeSchoolPower({ dps = 40 }, "melee", "INVTYPE_WEAPON", 7, false)
			local oh1HPwr = ArmoryEngine.ComputeSchoolPower({ dps = 40 }, "melee", "INVTYPE_WEAPON", 7, true)
			local ohLocPwr = ArmoryEngine.ComputeSchoolPower({ dps = 40 }, "melee", "INVTYPE_WEAPONOFFHAND", 7)
			check(mhPwr.totalPower == 560 and oh1HPwr.totalPower == 280 and ohLocPwr.totalPower == 280,
				string.format("AH-043a: Melee MH=560 (40*14), OH 1H=280 (40*7), INVTYPE_WEAPONOFFHAND=280 (got %s/%s/%s)",
					tostring(mhPwr.totalPower), tostring(oh1HPwr.totalPower), tostring(ohLocPwr.totalPower)))

			-- ReadEquippedGear("melee") applies 50% OH penalty on Slot 17 1H weapon & Slot 17 +5 Weapon Damage enchant
			local prevGIL43 = _G.GetInventoryItemLink
			local prevGIT43 = _G.GetInventoryItemTexture
			local prevCItem43 = _G.C_Item
			local prevGII43 = _G.GetItemInfo
			local origDataGetItem43 = ArmoryData.GetItem
			ArmoryData.GetItem = function(id)
				if id == 994301 then
					return { id = 994301, name = "Test 40DPS 1H", q = 3, ilvl = 60, reqLv = 60, cid = 2, sub = 7, equipLoc = "INVTYPE_WEAPON", stats = { dps = 40 } }
				end
				return origDataGetItem43(id)
			end
			_G.GetInventoryItemLink = function(u, slot)
				if u == "player" and slot == 16 then return "|cff0070dd|Hitem:994301:1897:0:0:0:0:0:0:60|h[Test 40DPS 1H]|h|r" end
				if u == "player" and slot == 17 then return "|cff0070dd|Hitem:994301:1897:0:0:0:0:0:0:60|h[Test 40DPS 1H]|h|r" end
				return nil
			end
			_G.GetInventoryItemTexture = function(u, slot)
				if u == "player" and (slot == 16 or slot == 17) then return 135274 end
				return nil
			end
			local eqMelee43 = ArmoryEngine.ReadEquippedGear("melee", "WARRIOR")
			ArmoryData.GetItem = origDataGetItem43
			_G.GetInventoryItemLink = prevGIL43
			_G.GetInventoryItemTexture = prevGIT43
			_G.C_Item = prevCItem43
			_G.GetItemInfo = prevGII43
			check(eqMelee43.slots[16].totalPower == 560 and eqMelee43.slots[17].totalPower == 280
				and eqMelee43.slots[16].enchantPower == 28 and eqMelee43.slots[17].enchantPower == 14,
				string.format("AH-043a: ReadEquippedGear melee s16=%s(ench=%s) s17=%s(ench=%s)",
					tostring(eqMelee43.slots[16].totalPower), tostring(eqMelee43.slots[16].enchantPower),
					tostring(eqMelee43.slots[17].totalPower), tostring(eqMelee43.slots[17].enchantPower)))
			local d2hVsDW = ArmoryEngine.ComputeUpgradeDelta({ equipLoc = "INVTYPE_2HWEAPON", stats = { dps = 60 }, itemID = 994302 }, eqMelee43, "melee", { includeEnchants = false })
			check(d2hVsDW and d2hVsDW.delta == 0,
				"AH-043a: 60-DPS 2H (840) vs 40-DPS MH (560) + 40-DPS OH (280) yields delta==0, got " .. tostring(d2hVsDW and d2hVsDW.delta))
			local d1hWeaker = ArmoryEngine.ComputeUpgradeDelta({ equipLoc = "INVTYPE_WEAPON", stats = { dps = 35 }, itemID = 994303 }, eqMelee43, "melee", { classFile = "WARRIOR", playerLevel = 60, includeEnchants = false })
			check(d1hWeaker and d1hWeaker.delta < 0,
				"AH-043a: 35-DPS 1H vs dual 40-DPS 1Hs is negative (not false +210 OH upgrade), got delta=" .. tostring(d1hWeaker and d1hWeaker.delta))

			-- Slot 17 weapon damage enchant in BuildEnchantRows uses 50% OH scaling
			local ench17Melee = ArmoryEngine.BuildEnchantRows(17, "melee", eqMelee43, { econKey = testEcon, playerClass = "WARRIOR" })
			local found1897 = nil
			for _, er in ipairs(ench17Melee) do
				if er.enchantID == 1897 then found1897 = er; break end
			end
			check(found1897 ~= nil and found1897.totalPower == 14 and found1897.delta == 0,
				string.format("AH-043a: Slot 17 +5 Weapon Damage enchant scores 14 (delta=0 vs worn 1897), got total=%s delta=%s",
					tostring(found1897 and found1897.totalPower), tostring(found1897 and found1897.delta)))

			-- AH-043b: Dual-slot selection delta projection in FilterAndSort without mutating catalog rows
			local eqDual = {
				schoolKey = "shadow",
				classFile = "WARLOCK",
				slots = {
					[11] = { itemID = 50101, name = "Strong Ring", totalPower = 30, enchantID = 0, equipLoc = "INVTYPE_FINGER" },
					[12] = { itemID = 50102, name = "Weak Ring",   totalPower = 10, enchantID = 0, equipLoc = "INVTYPE_FINGER" },
				},
			}
			local ringRow = {
				key = "50103", variantKey = "50103", baseKey = "50103", itemID = 50103, suffixID = 0,
				name = "Mid Ring", equipLoc = "INVTYPE_FINGER", slotIDs = { 11, 12 }, kind = "ah",
				totalPower = 20, basePower = 20, schoolPower = 0, delta = 10, targetSlotID = 12,
				replacedName = "Weak Ring", enchantLoss = false, replacedBasePower = 10, replacedEnchantPower = 0,
				costCopper = 10000, costPerPower = 500, reqLv = 60, ilvl = 60, stats = { sp = 20 },
			}
			local proj11 = ArmoryEngine.FilterAndSort({ ringRow }, { mode = "upgrades", slot = 11, equipped = eqDual, upgradesOnly = false })
			local proj11Upg = ArmoryEngine.FilterAndSort({ ringRow }, { mode = "upgrades", slot = 11, equipped = eqDual, upgradesOnly = true })
			local proj12Upg = ArmoryEngine.FilterAndSort({ ringRow }, { mode = "upgrades", slot = 12, equipped = eqDual, upgradesOnly = true })
			check(#proj11 == 1 and proj11[1].delta == -10 and proj11[1].targetSlotID == 11 and proj11[1].replacedName == "Strong Ring"
				and #proj11Upg == 0 and #proj12Upg == 1 and proj12Upg[1].delta == 10 and ringRow.delta == 10,
				string.format("AH-043b: Dual-slot projection sets slot11 delta=-10 (orig unchanged=10), upgradesOnly filters slot11 out"))

			-- AH-043c: BuildEnchantRows reuses wornSlot.enchantPower / enchantStats for uncatalogued Tier-c enchants
			local eqTierC = {
				schoolKey = "shadow",
				classFile = "WARLOCK",
				slots = {
					[1] = {
						itemID = 10025, name = "Shadoweave Mask", equipLoc = "INVTYPE_HEAD", classID = 4, subClassID = 1,
						enchantID = 88888, enchantName = "+28 Shadow Power", enchantStats = { shadow = 28 }, enchantPower = 28,
					},
				},
			}
			local headEnchRows = ArmoryEngine.BuildEnchantRows(1, "shadow", eqTierC, { econKey = testEcon, playerClass = "WARLOCK" })
			local arcanumFocus = nil
			for _, er in ipairs(headEnchRows) do
				if er.enchantID == 2544 then arcanumFocus = er; break end -- +8 SP
			end
			check(arcanumFocus ~= nil and arcanumFocus.totalPower == 8 and arcanumFocus.delta == -20,
				"AH-043c: Uncatalogued Tier-c +28 Shadow enchant prevents +8 SP Arcanum from showing +8 upgrade (got delta=" .. tostring(arcanumFocus and arcanumFocus.delta) .. ")")

			-- AH-043d: Crafted BoE with existing AH listing updates costCopper/costPerPower/costSource="Craft / AH" when craftCost < ahPrice
			local origRecUC43 = ns.GetReagentUnitCost
			ns.GetReagentUnitCost = function() return 100, "Test", false end
			ArmoryDB.IngestBrowseBatch({ { itemID = 10025, minPrice = 500000 } }, testEcon) -- 50g AH vs cheap craft
			local cat43d = ArmoryEngine.BuildCatalog({ econKey = testEcon, schoolKey = "shadow", playerClass = "WARLOCK" })
			ns.GetReagentUnitCost = origRecUC43
			local row10025 = nil
			for _, r in ipairs(cat43d.rows or {}) do
				if r.itemID == 10025 and r.suffixID == 0 then row10025 = r; break end
			end
			check(row10025 ~= nil and row10025.kind == "ah" and row10025.craftCost ~= nil
				and row10025.craftCost < row10025.ahPrice
				and row10025.costCopper == row10025.craftCost
				and row10025.costSource == "Craft / AH"
				and row10025.altRecipe ~= nil and (row10025.altRecipeSpellID or 0) > 0,
				string.format("AH-043d: Crafted BoE on AH updates costCopper=%s costSource=%s altRecipeSpellID=%s",
					tostring(row10025 and row10025.costCopper), tostring(row10025 and row10025.costSource),
					tostring(row10025 and row10025.altRecipeSpellID)))

			-- UI_Armory surfaces altRecipe / altRecipeSpellID in actions & tooltip
			local th43 = ns.ArmoryUI and ns.ArmoryUI._test
			if type(th43) == "table" and row10025 then
				if type(th43.actionKindForRow) == "function" then
					local ak, al = th43.actionKindForRow(row10025)
					check(ak == "recipe" and al == "View Recipe",
						"AH-043d: UI_Armory actionKindForRow returns 'recipe'/'View Recipe' on Craft / AH row with altRecipe, got " .. tostring(ak) .. "/" .. tostring(al))
				end
				if type(th43.showRowTooltip) == "function" and _G.GameTooltip then
					local tipLines43 = {}
					local origAddDbl43 = _G.GameTooltip.AddDoubleLine
					_G.GameTooltip.AddDoubleLine = function(self, l, r, ...)
						tipLines43[#tipLines43 + 1] = tostring(l) .. "=" .. tostring(r)
						if origAddDbl43 then return origAddDbl43(self, l, r, ...) end
					end
					th43.showRowTooltip(th43.table and th43.table.frame or UIParent, row10025)
					_G.GameTooltip.AddDoubleLine = origAddDbl43
					local sawAltTip = false
					for _, ln in ipairs(tipLines43) do
						if ln:find("Craft Alternative", 1, true) then sawAltTip = true; break end
					end
					check(sawAltTip, "AH-043d: UI_Armory showRowTooltip surfaces 'Craft Alternative' for altRecipe/altRecipeSpellID")
				end
				if type(th43.isWishlisted) == "function" then
					local savedWS43 = th43.state and th43.state.wishSet
					local savedWSChar43 = th43.state and th43.state.wishSetChar
					if th43.state then
						th43.state.wishSet = { ["10025"] = true }
						th43.state.wishSetChar = nil
						-- Ensure H.ensureWishSet uses our active charKey
						local ck = (ns.ArmoryDB and ns.ArmoryDB.ResolveCharKey and ns.ArmoryDB.ResolveCharKey(th43.state.latest or th43.state.host)) or ""
						th43.state.wishSetChar = ck
					end
					local baseW = th43.isWishlisted({ key = "10025", variantKey = "10025", baseKey = "10025", suffixID = 0 })
					local sfxW = th43.isWishlisted({ key = "10025:60:14300", variantKey = "10025:60:14300", baseKey = "10025", suffixID = 14300 })
					if th43.state then
						th43.state.wishSet = savedWS43
						th43.state.wishSetChar = savedWSChar43
					end
					check(baseW == true and sfxW == false,
						"AH-044b: UI_Armory H.isWishlisted matches baseKey for suffixID==0 only, not suffixID~=0")
				end
			end

			-- AH-044a: FALLBACK_SUBCLASSES + empty Slot 16/17/18 class proficiency gating
			local ench1HOnly = ArmoryData.GetEnchantsForSlot("INVTYPE_WEAPON", 2, nil)
			local has2HOnlyIn1H = false
			for _, e in ipairs(ench1HOnly) do
				if e.enchantID == 1896 or e.enchantID == 7662 then has2HOnlyIn1H = true end
			end
			check(not has2HOnlyIn1H, "AH-044a: FALLBACK_SUBCLASSES.INVTYPE_WEAPON excludes 2H-only enchants (1896/7662)")

			local rogue16 = ArmoryEngine.BuildEnchantRows(16, "melee", { slots = {} }, { econKey = testEcon, playerClass = "ROGUE" })
			local rogueHas2H = false
			for _, er in ipairs(rogue16) do
				if er.enchantID == 1896 or er.enchantID == 7662 then rogueHas2H = true end
			end
			check(not rogueHas2H, "AH-044a: Empty Slot 16 for Rogue excludes 2H-only weapon enchants")

			local mage17 = ArmoryEngine.BuildEnchantRows(17, "frost", { slots = {} }, { econKey = testEcon, playerClass = "MAGE" })
			local mageHasShieldOrMelee = false
			for _, er in ipairs(mage17) do
				if er.enchantID == 7663 or er.enchantID == 1900 then mageHasShieldOrMelee = true end
			end
			check(#mage17 > 0 and not mageHasShieldOrMelee,
				"AH-044a: Empty Slot 17 for Mage excludes Shield & Melee Weapon enchants (got " .. tostring(#mage17) .. " holdable enchants)")

			local mage18 = ArmoryEngine.BuildEnchantRows(18, "frost", { slots = {} }, { econKey = testEcon, playerClass = "MAGE" })
			local hunter18 = ArmoryEngine.BuildEnchantRows(18, "ranged", { slots = {} }, { econKey = testEcon, playerClass = "HUNTER" })
			check(#mage18 == 0 and #hunter18 > 0,
				string.format("AH-044a: Empty Slot 18 excludes Scopes for Mage (got %d) and includes Scopes for Hunter (got %d)", #mage18, #hunter18))

			-- AH-044b: Suffix wishlist isolation (starring base item does not star sfxID ~= 0 variants)
			local baseRowW = { key = "10025", variantKey = "10025", baseKey = "10025", itemID = 10025, suffixID = 0, totalPower = 24 }
			local sfxRowW  = { key = "10025:60:14300", variantKey = "10025:60:14300", baseKey = "10025", itemID = 10025, suffixID = 14300, totalPower = 10 }
			local wlFilterRes = ArmoryEngine.FilterAndSort({ baseRowW, sfxRowW }, { mode = "wishlist", wishlist = { ["10025"] = true } })
			check(#wlFilterRes == 1 and wlFilterRes[1].suffixID == 0,
				"AH-044b: Starring baseKey does not match sfxID ~= 0 variant in FilterAndSort wishlist mode")
			local wlSfxRes = ArmoryEngine.FilterAndSort({ baseRowW, sfxRowW }, { mode = "wishlist", wishlist = { ["10025:60:14300:roll"] = true } })
			check(#wlSfxRes == 1 and wlSfxRes[1].suffixID == 14300,
				"AH-044b: Starring variant :roll key matches only that specific suffix variant")

			-- AH-044c: Cross-economy price plumbing in BuildEnchantRows, computeRecipeCraftCost, and BuildCrateRows
			local origCan44 = ns.GetCanonicalItemPrice
			local origReag44 = ns.GetReagentUnitCost
			local origCrate44 = ns.BuildCrateRows
			local seenCanEcon, seenReagEcon, seenCrateEcon = nil, nil, nil
			ns.GetCanonicalItemPrice = function(id, ek)
				if ek == "CrossEcon-44" then
					seenCanEcon = ek
					return { price = 77777, source = "CrossEcon" }
				end
				return origCan44 and origCan44(id, ek)
			end
			ns.GetReagentUnitCost = function(id, ek)
				if ek == "CrossEcon-44" then
					seenReagEcon = ek
					return 500, "CrossEcon", false
				end
				return origReag44 and origReag44(id, ek)
			end
			ns.BuildCrateRows = function(opts)
				if type(opts) == "table" and (opts.econKey == "CrossEcon-44" or opts.econOverride == "CrossEcon-44") then
					seenCrateEcon = opts.econKey or opts.econOverride
				end
				return origCrate44 and origCrate44(opts)
			end
			local _ = ArmoryEngine.BuildEnchantRows(9, "shadow", { slots = {} }, { econKey = "CrossEcon-44", playerClass = "WARLOCK" })
			local _ = ArmoryEngine.BuildCatalog({ econKey = "CrossEcon-44", schoolKey = "shadow", playerClass = "WARLOCK" })
			ns.GetCanonicalItemPrice = origCan44
			ns.GetReagentUnitCost = origReag44
			ns.BuildCrateRows = origCrate44
			check(seenCanEcon == "CrossEcon-44" and seenReagEcon == "CrossEcon-44" and seenCrateEcon == "CrossEcon-44",
				string.format("AH-044c: econKey forwarded to GetCanonicalItemPrice=%s, GetReagentUnitCost=%s, BuildCrateRows=%s",
					tostring(seenCanEcon), tostring(seenReagEcon), tostring(seenCrateEcon)))

			-- AH-044d: Negative allowClass < -1 bitmask (21563 Don Rodrigo's Band, allowClass = -1136)
			local drb = ArmoryData.GetItem(21563)
			check(drb ~= nil and drb.allowClass == -1136
				and ArmoryEngine.IsClassAble(drb, "MAGE") == true
				and ArmoryEngine.IsClassAble(drb, "PRIEST") == true
				and ArmoryEngine.IsClassAble(drb, "WARLOCK") == true
				and ArmoryEngine.IsClassAble(drb, "WARRIOR") == false
				and ArmoryEngine.IsClassAble(drb, "ROGUE") == false
				and ArmoryEngine.IsClassAble(drb, "HUNTER") == false
				and ArmoryEngine.IsClassAble(drb, "PALADIN") == false
				and ArmoryEngine.IsClassAble(drb, "SHAMAN") == false
				and ArmoryEngine.IsClassAble(drb, "DRUID") == false,
				"AH-044d: Signed negative allowClass=-1136 on 21563 Don Rodrigo's Band allows Priest/Mage/Warlock only")

			-- AH-044e: Standardize expertise key (no 2x double count when merging API + DB2)
			local prevCItem44e = _G.C_Item
			_G.C_Item = {
				GetItemStats = function() return { ITEM_MOD_EXPERTISE_RATING_SHORT = 10 } end,
				IsItemDataCachedByID = function() return true end,
			}
			local parsedExp = ArmoryEngine.ParseItemStats("item:994401", 994401, 0, 60, false)
			_G.C_Item = prevCItem44e
			check(parsedExp and parsedExp.stats and parsedExp.stats.expertise == 10 and parsedExp.stats.exp == nil,
				"AH-044e: ParseItemStats writes canonical 'expertise' key (not 'exp')")
			local subExp = ArmoryEngine.GetRowSubstats({ stats = { expertise = 10, exp = 10 } })
			check(subExp:find("1% Exp", 1, true) ~= nil and subExp:find("2% Exp", 1, true) == nil,
				"AH-044e: GetRowSubstats never double-counts expertise + exp (got '" .. tostring(subExp) .. "')")

			-- AH-044f: Suffix stat IDs [46,51,52,54,55,56], decimal %, comma green enchants, dodge/parry/block %, enchantStats sum, fallback AP/RAP, 2567 spi=22, cloak sub=5
			local regSfx = ArmoryData.GetSuffixStats(10025, 14317, 60) -- of Regeneration (stat 46 -> hp5)
			local fireResSfx = ArmoryData.GetSuffixStats(10025, 14345, 60) -- of Fire Resistance (stat 51 -> fireRes)
			local arcResSfx = ArmoryData.GetSuffixStats(10025, 14344, 60) -- of Arcane Resistance (stat 56 -> arcaneRes)
			check(type(regSfx) == "table" and (regSfx.hp5 or 0) > 0
				and type(fireResSfx) == "table" and (fireResSfx.fireRes or 0) > 0
				and type(arcResSfx) == "table" and (arcResSfx.arcaneRes or 0) > 0,
				"AH-044f: STAT_ID_TO_KEY maps [46]=hp5 and [51,52,54,55,56]=*Res in GetSuffixStats")
			local subAvoid = ArmoryEngine.GetRowSubstats({ stats = { dodge = 12, parry = 15, block = 10, hp5 = 4, fireRes = 15 } })
			check(subAvoid:find("1% Dodge", 1, true) ~= nil
				and subAvoid:find("1% Parry", 1, true) ~= nil
				and subAvoid:find("2% Block", 1, true) ~= nil
				and subAvoid:find("+4 HP5", 1, true) ~= nil
				and subAvoid:find("+15 Fire Res", 1, true) ~= nil,
				"AH-044f: formatSubstats formats dodge/parry/block as % and prints hp5/Res (got '" .. tostring(subAvoid) .. "')")

			-- Decimal % in tooltip parsing + comma-separated green enchant lines
			local prevScanTip44 = _G.MerchantMasterArmoryScanTooltip
			local prevTipLines44 = {}
			for li = 1, 6 do
				prevTipLines44[li] = _G["MerchantMasterArmoryScanTooltipTextLeft" .. tostring(li)]
			end
			local decLines = {
				{ text = "Test Forever Ring", r = 0.0, g = 0.44, b = 0.87 },
				{ text = "Equip: Improves your chance to get a critical strike with spells by 1.5%.", r = 0.0, g = 1.0, b = 0.0 },
				{ text = "Healing Spells +16, Damage Spells +6", r = 0.0, g = 1.0, b = 0.0 },
			}
			_G.MerchantMasterArmoryScanTooltip = {
				GetName = function() return "MerchantMasterArmoryScanTooltip" end,
				SetOwner = function() end,
				ClearLines = function() end,
				SetHyperlink = function() end,
				SetInventoryItem = function() end,
				NumLines = function() return #decLines end,
			}
			for li, ldef in ipairs(decLines) do
				_G["MerchantMasterArmoryScanTooltipTextLeft" .. tostring(li)] = {
					GetText = function() return ldef.text end,
					GetTextColor = function() return ldef.r, ldef.g, ldef.b end,
				}
			end
			local decParsed = ArmoryEngine.ParseItemStats("item:994499:0:0:0:0:0:0:0:60", 994499, 0, 60, true)
			check(decParsed and decParsed.stats and math.abs((decParsed.stats.crit or 0) - 21) < 1e-4,
				"AH-044f: parseTooltipLine captures decimal % (1.5% crit * 14 = 21, got " .. tostring(decParsed and decParsed.stats and decParsed.stats.crit) .. ")")

			-- Comma-separated green enchant line in scanInventoryEnchantTooltip via ReadEquippedGear
			local prevGIL44 = _G.GetInventoryItemLink
			_G.GetInventoryItemLink = function(u, slot)
				if u == "player" and slot == 9 then return "|cff1eff00|Hitem:14087:88999:0:0:0:0:0:0:60|h[Beaded Cuffs]|h|r" end
				return nil
			end
			local eqComma = ArmoryEngine.ReadEquippedGear("all_sp", "PRIEST")
			_G.GetInventoryItemLink = prevGIL44
			_G.MerchantMasterArmoryScanTooltip = prevScanTip44
			for li = 1, 6 do
				_G["MerchantMasterArmoryScanTooltipTextLeft" .. tostring(li)] = prevTipLines44[li]
			end
			check(eqComma and eqComma.slots[9] and eqComma.slots[9].enchantStats
				and eqComma.slots[9].enchantStats.sp == 6 and eqComma.slots[9].enchantStats.heal == 16,
				"AH-044f: scanInventoryEnchantTooltip splits comma-separated green enchants (sp=6, heal=16)")

			-- sumEquippedGearStats includes slot.enchantStats + fallback AP/RAP includes gear.ap & class str/agi multipliers
			local prevUStat, prevUAP, prevURAP, prevUCls = _G.UnitStat, _G.UnitAttackPower, _G.UnitRangedAttackPower, _G.UnitClass
			_G.UnitStat = nil; _G.UnitAttackPower = nil; _G.UnitRangedAttackPower = nil
			_G.UnitClass = function() return "Hunter", "HUNTER", 3 end
			local fbEq44 = {
				classFile = "HUNTER",
				slots = {
					[1] = { itemID = 10025, stats = { ap = 30, agi = 10, str = 6 }, enchantStats = { ap = 12, agi = 5 } },
				},
			}
			local fbHunt = ArmoryEngine.ReadCharacterStats("ranged", fbEq44)
			_G.UnitClass = function() return "Warrior", "WARRIOR", 1 end
			fbEq44.classFile = "WARRIOR"
			local fbWar = ArmoryEngine.ReadCharacterStats("melee", fbEq44)
			_G.UnitStat, _G.UnitAttackPower, _G.UnitRangedAttackPower, _G.UnitClass = prevUStat, prevUAP, prevURAP, prevUCls
			-- hasLive=true (health/power APIs present) -> base=0; str=6, agi=10+5=15, gear.ap=30+12=42
			-- Hunter: melee AP = 42 + 6*1 + 15*1 = 63; RAP = 42 + 0 + 15*2 = 72
			-- Warrior: melee AP = 42 + 6*2 + 15*0 = 54
			check(fbHunt and fbHunt.attributes.agi.total == 15
				and fbHunt.combat.attackPower == 63 and fbHunt.combat.rangedAttackPower == 72
				and fbWar and fbWar.combat.attackPower == 54,
				string.format("AH-044f: Fallback stats sum enchantStats + Hunter AP=63/RAP=72 & Warrior AP=54 (got agi=%s hAP=%s hRAP=%s wAP=%s)",
					tostring(fbHunt and fbHunt.attributes.agi.total),
					tostring(fbHunt and fbHunt.combat.attackPower),
					tostring(fbHunt and fbHunt.combat.rangedAttackPower),
					tostring(fbWar and fbWar.combat.attackPower)))

			-- FALLBACK_ENCHANTS[2567] spi=22 & cloak sub==5 allows all 19 cloak enchants
			local origGetEnch44 = ArmoryData.GetEnchantByID
			ArmoryData.GetEnchantByID = function() return nil end
			local prevGIL2567 = _G.GetInventoryItemLink
			_G.GetInventoryItemLink = function(u, slot)
				if u == "player" and slot == 16 then return "|cff0070dd|Hitem:15109:2567:0:0:0:0:0:0:60|h[Staff of Soran'ruk]|h|r" end
				return nil
			end
			local eq2567 = ArmoryEngine.ReadEquippedGear("all_sp", "PRIEST")
			ArmoryData.GetEnchantByID = origGetEnch44
			_G.GetInventoryItemLink = prevGIL2567
			check(eq2567 and eq2567.slots[16] and eq2567.slots[16].enchantStats and eq2567.slots[16].enchantStats.spi == 22,
				"AH-044f: FALLBACK_ENCHANTS[2567] sets spi=22 (got " .. tostring(eq2567 and eq2567.slots[16] and eq2567.slots[16].enchantStats and eq2567.slots[16].enchantStats.spi) .. ")")

			local cloakSub5 = ArmoryData.GetEnchantsForSlot("INVTYPE_CLOAK", 4, 5)
			local cloakSub1 = ArmoryData.GetEnchantsForSlot("INVTYPE_CLOAK", 4, 1)
			check(#cloakSub5 == #cloakSub1 and #cloakSub5 >= 17,
				string.format("AH-044f: Cloak sub==5 matches all %d cloak enchants (sub==1 has %d)", #cloakSub5, #cloakSub1))

			-- =================================================================================
			-- Phase 5 Regression Suite: AH-062, AH-063, AH-064
			-- =================================================================================

			-- AH-062: Zero dead sets in ArmoryData.GetSets() & unconditional checkedCount == 0 rejection in BuildSetRows
			local allSets62 = ArmoryData.GetSets()
			local setCount62, missingRefCount62 = 0, 0
			for _, sRec in pairs(allSets62) do
				setCount62 = setCount62 + 1
				check(type(sRec.items) == "table" and #sRec.items > 0, "AH-062: Set " .. tostring(sRec.setID) .. " has >= 1 item")
				for _, pid in ipairs(sRec.items) do
					if ArmoryData.GetItem(pid) == nil then
						missingRefCount62 = missingRefCount62 + 1
					end
				end
			end
			check(setCount62 == 211 and missingRefCount62 == 0,
				string.format("AH-062: ArmoryData.RAW_SETS has 211 live sets and 0 missing item refs (got sets=%d, missing=%d)", setCount62, missingRefCount62))
			local origGetSets62 = ArmoryData.GetSets
			ArmoryData.GetSets = function()
				return {
					[99991] = { setID = 99991, name = "Ghost SoD Set", items = { 9999901, 9999902 }, bonuses = { { threshold = 2, spellID = 1, text = "+10 SP" } } },
					[41] = origGetSets62()[41],
				}
			end
			local setsAll62 = ArmoryEngine.BuildSetRows("melee", { slots = {} }, { wearScope = "all", playerClass = "WARRIOR", econKey = testEcon })
			local setsAble62 = ArmoryEngine.BuildSetRows("melee", { slots = {} }, { wearScope = "able", playerClass = "WARRIOR", econKey = testEcon })
			ArmoryData.GetSets = origGetSets62
			check(#setsAll62 == 1 and setsAll62[1].setID == 41 and #setsAble62 == 1 and setsAble62[1].setID == 41,
				string.format("AH-062: BuildSetRows rejects checkedCount==0 sets unconditionally under wearScope='all' and 'able' (got all=%d, able=%d)", #setsAll62, #setsAble62))

			-- AH-063(b): INVTYPE_RANGEDRIGHT subClassID labels & unified EQUIPLOC_LABELS
			check(ArmoryEngine.GetSlotLabel("INVTYPE_RANGEDRIGHT", 19) == "Wand"
				and ArmoryEngine.GetSlotLabel("INVTYPE_RANGEDRIGHT", 3) == "Gun"
				and ArmoryEngine.GetSlotLabel("INVTYPE_RANGEDRIGHT", 18) == "Crossbow"
				and ArmoryEngine.GetSlotLabel("INVTYPE_SHOULDER") == "Shldr"
				and ArmoryEngine.GetSlotLabel("INVTYPE_WEAPONMAINHAND") == "MH"
				and ArmoryEngine.GetSlotLabel("INVTYPE_WEAPONOFFHAND") == "OH"
				and ArmoryEngine.GetSlotLabel("INVTYPE_HOLDABLE") == "OH",
				"AH-063b: ArmoryEngine.GetSlotLabel distinguishes Wand/Gun/Crossbow and uses unified Shldr/MH/OH")
			check(tHooks.slotLabelForRow({ equipLoc = "INVTYPE_RANGEDRIGHT", subClassID = 19 }) == "Wand"
				and tHooks.slotLabelForRow({ equipLoc = "INVTYPE_RANGEDRIGHT", subClassID = 3 }) == "Gun"
				and tHooks.slotLabelForRow({ equipLoc = "INVTYPE_RANGEDRIGHT", subClassID = 18 }) == "Crossbow"
				and tHooks.slotLabelForRow({ equipLoc = "INVTYPE_SHOULDER" }) == "Shldr",
				"AH-063b: UI_Armory slotLabelForRow matches ArmoryEngine.GetSlotLabel for Wand/Gun/Crossbow/Shldr")

			-- AH-063(a): Wearable Now passes ownedItemIDs & equipped in filterOpts
			local prevMode63 = tHooks.state.mode
			local prevWS63 = tHooks.state.wearScope
			local prevSlot63 = tHooks.state.selectedSlotID
			local prevEnch63 = tHooks.state.enchantSlotID
			local prevFilterAndSort = ArmoryEngine.FilterAndSort
			local capturedFilterOpts63 = nil
			ArmoryEngine.FilterAndSort = function(rowsArg, fOpts, sOpts)
				capturedFilterOpts63 = fOpts
				return prevFilterAndSort(rowsArg, fOpts, sOpts)
			end
			app.panel:Show()
			app.setTab("armory")
			tHooks.state.enchantSlotID = nil
			tHooks.state.bisSubMode = "items"
			app.armoryProvider.SetMode("bis")
			app.armoryProvider.SetWearScope("now")
			local ownedCtx63 = app.buildArmoryContext()
			ownedCtx63.getOwnedCounts = function() return { [14136] = 1 } end
			app.armoryProvider.Refresh(ownedCtx63)
			ArmoryEngine.FilterAndSort = prevFilterAndSort
			check(type(capturedFilterOpts63) == "table"
				and type(capturedFilterOpts63.equipped) == "table"
				and type(capturedFilterOpts63.ownedItemIDs) == "table"
				and capturedFilterOpts63.ownedItemIDs[14136] == true,
				"AH-063a: applyFiltersAndRender passes equipped and ownedItemIDs (14136=true) into FilterAndSort under wearScope='now'")

			-- Verify Analytics.Inventory snapshot also populates resolveOwnedItemIDs
			local prevLed63 = _G.MerchantMasterLedgerDB
			local prevStoreDB63 = ns.Analytics and ns.Analytics.Store and ns.Analytics.Store.db
			local fakeLedger63 = { inventory = { [testChar] = { bags = { [18407] = 1 } } } }
			_G.MerchantMasterLedgerDB = fakeLedger63
			if ns.Analytics and ns.Analytics.Store then ns.Analytics.Store.db = fakeLedger63 end
			local resolvedAn63 = tHooks.resolveOwnedItemIDs({ charKey = testChar, econKey = testEcon })
			_G.MerchantMasterLedgerDB = prevLed63
			if ns.Analytics and ns.Analytics.Store then ns.Analytics.Store.db = prevStoreDB63 end
			check(type(resolvedAn63) == "table" and resolvedAn63[18407] == true,
				"AH-063a: resolveOwnedItemIDs reads Analytics.Inventory current-char snapshot (18407=true)")

			-- AH-063(c): Column-header sort remapping keyed on currentSortModeKey()
			if tHooks.table and tHooks.table.headerBtnsByKey then
				local totBtn = tHooks.table.headerBtnsByKey.totalPower
				local costBtn = tHooks.table.headerBtnsByKey.costCopper
				local slotBtn = tHooks.table.headerBtnsByKey.slotLabel
				-- Sets mode: Total -> totalPower, Slot -> wornCount
				app.armoryProvider.SetMode("bis")
				if tHooks.bisSetsBtn and tHooks.bisSetsBtn._scripts and tHooks.bisSetsBtn._scripts.OnClick then
					tHooks.bisSetsBtn._scripts.OnClick(tHooks.bisSetsBtn)
				else
					tHooks.state.bisSubMode = "sets"
				end
				tHooks.state.enchantSlotID = nil
				if totBtn and totBtn._scripts and totBtn._scripts.OnClick then
					totBtn._scripts.OnClick(totBtn)
					check(tHooks.state.sortByMode.sets and tHooks.state.sortByMode.sets.col == "totalPower",
						"AH-063c: Gear Sets Total click sorts by totalPower (got " .. tostring(tHooks.state.sortByMode.sets and tHooks.state.sortByMode.sets.col) .. ")")
				end
				if slotBtn and slotBtn._scripts and slotBtn._scripts.OnClick then
					slotBtn._scripts.OnClick(slotBtn)
					check(tHooks.state.sortByMode.sets and tHooks.state.sortByMode.sets.col == "wornCount",
						"AH-063c: Gear Sets Slot click sorts by wornCount (got " .. tostring(tHooks.state.sortByMode.sets and tHooks.state.sortByMode.sets.col) .. ")")
				end
				-- Enchants entered from Sets/BiS/Cheap: Total -> totalPower, Min Cost -> costCopper, Slot -> slotLabel
				app.armoryProvider.SelectEnchantSlot(1)
				if totBtn and totBtn._scripts and totBtn._scripts.OnClick then
					totBtn._scripts.OnClick(totBtn)
					check(tHooks.state.sortByMode.enchants and tHooks.state.sortByMode.enchants.col == "totalPower",
						"AH-063c: Enchants (from Sets/BiS) Total click sorts by totalPower")
				end
				if slotBtn and slotBtn._scripts and slotBtn._scripts.OnClick then
					slotBtn._scripts.OnClick(slotBtn)
					check(tHooks.state.sortByMode.enchants and tHooks.state.sortByMode.enchants.col == "slotLabel",
						"AH-063c: Enchants (from Sets) Slot click sorts by slotLabel (not wornCount)")
				end
				tHooks.state.mode = "cheap"
				if costBtn and costBtn._scripts and costBtn._scripts.OnClick then
					costBtn._scripts.OnClick(costBtn)
					check(tHooks.state.sortByMode.enchants and tHooks.state.sortByMode.enchants.col == "costCopper",
						"AH-063c: Enchants (from Cheap) Min Cost click sorts by costCopper (not ahPrice)")
				end
				tHooks.state.enchantSlotID = nil
			end

			-- AH-063(d): Combat Stats summary bar renders role-aware cm.summaryMetrics
			local prevSchool63 = tHooks.state.school
			app.armoryProvider.SetSchool("healing")
			local healBarTxt = tostring(tHooks.combatStatsFs and tHooks.combatStatsFs:GetText() or "")
			check(healBarTxt:find("Heal", 1, true) ~= nil and healBarTxt:find("|cFFFFFFFF", 1, true) ~= nil,
				"AH-063d: combatStatsFs renders cm.summaryMetrics for healing (got '" .. healBarTxt .. "')")
			app.armoryProvider.SetSchool("ranged")
			local rapBarTxt = tostring(tHooks.combatStatsFs and tHooks.combatStatsFs:GetText() or "")
			check(rapBarTxt:find("RAP", 1, true) ~= nil,
				"AH-063d: combatStatsFs renders cm.summaryMetrics for ranged (got '" .. rapBarTxt .. "')")
			app.armoryProvider.SetSchool("tank")
			local tankBarTxt = tostring(tHooks.combatStatsFs and tHooks.combatStatsFs:GetText() or "")
			check(tankBarTxt:find("Def", 1, true) ~= nil,
				"AH-063d: combatStatsFs renders cm.summaryMetrics for tank (got '" .. tankBarTxt .. "')")
			app.armoryProvider.SetSchool(prevSchool63 or "shadow")

			-- AH-063(e): Slot 17 set filter keeps INVTYPE_WEAPON dual-wield sets (e.g. 41 Dal'Rend's Arms)
			app.armoryProvider.SetMode("bis")
			app.armoryProvider.SetWearScope("all")
			tHooks.state.bisSubMode = "sets"
			tHooks.state.enchantSlotID = nil
			tHooks.state.selectedSlotID = 17
			tHooks.state.setRowsCache = nil
			app.armoryProvider.Refresh(app.buildArmoryContext())
			local foundDalRend17 = false
			for _, sr in ipairs(tHooks.state.displayedRows or {}) do
				if sr.setID == 41 then foundDalRend17 = true; break end
			end
			check(foundDalRend17, "AH-063e: Slot 17 Gear Sets keeps INVTYPE_WEAPON dual-wield set 41 (Dal'Rend's Arms)")
			tHooks.state.selectedSlotID = prevSlot63
			tHooks.state.enchantSlotID = prevEnch63
			tHooks.state.mode = prevMode63 or "upgrades"
			tHooks.state.wearScope = prevWS63 or "able"

			-- AH-064(a): Special-case all_sp in showRowTooltip
			local prevGT64 = _G.GameTooltip
			local tipLines64 = {}
			_G.GameTooltip = {
				SetOwner = function() end,
				SetText = function() end,
				SetHyperlink = function() return false end,
				SetItemByID = function() return false end,
				AddLine = function(_, txt) tipLines64[#tipLines64 + 1] = tostring(txt) end,
				AddDoubleLine = function(_, l, r) tipLines64[#tipLines64 + 1] = tostring(l) .. "=" .. tostring(r) end,
				SetFrameStrata = function() end,
				SetFrameLevel = function() end,
				Show = function() end,
				Hide = function() end,
			}
			app.armoryProvider.SetSchool("all_sp")
			tHooks.showRowTooltip(tHooks.scanBtn, { name = "Test Staff", basePower = 10, schoolPower = 25, totalPower = 10, reqLv = 60, ilvl = 65 })
			_G.GameTooltip = prevGT64
			local foundAllSpLine64 = false
			for _, ln in ipairs(tipLines64) do
				if ln:find("10 Base SP (+25 Max School)", 1, true) ~= nil then
					foundAllSpLine64 = true
					break
				end
			end
			check(foundAllSpLine64, "AH-064a: showRowTooltip special-cases all_sp as '10 Base SP (+25 Max School)'")
			app.armoryProvider.SetSchool(prevSchool63 or "shadow")

			-- AH-064(b): scanAgePill hides when rightW < 680 & compact strip btnSz clamps to [12,28] without overlap
			app.armoryProvider.Layout(980, 620)
			check(tHooks.scanAgePill and tHooks.scanAgePill.frame and not tHooks.scanAgePill.frame:IsShown(),
				"AH-064b: scanAgePill hides when width=980 (rightW=640 < 680)")
			app.armoryProvider.Layout(1080, 620)
			check(tHooks.scanAgePill and tHooks.scanAgePill.frame and tHooks.scanAgePill.frame:IsShown(),
				"AH-064b: scanAgePill shows when width=1080 (rightW=740 >= 680)")
			app.armoryProvider.Layout(480, 620)
			local sbHead480 = tHooks.compactSlotButtons and tHooks.compactSlotButtons[1]
			local step480 = math.floor(math.max(200, 480 - 190) / 17)
			check(sbHead480 and sbHead480:GetWidth() >= 12 and sbHead480:GetWidth() <= step480,
				string.format("AH-064b: compact strip btnSz=%s fits inside step=%d at width=480 without collision",
					tostring(sbHead480 and sbHead480:GetWidth()), step480))
			app.armoryProvider.Layout(1080, 620)

			-- AH-064(c): C.COLUMNS[1].hint, cold ArmoryDB.GetScanMeta, and Light-mode popover pal.glassHover
			local nameColHint = tHooks.table and tHooks.table.columns and tHooks.table.columns[1] and tHooks.table.columns[1].hint or ""
			check(nameColHint:find("Right-click / Alt+Click opens Deep Analysis", 1, true) ~= nil,
				"AH-064c: C.COLUMNS[1].hint advertises 'Right-click / Alt+Click opens Deep Analysis'")

			local coldMetaDB = {
				armoryMinPrices = { ["Cold-Econ"] = { ["10025"] = "180000:1:" .. tostring(FIXED_DAY), ["10504:45:14340"] = "420000:1:" .. tostring(FIXED_DAY) } },
				armoryMeta = { ["Cold-Econ"] = { completeSeq = 1, lastScanAt = FIXED_TS, isPartial = false } },
			}
			local coldMetaEnv = { ArmoryData = ArmoryData }
			local loadDBChunk = assert(loadfile(testsDir .. "../ArmoryDB.lua"))
			loadDBChunk("MerchantMaster", coldMetaEnv)
			local prevColdDB = _G.MerchantMasterDB
			_G.MerchantMasterDB = coldMetaDB
			coldMetaEnv.ArmoryDB.Init(coldMetaDB)
			local coldMeta = coldMetaEnv.ArmoryDB.GetScanMeta("Cold-Econ")
			_G.MerchantMasterDB = prevColdDB
			check(coldMeta and coldMeta.uniqueItems == 2 and coldMeta.totalVariants == 2,
				string.format("AH-064c: Cold ArmoryDB.GetScanMeta builds base index and returns uniqueItems=2, totalVariants=2 (got %s/%s)",
					tostring(coldMeta and coldMeta.uniqueItems), tostring(coldMeta and coldMeta.totalVariants)))

			-- Light-mode popover highlight uses pal.glassHover (dark RGB, not hardcoded white)
			local prevModeTheme64 = Theme and Theme.GetMode and Theme.GetMode() or "dark"
			app.armoryProvider.ToggleColumnSettings(true)
			if Theme and Theme.SetMode then Theme.SetMode("light") end
			local pop64 = tHooks.colsPopover
			local r1Hov = pop64 and pop64.rows and pop64.rows[1] and pop64.rows[1].lblHov
			local hr, hg, hb = r1Hov and r1Hov._colorR, r1Hov and r1Hov._colorG, r1Hov and r1Hov._colorB
			if hr == nil and r1Hov and r1Hov._color then hr, hg, hb = r1Hov._color[1], r1Hov._color[2], r1Hov._color[3] end
			if Theme and Theme.SetMode then Theme.SetMode(prevModeTheme64) end
			app.armoryProvider.ToggleColumnSettings(false)
			check(r1Hov ~= nil and (hr == nil or hr < 0.5),
				string.format("AH-064c: Popover highlight themed via pal.glassHover in Light Mode (r=%s)", tostring(hr)))
		end
	end

	_G.time = prevW1Time
end

---------------------------------------------------------------------------------------------------
-- Phase 1 Equipment Flipper Storage, Suffix Helper, Depth Capture, Rollback, Prune & Bytecode Suite
---------------------------------------------------------------------------------------------------
do
	-- 1. Lua 5.1 Bytecode Audit: OP_SETGLOBAL == 0, maxLocals <= 180/200, maxUpvalues <= 52/60
	local function auditLua51Bytecode(filePath)
		local fn, err = loadfile(filePath)
		check(fn ~= nil, "EF-P1 Bytecode compile " .. filePath .. ": " .. tostring(err))
		local dump = string.dump(fn)
		check(dump:sub(1, 4) == "\27Lua" and dump:byte(5) == 0x51, "EF-P1 Lua 5.1 header for " .. filePath)
		local intSize = dump:byte(8)
		local sizeT = dump:byte(9)
		local instSize = dump:byte(10)
		local numSize = dump:byte(11)
		check(instSize == 4, "EF-P1 32-bit Lua 5.1 instructions for " .. filePath)
		local pos = 13

		local function readU8()
			local b = dump:byte(pos)
			pos = pos + 1
			return b
		end
		local function readInt(sz)
			local v = 0
			for i = 0, sz - 1 do
				v = v + dump:byte(pos + i) * (256 ^ i)
			end
			pos = pos + sz
			return v
		end
		local function skipStr()
			local len = readInt(sizeT)
			pos = pos + len
		end

		local maxLocals, maxUpvalues, setGlobalCount = 0, 0, 0
		local function readProto()
			skipStr()
			readInt(intSize)
			readInt(intSize)
			local nups = readU8()
			local numparams = readU8()
			readU8()
			readU8()
			if nups > maxUpvalues then maxUpvalues = nups end

			local codeN = readInt(intSize)
			for _ = 1, codeN do
				local op = dump:byte(pos) % 64
				if op == 7 then -- OP_SETGLOBAL
					setGlobalCount = setGlobalCount + 1
				end
				pos = pos + instSize
			end

			local constN = readInt(intSize)
			for _ = 1, constN do
				local t = readU8()
				if t == 1 then
					pos = pos + 1
				elseif t == 3 then
					pos = pos + numSize
				elseif t == 4 then
					skipStr()
				end
			end

			local subN = readInt(intSize)
			for _ = 1, subN do
				readProto()
			end

			local lineN = readInt(intSize)
			pos = pos + lineN * intSize

			local locN = readInt(intSize)
			local events = {}
			for _ = 1, locN do
				skipStr()
				local spc = readInt(intSize)
				local epc = readInt(intSize)
				events[#events + 1] = { pc = spc, d = 1 }
				events[#events + 1] = { pc = epc + 1, d = -1 }
			end
			table.sort(events, function(a, b)
				if a.pc ~= b.pc then return a.pc < b.pc end
				return a.d < b.d
			end)
			local cur = numparams
			if cur > maxLocals then maxLocals = cur end
			for i = 1, #events do
				cur = cur + events[i].d
				if cur > maxLocals then maxLocals = cur end
			end

			local upNameN = readInt(intSize)
			for _ = 1, upNameN do
				skipStr()
			end
		end

		readProto()
		return {
			maxLocals = maxLocals,
			maxUpvalues = maxUpvalues,
			setGlobalCount = setGlobalCount,
		}
	end

	local bcData = auditLua51Bytecode(testsDir .. "../ArmoryData.lua")
	local bcDB = auditLua51Bytecode(testsDir .. "../ArmoryDB.lua")
	check(bcData.setGlobalCount == 0, "EF-P1: ArmoryData.lua OP_SETGLOBAL == 0, got " .. tostring(bcData.setGlobalCount))
	check(bcDB.setGlobalCount == 0, "EF-P1: ArmoryDB.lua OP_SETGLOBAL == 0, got " .. tostring(bcDB.setGlobalCount))
	check(bcData.maxLocals <= 180 and bcData.maxUpvalues <= 52,
		string.format("EF-P1: ArmoryData.lua Lua 5.1 caps ok (locals=%d/200, upvalues=%d/60)", bcData.maxLocals, bcData.maxUpvalues))
	check(bcDB.maxLocals <= 180 and bcDB.maxUpvalues <= 52,
		string.format("EF-P1: ArmoryDB.lua Lua 5.1 caps ok (locals=%d/200, upvalues=%d/60)", bcDB.maxLocals, bcDB.maxUpvalues))

	-- 2. ArmoryData.GetCanonicalSuffixes(): lazy (IsLoaded() stays false), deduped, excludes 14454, copy-safe, no GetAllSuffixes
	do
		local freshNS = {}
		local dataChunk = assert(loadfile(testsDir .. "../ArmoryData.lua"))
		dataChunk("MerchantMaster", freshNS)
		local freshData = freshNS.ArmoryData
		check(freshData.IsLoaded() == false, "EF-P1: Fresh ArmoryData starts unloaded")
		check(freshData.GetAllSuffixes == nil, "EF-P1: ArmoryData.GetAllSuffixes must NOT exist")

		local list1 = freshData.GetCanonicalSuffixes()
		check(freshData.IsLoaded() == false,
			"EF-P1: GetCanonicalSuffixes() calls ONLY EnsureSuffixesLoaded(), keeping IsLoaded() == false")
		check(type(list1) == "table" and #list1 >= 45,
			"EF-P1: GetCanonicalSuffixes() returns populated array, got " .. tostring(list1 and #list1))
		check(freshData.GetSuffixName(14454) == "Test",
			"EF-P1: Suffix 14454 is DB2 debug sentinel 'Test'")
		check(freshData.GetSuffixName(14296) == "of Intellect" and freshData.GetSuffixName(14309) == "of Intellect",
			"EF-P1: Suffix IDs 14296 and 14309 both map to 'of Intellect'")

		local intCount, testCount, hasShadow, hasMagic, hasChanneler = 0, 0, false, false, false
		for i = 1, #list1 do
			local nm = list1[i]
			if i > 1 then
				check(list1[i - 1] < nm, "EF-P1: GetCanonicalSuffixes() is strictly sorted and unique at index " .. tostring(i))
			end
			if nm == "of Intellect" then intCount = intCount + 1 end
			if nm == "Test" then testCount = testCount + 1 end
			if nm == "of Shadow Wrath" then hasShadow = true end
			if nm == "of Magic" then hasMagic = true end
			if nm == "of the Channeler" then hasChanneler = true end
		end
		check(intCount == 1, "EF-P1: 'of Intellect' deduplicated across 14296/14309, count=" .. tostring(intCount))
		check(testCount == 0, "EF-P1: Debug suffix 14454 ('Test') excluded from GetCanonicalSuffixes()")
		check(hasShadow and hasMagic and hasChanneler,
			"EF-P1: Canonical suffixes include Shadow Wrath, Magic, and Channeler")

		-- Defensive shallow copy check
		local origFirst = list1[1]
		local origLen = #list1
		list1[1] = "MUTATED_SUFFIX"
		list1[origLen + 1] = "INJECTED_SUFFIX"
		local list2 = freshData.GetCanonicalSuffixes()
		check(#list2 == origLen and list2[1] == origFirst,
			"EF-P1: Mutating returned GetCanonicalSuffixes() table does not corrupt internal cache")
	end

	-- 3. ArmoryDB UnpackVariantHistory: 6-field, legacy 5-field, sorting, invalid/secret guards
	do
		local u6 = ArmoryDB.UnpackVariantHistory("v1:20001,12000,15000,14000,5,3;20000,10000,0,0,2,2")
		check(type(u6) == "table" and #u6 == 2, "EF-P1: UnpackVariantHistory parses 2 segments")
		check(u6[1].day == 20000 and u6[1].minC == 10000 and u6[1].medC == 0 and u6[1].secondC == 0
			and u6[1].count == 2 and u6[1].flags == 2 and u6[1].hasDepth == false,
			"EF-P1: UnpackVariantHistory sorts ascending and decodes browse flags=2 (hasDepth=false)")
		check(u6[2].day == 20001 and u6[2].minC == 12000 and u6[2].medC == 15000 and u6[2].secondC == 14000
			and u6[2].count == 5 and u6[2].flags == 3 and u6[2].hasDepth == true,
			"EF-P1: UnpackVariantHistory decodes depth flags=3 (hasDepth=true)")

		local u5 = ArmoryDB.UnpackVariantHistory("v1:20000,10000,0,0,2;20001,11000,0,0,3")
		check(type(u5) == "table" and #u5 == 2 and u5[1].flags == 0 and u5[1].hasDepth == false
			and u5[2].count == 3 and u5[2].flags == 0,
			"EF-P1: UnpackVariantHistory tolerates 5-field legacy strings with flags=0")

		check(ArmoryDB.UnpackVariantHistory("") == nil
			and ArmoryDB.UnpackVariantHistory("v1:") == nil
			and ArmoryDB.UnpackVariantHistory("v2:20000,10000,0,0,1,2") == nil
			and ArmoryDB.UnpackVariantHistory(nil) == nil,
			"EF-P1: UnpackVariantHistory returns nil on invalid/empty inputs")
	end

	-- 4. ArmoryDB Browse vs ITEM_SEARCH_RESULTS_UPDATED Depth Capture, Same-Day Merge, Out-of-Session/Drain, Stride Thinning & Rollback
	do
		local efEcon = "EF-P1-Horde"
		local efDay = math.floor(FIXED_TS / 86400)
		local efNow = efDay * 86400 + 3600
		local prevTimeEF = _G.time
		local prevCAHEF = _G.C_AuctionHouse
		local prevCombatEF = _G.InCombatLockdown
		local prevTimerEF = _G.C_Timer
		local prevCFEF = _G.CreateFrame
		local prevProfEF = _G.debugprofilestop
		local prevDBEF = _G.MerchantMasterDB

		local simTime = efNow
		local inCombatEF = false
		_G.time = function() return simTime end
		_G.InCombatLockdown = function() return inCombatEF end
		_G.debugprofilestop = nil

		local freshNS = {
			ArmoryData = ArmoryData,
			DetectActiveEconomy = function() return efEcon end,
		}
		local dbChunk = assert(loadfile(testsDir .. "../ArmoryDB.lua"))
		dbChunk("MerchantMaster", freshNS)
		local efDBMod = freshNS.ArmoryDB

		local efDB = {}
		_G.MerchantMasterDB = efDB
		efDBMod.Init(efDB)

		local listenerFrame = nil
		_G.CreateFrame = function(ft, n, p, tpl)
			local f = prevCFEF(ft, n, p, tpl)
			listenerFrame = f
			return f
		end
		efDBMod.InstallPassiveReplicateListener()
		_G.CreateFrame = prevCFEF
		check(listenerFrame ~= nil and listenerFrame._events and listenerFrame._events.ITEM_SEARCH_RESULTS_UPDATED == true,
			"EF-P1: InstallPassiveReplicateListener registers ITEM_SEARCH_RESULTS_UPDATED on existing replicateFrame")

		-- 4A. Browse scan with qty >= 2 MUST NOT poison secondC; armoryMinPrices stays byte-identical
		local prevTimerQueued = {}
		_G.C_Timer = { After = function(_, fn) prevTimerQueued[#prevTimerQueued + 1] = fn end }
		efDBMod.BeginScanSession(efEcon)
		efDBMod.IngestBrowseBatch({
			{ itemID = 10025, itemKey = { itemID = 10025, itemLevel = 0, itemSuffix = 0 }, minPrice = 100000, totalQuantity = 5 },
			{ itemID = 10504, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 14340 }, minPrice = 250000, totalQuantity = 3 },
		}, efEcon)
		efDBMod.FinishBrowseScan(efEcon, false)

		local minRaw = efDB.armoryMinPrices[efEcon]["10025"]
		check(minRaw == ("100000:1:" .. tostring(efDay)),
			"EF-P1: armoryMinPrices remains byte-identical '<copper>:<seq>:<day>', got " .. tostring(minRaw))
		local histRec = efDBMod.GetVariantHistory("10025", efEcon)
		check(histRec and histRec.dayCount == 1 and histRec.latest.day == efDay
			and histRec.latest.minC == 100000 and histRec.latest.medC == 0 and histRec.latest.secondC == 0
			and histRec.latest.count == 5 and histRec.latest.flags == 2 and histRec.latest.hasDepth == false,
			"EF-P1: Browse scan with qty=5 records medC=0, secondC=0, flags=2, hasDepth=false (qty>=2 never poisons secondC)")

		-- ItemLevel normalization on GetVariantHistory & GetVariantLiveStats
		local maskBaseIlvl = ArmoryData.GetBaseItemLevel(10025)
		check(maskBaseIlvl and maskBaseIlvl > 0, "EF-P1: 10025 has known base itemLevel")
		local normKey = "10025:" .. tostring(maskBaseIlvl) .. ":0"
		local normHist = efDBMod.GetVariantHistory(normKey, efEcon)
		local normLive = efDBMod.GetVariantLiveStats(normKey, efEcon)
		check(normHist and normHist.latest and normHist.latest.minC == 100000,
			"EF-P1: GetVariantHistory normalizes itemLevel '" .. normKey .. "' -> '10025'")
		check(normLive and normLive.minC == 100000 and normLive.medC == 0 and normLive.secondC == 0
			and normLive.count == 5 and normLive.isLive == true and normLive.hasDepth == false,
			"EF-P1: GetVariantLiveStats normalizes itemLevel and returns browse stats")

		-- Out-of-session IngestBrowseBatch updates armoryVariantHist directly (flags=0)
		efDBMod.IngestBrowseBatch({
			{ itemID = 18407, itemKey = { itemID = 18407, itemLevel = 0, itemSuffix = 0 }, minPrice = 180000, totalQuantity = 4 },
		}, efEcon)
		local directBrowseHist = efDBMod.GetVariantHistory("18407", efEcon)
		check(directBrowseHist and directBrowseHist.latest and directBrowseHist.latest.minC == 180000
			and directBrowseHist.latest.secondC == 0 and directBrowseHist.latest.count == 4
			and directBrowseHist.latest.flags == 0 and directBrowseHist.latest.hasDepth == false,
			"EF-P1: Out-of-session IngestBrowseBatch merges directly into armoryVariantHist with flags=0")

		-- Out-of-drain IngestReplicateRow updates armoryVariantHist directly (drops seller)
		efDBMod.IngestReplicateRow(ArmoryData.BuildLink(14136, 0, 0), 410000, "SecretSeller", efEcon)
		local directRepHist = efDBMod.GetVariantHistory("14136", efEcon)
		check(directRepHist and directRepHist.latest and directRepHist.latest.minC == 410000
			and directRepHist.latest.count == 1 and directRepHist.latest.flags == 0,
			"EF-P1: Out-of-drain IngestReplicateRow updates today's armoryVariantHist directly")
		check(tostring(efDB.armoryVariantHist[efEcon]["14136"]):find("SecretSeller", 1, true) == nil,
			"EF-P1: armoryVariantHist never stores seller name")

		-- 4B. ITEM_SEARCH_RESULTS_UPDATED: zero work when not ahOpen, combat guard, 64-cap, depth capture & same-day merge
		local numCalls, infoCalls = 0, 0
		local mockSearchBuyouts = { 100000, 120000, 0, 150000 }
		_G.C_AuctionHouse = {
			GetNumItemSearchResults = function()
				numCalls = numCalls + 1
				return #mockSearchBuyouts
			end,
			GetItemSearchResultInfo = function(_, i)
				infoCalls = infoCalls + 1
				return { buyoutAmount = mockSearchBuyouts[i] }
			end,
		}
		local epochBeforeClosed = efDBMod.GetPricesEpoch(efEcon)
		listenerFrame._scripts.OnEvent(listenerFrame, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 10025, itemLevel = 0, itemSuffix = 0 })
		check(numCalls == 0 and infoCalls == 0 and efDBMod.GetPricesEpoch(efEcon) == epochBeforeClosed,
			"EF-P1: ITEM_SEARCH_RESULTS_UPDATED performs zero work when not ahOpen")

		listenerFrame._scripts.OnEvent(listenerFrame, "AUCTION_HOUSE_SHOW")
		inCombatEF = true
		listenerFrame._scripts.OnEvent(listenerFrame, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 10025, itemLevel = 0, itemSuffix = 0 })
		check(numCalls == 0 and infoCalls == 0, "EF-P1: ITEM_SEARCH_RESULTS_UPDATED skips during InCombatLockdown")
		inCombatEF = false

		-- Fire with ahOpen=true: merges multi-listing depth into today's browse bucket (flags 2 -> 3)
		local epochBeforeDepth = efDBMod.GetPricesEpoch(efEcon)
		local histEpochBeforeDepth = efDBMod.GetHistEpoch(efEcon)
		local ladderEpochBeforeDepth = efDBMod.GetLadderEpoch(efEcon)
		listenerFrame._scripts.OnEvent(listenerFrame, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 10025, itemLevel = 0, itemSuffix = 0 })
		local epochAfterDepth = efDBMod.GetPricesEpoch(efEcon)
		local histEpochAfterDepth = efDBMod.GetHistEpoch(efEcon)
		local ladderEpochAfterDepth = efDBMod.GetLadderEpoch(efEcon)
		local afterDepth = efDBMod.GetVariantHistory("10025", efEcon)
		check(afterDepth and afterDepth.latest.minC == 100000 and afterDepth.latest.medC == 120000
			and afterDepth.latest.secondC == 120000 and afterDepth.latest.count == 5
			and afterDepth.latest.flags == 3 and afterDepth.latest.hasDepth == true,
			"EF-P1: ITEM_SEARCH_RESULTS_UPDATED captures real medC=120000, secondC=120000, flags=3 and ignores 0 buyout")
		check(epochAfterDepth == epochBeforeDepth, "EF-P1/S2: Depth-only change does NOT bump pricesEpoch")
		check(histEpochAfterDepth > histEpochBeforeDepth and ladderEpochAfterDepth > ladderEpochBeforeDepth,
			"EF-P1/S2: Depth change bumps histEpoch and ladderEpoch")

		-- Re-firing identical search results must NOT bump any epoch
		listenerFrame._scripts.OnEvent(listenerFrame, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 10025, itemLevel = 0, itemSuffix = 0 })
		check(efDBMod.GetPricesEpoch(efEcon) == epochAfterDepth
			and efDBMod.GetHistEpoch(efEcon) == histEpochAfterDepth
			and efDBMod.GetLadderEpoch(efEcon) == ladderEpochAfterDepth,
			"EF-P1: Identical ITEM_SEARCH_RESULTS_UPDATED does not bump pricesEpoch/histEpoch/ladderEpoch")

		-- Cheaper listing updates armoryMinPrices AND bumps pricesEpoch AND updates medC/secondC (log-geometric midpoint: round(sqrt(95000*105000))=99875)
		mockSearchBuyouts = { 85000, 95000, 105000, 140000 }
		listenerFrame._scripts.OnEvent(listenerFrame, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 10025, itemLevel = 0, itemSuffix = 0 })
		check(efDBMod.GetPricesEpoch(efEcon) > epochAfterDepth,
			"EF-P1/S2: Cheaper ITEM_SEARCH_RESULTS_UPDATED bumps pricesEpoch")
		check(efDB.armoryMinPrices[efEcon]["10025"] == ("85000:1:" .. tostring(efDay)),
			"EF-P1: Cheaper ITEM_SEARCH_RESULTS_UPDATED updates armoryMinPrices to 85000")
		local liveAfterCheap = efDBMod.GetVariantLiveStats("10025", efEcon)
		check(liveAfterCheap and liveAfterCheap.minC == 85000 and liveAfterCheap.secondC == 95000
			and liveAfterCheap.medC == 99875 and liveAfterCheap.hasDepth == true,
			"EF-P1: Even-length log-geometric median round(sqrt(95000*105000))=99875 and secondC=95000 reflected in GetVariantLiveStats")

		-- Subsequent complete browse scan on SAME DAY must preserve earlier medC/secondC/hasDepth while updating count
		efDBMod.BeginScanSession(efEcon)
		efDBMod.IngestBrowseBatch({
			{ itemID = 10025, itemKey = { itemID = 10025, itemLevel = 0, itemSuffix = 0 }, minPrice = 90000, totalQuantity = 7 },
		}, efEcon)
		efDBMod.FinishBrowseScan(efEcon, false)
		local afterReBrowse = efDBMod.GetVariantHistory("10025", efEcon)
		check(afterReBrowse and afterReBrowse.latest.minC == 85000 and afterReBrowse.latest.count == 7
			and afterReBrowse.latest.medC == 99875 and afterReBrowse.latest.secondC == 95000
			and afterReBrowse.latest.flags == 3 and afterReBrowse.latest.hasDepth == true,
			"EF-P1: Same-day complete browse preserves earlier depth (medC=99875, secondC=95000, bit 0) while updating count=7")

		-- SINGLE_ITEM_DEPTH_CAP = 64 & stride thinning beyond 32 samples
		mockSearchBuyouts = {}
		for i = 1, 90 do
			mockSearchBuyouts[i] = i * 1000
		end
		infoCalls = 0
		listenerFrame._scripts.OnEvent(listenerFrame, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 18407, itemLevel = 0, itemSuffix = 0 })
		check(infoCalls == 64, "EF-P1: ITEM_SEARCH_RESULTS_UPDATED caps iteration at SINGLE_ITEM_DEPTH_CAP=64, got " .. tostring(infoCalls))
		local capHist = efDBMod.GetVariantHistory("18407", efEcon)
		check(capHist and capHist.latest.minC == 1000 and capHist.latest.secondC == 2000
			and capHist.latest.count == 64 and capHist.latest.hasDepth == true
			and capHist.latest.medC >= 15000 and capHist.latest.medC <= 40000,
			"EF-P1: Stride thinning beyond 32 samples spans full 64-listing range (got medC=" .. tostring(capHist and capHist.latest.medC) .. ")")

		listenerFrame._scripts.OnEvent(listenerFrame, "AUCTION_HOUSE_CLOSED")
		numCalls = 0
		listenerFrame._scripts.OnEvent(listenerFrame, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 18407, itemLevel = 0, itemSuffix = 0 })
		check(numCalls == 0, "EF-P1: AUCTION_HOUSE_CLOSED resets ahOpen=false so subsequent events do zero work")

		-- 4C. Pre-upgrade GetVariantLiveStats fallback (armoryMinPrices present, armoryVariantHist absent)
		local preEcon = "EF-PreUpgrade"
		efDB.armoryMinPrices[preEcon] = { ["10025"] = "77000:2:" .. tostring(efDay) }
		efDB.armoryMeta[preEcon] = { completeSeq = 2, lastScanAt = efNow, isPartial = false }
		efDB.armoryVariantHist[preEcon] = nil
		local preStats = efDBMod.GetVariantLiveStats("10025", preEcon)
		check(preStats and preStats.minC == 77000 and preStats.medC == 0 and preStats.secondC == 0
			and preStats.count == 1 and preStats.dayNum == efDay and preStats.isLive == true and preStats.hasDepth == false,
			"EF-P1: GetVariantLiveStats falls back to armoryMinPrices when pre-upgrade history is absent")

		-- 4D. Rollback restores both armoryMinPrices and armoryVariantHist (existing entry + false sentinel deletion)
		local rbEcon = "EF-Rollback"
		local origHist10025 = "v1:" .. tostring(efDay) .. ",80000,0,0,1,2"
		local rbDB = {
			armoryMinPrices = { [rbEcon] = { ["10025"] = "80000:1:" .. tostring(efDay) } },
			armoryVariantHist = { [rbEcon] = { ["10025"] = origHist10025 } },
			armoryMeta = { [rbEcon] = { completeSeq = 1, lastScanAt = efNow - 60, isPartial = false } },
			armoryWishlist = {},
		}
		freshNS.DetectActiveEconomy = function() return rbEcon end
		_G.MerchantMasterDB = rbDB
		efDBMod.Init(rbDB)

		local eqIDs = { 10025 }
		for id in pairs(ArmoryData.GetAllItems()) do
			if id ~= 10025 and not ArmoryData.GetItemSuffixPool(id) then
				eqIDs[#eqIDs + 1] = id
				if #eqIDs >= 285 then break end
			end
		end
		table.sort(eqIDs)
		local rbQueued = {}
		_G.C_Timer = { After = function(_, fn) rbQueued[#rbQueued + 1] = fn end }
		_G.C_AuctionHouse = {
			GetNumReplicateItems = function() return #eqIDs end,
			GetReplicateItemInfo = function(idx)
				local iid = eqIDs[idx + 1]
				return "Item", 0, 1, 2, false, 1, 0, 1000, 1000, 65000, 0, nil, nil, nil, nil, nil, iid
			end,
			GetReplicateItemLink = function(idx)
				local iid = eqIDs[idx + 1]
				return "|Hitem:" .. tostring(iid) .. "|h[Item]|h"
			end,
		}
		listenerFrame._scripts.OnEvent(listenerFrame, "AUCTION_HOUSE_SHOW")
		listenerFrame._scripts.OnEvent(listenerFrame, "REPLICATE_ITEM_LIST_UPDATE")
		local didAbortRB = false
		local rbGuard = 0
		while #rbQueued > 0 and rbGuard < 30 do
			rbGuard = rbGuard + 1
			table.remove(rbQueued, 1)()
			local histCnt = 0
			for _ in pairs(rbDB.armoryVariantHist[rbEcon]) do histCnt = histCnt + 1 end
			if histCnt > 10 and not didAbortRB then
				didAbortRB = true
				inCombatEF = true
				listenerFrame._scripts.OnEvent(listenerFrame, "PLAYER_REGEN_DISABLED")
				break
			end
		end
		inCombatEF = false
		listenerFrame._scripts.OnEvent(listenerFrame, "AUCTION_HOUSE_CLOSED")
		check(didAbortRB, "EF-P1: Aborted async commit mid-commit after writing chunk 1 to armoryVariantHist")
		local histAfterRB = 0
		for _ in pairs(rbDB.armoryVariantHist[rbEcon]) do histAfterRB = histAfterRB + 1 end
		check(histAfterRB == 1 and rbDB.armoryVariantHist[rbEcon]["10025"] == origHist10025,
			"EF-P1: rollbackActiveCommit restores existing 10025 hist and deletes new false-sentinel keys (remaining=" .. tostring(histAfterRB) .. ")")

		-- 4D2. Full replicate drain captures multi-listing depth via both IngestReplicateRow and recordDirectBasePrice
		local repDepthEcon = "EF-RepDepth"
		local repDepthDB = {}
		freshNS.DetectActiveEconomy = function() return repDepthEcon end
		_G.MerchantMasterDB = repDepthDB
		efDBMod.Init(repDepthDB)
		local rdQueue = {}
		_G.C_Timer = { After = function(_, fn) rdQueue[#rdQueue + 1] = fn end }
		local rdRows = {
			{ iid = 10025, bp = 40000, link = "|Hitem:10025|h[Shadoweave Mask]|h" },
			{ iid = 10025, bp = 10000, link = "|Hitem:10025|h[Shadoweave Mask]|h" },
			{ iid = 10025, bp = 30000, link = "|Hitem:10025|h[Shadoweave Mask]|h" },
			{ iid = 10025, bp = 20000, link = "|Hitem:10025|h[Shadoweave Mask]|h" },
			{ iid = 18407, bp = 50000, link = nil }, -- unsuffixed -> recordDirectBasePrice
			{ iid = 18407, bp = 15000, link = nil },
			{ iid = 18407, bp = 35000, link = nil },
		}
		_G.C_AuctionHouse = {
			GetNumReplicateItems = function() return #rdRows end,
			GetReplicateItemInfo = function(idx)
				local r = rdRows[idx + 1]
				return "Item", 0, 1, 2, false, 1, 0, 1000, 1000, r.bp, 0, nil, nil, nil, nil, nil, r.iid
			end,
			GetReplicateItemLink = function(idx)
				local r = rdRows[idx + 1]
				return r and r.link or nil
			end,
		}
		listenerFrame._scripts.OnEvent(listenerFrame, "AUCTION_HOUSE_SHOW")
		listenerFrame._scripts.OnEvent(listenerFrame, "REPLICATE_ITEM_LIST_UPDATE")
		local rdGuard = 0
		while #rdQueue > 0 and rdGuard < 50 do
			rdGuard = rdGuard + 1
			table.remove(rdQueue, 1)()
		end
		listenerFrame._scripts.OnEvent(listenerFrame, "AUCTION_HOUSE_CLOSED")
		local rdLinked = efDBMod.GetVariantHistory("10025", repDepthEcon)
		check(rdLinked and rdLinked.latest.minC == 10000 and rdLinked.latest.secondC == 20000
			and rdLinked.latest.medC == 24495 and rdLinked.latest.count == 4
			and rdLinked.latest.flags == 3 and rdLinked.latest.hasDepth == true,
			"EF-P1: Replicate drain via IngestReplicateRow records min=10000, second=20000, log-geo med=24495, count=4, flags=3")
		local rdDirect = efDBMod.GetVariantHistory("18407", repDepthEcon)
		check(rdDirect and rdDirect.latest.minC == 15000 and rdDirect.latest.secondC == 35000
			and rdDirect.latest.medC == 35000 and rdDirect.latest.count == 3
			and rdDirect.latest.flags == 3 and rdDirect.latest.hasDepth == true,
			"EF-P1: Replicate drain via recordDirectBasePrice records min=15000, second=35000, odd med=35000, count=3, flags=3")
		-- F17: Replicate drain populates ephemeral sessionLadders for both linked & direct items
		local rdLadLinked = efDBMod.GetVariantLiveLadder("10025", repDepthEcon, 10000, 4)
		check(rdLadLinked and rdLadLinked.minC == 10000 and rdLadLinked.totalCount == 4
			and rdLadLinked.isComplete == true and rdLadLinked.capped == false
			and rdLadLinked.maxScannedPrice == 40000 and #rdLadLinked.prices == 4
			and rdLadLinked.prices[1] == 10000 and rdLadLinked.prices[2] == 20000
			and rdLadLinked.prices[3] == 30000 and rdLadLinked.prices[4] == 40000,
			"F17: Replicate drain populates sorted sessionLadders for linked item 10025")
		local rdLadDirect = efDBMod.GetVariantLiveLadder("18407", repDepthEcon, 15000, 3)
		check(rdLadDirect and rdLadDirect.minC == 15000 and rdLadDirect.totalCount == 3
			and rdLadDirect.isComplete == true and #rdLadDirect.prices == 3
			and rdLadDirect.prices[1] == 15000 and rdLadDirect.prices[2] == 35000 and rdLadDirect.prices[3] == 50000,
			"F17: Replicate drain populates sorted sessionLadders for direct base item 18407")

		-- 4D3. AUCTION_HOUSE_CLOSED mid-commit does not roll back a finished Browse FinishBrowseScan(..., false, { async = true })
		local brEcon = "EF-BrowseCloseSafe"
		local brDB = {}
		freshNS.DetectActiveEconomy = function() return brEcon end
		_G.MerchantMasterDB = brDB
		efDBMod.Init(brDB)
		local brQueue = {}
		_G.C_Timer = { After = function(_, fn) brQueue[#brQueue + 1] = fn end }
		local brBatch = {}
		for i = 1, #eqIDs do
			brBatch[#brBatch + 1] = {
				itemID = eqIDs[i],
				itemKey = { itemID = eqIDs[i], itemLevel = 30, itemSuffix = 0 },
				minPrice = 20000 + i,
				totalQuantity = 1,
			}
		end
		listenerFrame._scripts.OnEvent(listenerFrame, "AUCTION_HOUSE_SHOW")
		efDBMod.BeginScanSession(brEcon)
		local brIngested = efDBMod.IngestBrowseBatch(brBatch, brEcon)
		check(brIngested > 250,
			"EF-P1: Browse batch ingests >250 trackable items (" .. tostring(brIngested) .. ")")
		efDBMod.FinishBrowseScan(brEcon, false, { async = true })
		check(efDBMod.IsAsyncCommitActive() == true and #brQueue >= 1,
			"EF-P1: FinishBrowseScan(>250, async=true) starts active async commit")
		table.remove(brQueue, 1)()
		listenerFrame._scripts.OnEvent(listenerFrame, "AUCTION_HOUSE_CLOSED")
		check(efDBMod.IsAsyncCommitActive() == true,
			"EF-P1: AUCTION_HOUSE_CLOSED preserves in-progress async browse commit")
		local brGuard = 0
		while #brQueue > 0 and brGuard < 50 do
			brGuard = brGuard + 1
			table.remove(brQueue, 1)()
		end
		check(efDBMod.IsAsyncCommitActive() == false,
			"EF-P1: Async browse commit finishes cleanly after AUCTION_HOUSE_CLOSED")
		local brCur = efDBMod.GetRawPriceCursor(brEcon)
		check(brCur and brCur.count == brIngested and (brCur.completeSeq or 0) >= 1,
			"EF-P1: Async browse commit preserves full count (" .. tostring(brCur and brCur.count) .. ") and completeSeq after AH close")

		-- 4D4. Browse commit progress API, Replicate non-preemption guard, and stepCommit pcall error recovery
		local prgEcon = "EF-BrowseProgressGuard"
		local prgDB = {}
		freshNS.DetectActiveEconomy = function() return prgEcon end
		_G.MerchantMasterDB = prgDB
		efDBMod.Init(prgDB)
		local prgQueue = {}
		_G.C_Timer = { After = function(_, fn) prgQueue[#prgQueue + 1] = fn end }
		listenerFrame._scripts.OnEvent(listenerFrame, "AUCTION_HOUSE_SHOW")
		efDBMod.BeginScanSession(prgEcon)
		local prgIngested = efDBMod.IngestBrowseBatch(brBatch, prgEcon)
		check(prgIngested > 250, "EF-P1/4D4: Ingested >250 items for progress/guard check")
		efDBMod.FinishBrowseScan(prgEcon, false, { async = true })
		local pAct0, pPct0, pDone0, pTot0, pIsBr0 = efDBMod.GetAsyncCommitProgress()
		check(pAct0 == true and pPct0 == 0 and pDone0 == 0 and pTot0 == prgIngested and pIsBr0 == true,
			string.format("EF-P1/4D4: Initial progress active=%s pct=%s done=%s tot=%s isBrowse=%s",
				tostring(pAct0), tostring(pPct0), tostring(pDone0), tostring(pTot0), tostring(pIsBr0)))
		-- Inject mid-browse-commit REPLICATE_ITEM_LIST_UPDATE and confirm it does not cancel the user's Browse commit
		local prevCAH4D4 = _G.C_AuctionHouse
		_G.C_AuctionHouse = {
			GetNumReplicateItems = function() return 5 end,
			GetReplicateItemInfo = function()
				return "Test Item", nil, 1, 2, nil, nil, nil, nil, nil, 12345, nil, nil, nil, nil, nil, nil, eqIDs[1]
			end,
			GetReplicateItemLink = function()
				return "|cff1eff00|Hitem:" .. tostring(eqIDs[1]) .. "::::::::45:::::::|h[Test Item]|h|r"
			end,
		}
		listenerFrame._scripts.OnEvent(listenerFrame, "REPLICATE_ITEM_LIST_UPDATE")
		_G.C_AuctionHouse = prevCAH4D4
		check(efDBMod.IsAsyncCommitActive() == true,
			"EF-P1/4D4: Passive REPLICATE_ITEM_LIST_UPDATE does not cancel in-flight Browse async commit")
		local pGuard = 0
		while #prgQueue > 0 and pGuard < 60 do
			pGuard = pGuard + 1
			table.remove(prgQueue, 1)()
		end
		local pActEnd, _, pDoneEnd, pTotEnd = efDBMod.GetAsyncCommitProgress()
		check(pActEnd == false and pDoneEnd == 0 and pTotEnd == 0 and efDBMod.IsAsyncCommitActive() == false,
			"EF-P1/4D4: Commit progress clears to inactive once Browse commit finishes")

		-- Error recovery inside stepCommit clears IsAsyncCommitActive instead of wedging forever
		local errEcon = "EF-CommitErrSafe"
		local errDB = {}
		freshNS.DetectActiveEconomy = function() return errEcon end
		_G.MerchantMasterDB = errDB
		efDBMod.Init(errDB)
		local errQueue = {}
		_G.C_Timer = { After = function(_, fn) errQueue[#errQueue + 1] = fn end }
		local errReasons = {}
		local errUnsub = efDBMod.RegisterOnChange(function(ek, r)
			if ek == errEcon then errReasons[#errReasons + 1] = tostring(r) end
		end)
		efDBMod.BeginScanSession(errEcon)
		efDBMod.IngestBrowseBatch(brBatch, errEcon)
		efDBMod.FinishBrowseScan(errEcon, false, { async = true })
		check(efDBMod.IsAsyncCommitActive() == true and #errQueue == 1,
			"EF-P1/4D4: Error-recovery test starts active async commit")
		setmetatable(errDB.armoryMinPrices[errEcon], {
			__newindex = function() error("injected_step_err") end,
		})
		local okTick, tickErr = pcall(table.remove(errQueue, 1))
		errUnsub()
		check(okTick == true, "EF-P1/4D4: stepCommit absorbs runtime errors safely via pcall: " .. tostring(tickErr))
		check(efDBMod.IsAsyncCommitActive() == false and #errQueue == 0,
			"EF-P1/4D4: stepCommit error clears activeAsyncCommit and stops rescheduling")
		local sawCommitErr = false
		for i = 1, #errReasons do
			if errReasons[i] == "commit_error" then sawCommitErr = true end
		end
		check(sawCommitErr, "EF-P1/4D4: stepCommit error notifies listeners with reason 'commit_error'")

		-- 4D5. ArmoryDB.PackForSave + Init chunked blob round-trip (eliminates SavedVariables constant table overflow)
		local pkEcon = "EF-PackBlob"
		local pkDB = {}
		local pkSnapPrices, pkSnapHist = {}, {}
		freshNS.DetectActiveEconomy = function() return pkEcon end
		_G.MerchantMasterDB = pkDB
		_G.C_Timer = nil
		efDBMod.Init(pkDB)
		pkDB.armoryMinPrices[pkEcon] = {}
		pkDB.armoryVariantHist[pkEcon] = {}
		for i = 1, 610 do
			local k = tostring(10000 + i) .. ":0:" .. tostring(i)
			local pv = tostring(1000 + i) .. ":1:" .. tostring(efDay)
			local hv = "v1:" .. tostring(efDay) .. "," .. tostring(1000 + i) .. ",0,0,1,2"
			pkDB.armoryMinPrices[pkEcon][k] = pv
			pkDB.armoryVariantHist[pkEcon][k] = hv
			pkSnapPrices[k] = pv
			pkSnapHist[k] = hv
		end
		local chunks1 = efDBMod.PackForSave(pkDB)
		check(chunks1 >= 5 and pkDB.armoryMinPrices == nil and pkDB.armoryVariantHist == nil,
			"EF-P1/4D5: PackForSave strips raw price/hist tables and packs >=5 chunks (got " .. tostring(chunks1) .. ")")
		check(type(pkDB.armoryMinPricesBlob) == "table" and type(pkDB.armoryMinPricesBlob[pkEcon]) == "table"
			and #pkDB.armoryMinPricesBlob[pkEcon] >= 2,
			"EF-P1/4D5: armoryMinPricesBlob has >=2 chunks for 610 entries")
		check(type(pkDB.armoryVariantHistBlob) == "table" and type(pkDB.armoryVariantHistBlob[pkEcon]) == "table"
			and #pkDB.armoryVariantHistBlob[pkEcon] >= 3,
			"EF-P1/4D5: armoryVariantHistBlob has >=3 chunks for 610 entries")
		local chunks2 = efDBMod.PackForSave(pkDB)
		check(chunks2 == chunks1 and pkDB.armoryMinPrices == nil and pkDB.armoryVariantHist == nil,
			"EF-P1/4D5: PackForSave is idempotent across repeated calls")
		efDBMod.Init(pkDB)
		check(pkDB.armoryMinPricesBlob == nil and pkDB.armoryVariantHistBlob == nil,
			"EF-P1/4D5: Init unpacks and clears blob fields")
		local pkMatch = true
		for k, pv in pairs(pkSnapPrices) do
			if pkDB.armoryMinPrices[pkEcon][k] ~= pv or pkDB.armoryVariantHist[pkEcon][k] ~= pkSnapHist[k] then
				pkMatch = false
				break
			end
		end
		local pkCur = efDBMod.GetRawPriceCursor(pkEcon)
		local pkHistSample = efDBMod.GetVariantHistory("10001:0:1", pkEcon)
		check(pkMatch and pkCur and pkCur.count == 610 and pkHistSample and pkHistSample.latest and pkHistSample.latest.minC == 1001,
			"EF-P1/4D5: All 610 price and history entries round-trip byte-identically")

		-- 4E. Multi-day cap at 21 segments, PruneStale 14d vs 21d split + 10k O(N) 22-bucket eviction (chunked & sync)
		local prEcon = "EF-Prune21"
		freshNS.DetectActiveEconomy = function() return prEcon end
		local prDB = {}
		_G.MerchantMasterDB = prDB
		efDBMod.Init(prDB)
		_G.C_Timer = nil -- synchronous for 24-day recording
		for d = 0, 23 do
			simTime = (efDay - 23 + d) * 86400 + 3600
			efDBMod.BeginScanSession(prEcon)
			efDBMod.IngestBrowseBatch({
				{ itemID = 10025, itemKey = { itemID = 10025, itemLevel = 0, itemSuffix = 0 }, minPrice = 50000 + d * 100, totalQuantity = 2 },
			}, prEcon)
			efDBMod.FinishBrowseScan(prEcon, false)
		end
		simTime = efNow
		local cap21 = efDBMod.GetVariantHistory("10025", prEcon)
		check(cap21 and cap21.dayCount == 21 and cap21.days[1].day == (efDay - 20) and cap21.latest.day == efDay,
			"EF-P1: Packed variant history caps at 21 ascending daily segments, got " .. tostring(cap21 and cap21.dayCount))

		local allHistRef = efDBMod.GetAllVariantHistory(prEcon)
		check(type(allHistRef) == "table" and type(allHistRef["10025"]) == "string",
			"EF-P1: GetAllVariantHistory returns raw economy history table")

		-- Days 15-21 retention outside GetRawPriceCursor vs >21d deletion in PruneStale
		prDB.armoryMinPrices[prEcon]["18407"] = "40000:1:" .. tostring(efDay - 17)
		prDB.armoryVariantHist[prEcon]["18407"] = "v1:" .. tostring(efDay - 17) .. ",40000,0,0,2,2"
		prDB.armoryMinPrices[prEcon]["14136"] = "30000:1:" .. tostring(efDay - 25)
		prDB.armoryVariantHist[prEcon]["14136"] = "v1:" .. tostring(efDay - 25) .. ",30000,0,0,1,2"
		prDB.armoryVariantHist[prEcon]["8215"] = "v1:" .. tostring(efDay - 25) .. ",10000,0,0,1,2;" .. tostring(efDay - 5) .. ",20000,0,0,2,2"

		local pPruned, hPruned = efDBMod.PruneStale(prEcon, 14)
		check(pPruned == 2 and hPruned == 2,
			string.format("EF-P1: PruneStale returns pricePruned=2, histPruned=2 (got %s, %s)", tostring(pPruned), tostring(hPruned)))
		check(prDB.armoryMinPrices[prEcon]["18407"] == nil and prDB.armoryVariantHist[prEcon]["18407"] ~= nil,
			"EF-P1: Day-17 key pruned from armoryMinPrices (14d) but retained in armoryVariantHist (21d)")
		local curCheck = efDBMod.GetRawPriceCursor(prEcon)
		local found18407InCursor = false
		for i = 1, curCheck.count do
			if curCheck.keys[i] == "18407" then found18407InCursor = true; break end
		end
		check(not found18407InCursor and efDBMod.GetVariantHistory("18407", prEcon) ~= nil,
			"EF-P1: Day-17 history-only key stays outside GetRawPriceCursor while GetVariantHistory retains it")
		check(prDB.armoryVariantHist[prEcon]["14136"] == nil,
			"EF-P1: Day-25 key deleted from armoryVariantHist")
		local trimmed8215 = efDBMod.GetVariantHistory("8215", prEcon)
		check(trimmed8215 and trimmed8215.dayCount == 1 and trimmed8215.latest.day == (efDay - 5),
			"EF-P1: Mixed-age key trims day-25 segment and retains day-5 segment")

		-- Chunked deferred prune + O(N) 22-bucket 10,000-key eviction
		local evEcon = "EF-Evict10k"
		freshNS.DetectActiveEconomy = function() return evEcon end
		local evDB = {
			armoryMinPrices = { [evEcon] = {} },
			armoryVariantHist = { [evEcon] = {} },
			armoryMeta = { [evEcon] = { completeSeq = 1, lastScanAt = efNow, isPartial = false } },
			armoryWishlist = {},
		}
		local evHist = evDB.armoryVariantHist[evEcon]
		for i = 1, 100 do
			evHist["exp_" .. tostring(i)] = "v1:" .. tostring(efDay - 25) .. ",1000,0,0,1,2"
		end
		for i = 1, 300 do
			evHist["old_" .. tostring(i)] = "v1:" .. tostring(efDay - 20) .. ",2000,0,0,1,2"
		end
		for i = 1, 9900 do
			local age = i % 5
			evHist["new_" .. tostring(i)] = "v1:" .. tostring(efDay - age) .. ",3000,0,0,2,2"
		end
		_G.MerchantMasterDB = evDB
		efDBMod.Init(evDB)

		local evQueue = {}
		_G.C_Timer = { After = function(_, fn) evQueue[#evQueue + 1] = fn end }
		efDBMod.BeginScanSession(evEcon)
		efDBMod.IngestBrowseBatch({
			{ itemID = 10025, itemKey = { itemID = 10025, itemLevel = 0, itemSuffix = 0 }, minPrice = 50000, totalQuantity = 1 },
		}, evEcon)
		efDBMod.FinishBrowseScan(evEcon, false)

		local ticks = 0
		while #evQueue > 0 and ticks < 500 do
			ticks = ticks + 1
			table.remove(evQueue, 1)()
		end
		check(ticks > 20 and #evQueue == 0,
			"EF-P1: Chunked deferred prune completed across multiple frame ticks (ticks=" .. tostring(ticks) .. ")")
		local totalSurv, expSurv, oldSurv, newSurv = 0, 0, 0, 0
		for k in pairs(evHist) do
			totalSurv = totalSurv + 1
			if k:sub(1, 4) == "exp_" then expSurv = expSurv + 1
			elseif k:sub(1, 4) == "old_" then oldSurv = oldSurv + 1
			elseif k:sub(1, 4) == "new_" then newSurv = newSurv + 1
			end
		end
		check(totalSurv == 10201 and expSurv == 0 and newSurv == 9900 and oldSurv == 300 and evHist["10025"] ~= nil,
			string.format("EF-P1/S2: Chunked deferred prune drops 100 expired keys and preserves all 10201 live keys under 50k cap (total=%d exp=%d old=%d new=%d)",
				totalSurv, expSurv, oldSurv, newSurv))

		-- Synchronous PruneStale with explicit histMaxKeysOverride=10000 enforces 10,000-key 22-bucket eviction
		for i = 1, 150 do
			evHist["sync_old_" .. tostring(i)] = "v1:" .. tostring(efDay - 21) .. ",1500,0,0,1,2"
		end
		local spP, spH = efDBMod.PruneStale(evEcon, 14, 10000)
		local totalAfterSync = 0
		for _ in pairs(evHist) do totalAfterSync = totalAfterSync + 1 end
		check(spP == 0 and spH == 351 and totalAfterSync == 10000 and evHist["sync_old_1"] == nil and evHist["10025"] ~= nil,
			string.format("EF-P1/S2: Synchronous PruneStale(econ, 14, 10000) evicts 351 oldest age-21/20 keys to stay at 10000 (spH=%s total=%d)", tostring(spH), totalAfterSync))

		-- 4F. F17 Ephemeral sessionLadders: per-variant info.itemKey partitioning, ResolveSuffixFromLink,
		--     owner/account exclusion, HasFullItemSearchResults, 16-rung cap, two-sided +-2% staleness,
		--     900s TTL, IngestBrowseBatch invalidation, LRU 512, and economy switch clearing.
		do
			local ladEcon = "EF-F17-Ladders"
			local ladDB = {}
			freshNS.DetectActiveEconomy = function() return ladEcon end
			_G.MerchantMasterDB = ladDB
			_G.C_Timer = nil
			simTime = efNow
			efDBMod.Init(ladDB)

			local shadowLink = ArmoryData.BuildLink(10504, 0, 14340)
			local altSuf = nil
			local glPoolMap = ArmoryData.GetItemSuffixPool(10504) or {}
			for sID in pairs(glPoolMap) do
				if sID ~= 14340 then altSuf = sID; break end
			end
			check(altSuf ~= nil and altSuf ~= 0, "F17: Found secondary suffix for 10504 Green Lens")
			local vKeyShadow = efDBMod.MakeKey(10504, 0, 14340)
			local vKeyAlt = efDBMod.MakeKey(10504, 0, altSuf)

			local searchRows = {
				{ buyoutAmount = 250000, quantity = 1, itemKey = { itemID = 10504, itemLevel = 0, itemSuffix = 14340 } },
				{ buyoutAmount = 200000, quantity = 1, itemKey = { itemID = 10504, itemLevel = 0, itemSuffix = 14340 } },
				{ buyoutAmount = 300000, quantity = 1, itemKey = { itemID = 10504, itemLevel = 0, itemSuffix = 0 }, itemLink = shadowLink },
				{ buyoutAmount = 150000, quantity = 1, itemKey = { itemID = 10504, itemLevel = 0, itemSuffix = altSuf } },
			}
			local fullFlag = true
			_G.C_AuctionHouse = {
				HasFullItemSearchResults = function() return fullFlag end,
				GetNumItemSearchResults = function() return #searchRows end,
				GetItemSearchResultInfo = function(_, idx) return searchRows[idx] end,
			}

			-- HasFullItemSearchResults == false must NOT write sessionLadders
			fullFlag = false
			listenerFrame._scripts.OnEvent(listenerFrame, "AUCTION_HOUSE_SHOW")
			listenerFrame._scripts.OnEvent(listenerFrame, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 10504, itemLevel = 0, itemSuffix = 0 })
			check(efDBMod.GetVariantLiveLadder(vKeyShadow, ladEcon) == nil,
				"F17: HasFullItemSearchResults==false skips sessionLadders write")
			check(efDBMod.GetVariantHistory("10504", ladEcon) == nil and ladDB.armoryMinPrices[ladEcon]["10504"] == nil,
				"F17: Base-ID search partitions per variant without polluting suf==0 base key")

			-- HasFullItemSearchResults == true writes partitioned per-variant sessionLadders & leaves v1:... hist untouched
			fullFlag = true
			listenerFrame._scripts.OnEvent(listenerFrame, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 10504, itemLevel = 0, itemSuffix = 0 })
			check(efDBMod.GetVariantLiveLadder("10504", ladEcon) == nil,
				"F17: Base suf==0 has no sessionLadder after suffixed item search")
			check(type(ladDB.armoryVariantHist[ladEcon][vKeyShadow]) == "string"
				and ladDB.armoryVariantHist[ladEcon][vKeyShadow]:sub(1, 3) == "v1:",
				"F17: SavedVariables armoryVariantHist stays pure 'v1:...' string")
			local ladSh = efDBMod.GetVariantLiveLadder(vKeyShadow, ladEcon, 200000, 3)
			check(ladSh and ladSh.minC == 200000 and ladSh.totalCount == 3
				and ladSh.isComplete == true and ladSh.capped == false
				and ladSh.maxScannedPrice == 300000 and #ladSh.prices == 3
				and ladSh.prices[1] == 200000 and ladSh.prices[2] == 250000 and ladSh.prices[3] == 300000,
				"F17: Partitioned ladder resolves info.itemKey + ResolveSuffixFromLink bonus-ID suffix cleanly")
			local ladAlt = efDBMod.GetVariantLiveLadder(vKeyAlt, ladEcon, 150000, 1)
			check(ladAlt and ladAlt.minC == 150000 and ladAlt.totalCount == 1 and #ladAlt.prices == 1,
				"F17: Secondary suffix variant partitioned into its own ladder")

			-- Owner & account exclusion + unit buyout ceil(buyout / qty) while keeping market-wide stats intact
			searchRows = {
				{ buyoutAmount = 180000, quantity = 1, containsOwnerItem = true, itemKey = { itemID = 10025, itemLevel = 0, itemSuffix = 0 } },
				{ buyoutAmount = 190000, quantity = 1, containsAccountItem = true, itemKey = { itemID = 10025, itemLevel = 0, itemSuffix = 0 } },
				{ buyoutAmount = 400001, quantity = 2, itemKey = { itemID = 10025, itemLevel = 0, itemSuffix = 0 } },
				{ buyoutAmount = 250000, quantity = 1, itemKey = { itemID = 10025, itemLevel = 0, itemSuffix = 0 } },
			}
			listenerFrame._scripts.OnEvent(listenerFrame, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 10025, itemLevel = 0, itemSuffix = 0 })
			local mkt10025 = efDBMod.GetVariantHistory("10025", ladEcon)
			check(mkt10025 and mkt10025.latest.minC == 200001 and mkt10025.latest.count == 3,
				"F17/P0-3: armoryVariantHist excludes owner/account listings (minC=200001, count=3)")
			local ladOwn = efDBMod.GetVariantLiveLadder("10025", ladEcon, 200001, 5)
			check(ladOwn and ladOwn.minC == 200001 and ladOwn.totalCount == 5 and #ladOwn.prices == 3
				and ladOwn.prices[1] == 200001 and ladOwn.prices[2] == 200001 and ladOwn.prices[3] == 250000,
				"F17: sessionLadders excludes owner & account items and divides ceil(400001/2)=200001 per unit")

			-- All-owner search removes any previous ladder for that variant
			searchRows = {
				{ buyoutAmount = 180000, quantity = 1, containsOwnerItem = true, itemKey = { itemID = 10025, itemLevel = 0, itemSuffix = 0 } },
			}
			listenerFrame._scripts.OnEvent(listenerFrame, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 10025, itemLevel = 0, itemSuffix = 0 })
			check(efDBMod.GetVariantLiveLadder("10025", ladEcon) == nil,
				"F17: All-owner search clears prior sessionLadder for variant")

			-- Two-sided +-2% staleness, browseCount mismatch & 900s TTL
			searchRows = {
				{ buyoutAmount = 50000, quantity = 1 },
				{ buyoutAmount = 60000, quantity = 1 },
			}
			simTime = efNow
			listenerFrame._scripts.OnEvent(listenerFrame, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 18407, itemLevel = 0, itemSuffix = 0 })
			check(efDBMod.GetVariantLiveLadder("18407", ladEcon, 50000, 2) ~= nil, "F17: Exact browseMinC & browseCount passes")
			check(efDBMod.GetVariantLiveLadder("18407", ladEcon, 49000, 2) ~= nil, "F17: -2% browseMinC boundary (49000) passes")
			check(efDBMod.GetVariantLiveLadder("18407", ladEcon, 51000, 2) ~= nil, "F17: +2% browseMinC boundary (51000) passes")
			check(efDBMod.GetVariantLiveLadder("18407", ladEcon, 48999, 2) == nil, "F17: Below -2% browseMinC (48999) rejected as stale")
			check(efDBMod.GetVariantLiveLadder("18407", ladEcon, 10000, 2) == nil, "F17: New 1g snipe under 5g ladder rejected as stale")
			check(efDBMod.GetVariantLiveLadder("18407", ladEcon, 51001, 2) == nil, "F17: Above +2% browseMinC (51001) rejected as stale")
			check(efDBMod.GetVariantLiveLadder("18407", ladEcon, 50000, 3) == nil, "F17: Uncapped browseCount mismatch (3~=2) rejected as stale")
			check(efDBMod.GetVariantLiveLadder("18407", ladEcon, 50000, nil) ~= nil, "F17: nil browseCount passes when minC matches")
			simTime = efNow + 900
			check(efDBMod.GetVariantLiveLadder("18407", ladEcon, 50000, 2) ~= nil, "F17: Ladder valid at exact 900s TTL boundary")
			simTime = efNow + 901
			check(efDBMod.GetVariantLiveLadder("18407", ladEcon, 50000, 2) == nil, "F17: Ladder expired at 901s (>900s TTL)")
			simTime = efNow

			-- IngestBrowseBatch invalidation on minPrice or totalQuantity change
			listenerFrame._scripts.OnEvent(listenerFrame, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 18407, itemLevel = 0, itemSuffix = 0 })
			efDBMod.IngestBrowseBatch({
				{ itemID = 18407, itemKey = { itemID = 18407, itemLevel = 0, itemSuffix = 0 }, minPrice = 50000, totalQuantity = 2 },
			}, ladEcon)
			check(efDBMod.GetVariantLiveLadder("18407", ladEcon, 50000, 2) ~= nil,
				"F17: Unchanged Browse minPrice & totalQuantity preserves sessionLadder")
			efDBMod.IngestBrowseBatch({
				{ itemID = 18407, itemKey = { itemID = 18407, itemLevel = 0, itemSuffix = 0 }, minPrice = 50000, totalQuantity = 3 },
			}, ladEcon)
			check(efDBMod.GetVariantLiveLadder("18407", ladEcon) == nil,
				"F17: Changed Browse totalQuantity invalidates sessionLadder inside IngestBrowseBatch")
			listenerFrame._scripts.OnEvent(listenerFrame, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 18407, itemLevel = 0, itemSuffix = 0 })
			efDBMod.IngestBrowseBatch({
				{ itemID = 18407, itemKey = { itemID = 18407, itemLevel = 0, itemSuffix = 0 }, minPrice = 49500, totalQuantity = 2 },
			}, ladEcon)
			check(efDBMod.GetVariantLiveLadder("18407", ladEcon) == nil,
				"F17: Changed Browse minPrice invalidates sessionLadder inside IngestBrowseBatch")

			-- Capped search (>64 results) sets isComplete=false, capped=true, #prices==16, allows browseCount > totalCount
			searchRows = {}
			for i = 1, 90 do
				searchRows[i] = { buyoutAmount = i * 1000, quantity = 1 }
			end
			listenerFrame._scripts.OnEvent(listenerFrame, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 14136, itemLevel = 0, itemSuffix = 0 })
			local ladCap = efDBMod.GetVariantLiveLadder("14136", ladEcon, 1000, 90)
			check(ladCap and ladCap.isComplete == false and ladCap.capped == true
				and #ladCap.prices == 16 and ladCap.prices[1] == 1000 and ladCap.prices[16] == 16000
				and ladCap.maxScannedPrice == 64000,
				"F17: >64 result search sets isComplete=false, capped=true, max 16 rungs, maxScannedPrice=64000")

			-- LRU 512 cap & touch promotion + economy switch clear
			local lruIDs = {}
			for id, rec in pairs(ArmoryData.GetAllItems()) do
				if (rec.q or 0) >= 2 and not ArmoryData.GetItemSuffixPool(id) then
					lruIDs[#lruIDs + 1] = id
					if #lruIDs >= 520 then break end
				end
			end
			table.sort(lruIDs)
			check(#lruIDs == 520, "F17: Collected 520 real equipment IDs for LRU 512 test")
			efDBMod.ClearSessionLadders()
			searchRows = { { buyoutAmount = 10000, quantity = 1 } }
			for i = 1, 512 do
				listenerFrame._scripts.OnEvent(listenerFrame, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = lruIDs[i], itemLevel = 0, itemSuffix = 0 })
			end
			-- Touch item 1 so item 2 becomes oldest
			check(efDBMod.GetVariantLiveLadder(tostring(lruIDs[1]), ladEcon) ~= nil, "F17: Touching 1st LRU item promotes it")
			for i = 513, 520 do
				listenerFrame._scripts.OnEvent(listenerFrame, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = lruIDs[i], itemLevel = 0, itemSuffix = 0 })
			end
			check(efDBMod.GetVariantLiveLadder(tostring(lruIDs[1]), ladEcon) ~= nil,
				"F17: Recently touched 1st item survives LRU 512 eviction")
			check(efDBMod.GetVariantLiveLadder(tostring(lruIDs[2]), ladEcon) == nil,
				"F17: Untouched 2nd item evicted by LRU 512 cap")
			check(efDBMod.GetVariantLiveLadder(tostring(lruIDs[520]), ladEcon) ~= nil,
				"F17: Newest 520th item present in sessionLadders")

			-- Economy switch clears prior sessionLadders
			freshNS.DetectActiveEconomy = function() return "EF-F17-OtherEcon" end
			listenerFrame._scripts.OnEvent(listenerFrame, "AUCTION_HOUSE_SHOW")
			check(efDBMod.GetVariantLiveLadder(tostring(lruIDs[520]), ladEcon) == nil,
				"F17: Switching economy on AUCTION_HOUSE_SHOW clears prior sessionLadders")
			listenerFrame._scripts.OnEvent(listenerFrame, "AUCTION_HOUSE_CLOSED")
		end

		_G.time = prevTimeEF
		_G.C_AuctionHouse = prevCAHEF
		_G.InCombatLockdown = prevCombatEF
		_G.C_Timer = prevTimerEF
		_G.CreateFrame = prevCFEF
		_G.debugprofilestop = prevProfEF
		_G.MerchantMasterDB = prevDBEF
	end
end

do
	-- Cluster 2: Cold/Warm base-ilvl key unification, byBaseLoadSig invalidation & variant history coalescing
	local c2Econ = "C2-KeyUnify"
	local c2DB = { ahPrices = {}, armoryMinPrices = {}, armoryMeta = {}, armoryVariantHist = {}, armoryWishlist = {} }
	_G.MerchantMasterDB = c2DB
	local origADIsLoaded = ArmoryData.IsLoaded
	local origADGetBase = ArmoryData.GetBaseItemLevel
	local origBC = ns.BoECatalog
	local coldFlag = false
	local bcLoaded = false
	local c2Day = 19700
	_G.time = function() return c2Day * 86400 end
	ArmoryData.IsLoaded = function() return coldFlag end
	ArmoryData.GetBaseItemLevel = function(id)
		if coldFlag and id == 99601 then return 55 end
		return nil
	end
	ns.BoECatalog = {
		IsLoaded = function() return bcLoaded end,
		GetBaseItemLevel = function(id)
			if bcLoaded and id == 99601 then return 55 end
			return nil
		end,
	}
	ArmoryDB.Init(c2DB)
	c2DB.armoryMeta[c2Econ] = { lastScanAt = c2Day * 86400, isPartial = false, completeSeq = 10 }
	c2DB.armoryMinPrices[c2Econ] = {
		["99601:0:0"] = "90000:5:100",
		["99601:55:0"] = "45000:7:105",
	}
	c2DB.armoryVariantHist[c2Econ] = {
		["99601:0:0"] = "v1:100,90000,0,0,2,2",
		["99601:55:0"] = "v1:105,45000,0,0,3,2",
	}

	-- Prime index with neither loaded (keys remain split -> 99601:0:0 returns 90000)
	local pPre = ArmoryDB.GetPrice("99601:0:0", c2Econ)
	check(pPre == 90000, "C2: Pre-load split index returns uncoalesced :0: price 90000 (got " .. tostring(pPre) .. ")")

	-- Load BoECatalog only (ArmoryData still Cold): byBaseLoadSig invalidates cache automatically!
	bcLoaded = true
	check(ArmoryDB.MakeKey(99601, 55, 0) == "99601" and ArmoryDB.MakeKey(99601, 55, -5) == "99601:0:-5",
		"C2: Cold BoECatalog.GetBaseItemLevel normalizes baseIlvl 55 to canonical base key")
	local pCold, liveCold, _, dayCold = ArmoryDB.GetPrice("99601:55:0", c2Econ)
	check(pCold == 45000, "C2: Cold ensureBaseIndex picks newer stale dayNum (105 @ 45000) over older :0: stale row (100 @ 90000) (got " .. tostring(pCold) .. ")")
	check(dayCold == 105, "C2: Cold ensureBaseIndex preserves newer dayNum 105 (got " .. tostring(dayCold) .. ")")
	check(liveCold == false, "C2: Cold ensureBaseIndex marks stale seq as not live")

	local hCold = ArmoryDB.GetVariantHistory("99601:55:0", c2Econ)
	check(hCold and hCold.days and #hCold.days == 2 and hCold.latest and hCold.latest.day == 105 and hCold.latest.minC == 45000,
		"C2: Cold GetVariantHistory coalesces :0: (day 100) and :55: (day 105) with latest = newest day")

	-- Flip ArmoryData loaded -> cache invalidates automatically via byBaseLoadSig and Warm parity matches Cold
	coldFlag = true
	local pWarm, _, _, dayWarm = ArmoryDB.GetPrice("99601:0:0", c2Econ)
	check(pWarm == 45000, "C2: Warm GetPrice matches Cold GetPrice after byBaseLoadSig invalidation (got " .. tostring(pWarm) .. ")")
	check(dayWarm == 105, "C2: Warm dayNum matches Cold dayNum (got " .. tostring(dayWarm) .. ")")
	local hWarm = ArmoryDB.GetVariantHistory("99601:0:0", c2Econ)
	check(hWarm and hWarm.days and #hWarm.days == 2 and hWarm.latest and hWarm.latest.day == 105 and hWarm.latest.minC == 45000,
		"C2: Warm GetVariantHistory matches Cold coalesced result")

	ArmoryData.IsLoaded = origADIsLoaded
	ArmoryData.GetBaseItemLevel = origADGetBase
	ns.BoECatalog = origBC
end

---------------------------------------------------------------------------------------------------
-- Wave 2 Slice S2 Regression Tests: Dedup, Owner Exclusion, Zero-Alloc Helpers & Epoch Split
---------------------------------------------------------------------------------------------------
do
	_G.time = function() return FIXED_TS end
	local s2Day = FIXED_DAY
	local s2Econ = "W2-S2"
	local s2DB = {
		armoryMinPrices = {
			[s2Econ] = {
				["10504:0:14340"] = "50000:5:" .. tostring(s2Day - 1),
				["10504:49:14340"] = "75000:6:" .. tostring(s2Day),   -- higher seenSeq wins
				["10025"] = "40000:6:" .. tostring(s2Day),
				["10025:55:0"] = "35000:6:" .. tostring(s2Day),      -- equal seenSeq -> lower copper wins
				["18407:0:0"] = "25000:6:" .. tostring(s2Day),       -- legacy :0:0 -> bare id
			},
		},
		armoryVariantHist = {
			[s2Econ] = {
				["10504:0:14340"] = "v1:" .. tostring(s2Day - 1) .. ",50000,0,0,1,2",
				["10504:49:14340"] = "v1:" .. tostring(s2Day) .. ",75000,80000,78000,3,3",
				["10025"] = "v1:" .. tostring(s2Day) .. ",40000,42000,41000,2,3",
				["10025:55:0"] = "v1:" .. tostring(s2Day) .. ",35000,0,0,1,0",
			},
		},
		armoryMeta = {
			[s2Econ] = { completeSeq = 6, lastScanAt = FIXED_TS, isPartial = false },
		},
		armoryWishlist = {},
	}
	_G.MerchantMasterDB = s2DB
	ArmoryDB.Init(s2DB)

	-- 1. DeduplicateCanonicalKeys
	local cp, ch = ArmoryDB.DeduplicateCanonicalKeys(s2Econ)
	check(cp == 3 and ch >= 2, "S2: DeduplicateCanonicalKeys collapses 3 price dups and merges hist (cp=" .. tostring(cp) .. ", ch=" .. tostring(ch) .. ")")
	check(s2DB.armoryMinPrices[s2Econ]["10504:49:14340"] == nil and s2DB.armoryMinPrices[s2Econ]["10504:0:14340"] == "75000:6:" .. tostring(s2Day),
		"S2: Dedup keeps highest seenSeq (6 -> 75000)")
	check(s2DB.armoryMinPrices[s2Econ]["10025:55:0"] == nil and s2DB.armoryMinPrices[s2Econ]["10025"] == "35000:6:" .. tostring(s2Day),
		"S2: Dedup keeps lowest copper on equal seenSeq (35000)")
	check(s2DB.armoryMinPrices[s2Econ]["18407:0:0"] == nil and s2DB.armoryMinPrices[s2Econ]["18407"] == "25000:6:" .. tostring(s2Day),
		"S2: Dedup collapses legacy id:0:0 into bare id")
	local mHist = ArmoryDB.GetVariantHistory("10504:0:14340", s2Econ)
	check(mHist and mHist.dayCount == 2 and mHist.latest and mHist.latest.minC == 75000 and mHist.latest.hasDepth == true,
		"S2: Dedup merges armoryVariantHist days cleanly")
	local cHist = ArmoryDB.GetVariantHistory("10025", s2Econ)
	check(cHist and cHist.latest and cHist.latest.minC == 35000 and cHist.latest.medC == 42000 and cHist.latest.hasDepth == true,
		"S2: Dedup merges same-day hist fields preserving verified depth")

	-- 2. Zero-alloc helpers: GetPriceRaw, GetVariantHistoryFlat, GetVariantLiveStatsRaw
	local prC, prLive, prSeq, prDay = ArmoryDB.GetPriceRaw("10504:0:14340", s2Econ)
	local pC, pLive, pSeq, pDay = ArmoryDB.GetPrice("10504:0:14340", s2Econ)
	check(prC == 75000 and prC == pC and prLive == pLive and prSeq == pSeq and prDay == pDay,
		"S2: GetPriceRaw matches GetPrice exactly")
	local fArr, fCnt = ArmoryDB.GetVariantHistoryFlat("10504:0:14340", s2Econ)
	check(type(fArr) == "table" and fCnt == 2 and fArr[7] == s2Day and fArr[8] == 75000 and fArr[9] == 80000 and fArr[10] == 78000 and fArr[11] == 3 and fArr[12] == 3,
		"S2: GetVariantHistoryFlat returns stride-6 numeric array matching history")
	local lsMin, lsMed, lsSec, lsCnt, lsDay, lsLive, lsDepth, lsSeq = ArmoryDB.GetVariantLiveStatsRaw("10504:0:14340", s2Econ)
	local lsTbl = ArmoryDB.GetVariantLiveStats("10504:0:14340", s2Econ)
	check(lsMin == lsTbl.minC and lsMed == lsTbl.medC and lsSec == lsTbl.secondC and lsCnt == lsTbl.count
		and lsDay == lsTbl.dayNum and lsLive == lsTbl.isLive and lsDepth == lsTbl.hasDepth and lsSeq == 6,
		"S2: GetVariantLiveStatsRaw matches GetVariantLiveStats exactly")
	-- Warm zero-alloc verification
	local savedSec, savedSecT = _G.issecretvalue, _G.issecrettable
	_G.issecretvalue, _G.issecrettable = nil, nil
	collectgarbage("collect")
	local memBefore = collectgarbage("count")
	for _ = 1, 200 do
		ArmoryDB.GetPriceRaw("10504:0:14340", s2Econ)
		ArmoryDB.GetVariantHistoryFlat("10504:0:14340", s2Econ)
		ArmoryDB.GetVariantLiveStatsRaw("10504:0:14340", s2Econ)
	end
	local memDelta = collectgarbage("count") - memBefore
	_G.issecretvalue, _G.issecrettable = savedSec, savedSecT
	check(memDelta < 2, "S2: Warm zero-alloc helpers allocate ~0 KB (delta=" .. tostring(memDelta) .. " KB)")

	-- 3. containsOwnerItem exclusion in handleItemSearchResultsUpdated + ladderEpoch/pricesEpoch separation
	local prevCAH = _G.C_AuctionHouse
	local prevDet = ns.DetectActiveEconomy
	local prevCur = ns.CurrentEconomyInfo
	local wasShownS2 = app.panel and app.panel:IsShown()
	if wasShownS2 then app.panel:Hide() end
	ns.DetectActiveEconomy = function() return s2Econ end
	ns.CurrentEconomyInfo = function() return { key = s2Econ, effectiveKey = s2Econ, buttonLabel = s2Econ, label = s2Econ } end
	local repFrame = nil
	for _, f in ipairs(createdFrames) do
		if f._events and f._events.REPLICATE_ITEM_LIST_UPDATE and f._events.ITEM_SEARCH_RESULTS_UPDATED then repFrame = f; break end
	end
	check(repFrame ~= nil, "S2: Captured ITEM_SEARCH_RESULTS_UPDATED frame")
	if repFrame then
		repFrame._scripts.OnEvent(repFrame, "AUCTION_HOUSE_SHOW")
		local searchRows = {
			{ itemKey = { itemID = 10025, itemLevel = 0, itemSuffix = 0 }, buyoutAmount = 10000, quantity = 1, containsOwnerItem = true },
			{ itemKey = { itemID = 10025, itemLevel = 0, itemSuffix = 0 }, buyoutAmount = 35000, quantity = 1, containsOwnerItem = false },
			{ itemKey = { itemID = 10025, itemLevel = 0, itemSuffix = 0 }, buyoutAmount = 45000, quantity = 1, containsAccountItem = false },
		}
		_G.C_AuctionHouse = {
			HasFullItemSearchResults = function() return true end,
			GetNumItemSearchResults = function() return #searchRows end,
			GetItemSearchResultInfo = function(_, i) return searchRows[i] end,
		}
		local metaBefore = ArmoryDB.GetScanMetaLight(s2Econ)
		repFrame._scripts.OnEvent(repFrame, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 10025, itemLevel = 0, itemSuffix = 0 })
		local metaAfter = ArmoryDB.GetScanMetaLight(s2Econ)
		check(ArmoryDB.GetPrice("10025", s2Econ) == 35000,
			"S2: containsOwnerItem listing (10000) excluded from min price (stays 35000)")
		local lad = ArmoryDB.GetVariantLiveLadder("10025", s2Econ, 35000, 3)
		check(lad ~= nil and lad.totalCount == 3 and #lad.prices == 2 and lad.prices[1] == 35000 and lad.prices[2] == 45000,
			"S2: Session ladder keeps totalCount=3 and non-owner rungs [35000, 45000]")
		check(metaAfter.pricesEpoch == metaBefore.pricesEpoch,
			"S2: Ladder/hist-only search update does NOT bump pricesEpoch")
		check(metaAfter.ladderEpoch > metaBefore.ladderEpoch and metaAfter.histEpoch > metaBefore.histEpoch,
			"S2: Ladder/hist-only search update bumps ladderEpoch and histEpoch")

		-- Round 2 P1-4: single-item search must not downgrade newer highSeq entry to completeSeq
		local hiSeq = (s2DB.armoryMeta[s2Econ].completeSeq or 6) + 3
		s2DB.armoryMeta[s2Econ].highSeq = hiSeq
		s2DB.armoryMinPrices[s2Econ]["10025"] = "40000:" .. tostring(hiSeq) .. ":" .. tostring(s2Day)
		ArmoryDB.Init(s2DB)
		searchRows = {
			{ itemKey = { itemID = 10025, itemLevel = 0, itemSuffix = 0 }, buyoutAmount = 55000, quantity = 1, containsOwnerItem = false },
		}
		repFrame._scripts.OnEvent(repFrame, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 10025, itemLevel = 0, itemSuffix = 0 })
		local pAfterHi, sAfterHi = ArmoryDB.UnpackEntry(s2DB.armoryMinPrices[s2Econ]["10025"])
		check(pAfterHi == 40000 and sAfterHi == hiSeq,
			"R2-P1-4: higher-price single-item search preserves newer highSeq entry (got p=" .. tostring(pAfterHi) .. " seq=" .. tostring(sAfterHi) .. ")")

		searchRows = {
			{ itemKey = { itemID = 10025, itemLevel = 0, itemSuffix = 0 }, buyoutAmount = 30000, quantity = 1, containsOwnerItem = false },
		}
		repFrame._scripts.OnEvent(repFrame, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 10025, itemLevel = 0, itemSuffix = 0 })
		local pAfterLo, sAfterLo = ArmoryDB.UnpackEntry(s2DB.armoryMinPrices[s2Econ]["10025"])
		check(pAfterLo == 30000 and sAfterLo == hiSeq,
			"R2-P1-4: lower-price single-item search updates price while preserving highSeq (got p=" .. tostring(pAfterLo) .. " seq=" .. tostring(sAfterLo) .. ")")
	end

	-- Round 2 P0-1: unknown bonus sentinel (suf <= -1000001) must never collide with id + 1 in BoECatalog staticCache
	if ns.BoECatalog and ns.BoECatalog.EnsureLoaded then
		ns.BoECatalog.EnsureLoaded()
		local idA, idB = nil, nil
		for cand = 1000, 30000 do
			if ns.BoECatalog.GetItemIfLoaded(cand) and ns.BoECatalog.GetItemIfLoaded(cand + 1) then
				idA, idB = cand, cand + 1
				break
			end
		end
		check(idA ~= nil and idB == idA + 1, "R2-P0-1: found adjacent catalog items for collision check")
		if idA and idB then
			local sdA = ns.BoECatalog.GetStaticDemand(idA, -1001234)
			local sdB = ns.BoECatalog.GetStaticDemand(idB, -1234)
			check(sdA ~= nil and sdB ~= nil and sdA ~= sdB,
				"R2-P0-1: unknown sentinel suffix on idA does not collide with idA+1 staticCache entry")
			local sdAAgain = ns.BoECatalog.GetStaticDemand(idA, -1001234)
			check(sdAAgain == sdA, "R2-P0-1: unknown sentinel suffix caches cleanly under staticCacheIlv")
		end
	end

	-- Track A P0: Anti-Bait Ingestion Merge, Intraday Self-Healing, Spike Guard & Log-Body Median (4 tests)
	do
		local p0Econ = "Normal-Horde-P0"
		local p0Day = math.floor(FIXED_TS / 86400)
		local p0DB = {
			armoryMinPrices = { [p0Econ] = {} },
			armoryVariantHist = { [p0Econ] = {} },
			armoryMeta = { [p0Econ] = { completeSeq = 1, lastScanAt = FIXED_TS, isPartial = false } },
			armoryWishlist = {},
		}
		_G.MerchantMasterDB = p0DB
		ArmoryDB.Init(p0DB)

		-- P0-1: Upward 99g unverified Browse bait NEVER locks armoryVariantHist or armoryMinPrices,
		-- AND when verified depth DOES reject <0.25x Browse, count=63 is NEVER grafted onto oldMinC!
		ArmoryDB.BeginScanSession(p0Econ)
		ArmoryDB.IngestBrowseBatch({
			{ itemID = 10025, itemKey = { itemID = 10025, itemLevel = 0, itemSuffix = 0 }, minPrice = 999955, totalQuantity = 1 },
		}, p0Econ)
		ArmoryDB.FinishBrowseScan(p0Econ, false)
		ArmoryDB.BeginScanSession(p0Econ)
		ArmoryDB.IngestBrowseBatch({
			{ itemID = 10025, itemKey = { itemID = 10025, itemLevel = 0, itemSuffix = 0 }, minPrice = 300, totalQuantity = 3 },
		}, p0Econ)
		ArmoryDB.FinishBrowseScan(p0Econ, false)
		local hUp = ArmoryDB.GetVariantHistory("10025", p0Econ)
		local pUp = ArmoryDB.GetPrice("10025", p0Econ)
		check(hUp and hUp.latest and hUp.latest.minC == 300 and hUp.latest.count == 3 and pUp == 300,
			"P0-1a: Unverified 99g Browse bait overwritten by normal 3s Browse (minC=" .. tostring(hUp and hUp.latest and hUp.latest.minC) .. ")")

		-- Direct IngestBrowseBatch (not session) must also NOT lock on Browse-only prior (oldHasDepth == false)
		p0DB.armoryMinPrices[p0Econ]["18407"] = "999955:2:" .. tostring(p0Day)
		p0DB.armoryVariantHist[p0Econ]["18407"] = string.format("v1:%d,999955,0,0,1,2", p0Day)
		p0DB.armoryMeta[p0Econ].completeSeq = 2
		ArmoryDB.Init(p0DB)
		ArmoryDB.IngestBrowseBatch({
			{ itemID = 18407, itemKey = { itemID = 18407, itemLevel = 0, itemSuffix = 0 }, minPrice = 1698, totalQuantity = 63 },
		}, p0Econ)
		local pDirect = ArmoryDB.GetPrice("18407", p0Econ)
		local hDirect = ArmoryDB.GetVariantHistory("18407", p0Econ)
		check(pDirect == 1698 and hDirect and hDirect.latest and hDirect.latest.minC == 1698 and hDirect.latest.count == 63,
			"P0-1b: Direct IngestBrowseBatch does not lock Browse-only 99g prior (pDirect=" .. tostring(pDirect) .. ")")

		-- Verified depth day (flags=3, secondC=55000) rejects <0.25x Browse AND preserves old count=4 (NEVER grafts 63!)
		p0DB.armoryMinPrices[p0Econ]["14136"] = "50000:2:" .. tostring(p0Day)
		p0DB.armoryVariantHist[p0Econ]["14136"] = string.format("v1:%d,50000,60000,55000,4,3", p0Day)
		ArmoryDB.Init(p0DB)
		ArmoryDB.BeginScanSession(p0Econ)
		ArmoryDB.IngestBrowseBatch({
			{ itemID = 14136, itemKey = { itemID = 14136, itemLevel = 0, itemSuffix = 0 }, minPrice = 1000, totalQuantity = 63 },
		}, p0Econ)
		ArmoryDB.FinishBrowseScan(p0Econ, false)
		local hVer = ArmoryDB.GetVariantHistory("14136", p0Econ)
		check(hVer and hVer.latest and hVer.latest.minC == 50000 and hVer.latest.count == 4 and hVer.latest.hasDepth == true,
			"P0-1c: Verified depth rejects <0.25x Browse without grafting count=63 (cnt=" .. tostring(hVer and hVer.latest and hVer.latest.count) .. ")")

		-- P0-2: Downward 2s Browse lowball self-heals immediately on next complete Browse scan
		p0DB.armoryVariantHist[p0Econ]["12998"] = string.format("v1:%d,200,0,0,1,2", p0Day)
		ArmoryDB.Init(p0DB)
		ArmoryDB.BeginScanSession(p0Econ)
		ArmoryDB.IngestBrowseBatch({
			{ itemID = 12998, itemKey = { itemID = 12998, itemLevel = 0, itemSuffix = 0 }, minPrice = 40000, totalQuantity = 2 },
		}, p0Econ)
		ArmoryDB.FinishBrowseScan(p0Econ, false)
		local hHeal = ArmoryDB.GetVariantHistory("12998", p0Econ)
		check(hHeal and hHeal.latest and hHeal.latest.minC == 40000 and hHeal.latest.count == 2,
			"P0-2: Downward 2s Browse lowball self-heals to 40000 on next complete scan (got minC=" .. tostring(hHeal and hHeal.latest and hHeal.latest.minC) .. ")")

		-- P0-3: Off-hours {99g, 99g} depth click does NOT overwrite clean 3s Browse day
		local spikeBuyouts = { 990000, 990000 }
		_G.C_AuctionHouse = {
			GetNumItemSearchResults = function() return #spikeBuyouts end,
			GetItemSearchResultInfo = function(_, idx)
				return { buyoutAmount = spikeBuyouts[idx], quantity = 1 }
			end,
		}
		p0DB.armoryVariantHist[p0Econ]["10025"] = string.format("v1:%d,300,0,0,3,2", p0Day)
		ArmoryDB.Init(p0DB)
		ns.DetectActiveEconomy = function() return p0Econ end
		if type(ArmoryDB.IngestItemSearchResults) == "function" then
			ArmoryDB.IngestItemSearchResults({ itemID = 10025, itemLevel = 0, itemSuffix = 0 }, p0Econ)
		else
			ArmoryDB.BeginScanSession(p0Econ)
			ArmoryDB.IngestReplicateRow("|Hitem:10025|h[Shadoweave Mask]|h", 990000, nil, p0Econ, 2)
			ArmoryDB.IngestReplicateRow("|Hitem:10025|h[Shadoweave Mask]|h", 990000, nil, p0Econ, 2)
			ArmoryDB.FinishBrowseScan(p0Econ, true)
		end
		local hSpike = ArmoryDB.GetVariantHistory("10025", p0Econ)
		check(hSpike and hSpike.latest and hSpike.latest.minC == 300 and hSpike.latest.medC == 0 and hSpike.latest.hasDepth == false,
			"P0-3: Off-hours {99g, 99g} 2-listing depth spike does NOT overwrite clean 3s Browse day (medC=" .. tostring(hSpike and hSpike.latest and hSpike.latest.medC) .. ")")

		-- P0-4: Log-body sample median via MarketDefense strips {3s09c, 99g99s55c} -> 309 AND {2s, 4g50s, 4g60s, 4g80s} -> ~4g55s
		local m1 = ns.MarketDefense.NormalizeSeriesInto(nil, { 309, 999955 }, 2, true, true)
		local m2 = ns.MarketDefense.NormalizeSeriesInto(nil, { 200, 45000, 46000, 48000 }, 4, true, true)
		check(m1 == 309, "P0-4a: Log-body collapses {3s09c, 99g99s55c} to 309c (got " .. tostring(m1) .. ")")
		check(m2 >= 45000 and m2 <= 46500, "P0-4b: Log-body strips 2s lowball in {2s, 4g50s, 4g60s, 4g80s} (got " .. tostring(m2) .. ")")
	end
	_G.C_AuctionHouse = prevCAH
	ns.DetectActiveEconomy = prevDet
	ns.CurrentEconomyInfo = prevCur
	if wasShownS2 then app.panel:Show() end
end

_G.time = savedTime
_G.MerchantMasterDB = savedDB
if savedDB then ArmoryDB.Init(savedDB) end

print(string.format("PASS: test_armory (%d assertions)", assertions))
