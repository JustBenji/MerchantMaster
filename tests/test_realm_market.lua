-- Verification suite for 5-view Realm Market dashboard, MACRO snapshot ingest,
-- Analytics.Chart bands/crosshairs, live AH fallback, and Deep Analysis macro strip.
local testsDir = (debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./"
local ns, _, hostEnv = dofile(testsDir .. "host_fixture.lua")
local check = hostEnv.check
local addonDir = hostEnv.addonDir

if not ns.RealmMarketModel then
	local chunk, err = loadfile(addonDir .. "RealmMarketModel.lua")
	assert(chunk, "load RealmMarketModel.lua failed: " .. tostring(err))
	chunk("MerchantMaster", ns)
end
if not ns.RealmMarketUI then
	local chunk, err = loadfile(addonDir .. "UI_RealmMarket.lua")
	assert(chunk, "load UI_RealmMarket.lua failed: " .. tostring(err))
	chunk("MerchantMaster", ns)
end

local app = ns.app
local Pricing = ns.Pricing
local Model = ns.RealmMarketModel
local RMUI = ns.RealmMarketUI
local Chart = ns.Analytics and ns.Analytics.Chart
local Theme = ns.Theme

local MOCK_ITEM_CLS = {
	[1728] = { 2, 7 },
	[12640] = { 4, 4 },
	[22829] = { 0, 1 },
	[21841] = { 1, 0 },
	[22786] = { 7, 9 },
	[23424] = { 7, 7 },
	[18562] = { 7, 6 },
	[22445] = { 7, 12 },
	[6217] = { 7, 12 },
	[999999] = { 15, 0 },
}
local origCInst = _G.C_Item and _G.C_Item.GetItemInfoInstant
local origGInst = _G.GetItemInfoInstant
_G.C_Item = _G.C_Item or {}
_G.C_Item.GetItemInfoInstant = function(spec)
	local n = tonumber(spec)
	if n and MOCK_ITEM_CLS[n] then
		local pair = MOCK_ITEM_CLS[n]
		return n, "Trade Goods", "Herb", "", 134400, pair[1], pair[2]
	end
	if type(origCInst) == "function" then return origCInst(spec) end
	if type(origGInst) == "function" then return origGInst(spec) end
	return nil
end
_G.GetItemInfoInstant = _G.C_Item.GetItemInfoInstant

check(type(Pricing) == "table" and type(Pricing.GetItemSegmentKey) == "function", "Pricing.GetItemSegmentKey exported")
check(type(Model) == "table", "RealmMarketModel loaded")
check(type(RMUI) == "table" and type(RMUI.Create) == "function", "RealmMarketUI.Create loaded")
check(type(Chart) == "table", "Analytics.Chart loaded")

-- 1. Segment mapping checks (all 7 segments + overrides)
check(Pricing.GetItemSegmentKey(1728, 2, 7) == "equipment", "Weapon maps to equipment")
check(Pricing.GetItemSegmentKey(12640, 4, 4) == "equipment", "Armor maps to equipment")
check(Pricing.GetItemSegmentKey(22829, 0, 1) == "consumables", "Elixir maps to consumables")
check(Pricing.GetItemSegmentKey(21841, 1, 0) == "bags", "Bag maps to bags")
check(Pricing.GetItemSegmentKey(22786, 7, 9) == "herbs", "Herb maps to herbs")
check(Pricing.GetItemSegmentKey(23424, 7, 7) == "ores", "Ore maps to ores")
check(Pricing.GetItemSegmentKey(18562, 7, 6) == "ores", "Dark Iron Bar override maps to ores")
check(Pricing.GetItemSegmentKey(22445, 7, 12) == "enchanting", "Arcane Dust maps to enchanting")
check(Pricing.GetItemSegmentKey(6217, 7, 12) == "all", "Enchanting rod excluded to all fallback")
check(Pricing.GetItemSegmentKey(999999, 15, 0) == "all", "Other item class falls back to all")

-- 2. Ingest META + MACRO & test sandbox isolation + scaling
local econ = "Normal-Horde"
local baseTs = 1796200000
local tsArr = {}
local nPts = 48
for i = 1, nPts do
	tsArr[i] = tostring(baseTs + (i - 1) * 3600)
end

local function makeSegPayload(baseIdx10, baseLots, isHerb)
	local idx, bLo, bHi, lots, lLo, lHi, vel, newQ, sold, canc, exp, act, mood, mov =
		{}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}
	for i = 1, nPts do
		local vIdx = baseIdx10 + ((i == 10 and isHerb) and -180 or (i == 25 and isHerb and 220 or (i % 7) * 10))
		local lVal = baseLots + ((i == 10 and isHerb) and 800 or (i == 25 and isHerb and -600 or (i % 5) * 40))
		idx[i] = tostring(vIdx)
		bLo[i] = tostring(baseIdx10 - 60)
		bHi[i] = tostring(baseIdx10 + 60)
		lots[i] = tostring(lVal)
		lLo[i] = tostring(baseLots - 120)
		lHi[i] = tostring(baseLots + 120)
		vel[i] = tostring(80 + (i % 12) * 5)
		newQ[i] = tostring(100 + i)
		sold[i] = tostring(70 + (i % 10) * 6)
		canc[i] = tostring(15 + (i % 4))
		exp[i] = tostring(20 + (i % 3))
		act[i] = tostring(205 + i)
		mood[i] = tostring((i % 2 == 0) and 250 or -300)
		mov[i] = tostring(42)
	end
	return string.format(
		"{cur={idx10=%d,pZH100=85,pZ7100=120,pReg=\"Elevated\",lots=%d,sZH100=-40,sZ7100=-60,sReg=\"Thin\",vel=142,vZH100=55,vReg=\"Busy\",act=310,aZH100=40,aReg=\"Active\",mood1000=450,mLbl=\"Seller's Market\",mov=42},"
		.. "idx10={%s},bLo10={%s},bHi10={%s},lots={%s},lLo={%s},lHi={%s},vel={%s},newQ={%s},sold={%s},canc={%s},exp={%s},act={%s},mood1000={%s},mov={%s}}",
		baseIdx10 + 40, baseLots,
		table.concat(idx, ","), table.concat(bLo, ","), table.concat(bHi, ","),
		table.concat(lots, ","), table.concat(lLo, ","), table.concat(lHi, ","),
		table.concat(vel, ","), table.concat(newQ, ","), table.concat(sold, ","),
		table.concat(canc, ","), table.concat(exp, ","), table.concat(act, ","),
		table.concat(mood, ","), table.concat(mov, ",")
	)
end

ns.IngestSnapshotData("META", econ, "v=3,updatedAt=" .. tostring(tsArr[nPts]) .. ",itemCount=500,heatmapCount=100,source=Test")
local macroBody = "return {v=4,updatedAt=" .. tostring(tsArr[nPts]) .. ",latestTs=" .. tostring(tsArr[nPts])
	.. ",windowDays=30,ts={" .. table.concat(tsArr, ",") .. "},"
	.. "segs={\"all\",\"equipment\",\"consumables\",\"bags\",\"herbs\",\"ores\",\"enchanting\"},"
	.. "d={all=" .. makeSegPayload(1000, 3200, false)
	.. ",equipment=" .. makeSegPayload(1030, 900, false)
	.. ",consumables=" .. makeSegPayload(1060, 2200, false)
	.. ",bags=" .. makeSegPayload(980, 410, false)
	.. ",herbs=" .. makeSegPayload(1042, 2140, true)
	.. ",ores=" .. makeSegPayload(1015, 1800, false)
	.. ",enchanting=" .. makeSegPayload(995, 1300, false)
	.. "}}"

ns.IngestSnapshotData("MACRO", econ, macroBody)
Model.InvalidateCache()

