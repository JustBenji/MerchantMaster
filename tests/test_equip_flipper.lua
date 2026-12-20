-- Comprehensive Offline Lua 5.1 Verification Suite for Equipment Flipper
-- Pure ASCII, zero state leakage, exercises all 10 required test groups:
--   1. Host Wiring, Lazy Boot & Zero Sidebar Cramping
--   2. ArmoryDB Variant History & Passive Depth
--   3. 4-Tier Pricing Hierarchy & Cold-Start
--   4. Acyclic Demand/Breadth & 1/N Crafted Glut
--   5. Forever Deposit Burn & Neutral Economy
--   6. Macro Overview & Drill-Down
--   7. Market Tests & Analytics/Store + Capture Reconciliation
--   8. Protected Verify / Buy & Cross-Links
--   9. Themes, Contrast & Performance Hygiene
--  10. Bytecode OP_SETGLOBAL == 0 Scanner

local testsDir = (debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./"
local ns, createdFrames, host = dofile(testsDir .. "host_fixture.lua")
local app = ns.app
local Theme = ns.Theme
local API = _G.MerchantMasterAPI

local assertions = 0
local function check(ok, msg)
	assertions = assertions + 1
	if not ok then
		error("EQUIP FLIPPER TEST FAIL [" .. assertions .. "]: " .. tostring(msg), 2)
	end
end

local function eq(actual, expected, msg)
	check(actual == expected, string.format("%s (got %s, expected %s)", tostring(msg), tostring(actual), tostring(expected)))
end

local function approx(a, b, eps, msg)
	eps = eps or 0.01
	check(type(a) == "number" and type(b) == "number" and math.abs(a - b) <= eps,
		string.format("%s (got %s, expected %s +/- %s)", tostring(msg), tostring(a), tostring(b), tostring(eps)))
end

local function stripWoWColors(s)
	return tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
end

local function clickBtn(btn, mouseButton)
	check(btn ~= nil and type(btn.GetScript) == "function" and type(btn:GetScript("OnClick")) == "function",
		"button must expose OnClick handler")
	btn:GetScript("OnClick")(btn, mouseButton or "LeftButton")
end

local function isDescendantOf(frame, ancestor)
	local cur = frame
	local guard = 0
	while cur and guard < 60 do
		if cur == ancestor then return true end
		cur = (type(cur.GetParent) == "function" and cur:GetParent()) or cur._parent
		guard = guard + 1
	end
	return false
end

local EFE = ns.EquipFlipperEngine
local EFUI = ns.EquipFlipperUI
local ArmoryData = ns.ArmoryData
local ArmoryDB = ns.ArmoryDB
local ArmoryEngine = ns.ArmoryEngine
local SniperEngine = ns.SniperEngine
local Store = ns.Analytics and ns.Analytics.Store
local Capture = ns.Analytics and ns.Analytics.Capture

check(type(EFE) == "table", "ns.EquipFlipperEngine loaded")
check(type(EFUI) == "table", "ns.EquipFlipperUI loaded")
check(type(ArmoryData) == "table", "ns.ArmoryData loaded")
check(type(ArmoryDB) == "table", "ns.ArmoryDB loaded")
check(type(ArmoryEngine) == "table", "ns.ArmoryEngine loaded")
check(type(SniperEngine) == "table", "ns.SniperEngine loaded")
check(type(Store) == "table" and type(Capture) == "table", "ns.Analytics Store & Capture loaded")

---------------------------------------------------------------------------------------------------
-- GROUP 1: Host Wiring, Lazy Boot & Zero Sidebar Cramping
---------------------------------------------------------------------------------------------------
do
	-- 1A. Lazy boot: ArmoryData stays unloaded until Armory or Equipment Flipper is actually built/opened
	check(type(ArmoryData.IsLoaded) == "function" and ArmoryData.IsLoaded() == false,
		"G1: Zero login decode: ArmoryData.IsLoaded() == false at boot before opening Equipment Flipper")

	-- 1B. Exact TOC file count matching catalog_counts.lua and load order right after Data_DisenchantMeta.lua and UI_Sniper.lua
	check(type(ns.BoECatalog) == "table" and ns.BoECatalog.IsLoaded() == false,
		"G1: Zero login decode: BoECatalog.IsLoaded() == false at boot before opening Equipment Flipper")
	eq(#host.tocFiles, host.COUNTS.tocFiles, "G1: MerchantMaster.toc matches catalog_counts.tocFiles")
	check(host.COUNTS.tocFiles >= 74, "G1: catalog_counts.tocFiles >= 74")
	local tocIdx = {}
	for i, fname in ipairs(host.tocFiles) do
		tocIdx[fname] = i
	end
	check(tocIdx["Data_DisenchantMeta.lua"] ~= nil and tocIdx["Data_BoECatalog.lua"] ~= nil,
		"G1: Data_DisenchantMeta.lua and Data_BoECatalog.lua present in TOC")
	eq(tocIdx["Data_BoECatalog.lua"], tocIdx["Data_DisenchantMeta.lua"] + 1,
		"G1: Data_BoECatalog.lua loads immediately after Data_DisenchantMeta.lua")
	check(tocIdx["UI_Sniper.lua"] ~= nil and tocIdx["EquipFlipperEngine.lua"] ~= nil and tocIdx["UI_EquipFlipper.lua"] ~= nil,
		"G1: UI_Sniper.lua, EquipFlipperEngine.lua, and UI_EquipFlipper.lua present in TOC")
	eq(tocIdx["EquipFlipperEngine.lua"], tocIdx["UI_Sniper.lua"] + 1,
		"G1: EquipFlipperEngine.lua loads immediately after UI_Sniper.lua")
	eq(tocIdx["UI_EquipFlipper.lua"], tocIdx["EquipFlipperEngine.lua"] + 1,
		"G1: UI_EquipFlipper.lua loads immediately after EquipFlipperEngine.lua")

	-- 1C. API registration, sortState, currency section, and slash catalog
	check(type(API) == "table" and type(API.RegisterEquipFlipper) == "function",
		"G1: MerchantMasterAPI.RegisterEquipFlipper is registered")
	eq(app.equipFlipperProvider, EFUI, "G1: app.equipFlipperProvider bound to ns.EquipFlipperUI")
	check(type(app.sortState.equip_flipper) == "table" and app.sortState.equip_flipper.col == "netProfit"
		and app.sortState.equip_flipper.asc == false,
		"G1: app.sortState.equip_flipper defaults to netProfit descending")
	eq(app._currencySectionByTab and app._currencySectionByTab.equip_flipper, "table_equip_flipper",
		"G1: app._currencySectionByTab.equip_flipper maps to table_equip_flipper")
	local hasCurrencySec = false
	for _, sec in ipairs(Theme.CURRENCY_SECTIONS or {}) do
		if sec.key == "table_equip_flipper" then
			hasCurrencySec = true
			break
		end
	end
	check(hasCurrencySec, "G1: Theme.CURRENCY_SECTIONS includes table_equip_flipper")

	-- 1D. Zero Sidebar Cramping: exactly 25 sidebar items & untouched 13px (custom) / 16px (standard) heights
	local ui = app.ui
	eq(#ui.navOrder, 25, "G1: Sidebar preserves exact 25 nav buttons (zero 26th button added)")
	check(ui.navBtns.equip_flipper == nil, "G1: Sidebar does NOT add an equip_flipper button")
	local origSkin = API.GetSkin()
	local origMode = Theme.GetUserMode and Theme.GetUserMode() or Theme.GetMode()

	API.SetSkin("goblin")
	for idx, nb in ipairs(ui.navOrder) do
		eq(nb:GetHeight(), 13, "G1: Custom skin sidebar nav #" .. idx .. " retains 13px height")
	end
	API.SetSkin("standard")
	for idx, nb in ipairs(ui.navOrder) do
		eq(nb:GetHeight(), 16, "G1: Standard skin sidebar nav #" .. idx .. " retains 16px height")
	end
	API.SetSkin(origSkin)
	Theme.SetMode(origMode)

	-- 1E. Slash commands: PUBLIC_SLASH_COMMANDS + /mm flip|flipper|equipflip|equip
	local hasFlipSlash = false
	for _, entry in ipairs(app.PUBLIC_SLASH_COMMANDS or {}) do
		if entry.cmd == "/mm flip" then
			hasFlipSlash = true
			break
		end
	end
	check(hasFlipSlash, "G1: PUBLIC_SLASH_COMMANDS advertises /mm flip")

	for _, cmd in ipairs({ "flip", "flipper", "equipflip", "equip" }) do
		app.panel:Hide()
		app.activeTab = "dashboard"
		_G.SlashCmdList.MERCHANTMASTER(cmd)
		check(app.panel:IsShown() and app.activeTab == "equip_flipper",
			"G1: /mm " .. cmd .. " opens panel on equip_flipper tab")
	end

	-- 1F. Sniper Workspace Bar switching (Gap / Vendor / DE <-> Equipment Flipper)
	app.setTab("sniper_gap")
	eq(app.activeTab, "sniper_gap", "G1: Switched to sniper_gap")
	local sViews = ns.UISniper and ns.UISniper.GetViews and ns.UISniper.GetViews()
	check(type(sViews) == "table" and sViews.workspaceBar ~= nil and sViews.contentHost ~= nil,
		"G1: UI_Sniper.GetViews() exposes workspaceBar and contentHost")
	check(type(sViews.workspaceButtons) == "table" and sViews.workspaceButtons.equip_flipper ~= nil,
		"G1: Sniper Workspace Bar includes Equipment Flipper button")
	clickBtn(sViews.workspaceButtons.equip_flipper)
	eq(app.activeTab, "equip_flipper", "G1: Clicking Equipment Flipper on Sniper Workspace Bar switches to equip_flipper")
	check(EFUI.GetView() ~= nil and EFUI.GetView():IsShown(), "G1: EquipFlipper view shown after workspace switch")
	check(EFUI._test and EFUI._test.workspaceBar ~= nil and EFUI._test.workspaceButtons ~= nil,
		"G1: UI_EquipFlipper exposes matching Sniper Workspace Bar")
	clickBtn(EFUI._test.workspaceButtons.sniper_vendor)
	eq(app.activeTab, "sniper_vendor", "G1: Clicking Vendor Sniper on EquipFlipper Workspace Bar switches to sniper_vendor")
	clickBtn(sViews.workspaceButtons.equip_flipper)
	eq(app.activeTab, "equip_flipper", "G1: Switched back to equip_flipper from Vendor Sniper")

	-- 1G. Armory 'Flipper' quick button + compact < 980px re-anchor to modeTabs.wishlist + scanAgePill 710 threshold
	app.setTab("armory")
	eq(app.activeTab, "armory", "G1: Switched to armory tab")
	local armUI = ns.ArmoryUI
	local armTH = armUI and (armUI._test or armUI.testHandles)
	check(type(armTH) == "table" and armTH.flipperQuickBtn ~= nil and armTH.scanAgePill ~= nil,
		"G1: UI_Armory exposes flipperQuickBtn and scanAgePill testHandles")

	-- Width 680 (< 980 compact -> rightW = 680 < 710): re-anchored to modeTabs.wishlist, scanAgePill hidden
	armUI.Layout(680, 600, true)
	local p680, rel680, rp680 = armTH.flipperQuickBtn:GetPoint(1)
	eq(p680, "LEFT", "G1: Armory 680px flipperQuickBtn point == LEFT")
	eq(rel680, armTH.modeTabs.wishlist, "G1: Armory 680px (<980 compact) re-anchors flipperQuickBtn to modeTabs.wishlist")
	eq(rp680, "RIGHT", "G1: Armory 680px flipperQuickBtn relativePoint == RIGHT")
	eq(armTH.flipperQuickBtn:IsShown(), true, "G1: Armory 680px shows flipperQuickBtn (680 >= 520)")
	eq(armTH.scanAgePill.frame:IsShown(), false, "G1: Armory 680px hides scanAgePill (680 < 710) to avoid overlap")

	-- Width 710 (< 980 compact -> rightW = 710 >= 710): re-anchored to modeTabs.wishlist, scanAgePill shown
	armUI.Layout(710, 600, true)
	local _, rel710 = armTH.flipperQuickBtn:GetPoint(1)
	eq(rel710, armTH.modeTabs.wishlist, "G1: Armory 710px (<980 compact) keeps flipperQuickBtn anchored to modeTabs.wishlist")
	eq(armTH.flipperQuickBtn:IsShown(), true, "G1: Armory 710px shows flipperQuickBtn")
	eq(armTH.scanAgePill.frame:IsShown(), true, "G1: Armory 710px shows scanAgePill (rightW == 710 >= 710)")

	-- Width 980 (wide split: rightW = 980 - 348 = 632 < 710): anchored to enchantsQuickBtn, scanAgePill hidden (non-overlap)
	armUI.Layout(980, 600, true)
	local _, rel980 = armTH.flipperQuickBtn:GetPoint(1)
	eq(rel980, armTH.enchantsQuickBtn, "G1: Armory 980px wide anchors flipperQuickBtn to enchantsQuickBtn")
	eq(armTH.flipperQuickBtn:IsShown(), true, "G1: Armory 980px shows flipperQuickBtn (rightW=632 >= 580)")
	eq(armTH.scanAgePill.frame:IsShown(), false, "G1: Armory 980px hides scanAgePill (rightW=632 < 710) preventing toolbar overlap")

	-- Width 1080 (wide split: rightW = 1080 - 348 = 732 >= 710): anchored to enchantsQuickBtn, scanAgePill shown
	armUI.Layout(1080, 600, true)
	local _, rel1080 = armTH.flipperQuickBtn:GetPoint(1)
	eq(rel1080, armTH.enchantsQuickBtn, "G1: Armory 1080px wide anchors flipperQuickBtn to enchantsQuickBtn")
	eq(armTH.flipperQuickBtn:IsShown(), true, "G1: Armory 1080px shows flipperQuickBtn")
	eq(armTH.scanAgePill.frame:IsShown(), true, "G1: Armory 1080px shows scanAgePill (rightW=732 >= 710)")

	-- Clicking Armory 'Flipper' button switches to Equipment Flipper
	clickBtn(armTH.flipperQuickBtn)
	eq(app.activeTab, "equip_flipper", "G1: Clicking Armory Flipper button opens equip_flipper tab")
end

-- Ensure ArmoryData is loaded for engine/data groups below
ArmoryData.EnsureLoaded()

---------------------------------------------------------------------------------------------------
-- GROUP 2: ArmoryDB Variant History & Passive Depth
---------------------------------------------------------------------------------------------------
do
	local efEcon = "EF-G2-Horde"
	local FIXED_TS = 1796083200
	local efDay = math.floor(FIXED_TS / 86400)
	local efNow = efDay * 86400 + 3600

	local prevTime = _G.time
	local prevCAH = _G.C_AuctionHouse
	local prevCombat = _G.InCombatLockdown
	local prevTimer = _G.C_Timer
	local prevCF = _G.CreateFrame
	local prevProf = _G.debugprofilestop
	local prevDB = _G.MerchantMasterDB

	local simTime = efNow
	local inCombat = false
	_G.time = function() return simTime end
	_G.InCombatLockdown = function() return inCombat end
	_G.debugprofilestop = nil

	local freshNS = {
		ArmoryData = ArmoryData,
		DetectActiveEconomy = function() return efEcon end,
	}
	local dbChunk = assert(loadfile(host.addonDir .. "ArmoryDB.lua"))
	dbChunk("MerchantMaster", freshNS)
	local adb = freshNS.ArmoryDB

	local db = {}
	_G.MerchantMasterDB = db
	adb.Init(db)

	local listenerFrame = nil
	_G.CreateFrame = function(ft, n, p, tpl)
		local f = prevCF(ft, n, p, tpl)
		listenerFrame = f
		return f
	end
	adb.InstallPassiveReplicateListener()
	_G.CreateFrame = prevCF
	check(listenerFrame ~= nil and listenerFrame._events and listenerFrame._events.ITEM_SEARCH_RESULTS_UPDATED == true,
		"G2: InstallPassiveReplicateListener registers ITEM_SEARCH_RESULTS_UPDATED")

	-- 2A. Browse scan: qty >= 2 NEVER poisons secondC; medC=0, secondC=0, flags=2; armoryMinPrices byte-immutable
	local qTimer = {}
	_G.C_Timer = { After = function(_, fn) qTimer[#qTimer + 1] = fn end }
	adb.BeginScanSession(efEcon)
	adb.IngestBrowseBatch({
		{ itemID = 10025, itemKey = { itemID = 10025, itemLevel = 0, itemSuffix = 0 }, minPrice = 110000, totalQuantity = 6 },
		{ itemID = 10504, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 14340 }, minPrice = 260000, totalQuantity = 4 },
	}, efEcon)
	adb.FinishBrowseScan(efEcon, false)

	eq(db.armoryMinPrices[efEcon]["10025"], "110000:1:" .. tostring(efDay),
		"G2: armoryMinPrices stays byte-identical '<copper>:<seenSeq>:<dayNum>'")
	local hBrowse = adb.GetVariantHistory("10025", efEcon)
	check(hBrowse and hBrowse.latest and hBrowse.latest.minC == 110000
		and hBrowse.latest.medC == 0 and hBrowse.latest.secondC == 0
		and hBrowse.latest.count == 6 and hBrowse.latest.flags == 2 and hBrowse.latest.hasDepth == false,
		"G2: Browse with qty=6 keeps medC=0, secondC=0, flags=2, hasDepth=false (qty>=2 never poisons secondC)")

	-- 2B. Out-of-drain IngestReplicateRow writes variant history directly and never persists seller
	adb.IngestReplicateRow(ArmoryData.BuildLink(14136, 0, 0), 425000, "HiddenSellerName", efEcon)
	local hOutRep = adb.GetVariantHistory("14136", efEcon)
	check(hOutRep and hOutRep.latest and hOutRep.latest.minC == 425000 and hOutRep.latest.count == 1 and hOutRep.latest.flags == 0,
		"G2: Out-of-drain IngestReplicateRow writes today's armoryVariantHist directly")
	check(tostring(db.armoryVariantHist[efEcon]["14136"]):find("HiddenSellerName", 1, true) == nil,
		"G2: armoryVariantHist never stores seller name")

	-- 2C. ITEM_SEARCH_RESULTS_UPDATED depth capture & same-day merge preserving depth
	local buyouts = { 100000, 125000, 0, 160000 }
	local queryCalls = 0
	_G.C_AuctionHouse = {
		GetNumItemSearchResults = function()
			queryCalls = queryCalls + 1
			return #buyouts
		end,
		GetItemSearchResultInfo = function(_, idx)
			return { buyoutAmount = buyouts[idx] }
		end,
	}
	-- Closed AH does zero work
	listenerFrame._scripts.OnEvent(listenerFrame, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 10025, itemLevel = 0, itemSuffix = 0 })
	eq(queryCalls, 0, "G2: ITEM_SEARCH_RESULTS_UPDATED does zero work while AH closed")

	-- Open AH captures depth
	listenerFrame._scripts.OnEvent(listenerFrame, "AUCTION_HOUSE_SHOW")
	listenerFrame._scripts.OnEvent(listenerFrame, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 10025, itemLevel = 0, itemSuffix = 0 })
	local hDepth = adb.GetVariantHistory("10025", efEcon)
	check(hDepth and hDepth.latest and hDepth.latest.minC == 100000
		and hDepth.latest.secondC == 125000 and hDepth.latest.medC == 125000
		and hDepth.latest.flags == 3 and hDepth.latest.hasDepth == true,
		"G2: ITEM_SEARCH_RESULTS_UPDATED captures minC=100000, secondC=125000, medC=125000, flags=3")

	-- Same-day complete browse scan merges count without erasing earlier depth
	adb.BeginScanSession(efEcon)
	adb.IngestBrowseBatch({
		{ itemID = 10025, itemKey = { itemID = 10025, itemLevel = 0, itemSuffix = 0 }, minPrice = 105000, totalQuantity = 9 },
	}, efEcon)
	adb.FinishBrowseScan(efEcon, false)
	local hMerged = adb.GetVariantHistory("10025", efEcon)
	check(hMerged and hMerged.latest and hMerged.latest.minC == 100000
		and hMerged.latest.secondC == 125000 and hMerged.latest.medC == 125000
		and hMerged.latest.count == 9 and hMerged.latest.flags == 3 and hMerged.latest.hasDepth == true,
		"G2: Same-day browse merge preserves medC/secondC/hasDepth while updating count=9")
	listenerFrame._scripts.OnEvent(listenerFrame, "AUCTION_HOUSE_CLOSED")

	-- 2D. Replicate drain depth capture (suffixed link + unsuffixed direct base)
	local repEcon = "EF-G2-Replicate"
	local repDB = {}
	freshNS.DetectActiveEconomy = function() return repEcon end
	_G.MerchantMasterDB = repDB
	adb.Init(repDB)
	local repQ = {}
	_G.C_Timer = { After = function(_, fn) repQ[#repQ + 1] = fn end }
	local repRows = {
		{ iid = 10025, bp = 50000, link = "|Hitem:10025|h[Shadoweave Mask]|h" },
		{ iid = 10025, bp = 20000, link = "|Hitem:10025|h[Shadoweave Mask]|h" },
		{ iid = 10025, bp = 30000, link = "|Hitem:10025|h[Shadoweave Mask]|h" },
		{ iid = 18407, bp = 90000, link = nil },
		{ iid = 18407, bp = 40000, link = nil },
		{ iid = 18407, bp = 60000, link = nil },
	}
	_G.C_AuctionHouse = {
		GetNumReplicateItems = function() return #repRows end,
		GetReplicateItemInfo = function(idx)
			local r = repRows[idx + 1]
			return "Item", 0, 1, 2, false, 1, 0, 1000, 1000, r.bp, 0, nil, nil, nil, nil, nil, r.iid
		end,
		GetReplicateItemLink = function(idx)
			return repRows[idx + 1] and repRows[idx + 1].link or nil
		end,
	}
	listenerFrame._scripts.OnEvent(listenerFrame, "AUCTION_HOUSE_SHOW")
	listenerFrame._scripts.OnEvent(listenerFrame, "REPLICATE_ITEM_LIST_UPDATE")
	local guard = 0
	while #repQ > 0 and guard < 60 do
		guard = guard + 1
		table.remove(repQ, 1)()
	end
	listenerFrame._scripts.OnEvent(listenerFrame, "AUCTION_HOUSE_CLOSED")
	local repLinked = adb.GetVariantHistory("10025", repEcon)
	check(repLinked and repLinked.latest.minC == 20000 and repLinked.latest.secondC == 30000
		and repLinked.latest.medC == 30000 and repLinked.latest.count == 3 and repLinked.latest.hasDepth == true,
		"G2: Replicate drain captures multi-listing depth via IngestReplicateRow")
	local repDirect = adb.GetVariantHistory("18407", repEcon)
	check(repDirect and repDirect.latest.minC == 40000 and repDirect.latest.secondC == 60000
		and repDirect.latest.medC == 60000 and repDirect.latest.count == 3 and repDirect.latest.hasDepth == true,
		"G2: Replicate drain captures multi-listing depth via recordDirectBasePrice")

	-- 2E. Rollback false sentinel on combat abort mid-commit
	local rbEcon = "EF-G2-Rollback"
	local origStr = "v1:" .. tostring(efDay) .. ",75000,0,0,1,2"
	local rbDB = {
		armoryMinPrices = { [rbEcon] = { ["10025"] = "75000:1:" .. tostring(efDay) } },
		armoryVariantHist = { [rbEcon] = { ["10025"] = origStr } },
		armoryMeta = { [rbEcon] = { completeSeq = 1, lastScanAt = efNow - 30, isPartial = false } },
		armoryWishlist = {},
	}
	freshNS.DetectActiveEconomy = function() return rbEcon end
	_G.MerchantMasterDB = rbDB
	adb.Init(rbDB)
	local rbIDs = { 10025 }
	for id in pairs(ArmoryData.GetAllItems()) do
		if id ~= 10025 and not ArmoryData.GetItemSuffixPool(id) then
			rbIDs[#rbIDs + 1] = id
			if #rbIDs >= 290 then break end
		end
	end
	table.sort(rbIDs)
	local rbQ = {}
	_G.C_Timer = { After = function(_, fn) rbQ[#rbQ + 1] = fn end }
	_G.C_AuctionHouse = {
		GetNumReplicateItems = function() return #rbIDs end,
		GetReplicateItemInfo = function(idx)
			local iid = rbIDs[idx + 1]
			return "Item", 0, 1, 2, false, 1, 0, 1000, 1000, 55000, 0, nil, nil, nil, nil, nil, iid
		end,
		GetReplicateItemLink = function(idx)
			return "|Hitem:" .. tostring(rbIDs[idx + 1]) .. "|h[Item]|h"
		end,
	}
	listenerFrame._scripts.OnEvent(listenerFrame, "AUCTION_HOUSE_SHOW")
	listenerFrame._scripts.OnEvent(listenerFrame, "REPLICATE_ITEM_LIST_UPDATE")
	local aborted = false
	guard = 0
	while #rbQ > 0 and guard < 40 do
		guard = guard + 1
		table.remove(rbQ, 1)()
		local cnt = 0
		for _ in pairs(rbDB.armoryVariantHist[rbEcon]) do cnt = cnt + 1 end
		if cnt > 10 and not aborted then
			aborted = true
			inCombat = true
			listenerFrame._scripts.OnEvent(listenerFrame, "PLAYER_REGEN_DISABLED")
			break
		end
	end
	inCombat = false
	listenerFrame._scripts.OnEvent(listenerFrame, "AUCTION_HOUSE_CLOSED")
	check(aborted, "G2: Aborted replicate commit mid-flight via PLAYER_REGEN_DISABLED")
	local rbRemain = 0
	for _ in pairs(rbDB.armoryVariantHist[rbEcon]) do rbRemain = rbRemain + 1 end
	eq(rbRemain, 1, "G2: Rollback deletes all new false-sentinel variant history keys")
	eq(rbDB.armoryVariantHist[rbEcon]["10025"], origStr, "G2: Rollback restores existing 10025 history intact")

	-- 2F. 21-day prune + 10k O(N) 22-bucket eviction
	local prEcon = "EF-G2-Prune"
	local prDB = {
		armoryMinPrices = { [prEcon] = {
			["10025"] = "50000:1:" .. tostring(efDay),
			["18407"] = "40000:1:" .. tostring(efDay - 17),
			["14136"] = "30000:1:" .. tostring(efDay - 25),
		} },
		armoryVariantHist = { [prEcon] = {
			["10025"] = "v1:" .. tostring(efDay) .. ",50000,0,0,2,2",
			["18407"] = "v1:" .. tostring(efDay - 17) .. ",40000,0,0,2,2",
			["14136"] = "v1:" .. tostring(efDay - 25) .. ",30000,0,0,1,2",
		} },
		armoryMeta = { [prEcon] = { completeSeq = 1, lastScanAt = efNow, isPartial = false } },
		armoryWishlist = {},
	}
	for i = 1, 250 do
		prDB.armoryVariantHist[prEcon]["old_" .. i] = "v1:" .. tostring(efDay - 20) .. ",2000,0,0,1,2"
	end
	for i = 1, 9900 do
		prDB.armoryVariantHist[prEcon]["new_" .. i] = "v1:" .. tostring(efDay - (i % 5)) .. ",3000,0,0,2,2"
	end
	freshNS.DetectActiveEconomy = function() return prEcon end
	_G.MerchantMasterDB = prDB
	adb.Init(prDB)
	local pPruned, hPruned = adb.PruneStale(prEcon, 14, 10000)
	eq(pPruned, 2, "G2: PruneStale drops 2 >14d keys from armoryMinPrices (day-17 & day-25)")
	check(prDB.armoryMinPrices[prEcon]["18407"] == nil and prDB.armoryVariantHist[prEcon]["18407"] ~= nil,
		"G2: Day-17 key dropped from armoryMinPrices (14d) but kept in armoryVariantHist (21d)")
	check(prDB.armoryVariantHist[prEcon]["14136"] == nil, "G2: Day-25 key deleted from armoryVariantHist")
	local survTotal, survOld, survNew = 0, 0, 0
	for k in pairs(prDB.armoryVariantHist[prEcon]) do
		survTotal = survTotal + 1
		if k:sub(1, 4) == "old_" then survOld = survOld + 1
		elseif k:sub(1, 4) == "new_" then survNew = survNew + 1 end
	end
	eq(survTotal, 10000, "G2: O(N) 22-bucket eviction enforces explicit 10,000 variant history cap")
	eq(survNew, 9900, "G2: All 9,900 recent keys survive 22-bucket eviction")
	check(hPruned >= 150 and survOld < 250, "G2: Oldest age-20 bucket evicted first (hPruned=" .. tostring(hPruned) .. ")")
	-- Default cap check (no 3rd arg -> 50,000 cap, 0 spurious evictions on 10,000 keys)
	local _, hPrunedDef = adb.PruneStale(prEcon, 14)
	eq(hPrunedDef, 0, "G2: Default PruneStale cap (50,000) performs 0 spurious evictions on 10,000 keys")

	-- 2G. Pre-upgrade GetVariantLiveStats fallback (armoryMinPrices present, armoryVariantHist absent)
	local preEcon = "EF-G2-PreUpgrade"
	prDB.armoryMinPrices[preEcon] = { ["10025"] = "88000:3:" .. tostring(efDay) }
	prDB.armoryMeta[preEcon] = { completeSeq = 3, lastScanAt = efNow, isPartial = false }
	prDB.armoryVariantHist[preEcon] = nil
	local preLive = adb.GetVariantLiveStats("10025", preEcon)
	check(preLive and preLive.minC == 88000 and preLive.medC == 0 and preLive.secondC == 0
		and preLive.count == 1 and preLive.dayNum == efDay and preLive.isLive == true and preLive.hasDepth == false,
		"G2: GetVariantLiveStats pre-upgrade fallback reads armoryMinPrices cleanly")

	_G.time = prevTime
	_G.C_AuctionHouse = prevCAH
	_G.InCombatLockdown = prevCombat
	_G.C_Timer = prevTimer
	_G.CreateFrame = prevCF
	_G.debugprofilestop = prevProf
	_G.MerchantMasterDB = prevDB
end

---------------------------------------------------------------------------------------------------
-- Helper for isolated synthetic Equipment Flipper dataset scenarios (Groups 3, 4, 5, 6, 7, 8)
---------------------------------------------------------------------------------------------------
local function makeEconInfo(econ)
	return { effectiveKey = econ, key = econ, label = econ, buttonLabel = econ, shortLabel = econ }
end

local function withSyntheticEnv(fn)
	local prevTime = _G.time
	local prevDB = _G.MerchantMasterDB
	local prevLedger = _G.MerchantMasterLedgerDB
	local prevCItem = _G.C_Item
	local prevGetVendor = ns.GetLinkVerifiedVendorSell
	local prevSEGetVendor = SniperEngine.GetLinkVerifiedVendorSell
	local prevMSD = ns.GetMultiSourceDemand
	local prevMktPrice = ns.GetItemMarketPrice
	local prevSmartCraft = ns.ComputeSmartCraftCost
	local prevDetect = ns.DetectActiveEconomy
	local prevCurEcon = ns.CurrentEconomyInfo

	local ok, err = pcall(fn)

	_G.time = prevTime
	_G.MerchantMasterDB = prevDB
	_G.MerchantMasterLedgerDB = prevLedger
	_G.C_Item = prevCItem
	ns.GetLinkVerifiedVendorSell = prevGetVendor
	SniperEngine.GetLinkVerifiedVendorSell = prevSEGetVendor
	ns.GetMultiSourceDemand = prevMSD
	ns.GetItemMarketPrice = prevMktPrice
	ns.ComputeSmartCraftCost = prevSmartCraft
	ns.DetectActiveEconomy = prevDetect
	ns.CurrentEconomyInfo = prevCurEcon
	ArmoryDB.Init(_G.MerchantMasterDB)
	Store.Init()
	EFE.Invalidate()
	EFUI.Invalidate()
	if not ok then error(err, 0) end
end

---------------------------------------------------------------------------------------------------
-- GROUP 3: 4-Tier Pricing Hierarchy & Cold-Start
---------------------------------------------------------------------------------------------------
do
	-- 3A. Tier 1: Personal Realized (blends & direct liveSecondC * 0.98 wall clamp without 0.85 floor)
	local t1a = EFE.ResolveAverageSellPrice({
		itemID = 10504, suffixID = 14340, levelBracket = "40_49", category = "cloth",
		buyCopper = 100000, liveMinC = 100000, liveSecondC = 0, liveCount = 2,
		depPerRelist = 1000, ahCutRate = 0.05,
		historyDays = {
			{ day = 1, minC = 300000, medC = 300000, secondC = 300000, count = 2, hasDepth = true },
			{ day = 2, minC = 300000, medC = 300000, secondC = 300000, count = 2, hasDepth = true },
			{ day = 3, minC = 300000, medC = 300000, secondC = 300000, count = 2, hasDepth = true },
		},
	}, nil, { soldCount = 3, medianGross = 400000 }, nil, 10000)
	eq(t1a.priceTier, 1, "G3: T1 resolved with pSold=3")
	eq(t1a.avgSellCopper, math.floor(0.65 * 400000 + 0.35 * 300000),
		"G3: T1 (pSold>=2, histDays>=3) computes 0.65*pMed + 0.35*histMed = 365000")
	eq(t1a.wallClamped, false, "G3: T1 not wall-clamped when liveCount < 3")
	check(t1a.tooltipLines and t1a.tooltipLines[1] == "Tier 1: Personal Realized"
		and t1a.tooltipLines[2]:find("65% Personal", 1, true) ~= nil,
		"G3: T1 exact tooltipLines explain 65%/35% personal blend")

	-- T1 pSold == 1 -> 40% personal + 60% ask hist
	local t1b = EFE.ResolveAverageSellPrice({
		itemID = 10504, suffixID = 14340, levelBracket = "40_49", category = "cloth",
		buyCopper = 100000, liveMinC = 100000, liveCount = 1,
		depPerRelist = 1000, ahCutRate = 0.05,
		historyDays = {
			{ day = 1, minC = 200000, count = 2 },
			{ day = 2, minC = 200000, count = 2 },
			{ day = 3, minC = 200000, count = 2 },
		},
	}, nil, { soldCount = 1, medianGross = 300000 }, nil, 10000)
	eq(t1b.avgSellCopper, math.floor(0.40 * 300000 + 0.60 * 200000),
		"G3: T1 (pSold==1, histDays>=3) computes 0.40*pMed + 0.60*histMed = 240000")

	-- T1 regime-shift shrinkage (M5_dual_gate): liveCount >= 2 and liveSecondC < 0.70 * rawSell shrinks toward 0.97 * liveSecondC
	local t1Snipe = EFE.ResolveAverageSellPrice({
		itemID = 10504, suffixID = 14340, levelBracket = "40_49", category = "cloth",
		buyCopper = 50000, liveMinC = 50000, liveSecondC = 100000, liveCount = 5,
		depPerRelist = 1000, ahCutRate = 0.05,
		historyDays = {},
	}, nil, { soldCount = 4, medianGross = 500000 }, nil, 10000)
	eq(t1Snipe.priceTier, 1, "G3: T1 regime-shift stays Tier 1")
	eq(t1Snipe.wallClamped, true, "G3: T1 regime-shift shrinks toward live wall when liveCount>=2 and liveSecondC < 0.70 * rawSell")
	eq(t1Snipe.avgSellCopper, math.floor(100000 * 0.97), "G3: T1 regime-shift caps fairClearPrice at 0.97 * liveSecondC == 97000")
	eq(t1Snipe.confGrade, "B", "G3: T1 (histDays<3) assigns confGrade == 'B'")

	-- T1 genuine overhead wall (>= 0.70 * rawSell for pSold >= 2): clamps directly to floor(liveSecondC * 0.97)
	local t1Wall = EFE.ResolveAverageSellPrice({
		itemID = 10504, suffixID = 14340, levelBracket = "40_49", category = "cloth",
		buyCopper = 50000, liveMinC = 50000, liveSecondC = 400000, liveCount = 5,
		depPerRelist = 1000, ahCutRate = 0.05,
		historyDays = {},
	}, nil, { soldCount = 4, medianGross = 500000 }, nil, 10000)
	eq(t1Wall.priceTier, 1, "G3: T1 wall clamp stays Tier 1")
	eq(t1Wall.wallClamped, true, "G3: T1 wallClamped == true when liveCount >= 3 and liveSecondC >= 0.70 * rawSell")
	eq(t1Wall.wallCap, 388000, "G3: T1 wallCap == floor(400000 * 0.97) == 388000")
	eq(t1Wall.avgSellCopper, 388000, "G3: T1 avgSellCopper clamped directly to 388000")
	eq(t1Wall.baseTarget, 500000, "G3: T1 wall-clamped preserves unclamped baseTarget == 500000 for Sweep")
	check(t1Wall.tooltipLines and #t1Wall.tooltipLines >= 3
		and t1Wall.tooltipLines[3]:find("Live Wall Clamp", 1, true) ~= nil,
		"G3: T1 tooltipLines includes Live Wall Clamp line")

	-- 3B. Tier 2: Variant Ask History (0.75x single-seller haircut vs 0.90x multi-seller haircut)
	local t2Single = EFE.ResolveAverageSellPrice({
		itemID = 10025, suffixID = 0, levelBracket = "40_49", category = "cloth",
		buyCopper = 100000, liveMinC = 100000, liveCount = 1,
		depPerRelist = 1000, ahCutRate = 0.05,
		historyDays = {
			{ day = 1, minC = 200000, count = 1 },
			{ day = 2, minC = 200000, count = 1 },
			{ day = 3, minC = 200000, count = 1 },
		},
	}, nil, nil, nil, 10000)
	eq(t2Single.priceTier, 2, "G3: T2 resolved with 3 days ask history")
	eq(t2Single.avgSellCopper, 150000, "G3: T2 applies 0.75x single-seller haircut (200000 * 0.75 = 150000)")
	eq(t2Single.singleSellerAsk, true, "G3: T2 sets singleSellerAsk == true when maxDailyCount <= 1")
	check(t2Single.tooltipLines and t2Single.tooltipLines[1]:find("Tier 2:", 1, true) ~= nil
		and t2Single.tooltipLines[2]:find("0.75 haircut", 1, true) ~= nil
		and t2Single.tooltipLines[3]:find("Single-Seller Ask", 1, true) ~= nil,
		"G3: T2 exact tooltipLines include 0.75 haircut and Single-Seller Ask warning")

	local t2Multi = EFE.ResolveAverageSellPrice({
		itemID = 10025, suffixID = 0, levelBracket = "40_49", category = "cloth",
		buyCopper = 100000, liveMinC = 100000, liveSecondC = 150000, liveMedC = 160000, liveCount = 3,
		depPerRelist = 1000, ahCutRate = 0.05,
		historyDays = {
			{ day = 1, minC = 150000, medC = 160000, count = 3, hasDepth = true },
			{ day = 2, minC = 140000, medC = 155000, count = 3, hasDepth = true },
		},
	}, nil, nil, nil, 10000)
	eq(t2Multi.priceTier, 2, "G3: T2 qualifies at 2 days when multi-listing/depth present")
	eq(t2Multi.singleSellerAsk, false, "G3: T2 singleSellerAsk == false when maxDailyCount >= 2")
	eq(t2Multi.avgSellCopper, math.floor(150000 * 0.85), "G3: T2 2-day depth uses min(liveMedC, liveSecondC) * 0.85")

	-- 3C. Tier 3: Suffix Peer Multiplier ([0.20, 12.0] clamp, Cohort 1 0.85x vs Cohort 2 0.75x, Cold-Start bootstrap)
	local peerSeed = {}
	-- 5 Cohort 1 peers in 40_49|cloth for "of Shadow Wrath" with 3.0x ratio (T1/T2 settled -> not cold start)
	for i = 1, 5 do
		peerSeed[#peerSeed + 1] = {
			canonicalSuffixName = "of Shadow Wrath", levelBracket = "40_49", category = "cloth",
			baseAnchorCopper = 100000, priceTier = 2, avgSellCopper = 300000,
		}
	end
	-- 5 Cohort 2 peers in 40_49 across mixed categories (only 2 leather, 3 mail) for "of the Eagle" with 2.0x ratio
	for i = 1, 5 do
		peerSeed[#peerSeed + 1] = {
			canonicalSuffixName = "of the Eagle", levelBracket = "40_49", category = (i <= 2 and "leather" or "mail"),
			baseAnchorCopper = 100000, priceTier = 2, avgSellCopper = 200000,
		}
	end
	-- Extreme high (25x -> clamp 12.0) and extreme low (0.05x -> clamp 0.20)
	for i = 1, 5 do
		peerSeed[#peerSeed + 1] = {
			canonicalSuffixName = "of Fiery Wrath", levelBracket = "40_49", category = "cloth",
			baseAnchorCopper = 10000, priceTier = 2, avgSellCopper = 250000,
		}
		peerSeed[#peerSeed + 1] = {
			canonicalSuffixName = "of the Whale", levelBracket = "40_49", category = "cloth",
			baseAnchorCopper = 100000, priceTier = 2, avgSellCopper = 5000,
		}
	end
	-- Cold-Start peers (Days 0-2: priceTier = 4, liveCount >= 2, liveMedC > 0, t12Count = 0 < 5 -> isColdStart = true)
	for i = 1, 5 do
		peerSeed[#peerSeed + 1] = {
			canonicalSuffixName = "of Frozen Wrath", levelBracket = "40_49", category = "cloth",
			baseAnchorCopper = 100000, priceTier = 4, liveCount = 3, liveMinC = 220000, liveMedC = 250000, hasDepth = true,
		}
	end

	local peerTables = EFE.ComputeSuffixPeerMultipliers(peerSeed)
	-- Strip hb priors for pure Cohort 1/2 unit math assertions below (hb blend is tested separately in G21)
	local purePeerTables = { cohort1 = peerTables.cohort1, cohort2 = peerTables.cohort2 }
	approx(peerTables.cohort1["of Shadow Wrath|40_49|cloth"].mult, 3.0, 0.001, "G3: Cohort 1 mult == 3.0")
	eq(peerTables.cohort1["of Shadow Wrath|40_49|cloth"].isColdStart, false, "G3: T2-backed cohort is NOT cold-start")
	approx(peerTables.cohort1["of Fiery Wrath|40_49|cloth"].mult, 3.5, 0.001, "G3: Peer multiplier clamps upper bound to 3.5 (Spec B D1)")
	approx(peerTables.cohort1["of the Whale|40_49|cloth"].mult, 0.20, 0.001, "G3: Peer multiplier clamps lower bound to 0.20")
	eq(peerTables.cohort1["of Frozen Wrath|40_49|cloth"].isColdStart, true, "G3: Multi-listing live bootstrap marks isColdStart == true")
	approx(peerTables.cohort1["of Frozen Wrath|40_49|cloth"].mult, 2.5, 0.001, "G3: Cold-start peer uses liveMedC capped at 2.5x")

	local t3c1 = EFE.ResolveAverageSellPrice({
		itemID = 10504, suffixID = 14340, canonicalSuffixName = "of Shadow Wrath",
		levelBracket = "40_49", category = "cloth", baseAnchorCopper = 100000,
		buyCopper = 80000, depPerRelist = 1000, ahCutRate = 0.05,
	}, purePeerTables, nil, nil, 10000)
	eq(t3c1.priceTier, 3, "G3: T3 Cohort 1 resolved")
	eq(t3c1.peerCohort, 1, "G3: T3 used Cohort 1")
	eq(t3c1.avgSellCopper, math.floor(100000 * 3.0 * 0.85), "G3: T3 Cohort 1 applies 0.85x haircut -> 255000")
	eq(t3c1.peerColdStart, false, "G3: T3 non-cold-start sets peerColdStart == false")
	check(t3c1.tooltipLines[1] == "Tier 3: Suffix Peer Multiplier"
		and t3c1.tooltipLines[2]:find("Suffix + Bracket + Category", 1, true) ~= nil,
		"G3: T3 Cohort 1 tooltipLines exact")

	-- Cohort 2 deterministic role group (F13): 2 leather + 3 mail -> 'agi_armor' (never leaks to cloth/plate!)
	local t3c2ClothBlocked = EFE.ResolveAverageSellPrice({
		itemID = 10504, suffixID = 14331, canonicalSuffixName = "of the Eagle",
		levelBracket = "40_49", category = "cloth", baseAnchorCopper = 100000,
		buyCopper = 80000, depPerRelist = 1000, ahCutRate = 0.05,
	}, purePeerTables, nil, nil, 10000)
	eq(t3c2ClothBlocked.priceTier, 4, "G3: Cloth (caster_armor) does NOT borrow Cohort 2 agi_armor peers")

	local t3c2 = EFE.ResolveAverageSellPrice({
		itemID = 10504, suffixID = 14331, canonicalSuffixName = "of the Eagle",
		levelBracket = "40_49", category = "leather", baseAnchorCopper = 100000,
		buyCopper = 80000, depPerRelist = 1000, ahCutRate = 0.05,
	}, purePeerTables, nil, nil, 10000)
	eq(t3c2.priceTier, 3, "G3: T3 Cohort 2 resolved for same COHORT2_GROUP (leather+mail -> agi_armor)")
	eq(t3c2.peerCohort, 2, "G3: T3 fell back to Cohort 2")
	eq(t3c2.avgSellCopper, math.floor(100000 * 2.0 * 0.70), "G3: T3 Cohort 2 applies 0.70x haircut -> 140000")

	local t3Cold = EFE.ResolveAverageSellPrice({
		itemID = 10504, suffixID = 14342, canonicalSuffixName = "of Frozen Wrath",
		levelBracket = "40_49", category = "cloth", baseAnchorCopper = 100000,
		buyCopper = 80000, depPerRelist = 1000, ahCutRate = 0.05,
	}, purePeerTables, nil, nil, 10000)
	eq(t3Cold.priceTier, 3, "G3: T3 Days 0-2 Cold-Start Peer Estimate resolved")
	eq(t3Cold.peerColdStart, true, "G3: T3 cold-start sets peerColdStart == true")
	eq(t3Cold.peerLabel, "Peer Estimate", "G3: T3 cold-start labels as 'Peer Estimate'")
	check(t3Cold.tooltipLines[1] == "Tier 3: Peer Estimate", "G3: T3 cold-start tooltip header is 'Tier 3: Peer Estimate'")

	-- No cross-bracket fallback: 50_59 must NOT use 40_49 peer cohort
	local t4NoCross = EFE.ResolveAverageSellPrice({
		itemID = 10504, suffixID = 14340, canonicalSuffixName = "of Shadow Wrath",
		levelBracket = "50_59", category = "cloth", baseAnchorCopper = 100000,
		buyCopper = 80000, depPerRelist = 1000, ahCutRate = 0.05,
	}, purePeerTables, nil, { ["50_59"] = 250000 }, 10000)
	eq(t4NoCross.priceTier, 4, "G3: T3 never falls back across level brackets (50_59 falls through to T4)")

	-- 3D. Tier 4: No Signal (Manual) - no cost-plus inflation!
	eq(t4NoCross.avgSellCopper, nil, "G3: T4 never populates avgSellCopper")
	eq(t4NoCross.priceTierLabel, "No Signal (Manual)", "G3: T4 labeled 'No Signal (Manual)'")
	eq(t4NoCross.confGrade, "D", "G3: T4 assigns confGrade == 'D'")
	eq(t4NoCross.testTargetCopper, 80000, "G3: T4 without hbPrior/liveSecondC does NOT inflate via 1.45x cost-plus")
	eq(t4NoCross.maxRelists, 0, "G3: T4 without edge has maxRelists == 0")
	check(t4NoCross.tooltipLines and #t4NoCross.tooltipLines == 3
		and t4NoCross.tooltipLines[1]:find("Tier 4: No Signal (Manual)", 1, true) ~= nil
		and t4NoCross.tooltipLines[2]:find("Cohort Fair Prior:", 1, true) ~= nil
		and t4NoCross.tooltipLines[3]:find("Stop-Loss Plan:", 1, true) ~= nil,
		"G3: T4 exact tooltipLines present")

	-- T4 maxRelists == 0 trap guard when single deposit > 35% of estGross
	local t4Trap = EFE.ResolveAverageSellPrice({
		itemID = 10504, suffixID = 14340, levelBracket = "40_49", category = "cloth",
		buyCopper = 50000, depPerRelist = 40000, ahCutRate = 0.05,
	}, nil, nil, { ["40_49"] = 100000 }, 10000)
	eq(t4Trap.priceTier, 4, "G3: High-deposit thin item resolves to T4")
	eq(t4Trap.maxRelists, 0, "G3: T4 trap guard sets maxRelists == 0 when depPerRelist > estGross * 0.35")
	eq(t4Trap.depositBudget, 0, "G3: T4 trap guard sets depositBudget == 0")

	-- 3E. Self-excluded baseAnchorCopper & Days 0-2 cold-start detection in BuildDataset
	withSyntheticEnv(function()
		local econ = "EF-G3-Anchor"
		local ts = 1796083200
		local dayNum = math.floor(ts / 86400)
		_G.time = function() return ts end
		_G.MerchantMasterDB = {}
		_G.MerchantMasterLedgerDB = {}
		ns.DetectActiveEconomy = function() return econ end
		ns.CurrentEconomyInfo = function() return makeEconInfo(econ) end
		ns.GetLinkVerifiedVendorSell = function() return 2000, true, false end
		SniperEngine.GetLinkVerifiedVendorSell = ns.GetLinkVerifiedVendorSell
		ns.GetMultiSourceDemand = function() return { effectiveDailySold = 2.0 } end
		ns.GetItemMarketPrice = function() return 50000, "Mock", 3 end
		ArmoryDB.Init(_G.MerchantMasterDB)
		Store.Init()

		-- 3 suffixed variants of 10504 (NO suffixID == 0 listing!): asks 100k, 200k, 500k
		-- Item-wide P25 (F13): n = 3 -> idx = 1 -> ALL siblings receive identical baseAnchorCopper = 100k (zero leave-one-out!)
		ArmoryDB.BeginScanSession(econ)
		ArmoryDB.IngestBrowseBatch({
			{ itemID = 10504, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 14340 }, minPrice = 500000, totalQuantity = 2 },
			{ itemID = 10504, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 14341 }, minPrice = 100000, totalQuantity = 2 },
			{ itemID = 10504, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 14342 }, minPrice = 200000, totalQuantity = 2 },
		}, econ)
		ArmoryDB.FinishBrowseScan(econ, false)

		EFE.Invalidate()
		local ds = EFE.BuildDataset({ econKey = econ })
		eq(ds.isColdStart, true, "G3: BuildDataset marks isColdStart == true on Day 1 (scanDays=" .. tostring(ds.scanDays) .. " < 3)")
		local shadowRow = ds.rowsByKey[ArmoryDB.MakeKey(10504, 45, 14340)]
		local sibLowRow = ds.rowsByKey[ArmoryDB.MakeKey(10504, 45, 14341)]
		check(shadowRow ~= nil and sibLowRow ~= nil, "G3: 10504 siblings built")
		eq(shadowRow.baseAnchorCopper, 100000,
			"G3: Item-wide P25 baseAnchorCopper for 3-sibling set {100k, 200k, 500k} == 100000 (not collapsed to live mktPrice 50k)")
		eq(sibLowRow.baseAnchorCopper, 100000,
			"G3: All siblings of same itemID receive identical item-wide P25 baseAnchorCopper (zero leave-one-out)")

		-- Verify scanDays >= 3 clears isColdStart (re-init ArmoryDB after direct SV mutation)
		_G.MerchantMasterDB.armoryVariantHist[econ][shadowRow.variantKey] =
			string.format("v1:%d,480000,0,0,2,2;%d,490000,0,0,2,2;%d,500000,0,0,2,2", dayNum - 2, dayNum - 1, dayNum)
		ArmoryDB.Init(_G.MerchantMasterDB)
		EFE.Invalidate()
		local dsWarm = EFE.BuildDataset({ econKey = econ, forceRebuild = true })
		eq(dsWarm.isColdStart, false, "G3: BuildDataset sets isColdStart == false once scanDays >= 3")
		eq(dsWarm.rowsByKey[shadowRow.variantKey].priceTier, 2, "G3: 3-day history promotes variant to Tier 2")
	end)
end

---------------------------------------------------------------------------------------------------
-- GROUP 4: Acyclic Demand/Breadth & 1/N Crafted Glut
---------------------------------------------------------------------------------------------------
do
	-- 4A. GetEffectiveReqLevel, GetLevelBracket boundaries, GetCanonicalSuffixName, MakePersonalKey
	local greenLens = ArmoryData.GetItem(10504)
	check(greenLens ~= nil, "G4: 10504 Green Lens exists in ArmoryData")
	local glEffLv = ArmoryEngine.GetEffectiveReqLevel(greenLens)
	eq(glEffLv, 44, "G4: ArmoryEngine.GetEffectiveReqLevel(10504 Green Lens) == 44 (ilvl 49 - 5)")
	local glBKey, glBLbl = EFE.GetLevelBracket(glEffLv)
	eq(glBKey, "40_49", "G4: 10504 Green Lens bracket key == '40_49' (never '1_19')")
	eq(glBLbl, "40-49", "G4: 10504 Green Lens bracket label == '40-49'")
	eq((EFE.GetLevelBracket(1)), "1_19", "G4: Level 1 -> 1_19")
	eq((EFE.GetLevelBracket(19)), "1_19", "G4: Level 19 -> 1_19")
	eq((EFE.GetLevelBracket(20)), "20_29", "G4: Level 20 -> 20_29")
	eq((EFE.GetLevelBracket(30)), "30_39", "G4: Level 30 -> 30_39")
	eq((EFE.GetLevelBracket(50)), "50_59", "G4: Level 50 -> 50_59")
	eq((EFE.GetLevelBracket(60)), "60", "G4: Level 60 -> 60")
	eq(EFE.GetCanonicalSuffixName(14340), "of Shadow Wrath", "G4: GetCanonicalSuffixName(14340) == 'of Shadow Wrath'")
	eq(EFE.GetCanonicalSuffixName(14454), nil, "G4: GetCanonicalSuffixName(14454) excludes debug sentinel 'Test'")
	eq(EFE.GetCanonicalSuffixName(0), nil, "G4: GetCanonicalSuffixName(0) == nil")
	eq(EFE.MakePersonalKey(10504, "of Shadow Wrath"), "10504|of Shadow Wrath", "G4: MakePersonalKey formats suffixed key")
	eq(EFE.MakePersonalKey(10025, nil), "10025|", "G4: MakePersonalKey formats unsuffixed key")

	-- 4B. GetCategory mapping: jewelry (cid=4,sub=0) before cid=4,sub=0 rejection + cosmetic & tool rejections
	local unicornBand = ArmoryData.GetItem(7553)
	check(unicornBand ~= nil, "G4: 7553 Band of the Unicorn exists in ArmoryData")
	eq(unicornBand.cid, 4, "G4: 7553 Band of the Unicorn has cid == 4")
	eq(unicornBand.sub, 0, "G4: 7553 Band of the Unicorn has sub == 0")
	eq(unicornBand.equipLoc, "INVTYPE_FINGER", "G4: 7553 Band of the Unicorn has equipLoc == INVTYPE_FINGER")
	eq(EFE.GetCategory(unicornBand), "jewelry", "G4: GetCategory maps live DB2 ring 7553 (cid=4,sub=0) -> jewelry")

	local dragonFinger = ArmoryData.GetItem(15282)
	check(dragonFinger ~= nil, "G4: 15282 Dragon Finger exists in ArmoryData")
	eq(EFE.GetCategory(dragonFinger), "ranged", "G4: GetCategory maps live DB2 wand 15282 Dragon Finger -> ranged")

	for _, loc in ipairs({ "INVTYPE_NECK", "INVTYPE_FINGER", "INVTYPE_TRINKET", "INVTYPE_CLOAK", "INVTYPE_HOLDABLE" }) do
		eq(EFE.GetCategory({ cid = 4, sub = 0, q = 2, equipLoc = loc }), "jewelry",
			"G4: GetCategory maps " .. loc .. " (cid=4,sub=0) -> jewelry")
	end
	eq(EFE.GetCategory({ cid = 4, sub = 0, q = 2, equipLoc = "INVTYPE_HEAD" }), nil,
		"G4: GetCategory rejects non-jewelry cid=4,sub=0")
	eq(EFE.GetCategory({ cid = 4, sub = 5, q = 2, equipLoc = "INVTYPE_CHEST" }), nil,
		"G4: GetCategory rejects cosmetic cid=4,sub=5")
	eq(EFE.GetCategory({ cid = 2, sub = 14, q = 2, equipLoc = "INVTYPE_WEAPON" }), nil,
		"G4: GetCategory rejects weapon sub=14 (Misc tool)")
	eq(EFE.GetCategory({ cid = 2, sub = 20, q = 2, equipLoc = "INVTYPE_2HWEAPON" }), nil,
		"G4: GetCategory rejects weapon sub=20 (Fishing Pole)")
	eq(EFE.GetCategory({ cid = 4, sub = 1, q = 2, equipLoc = "INVTYPE_BODY" }), nil,
		"G4: GetCategory rejects shirt INVTYPE_BODY")
	eq(EFE.GetCategory({ cid = 4, sub = 1, q = 2, equipLoc = "INVTYPE_TABARD" }), nil,
		"G4: GetCategory rejects tabard INVTYPE_TABARD")
	eq(EFE.GetCategory({ cid = 4, sub = 1, q = 2, bop = true, equipLoc = "INVTYPE_HEAD" }), nil,
		"G4: GetCategory rejects BoP items")
	eq(EFE.GetCategory({ cid = 4, sub = 1, q = 0, equipLoc = "INVTYPE_HEAD" }), nil,
		"G4: GetCategory rejects poor quality (q=0)")

	-- All 9 valid categories
	eq(EFE.GetCategory({ cid = 4, sub = 1, q = 2, equipLoc = "INVTYPE_CHEST" }), "cloth", "G4: cloth")
	eq(EFE.GetCategory({ cid = 4, sub = 2, q = 2, equipLoc = "INVTYPE_CHEST" }), "leather", "G4: leather")
	eq(EFE.GetCategory({ cid = 4, sub = 3, q = 2, equipLoc = "INVTYPE_CHEST" }), "mail", "G4: mail")
	eq(EFE.GetCategory({ cid = 4, sub = 4, q = 2, equipLoc = "INVTYPE_CHEST" }), "plate", "G4: plate")
	eq(EFE.GetCategory({ cid = 2, sub = 7, q = 2, equipLoc = "INVTYPE_WEAPON" }), "weapon_1h", "G4: weapon_1h")
	eq(EFE.GetCategory({ cid = 2, sub = 8, q = 2, equipLoc = "INVTYPE_2HWEAPON" }), "weapon_2h", "G4: weapon_2h")
	eq(EFE.GetCategory({ cid = 4, sub = 6, q = 2, equipLoc = "INVTYPE_SHIELD" }), "shield", "G4: shield")
	eq(EFE.GetCategory({ cid = 2, sub = 19, q = 2, equipLoc = "INVTYPE_RANGEDRIGHT" }), "ranged", "G4: ranged")

	-- 4C. IsWearableNow(..., ALL_MAX_PROFS) makes 10504 Green Lens wearable by ALL 9 classes (vs false with empty profs)
	local allClasses = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
	check(ArmoryEngine.IsWearableNow(greenLens, glEffLv, "MAGE", {}) == false,
		"G4: 10504 Green Lens requires Engineering 245 without ALL_MAX_PROFS")
	for _, cf in ipairs(allClasses) do
		check(ArmoryEngine.IsWearableNow(greenLens, glEffLv, cf, EFE.ALL_MAX_PROFS) == true,
			"G4: 10504 Green Lens wearable by " .. cf .. " at effLv=" .. tostring(glEffLv) .. " under ALL_MAX_PROFS")
	end

	-- 4D. Role / Stat guards: Cloth +Sta/+Str never tank/physical; Jewelry tank needs def/dodge/parry/block; SP vs Healing
	local clothStaStr = { id = 99001, cid = 4, sub = 1, q = 2, reqLv = 40, ilvl = 45, equipLoc = "INVTYPE_CHEST", stats = { sta = 20, str = 18 } }
	local dCloth = EFE.ComputeDemandBase(clothStaStr, 0, clothStaStr.stats, 2.0, 2, false)
	for _, rl in ipairs(dCloth.roles) do
		check(rl ~= "tank" and rl ~= "physical", "G4: Cloth +Sta/+Str MUST NOT match tank or physical, got " .. tostring(rl))
	end

	local ringNoDef = { id = 99002, cid = 4, sub = 0, q = 2, reqLv = 40, ilvl = 45, equipLoc = "INVTYPE_FINGER", stats = { sta = 25, armor = 120 } }
	local dRingNoDef = EFE.ComputeDemandBase(ringNoDef, 0, ringNoDef.stats, 2.0, 2, false)
	for _, rl in ipairs(dRingNoDef.roles) do
		check(rl ~= "tank", "G4: Jewelry without def/dodge/parry/block MUST NOT match tank")
	end

	local ringWithDef = { id = 99003, cid = 4, sub = 0, q = 2, reqLv = 40, ilvl = 45, equipLoc = "INVTYPE_FINGER", stats = { sta = 15, def = 10, dodge = 1 } }
	local dRingDef = EFE.ComputeDemandBase(ringWithDef, 0, ringWithDef.stats, 2.0, 2, false)
	local ringDefHasTank = false
	for _, rl in ipairs(dRingDef.roles) do
		if rl == "tank" then ringDefHasTank = true end
	end
	check(ringDefHasTank, "G4: Jewelry with def/dodge > 0 matches tank role")

	-- SP vs Healing separation
	local spRing = { id = 99004, cid = 4, sub = 0, q = 2, reqLv = 40, ilvl = 45, equipLoc = "INVTYPE_FINGER", stats = { shadow = 24 } }
	local dSP = EFE.ComputeDemandBase(spRing, 0, spRing.stats, 2.0, 2, false)
	local spHasCaster, spHasHealer = false, false
	for _, rl in ipairs(dSP.roles) do
		if rl == "caster" then spHasCaster = true end
		if rl == "healer" then spHasHealer = true end
	end
	check(spHasCaster and not spHasHealer, "G4: Pure +Shadow Power matches caster and NOT healer")

	local healRing = { id = 99005, cid = 4, sub = 0, q = 2, reqLv = 40, ilvl = 45, equipLoc = "INVTYPE_FINGER", stats = { heal = 35 } }
	local dHeal = EFE.ComputeDemandBase(healRing, 0, healRing.stats, 2.0, 2, false)
	local healHasCaster, healHasHealer = false, false
	for _, rl in ipairs(dHeal.roles) do
		if rl == "caster" then healHasCaster = true end
		if rl == "healer" then healHasHealer = true end
	end
	check(healHasHealer and not healHasCaster, "G4: Pure +Healing matches healer and NOT caster")

	-- 4E. 1/N Crafted Glut vs unlimited craftable glut + Acyclic DemandBase -> expRelists -> DMR -> Demand
	withSyntheticEnv(function()
		local econ = "EF-G4-Glut"
		local ts = 1796083200
		local dayNum = math.floor(ts / 86400)
		_G.time = function() return ts end
		_G.MerchantMasterDB = {}
		_G.MerchantMasterLedgerDB = {}
		ns.DetectActiveEconomy = function() return econ end
		ns.CurrentEconomyInfo = function() return makeEconInfo(econ) end
		ns.GetLinkVerifiedVendorSell = function() return 2000, true, false end
		SniperEngine.GetLinkVerifiedVendorSell = ns.GetLinkVerifiedVendorSell
		ns.GetMultiSourceDemand = function() return { effectiveDailySold = 2.5 } end
		ns.GetItemMarketPrice = function() return 100000, "Mock", 4 end
		-- Base craft cost = 10g (100000c) for both 10504 (1/10 suffix pool -> 100g expected) and 10025 (1/1 -> 10g expected)
		local prevCDNorm = ns.CraftDefense.GetNormalizedCraftCost
		local prevCDLvl = ns.CraftDefense.ClassifyLevelingByproduct
		ns.CraftDefense.GetNormalizedCraftCost = function(id)
			if id == 10504 then return 100000, 100000, 0, false, 0, { skill = 245 } end
			if id == 10025 then return 100000, 100000, 0, false, 0, { skill = 245 } end
			return nil, nil, 0, false, 0, nil
		end
		ns.CraftDefense.ClassifyLevelingByproduct = function() return false, "NONE", nil, 0, 0, 0 end
		ns.ComputeSmartCraftCost = function() return 100000 end
		ArmoryDB.Init(_G.MerchantMasterDB)
		Store.Init()

		ArmoryDB.BeginScanSession(econ)
		ArmoryDB.IngestBrowseBatch({
			{ itemID = 10504, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 14340 }, minPrice = 200000, totalQuantity = 2 },
			{ itemID = 10025, itemKey = { itemID = 10025, itemLevel = 0, itemSuffix = 0 }, minPrice = 120000, totalQuantity = 2 },
		}, econ)
		ArmoryDB.FinishBrowseScan(econ, false)

		local glKey = ArmoryDB.MakeKey(10504, 45, 14340)
		-- Give both 3-day ask history at 80g (800000c) -> T2 avgSell = 68g (680000c)
		_G.MerchantMasterDB.armoryVariantHist[econ][glKey] =
			string.format("v1:%d,800000,0,0,2,2;%d,800000,0,0,2,2;%d,800000,0,0,2,2", dayNum - 2, dayNum - 1, dayNum)
		_G.MerchantMasterDB.armoryVariantHist[econ]["10025"] =
			string.format("v1:%d,800000,0,0,2,2;%d,800000,0,0,2,2;%d,800000,0,0,2,2", dayNum - 2, dayNum - 1, dayNum)
		ArmoryDB.Init(_G.MerchantMasterDB)

		EFE.Invalidate()
		EFUI.Invalidate()
		local ds = EFE.BuildDataset({ econKey = econ, forceRebuild = true })
		local rLens = ds.rowsByKey[glKey]
		local rMask = ds.rowsByKey["10025"]
		check(rLens ~= nil and rMask ~= nil, "G4: Built both 10504 Green Lens and 10025 Shadoweave Mask rows")
		eq(rLens.craftPoolCount, 10, "G4: 10504 Green Lens craftPoolCount == 10 (1/10 roll)")
		eq(rLens.craftCost, 1000000, "G4: 10504 expected roll craft cost == 10 * 100000 == 1000000")
		eq(rLens.isCraftedGlut, false, "G4: 1/10 Green Lens (100g craft cost vs 72g avgSell) is NOT falsely glutted")
		check(rLens.liqPts > 0, "G4: Non-glutted Green Lens retains positive liqPts")

		eq(rMask.craftPoolCount, 1, "G4: 10025 Shadoweave Mask craftPoolCount == 1")
		eq(rMask.craftCost, 100000, "G4: 10025 craftCost == 100000 (< 0.70 * 720000)")
		eq(rMask.isCraftedGlut, true, "G4: Cheaply craftable 10025 Shadoweave Mask IS flagged isCraftedGlut == true")
		eq(rMask.liqPts, 0, "G4: Crafted glut zeroes liqPts")
		eq(rMask.isReadyFlip, false, "G4: Crafted glut excluded from Ready Flips")

		-- Verify calibrated demand score & sellOddsPct (decoupled from breadthPts/statPts)
		check(rLens.demandBase >= 0 and rLens.demandBase <= 90, "G4: demandBase stays in [0, 90]")
		check(rLens.depositBonus >= 0 and rLens.depositBonus <= 10, "G4: depositBonus stays in [0, 10]")
		eq(rLens.demandScore, rLens.calDemandScore,
			"G4: demandScore equals calibrated calDemandScore")
		check(rLens.sellOddsPct >= 1 and rLens.sellOddsPct <= 75,
			"G4: sellOddsPct in calibrated competing-risks [1, 75] range (got " .. tostring(rLens.sellOddsPct) .. ")")
		eq(rLens.expRelistsSource, "model", "G4: expRelists derived acyclically from competing-risks model")
		ns.CraftDefense.GetNormalizedCraftCost = prevCDNorm
		ns.CraftDefense.ClassifyLevelingByproduct = prevCDLvl
	end)
end

---------------------------------------------------------------------------------------------------
-- GROUP 5: Forever Deposit Burn & Neutral Economy
---------------------------------------------------------------------------------------------------
do
	-- 5A. Direct SniperEngine.GetLinkVerifiedVendorSell + ComputeDepositMetrics nil vendorSell guard
	local uncachedLink = ArmoryData.BuildLink(10504, 49, 14340)
	local vsNil = SniperEngine.GetLinkVerifiedVendorSell(10504, uncachedLink, false)
	eq(vsNil, nil, "G5: SniperEngine.GetLinkVerifiedVendorSell returns nil when itemLink uncached")
	local depUnk = EFE.ComputeDepositMetrics(vsNil, 50000, 150000, 8, 2.0, false)
	eq(depUnk.depositUnknown, true, "G5: nil vendorSell sets depositUnknown == true")
	eq(depUnk.isDepositTrap, true, "G5: nil vendorSell sets isDepositTrap == true")
	eq(depUnk.depPerRelist, nil, "G5: nil vendorSell keeps depPerRelist == nil")
	eq(depUnk.netProfit, nil, "G5: nil vendorSell keeps netProfit == nil")
	eq(depUnk.depositBonus, 0, "G5: nil vendorSell gives depositBonus == 0")

	-- 5B. Forever 2h/8h/24h Faction (5%/5%) vs Neutral Blackwater (25%/15%) rates & 1s (100c) floor
	local vs1g = 10000 -- 1g
	eq(EFE.ComputeDepositMetrics(vs1g, 50000, 200000, 2, 1.0, false).depPerRelist, 500, "G5: Faction 2h = 5% (500c)")
	eq(EFE.ComputeDepositMetrics(vs1g, 50000, 200000, 8, 1.0, false).depPerRelist, 2000, "G5: Faction 8h = 20% (2000c)")
	eq(EFE.ComputeDepositMetrics(vs1g, 50000, 200000, 24, 1.0, false).depPerRelist, 6000, "G5: Faction 24h = 60% (6000c)")
	approx(EFE.ComputeDepositMetrics(vs1g, 50000, 200000, 8, 1.0, false).ahCutRate, 0.05, 0.0001, "G5: Faction AH cut == 5%")

	eq(EFE.ComputeDepositMetrics(vs1g, 50000, 200000, 2, 1.0, true).depPerRelist, 2500, "G5: Neutral 2h = 25% (2500c)")
	eq(EFE.ComputeDepositMetrics(vs1g, 50000, 200000, 8, 1.0, true).depPerRelist, 10000, "G5: Neutral 8h = 100% (10000c)")
	eq(EFE.ComputeDepositMetrics(vs1g, 50000, 200000, 24, 1.0, true).depPerRelist, 30000, "G5: Neutral 24h = 300% (30000c)")
	approx(EFE.ComputeDepositMetrics(vs1g, 50000, 200000, 8, 1.0, true).ahCutRate, 0.15, 0.0001, "G5: Neutral AH cut == 15%")

	-- 1s (100c) deposit floor
	eq(EFE.ComputeDepositMetrics(100, 5000, 20000, 2, 1.0, false).depPerRelist, 100,
		"G5: Tiny vendorSell (100c at 2h Faction = 5c raw) enforces 1s (100c) floor")

	-- 5C. DMR > 0.35 Trap flag, uncached vendorSell exclusion from isReadyFlip, Hide Deposit Traps toggle, -Blackwater econ
	withSyntheticEnv(function()
		local econ = "Normal-Blackwater"
		local ts = 1796083200
		local dayNum = math.floor(ts / 86400)
		_G.time = function() return ts end
		_G.MerchantMasterDB = {}
		_G.MerchantMasterLedgerDB = {}
		ns.DetectActiveEconomy = function() return econ end
		ns.CurrentEconomyInfo = function() return makeEconInfo(econ) end
		ns.GetMultiSourceDemand = function() return { effectiveDailySold = 2.0 } end
		ns.GetItemMarketPrice = function() return 100000, "Mock", 2 end
		ns.ComputeSmartCraftCost = function() return nil end
		-- 10025: healthy low vendor sell (3500c -> 3500c neutral 8h deposit -> low DMR <= 20%)
		-- 18407: massive vendor sell (40000c -> 40000c neutral 8h deposit -> DMR > 0.35 trap!)
		-- 14136: uncached vendor sell (nil -> Tier 2 DB2 fallback)
		ns.GetLinkVerifiedVendorSell = function(itemID)
			if itemID == 10025 then return 3500, true, false end
			if itemID == 18407 then return 40000, true, false end
			return nil, false, false
		end
		SniperEngine.GetLinkVerifiedVendorSell = ns.GetLinkVerifiedVendorSell

		ArmoryDB.Init(_G.MerchantMasterDB)
		Store.Init()
		ArmoryDB.BeginScanSession(econ)
		ArmoryDB.IngestBrowseBatch({
			{ itemID = 10025, itemKey = { itemID = 10025, itemLevel = 0, itemSuffix = 0 }, minPrice = 50000, totalQuantity = 2 },
			{ itemID = 18407, itemKey = { itemID = 18407, itemLevel = 0, itemSuffix = 0 }, minPrice = 50000, totalQuantity = 2 },
			{ itemID = 14136, itemKey = { itemID = 14136, itemLevel = 0, itemSuffix = 0 }, minPrice = 50000, totalQuantity = 2 },
		}, econ)
		ArmoryDB.FinishBrowseScan(econ, false)
		for _, k in ipairs({ "10025", "18407", "14136" }) do
			_G.MerchantMasterDB.armoryVariantHist[econ][k] =
				string.format("v1:%d,200000,0,0,2,2;%d,200000,0,0,2,2;%d,200000,0,0,2,2", dayNum - 2, dayNum - 1, dayNum)
		end
		ArmoryDB.Init(_G.MerchantMasterDB)

		EFE.Invalidate()
		EFUI.Invalidate()
		local ds = EFE.BuildDataset({ econKey = econ, durationHours = 8, forceRebuild = true })
		eq(ds.isNeutral, true, "G5: '-Blackwater' economy sets dataset.isNeutral == true")
		approx(ds.ahCutRate, 0.15, 0.0001, "G5: '-Blackwater' economy sets dataset.ahCutRate == 0.15")

		local rSafe = ds.rowsByKey["10025"]
		local rTrap = ds.rowsByKey["18407"]
		local rDb2  = ds.rowsByKey["14136"]
		eq(rSafe.isDepositTrap, false, "G5: Low-deposit item is NOT a trap")
		eq(rSafe.isReadyFlip, true, "G5: Low-deposit item qualifies as Ready Flip")
		check(rTrap.isDepositTrap == true and rTrap.isReadyFlip == false,
			"G5: High-deposit item isDepositTrap == true and isReadyFlip == false (dmr=" .. tostring(rTrap.dmr) .. ")")
		-- F18: 14136 (Robe of Winter Night) now resolves Tier 2 DB2 sellPrice=17025 (depositUnknown=false, needsLiveHydration=true)
		eq(rDb2.vendorSellSource, "db2", "G5: Uncached live 14136 falls back to Tier 2 DB2 sellPrice")
		eq(rDb2.vendorSell, 17025, "G5: 14136 DB2 sellPrice == 17025")
		eq(rDb2.depositUnknown, false, "G5: DB2 sellPrice clears depositUnknown")
		eq(rDb2.needsLiveHydration, true, "G5: DB2 sellPrice marks needsLiveHydration == true")

		-- Hide Deposit Traps toggle in FilterAndSortOpportunities & UI
		-- 10025 (live 500c -> safe) and 14136 (DB2 17025c -> 17025c neutral 8h dep, dmr <= 0.20 -> safe or trap at 0.20!); 18407 is severe trap!
		local hidden = EFE.FilterAndSortOpportunities(ds, { hideDepositTraps = true, minProfitCopper = 0, minRoiPct = 0 })
		check(#hidden >= 1 and #hidden <= 2, "G5: hideDepositTraps=true hides DMR trap (18407) while keeping live-safe (10025)")
		local seen18407 = false
		for _, hr in ipairs(hidden) do if hr.itemID == 18407 then seen18407 = true end end
		eq(seen18407, false, "G5: High-deposit trap 18407 excluded when hideDepositTraps=true")

		local shown = EFE.FilterAndSortOpportunities(ds, { hideDepositTraps = false, minProfitCopper = -999999, minRoiPct = -999 })
		eq(#shown, 3, "G5: hideDepositTraps=false reveals DMR trap alongside safe items")

		app.setTab("equip_flipper")
		EFUI.ResetFilters()
		EFUI.SetSubView("opportunities")
		EFUI.SetFilterOption("minProfitCopper", 0)
		EFUI.SetFilterOption("minRoiPct", 0)
		EFUI.SetFilterOption("hideDepositTraps", true)
		eq(#EFUI.GetDisplayedRows("opportunities"), #hidden, "G5: UI Hide Traps ON matches engine count")
		EFUI.SetFilterOption("hideDepositTraps", false)
		EFUI.SetFilterOption("minProfitCopper", -999999)
		EFUI.SetFilterOption("minRoiPct", -999)
		eq(#EFUI.GetDisplayedRows("opportunities"), 3, "G5: UI Hide Traps OFF reveals all 3 rows")
		EFUI.ResetFilters()
	end)
end

---------------------------------------------------------------------------------------------------
-- GROUP 6: Macro Overview & Drill-Down
---------------------------------------------------------------------------------------------------
do
	withSyntheticEnv(function()
		local econ = "EF-G6-Macro"
		local ts = 1796083200
		local dayNum = math.floor(ts / 86400)
		_G.time = function() return ts end
		_G.MerchantMasterDB = {}
		_G.MerchantMasterLedgerDB = {}
		ns.DetectActiveEconomy = function() return econ end
		ns.CurrentEconomyInfo = function() return makeEconInfo(econ) end
		ns.GetMultiSourceDemand = function() return { effectiveDailySold = 2.5 } end
		ns.GetItemMarketPrice = function() return 100000, "Mock", 2 end
		ns.ComputeSmartCraftCost = function() return nil end

		-- Pick real items across brackets & categories from ArmoryData
		-- 10504 (40_49, cloth), 10025 (40_49, cloth), 15282 (Dragon Finger -> jewelry), 18407 (50_59, cloth)
		-- Plus find a live Lv 1-19 leather item and a Lv 60 item from ArmoryData
		local lowItemID, lv60ItemID = nil, nil
		for id, rec in pairs(ArmoryData.GetAllItems()) do
			local cat = EFE.GetCategory(rec)
			if cat then
				local eff = ArmoryEngine.GetEffectiveReqLevel(rec)
				if not lowItemID and cat == "leather" and eff >= 10 and eff <= 19 then
					lowItemID = id
				elseif not lv60ItemID and cat == "plate" and eff >= 60 then
					lv60ItemID = id
				end
				if lowItemID and lv60ItemID then break end
			end
		end
		check(lowItemID ~= nil and lv60ItemID ~= nil, "G6: Found live ArmoryData items for 1_19 leather and 60 plate")

		ns.GetLinkVerifiedVendorSell = function(itemID)
			if itemID == 18407 then return 180000, true, false end -- Deposit trap (8h dep 36k > 0.35 * gross)
			return 6000, true, false
		end
		SniperEngine.GetLinkVerifiedVendorSell = ns.GetLinkVerifiedVendorSell

		ArmoryDB.Init(_G.MerchantMasterDB)
		Store.Init()
		ArmoryDB.BeginScanSession(econ)
		ArmoryDB.IngestBrowseBatch({
			-- 10504 base (No Suffix, 100k ask, solo live vs 3d depth-verified hist) + of Shadow Wrath (110k ask, 300k hist -> T2 255k -> 2.55x suffix premium!)
			{ itemID = 10504, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 0 }, minPrice = 100000, totalQuantity = 1 },
			{ itemID = 10504, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 14340 }, minPrice = 110000, totalQuantity = 1 },
			-- 7553 Band of the Unicorn (jewelry, T2 ready flip)
			{ itemID = 7553, itemKey = { itemID = 7553, itemLevel = 0, itemSuffix = 0 }, minPrice = 60000, totalQuantity = 2 },
			-- 18407 (50_59 cloth, deposit trap!)
			{ itemID = 18407, itemKey = { itemID = 18407, itemLevel = 0, itemSuffix = 0 }, minPrice = 60000, totalQuantity = 2 },
			-- lowItemID (1_19 leather, Tier 4 ONLY -> avgSellCopper == nil in 1_19 bracket!)
			{ itemID = lowItemID, itemKey = { itemID = lowItemID, itemLevel = 0, itemSuffix = 0 }, minPrice = 15000, totalQuantity = 1 },
			-- lv60ItemID (60 plate, T2 ready flip)
			{ itemID = lv60ItemID, itemKey = { itemID = lv60ItemID, itemLevel = 0, itemSuffix = 0 }, minPrice = 120000, totalQuantity = 1 },
		}, econ)
		ArmoryDB.FinishBrowseScan(econ, false)

		local kLensBase = ArmoryDB.MakeKey(10504, 45, 0)
		local kLensShad = ArmoryDB.MakeKey(10504, 45, 14340)
		local kRing     = ArmoryDB.MakeKey(7553, 0, 0)
		local kGloves   = ArmoryDB.MakeKey(18407, 0, 0)
		local kPlate60  = ArmoryDB.MakeKey(lv60ItemID, 0, 0)
		local function seedHist(k, p)
			_G.MerchantMasterDB.armoryVariantHist[econ][k] =
				string.format("v1:%d,%d,%d,%d,2,3;%d,%d,%d,%d,2,3;%d,%d,%d,%d,2,3", dayNum - 3, p, p, p, dayNum - 2, p, p, p, dayNum - 1, p, p, p)
		end
		seedHist(kLensBase, 200000)
		seedHist(kLensShad, 300000)
		seedHist(kRing,     160000)
		seedHist(kGloves,   220000)
		seedHist(kPlate60,  360000)
		ArmoryDB.Init(_G.MerchantMasterDB)

		EFE.Invalidate()
		EFUI.Invalidate()
		local ds = EFE.BuildDataset({ econKey = econ, forceRebuild = true })

		-- 6A. 6 Brackets
		local gBrackets = EFE.BuildOverviewGroups(ds, "brackets")
		eq(#gBrackets, 6, "G6: Overview 'brackets' produces exactly 6 brackets")

		-- 6B. 9 Categories
		local gCats = EFE.BuildOverviewGroups(ds, "categories")
		eq(#gCats, 9, "G6: Overview 'categories' produces exactly 9 categories")

		-- 6C. Extensions + No Suffix
		local gExts = EFE.BuildOverviewGroups(ds, "extensions")
		local extByKey = {}
		for _, g in ipairs(gExts) do extByKey[g.key] = g end
		check(extByKey.no_suffix ~= nil and extByKey.no_suffix.label == "No Suffix",
			"G6: Overview 'extensions' includes 'No Suffix'")
		approx(extByKey.no_suffix.suffixPremium, 1.0, 0.001, "G6: 'No Suffix' suffixPremium == 1.0")
		local gShadow = extByKey["of Shadow Wrath"]
		check(gShadow ~= nil, "G6: Overview 'extensions' includes 'of Shadow Wrath'")
		approx(gShadow.suffixPremium, 2.55, 0.001, "G6: 'of Shadow Wrath' suffixPremium == 255000/100000 == 2.55x (0.85x T2 haircut)")

		-- 6D. Strictly numeric avgSellCopper with nil ALWAYS sorted last (asc and desc)
		local gDesc = EFE.BuildOverviewGroups(ds, "brackets", { sortOpts = { col = "avgSellCopper", asc = false } })
		local gAsc  = EFE.BuildOverviewGroups(ds, "brackets", { sortOpts = { col = "avgSellCopper", asc = true } })
		for _, g in ipairs(gDesc) do
			check(g.avgSellCopper == nil or type(g.avgSellCopper) == "number",
				"G6: Group avgSellCopper is strictly numeric or nil (never string '-')")
		end
		local sawNilDesc = false
		for _, g in ipairs(gDesc) do
			if g.avgSellCopper == nil then
				sawNilDesc = true
			else
				check(not sawNilDesc, "G6: avgSellCopper desc sort keeps nil strictly last")
			end
		end
		local sawNilAsc = false
		for _, g in ipairs(gAsc) do
			if g.avgSellCopper == nil then
				sawNilAsc = true
			else
				check(not sawNilAsc, "G6: avgSellCopper asc sort keeps nil strictly last")
			end
		end

		-- 6E. Trap %, Ready Flips, Gold Potential accuracy
		local bByKey = {}
		for _, g in ipairs(gBrackets) do bByKey[g.key] = g end
		approx(bByKey["50_59"].trapSharePct, 100.0, 0.01, "G6: 50_59 bracket with 1/1 trap reports trapSharePct == 100%")
		eq(bByKey["50_59"].readyFlips, 0, "G6: 50_59 bracket trap reports readyFlips == 0")
		eq(bByKey["40_49"].readyFlips, 3, "G6: 40_49 bracket counts 3 Ready Flips (10504 base + Shadow Wrath + 7553 Band of the Unicorn)")
		local expected4049Gold = (ds.rowsByKey[kLensBase].netProfit or 0)
			+ (ds.rowsByKey[kLensShad].netProfit or 0)
			+ (ds.rowsByKey[kRing].netProfit or 0)
		eq(bByKey["40_49"].goldPotential, expected4049Gold,
			"G6: 40_49 goldPotential == exact sum of Ready Flip netProfits (1 unit/variant)")

		-- 6E-reg (Major #2): maxBuyCopper == 0 ("unlimited") keeps Ready Flips / Gold Potential non-zero
		-- AND does NOT fall back to 500000 default (a 600k buyCopper ready row still passes!)
		local gZeroMaxBuy = EFE.BuildOverviewGroups(ds, "brackets", {
			maxBuyCopper = 0,
			minProfitCopper = 10000,
			minRoiPct = 25,
			hideDepositTraps = true,
		})
		local bZero = {}
		for _, g in ipairs(gZeroMaxBuy) do bZero[g.key] = g end
		eq(bZero["40_49"].readyFlips, 3,
			"G6-reg: maxBuyCopper=0 keeps 40_49 readyFlips == 3 (never rejected as buyCopper > 0)")
		eq(bZero["40_49"].goldPotential, expected4049Gold,
			"G6-reg: maxBuyCopper=0 keeps 40_49 goldPotential == exact sum")
		local readyOppZero = EFE.FilterAndSortOpportunities(ds, {
			readyOnly = true,
			maxBuyCopper = 0,
			minProfitCopper = 10000,
			minRoiPct = 25,
		})
		eq(#readyOppZero, 4, "G6-reg: FilterAndSortOpportunities(readyOnly=true, maxBuyCopper=0) returns all 4 ready rows")

		local hiRow = {
			variantKey = "hi_600k",
			itemID = lv60ItemID,
			levelBracket = "60",
			category = "plate",
			extensionKey = "no_suffix",
			extensionLabel = "No Suffix",
			isLive = true,
			priceTier = 2,
			buyCopper = 600000,
			avgSellCopper = 950000,
			netProfit = 300000,
			roiPct = 50,
			depositUnknown = false,
			isDepositTrap = false,
			isCraftedGlut = false,
		}
		local hiDs = { rows = { hiRow } }
		local hiDefault = EFE.BuildOverviewGroups(hiDs, "brackets", {})
		local hiUnlimited = EFE.BuildOverviewGroups(hiDs, "brackets", { maxBuyCopper = 0 })
		local hiDef60, hiUnlim60
		for _, g in ipairs(hiDefault) do if g.key == "60" then hiDef60 = g end end
		for _, g in ipairs(hiUnlimited) do if g.key == "60" then hiUnlim60 = g end end
		eq(hiDef60.readyFlips, 0, "G6-reg: Default maxBuyCopper=500000 rejects 600k row")
		eq(hiUnlim60.readyFlips, 1, "G6-reg: maxBuyCopper=0 (unlimited) accepts 600k row (never replaced by 500k default)")
		eq(hiUnlim60.goldPotential, 300000, "G6-reg: maxBuyCopper=0 includes 600k row netProfit in goldPotential")

		-- 6F. 1-click UI Drill-down from Overview -> Flip Opportunities
		app.setTab("equip_flipper")
		EFUI.ResetFilters()
		EFUI.SetSubView("overview")
		EFUI.SetOverviewGroupBy("extensions")
		local uiExts = EFUI.GetDisplayedRows("overview")
		local targetExt = nil
		for _, g in ipairs(uiExts) do
			if g.key == "of Shadow Wrath" then targetExt = g; break end
		end
		check(targetExt ~= nil, "G6: UI Overview displays 'of Shadow Wrath' group")
		local drilled = EFUI.DrilldownFromOverview(targetExt)
		eq(drilled, true, "G6: DrilldownFromOverview returns true")
		eq(EFUI._test.state.subView, "opportunities", "G6: Drill-down switches to 'opportunities' sub-view")
		eq(EFUI._test.state.filters.extensionFilter, "of Shadow Wrath", "G6: Drill-down applies extensionFilter")
		eq(EFUI._test.drilldownPill:IsShown(), true, "G6: Drill-down shows removable drilldownPill")
		local oppRows = EFUI.GetDisplayedRows("opportunities")
		eq(#oppRows, 1, "G6: Drill-down filters Flip Opportunities to exact 1 'of Shadow Wrath' row")
		eq(oppRows[1].suffixID, 14340, "G6: Drilled row matches suffixID 14340")

		-- Clicking drilldownPill clears the drilldown filter
		clickBtn(EFUI._test.drilldownPill)
		eq(EFUI._test.drilldownPill:IsShown(), false, "G6: Clicking drilldownPill hides pill and clears filter")
		eq(EFUI._test.state.filters.extensionFilter, "all", "G6: Clearing drilldownPill resets extensionFilter to 'all'")
		EFUI.ResetFilters()
	end)
end

---------------------------------------------------------------------------------------------------
-- GROUP 7: Market Tests & Analytics/Store + Capture Reconciliation
---------------------------------------------------------------------------------------------------
do
	withSyntheticEnv(function()
		local econ = "EF-G7-Tests"
		local charKey = "EF-G7-Tests-Forever-Tester"
		local ts = 1796083200
		local prevAppChar = app.charKey
		local prevCAH = _G.C_AuctionHouse
		local prevInboxNum = _G.GetInboxNumItems
		local prevInboxHdr = _G.GetInboxHeaderInfo
		local prevInboxItem = _G.GetInboxItem
		local prevInboxLink = _G.GetInboxItemLink
		local prevMoney = _G.GetMoney
		local prevCombat = _G.InCombatLockdown

		_G.time = function() return ts end
		_G.GetMoney = function() return 5000000 end
		_G.InCombatLockdown = function() return false end
		_G.MerchantMasterDB = { chars = { [charKey] = { name = "Tester", economy = econ } } }
		_G.MerchantMasterLedgerDB = {}
		app.charKey = charKey
		ns.DetectActiveEconomy = function() return econ end
		ns.CurrentEconomyInfo = function() return makeEconInfo(econ) end
		ns.GetLinkVerifiedVendorSell = function() return 2000, true, false end
		SniperEngine.GetLinkVerifiedVendorSell = ns.GetLinkVerifiedVendorSell
		ns.GetMultiSourceDemand = function() return { effectiveDailySold = 2.0 } end
		ns.GetItemMarketPrice = function() return 100000, "Mock", 2 end
		ArmoryDB.Init(_G.MerchantMasterDB)
		Store.Init()
		Capture._testReady = true

		-- 7A. StartTest + 200 active cap_reached + evicting old non-active test first
		local capEcon = "EF-G7-Cap"
		local capIDs = {}
		for i = 1, 200 do
			local rec, err = EFE.StartTest(capEcon, {
				itemID = 10025, itemLevel = 0, suffixID = 0, name = "Cap Test " .. i,
				buyCopper = 10000, targetCopper = 20000, startedAt = ts + i,
			})
			check(rec ~= nil and err == nil, "G7: StartTest #" .. i .. " succeeds")
			capIDs[i] = rec.id
		end
		local rec201, err201 = EFE.StartTest(capEcon, {
			itemID = 10025, buyCopper = 10000, targetCopper = 20000, startedAt = ts + 201,
		})
		eq(rec201, nil, "G7: 201st active test is rejected")
		eq(err201, "cap_reached", "G7: 201st active test returns 'cap_reached'")

		-- Stop test #1 -> now 201st succeeds by evicting oldest non-active test #1
		EFE.StopTest(capEcon, capIDs[1], "test_evict")
		local recEvict, errEvict = EFE.StartTest(capEcon, {
			itemID = 10025, buyCopper = 10000, targetCopper = 20000, startedAt = ts + 202,
		})
		check(recEvict ~= nil and errEvict == nil, "G7: StartTest evicts oldest non-active test when at 200 cap")
		eq(#EFE.GetTests(capEcon, "all"), 200, "G7: Economy stays capped at 200 tests")

		-- 7B. /reload-safe monotonic testID (re-loading engine chunk against SavedVariables with high suffix _50)
		local reloadEcon = "EF-G7-Reload"
		_G.MerchantMasterDB.equipFlipperTests[reloadEcon] = {
			{ id = "ef_" .. tostring(ts - 500) .. "_50", econKey = reloadEcon, itemID = 10025, status = "active", startedAt = ts - 500, buyCopper = 10000, targetCopper = 20000 },
		}
		local freshNS = { ArmoryData = ArmoryData, ArmoryDB = ArmoryDB, Analytics = ns.Analytics, SniperEngine = SniperEngine }
		local engChunk = assert(loadfile(host.addonDir .. "EquipFlipperEngine.lua"))
		engChunk("MerchantMaster", freshNS)
		local reloadedRec = freshNS.EquipFlipperEngine.StartTest(reloadEcon, {
			itemID = 10025, buyCopper = 10000, targetCopper = 20000, startedAt = ts,
		})
		check(reloadedRec ~= nil and reloadedRec.id:match("_51$") ~= nil,
			"G7: /reload-safe monotonic testID advances from _50 -> _51 (got " .. tostring(reloadedRec and reloadedRec.id) .. ")")

		-- 7C. Live Analytics/Capture: live AH_CANCEL preserves suffix name/variant + auctionID; mailbox AH_CANCEL & AH_EXPIRE preserve suffix
		local glName = "Green Lens of Shadow Wrath"
		local glLink = "|cff1eff00|Hitem:10504:::::::45:14340|h[" .. glName .. "]|h|r"
		local liveCancelAid = 777001
		_G.C_AuctionHouse = {
			GetAuctionInfoByID = function(aid)
				if aid == liveCancelAid then
					return { auctionID = liveCancelAid, itemID = 10504, itemLink = glLink, quantity = 1, buyoutAmount = 350000 }
				end
				return nil
			end,
			GetCancelCost = function() return 0 end,
			CancelAuction = function() end,
			GetNumOwnedAuctions = function() return 0 end,
		}
		Capture.InstallHooks()
		_G.C_AuctionHouse.CancelAuction(liveCancelAid)
		Capture.OnEvent(nil, "AUCTION_CANCELED", liveCancelAid)

		-- Verify captured live AH_CANCEL row in Store
		local dayToday = Store.DayKey(ts)
		local liveCancelRow = nil
		Store.IterDays(dayToday, dayToday, function(_, rows)
			for _, r in ipairs(rows) do
				if r.type == "AH_CANCEL" and r.extra and r.extra.auctionID == liveCancelAid then
					liveCancelRow = r
				end
			end
		end)
		check(liveCancelRow ~= nil and liveCancelRow.itemID == 10504
			and liveCancelRow.extra.name == glName and liveCancelRow.extra.variant == glName,
			"G7: Capture live AH_CANCEL preserves exact suffix name/variant and auctionID")

		-- Mailbox AH_EXPIRE & mailbox AH_CANCEL (with open lot) suffix preservation
		-- Open a lot for 10504 so mailFallback AH_CANCEL fires, then test mailFallback AH_EXPIRE
		Store.Append({ char = charKey, econ = econ, type = "AH_POST", itemID = 10504, qty = 1, unit = 350000, total = -2000, time = ts - 3600, extra = { name = glName, variant = glName, auctionID = 777002 } })
		local mailItems = {
			[1] = { subj = "Auction cancelled: " .. glName, itemName = glName, itemID = 10504, count = 1, link = glLink },
			[2] = { subj = "Auction expired: " .. glName,   itemName = glName, itemID = 10504, count = 1, link = glLink },
		}
		_G.GetInboxNumItems = function() return #mailItems, #mailItems end
		_G.GetInboxHeaderInfo = function(idx)
			local m = mailItems[idx]
			if not m then return nil end
			return 134400, 134400, "Auction House", m.subj, 0, 0, 29, 1, false, false, false, false, false
		end
		_G.GetInboxItem = function(idx)
			local m = mailItems[idx]
			if not m then return nil end
			return m.itemName, m.itemID, 134400, m.count, 2, true
		end
		_G.GetInboxItemLink = function(idx)
			return mailItems[idx] and mailItems[idx].link or nil
		end
		Capture.OnEvent(nil, "MAIL_SHOW")
		Capture.OnEvent(nil, "MAIL_INBOX_UPDATE")
		Capture._preTakeMail(1, 1)
		Capture._preTakeMail(2, 1)

		local sawMailCancel, sawMailExpire = false, false
		Store.IterDays(dayToday, dayToday, function(_, rows)
			for _, r in ipairs(rows) do
				if r.type == "AH_CANCEL" and r.extra and r.extra.mailFallback == true
					and r.extra.name == glName and r.extra.variant == glName then
					sawMailCancel = true
				end
				if r.type == "AH_EXPIRE" and r.extra and r.extra.mailFallback == true
					and r.extra.name == glName and r.extra.variant == glName then
					sawMailExpire = true
				end
			end
		end)
		check(sawMailCancel, "G7: Capture mailbox AH_CANCEL preserves suffix name & variant")
		check(sawMailExpire, "G7: Capture mailbox AH_EXPIRE preserves suffix name & variant")

		-- 7D. Full ReconcileTests lifecycle: AH_POST, live AH_CANCEL auctionID priority, AH_EXPIRE, stopLossHit,
		--     AH_SELL saleAt guard, exact netRealized (NO depositReturned double-credit), and 2-test FIFO!
		local rEcon = "EF-G7-Reconcile"
		local rChar = "EF-G7-Reconcile-Forever-Goblin"
		_G.MerchantMasterLedgerDB = {}
		Store.Init()
		_G.MerchantMasterDB.equipFlipperTests = {}
		_G.MerchantMasterDB.equipFlipperReconciledEids = {}
		EFE.Invalidate()

		-- Create 2 concurrent active tests for the SAME variant (10504:14340), test1 older than test2
		local t1 = EFE.StartTest(rEcon, {
			itemID = 10504, itemLevel = 45, suffixID = 14340, name = glName,
			buyCopper = 100000, targetCopper = 300000, durationHours = 8,
			depPerRelist = 2000, maxRelists = 2, depositBudget = 4000, startedAt = ts + 100,
		})
		local t2 = EFE.StartTest(rEcon, {
			itemID = 10504, itemLevel = 45, suffixID = 14340, name = glName,
			buyCopper = 110000, targetCopper = 310000, durationHours = 8,
			depPerRelist = 2000, maxRelists = 2, depositBudget = 4000, startedAt = ts + 200,
		})
		check(t1 and t2, "G7: Started 2 concurrent active tests for FIFO verification")

		-- 1) Pre-test AH_SELL (saleAt < t1.startedAt, even though row.time > t1.startedAt) MUST BE IGNORED!
		Store.Append({
			char = rChar, econ = rEcon, type = "AH_SELL", itemID = 10504, qty = 1, unit = 250000, total = 239500,
			time = ts + 500, extra = { name = glName, variant = glName, gross = 250000, fee = 12500, depositReturned = 2000, saleAt = ts + 50 },
		})

		-- 2) AH_POST #1 & #2 -> both claimed FIFO by oldest active test t1 (relistCount=2, depositSpent=4000)
		Store.Append({
			char = rChar, econ = rEcon, type = "AH_POST", itemID = 10504, qty = 1, unit = 300000, total = -2000,
			time = ts + 120, extra = { name = glName, variant = glName, auctionID = 9001 },
		})
		Store.Append({
			char = rChar, econ = rEcon, type = "AH_POST", itemID = 10504, qty = 1, unit = 300000, total = -2000,
			time = ts + 150, extra = { name = glName, variant = glName, auctionID = 9002 },
		})
		-- 3) AH_EXPIRE (no auctionID -> suffix match to t1) -> failedCycles=1, stopLossHit=true (relistCount=2 >= maxRelists=2!)
		Store.Append({
			char = rChar, econ = rEcon, type = "AH_EXPIRE", itemID = 10504, qty = 1, unit = 0, total = 0,
			time = ts + 180, extra = { name = glName, variant = glName, mailFallback = true },
		})

		local sum1 = EFE.ReconcileTests(rEcon)
		eq(sum1.updatedCount, 3, "G7: ReconcileTests processed 2 AH_POST + 1 AH_EXPIRE and ignored pre-test AH_SELL")
		eq(sum1.soldCount, 0, "G7: Pre-test saleAt < startedAt AH_SELL did NOT settle test")
		eq(sum1.stoppedWarnCount, 1, "G7: Stop-loss warning fired once when relist/budget cap hit")
		eq(t1.relistCount, 2, "G7: t1 relistCount == 2")
		eq(t1.depositSpent, 4000, "G7: t1 depositSpent == 4000")
		eq(t1.failedCycles, 1, "G7: t1 failedCycles == 1")
		eq(t1.stopLossHit, true, "G7: t1 stopLossHit == true")
		eq(t1.postedAuctionIDs[9001], true, "G7: t1 tracked postedAuctionID 9001")
		eq(t1.postedAuctionIDs[9002], true, "G7: t1 tracked postedAuctionID 9002")

		-- Verify UI renders STOP-LOSS badge on Market Tests sub-view
		ns.DetectActiveEconomy = function() return rEcon end
		ns.CurrentEconomyInfo = function() return makeEconInfo(rEcon) end
		app.setTab("equip_flipper")
		EFUI.SetSubView("tests")
		EFUI.Refresh({ econKey = rEcon, econInfo = makeEconInfo(rEcon) })
		local testFrames = EFUI._test.testsTable and EFUI._test.testsTable.scrollBox and EFUI._test.testsTable.scrollBox._frames or {}
		local sawStopLossBadge = false
		for _, fr in ipairs(testFrames) do
			if fr.data and fr.data.id == t1.id and fr.cellsByKey and fr.cellsByKey.status and fr.cellsByKey.status.fs then
				if stripWoWColors(fr.cellsByKey.status.fs:GetText()) == "STOP-LOSS" then
					sawStopLossBadge = true
				end
			end
		end
		check(sawStopLossBadge, "G7: UI Market Tests renders STOP-LOSS badge for stopLossHit active test")

		-- 4) Test auctionID priority match on live AH_CANCEL: assign auctionID 9009 to t2 (younger test),
		--    fire live AH_CANCEL with auctionID=9009 -> MUST match t2 instead of older t1!
		t2.postedAuctionIDs[9009] = true
		Store.Append({
			char = rChar, econ = rEcon, type = "AH_CANCEL", itemID = 10504, qty = 1, unit = 310000, total = 0,
			time = ts + 250, extra = { name = glName, variant = glName, auctionID = 9009 },
		})
		local sumCancelPrio = EFE.ReconcileTests(rEcon)
		eq(sumCancelPrio.updatedCount, 1, "G7: ReconcileTests reconciled auctionID-tagged AH_CANCEL")
		eq(t2.failedCycles, 1, "G7: auctionID priority matched younger test t2 (failedCycles == 1)")
		eq(t1.failedCycles, 1, "G7: older test t1 failedCycles remained 1")

		-- 5) AH_SELL #1 -> FIFO settles t1! Verify exact netRealized = row.total - buyCopper - depositSpent (NO depositReturned double-credit!)
		-- gross = 300000, fee = 15000, depositReturned = 2000 -> mail cash row.total = 300000 - 15000 + 2000 = 287000
		-- Since depositSpent (4000) ALREADY includes both posts (2000 + 2000) and row.total ALREADY includes +2000 returned deposit,
		-- exact netRealized = 287000 - 100000 - 4000 = 183000! (If depositReturned were double-credited it would wrongly be 185000.)
		Store.Append({
			char = rChar, econ = rEcon, type = "AH_SELL", itemID = 10504, qty = 1, unit = 300000, total = 287000,
			time = ts + 350, extra = { name = glName, variant = glName, gross = 300000, fee = 15000, depositReturned = 2000, saleAt = ts + 300 },
		})
		local sumSell1 = EFE.ReconcileTests(rEcon)
		eq(sumSell1.soldCount, 1, "G7: First valid AH_SELL settles 1 test")
		eq(t1.status, "sold", "G7: FIFO settled oldest active test t1 first")
		eq(t1.soldCopper, 300000, "G7: t1.soldCopper == 300000")
		eq(t1.soldAt, ts + 300, "G7: t1.soldAt uses extra.saleAt (ts+300)")
		eq(t1.netRealized, 287000 - 100000 - 4000,
			"G7: Auto-reconciled netRealized == row.total - buyCopper - depositSpent (183000, ZERO depositReturned double-credit)")
		eq(t2.status, "active", "G7: Second concurrent test t2 remains active after first sale")

		-- Idempotency check
		local sumIdem = EFE.ReconcileTests(rEcon)
		eq(sumIdem.updatedCount, 0, "G7: Re-running ReconcileTests is idempotent (updatedCount == 0)")

		-- 6) AH_SELL #2 -> FIFO now settles t2!
		Store.Append({
			char = rChar, econ = rEcon, type = "AH_SELL", itemID = 10504, qty = 1, unit = 320000, total = 306000,
			time = ts + 450, extra = { name = glName, variant = glName, gross = 320000, fee = 16000, depositReturned = 2000, saleAt = ts + 420 },
		})
		local sumSell2 = EFE.ReconcileTests(rEcon)
		eq(sumSell2.soldCount, 1, "G7: Second AH_SELL settles t2 via FIFO")
		eq(t2.status, "sold", "G7: t2 settled to 'sold'")

		-- 7E. Manual RecordRelist (+Relist) & MarkTestSold separation & exact formula
		local tMan = EFE.StartTest(rEcon, {
			itemID = 10025, itemLevel = 0, suffixID = 0, name = "Shadoweave Mask",
			buyCopper = 80000, targetCopper = 200000, durationHours = 8,
			depPerRelist = 1500, maxRelists = 3, depositBudget = 4500, startedAt = ts + 500,
		})
		EFE.RecordRelist(rEcon, tMan.id)
		EFE.RecordRelist(rEcon, tMan.id)
		eq(tMan.relistCount, 0, "G7: Manual +Relist does NOT touch auto relistCount")
		eq(tMan.manualRelists, 2, "G7: Manual +Relist increments manualRelists to 2")
		eq(tMan.depositSpent, 3000, "G7: Manual +Relist adds 2 * depPerRelist = 3000 to depositSpent")
		eq(tMan.stopLossHit, false, "G7: 2/3 relists does not trip stopLossHit")

		-- Manual MarkTestSold formula: floor(soldCopper * (1 - ahCutRate)) - buyCopper - max(0, depositSpent - depPerRelist)
		local soldManual = EFE.MarkTestSold(rEcon, tMan.id, 200000, ts + 600)
		eq(soldManual.status, "sold", "G7: MarkTestSold sets status == 'sold'")
		local expManNet = math.floor(200000 * (1 - 0.05)) - 80000 - math.max(0, 3000 - 1500)
		eq(soldManual.netRealized, expManNet,
			"G7: MarkTestSold exact formula floor(200000*0.95) - 80000 - (3000-1500) == 108500")

		-- 7F. Tier 1 Calibration after settlement (both ledger-reconciled & manually settled tests, zero double-count)
		ArmoryDB.BeginScanSession(rEcon)
		ArmoryDB.IngestBrowseBatch({
			{ itemID = 10504, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 14340 }, minPrice = 100000, totalQuantity = 2 },
			{ itemID = 10025, itemKey = { itemID = 10025, itemLevel = 0, itemSuffix = 0 }, minPrice = 80000, totalQuantity = 2 },
		}, rEcon)
		ArmoryDB.FinishBrowseScan(rEcon, false)

		EFE.Invalidate()
		local pIdx = EFE.BuildPersonalHistoryIndex(rEcon)
		local pRecLens = EFE.GetPersonalRecord(pIdx, 10504, 14340)
		local pRecMask = EFE.GetPersonalRecord(pIdx, 10025, 0)
		-- 3 AH_SELL rows in Store for 10504:14340 (pre-test + t1 + t2); t1/t2 MUST NOT be double-counted from equipFlipperTests!
		eq(pRecLens and pRecLens.soldCount, 3, "G7: Personal index deduplicates ledger-reconciled sold tests (soldCount == 3, not 5)")
		-- Manually settled tMan (10025) has no ledger AH_SELL, so it merges directly from equipFlipperTests
		eq(pRecMask and pRecMask.soldCount, 1, "G7: Personal index includes manually settled test (soldCount == 1)")
		eq(pRecMask and pRecMask.medianGross, 200000, "G7: Personal index medianGross == 200000")

		local dsCal = EFE.BuildDataset({ econKey = rEcon, forceRebuild = true })
		eq(dsCal.rowsByKey[ArmoryDB.MakeKey(10504, 45, 14340)].priceTier, 1,
			"G7: Settled 10504:14340 variant promoted to Tier 1 Personal Realized")
		eq(dsCal.rowsByKey["10025"].priceTier, 1,
			"G7: Manually settled 10025 variant promoted to Tier 1 Personal Realized")
		eq(dsCal.rowsByKey["10025"].fairClearPrice, 200000,
			"G7: Tier 1 calibration preserves fairClearPrice == settled personal realized price (200000)")
		eq(dsCal.rowsByKey["10025"].isCompCapped, true,
			"G7: M5_dual_gate comp-caps Tier 1 safeExitCap against cheaper 10504 substitute")
		eq(dsCal.rowsByKey["10025"].safeExitCap, 95000,
			"G7: Tier 1 safeExitCap == floor(100000 * 0.95) == 95000")

		-- DeleteTest cleanup check
		eq(EFE.DeleteTest(rEcon, tMan.id), true, "G7: DeleteTest removes record cleanly")
		eq(EFE.DeleteTest(rEcon, "nonexistent_id"), false, "G7: DeleteTest returns false for unknown id")

		-- UI StartTestFromRow + CloseModals check
		local uiTest, uiErr = EFUI.StartTestFromRow(dsCal.rowsByKey["10025"], { buyCopper = 75000, targetCopper = 190000 })
		check(uiTest ~= nil and uiErr == nil, "G7: EFUI.StartTestFromRow creates test cleanly")
		EFUI._test.openTestPopover(dsCal.rowsByKey["10025"])
		check(EFUI._test.testPopover and EFUI._test.testPopover:IsShown(), "G7: openTestPopover displays testPopover")
		EFUI.CloseModals()
		check(not EFUI._test.testPopover:IsShown(), "G7: CloseModals hides testPopover")

		-- Restore Group 7 globals
		app.charKey = prevAppChar
		_G.C_AuctionHouse = prevCAH
		_G.GetInboxNumItems = prevInboxNum
		_G.GetInboxHeaderInfo = prevInboxHdr
		_G.GetInboxItem = prevInboxItem
		_G.GetInboxItemLink = prevInboxLink
		_G.GetMoney = prevMoney
		_G.InCombatLockdown = prevCombat
		Capture._testReady = nil
	end)
end

---------------------------------------------------------------------------------------------------
-- GROUP 8: Protected Verify / Buy & Cross-Links
---------------------------------------------------------------------------------------------------
do
	local prevCombat = _G.InCombatLockdown
	local prevAHBuy = ns.AHBuyEngine
	local prevSearchAH = app.searchAH
	local prevOpenDeep = app.openDeepAnalysis
	local prevToast = app.ui and app.ui.toast and app.ui.toast.ShowToast

	local toasts = {}
	if app.ui and app.ui.toast then
		app.ui.toast.ShowToast = function(_, msg, lvl)
			toasts[#toasts + 1] = { msg = tostring(msg), level = tostring(lvl) }
		end
	end

	local sampleRow = {
		itemID = 10504, itemLevel = 45, suffixID = 14340,
		baseName = "Green Lens", name = "Green Lens of Shadow Wrath",
		quality = 2, icon = 133023, buyCopper = 120000,
	}

	-- 8A. Combat block toast
	local inCombat = true
	_G.InCombatLockdown = function() return inCombat end
	_G.AuctionHouseFrame:Show()
	toasts = {}
	local okCombat, reasonCombat = EFUI.TriggerVerifyBuy(sampleRow)
	eq(okCombat, false, "G8: TriggerVerifyBuy blocks during combat")
	eq(reasonCombat, "combat", "G8: TriggerVerifyBuy combat reason == 'combat'")
	check(#toasts >= 1 and toasts[#toasts].msg:lower():find("combat", 1, true) ~= nil,
		"G8: TriggerVerifyBuy emits combat block toast")

	-- 8B. AH-closed toast
	inCombat = false
	_G.AuctionHouseFrame:Hide()
	if _G.AuctionFrame then _G.AuctionFrame:Hide() end
	toasts = {}
	local okClosed, reasonClosed = EFUI.TriggerVerifyBuy(sampleRow)
	eq(okClosed, false, "G8: TriggerVerifyBuy blocks when AH closed")
	eq(reasonClosed, "ah_closed", "G8: TriggerVerifyBuy AH-closed reason == 'ah_closed'")
	check(#toasts >= 1 and toasts[#toasts].msg:lower():find("auction house", 1, true) ~= nil,
		"G8: TriggerVerifyBuy emits AH-closed toast")

	-- 8C. Dynamic AHBuyEngine.GetState().active -> SelectItem({ ..., name = row.name })
	_G.AuctionHouseFrame:Show()
	local selectArg = nil
	local selectReturn = { true, nil }
	ns.AHBuyEngine = {
		GetState = function() return { active = true } end,
		SelectItem = function(arg)
			selectArg = arg
			return selectReturn[1], selectReturn[2]
		end,
	}
	local okBuy, errBuy = EFUI.TriggerVerifyBuy(sampleRow)
	eq(okBuy, true, "G8: TriggerVerifyBuy succeeds when AHBuyEngine active")
	eq(errBuy, nil, "G8: TriggerVerifyBuy err == nil on success")
	check(type(selectArg) == "table" and selectArg.itemID == 10504 and selectArg.itemLevel == 45
		and selectArg.itemSuffix == 14340 and selectArg.name == "Green Lens of Shadow Wrath"
		and selectArg.isCommodity == false,
		"G8: AHBuyEngine.SelectItem receives exact itemID, itemLevel, itemSuffix, name=row.name, isCommodity=false")

	-- 8D. Busy toast when SelectItem returns false, 'busy'
	selectReturn = { false, "busy" }
	toasts = {}
	local okBusy, reasonBusy = EFUI.TriggerVerifyBuy(sampleRow)
	eq(okBusy, false, "G8: TriggerVerifyBuy propagates busy failure")
	eq(reasonBusy, "busy", "G8: TriggerVerifyBuy busy reason == 'busy'")
	check(#toasts >= 1 and toasts[#toasts].msg:lower():find("busy", 1, true) ~= nil,
		"G8: TriggerVerifyBuy emits busy toast")

	-- 8E. Standard ctx.searchAH fallback when AHBuyEngine inactive
	ns.AHBuyEngine = { GetState = function() return { active = false } end }
	local searchCalls = {}
	app.searchAH = function(nm, qty, id, opts)
		searchCalls[#searchCalls + 1] = { name = nm, qty = qty, id = id, opts = opts }
		return true
	end
	app.setTab("equip_flipper")
	local okFallback, errFallback = EFUI.TriggerVerifyBuy(sampleRow)
	eq(okFallback, true, "G8: TriggerVerifyBuy falls back to ctx.searchAH when AHBuyEngine inactive")
	eq(errFallback, nil, "G8: Fallback err == nil")
	eq(#searchCalls, 1, "G8: ctx.searchAH called once")
	check(searchCalls[1].name == sampleRow.name and searchCalls[1].id == 10504
		and searchCalls[1].opts and searchCalls[1].opts.suffixID == 14340
		and searchCalls[1].opts.fromArmory == true,
		"G8: ctx.searchAH receives exact name, itemID, suffixID, fromArmory=true")

	-- 8F. app.openArmoryItem: zero double-refresh & wearScope preservation
	app.setTab("armory")
	local origWearScope = _G.MerchantMasterDB.armoryWearScope
	_G.MerchantMasterDB.armoryWearScope = "all"
	if ns.ArmoryUI and ns.ArmoryUI.ReloadSavedPrefs then
		ns.ArmoryUI.ReloadSavedPrefs(_G.MerchantMasterDB)
	end
	app.setTab("equip_flipper")

	local armRefreshCount = 0
	local origArmRefresh = app.armoryProvider.Refresh
	app.armoryProvider.Refresh = function(...)
		armRefreshCount = armRefreshCount + 1
		return origArmRefresh(...)
	end
	app.openArmoryItem({ itemID = 10504, baseName = "Green Lens", suffixID = 14340 })
	app.armoryProvider.Refresh = origArmRefresh

	eq(app.activeTab, "armory", "G8: openArmoryItem switches to armory tab")
	eq(app.ui.searchBox:GetText(), "Green Lens", "G8: openArmoryItem sets searchBox to base item name")
	eq(armRefreshCount, 1, "G8: openArmoryItem triggers exact 1 Armory refresh (zero double-refresh)")
	eq(_G.MerchantMasterDB.armoryWearScope, "all", "G8: openArmoryItem preserves Armory wearScope")

	-- Also verify suffix stripping when only full suffixed name is passed without baseName
	app.setTab("equip_flipper")
	app.openArmoryItem({ itemID = 0, name = "Bandit Gloves of the Monkey", suffixID = 14330 })
	eq(app.ui.searchBox:GetText(), "Bandit Gloves", "G8: openArmoryItem strips ' of ...' when baseName omitted")

	-- 8F-reg (Major #4): openArmoryItem resolves DB2 rec.name on item containing ' of ' without truncating
	app.setTab("equip_flipper")
	app.openArmoryItem({ itemID = 7553, name = "Band of the Unicorn of the Eagle", suffixID = 14340 })
	eq(app.ui.searchBox:GetText(), "Band of the Unicorn",
		"G8-reg: openArmoryItem resolves DB2 rec.name preserving ' of ' inside base name")
	app.setTab("equip_flipper")
	app.openArmoryItem(873)
	eq(app.ui.searchBox:GetText(), "Staff of Jordan",
		"G8-reg: openArmoryItem(numericItemID) resolves DB2 rec.name cleanly")
	_G.MerchantMasterDB.armoryWearScope = origWearScope

	-- 8G. openDeepAnalysis handoff from Opportunity row
	local deepCalls = {}
	app.openDeepAnalysis = function(spec, ret)
		deepCalls[#deepCalls + 1] = { spec = spec, ret = ret }
	end
	app.setTab("equip_flipper")
	EFUI.Refresh(app.buildEquipFlipperContext())
	-- Simulate clicking Deep button or right-clicking on a bound opportunity row
	local oppTbl = EFUI._test.oppTable
	local dummyRow = _G.CreateFrame("Button", nil, oppTbl.scrollBox)
	local bindOpp = oppTbl._efBindFn
	-- Invoke through row action button by seeding one row via oppTbl.setRows
	oppTbl.setRows({ sampleRow })
	local boundFrame = oppTbl.scrollBox._frames and oppTbl.scrollBox._frames[1]
	check(boundFrame ~= nil and boundFrame.cellsByKey and boundFrame.cellsByKey.actions and boundFrame.cellsByKey.actions.moreBtn ~= nil,
		"G8: Opportunity row builds [...] More Actions button")
	check(boundFrame.cellsByKey.actions.queueBtn ~= nil and boundFrame.cellsByKey.actions.testBtn ~= nil,
		"G8: Opportunity row builds [Q] and [T] action buttons")
	local prevOpenDD8 = Theme.OpenDropDown
	local capturedPick8 = nil
	Theme.OpenDropDown = function(_, opts, _, onPick)
		capturedPick8 = onPick
	end
	clickBtn(boundFrame.cellsByKey.actions.moreBtn)
	check(type(capturedPick8) == "function", "G8: Clicking [...] button opens row actions menu")
	capturedPick8("deep")
	Theme.OpenDropDown = prevOpenDD8
	eq(#deepCalls, 1, "G8: Picking Deep Analysis from [...] menu invokes openDeepAnalysis once")
	check(deepCalls[1].spec.kind == "item" and deepCalls[1].spec.itemID == 10504
		and deepCalls[1].ret and deepCalls[1].ret.tab == "equip_flipper",
		"G8: openDeepAnalysis receives kind='item', itemID=10504, and return tab='equip_flipper'")
	dummyRow:Hide()

	-- Restore Group 8 globals
	_G.AuctionHouseFrame:Hide()
	_G.InCombatLockdown = prevCombat
	ns.AHBuyEngine = prevAHBuy
	app.searchAH = prevSearchAH
	app.openDeepAnalysis = prevOpenDeep
	if app.ui and app.ui.toast and prevToast then
		app.ui.toast.ShowToast = prevToast
	end
end

---------------------------------------------------------------------------------------------------
-- GROUP 9: Themes, Contrast & Performance Hygiene
---------------------------------------------------------------------------------------------------
do
	local function srgbLinear(c)
		if c <= 0.03928 then return c / 12.92 end
		return ((c + 0.055) / 1.055) ^ 2.4
	end
	local function relLum(r, g, b)
		return 0.2126 * srgbLinear(r) + 0.7152 * srgbLinear(g) + 0.0722 * srgbLinear(b)
	end
	local function hexToRGB(hex)
		hex = tostring(hex or "ffffff")
		return tonumber(hex:sub(1, 2), 16) / 255,
			tonumber(hex:sub(3, 4), 16) / 255,
			tonumber(hex:sub(5, 6), 16) / 255
	end
	local function compositeRGB(fg, bg)
		local a = (fg[4] ~= nil) and fg[4] or 1
		return fg[1] * a + bg[1] * (1 - a),
			fg[2] * a + bg[2] * (1 - a),
			fg[3] * a + bg[3] * (1 - a)
	end
	local function contrastRatio(c1, c2)
		local l1 = relLum(c1[1], c1[2], c1[3])
		local l2 = relLum(c2[1], c2[2], c2[3])
		if l1 < l2 then l1, l2 = l2, l1 end
		return (l1 + 0.05) / (l2 + 0.05)
	end

	local origSkin = API.GetSkin()
	local origMode = Theme.GetUserMode and Theme.GetUserMode() or Theme.GetMode()

	app.setTab("equip_flipper")
	local view = EFUI.GetView()
	check(view ~= nil and view:IsShown(), "G9: Equipment Flipper view active for theme/contrast audit")

	-- Open popovers momentarily so we also audit them for specular & OnUpdate
	EFUI._test.openTestPopover({ itemID = 10504, name = "Green Lens", buyCopper = 100000, avgSellCopper = 200000, maxRelists = 4 })
	EFUI._test.openSoldPopover({ id = "ef_theme_1", name = "Green Lens", buyCopper = 100000, targetCopper = 200000, depositSpent = 2000 })
	EFUI.CloseModals()

	local themeMatrix = {
		{ skin = "standard",  mode = "dark",  label = "Apple Dark" },
		{ skin = "standard",  mode = "light", label = "Apple Light" },
		{ skin = "goblin",    mode = "dark",  label = "Warcraft Goblin" },
		{ skin = "human",     mode = "dark",  label = "Warcraft Human" },
		{ skin = "night_elf", mode = "dark",  label = "Warcraft Night Elf" },
		{ skin = "orc",       mode = "dark",  label = "Warcraft Orc" },
		{ skin = "undead",    mode = "dark",  label = "Warcraft Undead" },
	}

	for _, tc in ipairs(themeMatrix) do
		API.SetSkin(tc.skin)
		if tc.skin == "standard" then
			Theme.SetMode(tc.mode)
		end
		local pal = Theme.GetActivePalette()
		check(type(pal) == "table" and type(pal.cardBg) == "table" and type(pal.text) == "table",
			"G9: Theme.GetActivePalette() valid for " .. tc.label)

		-- Verify Theme.RegisterWidget repainted KPI valueFs to active palette text color
		local kpiValFs = EFUI._test.kpiCards and EFUI._test.kpiCards.activeVariants and EFUI._test.kpiCards.activeVariants.valueFs
		check(kpiValFs ~= nil and type(kpiValFs._textColor) == "table", "G9: KPI valueFs tracks painted textColor for " .. tc.label)
		approx(kpiValFs._textColor[1], pal.text[1], 0.02, "G9: " .. tc.label .. " Theme.RegisterWidget repaints KPI text R")
		approx(kpiValFs._textColor[2], pal.text[2], 0.02, "G9: " .. tc.label .. " Theme.RegisterWidget repaints KPI text G")
		approx(kpiValFs._textColor[3], pal.text[3], 0.02, "G9: " .. tc.label .. " Theme.RegisterWidget repaints KPI text B")

		-- Verify main card text contrast >= 4.5:1 on cardBg and cardAltBg
		local bgWin = pal.winBg or { 0.11, 0.11, 0.12, 1 }
		local cardR, cardG, cardB = compositeRGB(pal.cardBg, bgWin)
		local altR, altG, altB = compositeRGB(pal.cardAltBg or pal.cardBg, { cardR, cardG, cardB, 1 })
		local txtR, txtG, txtB = compositeRGB(pal.text, { cardR, cardG, cardB, 1 })

		local crMain = contrastRatio({ txtR, txtG, txtB }, { cardR, cardG, cardB })
		local crAlt  = contrastRatio({ txtR, txtG, txtB }, { altR, altG, altB })
		check(crMain >= 4.5, string.format("G9: %s primary text/cardBg contrast %.2f:1 >= 4.5:1", tc.label, crMain))
		check(crAlt  >= 4.5, string.format("G9: %s primary text/cardAltBg contrast %.2f:1 >= 4.5:1", tc.label, crAlt))

		-- Verify badge/tier hex colors >= 3.0:1 against cardBg
		local badgeKeys = { "hexPositive", "hexBlue", "hexPurple", "hexWarning", "hexDanger" }
		for _, bk in ipairs(badgeKeys) do
			local hex = pal[bk]
			if type(hex) == "string" and #hex == 6 then
				local br, bg, bb = hexToRGB(hex)
				local crB = contrastRatio({ br, bg, bb }, { cardR, cardG, cardB })
				check(crB >= 3.0, string.format("G9: %s badge %s (#%s) contrast %.2f:1 >= 3.0:1", tc.label, bk, hex, crB))
			end
		end

		-- Verify coldStartBanner text contrast >= 4.5:1
		local isLight = (pal.mode == "light" and tc.skin == "standard")
		local bannerBg = isLight and { 0.98, 0.94, 0.84 } or { 0.24, 0.18, 0.08 }
		local bannerFg = isLight and { 0.50, 0.26, 0.00 } or { 0.98, 0.85, 0.48 }
		local crBanner = contrastRatio(bannerFg, bannerBg)
		check(crBanner >= 4.5, string.format("G9: %s coldStartBanner contrast %.2f:1 >= 4.5:1", tc.label, crBanner))

		-- Major #5 regression: Popover itemFs contrast >= 4.5:1 against popover toolbarBg across all themes
		local tbR, tbG, tbB = compositeRGB(pal.toolbarBg or pal.cardBg, bgWin)
		for _, pop in ipairs({ EFUI._test.testPopover, EFUI._test.soldPopover }) do
			if pop and pop.itemFs and type(pop.itemFs._textColor) == "table" then
				local pFgR, pFgG, pFgB = compositeRGB(pop.itemFs._textColor, { tbR, tbG, tbB, 1 })
				local crPop = contrastRatio({ pFgR, pFgG, pFgB }, { tbR, tbG, tbB })
				check(crPop >= 4.5, string.format("G9-reg: %s popover itemFs contrast %.2f:1 >= 4.5:1", tc.label, crPop))
			end
		end

		-- Major #5 regression: Apple Dark scanBtn fill & hover fill contrast >= 4.5:1 against white text
		if tc.skin == "standard" and tc.mode == "dark" then
			local sb = EFUI._test.scanBtn
			check(sb ~= nil and sb._mmPlate ~= nil and type(sb._mmPlate._baseFill) == "table",
				"G9-reg: scanBtn exposes _mmPlate._baseFill")
			local sbBgR, sbBgG, sbBgB = compositeRGB(sb._mmPlate._baseFill, { cardR, cardG, cardB, 1 })
			local sbFg = (sb.fs and sb.fs._textColor) or { 1, 1, 1, 1 }
			local crScan = contrastRatio({ sbFg[1], sbFg[2], sbFg[3] }, { sbBgR, sbBgG, sbBgB })
			check(crScan >= 4.5, string.format("G9-reg: Apple Dark scanBtn fill contrast %.2f:1 >= 4.5:1", crScan))
			if type(sb._mmPlate._hoverFill) == "table" then
				local hBgR, hBgG, hBgB = compositeRGB(sb._mmPlate._hoverFill, { cardR, cardG, cardB, 1 })
				local crScanHover = contrastRatio({ sbFg[1], sbFg[2], sbFg[3] }, { hBgR, hBgG, hBgB })
				check(crScanHover >= 4.5, string.format("G9-reg: Apple Dark scanBtn hover contrast %.2f:1 >= 4.5:1", crScanHover))
			end
		end
	end

	-- Nit #2 regression: Duration buttons removed; live theme switch while testPopover is shown repaints confirmBtn/cancelBtn
	API.SetSkin("standard")
	Theme.SetMode("dark")
	EFUI._test.openTestPopover({ itemID = 10504, name = "Green Lens", buyCopper = 100000, avgSellCopper = 200000, maxRelists = 4 })
	Theme.SetMode("light")
	local pop = EFUI._test.testPopover
	check(pop ~= nil and pop.durBtns == nil and EFUI._test.durationBtns == nil,
		"G9-reg: Duration buttons (2h/8h/24h) removed from testPopover and top bar")
	local cbtn = pop and pop.confirmBtn
	check(cbtn ~= nil and cbtn._mmPlate ~= nil and type(cbtn._mmPlate._baseFill) == "table",
		"G9-reg: testPopover confirmBtn has painted plate on live theme switch")
	approx(cbtn._mmPlate._baseFill[3], 0.78, 0.05,
		"G9-reg: Live dark->light theme switch repaints testPopover confirmBtn to Apple Light active blue")
	EFUI.CloseModals()

	-- Nit #4 regression: Sniper Workspace Bar matches UI_Sniper.lua (glass_r10 & exact button widths)
	eq(EFUI._test.workspaceBar._bg and EFUI._test.workspaceBar._bg.kind, "glass_r10",
		"G9-reg: Workspace bar uses glass_r10 matching UI_Sniper.lua")
	local expectedWsW = { sniper_gap = 96, sniper_vendor = 108, sniper_de = 132, equip_flipper = 134 }
	for k, wExp in pairs(expectedWsW) do
		local b = EFUI._test.workspaceButtons and EFUI._test.workspaceButtons[k]
		check(b ~= nil, "G9-reg: Workspace bar button exists for " .. k)
		eq(b:GetWidth(), wExp, "G9-reg: Workspace bar button " .. k .. " width == " .. wExp .. " matching UI_Sniper.lua")
	end

	-- Nit #3 regression: Tier 4 target cell has no redundant outer mutedHex wrapper around formatMoney
	local oppTblG9 = EFUI._test.oppTable
	oppTblG9.setRows({
		{
			itemID = 10504, itemLevel = 45, suffixID = 0, name = "Green Lens",
			quality = 2, icon = 133023, buyCopper = 50000, priceTier = 4,
			avgSellCopper = nil, testTargetCopper = 125000, demandScore = 50,
			baseSalesPerDay = 1.0, expDepositBurn = 1000, depositUnknown = false,
		},
	})
	local t4Frame = oppTblG9.scrollBox._frames and oppTblG9.scrollBox._frames[1]
	local t4Text = t4Frame and t4Frame.cellsByKey and t4Frame.cellsByKey.safeExitCap
		and t4Frame.cellsByKey.safeExitCap.fs and t4Frame.cellsByKey.safeExitCap.fs:GetText() or ""
	check(t4Text:find("T4|r ", 1, true) ~= nil and t4Text:sub(-4) ~= "|r|r",
		"G9-reg: Tier 4 safeExitCap cell has no redundant outer color wrapper (got: " .. tostring(t4Text) .. ")")

	-- Restore original skin/mode
	API.SetSkin(origSkin)
	Theme.SetMode(origMode)

	-- Verify ZERO flat 1px top specular highlights and ZERO idle OnUpdate across all EquipFlipper frames
	local efFrameCount, specularCount, onUpdateCount = 0, 0, 0
	for _, f in ipairs(createdFrames) do
		if isDescendantOf(f, view) or f == EFUI._test.testPopover or f == EFUI._test.soldPopover then
			efFrameCount = efFrameCount + 1
			if type(f.GetScript) == "function" and f:GetScript("OnUpdate") ~= nil then
				onUpdateCount = onUpdateCount + 1
			end
			if f._bg and f._bg.specular ~= nil then
				specularCount = specularCount + 1
			end
			for _, reg in ipairs(f._regions or {}) do
				local tex = (type(reg.GetTexture) == "function") and tostring(reg:GetTexture() or "") or ""
				if tex:find("specular_top", 1, true) ~= nil then
					specularCount = specularCount + 1
				end
			end
		end
	end
	check(efFrameCount > 10, "G9: Audited " .. tostring(efFrameCount) .. " Equipment Flipper frames")
	eq(specularCount, 0, "G9: ZERO flat 1px top specular highlights across Equipment Flipper UI")
	eq(onUpdateCount, 0, "G9: ZERO idle OnUpdate scripts across Equipment Flipper UI")

	-- Verify GET_ITEM_INFO_RECEIVED unregisters cleanly on Hide()
	eq(view._events and view._events.GET_ITEM_INFO_RECEIVED, true,
		"G9: GET_ITEM_INFO_RECEIVED registered while Equipment Flipper view is shown")
	app.setTab("dashboard")
	check(not (view._events and view._events.GET_ITEM_INFO_RECEIVED),
		"G9: GET_ITEM_INFO_RECEIVED unregistered on Hide()")
end

---------------------------------------------------------------------------------------------------
-- GROUP 9B: Post-Review Regressions (Major #1 GET_ITEM_INFO Cache Invalidation & Major #3 Unknown Suffix Isolation)
---------------------------------------------------------------------------------------------------
do
	-- Major #1 regression: GET_ITEM_INFO_RECEIVED invalidates EquipFlipperEngine dataset cache (active & inactive paths)
	withSyntheticEnv(function()
		local econ = "EF-Reg-M1"
		local ts = 1796083200
		local dayNum = math.floor(ts / 86400)
		local prevTimer = _G.C_Timer
		_G.time = function() return ts end
		_G.MerchantMasterDB = {}
		_G.MerchantMasterLedgerDB = {}
		ns.DetectActiveEconomy = function() return econ end
		ns.CurrentEconomyInfo = function() return makeEconInfo(econ) end
		ns.GetMultiSourceDemand = function() return { effectiveDailySold = 2.0 } end
		ns.GetItemMarketPrice = function() return 100000, "Mock", 2 end
		ns.ComputeSmartCraftCost = function() return nil end

		local curVendorSell = nil
		ns.GetLinkVerifiedVendorSell = function(itemID)
			if itemID == 10504 then
				if curVendorSell == nil then return nil, false, false end
				return curVendorSell, true, false
			end
			return 500, true, false
		end
		SniperEngine.GetLinkVerifiedVendorSell = ns.GetLinkVerifiedVendorSell

		ArmoryDB.Init(_G.MerchantMasterDB)
		Store.Init()
		ArmoryDB.BeginScanSession(econ)
		ArmoryDB.IngestBrowseBatch({
			{ itemID = 10504, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 0 }, minPrice = 80000, totalQuantity = 2 },
		}, econ)
		ArmoryDB.FinishBrowseScan(econ, false)
		local kLens = ArmoryDB.MakeKey(10504, 45, 0)
		_G.MerchantMasterDB.armoryVariantHist[econ][kLens] =
			string.format("v1:%d,220000,0,0,2,2;%d,220000,0,0,2,2;%d,220000,0,0,2,2", dayNum - 2, dayNum - 1, dayNum)

		EFE.Invalidate()
		EFUI.Invalidate()
		app.setTab("equip_flipper")
		EFUI.Refresh(app.buildEquipFlipperContext({ econInfo = makeEconInfo(econ) }))
		local view = EFUI.GetView()
		local st = EFUI._test.state
		check(st.dataset and st.dataset.rowsByKey[kLens]
			and st.dataset.rowsByKey[kLens].vendorSellSource == "db2"
			and st.dataset.rowsByKey[kLens].needsLiveHydration == true
			and st.dataset.rowsByKey[kLens].depositUnknown == false,
			"G9B-M1: Initially uncached live 10504 resolves Tier 2 DB2 sellPrice with needsLiveHydration == true")

		-- Hydrate vendorSell WITHOUT changing pricesEpoch/priceDataRev/salesVer/testRev
		local scheduledFlush = nil
		_G.C_Timer = { After = function(_, fn) scheduledFlush = fn end }
		curVendorSell = 1000
		st.requestedItemIDs[10504] = true
		view:GetScript("OnEvent")(view, "GET_ITEM_INFO_RECEIVED", 10504, true)
		check(type(scheduledFlush) == "function", "G9B-M1: GET_ITEM_INFO_RECEIVED schedules coalesced flush")
		scheduledFlush()

		check(st.dataset and st.dataset.rowsByKey[kLens]
			and st.dataset.rowsByKey[kLens].depositUnknown == false
			and st.dataset.rowsByKey[kLens].vendorSellSource == "live"
			and st.dataset.rowsByKey[kLens].needsLiveHydration == false
			and st.dataset.rowsByKey[kLens].vendorSell == 1000,
			"G9B-M1: flush() upgrades DB2 row in-place to live vendorSell=1000 (needsLiveHydration=false)")

		-- Inactive path: hide tab before flush() runs -> must mark dirty=true and invalidate EFE cache
		scheduledFlush = nil
		curVendorSell = 2500
		st.requestedItemIDs[10504] = true
		view:GetScript("OnEvent")(view, "GET_ITEM_INFO_RECEIVED", 10504, true)
		app.setTab("dashboard")
		check(type(scheduledFlush) == "function", "G9B-M1: Inactive path captured pending flush")
		scheduledFlush()
		eq(st.dirty, true, "G9B-M1: flush() while hidden marks UI dirty == true")
		eq(st.dataset, nil, "G9B-M1: flush() while hidden clears UI dataset")
		local rebuilt = EFE.BuildDataset({ econKey = econ })
		eq(rebuilt.rowsByKey[kLens].vendorSell, 2500,
			"G9B-M1: flush() while hidden invalidated EFE cache (subsequent BuildDataset without forceRebuild sees vendorSell=2500)")

		_G.C_Timer = prevTimer
	end)

	-- Major #3 regression: Unrecognized non-zero suffixID never inherits 'No Suffix' personal realized sales
	withSyntheticEnv(function()
		local econ = "EF-Reg-M3"
		local charKey = "EF-Reg-M3-Forever-Tester"
		local ts = 1796083200
		_G.time = function() return ts end
		_G.MerchantMasterDB = { chars = { [charKey] = { name = "Tester", economy = econ } } }
		_G.MerchantMasterLedgerDB = {}
		ns.DetectActiveEconomy = function() return econ end
		ns.CurrentEconomyInfo = function() return makeEconInfo(econ) end
		ns.GetMultiSourceDemand = function() return { effectiveDailySold = 2.0 } end
		ns.GetItemMarketPrice = function() return 100000, "Mock", 2 end
		ns.ComputeSmartCraftCost = function() return nil end
		ns.GetLinkVerifiedVendorSell = function() return 1000, true, false end
		SniperEngine.GetLinkVerifiedVendorSell = ns.GetLinkVerifiedVendorSell

		ArmoryDB.Init(_G.MerchantMasterDB)
		Store.Init()
		-- Record No Suffix personal realized sales for item 10504 ("Green Lens")
		for i = 1, 3 do
			Store.Append({
				char = charKey, econ = econ, type = "AH_SELL",
				itemID = 10504, qty = 1, unit = 500000, total = 475000,
				time = ts - i * 3600,
				extra = { name = "Green Lens", gross = 500000 },
			})
		end

		local unknownSuf = 999999
		eq(EFE.GetCanonicalSuffixName(unknownSuf), nil, "G9B-M3: suffixID 999999 is unrecognized by ArmoryData")

		local pIdx = EFE.BuildPersonalHistoryIndex(econ)
		check(EFE.GetPersonalRecord(pIdx, 10504, 0) ~= nil, "G9B-M3: No Suffix personal record exists for 10504")
		eq(EFE.GetPersonalRecord(pIdx, 10504, unknownSuf), nil,
			"G9B-M3: EFE.GetPersonalRecord returns nil for unrecognized non-zero suffixID")

		ArmoryDB.BeginScanSession(econ)
		ArmoryDB.IngestBrowseBatch({
			{ itemID = 10504, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 0 }, minPrice = 100000, totalQuantity = 2 },
			{ itemID = 10504, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = unknownSuf }, minPrice = 100000, totalQuantity = 1 },
		}, econ)
		ArmoryDB.FinishBrowseScan(econ, false)

		EFE.Invalidate()
		EFUI.Invalidate()
		local ds = EFE.BuildDataset({ econKey = econ, forceRebuild = true })
		local kBase = ArmoryDB.MakeKey(10504, 45, 0)
		local kUnk = ArmoryDB.MakeKey(10504, 45, unknownSuf)
		check(ds.rowsByKey[kBase] and ds.rowsByKey[kBase].priceTier == 1 and ds.rowsByKey[kBase].personalSoldCount == 3,
			"G9B-M3: No Suffix variant receives its own Tier 1 personal record (soldCount=3)")
		check(ds.rowsByKey[kUnk] ~= nil, "G9B-M3: Unknown suffix variant exists in dataset")
		eq(ds.rowsByKey[kUnk].canonicalSuffixName, nil, "G9B-M3: Unknown suffix variant has nil canonicalSuffixName")
		eq(ds.rowsByKey[kUnk].personalSoldCount, 0,
			"G9B-M3: Unknown suffix variant does NOT inherit No Suffix personal sales")
		check(ds.rowsByKey[kUnk].priceTier ~= 1,
			"G9B-M3: Unknown suffix variant is NOT promoted to Tier 1 via No Suffix sales")
	end)
end

---------------------------------------------------------------------------------------------------
-- GROUP 10: Bytecode OP_SETGLOBAL == 0 Scanner & Pure ASCII Audit
---------------------------------------------------------------------------------------------------
do
	local function auditLua51Bytecode(filePath)
		local fh = assert(io.open(filePath, "rb"))
		local src = fh:read("*a")
		fh:close()
		local nonAscii = 0
		for i = 1, #src do
			if src:byte(i) > 127 then nonAscii = nonAscii + 1 end
		end

		local fn, err = loadfile(filePath)
		check(fn ~= nil, "G10: Compile " .. filePath .. ": " .. tostring(err))
		local dump = string.dump(fn)
		check(dump:sub(1, 4) == "\27Lua" and dump:byte(5) == 0x51, "G10: Lua 5.1 bytecode header for " .. filePath)
		local intSize = dump:byte(8)
		local sizeT = dump:byte(9)
		local instSize = dump:byte(10)
		local numSize = dump:byte(11)
		eq(instSize, 4, "G10: 32-bit Lua 5.1 instructions for " .. filePath)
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
			nonAscii = nonAscii,
			maxLocals = maxLocals,
			maxUpvalues = maxUpvalues,
			setGlobalCount = setGlobalCount,
		}
	end

	local targetFiles = {
		"Data_BoECatalog.lua",
		"EquipFlipperEngine.lua",
		"UI_EquipFlipper.lua",
		"ArmoryDB.lua",
		"ArmoryData.lua",
		"Analytics/Capture.lua",
		"UI_AHSellTab.lua",
	}
	for _, fname in ipairs(targetFiles) do
		local res = auditLua51Bytecode(host.addonDir .. fname)
		eq(res.setGlobalCount, 0, "G10: " .. fname .. " OP_SETGLOBAL == 0")
		eq(res.nonAscii, 0, "G10: " .. fname .. " is pure ASCII")
		check(res.maxLocals <= 180 and res.maxUpvalues <= 52,
			string.format("G10: %s Lua 5.1 caps safe (locals=%d/200, upvalues=%d/60)", fname, res.maxLocals, res.maxUpvalues))
	end
	for _, fname in ipairs({ "MarketScan.lua" }) do
		local res = auditLua51Bytecode(host.addonDir .. fname)
		eq(res.setGlobalCount, 0, "G10: " .. fname .. " OP_SETGLOBAL == 0")
		check(res.maxLocals <= 198 and res.maxUpvalues <= 55,
			string.format("G10: %s Lua 5.1 caps safe (locals=%d/200, upvalues=%d/60)", fname, res.maxLocals, res.maxUpvalues))
	end
end

---------------------------------------------------------------------------------------------------
-- GROUP 11: Async Build, Static Demand Caching, Browse Commit & In-Place Hydration Performance
---------------------------------------------------------------------------------------------------
do
	-- 11A. BuildDatasetAsync parity vs BuildDataset + multi-slice yielding + evalDepth == 0 across yields/cancel
	withSyntheticEnv(function()
		local econ = "EF-G11A"
		local ts = 1796083200
		local prevTimer = _G.C_Timer
		local prevProf = _G.debugprofilestop
		local prevBegin = ns.BeginEval
		local prevEnd = ns.EndEval
		local evalBalance = 0

		local ok11A, err11A = pcall(function()
			_G.time = function() return ts end
			_G.MerchantMasterDB = {}
			_G.MerchantMasterLedgerDB = {}
			ns.DetectActiveEconomy = function() return econ end
			ns.CurrentEconomyInfo = function() return makeEconInfo(econ) end
			ns.GetMultiSourceDemand = function() return { effectiveDailySold = 2.0 } end
			ns.GetItemMarketPrice = function() return 150000, "Mock", 3 end
			ns.ComputeSmartCraftCost = function() return nil end
			ns.GetLinkVerifiedVendorSell = function() return 1500, true, false end
			SniperEngine.GetLinkVerifiedVendorSell = ns.GetLinkVerifiedVendorSell

			ArmoryData.EnsureLoaded()
			ArmoryDB.Init(_G.MerchantMasterDB)
			Store.Init()

			local batch = {}
			for id, rec in pairs(ArmoryData.GetAllItems()) do
				if EFE.GetCategory(rec) ~= nil then
					local ilv = rec.ilvl or 40
					batch[#batch + 1] = {
						itemID = id,
						itemKey = { itemID = id, itemLevel = ilv, itemSuffix = 0 },
						minPrice = 45000 + (#batch * 100),
						totalQuantity = 2,
					}
					if #batch >= 120 then break end
				end
			end
			check(#batch >= 100, "G11A: Collected >= 100 real BoE equipment items (got " .. tostring(#batch) .. ")")

			ArmoryDB.BeginScanSession(econ)
			ArmoryDB.IngestBrowseBatch(batch, econ)
			ArmoryDB.FinishBrowseScan(econ, false)

			local syncDs = EFE.BuildDataset({ econKey = econ, forceRebuild = true })
			eq(#syncDs.rows, #batch, "G11A: Sync BuildDataset built all seeded items")

			EFE.Invalidate()
			_G.debugprofilestop = nil
			local timerQueue = {}
			_G.C_Timer = {
				After = function(_, cb)
					timerQueue[#timerQueue + 1] = cb
				end,
			}
			ns.BeginEval = function(...)
				evalBalance = evalBalance + 1
				if type(prevBegin) == "function" then return prevBegin(...) end
			end
			ns.EndEval = function(...)
				local r
				if type(prevEnd) == "function" then r = prevEnd(...) end
				evalBalance = evalBalance - 1
				return r
			end

			local asyncDs, progressCalls, doneCalls = nil, 0, 0
			local immediateDs, finishedNow = EFE.BuildDatasetAsync({ econKey = econ, forceRebuild = true }, function(ds)
				doneCalls = doneCalls + 1
				asyncDs = ds
			end, function()
				progressCalls = progressCalls + 1
			end)

			eq(finishedNow, false, "G11A: >80 candidates yields across slices on Slice 1")
			eq(immediateDs, nil, "G11A: Async Slice 1 returns nil before final slice")
			eq(#timerQueue, 1, "G11A: Async Slice 1 scheduled continuation via C_Timer.After")
			eq(evalBalance, 0, "G11A: evalDepth == 0 cleanly after Slice 1 yield")

			local stepIdx = 0
			while stepIdx < #timerQueue do
				stepIdx = stepIdx + 1
				timerQueue[stepIdx]()
				eq(evalBalance, 0, "G11A: evalDepth == 0 after slice step " .. tostring(stepIdx))
			end
			check(stepIdx >= 2, "G11A: Executed multiple async slices (" .. tostring(stepIdx) .. " yielded steps)")
			eq(doneCalls, 1, "G11A: BuildDatasetAsync invoked onDone once")
			check(progressCalls >= 1, "G11A: BuildDatasetAsync reported progress")
			check(asyncDs ~= nil, "G11A: BuildDatasetAsync delivered dataset")
			eq(#asyncDs.rows, #syncDs.rows, "G11A: Async row count matches Sync row count")
			eq(asyncDs.readyFlips, syncDs.readyFlips, "G11A: Async readyFlips matches Sync")
			eq(asyncDs.trapCount, syncDs.trapCount, "G11A: Async trapCount matches Sync")
			eq(asyncDs.goldPotential, syncDs.goldPotential, "G11A: Async goldPotential matches Sync")
			for t = 1, 4 do
				eq(asyncDs.tierCounts[t], syncDs.tierCounts[t], "G11A: Async tierCounts[" .. tostring(t) .. "] matches Sync")
			end

			-- Mid-flight cancellation leaves evalDepth == 0 and prevents stale callback delivery
			EFE.Invalidate()
			timerQueue = {}
			local staleDone = 0
			local _, finCancel = EFE.BuildDatasetAsync({ econKey = econ, forceRebuild = true }, function()
				staleDone = staleDone + 1
			end)
			eq(finCancel, false, "G11A: Cancellation setup started async build")
			eq(evalBalance, 0, "G11A: evalDepth == 0 before CancelAsyncBuild")
			EFE.CancelAsyncBuild()
			for i = 1, #timerQueue do
				timerQueue[i]()
			end
			eq(staleDone, 0, "G11A: CancelAsyncBuild suppresses stale onDone callback")
			eq(evalBalance, 0, "G11A: evalDepth == 0 after CancelAsyncBuild")
		end)

		_G.C_Timer = prevTimer
		_G.debugprofilestop = prevProf
		ns.BeginEval = prevBegin
		ns.EndEval = prevEnd
		if not ok11A then error(err11A, 0) end
	end)

	-- 11B. staticDemandCache hits deduplicate ComputeSchoolPowerValues across builds & Invalidate(), reset on fn change
	withSyntheticEnv(function()
		ArmoryData.EnsureLoaded()
		local greenLens = ArmoryData.GetItem(10504)
		local origPowerFn = ArmoryEngine.ComputeSchoolPowerValues
		local powerCalls = 0
		local ok11B, err11B = pcall(function()
			ArmoryEngine.ComputeSchoolPowerValues = function(...)
				powerCalls = powerCalls + 1
				return origPowerFn(...)
			end
			-- First call installs new function ref and computes once per matched unique school
			local d1 = EFE.ComputeDemandBase(greenLens, 0, nil, 1.5, 2, false)
			local firstCalls = powerCalls
			eq(firstCalls, 7,
				"G11B: First ComputeDemandBase deduped schoolPower calls to 7 unique cloth schools (down from 16)")

			-- EFE.Invalidate() MUST NOT wipe staticDemandCache
			EFE.Invalidate()
			local d2 = EFE.ComputeDemandBase(greenLens, 0, nil, 3.0, 4, false)
			eq(powerCalls, firstCalls, "G11B: Second ComputeDemandBase after Invalidate() hit staticDemandCache (0 extra calls)")
			eq(d2.breadthPts, d1.breadthPts, "G11B: Cached breadthPts preserved")
			eq(d2.statPts, d1.statPts, "G11B: Cached statPts preserved")

			-- Replacing ComputeSchoolPowerValues function ref automatically invalidates staticDemandCache
			local secondFnCalls = 0
			ArmoryEngine.ComputeSchoolPowerValues = function(...)
				secondFnCalls = secondFnCalls + 1
				return origPowerFn(...)
			end
			local d3 = EFE.ComputeDemandBase(greenLens, 0, nil, 1.5, 2, false)
			check(secondFnCalls > 0, "G11B: Changing ComputeSchoolPowerValues fn ref auto-resets staticDemandCache")
			eq(d3.breadthPts, d1.breadthPts, "G11B: Recomputed breadthPts matches")
		end)
		ArmoryEngine.ComputeSchoolPowerValues = origPowerFn
		if not ok11B then error(err11B, 0) end
	end)

	-- 11C. ArmoryDB.FinishBrowseScan(..., { async = true }) uses commitMinMapAsync for >250 items while default stays sync
	do
		local prevDB = _G.MerchantMasterDB
		local prevTime = _G.time
		local prevTimer = _G.C_Timer
		local prevProf = _G.debugprofilestop
		local prevDetect = ns.DetectActiveEconomy
		local prevCurEcon = ns.CurrentEconomyInfo
		local ok11C, err11C = pcall(function()
			local ts = 1796083200
			_G.time = function() return ts end
			_G.MerchantMasterDB = {}
			_G.debugprofilestop = nil
			local qAsync = {}
			_G.C_Timer = { After = function(_, fn) qAsync[#qAsync + 1] = fn end }

			ArmoryData.EnsureLoaded()
			ArmoryDB.Init(_G.MerchantMasterDB)

			local bigBatch = {}
			for id, rec in pairs(ArmoryData.GetAllItems()) do
				if EFE.GetCategory(rec) ~= nil then
					bigBatch[#bigBatch + 1] = {
						itemID = id,
						itemKey = { itemID = id, itemLevel = rec.ilvl or 30, itemSuffix = 0 },
						minPrice = 20000 + #bigBatch,
						totalQuantity = 1,
					}
					if #bigBatch >= 280 then break end
				end
			end
			check(#bigBatch > 250, "G11C: Seeded >250 BoE batch (" .. tostring(#bigBatch) .. ")")

			local econA = "EF-G11C-Async"
			ns.DetectActiveEconomy = function() return econA end
			ns.CurrentEconomyInfo = function() return makeEconInfo(econA) end
			ArmoryDB.BeginScanSession(econA)
			ArmoryDB.IngestBrowseBatch(bigBatch, econA)
			ArmoryDB.FinishBrowseScan(econA, false, { async = true })
			eq(ArmoryDB.IsAsyncCommitActive(), true, "G11C: FinishBrowseScan({ async = true }) >250 items starts activeAsyncCommit")
			check(#qAsync >= 1, "G11C: Async browse commit scheduled frame continuation")

			local idx = 0
			while idx < #qAsync do
				idx = idx + 1
				qAsync[idx]()
			end
			eq(ArmoryDB.IsAsyncCommitActive(), false, "G11C: IsAsyncCommitActive() == false once async commit completes")
			local curA = ArmoryDB.GetRawPriceCursor(econA)
			check(curA and (curA.count or 0) == #bigBatch and (curA.completeSeq or 0) >= 1,
				"G11C: All async browse entries committed to ArmoryDB")

			-- Partial FinishBrowseScan({ async = true }) >250 items also tracks IsAsyncCommitActive == true and aborts cleanly in combat
			qAsync = {}
			local econP = "EF-G11C-Partial"
			local combatCalls = 0
			local prevInCombat = _G.InCombatLockdown
			ns.DetectActiveEconomy = function() return econP end
			ns.CurrentEconomyInfo = function() return makeEconInfo(econP) end
			ArmoryDB.RegisterOnChange(function(evEcon)
				if evEcon == econP then combatCalls = combatCalls + 1 end
			end)
			ArmoryDB.BeginScanSession(econP)
			ArmoryDB.IngestBrowseBatch(bigBatch, econP)
			ArmoryDB.FinishBrowseScan(econP, true, { async = true })
			eq(ArmoryDB.IsAsyncCommitActive(), true, "G11C: Partial FinishBrowseScan({ async = true }) >250 sets IsAsyncCommitActive == true")
			check(#qAsync >= 1, "G11C: Partial async commit scheduled continuation")
			_G.InCombatLockdown = function() return true end
			qAsync[1]()
			_G.InCombatLockdown = prevInCombat
			eq(ArmoryDB.IsAsyncCommitActive(), false, "G11C: Combat abort clears IsAsyncCommitActive == false")
			check(combatCalls >= 1, "G11C: Aborted async commit fires fireOnChange so deferred UI unsticks")

			-- Partial FinishBrowseScan({ async = true }) >250 items draining all qAsync callbacks completes cleanly without nil prevEntries crash
			qAsync = {}
			local econP2 = "EF-G11C-PartialDrain"
			local partialDrainCalls = 0
			ns.DetectActiveEconomy = function() return econP2 end
			ns.CurrentEconomyInfo = function() return makeEconInfo(econP2) end
			ArmoryDB.RegisterOnChange(function(evEcon)
				if evEcon == econP2 then partialDrainCalls = partialDrainCalls + 1 end
			end)
			ArmoryDB.BeginScanSession(econP2)
			ArmoryDB.IngestBrowseBatch(bigBatch, econP2)
			ArmoryDB.FinishBrowseScan(econP2, true, { async = true })
			eq(ArmoryDB.IsAsyncCommitActive(), true, "G11C: Partial FinishBrowseScan({ async = true }) >250 sets IsAsyncCommitActive == true before drain")
			local idxP2 = 0
			while idxP2 < #qAsync do
				idxP2 = idxP2 + 1
				qAsync[idxP2]()
			end
			eq(ArmoryDB.IsAsyncCommitActive(), false, "G11C: Partial async commit clears IsAsyncCommitActive == false after drain")
			local curP2 = ArmoryDB.GetRawPriceCursor(econP2)
			eq(curP2 and curP2.count or 0, #bigBatch, "G11C: Partial async commit writes all entries")
			check(partialDrainCalls >= 1, "G11C: Partial async commit fires RegisterOnChange after completion")

			-- Default FinishBrowseScan without { async = true } remains synchronous (preserves R2.2a)
			qAsync = {}
			local econS = "EF-G11C-Sync"
			ns.DetectActiveEconomy = function() return econS end
			ns.CurrentEconomyInfo = function() return makeEconInfo(econS) end
			ArmoryDB.BeginScanSession(econS)
			ArmoryDB.IngestBrowseBatch(bigBatch, econS)
			ArmoryDB.FinishBrowseScan(econS, false)
			eq(ArmoryDB.IsAsyncCommitActive(), false, "G11C: Default FinishBrowseScan remains synchronous")
			local curS = ArmoryDB.GetRawPriceCursor(econS)
			eq(curS and curS.count or 0, #bigBatch, "G11C: Synchronous browse entries committed immediately before any timer tick")
		end)
		_G.MerchantMasterDB = prevDB
		_G.time = prevTime
		_G.C_Timer = prevTimer
		_G.debugprofilestop = prevProf
		ns.DetectActiveEconomy = prevDetect
		ns.CurrentEconomyInfo = prevCurEcon
		ArmoryDB.Init(_G.MerchantMasterDB)
		EFE.Invalidate()
		if not ok11C then error(err11C, 0) end
	end

	-- 11D & 11E & 11F: Mid-scan deferral, in-place GET_ITEM_INFO hydration (0 BuildDataset calls), and syncScanControls dirty guard
	withSyntheticEnv(function()
		local econ = "EF-G11D"
		local ts = 1796083200
		local dayNum = math.floor(ts / 86400)
		local prevTimer = _G.C_Timer
		local prevGetState = ns.MarketScan and ns.MarketScan.GetState
		local prevIsAsync = ArmoryDB.IsAsyncCommitActive
		local prevBuild = EFE.BuildDataset
		local prevBuildAsync = EFE.BuildDatasetAsync
		local prevPatch = EFE.PatchHydratedVendorSell

		local ok11UI, err11UI = pcall(function()
			_G.time = function() return ts end
			_G.MerchantMasterDB = {}
			_G.MerchantMasterLedgerDB = {}
			ns.DetectActiveEconomy = function() return econ end
			ns.CurrentEconomyInfo = function() return makeEconInfo(econ) end
			ns.GetMultiSourceDemand = function() return { effectiveDailySold = 2.0 } end
			ns.GetItemMarketPrice = function() return 100000, "Mock", 2 end
			ns.ComputeSmartCraftCost = function() return nil end

			local vendor10504 = nil
			ns.GetLinkVerifiedVendorSell = function(itemID)
				if itemID == 10504 then
					if vendor10504 == nil then return nil, false, false end
					return vendor10504, true, false
				end
				return 1200, true, false
			end
			SniperEngine.GetLinkVerifiedVendorSell = ns.GetLinkVerifiedVendorSell

			ArmoryDB.Init(_G.MerchantMasterDB)
			Store.Init()
			ArmoryDB.BeginScanSession(econ)
			ArmoryDB.IngestBrowseBatch({
				{ itemID = 10504, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 0 }, minPrice = 80000, totalQuantity = 2 },
			}, econ)
			ArmoryDB.FinishBrowseScan(econ, false)
			local k10504 = ArmoryDB.MakeKey(10504, 45, 0)
			_G.MerchantMasterDB.armoryVariantHist[econ][k10504] =
				string.format("v1:%d,220000,0,0,2,2;%d,220000,0,0,2,2;%d,220000,0,0,2,2", dayNum - 2, dayNum - 1, dayNum)

			-- 11D. Mid-scan deferral while MarketScan active or ArmoryDB async commit active
			local buildCalls = 0
			EFE.BuildDataset = function(...)
				buildCalls = buildCalls + 1
				return prevBuild(...)
			end
			EFE.BuildDatasetAsync = function(...)
				buildCalls = buildCalls + 1
				return prevBuildAsync(...)
			end

			local scanActive = true
			local scanPct = 35
			ns.MarketScan.GetState = function()
				return { active = scanActive, progressPct = scanPct, matchedCount = 12, page = 1 }
			end
			local commitActive = false
			ArmoryDB.IsAsyncCommitActive = function()
				return commitActive
			end

			if app.ui and app.ui.searchBox and app.ui.searchBox.SetText then
				app.ui.searchBox:SetText("")
			end
			EFE.Invalidate()
			EFUI.Invalidate()
			app.setTab("equip_flipper")
			EFUI.Refresh(app.buildEquipFlipperContext({ econInfo = makeEconInfo(econ), reason = "armory_db" }))
			local st = EFUI._test.state
			eq(buildCalls, 0, "G11D: 0 builds run while MarketScan.GetState().active == true")
			eq(st.dirty, true, "G11D: Mid-scan refresh keeps S.dirty == true")

			scanActive = false
			commitActive = true
			EFUI.OnScanStateChanged({ active = false })
			eq(buildCalls, 0, "G11D: 0 builds run while ArmoryDB.IsAsyncCommitActive() == true")

			commitActive = false
			EFUI.OnScanStateChanged({ active = false })
			eq(buildCalls, 1, "G11D: Deferred rebuild runs once both scan & async commit finish")
			eq(st.dirty, false, "G11D: Deferred rebuild clears S.dirty")

			-- 11D-ext1: Opening tab runs only 1 Slice 1 (OnShow + EFUI.Refresh coalesced)
			EFE.Invalidate()
			EFUI.Invalidate()
			app.setTab("dashboard")
			buildCalls = 0
			scanActive = false
			commitActive = false
			app.setTab("equip_flipper")
			eq(buildCalls, 1, "G11D: app.setTab('equip_flipper') triggers single Slice 1 (no double build across OnShow+Refresh)")

			-- 11D-ext2: EFUI.Invalidate('armory_db') + EFUI.Refresh('armory_db') honors 0.35s trailing debounce
			local debTimerDelay, debTimerCb = nil, nil
			local prevDebTimer = _G.C_Timer
			_G.C_Timer = {
				After = function(delay, cb)
					debTimerDelay = delay
					debTimerCb = cb
				end,
			}
			buildCalls = 0
			EFUI.Invalidate("armory_db")
			check(st.dataset ~= nil and st.dirty == true, "G11D: Soft armory_db invalidation preserves S.dataset while marking dirty")
			EFUI.Refresh(app.buildEquipFlipperContext({ econInfo = makeEconInfo(econ), reason = "armory_db" }))
			eq(buildCalls, 0, "G11D: Soft armory_db refresh does not rebuild synchronously before 0.35s debounce fires")
			approx(debTimerDelay or 0, 0.35, 0.01, "G11D: Trailing debounce delay == 0.35s")
			check(type(debTimerCb) == "function", "G11D: Debounce scheduled callback")
			debTimerCb()
			eq(buildCalls, 1, "G11D: Debounce callback performs deferred rebuild once")
			_G.C_Timer = prevDebTimer

			-- 11D-ext3: Mid-build async scan start cancels in-flight BuildDatasetAsync
			local cancelCalled = 0
			local origCancel = EFE.CancelAsyncBuild
			EFE.CancelAsyncBuild = function(...)
				cancelCalled = cancelCalled + 1
				return origCancel(...)
			end
			scanActive = true
			st.isBuilding = true
			EFUI.Refresh(app.buildEquipFlipperContext({ econInfo = makeEconInfo(econ), reason = "manual" }))
			check(cancelCalled >= 1 and st.isBuilding == false and st.dirty == true,
				"G11D: Busy scan deferral cancels active BuildDatasetAsync before returning")
			EFE.CancelAsyncBuild = origCancel
			scanActive = false
			EFUI.OnScanStateChanged({ active = false })

			-- 11D-ext4: overviewTable.emptyFs distinguishes committing vs scanning, prevents placeholder rows, and populates on completion
			local view11D = EFUI.GetView()
			local ovTbl = EFUI._test.overviewTable
			check(view11D and ovTbl and ovTbl.emptyFs, "G11D-ext4: overviewTable exposes emptyFs")
			EFE.Invalidate()
			EFUI.Invalidate()
			commitActive = true
			scanActive = false
			EFUI.SetSubView("overview")
			EFUI.Refresh(app.buildEquipFlipperContext({ econInfo = makeEconInfo(econ), reason = "manual" }))
			eq(ovTbl.emptyFs:GetText(), "Saving scan results...", "G11D-ext4: overview emptyFs displays commit message during async commit")
			eq(EFUI._test.scanBtn:GetText(), "Saving Scan...", "G11D-ext4: scanBtn reflects active async commit instead of idle Scan button")
			eq(ovTbl._cachedRows and #ovTbl._cachedRows or 0, 0, "G11D-ext4: overview has no zeroed rows under emptyFs during busy state")
			eq(ovTbl.emptyFs:IsShown(), true, "G11D-ext4: overview emptyFs is shown while waiting for commit")
			commitActive = false
			scanActive = true
			EFUI.Refresh(app.buildEquipFlipperContext({ econInfo = makeEconInfo(econ), reason = "manual" }))
			eq(ovTbl.emptyFs:GetText(), "Updating after AH scan completes...", "G11D-ext4: overview emptyFs displays scan message while scan is active")
			eq(EFUI._test.scanBtn:GetText(), "Scanning 35%...", "G11D-ext4: scanBtn shows active scan percentage while scan is active")
			scanActive = false
			EFUI.OnScanStateChanged({ active = false })
			check(st.dataset ~= nil and st.dirty == false, "G11D-ext4: Dataset populates once async commit completes")
			check((ovTbl._cachedRows and #ovTbl._cachedRows or 0) > 0, "G11D-ext4: Overview table populates after commit finishes")
			eq(ovTbl.emptyFs:GetText(), ovTbl._defaultEmptyText, "G11D-ext4: Overview emptyFs restores default empty text")
			eq(ovTbl.emptyFs:IsShown(), false, "G11D-ext4: Overview emptyFs hides after rows populate")

			-- 11D-ext5: BuildDatasetAsync error keeps S.dirty == true and shows load error status
			EFE.Invalidate()
			EFUI.Invalidate()
			local origAsync11D = EFE.BuildDatasetAsync
			EFE.BuildDatasetAsync = function(_, onDone, _)
				onDone(nil, "boom")
				return nil, true
			end
			EFUI.Refresh(app.buildEquipFlipperContext({ econInfo = makeEconInfo(econ), reason = "manual" }))
			eq(st.isBuilding, false, "G11D-ext5: Build error clears S.isBuilding")
			eq(st.dirty, true, "G11D-ext5: Build error preserves S.dirty == true")
			eq(ovTbl.emptyFs:GetText(), "Equipment Flipper load error: boom", "G11D-ext5: Overview emptyFs displays load error text")
			EFE.BuildDatasetAsync = origAsync11D
			EFUI.Refresh(app.buildEquipFlipperContext({ econInfo = makeEconInfo(econ), reason = "manual" }))
			eq(st.dirty, false, "G11D-ext5: Subsequent clean rebuild clears S.dirty and restores data")

			-- 11D-ext6 & 11D-ext7: OnScanStateChanged and background Invalidate/Refresh do not restart/cancel an active initial build
			EFE.Invalidate()
			EFUI.Invalidate()
			local capturedDone67 = nil
			EFE.BuildDatasetAsync = function(_, onDone, onProgress)
				capturedDone67 = onDone
				if onProgress then onProgress(0.25) end
				return nil, false
			end
			EFUI.Refresh(app.buildEquipFlipperContext({ econInfo = makeEconInfo(econ), reason = "manual" }))
			eq(st.isBuilding, true, "G11D-ext6: Initial build yields with S.isBuilding == true")
			eq(ovTbl.emptyFs:GetText(), "Indexing Equipment Flipper... 25%", "G11D-ext6: Overview emptyFs displays 25% progress")
			local tok67 = st.buildToken
			EFUI.OnScanStateChanged({ active = false })
			eq(st.buildToken, tok67, "G11D-ext6: OnScanStateChanged({ active = false }) does not restart active S.isBuilding build")
			eq(st.isBuilding, true, "G11D-ext6: Build remains active after idle scan chrome tick")

			EFUI.Invalidate("armory_db")
			EFUI.Refresh(app.buildEquipFlipperContext({ econInfo = makeEconInfo(econ), reason = "armory_db" }))
			eq(st.buildToken, tok67, "G11D-ext7: Soft armory_db Invalidate+Refresh does not cancel active initial build")
			eq(st.isBuilding, true, "G11D-ext7: Initial build keeps running across armory_db invalidation")
			eq(st.rebuildAfterBuild, true, "G11D-ext7: Queues follow-up rebuild via S.rebuildAfterBuild")

			local postBuildDelay, postBuildCb = nil, nil
			_G.C_Timer = {
				After = function(delay, fn)
					postBuildDelay = delay
					postBuildCb = fn
				end,
			}
			local ds67 = prevBuild(app.buildEquipFlipperContext({ econInfo = makeEconInfo(econ) }))
			check(ds67 ~= nil and type(capturedDone67) == "function", "G11D-ext7: Real dataset prepared for async completion")
			capturedDone67(ds67)
			_G.C_Timer = prevTimer
			check(st.dataset ~= nil and st.isBuilding == false and st.rebuildAfterBuild == false,
				"G11D-ext7: Initial completion applies dataset and clears S.rebuildAfterBuild")
			approx(postBuildDelay or 0, 0.50, 0.01, "G11D-ext7: Post-build follow-up timer scheduled at 0.50s")
			check(type(postBuildCb) == "function", "G11D-ext7: Post-build follow-up callback captured")
			EFE.BuildDatasetAsync = origAsync11D
			postBuildCb()
			eq(st.dirty, false, "G11D-ext7: Post-build follow-up refresh finishes cleanly")

			-- 11D-ext8: Explicit EFUI.Invalidate() while dataset is nil restores default emptyFs instead of freezing at Indexing 0%
			EFE.Invalidate()
			EFUI.Invalidate()
			EFE.BuildDatasetAsync = function() return nil, false end
			EFUI.Refresh(app.buildEquipFlipperContext({ econInfo = makeEconInfo(econ), reason = "manual" }))
			eq(st.isBuilding, true, "G11D-ext8: Explicit cancel setup starts async build")
			eq(ovTbl.emptyFs:GetText(), "Indexing Equipment Flipper... 0%", "G11D-ext8: Empty text shows Indexing 0% before cancel")
			EFUI.Invalidate()
			eq(st.isBuilding, false, "G11D-ext8: Explicit EFUI.Invalidate() stops active build")
			eq(ovTbl.emptyFs:GetText(), ovTbl._defaultEmptyText, "G11D-ext8: Explicit EFUI.Invalidate() restores default empty text")

			-- 11D-ext9: Render error inside H.applyBuiltDataset is caught and surfaced via emptyFs instead of stalling at 100%
			local capturedDone9 = nil
			EFE.BuildDatasetAsync = function(_, onDone, _)
				capturedDone9 = onDone
				return nil, false
			end
			EFUI.Refresh(app.buildEquipFlipperContext({ econInfo = makeEconInfo(econ), reason = "manual" }))
			local origOverview9 = EFE.BuildOverviewGroups
			EFE.BuildOverviewGroups = function() error("render_boom") end
			capturedDone9({ rows = {}, activeVariants = 0, trapCount = 0, readyFlips = 0, tierCounts = {} })
			EFE.BuildOverviewGroups = origOverview9
			eq(st.isBuilding, false, "G11D-ext9: applyDatasetSafe clears S.isBuilding on render error")
			eq(st.dirty, true, "G11D-ext9: applyDatasetSafe keeps S.dirty == true on render error")
			local errTxt9 = tostring(ovTbl.emptyFs:GetText() or "")
			check(errTxt9:find("Equipment Flipper load error:", 1, true) ~= nil and errTxt9:find("render_boom", 1, true) ~= nil,
				"G11D-ext9: Surface applyBuiltDataset error on emptyFs (got " .. errTxt9 .. ")")

			EFE.BuildDatasetAsync = origAsync11D
			EFE.Invalidate()
			EFUI.Invalidate()
			EFUI.Refresh(app.buildEquipFlipperContext({ econInfo = makeEconInfo(econ), reason = "manual" }))
			eq(st.dirty, false, "G11D-ext9: Restored clean dataset before G11D-ext10")

			-- 11D-ext10: Self-recovery busy watchdog + group switch guard during commit + OnHide cancel
			local prevGetProg10 = ArmoryDB.GetAsyncCommitProgress
			local commitPct10 = 48
			ArmoryDB.GetAsyncCommitProgress = function()
				return commitActive, commitPct10, commitPct10, 100, true
			end
			local watchQueue10 = {}
			_G.C_Timer = {
				After = function(delay, fn)
					watchQueue10[#watchQueue10 + 1] = { delay = delay, fn = fn }
				end,
			}
			EFE.Invalidate()
			EFUI.Invalidate()
			commitActive = true
			scanActive = false
			EFUI.SetSubView("overview")
			EFUI.Refresh(app.buildEquipFlipperContext({ econInfo = makeEconInfo(econ), reason = "manual" }))
			eq(ovTbl.emptyFs:GetText(), "Saving scan results... 48%", "G11D-ext10: emptyFs shows live commit percentage")
			eq(EFUI._test.scanBtn:GetText(), "Saving 48%...", "G11D-ext10: scanBtn shows live commit percentage")
			check(#watchQueue10 == 1 and math.abs((watchQueue10[1].delay or 0) - 0.20) < 0.01,
				"G11D-ext10: Busy watchdog scheduled at 0.20s")
			-- Switching overview grouping mid-commit must not stamp empty 0-row table behind emptyFs
			EFUI.SetOverviewGroupBy("categories")
			eq(ovTbl._cachedRows and #ovTbl._cachedRows or 0, 0, "G11D-ext10: SetOverviewGroupBy keeps overview empty while commit busy")
			EFUI.SetOverviewGroupBy("brackets")
			-- Watchdog updates progress while still committing
			commitPct10 = 80
			table.remove(watchQueue10, 1).fn()
			eq(ovTbl.emptyFs:GetText(), "Saving scan results... 80%", "G11D-ext10: Watchdog tick updates commit progress to 80%")
			check(#watchQueue10 == 1, "G11D-ext10: Watchdog reschedules while commit remains active")
			-- Commit finishes without external OnScanStateChanged / RegisterOnChange -> watchdog self-recovers
			commitActive = false
			table.remove(watchQueue10, 1).fn()
			check(st.dataset ~= nil and st.dirty == false and (ovTbl._cachedRows and #ovTbl._cachedRows or 0) > 0,
				"G11D-ext10: Watchdog auto-rebuilds dataset cleanly after commit finishes")
			eq(ovTbl.emptyFs:IsShown(), false, "G11D-ext10: emptyFs hides after watchdog rebuild")
			eq(EFUI._test.scanBtn:GetText(), "Scan Equipment AH", "G11D-ext10: scanBtn returns to Scan Equipment AH after rebuild")
			-- Verify OnHide cancels pending busy-watch timer
			EFE.Invalidate()
			EFUI.Invalidate()
			watchQueue10 = {}
			commitActive = true
			EFUI.Refresh(app.buildEquipFlipperContext({ econInfo = makeEconInfo(econ), reason = "manual" }))
			check(#watchQueue10 == 1, "G11D-ext10: Watchdog armed before OnHide")
			local pendingWatchCb = table.remove(watchQueue10, 1).fn
			view11D:Hide()
			commitActive = false
			pendingWatchCb()
			eq(st.dataset, nil, "G11D-ext10: OnHide cancels queued busy-watch callback")
			view11D:Show()
			_G.C_Timer = prevTimer
			ArmoryDB.GetAsyncCommitProgress = prevGetProg10
			EFUI.Refresh(app.buildEquipFlipperContext({ econInfo = makeEconInfo(econ), reason = "manual" }))
			eq(st.dirty, false, "G11D-ext10: Restored clean dataset before G11E")

			-- 11D-ext11: Invalidate('armory_db') mid-commit keeps watchdog alive & Store keeps personalEquipIndex in memory only
			local watchQueue11 = {}
			local prevGetProg11 = ArmoryDB.GetAsyncCommitProgress
			ArmoryDB.GetAsyncCommitProgress = function()
				return commitActive, 55, 55, 100, true
			end
			_G.C_Timer = {
				After = function(delay, fn)
					watchQueue11[#watchQueue11 + 1] = { delay = delay, fn = fn }
				end,
			}
			EFE.Invalidate()
			EFUI.Invalidate()
			commitActive = true
			scanActive = false
			EFUI.Refresh(app.buildEquipFlipperContext({ econInfo = makeEconInfo(econ), reason = "manual" }))
			eq(#watchQueue11, 1, "G11D-ext11: Watchdog armed during active commit")
			local watchCb11 = table.remove(watchQueue11, 1).fn
			-- Background Invalidate('armory_db') mid-commit MUST NOT cancel watchdog or reset emptyFs
			EFUI.Invalidate("armory_db")
			eq(ovTbl.emptyFs:GetText(), "Saving scan results... 55%", "G11D-ext11: Invalidate('armory_db') preserves saving status while commit is busy")
			commitActive = false
			watchCb11()
			check(st.dataset ~= nil and st.dirty == false and ovTbl.emptyFs:IsShown() == false,
				"G11D-ext11: Existing watchdog survives mid-commit Invalidate('armory_db') and rebuilds cleanly")
			eq(EFUI._test.scanBtn:GetText(), "Scan Equipment AH", "G11D-ext11: scanBtn resets immediately after watchdog rebuild")
			ArmoryDB.GetAsyncCommitProgress = prevGetProg11
			_G.C_Timer = prevTimer

			-- Verify Store keeps personalEquipIndex in memory only (never persisted to MerchantMasterLedgerDB)
			local prevLedger11 = _G.MerchantMasterLedgerDB
			_G.MerchantMasterLedgerDB = {}
			Store.Init()
			local day11 = Store.DayKey(ts)
			Store.Append({ char = charKey, econ = econ, type = "AH_POST", itemID = 10504, qty = 1, unit = 300000, total = -1000, time = ts, extra = { name = "Test Helm" } })
			local seen11 = 0
			Store.IterPersonalEquip(day11, day11, function(_, rows) seen11 = seen11 + (type(rows) == "table" and #rows or 0) end)
			check(seen11 >= 1, "G11D-ext11: Store.IterPersonalEquip returns in-memory rows (" .. tostring(seen11) .. ")")
			eq(_G.MerchantMasterLedgerDB.personalEquipIndex, nil, "G11D-ext11: Store never persists personalEquipIndex into SavedVariables")
			_G.MerchantMasterLedgerDB.personalEquipIndex = { legacy = true }
			Store.PrepareForLogout()
			eq(_G.MerchantMasterLedgerDB.personalEquipIndex, nil, "G11D-ext11: Store.PrepareForLogout clears legacy personalEquipIndex")
			_G.MerchantMasterLedgerDB = prevLedger11
			Store.Init()

			-- 11E. In-place GET_ITEM_INFO_RECEIVED hydration ("db2" -> "live" with 0 BuildDataset calls) + Tier 3 "est" & depositUnknown
			local view = EFUI.GetView()
			check(st.dataset and st.dataset.rowsByKey[k10504]
				and st.dataset.rowsByKey[k10504].vendorSellSource == "db2"
				and st.dataset.rowsByKey[k10504].needsLiveHydration == true
				and st.dataset.rowsByKey[k10504].depositUnknown == false,
				"G11E: Initial 10504 row uses Tier 2 DB2 sellPrice with needsLiveHydration == true before live hydration")
			-- Tooltip hover must trigger requestVendorSellHydration on needsLiveHydration == true rows
			st.requestedItemIDs[10504] = nil
			EFUI._test.showOpportunityTooltip(view, st.dataset.rowsByKey[k10504])
			eq(st.requestedItemIDs[10504], true, "G11E: Tooltip hover requests live hydration for DB2 needsLiveHydration row")

			local patchCalls = 0
			EFE.PatchHydratedVendorSell = function(...)
				patchCalls = patchCalls + 1
				return prevPatch(...)
			end
			local flushFn = nil
			_G.C_Timer = { After = function(_, fn) flushFn = fn end }
			buildCalls = 0
			vendor10504 = 1500
			st.requestedItemIDs[10504] = true
			view:GetScript("OnEvent")(view, "GET_ITEM_INFO_RECEIVED", 10504, true)
			check(type(flushFn) == "function", "G11E: GET_ITEM_INFO_RECEIVED scheduled coalesced flush")
			flushFn()

			eq(patchCalls, 1, "G11E: GET_ITEM_INFO_RECEIVED calls PatchHydratedVendorSell in-place")
			eq(buildCalls, 0, "G11E: In-place hydration performs 0 BuildDataset/BuildDatasetAsync calls")
			local hydratedRow = st.dataset.rowsByKey[k10504]
			eq(hydratedRow.depositUnknown, false, "G11E: Hydrated row depositUnknown == false")
			eq(hydratedRow.vendorSellSource, "live", "G11E: Hydrated row upgraded vendorSellSource 'db2' -> 'live'")
			eq(hydratedRow.needsLiveHydration, false, "G11E: Hydrated row cleared needsLiveHydration == false")
			eq(hydratedRow.vendorSell, 1500, "G11E: Hydrated row vendorSell updated to 1500")
			check(type(hydratedRow.netProfit) == "number", "G11E: Hydrated row netProfit computed")
			eq(st.dataset.depositUnknownCount, 0, "G11E: Dataset depositUnknownCount == 0")

			-- 11E-ext: Tier 4 PatchHydratedVendorSell recalculates testTargetCopper/maxRelists, clears stale isCompCapped (N1) & OnShow auto-patches hidden needsLiveHydration rows
			local t4Row = {
				variantKey = "10504:45:14340",
				itemID = 10504,
				levelBracket = "40_49",
				priceTier = 4,
				buyCopper = 50000,
				durationHours = 8,
				isNeutral = false,
				ahCutRate = 0.05,
				expRelists = 2.0,
				demandBase = 50,
				compCeilingCopper = 150000,
				compCeilingSubName = "Comp Sub",
				compCeilingAsk = 158000,
				isCompCapped = true,
				depositUnknown = true,
				needsLiveHydration = true,
				isDepositTrap = true,
				isLive = true,
				link = ArmoryData.BuildLink(10504, 45, 14340),
			}
			local mockDsT4 = {
				minProfitCopper = 10000,
				bracketP75ByKey = { ["40_49"] = 250000 },
				rows = { t4Row },
			}
			vendor10504 = 25000 -- 50s 8h deposit = 5000c
			local patchedT4 = prevPatch(mockDsT4, { [10504] = true })
			eq(patchedT4, 1, "G11E-T4: PatchHydratedVendorSell patches Tier 4 row")
			eq(t4Row.depositUnknown, false, "G11E-T4: Tier 4 depositUnknown cleared")
			eq(t4Row.vendorSellSource, "live", "G11E-T4: Tier 4 upgraded to live")
			eq(t4Row.needsLiveHydration, false, "G11E-T4: Tier 4 needsLiveHydration cleared")
			check(t4Row.testTargetCopper > 0 and t4Row.depPerRelist == 5000 and type(t4Row.priceTooltipLines) == "table",
				"G11E-T4: Tier 4 recomputes testTargetCopper, depPerRelist, and tooltip lines")
			check(t4Row.testTargetCopper <= t4Row.compCeilingCopper and t4Row.isCompCapped == false,
				"G11E-T4-N1: PatchHydratedVendorSell clears stale isCompCapped when recomputed Tier 4 target <= compCeilingCopper")
			check(t4Row.calDemandScore ~= nil and t4Row.demandScore == t4Row.calDemandScore and t4Row.sellOddsPct ~= nil,
				"R2-P0-2: PatchHydratedVendorSell recomputes calDemandScore, demandScore, and sellOddsPct")
			check(t4Row.demandScore ~= ((t4Row.demandBase or 0) + (t4Row.depositBonus or 0)),
				"R2-P0-2: PatchHydratedVendorSell no longer clobbers demandScore with legacy demandBase+depositBonus")
			local depCheck = EFE.ComputeDepositMetrics(
				25000, t4Row.buyCopper, t4Row.targetEvalPrice, t4Row.durationHours, t4Row.expRelists, t4Row.isNeutral, t4Row.expRelistsSource, t4Row._personalRec
			)
			check(t4Row.dmr8h == depCheck.dmr8h
				and t4Row.isDmrCaution == (depCheck.isDmrCaution == true)
				and t4Row.isDmrSevere == (depCheck.isDmrSevere == true)
				and t4Row.needsShortDuration == (depCheck.needsShortDuration == true),
				"R2-P0-2: PatchHydratedVendorSell copies dmr8h/isDmrCaution/isDmrSevere/needsShortDuration from depRes")

			-- Simulate tab hidden while 10504 hydrates: OnShow auto-patches cached needsLiveHydration ("db2") rows
			_G.C_Timer = prevTimer
			vendor10504 = nil
			EFE.Invalidate()
			EFUI.Invalidate()
			EFUI.Refresh(app.buildEquipFlipperContext({ econInfo = makeEconInfo(econ) }))
			check(st.dataset.rowsByKey[k10504].vendorSellSource == "db2"
				and st.dataset.rowsByKey[k10504].needsLiveHydration == true,
				"G11E-show: Re-seeded DB2 row with needsLiveHydration == true")
			app.setTab("dashboard")
			vendor10504 = 1800
			buildCalls = 0
			local cursorReads = 0
			local prevCursorFn = ArmoryDB.GetRawPriceCursor
			ArmoryDB.GetRawPriceCursor = function(...)
				cursorReads = cursorReads + 1
				return prevCursorFn(...)
			end
			app.setTab("equip_flipper")
			ArmoryDB.GetRawPriceCursor = prevCursorFn
			eq(st.dataset.rowsByKey[k10504].depositUnknown, false, "G11E-show: OnShow auto-patched row keeps depositUnknown == false")
			eq(st.dataset.rowsByKey[k10504].vendorSellSource, "live", "G11E-show: OnShow upgraded DB2 row to 'live'")
			eq(st.dataset.rowsByKey[k10504].needsLiveHydration, false, "G11E-show: OnShow cleared needsLiveHydration == false")
			eq(st.dataset.rowsByKey[k10504].vendorSell, 1800, "G11E-show: OnShow hydrated vendorSell == 1800")
			eq(cursorReads, 0, "G11E-show: OnShow hidden-hydration patch needed 0 Pass 1-5 cursor rebuilds")

			-- 11E-tier3: Forever custom BoE 273884 (absent from DB2 ItemSparse -> sellPrice==nil) resolves Tier 3 "est",
			-- and when SELL_PRICE_MEDIANS is absent for an item, depositUnknown == true!
			local r273884Rec = ArmoryData.GetItem(273884)
			check(r273884Rec ~= nil and r273884Rec.sellPrice == nil, "G11E-tier3: 273884 has rec.sellPrice == nil in ArmoryData")
			local prevGetV = ns.GetLinkVerifiedVendorSell
			ns.GetLinkVerifiedVendorSell = function() return nil, false, false end
			SniperEngine.GetLinkVerifiedVendorSell = ns.GetLinkVerifiedVendorSell
			ArmoryDB.BeginScanSession(econ)
			ArmoryDB.IngestBrowseBatch({
				{ itemID = 273884, itemKey = { itemID = 273884, itemLevel = 60, itemSuffix = 0 }, minPrice = 100000, totalQuantity = 2 },
			}, econ)
			ArmoryDB.FinishBrowseScan(econ, false)
			EFE.Invalidate()
			local dsEst = prevBuild({ econKey = econ, forceRebuild = true })
			local k273884 = ArmoryDB.MakeKey(273884, 60, 0)
			local rowEst = dsEst.rowsByKey[k273884]
			check(rowEst ~= nil, "G11E-tier3: 273884 built in dataset")
			eq(rowEst.vendorSellSource, "est", "G11E-tier3: 273884 resolves Tier 3 'est' from SELL_PRICE_MEDIANS")
			check((rowEst.vendorSell or 0) > 0 and rowEst.depositUnknown == false and rowEst.needsLiveHydration == true,
				"G11E-tier3: 273884 Tier 3 est has positive vendorSell, depositUnknown=false, needsLiveHydration=true")
			-- Without SELL_PRICE_MEDIANS (or BoECatalog est sellPrice), 273884 degrades cleanly to depositUnknown == true
			local savedMedians = ArmoryData.SELL_PRICE_MEDIANS
			local boe273884 = ns.BoECatalog and ns.BoECatalog.GetItem(273884)
			local savedBoeSell = boe273884 and boe273884.sellPrice or nil
			ArmoryData.SELL_PRICE_MEDIANS = nil
			if boe273884 then boe273884.sellPrice = nil end
			EFE.Invalidate()
			local dsUnk = prevBuild({ econKey = econ, forceRebuild = true })
			ArmoryData.SELL_PRICE_MEDIANS = savedMedians
			if boe273884 then boe273884.sellPrice = savedBoeSell end
			local rowUnk = dsUnk.rowsByKey[k273884]
			check(rowUnk ~= nil and rowUnk.depositUnknown == true and rowUnk.isDepositTrap == true and rowUnk.needsLiveHydration == true,
				"G11E-tier3: Missing DB2 sellPrice + missing median yields depositUnknown=true & isDepositTrap=true")
			ns.GetLinkVerifiedVendorSell = prevGetV
			SniperEngine.GetLinkVerifiedVendorSell = prevGetV

			-- 11F. syncScanControls dirty-guard skips redundant pill/button updates on identical scan ticks & resets on applyTheme
			local scanPill = EFUI._test.scanAgePill
			local scanBtn = EFUI._test.scanBtn
			local origSetVariant = scanPill.SetVariant
			local origSetText = scanBtn.SetText
			local pillCalls, btnTextCalls = 0, 0
			scanPill.SetVariant = function(self, ...)
				pillCalls = pillCalls + 1
				return origSetVariant(self, ...)
			end
			scanBtn.SetText = function(self, ...)
				btnTextCalls = btnTextCalls + 1
				return origSetText(self, ...)
			end

			scanActive = true
			scanPct = 42
			EFUI.OnScanStateChanged({ active = true, progressPct = 42 })
			local p1, b1 = pillCalls, btnTextCalls
			check(b1 >= 1, "G11F: First scan state tick updated scan button text")
			EFUI.OnScanStateChanged({ active = true, progressPct = 42 })
			EFUI.OnScanStateChanged({ active = true, progressPct = 42 })
			eq(pillCalls, p1, "G11F: Identical scan ticks skipped scanAgePill:SetVariant (dirty guard)")
			eq(btnTextCalls, b1, "G11F: Identical scan ticks skipped scanBtn:SetText (dirty guard)")

			EFUI._test.applyTheme()
			local pAfterTheme = pillCalls
			local bAfterTheme = btnTextCalls
			EFUI.OnScanStateChanged({ active = true, progressPct = 42 })
			eq(pillCalls, pAfterTheme, "G11F: applyTheme itself repainted once; repeat tick skips again cleanly")
			eq(btnTextCalls, bAfterTheme, "G11F: post-applyTheme identical tick keeps cache warm cleanly")
			EFUI.OnScanStateChanged({ active = true, progressPct = 43 })
			check(btnTextCalls > bAfterTheme, "G11F: Changed scan progress triggers scanBtn update")

			scanPill.SetVariant = origSetVariant
			scanBtn.SetText = origSetText
		end)

		_G.C_Timer = prevTimer
		if ns.MarketScan then ns.MarketScan.GetState = prevGetState end
		ArmoryDB.IsAsyncCommitActive = prevIsAsync
		EFE.BuildDataset = prevBuild
		EFE.BuildDatasetAsync = prevBuildAsync
		EFE.PatchHydratedVendorSell = prevPatch
		if not ok11UI then error(err11UI, 0) end
	end)
end

---------------------------------------------------------------------------------------------------
-- GROUP 12: Spec B F2 (Cache Accessors), F3 (Neutral 3-Mode) & F4 (Store.ahLedgerVersion)
---------------------------------------------------------------------------------------------------
do
	withSyntheticEnv(function()
		local econ = "EF-G12-Horde"
		local charKey = "EF-G12-Horde-Forever-Bank"
		local ts = 1796083200
		local dayNum = math.floor(ts / 86400)
		local prevIsNeutralAH = SniperEngine.IsNeutralAH
		local ok12, err12 = pcall(function()
			_G.time = function() return ts end
			_G.MerchantMasterDB = { economy = "auto", chars = { [charKey] = { name = "Bank", economy = econ } } }
			_G.MerchantMasterLedgerDB = {}
			ns.DetectActiveEconomy = function() return econ end
			ns.CurrentEconomyInfo = function() return makeEconInfo(econ) end
			ns.GetLinkVerifiedVendorSell = function() return 2000, true, false end
			SniperEngine.GetLinkVerifiedVendorSell = ns.GetLinkVerifiedVendorSell
			ns.GetMultiSourceDemand = function() return { effectiveDailySold = 2.0 } end
			ns.GetItemMarketPrice = function() return 100000, "Mock", 2 end
			ns.ComputeSmartCraftCost = function() return nil end
			SniperEngine.IsNeutralAH = function() return false end

			ArmoryDB.Init(_G.MerchantMasterDB)
			Store.Init()
			EFE.Invalidate()

			-- F2: Cold cache returns nil without triggering synchronous build
			local glLink = "|cff1eff00|Hitem:10504::::::14340:45|h[Green Lens of Shadow Wrath]|h|r"
			eq(EFE.GetCachedVariantRow(econ, glLink, 45), nil, "G12-F2: Cold GetCachedVariantRow returns nil")
			eq(EFE.GetCachedPersonalRecord(econ, 10504, 14340), nil, "G12-F2: Cold GetCachedPersonalRecord returns nil")

			-- Seed two scaled ilvl variants for 10504:14340 (base DB2 ilvl=49, so 45 and 52 are both non-base scaled keys)
			Store.Append({
				char = charKey, econ = econ, type = "AH_SELL",
				itemID = 10504, qty = 1, unit = 280000, total = 266000,
				time = ts - 3600, extra = { name = "Green Lens of Shadow Wrath", gross = 280000, fee = 14000 },
			})
			ArmoryDB.BeginScanSession(econ)
			ArmoryDB.IngestBrowseBatch({
				{ itemID = 10504, itemKey = { itemID = 10504, itemLevel = 52, itemSuffix = 14340 }, minPrice = 120000, totalQuantity = 2 },
				{ itemID = 10504, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 14340 }, minPrice = 80000,  totalQuantity = 2 },
			}, econ)
			ArmoryDB.FinishBrowseScan(econ, false)

			local ds = EFE.BuildDataset({ econKey = econ, forceRebuild = true })
			check(ds and ds.rowsByIdSuffix and ds.rowsByIdSuffix["10504:14340"] ~= nil,
				"G12-F2: dataset.rowsByIdSuffix populated for scaled 10504:14340")
			eq(ds.rowsByIdSuffix["10504:14340"].buyCopper, 80000,
				"G12-F2: rowsByIdSuffix prefers lowest buyCopper across ilvl scalings (80k over 120k)")

			local exact52 = EFE.GetCachedVariantRow(econ, glLink, 52)
			check(exact52 ~= nil and exact52.buyCopper == 120000,
				"G12-F2: GetCachedVariantRow exact scaled ilvl=52 returns 120k row")
			local scaledFallback = EFE.GetCachedVariantRow(econ, glLink, 0)
			check(scaledFallback ~= nil and scaledFallback.buyCopper == 80000,
				"G12-F2: GetCachedVariantRow ilvl=0 falls back to rowsByIdSuffix['10504:14340'] (80k)")
			eq(EFE.GetCachedVariantRow("Other-Econ", glLink, 45), nil,
				"G12-F2: GetCachedVariantRow returns nil on economy mismatch")

			-- Partial scan guard
			ds.isPartialScan = true
			eq(EFE.GetCachedVariantRow(econ, glLink, 45), nil,
				"G12-F2: GetCachedVariantRow returns nil when ds.isPartialScan == true")
			ds.isPartialScan = false

			local pRecWarm = EFE.GetCachedPersonalRecord(econ, 10504, 14340)
			check(pRecWarm ~= nil and pRecWarm.soldCount == 1 and pRecWarm.medianGross == 280000,
				"G12-F2: GetCachedPersonalRecord reads warm personal cache cleanly")

			-- F4: AH_BUY bumps Store.ahLedgerVersion WITHOUT touching Store.ahSalesVersion, invalidating EFE caches
			local salesVer0 = Store.ahSalesVersion
			local ledgerVer0 = Store.ahLedgerVersion
			Store.Append({
				char = charKey, econ = econ, type = "AH_BUY",
				itemID = 10504, qty = 1, unit = 75000, total = -75000,
				time = ts - 1800, extra = { name = "Green Lens of Shadow Wrath", variant = "Green Lens of Shadow Wrath" },
			})
			eq(Store.ahSalesVersion, salesVer0, "G12-F4: AH_BUY leaves Store.ahSalesVersion UNCHANGED")
			check((Store.ahLedgerVersion or 0) > (ledgerVer0 or 0),
				"G12-F4: AH_BUY advances Store.ahLedgerVersion")
			local dsAfterBuy = EFE.BuildDataset({ econKey = econ })
			check(dsAfterBuy ~= ds and dsAfterBuy.ledgerVersion == Store.ahLedgerVersion,
				"G12-F4: BuildDataset cacheKey invalidated by Store.ahLedgerVersion bump")

			-- F3: Neutrality across all 3 modes: "Normal-Blackwater", "Normal-Horde:neutral", and "auto" live Neutral AH
			check(type(ns.IsNeutralEconKey) == "function", "G12-F3: ns.IsNeutralEconKey exported")
			eq(ns.IsNeutralEconKey("Normal-Blackwater"), true, "G12-F3: Normal-Blackwater is neutral")
			eq(ns.IsNeutralEconKey("Normal-Horde:neutral"), true, "G12-F3: Normal-Horde:neutral is neutral")
			eq(ns.IsNeutralEconKey("Normal-Horde"), false, "G12-F3: Normal-Horde is faction")

			for _, nEcon in ipairs({ "Normal-Blackwater", "Normal-Horde:neutral" }) do
				SniperEngine.IsNeutralAH = function() return false end
				_G.MerchantMasterDB.economy = nEcon
				EFE.Invalidate()
				local dsN = EFE.BuildDataset({ econKey = nEcon, forceRebuild = true })
				eq(dsN.isNeutral, true, "G12-F3: Explicit " .. nEcon .. " sets ds.isNeutral == true")
				approx(dsN.ahCutRate, 0.15, 0.0001, "G12-F3: Explicit " .. nEcon .. " sets ahCutRate == 0.15")
			end

			-- Mode 3: db.economy == "auto" + live Neutral AH at Booty Bay with faction econKey "Normal-Horde"
			_G.MerchantMasterDB.economy = "auto"
			SniperEngine.IsNeutralAH = function() return true end
			EFE.Invalidate()
			local dsAutoLive = EFE.BuildDataset({ econKey = "Normal-Horde", forceRebuild = true })
			eq(dsAutoLive.isNeutral, true, "G12-F3: db.economy='auto' + live IsNeutralAH()=true sets ds.isNeutral == true even on 'Normal-Horde'")
			approx(dsAutoLive.ahCutRate, 0.15, 0.0001, "G12-F3: auto live Neutral AH sets ahCutRate == 0.15")

			-- Explicit faction override ignores live Neutral AH
			_G.MerchantMasterDB.economy = "Normal-Horde"
			EFE.Invalidate()
			local dsExplicitFaction = EFE.BuildDataset({ econKey = "Normal-Horde", forceRebuild = true })
			eq(dsExplicitFaction.isNeutral, false, "G12-F3: Explicit db.economy='Normal-Horde' stays faction even if IsNeutralAH()==true")
			approx(dsExplicitFaction.ahCutRate, 0.05, 0.0001, "G12-F3: Explicit faction keeps ahCutRate == 0.05")
		end)
		SniperEngine.IsNeutralAH = prevIsNeutralAH
		if not ok12 then error(err12, 0) end
	end)
end

---------------------------------------------------------------------------------------------------
-- GROUP 13: Spec B F12 (Prefix-Optimal Sweep & Wall Clamp) & F17 (sessionLadders & Max Stock)
---------------------------------------------------------------------------------------------------
do
	withSyntheticEnv(function()
		local econ = "EF-G13-Sweep"
		local charKey = "EF-G13-Sweep-Forever-Gob"
		local ts = 1796083200
		local dayNum = math.floor(ts / 86400)
		local prevCAH = _G.C_AuctionHouse
		local prevCF = _G.CreateFrame
		local prevLadderFn = ArmoryDB.GetVariantLiveLadder

		local ok13, err13 = pcall(function()
			_G.time = function() return ts end
			_G.MerchantMasterDB = { chars = { [charKey] = { name = "Gob", economy = econ } } }
			_G.MerchantMasterLedgerDB = {}
			ns.DetectActiveEconomy = function() return econ end
			ns.CurrentEconomyInfo = function() return makeEconInfo(econ) end
			ns.GetMultiSourceDemand = function() return { effectiveDailySold = 2.0 } end
			ns.GetItemMarketPrice = function() return 100000, "Mock", 3 end
			ns.ComputeSmartCraftCost = function() return nil end
			-- vendorSell = 5000c -> 8h Faction deposit = 1000c (10s)
			ns.GetLinkVerifiedVendorSell = function(itemID)
				if itemID == 18407 then return 50000, true, false end -- 8h Faction dep = 10000c (1g)
				return 5000, true, false
			end
			SniperEngine.GetLinkVerifiedVendorSell = ns.GetLinkVerifiedVendorSell

			ArmoryDB.Init(_G.MerchantMasterDB)
			Store.Init()

			-- F17: Test ArmoryDB sessionLadders partitioning, HasFullItemSearchResults, owner exclusion & +-2% staleness
			local freshNS = { ArmoryData = ArmoryData, DetectActiveEconomy = function() return econ end }
			assert(loadfile(host.addonDir .. "ArmoryDB.lua"))("MerchantMaster", freshNS)
			local adb = freshNS.ArmoryDB
			local ldb = {}
			adb.Init(ldb)
			local lFrame = nil
			_G.CreateFrame = function(ft, n, p, tpl)
				local f = prevCF(ft, n, p, tpl)
				lFrame = f
				return f
			end
			adb.InstallPassiveReplicateListener()
			_G.CreateFrame = prevCF

			local isFullFlag = true
			local searchRows = {
				{ itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 14340 }, buyoutAmount = 50000, quantity = 1, containsOwnerItem = false },
				{ itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 14340 }, buyoutAmount = 40000, quantity = 1, containsOwnerItem = true }, -- owner excluded!
				{ itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 14340 }, buyoutAmount = 55000, quantity = 1, containsAccountItem = false },
				{ itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 14340 }, buyoutAmount = 250000, quantity = 1, containsOwnerItem = false },
				{ itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 14341 }, buyoutAmount = 90000, quantity = 1, containsOwnerItem = false },
			}
			_G.C_AuctionHouse = {
				HasFullItemSearchResults = function() return isFullFlag end,
				GetNumItemSearchResults = function() return #searchRows end,
				GetItemSearchResultInfo = function(_, i) return searchRows[i] end,
			}
			lFrame._scripts.OnEvent(lFrame, "AUCTION_HOUSE_SHOW")
			-- Base-ID query with multi-suffix results MUST partition per variant and NEVER create bogus suf=0 ladder
			lFrame._scripts.OnEvent(lFrame, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 10504, itemLevel = 0, itemSuffix = 0 })

			local kShad = adb.MakeKey(10504, 45, 14340)
			local kOther = adb.MakeKey(10504, 45, 14341)
			eq(adb.GetVariantLiveLadder("10504", econ), nil, "G13-F17: Base-ID multi-suffix item search creates NO bogus suf=0 ladder")
			local ladShad = adb.GetVariantLiveLadder(kShad, econ, 50000, 4)
			check(ladShad ~= nil and #ladShad.prices == 3 and ladShad.totalCount == 4
				and ladShad.prices[1] == 50000 and ladShad.prices[2] == 55000 and ladShad.prices[3] == 250000
				and ladShad.isComplete == true,
				"G13-F17: sessionLadders partitioned per variant, excluded containsOwnerItem, sorted ascending [5g, 5.5g, 25g]")
			local ladOther = adb.GetVariantLiveLadder(kOther, econ, 90000, 1)
			check(ladOther ~= nil and #ladOther.prices == 1 and ladOther.prices[1] == 90000,
				"G13-F17: Second suffix variant partitioned cleanly into its own sessionLadder")

			-- Two-sided +-2% staleness check: new 10,000c snipe invalidates 50,000c cached ladder!
			eq(adb.GetVariantLiveLadder(kShad, econ, 10000, 3), nil,
				"G13-F17: Two-sided +-2% staleness invalidates cached 5g ladder when Browse sees 1g snipe")
			-- Browse IngestBrowseBatch invalidates ladder on minPrice/qty change
			adb.BeginScanSession(econ)
			adb.IngestBrowseBatch({
				{ itemID = 10504, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 14340 }, minPrice = 48000, totalQuantity = 4 },
			}, econ)
			adb.FinishBrowseScan(econ, false)
			eq(adb.GetVariantLiveLadder(kShad, econ), nil,
				"G13-F17: IngestBrowseBatch invalidates sessionLadder when minPrice/qty changes")

			-- Partial item search (HasFullItemSearchResults == false) must NOT write sessionLadder
			isFullFlag = false
			lFrame._scripts.OnEvent(lFrame, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 10504, itemLevel = 45, itemSuffix = 14340 })
			eq(adb.GetVariantLiveLadder(kShad, econ), nil,
				"G13-F17: HasFullItemSearchResults()==false gates sessionLadder writes")
			lFrame._scripts.OnEvent(lFrame, "AUCTION_HOUSE_CLOSED")

			-- F12 Worked Example 1: [5g, 5.5g, 25g] prefix-optimal Sweep with +0.25*(m-1) queue burn
			-- baseTarget = 25g (250,000c), cut = 0.05, dep = 10s (1,000c), expFailed = 2.0 (personal: 1 sold, 2 exp -> relists=3.0 -> expFailed=2.0)
			-- m=1 skipped (-7s 95c < 1g) WITHOUT breaking; m=2 wins: bestQty=2, bestBuy=105000, bestSell=490000, bestNet=356250!
			Store.Append({
				char = charKey, econ = econ, type = "AH_SELL",
				itemID = 10504, qty = 1, unit = 250000, total = 237500,
				time = ts - 7200, extra = { name = "Green Lens of Shadow Wrath", gross = 250000, fee = 12500 },
			})
			for ei = 1, 2 do
				Store.Append({
					char = charKey, econ = econ, type = "AH_EXPIRE",
					itemID = 10504, qty = 1, unit = 0, total = 0,
					time = ts - (10000 + ei * 600), extra = { name = "Green Lens of Shadow Wrath", depLost = 1000 },
				})
			end
			-- Marginal-loss rejection item (18407): baseTarget = 10g (100,000c), dep = 1g (10,000c), expFailed = 2.0, ladder = { 4g, 8.4g }
			Store.Append({
				char = charKey, econ = econ, type = "AH_SELL",
				itemID = 18407, qty = 1, unit = 100000, total = 95000,
				time = ts - 7200, extra = { name = "Felcloth Gloves", gross = 100000, fee = 5000 },
			})
			for ei = 1, 2 do
				Store.Append({
					char = charKey, econ = econ, type = "AH_EXPIRE",
					itemID = 18407, qty = 1, unit = 0, total = 0,
					time = ts - (10000 + ei * 600), extra = { name = "Felcloth Gloves", depLost = 10000 },
				})
			end

			ArmoryDB.BeginScanSession(econ)
			ArmoryDB.IngestBrowseBatch({
				{ itemID = 10504, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 14340 }, minPrice = 50000, totalQuantity = 3 },
				{ itemID = 18407, itemKey = { itemID = 18407, itemLevel = 0,  itemSuffix = 0 },     minPrice = 40000, totalQuantity = 2 },
				-- Browse-only deep snipe (<= 0.35x target) with liveCount=8 > maxStock=5 (MUST be exempt!)
				{ itemID = 12998, itemKey = { itemID = 12998, itemLevel = 0,  itemSuffix = 0 },     minPrice = 30000, totalQuantity = 8 },
				-- Browse-only normal ask (0.50x target) with liveCount=8 > maxStock=5 (MUST be oversupplied!)
				{ itemID = 7553,  itemKey = { itemID = 7553,  itemLevel = 0,  itemSuffix = 0 },     minPrice = 90000, totalQuantity = 8 },
			}, econ)
			ArmoryDB.FinishBrowseScan(econ, false)

			local kLens = ArmoryDB.MakeKey(10504, 45, 14340)
			-- 12998: 3-day hist 200k -> T2 target 180k; buy=30k <= 0.35*180k (63k) -> deep snipe exempt!
			_G.MerchantMasterDB.armoryVariantHist[econ]["12998"] =
				string.format("v1:%d,200000,0,0,8,2;%d,200000,0,0,8,2;%d,200000,0,0,8,2", dayNum - 2, dayNum - 1, dayNum)
			-- 7553: 3-day hist 200k -> T2 target 170k (0.85x); buy=90k > 0.35*170k (59.5k) -> oversupplied at maxStock=5!
			_G.MerchantMasterDB.armoryVariantHist[econ]["7553"] =
				string.format("v1:%d,200000,0,0,8,2;%d,200000,0,0,8,2;%d,200000,0,0,8,2", dayNum - 2, dayNum - 1, dayNum)
			ArmoryDB.Init(_G.MerchantMasterDB)

			ArmoryDB.GetVariantLiveLadder = function(vKey, ek)
				if ek == econ and vKey == kLens then
					return {
						prices = { 50000, 55000, 250000 },
						minC = 50000, totalCount = 3, isComplete = true, capped = false, maxScannedPrice = 250000, fetchedAt = ts,
					}
				elseif ek == econ and vKey == "18407" then
					return {
						prices = { 40000, 84000 },
						minC = 40000, totalCount = 2, isComplete = true, capped = false, maxScannedPrice = 84000, fetchedAt = ts,
					}
				end
				return nil
			end

			EFE.Invalidate()
			local ds = EFE.BuildDataset({ econKey = econ, durationHours = 8, minProfitCopper = 10000, minRoiPct = 25, maxStock = 5, forceRebuild = true })
			local rSweep = ds.rowsByKey[kLens]
			check(rSweep ~= nil, "G13-F12: Sweep row built")
			eq(rSweep.sweepExact, true, "G13-F12: Verified ladder sets sweepExact == true")
			eq(rSweep.sweepQty, 2, "G13-F12: [5g, 5.5g, 25g] skips losing m=1 without breaking and selects m=2")
			eq(rSweep.totalBuyCopper, 105000, "G13-F12: totalBuyCopper == 10g 50s (105000c)")
			eq(rSweep.totalSellCopper, 2 * rSweep.sweepTargetUnit, "G13-F12: totalSellCopper == 2 * sweepTargetUnit under M5_dual_gate")
			check((rSweep.sweepNetProfit or 0) > 0, "G13-F12: sweepNetProfit positive under M5_dual_gate (" .. tostring(rSweep.sweepNetProfit) .. ")")
			eq(rSweep.maxBuyableRung, 55000, "G13-F12: maxBuyableRung == 55000 (ladder[2])")

			-- Marginal-loss rejection on 18407 ({4g, 8.4g})
			local rMarg = ds.rowsByKey["18407"]
			check(rMarg ~= nil, "G13-F12: Marginal-loss test row built")
			eq(rMarg.sweepExact, true, "G13-F12: Marginal-loss row has verified ladder")
			check(rMarg.sweepQty <= 1, "G13-F12: Negative-EV 2nd rung (8g 40s) rejected -> sweepQty <= 1")

			-- Browse-only deep snipe vs oversupplied normal ask (F17 + P1 unified Browse wall cap & maxStock closure)
			local rSnipe = ds.rowsByKey["12998"]
			local rFlood = ds.rowsByKey["7553"]
			eq(rSnipe.sweepExact, false, "G13-F17: Browse-only row keeps sweepExact == false")
			eq(rSnipe.isLowballVerify, true, "G13-F17/P1: Browse-only 30k vs 200k hist flags isLowballVerify == true")
			eq(rSnipe.safeExitCap, math.floor(30000 * 1.25), "G13-F17/P1: Browse-only qty=8 applies unified 1.25x Browse wall cap")
			eq(rSnipe.sweepQty, 0, "G13-F17/P1: Browse wall-capped 37.5k exit (< minProfit 10k) yields sweepQty == 0")
			eq(rSnipe.isOversupplied, true, "G13-F17/P1: Unverified Browse-only qty=8 > maxStock=5 is NO LONGER exempt via <=0.35x loophole")
			eq(rFlood.isOversupplied, true, "G13-F17: Browse normal ask (0.50x Target, qty=8 > 5) flagged isOversupplied == true")

			-- Competitive count on verified ladder with 6 overpriced 99g walls (> 1.10x Target): only 2 competitive!
			ArmoryDB.GetVariantLiveLadder = function(vKey, ek)
				if ek == econ and vKey == "7553" then
					return {
						prices = { 90000, 100000, 990000, 990000, 990000, 990000, 990000, 990000 },
						minC = 90000, totalCount = 8, isComplete = true, capped = false, maxScannedPrice = 990000, fetchedAt = ts,
					}
				end
				return nil
			end
			EFE.Invalidate()
			local dsComp = EFE.BuildDataset({ econKey = econ, durationHours = 8, maxStock = 5, forceRebuild = true })
			local rFloodVer = dsComp.rowsByKey["7553"]
			check(rFloodVer.competitiveCount >= 1 and rFloodVer.competitiveCount <= 2,
				"G13-F17: Verified ladder ignores 6 99g walls (competitiveCount=" .. tostring(rFloodVer.competitiveCount) .. ")")
			eq(rFloodVer.isOversupplied, false, "G13-F17: competitiveCount <= maxStock=5 clears isOversupplied")

			-- F12: T3 Browse wall cap (liveCount >= 3 and buyCopper >= baseAnchor * 1.15 -> avgSell <= floor(buyCopper * 1.25))
			local pSeed = {}
			for i = 1, 5 do
				pSeed[i] = { canonicalSuffixName = "of Shadow Wrath", levelBracket = "40_49", category = "cloth", baseAnchorCopper = 100000, priceTier = 2, avgSellCopper = 350000 }
			end
			local pTbl = EFE.ComputeSuffixPeerMultipliers(pSeed)
			local t3Browse = EFE.ResolveAverageSellPrice({
				itemID = 10504, suffixID = 14340, canonicalSuffixName = "of Shadow Wrath",
				levelBracket = "40_49", category = "cloth", baseAnchorCopper = 100000,
				buyCopper = 120000, liveMinC = 120000, liveSecondC = 0, liveCount = 3, hasDepth = false,
				depPerRelist = 1000, ahCutRate = 0.05,
			}, pTbl, nil, nil, 10000)
			eq(t3Browse.priceTier, 3, "G13-F12: T3 Browse wall cap stays Tier 3")
			eq(t3Browse.avgSellCopper, math.floor(120000 * 1.25), "G13-F12: T3 Browse-only 3+ listings caps avgSell at 1.25x buyCopper")
		end)
		_G.C_AuctionHouse = prevCAH
		_G.CreateFrame = prevCF
		ArmoryDB.GetVariantLiveLadder = prevLadderFn
		if not ok13 then error(err13, 0) end
	end)
end

---------------------------------------------------------------------------------------------------
-- GROUP 14: Spec B F13 (2-Sibling Symmetry, 4-Sibling P25, Cold-Start Order, Off-Stat) & F14 (pass0/pass2b Slicing)
---------------------------------------------------------------------------------------------------
do
	-- F13: Cold-start clamp order (2.5x cold vs 3.5x warm) & off-stat T3 -> T4 fallthrough
	local coldPeers = {}
	for i = 1, 5 do
		coldPeers[i] = {
			canonicalSuffixName = "of Arcane Wrath", levelBracket = "40_49", category = "cloth",
			baseAnchorCopper = 10000, priceTier = 4, liveCount = 2, liveMinC = 60000, liveMedC = 60000, hasDepth = true,
		}
	end
	local ptCold = EFE.ComputeSuffixPeerMultipliers(coldPeers)
	eq(ptCold.cohort1["of Arcane Wrath|40_49|cloth"].isColdStart, true, "G14-F13: t12Count=0 < 5 marked cold-start")
	approx(ptCold.cohort1["of Arcane Wrath|40_49|cloth"].mult, 2.5, 0.001, "G14-F13: Cold-start mult clamped at 2.5x (not 3.5x)")

	-- Off-stat Tier 3 -> Tier 4 fallthrough (matchedClasses <= 1 and statPts < 15)
	local offStatT4 = EFE.ResolveAverageSellPrice({
		itemID = 10504, suffixID = 14340, canonicalSuffixName = "of Arcane Wrath",
		levelBracket = "40_49", category = "cloth", baseAnchorCopper = 100000,
		buyCopper = 50000, depPerRelist = 1000, ahCutRate = 0.05,
		_staticDemand = { matchedClasses = 1, statPts = 8 },
	}, ptCold, nil, { ["40_49"] = 200000 }, 10000)
	eq(offStatT4.priceTier, 4, "G14-F13: Off-stat variant (matchedClasses<=1 and statPts<15) skips T3 to T4")

	-- Plate of Agility never borrows Leather/Mail Cohort 2
	local agiPeers = {}
	for i = 1, 5 do
		agiPeers[i] = {
			canonicalSuffixName = "of Agility", levelBracket = "50_59", category = (i <= 3 and "leather" or "mail"),
			baseAnchorCopper = 100000, priceTier = 2, avgSellCopper = 300000,
		}
	end
	local ptAgi = EFE.ComputeSuffixPeerMultipliers(agiPeers)
	local plateAgi = EFE.ResolveAverageSellPrice({
		itemID = 10389, suffixID = 14330, canonicalSuffixName = "of Agility",
		levelBracket = "50_59", category = "plate", baseAnchorCopper = 100000,
		buyCopper = 80000, depPerRelist = 1000, ahCutRate = 0.05,
	}, ptAgi, nil, { ["50_59"] = 250000 }, 10000)
	eq(plateAgi.priceTier, 4, "G14-F13: Plate of Agility NEVER borrows Cohort 2 agi_armor from leather/mail")

	-- F13: 2-sibling symmetry & 4-sibling P25 snipe immunity + F14: pass0_ledger + pass2b slicing <= 6ms, evalDepth == 0
	withSyntheticEnv(function()
		local econ = "EF-G14-Slice"
		local charKey = "EF-G14-Slice-Forever-Wiz"
		local ts = 1796083200
		local prevTimer = _G.C_Timer
		local prevProf = _G.debugprofilestop
		local prevBegin = ns.BeginEval
		local prevEnd = ns.EndEval
		local ok14, err14 = pcall(function()
			_G.time = function() return ts end
			_G.MerchantMasterDB = { chars = { [charKey] = { name = "Wiz", economy = econ } } }
			_G.MerchantMasterLedgerDB = {}
			ns.DetectActiveEconomy = function() return econ end
			ns.CurrentEconomyInfo = function() return makeEconInfo(econ) end
			ns.GetLinkVerifiedVendorSell = function() return 1000, true, false end
			SniperEngine.GetLinkVerifiedVendorSell = ns.GetLinkVerifiedVendorSell
			ns.GetMultiSourceDemand = function() return { effectiveDailySold = 1.5 } end
			ns.GetItemMarketPrice = function() return 15000, "Mock", 4 end
			ns.ComputeSmartCraftCost = function() return nil end
			ArmoryDB.Init(_G.MerchantMasterDB)
			Store.Init()

			-- 2-sibling symmetry on 10504: {30k, 250k} -> BOTH anchor at 30k
			-- 4-sibling P25 immunity on 14136: {15k snipe, 80k, 90k, 120k} (snapRec == nil) -> idx=2 -> ALL anchor at 80k!
			ArmoryDB.BeginScanSession(econ)
			ArmoryDB.IngestBrowseBatch({
				{ itemID = 10504, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 14340 }, minPrice = 250000, totalQuantity = 2 },
				{ itemID = 10504, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 14341 }, minPrice = 30000,  totalQuantity = 2 },
				{ itemID = 14136, itemKey = { itemID = 14136, itemLevel = 57, itemSuffix = 14340 }, minPrice = 15000,  totalQuantity = 1 },
				{ itemID = 14136, itemKey = { itemID = 14136, itemLevel = 57, itemSuffix = 14341 }, minPrice = 80000,  totalQuantity = 1 },
				{ itemID = 14136, itemKey = { itemID = 14136, itemLevel = 57, itemSuffix = 14342 }, minPrice = 90000,  totalQuantity = 1 },
				{ itemID = 14136, itemKey = { itemID = 14136, itemLevel = 57, itemSuffix = 14331 }, minPrice = 120000, totalQuantity = 1 },
			}, econ)
			ArmoryDB.FinishBrowseScan(econ, false)

			EFE.Invalidate()
			local dsSym = EFE.BuildDataset({ econKey = econ, forceRebuild = true })
			eq(dsSym.rowsByKey[ArmoryDB.MakeKey(10504, 45, 14340)].baseAnchorCopper, 30000,
				"G14-F13: 2-sibling symmetry gives expensive sibling 30000 anchor")
			eq(dsSym.rowsByKey[ArmoryDB.MakeKey(10504, 45, 14341)].baseAnchorCopper, 30000,
				"G14-F13: 2-sibling symmetry gives cheap sibling identical 30000 anchor (no leave-one-out inversion)")
			for _, suf in ipairs({ 14340, 14341, 14342, 14331 }) do
				eq(dsSym.rowsByKey[ArmoryDB.MakeKey(14136, 57, suf)].baseAnchorCopper, 80000,
					"G14-F13: 4-sibling P25 idx=2 anchors all siblings at 80000 (immune to 15k snipe when snapRec==nil)")
			end

			-- F14: Seed 30 distinct dirty ledger days so pass0_ledger yields within <= 6.0ms budget with evalDepth == 0
			for d = 1, 30 do
				Store.Append({
					char = charKey, econ = econ, type = "AH_SELL",
					itemID = 10504, qty = 1, unit = 250000, total = 237500,
					time = ts - d * 86400, extra = { name = "Green Lens of Shadow Wrath", gross = 250000, fee = 12500 },
				})
			end
			EFE.Invalidate()
			local simMs = 0
			local maxSliceMs = 0
			local evalDepth = 0
			_G.debugprofilestop = function()
				simMs = simMs + 1.2
				return simMs
			end
			ns.BeginEval = function(...)
				evalDepth = evalDepth + 1
				if type(prevBegin) == "function" then return prevBegin(...) end
			end
			ns.EndEval = function(...)
				local r
				if type(prevEnd) == "function" then r = prevEnd(...) end
				evalDepth = evalDepth - 1
				return r
			end
			local q = {}
			_G.C_Timer = { After = function(_, fn) q[#q + 1] = fn end }
			local stagesSeen = {}
			local asyncOut = nil
			local _, finNow = EFE.BuildDatasetAsync({ econKey = econ, forceRebuild = true }, function(d)
				asyncOut = d
			end, function(_, stage)
				stagesSeen[stage] = true
			end)
			eq(finNow, false, "G14-F14: 30-day cold ledger yields in pass0_ledger within <= 6.0ms")
			eq(evalDepth, 0, "G14-F14: evalDepth == 0 after pass0_ledger yield")
			local guard = 0
			while #q > 0 and guard < 200 do
				guard = guard + 1
				local t0 = simMs
				table.remove(q, 1)()
				local dt = simMs - t0
				if dt > maxSliceMs then maxSliceMs = dt end
				eq(evalDepth, 0, "G14-F14: evalDepth == 0 after slice #" .. tostring(guard))
			end
			check(stagesSeen["pass0_ledger"] == true, "G14-F14: pass0_ledger reported yielded progress")
			check(asyncOut ~= nil and #asyncOut.rows == 6, "G14-F14: Yielded pass0_ledger + pass2b completed full dataset")
			check(maxSliceMs <= 12.0, "G14-F14: Every yielded slice respected budget boundary (sim max=" .. tostring(maxSliceMs) .. ")")
		end)
		_G.C_Timer = prevTimer
		_G.debugprofilestop = prevProf
		ns.BeginEval = prevBegin
		ns.EndEval = prevEnd
		if not ok14 then error(err14, 0) end
	end)
end

---------------------------------------------------------------------------------------------------
-- GROUP 15: Spec B F15 (One-Way Comp Ceiling, Browse liveCount=2, Dagger Split) & F16 (1/N Traps)
---------------------------------------------------------------------------------------------------
do
	withSyntheticEnv(function()
		local econ = "EF-G15-Comp"
		local ts = 1796083200
		local dayNum = math.floor(ts / 86400)
		local prevGetItem = ArmoryData.GetItem
		local prevCraftPool = ArmoryData.GetCraftSuffixPool
		local prevRecipes = ns.RECIPES_BY_OUTPUT
		local prevItemBop = ns.ITEM_BOP

		local ok15, err15 = pcall(function()
			_G.time = function() return ts end
			_G.MerchantMasterDB = {}
			_G.MerchantMasterLedgerDB = {}
			ns.DetectActiveEconomy = function() return econ end
			ns.CurrentEconomyInfo = function() return makeEconInfo(econ) end
			ns.GetLinkVerifiedVendorSell = function() return 1000, true, false end
			SniperEngine.GetLinkVerifiedVendorSell = ns.GetLinkVerifiedVendorSell
			ns.GetMultiSourceDemand = function() return { effectiveDailySold = 2.0 } end
			ns.GetItemMarketPrice = function() return 50000, "Mock", 3 end
			ns.ComputeSmartCraftCost = function() return nil end
			ArmoryDB.Init(_G.MerchantMasterDB)
			Store.Init()

			-- Synthetic Lv 50 Cloth Chests & Weapons to verify every F15 rule deterministically
			local synItems = {
				-- 99101: +18 All SP Cloth Robe (25g target) -> MUST NOT be capped by +20 Nature (99102) / +20 Arcane (99103)!
				[99101] = { id = 99101, name = "Robe of All Spellpower", reqLv = 50, ilvl = 55, q = 2, cid = 4, sub = 1, equipLoc = "INVTYPE_ROBE", stats = { sp = 18 } },
				[99102] = { id = 99102, name = "Robe of Nature",         reqLv = 50, ilvl = 55, q = 2, cid = 4, sub = 1, equipLoc = "INVTYPE_ROBE", stats = { nature = 20 } },
				[99103] = { id = 99103, name = "Robe of Arcane",         reqLv = 50, ilvl = 55, q = 2, cid = 4, sub = 1, equipLoc = "INVTYPE_ROBE", stats = { arcane = 20 } },
				-- 99104: +21 Shadow Robe (35g target) -> MUST BE capped by two +19 All SP robes (19 >= 0.90*21=18.9, while 99101 +18 < 18.9 excluded) at floor(11g*0.95) = 10g 45s!
				[99104] = { id = 99104, name = "Robe of Shadow",         reqLv = 50, ilvl = 55, q = 2, cid = 4, sub = 1, equipLoc = "INVTYPE_ROBE", stats = { shadow = 21 } },
				[99105] = { id = 99105, name = "All SP Sub A",           reqLv = 50, ilvl = 55, q = 2, cid = 4, sub = 1, equipLoc = "INVTYPE_CHEST", stats = { sp = 19 } },
				[99106] = { id = 99106, name = "All SP Sub B",           reqLv = 50, ilvl = 55, q = 2, cid = 4, sub = 1, equipLoc = "INVTYPE_CHEST", stats = { sp = 19 } },
				-- Browse liveCount=2 single-snipe immunity (Lv 40 Cloth Head: 99110 target 30g; 99111 Browse 50s qty=2; 99112 Browse 15g qty=1)
				[99110] = { id = 99110, name = "Shadow Cowl Target",     reqLv = 40, ilvl = 45, q = 2, cid = 4, sub = 1, equipLoc = "INVTYPE_HEAD", stats = { shadow = 18 } },
				[99111] = { id = 99111, name = "Shadow Cowl Snipe",      reqLv = 40, ilvl = 45, q = 2, cid = 4, sub = 1, equipLoc = "INVTYPE_HEAD", stats = { shadow = 19 } },
				[99112] = { id = 99112, name = "Shadow Cowl Anchor",     reqLv = 40, ilvl = 45, q = 2, cid = 4, sub = 1, equipLoc = "INVTYPE_HEAD", stats = { shadow = 19 } },
				-- Dagger (sub=15) vs 1H Sword (sub=7) split at Lv 45: two cheap swords MUST NOT cap a dagger!
				[99120] = { id = 99120, name = "Assassin Dagger",        reqLv = 45, ilvl = 50, q = 2, cid = 2, sub = 15, equipLoc = "INVTYPE_WEAPON", stats = { agi = 14, ap = 20 } },
				[99121] = { id = 99121, name = "Cheap Sword A",          reqLv = 45, ilvl = 50, q = 2, cid = 2, sub = 7,  equipLoc = "INVTYPE_WEAPON", stats = { agi = 16, ap = 24 } },
				[99122] = { id = 99122, name = "Cheap Sword B",          reqLv = 45, ilvl = 50, q = 2, cid = 2, sub = 7,  equipLoc = "INVTYPE_WEAPON", stats = { agi = 16, ap = 24 } },
				-- Self-exclusion only item in Lv 35 Wrist slot (even with liveCount=3)
				[99130] = { id = 99130, name = "Solo Shadow Bracers",    reqLv = 35, ilvl = 40, q = 2, cid = 4, sub = 1, equipLoc = "INVTYPE_WRIST", stats = { shadow = 14 } },
			}
			local prevBoEGetItem = ns.BoECatalog and ns.BoECatalog.GetItem
			ArmoryData.GetItem = function(id)
				if synItems[id] then return synItems[id] end
				return prevGetItem(id)
			end
			if ns.BoECatalog then
				ns.BoECatalog.GetItem = function(id)
					if synItems[id] then return synItems[id] end
					return prevBoEGetItem and prevBoEGetItem(id) or nil
				end
			end

			ArmoryDB.BeginScanSession(econ)
			ArmoryDB.IngestBrowseBatch({
				{ itemID = 99101, itemKey = { itemID = 99101, itemLevel = 55, itemSuffix = 0 }, minPrice = 60000,  totalQuantity = 1 },
				{ itemID = 99102, itemKey = { itemID = 99102, itemLevel = 55, itemSuffix = 0 }, minPrice = 20000,  totalQuantity = 1 },
				{ itemID = 99103, itemKey = { itemID = 99103, itemLevel = 55, itemSuffix = 0 }, minPrice = 20000,  totalQuantity = 1 },
				{ itemID = 99104, itemKey = { itemID = 99104, itemLevel = 55, itemSuffix = 0 }, minPrice = 40000,  totalQuantity = 1 },
				{ itemID = 99105, itemKey = { itemID = 99105, itemLevel = 55, itemSuffix = 0 }, minPrice = 100000, totalQuantity = 1 },
				{ itemID = 99106, itemKey = { itemID = 99106, itemLevel = 55, itemSuffix = 0 }, minPrice = 110000, totalQuantity = 1 },
				{ itemID = 99110, itemKey = { itemID = 99110, itemLevel = 45, itemSuffix = 0 }, minPrice = 40000,  totalQuantity = 1 },
				{ itemID = 99111, itemKey = { itemID = 99111, itemLevel = 45, itemSuffix = 0 }, minPrice = 5000,   totalQuantity = 2 }, -- Browse liveCount=2 -> ONLY 1 unit!
				{ itemID = 99112, itemKey = { itemID = 99112, itemLevel = 45, itemSuffix = 0 }, minPrice = 150000, totalQuantity = 1 },
				{ itemID = 99120, itemKey = { itemID = 99120, itemLevel = 50, itemSuffix = 0 }, minPrice = 50000,  totalQuantity = 1 },
				{ itemID = 99121, itemKey = { itemID = 99121, itemLevel = 50, itemSuffix = 0 }, minPrice = 15000,  totalQuantity = 1 },
				{ itemID = 99122, itemKey = { itemID = 99122, itemLevel = 50, itemSuffix = 0 }, minPrice = 16000,  totalQuantity = 1 },
				{ itemID = 99130, itemKey = { itemID = 99130, itemLevel = 40, itemSuffix = 0 }, minPrice = 20000,  totalQuantity = 3 },
			}, econ)
			ArmoryDB.FinishBrowseScan(econ, false)

			local function seedT2(id, ilv, ask)
				local k = ArmoryDB.MakeKey(id, ilv, 0)
				local str = string.format("v1:%d,%d,0,0,2,2;%d,%d,0,0,2,2;%d,%d,0,0,2,2", dayNum - 2, ask, dayNum - 1, ask, dayNum, ask)
				_G.MerchantMasterDB.armoryVariantHist[econ][k] = str
				_G.MerchantMasterDB.armoryVariantHist[econ][tostring(id)] = str
			end
			-- Give 99101 raw T2 = 25g (hist 294118 * 0.85 = 250000), 99104 raw T2 = 35g (hist 411765 * 0.85 = 350000)
			seedT2(99101, 55, 294118)
			seedT2(99104, 55, 411765)
			seedT2(99110, 45, 352942) -- raw T2 = 30g
			seedT2(99120, 50, 235295) -- raw T2 = 20g
			seedT2(99130, 40, 235295) -- raw T2 = 20g
			ArmoryDB.Init(_G.MerchantMasterDB)

			EFE.Invalidate()
			local ds = EFE.BuildDataset({ econKey = econ, forceRebuild = true })

			local rAllSP = ds.rowsByKey["99101"] or ds.rowsByKey[ArmoryDB.MakeKey(99101, 55, 0)]
			local rShad  = ds.rowsByKey["99104"] or ds.rowsByKey[ArmoryDB.MakeKey(99104, 55, 0)]
			local rCowl  = ds.rowsByKey["99110"] or ds.rowsByKey[ArmoryDB.MakeKey(99110, 45, 0)]
			local rDag   = ds.rowsByKey["99120"] or ds.rowsByKey[ArmoryDB.MakeKey(99120, 50, 0)]
			local rSolo  = ds.rowsByKey["99130"] or ds.rowsByKey[ArmoryDB.MakeKey(99130, 40, 0)]

			-- M5_dual_gate: 1-unit substitute ceiling + 0.95 school power dominance!
			-- 99101 (+18 All SP) is capped by 1u of 99105 (+19 All SP at 10g -> 9g 50s), NEVER by 2g Nature/Arcane!
			eq(rAllSP.isCompCapped, true, "G15-F15: +18 All SP capped by +19 All SP (NOT by 2g Nature/Arcane)")
			eq(rAllSP.compCeilingCopper, 95000, "G15-F15: +18 All SP 1u ceiling is 9g 50s from +19 All SP (10g * 0.95)")
			-- 99104 (+21 Shadow): 0.95 * 21 = 19.95 -> +19 All SP does NOT meet >= 95% dominance (L1a skips; L2 P75 bounds q=2!)
			check(rShad.compCeilingSource ~= "L1a" and rShad.compCeilingSubName ~= "All SP Sub A",
				"G15-F15: +21 Shadow is NOT L1a-capped by +19 All SP (19 < 0.95 * 21 = 19.95)")
			eq(rShad.fairClearPrice, 350000, "G15-F15: +21 Shadow preserves fairClearPrice == 350000")
			eq(rShad.compCeilingSource, "L2", "G15-F15/P1: q=2 +21 Shadow bounded by L2 Slot/Bracket P75 (0 uncapped q=2 rows)")
			eq(rShad.safeExitCap, 100000, "G15-F15/P1: +21 Shadow safeExitCap bounded by L2 P75 == 100000")

			-- M5_dual_gate 1u ceiling on 99110: single browse 50s snipe caps at 47s 50c (fat-finger guard skips <0.50*sub2 only when liveCount==1!)
			eq(rCowl.isCompCapped, true, "G15-F15: 99110 capped by cheaper 1u Shadow Cowl substitute")
			eq(rCowl.compCeilingCopper, 4750, "G15-F15: 1u M5_dual_gate ceiling anchors on cheapest browse substitute (50s * 0.95 = 47s 50c)")

			-- Dagger vs Sword split (L1a rejects 1H Swords; L2/L3 bounds q=2!)
			check(rDag.compCeilingSource ~= "L1a" and rDag.compCeilingSubName ~= "Cheap Sword A",
				"G15-F15: Cheap 1H Swords (sub=7) NEVER L1a-cap a Dagger (sub=15)")
			check(rDag.compCeilingSource == "L2" or rDag.compCeilingSource == "L3",
				"G15-F15/P1: Unmatched q=2 Dagger bounded by L2/L3 (got " .. tostring(rDag.compCeilingSource) .. ")")

			-- Self-exclusion (L1a never self-caps; L3 bounds solo q=2!)
			check(rSolo.compCeilingSource ~= "L1a" and rSolo.compCeilingSubName ~= "Solo Shadow Bracers",
				"G15-F15: Solo item never L1a self-caps")
			eq(rSolo.compCeilingSource, "L3", "G15-F15/P1: Solo q=2 item bounded by L3 Bracket Hard Cap")

			-- F16: 40-suffix 10s-mat spam trap + fixed 0.90x below-mat steal + unpriced BoP reagent fail-closed
			local synCraftItems = {
				[99201] = { id = 99201, name = "Spam Roll Cloak",   reqLv = 40, ilvl = 45, q = 2, cid = 4, sub = 1, equipLoc = "INVTYPE_CLOAK", stats = { sta = 5 } },
				[99202] = { id = 99202, name = "Fixed Craft Belt",  reqLv = 40, ilvl = 45, q = 2, cid = 4, sub = 1, equipLoc = "INVTYPE_WAIST", stats = { int = 12 } },
				[99203] = { id = 99203, name = "BoP Orb Chest",     reqLv = 55, ilvl = 60, q = 3, cid = 4, sub = 1, equipLoc = "INVTYPE_CHEST", stats = { sp = 25 } },
			}
			ArmoryData.GetItem = function(id)
				if synCraftItems[id] then return synCraftItems[id] end
				return prevGetItem(id)
			end
			ArmoryData.GetCraftSuffixPool = function(id)
				if id == 99201 then return { count = 40 } end
				return prevCraftPool(id)
			end
			ns.RECIPES_BY_OUTPUT = {
				[99201] = { { reagents = { { 1111, 1 } }, numMade = 1, skill = 250 } },
				[99202] = { { reagents = { { 2222, 1 } }, numMade = 1, skill = 290, source = "world", acq = "quest" } },
				[99203] = { { reagents = { { 3333, 1 } }, numMade = 1, skill = 300 } },
			}
			ns.ITEM_BOP = { [3333] = true }
			local prevQLA = ns.QueryLiveAH
			local prevQLS = ns.QueryLocalSnapshot
			local prevCDLvl15 = ns.CraftDefense.ClassifyLevelingByproduct
			ns.QueryLiveAH = function(rid)
				if rid == 1111 then return 1000, { price = 1000, qty = 20, at = ts }, ts end
				if rid == 2222 then return 10000, { price = 10000, qty = 20, at = ts }, ts end
				if rid == 3333 then return 5000, { price = 5000, qty = 20, at = ts }, ts end
				return nil
			end
			ns.QueryLocalSnapshot = function() return nil, nil end
			ns.CraftDefense.ClassifyLevelingByproduct = function() return false, "NONE", nil, 0, 0, 0 end
			ns.GetItemMarketPrice = function() return 5000, "Mock", 3 end -- baseAnchor = 50s

			ArmoryDB.BeginScanSession(econ)
			ArmoryDB.IngestBrowseBatch({
				-- 99201: 40-suffix 10s-mat spam at 1g (target 2g, baseAnchor 50s -> 10s <= 50s*0.55) -> isCraftedGlut == true!
				{ itemID = 99201, itemKey = { itemID = 99201, itemLevel = 45, itemSuffix = 14340 }, minPrice = 10000, totalQuantity = 2 },
				{ itemID = 99201, itemKey = { itemID = 99201, itemLevel = 45, itemSuffix = 14341 }, minPrice = 5000,  totalQuantity = 2 },
				-- 99202: fixed pool=1 craft bought at 75s (0.75x < M5 0.80 of 1g mats, target 2.5g) -> verified steal -> isCraftedGlut == false!
				{ itemID = 99202, itemKey = { itemID = 99202, itemLevel = 45, itemSuffix = 0 },     minPrice = 7500,  totalQuantity = 2 },
				-- 99203: BoP reagent 3333 -> baseCraftCost == nil -> fail-closed isCraftedGlut == false!
				{ itemID = 99203, itemKey = { itemID = 99203, itemLevel = 60, itemSuffix = 0 },     minPrice = 50000, totalQuantity = 2 },
			}, econ)
			ArmoryDB.FinishBrowseScan(econ, false)
			seedT2(99201, 45, 22223)
			_G.MerchantMasterDB.armoryVariantHist[econ][ArmoryDB.MakeKey(99201, 45, 14340)] =
				string.format("v1:%d,22223,0,0,2,2;%d,22223,0,0,2,2;%d,22223,0,0,2,2", dayNum - 2, dayNum - 1, dayNum)
			seedT2(99202, 45, 27778)
			seedT2(99203, 60, 222223)
			ArmoryDB.Init(_G.MerchantMasterDB)

			EFE.Invalidate()
			local dsCraft = EFE.BuildDataset({ econKey = econ, forceRebuild = true })
			local rSpam = dsCraft.rowsByKey[ArmoryDB.MakeKey(99201, 0, 14340)] or dsCraft.rowsByKey[ArmoryDB.MakeKey(99201, 45, 14340)]
			local rSteal = dsCraft.rowsByKey["99202"] or dsCraft.rowsByKey[ArmoryDB.MakeKey(99202, 45, 0)]
			local rBop = dsCraft.rowsByKey["99203"] or dsCraft.rowsByKey[ArmoryDB.MakeKey(99203, 60, 0)]
			eq(rSpam.isCraftedGlut, true, "G15-F16: 40-suffix 10s-mat spam craft at 1g caught as isCraftedGlut == true")
			eq(rSteal.isCraftedGlut, false, "G15-F16: Fixed pool=1 craft bought at 0.75x mats (<0.80 M5) kept as genuine steal (isCraftedGlut == false)")
			eq(rSteal.isBelowMatSteal, true, "G15-F16: Fixed pool=1 craft bought at 0.75x mats sets isBelowMatSteal == true")
			eq(rBop.baseCraftCost, nil, "G15-F16: Recipe with BoP reagent fails closed (baseCraftCost == nil)")
			eq(rBop.isCraftedGlut, false, "G15-F16: BoP-reagent craft is NOT falsely flagged as glut")

			-- hideCraftedGlut default ON hides rSpam; toggling OFF reveals rSpam
			local fHide = EFE.FilterAndSortOpportunities(dsCraft, { hideCraftedGlut = true, minProfitCopper = 0, minRoiPct = 0 })
			local fShow = EFE.FilterAndSortOpportunities(dsCraft, { hideCraftedGlut = false, minProfitCopper = 0, minRoiPct = 0 })
			local sawSpamHide, sawSpamShow = false, false
			for _, rr in ipairs(fHide) do if rr.variantKey == rSpam.variantKey then sawSpamHide = true end end
			for _, rr in ipairs(fShow) do if rr.variantKey == rSpam.variantKey then sawSpamShow = true end end
			eq(sawSpamHide, false, "G15-F16: hideCraftedGlut=true hides 40-suffix spam trap")
			eq(sawSpamShow, true, "G15-F16: hideCraftedGlut=false reveals crafted trap")
			ns.QueryLiveAH = prevQLA
			ns.QueryLocalSnapshot = prevQLS
			ns.CraftDefense.ClassifyLevelingByproduct = prevCDLvl15
		end)
		ArmoryData.GetItem = prevGetItem
		ArmoryData.GetCraftSuffixPool = prevCraftPool
		ns.RECIPES_BY_OUTPUT = prevRecipes
		ns.ITEM_BOP = prevItemBop
		if not ok15 then error(err15, 0) end
	end)
end

---------------------------------------------------------------------------------------------------
-- GROUP 16: Spec B F19 (Refund-Aware Deposits, sold=0 exp=3, dmr=nil, 2h Hint & ReconcileTests lostDep)
---------------------------------------------------------------------------------------------------
do
	-- 16A. Model floor 0.25 vs Personal 0.0 floor + grossMargin <= 0 -> dmr=nil & isDepositTrap=false
	local mFloor = EFE.ComputeDepositMetrics(10000, 50000, 100000, 8, 1.0, false, "model")
	approx(mFloor.expFailedRelists, 0.25, 0.001, "G16-F19: Model expRelists=1.0 enforces 0.25 failed-relist floor")
	local pZero = EFE.ComputeDepositMetrics(10000, 50000, 100000, 8, 1.0, false, "personal")
	approx(pZero.expFailedRelists, 0.0, 0.001, "G16-F19: Personal expRelists=1.0 allows 0.0 failed relists (100% winning seller)")
	eq(pZero.expDepositBurn, 0, "G16-F19: Personal 0 failed relists -> 0 expDepositBurn")

	-- Zero 0% green DMR + [TRAP] contradiction: even if depPerRelist > 0.25*grossMargin, expFailedRelists==0 is NOT a trap
	local pZeroHighDep = EFE.ComputeDepositMetrics(50000, 50000, 60000, 8, 1.0, false, "personal")
	eq(pZeroHighDep.isDepositTrap, false, "G16-F19: expFailedRelists==0 never triggers isDepositTrap (no 0% green + [TRAP])")
	approx(pZeroHighDep.dmr, 0.0, 0.001, "G16-F19: dmr == 0.0 when expFailedRelists == 0")

	-- grossMargin <= 0 -> dmr == nil & isDepositTrap == false
	local negMargin = EFE.ComputeDepositMetrics(10000, 100000, 100000, 8, 3.0, false, "model")
	eq(negMargin.dmr, nil, "G16-F19: grossMargin <= 0 yields dmr == nil (never >99%)")
	eq(negMargin.isDepositTrap, false, "G16-F19: grossMargin <= 0 yields isDepositTrap == false")

	-- Honest linear-exposure 2h hint:
	-- Passive-only 8h trap (dep8h=20% -> 4x dep2h, passive expires scale 4x -> identical burn -> NO false 2h hint!)
	local passiveTrap = EFE.ComputeDepositMetrics(50000, 50000, 80000, 8, 2.0, false, "model")
	eq(passiveTrap.isDepositTrap, true, "G16-F19: Passive 8h trap flagged isDepositTrap == true")
	eq(passiveTrap.suggest2hHint, false, "G16-F19: Linear 2.5%/h passive expiry does NOT falsely recommend 2h")

	-- Active-cancel 8h trap (personal: sold=1, exp=0, nonRepriceCancels=4 -> activeFailed=2.0 -> 2h genuinely saves 75%!)
	local activeCancelTrap = EFE.ComputeDepositMetrics(40000, 50000, 85000, 8, 3.0, false, "personal", {
		soldCount60 = 1, expireCount = 0, nonRepriceCancelCount = 4,
	})
	eq(activeCancelTrap.isDepositTrap, true, "G16-F19: Active-cancel 8h trap flagged isDepositTrap == true")
	eq(activeCancelTrap.suggest2hHint, true, "G16-F19: Active-cancel 8h trap surfaces genuine 2h savings hint")
	check(type(activeCancelTrap.hint2hText) == "string" and activeCancelTrap.hint2hText:find("Switch to 2h duration", 1, true) ~= nil,
		"G16-F19: hint2hText contains honest 2h duration guidance")

	-- 16B. sold=0, exp=3 -> failedPerSale == 3.0, personalRelistsPerSale == 4.0, expFailedRelists == 3.0 & ReconcileTests lostDep
	withSyntheticEnv(function()
		local econ = "EF-G16-Dep"
		local charKey = "EF-G16-Dep-Forever-Orc"
		local ts = 1796083200
		_G.time = function() return ts end
		_G.MerchantMasterDB = { chars = { [charKey] = { name = "Orc", economy = econ } } }
		_G.MerchantMasterLedgerDB = {}
		ns.DetectActiveEconomy = function() return econ end
		ns.CurrentEconomyInfo = function() return makeEconInfo(econ) end
		ArmoryDB.Init(_G.MerchantMasterDB)
		Store.Init()

		-- 0 sold, 3 expires for 10025
		for i = 1, 3 do
			Store.Append({
				char = charKey, econ = econ, type = "AH_EXPIRE",
				itemID = 10025, qty = 1, unit = 0, total = 0,
				time = ts - i * 3600, extra = { name = "Shadoweave Mask", depLost = 1000 },
			})
		end
		EFE.Invalidate()
		local pIdx = EFE.BuildPersonalHistoryIndex(econ)
		local pRec = EFE.GetPersonalRecord(pIdx, 10025, 0)
		check(pRec ~= nil, "G16-F19: Personal record built for 0 sold / 3 expires")
		approx(pRec.personalRelistsPerSale, 4.0, 0.001,
			"G16-F19: sold=0 exp=3 -> failedPerSale=3.0 -> personalRelistsPerSale=4.0 (all 3 expires counted!)")

		-- ReconcileTests refunded-deposit fix: test started AFTER AH_POST (buyCopper=10g, depositSpent=0, relistCount=0),
		-- sold at 20g (fee=1g, depReturned=2g, row.total=21g) -> netRealized == +9g (90000c, NOT +11g!)
		local tAfter = EFE.StartTest(econ, {
			itemID = 10025, itemLevel = 0, suffixID = 0, name = "Shadoweave Mask",
			buyCopper = 100000, targetCopper = 200000, durationHours = 8,
			depPerRelist = 20000, maxRelists = 2, depositBudget = 40000, startedAt = ts + 100,
		})
		Store.Append({
			char = charKey, econ = econ, type = "AH_SELL",
			itemID = 10025, qty = 1, unit = 200000, total = 210000,
			time = ts + 300,
			extra = { name = "Shadoweave Mask", gross = 200000, fee = 10000, depositReturned = 20000, saleAt = ts + 250 },
		})
		local rSum = EFE.ReconcileTests(econ)
		eq(rSum.soldCount, 1, "G16-F19: ReconcileTests settled post-AH_POST test")
		eq(tAfter.netRealized, 90000,
			"G16-F19: ReconcileTests excludes refunded depositReturned when depositSpent=0 -> +9g (90000c, not +11g)")
	end)
end

---------------------------------------------------------------------------------------------------
-- GROUP 17: Spec B F20-F21 (Capture AH_BUY Variant, FIFO TTS/Net, isRepriceCancel, 7 empScore Checkpoints & 4-State Lists)
---------------------------------------------------------------------------------------------------
do
	-- 17A. All 7 exact EFE.ComputeEmpScore numeric checkpoints (F21)
	local s1 = EFE.ComputeEmpScore(0, 1, 0, 0, 0, 500, nil)
	eq(s1, 4, "G17-F21: Checkpoint 1: 0/1 (lostDep>0) -> empScore == 4")
	local s2 = EFE.ComputeEmpScore(0, 3, 0, 0, 0, 1500, nil)
	eq(s2, 3, "G17-F21: Checkpoint 2: 0/3 (lostDep>0) -> empScore == 3")
	local s3, eff3 = EFE.ComputeEmpScore(0, 0, 0, 0, 0, 3000, nil)
	eq(s3, nil, "G17-F21: Checkpoint 3: 0/0/3 active reprices (nonRep=0 -> effSettled=0) -> empScore == nil ('-')")
	eq(eff3, 0, "G17-F21: Checkpoint 3: effSettled == 0 for active reprices only")
	local s4 = EFE.ComputeEmpScore(0, 19, 0, 0, 0, 9500, nil)
	eq(s4, 1, "G17-F21: Checkpoint 4: 0/19 (lostDep>0) -> empScore == 1 (1 is reachable)")
	-- Neutral raw01 = 0.50: sold=1, exp=2, nonRep=0, costed=0, tts=10 -> 0.45*(1/3) + 0.25*(0.5) + 0.15*(1.0) + 0.15*(0.5) = 0.50
	local s5 = EFE.ComputeEmpScore(1, 2, 0, 0, 0, 0, 10)
	eq(s5, 6, "G17-F21: Checkpoint 5: Neutral shrunk01=0.50 -> empScore == 6")
	local s6 = EFE.ComputeEmpScore(2, 0, 6, 2, 370000, 0, 6)
	eq(s6, 7, "G17-F21: Checkpoint 6: 2 costed sales (6h, +37g), 0 exp, 6 non-reprice cancels -> empScore == 7")
	local s7 = EFE.ComputeEmpScore(2, 0, 0, 2, 100000, 0, 6)
	eq(s7, 8, "G17-F21: Checkpoint 7: 2 costed sales (6h, +10g), 0 exp, 0 cancels -> empScore == 8")

	-- 17B. Capture.lua AH_BUY variant capture (PlaceBid + mail invoice) & per-pKey 60d FIFO TTS/Net, mob loot exclusion,
	--      isRepriceCancel, 21d vs 60d split, cohort fallback & 4-state SetListStatus
	withSyntheticEnv(function()
		local econ = "EF-G17-Emp"
		local charKey = "EF-G17-Emp-Forever-Flip"
		local ts = 1796083200
		local prevAppChar = app.charKey
		local prevCAH = _G.C_AuctionHouse
		local prevInboxNum = _G.GetInboxNumItems
		local prevInboxHdr = _G.GetInboxHeaderInfo
		local prevInboxItem = _G.GetInboxItem
		local prevInboxLink = _G.GetInboxItemLink
		local prevInvoice = _G.GetInboxInvoiceInfo
		local prevMoney = _G.GetMoney
		local prevCombat = _G.InCombatLockdown
		local prevGetItemCount = _G.GetItemCount
		local prevCItemGetCount = _G.C_Item and _G.C_Item.GetItemCount or nil

		local ok17, err17 = pcall(function()
			_G.time = function() return ts end
			_G.GetMoney = function() return 9000000 end
			_G.InCombatLockdown = function() return false end
			_G.MerchantMasterDB = { chars = { [charKey] = { name = "Flip", economy = econ } } }
			_G.MerchantMasterLedgerDB = {}
			app.charKey = charKey
			ns.DetectActiveEconomy = function() return econ end
			ns.CurrentEconomyInfo = function() return makeEconInfo(econ) end
			ns.GetLinkVerifiedVendorSell = function() return 1000, true, false end
			SniperEngine.GetLinkVerifiedVendorSell = ns.GetLinkVerifiedVendorSell
			ns.GetMultiSourceDemand = function() return { effectiveDailySold = 2.0 } end
			ns.GetItemMarketPrice = function() return 50000, "Mock", 2 end
			ns.ComputeSmartCraftCost = function() return nil end
			ArmoryDB.Init(_G.MerchantMasterDB)
			Store.Init()
			Capture._testReady = true

			-- F20 Capture: PlaceBid -> AUCTION_HOUSE_PURCHASE_COMPLETED preserves itemLink/variant even if itemName uncached
			local glName = "Green Lens of Shadow Wrath"
			local glLink = "|cff1eff00|Hitem:10504::::::14340:45|h[" .. glName .. "]|h|r"
			_G.C_AuctionHouse = {
				GetAuctionInfoByID = function(aid)
					if aid == 88001 then
						return {
							auctionID = 88001, itemID = 10504,
							itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 14340 },
							itemLink = glLink, itemName = glName,
							buyoutAmount = 150000, quantity = 1,
						}
					end
					return nil
				end,
				PlaceBid = function() end,
				GetNumOwnedAuctions = function() return 0 end,
			}
			Capture.InstallHooks()
			_G.C_AuctionHouse.PlaceBid(88001, 150000)
			Capture.OnEvent(nil, "AUCTION_HOUSE_PURCHASE_COMPLETED", 88001)

			-- F20 Capture: Offline buyer invoice mail preserves attachedLink -> extra.itemLink & extra.variant
			local whaleName = "Green Lens of the Whale"
			local whaleLink = "|cff1eff00|Hitem:10504::::::14341:45|h[" .. whaleName .. "]|h|r"
			_G.GetInboxNumItems = function() return 1, 1 end
			_G.GetInboxHeaderInfo = function(idx)
				if idx ~= 1 then return nil end
				return 134400, 134400, "Auction House", "Auction won: " .. whaleName, 0, 0, 29, 1, false, false, false, false, false
			end
			_G.GetInboxItem = function(idx)
				if idx ~= 1 then return nil end
				return whaleName, 10504, 134400, 1, 2, true
			end
			_G.GetInboxItemLink = function(idx)
				return (idx == 1) and whaleLink or nil
			end
			_G.GetInboxInvoiceInfo = function(idx)
				if idx ~= 1 then return nil end
				return "buyer", whaleName, "SellerBob", 10000, 0, 0, 0, 0, 0, 1, false
			end
			local bagLensQty = 0
			_G.GetItemCount = function(id) return (id == 10504) and bagLensQty or 0 end
			if _G.C_Item then _G.C_Item.GetItemCount = _G.GetItemCount end
			local prevTimerAfter = _G.C_Timer and _G.C_Timer.After
			if _G.C_Timer then _G.C_Timer.After = function() end end
			Capture.OnEvent(nil, "MAIL_SHOW")
			Capture.OnEvent(nil, "MAIL_INBOX_UPDATE")
			Capture._preTakeMail(1, 1)
			bagLensQty = 1
			Capture.OnEvent(nil, "BAG_UPDATE_DELAYED")
			if _G.C_Timer then _G.C_Timer.After = prevTimerAfter end

			local sawBidBuy, sawMailBuy = false, false
			local todayKey = Store.DayKey(ts)
			Store.IterDays(todayKey, todayKey, function(_, rows)
				for _, r in ipairs(rows) do
					if r.type == "AH_BUY" and r.itemID == 10504 and r.extra then
						if r.unit == 150000 and r.extra.itemLink == glLink then
							sawBidBuy = true
						end
						if r.unit == 10000 and r.extra.itemLink == whaleLink then
							sawMailBuy = true
						end
					end
				end
			end)
			check(sawBidBuy, "G17-F20: PlaceBid -> AUCTION_HOUSE_PURCHASE_COMPLETED preserves AH_BUY itemLink/variant")
			check(sawMailBuy, "G17-F20: Offline buyer invoice mail preserves attachedLink on AH_BUY row")

			-- F20-F21 Per-pKey FIFO TTS/Net, mob loot exclusion, isRepriceCancel, 21d vs 60d split, cohort & 4-state lists
			_G.MerchantMasterLedgerDB = {}
			Store.Init()
			EFE.Invalidate()

			local t0 = ts - 10 * 86400
			-- 1) Buy Whale @ 1g (t0), Buy Shadow Wrath @ 15g (t0+100), cancel/repost 4x over 5 days (120h), sell @ 40g (fee 2g)
			Store.Append({
				char = charKey, econ = econ, type = "AH_BUY",
				itemID = 10504, qty = 1, unit = 10000, total = -10000,
				time = t0, extra = { name = whaleName, variant = whaleName },
			})
			Store.Append({
				char = charKey, econ = econ, type = "AH_BUY",
				itemID = 10504, qty = 1, unit = 150000, total = -150000,
				time = t0 + 100, extra = { name = glName, variant = glName },
			})
			for rp = 1, 4 do
				local cTs = t0 + rp * 86400
				Store.Append({
					char = charKey, econ = econ, type = "AH_CANCEL",
					itemID = 10504, qty = 1, unit = 400000, total = 0,
					time = cTs, extra = { name = glName, variant = glName, depLost = 0 },
				})
				Store.Append({
					char = charKey, econ = econ, type = "AH_POST",
					itemID = 10504, qty = 1, unit = 395000, total = -1000,
					time = cTs + 600, extra = { name = glName, variant = glName }, -- <= 3600s -> isRepriceCancel!
				})
			end
			Store.Append({
				char = charKey, econ = econ, type = "AH_SELL",
				itemID = 10504, qty = 1, unit = 400000, total = 380000,
				time = t0 + 100 + 120 * 3600,
				extra = { name = glName, variant = glName, gross = 400000, fee = 20000 },
			})
			-- 2) Mob-looted "of Stamina" (no AH_BUY) sold @ 8g -> costedSales == 0, realizedNetProfit == 0!
			local stamName = "Green Lens of Stamina"
			Store.Append({
				char = charKey, econ = econ, type = "AH_SELL",
				itemID = 10504, qty = 1, unit = 80000, total = 76000,
				time = t0 + 3600,
				extra = { name = stamName, variant = stamName, gross = 80000, fee = 4000 },
			})
			-- 3) 35-day-old sale on 10025: counts in 60d empScore (soldCount60=1) but NOT in 21d T1 (soldCount=0)!
			Store.Append({
				char = charKey, econ = econ, type = "AH_BUY",
				itemID = 10025, qty = 1, unit = 40000, total = -40000,
				time = ts - 36 * 86400, extra = { name = "Shadoweave Mask", variant = "Shadoweave Mask" },
			})
			Store.Append({
				char = charKey, econ = econ, type = "AH_SELL",
				itemID = 10025, qty = 1, unit = 120000, total = 114000,
				time = ts - 35 * 86400, extra = { name = "Shadoweave Mask", variant = "Shadoweave Mask", gross = 120000, fee = 6000 },
			})
			-- 4) Active-reprice-only item (18407): 0 sold, 0 exp, 3 undercut reprices -> NOT banned, empScore == nil!
			for rp = 1, 3 do
				local cTs = t0 + rp * 7200
				Store.Append({
					char = charKey, econ = econ, type = "AH_CANCEL",
					itemID = 18407, qty = 1, unit = 100000, total = 0,
					time = cTs, extra = { name = "Felcloth Gloves", variant = "Felcloth Gloves", depLost = 500 },
				})
				Store.Append({
					char = charKey, econ = econ, type = "AH_POST",
					itemID = 18407, qty = 1, unit = 98000, total = -500,
					time = cTs + 300, extra = { name = "Felcloth Gloves", variant = "Felcloth Gloves" },
				})
			end
			-- 5) Auto-Bad item (7553): 0 sold, 3 expires -> empScore=3, listStatus=="bad"
			for ei = 1, 3 do
				Store.Append({
					char = charKey, econ = econ, type = "AH_EXPIRE",
					itemID = 7553, qty = 1, unit = 0, total = 0,
					time = t0 + ei * 3600, extra = { name = "Band of the Unicorn", variant = "Band of the Unicorn", depLost = 500 },
				})
			end
			-- 6) Auto-Good item + Cohort seed (5 settled sales in 40_49|cloth|of Shadow Wrath for cohort >= 5!)
			for si = 1, 5 do
				Store.Append({
					char = charKey, econ = econ, type = "AH_BUY",
					itemID = 10025, qty = 1, unit = 40000, total = -40000,
					time = t0 + si * 7200, extra = { name = "Shadoweave Mask of Shadow Wrath", variant = "Shadoweave Mask of Shadow Wrath" },
				})
				Store.Append({
					char = charKey, econ = econ, type = "AH_SELL",
					itemID = 10025, qty = 1, unit = 150000, total = 142500,
					time = t0 + si * 7200 + 3600,
					extra = { name = "Shadoweave Mask of Shadow Wrath", variant = "Shadoweave Mask of Shadow Wrath", gross = 150000, fee = 7500 },
				})
			end

			EFE.Invalidate()
			local pIdx = EFE.BuildPersonalHistoryIndex(econ)
			local rShad = EFE.GetPersonalRecord(pIdx, 10504, 14340)
			check(rShad ~= nil, "G17-F20: Shadow Wrath personal record built")
			approx(rShad.medianTtsHours, 120.0, 0.1, "G17-F20: True FIFO holding TTS == 120h across 4 relists")
			eq(rShad.costedSales, 1, "G17-F20: costedSales == 1")
			eq(rShad.realizedNetProfit, 230000, "G17-F20: Variant-exact realizedNetProfit == 38g - 15g == +23g (uncontaminated by 1g Whale)")
			eq(rShad.repriceCancelCount, 4, "G17-F21: All 4 <=3600s cancel+repost pairs counted as repriceCancelCount")
			eq(rShad.nonRepriceCancelCount, 0, "G17-F21: nonRepriceCancelCount == 0 for active reprices")

			local rStam = EFE.GetPersonalRecord(pIdx, 10504, "of Stamina")
			check(rStam ~= nil, "G17-F20: Mob-looted Stamina personal record exists")
			eq(rStam.costedSales, 0, "G17-F20: Mob loot without AH_BUY has costedSales == 0")
			eq(rStam.realizedNetProfit, 0, "G17-F20: Mob loot excluded from realizedNetProfit")

			local rOld35 = EFE.GetPersonalRecord(pIdx, 10025, 0)
			check(rOld35 ~= nil, "G17-F21: 35d-old sale visible in 60d personal record")
			eq(rOld35.soldCount60, 1, "G17-F21: 35d-old sale counted in soldCount60")
			eq(rOld35.soldCount, 0, "G17-F21: 35d-old sale EXCLUDED from 21d T1 soldCount")
			check(rOld35.empScore ~= nil, "G17-F21: 35d-old sale still computes 60d empScore")

			local rRepriceOnly = EFE.GetPersonalRecord(pIdx, 18407, 0)
			check(rRepriceOnly ~= nil and rRepriceOnly.empScore == nil and rRepriceOnly.nonRepriceCancelCount == 0,
				"G17-F21: Active-reprice-only item (0/0/3 reprices) keeps empScore == nil")

			-- Build dataset to verify Auto-Good, Auto-Bad, Cohort fallback non-contamination & 4-state SetListStatus
			ArmoryDB.BeginScanSession(econ)
			ArmoryDB.IngestBrowseBatch({
				{ itemID = 10025, itemKey = { itemID = 10025, itemLevel = 0,  itemSuffix = 14340 }, minPrice = 50000, totalQuantity = 2 }, -- Auto-Good!
				{ itemID = 18407, itemKey = { itemID = 18407, itemLevel = 0,  itemSuffix = 0 },     minPrice = 50000, totalQuantity = 2 }, -- Reprice-only (NOT Bad!)
				{ itemID = 7553,  itemKey = { itemID = 7553,  itemLevel = 0,  itemSuffix = 0 },     minPrice = 40000, totalQuantity = 2 }, -- Auto-Bad!
				{ itemID = 10024, itemKey = { itemID = 10024, itemLevel = 0,  itemSuffix = 14340 }, minPrice = 40000, totalQuantity = 2 }, -- Cohort fallback (no item history, 40_49|cloth|of Shadow Wrath >= 5!)
			}, econ)
			ArmoryDB.FinishBrowseScan(econ, false)

			EFE.Invalidate()
			local dsEmp = EFE.BuildDataset({ econKey = econ, forceRebuild = true })
			local rowGood = dsEmp.rowsByKey[ArmoryDB.MakeKey(10025, 0, 14340)]
			local rowRep  = dsEmp.rowsByKey["18407"]
			local rowBad  = dsEmp.rowsByKey["7553"]
			local rowCoh  = dsEmp.rowsByKey[ArmoryDB.MakeKey(10024, 0, 14340)]

			eq(rowGood.empScoreSource, "item", "G17-F21: Auto-Good row uses item empScore")
			eq(rowGood.listStatus, "good", "G17-F21: costedSales>=2, empScore>=7, net>0 -> Auto-Good")
			eq(rowGood.listReason, "auto_good", "G17-F21: listReason == 'auto_good'")
			eq(rowRep.listStatus, nil, "G17-F21: 0/0/3 active reprices is NOT Auto-Banned")
			eq(rowBad.listStatus, "bad", "G17-F21: 0/3 expires -> Auto-Bad")
			eq(rowBad.listReason, "auto_bad", "G17-F21: listReason == 'auto_bad'")
			eq(rowBad.isReadyFlip, false, "G17-F21: Bad-List row excluded from Ready Flips")

			check(rowCoh ~= nil and rowCoh.empScoreSource == "cohort" and rowCoh.empScore ~= nil,
				"G17-F21: Unseen 40_49 cloth Shadow Wrath inherits cohort empScore (~X/10)")
			eq(rowCoh.listStatus, nil, "G17-F21: Cohort empScore NEVER triggers Auto-Good or Auto-Bad")

			-- 4-state SetListStatus precedence: "unbanned" suppresses Auto-Bad, "good" overrides, "bad" forces ban, nil restores Auto-Bad
			local pKeyBad = EFE.MakePersonalKey(7553, nil)
			eq((EFE.SetListStatus(econ, pKeyBad, "unbanned")), true, "G17-F21: SetListStatus('unbanned') succeeds")
			local dsUnban = EFE.BuildDataset({ econKey = econ })
			eq(dsUnban.rowsByKey["7553"].listStatus, nil, "G17-F21: Manual 'unbanned' suppresses Auto-Bad")
			eq(dsUnban.rowsByKey["7553"].listOverride, "unbanned", "G17-F21: listOverride == 'unbanned'")

			eq((EFE.SetListStatus(econ, pKeyBad, "good")), true, "G17-F21: SetListStatus('good') pins item")
			local dsPin = EFE.BuildDataset({ econKey = econ })
			eq(dsPin.rowsByKey["7553"].listStatus, "good", "G17-F21: Manual 'good' overrides Auto-Bad")

			eq((EFE.SetListStatus(econ, pKeyBad, nil)), true, "G17-F21: SetListStatus(nil) clears override")
			local dsRestore = EFE.BuildDataset({ econKey = econ })
			eq(dsRestore.rowsByKey["7553"].listStatus, "bad", "G17-F21: Clearing override restores Auto-Bad")

			eq((EFE.SetListStatus(econ, EFE.MakePersonalKey(10025, "of Shadow Wrath"), "bad")), true,
				"G17-F21: Manual 'bad' overrides Auto-Good")
			local dsManBad = EFE.BuildDataset({ econKey = econ })
			eq(dsManBad.rowsByKey[ArmoryDB.MakeKey(10025, 0, 14340)].listStatus, "bad",
				"G17-F21: Manual 'bad' forces listStatus == 'bad' even on Auto-Good item")
		end)

		app.charKey = prevAppChar
		_G.C_AuctionHouse = prevCAH
		_G.GetInboxNumItems = prevInboxNum
		_G.GetInboxHeaderInfo = prevInboxHdr
		_G.GetInboxItem = prevInboxItem
		_G.GetInboxItemLink = prevInboxLink
		_G.GetInboxInvoiceInfo = prevInvoice
		_G.GetMoney = prevMoney
		_G.InCombatLockdown = prevCombat
		_G.GetItemCount = prevGetItemCount
		if _G.C_Item then _G.C_Item.GetItemCount = prevCItemGetCount end
		if not ok17 then error(err17, 0) end
	end)
end

---------------------------------------------------------------------------------------------------
-- GROUP 18: Spec B F22 (UI_EquipFlipper colByKey, 936px/800px Fit, Sort Migration, Sweep Sort, Context Menu & [UC] Jump)
---------------------------------------------------------------------------------------------------
do
	withSyntheticEnv(function()
		local econ = "EF-G18-UI"
		local ts = 1796083200
		local dayNum = math.floor(ts / 86400)
		local prevOpenDD = Theme.OpenDropDown
		local prevCancelMap = ns.AHCancelEngine and ns.AHCancelEngine.GetVariantUndercutMap
		local prevCancelTab = ns.AHCancelTab
		local prevToast = app.ui and app.ui.toast and app.ui.toast.ShowToast
		local prevOpenDeep = app.openDeepAnalysis
		local prevLadderFn = ArmoryDB.GetVariantLiveLadder
		local prevAlt = _G.IsAltKeyDown

		local ok18, err18 = pcall(function()
			_G.time = function() return ts end
			_G.MerchantMasterDB = {}
			_G.MerchantMasterLedgerDB = {}
			ns.DetectActiveEconomy = function() return econ end
			ns.CurrentEconomyInfo = function() return makeEconInfo(econ) end
			ns.GetLinkVerifiedVendorSell = function() return 2000, true, false end
			SniperEngine.GetLinkVerifiedVendorSell = ns.GetLinkVerifiedVendorSell
			ns.GetMultiSourceDemand = function() return { effectiveDailySold = 2.5 } end
			ns.GetItemMarketPrice = function() return 80000, "Mock", 3 end
			ns.ComputeSmartCraftCost = function() return nil end

			ArmoryDB.Init(_G.MerchantMasterDB)
			Store.Init()
			ArmoryDB.BeginScanSession(econ)
			ArmoryDB.IngestBrowseBatch({
				-- Row A: 2x copies (30k, 52k) vs T2 ~76.5k -> 1x net ~15.5k vs 2x sweep net ~58k! Row B (12998): 1x net ~46k!
				{ itemID = 10504, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 14340 }, minPrice = 30000, totalQuantity = 2 },
				{ itemID = 12998, itemKey = { itemID = 12998, itemLevel = 0,  itemSuffix = 0 },     minPrice = 40000, totalQuantity = 1 },
			}, econ)
			ArmoryDB.FinishBrowseScan(econ, false)

			local kSweep5 = ArmoryDB.MakeKey(10504, 45, 14340)
			_G.MerchantMasterDB.armoryVariantHist[econ][kSweep5] =
				string.format("v1:%d,90000,0,0,2,2;%d,90000,0,0,2,2;%d,90000,0,0,2,2", dayNum - 2, dayNum - 1, dayNum)
			-- 12998 (Shoulders, distinct slot from Head 10504) hist 110k -> T2 93.5k -> 1 copy @ 40k -> net ~46k!
			_G.MerchantMasterDB.armoryVariantHist[econ]["12998"] =
				string.format("v1:%d,110000,0,0,2,2;%d,110000,0,0,2,2;%d,110000,0,0,2,2", dayNum - 2, dayNum - 1, dayNum)
			ArmoryDB.Init(_G.MerchantMasterDB)

			ArmoryDB.GetVariantLiveLadder = function(vKey, ek)
				if ek == econ and vKey == kSweep5 then
					return {
						prices = { 30000, 52000 },
						minC = 30000, totalCount = 2, isComplete = true, capped = false, maxScannedPrice = 52000, fetchedAt = ts,
					}
				end
				return nil
			end

			-- 18A. Saved-sort migration for all 4 legacy columns + unknown column fallback
			eq(EFE.NormalizeOpportunitySortCol("avgSellCopper"), "targetEvalPrice", "G18-F22: avgSellCopper -> targetEvalPrice")
			eq(EFE.NormalizeOpportunitySortCol("expDepositBurn"), "dmr", "G18-F22: expDepositBurn -> dmr")
			eq(EFE.NormalizeOpportunitySortCol("baseSalesPerDay"), "demandScore", "G18-F22: baseSalesPerDay -> demandScore")
			eq(EFE.NormalizeOpportunitySortCol("roiPct"), "netProfit", "G18-F22: roiPct -> netProfit")

			if app.ui and app.ui.searchBox and app.ui.searchBox.SetText then
				app.ui.searchBox:SetText("")
			end
			EFE.Invalidate()
			EFUI.Invalidate()
			app.setTab("equip_flipper")
			for _, pair in ipairs({
				{ "avgSellCopper",   "safeExitCap" },
				{ "expDepositBurn",  "dmr" },
				{ "baseSalesPerDay", "sellOddsPct" },
				{ "roiPct",          "netProfit" },
				{ "nonexistent_col", "netProfit" },
			}) do
				_G.MerchantMasterDB.equipFlipperPrefs = { sort = { opportunities = { col = pair[1], asc = false } } }
				EFUI.ReloadSavedPrefs(_G.MerchantMasterDB)
				eq(EFUI._test.state.sortByView.opportunities.col, pair[2],
					"G18-F22: ReloadSavedPrefs migrated legacy sortCol " .. pair[1] .. " -> " .. pair[2])
			end

			-- 18B. C.OPP_COLS 11-column colByKey & exact 893px / 776px pixel budgets + oppBar 58px fit
			local oppTbl = EFUI._test.oppTable
			eq(#oppTbl.columns, 11, "G18-F22: Flip Opportunities has exact 11 columns")
			check(type(oppTbl.colByKey) == "table", "G18-F22: oppTable exposes dynamic colByKey map")
			local expectKeys = {
				"name", "effLv", "catLabel", "liveCount", "buyCopper",
				"safeExitCap", "sellOddsPct", "confGrade", "dmr", "netProfit", "actions",
			}
			local wSum, minSum = 0, 0
			for i, k in ipairs(expectKeys) do
				local col = oppTbl.colByKey[k]
				check(col ~= nil and oppTbl.columns[i].key == k, "G18-F22: colByKey[" .. k .. "] matches column #" .. i)
				wSum = wSum + (oppTbl.baseWidths and oppTbl.baseWidths[i] or col.width)
				minSum = minSum + (col._baseMinW or col.minWidth)
			end
			local gaps = 4 + #expectKeys * 5 -- 59px
			eq(wSum, 820, "G18-F22: 11-column default width sum == 820px")
			check(wSum + gaps <= 893, "G18-F22: 820 + 59 = 879px <= 893px budget")
			eq(minSum, 692, "G18-F22: 11-column minWidth sum == 692px")
			check(minSum + gaps <= 776, "G18-F22: 692 + 59 = 751px <= 776px at 800px min window")

			-- oppBar height 58 & Row A/B 800px fit
			local th = EFUI._test
			eq(th.oppBar:GetHeight(), 58, "G18-F22: oppBar height stays C.FILTER_H_OPP == 58")
			eq(th.extensionBtn:GetWidth(), 74, "G18-F22: extensionBtn width == 74px")
			eq(th.slotBtn:GetWidth(), 64, "G18-F22: slotBtn width == 64px")
			eq(th.listFilterBtn:GetWidth(), 64, "G18-F22: listFilterBtn width == 64px")
			eq(th.sweepViewBtn:GetWidth(), 74, "G18-F22: sweepViewBtn width == 74px")
			eq(th.maxDmrBtn:GetWidth(), 70, "G18-F22: maxDmrBtn width == 70px")
			eq(th.maxStockBox:GetWidth(), 30, "G18-F22: maxStockBox width == 30px")
			eq(th.maxStockLbl:GetWidth(), 34, "G18-F22: maxStockLbl width == 34px")
			-- Verify S5/S6 default filter values
			EFUI.ResetFilters()
			eq(th.state.filters.hideCraftedGlut, true, "G18-F22: Default hideCraftedGlut == true")
			eq(th.state.filters.minProfitCopper, 15000, "G18-F22: Default minProfitCopper == 15000 (1g50s)")
			eq(th.state.filters.maxStock, 3, "G18-F22: Default maxStock == 3")
			approx(th.state.filters.maxDmr, 0.35, 0.001, "G18-F22: Default maxDmr == 0.35")
			eq(th.state.filters.listFilter, "all", "G18-F22: Default listFilter == 'all'")
			eq(th.state.filters.sweepMode, false, "G18-F22: Default sweepMode == false")
			eq(th.state.filters.slotFilter, "all", "G18-F22: Default slotFilter == 'all'")
			eq(th.state.filters.presetFilter, "all", "G18-F22: Default presetFilter == 'all'")

			-- Row A worst-case width WITH drilldownPill active <= 776px
			EFUI.DrilldownFromOverview("extensions", "of Shadow Wrath", "of Shadow Wrath")
			check(th.drilldownPill:IsShown() and th.drilldownPill:GetWidth() <= 100,
				"G18-F22: drilldownPill width capped <= 100px (got " .. tostring(th.drilldownPill:GetWidth()) .. ")")
			local rowAMaxW = 6 + th.bracketBtn:GetWidth() + 3 + th.categoryBtn:GetWidth()
				+ 3 + th.slotBtn:GetWidth() + 3 + th.extensionBtn:GetWidth() + 3 + th.tierBtn:GetWidth()
				+ 3 + th.drilldownPill:GetWidth() + 3 + th.listFilterBtn:GetWidth()
				+ 3 + th.sweepViewBtn:GetWidth() + 3 + th.maxDmrBtn:GetWidth() + 6 + th.oppResetBtn:GetWidth() + 6
			check(rowAMaxW <= 776, "G18-F22: oppBar Row A worst-case width <= 776px at 800px window (got " .. tostring(rowAMaxW) .. ")")
			EFUI.ResetFilters()

			-- 18C. Sweep View toggle: headers switch dynamically, Buy -> Swp, and Sweep Net sort ranks 5x (+11g) above 1x (+3g)!
			EFUI.SetSubView("opportunities")
			EFUI.SetFilterOption("hideCraftedGlut", false)
			EFUI.SetFilterOption("minProfitCopper", 0)
			EFUI.SetFilterOption("minRoiPct", 0)
			EFUI.SetFilterOption("maxStock", 5)
			EFUI.SetFilterOption("maxDmr", 0)
			EFUI.SetFilterOption("sweepMode", false)
			EFUI.Refresh(app.buildEquipFlipperContext({ econInfo = makeEconInfo(econ) }))
			EFUI.Layout(800, 600, true)

			eq(oppTbl.colByKey.buyCopper.label, "Buy", "G18-F22: Normal mode header == 'Buy'")
			eq(oppTbl.colByKey.safeExitCap.label, "Exit Cap", "G18-F22: Normal mode header == 'Exit Cap'")
			eq(oppTbl.colByKey.netProfit.label, "Net", "G18-F22: Normal mode header == 'Net'")
			local normRows = EFUI.GetDisplayedRows("opportunities")
			eq(#normRows, 2, "G18-F22: Both rows displayed in Normal mode")
			eq(normRows[1].itemID, 12998, "G18-F22: Normal Net sort ranks 1x +3.2g (12998) above 1x +2.2g (10504)")

			EFUI.SetFilterOption("sweepMode", true)
			eq(oppTbl.colByKey.buyCopper.label, "Tot Buy", "G18-F22: Sweep View header switches to 'Tot Buy'")
			eq(oppTbl.colByKey.safeExitCap.label, "Tot Sell", "G18-F22: Sweep View header switches to 'Tot Sell'")
			eq(oppTbl.colByKey.netProfit.label, "Sweep Net", "G18-F22: Sweep View header switches to 'Sweep Net'")
			eq(th.sweepBanner:IsShown(), true, "G18-F22: SWEEP VIEW banner shown when sweepMode == true")
			eq(th.oppBarTopTint:IsShown(), true, "G18-F22: oppBarTopTint shown when sweepMode == true")
			local swRows = EFUI.GetDisplayedRows("opportunities")
			eq(#swRows, 2, "G18-F22: Both rows displayed in Sweep View")
			eq(swRows[1].variantKey, kSweep5, "G18-F22: Sweep Net sort ranks 5x (+11g) above 1x (+3.2g)")
			local topFrame = oppTbl.scrollBox._frames and oppTbl.scrollBox._frames[1]
			check(topFrame and topFrame.cellsByKey and topFrame.cellsByKey.actions and topFrame.cellsByKey.actions.buyBtn,
				"G18-F22: Bound row exposes actions.buyBtn")
			eq(topFrame.cellsByKey.actions.buyBtn.fs:GetText(), "Swp",
				"G18-F22: Buy button relabels to 'Swp' in Sweep View when sweepQty >= 2")

			-- 18D. [UC] AHCancelEngine listener + clickable [UC] button + AH-closed toast vs AH-open SelectTab()
			local ucActive = true
			if ns.AHCancelEngine then
				ns.AHCancelEngine.GetVariantUndercutMap = function(ek)
					if not ucActive or (ek and ek ~= econ) then return {} end
					return {
						["10504|of Shadow Wrath"] = {
							itemID = 10504, suffixID = 14340, canonicalSuffixName = "of Shadow Wrath",
							name = "Green Lens of Shadow Wrath", myBuyout = 48000, marketMin = 20000, undercutBy = 28000,
						},
					}
				end
			end
			th.onCancelEngineChanged()
			eq(th.state.dataset.rowsByKey[kSweep5].isUndercut, true,
				"G18-F22: AHCancelEngine listener sets row.isUndercut == true via RefreshUndercutFlags")
			topFrame = oppTbl.scrollBox._frames and oppTbl.scrollBox._frames[1]
			local ucBtn = topFrame and topFrame.cellsByKey.name and topFrame.cellsByKey.name.ucBtn
			check(ucBtn ~= nil and ucBtn:IsShown(), "G18-F22: [UC] button shown on undercut opportunity row")

			local toasts = {}
			if app.ui and app.ui.toast then
				app.ui.toast.ShowToast = function(_, msg, lvl) toasts[#toasts + 1] = { msg = msg, lvl = lvl } end
			end
			_G.AuctionHouseFrame:Hide()
			if _G.AuctionFrame then _G.AuctionFrame:Hide() end
			clickBtn(ucBtn)
			check(#toasts >= 1 and toasts[#toasts].msg == "Open the Auction House to jump to MM Cancel.",
				"G18-F22: Clicking [UC] with AH closed emits exact toast (got: " .. tostring(toasts[#toasts] and toasts[#toasts].msg) .. ")")

			local cancelTabSelected = 0
			ns.AHCancelTab = {
				SelectTab = function()
					cancelTabSelected = cancelTabSelected + 1
					return true
				end,
			}
			_G.AuctionHouseFrame:Show()
			clickBtn(ucBtn)
			eq(cancelTabSelected, 1, "G18-F22: Clicking [UC] with AuctionHouseFrame open invokes ns.AHCancelTab.SelectTab()")

			-- 18E. Right-click combat-safe context menu (5 items when [UC], 4 otherwise) + Alt+Click preserved
			local capturedMenuOpts, capturedMenuPick = nil, nil
			Theme.OpenDropDown = function(_, opts, _, onPick)
				capturedMenuOpts = opts
				capturedMenuPick = onPick
			end
			clickBtn(topFrame, "RightButton")
			check(type(capturedMenuOpts) == "table" and #capturedMenuOpts == 6,
				"G18-F22: RightButtonUp on undercut row opens 6-item context menu")
			eq(capturedMenuOpts[1].label, "Open in Armory", "G18-F22: Menu item 1 == 'Open in Armory'")
			eq(capturedMenuOpts[2].label, "Open Deep Analysis", "G18-F22: Menu item 2 == 'Open Deep Analysis'")
			eq(capturedMenuOpts[3].label, "+Good List", "G18-F22: Menu item 3 == '+Good List'")
			eq(capturedMenuOpts[4].label, "Ban (Bad List)", "G18-F22: Menu item 4 == 'Ban (Bad List)'")
			eq(capturedMenuOpts[5].label, "Clear List Override", "G18-F22: Menu item 5 == 'Clear List Override'")
			eq(capturedMenuOpts[6].label, "Jump to MM Cancel", "G18-F22: Menu item 6 == 'Jump to MM Cancel' when [UC]")

			-- Trigger Jump to MM Cancel & +Good List from menu
			capturedMenuPick("cancel")
			eq(cancelTabSelected, 2, "G18-F22: Menu 'Jump to MM Cancel' invokes ns.AHCancelTab.SelectTab()")
			capturedMenuPick("good")
			eq(EFE.GetListOverride(econ, "10504|of Shadow Wrath"), "good",
				"G18-F22: Menu '+Good List' writes manual 'good' list override")

			-- Clearing AH undercut clears [UC] badge, reveals [+], and shrinks menu to 5 items
			ucActive = false
			th.onCancelEngineChanged()
			eq(th.state.dataset.rowsByKey[kSweep5].isUndercut, false, "G18-F22: Closing AH clears row.isUndercut")
			topFrame = oppTbl.scrollBox._frames and oppTbl.scrollBox._frames[1]
			check(stripWoWColors(topFrame.cellsByKey.name.fs:GetText()):find("[+]", 1, true) ~= nil,
				"G18-F22: Good List row renders pure-ASCII [+] tag once [UC] cleared (max 1 tag)")
			ucBtn = topFrame and topFrame.cellsByKey.name and topFrame.cellsByKey.name.ucBtn
			eq(ucBtn:IsShown(), false, "G18-F22: [UC] button hidden after AH close clears undercut")
			capturedMenuOpts = nil
			clickBtn(topFrame, "RightButton")
			eq(#capturedMenuOpts, 5, "G18-F22: Non-undercut row context menu has 5 items (no Jump to MM Cancel)")

			-- Alt+Click still opens Deep Analysis directly
			local deepHits = 0
			app.openDeepAnalysis = function() deepHits = deepHits + 1 end
			_G.IsAltKeyDown = function() return true end
			clickBtn(topFrame, "LeftButton")
			_G.IsAltKeyDown = prevAlt
			eq(deepHits, 1, "G18-F22: Alt+Click preserved to open Deep Analysis directly")

			-- 18F. Tooltip verification: ROI %, Base/d, Exp. Deposit Burn, 2h hint, Comp Ceiling, Sweep & Empirical stats
			local tipLines = {}
			local origAddLine = _G.GameTooltip.AddLine
			local origAddDbl = _G.GameTooltip.AddDoubleLine
			_G.GameTooltip.AddLine = function(self, txt, ...)
				tipLines[#tipLines + 1] = tostring(txt or "")
				if origAddLine then return origAddLine(self, txt, ...) end
			end
			_G.GameTooltip.AddDoubleLine = function(self, l, r, ...)
				tipLines[#tipLines + 1] = tostring(l or "") .. " | " .. tostring(r or "")
				if origAddDbl then return origAddDbl(self, l, r, ...) end
			end
			local richRow = {
				itemID = 10504, name = "Green Lens of Shadow Wrath", quality = 2, effLv = 44,
				catLabel = "Cloth", bracketLabel = "40-49", extensionLabel = "of Shadow Wrath",
				priceTier = 2, targetEvalPrice = 104500, rawAvgSellCopper = 200000,
				isCompCapped = true, compCeilingCopper = 104500, compCeilingSubName = "All SP Sub B", compCeilingAsk = 110000,
				demandScore = 72, baseSalesPerDay = 3.25, baseListed = 4,
				hasLadder = true, sweepExact = true, sweepQty = 2, totalBuyCopper = 105000, totalSellCopper = 490000,
				sweepNetProfit = 356250, maxBuyableRung = 55000, liveCount = 3, competitiveCount = 2,
				empScore = 8, empScoreSource = "item", empEffSettled = 4,
				personalSoldCount60 = 4, personalExpireCount = 0, personalCancelCount = 1,
				personalMedianTtsHours = 12.5, personalRealizedNetProfit = 230000,
				listStatus = "good", listReason = "auto_good",
				depositUnknown = false, vendorSell = 5000, vendorSellSource = "db2", durationHours = 8,
				depPerRelist = 1000, expFailedRelists = 2.0, expDepositBurn = 2000,
				grossMargin = 45000, dmr = 0.044, netProfit = 43000, roiPct = 86.0,
				suggest2hHint = true, hint2hText = "Tip: Switch to 2h duration (dep 2s 50c, DMR 12%, Net 40g)",
				isUndercut = true, undercutInfo = { myBuyout = 90000, marketMin = 50000, undercutBy = 40000 },
			}
			th.showOpportunityTooltip(topFrame, richRow)
			_G.GameTooltip.AddLine = origAddLine
			_G.GameTooltip.AddDoubleLine = origAddDbl
			local allTip = table.concat(tipLines, "\n")
			check(#tipLines <= 18, "G18-F22: 4-block tooltip stays <= 18 lines (got " .. #tipLines .. ")")
			check(allTip:find("Fair Clear:", 1, true) ~= nil and allTip:find("Safe Exit Cap:", 1, true) ~= nil,
				"G18-F22: Tooltip includes M5 Fair Clear vs Safe Exit Cap")
			check(allTip:find("All SP Sub B", 1, true) ~= nil,
				"G18-F22: Tooltip includes substitute name when comp-capped")
			check(allTip:find("Sell Odds:", 1, true) ~= nil and allTip:find("Stop-Loss: 48h or 25% gross dep", 1, true) ~= nil,
				"G18-F22: Tooltip includes Sell Odds & 48h/25% Stop-Loss")
			check(allTip:find("Burn:", 1, true) ~= nil and allTip:find("ROI", 1, true) ~= nil,
				"G18-F22: Tooltip includes Burn & ROI %")
			check(allTip:find("[CompCap]", 1, true) ~= nil and allTip:find("[UC]", 1, true) ~= nil,
				"G18-F22: Tooltip includes [CompCap] & [UC] flags")

			-- 18G. Verify UI renders '-' (never '?' or '>99%') for dmr==nil when grossMargin <= 0 & depositUnknown == false
			oppTbl.setRows({
				{
					itemID = 10025, name = "Zero Margin Mask", quality = 2, effLv = 44, catLabel = "Cloth",
					liveCount = 1, buyCopper = 100000, targetEvalPrice = 90000, priceTier = 2,
					demandScore = 40, empScore = nil, depositUnknown = false, dmr = nil,
					isDepositTrap = false, netProfit = -15000,
				},
			})
			local negFrame = oppTbl.scrollBox._frames and oppTbl.scrollBox._frames[1]
			eq(stripWoWColors(negFrame.cellsByKey.dmr.fs:GetText()), "-",
				"G18-F22: grossMargin<=0 (dmr==nil, depositUnknown==false) renders '-' in DMR cell")
			eq(stripWoWColors(negFrame.cellsByKey.sellOddsPct.fs:GetText()), "-",
				"G18-F22: nil sellOddsPct renders '-' in Odds cell")
			eq(stripWoWColors(negFrame.cellsByKey.liveCount.fs:GetText()), "1?",
				"G18-F22: Browse-only unverified row renders muted '1?' (never '~1')")

			EFUI.ResetFilters()
			_G.AuctionHouseFrame:Hide()
		end)

		Theme.OpenDropDown = prevOpenDD
		if ns.AHCancelEngine then ns.AHCancelEngine.GetVariantUndercutMap = prevCancelMap end
		ns.AHCancelTab = prevCancelTab
		if app.ui and app.ui.toast and prevToast then app.ui.toast.ShowToast = prevToast end
		app.openDeepAnalysis = prevOpenDeep
		ArmoryDB.GetVariantLiveLadder = prevLadderFn
		_G.IsAltKeyDown = prevAlt
		if not ok18 then error(err18, 0) end
	end)
end

---------------------------------------------------------------------------------------------------
-- GROUP 19: Post-Build Regressions (M1 UI Filter Reactivity + Best Margin Sweep KPI; N2 Qty Sweep Sort)
---------------------------------------------------------------------------------------------------
do
	withSyntheticEnv(function()
		local econ = "EF-G19-M1"
		local ts = 1796083200
		local dayNum = math.floor(ts / 86400)
		local prevGetItem = ArmoryData.GetItem
		local prevCraftPool = ArmoryData.GetCraftSuffixPool
		local prevRecipes = ns.RECIPES_BY_OUTPUT
		local prevLadderFn = ArmoryDB.GetVariantLiveLadder

		local ok19, err19 = pcall(function()
			_G.time = function() return ts end
			_G.MerchantMasterDB = {}
			_G.MerchantMasterLedgerDB = {}
			ns.DetectActiveEconomy = function() return econ end
			ns.CurrentEconomyInfo = function() return makeEconInfo(econ) end
			ns.GetLinkVerifiedVendorSell = function(iid)
				if iid == 10504 then return 10000, true, false end
				if iid == 99301 then return 3000, true, false end
				return 6000, true, false
			end
			SniperEngine.GetLinkVerifiedVendorSell = ns.GetLinkVerifiedVendorSell
			ns.GetMultiSourceDemand = function() return { effectiveDailySold = 3.0 } end
			ns.GetItemMarketPrice = function() return 5000, "Mock", 3 end

			local synItems = {
				[99301] = { id = 99301, name = "Glut Ring",       reqLv = 49, ilvl = 54, q = 2, cid = 4, sub = 0, equipLoc = "INVTYPE_FINGER", stats = { sta = 5 } },
				[99302] = { id = 99302, name = "Stocked Bracers", reqLv = 40, ilvl = 45, q = 2, cid = 4, sub = 1, equipLoc = "INVTYPE_WRIST", stats = { int = 8 } },
			}
			local prevBoEGetItem = ns.BoECatalog and ns.BoECatalog.GetItem
			ArmoryData.GetItem = function(id)
				if synItems[id] then return synItems[id] end
				return prevGetItem(id)
			end
			if ns.BoECatalog then
				ns.BoECatalog.GetItem = function(id)
					if synItems[id] then return synItems[id] end
					return prevBoEGetItem and prevBoEGetItem(id) or nil
				end
			end
			ArmoryData.GetCraftSuffixPool = function(id)
				if id == 99301 then return { count = 40 } end
				return prevCraftPool(id)
			end
			ns.RECIPES_BY_OUTPUT = {
				[99301] = { { reagents = { { 1111, 1 } }, numMade = 1, skill = 200 } },
			}
			local prevQLA19 = ns.QueryLiveAH
			ns.QueryLiveAH = function(rid)
				if rid == 1111 then return 1000, { price = 1000, qty = 20, at = ts }, ts end
				return nil
			end
			ns.ComputeSmartCraftCost = function(reagents)
				local rid = reagents and reagents[1] and reagents[1][1]
				if rid == 1111 then return 1000, { { itemID = 1111, unitCost = 1000 } } end
				return nil
			end

			ArmoryDB.Init(_G.MerchantMasterDB)
			Store.Init()
			ArmoryDB.BeginScanSession(econ)
			ArmoryDB.IngestBrowseBatch({
				-- 10504:45:14340 (Head): ladder {50k, 150k, 300k}, hist 350k -> T2 315k -> 2x sweep (+35g) vs 1x (+8.9g)
				{ itemID = 10504, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 14340 }, minPrice = 50000,  totalQuantity = 3 },
				-- 12998 (Shoulders): buy 120k, hist 260k -> T2 234k -> 1x (+10g), drops out when maxBuyCopper lowered to 100k
				{ itemID = 12998, itemKey = { itemID = 12998, itemLevel = 0,  itemSuffix = 0 },     minPrice = 120000, totalQuantity = 1 },
				-- 99301 (Cloak, crafted glut): 40-suffix 10s mats, buy 14k, hist 46k -> T2 39.1k (R=2.79<=3.0)
				{ itemID = 99301, itemKey = { itemID = 99301, itemLevel = 45, itemSuffix = 14340 }, minPrice = 14000,  totalQuantity = 1 },
				{ itemID = 99301, itemKey = { itemID = 99301, itemLevel = 45, itemSuffix = 14341 }, minPrice = 5000,   totalQuantity = 2 },
				-- 99302 (Wrist, oversupplied at maxStock=5): buy 40k, qty 8, hist 100k -> T2 90k (buy/target=0.44 > 0.35)
				{ itemID = 99302, itemKey = { itemID = 99302, itemLevel = 45, itemSuffix = 0 },     minPrice = 40000,  totalQuantity = 8 },
			}, econ)
			ArmoryDB.FinishBrowseScan(econ, false)

			local kSw = ArmoryDB.MakeKey(10504, 45, 14340)
			local kGlut = ArmoryDB.MakeKey(99301, 0, 14340)
			local kStock = ArmoryDB.MakeKey(99302, 0, 0)
			local function seedHist(vKey, med, qty)
				local q = qty or 2
				_G.MerchantMasterDB.armoryVariantHist[econ][vKey] =
					string.format("v1:%d,%d,%d,%d,%d,3;%d,%d,%d,%d,%d,3;%d,%d,%d,%d,%d,3",
						dayNum - 3, med, med, med, q, dayNum - 2, med, med, med, q, dayNum - 1, med, med, med, q)
			end
			seedHist(kSw, 295000, 3)
			seedHist("12998", 290000, 2)
			seedHist(kGlut, 46000, 2)
			seedHist(kStock, 100000, 8)
			ArmoryDB.Init(_G.MerchantMasterDB)
			-- Give kSw, 12998 & 99302 1 personal T1 sale so G19 tests maxBuy / maxStock / hideCraftedGlut KPI reactivity cleanly
			local g19Char = econ .. "-Forever-Flip"
			_G.MerchantMasterDB.chars = { [g19Char] = { name = "Flip", economy = econ } }
			Store.Append({
				char = g19Char, econ = econ, type = "AH_SELL",
				itemID = 10504, qty = 1, unit = 295000, total = 280250,
				time = ts - 86400, extra = { name = "Green Lens of Shadow Wrath", gross = 295000, fee = 14750 },
			})
			Store.Append({
				char = g19Char, econ = econ, type = "AH_SELL",
				itemID = 12998, qty = 1, unit = 260000, total = 247000,
				time = ts - 86400, extra = { name = "Grim Mantle", gross = 260000, fee = 13000 },
			})
			Store.Append({
				char = g19Char, econ = econ, type = "AH_SELL",
				itemID = 99302, qty = 1, unit = 90000, total = 85500,
				time = ts - 86400, extra = { name = "Stocked Bracers", gross = 90000, fee = 4500 },
			})

			ArmoryDB.GetVariantLiveLadder = function(vKey, ek)
				if ek == econ and vKey == kSw then
					return {
						prices = { 50000, 140000, 295000 },
						minC = 50000, totalCount = 3, isComplete = true, capped = false, maxScannedPrice = 295000, fetchedAt = ts,
					}
				elseif ek == econ and vKey == kStock then
					return {
						prices = { 40000, 90000, 91000, 91000, 91000, 91000, 91000, 91000 },
						minC = 40000, totalCount = 8, isComplete = true, capped = false, maxScannedPrice = 91000, fetchedAt = ts,
					}
				end
				return nil
			end

			if app.ui and app.ui.searchBox and app.ui.searchBox.SetText then
				app.ui.searchBox:SetText("")
			end
			EFE.Invalidate()
			EFUI.Invalidate()
			app.setTab("equip_flipper")
			EFUI.ResetFilters()
			EFUI.SetSubView("opportunities")
			EFUI.Refresh(app.buildEquipFlipperContext({ econInfo = makeEconInfo(econ) }))

			local th = EFUI._test
			local ds0 = th.state.dataset
			check(ds0 ~= nil, "G19-M1: Initial dataset built")
			local rSw0 = ds0.rowsByKey[kSw]
			local r12998 = ds0.rowsByKey["12998"]
			local rGlut0 = ds0.rowsByKey[kGlut]
			local rStock0 = ds0.rowsByKey[kStock]
			eq(rSw0.sweepQty, 2, "G19-M1: At maxBuy=50g, kSw sweepQty == 2")
			eq(rSw0.totalBuyCopper, 190000, "G19-M1: At maxBuy=50g, kSw totalBuyCopper == 190000 (19g)")
			eq(rSw0.maxBuyableRung, 140000, "G19-M1: At maxBuy=50g, kSw maxBuyableRung == 140000 (14g)")
			eq(rGlut0.isCraftedGlut, true, "G19-M1: 99301 flagged isCraftedGlut == true")
			eq(rStock0.isOversupplied, true, "G19-M1: 99302 flagged isOversupplied == true at maxStock=5")
			eq(th.kpiCards.readyFlips.valueFs:GetText(), "2", "G19-M1: Initial KPI Ready Flips == 2 (kSw + 12998)")

			-- (c) Best Margin KPI uses single-unit netProfit when sweepMode=false and sweepNetProfit when sweepMode=true; never mislabels as 'Top Ready ROI'
			check(r12998.netProfit > rSw0.netProfit and rSw0.sweepNetProfit > r12998.netProfit,
				"G19-M1: Fixture confirms 12998 single-unit net > kSw single-unit net while kSw sweepNetProfit leads")
			local bestSubTextSingle = stripWoWColors(th.kpiCards.bestMargin.subFs:GetText())
			check(bestSubTextSingle:find("Top Ready ROI", 1, true) == nil
				and (bestSubTextSingle:find("Best Verified ROI:", 1, true) ~= nil or bestSubTextSingle:find("Med Ready ROI:", 1, true) ~= nil),
				"G19-M1/P3: Best Margin KPI never mislabels as 'Top Ready ROI' (got " .. tostring(bestSubTextSingle) .. ")")
			EFUI.SetFilterOption("sweepMode", true)
			local bestValText0 = stripWoWColors(th.kpiCards.bestMargin.valueFs:GetText())
			local bestSubText0 = stripWoWColors(th.kpiCards.bestMargin.subFs:GetText())
			check(bestValText0:find("15g", 1, true) ~= nil or bestValText0:find("16g", 1, true) ~= nil or bestValText0:find("17g", 1, true) ~= nil or bestValText0:find("18g", 1, true) ~= nil or bestValText0:find("19g", 1, true) ~= nil or bestValText0:find("20g", 1, true) ~= nil,
				"G19-M1: Best Margin KPI in sweepMode=true uses kSw sweepNetProfit (got " .. tostring(bestValText0) .. ")")
			check(bestSubText0:find("Best Verified ROI:", 1, true) ~= nil or bestSubText0:find("Med Ready ROI:", 1, true) ~= nil,
				"G19-M1: Best Margin subtext in sweepMode uses honest Verified/Med ROI label (got " .. tostring(bestSubText0) .. ")")
			EFUI.SetFilterOption("sweepMode", false)

			-- (a) Lowering maxBuyCopper to 100000 (10g) via SetFilterOption updates view in memory without full rebuild & shrinks sweepQty / totalBuyCopper / Ready Flips KPI
			EFUI.SetFilterOption("maxBuyCopper", 100000)
			local dsLow = th.state.dataset
			check(dsLow ~= nil and dsLow == ds0, "G19-M1: SetFilterOption('maxBuyCopper', 100000) updates dataset in memory without full rebuild")
			check(tostring(th.state._activeBuildSig or ""):find("100000", 1, true) == nil,
				"G19-M1: S._activeBuildSig keys on economy only")
			local rSwLow = dsLow.rowsByKey[kSw]
			eq(rSwLow.sweepQty, 1, "G19-M1: Lowering maxBuyCopper to 10g shrinks kSw sweepQty 2 -> 1")
			eq(rSwLow.totalBuyCopper, 50000, "G19-M1: Lowering maxBuyCopper to 10g shrinks kSw totalBuyCopper 19g -> 5g")
			ns.QueryLiveAH = prevQLA19
			eq(rSwLow.maxBuyableRung, 50000, "G19-M1: Lowering maxBuyCopper to 10g shrinks kSw maxBuyableRung 14g -> 5g")
			eq(th.kpiCards.readyFlips.valueFs:GetText(), "1",
				"G19-M1: Lowering maxBuyCopper to 10g updates KPI Ready Flips 2 -> 1 (12998 excluded)")
			local bestValTextLow = stripWoWColors(th.kpiCards.bestMargin.valueFs:GetText())
			local bestSubTextLow = stripWoWColors(th.kpiCards.bestMargin.subFs:GetText())
			check(bestValTextLow:find("5g", 1, true) ~= nil or bestValTextLow:find("6g", 1, true) ~= nil or bestValTextLow:find("7g", 1, true) ~= nil or bestValTextLow:find("8g", 1, true) ~= nil,
				"G19-M1: Best Margin KPI updates after sweep shrinks to 1x (got " .. tostring(bestValTextLow) .. ")")
			check(bestSubTextLow:find("Top Ready ROI", 1, true) == nil
				and (bestSubTextLow:find("Best Verified ROI:", 1, true) ~= nil or bestSubTextLow:find("Med Ready ROI:", 1, true) ~= nil),
				"G19-M1/P3: Best Margin subtext stays honest after sweep shrinks to 1x (got " .. tostring(bestSubTextLow) .. ")")

			-- Restore maxBuyCopper to 500000 and verify (b) hideCraftedGlut & maxStock rebuild & update KPI strip
			EFUI.SetFilterOption("maxBuyCopper", 500000)
			eq(th.kpiCards.readyFlips.valueFs:GetText(), "2", "G19-M1: Restoring maxBuyCopper=50g restores KPI Ready Flips == 2")

			EFUI.SetFilterOption("hideCraftedGlut", false)
			check(th.state.dataset == ds0, "G19-M1: hideCraftedGlut toggle keeps dataset object without rebuild")
			eq(th.kpiCards.readyFlips.valueFs:GetText(), "3",
				"G19-M1: SetFilterOption('hideCraftedGlut', false) updates view in memory and updates KPI Ready Flips 2 -> 3")

			EFUI.SetFilterOption("maxStock", 10)
			eq(th.kpiCards.readyFlips.valueFs:GetText(), "4",
				"G19-M1: SetFilterOption('maxStock', 10) rebuilds dataset and updates KPI Ready Flips 3 -> 4")

			EFUI.SetFilterOption("maxStock", 5)
			eq(th.kpiCards.readyFlips.valueFs:GetText(), "3",
				"G19-M1: Lowering maxStock back to 5 updates KPI Ready Flips 4 -> 3")

			EFUI.SetFilterOption("hideCraftedGlut", true)
			eq(th.kpiCards.readyFlips.valueFs:GetText(), "2",
				"G19-M1: Re-enabling hideCraftedGlut updates KPI Ready Flips 3 -> 2")

			-- N2: Sweep View Qty (liveCount) column sorts by sweepQty when sweepMode == true vs liveCount when sweepMode == false
			local dsSort = th.state.dataset
			local normQtyRows = EFE.FilterAndSortOpportunities(dsSort, {
				maxBuyCopper = 500000, minProfitCopper = 0, minRoiPct = 0,
				hideDepositTraps = false, hideCraftedGlut = false, maxStock = 0, sweepMode = false,
			}, { col = "liveCount", asc = false })
			eq(normQtyRows[1].variantKey, kStock,
				"G19-N2: Normal mode Qty sort ranks liveCount=8 (99302) above liveCount=3 (kSw)")
			local sweepQtyRows = EFE.FilterAndSortOpportunities(dsSort, {
				maxBuyCopper = 500000, minProfitCopper = 0, minRoiPct = 0,
				hideDepositTraps = false, hideCraftedGlut = false, maxStock = 0, sweepMode = true,
			}, { col = "liveCount", asc = false })
			eq(sweepQtyRows[1].variantKey, kSw,
				"G19-N2: Sweep View Qty sort remaps liveCount -> sweepQty and ranks sweepQty=2 (kSw) above sweepQty=1 (99302)")

			EFUI.ResetFilters()
		end)

		ArmoryData.GetItem = prevGetItem
		ArmoryData.GetCraftSuffixPool = prevCraftPool
		ns.RECIPES_BY_OUTPUT = prevRecipes
		ArmoryDB.GetVariantLiveLadder = prevLadderFn
		if not ok19 then error(err19, 0) end
	end)
end

---------------------------------------------------------------------------------------------------
-- GROUP 20: BoECatalog Decoupling, Zero UI Rebuilds, q < 2 Gate & History Fast-Path
---------------------------------------------------------------------------------------------------
do
	-- 20A, 20B, 20C inside isolated synthetic environment
	withSyntheticEnv(function()
		local econ = "EF-G20-Econ"
		local ts = 1700006400 -- 19676 * 86400
		local dayNum = math.floor(ts / 86400)
		local db = {
			ahPrices = { [econ] = { _scannedAt = ts } },
			armoryMinPrices = {},
			armoryMeta = {},
			armoryVariantHist = { [econ] = {} },
			armoryWishlist = {},
			equipFlipperPrefs = {},
			equipFlipperLists = {},
			equipFlipperTests = {},
			equipFlipperReconciledEids = {},
		}
		_G.MerchantMasterDB = db
		_G.MerchantMasterLedgerDB = { transactions = {} }
		_G.time = function() return ts end
		ns.DetectActiveEconomy = function() return econ end
		ns.CurrentEconomyInfo = function() return makeEconInfo(econ) end
		Store.Init()
		ArmoryDB.Init(db)
		ns.GetLinkVerifiedVendorSell = function() return 1800, false, false end
		SniperEngine.GetLinkVerifiedVendorSell = ns.GetLinkVerifiedVendorSell
		ns.GetMultiSourceDemand = function(itemID)
			return { demandScore = 70, salesPerDay = 2.5, confidence = 85 }
		end
		ns.ComputeSmartCraftCost = function() return { craftCost = 500000, profit = -100000 } end

		local kBase = ArmoryDB.MakeKey(10025, 0, 0)
		local kShad = ArmoryDB.MakeKey(10504, 45, 14341)
		ArmoryDB.BeginScanSession(econ)
		ArmoryDB.IngestBrowseBatch({
			{ itemID = 10025, itemKey = { itemID = 10025, itemLevel = 0, itemSuffix = 0 }, minPrice = 45000, totalQuantity = 2 },
			{ itemID = 10504, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 14341 }, minPrice = 50000, totalQuantity = 2 },
		}, econ)
		ArmoryDB.FinishBrowseScan(econ, false)
		db.armoryVariantHist[econ][kBase] = string.format(
			"v1:%d,120000,120000,120000,2,3;%d,120000,120000,120000,2,3;%d,120000,120000,120000,2,3",
			dayNum - 3, dayNum - 2, dayNum - 1
		)
		db.armoryVariantHist[econ][kShad] = string.format(
			"v1:%d,160000,160000,160000,2,3;%d,160000,160000,160000,2,3;%d,160000,160000,160000,2,3",
			dayNum - 3, dayNum - 2, dayNum - 1
		)
		ArmoryDB.Init(db)

		-- 20A: BoECatalog Decoupling (ArmoryData.IsLoaded() == false & ArmoryData.EnsureLoaded never called)
		check(type(ns.BoECatalog) == "table" and ns.BoECatalog.EnsureLoaded() == true,
			"G20-A: ns.BoECatalog loads independently")
		check(ns.BoECatalog.GetItem(10025) ~= nil and ns.BoECatalog.GetItem(10504) ~= nil,
			"G20-A: BoECatalog contains real BoEs 10025 and 10504")
		local prevADIsLoaded = ArmoryData.IsLoaded
		local prevADEnsure = ArmoryData.EnsureLoaded
		local ensureCalls = 0
		ArmoryData.IsLoaded = function() return false end
		ArmoryData.EnsureLoaded = function()
			ensureCalls = ensureCalls + 1
			error("ArmoryData.EnsureLoaded must not be called by Equipment Flipper")
		end
		EFE.Invalidate()
		local okBuild, ds20 = pcall(function()
			return EFE.BuildDataset({ econKey = econ, forceRebuild = true })
		end)
		ArmoryData.IsLoaded = prevADIsLoaded
		ArmoryData.EnsureLoaded = prevADEnsure
		check(okBuild and ds20 ~= nil, "G20-A: EFE.BuildDataset succeeds with ArmoryData unloaded: " .. tostring(ds20))
		eq(ensureCalls, 0, "G20-A: Zero ArmoryData.EnsureLoaded calls during Equipment Flipper build")
		local r10025 = ds20.rowsByKey[kBase]
		local r10504 = ds20.rowsByKey[kShad]
		check(r10025 ~= nil and r10025.category ~= nil and r10025.levelBracket ~= nil and (r10025.vendorSell or 0) > 0,
			"G20-A: BoECatalog provides category/bracket/vendorSell for 10025")
		check(r10504 ~= nil and (r10504.demandScore or 0) > 0,
			"G20-A: BoECatalog static demand populates 10504:14340 without ArmoryData")
		eq(r10504.tooltipLines, nil, "G20-A: Pass 5 skips eager tooltip allocation at build time")
		local lazyLines = EFE.GetPriceTooltipLines(r10504)
		check(type(lazyLines) == "table" and #lazyLines >= 1,
			"G20-A: EFE.GetPriceTooltipLines lazily computes tooltip lines on demand")

		-- 20B: Zero UI Rebuilds across filter EditBox, header sort, global search, list tag, test CRUD, and reset
		if app.ui and app.ui.searchBox and app.ui.searchBox.SetText then
			app.ui.searchBox:SetText("")
		end
		EFE.Invalidate()
		EFUI.Invalidate()
		app.setTab("equip_flipper")
		EFUI.SetSubView("opportunities")
		EFUI.ResetFilters()
		EFUI.SetFilterOption("hideCraftedGlut", false)
		EFUI.SetFilterOption("minProfitCopper", 0)
		EFUI.SetFilterOption("minRoiPct", 0)
		EFUI.Refresh(app.buildEquipFlipperContext({ econInfo = makeEconInfo(econ) }))

		local th = EFUI._test
		local ds0 = th.state.dataset
		check(ds0 ~= nil, "G20-B: Warm dataset established before interactive mutations")
		local prevBuild = EFE.BuildDataset
		local prevBuildAsync = EFE.BuildDatasetAsync
		local buildCount = 0
		EFE.BuildDataset = function(...)
			buildCount = buildCount + 1
			return prevBuild(...)
		end
		EFE.BuildDatasetAsync = function(...)
			buildCount = buildCount + 1
			return prevBuildAsync(...)
		end

		local okUi20, errUi20 = pcall(function()
			-- 1) Filter EditBox focus-loss (maxBuyBox -> 4g 80s keeps 10025 at 45000, filters 10504 at 50000; then 500g restores both)
			th.maxBuyBox:SetText("4g 80s")
			th.maxBuyBox:GetScript("OnEditFocusLost")(th.maxBuyBox)
			eq(th.state.filters.maxBuyCopper, 48000, "G20-B: maxBuyBox OnEditFocusLost updates maxBuyCopper")
			eq(#EFUI.GetDisplayedRows("opportunities"), 1, "G20-B: maxBuyCopper=4g80s filters displayed rows to 1")
			check(th.state.dataset == ds0, "G20-B: EditBox filter change keeps ds0 in memory")
			th.maxBuyBox:SetText("500g")
			th.maxBuyBox:GetScript("OnEditFocusLost")(th.maxBuyBox)
			eq(#EFUI.GetDisplayedRows("opportunities"), 2, "G20-B: maxBuyCopper=500g restores 2 displayed rows")

			-- 2) Min Ask header sort toggle twice
			local hMinAsk = th.oppTable and th.oppTable.headerBtnsByKey and th.oppTable.headerBtnsByKey.buyCopper
			check(hMinAsk ~= nil, "G20-B: oppTable exposes Min Ask header button")
			clickBtn(hMinAsk)
			local dir1 = th.state.sortByView.opportunities.asc
			local sortRows1 = EFUI.GetDisplayedRows("opportunities")
			eq(th.state.sortByView.opportunities.col, "buyCopper", "G20-B: Min Ask click selects buyCopper sort")
			eq(#sortRows1, 2, "G20-B: Sorted view has 2 rows")
			if dir1 then
				check(sortRows1[1].buyCopper <= sortRows1[2].buyCopper, "G20-B: Ascending Min Ask puts 45k first")
			else
				check(sortRows1[1].buyCopper >= sortRows1[2].buyCopper, "G20-B: Descending Min Ask puts 50k first")
			end
			clickBtn(hMinAsk)
			local dir2 = th.state.sortByView.opportunities.asc
			local sortRows2 = EFUI.GetDisplayedRows("opportunities")
			eq(dir2, not dir1, "G20-B: Second Min Ask click reverses sort direction")
			if dir2 then
				check(sortRows2[1].buyCopper <= sortRows2[2].buyCopper, "G20-B: Flipped Min Ask order is ascending")
			else
				check(sortRows2[1].buyCopper >= sortRows2[2].buyCopper, "G20-B: Flipped Min Ask order is descending")
			end

			-- 3) Global search
			EFUI.ApplyExternalSearch("green lens")
			local searchRows = EFUI.GetDisplayedRows("opportunities")
			eq(#searchRows, 1, "G20-B: External search narrows displayed rows to 1")
			EFUI.ApplyExternalSearch("")
			eq(#EFUI.GetDisplayedRows("opportunities"), 2, "G20-B: Clearing search restores 2 rows")

			-- 4) Good / Bad list status toggles
			local rowA = ds0.rowsByKey[kBase]
			EFUI.SetRowListStatus(rowA, "good")
			eq(ds0.rowsByKey[kBase].listStatus, "good", "G20-B: SetRowListStatus('good') patches row in place")
			EFUI.SetRowListStatus(rowA, "bad")
			eq(ds0.rowsByKey[kBase].listStatus, "bad", "G20-B: SetRowListStatus('bad') patches row in place")
			EFUI.SetRowListStatus(rowA, nil)
			eq(ds0.rowsByKey[kBase].listStatus, nil, "G20-B: SetRowListStatus(nil) clears row status in place")

			-- 5) Market Test start / stop / remove via UI actions
			local tRec20, tErr20 = EFUI.StartTestFromRow(rowA, { buyCopper = 45000, targetCopper = 150000 })
			check(tRec20 ~= nil and tErr20 == nil, "G20-B: StartTestFromRow starts test cleanly")
			EFUI.SetSubView("tests")
			eq(#EFUI.GetDisplayedRows("tests"), 1, "G20-B: Tests view displays 1 active test")
			local tf = th.testsTable and th.testsTable.scrollBox and th.testsTable.scrollBox._frames and th.testsTable.scrollBox._frames[1]
			check(tf ~= nil and tf.cellsByKey and tf.cellsByKey.actions and tf.cellsByKey.actions.stopBtn ~= nil,
				"G20-B: Tests table row exposes Stop button")
			clickBtn(tf.cellsByKey.actions.stopBtn)
			eq(tRec20.status, "stopped", "G20-B: Clicking Stop updates test status without rebuild")
			clickBtn(tf.cellsByKey.actions.removeBtn)
			eq(#EFUI.GetDisplayedRows("tests"), 0, "G20-B: Clicking Remove deletes test record cleanly")
			EFUI.SetSubView("opportunities")

			-- 6) ResetFilters
			EFUI.ResetFilters()
			check(th.state.dataset == ds0, "G20-B: ResetFilters preserves ds0 object")
		end)

		EFE.BuildDataset = prevBuild
		EFE.BuildDatasetAsync = prevBuildAsync
		if not okUi20 then error(errUi20, 0) end
		eq(buildCount, 0, "G20-B: Zero full dataset rebuilds across all interactive UI mutations")
		check(th.state.dataset == ds0, "G20-B: Dataset pointer remains identical after all UI mutations")

		-- 20C: Quality Gate (q < 2 rejected in Engine & BoECatalog)
		eq(EFE.GetCategory(10025, nil, nil, 0), nil, "G20-C: EFE.GetCategory rejects Poor (q=0)")
		eq(EFE.GetCategory(10025, nil, nil, 1), nil, "G20-C: EFE.GetCategory rejects Common (q=1)")
		eq(ns.BoECatalog.GetItem(1411), nil, "G20-C: BoECatalog rejects Poor item 1411")
		eq(ns.BoECatalog.GetItem(2302), nil, "G20-C: BoECatalog rejects Common item 2302")
	end)

	-- 20D: ArmoryDB Trailing-Day History Fast-Path Parity (same-day merge, next-day append, 21->22 prune, out-of-order fallback)
	withSyntheticEnv(function()
		local hEcon = "EF-G20-Hist"
		local hDB = { ahPrices = {}, armoryMinPrices = {}, armoryMeta = {}, armoryVariantHist = {}, armoryWishlist = {} }
		_G.MerchantMasterDB = hDB
		ns.DetectActiveEconomy = function() return hEcon end
		ArmoryDB.Init(hDB)
		local day0Ts = 19676 * 86400
		local k10025Key = { itemID = 10025, itemLevel = 0, itemSuffix = 0 }
		local function scanAt(tsVal, minP, qty)
			_G.time = function() return tsVal end
			ArmoryDB.BeginScanSession(hEcon)
			ArmoryDB.IngestBrowseBatch({
				{ itemID = 10025, itemKey = k10025Key, minPrice = minP, totalQuantity = qty },
			}, hEcon)
			ArmoryDB.FinishBrowseScan(hEcon, false)
		end

		-- Same-day merge on day0
		scanAt(day0Ts, 90000, 2)
		scanAt(day0Ts + 3600, 80000, 5)
		local hSame = ArmoryDB.GetVariantHistory("10025", hEcon)
		check(hSame and hSame.days and #hSame.days == 1 and hSame.latest.minC == 80000 and hSame.latest.count == 5,
			"G20-D: Same-day trailing merge updates minC/count without duplicating day entry")

		-- Next-day append through day 20 (21 total days), then day 21 prunes oldest (22nd -> 21 kept)
		for d = 1, 20 do
			scanAt(day0Ts + d * 86400, 80000 + d * 100, 3)
		end
		local h21 = ArmoryDB.GetVariantHistory("10025", hEcon)
		check(h21 and h21.days and #h21.days == 21 and h21.days[1].day == 19676 and h21.days[21].day == 19676 + 20,
			"G20-D: Sequential 21-day fast path appends days in order without losing oldest")

		scanAt(day0Ts + 21 * 86400, 95000, 4)
		local h22 = ArmoryDB.GetVariantHistory("10025", hEcon)
		check(h22 and h22.days and #h22.days == 21 and h22.days[1].day == 19677 and h22.days[21].day == 19676 + 21,
			"G20-D: 22nd day prunes oldest day and keeps latest 21 days in fast path")

		-- Out-of-order day insertion (seed days 19680 & 19682, scan day 19681)
		hDB.armoryVariantHist[hEcon]["10025"] = "v1:19680,50000,0,0,1,2;19682,60000,0,0,1,2"
		scanAt(19681 * 86400, 55000, 2)
		local hOut = ArmoryDB.GetVariantHistory("10025", hEcon)
		check(hOut and hOut.days and #hOut.days == 3
			and hOut.days[1].day == 19680 and hOut.days[2].day == 19681 and hOut.days[3].day == 19682,
			"G20-D: Out-of-order day falls back to sorted merge preserving strict ascending day order")
	end)

	-- 20E: Cluster 2 Cold/Warm Parity (ArmoryDB :0: vs :ilvl:, liveMinC=buyCopper, cacheKey load flags)
	--      + Cluster 3 Comp Ceiling cross-bracket +-4 pooling & self-auction subtraction
	withSyntheticEnv(function()
		local econ = "EF-C23-Parity"
		local dayNum = 19710
		local tsNow = dayNum * 86400
		local prevLDB = _G.MerchantMasterLedgerDB
		local prevADIsLoaded = ArmoryData.IsLoaded
		local prevADEnsure = ArmoryData.EnsureLoaded
		local prevADGetItem = ArmoryData.GetItem
		local prevBC = ns.BoECatalog

		local adLoaded = false
		local ensureCalls = 0
		local synItems = {
			-- Stale :0: vs fresh :55: target @ lv 49 ("40_49")
			[99301] = { id = 99301, name = "Councillor's Sash of Healing", reqLv = 49, ilvl = 55, q = 2, cid = 4, sub = 1, equipLoc = "INVTYPE_WAIST", stats = { heal = 22 } },
			-- Cross-bracket lv 51 ("50_59") cheap substitutes within effLv + 2 <= 4 -> MUST cap 99301!
			[99302] = { id = 99302, name = "Lv51 Healing Sash A", reqLv = 51, ilvl = 56, q = 2, cid = 4, sub = 1, equipLoc = "INVTYPE_WAIST", stats = { heal = 24 } },
			[99303] = { id = 99303, name = "Lv51 Healing Sash B", reqLv = 51, ilvl = 56, q = 2, cid = 4, sub = 1, equipLoc = "INVTYPE_WAIST", stats = { heal = 24 } },
			-- Lv 55 ("50_59") too far (|55 - 49| = 6 > 4) -> MUST NOT cap 99301 even if ultra cheap
			[99304] = { id = 99304, name = "Lv55 Healing Sash Far", reqLv = 55, ilvl = 60, q = 2, cid = 4, sub = 1, equipLoc = "INVTYPE_WAIST", stats = { heal = 30 } },
			-- Self-auction test item in lv 45 shoulder ("40_49")
			[99310] = { id = 99310, name = "Dervish Spaulders of Nature's Wrath", reqLv = 45, ilvl = 50, q = 2, cid = 4, sub = 2, equipLoc = "INVTYPE_SHOULDER", stats = { nature = 20 } },
			-- Own duplicate substitute item: 2 copies on AH owned by self -> MUST NOT self-cap 99310
			[99311] = { id = 99311, name = "Own Cheap Shoulder", reqLv = 45, ilvl = 50, q = 2, cid = 4, sub = 2, equipLoc = "INVTYPE_SHOULDER", stats = { nature = 22 } },
			-- Competitor item (1 own + 2 competitors = 3 total -> 2 competitor left -> STILL caps!)
			[99312] = { id = 99312, name = "Comp Shoulder Mix", reqLv = 45, ilvl = 50, q = 2, cid = 4, sub = 2, equipLoc = "INVTYPE_SHOULDER", stats = { nature = 22 } },
		}

		_G.time = function() return tsNow end
		ArmoryData.IsLoaded = function() return adLoaded end
		ArmoryData.EnsureLoaded = function()
			ensureCalls = ensureCalls + 1
			adLoaded = true
			return true
		end
		ArmoryData.GetItem = function(id)
			if synItems[id] then return synItems[id] end
			return prevADGetItem(id)
		end
		ns.BoECatalog = {
			IsLoaded = function() return true end,
			GetBaseItemLevel = function(id) return synItems[id] and synItems[id].ilvl or nil end,
			GetItem = function(id) return synItems[id] end,
			GetItemIfLoaded = function(id) return synItems[id] end,
		}

		local charKey = econ .. "-Forever-TestFlip"
		_G.MerchantMasterDB = {
			ahPrices = {},
			armoryMinPrices = {
				[econ] = {
					["99301:0:0"] = "990000:1:" .. tostring(dayNum - 5),
					["99301:55:0"] = "30000:9:" .. tostring(dayNum),
					["99302:0:0"] = "80000:10:" .. tostring(dayNum),
					["99303:56:0"] = "90000:10:" .. tostring(dayNum),
					["99304:60:0"] = "10000:10:" .. tostring(dayNum),
					["99310:50:0"] = "25000:10:" .. tostring(dayNum),
					["99311:50:0"] = "40000:10:" .. tostring(dayNum),
					["99312:50:0"] = "60000:10:" .. tostring(dayNum),
				},
			},
			armoryMeta = { [econ] = { lastScanAt = tsNow, isPartial = false, completeSeq = 10 } },
			armoryVariantHist = {
				[econ] = {
					["99301:0:0"] = string.format("v1:%d,990000,0,0,2,2", dayNum - 5),
					["99301:55:0"] = string.format("v1:%d,400000,0,0,2,2;%d,400000,0,0,2,2", dayNum - 2, dayNum - 1),
					["99310:50:0"] = string.format("v1:%d,120000,0,0,2,2;%d,120000,0,0,2,2;%d,120000,0,0,2,2", dayNum - 3, dayNum - 2, dayNum - 1),
				},
			},
			armoryWishlist = {},
		}
		_G.MerchantMasterLedgerDB = {
			inventory = { [charKey] = { econ = econ } },
			ownedAuctions = {
				[charKey] = {
					byAuctionID = {
						[601] = { itemID = 99311, suffixID = 0, qty = 2, status = 0 }, -- all 2 of 99311 are own!
						[602] = { itemID = 99312, suffixID = 0, qty = 1, status = 0 }, -- only 1 of 3 is own (need 2+ live)
					},
				},
			},
		}
		-- Seed live counts >=2 on 99304 (far lv55), 99311 (all 2 owned by self), 99312 (3 total, 1 own + 2 comp -> still caps!)
		ArmoryDB.Init(_G.MerchantMasterDB)
		Store.Init()
		ns.DetectActiveEconomy = function() return econ end

		-- Phase 1: Seed Browse (99301..99311) without 99312 -> 2 own copies of 99311 must NOT self-cap 99310!
		ArmoryDB.BeginScanSession(econ)
		ArmoryDB.IngestBrowseBatch({
			{ itemID = 99301, itemKey = { itemID = 99301, itemLevel = 55, itemSuffix = 0 }, minPrice = 30000, totalQuantity = 1 },
			{ itemID = 99302, itemKey = { itemID = 99302, itemLevel = 56, itemSuffix = 0 }, minPrice = 80000, totalQuantity = 1 },
			{ itemID = 99303, itemKey = { itemID = 99303, itemLevel = 56, itemSuffix = 0 }, minPrice = 90000, totalQuantity = 1 },
			{ itemID = 99304, itemKey = { itemID = 99304, itemLevel = 60, itemSuffix = 0 }, minPrice = 10000, totalQuantity = 2 },
			{ itemID = 99310, itemKey = { itemID = 99310, itemLevel = 50, itemSuffix = 0 }, minPrice = 25000, totalQuantity = 1 },
			{ itemID = 99311, itemKey = { itemID = 99311, itemLevel = 50, itemSuffix = 0 }, minPrice = 40000, totalQuantity = 2 },
		}, econ)
		ArmoryDB.FinishBrowseScan(econ, false)
		_G.MerchantMasterDB.armoryVariantHist[econ]["99311"] = string.format("v1:%d,40000,45000,45000,2,3", dayNum)

		EFE.Invalidate()
		local dsCold = EFE.BuildDataset({ econKey = econ, forceRebuild = false })
		eq(ensureCalls, 0, "C2-20E: Cold BuildDataset calls ArmoryData.EnsureLoaded 0 times")
		local rSashCold = dsCold.rowsByKey[ArmoryDB.MakeKey(99301, 55, 0)]
		local rDervCold = dsCold.rowsByKey[ArmoryDB.MakeKey(99310, 50, 0)]
		check(rSashCold and rSashCold.priceTier == 2 and rSashCold.liveMinC == rSashCold.buyCopper and rSashCold.buyCopper == 30000,
			"C2-20E: Cold Councillor's Sash resolves coalesced T2 history and keeps liveMinC == buyCopper")
		local r9302 = dsCold.rowsByKey[ArmoryDB.MakeKey(99302, 56, 0)]
		local r9303 = dsCold.rowsByKey[ArmoryDB.MakeKey(99303, 56, 0)]
		check(rSashCold.isCompCapped == true, string.format(
			"C3-20E: Lv49 Councillor's Sash sees cross-bracket Lv51 Comp Ceiling (got cap=%s cc=%s tgt=%s lv=%s brk=%s slot=%s r2=%s/%s/%s r3=%s/%s/%s)",
			tostring(rSashCold.isCompCapped), tostring(rSashCold.compCeilingCopper), tostring(rSashCold.targetEvalPrice),
			tostring(rSashCold.effLv), tostring(rSashCold.levelBracket), tostring(rSashCold.compSlot),
			tostring(r9302 and r9302.effLv), tostring(r9302 and r9302.levelBracket), tostring(r9302 and r9302.compSlot),
			tostring(r9303 and r9303.effLv), tostring(r9303 and r9303.levelBracket), tostring(r9303 and r9303.compSlot)))
		eq(rSashCold.compCeilingCopper, math.floor(90000 * 0.95), "C3-20E: Lv49 cross-bracket Comp Ceiling equals floor(90000 * 0.95)")
		check(rDervCold ~= nil and rDervCold.isCompCapped ~= true,
			"C3-20E: 2 own active auctions for substitute 99311 do NOT self-cap 99310")

		-- Phase 2: Add live 99312 (3 total, 1 own + 2 competitors -> 2 competitor units remaining -> STILL caps!)
		local curSeq = (_G.MerchantMasterDB.armoryMeta[econ] and _G.MerchantMasterDB.armoryMeta[econ].completeSeq) or 11
		_G.MerchantMasterDB.armoryMinPrices[econ]["99312"] = string.format("60000:%d:%d", curSeq, dayNum)
		_G.MerchantMasterDB.armoryVariantHist[econ]["99312"] = string.format("v1:%d,60000,65000,65000,3,3", dayNum)
		ArmoryDB.Init(_G.MerchantMasterDB)
		EFE.Invalidate()
		local dsCold2 = EFE.BuildDataset({ econKey = econ, forceRebuild = true })
		local rDervWithComp = dsCold2.rowsByKey[ArmoryDB.MakeKey(99310, 50, 0)]
		check(rDervWithComp and rDervWithComp.isCompCapped == true and rDervWithComp.compCeilingCopper == math.floor(60000 * 0.95),
			"C3-20E: 1 own + 2 competitor copies still retain 2 competitor depth and apply Comp Ceiling")

		-- Phase 3: Same-state BuildDataset hits cache (rowsByKey preserved); switching ArmoryData.IsLoaded false -> true invalidates cacheKey & rebuilds
		local dsColdHit = EFE.BuildDataset({ econKey = econ, forceRebuild = false })
		check(dsColdHit.rowsByKey == dsCold2.rowsByKey,
			"C2-20E: Same-state BuildDataset reuses cached dataset")
		local rSashCold2 = dsCold2.rowsByKey[ArmoryDB.MakeKey(99301, 55, 0)]
		adLoaded = true
		local dsWarm = EFE.BuildDataset({ econKey = econ, forceRebuild = false })
		check(dsWarm.rowsByKey ~= dsCold2.rowsByKey,
			"C2-20E: cacheKey invalidates and rebuilds when ArmoryData.IsLoaded transitions false -> true")
		local rSashWarm = dsWarm.rowsByKey[ArmoryDB.MakeKey(99301, 55, 0)]
		eq(rSashWarm.priceTier, rSashCold2.priceTier, "C2-20E: Warm vs Cold priceTier parity exact")
		eq(rSashWarm.buyCopper, rSashCold2.buyCopper, "C2-20E: Warm vs Cold buyCopper parity exact")
		eq(rSashWarm.avgSellCopper, rSashCold2.avgSellCopper, "C2-20E: Warm vs Cold avgSellCopper parity exact")
		eq(rSashWarm.compCeilingCopper, rSashCold2.compCeilingCopper, "C2-20E: Warm vs Cold compCeilingCopper parity exact")

		_G.MerchantMasterLedgerDB = prevLDB
		Store.Init()
		ArmoryData.IsLoaded = prevADIsLoaded
		ArmoryData.EnsureLoaded = prevADEnsure
		ArmoryData.GetItem = prevADGetItem
		ns.BoECatalog = prevBC
	end)
end

---------------------------------------------------------------------------------------------------
-- GROUP 21: Wave 2 S5 Regressions (P0-1, P0-5, P1 AVF/Glut/Medians/Sweep, M5_dual_gate, calDemand)
---------------------------------------------------------------------------------------------------
do
	local function getEfeUpval(fn, name)
		for i = 1, 60 do
			local n, v = debug.getupvalue(fn, i)
			if not n then break end
			if n == name then return v end
		end
		return nil
	end
	local efeH = getEfeUpval(EFE.BuildDataset, "H")
	local efeC = getEfeUpval(EFE.ApplyViewFilters, "C")
	check(efeH ~= nil and efeC ~= nil, "G21: Located EFE internal H/C tables")

	-- 21A. Strategy defaults & complete SELL_PRICE_MEDIANS coverage
	eq(EFE.DEFAULTS.durationHours, 8, "G21: Default durationHours == 8")
	eq(EFE.DEFAULTS.dmrTrapThreshold, 0.35, "G21: Default dmrTrapThreshold == 0.35 (aligned with DMR_SEVERE_THRESHOLD)")
	eq(EFE.DEFAULTS.minProfitCopper, 15000, "G21: Default minProfitCopper == 15000 (1.5g)")
	eq(EFE.DEFAULTS.minRoiPct, 25, "G21: Default minRoiPct == 25")
	eq(EFE.DEFAULTS.maxStock, 3, "G21: Default maxStock == 3")
	eq(efeC.SWEEP_MAX_UNITS, 4, "G21: SWEEP_MAX_UNITS == 4")
	eq(efeC.SWEEP_MAX_RUNGS, 4, "G21: SWEEP_MAX_RUNGS == 4")
	eq(efeC.STOP_LOSS_HOURS, 48, "G21: STOP_LOSS_HOURS == 48")
	approx(efeC.STOP_LOSS_DEP_FRAC, 0.25, 0.001, "G21: STOP_LOSS_DEP_FRAC == 0.25")
	local reqBrks = { "1_19", "20_29", "30_39", "40_49", "50_59", "60" }
	local reqKinds = { "armor_heavy", "jewelry", "weapon_1h", "weapon_2h", "ranged", "shield", "cloth", "leather", "mail", "plate" }
	for _, bk in ipairs(reqBrks) do
		local tbl = efeC.SELL_PRICE_MEDIANS and efeC.SELL_PRICE_MEDIANS[bk]
		check(tbl ~= nil, "G21: SELL_PRICE_MEDIANS covers bracket " .. bk)
		for _, kd in ipairs(reqKinds) do
			check(type(tbl[kd]) == "number" and tbl[kd] > 0, "G21: SELL_PRICE_MEDIANS[" .. bk .. "][" .. kd .. "] > 0")
		end
	end

	-- 21B. Calibrated Demand (monotonic competition/quality, twink +2 bonus, honest [4..65] sellOddsPct curve)
	local dSolo = efeH.computeCalibratedDemand(1, 2, 10000, 5000, "ring", "20_29", "S_meta_sp", 29)
	local dThin = efeH.computeCalibratedDemand(3, 2, 10000, 5000, "ring", "20_29", "S_meta_sp", 29)
	local dMod  = efeH.computeCalibratedDemand(5, 2, 10000, 5000, "ring", "20_29", "S_meta_sp", 29)
	local dCrowd = efeH.computeCalibratedDemand(8, 2, 10000, 5000, "ring", "20_29", "S_meta_sp", 29)
	check(dSolo > dThin and dThin > dMod and dMod > dCrowd,
		"G21: calDemandScore strictly monotonic across competition depth (solo > thin > mod > crowded)")
	local dQ2 = efeH.computeCalibratedDemand(2, 2, 10000, 5000, "ring", "40_49", "base_none", 40)
	local dQ3 = efeH.computeCalibratedDemand(2, 3, 10000, 5000, "ring", "40_49", "base_none", 40)
	local dQ4 = efeH.computeCalibratedDemand(2, 4, 10000, 5000, "ring", "40_49", "base_none", 40)
	check(dQ2 > dQ3 and dQ3 > dQ4, "G21: calDemandScore strictly monotonic across quality (q2 > q3 > q4)")
	local dTwink = efeH.computeCalibratedDemand(2, 2, 10000, 5000, "cloak", "20_29", "A_meta_stat", 29)
	local dNorm  = efeH.computeCalibratedDemand(2, 2, 10000, 5000, "cloak", "20_29", "A_meta_stat", 28)
	eq(dTwink - dNorm, 2, "G21: Twink level 29 receives exact +2 calDemandScore bonus vs 28")
	eq(efeH.computeSellOddsPct(25), 9, "G21: sellOddsPct(25) == 9 (honest piecewise-linear [4..65])")
	eq(efeH.computeSellOddsPct(92), 62, "G21: sellOddsPct(92) == 62 (honest piecewise-linear [4..65])")

	-- 21C. P1 computeSweepMetrics: 0 when single-unit fails gates, SWEEP_MAX=4, cumBuy <= maxBuyCopper
	local depFail = { depositUnknown = false, netProfit = 5000, roiPct = 10, isDepositTrap = false, ahCutRate = 0.05, depPerRelist = 1000, expFailedRelists = 0.25 }
	local swSingleFail = efeH.computeSweepMetrics(nil, 50000, 1, 60000, 60000, depFail, 500000, 15000, 25)
	eq(swSingleFail.sweepQty, 0, "G21: computeSweepMetrics returns sweepQty == 0 when single-unit fallback fails minProfit/minRoi")
	local depPass = { depositUnknown = false, netProfit = 50000, roiPct = 100, isDepositTrap = false, ahCutRate = 0.05, depPerRelist = 500, expFailedRelists = 0.25 }
	local lad6 = { prices = { 20000, 20000, 20000, 20000, 120000, 120000 }, isComplete = true, maxScannedPrice = 120000 }
	local swCap4 = efeH.computeSweepMetrics(lad6, 20000, 6, 100000, 100000, depPass, 500000, 15000, 25)
	eq(swCap4.sweepQty, 4, "G21: Multi-unit sweep capped at SWEEP_MAX_UNITS == 4")
	local ladCum = { prices = { 20000, 35000, 120000 }, isComplete = true, maxScannedPrice = 120000 }
	local swCumPass = efeH.computeSweepMetrics(ladCum, 20000, 3, 100000, 100000, depPass, 60000, 15000, 25)
	eq(swCumPass.sweepQty, 2, "G21: Multi-unit sweep allows m=2 when cumBuy (55k) <= maxBuyCopper (60k)")
	local swCumBlock = efeH.computeSweepMetrics(ladCum, 20000, 3, 100000, 100000, depPass, 50000, 15000, 25)
	eq(swCumBlock.sweepQty, 0, "G21: Multi-unit sweep blocks m=2 when cumBuy (55k) > maxBuyCopper (50k) even though pm (35k) <= 50k")

	-- 21D. P1 Same-suffix crafted glut (baseListed=25, liveCount=1, suffixPrem=2.0 -> NOT glut; liveCount=10 -> glut)
	local rareCraft = {
		hasRecipe = true, craftPoolCount = 10, baseCraftCost = 60000, craftCost = 600000,
		buyCopper = 100000, targetEvalPrice = 200000, baseAnchorCopper = 100000,
		suffixID = 14340, liveCount = 1, _baseInfo = { baseListed = 25 },
	}
	efeH.computePass4cCand(rareCraft)
	eq(rareCraft.isCraftedGlut, false, "G21: Random-suffix craft (prem=2.0, liveCount=1, baseListed=25) NOT falsely glutted")
	rareCraft.liveCount = 10
	rareCraft.suffixID = 0 -- test same-suffix flood directly when not shielded by highPremRare
	rareCraft.targetEvalPrice = 200000
	efeH.computePass4cCand(rareCraft)
	eq(rareCraft.isCraftedGlut, true, "G21: Random-suffix craft with same-suffix liveCount=10 IS flagged crafted glut")

	-- 21E. M5_dual_gate isCompSubstitute: leather strictArmor, 0.95 SP, rare-vs-green setID/useText only
	local lCand = {
		variantKey = "lc", category = "leather", classID = 4, subClassID = 2, quality = 2, effLv = 40,
		_staticDemand = { classMask = 8, isPhysicalOrTank = true, matchedSchoolPowers = { melee = 20 } },
	}
	local cSub = {
		variantKey = "cs", category = "cloth", classID = 4, subClassID = 1, quality = 2, effLv = 40,
		_staticDemand = { classMask = 8, schoolPowers = { melee = 25 } },
	}
	eq(efeH.isCompSubstitute(lCand, cSub), false, "G21: leather strictArmor rejects cloth substitute for physical/tank")
	local rareNoSet = {
		variantKey = "r1", category = "cloth", classID = 4, subClassID = 1, quality = 3, effLv = 40,
		itemRec = { setID = 0, useText = "" },
		_staticDemand = { classMask = 64, hasSpecialStats = true, matchedSchoolPowers = { shadow = 20 } },
	}
	local greenSub19 = {
		variantKey = "g1", category = "cloth", classID = 4, subClassID = 1, quality = 2, effLv = 40,
		_staticDemand = { classMask = 64, schoolPowers = { shadow = 19 } },
	}
	local greenSub18 = {
		variantKey = "g2", category = "cloth", classID = 4, subClassID = 1, quality = 2, effLv = 40,
		_staticDemand = { classMask = 64, schoolPowers = { shadow = 18 } },
	}
	eq(efeH.isCompSubstitute(rareNoSet, greenSub19), true, "G21: Rare without setID/useText capped by green at 19/20 = 0.95 SP")
	eq(efeH.isCompSubstitute(rareNoSet, greenSub18), false, "G21: 18/20 = 0.90 < 0.95 SP does NOT qualify as substitute")
	rareNoSet.itemRec.setID = 123
	eq(efeH.isCompSubstitute(rareNoSet, greenSub19), false, "G21: Rare with setID > 0 still protected against green substitute")

	-- 21F. P0-1 (seq=116 highSeq acceptance + isPartialFresh) & P0-5 (cacheKey invalidation)
	withSyntheticEnv(function()
		local econ = "EF-G21-P0"
		local ts = 1796083200
		local dayNum = math.floor(ts / 86400)
		_G.time = function() return ts end
		_G.MerchantMasterDB = {
			armoryMinPrices = {
				[econ] = {
					["10025"] = "50000:10:" .. tostring(dayNum),
					["18407"] = "60000:11:" .. tostring(dayNum), -- intermediate stale seq
					["14136"] = "70000:12:" .. tostring(dayNum), -- highSeq fresh partial
					["12998"] = "40000:9:" .. tostring(dayNum),  -- old stale seq
				},
			},
			armoryVariantHist = { [econ] = {} },
			armoryMeta = {
				[econ] = { completeSeq = 10, highSeq = 12, lastScanAt = ts, isPartial = true },
			},
		}
		_G.MerchantMasterLedgerDB = {}
		ns.DetectActiveEconomy = function() return econ end
		ns.CurrentEconomyInfo = function() return makeEconInfo(econ) end
		ns.GetLinkVerifiedVendorSell = function() return 1000, true, false end
		SniperEngine.GetLinkVerifiedVendorSell = ns.GetLinkVerifiedVendorSell
		ns.GetMultiSourceDemand = function() return { effectiveDailySold = 1.0 } end
		ns.GetItemMarketPrice = function() return 50000, "Mock", 2 end
		ArmoryDB.Init(_G.MerchantMasterDB)
		Store.Init()
		EFE.Invalidate()
		local ds = EFE.BuildDataset({ econKey = econ })
		check(ds.rowsByKey["10025"] ~= nil, "G21-P0-1: completeSeq=10 row accepted")
		check(ds.rowsByKey["14136"] ~= nil and ds.rowsByKey["14136"].isPartialFresh == true,
			"G21-P0-1: highSeq=12 row accepted and tagged isPartialFresh == true")
		check(ds.rowsByKey["18407"] == nil and ds.rowsByKey["12998"] == nil,
			"G21-P0-1: stale seq=9 and superseded seq=11 dropped")

		-- P0-5: direct listOverrides DB mutation invalidates cacheKey!
		local dsHit = EFE.BuildDataset({ econKey = econ })
		check(dsHit == ds, "G21-P0-5: Unchanged state hits dataset cache")
		_G.MerchantMasterDB.equipFlipperLists = { [econ] = { ["10025|"] = "bad" } }
		local dsAfterList = EFE.BuildDataset({ econKey = econ })
		check(dsAfterList ~= ds and dsAfterList.rowsByKey["10025"].listStatus == "bad",
			"G21-P0-5: listOverrides change invalidates cacheKey and updates listStatus")

		-- P0-5: undercutMap change invalidates cacheKey!
		local ce = ns.AHCancelEngine
		local prevGetUC = ce and ce.GetVariantUndercutMap or nil
		local ucActive = false
		if not ce then
			ns.AHCancelEngine = { GetVariantUndercutMap = function() return ucActive and { ["10025|"] = { minCompetitor = 49000 } } or {} end }
		else
			ce.GetVariantUndercutMap = function() return ucActive and { ["10025|"] = { minCompetitor = 49000 } } or {} end
		end
		local dsNoUC = EFE.BuildDataset({ econKey = econ })
		eq(dsNoUC.rowsByKey["10025"].isUndercut, false, "G21-P0-5: Baseline isUndercut == false")
		ucActive = true
		local dsWithUC = EFE.BuildDataset({ econKey = econ })
		check(dsWithUC ~= dsNoUC and dsWithUC.rowsByKey["10025"].isUndercut == true,
			"G21-P0-5: undercutMap change invalidates cacheKey and sets isUndercut == true")
		if not ce then
			ns.AHCancelEngine = nil
		else
			ce.GetVariantUndercutMap = prevGetUC
		end

		-- P1: ApplyViewFilters recomputes suffixPremium & isCraftedGlut on T4 target change
		local t4Row = dsWithUC.rowsByKey["10025"]
		if t4Row and t4Row.priceTier == 4 then
			t4Row.hasRecipe = true
			t4Row.craftPoolCount = 1
			t4Row.baseCraftCost = 20000
			t4Row.craftCost = 20000
			t4Row.baseAnchorCopper = 50000
			t4Row.suffixID = 14340
			t4Row.isCraftedGlut = false
			EFE.ApplyViewFilters(dsWithUC, { minProfitCopper = 20000, _force = true })
			check(t4Row.suffixPremium ~= nil, "G21-P1: ApplyViewFilters recomputes suffixPremium on T4")
		end
	end)
end

---------------------------------------------------------------------------------------------------
-- GROUP 22: S6 UI Upgrades (Queue Drawer, Slot Filter, Presets, MaxDMR 3-State, Sweep Banner, Overview/Tests, Pure ASCII)
---------------------------------------------------------------------------------------------------
do
	local th = EFUI._test
	check(th ~= nil, "G22: EFUI._test handle available")

	-- 22A. Pure ASCII check on UI_EquipFlipper.lua
	local fh = assert(io.open(testsDir .. "../UI_EquipFlipper.lua", "rb"))
	local uiSrc = fh:read("*a")
	fh:close()
	local nonAscii = 0
	for i = 1, #uiSrc do
		if string.byte(uiSrc, i) > 127 then nonAscii = nonAscii + 1 end
	end
	eq(nonAscii, 0, "G22: UI_EquipFlipper.lua is pure ASCII (0 non-ASCII bytes)")

	-- 22B. Overview Med Odds % column & Tests Age / 48h + Dep / 25% columns
	eq(th.overviewTable.columns[5].key, "medSellOddsPct", "G22: Overview col 5 key == 'medSellOddsPct'")
	eq(th.overviewTable.columns[5].label, "Med Odds %", "G22: Overview col 5 label == 'Med Odds %'")
	eq(th.testsTable.columns[5].key, "ageText", "G22: Tests col 5 key == 'ageText'")
	eq(th.testsTable.columns[5].label, "Age / 48h", "G22: Tests col 5 label == 'Age / 48h'")
	eq(th.testsTable.columns[6].label, "Dep / 25%", "G22: Tests col 6 label == 'Dep / 25%'")

	-- 22C. MaxDMR 3-state cycle (0.35 -> 0.20 -> 0 -> 0.35)
	EFUI.ResetFilters()
	approx(th.state.filters.maxDmr, 0.35, 0.001, "G22: maxDmr starts at 0.35")
	clickBtn(th.maxDmrBtn)
	approx(th.state.filters.maxDmr, 0.20, 0.001, "G22: maxDmr click 1 -> 0.20")
	clickBtn(th.maxDmrBtn)
	eq(th.state.filters.maxDmr, 0, "G22: maxDmr click 2 -> 0 (All)")
	clickBtn(th.maxDmrBtn)
	approx(th.state.filters.maxDmr, 0.35, 0.001, "G22: maxDmr click 3 -> 0.35")

	-- 22D. SWEEP VIEW banner & oppBarTopTint toggle
	EFUI.SetFilterOption("sweepMode", false)
	eq(th.sweepBanner:IsShown(), false, "G22: SWEEP VIEW banner hidden when sweepMode == false")
	EFUI.SetFilterOption("sweepMode", true)
	eq(th.sweepBanner:IsShown(), true, "G22: SWEEP VIEW banner shown when sweepMode == true")
	eq(th.oppBarTopTint:IsShown(), true, "G22: oppBarTopTint shown when sweepMode == true")
	EFUI.SetFilterOption("sweepMode", false)

	-- 22E. Queue [Q] pin/unpin, drawer toggle & Verify Next (OK / GONE / OVER)
	local prevVerify = EFUI.TriggerVerifyBuy
	local verifyResults = {
		["10504:0:0"] = { true, nil },
		["12998:0:0"] = { false, "gone" },
		["10025:0:0"] = { false, "over_cap" },
	}
	EFUI.TriggerVerifyBuy = function(row)
		local r = verifyResults[row.variantKey] or { false, "over" }
		return r[1], r[2]
	end
	local qRowA = { variantKey = "10504:0:0", itemID = 10504, name = "Green Lens" }
	local qRowB = { variantKey = "12998:0:0", itemID = 12998, name = "Grim Mantle" }
	local qRowC = { variantKey = "10025:0:0", itemID = 10025, name = "Shadoweave Mask" }
	clickBtn(th.queueClearBtn)
	eq(EFUI.ToggleQueueRow(qRowA), true, "G22: ToggleQueueRow pins qRowA")
	eq(EFUI.ToggleQueueRow(qRowB), true, "G22: ToggleQueueRow pins qRowB")
	eq(EFUI.ToggleQueueRow(qRowC), true, "G22: ToggleQueueRow pins qRowC")
	eq(th.queuePillBtn.fs:GetText(), "Queue (3)", "G22: Queue pill updates to 'Queue (3)'")
	eq(EFUI.ToggleQueueDrawer(true), true, "G22: Queue drawer opens")
	eq(th.queueDrawer:IsShown(), true, "G22: Queue drawer is shown")
	local okA = EFUI.VerifyNextQueued()
	eq(okA, true, "G22: Verify Next #1 returns ok")
	local _, qSt = EFUI.GetQueue()
	eq(qSt["10504:0:0"], "OK", "G22: Queue marks item #1 as OK")
	EFUI.VerifyNextQueued()
	eq(qSt["12998:0:0"], "GONE", "G22: Queue marks item #2 as GONE")
	EFUI.VerifyNextQueued()
	eq(qSt["10025:0:0"], "OVER", "G22: Queue marks item #3 as OVER")
	local okEmpty, errEmpty = EFUI.VerifyNextQueued()
	eq(okEmpty, false, "G22: Verify Next when empty returns false")
	eq(errEmpty, "empty", "G22: Verify Next when empty returns 'empty'")
	clickBtn(th.queueClearBtn)
	eq(th.queuePillBtn.fs:GetText(), "Queue (0)", "G22: Clear resets Queue pill to 'Queue (0)'")
	EFUI.ToggleQueueDrawer(false)
	eq(th.queueDrawer:IsShown(), false, "G22: Queue drawer closes")
	EFUI.TriggerVerifyBuy = prevVerify

	-- 22F. Slot filter & Presets ('safe' / 'high_profit' / 'all')
	EFUI.ResetFilters()
	eq(EFUI.SetFilterOption("slotFilter", "head"), true, "G22: SetFilterOption('slotFilter', 'head') succeeds")
	eq(EFUI.SetFilterOption("presetFilter", "safe"), true, "G22: SetFilterOption('presetFilter', 'safe') succeeds")
	eq(EFUI.SetFilterOption("presetFilter", "high_profit"), true, "G22: SetFilterOption('presetFilter', 'high_profit') succeeds")
	eq(EFUI.SetFilterOption("presetFilter", "bogus"), false, "G22: Invalid preset rejected")
	EFUI.ResetFilters()
end

---------------------------------------------------------------------------------------------------
-- GROUP 23: R3 Suffix Tier Fix, 48h CLEAN_CLEAR Odds, UI Thresholds & Tier-A Speedup Parity
---------------------------------------------------------------------------------------------------
do
	local function getUpvalue(fn, name)
		for i = 1, 60 do
			local n, v = debug.getupvalue(fn, i)
			if not n then break end
			if n == name then return v end
		end
		return nil
	end
	-- 23A. getSuffixTier classifies Protection/Resistance/Whale/Boar/Wolf/Gorilla as C_dead_res BEFORE S_wrath_sp
	local efeH = getUpvalue(EFE.BuildDataset, "H")
	local efeS = getUpvalue(EFE.BuildDataset, "S")
	check(efeH ~= nil and efeS ~= nil, "G23: EFE internal H and S upvalues accessible")
	efeS.suffixTierCache = {}
	local cDeadCases = {
		{ 14322, "of Frost Protection" },
		{ 14324, "of Shadow Protection" },
		{ 14323, "of Nature Protection" },
		{ 14345, "of Fire Resistance" },
		{ 14301, "of the Whale" },
		{ 14305, "of the Boar" },
		{ 14306, "of the Wolf" },
		{ 14303, "of the Gorilla" },
	}
	for _, tc in ipairs(cDeadCases) do
		eq(efeH.getSuffixTier(tc[1], tc[2], "cloth", 14), "D_trash",
			"G23A: '" .. tc[2] .. "' at lv14 classifies as D_trash")
	end
	local sMetaCases = {
		{ 14337, "of Frozen Wrath" },
		{ 14340, "of Shadow Wrath" },
		{ 14314, "of Magic" },
		{ 14315, "of Healing" },
		{ 14325, "of the Sorcerer" },
	}
	for _, tc in ipairs(sMetaCases) do
		eq(efeH.getSuffixTier(tc[1], tc[2], "cloth", 45), "S_meta_sp",
			"G23A: '" .. tc[2] .. "' classifies as S_meta_sp")
	end
	eq(efeH.getSuffixTier(14339, "of Nature's Wrath", "cloth", 45), "A_meta_stat",
		"G23A: 'of Nature's Wrath' classifies as A_meta_stat")
	efeS.suffixTierCache = {}

	-- 23B. computeSellOddsPct monotone [4..65%] piecewise-linear mapping
	local oddsCases = {
		{ 100, 65 }, { 90, 61 }, { 70, 46 },
		{ 50, 28 },  { 30, 12 }, { 15, 4 }, { 0, 4 },
	}
	local prevOdds = 101
	for _, tc in ipairs(oddsCases) do
		local got = efeH.computeSellOddsPct(tc[1])
		eq(got, tc[2], string.format("G23B: computeSellOddsPct(%d) == %d", tc[1], tc[2]))
		check(got <= prevOdds, "G23B: computeSellOddsPct monotone non-decreasing")
		prevOdds = got
	end

	-- 23C. GetCanonicalSuffixName cache hits once per suffixID and invalidates on Invalidate() / fn change
	do
		local origGetSfx = ArmoryData.GetSuffixName
		local sfxCalls = 0
		ArmoryData.GetSuffixName = function(sid)
			sfxCalls = sfxCalls + 1
			if sid == 14324 then return "  of Shadow Protection  " end
			return nil
		end
		EFE.Invalidate()
		eq(EFE.GetCanonicalSuffixName(14324), "of Shadow Protection", "G23C: trimmed suffix returned")
		eq(EFE.GetCanonicalSuffixName(14324), "of Shadow Protection", "G23C: cached suffix returned")
		eq(EFE.GetCanonicalSuffixName(999999), nil, "G23C: missing suffix returns nil")
		eq(EFE.GetCanonicalSuffixName(999999), nil, "G23C: negative cache avoids repeat call")
		eq(sfxCalls, 2, "G23C: only 2 underlying GetSuffixName calls for 4 lookups")
		EFE.Invalidate()
		eq(EFE.GetCanonicalSuffixName(14324), "of Shadow Protection", "G23C: Invalidate clears cache")
		eq(sfxCalls, 3, "G23C: post-Invalidate call re-fetches once")
		ArmoryData.GetSuffixName = function(sid)
			sfxCalls = sfxCalls + 1
			if sid == 14324 then return "of Frost Protection" end
			return nil
		end
		eq(EFE.GetCanonicalSuffixName(14324), "of Frost Protection", "G23C: replaced fn invalidates cache")
		eq(sfxCalls, 4, "G23C: replaced fn re-fetched once")
		ArmoryData.GetSuffixName = origGetSfx
		EFE.Invalidate()
	end

	-- 23D. Tier-A parity check (fast Pass 5 vs forced full Pass 5) + pRec~=nil dead row stays on full Pass 5 path
	withSyntheticEnv(function()
		local econ = "EF-G23-PARITY"
		local store = ns.Analytics.Store
		local nowTs = math.floor(_G.time())
		local dayNum = store.DayKeyToDayNum(store.DayKey(nowTs))
		local kDead = "10025"       -- dead row (buy > safeCap)
		local kDeadHist = "14136"   -- dead row with _personalRec ~= nil (must stay on full Pass 5!)
		local kDeadBad = "18407"    -- dead row with manual bad list override (must stay on full Pass 5!)
		local kGood = "10504"       -- profitable row
		_G.MerchantMasterDB.armoryMinPrices[econ] = {
			[kDead] = "500000:10:" .. tostring(dayNum),
			[kDeadHist] = "600000:10:" .. tostring(dayNum),
			[kDeadBad] = "700000:10:" .. tostring(dayNum),
			[kGood] = "20000:10:" .. tostring(dayNum),
		}
		_G.MerchantMasterDB.armoryMeta[econ] = { completeSeq = 10, lastScanAt = nowTs }
		_G.MerchantMasterDB.armoryVariantHist[econ] = {
			[kDead] = string.format("v1:%d,500000,500000,0,1,2", dayNum),
			[kDeadHist] = string.format("v1:%d,600000,600000,0,1,2", dayNum),
			[kDeadBad] = string.format("v1:%d,700000,700000,0,1,2", dayNum),
			[kGood] = string.format("v1:%d,20000,20000,0,1,2;%d,100000,100000,0,1,2;%d,110000,110000,0,1,2",
				dayNum, dayNum - 1, dayNum - 2),
		}
		_G.MerchantMasterDB.equipFlipperLists[econ] = {
			[EFE.MakePersonalKey(18407, nil)] = "bad",
		}
		-- Seed personal sale history for 14136 so _personalRec ~= nil on a dead row
		store.Append({
			char = "G23Tester-Realm", econ = econ, type = "AH_SELL",
			itemID = 14136, qty = 1, unit = 50000, total = 47500,
			time = nowTs - 86400,
			extra = { name = "Item 14136", variant = "Item 14136", gross = 50000, fee = 2500 },
		})
		local ctx = {
			econKey = econ, forceRebuild = true,
			maxBuyCopper = 500000, minProfitCopper = 15000, minRoiPct = 25,
			maxStock = 3, hideDepositTraps = true, hideCraftedGlut = true, durationHours = 8,
		}
		EFE.Invalidate()
		local dsFast = EFE.BuildDataset(ctx)
		local rDeadFast = dsFast.rowsByKey[kDead]
		local rHistFast = dsFast.rowsByKey[kDeadHist]
		local rBadFast = dsFast.rowsByKey[kDeadBad]
		check(rDeadFast ~= nil and rHistFast ~= nil and rBadFast ~= nil, "G23D: all synthetic rows present")
		eq(rDeadFast.isDepositTrap, false, "G23D: dead fast-path row has isDepositTrap == false via ROW_DEFAULTS")
		eq(rDeadFast.isReadyFlip, false, "G23D: dead fast-path row excluded from ReadyFlips")
		eq(rDeadFast._nameLower, nil, "G23D: dead fast-path row skipped eager _nameLower allocation")
		eq(rBadFast.listStatus, "bad", "G23D: dead row with listOverride ran full Pass 5 and kept listStatus=='bad'")
		check(rHistFast._personalRec ~= nil or (rHistFast.personalSoldCount or 0) >= 1,
			"G23D: dead row with personal history ran full Pass 5")
		check(rHistFast.sellOddsPct ~= nil and rHistFast.calDemandScore ~= nil and rHistFast.personalKey ~= nil and rHistFast._nameLower ~= nil,
			"G23D: pRec~=nil dead row populated full Pass 5 fields")

		-- Compare fast Pass 5 vs forced full Pass 5
		local origP5 = efeH.buildPass5Row
		efeH.buildPass5Row = function(st, i)
			local saved = st.specialPass5Items
			local row = st.candidates[i]
			st.specialPass5Items = { [row.itemID] = true }
			origP5(st, i)
			st.specialPass5Items = saved
		end
		EFE.Invalidate()
		local dsFull = EFE.BuildDataset(ctx)
		efeH.buildPass5Row = origP5

		eq(#dsFast.rows, #dsFull.rows, "G23D: parity rows count identical")
		eq(#(dsFast.posGrossRows or {}), #(dsFull.posGrossRows or {}), "G23D: parity posGrossRows identical")
		eq(dsFast.readyFlips, dsFull.readyFlips, "G23D: parity readyFlips identical")
		eq(dsFast.goldPotential, dsFull.goldPotential, "G23D: parity goldPotential identical")
		eq(dsFast.trapCount, dsFull.trapCount, "G23D: parity trapCount identical")
		eq(dsFast.badListCount, dsFull.badListCount, "G23D: parity badListCount identical")
		eq(dsFast.goodListCount, dsFull.goodListCount, "G23D: parity goodListCount identical")
		eq(dsFast.craftedGlutCount, dsFull.craftedGlutCount, "G23D: parity craftedGlutCount identical")
		eq(dsFast.compCappedCount, dsFull.compCappedCount, "G23D: parity compCappedCount identical")
		eq(dsFast.oversuppliedCount, dsFull.oversuppliedCount, "G23D: parity oversuppliedCount identical")
		for t = 1, 4 do
			eq(dsFast.tierCounts[t] or 0, dsFull.tierCounts[t] or 0, "G23D: parity tierCounts[" .. t .. "] identical")
		end
	end)

	-- 23E. UI_EquipFlipper Safe Flips preset (>=22) & odds color thresholds (>=35 green, 22-34 blue, 12-21 warn, <12 bad)
	do
		local th = EFUI._test
		check(th ~= nil, "G23E: EFUI._test available")
		local oddsCol = nil
		for i = 1, #th.oppTable.columns do
			if th.oppTable.columns[i].key == "sellOddsPct" then oddsCol = th.oppTable.columns[i] end
		end
		check(oddsCol ~= nil and oddsCol.hint:find(">=35% green, 22-34% blue, 12-21% warn, <12% red", 1, true) ~= nil,
			"G23E: Opportunities Odds column hint aligned to 35/22/12 thresholds")
		local safeTipLines = {}
		local prevAddLine = _G.GameTooltip.AddLine
		_G.GameTooltip.AddLine = function(self, txt, ...)
			safeTipLines[#safeTipLines + 1] = tostring(txt or "")
			if prevAddLine then return prevAddLine(self, txt, ...) end
		end
		local onEnterSafe = th.presetBtns.safe and th.presetBtns.safe.GetScript and th.presetBtns.safe:GetScript("OnEnter")
		if onEnterSafe then onEnterSafe(th.presetBtns.safe) end
		_G.GameTooltip.AddLine = prevAddLine
		check(table.concat(safeTipLines, "\n"):find("Odds >= 22%", 1, true) ~= nil,
			"G23E: Safe Flips button tooltip aligned to Odds >= 22%")

		-- Verify Safe Flips preset filtering directly on synthetic dataset
		local prevDs = th.state.dataset
		local prevSub = th.state.subView
		local makeRow = function(vk, odds, cg, dmr)
			return {
				variantKey = vk, itemID = 10025, name = vk, baseName = vk, category = "cloth", catLabel = "Cloth",
				levelBracket = "40_49", bracketLabel = "40-49", effLv = 40, quality = 2,
				priceTier = 2, confGrade = cg, sellOddsPct = odds, calDemandScore = 55, demandScore = 55,
				dmr = dmr, depositUnknown = false, isDepositTrap = false, isCraftedGlut = false,
				isOversupplied = false, isLive = true, liveCount = 1, buyCopper = 10000,
				safeExitCap = 60000, targetEvalPrice = 60000, netProfit = 40000, roiPct = 400,
			}
		end
		local r35 = makeRow("r35", 35, "B", 0.10)
		local r28 = makeRow("r28", 28, "B", 0.10)
		local r22 = makeRow("r22", 22, "B", 0.15)
		local r21 = makeRow("r21", 21, "A", 0.10)
		local rRows = { r35, r28, r22, r21 }
		th.state.dataset = {
			rows = rRows, posGrossRows = rRows, rowsByKey = { r35 = r35, r28 = r28, r22 = r22, r21 = r21 },
			tierCounts = { [1] = 0, [2] = 4, [3] = 0, [4] = 0 }, activeVariants = 4,
			readyFlips = 4, goldPotential = 160000, trapCount = 0, badListCount = 0,
			minProfitCopper = 0, minRoiPct = 0, maxBuyCopper = 500000, maxStock = 3,
			hideDepositTraps = true, hideCraftedGlut = true,
		}
		EFUI.ResetFilters()
		EFUI.SetFilterOption("presetFilter", "safe")
		EFUI.SetSubView("opportunities")
		local uiH = getUpvalue(EFUI.SetFilterOption, "H")
		check(uiH ~= nil, "G23E: UI_EquipFlipper internal H accessible")
		local filtered = uiH.applyUiOppFilters({ r35, r28, r22, r21 })
		local shownKeys = {}
		for i = 1, #filtered do
			shownKeys[filtered[i].variantKey] = true
		end
		eq(shownKeys.r35, true, "G23E: Safe Flips accepts odds=35")
		eq(shownKeys.r28, true, "G23E: Safe Flips accepts odds=28")
		eq(shownKeys.r22, true, "G23E: Safe Flips accepts odds=22")
		eq(shownKeys.r21, nil, "G23E: Safe Flips rejects odds=21")

		-- Verify rendered color hexes unconditionally on Opportunities & Overview cells (35 -> okHex, 28/22 -> blueHex, 15 -> warnHex, 10 -> badHex)
		EFUI.SetFilterOption("presetFilter", "all")
		local pal = th.state._renderPal or uiH.getPalette()
		local _, okHex, warnHex, badHex, blueHex = uiH.getHexTokens(pal)
		local function makeDummyCell()
			local txt = ""
			return { fs = { SetText = function(_, s) txt = s end, GetText = function() return txt end, SetTextColor = function() end } }
		end
		local oppRowFrame = { _efInit = true, _layoutEpoch = th.oppTable._layoutEpoch, cellsByKey = { sellOddsPct = makeDummyCell() } }
		local ovRowFrame = { _efInit = true, _layoutEpoch = th.overviewTable._layoutEpoch, cellsByKey = { medSellOddsPct = makeDummyCell() } }
		local colorCases = {
			{ 35, string.format("|cff%s35%%|r", okHex) },
			{ 28, string.format("|cff%s28%%|r", blueHex) },
			{ 22, string.format("|cff%s22%%|r", blueHex) },
			{ 15, string.format("|cff%s15%%|r", warnHex) },
			{ 10, string.format("|cff%s10%%|r", badHex) },
		}
		for _, tc in ipairs(colorCases) do
			uiH.bindOppRow(oppRowFrame, {
				variantKey = "c" .. tc[1], itemID = 10025, name = "C" .. tc[1], baseName = "C" .. tc[1],
				category = "cloth", catLabel = "Cloth", levelBracket = "40_49", bracketLabel = "40-49",
				effLv = 40, quality = 2, priceTier = 2, confGrade = "B", sellOddsPct = tc[1],
				dmr = 0.10, buyCopper = 10000, safeExitCap = 60000, targetEvalPrice = 60000,
				netProfit = 40000, roiPct = 400, liveCount = 1,
			}, th.oppTable)
			eq(oppRowFrame.cellsByKey.sellOddsPct.fs:GetText(), tc[2],
				string.format("G23E: Opportunities sellOddsPct %d%% renders expected color", tc[1]))

			uiH.bindOverviewRow(ovRowFrame, {
				key = "g" .. tc[1], label = "G" .. tc[1], activeVariants = 1, liveCount = 1,
				medianAsk = 10000, avgSellCopper = 60000, medSellOddsPct = tc[1],
				trapSharePct = 0, readyFlips = 1, goldPotential = 10000,
			}, th.overviewTable)
			eq(ovRowFrame.cellsByKey.medSellOddsPct.fs:GetText(), tc[2],
				string.format("G23E: Overview medSellOddsPct %d%% renders expected color", tc[1]))
		end
		th.state.dataset = prevDs
		EFUI.ResetFilters()
		EFUI.SetSubView(prevSub or "overview")
	end
end

---------------------------------------------------------------------------------------------------
-- GROUP 24: Track A Anti-Bait, Lowball Verify, 4-Level CompCap, Competing-Risks, 2h/8h UI,
--           6 Genuine T3 Survivors, Crafted-Glut V2, Hard Floors & Pass 5 <=61 Key-Slab Audit
---------------------------------------------------------------------------------------------------
do
	local function getUpval(fn, name)
		for i = 1, 60 do
			local n, v = debug.getupvalue(fn, i)
			if not n then break end
			if n == name then return v end
		end
		return nil
	end
	local function countRawKeys(t)
		local n = 0
		for _ in pairs(t) do n = n + 1 end
		return n
	end
	local efeH = getUpval(EFE.BuildDataset, "H")
	local uiH = getUpval(EFUI.SetFilterOption, "H")

	-- 24A. Log-Body unit verification + 4 Spotlight Upward Baits (Willow Belt/Vest, Spellbinder Orb, Magnificent Greaves)
	do
		local bForm, uwForm, lwForm = efeH.computeLogBodyStats({ 9495, 29805, 79806, 82772 }, 4, true)
		check(bForm >= 16820 and bForm <= 16825,
			"G24A: Formidable Belt log-body == ~16822-16823c (got " .. tostring(bForm) .. ")")
		eq(uwForm, 2, "G24A: Formidable Belt detects exactly 2 upper wicks")
		eq(lwForm, 0, "G24A: Formidable Belt has 0 lower wicks")

		local bWill, uwWill = efeH.computeLogBodyStats({ 309, 999955 }, 2, true)
		eq(bWill, 309, "G24A: Willow Belt {309, 999955} collapses to 309c")
		eq(uwWill, 1, "G24A: Willow Belt flags 1 upper wick")

		local bLow, uwLow, lwLow = efeH.computeLogBodyStats({ 200, 45000, 46000, 48000 }, 4, true)
		check(bLow >= 45000 and bLow <= 48000, "G24A: 1-unit downward lowball stripped cleanly (got " .. tostring(bLow) .. ")")
		eq(uwLow, 0, "G24A: Downward lowball has 0 upper wicks")
		eq(lwLow, 1, "G24A: Downward lowball flags 1 lower wick")
	end

	withSyntheticEnv(function()
		local econ = "EF-G24-Baits"
		local ts = 1796083200
		local dayNum = math.floor(ts / 86400)
		_G.time = function() return ts end
		_G.MerchantMasterDB = {}
		_G.MerchantMasterLedgerDB = {}
		ns.DetectActiveEconomy = function() return econ end
		ns.CurrentEconomyInfo = function() return makeEconInfo(econ) end
		ns.GetMultiSourceDemand = function() return { effectiveDailySold = 1.5 } end
		ns.GetItemMarketPrice = function() return 10000, "Mock", 3 end
		ns.ComputeSmartCraftCost = function() return nil end
		ns.GetLinkVerifiedVendorSell = function() return nil, false, false end
		SniperEngine.GetLinkVerifiedVendorSell = ns.GetLinkVerifiedVendorSell

		ArmoryDB.Init(_G.MerchantMasterDB)
		Store.Init()
		ArmoryDB.BeginScanSession(econ)
		ArmoryDB.IngestBrowseBatch({
			-- 1) Willow Belt of Fire Protection (6539:0:14321) - D_trash + {309, 999955} upward bait
			{ itemID = 6539,  itemKey = { itemID = 6539,  itemLevel = 0, itemSuffix = 14321 }, minPrice = 309,   totalQuantity = 1 },
			-- 2) Willow Vest of Nature Protection (6536:0:14323) - D_trash + {488, 999955} upward bait
			{ itemID = 6536,  itemKey = { itemID = 6536,  itemLevel = 0, itemSuffix = 14323 }, minPrice = 488,   totalQuantity = 1 },
			-- 3) Spellbinder Orb (15926) - Browse liveCount=63 @ 55s vs 19g hist -> unified 1.25x Browse Wall Cap!
			{ itemID = 15926, itemKey = { itemID = 15926, itemLevel = 0, itemSuffix = 0 },     minPrice = 5500,  totalQuantity = 63 },
			-- 4) Magnificent Greaves of the Owl (15674:0:14299) - single-seller 55g bait
			{ itemID = 15674, itemKey = { itemID = 15674, itemLevel = 0, itemSuffix = 14299 }, minPrice = 25000, totalQuantity = 1 },
		}, econ)
		ArmoryDB.FinishBrowseScan(econ, false)

		local kWillBelt = ArmoryDB.MakeKey(6539, 0, 14321)
		local kWillVest = ArmoryDB.MakeKey(6536, 0, 14323)
		local kOrb      = "15926"
		local kMagOwl   = ArmoryDB.MakeKey(15674, 0, 14299)
		_G.MerchantMasterDB.armoryVariantHist[econ][kWillBelt] =
			string.format("v1:%d,309,0,0,1,2;%d,999955,0,0,1,2", dayNum - 2, dayNum - 1)
		_G.MerchantMasterDB.armoryVariantHist[econ][kWillVest] =
			string.format("v1:%d,488,0,0,1,2;%d,999955,0,0,1,2", dayNum - 2, dayNum - 1)
		_G.MerchantMasterDB.armoryVariantHist[econ][kOrb] =
			string.format("v1:%d,190000,0,0,63,2;%d,190000,0,0,63,2;%d,5500,0,0,63,2", dayNum - 2, dayNum - 1, dayNum)
		_G.MerchantMasterDB.armoryVariantHist[econ][kMagOwl] =
			string.format("v1:%d,550000,0,0,1,2;%d,550000,0,0,1,2;%d,550000,0,0,1,2", dayNum - 3, dayNum - 2, dayNum - 1)
		ArmoryDB.Init(_G.MerchantMasterDB)

		EFE.Invalidate()
		local dsBaits = EFE.BuildDataset({ econKey = econ, forceRebuild = true })
		local rWB = dsBaits.rowsByKey[kWillBelt]
		local rWV = dsBaits.rowsByKey[kWillVest]
		local rOrb = dsBaits.rowsByKey[kOrb]
		local rMag = dsBaits.rowsByKey[kMagOwl]
		check(rWB and rWB.isReadyFlip == false and rWB.confGrade == "D",
			"G24A: Willow Belt of Fire Protection collapses to Conf D & isReadyFlip == false")
		eq(rWB.suffixTier, "D_trash", "G24A: Willow Belt of Fire Protection (Lv 11) classified as D_trash")
		check(rWV and rWV.isReadyFlip == false and rWV.confGrade == "D",
			"G24A: Willow Vest of Nature Protection collapses to Conf D & isReadyFlip == false")
		check(rOrb and rOrb.isReadyFlip == false and rOrb.safeExitCap <= math.floor(5500 * 1.25),
			"G24A: Spellbinder Orb (live=63) capped by unified Browse Wall Cap (<=6875c) & NOT Ready (got " .. tostring(rOrb and rOrb.safeExitCap) .. ")")
		check(rMag and rMag.isReadyFlip == false,
			"G24A: Magnificent Greaves of the Owl (single-seller 55g bait) isReadyFlip == false")
		eq(efeH.getSuffixTier(14299, "of the Owl", "plate", 55), "D_trash",
			"G24A: Plate 'of the Owl' downgraded to D_trash by category override")
		eq(dsBaits.readyFlips, 0, "G24A: All 4 spotlight upward baits contribute 0 Ready Flips & 0 phantom GP")
		eq(dsBaits.goldPotential, 0, "G24A: Spotlight upward baits yield goldPotential == 0")
	end)

	-- 24B. L3947 Ask#2 wick non-promotion + L1a 1-unit lowball immunity + L1a caster weapon swap + L1b empty-school cap + 0 uncapped q=2 + compSubCount
	withSyntheticEnv(function()
		local econ = "EF-G24-Comp"
		local ts = 1796083200
		local dayNum = math.floor(ts / 86400)
		local prevGetItem = ArmoryData.GetItem
		local prevBoEGet = ns.BoECatalog and ns.BoECatalog.GetItem
		local ok24b, err24b = pcall(function()
			_G.time = function() return ts end
			_G.MerchantMasterDB = {}
			_G.MerchantMasterLedgerDB = {}
			ns.DetectActiveEconomy = function() return econ end
			ns.CurrentEconomyInfo = function() return makeEconInfo(econ) end
			ns.GetLinkVerifiedVendorSell = function() return 1000, true, false end
			SniperEngine.GetLinkVerifiedVendorSell = ns.GetLinkVerifiedVendorSell
			ns.GetMultiSourceDemand = function() return { effectiveDailySold = 2.0 } end
			ns.GetItemMarketPrice = function() return 50000, "Mock", 3 end
			ns.ComputeSmartCraftCost = function() return nil end

			local syn = {
				-- L3947 test: 99401 target (+20 Shadow Chest); 99402 has [3s, 99g] Ask#2 upper wick! MUST NOT promote 99g!
				[99401] = { id = 99401, name = "Shadow Tunic Target",   reqLv = 50, ilvl = 55, q = 2, cid = 4, sub = 1, equipLoc = "INVTYPE_ROBE", stats = { shadow = 20 } },
				[99402] = { id = 99402, name = "Wick Ask2 Shadow Robe", reqLv = 50, ilvl = 55, q = 2, cid = 4, sub = 1, equipLoc = "INVTYPE_ROBE", stats = { shadow = 22 } },
				-- L1a lowball immunity: 99410 target (+20 Fire Head, of Fiery Wrath); 99411 is 1u lowball @ 10k (<0.50*80k); 99412 is real peer @ 80k!
				[99410] = { id = 99410, name = "Fire Cowl Target",      reqLv = 50, ilvl = 55, q = 2, cid = 4, sub = 1, equipLoc = "INVTYPE_HEAD", stats = { fire = 20 } },
				[99411] = { id = 99411, name = "Fire Cowl 1u Lowball",  reqLv = 50, ilvl = 55, q = 2, cid = 4, sub = 1, equipLoc = "INVTYPE_HEAD", stats = { fire = 21 } },
				[99412] = { id = 99412, name = "Fire Cowl Real Peer",   reqLv = 50, ilvl = 55, q = 2, cid = 4, sub = 1, equipLoc = "INVTYPE_HEAD", stats = { fire = 21 } },
				-- L1a caster weapon swap (L4253): 99420 1H Sword (+sp, Mage/Lock) capped by 99421 Dagger (+sp, Mage/Lock)
				[99420] = { id = 99420, name = "Caster Falchion SP",    reqLv = 52, ilvl = 57, q = 2, cid = 2, sub = 7,  equipLoc = "INVTYPE_WEAPON", stats = { sp = 26 } },
				[99421] = { id = 99421, name = "Caster Dagger SP",      reqLv = 52, ilvl = 57, q = 2, cid = 2, sub = 15, equipLoc = "INVTYPE_WEAPON", stats = { sp = 28 } },
				-- L1b empty-school bypass (L4111): 99430 Eagle Cloth Legs (int+sta, no SP school); 99431 Bear Cloth Legs (str+sta, int=0 -> MUST NOT cap Eagle!); 99432 Eagle peer (caps via L1b!)
				[99430] = { id = 99430, name = "Eagle Cloth Pants",     reqLv = 44, ilvl = 49, q = 2, cid = 4, sub = 1, equipLoc = "INVTYPE_LEGS", stats = { int = 14, sta = 14 } },
				[99431] = { id = 99431, name = "Bear Cloth Pants",      reqLv = 44, ilvl = 49, q = 2, cid = 4, sub = 1, equipLoc = "INVTYPE_LEGS", stats = { str = 16, sta = 16 } },
				[99432] = { id = 99432, name = "Eagle Peer Pants",      reqLv = 44, ilvl = 49, q = 2, cid = 4, sub = 1, equipLoc = "INVTYPE_LEGS", stats = { int = 15, sta = 15 } },
			}
			ArmoryData.GetItem = function(id) return syn[id] or prevGetItem(id) end
			if ns.BoECatalog then
				ns.BoECatalog.GetItem = function(id) return syn[id] or (prevBoEGet and prevBoEGet(id)) end
			end

			ArmoryDB.Init(_G.MerchantMasterDB)
			Store.Init()
			ArmoryDB.BeginScanSession(econ)
			ArmoryDB.IngestBrowseBatch({
				{ itemID = 99401, itemKey = { itemID = 99401, itemLevel = 55, itemSuffix = 0 }, minPrice = 25000, totalQuantity = 1 },
				{ itemID = 99402, itemKey = { itemID = 99402, itemLevel = 55, itemSuffix = 0 }, minPrice = 3000,  totalQuantity = 2 },
				{ itemID = 99410, itemKey = { itemID = 99410, itemLevel = 55, itemSuffix = 14336 }, minPrice = 25000, totalQuantity = 1 },
				{ itemID = 99411, itemKey = { itemID = 99411, itemLevel = 55, itemSuffix = 0 }, minPrice = 10000, totalQuantity = 1 },
				{ itemID = 99412, itemKey = { itemID = 99412, itemLevel = 55, itemSuffix = 0 }, minPrice = 80000, totalQuantity = 2 },
				{ itemID = 99420, itemKey = { itemID = 99420, itemLevel = 57, itemSuffix = 0 }, minPrice = 30000, totalQuantity = 1 },
				{ itemID = 99421, itemKey = { itemID = 99421, itemLevel = 57, itemSuffix = 0 }, minPrice = 50000, totalQuantity = 2 },
				{ itemID = 99430, itemKey = { itemID = 99430, itemLevel = 49, itemSuffix = 0 }, minPrice = 20000, totalQuantity = 1 },
				{ itemID = 99431, itemKey = { itemID = 99431, itemLevel = 49, itemSuffix = 0 }, minPrice = 5000,  totalQuantity = 2 },
				{ itemID = 99432, itemKey = { itemID = 99432, itemLevel = 49, itemSuffix = 0 }, minPrice = 60000, totalQuantity = 2 },
			}, econ)
			ArmoryDB.FinishBrowseScan(econ, false)

			local function seedD(id, ilv, ask)
				local str = string.format("v1:%d,%d,%d,%d,2,3;%d,%d,%d,%d,2,3;%d,%d,%d,%d,2,3",
					dayNum - 3, ask, ask, ask, dayNum - 2, ask, ask, ask, dayNum - 1, ask, ask, ask)
				_G.MerchantMasterDB.armoryVariantHist[econ][tostring(id)] = str
				_G.MerchantMasterDB.armoryVariantHist[econ][ArmoryDB.MakeKey(id, ilv, 0)] = str
			end
			seedD(99401, 55, 220000)
			-- Give 99402 today depth with Ask#1=3000 (30s) and Ask#2=990000 (99g wick!) vs body=3500
			local s9402 = string.format("v1:%d,3500,3500,3600,2,3;%d,3500,3500,3600,2,3;%d,3000,3000,990000,2,3", dayNum - 2, dayNum - 1, dayNum)
			_G.MerchantMasterDB.armoryVariantHist[econ]["99402"] = s9402
			_G.MerchantMasterDB.armoryVariantHist[econ][ArmoryDB.MakeKey(99402, 55, 0)] = s9402
			seedD(99410, 55, 220000)
			_G.MerchantMasterDB.armoryVariantHist[econ][ArmoryDB.MakeKey(99410, 0, 14336)] =
				string.format("v1:%d,220000,220000,220000,2,3;%d,220000,220000,220000,2,3;%d,220000,220000,220000,2,3", dayNum - 3, dayNum - 2, dayNum - 1)
			_G.MerchantMasterDB.armoryVariantHist[econ][ArmoryDB.MakeKey(99410, 55, 14336)] =
				_G.MerchantMasterDB.armoryVariantHist[econ][ArmoryDB.MakeKey(99410, 0, 14336)]
			seedD(99420, 57, 220000)
			seedD(99430, 49, 180000)
			ArmoryDB.Init(_G.MerchantMasterDB)

			EFE.Invalidate()
			local dsComp = EFE.BuildDataset({ econKey = econ, forceRebuild = true })
			local rWickTgt = dsComp.rowsByKey["99401"] or dsComp.rowsByKey[ArmoryDB.MakeKey(99401, 55, 0)]
			local rFireTgt = dsComp.rowsByKey[ArmoryDB.MakeKey(99410, 0, 14336)] or dsComp.rowsByKey[ArmoryDB.MakeKey(99410, 55, 14336)]
			local rFalch   = dsComp.rowsByKey["99420"] or dsComp.rowsByKey[ArmoryDB.MakeKey(99420, 57, 0)]
			local rEagle   = dsComp.rowsByKey["99430"] or dsComp.rowsByKey[ArmoryDB.MakeKey(99430, 49, 0)]

			-- L3947: 99402 [30s, 99g] wick MUST NOT promote 99g into 99401's CompCap!
			check(rWickTgt and rWickTgt.safeExitCap <= 200000 and (rWickTgt.compCeilingCopper or 9999999) < 900000,
				"G24B-L3947: Ask#2 99g wick on 99402 never promoted into sibling 99401 CompCap (got cap=" .. tostring(rWickTgt and rWickTgt.compCeilingCopper) .. ")")

			-- L1a lowball immunity: skips 1u 10k lowball (99411) and anchors on 80k real peer (99412 -> 76k)!
			eq(rFireTgt.compCeilingSource, "L1a", "G24B-L1a: Fire Cowl capped by L1a")
			eq(rFireTgt.compCeilingCopper, math.floor(80000 * 0.95),
				"G24B-L1a: Skips 1-unit 10k lowball (<0.50*80k) and anchors on 80k real peer (76000c)")
			check((rFireTgt.compSubCount or 0) >= 1 and (rFireTgt.compSubCount or 0) <= 12,
				"G24B-compSubCount: Fire Cowl counts qualifying substitutes (got " .. tostring(rFireTgt.compSubCount) .. ")")

			-- L1a caster weapon swap (L4253): 1H Sword (+heal/sp) capped by Dagger (+heal/sp) @ 50k -> 47.5k!
			eq(rFalch.compCeilingSource, "L1a", "G24B-L4253: Caster 1H Sword (+heal/sp) capped by Caster Dagger via L1a")
			eq(rFalch.compCeilingCopper, math.floor(50000 * 0.95),
				"G24B-L4253: Caster weapon cap == floor(50000 * 0.95) == 47500c")

			-- L1b empty-school-power bypass: Eagle Cloth capped by Eagle Peer @ 60k (57k), NEVER by Bear Cloth @ 5k!
			eq(rEagle.compCeilingSource, "L1b", "G24B-L1b: Empty-school Eagle Cloth capped by L1b CASTER_STAT")
			eq(rEagle.compCeilingCopper, math.floor(60000 * 0.95),
				"G24B-L1b: Bear Cloth (int=0 @ 5k) NEVER caps Eagle Cloth; anchors on Eagle Peer (57000c)")

			-- Zero uncapped q == 2 T2-T4 rows invariant across entire dataset!
			local uncappedQ2 = 0
			for _, row in ipairs(dsComp.rows) do
				if (row.quality or 2) == 2 and (row.priceTier or 4) >= 2 then
					if not (row.compCeilingCopper and row.compCeilingCopper > 0) then
						uncappedQ2 = uncappedQ2 + 1
					end
				end
			end
			eq(uncappedQ2, 0, "G24B-L3: Exactly 0 uncapped q==2 T2-T4 rows across entire dataset")
		end)
		ArmoryData.GetItem = prevGetItem
		if ns.BoECatalog then ns.BoECatalog.GetItem = prevBoEGet end
		if not ok24b then error(err24b, 0) end
	end)

	-- 24C. Spiritchaser Staff of Healing (1613:0:14315) LOWBALL_BUY_VERIFY hold vs post-verify admission + UI badges
	withSyntheticEnv(function()
		local econ = "EF-G24-Lowball"
		local ts = 1796083200
		local dayNum = math.floor(ts / 86400)
		local prevLadderFn = ArmoryDB.GetVariantLiveLadder
		local ok24c, err24c = pcall(function()
			_G.time = function() return ts end
			_G.MerchantMasterDB = {}
			_G.MerchantMasterLedgerDB = {}
			ns.DetectActiveEconomy = function() return econ end
			ns.CurrentEconomyInfo = function() return makeEconInfo(econ) end
			ns.GetLinkVerifiedVendorSell = function() return 19139, true, false end
			SniperEngine.GetLinkVerifiedVendorSell = ns.GetLinkVerifiedVendorSell
			ns.GetMultiSourceDemand = function() return { effectiveDailySold = 2.0 } end
			ns.GetItemMarketPrice = function() return 45000, "Mock", 3 end
			ns.ComputeSmartCraftCost = function() return nil end

			ArmoryDB.Init(_G.MerchantMasterDB)
			Store.Init()
			ArmoryDB.BeginScanSession(econ)
			ArmoryDB.IngestBrowseBatch({
				{ itemID = 1613, itemKey = { itemID = 1613, itemLevel = 0, itemSuffix = 14315 }, minPrice = 4500, totalQuantity = 3 },
			}, econ)
			ArmoryDB.FinishBrowseScan(econ, false)
			local kStaff = ArmoryDB.MakeKey(1613, 0, 14315)
			_G.MerchantMasterDB.armoryVariantHist[econ][kStaff] =
				string.format("v1:%d,45000,45000,48000,3,3;%d,45000,45000,48000,3,3;%d,45000,45000,48000,3,3;%d,4500,0,0,3,2",
					dayNum - 3, dayNum - 2, dayNum - 1, dayNum)
			ArmoryDB.Init(_G.MerchantMasterDB)
			ArmoryDB.GetVariantLiveLadder = function() return nil end

			EFE.Invalidate()
			EFUI.Invalidate()
			app.setTab("equip_flipper")
			EFUI.ResetFilters()
			EFUI.SetSubView("opportunities")
			EFUI.SetFilterOption("minProfitCopper", -999999)
			EFUI.SetFilterOption("minRoiPct", -999)
			EFUI.SetFilterOption("maxDmr", 0)
			EFUI.SetFilterOption("hideDepositTraps", true)
			EFUI.Refresh(app.buildEquipFlipperContext({ econInfo = makeEconInfo(econ) }))

			local th = EFUI._test
			local rStaff = th.state.dataset.rowsByKey[kStaff]
			check(rStaff ~= nil, "G24C: Spiritchaser Staff of Healing built")
			eq(rStaff.isLowballVerify, true, "G24C: Browse-only 45s dip vs 4.5g body sets isLowballVerify == true")
			eq(rStaff.isBaitTrap, false, "G24C: LOWBALL_BUY_VERIFY is strictly separated from UPWARD_WICK_BAIT (isBaitTrap == false)")
			eq(rStaff.isReadyFlip, false, "G24C: Unverified Browse lowball held from Ready Flips GP")
			-- Must remain visible under Hide Traps: ON (not deleted as bait!)
			local oppRows = EFUI.GetDisplayedRows("opportunities")
			local sawStaff = false
			for _, rr in ipairs(oppRows) do if rr.variantKey == kStaff then sawStaff = true end end
			eq(sawStaff, true, "G24C: LOWBALL_BUY_VERIFY row remains visible under Hide Traps: ON for 1-click verify")
			local f1 = th.oppTable.scrollBox._frames and th.oppTable.scrollBox._frames[1]
			check(f1 ~= nil, "G24C: Bound UI frame exists for Spiritchaser Staff")
			check(stripWoWColors(f1.cellsByKey.name.fs:GetText()):find("[Low!]", 1, true) ~= nil,
				"G24C: UI renders pure-ASCII [Low!] prefix on LOWBALL_BUY_VERIFY row")
			eq(stripWoWColors(f1.cellsByKey.liveCount.fs:GetText()), "3?",
				"G24C: UI renders amber '3?' Browse Qty (not hardcoded '1?')")
			eq(f1.cellsByKey.actions.buyBtn.fs:GetText(), "Chk",
				"G24C: UI relabels Buy button to 'Chk' on unverified LOWBALL_BUY_VERIFY row")

			-- Now depth-verify Ask #2 = 45000 via live ladder -> admitted!
			ArmoryDB.GetVariantLiveLadder = function(vk, ek)
				if ek == econ and vk == kStaff then
					return { prices = { 4500, 45000, 48000 }, minC = 4500, totalCount = 3, isComplete = true, capped = false, maxScannedPrice = 48000, fetchedAt = ts }
				end
				return nil
			end
			EFE.Invalidate()
			local dsVer = EFE.BuildDataset({ econKey = econ, durationHours = 2, forceRebuild = true })
			local rStaffVer = dsVer.rowsByKey[kStaff]
			eq(rStaffVer.hasDepth, true, "G24C: Post-verify live ladder sets hasDepth == true")
			eq(rStaffVer.isLowballVerify, true, "G24C: Post-verify retains isLowballVerify == true")
			check(rStaffVer.confGrade == "B" or rStaffVer.confGrade == "C",
				"G24C: Post-verify snipe admitted up to Conf B (got " .. tostring(rStaffVer.confGrade) .. ")")
			check(rStaffVer.safeExitCap >= 35000, "G24C: Post-verify Ask#2=45k unlocks >6x real exit cap vs 5625c Browse cap (got " .. tostring(rStaffVer.safeExitCap) .. ")")
			EFUI.ResetFilters()
		end)
		ArmoryDB.GetVariantLiveLadder = prevLadderFn
		if not ok24c then error(err24c, 0) end
	end)

	-- 24D. 2h/8h UI toggle end-to-end + Competing-Risks 0 vs 2+ rivals + 6 Genuine T3 Survivors
	withSyntheticEnv(function()
		local econ = "EF-G24-DurSurv"
		local ts = 1796083200
		local dayNum = math.floor(ts / 86400)
		_G.time = function() return ts end
		_G.MerchantMasterDB = {}
		_G.MerchantMasterLedgerDB = {}
		ns.DetectActiveEconomy = function() return econ end
		ns.CurrentEconomyInfo = function() return makeEconInfo(econ) end
		ns.GetMultiSourceDemand = function() return { effectiveDailySold = 12.0 } end
		ns.GetItemMarketPrice = function() return 18000, "Mock", 3 end
		ns.ComputeSmartCraftCost = function() return nil end
		ns.GetLinkVerifiedVendorSell = function(iid)
			if iid == 10268 then return 14758, true, false end
			if iid == 15683 then return 12666, true, false end
			if iid == 14932 then return 11784, true, false end
			if iid == 15391 then return 12178, true, false end
			if iid == 14302 then return 6517,  true, false end
			if iid == 10161 then return 12713, true, false end
			return 12000, true, false
		end
		SniperEngine.GetLinkVerifiedVendorSell = ns.GetLinkVerifiedVendorSell

		ArmoryDB.Init(_G.MerchantMasterDB)
		Store.Init()
		-- Seed warm T2 peer cohorts for 'of Magic', 'of Healing', 'of Fiery Wrath', 'of Intellect' in 50_59
		-- using real 50_59 items + the 6 genuine T3 survivors!
		ArmoryDB.BeginScanSession(econ)
		ArmoryDB.IngestBrowseBatch({
			-- 6 genuine T3 survivors (no direct hist -> T3 peer estimate!)
			{ itemID = 10268, itemKey = { itemID = 10268, itemLevel = 0, itemSuffix = 14314 }, minPrice = 20000, totalQuantity = 1 }, -- Masterwork Gauntlets of Magic
			{ itemID = 15683, itemKey = { itemID = 15683, itemLevel = 0, itemSuffix = 14314 }, minPrice = 18000, totalQuantity = 1 }, -- Triumphant Girdle of Magic
			{ itemID = 14932, itemKey = { itemID = 14932, itemLevel = 0, itemSuffix = 14315 }, minPrice = 20000, totalQuantity = 1 }, -- Heroic Greaves of Healing
			{ itemID = 15391, itemKey = { itemID = 15391, itemLevel = 0, itemSuffix = 14315 }, minPrice = 18000, totalQuantity = 1 }, -- Jadefire Cap of Healing
			{ itemID = 14302, itemKey = { itemID = 14302, itemLevel = 0, itemSuffix = 14336 }, minPrice = 15000, totalQuantity = 2 }, -- Bonecaster's Gloves of Fiery Wrath
			{ itemID = 10161, itemKey = { itemID = 10161, itemLevel = 0, itemSuffix = 14309 }, minPrice = 20000, totalQuantity = 2 }, -- Mercurial Gauntlets of Intellect
			-- Clean base anchors (no-suffix) at realistic 50_59 ask levels so L2 P90 reflects real 50_59 AH (60k-75k)
			{ itemID = 10268, itemKey = { itemID = 10268, itemLevel = 0, itemSuffix = 0 }, minPrice = 62000, totalQuantity = 2 },
			{ itemID = 15683, itemKey = { itemID = 15683, itemLevel = 0, itemSuffix = 0 }, minPrice = 58000, totalQuantity = 2 },
			{ itemID = 14932, itemKey = { itemID = 14932, itemLevel = 0, itemSuffix = 0 }, minPrice = 55000, totalQuantity = 2 },
			{ itemID = 15391, itemKey = { itemID = 15391, itemLevel = 0, itemSuffix = 0 }, minPrice = 52000, totalQuantity = 2 },
			{ itemID = 14302, itemKey = { itemID = 14302, itemLevel = 0, itemSuffix = 0 }, minPrice = 48000, totalQuantity = 2 },
			{ itemID = 10161, itemKey = { itemID = 10161, itemLevel = 0, itemSuffix = 0 }, minPrice = 65000, totalQuantity = 2 },
		}, econ)
		ArmoryDB.FinishBrowseScan(econ, false)

		-- Seed 3d depth-verified T2 history + today's live count so solo (0 rivals) vs rival (liveCount=2) are exact
		local kMast  = ArmoryDB.MakeKey(10268, 0, 14314)
		local kTriu  = ArmoryDB.MakeKey(15683, 0, 14314)
		local kHero  = ArmoryDB.MakeKey(14932, 0, 14315)
		local kJade  = ArmoryDB.MakeKey(15391, 0, 14315)
		local kBone  = ArmoryDB.MakeKey(14302, 0, 14336)
		local kMerc  = ArmoryDB.MakeKey(10161, 0, 14309)
		local function seedMulti(vk, ask, todayMin, todayQty)
			_G.MerchantMasterDB.armoryVariantHist[econ][vk] =
				string.format("v1:%d,%d,%d,%d,2,3;%d,%d,%d,%d,2,3;%d,%d,%d,%d,2,3;%d,%d,0,0,%d,2",
					dayNum - 3, ask, ask, ask, dayNum - 2, ask, ask, ask, dayNum - 1, ask, ask, ask, dayNum, todayMin, todayQty)
		end
		seedMulti(kMast, 65000, 20000, 1) -- T2 55.25k, buy 20k, dep8h=2951, solo -> DMR ~25% (amber caution) -> READY at 8h & 2h!
		seedMulti(kTriu, 60000, 18000, 1) -- T2 51k, buy 18k, dep8h=2533, solo -> DMR ~23% -> READY at 8h & 2h!
		seedMulti(kHero, 55000, 20000, 1) -- Heroic Greaves of Healing -> positive net
		seedMulti(kJade, 53000, 18000, 1) -- Jadefire Cap of Healing -> positive net
		seedMulti(kBone, 45000, 15000, 2) -- Bonecaster's Gloves of Fiery Wrath -> positive net, 1 rival!
		-- Mercurial Gauntlets of Intellect (real DB2 sellPrice=12713, B_single_niche 0.80x haircut, 1 rival):
		-- trapped at 8h (DMR ~44%>35%), emits suggest2hHint, and rescued at 2h (DMR ~26%<=35%)!
		seedMulti(kMerc, 72000, 20000, 2)
		ArmoryDB.Init(_G.MerchantMasterDB)

		EFE.Invalidate()
		EFUI.Invalidate()
		app.setTab("equip_flipper")
		EFUI.ResetFilters()
		EFUI.SetSubView("opportunities")
		EFUI.Refresh(app.buildEquipFlipperContext({ econInfo = makeEconInfo(econ) }))

		local th = EFUI._test
		local ds8 = th.state.dataset
		eq(ds8.durationHours, 8, "G24D: Initial UI build uses S.filters.durationHours == 8")
		local rMast8 = ds8.rowsByKey[kMast]
		local rTriu8 = ds8.rowsByKey[kTriu]
		local rHero8 = ds8.rowsByKey[kHero]
		local rJade8 = ds8.rowsByKey[kJade]
		local rBone8 = ds8.rowsByKey[kBone]
		local rMerc8 = ds8.rowsByKey[kMerc]

		check(rMast8 and rMast8.isReadyFlip == true and (rMast8.netProfit or 0) >= 15000,
			"G24D: Masterwork Gauntlets of Magic survives as Ready Flip at 8h (net=" .. tostring(rMast8 and rMast8.netProfit) .. ", dmr=" .. tostring(rMast8 and rMast8.dmr) .. ")")
		check(rTriu8 and rTriu8.isReadyFlip == true and (rTriu8.netProfit or 0) >= 15000,
			"G24D: Triumphant Girdle of Magic survives as Ready Flip at 8h (net=" .. tostring(rTriu8 and rTriu8.netProfit) .. ")")
		check(rHero8 and (rHero8.netProfit or 0) > 10000 and rHero8.isBaitTrap == false,
			"G24D: Heroic Greaves of Healing preserves honest positive net (net=" .. tostring(rHero8 and rHero8.netProfit) .. ")")
		check(rJade8 and (rJade8.netProfit or 0) > 10000 and rJade8.isBaitTrap == false,
			"G24D: Jadefire Cap of Healing preserves honest positive net (net=" .. tostring(rJade8 and rJade8.netProfit) .. ")")
		check(rBone8 and (rBone8.netProfit or 0) > 10000 and rBone8.isBaitTrap == false,
			"G24D: Bonecaster's Gloves of Fiery Wrath preserves honest positive net (net=" .. tostring(rBone8 and rBone8.netProfit) .. ")")
		-- Competing-risks honesty: 0 rivals (Masterwork solo) vs 1+ rivals (Bonecaster/Mercurial liveCount=2)
		check((rMast8.undercutRiskPct or 0) < (rBone8.undercutRiskPct or 0),
			"G24D: Competing-risks undercutRiskPct strictly higher with rivals (0 rivals=" .. tostring(rMast8.undercutRiskPct) .. "% vs rivals=" .. tostring(rBone8.undercutRiskPct) .. "%)")
		check(rMerc8.isDepositTrap == true and rMerc8.suggest2hHint == true,
			"G24D: Mercurial Gauntlets trapped at 8h (dmr=" .. tostring(rMerc8.dmr) .. ") and emits suggest2hHint == true")

		-- End-to-end 2h UI toggle MUST rebuild dataset with durationHours == 2 and rescue Mercurial!
		EFUI.SetFilterOption("durationHours", 2)
		local ds2 = th.state.dataset
		check(ds2 ~= nil and ds2 ~= ds8, "G24D: Toggling UI durationHours 8 -> 2 rebuilds dataset (not hardcoded 8!)")
		eq(ds2.durationHours, 2, "G24D: Rebuilt dataset has ds.durationHours == 2")
		local rMerc2 = ds2.rowsByKey[kMerc]
		local rMast2 = ds2.rowsByKey[kMast]
		eq(rMerc2.durationHours, 2, "G24D: Rebuilt row has durationHours == 2")
		check(rMerc2.depPerRelist < rMerc8.depPerRelist,
			"G24D: 2h toggle cuts depPerRelist by 4x (" .. tostring(rMerc8.depPerRelist) .. " -> " .. tostring(rMerc2.depPerRelist) .. ")")
		check((rMerc2.undercutRiskPct or 0) < (rMerc8.undercutRiskPct or 0),
			"G24D: 2h toggle reduces competing-risks undercutRiskPct (" .. tostring(rMerc8.undercutRiskPct) .. "% -> " .. tostring(rMerc2.undercutRiskPct) .. "%)")
		eq(rMerc2.isDepositTrap, false, "G24D: 2h toggle rescues Mercurial Gauntlets from 8h deposit trap!")
		check((rMerc2.netProfit or 0) > (rMerc8.netProfit or 0), "G24D: 2h toggle increases netProfit on high-churn item")
		eq(rMast2.isReadyFlip, true, "G24D: Masterwork Gauntlets of Magic stays Ready at 2h duration")

		-- ResetFilters restores durationHours == 8 and rebuilds back to 8h
		EFUI.ResetFilters()
		eq(th.state.filters.durationHours, 8, "G24D: ResetFilters restores S.filters.durationHours == 8")
		eq(th.state.dataset.durationHours, 8, "G24D: ResetFilters rebuilds dataset back to durationHours == 8")
	end)

	-- 24E. T-D10 Crafted-Glut V2 via ns.CraftDefense + ApplyViewFilters baseListed preservation
	withSyntheticEnv(function()
		local econ = "EF-G24-CraftV2"
		local ts = 1796083200
		local dayNum = math.floor(ts / 86400)
		local prevGetItem = ArmoryData.GetItem
		local prevBoEGet = ns.BoECatalog and ns.BoECatalog.GetItem
		local prevCraftPool = ArmoryData.GetCraftSuffixPool
		local prevRecipes = ns.RECIPES_BY_OUTPUT
		local prevQLA = ns.QueryLiveAH
		local prevQLS = ns.QueryLocalSnapshot
		local prevCDLvl = ns.CraftDefense.ClassifyLevelingByproduct
		local prevCDCost = ns.CraftDefense.GetNormalizedCraftCost

		local ok24e, err24e = pcall(function()
			_G.time = function() return ts end
			_G.MerchantMasterDB = {}
			_G.MerchantMasterLedgerDB = {}
			ns.DetectActiveEconomy = function() return econ end
			ns.CurrentEconomyInfo = function() return makeEconInfo(econ) end
			ns.GetLinkVerifiedVendorSell = function() return 4000, true, false end
			SniperEngine.GetLinkVerifiedVendorSell = ns.GetLinkVerifiedVendorSell
			ns.GetMultiSourceDemand = function() return { effectiveDailySold = 2.0 } end
			ns.GetItemMarketPrice = function() return 50000, "Mock", 3 end
			ns.ComputeSmartCraftCost = function() return nil end

			local syn = {
				-- 99501: Leveling byproduct craft bought below mats -> MUST stay LEVELING_DUMP (NEVER waived!)
				[99501] = { id = 99501, name = "Leveling Dump Bracers", reqLv = 38, ilvl = 43, q = 2, cid = 4, sub = 2, equipLoc = "INVTYPE_WRIST", stats = { agi = 8 } },
				-- 99502: Random-roll dud suffix (of Fire Protection at Lv 35 -> D_trash) bought below mats -> DUD_ROLL_DUMP, Conf D!
				[99502] = { id = 99502, name = "Dud Roll Gloves",       reqLv = 35, ilvl = 40, q = 2, cid = 4, sub = 1, equipLoc = "INVTYPE_HANDS", stats = { sta = 4 } },
				-- 99503: Verified Moat M2 below-mat bargain (buy 70k <= 0.80 * 100k mats) -> isBelowMatSteal == true, [<MAT]!
				[99503] = { id = 99503, name = "Moat Bargain Robe",     reqLv = 55, ilvl = 60, q = 3, cid = 4, sub = 1, equipLoc = "INVTYPE_ROBE",  stats = { sp = 28 } },
				-- 99504: Mooncloth CD-intermediate craft (14342 Mooncloth cd>=3600 MUST use AH price 25g, NOT cheap Felcloth!)
				[99504] = { id = 99504, name = "Mooncloth Vest",        reqLv = 56, ilvl = 61, q = 3, cid = 4, sub = 1, equipLoc = "INVTYPE_CHEST", stats = { heal = 35 } },
			}
			ArmoryData.GetItem = function(id) return syn[id] or prevGetItem(id) end
			if ns.BoECatalog then
				ns.BoECatalog.GetItem = function(id) return syn[id] or (prevBoEGet and prevBoEGet(id)) end
			end
			ArmoryData.GetCraftSuffixPool = function(id)
				if id == 99502 then return { count = 20 } end
				return prevCraftPool(id)
			end
			ns.RECIPES_BY_OUTPUT = {
				[99501] = { { reagents = { { 4304, 4 } }, numMade = 1, skill = 215, source = "trainer" } },
				[99502] = { { reagents = { { 4304, 4 } }, numMade = 1, skill = 220, source = "trainer" } },
				[99503] = { { reagents = { { 14342, 1 } }, numMade = 1, skill = 300, source = "world", acq = "drop" } },
				[99504] = { { reagents = { { 14342, 2 } }, numMade = 1, skill = 300, source = "vendor" } },
				[14342] = { { reagents = { { 14256, 2 } }, numMade = 1, skill = 250, cd = 345600 } }, -- 4-day Mooncloth CD!
			}
			ns.QueryLiveAH = function(rid)
				if rid == 4304 then return 10000, { price = 10000, qty = 40, at = ts }, ts end   -- Thick Leather 1g
				if rid == 14342 then return 100000, { price = 100000, qty = 10, at = ts }, ts end -- Mooncloth 10g
				if rid == 14256 then return 5000, { price = 5000, qty = 40, at = ts }, ts end     -- Cheap Felcloth 50s
				return nil
			end
			ns.QueryLocalSnapshot = function() return nil, nil end
			ns.CraftDefense.ClassifyLevelingByproduct = function(iid)
				if iid == 99501 then return true, "LEVELING_DUMP", nil, 0, 0, 0 end
				return false, "NONE", nil, 0, 0, 0
			end

			ArmoryDB.Init(_G.MerchantMasterDB)
			Store.Init()
			ArmoryDB.BeginScanSession(econ)
			ArmoryDB.IngestBrowseBatch({
				{ itemID = 99501, itemKey = { itemID = 99501, itemLevel = 43, itemSuffix = 0 },     minPrice = 20000,  totalQuantity = 2 },
				{ itemID = 99502, itemKey = { itemID = 99502, itemLevel = 40, itemSuffix = 14321 }, minPrice = 15000,  totalQuantity = 1 },
				{ itemID = 99503, itemKey = { itemID = 99503, itemLevel = 60, itemSuffix = 0 },     minPrice = 70000,  totalQuantity = 1 },
				{ itemID = 99504, itemKey = { itemID = 99504, itemLevel = 61, itemSuffix = 0 },     minPrice = 140000, totalQuantity = 1 },
			}, econ)
			ArmoryDB.FinishBrowseScan(econ, false)
			local k9501 = ArmoryDB.MakeKey(99501, 43, 0)
			local k9502 = ArmoryDB.MakeKey(99502, 40, 14321)
			local k9503 = ArmoryDB.MakeKey(99503, 60, 0)
			local k9504 = ArmoryDB.MakeKey(99504, 61, 0)
			local function seedC(k, altK, ask)
				local str = string.format("v1:%d,%d,%d,%d,2,3;%d,%d,%d,%d,2,3;%d,%d,%d,%d,2,3",
					dayNum - 3, ask, ask, ask, dayNum - 2, ask, ask, ask, dayNum - 1, ask, ask, ask)
				_G.MerchantMasterDB.armoryVariantHist[econ][k] = str
				if altK then _G.MerchantMasterDB.armoryVariantHist[econ][altK] = str end
			end
			seedC("99501", k9501, 60000)
			seedC(ArmoryDB.MakeKey(99502, 0, 14321), k9502, 60000)
			seedC("99503", k9503, 150000)
			seedC("99504", k9504, 240000)
			ArmoryDB.Init(_G.MerchantMasterDB)

			EFE.Invalidate()
			local dsC = EFE.BuildDataset({ econKey = econ, forceRebuild = true })
			local rLvl  = dsC.rowsByKey["99501"] or dsC.rowsByKey[k9501]
			local rDud  = dsC.rowsByKey[ArmoryDB.MakeKey(99502, 0, 14321)] or dsC.rowsByKey[k9502]
			local rMat  = dsC.rowsByKey["99503"] or dsC.rowsByKey[k9503]
			local rMoon = dsC.rowsByKey["99504"] or dsC.rowsByKey[k9504]

			eq(rLvl.isCraftedGlut, true, "G24E: Leveling byproduct NEVER waived even when bought below mats (2g < 4g)")
			eq(rLvl.craftRiskCode, "LEVELING_DUMP", "G24E: Leveling byproduct tagged LEVELING_DUMP")
			eq(rLvl.confGrade, "D", "G24E: LEVELING_DUMP forced to Conf D")

			eq(rDud.isCraftedGlut, true, "G24E: Dud-roll D_trash craft flagged isCraftedGlut == true")
			eq(rDud.craftRiskCode, "DUD_ROLL_DUMP", "G24E: Dud-roll craft tagged DUD_ROLL_DUMP")
			eq(rDud.confGrade, "D", "G24E: DUD_ROLL_DUMP forced to Conf D")

			eq(rMat.isCraftedGlut, false, "G24E: Verified <=0.80 below-mat bargain NOT glutted")
			eq(rMat.isBelowMatSteal, true, "G24E: Verified <=0.80 below-mat bargain sets isBelowMatSteal == true")
			eq(rMat.craftRiskCode, "BELOW_MAT", "G24E: Verified below-mat bargain tagged BELOW_MAT")

			-- Mooncloth CD-intermediate guard: 2x Mooncloth @ 10g == 200,000c (NEVER 4x Felcloth @ 50s = 20,000c!)
			eq(rMoon.baseCraftCost, 200000, "G24E: CD-intermediate Mooncloth (cd>=3600) preserves AH cost 200,000c (never Felcloth 20,000c)")
			eq(rMoon.isBelowMatSteal, true, "G24E: Mooncloth Vest @ 14g (<0.80 * 20g) recognized as genuine BELOW_MAT bargain")

			-- ApplyViewFilters preserves baseListed (regression fix for L6098 wiping baseListed!)
			rMat.baseListed = 12
			EFE.ApplyViewFilters(dsC, { minProfitCopper = 20000, _force = true })
			eq(rMat.baseListed, 12, "G24E: ApplyViewFilters preserves row.baseListed (never wipes to nil/0)")

			-- UI [<MAT] prefix tag renders on verified below-mat bargain
			local dummyName = { fs = { SetText = function(self, s) self._t = s end, GetText = function(self) return self._t or "" end } }
			uiH.bindOppRow({ _efInit = true, _layoutEpoch = EFUI._test.oppTable._layoutEpoch, cellsByKey = { name = dummyName } }, rMat, EFUI._test.oppTable)
			check(stripWoWColors(dummyName.fs:GetText()):find("[<MAT]", 1, true) ~= nil,
				"G24E: UI renders pure-ASCII [<MAT] prefix on verified below-mat bargain (got " .. tostring(stripWoWColors(dummyName.fs:GetText())) .. ")")
		end)
		ArmoryData.GetItem = prevGetItem
		if ns.BoECatalog then ns.BoECatalog.GetItem = prevBoEGet end
		ArmoryData.GetCraftSuffixPool = prevCraftPool
		ns.RECIPES_BY_OUTPUT = prevRecipes
		ns.QueryLiveAH = prevQLA
		ns.QueryLocalSnapshot = prevQLS
		ns.CraftDefense.ClassifyLevelingByproduct = prevCDLvl
		ns.CraftDefense.GetNormalizedCraftCost = prevCDCost
		if not ok24e then error(err24e, 0) end
	end)

	-- 24F. Hard Floor Metrics: dynFlags>0 bare-link skip (18340), est-epic exclusion & FLOOR_SAFE 2h reconciliation
	withSyntheticEnv(function()
		local econ = "EF-G24-HardFloor"
		local ts = 1796083200
		local dayNum = math.floor(ts / 86400)
		local prevGetItem = ArmoryData.GetItem
		local prevBoEGet = ns.BoECatalog and ns.BoECatalog.GetItem
		local prevHF = ns.CraftDefense.ComputeHardFloorMetrics
		local ok24f, err24f = pcall(function()
			_G.time = function() return ts end
			_G.MerchantMasterDB = {}
			_G.MerchantMasterLedgerDB = {}
			ns.DetectActiveEconomy = function() return econ end
			ns.CurrentEconomyInfo = function() return makeEconInfo(econ) end
			ns.GetMultiSourceDemand = function() return { effectiveDailySold = 2.0 } end
			ns.GetItemMarketPrice = function() return 50000, "Mock", 3 end
			ns.ComputeSmartCraftCost = function() return nil end
			-- Mock GetLinkVerifiedVendorSell returning 99999c for bare "item:18340" - MUST be skipped because 18340 has dynFlags=3!
			ns.GetLinkVerifiedVendorSell = function(iid)
				if iid == 18340 then return 99999, true, false end
				if iid == 99601 then return nil, false, false end -- est epic
				if iid == 99602 then return 30000, true, false end -- q=2 high-dep FLOOR_SAFE item
				return 5000, true, false
			end
			SniperEngine.GetLinkVerifiedVendorSell = ns.GetLinkVerifiedVendorSell

			local syn = {
				[99601] = { id = 99601, name = "Est Epic Ring",   reqLv = 60, ilvl = 65, q = 4, cid = 4, sub = 0, equipLoc = "INVTYPE_FINGER", sellPrice = 45000, sellSource = "est", stats = { sp = 25 } },
				[99602] = { id = 99602, name = "Floor Safe Axe",  reqLv = 55, ilvl = 60, q = 2, cid = 2, sub = 1, equipLoc = "INVTYPE_2HWEAPON", sellPrice = 30000, stats = { str = 20 } },
			}
			ArmoryData.GetItem = function(id) return syn[id] or prevGetItem(id) end
			if ns.BoECatalog then
				ns.BoECatalog.GetItem = function(id) return syn[id] or (prevBoEGet and prevBoEGet(id)) end
			end

			ArmoryDB.Init(_G.MerchantMasterDB)
			Store.Init()
			ArmoryDB.BeginScanSession(econ)
			ArmoryDB.IngestBrowseBatch({
				{ itemID = 18340, itemKey = { itemID = 18340, itemLevel = 0, itemSuffix = 0 }, minPrice = 50000, totalQuantity = 1 },
				{ itemID = 99601, itemKey = { itemID = 99601, itemLevel = 65, itemSuffix = 0 }, minPrice = 80000, totalQuantity = 1 },
				{ itemID = 99602, itemKey = { itemID = 99602, itemLevel = 60, itemSuffix = 0 }, minPrice = 31000, totalQuantity = 1 },
			}, econ)
			ArmoryDB.FinishBrowseScan(econ, false)
			local k9602 = ArmoryDB.MakeKey(99602, 60, 0)
			local s9602 = string.format("v1:%d,80000,80000,82000,2,3;%d,80000,80000,82000,2,3;%d,80000,80000,82000,2,3",
				dayNum - 3, dayNum - 2, dayNum - 1)
			_G.MerchantMasterDB.armoryVariantHist[econ]["99602"] = s9602
			_G.MerchantMasterDB.armoryVariantHist[econ][k9602] = s9602
			ArmoryDB.Init(_G.MerchantMasterDB)

			-- For 99602, ensure ComputeHardFloorMetrics returns FLOOR_SAFE (30k vendor floor vs 31k buy = 96.7% recovery!)
			EFE.Invalidate()
			local dsHF = EFE.BuildDataset({ econKey = econ, durationHours = 8, forceRebuild = true })
			local r18340 = dsHF.rowsByKey["18340"]
			local rEstEp = dsHF.rowsByKey["99601"] or dsHF.rowsByKey[ArmoryDB.MakeKey(99601, 65, 0)]
			local rFlSaf = dsHF.rowsByKey["99602"] or dsHF.rowsByKey[k9602]

			check(r18340 ~= nil, "G24F: 18340 (Eidolon Talisman, dynFlags=3) built")
			check(r18340.vendorSellSource ~= "live", "G24F: dynFlags>0 skips bare 'item:18340' live vendorSell query (got " .. tostring(r18340.vendorSellSource) .. ")")
			eq(r18340.needsLiveHydration, true, "G24F: dynFlags>0 keeps needsLiveHydration == true")
			eq(r18340.vendorSell, 28853, "G24F: 18340 uses DB2 sellPrice 28853c (never mocked bare-link 99999c)")

			check(rEstEp ~= nil, "G24F: Est-epic 99601 built")
			eq(rEstEp.vendorSellSource, "est", "G24F: 99601 retains vendorSellSource == 'est'")
			eq(rEstEp.hardFloorCopper, 0, "G24F: sellSource=='est' epic excluded from vendor hardFloorCopper (0)")

			check(rFlSaf ~= nil, "G24F: Floor-safe q=2 99602 built")
			check((rFlSaf.hardFloorCopper or 0) >= 30000 and rFlSaf.hardFloorTier == "FLOOR_SAFE",
				"G24F: 99602 resolves hardFloorTier == 'FLOOR_SAFE' (got tier=" .. tostring(rFlSaf.hardFloorTier) .. ", hf=" .. tostring(rFlSaf.hardFloorCopper) .. ")")
			eq(rFlSaf.isDepositTrap, false, "G24F: FLOOR_SAFE 2h reconciliation clears isDepositTrap to amber caution")
			eq(rFlSaf.isDmrCaution, true, "G24F: FLOOR_SAFE 2h reconciliation marks isDmrCaution == true")
			eq(rFlSaf.needsShortDuration, true, "G24F: FLOOR_SAFE 2h reconciliation marks needsShortDuration == true")

			-- 24G. Pass 5 row key count <= 61 (< 64 Lua 5.1 hash slab) across ALL rows + worst-case maximal row!
			local maxKeys = 0
			local maxKeyRow = nil
			for _, r in ipairs(dsHF.rows) do
				local kc = countRawKeys(r)
				if kc > maxKeys then maxKeys = kc; maxKeyRow = r.variantKey end
			end
			check(maxKeys <= 61, string.format("G24G: Every Pass 5 row stays <= 61 keys (< 64 slab; max=%d on %s)", maxKeys, tostring(maxKeyRow)))
		end)
		ArmoryData.GetItem = prevGetItem
		if ns.BoECatalog then ns.BoECatalog.GetItem = prevBoEGet end
		ns.CraftDefense.ComputeHardFloorMetrics = prevHF
		if not ok24f then error(err24f, 0) end
	end)

	-- 24G-ext. Worst-case Pass 5 key count <= 61 + UI 0-frame-alloc re-render + 5-line tooltip waterfall & >999% ROI clamp
	withSyntheticEnv(function()
		local econ = "EF-G24-PerfUI"
		local ts = 1796083200
		local dayNum = math.floor(ts / 86400)
		local prevLadderFn = ArmoryDB.GetVariantLiveLadder
		local prevCancelMap = ns.AHCancelEngine and ns.AHCancelEngine.GetVariantUndercutMap
		local ok24g, err24g = pcall(function()
			_G.time = function() return ts end
			_G.MerchantMasterDB = {}
			_G.MerchantMasterLedgerDB = {}
			ns.DetectActiveEconomy = function() return econ end
			ns.CurrentEconomyInfo = function() return makeEconInfo(econ) end
			ns.GetLinkVerifiedVendorSell = function() return 18000, true, false end
			SniperEngine.GetLinkVerifiedVendorSell = ns.GetLinkVerifiedVendorSell
			ns.GetMultiSourceDemand = function() return { effectiveDailySold = 2.5 } end
			ns.GetItemMarketPrice = function() return 10000, "Mock", 3 end

			ArmoryDB.Init(_G.MerchantMasterDB)
			Store.Init()
			local g24Char = econ .. "-Forever-Max"
			_G.MerchantMasterDB.chars = { [g24Char] = { name = "Max", economy = econ } }
			Store.Append({
				char = g24Char, econ = econ, type = "AH_SELL",
				itemID = 10504, qty = 1, unit = 120000, total = 114000,
				time = ts - 86400, extra = { name = "Green Lens of Shadow Wrath", gross = 120000, fee = 6000 },
			})
			ArmoryDB.BeginScanSession(econ)
			ArmoryDB.IngestBrowseBatch({
				{ itemID = 10504, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 14340 }, minPrice = 50000, totalQuantity = 3 },
				{ itemID = 10025, itemKey = { itemID = 10025, itemLevel = 0,  itemSuffix = 0 },     minPrice = 70000, totalQuantity = 2 },
			}, econ)
			ArmoryDB.FinishBrowseScan(econ, false)
			local kMax = ArmoryDB.MakeKey(10504, 45, 14340)
			_G.MerchantMasterDB.armoryVariantHist[econ][kMax] =
				string.format("v1:%d,120000,120000,130000,3,3;%d,120000,120000,130000,3,3;%d,120000,120000,130000,3,3",
					dayNum - 3, dayNum - 2, dayNum - 1)
			ArmoryDB.Init(_G.MerchantMasterDB)
			ArmoryDB.GetVariantLiveLadder = function(vk, ek)
				if ek == econ and vk == kMax then
					return { prices = { 50000, 95000, 130000 }, minC = 50000, totalCount = 3, isComplete = true, capped = false, maxScannedPrice = 130000, fetchedAt = ts }
				end
				return nil
			end
			if ns.AHCancelEngine then
				ns.AHCancelEngine.GetVariantUndercutMap = function()
					return { ["10504|of Shadow Wrath"] = { itemID = 10504, suffixID = 14340, myBuyout = 95000, marketMin = 50000, undercutBy = 45000 } }
				end
			end

			EFE.Invalidate()
			EFUI.Invalidate()
			app.setTab("equip_flipper")
			EFUI.ResetFilters()
			EFUI.SetSubView("opportunities")
			EFUI.SetFilterOption("hideCraftedGlut", false)
			EFUI.SetFilterOption("minProfitCopper", 0)
			EFUI.SetFilterOption("minRoiPct", 0)
			EFUI.Refresh(app.buildEquipFlipperContext({ econInfo = makeEconInfo(econ) }))
			EFUI.Layout(900, 650, true)

			local th = EFUI._test
			local maxRow = th.state.dataset.rowsByKey[kMax]
			check(maxRow ~= nil, "G24G: Worst-case maximally-populated row built")
			local kcMax = countRawKeys(maxRow)
			check(kcMax <= 61, string.format("G24G: Worst-case Pass 5 row key count == %d <= 61 (< 64 slab)", kcMax))

			-- +0 frame allocations on UI layout and pooled row re-bind!
			local boundFrame = th.oppTable.scrollBox._frames and th.oppTable.scrollBox._frames[1]
			check(boundFrame ~= nil, "G24G: Pooled row frame available before zero-alloc bind test")
			local origCF = _G.CreateFrame
			local frameAllocs = 0
			_G.CreateFrame = function(...)
				frameAllocs = frameAllocs + 1
				return origCF(...)
			end
			EFUI.Layout(920, 660, true)
			uiH.bindOppRow(boundFrame, maxRow, th.oppTable)
			uiH.bindOppRow(boundFrame, maxRow, th.oppTable)
			_G.CreateFrame = origCF
			eq(frameAllocs, 0, "G24G: +0 CreateFrame allocations during UI layout and pooled row re-render")

			-- 5-line plain-English "Why this price?" waterfall tooltip + >999% ROI clamp + pure ASCII
			local tipLines = {}
			local prevAddLine = _G.GameTooltip.AddLine
			local prevAddDbl = _G.GameTooltip.AddDoubleLine
			_G.GameTooltip.AddLine = function(self, txt, ...)
				tipLines[#tipLines + 1] = tostring(txt or "")
				if prevAddLine then return prevAddLine(self, txt, ...) end
			end
			_G.GameTooltip.AddDoubleLine = function(self, l, r, ...)
				tipLines[#tipLines + 1] = tostring(l or "") .. " | " .. tostring(r or "")
				if prevAddDbl then return prevAddDbl(self, l, r, ...) end
			end
			local hiRoiRow = {
				itemID = 10504, name = "Green Lens of Shadow Wrath", quality = 3, effLv = 45,
				catLabel = "Cloth", priceTier = 2, histDays = 5, histMed = 120000, fairClearPrice = 102000,
				safeExitCap = 95000, targetEvalPrice = 95000, buyCopper = 5000, liveCount = 3,
				hasDepth = false, isLowballVerify = true, wickFlags = 8 + 4,
				isCompCapped = true, compCeilingCopper = 95000, compCeilingSource = "L1a", compCeilingSubName = "Peer Sub", compCeilingAsk = 100000,
				compSubCount = 4, sellOddsPct = 28, confGrade = "C", undercutRiskPct = 18, expRelists = 3.6,
				durationHours = 8, depositUnknown = false, expDepositBurn = 1200, dmr = 0.015,
				netProfit = 84050, roiPct = 1681.0, hardFloorCopper = 4200, hardFloorSource = "vendor",
				hardFloorRecoveryPct = 84, maxLossCopper = 800,
			}
			th.showOpportunityTooltip(th.oppTable, hiRoiRow)
			_G.GameTooltip.AddLine = prevAddLine
			_G.GameTooltip.AddDoubleLine = prevAddDbl
			local allTip = table.concat(tipLines, "\n")
			check(allTip:find("1. Body:", 1, true) ~= nil, "G24G: Waterfall Line 1 (Body) present")
			check(allTip:find("2. Live Wall:", 1, true) ~= nil, "G24G: Waterfall Line 2 (Live Wall) present")
			check(allTip:find("3. Fair Clear:", 1, true) ~= nil and allTip:find("Safe Exit Cap:", 1, true) ~= nil,
				"G24G: Waterfall Line 3 (Fair Clear -> Safe Exit Cap) present")
			check(allTip:find("4. Rivals:", 1, true) ~= nil and allTip:find("UC risk:", 1, true) ~= nil,
				"G24G: Waterfall Line 4 (Rivals / Sell Odds / UC risk) present")
			check(allTip:find("5. Alerts:", 1, true) ~= nil and allTip:find("[UPWARD WICK DROPPED]", 1, true) ~= nil,
				"G24G: Waterfall Line 5 (Alerts) present")
			check(allTip:find(">999%", 1, true) ~= nil and allTip:find("1681%", 1, true) == nil,
				"G24G: Tooltip clamps extreme ROI display at '>999%'")
			local tipNonAscii = 0
			for i = 1, #allTip do
				if string.byte(allTip, i) > 127 then tipNonAscii = tipNonAscii + 1 end
			end
			eq(tipNonAscii, 0, "G24G: Waterfall tooltip output is 100% pure ASCII")
			EFUI.ResetFilters()
		end)
		ArmoryDB.GetVariantLiveLadder = prevLadderFn
		if ns.AHCancelEngine then ns.AHCancelEngine.GetVariantUndercutMap = prevCancelMap end
		if not ok24g then error(err24g, 0) end
	end)

	-- 24H. Stage 3 Review & Test Regressions (P1-1 High Reagent Wick, P1-2 dynFlags Hydration,
	--      P1-3 Peak<=63 & Post<=60/61 Slab on 10504 & 99701, P2-1 Unmapped Suffix, P2-2 Sibling & T4 Parity)
	withSyntheticEnv(function()
		local econ = "EF-G24H-Regressions"
		local ts = 1796083200
		local dayNum = math.floor(ts / 86400)
		local prevGetItem = ArmoryData.GetItem
		local prevBoEGet = ns.BoECatalog and ns.BoECatalog.GetItem
		local prevCraftPool = ArmoryData.GetCraftSuffixPool
		local prevRecipes = ns.RECIPES_BY_OUTPUT
		local prevQLA = ns.QueryLiveAH
		local prevQLS = ns.QueryLocalSnapshot
		local prevLadderFn = ArmoryDB.GetVariantLiveLadder
		local prevCancelMap = ns.AHCancelEngine and ns.AHCancelEngine.GetVariantUndercutMap
		local prevBuildPass5 = efeH.buildPass5Row

		local ok24h, err24h = pcall(function()
			_G.time = function() return ts end
			_G.MerchantMasterDB = {}
			_G.MerchantMasterLedgerDB = {}
			ns.DetectActiveEconomy = function() return econ end
			ns.CurrentEconomyInfo = function() return makeEconInfo(econ) end
			ns.GetMultiSourceDemand = function() return { effectiveDailySold = 2.5 } end
			ns.GetItemMarketPrice = function() return 15000, "Mock", 3 end
			ns.GetLinkVerifiedVendorSell = function() return 18000, true, false end
			SniperEngine.GetLinkVerifiedVendorSell = ns.GetLinkVerifiedVendorSell

			-- 24H-1 (P1-1): Justice Leggings [273908] high reagent wick defense (1u @ 1000g bait + 10u @ 760g swept spike)
			local function evalJustice(p274030, q274030)
				ns.QueryLiveAH = function(rid)
					if rid == 274030 then
						return p274030, { price = p274030, qty = q274030, at = ts }, ts
					end
					return 100000, { price = 100000, qty = 50, at = ts }, ts
				end
				ns.QueryLocalSnapshot = function(rid)
					if rid == 274030 then
						return 760000, { minBuyout = 760000, historical = 760000, qty = 25, numAuctions = 10, updatedAt = ts - 86400 }
					end
					return 100000, { minBuyout = 100000, historical = 100000, qty = 50, numAuctions = 15, updatedAt = ts - 86400 }
				end
				if ns.CraftDefense and ns.CraftDefense.Invalidate then ns.CraftDefense.Invalidate() end
				local cCache = {}
				local cInfo = efeH.evaluateCraftedItem(273908, econ, cCache, ArmoryData, ns.BoECatalog)
				local cand = {
					itemID = 273908, suffixID = 0, category = "plate", effLv = 60, subClassID = 4,
					buyCopper = 9500000, targetEvalPrice = 9500000, liveCount = 1,
					_craft = cInfo, hasRecipe = cInfo.hasRecipe, baseCraftCost = cInfo.baseCraftCost,
					craftCost = cInfo.craftCost, craftPoolCount = 1, craftMoatTier = cInfo.craftMoatTier,
					_baseInfo = { baseListed = 1, salesPerDay = 0.5, snapHistorical = 0, snapMarketValue = 0 },
				}
				efeH.computePass4cCand(cand)
				return cInfo, cand
			end

			local ciNorm, candNorm = evalJustice(760000, 25)
			eq(ciNorm.baseCraftCost, 6100000, "G24H-1: Justice Leggings normal mats == 6,100,000c (610g)")
			eq(candNorm.isCraftedGlut, true, "G24H-1: Justice Leggings normal [274030] 76g qty=25 -> isCraftedGlut == true")
			eq(candNorm.craftRiskCode, "CRAFT_FEEDER", "G24H-1: Justice Leggings normal -> CRAFT_FEEDER")

			local ciBait, candBait = evalJustice(10000000, 1)
			eq(ciBait.craftWickHigh, true, "G24H-1: 1u @ 1000g [274030] bait sets craftWickHigh == true")
			eq(ciBait.baseCraftCost, 6100000, "G24H-1: 1u @ 1000g bait capped to unspiked mats 6,100,000c")
			eq(candBait.isCraftedGlut, true, "G24H-1: 1u @ 1000g bait keeps Justice Leggings isCraftedGlut == true")
			eq(candBait.isBelowMatSteal, false, "G24H-1: 1u @ 1000g bait never flips isBelowMatSteal")
			eq(candBait.craftRiskCode, "CRAFT_FEEDER", "G24H-1: 1u @ 1000g bait stays CRAFT_FEEDER")

			local ciSwept, candSwept = evalJustice(7600000, 10)
			eq(ciSwept.craftWickHigh, true, "G24H-1: 10u @ 760g swept [274030] spike sets craftWickHigh == true")
			eq(ciSwept.baseCraftCost, 6100000, "G24H-1: 10u @ 760g swept spike capped to 6,100,000c")
			eq(candSwept.isBelowMatSteal, false, "G24H-1: 10u @ 760g swept spike (cold histRef=0) NEVER fires false BELOW_MAT")
			eq(candSwept.isCraftedGlut, true, "G24H-1: 10u @ 760g swept spike stays isCraftedGlut == true")
			eq(candSwept.craftRiskCode, "CRAFT_FEEDER", "G24H-1: 10u @ 760g swept spike stays CRAFT_FEEDER")

			-- Preserve downward lowball clamp (role="craft") when 1u reagent lowball is posted at 5g vs 76g hist
			-- Unclamped 5x5g + 230g = 2,550,000c; role="craft" lLo clamps to ~4,604,815c (> 4,000,000c)!
			local ciLow, _ = evalJustice(50000, 1)
			check(ciLow.baseCraftCost ~= nil and ciLow.baseCraftCost > 4000000,
				"G24H-1: 1u @ 5g downward lowball still clamped by role='craft' lower envelope (got " .. tostring(ciLow.baseCraftCost) .. ")")

			-- 24H-2 (P1-2): Eidolon Talisman [18340] (dynFlags=3) PatchHydratedVendorSell bare-link guard
			local mockLinkVerified = true
			ns.GetLinkVerifiedVendorSell = function(iid, lnk)
				if iid == 18340 then return 99999, mockLinkVerified, false end
				return 18000, true, false
			end
			SniperEngine.GetLinkVerifiedVendorSell = ns.GetLinkVerifiedVendorSell

			ArmoryDB.Init(_G.MerchantMasterDB)
			Store.Init()
			ArmoryDB.BeginScanSession(econ)
			ArmoryDB.IngestBrowseBatch({
				{ itemID = 18340, itemKey = { itemID = 18340, itemLevel = 0, itemSuffix = 0 }, minPrice = 50000, totalQuantity = 1 },
			}, econ)
			ArmoryDB.FinishBrowseScan(econ, false)
			ArmoryDB.Init(_G.MerchantMasterDB)
			EFE.Invalidate()
			local dsHyd = EFE.BuildDataset({ econKey = econ, forceRebuild = true })
			local r18340 = dsHyd.rowsByKey["18340"]
			check(r18340 ~= nil, "G24H-2: Eidolon Talisman 18340 row built")
			local origVs = r18340.vendorSell
			eq(origVs, 28853, "G24H-2: 18340 initial vendorSell == 28853 (db2)")
			eq(r18340.vendorSellSource, "db2", "G24H-2: 18340 initial vendorSellSource == 'db2'")
			eq(r18340.needsLiveHydration, true, "G24H-2: 18340 dynFlags=3 starts with needsLiveHydration == true")

			r18340.link = nil
			eq(EFE.PatchHydratedVendorSell(dsHyd, { [18340] = true }), 0, "G24H-2: PatchHydratedVendorSell skips nil link on dynFlags>0")
			eq(r18340.vendorSell, 28853, "G24H-2: nil link leaves vendorSell at 28853")
			check(r18340.hardFloorCopper ~= 99999, "G24H-2: nil link never overwrites hardFloorCopper to 99999")

			r18340.link = "item:18340"
			eq(EFE.PatchHydratedVendorSell(dsHyd, { [18340] = true }), 0, "G24H-2: PatchHydratedVendorSell skips bare 'item:18340' on dynFlags>0")
			eq(r18340.vendorSell, 28853, "G24H-2: bare 'item:18340' leaves vendorSell at 28853")

			r18340.link = "|cff1eff00|Hitem:18340|h[Eidolon Talisman]|h|r"
			eq(EFE.PatchHydratedVendorSell(dsHyd, { [18340] = true }), 0, "G24H-2: PatchHydratedVendorSell skips bare hyperlink '|Hitem:18340|h' on dynFlags>0")
			eq(r18340.vendorSell, 28853, "G24H-2: bare hyperlink leaves vendorSell at 28853")
			eq(r18340.vendorSellSource, "db2", "G24H-2: vendorSellSource remains 'db2' after bare-link attempts")
			eq(r18340.needsLiveHydration, true, "G24H-2: needsLiveHydration remains true after bare-link attempts")

			r18340.link = "|cff1eff00|Hitem:18340:0:0:0:0:0:14340:0:60|h[Eidolon Talisman]|h|r"
			mockLinkVerified = false
			eq(EFE.PatchHydratedVendorSell(dsHyd, { [18340] = true }), 0, "G24H-2: PatchHydratedVendorSell rejects non-bare link when linkVerified==false")
			mockLinkVerified = true
			eq(EFE.PatchHydratedVendorSell(dsHyd, { [18340] = true }), 1, "G24H-2: PatchHydratedVendorSell hydrates non-bare link when linkVerified==true")
			eq(r18340.vendorSell, 99999, "G24H-2: verified non-bare link updates vendorSell to 99999")
			eq(r18340.vendorSellSource, "live", "G24H-2: verified non-bare link sets vendorSellSource == 'live'")

			-- 24H-3 (P1-3): Pass 5 peakKeys <= 63 < 64 AND postKeys <= 60 engine / <= 61 post-UI rowIndex
			--               on BOTH 10504:45:14340 AND crafted worst-case 99701 at 8h and 2h + 64-node slab check!
			local econSlab = "EF-G24H-Slab"
			_G.MerchantMasterDB = {}
			_G.MerchantMasterLedgerDB = {}
			ns.DetectActiveEconomy = function() return econSlab end
			ns.CurrentEconomyInfo = function() return makeEconInfo(econSlab) end
			ns.GetLinkVerifiedVendorSell = function() return 18000, true, false end
			SniperEngine.GetLinkVerifiedVendorSell = ns.GetLinkVerifiedVendorSell

			local syn99701 = {
				[99701] = {
					id = 99701, name = "Worst Case Crafted Plate", q = 2, ilvl = 55, reqLv = 50,
					cid = 4, sub = 4, equipLoc = "INVTYPE_CHEST", sellPrice = 52000,
					dynFlags = 3, stats = { str = 12, sta = 10 },
				},
				[99702] = {
					id = 99702, name = "Rival Plate Chest", q = 2, ilvl = 55, reqLv = 50,
					cid = 4, sub = 4, equipLoc = "INVTYPE_CHEST", sellPrice = 40000,
					stats = { str = 14, sta = 12 },
				},
			}
			ArmoryData.GetItem = function(id) return syn99701[id] or prevGetItem(id) end
			if ns.BoECatalog then
				ns.BoECatalog.GetItem = function(id) return syn99701[id] or (prevBoEGet and prevBoEGet(id)) end
			end
			ArmoryData.GetCraftSuffixPool = function(id)
				if id == 99701 then return { count = 4 } end
				return prevCraftPool(id)
			end
			ns.RECIPES_BY_OUTPUT = setmetatable({
				[99701] = { { reagents = { { 99710, 2 } }, numMade = 1, skill = 300, source = "world", acq = "drop" } },
			}, { __index = prevRecipes })
			ns.QueryLiveAH = function(rid)
				if rid == 99710 then return 120000, { price = 120000, qty = 20, at = ts }, ts end
				return nil
			end
			ns.QueryLocalSnapshot = function(rid)
				if rid == 99710 then return 120000, { minBuyout = 120000, historical = 120000, qty = 20, numAuctions = 8, updatedAt = ts - 3600 } end
				return nil, nil
			end
			if ns.CraftDefense and ns.CraftDefense.Invalidate then ns.CraftDefense.Invalidate() end

			ArmoryDB.Init(_G.MerchantMasterDB)
			Store.Init()
			local hChar = econSlab .. "-Forever-Slab"
			_G.MerchantMasterDB.chars = { [hChar] = { name = "Slab", economy = econSlab } }
			Store.Append({
				char = hChar, econ = econSlab, type = "AH_SELL",
				itemID = 10504, qty = 1, unit = 120000, total = 114000,
				time = ts - 86400, extra = { name = "Green Lens of Shadow Wrath", gross = 120000, fee = 6000 },
			})
			Store.Append({
				char = hChar, econ = econSlab, type = "AH_SELL",
				itemID = 99701, qty = 1, unit = 260000, total = 247000,
				time = ts - 86400, extra = { name = "Worst Case Crafted Plate of Shadow Wrath", gross = 260000, fee = 13000 },
			})
			ArmoryDB.BeginScanSession(econSlab)
			ArmoryDB.IngestBrowseBatch({
				{ itemID = 10504, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 14340 }, minPrice = 50000,  totalQuantity = 3 },
				{ itemID = 10025, itemKey = { itemID = 10025, itemLevel = 0,  itemSuffix = 0 },     minPrice = 70000,  totalQuantity = 2 },
				{ itemID = 99701, itemKey = { itemID = 99701, itemLevel = 55, itemSuffix = 14340 }, minPrice = 82000,  totalQuantity = 3 },
				{ itemID = 99701, itemKey = { itemID = 99701, itemLevel = 55, itemSuffix = 14336 }, minPrice = 82000,  totalQuantity = 3 },
				{ itemID = 99702, itemKey = { itemID = 99702, itemLevel = 55, itemSuffix = 14340 }, minPrice = 145000, totalQuantity = 2 },
				{ itemID = 99702, itemKey = { itemID = 99702, itemLevel = 55, itemSuffix = 14336 }, minPrice = 148000, totalQuantity = 2 },
			}, econSlab)
			ArmoryDB.FinishBrowseScan(econSlab, false)
			local k10504s = ArmoryDB.MakeKey(10504, 45, 14340)
			local k99701s = ArmoryDB.MakeKey(99701, 55, 14340)
			local k99701_0 = ArmoryDB.MakeKey(99701, 0, 14340)
			local hStr10504 = string.format("v1:%d,120000,120000,130000,3,3;%d,120000,120000,130000,3,3;%d,120000,120000,130000,3,3", dayNum - 3, dayNum - 2, dayNum - 1)
			local hStr99701 = string.format("v1:%d,260000,260000,290000,3,3;%d,260000,260000,290000,3,3;%d,260000,260000,290000,3,3", dayNum - 3, dayNum - 2, dayNum - 1)
			_G.MerchantMasterDB.armoryVariantHist[econSlab][k10504s] = hStr10504
			_G.MerchantMasterDB.armoryVariantHist[econSlab][k99701s] = hStr99701
			_G.MerchantMasterDB.armoryVariantHist[econSlab][k99701_0] = hStr99701
			ArmoryDB.Init(_G.MerchantMasterDB)

			ArmoryDB.GetVariantLiveLadder = function(vk, ek)
				if ek == econSlab and vk == k10504s then
					return { prices = { 50000, 95000, 130000 }, minC = 50000, totalCount = 3, isComplete = true, capped = false, maxScannedPrice = 130000, fetchedAt = ts }
				end
				if ek == econSlab and (vk == k99701s or vk == k99701_0) then
					return { prices = { 82000, 125000, 175000 }, minC = 82000, totalCount = 3, isComplete = true, capped = false, maxScannedPrice = 175000, fetchedAt = ts }
				end
				return nil
			end
			if ns.AHCancelEngine then
				ns.AHCancelEngine.GetVariantUndercutMap = function()
					return {
						["10504|of Shadow Wrath"] = { itemID = 10504, suffixID = 14340, myBuyout = 95000, marketMin = 50000, undercutBy = 45000 },
						["99701|of Shadow Wrath"] = { itemID = 99701, suffixID = 14340, myBuyout = 125000, marketMin = 82000, undercutBy = 43000 },
					}
				end
			end

			local peakBySpec = {}
			efeH.buildPass5Row = function(st, idx)
				local r = st.candidates[idx]
				local spec = tostring(r.itemID) .. ":" .. tostring(r.suffixID or 0)
				local preK = countRawKeys(r)
				prevBuildPass5(st, idx)
				local postK = countRawKeys(r)
				peakBySpec[spec] = { pre = preK, post = postK }
			end

			for _, dur in ipairs({ 8, 2 }) do
				EFE.Invalidate()
				EFE.SetListStatus(econSlab, "10504|of Shadow Wrath", "good")
				EFE.SetListStatus(econSlab, "99701|of Shadow Wrath", "good")
				local dsS = EFE.BuildDataset({
					econKey = econSlab, forceRebuild = true, durationHours = dur,
					minProfitCopper = 0, minRoiPct = 0, hideCraftedGlut = false, hideDepositTraps = false,
				})
				local r10504, r99701
				for _, r in ipairs(dsS.rows) do
					if r.itemID == 10504 and r.suffixID == 14340 then r10504 = r end
					if r.itemID == 99701 and r.suffixID == 14340 then r99701 = r end
				end
				check(r10504 ~= nil and r99701 ~= nil, "G24H-3: Both 10504 and crafted worst-case 99701 built at " .. dur .. "h")
				check(r99701.isCompCapped == true and r99701.hasRecipe == true and r99701.sweepExact == true
					and r99701.isUndercut == true and r99701.listStatus == "good",
					string.format("G24H-3: 99701 concurrent flags at %dh (rows=%d comp=%s cap=%s src=%s tier=%s sec=%s fc=%s brk=%s recipe=%s sweep=%s uc=%s list=%s)",
						dur, #dsS.rows, tostring(r99701.isCompCapped), tostring(r99701.compCeilingCopper), tostring(r99701.compCeilingSource),
						tostring(r99701.priceTier), tostring(r99701.safeExitCap), tostring(r99701.fairClearPrice), tostring(r99701.bracketCeiling),
						tostring(r99701.hasRecipe), tostring(r99701.sweepExact), tostring(r99701.isUndercut), tostring(r99701.listStatus)))
				local p105 = peakBySpec["10504:14340"]
				local p997 = peakBySpec["99701:14340"]
				check(p105.pre <= 63 and p105.post <= 60,
					string.format("G24H-3: 10504:45:14340 %dh preStrip=%d<=63 engPost=%d<=60", dur, p105.pre, p105.post))
				check(p997.pre <= 63 and p997.post <= 60,
					string.format("G24H-3: 99701 crafted %dh preStrip=%d<=63 engPost=%d<=60", dur, p997.pre, p997.post))
				r10504.rowIndex = 1
				r99701.rowIndex = 2
				check(countRawKeys(r10504) <= 61, string.format("G24H-3: 10504:45:14340 %dh post-UI rowIndex == %d <= 61", dur, countRawKeys(r10504)))
				check(countRawKeys(r99701) <= 61, string.format("G24H-3: 99701 crafted %dh post-UI rowIndex == %d <= 61", dur, countRawKeys(r99701)))
			end
			efeH.buildPass5Row = prevBuildPass5

			-- Real Lua 5.1 slab memory verification on 30 built 99701 2h rows (64-node ~2600 B vs 128-node ~5160 B)
			local kept997 = {}
			for n = 1, 30 do
				EFE.Invalidate()
				local dsK = EFE.BuildDataset({
					econKey = econSlab, forceRebuild = true, durationHours = 2,
					minProfitCopper = 0, minRoiPct = 0, hideCraftedGlut = false, hideDepositTraps = false,
				})
				for _, r in ipairs(dsK.rows) do
					if r.itemID == 99701 and r.suffixID == 14340 then r.rowIndex = n; kept997[n] = r end
				end
			end
			EFE.Invalidate()
			for n = 1, 30 do
				local t = kept997[n]
				for k in pairs(t) do t[k] = 1 end
				setmetatable(t, nil)
			end
			-- Stabilize Lua 5.1 global string-table shrink before sampling slab retention
			for _ = 1, 5 do collectgarbage("collect") end
			local memWithSlabs = collectgarbage("count")
			for n = 1, 30 do kept997[n] = nil end
			for _ = 1, 5 do collectgarbage("collect") end
			local memAfterFree = collectgarbage("count")
			local bytesPerRow = (memWithSlabs - memAfterFree) * 1024 / 30
			check(bytesPerRow < 3500,
				string.format("G24H-3: 99701 crafted 2h stays on 64-node Lua 5.1 slab (%.1f B/row < 3500 B)", bytesPerRow))

			-- 24H-4 (P2-1): Unmapped suffixID = 99999 vs no-suffix (0) kept in distinct extension buckets
			local econSuf = "EF-G24H-UnmappedSuf"
			_G.MerchantMasterDB = {}
			_G.MerchantMasterLedgerDB = {}
			ns.DetectActiveEconomy = function() return econSuf end
			ns.CurrentEconomyInfo = function() return makeEconInfo(econSuf) end
			ArmoryDB.Init(_G.MerchantMasterDB)
			Store.Init()
			ArmoryDB.BeginScanSession(econSuf)
			ArmoryDB.IngestBrowseBatch({
				{ itemID = 10504, itemKey = { itemID = 10504, itemLevel = 0, itemSuffix = 99999 }, minPrice = 50000, totalQuantity = 1 },
				{ itemID = 10025, itemKey = { itemID = 10025, itemLevel = 0, itemSuffix = 0 },     minPrice = 70000, totalQuantity = 1 },
			}, econSuf)
			ArmoryDB.FinishBrowseScan(econSuf, false)
			ArmoryDB.Init(_G.MerchantMasterDB)
			EFE.Invalidate()
			local dsU = EFE.BuildDataset({ econKey = econSuf, forceRebuild = true })
			local rUnk, rBase
			for _, r in ipairs(dsU.rows) do
				if r.itemID == 10504 and r.suffixID == 99999 then rUnk = r end
				if r.itemID == 10025 and (r.suffixID or 0) == 0 then rBase = r end
			end
			check(rUnk ~= nil and rBase ~= nil, "G24H-4: Unmapped suffix 99999 and no-suffix 10025 built")
			eq(rUnk.extensionKey, "suffix_99999", "G24H-4: Unmapped suffix 99999 has extensionKey == 'suffix_99999'")
			eq(rUnk.extensionLabel, "Suffix #99999", "G24H-4: Unmapped suffix 99999 has extensionLabel == 'Suffix #99999'")
			eq(rBase.extensionKey, "no_suffix", "G24H-4: No-suffix item has extensionKey == 'no_suffix'")
			eq(rBase.extensionLabel, "No Suffix", "G24H-4: No-suffix item has extensionLabel == 'No Suffix'")
			local extGroups = EFE.BuildOverviewGroups(dsU, "extensions")
			local gUnk, gBase
			for _, g in ipairs(extGroups) do
				if g.key == "suffix_99999" then gUnk = g end
				if g.key == "no_suffix" then gBase = g end
			end
			check(gUnk ~= nil and gBase ~= nil, "G24H-4: BuildOverviewGroups('extensions') separates suffix_99999 and no_suffix")
			eq(gUnk.activeVariants, 1, "G24H-4: suffix_99999 bucket has activeVariants == 1 (never merged)")
			eq(gBase.activeVariants, 1, "G24H-4: no_suffix bucket has activeVariants == 1 (never poisoned)")

			-- 24H-5 (P2-2): PatchHydratedVendorSell 12-sibling parity + ApplyViewFilters Tier 4 parity & no fast-path fabrication
			local econP22 = "EF-G24H-P22"
			_G.MerchantMasterDB = {}
			_G.MerchantMasterLedgerDB = {}
			ns.DetectActiveEconomy = function() return econP22 end
			ns.CurrentEconomyInfo = function() return makeEconInfo(econP22) end
			ns.GetLinkVerifiedVendorSell = function(iid)
				if iid == 10504 then return 18000, true, false end
				return 30000, true, false
			end
			SniperEngine.GetLinkVerifiedVendorSell = ns.GetLinkVerifiedVendorSell
			ArmoryData.GetItem = prevGetItem
			if ns.BoECatalog then ns.BoECatalog.GetItem = prevBoEGet end

			local sibSufs = { 14340, 14336, 14314, 14315, 14300, 14299, 14309, 14321, 14323, 14305, 14302, 14310 }
			local batchP22 = {}
			for idx = 1, #sibSufs do
				local p = (idx == 2) and 20000 or (50000 + idx * 1000)
				batchP22[idx] = { itemID = 10504, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = sibSufs[idx] }, minPrice = p, totalQuantity = 2 }
			end
			-- Add a negative-gross Tier 4 fast-path row (14136 high buy)
			batchP22[#batchP22 + 1] = { itemID = 14136, itemKey = { itemID = 14136, itemLevel = 0, itemSuffix = 0 }, minPrice = 500000, totalQuantity = 1 }
			ArmoryDB.Init(_G.MerchantMasterDB)
			Store.Init()
			ArmoryDB.BeginScanSession(econP22)
			ArmoryDB.IngestBrowseBatch(batchP22, econP22)
			ArmoryDB.FinishBrowseScan(econP22, false)
			local k105Sib = ArmoryDB.MakeKey(10504, 45, 14340)
			local k105T4 = ArmoryDB.MakeKey(10504, 45, 14336)
			_G.MerchantMasterDB.armoryVariantHist[econP22][k105Sib] = hStr10504
			_G.MerchantMasterDB.armoryVariantHist[econP22][ArmoryDB.MakeKey(10504, 45, 14314)] = hStr10504
			_G.MerchantMasterDB.armoryVariantHist[econP22][ArmoryDB.MakeKey(10504, 45, 14315)] = hStr10504
			ArmoryDB.Init(_G.MerchantMasterDB)

			EFE.Invalidate()
			local dsP22 = EFE.BuildDataset({ econKey = econP22, forceRebuild = true, durationHours = 8, minProfitCopper = 15000 })
			local rSib = dsP22.rowsByKey[k105Sib]
			check(rSib ~= nil, "G24H-5: 10504:45:14340 built with 12 active suffix siblings")
			local origOdds, origRel, origBurn = rSib.sellOddsPct, rSib.expRelists, rSib.expDepositBurn
			rSib.needsLiveHydration = true
			local nPatched = EFE.PatchHydratedVendorSell(dsP22, { [10504] = true })
			check(nPatched >= 1, "G24H-5: PatchHydratedVendorSell patched 10504 sibling row")
			eq(rSib.sellOddsPct, origOdds, "G24H-5: PatchHydratedVendorSell preserves 12-sibling sellOddsPct parity")
			eq(rSib.expRelists, origRel, "G24H-5: PatchHydratedVendorSell preserves 12-sibling expRelists parity")
			eq(rSib.expDepositBurn, origBurn, "G24H-5: PatchHydratedVendorSell preserves 12-sibling expDepositBurn parity")

			local rNegT4 = dsP22.rowsByKey["14136"]
			local rPosT4 = dsP22.rowsByKey[k105T4]
			check(rNegT4 ~= nil and rNegT4.priceTier == 4 and rawget(rNegT4, "expRelists") == nil,
				"G24H-5: 14136 is a negative-gross Tier 4 fast-path row")
			check(rPosT4 ~= nil and rPosT4.priceTier == 4 and (rPosT4.grossMargin or 0) > 0,
				string.format("G24H-5: 10504:45:14336 positive-gross T4 (r=%s tier=%s gross=%s sec=%s buy=%s)",
					tostring(rPosT4 ~= nil), tostring(rPosT4 and rPosT4.priceTier), tostring(rPosT4 and rPosT4.grossMargin),
					tostring(rPosT4 and rPosT4.safeExitCap), tostring(rPosT4 and rPosT4.buyCopper)))
			eq(rPosT4.suggest2hHint, true, "G24H-5: 10504:45:14336 triggers suggest2hHint == true at 8h")
			local preOdds4, preRel4, preBurn4 = rPosT4.sellOddsPct, rPosT4.expRelists, rPosT4.expDepositBurn
			local preHint4, preBurn2h4, preNet2h4 = rPosT4.suggest2hHint, rPosT4.expDepositBurn2h, rPosT4.netProfit2h
			EFE.ApplyViewFilters(dsP22, { minProfitCopper = 15000, _force = true })
			eq(rawget(rNegT4, "expDepositBurn"), nil, "G24H-5: ApplyViewFilters T4 rebuild never fabricates expDepositBurn on negative-gross fast-path row")
			eq(rPosT4.sellOddsPct, preOdds4, "G24H-5: ApplyViewFilters T4 rebuild preserves sellOddsPct parity")
			eq(rPosT4.expRelists, preRel4, "G24H-5: ApplyViewFilters T4 rebuild preserves expRelists parity")
			eq(rPosT4.expDepositBurn, preBurn4, "G24H-5: ApplyViewFilters T4 rebuild preserves expDepositBurn parity")
			eq(rPosT4.suggest2hHint, preHint4, "G24H-5: ApplyViewFilters T4 rebuild preserves suggest2hHint via (lamH, uH)")
			eq(rPosT4.expDepositBurn2h, preBurn2h4, "G24H-5: ApplyViewFilters T4 rebuild preserves expDepositBurn2h via (lamH, uH)")
			eq(rPosT4.netProfit2h, preNet2h4, "G24H-5: ApplyViewFilters T4 rebuild preserves netProfit2h via (lamH, uH)")
		end)
		efeH.buildPass5Row = prevBuildPass5
		ArmoryData.GetItem = prevGetItem
		if ns.BoECatalog then ns.BoECatalog.GetItem = prevBoEGet end
		ArmoryData.GetCraftSuffixPool = prevCraftPool
		ns.RECIPES_BY_OUTPUT = prevRecipes
		ns.QueryLiveAH = prevQLA
		ns.QueryLocalSnapshot = prevQLS
		ArmoryDB.GetVariantLiveLadder = prevLadderFn
		if ns.AHCancelEngine then ns.AHCancelEngine.GetVariantUndercutMap = prevCancelMap end
		if not ok24h then error(err24h, 0) end
	end)
end

print(string.format("PASS: test_equip_flipper (%d assertions)", assertions))
