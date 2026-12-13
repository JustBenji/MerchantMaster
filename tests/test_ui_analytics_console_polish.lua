-- Analytics UI, Deep Analysis, Console & Tooltips Polish Verification Suite (Pure Lua 5.1)
local testsDir = (debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./"
local rootDir = testsDir .. "../"
local ns, createdFrames, hostEnv = dofile(testsDir .. "host_fixture.lua")
local check = hostEnv.check
local app = ns.app
local Theme = ns.Theme
local Console = ns.UIConsole
local DA = ns.DeepAnalysis
local assertions = 0

local function assertCheck(cond, msg)
	assertions = assertions + 1
	check(cond, msg)
end

local function plain(s)
	return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""))
end

local function readSource(relPath)
	local f = assert(io.open(rootDir .. relPath, "rb"), "cannot open " .. relPath)
	local src = f:read("*a")
	f:close()
	return src
end

-- Trigger ADDON_LOADED / PLAYER_LOGIN if not yet initialized
if not app.charKey and hostEnv.eventFrame and hostEnv.eventFrame._scripts.OnEvent then
	hostEnv.eventFrame._scripts.OnEvent(hostEnv.eventFrame, "ADDON_LOADED", "MerchantMaster")
	hostEnv.eventFrame._scripts.OnEvent(hostEnv.eventFrame, "PLAYER_LOGIN")
end

---------------------------------------------------------------------------------------------------
-- 1. Static Hygiene: Zero OnUpdate, Zero NewTicker, Zero textGold, Local Hour in Deep Analysis
---------------------------------------------------------------------------------------------------
do
	for _, rel in ipairs({ "Analytics/UI.lua", "Analytics/Tooltips.lua", "UI_Console.lua" }) do
		local src = readSource(rel)
		assertCheck(not src:match('SetScript%s*%(%s*["\']OnUpdate["\']'), rel .. " contains zero OnUpdate scripts")
		assertCheck(not src:find("C_Timer.NewTicker", 1, true), rel .. " contains zero C_Timer.NewTicker calls")
	end

	local consoleSrc = readSource("UI_Console.lua")
	assertCheck(consoleSrc:find('"textGold"', 1, true) == nil, "UI_Console.lua no longer references nonexistent 'textGold'")
	assertCheck(consoleSrc:find("formatPreviewMoney", 1, true) == nil, "UI_Console.lua removes divergent formatPreviewMoney helper (CORE-061)")
	assertCheck(consoleSrc:find("Don't open automatically", 1, true) == nil, "UI_Console.lua removes double-negative AH auto-open label")
	assertCheck(consoleSrc:find("not to use cold items", 1, true) == nil, "UI_Console.lua removes double-negative cold filter label")
	-- Pure ASCII check for UI_Console.lua
	local nonAscii = 0
	for i = 1, #consoleSrc do
		if consoleSrc:byte(i) >= 128 then nonAscii = nonAscii + 1 end
	end
	assertCheck(nonAscii == 0, "UI_Console.lua stays strictly pure ASCII (BAD_GLYPHS=0), got " .. tostring(nonAscii))

	local anUiSrc = readSource("Analytics/UI.lua")
	assertCheck(anUiSrc:find('dateFn("!%H")', 1, true) == nil, "Analytics/UI.lua no longer feeds UTC !%H to 24h heat strip")
	assertCheck(anUiSrc:find('dateFn("%H")', 1, true) ~= nil, "Analytics/UI.lua uses local %H for 24h heat strip")
end

