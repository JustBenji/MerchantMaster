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
	check(snap.slides[3].id == "profit" and snap.slides[3].isBarChart == true, "Slide 3 is profit bar chart")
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

	-- MOST ACTIVE ordering: strictly descending by activityScore (Thick Leather 400 > Green Lens 253 > GAE 20)
	check(#snapAll.mostActive >= 3, "mostActive has at least 3 stocks")
	check(snapAll.mostActive[1].key == "item:4304" and snapAll.mostActive[1].activityScore == 400,
		"MOST ACTIVE #1 is Thick Leather (400 activity)")
	check(snapAll.mostActive[2].key == "recipe:12622" and snapAll.mostActive[2].activityScore == 253,
		"MOST ACTIVE #2 is Green Lens (250 crafts + 3 sales = 253 activity)")
	for i = 2, #snapAll.mostActive do
		check((snapAll.mostActive[i - 1].activityScore or 0) >= (snapAll.mostActive[i].activityScore or 0),
			"mostActive sorted descending at index " .. i)
	end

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

		view:SetChartStyle("candles")
		view:Refresh(false, BASE_NOW)
		local stageCandleLines = verifyPanelLines(view.stagePanel, "StageCandles")
		local spotCandleLines = verifyPanelLines(view.spotlightPanel, "SpotlightCandles")
		check(stageCandleLines >= 5, "Stage Candles mode rendered >= 5 verified 4-arg line segments (got " .. tostring(stageCandleLines) .. ")")
		check(spotCandleLines >= 5, "Spotlight Candles mode rendered >= 5 verified 4-arg line segments (got " .. tostring(spotCandleLines) .. ")")
		check(view.spotlightPanel and tostring(view.GetState and view:GetState().chartStyle) == "candles", "Chart style defaults/sets cleanly to candles")

		view:SetChartStyle("line")
		view:Refresh(false, BASE_NOW)
		local stageLines = verifyPanelLines(view.stagePanel, "StageLine")
		local spotLines = verifyPanelLines(view.spotlightPanel, "SpotlightLine")
		local railLines = verifyPanelLines(view.railPanel, "Rail")
		check(stageLines >= 5, "Stage Line mode rendered >= 5 verified 4-arg line segments (got " .. tostring(stageLines) .. ")")
		check(spotLines >= 5, "Spotlight Line mode rendered >= 5 verified 4-arg line segments (got " .. tostring(spotLines) .. ")")
		check(railLines >= 5, "Right Rail rendered >= 5 verified 4-arg line segments (got " .. tostring(railLines) .. ")")
		view:SetChartStyle("candles")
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
		"spotlightPanel", "activePanel", "timingPanel", "railPanel",
	}
	local bannerSubKeys = { "bloomBadge", "greeting", "metaPill", "rangeSeg", "modeSeg" }

	for _, vp in ipairs(viewports) do
		view:Layout(vp.w, vp.h)
		local g = view._geometry
		check(type(g) == "table", vp.label .. " exposes view._geometry")
		check(g.W == vp.w and g.H == vp.h, vp.label .. " records exact viewport W/H")
		check(g.col1W + g.col2W + g.col3W + 2 * g.gap == vp.w,
			vp.label .. " 3 columns + gaps equal exact viewport width")
		check(g.timH >= 68, vp.label .. " timingPanel height >= 68 (got " .. tostring(g.timH) .. ")")

		-- All 7 panels fit inside [0, W] x [0, H]
		for _, pk in ipairs(panelKeys) do
			local r = g[pk]
			check(type(r) == "table" and r.w > 0 and r.h > 0, vp.label .. " " .. pk .. " has positive size")
			check(r.x >= 0 and r.y >= 0 and (r.x + r.w) <= vp.w + 0.5 and (r.y + r.h) <= vp.h + 0.5,
				string.format("%s %s fits viewport (x=%s y=%s w=%s h=%s vs %dx%d)",
					vp.label, pk, tostring(r.x), tostring(r.y), tostring(r.w), tostring(r.h), vp.w, vp.h))
		end

		-- Pairwise non-overlap between all 7 top-level panels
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
	local _, _, _, startX, _ = rp.tiles[1]:GetPoint(1)
	check(rp.tiles[1]._stock and rp.tiles[1]._stock.key == page2FirstKey,
		"Out OnFinished rebinds tile 1 to fresh Page 2 stock")
	check(startX == slideDist and rp.tiles[1]:GetAlpha() == 0,
		"Tile 1 stages off right edge (+dx, alpha=0) before sliding in left")
	check(rp.tiles[1]._inAg:IsPlaying() == true and rp.tiles[1]._inTr._offsetX == -slideDist,
		"Tile 1 starts slide-in animation to the left (-dx)")

	-- Finishing in-animation lands cleanly at x=0, alpha=1
	rp.tiles[1]._inAg:_Finish()
	local _, _, _, landX, _ = rp.tiles[1]:GetPoint(1)
	check(landX == 0 and rp.tiles[1]:GetAlpha() == 1 and not rp.tiles[1]._inAg:IsPlaying(),
		"In OnFinished settles tile 1 back at x=0, alpha=1")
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
		local sp = ctx2.spot
		check(sp.hiFs:GetWidth() > 52 and sp.loFs:GetWidth() > 52,
			"UIUX-34: Wide fixed_4g+icons currency expands Spotlight hiFs/loFs width beyond 52px (got " .. tostring(sp.hiFs:GetWidth()) .. ")")
		local _, _, _, xEndOff = sp.xEndFs:GetPoint(1)
		check(xEndOff and xEndOff < -60,
			"UIUX-34: Spotlight xEndFs shifts left to -(padR+2) for wide currency axis (got " .. tostring(xEndOff) .. ")")

		-- UIUX-35: Narrow Most Active caps priceFs, shrinks deltaFs to 48px, collapses zero-count countFs to 1px
		local ap = ctx2.active
		local row1 = ap and ap.rows and ap.rows[1]
		check(row1 and row1:IsShown() and row1.deltaFs:GetWidth() == 48 and row1.priceFs:GetWidth() <= 64,
			"UIUX-35: Narrow Most Active shrinks deltaFs to 48px and caps priceFs cleanly")
		if st2.snap and st2.snap.mostActive and st2.snap.mostActive[1] then
			local prevAct = st2.snap.mostActive[1].activityScore
			st2.snap.mostActive[1].activityScore = 0
			BUI._Render.renderActive(ctx2)
			check(row1.countFs:GetWidth() == 1 and row1.countFs:GetText() == "",
				"UIUX-35: Most Active collapses countFs to 1px when activityScore == 0")
			st2.snap.mostActive[1].activityScore = 12
			BUI._Render.renderActive(ctx2)
			check(row1.countFs:GetWidth() == 24 and row1.countFs:GetText() == "x12",
				"UIUX-35: Most Active sizes countFs to 24px when activityScore > 0")
			st2.snap.mostActive[1].activityScore = prevAct
		end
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
	check(gradCalls == 15 and ccCalls == 2,
		"Wave 1 Bloomberg: applyVerticalGradient reuses 2 CreateColor objects (gradCalls="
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
	verifyBloombergTip(ctxW1.spot.styleChip, "spot.styleChip")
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
		ns.ResolveEconKey = function() return "Hardcore-Alliance" end
		check(BUI._H.resolveEconKey(nil) == "Hardcore-Alliance" and BUI._H.resolveEconKey("Normal-Horde") == "Normal-Horde",
			"R3 #20 Bloomberg: H.resolveEconKey delegates to ns.ResolveEconKey with override precedence")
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
		local dRailBackA = getTexAlpha(viewR1.railPanel._darkBackdrop)
		check(viewR1.stagePanel._darkBackdrop:IsShown() and dStageBackA and dStageBackA >= 0.50 and dStageBackA <= 0.72,
			"Round 1 GoblinTV Dark: stagePanel _darkBackdrop smoked glass range (" .. tostring(dStageBackA) .. ")")
		check(viewR1.railPanel._darkBackdrop:IsShown() and dRailBackA and dRailBackA >= 0.48 and dRailBackA <= 0.70,
			"Round 1 GoblinTV Dark: railPanel _darkBackdrop smoked glass range (" .. tostring(dRailBackA) .. ")")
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
		local pwDarkA = getTexAlpha(ctxR1.stage.plotWell.bg)
		check(pwDarkA and pwDarkA < 0.58,
			"Round 1 GoblinTV Dark: stage plotWell.bg translucent (" .. tostring(pwDarkA) .. ")")
		local firstTile = ctxR1.rail.tiles[1]
		check(firstTile and firstTile.plateBg and firstTile.plateBg:IsShown(),
			"Round 1 GoblinTV Dark: rail tile.plateBg shown")
		local nr, ng, nb = firstTile.nameFs:GetTextColor()
		check(nr > 0.90 and ng > 0.55 and nb < 0.35,
			"Round 1 GoblinTV Dark: rail tile.nameFs warm amber tint")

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
		check(viewR1.stagePanel._darkBackdrop:IsShown() and lStageBackA and lStageBackA >= 0.80 and lStageBackA <= 0.92,
			"Round 1 GoblinTV Light: stagePanel _darkBackdrop frosted glass range (" .. tostring(lStageBackA) .. ")")
		check(viewR1.railPanel._darkBackdrop:IsShown() and lRailBackA and lRailBackA >= 0.74 and lRailBackA <= 0.88,
			"Round 1 GoblinTV Light: railPanel _darkBackdrop frosted glass range (" .. tostring(lRailBackA) .. ")")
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
	check(viewR2B.activePanel._hdrTint:GetHeight() <= 25, "Round 2 GoblinTV: activePanel _hdrTint height <= 25")
	check(viewR2B.timingPanel._hdrTint:GetHeight() == 24, "Round 2 GoblinTV: timingPanel _hdrTint height == 24")
	check(viewR2B.railPanel._hdrTint:GetHeight() <= 28, "Round 2 GoblinTV: railPanel _hdrTint height <= 28")

	local _, _, _, fbX, fbY = ctxR2B.rail.filterBar:GetPoint(1)
	check(fbY == -6 and ctxR2B.rail.filterBar:GetHeight() == 22,
		"Round 2 GoblinTV: rail filterBar shifted to y=-6, height=22 (got y=" .. tostring(fbY) .. ")")

	local tile1 = ctxR2B.rail.tiles[1]
	check(tile1 and tile1.selBg == nil, "Round 2 GoblinTV: dead tile.selBg removed")
	local _, _, _, sbX, sbY = tile1.selBar:GetPoint(1)
	check(sbX == 2 and sbY == -2, "Round 2 GoblinTV: tile.selBar anchored flush inside plateBg at x=2, y=-2 (got x=" .. tostring(sbX) .. ")")

	-- Light mode checks (currently in light mode from (a)): dark ink hover + WCAG AA tile.nameFs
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
		check(nr <= 0.60 and ng <= 0.25 and nb <= 0.05,
			string.format("Round 2 GoblinTV Light: tile.nameFs WCAG AA burnt amber (r=%.2f, g=%.2f, b=%.2f)", nr, ng, nb))
	end

	-- (c) Pre-allocated pool sizes + STRICT 0 frame & 0 region allocations across full Line + 4 slides + themes + Candles tour
	check(#ctxR2B.stage.areaPool == 160 and #ctxR2B.stage.glowPool == 160
		and #ctxR2B.stage.linePool == 160 and #ctxR2B.stage.line2Pool == 160,
		"Round 2 GoblinTV: stage pre-allocates 160 area/glow/line/line2 pools")
	check(#ctxR2B.spot.areaPool == 100 and #ctxR2B.spot.glowPool == 100 and #ctxR2B.spot.linePool == 100,
		"Round 2 GoblinTV: spotlight pre-allocates 100 area/glow/line pools")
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
	verifyContiguousAreaPool(ctxR2B.spot.areaPool, "Round 2 Spotlight")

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
			local spotLeg = tostring(ctxR3.spot.legendFs:GetText() or "")
			check(stageLeg:find("8f3800", 1, true) ~= nil and stageLeg:find("b85c04", 1, true) == nil,
				"Round 3 P2 Hygiene Light: stage legend uses 8f3800 and not b85c04 (" .. stageLeg .. ")")
			check(spotLeg:find("8f3800", 1, true) ~= nil and spotLeg:find("b85c04", 1, true) == nil,
				"Round 3 P2 Hygiene Light: spotlight legend uses 8f3800 and not b85c04 (" .. spotLeg .. ")")
			sl1.refValue = prevRef
		end
	end

	-- (2) Distinct Translucent Ticker Cards + Warm Amber-Bronze Bottom Spotlight
	local function verifyTileCard(tile, label, isLightMode)
		check(tile.sep == nil, label .. ": dead tile.sep deleted")
		check(type(tile.edges) == "table" and #tile.edges == 4, label .. ": tile.edges pre-allocates 4 perimeter hairlines")
		for idx = 1, 4 do
			local e = tile.edges[idx]
			local thick = (idx <= 2) and e:GetHeight() or e:GetWidth()
			check(e and e:IsShown() and thick == 1,
				label .. ": tile.edges[" .. idx .. "] shown crisp 1px")
		end
		local gGrad = tile.glowBg and tile.glowBg._lastGradient
		check(tile.glowBg and tile.glowBg:IsShown() and gGrad and gGrad.orient == "VERTICAL" and gGrad.bot and gGrad.top,
			label .. ": tile.glowBg shown with VERTICAL gradient")
		if isLightMode then
			check(gGrad.bot.a <= 0.18 and gGrad.top.a == 0,
				string.format("%s: Light glowBg bot.a<=0.18 & top.a==0 (bot=%.2f, top=%.2f)", label, gGrad.bot.a, gGrad.top.a))
		else
			check(gGrad.bot.a >= 0.24 and gGrad.top.a == 0,
				string.format("%s: Dark/Baron glowBg bot.a>=0.24 & top.a==0 (bot=%.2f, top=%.2f)", label, gGrad.bot.a, gGrad.top.a))
		end
		local _, _, _, sbX, sbY = tile.selBar:GetPoint(1)
		check(sbX == 2 and sbY == -2, label .. ": tile.selBar remains anchored at (2, -2)")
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

	-- (3) Two-Phase Split Sparkline (White -> Green/Red) + Vertical Dashed Session Divider + 0 runtime allocs
	do
		-- Inject a multi-point series crossing baseline on the right half so both emerald and crimson right-half strokes render
		local origPts = tile1._stock and tile1._stock.points
		local origBase = tile1._stock and tile1._stock.baseline
		if tile1._stock then
			tile1._stock.baseline = 50000
			tile1._stock.points = {
				{ value = 42000 }, { value = 45000 }, { value = 48000 }, { value = 51000 },
				{ value = 49000 }, { value = 53000 }, { value = 56000 }, { value = 62000 },
				{ value = 58000 }, { value = 44000 }, { value = 39000 }, { value = 55000 },
			}
			BUI._Render.renderRail(ctxR3)
		end

		local bw = math.max(140, ctxR3.rail.body:GetWidth() or 200)
		local sw = math.max(60, bw - 23)
		local splitX = math.floor(sw * 0.52)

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
		check(shownVDiv == 6, "Round 3 Sparkline: all 6 vDivDots shown (got " .. tostring(shownVDiv) .. ")")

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
			"Round 3 Sparkline Dark: prior-session left half renders crisp white segments (got " .. tostring(whiteLeftCount) .. ")")
		check(dirRightGreen >= 1 and dirRightRed >= 1,
			"Round 3 Sparkline Dark: right half renders directional emerald & crimson segments (green="
			.. tostring(dirRightGreen) .. ", red=" .. tostring(dirRightRed) .. ")")

		if tile1._stock then
			tile1._stock.points = origPts
			tile1._stock.baseline = origBase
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

		-- Mode switch: 1 theme repaint, 0 redundant timeFs:SetText
		fontCalls, gradCalls, brandTextCalls, timeTextCalls = 0, 0, 0, 0
		if Theme and Theme.SetMode then
			Theme.SetMode("light", false)
			viewR4:ApplyTheme()
			check(brandTextCalls == 1 and gradCalls >= 1 and fontCalls >= 2 and timeTextCalls == 0,
				string.format("Round 4 P2-1 Footer Cache: mode switch repaints theme once with 0 clock churn (brand=%d grad=%d font=%d time=%d)",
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

		-- P2-4: MAX_RAIL_TILES == 10, tall viewports fill 10 tiles with tileH <= 96 & no footer overlap
		check(#ctxR4.rail.tiles == 10, "Round 4 P2-4 Rail: MAX_RAIL_TILES == 10 (got " .. tostring(#ctxR4.rail.tiles) .. ")")
		for _, vp in ipairs({ { w = 1920, h = 1080, label = "1920x1080" }, { w = 2252, h = 1298, label = "2252x1298" } }) do
			viewR4:Layout(vp.w, vp.h)
			viewR4:Refresh(false)
			local g = viewR4._geometry
			local shownTiles = 0
			for i = 1, #ctxR4.rail.tiles do
				if ctxR4.rail.tiles[i]:IsShown() then shownTiles = shownTiles + 1 end
			end
			local th = ctxR4.rail.tiles[1]:GetHeight()
			check(stR4.visibleRailTiles == 10 and shownTiles == 10,
				"Round 4 P2-4 " .. vp.label .. ": visibleRailTiles==10 & 10 tiles shown (vis=" .. tostring(stR4.visibleRailTiles) .. ", shown=" .. tostring(shownTiles) .. ")")
			check(th >= 90 and th <= 96,
				"Round 4 P2-4 " .. vp.label .. ": tall viewport tileH in 90..96 (got " .. tostring(th) .. ")")
			check(not rectsOverlap(g.railBody, g.railFooter),
				"Round 4 P2-4 " .. vp.label .. ": railBody does not overlap railFooter")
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
		check(yL1W == -38 and yCW == -62 and ptL2W and ptL2W[1] == "BOTTOMLEFT" and ptL2W[5] == 12,
			string.format("Round 4 Timing Wide (1440x820, Spacious): non-overlapping vertical rhythm (-38/-62/BOTTOMLEFT +12, got %s/%s/%s %s)",
				tostring(yL1W), tostring(yCW), tostring(ptL2W and ptL2W[1]), tostring(ptL2W and ptL2W[5])))

		-- Compact 960x540 (timH=83 in [78, 94))
		viewR4:Layout(960, 540)
		local l1Comp = tostring(tp.line1:GetText() or "")
		check(l1Comp:find("Sell:", 1, true) ~= nil and l1Comp:find("|", 1, true) ~= nil and l1Comp:find("Buy:", 1, true) ~= nil,
			"Round 4 Timing Compact (960x540): line1 renders compact 'Sell: ... | Buy: ...' (" .. l1Comp .. ")")
		local ptL2C = tp.line2._points and tp.line2._points[1]
		local _, _, _, _, yL1C = tp.line1:GetPoint(1)
		local _, _, _, _, yCC = tp.calloutFs:GetPoint(1)
		check(not tp.hdrSep:IsShown() and tp.calloutFs:IsShown() and yL1C == -29 and yCC == -45
			and ptL2C and ptL2C[1] == "BOTTOMLEFT" and ptL2C[5] == 6,
			"Round 4 Timing Compact (960x540, timH=83): hides hdrSep, keeps calloutFs at -45 & line2 at BOTTOMLEFT +6")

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
			local ar, ag, ab = ctxR4.active.titleFs:GetTextColor()
			check(isBurntAmberAA(ar, ag, ab),
				string.format("Round 4 Light WCAG AA: active.titleFs uses #8F3800 (%.3f, %.3f, %.3f)", ar, ag, ab))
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

		-- Compact (960x540 timH=83)
		viewR5:Layout(960, 540)
		local _, _, _, _, yL1C = tp.line1:GetPoint(1)
		local _, _, _, _, yCC = tp.calloutFs:GetPoint(1)
		local ptL2C = tp.line2._points and tp.line2._points[1]
		check(not tp.hdrSep:IsShown() and tp.calloutFs:IsShown() and yL1C == -29 and yCC == -45
			and ptL2C and ptL2C[1] == "BOTTOMLEFT" and ptL2C[5] == 6,
			"Round 5 P2-3 Timing Tier Compact (960x540 timH=83): hdrSep hidden, -29/-45/BOTTOMLEFT +6")

		-- Standard (1280x720 timH=114)
		viewR5:Layout(1280, 720)
		local _, _, _, _, yL1S = tp.line1:GetPoint(1)
		local _, _, _, _, yCS = tp.calloutFs:GetPoint(1)
		local _, _, _, _, yL2S = tp.line2:GetPoint(1)
		local _, l1SzS = tp.line1:GetFont()
		local _, cSzS = tp.calloutFs:GetFont()
		check(tp.hdrSep:IsShown() and tp.calloutFs:IsShown() and l1SzS == 11 and cSzS == 12
			and yL1S == -34 and yCS == -52 and yL2S == -70,
			string.format("Round 5 P2-3 Timing Tier Standard (1280x720 timH=%s): -34/-52/-70, 11/12pt", tostring(tp.panel:GetHeight())))

		-- Spacious (1440x820 timH=131, 1920x1080 timH=174, 2252x1298 timH=211)
		for _, vp in ipairs({ { w = 1440, h = 820 }, { w = 1920, h = 1080 }, { w = 2252, h = 1298 } }) do
			viewR5:Layout(vp.w, vp.h)
			local _, _, _, _, yL1Sp = tp.line1:GetPoint(1)
			local _, _, _, _, yCSp = tp.calloutFs:GetPoint(1)
			local ptL2Sp = tp.line2._points and tp.line2._points[1]
			local _, l1SzSp = tp.line1:GetFont()
			local _, cSzSp = tp.calloutFs:GetFont()
			check(tp.hdrSep:IsShown() and tp.calloutFs:IsShown() and l1SzSp == 12 and cSzSp == 13
				and yL1Sp == -38 and yCSp == -62 and ptL2Sp and ptL2Sp[1] == "BOTTOMLEFT" and ptL2Sp[5] == 12,
				string.format("Round 5 P2-3 Timing Tier Spacious (%dx%d timH=%s): -38/-62/BOTTOMLEFT +12, 12/13pt",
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
			check(capCalls == 3 and fontCalls == 2 and txtCalls == 0,
				string.format("Round 5 P2-3 Timing _layoutSig Cache: theme switch repaints layout once with 0 line1 text churn (cap=%d font=%d txt=%d)",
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
			check(ctxR5.spot.emptyFs:IsShown() and ctxR5.spot.titleFs:GetText() == "Market Spotlight" and ctxR5.spot.priceFs:GetText() == "--",
				"Round 5 Empty 6-Card (" .. th.name .. "): Spotlight emptyFs, title & '--'")
			check(ctxR5.active.emptyFs:IsShown(),
				"Round 5 Empty 6-Card (" .. th.name .. "): Most Active emptyFs shown")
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

print("PASS dashboard_bloomberg: " .. tostring(hostEnv.assertions()) .. " assertions, 0 failures")
