-- Snapshot Freshness UI Status Suite: UI_AHRefresh, Status Capsule, and Economy Tooltip (Lua 5.1)
local S = ((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./")
local ns, _, _ = dofile(S .. "host_fixture.lua")
local app = ns.app
local ui = app.ui
local db = MerchantMasterDB
local Theme = ns.Theme

local count = 0
local function check(ok, msg)
	count = count + 1
	if not ok then
		error("SNAPSHOT UI STATUS FAIL [" .. count .. "]: " .. tostring(msg), 2)
	end
end

local function tooltipHas(needle)
	for _, line in ipairs(GameTooltip._lines or {}) do
		if type(line) == "string" and line:find(needle, 1, true) then
			return true
		end
	end
	return false
end

local function near(col, ref)
	return type(col) == "table" and type(ref) == "table"
		and math.abs((col[1] or -1) - (ref[1] or -2)) < 0.02
		and math.abs((col[2] or -1) - (ref[2] or -2)) < 0.02
		and math.abs((col[3] or -1) - (ref[3] or -2)) < 0.02
end

-- Save original state so nothing leaks
local origTime = _G.time
local origPriceSource = db.priceSource
local origEnableLegacy = db.enableLegacyPriceAddons
local origEconomy = db.economy
local origLastRefresh = db.lastRefreshAt
local origTsmLastUpdate = db.tsmLastUpdate
local origAhPrices = db.ahPrices
local origTsmSynced = ns.tsmSyncedEconomies
local origSnapRaw = ns.snapshotRaw
local origSnapParsed = ns.snapshotParsed
local origSnapHeat = ns.snapshotHeatmapCache
local origSnapLoadedAt = ns._snapshotLoadedAt
local origSnapLoadedByEcon = ns._snapshotLoadedAtByEcon
local origSessLoadedAt = ns._sessionLoadedAt
local origLastSnapReload = db._lastSnapshotReload
local origPreferFn = ns.Pricing and ns.Pricing.ShouldPreferSnapshotOverTSM

local nowTs = 1795400000
_G.time = function() return nowTs end

local function resetState(legacyOn)
	db.economy = "auto"
	db.priceSource = "auto"
	db.enableLegacyPriceAddons = legacyOn == true
	db.lastRefreshAt = nil
	db.tsmLastUpdate = nil
	db.ahPrices = {}
	db._lastSnapshotReload = nil
	ns.tsmSyncedEconomies = {}
	ns.snapshotRaw = {}
	ns.snapshotParsed = {}
	ns.snapshotHeatmapCache = {}
	ns._snapshotLoadedAt = nil
	ns._snapshotLoadedAtByEcon = {}
	ns._sessionLoadedAt = nil
	if ns.AHRefresh then ns.AHRefresh._unchangedReloadNotified = nil end
	if ns.Pricing then ns.Pricing.ShouldPreferSnapshotOverTSM = origPreferFn end
	ns.InvalidateEconomyDetectCache()
	ns.InvalidatePriceCache()
end

local function loadMeta(econKey, updatedAt, source, itemCount, heatmapCount, windowDays)
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS(
		"META",
		econKey,
		string.format(
			[[return {v=1,updatedAt=%d,source=%q,windowDays=%d,itemCount=%d,heatmapCount=%d}]],
			updatedAt, source, windowDays or 30, itemCount or 3661, heatmapCount or 1240
		)
	)
end

---------------------------------------------------------------------------------------------------
-- 1. UI_AHRefresh.GetSnapshotFreshness boundaries & labels
---------------------------------------------------------------------------------------------------
do
	local g1 = ns.AHRefresh.GetSnapshotFreshness({ updatedAt = nowTs - 720, source = "blizzard" }, nowTs)
	check(g1.status == "green" and g1.text == "Blizz 12m" and g1.isSnapshot == true,
		"12m blizzard snapshot should be green 'Blizz 12m', got " .. tostring(g1.status) .. " / " .. tostring(g1.text))

	local g2 = ns.AHRefresh.GetSnapshotFreshness({ updatedAt = nowTs - 4499, source = "blizzard+tsm" }, nowTs)
	check(g2.status == "green" and g2.text == "Blizz 74m",
		"4499s (<75m) hybrid snapshot should be green 'Blizz 74m', got " .. tostring(g2.status) .. " / " .. tostring(g2.text))

	local o1 = ns.AHRefresh.GetSnapshotFreshness({ updatedAt = nowTs - 4500, source = "tsm" }, nowTs)
	check(o1.status == "orange" and o1.text == "Snap 75m",
		"4500s (75m) tsm snapshot should be orange 'Snap 75m', got " .. tostring(o1.status) .. " / " .. tostring(o1.text))

	local o2 = ns.AHRefresh.GetSnapshotFreshness({ updatedAt = nowTs - 10800, source = "tsm" }, nowTs)
	check(o2.status == "orange" and o2.text == "Snap 180m",
		"10800s (180m) snapshot should stay orange 'Snap 180m', got " .. tostring(o2.status) .. " / " .. tostring(o2.text))

	local r1 = ns.AHRefresh.GetSnapshotFreshness({ updatedAt = nowTs - 10801, source = "blizzard" }, nowTs)
	check(r1.status == "red" and r1.text == "Blizz 180m",
		"10801s (>180m) snapshot should be red, got " .. tostring(r1.status) .. " / " .. tostring(r1.text))

	local badFuture = ns.AHRefresh.GetSnapshotFreshness({ updatedAt = nowTs + 60, source = "blizzard" }, nowTs)
	check(badFuture.status == "red", "Future snapshot timestamp must be red")
	local badNil = ns.AHRefresh.GetSnapshotFreshness(nil, nowTs)
	check(badNil.status == "red", "Nil snapshot meta must be red")
end

---------------------------------------------------------------------------------------------------
-- 2. UI_AHRefresh controller Update() with & without snapshot loaded
---------------------------------------------------------------------------------------------------
do
	resetState()
	local refresh = ui.winChrome and ui.winChrome.ahRefresh
	check(refresh ~= nil, "winChrome.ahRefresh controller exists")

	-- 2a. No snapshot, no manual scan -> Never scanned (red)
	refresh:Update()
	check(refresh.state.status == "red" and refresh.state.text == "Never scanned" and not refresh.state.isSnapshot,
		"Without snapshot or scan, AHRefresh stays red 'Never scanned', got " .. tostring(refresh.state.text))

	-- 2b. Fresh Blizzard snapshot (12m), no manual scan -> Blizz 12m (green) + tooltip
	loadMeta("Normal-Horde", nowTs - 720, "blizzard", 3661, 1240, 30)
	refresh:Update()
	check(refresh.state.status == "green" and refresh.state.text == "Blizz 12m" and refresh.state.isSnapshot == true,
		"With 12m Blizzard snapshot, AHRefresh should be green 'Blizz 12m', got " .. tostring(refresh.state.status) .. " / " .. tostring(refresh.state.text))
	refresh.button:GetScript("OnEnter")(refresh.button)
	check(tooltipHas("Blizz 12m") and tooltipHas("Last snapshot:"),
		"AHRefresh tooltip should show 'Blizz 12m' and 'Last snapshot:'")
	refresh.button:GetScript("OnLeave")(refresh.button)

	-- 2c. Older manual scan (60m) does NOT beat 12m Blizzard snapshot; tooltip shows both timestamps
	db.ahPrices["Normal-Horde"] = { _scannedAt = nowTs - 3600 }
	refresh:Update()
	check(refresh.state.status == "green" and refresh.state.text == "Blizz 12m" and refresh.state.manualAt == nowTs - 3600,
		"12m snapshot should beat 60m manual scan, got " .. tostring(refresh.state.text))
	refresh.button:GetScript("OnEnter")(refresh.button)
	check(tooltipHas("Last snapshot:") and tooltipHas("Last full scan:"),
		"AHRefresh tooltip should include both snapshot and manual full scan times when older manual scan exists")
	refresh.button:GetScript("OnLeave")(refresh.button)

	-- 2d. Fresher manual Live AH scan (2m) beats 12m Blizzard snapshot + symmetric tooltip shows both timestamps
	db.ahPrices["Normal-Horde"] = { _scannedAt = nowTs - 120 }
	refresh:Update()
	check(refresh.state.status == "green" and refresh.state.text == "Fresh (120s ago)" and not refresh.state.isSnapshot,
		"Fresher 2m manual AH scan must beat 12m snapshot, got " .. tostring(refresh.state.text))
	check(refresh.state.snapAt == nowTs - 720,
		"Manual-fresher refresh.state.snapAt must record snapshot updatedAt, got " .. tostring(refresh.state.snapAt))
	refresh.button:GetScript("OnEnter")(refresh.button)
	check(tooltipHas("Last full scan:") and tooltipHas("Last snapshot:"),
		"Symmetric AHRefresh tooltip must show both 'Last full scan:' and 'Last snapshot:' when manual scan is newer")
	refresh.button:GetScript("OnLeave")(refresh.button)

	-- 2e. Aging TSM snapshot (90m) with no manual scan -> Snap 90m (orange)
	db.ahPrices["Normal-Horde"] = {}
	loadMeta("Normal-Horde", nowTs - 5400, "tsm", 2500, 900, 30)
	refresh:Update()
	check(refresh.state.status == "orange" and refresh.state.text == "Snap 90m",
		"90m TSM snapshot should be orange 'Snap 90m', got " .. tostring(refresh.state.status) .. " / " .. tostring(refresh.state.text))

	-- 2f. Stale Blizzard snapshot (200m) -> Blizz 200m (red)
	loadMeta("Normal-Horde", nowTs - 12000, "blizzard", 3661, 1240, 30)
	refresh:Update()
	check(refresh.state.status == "red" and refresh.state.text == "Blizz 200m",
		"200m Blizzard snapshot should be red 'Blizz 200m', got " .. tostring(refresh.state.status) .. " / " .. tostring(refresh.state.text))
end

---------------------------------------------------------------------------------------------------
-- 3. Status Capsule text & dot color in MerchantMaster.lua (Default OFF & Opt-in ON)
---------------------------------------------------------------------------------------------------
do
	Theme.SetMode("dark", true)
	app.panel:Show()
	app.setTab("dashboard")

	-- 3A. Default standalone with no snapshot/scan shows 'No AH Scan Yet'
	resetState(false)
	app.refresh()
	check(ui.statusSyncFs:GetText() == "No AH Scan Yet",
		"Default OFF with no snapshot/scan should show 'No AH Scan Yet', got '" .. tostring(ui.statusSyncFs:GetText()) .. "'")

	-- Live AH 2m ago (no snapshot) -> "AH 2m"
	resetState(false)
	db.ahPrices["Normal-Horde"] = { _scannedAt = nowTs - 120 }
	db.lastRefreshAt = nowTs - 120
	app.refresh()
	check(ui.statusSyncFs:GetText() == "AH 2m",
		"Default OFF with 2m Live AH scan should show 'AH 2m', got '" .. tostring(ui.statusSyncFs:GetText()) .. "'")

	-- Live AH 20s ago -> "AH just now"
	db.ahPrices["Normal-Horde"] = { _scannedAt = nowTs - 20 }
	db.lastRefreshAt = nowTs - 20
	app.refresh()
	check(ui.statusSyncFs:GetText() == "AH just now",
		"Default OFF with 20s Live AH scan should show 'AH just now', got '" .. tostring(ui.statusSyncFs:GetText()) .. "'")

	-- 5m Blizzard snapshot beats 20m Live AH -> "Snap 5m"
	resetState(false)
	loadMeta("Normal-Horde", nowTs - 300, "blizzard", 3661, 1240, 30)
	db.ahPrices["Normal-Horde"] = { _scannedAt = nowTs - 1200 }
	db.lastRefreshAt = nowTs - 1200
	app.refresh()
	check(ui.statusSyncFs:GetText() == "Snap 5m",
		"Default OFF: 5m Blizzard snapshot must beat 20m Live AH ('Snap 5m'), got '" .. tostring(ui.statusSyncFs:GetText()) .. "'")

	-- 2m Live AH beats 12m Blizzard snapshot -> "AH 2m"
	resetState(false)
	loadMeta("Normal-Horde", nowTs - 720, "blizzard", 3661, 1240, 30)
	db.ahPrices["Normal-Horde"] = { _scannedAt = nowTs - 120 }
	db.lastRefreshAt = nowTs - 120
	app.refresh()
	check(ui.statusSyncFs:GetText() == "AH 2m",
		"Default OFF: 2m Live AH must beat 12m Blizzard snapshot ('AH 2m'), got '" .. tostring(ui.statusSyncFs:GetText()) .. "'")

	-- 8h Blizzard snapshot with no Live AH (no 90m cutoff, ignores tsmLastUpdate) -> "Snap 8h"
	resetState(false)
	db.tsmLastUpdate = nowTs - 600
	loadMeta("Normal-Horde", nowTs - 28800, "blizzard", 3661, 1240, 30)
	app.refresh()
	check(ui.statusSyncFs:GetText() == "Snap 8h",
		"Default OFF: 8h Blizzard snapshot must show 'Snap 8h' (no 90m cutoff), got '" .. tostring(ui.statusSyncFs:GetText()) .. "'")

	-- Legacy db.priceSource = "tsm_min" is automatically normalized to "auto" (SavedVariables migration)
	resetState(false)
	db.priceSource = "tsm_min"
	loadMeta("Normal-Horde", nowTs - 300, "blizzard", 3661, 1240, 30)
	app.refresh()
	check(ui.statusSyncFs:GetText() == "Snap 5m",
		"Standalone: migrated tsm_min must behave as Auto ('Snap 5m'), got '" .. tostring(ui.statusSyncFs:GetText()) .. "'")
	check(db.priceSource == "auto", "SavedVariables migration normalizes legacy db.priceSource='tsm_min' -> 'auto'")
	check(ui.sourceBtn:GetText() == "Src: Auto",
		"Standalone: sourceBtn must show 'Src: Auto' after migrating tsm_min, got '" .. tostring(ui.sourceBtn:GetText()) .. "'")

	-- Explicit priceSource="snapshot" -> Snap even when > 90m old (e.g. 2h)
	resetState(false)
	db.priceSource = "snapshot"
	loadMeta("Normal-Horde", nowTs - 7200, "blizzard", 3661, 1240, 30)
	app.refresh()
	check(ui.statusSyncFs:GetText() == "Snap 2h",
		"Explicit snapshot mode (2h blizzard) should show 'Snap 2h', got '" .. tostring(ui.statusSyncFs:GetText()) .. "'")

	-- Explicit priceSource="snapshot" with no snapshot loaded -> non-destructive fallback to 'auto' ('No AH Scan Yet')
	resetState(false)
	db.priceSource = "snapshot"
	app.refresh()
	check(ui.statusSyncFs:GetText() == "No AH Scan Yet" and db.priceSource == "snapshot" and ns.GetEffectivePriceSource() == "auto",
		"Explicit snapshot mode without loaded snapshot falls back non-destructively to 'No AH Scan Yet', got '" .. tostring(ui.statusSyncFs:GetText()) .. "'")

	-- Auto + fresh Blizzard snapshot (12m) -> "Snap 12m" + green status dot
	resetState(false)
	loadMeta("Normal-Horde", nowTs - 720, "blizzard", 3661, 1240, 30)
	app.refresh()
	check(ui.statusSyncFs:GetText() == "Snap 12m",
		"Auto + fresh Blizzard snapshot should show 'Snap 12m', got '" .. tostring(ui.statusSyncFs:GetText()) .. "'")
	check(ui.statusServerFs:GetText():find("Snap 12m", 1, true) ~= nil,
		"statusServerFs should include 'Snap 12m', got '" .. tostring(ui.statusServerFs:GetText()) .. "'")
	check(near(ui.statusDot._vertexColor, Theme.GetActivePalette().accentGreen),
		"Status dot should tint green when fresh Blizzard snapshot is active")
end

---------------------------------------------------------------------------------------------------
-- 4. showEconomyTooltip Local Snapshot (Pure Standalone — no TSM AppData section)
---------------------------------------------------------------------------------------------------
do
	-- 4a. Without snapshot -> omits Local Snapshot section
	resetState(false)
	app.showEconomyTooltip(app.panel)
	check(tooltipHas("Auction House Economy Filter"), "Economy tooltip header present")
	check(not tooltipHas("Local Snapshot:"), "Economy tooltip omits Local Snapshot section when no snapshot is loaded")
	check(not tooltipHas("TSM AppData Synced Economies:"),
		"Standalone: economy tooltip never shows 'TSM AppData Synced Economies:'")

	-- 4b. With Blizzard API snapshot alongside Saved Live AH Scans
	resetState(false)
	db.ahPrices["Normal-Horde"] = { _scannedAt = nowTs - 3600 }
	loadMeta("Normal-Horde", nowTs - 720, "blizzard", 3661, 1240, 30)
	app.showEconomyTooltip(app.panel)
	check(not tooltipHas("TSM AppData Synced Economies:"),
		"Standalone: economy tooltip omits TSM AppData section")
	check(tooltipHas("Saved Live AH Scans:"), "Saved Live AH Scans section present")
	check(tooltipHas("Local Snapshot:"), "Local Snapshot section header present")
	check(tooltipHas("Normal-Horde (Blizzard API)"), "Blizzard API source label present")
	check(tooltipHas("12m ago"), "12m ago age present")
	check(tooltipHas("3,661 items"), "Formatted itemCount present")
	check(tooltipHas("1,240 heatmaps"), "Formatted heatmapCount present")
	check(tooltipHas("30d"), "windowDays (30d) present")
end

---------------------------------------------------------------------------------------------------
-- 5. Pure Standalone UI Surface: Legacy Toggles Removed & Clean Dropdowns
---------------------------------------------------------------------------------------------------
do
	resetState(false)
	check(ui.optLegacyPriceCheck == nil, "Legacy ui.optLegacyPriceCheck checkbox removed")
	check(ui.optBuiltInBuyerCheck == nil, "Legacy ui.optBuiltInBuyerCheck checkbox removed")
	check(app.setEnableLegacyPriceAddons == nil, "Legacy app.setEnableLegacyPriceAddons removed")
	check(ns.Pricing.ShouldPreferSnapshotOverTSM == nil, "Legacy ShouldPreferSnapshotOverTSM removed")

	-- Tooltip on sourceBtn does not mention /mm legacy
	ui.sourceBtn:GetScript("OnEnter")(ui.sourceBtn)
	check(tooltipHas("Auction Price Source") and not tooltipHas("/mm legacy"),
		"sourceBtn tooltip shows Auction Price Source without removed /mm legacy hint")
	ui.sourceBtn:GetScript("OnLeave")(ui.sourceBtn)

	-- Dropdowns expose strictly 3 standalone price sources and omit tsm_alt / region
	local origOpenDropDown = Theme.OpenDropDown
	local lastDropOpts, lastDropCur
	Theme.OpenDropDown = function(_, opts, curKey)
		lastDropOpts, lastDropCur = opts, curKey
	end

	db.priceSource = "tsm_min"
	ui.sourceBtn:GetScript("OnClick")(ui.sourceBtn, "LeftButton")
	check(type(lastDropOpts) == "table" and #lastDropOpts == 2 and lastDropCur == "auto",
		"Standalone without snapshots: sourceBtn dropdown has 2 items and normalized key 'auto', got " .. tostring(lastDropOpts and #lastDropOpts) .. " / " .. tostring(lastDropCur))
	ui.optSourceBtn:GetScript("OnClick")(ui.optSourceBtn, "LeftButton")
	check(type(lastDropOpts) == "table" and #lastDropOpts == 2 and lastDropCur == "auto",
		"Standalone without snapshots: optSourceBtn dropdown has 2 items and normalized key 'auto'")
	loadMeta("Normal-Horde", nowTs - 300, "blizzard", 3661, 1240, 30)
	ui.sourceBtn:GetScript("OnClick")(ui.sourceBtn, "LeftButton")
	check(type(lastDropOpts) == "table" and #lastDropOpts == 3 and lastDropCur == "auto",
		"With active snapshot: sourceBtn dropdown exposes 3 items including snapshot, got " .. tostring(lastDropOpts and #lastDropOpts))
	ui.optSourceBtn:GetScript("OnClick")(ui.optSourceBtn, "LeftButton")
	check(type(lastDropOpts) == "table" and #lastDropOpts == 3 and lastDropCur == "auto",
		"With active snapshot: optSourceBtn dropdown exposes 3 items including snapshot")
	ui.econBtn:GetScript("OnClick")(ui.econBtn, "LeftButton")
	local hasLegacyEcon = false
	for _, opt in ipairs(lastDropOpts or {}) do
		if opt.key == "tsm_alt" or opt.key == "region" then hasLegacyEcon = true end
	end
	check(not hasLegacyEcon, "Standalone: economy dropdown omits 'tsm_alt' and 'region'")

	Theme.OpenDropDown = origOpenDropDown
end

---------------------------------------------------------------------------------------------------
-- 6. Feature 3: Live Hourly Snapshot Freshness Watcher, /mm reload, Live AH Supersede & MinimizedBar
---------------------------------------------------------------------------------------------------
do
	resetState(false)
	local refresh = ui.winChrome and ui.winChrome.ahRefresh
	check(ui.ahRefresh == refresh, "app.ui.ahRefresh aliases winChrome.ahRefresh")

	-- 6a. 66m Blizzard snapshot (loaded fresh at 10m, aged in-session to 66m) -> staleForReload=true, blue dot, blue gradient highlight, plain Left-click cue
	local snapTs = nowTs - 66 * 60
	loadMeta("Normal-Horde", snapTs, "blizzard", 3661, 1240, 30)
	ns._snapshotLoadedAt = snapTs + 600
	ns._snapshotLoadedAtByEcon = { ["Normal-Horde"] = snapTs + 600 }
	-- Base32: 4s8 = 5000c, a = 10
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("LATEST", "Normal-Horde", "2589:4s8,4s8,4s8,a,a,0;")
	app.panel:Show()
	app.refresh()
	check(refresh.state.staleForReload == true and refresh.state.snapAgeMin == 66,
		"66m snapshot marks refresh.state.staleForReload=true and snapAgeMin=66")
	check(near(ui.statusDot._vertexColor, Theme.GetActivePalette().accentBlue),
		"Status dot tints blue at 66m when staleForReload is active")
	check(ui.statusSyncFs:GetText() == "Snap 1h",
		"Underlying statusSyncFs preserves 'Snap 1h' text at 66m, got " .. tostring(ui.statusSyncFs:GetText()))
	check(ui.statusReloadGrad ~= nil and ui.statusReloadGrad:IsShown(),
		"Status capsule shows blue gradient highlight overlay at 66m")
	check(ui.statusReloadGrad.labelFs and (ui.statusReloadGrad.labelFs:GetText() or ""):find("Fresh snap", 1, true) ~= nil,
		"Reload gradient label displays Fresh snapshot cue at 66m, got " .. tostring(ui.statusReloadGrad.labelFs and ui.statusReloadGrad.labelFs:GetText()))
	GameTooltip:Hide()
	ui.statusCapsule:GetScript("OnEnter")(ui.statusCapsule)
	check(tooltipHas("Fresh snapshot ready (66m old)") and tooltipHas("Left-click") and tooltipHas("/mm reload"),
		"Status capsule tooltip displays blue Fresh snapshot ready + Left-click / /mm reload guidance at 66m")
	ui.statusCapsule:GetScript("OnLeave")(ui.statusCapsule)

	-- Verify plain Left-click on statusCapsule reloads out of combat without holding Shift
	local capReloadHits, capCombat, origCapCombat, origCapReload, origCapShift = 0, true, _G.InCombatLockdown, _G.ReloadUI, _G.IsShiftKeyDown
	_G.IsShiftKeyDown = function() return false end
	_G.ReloadUI = function() capReloadHits = capReloadHits + 1 end
	_G.InCombatLockdown = function() return true end
	ui.statusCapsule:GetScript("OnMouseUp")(ui.statusCapsule, "LeftButton")
	check(capReloadHits == 0, "Plain Left-click on stale statusCapsule blocked in combat")
	_G.InCombatLockdown = function() return false end
	ui.statusCapsule:GetScript("OnMouseUp")(ui.statusCapsule, "LeftButton")
	check(capReloadHits == 1, "Plain Left-click on stale statusCapsule calls ReloadUI out of combat without Shift")
	_G.InCombatLockdown, _G.ReloadUI, _G.IsShiftKeyDown = origCapCombat, origCapReload, origCapShift

	-- Verify canonical price reads snapshot before live AH scan
	local beforeCanon = ns.GetCanonicalItemPrice(2589)
	check(beforeCanon and beforeCanon.price == 5000 and beforeCanon.kind == "snap",
		"Before live AH scan, item 2589 resolves to 5000c Snapshot price")

	-- 6b. Mid-session live AH scan immediately supersedes snapshot price AND clears staleForReload + blue gradient (no /reload)
	local liveTs = nowTs - 15
	db.ahPrices["Normal-Horde"] = {
		_scannedAt = liveTs,
		[2589] = { price = 8888, qty = 7, at = liveTs },
	}
	db.lastRefreshAt = liveTs
	ns.InvalidatePriceCache()
	app.refresh()
	local afterCanon = ns.GetCanonicalItemPrice(2589)
	check(afterCanon and afterCanon.price == 8888 and afterCanon.kind == "live",
		"Live AH scan mid-session immediately supersedes older snapshot price (8888c live)")
	check(refresh.state.staleForReload == false and refresh.state.reloadCue == nil,
		"Live AH scan mid-session immediately clears staleForReload without /reload")
	check(ui.statusReloadGrad ~= nil and not ui.statusReloadGrad:IsShown(),
		"Live AH scan hides blue gradient overlay immediately")

	-- Also verify pool-level scannedAt fallback when per-item .at is absent
	db.ahPrices["Normal-Horde"] = {
		scannedAt = liveTs + 5,
		[2589] = { price = 9999, qty = 3 },
	}
	ns.InvalidatePriceCache()
	local fallbackCanon = ns.GetCanonicalItemPrice(2589)
	check(fallbackCanon and fallbackCanon.price == 9999 and fallbackCanon.kind == "live",
		"Pool scannedAt fallback lets live AH record supersede older snapshot even without item .at")

	-- 6c. /mm reload slash command & MinimizedBar Shift-click safe reload
	local origCombat = _G.InCombatLockdown
	local origReload = _G.ReloadUI
	local origShift = _G.IsShiftKeyDown
	local reloadHits = 0
	_G.ReloadUI = function() reloadHits = reloadHits + 1 end

	_G.InCombatLockdown = function() return true end
	SlashCmdList.MERCHANTMASTER("reload")
	check(reloadHits == 0, "/mm reload is blocked during combat")

	_G.InCombatLockdown = function() return false end
	SlashCmdList.MERCHANTMASTER("reload")
	check(reloadHits == 1, "/mm reload calls ReloadUI() when safe out of combat")

	-- MinimizedBar refBtn & ahBox plain Left-click (when stale & AH closed) + Shift-click route to TrySafeReload
	if ns.MinimizedBar and ns.MinimizedBar.Ensure then
		db.ahPrices["Normal-Horde"] = {}
		db.lastRefreshAt = nil
		db._lastSnapshotReload = nil
		local mbSnapTs = nowTs - 66 * 60
		loadMeta("Normal-Horde", mbSnapTs, "blizzard", 3661, 1240, 30)
		ns._snapshotLoadedAt = mbSnapTs + 600
		ns._snapshotLoadedAtByEcon = { ["Normal-Horde"] = mbSnapTs + 600 }
		app.refresh()
		local mbSt = ns.MinimizedBar.Ensure(app.panel, app)
		if mbSt and mbSt.root and mbSt.root.Show then mbSt.root:Show() end
		ns.MinimizedBar.SetStyle("strip")
		ns.MinimizedBar.Refresh()
		if mbSt and mbSt.strip and mbSt.strip.ahBox then
			check(mbSt.strip.ahBox.reloadGrad ~= nil and mbSt.strip.ahBox.reloadGrad:IsShown(),
				"MinimizedBar strip ahBox shows blue reload gradient when staleForReload")
			_G.IsShiftKeyDown = function() return false end
			_G.InCombatLockdown = function() return false end
			mbSt.strip.ahBox:GetScript("OnMouseUp")(mbSt.strip.ahBox, "LeftButton")
			check(reloadHits == 2, "MinimizedBar ahBox plain Left-click reloads UI when staleForReload out of combat")
		end
		if mbSt and mbSt.strip and mbSt.strip.refreshBtn then
			_G.IsShiftKeyDown = function() return true end
			_G.InCombatLockdown = function() return true end
			mbSt.strip.refreshBtn:GetScript("OnClick")(mbSt.strip.refreshBtn, "LeftButton")
			check(reloadHits == 2, "MinimizedBar refBtn Shift-click blocked in combat")

			_G.InCombatLockdown = function() return false end
			mbSt.strip.refreshBtn:GetScript("OnClick")(mbSt.strip.refreshBtn, "LeftButton")
			check(reloadHits == 3, "MinimizedBar refBtn Shift-click reloads UI when safe out of combat")
		end
		if mbSt and mbSt.root and mbSt.root.Hide then mbSt.root:Hide() end
	end

	-- 6d. 60s watcher ticker dedup & tick updates staleForReload when panel shown
	local origTimer = _G.C_Timer
	local origWatcher = app._snapshotWatcherTicker
	if ns.AHRefresh and ns.AHRefresh.StopWatcher then ns.AHRefresh.StopWatcher() end
	app._snapshotWatcherTicker = nil
	local hostTickers = {}
	_G.C_Timer = {
		NewTicker = function(sec, fn)
			local h = { interval = sec, fn = fn, cancelled = false }
			function h:Cancel() self.cancelled = true end
			hostTickers[#hostTickers + 1] = h
			return h
		end,
	}
	local w1, wc1 = app.ensureSnapshotFreshnessWatcher()
	local w2, wc2 = app.ensureSnapshotFreshnessWatcher()
	check(wc1 == true and wc2 == false and w1 == w2 and #hostTickers == 1 and hostTickers[1].interval == 60,
		"MerchantMaster.lua 60s snapshot watcher starts single deduped C_Timer.NewTicker(60)")

	-- Simulate 4-hour session tick while panel shown: 10m snapshot ages to 70m -> staleForReload lights up automatically
	db.ahPrices["Normal-Horde"] = {}
	db.lastRefreshAt = nil
	loadMeta("Normal-Horde", nowTs - 10 * 60, "blizzard", 3661, 1240, 30)
	app.panel:Show()
	app.refresh()
	check(refresh.state.staleForReload == false, "10m snapshot starts fresh")
	nowTs = nowTs + 60 * 60 -- +60m => snapshot is now 70m old
	hostTickers[1].fn()
	check(refresh.state.staleForReload == true and refresh.state.snapAgeMin == 70,
		"60s watcher tick automatically lights up staleForReload when snapshot ages past 65m while panel shown")
	nowTs = nowTs - 60 * 60

	-- 6e. Stale-at-login & unchanged post-reload loop protection (Pricing + MerchantMaster + UI_AHRefresh)
	do
		resetState(false)
		local diskTs = nowTs - 75 * 60
		loadMeta("Normal-Horde", diskTs, "blizzard", 3661, 1240, 30)
		check(type(ns.GetSnapshotLoadedAt) == "function" and ns.GetSnapshotLoadedAt() == nowTs,
			"IngestSnapshotData META records ns._snapshotLoadedAt == nowTs via ns.GetSnapshotLoadedAt()")
		app.panel:Show()
		app.refresh()
		check(refresh.state.staleForReload == false and refresh.state.diskStale == true
			and refresh.state.reloadReason == "loaded_already_stale",
			"75m snapshot already stale at login sets diskStale=true and staleForReload=false")
		check(ui.statusReloadGrad ~= nil and not ui.statusReloadGrad:IsShown(),
			"Stale-at-login snapshot must NOT show blue Fresh snapshot ready gradient")
		check(ui.statusSyncFs:GetText() == "Snap 1h",
			"Stale-at-login status capsule keeps honest 'Snap 1h' text, got " .. tostring(ui.statusSyncFs:GetText()))
		GameTooltip:Hide()
		ui.statusCapsule:GetScript("OnEnter")(ui.statusCapsule)
		check(tooltipHas("Snapshot on disk is 75m old (no newer file was present at login/reload). Run the MerchantMaster Sync App to fetch a newer snapshot, or Shift-click to reload UI.")
			and not tooltipHas("Fresh snapshot ready"),
			"Stale-at-login statusCapsule tooltip explains disk staleness and Sync App honestly")
		ui.statusCapsule:GetScript("OnLeave")(ui.statusCapsule)

		local hits6e, msgs6e = 0, {}
		local origPrint6e = _G.print
		_G.print = function(m) msgs6e[#msgs6e + 1] = tostring(m) end
		_G.ReloadUI = function() hits6e = hits6e + 1 end
		_G.InCombatLockdown = function() return false end
		_G.IsShiftKeyDown = function() return false end
		ui.statusCapsule:GetScript("OnMouseUp")(ui.statusCapsule, "LeftButton")
		check(hits6e == 0, "Plain Left-click on stale-at-login statusCapsule does not trigger ReloadUI loop")

		_G.IsShiftKeyDown = function() return true end
		ui.statusCapsule:GetScript("OnMouseUp")(ui.statusCapsule, "LeftButton")
		check(hits6e == 1 and type(db._lastSnapshotReload) == "table" and db._lastSnapshotReload.snapAt == diskTs,
			"Shift-click on stale-at-login statusCapsule triggers TrySafeReload and records _lastSnapshotReload")

		-- Simulate post-reload 5s later with unchanged SnapshotData.lua on disk
		local savedNow6e = nowTs
		nowTs = nowTs + 5
		if ns.AHRefresh then ns.AHRefresh._unchangedReloadNotified = nil end
		loadMeta("Normal-Horde", diskTs, "blizzard", 3661, 1240, 30)
		msgs6e = {}
		app.refresh()
		check(refresh.state.staleForReload == false and refresh.state.diskStale == true
			and refresh.state.reloadReason == "reload_unchanged",
			"Post-reload unchanged snapshot sets reloadReason='reload_unchanged' and staleForReload=false")
		check(ui.statusReloadGrad ~= nil and not ui.statusReloadGrad:IsShown(),
			"Post-reload unchanged snapshot keeps blue gradient hidden")
		check(#msgs6e == 1 and msgs6e[1]:find("Reload complete, but SnapshotData.lua on disk is still 75m old", 1, true) ~= nil,
			"Post-reload unchanged snapshot fires one-time chat notice, got: " .. tostring(msgs6e[1]))
		app.refresh()
		check(#msgs6e == 1, "Post-reload unchanged chat notice fires only once per session")

		-- Per-economy ns.GetSnapshotLoadedAt(econ) isolates load timestamps across economies
		local tFirstEcon = nowTs
		loadMeta("Normal-Horde", diskTs, "blizzard", 3661, 1240, 30)
		nowTs = nowTs + 120
		local tSecondEcon = nowTs
		loadMeta("PvP-Alliance", diskTs, "blizzard", 1200, 300, 30)
		check(ns.GetSnapshotLoadedAt("Normal-Horde") == tFirstEcon
			and ns.GetSnapshotLoadedAt("normal-horde") == tFirstEcon
			and ns.GetSnapshotLoadedAt("PvP-Alliance") == tSecondEcon,
			"Per-economy GetSnapshotLoadedAt(econ) preserves Normal-Horde load time when PvP-Alliance ingests later")
		_G.MERCHANTMASTER_LOAD_SNAPSHOTS("CLEARED", "PvP-Alliance", "")
		check(ns.GetSnapshotLoadedAt("Normal-Horde") == tFirstEcon
			and (ns._snapshotLoadedAtByEcon and ns._snapshotLoadedAtByEcon["PvP-Alliance"] == nil),
			"Per-economy CLEARED removes only the cleared economy's loadedAt entry")

		-- Fresh manual reload earlier (<65m) does not stretch a later stale-at-login gap to 30m
		local freshSnapTs = savedNow6e - 75 * 60
		nowTs = savedNow6e
		db._lastSnapshotReload = { at = freshSnapTs + 600, econ = "Normal-Horde", snapAt = freshSnapTs }
		loadMeta("Normal-Horde", freshSnapTs, "blizzard", 3661, 1240, 30)
		app.refresh()
		check(refresh.state.staleForReload == false and refresh.state.diskStale == true
			and refresh.state.reloadReason == "loaded_already_stale",
			"Fresh manual reload earlier stays loaded_already_stale (15m) instead of reload_unchanged (30m)")

		-- Global CLEARED resets ns.GetSnapshotLoadedAt() and per-econ table to nil/empty
		_G.MERCHANTMASTER_LOAD_SNAPSHOTS("CLEARED", "_global", "")
		check(ns.GetSnapshotLoadedAt() == nil and ns.GetSnapshotLoadedAt("Normal-Horde") == nil,
			"Global CLEARED resets both global and per-economy GetSnapshotLoadedAt to nil")

		nowTs = savedNow6e
		_G.print = origPrint6e
	end

	if ns.AHRefresh and ns.AHRefresh.StopWatcher then ns.AHRefresh.StopWatcher() end
	app._snapshotWatcherTicker = origWatcher
	_G.C_Timer = origTimer
	_G.InCombatLockdown = origCombat
	_G.ReloadUI = origReload
	_G.IsShiftKeyDown = origShift
end

---------------------------------------------------------------------------------------------------
-- 7. C3 #1: statusVDiv forward anchor, candidate width non-mutation, safeLeft floor, reloadPlate tokens
---------------------------------------------------------------------------------------------------
do
	resetState(false)
	Theme.SetSkin("standard", true)
	Theme.SetMode("dark", true)
	app.panel:Show()
	app.setTab("dashboard")
	local snapTs7 = nowTs - 70 * 60
	loadMeta("Normal-Horde", snapTs7, "blizzard", 3661, 1240, 30)
	ns._snapshotLoadedAt = snapTs7 + 600
	ns._snapshotLoadedAtByEcon = { ["Normal-Horde"] = snapTs7 + 600 }
	app.refresh()

	-- 7a. statusReloadGrad anchors to statusVDiv (never nil _G.statusVDiv) when not compactEcon
	ui.statusCapsule._compactEcon = false
	ui.statusCapsule._paintAndLayoutReloadGrad(true)
	local leftRel = nil
	for i = 1, (ui.statusReloadGrad.GetNumPoints and ui.statusReloadGrad:GetNumPoints() or 0) do
		local pt, rel = ui.statusReloadGrad:GetPoint(i)
		if pt == "LEFT" then leftRel = rel; break end
	end
	check(leftRel == ui.statusVDiv and ui.statusVDiv ~= nil,
		"C3 #1: statusReloadGrad anchors LEFT to ui.statusVDiv when not compactEcon")

	-- 7b. Candidate width loop does not leak oversized rejected candidate width into w
	local origTbW = ui.toolbar:GetWidth()
	ui.toolbar:SetWidth(900)
	ui.statusCapsule._compactEcon = false
	local wCapped = ui._updateStatusCapsuleWidth("Normal \194\183 Horde", "Snap 1h", nil, nil, true)
	check(wCapped <= 460 and ui.statusCapsule._reloadLabel ~= nil,
		"C3 #1: staleReload candidate fit picks bounded label without bloating w (w=" .. tostring(wCapped) .. ")")
	ui.toolbar:SetWidth(origTbW)

	-- 7c. Custom skin safeLeft floors to hdrLeft + (narrowHdr and 292 or 588)
	app.applyUiSkin("goblin")
	local hdr = ui.skinHeader
	local origHdrLeft, origHdrW = hdr.GetLeft, hdr.GetWidth
	local origToolsLeft = ui.toolsBtn.GetLeft
	local origTitleLeft = ui.brandTitleFs and ui.brandTitleFs.GetLeft
	hdr.GetLeft = function() return 100 end
	hdr.GetWidth = function() return 1400 end -- wide (>= 1260) -> safeLeft floor = 100 + 588 = 688
	ui.toolsBtn.GetLeft = function() return 920 end -- capsuleRight = 912 -> maxAvailW = 912 - 688 = 224
	if ui.brandTitleFs then ui.brandTitleFs.GetLeft = function() return 120 end end
	local wFloor = ui._updateStatusCapsuleWidth("Auto \194\183 Normal \194\183 Horde", "AH Ready")
	check(wFloor <= 224, "C3 #1: wide custom skin floors safeLeft to hdrLeft+588 (w=" .. tostring(wFloor) .. ")")
	hdr.GetLeft, hdr.GetWidth = origHdrLeft, origHdrW
	ui.toolsBtn.GetLeft = origToolsLeft
	if ui.brandTitleFs then ui.brandTitleFs.GetLeft = origTitleLeft end
	app.applyUiSkin("standard")

	-- 7d. reloadPlateLeft / reloadPlateRight / reloadPlateText tokens + high-contrast dark fallback
	local pal = Theme.GetActivePalette()
	local origL, origR, origT = pal.reloadPlateLeft, pal.reloadPlateRight, pal.reloadPlateText
	pal.reloadPlateLeft = nil
	pal.reloadPlateRight = nil
	pal.reloadPlateText = nil
	ui.statusCapsule._hovered = false
	local capturedL, capturedR
	local origGrad = Theme.SetGradientFill
	Theme.SetGradientFill = function(tex, orient, c1, c2)
		if tex == ui.statusReloadGrad.gradTex then capturedL, capturedR = c1, c2 end
		return origGrad and origGrad(tex, orient, c1, c2) or true
	end
	ui.statusCapsule._paintAndLayoutReloadGrad(true)
	check(near(capturedL, { 0.09, 0.24, 0.44, 0.94 }) and near(capturedR, { 0.14, 0.38, 0.68, 0.94 }),
		"C3 #1: dark fallback reloadPlateLeft/Right match high-contrast dark navy")
	local tr, tg, tb = ui.statusReloadGrad.labelFs:GetTextColor()
	check(near({ tr, tg, tb }, { 0.92, 0.96, 1.0 }), "C3 #1: dark fallback reloadPlateText matches crisp ice-white")
	pal.reloadPlateLeft = { 0.11, 0.22, 0.33, 0.95 }
	pal.reloadPlateRight = { 0.22, 0.33, 0.44, 0.95 }
	pal.reloadPlateText = { 0.88, 0.91, 0.94, 1.0 }
	ui.statusCapsule._paintAndLayoutReloadGrad(true)
	check(near(capturedL, pal.reloadPlateLeft) and near(capturedR, pal.reloadPlateRight),
		"C3 #1: paintAndLayoutReloadGrad reads pal.reloadPlateLeft/Right tokens")
	local pr, pg, pb = ui.statusReloadGrad.labelFs:GetTextColor()
	check(near({ pr, pg, pb }, pal.reloadPlateText), "C3 #1: paintAndLayoutReloadGrad reads pal.reloadPlateText token")
	Theme.SetGradientFill = origGrad
	pal.reloadPlateLeft, pal.reloadPlateRight, pal.reloadPlateText = origL, origR, origT
end

-- Restore original globals & state
_G.time = origTime
db.priceSource = origPriceSource
db.enableLegacyPriceAddons = origEnableLegacy
db.economy = origEconomy
db.lastRefreshAt = origLastRefresh
db.tsmLastUpdate = origTsmLastUpdate
db.ahPrices = origAhPrices
ns.tsmSyncedEconomies = origTsmSynced
ns.snapshotRaw = origSnapRaw
ns.snapshotParsed = origSnapParsed
ns.snapshotHeatmapCache = origSnapHeat
ns._snapshotLoadedAt = origSnapLoadedAt
ns._snapshotLoadedAtByEcon = origSnapLoadedByEcon
ns._sessionLoadedAt = origSessLoadedAt
db._lastSnapshotReload = origLastSnapReload
if ns.AHRefresh then ns.AHRefresh._unchangedReloadNotified = nil end
if ns.Pricing then ns.Pricing.ShouldPreferSnapshotOverTSM = origPreferFn end
ns.InvalidateEconomyDetectCache()
ns.InvalidatePriceCache()

print(string.format("PASS: snapshot_ui_status (%d assertions, 0 failures)", count))
