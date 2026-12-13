-- Console Diagnostics, Telemetry, Setup & Settings Verification Suite (Pure Lua 5.1)
local testsDir = (debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./"
local ns, createdFrames, hostEnv = dofile(testsDir .. "host_fixture.lua")
local check = hostEnv.check
local app = ns.app
local CE = ns.ConsoleEngine
local UI = ns.UIConsole
local Theme = ns.Theme
local assertions = 0

local function assertCheck(cond, msg)
	assertions = assertions + 1
	check(cond, msg)
end

assertCheck(type(CE) == "table", "ns.ConsoleEngine loaded")
assertCheck(type(UI) == "table", "ns.UIConsole loaded")
assertCheck(app.consoleProvider ~= nil and app.ui.consoleView ~= nil, "Console provider registered and mounted")
assertCheck(not UI.IsShown(), "Console UI stays hidden/lazy-built until opened")
assertCheck(not UI._state.built, "Console UI does not build child frames at startup")

-- Trigger ADDON_LOADED / PLAYER_LOGIN via host_fixture eventFrame if not yet initialized
if not app.charKey and hostEnv.eventFrame and hostEnv.eventFrame._scripts.OnEvent then
	hostEnv.eventFrame._scripts.OnEvent(hostEnv.eventFrame, "ADDON_LOADED", "MerchantMaster")
	hostEnv.eventFrame._scripts.OnEvent(hostEnv.eventFrame, "PLAYER_LOGIN")
end

---------------------------------------------------------------------------------------------------
-- 1. Standalone Defaults: 13 SavedTables, Hidden Snapshot/SQLite Surfaces, redactNames=true
---------------------------------------------------------------------------------------------------
do
	assertCheck(UI._state.bundleOpts and UI._state.bundleOpts.redactNames == true,
		"Console Debug Bundle defaults to redactNames == true")
	assertCheck(CE.HasSnapshotExtension() == false and CE.HasMapPinsExtension() == false,
		"Standalone starts with no snapshot or map-pins extensions registered")

	local stStandalone = CE.CollectStorageSnapshot()
	assertCheck(type(stStandalone) == "table" and type(stStandalone.ram) == "table",
		"CollectStorageSnapshot returns RAM metrics standalone")
	assertCheck(stStandalone.ram.merchantMasterKB > 2000 and stStandalone.ram.snapshotsKB == 0,
		"Standalone RAM reports MerchantMaster memory and 0 snapshots memory")
	assertCheck(type(stStandalone.savedTables) == "table" and #stStandalone.savedTables == 13,
		"Standalone CollectStorageSnapshot exposes 13 SavedVariables tables, got " .. tostring(stStandalone.savedTables and #stStandalone.savedTables))
	assertCheck(type(stStandalone.sqliteTables) == "table" and #stStandalone.sqliteTables == 0,
		"Standalone CollectStorageSnapshot hides SQLite tables (0 rows)")
	assertCheck(stStandalone.staticCatalog.items > 100 and stStandalone.staticCatalog.recipes > 1000,
		"Static catalog item/recipe counts populated")

	-- Registering MapPins companion adds the 14th SavedVariables table (mapPins)
	local prevMapPins = app.mapPinsProvider
	MerchantMasterAPI.RegisterMapPins({
		apiVersion = 1,
		version = "1.0.0-test",
		Init = function() end,
		OnEvent = function() end,
		InvalidateOwnership = function() end,
		GetPinCount = function() return 42 end,
	})
	local stWithPins = CE.CollectStorageSnapshot()
	assertCheck(#stWithPins.savedTables == 14,
		"CollectStorageSnapshot exposes 14 SavedVariables tables when MapPins companion is registered, got " .. tostring(#stWithPins.savedTables))
	app.mapPinsProvider = prevMapPins

	-- Standalone Console UI keeps Snapshot Settings visible with standalone guide,
	-- while still hiding Snapshot Storage KPI and SQLite rows
	app.togglePanel("console_overview")
	assertCheck(app.activeTab == "console_overview" and UI.IsShown() and UI._state.built,
		"Opening Console builds UI lazily and activates console_overview")
	assertCheck(UI._state.subTabBar ~= nil and UI._state.systemSubBar ~= nil and UI._state.overviewView ~= nil,
		"Lazy build creates subTabBar, systemSubBar, and overviewView on opening console_overview")
	assertCheck(UI._state.databaseView == nil and UI._state.perfView == nil and UI._state.setupV2View == nil
		and UI._state.settingsView == nil and UI._state.mailView == nil and UI._state.tooltipsView == nil
		and UI._state.uiView == nil and UI._state.soundsView == nil and UI._state.dataView == nil,
		"Opening console_overview builds ONLY overview + subTabBar, leaving the other 9 views unbuilt")
	UI.ApplyTheme()
	UI.Layout()
	UI.Refresh("show")
	UI.SyncSettings()
	assertCheck(UI._state.databaseView == nil and UI._state.soundsView == nil and UI._state.perfView == nil,
		"ApplyTheme/Layout/Refresh/SyncSettings work safely with partial built views without eager building")
	local setupTabBtn = UI._state.subTabBar and UI._state.subTabBar.buttons.console_setup
	assertCheck(setupTabBtn == nil and UI._state.setupView == nil,
		"Standalone Console completely removes legacy Snapshot Builder sub-tab and view")
	local setup2TabBtn = UI._state.subTabBar and UI._state.subTabBar.buttons.console_setup2
	assertCheck(setup2TabBtn and setup2TabBtn:IsShown() and setup2TabBtn.fs and setup2TabBtn.fs:GetText() == "MerchantMasterSync",
		"Standalone Console exposes primary MerchantMasterSync sub-tab button")
	-- Console -> Settings no longer exposes legacyBuilderCheck
	app.setTab("console_settings")
	assertCheck(UI._state.settingsView ~= nil and UI._state.soundsView == nil,
		"Opening console_settings builds settingsView on demand without building soundsView")
	assertCheck(UI._state.settingsControls and UI._state.settingsControls.legacyBuilderCheck == nil,
		"Console -> Settings removes legacyBuilderCheck")
	app.setTab("console_overview")
	local ovStandalone = UI._state.overviewView
	assertCheck(ovStandalone and ovStandalone.kpis and ovStandalone.kpis[2] and not ovStandalone.kpis[2].frame:IsShown(),
		"Standalone Console Overview hides Snapshot Storage (Disk) KPI card")
	assertCheck(UI._state.databaseView == nil, "databaseView stays nil until console_database is opened")
	app.setTab("console_database")
	assertCheck(UI._state.databaseView ~= nil and UI._state.soundsView == nil,
		"Opening console_database builds databaseView on demand without building soundsView")
	assertCheck(#UI._state.dbItems == 13,
		"Standalone Database inspector lists strictly 13 SavedVariables tables (0 SQLite), got " .. tostring(#UI._state.dbItems))
	local dbViewStandalone = UI._state.databaseView
	assertCheck(dbViewStandalone and dbViewStandalone.snapStorageCard and dbViewStandalone.svStorageCard,
		"Console -> Database exposes dedicated snapStorageCard and svStorageCard")
	assertCheck((dbViewStandalone.snapHeadline:GetText() or ""):find("Not Installed", 1, true) ~= nil,
		"Standalone Database snapStorageCard shows External Disk DB: Not Installed (0 B)")
	assertCheck((dbViewStandalone.sumBody:GetText() or ""):find("External SQLite Disk DB: 0 B", 1, true) ~= nil,
		"Standalone Database svStorageCard notes 0 B external SQLite disk DB")

	-- Legacy console_setup route redirects cleanly to Snapshot Sync (console_setup2)
	app.setTab("console_setup")
	assertCheck(UI.GetActiveSubTab() == "console_setup2" and app.activeTab == "console_setup2",
		"Legacy console_setup route redirects cleanly to console_setup2")
	local su2Standalone = UI._state.setupV2View
	assertCheck(su2Standalone and su2Standalone.statusCard and su2Standalone.statusCard:IsShown()
		and su2Standalone.orbWrap and su2Standalone.orbWrap:IsShown()
		and su2Standalone.installBtn and su2Standalone.installBtn:IsShown()
		and su2Standalone.installBtn.fs and su2Standalone.installBtn.fs:GetText() == "Install"
		and su2Standalone.advPanel and not su2Standalone.advPanel:IsShown(),
		"Standalone console_setup2 shows Apple hero Install card with collapsed Terminal/Advanced drawer")
	assertCheck((su2Standalone.stTitle:GetText() or ""):find("MerchantMasterSync", 1, true) ~= nil,
		"Standalone MerchantMasterSync title shows MerchantMasterSync before install")
	su2Standalone.installBtn:Click("LeftButton")
	assertCheck(su2Standalone.downloadRow and su2Standalone.downloadRow:IsShown()
		and (su2Standalone.downloadUrlBox:GetText() or ""):find("MerchantMaster-Snapshots/releases/latest", 1, true) ~= nil,
		"Clicking Install reveals desktop app release download URL")
	su2Standalone.advToggleBtn:Click("LeftButton")
	assertCheck(su2Standalone.advPanel:IsShown() and su2Standalone.winCard:IsShown() and su2Standalone.unixCard:IsShown(),
		"Expanding Terminal / Advanced reveals split Left Windows and Right Linux/macOS sync cards")
	assertCheck((su2Standalone.winInstallBox:GetText() or ""):find("py -m pip install", 1, true) ~= nil
		and (su2Standalone.winAltBox:GetText() or ""):find("python -m pip install", 1, true) ~= nil
		and (su2Standalone.linuxInstallBox:GetText() or ""):find("install_linux.py --sync-mode github", 1, true) ~= nil
		and (su2Standalone.macInstallBox:GetText() or ""):find("python3 -m pip install", 1, true) ~= nil,
		"Expanded Terminal / Advanced drawer populates Windows, Linux/Steam Deck, and macOS commands")
	su2Standalone.advToggleBtn:Click("LeftButton")
	assertCheck(not su2Standalone.advPanel:IsShown(),
		"Clicking Terminal / Advanced again collapses the drawer cleanly")

	-- Disabled addon state (present in AddOns folder, unchecked for current character) shows clear Esc -> AddOns guidance
	hostEnv.setMockAddon("MerchantMaster_Snapshots", { enabled = false, loaded = false, memKB = 0, version = "1.1.0" })
	assertCheck(CE.GetAddonState("MerchantMaster_Snapshots") == "disabled",
		"GetAddonState reports 'disabled' when MerchantMaster_Snapshots exists but is unloaded")
	UI.Refresh("test_disabled")
	assertCheck((su2Standalone.stTitle:GetText() or ""):find("Enable Pack in WoW", 1, true) ~= nil
		and (su2Standalone.stBody:GetText() or ""):find("Esc -> AddOns", 1, true) ~= nil,
		"Disabled companion shows Enable Pack in WoW and Esc -> AddOns instructions in Snapshot Sync")
	app.setTab("console_database")
	assertCheck((dbViewStandalone.snapHeadline:GetText() or ""):find("Data Pack Unchecked in Esc -> AddOns", 1, true) ~= nil,
		"Disabled companion shows Data Pack Unchecked in Esc -> AddOns in Database -> AH Snapshot Storage card")

	-- Enabled-on-disk but unloaded companion (e.g. restored after deleting folder while WoW was running) shows Restart WoW guidance
	hostEnv.setMockAddon("MerchantMaster_Snapshots", { enabled = true, loaded = false, memKB = 0, version = "1.1.0" })
	assertCheck(CE.GetAddonState("MerchantMaster_Snapshots") == "unloaded",
		"GetAddonState reports 'unloaded' when MerchantMaster_Snapshots is enabled on disk but needs full WoW restart")
	UI.Refresh("test_unloaded")
	assertCheck((dbViewStandalone.snapHeadline:GetText() or ""):find("Restart WoW to Load Data Pack", 1, true) ~= nil,
		"Unloaded enabled companion shows Restart WoW to Load Data Pack in Database tab")
	app.setTab("console_setup2")
	assertCheck((su2Standalone.stTitle:GetText() or ""):find("Restart WoW to Load", 1, true) ~= nil
		and (su2Standalone.stBody:GetText() or ""):find("full game restart", 1, true) ~= nil,
		"Unloaded enabled companion shows Restart WoW to Load instead of falsely claiming Esc -> AddOns unchecked")
	hostEnv.setMockAddon("MerchantMaster_Snapshots", nil)

	-- CORE-075: Retired V1 setup builders & unused V2 fields are removed; active V2 commands remain intact
	assertCheck(CE.GetServerPresets == nil and CE.BuildSetupCommands == nil,
		"CORE-075: retired V1 GetServerPresets / BuildSetupCommands removed")
	assertCheck(type(CE.INSTALL_COMMANDS_V2) == "table"
		and CE.INSTALL_COMMANDS_V2.windowsGui == nil
		and CE.INSTALL_COMMANDS_V2.dataRepoUrl == nil
		and type(CE.INSTALL_COMMANDS_V2.windows) == "string"
		and type(CE.INSTALL_COMMANDS_V2.macosRebuild) == "string"
		and type(CE.INSTALL_COMMANDS_V2.macosUninstall) == "string",
		"CORE-075: INSTALL_COMMANDS_V2 drops unused windowsGui/dataRepoUrl while keeping active V2 commands")

	-- Standalone /mm snapshots, /mm setup, /mm builder, /mm setup1, /mm snapshots2, and /mm github all open console_setup2
	app.setTab("dashboard")
	SlashCmdList.MERCHANTMASTER("snapshots")
	assertCheck(app.activeTab == "console_setup2" and UI.GetActiveSubTab() == "console_setup2",
		"/mm snapshots opens console_setup2 standalone")
	app.setTab("dashboard")
	SlashCmdList.MERCHANTMASTER("setup")
	assertCheck(app.activeTab == "console_setup2" and UI.GetActiveSubTab() == "console_setup2",
		"/mm setup opens console_setup2 standalone")
	app.setTab("dashboard")
	SlashCmdList.MERCHANTMASTER("builder")
	assertCheck(app.activeTab == "console_setup2" and UI.GetActiveSubTab() == "console_setup2",
		"/mm builder redirects cleanly to console_setup2 standalone")
	app.setTab("dashboard")
	SlashCmdList.MERCHANTMASTER("setup1")
	assertCheck(app.activeTab == "console_setup2" and UI.GetActiveSubTab() == "console_setup2",
		"/mm setup1 redirects cleanly to console_setup2 standalone")
	SlashCmdList.MERCHANTMASTER("snapshots2")
	assertCheck(app.activeTab == "console_setup2" and UI.GetActiveSubTab() == "console_setup2",
		"/mm snapshots2 opens console_setup2 standalone")
	app.setTab("dashboard")
	SlashCmdList.MERCHANTMASTER("github")
	assertCheck(app.activeTab == "console_setup2" and UI.GetActiveSubTab() == "console_setup2",
		"/mm github opens console_setup2 standalone")
	local su2 = UI._state.setupV2View
	assertCheck(su2 and su2.frame and su2.frame:IsShown()
		and su2.tsmCard == nil
		and (su2.winInstallBox:GetText() or ""):find("--sync-mode github --apply-task --sync-now", 1, true) ~= nil
		and (su2.linuxInstallBox:GetText() or ""):find("install_linux.py --sync-mode github", 1, true) ~= nil
		and (su2.macInstallBox:GetText() or ""):find("--sync-mode github --apply-task --sync-now", 1, true) ~= nil
		and (su2.winRebuildBox:GetText() or ""):find("sync --source github --force", 1, true) ~= nil
		and (su2.winUninstallBox:GetText() or ""):find("uninstall-task", 1, true) ~= nil
		and (su2.linuxRebuildBox:GetText() or ""):find("sync --source github --force", 1, true) ~= nil
		and (su2.linuxUninstallBox:GetText() or ""):find("uninstall-task", 1, true) ~= nil,
		"MerchantMasterSync hides Price Refresh Mode and keeps CLI commands inside Terminal / Advanced")
	app.setTab("dashboard")
end

---------------------------------------------------------------------------------------------------
-- 2. Snapshot Companion Registration & SYSTEM Ingestion Does Not Clobber Item Price Cache
---------------------------------------------------------------------------------------------------
do
	hostEnv.setMockAddon("MerchantMaster_Snapshots", { enabled = true, loaded = true, memKB = 640.0, version = "1.0.0" })
	local okExt = MerchantMasterAPI.RegisterSnapshotExtension({
		apiVersion = 1,
		version = "1.0.0",
		BuildSetupView = function(parent)
			local lbl = parent:CreateFontString(nil, "OVERLAY")
			lbl:SetText("Companion Setup Mounted")
		end,
	})
	assertCheck(okExt == true and CE.HasSnapshotExtension() == true,
		"MerchantMasterAPI.RegisterSnapshotExtension registers snapshot companion cleanly")

	local beforeEcon = "Normal-Horde"
	ns.IngestSnapshotData("META", beforeEcon, [[return {v=1,updatedAt=1794359000,source="blizzard",windowDays=30,itemCount=100,heatmapCount=1}]])
	local priorMeta = ns.Pricing.GetSnapshotMeta(beforeEcon)
	assertCheck(priorMeta ~= nil and priorMeta.itemCount == 100, "Price snapshot meta loaded before SYSTEM ingest")

	ns.IngestSnapshotData("SYSTEM", "_global", [[return {
		v = 1,
		exportedAt = 1794360000,
		region = "eu",
		credsSet = true,
		intervalMin = 15,
		retentionDays = 30,
		exportCapBytes = 8388608,
		exportBytes = 1048576,
		truncated = false,
		taskStatus = "Ready",
		taskEnabled = true,
		houseMap = "2:114=Normal-Horde",
		dbPath = "~/.local/share/MerchantMaster/snapshots.sqlite3",
		outDir = "<WoW>/_forever_/Interface/AddOns/MerchantMaster_Snapshots",
		dbBytes = 4194304,
		walBytes = 32768,
		shmBytes = 32768,
		localDataDirBytes = 4400000,
		pageCount = 1024,
		pageSize = 4096,
		freelist = 2,
		journalMode = "wal",
		logBytes = 8192,
		logPolls = 48,
		log304 = 41,
		logExports = 7,
		logErrors = 0,
		totalRuns = 19,
		blizzRuns = 19,
		tsmRuns = 0,
		errRuns = 0,
		lastError = "",
		tables = {
			{ n = "houses", r = 1, c = 6, f = "house_id, region, realm_slug, faction, economy_key, updated_at" },
			{ n = "snapshots", r = 19, c = 6, f = "snapshot_id, house_id, source, fetched_at, item_count, lot_count" },
			{ n = "item_prices", r = 6400, c = 8, f = "snapshot_id, item_id, min_buyout, market_value, num_auctions" },
		},
	}]])

	local sysMeta = ns.Pricing.GetSnapshotSystemMeta()
	assertCheck(type(sysMeta) == "table" and sysMeta.v == 1, "SYSTEM telemetry parsed into Pricing")
	assertCheck(sysMeta.region == "eu" and sysMeta.credsSet == true, "SYSTEM region & credsSet preserved")
	assertCheck(type(sysMeta.tables) == "table" and #sysMeta.tables == 3, "SYSTEM sqlite table descriptors preserved")
	local afterMeta = ns.Pricing.GetSnapshotMeta(beforeEcon)
	assertCheck(afterMeta ~= nil and afterMeta.itemCount == 100 and (ns.snapshotRaw["_global"] == nil),
		"SYSTEM ingestion does not pollute ns.snapshotRaw or overwrite item snapshot meta")

	local st = CE.CollectStorageSnapshot()
	assertCheck(st.ram.merchantMasterKB > 2000 and st.ram.snapshotsKB >= 600, "CollectStorageSnapshot reads AddOn memory with companion loaded")
	assertCheck(type(st.savedTables) == "table" and #st.savedTables == 13,
		"CollectStorageSnapshot keeps 13 core SavedVariables tables without MapPins, got " .. tostring(st.savedTables and #st.savedTables))
	assertCheck(type(st.sqliteTables) == "table" and #st.sqliteTables == 3, "CollectStorageSnapshot includes 3 SQLite tables when companion registered")
	assertCheck(type(st.diskSummary) == "table"
		and st.diskSummary.addonState == "loaded"
		and st.diskSummary.sqliteBytes == (4194304 + 32768 + 32768)
		and st.diskSummary.dataDirBytes == 4400000
		and st.diskSummary.snapshotDiskTotalBytes == (4400000 + 1048576)
		and st.diskSummary.combinedTotalBytes == (4400000 + 1048576 + st.totalSavedBytes)
		and st.diskSummary.snapshotRuns == 19
		and st.diskSummary.snapshotRows == 19,
		"CollectStorageSnapshot computes accurate diskSummary totals, snapshot runs & row counts")
end

---------------------------------------------------------------------------------------------------
-- 3. Persistent Manual AH Scan Counters & Refresh Summary
---------------------------------------------------------------------------------------------------
do
	CE.RecordAHScan("full", { items = 4200, elapsed = 38.4, economy = "Normal-Horde" })
	CE.RecordAHScan("partial", {})
	CE.RecordAHScan("single", { itemID = 2447 })
	CE.RecordAHScan("deep_lot", { items = 12 })

	local ref = CE.GetRefreshSummary()
	assertCheck(ref.manualFullScans >= 1 and ref.manualPartialScans >= 1
		and ref.manualSingleRefreshes >= 1 and ref.manualDeepLotScans >= 1,
		"Manual AH scan counters accumulate in MerchantMasterDB.consoleStats")
	assertCheck(ref.lastFullScanItems == 4200 and math.abs(ref.lastFullScanSec - 38.4) < 0.01,
		"Last full AH scan items and duration recorded")

	-- Exercise MarketScan.CancelMarketScan hook -> partial counter increments
	if ns.MarketScan and ns.MarketScan.CancelMarketScan then
		local prevPartial = MerchantMasterDB.consoleStats.partialScans
		local prevFull = MerchantMasterDB.consoleStats.fullScans
		local ms = ns.MarketScan
		-- Only increments when state.active was true; CE.RecordAHScan directly verified above, ensure safe when idle
		ms.CancelMarketScan()
		assertCheck(MerchantMasterDB.consoleStats.partialScans == prevPartial
			and MerchantMasterDB.consoleStats.fullScans == prevFull,
			"CancelMarketScan when idle is a safe no-op on counters")
	end
end

---------------------------------------------------------------------------------------------------
-- 4. Zero-Overhead Profiler OFF vs ON Verification
---------------------------------------------------------------------------------------------------
do
	CE.SetPerfEnabled(false)
	CE.ResetPerfMetrics()
	assertCheck(not CE.IsPerfEnabled() and ns._consolePerfOn == false, "Profiler defaults to OFF")

	local origDebugStop = _G.debugprofilestop
	local fakeClock = 100.0
	local stopCalls = 0
	_G.debugprofilestop = function()
		stopCalls = stopCalls + 1
		fakeClock = fakeClock + 1.25
		return fakeClock
	end

	local storeMod = ns.Analytics and ns.Analytics.Store
	if storeMod and storeMod.Init then storeMod.Init() end
	app.togglePanel("dashboard")
	app.refresh()
	if storeMod and storeMod.Append and not storeMod.readOnly then
		local r = storeMod.Append({
			char = app.charKey or "StandalonePlayer-Forever",
			econ = "Normal-Horde",
			type = "AH_SELL",
			itemID = 2447,
			qty = 2,
			total = 190,
			unit = 100,
			time = _G.time(),
			extra = { gross = 200, fee = 10 },
		})
		assertCheck(r ~= nil, "Store.Append succeeds with profiler OFF")
	end

	assertCheck(stopCalls == 0,
		"Zero-overhead guarantee: debugprofilestop called 0 times when Console profiler is OFF, got " .. tostring(stopCalls))
	local offSnap = CE.GetPerfSnapshot()
	assertCheck(offSnap.txTotal == 0 and #offSnap.uiByTab == 0,
		"Zero timing buckets recorded when profiler is OFF")

	-- Now opt IN and verify transaction + UI refresh timings record accurately
	CE.SetPerfEnabled(true)
	assertCheck(CE.IsPerfEnabled() and ns._consolePerfOn == true, "Profiler toggled ON")
	app.togglePanel("console_perf")
	app.refresh()
	assertCheck(UI._state.perfView and UI._state.perfView.bundleGenerated == false
		and (UI._state.perfView.bundleBox:GetText() or ""):find("Generate Debug Bundle", 1, true) ~= nil,
		"CORE-046: First open of console_perf defers Debug Bundle generation with placeholder text")
	if storeMod and storeMod.Append and not storeMod.readOnly then
		local r2 = storeMod.Append({
			char = app.charKey or "StandalonePlayer-Forever",
			econ = "Normal-Horde",
			type = "AH_SELL",
			itemID = 2447,
			qty = 3,
			total = 285,
			unit = 100,
			time = _G.time() + 1,
			extra = { gross = 300, fee = 15 },
		})
		assertCheck(r2 ~= nil, "Store.Append succeeds with profiler ON")
	end

	assertCheck(stopCalls >= 4, "debugprofilestop invoked for UI refresh and Tx append when ON, got " .. tostring(stopCalls))
	local onSnap = CE.GetPerfSnapshot()
	assertCheck(onSnap.txTotal >= 1 and onSnap.txMaxMs > 0, "Tx timing captured when profiler ON")
	assertCheck(#onSnap.uiByTab >= 1, "UI refresh timing captured when profiler ON")

	CE.SetPerfEnabled(false)
	CE.ResetPerfMetrics()
	_G.debugprofilestop = origDebugStop
end

---------------------------------------------------------------------------------------------------
-- 5. Support Debugger Copy-Paste Bundle (ASCII, Redaction, Version, Companions & Secret Isolation)
---------------------------------------------------------------------------------------------------
do
	MerchantMasterDB.client_secret = "SHOULD_NEVER_EXPORT_SECRET"
	MerchantMasterDB.authToken = "SHOULD_NEVER_EXPORT_TOKEN"
	MerchantMasterDB.myPassword = "SHOULD_NEVER_EXPORT_PW"

	local expectedVer = ns.GetAddonVersion()
	local plainBundle = CE.BuildDebugBundle({
		includeSettings = true,
		includeDatabase = true,
		includePerf = true,
		includeLogs = true,
		redactNames = false,
	})
	assertCheck(type(plainBundle) == "string" and #plainBundle > 200, "Debug bundle builds non-empty text")
	assertCheck(not plainBundle:find("[^\9\10\13\32-\126]"), "Debug bundle is strictly pure ASCII")
	assertCheck(plainBundle:find("addonVersion=" .. expectedVer, 1, true) ~= nil,
		"Debug bundle reports live ns.GetAddonVersion() (" .. tostring(expectedVer) .. ")")
	assertCheck(plainBundle:find("MerchantMaster_Snapshots=loaded(v=1.0.0,api=1)", 1, true) ~= nil
		and plainBundle:find("MerchantMaster_MapPins=absent", 1, true) ~= nil,
		"Debug bundle reports exact companion status/version/apiVersion lines")
	assertCheck(plainBundle:find("StandalonePlayer", 1, true) ~= nil and plainBundle:find("Forever", 1, true) ~= nil,
		"Unredacted debug bundle includes char/realm")
	assertCheck(plainBundle:find("SHOULD_NEVER_EXPORT", 1, true) == nil,
		"Sensitive secret/token/password keys are stripped from debug bundle")

	local redBundle = CE.BuildDebugBundle({
		includeSettings = true,
		includeDatabase = true,
		includePerf = true,
		includeLogs = true,
		redactNames = true,
	})
	assertCheck(redBundle:find("%[REDACTED%]") ~= nil
		and redBundle:find("char=%[REDACTED%] realm=%[REDACTED%]") ~= nil,
		"Redacted debug bundle masks char and realm names")

	MerchantMasterDB.client_secret = nil
	MerchantMasterDB.authToken = nil
	MerchantMasterDB.myPassword = nil
end

---------------------------------------------------------------------------------------------------
-- 8. UI Navigation, Themes/Skins, Bidirectional Settings Sync, Slash Commands & Two-Click Confirm
---------------------------------------------------------------------------------------------------
do
	app.togglePanel("console_overview")
	assertCheck(app.activeTab == "console_overview" and UI.IsShown() and UI._state.built,
		"Opening Console builds UI lazily and activates console_overview")
	for _, sub in ipairs({ "console_database", "console_perf", "console_setup2", "console_settings", "console_ui", "console_data", "console_overview" }) do
		app.setTab(sub)
		assertCheck(app.activeTab == sub and UI.GetActiveSubTab() == sub and UI.IsShown(),
			"Switching to " .. sub .. " activates corresponding Console view")
	end

	app.setTab("console_database")
	assertCheck(#UI._state.dbItems >= 14, "Database inspector lists SQLite + SavedVariables tables")

	app.setTab("console_perf")
	UI._state.perfView.regenerateBundle()
	assertCheck(#(UI._state.perfView.bundleBox:GetText() or "") > 100,
		"Debug bundle viewer generates copyable bundle in EditBox")

	-- Test Dark, Light, and Goblin skin transitions with Console visible
	Theme.SetMode("light")
	Theme.SetMode("dark")
	app.applyUiSkin("goblin")
	assertCheck(Theme.GetSkin() == "goblin" and UI.IsShown(), "Console stays visible and healthy in Goblin skin")
	app.applyUiSkin("standard")

	-- Bidirectional Settings Sync, Minimap Move, & Legacy Removal
	app.setTab("console_settings")
	local coldCtrl = UI._state.settingsControls.coldFilterCheck
	local mmCtrl = UI._state.settingsControls.minimapCheck
	assertCheck(mmCtrl ~= nil and coldCtrl ~= nil and app.ui.optSmartFilterColdCheck ~= nil, "Console Settings and Blizzard Options controls exposed")
	assertCheck(UI._state.settingsControls.legacyCheck == nil and app.ui.optLegacyPriceCheck == nil and app.ui.optBuiltInBuyerCheck == nil,
		"Legacy Price Addons and Auctionator Buyer Mode checkboxes are removed from Console & Blizzard Options")
	assertCheck(app.ui.simpleViewCheck == nil and app.ui.simpleViewPane == nil and ns.EvaluateSimpleRow == nil,
		"Legacy Simplify Overview controls and row adapter are removed")
	assertCheck(MerchantMasterDB.simpleView == nil, "Legacy MerchantMasterDB.simpleView is cleaned up")
	assertCheck(coldCtrl and coldCtrl.label and (coldCtrl.label:GetText() or ""):find("Leveling guide: Smart filter", 1, true) ~= nil,
		"Cold item filter explicitly mentions Leveling guide")

	local origHide = MerchantMasterDB.minimap and MerchantMasterDB.minimap.hide == true
	mmCtrl:SetChecked(origHide)
	mmCtrl:GetScript("OnClick")(mmCtrl, "LeftButton")
	assertCheck(((MerchantMasterDB.minimap and MerchantMasterDB.minimap.hide) == true) == (not origHide),
		"Clicking Minimap Button in Console Settings updates MerchantMasterDB.minimap.hide")
	SlashCmdList.MERCHANTMASTER("minimap")
	assertCheck(mmCtrl:GetChecked() == (not origHide),
		"Running /mm minimap syncs back to Console Settings minimap checkbox")

	-- Addon UI Sub-Tab & Live Hover Preview
	app.setTab("console_ui")
	local uv = UI._state.uiView
	assertCheck(uv ~= nil and UI._state.uiControls.skinBtns.goblin ~= nil, "Addon UI exposes skin preview buttons")
	assertCheck(UI._state.uiControls.minimapCheck == nil and UI._state.uiControls.simpleCheck == nil,
		"Addon UI no longer contains Minimap or removed Simplify Overview checkboxes")
	local goblinBtn = uv.skinBtns.goblin
	assertCheck(Theme.GetSkin() == "standard", "Standard skin active before preview")
	goblinBtn:GetScript("OnEnter")(goblinBtn)
	assertCheck(Theme.GetSkin() == "standard", "Hovering Goblin previews without mutating active skin")
	assertCheck((uv.pHeaderFs:GetText() or ""):find("Hovering", 1, true) ~= nil
		and (uv.pMetaFs:GetText() or ""):find("goblin", 1, true) ~= nil,
		"Live UI preview header/meta reflects hovered Goblin skin")
	goblinBtn:GetScript("OnLeave")(goblinBtn)
	assertCheck((uv.pHeaderFs:GetText() or ""):find("Active", 1, true) ~= nil
		and (uv.pMetaFs:GetText() or ""):find("standard", 1, true) ~= nil,
		"Leaving preview button restores active skin in Live Preview")
	goblinBtn:Click("LeftButton")
	assertCheck(Theme.GetSkin() == "goblin", "Clicking skin button in Addon UI switches live skin")

	local stripsBtn = uv.tableBtns.t3_strips
	local fixedPriceBtn = uv.priceBtns.full_fixed
	stripsBtn:GetScript("OnEnter")(stripsBtn)
	fixedPriceBtn:GetScript("OnEnter")(fixedPriceBtn)
	assertCheck((uv.pMetaFs:GetText() or ""):find("t3_strips", 1, true) ~= nil
		and (uv.pMetaFs:GetText() or ""):find("full_fixed", 1, true) ~= nil,
		"Hovering Table Style and Price Format updates Live Preview")
	stripsBtn:GetScript("OnLeave")(stripsBtn)
	fixedPriceBtn:GetScript("OnLeave")(fixedPriceBtn)
	stripsBtn:Click("LeftButton")
	fixedPriceBtn:Click("LeftButton")
	assertCheck(Theme.GetTableStyle() == "t3_strips" and Theme.GetPriceDisplayMode() == "full_fixed",
		"Clicking Table Style and Price Format applies both settings")

	app.applyUiSkin("standard")
	app.applyTableStyle("t5_ruled")
	app.applyPriceDisplayMode("compact")

	-- Slash Routing (including /mm snapshots, /mm setup, /mm builder -> console_setup2)
	SlashCmdList.MERCHANTMASTER("snapshots")
	assertCheck(app.activeTab == "console_setup2", "/mm snapshots opens console_setup2")
	SlashCmdList.MERCHANTMASTER("snapshot")
	assertCheck(app.activeTab == "console_setup2", "/mm snapshot opens console_setup2")
	SlashCmdList.MERCHANTMASTER("setup")
	assertCheck(app.activeTab == "console_setup2", "/mm setup opens console_setup2")
	SlashCmdList.MERCHANTMASTER("builder")
	assertCheck(app.activeTab == "console_setup2", "/mm builder redirects to console_setup2")

	-- Connected MerchantMasterSync: In Sync hero + live Disk & Snapshot summary + OS command boxes + 3-way Price Refresh Mode
	local su2Conn = UI._state.setupV2View
	assertCheck(UI._state.setupView == nil and su2Conn ~= nil and su2Conn.frame and su2Conn.frame:IsShown(),
		"Connected console_setup2 is active and setupView is removed")
	assertCheck(su2Conn.advPanel and not su2Conn.advPanel:IsShown() and su2Conn.winCard and su2Conn.unixCard,
		"Connected console_setup2 keeps Terminal / Advanced collapsed by default while keeping CLI cards built")
	assertCheck((su2Conn.stTitle:GetText() or ""):find("In-Sync", 1, true) ~= nil,
		"Connected status title shows In-Sync")
	assertCheck((su2Conn.stBody:GetText() or ""):find("Snapshots: 19", 1, true) ~= nil
		and (su2Conn.stBody:GetText() or ""):find("Disk: " .. CE.FormatBytes(5448576), 1, true) ~= nil,
		"Connected stBody summarizes live snapshot count and total disk size")
	assertCheck((su2Conn.stFeed:GetText() or ""):find("JustBenji/MerchantMaster-SnapshotData", 1, true) ~= nil,
		"Connected stFeed shows public GitHub snapshot feed slug")
	assertCheck((su2Conn.winInstallBox:GetText() or ""):find("snapshot_builder configure --sync-mode github", 1, true) ~= nil
		and (su2Conn.linuxInstallBox:GetText() or ""):find("install_linux.py --sync-mode github", 1, true) ~= nil
		and (su2Conn.macInstallBox:GetText() or ""):find("python3 -m snapshot_builder configure --sync-mode github", 1, true) ~= nil,
		"Connected cards display Windows, Linux, and macOS GitHub auto-sync commands")

	-- Connected Console -> Database dedicated disk storage card
	app.setTab("console_database")
	local dvConn = UI._state.databaseView
	local snapHdrTxt = dvConn and dvConn.snapHeadline and dvConn.snapHeadline:GetText() or ""
	local snapBodyTxt = dvConn and dvConn.snapBody and dvConn.snapBody:GetText() or ""
	local svHdrTxt = dvConn and dvConn.svHeadline and dvConn.svHeadline:GetText() or ""
	assertCheck(snapHdrTxt:find("Total on Disk: " .. CE.FormatBytes(5448576), 1, true) ~= nil
		and snapHdrTxt:find("19 Snapshots", 1, true) ~= nil,
		"Database snapHeadline displays total disk size and snapshot count: " .. snapHdrTxt)
	assertCheck(snapBodyTxt:find("SQLite DB: " .. CE.FormatBytes(4194304), 1, true) ~= nil
		and snapBodyTxt:find("WAL: " .. CE.FormatBytes(32768), 1, true) ~= nil
		and snapBodyTxt:find("AddOn Export: " .. CE.FormatBytes(1048576), 1, true) ~= nil
		and snapBodyTxt:find("snapshots.sqlite3", 1, true) ~= nil,
		"Database snapBody breaks down SQLite DB, WAL, Export & DB path: " .. snapBodyTxt)
	assertCheck(svHdrTxt:find("Combined Total (Disk + WoW):", 1, true) ~= nil,
		"Database svHeadline displays combined Disk + SavedVariables total: " .. svHdrTxt)

	SlashCmdList.MERCHANTMASTER("debug")
	assertCheck(app.activeTab == "console_perf", "/mm debug opens console_perf")
	SlashCmdList.MERCHANTMASTER("db")
	assertCheck(app.activeTab == "console_database", "/mm db opens console_database")
	SlashCmdList.MERCHANTMASTER("ui")
	assertCheck(app.activeTab == "console_ui", "/mm ui opens console_ui")
	SlashCmdList.MERCHANTMASTER("data")
	assertCheck(app.activeTab == "console_data", "/mm data opens console_data")
	SlashCmdList.MERCHANTMASTER("options")
	assertCheck(app.activeTab == "console_settings", "/mm options opens console_settings")
	SlashCmdList.MERCHANTMASTER("console")
	assertCheck(app.activeTab == "console_overview", "/mm console opens console_overview")

	-- Data & Maintenance Tooltips + Two-Click Confirm
	app.setTab("console_data")
	local dv = UI._state.dataView
	assertCheck(dv ~= nil and dv.clearSellerBtn ~= nil, "Data & Maintenance view exposes maintenance buttons")
	local tipTargets = {
		{ "pack_ah_history", dv.actionBtns.pack_ah_history },
		{ "forget_live_ah", dv.actionBtns.forget_live_ah },
		{ "queue_wealth_snapshot", dv.actionBtns.queue_wealth_snapshot },
		{ "clear_seller_stats", dv.actionBtns.clear_seller_stats },
		{ "reset_ledger_errors", dv.actionBtns.reset_ledger_errors },
		{ "clear_sniper_cache", dv.actionBtns.clear_sniper_cache },
		{ "previewBtn", dv.previewBtn },
		{ "pruneBtn", dv.pruneBtn },
		{ "exportCsvBtn", dv.exportCsvBtn },
	}
	for _, pair in ipairs(tipTargets) do
		local name, btn = pair[1], pair[2]
		assertCheck(btn ~= nil and btn:GetScript("OnEnter") ~= nil, "Data button " .. name .. " exposes hover tooltip")
		GameTooltip:ClearLines()
		btn:GetScript("OnEnter")(btn)
		assertCheck(GameTooltip:NumLines() >= 2, "Hovering " .. name .. " populates GameTooltip explanations")
		btn:GetScript("OnLeave")(btn)
	end

	MerchantMasterDB.sellerStats = { ["Normal-Horde"] = { incompleteItems = { [2447] = true } } }
	local clearBtn = dv.clearSellerBtn
	clearBtn:Click("LeftButton")
	assertCheck(UI._state.armedAction == "clear_seller_stats"
		and next(MerchantMasterDB.sellerStats) ~= nil,
		"First click on destructive Clear Seller Cache arms confirmation without wiping data")
	clearBtn:Click("LeftButton")
	assertCheck(UI._state.armedAction == nil and next(MerchantMasterDB.sellerStats) == nil,
		"Second click confirms and clears SellerStats cache")

	-- KPI height (104px), font size (<= 20pt), hover tooltip, and no double-counting of SQLite dir bytes
	app.setTab("console_overview")
	local ov = UI._state.overviewView
	assertCheck(ov ~= nil and #ov.kpis == 4, "Overview exposes 4 KPI cards")
	assertCheck(ov.kpis[2].titleFs:GetText() == "Snapshot Storage (Disk)",
		"KPI 2 clearly labeled Snapshot Storage (Disk)")
	GameTooltip:ClearLines()
	ov.kpis[2].frame:GetScript("OnEnter")(ov.kpis[2].frame)
	assertCheck(GameTooltip:NumLines() >= 2, "Hovering Snapshot Storage KPI explains SQLite disk vs Lua export cap")
	ov.kpis[2].frame:GetScript("OnLeave")(ov.kpis[2].frame)
	for i, kpi in ipairs(ov.kpis) do
		assertCheck(kpi.frame:GetHeight() == 104, "Overview KPI card " .. i .. " uses 104px height")
		if kpi.valueFs and kpi.valueFs.GetFont then
			local _, fsSize = kpi.valueFs:GetFont()
			assertCheck((fsSize or 99) <= 20, "Overview KPI card " .. i .. " value font <= 20pt")
		end
	end
	assertCheck(ov.kpis[2].valueFs:GetText() == CE.FormatBytes(5448576),
		"KPI 2 uses storage.diskSummary.snapshotDiskTotalBytes (dataDir + export): got " .. tostring(ov.kpis[2].valueFs:GetText()))

	-- Static refresh guarantee: app.refresh() (crafts/bag events) does NOT recompute Console;
	-- only Refresh button or opening/re-entering Console refreshes it.
	local memCalls, snapCalls = 0, 0
	local origUpdateMem = _G.UpdateAddOnMemoryUsage
	local origCUpdateMem = _G.C_AddOns and _G.C_AddOns.UpdateAddOnMemoryUsage
	local origCollect = CE.CollectStorageSnapshot
	_G.UpdateAddOnMemoryUsage = function(...)
		memCalls = memCalls + 1
		if origUpdateMem then return origUpdateMem(...) end
	end
	if _G.C_AddOns then
		_G.C_AddOns.UpdateAddOnMemoryUsage = _G.UpdateAddOnMemoryUsage
	end
	CE.CollectStorageSnapshot = function(...)
		snapCalls = snapCalls + 1
		return origCollect(...)
	end

	app.refresh()
	app.refresh()
	assertCheck(memCalls == 0 and snapCalls == 0,
		string.format("Background app.refresh() keeps Console static (memCalls=%d, snapCalls=%d)", memCalls, snapCalls))

	UI._state.refreshBtn:Click("LeftButton")
	assertCheck(memCalls == 1 and snapCalls == 1,
		string.format("Clicking Refresh updates Console once (memCalls=%d, snapCalls=%d)", memCalls, snapCalls))

	app.setTab("dashboard")
	app.setTab("console_overview")
	assertCheck(memCalls == 1 and snapCalls == 2,
		string.format("Opening Console within 60s cooldown skips UpdateAddOnMemoryUsage (memCalls=%d, snapCalls=%d)", memCalls, snapCalls))

	local prevNow = hostEnv.getFixtureNow()
	hostEnv.setFixtureNow(prevNow + 65)
	app.setTab("dashboard")
	app.setTab("console_overview")
	assertCheck(memCalls == 2 and snapCalls == 3,
		string.format("Opening Console after 60s cooldown refreshes UpdateAddOnMemoryUsage (memCalls=%d, snapCalls=%d)", memCalls, snapCalls))
	hostEnv.setFixtureNow(prevNow)

	_G.UpdateAddOnMemoryUsage = origUpdateMem
	if _G.C_AddOns then _G.C_AddOns.UpdateAddOnMemoryUsage = origCUpdateMem end
	CE.CollectStorageSnapshot = origCollect

	app.setTab("dashboard")
end

---------------------------------------------------------------------------------------------------
-- 9. CollectStorageSnapshot Ignores Poisoned Global _G.app for MapPins Options
---------------------------------------------------------------------------------------------------
do
	local prevGlobalApp = _G.app
	local prevMapPinsDB = _G.MerchantMaster_MapPinsDB
	local prevProvider = app.mapPinsProvider

	_G.MerchantMaster_MapPinsDB = nil
	_G.app = {
		mapPinsProvider = {
			GetOptions = function()
				return { poisoned = true }
			end,
		},
	}
	app.mapPinsProvider = {
		GetOptions = function()
			return { enabled = true, allProfessions = false, hideKnown = true }
		end,
	}

	local snap = CE.CollectStorageSnapshot()
	local foundMapEntry = nil
	for _, entry in ipairs(snap.savedTables or {}) do
		if entry.id == "MerchantMaster_MapPinsDB.mapPins" then
			foundMapEntry = entry
			break
		end
	end
	assertCheck(foundMapEntry ~= nil and foundMapEntry.rows == 3,
		"CollectStorageSnapshot reads ns.app.mapPinsProvider instead of _G.app (rows="
			.. tostring(foundMapEntry and foundMapEntry.rows) .. ")")

	_G.app = prevGlobalApp
	_G.MerchantMaster_MapPinsDB = prevMapPinsDB
	app.mapPinsProvider = prevProvider
end

---------------------------------------------------------------------------------------------------
-- 10. Cold LoadOnDemand /mm snapshots & Live RegisterSnapshotExtension SyncExtensions Regression
---------------------------------------------------------------------------------------------------
do
	local savedExt = app.snapshotExtension
	local savedRaw = ns.snapshotRaw
	local savedParsed = ns.snapshotParsed
	local savedCLoad = _G.C_AddOns and _G.C_AddOns.LoadAddOn
	local savedGLoad = _G.LoadAddOn
	local loadCalls = 0

	-- Part A: Cold /mm snapshots after /reload (panel hidden, LoadOnDemand companion not yet loaded)
	app.panel:Hide()
	UI.Hide()
	app.snapshotExtension = nil
	ns.snapshotRaw = {}
	ns.snapshotParsed = {}
	if type(ns.ResetSnapshotsLoadAttempt) == "function" then
		ns.ResetSnapshotsLoadAttempt()
	end

	local lazyLoader = function(name)
		if name == "MerchantMaster_Snapshots" then
			loadCalls = loadCalls + 1
			MerchantMasterAPI.RegisterSnapshotExtension({
				apiVersion = 1,
				version = "1.1.0",
				supportsOsMode = true,
			})
			return true
		end
		return false
	end
	if _G.C_AddOns then _G.C_AddOns.LoadAddOn = lazyLoader end
	_G.LoadAddOn = lazyLoader

	SlashCmdList.MERCHANTMASTER("snapshots")
	assertCheck(loadCalls >= 1 and CE.HasSnapshotExtension() == true,
		"Cold /mm snapshots triggers EnsureSnapshotsLoaded and loads LoadOnDemand MerchantMaster_Snapshots")
	assertCheck(app.activeTab == "console_setup2" and UI.GetActiveSubTab() == "console_setup2",
		"Cold /mm snapshots opens primary Snapshot Sync (console_setup2)")
	SlashCmdList.MERCHANTMASTER("builder")
	local su2Lazy = UI._state.setupV2View
	assertCheck(app.activeTab == "console_setup2" and UI.GetActiveSubTab() == "console_setup2"
		and su2Lazy and (su2Lazy.stTitle:GetText() or ""):find("In-Sync", 1, true) ~= nil,
		"Connected /mm builder redirects to console_setup2 showing In-Sync status")

	-- Regression: even if app.snapshotExtension wasn't registered at load, raw snapshot data shows In-Sync
	ns.snapshotRaw = savedRaw
	ns.snapshotParsed = savedParsed
	app.snapshotExtension = nil
	UI.SyncExtensions()
	assertCheck((su2Lazy.stTitle:GetText() or ""):find("In-Sync", 1, true) ~= nil,
		"MerchantMasterSync still shows In-Sync when raw snapshot data is loaded without RegisterSnapshotExtension")

	-- Part B: Late RegisterSnapshotExtension while console_setup2 is already open standalone
	if _G.C_AddOns then _G.C_AddOns.LoadAddOn = function() return false end end
	_G.LoadAddOn = function() return false end
	app.snapshotExtension = nil
	ns.snapshotRaw = {}
	ns.snapshotParsed = {}
	UI.SyncExtensions()
	assertCheck((su2Lazy.stTitle:GetText() or ""):find("MerchantMasterSync", 1, true) ~= nil
		and su2Lazy.installBtn and su2Lazy.installBtn.fs and su2Lazy.installBtn.fs:GetText() == "Install",
		"SyncExtensions switches open MerchantMasterSync back to Install state when extension and raw data are absent")
	MerchantMasterAPI.RegisterSnapshotExtension({
		apiVersion = 1,
		version = "1.1.0",
		supportsOsMode = true,
	})
	assertCheck((su2Lazy.stTitle:GetText() or ""):find("In-Sync", 1, true) ~= nil,
		"RegisterSnapshotExtension calls consoleProvider.SyncExtensions and flips open MerchantMasterSync to In-Sync")

	-- CLEARED marker from Delete Database shows Database Cleared even when companion extension shell stays loaded
	ns.snapshotRaw = {}
	ns.snapshotParsed = {}
	ns.IngestSnapshotData("CLEARED", "_global", "1")
	UI.SyncExtensions()
	assertCheck((su2Lazy.stTitle:GetText() or ""):find("Database Cleared", 1, true) ~= nil,
		"CLEARED marker shows Database Cleared instead of In-Sync while companion add-on shell stays loaded")
	ns.IngestSnapshotData("META", "Normal-Horde", [[return {v=1,updatedAt=1795825338,source="blizzard",windowDays=30,itemCount=10}]])
	UI.SyncExtensions()
	assertCheck((su2Lazy.stTitle:GetText() or ""):find("In-Sync", 1, true) ~= nil,
		"Ingesting fresh META after CLEARED clears ns.snapshotCleared and restores In-Sync")

	-- Restore environment
	if _G.C_AddOns then _G.C_AddOns.LoadAddOn = savedCLoad end
	_G.LoadAddOn = savedGLoad
	app.snapshotExtension = savedExt
	ns.snapshotRaw = savedRaw
	ns.snapshotParsed = savedParsed
	ns.snapshotCleared = false
	UI.SyncExtensions()
	app.panel:Hide()
end

---------------------------------------------------------------------------------------------------
-- 11. Feature D: Console -> Mail Sub-Tab, Settings Shortcut, Slash Routing & Presets Sync
---------------------------------------------------------------------------------------------------
do
	local savedMailPresets = _G.MerchantMasterDB.mailPresets
	_G.MerchantMasterDB.mailPresets = nil

	-- Slash routing: /mm mail and /mm mailpresets open console_mail
	app.setTab("dashboard")
	SlashCmdList.MERCHANTMASTER("mail")
	assertCheck(app.activeTab == "console_mail" and UI.GetActiveSubTab() == "console_mail" and UI.IsShown(),
		"/mm mail opens Console -> Mail")
	app.setTab("dashboard")
	SlashCmdList.MERCHANTMASTER("mailpresets")
	assertCheck(app.activeTab == "console_mail" and UI.GetActiveSubTab() == "console_mail",
		"/mm mailpresets opens Console -> Mail")

	-- Sub-tab bar layout: console_mail sits right after console_settings and fits cleanly inside 1036px
	local bar = UI._state.subTabBar
	assertCheck(bar and bar.buttons and bar.buttons.console_mail and bar.buttons.console_mail:IsShown(),
		"Console sub-tab bar exposes visible Mail sub-tab button")
	assertCheck((bar.rightStart or 9999) < 860,
		"Console sub-tab bar leaves ample headroom inside 1036px (rightStart=" .. tostring(bar.rightStart) .. ")")
	local settingsIdx, mailIdx
	for idx, d in ipairs(bar._defs or {}) do
		if d.key == "console_settings" then settingsIdx = idx end
		if d.key == "console_mail" then mailIdx = idx end
	end
	assertCheck(settingsIdx and mailIdx and mailIdx == settingsIdx + 1,
		"Console -> Mail sub-tab appears immediately after Settings")

	-- Settings shortcut button jumps to console_mail
	app.setTab("console_settings")
	local mailJump = UI._state.settingsControls and UI._state.settingsControls.mailShortcutBtn
	assertCheck(mailJump ~= nil, "Console -> Settings exposes Mail Recipients & Safety shortcut button")
	mailJump:Click("LeftButton")
	assertCheck(app.activeTab == "console_mail" and UI.GetActiveSubTab() == "console_mail",
		"Clicking Mail Recipients & Safety button in Settings opens Console -> Mail")

	-- Mail view structure, sample preview chips when 0 saved, and EditBox >= 140px
	local mv = UI._state.mailView
	assertCheck(mv ~= nil and mv.leftCard ~= nil and mv.rightCard ~= nil, "Console -> Mail builds 60/40 split cards")
	assertCheck(mv.previewChips[1]:IsShown() and mv.previewChips[2]:IsShown() and not mv.previewChips[3]:IsShown(),
		"Live Mailbox Preview shows 2 sample preview chips when 0 presets are saved")
	assertCheck((mv.previewModeFs:GetText() or ""):find("Sample preview", 1, true) ~= nil,
		"Preview header notes sample preview when 0 presets saved")
	for _, pk in ipairs({ "alchemy", "blacksmithing", "enchanting", "engineering", "leatherworking", "tailoring", "cooking", "firstaid" }) do
		local box = mv.inputs[pk]
		assertCheck(box ~= nil and (box:GetWidth() or 0) >= 126,
			"Profession input " .. pk .. " has width >= 126px (got " .. tostring(box and box:GetWidth()) .. ")")
		local pBtn = mv.pickBtns[pk]
		assertCheck(pBtn ~= nil and (pBtn:GetWidth() or 0) >= 62,
			"Profession Pick button " .. pk .. " has width >= 62px (got " .. tostring(pBtn and pBtn:GetWidth()) .. ")")
	end
    for _, ck in ipairs({ "bank", "investmentStorage", "auction", "mainCrafter", "writDump" }) do
		local box = mv.inputs[ck]
		assertCheck(box ~= nil and (box:GetWidth() or 0) >= 148,
			"Core input " .. ck .. " exists with width >= 148px (got " .. tostring(box and box:GetWidth()) .. ")")
		local pBtn = mv.pickBtns[ck]
		assertCheck(pBtn ~= nil and (pBtn:GetWidth() or 0) >= 64,
			"Core Pick button " .. ck .. " has width >= 64px (got " .. tostring(pBtn and pBtn:GetWidth()) .. ")")
	end
	mv.inputs.writDump:SetText("WritBanker")
	mv.inputs.writDump:GetScript("OnEnterPressed")(mv.inputs.writDump)
	assertCheck(ns.MailHelper and ns.MailHelper.IsSavedMailRecipient("WritBanker") == true
		and select(1, ns.MailHelper.GetWritDumpRecipient()) == "WritBanker",
		"Writ Dump mail preset input saves recipient cleanly into MerchantMasterDB.mailPresets")
	mv.inputs.writDump:SetText("")
	mv.inputs.writDump:GetScript("OnEnterPressed")(mv.inputs.writDump)
	mv.inputs.investmentStorage:SetText("VaultHold")
	mv.inputs.investmentStorage:GetScript("OnEnterPressed")(mv.inputs.investmentStorage)
	assertCheck(ns.MailHelper and ns.MailHelper.IsSavedMailRecipient("VaultHold") == true,
		"Investment Storage mail preset input saves recipient cleanly into MerchantMasterDB.mailPresets")
	mv.inputs.investmentStorage:SetText("")
	mv.inputs.investmentStorage:GetScript("OnEnterPressed")(mv.inputs.investmentStorage)
	assertCheck(#mv.previewChips >= 5, "Live Mailbox Preview exposes at least 5 preview chip slots")
	for i = 1, #mv.previewChips do
		assertCheck(mv.previewChips[i]:GetHeight() == 32,
			"Preview chip " .. i .. " uses 32px height (got " .. tostring(mv.previewChips[i]:GetHeight()) .. ")")
	end

	-- Editing bank & alchemy inputs updates MerchantMasterDB.mailPresets and switches preview to live presets
	mv.inputs.bank:SetText("Goldbank")
	mv.inputs.bank:GetScript("OnEnterPressed")(mv.inputs.bank)
	mv.inputs.alchemy:SetText("Elara Vance")
	mv.inputs.alchemy:GetScript("OnEnterPressed")(mv.inputs.alchemy)
	assertCheck(ns.MailHelper and ns.MailHelper.IsSavedMailRecipient("Elara Vance") == true,
		"Editing Mail tab inputs saves WoW Forever surname recipient into MerchantMasterDB.mailPresets")
	assertCheck((mv.previewModeFs:GetText() or ""):find("2 saved preset", 1, true) ~= nil,
		"Live preview switches from sample to 2 saved presets immediately")

	-- Toggling display checkboxes updates MailHelper display options & preview immediately
	mv.showIconCheck:SetChecked(false)
	mv.showIconCheck:GetScript("OnClick")(mv.showIconCheck, "LeftButton")
	mv.showNameCheck:SetChecked(false)
	mv.showNameCheck:GetScript("OnClick")(mv.showNameCheck, "LeftButton")
	mv.showRoleCheck:SetChecked(false)
	mv.showRoleCheck:GetScript("OnClick")(mv.showRoleCheck, "LeftButton")
	assertCheck(mv.previewChips[2].initFs:IsShown() and mv.previewChips[2].initFs:GetText() == "EV",
		"Unchecking all 3 display options renders 2-letter initials in live preview")

	mv.warnUnsavedCheck:SetChecked(false)
	mv.warnUnsavedCheck:GetScript("OnClick")(mv.warnUnsavedCheck, "LeftButton")
	assertCheck(ns.MailHelper.GetDisplayOptions().warnUnsaved == false,
		"Unchecking Send Mail Safety Net updates display.warnUnsaved = false")

	-- Confirm ConsoleEngine savedTables == 13 invariant STILL passes with MerchantMasterDB.mailPresets populated!
	local stAfterMail = CE.CollectStorageSnapshot()
	assertCheck(#stAfterMail.savedTables == 13,
		"savedTables remains strictly 13 after populating MerchantMasterDB.mailPresets, got " .. tostring(#stAfterMail.savedTables))

	-- Theme & skin transitions stay healthy while console_mail is active
	Theme.SetMode("light")
	Theme.SetMode("dark")
	app.applyUiSkin("goblin")
	assertCheck(UI.IsShown() and UI.GetActiveSubTab() == "console_mail",
		"Console -> Mail remains visible and healthy across theme/skin changes")
	app.applyUiSkin("standard")

	_G.MerchantMasterDB.mailPresets = savedMailPresets
	app.panel:Hide()
end

---------------------------------------------------------------------------------------------------
-- 12. 3-Way Price Refresh Mode Selector Card in Console -> Snapshot Settings
---------------------------------------------------------------------------------------------------
do
	local savedBgMode = _G.MerchantMasterDB.backgroundPriceMode
	local savedUseTSM = _G.MerchantMasterDB.useTSMPrices
	local savedPriceSrc = _G.MerchantMasterDB.priceSource
	local savedExt = app.snapshotExtension
	local savedRaw = ns.snapshotRaw
	local savedParsed = ns.snapshotParsed
	local savedTSMAPI = rawget(_G, "TSM_API")

	app.snapshotExtension = nil
	ns.snapshotRaw = {}
	ns.snapshotParsed = {}
	_G.MerchantMasterDB.backgroundPriceMode = nil
	_G.MerchantMasterDB.useTSMPrices = false
	_G.MerchantMasterDB.priceSource = "auto"
	_G.TSM_API = nil

	-- Check MerchantMasterSync tab layout (collapsed Terminal/Advanced directly under statusCard, zero tsmCard)
	app.togglePanel("console_setup2")
	local su = UI._state.setupV2View
	assertCheck(su ~= nil and su.tsmCard == nil and su.modeBtns == nil,
		"Console -> MerchantMasterSync no longer renders Price Refresh Mode card")
	assertCheck(not su.advPanel:IsShown(), "Terminal / Advanced drawer starts collapsed")
	su.advToggleBtn:Click("LeftButton")
	assertCheck(su.advPanel:IsShown() and su.winCard:IsShown() and su.unixCard:IsShown(),
		"When Terminal / Advanced expands, advPanel reveals winCard and unixCard")
	su.advToggleBtn:Click("LeftButton")
	assertCheck(not su.advPanel:IsShown(),
		"When Terminal / Advanced collapses, advPanel hides cleanly")

	-- Check Console -> Settings -> Database Price Information (Manual, TSM Tool Sync, MerchantMasterSync)
	app.setTab("console_settings")
	local sv = UI._state.settingsControls
	assertCheck(sv ~= nil and sv.dbPriceCard ~= nil and sv.dbPriceStatusFs ~= nil and sv.dbPriceFeedbackFs ~= nil
		and type(sv.modeBtns) == "table" and sv.modeBtns["none"] ~= nil and sv.modeBtns["tsm"] ~= nil and sv.modeBtns["local"] ~= nil,
		"Console -> Settings exposes Database Price Information card with Manual, TSM Tool Sync, and MerchantMasterSync")
	assertCheck(sv.dbPriceCard:GetHeight() == 176,
		"dbPriceCard height is 176px (got " .. tostring(sv.dbPriceCard:GetHeight()) .. ")")
	assertCheck((sv.dbPriceStatusFs:GetText() or ""):find("Active: Manual", 1, true) ~= nil,
		"Standalone default Database Price Information status shows Active: Manual")

	-- Clicking MerchantMasterSync while not synced blocks switch and shows Open MerchantMasterSync button
	sv.modeBtns["local"]:Click("LeftButton")
	assertCheck((_G.MerchantMasterDB.backgroundPriceMode == nil or _G.MerchantMasterDB.backgroundPriceMode == "none"),
		"Clicking MerchantMasterSync when not synced does not enable local snapshot mode")
	assertCheck((sv.dbPriceFeedbackFs:GetText() or ""):find("MerchantMasterSync", 1, true) ~= nil
		and sv.openSyncTabBtn and sv.openSyncTabBtn:IsShown(),
		"Blocked MerchantMasterSync click refers user to MerchantMasterSync tab with quick button")
	sv.openSyncTabBtn:Click("LeftButton")
	assertCheck(app.activeTab == "console_setup2",
		"Open MerchantMasterSync -> button navigates straight to console_setup2")
	app.setTab("console_settings")

	-- Clicking TSM Tool Sync when TSM addon & TSM_API are absent blocks switch and shows error
	sv.modeBtns["tsm"]:Click("LeftButton")
	assertCheck((_G.MerchantMasterDB.backgroundPriceMode == nil or _G.MerchantMasterDB.backgroundPriceMode == "none"),
		"Clicking TSM Tool Sync when TSM is not installed blocks mode switch")
	assertCheck((sv.dbPriceFeedbackFs:GetText() or ""):find("TSM tool is not installed", 1, true) ~= nil
		and (not sv.openSyncTabBtn or not sv.openSyncTabBtn:IsShown()),
		"Blocked TSM Tool Sync click displays TSM tool is not installed error")

	-- When TSM_API is available, TSM Tool Sync succeeds cleanly
	_G.TSM_API = { GetCustomPriceValue = function() return 1000 end }
	sv.modeBtns["tsm"]:Click("LeftButton")
	assertCheck(_G.MerchantMasterDB.backgroundPriceMode == "tsm" and _G.MerchantMasterDB.useTSMPrices == true,
		"Clicking TSM Tool Sync when TSM is installed sets backgroundPriceMode='tsm' and useTSMPrices=true")
	assertCheck(_G.MerchantMasterDB.priceSource == "auto",
		"Clicking TSM Tool Sync keeps MerchantMasterDB.priceSource on 'auto'")
	assertCheck((sv.dbPriceStatusFs:GetText() or ""):find("Active: TSM Tool Sync", 1, true) ~= nil,
		"Database Price Information status shows Active: TSM Tool Sync when TSM is installed")

	-- Clicking Manual switches cleanly back to 'none'
	sv.modeBtns["none"]:Click("LeftButton")
	assertCheck(_G.MerchantMasterDB.backgroundPriceMode == "none" and _G.MerchantMasterDB.useTSMPrices == false,
		"Clicking Manual sets backgroundPriceMode='none' and useTSMPrices=false")
	assertCheck((sv.dbPriceStatusFs:GetText() or ""):find("Active: Manual", 1, true) ~= nil,
		"Database Price Information status shows Active: Manual")

	-- With MerchantMasterSync installed/synced: switching to MerchantMasterSync succeeds cleanly and MerchantMasterSync tab shows In-Sync
	app.snapshotExtension = savedExt
	ns.snapshotRaw = savedRaw
	ns.snapshotParsed = savedParsed
	sv.modeBtns["local"]:Click("LeftButton")
	assertCheck(_G.MerchantMasterDB.backgroundPriceMode == "local" and _G.MerchantMasterDB.useTSMPrices == false,
		"Clicking MerchantMasterSync when synced activates local mode")
	assertCheck((sv.dbPriceStatusFs:GetText() or ""):find("Active: MerchantMasterSync", 1, true) ~= nil,
		"Database Price Information status shows Active: MerchantMasterSync")
	assertCheck((su.stTitle:GetText() or ""):find("In-Sync", 1, true) ~= nil,
		"MerchantMasterSync stTitle shows In-Sync")

	sv.modeBtns["tsm"]:Click("LeftButton")
	assertCheck((sv.dbPriceStatusFs:GetText() or ""):find("Active: TSM Tool Sync", 1, true) ~= nil,
		"Settings switches cleanly from MerchantMasterSync to TSM Tool Sync")
	assertCheck((su.stTitle:GetText() or ""):find("In-Sync", 1, true) ~= nil,
		"MerchantMasterSync hero still shows In-Sync even when TSM is chosen in Settings")

	sv.modeBtns["none"]:Click("LeftButton")
	assertCheck((sv.dbPriceStatusFs:GetText() or ""):find("Active: Manual", 1, true) ~= nil,
		"Settings switches cleanly from TSM Tool Sync back to Manual")
	assertCheck((su.stTitle:GetText() or ""):find("In-Sync", 1, true) ~= nil,
		"MerchantMasterSync hero still shows In-Sync even when Manual is chosen in Settings")

	-- Verify ConsoleEngine settings fields documents backgroundPriceMode & useTSMPrices and keeps savedTables == 13
	local stTsm = CE.CollectStorageSnapshot()
	assertCheck(#stTsm.savedTables == 13,
		"savedTables remains strictly 13 with 3-way backgroundPriceMode setting")
	local foundSettings = nil
	for _, entry in ipairs(stTsm.savedTables) do
		if entry.id == "MerchantMasterDB.settings" then foundSettings = entry; break end
	end
	assertCheck(foundSettings ~= nil
		and (foundSettings.fields or ""):find("backgroundPriceMode", 1, true) ~= nil
		and (foundSettings.fields or ""):find("useTSMPrices", 1, true) ~= nil,
		"MerchantMasterDB.settings fields description includes backgroundPriceMode and useTSMPrices")

	-- Restore environment
	_G.MerchantMasterDB.backgroundPriceMode = savedBgMode
	_G.MerchantMasterDB.useTSMPrices = savedUseTSM
	_G.MerchantMasterDB.priceSource = savedPriceSrc
	app.snapshotExtension = savedExt
	ns.snapshotRaw = savedRaw
	ns.snapshotParsed = savedParsed
	_G.TSM_API = savedTSMAPI
	if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
	app.panel:Hide()
end

---------------------------------------------------------------------------------------------------
-- 13. Console -> Tooltip Setup Sub-Tab (console_tooltips), Slash Routing, Live Preview & Presets
---------------------------------------------------------------------------------------------------
do
	local ttKeys = {
		"ttEnabled", "ttPriceFormat", "ttModifier",
		"ttMarketEnabled", "ttMinBuyout", "ttMarketValue", "ttListedCount", "ttVendorSell",
		"tooltipCraftCost", "ttCraftProfit", "tooltipDEValue", "ttDEArcaneSalvager",
		"tooltipDEBreakdown", "crateTooltips",
		"anTooltips", "ttAccSell", "ttAccBasis", "ttAccBreakEven", "ttAccProfit", "ttAccLastSold",
		"ttAccSaleRate", "ttAccSlowing", "ttHideEmpty",
		"anTooltipInventory", "ttInvByChar", "ttInvHideZero", "ttInvCompact",
	}
	local savedTT = {}
	for _, k in ipairs(ttKeys) do
		savedTT[k] = _G.MerchantMasterDB[k]
	end
	local savedSample = UI._state.tooltipSampleKey

	-- Slash routing: /mm tooltips and /mm tooltip open console_tooltips
	app.setTab("dashboard")
	SlashCmdList.MERCHANTMASTER("tooltips")
	assertCheck(app.activeTab == "console_tooltips" and UI.GetActiveSubTab() == "console_tooltips" and UI.IsShown(),
		"/mm tooltips opens Console -> Tooltip Setup")
	app.setTab("dashboard")
	SlashCmdList.MERCHANTMASTER("tooltip")
	assertCheck(app.activeTab == "console_tooltips" and UI.GetActiveSubTab() == "console_tooltips",
		"/mm tooltip opens Console -> Tooltip Setup")

	-- Sub-tab bar placement: console_tooltips sits immediately after console_mail, console_mail immediately after console_settings, rightStart < 860
	local bar = UI._state.subTabBar
	assertCheck(bar and bar.buttons and bar.buttons.console_tooltips and bar.buttons.console_tooltips:IsShown(),
		"Console sub-tab bar exposes visible Tooltip Setup sub-tab button")
	assertCheck((bar.rightStart or 9999) < 860,
		"Console sub-tab bar leaves ample headroom inside 1036px with Tooltip Setup (rightStart=" .. tostring(bar.rightStart) .. ")")
	local settingsIdx, mailIdx, ttIdx
	for idx, d in ipairs(bar._defs or {}) do
		if d.key == "console_settings" then settingsIdx = idx end
		if d.key == "console_mail" then mailIdx = idx end
		if d.key == "console_tooltips" then ttIdx = idx end
	end
	assertCheck(settingsIdx and mailIdx and mailIdx == settingsIdx + 1 and ttIdx == mailIdx + 1,
		"Console -> Mail sits immediately after Settings and Tooltip Setup immediately after Mail")

	-- Settings shortcut button jumps to console_tooltips
	app.setTab("console_settings")
	local ttJump = UI._state.settingsControls and UI._state.settingsControls.tooltipShortcutBtn
	assertCheck(ttJump ~= nil, "Console -> Settings exposes Tooltip Setup shortcut button")
	ttJump:Click("LeftButton")
	assertCheck(app.activeTab == "console_tooltips" and UI.GetActiveSubTab() == "console_tooltips",
		"Clicking Tooltip Setup button in Settings opens Console -> Tooltip Setup")

	-- Verify tooltipControls structure
	local tc = UI._state.tooltipControls
	local tv = UI._state.tooltipsView
	assertCheck(tc ~= nil and type(tc.checks) == "table" and type(tc.sampleBtns) == "table"
		and type(tc.presetBtns) == "table" and type(tc.formatBtns) == "table"
		and type(tc.modBtns) == "table" and type(tc.previewRows) == "table",
		"state.tooltipControls exposes checks, sampleBtns, presetBtns, formatBtns, modBtns, and previewRows")
	assertCheck(#tc.previewRows == 36, "Example Tooltip pools 36 preview rows")

	local function findPreviewRow(substr)
		for _, row in ipairs(tc.previewRows) do
			if row.frame and row.frame:IsShown() then
				local txt = row.leftFs and row.leftFs:GetText() or ""
				if txt:find(substr, 1, true) then
					return row
				end
			end
		end
		return nil
	end

	-- Toggling checkboxes updates MerchantMasterDB and immediately updates Example Tooltip (enabled vs dimmed lines)
	tc.sampleBtns.green_lens:Click("LeftButton")
	assertCheck((tc.headerNameFs:GetText() or ""):find("Green Lens", 1, true) ~= nil,
		"Green Lens sample displays Green Lens header")

	local minRowBefore = findPreviewRow("Min Buyout")
	local craftRowBefore = findPreviewRow("Craft Cost (est.)")
	assertCheck(minRowBefore ~= nil and minRowBefore.enabled == true,
		"Min Buyout preview row starts enabled on Green Lens")
	assertCheck(craftRowBefore ~= nil and craftRowBefore.enabled == false,
		"Craft Cost preview row starts dimmed when tooltipCraftCost is false")

	local function setCheck(cb, checkedVal)
		cb:SetChecked(checkedVal)
		local fn = cb:GetScript("OnClick")
		if fn then fn(cb, "LeftButton") end
	end

	-- Toggle Min Buyout OFF -> DB updates and preview row dims
	setCheck(tc.checks.ttMinBuyout, false)
	assertCheck(_G.MerchantMasterDB.ttMinBuyout == false,
		"Unchecking ttMinBuyout updates MerchantMasterDB.ttMinBuyout = false")
	local minRowOff = findPreviewRow("Min Buyout")
	assertCheck(minRowOff ~= nil and minRowOff.enabled == false,
		"Unchecking ttMinBuyout immediately dims Min Buyout in Example Tooltip")
	if minRowOff and minRowOff.leftFs and minRowOff.leftFs.GetTextColor then
		local r, g, b = minRowOff.leftFs:GetTextColor()
		assertCheck(math.abs(r - 0.42) < 0.02 and math.abs(g - 0.45) < 0.02 and math.abs(b - 0.50) < 0.02,
			"Dimmed preview row renders with dimmed slate RGB")
	end

	-- Toggle Craft Cost ON -> DB updates and preview row enables
	setCheck(tc.checks.tooltipCraftCost, true)
	assertCheck(_G.MerchantMasterDB.tooltipCraftCost == true,
		"Checking tooltipCraftCost updates MerchantMasterDB.tooltipCraftCost = true")
	local craftRowOn = findPreviewRow("Craft Cost (est.)")
	assertCheck(craftRowOn ~= nil and craftRowOn.enabled == true,
		"Checking tooltipCraftCost immediately enables Craft Cost in Example Tooltip")

	-- Switching sample items updates Example Tooltip header & rows
	tc.sampleBtns.silk_cloth:Click("LeftButton")
	assertCheck((tc.headerNameFs:GetText() or ""):find("Silk Cloth", 1, true) ~= nil
		and findPreviewRow("Total Inventory") ~= nil,
		"Clicking Silk Cloth sample switches Example Tooltip to Silk Cloth")
	tc.sampleBtns.waylaid_crate:Click("LeftButton")
	assertCheck((tc.headerNameFs:GetText() or ""):find("Waylaid Crate", 1, true) ~= nil
		and findPreviewRow("MerchantMaster Waylaid Crate") ~= nil,
		"Clicking Waylaid Crate sample switches Example Tooltip to Waylaid Crate")

	-- Price format buttons & Modifier buttons update DB and preview
	tc.formatBtns.icons:Click("LeftButton")
	assertCheck(_G.MerchantMasterDB.ttPriceFormat == "icons",
		"Clicking Coin Icons format button sets ttPriceFormat = 'icons'")
	local fillRowIcons = findPreviewRow("Fill Cost")
	assertCheck(fillRowIcons and (fillRowIcons.rightFs:GetText() or ""):find("MoneyFrame\\UI-", 1, true) ~= nil,
		"Coin Icons format renders WoW coin texture markup in Example Tooltip")
	tc.formatBtns.colored:Click("LeftButton")
	assertCheck(_G.MerchantMasterDB.ttPriceFormat == "colored",
		"Clicking Colored Text format button restores ttPriceFormat = 'colored'")

	tc.modBtns.alt:Click("LeftButton")
	assertCheck(_G.MerchantMasterDB.ttModifier == "alt"
		and tv and tv.previewStatusFs and (tv.previewStatusFs:GetText() or ""):find("Alt", 1, true) ~= nil,
		"Clicking Alt modifier button sets ttModifier = 'alt' and updates preview status")
	tc.modBtns.none:Click("LeftButton")
	assertCheck(_G.MerchantMasterDB.ttModifier == "none",
		"Clicking Always modifier button restores ttModifier = 'none'")

	-- Presets (Compact / All On / Reset) update preview lines & sync with console_settings / app.ui.optCrateTooltipCheck / crateTooltipCheck
	tc.sampleBtns.green_lens:Click("LeftButton")
	tc.presetBtns.all:Click("LeftButton")
	assertCheck(_G.MerchantMasterDB.tooltipCraftCost == true
		and _G.MerchantMasterDB.ttVendorSell == true
		and _G.MerchantMasterDB.ttInvHideZero == false
		and _G.MerchantMasterDB.crateTooltips == true,
		"All On preset enables all tooltip toggles including Craft Cost, Vendor Sell, and zero-count alts")
	local vendorRowAll = findPreviewRow("Vendor Sell Price")
	assertCheck(vendorRowAll ~= nil and vendorRowAll.enabled == true,
		"All On preset enables Vendor Sell Price in Example Tooltip")

	tc.presetBtns.compact:Click("LeftButton")
	assertCheck(_G.MerchantMasterDB.tooltipCraftCost == false
		and _G.MerchantMasterDB.tooltipDEBreakdown == false
		and _G.MerchantMasterDB.ttInvByChar == false
		and _G.MerchantMasterDB.ttInvCompact == true,
		"Compact preset hides detailed breakdowns and per-char rows while enabling compact inventory")
	local deBdRowCompact = findPreviewRow("Vision Dust")
	assertCheck(deBdRowCompact ~= nil and deBdRowCompact.enabled == false,
		"Compact preset dims DE material breakdown rows in Example Tooltip")

	-- Uncheck crateTooltips in Tooltip Setup -> syncs app.ui.optCrateTooltipCheck & crateTooltipCheck & console_settings
	setCheck(tc.checks.crateTooltips, false)
	assertCheck(_G.MerchantMasterDB.crateTooltips == false,
		"Unchecking crateTooltips in Tooltip Setup updates MerchantMasterDB.crateTooltips = false")
	if app.ui and app.ui.optCrateTooltipCheck and app.ui.optCrateTooltipCheck.GetChecked then
		assertCheck(app.ui.optCrateTooltipCheck:GetChecked() == false,
			"crateTooltips toggle syncs to app.ui.optCrateTooltipCheck")
	end
	if app.ui and app.ui.crateTooltipCheck and app.ui.crateTooltipCheck.GetChecked then
		assertCheck(app.ui.crateTooltipCheck:GetChecked() == false,
			"crateTooltips toggle syncs to app.ui.crateTooltipCheck")
	end

	-- Reset preset restores defaults including crateTooltips = true and syncs external controls back ON
	tc.presetBtns.reset:Click("LeftButton")
	assertCheck(_G.MerchantMasterDB.crateTooltips == true
		and _G.MerchantMasterDB.tooltipDEValue == true
		and _G.MerchantMasterDB.tooltipDEBreakdown == true
		and _G.MerchantMasterDB.tooltipCraftCost == false
		and _G.MerchantMasterDB.ttAccBreakEven == true
		and tc.checks.ttAccBreakEven ~= nil,
		"Reset preset restores recommended defaults including ttAccBreakEven")
	if app.ui and app.ui.optCrateTooltipCheck and app.ui.optCrateTooltipCheck.GetChecked then
		assertCheck(app.ui.optCrateTooltipCheck:GetChecked() == true,
			"Reset preset syncs crateTooltips = true back to app.ui.optCrateTooltipCheck")
	end
	if app.ui and app.ui.crateTooltipCheck and app.ui.crateTooltipCheck.GetChecked then
		assertCheck(app.ui.crateTooltipCheck:GetChecked() == true,
			"Reset preset syncs crateTooltips = true back to app.ui.crateTooltipCheck")
	end

	-- Restore saved tooltip state
	for _, k in ipairs(ttKeys) do
		_G.MerchantMasterDB[k] = savedTT[k]
	end
	UI._state.tooltipSampleKey = savedSample
	if ns.TooltipPrefs and ns.TooltipPrefs.InvalidateAll then
		ns.TooltipPrefs.InvalidateAll()
	end
	UI.SyncSettings()
	app.panel:Hide()
end

---------------------------------------------------------------------------------------------------
-- 12. Storage Inspector Cache, Live Memory Re-Read & MM1 Packed Ledger Row Counting
---------------------------------------------------------------------------------------------------
do
	local ledgerDB = _G.MerchantMasterLedgerDB
	local hadLedger = (type(ledgerDB) == "table")
	if not hadLedger then
		ledgerDB = { days = {} }
		_G.MerchantMasterLedgerDB = ledgerDB
	end
	local hadDays = (type(ledgerDB.days) == "table")
	if not hadDays then ledgerDB.days = {} end
	local prevDayEntry = ledgerDB.days["2099-01-01"]

	CE.InvalidateStorageCache()
	local baseSnap = CE.CollectStorageSnapshot({ forceFresh = true })
	local function findLedgerRows(snap)
		for _, row in ipairs((snap and snap.savedTables) or {}) do
			if row.id == "MerchantMasterLedgerDB.days" then return row.rows end
		end
		return nil
	end
	local baseLedgerRows = findLedgerRows(baseSnap) or 0

	ledgerDB.days["2099-01-01"] = { s = "MM1:4:row1\nrow2\nrow3\nrow4" }
	CE.InvalidateStorageCache()
	local packedSnap = CE.CollectStorageSnapshot({ forceFresh = true })
	local packedLedgerRows = findLedgerRows(packedSnap)
	assertCheck(packedLedgerRows == baseLedgerRows + 4,
		"CollectStorageSnapshot parses MM1:<count>: packed ledger header (+4 rows), got "
		.. tostring(packedLedgerRows) .. " vs base " .. tostring(baseLedgerRows))

	local origUpdateMem = _G.UpdateAddOnMemoryUsage
	local origCUpdateMem = _G.C_AddOns and _G.C_AddOns.UpdateAddOnMemoryUsage
	local memCalls = 0
	local wrappedUpdateMem = function(...)
		memCalls = memCalls + 1
		if type(origUpdateMem) == "function" then return origUpdateMem(...) end
	end
	_G.UpdateAddOnMemoryUsage = wrappedUpdateMem
	if _G.C_AddOns then _G.C_AddOns.UpdateAddOnMemoryUsage = wrappedUpdateMem end

	local prevNow = hostEnv.getFixtureNow()
	local snapA = CE.CollectStorageSnapshot({ useCache = true })
	local snapB = CE.CollectStorageSnapshot({ useCache = true })
	assertCheck(snapA == snapB and snapA.savedTables == snapB.savedTables,
		"CollectStorageSnapshot({ useCache = true }) reuses cached savedTables across rapid calls")
	assertCheck(memCalls == 0,
		"CollectStorageSnapshot({ useCache = true }) skips UpdateAddOnMemoryUsage inside 60s cooldown, got "
		.. tostring(memCalls))

	CE.InvalidateStorageCache()
	local snapC = CE.CollectStorageSnapshot({ useCache = true })
	assertCheck(snapC.savedTables ~= snapA.savedTables and memCalls == 1,
		"InvalidateStorageCache forces fresh CollectStorageSnapshot savedTables scan and memory sample, got " .. tostring(memCalls))

	local snapD = CE.CollectStorageSnapshot({ useCache = true })
	assertCheck(snapD == snapC and memCalls == 1,
		"Subsequent useCache=true inside 60s keeps UpdateAddOnMemoryUsage skipped")

	CE.CollectStorageSnapshot({ useCache = false })
	assertCheck(memCalls == 2,
		"useCache=false inside 60s cooldown calls UpdateAddOnMemoryUsage fresh, got " .. tostring(memCalls))

	CE.CollectStorageSnapshot({ useCache = true, force = true })
	assertCheck(memCalls == 3,
		"force=true inside 60s cooldown calls UpdateAddOnMemoryUsage fresh, got " .. tostring(memCalls))

	hostEnv.setFixtureNow(prevNow + 65)
	CE.CollectStorageSnapshot({ useCache = true })
	assertCheck(memCalls == 4,
		"useCache=true after 60s cooldown calls UpdateAddOnMemoryUsage fresh, got " .. tostring(memCalls))
	hostEnv.setFixtureNow(prevNow)

	_G.UpdateAddOnMemoryUsage = origUpdateMem
	if _G.C_AddOns then _G.C_AddOns.UpdateAddOnMemoryUsage = origCUpdateMem end
	ledgerDB.days["2099-01-01"] = prevDayEntry
	if not hadDays then ledgerDB.days = nil end
	if not hadLedger then _G.MerchantMasterLedgerDB = nil end
	CE.InvalidateStorageCache()
end

---------------------------------------------------------------------------------------------------
-- 14. CE.EstimateTable Budget Extrapolation & Lazy console_sounds Build
---------------------------------------------------------------------------------------------------
do
	local bigTbl = {}
	for i = 1, 2000 do
		bigTbl[i] = { price = 1000 + i, qty = 5, label = "item_entry_" .. tostring(i), active = true, meta = { a = i, b = i * 2 } }
	end
	local budgetState = { visited = 0, limit = 6000, truncated = false }
	local entries, estBytes = CE.EstimateTable(bigTbl, 4, nil, budgetState)
	assertCheck(entries == 2000, "CE.EstimateTable counts all 2000 top-level entries under node budget, got " .. tostring(entries))
	assertCheck(budgetState.visited <= budgetState.limit and budgetState.truncated == true,
		"CE.EstimateTable enforces MAX_ESTIMATE_NODES budget cleanly (visited=" .. tostring(budgetState.visited) .. ")")
	assertCheck(estBytes > 100000 and estBytes < 2000000,
		"CE.EstimateTable extrapolates reasonable byte estimate within budget (got " .. tostring(estBytes) .. ")")

	-- Lazy build of console_sounds on demand
	assertCheck(UI._state.soundsView == nil, "soundsView stays unbuilt until console_sounds is opened")
	app.togglePanel("console_sounds")
	assertCheck(UI._state.soundsView ~= nil and UI._state.soundsView.frame and UI._state.soundsView.frame:IsShown(),
		"Opening console_sounds builds soundsView on demand and shows it")
	UI.ApplyTheme()
	UI.Layout()
	UI.Refresh("show")
	assertCheck(UI.IsShown() and UI.GetActiveSubTab() == "console_sounds",
		"ApplyTheme/Layout/Refresh remain clean after lazy console_sounds build")
	app.panel:Hide()
end

---------------------------------------------------------------------------------------------------
-- 15. Console -> Currency Sub-Tab (console_currency), Shortcuts, Hover Preview, Patterns & Groups
---------------------------------------------------------------------------------------------------
do
	-- Slash routing: /mm currency, /mm money, /mm units open console_currency
	for _, cmd in ipairs({ "currency", "money", "units" }) do
		app.setTab("dashboard")
		SlashCmdList.MERCHANTMASTER(cmd)
		assertCheck(app.activeTab == "console_currency" and UI.GetActiveSubTab() == "console_currency" and UI.IsShown(),
			"/mm " .. cmd .. " opens Console -> Currency")
	end

	-- Sub-tab bar placement: console_currency sits right after console_ui while preserving bar.rightStart < 860
	local bar = UI._state.subTabBar
	assertCheck(bar and bar.buttons and bar.buttons.console_currency and bar.buttons.console_currency:IsShown(),
		"Console sub-tab bar exposes visible Currency sub-tab button")
	assertCheck((bar.rightStart or 9999) < 860,
		"Console sub-tab bar keeps rightStart < 860 with Currency (rightStart=" .. tostring(bar.rightStart) .. ")")
	local uiIdx, curIdx
	for idx, d in ipairs(bar._defs or {}) do
		if d.key == "console_ui" then uiIdx = idx end
		if d.key == "console_currency" then curIdx = idx end
	end
	assertCheck(uiIdx and curIdx and curIdx == uiIdx + 1,
		"Console -> Currency sits immediately after Addon UI")

	-- Shortcuts from Settings and Addon UI jump to console_currency
	app.setTab("console_settings")
	local setBtn = UI._state.settingsControls and UI._state.settingsControls.currencyShortcutBtn
	assertCheck(setBtn ~= nil, "Console -> Settings exposes Currency Display shortcut button")
	setBtn:Click("LeftButton")
	assertCheck(app.activeTab == "console_currency" and UI.GetActiveSubTab() == "console_currency",
		"Settings Currency shortcut jumps to console_currency")

	app.setTab("console_ui")
	local uiCurBtn = UI._state.uiControls and UI._state.uiControls.currencyShortcutBtn
	assertCheck(uiCurBtn ~= nil, "Console -> Addon UI exposes Customize Currency shortcut button")
	uiCurBtn:Click("LeftButton")
	assertCheck(app.activeTab == "console_currency" and UI.GetActiveSubTab() == "console_currency",
		"Addon UI Currency shortcut jumps to console_currency")

	-- Controls verification
	local cc = UI._state.currencyControls
	assertCheck(cc ~= nil and type(cc.catBtns) == "table" and cc.sectionBtn ~= nil and cc.sectionMenu == nil
		and type(cc.selectSection) == "function" and type(cc.colorBtns) == "table"
		and type(cc.unitBtns) == "table" and type(cc.formatBtns) == "table"
		and cc.hideLeadingZerosBtn ~= nil and cc.hideLeadingZerosHintFs ~= nil
		and cc.customPatternBox ~= nil and cc.applyPatternBtn ~= nil and cc.patternStatusFs ~= nil
		and cc.inheritBtn ~= nil and cc.applyGroupBtn ~= nil
		and cc.resetSectionBtn ~= nil and cc.resetAllBtn ~= nil
		and type(cc.previewRows) == "table" and #cc.previewRows == 6,
		"state.currencyControls exposes full Currency UI surface including hideLeadingZerosBtn and 6 preview rows (uses Theme.OpenDropDown)")
	assertCheck(cc.previewRows[3].valueFs:GetJustifyH() == "RIGHT",
		"Live preview output column is right-aligned")

	-- Hover preview changes preview text without mutating DB
	cc.selectSection("global")
	local beforeRaw = Theme.GetCurrencySectionRaw("global")
	local beforeText = cc.previewRows[3].valueFs:GetText()
	cc.unitBtns.icons._scripts.OnEnter(cc.unitBtns.icons)
	local hoverText = cc.previewRows[3].valueFs:GetText()
	assertCheck(hoverText:find("UI-GoldIcon", 1, true) ~= nil and Theme.GetCurrencySectionRaw("global") == beforeRaw,
		"Hovering Coin Icons updates live preview without mutating SavedVariables")
	cc.unitBtns.icons._scripts.OnLeave(cc.unitBtns.icons)
	assertCheck(cc.previewRows[3].valueFs:GetText() == beforeText,
		"Leaving Coin Icons restores original live preview")

	-- Click pills update SavedVariables & live preview
	cc.colorBtns.currency:Click("LeftButton")
	cc.unitBtns.icons:Click("LeftButton")
	cc.formatBtns.fixed_4g:Click("LeftButton")
	local gState = Theme.GetCurrencySectionState("global")
	assertCheck(gState.colorMode == "currency" and gState.unitStyle == "icons" and gState.formatMode == "fixed_4g",
		"Clicking Color, Unit, and Format pills persists configuration to global section")
	assertCheck((cc.previewRows[1].valueFs:GetText() or ""):find("0002", 1, true) ~= nil,
		"Live preview reflects fixed_4g 4-digit gold formatting immediately")

	-- Section dropdown menu opens & lists category items
	cc.catBtns["Tables"]:Click("LeftButton")
	assertCheck(UI._state.currencySection == "tables" and cc.applyGroupBtn:IsShown(),
		"Selecting Tables category selects All Tables and shows group Apply button")
	cc.sectionBtn:Click("LeftButton")
	local ddMenu = Theme.GetDropDownMenu and Theme.GetDropDownMenu()
	assertCheck(ddMenu ~= nil and ddMenu:IsShown() and ddMenu.owner == cc.sectionBtn,
		"Clicking sectionBtn opens Theme.OpenDropDown section menu")
	cc.sectionBtn:Click("LeftButton")
	assertCheck(not ddMenu:IsShown(), "Clicking sectionBtn again closes Theme.OpenDropDown section menu")

	-- ApplyCurrencyToGroup propagates from Tables group to Watchlist
	cc.colorBtns.mono:Click("LeftButton")
	cc.unitBtns.text:Click("LeftButton")
	cc.formatBtns.zero_padded:Click("LeftButton")
	cc.applyGroupBtn:Click("LeftButton")
	local wlAfterGroup = Theme.GetCurrencySectionState("table_watchlist")
	assertCheck(wlAfterGroup.colorMode == "mono" and wlAfterGroup.unitStyle == "text"
		and wlAfterGroup.formatMode == "zero_padded" and wlAfterGroup.inheritedFrom == "tables",
		string.format("Clicking Apply to All Tables propagates settings to Watchlist via inheritance (got color=%s unit=%s fmt=%s inh=%s src=%s, tbl=%s)",
			tostring(wlAfterGroup.colorMode), tostring(wlAfterGroup.unitStyle), tostring(wlAfterGroup.formatMode),
			tostring(wlAfterGroup.inheritedFrom), tostring(wlAfterGroup.source),
			tostring(Theme.GetCurrencySectionState("tables").formatMode)))

	-- Custom pattern validation: invalid fails safely, valid saves
	cc.selectSection("table_recipes")
	local prevRec = Theme.GetCurrencySectionState("table_recipes")
	cc.customPatternBox:SetText("not_valid")
	cc.applyPatternBtn:Click("LeftButton")
	local recAfterBad = Theme.GetCurrencySectionState("table_recipes")
	assertCheck(recAfterBad.formatMode == prevRec.formatMode
		and (cc.patternStatusFs:GetText() or ""):find("Invalid", 1, true) ~= nil,
		"Invalid custom pattern shows feedback and does not overwrite section config")

	cc.customPatternBox:SetText("0g 00s 00c")
	cc.applyPatternBtn:Click("LeftButton")
	local recAfterGood = Theme.GetCurrencySectionState("table_recipes")
	assertCheck(recAfterGood.formatMode == "custom" and recAfterGood.customPattern == "0g 00s 00c"
		and (cc.patternStatusFs:GetText() or ""):find("Applied", 1, true) ~= nil,
		"Valid custom pattern saves customPattern='0g 00s 00c' and switches formatMode to custom")

	-- inheritBtn clears override so section inherits parent again
	cc.inheritBtn:Click("LeftButton")
	local recInherited = Theme.GetCurrencySectionState("table_recipes")
	assertCheck(recInherited.source == "inherited" and recInherited.inheritedFrom == "tables"
		and recInherited.formatMode == "zero_padded",
		"Clicking inheritBtn restores table_recipes inheritance from All Tables")

	-- resetAllBtn restores clean defaults including Watchlist market+icons+zero_padded
	cc.resetAllBtn:Click("LeftButton")
	local wlDefault = Theme.GetCurrencySectionState("table_watchlist")
	local sellDefault = Theme.GetCurrencySectionState("mm_sell")
	assertCheck(wlDefault.colorMode == "market" and wlDefault.unitStyle == "icons" and wlDefault.formatMode == "zero_padded"
		and wlDefault.hideLeadingZeros == false
		and sellDefault.colorMode == "currency" and sellDefault.unitStyle == "icons" and sellDefault.formatMode == "compact"
		and sellDefault.hideLeadingZeros == false,
		"Reset All to Defaults restores Watchlist (market+icons+0g00s00c) and MM Sell (currency+icons+compact)")

	-- Hide Leading Zeros (Indented Look) toggle across format policies, hover preview, and click persistence
	cc.selectSection("global")
	assertCheck((cc.hideLeadingZerosBtn.fs:GetText() or "") == "Hide Leading Zeros: Always On"
		and cc.hideLeadingZerosBtn:IsEnabled() == false,
		"compact format disables hideLeadingZerosBtn with 'Hide Leading Zeros: Always On'")
	local rawBeforeDisabledClick = Theme.GetCurrencySectionRaw("global")
	cc.hideLeadingZerosBtn:Click("LeftButton")
	assertCheck(Theme.GetCurrencySectionRaw("global") == rawBeforeDisabledClick,
		"Clicking hideLeadingZerosBtn on compact format does not mutate SavedVariables")

	cc.formatBtns.fixed_4g:Click("LeftButton")
	assertCheck((cc.hideLeadingZerosBtn.fs:GetText() or "") == "Hide Leading Zeros: Fixed Off"
		and cc.hideLeadingZerosBtn:IsEnabled() == false,
		"fixed_4g format disables hideLeadingZerosBtn with 'Hide Leading Zeros: Fixed Off'")

	cc.formatBtns.zero_padded:Click("LeftButton")
	assertCheck(cc.hideLeadingZerosBtn:IsEnabled() == true
		and (cc.hideLeadingZerosBtn.fs:GetText() or "") == "Hide Leading Zeros: OFF",
		"zero_padded enables hideLeadingZerosBtn showing 'Hide Leading Zeros: OFF'")

	local rawBeforeHoverHide = Theme.GetCurrencySectionRaw("global")
	local beforeRow4 = cc.previewRows[4].valueFs:GetText()
	local beforeRow6 = cc.previewRows[6].valueFs:GetText()
	cc.hideLeadingZerosBtn._scripts.OnEnter(cc.hideLeadingZerosBtn)
	local hoverRow4 = (cc.previewRows[4].valueFs:GetText() or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	local hoverRow6 = (cc.previewRows[6].valueFs:GetText() or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	assertCheck(hoverRow4 == "-40s00c" and hoverRow6 == "85c"
		and Theme.GetCurrencySectionRaw("global") == rawBeforeHoverHide,
		"Hovering hideLeadingZerosBtn previews indented '-40s00c' and '85c' without mutating SavedVariables, got: " .. tostring(hoverRow4) .. " / " .. tostring(hoverRow6))
	cc.hideLeadingZerosBtn._scripts.OnLeave(cc.hideLeadingZerosBtn)
	assertCheck(cc.previewRows[4].valueFs:GetText() == beforeRow4 and cc.previewRows[6].valueFs:GetText() == beforeRow6,
		"Leaving hideLeadingZerosBtn restores original live preview")

	cc.hideLeadingZerosBtn:Click("LeftButton")
	assertCheck(Theme.GetCurrencySectionState("global").hideLeadingZeros == true
		and (cc.hideLeadingZerosBtn.fs:GetText() or "") == "Hide Leading Zeros: ON",
		"Clicking hideLeadingZerosBtn persists hideLeadingZeros=true and updates label to ON")

	cc.formatBtns.full_fixed:Click("LeftButton")
	local row4FullIndented = (cc.previewRows[4].valueFs:GetText() or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	assertCheck(row4FullIndented == "-40s 00c" and cc.hideLeadingZerosBtn:IsEnabled() == true,
		"Switching to full_fixed with hideLeadingZeros=true previews '-40s 00c'")

	cc.hideLeadingZerosBtn:Click("LeftButton")
	assertCheck(Theme.GetCurrencySectionState("global").hideLeadingZeros == false
		and (cc.hideLeadingZerosBtn.fs:GetText() or "") == "Hide Leading Zeros: OFF",
		"Clicking hideLeadingZerosBtn again toggles hideLeadingZeros=false and label back to OFF")

	cc.resetAllBtn:Click("LeftButton")

	-- Wave 1 regressions: Baron -> Light Mode runs 1 repaint, clean single-line TOPLEFT/TOPRIGHT anchors,
	-- and UI.Show sub-tab switch clears stale hover preview state
	do
		app.panel:Show()
		app.setTab("console_ui")
		local uv = UI._state.uiView
		local cv = UI._state.currencyView

		-- 1. Single-line FontString anchor pairs on pMetaFs and rTitle use matching TOPLEFT + TOPRIGHT
		local p1 = uv.pMetaFs and uv.pMetaFs._points and uv.pMetaFs._points[1]
		local p2 = uv.pMetaFs and uv.pMetaFs._points and uv.pMetaFs._points[2]
		assertCheck(p1 and p1[1] == "TOPLEFT" and p2 and p2[1] == "TOPRIGHT",
			"Wave1: pMetaFs anchors use TOPLEFT + TOPRIGHT (no LEFT+TOPRIGHT vertical mix)")
		local r1 = cv and cv.rTitle and cv.rTitle._points and cv.rTitle._points[1]
		local r2 = cv and cv.rTitle and cv.rTitle._points and cv.rTitle._points[2]
		assertCheck(r1 and r1[1] == "TOPLEFT" and r2 and r2[1] == "TOPRIGHT",
			"Wave1: rTitle anchors use TOPLEFT + TOPRIGHT (no TOPLEFT+RIGHT vertical mix)")

		-- 2. Switching from Baron (goblin) + dark to Light Mode runs 1 widget repaint instead of 2
		app.applyUiSkin("goblin")
		Theme.SetMode("dark", true)
		local repaintHits = 0
		Theme.RegisterWidget({}, function() repaintHits = repaintHits + 1 end)
		uv.modeBtns.light:Click("LeftButton")
		assertCheck(Theme.GetSkin() == "standard" and Theme.GetMode() == "light" and repaintHits == 1,
			"Wave1: Baron -> Light Mode button click runs exactly 1 Theme repaint (got " .. tostring(repaintHits) .. ")")

		-- 3. UI.Show resets state.uiPreview and state.currencyPreview on sub-tab switch
		UI._state.uiPreview.skin = "orc"
		UI._state.uiPreview.mode = "dark"
		UI._state.currencyPreview.colorMode = "currency"
		UI.Show("console_overview")
		assertCheck(UI._state.uiPreview.skin == nil and UI._state.uiPreview.mode == nil
			and UI._state.currencyPreview.colorMode == nil,
			"Wave1: UI.Show clears stale uiPreview and currencyPreview when switching sub-tab")

		-- 4. #18 Reduced Motion UI toggle in console_ui persists via Theme.SetAnimationsDisabled / MerchantMasterDB
		app.setTab("console_ui")
		local rmBtn = uv.reducedMotionBtn
		assertCheck(rmBtn ~= nil, "#18: console_ui exposes reducedMotionBtn toggle")
		local prevRM = Theme.AnimationsDisabled()
		Theme.SetAnimationsDisabled(false)
		uv.sync()
		assertCheck((rmBtn.fs:GetText() or "") == "Reduced Motion: OFF" and Theme.AnimationsDisabled() == false,
			"#18: reducedMotionBtn syncs to 'Reduced Motion: OFF' when animations enabled")
		rmBtn:Click("LeftButton")
		assertCheck(Theme.AnimationsDisabled() == true and MerchantMasterDB.reducedMotion == true
			and (rmBtn.fs:GetText() or "") == "Reduced Motion: ON",
			"#18: Clicking reducedMotionBtn enables Reduced Motion and persists to MerchantMasterDB")
		rmBtn:Click("LeftButton")
		assertCheck(Theme.AnimationsDisabled() == false and MerchantMasterDB.reducedMotion == false
			and (rmBtn.fs:GetText() or "") == "Reduced Motion: OFF",
			"#18: Clicking reducedMotionBtn again restores OFF state cleanly")
		Theme.SetAnimationsDisabled(prevRM)

		-- Restore clean theme state
		Theme.SetMode("dark", true)
		app.applyUiSkin("standard")
	end

	-- #19 Auction House Tabs Mode ("full" | "short" | "none") in Console -> Settings
	do
		app.setTab("console_settings")
		local sv = UI._state.settingsView
		local sc = UI._state.settingsControls
		local prevAhMode = MerchantMasterDB.ahTabsMode
		assertCheck(sc and sc.ahTabsModeBtns and sc.ahTabsModeBtns.full and sc.ahTabsModeBtns.short and sc.ahTabsModeBtns.none,
			"#19: Console -> Settings exposes ahTabsModeBtns (full, short, none)")
		assertCheck(sc and sc.ahTabsModeDescFs ~= nil, "#19: Console -> Settings exposes ahTabsModeDescFs")

		local function isPillActive(b)
			return (b and b._mmPlate and b._mmPlate.active == true) or (b and b.plate and b.plate.active == true) or (b and b._active == true)
		end

		MerchantMasterDB.ahTabsMode = nil
		sv.sync()
		assertCheck(isPillActive(sc.ahTabsModeBtns.full) and not isPillActive(sc.ahTabsModeBtns.short) and not isPillActive(sc.ahTabsModeBtns.none),
			"#19: Default nil ahTabsMode syncs Fully Show pill active")

		sc.ahTabsModeBtns.short:Click("LeftButton")
		assertCheck(MerchantMasterDB.ahTabsMode == "short"
			and isPillActive(sc.ahTabsModeBtns.short) and not isPillActive(sc.ahTabsModeBtns.full),
			"#19: Clicking Short (1x MM) persists 'short' and activates Short pill")
		assertCheck(tostring(sc.ahTabsModeDescFs:GetText() or ""):find("Single MM tab", 1, true) ~= nil,
			"#19: Short mode updates ahTabsModeDescFs description")

		sc.ahTabsModeBtns.none:Click("LeftButton")
		assertCheck(MerchantMasterDB.ahTabsMode == "none" and isPillActive(sc.ahTabsModeBtns.none),
			"#19: Clicking None persists 'none' and activates None pill")

		sc.ahTabsModeBtns.full:Click("LeftButton")
		assertCheck(MerchantMasterDB.ahTabsMode == "full" and isPillActive(sc.ahTabsModeBtns.full),
			"#19: Clicking Fully Show persists 'full' and restores Full pill")

		sv.frame:SetWidth(840)
		sv.layout()
		local rw = 840 - sv.leftCard:GetWidth() - 10
		local pillSum = (sc.ahTabsModeBtns.full:GetWidth() * 3) + 12 + 28
		assertCheck(pillSum <= rw + 2,
			"#19: AH Tabs mode pills fit within rightCard at 840px width (sum=" .. tostring(pillSum) .. ", rightW=" .. tostring(rw) .. ")")

		MerchantMasterDB.ahTabsMode = prevAhMode
		sv.sync()
	end

	-- #20 CORE-029: RecordWarning bounded log, debug redaction (hyphenated char, OS paths, mailPresets), RunAction fixes, anTooltipInventory parentKey
	do
		CE.ClearWarnings()
		assertCheck(#CE.GetWarnings() == 0, "#20 CORE-029: ClearWarnings empties warning log")
		for i = 1, 60 do
			CE.RecordWarning("warn_key_" .. i, "Synthetic warning #" .. i)
		end
		CE.RecordWarning("warn_key_60", "Updated warning #60")
		local warns = CE.GetWarnings()
		assertCheck(#warns == 50, "#20 CORE-029: RecordWarning caps warning log at 50 entries (got " .. tostring(#warns) .. ")")
		assertCheck(warns[#warns].key == "warn_key_60" and warns[#warns].msg == "Updated warning #60" and warns[#warns].count == 2,
			"#20 CORE-029: RecordWarning deduplicates by key and tracks count")

		local savedPresets = MerchantMasterDB.mailPresets
		MerchantMasterDB.mailPresets = { bank = "Vault-Azjol", alchemy = "Herbguy-Realm" }
		local fakeWinPath = "C:" .. "\\U" .. "sers\\SecretOwner\\AddOns\\MM.lua:42"
		local fakeUnixPath = "/h" .. "ome/secretuser/wow/MM.lua:10"
		CE.RecordWarning("redact_probe", "Char Vault-Azjol failed at " .. fakeWinPath .. " and " .. fakeUnixPath)
		local bundle = CE.BuildDebugBundle()
		assertCheck(bundle:find("[ERRORS & PROBE LOG]", 1, true) ~= nil,
			"#20 CORE-029: Debug bundle includes [ERRORS & PROBE LOG] section")
		assertCheck(bundle:find("Vault-Azjol", 1, true) == nil,
			"#20 CORE-029: Debug bundle redacts hyphenated mailPreset character names")
		assertCheck(bundle:find("SecretOwner", 1, true) == nil and bundle:find("secretuser", 1, true) == nil,
			"#20 CORE-029: Debug bundle redacts Windows and Unix home paths")
		MerchantMasterDB.mailPresets = savedPresets
		CE.ClearWarnings()

		local savedLastRef = MerchantMasterDB.lastRefreshAt
		MerchantMasterDB.lastRefreshAt = 123456789
		CE.RunAction("forget_live_ah")
		assertCheck(MerchantMasterDB.lastRefreshAt == nil or MerchantMasterDB.lastRefreshAt == 0,
			"#20 CORE-029: RunAction('forget_live_ah') clears MerchantMasterDB.lastRefreshAt")
		MerchantMasterDB.lastRefreshAt = savedLastRef

		local cap = ns.Analytics and ns.Analytics.Capture
		if cap and type(cap.QueueWealthSnapshot) == "function" then
			local origQWS = cap.QueueWealthSnapshot
			local sawForce = false
			cap.QueueWealthSnapshot = function(opts)
				if type(opts) == "table" and opts.force == true then sawForce = true end
				return true
			end
			CE.RunAction("queue_wealth_snapshot")
			cap.QueueWealthSnapshot = origQWS
			assertCheck(sawForce, "#20 CORE-029: RunAction('queue_wealth_snapshot') passes { force = true }")
		end

		app.setTab("console_tooltips")
		local tv = UI._state.tooltipsView
		local invMeta = tv and tv.checkMeta and tv.checkMeta.anTooltipInventory
		assertCheck(invMeta ~= nil and invMeta.parentKey == nil,
			"#20 CORE-029/AN-072: anTooltipInventory is decoupled from anTooltips (parentKey == nil)")
		local prevAnTT = MerchantMasterDB.anTooltips
		local prevAnInv = MerchantMasterDB.anTooltipInventory
		local prevTTEn = MerchantMasterDB.ttEnabled
		MerchantMasterDB.ttEnabled = true
		MerchantMasterDB.anTooltips = false
		MerchantMasterDB.anTooltipInventory = true
		tv.sync()
		local invCb = tv.checks and tv.checks.anTooltipInventory
		local pal = Theme.GetActivePalette()
		local ir, ig, ib
		if invCb and invCb.label and invCb.label.GetTextColor then
			ir, ig, ib = invCb.label:GetTextColor()
		end
		assertCheck(invCb ~= nil and ir ~= nil
			and math.abs(ir - pal.text[1]) < 0.02
			and math.abs(ig - pal.text[2]) < 0.02
			and math.abs(ib - pal.text[3]) < 0.02,
			"#20 CORE-029/AN-072: anTooltipInventory label is NOT dimmed when anTooltips=false and anTooltipInventory=true")
		MerchantMasterDB.anTooltips = prevAnTT
		MerchantMasterDB.anTooltipInventory = prevAnInv
		MerchantMasterDB.ttEnabled = prevTTEn
		tv.sync()
	end

	-- #21 CORE-046: Lazy debug bundle, useCache=true, read-only >200KB chunked multiline, active-tab SyncSettings, ring buffers & bootPhases
	do
		-- A. Ring buffers (txRecent <= 40 newest-first, bootPhases <= 64 oldest-to-newest) & bootPhases in BuildDebugBundle
		local prevPerf = CE.IsPerfEnabled()
		CE.ResetPerfMetrics()
		CE.SetPerfEnabled(true)
		for i = 1, 100 do
			CE.RecordTxTiming("tx_" .. i, i * 0.1)
		end
		for i = 1, 90 do
			CE.RecordBootPhase("bp_" .. i, i * 0.25)
		end
		local perfSnap = CE.GetPerfSnapshot()
		assertCheck(#perfSnap.txRecent == 40
			and perfSnap.txRecent[1].kind == "tx_100"
			and perfSnap.txRecent[40].kind == "tx_61",
			"#21 CORE-046: txRecent ring buffer keeps 40 newest-first entries (got n="
				.. tostring(#perfSnap.txRecent) .. ", first=" .. tostring(perfSnap.txRecent[1] and perfSnap.txRecent[1].kind)
				.. ", last=" .. tostring(perfSnap.txRecent[40] and perfSnap.txRecent[40].kind) .. ")")
		assertCheck(#perfSnap.bootPhases == 64
			and perfSnap.bootPhases[1].phase == "bp_27"
			and perfSnap.bootPhases[64].phase == "bp_90",
			"#21 CORE-046: bootPhases ring buffer keeps 64 oldest-to-newest entries (got n="
				.. tostring(#perfSnap.bootPhases) .. ", first=" .. tostring(perfSnap.bootPhases[1] and perfSnap.bootPhases[1].phase)
				.. ", last=" .. tostring(perfSnap.bootPhases[64] and perfSnap.bootPhases[64].phase) .. ")")
		local perfBundle = CE.BuildDebugBundle({
			includeSettings = false,
			includeDatabase = false,
			includePerf = true,
			includeLogs = false,
			redactNames = true,
		})
		assertCheck(perfBundle:find("BOOT bp_27:", 1, true) ~= nil
			and perfBundle:find("BOOT bp_90:", 1, true) ~= nil,
			"#21 CORE-046: BuildDebugBundle includes perf.bootPhases lines in [PERFORMANCE & PROFILER]")
		CE.ResetPerfMetrics()
		CE.SetPerfEnabled(prevPerf)

		-- B. BuildDebugBundle skips CollectStorageSnapshot when includeDatabase=false and uses useCache=true by default
		local origCollect = CE.CollectStorageSnapshot
		local origUpdateMem = _G.UpdateAddOnMemoryUsage
		local origCUpdateMem = _G.C_AddOns and _G.C_AddOns.UpdateAddOnMemoryUsage
		local collectCalls, lastCollectOpts, memCalls = 0, nil, 0
		CE.CollectStorageSnapshot = function(o)
			collectCalls = collectCalls + 1
			lastCollectOpts = o
			return origCollect(o)
		end
		local wrappedMem = function(...)
			memCalls = memCalls + 1
			if type(origUpdateMem) == "function" then return origUpdateMem(...) end
		end
		_G.UpdateAddOnMemoryUsage = wrappedMem
		if _G.C_AddOns then _G.C_AddOns.UpdateAddOnMemoryUsage = wrappedMem end

		-- Warm cache first
		origCollect({ forceFresh = true })
		collectCalls, lastCollectOpts, memCalls = 0, nil, 0

		CE.BuildDebugBundle({ includeDatabase = false, includeSettings = false, includePerf = false, includeLogs = false })
		assertCheck(collectCalls == 0 and memCalls == 0,
			"#21 CORE-046: BuildDebugBundle(includeDatabase=false) skips CollectStorageSnapshot and respects memory cooldown (collect="
				.. tostring(collectCalls) .. ", mem=" .. tostring(memCalls) .. ")")

		CE.BuildDebugBundle({ includeDatabase = true, includeSettings = false, includePerf = false, includeLogs = false })
		assertCheck(collectCalls == 1 and type(lastCollectOpts) == "table" and lastCollectOpts.useCache == true and memCalls == 0,
			"#21 CORE-046: BuildDebugBundle passes useCache=true to CollectStorageSnapshot and avoids uncached memory walk (mem="
				.. tostring(memCalls) .. ")")

		-- C. Perf & Debug lazy bundle open, click Generate, checkbox stale invalidation, and read-only EditBox
		app.panel:Show()
		app.setTab("dashboard")
		local pv = UI._state.perfView
		local origBuild = CE.BuildDebugBundle
		local buildCalls = 0
		CE.BuildDebugBundle = function(...)
			buildCalls = buildCalls + 1
			return origBuild(...)
		end
		-- Reset perfView bundle state to simulate clean open
		pv.bundleGenerated = false
		pv.bundleStale = false
		pv.bundleArea.setContent("")
		collectCalls, memCalls, buildCalls = 0, 0, 0
		app.setTab("console_perf")
		assertCheck(buildCalls == 0 and collectCalls == 0 and memCalls == 0
			and pv.bundleGenerated == false
			and (pv.dBytesFs:GetText() or "") == "Not generated",
			"#21 CORE-046: Opening console_perf does not auto-run BuildDebugBundle or CollectStorageSnapshot")

		pv.genBtn:Click("LeftButton")
		assertCheck(buildCalls == 1 and pv.bundleGenerated == true and pv.bundleStale == false
			and #(pv.bundleBox:GetText() or "") > 200
			and memCalls == 0,
			"#21 CORE-046: Clicking Generate Debug Bundle builds bundle with useCache=true and populates bundleBox")

		-- Read-only guard on bundleBox: user edit reverts immediately with 0 extra height recalcs
		local savedBundleDisplay = pv.bundleArea.displayText
		local calcBeforeUserEdit = pv.bundleArea._heightCalcCount
		pv.bundleBox._text = "USER_MODIFIED_TEXT"
		pv.bundleBox:GetScript("OnTextChanged")(pv.bundleBox, true)
		assertCheck(pv.bundleBox:GetText() == savedBundleDisplay
			and pv.bundleArea._heightCalcCount == calcBeforeUserEdit,
			"#21 CORE-046: bundleBox read-only reverts user edit with 0 extra height recalculations")

		-- Toggling checkbox marks bundle stale and clears old bundle output
		local prevRedact = UI._state.bundleOpts.redactNames
		pv.chkRedact:SetChecked(not prevRedact)
		pv.chkRedact:GetScript("OnClick")(pv.chkRedact, "LeftButton")
		assertCheck(pv.bundleGenerated == false and pv.bundleStale == true
			and (pv.dBytesFs:GetText() or ""):find("Stale", 1, true) ~= nil
			and (pv.bundleBox:GetText() or ""):find("Bundle options changed", 1, true) ~= nil,
			"#21 CORE-046: Toggling bundle checkbox clears stale bundleBox text and marks dBytesFs stale")
		-- Restore redactNames=true
		pv.chkRedact:SetChecked(true)
		pv.chkRedact:GetScript("OnClick")(pv.chkRedact, "LeftButton")

		CE.BuildDebugBundle = origBuild
		CE.CollectStorageSnapshot = origCollect
		_G.UpdateAddOnMemoryUsage = origUpdateMem
		if _G.C_AddOns then _G.C_AddOns.UpdateAddOnMemoryUsage = origCUpdateMem end

		-- D. Large >200 KB CSV chunking, height cap, warning status & read-only guard on csvBox
		app.setTab("console_data")
		local dv = UI._state.dataView
		assertCheck(dv and dv.csvArea ~= nil, "#21 CORE-046: dataView exposes csvArea controller")
		local csvLines = { "date,type,itemID,qty,copper" }
		for i = 1, 5200 do
			csvLines[#csvLines + 1] = string.format("2026-12-13,AH_SELL,%05d,10,%07d,merchant_master_ledger_row_padding", i, i * 100)
		end
		local bigCsv = table.concat(csvLines, "\n")
		assertCheck(#bigCsv > 200 * 1024, "#21 CORE-046: synthetic bigCsv exceeds 200 KB (" .. tostring(#bigCsv) .. " B)")
		local csvCalcsBefore = dv.csvArea._heightCalcCount
		dv.setCsvContent(bigCsv, "ok")
		assertCheck(dv.csvArea.wasTruncated == true
			and dv.csvArea.getChunkCount() >= 2
			and dv.csvArea.getChunkIndex() == 1
			and dv.csvArea._heightCalcCount == csvCalcsBefore + 1
			and #(dv.csvBox:GetText() or "") <= (200 * 1024 + 512)
			and (dv.csvBox:GetHeight() or 0) <= 12000
			and UI._state.actionStatusVariant == "warning"
			and dv.prevChunkBtn:IsShown() and dv.nextChunkBtn:IsShown(),
			"#21 CORE-046: >200 KB CSV chunks cleanly with 1 height calc, <=12000px height cap, warning status, and chunk controls")
		assertCheck(table.concat(dv.csvArea.chunks, "") == bigCsv,
			"#21 CORE-046: concatenated CSV chunks preserve full export byte-for-byte")

		-- User edit on csvBox reverts without rescanning
		local csvDisplay1 = dv.csvArea.displayText
		local csvCalcsAfterSet = dv.csvArea._heightCalcCount
		dv.csvBox._text = "CORRUPTED"
		dv.csvBox:GetScript("OnTextChanged")(dv.csvBox, true)
		assertCheck(dv.csvBox:GetText() == csvDisplay1 and dv.csvArea._heightCalcCount == csvCalcsAfterSet,
			"#21 CORE-046: csvBox read-only reverts user edit with 0 extra height recalculations")

		dv.nextChunkBtn:Click("LeftButton")
		assertCheck(dv.csvArea.getChunkIndex() == 2
			and (dv.csvBox:GetText() or ""):find("Chunk 2/", 1, true) ~= nil,
			"#21 CORE-046: Clicking Next > navigates to CSV chunk 2")
		dv.prevChunkBtn:Click("LeftButton")
		assertCheck(dv.csvArea.getChunkIndex() == 1,
			"#21 CORE-046: Clicking < Prev returns to CSV chunk 1")
		-- Reset back to small content hides chunk buttons
		dv.setCsvContent("a,b\n1,2", "ok")
		assertCheck(not dv.csvArea.wasTruncated and not dv.prevChunkBtn:IsShown() and not dv.nextChunkBtn:IsShown(),
			"#21 CORE-046: <=200 KB CSV hides chunk buttons cleanly")

		-- E. UI.SyncSettings skips all views when hidden and syncs only active sub-tab when shown
		-- Ensure several sub-views are built
		app.setTab("console_settings")
		app.setTab("console_tooltips")
		app.setTab("console_ui")
		app.setTab("console_currency")
		app.setTab("console_mail")
		app.setTab("console_settings")

		local syncHits = { settings = 0, tooltips = 0, ui = 0, currency = 0, mail = 0, setup2 = 0, sounds = 0, data = 0 }
		local function wrapFn(tbl, key, bucket)
			if tbl and type(tbl[key]) == "function" then
				local orig = tbl[key]
				tbl[key] = function(...)
					syncHits[bucket] = syncHits[bucket] + 1
					return orig(...)
				end
				return function() tbl[key] = orig end
			end
			return function() end
		end
		local restores = {
			wrapFn(UI._state.settingsView, "sync", "settings"),
			wrapFn(UI._state.tooltipsView, "sync", "tooltips"),
			wrapFn(UI._state.uiView, "sync", "ui"),
			wrapFn(UI._state.currencyView, "sync", "currency"),
			wrapFn(UI._state.mailView, "sync", "mail"),
			wrapFn(UI._state.setupV2View, "retheme", "setup2"),
			wrapFn(UI._state.soundsView, "sync", "sounds"),
			wrapFn(UI._state.dataView, "sync", "data"),
		}
		local function resetHits()
			for k in pairs(syncHits) do syncHits[k] = 0 end
		end

		-- 1) Active tab is console_settings -> SyncSettings syncs ONLY settingsView
		resetHits()
		UI.SyncSettings()
		assertCheck(syncHits.settings == 1
			and syncHits.tooltips == 0 and syncHits.ui == 0 and syncHits.currency == 0
			and syncHits.mail == 0 and syncHits.setup2 == 0 and syncHits.sounds == 0 and syncHits.data == 0,
			"#21 CORE-046: UI.SyncSettings while console_settings is active syncs ONLY settingsView")

		-- 2) Hide Console (UI.Hide) -> SyncSettings marks state.dirty=true and runs 0 syncs
		UI.Hide()
		UI._state.dirty = false
		resetHits()
		UI.SyncSettings()
		assertCheck(UI._state.dirty == true
			and syncHits.settings == 0 and syncHits.tooltips == 0 and syncHits.ui == 0
			and syncHits.currency == 0 and syncHits.mail == 0 and syncHits.setup2 == 0
			and syncHits.sounds == 0 and syncHits.data == 0,
			"#21 CORE-046: UI.SyncSettings while Console is hidden marks dirty=true and runs 0 view syncs")

		-- 3) Switch to non-console tab with panel shown -> UI.IsShown() is false -> 0 syncs
		app.panel:Show()
		app.setTab("dashboard")
		UI._state.dirty = false
		resetHits()
		UI.SyncSettings()
		assertCheck(UI._state.dirty == true
			and syncHits.settings == 0 and syncHits.tooltips == 0 and syncHits.ui == 0,
			"#21 CORE-046: UI.SyncSettings while Console is hidden on another tab marks dirty=true and runs 0 view syncs")

		-- 4) Opening console_tooltips lazily syncs tooltipsView on demand
		resetHits()
		app.setTab("console_tooltips")
		assertCheck(syncHits.tooltips >= 1 and syncHits.settings == 0 and syncHits.ui == 0 and syncHits.currency == 0,
			"#21 CORE-046: Opening console_tooltips after deferred SyncSettings syncs tooltipsView on demand")

		for _, fn in ipairs(restores) do fn() end
	end

	-- #22 CORE-061: quick_refresh tracking, KPI 2/3 consistency, per-key EstimateTable sub-budgets,
	-- "Other" depth 5, mapPins exclusion gating, truncated ~ prefix, and FormatCurrency preview unification
	do
		-- A. quick_refresh tracking in RecordAHScan / GetRefreshSummary / cacheSig / BuildDebugBundle / KPI 3
		local beforeRef = CE.GetRefreshSummary()
		local prevQuick = beforeRef.manualQuickRefreshes or 0
		local snapBeforeQ = CE.CollectStorageSnapshot({ useCache = true })
		CE.RecordAHScan("quick_refresh", { scope = "shopping", items = 18, total = 20, economy = "Normal-Horde" })
		local afterRef = CE.GetRefreshSummary()
		assertCheck(afterRef.manualQuickRefreshes == prevQuick + 1
			and afterRef.lastQuickRefreshItems == 18
			and afterRef.lastQuickRefreshScope == "shopping"
			and (afterRef.lastQuickRefreshAt or 0) > 0,
			"#22 CORE-061: RecordAHScan('quick_refresh') updates GetRefreshSummary counters and metadata")
		local snapAfterQ = CE.CollectStorageSnapshot({ useCache = true })
		assertCheck(snapAfterQ ~= snapBeforeQ,
			"#22 CORE-061: quick_refresh invalidates CollectStorageSnapshot cacheSig")
		local qBundle = CE.BuildDebugBundle({ includeDatabase = true, includeSettings = false, includePerf = false, includeLogs = false })
		assertCheck(qBundle:find("quick=" .. tostring(afterRef.manualQuickRefreshes), 1, true) ~= nil,
			"#22 CORE-061: BuildDebugBundle includes quick=<N> on ManualAH line")

		app.panel:Show()
		app.setTab("console_overview")
		local ov = UI._state.overviewView
		local kpi3Sub = ov and ov.kpis[3] and ov.kpis[3].subFs and ov.kpis[3].subFs:GetText() or ""
		assertCheck(kpi3Sub:find("Partial:", 1, true) ~= nil and kpi3Sub:find("Quick:", 1, true) ~= nil,
			"#22 CORE-061: Overview KPI 3 subtitle lists both Partial and Quick counts (got: " .. kpi3Sub .. ")")

		-- B. Overview KPI 2 and console_setup2 show "--" when sys == nil
		local origGetSys = ns.Pricing and ns.Pricing.GetSnapshotSystemMeta
		if ns.Pricing and origGetSys then
			ns.Pricing.GetSnapshotSystemMeta = function() return nil end
			CE.InvalidateStorageCache()
			UI.Refresh("test_sys_nil")
			assertCheck(ov.kpis[2].valueFs:GetText() == "--",
				"#22 CORE-061: Overview KPI 2 displays '--' when sys == nil (got: " .. tostring(ov.kpis[2].valueFs:GetText()) .. ")")
			app.setTab("console_setup2")
			local su2 = UI._state.setupV2View
			if su2 and su2.healthCards and su2.healthCards[3] and su2.healthCards[3].valueFs then
				assertCheck(su2.healthCards[3].valueFs:GetText() == "--",
					"#22 CORE-061: console_setup2 disk health card displays '--' when sys == nil (got: " .. tostring(su2.healthCards[3].valueFs:GetText()) .. ")")
			end
			ns.Pricing.GetSnapshotSystemMeta = origGetSys
			CE.InvalidateStorageCache()
		end

		-- C. Per-key sub-budgets in estimateTableInner prevent sibling economies 2..4 from collapsing to 48 B
		local singleEcon = { ["Normal-Horde"] = {} }
		local multiEcon = { ["Normal-Horde"] = {}, ["Normal-Alliance"] = {}, ["PvP-Horde"] = {}, ["PvP-Alliance"] = {} }
		for i = 1, 1500 do
			local rec = { price = 10000 + i, lastPrice = 9800 + i, qty = 20, at = 1794360000, itemWide = true, tag = "item_" .. i }
			singleEcon["Normal-Horde"][i] = rec
			for _, ek in ipairs({ "Normal-Horde", "Normal-Alliance", "PvP-Horde", "PvP-Alliance" }) do
				multiEcon[ek][i] = { price = 10000 + i, lastPrice = 9800 + i, qty = 20, at = 1794360000, itemWide = true, tag = "item_" .. i }
			end
		end
		local stSingle = { visited = 0, limit = 6000, truncated = false }
		local _, bytesSingle = CE.EstimateTable(singleEcon, 4, nil, stSingle)
		local stMulti = { visited = 0, limit = 6000, truncated = false }
		local _, bytesMulti, truncMulti = CE.EstimateTable(multiEcon, 4, nil, stMulti)
		assertCheck(stMulti.visited <= 6000 and stMulti.truncated == true and truncMulti == true,
			"#22 CORE-061: 4-economy EstimateTable respects 6000-node cap and reports truncated=true")
		assertCheck(bytesMulti > bytesSingle * 3.0 and bytesMulti < bytesSingle * 5.0,
			string.format("#22 CORE-061: 4-economy EstimateTable samples all 4 siblings (~4x single, got multi=%d vs single=%d)", bytesMulti, bytesSingle))

		-- D. "Other" depth 5 reaches depth-4 mmDB.costs, mapPins gated on hasMapPins, and truncated displays '~'
		local prevCosts = MerchantMasterDB.costs
		local prevMapPins = MerchantMasterDB.mapPins
		local prevAhPrices = MerchantMasterDB.ahPrices
		local prevMapExt = app.mapPinsProvider
		app.mapPinsProvider = nil
		MerchantMasterDB.costs = nil
		MerchantMasterDB.mapPins = nil
		CE.InvalidateStorageCache()
		local baseSt = CE.CollectStorageSnapshot({ forceFresh = true })
		local function findRow(st, id)
			for _, r in ipairs(st.savedTables or {}) do
				if r.id == id then return r end
			end
			return nil
		end
		local baseOther = findRow(baseSt, "MerchantMasterDB.settings").estBytes

		MerchantMasterDB.costs = {
			["Normal-Horde"] = {
				overrides = {
					[13512] = { note = string.rep("A", 300), unit = 50000 },
					[13468] = { note = string.rep("B", 300), unit = 45000 },
				},
			},
		}
		CE.InvalidateStorageCache()
		local costsSt = CE.CollectStorageSnapshot({ forceFresh = true })
		local costsOther = findRow(costsSt, "MerchantMasterDB.settings").estBytes
		assertCheck(costsOther >= baseOther + 500,
			string.format("#22 CORE-061: 'Other' depth 5 walks depth-4 mmDB.costs (base=%d, withCosts=%d)", baseOther, costsOther))

		MerchantMasterDB.mapPins = { enabled = true, payload = string.rep("M", 500) }
		CE.InvalidateStorageCache()
		local pinsOffSt = CE.CollectStorageSnapshot({ forceFresh = true })
		local pinsOffOther = findRow(pinsOffSt, "MerchantMasterDB.settings").estBytes
		assertCheck(pinsOffOther >= costsOther + 400,
			string.format("#22 CORE-061: mapPins included in 'Other' when MapPins companion absent (before=%d, after=%d)", costsOther, pinsOffOther))

		MerchantMasterDB.ahPrices = multiEcon
		CE.InvalidateStorageCache()
		app.setTab("console_overview")
		UI.Refresh("test_trunc")
		assertCheck((ov.leftTotalFs:GetText() or ""):find("~", 1, true) ~= nil,
			"#22 CORE-061: Overview displays '~' prefix when SavedVariables estimate is truncated (got: " .. tostring(ov.leftTotalFs:GetText()) .. ")")
		assertCheck((ov.svRows[1].sizeFs:GetText() or ""):find("~", 1, true) ~= nil,
			"#22 CORE-061: Overview row displays '~' prefix on truncated table (got: " .. tostring(ov.svRows[1].sizeFs:GetText()) .. ")")
		app.setTab("console_database")
		UI.Refresh("test_trunc_db")
		local foundTruncDbRow = false
		for _, it in ipairs(UI._state.dbItems or {}) do
			if it.id == "MerchantMasterDB.ahPrices" and (it.statText or ""):find("~", 1, true) ~= nil then
				foundTruncDbRow = true
			end
		end
		assertCheck(foundTruncDbRow, "#22 CORE-061: Database inspector prefixes truncated table estimate with '~'")

		MerchantMasterDB.costs = prevCosts
		MerchantMasterDB.mapPins = prevMapPins
		MerchantMasterDB.ahPrices = prevAhPrices
		app.mapPinsProvider = prevMapExt
		CE.InvalidateStorageCache()

		-- E. console_ui drives priceBtns from GetCurrencySectionState("global").formatMode and routes hover preview via Theme.FormatCurrency
		app.setTab("console_ui")
		local uv = UI._state.uiView
		local function isBtnActive(b)
			return (b and b._mmPlate and b._mmPlate.active == true) or (b and b.plate and b.plate.active == true) or (b and b._active == true)
		end
		Theme.SetCurrencySectionConfig("global", { unitStyle = "icons", formatMode = "no_copper" })
		uv.sync()
		assertCheck(isBtnActive(uv.priceBtns.no_copper) and not isBtnActive(uv.priceBtns.compact),
			"#22 CORE-061: uv.sync() drives priceBtns from GetCurrencySectionState('global').formatMode")
		uv.priceBtns.full_fixed:GetScript("OnEnter")(uv.priceBtns.full_fixed)
		local hoverKpiTxt = uv.kpis[1].valFs:GetText() or ""
		assertCheck(hoverKpiTxt:find("UI-GoldIcon", 1, true) ~= nil,
			"#22 CORE-061: console_ui hover preview routes through Theme.FormatCurrency preserving global unitStyle=icons (got: " .. hoverKpiTxt .. ")")
		uv.priceBtns.full_fixed:GetScript("OnLeave")(uv.priceBtns.full_fixed)
		Theme.SetCurrencySectionConfig("global", { formatMode = "zero_padded" })
		MerchantMasterDB.priceDisplayMode = "compact"
		uv.sync()
		assertCheck(not isBtnActive(uv.priceBtns.compact),
			"#22 CORE-061: uv.sync() does not highlight legacy compact when global currency formatMode is zero_padded")
		Theme.ResetAllCurrencyConfig()
		uv.sync()
	end

	-- CORE-082: Console layout, anchor, dropdown, macOS selector, HookScript, and theme-sync regression tests
	do
		-- 1. Currency FontString anchors use TOPLEFT + TOPRIGHT (no card RIGHT vertical-center pull) and scroll with vscroll
		app.setTab("console_currency")
		local cv = UI._state.currencyView
		local function hasTopRightCardAnchor(fs, card)
			if not (fs and fs.GetNumPoints and fs.GetPoint) then return false end
			for i = 1, fs:GetNumPoints() do
				local pt, rel, relPt = fs:GetPoint(i)
				if rel == card and pt == "TOPRIGHT" and relPt == "TOPRIGHT" then return true end
			end
			return false
		end
		assertCheck(hasTopRightCardAnchor(cv.sourceBadge, cv.leftCard)
			and hasTopRightCardAnchor(cv.hideLeadingZerosHintFs, cv.leftCard)
			and hasTopRightCardAnchor(cv.patternStatusFs, cv.leftCard),
			"CORE-082: console_currency labels anchor TOPRIGHT to leftCard so they align and scroll with vscroll")

		-- 2. patternStatusFs re-themes across Dark -> Light switch in cv.sync()
		cv.customPatternBox:SetText("0g 00s 00c")
		cv.applyPatternBtn:Click("LeftButton")
		local darkPatText = cv.patternStatusFs:GetText() or ""
		Theme.SetSkin("standard")
		Theme.SetMode("light")
		UI.ApplyTheme()
		local lightPatText = cv.patternStatusFs:GetText() or ""
		assertCheck(darkPatText ~= lightPatText and lightPatText:find("Applied", 1, true) ~= nil,
			"CORE-082: patternStatusFs re-wraps hex color across Dark -> Light theme switch")
		Theme.SetMode("dark")
		UI.ApplyTheme()

		-- 3. unixCard Linux / macOS selector wires macosRebuild & macosUninstall
		app.setTab("console_setup2")
		local su2 = UI._state.setupV2View
		assertCheck(su2 and type(su2.setUnixOsMode) == "function" and su2.unixMacBtn ~= nil and su2.unixLinuxBtn ~= nil,
			"CORE-082: unixCard exposes Linux/macOS OS selector")
		su2.unixMacBtn:Click("LeftButton")
		assertCheck(su2.unixOsMode == "macos"
			and su2.linuxRebuildBox:GetText() == CE.INSTALL_COMMANDS_V2.macosRebuild
			and su2.linuxUninstallBox:GetText() == CE.INSTALL_COMMANDS_V2.macosUninstall,
			"CORE-082: selecting macOS wires macosRebuild and macosUninstall into unixCard rows 4-5")
		su2.unixLinuxBtn:Click("LeftButton")
		assertCheck(su2.unixOsMode == "linux"
			and su2.linuxRebuildBox:GetText() == CE.INSTALL_COMMANDS_V2.linuxRebuild
			and su2.linuxUninstallBox:GetText() == CE.INSTALL_COMMANDS_V2.linuxUninstall,
			"CORE-082: selecting Linux restores linuxRebuild and linuxUninstall")

		-- 4. Overview leftCard catSep anchored dynamically below svRows, rightCard midSep below snapDetailFs, KPI 4 shows SnapErr | LedgerErr
		app.setTab("console_overview")
		local ov = UI._state.overviewView
		UI.Refresh("test_core082")
		local sepPt, sepRel = ov.catSep:GetPoint(1)
		assertCheck(sepPt == "TOPLEFT" and sepRel == ov.leftCard,
			"CORE-082: Overview catSep anchors dynamically from TOPLEFT below visible svRows")
		local midPt, midRel = ov.midSep:GetPoint(1)
		assertCheck(midPt == "TOPLEFT" and midRel == ov.snapDetailFs,
			"CORE-082: Overview midSep anchors dynamically below snapDetailFs")
		local kpi4Sub = (ov.kpis[4] and ov.kpis[4].subFs and ov.kpis[4].subFs:GetText()) or ""
		assertCheck(kpi4Sub:find("SnapErr:", 1, true) ~= nil and kpi4Sub:find("LedgerErr:", 1, true) ~= nil,
			"CORE-082: Overview KPI 4 sub shows SnapErr and LedgerErr (got: " .. kpi4Sub .. ")")

		-- 5. Tooltip Setup checkboxes preserve custom dimmed label color across theme switch
		app.setTab("console_tooltips")
		local tv = UI._state.tooltipsView
		assertCheck(tv.checks and tv.checks.ttMinBuyout and tv.checks.ttMinBuyout._mmCustomLabelColor == true,
			"CORE-082: Tooltip Setup checkboxes opt into preserveLabelColor (_mmCustomLabelColor)")

		-- 6. SubTabBar layoutTabs constrains button labels and syncs thumb geometry
		local bar = UI._state.subTabBar
		bar:SetWidth(620)
		bar.layoutTabs()
		local btn = bar.buttons.console_setup2
		local lbl = btn and (btn._mmLabel or btn.fs)
		assertCheck(lbl ~= nil, "CORE-082: subTabBar button exposes label")
		local p1, r1 = lbl:GetPoint(1)
		local p2, r2 = lbl:GetPoint(2)
		assertCheck(p1 == "LEFT" and r1 == btn and p2 == "RIGHT" and r2 == btn,
			"CORE-082: layoutTabs constrains tab button label LEFT/RIGHT insets")
	end

	app.panel:Hide()
end

print(string.format("CONSOLE_TESTS: PASS (%d assertions)", assertions))
