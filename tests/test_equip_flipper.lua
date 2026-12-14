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

	-- 1B. Exact 72 TOC files and load order right after UI_Sniper.lua
	eq(#host.tocFiles, 72, "G1: MerchantMaster.toc lists exactly 72 Lua files")
	eq(host.COUNTS.tocFiles, 72, "G1: catalog_counts.tocFiles == 72")
	local tocIdx = {}
	for i, fname in ipairs(host.tocFiles) do
		tocIdx[fname] = i
	end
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
	local pPruned, hPruned = adb.PruneStale(prEcon, 14)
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
	eq(survTotal, 10000, "G2: O(N) 22-bucket eviction enforces exact 10,000 variant history cap")
	eq(survNew, 9900, "G2: All 9,900 recent keys survive 22-bucket eviction")
	check(hPruned >= 150 and survOld < 250, "G2: Oldest age-20 bucket evicted first (hPruned=" .. tostring(hPruned) .. ")")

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

	-- T1 direct liveSecondC * 0.98 wall clamp with NO 0.85 floor!
	local t1Wall = EFE.ResolveAverageSellPrice({
		itemID = 10504, suffixID = 14340, levelBracket = "40_49", category = "cloth",
		buyCopper = 50000, liveMinC = 50000, liveSecondC = 100000, liveCount = 5,
		depPerRelist = 1000, ahCutRate = 0.05,
		historyDays = {},
	}, nil, { soldCount = 4, medianGross = 500000 }, nil, 10000)
	eq(t1Wall.priceTier, 1, "G3: T1 wall clamp stays Tier 1")
	eq(t1Wall.wallClamped, true, "G3: T1 wallClamped == true when liveCount >= 3 and liveSecondC*0.98 < rawSell")
	eq(t1Wall.wallCap, 98000, "G3: T1 wallCap == floor(100000 * 0.98) == 98000")
	eq(t1Wall.avgSellCopper, 98000, "G3: T1 avgSellCopper clamped directly to 98000 (NO 0.85 floor like 425000)")
	check(t1Wall.tooltipLines and #t1Wall.tooltipLines >= 3
		and t1Wall.tooltipLines[3]:find("Live Wall Clamp", 1, true) ~= nil,
		"G3: T1 tooltipLines includes Live Wall Clamp line")

	-- 3B. Tier 2: Variant Ask History (0.90x haircut + singleSellerAsk flag)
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
	eq(t2Single.avgSellCopper, 180000, "G3: T2 applies 0.90x ask-only haircut (200000 * 0.90 = 180000)")
	eq(t2Single.singleSellerAsk, true, "G3: T2 sets singleSellerAsk == true when maxDailyCount <= 1")
	check(t2Single.tooltipLines and t2Single.tooltipLines[1]:find("Tier 2:", 1, true) ~= nil
		and t2Single.tooltipLines[2]:find("0.90 haircut", 1, true) ~= nil
		and t2Single.tooltipLines[3]:find("Single-Seller Ask", 1, true) ~= nil,
		"G3: T2 exact tooltipLines include 0.90 haircut and Single-Seller Ask warning")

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
	eq(t2Multi.avgSellCopper, math.floor(150000 * 0.90), "G3: T2 2-day depth uses min(liveMedC, liveSecondC) * 0.90")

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
	-- Cold-Start peers (Days 0-2: priceTier = 4, liveCount >= 2, t12Count = 0 < 5 -> isColdStart = true)
	for i = 1, 5 do
		peerSeed[#peerSeed + 1] = {
			canonicalSuffixName = "of Frozen Wrath", levelBracket = "40_49", category = "cloth",
			baseAnchorCopper = 100000, priceTier = 4, liveCount = 3, liveMinC = 220000, liveMedC = 250000, hasDepth = true,
		}
	end

	local peerTables = EFE.ComputeSuffixPeerMultipliers(peerSeed)
	approx(peerTables.cohort1["of Shadow Wrath|40_49|cloth"].mult, 3.0, 0.001, "G3: Cohort 1 mult == 3.0")
	eq(peerTables.cohort1["of Shadow Wrath|40_49|cloth"].isColdStart, false, "G3: T2-backed cohort is NOT cold-start")
	approx(peerTables.cohort1["of Fiery Wrath|40_49|cloth"].mult, 12.0, 0.001, "G3: Peer multiplier clamps upper bound to 12.0")
	approx(peerTables.cohort1["of the Whale|40_49|cloth"].mult, 0.20, 0.001, "G3: Peer multiplier clamps lower bound to 0.20")
	eq(peerTables.cohort1["of Frozen Wrath|40_49|cloth"].isColdStart, true, "G3: Multi-listing live bootstrap marks isColdStart == true")
	approx(peerTables.cohort1["of Frozen Wrath|40_49|cloth"].mult, 2.5, 0.001, "G3: Cold-start peer uses liveMedC when hasDepth=true")

	local t3c1 = EFE.ResolveAverageSellPrice({
		itemID = 10504, suffixID = 14340, canonicalSuffixName = "of Shadow Wrath",
		levelBracket = "40_49", category = "cloth", baseAnchorCopper = 100000,
		buyCopper = 80000, depPerRelist = 1000, ahCutRate = 0.05,
	}, peerTables, nil, nil, 10000)
	eq(t3c1.priceTier, 3, "G3: T3 Cohort 1 resolved")
	eq(t3c1.peerCohort, 1, "G3: T3 used Cohort 1")
	eq(t3c1.avgSellCopper, math.floor(100000 * 3.0 * 0.85), "G3: T3 Cohort 1 applies 0.85x haircut -> 255000")
	eq(t3c1.peerColdStart, false, "G3: T3 non-cold-start sets peerColdStart == false")
	check(t3c1.tooltipLines[1] == "Tier 3: Suffix Peer Multiplier"
		and t3c1.tooltipLines[2]:find("Suffix + Bracket + Category", 1, true) ~= nil,
		"G3: T3 Cohort 1 tooltipLines exact")

	local t3c2 = EFE.ResolveAverageSellPrice({
		itemID = 10504, suffixID = 14331, canonicalSuffixName = "of the Eagle",
		levelBracket = "40_49", category = "cloth", baseAnchorCopper = 100000,
		buyCopper = 80000, depPerRelist = 1000, ahCutRate = 0.05,
	}, peerTables, nil, nil, 10000)
	eq(t3c2.priceTier, 3, "G3: T3 Cohort 2 resolved when Cohort 1 < 5")
	eq(t3c2.peerCohort, 2, "G3: T3 fell back to Cohort 2")
	eq(t3c2.avgSellCopper, math.floor(100000 * 2.0 * 0.75), "G3: T3 Cohort 2 applies 0.75x haircut -> 150000")

	local t3Cold = EFE.ResolveAverageSellPrice({
		itemID = 10504, suffixID = 14342, canonicalSuffixName = "of Frozen Wrath",
		levelBracket = "40_49", category = "cloth", baseAnchorCopper = 100000,
		buyCopper = 80000, depPerRelist = 1000, ahCutRate = 0.05,
	}, peerTables, nil, nil, 10000)
	eq(t3Cold.priceTier, 3, "G3: T3 Days 0-2 Cold-Start Peer Estimate resolved")
	eq(t3Cold.peerColdStart, true, "G3: T3 cold-start sets peerColdStart == true")
	eq(t3Cold.peerLabel, "Peer Estimate", "G3: T3 cold-start labels as 'Peer Estimate'")
	check(t3Cold.tooltipLines[1] == "Tier 3: Peer Estimate", "G3: T3 cold-start tooltip header is 'Tier 3: Peer Estimate'")

	-- No cross-bracket fallback: 50_59 must NOT use 40_49 peer cohort
	local t4NoCross = EFE.ResolveAverageSellPrice({
		itemID = 10504, suffixID = 14340, canonicalSuffixName = "of Shadow Wrath",
		levelBracket = "50_59", category = "cloth", baseAnchorCopper = 100000,
		buyCopper = 80000, depPerRelist = 1000, ahCutRate = 0.05,
	}, peerTables, nil, { ["50_59"] = 250000 }, 10000)
	eq(t4NoCross.priceTier, 4, "G3: T3 never falls back across level brackets (50_59 falls through to T4)")

	-- 3D. Tier 4: Test the Market + maxRelists = 0 trap guard
	eq(t4NoCross.avgSellCopper, nil, "G3: T4 never populates avgSellCopper")
	local expectedRawT4 = math.max(math.floor(80000 * 1.45), math.floor((80000 + 3 * 1000 + 10000) / 0.95))
	eq(t4NoCross.testTargetCopper, math.min(expectedRawT4, 250000), "G3: T4 testTargetCopper formula matches")
	check(t4NoCross.maxRelists >= 1 and t4NoCross.maxRelists <= 8, "G3: T4 healthy item has maxRelists in [1,8]")
	check(t4NoCross.tooltipLines and #t4NoCross.tooltipLines == 3
		and t4NoCross.tooltipLines[1]:find("Tier 4: Test the Market", 1, true) ~= nil
		and t4NoCross.tooltipLines[2]:find("Test Target:", 1, true) ~= nil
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
		-- For the 500k variant, self-excluded sibling median MUST be median(100k, 200k) = 150k (NOT 200k!)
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
		check(shadowRow ~= nil, "G3: 10504:14340 row built")
		eq(shadowRow.baseAnchorCopper, 150000,
			"G3: Self-excluded baseAnchorCopper for 500k variant is median(100k, 200k) == 150000 (never includes self)")

		-- Verify scanDays >= 3 clears isColdStart
		_G.MerchantMasterDB.armoryVariantHist[econ][shadowRow.variantKey] =
			string.format("v1:%d,480000,0,0,2,2;%d,490000,0,0,2,2;%d,500000,0,0,2,2", dayNum - 2, dayNum - 1, dayNum)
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
		-- Give both 3-day ask history at 80g (800000c) -> T2 avgSell = 72g (720000c)
		_G.MerchantMasterDB.armoryVariantHist[econ][glKey] =
			string.format("v1:%d,800000,0,0,2,2;%d,800000,0,0,2,2;%d,800000,0,0,2,2", dayNum - 2, dayNum - 1, dayNum)
		_G.MerchantMasterDB.armoryVariantHist[econ]["10025"] =
			string.format("v1:%d,800000,0,0,2,2;%d,800000,0,0,2,2;%d,800000,0,0,2,2", dayNum - 2, dayNum - 1, dayNum)

		EFE.Invalidate()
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

		-- Verify acyclic DemandBase -> expRelists -> DMR -> depositBonus -> demandScore
		check(rLens.demandBase >= 0 and rLens.demandBase <= 90, "G4: demandBase stays in [0, 90]")
		check(rLens.depositBonus >= 0 and rLens.depositBonus <= 10, "G4: depositBonus stays in [0, 10]")
		eq(rLens.demandScore, rLens.demandBase + rLens.depositBonus,
			"G4: Acyclic demandScore == demandBase + depositBonus")
		eq(rLens.expRelistsSource, "model", "G4: expRelists derived acyclically from demandBase model")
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
		-- 10025: healthy low vendor sell (500c -> 500c neutral 8h deposit -> low DMR)
		-- 18407: massive vendor sell (40000c -> 40000c neutral 8h deposit -> DMR > 0.35 trap!)
		-- 14136: uncached vendor sell (nil -> depositUnknown = true, excluded from Ready Flips!)
		ns.GetLinkVerifiedVendorSell = function(itemID)
			if itemID == 10025 then return 500, true, false end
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

		EFE.Invalidate()
		local ds = EFE.BuildDataset({ econKey = econ, durationHours = 8, forceRebuild = true })
		eq(ds.isNeutral, true, "G5: '-Blackwater' economy sets dataset.isNeutral == true")
		approx(ds.ahCutRate, 0.15, 0.0001, "G5: '-Blackwater' economy sets dataset.ahCutRate == 0.15")

		local rSafe = ds.rowsByKey["10025"]
		local rTrap = ds.rowsByKey["18407"]
		local rUnk  = ds.rowsByKey["14136"]
		eq(rSafe.isDepositTrap, false, "G5: Low-deposit item is NOT a trap")
		eq(rSafe.isReadyFlip, true, "G5: Low-deposit item qualifies as Ready Flip")
		check(rTrap.dmr > 0.35 and rTrap.isDepositTrap == true and rTrap.isReadyFlip == false,
			"G5: High-deposit item has DMR > 0.35, isDepositTrap == true, and isReadyFlip == false")
		check(rUnk.depositUnknown == true and rUnk.isDepositTrap == true and rUnk.isReadyFlip == false,
			"G5: Uncached vendorSell sets depositUnknown == true and excludes item from Ready Flips")

		-- Hide Deposit Traps toggle in FilterAndSortOpportunities & UI
		local hidden = EFE.FilterAndSortOpportunities(ds, { hideDepositTraps = true, minProfitCopper = 0, minRoiPct = 0 })
		eq(#hidden, 1, "G5: hideDepositTraps=true hides both DMR trap and depositUnknown items")
		eq(hidden[1].itemID, 10025, "G5: Only safe flip remains when hideDepositTraps=true")

		local shown = EFE.FilterAndSortOpportunities(ds, { hideDepositTraps = false, minProfitCopper = -999999, minRoiPct = -999 })
		eq(#shown, 3, "G5: hideDepositTraps=false reveals DMR trap and depositUnknown items")

		app.setTab("equip_flipper")
		EFUI.ResetFilters()
		EFUI.SetSubView("opportunities")
		EFUI.SetFilterOption("minProfitCopper", 0)
		EFUI.SetFilterOption("minRoiPct", 0)
		EFUI.SetFilterOption("hideDepositTraps", true)
		eq(#EFUI.GetDisplayedRows("opportunities"), 1, "G5: UI Hide Traps ON shows only 1 safe row")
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
			if itemID == 18407 then return 80000, true, false end -- Deposit trap
			return 500, true, false
		end
		SniperEngine.GetLinkVerifiedVendorSell = ns.GetLinkVerifiedVendorSell

		ArmoryDB.Init(_G.MerchantMasterDB)
		Store.Init()
		ArmoryDB.BeginScanSession(econ)
		ArmoryDB.IngestBrowseBatch({
			-- 10504 base (No Suffix, 100k ask) + of Shadow Wrath (80k ask, 300k hist -> T2 270k -> 2.7x suffix premium!)
			{ itemID = 10504, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 0 }, minPrice = 100000, totalQuantity = 2 },
			{ itemID = 10504, itemKey = { itemID = 10504, itemLevel = 45, itemSuffix = 14340 }, minPrice = 80000, totalQuantity = 2 },
			-- 7553 Band of the Unicorn (jewelry, T2 ready flip)
			{ itemID = 7553, itemKey = { itemID = 7553, itemLevel = 0, itemSuffix = 0 }, minPrice = 40000, totalQuantity = 2 },
			-- 18407 (50_59 cloth, deposit trap!)
			{ itemID = 18407, itemKey = { itemID = 18407, itemLevel = 0, itemSuffix = 0 }, minPrice = 60000, totalQuantity = 2 },
			-- lowItemID (1_19 leather, Tier 4 ONLY -> avgSellCopper == nil in 1_19 bracket!)
			{ itemID = lowItemID, itemKey = { itemID = lowItemID, itemLevel = 0, itemSuffix = 0 }, minPrice = 15000, totalQuantity = 1 },
			-- lv60ItemID (60 plate, T2 ready flip)
			{ itemID = lv60ItemID, itemKey = { itemID = lv60ItemID, itemLevel = 0, itemSuffix = 0 }, minPrice = 120000, totalQuantity = 2 },
		}, econ)
		ArmoryDB.FinishBrowseScan(econ, false)

		local kLensBase = ArmoryDB.MakeKey(10504, 45, 0)
		local kLensShad = ArmoryDB.MakeKey(10504, 45, 14340)
		local kRing     = ArmoryDB.MakeKey(7553, 0, 0)
		local kGloves   = ArmoryDB.MakeKey(18407, 0, 0)
		local kPlate60  = ArmoryDB.MakeKey(lv60ItemID, 0, 0)
		local function seedHist(k, p)
			_G.MerchantMasterDB.armoryVariantHist[econ][k] =
				string.format("v1:%d,%d,0,0,2,2;%d,%d,0,0,2,2;%d,%d,0,0,2,2", dayNum - 2, p, dayNum - 1, p, dayNum, p)
		end
		seedHist(kLensBase, 200000)
		seedHist(kLensShad, 300000)
		seedHist(kRing,     160000)
		seedHist(kGloves,   220000)
		seedHist(kPlate60,  360000)

		EFE.Invalidate()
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
		approx(gShadow.suffixPremium, 2.7, 0.001, "G6: 'of Shadow Wrath' suffixPremium == 270000/100000 == 2.70x")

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
		eq(dsCal.rowsByKey["10025"].avgSellCopper, 200000,
			"G7: Tier 1 calibration uses settled personal realized price (200000)")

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
	check(boundFrame ~= nil and boundFrame.cellsByKey and boundFrame.cellsByKey.actions and boundFrame.cellsByKey.actions.deepBtn ~= nil,
		"G8: Opportunity row builds Deep Analysis action button")
	clickBtn(boundFrame.cellsByKey.actions.deepBtn)
	eq(#deepCalls, 1, "G8: Clicking Deep button invokes openDeepAnalysis once")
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

	-- Nit #2 regression: Live theme switch while testPopover is shown repaints active duration pill
	API.SetSkin("standard")
	Theme.SetMode("dark")
	EFUI._test.openTestPopover({ itemID = 10504, name = "Green Lens", buyCopper = 100000, avgSellCopper = 200000, maxRelists = 4, durationHours = 8 })
	Theme.SetMode("light")
	local dur8 = EFUI._test.testPopover and EFUI._test.testPopover.durBtns and EFUI._test.testPopover.durBtns[8]
	check(dur8 ~= nil and dur8._mmPlate ~= nil and type(dur8._mmPlate._baseFill) == "table",
		"G9-reg: testPopover active duration button has painted plate on live theme switch")
	approx(dur8._mmPlate._baseFill[3], 0.78, 0.05,
		"G9-reg: Live dark->light theme switch repaints active testPopover duration pill to Apple Light active blue")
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
	local t4Text = t4Frame and t4Frame.cellsByKey and t4Frame.cellsByKey.avgSellCopper
		and t4Frame.cellsByKey.avgSellCopper.fs and t4Frame.cellsByKey.avgSellCopper.fs:GetText() or ""
	check(t4Text:find("T4|r ", 1, true) ~= nil and t4Text:sub(-4) ~= "|r|r",
		"G9-reg: Tier 4 avgSellCopper cell has no redundant outer color wrapper (got: " .. tostring(t4Text) .. ")")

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
		check(st.dataset and st.dataset.rowsByKey[kLens] and st.dataset.rowsByKey[kLens].depositUnknown == true,
			"G9B-M1: Initially uncached vendorSell yields depositUnknown == true")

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
			and st.dataset.rowsByKey[kLens].vendorSell == 1000,
			"G9B-M1: flush() invalidates EFE datasetCache so hydrated vendorSell=1000 clears depositUnknown")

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
		"EquipFlipperEngine.lua",
		"UI_EquipFlipper.lua",
		"ArmoryDB.lua",
		"ArmoryData.lua",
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

			-- 11E. In-place GET_ITEM_INFO_RECEIVED hydration via PatchHydratedVendorSell (0 BuildDataset calls)
			local view = EFUI.GetView()
			check(st.dataset and st.dataset.rowsByKey[k10504] and st.dataset.rowsByKey[k10504].depositUnknown == true,
				"G11E: Initial row has depositUnknown == true before hydration")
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
			eq(hydratedRow.vendorSell, 1500, "G11E: Hydrated row vendorSell updated to 1500")
			check(type(hydratedRow.netProfit) == "number", "G11E: Hydrated row netProfit computed")
			eq(st.dataset.depositUnknownCount, 0, "G11E: Dataset depositUnknownCount updated to 0")

			-- 11E-ext: Tier 4 PatchHydratedVendorSell recalculates testTargetCopper/maxRelists & OnShow auto-patches hidden rows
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
				depositUnknown = true,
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
			check(t4Row.testTargetCopper > 0 and t4Row.depPerRelist == 5000 and type(t4Row.priceTooltipLines) == "table",
				"G11E-T4: Tier 4 recomputes testTargetCopper, depPerRelist, and tooltip lines")

			-- Simulate tab hidden while 10504 hydrates: OnShow auto-patches cached depositUnknown rows
			_G.C_Timer = prevTimer
			vendor10504 = nil
			EFE.Invalidate()
			EFUI.Invalidate()
			EFUI.Refresh(app.buildEquipFlipperContext({ econInfo = makeEconInfo(econ) }))
			check(st.dataset.rowsByKey[k10504].depositUnknown == true, "G11E-show: Re-seeded unknown row")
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
			eq(st.dataset.rowsByKey[k10504].depositUnknown, false, "G11E-show: OnShow auto-patches previously hidden depositUnknown row")
			eq(st.dataset.rowsByKey[k10504].vendorSell, 1800, "G11E-show: OnShow hydrated vendorSell == 1800")
			eq(cursorReads, 0, "G11E-show: OnShow hidden-hydration patch needed 0 Pass 1-5 cursor rebuilds")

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

print(string.format("PASS: test_equip_flipper (%d assertions)", assertions))
