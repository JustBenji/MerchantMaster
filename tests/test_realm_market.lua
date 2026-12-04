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
local macroBody = "return {v=3,updatedAt=" .. tostring(tsArr[nPts]) .. ",latestTs=" .. tostring(tsArr[nPts])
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
check(#sl24.points == 25, "24h zoom slices trailing 24h window (25 inclusive hourly points), got " .. tostring(#sl24.points))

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

for _, vDef in ipairs(Model.VIEWS) do
	rmView:SelectView(vDef.key)
	local st = rmView:GetState()
	check(st.viewKey == vDef.key, "Switched to Realm Market view: " .. vDef.key)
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

-- Theme reactivity test
if Theme and Theme.SetMode then
	Theme.SetMode("light")
	Theme.SetMode("dark")
end
if Theme and Theme.SetSkin then
	Theme.SetSkin("human")
	Theme.SetSkin("goblin")
end
check(rmView:GetState().viewKey == "deck", "UI_RealmMarket survives theme and skin switches cleanly")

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

-- 6. Standalone fallback test when MACRO snapshots are cleared
ns.IngestSnapshotData("CLEARED", econ, "1")
Model.InvalidateCache()
MerchantMasterDB = MerchantMasterDB or {}
MerchantMasterDB.ahPrices = MerchantMasterDB.ahPrices or {}
MerchantMasterDB.ahPrices[econ] = MerchantMasterDB.ahPrices[econ] or {}
MerchantMasterDB.ahPrices[econ][22786] = { price = 15000, qty = 240, historical = 14000, updatedAt = baseTs }
local fbSlice = Model.GetSlice("herbs", "7d", econ)
check(fbSlice.isFallback == true and fbSlice.hasData == true and fbSlice.cur.lots == 240,
	"Standalone fallback builds single-pass live macro metrics when MACRO chunks absent")

print(string.format("Realm Market suite: %d assertions passed", hostEnv.assertions()))
