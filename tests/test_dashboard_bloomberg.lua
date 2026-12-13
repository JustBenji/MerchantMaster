-- Verification suite for Bloomberg TV Multi-Pane Workstation Dashboard
-- Tests DashboardBloombergModel + UI_DashboardBloomberg end-to-end with
-- Analytics/Store, UI_Watchlist, MarketScan, UI_DashboardBrief, and MerchantMaster.
local testsDir = (debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./"
local ns, createdFrames, hostEnv = dofile(testsDir .. "host_fixture.lua")
local check = hostEnv.check
local addonDir = hostEnv.addonDir

if not ns.DashboardBloombergModel then
	local chunk, err = loadfile(addonDir .. "DashboardBloombergModel.lua")
	assert(chunk, "load DashboardBloombergModel.lua failed: " .. tostring(err))
	chunk("MerchantMaster", ns)
end
if not ns.DashboardBloomberg then
	local chunk, err = loadfile(addonDir .. "UI_DashboardBloomberg.lua")
	assert(chunk, "load UI_DashboardBloomberg.lua failed: " .. tostring(err))
	chunk("MerchantMaster", ns)
end

local BModel = ns.DashboardBloombergModel
local BUI = ns.DashboardBloomberg
local Brief = ns.DashboardBrief
local Store = ns.Analytics and ns.Analytics.Store
local AModel = ns.Analytics and ns.Analytics.Model
local WL = ns.Watchlist
local MS = ns.MarketScan
local Theme = ns.Theme

check(type(BModel) == "table", "ns.DashboardBloombergModel loaded")
check(type(BUI) == "table", "ns.DashboardBloomberg loaded")
check(type(Store) == "table", "Analytics.Store available")
check(type(WL) == "table", "ns.Watchlist available")
check(type(MS) == "table", "ns.MarketScan available")
check(type(Brief) == "table", "ns.DashboardBrief available")

local ECON = "Normal-Horde"
local CHAR_MAIN = "Normal-Horde-Forever-Thrall Ironfist"
local BASE_NOW = 1794400000
local DAY_SEC = 86400

local function isDescendantOf(frame, ancestor)
	local cur = frame
	local guard = 0
	while cur and guard < 24 do
		if cur == ancestor then return true end
		cur = cur.GetParent and cur:GetParent() or cur._parent
		guard = guard + 1
	end
	return false
end

local function findButtonsIn(ancestor, predicate)
	local found = {}
	for i = 1, #createdFrames do
		local f = createdFrames[i]
		if f and f ~= ancestor and f:GetObjectType() == "Button" and isDescendantOf(f, ancestor) then
			if not predicate or predicate(f) then
				found[#found + 1] = f
			end
		end
	end
	return found
end

local function findButtonByLabel(ancestor, labelText)
	local list = findButtonsIn(ancestor, function(b)
		return b.label and b.label.GetText and b.label:GetText() == labelText
	end)
	return list[1]
end

local function rectsOverlap(a, b)
	if not a or not b then return false end
	local aL, aR = a.x, a.x + a.w
	local aT, aB = a.y, a.y + a.h
	local bL, bR = b.x, b.x + b.w
	local bT, bB = b.y, b.y + b.h
	return (aL < bR - 0.5) and (aR > bL + 0.5) and (aT < bB - 0.5) and (aB > bT + 0.5)
end

local function resetState(nowTs)
	hostEnv.setFixtureNow(nowTs or BASE_NOW)
	_G.MerchantMasterLedgerDB = {}
	Store.Init()
	if WL and WL.Clear then WL.Clear() end
	if BModel and BModel.InvalidateCache then BModel.InvalidateCache() end
	if Brief and Brief.InvalidateCache then Brief.InvalidateCache() end
	if AModel and AModel.Invalidate then AModel.Invalidate() end
	if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
end

local function seedCommonMarket(nowTs, opts)
	opts = opts or {}
	local db = _G.MerchantMasterDB
	db.ahPrices = db.ahPrices or {}
	db.ahPrices[ECON] = db.ahPrices[ECON] or {}
	db.ahPrices[ECON]._scannedAt = nowTs - 180
	db.ahDaily = db.ahDaily or {}
	db.ahDaily[ECON] = {}
	db.ahSnapshots = db.ahSnapshots or {}
	db.ahSnapshots[ECON] = {}
	db.ahHistory = db.ahHistory or {}
	db.ahHistory[ECON] = {}

	local curDay = math.floor(nowTs / DAY_SEC)

	-- Green Lens (spell 12622, item 10504) reagents:
	-- 4304 Thick Leather x8, 1529 Jade x3, 7909 Aquamarine x3, 10286 Heart of the Wild x2, 8153 Wildvine x2
	-- Historical baseline: 8*800 + 3*8000 + 3*12000 + 2*16000 + 2*25800 = 6400 + 24000 + 36000 + 32000 + 51600 = 150000c (15g)
	-- Live spiked cost: Wildvine jumps 25800 -> 51600 (+100%, +51600c impact on 2x) -> total 200000c (20g, +33.3%)
	local thickCur = opts.thickCur or 600
	local wildvineCur = opts.wildvineCur or 51600
	local dreamfoilCur = opts.dreamfoilCur or 2600
	local silversageCur = opts.silversageCur or 5200
	local crystalVialCur = opts.crystalVialCur or 500

	local priceMap = {
		[10504] = { cur = 265000, base = 248000, qty = 7 },   -- Green Lens
		[4304]  = { cur = thickCur, base = 800, qty = 140 },  -- Thick Leather
		[1529]  = { cur = 8000, base = 8000, qty = 28 },      -- Jade
		[7909]  = { cur = 12000, base = 12000, qty = 22 },    -- Aquamarine
		[10286] = { cur = 16000, base = 16000, qty = 19 },    -- Heart of the Wild
		[8153]  = { cur = wildvineCur, base = 25800, qty = 14 }, -- Wildvine (top cost driver)
		[13454] = { cur = 78000, base = 74000, qty = 18 },    -- Greater Arcane Elixir
		[13463] = { cur = dreamfoilCur, base = 4200, qty = 64 }, -- Dreamfoil
		[13465] = { cur = silversageCur, base = 6800, qty = 42 }, -- Mountain Silversage
		[8925]  = { cur = crystalVialCur, base = 500, qty = 100 }, -- Crystal Vial
		[13512] = { cur = 685000, base = 610000, qty = 9 },   -- Flask of Supreme Power
		[13452] = { cur = 69000, base = 64000, qty = 24 },    -- Elixir of the Mongoose
	}

	local dailyCurves = { 0.96, 1.02, 0.99, 1.04, 0.98, 1.01 }
	local volCurves = { 0.85, 1.10, 0.95, 1.25, 0.90, 1.05 }

	for id, spec in pairs(priceMap) do
		db.ahPrices[ECON][id] = { price = spec.cur, qty = spec.qty, at = nowTs - 180 }

		-- 7d daily points (d = curDay-6 .. curDay)
		local daily = {}
		for dIdx = 1, 6 do
			local d = curDay - (7 - dIdx)
			daily[#daily + 1] = {
				d = d,
				lastP = math.floor(spec.base * dailyCurves[dIdx] + 0.5),
				lastQ = math.max(2, math.floor(spec.qty * volCurves[dIdx] + 0.5)),
				at = nowTs - (7 - dIdx) * DAY_SEC,
			}
		end
		daily[#daily + 1] = {
			d = curDay,
			lastP = spec.cur,
			lastQ = spec.qty,
			at = nowTs - 180,
		}
		db.ahDaily[ECON][id] = daily

		-- 24h snapshot points (every 3h -> 8 points) with supply volume
		local snap = {}
		local hourOffsets = { -21, -18, -15, -12, -9, -6, -3, 0 }
		for hIdx, hOff in ipairs(hourOffsets) do
			local ts = (hOff == 0) and (nowTs - 180) or (nowTs + hOff * 3600)
			local p = (hOff == 0) and spec.cur or math.floor(spec.base * (0.94 + hIdx * 0.014) + 0.5)
			local q = (hOff == 0) and spec.qty or math.max(3, math.floor(spec.qty * (0.75 + (hIdx % 4) * 0.18) + 0.5))
			snap[#snap + 1] = ts
			snap[#snap + 1] = p
			snap[#snap + 1] = q
		end
		db.ahSnapshots[ECON][id] = snap
	end

	-- Deterministic price bank override matching db.ahPrices[ECON]
	local priceBank = {}
	for id, spec in pairs(priceMap) do
		priceBank[id] = { price = spec.cur, source = "AH Scan" }
	end
	if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
	return priceBank, priceMap
end

local savedOrigGetMarket = ns.GetItemMarketPrice
local savedOrigGetReagent = ns.GetReagentUnitCost
local savedOrigGetListed = ns.GetNumListed
local savedOrigEvalRecipe = ns.EvaluateRecipe

local function installMarketHooks(priceMap)
	ns.GetItemMarketPrice = function(itemID)
		local rec = priceMap[itemID]
		if rec then return rec.cur, "AH Scan" end
		return nil, nil
	end
	ns.GetReagentUnitCost = function(itemID)
		local rec = priceMap[itemID]
		if rec then return rec.cur, "AH Scan", false end
		return nil, nil, false
	end
	ns.GetNumListed = function(itemID)
		local rec = priceMap[itemID]
		if rec then return rec.qty end
		return 0
	end
	ns.EvaluateRecipe = nil
end

local function restoreMarketHooks()
	ns.GetItemMarketPrice = savedOrigGetMarket
	ns.GetReagentUnitCost = savedOrigGetReagent
	ns.GetNumListed = savedOrigGetListed
	ns.EvaluateRecipe = savedOrigEvalRecipe
end

---------------------------------------------------------------------------------------------------
-- 1. Ledger CRAFT Avg Craft Cost + Craft Cost Spike/Drop Headlines + Top Driver Reagent
---------------------------------------------------------------------------------------------------
do
	resetState(BASE_NOW)
	local priceBank, priceMap = seedCommonMarket(BASE_NOW, {
		thickCur = 600,     -- -25% below 800c avg buy
		wildvineCur = 51600, -- +100% spike -> drives Green Lens craft cost 15g -> ~19.84g (+32.3%)
		dreamfoilCur = 2600,
		silversageCur = 5200,
	})
	installMarketHooks(priceMap)

	-- Record 250 crafts of Green Lens (spellID=12622, itemID=10504) at 15g (150000c) avg craft cost
	for i = 1, 10 do
		Store.Append({
			time = BASE_NOW - i * 3600,
			type = "CRAFT",
			char = CHAR_MAIN,
			econ = ECON,
			itemID = 10504,
			qty = 25,
			unit = 150000,
			total = 0,
			cogs = 25 * 150000,
			extra = { spellID = 12622, name = "Green Lens" },
		})
	end

	-- Record 20 crafts of Greater Arcane Elixir (spellID=17573, itemID=13454) at high historical avg 50000c
	-- Live reagents (Dreamfoil x3=7800 + Mountain Silversage x1=5200 + Crystal Vial x1=500 = 13500c -> -73% drop!)
	Store.Append({
		time = BASE_NOW - 7200,
		type = "CRAFT",
		char = CHAR_MAIN,
		econ = ECON,
		itemID = 13454,
		qty = 20,
		unit = 50000,
		total = 0,
		cogs = 20 * 50000,
		extra = { spellID = 17573, name = "Greater Arcane Elixir" },
	})

	-- Record 400x AH_BUY Thick Leather (4304) at 800c avg buy
	for i = 1, 4 do
		Store.Append({
			time = BASE_NOW - (i + 2) * 3600,
			type = "AH_BUY",
			char = CHAR_MAIN,
			econ = ECON,
			itemID = 4304,
			qty = 100,
			unit = 800,
			total = -80000,
			extra = { name = "Thick Leather" },
		})
	end

	-- Record AH_SELL rows so profit & sales headlines populate too
	Store.Append({
		time = BASE_NOW - 1800,
		type = "AH_SELL",
		char = CHAR_MAIN,
		econ = ECON,
		itemID = 10504,
		qty = 3,
		unit = 265000,
		total = 755250,
		cogs = 450000,
		extra = { name = "Green Lens", gross = 795000, fee = 39750 },
	})

	local snap = BModel.BuildSnapshot(ECON, "7d", "all", nil, BASE_NOW, { priceBank = priceBank })
	check(type(snap) == "table", "BuildSnapshot returned table")

	local gl = snap.stocksByKey["recipe:12622"]
	check(gl ~= nil, "Green Lens recipe:12622 present in stock universe")
	check(gl.craftCount == 250, "Green Lens craftCount == 250 (got " .. tostring(gl.craftCount) .. ")")
	check(gl.ledgerAvgCraftCost == 150000, "Green Lens ledgerAvgCraftCost == 150000 (got " .. tostring(gl.ledgerAvgCraftCost) .. ")")
	-- Live craft cost: 8*600 + 3*8000 + 3*12000 + 2*16000 + 2*51600 = 4800 + 24000 + 36000 + 32000 + 103200 = 200000c
	check(gl.craftCost == 200000, "Green Lens live craftCost == 200000c (got " .. tostring(gl.craftCost) .. ")")
	check(gl.craftDeltaCopper == 50000, "Green Lens craftDeltaCopper == +50000c")
	check(gl.craftDeltaPct ~= nil and math.abs(gl.craftDeltaPct - 33.3333) < 0.2,
		"Green Lens craftDeltaPct approx +33.3% (got " .. tostring(gl.craftDeltaPct) .. ")")
	check(gl.topDriverName == "Wildvine", "Green Lens topDriverName is Wildvine (got " .. tostring(gl.topDriverName) .. ")")
	check(gl.topDriverPct ~= nil and gl.topDriverPct > 90, "Wildvine topDriverPct > +90% (got " .. tostring(gl.topDriverPct) .. ")")

	-- Check craft cost jump headline for Green Lens
	local glHeadline, gaeHeadline, thickDealHeadline = nil, nil, nil
	for _, h in ipairs(snap.headlines or {}) do
		if h.id == "cost:recipe:12622" then glHeadline = h end
		if h.id == "cost:recipe:17573" then gaeHeadline = h end
		if h.id == "deal_buy:item:4304" then thickDealHeadline = h end
	end
	check(glHeadline ~= nil, "Green Lens craft cost jump headline generated")
	check(glHeadline.category == "costs" and glHeadline.tone == "bad" and glHeadline.severity == "alert",
		"Green Lens cost spike headline categorized as costs/bad/alert")
	check(glHeadline.title:find("Green Lens", 1, true) ~= nil
		and glHeadline.title:find("up", 1, true) ~= nil
		and glHeadline.title:find("+33.3%", 1, true) ~= nil
		and glHeadline.title:find("250 crafts", 1, true) ~= nil,
		"Green Lens headline states name, up +33.3%, and 250 crafts (got: " .. tostring(glHeadline.title) .. ")")
	check(glHeadline.detail:find("Wildvine", 1, true) ~= nil,
		"Green Lens headline detail names top driver reagent Wildvine (got: " .. tostring(glHeadline.detail) .. ")")

	-- Check craft cost drop headline for Greater Arcane Elixir
	check(gaeHeadline ~= nil, "Greater Arcane Elixir craft cost drop headline generated")
	check(gaeHeadline.category == "costs" and gaeHeadline.tone == "good" and gaeHeadline.severity == "down",
		"Greater Arcane Elixir cost drop headline categorized as costs/good/down")
	check(gaeHeadline.title:find("down", 1, true) ~= nil,
		"Greater Arcane Elixir headline states 'down' (got: " .. tostring(gaeHeadline.title) .. ")")

	-- Check Thick Leather dip below avg buy headline
	check(thickDealHeadline ~= nil, "Thick Leather buy-zone dip headline generated")
	check(thickDealHeadline.category == "deals" and thickDealHeadline.tone == "good",
		"Thick Leather dip headline is deals/good")

	---------------------------------------------------------------------------------------------------
	-- 2. Top AH_BUY Reagent (Thick Leather) Vol vs Min Price Slide (7d + 24h) + refValue/refLabel
	---------------------------------------------------------------------------------------------------
	check(#snap.slides == 4, "Broadcast Stage emits exactly 4 slides")
	local sVol = snap.slides[1]
	check(sVol.id == "vol_price" and sVol.kind == "vol_price", "Slide 1 is vol_price")
	check(sVol.itemID == 4304, "Slide 1 selects top AH_BUY reagent Thick Leather (4304), got " .. tostring(sVol.itemID))
	check(sVol.title:find("Thick Leather", 1, true) ~= nil, "Slide 1 title names Thick Leather")
	check(sVol.hasVolume == true, "Slide 1 hasVolume == true")
	check(#sVol.points == 7, "Slide 1 has 7 daily points in 7d range (got " .. tostring(#sVol.points) .. ")")
	local seenDates = {}
	for idx = 1, #sVol.points do
		local pt = sVol.points[idx]
		check((pt.value or 0) > 0 and (pt.volume or 0) > 0,
			"7d vol_price point " .. idx .. " has positive price and volume")
		check(pt.label and not seenDates[pt.label],
			"7d vol_price point " .. idx .. " has unique day label: " .. tostring(pt.label))
		seenDates[pt.label or idx] = true
		check(pt.open and pt.high and pt.low and pt.close
			and pt.low <= math.min(pt.open, pt.close)
			and math.max(pt.open, pt.close) <= pt.high,
			"7d vol_price point " .. idx .. " has valid OHLC bounds")
	end
	local tlStock = snap.stocksByKey["item:4304"]
	check(tlStock and type(tlStock.points) == "table" and #tlStock.points == 7
		and tlStock.points[1].open and tlStock.points[1].high and tlStock.points[1].low and tlStock.points[1].close,
		"Stock item:4304 series includes 7d OHLC fields")
	do
		-- Simulate late-UTC daily buckets (23:55 UTC) across 7 consecutive days: no duplicate MM-DD labels
		local lateDayBase = math.floor(BASE_NOW / 86400)
		local origDaily = _G.MerchantMasterDB.ahDaily[ECON][4304]
		local lateRows = {}
		for i = 1, 7 do
			local d = lateDayBase - (7 - i)
			lateRows[i] = {
				d = d,
				openP = 700 + i * 10,
				minP = 680 + i * 10,
				maxP = 760 + i * 10,
				lastP = 720 + i * 10,
				lastQ = 30 + i,
				at = d * 86400 + 86100,
			}
		end
		_G.MerchantMasterDB.ahDaily[ECON][4304] = lateRows
		BModel.InvalidateCache()
		local lateSnap = BModel.BuildSnapshot(ECON, "7d", "all", nil, BASE_NOW, { priceBank = priceBank })
		local lateSeen, lateUnique = {}, 0
		for _, pt in ipairs(lateSnap.slides[1].points or {}) do
			if pt.label and not lateSeen[pt.label] then
				lateSeen[pt.label] = true
				lateUnique = lateUnique + 1
			end
		end
		check(lateUnique == 7, "7d late-UTC daily timestamps still yield 7 unique day labels (got " .. tostring(lateUnique) .. ")")
		_G.MerchantMasterDB.ahDaily[ECON][4304] = origDaily
		BModel.InvalidateCache()
	end
	check(sVol.refValue == 800, "Slide 1 refValue == 800 (Your Avg Buy), got " .. tostring(sVol.refValue))
	check(sVol.refLabel == "Your Avg Buy", "Slide 1 refLabel == 'Your Avg Buy', got " .. tostring(sVol.refLabel))

	-- 24h range: uses ahSnapshots hourly points with volume
	local snap24 = BModel.BuildSnapshot(ECON, "24h", "all", nil, BASE_NOW, { priceBank = priceBank })
	local sVol24 = snap24.slides[1]
	check(sVol24.id == "vol_price" and sVol24.itemID == 4304, "24h Slide 1 selects Thick Leather")
	check(sVol24.hasVolume == true and #sVol24.points >= 6,
		"24h vol_price populates hourly snapshot points with volume (got " .. tostring(#sVol24.points) .. ")")

	-- Fallback refLabel ("7d Avg") when item has no AH_BUY ledger average
	WL.Add({ kind = "item", itemID = 13512, name = "Flask of Supreme Power" })
	local snapPinnedFlask = BModel.BuildSnapshot(ECON, "7d", "all", "item:13512", BASE_NOW, {
		priceBank = priceBank,
		pinnedKey = "item:13512",
	})
	check(snapPinnedFlask.slides[1].itemID == 13512 and snapPinnedFlask.slides[1].pinned == true,
		"Pinned non-bought item drives Slide 1")
	check(snapPinnedFlask.slides[1].refLabel == "7d Avg",
		"Unbought item falls back to refLabel == '7d Avg' (got " .. tostring(snapPinnedFlask.slides[1].refLabel) .. ")")
	check(snapPinnedFlask.slides[1].refValue ~= nil and snapPinnedFlask.slides[1].refValue > 0,
		"Unbought item populates positive 7d Avg refValue")

	-- Also verify Slide 2 (wealth), Slide 3 (profit), Slide 4 (craft_spread)
	check(snap.slides[2].id == "wealth", "Slide 2 is wealth")
	check(snap.slides[3].id == "profit" and snap.slides[3].kind == "profit", "Slide 3 is profit bar chart")
	check(snap.slides[4].id == "craft_spread" and snap.slides[4].spellID == 12622,
		"Slide 4 is craft_spread featuring top crafted recipe Green Lens (12622)")
	check(#snap.slides[4].points == 7 and snap.slides[4].points[7].value2 ~= nil and snap.slides[4].points[7].value2 > 0,
		"Slide 4 craft_spread emits dual series (sale price + craft cost)")

	---------------------------------------------------------------------------------------------------
	-- 3. Filters, Watchlist Star Toggle Sync, Spotlight Click, MOST ACTIVE Ordering, Pin/Unpin
	---------------------------------------------------------------------------------------------------
	-- Watchlist currently has item:13512 (Flask of Supreme Power)
	local snapAll = BModel.BuildSnapshot(ECON, "7d", "all", nil, BASE_NOW, { priceBank = priceBank })
	local snapWatch = BModel.BuildSnapshot(ECON, "7d", "watchlist", nil, BASE_NOW, { priceBank = priceBank })
	local snapCrafts = BModel.BuildSnapshot(ECON, "7d", "crafts", nil, BASE_NOW, { priceBank = priceBank })
	local snapMats = BModel.BuildSnapshot(ECON, "7d", "reagents", nil, BASE_NOW, { priceBank = priceBank })

	check(#snapAll.stocks >= 4, "filter=all includes watched + crafts + reagents (got " .. tostring(#snapAll.stocks) .. ")")
	check(#snapWatch.stocks == 1 and snapWatch.stocks[1].key == "item:13512",
		"filter=watchlist returns only watched items (got " .. tostring(#snapWatch.stocks) .. ")")
	check(#snapCrafts.stocks >= 2, "filter=crafts returns crafted recipes (got " .. tostring(#snapCrafts.stocks) .. ")")
	for _, st in ipairs(snapCrafts.stocks) do
		check(st.kind == "recipe" or (st.craftCount or 0) > 0, "filter=crafts entry is a craft: " .. tostring(st.key))
	end
	check(#snapMats.stocks >= 1, "filter=reagents returns bought reagents (got " .. tostring(#snapMats.stocks) .. ")")
	for _, st in ipairs(snapMats.stocks) do
		check(st.kind == "item" and (st.buyCount or 0) >= (st.craftCount or 0),
			"filter=reagents entry is a reagent item: " .. tostring(st.key))
	end

	-- UI-089: dead mostActive removed from snapshot
	check(snapAll.mostActive == nil, "UI-089: dead mostActive removed from snapshot")

	-- Create real UI view and test interactive Watchlist star toggle, Spotlight update, Pin/Unpin
	local host = CreateFrame("Frame", "MMTestBloombergHost", UIParent)
	host:SetSize(1600, 642)
	local view = BUI.Create(host, {
		getEconKey = function() return ECON end,
		getPriceBank = function() return priceBank end,
		getPlayerName = function() return "Thrall Ironfist" end,
	})
	view:Layout(1600, 642)
	view:Refresh(true, BASE_NOW)

	-- Locate Spotlight star button (icon_star), Pin button, and Stage Unpin button
	local starBtns = findButtonsIn(view.spotlightPanel, function(b)
		return b.icon and b.icon.GetTexture and tostring(b.icon:GetTexture() or ""):find("icon_star", 1, true) ~= nil
	end)
	local starBtn = starBtns[1]
	check(starBtn ~= nil, "Spotlight exposes icon_star Watchlist toggle button")

	local pinBtn = findButtonByLabel(view.spotlightPanel, "Pin")
	check(pinBtn ~= nil, "Spotlight exposes Pin button")

	local unpinBtn = findButtonByLabel(view.stagePanel, "Unpin")
	check(unpinBtn ~= nil, "Broadcast Stage exposes Unpin button")
	check(not unpinBtn:IsShown(), "Unpin button hidden when nothing is pinned")

	-- Click a rail tile for Green Lens (recipe:12622) -> Spotlight updates to Green Lens
	local railTiles = findButtonsIn(view.railPanel, function(b) return b._stock ~= nil end)
	check(#railTiles >= 3, "Right rail renders clickable stock tiles")
	local glTile = nil
	for _, t in ipairs(railTiles) do
		if t._stock and t._stock.key == "recipe:12622" then glTile = t; break end
	end
	check(glTile ~= nil, "Green Lens tile rendered on Stocks rail")
	glTile:Click("LeftButton")
	check(view:GetState().selectedKey == "recipe:12622", "Clicking rail tile selects recipe:12622 in Spotlight")
	check(view:GetState().selectedStock and view:GetState().selectedStock.name == "Green Lens",
		"Spotlight selectedStock updated to Green Lens")

	-- Toggle Watchlist Star button in Spotlight ON -> syncs into ns.Watchlist
	check(not WL.IsFavorite("recipe:12622"), "Green Lens not initially in Watchlist")
	starBtn:Click("LeftButton")
	check(WL.IsFavorite("recipe:12622") == true, "Clicking Spotlight icon_star adds Green Lens to ns.Watchlist")
	check(view:GetState().selectedStock and view:GetState().selectedStock.isWatched == true,
		"Spotlight stock reflects isWatched == true after star click")

	-- Toggle Watchlist Star button OFF -> removes from ns.Watchlist
	starBtn:Click("LeftButton")
	check(WL.IsFavorite("recipe:12622") == false, "Second icon_star click removes Green Lens from ns.Watchlist")
	check(view:GetState().selectedStock and view:GetState().selectedStock.isWatched == false,
		"Spotlight stock reflects isWatched == false after unstar")

	-- External Watchlist.Add / Watchlist.Remove sync via registered listener
	WL.Add({ kind = "recipe", spellID = 12622, itemID = 10504, name = "Green Lens" })
	check(view:GetState().selectedStock and view:GetState().selectedStock.isWatched == true,
		"External Watchlist.Add syncs Spotlight watched state automatically")
	WL.Remove("recipe:12622")
	check(view:GetState().selectedStock and view:GetState().selectedStock.isWatched == false,
		"External Watchlist.Remove syncs Spotlight watched state automatically")

	-- Pin Green Lens via Spotlight Pin button -> Stage pins craft_spread as slide 1 and shows Unpin
	pinBtn:Click("LeftButton")
	check(view:GetState().pinnedKey == "recipe:12622", "Pin button sets pinnedKey == recipe:12622")
	check(view:GetState().slideIndex == 1, "Pin resets Broadcast Stage to slide 1")
	check(view:GetState().activeSlide and view:GetState().activeSlide.stockKey == "recipe:12622"
		and view:GetState().activeSlide.pinned == true,
		"Broadcast Stage slide 1 displays pinned Green Lens")
	check(pinBtn.label:GetText() == "Pinned", "Pin button text updates to 'Pinned'")
	check(unpinBtn:IsShown(), "Stage Unpin button shown while stock is pinned")

	-- Unpin via Stage Unpin button -> clears pin and hides Unpin
	unpinBtn:Click("LeftButton")
	check(view:GetState().pinnedKey == nil, "Unpin button clears pinnedKey")
	check(not unpinBtn:IsShown(), "Stage Unpin button hides after unpin")
	check(pinBtn.label:GetText() == "Pin", "Spotlight Pin button restores text 'Pin'")

	-- Test Rail filter buttons ("Favs", "Crafts", "Mats", "All")
	local btnFavs = findButtonByLabel(view.railPanel, "Favs")
	local btnCrafts = findButtonByLabel(view.railPanel, "Crafts")
	local btnMats = findButtonByLabel(view.railPanel, "Mats")
	local btnAll = findButtonByLabel(view.railPanel, "All")
	check(btnFavs and btnCrafts and btnMats and btnAll, "All 4 rail filter buttons exist")
	btnFavs:Click("LeftButton")
	check(view:GetState().filterKey == "watchlist" and #view:GetState().snap.stocks == 1,
		"Clicking Favs filters rail to watchlist")
	btnCrafts:Click("LeftButton")
	check(view:GetState().filterKey == "crafts" and #view:GetState().snap.stocks >= 2,
		"Clicking Crafts filters rail to crafted recipes")
	btnMats:Click("LeftButton")
	check(view:GetState().filterKey == "reagents" and #view:GetState().snap.stocks >= 1,
		"Clicking Mats filters rail to reagents")
	btnAll:Click("LeftButton")
	check(view:GetState().filterKey == "all" and #view:GetState().snap.stocks >= 4,
		"Clicking All restores full stock rail")

	---------------------------------------------------------------------------------------------------
	-- 4. Broadcast Stage 4-Slide Navigation, Auto-Rotate Tick Rules & Zero app.refresh() Calls
	---------------------------------------------------------------------------------------------------
	local app = ns.app
	local origAppRefresh = app and app.refresh
	local appRefreshCalls = 0
	if app then
		app.refresh = function(...)
			appRefreshCalls = appRefreshCalls + 1
			if origAppRefresh then return origAppRefresh(...) end
		end
	end

	-- Confirm zero OnUpdate scripts on view and all descendant frames
	local onUpdateCount = 0
	for i = 1, #createdFrames do
		local f = createdFrames[i]
		if f and isDescendantOf(f, view) and f:GetScript("OnUpdate") ~= nil then
			onUpdateCount = onUpdateCount + 1
		end
	end
	check(onUpdateCount == 0, "Bloomberg view has zero OnUpdate scripts (got " .. tostring(onUpdateCount) .. ")")

	-- 4-slide wraparound NextSlide / PrevSlide
	check(view:GetState().slideIndex == 1, "Starts on slide 1")
	check(view:NextSlide(true) == 2 and view:GetState().slideIndex == 2, "NextSlide 1 -> 2")
	check(view:NextSlide(true) == 3 and view:GetState().slideIndex == 3, "NextSlide 2 -> 3")
	check(view:NextSlide(true) == 4 and view:GetState().slideIndex == 4, "NextSlide 3 -> 4")
	check(view:NextSlide(true) == 1 and view:GetState().slideIndex == 1, "NextSlide wraps 4 -> 1")
	check(view:PrevSlide(true) == 4 and view:GetState().slideIndex == 4, "PrevSlide wraps 1 -> 4")
	check(view:PrevSlide(true) == 3 and view:GetState().slideIndex == 3, "PrevSlide 4 -> 3")
	view:NextSlide(true)
	view:NextSlide(true) -- back to 1
	check(view:GetState().slideIndex == 1, "Returned to slide 1")

	-- OnAutoTick: advances when visible + unhovered + autoRotate=true
	view:Show()
	check(view:GetState().autoRotate == true and view:GetState().stageHovered == false,
		"autoRotate enabled and stage unhovered")
	check(view:OnAutoTick() == true and view:GetState().slideIndex == 2,
		"OnAutoTick advances slide 1 -> 2 when visible and unhovered")

	-- OnAutoTick pauses when hovered
	view.stageCanvas:GetScript("OnEnter")(view.stageCanvas)
	check(view:GetState().stageHovered == true, "stageCanvas OnEnter sets stageHovered = true")
	check(view:OnAutoTick() == false and view:GetState().slideIndex == 2,
		"OnAutoTick pauses while stageCanvas is hovered")
	view.stageCanvas:GetScript("OnLeave")(view.stageCanvas)
	check(view:GetState().stageHovered == false, "stageCanvas OnLeave clears stageHovered")
	check(view:OnAutoTick() == true and view:GetState().slideIndex == 3,
		"OnAutoTick resumes after mouse leaves stageCanvas (2 -> 3)")

	-- OnAutoTick pauses when hidden
	view:Hide()
	check(view:OnAutoTick() == false and view:GetState().slideIndex == 3,
		"OnAutoTick pauses while view is hidden")
	view:Show()
	check(view:OnAutoTick() == true and view:GetState().slideIndex == 4,
		"OnAutoTick resumes when view is shown again (3 -> 4)")

	-- ToggleAutoRotate disables and re-enables OnAutoTick
	check(view:ToggleAutoRotate() == false and view:GetState().autoRotate == false,
		"ToggleAutoRotate switches autoRotate OFF")
	check(view:OnAutoTick() == false and view:GetState().slideIndex == 4,
		"OnAutoTick does not advance when autoRotate is OFF")
	check(view:ToggleAutoRotate() == true and view:GetState().autoRotate == true,
		"ToggleAutoRotate switches autoRotate back ON")
	check(view:OnAutoTick() == true and view:GetState().slideIndex == 1,
		"OnAutoTick advances 4 -> 1 after autoRotate re-enabled")

	-- CRITICAL: Stage rotation/navigation NEVER calls app.refresh()
	check(appRefreshCalls == 0,
		"NextSlide/PrevSlide/ToggleAutoRotate/OnAutoTick NEVER call app.refresh() (got " .. tostring(appRefreshCalls) .. ")")

	if app then app.refresh = origAppRefresh end

	---------------------------------------------------------------------------------------------------
	-- 4b. Regression Check: Every Rendered Line Segment Uses 4-Arg SetStartPoint/SetEndPoint In Bounds
	---------------------------------------------------------------------------------------------------
	do
		view:Layout(1600, 642)
		view:Refresh(false, BASE_NOW)
		local function verifyPanelLines(panelFrame, label)
			local checked = 0
			for i = 1, #createdFrames do
				local f = createdFrames[i]
				if f and isDescendantOf(f, panelFrame) and type(f._regions) == "table" then
					for _, r in ipairs(f._regions) do
						if r and r._isLine == true and r:IsShown() then
							checked = checked + 1
							local sp = r._startPoint
							local ep = r._endPoint
							check(type(sp) == "table" and #sp == 4,
								label .. " line #" .. checked .. " SetStartPoint has exact 4 args (got " .. tostring(sp and #sp) .. ")")
							check(type(ep) == "table" and #ep == 4,
								label .. " line #" .. checked .. " SetEndPoint has exact 4 args (got " .. tostring(ep and #ep) .. ")")
							check(type(sp[1]) == "string" and type(sp[2]) == "table"
								and type(sp[3]) == "number" and type(sp[4]) == "number",
								label .. " line #" .. checked .. " SetStartPoint(pt, relTo, numX, numY) valid")
							check(type(ep[1]) == "string" and type(ep[2]) == "table"
								and type(ep[3]) == "number" and type(ep[4]) == "number",
								label .. " line #" .. checked .. " SetEndPoint(pt, relTo, numX, numY) valid")
							local rel = sp[2]
							local pw = (rel.GetWidth and rel:GetWidth()) or 0
							local ph = (rel.GetHeight and rel:GetHeight()) or 0
							-- Two-point anchored sub-frames (e.g. tile.spark) inherit width from their parent tile in host_fixture
							local relParent = rel.GetParent and rel:GetParent()
							if relParent and relParent.GetWidth then
								pw = math.max(pw, (relParent:GetWidth() or 0))
							end
							check(pw > 0 and ph > 0, label .. " line #" .. checked .. " parent has positive bounds")
							check(sp[3] >= -2 and sp[3] <= pw + 2 and sp[4] >= -2 and sp[4] <= ph + 2,
								string.format("%s line #%d start (%s,%s) inside parent (%sx%s)",
									label, checked, tostring(sp[3]), tostring(sp[4]), tostring(pw), tostring(ph)))
							check(ep[3] >= -2 and ep[3] <= pw + 2 and ep[4] >= -2 and ep[4] <= ph + 2,
								string.format("%s line #%d end (%s,%s) inside parent (%sx%s)",
									label, checked, tostring(ep[3]), tostring(ep[4]), tostring(pw), tostring(ph)))
						end
					end
				end
			end
			return checked
		end

		check(view.spotlightPanel and tostring(view.GetState and view:GetState().chartStyle) == "line",
			"Chart style defaults cleanly to line")
		local stageLines = verifyPanelLines(view.stagePanel, "StageLine")
		local spotLines = verifyPanelLines(view.spotlightPanel, "SpotlightLine")
		local railLines = verifyPanelLines(view.railPanel, "Rail")
		check(stageLines >= 5, "Stage Line mode rendered >= 5 verified 4-arg line segments (got " .. tostring(stageLines) .. ")")
		check(spotLines >= 5, "Spotlight Line mode rendered >= 5 verified 4-arg line segments (got " .. tostring(spotLines) .. ")")
		check(railLines >= 5, "Right Rail rendered >= 5 verified 4-arg line segments (got " .. tostring(railLines) .. ")")

		view:SetChartStyle("candles")
		view:Refresh(false, BASE_NOW)
		local stageCandleLines = verifyPanelLines(view.stagePanel, "StageCandles")
		local spotCandleLines = verifyPanelLines(view.spotlightPanel, "SpotlightCandles")
		check(stageCandleLines >= 5, "Stage Candles mode rendered >= 5 verified 4-arg line segments (got " .. tostring(stageCandleLines) .. ")")
		check(spotCandleLines >= 5, "Spotlight Candles mode rendered >= 5 verified 4-arg line segments (got " .. tostring(spotCandleLines) .. ")")
		check(tostring(view.GetState and view:GetState().chartStyle) == "candles", "Chart style toggles cleanly to candles")

		view:SetChartStyle("line")
		view:Refresh(false, BASE_NOW)
	end

	---------------------------------------------------------------------------------------------------
	-- 6. Geometry Non-Overlap Across 1036x612, 1600x642, and 2252x1298
	---------------------------------------------------------------------------------------------------
	local viewports = {
		{ w = 1036, h = 612,  label = "1036x612" },
		{ w = 1600, h = 642,  label = "1600x642" },
		{ w = 2252, h = 1298, label = "2252x1298" },
	}
	local panelKeys = {
		"banner", "stagePanel", "newsPanel",
		"spotlightPanel", "timingPanel", "railPanel",
	}
	local bannerSubKeys = { "bloomBadge", "greeting", "metaPill", "rangeSeg", "modeSeg" }

	for _, vp in ipairs(viewports) do
		view:Layout(vp.w, vp.h)
		local g = view._geometry
		check(type(g) == "table", vp.label .. " exposes view._geometry")
		check(g.W == vp.w and g.H == vp.h, vp.label .. " records exact viewport W/H")
		check(g.col1W + g.col2W + g.col3W + 2 * g.gap == vp.w,
			vp.label .. " 3 columns + gaps equal exact viewport width")
		check(g.timH >= 86, vp.label .. " timingPanel height >= 86 (got " .. tostring(g.timH) .. ")")
		check(g.actH == nil and g.activePanel == nil and view.activePanel == nil,
			vp.label .. " UI-089: dead activePanel removed cleanly")

		-- All 6 visible top-level panels fit inside [0, W] x [0, H]
		for _, pk in ipairs(panelKeys) do
			local r = g[pk]
			check(type(r) == "table" and r.w > 0 and r.h > 0, vp.label .. " " .. pk .. " has positive size")
			check(r.x >= 0 and r.y >= 0 and (r.x + r.w) <= vp.w + 0.5 and (r.y + r.h) <= vp.h + 0.5,
				string.format("%s %s fits viewport (x=%s y=%s w=%s h=%s vs %dx%d)",
					vp.label, pk, tostring(r.x), tostring(r.y), tostring(r.w), tostring(r.h), vp.w, vp.h))
		end

		-- Dual Spotlight stacked graphs fit inside spotlightPanel without overlapping each other
		check(type(g.spotTopGraph) == "table" and type(g.spotBotGraph) == "table"
			and g.spotTopGraph.w > 0 and g.spotTopGraph.h >= 134 and g.spotBotGraph.w > 0 and g.spotBotGraph.h >= 134,
			vp.label .. " spotTopGraph & spotBotGraph have >= 134px height")
		check(not rectsOverlap(g.spotTopGraph, g.spotBotGraph),
			vp.label .. " spotTopGraph does not overlap spotBotGraph")
		local spR = g.spotlightPanel
		check(g.spotTopGraph.x >= spR.x and (g.spotTopGraph.x + g.spotTopGraph.w) <= (spR.x + spR.w + 0.5)
			and g.spotBotGraph.y + g.spotBotGraph.h <= spR.y + spR.h + 0.5,
			vp.label .. " spotTopGraph & spotBotGraph contained inside spotlightPanel")

		-- Pairwise non-overlap between all 6 visible top-level panels
		for i = 1, #panelKeys do
			for j = i + 1, #panelKeys do
				local kA, kB = panelKeys[i], panelKeys[j]
				check(not rectsOverlap(g[kA], g[kB]),
					vp.label .. " " .. kA .. " does not overlap " .. kB)
			end
		end

		-- Pairwise non-overlap between banner sub-elements
		for i = 1, #bannerSubKeys do
			local r = g[bannerSubKeys[i]]
			check(type(r) == "table" and r.w > 0 and r.h > 0, vp.label .. " banner." .. bannerSubKeys[i] .. " valid")
			check(r.x >= 0 and (r.x + r.w) <= vp.w + 0.5, vp.label .. " banner." .. bannerSubKeys[i] .. " within width")
			for j = i + 1, #bannerSubKeys do
				check(not rectsOverlap(g[bannerSubKeys[i]], g[bannerSubKeys[j]]),
					vp.label .. " banner " .. bannerSubKeys[i] .. " does not overlap " .. bannerSubKeys[j])
			end
		end
	end

	---------------------------------------------------------------------------------------------------
	-- 7. Clean Repaint Across Modern Glass Dark, Modern Glass Light, Goblin Baron & All 4 Warcraft Skins
	---------------------------------------------------------------------------------------------------
	if Theme and Theme.SetSkin and Theme.SetMode then
		local prevSkin = Theme.GetSkin and Theme.GetSkin() or "standard"
		local prevMode = Theme.GetMode and Theme.GetMode() or "dark"

		Theme.SetSkin("standard", false)
		Theme.SetMode("dark", false)
		view:ApplyTheme()
		view:Refresh(false, BASE_NOW)
		check(Theme.GetSkin() == "standard" and Theme.GetMode() == "dark", "Repainted Modern Glass Dark")

		Theme.SetMode("light", false)
		view:ApplyTheme()
		view:Refresh(false, BASE_NOW)
		check(Theme.GetSkin() == "standard" and Theme.GetMode() == "light", "Repainted Modern Glass Light")

		Theme.SetMode("dark", false)
		local skins = { "goblin", "human", "night_elf", "orc", "undead" }
		for _, sk in ipairs(skins) do
			Theme.SetSkin(sk, false)
			view:ApplyTheme()
			view:Refresh(false, BASE_NOW)
			check(Theme.GetSkin() == sk, "Repainted Warcraft skin: " .. sk)
		end

		Theme.SetSkin(prevSkin, false)
		Theme.SetMode(prevMode, false)
		view:ApplyTheme()
	end

	restoreMarketHooks()
end

---------------------------------------------------------------------------------------------------
-- 5. 3-Way modeSeg Pixel Symmetry & Full Round-Trip (bloomberg -> brief -> classic -> bloomberg)
---------------------------------------------------------------------------------------------------
do
	local app = ns.app
	local ui = app and app.ui
	check(type(app) == "table" and type(ui) == "table", "ns.app and app.ui loaded for modeSeg checks")

	local prevMode = _G.MerchantMasterDB and _G.MerchantMasterDB.dashboardMode
	app.panel:Show()
	app.setTab("dashboard")

	-- Ensure all three views exist
	app.setDashboardMode("bloomberg")
	local bloomView = app.ensureDashboardBloomberg()
	local briefView = app.ensureDashboardBrief()
	local classicSeg = ui.dashClassicModeSeg

	check(bloomView ~= nil, "app.ensureDashboardBloomberg returns bloomView")
	check(briefView ~= nil, "app.ensureDashboardBrief returns briefView")
	check(classicSeg ~= nil, "ui.dashClassicModeSeg exists")

	local segSpecs = {
		{ name = "dashBloombergView", seg = bloomView.modeSeg, banner = bloomView.banner },
		{ name = "dashBriefView",     seg = briefView.modeSeg, banner = briefView.banner },
		{ name = "dashClassicModeSeg", seg = classicSeg,       banner = ui.dashClassicBanner },
	}

	local function lblTxtOf(widget)
		if not widget then return nil end
		if widget._label and widget._label.GetText then return widget._label:GetText() end
		if widget.label and widget.label.GetText then return widget.label:GetText() end
		if widget.fs and widget.fs.GetText then return widget.fs:GetText() end
		if widget.GetText then return widget:GetText() end
		return nil
	end
	check(lblTxtOf(bloomView.bloomBadge) == "GOBLINTV",
		"GoblinTV badge pill renders visible 'GOBLINTV', got " .. tostring(lblTxtOf(bloomView.bloomBadge)))
	for _, spec in ipairs(segSpecs) do
		local seg = spec.seg
		check(seg ~= nil and seg.frame ~= nil and seg.buttons ~= nil, spec.name .. " has modeSeg frame and buttons")
		check(seg.buttons.bloomberg ~= nil and seg.buttons.brief ~= nil and seg.buttons.classic ~= nil,
			spec.name .. " exposes bloomberg, brief, and classic buttons")
		check(lblTxtOf(seg.buttons.bloomberg) == "GoblinTV",
			spec.name .. " bloomberg button visible text is GoblinTV, got " .. tostring(lblTxtOf(seg.buttons.bloomberg)))
		check(seg.buttons.bloomberg:GetWidth() == 88, spec.name .. " bloomberg button width == 88")
		check(seg.buttons.brief:GetWidth() == 102, spec.name .. " brief button width == 102")
		check(seg.buttons.classic:GetWidth() == 96, spec.name .. " classic button width == 96")
		local btnSum = seg.buttons.bloomberg:GetWidth() + seg.buttons.brief:GetWidth() + seg.buttons.classic:GetWidth()
		check(btnSum == 286, spec.name .. " modeSeg button widths sum == 286 (got " .. tostring(btnSum) .. ")")
		check(seg.frame:GetWidth() >= 286 and seg.frame:GetWidth() == 294,
			spec.name .. " modeSeg total frame width == 294 (286 buttons + pill track padding, got " .. tostring(seg.frame:GetWidth()) .. ")")
		check(seg.frame:GetHeight() == 26,
			spec.name .. " modeSeg height == 26 (got " .. tostring(seg.frame:GetHeight()) .. ")")
		local pt = seg.frame._points and seg.frame._points[#seg.frame._points]
		check(pt and pt[1] == "RIGHT" and pt[2] == spec.banner and pt[3] == "RIGHT" and pt[4] == -2 and pt[5] == 0,
			spec.name .. " modeSeg anchored RIGHT, banner, RIGHT, -2, 0")
	end

	-- Exact cross-view dimensional equality
	check(bloomView.modeSeg.frame:GetWidth() == briefView.modeSeg.frame:GetWidth()
		and briefView.modeSeg.frame:GetWidth() == classicSeg.frame:GetWidth(),
		"All 3 dashboard modeSeg switchers have identical width (286)")
	check(bloomView.modeSeg.frame:GetHeight() == briefView.modeSeg.frame:GetHeight()
		and briefView.modeSeg.frame:GetHeight() == classicSeg.frame:GetHeight(),
		"All 3 dashboard modeSeg switchers have identical height (26)")

	-- Full round-trip: bloomberg -> brief -> classic -> bloomberg
	app.setDashboardMode("bloomberg")
	check(_G.MerchantMasterDB.dashboardMode == "bloomberg", "Initial DB mode is bloomberg")
	check(bloomView:IsShown() and not briefView:IsShown() and not ui.dashClassicWrap:IsShown(),
		"bloomberg mode shows bloomView and hides briefView + dashClassicWrap")
	local bThumb = bloomView.modeSeg.thumb and bloomView.modeSeg.thumb._points and bloomView.modeSeg.thumb._points[1]
	check(bThumb and bThumb[2] == bloomView.modeSeg.buttons.bloomberg,
		"bloomView modeSeg highlights bloomberg segment")

	-- bloomberg -> brief
	bloomView.modeSeg.buttons.brief:GetScript("OnClick")(bloomView.modeSeg.buttons.brief, "LeftButton")
	check(_G.MerchantMasterDB.dashboardMode == "brief", "Clicking Morning Brief switches DB mode to brief")
	check(not bloomView:IsShown() and briefView:IsShown() and not ui.dashClassicWrap:IsShown(),
		"brief mode shows briefView and hides bloomView + dashClassicWrap")
	local brThumb = briefView.modeSeg.thumb and briefView.modeSeg.thumb._points and briefView.modeSeg.thumb._points[1]
	check(brThumb and brThumb[2] == briefView.modeSeg.buttons.brief,
		"briefView modeSeg highlights brief segment")

	-- brief -> classic
	briefView.modeSeg.buttons.classic:GetScript("OnClick")(briefView.modeSeg.buttons.classic, "LeftButton")
	check(_G.MerchantMasterDB.dashboardMode == "classic", "Clicking Market Pulse switches DB mode to classic")
	check(not bloomView:IsShown() and not briefView:IsShown() and ui.dashClassicWrap:IsShown(),
		"classic mode shows dashClassicWrap and hides bloomView + briefView")
	local cThumb = classicSeg.thumb and classicSeg.thumb._points and classicSeg.thumb._points[1]
	check(cThumb and cThumb[2] == classicSeg.buttons.classic,
		"dashClassicModeSeg highlights classic segment")

	-- classic -> bloomberg
	classicSeg.buttons.bloomberg:GetScript("OnClick")(classicSeg.buttons.bloomberg, "LeftButton")
	check(_G.MerchantMasterDB.dashboardMode == "bloomberg", "Clicking Bloomberg switches DB mode back to bloomberg")
	check(bloomView:IsShown() and not briefView:IsShown() and not ui.dashClassicWrap:IsShown(),
		"bloomberg mode restored after full 3-way round-trip")
	local bThumb2 = bloomView.modeSeg.thumb and bloomView.modeSeg.thumb._points and bloomView.modeSeg.thumb._points[1]
	check(bThumb2 and bThumb2[2] == bloomView.modeSeg.buttons.bloomberg,
		"bloomView modeSeg highlights bloomberg segment after round-trip")

	if _G.MerchantMasterDB then _G.MerchantMasterDB.dashboardMode = prevMode end
	app.syncDashboardMode()
end

---------------------------------------------------------------------------------------------------
-- 8. Bloomberg 24h Wealth Slide Locks Past Hours to Frozen Intraday Snapshots
---------------------------------------------------------------------------------------------------
do
	resetState(BASE_NOW)
	local dkToday = Store.DayKey(BASE_NOW)
	local baseDayStart = math.floor(BASE_NOW / DAY_SEC) * DAY_SEC
	local t06 = baseDayStart + 6 * 3600 + 60
	local t09 = baseDayStart + 9 * 3600 + 60
	local t11 = baseDayStart + 11 * 3600 + 60

	hostEnv.setFixtureNow(t06)
	Store.SaveSnapshot(CHAR_MAIN, dkToday, { gold = 1000000, items = 200000, listed = 0, econ = ECON, time = t06 }) -- 120g
	hostEnv.setFixtureNow(t09)
	Store.SaveSnapshot(CHAR_MAIN, dkToday, { gold = 1200000, items = 300000, listed = 0, econ = ECON, time = t09 }) -- 150g
	hostEnv.setFixtureNow(t11)
	Store.SaveSnapshot(CHAR_MAIN, dkToday, { gold = 1200000, items = 500000, listed = 0, econ = ECON, time = t11 }) -- 170g

	local tCur = baseDayStart + 13 * 3600 + 1800
	hostEnv.setFixtureNow(tCur)
	local priceBank1, priceMap1 = seedCommonMarket(tCur, { wildvineCur = 25800 })
	installMarketHooks(priceMap1)
	BModel.InvalidateCache()
	local snapLow = BModel.BuildSnapshot(ECON, "24h", "all", nil, tCur, {
		priceBank = priceBank1,
		portfolio = { series = {}, latestTotal = 1800000 },
	})
	local wSlideLow = snapLow.slides[2]
	check(wSlideLow and wSlideLow.id == "wealth" and #wSlideLow.points == 24,
		"Bloomberg 24h wealth slide emits 24 hourly points")

	-- Simulate sharp market price jump raising live portfolio latestTotal from 180g -> 420g
	local priceBank2, priceMap2 = seedCommonMarket(tCur, { wildvineCur = 95000 })
	installMarketHooks(priceMap2)
	BModel.InvalidateCache()
	local snapHigh = BModel.BuildSnapshot(ECON, "24h", "all", nil, tCur, {
		priceBank = priceBank2,
		portfolio = { series = {}, latestTotal = 4200000 },
	})
	local wSlideHigh = snapHigh.slides[2]
	check(wSlideHigh.points[24].value == 4200000, "Bloomberg 24h current hour reflects live 420g jump")
	for slot = 1, 23 do
		check(wSlideHigh.points[slot].value == wSlideLow.points[slot].value,
			"Bloomberg 24h past hour slot " .. slot .. " stays locked to intraday snapshots across price jump")
	end

	restoreMarketHooks()
end

---------------------------------------------------------------------------------------------------
-- 9. Right Rail Staggered 50ms Ladder Slide-Out & Slide-In (Zero OnUpdate, Clipping & Pause Guards)
---------------------------------------------------------------------------------------------------
do
	resetState(BASE_NOW)
	local priceBank, priceMap = seedCommonMarket(BASE_NOW)
	installMarketHooks(priceMap)
	-- Seed extra watched items from priceMap so #stocks reliably exceeds visibleRailTiles (multi-page rail)
	for _, extraId in ipairs({ 13512, 13463, 13467, 13468, 13452, 8153, 10286, 1529, 7909 }) do
		WL.Add({ kind = "item", itemID = extraId })
	end

	local app = ns.app
	local origAppRefresh = app and app.refresh
	local appRefreshCalls = 0
	if app then
		app.refresh = function(...)
			appRefreshCalls = appRefreshCalls + 1
			if origAppRefresh then return origAppRefresh(...) end
		end
	end

	local host = CreateFrame("Frame", "MMTestBloombergRailAnimHost", UIParent)
	host:SetSize(1080, 540)
	local view = BUI.Create(host, {
		getEconKey = function() return ECON end,
		getPriceBank = function() return priceBank end,
		getPlayerName = function() return "Thrall Ironfist" end,
	})
	view:Layout(1080, 540)
	view:Show()
	view:Refresh(true, BASE_NOW)

	local rp = view._rail
	local st = view:GetState()
	local stocks = (st.snap and st.snap.stocks) or {}
	local vis = st.visibleRailTiles
	check(#stocks > vis, "Rail anim test has multiple pages (" .. tostring(#stocks) .. " > " .. tostring(vis) .. ")")
	check(rp and rp.tileClip and rp.tileClip.DoesClipChildren and rp.tileClip:DoesClipChildren() == true,
		"Rail tile container enables SetClipsChildren(true)")
	check(rp.tiles[1] and rp.tiles[1]._canSlide == true and rp.tiles[1]._outAg and rp.tiles[1]._inAg,
		"Rail tiles pre-allocate native C++ AnimationGroups (_outAg + _inAg)")

	local zeroOnUpdate = 0
	for i = 1, #createdFrames do
		local f = createdFrames[i]
		if f and isDescendantOf(f, view) and f:GetScript("OnUpdate") ~= nil then
			zeroOnUpdate = zeroOnUpdate + 1
		end
	end
	check(zeroOnUpdate == 0, "Staggered rail animation adds zero OnUpdate scripts (got " .. tostring(zeroOnUpdate) .. ")")

	-- Hovering the rail pauses auto paging; leaving resumes
	local firstTileKeyPage1 = rp.tiles[1]._stock and rp.tiles[1]._stock.key
	rp.tiles[1]:GetScript("OnEnter")(rp.tiles[1])
	check(st.railHovered == true and view:OnRailAutoTick() == false and st.railOffset == 0,
		"OnRailAutoTick pauses while cursor hovers a rail tile")
	rp.tiles[1]:GetScript("OnLeave")(rp.tiles[1])
	check(st.railHovered == false, "OnLeave clears railHovered")

	-- Auto tick slides visible tiles OUT to right (+dx) in 50ms ladder steps, then IN to left (-dx)
	local okTick = view:OnRailAutoTick()
	check(okTick == true and st.railOffset > 0, "OnRailAutoTick advances railOffset to next page (" .. tostring(st.railOffset) .. ")")
	local slideDist = rp.tiles[1]._animSlideDist or 0
	check(slideDist >= 140, "Rail slide distance covers full rail width (" .. tostring(slideDist) .. ")")
	for i = 1, vis do
		local t = rp.tiles[i]
		local expectedDelay = (i - 1) * 0.05
		check(t._outAg:IsPlaying() == true, "Tile " .. i .. " starts slide-out animation")
		check(t._outTr._offsetX == slideDist and t._outTr._offsetY == 0,
			"Tile " .. i .. " slides out horizontally to right (+dx)")
		check(math.abs((t._outTr._startDelay or -1) - expectedDelay) < 0.001,
			"Tile " .. i .. " uses 50ms ladder stagger delay (" .. tostring(t._outTr._startDelay) .. ")")
	end

	-- Finishing out-animation on tile 1 swaps in fresh stock at +dx and starts slide-in (-dx to left)
	local page2FirstKey = stocks[st.railOffset + 1] and stocks[st.railOffset + 1].key
	check(page2FirstKey ~= nil and page2FirstKey ~= firstTileKeyPage1, "Page 2 exposes fresh stock at slot 1")
	rp.tiles[1]._outAg:_Finish()
	local _, _, _, btnStartX, _ = rp.tiles[1]:GetPoint(1)
	local animBox1 = rp.tiles[1]._content or rp.tiles[1]
	local _, _, _, startX, _ = animBox1:GetPoint(1)
	check(rp.tiles[1]._stock and rp.tiles[1]._stock.key == page2FirstKey,
		"Out OnFinished rebinds tile 1 to fresh Page 2 stock")
	check(btnStartX == 0 and startX == slideDist and animBox1:GetAlpha() == 0,
		"Tile 1 keeps Button at x=0 while inner content stages off right edge (+dx, alpha=0) before sliding in left")
	check(rp.tiles[1]._inAg:IsPlaying() == true and rp.tiles[1]._inTr._offsetX == -slideDist,
		"Tile 1 starts slide-in animation to the left (-dx)")

	-- Finishing in-animation lands cleanly at x=0, alpha=1
	rp.tiles[1]._inAg:_Finish()
	local _, _, _, landX, _ = rp.tiles[1]:GetPoint(1)
	local _, _, _, boxLandX, _ = animBox1:GetPoint(1)
	check(landX == 0 and (boxLandX or 0) == 0 and animBox1:GetAlpha() == 1 and not rp.tiles[1]._inAg:IsPlaying(),
		"In OnFinished settles tile 1 and inner content back at x=0, alpha=1")
	for i = 2, vis do
		if rp.tiles[i]._outAg:IsPlaying() then rp.tiles[i]._outAg:_Finish() end
		if rp.tiles[i]._inAg:IsPlaying() then rp.tiles[i]._inAg:_Finish() end
	end

	-- Wrapping past the end returns to page 1 (railOffset == 0), then Hide cancels safely
	for _ = 1, 8 do
		if st.railOffset == 0 then break end
		view:NextRailPage(false)
	end
	check(st.railOffset == 0, "NextRailPage wraps cleanly back to railOffset=0")
	check(view:OnRailAutoTick() == true and st.railOffset > 0, "Starts another slide cycle before Hide test")
	view:Hide()
	local pausedWhileHidden = view:OnRailAutoTick()
	check(pausedWhileHidden == false and not rp.tiles[1]._outAg:IsPlaying() and rp.tiles[1]:GetAlpha() == 1,
		"Hide cancels in-flight rail animations and OnRailAutoTick stays paused while hidden")

	check(appRefreshCalls == 0,
		"Rail page slide ticks NEVER call app.refresh() (got " .. tostring(appRefreshCalls) .. ")")

	if app then app.refresh = origAppRefresh end
	restoreMarketHooks()
end

---------------------------------------------------------------------------------------------------
-- 10. Cycle 1 Polish: Escape-safe Headline Truncation, Plain Axis Formatting, Currency Live Refresh & OnHide Reset
---------------------------------------------------------------------------------------------------
do
	local H = BUI._H
	local Theme = ns.Theme
	-- Escape-safe headline truncation never splits |T...|t coin icons or leaves unclosed |cff tags
	local iconTag = "|TInterface\\MoneyFrame\\UI-GoldIcon:10:10:0:0|t"
	local rawIconTitle = "|cff32d964Arcane Crystal Flask of Supreme Power|r dipped -25% (100" .. iconTag .. " -> 75" .. iconTag .. ") across 45 auctions"
	local trunc = H.truncateSafe(rawIconTitle, 38)
	local openT = select(2, trunc:gsub("|T", ""))
	local closeT = select(2, trunc:gsub("|t", ""))
	check(openT == closeT, "H.truncateSafe never splits |T...|t texture tags (" .. tostring(trunc) .. ")")
	local openC = select(2, trunc:gsub("|c%x%x%x%x%x%x%x%x", ""))
	local closeR = select(2, trunc:gsub("|r", ""))
	check(openC == closeR, "H.truncateSafe balances |cff...|r color spans (" .. tostring(trunc) .. ")")

	-- H.formatAxisCopper stays compact plain notation under <1000g even when overview_goblintv uses coin icons
	if Theme and Theme.SetCurrencySectionConfig and Theme.ResetAllCurrencyConfig then
		Theme.SetCurrencySectionConfig("overview_goblintv", { colorMode = "currency", unitStyle = "icons", formatMode = "fixed_4g" })
		local ax = H.formatAxisCopper(1250000, false)
		check(ax == "125g" and not ax:find("|T", 1, true),
			"H.formatAxisCopper keeps plain axis label '125g' without coin icon bloat (got " .. tostring(ax) .. ")")

		-- Live currency change refreshes visible Bloomberg view + UI.Invalidate clears renderSig
		local hostC1 = CreateFrame("Frame", nil, UIParent)
		hostC1:SetSize(1080, 620)
		local viewC1 = BUI.Create(hostC1, { getEconKey = function() return ECON end })
		viewC1:Show()
		viewC1:Refresh(false)
		local stC1 = viewC1:GetState()
		local revBefore = stC1.lastCurrencyRev
		Theme.SetCurrencySectionConfig("overview_goblintv", { colorMode = "market", unitStyle = "text", formatMode = "zero_padded" })
		check(stC1.lastCurrencyRev and stC1.lastCurrencyRev ~= revBefore,
			"Theme.OnCurrencyChanged live-refreshes visible Bloomberg dashboard")
		check(type(BUI.Invalidate) == "function", "DashboardBloomberg.Invalidate module entrypoint exported")
		BUI.Invalidate()
		check(stC1.lastRenderSig == nil, "DashboardBloomberg.Invalidate clears active view renderSig")

		-- OnHide clears hovered/crosshair state so auto-rotate never freezes
		stC1.stageHovered = true
		stC1.railHovered = true
		stC1.stageCrosshairActive = true
		viewC1:Hide()
		check(stC1.stageHovered == false and stC1.railHovered == false and stC1.stageCrosshairActive == false,
			"Bloomberg OnHide resets stageHovered, railHovered, and stageCrosshairActive")
		Theme.ResetAllCurrencyConfig()
	end
end

---------------------------------------------------------------------------------------------------
-- 11. Cycle 2 Polish: UIUX-34 (Stage compact hdr + Spotlight padR), UIUX-35 (Most Active), TRIAGE-SEAM-13 (AS DE)
---------------------------------------------------------------------------------------------------
do
	local Theme = ns.Theme
	local hostC2 = CreateFrame("Frame", nil, UIParent)
	hostC2:SetSize(960, 540)
	local viewC2 = BUI.Create(hostC2, { getEconKey = function() return ECON end })
	viewC2:Show()
	viewC2:Layout(960, 540)
	viewC2:Refresh(true)

	-- UIUX-34a: Compact stage header below col1W < 580 recovers room for stage title
	local ctx2 = viewC2._ctx
	check(ctx2 and ctx2.stage and ctx2.stage.autoBtn:GetWidth() == 44 and ctx2.stage.styleBtn:GetWidth() == 36,
		"UIUX-34: At 960x540 (col1W<580), stage autoBtn compacts to 44px and styleBtn to 36px")
	check(ctx2.stage.styleBtn.label:GetText() == "Cdl" or ctx2.stage.styleBtn.label:GetText() == "Ln",
		"UIUX-34: Compact stage styleBtn uses short Cdl/Ln label")
	local st2 = viewC2:GetState()
	st2.pinnedKey = st2.selectedKey or "item:4304"
	viewC2:Refresh(true)
	check(ctx2.stage.slideBadge:GetWidth() <= 88,
		"UIUX-34: Pinned compact stage caps slideBadge to <= 88px (got " .. tostring(ctx2.stage.slideBadge:GetWidth()) .. ")")
	st2.pinnedKey = nil
	viewC2:Layout(1440, 800)
	viewC2:Refresh(true)
	check(ctx2.stage.autoBtn:GetWidth() == 62 and ctx2.stage.styleBtn:GetWidth() == 54,
		"UIUX-34: Wide layout (col1W>=580) restores full 62px Auto and 54px Candles buttons")

	-- UIUX-34b: Spotlight canvas padR and hiFs/loFs/xEndFs expand under wide currency formats
	if Theme and Theme.SetCurrencySectionConfig and Theme.ResetAllCurrencyConfig then
		Theme.SetCurrencySectionConfig("overview_goblintv", { colorMode = "currency", unitStyle = "icons", formatMode = "fixed_4g" })
		viewC2:Layout(960, 540)
		viewC2:Refresh(true)
		local sp = ctx2.spot.topGraph
		check(sp.hiFs:GetWidth() > 52 and sp.loFs:GetWidth() > 52,
			"UIUX-34: Wide fixed_4g+icons currency expands Spotlight hiFs/loFs width beyond 52px (got " .. tostring(sp.hiFs:GetWidth()) .. ")")
		local _, _, _, xEndOff = sp.xLabels[2]:GetPoint(1)
		check(xEndOff and xEndOff < -60,
			"UIUX-34: Spotlight xLabels[2] shifts left to -(padR+2) for wide currency axis (got " .. tostring(xEndOff) .. ")")
		Theme.ResetAllCurrencyConfig()
	end

	-- TRIAGE-SEAM-13: DashboardBloombergModel respects ns.IsArcaneSalvagerActive() (+20% asNetCopper/asGrossCopper)
	local origDE = ns.GetItemDEBreakdown
	local origAS = ns.IsArcaneSalvagerActive
	local targetSt = nil
	for _, stCand in ipairs((st2.snap and st2.snap.allStocks) or {}) do
		if stCand and stCand.itemID and stCand.itemID > 0 then
			targetSt = stCand
			break
		end
	end
	check(targetSt ~= nil, "TRIAGE-SEAM-13: Found active stock with itemID for DE parity check")
	local targetID, targetKey = targetSt.itemID, targetSt.key
	local hadMeta = type(ns.DE_ITEM_META) == "table" and ns.DE_ITEM_META[targetID] or nil
	ns.DE_ITEM_META = ns.DE_ITEM_META or {}
	if hadMeta == nil then ns.DE_ITEM_META[targetID] = { iLvl = 45, q = 2, cls = 4 } end
	local asEnabled = false
	ns.IsArcaneSalvagerActive = function() return asEnabled end
	ns.GetItemDEBreakdown = function(id)
		if id == targetID then
			return { netCopper = 100000, grossCopper = 105000, asNetCopper = 120000, asGrossCopper = 126000 }
		end
		return origDE and origDE(id) or nil
	end
	local snapNoAS = BModel.BuildSnapshot(ECON, "7d", "all", nil, BASE_NOW)
	local stNoAS = snapNoAS and snapNoAS.stocksByKey and snapNoAS.stocksByKey[targetKey]
	asEnabled = true
	local snapAS = BModel.BuildSnapshot(ECON, "7d", "all", nil, BASE_NOW)
	local stAS = snapAS and snapAS.stocksByKey and snapAS.stocksByKey[targetKey]
	check(stNoAS and stNoAS.deValue == 100000 and stNoAS.deGross == 105000
		and stAS and stAS.deValue == 120000 and stAS.deGross == 126000,
		"TRIAGE-SEAM-13: DashboardBloombergModel uses asNetCopper/asGrossCopper when Arcane Salvager is active")
	-- Toggling Arcane Salvager also busts UI renderSig cleanly
	asEnabled = false
	viewC2:Refresh(false)
	local sigNoAS = st2.lastRenderSig
	asEnabled = true
	viewC2:Refresh(false)
	check(st2.lastRenderSig ~= sigNoAS, "TRIAGE-SEAM-13: Toggling Arcane Salvager busts Bloomberg renderSig")
	if hadMeta == nil then ns.DE_ITEM_META[targetID] = nil end
	ns.GetItemDEBreakdown = origDE
	ns.IsArcaneSalvagerActive = origAS
	viewC2:Hide()
end

---------------------------------------------------------------------------------------------------
-- 10. Wave 1 Fixes: IsVisible guard, starBtn no double-invalidation, first-draw lastRenderSig,
--     WL.GetVersion(), hourly rollover, range sync, lastDashInsights, CreateColor reuse,
--     dead fillPool removed, PaintCard custom skin, metaPill theme, tooltips
---------------------------------------------------------------------------------------------------
do
	resetState(BASE_NOW)
	local priceBank, priceMap = seedCommonMarket(BASE_NOW)
	installMarketHooks(priceMap)
	WL.Add({ kind = "recipe", spellID = 12622, itemID = 10504, name = "Green Lens" })

	local hostW1 = CreateFrame("Frame", "MMTestBloombergWave1Host", UIParent)
	hostW1:SetSize(1440, 820)
	hostW1:Show()
	-- (a) First-draw lastRenderSig does NOT self-invalidate from selectedKey == nil -> auto-selected key
	local snapCalls = 0
	local origBuildSnap = BModel.BuildSnapshot
	BModel.BuildSnapshot = function(...)
		snapCalls = snapCalls + 1
		return origBuildSnap(...)
	end
	local getEntriesCalls = 0
	local origGetEntries = WL.GetEntries
	WL.GetEntries = function(...)
		getEntriesCalls = getEntriesCalls + 1
		return origGetEntries(...)
	end

	local viewW1 = BUI.Create(hostW1, {
		getEconKey = function() return ECON end,
		getPriceBank = function() return priceBank end,
		getPlayerName = function() return "Thrall Ironfist" end,
	})
	viewW1:Layout(1440, 820)
	viewW1:Refresh(false)
	local stW1 = viewW1:GetState()
	check(snapCalls == 1 and stW1.selectedKey ~= nil and stW1.lastRenderSig ~= nil,
		"Wave 1 Bloomberg: first draw runs BuildSnapshot once and selects initial stock (snapCalls="
		.. tostring(snapCalls) .. ")")
	getEntriesCalls = 0
	viewW1:Refresh(false)
	check(snapCalls == 1,
		"Wave 1 Bloomberg: immediate second Refresh hits lastRenderSig cache (no 'nil' self-invalidation, snapCalls="
		.. tostring(snapCalls) .. ")")
	check(getEntriesCalls == 0,
		"Wave 1 Bloomberg: getWatchlistSig uses WL.GetVersion() without calling WL.GetEntries() (calls="
		.. tostring(getEntriesCalls) .. ")")
	WL.GetEntries = origGetEntries

	-- (b) starBtn removes double-invalidation: clicking star triggers viewW1:Refresh ONCE (not twice)
	local viewRefreshCalls = 0
	local origViewRefresh = viewW1.Refresh
	viewW1.Refresh = function(self, ...)
		viewRefreshCalls = viewRefreshCalls + 1
		return origViewRefresh(self, ...)
	end
	local starBtns = findButtonsIn(viewW1.spotlightPanel, function(b)
		return b.icon and b.icon.GetTexture and tostring(b.icon:GetTexture() or ""):find("icon_star", 1, true) ~= nil
	end)
	local starBtn = starBtns[1]
	check(starBtn ~= nil, "Wave 1 Bloomberg: located Spotlight starBtn")
	if starBtn then
		viewRefreshCalls = 0
		starBtn:Click("LeftButton")
		check(viewRefreshCalls == 1,
			"Wave 1 Bloomberg: clicking starBtn refreshes viewW1 exactly ONCE (got " .. tostring(viewRefreshCalls) .. ")")
		viewRefreshCalls = 0
		starBtn:Click("LeftButton")
		check(viewRefreshCalls == 1,
			"Wave 1 Bloomberg: second starBtn click refreshes viewW1 exactly ONCE (got " .. tostring(viewRefreshCalls) .. ")")
	end

	-- (c) IsVisible() vs IsShown() in Watchlist listener & OnCurrencyChanged + OnShow refresh when lastRenderSig == nil
	local origIsVisible = viewW1.IsVisible
	viewW1.IsVisible = function() return false end
	check(viewW1:IsShown() == true and viewW1:IsVisible() == false,
		"Wave 1 Bloomberg: simulated hidden parent (IsShown=true, IsVisible=false)")
	viewRefreshCalls = 0
	WL.Add({ kind = "item", itemID = 4304, name = "Thick Leather" })
	check(viewRefreshCalls == 0 and stW1.lastRenderSig == nil,
		"Wave 1 Bloomberg: Watchlist listener invalidates without Refresh while IsVisible()==false")

	viewW1.IsVisible = origIsVisible
	origViewRefresh(viewW1, false)
	check(stW1.lastRenderSig ~= nil, "Wave 1 Bloomberg: sig restored before currency test")
	viewW1.IsVisible = function() return false end
	viewRefreshCalls = 0
	if Theme and Theme.SetCurrencySectionConfig then
		Theme.SetCurrencySectionConfig("global", { unitStyle = "letters" })
		if Theme.ResetAllCurrencyConfig then Theme.ResetAllCurrencyConfig() end
	end
	check(viewRefreshCalls == 0 and stW1.lastRenderSig == nil,
		"Wave 1 Bloomberg: OnCurrencyChanged clears lastRenderSig without Refresh while IsVisible()==false")

	viewW1.IsVisible = origIsVisible
	viewW1:Hide()
	viewRefreshCalls = 0
	viewW1:Show()
	check(viewRefreshCalls == 1 and stW1.lastRenderSig ~= nil,
		"Wave 1 Bloomberg: OnShow refreshes when lastRenderSig == nil (calls=" .. tostring(viewRefreshCalls) .. ")")
	viewW1.Refresh = origViewRefresh

	-- (d) Hourly rollover in renderSig (floor(nowSecVal / 3600))
	local sigH0 = stW1.lastRenderSig
	hostEnv.setFixtureNow(BASE_NOW + 1800)
	snapCalls = 0
	viewW1:Refresh(false)
	check(snapCalls == 0 and stW1.lastRenderSig == sigH0,
		"Wave 1 Bloomberg: same hour keeps renderSig unchanged")
	hostEnv.setFixtureNow(BASE_NOW + 3600)
	viewW1:Refresh(false)
	check(snapCalls == 1 and stW1.lastRenderSig ~= sigH0,
		"Wave 1 Bloomberg: +3600s hourly rollover busts renderSig and refreshes")
	hostEnv.setFixtureNow(BASE_NOW)

	-- (e) Sync MerchantMasterDB.dashboardBriefRange on OnShow & Refresh
	_G.MerchantMasterDB.dashboardBriefRange = "14d"
	viewW1:Hide()
	viewW1:Show()
	check(stW1.rangeKey == "14d", "Wave 1 Bloomberg: OnShow syncs MerchantMasterDB.dashboardBriefRange ('14d')")
	_G.MerchantMasterDB.dashboardBriefRange = "30d"
	viewW1:Refresh(false)
	check(stW1.rangeKey == "30d", "Wave 1 Bloomberg: Refresh syncs MerchantMasterDB.dashboardBriefRange ('30d')")
	_G.MerchantMasterDB.dashboardBriefRange = "7d"
	BModel.BuildSnapshot = origBuildSnap

	-- (f) DashboardBloombergModel lastDashInsights cold-start fallback (typo fix)
	resetState(BASE_NOW)
	_G.MerchantMasterDB.ahPrices[ECON] = {}
	local savedIns = ns.app and ns.app.lastDashInsights
	if ns.app then
		ns.app.lastDashInsights = {
			topCrafts = {
				{ spellID = 12622, outputItemID = 10504, name = "Green Lens" },
			},
		}
		ns.app.lastDashboardInsights = nil
	end
	BModel.InvalidateCache()
	local fbSnap = BModel.BuildSnapshot(ECON, "7d", "all", nil, BASE_NOW, { priceBank = priceBank })
	check(fbSnap and fbSnap.stocksByKey and fbSnap.stocksByKey["recipe:12622"] ~= nil,
		"Wave 1 Bloomberg: lastDashInsights cold-start fallback populates recipe:12622 when Watchlist/Ledger/ahPrices empty")
	if ns.app then ns.app.lastDashInsights = savedIns end

	-- (g) Reuse 2 CreateColor objects in H.applyVerticalGradient
	local origCreateColor = _G.CreateColor
	local ccCalls = 0
	_G.CreateColor = function(r, g, b, a)
		ccCalls = ccCalls + 1
		return {
			r = r, g = g, b = b, a = a,
			SetRGBA = function(self, nr, ng, nb, na)
				self.r, self.g, self.b, self.a = nr, ng, nb, na
			end,
		}
	end
	local gradCalls = 0
	local fakeTex = {
		SetColorTexture = function() end,
		SetVertexColor = function() end,
		SetGradient = function() gradCalls = gradCalls + 1 end,
	}
	for i = 1, 15 do
		BUI._H.applyVerticalGradient(fakeTex, { 0.1, 0.2, 0.3, 0.5 }, { 0.4, 0.5, 0.6, 0.9 })
	end
	check(gradCalls == 1 and ccCalls == 2 and fakeTex._mmGradSig ~= nil,
		"Wave 1 / Cycle 1 Bloomberg: applyVerticalGradient caches identical calls (gradCalls="
		.. tostring(gradCalls) .. ", ccCalls=" .. tostring(ccCalls) .. ", sig=" .. tostring(fakeTex._mmGradSig) .. ")")
	for i = 1, 15 do
		BUI._H.applyVerticalGradient(fakeTex, { 0.1, 0.2, 0.3, 0.4 + i * 0.02 }, { 0.4, 0.5, 0.6, 0.9 })
	end
	check(gradCalls == 16 and ccCalls == 2,
		"Wave 1 / Cycle 1 Bloomberg: applyVerticalGradient reuses 2 CreateColor objects across 15 distinct gradients (gradCalls="
		.. tostring(gradCalls) .. ", ccCalls=" .. tostring(ccCalls) .. ")")
	_G.CreateColor = origCreateColor

	-- (h) Dead fillPool removed (0 fillPool on stage & spotlight)
	local ctxW1 = viewW1._ctx
	check(ctxW1 and ctxW1.stage and ctxW1.stage.fillPool == nil,
		"Wave 1 Bloomberg: dead stage.fillPool removed")
	check(ctxW1 and ctxW1.spot and ctxW1.spot.fillPool == nil,
		"Wave 1 Bloomberg: dead spot.fillPool removed")

	-- (i) PaintCard uses crisp 0px square plates (_surface == nil), toggles _skinTile on custom skin, & ApplyTheme re-themes metaPill
	local metaVariantCalls = 0
	local origSetVar = viewW1.metaPill.SetVariant
	viewW1.metaPill.SetVariant = function(self, ...)
		metaVariantCalls = metaVariantCalls + 1
		return origSetVar(self, ...)
	end
	local origSkin = Theme.GetSkin and Theme.GetSkin() or "standard"
	if Theme.SetSkin then
		Theme.SetSkin("orgrimmar")
		viewW1:ApplyTheme()
		check(viewW1.stagePanel._surface == nil, "Wave 1 Bloomberg: stagePanel drops NineApple _surface for 0px square plate")
		check(viewW1.stagePanel._skinTile:IsShown() and viewW1.stagePanel._darkBackdrop:IsShown(),
			"Wave 1 Bloomberg: custom Warcraft skin shows _skinTile + _darkBackdrop")
		check(metaVariantCalls >= 1, "Wave 1 Bloomberg: ApplyTheme re-themes metaPill")
		Theme.SetSkin("standard")
		viewW1:ApplyTheme()
		check(not viewW1.stagePanel._skinTile:IsShown() and viewW1.stagePanel._darkBackdrop:IsShown(),
			"Wave 1 Bloomberg: standard skin hides _skinTile and shows _darkBackdrop")
		Theme.SetSkin(origSkin)
	end
	viewW1.metaPill.SetVariant = origSetVar

	-- (j) Missing tooltips attached on key toggle/action buttons
	local function verifyBloombergTip(ctrl, label)
		check(ctrl ~= nil, "Wave 1 Bloomberg: " .. label .. " exists")
		if not ctrl then return end
		if _G.GameTooltip then _G.GameTooltip:Hide() end
		local onEnter = ctrl:GetScript("OnEnter")
		check(type(onEnter) == "function", "Wave 1 Bloomberg: " .. label .. " has OnEnter tooltip")
		if onEnter then
			onEnter(ctrl)
			check(_G.GameTooltip and _G.GameTooltip:IsShown() and #(_G.GameTooltip._lines or {}) > 0,
				"Wave 1 Bloomberg: " .. label .. " shows GameTooltip on hover")
			local onLeave = ctrl:GetScript("OnLeave")
			if onLeave then onLeave(ctrl) end
		end
	end
	verifyBloombergTip(ctxW1.spot.topGraph.styleChip, "spot.topGraph.styleChip")
	verifyBloombergTip(ctxW1.timing.watchBtn, "timing.watchBtn")
	verifyBloombergTip(ctxW1.news.filterBtns.costs, "news.filterBtns.costs")
	verifyBloombergTip(ctxW1.rail.filterBtns[2], "rail.filterBtns[2]")
	if ctxW1.modeSeg and ctxW1.modeSeg.buttons then
		verifyBloombergTip(ctxW1.modeSeg.buttons.bloomberg, "modeSeg.bloomberg")
	end
	if ctxW1.rangeSeg and ctxW1.rangeSeg.buttons then
		verifyBloombergTip(ctxW1.rangeSeg.buttons["7d"], "rangeSeg.7d")
	end

	restoreMarketHooks()
	viewW1:Hide()
	hostW1:Hide()
end

---------------------------------------------------------------------------------------------------
-- 11. R2 Fixes: SetRange same-range cache, rail filter in-place, lookupRecipeByOutput,
--     hoisted IsArcaneSalvagerActive, deferred ApplyTheme when hidden
---------------------------------------------------------------------------------------------------
do
	resetState(BASE_NOW)
	local priceBank, priceMap = seedCommonMarket(BASE_NOW)
	installMarketHooks(priceMap)
	WL.Add({ kind = "item", itemID = 13512, name = "Flask of Supreme Power" })
	Store.Append({
		time = BASE_NOW - 3600, type = "CRAFT", char = CHAR_MAIN, econ = ECON,
		itemID = 10504, qty = 5, unit = 150000, total = 0, cogs = 750000,
		extra = { spellID = 12622, name = "Green Lens" },
	})
	Store.Append({
		time = BASE_NOW - 7200, type = "CRAFT", char = CHAR_MAIN, econ = ECON,
		itemID = 13454, qty = 10, unit = 50000, total = 0, cogs = 500000,
		extra = { spellID = 17573, name = "Greater Arcane Elixir" },
	})
	Store.Append({
		time = BASE_NOW - 5400, type = "AH_BUY", char = CHAR_MAIN, econ = ECON,
		itemID = 4304, qty = 100, unit = 800, total = -80000,
		extra = { name = "Thick Leather" },
	})
	local hostR2 = CreateFrame("Frame", "MMTestBloombergR2Host", UIParent)
	hostR2:SetSize(1440, 820)
	hostR2:Show()
	local viewR2 = BUI.Create(hostR2, {
		getEconKey = function() return ECON end,
		getPriceBank = function() return priceBank end,
		getPlayerName = function() return "Thrall Ironfist" end,
	})
	viewR2:Layout(1440, 820)
	viewR2:Show()
	viewR2:Refresh(true)
	local stR2 = viewR2:GetState()

	-- (a) SetRange with unchanged rangeKey preserves lastRenderSig and skips BuildSnapshot
	local snapCalls = 0
	local origBuildSnap = BModel.BuildSnapshot
	BModel.BuildSnapshot = function(...)
		snapCalls = snapCalls + 1
		return origBuildSnap(...)
	end
	local sigBefore = stR2.lastRenderSig
	check(sigBefore ~= nil, "R2 Bloomberg: initial Refresh sets lastRenderSig")
	viewR2:SetRange(stR2.rangeKey, true)
	check(stR2.lastRenderSig == sigBefore, "R2 Bloomberg: SetRange(sameRange, true) preserves lastRenderSig")
	viewR2:Refresh(false)
	check(snapCalls == 0, "R2 Bloomberg: Refresh(false) after same-range SetRange skips BuildSnapshot (calls=" .. tostring(snapCalls) .. ")")
	local nextRange = (stR2.rangeKey == "7d") and "14d" or "7d"
	viewR2:SetRange(nextRange, true)
	check(stR2.rangeKey == nextRange and stR2.lastRenderSig == nil,
		"R2 Bloomberg: SetRange(newRange, true) updates rangeKey and clears lastRenderSig")
	viewR2:Refresh(false)
	check(snapCalls == 1, "R2 Bloomberg: Refresh(false) after changed SetRange rebuilds once (calls=" .. tostring(snapCalls) .. ")")

	-- (b) Rail filter clicks filter existing state.snap.allStocks with 0 BuildSnapshot calls
	snapCalls = 0
	local btnFavs = findButtonByLabel(viewR2.railPanel, "Favs")
	local btnCrafts = findButtonByLabel(viewR2.railPanel, "Crafts")
	local btnMats = findButtonByLabel(viewR2.railPanel, "Mats")
	local btnAll = findButtonByLabel(viewR2.railPanel, "All")
	btnFavs:Click("LeftButton")
	check(snapCalls == 0 and stR2.filterKey == "watchlist" and #stR2.snap.stocks == 1,
		"R2 Bloomberg: Favs filter click filters allStocks with 0 BuildSnapshot calls (calls=" .. tostring(snapCalls) .. ")")
	btnCrafts:Click("LeftButton")
	check(snapCalls == 0 and stR2.filterKey == "crafts" and #stR2.snap.stocks >= 2,
		"R2 Bloomberg: Crafts filter click filters allStocks with 0 BuildSnapshot calls (calls=" .. tostring(snapCalls) .. ")")
	btnMats:Click("LeftButton")
	check(snapCalls == 0 and stR2.filterKey == "reagents" and #stR2.snap.stocks >= 1,
		"R2 Bloomberg: Mats filter click filters allStocks with 0 BuildSnapshot calls (calls=" .. tostring(snapCalls) .. ")")
	btnAll:Click("LeftButton")
	check(snapCalls == 0 and stR2.filterKey == "all" and #stR2.snap.stocks >= 4,
		"R2 Bloomberg: All filter click restores full stock list with 0 BuildSnapshot calls (calls=" .. tostring(snapCalls) .. ")")
	viewR2:Refresh(false)
	check(snapCalls == 0, "R2 Bloomberg: Refresh(false) after rail filter click stays cached (calls=" .. tostring(snapCalls) .. ")")
	BModel.BuildSnapshot = origBuildSnap

	-- (c) lookupRecipeByOutput does NOT linearly scan ns.RECIPES when RECIPES_BY_OUTPUT is populated
	local origRecs = ns.RECIPES
	local origByOut = ns.RECIPES_BY_OUTPUT
	local recipeIndexHits = 0
	ns.RECIPES_BY_OUTPUT = { [10504] = { spellID = 12622, outputItemID = 10504, reagents = {} } }
	ns.RECIPES = {
		setmetatable({}, {
			__index = function()
				recipeIndexHits = recipeIndexHits + 1
				return nil
			end,
		}),
	}
	Store.Append({
		time = BASE_NOW - 1200, type = "CRAFT", char = CHAR_MAIN, econ = ECON,
		itemID = 888999, qty = 2, unit = 1000, total = 0, cogs = 2000,
		extra = { name = "Unindexed Craft Output" },
	})
	BModel.InvalidateCache()
	local scanSnap = BModel.BuildSnapshot(ECON, "7d", "all", nil, BASE_NOW, { priceBank = priceBank })
	check(scanSnap ~= nil and recipeIndexHits == 0,
		"R2 Bloomberg: lookupRecipeByOutput miss skips ns.RECIPES linear scan when RECIPES_BY_OUTPUT is populated (hits=" .. tostring(recipeIndexHits) .. ")")
	ns.RECIPES = origRecs
	ns.RECIPES_BY_OUTPUT = origByOut
	BModel.InvalidateCache()

	-- (d) IsArcaneSalvagerActive() hoisted outside candidate loop (<= 1 call per BuildSnapshot; 0 with skipArcaneSalvager)
	local origAS = ns.IsArcaneSalvagerActive
	local origDE = ns.GetItemDEBreakdown
	local origMeta = ns.DE_ITEM_META
	local asCalls = 0
	ns.DE_ITEM_META = ns.DE_ITEM_META or {}
	ns.DE_ITEM_META[10504] = { ilvl = 45, quality = 3, classID = 4 }
	ns.DE_ITEM_META[13512] = { ilvl = 60, quality = 2, classID = 4 }
	ns.DE_ITEM_META[13463] = { ilvl = 55, quality = 2, classID = 4 }
	ns.GetItemDEBreakdown = function(id)
		return { netCopper = 10000, grossCopper = 10500, asNetCopper = 12000, asGrossCopper = 12600 }
	end
	ns.IsArcaneSalvagerActive = function()
		asCalls = asCalls + 1
		return true
	end
	BModel.BuildSnapshot(ECON, "7d", "all", nil, BASE_NOW, { priceBank = priceBank })
	check(asCalls == 1, "R2 Bloomberg: IsArcaneSalvagerActive hoisted outside loop (called once, got " .. tostring(asCalls) .. ")")
	asCalls = 0
	BModel.BuildSnapshot(ECON, "7d", "all", nil, BASE_NOW, { priceBank = priceBank, skipArcaneSalvager = true })
	check(asCalls == 0, "R2 Bloomberg: skipArcaneSalvager=true skips IsArcaneSalvagerActive completely (got " .. tostring(asCalls) .. ")")
	ns.IsArcaneSalvagerActive = origAS
	ns.GetItemDEBreakdown = origDE
	ns.DE_ITEM_META = origMeta

	-- (e) Defer ApplyTheme() when hidden via state.themeDirty + OnShow flush
	local applyCalls = 0
	local origApplyTheme = viewR2.ApplyTheme
	viewR2.ApplyTheme = function(self, ...)
		applyCalls = applyCalls + 1
		return origApplyTheme(self, ...)
	end
	local origSkin = Theme and Theme.GetSkin and Theme.GetSkin() or "standard"
	local origMode = Theme and Theme.GetMode and Theme.GetMode() or "dark"
	if Theme and Theme.SetSkin and Theme.SetMode then
		Theme.SetSkin("standard")
		Theme.SetMode("dark")
		viewR2:Hide()
		applyCalls = 0
		Theme.SetMode("light")
		check(applyCalls == 0 and (stR2.themeDirty == true or viewR2.dirtyThemeSig ~= nil),
			"R2 Bloomberg: Theme mode change while hidden defers ApplyTheme (calls=" .. tostring(applyCalls) .. ", dirty=" .. tostring(stR2.themeDirty) .. ", sig=" .. tostring(viewR2.dirtyThemeSig) .. ")")
		viewR2:Show()
		check(applyCalls == 1 and not stR2.themeDirty and viewR2.dirtyThemeSig == nil,
			"R2 Bloomberg: OnShow flushes deferred ApplyTheme once (calls=" .. tostring(applyCalls) .. ", dirty=" .. tostring(stR2.themeDirty) .. ", sig=" .. tostring(viewR2.dirtyThemeSig) .. ")")
		Theme.SetMode(origMode)
		Theme.SetSkin(origSkin)
	end
	viewR2.ApplyTheme = origApplyTheme

	-- (f) R3 #18: AnimationsDisabled skips CreateAnimationGroup fades & rail slides (jumps immediately to final state)
	do
		local origAnimDis = Theme and Theme.AnimationsDisabled
		local animOff = true
		if Theme then
			Theme.AnimationsDisabled = function() return animOff end
		end

		-- attachAlphaEase: jumps immediately to toAlpha without playing AnimationGroup when disabled
		local playCalls = 0
		local lastAlpha = 0
		local fakeReg = {
			SetAlpha = function(_, a) lastAlpha = a end,
			CreateAnimationGroup = function()
				local ag = {
					SetToFinalAlpha = function() end,
					CreateAnimation = function()
						return {
							SetOrder = function() end,
							SetDuration = function() end,
							SetFromAlpha = function() end,
							SetToAlpha = function() end,
							SetSmoothing = function() end,
						}
					end,
					Stop = function() end,
					Play = function() playCalls = playCalls + 1 end,
				}
				return ag
			end,
		}
		local ease = BUI._H.attachAlphaEase(fakeReg, 0.09, 0.0, 0.85)
		animOff = true
		ease:Play(false)
		check(playCalls == 0 and math.abs(lastAlpha - 0.85) < 0.001,
			"R3 #18 Bloomberg: attachAlphaEase jumps to final alpha with 0 ag:Play calls when AnimationsDisabled()=true (plays="
			.. tostring(playCalls) .. ", alpha=" .. tostring(lastAlpha) .. ")")
		animOff = false
		ease:Play(false)
		check(playCalls == 1,
			"R3 #18 Bloomberg: attachAlphaEase plays AnimationGroup when AnimationsDisabled()=false (plays=" .. tostring(playCalls) .. ")")

		-- Rail transition: skips outAg/inAg slide animations and jumps straight to next page when disabled
		for extra = 1, 8 do
			WL.Add({ kind = "item", itemID = 980000 + extra, name = "Anim Rail Item " .. tostring(extra) })
		end
		viewR2:Show()
		viewR2:Refresh(true)
		local ctxR2 = viewR2._ctx
		local outPlays, inPlays = 0, 0
		local origOutPlay, origInPlay = {}, {}
		for i, tile in ipairs(ctxR2.rail.tiles or {}) do
			if tile._outAg and tile._outAg.Play then
				origOutPlay[i] = tile._outAg.Play
				tile._outAg.Play = function(self, ...) outPlays = outPlays + 1; return origOutPlay[i](self, ...) end
			end
			if tile._inAg and tile._inAg.Play then
				origInPlay[i] = tile._inAg.Play
				tile._inAg.Play = function(self, ...) inPlays = inPlays + 1; return origInPlay[i](self, ...) end
			end
		end
		animOff = true
		local moved, nextOff = viewR2:NextRailPage(true)
		check(moved == true and nextOff and nextOff > 0 and outPlays == 0 and inPlays == 0,
			"R3 #18 Bloomberg: NextRailPage(true) jumps to next page with 0 slide anim plays when AnimationsDisabled()=true (out="
			.. tostring(outPlays) .. ", in=" .. tostring(inPlays) .. ")")
		local tile1 = ctxR2.rail.tiles[1]
		check(tile1 and (tile1:GetAlpha() or 1) == 1.0,
			"R3 #18 Bloomberg: Rail tile keeps final alpha 1.0 immediately when AnimationsDisabled()=true")
		animOff = false
		outPlays, inPlays = 0, 0
		local movedAnim = viewR2:NextRailPage(true)
		check(movedAnim == true and outPlays > 0,
			"R3 #18 Bloomberg: NextRailPage(true) plays slide AnimationGroup when AnimationsDisabled()=false (out=" .. tostring(outPlays) .. ")")
		for i, tile in ipairs(ctxR2.rail.tiles or {}) do
			if origOutPlay[i] then tile._outAg.Play = origOutPlay[i] end
			if origInPlay[i] then tile._inAg.Play = origInPlay[i] end
		end
		if Theme then Theme.AnimationsDisabled = origAnimDis end
	end

	-- (g) R3 #15 & #20: Minimized app skips live ticks/refreshes & ns.ResolveEconKey delegation
	do
		local prevMin = ns.app and ns.app._minimized
		if ns.app then
			ns.app._minimized = true
			check(viewR2:OnAutoTick() == false and viewR2:OnRailAutoTick() == false,
				"R3 #15 Bloomberg: minimized app blocks OnAutoTick and OnRailAutoTick")
			ns.app._minimized = prevMin
		end
		local origResolve = ns.ResolveEconKey
		ns.ResolveEconKey = function(ov)
			if type(ov) == "string" and ov ~= "" and ov ~= "auto" then return ov end
			return "Hardcore-Alliance"
		end
		check(BUI._H.resolveEconKey(nil) == "Hardcore-Alliance"
			and BUI._H.resolveEconKey("auto") == "Hardcore-Alliance"
			and BUI._H.resolveEconKey("Normal-Horde") == "Normal-Horde",
			"R3 #20 / UI-015 Bloomberg: H.resolveEconKey delegates to ns.ResolveEconKey first (resolving nil/auto and preserving explicit override)")
		ns.ResolveEconKey = origResolve

		if Theme then
			local origSGF = Theme.SetGradientFill
			local lastOrient, lastC1, lastC2, lastFb
			Theme.SetGradientFill = function(t, orient, c1, c2, fb)
				if not (t and t.SetGradient) then return false end
				lastOrient, lastC1, lastC2, lastFb = orient, c1, c2, fb
				return true
			end
			local botC = { 0.1, 0.2, 0.3, 0.4 }
			local topC = { 0.5, 0.6, 0.7, 0.8 }
			local fbC = { 0.9, 0.9, 0.9, 1.0 }
			local okG = BUI._H.applyVerticalGradient({ SetColorTexture = function() end, SetGradient = function() end }, botC, topC, fbC)
			Theme.SetGradientFill = origSGF
			check(okG == true and lastOrient == "VERTICAL" and lastC1 == topC and lastC2 == botC and lastFb == fbC,
				"R3 #20 Bloomberg: H.applyVerticalGradient delegates to upgraded Theme.SetGradientFill with c1=TOP, c2=BOTTOM")
		end
	end

	restoreMarketHooks()
	viewR2:Hide()
	hostR2:Hide()
end

---------------------------------------------------------------------------------------------------
-- 12. Goblin TV Round 1: Studio Backdrop, Smoked-Glass Cards, Translucent Wells & Zero-Alloc Redraw
---------------------------------------------------------------------------------------------------
do
	resetState(BASE_NOW)
	local priceBank, priceMap = seedCommonMarket(BASE_NOW)
	installMarketHooks(priceMap)
	WL.Add({ kind = "item", itemID = 13512, name = "Flask of Supreme Power" })
	WL.Add({ kind = "item", itemID = 10504, name = "Green Lens" })
	WL.Add({ kind = "item", itemID = 13454, name = "Greater Arcane Elixir" })

	local hostR1 = CreateFrame("Frame", nil, UIParent)
	hostR1:SetSize(1120, 680)
	local viewR1 = BUI.Create(hostR1, {
		getEconKey = function() return ECON end,
		getPriceBank = function() return priceBank end,
		getFreshnessText = function() return "Live" end,
		getPlayerName = function() return "Thrall" end,
	})
	viewR1:Layout(1120, 680)
	viewR1:Refresh(true, BASE_NOW)

	local ctxR1 = viewR1._ctx
	local function getTexAlpha(tex)
		return tex and tex._colorTexture and tex._colorTexture[4] or nil
	end
	local function allEdgesShown(edges)
		if type(edges) ~= "table" or #edges ~= 4 then return false end
		for _, e in ipairs(edges) do
			if not e:IsShown() then return false end
		end
		return true
	end
	local function allEdgesHidden(edges)
		if type(edges) ~= "table" or #edges ~= 4 then return false end
		for _, e in ipairs(edges) do
			if e:IsShown() then return false end
		end
		return true
	end

	-- (a) Studio backdrop pooled textures on ctx.view
	check(viewR1.studioBg ~= nil and viewR1.studioBeams ~= nil and viewR1.studioVignette ~= nil,
		"Round 1 GoblinTV: ctx.view exposes pooled studioBg, studioBeams, and studioVignette")
	local lBg, sBg = viewR1.studioBg:GetDrawLayer()
	local lBm, sBm = viewR1.studioBeams:GetDrawLayer()
	local lVg, sVg = viewR1.studioVignette:GetDrawLayer()
	check(lBg == "BACKGROUND" and sBg == -6, "Round 1 GoblinTV: studioBg on BACKGROUND sublevel -6")
	check(lBm == "BACKGROUND" and sBm == -5, "Round 1 GoblinTV: studioBeams on BACKGROUND sublevel -5")
	check(lVg == "BACKGROUND" and sVg == -4, "Round 1 GoblinTV: studioVignette on BACKGROUND sublevel -4")
	local beamTex = tostring(viewR1.studioBeams:GetTexture() or "")
	check(beamTex:find("Assets\\bloomberg\\studio_bg", 1, true) ~= nil
		and viewR1.studioBeams._wrapH == "CLAMP" and viewR1.studioBeams._wrapV == "CLAMP",
		"Round 1 GoblinTV: studioBeams loads Assets\\bloomberg\\studio_bg with CLAMP/CLAMP")

	-- (b) Panel accent heights (3px amber on News/Timing/Rail, 2px cyan on Stage/Spotlight)
	check(viewR1.newsPanel._accentKey == "amber" and viewR1.newsPanel._topAccent:GetHeight() == 3,
		"Round 1 GoblinTV: newsPanel uses 3px amber top accent")
	check(viewR1.timingPanel._accentKey == "amber" and viewR1.timingPanel._topAccent:GetHeight() == 3,
		"Round 1 GoblinTV: timingPanel uses 3px amber top accent")
	check(viewR1.railPanel._accentKey == "amber" and viewR1.railPanel._topAccent:GetHeight() == 3,
		"Round 1 GoblinTV: railPanel upgraded to 3px amber top accent")
	check(viewR1.stagePanel._accentKey == "cyan" and viewR1.stagePanel._topAccent:GetHeight() == 2,
		"Round 1 GoblinTV: stagePanel uses 2px cyan top accent")
	check(viewR1.spotlightPanel._accentKey == "cyan" and viewR1.spotlightPanel._topAccent:GetHeight() == 2,
		"Round 1 GoblinTV: spotlightPanel uses 2px cyan top accent")

	-- (c) Non-opaque smoked-glass cards across Standard Dark, Standard Light, and all 5 Baron skins
	local origSkin = Theme and Theme.GetSkin and Theme.GetSkin() or "standard"
	local origMode = Theme and Theme.GetMode and Theme.GetMode() or "dark"
	if Theme and Theme.SetSkin and Theme.SetMode then
		-- Standard Dark
		Theme.SetSkin("standard", false)
		Theme.SetMode("dark", false)
		viewR1:ApplyTheme()
		viewR1:Refresh(false, BASE_NOW)
		check(viewR1.studioBg:IsShown() and viewR1.studioBeams:IsShown() and viewR1.studioVignette:IsShown(),
			"Round 1 GoblinTV Dark: all 3 studio backdrop layers shown")
		check(viewR1.studioBeams._vertexColor and math.abs(viewR1.studioBeams._vertexColor[4] - 0.26) < 0.01,
			"Round 1 GoblinTV Dark: studioBeams alpha = 0.26")
		check(viewR1.stagePanel._surface == nil and viewR1.railPanel._surface == nil,
			"Round 1 GoblinTV Dark: crisp 0px square plates drop _surface on cardBg/cardAltBg")
		local dStageBackA = getTexAlpha(viewR1.stagePanel._darkBackdrop)
		local dRailBackC = viewR1.railPanel._darkBackdrop._colorTexture
		local dRailBackA = getTexAlpha(viewR1.railPanel._darkBackdrop)
		local dSpotBackC = viewR1.spotlightPanel._darkBackdrop._colorTexture
		check(viewR1.stagePanel._darkBackdrop:IsShown() and dStageBackA and dStageBackA >= 0.50 and dStageBackA <= 0.72,
			"Round 1 GoblinTV Dark: stagePanel _darkBackdrop smoked glass range (" .. tostring(dStageBackA) .. ")")
		check(viewR1.railPanel._darkBackdrop:IsShown() and dRailBackA and dRailBackA >= 0.24 and dRailBackA <= 0.38
			and dRailBackC and dRailBackC[1] > dRailBackC[2] and dRailBackC[2] > dRailBackC[3],
			"Cycle 1 GoblinTV Dark: railPanel _darkBackdrop translucent warm amber glass (" .. tostring(dRailBackA) .. ")")
		check(viewR1.spotlightPanel._darkBackdrop:IsShown() and dSpotBackC and dSpotBackC[3] > dSpotBackC[2] and dSpotBackC[2] > dSpotBackC[1],
			"Cycle 1 GoblinTV Dark: spotlightPanel _darkBackdrop translucent blue glass")
		check(allEdgesShown(viewR1.studioFrameEdges),
			"Round 1 GoblinTV Dark: 4 pooled studioFrameEdges shown on Standard Dark")
		check(viewR1.stagePanel._topBevel and viewR1.stagePanel._topBevel:IsShown(),
			"Round 1 GoblinTV Dark: 1px _topBevel shown")
		check(viewR1.stagePanel._hdrTint and viewR1.stagePanel._hdrTint:IsShown(),
			"Round 1 GoblinTV Dark: _hdrTint vertical fade shown")
		local allDarkEdges1px = true
		for idx, e in ipairs(viewR1.stagePanel._skinEdges or {}) do
			local thick = (idx <= 2) and e:GetHeight() or e:GetWidth()
			if not e:IsShown() or thick ~= 1 then allDarkEdges1px = false end
		end
		check(allDarkEdges1px, "Round 1 GoblinTV Dark: all 4 stagePanel _skinEdges crisp 1px")
		local tsDarkA = getTexAlpha(ctxR1.stage.tickerStrip.bg)
		check(tsDarkA and tsDarkA < 0.70,
			"Round 1 GoblinTV Dark: stage tickerStrip.bg translucent (" .. tostring(tsDarkA) .. ")")
		local pwDarkC = ctxR1.stage.plotWell.bg._colorTexture
		check(pwDarkC and pwDarkC[1] <= 0.05 and pwDarkC[2] <= 0.05 and pwDarkC[3] <= 0.05 and pwDarkC[4] >= 0.90,
			"Cycle 1 GoblinTV Dark: stage plotWell.bg obsidian black (a=" .. tostring(pwDarkC and pwDarkC[4]) .. ")")
		local firstTile = ctxR1.rail.tiles[1]
		check(firstTile and firstTile.plateBg and firstTile.plateBg:IsShown(),
			"Round 1 GoblinTV Dark: rail tile.plateBg shown")
		local nr, ng, nb = firstTile.nameFs:GetTextColor()
		check(nr > 0.90 and ng > 0.90 and nb > 0.90,
			string.format("Cycle 1 GoblinTV Dark: rail tile.nameFs crisp white #F4F7FC (%.2f, %.2f, %.2f)", nr, ng, nb))

		-- Standard Light
		Theme.SetMode("light", false)
		viewR1:ApplyTheme()
		viewR1:Refresh(false, BASE_NOW)
		check(viewR1.studioBg:IsShown() and viewR1.studioBeams:IsShown() and viewR1.studioVignette:IsShown(),
			"Round 1 GoblinTV Light: all 3 studio backdrop layers shown")
		check(viewR1.studioBeams._vertexColor and math.abs(viewR1.studioBeams._vertexColor[4] - 0.42) < 0.01,
			"Round 1 GoblinTV Light: studioBeams alpha = 0.42")
		check(viewR1.stagePanel._surface == nil and viewR1.railPanel._surface == nil,
			"Round 1 GoblinTV Light: crisp 0px square plates drop _surface")
		local lStageBackA = getTexAlpha(viewR1.stagePanel._darkBackdrop)
		local lRailBackA = getTexAlpha(viewR1.railPanel._darkBackdrop)
		local lRailBackC = viewR1.railPanel._darkBackdrop._colorTexture
		check(viewR1.stagePanel._darkBackdrop:IsShown() and lStageBackA and lStageBackA >= 0.80 and lStageBackA <= 0.92,
			"Round 1 GoblinTV Light: stagePanel _darkBackdrop frosted glass range (" .. tostring(lStageBackA) .. ")")
		check(viewR1.railPanel._darkBackdrop:IsShown() and lRailBackA and lRailBackA >= 0.40 and lRailBackA <= 0.54
			and lRailBackC and lRailBackC[1] > lRailBackC[2] and lRailBackC[2] > lRailBackC[3],
			"Cycle 1 GoblinTV Light: railPanel _darkBackdrop translucent warm amber glass (" .. tostring(lRailBackA) .. ")")
		check(allEdgesShown(viewR1.studioFrameEdges),
			"Round 1 GoblinTV Light: 4 pooled studioFrameEdges shown on Standard Light")
		check(viewR1.newsPanel._skinEdges[1]:IsShown(),
			"Round 1 GoblinTV Light: 1px _skinEdges shown on all Light cards")
		check(viewR1.newsPanel._hdrTint:IsShown(),
			"Round 1 GoblinTV Light: _hdrTint vertical fade shown")

		-- All 5 Baron Skins
		Theme.SetMode("dark", false)
		local baronSkins = { "goblin", "human", "night_elf", "orc", "undead" }
		for _, sk in ipairs(baronSkins) do
			Theme.SetSkin(sk, false)
			viewR1:ApplyTheme()
			viewR1:Refresh(false, BASE_NOW)
			check(viewR1.studioBg:IsShown() and viewR1.studioBeams:IsShown() and not viewR1.studioVignette:IsShown(),
				"Round 1 GoblinTV Baron (" .. sk .. "): studioBg+studioBeams shown, studioVignette hidden")
			check(viewR1.stagePanel._surface == nil,
				"Round 1 GoblinTV Baron (" .. sk .. "): _surface == nil on custom skin")
			local baronBgA = getTexAlpha(viewR1.studioBg)
			check(baronBgA and baronBgA <= 0.18,
				"Round 1 GoblinTV Baron (" .. sk .. "): studioBg softened cutout alpha <= 0.18 (" .. tostring(baronBgA) .. ")")
			check(allEdgesHidden(viewR1.studioFrameEdges),
				"Round 1 GoblinTV Baron (" .. sk .. "): studioFrameEdges hidden on Baron skin")
			local skStageA = viewR1.stagePanel._skinTile:GetAlpha()
			local skRailA = viewR1.railPanel._skinTile:GetAlpha()
			check(viewR1.stagePanel._skinTile:IsShown() and skStageA >= 0.40,
				"Round 1 GoblinTV Baron (" .. sk .. "): _skinTile raised alpha on cardBg (" .. tostring(skStageA) .. ")")
			check(viewR1.railPanel._skinTile:IsShown() and skRailA >= 0.34,
				"Round 1 GoblinTV Baron (" .. sk .. "): _skinTile raised alpha on cardAltBg (" .. tostring(skRailA) .. ")")
			local bBackA = getTexAlpha(viewR1.stagePanel._darkBackdrop)
			check(viewR1.stagePanel._darkBackdrop:IsShown() and bBackA and bBackA < 0.54,
				"Round 1 GoblinTV Baron (" .. sk .. "): _darkBackdrop lowered translucent scrim (" .. tostring(bBackA) .. ")")
		end

		-- (d) Zero runtime frame/texture allocations on redraw & theme/skin transitions
		local framesBefore = #createdFrames
		local regionsBefore = #(viewR1._regions or {}) + #(viewR1.stagePanel._regions or {}) + #(viewR1.railPanel._regions or {})
		Theme.SetSkin("standard", false)
		Theme.SetMode("dark", false)
		viewR1:ApplyTheme()
		viewR1:Refresh(true, BASE_NOW)
		Theme.SetMode("light", false)
		viewR1:ApplyTheme()
		viewR1:Refresh(true, BASE_NOW)
		Theme.SetMode("dark", false)
		Theme.SetSkin("goblin", false)
		viewR1:ApplyTheme()
		viewR1:Refresh(true, BASE_NOW)
		local framesAfter = #createdFrames
		local regionsAfter = #(viewR1._regions or {}) + #(viewR1.stagePanel._regions or {}) + #(viewR1.railPanel._regions or {})
		check(framesAfter == framesBefore,
			"Round 1 GoblinTV: zero runtime frame allocations on theme/skin redraw (before="
			.. tostring(framesBefore) .. ", after=" .. tostring(framesAfter) .. ")")
		check(regionsAfter == regionsBefore,
			"Round 1 GoblinTV: zero runtime texture/region allocations on theme/skin redraw (before="
			.. tostring(regionsBefore) .. ", after=" .. tostring(regionsAfter) .. ")")

		Theme.SetSkin(origSkin, false)
		Theme.SetMode(origMode, false)
		viewR1:ApplyTheme()
	end

	-- (e) Zero OnUpdate scripts anywhere under viewR1
	local onUpdateCount = 0
	for i = 1, #createdFrames do
		local f = createdFrames[i]
		if f and isDescendantOf(f, viewR1) and f.GetScript and f:GetScript("OnUpdate") ~= nil then
			onUpdateCount = onUpdateCount + 1
		end
	end
	check(onUpdateCount == 0, "Round 1 GoblinTV: zero OnUpdate scripts across entire Bloomberg view subtree")

	restoreMarketHooks()
	viewR1:Hide()
	hostR1:Hide()
end

---------------------------------------------------------------------------------------------------
-- 13. Goblin TV Round 2: Hook Order, UV Flip, Geometry/Hover/WCAG, Pre-Allocated Pools,
--     Contiguous 0px-Overlap Area Spans & Luminous Bloomberg Chart Palette
---------------------------------------------------------------------------------------------------
do
	resetState(BASE_NOW)
	local priceBank, priceMap = seedCommonMarket(BASE_NOW)
	installMarketHooks(priceMap)
	WL.Add({ kind = "item", itemID = 13512, name = "Flask of Supreme Power" })
	WL.Add({ kind = "recipe", spellID = 12622, itemID = 10504, name = "Green Lens" })
	Store.Append({
		time = BASE_NOW - 3600, type = "CRAFT", char = CHAR_MAIN, econ = ECON,
		itemID = 10504, qty = 10, unit = 150000, total = 0, cogs = 1500000,
		extra = { spellID = 12622, name = "Green Lens" },
	})
	Store.Append({
		time = BASE_NOW - 5400, type = "AH_BUY", char = CHAR_MAIN, econ = ECON,
		itemID = 4304, qty = 100, unit = 800, total = -80000,
		extra = { name = "Thick Leather" },
	})
	Store.Append({
		time = BASE_NOW - 1800, type = "AH_SELL", char = CHAR_MAIN, econ = ECON,
		itemID = 10504, qty = 2, unit = 265000, total = 503500, cogs = 300000,
		extra = { name = "Green Lens", gross = 530000, fee = 26500 },
	})

	-- Capture SetTexCoord and SetGradient (copying mutable CreateColor values!)
	local origCreateColor = _G.CreateColor
	local origCreateFrame = _G.CreateFrame
	_G.CreateColor = function(r, g, b, a)
		return {
			r = r, g = g, b = b, a = a,
			SetRGBA = function(self, nr, ng, nb, na)
				self.r, self.g, self.b, self.a = nr, ng, nb, na
			end,
		}
	end
	local function wrapTex(t)
		if type(t) ~= "table" or t._r2Wrapped then return t end
		t._r2Wrapped = true
		local origTC = t.SetTexCoord
		t.SetTexCoord = function(self, ...)
			self._texCoords = { ... }
			if origTC then return origTC(self, ...) end
		end
		t.SetGradient = function(self, orient, c1, c2)
			self._lastGradient = {
				orient = orient,
				bot = c1 and { r = c1.r, g = c1.g, b = c1.b, a = c1.a } or nil,
				top = c2 and { r = c2.r, g = c2.g, b = c2.b, a = c2.a } or nil,
			}
		end
		return t
	end
	_G.CreateFrame = function(...)
		local f = origCreateFrame(...)
		local origCT = f.CreateTexture
		f.CreateTexture = function(self, ...)
			return wrapTex(origCT(self, ...))
		end
		return f
	end

	local origSkin = Theme and Theme.GetSkin and Theme.GetSkin() or "standard"
	local origMode = Theme and Theme.GetMode and Theme.GetMode() or "dark"
	if Theme and Theme.SetSkin and Theme.SetMode then
		Theme.SetSkin("standard", false)
		Theme.SetMode("dark", false)
	end

	local hostR2B = CreateFrame("Frame", "MMTestBloombergRound2Host", UIParent)
	hostR2B:SetSize(1440, 820)
	hostR2B:Show()
	local viewR2B = BUI.Create(hostR2B, {
		getEconKey = function() return ECON end,
		getPriceBank = function() return priceBank end,
		getFreshnessText = function() return "Live" end,
		getPlayerName = function() return "Thrall" end,
	})
	_G.CreateFrame = origCreateFrame

	viewR2B:Layout(1440, 820)
	viewR2B:Show()
	viewR2B:Refresh(true)
	local ctxR2B = viewR2B._ctx
	local stR2B = viewR2B:GetState()

	-- (a) Hidden theme switch + view:Show(): ApplyTheme runs ONCE with 0 redundant Refresh when snap ~= nil
	if Theme and Theme.SetMode then
		local applyCalls, refreshCalls = 0, 0
		local origApply = viewR2B.ApplyTheme
		local origRefresh = viewR2B.Refresh
		viewR2B.ApplyTheme = function(self, ...)
			applyCalls = applyCalls + 1
			return origApply(self, ...)
		end
		viewR2B.Refresh = function(self, ...)
			refreshCalls = refreshCalls + 1
			return origRefresh(self, ...)
		end
		check(stR2B.snap ~= nil and stR2B.lastRenderSig ~= nil,
			"Round 2 GoblinTV: initial snap & lastRenderSig populated before hidden theme switch")
		viewR2B:Hide()
		applyCalls, refreshCalls = 0, 0
		Theme.SetMode("light")
		check(applyCalls == 0 and refreshCalls == 0,
			"Round 2 GoblinTV: hidden Theme.SetMode defers ApplyTheme and Refresh")
		viewR2B:Show()
		check(applyCalls == 1 and refreshCalls == 0,
			"Round 2 GoblinTV: OnShow flushes ApplyTheme once with 0 redundant Refresh when snap ~= nil (apply="
			.. tostring(applyCalls) .. ", refresh=" .. tostring(refreshCalls) .. ")")
		viewR2B.ApplyTheme = origApply
		viewR2B.Refresh = origRefresh
	end

	-- (b) Part A geometry, UV flip, clipping, hover ink, _hdrTint heights, filterBar, selBg/selBar, WCAG AA
	local tc = viewR2B.studioBeams._texCoords
	check(tc and tc[1] == 0 and tc[2] == 1 and tc[3] == 1 and tc[4] == 0,
		"Round 2 GoblinTV: studioBeams flips UV to (0, 1, 1, 0) for \\ beam slant")
	check(viewR2B.DoesClipChildren and viewR2B:DoesClipChildren() == true,
		"Round 2 GoblinTV: view enables SetClipsChildren(true)")

	check(viewR2B.stagePanel._hdrTint:GetHeight() == 31, "Round 2 GoblinTV: stagePanel _hdrTint height == 31")
	check(viewR2B.newsPanel._hdrTint:GetHeight() == 30, "Round 2 GoblinTV: newsPanel _hdrTint height == 30")
	check(viewR2B.spotlightPanel._hdrTint:GetHeight() == 33, "Round 2 GoblinTV: spotlightPanel _hdrTint height == 33")
	check(viewR2B.timingPanel._hdrTint:GetHeight() == 24, "Round 2 GoblinTV: timingPanel _hdrTint height == 24")
	check(viewR2B.railPanel._hdrTint:GetHeight() <= 28, "Round 2 GoblinTV: railPanel _hdrTint height <= 28")

	local _, _, _, fbX, fbY = ctxR2B.rail.filterBar:GetPoint(1)
	check(fbY == -6 and ctxR2B.rail.filterBar:GetHeight() == 22,
		"Round 2 GoblinTV: rail filterBar shifted to y=-6, height=22 (got y=" .. tostring(fbY) .. ")")

	local tile1 = ctxR2B.rail.tiles[1]
	check(tile1 and tile1.selBg == nil, "Round 2 GoblinTV: dead tile.selBg removed")
	local _, _, _, sbX, sbY = tile1.selBar:GetPoint(1)
	check(sbX == 1 and sbY == -1, "Cycle 1 GoblinTV: tile.selBar anchored flush inside obsidian card at x=1, y=-1 (got x=" .. tostring(sbX) .. ", y=" .. tostring(sbY) .. ")")

	-- Light mode checks (currently in light mode from (a)): dark ink hover + crisp dark slate tile.nameFs
	if Theme and Theme.SetMode then
		Theme.SetMode("light", false)
		viewR2B:ApplyTheme()
		local newsRow1 = ctxR2B.news.rows[1]
		newsRow1:GetScript("OnEnter")(newsRow1)
		local hCol = newsRow1.hl._colorTexture
		check(hCol and hCol[1] < 0.1 and hCol[2] < 0.1 and hCol[3] < 0.1 and (hCol[4] or 0) >= 0.045,
			"Round 2 GoblinTV Light: glassHover uses dark ink (r=" .. tostring(hCol and hCol[1]) .. ", a=" .. tostring(hCol and hCol[4]) .. ")")
		newsRow1:GetScript("OnLeave")(newsRow1)

		local nr, ng, nb = tile1.nameFs:GetTextColor()
		check(nr <= 0.12 and ng <= 0.15 and nb <= 0.20,
			string.format("Cycle 1 GoblinTV Light: tile.nameFs crisp dark slate #141C29 (r=%.2f, g=%.2f, b=%.2f)", nr, ng, nb))
	end

	-- (c) Pre-allocated pool sizes + STRICT 0 frame & 0 region allocations across full Line + 4 slides + themes + Candles tour
	check(#ctxR2B.stage.areaPool == 384 and #ctxR2B.stage.glowPool == 160
		and #ctxR2B.stage.linePool == 160 and #ctxR2B.stage.line2Pool == 160,
		"Cycle 2 GoblinTV: stage pre-allocates 384 area + 160 glow/line/line2 pools")
	check(#ctxR2B.spot.topGraph.areaPool == 160 and #ctxR2B.spot.topGraph.glowPool == 120 and #ctxR2B.spot.topGraph.linePool == 120
		and #ctxR2B.spot.botGraph.areaPool == 160 and #ctxR2B.spot.botGraph.glowPool == 120 and #ctxR2B.spot.botGraph.linePool == 120,
		"Cycle 1 GoblinTV: dual spotlight pre-allocates 160 area + 120 glow/line pools per graph")
	check(#ctxR2B.rail.tiles[1].linePool == 64,
		"Round 2 GoblinTV: rail tile pre-allocates 64 sparkline segments")

	local function countSubtreeRegions(root)
		local total = 0
		for i = 1, #createdFrames do
			local f = createdFrames[i]
			if f and isDescendantOf(f, root) and type(f._regions) == "table" then
				total = total + #f._regions
			end
		end
		return total
	end

	local framesBeforeR2 = #createdFrames
	local regionsBeforeR2 = countSubtreeRegions(viewR2B)
	viewR2B:SetChartStyle("line")
	for slideStep = 1, 4 do
		viewR2B:Refresh(false)
		viewR2B:NextSlide(false)
	end
	if Theme and Theme.SetSkin and Theme.SetMode then
		Theme.SetSkin("standard", false)
		Theme.SetMode("dark", false)
		viewR2B:ApplyTheme()
		Theme.SetMode("light", false)
		viewR2B:ApplyTheme()
		Theme.SetMode("dark", false)
		for _, sk in ipairs({ "goblin", "orc", "human", "night_elf", "undead" }) do
			Theme.SetSkin(sk, false)
			viewR2B:ApplyTheme()
		end
		Theme.SetSkin("standard", false)
		Theme.SetMode("dark", false)
		viewR2B:ApplyTheme()
	end
	viewR2B:SetChartStyle("candles")
	viewR2B:Refresh(false)
	local framesAfterR2 = #createdFrames
	local regionsAfterR2 = countSubtreeRegions(viewR2B)
	check(framesAfterR2 == framesBeforeR2,
		"Round 2 GoblinTV: strict 0 frame allocations across Line + 4 slides + 7 themes + Candles (before="
		.. tostring(framesBeforeR2) .. ", after=" .. tostring(framesAfterR2) .. ")")
	check(regionsAfterR2 == regionsBeforeR2,
		"Round 2 GoblinTV: strict 0 region allocations across Line + 4 slides + 7 themes + Candles (before="
		.. tostring(regionsBeforeR2) .. ", after=" .. tostring(regionsAfterR2) .. ")")

	-- (d) Contiguous integer-pixel column span invariant (0px overlap, 0px gaps) on Stage & Spotlight
	viewR2B:SetChartStyle("line")
	while stR2B.slideIndex ~= 1 do viewR2B:NextSlide(false) end
	if Theme and Theme.SetSkin and Theme.SetMode then
		Theme.SetSkin("standard", false)
		Theme.SetMode("dark", false)
		viewR2B:ApplyTheme()
	end
	local function verifyContiguousAreaPool(pool, label)
		local spans = {}
		for _, strip in ipairs(pool or {}) do
			if strip:IsShown() then
				local _, _, _, sx = strip:GetPoint(1)
				local sw = strip:GetWidth()
				check(type(sx) == "number" and sx == math.floor(sx), label .. " strip sx is integer (" .. tostring(sx) .. ")")
				check(type(sw) == "number" and sw == math.floor(sw) and sw >= 1, label .. " strip sw is integer >= 1 (" .. tostring(sw) .. ")")
				spans[#spans + 1] = { sx = sx, sw = sw, strip = strip }
			end
		end
		check(#spans >= 10, label .. " rendered >= 10 contiguous area strips (got " .. tostring(#spans) .. ")")
		table.sort(spans, function(a, b) return a.sx < b.sx end)
		for m = 1, #spans - 1 do
			check(spans[m].sx + spans[m].sw == spans[m + 1].sx,
				string.format("%s strip #%d [%d, %d) abuts #%d [%d, %d) with 0px overlap & 0px gap",
					label, m, spans[m].sx, spans[m].sx + spans[m].sw, m + 1, spans[m + 1].sx, spans[m + 1].sx + spans[m + 1].sw))
		end
		return spans
	end
	local darkStageSpans = verifyContiguousAreaPool(ctxR2B.stage.areaPool, "Round 2 Stage")
	verifyContiguousAreaPool(ctxR2B.spot.topGraph.areaPool, "Round 2 Spotlight")

	-- (e) Luminous Bloomberg palette assertions: Dark amber + ivory core + 4.5px glow; Light burnt-amber + moderated fill
	local dGrad = darkStageSpans[1].strip._lastGradient
	check(dGrad and dGrad.orient == "VERTICAL" and dGrad.top and dGrad.bot,
		"Round 2 Dark: stage area strip recorded vertical gradient")
	check(dGrad.top.a >= 0.40 and dGrad.bot.a <= 0.06 and dGrad.top.r > 0.70 and dGrad.top.g > 0.40 and dGrad.top.b < 0.25,
		string.format("Round 2 Dark: amber mountain fill (top a=%.2f, bot a=%.2f, rgb=%.2f/%.2f/%.2f)",
			dGrad.top.a, dGrad.bot.a, dGrad.top.r, dGrad.top.g, dGrad.top.b))
	local dLine = ctxR2B.stage.linePool[1]
	local dGlow = ctxR2B.stage.glowPool[1]
	local dLC = dLine and dLine._vertexColor
	check(dLine and dLine:IsShown() and dLine._thickness == 2.0
		and dLC and dLC[1] > 0.92 and dLC[2] > 0.90 and dLC[3] > 0.85,
		string.format("Round 2 Dark: 2.0px ivory core stroke (t=%s, rgb=%.2f/%.2f/%.2f)",
			tostring(dLine and dLine._thickness), dLC and dLC[1] or 0, dLC and dLC[2] or 0, dLC and dLC[3] or 0))
	check(dGlow and dGlow:IsShown() and dGlow._thickness == 4.5,
		"Round 2 Dark: 4.5px warm outer glow stroke (t=" .. tostring(dGlow and dGlow._thickness) .. ")")

	-- Light Mode luminous palette: high-contrast burnt-amber core + moderated fill (0.26..0.36)
	if Theme and Theme.SetMode then
		Theme.SetMode("light", false)
		viewR2B:ApplyTheme()
		local lStrip = ctxR2B.stage.areaPool[1]
		local lGrad = lStrip and lStrip._lastGradient
		check(lGrad and lGrad.top and lGrad.top.a >= 0.26 and lGrad.top.a <= 0.36,
			"Round 2 Light: moderated amber mountain fill top alpha in 0.26..0.36 (got " .. tostring(lGrad and lGrad.top and lGrad.top.a) .. ")")
		local lLine = ctxR2B.stage.linePool[1]
		local lLC = lLine and lLine._vertexColor
		check(lLine and lLine:IsShown() and lLine._thickness == 2.0
			and lLC and lLC[1] < 0.55 and lLC[2] < 0.25,
			string.format("Round 2 Light: burnt-amber high-contrast core stroke (rgb=%.2f/%.2f/%.2f)",
				lLC and lLC[1] or 1, lLC and lLC[2] or 1, lLC and lLC[3] or 1))
		Theme.SetMode("dark", false)
		viewR2B:ApplyTheme()
	end

	-- (f) Wealth slide directional emerald / crimson split across start baseline
	do
		local wealthPts = {
			{ label = "D1", value = 500000 },
			{ label = "D2", value = 650000 },
			{ label = "D3", value = 720000 },
			{ label = "D4", value = 480000 },
			{ label = "D5", value = 320000 },
			{ label = "D6", value = 410000 },
			{ label = "D7", value = 600000 },
		}
		local savedSlides = stR2B.snap.slides
		stR2B.snap.slides = {
			{ id = "wealth", kind = "wealth", title = "Net Worth Trajectory", points = wealthPts },
		}
		stR2B.slideIndex = 1
		BUI._Render.renderStage(ctxR2B)
		verifyContiguousAreaPool(ctxR2B.stage.areaPool, "Round 2 Wealth")
		local sawEmeraldLine, sawCrimsonLine = false, false
		for _, ln in ipairs(ctxR2B.stage.linePool) do
			if ln:IsShown() and ln._vertexColor then
				local c = ln._vertexColor
				if c[2] > c[1] + 0.2 then sawEmeraldLine = true end
				if c[1] > c[2] + 0.2 then sawCrimsonLine = true end
			end
		end
		local sawEmeraldFill, sawCrimsonFill = false, false
		for _, ar in ipairs(ctxR2B.stage.areaPool) do
			if ar:IsShown() and ar._lastGradient and ar._lastGradient.top and ar._lastGradient.bot then
				local gTop, gBot = ar._lastGradient.top, ar._lastGradient.bot
				if gTop.g > gTop.r + 0.2 and gTop.a > gBot.a then sawEmeraldFill = true end
				if gBot.r > gBot.g + 0.2 and gBot.a > gTop.a then sawCrimsonFill = true end
			end
		end
		check(sawEmeraldLine and sawCrimsonLine,
			"Round 2 Wealth: directional emerald/crimson line split across baseline (emerald="
			.. tostring(sawEmeraldLine) .. ", crimson=" .. tostring(sawCrimsonLine) .. ")")
		check(sawEmeraldFill and sawCrimsonFill,
			"Round 2 Wealth: directional emerald (peak top) / crimson (peak bottom) area fills (emerald="
			.. tostring(sawEmeraldFill) .. ", crimson=" .. tostring(sawCrimsonFill) .. ")")
		stR2B.snap.slides = savedSlides
	end

	if Theme and Theme.SetSkin and Theme.SetMode then
		Theme.SetSkin(origSkin, false)
		Theme.SetMode(origMode, false)
	end
	_G.CreateColor = origCreateColor
	_G.CreateFrame = origCreateFrame
	restoreMarketHooks()
	viewR2B:Hide()
	hostR2B:Hide()
end

---------------------------------------------------------------------------------------------------
-- 14. Goblin TV Round 3: P2 Cleanup, Translucent Ticker Cards + Warm Amber Spotlight,
--     Two-Phase Split Sparklines (White -> Green/Red) + Vertical Session Divider,
--     Tabular Hierarchy & Bottom-Right GoblinTV Watermark / Live Clock Footer
---------------------------------------------------------------------------------------------------
do
	resetState(BASE_NOW)
	local priceBank, priceMap = seedCommonMarket(BASE_NOW)
	installMarketHooks(priceMap)
	WL.Add({ kind = "item", itemID = 13512, name = "Flask of Supreme Power" })
	WL.Add({ kind = "recipe", spellID = 12622, itemID = 10504, name = "Green Lens" })
	Store.Append({
		time = BASE_NOW - 3600, type = "CRAFT", char = CHAR_MAIN, econ = ECON,
		itemID = 10504, qty = 10, unit = 150000, total = 0, cogs = 1500000,
		extra = { spellID = 12622, name = "Green Lens" },
	})
	Store.Append({
		time = BASE_NOW - 5400, type = "AH_BUY", char = CHAR_MAIN, econ = ECON,
		itemID = 4304, qty = 100, unit = 800, total = -80000,
		extra = { name = "Thick Leather" },
	})
	Store.Append({
		time = BASE_NOW - 1800, type = "AH_SELL", char = CHAR_MAIN, econ = ECON,
		itemID = 10504, qty = 2, unit = 265000, total = 503500, cogs = 300000,
		extra = { name = "Green Lens", gross = 530000, fee = 26500 },
	})

	local H = BUI._H
	check(H.getPooledLine == nil and H.getPooledTex == nil,
		"Round 3 P2 Hygiene: unused H.getPooledLine and H.getPooledTex removed")

	-- Wrap CreateColor & CreateFrame to inspect vertical gradients on rail card glowBg / plateBg
	local origCreateColor = _G.CreateColor
	local origCreateFrame = _G.CreateFrame
	_G.CreateColor = function(r, g, b, a)
		return {
			r = r, g = g, b = b, a = a,
			SetRGBA = function(self, nr, ng, nb, na)
				self.r, self.g, self.b, self.a = nr, ng, nb, na
			end,
		}
	end
	local function wrapTexR3(t)
		if type(t) ~= "table" or t._r3Wrapped then return t end
		t._r3Wrapped = true
		t.SetGradient = function(self, orient, c1, c2)
			self._lastGradient = {
				orient = orient,
				bot = c1 and { r = c1.r, g = c1.g, b = c1.b, a = c1.a } or nil,
				top = c2 and { r = c2.r, g = c2.g, b = c2.b, a = c2.a } or nil,
			}
		end
		return t
	end
	_G.CreateFrame = function(...)
		local f = origCreateFrame(...)
		local origCT = f.CreateTexture
		f.CreateTexture = function(self, ...)
			return wrapTexR3(origCT(self, ...))
		end
		return f
	end

	local origSkin = Theme and Theme.GetSkin and Theme.GetSkin() or "standard"
	local origMode = Theme and Theme.GetMode and Theme.GetMode() or "dark"
	if Theme and Theme.SetSkin and Theme.SetMode then
		Theme.SetSkin("standard", false)
		Theme.SetMode("dark", false)
	end

	local hostR3 = CreateFrame("Frame", "MMTestBloombergRound3Host", UIParent)
	hostR3:SetSize(1440, 820)
	hostR3:Show()
	local viewR3 = BUI.Create(hostR3, {
		getEconKey = function() return ECON end,
		getPriceBank = function() return priceBank end,
		getFreshnessText = function() return "Live" end,
		getPlayerName = function() return "Thrall" end,
	})
	_G.CreateFrame = origCreateFrame

	viewR3:Layout(1440, 820)
	viewR3:Show()
	viewR3:SetChartStyle("line")
	viewR3:Refresh(true)
	local ctxR3 = viewR3._ctx
	local stR3 = viewR3:GetState()

	-- (1) P2 Hygiene: Light WCAG AA refLabelFs & amberHex ("8f3800"), plus 0 BuildSnapshot on Refresh(false) after ApplyTheme
	if Theme and Theme.SetMode then
		local origBuildSnap = BModel.BuildSnapshot
		local buildSnapCalls = 0
		BModel.BuildSnapshot = function(...)
			buildSnapCalls = buildSnapCalls + 1
			return origBuildSnap(...)
		end
		Theme.SetMode("light")
		viewR3:Refresh(false)
		BModel.BuildSnapshot = origBuildSnap
		check(buildSnapCalls == 0,
			"Round 3 P2 Hygiene: Theme.SetMode('light') -> Refresh(false) triggers 0 BuildSnapshot calls (got "
			.. tostring(buildSnapCalls) .. ")")

		-- Ensure stage slide 1 has a positive refValue so refLabelFs and legendFs show amberHex
		if stR3.snap and stR3.snap.slides and stR3.snap.slides[1] then
			local sl1 = stR3.snap.slides[1]
			local prevRef = sl1.refValue
			if not (prevRef and prevRef > 0) then sl1.refValue = 120000 end
			stR3.slideIndex = 1
			BUI._Render.renderStage(ctxR3)
			BUI._Render.renderSpotlight(ctxR3)
			local rr, rg, rb = ctxR3.stage.refLabelFs:GetTextColor()
			check(ctxR3.stage.refLabelFs:IsShown() and rr <= 0.60 and rg <= 0.25 and rb <= 0.05,
				string.format("Round 3 P2 Hygiene Light: refLabelFs WCAG AA #8F3800 (r=%.3f, g=%.3f, b=%.3f)", rr, rg, rb))
			local stageLeg = tostring(ctxR3.stage.legendFs:GetText() or "")
			local spotLeg = tostring(ctxR3.spot.topGraph.legendFs:GetText() or "")
			check(stageLeg:find("8f3800", 1, true) ~= nil and stageLeg:find("b85c04", 1, true) == nil,
				"Round 3 P2 Hygiene Light: stage legend uses 8f3800 and not b85c04 (" .. stageLeg .. ")")
			check(spotLeg:find("8f3800", 1, true) ~= nil and spotLeg:find("b85c04", 1, true) == nil,
				"Round 3 P2 Hygiene Light: spotlight legend uses 8f3800 and not b85c04 (" .. spotLeg .. ")")
			sl1.refValue = prevRef
		end
	end

	-- (2) Obsidian Black Ticker Cards (ZERO orange gradient wash, glowBg hidden across all skins)
	local function verifyTileCard(tile, label, isLightMode)
		check(tile.sep == nil, label .. ": dead tile.sep deleted")
		check(type(tile.edges) == "table" and #tile.edges == 4, label .. ": tile.edges pre-allocates 4 perimeter hairlines")
		for idx = 1, 4 do
			local e = tile.edges[idx]
			local thick = (idx <= 2) and e:GetHeight() or e:GetWidth()
			check(e and e:IsShown() and thick == 1,
				label .. ": tile.edges[" .. idx .. "] shown crisp 1px")
		end
		check(tile.glowBg == nil,
			label .. ": UI-089 dead tile.glowBg removed")
		local pc = tile.plateBg and tile.plateBg._colorTexture
		check(tile.plateBg and tile.plateBg:IsShown() and type(pc) == "table",
			label .. ": tile.plateBg painted solid via SetColorTexture")
		if isLightMode then
			check(pc[1] >= 0.95 and pc[2] >= 0.95 and pc[3] >= 0.95 and pc[4] >= 0.94,
				string.format("%s: Light plateBg crisp slate/white (%.2f, %.2f, %.2f, a=%.2f)", label, pc[1], pc[2], pc[3], pc[4]))
		else
			check(pc[1] <= 0.05 and pc[2] <= 0.05 and pc[3] <= 0.06 and pc[4] >= 0.90 and pc[1] <= pc[3],
				string.format("%s: Dark/Baron plateBg obsidian black with zero orange wash (%.3f, %.3f, %.3f, a=%.2f)", label, pc[1], pc[2], pc[3], pc[4]))
		end
		local _, _, _, sbX, sbY = tile.selBar:GetPoint(1)
		check(sbX == 1 and sbY == -1, label .. ": tile.selBar anchored at (1, -1)")
	end

	local tile1 = ctxR3.rail.tiles[1]
	check(tile1 and tile1:IsShown(), "Round 3: rail tile 1 shown")
	verifyTileCard(tile1, "Round 3 Light Card", true)

	if Theme and Theme.SetSkin and Theme.SetMode then
		Theme.SetSkin("standard", false)
		Theme.SetMode("dark", false)
		viewR3:ApplyTheme()
		verifyTileCard(tile1, "Round 3 Dark Card", false)

		Theme.SetSkin("goblin", false)
		viewR3:ApplyTheme()
		verifyTileCard(tile1, "Round 3 Baron Card", false)

		Theme.SetSkin("standard", false)
		Theme.SetMode("dark", false)
		viewR3:ApplyTheme()
	end

	-- (3) Two-Phase Split Sparkline (24h midnight divider: White -> Green/Red; multi-day: full directional, no fake divider) + 0 runtime allocs
	do
		-- Inject a 24h intraday series spanning local midnight so prior-day left renders white and today right renders emerald & crimson
		local origPts = tile1._stock and tile1._stock.points
		local origBase = tile1._stock and tile1._stock.baseline
		local origRng = tile1._stock and tile1._stock._rangeKey
		local dtCur = os.date("*t", BASE_NOW)
		local midnightTs = os.time({ year = dtCur.year, month = dtCur.month, day = dtCur.day, hour = 0, min = 0, sec = 0 })
		local vals12 = { 42000, 45000, 48000, 51000, 49000, 53000, 56000, 62000, 58000, 44000, 39000, 55000 }
		local pts24Mid = {}
		for i = 1, 12 do
			local tsI = midnightTs + (i - 7) * 3600
			pts24Mid[i] = { value = vals12[i], h = math.floor(tsI / 3600), ts = tsI }
		end
		if tile1._stock then
			tile1._stock.baseline = 50000
			tile1._stock._rangeKey = "24h"
			tile1._stock.points = pts24Mid
			BUI._Render.renderRail(ctxR3)
		end

		local bw = math.max(140, ctxR3.rail.body:GetWidth() or 200)
		local sw = math.max(60, bw - 23)
		local splitX = BUI._H.findIntradayMidnightSplitX(pts24Mid, tile1._stock, sw)
		check(splitX ~= nil and splitX > 10 and splitX < sw - 10,
			"Round 3 Sparkline (UI-074): 24h intraday series crossing midnight computes real splitX (" .. tostring(splitX) .. ")")

		check(type(tile1.vDivDots) == "table" and #tile1.vDivDots == 6,
			"Round 3 Sparkline: tile.vDivDots pre-allocates 6 vertical divider dots")
		local shownVDiv = 0
		for d = 1, #tile1.vDivDots do
			local dot = tile1.vDivDots[d]
			if dot:IsShown() then
				shownVDiv = shownVDiv + 1
				local _, _, _, dx = dot:GetPoint(1)
				check(dx == splitX, "Round 3 Sparkline: vDivDot #" .. d .. " x==" .. tostring(splitX) .. " (got " .. tostring(dx) .. ")")
			end
		end
		check(shownVDiv == 6, "Round 3 Sparkline: all 6 vDivDots shown on 24h midnight crossing (got " .. tostring(shownVDiv) .. ")")

		local shownBase = 0
		for d = 1, #tile1.baseDots do
			local dot = tile1.baseDots[d]
			if dot:IsShown() then
				shownBase = shownBase + 1
				local _, _, _, dx = dot:GetPoint(1)
				check(dx >= splitX + 2, "Round 3 Sparkline: baseDot #" .. d .. " anchored right of splitX (" .. tostring(dx) .. " > " .. tostring(splitX) .. ")")
			end
		end
		check(shownBase == 12, "Round 3 Sparkline: all 12 right-half baseDots shown (got " .. tostring(shownBase) .. ")")

		local whiteLeftCount, dirRightGreen, dirRightRed, totalShownSegs = 0, 0, 0, 0
		for s = 1, #tile1.linePool do
			local ln = tile1.linePool[s]
			if ln:IsShown() then
				totalShownSegs = totalShownSegs + 1
				local sp, ep, vc = ln._startPoint, ln._endPoint, ln._vertexColor
				if sp and ep and vc then
					local x1, x2 = sp[3] or 0, ep[3] or 0
					if x2 <= splitX + 0.01 then
						if vc[1] > 0.90 and vc[2] > 0.90 and vc[3] > 0.90 then
							whiteLeftCount = whiteLeftCount + 1
						end
					elseif x1 >= splitX - 0.01 then
						if vc[2] > vc[1] + 0.2 then
							dirRightGreen = dirRightGreen + 1
						elseif vc[1] > vc[2] + 0.2 then
							dirRightRed = dirRightRed + 1
						end
					end
				end
			end
		end
		check(totalShownSegs > 0 and totalShownSegs <= 64 and #tile1.linePool == 64,
			"Round 3 Sparkline: rendered segments bounded <= 64 (shown=" .. tostring(totalShownSegs) .. ", pool=" .. tostring(#tile1.linePool) .. ")")
		check(whiteLeftCount >= 4,
			"Round 3 Sparkline Dark: prior-day left half on 24h renders crisp white segments (got " .. tostring(whiteLeftCount) .. ")")
		check(dirRightGreen >= 1 and dirRightRed >= 1,
			"Round 3 Sparkline Dark: today right half on 24h renders directional emerald & crimson segments (green="
			.. tostring(dirRightGreen) .. ", red=" .. tostring(dirRightRed) .. ")")

		-- Multi-day (7d) hides vDivDots and draws full-width directional strokes (UI-074)
		if tile1._stock then
			local pts7d = {}
			local d0 = math.floor(BASE_NOW / 86400) - 6
			for i = 1, 7 do
				pts7d[i] = { value = vals12[i + 5], d = d0 + i - 1 }
			end
			tile1._stock._rangeKey = "7d"
			tile1._stock.points = pts7d
			BUI._Render.renderRail(ctxR3)
			local shownVDiv7d = 0
			for d = 1, #tile1.vDivDots do
				if tile1.vDivDots[d]:IsShown() then shownVDiv7d = shownVDiv7d + 1 end
			end
			check(shownVDiv7d == 0,
				"Round 3 Sparkline (UI-074): 7d multi-day hides fake 52% vDivDots (got " .. tostring(shownVDiv7d) .. ")")
			tile1._stock.points = origPts
			tile1._stock.baseline = origBase
			tile1._stock._rangeKey = origRng
		end

		-- Strict 0 runtime frame & region allocations across all 7 themes/skins
		local function countSubtreeRegionsR3(root)
			local total = 0
			for i = 1, #createdFrames do
				local f = createdFrames[i]
				if f and isDescendantOf(f, root) and type(f._regions) == "table" then
					total = total + #f._regions
				end
			end
			return total
		end
		local framesBeforeR3 = #createdFrames
		local regionsBeforeR3 = countSubtreeRegionsR3(viewR3)
		if Theme and Theme.SetSkin and Theme.SetMode then
			Theme.SetSkin("standard", false)
			Theme.SetMode("dark", false)
			viewR3:ApplyTheme()
			Theme.SetMode("light", false)
			viewR3:ApplyTheme()
			Theme.SetMode("dark", false)
			for _, sk in ipairs({ "goblin", "orc", "human", "night_elf", "undead" }) do
				Theme.SetSkin(sk, false)
				viewR3:ApplyTheme()
			end
			Theme.SetSkin("standard", false)
			Theme.SetMode("dark", false)
			viewR3:ApplyTheme()
		end
		check(#createdFrames == framesBeforeR3,
			"Round 3: 0 runtime frame allocations across all 7 themes/skins (before="
			.. tostring(framesBeforeR3) .. ", after=" .. tostring(#createdFrames) .. ")")
		check(countSubtreeRegionsR3(viewR3) == regionsBeforeR3,
			"Round 3: 0 runtime region allocations across all 7 themes/skins (before="
			.. tostring(regionsBeforeR3) .. ", after=" .. tostring(countSubtreeRegionsR3(viewR3)) .. ")")
	end

	-- (4) GoblinTV Bottom-Right Footer, Live Clock (GetGameTime + fallback nowOverride), Non-Overlap & 0 OnUpdate
	do
		local ft = ctxR3.rail.footer
		check(ft ~= nil and ft.brandFs ~= nil and ft.timeFs ~= nil,
			"Round 3 Footer: rail.footer pre-allocated with brandFs and timeFs")
		check(ft.brandFs:GetText() == "GoblinTV",
			"Round 3 Footer: brandFs renders 'GoblinTV' (got " .. tostring(ft.brandFs:GetText()) .. ")")

		local origGetGameTime = _G.GetGameTime
		_G.GetGameTime = function() return 14, 54 end
		viewR3:Refresh(false)
		local mockTxt = tostring(ft.timeFs:GetText() or "")
		check(mockTxt:find("^14:54 ST") ~= nil and mockTxt:find("[\128-\255]") == nil,
			"Round 3 Footer: mocked GetGameTime formats pure ASCII '14:54 ST ...' (got '" .. mockTxt .. "')")

		_G.GetGameTime = function() return 15, 2 end
		viewR3:OnRailAutoTick()
		local tickTxt = tostring(ft.timeFs:GetText() or "")
		check(tickTxt:find("^15:02 ST") ~= nil,
			"Round 3 Footer: OnRailAutoTick refreshes clock while visible (got '" .. tickTxt .. "')")

		_G.GetGameTime = nil
		local fbTxt = H.formatBroadcastClock(BASE_NOW)
		check(fbTxt:match("%d%d:%d%d ST") ~= nil and fbTxt:find("[\128-\255]") == nil,
			"Round 3 Footer: fallback nowOverride formats pure ASCII 'HH:MM ST ...' (got '" .. tostring(fbTxt) .. "')")
		viewR3:Refresh(false, BASE_NOW)
		local liveFbTxt = tostring(ft.timeFs:GetText() or "")
		check(liveFbTxt:match("%d%d:%d%d ST") ~= nil and liveFbTxt:find("[\128-\255]") == nil,
			"Round 3 Footer: Refresh(false, BASE_NOW) renders pure ASCII fallback timestamp (got '" .. liveFbTxt .. "')")
		_G.GetGameTime = origGetGameTime

		local r3Viewports = {
			{ w = 960,  h = 540,  label = "960x540" },
			{ w = 1036, h = 612,  label = "1036x612" },
			{ w = 1600, h = 642,  label = "1600x642" },
			{ w = 2252, h = 1298, label = "2252x1298" },
		}
		for _, vp in ipairs(r3Viewports) do
			viewR3:Layout(vp.w, vp.h)
			local g = viewR3._geometry
			check(g.railBody ~= nil and g.railFooter ~= nil,
				"Round 3 Geometry " .. vp.label .. ": exposes railBody & railFooter")
			check(not rectsOverlap(g.railBody, g.railFooter),
				"Round 3 Geometry " .. vp.label .. ": railBody does not overlap railFooter")
			check(g.railFooter.h == 48 and (g.railFooter.y + g.railFooter.h) <= (g.railPanel.y + g.railPanel.h),
				"Round 3 Geometry " .. vp.label .. ": railFooter fits cleanly inside railPanel")
		end

		local onUpdateR3 = 0
		for i = 1, #createdFrames do
			local f = createdFrames[i]
			if f and isDescendantOf(f, viewR3) and f.GetScript and f:GetScript("OnUpdate") ~= nil then
				onUpdateR3 = onUpdateR3 + 1
			end
		end
		check(onUpdateR3 == 0, "Round 3: strict 0 OnUpdate scripts across entire viewR3 subtree (got " .. tostring(onUpdateR3) .. ")")
	end

	if Theme and Theme.SetSkin and Theme.SetMode then
		Theme.SetSkin(origSkin, false)
		Theme.SetMode(origMode, false)
	end
	_G.CreateColor = origCreateColor
	_G.CreateFrame = origCreateFrame
	restoreMarketHooks()
	viewR3:Hide()
	hostR3:Hide()
end

---------------------------------------------------------------------------------------------------
-- 15. Goblin TV Round 4: R3 P2s (Footer Cache, Secret Clock Guard, 10-Tile Rail), Top News
--     (Lead Story + Rotated Amber '>' Chevrons + Status Pill + Square Filter Chips), Coming Up /
--     Timing Split Header & Amber Callout, Stage Chyron + Hover, Banner Rail, Light WCAG AA & Caps
---------------------------------------------------------------------------------------------------
do
	resetState(BASE_NOW)
	local priceBank, priceMap = seedCommonMarket(BASE_NOW)
	installMarketHooks(priceMap)
	-- Seed 12+ stocks so 1920x1080 & 2252x1298 fill all 10 rail slots
	for _, id in ipairs({ 13512, 10504, 13454, 13463, 13465, 8925, 13452, 4304, 1529, 7909, 10286, 8153 }) do
		WL.Add({ kind = "item", itemID = id })
	end
	Store.Append({
		time = BASE_NOW - 3600, type = "CRAFT", char = CHAR_MAIN, econ = ECON,
		itemID = 10504, qty = 10, unit = 150000, total = 0, cogs = 1500000,
		extra = { spellID = 12622, name = "Green Lens" },
	})
	Store.Append({
		time = BASE_NOW - 5400, type = "AH_BUY", char = CHAR_MAIN, econ = ECON,
		itemID = 4304, qty = 100, unit = 800, total = -80000,
		extra = { name = "Thick Leather" },
	})
	Store.Append({
		time = BASE_NOW - 1800, type = "AH_SELL", char = CHAR_MAIN, econ = ECON,
		itemID = 10504, qty = 2, unit = 265000, total = 503500, cogs = 300000,
		extra = { name = "Green Lens", gross = 530000, fee = 26500 },
	})

	local H = BUI._H
	local origCreateColor = _G.CreateColor
	local origCreateFrame = _G.CreateFrame
	_G.CreateColor = function(r, g, b, a)
		return {
			r = r, g = g, b = b, a = a,
			SetRGBA = function(self, nr, ng, nb, na)
				self.r, self.g, self.b, self.a = nr, ng, nb, na
			end,
		}
	end
	local function wrapTexR4(t)
		if type(t) ~= "table" or t._r4Wrapped then return t end
		t._r4Wrapped = true
		local origTC = t.SetTexCoord
		t.SetTexCoord = function(self, ...)
			self._texCoords = { ... }
			if origTC then return origTC(self, ...) end
		end
		t.SetGradient = function(self, orient, c1, c2)
			self._gradCount = (self._gradCount or 0) + 1
			self._lastGradient = {
				orient = orient,
				bot = c1 and { r = c1.r, g = c1.g, b = c1.b, a = c1.a } or nil,
				top = c2 and { r = c2.r, g = c2.g, b = c2.b, a = c2.a } or nil,
			}
		end
		return t
	end
	_G.CreateFrame = function(...)
		local f = origCreateFrame(...)
		local origCT = f.CreateTexture
		f.CreateTexture = function(self, ...)
			return wrapTexR4(origCT(self, ...))
		end
		return f
	end

	local origSkin = Theme and Theme.GetSkin and Theme.GetSkin() or "standard"
	local origMode = Theme and Theme.GetMode and Theme.GetMode() or "dark"
	if Theme and Theme.SetSkin and Theme.SetMode then
		Theme.SetSkin("standard", false)
		Theme.SetMode("dark", false)
	end

	local deepCalls, cartCalls = 0, 0
	local hostR4 = CreateFrame("Frame", "MMTestBloombergRound4Host", UIParent)
	hostR4:SetSize(1440, 820)
	hostR4:Show()
	local viewR4 = BUI.Create(hostR4, {
		getEconKey = function() return ECON end,
		getPriceBank = function() return priceBank end,
		getFreshnessText = function() return "Live" end,
		getPlayerName = function() return "Thrall" end,
		onOpenDeepAnalysis = function() deepCalls = deepCalls + 1 end,
		onAddToCart = function() cartCalls = cartCalls + 1; return true end,
	})
	_G.CreateFrame = origCreateFrame

	viewR4:Layout(1440, 820)
	viewR4:Show()
	viewR4:Refresh(true)
	local ctxR4 = viewR4._ctx
	local stR4 = viewR4:GetState()

	-- (1) R3 P2s: Footer cache, issecretvalue clock guard, MAX_RAIL_TILES == 10 & tall viewports
	do
		local ft = ctxR4.rail.footer
		local origGetGameTime = _G.GetGameTime
		_G.GetGameTime = function() return 14, 54 end
		viewR4:Refresh(false)

		local fontCalls, gradCalls, brandTextCalls, timeTextCalls = 0, 0, 0, 0
		local origBrandFont = ft.brandFs.SetFont
		local origTimeFont = ft.timeFs.SetFont
		local origBrandText = ft.brandFs.SetText
		local origTimeText = ft.timeFs.SetText
		local origBgGrad = ft.bg.SetGradient
		local origBgColor = ft.bg.SetColorTexture
		ft.brandFs.SetFont = function(self, ...) fontCalls = fontCalls + 1; return origBrandFont(self, ...) end
		ft.timeFs.SetFont = function(self, ...) fontCalls = fontCalls + 1; return origTimeFont(self, ...) end
		ft.brandFs.SetText = function(self, ...) brandTextCalls = brandTextCalls + 1; return origBrandText(self, ...) end
		ft.timeFs.SetText = function(self, ...) timeTextCalls = timeTextCalls + 1; return origTimeText(self, ...) end
		ft.bg.SetGradient = function(self, ...) gradCalls = gradCalls + 1; return origBgGrad(self, ...) end
		ft.bg.SetColorTexture = function(self, ...) gradCalls = gradCalls + 1; return origBgColor(self, ...) end

		-- Unchanged tick & Refresh(false): 0 font, 0 gradient, 0 text mutations
		viewR4:OnRailAutoTick()
		viewR4:Refresh(false)
		check(fontCalls == 0 and gradCalls == 0 and brandTextCalls == 0 and timeTextCalls == 0,
			string.format("Round 4 P2-1 Footer Cache: 0 mutations on unchanged tick/Refresh (font=%d grad=%d brand=%d time=%d)",
				fontCalls, gradCalls, brandTextCalls, timeTextCalls))

		-- Minute tick: 1 timeFs:SetText, 0 theme/font/gradient repaints
		_G.GetGameTime = function() return 14, 55 end
		viewR4:OnRailAutoTick()
		check(timeTextCalls == 1 and fontCalls == 0 and gradCalls == 0 and brandTextCalls == 0,
			string.format("Round 4 P2-1 Footer Cache: minute tick updates timeFs once with 0 theme repaints (time=%d font=%d grad=%d)",
				timeTextCalls, fontCalls, gradCalls))
		check(tostring(ft.timeFs:GetText() or ""):find("^14:55 ST") ~= nil,
			"Round 4 P2-1 Footer Cache: timeFs updated to 14:55 ST")

		-- Mode switch: 1 theme repaint, 0 redundant SetFont (idempotent Theme.ApplyFont) & 0 timeFs:SetText
		fontCalls, gradCalls, brandTextCalls, timeTextCalls = 0, 0, 0, 0
		if Theme and Theme.SetMode then
			Theme.SetMode("light", false)
			viewR4:ApplyTheme()
			check(brandTextCalls == 1 and gradCalls >= 1 and fontCalls == 0 and timeTextCalls == 0,
				string.format("Round 4 P2-1 Footer Cache: mode switch repaints theme once with 0 redundant SetFont & 0 clock churn (brand=%d grad=%d font=%d time=%d)",
					brandTextCalls, gradCalls, fontCalls, timeTextCalls))
			Theme.SetMode("dark", false)
			viewR4:ApplyTheme()
		end

		ft.brandFs.SetFont = origBrandFont
		ft.timeFs.SetFont = origTimeFont
		ft.brandFs.SetText = origBrandText
		ft.timeFs.SetText = origTimeText
		ft.bg.SetGradient = origBgGrad
		ft.bg.SetColorTexture = origBgColor

		-- P2-3: formatBroadcastClock issecretvalue fallback -> "--:-- ST"
		local origDate = _G.date
		local origIsSecret = _G.issecretvalue
		_G.GetGameTime = nil
		_G.date = function() return "SECRET_CLOCK_VAL" end
		_G.issecretvalue = function(v) return v == "SECRET_CLOCK_VAL" end
		local secClock = H.formatBroadcastClock(BASE_NOW)
		check(secClock == "--:-- ST",
			"Round 4 P2-3 Secret Clock: issecretvalue guard falls back cleanly to '--:-- ST' (got '" .. tostring(secClock) .. "')")
		_G.issecretvalue = origIsSecret
		_G.date = origDate
		_G.GetGameTime = origGetGameTime

		-- Cycle 1 Rail: locked 5 bigger proportional cards with exact 6px inter-card gaps across 960x540..2252x1298
		check(#ctxR4.rail.tiles == 5, "Cycle 1 Rail: MAX_RAIL_TILES == 5 (got " .. tostring(#ctxR4.rail.tiles) .. ")")
		for _, vp in ipairs({
			{ w = 960,  h = 540,  label = "960x540",   expH = 78 },
			{ w = 1440, h = 820,  label = "1440x820",  expH = 134 },
			{ w = 1920, h = 1080, label = "1920x1080", expH = 186 },
			{ w = 2252, h = 1298, label = "2252x1298", expH = 229 },
		}) do
			viewR4:Layout(vp.w, vp.h)
			viewR4:Refresh(false)
			local g = viewR4._geometry
			local shownTiles = 0
			for i = 1, #ctxR4.rail.tiles do
				if ctxR4.rail.tiles[i]:IsShown() then shownTiles = shownTiles + 1 end
			end
			local th = ctxR4.rail.tiles[1]:GetHeight()
			check(stR4.visibleRailTiles == 5 and shownTiles == 5,
				"Cycle 1 Rail " .. vp.label .. ": visibleRailTiles==5 & 5 tiles shown (vis=" .. tostring(stR4.visibleRailTiles) .. ", shown=" .. tostring(shownTiles) .. ")")
			check(th == vp.expH,
				"Cycle 1 Rail " .. vp.label .. ": proportional tileH==" .. tostring(vp.expH) .. " (got " .. tostring(th) .. ")")
			for i = 1, 4 do
				local _, _, _, _, yA = ctxR4.rail.tiles[i]:GetPoint(1)
				local _, _, _, _, yB = ctxR4.rail.tiles[i + 1]:GetPoint(1)
				local gapPx = math.abs(yB - yA) - th
				check(gapPx == 6,
					"Cycle 1 Rail " .. vp.label .. ": exact 6px gap between tile #" .. i .. " and #" .. (i + 1) .. " (got " .. tostring(gapPx) .. ")")
			end
			check(not rectsOverlap(g.railBody, g.railFooter),
				"Cycle 1 Rail " .. vp.label .. ": railBody does not overlap railFooter")
		end
		viewR4:Layout(1440, 820)
	end

	-- (2) Top News: title, statusPill, square filter chips, Lead rows[1] + rotated '>' rows[2..vis] + scroll
	do
		local np = ctxR4.news
		check(np.titleFs:GetText() == "Top News",
			"Round 4 Top News: header title is 'Top News' (got '" .. tostring(np.titleFs:GetText()) .. "')")
		local _, tSz = np.titleFs:GetFont()
		check(tSz == 14, "Round 4 Top News: header title font size == 14pt (got " .. tostring(tSz) .. ")")

		-- statusPill toggle & responsive width
		check(np.statusPill ~= nil and np.statusPill.bg ~= nil and type(np.statusPill.edges) == "table" and #np.statusPill.edges == 4,
			"Round 4 Top News: statusPill pre-allocated with bg and 4 crisp 1px edges")
		check(np.statusPill:GetScript("OnUpdate") == nil, "Round 4 Top News: statusPill has 0 OnUpdate")
		check(np.statusPill.label:GetText() == "Auto | 12s",
			"Round 4 Top News: statusPill shows 'Auto | 12s' while autoRotate=true (got '" .. tostring(np.statusPill.label:GetText()) .. "')")
		check(viewR4:ToggleAutoRotate() == false and np.statusPill.label:GetText() == "LIVE FEED",
			"Round 4 Top News: ToggleAutoRotate switches statusPill to 'LIVE FEED'")
		check(viewR4:ToggleAutoRotate() == true and np.statusPill.label:GetText() == "Auto | 12s",
			"Round 4 Top News: ToggleAutoRotate restores statusPill to 'Auto | 12s'")

		-- Square filter chips (plate == nil, #_borders == 4, height == 18)
		for _, fk in ipairs({ "all", "costs", "deals", "sales" }) do
			local fb = np.filterBtns[fk]
			check(fb ~= nil and fb.plate == nil and type(fb._borders) == "table" and #fb._borders == 4 and fb:GetHeight() == 18,
				"Round 4 Top News: filter chip '" .. fk .. "' uses 0px square frame (plate==nil, #_borders==4, h==18)")
		end

		-- Inject 12 rich headlines (including warn/amber badge + cartItemID) for Lead, Bullets & Wheel Scroll checks
		local origHeadlines = stR4.snap.headlines
		local r4Stories = {}
		for idx = 1, 12 do
			r4Stories[idx] = {
				id = "r4_story_" .. idx,
				category = (idx == 2) and "movers" or ((idx % 3 == 0) and "deals" or "costs"),
				severity = (idx == 2) and "alert" or "info",
				tone = (idx == 2) and "warn" or "good",
				title = "Broadcast Headline #" .. idx .. " Major Mana Potion moved +18.5% on live AH desk",
				detail = "Detailed broadcast note #" .. idx,
				itemID = 10504,
				cartItemID = 4304,
				cartQty = 5,
				cartName = "Thick Leather",
				stockKey = "item:4304",
			}
		end
		stR4.snap.headlines = r4Stories
		stR4.newsFilter = "all"
		stR4.newsOffset = 0

		for _, vp in ipairs({ { w = 960, h = 540, minLead = 42, pillW = 78 }, { w = 1440, h = 820, minLead = 48, pillW = 78 } }) do
			viewR4:Layout(vp.w, vp.h)
			BUI._Render.renderNews(ctxR4)
			local r1, r2 = np.rows[1], np.rows[2]
			check(np.statusPill:GetWidth() == vp.pillW,
				string.format("Round 4 Top News %dx%d: statusPill width == %d (got %s)", vp.w, vp.h, vp.pillW, tostring(np.statusPill:GetWidth())))
			check(r1:IsShown() and r1._isLead == true and not r1.dot:IsShown() and r1:GetHeight() >= vp.minLead,
				string.format("Round 4 Top News %dx%d: rows[1] Lead mode (_isLead=true, dot hidden, h=%s >= %d)",
					vp.w, vp.h, tostring(r1:GetHeight()), vp.minLead))
			local _, _, _, _, r2Y = r2:GetPoint(1)
			local tc2 = r2.dot._texCoords
			check(r2:IsShown() and r2._isLead == false and r2.dot:IsShown()
				and tostring(r2.dot:GetTexture() or ""):find("icon_chevron_down", 1, true) ~= nil,
				string.format("Round 4 Top News %dx%d: rows[2] bullet mode shows icon_chevron_down dot", vp.w, vp.h))
			check(type(tc2) == "table" and #tc2 == 8
				and tc2[1] == 1 and tc2[2] == 0 and tc2[3] == 0 and tc2[4] == 0
				and tc2[5] == 1 and tc2[6] == 1 and tc2[7] == 0 and tc2[8] == 1,
				string.format("Round 4 Top News %dx%d: rows[2].dot uses 8-arg 90deg CCW rotation {1,0,0,0,1,1,0,1}", vp.w, vp.h))
			check(r2Y and r2Y <= -r1:GetHeight(),
				string.format("Round 4 Top News %dx%d: rows[2] strictly below rows[1] (r2Y=%s <= -%s)", vp.w, vp.h, tostring(r2Y), tostring(r1:GetHeight())))
		end

		-- Lead row click -> Deep & Shift-click -> Cart preserved
		deepCalls, cartCalls = 0, 0
		local origShift = _G.IsShiftKeyDown
		_G.IsShiftKeyDown = function() return false end
		np.rows[1]:Click("LeftButton")
		check(deepCalls == 1, "Round 4 Top News: Lead rows[1] click opens Deep Analysis (calls=" .. tostring(deepCalls) .. ")")
		_G.IsShiftKeyDown = function() return true end
		np.rows[1]:Click("LeftButton")
		check(cartCalls == 1, "Round 4 Top News: Lead rows[1] Shift-click adds to Cart (calls=" .. tostring(cartCalls) .. ")")
		_G.IsShiftKeyDown = origShift

		-- Wheel scroll newsOffset > 0 switches rows[1] to bullet mode
		local wheelFn = np.body:GetScript("OnMouseWheel")
		check(type(wheelFn) == "function", "Round 4 Top News: news body exposes OnMouseWheel handler")
		wheelFn(np.body, -1)
		check(stR4.newsOffset > 0 and np.rows[1]._isLead == false and np.rows[1].dot:IsShown(),
			"Round 4 Top News: wheel scroll (newsOffset=" .. tostring(stR4.newsOffset) .. ") switches rows[1] to bullet mode")
		wheelFn(np.body, 1)
		check(stR4.newsOffset == 0 and np.rows[1]._isLead == true and not np.rows[1].dot:IsShown(),
			"Round 4 Top News: scrolling back to offset 0 restores Lead mode on rows[1]")

		stR4.snap.headlines = origHeadlines
		BUI._Render.renderNews(ctxR4)
	end

	-- (3) Coming Up / Timing: Split Header, Pipe Timing Strip, Warm Amber Callout & Responsive Tiers
	do
		local tp = ctxR4.timing
		check(tp.hdrLeftFs:GetText() == "Peak Windows",
			"Round 4 Timing: hdrLeftFs renders 'Peak Windows' (got '" .. tostring(tp.hdrLeftFs:GetText()) .. "')")
		check(tp.hdrDiv:GetWidth() == 1 and tp.hdrDiv:IsShown(),
			"Round 4 Timing: 1px vertical hdrDiv shown")

		-- Wide 1440x820 (timH=131 >= 94) in Dark mode
		viewR4:Layout(1440, 820)
		local rTxtDark = tostring(tp.hdrRightFs:GetText() or "")
		check(rTxtDark:find("FF9230", 1, true) ~= nil and rTxtDark:find("Trade", 1, true) ~= nil,
			"Round 4 Timing Dark: hdrRightFs highlights 'Trade' with FF9230 (" .. rTxtDark .. ")")
		local l1Wide = tostring(tp.line1:GetText() or "")
		check(l1Wide:find("Peak Sell:", 1, true) ~= nil and l1Wide:find("|", 1, true) ~= nil and l1Wide:find("Best Buy:", 1, true) ~= nil,
			"Round 4 Timing Wide: line1 renders pipe-separated 'Peak Sell: ... | Best Buy: ...' (" .. l1Wide .. ")")
		check(tp.hdrSep:IsShown() and tp.calloutFs:IsShown() and #(tp.calloutFs:GetText() or "") > 0,
			"Round 4 Timing Wide (1440x820): hdrSep and amber calloutFs shown")
		local crD, cgD, cbD = tp.calloutFs:GetTextColor()
		check(crD > 0.90 and cgD > 0.58 and cbD < 0.30,
			string.format("Round 4 Timing Dark: calloutFs warm amber #F5A342 (%.2f, %.2f, %.2f)", crD, cgD, cbD))
		local _, _, _, _, yL1W = tp.line1:GetPoint(1)
		local _, _, _, _, yCW = tp.calloutFs:GetPoint(1)
		local ptL2W = tp.line2._points and tp.line2._points[1]
		check(tp.panel:GetHeight() == 152 and yL1W == -38 and yCW == -62 and ptL2W and ptL2W[1] == "TOPLEFT" and ptL2W[5] == -86,
			string.format("Cycle 2 Timing Wide (1440x820, Spacious timH=%s): flowed vertical rhythm (-38/-62/-86, got %s/%s/%s %s)",
				tostring(tp.panel:GetHeight()), tostring(yL1W), tostring(yCW), tostring(ptL2W and ptL2W[1]), tostring(ptL2W and ptL2W[5])))

		-- 960x540 hits Standard Timing tier (timH == 98 >= 94) with compact col2W line1 format
		viewR4:Layout(960, 540)
		local l1Comp = tostring(tp.line1:GetText() or "")
		check(l1Comp:find("Sell:", 1, true) ~= nil and l1Comp:find("|", 1, true) ~= nil and l1Comp:find("Buy:", 1, true) ~= nil,
			"Cycle 2 Timing Standard (960x540): line1 renders compact 'Sell: ... | Buy: ...' (" .. l1Comp .. ")")
		local _, _, _, _, yL1S960 = tp.line1:GetPoint(1)
		local _, _, _, _, yCS960 = tp.calloutFs:GetPoint(1)
		local _, _, _, _, yL2S960 = tp.line2:GetPoint(1)
		check(tp.panel:GetHeight() == 98 and tp.hdrSep:IsShown() and tp.calloutFs:IsShown()
			and yL1S960 == -34 and yCS960 == -52 and yL2S960 == -70,
			"Cycle 2 Timing Standard (960x540, timH=98): shows hdrSep, calloutFs at -52 & line2 at -70")

		-- Explicit Compact tier (timH=83 in [78, 94))
		tp.panel:SetSize(254, 83)
		BUI._Render.renderTiming(ctxR4)
		local ptL2C = tp.line2._points and tp.line2._points[1]
		local _, _, _, _, yL1C = tp.line1:GetPoint(1)
		local _, _, _, _, yCC = tp.calloutFs:GetPoint(1)
		check(not tp.hdrSep:IsShown() and tp.calloutFs:IsShown() and yL1C == -29 and yCC == -45
			and ptL2C and ptL2C[1] == "BOTTOMLEFT" and ptL2C[5] == 6,
			"Round 4 Timing Compact (timH=83): hides hdrSep, keeps calloutFs at -45 & line2 at BOTTOMLEFT +6")

		-- Safety floor tier (timH < 78)
		tp.panel:SetSize(254, 72)
		BUI._Render.renderTiming(ctxR4)
		check(not tp.calloutFs:IsShown() and tostring(tp.line2:GetText() or ""):find("|", 1, true) ~= nil,
			"Round 4 Timing Floor (timH=72): hides calloutFs and folds focus into line2")

		viewR4:Layout(1440, 820)
	end

	-- (4) Stage Chyron + Hover, Top Studio Banner Rail, Light WCAG AA #8F3800, Zero Allocs & Bytecode Caps
	do
		local ts = ctxR4.stage.tickerStrip
		check(ts.leftBar ~= nil and ts.leftBar:GetWidth() == 3 and ts.leftBar:IsShown(),
			"Round 4 Stage Chyron: 3px tickerStrip.leftBar shown")
		local _, _, _, k1X = ctxR4.stage.kpiCells[1].kVal:GetPoint(1)
		local _, k1Sz = ctxR4.stage.kpiCells[1].kVal:GetFont()
		check(k1X == 12 and k1Sz == 12,
			"Round 4 Stage Chyron: kpiCells[1].kVal left inset == 12px & size == 12pt (x=" .. tostring(k1X) .. ", sz=" .. tostring(k1Sz) .. ")")

		local c3 = ctxR4.stage.kpiCells[3]
		check(c3.hl ~= nil and not c3.hl:IsShown(), "Round 4 Stage Chyron: kpiCells[3].hl pre-allocated and hidden")
		c3:GetScript("OnEnter")(c3)
		check(c3.hl:IsShown() and _G.GameTooltip and _G.GameTooltip:IsShown(),
			"Round 4 Stage Chyron: kpiCells[3] OnEnter shows hover hl AND GameTooltip")
		c3:GetScript("OnLeave")(c3)
		check(not c3.hl:IsShown(), "Round 4 Stage Chyron: kpiCells[3] OnLeave hides hover hl")
		c3:GetScript("OnEnter")(c3)
		viewR4:Hide()
		check(not c3.hl:IsShown(), "Round 4 Stage Chyron: view OnHide clears kpiCells[3].hl")
		viewR4:Show()

		-- Top Studio Banner bg + 1px botSep across Dark / Light / 5 Baron skins + Light WCAG AA #8F3800
		check(viewR4.banner.bg ~= nil and viewR4.banner.botSep ~= nil and viewR4.banner.botSep:GetHeight() == 1,
			"Round 4 Banner Rail: banner.bg and 1px banner.botSep pre-allocated")

		local function countSubtreeRegionsR4(root)
			local total = 0
			for i = 1, #createdFrames do
				local f = createdFrames[i]
				if f and isDescendantOf(f, root) and type(f._regions) == "table" then
					total = total + #f._regions
				end
			end
			return total
		end

		-- Ensure amber news badge exists for Light WCAG AA check
		local savedH = stR4.snap.headlines
		stR4.snap.headlines = {
			{ id = "l1", category = "costs", tone = "bad", title = "Lead story headline" },
			{ id = "l2", category = "movers", tone = "warn", title = "Amber warn bullet story" },
		}
		BUI._Render.renderNews(ctxR4)

		local framesBeforeR4 = #createdFrames
		local regionsBeforeR4 = countSubtreeRegionsR4(viewR4)
		if Theme and Theme.SetSkin and Theme.SetMode then
			Theme.SetSkin("standard", false)
			Theme.SetMode("light", false)
			viewR4:ApplyTheme()
			check(viewR4.banner.bg:IsShown() and viewR4.banner.botSep:IsShown(),
				"Round 4 Banner Rail Light: bg & botSep shown")

			-- Light WCAG AA #8F3800 checks
			local function isBurntAmberAA(r, g, b)
				return r and g and b and math.abs(r - 0.560) < 0.02 and math.abs(g - 0.220) < 0.02 and b <= 0.02
			end
			local sr, sg, sb = ctxR4.stage.slideBadge.label:GetTextColor()
			check(isBurntAmberAA(sr, sg, sb),
				string.format("Round 4 Light WCAG AA: stage.slideBadge.label uses #8F3800 (%.3f, %.3f, %.3f)", sr, sg, sb))
			local tr, tg, tb = ctxR4.timing.calloutFs:GetTextColor()
			check(isBurntAmberAA(tr, tg, tb),
				string.format("Round 4 Light WCAG AA: timing.calloutFs uses #8F3800 (%.3f, %.3f, %.3f)", tr, tg, tb))
			local tHdrLight = tostring(ctxR4.timing.hdrRightFs:GetText() or "")
			check(tHdrLight:find("8f3800", 1, true) ~= nil and tHdrLight:find("b85c04", 1, true) == nil,
				"Round 4 Light WCAG AA: timing.hdrRightFs uses 8f3800 (" .. tHdrLight .. ")")
			local dvc = ctxR4.news.rows[2].dot._vertexColor
			check(dvc and isBurntAmberAA(dvc[1], dvc[2], dvc[3]),
				"Round 4 Light WCAG AA: news.rows[2].dot uses #8F3800")
			local br, bg, bb = ctxR4.news.rows[2].badge.label:GetTextColor()
			check(isBurntAmberAA(br, bg, bb),
				string.format("Round 4 Light WCAG AA: amber news.rows[2].badge.label uses #8F3800 (%.3f, %.3f, %.3f)", br, bg, bb))
			local nr, ng, nb = ctxR4.news.titleFs:GetTextColor()
			check(nr <= 0.12 and ng <= 0.15 and nb <= 0.20,
				string.format("Round 4 Light WCAG AA: Top News titleFs uses dark #141C29 ink (%.3f, %.3f, %.3f)", nr, ng, nb))

			-- Tour Dark + all 5 Baron skins + tile clicks -> 0 runtime frame/region allocations
			Theme.SetMode("dark", false)
			viewR4:ApplyTheme()
			check(viewR4.banner.bg:IsShown() and viewR4.banner.botSep:IsShown(),
				"Round 4 Banner Rail Dark: bg & botSep shown")
			for _, sk in ipairs({ "goblin", "orc", "human", "night_elf", "undead" }) do
				Theme.SetSkin(sk, false)
				viewR4:ApplyTheme()
				check(viewR4.banner.bg:IsShown() and viewR4.banner.botSep:IsShown(),
					"Round 4 Banner Rail Baron (" .. sk .. "): bg & botSep shown")
			end
			if ctxR4.rail.tiles[1] and ctxR4.rail.tiles[1]:IsShown() then
				ctxR4.rail.tiles[1]:Click("LeftButton")
			end
			if ctxR4.rail.tiles[2] and ctxR4.rail.tiles[2]:IsShown() then
				ctxR4.rail.tiles[2]:Click("LeftButton")
			end
			ctxR4.news.filterBtns.costs:Click("LeftButton")
			ctxR4.news.filterBtns.all:Click("LeftButton")
			Theme.SetSkin("standard", false)
			Theme.SetMode("dark", false)
			viewR4:ApplyTheme()
		end
		stR4.snap.headlines = savedH

		check(#createdFrames == framesBeforeR4,
			"Round 4: strict 0 runtime frame allocations across all 7 themes/skins + clicks (before="
			.. tostring(framesBeforeR4) .. ", after=" .. tostring(#createdFrames) .. ")")
		check(countSubtreeRegionsR4(viewR4) == regionsBeforeR4,
			"Round 4: strict 0 runtime region allocations across all 7 themes/skins + clicks (before="
			.. tostring(regionsBeforeR4) .. ", after=" .. tostring(countSubtreeRegionsR4(viewR4)) .. ")")

		-- Zero OnUpdate across entire viewR4 subtree
		local onUpdateR4 = 0
		for i = 1, #createdFrames do
			local f = createdFrames[i]
			if f and isDescendantOf(f, viewR4) and f.GetScript and f:GetScript("OnUpdate") ~= nil then
				onUpdateR4 = onUpdateR4 + 1
			end
		end
		check(onUpdateR4 == 0, "Round 4: strict 0 OnUpdate scripts across viewR4 subtree (got " .. tostring(onUpdateR4) .. ")")

		-- Pure ASCII + Lua 5.1 bytecode caps check on UI_DashboardBloomberg.lua
		local srcFile = io.open(addonDir .. "UI_DashboardBloomberg.lua", "rb")
		check(srcFile ~= nil, "Round 4: opened UI_DashboardBloomberg.lua for ASCII audit")
		if srcFile then
			local srcTxt = srcFile:read("*a")
			srcFile:close()
			check(srcTxt:find("[\128-\255]") == nil, "Round 4: UI_DashboardBloomberg.lua is pure ASCII (0 non-ASCII bytes)")
			check(srcTxt:find("b85c04", 1, true) == nil, "Round 4: 0 occurrences of legacy b85c04 in UI_DashboardBloomberg.lua")
		end

		local fnBc, bcErr = loadfile(addonDir .. "UI_DashboardBloomberg.lua")
		check(fnBc ~= nil, "Round 4 Bytecode: UI_DashboardBloomberg.lua compiles cleanly: " .. tostring(bcErr))
		if fnBc then
			local dump = string.dump(fnBc)
			local intSize, sizeT, instSize, numSize = dump:byte(8), dump:byte(9), dump:byte(10), dump:byte(11)
			local pos = 13
			local function rU8() local b = dump:byte(pos); pos = pos + 1; return b end
			local function rInt(sz)
				local v = 0
				for k = 0, sz - 1 do v = v + dump:byte(pos + k) * (256 ^ k) end
				pos = pos + sz
				return v
			end
			local function skipS() local n = rInt(sizeT); pos = pos + n end
			local maxLoc, maxUp = 0, 0
			local function walkProto()
				skipS(); rInt(intSize); rInt(intSize)
				local nups, nparams = rU8(), rU8()
				rU8(); rU8()
				if nups > maxUp then maxUp = nups end
				local codeN = rInt(intSize)
				pos = pos + codeN * instSize
				local constN = rInt(intSize)
				for _ = 1, constN do
					local t = rU8()
					if t == 1 then pos = pos + 1 elseif t == 3 then pos = pos + numSize elseif t == 4 then skipS() end
				end
				local subN = rInt(intSize)
				for _ = 1, subN do walkProto() end
				local lineN = rInt(intSize)
				pos = pos + lineN * intSize
				local locN = rInt(intSize)
				local ev = {}
				for _ = 1, locN do
					skipS()
					local spc, epc = rInt(intSize), rInt(intSize)
					ev[#ev + 1] = { pc = spc, d = 1 }
					ev[#ev + 1] = { pc = epc + 1, d = -1 }
				end
				table.sort(ev, function(a, b)
					if a.pc ~= b.pc then return a.pc < b.pc end
					return a.d < b.d
				end)
				local cur = nparams
				if cur > maxLoc then maxLoc = cur end
				for k = 1, #ev do
					cur = cur + ev[k].d
					if cur > maxLoc then maxLoc = cur end
				end
				local upN = rInt(intSize)
				for _ = 1, upN do skipS() end
			end
			walkProto()
			check(maxLoc <= 180, "Round 4 Bytecode: UI_DashboardBloomberg.lua peak locals <= 180/200 (got " .. tostring(maxLoc) .. "/200)")
			check(maxUp <= 52, "Round 4 Bytecode: UI_DashboardBloomberg.lua peak upvalues <= 52/60 (got " .. tostring(maxUp) .. "/60)")
			print(string.format("BYTECODE_CAPS UI_DashboardBloomberg.lua locals=%d/200 upvalues=%d/60", maxLoc, maxUp))
		end
	end

	if Theme and Theme.SetSkin and Theme.SetMode then
		Theme.SetSkin(origSkin, false)
		Theme.SetMode(origMode, false)
	end
	_G.CreateColor = origCreateColor
	_G.CreateFrame = origCreateFrame
	restoreMarketHooks()
	viewR4:Hide()
	hostR4:Hide()
end

-- 16. Goblin TV Round 5: Final Polish, Lead Wrap, 4-Tone WCAG AA, Timing Tiers & Zero-Alloc Hardening
do
	resetState(BASE_NOW)
	local priceBank, priceMap = seedCommonMarket(BASE_NOW)
	installMarketHooks(priceMap)
	for _, id in ipairs({ 13512, 10504, 13454, 13463, 13465, 8925, 13452, 4304, 1529, 7909, 10286, 8153 }) do
		WL.Add({ kind = "item", itemID = id })
	end
	Store.Append({
		time = BASE_NOW - 3600, type = "CRAFT", char = CHAR_MAIN, econ = ECON,
		itemID = 10504, qty = 10, unit = 150000, total = 0, cogs = 1500000,
		extra = { spellID = 12622, name = "Green Lens" },
	})
	Store.Append({
		time = BASE_NOW - 5400, type = "AH_BUY", char = CHAR_MAIN, econ = ECON,
		itemID = 4304, qty = 100, unit = 800, total = -80000,
		extra = { name = "Thick Leather" },
	})
	Store.Append({
		time = BASE_NOW - 1800, type = "AH_SELL", char = CHAR_MAIN, econ = ECON,
		itemID = 10504, qty = 2, unit = 265000, total = 503500, cogs = 300000,
		extra = { name = "Green Lens", gross = 530000, fee = 26500 },
	})

	local H = BUI._H
	local origCreateFrame = _G.CreateFrame
	_G.CreateFrame = function(...)
		local f = origCreateFrame(...)
		local origCFS = f.CreateFontString
		f.CreateFontString = function(self, ...)
			local fs = origCFS(self, ...)
			if type(fs) == "table" and not fs._r5JustifyVWrapped then
				fs._r5JustifyVWrapped = true
				local origJV = fs.SetJustifyV
				fs.SetJustifyV = function(s, v)
					s._justifyV = v
					if origJV then return origJV(s, v) end
				end
			end
			return fs
		end
		return f
	end

	local origSkin = Theme and Theme.GetSkin and Theme.GetSkin() or "standard"
	local origMode = Theme and Theme.GetMode and Theme.GetMode() or "dark"
	if Theme and Theme.SetSkin and Theme.SetMode then
		Theme.SetSkin("standard", false)
		Theme.SetMode("dark", false)
	end

	local hostR5 = CreateFrame("Frame", "MMTestBloombergRound5Host", UIParent)
	hostR5:SetSize(1440, 820)
	hostR5:Show()
	local viewR5 = BUI.Create(hostR5, {
		getEconKey = function() return ECON end,
		getPriceBank = function() return priceBank end,
		getFreshnessText = function() return "Live" end,
		getPlayerName = function() return "Thrall" end,
	})
	_G.CreateFrame = origCreateFrame

	viewR5:Layout(1440, 820)
	viewR5:Show()
	viewR5:Refresh(true)
	local ctxR5 = viewR5._ctx
	local stR5 = viewR5:GetState()

	local function srgbLin(c)
		c = (c < 0) and 0 or ((c > 1) and 1 or c)
		if c <= 0.04045 then return c / 12.92 end
		return ((c + 0.055) / 1.055) ^ 2.4
	end
	local function relLum(r, g, b)
		return 0.2126 * srgbLin(r) + 0.7152 * srgbLin(g) + 0.0722 * srgbLin(b)
	end
	local function wcagCR(fg, bgTint, bgAlpha, cardRgb)
		local a = bgAlpha or 0
		local br = (bgTint[1] or 0) * a + (cardRgb[1] or 0) * (1 - a)
		local bg = (bgTint[2] or 0) * a + (cardRgb[2] or 0) * (1 - a)
		local bb = (bgTint[3] or 0) * a + (cardRgb[3] or 0) * (1 - a)
		local l1 = relLum(fg[1] or 0, fg[2] or 0, fg[3] or 0)
		local l2 = relLum(br, bg, bb)
		if l1 < l2 then l1, l2 = l2, l1 end
		return (l1 + 0.05) / (l2 + 0.05)
	end
	local function countSubtreeRegionsR5(root)
		local total = 0
		for i = 1, #createdFrames do
			local f = createdFrames[i]
			if f and isDescendantOf(f, root) and type(f._regions) == "table" then
				total = total + #f._regions
			end
		end
		return total
	end

	-- (a) P1-1: Lead Headline Budget & Vertical Alignment across 5 viewports + wheel scroll
	do
		local np = ctxR5.news
		local savedH = stR5.snap.headlines
		local longTitle = "Goblin TV Breaking Broadcast Alert: Flask of Supreme Power auction house supply plunged across Ironforge and Orgrimmar while Black Lotus prices surged"
		check(#longTitle >= 150, "Round 5 P1-1: test headline is >= 150 chars (" .. tostring(#longTitle) .. ")")
		local r5Stories = {
			{ id = "r5_lead", category = "costs", tone = "bad", title = longTitle },
			{ id = "r5_b2", category = "deals", tone = "good", title = "Second bullet story for wheel scroll transition" },
			{ id = "r5_b3", category = "movers", tone = "warn", title = "Third bullet story for wheel scroll transition" },
			{ id = "r5_b4", category = "sales", tone = "info", title = "Fourth bullet story for wheel scroll transition" },
			{ id = "r5_b5", category = "sales", tone = "good", title = "Fifth bullet story for wheel scroll transition" },
			{ id = "r5_b6", category = "costs", tone = "bad", title = "Sixth bullet story for wheel scroll transition" },
			{ id = "r5_b7", category = "deals", tone = "good", title = "Seventh bullet story for wheel scroll transition" },
			{ id = "r5_b8", category = "movers", tone = "warn", title = "Eighth bullet story for wheel scroll transition" },
		}
		stR5.snap.headlines = r5Stories
		stR5.newsFilter = "all"
		stR5.newsOffset = 0

		local vps = {
			{ w = 960,  h = 540,  expectEllipsis = true },
			{ w = 1036, h = 612,  expectEllipsis = true },
			{ w = 1280, h = 720,  expectEllipsis = true },
			{ w = 1440, h = 820,  expectEllipsis = true },
			{ w = 1920, h = 1080, expectEllipsis = false },
		}
		for _, vp in ipairs(vps) do
			viewR5:Layout(vp.w, vp.h)
			BUI._Render.renderNews(ctxR5)
			local r1 = np.rows[1]
			local bodyW = np.body:GetWidth()
			local leadBoxW = math.max(140, bodyW - 90)
			local txt = tostring(r1.titleFs:GetText() or "")
			check((#txt * 7.6) <= (1.85 * leadBoxW),
				string.format("Round 5 P1-1 %dx%d: Lead chars*7.6 (%.1f) <= 1.85*leadBoxW (%.1f) [len=%d]",
					vp.w, vp.h, #txt * 7.6, 1.85 * leadBoxW, #txt))
			if vp.expectEllipsis then
				check(txt:sub(-3) == "...",
					string.format("Round 5 P1-1 %dx%d: 150-char Lead truncates cleanly with '...' (got '%s')", vp.w, vp.h, txt:sub(-16)))
			end
			local p1 = r1.titleFs._points and r1.titleFs._points[1]
			local p2 = r1.titleFs._points and r1.titleFs._points[2]
			check(p1 and p1[1] == "TOPLEFT" and p1[4] == 8 and p1[5] == -3
				and p2 and p2[1] == "BOTTOMRIGHT" and p2[4] == -76 and p2[5] == 3,
				string.format("Round 5 P1-1 %dx%d: Lead titleFs inset TOPLEFT(8,-3)/BOTTOMRIGHT(-76,3)", vp.w, vp.h))
			check(r1.titleFs._justifyV == "TOP",
				string.format("Round 5 P1-1 %dx%d: Lead titleFs SetJustifyV('TOP') (got '%s')", vp.w, vp.h, tostring(r1.titleFs._justifyV)))
		end

		-- Wheel scroll restores MIDDLE vertical justification on rows[1]
		viewR5:Layout(960, 540)
		local wheelFn = np.body:GetScript("OnMouseWheel")
		wheelFn(np.body, -1)
		check(stR5.newsOffset == 1 and np.rows[1]._isLead == false and np.rows[1].titleFs._justifyV == "MIDDLE",
			"Round 5 P1-1: wheel scroll (newsOffset=1) restores rows[1] SetJustifyV('MIDDLE') (got '" .. tostring(np.rows[1].titleFs._justifyV) .. "')")
		wheelFn(np.body, 1)
		check(stR5.newsOffset == 0 and np.rows[1]._isLead == true and np.rows[1].titleFs._justifyV == "TOP",
			"Round 5 P1-1: scrolling back to offset 0 restores rows[1] SetJustifyV('TOP')")

		stR5.snap.headlines = savedH
		viewR5:Layout(1440, 820)
	end

	-- (b) P1-2: 4-Tone News Badge WCAG AA (>= 4.5:1) across Light, Dark & All 5 Baron Skins
	do
		local np = ctxR5.news
		local savedH = stR5.snap.headlines
		stR5.snap.headlines = {
			{ id = "t_warn", category = "movers", tone = "warn", badge = "WATCH", title = "Warn tone lead headline" },
			{ id = "t_info", category = "sales",  tone = "info", badge = "INFO",  title = "Info tone bullet headline" },
			{ id = "t_good", category = "deals",  tone = "good", badge = "BUY ZONE", title = "Good tone bullet headline" },
			{ id = "t_bad",  category = "costs",  tone = "bad",  badge = "COSTS", title = "Bad tone bullet headline" },
		}
		stR5.newsFilter = "all"
		stR5.newsOffset = 0

		local toneOrder = { "warn", "info", "good", "bad" }
		local lightExpectedInk = {
			warn = { 0.560, 0.220, 0.000 }, -- #8F3800
			info = { 0.000, 0.384, 0.800 }, -- #0062CC (pal.textBlue)
			good = { 0.000, 0.408, 0.141 }, -- #006824
			bad  = { 0.722, 0.078, 0.102 }, -- #B8141A
		}
		local function rgbNear(r, g, b, exp)
			return r and g and b
				and math.abs(r - exp[1]) < 0.015
				and math.abs(g - exp[2]) < 0.015
				and math.abs(b - exp[3]) < 0.015
		end

		if Theme and Theme.SetSkin and Theme.SetMode then
			-- Standard Light
			Theme.SetSkin("standard", false)
			Theme.SetMode("light", false)
			viewR5:ApplyTheme()
			local lightCardBot = { 0.941, 0.956, 0.981 }
			for idx, toneName in ipairs(toneOrder) do
				local row = np.rows[idx]
				local fr, fg, fb = row.badge.label:GetTextColor()
				local bgc = row.badge.bg._colorTexture
				check(bgc and math.abs((bgc[4] or 0) - 0.10) < 0.005,
					string.format("Round 5 P1-2 Light '%s': badge bg alpha == 0.10 (got %s)", toneName, tostring(bgc and bgc[4])))
				check(rgbNear(fr, fg, fb, lightExpectedInk[toneName]),
					string.format("Round 5 P1-2 Light '%s': exact WCAG AA ink (got %.3f, %.3f, %.3f)", toneName, fr, fg, fb))
				local cr = wcagCR({ fr, fg, fb }, bgc, bgc[4], lightCardBot)
				check(cr >= 4.5,
					string.format("Round 5 P1-2 Light '%s': WCAG AA CR >= 4.5:1 over worst-case card_bot (got %.2f:1)", toneName, cr))
			end

			-- Standard Dark
			Theme.SetSkin("standard", false)
			Theme.SetMode("dark", false)
			viewR5:ApplyTheme()
			local darkCardTop = { 0.083, 0.124, 0.182 }
			for idx, toneName in ipairs(toneOrder) do
				local row = np.rows[idx]
				local fr, fg, fb = row.badge.label:GetTextColor()
				local bgc = row.badge.bg._colorTexture
				check(bgc and math.abs((bgc[4] or 0) - 0.18) < 0.005,
					string.format("Round 5 P1-2 Dark '%s': badge bg alpha == 0.18 (got %s)", toneName, tostring(bgc and bgc[4])))
				local cr = wcagCR({ fr, fg, fb }, bgc, bgc[4], darkCardTop)
				check(cr >= 4.5,
					string.format("Round 5 P1-2 Dark '%s': WCAG AA CR >= 4.5:1 over worst-case dark_card_top (got %.2f:1)", toneName, cr))
			end

			-- All 5 Baron Skins
			for _, sk in ipairs({ "goblin", "orc", "human", "night_elf", "undead" }) do
				Theme.SetSkin(sk, false)
				viewR5:ApplyTheme()
				local pal = H.getPalette()
				local cb = pal.cardBg or { 0.08, 0.09, 0.12, 1 }
				local baronCard = { (cb[1] or 0.08) * 0.55, (cb[2] or 0.09) * 0.55, (cb[3] or 0.12) * 0.55 }
				for idx, toneName in ipairs(toneOrder) do
					local row = np.rows[idx]
					local fr, fg, fb = row.badge.label:GetTextColor()
					local bgc = row.badge.bg._colorTexture
					local cr = wcagCR({ fr, fg, fb }, bgc, bgc[4], baronCard)
					check(cr >= 4.5,
						string.format("Round 5 P1-2 Baron '%s' tone '%s': WCAG AA CR >= 4.5:1 (got %.2f:1)", sk, toneName, cr))
				end
			end

			Theme.SetSkin("standard", false)
			Theme.SetMode("dark", false)
			viewR5:ApplyTheme()
		end
		stR5.snap.headlines = savedH
		BUI._Render.renderNews(ctxR5)
	end

	-- (c) P1-3 & P2-3: Timing Header Threshold (336), Empty State, 4 Vertical Tiers & _layoutSig Cache
	do
		local tp = ctxR5.timing
		-- Header threshold: col2W = 310, 330 -> compact 10pt "Trade Hours"; col2W = 336, 341 -> wide 12pt "Best Trade Hours"
		for _, wCase in ipairs({
			{ w = 310, compact = true },
			{ w = 330, compact = true },
			{ w = 336, compact = false },
			{ w = 341, compact = false },
		}) do
			tp.panel:SetSize(wCase.w, 110)
			BUI._Render.renderTiming(ctxR5)
			local _, hSz = tp.hdrRightFs:GetFont()
			local hTxt = tostring(tp.hdrRightFs:GetText() or "")
			if wCase.compact then
				check(hSz == 10 and hTxt:find("Best ", 1, true) == nil and hTxt:find("Trade", 1, true) ~= nil and hTxt:find("Hours", 1, true) ~= nil,
					string.format("Round 5 P1-3 Timing col2W=%d: compact 10pt 'Trade Hours' (sz=%s txt='%s')", wCase.w, tostring(hSz), hTxt))
			else
				check(hSz == 12 and hTxt:find("Best ", 1, true) ~= nil and hTxt:find("Trade", 1, true) ~= nil and hTxt:find("Hours", 1, true) ~= nil,
					string.format("Round 5 P1-3 Timing col2W=%d: wide 12pt 'Best Trade Hours' (sz=%s txt='%s')", wCase.w, tostring(hSz), hTxt))
			end
		end

		-- Empty timing state: no "Open AH to scan" duplication in line1; calloutFs carries scan prompt
		local savedSnap = stR5.snap
		local savedSel = stR5.selectedStock
		stR5.snap = H.emptySnapshot(ECON, "7d", "all", "Live")
		stR5.selectedStock = nil

		viewR5:Layout(960, 540)
		local l1EmptyCompact = tostring(tp.line1:GetText() or "")
		check(l1EmptyCompact == "Sell: -- | Buy: --" and l1EmptyCompact:find("Open AH to scan", 1, true) == nil,
			"Round 5 P1-3 Empty 960x540: line1 == 'Sell: -- | Buy: --' (got '" .. l1EmptyCompact .. "')")
		check(tp.calloutFs:GetText() == "Scan AH for Live Trade Windows",
			"Round 5 P1-3 Empty 960x540: calloutFs == 'Scan AH for Live Trade Windows'")

		viewR5:Layout(1440, 820)
		local l1EmptyWide = tostring(tp.line1:GetText() or "")
		check(l1EmptyWide == "Peak Sell: --  |  Best Buy: --" and l1EmptyWide:find("Open AH to scan", 1, true) == nil,
			"Round 5 P1-3 Empty 1440x820: line1 == 'Peak Sell: --  |  Best Buy: --' (got '" .. l1EmptyWide .. "')")
		check(tp.calloutFs:GetText() == "Scan AH for Live Trade Windows",
			"Round 5 P1-3 Empty 1440x820: calloutFs == 'Scan AH for Live Trade Windows'")

		stR5.snap = savedSnap
		stR5.selectedStock = savedSel

		-- All 4 vertical tiers
		-- Floor (timH=72)
		tp.panel:SetSize(254, 72)
		BUI._Render.renderTiming(ctxR5)
		local _, _, _, _, yL1F = tp.line1:GetPoint(1)
		local ptL2F = tp.line2._points and tp.line2._points[1]
		check(not tp.hdrSep:IsShown() and not tp.calloutFs:IsShown() and yL1F == -29
			and ptL2F and ptL2F[1] == "BOTTOMLEFT" and ptL2F[5] == 7,
			"Round 5 P2-3 Timing Tier Floor (timH=72): hdrSep/calloutFs hidden, line1 -29, line2 BOTTOMLEFT +7")

		-- Compact (explicit timH=83)
		tp.panel:SetSize(254, 83)
		BUI._Render.renderTiming(ctxR5)
		local _, _, _, _, yL1C = tp.line1:GetPoint(1)
		local _, _, _, _, yCC = tp.calloutFs:GetPoint(1)
		local ptL2C = tp.line2._points and tp.line2._points[1]
		check(not tp.hdrSep:IsShown() and tp.calloutFs:IsShown() and yL1C == -29 and yCC == -45
			and ptL2C and ptL2C[1] == "BOTTOMLEFT" and ptL2C[5] == 6,
			"Round 5 P2-3 Timing Tier Compact (timH=83): hdrSep hidden, -29/-45/BOTTOMLEFT +6")

		-- Standard (960x540 timH=98)
		viewR5:Layout(960, 540)
		local _, _, _, _, yL1S = tp.line1:GetPoint(1)
		local _, _, _, _, yCS = tp.calloutFs:GetPoint(1)
		local _, _, _, _, yL2S = tp.line2:GetPoint(1)
		local _, l1SzS = tp.line1:GetFont()
		local _, cSzS = tp.calloutFs:GetFont()
		check(tp.panel:GetHeight() == 98 and tp.hdrSep:IsShown() and tp.calloutFs:IsShown() and l1SzS == 11 and cSzS == 12
			and yL1S == -34 and yCS == -52 and yL2S == -70,
			string.format("Cycle 2 Timing Tier Standard (960x540 timH=%s): -34/-52/-70, 11/12pt", tostring(tp.panel:GetHeight())))

		-- Spacious (1280x720 timH=134, 1440x820/1920x1080/2252x1298 capped at timH=152)
		for _, vp in ipairs({ { w = 1280, h = 720 }, { w = 1440, h = 820 }, { w = 1920, h = 1080 }, { w = 2252, h = 1298 } }) do
			viewR5:Layout(vp.w, vp.h)
			local _, _, _, _, yL1Sp = tp.line1:GetPoint(1)
			local _, _, _, _, yCSp = tp.calloutFs:GetPoint(1)
			local ptL2Sp = tp.line2._points and tp.line2._points[1]
			local _, l1SzSp = tp.line1:GetFont()
			local _, cSzSp = tp.calloutFs:GetFont()
			check(tp.panel:GetHeight() <= 152 and tp.hdrSep:IsShown() and tp.calloutFs:IsShown() and l1SzSp == 12 and cSzSp == 13
				and yL1Sp == -38 and yCSp == -62 and ptL2Sp and ptL2Sp[1] == "TOPLEFT" and ptL2Sp[5] == -86,
				string.format("Cycle 2 Timing Tier Spacious (%dx%d timH=%s): <=152, -38/-62/-86, 12/13pt",
					vp.w, vp.h, tostring(tp.panel:GetHeight())))
		end

		-- _layoutSig cache spy: 2 unchanged renderTiming calls = 0 ClearAllPoints/SetFont/SetText mutations; theme switch repaints once
		viewR5:Layout(1440, 820)
		local capCalls, fontCalls, txtCalls = 0, 0, 0
		local origL1CAP, origL1Font, origL1Txt = tp.line1.ClearAllPoints, tp.line1.SetFont, tp.line1.SetText
		local origHRCAP, origHRFont = tp.hdrRightFs.ClearAllPoints, tp.hdrRightFs.SetFont
		local origDivCAP = tp.hdrDiv.ClearAllPoints
		tp.line1.ClearAllPoints = function(s, ...) capCalls = capCalls + 1; return origL1CAP(s, ...) end
		tp.line1.SetFont = function(s, ...) fontCalls = fontCalls + 1; return origL1Font(s, ...) end
		tp.line1.SetText = function(s, ...) txtCalls = txtCalls + 1; return origL1Txt(s, ...) end
		tp.hdrRightFs.ClearAllPoints = function(s, ...) capCalls = capCalls + 1; return origHRCAP(s, ...) end
		tp.hdrRightFs.SetFont = function(s, ...) fontCalls = fontCalls + 1; return origHRFont(s, ...) end
		tp.hdrDiv.ClearAllPoints = function(s, ...) capCalls = capCalls + 1; return origDivCAP(s, ...) end

		BUI._Render.renderTiming(ctxR5)
		BUI._Render.renderTiming(ctxR5)
		check(capCalls == 0 and fontCalls == 0 and txtCalls == 0,
			string.format("Round 5 P2-3 Timing _layoutSig Cache: 2 unchanged calls = 0 mutations (cap=%d font=%d txt=%d)",
				capCalls, fontCalls, txtCalls))

		if Theme and Theme.SetMode then
			Theme.SetMode("light", false)
			BUI._Render.renderTiming(ctxR5)
			check(capCalls == 3 and fontCalls == 0 and txtCalls == 0,
				string.format("Round 5 P2-3 Timing _layoutSig Cache: theme switch repaints layout once with 0 redundant SetFont & 0 line1 text churn (cap=%d font=%d txt=%d)",
					capCalls, fontCalls, txtCalls))
			Theme.SetMode("dark", false)
			BUI._Render.renderTiming(ctxR5)
		end

		tp.line1.ClearAllPoints, tp.line1.SetFont, tp.line1.SetText = origL1CAP, origL1Font, origL1Txt
		tp.hdrRightFs.ClearAllPoints, tp.hdrRightFs.SetFont = origHRCAP, origHRFont
		tp.hdrDiv.ClearAllPoints = origDivCAP
	end

	-- (d) P2-1: kpiCells[3] Empty Hover Gate (nil topMover AND table without .key)
	do
		local c3 = ctxR5.stage.kpiCells[3]
		local savedMover = stR5.snap.kpis.topMover
		local function tooltipJoined()
			if not (_G.GameTooltip and type(_G.GameTooltip._lines) == "table") then return "" end
			return table.concat(_G.GameTooltip._lines, "\n")
		end

		-- Case 1: topMover = nil
		stR5.snap.kpis.topMover = nil
		BUI._Render.renderTickerStrip(ctxR5)
		c3:GetScript("OnEnter")(c3)
		check(not c3.hl:IsShown(), "Round 5 P2-1 kpiCells[3]: topMover=nil keeps c3.hl hidden on OnEnter")
		check(tooltipJoined():find("Click to focus in Market Spotlight.", 1, true) == nil,
			"Round 5 P2-1 kpiCells[3]: topMover=nil tooltip omits click hint (" .. tooltipJoined() .. ")")
		c3:GetScript("OnLeave")(c3)

		-- Case 2: topMover = { name = "X" } (no .key)
		stR5.snap.kpis.topMover = { name = "X", deltaPct = 4.2 }
		BUI._Render.renderTickerStrip(ctxR5)
		c3:GetScript("OnEnter")(c3)
		check(not c3.hl:IsShown(), "Round 5 P2-1 kpiCells[3]: topMover without .key keeps c3.hl hidden on OnEnter")
		check(tooltipJoined():find("Click to focus in Market Spotlight.", 1, true) == nil,
			"Round 5 P2-1 kpiCells[3]: topMover without .key tooltip omits click hint")
		c3:GetScript("OnLeave")(c3)

		-- Case 3: valid topMover.key restores highlight & click hint, then live refresh clearing topMover hides stale hl
		stR5.snap.kpis.topMover = savedMover or { key = "item:10504", name = "Green Lens", deltaPct = 12.5 }
		BUI._Render.renderTickerStrip(ctxR5)
		c3:GetScript("OnEnter")(c3)
		check(c3.hl:IsShown(), "Round 5 P2-1 kpiCells[3]: valid topMover.key shows c3.hl on OnEnter")
		check(tooltipJoined():find("Click to focus in Market Spotlight.", 1, true) ~= nil,
			"Round 5 P2-1 kpiCells[3]: valid topMover.key tooltip includes click hint")
		stR5.snap.kpis.topMover = nil
		BUI._Render.renderTickerStrip(ctxR5)
		check(not c3.hl:IsShown(), "Round 5 P2-1 kpiCells[3]: live refresh clearing topMover hides stale c3.hl")

		stR5.snap.kpis.topMover = savedMover
		BUI._Render.renderTickerStrip(ctxR5)
	end

	-- (e) P2-2: statusPill Width == 78px across 960x540..2252x1298
	do
		for _, vp in ipairs({
			{ w = 960, h = 540 }, { w = 1036, h = 612 }, { w = 1280, h = 720 },
			{ w = 1440, h = 820 }, { w = 1920, h = 1080 }, { w = 2252, h = 1298 },
		}) do
			viewR5:Layout(vp.w, vp.h)
			check(ctxR5.news.statusPill:GetWidth() == 78,
				string.format("Round 5 P2-2 statusPill %dx%d: width == 78 (got %s)", vp.w, vp.h, tostring(ctxR5.news.statusPill:GetWidth())))
		end
		viewR5:Layout(1440, 820)
	end

	-- (f) P2-4 Zero-Alloc H.createMiniButton:Paint, 6-Card Empty-State Tour & 7-Theme Interaction Stress
	do
		-- Measure pure btn:Paint GC delta across 50 hover/active toggles in Dark, Light, Baron (stubbing mock setters to isolate Paint allocs)
		local chip = ctxR5.news.filterBtns.costs
		local noop = function() end
		local savedBgCT = chip.bg and chip.bg.SetColorTexture
		local savedBrdCT = {}
		if chip._borders then
			for i = 1, #chip._borders do
				savedBrdCT[i] = chip._borders[i].SetColorTexture
				chip._borders[i].SetColorTexture = noop
			end
		end
		local savedHvCT = chip.hoverTex and chip.hoverTex.SetColorTexture
		local savedLblFont = chip.label and chip.label.SetFont
		local savedLblCol = chip.label and chip.label.SetTextColor
		if chip.bg then chip.bg.SetColorTexture = noop end
		if chip.hoverTex then chip.hoverTex.SetColorTexture = noop end
		if chip.label then
			chip.label.SetFont = noop
			chip.label.SetTextColor = noop
		end

		local gcCases = {
			{ skin = "standard", mode = "dark", label = "Dark" },
			{ skin = "standard", mode = "light", label = "Light" },
			{ skin = "goblin", mode = "dark", label = "Baron(goblin)" },
		}
		for _, gcCase in ipairs(gcCases) do
			if Theme and Theme.SetSkin and Theme.SetMode then
				Theme.SetSkin(gcCase.skin, false)
				Theme.SetMode(gcCase.mode, false)
			end
			local pal = H.getPalette()
			chip:Paint(pal) -- warm up
			collectgarbage("collect")
			collectgarbage("stop")
			local kbBefore = collectgarbage("count")
			for iter = 1, 50 do
				chip._hovered = (iter % 2 == 1)
				chip._active = (iter % 4 == 0)
				chip._accent = (iter % 8 == 0)
				chip:Paint(pal)
			end
			local kbDelta = collectgarbage("count") - kbBefore
			collectgarbage("restart")
			check(kbDelta < 1.0,
				string.format("Round 5 P2-4 createMiniButton:Paint (%s) 50x hover/active GC delta < 1.0 KB (got %.3f KB)",
					gcCase.label, kbDelta))
		end

		chip._hovered, chip._active, chip._accent = false, false, false
		if chip.bg then chip.bg.SetColorTexture = savedBgCT end
		if chip._borders then
			for i = 1, #chip._borders do chip._borders[i].SetColorTexture = savedBrdCT[i] end
		end
		if chip.hoverTex then chip.hoverTex.SetColorTexture = savedHvCT end
		if chip.label then
			chip.label.SetFont = savedLblFont
			chip.label.SetTextColor = savedLblCol
		end

		-- Empty-snapshot tour across all 6 cards x all 7 themes/skins
		local savedSnap = stR5.snap
		local savedSelKey = stR5.selectedKey
		local savedSelStock = stR5.selectedStock
		local emptySnap = H.emptySnapshot(ECON, "7d", "all", "Live")
		emptySnap.headlines = {}
		stR5.snap = emptySnap
		stR5.selectedKey = nil
		stR5.selectedStock = nil

		local allThemes = {
			{ skin = "standard", mode = "dark",  name = "Standard Dark" },
			{ skin = "standard", mode = "light", name = "Standard Light" },
			{ skin = "goblin",   mode = "dark",  name = "Baron goblin" },
			{ skin = "orc",      mode = "dark",  name = "Baron orc" },
			{ skin = "human",    mode = "dark",  name = "Baron human" },
			{ skin = "night_elf",mode = "dark",  name = "Baron night_elf" },
			{ skin = "undead",   mode = "dark",  name = "Baron undead" },
		}
		for _, th in ipairs(allThemes) do
			if Theme and Theme.SetSkin and Theme.SetMode then
				Theme.SetSkin(th.skin, false)
				Theme.SetMode(th.mode, false)
			end
			viewR5:ApplyTheme()
			check(ctxR5.stage.emptyFs:IsShown() and ctxR5.stage.kpiCells[3].kVal:GetText() == "No movers yet",
				"Round 5 Empty 6-Card (" .. th.name .. "): Stage emptyFs & 'No movers yet'")
			check(ctxR5.news.emptyFs:IsShown() and ctxR5.news.statusPill:GetWidth() == 78,
				"Round 5 Empty 6-Card (" .. th.name .. "): Top News emptyFs & 78px statusPill")
			check(ctxR5.spot.topGraph.emptyFs:IsShown() and ctxR5.spot.titleFs:GetText() == "Market Spotlight" and ctxR5.spot.priceFs:GetText() == "--",
				"Round 5 Empty 6-Card (" .. th.name .. "): Spotlight emptyFs, title & '--'")
			check(ctxR5.timing.line1:GetText() == "Peak Sell: --  |  Best Buy: --"
				and ctxR5.timing.calloutFs:GetText() == "Scan AH for Live Trade Windows",
				"Round 5 Empty 6-Card (" .. th.name .. "): Timing empty line1 & calloutFs")
			check(ctxR5.rail.emptyFs:IsShown() and ctxR5.rail.footer.brandFs:GetText() == "GoblinTV",
				"Round 5 Empty 6-Card (" .. th.name .. "): Rail emptyFs & GoblinTV footer watermark")
		end

		-- Restore populated snapshot & run full 7-theme/skin + clicks + hovers + wheel scroll + OnRailAutoTick stress
		stR5.snap = savedSnap
		stR5.selectedKey = savedSelKey
		stR5.selectedStock = savedSelStock
		if Theme and Theme.SetSkin and Theme.SetMode then
			Theme.SetSkin("standard", false)
			Theme.SetMode("dark", false)
		end
		viewR5:ApplyTheme()

		local framesBeforeR5 = #createdFrames
		local regionsBeforeR5 = countSubtreeRegionsR5(viewR5)

		for _, th in ipairs(allThemes) do
			if Theme and Theme.SetSkin and Theme.SetMode then
				Theme.SetSkin(th.skin, false)
				Theme.SetMode(th.mode, false)
			end
			viewR5:ApplyTheme()

			-- Hovers: kpiCells[3], news.rows, filterBtns, rail.tiles, timing.panel, statusPill
			local c3 = ctxR5.stage.kpiCells[3]
			c3:GetScript("OnEnter")(c3); c3:GetScript("OnLeave")(c3)
			if ctxR5.news.rows[1]:IsShown() then
				ctxR5.news.rows[1]:GetScript("OnEnter")(ctxR5.news.rows[1])
				ctxR5.news.rows[1]:GetScript("OnLeave")(ctxR5.news.rows[1])
			end
			for _, fk in ipairs({ "all", "costs", "deals", "sales" }) do
				local fb = ctxR5.news.filterBtns[fk]
				fb:GetScript("OnEnter")(fb); fb:GetScript("OnLeave")(fb)
			end
			ctxR5.news.filterBtns.costs:Click("LeftButton")
			ctxR5.news.filterBtns.all:Click("LeftButton")
			if ctxR5.rail.tiles[1]:IsShown() then
				ctxR5.rail.tiles[1]:GetScript("OnEnter")(ctxR5.rail.tiles[1])
				ctxR5.rail.tiles[1]:GetScript("OnLeave")(ctxR5.rail.tiles[1])
				ctxR5.rail.tiles[1]:Click("LeftButton")
			end
			ctxR5.timing.panel:GetScript("OnEnter")(ctxR5.timing.panel)
			ctxR5.timing.panel:GetScript("OnLeave")(ctxR5.timing.panel)
			local spEnter = ctxR5.news.statusPill:GetScript("OnEnter")
			local spLeave = ctxR5.news.statusPill:GetScript("OnLeave")
			if spEnter then spEnter(ctxR5.news.statusPill) end
			if spLeave then spLeave(ctxR5.news.statusPill) end

			-- Wheel scrolls & OnRailAutoTick
			local nwFn = ctxR5.news.body:GetScript("OnMouseWheel")
			if nwFn then nwFn(ctxR5.news.body, -1); nwFn(ctxR5.news.body, 1) end
			local rwFn = ctxR5.rail.body:GetScript("OnMouseWheel")
			if rwFn then rwFn(ctxR5.rail.body, -1); rwFn(ctxR5.rail.body, 1) end
			viewR5:OnRailAutoTick()
		end

		check(#createdFrames == framesBeforeR5,
			"Round 5 Stress: strict 0 runtime frame allocations across 7 themes/skins + hovers + clicks + wheel + tick (before="
			.. tostring(framesBeforeR5) .. ", after=" .. tostring(#createdFrames) .. ")")
		check(countSubtreeRegionsR5(viewR5) == regionsBeforeR5,
			"Round 5 Stress: strict 0 runtime region allocations across 7 themes/skins + hovers + clicks + wheel + tick (before="
			.. tostring(regionsBeforeR5) .. ", after=" .. tostring(countSubtreeRegionsR5(viewR5)) .. ")")

		local onUpdateR5 = 0
		for i = 1, #createdFrames do
			local f = createdFrames[i]
			if f and isDescendantOf(f, viewR5) and f.GetScript and f:GetScript("OnUpdate") ~= nil then
				onUpdateR5 = onUpdateR5 + 1
			end
		end
		check(onUpdateR5 == 0, "Round 5 Stress: strict 0 OnUpdate scripts across viewR5 subtree (got " .. tostring(onUpdateR5) .. ")")

		-- Pure ASCII check on both edited files
		for _, pathSpec in ipairs({
			{ path = addonDir .. "UI_DashboardBloomberg.lua", label = "UI_DashboardBloomberg.lua" },
			{ path = testsDir .. "test_dashboard_bloomberg.lua", label = "tests/test_dashboard_bloomberg.lua" },
		}) do
			local fh = io.open(pathSpec.path, "rb")
			check(fh ~= nil, "Round 5 ASCII: opened " .. pathSpec.label)
			if fh then
				local content = fh:read("*a")
				fh:close()
				check(content:find("[\128-\255]") == nil, "Round 5 ASCII: " .. pathSpec.label .. " is pure ASCII (0 non-ASCII bytes)")
			end
		end
	end

	if Theme and Theme.SetSkin and Theme.SetMode then
		Theme.SetSkin(origSkin, false)
		Theme.SetMode(origMode, false)
	end
	_G.CreateFrame = origCreateFrame
	restoreMarketHooks()
	viewR5:Hide()
	hostR5:Hide()
end

---------------------------------------------------------------------------------------------------
-- 17. Goblin TV Cycle 1 (9/10 Visual & Perf Overhaul):
--     5-Card Obsidian Rail on Translucent Amber Glass, Left-Clustered White/Green/Red Rail Text,
--     Dual-Graph Translucent Blue Spotlight (1 Month + Intraday 24h) + Lazy O(1) Dual Series,
--     Smooth Line Default Across All 4 Stage Slides (<=3px Contiguous Fill, 0 Bar Clutter),
--     Zero-Stutter Caches & Hard Gates (ASCII + Dual-File Bytecode Caps + 0 OnUpdate + 0 Allocs)
---------------------------------------------------------------------------------------------------
do
	resetState(BASE_NOW)
	local priceBank, priceMap = seedCommonMarket(BASE_NOW)
	installMarketHooks(priceMap)
	for _, id in ipairs({ 13512, 10504, 13454, 13463, 13465, 8925, 13452, 4304 }) do
		WL.Add({ kind = "item", itemID = id })
	end
	Store.Append({
		time = BASE_NOW - 3600, type = "CRAFT", char = CHAR_MAIN, econ = ECON,
		itemID = 10504, qty = 10, unit = 150000, total = 0, cogs = 1500000,
		extra = { spellID = 12622, name = "Green Lens" },
	})
	Store.Append({
		time = BASE_NOW - 5400, type = "AH_BUY", char = CHAR_MAIN, econ = ECON,
		itemID = 4304, qty = 100, unit = 800, total = -80000,
		extra = { name = "Thick Leather" },
	})
	Store.Append({
		time = BASE_NOW - 1800, type = "AH_SELL", char = CHAR_MAIN, econ = ECON,
		itemID = 10504, qty = 2, unit = 265000, total = 503500, cogs = 300000,
		extra = { name = "Green Lens", gross = 530000, fee = 26500 },
	})

	local origSkin = Theme and Theme.GetSkin and Theme.GetSkin() or "standard"
	local origMode = Theme and Theme.GetMode and Theme.GetMode() or "dark"
	if Theme and Theme.SetSkin and Theme.SetMode then
		Theme.SetSkin("standard", false)
		Theme.SetMode("dark", false)
	end

	local freshLabel = "Live"
	local hostC1 = CreateFrame("Frame", "MMTestBloombergCycle1Host", UIParent)
	hostC1:SetSize(1920, 1080)
	hostC1:Show()
	local savedDbStyle = _G.MerchantMasterDB and _G.MerchantMasterDB.dashboardChartStyle
	if _G.MerchantMasterDB then _G.MerchantMasterDB.dashboardChartStyle = nil end
	local viewC1 = BUI.Create(hostC1, {
		getEconKey = function() return ECON end,
		getPriceBank = function() return priceBank end,
		getFreshnessText = function() return freshLabel end,
		getPlayerName = function() return "Thrall" end,
	})
	viewC1:Layout(1920, 1080)
	viewC1:Show()
	viewC1:Refresh(true)
	local ctxC1 = viewC1._ctx
	local stC1 = viewC1:GetState()

	-- (1) Right Rail: 5-card translucent warm amber frame + obsidian black cards + hidden glowBg
	--     + tight left-clustered white/green/red text (+6px) + 960x540 truncation collision guard
	do
		local rp = ctxC1.rail
		check(rp.panel._glassTint == "amber", "Cycle 1 Rail: panel._glassTint == 'amber'")
		local rb = rp.panel._darkBackdrop._colorTexture
		check(rb and rb[1] > rb[2] and rb[2] > rb[3] and rb[4] >= 0.24 and rb[4] <= 0.38,
			string.format("Cycle 1 Rail Dark: translucent warm amber frame (%.2f, %.2f, %.2f, a=%.2f)",
				rb and rb[1] or 0, rb and rb[2] or 0, rb and rb[3] or 0, rb and rb[4] or 0))
		check(#rp.tiles == 5 and stC1.visibleRailTiles == 5,
			"Cycle 1 Rail: exactly 5 pre-allocated & visible rail cards")

		-- Inject explicit positive & negative movers into stocks[1..2] and a very long name into stocks[3]
		local s1, s2, s3 = stC1.snap.stocks[1], stC1.snap.stocks[2], stC1.snap.stocks[3]
		local origS1Cop, origS1Pct = s1.deltaCopper, s1.deltaPct
		local origS2Cop, origS2Pct = s2.deltaCopper, s2.deltaPct
		local origS3Name = s3.name
		s1.deltaCopper, s1.deltaPct = 150000, 12.5
		s2.deltaCopper, s2.deltaPct = -85000, -7.4
		s3.name = "Elixir of Extraordinary Supercalifragilistic Arcane Power"

		viewC1:Layout(960, 540)
		BUI._Render.renderRail(ctxC1)
		for idx = 1, 5 do
			local tile = rp.tiles[idx]
			check(tile:IsShown(), "Cycle 1 Rail 960x540: tile #" .. idx .. " shown")
			check(tile.glowBg == nil, "Cycle 1 Rail: tile #" .. idx .. " dead glowBg removed")
			local pc = tile.plateBg._colorTexture
			check(pc and pc[1] <= 0.05 and pc[2] <= 0.05 and pc[3] <= 0.06 and pc[4] >= 0.90,
				"Cycle 1 Rail Dark: tile #" .. idx .. " plateBg obsidian black (zero orange wash)")

			-- Left-clustered anchoring: chgFs at LEFT(nameFs, RIGHT, 6, 0), pctFs at LEFT(priceFs, RIGHT, 6, 0)
			local chgPt = tile.chgFs._points and tile.chgFs._points[1]
			local pctPt = tile.pctFs._points and tile.pctFs._points[1]
			check(chgPt and chgPt[1] == "LEFT" and chgPt[2] == tile.nameFs and chgPt[3] == "RIGHT" and chgPt[4] == 6,
				"Cycle 1 Rail: tile #" .. idx .. " chgFs left-clustered +6px right of nameFs")
			check(pctPt and pctPt[1] == "LEFT" and pctPt[2] == tile.priceFs and pctPt[3] == "RIGHT" and pctPt[4] == 6,
				"Cycle 1 Rail: tile #" .. idx .. " pctFs left-clustered +6px right of priceFs")

			-- Collision & right-edge overflow guard at minimum 960x540
			local tileW = tile:GetWidth()
			local row1Right = 9 + (tile.nameFs:GetWidth() or 0) + 6 + (tile.chgFs:GetWidth() or 0)
			local row2Right = 9 + (tile.priceFs:GetWidth() or 0) + 6 + (tile.pctFs:GetWidth() or 0)
			check(row1Right <= tileW - 8,
				string.format("Cycle 1 Rail 960x540 tile #%d: Row 1 fits inside card (%d <= %d)", idx, row1Right, tileW - 8))
			check(row2Right <= tileW - 8,
				string.format("Cycle 1 Rail 960x540 tile #%d: Row 2 fits inside card (%d <= %d)", idx, row2Right, tileW - 8))

			-- White name & white price in Dark mode
			local nr, ng, nb = tile.nameFs:GetTextColor()
			local pr, pg, pb = tile.priceFs:GetTextColor()
			check(nr > 0.90 and ng > 0.90 and nb > 0.90, "Cycle 1 Rail Dark: tile #" .. idx .. " nameFs crisp white")
			check(pr > 0.95 and pg > 0.95 and pb > 0.95, "Cycle 1 Rail Dark: tile #" .. idx .. " priceFs crisp white")
		end

		-- Green on positive mover (tile 1) and Red on negative mover (tile 2) for BOTH chgFs AND pctFs
		local c1r, c1g, c1b = rp.tiles[1].chgFs:GetTextColor()
		local p1r, p1g, p1b = rp.tiles[1].pctFs:GetTextColor()
		check(c1g > c1r + 0.2 and p1g > p1r + 0.2,
			"Cycle 1 Rail: positive mover paints BOTH chgFs and pctFs emerald green")
		local c2r, c2g, c2b = rp.tiles[2].chgFs:GetTextColor()
		local p2r, p2g, p2b = rp.tiles[2].pctFs:GetTextColor()
		check(c2r > c2g + 0.2 and p2r > p2g + 0.2,
			"Cycle 1 Rail: negative mover paints BOTH chgFs and pctFs crimson red")
		check(tostring(rp.tiles[3].nameFs:GetText() or ""):sub(-3) == "...",
			"Cycle 1 Rail 960x540: ultra-long name truncates cleanly with '...' to prevent delta collision")

		s1.deltaCopper, s1.deltaPct = origS1Cop, origS1Pct
		s2.deltaCopper, s2.deltaPct = origS2Cop, origS2Pct
		s3.name = origS3Name
		viewC1:Layout(1920, 1080)
	end

	-- (2) Dual-Graph Spotlight (1 Month 30d + Intraday 24h) + Translucent Blue Glass + Lazy O(1) Dual Series
	do
		local sp = ctxC1.spot
		check(sp.panel._glassTint == "blue", "Cycle 1 Spotlight: panel._glassTint == 'blue'")
		local sb = sp.panel._darkBackdrop._colorTexture
		check(sb and sb[3] > sb[2] and sb[2] > sb[1] and sb[4] >= 0.66 and sb[4] <= 0.78,
			string.format("Cycle 1 Spotlight Dark: translucent blue glass (%.2f, %.2f, %.2f, a=%.2f)",
				sb and sb[1] or 0, sb and sb[2] or 0, sb and sb[3] or 0, sb and sb[4] or 0))
		check(viewC1.activePanel == nil, "Cycle 1 Column 2: UI-089 dead Most Active panel removed")
		check(sp.topGraph and sp.botGraph, "Cycle 1 Spotlight: dual stacked topGraph & botGraph pre-allocated")
		check(sp.topGraph.titleFs:GetText() == "1 Month",
			"Cycle 1 Spotlight: topGraph title is '1 Month' (got '" .. tostring(sp.topGraph.titleFs:GetText()) .. "')")
		check(sp.botGraph.titleFs:GetText() == "Intraday (24h)",
			"Cycle 1 Spotlight: botGraph title is 'Intraday (24h)' (got '" .. tostring(sp.botGraph.titleFs:GetText()) .. "')")

		-- Both plotWells obsidian black
		local topWellC = sp.topGraph.plotWell.bg._colorTexture
		local botWellC = sp.botGraph.plotWell.bg._colorTexture
		check(topWellC and topWellC[1] <= 0.05 and topWellC[2] <= 0.05 and topWellC[3] <= 0.05 and topWellC[4] >= 0.90,
			"Cycle 1 Spotlight: topGraph plotWell obsidian black")
		check(botWellC and botWellC[1] <= 0.05 and botWellC[2] <= 0.05 and botWellC[3] <= 0.05 and botWellC[4] >= 0.90,
			"Cycle 1 Spotlight: botGraph plotWell obsidian black")

		-- Both graphs render smooth continuous line curves & Intraday dotted gold baseline
		local topShownLines, botShownLines, botBaseShown = 0, 0, 0
		for _, ln in ipairs(sp.topGraph.linePool) do if ln:IsShown() then topShownLines = topShownLines + 1 end end
		for _, ln in ipairs(sp.botGraph.linePool) do if ln:IsShown() then botShownLines = botShownLines + 1 end end
		for _, dt in ipairs(sp.botGraph.baseDots) do if dt:IsShown() then botBaseShown = botBaseShown + 1 end end
		check(topShownLines >= 10 and botShownLines >= 10,
			"Cycle 1 Spotlight: BOTH 1 Month (" .. topShownLines .. ") and Intraday 24h (" .. botShownLines .. ") render smooth curves")
		check(botBaseShown == 24,
			"Cycle 1 Spotlight: Intraday (24h) renders 24 dotted baseline markers (got " .. tostring(botBaseShown) .. ")")

		-- Lazy O(1) PopulateSpotlightDualSeries check:
		-- Selected stock populated after BuildSnapshot; unselected stocks stay _dualPopulated == nil!
		local freshSnap = BModel.BuildSnapshot(ECON, "7d", "all", nil, BASE_NOW, { priceBank = priceBank })
		local selSt = freshSnap.selectedStock
		check(selSt and selSt._dualPopulated == true and type(selSt.points30d) == "table" and #selSt.points30d >= 2
			and type(selSt.points24h) == "table" and #selSt.points24h >= 2,
			"Cycle 1 Lazy Dual Series: selectedStock populated with points30d & points24h by BuildSnapshot")
		local unselCount = 0
		for _, sItem in ipairs(freshSnap.allStocks or {}) do
			if sItem ~= selSt then
				unselCount = unselCount + 1
				check(sItem._dualPopulated == nil,
					"Cycle 1 Lazy Dual Series: unselected stock '" .. tostring(sItem.key) .. "' stays _dualPopulated == nil")
			end
		end
		check(unselCount >= 3, "Cycle 1 Lazy Dual Series: verified >= 3 unselected stocks stayed lazy (got " .. tostring(unselCount) .. ")")

		-- Clicking unselected rail tile populates dual series lazily with 0 BuildSnapshot calls
		local snapCalls = 0
		local origBuildSnap = BModel.BuildSnapshot
		BModel.BuildSnapshot = function(...)
			snapCalls = snapCalls + 1
			return origBuildSnap(...)
		end
		local targetTile = nil
		for idx = 2, 5 do
			local t = ctxC1.rail.tiles[idx]
			if t and t._stock and t._stock._dualPopulated == nil then
				targetTile = t
				break
			end
		end
		check(targetTile ~= nil, "Cycle 1 Lazy Dual Series: found unselected rail tile with _dualPopulated == nil")
		if targetTile then
			local targetSt = targetTile._stock
			targetTile:Click("LeftButton")
			check(snapCalls == 0 and targetSt._dualPopulated == true
				and type(targetSt.points30d) == "table" and type(targetSt.points24h) == "table",
				"Cycle 1 Lazy Dual Series: rail click populates dual series lazily with 0 BuildSnapshot calls (calls=" .. tostring(snapCalls) .. ")")
			-- Idempotent O(1) second call returns exact same series references
			local ref30, ref24 = targetSt.points30d, targetSt.points24h
			BModel.PopulateSpotlightDualSeries(targetSt, stC1.snap.econKey, stC1.snap.now)
			check(targetSt.points30d == ref30 and targetSt.points24h == ref24,
				"Cycle 1 Lazy Dual Series: repeat PopulateSpotlightDualSeries is O(1) idempotent cache hit")
		end
		BModel.BuildSnapshot = origBuildSnap
	end

	-- (3) Broadcast Stage: smooth "line" default across all 4 slides, <= 3px contiguous area columns at 1920x1080,
	--     0 volPool bar clutter in "line" mode, obsidian black plotWell
	do
		local stg = ctxC1.stage
		check(stC1.chartStyle == "line", "Cycle 1 Stage: fresh view defaults to chartStyle == 'line'")
		check(stg.styleBtn.label:GetText() == "Line" and stg.styleBtn._active == false,
			"Cycle 1 Stage: styleBtn defaults to 'Line' inactive state")
		local pwC = stg.plotWell.bg._colorTexture
		check(pwC and pwC[1] <= 0.05 and pwC[2] <= 0.05 and pwC[3] <= 0.05 and pwC[4] >= 0.90,
			"Cycle 1 Stage: plotWell obsidian black")

		viewC1:Layout(1920, 1080)
		-- Ensure wealth & profit slides have multi-point data so all 4 slides draw full high-res area curves
		local origSlides = stC1.snap.slides
		if origSlides[2] and #(origSlides[2].points or {}) < 3 then
			origSlides[2].points = {
				{ label = "D1", value = 500000 }, { label = "D2", value = 580000 },
				{ label = "D3", value = 540000 }, { label = "D4", value = 640000 },
			}
		end
		if origSlides[3] and #(origSlides[3].points or {}) < 3 then
			origSlides[3].points = {
				{ label = "D1", value = -40000 }, { label = "D2", value = 90000 },
				{ label = "D3", value = 160000 }, { label = "D4", value = 120000 },
			}
		end

		for sIdx = 1, #origSlides do
			stC1.slideIndex = sIdx
			BUI._Render.renderStage(ctxC1)
			local sKind = origSlides[sIdx].kind or origSlides[sIdx].id
			-- UI-076 #3: PRICE & VOL renders bottom volume bars in Line mode too; other 3 slides keep 0 volPool clutter
			local volShown = 0
			for _, vb in ipairs(stg.volPool) do if vb:IsShown() then volShown = volShown + 1 end end
			if sKind == "vol_price" then
				check(volShown >= 1,
					"Cycle 1 Stage Line (vol_price / UI-076): renders bottom volPool volume bars in line mode (got " .. tostring(volShown) .. ")")
			else
				check(volShown == 0,
					"Cycle 1 Stage Line (" .. tostring(sKind) .. "): 0 volPool bar clutter in line mode (got " .. tostring(volShown) .. ")")
			end
			if sKind == "craft_spread" then
				local wickShown = 0
				for _, wk in ipairs(stg.wickPool) do if wk:IsShown() then wickShown = wickShown + 1 end end
				check(wickShown == 0, "Cycle 1 Stage Line (craft_spread): 0 vertical wick clutter in line mode")
			end
			-- Contiguous <= 3px area columns at 1920x1080 with 0px overlap & 0px gap
			local spans = {}
			local maxColW = 0
			for _, ar in ipairs(stg.areaPool) do
				if ar:IsShown() then
					local _, _, _, sx = ar:GetPoint(1)
					local sw = ar:GetWidth()
					if sw > maxColW then maxColW = sw end
					spans[#spans + 1] = { sx = sx, sw = sw }
				end
			end
			table.sort(spans, function(a, b) return a.sx < b.sx end)
			check(#spans >= 40 and maxColW <= 3,
				string.format("Cycle 1 Stage Line (%s) 1920x1080: high-res <=3px columns (count=%d, maxW=%d)",
					tostring(sKind), #spans, maxColW))
			local contiguous = true
			for m = 1, #spans - 1 do
				if spans[m].sx + spans[m].sw ~= spans[m + 1].sx then
					contiguous = false
					break
				end
			end
			check(contiguous, "Cycle 1 Stage Line (" .. tostring(sKind) .. "): 0px overlap & 0px gap across area fill")
		end

		-- Candles mode still restores Profit bars cleanly, then restore Line
		viewC1:SetChartStyle("candles")
		stC1.slideIndex = 3
		BUI._Render.renderStage(ctxC1)
		local candlesProfitBars = 0
		for _, vb in ipairs(stg.volPool) do if vb:IsShown() then candlesProfitBars = candlesProfitBars + 1 end end
		check(candlesProfitBars >= 2,
			"Cycle 1 Stage Candles (profit): restores volPool profit bars when switched to candles (got " .. tostring(candlesProfitBars) .. ")")
		viewC1:SetChartStyle("line")
		stC1.slideIndex = 1
		BUI._Render.renderStage(ctxC1)
	end

	-- (4) Zero-Stutter Perf Checks: _mmSoftTexSet (0 repeat SetTexture), _mmGradSig cache, freshness fast-path
	do
		-- Line segment SetTexture cache (_mmSoftTexSet)
		local seg1 = ctxC1.stage.linePool[1]
		check(seg1 and seg1._mmSoftTexSet == true, "Cycle 1 Perf: stage linePool[1]._mmSoftTexSet == true after render")
		local texCalls = 0
		local origST = seg1.SetTexture
		seg1.SetTexture = function(self, ...)
			texCalls = texCalls + 1
			return origST(self, ...)
		end
		BUI._Render.renderStage(ctxC1)
		BUI._Render.renderStage(ctxC1)
		seg1.SetTexture = origST
		check(texCalls == 0, "Cycle 1 Perf: repeat renderStage makes 0 redundant line:SetTexture calls (got " .. tostring(texCalls) .. ")")

		-- Freshness-only tick in view:Refresh(false) -> 0 BuildSnapshot calls + metaPill updated in place
		local snapCalls = 0
		local origBuildSnap = BModel.BuildSnapshot
		BModel.BuildSnapshot = function(...)
			snapCalls = snapCalls + 1
			return origBuildSnap(...)
		end
		freshLabel = "Live"
		viewC1:Refresh(false)
		snapCalls = 0
		freshLabel = "3m ago"
		viewC1:Refresh(false)
		check(snapCalls == 0,
			"Cycle 1 Perf: freshness-only tick skips BuildSnapshot completely (calls=" .. tostring(snapCalls) .. ")")
		local mpTxt = tostring((viewC1.metaPill.label and viewC1.metaPill.label:GetText()) or "")
		check(mpTxt:find("3m ago", 1, true) ~= nil,
			"Cycle 1 Perf: freshness-only tick updates metaPill in place (got '" .. mpTxt .. "')")
		freshLabel = "7m ago"
		viewC1:Refresh(false)
		local mpTxt2 = tostring((viewC1.metaPill.label and viewC1.metaPill.label:GetText()) or "")
		check(snapCalls == 0 and mpTxt2:find("7m ago", 1, true) ~= nil,
			"Cycle 1 Perf: second freshness tick stays at 0 BuildSnapshot calls & updates metaPill ('" .. mpTxt2 .. "')")
		BModel.BuildSnapshot = origBuildSnap
	end

	-- (5) Hard Gates: 0 runtime frame/region allocs across all 7 themes/skins, 0 OnUpdate,
	--     Pure ASCII across all 3 files, Lua 5.1 bytecode caps on BOTH UI and Model
	do
		local function countSubtreeRegionsC1(root)
			local total = 0
			for i = 1, #createdFrames do
				local f = createdFrames[i]
				if f and isDescendantOf(f, root) and type(f._regions) == "table" then
					total = total + #f._regions
				end
			end
			return total
		end

		local framesBefore = #createdFrames
		local regionsBefore = countSubtreeRegionsC1(viewC1)
		local allThemes = {
			{ skin = "standard", mode = "dark" },
			{ skin = "standard", mode = "light" },
			{ skin = "goblin",   mode = "dark" },
			{ skin = "orc",      mode = "dark" },
			{ skin = "human",    mode = "dark" },
			{ skin = "night_elf", mode = "dark" },
			{ skin = "undead",   mode = "dark" },
		}
		if Theme and Theme.SetSkin and Theme.SetMode then
			for _, th in ipairs(allThemes) do
				Theme.SetSkin(th.skin, false)
				Theme.SetMode(th.mode, false)
				viewC1:ApplyTheme()
				viewC1:NextSlide(false)
			end
			Theme.SetSkin("standard", false)
			Theme.SetMode("dark", false)
			viewC1:ApplyTheme()
		end
		check(#createdFrames == framesBefore,
			"Cycle 1 Hard Gate: 0 runtime frame allocations across all 7 themes/skins (before="
			.. tostring(framesBefore) .. ", after=" .. tostring(#createdFrames) .. ")")
		check(countSubtreeRegionsC1(viewC1) == regionsBefore,
			"Cycle 1 Hard Gate: 0 runtime region allocations across all 7 themes/skins (before="
			.. tostring(regionsBefore) .. ", after=" .. tostring(countSubtreeRegionsC1(viewC1)) .. ")")

		local onUpdateC1 = 0
		for i = 1, #createdFrames do
			local f = createdFrames[i]
			if f and isDescendantOf(f, viewC1) and f.GetScript and f:GetScript("OnUpdate") ~= nil then
				onUpdateC1 = onUpdateC1 + 1
			end
		end
		check(onUpdateC1 == 0, "Cycle 1 Hard Gate: 0 OnUpdate scripts across viewC1 subtree (got " .. tostring(onUpdateC1) .. ")")

		-- Pure ASCII check on all 3 Cycle 1 files
		for _, fSpec in ipairs({
			{ path = addonDir .. "DashboardBloombergModel.lua", label = "DashboardBloombergModel.lua" },
			{ path = addonDir .. "UI_DashboardBloomberg.lua", label = "UI_DashboardBloomberg.lua" },
			{ path = testsDir .. "test_dashboard_bloomberg.lua", label = "tests/test_dashboard_bloomberg.lua" },
		}) do
			local fh = io.open(fSpec.path, "rb")
			check(fh ~= nil, "Cycle 1 ASCII: opened " .. fSpec.label)
			if fh then
				local txt = fh:read("*a")
				fh:close()
				check(txt:find("[\128-\255]") == nil, "Cycle 1 ASCII: " .. fSpec.label .. " is pure ASCII (0 non-ASCII bytes)")
			end
		end

		-- Lua 5.1 Bytecode Caps on BOTH UI_DashboardBloomberg.lua AND DashboardBloombergModel.lua
		local function measureBytecodeCaps(filePath)
			local fn, err = loadfile(filePath)
			if not fn then return nil, nil, err end
			local dump = string.dump(fn)
			local intSize, sizeT, instSize, numSize = dump:byte(8), dump:byte(9), dump:byte(10), dump:byte(11)
			local pos = 13
			local function rU8() local b = dump:byte(pos); pos = pos + 1; return b end
			local function rInt(sz)
				local v = 0
				for k = 0, sz - 1 do v = v + dump:byte(pos + k) * (256 ^ k) end
				pos = pos + sz
				return v
			end
			local function skipS() local n = rInt(sizeT); pos = pos + n end
			local maxLoc, maxUp = 0, 0
			local function walkProto()
				skipS(); rInt(intSize); rInt(intSize)
				local nups, nparams = rU8(), rU8()
				rU8(); rU8()
				if nups > maxUp then maxUp = nups end
				local codeN = rInt(intSize)
				pos = pos + codeN * instSize
				local constN = rInt(intSize)
				for _ = 1, constN do
					local t = rU8()
					if t == 1 then pos = pos + 1 elseif t == 3 then pos = pos + numSize elseif t == 4 then skipS() end
				end
				local subN = rInt(intSize)
				for _ = 1, subN do walkProto() end
				local lineN = rInt(intSize)
				pos = pos + lineN * intSize
				local locN = rInt(intSize)
				local ev = {}
				for _ = 1, locN do
					skipS()
					local spc, epc = rInt(intSize), rInt(intSize)
					ev[#ev + 1] = { pc = spc, d = 1 }
					ev[#ev + 1] = { pc = epc + 1, d = -1 }
				end
				table.sort(ev, function(a, b)
					if a.pc ~= b.pc then return a.pc < b.pc end
					return a.d < b.d
				end)
				local cur = nparams
				if cur > maxLoc then maxLoc = cur end
				for k = 1, #ev do
					cur = cur + ev[k].d
					if cur > maxLoc then maxLoc = cur end
				end
				local upN = rInt(intSize)
				for _ = 1, upN do skipS() end
			end
			walkProto()
			return maxLoc, maxUp, nil
		end

		for _, bcSpec in ipairs({
			{ path = addonDir .. "UI_DashboardBloomberg.lua", label = "UI_DashboardBloomberg.lua" },
			{ path = addonDir .. "DashboardBloombergModel.lua", label = "DashboardBloombergModel.lua" },
		}) do
			local mLoc, mUp, bErr = measureBytecodeCaps(bcSpec.path)
			check(mLoc ~= nil and bErr == nil, "Cycle 1 Bytecode: " .. bcSpec.label .. " compiles cleanly: " .. tostring(bErr))
			if mLoc then
				check(mLoc <= 180, "Cycle 1 Bytecode: " .. bcSpec.label .. " locals <= 180/200 (got " .. tostring(mLoc) .. "/200)")
				check(mUp <= 52, "Cycle 1 Bytecode: " .. bcSpec.label .. " upvalues <= 52/60 (got " .. tostring(mUp) .. "/60)")
				print(string.format("BYTECODE_CAPS %s locals=%d/200 upvalues=%d/60", bcSpec.label, mLoc, mUp))
			end
		end
	end

	if _G.MerchantMasterDB then _G.MerchantMasterDB.dashboardChartStyle = savedDbStyle end
	if Theme and Theme.SetSkin and Theme.SetMode then
		Theme.SetSkin(origSkin, false)
		Theme.SetMode(origMode, false)
	end
	restoreMarketHooks()
	viewC1:Hide()
	hostC1:Hide()
end

---------------------------------------------------------------------------------------------------
-- 22. Cycle 2 Polish Regression Suite (Workstream 3):
--     (1) Rail & Spotlight Coin-Icons ON/OFF widths, GetUnboundedStringWidth preference, white price ink,
--         short-name delta room & clean '...' truncation across 960x540..2252x1298,
--     (2) Compact Spotlight padR (60..64px standard, zero Y-tick clipping),
--     (3) Spotlight X-axis deduplication (xDup == 0 for n=3,4,5,30 at 1080p/1298p),
--     (4) PopulateSpotlightDualSeries sparse fallback + n==0 "No 24h feed yet" / st==nil hidden titles,
--     (5) Timing card timH<=152 flowed rhythm + MAX_STAGE_AREA_STRIPS=384 (<=3px at 2252x1298),
--     (6) 7 themes x 6 viewports zero allocs, 0 OnUpdate, ASCII & bytecode caps
---------------------------------------------------------------------------------------------------
do
	resetState(BASE_NOW)
	local priceBank, priceMap = seedCommonMarket(BASE_NOW)
	installMarketHooks(priceMap)
	for _, id in ipairs({ 13512, 10504, 13454, 13463, 13465, 8925, 13452, 4304 }) do
		WL.Add({ kind = "item", itemID = id })
	end
	Store.Append({
		time = BASE_NOW - 3600, type = "CRAFT", char = CHAR_MAIN, econ = ECON,
		itemID = 10504, qty = 10, unit = 150000, total = 0, cogs = 1500000,
		extra = { spellID = 12622, name = "Green Lens" },
	})
	Store.Append({
		time = BASE_NOW - 1800, type = "AH_SELL", char = CHAR_MAIN, econ = ECON,
		itemID = 10504, qty = 2, unit = 265000, total = 503500, cogs = 300000,
		extra = { name = "Green Lens", gross = 530000, fee = 26500 },
	})

	local origSkin = Theme and Theme.GetSkin and Theme.GetSkin() or "standard"
	local origMode = Theme and Theme.GetMode and Theme.GetMode() or "dark"
	if Theme and Theme.SetSkin and Theme.SetMode then
		Theme.SetSkin("standard", false)
		Theme.SetMode("dark", false)
	end
	if Theme and Theme.ResetAllCurrencyConfig then
		Theme.ResetAllCurrencyConfig()
	end

	local hostC2 = CreateFrame("Frame", "MMTestBloombergCycle2Host", UIParent)
	hostC2:SetSize(1920, 1080)
	hostC2:Show()
	local viewC2 = BUI.Create(hostC2, {
		getEconKey = function() return ECON end,
		getPriceBank = function() return priceBank end,
		getFreshnessText = function() return "Live" end,
		getPlayerName = function() return "Thrall" end,
	})
	viewC2:Layout(1920, 1080)
	viewC2:Show()
	viewC2:Refresh(true)
	local ctxC2 = viewC2._ctx
	local stC2 = viewC2:GetState()
	local H = BUI._H

	local c2Viewports = {
		{ w = 960,  h = 540,  label = "960x540" },
		{ w = 1080, h = 642,  label = "1080x642" },
		{ w = 1280, h = 720,  label = "1280x720" },
		{ w = 1440, h = 820,  label = "1440x820" },
		{ w = 1920, h = 1080, label = "1920x1080" },
		{ w = 2252, h = 1298, label = "2252x1298" },
	}

	-- Helper: realistic WoW bold glyph width calculator (8.2px/char + 12px coin icon)
	local function wowBoldWidth(text, charPx)
		local pixels = 0
		local clean = tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
		clean = clean:gsub("|T(.-)|t", function(tex)
			local h, w = tex:match(":(%d+):(%d+)")
			pixels = pixels + (tonumber(w) or tonumber(h) or 12)
			return ""
		end)
		return #clean * (charPx or 8.2) + pixels
	end

	-- (1) Rail & Spotlight Coin-Icons ON/OFF, GetUnboundedStringWidth preference, white price ink & truncation
	do
		local rp = ctxC2.rail
		local sp = ctxC2.spot
		local function applyAdversarialStocks(stocks)
			stocks[1].name, stocks[1].shortName = "Ore", "Ore"
			stocks[1].primaryPrice, stocks[1].ahPrice = 1234567, 1234567
			stocks[1].deltaCopper, stocks[1].deltaPct = 750000, 14.5

			stocks[2].name, stocks[2].shortName = "Mountain Silversage", "Mountain Silversage"
			stocks[2].primaryPrice, stocks[2].ahPrice = 1234567, 1234567
			stocks[2].deltaCopper, stocks[2].deltaPct = -1234567, -18.2

			stocks[3].name, stocks[3].shortName = "Green Lens", "Green Lens"
			stocks[3].primaryPrice, stocks[3].ahPrice = 265000, 265000
			stocks[3].deltaCopper, stocks[3].deltaPct = 750000, 9.8

			stocks[4].name, stocks[4].shortName = "Elixir of Extraordinary Arcane Power", "Elixir of Extraordinary Arcane Power"
			stocks[4].primaryPrice, stocks[4].ahPrice = 9876543, 9876543
			stocks[4].deltaCopper, stocks[4].deltaPct = 1234567, 25.0

			stocks[5].name, stocks[5].shortName = "Thick Leather", "Thick Leather"
			stocks[5].primaryPrice, stocks[5].ahPrice = 85000, 85000
			stocks[5].deltaCopper, stocks[5].deltaPct = -42500, -5.0
		end

		-- Attach realistic WoW 12pt bold GetUnboundedStringWidth + clamped GetStringWidth on rail & spot FS
		local fsBackup = {}
		local function installWowMetrics(fs, charPx)
			fsBackup[#fsBackup + 1] = { fs = fs, gsw = fs.GetStringWidth, gusw = fs.GetUnboundedStringWidth }
			fs.GetUnboundedStringWidth = function(self)
				return wowBoldWidth(self:GetText(), charPx)
			end
			fs.GetStringWidth = function(self)
				local ub = wowBoldWidth(self:GetText(), charPx)
				local fw = self:GetWidth()
				if fw and fw > 0 and ub > fw then return fw end
				return ub
			end
		end
		for i = 1, 5 do
			installWowMetrics(rp.tiles[i].nameFs, 8.2)
			installWowMetrics(rp.tiles[i].chgFs, 7.6)
			installWowMetrics(rp.tiles[i].priceFs, 8.2)
			installWowMetrics(rp.tiles[i].pctFs, 7.6)
		end
		installWowMetrics(sp.priceFs, 8.6)
		installWowMetrics(sp.deltaSubFs, 7.6)
		installWowMetrics(sp.deltaFs, 7.6)

		-- Verify H.measureFsWidth strictly prefers GetUnboundedStringWidth over clamped GetStringWidth
		local probeFs = rp.tiles[1].nameFs
		probeFs:SetText("Mountain Silversage")
		probeFs:SetWidth(60)
		check(H.measureFsWidth(probeFs, 0) > 140 and probeFs:GetStringWidth() == 60,
			"Cycle 2 measureFsWidth prefers GetUnboundedStringWidth over clamped GetStringWidth")
		probeFs:SetWidth(0)

		for _, coinMode in ipairs({ true, false }) do
			if Theme and Theme.SetCurrencySectionConfig and Theme.ResetAllCurrencyConfig then
				if coinMode then
					Theme.SetCurrencySectionConfig("overview_goblintv", {
						colorMode = "market",
						unitStyle = "icons",
						formatMode = "compact",
					})
				else
					Theme.ResetAllCurrencyConfig()
				end
			end
			local stocks = stC2.snap.stocks
			applyAdversarialStocks(stocks)
			local modeTag = coinMode and "CoinIcons=ON" or "CoinIcons=OFF"
			for _, vp in ipairs(c2Viewports) do
				viewC2:Layout(vp.w, vp.h)
				stC2.selectedKey = stocks[1].key
				BUI._Render.renderSpotlight(ctxC2)
				BUI._Render.renderRail(ctxC2)

				-- Check Rail tiles #1..5
				for idx = 1, 5 do
					local tile = rp.tiles[idx]
					local tileW = tile:GetWidth()
					local r1End = 9 + tile.nameFs:GetWidth() + 6 + tile.chgFs:GetWidth()
					local r2End = 9 + tile.priceFs:GetWidth() + 6 + tile.pctFs:GetWidth()
					check(r1End <= tileW - 8,
						string.format("Cycle 2 Rail (%s %s tile #%d): Row 1 fits (%d <= %d)", modeTag, vp.label, idx, r1End, tileW - 8))
					check(r2End <= tileW - 8,
						string.format("Cycle 2 Rail (%s %s tile #%d): Row 2 fits (%d <= %d)", modeTag, vp.label, idx, r2End, tileW - 8))

					-- Measured unbounded width fits assigned FS width (0 mid-word / mid-icon clipping)
					local nw = H.measureFsWidth(tile.nameFs, 0)
					local cw = H.measureFsWidth(tile.chgFs, 0)
					local pw = H.measureFsWidth(tile.priceFs, 0)
					local pctw = H.measureFsWidth(tile.pctFs, 0)
					check(nw <= tile.nameFs:GetWidth() + 0.5,
						string.format("Cycle 2 Rail (%s %s tile #%d): nameFs no clip (%.1f <= %d, txt='%s')",
							modeTag, vp.label, idx, nw, tile.nameFs:GetWidth(), tostring(tile.nameFs:GetText())))
					check(cw <= tile.chgFs:GetWidth() + 0.5,
						string.format("Cycle 2 Rail (%s %s tile #%d): chgFs no clip (%.1f <= %d)",
							modeTag, vp.label, idx, cw, tile.chgFs:GetWidth()))
					check(pw <= tile.priceFs:GetWidth() + 0.5,
						string.format("Cycle 2 Rail (%s %s tile #%d): priceFs no clip (%.1f <= %d)",
							modeTag, vp.label, idx, pw, tile.priceFs:GetWidth()))
					check(pctw <= tile.pctFs:GetWidth() + 0.5,
						string.format("Cycle 2 Rail (%s %s tile #%d): pctFs no clip (%.1f <= %d)",
							modeTag, vp.label, idx, pctw, tile.pctFs:GetWidth()))

					-- White price ink invariant: current price NEVER tinted green or red even with CoinIcons=ON
					local pTxt = tostring(tile.priceFs:GetText() or "")
					local palDark = Theme.GetActivePalette()
					local posHex = tostring(palDark.hexPositive or "30d158"):lower()
					local negHex = tostring(palDark.hexDanger or "ff4245"):lower()
					local pLow = pTxt:lower()
					check(not pLow:find("|cff" .. posHex, 1, true) and not pLow:find("|cff" .. negHex, 1, true)
						and not pLow:find("|cff30d158", 1, true) and not pLow:find("|cffff4245", 1, true),
						string.format("Cycle 2 Rail (%s %s tile #%d): priceFs never tinted green/red (txt='%s')",
							modeTag, vp.label, idx, pTxt))
					local pr, pg, pb = tile.priceFs:GetTextColor()
					check(pr > 0.95 and pg > 0.95 and pb > 0.95,
						string.format("Cycle 2 Rail (%s %s tile #%d): priceFs SetTextColor crisp white", modeTag, vp.label, idx))

					if coinMode and idx == 1 then
						-- Short name "Ore" stays unclipped AND gives +75g 00s coin-icon delta full room
						check(tile.nameFs:GetText() == "Ore",
							"Cycle 2 Rail (CoinIcons=ON " .. vp.label .. "): short name 'Ore' never truncated (got '" .. tostring(tile.nameFs:GetText()) .. "')")
						check(tostring(tile.chgFs:GetText() or ""):find("|T", 1, true) ~= nil,
							"Cycle 2 Rail (CoinIcons=ON " .. vp.label .. "): 'Ore' keeps full coin-icon delta")
					end
					if idx == 2 and vp.w <= 1080 then
						-- Long name "Mountain Silversage" truncates cleanly with '...'
						local nTxt = tostring(tile.nameFs:GetText() or "")
						check(nTxt == "Mountain Silversage" or nTxt:sub(-3) == "...",
							"Cycle 2 Rail (" .. modeTag .. " " .. vp.label .. "): Mountain Silversage clean '...' truncation (got '" .. nTxt .. "')")
					end
				end

				-- Check Spotlight price band (white price ink + 0 overlap + 0 clip) on both positive & negative movers
				for _, spotIdx in ipairs({ 1, 2 }) do
					stC2.selectedKey = stocks[spotIdx].key
					BUI._Render.renderSpotlight(ctxC2)
					local spPanelW = sp.panel:GetWidth()
					local spEnd = 10 + sp.priceFs:GetWidth() + 8 + sp.deltaSubFs:GetWidth() + 6 + sp.deltaFs:GetWidth()
					check(spEnd <= spPanelW - 9,
						string.format("Cycle 2 Spotlight (%s %s st#%d): price band fits (%d <= %d)", modeTag, vp.label, spotIdx, spEnd, spPanelW - 9))
					local spPriceTxt = tostring(sp.priceFs:GetText() or ""):lower()
					local palDark = Theme.GetActivePalette()
					local posHex = tostring(palDark.hexPositive or "30d158"):lower()
					local negHex = tostring(palDark.hexDanger or "ff4245"):lower()
					check(not spPriceTxt:find("|cff" .. posHex, 1, true) and not spPriceTxt:find("|cff" .. negHex, 1, true)
						and not spPriceTxt:find("|cff30d158", 1, true) and not spPriceTxt:find("|cffff4245", 1, true),
						string.format("Cycle 2 Spotlight (%s %s st#%d): sp.priceFs never tinted green/red (txt='%s')", modeTag, vp.label, spotIdx, spPriceTxt))
					if coinMode then
						local subTxt = tostring(sp.deltaSubFs:GetText() or ""):lower()
						local wantHex = (spotIdx == 1) and posHex or negHex
						local fallbackHex = (spotIdx == 1) and "30d158" or "ff4245"
						check(subTxt:find("|cff" .. wantHex, 1, true) ~= nil or subTxt:find("|cff" .. fallbackHex, 1, true) ~= nil,
							string.format("Cycle 2 Spotlight (CoinIcons=ON %s st#%d): deltaSubFs retains market ink", vp.label, spotIdx))
					end
				end
			end
		end

		if Theme and Theme.ResetAllCurrencyConfig then Theme.ResetAllCurrencyConfig() end
		for _, bk in ipairs(fsBackup) do
			bk.fs.GetStringWidth = bk.gsw
			bk.fs.GetUnboundedStringWidth = bk.gusw
		end
		viewC2:Refresh(true)
		viewC2:Layout(1920, 1080)
	end

	-- (2) Spotlight padR tight gutter (60..64px standard, reclaiming ~30px at 960x540..1080x642, 0 Y-tick clipping)
	do
		local sp = ctxC2.spot
		for _, vp in ipairs(c2Viewports) do
			viewC2:Layout(vp.w, vp.h)
			BUI._Render.renderSpotlight(ctxC2)
			for _, slotSpec in ipairs({
				{ name = "topGraph", slot = sp.topGraph },
				{ name = "botGraph", slot = sp.botGraph },
			}) do
				local sl = slotSpec.slot
				local _, _, _, xEndOff = sl.xLabels[2]:GetPoint(1)
				local padR = -(xEndOff or 0) - 2
				check(padR >= 58 and padR <= 64,
					string.format("Cycle 2 padR (%s %s): compact gutter 58..64px (got %d)", vp.label, slotSpec.name, padR))
				local wellW = sl.plotWell.bg:GetWidth()
				if vp.w == 960 then
					check(wellW >= 170,
						string.format("Cycle 2 padR (960x540 %s): plotWell reclaims >=170px width (got %d)", slotSpec.name, wellW))
				end
				for _, yFs in ipairs({ sl.hiFs, sl.midFs, sl.loFs }) do
					if yFs and yFs:IsShown() then
						local tw = H.measureFsWidth(yFs, 0)
						check(tw <= yFs:GetWidth() + 0.5,
							string.format("Cycle 2 padR (%s %s): Y tick '%s' fits without clipping (%.1f <= %d)",
								vp.label, slotSpec.name, tostring(yFs:GetText()), tw, yFs:GetWidth()))
					end
				end
			end
		end
	end

	-- (3) Spotlight X-Axis Label Deduplication (n=3, 4, 5, 30 across 960x540..2252x1298, xDup == 0)
	do
		local sp = ctxC2.spot
		local pal = H.getPalette()
		local ct = H.getChartTheme(pal)
		for _, nPts in ipairs({ 3, 4, 5, 30 }) do
			local pts = {}
			for k = 1, nPts do
				pts[k] = { label = string.format("11-%02d", k), value = 100000 + k * 2500 }
			end
			for _, vp in ipairs(c2Viewports) do
				viewC2:Layout(vp.w, vp.h)
				BUI._Render.renderSpotlightGraphSlot(sp.topGraph, pts, 105000, 110000, "1 Month", "line", pal, ct, true, false)
				local slot = sp.topGraph
				local cw = slot.frame:GetWidth()
				local _, _, _, xEndOff = slot.xLabels[2]:GetPoint(1)
				local padR = -(xEndOff or 0) - 2
				local plotW = cw - 4 - padR
				local xs = {}
				local seenX = {}
				local xDup = 0
				-- Collect interior labels xLabels[3..5]
				for m = 3, #slot.xLabels do
					local xl = slot.xLabels[m]
					if xl and xl:IsShown() then
						local _, _, _, cx = xl:GetPoint(1)
						if seenX[cx] then xDup = xDup + 1 end
						seenX[cx] = true
						xs[#xs + 1] = { cx = cx, txt = xl:GetText() }
					end
				end
				check(xDup == 0,
					string.format("Cycle 2 X-Axis (%s n=%d): 0 duplicate X coordinates (xDup=%d)", vp.label, nPts, xDup))
				local prevX = 4
				for k = 1, #xs do
					check(xs[k].cx - prevX >= 50,
						string.format("Cycle 2 X-Axis (%s n=%d): label #%d ('%s') clearance >= 50px (gap=%d)",
							vp.label, nPts, k, tostring(xs[k].txt), xs[k].cx - prevX))
					check((4 + plotW) - xs[k].cx >= 46,
						string.format("Cycle 2 X-Axis (%s n=%d): label #%d right clearance >= 46px (gap=%d)",
							vp.label, nPts, k, (4 + plotW) - xs[k].cx))
					prevX = xs[k].cx
				end
				if nPts == 4 and vp.w >= 1920 then
					check(#xs == 2 and xs[1].txt == "11-02" and xs[2].txt == "11-03",
						string.format("Cycle 2 X-Axis (%s n=4): exactly 2 unique interior labels '11-02' & '11-03' (got %d)",
							vp.label, #xs))
				end
			end
		end
	end

	-- (4) PopulateSpotlightDualSeries sparse fallback + n==0 "No 24h feed yet" + st==nil hidden titles
	do
		local sp = ctxC2.spot
		-- Case A: valid itemID with NO DB rows, 30 pre-populated stock.points, _rangeKey="7d"
		local syntheticPts = {}
		for k = 1, 30 do
			syntheticPts[k] = { label = string.format("10-%02d", k), value = 50000 + k * 1000 }
		end
		local sparseSt = {
			key = "item:999991", kind = "item", itemID = 999991, name = "Synthetic Ore",
			primaryPrice = 80000, ahPrice = 80000, deltaCopper = 5000, deltaPct = 6.7,
			vol = 12, points = syntheticPts, baseline = 65000, hi = 80000, lo = 51000,
			trendSource = "synthetic", _rangeKey = "7d",
		}
		BModel.PopulateSpotlightDualSeries(sparseSt, ECON, BASE_NOW)
		check(sparseSt._dualPopulated == true and sparseSt.points30d == syntheticPts and #sparseSt.points30d == 30,
			"Cycle 2 Sparse Dual Series (7d): retains 30 pre-populated stock.points in points30d when DB empty")
		check(type(sparseSt.points24h) == "table" and #sparseSt.points24h == 0,
			"Cycle 2 Sparse Dual Series (7d): points24h stays empty (0) when no 24h DB feed exists")

		-- Render sparseSt into Spotlight -> topGraph draws smooth curve, botGraph shows "No 24h feed yet" & 0 fake lines
		local savedSnap = stC2.snap
		local savedSelKey = stC2.selectedKey
		stC2.snap = {
			econKey = ECON, now = BASE_NOW, stocks = { sparseSt }, allStocks = { sparseSt },
			stocksByKey = { [sparseSt.key] = sparseSt }, headlines = {},
			slides = savedSnap.slides, kpis = savedSnap.kpis, timing = savedSnap.timing,
		}
		stC2.selectedKey = sparseSt.key
		viewC2:Layout(1440, 820)
		BUI._Render.renderSpotlight(ctxC2)
		local topLines, botLines = 0, 0
		for _, ln in ipairs(sp.topGraph.linePool) do if ln:IsShown() then topLines = topLines + 1 end end
		for _, ln in ipairs(sp.botGraph.linePool) do if ln:IsShown() then botLines = botLines + 1 end end
		check(topLines >= 10 and not sp.topGraph.emptyFs:IsShown(),
			"Cycle 2 Sparse Render: topGraph renders full 1 Month curve (" .. topLines .. " segs)")
		check(botLines == 0 and not sp.botGraph.hiFs:IsShown()
			and sp.botGraph.emptyFs:IsShown() and sp.botGraph.emptyFs:GetText() == "No 24h feed yet",
			"Cycle 2 Sparse Render (n=0, pVal>0): botGraph shows 'No 24h feed yet', hides hiFs, draws 0 fake flat lines")
		check(sp.topGraph.titleFs:IsShown() and sp.botGraph.titleFs:IsShown(),
			"Cycle 2 Sparse Render: both slot titles shown when stock is active")

		-- Case B: symmetric _rangeKey == "24h" sparse stock retains stock.points in points24h & topGraph shows "No 30d history yet"
		local intradayPts = {}
		for h = 1, 12 do
			intradayPts[h] = { label = string.format("%02d:00", h), value = 40000 + h * 500 }
		end
		local sparse24St = {
			key = "item:999992", kind = "item", itemID = 999992, name = "Intraday Only Herb",
			primaryPrice = 46000, ahPrice = 46000, deltaCopper = 1000, deltaPct = 2.2,
			vol = 5, points = intradayPts, baseline = 43000, hi = 46000, lo = 40500,
			trendSource = "synthetic24", _rangeKey = "24h",
		}
		BModel.PopulateSpotlightDualSeries(sparse24St, ECON, BASE_NOW)
		check(sparse24St.points24h == intradayPts and #sparse24St.points24h == 12 and #sparse24St.points30d == 0,
			"Cycle 2 Sparse Dual Series (24h): retains stock.points in points24h & keeps points30d empty")
		stC2.snap.stocks = { sparse24St }
		stC2.snap.allStocks = { sparse24St }
		stC2.snap.stocksByKey = { [sparse24St.key] = sparse24St }
		stC2.selectedKey = sparse24St.key
		BUI._Render.renderSpotlight(ctxC2)
		local topLines2, botLines2 = 0, 0
		for _, ln in ipairs(sp.topGraph.linePool) do if ln:IsShown() then topLines2 = topLines2 + 1 end end
		for _, ln in ipairs(sp.botGraph.linePool) do if ln:IsShown() then botLines2 = botLines2 + 1 end end
		check(topLines2 == 0 and sp.topGraph.emptyFs:IsShown() and sp.topGraph.emptyFs:GetText() == "No 30d history yet",
			"Cycle 2 Sparse Render (24h-only): topGraph shows 'No 30d history yet' with 0 fake lines")
		check(botLines2 >= 10 and not sp.botGraph.emptyFs:IsShown(),
			"Cycle 2 Sparse Render (24h-only): botGraph renders full intraday curve (" .. botLines2 .. " segs)")

		-- Case C: st == nil hides BOTH topGraph.titleFs AND botGraph.titleFs (no orphaned floating "Intraday (24h)")
		stC2.snap.stocks = {}
		stC2.snap.allStocks = {}
		stC2.snap.stocksByKey = {}
		stC2.snap.selectedStock = nil
		stC2.selectedKey = nil
		BUI._Render.renderSpotlight(ctxC2)
		check(stC2.selectedStock == nil and not sp.topGraph.titleFs:IsShown() and not sp.botGraph.titleFs:IsShown(),
			"Cycle 2 Empty Spotlight (st==nil): hides BOTH topGraph.titleFs & botGraph.titleFs")
		check(sp.topGraph.emptyFs:IsShown() and sp.topGraph.emptyFs:GetText() == "Select a stock on the right rail",
			"Cycle 2 Empty Spotlight (st==nil): shows clean 'Select a stock on the right rail' prompt")

		-- Restore real snapshot and confirm both titles return
		stC2.snap = savedSnap
		stC2.selectedKey = savedSelKey
		BUI._Render.renderSpotlight(ctxC2)
		check(sp.topGraph.titleFs:IsShown() and sp.topGraph.titleFs:GetText() == "1 Month"
			and sp.botGraph.titleFs:IsShown() and sp.botGraph.titleFs:GetText() == "Intraday (24h)",
			"Cycle 2 Spotlight Restore: both '1 Month' & 'Intraday (24h)' titles reappear when stock selected")
	end

	-- (5) Coming Up Timing Card proportions (timH<=152, flowed -38/-62/-86) & Stage 384 strips (<=3px at 2252x1298)
	do
		local tp = ctxC2.timing
		local stg = ctxC2.stage
		for _, vp in ipairs(c2Viewports) do
			viewC2:Layout(vp.w, vp.h)
			local g = viewC2._geometry
			check(g.timH >= 86 and g.timH <= 152,
				string.format("Cycle 2 Timing (%s): 86 <= timH <= 152 (got %d)", vp.label, g.timH))
			if vp.w >= 1920 then
				check(g.timH == 152,
					string.format("Cycle 2 Timing (%s): capped cleanly at 152px (got %d)", vp.label, g.timH))
				local _, _, _, _, yCall = tp.calloutFs:GetPoint(1)
				local ptL2 = tp.line2._points and tp.line2._points[1]
				check(yCall == -62 and ptL2 and ptL2[1] == "TOPLEFT" and ptL2[5] == -86,
					string.format("Cycle 2 Timing (%s): line2 flows 24px below calloutFs (-62 -> -86, 0 giant dead gap)", vp.label))
			end
		end

		-- Stage continuous area fill <= 3px across ALL 4 slides at 2252x1298
		viewC2:Layout(2252, 1298)
		check(#stg.areaPool == 384, "Cycle 2 Stage: areaPool pre-allocates 384 strips")
		local slides = stC2.snap.slides
		if slides[2] and #(slides[2].points or {}) < 3 then
			slides[2].points = {
				{ label = "D1", value = 500000 }, { label = "D2", value = 580000 },
				{ label = "D3", value = 540000 }, { label = "D4", value = 640000 },
			}
		end
		if slides[3] and #(slides[3].points or {}) < 3 then
			slides[3].points = {
				{ label = "D1", value = -40000 }, { label = "D2", value = 90000 },
				{ label = "D3", value = 160000 }, { label = "D4", value = 120000 },
			}
		end
		viewC2:SetChartStyle("line")
		for sIdx = 1, #slides do
			stC2.slideIndex = sIdx
			BUI._Render.renderStage(ctxC2)
			local spans, maxW = {}, 0
			for _, ar in ipairs(stg.areaPool) do
				if ar:IsShown() then
					local _, _, _, sx = ar:GetPoint(1)
					local sw = ar:GetWidth()
					if sw > maxW then maxW = sw end
					spans[#spans + 1] = { sx = sx, sw = sw }
				end
			end
			table.sort(spans, function(a, b) return a.sx < b.sx end)
			local gapOrOv = 0
			for m = 1, #spans - 1 do
				if spans[m].sx + spans[m].sw ~= spans[m + 1].sx then gapOrOv = gapOrOv + 1 end
			end
			check(#spans >= 200 and maxW <= 3 and gapOrOv == 0,
				string.format("Cycle 2 Stage 2252x1298 (%s): contiguous <=3px strips (count=%d, maxW=%d, gapOrOv=%d)",
					tostring(slides[sIdx].kind or slides[sIdx].id), #spans, maxW, gapOrOv))
		end
	end

	-- (6) 7 themes x 6 viewports Hard Gate: 0 runtime frame/region allocs & 0 OnUpdate
	do
		local function countSubtreeRegionsC2(root)
			local total = 0
			for i = 1, #createdFrames do
				local f = createdFrames[i]
				if f and isDescendantOf(f, root) and type(f._regions) == "table" then
					total = total + #f._regions
				end
			end
			return total
		end
		local framesBefore = #createdFrames
		local regionsBefore = countSubtreeRegionsC2(viewC2)
		local allThemes = {
			{ skin = "standard", mode = "dark" },
			{ skin = "standard", mode = "light" },
			{ skin = "goblin",   mode = "dark" },
			{ skin = "orc",      mode = "dark" },
			{ skin = "human",    mode = "dark" },
			{ skin = "night_elf", mode = "dark" },
			{ skin = "undead",   mode = "dark" },
		}
		if Theme and Theme.SetSkin and Theme.SetMode then
			for _, th in ipairs(allThemes) do
				Theme.SetSkin(th.skin, false)
				Theme.SetMode(th.mode, false)
				viewC2:ApplyTheme()
				for _, vp in ipairs(c2Viewports) do
					viewC2:Layout(vp.w, vp.h)
				end
			end
			Theme.SetSkin(origSkin, false)
			Theme.SetMode(origMode, false)
			viewC2:ApplyTheme()
		end
		check(#createdFrames == framesBefore,
			"Cycle 2 Hard Gate (7 themes x 6 viewports): 0 runtime frame allocs")
		check(countSubtreeRegionsC2(viewC2) == regionsBefore,
			"Cycle 2 Hard Gate (7 themes x 6 viewports): 0 runtime region allocs")
		local onUpdateC2 = 0
		for i = 1, #createdFrames do
			local f = createdFrames[i]
			if f and isDescendantOf(f, viewC2) and f.GetScript and f:GetScript("OnUpdate") ~= nil then
				onUpdateC2 = onUpdateC2 + 1
			end
		end
		check(onUpdateC2 == 0, "Cycle 2 Hard Gate: 0 OnUpdate scripts across viewC2 subtree")
	end

	if Theme and Theme.SetSkin and Theme.SetMode then
		Theme.SetSkin(origSkin, false)
		Theme.SetMode(origMode, false)
	end
	if Theme and Theme.ResetAllCurrencyConfig then Theme.ResetAllCurrencyConfig() end
	restoreMarketHooks()
	viewC2:Hide()
	hostC2:Hide()
end

-- UI-011, UI-012, UI-013, UI-014 & Wave 1A OnItemInfoLoaded regression checks
do
	local hostP0 = CreateFrame("Frame", nil, UIParent)
	hostP0:SetSize(1600, 680)
	hostP0:Show()

	-- UI-012: Timer non-starvation on repeated Refresh/OnShow + manual reset + C_Timer.After generation guard
	local origCTimer = _G.C_Timer
	local newTimers, cancelledTimers = 0, 0
	local createdHandles = {}
	_G.C_Timer = {
		NewTimer = function(sec, fn)
			newTimers = newTimers + 1
			local h = { sec = sec, fn = fn, cancelled = false }
			function h:Cancel()
				if not self.cancelled then
					self.cancelled = true
					cancelledTimers = cancelledTimers + 1
				end
			end
			createdHandles[#createdHandles + 1] = h
			return h
		end,
	}
	local viewP0 = BUI.Create(hostP0, { getEconKey = function() return "Normal-Horde" end })
	viewP0:Show()
	viewP0:Refresh(true)
	local timersAfterFirst = newTimers
	local cancelsAfterFirst = cancelledTimers
	check(timersAfterFirst == 2 and cancelsAfterFirst == 0,
		string.format("UI-012: First Refresh arms 1 auto + 1 rail timer with 0 cancels (new=%d, cancel=%d)",
			timersAfterFirst, cancelsAfterFirst))
	viewP0:Refresh(false)
	viewP0:Refresh(false)
	viewP0:GetScript("OnShow")(viewP0)
	check(newTimers == timersAfterFirst and cancelledTimers == cancelsAfterFirst,
		string.format("UI-012: Repeated Refresh/OnShow do not cancel or reallocate active timers (new=%d, cancel=%d)",
			newTimers, cancelledTimers))
	viewP0:NextSlide(true)
	check(newTimers == timersAfterFirst + 1 and cancelledTimers == cancelsAfterFirst + 1,
		"UI-012: Explicit manual NextSlide(true) resets auto timer once")

	-- C_Timer.After fallback generation guard
	viewP0:Hide()
	local afterCallbacks = {}
	_G.C_Timer = {
		After = function(sec, fn)
			afterCallbacks[#afterCallbacks + 1] = { sec = sec, fn = fn }
		end,
	}
	viewP0:Show()
	local cbCount = #afterCallbacks
	check(cbCount >= 2, "UI-012: C_Timer.After fallback arms both timers when NewTimer is absent")
	viewP0:Hide()
	viewP0:Show()
	local beforeSlide = viewP0:GetState().slideIndex
	-- Firing stale pre-hide After callback must be ignored by generation guard
	afterCallbacks[1].fn()
	check(viewP0:GetState().slideIndex == beforeSlide,
		"UI-012: Stale C_Timer.After callback ignored after cancel generation bump")
	_G.C_Timer = origCTimer

	-- UI-013: OnAutoTick stays paused while pinned; Refresh clears stale pinnedKey when stock leaves allStocks
	local stP0 = viewP0:GetState()
	local firstKey = stP0.snap and stP0.snap.allStocks and stP0.snap.allStocks[1] and stP0.snap.allStocks[1].key
	check(firstKey ~= nil, "UI-013: Snapshot has at least 1 stock to pin")
	viewP0:SelectStock(firstKey, true)
	check(stP0.pinnedKey == firstKey and stP0.slideIndex == 1, "UI-013: SelectStock(key, true) pins stock on slide 1")
	check(viewP0:OnAutoTick() == false and stP0.slideIndex == 1,
		"UI-013: OnAutoTick returns false and does not rotate away while pinnedKey is set")
	stP0.pinnedKey = "item:999999999"
	viewP0:Refresh(true)
	check(stP0.pinnedKey == nil,
		"UI-013: Refresh syncs state.pinnedKey = state.snap.pinnedKey, clearing stale pin when stock leaves allStocks")

	-- UI-011: Repeated Bloomberg.Create registers module-level Currency/Watchlist listeners once; Watchlist never wipes Brief ahCache
	local origOnCurB = Theme and Theme.OnCurrencyChanged
	local origWLRegB = WL and WL.RegisterListener
	local curRegB, wlRegB = 0, 0
	if Theme and origOnCurB then
		Theme.OnCurrencyChanged = function(fn) curRegB = curRegB + 1; return origOnCurB(fn) end
	end
	if WL and origWLRegB then
		WL.RegisterListener = function(fn) wlRegB = wlRegB + 1; return origWLRegB(fn) end
	end
	local vDup1 = BUI.Create(hostP0, { getEconKey = function() return "Normal-Horde" end })
	local vDup2 = BUI.Create(hostP0, { getEconKey = function() return "Normal-Horde" end })
	check(curRegB <= 1 and wlRegB <= 1,
		string.format("UI-011: Multiple Bloomberg.Create calls register at most 1 module-level listener (cur=%d, wl=%d)",
			curRegB, wlRegB))
	vDup1:Hide(); vDup2:Hide()
	if Theme and origOnCurB then Theme.OnCurrencyChanged = origOnCurB end
	if WL and origWLRegB then WL.RegisterListener = origWLRegB end

	local briefInvCalls = 0
	local origBriefInv = ns.DashboardBrief and ns.DashboardBrief.InvalidateCache
	if ns.DashboardBrief and origBriefInv then
		ns.DashboardBrief.InvalidateCache = function(...) briefInvCalls = briefInvCalls + 1; return origBriefInv(...) end
	end
	if WL and WL.Add then WL.Add({ kind = "item", itemID = 4304 }) end
	if ns.DashboardBrief and origBriefInv then ns.DashboardBrief.InvalidateCache = origBriefInv end
	check(briefInvCalls == 0,
		"UI-011: Bloomberg Watchlist event does not wipe Brief raw-copper ahCache (calls=" .. tostring(briefInvCalls) .. ")")

	-- UI-014: Secret values in Watchlist / CurrentCharAndEcon / time() never throw in Model or UI,
	-- and issecretvalue is evaluated strictly BEFORE any == "" / ~= "" comparison or table comparison
	local origSV14 = _G.issecretvalue
	local origST14 = _G.issecrettable
	local origTime14 = _G.time
	local origWLGet = WL and WL.GetEntries
	local origStoreCE = ns.Analytics and ns.Analytics.Store and ns.Analytics.Store.CurrentCharAndEcon
	local secProxy14 = setmetatable({}, {
		__eq = function() error("secret proxy compared before issecretvalue") end,
		__lt = function() error("secret proxy ordered before issecretvalue") end,
		__index = function() error("secret proxy indexed before issecretvalue") end,
		__tostring = function() error("secret proxy tostringed before issecretvalue") end,
	})
	local secCallsOnEmpty = 0
	_G.issecretvalue = function(v)
		if v == "" then secCallsOnEmpty = secCallsOnEmpty + 1 end
		return v == secProxy14
	end
	_G.issecrettable = function(v) return v == secProxy14 end
	-- Passing "" must invoke issecretvalue BEFORE "" == "" / "" ~= "" can short-circuit
	secCallsOnEmpty = 0
	check(BModel.SafeStr("") == nil and secCallsOnEmpty >= 1,
		"UI-014: BModel.SafeStr checks issecretvalue strictly BEFORE v ~= '' (calls=" .. tostring(secCallsOnEmpty) .. ")")
	secCallsOnEmpty = 0
	local _ = BModel.ResolveEconKey("")
	check(secCallsOnEmpty >= 1,
		"UI-014: BModel.ResolveEconKey checks issecretvalue strictly BEFORE s == '' (calls=" .. tostring(secCallsOnEmpty) .. ")")
	secCallsOnEmpty = 0
	local _ = BUI._H.getGreeting("")
	check(secCallsOnEmpty >= 1,
		"UI-014: BUI._H.getGreeting checks issecretvalue strictly BEFORE playerOverride ~= '' (calls=" .. tostring(secCallsOnEmpty) .. ")")

	_G.time = function() return secProxy14 end
	if ns.Analytics and ns.Analytics.Store then
		ns.Analytics.Store.CurrentCharAndEcon = function() return secProxy14, secProxy14 end
	end
	if WL then
		WL.GetEntries = function()
			return {
				{ key = secProxy14, kind = "item", itemID = 2589, name = secProxy14 },
				{ key = "item:4304", kind = "item", itemID = 4304, name = secProxy14 },
			}
		end
	end
	local okSec14 = pcall(function()
		viewP0:Refresh(true)
	end)
	check(okSec14 == true, "UI-014: Strict throwing secret proxy in Watchlist/CurrentCharAndEcon/time() never crashes Bloomberg")
	_G.issecretvalue = origSV14
	_G.issecrettable = origST14
	_G.time = origTime14
	if WL and origWLGet then WL.GetEntries = origWLGet end
	if ns.Analytics and ns.Analytics.Store and origStoreCE then
		ns.Analytics.Store.CurrentCharAndEcon = origStoreCE
	end

	-- Wave 1A #2239 / UI-010 alignment: Bloomberg requests cold loads and syncs Stage, Top Mover, reagentBreakdown, bestSingleSale, Headlines & Most Active in-place
	do
		local coldBId = 997766
		local reqBCount = 0
		local origReqB = ns.RequestItemDataLoad
		local origCItemB = _G.C_Item
		local origGetInfoB = _G.GetItemInfo
		local origGetIconB = _G.GetItemIcon
		ns.RequestItemDataLoad = function(id)
			if id == coldBId then reqBCount = reqBCount + 1 end
			return true
		end
		_G.C_Item = {
			GetItemInfo = function(id) if id == coldBId then return nil end return origCItemB and origCItemB.GetItemInfo and origCItemB.GetItemInfo(id) end,
			GetItemNameByID = function(id) if id == coldBId then return nil end return origCItemB and origCItemB.GetItemNameByID and origCItemB.GetItemNameByID(id) end,
			GetItemIconByID = function(id) if id == coldBId then return 134400 end return origCItemB and origCItemB.GetItemIconByID and origCItemB.GetItemIconByID(id) end,
		}
		_G.GetItemInfo = function(id) if id == coldBId then return nil end return origGetInfoB and origGetInfoB(id) end
		_G.GetItemIcon = function(id) if id == coldBId then return "Interface\\Icons\\INV_Misc_QuestionMark" end return origGetIconB and origGetIconB(id) end
		local coldNm = BModel.ResolveItemName(coldBId)
		local coldIc = BModel.ResolveItemIcon(coldBId)
		check(coldNm == "Item #" .. tostring(coldBId) and BModel.IsPlaceholderIcon(coldIc) and reqBCount >= 2,
			"UI-010 Bloomberg: ResolveItemName/ResolveItemIcon reject 134400/QuestionMark placeholders and call ns.RequestItemDataLoad (reqs=" .. tostring(reqBCount) .. ")")
		ns.RequestItemDataLoad = origReqB
		_G.C_Item = origCItemB
		_G.GetItemInfo = origGetInfoB
		_G.GetItemIcon = origGetIconB
	end

	viewP0:Refresh(true)
	local snapP0 = viewP0:GetState().snap
	local testStock = snapP0 and snapP0.allStocks and snapP0.allStocks[1]
	if testStock and testStock.itemID then
		local origBuildSnap = BModel.BuildSnapshot
		local buildCalls = 0
		BModel.BuildSnapshot = function(...) buildCalls = buildCalls + 1; return origBuildSnap(...) end
		local rgIdTest = 997761
		local bsIdTest = 997762
		testStock.name = "Item #" .. tostring(testStock.itemID)
		testStock.shortName = "ITEM #" .. tostring(testStock.itemID)
		testStock.reagentBreakdown = { { itemID = rgIdTest, name = "Item #" .. tostring(rgIdTest), qty = 2 } }
		if snapP0.slides and snapP0.slides[1] then
			snapP0.slides[1].stockKey = testStock.key
			snapP0.slides[1].title = testStock.name
		end
		snapP0.kpis = snapP0.kpis or {}
		snapP0.kpis.topMover = { key = testStock.key, name = testStock.name, shortName = testStock.shortName, deltaPct = 15, deltaCopper = 5000 }
		snapP0.summary = snapP0.summary or {}
		snapP0.summary.bestSingleSale = { itemID = bsIdTest, name = "Item #" .. tostring(bsIdTest), profit = 12345, qty = 1 }
		viewP0:GetState().pendingItemIDs = { [testStock.itemID] = true, [rgIdTest] = true, [bsIdTest] = true }
		check(viewP0:OnItemInfoLoaded({ [888777] = true }) == false and buildCalls == 0,
			"Wave 1A OnItemInfoLoaded: unrelated Bloomberg item batch returns false with 0 BuildSnapshot calls")
		local origResName = BModel.ResolveItemName
		local origBuildHL = BModel.BuildHeadlines
		local hlRebuilt = 0
		BModel.ResolveItemName = function(id)
			if id == testStock.itemID then return "Patched Bloomberg Item" end
			if id == rgIdTest then return "Patched Reagent Name" end
			if id == bsIdTest then return "Patched Best Sale" end
			return origResName(id)
		end
		BModel.BuildHeadlines = function(...) hlRebuilt = hlRebuilt + 1; return origBuildHL(...) end
		local patchedB = viewP0:OnItemInfoLoaded({ [testStock.itemID] = true, [rgIdTest] = true, [bsIdTest] = true })
		BModel.ResolveItemName = origResName
		BModel.BuildHeadlines = origBuildHL
		BModel.BuildSnapshot = origBuildSnap
		check(patchedB == true and buildCalls == 0 and testStock.name == "Patched Bloomberg Item",
			"Wave 1A OnItemInfoLoaded: matching Bloomberg item patches stock in-place with 0 BuildSnapshot rebuilds")
		check(testStock.reagentBreakdown[1].name == "Patched Reagent Name"
			and snapP0.summary.bestSingleSale.name == "Patched Best Sale"
			and (not snapP0.slides or not snapP0.slides[1] or snapP0.slides[1].title == "Patched Bloomberg Item")
			and snapP0.kpis.topMover.name == "Patched Bloomberg Item"
			and hlRebuilt == 1,
			"UI-010 Bloomberg: OnItemInfoLoaded syncs reagentBreakdown, bestSingleSale, Stage slide title, Top Mover KPI, and Headlines")
	end

	-- UI-015 (Bloomberg half): ResolveEconKey rejects "auto"/"tsm_alt"/"region" & canonicalizes case; fallback skips rec.absent == true
	do
		for _, badSent in ipairs({ "auto", "AUTO", "tsm_alt", "region" }) do
			local rM = BModel.ResolveEconKey(badSent)
			local rU = BUI._H.resolveEconKey(badSent)
			check(rM ~= badSent and rM:lower() ~= badSent:lower() and rU == rM,
				"UI-015: Bloomberg resolveEconKey rejects sentinel '" .. badSent .. "' (got " .. tostring(rM) .. ")")
		end
		local origResEk = ns.ResolveEconKey
		ns.ResolveEconKey = nil
		_G.MerchantMasterDB = _G.MerchantMasterDB or {}
		_G.MerchantMasterDB.ahPrices = _G.MerchantMasterDB.ahPrices or {}
		_G.MerchantMasterDB.ahPrices["Normal-Horde"] = _G.MerchantMasterDB.ahPrices["Normal-Horde"] or {}
		check(BModel.ResolveEconKey("normal-horde") == "Normal-Horde" and BUI._H.resolveEconKey("normal-horde") == "Normal-Horde",
			"UI-015: Bloomberg resolveEconKey canonicalizes lowercase 'normal-horde' -> 'Normal-Horde'")
		ns.ResolveEconKey = origResEk

		-- Empty-candidate fallback skips rec.absent == true entries in db.ahPrices[econKey]
		local origWLGet15 = WL and WL.GetEntries
		local origDashIns15 = ns.app and ns.app.lastDashInsights
		local origAhPool15 = _G.MerchantMasterDB.ahPrices["TestAbsent-Horde"]
		if WL then WL.GetEntries = function() return {} end end
		if ns.app then ns.app.lastDashInsights = nil end
		_G.MerchantMasterDB.ahPrices["TestAbsent-Horde"] = {
			[991001] = { price = 50000, qty = 99, absent = true },
			[991002] = { price = 12000, qty = 5 },
		}
		BModel.InvalidateCache()
		local snapAbs = BModel.BuildSnapshot("TestAbsent-Horde", "7d", "all", nil, BASE_NOW)
		local sawAbsent, sawPresent = false, false
		for _, st in ipairs((snapAbs and snapAbs.allStocks) or {}) do
			if st.itemID == 991001 then sawAbsent = true end
			if st.itemID == 991002 then sawPresent = true end
		end
		check(sawAbsent == false and sawPresent == true,
			"UI-015: Empty-candidate ahPrices fallback skips rec.absent == true (absent=" .. tostring(sawAbsent) .. ", present=" .. tostring(sawPresent) .. ")")
		_G.MerchantMasterDB.ahPrices["TestAbsent-Horde"] = origAhPool15
		if WL and origWLGet15 then WL.GetEntries = origWLGet15 end
		if ns.app then ns.app.lastDashInsights = origDashIns15 end
		BModel.InvalidateCache()
	end

	viewP0:Hide()
	hostP0:Hide()
end

---------------------------------------------------------------------------------------------------
-- Phase-2 (P1) Regression Checks: UI-034 (Bloomberg half), UI-035, UI-036 (Bloomberg half)
---------------------------------------------------------------------------------------------------
do
	resetState(BASE_NOW)
	local priceBankP2, priceMapP2 = seedCommonMarket(BASE_NOW)
	installMarketHooks(priceMapP2)

	Store.Append({
		time = BASE_NOW - 3600, type = "CRAFT", char = CHAR_MAIN, econ = ECON,
		itemID = 10504, qty = 10, unit = 150000, total = 0, cogs = 1500000,
		extra = { spellID = 12622, name = "Green Lens" },
	})
	Store.Append({
		time = BASE_NOW - 5400, type = "AH_BUY", char = CHAR_MAIN, econ = ECON,
		itemID = 4304, qty = 80, unit = 800, total = -64000,
		extra = { name = "Thick Leather" },
	})
	Store.Append({
		time = BASE_NOW - 1800, type = "AH_SELL", char = CHAR_MAIN, econ = ECON,
		itemID = 10504, qty = 2, unit = 265000, total = 503500, cogs = 300000,
		extra = { name = "Green Lens", gross = 530000, fee = 26500 },
	})
	WL.Add({ kind = "item", itemID = 13512, name = "Flask of Supreme Power" })

	local hostP2 = CreateFrame("Frame", "MMTestBloombergP2Host", UIParent)
	hostP2:SetSize(1600, 680)
	hostP2:Show()

	local viewP2 = BUI.Create(hostP2, {
		getEconKey = function() return ECON end,
		getPriceBank = function() return priceBankP2 end,
		getPlayerName = function() return "Thrall Ironfist" end,
	})
	viewP2:Show()
	viewP2:Layout(1600, 680)
	viewP2:Refresh(true)
	local stP2 = viewP2:GetState()
	local sigBase = stP2.lastRenderSig
	check(sigBase ~= nil, "P2 UI-034/035: initial Refresh sets lastRenderSig")

	-- UI-034a: SetMode does not alter lastRenderSig or trigger BuildSnapshot on subsequent Refresh(false)
	do
		local buildCalls = 0
		local origBuild = BModel.BuildSnapshot
		BModel.BuildSnapshot = function(...) buildCalls = buildCalls + 1; return origBuild(...) end
		viewP2:SetMode("brief", true)
		viewP2:Refresh(false)
		viewP2:SetMode("bloomberg", true)
		viewP2:Refresh(false)
		BModel.BuildSnapshot = origBuild
		check(buildCalls == 0 and stP2.lastRenderSig == sigBase,
			"UI-034: SetMode keeps lastRenderSig unchanged and causes 0 BuildSnapshot rebuilds (calls=" .. tostring(buildCalls) .. ")")
	end

	-- UI-034b: Hidden Theme + Currency change -> OnShow runs chrome-only ApplyTheme (0 stale panel renders) then 1 Refresh
	if Theme and Theme.SetSkin and Theme.SetMode and Theme.SetCurrencySectionConfig and Theme.ResetAllCurrencyConfig then
		local origSkin = Theme.GetSkin and Theme.GetSkin() or "standard"
		local origMode = Theme.GetMode and Theme.GetMode() or "dark"
		Theme.SetSkin("standard", false)
		Theme.SetMode("dark", false)
		viewP2:ApplyTheme()
		viewP2:Refresh(false)
		viewP2:Hide()

		local stageRenders, spotRenders, railRenders, buildCalls, applyCalls, refreshCalls = 0, 0, 0, 0, 0, 0
		local lastApplyChromeOnly = nil
		local inP2Refresh = false
		local origStage = BUI._Render.renderStage
		local origSpot = BUI._Render.renderSpotlight
		local origRail = BUI._Render.renderRail
		local origBuild = BModel.BuildSnapshot
		local origApply = viewP2.ApplyTheme
		local origRefresh = viewP2.Refresh
		BUI._Render.renderStage = function(ctx, ...)
			if ctx == viewP2._ctx then stageRenders = stageRenders + 1 end
			return origStage(ctx, ...)
		end
		BUI._Render.renderSpotlight = function(ctx, ...)
			if ctx == viewP2._ctx then spotRenders = spotRenders + 1 end
			return origSpot(ctx, ...)
		end
		BUI._Render.renderRail = function(ctx, ...)
			if ctx == viewP2._ctx then railRenders = railRenders + 1 end
			return origRail(ctx, ...)
		end
		BModel.BuildSnapshot = function(...)
			if inP2Refresh then buildCalls = buildCalls + 1 end
			return origBuild(...)
		end
		viewP2.ApplyTheme = function(self, chromeOnly, ...)
			applyCalls = applyCalls + 1
			lastApplyChromeOnly = chromeOnly
			return origApply(self, chromeOnly, ...)
		end
		viewP2.Refresh = function(self, ...)
			refreshCalls = refreshCalls + 1
			inP2Refresh = true
			local r1, r2 = origRefresh(self, ...)
			inP2Refresh = false
			return r1, r2
		end

		Theme.SetMode("light")
		Theme.SetCurrencySectionConfig("overview_goblintv", { unitStyle = "text", formatMode = "zero_padded" })
		check(stageRenders == 0 and spotRenders == 0 and railRenders == 0 and buildCalls == 0 and refreshCalls == 0,
			"UI-034: hidden theme + currency edits defer all renders & builds on viewP2")

		viewP2:Show()
		BUI._Render.renderStage = origStage
		BUI._Render.renderSpotlight = origSpot
		BUI._Render.renderRail = origRail
		BModel.BuildSnapshot = origBuild
		viewP2.ApplyTheme = origApply
		viewP2.Refresh = origRefresh
		local curRevNow = Theme.GetCurrencyRevision and Theme.GetCurrencyRevision() or 0
		check(applyCalls == 1 and lastApplyChromeOnly == true and refreshCalls == 1 and buildCalls == 1
			and stageRenders == 1 and spotRenders == 1 and railRenders == 1,
			string.format("UI-034: OnShow with themeDirty + currency change runs chrome-only ApplyTheme(true) + 1 Refresh (apply=%d chromeOnly=%s ref=%d build=%d stage=%d spot=%d rail=%d)",
				applyCalls, tostring(lastApplyChromeOnly), refreshCalls, buildCalls, stageRenders, spotRenders, railRenders))
		check(stP2.lastCurrencyRev == curRevNow,
			"UI-034: OnShow advances lastCurrencyRev via Refresh after chrome-only ApplyTheme")

		Theme.ResetAllCurrencyConfig()
		Theme.SetSkin(origSkin, false)
		Theme.SetMode(origMode, false)
		viewP2:ApplyTheme()
		viewP2:Refresh(false)
	end

	-- UI-034c: OnShow price-only update & UI.Invalidate/view:Invalidate/SetRange do NOT wipe raw-copper ledger caches
	do
		local modelInv, briefInv = 0, 0
		local origModelInv = BModel.InvalidateCache
		local origBriefInv = Brief and Brief.InvalidateCache
		BModel.InvalidateCache = function(...) modelInv = modelInv + 1; return origModelInv(...) end
		if Brief and origBriefInv then
			Brief.InvalidateCache = function(...) briefInv = briefInv + 1; return origBriefInv(...) end
		end

		-- Hidden price revision bump -> OnShow refreshes with 0 ledger cache wipes
		local origGetPriceRev = ns.GetPriceDataRevision
		local fakePriceRev = 100
		ns.GetPriceDataRevision = function() return fakePriceRev end
		viewP2:Refresh(false)
		viewP2:Hide()
		fakePriceRev = 101
		modelInv, briefInv = 0, 0
		viewP2:Show()
		ns.GetPriceDataRevision = origGetPriceRev
		check(modelInv == 0 and briefInv == 0 and stP2.lastPriceRev == 101,
			string.format("UI-034: OnShow price-only update preserves raw-copper ledger caches (modelInv=%d, briefInv=%d)", modelInv, briefInv))

		-- UI.Invalidate() & view:Invalidate() deduplication across 2 active views
		local viewP2B = BUI.Create(hostP2, { getEconKey = function() return ECON end })
		viewP2B:Hide()
		viewP2:Refresh(false)
		modelInv, briefInv = 0, 0
		BUI.Invalidate()
		check(stP2.lastRenderSig == nil and modelInv == 0 and briefInv == 0,
			string.format("UI-034: BUI.Invalidate() clears renderSig with 0 ledger cache wipes (modelInv=%d, briefInv=%d)", modelInv, briefInv))
		viewP2:Refresh(false)
		modelInv, briefInv = 0, 0
		BUI.Invalidate(true)
		check(stP2.lastRenderSig == nil and modelInv == 1 and briefInv == 0,
			string.format("UI-034: BUI.Invalidate(true) deduplicates Model.InvalidateCache to 1 call across multiple views and never wipes Brief (modelInv=%d, briefInv=%d)",
				modelInv, briefInv))
		viewP2:Refresh(false)
		modelInv, briefInv = 0, 0
		viewP2:Invalidate()
		check(stP2.lastRenderSig == nil and modelInv == 0 and briefInv == 0,
			"UI-034: view:Invalidate() clears renderSig with 0 ledger cache wipes")
		viewP2:Refresh(false)
		modelInv, briefInv = 0, 0
		viewP2:SetRange("14d", false)
		check(stP2.rangeKey == "14d" and modelInv == 0 and briefInv == 0,
			"UI-034: SetRange preserves 30d raw-copper ledger caches (modelInv=" .. tostring(modelInv) .. ", briefInv=" .. tostring(briefInv) .. ")")
		viewP2:SetRange("7d", true)

		BModel.InvalidateCache = origModelInv
		if Brief and origBriefInv then Brief.InvalidateCache = origBriefInv end
		viewP2:Refresh(false)
	end

	-- UI-035a: CACHE.ledger.sig keyed strictly on accVer|ahVer|todayKey|econKey
	do
		BModel.InvalidateCache()
		local iterCalls = 0
		local origIter = Store.IterDays
		local origGetPriceRev = ns.GetPriceDataRevision
		local fakePRev = 500
		ns.GetPriceDataRevision = function() return fakePRev end
		Store.IterDays = function(...) iterCalls = iterCalls + 1; return origIter(...) end

		-- Bypass Brief.ComputeAHSalesSummary so only BloombergModel's computeLedgerActivity calls Store.IterDays
		local origBriefSum = Brief and Brief.ComputeAHSalesSummary
		local origBriefWealth = Brief and Brief.BuildWealthChartSeries
		if Brief then
			Brief.ComputeAHSalesSummary = function() return { rangeKey = "7d", dailyBars = {}, hourlyBars = {}, profitBars = {} } end
			Brief.BuildWealthChartSeries = function() return { mode = "daily", points = {}, latestTotal = 0, change24h = 0 } end
		end

		BModel.BuildSnapshot(ECON, "7d", "all", nil, BASE_NOW, { priceBank = priceBankP2 })
		check(iterCalls == 1, "UI-035: first BuildSnapshot scans ledger once (iterCalls=" .. tostring(iterCalls) .. ")")

		-- Bump Store.version (wealth snapshot), WL version, price revision, and +3600s same calendar day -> 0 re-scans
		local savedStoreVer = Store.version
		Store.version = (Store.version or 1) + 5
		WL.Add({ kind = "item", itemID = 13452, name = "Elixir of the Mongoose" })
		fakePRev = 501
		local sameDayNextHour = BASE_NOW + 3600
		if Store.DayKey(sameDayNextHour) ~= Store.DayKey(BASE_NOW) then
			sameDayNextHour = BASE_NOW - 3600
		end
		BModel.BuildSnapshot(ECON, "7d", "all", nil, sameDayNextHour, { priceBank = priceBankP2 })
		check(iterCalls == 1,
			"UI-035: CACHE.ledger ignores Store.version/wlVer/priceVer/hourBucket (iterCalls=" .. tostring(iterCalls) .. ")")

		-- Bump accountingVersion -> busts CACHE.ledger
		local savedAccVer = Store.accountingVersion
		Store.accountingVersion = (Store.accountingVersion or 1) + 1
		BModel.BuildSnapshot(ECON, "7d", "all", nil, sameDayNextHour, { priceBank = priceBankP2 })
		check(iterCalls == 2, "UI-035: Store.accountingVersion bump busts CACHE.ledger (iterCalls=" .. tostring(iterCalls) .. ")")

		-- Bump ahSalesVersion -> busts CACHE.ledger
		local savedAhVer = Store.ahSalesVersion
		Store.ahSalesVersion = (Store.ahSalesVersion or 1) + 1
		BModel.BuildSnapshot(ECON, "7d", "all", nil, sameDayNextHour, { priceBank = priceBankP2 })
		check(iterCalls == 3, "UI-035: Store.ahSalesVersion bump busts CACHE.ledger (iterCalls=" .. tostring(iterCalls) .. ")")

		-- Advance to next calendar day -> busts CACHE.ledger
		BModel.BuildSnapshot(ECON, "7d", "all", nil, BASE_NOW + DAY_SEC, { priceBank = priceBankP2 })
		check(iterCalls == 4, "UI-035: next-day rollover busts CACHE.ledger (iterCalls=" .. tostring(iterCalls) .. ")")

		Store.version = savedStoreVer
		Store.accountingVersion = savedAccVer
		Store.ahSalesVersion = savedAhVer
		Store.IterDays = origIter
		ns.GetPriceDataRevision = origGetPriceRev
		if Brief then
			Brief.ComputeAHSalesSummary = origBriefSum
			Brief.BuildWealthChartSeries = origBriefWealth
		end
		WL.Remove("item:13452")
		BModel.InvalidateCache()
	end

	-- UI-035b: Decoupled renderSig (width/height/chartStyle/selKey = 0 rebuilds; SelectStock forwards _memo; applyAHCut/subCraftMode/GetDynamicAHCut bust sig)
	do
		viewP2:Refresh(true)
		local sigInit = stP2.lastRenderSig
		local buildCalls = 0
		local origBuild = BModel.BuildSnapshot
		BModel.BuildSnapshot = function(...) buildCalls = buildCalls + 1; return origBuild(...) end

		viewP2:Layout(1280, 720)
		viewP2:Refresh(false)
		check(buildCalls == 0 and stP2.lastRenderSig == sigInit,
			"UI-035: Layout resize keeps lastRenderSig unchanged and causes 0 BuildSnapshot rebuilds")

		viewP2:SetChartStyle("candles")
		viewP2:Refresh(false)
		viewP2:SetChartStyle("line")
		viewP2:Refresh(false)
		check(buildCalls == 0 and stP2.lastRenderSig == sigInit,
			"UI-035: SetChartStyle toggle keeps lastRenderSig unchanged and causes 0 BuildSnapshot rebuilds")

		local altKey = nil
		for _, st in ipairs((stP2.snap and stP2.snap.allStocks) or {}) do
			if st.key ~= stP2.selectedKey then altKey = st.key; break end
		end
		check(altKey ~= nil, "UI-035: found alternate stock for SelectStock memo/sig test")
		local passedMemo = nil
		local origPopDual = BModel.PopulateSpotlightDualSeries
		BModel.PopulateSpotlightDualSeries = function(stock, ek, nowVal, memo)
			passedMemo = memo
			return origPopDual(stock, ek, nowVal, memo)
		end
		viewP2:SelectStock(altKey, false)
		BModel.PopulateSpotlightDualSeries = origPopDual
		viewP2:Refresh(false)
		check(buildCalls == 0 and stP2.lastRenderSig == sigInit,
			"UI-035: SelectStock(key, false) keeps lastRenderSig unchanged and causes 0 BuildSnapshot rebuilds")
		check(type(passedMemo) == "table" and passedMemo == stP2.snap._memo,
			"UI-035: SelectStock forwards state.snap._memo into PopulateSpotlightDualSeries")

		-- Pricing settings bust renderSig
		local origApplyCut = _G.MerchantMasterDB.applyAHCut
		local origSubMode = _G.MerchantMasterDB.subCraftMode
		local origDynCut = ns.GetDynamicAHCut

		_G.MerchantMasterDB.applyAHCut = false
		viewP2:Refresh(false)
		check(buildCalls == 1 and stP2.lastRenderSig ~= sigInit,
			"UI-035: toggling MerchantMasterDB.applyAHCut busts renderSig and rebuilds")
		local sigAfterCut = stP2.lastRenderSig

		_G.MerchantMasterDB.subCraftMode = "buy_only"
		viewP2:Refresh(false)
		check(buildCalls == 2 and stP2.lastRenderSig ~= sigAfterCut,
			"UI-035: changing MerchantMasterDB.subCraftMode busts renderSig and rebuilds")
		local sigAfterSub = stP2.lastRenderSig

		ns.GetDynamicAHCut = function() return 0.15 end
		viewP2:Refresh(false)
		check(buildCalls == 3 and stP2.lastRenderSig ~= sigAfterSub,
			"UI-035: changing ns.GetDynamicAHCut() busts renderSig and rebuilds")

		_G.MerchantMasterDB.applyAHCut = origApplyCut
		_G.MerchantMasterDB.subCraftMode = origSubMode
		ns.GetDynamicAHCut = origDynCut
		BModel.BuildSnapshot = origBuild
	end

	-- UI-035c: H.buildItemSeries memoizes memo.series[id .. "|" .. rangeKey] across stock + craft spread + PopulateSpotlightDualSeries
	do
		local readSnap4304, readDaily4304 = 0, 0
		local targetSnap4304 = _G.MerchantMasterDB.ahSnapshots[ECON][4304]
		local targetDaily4304 = _G.MerchantMasterDB.ahDaily[ECON][4304]
		local origReadSnap = MS.ReadSnapshots
		local origReadDaily = MS.ReadDaily
		MS.ReadSnapshots = function(raw, ...)
			if raw == targetSnap4304 then
				local tb = debug and debug.traceback and debug.traceback("", 2) or ""
				if not tb:find("Pricing.lua", 1, true) then
					readSnap4304 = readSnap4304 + 1
				end
			end
			return origReadSnap(raw, ...)
		end
		MS.ReadDaily = function(raw, ...)
			if raw == targetDaily4304 then readDaily4304 = readDaily4304 + 1 end
			return origReadDaily(raw, ...)
		end
		BModel.InvalidateCache()
		local snapMemo = BModel.BuildSnapshot(ECON, "7d", "all", "item:13512", BASE_NOW, { priceBank = priceBankP2 })
		local st4304 = snapMemo.stocksByKey["item:4304"]
		check(st4304 ~= nil, "UI-035: item:4304 present in snapMemo.stocksByKey")
		check(type(snapMemo._memo) == "table" and type(snapMemo._memo.series) == "table"
			and snapMemo._memo.series["4304|7d"] ~= nil
			and snapMemo._memo.series["4304|7d"].points == st4304.points,
			"UI-035: BuildSnapshot populates memo.series['4304|7d'] matching st4304.points")
		check(readSnap4304 == 1,
			"UI-035: buildCraftSpreadPoints reuses memo.series['4304|7d'] without re-running buildItemSeries (ReadSnapshots calls="
			.. tostring(readSnap4304) .. ")")
		BModel.PopulateSpotlightDualSeries(st4304, ECON, BASE_NOW, snapMemo._memo)
		check(snapMemo._memo.series["4304|30d"] ~= nil and snapMemo._memo.series["4304|24h"] ~= nil,
			"UI-035: PopulateSpotlightDualSeries populates memo.series['4304|30d'] and ['4304|24h']")
		local snapBeforeDup, dailyBeforeDup = readSnap4304, readDaily4304
		local dup4304 = {
			key = "item:4304_dup", kind = "item", itemID = 4304,
			ahPrice = st4304.ahPrice, primaryPrice = st4304.primaryPrice, vol = st4304.vol,
		}
		BModel.PopulateSpotlightDualSeries(dup4304, ECON, BASE_NOW, snapMemo._memo)
		MS.ReadSnapshots = origReadSnap
		MS.ReadDaily = origReadDaily
		check(readSnap4304 == snapBeforeDup and readDaily4304 == dailyBeforeDup
			and dup4304.points30d == st4304.points30d and dup4304.points24h == st4304.points24h,
			"UI-035: second PopulateSpotlightDualSeries sharing snap._memo hits memo.series with 0 ReadSnapshots/ReadDaily calls")
	end

	-- UI-035d: Empty-char db.ahPrices fallback O(N) top-6 bounded insertion scan matches exact (qty desc, price desc, id asc)
	do
		local origWLGet = WL and WL.GetEntries
		local origDashIns = ns.app and ns.app.lastDashInsights
		local testEcon = "TestTop6Scan-Horde"
		local origPool = _G.MerchantMasterDB.ahPrices[testEcon]
		if WL then WL.GetEntries = function() return {} end end
		if ns.app then ns.app.lastDashInsights = nil end
		local bigPool = {}
		for i = 1, 500 do
			bigPool[800000 + i] = { price = 1000 + (i % 50) * 10, qty = (i % 15) + 1 }
		end
		-- Giant absent entry must be skipped
		bigPool[999000] = { price = 9999999, qty = 999999, absent = true }
		-- Exact top-6 with tie-breakers:
		-- #1: qty=500, price=100, id=900005
		-- #2: qty=300, price=900, id=900002
		-- #3: qty=300, price=900, id=900004 (same qty/price, higher id)
		-- #4: qty=300, price=500, id=900001
		-- #5: qty=200, price=800, id=900003
		-- #6: qty=100, price=700, id=900006
		-- #7 (excluded): qty=100, price=700, id=900007
		bigPool[900005] = { price = 100, qty = 500 }
		bigPool[900004] = { price = 900, qty = 300 }
		bigPool[900002] = { price = 900, qty = 300 }
		bigPool[900001] = { price = 500, qty = 300 }
		bigPool[900003] = { price = 800, qty = 200 }
		bigPool[900006] = { price = 700, qty = 100 }
		bigPool[900007] = { price = 700, qty = 100 }
		_G.MerchantMasterDB.ahPrices[testEcon] = bigPool
		BModel.InvalidateCache()
		local snapTop6 = BModel.BuildSnapshot(testEcon, "7d", "all", nil, BASE_NOW)
		local gotIDs = {}
		for _, st in ipairs((snapTop6 and snapTop6.allStocks) or {}) do
			gotIDs[st.itemID] = true
		end
		check(#(snapTop6 and snapTop6.allStocks or {}) == 6,
			"UI-035: O(N) top-6 scan returns exactly 6 fallback stocks (got " .. tostring(#(snapTop6 and snapTop6.allStocks or {})) .. ")")
		for _, wantId in ipairs({ 900005, 900002, 900004, 900001, 900003, 900006 }) do
			check(gotIDs[wantId] == true, "UI-035: O(N) top-6 scan includes expected item " .. tostring(wantId))
		end
		check(gotIDs[999000] == nil and gotIDs[900007] == nil,
			"UI-035: O(N) top-6 scan excludes absent=true and 7th tie-broken item")

		_G.MerchantMasterDB.ahPrices[testEcon] = origPool
		if WL and origWLGet then WL.GetEntries = origWLGet end
		if ns.app then ns.app.lastDashInsights = origDashIns end
		BModel.InvalidateCache()
	end

	-- UI-036 (Bloomberg half): boolean _mmGradSig, cached H.getChartTheme + hoisted Profit bar gradients, zero-alloc pooled curve subdivision
	do
		local BH = BUI._H
		-- 1) applyVerticalGradient stores boolean true in _mmGradSig (0 string.format allocs)
		local gradTex = {
			SetColorTexture = function() end,
			SetVertexColor = function() end,
			SetGradient = function() end,
		}
		BH.applyVerticalGradient(gradTex, { 0.1, 0.2, 0.3, 0.4 }, { 0.5, 0.6, 0.7, 0.8 })
		check(gradTex._mmGradSig == true, "UI-036: applyVerticalGradient sets _mmGradSig == true (not formatted string)")

		-- 2) getChartTheme caches by (skinKey, pal.mode) and exposes hoisted Profit bar gradient tables
		if Theme and Theme.SetSkin and Theme.SetMode then
			local prevSk = Theme.GetSkin and Theme.GetSkin() or "standard"
			local prevMd = Theme.GetMode and Theme.GetMode() or "dark"
			Theme.SetSkin("standard", false)
			Theme.SetMode("dark", false)
			local palD = BH.getPalette()
			local ctD1 = BH.getChartTheme(palD)
			local ctD2 = BH.getChartTheme(palD)
			check(ctD1 == ctD2, "UI-036: getChartTheme returns cached table reference on repeat dark calls")
			check(type(ctD1.profitPosBot) == "table" and type(ctD1.profitPosTop) == "table"
				and type(ctD1.profitNegBot) == "table" and type(ctD1.profitNegTop) == "table",
				"UI-036: getChartTheme exposes hoisted Profit bar gradient tables")
			Theme.SetMode("light", false)
			local palL = BH.getPalette()
			local ctL1 = BH.getChartTheme(palL)
			check(ctL1 ~= ctD1 and ctL1.isLight == true, "UI-036: getChartTheme returns distinct table for light mode")
			Theme.SetMode("dark", false)
			local ctD3 = BH.getChartTheme(BH.getPalette())
			check(ctD3 == ctD1, "UI-036: getChartTheme reuses cached dark table when switching light -> dark")
			Theme.SetSkin(prevSk, false)
			Theme.SetMode(prevMd, false)
		end

		-- 3) H.subdivideMonotoneCubic: standalone pooled zero-alloc + clamping + GoblinFinanceCharts delegation
		local samplePts = {}
		for i = 1, 20 do
			samplePts[i] = { x = i * 10, y = 20 + ((i % 4) * 18) }
		end
		local origGFC = ns.GoblinFinanceCharts
		ns.GoblinFinanceCharts = nil
		local subA = BH.subdivideMonotoneCubic(samplePts, 3, 10, 90)
		local subB = BH.subdivideMonotoneCubic(samplePts, 3, 10, 90)
		check(subA == subB and #subA == 1 + 19 * 3,
			"UI-036: standalone subdivideMonotoneCubic reuses pooled output buffer (len=" .. tostring(#subA) .. ")")
		collectgarbage("collect")
		local kb0 = collectgarbage("count")
		for _ = 1, 200 do
			BH.subdivideMonotoneCubic(samplePts, 3, 10, 90)
		end
		local kbDelta = collectgarbage("count") - kb0
		check(kbDelta < 2.0,
			string.format("UI-036: 200x standalone subdivideMonotoneCubic stays zero-alloc (delta=%.3f KB)", kbDelta))
		-- Clamping check on n <= 2 and dx <= 1e-6
		local subTwo = BH.subdivideMonotoneCubic({ { x = 0, y = -5 }, { x = 10, y = 120 } }, 3, 10, 50)
		check(#subTwo == 2 and subTwo[1].y == 10 and subTwo[2].y == 50,
			"UI-036: standalone subdivideMonotoneCubic clamps n<=2 points to [minY, maxY]")

		-- Delegation check when ns.GoblinFinanceCharts.SmoothCurvePoints is present
		local gfcCalls, gotBuf, gotPool = 0, nil, nil
		ns.GoblinFinanceCharts = {
			SmoothCurvePoints = function(pts, steps, loY, hiY, outBuf, outPool)
				gfcCalls = gfcCalls + 1
				gotBuf = outBuf
				gotPool = outPool
				return outBuf
			end,
		}
		local subDel = BH.subdivideMonotoneCubic(samplePts, 3, 10, 90)
		ns.GoblinFinanceCharts = origGFC
		check(gfcCalls == 1 and gotBuf == BH._mcOut and gotPool == BH._mcOutPool and subDel == BH._mcOut,
			"UI-036: subdivideMonotoneCubic delegates to GoblinFinanceCharts.SmoothCurvePoints with Bloomberg pooled buffers")
	end

	restoreMarketHooks()
	viewP2:Hide()
	hostP2:Hide()
end

---------------------------------------------------------------------------------------------------
-- Phase-3 Regression Checks: UI-047-Bloom, UI-050-Bloom, UI-054..058, UI-074..076
---------------------------------------------------------------------------------------------------
do
	resetState(BASE_NOW)
	local priceBankP3, priceMapP3 = seedCommonMarket(BASE_NOW)
	installMarketHooks(priceMapP3)
	local BH = BUI._H

	-- UI-047-Bloom: post-rounding sign suppression, nearest-gold/silver carry promotion, no -0.0%/+0.0%
	do
		if Theme and Theme.ResetAllCurrencyConfig then Theme.ResetAllCurrencyConfig() end
		check(BModel.FormatCopper(-0.3, true) == "0c", "UI-047-Bloom Model: -0.3 signed -> '0c' (got " .. tostring(BModel.FormatCopper(-0.3, true)) .. ")")
		check(BModel.FormatCopper(0.3, true) == "0c", "UI-047-Bloom Model: +0.3 signed -> '0c' (got " .. tostring(BModel.FormatCopper(0.3, true)) .. ")")
		check(BModel.FormatCopper(10006000) == "1,001g", "UI-047-Bloom Model: 1000g 60s -> '1,001g' (got " .. tostring(BModel.FormatCopper(10006000)) .. ")")
		check(BModel.FormatCopper(9999950) == "1,000g", "UI-047-Bloom Model: 999g 99s 50c -> '1,000g' (got " .. tostring(BModel.FormatCopper(9999950)) .. ")")
		check(BModel.FormatCopper(1050) == "11s", "UI-047-Bloom Model: 10s 50c -> '11s' (got " .. tostring(BModel.FormatCopper(1050)) .. ")")
		check(BModel.FormatCopper(9950) == "1g", "UI-047-Bloom Model: 99s 50c -> '1g' (got " .. tostring(BModel.FormatCopper(9950)) .. ")")
		check(BModel.FormatPct(-0.04) == "0.0%" and BModel.FormatPct(0.04) == "0.0%",
			"UI-047-Bloom Model: FormatPct suppresses -0.0%/+0.0%")
		check(BModel.FormatPct(-0.06) == "-0.1%" and BModel.FormatPct(0.06) == "+0.1%",
			"UI-047-Bloom Model: FormatPct rounds tenths cleanly")

		check(BH.formatCopper(-0.3, true) == "0c" and BH.formatCopper(0.3, true) == "0c",
			"UI-047-Bloom UI: formatCopper suppresses -0c/+0c")
		check(BH.formatCopper(9999950) == "1,000g" and BH.formatCopper(9950) == "1g" and BH.formatCopper(1050) == "11s",
			"UI-047-Bloom UI: formatCopper rounds & carries cleanly")
		check(BH.formatAxisCopper(-0.3) == "0c" and BH.formatAxisCopper(9999950) == "1,000g" and BH.formatAxisCopper(9950) == "1g",
			"UI-047-Bloom UI: formatAxisCopper suppresses -0c and carries cleanly")
		check(BH.formatPct(-0.04) == "0.0%" and BH.formatPct(0.04) == "0.0%",
			"UI-047-Bloom UI: formatPct suppresses -0.0%/+0.0%")
	end

	-- UI-050-Bloom: Civil-day arithmetic (DST-safe shiftDayKey) + DST fall-back repeated hour disambiguation
	do
		check(BModel.ShiftDayKey("2026-10-25", -1) == "2026-10-24", "UI-050-Bloom: ShiftDayKey crosses fall-back day cleanly")
		check(BModel.ShiftDayKey("2026-03-29", -1) == "2026-03-28", "UI-050-Bloom: ShiftDayKey crosses spring-forward day cleanly")
		check(BModel.ShiftDayKey("2024-03-01", -1) == "2024-02-29", "UI-050-Bloom: ShiftDayKey handles leap year")

		-- Simulate DST fall-back repeated hour "02" in fallback getAHSalesSummary (when DashboardBrief is nil)
		local origBrief = ns.DashboardBrief
		local origDate = _G.date
		ns.DashboardBrief = nil
		local dstNow = math.floor(BASE_NOW / 3600) * 3600
		local hour2SlotA = dstNow - 3600
		local hour2SlotB = dstNow
		_G.date = function(fmt, t)
			if fmt == "%H" and (t == hour2SlotA or t == hour2SlotB) then return "02" end
			return origDate(fmt, t)
		end
		BModel.InvalidateCache()
		local snapDst = BModel.BuildSnapshot(ECON, "24h", "all", nil, dstNow, { priceBank = priceBankP3 })
		ns.DashboardBrief = origBrief
		_G.date = origDate
		local hBars = snapDst and snapDst.summary and snapDst.summary.hourlyBars or {}
		local sawDup2 = false
		local seenKeys = {}
		local allUnique = true
		for _, b in ipairs(hBars) do
			local k = b.day
			if not k or seenKeys[k] then allUnique = false end
			if k then seenKeys[k] = true end
			if type(k) == "string" and k:find("#2", 1, true)
				and type(b.label) == "string" and b.label:find("#2", 1, true) then
				sawDup2 = true
			end
		end
		check(#hBars == 24 and allUnique and sawDup2,
			"UI-050-Bloom: fallback 24h summary disambiguates DST repeated hour with '#2' (count=" .. tostring(#hBars) .. ", dup2=" .. tostring(sawDup2) .. ")")
	end

	-- UI-054: Series backfill bounds, spot append (not overwrite), curVol=0 clear, ResolveDowHour, openP==0 fallback, tr7 per-point source, hi/lo extremes, ahHistory 24h bucketing
	do
		local id54 = 770054
		local curDay = math.floor(BASE_NOW / 86400)
		local curHour = math.floor(BASE_NOW / 3600)
		local origGetHm = ns.Pricing and ns.Pricing.GetItemHeatmap
		local origGetHs = ns.Pricing and ns.Pricing.GetItemHeatStrip24h
		local origGetTr7 = MS and MS.GetItemTrend7d
		local origGetTr24 = MS and MS.GetItemTrend24h
		local origResDow = ns.Pricing and ns.Pricing.ResolveDowHour
		local origIsSnapSup = ns.Pricing and ns.Pricing.IsSnapshotSuppressed
		local origCanon = ns.GetCanonicalItemPrice

		-- (a) 14d/30d must NOT backfill from hm.daily[dow]; openP==0 falls back to openByDay; spot appends today without overwriting yesterday
		_G.MerchantMasterDB.ahDaily[ECON][id54] = {
			{ d = curDay - 1, minP = 48000, maxP = 55000, openP = 0, lastP = 50000, lastQ = 9, at = (curDay - 1) * 86400 + 64800 },
		}
		_G.MerchantMasterDB.ahSnapshots[ECON][id54] = {
			(curDay - 1) * 86400 + 43200, 49000, 3,
		}
		ns.Pricing.GetItemHeatmap = function(id)
			if id == id54 then
				return {
					daily = {
						[1] = { avgPrice = 40000 }, [2] = { avgPrice = 41000 }, [3] = { avgPrice = 42000 },
						[4] = { avgPrice = 43000 }, [5] = { avgPrice = 44000 }, [6] = { avgPrice = 45000 }, [7] = { avgPrice = 46000 },
					},
					hourly = { [0] = { avgPrice = 51000 }, [1] = { avgPrice = 52000 }, [15] = { avgPrice = 53000 } },
					overall = { avgPrice = 45000 },
				}
			end
			return origGetHm and origGetHm(id, ECON)
		end
		ns.Pricing.GetItemHeatStrip24h = function(id)
			if id == id54 then return nil end
			return origGetHs and origGetHs(id, ECON)
		end
		MS.GetItemTrend7d = function(id, ek, nTs)
			if id == id54 then return nil end
			return origGetTr7 and origGetTr7(id, ek, nTs)
		end
		MS.GetItemTrend24h = function(id, ek, nTs)
			if id == id54 then return nil end
			return origGetTr24 and origGetTr24(id, ek, nTs)
		end
		ns.GetCanonicalItemPrice = function(id, ek)
			if id == id54 then return { price = 75000, listed = 0, source = "AH Scan" } end
			return origCanon and origCanon(id, ek)
		end
		WL.Add({ kind = "item", itemID = id54, name = "UI054 Test Item" })
		BModel.InvalidateCache()
		local snap14 = BModel.BuildSnapshot(ECON, "14d", "all", "item:" .. id54, BASE_NOW, { priceBank = priceBankP3 })
		local st54_14 = snap14.stocksByKey["item:" .. id54]
		check(st54_14 ~= nil and #st54_14.points == 2
			and st54_14.points[1].d == curDay - 1 and st54_14.points[1].value == 50000
			and st54_14.points[1].open == 49000
			and st54_14.points[2].d == curDay and st54_14.points[2].value == 75000
			and st54_14.deltaPct ~= nil and st54_14.deltaPct > 40,
			string.format("UI-054: 14d skips hm.daily backfill, openP==0 falls back to openByDay (49000), spot appends today without overwriting yesterday (n=%d, open=%s, deltaPct=%s)",
				st54_14 and #st54_14.points or -1,
				tostring(st54_14 and st54_14.points[1] and st54_14.points[1].open),
				tostring(st54_14 and st54_14.deltaPct)))

		-- (b) curVol == 0 clears stale current-day volume; hi/lo uses intra-day pt.high/pt.low (88000/42000)
		_G.MerchantMasterDB.ahDaily[ECON][id54][2] = {
			d = curDay, minP = 42000, maxP = 88000, openP = 60000, lastP = 70000, lastQ = 19, at = BASE_NOW - 120,
		}
		BModel.InvalidateCache()
		local snapCur = BModel.BuildSnapshot(ECON, "14d", "all", "item:" .. id54, BASE_NOW, { priceBank = priceBankP3 })
		local st54_cur = snapCur.stocksByKey["item:" .. id54]
		check(st54_cur and st54_cur.points[#st54_cur.points].volume == 0
			and st54_cur.hi == 88000 and st54_cur.lo == 42000,
			string.format("UI-054: curVol==0 clears stale today volume & hi/lo capture intra-day extremes (vol=%s, hi=%s, lo=%s)",
				tostring(st54_cur and st54_cur.points[#st54_cur.points] and st54_cur.points[#st54_cur.points].volume),
				tostring(st54_cur and st54_cur.hi), tostring(st54_cur and st54_cur.lo)))

		-- (c) tr7 "merged" respects pt.source == "snapshot" (and 7d skips hm.daily backfill when is24hFallback == true)
		_G.MerchantMasterDB.ahDaily[ECON][id54] = nil
		_G.MerchantMasterDB.ahSnapshots[ECON][id54] = nil
		ns.Pricing.GetItemHeatmap = function(id)
			if id == id54 then
				return { is24hFallback = true, daily = { [1] = { avgPrice = 40000 }, [2] = { avgPrice = 41000 }, [3] = { avgPrice = 42000 }, [4] = { avgPrice = 43000 }, [5] = { avgPrice = 44000 }, [6] = { avgPrice = 45000 }, [7] = { avgPrice = 46000 } } }
			end
			return origGetHm and origGetHm(id, ECON)
		end
		MS.GetItemTrend7d = function(id, ek, nTs)
			if id == id54 then
				return {
					source = "merged",
					points = {
						{ d = curDay - 2, price = 45000, qty = 5, source = "snapshot" },
						{ d = curDay - 1, price = 52000, qty = 8, source = "live" },
					},
				}
			end
			return origGetTr7 and origGetTr7(id, ek, nTs)
		end
		BModel.InvalidateCache()
		local snapMrg = BModel.BuildSnapshot(ECON, "7d", "all", "item:" .. id54, BASE_NOW, { priceBank = priceBankP3 })
		local st54_mrg = snapMrg.stocksByKey["item:" .. id54]
		check(st54_mrg and #st54_mrg.points == 3
			and st54_mrg.points[1].d == curDay - 2 and st54_mrg.points[1].fromSnapshot == true
			and st54_mrg.points[2].d == curDay - 1 and st54_mrg.points[2].fromSnapshot == false
			and st54_mrg.points[3].d == curDay and st54_mrg.points[3].value == 75000,
			"UI-054: 7d skips is24hFallback hm.daily backfill and tr7 merged tags per-point fromSnapshot from pt.source=='snapshot'")

		-- (d) 24h fallback uses ResolveDowHour and skips hm.hourly when fallbackKind == "live_snapshots"
		local resDowCalls = 0
		ns.Pricing.ResolveDowHour = function(ts, spec)
			resDowCalls = resDowCalls + 1
			return 2, 15
		end
		ns.Pricing.GetItemHeatmap = function(id)
			if id == id54 then
				return { fallbackKind = "live_snapshots", hourly = { [15] = { avgPrice = 99999 } }, daily = { [2] = { avgPrice = 99999 } } }
			end
			return origGetHm and origGetHm(id, ECON)
		end
		_G.MerchantMasterDB.ahSnapshots[ECON][id54] = nil
		_G.MerchantMasterDB.ahHistory = _G.MerchantMasterDB.ahHistory or {}
		_G.MerchantMasterDB.ahHistory[ECON] = _G.MerchantMasterDB.ahHistory[ECON] or {}
		local hBase = (curHour - 2) * 3600
		_G.MerchantMasterDB.ahHistory[ECON][id54] = {
			{ t = hBase + 100, p = 41000, q = 2 },
			{ t = hBase + 900, p = 59000, q = 7 },
			{ t = hBase + 1800, p = 47000, q = 4 },
		}
		BModel.InvalidateCache()
		local snap24H = BModel.BuildSnapshot(ECON, "24h", "all", "item:" .. id54, BASE_NOW, { priceBank = priceBankP3 })
		local st54_24 = snap24H.stocksByKey["item:" .. id54]
		check(st54_24 and st54_24.trendSource == "ahHistory" and #st54_24.points == 2
			and st54_24.points[1].open == 41000 and st54_24.points[1].high == 59000
			and st54_24.points[1].low == 41000 and st54_24.points[1].close == 47000,
			"UI-054: 24h skips live_snapshots hm.hourly and buckets same-hour ahHistory into 1 OHLC point")

		-- Now without ahHistory and with real heatmap hourly -> verifies ResolveDowHour is called
		_G.MerchantMasterDB.ahHistory[ECON][id54] = nil
		ns.Pricing.GetItemHeatmap = function(id)
			if id == id54 then
				return { fallbackKind = "snapshot", hourly = { [15] = { avgPrice = 53000 } } }
			end
			return origGetHm and origGetHm(id, ECON)
		end
		resDowCalls = 0
		BModel.InvalidateCache()
		local snap24Hm = BModel.BuildSnapshot(ECON, "24h", "all", "item:" .. id54, BASE_NOW, { priceBank = priceBankP3 })
		local st54_24hm = snap24Hm.stocksByKey["item:" .. id54]
		check(resDowCalls > 0 and st54_24hm and #st54_24hm.points > 0 and st54_24hm.points[1].value == 53000,
			"UI-054: 24h heatmap fallback resolves snapshot hour via Pricing.ResolveDowHour (calls=" .. tostring(resDowCalls) .. ")")

		ns.Pricing.GetItemHeatmap = origGetHm
		ns.Pricing.GetItemHeatStrip24h = origGetHs
		MS.GetItemTrend7d = origGetTr7
		MS.GetItemTrend24h = origGetTr24
		ns.Pricing.ResolveDowHour = origResDow
		ns.Pricing.IsSnapshotSuppressed = origIsSnapSup
		ns.GetCanonicalItemPrice = origCanon
		WL.Remove("item:" .. id54)
		_G.MerchantMasterDB.ahDaily[ECON][id54] = nil
		_G.MerchantMasterDB.ahSnapshots[ECON][id54] = nil
	end

	-- UI-055: Cross-economy isolation (0 active-only fallback calls; vendor vs econ price; DE econKey forwarding)
	do
		local otherEcon = "OtherRealm-Alliance"
		local activeMktCalls, activeListCalls, activeRgCalls, activeSmartCalls = 0, 0, 0, 0
		local deGotEcon, deGotCut = nil, nil
		local origDetect = ns.DetectActiveEconomy
		local origGetMkt = ns.GetItemMarketPrice
		local origGetList = ns.GetNumListed
		local origGetRg = ns.GetReagentUnitCost
		local origSmart = ns.ComputeSmartCraftCost
		local origDE = ns.GetItemDEBreakdown
		local origVendorBuy = ns.GetVendorBuyPrice
		local origCanon = ns.GetCanonicalItemPrice

		ns.DetectActiveEconomy = function() return ECON end
		ns.GetItemMarketPrice = function(...) activeMktCalls = activeMktCalls + 1; return 999999, "ActiveLeak" end
		ns.GetNumListed = function(...) activeListCalls = activeListCalls + 1; return 999 end
		ns.GetReagentUnitCost = function(...) activeRgCalls = activeRgCalls + 1; return 888888, "ActiveRgLeak", false end
		ns.ComputeSmartCraftCost = function(...) activeSmartCalls = activeSmartCalls + 1; return 777777 end
		ns.GetVendorBuyPrice = function(id) if id == 4304 then return 450 end return nil end
		ns.GetCanonicalItemPrice = function(id, ek)
			if ek == otherEcon then
				if id == 10504 then return { price = 180000, listed = 4, source = "OtherSnap" } end
				if id == 4304 then return { price = 900, listed = 20, source = "OtherSnap" } end
			end
			return nil
		end
		ns.GetItemDEBreakdown = function(id, link, applyCut, hintMeta, econOverride, cutOverride)
			if id == 10504 then deGotEcon = econOverride; deGotCut = cutOverride end
			return { netCopper = 12000, grossCopper = 13000 }
		end
		local origMeta = ns.DE_ITEM_META
		ns.DE_ITEM_META = ns.DE_ITEM_META or {}
		ns.DE_ITEM_META[10504] = { ilvl = 45, quality = 3, classID = 4 }
		WL.Add({ kind = "recipe", spellID = 12622, itemID = 10504, name = "Green Lens" })
		activeMktCalls, activeListCalls, activeRgCalls, activeSmartCalls = 0, 0, 0, 0
		deGotEcon, deGotCut = nil, nil
		BModel.InvalidateCache()
		local snapOther = BModel.BuildSnapshot(otherEcon, "7d", "all", nil, BASE_NOW, { priceBank = priceBankP3 })
		local stLensOther = snapOther.stocksByKey["recipe:12622"]
		check(activeMktCalls == 0 and activeListCalls == 0 and activeRgCalls == 0 and activeSmartCalls == 0,
			string.format("UI-055: cross-economy BuildSnapshot never touches active-econ fallbacks (mkt=%d list=%d rg=%d smart=%d)",
				activeMktCalls, activeListCalls, activeRgCalls, activeSmartCalls))
		check(deGotEcon == otherEcon and type(deGotCut) == "number",
			"UI-055: GetItemDEBreakdown receives econKey='" .. tostring(deGotEcon) .. "' and cutRate=" .. tostring(deGotCut))
		local sawVendor4304 = false
		if stLensOther and type(stLensOther.reagentBreakdown) == "table" then
			for _, b in ipairs(stLensOther.reagentBreakdown) do
				if b.itemID == 4304 and b.unitCost == 450 and b.isVendor == true then sawVendor4304 = true end
			end
		end
		check(sawVendor4304, "UI-055: cross-economy reagent cost picks cheaper vendor price (450 < 900) without active-econ leak")

		ns.DetectActiveEconomy = origDetect
		ns.GetItemMarketPrice = origGetMkt
		ns.GetNumListed = origGetList
		ns.GetReagentUnitCost = origGetRg
		ns.ComputeSmartCraftCost = origSmart
		ns.GetItemDEBreakdown = origDE
		ns.GetVendorBuyPrice = origVendorBuy
		ns.GetCanonicalItemPrice = origCanon
		ns.DE_ITEM_META = origMeta
		WL.Remove("recipe:12622")
	end

	-- UI-056: Ledger CRAFT nonCash/service filtering, AH_BUY nonCash kept, AH_SELL depositReturned, disjoint spell + no-spell craft sum
	do
		resetState(BASE_NOW)
		seedCommonMarket(BASE_NOW)
		installMarketHooks(priceMapP3)
		local id56 = 10504
		-- Real spell-tagged craft: 2x @ 1000c = 2000c
		Store.Append({
			time = BASE_NOW - 7200, type = "CRAFT", char = CHAR_MAIN, econ = ECON,
			itemID = id56, qty = 2, unit = 1000, total = 0, cogs = 2000,
			extra = { spellID = 12622, name = "Green Lens" },
		})
		-- Real spell-less craft: 3x @ 2000c = 6000c (should combine disjointly -> 5x @ 1600c)
		Store.Append({
			time = BASE_NOW - 7000, type = "CRAFT", char = CHAR_MAIN, econ = ECON,
			itemID = id56, qty = 3, unit = 2000, total = 0, cogs = 6000,
			extra = { name = "Green Lens" },
		})
		-- Excluded CRAFT rows: nonCash=true, serviceGroup non-empty, serviceSpell with nil itemID
		Store.Append({
			time = BASE_NOW - 6800, type = "CRAFT", char = CHAR_MAIN, econ = ECON,
			itemID = id56, qty = 50, unit = 99999, total = 0, cogs = 4999950,
			extra = { spellID = 12622, name = "Green Lens", nonCash = true },
		})
		Store.Append({
			time = BASE_NOW - 6600, type = "CRAFT", char = CHAR_MAIN, econ = ECON,
			itemID = id56, qty = 40, unit = 99999, total = 0, cogs = 3999960,
			extra = { spellID = 12622, name = "Green Lens", serviceGroup = "svc-grp-1" },
		})
		Store.Append({
			time = BASE_NOW - 6400, type = "CRAFT", char = CHAR_MAIN, econ = ECON,
			qty = 1, unit = 5000, total = 0, cogs = 5000,
			extra = { name = "Enchant Service", serviceSpell = 7411 },
		})
		-- AH_BUY with nonCash=true MUST STILL COUNT (UI-056: never filter nonCash on AH_BUY)
		Store.Append({
			time = BASE_NOW - 6000, type = "AH_BUY", char = CHAR_MAIN, econ = ECON,
			itemID = 4304, qty = 10, unit = 700, total = -7000,
			extra = { name = "Thick Leather", nonCash = true },
		})
		-- AH_SELL with gross==nil and depositReturned=500 -> reconstructed gross = (9500 - 500) + 500 = 9500; profit = (9500 - 500) - 1600 = 7400
		Store.Append({
			time = BASE_NOW - 5000, type = "AH_SELL", char = CHAR_MAIN, econ = ECON,
			itemID = id56, qty = 1, unit = 9500, total = 9500, cogs = 1600,
			extra = { name = "Green Lens", fee = 500, depositReturned = 500 },
		})
		BModel.InvalidateCache()
		local snap56 = BModel.BuildSnapshot(ECON, "7d", "all", nil, BASE_NOW, { priceBank = priceBankP3 })
		local st56Lens = snap56.stocksByKey["recipe:12622"] or snap56.stocksByKey["item:10504"]
		local st56Lth = snap56.stocksByKey["item:4304"]
		check(st56Lens ~= nil and st56Lens.craftCount == 5 and st56Lens.ledgerAvgCraftCost == 1600,
			string.format("UI-056: disjoint spell+nospell CRAFT sums cleanly and skips nonCash/service CRAFT (count=%s, avg=%s)",
				tostring(st56Lens and st56Lens.craftCount), tostring(st56Lens and st56Lens.ledgerAvgCraftCost)))
		check(st56Lth ~= nil and st56Lth.buyCount == 10,
			"UI-056: AH_BUY with nonCash=true is retained (buyCount=" .. tostring(st56Lth and st56Lth.buyCount) .. ")")
		check(snap56.stocksByKey["recipe:7411"] == nil, "UI-056: serviceSpell CRAFT without itemID is excluded")
		check(st56Lens ~= nil and st56Lens.sellProfitSum == 7400,
			"UI-056: AH_SELL gross fallback subtracts depositReturned -> sellProfitSum==7400 (got "
			.. tostring(st56Lens and st56Lens.sellProfitSum) .. ")")
	end

	-- UI-057: ComputeSmartCraftCost, dynamic AH cut (15% neutral / 5% faction / 0% applyAHCut=false), vendor floor, headlines & Craft Spread tooltip
	do
		local origSmart = ns.ComputeSmartCraftCost
		local origDynCut = ns.GetDynamicAHCut
		local origVendorSell = ns.GetVendorSellPrice
		local origApply = _G.MerchantMasterDB.applyAHCut
		local origDetect = ns.DetectActiveEconomy
		local smartCalls = 0
		ns.DetectActiveEconomy = function() return "Normal-Neutral" end
		ns.ComputeSmartCraftCost = function(rgs, nm, outId, opts)
			smartCalls = smartCalls + 1
			return 100000
		end
		ns.GetDynamicAHCut = function(ek)
			if type(ek) == "string" and ek:lower():find("neutral", 1, true) then return 0.15 end
			return 0.05
		end
		ns.GetVendorSellPrice = function(id)
			if id == 10504 then return 120000 end -- Vendor sell (12g) > 130000 * 0.85 (110500)
			return nil
		end
		local origCanon = ns.GetCanonicalItemPrice
		ns.GetCanonicalItemPrice = function(id)
			if id == 10504 then return { price = 130000, listed = 5, source = "AH Scan" } end
			return origCanon and origCanon(id, "Normal-Neutral")
		end
		WL.Add({ kind = "recipe", spellID = 12622, itemID = 10504, name = "Green Lens" })
		_G.MerchantMasterDB.applyAHCut = true
		BModel.InvalidateCache()
		local snapNeut = BModel.BuildSnapshot("Normal-Neutral", "7d", "all", nil, BASE_NOW, { priceBank = priceBankP3 })
		local stNeut = snapNeut.stocksByKey["recipe:12622"]
		check(smartCalls >= 1 and stNeut and stNeut.craftCost == 100000 and stNeut.netProfit == 20000,
			string.format("UI-057: active-econ ComputeSmartCraftCost + 15%% neutral cut + vendorSell floor (calls=%d, craft=%s, profit=%s)",
				smartCalls, tostring(stNeut and stNeut.craftCost), tostring(stNeut and stNeut.netProfit)))
		-- Raise AH price so AH net beats vendor floor -> 200000 * 0.85 - 100000 = 70000
		ns.GetCanonicalItemPrice = function(id)
			if id == 10504 then return { price = 200000, listed = 5, source = "AH Scan" } end
			return origCanon and origCanon(id, "Normal-Neutral")
		end
		BModel.InvalidateCache()
		local snapNeut2 = BModel.BuildSnapshot("Normal-Neutral", "7d", "all", nil, BASE_NOW, { priceBank = priceBankP3 })
		local stNeut2 = snapNeut2.stocksByKey["recipe:12622"]
		check(stNeut2 and stNeut2.netProfit == 70000,
			"UI-057: Neutral 15% AH cut yields 200000*0.85 - 100000 = 70000 (got " .. tostring(stNeut2 and stNeut2.netProfit) .. ")")
		local hlNeut = BModel.BuildHeadlines(
			snapNeut2.allStocks,
			{ todaySalesCount = 2, todayProfit = 70000, rangeTotalProfit = 70000 },
			"7d", 1, 1, false, "Normal-Neutral"
		)
		local saw15Pct = false
		for _, h in ipairs(hlNeut) do
			if type(h.detail) == "string" and h.detail:find("after 15%% cut") then saw15Pct = true end
		end
		check(saw15Pct, "UI-057: BuildHeadlines formats dynamic 'after 15% cut' on Neutral econ")
		check(BH.getPricingSigSuffix("Normal-Neutral"):find("|0.1500", 1, true) ~= nil
			and BH.getPricingSigSuffix("Normal-Horde"):find("|0.0500", 1, true) ~= nil,
			"UI-057: getPricingSigSuffix forwards econKey to GetDynamicAHCut")

		-- applyAHCut == false -> 0% cut (200000 - 100000 = 100000)
		_G.MerchantMasterDB.applyAHCut = false
		BModel.InvalidateCache()
		local snapNoCut = BModel.BuildSnapshot("Normal-Neutral", "7d", "all", nil, BASE_NOW, { priceBank = priceBankP3 })
		local stNoCut = snapNoCut.stocksByKey["recipe:12622"]
		check(stNoCut and stNoCut.netProfit == 100000,
			"UI-057: applyAHCut=false uses 0% cut -> 100000 profit (got " .. tostring(stNoCut and stNoCut.netProfit) .. ")")

		-- Stage CRAFT SPREAD tooltip deducts AH cut & compares v2 vs Your Avg Craft Cost
		_G.MerchantMasterDB.applyAHCut = true
		local tipLines = {}
		local origGT = _G.GameTooltip
		_G.GameTooltip = {
			SetOwner = function() tipLines = {} end,
			ClearLines = function() tipLines = {} end,
			AddLine = function(_, t) tipLines[#tipLines + 1] = tostring(t) end,
			AddDoubleLine = function(_, l, r) tipLines[#tipLines + 1] = tostring(l) .. " :: " .. tostring(r) end,
			Show = function() end,
			Hide = function() end,
		}
		local fakeSlide = {
			kind = "craft_spread", title = "Green Lens", rangeKey = "7d",
			applyAHCut = true, ahCutRate = 0.15, netMult = 0.85, vendorSell = 0,
			refValue = 90000, refLabel = "Your Avg Craft Cost",
		}
		BUI._Render.showStageTooltip(
			{ state = { activeSlide = fakeSlide }, stage = {} },
			{ _pt = { label = "10-05", value = 200000, value2 = 100000 } }
		)
		_G.GameTooltip = origGT
		local sawNetSpread, sawVsCraft = false, false
		for _, ln in ipairs(tipLines) do
			if ln:find("Net Spread", 1, true) and ln:find("+7g", 1, true) then sawNetSpread = true end
			if ln:find("Your Avg Craft Cost", 1, true) and ln:find("+11.1%", 1, true) then sawVsCraft = true end
		end
		check(sawNetSpread and sawVsCraft,
			"UI-057: Stage CRAFT SPREAD tooltip shows AH-cut Net Spread (+7g) and compares Craft Cost (v2=10g) vs Avg Craft Cost (9g -> +11.1%)")

		ns.ComputeSmartCraftCost = origSmart
		ns.GetDynamicAHCut = origDynCut
		ns.GetVendorSellPrice = origVendorSell
		ns.GetCanonicalItemPrice = origCanon
		ns.DetectActiveEconomy = origDetect
		_G.MerchantMasterDB.applyAHCut = origApply
		WL.Remove("recipe:12622")
	end

	-- UI-058: Weekday-less heatmap fallback ("Daily HH:00"), Reagents filter, Deals news filter, shared Wealth summary
	do
		local dailyTxt = BModel.FormatHeatmapSlot({ dow = 1, hour = 14, avgPrice = 20000, isSyntheticDow = true, hasDow = false })
		local realDowTxt = BModel.FormatHeatmapSlot({ dow = 5, hour = 19, avgPrice = 50000, isSyntheticDow = false, hasDow = true })
		check(dailyTxt:find("^Daily 14:00") ~= nil,
			"UI-058: weekday-less fallback heatmap slot formats as 'Daily 14:00 (...)' (got " .. tostring(dailyTxt) .. ")")
		check(realDowTxt:find("^Fri 19:00") ~= nil,
			"UI-058: genuine HEAT24 header weekday preserved as 'Fri 19:00 (...)' (got " .. tostring(realDowTxt) .. ")")

		-- Reagents filter excludes non-reagent consumable (buyCount=0, craftCount=0, not reagent)
		local origItems = ns.ITEMS
		ns.ITEMS = ns.ITEMS or {}
		ns.ITEMS[888111] = { classID = 0 } -- Consumable, not reagent
		ns.ITEMS[888222] = { classID = 7 } -- Trade Good
		local flt = BModel.FilterStocks({
			{ key = "item:888111", kind = "item", itemID = 888111, buyCount = 0, craftCount = 0, isReagent = false },
			{ key = "item:888222", kind = "item", itemID = 888222, buyCount = 0, craftCount = 0, isReagent = true },
			{ key = "item:888333", kind = "item", itemID = 888333, buyCount = 5, craftCount = 2, isReagent = false },
		}, "reagents")
		ns.ITEMS = origItems
		check(#flt == 2 and flt[1].itemID == 888222 and flt[2].itemID == 888333,
			"UI-058: Reagents filter excludes non-reagent consumable and keeps Trade Goods + bought mats (got " .. tostring(#flt) .. ")")

		-- Shared Wealth summary & subtitle omits "(0.0%)" when wPct == nil and wDelta ~= 0
		local wTot, wDel, wPct = BModel.ComputeWealthSummary(
			{ latestTotal = 50000, points = { { value = 0 }, { value = 50000 } } },
			{ { value = 0 }, { value = 50000 } }
		)
		check(wTot == 50000 and wDel == 50000 and wPct == nil,
			"UI-058: ComputeWealthSummary yields nil pct when start=0, end=50000")
		local origBriefW = ns.DashboardBrief
		ns.DashboardBrief = {
			BuildWealthChartSeries = function()
				return { mode = "daily", latestTotal = 50000, points = { { day = "2026-10-01", value = 0 }, { day = "2026-10-02", value = 50000 } } }
			end,
			ComputeAHSalesSummary = function() return { rangeKey = "7d", dailyBars = {}, hourlyBars = {}, profitBars = {} } end,
		}
		BModel.InvalidateCache()
		local snapW = BModel.BuildSnapshot(ECON, "7d", "all", nil, BASE_NOW, { priceBank = priceBankP3 })
		ns.DashboardBrief = origBriefW
		local slW = snapW.slides and snapW.slides[2]
		check(slW and snapW.kpis.netWorth == 50000 and snapW.kpis.netWorthDeltaCopper == 50000 and snapW.kpis.netWorthDeltaPct == nil
			and type(slW.subtitle) == "string" and not slW.subtitle:find("(0.0%)", 1, true),
			"UI-058: slideWealth & KPI share identical wealth math and omit bogus '(0.0%)' when start==0 (sub=" .. tostring(slW and slW.subtitle) .. ")")

		-- News "deals" filter admits severity=="down" movers, excludes severity=="up" rallies & tip:watchlist
		local hostNews = CreateFrame("Frame", "MMTestBloombergP3Host", UIParent)
		hostNews:SetSize(1440, 820)
		hostNews:Show()
		local viewNews = BUI.Create(hostNews, { getEconKey = function() return ECON end, getPriceBank = function() return priceBankP3 end })
		viewNews:Show()
		viewNews:Layout(1440, 820)
		viewNews:Refresh(true)
		local ctxP3 = viewNews._ctx
		ctxP3.state.newsFilter = "deals"
		ctxP3.state.snap.headlines = {
			{ id = "mover:down1", category = "movers", severity = "down", title = "Cheap Lotus", detail = "-20%" },
			{ id = "mover:up1", category = "movers", severity = "up", title = "Spiked Ore", detail = "+35%" },
			{ id = "tip:watchlist", category = "tips", severity = "info", title = "Add items", detail = "Tip" },
			{ id = "deal_buy:ok1", category = "deals", severity = "down", title = "Deal Dip", detail = "-15%" },
		}
		BUI._Render.renderNews(ctxP3)
		local shownIds = {}
		for _, r in ipairs(ctxP3.news.rows) do
			if r:IsShown() and r._story then shownIds[r._story.id] = true end
		end
		check(shownIds["mover:down1"] == true and shownIds["deal_buy:ok1"] == true
			and shownIds["mover:up1"] == nil and shownIds["tip:watchlist"] == nil,
			"UI-058: Deals news filter keeps dip movers & deals, excludes rallies & tip:watchlist")

		-- UI-074 + UI-075 + UI-076 UI chart fixes on viewNews/ctxP3
		-- (UI-074) Proportional X mapping for sparse days d = {100, 101, 106}
		local sparsePts = {
			{ d = 100, label = "10-01", value = 10000, high = 10500, low = 9500 },
			{ d = 101, label = "10-02", value = 12000, high = 12500, low = 11500 },
			{ d = 106, label = "10-07", value = 15000, high = 15500, low = 14500 },
		}
		local xsSparse = BH.computeTimeCoords(sparsePts, 10, 600, false)
		check(xsSparse[1] == 10 and math.abs((xsSparse[2] - xsSparse[1]) - 100) < 0.01
			and math.abs((xsSparse[3] - xsSparse[2]) - 500) < 0.01,
			string.format("UI-074: computeTimeCoords maps sparse d={100,101,106} proportionally (dx1=%.1f, dx2=%.1f)",
				xsSparse[2] - xsSparse[1], xsSparse[3] - xsSparse[2]))

		-- (UI-075) AH PROFIT with non-zero refValue expands padT to 34 & negative profit pads minV downward
		ctxP3.state.chartStyle = "candles"
		ctxP3.state.slideIndex = 3
		ctxP3.state.snap.slides[3] = {
			id = "profit", kind = "profit", title = "AH PROFIT", subtitle = "7d",
			refValue = 25000, refLabel = "7d Daily Avg",
			points = {
				{ d = 100, label = "10-01", value = -40000 },
				{ d = 101, label = "10-02", value = 20000 },
				{ d = 102, label = "10-03", value = -60000 },
				{ d = 103, label = "10-04", value = 80000 },
			},
		}
		BUI._Render.renderStage(ctxP3)
		local yBotTxt = ctxP3.stage.yLabels[1]:GetText() or ""
		check(ctxP3.stage._lastPadT == 34,
			"UI-075: AH PROFIT with non-zero refValue expands padT to 34 (got " .. tostring(ctxP3.stage._lastPadT) .. ")")
		check(yBotTxt ~= "-6g" and yBotTxt:sub(1, 1) == "-",
			"UI-075: Negative AH PROFIT pads minV below -6g (bottom axis='" .. tostring(yBotTxt) .. "')")

		-- (UI-076 #1) samplePoints bucket-aggregates OHLC + max volume
		local manyPts = {}
		for k = 1, 120 do
			local spike = (k == 2) and 99000 or 10000
			local dip = (k == 3) and 2000 or 10000
			local volK = (k == 2) and 77 or 1
			manyPts[k] = { d = k, label = "D" .. k, value = 10000, open = 10000, high = spike, low = dip, close = 10000, volume = volK }
		end
		local sampled = BH.samplePoints(manyPts, 20)
		check(#sampled == 20 and sampled[1].high == 99000 and sampled[1].low == 2000 and sampled[1].volume == 77,
			string.format("UI-076 #1: samplePoints preserves bucket OHLC extremes & max volume (n=%d, hi=%s, lo=%s, vol=%s)",
				#sampled, tostring(sampled[1] and sampled[1].high), tostring(sampled[1] and sampled[1].low), tostring(sampled[1] and sampled[1].volume)))

		-- (UI-076 #2 & #5) Flat Spotlight padding >= max(100, 5%) & duplicate mid label suppressed; narrow long X-labels zero overlap
		local palP3 = BH.getPalette()
		local ctP3 = BH.getChartTheme(palP3)
		local flatBig = {
			{ d = 100, label = "2026-10-01", value = 50000 },
			{ d = 101, label = "2026-10-02", value = 50000 },
			{ d = 102, label = "2026-10-03", value = 50000 },
			{ d = 103, label = "2026-10-04", value = 50000 },
		}
		BUI._Render.renderSpotlightGraphSlot(ctxP3.spot.topGraph, flatBig, 50000, 50000, "1 Month", "line", palP3, ctP3, true, false)
		local spHiTxt = ctxP3.spot.topGraph.hiFs:GetText()
		local spLoTxt = ctxP3.spot.topGraph.loFs:GetText()
		check(spHiTxt ~= spLoTxt and spHiTxt ~= "5g" and spLoTxt ~= "5g",
			"UI-076 #2: flat Spotlight pads by >= max(100, 5%) instead of 10c (hi=" .. tostring(spHiTxt) .. ", lo=" .. tostring(spLoTxt) .. ")")
		-- Trigger duplicate mid label on tiny range where hi/mid/lo round to same string if formatted identically
		local flatTiny = {
			{ d = 100, label = "2026-10-01", value = 50000000 },
			{ d = 101, label = "2026-10-02", value = 50000001 },
		}
		BUI._Render.renderSpotlightGraphSlot(ctxP3.spot.topGraph, flatTiny, 50000000, 50000000, "1 Month", "line", palP3, ctP3, true, false)
		local dupMidHidden = (not ctxP3.spot.topGraph.midFs:IsShown())
			or (ctxP3.spot.topGraph.midFs:GetText() ~= ctxP3.spot.topGraph.hiFs:GetText()
				and ctxP3.spot.topGraph.midFs:GetText() ~= ctxP3.spot.topGraph.loFs:GetText())
		check(dupMidHidden, "UI-076 #2: Spotlight suppresses midFs/midPillBg when equal to hiText or loText")

		-- (UI-076 #4 & #6) Stage Line mode ignores hidden candle wicks; hover hitboxes partition with 0 overlap; 24h tooltip uses "Hour Range (Lo - Hi)"
		ctxP3.state.chartStyle = "line"
		ctxP3.state.slideIndex = 1
		ctxP3.state.snap.slides[1] = {
			id = "vol_price", kind = "vol_price", title = "PRICE & VOL", subtitle = "24h", rangeKey = "24h",
			points = {
				{ h = 1000, label = "01:00", value = 100000, open = 100000, high = 9999999, low = 1000, close = 100000, volume = 5 },
				{ h = 1001, label = "02:00", value = 105000, open = 100000, high = 105000, low = 100000, close = 105000, volume = 10 },
				{ h = 1006, label = "07:00", value = 110000, open = 105000, high = 110000, low = 105000, close = 110000, volume = 8 },
			},
		}
		BUI._Render.renderStage(ctxP3)
		local lineTopY = ctxP3.stage.yLabels[3]:GetText() or ""
		check(not lineTopY:find("999", 1, true),
			"UI-076 #6: Stage Line mode Y-bounds ignore hidden candle wicks (topY='" .. tostring(lineTopY) .. "')")
		-- Verify zero-overlap hover hitboxes across sparse timestamps h={1000,1001,1006}
		local hbSpans = {}
		for i = 1, 3 do
			local hb = ctxP3.stage.hoverPool[i]
			if hb and hb:IsShown() then
				local _, _, _, lx = hb:GetPoint(1)
				hbSpans[#hbSpans + 1] = { l = lx, r = lx + hb:GetWidth() }
			end
		end
		check(#hbSpans == 3 and hbSpans[1].r <= hbSpans[2].l + 0.5 and hbSpans[2].r <= hbSpans[3].l + 0.5,
			"UI-076 #6: Stage hover hitboxes partition sparse points at adjacent midpoints with 0 overlap")
		-- 24h tooltip shows "Hour Range (Lo - Hi)"
		local tip24 = {}
		local origGT24 = _G.GameTooltip
		_G.GameTooltip = {
			SetOwner = function() tip24 = {} end,
			ClearLines = function() tip24 = {} end,
			AddLine = function(_, t) tip24[#tip24 + 1] = tostring(t) end,
			AddDoubleLine = function(_, l, r) tip24[#tip24 + 1] = tostring(l) .. " :: " .. tostring(r) end,
			Show = function() end,
			Hide = function() end,
		}
		BUI._Render.showStageTooltip(ctxP3, ctxP3.stage.hoverPool[1])
		_G.GameTooltip = origGT24
		local sawHourRange = false
		for _, ln in ipairs(tip24) do
			if ln:find("Hour Range (Lo - Hi)", 1, true) then sawHourRange = true end
		end
		check(sawHourRange, "UI-076 #4: 24h Stage tooltip labels 'Hour Range (Lo - Hi)'")

		viewNews:Hide()
		hostNews:Hide()
	end

	restoreMarketHooks()
end

-- Phase 4 Cleanup: UI-089 (dead Most Active/glowBg/ctx.spot aliases/fields removed, MP.RECIPES_BY_SPELL + FormatCopper unified)
do
	check(BUI._Render.renderActive == nil, "UI-089: Render.renderActive removed")
	check(BUI._H.formatCopper(10006000, false) == BModel.FormatCopper(10006000, false),
		"UI-089: UI H.formatCopper delegates directly to Model.FormatCopper")
	local origMP = ns.MP
	ns.MP = { RECIPES_BY_SPELL = { [998877] = { spellID = 998877, name = "MP Indexed Recipe", outputItemID = 12345 } } }
	Store.Append({
		time = BASE_NOW - 600,
		type = "CRAFT",
		char = CHAR_MAIN,
		econ = ECON,
		itemID = 12345,
		qty = 1,
		unit = 10000,
		total = 0,
		cogs = 10000,
		extra = { spellID = 998877 },
	})
	local snapMP = BModel.BuildSnapshot(ECON, "7d", "all", nil, BASE_NOW, {})
	ns.MP = origMP
	local mpSt = snapMP and snapMP.stocksByKey and snapMP.stocksByKey["recipe:998877"]
	check(mpSt and mpSt.recipe and mpSt.recipe.name == "MP Indexed Recipe",
		"UI-089: lookupRecipeBySpell resolves O(1) via ns.MP.RECIPES_BY_SPELL")
end

-- Phase 5 Polish: UI-102 (rangeSeg), UI-103 (story cartName/targetName, sales:best recipe stockKey, LeftButton guard, strict selectedStock timing),
--                 UI-104 (tile inner content slide, OnDoubleClick LeftButton, selectedKey fallback sync, greetingFs SetWidth(0), skinKey _modeSig,
--                         rail filter SelectStock, gated showNewsTooltip hint, fitTextToWidth on single-line headlines incl. tips)
do
	resetState(BASE_NOW)
	local priceBank5, priceMap5 = seedCommonMarket(BASE_NOW)
	installMarketHooks(priceMap5)

	-- UI-103: H.buildHeadlines sets cartName/targetName and resolves sales:best stockKey against allStocks by itemID
	local mockStocks = {
		{
			key = "recipe:12622", kind = "recipe", itemID = 10504, spellID = 12622,
			name = "Green Lens", shortName = "Green Lens",
			craftCount = 5, craftCost = 180000, ledgerAvgCraftCost = 120000, craftDeltaPct = 50.0,
			topDriverID = 4304, topDriverName = "Thick Leather", topDriverQty = 4, topDriverPct = 20.0,
			ahPrice = 250000, primaryPrice = 250000, vol = 10,
			bestSellText = "--", bestBuyText = "--",
		},
		{
			key = "item:4304", kind = "item", itemID = 4304,
			name = "Thick Leather", shortName = "Thick Leather",
			buyCount = 20, ledgerAvgBuyPrice = 1000, ahPrice = 700, primaryPrice = 700, buyDeltaPct = -30.0,
			vol = 50, bestSellText = "Fri 19:00", bestBuyText = "Mon 06:00",
		},
	}
	local mockSum = {
		todaySalesCount = 1, todayProfit = 50000, rangeTotalProfit = 50000, rangeSalesCount = 1,
		bestSingleSale = { itemID = 10504, name = "Green Lens", qty = 1, profit = 50000, net = 200000, cogs = 150000, day = "2026-11-20" },
	}
	local stories5 = BModel.BuildHeadlines(mockStocks, mockSum, "7d", 1, 1, true, ECON)
	local byId5 = {}
	for _, s in ipairs(stories5) do byId5[s.id] = s end
	check(byId5["cost:recipe:12622"] and byId5["cost:recipe:12622"].cartName == "Thick Leather"
		and byId5["cost:recipe:12622"].targetName == "Green Lens",
		"UI-103: cost story sets cartName=topDriverName and targetName=stock.name")
	check(byId5["deal_buy:item:4304"] and byId5["deal_buy:item:4304"].cartName == "Thick Leather"
		and byId5["deal_buy:item:4304"].targetName == "Thick Leather",
		"UI-103: deal_buy story sets cartName and targetName to item name")
	check(byId5["sales:best"] and byId5["sales:best"].stockKey == "recipe:12622"
		and byId5["sales:best"].spellID == 12622 and byId5["sales:best"].targetName == "Green Lens",
		"UI-103: sales:best resolves stockKey='recipe:12622' against allStocks by itemID (got " .. tostring(byId5["sales:best"] and byId5["sales:best"].stockKey) .. ")")

	-- UI-103: BuildSnapshot/buildKpisAndTiming scopes bestSellText/bestBuyText strictly to selectedStock -> '--' when absent
	WL.Add({ kind = "item", itemID = 10504 })
	WL.Add({ kind = "item", itemID = 4304 })
	local origGetHM5 = ns.Pricing and ns.Pricing.GetItemHeatmap
	if ns.Pricing then
		ns.Pricing.GetItemHeatmap = function(id)
			if id == 4304 then
				return {
					bestSell = { dow = 5, hour = 19, avgPrice = 1200 },
					bestBuy = { dow = 1, hour = 6, avgPrice = 600 },
				}
			end
			return nil
		end
	end
	local snapHm5 = BModel.BuildSnapshot(ECON, "7d", "all", "item:10504", BASE_NOW, { priceBank = priceBank5 })
	if ns.Pricing then ns.Pricing.GetItemHeatmap = origGetHM5 end
	local tm5 = snapHm5 and snapHm5.timing or {}
	check(tm5.bestSellText == "--" and tm5.bestBuyText == "--" and tm5.snapshotActive == true,
		"UI-103: buildKpisAndTiming keeps bestSellText/bestBuyText='--' when selectedStock has no heatmap while preserving snapshotActive=true (sell="
		.. tostring(tm5.bestSellText) .. ", buy=" .. tostring(tm5.bestBuyText) .. ", active=" .. tostring(tm5.snapshotActive) .. ")")

	-- UI-102 + UI-103 + UI-104 live view checks
	local deepCalls5, cartCalls5 = {}, {}
	local host5 = CreateFrame("Frame", "MMTestBloombergP5Host", UIParent)
	host5:SetSize(1280, 720)
	host5:Show()
	local view5 = BUI.Create(host5, {
		getEconKey = function() return ECON end,
		getPriceBank = function() return priceBank5 end,
		getPlayerName = function() return "VeryLongGoblinTraderNameForBannerCheck" end,
		onOpenDeepAnalysis = function(spec) deepCalls5[#deepCalls5 + 1] = spec end,
		onAddToCart = function(id, qty, name) cartCalls5[#cartCalls5 + 1] = { id = id, qty = qty, name = name } end,
	})
	view5:Layout(1280, 720)
	view5:Show()
	view5:Refresh(true, BASE_NOW)
	local ctx5 = view5._ctx
	local st5 = view5:GetState()

	-- UI-102: rangeSeg widths 36/34/38/38 (matching Brief)
	local rBtns5 = ctx5.rangeSeg and ctx5.rangeSeg.buttons
	check(rBtns5 and rBtns5["24h"]:GetWidth() >= 36 and rBtns5["7d"]:GetWidth() >= 34
		and rBtns5["14d"]:GetWidth() >= 38 and rBtns5["30d"]:GetWidth() >= 38,
		"UI-102: Bloomberg rangeSeg buttons meet 36/34/38/38 minimum widths")
	local fhB5 = io.open(addonDir .. "UI_DashboardBloomberg.lua", "rb")
	local srcB5 = fhB5 and fhB5:read("*a") or ""
	if fhB5 then fhB5:close() end
	check(srcB5:find('{ key = "24h", label = "24h", width = 36 }', 1, true) ~= nil
		and srcB5:find('{ key = "7d",  label = "7d",  width = 34 }', 1, true) ~= nil
		and srcB5:find('{ key = "14d", label = "14d", width = 38 }', 1, true) ~= nil
		and srcB5:find('{ key = "30d", label = "30d", width = 38 }', 1, true) ~= nil,
		"UI-102: Bloomberg rangeSeg config matches Brief 36/34/38/38 widths")

	-- UI-103: news row:OnClick guards LeftButton, uses targetName for openDeep & cartName for Shift-click
	local row1 = ctx5.news.rows[1]
	row1._story = byId5["cost:recipe:12622"]
	row1:GetScript("OnClick")(row1, "RightButton")
	check(#deepCalls5 == 0, "UI-103: news row:OnClick ignores RightButton")
	row1:GetScript("OnClick")(row1, "LeftButton")
	check(#deepCalls5 == 1 and deepCalls5[1].name == "Green Lens",
		"UI-103: news row Left-click passes story.targetName ('Green Lens') to openDeep")
	local origShift5 = _G.IsShiftKeyDown
	_G.IsShiftKeyDown = function() return true end
	row1:GetScript("OnClick")(row1, "LeftButton")
	_G.IsShiftKeyDown = origShift5
	check(#cartCalls5 == 1 and cartCalls5[1].name == "Thick Leather",
		"UI-103: news row Shift-click passes story.cartName ('Thick Leather') to addToCart")

	-- UI-103: renderTiming & timing.panel OnEnter strictly scope to selectedStock ('--' when absent)
	st5.snap.timing.bestSellText = "Fri 19:00"
	st5.snap.timing.bestBuyText = "Mon 06:00"
	st5.selectedStock = mockStocks[1]
	BUI._Render.renderTiming(ctx5)
	local l1Txt5 = tostring(ctx5.timing.line1:GetText() or "")
	check(l1Txt5:find("Fri 19:00", 1, true) == nil and l1Txt5:find("--", 1, true) ~= nil,
		"UI-103: renderTiming shows '--' when selectedStock has no heatmap instead of unrelated timing fallback ('" .. l1Txt5 .. "')")
	local tt5 = {}
	local origGT5 = _G.GameTooltip
	_G.GameTooltip = {
		SetOwner = function() tt5 = {} end,
		ClearLines = function() tt5 = {} end,
		AddLine = function(_, t) tt5[#tt5 + 1] = tostring(t) end,
		AddDoubleLine = function(_, l, r) tt5[#tt5 + 1] = tostring(l) .. "=" .. tostring(r) end,
		Show = function() end,
		Hide = function() end,
	}
	ctx5.timing.panel:GetScript("OnEnter")(ctx5.timing.panel)
	local tmTip5 = table.concat(tt5, " | ")
	check(tmTip5:find("Best Sell=--", 1, true) ~= nil and tmTip5:find("Best Buy=--", 1, true) ~= nil,
		"UI-103: timing panel tooltip shows '--' when selectedStock has no heatmap (" .. tmTip5 .. ")")

	-- UI-104 (1): animateRailTransition keeps tile Button anchored at x=0 while translating tile._content
	local origAnimOff = _G.MerchantMasterDB and _G.MerchantMasterDB.disableAnimations
	if _G.MerchantMasterDB then _G.MerchantMasterDB.disableAnimations = false end
	st5.snap.stocks = mockStocks
	st5.snap.allStocks = mockStocks
	BUI._Render.renderRail(ctx5)
	local t1 = ctx5.rail.tiles[1]
	t1:Hide()
	BUI._Render.animateRailTransition(ctx5, 0)
	local _, _, _, tx1 = t1:GetPoint(1)
	local _, _, _, cx1 = t1._content:GetPoint(1)
	check(tx1 == 0 and (cx1 or 0) > 0,
		"UI-104: animateRailTransition keeps tile Button at x=0 while translating tile._content (tx=" .. tostring(tx1) .. ", cx=" .. tostring(cx1) .. ")")
	BUI._H.cancelRailAnim(ctx5)
	if _G.MerchantMasterDB then _G.MerchantMasterDB.disableAnimations = origAnimOff end

	-- UI-104 (2): tile:OnDoubleClick guards LeftButton
	st5.pinnedKey = nil
	t1._stock = mockStocks[2]
	t1:GetScript("OnDoubleClick")(t1, "RightButton")
	check(st5.pinnedKey == nil, "UI-104: tile:OnDoubleClick ignores RightButton")
	t1:GetScript("OnDoubleClick")(t1, "LeftButton")
	check(st5.pinnedKey == "item:4304", "UI-104: tile:OnDoubleClick pins stock on LeftButton")

	-- UI-104 (3): renderSpotlight & SelectStock sync selectedKey on fallback
	st5.snap.stocks = mockStocks
	st5.snap.allStocks = mockStocks
	st5.snap.selectedStock = nil
	st5.selectedKey = "item:999999"
	BUI._Render.renderSpotlight(ctx5)
	check(st5.selectedKey == mockStocks[1].key and st5.selectedKey == (st5.selectedStock and st5.selectedStock.key),
		"UI-104: renderSpotlight syncs selectedKey on fallback (got " .. tostring(st5.selectedKey) .. ")")
	st5.snap.selectedStock = nil
	view5:SelectStock("item:888888", false)
	check(st5.selectedKey == mockStocks[1].key and st5.selectedKey == (st5.selectedStock and st5.selectedStock.key),
		"UI-104: SelectStock syncs selectedKey on fallback (got " .. tostring(st5.selectedKey) .. ")")

	-- UI-104 (4): layoutBanner resets greetingFs:SetWidth(0) before measuring
	local gFs5 = ctx5.greetingFs
	local origGSetW5 = gFs5.SetWidth
	local sawResetZero5 = false
	gFs5.SetWidth = function(self, w)
		if w == 0 then sawResetZero5 = true end
		return origGSetW5(self, w)
	end
	BUI._Render.layoutBanner(ctx5, 1280, 32)
	gFs5.SetWidth = origGSetW5
	check(sawResetZero5, "UI-104: layoutBanner calls greetingFs:SetWidth(0) before measuring")

	-- UI-104 (5): row._modeSig includes skinKey and applyThemeView clears it
	BUI._Render.renderNews(ctx5)
	local sig5 = ctx5.news.rows[1]._modeSig
	check(type(sig5) == "string" and select(2, sig5:gsub(":", "")) >= 2,
		"UI-104: renderNews row._modeSig includes skinKey (got '" .. tostring(sig5) .. "')")
	BUI._Render.applyThemeView(ctx5, true)
	check(ctx5.news.rows[1]._modeSig == nil,
		"UI-104: applyThemeView clears row._modeSig")

	-- UI-104 (6): rail filter click calls SelectStock and populates Spotlight when selectedKey is nil
	st5.selectedKey = nil
	st5.selectedStock = nil
	ctx5.rail.filterBtns[1]:Click("LeftButton")
	check(st5.selectedKey == mockStocks[1].key and st5.selectedStock == mockStocks[1]
		and ctx5.spot.titleFs:GetText() == mockStocks[1].name,
		"UI-104: rail filter click calls SelectStock and populates Spotlight")

	-- UI-104 (7): showNewsTooltip gates click hint on clickable stories
	row1._story = { id = "tip:watchlist", title = "Tip", detail = "Detail" }
	BUI._Render.showNewsTooltip(ctx5, row1)
	local tipJoined5 = table.concat(tt5, " | ")
	check(tipJoined5:find("Left-click", 1, true) == nil and tipJoined5:find("Shift-click", 1, true) == nil,
		"UI-104: showNewsTooltip omits click hint on non-clickable tip row (" .. tipJoined5 .. ")")

	-- UI-104 (8): formatHeadlineTitle routes single-line headlines including tip:* through fitTextToWidth
	local tipFit = BUI._H.formatHeadlineTitle({ id = "tip:watchlist" }, 110, 6.2, row1.titleFs)
	check(tostring(tipFit):sub(-3) == "...",
		"UI-104: formatHeadlineTitle truncates tip:* via fitTextToWidth at narrow width (got '" .. tostring(tipFit) .. "')")

	_G.GameTooltip = origGT5
	view5:Hide()
	host5:Hide()
	restoreMarketHooks()
end

print("PASS dashboard_bloomberg: " .. tostring(hostEnv.assertions()) .. " assertions, 0 failures")