---------------------------------------------------------------------------------------------------
-- 2. Analytics Overview: P0 #3 Top 5 Chrome, Default Profit Sort, 4 KPIs, Pooled Popups, Empty States
---------------------------------------------------------------------------------------------------
do
	local an = assert(ns.Analytics, "ns.Analytics must exist")
	local AUI = assert(an.UI, "ns.Analytics.UI must exist")
	if AUI.Register then AUI.Register() end

	local oldCompute = an.Model.Compute
	local oldQuery = an.Model.QueryLedger
	local oldHint = an.Model.GetSaleHint

	-- Seed mock overview data with zero-profit and positive-profit items in alphabetical order
	an.Model.Compute = function(viewKey)
		if viewKey == "overview" then
			return {
				kpis = {
					profit = 125000, sales = 310000, purchases = 185000,
					depLost = 4500, lootValue = 12000, wealthChange = 98000, unexplained = -500,
					avgDailyProfit = 4166, avgDailySales = 10333, avgDailyPurchases = 6166,
					avgDailySalesQty = 9.6, prevProfit = 100000, profitDeltaPct = 25,
					high52w = 500000, low52w = 120000,
				},
				top = {
					{ itemID = 13463, name = "Dreamfoil", sold = 0, profit = 0 },
					{ itemID = 13512, name = "Flask of Supreme Power", sold = 4, profit = 88000 },
					{ itemID = 13468, name = "Black Lotus", sold = 2, profit = 37000 },
				},
				profitByDay = { { day = "2026-11-20", value = 125000 } },
				wealth = { { day = "2026-11-20", total = 400000, gold = 250000, items = 100000, listed = 50000 } },
				activityFeed = {},
			}
		end
		return { rows = {}, pushes = {}, recipes = {}, byChar = {}, categories = {}, perRepByTier = {}, trend = {} }
	end
	an.Model.QueryLedger = function() return { rows = {}, totalMatched = 0, totals = {} } end
	an.Model.GetSaleHint = function() return nil end

	-- Reset sortState to verify fresh default sort for Top 5
	app.sortState.an_overview = nil
	if Theme.SetSkin then Theme.SetSkin("goblin") end
	app.panel:Show()
	app.setTab("an_overview")
	AUI.Refresh("an_overview", app.ui.analyticsView)

	local ov = assert(AUI.views.an_overview, "an_overview view built")

	-- P0 #3: Default Top 5 sort is descending profit, filtering out 0c noise
	assertCheck(app.sortState.an_overview.col == "profit" and app.sortState.an_overview.asc == false,
		"Top 5 Running Items defaults to descending profit sort")
	local topRows = ov.table.scrollBox._dp:GetCollection()
	assertCheck(#topRows == 2 and topRows[1].itemID == 13512 and topRows[2].itemID == 13468,
		"Top 5 filters out zero-profit Dreamfoil and ranks highest profit first")

	-- P0 #3: Transparent chrome inside card skips ornate wellBgFrame/skinFrame & raises headerBar level
	assertCheck(ov.table._transparentChrome == true, "Top 5 table marks _transparentChrome=true")
	if ov.table.wellBgFrame then
		assertCheck(not ov.table.wellBgFrame:IsShown(), "Top 5 transparentInset hides wellBgFrame inside card")
		assertCheck((ov.table.headerBar:GetFrameLevel() or 0) > (ov.table.wellBgFrame:GetFrameLevel() or -1),
			"headerBar frame level strictly exceeds wellBgFrame")
	end
	if ov.table.skinFrame then
		assertCheck(not ov.table.skinFrame:IsShown(), "Top 5 transparentInset hides ornate skinFrame inside card")
	end

	-- P0 #3: tbl:SetShown(false) hides all chrome layers together when Session Activity is toggled
	assertCheck(type(ov.table.SetShown) == "function", "Analytics tables expose unified tbl:SetShown(on)")
	MerchantMasterDB.anShowActivity = true
	AUI.Refresh("an_overview", app.ui.analyticsView)
	assertCheck(not ov.table.headerBar:IsShown() and not ov.table.inset:IsShown(),
		"Session Activity hides Top 5 headerBar and inset")
	assertCheck((not ov.table.wellBgFrame or not ov.table.wellBgFrame:IsShown())
		and (not ov.table.skinFrame or not ov.table.skinFrame:IsShown()),
		"Session Activity leaves zero orphaned wellBgFrame or skinFrame")
	assertCheck(ov.secHdr:GetText() == "Session Activity", "Session Activity updates section heading")
	assertCheck(ov.feed:GetText():find("Sale Hints:", 1, true) == nil
		and ov.feed:GetText():find("Recent Auctioning Activity:", 1, true) == nil
		and ov.feed:GetText():find("No session activity recorded", 1, true) ~= nil,
		"Empty Session Activity suppresses bare headings and shows clean empty notice")
	MerchantMasterDB.anShowActivity = false
	AUI.Refresh("an_overview", app.ui.analyticsView)
	assertCheck(ov.secHdr:GetText() == "Top 5 Running Items" and ov.table.headerBar:IsShown(),
		"Returning from Session Activity restores Top 5 heading and table cleanly")

	-- P0 #9: Consolidated 4 KPI cards (15-20pt) + AVG SALES/D + Wealth Series inline legend
	assertCheck(#ov.kpis == 4, "Profit & Wealth overview consolidates KPI row to 4 cards (got " .. tostring(#ov.kpis) .. ")")
	assertCheck(ov.kpis[1]._valueSize >= 15 and ov.kpis[1]._valueSize <= 20
		and ov.kpis[4]._valueSize >= 15 and ov.kpis[4]._valueSize <= 20,
		"Overview KPI cards use 15-20pt value typography")
	assertCheck((ov.kpis[4].tip or ""):find("Deposits Lost:", 1, true) ~= nil
		and (ov.kpis[4].tip or ""):find("Loot Value:", 1, true) ~= nil
		and (ov.kpis[4].tip or ""):find("Unexplained Gold:", 1, true) ~= nil,
		"Secondary metrics (Deposits Lost, Loot Value, Unexplained Gold) preserved in Wealth Change tooltip")
	assertCheck(ov.tsmSummary._stats.avgDailySalesQty.label:GetText() == "AVG SALES/D"
		and ov.tsmSummary._stats.avgDailySalesQty.value:GetText() == "9.6/d",
		"Overview summary uses concise 'AVG SALES/D' label with '/d' unit")
	assertCheck(ov.seriesButton:GetParent() == ov.wealth and ov.wealthLegendItems and #ov.wealthLegendItems == 4,
		"Series picker and 4-series inline legend live in Total Wealth header")

	-- P0 #9: Active filter summary in resetBar + pooled pickers (zero frame leaks on repeated open)
	assertCheck(AUI.filterSummaryFs and (AUI.filterSummaryFs:GetText() or ""):find("Char: All", 1, true) ~= nil,
		"resetBar displays active filter summary on the left")

	app.setTab("an_items")
	AUI.Refresh("an_items", app.ui.analyticsView)
	-- Warm up each picker once, then assert repeated opens allocate 0 frames
	AUI.ShowColumnPicker(); AUI.ShowGroupPicker(); AUI.ShowRarityPicker()
	AUI.ShowSourcePicker(); AUI.ShowWealthSeriesMenu(); AUI.ShowCharPicker()
	if Theme.CloseDropDown then Theme.CloseDropDown() end
	if AUI._charPickerMenu then AUI._charPickerMenu:Hide() end
	local origCF = _G.CreateFrame
	local leakedFrames = 0
	_G.CreateFrame = function(...)
		leakedFrames = leakedFrames + 1
		return origCF(...)
	end
	for _ = 1, 5 do
		AUI.ShowColumnPicker()
		AUI.ShowGroupPicker()
		AUI.ShowRarityPicker()
		AUI.ShowSourcePicker()
		AUI.ShowWealthSeriesMenu()
		AUI.ShowCharPicker()
	end
	_G.CreateFrame = origCF
	assertCheck(leakedFrames == 0, "All 6 Analytics popups are pooled (0 CreateFrame leaks across 30 opens, got " .. tostring(leakedFrames) .. ")")
	if Theme.CloseDropDown then Theme.CloseDropDown() end
	if AUI._charPickerMenu then AUI._charPickerMenu:Hide() end

	-- P1: Ledger Settings button repoints to Console
	app.setTab("an_ledger")
	AUI.Refresh("an_ledger", app.ui.analyticsView)
	local led = AUI.views.an_ledger
	assertCheck(led.table.emptyState and led.table.emptyState:IsShown(),
		"an_ledger shows shared empty state when 0 entries match")
	led.settings:GetScript("OnClick")(led.settings)
	assertCheck(app.activeTab == "console_data" and Console.IsShown(),
		"Ledger Settings button repoints to Console (console_data)")

	-- Shared empty states across remaining Analytics tabs
	for _, spec in ipairs({
		{ tab = "an_items",     getTbl = function(v) return v.table end },
		{ tab = "an_portfolio", getTbl = function(v) return v.breakdownTable end },
		{ tab = "an_invest",    getTbl = function(v) return v.recipes end },
		{ tab = "an_writs",     getTbl = function(v) return v.table end },
	}) do
		app.setTab(spec.tab)
		AUI.Refresh(spec.tab, app.ui.analyticsView)
		local tbl = spec.getTbl(AUI.views[spec.tab])
		assertCheck(tbl and tbl.emptyState and tbl.emptyState:IsShown(),
			spec.tab .. " displays shared empty state overlay when 0 rows match")
	end

	-- Theme registration & skin change repaint
	assertCheck(AUI._themeHooked == true and AUI._widgetRegistered == true,
		"Analytics/UI hooks OnModeChanged/OnSkinChanged and registers widget with Theme.RegisterWidget")
	if Theme.SetSkin then Theme.SetSkin("human"); Theme.SetSkin("standard") end

	an.Model.Compute = oldCompute
	an.Model.QueryLedger = oldQuery
	an.Model.GetSaleHint = oldHint
end

---------------------------------------------------------------------------------------------------
-- 3. Deep Analysis: Compact econBarCard, Visible Scrollbar Thumb, 18px Ledger Bars, Separate Velocity & 24h Strip
---------------------------------------------------------------------------------------------------
do
	local oldGetDetail = ns.Analytics.Model.GetItemDetail
	local oldGetStrip = ns.Pricing.GetItemHeatStrip24h
	ns.Analytics.Model.GetItemDetail = function()
		return {
			windows = {
				d7  = { sold = 5, bought = 2, avgSell = 50000, profit = 25000 },
				d30 = { sold = 15, bought = 5, avgSell = 50000, profit = 50000 },
				all = { sold = 30, bought = 10, avgSell = 50000, profit = 100000 },
			},
			saleRate = 0.75,
			inventory = { bags = 2, bank = 3, mail = 0, ah = 1, total = 6 },
		}
	end
	local hourly = {}
	for hr = 0, 23 do hourly[hr] = { avgPrice = 10000 + hr * 250 } end
	ns.Pricing.GetItemHeatStrip24h = function()
		return { hourly = hourly, avgPrice = 13000, medianPrice = 13000, updatedAt = _G.time() }
	end

	app.openDeepAnalysis({ kind = "item", itemID = 13512, name = "Flask of Supreme Power" })
	DA.Layout(1320, 730)

	assertCheck(DA.scrollBar and DA.scrollBar.GetThumbTexture and DA.scrollBar:GetThumbTexture() ~= nil,
		"Deep Analysis scrollbar always initializes a visible thumb texture")
	assertCheck(DA.leftCard.econBarCard:GetHeight() == 42,
		"Deep Analysis econBarCard compacted to 42px above breakdown (got " .. tostring(DA.leftCard.econBarCard:GetHeight()) .. ")")

	-- Personal Ledger bar height scales across full 18px track (max horizon ratio=1.0 -> 18px, not 8px)
	local hColMax = DA.ledgerCard.horizonCols[3]
	assertCheck(hColMax and hColMax.barTrack:GetHeight() == 18 and hColMax.barFill:GetHeight() == 18,
		"Personal Ledger max horizon bar scales to full 18px track (got " .. tostring(hColMax and hColMax.barFill:GetHeight()) .. ")")

	-- Velocity spectrum stays dedicated and visible alongside 24h price strip in snapshot mode
	assertCheck(DA.compCard.velocityGauge and DA.compCard.velocityGauge:IsShown(),
		"Snapshot mode keeps dedicated velocity spectrum visible instead of replacing it")
	assertCheck(DA.compCard.heatStripFrame._mode == "snapshot"
		and DA.compCard.heatStripFrame.strip24h.frame:IsShown()
		and DA.compCard.heatStripFrame.stripTicks and DA.compCard.heatStripFrame.stripTicks[1]:IsShown(),
		"Snapshot mode renders separate 24h price strip with 00..23 micro-ticks")
	assertCheck(DA.compCard.velocityGauge.markerHalo ~= nil and DA.compCard.heatStripFrame.spectrumMarkerHalo ~= nil,
		"Velocity spectrum markers include dark halo for contrast")
	assertCheck(plain(DA.compCard.bodyFs:GetText()):find("Unscanned (unscanned)", 1, true) == nil,
		"Competition Seller Stats avoids duplicate 'Unscanned (unscanned)' text")

	ns.Analytics.Model.GetItemDetail = oldGetDetail
	ns.Pricing.GetItemHeatStrip24h = oldGetStrip
end

---------------------------------------------------------------------------------------------------
-- 4. Console: 6-Tab Consolidation + System Sub-Pills, Dynamic Settings Widths, Flipped Labels, Sync CTA & Micro-Feedback
---------------------------------------------------------------------------------------------------
do
	app.togglePanel("console_overview")
	local bar = Console._state.subTabBar
	local sysBar = Console._state.systemSubBar
	assertCheck(bar and #(bar._defs or {}) == 8 and (bar.rightStart or 9999) < 740,
		"Console consolidates top bar to 8 tabs fitting < 740px (got count="
			.. tostring(bar and bar._defs and #bar._defs) .. ", rightStart=" .. tostring(bar and bar.rightStart) .. ")")
	assertCheck(sysBar and sysBar:IsShown() and #(sysBar._defs or {}) == 4,
		"System & Data shows 4 inner sub-pills when on console_overview")

	app.setTab("console_settings")
	assertCheck(not sysBar:IsShown(), "System sub-pills hide cleanly on Settings tab")

	-- Dynamic econBtn / sourceBtn sizing at narrow 840px width
	local sv = Console._state.settingsView
	local sc = Console._state.settingsControls
	sv.frame:SetWidth(840)
	sv.layout()
	local leftW = sv.leftCard:GetWidth()
	local combinedBtns = sc.econBtn:GetWidth() + sc.sourceBtn:GetWidth() + 36
	assertCheck(combinedBtns <= leftW + 1,
		"Settings econBtn + sourceBtn dynamically fit inside leftCard (combined=" .. tostring(combinedBtns) .. ", leftW=" .. tostring(leftW) .. ")")

	-- Flipped double-negative Auto-Open AH toggle works with inverted hideWithAH semantics
	local origHideAH = MerchantMasterDB.hideWithAH
	MerchantMasterDB.hideWithAH = false
	sv.sync()
	assertCheck(sc.autoOpenAhCheck and sc.autoOpenAhCheck:GetChecked() == true
		and sc.autoOpenAhCheck.label:GetText() == "Open automatically with the Auction House",
		"Auto-Open AH switch uses positive phrasing and checks when hideWithAH=false")
	sc.autoOpenAhCheck:SetChecked(false)
	sc.autoOpenAhCheck:GetScript("OnClick")(sc.autoOpenAhCheck)
	assertCheck(MerchantMasterDB.hideWithAH == true and MerchantMasterDB.autoOpenAtAH == false,
		"Unchecking 'Open automatically with the Auction House' sets hideWithAH=true")
	MerchantMasterDB.hideWithAH = origHideAH

	-- Tactile 1px press micro-feedback on Console buttons (zero OnUpdate)
	local testBtn = sc.mailShortcutBtn
	assertCheck(testBtn._consoleMicroFeedback == true or testBtn._mmPressFeedbackAttached == true,
		"Console buttons wire tactile micro-feedback")
	local onDown = testBtn:GetScript("OnMouseDown")
	local onUp = testBtn:GetScript("OnMouseUp")
	if onDown and onUp and testBtn.fs then
		local function getPtY(region)
			local _, rel, rp, _, y = region:GetPoint(1)
			if type(rel) == "number" then return tonumber(rp) or 0 end
			return tonumber(y) or 0
		end
		local yBtnBefore = getPtY(testBtn)
		local yFsBefore = getPtY(testBtn.fs)
		onDown(testBtn, "LeftButton")
		local yBtnDown = getPtY(testBtn)
		local yFsDown = getPtY(testBtn.fs)
		onUp(testBtn, "LeftButton")
		local yBtnUp = getPtY(testBtn)
		local yFsUp = getPtY(testBtn.fs)
		local shifted1px = (yFsDown == yFsBefore - 1 and yFsUp == yFsBefore)
			or (yBtnDown == yBtnBefore - 1 and yBtnUp == yBtnBefore)
		assertCheck(shifted1px, "Tactile press shifts button/label down by 1px and releases cleanly")
	end

	-- Tooltip Setup 2-row wrapped topBar (68px)
	app.setTab("console_tooltips")
	assertCheck(Console._state.tooltipsView.topBar:GetHeight() == 68,
		"Tooltip Setup topBar wraps cleanly onto 2 rows (68px)")

	-- Perf & Debug checkboxes wrapped onto 2 rows (-38 and -64)
	app.setTab("console_perf")
	local pv = Console._state.perfView
	local _, _, _, _, ySet = pv.chkSet:GetPoint(1)
	local _, _, _, _, yLogs = pv.chkLogs:GetPoint(1)
	assertCheck(ySet == -38 and yLogs == -64, "Perf & Debug checkboxes wrap onto 2 clean rows (-38 and -64)")

	-- MerchantMasterSync: In-Sync 1-click "Use as Active Price Source" CTA + 3 health summary cards + unified cadence
	local savedExt = app.snapshotExtension
	local savedBg = MerchantMasterDB.backgroundPriceMode
	MerchantMasterDB.backgroundPriceMode = "none"
	app.snapshotExtension = { apiVersion = 1, version = "1.1.0" }
	app.setTab("console_setup2")
	local su2 = Console._state.setupV2View
	assertCheck(su2.installBtn.fs:GetText() == "Use as Active Price Source",
		"When In-Sync and inactive, primary CTA swaps to 'Use as Active Price Source'")
	assertCheck(su2.healthRow and su2.healthRow:IsShown() and #su2.healthCards == 3,
		"In-Sync displays 3 Sync Health summary cards filling the lower canvas")
	assertCheck(su2.updateAppBtn and su2.updateAppBtn:IsShown(),
		"In-Sync keeps quiet 'Reinstall / Update App' secondary action")
	su2.installBtn:Click("LeftButton")
	assertCheck(MerchantMasterDB.backgroundPriceMode == "local" and su2.installBtn.fs:GetText() == "Active Price Source",
		"Clicking 'Use as Active Price Source' activates MerchantMasterSync in 1 click")
	su2.advToggleBtn:Click("LeftButton")
	assertCheck(not su2.healthRow:IsShown() and su2.advPanel:IsShown(),
		"Expanding Terminal / Advanced hides health cards cleanly")
	su2.advToggleBtn:Click("LeftButton")
	app.snapshotExtension = savedExt
	MerchantMasterDB.backgroundPriceMode = savedBg
	app.panel:Hide()
end

---------------------------------------------------------------------------------------------------
-- 5. Tooltips: New-Install Compact Defaults + Shift Details Hint + Empty Header Guard + Async LiftTooltip
---------------------------------------------------------------------------------------------------
do
	local Tooltips = assert(ns.Analytics and ns.Analytics.Tooltips, "Analytics.Tooltips must exist")
	local TP = assert(ns.TooltipPrefs, "TooltipPrefs must exist")
	local oldDB = _G.MerchantMasterDB
	local oldModel = ns.Analytics.Model
	local oldInv = ns.Analytics.Inventory
	local oldShift = _G.IsShiftKeyDown
	local oldTimer = _G.C_Timer
	local oldLift = Theme.LiftTooltip
	local oldAnimate = Theme.Animate

	-- 5a. Fresh install defaults to compact preset + Shift for details hint
	_G.MerchantMasterDB = {}
	_G.IsShiftKeyDown = function() return false end
	assertCheck(TP.Get("ttInvByChar") == false and TP.Get("tooltipDEBreakdown") == false
		and TP.Get("ttAccBasis") == false and TP.Get("ttShiftDetails") == true
		and _G.MerchantMasterDB.ttDefaultsVersion == 2,
		"New installs default to compact preset with ttShiftDetails enabled")

	local captured = {}
	local alphaSeen = nil
	local tip = {
		GetItem = function() return nil, nil end,
		GetTooltipData = function() return {} end,
		AddDoubleLine = function(_, l, r) captured[#captured + 1] = { l, r } end,
		AddLine = function(_, l) captured[#captured + 1] = { l, nil } end,
		ClearLines = function() captured = {} end,
		NumLines = function() return #captured end,
		Show = function() end,
		SetAlpha = function(_, a) alphaSeen = a end,
		HookScript = function(self, ev, fn) self._hooks = self._hooks or {}; self._hooks[ev] = fn end,
	}
	local function resetTip()
		tip:ClearLines()
		if tip._hooks and tip._hooks.OnTooltipCleared then tip._hooks.OnTooltipCleared(tip) end
	end

	-- 5b. Untraded item with zero inventory emits ZERO lines (fixes empty "MerchantMaster Accounting" header)
	_G.C_Timer = { After = function(_, fn) fn() end }
	ns.Analytics.Model = {
		GetPriceSource = function() return nil end,
		GetItemStats = function() return nil end,
		GetSaleHint = function() return nil end,
	}
	ns.Analytics.Inventory = {
		GetItemBreakdown = function() return { total = 0, byChar = {} } end,
	}
	Tooltips.Invalidate()
	resetTip()
	Tooltips.OnTooltipItem(tip, 77701, 1)
	assertCheck(#captured == 0,
		"Untraded item with 0 inventory emits 0 lines and zero empty Accounting header (got " .. tostring(#captured) .. ")")

	-- 5c. Untraded item WITH inventory emits "MerchantMaster Inventory" (NOT "MerchantMaster Accounting")
	ns.Analytics.Inventory = {
		GetItemBreakdown = function()
			return { total = 5, byChar = { { shortName = "Bankalt", bags = 5, bank = 0, mail = 0, inTransit = 0, ah = 0 } } }
		end,
	}
	Tooltips.Invalidate()
	resetTip()
	Tooltips.OnTooltipItem(tip, 77702, 1)
	assertCheck(#captured >= 2 and captured[1][1] == "MerchantMaster Inventory"
		and captured[2][1]:find("Total Inventory", 1, true) ~= nil,
		"Untraded item with inventory emits 'MerchantMaster Inventory' instead of empty Accounting header")
	local sawHint = false
	for _, row in ipairs(captured) do
		if row[1]:find("Hold Shift for details", 1, true) then sawHint = true end
	end
	assertCheck(sawHint, "Compact mode shows 'Hold Shift for details' hint when per-char details are hidden")

	-- Holding Shift expands hidden per-char details cleanly
	_G.IsShiftKeyDown = function() return true end
	resetTip()
	Tooltips.OnTooltipItem(tip, 77702, 1)
	local sawAlt = false
	for _, row in ipairs(captured) do
		if row[1]:find("Bankalt", 1, true) then sawAlt = true end
	end
	assertCheck(sawAlt, "Holding Shift in compact mode expands hidden per-character inventory breakdown")

	-- 5d. Async build forwards explicitItemID (when GetItem() is nil) and invokes Theme.LiftTooltip + alpha ease
	_G.IsShiftKeyDown = function() return false end
	local pendingJobs = {}
	_G.C_Timer = { After = function(_, fn) pendingJobs[#pendingJobs + 1] = fn end }
	local liftCalls, animateCalls = 0, 0
	Theme.LiftTooltip = function(t) if t == tip then liftCalls = liftCalls + 1 end end
	Theme.Animate = function(obj, _, getter, setter)
		animateCalls = animateCalls + 1
		local a, b
		if type(getter) == "function" then a, b = getter() end
		assertCheck(a == 0.88 and b == 1.0, "Async tooltip alpha ease passes (0.88, 1.0) start/end range to Theme.Animate")
		if setter then setter(b or 1.0) end
	end
	Tooltips.Invalidate()
	resetTip()
	Tooltips.OnTooltipItem(tip, 77703, 1)
	assertCheck(#captured == 0 and #pendingJobs >= 1, "Async tooltip queues deferred build")
	while #pendingJobs > 0 do
		local fn = table.remove(pendingJobs, 1)
		fn()
	end
	assertCheck(#captured >= 2, "Async build forwards explicitItemID even when tooltip:GetItem() is nil")
	assertCheck(liftCalls >= 1, "Async build invokes Theme.LiftTooltip(tooltip)")
	assertCheck(animateCalls >= 1 and alphaSeen == 1.0, "Async build triggers smooth Theme.Animate alpha reveal when available")

	_G.MerchantMasterDB = oldDB
	ns.Analytics.Model = oldModel
	ns.Analytics.Inventory = oldInv
	_G.IsShiftKeyDown = oldShift
	_G.C_Timer = oldTimer
	Theme.LiftTooltip = oldLift
	Theme.Animate = oldAnimate
	Tooltips.Invalidate()
end

print(string.format("UI_ANALYTICS_CONSOLE_POLISH: PASS (%d assertions)", assertions))