local slHerbs7d = Model.GetSlice("herbs", "7d", econ)
check(slHerbs7d.hasData and not slHerbs7d.isFallback, "Herbs 7d slice uses parsed MACRO payload")
check(#slHerbs7d.points == nPts, "Herbs 7d slice returns all 48h points, got " .. tostring(#slHerbs7d.points))
check(math.abs(slHerbs7d.cur.idx - 108.2) < 0.05, "Cur idx10 scaled /10 properly: " .. tostring(slHerbs7d.cur.idx))
check(math.abs(slHerbs7d.cur.pZ7 - 1.2) < 0.01, "Cur pZ7 scaled /100 properly")
check(math.abs(slHerbs7d.cur.mood - 0.45) < 0.01, "Cur mood scaled /1000 properly")

local buyFound, sellFound = false, false
for _, z in ipairs(slHerbs7d.zones) do
	if z.index == 10 and z.kind == "buy" then buyFound = true end
	if z.index == 25 and z.kind == "sell" then sellFound = true end
end
check(buyFound and sellFound, "Buy (idx 10) and Sell (idx 25) regime zones flagged automatically")

local sl24 = Model.GetSlice("herbs", "24h", econ)
check(#sl24.points == 24, "24h zoom slices trailing 24h window (24 strict hourly points), got " .. tostring(#sl24.points))

local cyc = Model.GetHourlyCycleProfile("herbs", econ)
check(#cyc == 24, "24h intraday cycle profile produces 24 hour buckets")

local cmp = Model.GetCompareRows("7d", econ)
check(#cmp == 7, "Compare table returns all 7 segments")
check(math.abs(cmp[1].normPoints[1].value - 100.0) < 0.01, "Compare series normalized to 100 at window start")

local daSum = Model.GetDeepAnalysisMacroSummary(22786, econ)
check(daSum.hasData and daSum.segKey == "herbs", "Deep Analysis summary resolves Herb item to herbs segment in O(1)")

-- Sandbox verification: malicious global write inside MACRO fails cleanly under setfenv({}, ...)
_G.__MM_SANDBOX_CANARY = nil
ns.IngestSnapshotData("MACRO", econ, "__MM_SANDBOX_CANARY = true; return {v=3,ts={1},d={all={cur={idx10=1000}}}}")
Model.InvalidateCache()
local parsedSanity = Model.GetData(econ)
check(_G.__MM_SANDBOX_CANARY == nil, "MACRO parser sandbox prevents _G mutation")
-- Restore clean macro
ns.IngestSnapshotData("CLEARED", econ, "1")
ns.IngestSnapshotData("META", econ, "v=3,updatedAt=" .. tostring(tsArr[nPts]) .. ",itemCount=500,heatmapCount=100,source=Test")
ns.IngestSnapshotData("MACRO", econ, macroBody)
Model.InvalidateCache()

-- 3. UI_RealmMarket creation, 5 view switches, 7 segments, 3 zooms, synced crosshair, theme switch
app.panel:Show()
app.setTab("realm_market")
local rmView = app.ui and app.ui.realmMarketView
check(rmView ~= nil and rmView:IsShown(), "Realm Market tab lazily creates and shows UI_RealmMarket")

-- Legend & colored tooltip audit across all 5 views
check(type(Chart.TooltipSwatch) == "function", "Analytics.Chart.TooltipSwatch helper exported")
local sampleSwatch = Chart.TooltipSwatch({ 0.2, 0.8, 0.4, 1.0 })
check(type(sampleSwatch) == "string" and sampleSwatch:find("WHITE8x8:8:8:0:0:8:8:0:8:0:8:51:204:102", 1, true) ~= nil,
	"TooltipSwatch generates exact RGB micro-swatch string")

local tipSpy = { rows = {} }
local origAddDouble = _G.GameTooltip and _G.GameTooltip.AddDoubleLine
local function withTooltipSpy(fn)
	tipSpy.rows = {}
	if _G.GameTooltip and origAddDouble then
		_G.GameTooltip.AddDoubleLine = function(self, l, r, lr, lg, lb, rr, rg, rb)
			tipSpy.rows[#tipSpy.rows + 1] = { l = l, r = r, lr = lr, lg = lg, lb = lb, rr = rr, rg = rg, rb = rb }
			return origAddDouble(self, l, r, lr, lg, lb, rr, rg, rb)
		end
	end
	local ok, err = pcall(fn)
	if _G.GameTooltip and origAddDouble then
		_G.GameTooltip.AddDoubleLine = origAddDouble
	end
	if not ok then error(err, 0) end
end

local function assertChartHasLegendAndColoredTooltip(chartObj, label)
	check(chartObj._hasLegend == true and type(chartObj._legendItems) == "table" and #chartObj._legendItems > 0,
		label .. " populates legend items")
	local visCount = 0
	for _, lbl in ipairs(chartObj._legendLabels or {}) do
		if lbl and lbl.IsShown and lbl:IsShown() then visCount = visCount + 1 end
	end
	check(visCount == #chartObj._legendItems, label .. " displays all " .. #chartObj._legendItems .. " legend labels")
	local hit = chartObj._hits and chartObj._hits[1]
	if hit then
		withTooltipSpy(function()
			local onEnter = hit:GetScript("OnEnter")
			if onEnter then onEnter(hit) end
			local onLeave = hit:GetScript("OnLeave")
			if onLeave then onLeave(hit) end
		end)
		check(#tipSpy.rows > 0, label .. " hover tooltip renders detail rows")
		local hasSwatch, hasRgb = false, false
		for _, r in ipairs(tipSpy.rows) do
			if type(r.l) == "string" and r.l:find("WHITE8x8", 1, true) then hasSwatch = true end
			if type(r.lr) == "number" and type(r.lg) == "number" and type(r.lb) == "number" then hasRgb = true end
		end
		check(hasSwatch and hasRgb, label .. " tooltip passes swatch + RGB colors")
	end
end

rmView:SelectSegment("herbs")
rmView:SelectZoom("7d")
for _, vDef in ipairs(Model.VIEWS) do
	rmView:SelectView(vDef.key)
	local st = rmView:GetState()
	check(st.viewKey == vDef.key, "Switched to Realm Market view: " .. vDef.key)
	if vDef.key == "studio" or vDef.key == "cycle" or vDef.key == "inversion" then
		assertChartHasLegendAndColoredTooltip(rmView._pairTop, "View " .. vDef.key .. " top chart")
		assertChartHasLegendAndColoredTooltip(rmView._pairBot, "View " .. vDef.key .. " bottom chart")
	elseif vDef.key == "compare" then
		assertChartHasLegendAndColoredTooltip(rmView._cmpLine, "View compare line chart")
		local swShown = 0
		for _, rb in ipairs(rmView._cmpRows or {}) do
			if rb and rb:IsShown() and rb._swatchTex and rb._swatchTex:IsShown() then swShown = swShown + 1 end
		end
		check(swShown == 7, "View compare table shows color swatches on all 7 segment rows")
	elseif vDef.key == "deck" then
		for qi, dc in ipairs(rmView._deckCharts or {}) do
			assertChartHasLegendAndColoredTooltip(dc, "View deck quadrant " .. qi)
		end
	end
end

-- Mood polarity check in View 5 (negative = green Buyer's Market, positive = red Seller's Market)
rmView:SelectView("inversion")
local invBars = rmView._pairBot._lastBars or {}
check(#invBars >= 2, "Inversion Mood bar series populated")
if #invBars >= 2 then
	local b1, b2 = invBars[1], invBars[2]
	if (b1.value or 0) < 0 then
		check(b1.barColor[2] > b1.barColor[1], "Negative Mood (Buyer's Market) colored green")
	end
	if (b2.value or 0) > 0 then
		check(b2.barColor[1] > b2.barColor[2], "Positive Mood (Seller's Market) colored red")
	end
end

for _, sDef in ipairs(Model.SEGMENTS) do
	rmView:SelectSegment(sDef.key)
	local st = rmView:GetState()
	check(st.segKey == sDef.key, "Switched to segment: " .. sDef.key)
end

for _, zDef in ipairs(Model.ZOOMS) do
	rmView:SelectZoom(zDef.key)
	local st = rmView:GetState()
	check(st.zoomKey == zDef.key, "Switched to zoom: " .. zDef.key)
end

-- Synced crosshair test in View 4 (2x2 Deck)
rmView:SelectView("deck")
local deckCharts = rmView._deckCharts
check(deckCharts and #deckCharts == 4, "View 4 exposes 4 quadrant charts")
if deckCharts[1]._hits and deckCharts[1]._hits[5] then
	local onEnter = deckCharts[1]._hits[5]:GetScript("OnEnter")
	if onEnter then onEnter(deckCharts[1]._hits[5]) end
	check(deckCharts[2]._isHovering == true and deckCharts[3]._isHovering == true and deckCharts[4]._isHovering == true,
		"Hovering Deck chart 1 syncs crosshair onto quadrants 2, 3, and 4")
	local onLeave = deckCharts[1]._hits[5]:GetScript("OnLeave")
	if onLeave then onLeave(deckCharts[1]._hits[5]) end
	check(not deckCharts[2]._isHovering, "Leaving Deck chart 1 clears synced crosshairs")
end

-- Theme reactivity test across all 6 skins + Light/Dark Modern Glass
if Theme and Theme.SetMode and Theme.SetSkin then
	for _, sk in ipairs({ "human", "night_elf", "orc", "undead", "goblin" }) do
		Theme.SetSkin(sk, true)
		check(rmView._studioCanvasBg and rmView._studioCanvasBg:IsShown(), sk .. " shows studio canvas backdrop on dark custom skin")
	end
	Theme.SetSkin("standard", true)
	Theme.SetMode("light")
	check(rmView._studioCanvasBg and not rmView._studioCanvasBg:IsShown(), "Light mode hides dark studio canvas backdrop")
	check(rmView._H.getPal().mode == "light", "H.getPal() reads active Light palette via Theme.GetActivePalette")
	-- Light-mode tooltip contrast check: RGB args stay lifted for dark GameTooltip backdrop
	rmView:SelectView("studio")
	local lightHit = rmView._pairTop._hits and rmView._pairTop._hits[1]
	if lightHit then
		withTooltipSpy(function()
			local onEnter = lightHit:GetScript("OnEnter")
			if onEnter then onEnter(lightHit) end
			local onLeave = lightHit:GetScript("OnLeave")
			if onLeave then onLeave(lightHit) end
		end)
		for _, r in ipairs(tipSpy.rows) do
			local bright = math.max(r.lr or 0, r.lg or 0, r.lb or 0)
			check(bright >= 0.45, "Light-mode tooltip RGB args stay bright on dark backdrop")
		end
	end
	rmView:SelectView("deck")
	Theme.SetMode("dark")
	Theme.SetSkin("goblin", true)
	check(math.abs(rmView._H.getPal().winBg[1] - 0.051) < 0.02, "Goblin skin loads Goblin winBg palette cleanly")
end
check(rmView:GetState().viewKey == "deck", "UI_RealmMarket survives all 6 skin and Light/Dark mode switches cleanly")

-- Clickable "How it works" plain-English guide modal
check(rmView._helpBtn ~= nil, "? How it works button exists on View Bar")
if rmView._helpBtn then
	rmView._helpBtn:Click("LeftButton")
	check(rmView._guideModal and rmView._guideModal:IsShown(), "Clicking ? How it works opens the plain-English guide modal")
	local foundSellerExplain = false
	for _, rr in ipairs(rmView._guideModal._rowRefs or {}) do
		local txt = (rr.bFs and rr.bFs:GetText()) or ""
		if txt:find("NOT mean everyone is selling", 1, true) then foundSellerExplain = true end
	end
	check(foundSellerExplain, "Guide modal explains Buyer's vs Seller's Market in plain English")
	rmView._helpBtn:Click("LeftButton")
	check(not rmView._guideModal:IsShown(), "Re-clicking ? How it works toggles modal closed")
end

-- 168h (7d) downsampling alignment: final point tooltip, >60 Buy dot, avg hourly bars, 100 refLine, Mood fractional ticks
do
	local ts168, n168 = {}, 168
	for i = 1, n168 do ts168[i] = tostring(baseTs + (i - 1) * 3600) end
	local idx, bLo, bHi, lots, lLo, lHi, vel, newQ, sold, canc, exp, act, mood, mov =
		{}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}
	for i = 1, n168 do
		idx[i] = tostring((i == 140) and 820 or (1000 + (i % 5) * 10))
		bLo[i] = "940"; bHi[i] = "1060"
		lots[i] = tostring((i == 140) and 4500 or 3000)
		lLo[i] = "2800"; lHi[i] = "3200"
		vel[i] = "90"; newQ[i] = "100"; sold[i] = "80"; canc[i] = "10"; exp[i] = "15"; act[i] = "205"
		mood[i] = tostring((i % 2 == 0) and 350 or -350)
		mov[i] = "40"
	end
	local payload168 = string.format(
		"return {v=4,updatedAt=%s,latestTs=%s,windowDays=30,ts={%s},segs={\"all\"},d={all={cur={idx10=1020,pZH100=10,pZ7100=10,pReg=\"Normal\",lots=3000,sZH100=0,sZ7100=0,sReg=\"Normal\",vel=90,vZH100=0,vReg=\"Normal\",act=205,aZH100=0,aReg=\"Normal\",mood1000=0,mLbl=\"Balanced\",mov=40},idx10={%s},bLo10={%s},bHi10={%s},lots={%s},lLo={%s},lHi={%s},vel={%s},newQ={%s},sold={%s},canc={%s},exp={%s},act={%s},mood1000={%s},mov={%s}}}}",
		ts168[n168], ts168[n168], table.concat(ts168, ","),
		table.concat(idx, ","), table.concat(bLo, ","), table.concat(bHi, ","),
		table.concat(lots, ","), table.concat(lLo, ","), table.concat(lHi, ","),
		table.concat(vel, ","), table.concat(newQ, ","), table.concat(sold, ","),
		table.concat(canc, ","), table.concat(exp, ","), table.concat(act, ","),
		table.concat(mood, ","), table.concat(mov, ",")
	)
	ns.IngestSnapshotData("CLEARED", econ, "1")
	ns.IngestSnapshotData("META", econ, "v=3,updatedAt=" .. ts168[n168] .. ",itemCount=500,heatmapCount=100,source=Test")
	ns.IngestSnapshotData("MACRO", econ, payload168)
	Model.InvalidateCache()
	rmView:SelectSegment("all")
	rmView:SelectZoom("7d")
	rmView:SelectView("studio")
	check(rmView._pairTop._refLines and rmView._pairTop._refLines[1] and rmView._pairTop._refLines[1]:IsShown(),
		"Studio Price chart renders 100 Normal reference line")
	local visDots = 0
	for _, dt in ipairs(rmView._pairTop._dots or {}) do
		if dt and dt.IsShown and dt:IsShown() then visDots = visDots + 1 end
	end
	check(visDots >= 1, "168h downsampled Studio chart preserves Buy Spot dot placed at index 140 (> 60)")
	local studioBars = rmView._pairBot._lastBars or {}
	check(#studioBars == 45 and studioBars[1] and studioBars[1].value <= 250,
		"168h bar chart averages /hr activity instead of inflating by bucket count")
	rmView:SelectView("inversion")
	local visYTicks = 0
	for _, yl in ipairs(rmView._pairBot._yAxisLabels or {}) do
		if yl and yl.IsShown and yl:IsShown() then visYTicks = visYTicks + 1 end
	end
	check(visYTicks >= 4, "Mood Oscillator (-1..+1) renders >= 4 decimal Y-ticks instead of collapsing to 1-unit steps, got " .. tostring(visYTicks))
	-- Restore standard 48h multi-segment macro payload for remaining Strip/DeepAnalysis checks
	ns.IngestSnapshotData("CLEARED", econ, "1")
	ns.IngestSnapshotData("META", econ, "v=3,updatedAt=" .. tostring(tsArr[nPts]) .. ",itemCount=500,heatmapCount=100,source=Test")
	ns.IngestSnapshotData("MACRO", econ, macroBody)
	Model.InvalidateCache()
	rmView:SelectView("deck")
end

-- 4. Deep Analysis Macro Segment Context Strip + handoff back to Realm Market
app.openDeepAnalysis({ kind = "item", itemID = 22786, name = "Felweed" })
local DA = ns.DeepAnalysis
check(DA and DA.macroStrip and DA.macroStrip:IsShown(), "Deep Analysis shows Macro Segment Context Strip")
if DA and DA.macroStrip and DA.macroStrip.openBtn then
	DA.macroStrip.openBtn:Click("LeftButton")
	check(app.activeTab == "realm_market" and rmView:GetState().segKey == "herbs",
		"Open Realm Market > button navigates to realm_market pre-selected on herbs")
end

-- 5. Slash commands /mm market and /mm realm
app.setTab("dashboard")
if SlashCmdList and SlashCmdList.MERCHANTMASTER then
	SlashCmdList.MERCHANTMASTER("market")
	check(app.activeTab == "realm_market", "/mm market opens realm_market")
	app.setTab("dashboard")
	SlashCmdList.MERCHANTMASTER("realm")
	check(app.activeTab == "realm_market", "/mm realm opens realm_market")
end

-- 5b. Review-cycle 24h/7d/30d zoom fixes, View 2 dynamic window, narrow overlap guard, & perf benchmark
do
	local ts720, n720 = {}, 720
	for i = 1, n720 do ts720[i] = tostring(baseTs + (i - 1) * 3600) end
	local idx, bLo, bHi, lots, lLo, lHi, vel, newQ, sold, canc, exp, act, mood, mov =
		{}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}
	for i = 1, n720 do
		idx[i] = tostring(980 + (i % 7) * 10)
		bLo[i] = "950"; bHi[i] = "1050"
		lots[i] = tostring(2000 + (i % 12) * 100)
		lLo[i] = "1800"; lHi[i] = "2900"
		vel[i] = "60"; newQ[i] = "70"; sold[i] = "60"; canc[i] = "10"; exp[i] = "5"; act[i] = "145"
		mood[i] = tostring((i % 2 == 0) and 200 or -200)
		mov[i] = "25"
	end
	local staleLatest = tostring(tonumber(ts720[n720]) + 72 * 3600)
	local payload720 = string.format(
		"return {v=4,updatedAt=%s,latestTs=%s,windowDays=30,ts={%s},segs={\"all\"},d={all={cur={idx10=1000,pZH100=0,pZ7100=0,pReg=\"Normal\",lots=2200,sZH100=0,sZ7100=0,sReg=\"Normal\",vel=60,vZH100=0,vReg=\"Normal\",act=145,aZH100=0,aReg=\"Normal\",mood1000=0,mLbl=\"Balanced\",mov=25},idx10={%s},bLo10={%s},bHi10={%s},lots={%s},lLo={%s},lHi={%s},vel={%s},newQ={%s},sold={%s},canc={%s},exp={%s},act={%s},mood1000={%s},mov={%s}}}}",
		staleLatest, staleLatest, table.concat(ts720, ","),
		table.concat(idx, ","), table.concat(bLo, ","), table.concat(bHi, ","),
		table.concat(lots, ","), table.concat(lLo, ","), table.concat(lHi, ","),
		table.concat(vel, ","), table.concat(newQ, ","), table.concat(sold, ","),
		table.concat(canc, ","), table.concat(exp, ","), table.concat(act, ","),
		table.concat(mood, ","), table.concat(mov, ",")
	)
	ns.IngestSnapshotData("CLEARED", econ, "1")
	ns.IngestSnapshotData("META", econ, "v=3,updatedAt=" .. staleLatest .. ",itemCount=500,heatmapCount=100,source=Test")
	ns.IngestSnapshotData("MACRO", econ, payload720)
	Model.InvalidateCache()

	local sl24 = Model.GetSlice("all", "24h", econ)
	check(#sl24.points == 24, "24h slice stays 24 strict hourly points even when latestTs leads tsArr by 72h, got " .. tostring(#sl24.points))

	local sl7 = Model.GetSlice("all", "7d", econ)
	check(#sl7.points == 168, "7d slice spans exact 168 hourly points on 720pt payload, got " .. tostring(#sl7.points))
	local seenDays, dupDays = {}, 0
	for _, pt in ipairs(sl7.points) do
		if seenDays[pt.day] then dupDays = dupDays + 1 end
		seenDays[pt.day] = true
	end
	check(dupDays == 0, "7d slice has zero duplicate weekday/hour keys (got " .. tostring(dupDays) .. ")")

	-- View 2 (Cycle & Flow) reacts cleanly to 24h vs 7d vs 30d
	local cyc24 = Model.GetHourlyCycleProfile("all", econ, "24h")
	local cyc30 = Model.GetHourlyCycleProfile("all", econ, "30d")
	check(cyc24[2].count == 1 and cyc30[2].count == 30, "GetHourlyCycleProfile respects zoomKey (24h=1 sample vs 30d=30 samples)")

	app.setTab("realm_market")
	rmView:SelectSegment("all")
	rmView:SelectView("cycle")
	rmView:SelectZoom("24h")
	local title24 = rmView._pairTop.title:GetText() or ""
	rmView:SelectZoom("30d")
	local title30 = rmView._pairTop.title:GetText() or ""
	check(title24:find("24h Avg", 1, true) ~= nil and title30:find("30d Avg", 1, true) ~= nil,
		"View 2 Cycle & Flow chart title updates when switching 24h -> 30d")

	-- Narrow width layout check (720px) for View Bar & Segment Bar zero overlap
	rmView:SelectView("compare")
	rmView:Layout(720, 520, true)
	local sumViewW = 0
	for i = 1, #Model.VIEWS do sumViewW = sumViewW + (rmView._viewBtns[i]:GetWidth() or 0) + 2 end
	local sumRightW = (rmView._helpBtn:GetWidth() or 0) + 6
	for i = 1, #Model.ZOOMS do sumRightW = sumRightW + (rmView._zoomBtns[i]:GetWidth() or 0) + 2 end
	check(sumViewW + sumRightW + 100 <= 720, "Narrow 720px ViewBar fits views + help + zooms + fresh without overlapping")

	-- Caching check: second GetSlice/GetCompareRows call triggers 0 date calls; same-size Layout does 0 redraws
	local origDate = os.date
	local dateCalls = 0
	os.date = function(...) dateCalls = dateCalls + 1; return origDate(...) end
	local _ = Model.GetSlice("all", "30d", econ)
	local _c = Model.GetCompareRows("30d", econ)
	os.date = origDate
	check(dateCalls == 0, "Cached 30d GetSlice + GetCompareRows triggers 0 os.date calls, got " .. tostring(dateCalls))

	rmView:SelectView("studio")
	rmView:Layout(880, 580)
	local redrawCount = 0
	local origRedraw = rmView._pairTop._redraw
	rmView._pairTop._redraw = function(...) redrawCount = redrawCount + 1; return origRedraw(...) end
	rmView._pairTop:Layout(rmView._pairTop:GetWidth(), rmView._pairTop:GetHeight())
	rmView._pairTop._redraw = origRedraw
	check(redrawCount == 0, "Same-size Chart:Layout is a no-op with 0 redundant redraws, got " .. tostring(redrawCount))

	-- Timed 50-switch benchmark on 720-point data
	local t0 = os.clock()
	local viewOrder = { "studio", "cycle", "compare", "deck", "inversion" }
	local zoomOrder = { "24h", "7d", "30d" }
	for step = 1, 50 do
		rmView:SelectView(viewOrder[((step - 1) % #viewOrder) + 1])
		if step % 3 == 0 then
			rmView:SelectZoom(zoomOrder[((step - 1) % #zoomOrder) + 1])
		end
	end
	local elapsedMs = (os.clock() - t0) * 1000
	print(string.format("MEASURE REALM_MARKET_50_SWITCH_MS=%.2f", elapsedMs))
	check(elapsedMs < 2500, "50 Realm Market view/zoom switches on 720pt data stay fast (<2500ms, got " .. string.format("%.1f", elapsedMs) .. "ms)")
end

-- 6. Standalone fallback test when MACRO snapshots are cleared
ns.IngestSnapshotData("CLEARED", econ, "1")
Model.InvalidateCache()
MerchantMasterDB = MerchantMasterDB or {}
MerchantMasterDB.ahPrices = MerchantMasterDB.ahPrices or {}
MerchantMasterDB.ahPrices[econ] = MerchantMasterDB.ahPrices[econ] or {}
MerchantMasterDB.ahPrices[econ][22786] = { price = 15000, qty = 240, numAuctions = 12, historical = 14000, updatedAt = baseTs }
local fbSlice = Model.GetSlice("herbs", "7d", econ)
check(fbSlice.isFallback == true and fbSlice.hasData == true and fbSlice.cur.lots == 12,
	"Standalone fallback builds single-pass live macro metrics counting auction lots (12) instead of unit qty")

-- 7. Wave 1 regression tests: clicked buttons, tooltips across skins, guide close/tab-switch/light contrast,
--    View 5 summary polarity, live pill corner style, fallback zoom disable/tooltip, empty/malformed MACRO,
--    0/0 zero-activity Cycle hours, narrow w=500 non-overlap, and perf/dead-code gates.
do
	-- 7a. Fallback mode disables zoom buttons, ignores clicks, and explains why in tooltip
	app.setTab("realm_market")
	rmView:Refresh(true)
	local preFbZoom = rmView:GetState().zoomKey
	local targetFbZoom = (preFbZoom == "24h") and "30d" or "24h"
	for _, zDef in ipairs(Model.ZOOMS) do
		local zb = rmView._zoomBtns[zDef.key]
		check(zb and zb.IsEnabled and not zb:IsEnabled(), "Fallback mode disables zoom button " .. zDef.key)
		check(math.abs((zb:GetAlpha() or 1) - 0.55) < 0.02, "Fallback mode dims zoom button " .. zDef.key)
	end
	rmView._zoomBtns[targetFbZoom]:Click("LeftButton")
	check(rmView:GetState().zoomKey == preFbZoom, "Clicking disabled fallback zoom button does not mutate zoomKey")
	withTooltipSpy(function()
		local zb = rmView._zoomBtns["7d"]
		zb:GetScript("OnEnter")(zb)
		zb:GetScript("OnLeave")(zb)
	end)
	local sawFbZoomTip = false
	for _, r in ipairs(tipSpy.rows) do
		if type(r.l) == "string" and r.l:find("Unavailable", 1, true) then sawFbZoomTip = true end
	end
	check(sawFbZoomTip, "Fallback zoom button tooltip explains 1-point live scan limitation")

	-- Restore multi-segment 48h MACRO payload for interactive/UI/skin checks
	ns.IngestSnapshotData("CLEARED", econ, "1")
	ns.IngestSnapshotData("META", econ, "v=3,updatedAt=" .. tostring(tsArr[nPts]) .. ",itemCount=500,heatmapCount=100,source=Test")
	ns.IngestSnapshotData("MACRO", econ, macroBody)
	Model.InvalidateCache()
	rmView:Refresh(true)

	-- 7b. Clicked-button (:Click()) flows across views, segments, zooms, vsBtn, compare row, and no-op early returns
	check(rmView._zoomBtns["7d"]:IsEnabled(), "Full MACRO snapshot re-enables zoom buttons")
	rmView._viewBtns.cycle:Click("LeftButton")
	check(rmView:GetState().viewKey == "cycle", "Clicking 2: Cycle & Flow button switches to cycle view")
	rmView._viewBtns.compare:Click("LeftButton")
	check(rmView:GetState().viewKey == "compare", "Clicking 3: Compare button switches to compare view")
	local beforeCmpSeg = rmView:GetState().cmpSegKey
	rmView._vsBtn:Click("LeftButton")
	local afterCmpSeg = rmView:GetState().cmpSegKey
	check(afterCmpSeg ~= beforeCmpSeg and afterCmpSeg ~= rmView:GetState().segKey,
		"Clicking vsBtn cycles comparison segment cleanly")
	rmView._cmpRows[2]:Click("LeftButton")
	check(rmView:GetState().segKey == rmView._cmpRows[2]._segKey,
		"Clicking compare table row selects its segment")
	rmView._segBtns.herbs:Click("LeftButton")
	check(rmView:GetState().segKey == "herbs", "Clicking Herbs segment pill selects herbs")
	rmView._zoomBtns["24h"]:Click("LeftButton")
	check(rmView:GetState().zoomKey == "24h", "Clicking 24h zoom pill selects 24h")
	rmView._zoomBtns["7d"]:Click("LeftButton")
	check(rmView:GetState().zoomKey == "7d", "Clicking 7d zoom pill selects 7d")
	rmView._viewBtns.studio:Click("LeftButton")
	check(rmView:GetState().viewKey == "studio", "Clicking 1: Studio button returns to studio view")

	-- Early-return no-op check + Refresh(false) container render sig gating
	local studioSetCalls = 0
	local origPairTopSet = rmView._pairTop.SetData
	rmView._pairTop.SetData = function(...) studioSetCalls = studioSetCalls + 1; return origPairTopSet(...) end
	rmView._viewBtns.studio:Click("LeftButton")
	rmView._segBtns.herbs:Click("LeftButton")
	rmView._zoomBtns["7d"]:Click("LeftButton")
	rmView:Refresh(false)
	rmView._pairTop.SetData = origPairTopSet
	check(studioSetCalls == 0, "Clicking already-active pills & unchanged Refresh(false) perform 0 redundant SetData redraws (got " .. tostring(studioSetCalls) .. ")")

	-- Container render sig reuse: compare -> deck -> compare skips redundant cmpLine:SetData
	rmView._viewBtns.compare:Click("LeftButton")
	rmView._viewBtns.deck:Click("LeftButton")
	local cmpSetCalls = 0
	local origCmpSet = rmView._cmpLine.SetData
	rmView._cmpLine.SetData = function(...) cmpSetCalls = cmpSetCalls + 1; return origCmpSet(...) end
	rmView._viewBtns.compare:Click("LeftButton")
	rmView._cmpLine.SetData = origCmpSet
	check(cmpSetCalls == 0, "Returning to already-rendered compare container skips redundant cmpLine:SetData (got " .. tostring(cmpSetCalls) .. ")")

	-- 7c. Tooltip crash check (tpal.gold fallback) in Apple Dark, Apple Light, and Warcraft Goblin/Human skins
	local function hoverFrame(fr, name)
		local onEnter = fr and fr.GetScript and fr:GetScript("OnEnter")
		local onLeave = fr and fr.GetScript and fr:GetScript("OnLeave")
		check(type(onEnter) == "function", name .. " has OnEnter tooltip handler")
		local ok, err = pcall(function()
			onEnter(fr)
			if onLeave then onLeave(fr) end
		end)
		check(ok, name .. " tooltip does not crash: " .. tostring(err))
	end
	if Theme and Theme.SetSkin and Theme.SetMode then
		local skinCombos = {
			{ skin = "standard", mode = "dark", label = "Apple Dark" },
			{ skin = "standard", mode = "light", label = "Apple Light" },
			{ skin = "goblin", mode = "dark", label = "Baron/Goblin" },
			{ skin = "human", mode = "dark", label = "Human" },
		}
		for _, combo in ipairs(skinCombos) do
			Theme.SetSkin(combo.skin, true)
			Theme.SetMode(combo.mode)
			for i = 1, 4 do
				hoverFrame(rmView._kpis[i], combo.label .. " KPI #" .. i)
			end
			hoverFrame(rmView._helpBtn, combo.label .. " helpBtn")
			hoverFrame(rmView._freshBtn, combo.label .. " freshBtn")
			hoverFrame(rmView._zoomBtns["7d"], combo.label .. " zoomBtn")
			hoverFrame(rmView._cmpRows[1], combo.label .. " cmpRow[1]")
		end
	end

	-- 7d. Guide modal close button un-lights helpBtn, tab switch hides modal, Light-mode header contrast is dark amber
	if Theme and Theme.SetSkin and Theme.SetMode then
		Theme.SetSkin("standard", true)
		Theme.SetMode("light")
	end
	rmView._helpBtn:Click("LeftButton")
	check(rmView._guideModal and rmView._guideModal:IsShown(), "Guide modal opens via ? How it works click")
	check(rmView._helpBtn._accentBar and rmView._helpBtn._accentBar:IsShown(), "helpBtn stays lit while guide modal is open")
	for ci, card in ipairs(rmView._guideModal._cards or {}) do
		local r, g, b = card.hdr:GetTextColor()
		check(math.abs(r - 0.54) < 0.02 and math.abs(g - 0.35) < 0.02 and math.abs(b - 0.0) < 0.02,
			string.format("Light-mode guide card #%d header uses accessible dark amber (got %.2f,%.2f,%.2f)", ci, r, g, b))
	end
	rmView._guideModal._gotItBtn:Click("LeftButton")
	check(not rmView._guideModal:IsShown(), "Clicking Got it closes guide modal")
	check(not rmView._helpBtn._accentBar:IsShown(), "Closing guide modal via Got it un-lights ? How it works button")

	-- Tab switch hides open guide modal so it never floats across tabs
	rmView._helpBtn:Click("LeftButton")
	check(rmView._guideModal:IsShown(), "Guide modal reopened before tab switch")
	app.setTab("dashboard")
	check(not rmView._guideModal:IsShown(), "Switching tabs hides open guide modal automatically")
	check(not rmView._helpBtn._accentBar:IsShown(), "Switching tabs un-lights ? How it works button")
	app.setTab("realm_market")

	-- 7e. View 5 Shortages bottom summary polarity (Seller's Market -> red, Buyer's Market -> green)
	if Theme and Theme.SetSkin and Theme.SetMode then
		Theme.SetSkin("standard", true)
		Theme.SetMode("dark")
	end
	rmView._segBtns.herbs:Click("LeftButton")
	rmView._viewBtns.inversion:Click("LeftButton")
	do
		local sr, sg, sb = rmView._pairBot.summary:GetTextColor()
		check(sr > sg and sr > sb, string.format("View 5 Seller's Market (+0.45) summary colored red (got %.2f,%.2f,%.2f)", sr, sg, sb))
	end
	-- Test Buyer's Market negative mood summary polarity -> green
	local buyerMacro = macroBody:gsub("mood1000=450,mLbl=\"Seller's Market\"", "mood1000=-450,mLbl=\"Buyer's Market\"")
	ns.IngestSnapshotData("CLEARED", econ, "1")
	ns.IngestSnapshotData("META", econ, "v=3,updatedAt=" .. tostring(tsArr[nPts]) .. ",itemCount=500,heatmapCount=100,source=Test")
	ns.IngestSnapshotData("MACRO", econ, buyerMacro)
	Model.InvalidateCache()
	rmView:Refresh(true)
	do
		local sr, sg, sb = rmView._pairBot.summary:GetTextColor()
		check(sg > sr and sg > sb, string.format("View 5 Buyer's Market (-0.45) summary colored green (got %.2f,%.2f,%.2f)", sr, sg, sb))
	end

	-- 7f. viewBar fillKey == "toolbarBg" + live pill button corner style switch (standard <-> goblin)
	check(rmView._viewBar and rmView._viewBar._rmFillKey == "toolbarBg", "viewBar uses toolbarBg fillKey")
	if Theme and Theme.SetSkin then
		Theme.SetSkin("standard", true)
		local vb1 = rmView._viewBtns[1]
		check(vb1._pillKind == "pill" and (not vb1._pillSurf or vb1._pillSurf.kind == "pill"),
			"Standard skin styles view pill button as pill")
		Theme.SetSkin("goblin", true)
		check(vb1._pillKind == "glass_r8" and (not vb1._pillSurf or vb1._pillSurf.kind == "glass_r8"),
			"Live switch to Warcraft skin updates pill button corner style to glass_r8")
		Theme.SetSkin("standard", true)
		check(vb1._pillKind == "pill" and (not vb1._pillSurf or vb1._pillSurf.kind == "pill"),
			"Live switch back to Standard skin restores pill corner style")
	end

	-- 7g. Narrow w=500 ViewBar & SegBar strict non-overlap check
	rmView._viewBtns.compare:Click("LeftButton")
	rmView:Layout(500, 480, true)
	do
		local gap500 = 2
		local freshGap500 = 4
		local helpGap500 = gap500 + 2
		local viewRight = 8
		for i = 1, #Model.VIEWS do
			viewRight = viewRight + (rmView._viewBtns[i]:GetWidth() or 0) + ((i < #Model.VIEWS) and gap500 or 0)
		end
		local rightSpan = 8 + (rmView._freshBtn:GetWidth() or 0) + freshGap500 + helpGap500 + (rmView._helpBtn:GetWidth() or 0)
		for i = 1, #Model.ZOOMS do
			rightSpan = rightSpan + (rmView._zoomBtns[i]:GetWidth() or 0) + ((i < #Model.ZOOMS) and gap500 or 0)
		end
		local helpLeft = 500 - rightSpan
		check(viewRight < helpLeft,
			string.format("Narrow w=500 ViewBar has zero overlap (viewRight=%d < helpLeft=%d)", viewRight, helpLeft))
		local segRight = 8
		for i = 1, #Model.SEGMENTS do
			segRight = segRight + (rmView._segBtns[i]:GetWidth() or 0) + ((i < #Model.SEGMENTS) and gap500 or 0)
		end
		local vsLeft = 500 - 8 - (rmView._vsBtn:GetWidth() or 0)
		check(segRight < vsLeft,
			string.format("Narrow w=500 SegBar has zero overlap with vsBtn (segRight=%d < vsLeft=%d)", segRight, vsLeft))
	end

	-- 7h. Dead-code removal & moodBarColor nested cache verification
	check(Model.VIEWS[1].num == nil, "Dead VIEWS[i].num field removed")
	local slCheck = Model.GetSlice("herbs", "7d", econ)
	check(slCheck.invertedSupply == nil, "Dead slice.invertedSupply array removed")
	check(slCheck.points[1] and slCheck.points[1].shortLabel == nil and slCheck.points[1].supIdx == nil,
		"Dead point.shortLabel and point.supIdx fields removed")
	local palNow = rmView._H.getPal()
	local mc1 = rmView._H.moodBarColor(palNow, 0.5, 0.90)
	local mc2 = rmView._H.moodBarColor(palNow, 0.8, 0.90)
	check(mc1 == mc2, "moodBarColor caches exact table reference per [pal][kind][alpha]")

	-- 7i. Empty / malformed MACRO fabrication prevention + fallbackToAll + zero-activity (0/0) Cycle hours
	-- Partial MACRO with only `all` segment exposes fallbackToAll = true for other segments
	local onlyAllMacro = "return {v=4,updatedAt=" .. tostring(tsArr[nPts]) .. ",latestTs=" .. tostring(tsArr[nPts])
		.. ",windowDays=30,ts={" .. table.concat(tsArr, ",") .. "},segs={\"all\"},d={all=" .. makeSegPayload(1000, 3200, false) .. "}}"
	ns.IngestSnapshotData("CLEARED", econ, "1")
	ns.IngestSnapshotData("META", econ, "v=3,updatedAt=" .. tostring(tsArr[nPts]) .. ",itemCount=500,heatmapCount=100,source=Test")
	ns.IngestSnapshotData("MACRO", econ, onlyAllMacro)
	Model.InvalidateCache()
	local slFbAll = Model.GetSlice("herbs", "7d", econ)
	local slExactAll = Model.GetSlice("all", "7d", econ)
	check(slFbAll.hasData == true and slFbAll.fallbackToAll == true, "Missing segment falling back to all sets fallbackToAll=true")
	check(slExactAll.hasData == true and slExactAll.fallbackToAll == false, "Direct all segment sets fallbackToAll=false")

	-- Malformed MACRO with empty `d = {}` must return empty slice & empty cycle profile (no synthetic 100.0 points)
	local emptyDMacro = "return {v=3,updatedAt=" .. tostring(tsArr[nPts]) .. ",latestTs=" .. tostring(tsArr[nPts])
		.. ",windowDays=30,ts={" .. table.concat(tsArr, ",") .. "},segs={\"all\"},d={}}"
	ns.IngestSnapshotData("CLEARED", econ, "1")
	ns.IngestSnapshotData("META", econ, "v=3,updatedAt=" .. tostring(tsArr[nPts]) .. ",itemCount=0,heatmapCount=0,source=Test")
	ns.IngestSnapshotData("MACRO", econ, emptyDMacro)
	Model.InvalidateCache()
	local slEmpty = Model.GetSlice("herbs", "7d", econ)
	check(slEmpty.hasData == false and #(slEmpty.points or {}) == 0, "Empty segData returns hasData=false and 0 points (no synthetic 100.0)")
	local cycEmpty, cycEmptySl = Model.GetHourlyCycleProfile("herbs", econ, "7d")
	check(type(cycEmpty) == "table" and #cycEmpty == 0 and cycEmptySl.hasData == false,
		"GetHourlyCycleProfile returns empty table when slice hasData=false (no 24 synthetic 100.0 buckets)")

	-- Malformed MACRO missing idx10 series must also return empty
	local noIdxMacro = "return {v=3,updatedAt=" .. tostring(tsArr[nPts]) .. ",latestTs=" .. tostring(tsArr[nPts])
		.. ",windowDays=30,ts={" .. table.concat(tsArr, ",") .. "},segs={\"all\"},d={all={cur={idx10=1000}}}}"
	ns.IngestSnapshotData("CLEARED", econ, "1")
	ns.IngestSnapshotData("META", econ, "v=3,updatedAt=" .. tostring(tsArr[nPts]) .. ",itemCount=0,heatmapCount=0,source=Test")
	ns.IngestSnapshotData("MACRO", econ, noIdxMacro)
	Model.InvalidateCache()
	local slNoIdx = Model.GetSlice("all", "7d", econ)
	check(slNoIdx.hasData == false and #(slNoIdx.points or {}) == 0, "Malformed MACRO missing idx10 returns hasData=false and 0 points")

	-- Zero-activity Cycle hour (0/0) renders neutral bar color & "No AH Activity" tooltip
	local zeroTs, zIdx, zZero = {}, {}, {}
	for i = 1, 24 do
		zeroTs[i] = tostring(baseTs + (i - 1) * 3600)
		zIdx[i] = "1000"
		zZero[i] = "0"
	end
	local zeroFlowMacro = string.format(
		"return {v=4,updatedAt=%s,latestTs=%s,windowDays=30,ts={%s},segs={\"all\"},d={all={cur={idx10=1000,lots=0,vel=0,act=0,mood1000=0,mLbl=\"Balanced\",mov=0},idx10={%s},bLo10={%s},bHi10={%s},lots={%s},lLo={%s},lHi={%s},vel={%s},newQ={%s},sold={%s},canc={%s},exp={%s},act={%s},mood1000={%s},mov={%s}}}}",
		zeroTs[24], zeroTs[24], table.concat(zeroTs, ","),
		table.concat(zIdx, ","), table.concat(zIdx, ","), table.concat(zIdx, ","),
		table.concat(zZero, ","), table.concat(zZero, ","), table.concat(zZero, ","),
		table.concat(zZero, ","), table.concat(zZero, ","), table.concat(zZero, ","),
		table.concat(zZero, ","), table.concat(zZero, ","), table.concat(zZero, ","),
		table.concat(zZero, ","), table.concat(zZero, ",")
	)
	ns.IngestSnapshotData("CLEARED", econ, "1")
	ns.IngestSnapshotData("META", econ, "v=3,updatedAt=" .. zeroTs[24] .. ",itemCount=0,heatmapCount=0,source=Test")
	ns.IngestSnapshotData("MACRO", econ, zeroFlowMacro)
	Model.InvalidateCache()
	rmView._segBtns.all:Click("LeftButton")
	rmView._viewBtns.cycle:Click("LeftButton")
	rmView:Refresh(true)
	local flowBars = rmView._pairBot._lastBars or {}
	check(#flowBars == 24 and flowBars[1].flowState == "none", "Zero-activity (0/0) Cycle hour tagged flowState='none'")
	local palZero = rmView._H.getPal()
	check(flowBars[1].barColor == palZero.textMuted or flowBars[1].barColor == palZero.textSecondary,
		"Zero-activity (0/0) Cycle hour bar uses neutral muted color instead of green")
	local zHit = rmView._pairBot._hits and rmView._pairBot._hits[1]
	check(zHit ~= nil, "Zero-activity Cycle hour exposes tooltip hit zone")
	withTooltipSpy(function()
		zHit:GetScript("OnEnter")(zHit)
		zHit:GetScript("OnLeave")(zHit)
	end)
	local sawNoActivity, sawFakeSales = false, false
	for _, r in ipairs(tipSpy.rows) do
		if type(r.r) == "string" and r.r:find("No AH Activity", 1, true) then sawNoActivity = true end
		if type(r.r) == "string" and r.r:find("Real Sales Leading", 1, true) then sawFakeSales = true end
	end
	check(sawNoActivity and not sawFakeSales, "Zero-activity (0/0) Cycle hour tooltip shows 'No AH Activity' instead of 'Real Sales Leading'")
end

-- 8. Wave 2 fixes: separate pill/glass_r8 NineApple surfaces, disabled zoom motion scripts,
--    lazy slice projection cache, dedicated Views 2 & 5 pair containers, malformed MACRO guards,
--    Cycle new-only tooltip, narrow cmpTable/KPI/pill layout clamping, and dead-code removal.
do
	-- Restore clean 48h multi-segment payload
	ns.IngestSnapshotData("CLEARED", econ, "1")
	ns.IngestSnapshotData("META", econ, "v=3,updatedAt=" .. tostring(tsArr[nPts]) .. ",itemCount=500,heatmapCount=100,source=Test")
	ns.IngestSnapshotData("MACRO", econ, macroBody)
	Model.InvalidateCache()
	rmView:Refresh(true)

	-- 8a. Pill button live skin switch uses separate 3-slice _pillSurfStd and 9-slice _pillSurfCustom without mutating textures
	if Theme and Theme.SetSkin then
		Theme.SetSkin("standard", true)
		local vb = rmView._viewBtns[1]
		check(vb._pillSurfStd ~= nil and vb._pillSurfStd.kind == "pill", "Standard pill button creates _pillSurfStd (pill)")
		check(vb._pillSurfStd.fill and #vb._pillSurfStd.fill.pieces == 3, "_pillSurfStd fill is 3-slice")
		local stdFillTexBefore = vb._pillSurfStd.fill.pieces[1]:GetTexture()

		Theme.SetSkin("goblin", true)
		check(vb._pillSurfCustom ~= nil and vb._pillSurfCustom.kind == "glass_r8", "Custom skin lazily creates _pillSurfCustom (glass_r8)")
		check(vb._pillSurfCustom.fill and #vb._pillSurfCustom.fill.pieces == 9, "_pillSurfCustom fill is 9-slice")
		local customFillTexBefore = vb._pillSurfCustom.fill.pieces[1]:GetTexture()
		check(not vb._pillSurfStd.fill.pieces[1]:IsShown(), "Custom skin hides _pillSurfStd pieces via SetShown(false)")
		check(vb._pillSurfCustom.fill.pieces[1]:IsShown(), "Custom skin shows _pillSurfCustom pieces via SetShown(true)")
		check(vb._pillSurfStd.fill.pieces[1]:GetTexture() == stdFillTexBefore,
			"Switching to custom skin does NOT mutate _pillSurfStd texture")

		Theme.SetSkin("standard", true)
		check(vb._pillSurfStd.fill.pieces[1]:IsShown(), "Returning to standard skin shows _pillSurfStd")
		check(not vb._pillSurfCustom.fill.pieces[1]:IsShown(), "Returning to standard skin hides _pillSurfCustom")
		check(vb._pillSurfCustom.fill.pieces[1]:GetTexture() == customFillTexBefore,
			"Switching back to standard skin does NOT mutate _pillSurfCustom texture")
	end

	-- 8b. SetMotionScriptsWhileDisabled(true) on zoomBtns & SetWordWrap(false) on KPI FontStrings
	do
		local origCF = _G.CreateFrame
		_G.CreateFrame = function(ft, nm, par, ...)
			local f = origCF(ft, nm, par, ...)
			if ft == "Button" then
				function f:SetMotionScriptsWhileDisabled(v) self._motionWhileDisabled = (v == true) end
			end
			local origCFS = f.CreateFontString
			f.CreateFontString = function(self, ...)
				local fs = origCFS(self, ...)
				local origWW = fs.SetWordWrap
				fs.SetWordWrap = function(s, v)
					s._wordWrap = (v == true)
					if origWW then return origWW(s, v) end
				end
				return fs
			end
			return f
		end
		local spyParent = origCF("Frame", nil, UIParent)
		spyParent:SetSize(880, 580)
		local spyView = RMUI.Create(spyParent, { app = app })
		_G.CreateFrame = origCF
		for _, zDef in ipairs(Model.ZOOMS) do
			local zb = spyView._zoomBtns[zDef.key]
			check(zb and zb._motionWhileDisabled == true,
				"zoomBtn " .. zDef.key .. " calls SetMotionScriptsWhileDisabled(true) for disabled tooltip")
		end
		for i = 1, 4 do
			local k = spyView._kpis[i]
			check(k.titleFs._wordWrap == false and k.valFs._wordWrap == false and k.subFs._wordWrap == false,
				"KPI #" .. i .. " titleFs/valFs/subFs disable word wrap")
		end
		spyView:Hide()
	end

	-- 8c. Lazy derived projections cached on slice + dedicated pair containers for Views 1, 2, 5
	rmView:SelectSegment("herbs")
	rmView:SelectZoom("7d")
	rmView:SelectView("studio")
	rmView:SelectView("cycle")
	rmView:SelectView("deck")
	rmView:SelectView("inversion")
	local slCached = Model.GetSlice("herbs", "7d", econ)
	check(type(slCached._normLots) == "table" and #slCached._normLots == nPts, "sl._normLots lazily cached on slice")
	check(type(slCached._actPts) == "table" and #slCached._actPts == nPts, "sl._actPts lazily cached on slice")
	check(type(slCached._lotPts) == "table" and #slCached._lotPts == nPts, "sl._lotPts lazily cached on slice")
	check(type(slCached._velPts) == "table" and #slCached._velPts == nPts, "sl._velPts lazily cached on slice")
	check(type(slCached._invPts) == "table" and #slCached._invPts == nPts, "sl._invPts lazily cached on slice")
	check(type(slCached._moodBars) == "table" and #slCached._moodBars == nPts, "sl._moodBars lazily cached on slice")
	check(rmView._studioTop ~= rmView._cycleTop and rmView._cycleTop ~= rmView._invTop and rmView._studioTop ~= rmView._invTop,
		"Views 1 (studio), 2 (cycle), and 5 (inversion) use dedicated top/bottom pair containers")

	local studioCalls, cycleCalls, invCalls = 0, 0, 0
	local oStudio, oCycle, oInv = rmView._studioTop.SetData, rmView._cycleTop.SetData, rmView._invTop.SetData
	rmView._studioTop.SetData = function(...) studioCalls = studioCalls + 1; return oStudio(...) end
	rmView._cycleTop.SetData = function(...) cycleCalls = cycleCalls + 1; return oCycle(...) end
	rmView._invTop.SetData = function(...) invCalls = invCalls + 1; return oInv(...) end
	rmView:SelectView("studio")
	rmView:SelectView("cycle")
	rmView:SelectView("inversion")
	rmView:SelectView("studio")
	rmView._studioTop.SetData, rmView._cycleTop.SetData, rmView._invTop.SetData = oStudio, oCycle, oInv
	check(studioCalls == 0 and cycleCalls == 0 and invCalls == 0,
		string.format("Dedicated pair containers skip redundant SetData across studio/cycle/inversion switches (%d,%d,%d)", studioCalls, cycleCalls, invCalls))

	-- 8d. Malformed MACRO guard in GetDeepAnalysisMacroSummary & GetSlice clamped to math.min(#tsArr, #idx10Arr)
	local noIdxMacro2 = "return {v=3,updatedAt=" .. tostring(tsArr[nPts]) .. ",latestTs=" .. tostring(tsArr[nPts])
		.. ",windowDays=30,ts={" .. table.concat(tsArr, ",") .. "},segs={\"all\"},d={all={cur={idx10=1000}}}}"
	ns.IngestSnapshotData("CLEARED", econ, "1")
	ns.IngestSnapshotData("META", econ, "v=3,updatedAt=" .. tostring(tsArr[nPts]) .. ",itemCount=0,heatmapCount=0,source=Test")
	ns.IngestSnapshotData("MACRO", econ, noIdxMacro2)
	Model.InvalidateCache()
	local daBad = Model.GetDeepAnalysisMacroSummary(22786, econ)
	check(daBad.hasData == false, "GetDeepAnalysisMacroSummary returns hasData=false when MACRO missing idx10")

	local badTypeMacro = "return {v=3,updatedAt=" .. tostring(tsArr[nPts]) .. ",latestTs=" .. tostring(tsArr[nPts])
		.. ",windowDays=30,ts={" .. table.concat(tsArr, ",") .. "},segs={\"all\"},d={herbs=\"bad\",all=\"bad\"}}"
	ns.IngestSnapshotData("CLEARED", econ, "1")
	ns.IngestSnapshotData("META", econ, "v=3,updatedAt=" .. tostring(tsArr[nPts]) .. ",itemCount=0,heatmapCount=0,source=Test")
	ns.IngestSnapshotData("MACRO", econ, badTypeMacro)
	Model.InvalidateCache()
	local daBadType = Model.GetDeepAnalysisMacroSummary(22786, econ)
	check(daBadType.hasData == false, "GetDeepAnalysisMacroSummary guards non-table segData cleanly")

	-- Short idx10 array (#tsArr=48, #idx10Arr=12) clamped strictly to 12 points without synthesizing 100.0 tail
	local shortIdx, shortLots = {}, {}
	for i = 1, 12 do shortIdx[i] = tostring(1100 + i * 5); shortLots[i] = "500" end
	local shortMacro = "return {v=3,updatedAt=" .. tostring(tsArr[nPts]) .. ",latestTs=" .. tostring(tsArr[nPts])
		.. ",windowDays=30,ts={" .. table.concat(tsArr, ",") .. "},segs={\"all\"},d={all={cur={idx10=1160,lots=500},idx10={"
		.. table.concat(shortIdx, ",") .. "},lots={" .. table.concat(shortLots, ",") .. "}}}}"
	ns.IngestSnapshotData("CLEARED", econ, "1")
	ns.IngestSnapshotData("META", econ, "v=3,updatedAt=" .. tostring(tsArr[nPts]) .. ",itemCount=10,heatmapCount=0,source=Test")
	ns.IngestSnapshotData("MACRO", econ, shortMacro)
	Model.InvalidateCache()
	local slClamped7d = Model.GetSlice("all", "7d", econ)
	local slClamped24h = Model.GetSlice("all", "24h", econ)
	check(#slClamped7d.points == 12 and #slClamped24h.points == 12,
		string.format("GetSlice clamps to math.min(#tsArr, #idx10Arr)=12 across 7d/24h (got %d/%d)", #slClamped7d.points, #slClamped24h.points))

	-- 8e. Cycle tooltip when newVal > 0, sold=0, canc=0, exp=0 renders "New Listings Only" instead of "No AH Activity"
	local nOnlyTs, nOnlyIdx, nOnlyNew, nOnlyZero = {}, {}, {}, {}
	for i = 1, 24 do
		nOnlyTs[i] = tostring(baseTs + (i - 1) * 3600)
		nOnlyIdx[i] = "1000"
		nOnlyNew[i] = "15"
		nOnlyZero[i] = "0"
	end
	local newOnlyMacro = string.format(
		"return {v=4,updatedAt=%s,latestTs=%s,windowDays=30,ts={%s},segs={\"all\"},d={all={cur={idx10=1000,lots=15,vel=0,act=15,mood1000=0,mLbl=\"Balanced\",mov=0},idx10={%s},bLo10={%s},bHi10={%s},lots={%s},lLo={%s},lHi={%s},vel={%s},newQ={%s},sold={%s},canc={%s},exp={%s},act={%s},mood1000={%s},mov={%s}}}}",
		nOnlyTs[24], nOnlyTs[24], table.concat(nOnlyTs, ","),
		table.concat(nOnlyIdx, ","), table.concat(nOnlyIdx, ","), table.concat(nOnlyIdx, ","),
		table.concat(nOnlyNew, ","), table.concat(nOnlyNew, ","), table.concat(nOnlyNew, ","),
		table.concat(nOnlyZero, ","), table.concat(nOnlyNew, ","), table.concat(nOnlyZero, ","),
		table.concat(nOnlyZero, ","), table.concat(nOnlyZero, ","), table.concat(nOnlyNew, ","),
		table.concat(nOnlyZero, ","), table.concat(nOnlyZero, ",")
	)
	ns.IngestSnapshotData("CLEARED", econ, "1")
	ns.IngestSnapshotData("META", econ, "v=3,updatedAt=" .. nOnlyTs[24] .. ",itemCount=10,heatmapCount=0,source=Test")
	ns.IngestSnapshotData("MACRO", econ, newOnlyMacro)
	Model.InvalidateCache()
	rmView:SelectSegment("all")
	rmView:SelectView("cycle")
	rmView:Refresh(true)
	local newOnlyBars = rmView._cycleBot._lastBars or {}
	check(#newOnlyBars == 24 and newOnlyBars[1].flowState == "new_only",
		"Cycle hour with newVal>0 and 0 sold/canc/exp tagged flowState='new_only'")
	local noHit = rmView._cycleBot._hits and rmView._cycleBot._hits[1]
	withTooltipSpy(function()
		noHit:GetScript("OnEnter")(noHit)
		noHit:GetScript("OnLeave")(noHit)
	end)
	local sawNewOnly, sawBadNoAct = false, false
	for _, r in ipairs(tipSpy.rows) do
		if type(r.r) == "string" and r.r:find("New Listings Only", 1, true) then sawNewOnly = true end
		if type(r.r) == "string" and r.r:find("No AH Activity", 1, true) then sawBadNoAct = true end
	end
	check(sawNewOnly and not sawBadNoAct, "New-only Cycle hour tooltip displays 'New Listings Only' instead of 'No AH Activity'")

	-- Restore 48h multi-segment payload for layout & dead-code checks
	ns.IngestSnapshotData("CLEARED", econ, "1")
	ns.IngestSnapshotData("META", econ, "v=3,updatedAt=" .. tostring(tsArr[nPts]) .. ",itemCount=500,heatmapCount=100,source=Test")
	ns.IngestSnapshotData("MACRO", econ, macroBody)
	Model.InvalidateCache()
	rmView:Refresh(true)

	-- 8f. KPI #4 exact remainder width, narrow cmpTable scaling, and pill label width clamping
	rmView:SelectView("compare")
	rmView:Layout(881, 580, true)
	local k1W = rmView._kpis[1]:GetWidth()
	local k4W = rmView._kpis[4]:GetWidth()
	check(3 * (k1W + 6) + k4W == 881,
		string.format("kpis[4] absorbs exact remainder width at w=881 (3*(%d+6)+%d=%d)", k1W, k4W, 3 * (k1W + 6) + k4W))

	for _, dims in ipairs({ { 500, 480 }, { 600, 420 } }) do
		local nw, nh = dims[1], dims[2]
		rmView:Layout(nw, nh, true)
		local hdrSum = 0
		for _, hfs in ipairs(rmView._cmpHdrCells or {}) do
			hdrSum = hdrSum + (hfs:GetWidth() or 0)
		end
		check(hdrSum <= (nw - 24),
			string.format("Narrow w=%d cmpTable columns fit inside innerW (%d <= %d)", nw, hdrSum, nw - 24))
		local bodyH = math.max(160, nh - 132)
		local cmpTotalH = (rmView._cmpLine:GetHeight() or 0) + 6 + (rmView._cmpTable:GetHeight() or 0)
		check(cmpTotalH <= bodyH,
			string.format("Narrow %dx%d cmpLine+cmpTable fit inside bodyH (%d <= %d)", nw, nh, cmpTotalH, bodyH))
	end

	for _, rw in ipairs({ 500, 720, 1136, 1140 }) do
		rmView:Layout(rw, 580, true)
		for _, b in ipairs(rmView._viewBtns) do
			check((b.fs:GetWidth() or 0) <= (b:GetWidth() or 0) - 8,
				string.format("View pill fs clamped at w=%d (%d <= %d)", rw, b.fs:GetWidth() or 0, (b:GetWidth() or 0) - 8))
		end
		for _, b in ipairs(rmView._segBtns) do
			check((b.fs:GetWidth() or 0) <= (b:GetWidth() or 0) - 8,
				string.format("Seg pill fs clamped at w=%d (%d <= %d)", rw, b.fs:GetWidth() or 0, (b:GetWidth() or 0) - 8))
		end
		check((rmView._vsBtn.fs:GetWidth() or 0) <= (rmView._vsBtn:GetWidth() or 0) - 8,
			string.format("vsBtn fs clamped at w=%d", rw))
		check((rmView._helpBtn.fs:GetWidth() or 0) <= (rmView._helpBtn:GetWidth() or 0) - 8,
			string.format("helpBtn fs clamped at w=%d", rw))
	end

	-- 8g. Dead-code fields removed
	check(rmView._viewBtns[1]._pillH == nil, "Dead btn._pillH removed")
	local slDead = Model.GetSlice("herbs", "7d", econ)
	check(slDead.cur.aZH == nil and slDead.cur.aReg == nil and slDead.cur.itemCount == nil,
		"Dead cur.aZH, cur.aReg, cur.itemCount removed")
	local cmpDead = Model.GetCompareRows("7d", econ)
	check(cmpDead[1].slice == nil and cmpDead[1].isFallback == nil, "Dead cmpRow.slice and cmpRow.isFallback removed")
	rmView:SelectView("cycle")
	local cycBar = rmView._cycleBot._lastBars and rmView._cycleBot._lastBars[1]
	check(cycBar and cycBar.expiryShare == nil, "Dead flowBar.expiryShare removed")
	if rmView._guideModal then
		check(rmView._guideModal._cards[1].rows == nil, "Dead guide card.rows removed")
		check(rmView._guideModal._rowRefs[1].card == nil, "Dead guide ref.card removed")
	end
end

-- 9. Cycle 3 Audit fixes (#15 visibility-gated theme/resize, #16 30d <=168pt downsample + staggered Deck, #20 ns.ResolveEconKey)
do
	-- 9a. 30d (720pt) downsamples GetSlice & GetCompareRows to <=168 points while preserving Buy/Sell zones & 30-sample hourly cycle
	local ts720, n720 = {}, 720
	for i = 1, n720 do ts720[i] = tostring(baseTs + (i - 1) * 3600) end
	local idx, bLo, bHi, lots, lLo, lHi, vel, newQ, sold, canc, exp, act, mood, mov =
		{}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}
	for i = 1, n720 do
		idx[i] = tostring((i == 200) and 820 or ((i == 500) and 1190 or (1000 + (i % 5) * 8)))
		bLo[i] = "950"; bHi[i] = "1050"
		lots[i] = tostring((i == 200) and 3800 or ((i == 500) and 1200 or 2200))
		lLo[i] = "1800"; lHi[i] = "2600"
		vel[i] = "60"; newQ[i] = "70"; sold[i] = "60"; canc[i] = "10"; exp[i] = "5"; act[i] = "145"
		mood[i] = tostring((i % 2 == 0) and 200 or -200)
		mov[i] = "25"
	end
	local payload720 = string.format(
		"return {v=4,updatedAt=%s,latestTs=%s,windowDays=30,ts={%s},segs={\"all\"},d={all={cur={idx10=1000,pZH100=0,pZ7100=0,pReg=\"Normal\",lots=2200,sZH100=0,sZ7100=0,sReg=\"Normal\",vel=60,vZH100=0,vReg=\"Normal\",act=145,mood1000=0,mLbl=\"Balanced\",mov=25},idx10={%s},bLo10={%s},bHi10={%s},lots={%s},lLo={%s},lHi={%s},vel={%s},newQ={%s},sold={%s},canc={%s},exp={%s},act={%s},mood1000={%s},mov={%s}}}}",
		ts720[n720], ts720[n720], table.concat(ts720, ","),
		table.concat(idx, ","), table.concat(bLo, ","), table.concat(bHi, ","),
		table.concat(lots, ","), table.concat(lLo, ","), table.concat(lHi, ","),
		table.concat(vel, ","), table.concat(newQ, ","), table.concat(sold, ","),
		table.concat(canc, ","), table.concat(exp, ","), table.concat(act, ","),
		table.concat(mood, ","), table.concat(mov, ",")
	)
	ns.IngestSnapshotData("CLEARED", econ, "1")
	ns.IngestSnapshotData("META", econ, "v=3,updatedAt=" .. ts720[n720] .. ",itemCount=500,heatmapCount=100,source=Test")
	ns.IngestSnapshotData("MACRO", econ, payload720)
	Model.InvalidateCache()

	local sl30 = Model.GetSlice("all", "30d", econ)
	check(#sl30.points <= 168 and #sl30.points >= 120,
		"C3 #16: 30d GetSlice downsamples 720pt series to <= 168 points (got " .. tostring(#sl30.points) .. ")")
	check(sl30.points[1].ts == tonumber(ts720[1]) and sl30.points[#sl30.points].ts == tonumber(ts720[n720]),
		"C3 #16: 30d downsampled slice preserves exact first & last timestamps")
	local hasBuy30, hasSell30 = false, false
	for _, z in ipairs(sl30.zones or {}) do
		if z.kind == "buy" then hasBuy30 = true end
		if z.kind == "sell" then hasSell30 = true end
	end
	check(hasBuy30 and hasSell30, "C3 #16: 30d downsampled slice preserves Buy & Sell spot markers")
	local cmp30 = Model.GetCompareRows("30d", econ)
	check(cmp30[1] and #cmp30[1].normPoints <= 168 and math.abs(cmp30[1].normPoints[1].value - 100.0) < 0.01,
		"C3 #16: 30d GetCompareRows downsamples to <= 168 points starting at 100")
	local cyc30Check = Model.GetHourlyCycleProfile("all", econ, "30d")
	check(cyc30Check[1] and cyc30Check[1].count == 30,
		"C3 #16: 30d GetHourlyCycleProfile still averages all 30 raw hourly days (count=" .. tostring(cyc30Check[1] and cyc30Check[1].count) .. ")")

	-- 9b. Staggered 2x2 Deck rendering across C_Timer.After frames + cancellation on Hide
	app.setTab("realm_market")
	rmView:SelectSegment("all")
	rmView:SelectZoom("30d")
	rmView:SelectView("studio")
	local origAfter = _G.C_Timer.After
	local qDeck = {}
	_G.C_Timer.After = function(_, cb) qDeck[#qDeck + 1] = cb end
	local deckCalls = { 0, 0, 0, 0 }
	local origDeckSet = {}
	for qi = 1, 4 do
		origDeckSet[qi] = rmView._deckCharts[qi].SetData
		rmView._deckCharts[qi].SetData = function(...)
			deckCalls[qi] = deckCalls[qi] + 1
			return origDeckSet[qi](...)
		end
	end
	rmView:SelectView("deck")
	check(deckCalls[1] == 1 and deckCalls[2] == 0 and deckCalls[3] == 0 and deckCalls[4] == 0 and #qDeck == 1,
		string.format("C3 #16: Deck frame 1 renders quadrant 1 only and queues remaining quadrants (%d,%d,%d,%d q=%d)",
			deckCalls[1], deckCalls[2], deckCalls[3], deckCalls[4], #qDeck))
	local stepCount = 0
	while #qDeck > 0 and stepCount < 10 do
		stepCount = stepCount + 1
		table.remove(qDeck, 1)()
	end
	check(stepCount == 3 and deckCalls[1] == 1 and deckCalls[2] == 1 and deckCalls[3] == 1 and deckCalls[4] == 1,
		string.format("C3 #16: Deck finishes quadrants 2-4 across 3 staggered frames (steps=%d, calls=%d,%d,%d,%d)",
			stepCount, deckCalls[1], deckCalls[2], deckCalls[3], deckCalls[4]))

	-- Hiding mid-stagger cancels remaining queued deck quadrants and marks dirty for OnShow
	deckCalls = { 0, 0, 0, 0 }
	rmView:Refresh(true)
	check(deckCalls[1] == 1 and #qDeck == 1, "C3 #16: Refresh(true) on Deck starts staggered render")
	rmView:Hide()
	while #qDeck > 0 do table.remove(qDeck, 1)() end
	check(deckCalls[2] == 0 and deckCalls[3] == 0 and deckCalls[4] == 0,
		"C3 #15/#16: Hiding RealmMarket cancels remaining queued Deck quadrants")
	rmView:Show()
	while #qDeck > 0 do table.remove(qDeck, 1)() end
	check(deckCalls[4] == 1, "C3 #15/#16: Re-showing RealmMarket completes dirty Deck render")

	for qi = 1, 4 do rmView._deckCharts[qi].SetData = origDeckSet[qi] end
	_G.C_Timer.After = origAfter

	-- 9c. #15 ApplyTheme while hidden performs zero SetData repaints until OnShow
	rmView:SelectView("studio")
	rmView:Hide()
	local hiddenStudioCalls = 0
	local origStSet = rmView._studioTop.SetData
	rmView._studioTop.SetData = function(...) hiddenStudioCalls = hiddenStudioCalls + 1; return origStSet(...) end
	rmView:ApplyTheme()
	check(hiddenStudioCalls == 0, "C3 #15: ApplyTheme while RealmMarket hidden performs 0 chart repaints")
	rmView:Show()
	check(hiddenStudioCalls == 1, "C3 #15: OnShow after hidden ApplyTheme flushes dirty refresh once (got " .. tostring(hiddenStudioCalls) .. ")")
	rmView._studioTop.SetData = origStSet

	-- 9d. #20 Model.GetData consults ns.ResolveEconKey when present
	local origResEcon = ns.ResolveEconKey
	local resEconCalled = false
	ns.ResolveEconKey = function() resEconCalled = true; return econ end
	ns.IngestSnapshotData("CLEARED", econ, "1")
	Model.InvalidateCache()
	local _, resolvedEcon = Model.GetData(nil)
	ns.ResolveEconKey = origResEcon
	check(resEconCalled and resolvedEcon == econ, "C3 #20: RealmMarketModel.GetData delegates to ns.ResolveEconKey when available")
end

-- 10. Macro Audit v4 + UI fixes: v3 compat mood, <=45 BarChart resolveBarColor, scarcity [25,250],
--     sparse Cycle hours + tie state, Compare No Data + dynamic Chg col, Deep Analysis numeric mood
do
	-- 10a. Legacy v=3 payload with inverted/stale mood1000=470 on cheap+overstocked market recomputes Buyer's Market
	local compatMacro = "return {v=3,updatedAt=" .. tostring(baseTs + 7200) .. ",latestTs=" .. tostring(baseTs + 7200)
		.. ",windowDays=30,ts={" .. tostring(baseTs) .. "," .. tostring(baseTs + 3600) .. "," .. tostring(baseTs + 7200) .. "},"
		.. "segs={\"all\",\"herbs\"},d={all={cur={idx10=820,pZH100=-180,pZ7100=-150,pReg=\"Cheap\",lots=4800,sZH100=180,sZ7100=160,sReg=\"High\",vel=120,vZH100=0,vReg=\"Normal\",act=260,mood1000=470,mLbl=\"Seller's Market\",mov=30},"
		.. "idx10={830,825,820},bLo10={940,940,940},bHi10={1060,1060,1060},lots={4600,4700,4800},lLo={2600,2600,2600},lHi={3200,3200,3200},"
		.. "vel={110,115,120},newQ={100,100,100},sold={120,120,120},canc={10,10,10},exp={10,10,10},act={240,240,240},mood1000={470,470,470},mov={30,30,30}}}}"
	ns.IngestSnapshotData("CLEARED", econ, "1")
	ns.IngestSnapshotData("META", econ, "v=3,updatedAt=" .. tostring(baseTs + 7200) .. ",itemCount=100,heatmapCount=10,source=Test")
	ns.IngestSnapshotData("MACRO", econ, compatMacro)
	Model.InvalidateCache()
	local slCompat = Model.GetSlice("all", "7d", econ)
	check(slCompat.hasData and slCompat.cur.mood <= -0.15 and slCompat.cur.mLbl == "Buyer's Market",
		string.format("10a: Legacy v=3 low-price high-stock overrides bogus mood1000=+470 -> %s (%+.2f)",
			tostring(slCompat.cur.mLbl), tonumber(slCompat.cur.mood) or 0))
	local daCompat = Model.GetDeepAnalysisMacroSummary(22786, econ)
	check(daCompat.hasData and daCompat.mood <= -0.15 and daCompat.mLbl == "Buyer's Market",
		"10a2: Deep Analysis compat summary resolves Buyer's Market numerically")
	app.openDeepAnalysis({ kind = "item", itemID = 22786, name = "Felweed" })
	local DA = ns.DeepAnalysis
	local daTxt = DA and DA.macroStrip and DA.macroStrip.textFs and DA.macroStrip.textFs:GetText() or ""
	check(daTxt:find("Good to Buy", 1, true) ~= nil, "10a3: Deep Analysis macroStrip renders Good to Buy for negative mood: " .. daTxt)

	-- 10b. CreateBarChart <= 45 bars respects resolveBarColor when point.barColor is nil
	local zoomChart = Chart.CreateBarChart(UIParent, 300, 140, { title = "Zoom Color Test", deferThemeRedraw = true })
	zoomChart:SetData({
		{ day = "H1", label = "H1", value = 100, mood = -0.4 },
		{ day = "H2", label = "H2", value = 120, mood = 0.4 },
	}, {
		resolveBarColor = function(bp)
			return (bp.mood < 0) and { 0.10, 0.90, 0.20, 1.0 } or { 0.90, 0.20, 0.20, 1.0 }
		end,
	})
	check(zoomChart._bars and zoomChart._bars[1] and zoomChart._bars[2], "10b: BarChart renders <= 45 bars")

	-- 10c. 7d-anchored Scarcity [25, 250] + Compare missing segments ("No Data") + dynamic Chg header + sparse Cycle
	local sparseMacro = "return {v=4,updatedAt=" .. tostring(baseTs + 12 * 3600) .. ",latestTs=" .. tostring(baseTs + 12 * 3600)
		.. ",windowDays=30,ts={" .. tostring(baseTs) .. "," .. tostring(baseTs + 12 * 3600) .. "},"
		.. "segs={\"all\"},d={all={cur={idx10=1200,pZH100=120,pZ7100=120,pReg=\"High\",lots=100,sZH100=-220,sZ7100=-220,sReg=\"Thin\",vel=50,vZH100=0,vReg=\"Normal\",act=150,mood1000=450,mLbl=\"Seller's Market\",mov=10},"
		.. "idx10={900,1200},bLo10={950,950},bHi10={1050,1050},lots={99999,1},lLo={2000,2000},lHi={2500,2500},"
		.. "vel={40,50},newQ={50,50},sold={25,40},canc={15,20},exp={10,20},act={100,130},mood1000={-300,450},mov={10,10}}}}"
	ns.IngestSnapshotData("CLEARED", econ, "1")
	ns.IngestSnapshotData("META", econ, "v=4,updatedAt=" .. tostring(baseTs + 12 * 3600) .. ",itemCount=50,heatmapCount=5,source=Test")
	ns.IngestSnapshotData("MACRO", econ, sparseMacro)
	Model.InvalidateCache()
	local slScarcity = Model.GetSlice("all", "7d", econ)
	check(slScarcity.points[1].invSup == 25 and slScarcity.points[2].invSup == 250,
		string.format("10c: Scarcity clamps cleanly to [25, 250] (got %.1f, %.1f)", slScarcity.points[1].invSup, slScarcity.points[2].invSup))
	check(slScarcity.points[2].normLots > 0 and slScarcity.points[2].invPctVsNorm < 0,
		"10c2: Scarcity populates normLots and negative invPctVsNorm when thin")

	local cycSparse = Model.GetHourlyCycleProfile("all", econ, "7d")
	local hasEmptyNil = false
	for _, cp in ipairs(cycSparse) do
		if cp.count == 0 and cp.idx == nil then
			hasEmptyNil = true
			break
		end
	end
	check(hasEmptyNil, "10c3: GetHourlyCycleProfile keeps idx == nil for hours with count == 0")

	app.setTab("realm_market")
	rmView:SelectSegment("all")
	rmView:SelectView("cycle")
	rmView:Refresh(true)
	local cycTieBar = nil
	for _, fb in ipairs(rmView._cycleBot._lastBars or {}) do
		if fb.flowState == "balanced" then cycTieBar = fb; break end
	end
	check(cycTieBar ~= nil, "10c4: Cycle flow ties (sold == canc + exp > 0) tag flowState == 'balanced'")

	rmView:SelectView("compare")
	rmView:SelectZoom("7d")
	check(rmView._cmpHdrCells[3]:GetText() == "7d Chg", "10c5: Compare header col 3 tracks 7d -> '7d Chg'")
	check(rmView._cmpRows[2] and rmView._cmpRows[2].cells[2]:GetText() == "No Data",
		"10c6: Missing Compare segment displays 'No Data' instead of fabricated 100.0")
	rmView:SelectZoom("24h")
	check(rmView._cmpHdrCells[3]:GetText() == "24h Chg", "10c7: Compare header col 3 updates to '24h Chg'")
	rmView:SelectZoom("30d")
	check(rmView._cmpHdrCells[3]:GetText() == "30d Chg", "10c8: Compare header col 3 updates to '30d Chg'")
end

-- 11. Phase 1 Audit Regressions: UI-015, UI-022, UI-023
do
	-- UI-015: Model.GetData resolves "auto"/"tsm_alt"/"region" via ns.ResolveEconKey and passes resolved econ to BuildLiveMacroFallback
	ns.IngestSnapshotData("CLEARED", econ, "1")
	Model.InvalidateCache()
	local origBuildFb = ns.BuildLiveMacroFallback
	local origResEcon = ns.ResolveEconKey
	local seenFbEcon = nil
	ns.ResolveEconKey = function(req)
		if type(req) == "string" and req ~= "" then return req end
		return "Normal-Horde"
	end
	ns.BuildLiveMacroFallback = function(ek)
		seenFbEcon = ek
		return { isFallback = true, v = 4, updatedAt = baseTs, latestTs = baseTs, ts = { baseTs }, segs = { "all" }, d = { all = { cur = { idx10 = 1000, lots = 5 }, idx10 = { 1000 } } } }
	end
	local fbData, fbEcon = Model.GetData("auto")
	check(fbData ~= nil and fbEcon == "Normal-Horde" and seenFbEcon == "Normal-Horde",
		"UI-015: RealmMarketModel.GetData('auto') resolves econ and passes resolved econ to BuildLiveMacroFallback (got " .. tostring(seenFbEcon) .. ")")
	Model.InvalidateCache()
	seenFbEcon = nil
	local _, fbEcon2 = Model.GetData("tsm_alt")
	check(fbEcon2 == "Normal-Horde" and seenFbEcon == "Normal-Horde",
		"UI-015: RealmMarketModel.GetData('tsm_alt') resolves econ instead of passing raw 'tsm_alt'")
	ns.BuildLiveMacroFallback = origBuildFb
	ns.ResolveEconKey = origResEcon

	-- Restore standard 48h multi-segment macro for UI-022 / UI-023 UI checks
	ns.IngestSnapshotData("CLEARED", econ, "1")
	ns.IngestSnapshotData("META", econ, "v=4,updatedAt=" .. tostring(tsArr[nPts]) .. ",itemCount=500,heatmapCount=100,source=Test")
	ns.IngestSnapshotData("MACRO", econ, macroBody)
	Model.InvalidateCache()

	-- UI-022: Stale Deck timer does not clobber active deckInFlight; in-flight Refresh(false) skips double-start
	app.setTab("realm_market")
	rmView:SelectSegment("all")
	rmView:SelectZoom("7d")
	rmView:SelectView("studio")
	local origAfter = _G.C_Timer.After
	local qDeck = {}
	_G.C_Timer.After = function(_, cb) qDeck[#qDeck + 1] = cb end
	local deckQ1Calls = 0
	local deckQ4Calls = 0
	local origQ1 = rmView._deckCharts[1].SetData
	local origQ4 = rmView._deckCharts[4].SetData
	rmView._deckCharts[1].SetData = function(...) deckQ1Calls = deckQ1Calls + 1; return origQ1(...) end
	rmView._deckCharts[4].SetData = function(...) deckQ4Calls = deckQ4Calls + 1; return origQ4(...) end

	rmView:SelectView("deck")
	check(deckQ1Calls == 1 and #qDeck == 1, "UI-022: Deck starts gen 1 on quadrant 1")
	rmView:Refresh(false)
	check(deckQ1Calls == 1 and #qDeck == 1,
		"UI-022: Refresh(false) while identical Deck render is in-flight skips double-starting quadrant 1 (q1=" .. tostring(deckQ1Calls) .. ")")

	-- Force gen 2, run stale gen 1 callback, then Hide -> Show and verify gen 3 completes Q4
	local staleGen1Cb = table.remove(qDeck, 1)
	rmView:Refresh(true) -- gen 2
	check(deckQ1Calls == 2 and #qDeck == 1, "UI-022: Refresh(true) starts gen 2")
	staleGen1Cb() -- stale gen 1 fires; must NOT clear gen 2's deckInFlight!
	rmView:Hide() -- must see deckInFlight==true and mark dirtyDeck=true!
	qDeck = {}
	rmView:Show() -- must restart Deck because dirtyDeck==true!
	local safety = 0
	while #qDeck > 0 and safety < 10 do
		safety = safety + 1
		table.remove(qDeck, 1)()
	end
	check(deckQ4Calls == 1,
		"UI-022: Stale Deck timer does not clobber active deckInFlight; Hide->Show completes quadrant 4 (q4=" .. tostring(deckQ4Calls) .. ")")

	rmView._deckCharts[1].SetData = origQ1
	rmView._deckCharts[4].SetData = origQ4
	_G.C_Timer.After = origAfter

	-- UI-023(a): NaN/Inf and negative lots produce finite outputs and never format "nan"/"inf"
	local nanMacro = "return {v=3,updatedAt=" .. tostring(baseTs + 3600) .. ",latestTs=" .. tostring(baseTs + 3600)
		.. ",windowDays=30,ts={" .. tostring(baseTs) .. "," .. tostring(baseTs + 3600) .. "},segs={\"all\"},"
		.. "d={all={cur={idx10=0/0,pZH100=1/0,pZ7100=-1/0,lots=-50,vel=0/0,act=1/0,mood1000=0/0,mov=0/0},"
		.. "idx10={1000,0/0},bLo10={950,950},bHi10={1050,1050},lots={-50,1/0},lLo={-10,200},lHi={500,0/0},"
		.. "vel={0/0,10},newQ={-5,0/0},sold={10,1/0},canc={0,0},exp={0,0},act={0/0,10},mood1000={0/0,1/0},mov={0,0}}}}"
	ns.IngestSnapshotData("CLEARED", econ, "1")
	ns.IngestSnapshotData("META", econ, "v=3,updatedAt=" .. tostring(baseTs + 3600) .. ",itemCount=10,heatmapCount=0,source=Test")
	ns.IngestSnapshotData("MACRO", econ, nanMacro)
	Model.InvalidateCache()
	local slNan = Model.GetSlice("all", "7d", econ)
	local function isFin(v) return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge end
	check(slNan.hasData and isFin(slNan.cur.idx) and isFin(slNan.cur.mood) and isFin(slNan.cur.lots) and slNan.cur.lots >= 0,
		"UI-023a: NaN/Inf/negative lots produce finite cur fields with lots >= 0")
	check(isFin(slNan.points[1].mood) and isFin(slNan.points[1].invSup) and isFin(slNan.points[1].invPctVsNorm) and slNan.points[1].lots >= 0,
		"UI-023a: computeCompatMood & computeScarcity stay finite on negative lots and NaN/Inf inputs")
	local fmtNan = rmView._H.formatRate(0 / 0) .. "|" .. rmView._H.formatSignedNum(1 / 0) .. "|" .. rmView._H.formatInt(-1 / 0)
	check(fmtNan:lower():find("nan", 1, true) == nil and fmtNan:lower():find("inf", 1, true) == nil,
		"UI-023a: UI_RealmMarket formatters never emit 'nan' or 'inf' (got '" .. fmtNan .. "')")

	-- UI-023(b): When setfenv is nil in Lua 5.1, evalMacroChunk refuses unsandboxed execution
	local origSetfenv = _G.setfenv
	_G.__MM_NO_SETFENV_CANARY = nil
	_G.setfenv = nil
	ns.IngestSnapshotData("CLEARED", econ, "1")
	ns.IngestSnapshotData("META", econ, "v=4,updatedAt=" .. tostring(baseTs) .. ",itemCount=10,heatmapCount=0,source=Test")
	ns.IngestSnapshotData("MACRO", econ, "__MM_NO_SETFENV_CANARY = true; return {v=4,ts={" .. tostring(baseTs) .. "},d={all={idx10={1000}}}}")
	Model.InvalidateCache()
	local _ = Model.GetData(econ)
	_G.setfenv = origSetfenv
	check(_G.__MM_NO_SETFENV_CANARY == nil,
		"UI-023b: evalMacroChunk refuses unsandboxed execution when setfenv is nil")

	-- UI-023(c): mergeMacroTables unions segs, takes max v, and rejects mismatched #ts chunk
	local chunk1 = "return {v=3,updatedAt=" .. tostring(baseTs + 3600) .. ",latestTs=" .. tostring(baseTs + 3600)
		.. ",ts={" .. tostring(baseTs) .. "," .. tostring(baseTs + 3600) .. "},segs={\"all\"},d={all={cur={idx10=1000,lots=100},idx10={1000,1010}}}}"
	local chunk2Good = "return {v=4,updatedAt=" .. tostring(baseTs + 3600) .. ",latestTs=" .. tostring(baseTs + 3600)
		.. ",ts={" .. tostring(baseTs) .. "," .. tostring(baseTs + 3600) .. "},segs={\"herbs\"},d={herbs={cur={idx10=1050,lots=200},idx10={1040,1050}}}}"
	local chunk3Mismatch = "return {v=5,updatedAt=" .. tostring(baseTs + 7200) .. ",latestTs=" .. tostring(baseTs + 7200)
		.. ",ts={" .. tostring(baseTs) .. "," .. tostring(baseTs + 3600) .. "," .. tostring(baseTs + 7200) .. "},segs={\"ores\"},d={ores={cur={idx10=999,lots=50},idx10={999,999,999}}}}"
	ns.IngestSnapshotData("CLEARED", econ, "1")
	ns.IngestSnapshotData("META", econ, "v=4,updatedAt=" .. tostring(baseTs + 3600) .. ",itemCount=20,heatmapCount=0,source=Test")
	ns.IngestSnapshotData("MACRO", econ, chunk1)
	ns.IngestSnapshotData("MACRO", econ, chunk2Good)
	ns.IngestSnapshotData("MACRO", econ, chunk3Mismatch)
	Model.InvalidateCache()
	local mergedData = Model.GetData(econ)
	check(mergedData ~= nil and mergedData.v == 4 and mergedData.d.all ~= nil and mergedData.d.herbs ~= nil and mergedData.d.ores == nil,
		"UI-023c: mergeMacroTables takes max v=4 across matching chunks and rejects mismatched #ts chunk 'ores'")
	local hasAllSeg, hasHerbSeg, hasOreSeg = false, false, false
	for _, s in ipairs(mergedData and mergedData.segs or {}) do
		if s == "all" then hasAllSeg = true
		elseif s == "herbs" then hasHerbSeg = true
		elseif s == "ores" then hasOreSeg = true end
	end
	check(hasAllSeg and hasHerbSeg and not hasOreSeg,
		"UI-023c: mergeMacroTables unions segs from matching chunks and excludes mismatched chunk segs")

	-- UI-023(d) & (e): RM.Create validates persisted SavedVariables keys; hidden Select* defers renders until OnShow
	ns.IngestSnapshotData("CLEARED", econ, "1")
	ns.IngestSnapshotData("META", econ, "v=4,updatedAt=" .. tostring(tsArr[nPts]) .. ",itemCount=500,heatmapCount=100,source=Test")
	ns.IngestSnapshotData("MACRO", econ, macroBody)
	Model.InvalidateCache()
	local dbPrev = {
		v = MerchantMasterDB.realmMarketView,
		s = MerchantMasterDB.realmMarketSeg,
		z = MerchantMasterDB.realmMarketZoom,
		c = MerchantMasterDB.realmMarketCompareSeg,
	}
	MerchantMasterDB.realmMarketView = "bogus_view"
	MerchantMasterDB.realmMarketSeg = "bogus_seg"
	MerchantMasterDB.realmMarketZoom = "999d"
	MerchantMasterDB.realmMarketCompareSeg = "bogus_cmp"
	local hiddenParent = CreateFrame("Frame", nil, UIParent)
	hiddenParent:SetSize(880, 580)
	local valView = RMUI.Create(hiddenParent, { app = app })
	local stVal = valView:GetState()
	check(stVal.viewKey == "studio" and stVal.segKey == "all" and stVal.zoomKey == "7d" and stVal.cmpSegKey == "consumables",
		"UI-023d: RM.Create validates persisted SavedVariables keys against VIEWS/SEG_LABELS/ZOOMS")

	-- Hidden Select* must NOT render charts offscreen until Show()/OnShow
	local offscreenCalls = 0
	local origTopSet = valView._studioTop.SetData
	valView._studioTop.SetData = function(...) offscreenCalls = offscreenCalls + 1; return origTopSet(...) end
	valView:SelectSegment("herbs")
	valView:SelectZoom("24h")
	valView:SelectView("studio")
	check(offscreenCalls == 0,
		"UI-023e: SelectSegment/SelectZoom/SelectView while hidden perform 0 offscreen chart renders (got " .. tostring(offscreenCalls) .. ")")
	valView:Show()
	check(offscreenCalls == 1,
		"UI-023e: OnShow flushes deferred hidden Select* once (got " .. tostring(offscreenCalls) .. ")")
	valView._studioTop.SetData = origTopSet
	valView:Hide()

	MerchantMasterDB.realmMarketView = dbPrev.v
	MerchantMasterDB.realmMarketSeg = dbPrev.s
	MerchantMasterDB.realmMarketZoom = dbPrev.z
	MerchantMasterDB.realmMarketCompareSeg = dbPrev.c
end

-- 12. Phase 2 Performance Regressions: UI-044 (Cycle profile cache, hoisted chart opts/closures, staggered Deck resize)
do
	ns.IngestSnapshotData("CLEARED", econ, "1")
	ns.IngestSnapshotData("META", econ, "v=4,updatedAt=" .. tostring(tsArr[nPts]) .. ",itemCount=500,heatmapCount=100,source=Test")
	ns.IngestSnapshotData("MACRO", econ, macroBody)
	Model.InvalidateCache()

	app.panel:Show()
	app.setTab("realm_market")
	rmView:SetSize(880, 580)
	rmView:Layout(880, 580, true)
	rmView:SelectSegment("herbs")
	rmView:SelectZoom("7d")

	-- UI-044(a): renderCycle caches _activePts and _flowBars on cached cycle profile and updates barColor in-place on theme switch
	rmView:SelectView("cycle")
	rmView:Refresh(true)
	local prof1 = Model.GetHourlyCycleProfile("herbs", econ, "7d")
	check(type(prof1._activePts) == "table" and #prof1._activePts > 0, "UI-044a: renderCycle caches _activePts on cached cycle profile")
	check(type(prof1._flowBars) == "table" and #prof1._flowBars == 24, "UI-044a: renderCycle caches 24 _flowBars on cached cycle profile")
	local activeRef1 = prof1._activePts
	local flowRef1 = prof1._flowBars
	rmView:Refresh(true)
	check(prof1._activePts == activeRef1 and prof1._flowBars == flowRef1,
		"UI-044a: Re-rendering Cycle reuses exact cached _activePts and _flowBars table references")
	if Theme and Theme.SetMode then
		Theme.SetMode("light")
		check(prof1._flowBars == flowRef1 and prof1._flowBarsPal == rmView._H.getPal(),
			"UI-044a: Theme switch updates cached _flowBars barColor in-place without reallocating 24 bar tables")
		Theme.SetMode("dark")
	end

	-- UI-044(b): All 5 render* helpers reuse hoisted option tables and formatter/tooltip closures across SetData calls
	local function checkReusedSetDataOpts(chartObj, label, triggerFn)
		local seenOpts, seenTip, seenFmtY = {}, {}, {}
		local origSet = chartObj.SetData
		chartObj.SetData = function(self, dataArg, callOpts)
			seenOpts[#seenOpts + 1] = callOpts
			seenTip[#seenTip + 1] = callOpts and callOpts.formatTooltip
			seenFmtY[#seenFmtY + 1] = callOpts and callOpts.formatY
			return origSet(self, dataArg, callOpts)
		end
		triggerFn()
		triggerFn()
		chartObj.SetData = origSet
		check(#seenOpts >= 2 and seenOpts[1] == seenOpts[2]
			and seenTip[1] == seenTip[2] and seenFmtY[1] == seenFmtY[2],
			"UI-044b: " .. label .. " reuses hoisted opts table & formatTooltip/formatY closures across renders")
	end
	rmView:SelectView("studio")
	checkReusedSetDataOpts(rmView._studioTop, "studioTop", function() rmView:Refresh(true) end)
	checkReusedSetDataOpts(rmView._studioBot, "studioBot", function() rmView:Refresh(true) end)
	rmView:SelectView("cycle")
	checkReusedSetDataOpts(rmView._cycleTop, "cycleTop", function() rmView:Refresh(true) end)
	checkReusedSetDataOpts(rmView._cycleBot, "cycleBot", function() rmView:Refresh(true) end)
	rmView:SelectView("compare")
	checkReusedSetDataOpts(rmView._cmpLine, "cmpLine", function() rmView:Refresh(true) end)
	rmView:SelectView("inversion")
	checkReusedSetDataOpts(rmView._invTop, "invTop", function() rmView:Refresh(true) end)
	checkReusedSetDataOpts(rmView._invBot, "invBot", function() rmView:Refresh(true) end)
	rmView:SelectView("deck")
	checkReusedSetDataOpts(rmView._deckCharts[1], "deckPrice", function() rmView:Refresh(true) end)
	checkReusedSetDataOpts(rmView._deckCharts[4], "deckAct", function() rmView:Refresh(true) end)

	-- UI-044(c): Hidden resize AND live visible resize on View 4 (Deck) skip synchronous 4-chart redraws
	--            and route through staggered renderDeck via C_Timer.After
	rmView:SelectView("deck")
	rmView:Refresh(true)
	local origAfter = _G.C_Timer.After
	local qDeck = {}
	_G.C_Timer.After = function(delay, cb) qDeck[#qDeck + 1] = { delay = delay, cb = cb } end
	local deckSetCalls = { 0, 0, 0, 0 }
	local deckRedrawCalls = { 0, 0, 0, 0 }
	local origDeckSet, origDeckRedraw = {}, {}
	for qi = 1, 4 do
		origDeckSet[qi] = rmView._deckCharts[qi].SetData
		origDeckRedraw[qi] = rmView._deckCharts[qi]._redraw
		rmView._deckCharts[qi].SetData = function(...)
			deckSetCalls[qi] = deckSetCalls[qi] + 1
			return origDeckSet[qi](...)
		end
		rmView._deckCharts[qi]._redraw = function(...)
			deckRedrawCalls[qi] = deckRedrawCalls[qi] + 1
			return origDeckRedraw[qi](...)
		end
	end

	-- Case 1: Hidden resize on Deck -> Show() lays out with skipRedraw=true and staggers quadrants 1..4
	rmView:Hide()
	rmView:SetSize(1040, 660)
	local onSz = rmView:GetScript("OnSizeChanged")
	if onSz then onSz(rmView, 1040, 660) end
	check(deckSetCalls[1] == 0 and deckSetCalls[2] == 0 and deckSetCalls[3] == 0 and deckSetCalls[4] == 0,
		"UI-044c: Hidden Deck resize triggers 0 chart SetData calls")
	check(deckRedrawCalls[1] == 0 and deckRedrawCalls[2] == 0 and deckRedrawCalls[3] == 0 and deckRedrawCalls[4] == 0,
		"UI-044c: Hidden Deck resize triggers 0 chart _redraw calls")
	rmView:Show()
	check(deckRedrawCalls[1] == 0 and deckRedrawCalls[2] == 0 and deckRedrawCalls[3] == 0 and deckRedrawCalls[4] == 0,
		"UI-044c: OnShow after hidden Deck resize uses skipRedraw=true (0 synchronous _redraw calls)")
	check(deckSetCalls[1] == 1 and deckSetCalls[2] == 0 and deckSetCalls[3] == 0 and deckSetCalls[4] == 0 and #qDeck == 1,
		string.format("UI-044c: OnShow after hidden Deck resize renders Q1 only and staggers Q2-Q4 (%d,%d,%d,%d q=%d)",
			deckSetCalls[1], deckSetCalls[2], deckSetCalls[3], deckSetCalls[4], #qDeck))
	local hiddenSteps = 0
	while #qDeck > 0 and hiddenSteps < 10 do
		hiddenSteps = hiddenSteps + 1
		table.remove(qDeck, 1).cb()
	end
	check(hiddenSteps == 3 and deckSetCalls[1] == 1 and deckSetCalls[2] == 1 and deckSetCalls[3] == 1 and deckSetCalls[4] == 1,
		"UI-044c: Hidden Deck resize completes Q2-Q4 across 3 staggered frames")

	-- Case 2: Live visible drag-resize on Deck -> 0 synchronous chart redraws during drag, debounced into 1 staggered renderDeck
	deckSetCalls = { 0, 0, 0, 0 }
	deckRedrawCalls = { 0, 0, 0, 0 }
	qDeck = {}
	for _, dims in ipairs({ { 1080, 680 }, { 1120, 700 }, { 1160, 720 } }) do
		rmView:SetSize(dims[1], dims[2])
		if onSz then onSz(rmView, dims[1], dims[2]) end
	end
	check(deckSetCalls[1] == 0 and deckSetCalls[2] == 0 and deckSetCalls[3] == 0 and deckSetCalls[4] == 0,
		"UI-044c: 3 live visible Deck drag-resize steps trigger 0 synchronous SetData calls")
	check(deckRedrawCalls[1] == 0 and deckRedrawCalls[2] == 0 and deckRedrawCalls[3] == 0 and deckRedrawCalls[4] == 0,
		"UI-044c: 3 live visible Deck drag-resize steps trigger 0 synchronous _redraw calls")
	check(#qDeck == 3 and qDeck[3].delay and qDeck[3].delay > 0,
		"UI-044c: Live Deck drag-resize schedules debounced C_Timer.After callback (q=" .. tostring(#qDeck) .. ")")

	-- Fire the 3 debounce callbacks: first 2 are stale no-ops, 3rd starts staggered renderDeck (Q1 only + queues Q2)
	local d1, d2, d3 = table.remove(qDeck, 1), table.remove(qDeck, 1), table.remove(qDeck, 1)
	d1.cb()
	d2.cb()
	check(deckSetCalls[1] == 0 and #qDeck == 0, "UI-044c: Stale Deck resize debounce callbacks are no-ops")
	d3.cb()
	check(deckSetCalls[1] == 1 and deckSetCalls[2] == 0 and deckSetCalls[3] == 0 and deckSetCalls[4] == 0 and #qDeck == 1,
		string.format("UI-044c: Latest Deck resize debounce renders Q1 only and staggers Q2-Q4 (%d,%d,%d,%d q=%d)",
			deckSetCalls[1], deckSetCalls[2], deckSetCalls[3], deckSetCalls[4], #qDeck))
	local liveSteps = 0
	while #qDeck > 0 and liveSteps < 10 do
		liveSteps = liveSteps + 1
		table.remove(qDeck, 1).cb()
	end
	check(liveSteps == 3 and deckSetCalls[1] == 1 and deckSetCalls[2] == 1 and deckSetCalls[3] == 1 and deckSetCalls[4] == 1
		and deckRedrawCalls[1] == 0 and deckRedrawCalls[2] == 0 and deckRedrawCalls[3] == 0 and deckRedrawCalls[4] == 0,
		"UI-044c: Debounced live Deck resize finishes Q2-Q4 across 3 staggered frames with 0 synchronous _redraw calls")

	for qi = 1, 4 do
		rmView._deckCharts[qi].SetData = origDeckSet[qi]
		rmView._deckCharts[qi]._redraw = origDeckRedraw[qi]
	end
	_G.C_Timer.After = origAfter
end

-- 13. Phase 3 Audit Regressions: UI-069, UI-070, UI-071, UI-082, UI-083
-- 13a. UI-069 (empty/partial fallback) & UI-071(4) (Compare Chg '-' when windowChgPct == nil)
do
	local savedPrices = MerchantMasterDB.ahPrices[econ]
	ns.IngestSnapshotData("CLEARED", econ, "1")
	MerchantMasterDB.ahPrices[econ] = {}
	Model.InvalidateCache()
	local slEmptyDb = Model.GetSlice("all", "7d", econ)
	local slEmptyHerbs = Model.GetSlice("herbs", "7d", econ)
	local cmpEmptyDb = Model.GetCompareRows("7d", econ)
	local daEmptyDb = Model.GetDeepAnalysisMacroSummary(22786, econ)
	check(slEmptyDb.hasData == false and #(slEmptyDb.points or {}) == 0,
		"UI-069: Empty DB live fallback returns hasData=false on all")
	check(slEmptyHerbs.hasData == false and slEmptyHerbs.fallbackToAll == false,
		"UI-069: Empty DB live fallback does not fall back to empty all segment")
	local allCmpEmpty = true
	for _, r in ipairs(cmpEmptyDb) do
		if r.hasData ~= false then allCmpEmpty = false end
	end
	check(allCmpEmpty, "UI-069: Empty DB GetCompareRows marks all 7 segments hasData=false")
	check(daEmptyDb.hasData == false, "UI-069: Empty DB GetDeepAnalysisMacroSummary returns hasData=false")

	-- Legacy fallback table with fabricated idx10={1000} and itemCount=0 is still treated as empty
	local origBuildFb69 = ns.BuildLiveMacroFallback
	ns.BuildLiveMacroFallback = function()
		return {
			isFallback = true, v = 3, updatedAt = baseTs, latestTs = baseTs, ts = { baseTs },
			segs = { "all", "herbs", "ores" },
			d = {
				all = { cur = { idx10 = 1040, lots = 8, itemCount = 1, pZ7100 = 185 }, idx10 = { 1040 }, lots = { 8 } },
				herbs = { cur = { idx10 = 1040, lots = 8, itemCount = 1, pZ7100 = 185 }, idx10 = { 1040 }, lots = { 8 } },
				ores = { cur = { idx10 = 1000, lots = 0, itemCount = 0 }, idx10 = { 1000 }, lots = { 0 } },
			},
		}
	end
	Model.InvalidateCache()
	local slPartOres = Model.GetSlice("ores", "7d", econ)
	local cmpPart = Model.GetCompareRows("7d", econ)
	local daPartOres = Model.GetDeepAnalysisMacroSummary(23424, econ)
	check(slPartOres.hasData == true and slPartOres.fallbackToAll == true and math.abs(slPartOres.cur.idx - 104.0) < 0.05,
		"UI-069: Unscanned fallback segment (itemCount=0) falls back to non-empty all segment")
	local cmpBySeg = {}
	for _, r in ipairs(cmpPart) do cmpBySeg[r.segKey] = r end
	check(cmpBySeg.all.hasData == true and cmpBySeg.herbs.hasData == true and cmpBySeg.ores.hasData == false,
		"UI-069: GetCompareRows marks itemCount=0 fallback segment ores hasData=false while herbs/all have data")
	check(daPartOres.hasData == true and daPartOres.fallbackToAll == true and math.abs(daPartOres.idx - 104.0) < 0.05,
		"UI-069: GetDeepAnalysisMacroSummary falls back to non-empty all when segment itemCount=0")

	-- UI-071(4): Compare Chg column & tooltip render "-" in textMuted (NOT cur.pZ7) when windowChgPct == nil
	app.setTab("realm_market")
	rmView:SelectSegment("all")
	rmView:SelectZoom("7d")
	rmView:SelectView("compare")
	rmView:Refresh(true)
	local rowAllUi = rmView._cmpRows[1]
	check(rowAllUi and rowAllUi.cells[3]:GetText() == "-",
		"UI-071(4): Compare table renders '-' instead of cur.pZ7 when windowChgPct == nil (got '" .. tostring(rowAllUi and rowAllUi.cells[3]:GetText()) .. "')")
	local palCmp = rmView._H.getPal()
	local cr3, cg3, cb3 = rowAllUi.cells[3]:GetTextColor()
	local mutedPal = palCmp.textMuted or palCmp.textSecondary
	check(math.abs(cr3 - mutedPal[1]) < 0.02 and math.abs(cg3 - mutedPal[2]) < 0.02 and math.abs(cb3 - mutedPal[3]) < 0.02,
		"UI-071(4): Compare table '-' Chg cell uses pal.textMuted")
	withTooltipSpy(function()
		rowAllUi:GetScript("OnEnter")(rowAllUi)
		rowAllUi:GetScript("OnLeave")(rowAllUi)
	end)
	local sawDashChgTip = false
	for _, r in ipairs(tipSpy.rows) do
		if type(r.l) == "string" and r.l:find("7d Chg:", 1, true) and r.r == "-" then sawDashChgTip = true end
	end
	check(sawDashChgTip, "UI-071(4): Compare row tooltip renders '-' instead of cur.pZ7 when windowChgPct == nil")

	-- Empty DB UI KPI check (no fabricated 100.0)
	ns.BuildLiveMacroFallback = origBuildFb69
	MerchantMasterDB.ahPrices[econ] = {}
	Model.InvalidateCache()
	rmView:Refresh(true)
	check(rmView._kpis[1].valFs:GetText() == "No Data", "UI-069: Empty DB KPI #1 shows 'No Data' instead of 100.0")
	MerchantMasterDB.ahPrices[econ] = savedPrices
end

-- 13b. UI-070: TZ propagation from META (incl. :30 offset), sparse resolveZoomStartIndex, unique point.day vs label
do
	local utcHourBase = math.floor(baseTs / 3600) * 3600
	local tSubA = utcHourBase + 15 * 60
	local tSubB = utcHourBase + 45 * 60
	local tzMacro = string.format(
		"return {v=4,updatedAt=%d,latestTs=%d,windowDays=30,ts={%d,%d},segs={\"all\"},"
		.. "d={all={cur={idx10=1020,lots=100,vel=10,act=20,mood1000=0,mLbl=\"Balanced\",mov=5},"
		.. "idx10={1000,1020},bLo10={950,950},bHi10={1050,1050},lots={100,100},lLo={80,80},lHi={120,120},"
		.. "vel={10,10},newQ={10,10},sold={10,10},canc={0,0},exp={0,0},act={20,20},mood1000={0,0},mov={5,5}}}}",
		tSubB, tSubB, tSubA, tSubB
	)
	ns.IngestSnapshotData("CLEARED", econ, "1")
	ns.IngestSnapshotData("META", econ, "return {v=4,updatedAt=" .. tostring(tSubB) .. ",itemCount=10,heatmapCount=0,tz=\"UTC\",tzOffsetMin=330,source=\"Test\"}")
	ns.IngestSnapshotData("MACRO", econ, tzMacro)
	Model.InvalidateCache()
	local tzData = Model.GetData(econ)
	check(tzData and tzData.tzOffsetMin == 330, "UI-070: Model.GetData propagates rawBucket.meta.tzOffsetMin=330")
	local _, expHrA = Pricing.ResolveDowHour(tSubA, { tzOffsetMin = 330 })
	local _, expHrB = Pricing.ResolveDowHour(tSubB, { tzOffsetMin = 330 })
	check(expHrA ~= expHrB, "UI-070 sanity: +05:30 shifts :15 and :45 into distinct hours")
	local cycTz = Model.GetHourlyCycleProfile("all", econ, "7d")
	check(cycTz[expHrA + 1].count == 1 and cycTz[expHrB + 1].count == 1,
		"UI-070: GetHourlyCycleProfile uses Pricing.ResolveDowHour + tz-aware cache keys without mis-bucketing :30 offset")
	local slSub = Model.GetSlice("all", "24h", econ)
	check(#slSub.points == 2 and slSub.points[1].day == tostring(tSubA) and slSub.points[2].day == tostring(tSubB)
		and slSub.points[1].day ~= slSub.points[2].day and slSub.points[1].label ~= slSub.points[2].label,
		"UI-070: Sub-hour polls keep unique tostring(ts) point.day and TZ-aware point.label")

	-- Sparse multi-week series in 24h zoom must NOT pull multi-week points into 24h
	local tW1 = utcHourBase
	local tW2 = utcHourBase + 7 * 86400
	local tW3 = utcHourBase + 14 * 86400
	local sparseWeekMacro = string.format(
		"return {v=4,updatedAt=%d,latestTs=%d,windowDays=30,ts={%d,%d,%d},segs={\"all\"},"
		.. "d={all={cur={idx10=1050,lots=100,vel=10,act=20,mood1000=0,mLbl=\"Balanced\",mov=5},"
		.. "idx10={900,1000,1050},bLo10={950,950,950},bHi10={1050,1050,1050},lots={100,100,100},lLo={80,80,80},lHi={120,120,120},"
		.. "vel={10,10,10},newQ={10,10,10},sold={10,10,10},canc={0,0,0},exp={0,0,0},act={20,20,20},mood1000={0,0,0},mov={5,5,5}}}}",
		tW3, tW3, tW1, tW2, tW3
	)
	ns.IngestSnapshotData("CLEARED", econ, "1")
	ns.IngestSnapshotData("META", econ, "return {v=4,updatedAt=" .. tostring(tW3) .. ",itemCount=10,heatmapCount=0,tz=\"UTC\",source=\"Test\"}")
	ns.IngestSnapshotData("MACRO", econ, sparseWeekMacro)
	Model.InvalidateCache()
	local slWeek24 = Model.GetSlice("all", "24h", econ)
	local slWeek30 = Model.GetSlice("all", "30d", econ)
	check(#slWeek24.points == 1 and slWeek24.points[1].ts == tW3,
		"UI-070: resolveZoomStartIndex does not pull multi-week points into 24h (got " .. tostring(#slWeek24.points) .. ")")
	check(#slWeek30.points == 3 and slWeek30.points[1].day ~= slWeek30.points[2].day and slWeek30.points[2].day ~= slWeek30.points[3].day,
		"UI-070: Multi-week same-weekday points retain unique point.day keys")
end

-- 13c. UI-071(1): Shared v<=3 compat Market Mood matches across 24h/7d/30d, Compare, Deep Analysis, and HourlyCycleProfile
do
	local utcHourBase = math.floor(baseTs / 3600) * 3600
	local tsV3, nV3 = {}, 240
	local idxV3, bLoV3, bHiV3, lotsV3, lLoV3, lHiV3, velV3, newV3, soldV3, cancV3, expV3, actV3, moodV3, movV3 =
		{}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}
	for i = 1, nV3 do
		tsV3[i] = tostring(utcHourBase + (i - 1) * 3600)
		local isLast = (i == nV3)
		idxV3[i] = tostring(isLast and 810 or 1000)
		bLoV3[i] = "950"; bHiV3[i] = "1050"
		lotsV3[i] = tostring(isLast and 5200 or 2000)
		lLoV3[i] = "1800"; lHiV3[i] = "2400"
		velV3[i] = "100"; newV3[i] = "2400"; soldV3[i] = "1000"; cancV3[i] = "200"; expV3[i] = "200"; actV3[i] = "3800"
		moodV3[i] = "480"
		movV3[i] = "30"
	end
	local v3ConsistencyMacro = string.format(
		"return {v=3,updatedAt=%s,latestTs=%s,windowDays=30,ts={%s},segs={\"all\"},d={all={cur={idx10=1090,pZH100=0,pZ7100=0,pReg=\"Normal\",lots=5200,sZH100=0,sZ7100=0,sReg=\"High\",vel=100,vZH100=0,vReg=\"Normal\",act=3800,mood1000=480,mLbl=\"Seller's Market\",mov=30},idx10={%s},bLo10={%s},bHi10={%s},lots={%s},lLo={%s},lHi={%s},vel={%s},newQ={%s},sold={%s},canc={%s},exp={%s},act={%s},mood1000={%s},mov={%s}}}}",
		tsV3[nV3], tsV3[nV3], table.concat(tsV3, ","),
		table.concat(idxV3, ","), table.concat(bLoV3, ","), table.concat(bHiV3, ","),
		table.concat(lotsV3, ","), table.concat(lLoV3, ","), table.concat(lHiV3, ","),
		table.concat(velV3, ","), table.concat(newV3, ","), table.concat(soldV3, ","),
		table.concat(cancV3, ","), table.concat(expV3, ","), table.concat(actV3, ","),
		table.concat(moodV3, ","), table.concat(movV3, ",")
	)
	ns.IngestSnapshotData("CLEARED", econ, "1")
	ns.IngestSnapshotData("META", econ, "return {v=3,updatedAt=" .. tsV3[nV3] .. ",itemCount=100,heatmapCount=0,tz=\"UTC\",source=\"Test\"}")
	ns.IngestSnapshotData("MACRO", econ, v3ConsistencyMacro)
	Model.InvalidateCache()
	local m24 = Model.GetSlice("all", "24h", econ).cur.mood
	local m7d = Model.GetSlice("all", "7d", econ).cur.mood
	local m30 = Model.GetSlice("all", "30d", econ).cur.mood
	local mCmp = Model.GetCompareRows("7d", econ)[1].cur.mood
	local mDa = Model.GetDeepAnalysisMacroSummary(999999, econ).mood
	check(m24 <= -0.15 and math.abs(m24 - m7d) < 1e-9 and math.abs(m24 - m30) < 1e-9
		and math.abs(m24 - mCmp) < 1e-9 and math.abs(m24 - mDa) < 1e-9,
		string.format("UI-071(1): v<=3 compat mood matches across 24h/7d/30d/Compare/DA (%.4f/%.4f/%.4f/%.4f/%.4f)", m24, m7d, m30, mCmp, mDa))
	local cycV3 = Model.GetHourlyCycleProfile("all", econ, "7d")
	local sawRecomputedCycleMood = false
	for _, cp in ipairs(cycV3) do
		if cp.count > 0 and cp.mood < 0 then sawRecomputedCycleMood = true; break end
	end
	check(sawRecomputedCycleMood, "UI-071(1): GetHourlyCycleProfile applies useCompatMood on v<=3 instead of raw bogus mood1000=+0.48")
end

-- 13d. UI-071(2) & UI-082: View 2 consistent bar metric, Buyer=Green/Seller=Red netCol, unified 24h domain + empty {} guard
do
	local utcHourBase = math.floor(baseTs / 3600) * 3600
	local tH1 = utcHourBase
	local tH2 = utcHourBase + 3600
	local tH3 = utcHourBase + 2 * 3600
	local cycleMetricMacro = string.format(
		"return {v=4,updatedAt=%d,latestTs=%d,windowDays=30,ts={%d,%d,%d},segs={\"all\"},"
		.. "d={all={cur={idx10=1020,lots=200,vel=50,act=501,mood1000=0,mLbl=\"Balanced\",mov=10},"
		.. "idx10={980,1010,1050},bLo10={950,950,950},bHi10={1050,1050,1050},lots={200,200,200},lLo={150,150,150},lHi={250,250,250},"
		.. "vel={0,1,80},newQ={500,500,10},sold={0,1,60},canc={0,0,20},exp={0,0,10},act={500,501,100},mood1000={-200,-100,250},mov={10,10,10}}}}",
		tH3, tH3, tH1, tH2, tH3
	)
	ns.IngestSnapshotData("CLEARED", econ, "1")
	ns.IngestSnapshotData("META", econ, "return {v=4,updatedAt=" .. tostring(tH3) .. ",itemCount=50,heatmapCount=0,tz=\"UTC\",source=\"Test\"}")
	ns.IngestSnapshotData("MACRO", econ, cycleMetricMacro)
	Model.InvalidateCache()
	rmView:SelectSegment("all")
	rmView:SelectZoom("7d")
	rmView:SelectView("cycle")
	rmView:Refresh(true)
	local _, hr1 = Pricing.ResolveDowHour(tH1, { tz = "UTC" })
	local _, hr2 = Pricing.ResolveDowHour(tH2, { tz = "UTC" })
	local _, hr3 = Pricing.ResolveDowHour(tH3, { tz = "UTC" })
	local fbAll = rmView._cycleBot._lastBars or {}
	check(fbAll[hr1 + 1].value == 500 and fbAll[hr2 + 1].value == 501,
		string.format("UI-071(2): View 2 bar metric is continuous (500 -> 501, no 500x cliff; got %.1f -> %.1f)",
			tonumber(fbAll[hr1 + 1] and fbAll[hr1 + 1].value) or -1, tonumber(fbAll[hr2 + 1] and fbAll[hr2 + 1].value) or -1))
	withTooltipSpy(function()
		local hBuy = rmView._cycleBot._hits[hr2 + 1]
		hBuy:GetScript("OnEnter")(hBuy)
		hBuy:GetScript("OnLeave")(hBuy)
	end)
	local buyNetGreen = false
	for _, r in ipairs(tipSpy.rows) do
		if type(r.l) == "string" and r.l:find("Net Stock Flow", 1, true) and r.lg > r.lr then buyNetGreen = true end
	end
	check(buyNetGreen, "UI-071(2): Positive Net Stock Flow (stock building) colored green (Buyer-favorable)")
	withTooltipSpy(function()
		local hSell = rmView._cycleBot._hits[hr3 + 1]
		hSell:GetScript("OnEnter")(hSell)
		hSell:GetScript("OnLeave")(hSell)
	end)
	local sellNetRed = false
	for _, r in ipairs(tipSpy.rows) do
		if type(r.l) == "string" and r.l:find("Net Stock Flow", 1, true) and r.lr > r.lg then sellNetRed = true end
	end
	check(sellNetRed, "UI-071(2): Negative Net Stock Flow (stock draining) colored red (Seller-favorable)")

	check(rmView._cycleTop._rawPointCount == 24 and rmView._cycleBot._rawPointCount == 24,
		"UI-082: Sparse Cycle chart preserves unified 24-hour domain on cycleTop & cycleBot (got "
		.. tostring(rmView._cycleTop._rawPointCount) .. "/" .. tostring(rmView._cycleBot._rawPointCount) .. ")")
	local emptyHrIdx = ((hr3 + 3) % 24) + 1
	local topHitSync = rmView._cycleTop._hits[emptyHrIdx]
	check(topHitSync ~= nil, "UI-082: cycleTop exposes 24 hourly hit zones matching cycleBot")
	withTooltipSpy(function()
		topHitSync:GetScript("OnEnter")(topHitSync)
		check(rmView._cycleBot._activeHoverIdx == emptyHrIdx,
			string.format("UI-082: Hovering cycleTop hour %d syncs cycleBot hour %d (got %s)", emptyHrIdx, emptyHrIdx, tostring(rmView._cycleBot._activeHoverIdx)))
		topHitSync:GetScript("OnLeave")(topHitSync)
	end)
	local sawNoSamplesTip = false
	for _, r in ipairs(tipSpy.rows) do
		if type(r.r) == "string" and r.r:find("No samples", 1, true) then sawNoSamplesTip = true end
	end
	check(sawNoSamplesTip, "UI-082: Hovering empty hour on cycleTop shows 'No samples' instead of fabricated 100.0")

	local origGetCycle = Model.GetHourlyCycleProfile
	Model.GetHourlyCycleProfile = function()
		local zeroProf = {}
		for h = 0, 23 do
			local lbl = string.format("%02d:00", h)
			zeroProf[h + 1] = { hour = h, day = lbl, label = lbl, sortKey = h, count = 0, value = nil, idx = nil, lots = 0, vel = 0, newQ = 0, sold = 0, canc = 0, exp = 0, act = 0, mood = 0 }
		end
		return zeroProf, Model.GetSlice("all", "7d", econ)
	end
	rmView:Refresh(true)
	Model.GetHourlyCycleProfile = origGetCycle
	check(#(rmView._cycleTop._lastSeries or {}) == 0 and rmView._cycleTop.empty:IsShown(),
		"UI-082: All-empty Cycle profile passes {} to cycleTop:SetData (empty state, no fake 0.0 curve)")
end

-- 13e. UI-071(3) & UI-083(2): View 5 dual-axis Scarcity + tooltip moving invPctVsNorm/normLots to stock line & preserving unclamped scarcity
do
	local utcHourBase = math.floor(baseTs / 3600) * 3600
	local tH1, tH2, tH3 = utcHourBase, utcHourBase + 3600, utcHourBase + 2 * 3600
	local scarcityMacro = string.format(
		"return {v=4,updatedAt=%d,latestTs=%d,windowDays=30,ts={%d,%d,%d},segs={\"all\"},"
		.. "d={all={cur={idx10=1020,lots=1,vel=50,act=150,mood1000=400,mLbl=\"Seller's Market\",mov=10},"
		.. "idx10={980,1000,1020},bLo10={950,950,950},bHi10={1050,1050,1050},lots={2200,2000,1},lLo={2000,2000,2000},lHi={2500,2500,2500},"
		.. "vel={40,45,50},newQ={50,50,50},sold={40,45,50},canc={10,10,10},exp={10,10,10},act={110,115,120},mood1000={-100,0,400},mov={10,10,10}}}}",
		tH3, tH3, tH1, tH2, tH3
	)
	ns.IngestSnapshotData("CLEARED", econ, "1")
	ns.IngestSnapshotData("META", econ, "return {v=4,updatedAt=" .. tostring(tH3) .. ",itemCount=50,heatmapCount=0,tz=\"UTC\",source=\"Test\"}")
	ns.IngestSnapshotData("MACRO", econ, scarcityMacro)
	Model.InvalidateCache()
	local slInv = Model.GetSlice("all", "7d", econ)
	check(slInv.points[3].invSup == 250 and slInv.points[3].rawInvSup > 100000,
		"UI-071(3): Model preserves unclamped rawInvSup alongside clamped invSup=250")
	rmView:SelectView("inversion")
	rmView:Refresh(true)
	check(rmView._invTop._hasRightAxis == true, "UI-083(2): View 5 invTop enables right secondary Y-axis for Scarcity")
	local visRightY = 0
	for _, rl in ipairs(rmView._invTop._rightYAxisLabels or {}) do
		if rl and rl.IsShown and rl:IsShown() then visRightY = visRightY + 1 end
	end
	check(visRightY >= 2, "UI-083(2): View 5 invTop renders secondary right Y-axis labels for Scarcity (got " .. tostring(visRightY) .. ")")
	local leftTopTick = tonumber(rmView._invTop.yLabels[3]:GetText()) or 999
	check(leftTopTick < 150, "UI-083(2): View 5 left Price Index Y-axis stays tightly scaled to Price Index (top tick=" .. tostring(leftTopTick) .. " < 150)")
	local invHitLast = rmView._invTop._hits[3]
	withTooltipSpy(function()
		invHitLast:GetScript("OnEnter")(invHitLast)
		invHitLast:GetScript("OnLeave")(invHitLast)
	end)
	local scarRowR, stockRowR = "", ""
	for _, r in ipairs(tipSpy.rows) do
		if type(r.l) == "string" and r.l:find("Scarcity Score:", 1, true) then scarRowR = tostring(r.r or "") end
		if type(r.l) == "string" and r.l:find("Actual AH Stock:", 1, true) then stockRowR = tostring(r.r or "") end
	end
	check(scarRowR:find("-", 1, true) == nil and scarRowR:find("plotted 250", 1, true) ~= nil,
		"UI-071(3): View 5 Scarcity tooltip omits negative stock-delta and shows unclamped scarcity (got '" .. scarRowR .. "')")
	check(stockRowR:find("-100%", 1, true) ~= nil and stockRowR:find("norm", 1, true) ~= nil,
		"UI-071(3): View 5 Actual AH Stock tooltip displays invPctVsNorm and normLots (got '" .. stockRowR .. "')")
end

-- 13f. UI-083(1) & (3): Paired drag-zoom sync (Studio, Inversion, 2x2 Deck) & 30d zone peak value/time in tooltip & Y-bounds
do
	local utcHourBase = math.floor(baseTs / 3600) * 3600
	local ts720b, n720b = {}, 720
	local idx720b, bLo720b, bHi720b, lots720b, lLo720b, lHi720b, vel720b, new720b, sold720b, canc720b, exp720b, act720b, mood720b, mov720b =
		{}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}
	for i = 1, n720b do
		ts720b[i] = tostring(utcHourBase + (i - 1) * 3600)
		idx720b[i] = tostring((i == 200) and 780 or ((i == 500) and 1230 or 1000))
		bLo720b[i] = "950"; bHi720b[i] = "1050"
		lots720b[i] = tostring((i == 200) and 4200 or ((i == 500) and 1100 or 2200))
		lLo720b[i] = "1800"; lHi720b[i] = "2600"
		vel720b[i] = "60"; new720b[i] = "70"; sold720b[i] = "60"; canc720b[i] = "10"; exp720b[i] = "5"; act720b[i] = "145"
		mood720b[i] = tostring((i % 2 == 0) and 200 or -200)
		mov720b[i] = "25"
	end
	local payload720b = string.format(
		"return {v=4,updatedAt=%s,latestTs=%s,windowDays=30,ts={%s},segs={\"all\"},d={all={cur={idx10=1000,pZH100=0,pZ7100=0,pReg=\"Normal\",lots=2200,sZH100=0,sZ7100=0,sReg=\"Normal\",vel=60,vZH100=0,vReg=\"Normal\",act=145,mood1000=0,mLbl=\"Balanced\",mov=25},idx10={%s},bLo10={%s},bHi10={%s},lots={%s},lLo={%s},lHi={%s},vel={%s},newQ={%s},sold={%s},canc={%s},exp={%s},act={%s},mood1000={%s},mov={%s}}}}",
		ts720b[n720b], ts720b[n720b], table.concat(ts720b, ","),
		table.concat(idx720b, ","), table.concat(bLo720b, ","), table.concat(bHi720b, ","),
		table.concat(lots720b, ","), table.concat(lLo720b, ","), table.concat(lHi720b, ","),
		table.concat(vel720b, ","), table.concat(new720b, ","), table.concat(sold720b, ","),
		table.concat(canc720b, ","), table.concat(exp720b, ","), table.concat(act720b, ","),
		table.concat(mood720b, ","), table.concat(mov720b, ",")
	)
	ns.IngestSnapshotData("CLEARED", econ, "1")
	ns.IngestSnapshotData("META", econ, "return {v=4,updatedAt=" .. ts720b[n720b] .. ",itemCount=500,heatmapCount=0,tz=\"UTC\",source=\"Test\"}")
	ns.IngestSnapshotData("MACRO", econ, payload720b)
	Model.InvalidateCache()
	local sl30z = Model.GetSlice("all", "30d", econ)
	local buyBucketPt = nil
	for _, pt in ipairs(sl30z.points) do
		if pt.zone == "buy" then buyBucketPt = pt; break end
	end
	check(buyBucketPt ~= nil and buyBucketPt.bucketCount > 1 and math.abs(buyBucketPt.zoneIdx - 78.0) < 0.05 and type(buyBucketPt.zoneLabel) == "string",
		"UI-083(3): 30d downsampled zone bucket preserves peak zoneIdx=78.0, zoneLabel, and bucketCount > 1")

	rmView:SelectSegment("all")
	rmView:SelectZoom("30d")
	rmView:SelectView("studio")
	rmView:Refresh(true)
	local stLoTick = tonumber(rmView._studioTop.yLabels[1]:GetText()) or 999
	local stHiTick = tonumber(rmView._studioTop.yLabels[3]:GetText()) or 0
	check(stLoTick <= 78.0 and stHiTick >= 123.0,
		string.format("UI-083(3): 30d Studio Y-axis expands to cover zone peaks 78..123 (got %.1f..%.1f)", stLoTick, stHiTick))

	local tipLines30 = {}
	local fakeTip30 = {
		AddLine = function(_, s) tipLines30[#tipLines30 + 1] = tostring(s or "") end,
		AddDoubleLine = function(_, l, r) tipLines30[#tipLines30 + 1] = tostring(l or "") .. " " .. tostring(r or "") end,
	}
	rmView._studioTop._tipSettings.formatTooltip(fakeTip30, buyBucketPt.day, 1, nil, nil, buyBucketPt)
	local sawPeakZoneTip = false
	for _, ln in ipairs(tipLines30) do
		if ln:find("78.0 at " .. buyBucketPt.zoneLabel, 1, true) then sawPeakZoneTip = true end
	end
	check(sawPeakZoneTip, "UI-083(3): 30d Studio tooltip displays peak zone value (78.0) and timestamp")

	-- Paired drag-zoom sync: Studio top <-> bot
	rmView._studioTop:SetZoomRange({ 20, 80, rawCount = 168 })
	rmView._studioTop._onZoomRange({ 20, 80, rawCount = 168 })
	check(rmView._studioBot._zoomRange and rmView._studioBot._zoomRange[1] == 20 and rmView._studioBot._zoomRange[2] == 80,
		"UI-083(1): Studio top zoom syncs studioBot._zoomRange to {20, 80}")
	rmView._studioTop.resetZoom:GetScript("OnClick")(rmView._studioTop.resetZoom)
	check(rmView._studioTop._zoomRange == nil and rmView._studioBot._zoomRange == nil,
		"UI-083(1): Resetting Studio top zoom resets studioBot zoom cleanly")

	-- Paired drag-zoom sync: Inversion top <-> bot
	rmView:SelectView("inversion")
	rmView:Refresh(true)
	rmView._invTop:SetZoomRange({ 10, 60, rawCount = 168 })
	rmView._invTop._onZoomRange({ 10, 60, rawCount = 168 })
	check(rmView._invBot._zoomRange and rmView._invBot._zoomRange[1] == 10 and rmView._invBot._zoomRange[2] == 60,
		"UI-083(1): Inversion top zoom syncs invBot._zoomRange to {10, 60}")
	rmView._invTop.resetZoom:GetScript("OnClick")(rmView._invTop.resetZoom)
	check(rmView._invBot._zoomRange == nil, "UI-083(1): Resetting Inversion top zoom clears invBot zoom")

	-- Paired drag-zoom sync: 2x2 Deck all 4 quadrants
	rmView:SelectView("deck")
	rmView:Refresh(true)
	rmView._deckCharts[1]:SetZoomRange({ 30, 90, rawCount = 168 })
	rmView._deckCharts[1]._onZoomRange({ 30, 90, rawCount = 168 })
	check(rmView._deckCharts[2]._zoomRange and rmView._deckCharts[2]._zoomRange[1] == 30
		and rmView._deckCharts[3]._zoomRange and rmView._deckCharts[3]._zoomRange[2] == 90
		and rmView._deckCharts[4]._zoomRange and rmView._deckCharts[4]._zoomRange[1] == 30,
		"UI-083(1): Zooming Deck Q1 syncs zoom range across Q2, Q3, and Q4")
	rmView._deckCharts[1].resetZoom:GetScript("OnClick")(rmView._deckCharts[1].resetZoom)
	check(rmView._deckCharts[2]._zoomRange == nil and rmView._deckCharts[3]._zoomRange == nil and rmView._deckCharts[4]._zoomRange == nil,
		"UI-083(1): Resetting Deck Q1 zoom resets Q2, Q3, and Q4")
end

-- 15. Phase 4 Cleanup: UI-092 (shared PlainMoodText, zero-reverse FormatInt, ApplyLatestCompatMood, dead export removal)
do
	check(Model.MAX_SLICE_POINTS == nil, "UI-092: unused M.MAX_SLICE_POINTS export removed")
	check(type(Model.PlainMoodText) == "function", "UI-092: M.PlainMoodText exported")
	check(Model.PlainMoodText(-0.2) == "Good to Buy"
		and Model.PlainMoodText(0.2) == "Good to Sell"
		and Model.PlainMoodText(0) == "Balanced"
		and Model.PlainMoodText(nil, "Buyer's Market") == "Good to Buy"
		and Model.PlainMoodText(nil, "Seller's Market") == "Good to Sell",
		"UI-092: M.PlainMoodText matches numeric and label thresholds")
	check(rmView._H.plainMoodText(-0.2) == "Good to Buy" and rmView._H.plainMoodText(0.25) == "Good to Sell",
		"UI-092: UI H.plainMoodText delegates cleanly to M.PlainMoodText")

	check(type(Model.FormatInt) == "function", "UI-092: M.FormatInt exported")
	check(Model.FormatInt(0) == "0" and Model.FormatInt(-0.3) == "0"
		and Model.FormatInt(999) == "999" and Model.FormatInt(1000) == "1,000"
		and Model.FormatInt(123456) == "123,456" and Model.FormatInt(-1234567) == "-1,234,567"
		and Model.FormatInt(0 / 0) == "0" and Model.FormatInt(-1 / 0) == "0",
		"UI-092: M.FormatInt formats integers cleanly without reverse()")
	check(rmView._H.formatInt(1234567) == "1,234,567",
		"UI-092: UI H.formatInt delegates cleanly to M.FormatInt")

	check(type(Model.ApplyLatestCompatMood) == "function", "UI-092: M.ApplyLatestCompatMood exported")

	-- Direct empty-row builder in GetCompareRows when data has no ts
	local origGetData = Model.GetData
	Model.GetData = function() return nil, "Empty-Realm" end
	local emptyRows = Model.GetCompareRows("7d", "Empty-Realm")
	Model.GetData = origGetData
	check(type(emptyRows) == "table" and #emptyRows == #Model.SEGMENTS
		and emptyRows[1].hasData == false and #emptyRows[1].normPoints == 0,
		"UI-092: GetCompareRows builds empty segment rows directly without redundant GetSlice calls")
end

-- 16. Phase 5 UI-109: Contrast/Highlights/textBlue, Stock-regime moodColor, KPI hasData+LiveScan gates,
--     fallbackToAll propagation & badges, Guide layout/fallback/hidden-hide, Compare cmpBotH>=126 & layoutBars<500 & vsBtn relayout,
--     action-breakdown Sold Flow label, and strict Lua 5.1 bytecode caps (<=150 locals / <=40 upvalues).
do
	-- Restore full multi-segment MACRO first
	ns.IngestSnapshotData("CLEARED", econ, "1")
	ns.IngestSnapshotData("META", econ, "v=3,updatedAt=" .. tostring(tsArr[nPts]) .. ",itemCount=500,heatmapCount=100,source=Test")
	ns.IngestSnapshotData("MACRO", econ, macroBody)
	Model.InvalidateCache()
	app.setTab("realm_market")

	-- (1) Light-mode pal.textBlue, Buy/Sell spot palette colors, and Light HIGHLIGHT {0,0,0,0.06}
	if Theme and Theme.SetSkin and Theme.SetMode then
		Theme.SetSkin("standard", true)
		Theme.SetMode("light")
	end
	rmView:SelectSegment("herbs")
	rmView:SelectZoom("7d")
	rmView:SelectView("studio")
	rmView:Refresh(true)
	local lightPal = rmView._H.getPal()
	local resBlue = rmView._H.resolveBlue(lightPal)
	check(resBlue == lightPal.textBlue, "UI-109(1): H.resolveBlue prefers pal.textBlue in Light mode")
	local stLeg = rmView._studioTop._legendItems or {}
	check(stLeg[4] and stLeg[4].color == lightPal.accentGreen and stLeg[5] and stLeg[5].color == lightPal.accentRed,
		"UI-109(1): Studio Buy/Sell legend spots resolve from pal.accentGreen / pal.accentRed")
	local slLight = Model.GetSlice("herbs", "7d", econ)
	local buyZoneCol = slLight.zones and slLight.zones[1] and slLight.zones[1].color
	check(buyZoneCol == lightPal.accentGreen or buyZoneCol == lightPal.accentRed,
		"UI-109(1): Zone marker dots use active palette accentGreen/accentRed instead of hardcoded neon")
	local vbHl = rmView._viewBtns[1]._hlTex
	check(vbHl ~= nil, "UI-109(1): Pill button exposes _hlTex for theme-reactive highlight")
	if vbHl and vbHl._colorTexture then
		local ct = vbHl._colorTexture
		check(ct[1] == 0 and ct[2] == 0 and ct[3] == 0 and math.abs((ct[4] or 0) - 0.06) < 0.01,
			string.format("UI-109(1): Light-mode pill HIGHLIGHT tinted {0,0,0,0.06} (got %.2f,%.2f,%.2f,%.2f)", ct[1] or -1, ct[2] or -1, ct[3] or -1, ct[4] or -1))
	end
	rmView:SelectView("compare")
	rmView:Refresh(true)
	local cmpHl = rmView._cmpRows[1] and rmView._cmpRows[1]._hlTex
	check(cmpHl ~= nil, "UI-109(1): Compare row exposes _hlTex for theme-reactive highlight")
	if cmpHl and cmpHl._colorTexture then
		local ct = cmpHl._colorTexture
		check(ct[1] == 0 and ct[2] == 0 and ct[3] == 0 and math.abs((ct[4] or 0) - 0.06) < 0.01,
			string.format("UI-109(1): Light-mode compare row HIGHLIGHT tinted {0,0,0,0.06} (got %.2f,%.2f,%.2f,%.2f)", ct[1] or -1, ct[2] or -1, ct[3] or -1, ct[4] or -1))
	end

	-- (2) Stock-regime colors in H.moodColor ("thin"/"scarce" -> red, "high" -> green)
	local cThin, kThin = rmView._H.moodColor(lightPal, nil, "Thin")
	local cScarce, kScarce = rmView._H.moodColor(lightPal, nil, "Scarce")
	local cHigh, kHigh = rmView._H.moodColor(lightPal, nil, "High")
	check(cThin == lightPal.accentRed and kThin == "red", "UI-109(2): H.moodColor maps 'Thin' stock regime to red")
	check(cScarce == lightPal.accentRed and kScarce == "red", "UI-109(2): H.moodColor maps 'Scarce' stock regime to red")
	check(cHigh == lightPal.accentGreen and kHigh == "green", "UI-109(2): H.moodColor maps 'High' oversupply stock regime to green")

	-- (7) Action-breakdown tooltip row renamed to "Sold Flow (in Action) / h:"
	rmView:SelectView("studio")
	rmView:Refresh(true)
	local botHit = rmView._studioBot._hits and rmView._studioBot._hits[1]
	check(botHit ~= nil, "UI-109(7): Studio bottom bar chart exposes hit zone")
	withTooltipSpy(function()
		botHit:GetScript("OnEnter")(botHit)
		botHit:GetScript("OnLeave")(botHit)
	end)
	local sawSoldFlow = false
	for _, r in ipairs(tipSpy.rows) do
		if type(r.l) == "string" and r.l:find("Sold Flow (in Action) / h:", 1, true) then sawSoldFlow = true end
	end
	check(sawSoldFlow, "UI-109(7): Studio action breakdown tooltip uses 'Sold Flow (in Action) / h:'")

	-- (6) Compare cmpBotH >= 126px at compact height, drop 500px clamp in layoutBars, vsBtn._idealWidth + relayout on cmpSegKey change
	rmView:SelectView("compare")
	rmView:Refresh(true)
	rmView:Layout(440, 300, true)
	local cmpBotHCompact = rmView._cmpTable:GetHeight() or 0
	check(cmpBotHCompact >= 126, "UI-109(6): Compare table enforces cmpBotH >= 126px at compact height (got " .. tostring(cmpBotHCompact) .. ")")
	local rightEdge440 = 8
	for i = 1, #Model.SEGMENTS do
		rightEdge440 = rightEdge440 + (rmView._segBtns[i]:GetWidth() or 0) + ((i < #Model.SEGMENTS) and 2 or 0)
	end
	local vsLeft440 = 440 - 8 - (rmView._vsBtn:GetWidth() or 0)
	check(rightEdge440 < vsLeft440,
		string.format("UI-109(6): Narrow w=440 (<500px) SegBar lays out cleanly without 500px clamp overflow (segRight=%d < vsLeft=%d)", rightEdge440, vsLeft440))
	rmView:Layout(880, 580, true)
	local prevVsIdeal = rmView._vsBtn._idealWidth
	local prevVsLabel = rmView._vsBtn.fs:GetText()
	rmView._vsBtn:Click("LeftButton")
	check(rmView._vsBtn.fs:GetText() ~= prevVsLabel and type(rmView._vsBtn._idealWidth) == "number",
		"UI-109(6): Clicking vsBtn updates label and recomputes _idealWidth (" .. tostring(prevVsIdeal) .. " -> " .. tostring(rmView._vsBtn._idealWidth) .. ")")

	-- (4) fallbackToAll in GetDeepAnalysisMacroSummary (including no-data path) + Realm Market badges
	local origGetData109 = Model.GetData
	Model.GetData = function() return nil, econ end
	local daNoData = Model.GetDeepAnalysisMacroSummary(22786, econ)
	Model.GetData = origGetData109
	check(daNoData.hasData == false and daNoData.fallbackToAll == false,
		"UI-109(4): GetDeepAnalysisMacroSummary returns fallbackToAll=false on no-data path")

	local onlyAllMacro109 = "return {v=4,updatedAt=" .. tostring(tsArr[nPts]) .. ",latestTs=" .. tostring(tsArr[nPts])
		.. ",windowDays=30,ts={" .. table.concat(tsArr, ",") .. "},segs={\"all\"},d={all=" .. makeSegPayload(1000, 3200, false) .. "}}"
	ns.IngestSnapshotData("CLEARED", econ, "1")
	ns.IngestSnapshotData("META", econ, "v=3,updatedAt=" .. tostring(tsArr[nPts]) .. ",itemCount=500,heatmapCount=100,source=Test")
	ns.IngestSnapshotData("MACRO", econ, onlyAllMacro109)
	Model.InvalidateCache()
	rmView:SelectSegment("herbs")
	rmView:SelectView("studio")
	rmView:Refresh(true)
	local studioTitleFb = rmView._studioTop.title:GetText() or ""
	check(studioTitleFb:find("All Realm fallback", 1, true) ~= nil,
		"UI-109(4): Studio title badges fallbackToAll cleanly (got '" .. studioTitleFb .. "')")
	local daFbAll109 = Model.GetDeepAnalysisMacroSummary(22786, econ)
	check(daFbAll109.hasData == true and daFbAll109.fallbackToAll == true,
		"UI-109(4): GetDeepAnalysisMacroSummary propagates fallbackToAll=true when segment falls back to all")

	-- (3) KPIs & tooltips gated on sl.hasData + Live Scan (needs Snapshots)
	ns.IngestSnapshotData("CLEARED", econ, "1")
	Model.InvalidateCache()
	local savedPrices109 = MerchantMasterDB.ahPrices and MerchantMasterDB.ahPrices[econ]
	MerchantMasterDB.ahPrices = MerchantMasterDB.ahPrices or {}
	MerchantMasterDB.ahPrices[econ] = { [22786] = { price = 15000, qty = 240, numAuctions = 12, historical = 14000, updatedAt = baseTs } }
	rmView:Refresh(true)
	check(rmView._kpis[3].valFs:GetText() == "-" and rmView._kpis[3].subFs:GetText() == "Live Scan (needs Snapshots)",
		"UI-109(3): Live Scan fallback KPI #3 shows '-' and 'Live Scan (needs Snapshots)' instead of '0/h'")
	withTooltipSpy(function()
		rmView._kpis[3]:GetScript("OnEnter")(rmView._kpis[3])
		rmView._kpis[3]:GetScript("OnLeave")(rmView._kpis[3])
	end)
	local sawLiveScanTip = false
	for _, r in ipairs(tipSpy.rows) do
		if type(r.r) == "string" and r.r:find("Live Scan (needs Snapshots)", 1, true) then sawLiveScanTip = true end
	end
	check(sawLiveScanTip, "UI-109(3): Live Scan fallback KPI #3 tooltip explains 'Live Scan (needs Snapshots)'")

	MerchantMasterDB.ahPrices[econ] = {}
	Model.InvalidateCache()
	rmView:Refresh(true)
	for ki = 1, 4 do
		withTooltipSpy(function()
			rmView._kpis[ki]:GetScript("OnEnter")(rmView._kpis[ki])
			rmView._kpis[ki]:GetScript("OnLeave")(rmView._kpis[ki])
		end)
		local sawNoDataTip = false
		for _, r in ipairs(tipSpy.rows) do
			if type(r.r) == "string" and r.r:find("No Realm Market Data", 1, true) then sawNoDataTip = true end
		end
		check(sawNoDataTip, "UI-109(3): Empty-data KPI #" .. ki .. " tooltip gates on sl.hasData ('No Realm Market Data')")
	end
	MerchantMasterDB.ahPrices[econ] = savedPrices109

	-- (5) Guide modal fallback styling, clean scroll derivation, and hidden-hide restyling only helpBtn
	local origCreateFloat = Theme and Theme.CreateFloatingWindow
	if Theme then Theme.CreateFloatingWindow = nil end
	local fbModal = rmView._H.buildGuideModal(rmView, Model)
	if Theme then Theme.CreateFloatingWindow = origCreateFloat end
	check(fbModal ~= nil and (fbModal._fbSurf ~= nil or fbModal._fbBg ~= nil) and fbModal._fbTitleFs ~= nil,
		"UI-109(5): Fallback guide modal creates styled surface/background and title")
	check(type(fbModal._layoutGuide) == "function" and type(fbModal._maxScroll) == "number",
		"UI-109(5): Guide modal exposes dynamic layoutGuide and derived _maxScroll")

	-- Bytecode cap audit (<= 150 locals, <= 40 upvalues) on RealmMarketModel.lua & UI_RealmMarket.lua
	local function inspectLua51Bytecode(filePath)
		local fn, err = loadfile(filePath)
		check(fn ~= nil, "Bytecode compile " .. filePath .. ": " .. tostring(err))
		local dump = string.dump(fn)
		local intSize, sizeT, instSize, numSize = dump:byte(8), dump:byte(9), dump:byte(10), dump:byte(11)
		local pos = 13
		local function readU8() local b = dump:byte(pos); pos = pos + 1; return b end
		local function readInt(sz)
			local v = 0
			for i = 0, sz - 1 do v = v + dump:byte(pos + i) * (256 ^ i) end
			pos = pos + sz
			return v
		end
		local function skipStr() local n = readInt(sizeT); pos = pos + n end
		local maxLocals, maxUpvalues = 0, 0
		local function readProto()
			skipStr(); readInt(intSize); readInt(intSize)
			local nups, numparams = readU8(), readU8()
			readU8(); readU8()
			if nups > maxUpvalues then maxUpvalues = nups end
			local codeN = readInt(intSize)
			pos = pos + codeN * instSize
			local constN = readInt(intSize)
			for _ = 1, constN do
				local t = readU8()
				if t == 1 then pos = pos + 1 elseif t == 3 then pos = pos + numSize elseif t == 4 then skipStr() end
			end
			local subN = readInt(intSize)
			for _ = 1, subN do readProto() end
			local lineN = readInt(intSize)
			pos = pos + lineN * intSize
			local locN = readInt(intSize)
			local events = {}
			for _ = 1, locN do
				skipStr()
				local spc, epc = readInt(intSize), readInt(intSize)
				events[#events + 1] = { pc = spc, d = 1 }
				events[#events + 1] = { pc = epc + 1, d = -1 }
			end
			table.sort(events, function(a, b) if a.pc ~= b.pc then return a.pc < b.pc end return a.d < b.d end)
			local cur = numparams
			if cur > maxLocals then maxLocals = cur end
			for i = 1, #events do cur = cur + events[i].d; if cur > maxLocals then maxLocals = cur end end
			local upNameN = readInt(intSize)
			for _ = 1, upNameN do skipStr() end
		end
		readProto()
		return maxLocals, maxUpvalues
	end
	local rmLoc, rmUp = inspectLua51Bytecode(addonDir .. "RealmMarketModel.lua")
	local uiLoc, uiUp = inspectLua51Bytecode(addonDir .. "UI_RealmMarket.lua")
	print(string.format("BYTECODE_CAPS RealmMarketModel.lua locals=%d/150 upvalues=%d/40", rmLoc, rmUp))
	print(string.format("BYTECODE_CAPS UI_RealmMarket.lua locals=%d/150 upvalues=%d/40", uiLoc, uiUp))
	check(rmLoc <= 150 and rmUp <= 40, string.format("UI-109 Bytecode: RealmMarketModel.lua within caps (%d/150 locals, %d/40 upvalues)", rmLoc, rmUp))
	check(uiLoc <= 150 and uiUp <= 40, string.format("UI-109 Bytecode: UI_RealmMarket.lua within caps (%d/150 locals, %d/40 upvalues)", uiLoc, uiUp))
end

print(string.format("Realm Market suite: %d assertions passed", hostEnv.assertions()))
