-- Sales/Day v2 Offline Test Suite (Lua 5.1)
-- Covers 7-field/4-field VELOCITY wire format, GetMultiSourceDemand & GetSalesDisplayInfo,
-- cross-tab parity, pure-ASCII Theme tooltip rendering across all 8 states, and Goblin Finance proxies.

local testDir = ((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./")
local addonDir = testDir .. "../"

local ns, _, env = dofile(testDir .. "host_fixture.lua")
assert(ns and env, "host_fixture must return (ns, createdFrames, hostEnv)")

local checks = 0
local function check(ok, msg)
	checks = checks + 1
	if not ok then
		error("ASSERTION FAILED (#" .. tostring(checks) .. "): " .. tostring(msg), 2)
	end
end
local function near(a, b, tol, msg)
	check(type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (tol or 1e-4),
		tostring(msg) .. " (got " .. tostring(a) .. ", expected " .. tostring(b) .. ")")
end

local function assertPureAscii(str, label)
	check(type(str) == "string", tostring(label) .. " must be string")
	for i = 1, #str do
		local b = str:byte(i)
		check(b == 9 or b == 10 or b == 13 or (b >= 32 and b <= 126),
			tostring(label) .. " contains non-ASCII byte " .. tostring(b) .. " at pos " .. tostring(i) .. ": " .. str)
	end
end

local function joinLines(lines)
	local out = {}
	for i = 1, #lines do
		local ln = lines[i]
		if ln.kind == "double" then
			assertPureAscii(ln.left, "double.left")
			assertPureAscii(ln.right, "double.right")
			out[#out + 1] = ln.left .. " | " .. ln.right
		else
			assertPureAscii(ln.text, "line.text")
			out[#out + 1] = ln.text
		end
	end
	return table.concat(out, "\n")
end

-- Ensure Watchlist & Goblin Finance modules are loaded if not already loaded by host_fixture
if not ns.Watchlist then
	assert(loadfile(addonDir .. "UI_Watchlist.lua"))("MerchantMaster", ns)
end
if not ns.GoblinFinanceModel then
	assert(loadfile(addonDir .. "GoblinFinanceModel.lua"))("MerchantMaster", ns)
end
if not ns.GoblinFinanceTop20 then
	assert(loadfile(addonDir .. "GoblinFinanceTop20.lua"))("MerchantMaster", ns)
end
if not ns.StockBookModel then
	assert(loadfile(addonDir .. "StockBookModel.lua"))("MerchantMaster", ns)
end
if not ns.SniperEngine then
	assert(loadfile(addonDir .. "SniperEngine.lua"))("MerchantMaster", ns)
end

local econ = "Normal-Horde"
local baseNow = 1796996246
local savedTime = _G.time
local curNow = baseNow
_G.time = function() return curNow end

-- Pick a real craftable sellable catalog recipe for cross-tab parity tests
local sampleRec = nil
for _, entry in ipairs(ns.RecipeStats.GetCatalog()) do
	local r = entry.recipe
	if r and r.sellable ~= false and not r.isEnchant and r.outputItemID and r.outputItemID > 0 then
		sampleRec = r
		break
	end
end
check(sampleRec ~= nil, "found real sellable catalog recipe")
local sampleID = sampleRec.outputItemID

-- =============================================================================
-- 1. 7-field & Legacy 4-field VELOCITY wire decoding + GetSnapshotMeta v2 fields
-- =============================================================================
do
	env.clearSyntheticSnapshots()
	curNow = baseNow
	env.loadSyntheticSnapshots({
		econ = econ,
		updatedAt = curNow - 1020, -- 17m ago
		velocityObsHours = 166,
		velocityTotalHoursX10 = 1683,
		velocityTruncated = false,
		items = {
			-- New <24h launch flask (damped 23.0h window, flags = 1+2+4 = 7)
			[274274] = {
				minBuyout = 50000, marketValue = 50000, historical = 50000, qty = 141, numAuctions = 12,
				dailySold = 173.8, obsHours = 17, confidence = 1, raw7d = 211,
				est24hSold = 173.8, denomHours = 23.0, isCommodity = true, isNewItem = true, has24h = true,
			},
			-- Established 7d item (flags = 1+4 = 5)
			[13511] = {
				minBuyout = 40000, marketValue = 42000, historical = 41000, qty = 296, numAuctions = 30,
				dailySold = 349.3, obsHours = 168, confidence = 3, raw7d = 3724,
				est24hSold = 462.0, denomHours = 168.3, isCommodity = true, isNewItem = false, has24h = true,
			},
			-- Item with has24h == false (flags = 1 only -> est24hSold MUST be nil, never 0.0!)
			[248821] = {
				minBuyout = 10000, marketValue = 10000, historical = 10000, qty = 50, numAuctions = 5,
				dailySold = 18.5, obsHours = 48, confidence = 2, raw7d = 55,
				est24hX1000 = 0, denomHours = 48.0, flags = 1,
			},
			-- Collecting item (confidence = 0, obsHours = 2, dailySold = 0)
			[274276] = {
				minBuyout = 52000, marketValue = 52000, historical = 52000, qty = 18, numAuctions = 4,
				dailySold = 0, obsHours = 2, confidence = 0, raw7d = 3,
				est24hX1000 = 0, denomHours = 12.0, flags = 3, emitVelocity = true,
			},
			-- Observed-zero item (listed qty > 0, absent from VELOCITY)
			[990101] = {
				minBuyout = 15000, marketValue = 15000, historical = 15000, qty = 12, numAuctions = 3,
			},
			-- Sample catalog recipe output for cross-tab tests
			[sampleID] = {
				minBuyout = 25000, marketValue = 25000, historical = 25000, qty = 20, numAuctions = 5,
				dailySold = 42.5, obsHours = 168, confidence = 3, raw7d = 320,
				est24hSold = 50.0, denomHours = 168.0, isCommodity = true, isNewItem = false, has24h = true,
			},
		},
	})

	local meta = ns.Pricing.GetSnapshotMeta(econ)
	check(meta ~= nil, "GetSnapshotMeta returns table")
	near(meta.velocityTotalHours, 168.3, 1e-6, "GetSnapshotMeta exposes velocityTotalHours")
	check(meta.velocityTruncated == false, "GetSnapshotMeta exposes velocityTruncated=false")

	local vNew = ns.Pricing.GetItemSnapshotVelocity(274274, econ)
	check(vNew ~= nil, "7-field new item velocity decoded")
	near(vNew.estDailySold, 173.8, 1e-3, "274274 estDailySold")
	check(vNew.obsHours == 17 and vNew.confidence == 1 and vNew.raw7d == 211, "274274 base fields")
	near(vNew.est24hSold, 173.8, 1e-3, "274274 est24hSold")
	near(vNew.denomHours, 23.0, 1e-3, "274274 denomHours")
	near(vNew.estSold, (vNew.estDailySold * vNew.denomHours) / 24, 1e-6, "274274 estSold exact formula reconciliation")
	check(vNew.isCommodity == true and vNew.isNewItem == true and vNew.has24h == true and vNew.flags == 7, "274274 flags decoded")

	local vEst = ns.Pricing.GetItemSnapshotVelocity(13511, econ)
	check(vEst ~= nil and vEst.isCommodity == true and vEst.isNewItem == false and vEst.has24h == true, "13511 flags decoded")
	near(vEst.est24hSold, 462.0, 1e-3, "13511 est24hSold")
	near(vEst.denomHours, 168.3, 1e-3, "13511 denomHours")
	near(vEst.estSold, (vEst.estDailySold * 168.3) / 24, 1e-6, "13511 estSold exact reconciliation")

	local vNo24 = ns.Pricing.GetItemSnapshotVelocity(248821, econ)
	check(vNo24 ~= nil and vNo24.has24h == false and vNo24.est24hSold == nil,
		"has24h=false must keep est24hSold nil (never 0.0)")

	-- Legacy 4-field wire decode check on a second economy
	env.loadSyntheticSnapshots({
		econ = "PvP-Horde",
		updatedAt = curNow - 600,
		velocityObsHours = 48,
		legacyVelocity4 = true,
		items = {
			[13468] = {
				minBuyout = 80000, marketValue = 80000, historical = 80000, qty = 15, numAuctions = 4,
				dailySold = 24.5, obsHours = 48, confidence = 3, raw7d = 171,
			},
		},
	})
	local vLeg = ns.Pricing.GetItemSnapshotVelocity(13468, "PvP-Horde")
	check(vLeg ~= nil and math.abs(vLeg.estDailySold - 24.5) < 1e-3 and vLeg.obsHours == 48 and vLeg.raw7d == 171,
		"legacy 4-field VELOCITY parses cleanly")
	check(vLeg.est24hSold == nil and vLeg.denomHours == nil and vLeg.estSold == nil and vLeg.flags == 0,
		"legacy 4-field VELOCITY leaves v2 optional fields nil / flags=0")
end

-- =============================================================================
-- 2. GetMultiSourceDemand & GetSalesDisplayInfo: Freshness, No Blending,
--    Stale 48h Transition, Truncation Gate, Collecting, Personal Floor, Override
-- =============================================================================
do
	-- Seed local AH scan history for 13511 with a wildly different low rate (5/d)
	-- Fresh <=48h snapshot (349.3/d) MUST NOT be diluted by 2-scan local diff!
	MerchantMasterDB.ahHistory = MerchantMasterDB.ahHistory or {}
	MerchantMasterDB.ahHistory[econ] = MerchantMasterDB.ahHistory[econ] or {}
	MerchantMasterDB.ahHistory[econ][13511] = {
		{ t = curNow - 7200, p = 40000, q = 30 },
		{ t = curNow - 3600, p = 41000, q = 29 },
		{ t = curNow - 600,  p = 42000, q = 28 },
	}
	ns.InvalidatePriceCache()

	local lv = ns.MarketScan.GetLocalVelocity(13511, econ)
	check(lv ~= nil and lv.scanPairs == 2 and type(lv.spanHours) == "number" and lv.spanHours > 1.8,
		"MarketScan.GetLocalVelocity exposes spanHours=" .. tostring(lv and lv.spanHours))
	-- CORE-053: explicit nowOverride 3rd param evaluates 72h history window against historical timestamp
	local lvFutureWall = ns.MarketScan.GetLocalVelocity(13511, econ, curNow + 5 * 86400)
	local lvExplicitNow = ns.MarketScan.GetLocalVelocity(13511, econ, curNow)
	check(lvFutureWall ~= nil and lvFutureWall.scanPairs == 0
		and lvExplicitNow ~= nil and lvExplicitNow.scanPairs == 2 and lvExplicitNow.clearsPerDay == lv.clearsPerDay,
		"CORE-053: MarketScan.GetLocalVelocity honors 3rd param nowOverride")

	local mdFresh = ns.GetMultiSourceDemand(13511, econ)
	check(mdFresh ~= nil and mdFresh.sourceKey == "snapshot" and mdFresh.displaySourceKey == "snapshot",
		"fresh snapshot resolves sourceKey='snapshot'")
	near(mdFresh.effectiveDailySold, 349.3, 1e-3,
		"fresh <=48h snapshot MUST NOT be blended/diluted with 2-scan local diff")

	local infoFresh = ns.GetSalesDisplayInfo(13511, econ)
	check(infoFresh ~= nil and infoFresh.scopeLabel == "AH Snapshots (Est.)"
		and infoFresh.shortScopeLabel == "AH Snap Est."
		and infoFresh.confidenceLabel == "High"
		and infoFresh.windowTag == "7d avg"
		and infoFresh.isStale == false,
		"GetSalesDisplayInfo fresh 7d item fields exact")
	near(infoFresh.snapAgeSec, 1020, 1, "live snapAgeSec = 1020s (17m)")

	-- Advance clock by 20m (1200s) WITHOUT invalidating cache: snapAgeSec MUST advance live!
	curNow = baseNow + 1200
	local infoLater = ns.GetSalesDisplayInfo(13511, econ)
	near(infoLater.snapAgeSec, 2220, 1, "live snapAgeSec advances with time() without cache invalidation")
	check(infoLater.isStale == false and infoLater.sourceKey == "snapshot", "still fresh under 48h")

	-- Collecting fallback item (274276: legacy confidence=0, estDailySold=0, obsHours=2)
	local mdCol = ns.GetMultiSourceDemand(274276, econ)
	check(mdCol ~= nil and mdCol.isCollecting == true and mdCol.snapVel == nil
		and mdCol.effectiveDailySold == nil and mdCol.sourceKey == "collecting",
		"collecting fallback keeps effectiveDailySold=nil and sourceKey='collecting'")
	local infoCol = ns.GetSalesDisplayInfo(274276, econ)
	check(infoCol ~= nil and infoCol.isCollecting == true and infoCol.salesPerDay == nil
		and infoCol.scopeLabel == "AH Snapshots (Collecting)"
		and infoCol.confidenceLabel == "Collecting"
		and infoCol.windowTag == "Last 24h (2h collected)",
		"collecting GetSalesDisplayInfo exact")

	-- Day-1 item with 2h tracked and confidence=1 (274274: 17h -> immediately visible, no 3h limit)
	local infoNew17 = ns.GetSalesDisplayInfo(274274, econ)
	check(infoNew17 ~= nil and infoNew17.isCollecting == false
		and math.abs((infoNew17.salesPerDay or 0) - 173.8) < 1e-3
		and infoNew17.confidenceLabel == "Day 1"
		and infoNew17.windowTag == "Last 24h (17h collected)"
		and infoNew17.shortWindowTag == "17h / 24h",
		"Day-1 item renders Last 24h (17h collected) immediately")

	-- Observed-zero item (990101: listed qty=12, absent from VELOCITY, fresh, not truncated)
	local infoZero = ns.GetSalesDisplayInfo(990101, econ)
	check(infoZero ~= nil and infoZero.salesPerDay == 0 and infoZero.sourceKey == "snapshot_zero"
		and infoZero.scopeLabel == "AH Snapshots (0 sold)" and infoZero.confidenceLabel == "High"
		and infoZero.itemObsHours == 168,
		"observed_zero resolves 0.0/d with High confidence and 168h tracked")

	-- Advance clock past 48h (172800s) after updatedAt (baseNow - 1020):
	-- Keep local AH scans fresh for 13511, NO local scans for 274274 or 990101!
	curNow = baseNow + 175000
	MerchantMasterDB.ahHistory[econ][13511] = {
		{ t = curNow - 7200, p = 40000, q = 30 },
		{ t = curNow - 3600, p = 41000, q = 28 },
		{ t = curNow - 600,  p = 42000, q = 26 },
	}
	-- Do NOT call InvalidatePriceCache: snapStaleAt cache guard MUST trigger automatically!
	local infoLocalFallback = ns.GetSalesDisplayInfo(13511, econ)
	check(infoLocalFallback ~= nil and infoLocalFallback.sourceKey == "local_scan"
		and infoLocalFallback.scopeLabel == "Local AH Scans (Est.)"
		and type(infoLocalFallback.localSpanHours) == "number" and infoLocalFallback.localSpanHours > 1.5,
		"crossing 48h snapStaleAt transitions to local_scan when valid local scans exist")

	local infoStale = ns.GetSalesDisplayInfo(274274, econ)
	check(infoStale ~= nil and infoStale.sourceKey == "snapshot_stale"
		and infoStale.scopeLabel == "AH Snapshots (Stale)"
		and infoStale.confidenceLabel == "Low" and infoStale.isStale == true,
		"crossing 48h without local scans transitions to snapshot_stale")
	near(infoStale.salesPerDay, 173.8, 1e-3, "snapshot_stale preserves last snapshot rate")

	-- Observed-zero MUST be blocked when snapshot is stale (>48h)
	local infoZeroStale = ns.GetSalesDisplayInfo(990101, econ)
	check(infoZeroStale ~= nil and infoZeroStale.salesPerDay == nil and infoZeroStale.sourceKey == "none",
		"observedZero blocked when snapshot is stale (>48h)")

	-- Reset clock to fresh and verify velocityTruncated=true blocks observedZero
	curNow = baseNow
	MerchantMasterDB.ahHistory[econ][13511] = nil
	env.loadSyntheticSnapshots({
		econ = econ,
		updatedAt = curNow - 600,
		velocityObsHours = 166,
		velocityTotalHoursX10 = 1683,
		velocityTruncated = true,
		items = {
			[990101] = { minBuyout = 15000, marketValue = 15000, historical = 15000, qty = 12, numAuctions = 3 },
			[13511] = {
				minBuyout = 40000, marketValue = 42000, historical = 41000, qty = 296, numAuctions = 30,
				dailySold = 349.3, obsHours = 168, confidence = 3, raw7d = 3724,
				est24hSold = 462.0, denomHours = 168.3, isCommodity = true, isNewItem = false, has24h = true,
			},
		},
	})
	local metaTrunc = ns.Pricing.GetSnapshotMeta(econ)
	check(metaTrunc and metaTrunc.velocityTruncated == true, "GetSnapshotMeta reflects velocityTruncated=true")
	local infoTruncZero = ns.GetSalesDisplayInfo(990101, econ)
	check(infoTruncZero ~= nil and infoTruncZero.salesPerDay == nil and infoTruncZero.sourceKey == "none",
		"observedZero blocked when velocityTruncated=true")

	-- Personal 7d upward-only floor via Analytics.Model
	local savedAnalytics = ns.Analytics
	local mockSold = 14 -- 2.0/d (< 349.3/d)
	ns.Analytics = {
		Store = {
			ahSalesVersion = 1, accountingVersion = 1, _trackedAccountingVersion = 1,
			db = { stats = { firstLive = { ["Normal-Horde-Test"] = curNow - 10 * 86400 } } },
			DeriveEcon = function(c) return c:match("^([^%-]+%-[^%-]+)") end,
		},
		Model = {
			generation = 1,
			GetItemStats = function() return nil end,
			Compute = function()
				return {
					rows = {
						{ itemID = 13511, ahSold = mockSold, sold = mockSold, expired = 2, ahSellThrough = 0.95 },
						{ itemID = 990101, ahSold = 21, sold = 21, expired = 0, ahSellThrough = 1.0 },
					},
				}
			end,
		},
	}
	ns.InvalidatePriceCache()
	local infoNoFloor = ns.GetSalesDisplayInfo(13511, econ)
	near(infoNoFloor.salesPerDay, 349.3, 1e-3, "personal 2.0/d never lowers 349.3/d realm rate")
	check(infoNoFloor.sourceKey == "snapshot" and infoNoFloor.isPersonalFloored == false,
		"lower personal rate preserves snapshot sourceKey")

	-- Personal-only item (990101 has 21 sold = 3.0/d, no realm velocity) -> personal_floor!
	local infoFloorOnly = ns.GetSalesDisplayInfo(990101, econ)
	near(infoFloorOnly.salesPerDay, 3.0, 1e-3, "personal 3.0/d floors unknown realm item")
	check(infoFloorOnly.sourceKey == "personal_floor" and infoFloorOnly.isPersonalFloored == true
		and infoFloorOnly.scopeLabel == "Your AH Sales (Floor)" and infoFloorOnly.confidenceLabel == "High",
		"personal_floor fields exact for 21 sold (pSold>=5 -> High)")

	-- Raise 13511 personal sales to 3500/7d = 500/d (> 349.3/d) -> lifts upward!
	mockSold = 3500
	ns.Analytics.Store.ahSalesVersion = 2
	ns.Analytics.Store.accountingVersion = 2
	ns.Analytics.Store._trackedAccountingVersion = 2
	local infoFloorUp = ns.GetSalesDisplayInfo(13511, econ)
	near(infoFloorUp.salesPerDay, 500.0, 1e-3, "personal 500/d lifts above 349.3/d realm rate")
	check(infoFloorUp.sourceKey == "personal_floor" and infoFloorUp.isPersonalFloored == true
		and infoFloorUp.marketSourceKey == "snapshot",
		"personal_floor preserves marketSourceKey='snapshot'")
	ns.Analytics = savedAnalytics

	-- ns.GetDailySold monkey-patch hook works live without cache interference
	local origDaily = ns.GetDailySold
	local patchVal = 77.5
	ns.GetDailySold = function(id) if id == 998877 then return patchVal end end
	local infoOv1 = ns.GetSalesDisplayInfo(998877, econ)
	near(infoOv1.salesPerDay, 77.5, 1e-3, "ns.GetDailySold monkey-patch honored live (#1)")
	patchVal = 99.25
	local infoOv2 = ns.GetSalesDisplayInfo(998877, econ)
	near(infoOv2.salesPerDay, 99.25, 1e-3, "ns.GetDailySold monkey-patch skips cache and updates live (#2)")
	ns.GetDailySold = origDaily
	ns.InvalidatePriceCache()
end

-- =============================================================================
-- 3. Cross-Tab Parity: RecipeStats == AllItemsModel == Watchlist (Recipe & Item)
-- =============================================================================
do
	curNow = baseNow
	env.clearSyntheticSnapshots()
	env.loadSyntheticSnapshots({
		econ = econ,
		updatedAt = curNow - 1020,
		velocityObsHours = 166,
		velocityTotalHoursX10 = 1683,
		velocityTruncated = false,
		items = {
			[sampleID] = {
				minBuyout = 25000, marketValue = 25000, historical = 25000, qty = 20, numAuctions = 5,
				dailySold = 42.5, obsHours = 168, confidence = 3, raw7d = 320,
				est24hSold = 50.0, denomHours = 168.0, isCommodity = true, isNewItem = false, has24h = true,
			},
		},
	})
	MerchantMasterDB.priceSource = "auto"
	ns.InvalidatePriceCache()
	ns.RecipeStats.Invalidate("parity")

	local ctx = {
		profMap = {}, repState = { standing = 4 }, ownedCounts = {}, trainerCosts = {},
		economy = econ, charKey = "Normal-Horde-Parity", now = curNow,
	}
	local rRow = ns.RecipeStats.Get(sampleRec, ctx)
	check(rRow ~= nil, "RecipeStats row built")
	near(rRow.salesPerDay, 42.5, 1e-3, "RecipeStats salesPerDay")
	check(rRow.salesScope == "AH Snapshots (Est.)", "RecipeStats salesScope")

	local ai = ns.AllItemsModel
	check(ai and type(ai.EvaluateItem) == "function", "AllItemsModel.EvaluateItem present")
	local aiRow = ai.EvaluateItem({
		itemID = sampleID, name = rRow.name, prof = sampleRec.prof, bop = false,
		usedInCount = 0, usedInRecipes = {}, bestRecipe = sampleRec,
	}, ctx, { econ = econ })
	check(aiRow ~= nil, "AllItemsModel row built")
	near(aiRow.salesPerDay, rRow.salesPerDay, 1e-6, "AllItemsModel salesPerDay matches RecipeStats")
	check(aiRow.salesScope == rRow.salesScope, "AllItemsModel salesScope matches RecipeStats")
	near(aiRow.turnoverPerDay, rRow.turnoverPerDay, 1e-3, "AllItemsModel turnoverPerDay matches RecipeStats")

	local W = ns.Watchlist
	check(W and type(W.EvaluateRows) == "function", "Watchlist public API accessible")
	W.Clear()
	W.Add({ kind = "recipe", recipe = sampleRec })
	W.Add({ kind = "item", itemID = sampleID })
	local wRows = W.EvaluateRows(ctx)
	local wRecRow, wItemRow = nil, nil
	for _, wr in ipairs(wRows or {}) do
		if wr.kind == "recipe" and wr.outputItemID == sampleID then wRecRow = wr
		elseif wr.kind == "item" and wr.itemID == sampleID then wItemRow = wr end
	end
	check(wRecRow ~= nil and wItemRow ~= nil, "Watchlist recipe and item rows built via EvaluateRows")
	near(wRecRow.salesPerDay, rRow.salesPerDay, 1e-6, "Watchlist recipe salesPerDay matches RecipeStats")
	near(wItemRow.salesPerDay, rRow.salesPerDay, 1e-6, "Watchlist item salesPerDay matches RecipeStats")
	check(wRecRow.salesScope == rRow.salesScope and wItemRow.salesScope == rRow.salesScope,
		"Watchlist recipe and item salesScope match RecipeStats")
	near(wRecRow.turnoverPerDay, rRow.turnoverPerDay, 1e-3, "Watchlist recipe turnoverPerDay matches RecipeStats")
	near(wItemRow.turnoverPerDay, rRow.turnoverPerDay, 1e-3, "Watchlist item turnoverPerDay matches RecipeStats")
	W.Clear()
end

-- =============================================================================
-- 4. Theme Pure-ASCII Formatter & AddSalesPerDayBlock across ALL 8 sourceKeys
-- =============================================================================
do
	local T = ns.Theme
	check(T and type(T.FormatAgeShort) == "function"
		and type(T.BuildSalesPerDayLines) == "function"
		and type(T.AddSalesPerDayBlock) == "function"
		and type(T.SALES_COLUMN_HINT) == "string",
		"UI_Theme exposes v2 Sales/Day formatter API")
	assertPureAscii(T.SALES_COLUMN_HINT, "Theme.SALES_COLUMN_HINT")
	check(T.FormatAgeShort(25) == "<1m ago", "FormatAgeShort <1m")
	check(T.FormatAgeShort(1020) == "17m ago", "FormatAgeShort 17m")
	check(T.FormatAgeShort(7500) == "2h 5m ago", "FormatAgeShort 2h 5m")
	check(T.FormatAgeShort(3 * 86400 + 4 * 3600) == "3d 4h ago", "FormatAgeShort 3d 4h")

	-- Test all 8 states + legacy 4-field + new <24h launch damped + numMade=2
	local savedDisplay = ns.GetSalesDisplayInfo
	local stateFixtures = {
		{
			name = "snapshot_new_launch",
			info = {
				itemID = 274274, econKey = econ, salesPerDay = 173.8, marketDailySold = 173.8,
				personalDailySold = 0, sourceKey = "snapshot", scopeLabel = "AH Snapshots (Est.)",
				shortScopeLabel = "AH Snap Est.", confidenceLabel = "Day 1",
				windowTag = "Last 24h (17h collected)", shortWindowTag = "17h / 24h",
				isCollecting = false, isPersonalFloored = false, isStale = false,
				isNewItem = true, isCommodity = true, has24h = false,
				itemObsHours = 17, velocityObsHours = 166, snapAgeSec = 1020,
				snapRaw7d = 211, est24hSold = nil, denomHours = 24.0, estSold = 173.8,
				personalSold7d = 0, personalExpired7d = 0,
			},
			mustContainDetailed = {
				"Est. Sales / Day | 173.8 / day",
				"Source | AH Snapshots (Est.) | 17m ago",
				"Window | Last 24h (17h collected)",
				"Removed from AH (17h) | 211",
				"Est. Sold (filtered) | 173.8",
				"Calculation | 173.8 / 1 day = 173.8 /day",
				"Disclaimer: Estimated from Blizzard AH snapshots (no actual sales numbers are available).",
			},
			mustNotContainDetailed = { "Your AH (7d)", "launch-damped", "3h", "3 diffs", "Building day 1: " },
		},
		{
			name = "snapshot_established_with_personal",
			numMade = 2,
			info = {
				itemID = 13511, econKey = econ, salesPerDay = 349.3, marketDailySold = 349.3,
				personalDailySold = 6.0, sourceKey = "snapshot", scopeLabel = "AH Snapshots (Est.)",
				shortScopeLabel = "AH Snap Est.", confidenceLabel = "High",
				windowTag = "7d avg", shortWindowTag = "7d avg",
				isCollecting = false, isPersonalFloored = false, isStale = false,
				isNewItem = false, isCommodity = true, has24h = true,
				itemObsHours = 168, velocityObsHours = 166, snapAgeSec = 1020,
				snapRaw7d = 3724, est24hSold = 462.0, denomHours = 168.3, estSold = (349.3 * 168.3) / 24,
				personalSold7d = 42, personalExpired7d = 2, personalSellThrough = 0.95,
			},
			mustContainDetailed = {
				"Est. Sales / Day | 349.3 / day",
				"Crafts / Day | ~174.7 / day (2x output)",
				"Source | AH Snapshots (Est.) | 17m ago",
				"Window | 7-day avg | High",
				"Last 24h | 462.0 / day (+32%)",
				"Removed from AH (7d) | 3,724",
				"Calculation | 2,449.5 / 7.0d = 349.3 /day",
				"Your AH (7d) | 42 sold / 2 exp (6.0/d, 95%)",
				"Your Share | 1.7% realm",
				"Disclaimer: Estimated from Blizzard AH snapshots (no actual sales numbers are available).",
			},
		},
		{
			name = "snapshot_legacy4",
			info = {
				itemID = 13468, econKey = econ, salesPerDay = 24.5, marketDailySold = 24.5,
				personalDailySold = 0, sourceKey = "snapshot", scopeLabel = "AH Snapshots (Est.)",
				shortScopeLabel = "AH Snap Est.", confidenceLabel = "High",
				windowTag = "2.0d tracked", shortWindowTag = "2.0d",
				isCollecting = false, isPersonalFloored = false, isStale = false,
				isNewItem = false, isCommodity = false, has24h = false,
				itemObsHours = 48, velocityObsHours = 48, snapAgeSec = 600,
				snapRaw7d = 171, est24hSold = nil, denomHours = nil, estSold = nil,
				personalSold7d = 0, personalExpired7d = 0,
			},
			mustContainDetailed = {
				"Removed from AH (48h) | 171",
				"Calculation | Cancel-filtered = 24.5 /day",
			},
			mustNotContainDetailed = { "Your AH (7d)" },
		},
		{
			name = "snapshot_zero",
			info = {
				itemID = 990101, econKey = econ, salesPerDay = 0.0, marketDailySold = 0.0,
				personalDailySold = 0, sourceKey = "snapshot_zero", scopeLabel = "AH Snapshots (0 sold)",
				shortScopeLabel = "AH Snap 0", confidenceLabel = "High",
				windowTag = "7d avg", shortWindowTag = "7d avg",
				isCollecting = false, isPersonalFloored = false, isStale = false,
				itemObsHours = 168, snapAgeSec = 1020, personalSold7d = 0, personalExpired7d = 0,
			},
			mustContainDetailed = {
				"Est. Sales / Day | 0.0 / day",
				"Source | AH Snapshots (0 sold) | 17m ago",
				"Removed from AH (7d) | 0",
				"Calculation | 0 sales observed = 0.0 /day",
			},
			mustNotContainDetailed = { "Your AH (7d)" },
		},
		{
			name = "snapshot_stale",
			info = {
				itemID = 274274, econKey = econ, salesPerDay = 12.0, marketDailySold = 12.0,
				personalDailySold = 0, sourceKey = "snapshot_stale", scopeLabel = "AH Snapshots (Stale)",
				shortScopeLabel = "AH Snap Stale", confidenceLabel = "Low",
				windowTag = "7d avg", shortWindowTag = "7d avg",
				isCollecting = false, isPersonalFloored = false, isStale = true,
				itemObsHours = 168, snapAgeSec = 3 * 86400 + 4 * 3600,
				snapRaw7d = 84, denomHours = 168.0, estSold = 84.0,
				personalSold7d = 0, personalExpired7d = 0,
			},
			mustContainDetailed = {
				"Source | AH Snapshots (Stale) | 3d 4h ago",
				"Status | Snapshot >48h old (3d 4h ago)",
				"Calculation | 84.0 / 7.0d = 12.0 /day",
			},
		},
		{
			name = "local_scan",
			info = {
				itemID = 13511, econKey = econ, salesPerDay = 12.4, marketDailySold = 12.4,
				personalDailySold = 0, sourceKey = "local_scan", scopeLabel = "Local AH Scans (Est.)",
				shortScopeLabel = "Local Scan", confidenceLabel = "Low",
				windowTag = "4 scan pairs, 38.0h", shortWindowTag = "4 scan pairs",
				isCollecting = false, isPersonalFloored = false, isStale = true,
				itemObsHours = 38.0, localScanPairs = 4, localSpanHours = 38.0,
				personalSold7d = 0, personalExpired7d = 0,
			},
			mustContainDetailed = {
				"Est. Sales / Day | 12.4 / day",
				"Source | Local AH Scans (Est.)",
				"Window | 4 scan pairs, 38.0h | Low",
				"Calculation | Supply drops (4 scan pairs, 38.0h)",
			},
		},
		{
			name = "personal_floor",
			info = {
				itemID = 13511, econKey = econ, salesPerDay = 3.0, marketDailySold = 1.2,
				personalDailySold = 3.0, sourceKey = "personal_floor", scopeLabel = "Your AH Sales (Floor)",
				shortScopeLabel = "Your Sales Floor", confidenceLabel = "High",
				windowTag = "7d personal min", shortWindowTag = "7d personal",
				isCollecting = false, isPersonalFloored = true, isStale = false,
				itemObsHours = 168, personalSold7d = 21, personalExpired7d = 1, personalSellThrough = 0.95,
			},
			mustContainDetailed = {
				"Source | Your AH Sales (Floor)",
				"Window | 7d personal floor | High",
				"Realm Estimate | 1.2 / day",
				"Calculation | Your 7d sales (3.0/d) set floor",
			},
			mustNotContainDetailed = { "Your Share" },
		},
		{
			name = "tsm",
			info = {
				itemID = 13511, econKey = econ, salesPerDay = 8.0, marketDailySold = 8.0,
				personalDailySold = 0, sourceKey = "tsm", scopeLabel = "TSM Region (Opt-In)",
				shortScopeLabel = "TSM Region", confidenceLabel = "Low",
				windowTag = "Regional avg", shortWindowTag = "Regional",
				isCollecting = false, isPersonalFloored = false, isStale = false,
				personalSold7d = 0, personalExpired7d = 0,
			},
			mustContainDetailed = {
				"Source | TSM Region (Opt-In)",
				"Window | Regional avg | Opt-In",
				"Calculation | Opt-in TSM regional avg",
			},
		},
		{
			name = "collecting",
			info = {
				itemID = 274276, econKey = econ, salesPerDay = nil, marketDailySold = nil,
				personalDailySold = 0, sourceKey = "collecting", scopeLabel = "AH Snapshots (Collecting)",
				shortScopeLabel = "Collecting", confidenceLabel = "Collecting",
				windowTag = "Last 24h (2h collected)", shortWindowTag = "2h / 24h",
				isCollecting = true, isPersonalFloored = false, isStale = false,
				itemObsHours = 2, snapAgeSec = 1020, personalSold7d = 0, personalExpired7d = 0,
			},
			mustContainDetailed = {
				"Est. Sales / Day | Collecting...",
				"Source | AH Snapshots (Collecting) | 17m ago",
				"Window | Last 24h (2h collected)",
				"Calculation | Building day 1 (2h)",
			},
			mustNotContainDetailed = { "3 hourly", "3 diffs", "Your AH (7d)" },
		},
		{
			name = "none",
			info = {
				itemID = 999999, econKey = econ, salesPerDay = nil, marketDailySold = nil,
				personalDailySold = 0, sourceKey = "none", scopeLabel = "No data",
				shortScopeLabel = "No data", confidenceLabel = "None",
				windowTag = "No data", shortWindowTag = "No data",
				isCollecting = false, isPersonalFloored = false, isStale = false,
				personalSold7d = 0, personalExpired7d = 0,
			},
			mustContainDetailed = {
				"Est. Sales / Day | No data",
				"Window | No data",
				"Calculation | No AH snapshots or scans yet",
			},
			mustNotContainDetailed = { "Your AH (7d)" },
		},
	}

	for _, fx in ipairs(stateFixtures) do
		ns.GetSalesDisplayInfo = function() return fx.info end
		local compactLines = T.BuildSalesPerDayLines(fx.info.itemID, { mode = "compact", numMade = fx.numMade, shiftHint = true })
		local compactJoined = joinLines(compactLines)
		check(compactJoined:find("Est. Sales/Day", 1, true) ~= nil, fx.name .. " compact has Est. Sales/Day")
		check(compactJoined:find("Hold Shift for Sales/d breakdown", 1, true) ~= nil, fx.name .. " compact has Shift hint")

		local detLines = T.BuildSalesPerDayLines(fx.info.itemID, { mode = "detailed", numMade = fx.numMade })
		local detJoined = joinLines(detLines)
		for _, needle in ipairs(fx.mustContainDetailed or {}) do
			check(detJoined:find(needle, 1, true) ~= nil,
				fx.name .. " detailed missing '" .. needle .. "' in:\n" .. detJoined)
		end
		for _, banned in ipairs(fx.mustNotContainDetailed or {}) do
			check(detJoined:find(banned, 1, true) == nil,
				fx.name .. " detailed must NOT contain '" .. banned .. "'")
		end
	end

	-- Verify AddSalesPerDayBlock standalone owner mode vs append mode
	ns.GetSalesDisplayInfo = function() return stateFixtures[1].info end
	local calls = { setOwner = 0, clear = 0, show = 0, lines = {} }
	local mockTip = {
		SetOwner = function() calls.setOwner = calls.setOwner + 1 end,
		ClearLines = function() calls.clear = calls.clear + 1 end,
		Show = function() calls.show = calls.show + 1 end,
		AddLine = function(_, txt) calls.lines[#calls.lines + 1] = tostring(txt) end,
		AddDoubleLine = function(_, l, r) calls.lines[#calls.lines + 1] = tostring(l) .. " | " .. tostring(r) end,
	}
	T.AddSalesPerDayBlock(mockTip, 274274, { mode = "compact", shiftHint = "cell" })
	check(calls.setOwner == 0 and calls.clear == 0 and calls.show == 0 and #calls.lines >= 3,
		"AddSalesPerDayBlock append mode does not call SetOwner/ClearLines/Show")
	calls.lines = {}
	T.AddSalesPerDayBlock(mockTip, 274274, { owner = {}, mode = "detailed", title = "Flask of Natural Aggression" })
	check(calls.setOwner == 1 and calls.clear == 1 and calls.show == 1 and calls.lines[1] == "Flask of Natural Aggression",
		"AddSalesPerDayBlock standalone owner mode sets owner, clears, adds title, and shows")
	ns.GetSalesDisplayInfo = savedDisplay
end

-- =============================================================================
-- 5. Goblin Finance Proxy Non-Display, Non-Velocity Preservation, Sniper & StockBook
-- =============================================================================
do
	local T20 = ns.GoblinFinanceTop20
	check(T20 and type(T20.BuildTop20Snapshot) == "function", "GoblinFinanceTop20 public API available")

	local function encB32(n)
		local chars = "0123456789ABCDEFGHIJKLMNOPQRSTUV"
		n = math.max(0, math.floor(tonumber(n) or 0))
		if n == 0 then return "0" end
		local out = {}
		while n > 0 do
			local r = n % 32
			out[#out + 1] = chars:sub(r + 1, r + 1)
			n = math.floor(n / 32)
		end
		local rev = {}
		for i = #out, 1, -1 do rev[#rev + 1] = out[i] end
		return table.concat(rev)
	end

	-- Case A: Non-velocity economy (hasRealmVelocity == false -> listing_proxy kept numeric for ranking,
	-- NEVER rendered as observed /day in tipLines!)
	env.clearSyntheticSnapshots()
	curNow = baseNow
	local noVelEcon = "PvP-Alliance"
	local flipDepth = "16203:" .. encB32(80000) .. "," .. encB32(8) .. "|" .. encB32(120000) .. "," .. encB32(32)
	env.loadSyntheticSnapshots({
		econ = noVelEcon,
		updatedAt = curNow - 600,
		velocityObsHours = 0,
		velocityCount = 0,
		depthCount = 1,
		depth = flipDepth,
		items = {
			-- Tradeable enchanting mat with flip depth and NO velocity feed -> listing_proxy!
			[16203] = { minBuyout = 80000, marketValue = 120000, historical = 120000, qty = 40, numAuctions = 6 },
			[13464] = { minBuyout = 12000, marketValue = 16000,  historical = 16000,  qty = 60, numAuctions = 8 },
		},
	})
	T20.Invalidate()
	local noVelSnap = T20.BuildTop20Snapshot({ econKey = noVelEcon, now = curNow, force = true })
	check(noVelSnap ~= nil and type(noVelSnap.buyRows) == "table" and #noVelSnap.buyRows >= 1,
		"non-velocity economy retains numeric listing_proxy weights and builds non-empty buyRows")
	for _, br in ipairs(noVelSnap.buyRows) do
		check(type(br.score) == "number" and br.score == br.score and br.score >= 0,
			"non-velocity buyRow has finite numeric score")
		check(br.velSource == "listing_proxy", "non-velocity buyRow tags velSource='listing_proxy', got " .. tostring(br.velSource))
		local tipJoined = table.concat(br.tipLines or {}, "\n")
		assertPureAscii(tipJoined, "noVel buyRow tipLines")
		check(tipJoined:find("Est. Demand: N/A (supply-ranked; no hourly sales feed)", 1, true) ~= nil,
			"listing_proxy buyRow tipLines show N/A instead of proxy /day rate:\n" .. tipJoined)
		check(tipJoined:find("Est. Demand: " .. string.format("%.1f/day", br.estDailySold or 0), 1, true) == nil,
			"listing_proxy buyRow tipLines must NEVER leak proxy estDailySold as /day")
	end

	-- Also test anchored mode (no snapshots & no ahPrices -> velSource == 'anchored', never leaks proxy /day)
	env.clearSyntheticSnapshots()
	T20.Invalidate()
	local ancSnap = T20.BuildTop20Snapshot({ econKey = "Hardcore-Alliance", now = curNow, force = true })
	check(ancSnap ~= nil and type(ancSnap.buyRows) == "table" and #ancSnap.buyRows >= 1,
		"anchored fallback economy builds non-empty buyRows")
	for _, br in ipairs(ancSnap.buyRows) do
		check(br.velSource == "anchored", "anchored buyRow tags velSource='anchored'")
		local tipJoined = table.concat(br.tipLines or {}, "\n")
		assertPureAscii(tipJoined, "anchored buyRow tipLines")
		check(tipJoined:find("Est. Demand: N/A (supply-ranked; no hourly sales feed)", 1, true) ~= nil,
			"anchored buyRow tipLines show N/A instead of proxy /day")
	end

	-- Case B: Live velocity economy -> live snapshot row shows AH Snap Est. + New 17h + Velocity Note,
	-- and observed_zero item gets 0.0 (excluded from Buy Top 20 instead of getting a fake listing proxy!)
	env.clearSyntheticSnapshots()
	curNow = baseNow
	local liveDepth = "16203:" .. encB32(80000) .. "," .. encB32(10) .. "|" .. encB32(120000) .. "," .. encB32(30)
		.. ";13464:" .. encB32(12000) .. "," .. encB32(10) .. "|" .. encB32(20000) .. "," .. encB32(30)
	env.loadSyntheticSnapshots({
		econ = econ,
		updatedAt = curNow - 600,
		velocityObsHours = 166,
		velocityTotalHoursX10 = 1683,
		velocityTruncated = false,
		depthCount = 2,
		depth = liveDepth,
		items = {
			[16203] = {
				minBuyout = 80000, marketValue = 120000, historical = 120000, qty = 141, numAuctions = 12,
				dailySold = 173.8, obsHours = 17, confidence = 1, raw7d = 211,
				est24hSold = 173.8, denomHours = 23.0, isCommodity = true, isNewItem = true, has24h = true,
			},
			[13464] = {
				minBuyout = 12000, marketValue = 20000, historical = 20000, qty = 40, numAuctions = 5,
				-- absent from VELOCITY on velocity economy -> observed_zero (0.0/d) -> must NOT enter Buy Top 20!
			},
			[sampleID] = {
				minBuyout = 50000, marketValue = 50000, historical = 50000, qty = 20, numAuctions = 4,
				dailySold = 173.8, obsHours = 17, confidence = 1, raw7d = 211,
				est24hSold = 173.8, denomHours = 23.0, isCommodity = true, isNewItem = true, has24h = true,
			},
			[274276] = {
				minBuyout = 52000, marketValue = 52000, historical = 52000, qty = 18, numAuctions = 4,
				dailySold = 0, obsHours = 2, confidence = 0, raw7d = 3,
				est24hX1000 = 0, denomHours = 12.0, flags = 3, emitVelocity = true,
			},
		},
	})
	T20.Invalidate()
	local liveSnap = T20.BuildTop20Snapshot({ econKey = econ, now = curNow, force = true })
	check(liveSnap ~= nil and type(liveSnap.buyRows) == "table", "live velocity Top20 snapshot built")
	local foundLive16203, foundObsZero13464 = nil, false
	for _, br in ipairs(liveSnap.buyRows) do
		if br.itemID == 16203 then foundLive16203 = br end
		if br.itemID == 13464 then foundObsZero13464 = true end
	end
	check(foundLive16203 ~= nil and foundLive16203.velSource == "live" and foundLive16203.velIsNew == true,
		"live buyRow #16203 carries velSource='live' and velIsNew=true")
	check(not foundObsZero13464,
		"observed_zero item #13464 gets 0.0 on velocity economy (never listing proxy) and stays out of Buy Top 20")
	local liveTipJoined = table.concat(foundLive16203.tipLines or {}, "\n")
	assertPureAscii(liveTipJoined, "live buyRow tipLines")
	check(liveTipJoined:find("Est. Demand: 173.8/day (AH Snap Est., Day 1 (17h);", 1, true) ~= nil,
		"live buyRow tipLines show AH Snap Est. and Day 1 (17h):\n" .. liveTipJoined)
	check(liveTipJoined:find("Velocity Note: Hourly Blizzard AH snapshot estimate", 1, true) ~= nil,
		"live buyRow tipLines include Blizzard API Velocity Note")

	-- Verify GoblinFinanceModel builds cleanly on velocity economy
	if ns.GoblinFinanceModel and type(ns.GoblinFinanceModel.BuildSnapshot) == "function" then
		local gfmSnap = ns.GoblinFinanceModel.BuildSnapshot({ econKey = econ, now = curNow, force = true })
		check(gfmSnap ~= nil and type(gfmSnap.market) == "table", "GoblinFinanceModel builds cleanly on velocity economy")
	end

	-- SniperEngine & StockBookModel confidence==0 and <24h launch window guards
	local sDaily, _, sSrc, sConf = ns.SniperEngine.GetItemDemand(16203, econ)
	near(sDaily, 173.8, 1e-3, "SniperEngine returns canonical daily rate")
	check(sSrc == "AH Snapshots (Est.)" and type(sConf) == "number" and sConf >= 1,
		"SniperEngine returns canonical scopeLabel and numeric confNum")
	local cDaily, _, _, cConf = ns.SniperEngine.GetItemDemand(274276, econ)
	check(cDaily == 0 and cConf == 0, "SniperEngine guards confidence==0 collecting items cleanly")

	-- Regression: SniperEngine confNum maps string dt.confidence cleanly without snapConfidence short-circuit
	do
		local savedMSD = ns.GetMultiSourceDemand
		ns.GetMultiSourceDemand = function()
			return { effectiveDailySold = 12.0, confidence = "Low", snapConfidence = 3, displayScopeLabel = "AH Snapshots (Stale)" }
		end
		local dStale, _, sStale, cStale = ns.SniperEngine.GetItemDemand(16203, econ)
		check(dStale == 12.0 and sStale == "AH Snapshots (Stale)" and cStale == 1,
			"SniperEngine maps stale dt.confidence='Low' to confNum=1 (not snapConfidence=3), got " .. tostring(cStale))

		ns.GetMultiSourceDemand = function()
			return { effectiveDailySold = 8.0, confidence = "High", snapConfidence = 0, displayScopeLabel = "Your AH Sales (Floor)" }
		end
		local dFloor, _, sFloor, cFloor = ns.SniperEngine.GetItemDemand(16203, econ)
		check(dFloor == 8.0 and sFloor == "Your AH Sales (Floor)" and cFloor == 3,
			"SniperEngine maps non-snapshot dt.confidence='High' to confNum=3 (not snapConfidence=0), got " .. tostring(cFloor))

		ns.GetMultiSourceDemand = function()
			return { effectiveDailySold = 4.0, confidence = "Med", snapConfidence = 0, displayScopeLabel = "Local AH Scans (Est.)" }
		end
		local _, _, _, cMed = ns.SniperEngine.GetItemDemand(16203, econ)
		check(cMed == 2, "SniperEngine maps dt.confidence='Med' to confNum=2, got " .. tostring(cMed))

		ns.GetMultiSourceDemand = function()
			return { effectiveDailySold = 0.0, confidence = "Collecting", snapConfidence = 0, displayScopeLabel = "AH Snapshots (Collecting)" }
		end
		local _, _, _, cCollect = ns.SniperEngine.GetItemDemand(16203, econ)
		check(cCollect == 0, "SniperEngine maps dt.confidence='Collecting' to confNum=0, got " .. tostring(cCollect))

		ns.GetMultiSourceDemand = savedMSD
	end

	-- StockBookModel end-to-end public BuildSnapshot check on <24h launch item
	local sbM = ns.StockBookModel
	check(sbM and type(sbM.AddRecipe) == "function" and type(sbM.BuildSnapshot) == "function",
		"StockBookModel public API available")
	sbM.AddRecipe(sampleRec, econ, { targetQty = 4 })
	sbM.Invalidate(econ)
	local sbSnap = sbM.BuildSnapshot(econ, { now = curNow, force = true })
	local sbRow = sbSnap and sbSnap.byItemID and sbSnap.byItemID[sampleID]
	check(sbRow ~= nil and sbRow.sugDir == "realm" and sbRow.realmIsNewItem == true and sbRow.realmObsHours == 17
		and type(sbRow.sugReason) == "string" and sbRow.sugReason:find("Day 1, 17h tracked", 1, true) ~= nil,
		"StockBookModel annotates Day 1 window in sugReason (got "
			.. tostring(sbRow and sbRow.sugReason) .. ")")
	sbM.RemoveItem(sampleID, econ)
end

_G.time = savedTime
env.clearSyntheticSnapshots()
ns.InvalidatePriceCache()

print(string.format("PASS: test_sales_per_day_v2 (%d assertions)", checks))
