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

	-- (i) PaintCard hides _surface on custom skin & ApplyTheme re-themes metaPill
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
		local fPiece = viewW1.stagePanel._surface and viewW1.stagePanel._surface.fill
			and viewW1.stagePanel._surface.fill.pieces and viewW1.stagePanel._surface.fill.pieces[1]
		check(fPiece ~= nil and not fPiece:IsShown(), "Wave 1 Bloomberg: PaintCard hides _surface on custom Warcraft skin")
		check(metaVariantCalls >= 1, "Wave 1 Bloomberg: ApplyTheme re-themes metaPill")
		Theme.SetSkin("standard")
		viewW1:ApplyTheme()
		check(fPiece ~= nil and fPiece:IsShown(), "Wave 1 Bloomberg: PaintCard restores _surface on standard skin")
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

print("PASS dashboard_bloomberg: " .. tostring(hostEnv.assertions()) .. " assertions, 0 failures")
