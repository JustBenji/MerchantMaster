-- End-to-End Verification Suite for Stage 4b Owner UX Extras (Pure ASCII, Lua 5.1, OP_SETGLOBAL = 0)
-- Covers:
--   1. All Recipes -> Filters: Master Chef (Cooking) & Bartering (Cheaper Vendor) legacy perk dropdowns,
--      live "auto" detection, manual rank override (0..5 / 0..2), Cooking +50% expected yield/profit
--      (non-Cooking unchanged), Bartering -10% vendor cost + sub-craft propagation, right-click & Reset Filters.
--   2. Stock Book "This Character" vs "All Characters" filter: live profession scoping (Tailor vs Engineer alt),
--      headless fallback, MerchantMasterDB.stockBookCharScope persistence, empty-state reset, Restock All scoping,
--      and zero-overlap responsive layout across 560..1180px.
--   3. Top-left scopeSeg / charScopeSeg removal: nil widgets, top-aligned searchWrap in Standard + custom skins,
--      zero dead gap / overlap / nil errors across flyout & Professor resets, intact Filters/Settings unlockFilter.

local testsDir = ((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./")
local ns, createdFrames, hostEnv = dofile(testsDir .. "host_fixture.lua")
local addonDir = hostEnv.addonDir

local assertions = 0
local function check(cond, msg)
	assertions = assertions + 1
	if not cond then
		error("ASSERTION FAILED [" .. assertions .. "]: " .. tostring(msg), 2)
	end
end

local function eq(got, expected, msg)
	assertions = assertions + 1
	if got ~= expected then
		error(string.format("ASSERTION FAILED [%d]: %s (expected %s, got %s)",
			assertions, tostring(msg), tostring(expected), tostring(got)), 2)
	end
end

local app = ns.app
local ui = app.ui
local db = _G.MerchantMasterDB
local Theme = ns.Theme

-- Track tooltip text cleanly
do
	local gt = _G.GameTooltip
	if gt and not gt._mmStage4TipHooked then
		gt._mmStage4TipHooked = true
		local origSetOwner = gt.SetOwner
		local origAddLine = gt.AddLine
		local origAddDouble = gt.AddDoubleLine
		function gt:SetOwner(owner, ...)
			self._stage4Lines = {}
			if origSetOwner then return origSetOwner(self, owner, ...) end
		end
		function gt:AddLine(txt, ...)
			self._stage4Lines = self._stage4Lines or {}
			self._stage4Lines[#self._stage4Lines + 1] = tostring(txt or "")
			if origAddLine then return origAddLine(self, txt, ...) end
		end
		function gt:AddDoubleLine(a, b, ...)
			self._stage4Lines = self._stage4Lines or {}
			self._stage4Lines[#self._stage4Lines + 1] = tostring(a or "") .. " " .. tostring(b or "")
			if origAddDouble then return origAddDouble(self, a, b, ...) end
		end
	end
end

---------------------------------------------------------------------------------------------------
-- 0. Bytecode & ASCII Hygiene Check on Modified Files + This Test Suite
---------------------------------------------------------------------------------------------------
do
	local function inspectLua51(path)
		local fh = assert(io.open(path, "rb"))
		local src = fh:read("*a")
		fh:close()
		local nonAscii = 0
		for i = 1, #src do
			if src:byte(i) >= 128 then nonAscii = nonAscii + 1 end
		end
		local fn, err = loadfile(path)
		check(type(fn) == "function", "loadfile succeeds for " .. path .. ": " .. tostring(err))
		local bin = string.dump(fn)
		local intSize, sizeTSize, numSize = bin:byte(8), bin:byte(9), bin:byte(11)
		local pos = 13
		local function u8() local v = bin:byte(pos); pos = pos + 1; return v end
		local function u32()
			local a, b, c, d = bin:byte(pos, pos + 3)
			pos = pos + 4
			return a + b * 256 + c * 65536 + d * 16777216
		end
		local function readN(nBytes)
			local val, mult = 0, 1
			for _ = 1, nBytes do val = val + bin:byte(pos) * mult; pos = pos + 1; mult = mult * 256 end
			return val
		end
		local function readStr()
			local len = readN(sizeTSize)
			if len > 0 then pos = pos + len end
		end
		local topLoc, maxLoc, maxUps, sg = 0, 0, 0, 0
		local function walk(isTop)
			readStr(); readN(intSize); readN(intSize)
			local nups = u8(); u8(); u8(); u8()
			if nups > maxUps then maxUps = nups end
			local codeN = readN(intSize)
			for _ = 1, codeN do
				if (u32() % 64) == 7 then sg = sg + 1 end
			end
			local constN = readN(intSize)
			for _ = 1, constN do
				local t = u8()
				if t == 1 then u8()
				elseif t == 3 then pos = pos + numSize
				elseif t == 4 then readStr()
				end
			end
			local protoN = readN(intSize)
			for _ = 1, protoN do walk(false) end
			local lineN = readN(intSize)
			pos = pos + lineN * intSize
			local locN = readN(intSize)
			local ev = {}
			for _ = 1, locN do
				readStr()
				ev[#ev + 1] = { readN(intSize), 1 }
				ev[#ev + 1] = { readN(intSize), -1 }
			end
			table.sort(ev, function(a, b) if a[1] ~= b[1] then return a[1] < b[1] end return a[2] < b[2] end)
			local cur, peak = 0, 0
			for i = 1, #ev do cur = cur + ev[i][2]; if cur > peak then peak = cur end end
			if isTop then topLoc = peak end
			if peak > maxLoc then maxLoc = peak end
			local upN = readN(intSize)
			for _ = 1, upN do readStr() end
		end
		walk(true)
		return topLoc, maxLoc, maxUps, sg, nonAscii
	end

	local zeroGlobalFiles = {
		addonDir .. "RecipeStats.lua",
		addonDir .. "Calculators.lua",
		addonDir .. "SuperListModel.lua",
		addonDir .. "UI_SuperList.lua",
		addonDir .. "StockBookModel.lua",
		addonDir .. "UI_StockBook.lua",
		addonDir .. "UI_Professor.lua",
		testsDir .. "test_stage4_ux_extras.lua",
	}
	for _, p in ipairs(zeroGlobalFiles) do
		local topL, maxL, maxU, sg, na = inspectLua51(p)
		check(sg == 0, p .. " has OP_SETGLOBAL == 0 (got " .. tostring(sg) .. ")")
		check(maxL <= 170, p .. " peak concurrent locals <= 170 (got " .. tostring(maxL) .. ")")
		check(maxU <= 52, p .. " max upvalues <= 52 (got " .. tostring(maxU) .. ")")
		if p:find("test_stage4_ux_extras.lua", 1, true) or p:find("StockBook", 1, true) then
			check(na == 0, p .. " is pure ASCII (nonAscii=" .. tostring(na) .. ")")
		end
	end
	local mmTop, mmMax, mmUps = inspectLua51(addonDir .. "MerchantMaster.lua")
	check(mmTop <= 145 and mmMax <= 150 and mmUps <= 52,
		string.format("MerchantMaster.lua stays under local/upvalue caps (top=%d max=%d ups=%d)", mmTop, mmMax, mmUps))
end

---------------------------------------------------------------------------------------------------
-- 1. All Recipes -> Filters: Master Chef (Cooking) & Bartering (Cheaper Vendor) Legacy Perks
---------------------------------------------------------------------------------------------------
do
	local savedMC = db.superListMasterChef
	local savedBarter = db.superListBartering
	local savedDetect = ns.MP and ns.MP.DetectLegacyPerks
	local savedGetBarter = ns.GetBarteringRank
	local savedBarterOv = db.barteringOverride
	local savedHonored = db.vendorHonoredDiscount
	local savedPrices = db.ahPrices
	local savedEcon = db.economy
	local savedSrc = db.priceSource
	local savedTab = app.activeTab
	local savedOpenDrop = ns.Theme.OpenDropDown
	local savedLiveVendor = db.liveVendorBuy
	local savedLiveVendorGlobal = db.liveVendorBuyGlobal

	local ok, err = pcall(function()
		eq(db.superListMasterChef, "auto", "Default MerchantMasterDB.superListMasterChef is 'auto'")
		eq(db.superListBartering, "auto", "Default MerchantMasterDB.superListBartering is 'auto'")

		local livePerks = { detected = true, masterChef = 0, bartering = 0, overtime = 0, perfBonus = 0, fieldGuide = 0 }
		ns.MP.DetectLegacyPerks = function() return livePerks end
		ns.GetBarteringRank = function() return livePerks.bartering end
		db.barteringOverride = nil
		db.vendorHonoredDiscount = false
		db.liveVendorBuy = {}
		db.liveVendorBuyGlobal = {}
		if ns.InvalidateVendorDiscountCache then ns.InvalidateVendorDiscountCache() end

		-- Open All Recipes tab and FILTERS popover
		app.panel:Show()
		app.setTab("recipes")
		local opened = app.toggleScreenFilters(ui.toolsBtn)
		check(opened == true and ui.sidebarOptionsHost:IsShown(), "All Recipes FILTERS popover opens")
		check(ui.superListMasterChefBtn ~= nil and ui.superListMasterChefBtn:IsShown(),
			"All Recipes FILTERS popover renders Master Chef dropdown on 'recipes'")
		check(ui.superListBarteringBtn ~= nil and ui.superListBarteringBtn:IsShown(),
			"All Recipes FILTERS popover renders Bartering dropdown on 'recipes'")
		eq(ui.superListMasterChefBtn:GetText(), "Master Chef: Auto (Live 0/5)",
			"Master Chef button shows Auto (Live 0/5) initially")
		eq(ui.superListBarteringBtn:GetText(), "Barter: Auto (Live 0/2)",
			"Barter button shows Auto (Live 0/2) initially")

		-- Verify non-recipes tab hides both legacy controls
		app.setTab("crates")
		check(not ui.superListMasterChefBtn:IsShown() and not ui.superListBarteringBtn:IsShown(),
			"Non-recipes tab hides All Recipes Master Chef & Bartering filter controls")
		app.setTab("recipes")
		app.openSidebarPopover("filters", ui.toolsBtn)
		check(ui.superListMasterChefBtn:IsShown() and ui.superListBarteringBtn:IsShown(),
			"Returning to 'recipes' FILTERS popover shows both legacy perk controls")

		-- Verify live perk label sync when character perks change
		livePerks.masterChef = 3
		livePerks.bartering = 1
		if ns.InvalidateVendorDiscountCache then ns.InvalidateVendorDiscountCache() end
		app.syncSuperListLegacyControls()
		eq(ui.superListMasterChefBtn:GetText(), "Master Chef: Auto (Live 3/5)",
			"Master Chef auto label reflects live detected 3/5 rank")
		eq(ui.superListBarteringBtn:GetText(), "Barter: Auto (Live 1/2)",
			"Barter auto label reflects live detected 1/2 rank")

		-- Verify dropdown menu options and left-click / right-click behavior
		local capturedMenu, capturedOnPick
		ns.Theme.OpenDropDown = function(_, menu, _, onPick)
			capturedMenu = menu
			capturedOnPick = onPick
		end
		ui.superListMasterChefBtn:GetScript("OnClick")(ui.superListMasterChefBtn, "LeftButton")
		check(type(capturedMenu) == "table" and #capturedMenu == 7
			and capturedMenu[1].key == "auto" and capturedMenu[7].key == 5,
			"Master Chef dropdown provides Auto + 0..5 options")
		capturedOnPick(5)
		eq(db.superListMasterChef, 5, "Selecting Master Chef 5/5 persists MerchantMasterDB.superListMasterChef = 5")
		eq(ui.superListMasterChefBtn:GetText(), "Master Chef: 5/5 (+50%)",
			"Master Chef label updates to 5/5 (+50%)")

		ui.superListBarteringBtn:GetScript("OnClick")(ui.superListBarteringBtn, "LeftButton")
		check(type(capturedMenu) == "table" and #capturedMenu == 4
			and capturedMenu[1].key == "auto" and capturedMenu[4].key == 2,
			"Bartering dropdown provides Auto + 0..2 options")
		capturedOnPick(2)
		eq(db.superListBartering, 2, "Selecting Bartering 2/2 persists MerchantMasterDB.superListBartering = 2")
		eq(ui.superListBarteringBtn:GetText(), "Barter: 2/2 (-10%)",
			"Barter label updates to 2/2 (-10%)")

		-- Context propagation check
		local slCtx = app.buildSuperListContext()
		eq(slCtx.masterChefMode, 5, "buildSuperListContext passes masterChefMode = 5")
		eq(slCtx.barteringMode, 2, "buildSuperListContext passes barteringMode = 2")
		eq(slCtx.statsContext.masterChefMode, 5, "getRecipeStatsContext passes masterChefMode = 5")
		eq(slCtx.statsContext.barteringMode, 2, "getRecipeStatsContext passes barteringMode = 2")

		-- Right-click resets each control back to "auto"
		ui.superListMasterChefBtn:GetScript("OnClick")(ui.superListMasterChefBtn, "RightButton")
		eq(db.superListMasterChef, "auto", "Right-click on Master Chef resets to 'auto'")
		eq(ui.superListMasterChefBtn:GetText(), "Master Chef: Auto (Live 3/5)",
			"Right-click restores Master Chef Auto label")
		ui.superListBarteringBtn:GetScript("OnClick")(ui.superListBarteringBtn, "RightButton")
		eq(db.superListBartering, "auto", "Right-click on Bartering resets to 'auto'")
		eq(ui.superListBarteringBtn:GetText(), "Barter: Auto (Live 1/2)",
			"Right-click restores Bartering Auto label")

		-- Reset Filters restores both overrides to "auto"
		db.superListMasterChef = 4
		db.superListBartering = 2
		app.resetSuperListFilters()
		eq(db.superListMasterChef, "auto", "resetSuperListFilters resets superListMasterChef to 'auto'")
		eq(db.superListBartering, "auto", "resetSuperListFilters resets superListBartering to 'auto'")

		-- Exact math verification: Master Chef 5/5 (+50% Cooking output/profit, non-Cooking unchanged)
		-- and Bartering 2/2 (-10% NPC vendor mat cost, propagating to sub-crafts!)
		local econ = "Normal-Horde"
		db.economy, db.priceSource = econ, "live"
		local now = time()
		local mkt = { _scannedAt = now }

		-- Find a Cooking recipe with a vendor reagent (or any sellable Cooking recipe) and a non-Cooking recipe with a vendor reagent
		local cookRec, nonCookVendorRec, vendorMatID, vendorBasePrice
		for _, r in ipairs(ns.RECIPES or {}) do
			local reags = ns.ResolveRecipeReagents and ns.ResolveRecipeReagents(r) or r.reagents
			if not r.isEnchant and r.outputItemID and r.sellable ~= false and type(reags) == "table" and #reags > 0 then
				if not cookRec and r.prof == "cooking" then
					cookRec = r
				end
				if not nonCookVendorRec and r.prof ~= "cooking" and r.prof ~= "gather" then
					for _, rg in ipairs(reags) do
						local rid = rg[1] or rg.itemID
						local vp = rid and ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[rid]
						if vp and vp >= 100 then
							nonCookVendorRec = r
							vendorMatID = rid
							vendorBasePrice = vp
							break
						end
					end
				end
			end
			if cookRec and nonCookVendorRec then break end
		end
		check(cookRec ~= nil and nonCookVendorRec ~= nil and vendorMatID ~= nil,
			"Found real Cooking recipe and non-Cooking vendor-reagent recipe in catalog")

		-- Seed deterministic prices (high AH price for vendor mat so vendor price always wins)
		local function seedRecipe(r, outPrice, nonVendorPrice)
			mkt[r.outputItemID] = { price = outPrice, qty = 5, at = now }
			local reags = ns.ResolveRecipeReagents and ns.ResolveRecipeReagents(r) or r.reagents
			for _, rg in ipairs(reags) do
				local rid = rg[1] or rg.itemID
				if rid then
					if ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[rid] then
						mkt[rid] = { price = ns.VENDOR_REAGENTS[rid] * 10, qty = 20, at = now }
					else
						mkt[rid] = { price = nonVendorPrice, qty = 20, at = now }
					end
				end
			end
		end
		seedRecipe(cookRec, 2000, 300)
		seedRecipe(nonCookVendorRec, 20000, 1000)
		db.ahPrices = { [econ] = mkt }
		livePerks.masterChef = 0
		livePerks.bartering = 0
		ns.InvalidatePriceCache()
		if ns.InvalidateVendorDiscountCache then ns.InvalidateVendorDiscountCache() end

		local baseOpts = {
			economy = econ,
			applyAHCut = true,
			subCraftMode = "buy_only",
			profMap = { cooking = 300, [nonCookVendorRec.prof] = 300 },
		}

		local ctx0 = { economy = econ, applyAHCut = true, subCraftMode = "buy_only", profMap = baseOpts.profMap, masterChefMode = 0, barteringMode = 0 }
		local ctxMC5 = { economy = econ, applyAHCut = true, subCraftMode = "buy_only", profMap = baseOpts.profMap, masterChefMode = 5, barteringMode = 0 }
		local ctxB2 = { economy = econ, applyAHCut = true, subCraftMode = "buy_only", profMap = baseOpts.profMap, masterChefMode = 0, barteringMode = 2 }

		local cook0 = ns.RecipeStats.Get(cookRec, ctx0)
		local cook5 = ns.RecipeStats.Get(cookRec, ctxMC5)
		local baseMade = math.max(1, tonumber(cookRec.numMade) or 1)
		check(math.abs((cook0.expectedYield or 0) - baseMade) < 1e-6,
			"Cooking Master Chef 0/5 expectedYield equals base numMade")
		check(math.abs((cook5.expectedYield or 0) - (baseMade * 1.5)) < 1e-6,
			"Cooking Master Chef 5/5 gives +50% expected yield (1.5x numMade)")
		check(cook5.craftCost < cook0.craftCost and cook5.profit > cook0.profit,
			string.format("Cooking Master Chef 5/5 lowers unit craftCost (%d -> %d) and raises unit profit (%d -> %d)",
				cook0.craftCost or -1, cook5.craftCost or -1, cook0.profit or -1, cook5.profit or -1))
		-- Exact ratio check: unit cost at 5/5 = round(batchCost / (baseMade * 1.5))
		local batchCost0 = 0
		for _, rg in ipairs(cook0.craftBreakdown or {}) do batchCost0 = batchCost0 + (rg.lineCost or 0) end
		eq(cook5.craftCost, math.floor((batchCost0 / (baseMade * 1.5)) + 0.5),
			"Cooking Master Chef 5/5 unit craftCost matches exact batchCost / (1.5 * numMade)")

		-- Non-Cooking recipe is 100% unchanged by Master Chef 5/5
		local nc0 = ns.RecipeStats.Get(nonCookVendorRec, ctx0)
		local ncMC5 = ns.RecipeStats.Get(nonCookVendorRec, ctxMC5)
		eq(ncMC5.craftCost, nc0.craftCost, "Non-Cooking craftCost is unchanged by Master Chef 5/5")
		eq(ncMC5.profit, nc0.profit, "Non-Cooking profit is unchanged by Master Chef 5/5")
		eq(ncMC5.expectedYield, nc0.expectedYield, "Non-Cooking expectedYield is unchanged by Master Chef 5/5")

		-- Bartering 2/2 cuts NPC vendor mat cost by -10%
		local ncB2 = ns.RecipeStats.Get(nonCookVendorRec, ctxB2)
		check(ncB2.craftCost < nc0.craftCost and ncB2.profit > nc0.profit,
			string.format("Bartering 2/2 lowers vendor-mat recipe craftCost (%d -> %d) and raises profit (%d -> %d)",
				nc0.craftCost or -1, ncB2.craftCost or -1, nc0.profit or -1, ncB2.profit or -1))
		local vUnit0, vUnit2
		for _, rg in ipairs(nc0.craftBreakdown or {}) do if rg.itemID == vendorMatID then vUnit0 = rg.unitCost end end
		for _, rg in ipairs(ncB2.craftBreakdown or {}) do if rg.itemID == vendorMatID then vUnit2 = rg.unitCost end end
		eq(vUnit0, vendorBasePrice, "Bartering 0/2 vendor mat unit cost equals full base vendor price")
		eq(vUnit2, math.floor(vendorBasePrice * 0.90 + 0.5), "Bartering 2/2 vendor mat unit cost is -10%")

		-- QuickLook also receives barteringRankOverride = 2
		local ql0 = ns.RecipeStats.BuildQuickLook(nc0, ctx0, now)
		local ql2 = ns.RecipeStats.BuildQuickLook(ncB2, ctxB2, now)
		local qMover0, qMover2
		for _, mv in ipairs((ql0 and ql0.movers) or {}) do if mv.itemID == vendorMatID then qMover0 = mv.unitPrice end end
		for _, mv in ipairs((ql2 and ql2.movers) or {}) do if mv.itemID == vendorMatID then qMover2 = mv.unitPrice end end
		eq(qMover0, vendorBasePrice, "QuickLook Bartering 0/2 vendor reagent unitPrice matches 0% discount")
		eq(qMover2, math.floor(vendorBasePrice * 0.90 + 0.5), "QuickLook Bartering 2/2 vendor reagent unitPrice matches -10%")

		-- Sub-craft propagation via Calculators.lua: craft a synthetic recipe whose reagent is nonCookVendorRec.outputItemID
		local parentReags = { { nonCookVendorRec.outputItemID, 1 } }
		mkt[nonCookVendorRec.outputItemID] = { price = 999999, qty = 5, at = now } -- force sub-craft
		ns.InvalidatePriceCache()
		local subCost0 = ns.ComputeSmartCraftCost(parentReags, 1, 999991, {
			parentProf = nonCookVendorRec.prof,
			profMap = { [nonCookVendorRec.prof] = 300 },
			subCraftMode = "all_sub",
			barteringRank = 0,
		})
		local subCost2 = ns.ComputeSmartCraftCost(parentReags, 1, 999991, {
			parentProf = nonCookVendorRec.prof,
			profMap = { [nonCookVendorRec.prof] = 300 },
			subCraftMode = "all_sub",
			barteringRank = 2,
		})
		check(subCost0 ~= nil and subCost2 ~= nil and subCost2 < subCost0,
			string.format("Calculators.lua propagates barteringRank=2 into sub-crafts (%s -> %s)", tostring(subCost0), tostring(subCost2)))

		-- Live "auto" detection works automatically without manual override
		livePerks.masterChef = 5
		livePerks.bartering = 2
		if ns.InvalidateVendorDiscountCache then ns.InvalidateVendorDiscountCache() end
		local ctxAuto = { economy = econ, applyAHCut = true, subCraftMode = "buy_only", profMap = baseOpts.profMap, masterChefMode = "auto", barteringMode = "auto" }
		local cookAuto = ns.RecipeStats.Get(cookRec, ctxAuto)
		local ncAuto = ns.RecipeStats.Get(nonCookVendorRec, ctxAuto)
		eq(cookAuto.expectedYield, baseMade * 1.5, "Live 'auto' detects Master Chef 5/5 on Cooking recipe")
		eq(ncAuto.craftCost, ncB2.craftCost, "Live 'auto' detects Bartering 2/2 on vendor-mat recipe")

		if ui.sidebarOptionsHost:IsShown() then ui.sidebarOptionsHost:Hide() end
	end)

	ns.Theme.OpenDropDown = savedOpenDrop
	db.superListMasterChef = savedMC
	db.superListBartering = savedBarter
	if ns.MP then ns.MP.DetectLegacyPerks = savedDetect end
	ns.GetBarteringRank = savedGetBarter
	db.barteringOverride = savedBarterOv
	db.vendorHonoredDiscount = savedHonored
	db.ahPrices = savedPrices
	db.economy = savedEcon
	db.priceSource = savedSrc
	db.liveVendorBuy = savedLiveVendor
	db.liveVendorBuyGlobal = savedLiveVendorGlobal
	ns.InvalidatePriceCache()
	if ns.InvalidateVendorDiscountCache then ns.InvalidateVendorDiscountCache() end
	if savedTab then app.setTab(savedTab) end
	if app.syncSuperListLegacyControls then app.syncSuperListLegacyControls() end
	if not ok then error(err, 0) end
end

---------------------------------------------------------------------------------------------------
-- 2. Stock Book "This Character" vs "All Characters" Filter & Scoped Restock All
---------------------------------------------------------------------------------------------------
do
	local SBM = ns.StockBookModel
	local SBUI = ns.StockBookUI
	check(SBM ~= nil and SBUI ~= nil, "StockBookModel and StockBookUI are loaded")

	local savedScope = db.stockBookCharScope
	local savedBook = db.stockBook
	local savedQueue = db.craftOrderQueue
	local savedPrices = db.ahPrices
	local savedEcon = db.economy
	local savedSrc = db.priceSource
	local savedGetLiveProfs = ns.GetLivePlayerProfessions
	local savedGetProfs = ns.GetPlayerProfessions
	local savedTab = app.activeTab

	local ok, err = pcall(function()
		eq(db.stockBookCharScope, "all", "Default MerchantMasterDB.stockBookCharScope is 'all'")

		-- Pick real craftable Tailoring, Cooking, and Engineering recipes from catalog
		local tailorRec, cookRec, engRec
		for _, r in ipairs(ns.RECIPES or {}) do
			if SBM.IsCraftableRecipe(r) and (tonumber(r.cd) or 0) < 60 then
				if not tailorRec and r.prof == "tailoring" then tailorRec = r
				elseif not cookRec and r.prof == "cooking" then cookRec = r
				elseif not engRec and r.prof == "engineering" then engRec = r
				end
			end
			if tailorRec and cookRec and engRec then break end
		end
		check(tailorRec and cookRec and engRec, "Found craftable Tailoring, Cooking, and Engineering recipes")

		local econ = "Normal-Horde"
		db.economy, db.priceSource = econ, "live"
		db.stockBook = {}
		db.craftOrderQueue = {}
		local now = time()
		local mkt = { _scannedAt = now }
		for _, r in ipairs({ tailorRec, cookRec, engRec }) do
			mkt[r.outputItemID] = { price = 50000, qty = 3, at = now }
			for _, rg in ipairs(ns.ResolveRecipeReagents(r) or r.reagents or {}) do
				local rid = rg[1] or rg.itemID
				if rid then mkt[rid] = { price = 200, qty = 50, at = now } end
			end
		end
		db.ahPrices = { [econ] = mkt }
		ns.InvalidatePriceCache()

		-- Logged-in character (e.g. Nine Spirits) is Tailor + Cook; alt is Engineer
		local liveProfs = { tailoring = 300, cooking = 300 }
		local mergedProfs = { tailoring = 300, cooking = 300, engineering = 300 }
		ns.GetLivePlayerProfessions = function() return liveProfs end
		ns.GetPlayerProfessions = function() return mergedProfs end

		SBM.Invalidate(nil, "full")
		SBM.AddRecipe(tailorRec.outputItemID, { targetQty = 5, spellID = tailorRec.spellID }, econ)
		SBM.AddRecipe(cookRec.outputItemID, { targetQty = 5, spellID = cookRec.spellID }, econ)
		SBM.AddRecipe(engRec.outputItemID, { targetQty = 5, spellID = engRec.spellID }, econ)

		-- Verify BuildSnapshot computes row.isThisChar from live professions (NOT alt-merged profMap)
		local snap = SBM.BuildSnapshot(econ, { profMap = mergedProfs, force = true })
		eq(#snap.rows, 3, "Stock Book snapshot has all 3 tracked recipes")
		eq(snap.byItemID[tailorRec.outputItemID].isThisChar, true, "Tailor recipe marked isThisChar = true for Tailor")
		eq(snap.byItemID[cookRec.outputItemID].isThisChar, true, "Cooking recipe marked isThisChar = true for Tailor/Cook")
		eq(snap.byItemID[engRec.outputItemID].isThisChar, false, "Engineer alt recipe marked isThisChar = false for Tailor")

		-- Verify headless fallback when GetLivePlayerProfessions returns {}
		ns.GetLivePlayerProfessions = function() return {} end
		local snapFallback = SBM.BuildSnapshot(econ, { profMap = { tailoring = 300 }, force = true })
		eq(snapFallback.byItemID[tailorRec.outputItemID].isThisChar, true, "Headless fallback uses profMap for Tailor")
		eq(snapFallback.byItemID[engRec.outputItemID].isThisChar, false, "Headless fallback hides Engineer when profMap lacks Engineering")

		-- Restore live professions for UI test
		ns.GetLivePlayerProfessions = function() return liveProfs end
		db.stockBookCharScope = "all"
		app.panel:Show()
		app.setTab("stock_book")
		local sbView = SBUI._view
		check(sbView ~= nil and sbView.controlCard ~= nil, "Stock Book view mounted")
		local cc = sbView.controlCard
		check(cc.charFilterBtn ~= nil, "Stock Book control bar exposes card.charFilterBtn")

		SBUI.Layout(1020, 620)
		SBUI.Refresh({ econInfo = { effectiveKey = econ }, profMap = mergedProfs })
		eq(cc.charFilterBtn:GetText(), "All Characters", "charFilterBtn defaults to 'All Characters'")
		eq(#sbView._filteredRows, 3, "All Characters shows all 3 recipes (Tailor + Cook + Engineer)")
		eq(cc.restockAllBtn:GetText(), "Restock All (3)", "All Characters Restock All counts all 3 recipes")

		-- Click charFilterBtn -> "This Character"
		cc.charFilterBtn:GetScript("OnClick")(cc.charFilterBtn, "LeftButton")
		eq(db.stockBookCharScope, "this", "Clicking charFilterBtn persists MerchantMasterDB.stockBookCharScope = 'this'")
		eq(cc.charFilterBtn:GetText(), "This Character", "charFilterBtn label updates to 'This Character'")
		eq(#sbView._filteredRows, 2, "This Character filters out Engineer alt recipe (shows Tailor + Cook)")
		for _, row in ipairs(sbView._filteredRows) do
			check(row.itemID ~= engRec.outputItemID, "Filtered rows exclude Engineer alt item")
		end
		eq(cc.restockAllBtn:GetText(), "Restock All (2)",
			"Restock All (N) scopes count to This Character's 2 recipes")

		-- Tooltip updates for active "This Character" state
		cc.charFilterBtn:GetScript("OnEnter")(cc.charFilterBtn)
		local tipText = table.concat(_G.GameTooltip._stage4Lines or {}, " ")
		check(tipText:find("live professions", 1, true) ~= nil and tipText:find("Restock All", 1, true) ~= nil,
			"charFilterBtn tooltip explains live profession filtering & Restock All scoping")
		_G.GameTooltip:Hide()

		-- CRITICAL: Restock All while "This Character" is active MUST NOT queue Engineer alt recipe!
		db.craftOrderQueue = {}
		cc.restockAllBtn:GetScript("OnClick")(cc.restockAllBtn, "LeftButton")
		eq(#db.craftOrderQueue, 2, "Restock All in 'This Character' mode queues ONLY 2 this-char recipes")
		local queuedIDs = {}
		for _, q in ipairs(db.craftOrderQueue) do queuedIDs[q.outputItemID or q.itemID] = true end
		check(queuedIDs[tailorRec.outputItemID] == true and queuedIDs[cookRec.outputItemID] == true
			and queuedIDs[engRec.outputItemID] == nil,
			"Restock All queued Tailor & Cook and skipped Engineer alt recipe")

		-- Empty-state check when ONLY Engineer alt recipe is tracked and "This Character" is selected
		SBM.RemoveItem(tailorRec.outputItemID, econ)
		SBM.RemoveItem(cookRec.outputItemID, econ)
		SBUI.Refresh({ econInfo = { effectiveKey = econ }, profMap = mergedProfs })
		eq(#sbView._filteredRows, 0, "Only-alt Stock Book shows 0 rows under 'This Character'")
		check(sbView.tableCard.emptyState:IsShown(), "Empty state appears when all tracked items belong to alts")
		local emptyTitle = sbView.tableCard.emptyState.titleFs:GetText() or ""
		check(emptyTitle:find("character", 1, true) ~= nil,
			"Empty state clearly explains character profession filter (got: " .. emptyTitle .. ")")
		sbView.tableCard.emptyState.clearBtn:GetScript("OnClick")(sbView.tableCard.emptyState.clearBtn, "LeftButton")
		eq(db.stockBookCharScope, "all", "Clicking empty-state button resets stockBookCharScope to 'all'")
		eq(#sbView._filteredRows, 1, "Resetting from empty state reveals the alt recipe")

		-- Responsive layout zero-overlap check across narrow..wide widths
		for _, w in ipairs({ 560, 660, 740, 860, 960, 1180 }) do
			SBUI.Layout(w, 560)
			if w < 740 then
				local row2End = 10 + cc.upkeepBtn:GetWidth() + 4 + cc.triggerBtn:GetWidth() + 4
					+ cc.batchBtn:GetWidth() + 4 + cc.charFilterBtn:GetWidth()
				check(row2End <= w - 10, "Stock Book wrap row 2 with charFilterBtn fits at w=" .. w)
			elseif w >= 940 then
				local leftEnd = 10 + cc.addBtn:GetWidth() + 4 + cc.filterBtn:GetWidth() + 4
					+ cc.charFilterBtn:GetWidth() + 4 + cc.upkeepBtn:GetWidth() + 4
					+ cc.triggerBtn:GetWidth() + 4 + cc.batchBtn:GetWidth() + 4 + cc.skipLossBtn:GetWidth()
				local rightStart = w - 10 - cc.restockAllBtn:GetWidth() - 5 - cc.useAllSugBtn:GetWidth() - 5 - cc.quickRefreshBtn:GetWidth()
				check(leftEnd < rightStart, string.format("Stock Book wide row 1 zero overlap at w=%d (%d < %d)", w, leftEnd, rightStart))
			else
				check(cc.charFilterBtn:GetHeight() == 20 and sbView._charBtnOnRow2 == true,
					"Stock Book medium width w=" .. w .. " docks charFilterBtn cleanly on row 2 left")
			end
		end
	end)

	db.stockBookCharScope = savedScope
	db.stockBook = savedBook
	db.craftOrderQueue = savedQueue
	db.ahPrices = savedPrices
	db.economy = savedEcon
	db.priceSource = savedSrc
	ns.GetLivePlayerProfessions = savedGetLiveProfs
	ns.GetPlayerProfessions = savedGetProfs
	SBM.Invalidate(nil, "full")
	ns.InvalidatePriceCache()
	if savedTab then app.setTab(savedTab) end
	if not ok then error(err, 0) end
end

---------------------------------------------------------------------------------------------------
-- 3. Top-Left scopeSeg / charScopeSeg Removed Cleanly Across Standard + Custom Skins
---------------------------------------------------------------------------------------------------
do
	local savedSkin = Theme.GetSkin and Theme.GetSkin() or "standard"
	local savedCollapsed = app.isSidebarCollapsed and app.isSidebarCollapsed() or false
	local savedTab = app.activeTab
	local savedUnlock = db.unlockFilter
	local savedKnown = db.knownRecipesOnly
	local savedAllChars = db.craftableAllChars

	local ok, err = pcall(function()
		check(ui.scopeSeg == nil, "app.ui.scopeSeg is nil (removed)")
		check(ui.charScopeSeg == nil, "app.ui.charScopeSeg is nil (removed)")
		check(app.canFitToolbarCharScope == nil, "app.canFitToolbarCharScope is nil (removed)")
		check(app.syncToolbarCharScope == nil, "app.syncToolbarCharScope is nil (removed)")

		-- Check Standard skin geometry
		Theme.SetSkin("standard", true)
		app.panel:Show()
		app.refresh()
		local stPt, stRel, _, stX, stY = ui.searchWrap:GetPoint(1)
		eq(stPt, "TOPLEFT", "Standard skin searchWrap anchored TOPLEFT")
		eq(stRel, ui.sidebar, "Standard skin searchWrap parented/anchored to sidebar")
		eq(stX, 12, "Standard skin searchWrap x=12")
		eq(stY, -74, "Standard skin searchWrap clears brand header at y=-74")
		local _, _, _, _, stOvY = ui.sidebarSections[1]:GetPoint(1)
		check(stOvY <= (stY - ui.searchWrap:GetHeight()),
			"Standard skin OVERVIEW clears searchWrap bottom with zero overlap")

		-- Check all custom Warcraft/Goblin skins: searchWrap shifts cleanly to top of left sidebar (-8)
		for _, skinKey in ipairs({ "goblin", "alliance", "horde", "classic" }) do
			Theme.SetSkin(skinKey, true)
			app.refresh()
			local pt, rel, relPt, x, y = ui.searchWrap:GetPoint(1)
			eq(pt, "TOPLEFT", skinKey .. ": searchWrap anchored TOPLEFT")
			eq(rel, ui.sidebar, skinKey .. ": searchWrap anchored to sidebar")
			eq(relPt, "TOPLEFT", skinKey .. ": searchWrap relative TOPLEFT")
			eq(x, 12, skinKey .. ": searchWrap x=12")
			eq(y, -8, skinKey .. ": searchWrap sits at top of sidebar y=-8 (zero dead gap)")
			eq(ui.searchWrap:GetHeight(), 26, skinKey .. ": searchWrap height is 26")
			local cPt, cRel, _, cX, cY = ui.sidebarCollapseBtn:GetPoint(1)
			eq(cPt, "TOPRIGHT", skinKey .. ": sidebarCollapseBtn anchored TOPRIGHT")
			eq(cRel, ui.sidebar, skinKey .. ": sidebarCollapseBtn anchored to sidebar")
			eq(cX, -10, skinKey .. ": sidebarCollapseBtn x=-10")
			eq(cY, -9, skinKey .. ": sidebarCollapseBtn aligns with searchWrap at y=-9")
			local _, _, _, _, ovY = ui.sidebarSections[1]:GetPoint(1)
			check(ovY == -38 and ovY < (y - ui.searchWrap:GetHeight()),
				skinKey .. ": OVERVIEW sits cleanly below searchWrap at y=-38 (zero dead gap/overlap)")
		end

		-- Collapsible sidebar flyout open/close stays 100% nil-safe without scopeSeg
		Theme.SetSkin("goblin", true)
		app.setSidebarCollapsed(true)
		app.openSidebarFlyout(true)
		app.closeSidebarFlyout(true)
		ns._mmHostAnim.Step(0.30)
		app.setSidebarCollapsed(false)
		check(not app.isSidebarCollapsed(), "Collapsible sidebar flyout open/close succeeds cleanly")

		-- Professor resetFilters stays 100% nil-safe without scopeSeg
		if ns.MP and ns.MP.app and ns.MP.app.resetFilters then
			app.setTab("prof_browse")
			ns.MP.app.resetFilters()
			app.setTab("prof_path")
			ns.MP.app.resetFilters()
		end

		-- Underlying unlockFilter / knownRecipesOnly / craftableAllChars in Filters popover still work 100%
		app.setTab("recipes")
		db.unlockFilter = "applies"
		db.knownRecipesOnly = false
		app.refresh()
		eq(ui.unlockBtn:GetText(), "Show: My Profs (Potential)",
			"Filters popover unlockBtn still drives unlockFilter='applies'")
		db.knownRecipesOnly = true
		db.unlockFilter = "known"
		app.setCraftableAllChars(true)
		local ctxAll = app.buildSuperListContext()
		check(ctxAll.knownRecipesOnly == true and ctxAll.craftableAllChars == true,
			"Underlying knownRecipesOnly & craftableAllChars still propagate to SuperList context")
		app.setCraftableAllChars(false)
		check(db.craftableAllChars == false, "setCraftableAllChars(false) restores current-char scope")
	end)

	db.unlockFilter = savedUnlock
	db.knownRecipesOnly = savedKnown
	db.craftableAllChars = savedAllChars
	if app.setSidebarCollapsed then app.setSidebarCollapsed(savedCollapsed) end
	if Theme.SetSkin then Theme.SetSkin(savedSkin, true) end
	if savedTab then app.setTab(savedTab) end
	app.refresh()
	if not ok then error(err, 0) end
end

print(string.format("PASS: test_stage4_ux_extras (%d assertions)", assertions))
