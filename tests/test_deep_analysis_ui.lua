-- End-to-End UI Suite for Unified Deep Analysis + Concept B/C Time-of-Day Heatmaps
-- Covers Super List inline 24h heat strip + compact 7x24 popover, Quick Look "Deep Analysis >"
-- across recipe/dashboard/writs/crates/forged, full Deep Analysis sections, reagent drill-down
-- stack + < Return restoration, non-persistence of activeTab, and Dark/Light + 5 Warcraft skins.
local testsDir = (debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./"
local ns, createdFrames, hostEnv = dofile(testsDir .. "host_fixture.lua")

local assertions = 0
local function check(ok, msg)
    assertions = assertions + 1
    if not ok then
        error("DEEP ANALYSIS E2E FAIL [" .. assertions .. "]: " .. tostring(msg), 2)
    end
end

local function plain(s)
    return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""))
end
local function btnText(btn)
    if not btn then return "" end
    local direct = btn.GetText and btn:GetText() or ""
    if direct ~= "" then return plain(direct) end
    local fs = btn.fs or btn.text
    if fs and fs.GetText then
        local t = fs:GetText()
        if t and t ~= "" then return plain(t) end
    end
    return ""
end

local app = assert(ns.app, "ns.app must exist")
local provider = assert(ns.SuperList, "ns.SuperList must exist")
local Theme = assert(ns.Theme, "ns.Theme must exist")
local DA = assert(ns.DeepAnalysis, "ns.DeepAnalysis must exist")
local db = assert(MerchantMasterDB, "MerchantMasterDB must exist")

-- 0. Startup lazy-build & public API invariants
check(DA.GetState and DA.GetState().built == false, "Deep Analysis screen must be lazy-built (0ms startup)")
check(type(app.openDeepAnalysis) == "function", "app.openDeepAnalysis must be defined")
check(type(app.returnFromDeepAnalysis) == "function", "app.returnFromDeepAnalysis must be defined")
check(type(MerchantMasterAPI.OpenDeepAnalysis) == "function", "MerchantMasterAPI.OpenDeepAnalysis must be exported")
check(type(MerchantMasterAPI.ReturnFromDeepAnalysis) == "function", "MerchantMasterAPI.ReturnFromDeepAnalysis must be exported")
check(type(provider.CloseHeatPopover) == "function" and ns.CloseSuperListHeatPopover == nil,
    "Super List exposes provider.CloseHeatPopover and retires dead ns.CloseSuperListHeatPopover")

-- Seed realistic market, daily history, ledger, and 7x24 snapshot data for Flask of Supreme Power (13512) + Black Lotus (13468)
local nowTs = 1795300000
local origTime = _G.time
_G.time = function() return nowTs end

local econ = ns.CurrentEconomyInfo().effectiveKey
local day = math.floor(nowTs / 86400)
db.ahPrices = db.ahPrices or {}
db.ahPrices[econ] = db.ahPrices[econ] or {}
db.ahDaily = db.ahDaily or {}
db.ahDaily[econ] = db.ahDaily[econ] or {}

local seedPrices = {
    [13512] = { 610000, 622000, 618000, 640000, 652000, 672000, 685000 }, -- Flask of Supreme Power
    [13468] = { 320000, 326000, 330000, 344000, 355000, 370000, 382000 }, -- Black Lotus
    [13463] = { 4600, 4550, 4500, 4420, 4380, 4280, 4200 },               -- Dreamfoil
    [13465] = { 7300, 7400, 7450, 7550, 7600, 7700, 7800 },               -- Mountain Silversage
    [13521] = { 1450000, 1410000, 1380000, 1340000, 1300000, 1260000, 1220000 }, -- Recipe: Flask of Supreme Power
    [8925]  = { 500, 500, 500, 500, 500, 500, 500 },                      -- Crystal Vial
}
for id, series in pairs(seedPrices) do
    local buckets = {}
    for i = 1, 7 do
        buckets[i] = { d = day - 7 + i, lastP = series[i], lastQ = 24 - i, at = nowTs - (7 - i) * 86400 }
    end
    db.ahDaily[econ][id] = buckets
    db.ahPrices[econ][id] = { price = series[7], qty = 17, at = nowTs - 120 }
end

local B32 = "0123456789ABCDEFGHIJKLMNOPQRSTUV"
local function encB32(num)
    num = math.floor(tonumber(num) or 0)
    if num <= 0 then return "0" end
    local d = {}
    while num > 0 do
        local rem = num % 32
        d[#d + 1] = string.sub(B32, rem + 1, rem + 1)
        num = math.floor(num / 32)
    end
    local out = {}
    for i = #d, 1, -1 do out[#out + 1] = d[i] end
    return table.concat(out)
end

local function makeHeatPayloads(itemID, basePrice)
    local h24 = {}
    local cells = {}
    for dow = 1, 7 do
        for hr = 0, 23 do
            local mult = (hr <= 5 and 0.78) or (hr <= 11 and 0.92) or (hr <= 16 and 1.00) or (hr <= 20 and 1.18) or 1.35
            if dow >= 6 then mult = mult * 1.04 end
            local avgP = math.floor(basePrice * mult + 0.5)
            local minP = math.floor(avgP * 0.91 + 0.5)
            local qty = (hr <= 5) and 42 or ((hr >= 18) and 8 or 22)
            local slot = (dow - 1) * 24 + hr
            cells[#cells + 1] = tostring(slot) .. "=" .. encB32(avgP) .. "," .. encB32(minP) .. "," .. encB32(qty) .. ",4"
            if dow == 1 then h24[hr + 1] = encB32(avgP) end
        end
    end
    local bbSlot = 3 -- Mon 03:00
    local bsSlot = 6 * 24 + 21 -- Sun 21:00
    local bbP = math.floor(basePrice * 0.78 + 0.5)
    local bsP = math.floor(basePrice * 1.35 * 1.04 + 0.5)
    local latest = string.format("%d:%s,%s,%s,%s,%s,%s",
        itemID, encB32(math.floor(basePrice * 0.93 + 0.5)), encB32(basePrice), encB32(basePrice),
        encB32(17), encB32(nowTs - 600), encB32(basePrice))
    local heat24 = string.format("%d:%s,%s,%s,%s,%s,%d,%s,%d,%s|%s",
        itemID, encB32(basePrice), encB32(basePrice), encB32(22), encB32(15), encB32(672),
        bbSlot, encB32(bbP), bsSlot, encB32(bsP), table.concat(h24, ","))
    local heat7x24 = tostring(itemID) .. ":" .. table.concat(cells, "|")
    return latest, heat24, heat7x24
end

ns.snapshotRaw = {}
ns.snapshotParsed = {}
ns.snapshotHeatmapCache = {}
local l1, h1, m1 = makeHeatPayloads(13512, 685000)
local l2, h2, m2 = makeHeatPayloads(13468, 382000)
_G.MERCHANTMASTER_LOAD_SNAPSHOTS("META", econ,
    string.format([[return {v=1,updatedAt=%d,source="tsm_csv",windowDays=30,itemCount=2,heatmapCount=2,velocityCount=1,regSaleCount=1,velocityObsHours=24}]], nowTs - 600))
_G.MERCHANTMASTER_LOAD_SNAPSHOTS("LATEST", econ, l1 .. ";" .. l2)
_G.MERCHANTMASTER_LOAD_SNAPSHOTS("HEAT24", econ, h1 .. ";" .. h2)
_G.MERCHANTMASTER_LOAD_SNAPSHOTS("HEAT7X24", econ, m1 .. ";" .. m2)
_G.MERCHANTMASTER_LOAD_SNAPSHOTS("VELOCITY", econ,
    "13512:" .. encB32(3500) .. "," .. encB32(24) .. "," .. encB32(3) .. "," .. encB32(25))
_G.MERCHANTMASTER_LOAD_SNAPSHOTS("REGSALE", econ,
    "13512:" .. encB32(685000) .. "," .. encB32(12000) .. "," .. encB32(450))
ns.InvalidatePriceCache()

check(ns.Pricing.GetItemHeatStrip24h(13512) ~= nil, "Flask 24h heat strip must load from snapshot")
check(ns.Pricing.GetItemHeatmap(13512) ~= nil, "Flask 7x24 heatmap must load from snapshot")
check(ns.Pricing.GetItemHeatStrip24h(13468) ~= nil, "Black Lotus 24h heat strip must load from snapshot")

-- Timer drain helper for Super List async presentation
local queued = {}
local origAfter = C_Timer.After
C_Timer.After = function(_, fn)
    if type(fn) == "function" then queued[#queued + 1] = fn end
end
local function drain()
    local n = 0
    while #queued > 0 do
        local fn = table.remove(queued, 1)
        fn()
        n = n + 1
        assert(n < 15000, "timer drain exceeded limit")
    end
end

-- Set up bounded scrollbox pool for Super List
local tbl = assert(app.ui.recipesTable, "recipesTable must exist")
local box = tbl.scrollBox
local pool, capacity = {}, 18
box._frames = pool
box.GetHeight = function() return capacity * app.ui.ROW_H end
local scrollPctValue = 0.25
function box:GetScrollPercentage() return scrollPctValue end
function box:SetScrollPercentage(v) scrollPctValue = v end
local function renderBox()
    if not box._dp then return end
    local items = box._dp:GetCollection()
    for i = 1, math.min(capacity, #items) do
        local r = pool[i]
        if not r then
            r = CreateFrame("Button", nil, box)
            pool[i] = r
        end
        r:Show()
        box._view._initFn(r, items[i])
    end
    for i = math.min(capacity, #items) + 1, #pool do pool[i]:Hide() end
    box._frames = pool
end
function box:SetDataProvider(dp) self._dp = dp; renderBox() end
function box:FullUpdate() renderBox() end

-- 1. Super List Concept C: inline 24h heat strip, hover tooltip, Left-Click compact popover, Right-Click Deep Analysis
local flaskRow, origSkin, origMode
do
app.panel:Show()
app.setTab("recipes")
app.ui.searchBox:SetText("Flask of Supreme Power")
app.refresh()
drain()

local flaskFrame
for _, rf in ipairs(pool) do
    if rf:IsShown() and rf.data and rf.data.outputItemID == 13512 then
        flaskFrame = rf
        flaskRow = rf.data
        break
    end
end
check(flaskFrame ~= nil and flaskRow ~= nil, "Flask of Supreme Power must render in Super List")

local heatCell = flaskFrame.cellGroup and flaskFrame.cellGroup.cellsByKey and flaskFrame.cellGroup.cellsByKey.demandSort
check(heatCell ~= nil, "Heat (demandSort) cell must exist")
check(heatCell.heatStrip ~= nil and heatCell._heatStripBound == true, "Flask Heat cell must bind inline 24h heatStrip")
check(heatCell.heatStrip.frame:IsShown(), "Flask inline 24h heatStrip frame must be shown")
local segsShown = 0
for h = 0, 23 do
    if heatCell.heatStrip.segments[h] and heatCell.heatStrip.segments[h]:IsShown() then
        segsShown = segsShown + 1
    end
end
check(segsShown == 24, "Inline 24h heat strip must display all 24 pooled segments, got " .. segsShown)
check(heatCell.heatStrip.nowTick:IsShown(), "Inline 24h heat strip must display nowTick")
check(heatCell._fsOffsetY == 2, "Heat cell label must shift +2px upward when strip is bound")

-- Verify a non-snapshot recipe leaves heat strip hidden (baseline preserved)
app.ui.searchBox:SetText("Minor Healing Potion")
app.refresh()
drain()
local plainFrame
for _, rf in ipairs(pool) do
    if rf:IsShown() and rf.data and rf.data.outputItemID ~= 13512 and rf.data.outputItemID ~= 13468 then
        plainFrame = rf
        break
    end
end
check(plainFrame ~= nil, "Non-snapshot recipe row must render")
local plainHeatCell = plainFrame.cellGroup.cellsByKey.demandSort
check(plainHeatCell._heatStripBound == false and not plainHeatCell.heatStrip.frame:IsShown(),
    "Row without snapshot data must keep heatStrip cleared and hidden")
check(plainHeatCell:GetScript("OnEnter") == nil,
    "Row without snapshot heat strip must detach demandSort OnEnter tooltip handler (host_suite:934 contract)")

-- Switch back to Flask row for hover + popover + Right-Click tests
app.ui.searchBox:SetText("Flask of Supreme Power")
app.refresh()
drain()
flaskFrame, flaskRow = nil, nil
for _, rf in ipairs(pool) do
    if rf:IsShown() and rf.data and rf.data.outputItemID == 13512 then
        flaskFrame, flaskRow = rf, rf.data
        break
    end
end
check(flaskFrame ~= nil, "Flask row must re-appear")
heatCell = flaskFrame.cellGroup.cellsByKey.demandSort

-- Hover on Heat cell: dark GameTooltip, zero GetItemHeatmap decode
local heatmapDecodes = 0
local origGetHeatmap = ns.Pricing.GetItemHeatmap
ns.Pricing.GetItemHeatmap = function(...)
    heatmapDecodes = heatmapDecodes + 1
    return origGetHeatmap(...)
end
local onEnter = heatCell:GetScript("OnEnter")
check(type(onEnter) == "function", "Heat cell must have OnEnter script")
onEnter(heatCell)
check(heatmapDecodes == 0, "Heat cell OnEnter must use O(1) strip without decoding GetItemHeatmap")
check(GameTooltip:IsShown(), "Heat cell OnEnter must show GameTooltip")
local tipJoined = table.concat(GameTooltip._lines or {}, "\n")
check(tipJoined:find("Best Buy", 1, true) ~= nil, "Heat cell tooltip must show Best Buy")
check(tipJoined:find("Best Sell", 1, true) ~= nil, "Heat cell tooltip must show Best Sell")
check(tipJoined:find("Click: 7x24 heatmap | Right-Click: Deep Analysis", 1, true) ~= nil,
    "Heat cell tooltip must show click/right-click hint")
local onLeave = heatCell:GetScript("OnLeave")
if onLeave then onLeave(heatCell) end
check(not GameTooltip:IsShown(), "Heat cell OnLeave must hide GameTooltip")
ns.Pricing.GetItemHeatmap = origGetHeatmap

-- Left-Click on Heat cell opens single shared compact 7x24 popover
heatCell:Click("LeftButton")
local pop = provider.GetHeatPopover()
check(pop ~= nil and pop:IsShown(), "Left-Click on Heat cell must open view.heatPopover")
check(pop == app.ui.recipesView.heatPopover, "provider.GetHeatPopover must match view.heatPopover")
check(pop.drawer ~= nil and pop.drawer._compact == true and pop.drawer._showCurve == false,
    "Super List heatPopover drawer must be compact without 24h curve")
check(pop.drawer.deepAnalysisBtn ~= nil and pop.drawer.deepAnalysisBtn:IsShown(),
    "Compact heatPopover must expose 'Deep Analysis >' button")
check(pop.drawer.closeBtn ~= nil and pop.drawer.closeBtn:IsShown(),
    "Compact heatPopover must expose Close button")
check(pop.drawer.cells[1][0] ~= nil and pop.drawer.cells[7][23] ~= nil,
    "Compact heatPopover must contain 168 pooled cells")

-- Clicking same Heat cell toggles popover closed
heatCell:Click("LeftButton")
check(not pop:IsShown(), "Second Left-Click on same Heat cell must toggle heatPopover closed")

-- Re-open and press ESCAPE to dismiss
heatCell:Click("LeftButton")
check(pop:IsShown(), "Heat popover must re-open cleanly")
local popKeyDown = pop:GetScript("OnKeyDown")
check(type(popKeyDown) == "function", "Heat popover must support Escape OnKeyDown")
popKeyDown(pop, "ESCAPE")
check(not pop:IsShown(), "Pressing ESCAPE must close heatPopover")

-- Round 2 regression: hiding or recycling the owning row must close heatPopover so it never orphans
heatCell:Click("LeftButton")
check(pop:IsShown(), "Heat popover must open before row-hide test")
flaskFrame:Hide()
check(not pop:IsShown(), "Hiding the owning Super List row must close heatPopover")
flaskFrame:Show()
app.refresh()
drain()
flaskFrame = nil
for _, rf in ipairs(pool) do
    if rf:IsShown() and rf.data and rf.data.outputItemID == 13512 then
        flaskFrame = rf
        break
    end
end
check(flaskFrame ~= nil, "Flask row must rebind after refresh")
heatCell = flaskFrame.cellGroup.cellsByKey.demandSort
heatCell:Click("LeftButton")
check(pop:IsShown(), "Heat popover must open before row-recycle test")
-- Filter to another recipe so the pooled row frame rebinds to different data
app.ui.searchBox:SetText("Minor Healing Potion")
app.refresh()
drain()
check(not pop:IsShown(), "Recycling the owning Super List row onto different data must close heatPopover")
-- Restore Flask row for subsequent tests
app.ui.searchBox:SetText("Flask of Supreme Power")
app.refresh()
drain()
flaskFrame, flaskRow = nil, nil
for _, rf in ipairs(pool) do
    if rf:IsShown() and rf.data and rf.data.outputItemID == 13512 then
        flaskFrame, flaskRow = rf, rf.data
        break
    end
end
check(flaskFrame ~= nil, "Flask row must return after recycle test")
heatCell = flaskFrame.cellGroup.cellsByKey.demandSort

-- Re-open and click popover's "Deep Analysis >" button
heatCell:Click("LeftButton")
check(pop:IsShown(), "Heat popover must open before Deep Analysis jump")
pop.drawer.deepAnalysisBtn:Click("LeftButton")
drain()
check(not pop:IsShown(), "Jumping to Deep Analysis from popover must close heatPopover")
check(app.activeTab == "deep_analysis", "Popover 'Deep Analysis >' must navigate to deep_analysis tab")
check(DA.GetState().built == true, "Deep Analysis must be lazily built on first open")
check(app.ui.deepAnalysisView:IsShown(), "deepAnalysisView must be shown")
check(db.activeTab ~= "deep_analysis", "MerchantMasterDB.activeTab must NEVER persist 'deep_analysis'")

-- Return from Deep Analysis back to Super List
DA.header.returnBtn:Click("LeftButton")
drain()
check(app.activeTab == "recipes", "< Return from popover jump must restore recipes tab")
check(not app.ui.deepAnalysisView:IsShown(), "deepAnalysisView must hide on return")

-- Right-Click on Heat cell jumps directly to Deep Analysis
heatCell:Click("RightButton")
drain()
check(app.activeTab == "deep_analysis", "Right-Click on Heat cell must open Deep Analysis directly")
check(DA.GetState().target and DA.GetState().target.itemID == 13512, "Right-Click Deep Analysis target must be Flask 13512")
app.returnFromDeepAnalysis()
drain()
check(app.activeTab == "recipes", "Return after Right-Click must restore recipes tab")

-- 2. Quick Look "Deep Analysis >" button from Super List + Full Screen Sections + Reagent Drill-Down Stack
local nameCell = flaskFrame.cellGroup.cellsByKey.name
-- Verify Super List row tooltip surfaces unified Realm Est + Blizzard Realm velocity
GameTooltip:ClearLines()
local nameOnEnter = nameCell:GetScript("OnEnter")
check(type(nameOnEnter) == "function", "Name cell must have OnEnter tooltip handler")
nameOnEnter(nameCell)
local nameTipJoined = table.concat(GameTooltip._lines or {}, "\n")
check(nameTipJoined:find("Est. Sales/Day", 1, true) ~= nil, "Super List row tooltip must display Est. Sales/Day block")
check(nameTipJoined:find("AH Snapshots", 1, true) ~= nil, "Super List row tooltip must display AH Snapshots source")
check(nameTipJoined:find("Blizzard Realm:", 1, true) == nil, "Super List row tooltip must not display legacy Blizzard Realm label")
GameTooltip:Hide()
nameCell:Click("LeftButton")
drain()
local hud = assert(provider.GetQuickLookFrame(), "Quick Look HUD must exist")
check(hud:IsShown(), "Clicking Flask name cell must open Quick Look")
check(hud.addButton._points[1][4] == 0 and hud.addButton:GetWidth() == 132,
    "Quick Look addButton must stay at x=0, w=132")
check(hud.searchButton._points[1][4] == 535 and hud.searchButton:GetWidth() == 89,
    "Quick Look searchButton must stay at x=535, w=89")
check(hud.deepAnalysisButton ~= nil, "Quick Look must expose hud.deepAnalysisButton")
check(hud.deepAnalysisButton._points[1][4] == 389 and hud.deepAnalysisButton:GetWidth() == 138
    and hud.deepAnalysisButton:GetHeight() == 29,
    "Quick Look deepAnalysisButton must sit at x=389, w=138, h=29")
check(btnText(hud.deepAnalysisButton) == "Deep Analysis >",
    "Quick Look deepAnalysisButton label must be ASCII 'Deep Analysis >', got: " .. btnText(hud.deepAnalysisButton))

scrollPctValue = 0.42
hud.deepAnalysisButton:Click("LeftButton")
drain()
check(not hud:IsShown(), "Opening Deep Analysis from Quick Look must close Quick Look HUD")
check(app.activeTab == "deep_analysis", "Quick Look 'Deep Analysis >' must switch to deep_analysis")
check(db.activeTab ~= "deep_analysis", "db.activeTab must never be 'deep_analysis'")

-- Verify ALL Deep Analysis sections
check(DA.header ~= nil and DA.header:IsShown(), "Sticky header must be shown")
check(btnText(DA.header.returnBtn):find("< Back to Super List", 1, true) ~= nil,
    "Header return button must show '< Back to Super List', got: " .. btnText(DA.header.returnBtn))
check(plain(DA.header.titleFs:GetText()):find("Flask of Supreme Power", 1, true) ~= nil,
    "Header title must display Flask of Supreme Power")
check(plain(DA.header.subtitleFs:GetText()) ~= "", "Header subtitle must be populated")
check(DA.header.addBtn:IsShown() and DA.header.searchBtn:IsShown(), "Header Add and Search AH buttons must be shown")

-- Row 1: 5 KPI Cards
check(DA.kpiCards ~= nil and #DA.kpiCards == 5, "Deep Analysis must render 5 KPI cards")
for i = 1, 5 do
    local c = DA.kpiCards[i]
    check(c:IsShown() and plain(c.titleFs:GetText()) ~= "" and plain(c.valueFs:GetText()) ~= ""
        and plain(c.subFs:GetText()) ~= "", "KPI card " .. i .. " must show title, value, and subtitle")
end

-- Row 2: Concept B Timing Drawer (Matrix + 24h Curve)
local td = assert(DA.timingDrawer, "Deep Analysis must mount Concept B timingDrawer")
check(td:IsShown() and td._showCurve == true, "Deep Analysis timingDrawer must show 24h curve")
check(td.matrixFrame:IsShown() and td.curveFrame:IsShown(), "TimingDrawer matrix and curve must both be shown for Flask")
td:SetMetric("min")
td:SetMetric("supply")
td:SetMetric("avg")
td:SetResolution("12x2h")
td:SetResolution("24h")
td:SimulateHover(3, 19)
check(td.curveHoverLine:IsShown(), "Matrix hover must sync curve crosshair")
td:SimulateCurveHover(4)
check(td.colHighlight:IsShown(), "Curve hover must sync matrix column highlight")
td:SimulateHover(nil, nil)
td:SimulateCurveHover(nil)

-- Row 3 Left Card: 24h | 7d toggle + 6 Overview rows + Uncapped Reagents
local left = assert(DA.leftCard, "Deep Analysis leftCard must exist")
check(left.win24Btn ~= nil and left.win7dBtn ~= nil, "Left card must expose 24h and 7d buttons")
left.win24Btn:Click("LeftButton")
check(DA.GetState().window == "24h", "Clicking 24h toggle must switch Deep Analysis window to 24h")
left.win7dBtn:Click("LeftButton")
check(DA.GetState().window == "7d", "Clicking 7d toggle must switch Deep Analysis window back to 7d")
local shownOverview = 0
for i = 1, 6 do
    if left.overviewRows[i] and left.overviewRows[i]:IsShown() then shownOverview = shownOverview + 1 end
end
check(shownOverview >= 4, "Left card must render Quick Look Overview rows, got " .. shownOverview)

-- Row 3 Right Column: Competition, Personal Ledger, Acquisition
check(DA.compCard and plain(DA.compCard.bodyFs:GetText()):find("Seller Stats:", 1, true) ~= nil,
    "Competition card must include Seller Stats")
check(DA.ledgerCard and plain(DA.ledgerCard.bodyFs:GetText()) ~= "",
    "Personal Ledger & Cross-Alt Inventory card must be populated")
check(DA.acqCard and plain(DA.acqCard.bodyFs:GetText()):find("Source:", 1, true) ~= nil,
    "Acquisition card must include Source details")

-- Reagent Drill-Down: click Black Lotus (13468) row inside Left Card
local lotusReagentBtn
for _, f in ipairs(createdFrames) do
    if f._parent == left and f.itemID == 13468 and f.clickable == true then
        lotusReagentBtn = f
        break
    end
end
check(lotusReagentBtn ~= nil and lotusReagentBtn:IsShown(),
    "Clickable Black Lotus (13468) reagent row must exist in Deep Analysis breakdown")
lotusReagentBtn:Click("LeftButton")
drain()
check(DA.GetState().stackDepth == 1, "Clicking reagent must push parent craft onto drill-down stack")
check(DA.GetState().target and DA.GetState().target.kind == "item" and DA.GetState().target.itemID == 13468,
    "Reagent drill-down must inspect Black Lotus (13468) as kind='item'")
check(btnText(DA.header.returnBtn):find("< Back to ", 1, true) ~= nil,
    "Drill-down return button must display parent craft name, got: " .. btnText(DA.header.returnBtn))
check(td.matrixFrame:IsShown(), "Drilled-down Black Lotus must render its own 7x24 heatmap")

-- First < Return pops stack back to Flask of Supreme Power
DA.header.returnBtn:Click("LeftButton")
drain()
check(app.activeTab == "deep_analysis", "First < Return from reagent drill-down must stay on deep_analysis")
check(DA.GetState().stackDepth == 0, "First < Return must pop drill-down stack to 0")
check(DA.GetState().target and DA.GetState().target.itemID == 13512,
    "First < Return must restore parent craft Flask (13512)")

-- Second < Return restores originating tab ('recipes'), scrollPct, AND re-opens Quick Look!
DA.header.returnBtn:Click("LeftButton")
drain()
check(app.activeTab == "recipes", "Second < Return must restore originating recipes tab")
check(math.abs(scrollPctValue - 0.42) < 0.001, "Return must restore superListScrollPct")
check(hud:IsShown() and hud.row and hud.row.outputItemID == 13512,
    "Second < Return must re-open Quick Look for Flask of Supreme Power")
provider.CloseQuickLook()

-- 3. Quick Look -> Deep Analysis -> < Return across Dashboard, Writs, Crates, and Forged
app.ui.searchBox:SetText("")
for _, w in ipairs(ns.WRITS or {}) do
    local wid = w.writID or w.itemID
    if wid then db.ahPrices[econ][wid] = db.ahPrices[econ][wid] or { price = 12500, qty = 8, at = nowTs - 120 } end
    for _, req in ipairs(w.reagents or {}) do
        local rid = req.itemID or req[1]
        if rid then db.ahPrices[econ][rid] = db.ahPrices[econ][rid] or { price = 1800, qty = 30, at = nowTs - 120 } end
    end
end
for _, c in ipairs(ns.CRATES or {}) do
    if c.itemID then db.ahPrices[econ][c.itemID] = db.ahPrices[econ][c.itemID] or { price = 7500, qty = 12, at = nowTs - 120 } end
    for _, b in ipairs(c.bundles or {}) do
        if b.itemID then db.ahPrices[econ][b.itemID] = db.ahPrices[econ][b.itemID] or { price = 950, qty = 40, at = nowTs - 120 } end
    end
end
ns.InvalidatePriceCache()

-- 3a. Dashboard (recipe Quick Look)
app.setTab("dashboard")
drain()
check(app.openQuickLook("recipe", flaskRow, { owner = app.panel, toggle = false }), "Dashboard must open recipe Quick Look")
check(hud:IsShown(), "Dashboard Quick Look must be shown")
hud.deepAnalysisButton:Click("LeftButton")
drain()
check(app.activeTab == "deep_analysis", "Dashboard Quick Look button must open Deep Analysis")
check(btnText(DA.header.returnBtn):find("Dashboard", 1, true) ~= nil,
    "Return label must name Dashboard, got: " .. btnText(DA.header.returnBtn))
DA.header.returnBtn:Click("LeftButton")
drain()
check(app.activeTab == "dashboard" and hud:IsShown(), "Return must restore Dashboard and re-open Quick Look")
provider.CloseQuickLook()

-- 3b. Writs
app.setTab("writs")
drain()
local writRow = (app.quickLookRows and app.quickLookRows.writ and app.quickLookRows.writ[1])
    or (app.ui.writsTable and app.ui.writsTable.scrollBox and app.ui.writsTable.scrollBox._dp and app.ui.writsTable.scrollBox._dp:GetCollection()[1])
check(writRow ~= nil, "A writ row must be available for E2E test")
app.openQuickLook("writ", writRow, { toggle = false })
check(hud:IsShown() and hud.kind == "writ", "Writ Quick Look must open")
hud.deepAnalysisButton:Click("LeftButton")
drain()
check(app.activeTab == "deep_analysis" and DA.GetState().target.kind == "writ",
    "Writ Quick Look button must open Deep Analysis with kind='writ'")
check(plain(DA.acqCard.titleFs:GetText()) == "TURN-IN & MECHANICS",
    "Writ Deep Analysis must display Turn-In & Mechanics card")
DA.header.returnBtn:Click("LeftButton")
drain()
check(app.activeTab == "writs" and hud:IsShown(), "Return must restore Writs tab and Quick Look")
provider.CloseQuickLook()

-- 3c. Crates
app.setTab("crates")
drain()
local crateRow = (app.quickLookRows and app.quickLookRows.crate and app.quickLookRows.crate[1])
    or (app.ui.cratesTable and app.ui.cratesTable.scrollBox and app.ui.cratesTable.scrollBox._dp and app.ui.cratesTable.scrollBox._dp:GetCollection()[1])
check(crateRow ~= nil, "A crate row must be available for E2E test")
app.openQuickLook("crate", crateRow, { toggle = false })
check(hud:IsShown() and hud.kind == "crate", "Crate Quick Look must open")
hud.deepAnalysisButton:Click("LeftButton")
drain()
check(app.activeTab == "deep_analysis" and DA.GetState().target.kind == "crate",
    "Crate Quick Look button must open Deep Analysis with kind='crate'")
DA.header.returnBtn:Click("LeftButton")
drain()
check(app.activeTab == "crates" and hud:IsShown(), "Return must restore Crates tab and Quick Look")
provider.CloseQuickLook()

-- 3d. Forged Delivery
app.setTab("forged")
drain()
local forgedRow = (app.quickLookRows and app.quickLookRows.forged and app.quickLookRows.forged[1])
    or (app.ui.forgedTable and app.ui.forgedTable.scrollBox and app.ui.forgedTable.scrollBox._dp and app.ui.forgedTable.scrollBox._dp:GetCollection()[1])
check(forgedRow ~= nil, "A forged row must be available for E2E test")
app.openQuickLook("forged", forgedRow, { toggle = false })
check(hud:IsShown() and hud.kind == "forged", "Forged Quick Look must open")
hud.deepAnalysisButton:Click("LeftButton")
drain()
check(app.activeTab == "deep_analysis" and DA.GetState().target.kind == "forged",
    "Forged Quick Look button must open Deep Analysis with kind='forged'")
DA.header.returnBtn:Click("LeftButton")
drain()
check(app.activeTab == "forged" and hud:IsShown(), "Return must restore Forged tab and Quick Look")
provider.CloseQuickLook()

-- 3e. Analytics an_items detail popup button + sidebar escape clears stack
if ns.Analytics and ns.Analytics.UI and ns.Analytics.UI.Register then
    ns.Analytics.UI.Register()
end
app.setTab("an_items")
drain()
local anUI = ns.Analytics and ns.Analytics.UI
local anItemsView = anUI and anUI.views and anUI.views.an_items
check(anItemsView and anItemsView.detail and anItemsView.detail.deepAnalysisBtn ~= nil,
    "an_items detail popup must expose deepAnalysisBtn")
anUI.detailItem = { itemID = 13512, name = "Flask of Supreme Power", icon = ns.ItemIcon(13512) }
anUI.detailKey = 13512
anItemsView.detail:Show()
anItemsView.detail.deepAnalysisBtn:Click("LeftButton")
drain()
check(app.activeTab == "deep_analysis" and DA.GetState().target and DA.GetState().target.itemID == 13512,
    "an_items detail 'Deep Analysis >' button must open Deep Analysis for detailItem")
DA.header.returnBtn:Click("LeftButton")
drain()
check(app.activeTab == "an_items", "Return from an_items Deep Analysis must restore an_items tab")

-- Non-persistence + sidebar escape clears stack
app.openDeepAnalysis({ kind = "recipe", itemID = 13512 }, { tab = "recipes", wasQuickLookOpen = false })
app.openDeepAnalysis(13468)
check(DA.GetState().stackDepth == 1 and db.activeTab ~= "deep_analysis",
    "Nested Deep Analysis must track stackDepth=1 without persisting activeTab")
app.setTab("dashboard")
drain()
check(app._deepAnalysisStack == nil and not app.ui.deepAnalysisView:IsShown(),
    "Switching away via sidebar must clear drill-down stack and hide deepAnalysisView")
check(db.activeTab == "dashboard", "Normal tab switch must persist activeTab")

-- 4. Responsive Layouts (1320x730, 900x700 stacked, 1920x1080 wide) + Dark/Light + 5 Warcraft Skins
app.openDeepAnalysis({ kind = "recipe", itemID = 13512 }, { tab = "recipes", wasQuickLookOpen = false })
drain()
for _, sz in ipairs({ { 1320, 730 }, { 900, 700 }, { 1920, 1080 } }) do
    DA.Layout(sz[1], sz[2])
    check(DA.leftCard:GetWidth() > 0 and DA.compCard:GetWidth() > 0,
        "Deep Analysis layout must remain valid at " .. sz[1] .. "x" .. sz[2])
end

origSkin = Theme.GetSkin and Theme.GetSkin() or "standard"
origMode = Theme.GetMode and Theme.GetMode() or "dark"
for _, mode in ipairs({ "dark", "light" }) do
    if Theme.SetSkin then Theme.SetSkin("standard") end
    Theme.SetMode(mode)
    DA.Refresh()
    check(DA.frame:IsShown() and td.matrixFrame:IsShown(), "Deep Analysis must repaint cleanly in standard/" .. mode)
end
for _, skin in ipairs({ "human", "night_elf", "orc", "undead", "goblin" }) do
    if Theme.SetSkin then Theme.SetSkin(skin) end
    DA.Refresh()
    check(DA.frame:IsShown() and td.matrixFrame:IsShown(), "Deep Analysis must repaint cleanly in skin=" .. skin)
end

-- Also repaint Super List inline heat strip + compact popover under Light & Goblin skin
app.returnFromDeepAnalysis()
drain()
if Theme.SetSkin then Theme.SetSkin("standard") end
Theme.SetMode("light")
app.refresh()
drain()
if Theme.SetSkin then Theme.SetSkin("goblin") end
app.refresh()
drain()
if Theme.SetSkin then Theme.SetSkin(origSkin) end
Theme.SetMode(origMode)
end

-- 5. Proposal A in Deep Analysis: Vendor Yield Spread, Material Buy Caps & 5-bar Ledger Roll Histogram
do
    local Store = ns.Analytics and ns.Analytics.Store
    check(Store and type(Store.RecordCraftYield) == "function", "Analytics Store.RecordCraftYield exposed in DeepAnalysis")
    local oldLedger = _G.MerchantMasterLedgerDB
    _G.MerchantMasterLedgerDB = {}
    Store.Init()

    local hdRec
    for _, rec in ipairs(ns.RECIPES or {}) do
        if rec.spellID == 3946 then hdRec = rec; break end
    end
    check(hdRec and hdRec.outputItemID == 4378, "Heavy Dynamite (3946 -> 4378) recipe available")
    ns.RecordRecipeYieldRange(3946, 1, 5)
    db.ahPrices[econ][4377] = { price = 310, qty = 40, at = nowTs - 60 }
    db.ahPrices[econ][2592] = { price = 108, qty = 20, at = nowTs - 60 }
    db.ahLots = db.ahLots or {}
    db.ahLots[econ] = db.ahLots[econ] or {}
    db.ahLots[econ][4377] = { at = nowTs - 60, lots = { { price = 310, qty = 40 }, { price = 450, qty = 20 } } }
    db.ahLots[econ][2592] = { at = nowTs - 60, lots = { { price = 108, qty = 20 }, { price = 150, qty = 20 } } }
    ns.InvalidatePriceCache()
    if ns.VendorCrafterModel and ns.VendorCrafterModel.ClearCache then ns.VendorCrafterModel.ClearCache() end

    -- Record 15 casts summing to 42 (2.80x measured avg): 1x=2, 2x=4, 3x=5, 4x=3, 5x=1
    Store.RecordCraftYield(3946, 4378, 42, 15, { 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 3, 4, 4, 4, 5 })

    app.openDeepAnalysis({ kind = "recipe", recipe = hdRec }, { tab = "vendor_crafter", wasQuickLookOpen = false })
    drain()
    local stVC = DA.GetState()
    check(app.activeTab == "deep_analysis" and stVC.vcShown == true and DA.vcCard:IsShown(),
        "Deep Analysis shows Proposal A VC card for variable/measured Heavy Dynamite")
    check(btnText(DA.header.returnBtn) == "< Back to Vendor Crafter",
        "Return button shows '< Back to Vendor Crafter', got: " .. btnText(DA.header.returnBtn))
    local subTxt = plain(DA.header.subtitleFs:GetText())
    check(subTxt:find("1-5x", 1, true) ~= nil and subTxt:find("2.80x (15)", 1, true) ~= nil,
        "Deep Analysis subtitle displays '1-5x' range and '2.80x (15)' measured yield: " .. subTxt)
    local spreadTxt = plain(DA.vcCard.spreadFs:GetText())
    check(spreadTxt:find("Min", 1, true) ~= nil and spreadTxt:find("Avg", 1, true) ~= nil and spreadTxt:find("Max", 1, true) ~= nil,
        "VC card spread strip displays Min/Avg/Max vendor summary")
    check(stVC.vcCapUsed >= 2, "VC card shows at least 2 AH material buy-cap rows, got: " .. tostring(stVC.vcCapUsed))
    check(type(stVC.vcHistBuckets) == "table" and #stVC.vcHistBuckets == 5,
        "VC card renders 5 roll histogram bars (1x..5x), got: " .. tostring(stVC.vcHistBuckets and #stVC.vcHistBuckets))
    check(stVC.vcHistBuckets[3].val == 3 and stVC.vcHistBuckets[3].count == 5
        and DA.vcCard.histBars[3]:IsShown() and DA.vcCard.histBars[3].countFs:GetText() == "5",
        "Histogram peak bar 3x shows exact count=5")

    -- Theme & skin sweep with VC card visible
    for _, mode in ipairs({ "dark", "light" }) do
        if Theme.SetSkin then Theme.SetSkin("standard") end
        Theme.SetMode(mode)
        DA.Refresh()
        check(DA.vcCard:IsShown(), "VC card stays visible and repaints in standard/" .. mode)
    end
    for _, skin in ipairs({ "human", "night_elf", "orc", "undead", "goblin" }) do
        if Theme.SetSkin then Theme.SetSkin(skin) end
        DA.Refresh()
        check(DA.vcCard:IsShown(), "VC card repaints cleanly in skin=" .. skin)
    end

    -- Opening an item target or writ target hides VC card cleanly
    app.openDeepAnalysis({ kind = "item", itemID = 13468 })
    drain()
    check(not DA.vcCard:IsShown(), "Item target hides Recipe Vendor Yield & Buy Caps card")
    app.openDeepAnalysis({ kind = "writ", row = writRow }, { tab = "writs", wasQuickLookOpen = false })
    drain()
    check(not DA.vcCard:IsShown(), "Writ target hides Recipe Vendor Yield & Buy Caps card")

    app.setTab("dashboard")
    drain()
    if Theme.SetSkin then Theme.SetSkin(origSkin) end
    Theme.SetMode(origMode)
    _G.MerchantMasterLedgerDB = oldLedger
    Store.Init()
    db.ahPrices[econ][4377] = nil
    db.ahPrices[econ][2592] = nil
    db.ahLots[econ][4377] = nil
    db.ahLots[econ][2592] = nil
    ns.InvalidatePriceCache()
    if ns.VendorCrafterModel and ns.VendorCrafterModel.ClearCache then ns.VendorCrafterModel.ClearCache() end
end

-- 11. All Auction Houses (Latest-Only) Cross-House Comparison Card
do
    local origSkin = Theme.GetSkin and Theme.GetSkin() or "standard"
    local origMode = Theme.GetMode and Theme.GetMode() or "dark"
    local savedRaw = ns.snapshotRaw
    local savedParsed = ns.snapshotParsed
    local savedHeat = ns.snapshotHeatmapCache

    ns.snapshotRaw = {}
    ns.snapshotParsed = {}
    ns.snapshotHeatmapCache = {}

    local function seedHouse(ek, minB, mktV, qty, numA)
        _G.MERCHANTMASTER_LOAD_SNAPSHOTS("META", ek,
            string.format([[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=1,heatmapCount=0}]], nowTs - 60))
        local entry = string.format("13468:%s,%s,%s,%s,%s,%s",
            encB32(minB), encB32(mktV), encB32(0), encB32(qty), encB32(numA), encB32(0))
        _G.MERCHANTMASTER_LOAD_SNAPSHOTS("LATEST", ek, entry)
    end

    seedHouse("Normal-Horde",    70085, 77503, 284, 61)
    seedHouse("Normal-Alliance", 60000, 62000, 232, 95)
    seedHouse("PvP-Horde",       92000, 92424, 410, 72)
    seedHouse("PvP-Blackwater",  94999, 94999,  24, 15)
    ns.InvalidatePriceCache()

    local ahSummary = ns.Pricing.GetAllAuctionHousesForItem(13468, "Normal-Horde")
    check(type(ahSummary) == "table" and ahSummary.totalHouses == 4 and ahSummary.listedHouses == 4,
        "GetAllAuctionHousesForItem returns all 4 seeded houses")
    check(ahSummary.totalQty == (284 + 232 + 410 + 24),
        "GetAllAuctionHousesForItem sums totalQty across all houses")
    check(ahSummary.lowest and ahSummary.lowest.economy == "Normal-Alliance" and ahSummary.lowest.minBuyout == 60000,
        "GetAllAuctionHousesForItem identifies Normal-Alliance as lowest")
    check(ahSummary.highest and ahSummary.highest.economy == "PvP-Blackwater" and ahSummary.highest.minBuyout == 94999,
        "GetAllAuctionHousesForItem identifies PvP-Blackwater as highest")

    app.openDeepAnalysis({ kind = "item", itemID = 13468, name = "Black Lotus" })
    drain()
    local stAH = DA.GetState()
    check(DA.allAhCard ~= nil and DA.allAhCard:IsShown() and stAH.allAhShown == true,
        "Deep Analysis displays All Auction Houses card when multi-house data is loaded")
    check(stAH.allAhFilter == "faction8" and stAH.allAhUsed == 3,
        "Default Faction filter excludes Blackwater and renders 3 faction houses, got: " .. tostring(stAH.allAhUsed))
    check(plain(stAH.allAhRows[1].nameFs:GetText()):find("Normal-Alliance", 1, true) ~= nil,
        "Default min-price sort puts cheapest Normal-Alliance first")

    local allBtn = DA.allAhCard.filterBtns and DA.allAhCard.filterBtns.all
    check(allBtn ~= nil and type(allBtn:GetScript("OnClick")) == "function", "All filter pill exists")
    allBtn:GetScript("OnClick")(allBtn)
    stAH = DA.GetState()
    check(stAH.allAhFilter == "all" and stAH.allAhUsed == 4,
        "Clicking All filter reveals PvP-Blackwater (4 rows), got: " .. tostring(stAH.allAhUsed))

    local qtyHdrBtn = DA.allAhCard.colBtns and DA.allAhCard.colBtns[5]
    check(qtyHdrBtn ~= nil and type(qtyHdrBtn:GetScript("OnClick")) == "function", "QTY column header exists")
    qtyHdrBtn:GetScript("OnClick")(qtyHdrBtn)
    stAH = DA.GetState()
    check(stAH.allAhSortCol == "qty" and plain(stAH.allAhRows[1].nameFs:GetText()):find("PvP-Horde", 1, true) ~= nil,
        "Clicking QTY column sorts descending with PvP-Horde (410) first")

    local minHdrBtn = DA.allAhCard.colBtns and DA.allAhCard.colBtns[2]
    minHdrBtn:GetScript("OnClick")(minHdrBtn)
    stAH = DA.GetState()
    check(stAH.allAhSortCol == "min" and plain(stAH.allAhRows[1].nameFs:GetText()):find("Normal-Alliance", 1, true) ~= nil,
        "Clicking MIN BUYOUT restores cheapest Normal-Alliance first")

    if DA and DA.leftCard and DA.leftCard.win24Btn and DA.leftCard.win7dBtn and DA.leftCard.econBarCard and DA.leftCard.econBarCard.rangeLabels then
        local lc = DA.leftCard
        lc.win24Btn:Click("LeftButton")
        drain()
        local lbl24 = plain(lc.econBarCard.rangeLabels[3]:GetText() or "")
        check(lbl24:find("24h Avg", 1, true) ~= nil, "Non-craft 24h click updates range label to 24h Avg (got " .. lbl24 .. ")")
        check(not DA.chart24h.GetAlpha or DA.chart24h:GetAlpha() == 1.0, "24h toggle emphasizes 24h chart")
        lc.win7dBtn:Click("LeftButton")
        drain()
        local lbl7 = plain(lc.econBarCard.rangeLabels[3]:GetText() or "")
        check(lbl7:find("7d Avg", 1, true) ~= nil, "Non-craft 7d click updates range label to 7d Avg (got " .. lbl7 .. ")")
        for oi = 1, 6 do
            local ovr = lc.overviewRows and lc.overviewRows[oi]
            if ovr and ovr:IsShown() and ovr.covFs then
                local ct = ovr.covFs:GetText() or ""
                check(ct ~= "24d", "Overview coverage never mislabels 24 hourly buckets as 24d")
            end
        end
    end

    for _, mode in ipairs({ "dark", "light" }) do
        if Theme.SetSkin then Theme.SetSkin("standard") end
        Theme.SetMode(mode)
        DA.Refresh()
        check(DA.allAhCard:IsShown(), "All Auction Houses card repaints cleanly in " .. mode)
    end
    if Theme.SetSkin then Theme.SetSkin("goblin") end
    DA.Refresh()
    check(DA.allAhCard:IsShown(), "All Auction Houses card repaints cleanly in goblin skin")

    app.setTab("dashboard")
    drain()
    if Theme.SetSkin then Theme.SetSkin(origSkin) end
    Theme.SetMode(origMode)
    ns.snapshotRaw = savedRaw
    ns.snapshotParsed = savedParsed
    ns.snapshotHeatmapCache = savedHeat
    ns.InvalidatePriceCache()
end

-- 12. Feature B Visual-First Deep Analysis + Chart.lua Fixes + Header Star Button
do
    local Chart = assert(ns.Analytics and ns.Analytics.Chart, "ns.Analytics.Chart must exist")
    local origSkin = Theme.GetSkin and Theme.GetSkin() or "standard"
    local origMode = Theme.GetMode and Theme.GetMode() or "dark"

    -- 12a. Chart.lua exports, midnight-crossing chronological order, preserveColor, compact resetZoom, empty state
    check(type(Chart.BuildQuickLookSeries) == "function", "Chart.BuildQuickLookSeries must be exported")
    local testChart = Chart.CreateLineChart(UIParent, 440, 152, {
        title = "24h Test",
        preserveColor = true,
        preserveOrder = true,
        compact = true,
        emptyText = "Custom empty msg",
    })
    local midnightPts = {
        { day = "2026-11-25 22:00", label = "22:00", value = 120000, sortKey = 1795557600 },
        { day = "2026-11-25 23:00", label = "23:00", value = 115000, sortKey = 1795561200 },
        { day = "2026-11-26 00:00", label = "00:00", value = 105000, sortKey = 1795564800 },
        { day = "2026-11-26 01:00", label = "01:00", value = 98000,  sortKey = 1795568400 },
    }
    testChart:SetData({ { name = "Sell Price", colorKey = "blue", points = midnightPts } })
    check(testChart._rawCategories[1] == "2026-11-25 22:00" and testChart._rawCategories[4] == "2026-11-26 01:00",
        "Midnight-crossing 24h series must remain strictly chronological")
    check(testChart.xLabels[1]:GetText() == "22:00" and testChart.xLabels[3]:GetText() == "01:00",
        "formatAxisX must render YYYY-MM-DD HH:00 cleanly as HH:00, got " .. tostring(testChart.xLabels[1]:GetText()) .. " .. " .. tostring(testChart.xLabels[3]:GetText()))
    local palNow = Theme.GetActivePalette()
    local c1 = testChart._lastSeries[1] and testChart._lastSeries[1].color
    check(c1 ~= nil and math.abs(c1[1] - palNow.accentBlue[1]) < 0.001 and math.abs(c1[3] - palNow.accentBlue[3]) < 0.001,
        "preserveColor=true must keep semantic blue color even on a falling single series")
    local rzPt = testChart.resetZoom._points and testChart.resetZoom._points[1]
    check(rzPt ~= nil and rzPt[2] == testChart.plot,
        "Compact chart resetZoom must anchor inside chart.plot to never overlap summary")
    testChart:SetData({}, { emptyText = "Need 2+ AH scans" })
    check(testChart.empty:IsShown() and testChart.empty:GetText() == "Need 2+ AH scans",
        "Empty chart must show custom emptyText cleanly")
    -- Theme / skin repaint via Theme.RegisterWidget
    Theme.SetMode("light")
    if Theme.SetSkin then Theme.SetSkin("goblin") end
    if Theme.SetSkin then Theme.SetSkin(origSkin) end
    Theme.SetMode(origMode)
    testChart:Hide()

    -- 12b. Header favBtn star toggle with safe Watchlist guard + gold tint sync
    app.openDeepAnalysis({ kind = "recipe", row = flaskRow, recipe = flaskRow.recipe, itemID = 13512 }, { tab = "recipes", wasQuickLookOpen = false })
    drain()
    check(DA.header.favBtn ~= nil and DA.header.favBtn:IsShown(), "DA.header.favBtn must exist and be shown")
    check(DA.header.favBtn:GetWidth() == 28 and DA.header.favBtn:GetHeight() == 28, "DA.header.favBtn must be 28x28")
    -- Safe click when ns.Watchlist is absent
    local origWatchlist = ns.Watchlist
    ns.Watchlist = nil
    DA.header.favBtn:Click("LeftButton")
    check(DA.GetState().favWatched == false, "favBtn must not error when ns.Watchlist is nil")
    -- Mock Watchlist locally (matching UI_Watchlist.lua IsFavorite/Toggle/RegisterListener contract) and verify toggle + theme sync
    local watchedMap = {}
    local wlListeners = {}
    ns.Watchlist = {
        Toggle = function(tgt)
            local id = tgt and (tgt.itemID or (tgt.row and tgt.row.outputItemID)) or 0
            watchedMap[id] = not watchedMap[id]
            for _, fn in ipairs(wlListeners) do fn() end
            return watchedMap[id]
        end,
        IsFavorite = function(tgt)
            local id = tgt and (tgt.itemID or (tgt.row and tgt.row.outputItemID)) or 0
            return watchedMap[id] == true
        end,
        RegisterListener = function(fn)
            if type(fn) == "function" then wlListeners[#wlListeners + 1] = fn end
        end,
    }
    DA.header.favBtn:Click("LeftButton")
    check(DA.GetState().favWatched == true and DA.header.favBtn._watched == true,
        "Clicking favBtn with ns.Watchlist must toggle watched=true")
    if Theme.SetSkin then Theme.SetSkin("human") end
    check(DA.header.favBtn._watched == true, "favBtn must preserve watched state across skin switch")
    DA.header.favBtn:Click("LeftButton")
    check(DA.GetState().favWatched == false, "Second favBtn click must toggle watched=false")
    ns.Watchlist = origWatchlist
    if Theme.SetSkin then Theme.SetSkin(origSkin) end
    Theme.SetMode(origMode)

    -- 12c. DA.chartsRow dual 24h & 7d charts for recipe, item, and 44px fallback collapse
    check(DA.chartsRow ~= nil and DA.chartsRow.frame ~= nil, "DA.chartsRow must be exposed")
    check(DA.chartsRow.chart24h == DA.chart24h and DA.chartsRow.chart7d == DA.chart7d and DA.chartsRow.baselineCard == DA.baselineCard,
        "DA.chartsRow must expose { frame, chart24h, chart7d, baselineCard }")
    DA.Render({ kind = "recipe", row = flaskRow, recipe = flaskRow.recipe, itemID = 13512 }, false)
    local stRec = DA.GetState()
    check(stRec.chartsCollapsed == false and DA.chart7d:IsShown() and not DA.baselineCard:IsShown(),
        "Seeded recipe must show chartsRow instead of collapsed baselineCard")
    check(stRec.charts7dPts >= 2, "Flask 7d chart must have >= 2 points, got " .. tostring(stRec.charts7dPts))
    check(DA.chart7d._lastSeries and #DA.chart7d._lastSeries >= 2,
        "Recipe 7d chart must plot dual Sell Price + Craft Cost series")

    -- Side-by-side at 1320x730 & 900x700 (W=882 >= 860), stacked at 720x700 (W=702 < 860)
    DA.Layout(1320, 730)
    check(DA.chartsRow.frame:GetHeight() == 152, "chartsRow must be 152px side-by-side at 1320x730")
    DA.Layout(900, 700)
    check(DA.chartsRow.frame:GetHeight() == 152 and DA.leftCard:GetWidth() <= 882,
        "900x700 must never clip horizontally (leftCard W=" .. tostring(DA.leftCard:GetWidth()) .. ")")
    DA.Layout(720, 700)
    check(DA.chartsRow.frame:GetHeight() == 314, "chartsRow must stack cleanly (314px) below W=860, got " .. tostring(DA.chartsRow.frame:GetHeight()))
    DA.Layout(1320, 730)

    -- 12d. Left Card econBarCard (recipe 3-bar vs item range track) + Reagent Cost Share Bars vs hidden on Item
    local left = DA.leftCard
    check(left.econBarCard ~= nil and left.econBarCard:IsShown(), "left.econBarCard must be shown")
    check(left.econBarCard.craftFrame:IsShown() and not left.econBarCard.rangeFrame:IsShown(),
        "Recipe econBarCard must display 3-bar craft waterfall")
    check(#left.econBarCard.craftBars == 3, "econBarCard must have 3 craft bars (Craft Cost, Net AH Sale, Net Profit)")

    local foundShareBar, foundPctExt = false, false
    for _, f in ipairs(createdFrames) do
        if f._parent == left and f:IsShown() and f._hasShareBar == true then
            foundShareBar = true
            if f.shareTrack and f.shareTrack:IsShown() and f.shareFill and f.shareFill:IsShown() then
                local extTxt = plain(f.extFs and f.extFs:GetText() or "")
                if extTxt:find("(%d+%%)") then foundPctExt = true end
            end
        end
    end
    check(foundShareBar and foundPctExt, "Recipe priced reagent rows must show Cost Share bar and (XX%) share on extFs")

    -- 12e. Item view: dual item charts, econBarCard range track, and Cost Share bars explicitly HIDDEN on Used In rows
    app.openDeepAnalysis({ kind = "item", itemID = 13468, name = "Black Lotus" })
    drain()
    local stItem = DA.GetState()
    check(stItem.chartsCollapsed == false and stItem.charts24Pts >= 2 and stItem.charts7dPts >= 2,
        "Seeded item Black Lotus must plot both 24h (" .. tostring(stItem.charts24Pts) .. ") and 7d (" .. tostring(stItem.charts7dPts) .. ") trends")
    check(left.econBarCard.rangeFrame:IsShown() and not left.econBarCard.craftFrame:IsShown(),
        "Item econBarCard must display Price Range Track")
    local anyItemShareShown = false
    for _, f in ipairs(createdFrames) do
        if f._parent == left and f:IsShown() and f.shareTrack and f.shareTrack:IsShown() then
            anyItemShareShown = true
            break
        end
    end
    check(not anyItemShareShown, "Item 'Used in' rows must explicitly hide Cost Share bars")

    -- 12f. Fallback 44px Baseline Card when BOTH 24h and 7d have < 2 points
    app.openDeepAnalysis({ kind = "item", itemID = 999991, name = "Unscanned Relic" })
    drain()
    local stEmpty = DA.GetState()
    check(stEmpty.chartsCollapsed == true and DA.baselineCard:IsShown() and DA.chartsRow.frame:GetHeight() == 44,
        "Item with < 2 scan points must collapse chartsRow to 44px baselineCard")
    check(not DA.chart24h:IsShown() and not DA.chart7d:IsShown(),
        "Collapsed chartsRow must hide both line charts cleanly")
    local baseStrip = plain(DA.baselineCard.stripFs:GetText())
    local baseHint = plain(DA.baselineCard.hintFs:GetText())
    check(baseStrip:find("Vendor Floor", 1, true) ~= nil and baseStrip:find("Live AH", 1, true) ~= nil and baseStrip:find("24h Deposit", 1, true) ~= nil,
        "Baseline card must display Vendor Floor -> Live AH -> 24h Deposit, got: " .. baseStrip)
    check(baseHint:find("Run 2+ AH scans over time", 1, true) ~= nil,
        "Baseline card must show clean AH scan hint without snapshot nag, got: " .. baseHint)

    -- 12g. Right Column: compCard heat bar + Unscanned, ledgerCard zero-trade vs seeded trades + nil guards, acqCard pills
    check(DA.compCard.heatBar ~= nil and #DA.compCard.heatTiers == 4, "compCard must have 4-tier Demand Heat Bar")
    local compTxt = plain(DA.compCard.bodyFs:GetText())
    check(compTxt:find("Seller Stats:", 1, true) ~= nil and compTxt:find("Unscanned", 1, true) ~= nil and not compTxt:find("n/a", 1, true),
        "compCard must show 'Unscanned' instead of 'n/a' and keep 'Seller Stats:', got: " .. compTxt)

    -- Ledger card with zero trades
    check(not DA.ledgerCard.horizonFrame:IsShown() and DA.ledgerCard.emptyTradesFs:IsShown(),
        "ledgerCard with 0 personal trades must hide Profit Horizon bars and show emptyTradesFs")
    check(DA.ledgerCard.stockRow:IsShown() and #DA.ledgerCard.stockChips == 4,
        "ledgerCard must always render 4 Cross-Alt Stock chips (Bags, Bank, Mail, AH)")
    check(plain(DA.ledgerCard.bodyFs:GetText()) ~= "", "ledgerCard.bodyFs must stay populated even with 0 trades")

    -- Ledger card with seeded personal trades + nil inventory/isSlowing guard
    local origGetItemDetail = ns.Analytics and ns.Analytics.Model and ns.Analytics.Model.GetItemDetail
    if ns.Analytics and ns.Analytics.Model then
        ns.Analytics.Model.GetItemDetail = function()
            return {
                windows = {
                    d7  = { sold = 5, bought = 2, avgSell = 685000, profit = 420000 },
                    d30 = { sold = 18, bought = 6, avgSell = 660000, profit = 1350000 },
                    all = { sold = 44, bought = 12, avgSell = 650000, profit = 3100000 },
                },
                saleRate = 0.72,
                expSinceSale = 1,
                canSinceSale = 2,
                isSlowing = false,
                inventory = { bags = 3, bank = 8, mail = 1, ah = 4, total = 16 },
            }
        end
        DA.Render({ kind = "recipe", row = flaskRow, recipe = flaskRow.recipe, itemID = 13512 }, false)
        check(DA.ledgerCard.horizonFrame:IsShown() and not DA.ledgerCard.emptyTradesFs:IsShown(),
            "ledgerCard with trades must show 3-column Profit Horizon bars")
        check(DA.ledgerCard.saleRateRow:IsShown(), "ledgerCard with trades must show 180d Sale-Rate ProgressBar")
        check(plain(DA.ledgerCard.stockChips[1].lblFs:GetText()) == "Bags 3"
            and plain(DA.ledgerCard.stockChips[2].lblFs:GetText()) == "Bank 8"
            and plain(DA.ledgerCard.stockChips[3].lblFs:GetText()) == "Mail 1"
            and plain(DA.ledgerCard.stockChips[4].lblFs:GetText()) == "AH 4",
            "ledgerCard stock chips must reflect cross-alt Bags/Bank/Mail/AH counts")

        -- Guard nil inventory & nil isSlowing
        ns.Analytics.Model.GetItemDetail = function()
            return {
                windows = { d7 = {}, d30 = {}, all = { sold = 1, bought = 0, profit = 5000 } },
                saleRate = nil,
                isSlowing = nil,
                inventory = nil,
            }
        end
        DA.Render({ kind = "recipe", row = flaskRow, recipe = flaskRow.recipe, itemID = 13512 }, false)
        check(DA.ledgerCard.horizonFrame:IsShown() and plain(DA.ledgerCard.bodyFs:GetText()) ~= "",
            "ledgerCard must gracefully guard nil inventory, nil saleRate, and nil isSlowing")

        -- Indirect via Disenchant summary line on Personal Ledger card
        ns.Analytics.Model.GetItemDetail = function()
            return {
                windows = { d7 = {}, d30 = {}, all = { sold = 0, bought = 12, profit = 0 } },
                saleRate = 0,
                isSlowing = false,
                deBrokenQty = 12,
                deSoldMatsQty = 11,
                deIndirectProfit = 104000,
                deSoldOutputs = { { itemID = 11178, name = "Large Radiant Shard", qty = 11, profit = 104000 } },
                inventory = { bags = 0, bank = 0, mail = 0, ah = 0, total = 0 },
            }
        end
        DA.Render({ kind = "item", itemID = 10504, name = "Green Lens" }, false)
        local deLedgerTxt = plain(DA.ledgerCard.bodyFs:GetText())
        check(deLedgerTxt:find("Indirect via Disenchant:", 1, true) ~= nil
            and deLedgerTxt:find("DE'd 12x -> Sold mats", 1, true) ~= nil
            and deLedgerTxt:find("10g 40s", 1, true) ~= nil,
            "Personal Ledger card must render Indirect via Disenchant summary when deBrokenQty > 0 (got: " .. deLedgerTxt .. ")")
        ns.Analytics.Model.GetItemDetail = origGetItemDetail
    end

    -- 12g-2. compCard colored heatmap line in Standalone (spectrum) AND Snapshot (24h strip) modes, zero vertical overlap
    do
        local cc = DA.compCard
        local hsf = cc and cc.heatStripFrame
        check(hsf ~= nil and hsf:IsShown() and hsf.captionFs ~= nil,
            "compCard must mount and show heatStripFrame above bodyFs")
        local origGetHeatStrip = ns.Pricing and ns.Pricing.GetItemHeatStrip24h
        local origGetHeatmap = ns.Pricing and ns.Pricing.GetItemHeatmap

        -- Mode A: Standalone (no 24h snapshot curve) -> 12-segment colored spectrum bar + active heat marker
        if ns.Pricing then
            ns.Pricing.GetItemHeatStrip24h = function() return nil end
            ns.Pricing.GetItemHeatmap = function() return nil end
        end
        DA.Render({ kind = "item", itemID = 10504, name = "Green Lens" }, false)
        DA.Layout(1320, 730)
        check(hsf._mode == "spectrum" and hsf.spectrumBar:IsShown() and #(hsf.spectrumSegs or {}) == 12
            and hsf.spectrumMarker ~= nil and hsf.spectrumMarker:IsShown(),
            "Standalone mode must render 12-segment colored Hot/Cold spectrum bar with active marker")
        check(plain(hsf.captionFs:GetText()):find("Sales Heat", 1, true) ~= nil,
            "Standalone mode caption must label Sales Heat (got: " .. plain(hsf.captionFs:GetText()) .. ")")
        check(not (hsf.strip24h and hsf.strip24h.frame and hsf.strip24h.frame:IsShown()),
            "Standalone mode must hide 24h snapshot strip")
        local function pointY(f)
            local pt = f and f._points and f._points[1]
            return tonumber(pt and (pt[5] or pt.y)) or 0
        end
        local hsfY = pointY(hsf)
        local bodyY = pointY(cc.bodyFs)
        check(hsfY < 0 and math.abs(bodyY) >= math.abs(hsfY) + hsf:GetHeight(),
            "compCard.bodyFs must sit cleanly below heatStripFrame with zero vertical overlap (hsfY=" .. tostring(hsfY) .. ", hsfH=" .. tostring(hsf:GetHeight()) .. ", bodyY=" .. tostring(bodyY) .. ")")
        local compTop = pointY(cc)
        local ledTop = pointY(DA.ledgerCard)
        check(math.abs(ledTop) >= math.abs(compTop) + cc:GetHeight(),
            "ledgerCard must sit cleanly below compCard after adding heatStripFrame (zero overlap)")

        -- Mode B: Snapshot mode (24h hourly curve present) -> real 24h colored CreateHeatStrip24h bar
        if ns.Pricing then
            local hourly = {}
            for hr = 0, 23 do hourly[hr] = { avgPrice = 10000 + hr * 400 } end
            ns.Pricing.GetItemHeatStrip24h = function()
                return { hourly = hourly, avgPrice = 14600, medianPrice = 14600, updatedAt = _G.time() }
            end
        end
        DA.Render({ kind = "item", itemID = 10504, name = "Green Lens" }, false)
        DA.Layout(1320, 730)
        check(hsf._mode == "snapshot" and hsf.strip24h ~= nil and hsf.strip24h.frame:IsShown()
            and not hsf.spectrumBar:IsShown(),
            "Snapshot mode must render real 24h colored CreateHeatStrip24h bar and hide standalone spectrum")
        check(plain(hsf.captionFs:GetText()):find("24h Heatmap", 1, true) ~= nil,
            "Snapshot mode caption must label 24h Heatmap (got: " .. plain(hsf.captionFs:GetText()) .. ")")

        if ns.Pricing then
            ns.Pricing.GetItemHeatStrip24h = origGetHeatStrip
            ns.Pricing.GetItemHeatmap = origGetHeatmap
        end
    end

    -- acqCard pills shown for recipe
    check(DA.acqCard.pillRow ~= nil and DA.acqCard.pillRow:IsShown() and DA.acqCard.pills[1].frame:IsShown(),
        "acqCard must render structured status pills for recipes")
    check(plain(DA.acqCard.bodyFs:GetText()):find("Source:", 1, true) ~= nil,
        "acqCard must preserve 'Source:' line for recipes")

    -- 12h. Hidden theme switch sets dirtyThemeRender instead of eagerly rendering; OnShow clears it
    DA.frame:Hide()
    Theme.SetMode("light")
    check(DA.GetState().dirtyThemeRender == true,
        "Theme switch while DeepAnalysis hidden must defer render via dirtyThemeRender=true")
    DA.frame:Show()
    check(DA.GetState().dirtyThemeRender == false,
        "Showing DeepAnalysis frame must flush dirtyThemeRender cleanly")

    -- Full viewport x skin sweep on new visual panels
    for _, sz in ipairs({ { 900, 700 }, { 1320, 730 }, { 1920, 1080 } }) do
        DA.Layout(sz[1], sz[2])
        check(DA.chartsRow.frame:GetWidth() <= sz[1] - 18 and DA.leftCard:GetWidth() <= sz[1] - 18,
            "All visual cards must fit within viewport at " .. sz[1] .. "x" .. sz[2])
    end
    for _, mode in ipairs({ "dark", "light" }) do
        if Theme.SetSkin then Theme.SetSkin("standard") end
        Theme.SetMode(mode)
        check(DA.chartsRow.frame:IsShown() and DA.leftCard.econBarCard:IsShown() and DA.compCard.heatBar:IsShown(),
            "All Feature B visual panels must repaint cleanly in standard/" .. mode)
    end
    for _, skin in ipairs({ "human", "night_elf", "orc", "undead", "goblin" }) do
        if Theme.SetSkin then Theme.SetSkin(skin) end
        check(DA.chartsRow.frame:IsShown() and DA.leftCard.econBarCard:IsShown() and DA.compCard.heatBar:IsShown(),
            "All Feature B visual panels must repaint cleanly in skin=" .. skin)
    end

    app.setTab("dashboard")
    drain()
    if Theme.SetSkin then Theme.SetSkin(origSkin) end
    Theme.SetMode(origMode)
end

-- 13. Permanent CRAFTING BREAKDOWN + USED IN Sections (Shadow Oil, Vendor, Drop, Unused)
do
    local origSkin = Theme.GetSkin and Theme.GetSkin() or "standard"
    local origMode = Theme.GetMode and Theme.GetMode() or "dark"
    local left = assert(DA.leftCard, "DA.leftCard must exist for Crafting Breakdown tests")

    local extraSeed = {
        [3824]  = { 11000, 11400, 11800, 12200, 12600, 13000, 13500 }, -- Shadow Oil
        [3818]  = { 1500,  1550,  1600,  1680,  1720,  1780,  1850  }, -- Fadeleaf
        [3369]  = { 900,   920,   950,   980,   1000,  1050,  1100  }, -- Grave Moss
        [3372]  = { 40,    40,    40,    40,    40,    40,    40    }, -- Leaded Vial
        [13459] = { 82000, 84000, 86000, 89000, 91000, 93000, 95000 }, -- Greater Shadow Protection Potion
        [4304]  = { 1100,  1150,  1200,  1250,  1300,  1350,  1400  }, -- Thick Leather
    }
    local savedPrices, savedDaily = {}, {}
    for id, series in pairs(extraSeed) do
        savedPrices[id] = db.ahPrices[econ][id]
        savedDaily[id] = db.ahDaily[econ][id]
        local buckets = {}
        for i = 1, 7 do
            buckets[i] = { d = day - 7 + i, lastP = series[i], lastQ = 18 - i, at = nowTs - (7 - i) * 86400 }
        end
        db.ahDaily[econ][id] = buckets
        db.ahPrices[econ][id] = { price = series[7], qty = 14, at = nowTs - 90 }
    end
    ns.InvalidatePriceCache()

    -- 13a. Shadow Oil (itemID=3824) opened as kind="item" from Watchlist shows full Crafting Breakdown + Used In
    app.openDeepAnalysis({ kind = "item", itemID = 3824, name = "Shadow Oil" }, { tab = "watchlist", wasQuickLookOpen = false })
    drain()
    local stSO = DA.GetState()
    check(btnText(DA.header.returnBtn) == "< Back to Watchlist",
        "Watchlist return button displays '< Back to Watchlist', got: " .. btnText(DA.header.returnBtn))
    check(stSO.target and stSO.target.kind == "item" and stSO.target.itemID == 3824,
        "Shadow Oil retains kind='item' target identity while showing crafting breakdown")
    check(stSO.hasCraftBreakdown == true and stSO.craftSourceKind == "crafted" and stSO.reagentUsedCount == 3,
        string.format("Shadow Oil displays Crafting Breakdown with 3 reagents (hasCraft=%s, src=%s, reagents=%s)",
            tostring(stSO.hasCraftBreakdown), tostring(stSO.craftSourceKind), tostring(stSO.reagentUsedCount)))
    check(left.econBarCard.craftFrame:IsShown() and not left.econBarCard.rangeFrame:IsShown(),
        "Craftable item Shadow Oil switches econBarCard to 3-bar Craft Cost / Net Sale / Net Profit")
    check(plain(left.reagTitle:GetText()):find("CRAFTING BREAKDOWN", 1, true) ~= nil
        and plain(left.reagTitle:GetText()):find("Alchemy", 1, true) ~= nil,
        "Shadow Oil Crafting Breakdown title names Alchemy: " .. plain(left.reagTitle:GetText()))
    check(DA.chart7d._lastSeries and #DA.chart7d._lastSeries >= 2,
        "Shadow Oil 7d chart plots both Sell Price and Craft Cost series")
    check(left.colHeaders[1]:IsShown() and select(4, left.reagTitle:GetTextColor()) >= 0.9,
        "Active Crafting Breakdown keeps full column headers and un-muted title opacity")

    local soShareCount = 0
    for _, f in ipairs(createdFrames) do
        if f._parent == left and f:IsShown() and f._hasShareBar == true then
            soShareCount = soShareCount + 1
        end
    end
    check(soShareCount >= 2, "Shadow Oil market reagents render Cost Share bars, got: " .. tostring(soShareCount))

    check(stSO.usedInTotalCount >= 6 and stSO.usedInShownCount >= 6,
        "Shadow Oil shows downstream Used In recipes, total=" .. tostring(stSO.usedInTotalCount))
    check(left.usedInTitle:IsShown() and plain(left.usedInTitle:GetText()):find("USED IN", 1, true) ~= nil,
        "Used In section header renders directly below Crafting Breakdown")
    check(DA.usedInRows[1] and DA.usedInRows[1]:IsShown() and DA.usedInRows[1].itemID == 13459,
        "Used In sorts highest-priced downstream product (Greater Shadow Protection Potion 13459) first, got: "
        .. tostring(DA.usedInRows[1] and DA.usedInRows[1].itemID))

    local function pointYLocal(f)
        local pt = f and f._points and f._points[1]
        return tonumber(pt and (pt[5] or pt.y)) or 0
    end
    local lastReagBtn
    for _, f in ipairs(createdFrames) do
        if f._parent == left and f:IsShown() and f._hasShareBar ~= nil and f.qtyFs and f.itemID == 3372 then
            lastReagBtn = f
        end
    end
    check(lastReagBtn ~= nil, "Shadow Oil Leaded Vial (3372) reagent row must be visible")
    local divY = pointYLocal(left.usedInDivider)
    local lrY = pointYLocal(lastReagBtn)
    check(math.abs(divY) >= math.abs(lrY) + 26,
        "Used In divider sits cleanly below last Shadow Oil reagent row without overlap")

    -- Clicking Used In row drills into Greater Shadow Protection Potion and Back returns to Shadow Oil
    DA.usedInRows[1]:Click("LeftButton")
    drain()
    check(DA.GetState().stackDepth == 1 and DA.GetState().target and DA.GetState().target.itemID == 13459,
        "Clicking Shadow Oil Used In row drills into Greater Shadow Protection Potion (13459)")
    check(btnText(DA.header.returnBtn):find("< Back to Shadow Oil", 1, true) ~= nil,
        "Return button after Used In drill-down names Shadow Oil, got: " .. btnText(DA.header.returnBtn))
    DA.header.returnBtn:Click("LeftButton")
    drain()
    check(DA.GetState().stackDepth == 0 and DA.GetState().target and DA.GetState().target.itemID == 3824,
        "< Return restores Shadow Oil (3824)")

    -- 13b. Non-craftable Vendor item Crystal Vial (8925) shows muted 'Not craftable | Vendor' + active Used In
    app.openDeepAnalysis({ kind = "item", itemID = 8925, name = "Crystal Vial" })
    drain()
    local stVial = DA.GetState()
    check(stVial.hasCraftBreakdown == false and stVial.craftSourceKind == "vendor",
        "Crystal Vial classifies as non-craftable Vendor, got: " .. tostring(stVial.craftSourceKind))
    local vialTxt = plain(left.reagEmptyFs:GetText())
    check(left.reagEmptyFs:IsShown() and vialTxt:find("Not craftable", 1, true) ~= nil and vialTxt:find("Vendor", 1, true) ~= nil,
        "Crystal Vial shows 'Not craftable | Vendor', got: " .. vialTxt)
    check(select(4, left.reagTitle:GetTextColor()) < 0.8 and select(4, left.reagEmptyFs:GetTextColor()) < 0.8,
        "Non-craftable Vendor Crafting Breakdown renders grayed-out muted text")
    check(not left.colHeaders[1]:IsShown(), "Non-craftable Crafting Breakdown hides reagent column headers")
    check(stVial.usedInTotalCount > 0 and DA.usedInRows[1]:IsShown(),
        "Vendor item Crystal Vial still renders downstream Used In recipes")

    -- 13c. Thick Leather (4304): craftable from Heavy Leather AND >10 Used In recipes + Show All toggle
    app.openDeepAnalysis({ kind = "item", itemID = 4304, name = "Thick Leather" })
    drain()
    local stTL = DA.GetState()
    check(stTL.hasCraftBreakdown == true and stTL.craftSourceKind == "crafted" and stTL.reagentUsedCount >= 1,
        "Thick Leather shows Leatherworking craft breakdown from Heavy Leather")
    check(stTL.usedInTotalCount > 10 and stTL.usedInShownCount == 10 and left.usedInToggleBtn:IsShown(),
        string.format("Thick Leather caps initial Used In to top 10 of %s with Show all toggle", tostring(stTL.usedInTotalCount)))
    left.usedInToggleBtn:Click("LeftButton")
    drain()
    local stTLExp = DA.GetState()
    local tlCap = math.min(stTLExp.usedInPageSize or 25, stTLExp.usedInTotalCount)
    check(stTLExp.usedInExpanded == true and stTLExp.usedInShownCount == tlCap and #(DA.usedInRows or {}) <= 25,
        string.format("Clicking Show all expands Thick Leather Used In into capped page (shown=%s, cap=%s, pool=%s)",
            tostring(stTLExp.usedInShownCount), tostring(tlCap), tostring(#(DA.usedInRows or {}))))

    -- 13c2. Genuine Non-craftable Drop items: Runecloth (14047) & Black Lotus (13468) show muted Drop + active Used In
    app.openDeepAnalysis({ kind = "item", itemID = 14047, name = "Runecloth" })
    drain()
    local stRC = DA.GetState()
    local rcTxt = plain(left.reagEmptyFs:GetText())
    check(stRC.hasCraftBreakdown == false and stRC.craftSourceKind == "drop"
        and rcTxt:find("Not craftable", 1, true) ~= nil and rcTxt:find("Drop", 1, true) ~= nil,
        "Runecloth shows 'Not craftable | Drop', got: " .. rcTxt)
    check(select(4, left.reagTitle:GetTextColor()) < 0.8 and select(4, left.reagEmptyFs:GetTextColor()) < 0.8,
        "Non-craftable Drop Runecloth renders grayed-out muted text")
    check(stRC.usedInTotalCount > 10 and stRC.usedInShownCount == 10,
        "Runecloth shows Used In recipes downstream, total=" .. tostring(stRC.usedInTotalCount))

    app.openDeepAnalysis({ kind = "item", itemID = 13468, name = "Black Lotus" })
    drain()
    local stBL = DA.GetState()
    local blTxt = plain(left.reagEmptyFs:GetText())
    check(stBL.hasCraftBreakdown == false and stBL.craftSourceKind == "drop"
        and blTxt:find("Drop (Herbalism 300)", 1, true) ~= nil,
        "Black Lotus shows 'Drop (Herbalism 300)', got: " .. blTxt)
    check(stBL.usedInTotalCount > 0 and DA.usedInRows[1]:IsShown(),
        "Black Lotus displays downstream Flask Used In recipes")

    -- 13d. Non-craftable and Unused item Unscanned Relic (999991) shows both muted grayed-out states
    app.openDeepAnalysis({ kind = "item", itemID = 999991, name = "Unscanned Relic" })
    drain()
    local stNone = DA.GetState()
    check(stNone.craftSourceKind == "not_craftable" and plain(left.reagEmptyFs:GetText()) == "Not craftable",
        "Unknown/unused item displays exact 'Not craftable', got: " .. plain(left.reagEmptyFs:GetText()))
    check(stNone.usedInTotalCount == 0 and stNone.usedInShownCount == 0 and left.usedInEmptyFs:IsShown()
        and plain(left.usedInEmptyFs:GetText()):find("Not used in any", 1, true) ~= nil,
        "Unused item displays muted 'Not used in any crafting recipes.', got: " .. plain(left.usedInEmptyFs:GetText()))
    check(select(4, left.usedInTitle:GetTextColor()) < 0.8 and select(4, left.usedInEmptyFs:GetTextColor()) < 0.8,
        "Empty Used In section renders grayed-out muted title and message")

    -- 13e. Craftable end-game weapon Sageblade (22383): active Crafting Breakdown + muted empty Used In
    app.openDeepAnalysis({ kind = "item", itemID = 22383, name = "Sageblade" })
    drain()
    local stSage = DA.GetState()
    check(stSage.hasCraftBreakdown == true and stSage.reagentUsedCount >= 4
        and stSage.usedInTotalCount == 0 and left.usedInEmptyFs:IsShown()
        and select(4, left.usedInEmptyFs:GetTextColor()) < 0.8,
        "Craftable end-game gear Sageblade shows active Crafting Breakdown and grayed-out empty Used In underneath")

    -- 14. Back-button restores parent scroll offset, Crafting Breakdown section, and Used In expanded state
    local function findClickableReagentRow(minItemID)
        for _, f in ipairs(createdFrames) do
            if f._parent == left and f:IsShown() and f._hasShareBar ~= nil and f.qtyFs and f.clickable == true then
                if not minItemID or f.itemID == minItemID then return f end
            end
        end
        return nil
    end
    app.setTab("recipes")
    drain()
    app.openDeepAnalysis({ kind = "recipe", itemID = 13512, name = "Flask of Supreme Power" })
    drain()
    local mw = DA.scrollFrame and DA.scrollFrame:GetScript("OnMouseWheel")
    check(type(mw) == "function", "DA.scrollFrame exposes OnMouseWheel for scroll restoration check")
    mw(DA.scrollFrame, -4)
    local scrolledBefore = DA.GetState().scrollOffset or 0
    check(scrolledBefore > 0, "Mouse wheel scrolls Flask Deep Analysis down (offset=" .. tostring(scrolledBefore) .. ")")
    local flaskReagBtn = findClickableReagentRow()
    check(flaskReagBtn ~= nil, "Flask clickable Crafting Breakdown reagent row is visible")
    flaskReagBtn:Click("LeftButton")
    drain()
    check(DA.GetState().stackDepth == 1 and DA.GetState().target and DA.GetState().target.itemID == flaskReagBtn.itemID,
        "Clicking reagent drilled into child item " .. tostring(flaskReagBtn.itemID))
    DA.header.returnBtn:Click("LeftButton")
    drain()
    local restoredOff = DA.GetState().scrollOffset or 0
    check(DA.GetState().stackDepth == 0 and DA.GetState().target and DA.GetState().target.itemID == 13512
        and math.abs(restoredOff - scrolledBefore) <= 2,
        "Back button restores parent Flask item at prior scroll offset (" .. tostring(restoredOff) .. " vs " .. tostring(scrolledBefore) .. ")")

    -- 14b. Drilling from Crafting Breakdown at scroll=0 jumps back straight to Crafting Breakdown section
    app.setTab("recipes")
    drain()
    app.openDeepAnalysis({ kind = "recipe", itemID = 13512, name = "Flask of Supreme Power" })
    drain()
    check((DA.GetState().scrollOffset or 0) == 0, "Fresh Deep Analysis starts at scrollOffset=0")
    local topReagBtn = findClickableReagentRow()
    check(topReagBtn ~= nil, "Reagent row visible for un-scrolled drill check")
    topReagBtn:Click("LeftButton")
    drain()
    DA.header.returnBtn:Click("LeftButton")
    drain()
    check((DA.GetState().scrollOffset or 0) > 0,
        "Back after un-scrolled Crafting Breakdown click jumps straight to Crafting Breakdown (offset=" .. tostring(DA.GetState().scrollOffset) .. ")")

    -- 14c. Used In Show All expansion and Used In scroll section restore cleanly on Back
    app.setTab("recipes")
    drain()
    app.openDeepAnalysis({ kind = "item", itemID = 4304, name = "Thick Leather" })
    drain()
    if left.usedInToggleBtn and left.usedInToggleBtn:IsShown() then
        left.usedInToggleBtn:Click("LeftButton")
        drain()
    end
    check(DA.GetState().usedInExpanded == true, "Thick Leather Used In expanded before drill-down")
    check(DA.usedInRows[1] and DA.usedInRows[1]:IsShown(), "Thick Leather Used In row[1] visible")
    DA.usedInRows[1]:Click("LeftButton")
    drain()
    DA.header.returnBtn:Click("LeftButton")
    drain()
    check(DA.GetState().target and DA.GetState().target.itemID == 4304
        and DA.GetState().usedInExpanded == true
        and (DA.GetState().scrollOffset or 0) > 0,
        "Back from Thick Leather Used In drill-down restores usedInExpanded and scrolls to Used In section")

    -- Restore seeded prices & dashboard state
    app.setTab("dashboard")
    drain()
    for id in pairs(extraSeed) do
        db.ahPrices[econ][id] = savedPrices[id]
        db.ahDaily[econ][id] = savedDaily[id]
    end
    ns.InvalidatePriceCache()
    if Theme.SetSkin then Theme.SetSkin(origSkin) end
    Theme.SetMode(origMode)
end

-- 15. Deep Analysis initial-open viewport width, live OnSizeChanged guard, and Star tooltip clarity
do
    local function loadFreshDeepAnalysis(viewW, viewH, mainAreaW, mainAreaH)
        local freshMainArea = CreateFrame("Frame", nil, UIParent)
        freshMainArea:SetSize(mainAreaW or 100, mainAreaH or 20)
        local freshView = CreateFrame("Frame", nil, freshMainArea)
        freshView:SetSize(viewW or 100, viewH or 20)
        freshView:Show()
        local freshUI = setmetatable({
            deepAnalysisView = freshView,
            mainArea = freshMainArea,
        }, { __index = app.ui })
        local freshApp = setmetatable({
            ui = freshUI,
            _openingDeepAnalysis = false,
        }, { __index = app })
        local freshAnalytics = setmetatable({}, { __index = ns.Analytics })
        local freshHost = setmetatable({
            app = freshApp,
            Analytics = freshAnalytics,
        }, { __index = ns })
        local origGlobalAnalytics = _G.MerchantMasterAnalytics
        assert(loadfile(hostEnv.addonDir .. "Analytics/UI.lua"))("MerchantMaster", freshHost)
        _G.MerchantMasterAnalytics = origGlobalAnalytics
        return assert(freshHost.DeepAnalysis, "fresh DeepAnalysis must load"), freshView, freshMainArea, freshHost
    end

    local function maxDrawnLineX(chart)
        local mx = 0
        for _, ln in ipairs((chart and chart._lines) or {}) do
            if ln:IsShown() then
                local x1 = tonumber(ln._startPoint and ln._startPoint[3]) or 0
                local x2 = tonumber(ln._endPoint and ln._endPoint[3]) or 0
                if x1 > mx then mx = x1 end
                if x2 > mx then mx = x2 end
            end
        end
        return mx
    end

    local function checkChartPlottedFullWidth(label, chart, expectedFrameW)
        check(chart ~= nil and chart:IsShown(), label .. ": chart must be shown")
        check(chart:GetWidth() == expectedFrameW,
            label .. ": chart frame width must be " .. tostring(expectedFrameW) .. ", got " .. tostring(chart:GetWidth()))
        local pw = tonumber(chart.plotWidth) or 0
        local maxX = maxDrawnLineX(chart)
        check(pw >= expectedFrameW - 140 and math.abs(maxX - pw) <= 1.5,
            string.format("%s: chart lines must span full plotWidth (plotWidth=%.1f, maxLineX=%.1f)", label, pw, maxX))
    end

    -- 15a. Pre-build Layout(1840, 1080) while built == false preserves 1840x1080 for VERY FIRST ShowTarget()
    do
    local daA, viewA = loadFreshDeepAnalysis(100, 20, 100, 20)
    check(daA.GetState().built == false, "15a: fresh DeepAnalysis must start unbuilt")
    daA.Layout(1840, 1080)
    check(daA.GetState().built == false, "15a: pre-build Layout must not eagerly build root")
    local okA = daA.ShowTarget({ kind = "recipe", itemID = 13512, name = "Flask of Supreme Power", row = flaskRow })
    check(okA == true and daA.GetState().built == true, "15a: first ShowTarget must build and render")
    check(daA.scrollChild:GetWidth() == 1822,
        "15a: pre-build Layout(1840, 1080) must yield scrollChild width 1822 on first ShowTarget, got " .. tostring(daA.scrollChild:GetWidth()))
    local tdA = daA.timingDrawer
    check(tdA ~= nil and (tdA.frame or tdA):GetWidth() == 1822,
        "15a: pre-build Layout(1840, 1080) must yield timingDrawer width 1822 on first ShowTarget, got " .. tostring(tdA and (tdA.frame or tdA):GetWidth()))
    checkChartPlottedFullWidth("15a chart24h", daA.chart24h, 906)
    checkChartPlottedFullWidth("15a chart7d", daA.chart7d, 906)
    viewA:Hide()
    end

    -- 15b. No prior Layout() call: live deepAnalysisView:GetWidth() == 1840 sizes scrollChild, timingDrawer, and charts to full width immediately
    local daB, viewB, _, nsB = loadFreshDeepAnalysis(1840, 1080, 100, 20)
    check(daB.GetState().built == false, "15b: fresh DeepAnalysis must start unbuilt")
    local okB = daB.ShowTarget({ kind = "recipe", itemID = 13512, name = "Flask of Supreme Power", row = flaskRow })
    check(okB == true and daB.GetState().built == true, "15b: first ShowTarget without prior Layout must build and render")
    check(daB.scrollChild:GetWidth() == 1822,
        "15b: live deepAnalysisView 1840 must yield scrollChild width 1822 immediately, got " .. tostring(daB.scrollChild:GetWidth()))
    local tdB = daB.timingDrawer
    check(tdB ~= nil and (tdB.frame or tdB):GetWidth() == 1822,
        "15b: live deepAnalysisView 1840 must yield timingDrawer width 1822 immediately, got " .. tostring(tdB and (tdB.frame or tdB):GetWidth()))
    checkChartPlottedFullWidth("15b chart24h", daB.chart24h, 906)
    checkChartPlottedFullWidth("15b chart7d", daB.chart7d, 906)

    -- 15c. root OnSizeChanged re-layouts when resized visibly while preventing re-entrant loops, and OnShow redraws after hidden resize
    do
    local onSizeChanged = daB.frame and daB.frame:GetScript("OnSizeChanged")
    check(type(onSizeChanged) == "function", "15c: DeepAnalysis root must attach OnSizeChanged script")
    -- Hidden view must not re-layout
    viewB:Hide()
    onSizeChanged(daB.frame, 1400, 820)
    check(daB.scrollChild:GetWidth() == 1822,
        "15c: OnSizeChanged while hidden must not re-layout, got " .. tostring(daB.scrollChild:GetWidth()))
    -- Visible resize must re-layout cleanly
    viewB:Show()
    onSizeChanged(daB.frame, 1400, 820)
    check(daB.scrollChild:GetWidth() == 1382,
        "15c: visible OnSizeChanged(1400, 820) must re-layout scrollChild to 1382, got " .. tostring(daB.scrollChild:GetWidth()))
    checkChartPlottedFullWidth("15c visible-resize chart24h", daB.chart24h, 686)
    checkChartPlottedFullWidth("15c visible-resize chart7d", daB.chart7d, 686)
    -- Sub-2px jitter must not trigger redundant re-layout
    local layoutCalls = 0
    local origLayoutB = daB.Layout
    daB.Layout = function(w, h, skip)
        layoutCalls = layoutCalls + 1
        return origLayoutB(w, h, skip)
    end
    onSizeChanged(daB.frame, 1401, 820)
    check(layoutCalls == 0, "15c: sub-2px OnSizeChanged jitter must not invoke Layout, got calls=" .. tostring(layoutCalls))
    -- Re-entrant OnSizeChanged inside Layout must be blocked by guard
    local reentrantCalls = 0
    daB.Layout = function(w, h, skip)
        reentrantCalls = reentrantCalls + 1
        if reentrantCalls == 1 then
            onSizeChanged(daB.frame, 1600, 900)
        end
        return origLayoutB(w, h, skip)
    end
    onSizeChanged(daB.frame, 1520, 880)
    daB.Layout = origLayoutB
    check(reentrantCalls == 1, "15c: re-entrant OnSizeChanged inside Layout must be guarded (expected 1 call, got " .. tostring(reentrantCalls) .. ")")
    check(daB.scrollChild:GetWidth() == 1502,
        "15c: guarded OnSizeChanged(1520, 880) must settle scrollChild width at 1502, got " .. tostring(daB.scrollChild:GetWidth()))
    -- Resize while hidden, then show: OnShow must re-layout and redraw charts at the new width
    viewB:Hide()
    viewB:SetSize(1200, 800)
    onSizeChanged(daB.frame, 1200, 800)
    check(daB.scrollChild:GetWidth() == 1502,
        "15c: resize while hidden must defer layout until visible, got " .. tostring(daB.scrollChild:GetWidth()))
    viewB:Show()
    check(daB.scrollChild:GetWidth() == 1182,
        "15c: OnShow after hidden resize(1200, 800) must re-layout scrollChild to 1182, got " .. tostring(daB.scrollChild:GetWidth()))
    checkChartPlottedFullWidth("15c hidden-to-shown chart24h", daB.chart24h, 586)
    checkChartPlottedFullWidth("15c hidden-to-shown chart7d", daB.chart7d, 586)
    viewB:Hide()
    end

    -- 15d. Star button tooltip reflects Item vs Recipe (and non-item/non-recipe fallback) accurately
    do
    local favBtn = assert(daB.header and daB.header.favBtn, "15d: header.favBtn must exist")
    local favEnter = assert(favBtn:GetScript("OnEnter"), "15d: header.favBtn must have OnEnter")
    local function readFavTooltip(watched)
        favBtn._watched = watched
        GameTooltip:ClearLines()
        GameTooltip:SetText("")
        favEnter(favBtn)
        local line1 = (GameTooltip.GetText and GameTooltip:GetText()) or ""
        if line1 == "" and GameTooltip._lines and GameTooltip._lines[1] then
            line1 = GameTooltip._lines[1]
        end
        GameTooltip:Hide()
        return line1
    end

    viewB:Show()
    daB.ShowTarget({ kind = "recipe", itemID = 13512, name = "Flask of Supreme Power", row = flaskRow })
    local tipRecAdd = readFavTooltip(false)
    local tipRecRem = readFavTooltip(true)
    check(tipRecAdd == "Add Recipe to Watchlist",
        "15d: unwatched recipe star tooltip must say 'Add Recipe to Watchlist', got: " .. tostring(tipRecAdd))
    check(tipRecRem == "Remove Recipe from Watchlist",
        "15d: watched recipe star tooltip must say 'Remove Recipe from Watchlist', got: " .. tostring(tipRecRem))

    daB.ShowTarget({ kind = "item", itemID = 13468, name = "Black Lotus" })
    local tipItemAdd = readFavTooltip(false)
    local tipItemRem = readFavTooltip(true)
    check(tipItemAdd == "Add Item to Watchlist",
        "15d: unwatched item star tooltip must say 'Add Item to Watchlist', got: " .. tostring(tipItemAdd))
    check(tipItemRem == "Remove Item from Watchlist",
        "15d: watched item star tooltip must say 'Remove Item from Watchlist', got: " .. tostring(tipItemRem))

    daB.ShowTarget({ kind = "writ", itemID = 13512, name = "Writ Target" })
    local tipFallbackAdd = readFavTooltip(false)
    local tipFallbackRem = readFavTooltip(true)
    check(tipFallbackAdd == "Add to Watchlist",
        "15d: unwatched fallback star tooltip must say 'Add to Watchlist', got: " .. tostring(tipFallbackAdd))
    check(tipFallbackRem == "Remove from Watchlist",
        "15d: watched fallback star tooltip must say 'Remove from Watchlist', got: " .. tostring(tipFallbackRem))
    viewB:Hide()

    -- 15e. UIUX-26: Narrow (<860px) sticky header button compaction & allAh.titleFs right anchor
    viewB:Show()
    daB.ShowTarget({ kind = "recipe", itemID = 13512, name = "Flask of Supreme Power", row = flaskRow })
    daB.Layout(716, 540)
    local hdrB = daB.header
    check(hdrB and hdrB.wowheadBtn:GetText() == "WH" and hdrB.wowheadBtn:GetWidth() == 46,
        "15e: UIUX-26 narrow viewport compacts wowheadBtn to 'WH' (46px)")
    check(hdrB.searchBtn:GetText() == "AH" and hdrB.searchBtn:GetWidth() == 54,
        "15e: UIUX-26 narrow viewport compacts searchBtn to 'AH' (54px)")
    check(hdrB.returnBtn:GetWidth() <= 140,
        "15e: UIUX-26 narrow viewport caps returnBtn width <= 140px (got " .. tostring(hdrB.returnBtn:GetWidth()) .. ")")
    if daB.allAhCard and daB.allAhCard:IsShown() and daB.allAhCard.titleFs then
        local anchoredRight = false
        for _, pt in ipairs(daB.allAhCard.titleFs._points or {}) do
            if pt[1] == "RIGHT" and pt[2] == (daB.allAhCard.filterBtns and daB.allAhCard.filterBtns.faction8) then
                anchoredRight = true
            end
        end
        check(anchoredRight, "15e: UIUX-26 allAh.titleFs anchors RIGHT to leftmost filter button")
    end
    daB.Layout(1200, 760)
    check(hdrB.wowheadBtn:GetText() == "Wowhead" and hdrB.wowheadBtn:GetWidth() == 86,
        "15e: UIUX-26 wide viewport restores wowheadBtn to 'Wowhead' (86px)")
    check(hdrB.searchBtn:GetText() == "Search AH" and hdrB.searchBtn:GetWidth() == 92,
        "15e: UIUX-26 wide viewport restores searchBtn to 'Search AH' (92px)")
    end

    -- 15f. Scoped Quick Refresh icon-only button in Deep Analysis header (scopeKey = "deep")
    do
    local hdrB = daB.header
    local origStart = nsB.MarketScan and nsB.MarketScan.StartScopedQuickRefresh
    local origCancel = nsB.MarketScan and nsB.MarketScan.CancelQuickRefresh
    local origGetState = nsB.MarketScan and nsB.MarketScan.GetQuickRefreshState
    local origVendor = nsB.VENDOR_REAGENTS
    local origDE = nsB.GetItemDEBreakdown
    local origRecipes = nsB.RECIPES
    local origAH = _G.AuctionHouseFrame
    local origAHShown = origAH and origAH.IsShown and origAH:IsShown()

    local qrBtn = hdrB and hdrB.quickRefreshBtn
    check(qrBtn ~= nil and qrBtn:IsShown(), "15f: Deep Analysis hdr.quickRefreshBtn exists and is shown")
    check(qrBtn:GetWidth() == 28 and qrBtn:GetHeight() == 28, "15f: hdr.quickRefreshBtn is 28x28")
    check((qrBtn.fs and qrBtn.fs:GetText() or "") == "", "15f: hdr.quickRefreshBtn is icon-only (no text label)")
    check(qrBtn._mmIcon ~= nil and tostring(qrBtn._mmIcon._texture or ""):find("icon_refresh", 1, true) ~= nil,
        "15f: hdr.quickRefreshBtn uses T.ASSETS.icon_refresh")

    -- Verify header anchor chain: favBtn -> quickRefreshBtn -> addBtn (zero overlap)
    local qrAnchoredToAdd, favAnchoredToQR = false, false
    for _, pt in ipairs(qrBtn._points or {}) do
        if pt[1] == "RIGHT" and pt[2] == hdrB.addBtn and pt[3] == "LEFT" and pt[4] == -6 then
            qrAnchoredToAdd = true
        end
    end
    for _, pt in ipairs(hdrB.favBtn._points or {}) do
        if pt[1] == "RIGHT" and pt[2] == qrBtn and pt[3] == "LEFT" and pt[4] == -6 then
            favAnchoredToQR = true
        end
    end
    check(qrAnchoredToAdd and favAnchoredToQR,
        "15f: hdr.quickRefreshBtn anchors left of hdr.addBtn (-6,0) and hdr.favBtn anchors left of hdr.quickRefreshBtn (-6,0)")

    -- Scope collection: target + tradeable scroll + direct & recursive sub-craft reagents + DE outputs + Used In recipes (output + companion) - vendor skipped
    local tgtID, scrollID, directReagID, subCraftID, subRawID, vendorID, deOutID, usedInOutID, usedInCompID =
        910001, 910002, 910003, 910004, 910005, 910006, 910007, 910008, 910009
    local mainRec = {
        spellID = 910901, name = "Deep QR Target Armor", prof = "blacksmithing", skill = 300,
        outputItemID = tgtID, recipeItemID = scrollID, numMade = 1,
        reagents = {
            { itemID = directReagID, qty = 2 },
            { itemID = subCraftID, qty = 1 },
            { itemID = vendorID, qty = 1 },
        },
    }
    local subRec = {
        spellID = 910902, name = "Deep QR Sub Bar", prof = "blacksmithing", skill = 250,
        outputItemID = subCraftID, numMade = 1,
        reagents = {
            { itemID = subRawID, qty = 3 },
            { itemID = vendorID, qty = 1 },
        },
    }
    local usedInRec = {
        spellID = 910903, name = "Deep QR Used-In Upgrade", prof = "blacksmithing", skill = 300,
        outputItemID = usedInOutID, numMade = 1,
        reagents = {
            { itemID = tgtID, qty = 1 },
            { itemID = usedInCompID, qty = 2 },
            { itemID = vendorID, qty = 1 },
        },
    }
    nsB.VENDOR_REAGENTS = setmetatable({ [vendorID] = 250, [910998] = 100 }, { __index = origVendor or {} })
    local testRecs = {}
    for i, rec in ipairs(origRecipes or {}) do testRecs[i] = rec end
    testRecs[#testRecs + 1] = mainRec
    testRecs[#testRecs + 1] = subRec
    testRecs[#testRecs + 1] = usedInRec
    nsB.RECIPES = testRecs
    nsB.GetItemDEBreakdown = function(id)
        if id == tgtID then
            return {
                qualityName = "Uncommon", ilvl = 55, className = "Armor",
                netCopper = 12000,
                outcomes = { { matID = deOutID, matRate = 1.0, minAmount = 1, maxAmount = 2, unitPrice = 8000, evNet = 12000 } },
            }
        end
        return origDE and origDE(id) or nil
    end

    local startCalls, cancelCalls, mockState = {}, {}, nil
    nsB.MarketScan = nsB.MarketScan or {}
    nsB.MarketScan.StartScopedQuickRefresh = function(ids, opts)
        startCalls[#startCalls + 1] = { ids = ids, opts = opts }
        mockState = { active = true, scopeKey = opts and opts.scopeKey, done = 1, total = #(ids or {}), label = opts and opts.label }
        return true, "started"
    end
    nsB.MarketScan.CancelQuickRefresh = function(scopeKey)
        cancelCalls[#cancelCalls + 1] = scopeKey
        mockState = nil
        return true
    end
    nsB.MarketScan.GetQuickRefreshState = function(scopeKey)
        if mockState and mockState.scopeKey == scopeKey then return mockState end
        return nil
    end

    if _G.AuctionHouseFrame then _G.AuctionHouseFrame:Hide() end
    daB.ShowTarget({ kind = "recipe", itemID = tgtID, name = "Deep QR Target Armor", recipe = mainRec, row = { recipe = mainRec, outputItemID = tgtID, name = "Deep QR Target Armor" } })

    local collected = daB.CollectQuickRefreshItems()
    local cSet = {}
    for _, id in ipairs(collected) do cSet[id] = (cSet[id] or 0) + 1 end
    check(cSet[tgtID] == 1 and cSet[scrollID] == 1 and cSet[directReagID] == 1
        and cSet[subCraftID] == 1 and cSet[subRawID] == 1 and cSet[deOutID] == 1
        and cSet[usedInOutID] == 1 and cSet[usedInCompID] == 1 and cSet[vendorID] == nil
        and #collected == 8,
        "15f: DeepAnalysis.CollectQuickRefreshItems gathers target+scroll+direct+sub-craft+DE+UsedIn(output+companion) deduped & skips vendor (got " .. tostring(#collected) .. ")")

    -- AH closed state, tooltip scope & chat notice on click
    local origChat = _G.DEFAULT_CHAT_FRAME
    local chatMsgs = {}
    _G.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) chatMsgs[#chatMsgs + 1] = tostring(m) end }
    check(qrBtn:IsShown() and qrBtn._qrState == "ah_closed" and (qrBtn:GetAlpha() or 1) < 0.8,
        "15f: hdr.quickRefreshBtn stays visible & dimmed when AH is closed")
    qrBtn:GetScript("OnEnter")(qrBtn)
    local closedTip = table.concat(GameTooltip._lines or {}, "\n")
    check(closedTip:find("Quick Refresh (8 items)", 1, true) ~= nil
        and closedTip:find("target, reagents, DE outputs, and Used In recipes", 1, true) ~= nil
        and closedTip:find("Open the Auction House to scan these items.", 1, true) ~= nil,
        "15f: AH-closed tooltip shows item count, scope, and AH prompt (got: " .. closedTip .. ")")
    qrBtn:Click("LeftButton")
    check(#startCalls == 0 and #chatMsgs == 1 and chatMsgs[1]:find("Open the Auction House", 1, true) ~= nil,
        "15f: clicking hdr.quickRefreshBtn while AH closed does not scan and emits chat notice")

    -- Classic AH (AuctionFrame open without C_AuctionHouse) stays dimmed & emits modern-AH notice
    local origCAH = _G.C_AuctionHouse
    local origAF = _G.AuctionFrame
    _G.C_AuctionHouse = nil
    _G.AuctionFrame = { IsShown = function() return true end }
    qrBtn:GetScript("OnEnter")(qrBtn)
    check(qrBtn._qrState == "ah_closed" and qrBtn._qrAHOpen == false,
        "15f: Classic AuctionFrame without C_AuctionHouse stays dimmed matching MarketScan.IsAHOpen()")
    qrBtn:Click("LeftButton")
    check(#startCalls == 0 and #chatMsgs == 2 and chatMsgs[2]:find("modern Auction House", 1, true) ~= nil,
        "15f: Classic AH click emits modern-AH notice")
    _G.C_AuctionHouse = origCAH
    _G.AuctionFrame = origAF

    -- AH open -> start, progress tooltip, cancel, and onComplete refresh
    if _G.AuctionHouseFrame then
        _G.AuctionHouseFrame:Show()
    else
        _G.AuctionHouseFrame = { IsShown = function() return true end }
    end
    qrBtn:GetScript("OnEnter")(qrBtn)
    local openTip = table.concat(GameTooltip._lines or {}, "\n")
    check(qrBtn._qrState == "ready" and (qrBtn:GetAlpha() or 0) == 1
        and openTip:find("Scans live AH prices for target, reagents, DE outputs, and Used In recipes (8 items).", 1, true) ~= nil,
        "15f: AH-open tooltip explains full Deep Analysis scope & count")

    -- Empty target click while AH open emits clear notice instead of silent no-op
    daB.ShowTarget({ kind = "item", itemID = 910998, name = "Vendor Only Item" })
    qrBtn:Click("LeftButton")
    check(#startCalls == 0 and qrBtn._qrState == "empty" and #chatMsgs == 3
        and chatMsgs[3]:find("No AH-scannable items", 1, true) ~= nil,
        "15f: clicking hdr.quickRefreshBtn when empty emits clear notice")
    daB.ShowTarget({ kind = "recipe", itemID = tgtID, name = "Deep QR Target Armor", recipe = mainRec, row = { recipe = mainRec, outputItemID = tgtID, name = "Deep QR Target Armor" } })

    qrBtn:Click("LeftButton")
    check(#startCalls == 1 and startCalls[1].opts.scopeKey == "deep"
        and startCalls[1].opts.label == "Deep Analysis" and #startCalls[1].ids == 8,
        "15f: clicking hdr.quickRefreshBtn invokes StartScopedQuickRefresh with scopeKey='deep'")
    check(qrBtn._qrState == "scanning", "15f: hdr.quickRefreshBtn enters scanning state")
    mockState.done = 3
    qrBtn:GetScript("OnEnter")(qrBtn)
    local scanTip = table.concat(GameTooltip._lines or {}, "\n")
    check(scanTip:find("Scanning 3/8... (click to cancel)", 1, true) ~= nil,
        "15f: scanning tooltip displays progress and cancel hint (got: " .. scanTip .. ")")

    qrBtn:Click("LeftButton")
    check(#cancelCalls == 1 and cancelCalls[1] == "deep" and qrBtn._qrState == "ready",
        "15f: clicking hdr.quickRefreshBtn while scanning cancels 'deep' scope")

    local origDARefresh = daB.Refresh
    local daRefreshed = 0
    daB.Refresh = function(...)
        daRefreshed = daRefreshed + 1
        return origDARefresh(...)
    end
    startCalls[1].opts.onComplete()
    daB.Refresh = origDARefresh
    check(daRefreshed == 1, "15f: Deep Analysis onComplete triggers DeepAnalysis.Refresh() immediately")

    -- Secret-value / secret-table hardening across AuctionHouseFrame, CollectQuickRefreshItems & QR.showTooltip
    do
    local origIsSecretVal, origIsSecretTbl = _G.issecretvalue, _G.issecrettable
    local secretTbl = setmetatable({}, { __index = function() error("secret table indexed") end })
    local secretNum = setmetatable({}, { __tostring = function() error("secret val tostring") end })
    _G.issecrettable = function(v) return v == secretTbl end
    _G.issecretvalue = function(v) return v == secretNum or v == secretTbl end

    -- Secret reagent / mover / st.done / st.total values never throw in CollectQuickRefreshItems & QR.showTooltip
    daB.ShowTarget({ kind = "recipe", itemID = tgtID, name = "Deep QR Target Armor", recipe = mainRec, row = { recipe = mainRec, outputItemID = tgtID, name = "Deep QR Target Armor" } })
    local origReagents = mainRec.reagents
    mainRec.reagents = {
        secretTbl,
        { itemID = secretNum, qty = 1 },
        { itemID = directReagID, qty = 1 },
    }
    local stData = daB.GetState and daB.GetState().data
    local origMovers = stData and stData.movers
    if stData then
        stData.movers = { secretTbl, { itemID = secretNum }, { itemID = subCraftID } }
    end
    local okSecCollect, secCollected = pcall(daB.CollectQuickRefreshItems)
    mainRec.reagents = origReagents
    if stData then stData.movers = origMovers end
    local secHasDirect, secHasSub = false, false
    for _, id in ipairs(secCollected or {}) do
        if id == directReagID then secHasDirect = true
        elseif id == subCraftID then secHasSub = true end
    end
    check(okSecCollect and secHasDirect and (not stData or secHasSub),
        "15f: CollectQuickRefreshItems safely skips secret reagent/mover tables & itemIDs without throwing")
    mockState = { active = true, scopeKey = "deep", done = secretNum, total = secretNum, label = "Deep Analysis" }
    local okSecTip = pcall(function() qrBtn:GetScript("OnEnter")(qrBtn) end)
    mockState = nil
    check(okSecTip, "15f: QR.showTooltip safely handles secret st.done / st.total without throwing")

    _G.issecretvalue = origIsSecretVal
    _G.AuctionHouseFrame = secretTbl
    local okSecTbl = pcall(function()
        qrBtn:GetScript("OnEnter")(qrBtn)
        qrBtn:Click("LeftButton")
    end)
    check(okSecTbl and qrBtn._qrState == "ah_closed" and qrBtn._qrAHOpen == false and #startCalls == 1,
        "15f: Deep Analysis quickRefreshBtn handles secret-table AuctionHouseFrame without crashing or treating AH as open")

    local secretBool = {}
    _G.issecrettable = function() return false end
    _G.issecretvalue = function(v) return v == secretBool end
    _G.AuctionHouseFrame = { IsShown = function() return secretBool end }
    local okSecVal = pcall(function()
        qrBtn:GetScript("OnEnter")(qrBtn)
        qrBtn:Click("LeftButton")
    end)
    check(okSecVal and qrBtn._qrState == "ah_closed" and qrBtn._qrAHOpen == false and #startCalls == 1,
        "15f: Deep Analysis quickRefreshBtn handles secret IsShown() return without crashing or treating AH as open")
    _G.issecretvalue, _G.issecrettable = origIsSecretVal, origIsSecretTbl
    end
    _G.DEFAULT_CHAT_FRAME = origChat

    _G.AuctionHouseFrame = origAH
    if origAH and origAH.SetShown then origAH:SetShown(origAHShown == true) end
    nsB.RECIPES = origRecipes
    nsB.VENDOR_REAGENTS = origVendor
    nsB.GetItemDEBreakdown = origDE
    nsB.MarketScan.StartScopedQuickRefresh = origStart
    nsB.MarketScan.CancelQuickRefresh = origCancel
    nsB.MarketScan.GetQuickRefreshState = origGetState
    end
    viewB:Hide()
end

-- 16. Craft Speed & Profit / Hour card (direct cast time, 4.0s DE time, cooldown cap, non-craft hide, vertical alignment)
do
    -- Seed DE shard price so Mender's Leather Shoes (252533, BoP, ct=12500ms, sf=2249) & Skirmisher's Mail Boots (252564, sf=2249) yield priced DE outcomes
    db.ahPrices[econ][11177] = { price = 85000, qty = 20, at = nowTs - 60 } -- Small Radiant Shard
    db.ahPrices[econ][11138] = { price = 45000, qty = 20, at = nowTs - 60 } -- Small Glowing Shard
    db.ahPrices[econ][4234] = { price = 1500, qty = 80, at = nowTs - 60 }   -- Heavy Leather
    db.ahPrices[econ][4233] = { price = 2500, qty = 40, at = nowTs - 60 }   -- Cured Medium Hide
    db.ahPrices[econ][5500] = { price = 8000, qty = 30, at = nowTs - 60 }   -- Iridescent Pearl
    db.ahPrices[econ][3864] = { price = 9000, qty = 30, at = nowTs - 60 }   -- Citrine
    ns.InvalidatePriceCache()

    -- Verify Field Guide legacy trait defaults and override behavior
    local MP = assert(ns.MP, "ns.MP must exist")
    local legDef = MP.GetEffectiveLegacy({})
    check(legDef.fieldGuide == 0 and legDef.campCdSec == 3600,
        "16: Default Field Guide rank=0 yields 3600s camp station CD")
    local legFg3 = MP.GetEffectiveLegacy({ fieldGuideOverride = 3 })
    check(legFg3.fieldGuide == 3 and legFg3.campCdSec == 2700,
        "16: Field Guide rank=3 override yields 2700s (45m) camp station CD")

    local shoesRec, skirmRec
    for _, r in ipairs(ns.RECIPES or {}) do
        if r.outputItemID == 252533 then shoesRec = r
        elseif r.outputItemID == 252564 then skirmRec = r end
    end
    check(shoesRec ~= nil and shoesRec.castTimeMs == 12500 and shoesRec.spellFocusID == 2249,
        "16: Mender's Leather Shoes recipe found with 12.5s cast time and Tanning Rack focus (2249)")
    check(skirmRec ~= nil and skirmRec.castTimeMs == 12500 and skirmRec.spellFocusID == 2249,
        "16: Skirmisher's Mail Boots recipe found with 12.5s cast time and Tanning Rack focus (2249)")

    -- Repro exact bug: opening Deep Analysis from Disenchantment Crafter passes a DE row as target.row
    local evalDeRow = ns.DisenchantCrafterModel and ns.DisenchantCrafterModel.EvaluateRecipe
        and ns.DisenchantCrafterModel.EvaluateRecipe(shoesRec, {
            economy = econ,
            applyAHCut = true,
            arcaneSalvager = (db.disenchantCrafterArcaneSalvager == true),
        }, nil, {}) or nil
    check(evalDeRow ~= nil and evalDeRow.avgDE ~= nil and evalDeRow.avgVendor == nil,
        "16: DisenchantCrafterModel evaluates Mender's Leather Shoes DE row without avgVendor")

    app.openDeepAnalysis({ kind = "recipe", recipe = shoesRec, row = evalDeRow }, { tab = "disenchant_crafter" })
    drain()
    local stShoes = DA.GetState()
    local gph = DA.gphCard
    local deC = DA.deCard
    check(stShoes.vcRow == nil or stShoes.vcRow.avgVendor ~= nil,
        "16: Disenchant Crafter row must never be misidentified as Vendor Crafter vcRow")
    check(stShoes.gphShown == true and gph ~= nil and gph:IsShown(), "16: Craft Speed & Profit/hr card shows on Mender's Leather Shoes")
    check(stShoes.deShown == true and deC ~= nil and deC:IsShown(), "16: Disenchanting Analysis card shows on Mender's Leather Shoes")
    check(stShoes.gphStationInfo ~= nil and stShoes.gphStationInfo.name == "Tanning Rack"
        and stShoes.gphStationInfo.craftsPerWindow == 72,
        "16: Tanning Rack reports 72 crafts per 15m active window for 12.5s craft")
    check(math.abs((stShoes.gphCraftSec or 0) - 12.5) < 0.01 and math.abs((stShoes.gphDePerItemSec or 0) - 4.0) < 0.01,
        string.format("16: Craft=12.5s and DE=4.0s/item (3.0s cast + 1.0s buffer), got craft=%.2f de=%.2f",
            stShoes.gphCraftSec or -1, stShoes.gphDePerItemSec or -1))

    local deRoute, deFg3Route, deExRoute, vRoute, vFg3Route, vExRoute, ahRoute
    for _, rr in ipairs(stShoes.gphRows or {}) do
        if rr.key == "de" then deRoute = rr
        elseif rr.key == "de_fg3" then deFg3Route = rr
        elseif rr.key == "de_ex_station" then deExRoute = rr
        elseif rr.key == "vendor" then vRoute = rr
        elseif rr.key == "vendor_fg3" then vFg3Route = rr
        elseif rr.key == "vendor_ex_station" then vExRoute = rr
        elseif rr.key == "ah" then ahRoute = rr end
    end
    check(ahRoute == nil, "16: BoP item excludes AH Sell route from Craft Speed & Profit/hr")
    check(deRoute ~= nil and deRoute.stationCapped == true and deRoute.cycleText == "15m/60m"
        and math.abs(deRoute.craftsPerHr - 72) < 0.01 and math.abs(deRoute.qtyPerHr - 72) < 0.01,
        "16: Tanning Rack Disenchant Base caps crafts/hr at 72 (15m active / 60m cycle)")
    check(deRoute.profitPerHr == math.floor(deRoute.profitPerCraft * 72 + 0.5),
        "16: Tanning Rack Disenchant Base profit/hr equals profitPerCraft * 72")
    check(deFg3Route ~= nil and deFg3Route.cycleText == "15m/45m" and deFg3Route.isPerkRow == true
        and math.abs(deFg3Route.craftsPerHr - 96) < 0.01 and math.abs(deFg3Route.qtyPerHr - 96) < 0.01,
        "16: Tanning Rack Field Guide 3/3 second line raises crafts/hr to 96 (15m active / 45m cycle)")
    check(deFg3Route.profitPerHr == math.floor(deFg3Route.profitPerCraft * 96 + 0.5),
        "16: Tanning Rack Field Guide 3/3 profit/hr equals profitPerCraft * 96")
    check(deExRoute ~= nil and deExRoute.label == "  Ex Tanning Rack req" and deExRoute.isPotentialMax == true
        and deExRoute.stationCapped == false and deExRoute.isBest == false
        and math.abs(deExRoute.craftsPerHr - (3600 / 16.5)) < 0.01
        and deExRoute.profitPerHr == math.floor(deExRoute.profitPerCraft * (3600 / 16.5) + 0.5),
        "16: Tanning Rack Disenchant Ex-station row shows uninterrupted potential max (~218.2/hr) without overriding Best route")
    check(vRoute ~= nil and vRoute.cycleText == "15m/60m" and math.abs(vRoute.craftsPerHr - 72) < 0.01
        and vFg3Route ~= nil and vFg3Route.cycleText == "15m/45m" and math.abs(vFg3Route.craftsPerHr - 96) < 0.01
        and vExRoute ~= nil and vExRoute.label == "  Ex Tanning Rack req" and vExRoute.isPotentialMax == true
        and math.abs(vExRoute.craftsPerHr - 288) < 0.01,
        "16: Tanning Rack Vendor Base (72/hr), FG 3/3 (96/hr), and Ex Tanning Rack req (288/hr) all render accurately")
    check(#(gph.rows or {}) >= 9, "16: gphCard pools at least 9 rows for 3 routes x (base + FG3 + Ex station)")

    -- Sewing Machine (2264) also emits Ex Sewing Machine req potential max row
    local sewRec = { name = "Devilsaur Leggings", prof = "leatherworking", skill = 300, ct = 60000, sf = 2264 }
    local sewModel = DA.BuildCraftSpeedModel({ crec = sewRec, cr = { craftCost = 50000 }, sellUnit = 80000, applyAHCut = true })
    check(sewModel and #sewModel.rows == 3
        and sewModel.rows[1].key == "ah" and math.abs(sewModel.rows[1].craftsPerHr - 15) < 0.01
        and sewModel.rows[2].key == "ah_fg3" and math.abs(sewModel.rows[2].craftsPerHr - 20) < 0.01
        and sewModel.rows[3].key == "ah_ex_station" and sewModel.rows[3].label == "  Ex Sewing Machine req"
        and sewModel.rows[3].isPotentialMax == true and math.abs(sewModel.rows[3].craftsPerHr - 60) < 0.01,
        "16: Sewing Machine emits AH Base (15/hr), FG 3/3 (20/hr), and Ex Sewing Machine req (60/hr potential max)")
    if DA.layoutGphCard then
        DA.layoutGphCard(560)
        local rEx = gph.rows and gph.rows[3]
        check(rEx ~= nil and (rEx.routeFs:GetText() or ""):find("Ex ", 1, true) ~= nil
            and #(rEx.routeFs:GetText() or "") < #("  Ex Tanning Rack req"),
            "16: compactGph shortens Ex-station label cleanly without overflow")
        DA.layoutGphCard(860)
    end
    if gph.rows and gph.rows[1] and gph.rows[1]:GetScript("OnEnter") then
        GameTooltip:Hide()
        gph.rows[1]:GetScript("OnEnter")(gph.rows[1])
        check(GameTooltip:IsShown(), "16: Hovering GPH route row displays GameTooltip")
        if gph.rows[1]:GetScript("OnLeave") then gph.rows[1]:GetScript("OnLeave")(gph.rows[1]) end
    end
    check(deRoute.profitPerCraft > 0 and vRoute.profitPerCraft < 0 and vRoute.profitPerCraft ~= deRoute.profitPerCraft
        and vRoute.profitPerHr ~= deRoute.profitPerHr,
        string.format("16: Vendor profit (%s) must reflect vendor floor loss and differ from DE profit (%s)",
            tostring(vRoute.profitPerCraft), tostring(deRoute.profitPerCraft)))

    -- Intermediate Field Guide ranks (1/3 = -8% -> 3312s = 78.26/hr, 2/3 = -17% -> 2988s = 86.75/hr)
    local fg1Model = DA.BuildCraftSpeedModel({ crec = skirmRec, cr = { craftCost = 50000 }, vendorFloor = 4256, isBoP = true, fieldGuideRank = 1 })
    local fg2Model = DA.BuildCraftSpeedModel({ crec = skirmRec, cr = { craftCost = 50000 }, vendorFloor = 4256, isBoP = true, fieldGuideRank = 2 })
    check(fg1Model and fg1Model.rows[1] and math.abs(fg1Model.rows[1].craftsPerHr - (72 * 3600 / 3312)) < 0.01
        and fg1Model.rows[2] and fg1Model.rows[2].key == "vendor_fg3" and math.abs(fg1Model.rows[2].craftsPerHr - 96) < 0.01,
        "16: Field Guide 1/3 (-8%) yields ~78.3/hr alongside 96/hr FG 3/3 second line")
    check(fg2Model and fg2Model.rows[1] and math.abs(fg2Model.rows[1].craftsPerHr - (72 * 3600 / 2988)) < 0.01,
        "16: Field Guide 2/3 (-17%) yields ~86.7/hr")

    -- Vertical list checks on deCard + retired hidden legacy FontStrings removed (LIST-051)
    check((stShoes.deStatUsed or 0) >= 4, "16: deCard shows >= 4 vertical stat rows, got " .. tostring(stShoes.deStatUsed))
    check(deC.summaryFs == nil and deC.exitFs == nil,
        "16: deCard retires dead hidden summaryFs/exitFs in favor of statRows")
    local prevStatY = nil
    for idx = 1, stShoes.deStatUsed do
        local sr = deC.statRows and deC.statRows[idx]
        check(sr ~= nil and sr:IsShown(), "16: deCard statRow #" .. idx .. " must be shown")
        local _, _, _, _, sy = sr:GetPoint(1)
        if prevStatY ~= nil then
            check(sy < prevStatY, "16: deCard statRows stack downward vertically")
        end
        prevStatY = sy
    end

    -- Vertical column alignment + side-by-side (W >= 960) and stacked (W < 960) checks
    local function verifyGphColAlignment(tag)
        check(#(gph.colHeaders or {}) == 6 and gph.rows and gph.rows[1] and gph.rows[1]:IsShown(),
            tag .. ": Craft Speed card renders 6 headers and visible data row 1")
        local hdrKeys = { "routeFs", "cycleFs", "craftsFs", "qtyFs", "profitFs", "gphFs" }
        local row1 = gph.rows[1]
        check(row1.routeFs._justifyH == "LEFT" and gph.colHeaders[1]._justifyH == "LEFT",
            tag .. ": Route column header & data cell are both LEFT-aligned")
        check(math.abs((row1.routeFs:GetWidth() or 0) - (gph.colHeaders[1]:GetWidth() or -1)) < 0.01,
            tag .. ": Route column header & data cell have matching widths")
        for idx = 2, 6 do
            local hfs = gph.colHeaders[idx]
            local dfs = row1[hdrKeys[idx]]
            check(hfs._justifyH == "RIGHT" and dfs._justifyH == "RIGHT",
                tag .. ": Column #" .. idx .. " header & data cell are both RIGHT-aligned")
            local _, _, _, hx = hfs:GetPoint(1)
            local _, _, _, dx = dfs:GetPoint(1)
            check(math.abs((hfs:GetWidth() or 0) - (dfs:GetWidth() or -1)) < 0.01
                and math.abs((hx + 14) - (dx + 2)) < 0.01,
                string.format("%s: Column #%d vertically aligned (hx=%.1f dx=%.1f hw=%.1f dw=%.1f)",
                    tag, idx, hx or 0, dx or 0, hfs:GetWidth() or 0, dfs:GetWidth() or 0))
        end
    end

    DA.Layout(1320, 730)
    local _, _, _, deX1320, deY1320 = deC:GetPoint(1)
    local _, _, _, gphX1320, gphY1320 = gph:GetPoint(1)
    check(deX1320 == 0 and math.abs(deY1320 - gphY1320) < 0.01
        and math.abs(gphX1320 - (deC:GetWidth() + 10)) < 0.01
        and deC:GetHeight() == gph:GetHeight()
        and (deC:GetWidth() + 10 + gph:GetWidth()) == DA.scrollChild:GetWidth(),
        "16: deCard (left) and gphCard (right) sit side-by-side with equal height at 1320x730")
    verifyGphColAlignment("16 (side-by-side 1320x730)")

    DA.Layout(900, 700)
    local _, _, _, deX900, deY900 = deC:GetPoint(1)
    local _, _, _, gphX900, gphY900 = gph:GetPoint(1)
    check(deX900 == 0 and gphX900 == 0 and gphY900 < deY900
        and deC:GetWidth() == DA.scrollChild:GetWidth() and gph:GetWidth() == DA.scrollChild:GetWidth(),
        "16: deCard and gphCard stack full-width vertically below W=960 (900x700)")
    verifyGphColAlignment("16 (stacked 900x700)")
    DA.Layout(1320, 730)

    -- Multi-yield craft check (numMade > 1) & per-craft cr.craftCost non-double-multiply guard
    local multiRec
    for _, r in ipairs(ns.RECIPES or {}) do
        if not r.isEnchant and not r.bop and (r.numMade or 1) > 1 and r.outputItemID and not r.cd then
            multiRec = r
            break
        end
    end
    if multiRec then
        db.ahPrices[econ][multiRec.outputItemID] = { price = 5000, qty = 15, at = nowTs - 60 }
        for _, rg in ipairs(multiRec.reagents or {}) do
            local rid = rg[1] or rg.itemID
            if rid then db.ahPrices[econ][rid] = db.ahPrices[econ][rid] or { price = 100, qty = 50, at = nowTs - 60 } end
        end
        ns.InvalidatePriceCache()
        app.openDeepAnalysis({ kind = "recipe", recipe = multiRec }, { tab = "recipes" })
        drain()
        local stMulti = DA.GetState()
        local ahM
        for _, rr in ipairs(stMulti.gphRows or {}) do if rr.key == "ah" then ahM = rr end end
        check(stMulti.gphShown and ahM ~= nil
            and math.abs(ahM.qtyPerHr - (ahM.craftsPerHr * (multiRec.numMade or 1))) < 0.01,
            "16: Multi-yield recipe scales qtyPerHr by numMade")

        local perCraftModel = DA.BuildCraftSpeedModel({
            crec = multiRec,
            cr = { numMade = multiRec.numMade, craftCost = 1000, avgVendor = 3000, avgProfit = 2000 },
            vendorFloor = 1500,
            isBoP = true,
        })
        local perCraftVendor = perCraftModel and perCraftModel.rows and perCraftModel.rows[1]
        check(perCraftVendor ~= nil and perCraftVendor.key == "vendor"
            and perCraftVendor.profitPerCraft == (1500 * (multiRec.numMade or 1) - 1000),
            "16: Per-craft cr.craftCost is not double-multiplied by numMade")
    end

    -- Cooldown-capped recipe check (24h transmute or long CD)
    local cdRec
    for _, r in ipairs(ns.RECIPES or {}) do
        if (tonumber(r.cd) or 0) >= 3600 and r.outputItemID and not r.isEnchant then
            cdRec = r
            break
        end
    end
    if cdRec then
        db.ahPrices[econ][cdRec.outputItemID] = { price = 500000, qty = 5, at = nowTs - 60 }
        for _, rg in ipairs(cdRec.reagents or {}) do
            local rid = rg[1] or rg.itemID
            if rid then db.ahPrices[econ][rid] = db.ahPrices[econ][rid] or { price = 1000, qty = 20, at = nowTs - 60 } end
        end
        ns.InvalidatePriceCache()
        app.openDeepAnalysis({ kind = "recipe", recipe = cdRec }, { tab = "recipes" })
        drain()
        local stCd = DA.GetState()
        local ahCd = stCd.gphRows and stCd.gphRows[1]
        check(stCd.gphShown and ahCd ~= nil and ahCd.cdCapped == true and ahCd.craftsPerHr <= 1.01,
            "16: Cooldown recipe clamps craftsPerHr instead of assuming continuous spam")
    end

    -- Non-station continuous DE craft check (Gray Leather Boots 2315 has no SpellFocus station)
    local plainBootsRec
    for _, r in ipairs(ns.RECIPES or {}) do
        if r.outputItemID == 2315 and not r.spellFocusID then plainBootsRec = r; break end
    end
    if plainBootsRec then
        db.ahPrices[econ][2315] = { price = 1500, qty = 5, at = nowTs - 60 }
        ns.InvalidatePriceCache()
        app.openDeepAnalysis({ kind = "recipe", recipe = plainBootsRec }, { tab = "disenchant_crafter" })
        drain()
        local stPlain = DA.GetState()
        local pDe, pDeFg3
        for _, rr in ipairs(stPlain.gphRows or {}) do
            if rr.key == "de" then pDe = rr elseif rr.key == "de_fg3" then pDeFg3 = rr end
        end
        local expCraftSec = (ns.GetRecipeCastTimeMs(plainBootsRec.spellID, plainBootsRec) or 2000) / 1000
        check(stPlain.gphShown and pDe ~= nil and pDeFg3 == nil
            and math.abs(pDe.craftsPerHr - (3600 / (expCraftSec + 4.0))) < 0.01,
            "16: Non-station craftable item uses continuous 3600/(craft+DE) rate without Field Guide line")
    end

    -- Skirmisher's Mail Boots (252564, sf=2249) + Blacksmithing Anvil & Hammer Requirements in acqCard
    app.openDeepAnalysis({ kind = "recipe", recipe = skirmRec }, { tab = "disenchant_crafter" })
    drain()
    local skirmAcq = plain(DA.acqCard.bodyFs:GetText())
    check(skirmAcq:find("Requirements:", 1, true) ~= nil
        and skirmAcq:find("Leatherworking 200", 1, true) ~= nil
        and skirmAcq:find("Char Lv 20+", 1, true) ~= nil
        and skirmAcq:find("Station: Tanning Rack", 1, true) ~= nil
        and skirmAcq:find("Source:", 1, true) ~= nil,
        "16: Skirmisher's Mail Boots acqCard displays full Requirements (skill, level, Tanning Rack) + Source: " .. skirmAcq)

    local bsHammerRec
    for _, r in ipairs(ns.RECIPES or {}) do
        if r.spellFocusID == 1 and r.reqToolCats == 162 and not r.isEnchant then bsHammerRec = r; break end
    end
    check(bsHammerRec ~= nil, "16: Blacksmithing Anvil + Hammer recipe exists in catalog")
    app.openDeepAnalysis({ kind = "recipe", recipe = bsHammerRec }, { tab = "recipes" })
    drain()
    local bsAcq = plain(DA.acqCard.bodyFs:GetText())
    check(bsAcq:find("Requirements:", 1, true) ~= nil
        and bsAcq:find("Station: Anvil", 1, true) ~= nil
        and bsAcq:find("Tools: Blacksmith Hammer", 1, true) ~= nil,
        "16: Blacksmithing acqCard displays Station: Anvil and Tools: Blacksmith Hammer: " .. bsAcq)

    -- Pure raw item without craft recipe hides Craft Speed & Profit/hr card
    app.openDeepAnalysis({ kind = "item", itemID = 13468, name = "Black Lotus" }, { tab = "all_items" })
    drain()
    local stRaw = DA.GetState()
    check(stRaw.gphShown == false and not gph:IsShown(),
        "16: Non-craftable raw item hides Craft Speed & Profit/hr card")
end

-- 17. Cycle 1 regressions: fgRank==3 camp station, bestRow active-route gate, Professor_Engine NaN guard, QR cache/alpha/wheel/OnHide, acqCard height & compactDe chanceW
do
    local MP = ns.MP
    local nanVal = 0 / 0
    local infVal = math.huge
    local legNaN = MP.GetEffectiveLegacy({
        fieldGuideOverride = nanVal,
        barteringOverride = nanVal,
        masterChefOverride = infVal,
        perfBonusOverride = -infVal,
    })
    check(legNaN.fieldGuide == 0 and legNaN.campCdSec == 3600 and legNaN.campCdReductionPct == 0,
        "17: Professor_Engine GetEffectiveLegacy guards NaN/Inf fieldGuideOverride safely (got fg=" .. tostring(legNaN.fieldGuide) .. ")")
    check(legNaN.bartering == 0 and legNaN.masterChef == 0 and legNaN.perfBonus == 0,
        "17: Professor_Engine GetEffectiveLegacy guards NaN/Inf bartering/masterChef/perfBonus overrides")

    local skirmRec
    for _, r in ipairs(ns.RECIPES or {}) do
        if r.outputItemID == 252564 then skirmRec = r; break end
    end
    check(skirmRec ~= nil, "17: Skirmisher's Mail Boots recipe available for fgRank tests")

    -- fgRank == 3: primary row uses 45m cycle (96/hr) and NO duplicate *_fg3 perk row is emitted
    local mockDeBD = { outcomes = { { matID = 11177, chance = 1, avgQty = 1 } }, netCopper = 90000 }
    local fg3Model = DA.BuildCraftSpeedModel({
        crec = skirmRec,
        cr = { craftCost = 50000 },
        deBD = mockDeBD,
        deRow = { outputItemID = 252564, craftCost = 50000, ev = 90000, avgProfit = 40000 },
        vendorFloor = 4256,
        isBoP = true,
        fieldGuideRank = 3,
    })
    local hasDeMain, hasDeFg3, hasVendorFg3 = nil, false, false
    for _, rr in ipairs(fg3Model and fg3Model.rows or {}) do
        if rr.key == "de" then hasDeMain = rr
        elseif rr.key == "de_fg3" then hasDeFg3 = true
        elseif rr.key == "vendor_fg3" then hasVendorFg3 = true end
    end
    check(hasDeMain ~= nil and hasDeMain.label == "Disenchant (FG 3/3)" and hasDeMain.cycleText == "15m/45m"
        and math.abs(hasDeMain.craftsPerHr - 96) < 0.01 and hasDeMain.isPerkRow == false,
        "17: fieldGuideRank==3 applies FG_CD_SEC[3]=2700s ('15m/45m', 96/hr) on main route")
    check(not hasDeFg3 and not hasVendorFg3,
        "17: fieldGuideRank==3 skips redundant + Field Guide 3/3 perk rows")
    check(fg3Model.bestRow == hasDeMain and hasDeMain.isBest == true,
        "17: fieldGuideRank==3 highlights main active FG 3/3 route as bestRow")

    -- fgRank == 0, 1, 2: bestRow picks active route (not hypothetical + Field Guide 3/3 perk row); fgRank 1/2 cycle fits compact cycW
    local fg0Model = DA.BuildCraftSpeedModel({
        crec = skirmRec,
        cr = { craftCost = 50000 },
        deBD = mockDeBD,
        deRow = { outputItemID = 252564, craftCost = 50000, ev = 90000, avgProfit = 40000 },
        vendorFloor = 4256,
        isBoP = true,
        fieldGuideRank = 0,
    })
    check(fg0Model.bestRow ~= nil and fg0Model.bestRow.key == "de" and fg0Model.bestRow.isPerkRow == false,
        "17: fgRank==0 bestRow picks active 'de' route instead of hypothetical '+ Field Guide 3/3'")
    local fg1Model = DA.BuildCraftSpeedModel({
        crec = skirmRec, cr = { craftCost = 50000 }, vendorFloor = 60000, isBoP = true, fieldGuideRank = 1,
    })
    local fg2Model = DA.BuildCraftSpeedModel({
        crec = skirmRec, cr = { craftCost = 50000 }, vendorFloor = 60000, isBoP = true, fieldGuideRank = 2,
    })
    check(fg1Model.rows[1].cycleText == "15m/55.2m" and fg2Model.rows[1].cycleText == "15m/49.8m",
        "17: fgRank 1/2 cycle text formats compactly as 15m/55.2m and 15m/49.8m (got "
            .. tostring(fg1Model.rows[1].cycleText) .. ", " .. tostring(fg2Model.rows[1].cycleText) .. ")")
    check(fg1Model.bestRow == fg1Model.rows[1] and fg2Model.bestRow == fg2Model.rows[1],
        "17: fgRank 1/2 bestRow picks active route instead of perk row")

    -- Badge text never shows hypothetical "  + Field Guide 3/3"
    app.openDeepAnalysis({ kind = "recipe", recipe = skirmRec }, { tab = "disenchant_crafter" })
    drain()
    local badgeTxt = DA.gphCard and DA.gphCard.badgeFs and (DA.gphCard.badgeFs:GetText() or "") or ""
    check(badgeTxt:find("+ Field Guide 3/3", 1, true) == nil,
        "17: gphCard.badgeFs never displays hypothetical '+ Field Guide 3/3' (got: " .. badgeTxt .. ")")

    -- compactDe chanceW >= 96 and compactGph cycW >= 58 at side-by-side W=960
    DA.Layout(978, 720)
    local deRow1 = DA.deCard and DA.deCard:IsShown() and DA.deCard.GetWidth and DA.deCard:GetWidth() or 0
    check(deRow1 > 0, "17: deCard lays out cleanly at W=960")
    local origDeRow = DA.deOutcomeRows and DA.deOutcomeRows[1]
    if DA.layoutDeCard and origDeRow and origDeRow.chanceFs then
        DA.layoutDeCard(440)
        check((origDeRow.chanceFs:GetWidth() or 0) >= 96,
            "17: compactDe chanceW widened to >= 96px (got " .. tostring(origDeRow.chanceFs:GetWidth()) .. ")")
    end

    -- CollectQuickRefreshItems cache hit + hidden AH event skip + no 0.30 double alpha + wheel forwarding + OnHide tooltip cleanup
    local origDE = ns.GetItemDEBreakdown
    local deCalls = 0
    ns.GetItemDEBreakdown = function(...)
        deCalls = deCalls + 1
        return origDE and origDE(...) or nil
    end
    DA.Invalidate()
    local ids1 = DA.CollectQuickRefreshItems()
    local callsAfterFirst = deCalls
    local ids2 = DA.CollectQuickRefreshItems()
    check(ids1 == ids2 and deCalls == callsAfterFirst,
        "17: CollectQuickRefreshItems returns cached IDs without re-scanning DE/UsedIn")
    ns.GetItemDEBreakdown = origDE

    -- Hidden AUCTION_HOUSE_SHOW skips QR.syncBtn() work until OnShow
    local qrBtn = DA.header and DA.header.quickRefreshBtn
    if qrBtn and qrBtn._mmIcon then
        local origAH = _G.AuctionHouseFrame
        _G.AuctionHouseFrame = { IsShown = function() return false end }
        qrBtn:GetScript("OnEnter")(qrBtn)
        local iconAlpha = qrBtn._mmIcon._vcA or qrBtn._mmIcon._a or 1.0
        check((qrBtn:GetAlpha() or 1) < 0.8 and iconAlpha >= 0.99,
            "17: dimmed Quick Refresh icon keeps vertex alpha 1.0 (avoiding 0.30 double-alpha)")
        -- Root OnHide cleans up GameTooltip
        check(GameTooltip:IsShown(), "17: tooltip shown before root:Hide()")
        DA.frame:Hide()
        check(not GameTooltip:IsShown(), "17: root OnHide hides GameTooltip cleanly")
        local beforeState = qrBtn._qrState
        _G.AuctionHouseFrame = { IsShown = function() return true end }
        if DA.frame:GetScript("OnEvent") then
            DA.frame:GetScript("OnEvent")(DA.frame, "AUCTION_HOUSE_SHOW")
        end
        check(qrBtn._qrState == beforeState, "17: hidden AUCTION_HOUSE_SHOW skips QR.syncBtn until OnShow")
        DA.frame:Show()
        check(qrBtn._qrState == "ready", "17: OnShow flushes pending QR.syncBtn state cleanly")
        _G.AuctionHouseFrame = origAH
    end

    -- scrollBar and gph.rows forward OnMouseWheel to scrollOffset
    DA.Layout(978, 420)
    local sb = DA.scrollBar
    local gr1 = DA.gphCard and DA.gphCard.rows and DA.gphCard.rows[1]
    check(sb and sb:GetScript("OnMouseWheel") ~= nil, "17: DeepAnalysis.scrollBar has OnMouseWheel handler")
    check(gr1 and gr1:GetScript("OnMouseWheel") ~= nil, "17: gphCard.rows[1] has OnMouseWheel handler")
    if sb and sb:GetScript("OnMouseWheel") then
        local s0 = DA.GetState().scrollOffset or 0
        sb:GetScript("OnMouseWheel")(sb, -1)
        local s1 = DA.GetState().scrollOffset or 0
        check(s1 > s0, "17: scrollBar OnMouseWheel advances scrollOffset")
        if gr1 and gr1:GetScript("OnMouseWheel") then
            gr1:GetScript("OnMouseWheel")(gr1, -1)
            local s2 = DA.GetState().scrollOffset or 0
            check(s2 >= s1, "17: gph.rows OnMouseWheel forwards scroll delta cleanly")
        end
    end

    -- acqCard height respects GetStringHeight() fallback when rendered string taller than estimate
    if DA.acqCard and DA.acqCard.bodyFs then
        local origGSH = DA.acqCard.bodyFs.GetStringHeight
        DA.acqCard.bodyFs.GetStringHeight = function() return 240 end
        DA.Layout(1080, 720)
        check((DA.acqCard:GetHeight() or 0) >= 240,
            "17: acqCard height respects max(estimatedH, GetStringHeight()) without clipping bottom lines")
        DA.acqCard.bodyFs.GetStringHeight = origGSH
    end

    -- 17b. Cycle 2 regressions: DA.bindScrollWheel coverage, flushDirtyTheme QR sync gate, de.statRows tooltip + compact Best Exit, gphCard FG%1 _shortLabel
    app.openDeepAnalysis({ kind = "recipe", recipe = skirmRec }, { tab = "disenchant_crafter" })
    drain()
    DA.Layout(978, 420)
    check(DA.leftCard and DA.leftCard.win24Btn and DA.leftCard.win24Btn:GetScript("OnMouseWheel") ~= nil
        and DA.leftCard.win7dBtn and DA.leftCard.win7dBtn:GetScript("OnMouseWheel") ~= nil
        and DA.leftCard.usedInToggleBtn and DA.leftCard.usedInToggleBtn:GetScript("OnMouseWheel") ~= nil,
        "17b: DeepAnalysis leftCard buttons bind OnMouseWheel forwarding")
    check(DA.deCard and DA.deCard.statRows and DA.deCard.statRows[1]
        and DA.deCard.statRows[1]:GetScript("OnMouseWheel") ~= nil
        and DA.deCard.statRows[1]:GetScript("OnEnter") ~= nil,
        "17b: deCard statRows bind OnMouseWheel forwarding and hover tooltip")
    check(DA.allAhCard and DA.allAhCard.filterBtns and DA.allAhCard.filterBtns.all
        and DA.allAhCard.filterBtns.all:GetScript("OnMouseWheel") ~= nil
        and DA.allAhCard.colBtns and DA.allAhCard.colBtns[1]
        and DA.allAhCard.colBtns[1]:GetScript("OnMouseWheel") ~= nil,
        "17b: allAhCard filterBtns and colBtns bind OnMouseWheel forwarding")

    -- deCard compact lblW == 124 and hover tooltip exposes full Best Exit text
    if DA.layoutDeCard and DA.deCard and DA.deCard.statRows and DA.deCard.statRows[1] then
        DA.layoutDeCard(440)
        check((DA.deCard.statRows[1].lblFs:GetWidth() or 0) == 124,
            "17b: compact layoutDeCard sets statRow lblW == 124 (got " .. tostring(DA.deCard.statRows[1].lblFs:GetWidth()) .. ")")
        GameTooltip:Hide()
        DA.deCard.statRows[1]:GetScript("OnEnter")(DA.deCard.statRows[1])
        check(GameTooltip:IsShown(), "17b: hovering deCard statRow shows GameTooltip")
        if DA.deCard.statRows[1]:GetScript("OnLeave") then DA.deCard.statRows[1]:GetScript("OnLeave")(DA.deCard.statRows[1]) end
    end

    -- gphCard _shortLabel substitutes (FG N/3) -> FGN
    local fg2ShortModel = DA.BuildCraftSpeedModel({
        crec = skirmRec, cr = { craftCost = 50000 }, deBD = mockDeBD,
        deRow = { outputItemID = 252564, craftCost = 50000, ev = 90000, avgProfit = 40000 },
        asActive = true, isBoP = true, fieldGuideRank = 2,
    })
    check(fg2ShortModel and fg2ShortModel.rows[1] and fg2ShortModel.rows[1].label == "Disenchant (AS +20%) (FG 2/3)",
        "17b: fgRank=2 AS+20% route full label matches expected format")
    local origCollect = DA.CollectQuickRefreshItems
    local qrBtn2 = DA.header and DA.header.quickRefreshBtn
    if qrBtn2 and qrBtn2._qrState then
        local syncCalls = 0
        DA.CollectQuickRefreshItems = function(...)
            syncCalls = syncCalls + 1
            return origCollect(...)
        end
        DA.frame:Hide()
        DA.frame:Show() -- not dirty and _qrState initialized -> must skip redundant QR.syncBtn()
        DA.CollectQuickRefreshItems = origCollect
        check(syncCalls == 0, "17b: flushDirtyTheme skips redundant QR.syncBtn() on clean OnShow (got calls=" .. tostring(syncCalls) .. ")")
    end
end

-- 18. Cycle 3 regression: attachModalEscape combat-lockdown keyboard capture & deferred PLAYER_REGEN_ENABLED flush
do
    local detailBox = ns.Analytics and ns.Analytics.UI and ns.Analytics.UI.views
        and ns.Analytics.UI.views.an_items and ns.Analytics.UI.views.an_items.detail
    check(detailBox ~= nil and detailBox:GetScript("OnShow") ~= nil and detailBox:GetScript("OnEvent") ~= nil,
        "18: Accounting detail modal attaches OnShow/OnEvent combat-safe escape handlers")
    if detailBox then
        local origCombat = _G.InCombatLockdown
        local inCombatNow = false
        _G.InCombatLockdown = function() return inCombatNow end

        local origEK = detailBox.EnableKeyboard
        local origSP = detailBox.SetPropagateKeyboardInput
        local keyCalls, propState, keyState = {}, nil, false
        detailBox.SetPropagateKeyboardInput = function(self, v)
            propState = v
            keyCalls[#keyCalls + 1] = { fn = "prop", v = v, combat = inCombatNow }
            if origSP then return origSP(self, v) end
        end
        detailBox.EnableKeyboard = function(self, v)
            keyState = v
            keyCalls[#keyCalls + 1] = { fn = "key", v = v, combat = inCombatNow }
            if origEK then return origEK(self, v) end
        end

        -- Open out of combat: SetPropagateKeyboardInput(true) called BEFORE EnableKeyboard(true)
        detailBox:Hide()
        keyCalls = {}
        detailBox:Show()
        check(#keyCalls >= 2 and keyCalls[1].fn == "prop" and keyCalls[1].v == true
            and keyCalls[2].fn == "key" and keyCalls[2].v == true and keyState == true,
            "18: attachModalEscape sets SetPropagateKeyboardInput(true) before EnableKeyboard(true) on Show")

        -- Entering combat (PLAYER_REGEN_DISABLED before lockdown) disables keyboard capture immediately
        detailBox:GetScript("OnEvent")(detailBox, "PLAYER_REGEN_DISABLED")
        check(keyState == false and propState == true,
            "18: PLAYER_REGEN_DISABLED immediately disables keyboard capture and restores propagation")

        -- Re-arm out of combat, then enter combat lockdown and hide modal -> 0 combat calls, deferred flush on PLAYER_REGEN_ENABLED
        detailBox:GetScript("OnEvent")(detailBox, "PLAYER_REGEN_ENABLED")
        check(keyState == true, "18: PLAYER_REGEN_ENABLED re-arms keyboard capture if modal still shown")
        inCombatNow = true
        local callsBeforeHide = #keyCalls
        detailBox:Hide()
        check(#keyCalls == callsBeforeHide and detailBox._pendingKeyDisable == true,
            "18: hiding modal in combat makes 0 keyboard calls and arms _pendingKeyDisable")
        inCombatNow = false
        detailBox:GetScript("OnEvent")(detailBox, "PLAYER_REGEN_ENABLED")
        check(keyState == false and detailBox._pendingKeyDisable == false,
            "18: PLAYER_REGEN_ENABLED flushes deferred EnableKeyboard(false) after combat")

        -- Secret InCombatLockdown return is treated defensively as combat (0 keyboard calls)
        local origIsSec = _G.issecretvalue
        local secVal = {}
        _G.issecretvalue = function(v) return v == secVal end
        _G.InCombatLockdown = function() return secVal end
        local beforeSec = #keyCalls
        detailBox:Show()
        check(#keyCalls == beforeSec, "18: secret InCombatLockdown return treated as combat (0 keyboard calls)")
        _G.issecretvalue = origIsSec
        _G.InCombatLockdown = function() return false end
        detailBox:Hide()

        detailBox.EnableKeyboard = origEK
        detailBox.SetPropagateKeyboardInput = origSP
        _G.InCombatLockdown = origCombat
    end
end

-- 19. Track 2 Regressions: Direct Deep Analysis Nav, Header Search/Switcher, /mm deep, Placeholder Name Refresh & Popovers
do
    -- 19a. Direct Deep Analysis nav entry: empty quick-pick prompt when no item viewed yet, then restores last viewed item
    app._deepAnalysisTarget = nil
    app._deepAnalysisLastTarget = nil
    app._deepAnalysisStack = nil
    app._deepAnalysisReturn = nil
    db.deepAnalysisLastItemID = nil
    DA.ShowEmptyPicker()
    app.panel:Show()
    app.setTab("recipes")
    local daNavBtn = app.ui and app.ui.navBtns and app.ui.navBtns.deep_analysis
    check(daNavBtn ~= nil and daNavBtn.targetTab == "deep_analysis" and daNavBtn.labelFs:GetText() == "Deep Analysis",
        "19a: Sidebar exposes direct 'Deep Analysis' nav button")
    daNavBtn:Click("LeftButton")
    check(app.activeTab == "deep_analysis" and db.activeTab ~= "deep_analysis",
        "19a: Clicking Deep Analysis nav enters deep_analysis without persisting db.activeTab")
    local st = DA.GetState()
    check(st.emptyPickerShown == true and DA.emptyCard ~= nil and DA.emptyCard:IsShown(),
        "19a: Direct Deep Analysis entry shows empty quick-pick prompt when no item was viewed yet")

    -- 19b. Sticky-header Item Search / Switcher dropdown (Teebu 1728)
    local hdr = DA.header
    check(hdr ~= nil and hdr.itemSearchBox ~= nil and hdr.itemSearchDrop ~= nil,
        "19b: Deep Analysis sticky header exposes itemSearchBox and itemSearchDrop")
    local teebuMatches = DA.SearchItems("Teebu", 10)
    local foundTeebu = false
    for _, m in ipairs(teebuMatches or {}) do
        if m.itemID == 1728 then foundTeebu = true; break end
    end
    check(foundTeebu, "19b: DeepAnalysis.SearchItems('Teebu') finds Teebu's Blazing Longsword (1728)")

    hdr.itemSearchBox:SetText("Teebu")
    local onTxt = hdr.itemSearchBox:GetScript("OnTextChanged")
    if onTxt then onTxt(hdr.itemSearchBox, true) end
    check(hdr.itemSearchDrop:IsShown() and hdr.itemSearchDrop.rows and hdr.itemSearchDrop.rows[1]:IsShown(),
        "19b: Typing 'Teebu' in header itemSearchBox opens autocomplete dropdown")
    local picked = false
    for _, rr in ipairs(hdr.itemSearchDrop.rows or {}) do
        if rr:IsShown() and rr._cand and rr._cand.itemID == 1728 then
            rr:Click("LeftButton")
            picked = true
            break
        end
    end
    check(picked and app._deepAnalysisTarget and app._deepAnalysisTarget.itemID == 1728
        and hdr.titleFs:GetText() == "Teebu's Blazing Longsword",
        "19b: Clicking dropdown candidate switches Deep Analysis directly to Teebu's Blazing Longsword (1728)")

    -- 19c. Global sidebar Search box routing when activeTab == "deep_analysis"
    local sb = app.ui and app.ui.searchBox
    if sb and sb:GetScript("OnTextChanged") then
        sb:SetText("13512")
        sb:GetScript("OnTextChanged")(sb, true)
        local sbEnter = sb:GetScript("OnEnterPressed")
        if sbEnter then sbEnter(sb) end
        check(app._deepAnalysisTarget and app._deepAnalysisTarget.itemID == 13512,
            "19c: Global sidebar searchBox routes Enter to jump Deep Analysis item when activeTab == 'deep_analysis'")
    end

    -- 19d. Nav restores last viewed item (13512) after leaving and returning via sidebar nav
    app.setTab("recipes")
    daNavBtn:Click("LeftButton")
    check(app.activeTab == "deep_analysis" and app._deepAnalysisTarget and app._deepAnalysisTarget.itemID == 13512,
        "19d: Re-entering Deep Analysis via sidebar nav restores last viewed item (13512)")

    -- 19e. Slash commands /mm deep, /mm deep 1728, /mm item 13512
    local mmSlash = SlashCmdList and SlashCmdList.MERCHANTMASTER
    check(type(mmSlash) == "function", "19e: SlashCmdList.MERCHANTMASTER exists")
    if mmSlash then
        app.setTab("recipes")
        mmSlash("deep")
        check(app.activeTab == "deep_analysis", "19e: '/mm deep' opens Deep Analysis tab")
        mmSlash("deep 1728")
        check(app.activeTab == "deep_analysis" and app._deepAnalysisTarget and app._deepAnalysisTarget.itemID == 1728,
            "19e: '/mm deep 1728' jumps directly to Teebu (1728)")
        mmSlash("item 13512")
        check(app.activeTab == "deep_analysis" and app._deepAnalysisTarget and app._deepAnalysisTarget.itemID == 13512,
            "19e: '/mm item 13512' jumps directly to Flask of Supreme Power (13512)")
    end

    -- 19f. Placeholder 'Item #' name update via GET_ITEM_INFO_RECEIVED
    local phID = 990002
    local origPhName = ns.ITEM_NAMES_BY_ID and ns.ITEM_NAMES_BY_ID[phID]
    if ns.ITEM_NAMES_BY_ID then ns.ITEM_NAMES_BY_ID[phID] = nil end
    app.openDeepAnalysis({ kind = "item", itemID = phID, name = "Item #990002" }, { tab = "recipes" })
    check(hdr.titleFs:GetText() == "Item #990002",
        "19f: Unresolved item initially displays placeholder 'Item #990002', got " .. tostring(hdr.titleFs:GetText()))
    if ns.ITEM_NAMES_BY_ID then ns.ITEM_NAMES_BY_ID[phID] = "Resolved Arcane Blade" end
    local onEv = DA.frame and DA.frame:GetScript("OnEvent")
    check(type(onEv) == "function", "19f: DeepAnalysis.frame attaches OnEvent for GET_ITEM_INFO_RECEIVED")
    if onEv then
        onEv(DA.frame, "GET_ITEM_INFO_RECEIVED", phID, true)
    end
    check(hdr.titleFs:GetText() == "Resolved Arcane Blade" and DA.GetState().target.name == "Resolved Arcane Blade",
        "19f: GET_ITEM_INFO_RECEIVED updates placeholder 'Item #990002' to 'Resolved Arcane Blade', got "
            .. tostring(hdr.titleFs:GetText()))
    if ns.ITEM_NAMES_BY_ID then ns.ITEM_NAMES_BY_ID[phID] = origPhName end
    if app.returnFromDeepAnalysis then app.returnFromDeepAnalysis() end

    -- 19g. All Items & Watchlist heatmap popovers (580x360, Deep Analysis > button, >=346px & <=360px)
    if ns.AllItems and app.ui.allItemsView then
        app.setTab("all_items")
        drain()
        local aiTbl = app.ui.allItemsTable
        local aiFrame
        for _, rf in ipairs((aiTbl and aiTbl.scrollBox and aiTbl.scrollBox._frames) or {}) do
            if rf:IsShown() and rf.data and (rf.data.itemID == 13512 or rf.data.outputItemID == 13512) then
                aiFrame = rf
                break
            end
        end
        if not aiFrame and aiTbl and aiTbl.scrollBox and aiTbl.scrollBox._frames and aiTbl.scrollBox._frames[1] then
            aiFrame = aiTbl.scrollBox._frames[1]
            if aiFrame.data then aiFrame.data.itemID = 13512; aiFrame.data.outputItemID = 13512 end
        end
        if aiFrame then
            local dc = aiFrame.cellGroup and aiFrame.cellGroup.cellsByKey and aiFrame.cellGroup.cellsByKey.demandSort
            if dc and dc:GetScript("OnClick") then
                dc:Click("LeftButton")
                local pop = ns.AllItems.GetHeatPopover and ns.AllItems.GetHeatPopover()
                check(pop ~= nil and pop:IsShown() and pop:GetHeight() == 360 and pop.drawer and pop.drawer.deepAnalysisBtn
                    and pop.drawer.deepAnalysisBtn:IsShown(),
                    "19g: All Items heatmap popover opens at 360px height with 'Deep Analysis >' button")
                local cf = pop and pop.drawer and pop.drawer.curveFrame
                local cfTop = cf and cf._points and cf._points[1] and -(cf._points[1][5] or 0) or 0
                local cfBot = cfTop + (cf and cf:GetHeight() or 0)
                check(cfBot >= 346 and cfBot <= 360,
                    "19g: All Items popover curveBottom stays in [346, 360], got " .. tostring(cfBot))
                pop.drawer.deepAnalysisBtn:Click("LeftButton")
                check(app.activeTab == "deep_analysis" and app._deepAnalysisTarget and app._deepAnalysisTarget.itemID == 13512,
                    "19g: Clicking 'Deep Analysis >' inside All Items popover opens Deep Analysis for 13512")
                if app.returnFromDeepAnalysis then app.returnFromDeepAnalysis() end
            end
        end
    end

    if ns.Watchlist and ns.Watchlist.AddFavorite then
        ns.Watchlist.AddFavorite("item", 13512)
        app.setTab("watchlist")
        drain()
        local wlTbl = app.ui.watchlistTable
        local wlFrame = wlTbl and wlTbl.scrollBox and wlTbl.scrollBox._frames and wlTbl.scrollBox._frames[1]
        if wlFrame then
            local dc = wlFrame.cellGroup and wlFrame.cellGroup.cellsByKey and wlFrame.cellGroup.cellsByKey.demandSort
            if dc and dc:GetScript("OnClick") then
                dc:Click("LeftButton")
                local pop = ns.Watchlist.GetHeatPopover and ns.Watchlist.GetHeatPopover()
                check(pop ~= nil and pop:IsShown() and pop:GetHeight() == 360 and pop.drawer and pop.drawer.deepAnalysisBtn
                    and pop.drawer.deepAnalysisBtn:IsShown(),
                    "19g: Watchlist heatmap popover opens at 360px height with 'Deep Analysis >' button")
                local cf = pop and pop.drawer and pop.drawer.curveFrame
                local cfTop = cf and cf._points and cf._points[1] and -(cf._points[1][5] or 0) or 0
                local cfBot = cfTop + (cf and cf:GetHeight() or 0)
                check(cfBot >= 346 and cfBot <= 360,
                    "19g: Watchlist popover curveBottom stays in [346, 360], got " .. tostring(cfBot))
                pop.drawer.deepAnalysisBtn:Click("LeftButton")
                check(app.activeTab == "deep_analysis" and app._deepAnalysisTarget and app._deepAnalysisTarget.itemID == 13512,
                    "19g: Clicking 'Deep Analysis >' inside Watchlist popover opens Deep Analysis for 13512")
                if app.returnFromDeepAnalysis then app.returnFromDeepAnalysis() end
            end
        end
        ns.Watchlist.Clear()
    end

    app.setTab("recipes")
    app.panel:Hide()
end

-- 20. Wave 1 RecipeStats regressions: ah.absent in itemSpan, ResolveRecipeReagents in BuildQuickLook, patchRowMeta _searchBlob invalidation
do
    local econ = "Normal-Horde"
    local origAhPrices = MerchantMasterDB.ahPrices
    local origLiveReag = MerchantMasterDB.liveRecipeReagents
    local origResolve = ns.ResolveRecipeReagents

    -- 20a. itemSpan checks ah.absent before reading residual ah.price
    local absentOutID = 98761
    MerchantMasterDB.ahPrices = MerchantMasterDB.ahPrices or {}
    MerchantMasterDB.ahPrices[econ] = MerchantMasterDB.ahPrices[econ] or {}
    MerchantMasterDB.ahPrices[econ][absentOutID] = {
        price = 77777,
        qty = 9,
        at = nowTs - 10,
        absent = true,
        itemWide = true,
    }
    local absentRecipe = {
        name = "Absent Output Test",
        prof = "alchemy",
        spellID = 987610,
        outputItemID = absentOutID,
        numMade = 1,
        reagents = { { 13468, 1 } },
    }
    local qlAbsent = ns.RecipeStats.BuildQuickLook({ recipe = absentRecipe, outputItemID = absentOutID, name = absentRecipe.name }, { economy = econ, window = "7d", now = nowTs }, nowTs)
    check(qlAbsent ~= nil and qlAbsent.scan ~= nil and qlAbsent.scan.price == nil and qlAbsent.scan.qty == 0
        and qlAbsent.output and qlAbsent.output.values[7] == nil,
        "20a: itemSpan ignores residual ah.price when ah.absent == true (got scan.price=" .. tostring(qlAbsent and qlAbsent.scan and qlAbsent.scan.price) .. ")")

    -- 20b. BuildQuickLook uses ns.ResolveRecipeReagents(recipe) when available
    local resolvedCalled = false
    ns.ResolveRecipeReagents = function(rec)
        if rec and rec.spellID == 987611 then
            resolvedCalled = true
            return { { 13468, 2 } }
        end
        return origResolve and origResolve(rec) or (rec and rec.reagents) or {}
    end
    local dynRecipe = {
        name = "Dynamic Reagents Recipe",
        prof = "alchemy",
        spellID = 987611,
        outputItemID = 13512,
        numMade = 1,
        reagents = {},
    }
    local qlDyn = ns.RecipeStats.BuildQuickLook({ recipe = dynRecipe, outputItemID = 13512, name = dynRecipe.name }, { economy = econ, window = "7d", now = nowTs }, nowTs)
    check(resolvedCalled == true and qlDyn ~= nil and type(qlDyn.movers) == "table" and #qlDyn.movers == 1
        and qlDyn.movers[1].itemID == 13468 and qlDyn.movers[1].qty == 2,
        "20b: BuildQuickLook resolves reagents via ns.ResolveRecipeReagents(recipe) when available")

    -- 20c. patchRowMeta invalidates row._searchBlob when metadata fields change, preserves when unchanged
    local metaRecipe = {
        name = "Meta Patch Recipe",
        prof = "alchemy",
        spellID = 987612,
        outputItemID = 13512,
        source = "vendor",
        acqType = "vendor_ah",
        reagents = { { 13468, 1 } },
    }
    local fakeAbility = { known = false, ableToCraft = false, howCategory = "vendor", howDetail = "Sold by Vendor A" }
    local origEvalAbility = ns.EvaluateRecipeCraftAbility
    ns.EvaluateRecipeCraftAbility = function() return fakeAbility end
    local patchRow = {
        recipe = metaRecipe,
        name = "Meta Patch Recipe",
        sourceBucket = "vendor",
        sourceLabel = "Vendor",
        craftAbility = fakeAbility,
        _searchBlob = "cached blob",
        _searchBlobName = "Meta Patch Recipe",
        _vcSearchBlob = "cached vc blob",
        _vcSearchBlobName = "Meta Patch Recipe",
        _dcSearchBlob = "cached dc blob",
        _dcSearchBlobName = "Meta Patch Recipe",
        _metaVer = 1,
    }
    ns.RecipeStats.PatchMeta({ patchRow }, { profMap = {}, repState = {}, ownedCounts = {}, now = nowTs })
    check(patchRow._searchBlob == "cached blob"
        and patchRow._vcSearchBlob == "cached vc blob"
        and patchRow._dcSearchBlob == "cached dc blob"
        and patchRow._metaVer == 1,
        "20c: patchRowMeta preserves _searchBlob, _vcSearchBlob, _dcSearchBlob and _metaVer when metadata unchanged")
    fakeAbility = { known = false, ableToCraft = false, howCategory = "ah", howDetail = "Buy on Auction House" }
    ns.RecipeStats.PatchMeta({ patchRow }, { profMap = {}, repState = {}, ownedCounts = {}, now = nowTs })
    check(patchRow.sourceLabel == "AH"
        and patchRow._searchBlob == nil and patchRow._searchBlobName == nil
        and patchRow._vcSearchBlob == nil and patchRow._vcSearchBlobName == nil
        and patchRow._dcSearchBlob == nil and patchRow._dcSearchBlobName == nil
        and patchRow._metaVer == 2,
        "20c: patchRowMeta invalidates _searchBlob, _vcSearchBlob & _dcSearchBlob and bumps _metaVer when metadata changes")

    -- 20d. patchRowMeta invalidates _vcSearchBlob & _dcSearchBlob even when _searchBlob is nil
    local vcOnlyRow = {
        recipe = metaRecipe,
        name = "Meta Patch Recipe",
        sourceBucket = "vendor",
        sourceLabel = "AH",
        craftAbility = fakeAbility,
        _searchBlob = nil,
        _vcSearchBlob = "vc blob only",
        _vcSearchBlobName = "Meta Patch Recipe",
        _dcSearchBlob = "dc blob only",
        _dcSearchBlobName = "Meta Patch Recipe",
    }
    fakeAbility = { known = false, ableToCraft = false, howCategory = "vendor", howDetail = "Sold by Vendor B" }
    ns.RecipeStats.PatchMeta({ vcOnlyRow }, { profMap = {}, repState = {}, ownedCounts = {}, now = nowTs })
    check(vcOnlyRow._vcSearchBlob == nil and vcOnlyRow._vcSearchBlobName == nil
        and vcOnlyRow._dcSearchBlob == nil and vcOnlyRow._dcSearchBlobName == nil
        and vcOnlyRow._metaVer == 1,
        "20d: patchRowMeta invalidates _vcSearchBlob & _dcSearchBlob even when _searchBlob is nil")

    -- 20e. RecipeStats.Get reuses craftAbility.wowheadURL without redundant GetRecipeWowheadURL call
    local origWowheadFn = ns.GetRecipeWowheadURL
    local wowheadCalls = 0
    ns.GetRecipeWowheadURL = function(r)
        wowheadCalls = wowheadCalls + 1
        return origWowheadFn(r)
    end
    ns.EvaluateRecipeCraftAbility = origEvalAbility
    ns.RecipeStats.Invalidate("all")
    local whRow = ns.RecipeStats.Get(metaRecipe, { economy = econ, profMap = {}, repState = {}, ownedCounts = {}, now = nowTs })
    ns.GetRecipeWowheadURL = origWowheadFn
    check(whRow ~= nil and type(whRow.wowheadURL) == "string" and whRow.wowheadURL == whRow.craftAbility.wowheadURL and wowheadCalls == 1,
        "20e: RecipeStats.Get reuses craftAbility.wowheadURL (expected 1 GetRecipeWowheadURL call, got " .. tostring(wowheadCalls) .. ")")

    ns.EvaluateRecipeCraftAbility = origEvalAbility
    ns.ResolveRecipeReagents = origResolve
    MerchantMasterDB.ahPrices = origAhPrices
    MerchantMasterDB.liveRecipeReagents = origLiveReag
end

-- 21. Phase-1 P0 regressions (LIST-011, LIST-015a, LIST-015b)
do
    -- LIST-011(b): BoP item opened as kind=="item" (via ITEM_BOP) never shows "Best Exit: AH"
    local bopId = 252533
    local prevBopFlag = ns.ITEM_BOP and ns.ITEM_BOP[bopId]
    local prevDePrices = db.ahPrices[econ][11177]
    local prevBopAh = db.ahPrices[econ][bopId]
    if ns.ITEM_BOP then ns.ITEM_BOP[bopId] = true end
    db.ahPrices[econ][11177] = { price = 15000, qty = 10, at = nowTs - 60 }
    db.ahPrices[econ][bopId] = { price = 9999999, qty = 1, at = nowTs - 60 }
    ns.InvalidatePriceCache()
    app.openDeepAnalysis({ kind = "item", itemID = bopId }, { tab = "all_items" })
    drain()
    local exitTxt = ""
    for si = 1, 8 do
        local sr = DA.deCard and DA.deCard.statRows and DA.deCard.statRows[si]
        if sr and sr:IsShown() and sr._label == "Best Exit" then
            exitTxt = plain(sr._fullVal or sr.valFs:GetText() or "")
            break
        end
    end
    check(exitTxt:find("AH (", 1, true) == nil and exitTxt:find("BoP", 1, true) ~= nil,
        "LIST-011: BoP item opened as kind=='item' never displays 'Best Exit: AH' (got: " .. exitTxt .. ")")
    if ns.ITEM_BOP then ns.ITEM_BOP[bopId] = prevBopFlag end
    db.ahPrices[econ][11177] = prevDePrices
    db.ahPrices[econ][bopId] = prevBopAh

    -- LIST-011(a): deCard re-evaluates when disenchantCrafterArcaneSalvager toggles instead of freezing on stale target.row
    local shoesRec
    for _, rec in ipairs(ns.RECIPES or {}) do
        if rec.outputItemID == 252533 then shoesRec = rec; break end
    end
    if shoesRec and ns.DisenchantCrafterModel and ns.DisenchantCrafterModel.EvaluateRecipe then
        db.ahPrices[econ][11177] = { price = 85000, qty = 20, at = nowTs - 60 }
        db.ahPrices[econ][11138] = { price = 45000, qty = 20, at = nowTs - 60 }
        db.ahPrices[econ][4234] = { price = 1500, qty = 80, at = nowTs - 60 }
        local prevAS = db.disenchantCrafterArcaneSalvager
        db.disenchantCrafterArcaneSalvager = false
        ns.InvalidatePriceCache()
        local initialDeRow = ns.DisenchantCrafterModel.EvaluateRecipe(shoesRec, {
            economy = econ, applyAHCut = true, arcaneSalvager = false, subCraftMode = "buy",
        }, nil, {})
        if initialDeRow then
            local origDeEval = ns.DisenchantCrafterModel.EvaluateRecipe
            local deEvalCalls = 0
            ns.DisenchantCrafterModel.EvaluateRecipe = function(...)
                deEvalCalls = deEvalCalls + 1
                return origDeEval(...)
            end
            app.openDeepAnalysis({ kind = "recipe", recipe = shoesRec, row = initialDeRow }, { tab = "disenchant_crafter" })
            drain()
            check(deEvalCalls == 0, "LIST-011: First render reuses matching initial deRow without re-evaluating")
            DA.Refresh()
            drain()
            check(deEvalCalls == 0, "LIST-011: Refresh with unchanged priceVer/settings reuses stamped deRow")
            db.disenchantCrafterArcaneSalvager = true
            DA.Refresh()
            drain()
            ns.DisenchantCrafterModel.EvaluateRecipe = origDeEval
            check(deEvalCalls == 1,
                "LIST-011: Toggling disenchantCrafterArcaneSalvager re-evaluates deRow instead of freezing on stale target.row (calls=" .. tostring(deEvalCalls) .. ")")
        end
        db.disenchantCrafterArcaneSalvager = prevAS
    end

    -- LIST-015(a): CloseItemSearchDrop increments _searchSeq so pending debounce timer cannot reopen closed dropdown
    DA.ShowEmptyPicker()
    drain()
    local sb = DA.header and DA.header.itemSearchBox
    if sb then
        local seqBefore = sb._searchSeq or 0
        DA.CloseItemSearchDrop()
        check((sb._searchSeq or 0) == seqBefore + 1,
            "LIST-015: CloseItemSearchDrop increments itemSearchBox._searchSeq to cancel stale debounce timer")
    end

    -- LIST-015(b): getDisenchantPerItemSec safely handles secret spell info table without error (tested via BuildCraftSpeedModel)
    local origCSpell = _G.C_Spell
    local origIsSecretTbl = _G.issecrettable
    local fakeSecretInfo = { castTime = 1500 }
    _G.issecrettable = function(v) return v == fakeSecretInfo end
    _G.C_Spell = { GetSpellInfo = function() return fakeSecretInfo end }
    local okSec, speedMod = pcall(DA.BuildCraftSpeedModel, {
        crec = shoesRec,
        cr = { craftCost = 50000 },
        deBD = { netCopper = 70000, outcomes = { { matID = 11177 } } },
        isBoP = true,
    })
    _G.C_Spell = origCSpell
    _G.issecrettable = origIsSecretTbl
    check(okSec and type(speedMod) == "table" and speedMod.dePerItemSec == 4.0,
        "LIST-015: getDisenchantPerItemSec safely falls back to 4.0s when C_Spell.GetSpellInfo returns a secret table (got "
            .. tostring(okSec and speedMod and speedMod.dePerItemSec or speedMod) .. ")")
end

-- 22. Phase-2 P1 Performance regressions (LIST-021: BeginEval/EndEval, deBD/UsedIn caching, timingDrawer deferThemeRedraw, capped/paged usedInRows)
do
    -- 22a. DeepAnalysis.Render wraps execution in balanced BeginEval/EndEval (including UI price bank + error cleanup)
    local origBeginEval, origEndEval = ns.BeginEval, ns.EndEval
    local evalDepth, beginCalls, endCalls, sawBank = 0, 0, 0, false
    local uiBank = app.getUIPriceBank and app.getUIPriceBank() or nil
    ns.BeginEval = function(bank)
        beginCalls = beginCalls + 1
        evalDepth = evalDepth + 1
        if uiBank ~= nil and bank == uiBank then sawBank = true end
        return origBeginEval and origBeginEval(bank) or bank
    end
    ns.EndEval = function()
        endCalls = endCalls + 1
        evalDepth = evalDepth - 1
        return origEndEval and origEndEval()
    end

    app.panel:Show()
    app.openDeepAnalysis({ kind = "recipe", itemID = 13512, name = "Flask of Supreme Power" }, { tab = "recipes" })
    drain()
    check(beginCalls >= 1 and beginCalls == endCalls and evalDepth == 0 and (uiBank == nil or sawBank),
        string.format("LIST-021a: DeepAnalysis.Render uses balanced BeginEval/EndEval with UI price bank (begin=%d end=%d depth=%d sawBank=%s)",
            beginCalls, endCalls, evalDepth, tostring(sawBank)))

    -- Error cleanup inside DeepAnalysis.Render must still call EndEval
    local origRenderAllAh = DA.renderAllAhCard
    local origGetDe = ns.GetItemDEBreakdown
    local bBeforeErr, eBeforeErr = beginCalls, endCalls
    ns.GetItemDEBreakdown = function() error("injected_render_boom") end
    local okBoom = pcall(DA.Render, { kind = "item", itemID = 13512, name = "Flask of Supreme Power" }, true)
    ns.GetItemDEBreakdown = origGetDe
    check(okBoom == false and (beginCalls - bBeforeErr) >= 1 and (beginCalls - bBeforeErr) == (endCalls - eBeforeErr) and evalDepth == 0,
        string.format("LIST-021a: DeepAnalysis.Render calls EndEval cleanly even on thrown error (dBegin=%d dEnd=%d depth=%d)",
            beginCalls - bBeforeErr, endCalls - eBeforeErr, evalDepth))

    -- 22b. collectQuickPickItems (ShowEmptyPicker) wraps pricing lookups in balanced BeginEval/EndEval
    local bBeforePick, eBeforePick = beginCalls, endCalls
    sawBank = false
    DA.ShowEmptyPicker()
    drain()
    check((beginCalls - bBeforePick) >= 1 and (beginCalls - bBeforePick) == (endCalls - eBeforePick) and evalDepth == 0
        and (uiBank == nil or sawBank),
        string.format("LIST-021b: ShowEmptyPicker / collectQuickPickItems wraps pricing pass in balanced BeginEval/EndEval (dBegin=%d dEnd=%d depth=%d)",
            beginCalls - bBeforePick, endCalls - eBeforePick, evalDepth))

    ns.BeginEval, ns.EndEval = origBeginEval, origEndEval

    -- 22c. Render caches deBD + negative check so syncQuickRefreshBtn / CollectQuickRefreshItems makes 0 redundant GetItemDEBreakdown calls
    local deCalls = 0
    ns.GetItemDEBreakdown = function(...)
        deCalls = deCalls + 1
        return origGetDe and origGetDe(...) or nil
    end
    -- Non-disenchantable item (Flask 13512): Render checks once, syncQuickRefreshBtn + follow-up CollectQuickRefreshItems(true) make 0 extra calls
    deCalls = 0
    app.openDeepAnalysis({ kind = "item", itemID = 13512, name = "Flask of Supreme Power" }, { tab = "recipes" })
    drain()
    local deAfterRenderNonDe = deCalls
    DA.CollectQuickRefreshItems(true)
    check(deAfterRenderNonDe == 1 and deCalls == 1,
        string.format("LIST-021c: Non-disenchantable Render + CollectQuickRefreshItems(true) calls GetItemDEBreakdown once total (render=%d total=%d)",
            deAfterRenderNonDe, deCalls))

    -- Disenchantable gear (Mender's Leather Shoes 252533): Render caches deBD outcomes, CollectQuickRefreshItems(true) makes 0 extra calls
    -- Note: With LIST-060, craftable kind='item' also runs DisenchantCrafterModel.EvaluateRecipe (render<=2), and CollectQuickRefreshItems adds 0 extra calls.
    deCalls = 0
    app.openDeepAnalysis({ kind = "item", itemID = 252533, name = "Mender's Leather Shoes" }, { tab = "all_items" })
    drain()
    local deAfterRenderDe = deCalls
    local deQrIDs = DA.CollectQuickRefreshItems(true)
    check(deAfterRenderDe >= 1 and deAfterRenderDe <= 2 and deCalls == deAfterRenderDe and #deQrIDs >= 1,
        string.format("LIST-021c: Disenchantable Render + CollectQuickRefreshItems(true) adds 0 extra GetItemDEBreakdown calls (render=%d total=%d ids=%d)",
            deAfterRenderDe, deCalls, #deQrIDs))
    ns.GetItemDEBreakdown = origGetDe

    -- 22d. timingDrawer opts.deferThemeRedraw=true prevents duplicate _redraw() on visible Theme.SetMode / SetSkin
    app.openDeepAnalysis({ kind = "recipe", itemID = 13512, name = "Flask of Supreme Power" }, { tab = "recipes" })
    drain()
    local td = DA.timingDrawer
    check(td ~= nil and td._deferThemeRedraw == true,
        "LIST-021d: DeepAnalysis timingDrawer enables opts.deferThemeRedraw = true")
    if td and type(td._redraw) == "function" then
        local origMode = Theme.GetMode and Theme.GetMode() or "dark"
        local origSkin = Theme.GetSkin and Theme.GetSkin() or "standard"
        if Theme.SetSkin then Theme.SetSkin("standard", true) end
        Theme.SetMode("dark", true)
        local redraws = 0
        local origRedraw = td._redraw
        td._redraw = function(self, ...)
            redraws = redraws + 1
            return origRedraw(self, ...)
        end
        td:ApplyTheme()
        local directThemeRedraws = redraws
        redraws = 0
        Theme.SetMode("light", true)
        local modeRedraws = redraws
        redraws = 0
        if Theme.SetSkin then Theme.SetSkin("goblin", true) end
        local skinRedraws = redraws
        td._redraw = origRedraw
        if Theme.SetSkin then Theme.SetSkin(origSkin, true) end
        Theme.SetMode(origMode, true)
        check(directThemeRedraws == 0 and modeRedraws == 1 and skinRedraws == 1,
            string.format("LIST-021d: deferThemeRedraw skips standalone ApplyTheme redraw and repaints timingDrawer once per widget theme/skin pass (direct=%d mode=%d skin=%d)",
                directThemeRedraws, modeRedraws, skinRedraws))
    end

    -- 22e. usedInRows pool strictly capped at <= 25 with pagination + cached _usedInEntries on toggle/page switches
    local left = assert(DA.leftCard, "LIST-021e: leftCard must exist")
    app.openDeepAnalysis({ kind = "item", itemID = 8170, name = "Rugged Leather" }, { tab = "all_items" })
    drain()
    local stRL = DA.GetState()
    check(stRL.usedInTotalCount > 50 and stRL.usedInShownCount == 10 and stRL.usedInExpanded == false
        and stRL.usedInPage == 1 and stRL.usedInPageSize == 25
        and left.usedInPrevBtn and not left.usedInPrevBtn:IsShown()
        and left.usedInNextBtn and not left.usedInNextBtn:IsShown(),
        string.format("LIST-021e: Rugged Leather starts collapsed to top 10 of %d with pager hidden", stRL.usedInTotalCount))
    check(left.usedInPrevBtn:GetScript("OnMouseWheel") ~= nil and left.usedInNextBtn:GetScript("OnMouseWheel") ~= nil,
        "LIST-021e: usedInPrevBtn and usedInNextBtn bind OnMouseWheel forwarding")

    -- Count GetCanonicalItemPrice & GetItemTrend7d calls across expand / paginate / revisit / collapse
    local origCanon = ns.GetCanonicalItemPrice
    local origTrend7d = ns.MarketScan and ns.MarketScan.GetItemTrend7d
    local canonCalls, trendCalls = 0, 0
    ns.GetCanonicalItemPrice = function(...)
        canonCalls = canonCalls + 1
        return origCanon and origCanon(...) or nil
    end
    if ns.MarketScan and origTrend7d then
        ns.MarketScan.GetItemTrend7d = function(...)
            trendCalls = trendCalls + 1
            return origTrend7d(...)
        end
    end

    left.usedInToggleBtn:Click("LeftButton")
    drain()
    local stP1 = DA.GetState()
    local expandTrendCalls, expandCanonCalls = trendCalls, canonCalls
    local p1FirstID = DA.usedInRows[1] and DA.usedInRows[1].itemID
    local expectedPages = math.ceil(stP1.usedInTotalCount / 25)
    check(stP1.usedInExpanded == true and stP1.usedInShownCount == 25 and #(DA.usedInRows or {}) <= 25
        and stP1.usedInPage == 1 and stP1.usedInTotalPages == expectedPages
        and left.usedInPrevBtn:IsShown() and left.usedInNextBtn:IsShown() and left.usedInPageFs:IsShown()
        and plain(left.usedInPageFs:GetText()):find("Page 1 / " .. tostring(expectedPages), 1, true) ~= nil,
        string.format("LIST-021e: Expanding Rugged Leather shows 25 pooled rows (pool=%d, page=%d/%d)",
            #(DA.usedInRows or {}), stP1.usedInPage, stP1.usedInTotalPages))
    check(expandTrendCalls <= 15 and expandCanonCalls <= 25,
        string.format("LIST-021e: Expanding top 10 -> page 1 (25 rows) avoids full %d-recipe rescan (trend=%d canon=%d)",
            stP1.usedInTotalCount, expandTrendCalls, expandCanonCalls))

    -- Verify pager sits cleanly below the 25th Used In row with zero overlap
    local lastRow25 = DA.usedInRows[25]
    local r25Y = lastRow25 and lastRow25._points and lastRow25._points[1] and tonumber(lastRow25._points[1][5]) or 0
    local pagerY = left.usedInPrevBtn._points and left.usedInPrevBtn._points[1] and tonumber(left.usedInPrevBtn._points[1][5]) or 0
    check(r25Y < 0 and math.abs(pagerY) >= math.abs(r25Y) + 26,
        string.format("LIST-021e: Used In pager sits below row 25 without overlap (r25Y=%.1f pagerY=%.1f)", r25Y, pagerY))

    -- Advance to page 2 -> pool stays <= 25, row[1] changes, only page-2 rows evaluated
    left.usedInNextBtn:Click("LeftButton")
    drain()
    local stP2 = DA.GetState()
    local p2FirstID = DA.usedInRows[1] and DA.usedInRows[1].itemID
    check(stP2.usedInPage == 2 and stP2.usedInShownCount == 25 and #(DA.usedInRows or {}) <= 25
        and p2FirstID ~= nil and p2FirstID ~= p1FirstID,
        string.format("LIST-021e: Next page advances to page 2 reusing 25-row pool (p1=%s p2=%s pool=%d)",
            tostring(p1FirstID), tostring(p2FirstID), #(DA.usedInRows or {})))

    -- Navigate to final page -> partial tail count, remaining pooled rows hidden, pool stays <= 25
    while DA.GetState().usedInPage < expectedPages do
        left.usedInNextBtn:Click("LeftButton")
    end
    drain()
    local stLast = DA.GetState()
    local expectedTail = stLast.usedInTotalCount - (expectedPages - 1) * 25
    check(stLast.usedInPage == expectedPages and stLast.usedInShownCount == expectedTail
        and #(DA.usedInRows or {}) <= 25
        and (expectedTail >= 25 or not DA.usedInRows[expectedTail + 1]:IsShown()),
        string.format("LIST-021e: Final page %d/%d shows %d tail rows and hides unused pool slots (pool=%d)",
            stLast.usedInPage, expectedPages, stLast.usedInShownCount, #(DA.usedInRows or {})))

    -- Step back via Prev button & collapse back to top 10 -> 0 redundant trend/price calls on cached entries
    local revisitCanon0, revisitTrend0 = canonCalls, trendCalls
    left.usedInPrevBtn:Click("LeftButton")
    drain()
    check(DA.GetState().usedInPage == expectedPages - 1 and DA.GetState().usedInShownCount == 25,
        "LIST-021e: Prev button steps back to previous full page")

    left.usedInToggleBtn:Click("LeftButton")
    drain()
    local stCol = DA.GetState()
    check(stCol.usedInExpanded == false and stCol.usedInShownCount == 10 and stCol.usedInPage == 1
        and not left.usedInPrevBtn:IsShown() and not left.usedInNextBtn:IsShown()
        and not DA.usedInRows[11]:IsShown(),
        "LIST-021e: Collapsing back to top 10 hides pager and pooled rows 11..25")
    local revisitCanonDelta = canonCalls - revisitCanon0
    local revisitTrendDelta = trendCalls - revisitTrend0
    ns.GetCanonicalItemPrice = origCanon
    if ns.MarketScan and origTrend7d then ns.MarketScan.GetItemTrend7d = origTrend7d end
    check(revisitCanonDelta == 0 and revisitTrendDelta == 0,
        string.format("LIST-021e: Revisiting cached Used In page & collapsing makes 0 price/trend calls (canon=%d trend=%d)",
            revisitCanonDelta, revisitTrendDelta))

    -- 22f. Guardrail: BuildCraftSpeedModel 'AH Sell' strictly preserves 5% AH cut when applyAHCut ~= false
    local ahCutModel = DA.BuildCraftSpeedModel({
        crec = { name = "Guardrail Flask", prof = "alchemy", skill = 300, numMade = 1, castTimeMs = 3000 },
        cr = { craftCost = 50000, numMade = 1 },
        sellUnit = 100000,
        applyAHCut = true,
    })
    local ahNoCutModel = DA.BuildCraftSpeedModel({
        crec = { name = "Guardrail Flask", prof = "alchemy", skill = 300, numMade = 1, castTimeMs = 3000 },
        cr = { craftCost = 50000, numMade = 1 },
        sellUnit = 100000,
        applyAHCut = false,
    })
    check(ahCutModel and ahCutModel.rows[1] and ahCutModel.rows[1].key == "ah"
        and ahCutModel.rows[1].profitPerCraft == 45000
        and ahNoCutModel and ahNoCutModel.rows[1] and ahNoCutModel.rows[1].profitPerCraft == 50000,
        "LIST-021f: Guardrail preserves 5% AH cut on 'AH Sell' route (cutProfit="
            .. tostring(ahCutModel and ahCutModel.rows[1] and ahCutModel.rows[1].profitPerCraft) .. ")")

    -- 22g. AN-037 seam: DeepAnalysis.Render passes skipTransactions = true to Model.GetItemDetail
    if ns.Analytics and ns.Analytics.Model and ns.Analytics.Model.GetItemDetail then
        local origDetailFn = ns.Analytics.Model.GetItemDetail
        local seenSkipTx = nil
        ns.Analytics.Model.GetItemDetail = function(idArg, fltArg)
            seenSkipTx = type(fltArg) == "table" and fltArg.skipTransactions or nil
            return origDetailFn(idArg, fltArg)
        end
        app.openDeepAnalysis({ kind = "item", itemID = 13512, name = "Flask of Supreme Power" }, { tab = "recipes" })
        drain()
        ns.Analytics.Model.GetItemDetail = origDetailFn
        check(seenSkipTx == true,
            "LIST-021g: DeepAnalysis.Render passes filters.skipTransactions = true to Model.GetItemDetail (got " .. tostring(seenSkipTx) .. ")")
    end

    app.setTab("recipes")
    app.panel:Hide()
end

-- 23. Phase-3 Deep Analysis regressions (LIST-038, LIST-039, LIST-040, LIST-041, LIST-044)
do
    app.panel:Show()
    local left = assert(DA.leftCard, "23: leftCard must exist")

    -- 23a. LIST-038: deCard multi-yield EV/Best Exit scaling, AS maxNetCopper clamp, AH Sell effYield, camp-station CD cap, dynamic gph.metaFs
    do
        -- Camp-station 10m CD inside 15m window -> 2 casts/cycle = 2/hr (NOT 6/hr = 60m/10m)
        local campCdRec = { name = "Camp CD Craft", prof = "leatherworking", skill = 250, numMade = 1, castTimeMs = 10000, cd = 600, spellFocusID = 2249 }
        local campCdMod = DA.BuildCraftSpeedModel({
            crec = campCdRec, cr = { craftCost = 1000 }, sellUnit = 5000, applyAHCut = true, fieldGuideRank = 0,
        })
        local ahRow = campCdMod and campCdMod.rows and campCdMod.rows[1]
        check(ahRow ~= nil and ahRow.key == "ah" and math.abs(ahRow.craftsPerHr - 2.0) < 0.01,
            "LIST-038c: 10m CD inside 15m camp station window caps crafts/hr at 2.0 (got " .. tostring(ahRow and ahRow.craftsPerHr) .. ")")

        -- Variable-yield AH Sell uses effYield (2.80x) matching Vendor route + preserves AH cut
        local varRec = { name = "Variable Yield Craft", prof = "engineering", skill = 200, numMade = 1, castTimeMs = 2000 }
        local varMod = DA.BuildCraftSpeedModel({
            crec = varRec,
            cr = { craftCost = 5000, numMade = 1 },
            vcRow = { craftCost = 5000, avgVendor = 2800, effYield = 2.8, avgProfit = -2200 },
            sellUnit = 10000,
            vendorFloor = 1000,
            applyAHCut = true,
        })
        local varAh = varMod and varMod.rows and varMod.rows[1]
        check(varAh ~= nil and varAh.key == "ah" and math.abs((varAh.effYield or 0) - 2.8) < 0.001
            and varAh.profitPerCraft == (math.floor(10000 * 2.8 * 0.95 + 0.5) - 5000),
            "LIST-038b: BuildCraftSpeedModel AH Sell scales by effYield=2.8 and keeps 5% AH cut (got profit=" .. tostring(varAh and varAh.profitPerCraft) .. ")")

        -- Fallback AS (+20%) clamps to deBD.maxNetCopper in BuildCraftSpeedModel
        local clampMod = DA.BuildCraftSpeedModel({
            crec = { name = "AS Clamp Gear", prof = "tailoring", skill = 200, numMade = 1, castTimeMs = 2000 },
            cr = { craftCost = 50000 },
            deBD = { outcomes = { { matID = 11177 } }, netCopper = 90000, maxNetCopper = 100000, hasSalvagerBonus = true },
            asActive = true,
            isBoP = true,
        })
        local clampDe = clampMod and clampMod.rows and clampMod.rows[1]
        check(clampDe ~= nil and clampDe.key == "de" and clampDe.profitPerCraft == 50000,
            "LIST-038a: BuildCraftSpeedModel fallback AS clamps 90000*1.2=108000 to maxNetCopper=100000 -> profit=50000 (got "
                .. tostring(clampDe and clampDe.profitPerCraft) .. ")")

        -- gph.metaFs dynamically formats station activeCdSec for FG rank 1/3 (55.2m) & 3/3 (45m)
        local origLegacy = ns.MP and ns.MP.GetEffectiveLegacy
        if ns.MP then
            ns.MP.GetEffectiveLegacy = function() return { fieldGuide = 1, campCdSec = 3312 } end
            local skirmRec
            for _, rr in ipairs(ns.RECIPES or {}) do if rr.outputItemID == 252564 then skirmRec = rr; break end end
            if skirmRec then
                app.openDeepAnalysis({ kind = "recipe", recipe = skirmRec }, { tab = "disenchant_crafter" })
                drain()
                local meta1 = plain(DA.gphCard and DA.gphCard.metaFs and DA.gphCard.metaFs:GetText() or "")
                check(meta1:find("15m/55.2m", 1, true) ~= nil,
                    "LIST-038c: gph.metaFs reflects fieldGuideRank=1 activeCdSec (15m/55.2m), got: " .. meta1)
            end
            ns.MP.GetEffectiveLegacy = origLegacy
        end

        -- deCard yield-scales multi-yield DE EV/Best Exit & clamps fallback AS to maxNetCopper
        local origDE = ns.GetItemDEBreakdown
        local origVSell = ns.GetVendorSellPrice
        local origPrevAS = db.disenchantCrafterArcaneSalvager
        db.disenchantCrafterArcaneSalvager = true
        local multiDeID = 987701
        local multiDeRec = {
            spellID = 987702, name = "Twin DE Bracers", prof = "tailoring", skill = 200,
            outputItemID = multiDeID, numMade = 2, castTimeMs = 2000,
            reagents = { { 13468, 1 } },
        }
        db.ahPrices[econ][multiDeID] = { price = 110000, qty = 5, at = nowTs - 60 }
        ns.GetVendorSellPrice = function(id)
            if id == multiDeID then return 40000 end
            return origVSell and origVSell(id) or nil
        end
        ns.GetItemDEBreakdown = function(id)
            if id == multiDeID then
                return {
                    qualityName = "Uncommon", ilvl = 45, className = "Armor",
                    netCopper = 90000, minNetCopper = 70000, maxNetCopper = 100000,
                    hasSalvagerBonus = true, ahCutRate = 0.05,
                    outcomes = { { matID = 11177, name = "Small Radiant Shard", matRate = 1.0, minAmount = 1, maxAmount = 2, amountOfMats = 1.5, unitPrice = 60000, evNet = 90000 } },
                }
            end
            return origDE and origDE(id) or nil
        end
        ns.InvalidatePriceCache()
        app.openDeepAnalysis({
            kind = "recipe",
            recipe = multiDeRec,
            itemID = multiDeID,
            row = {
                recipe = multiDeRec, outputItemID = multiDeID, name = multiDeRec.name,
                numMade = 2, craftCost = 150000, avgDE = 200000, effYield = 2, avgProfit = 50000,
                deOutcomes = { { matID = 11177 } },
            },
        }, { tab = "disenchant_crafter" })
        drain()
        local deBadge = plain(DA.deCard and DA.deCard.badgeFs and DA.deCard.badgeFs:GetText() or "")
        local deExit, deEvStat = "", ""
        for si = 1, 8 do
            local sr = DA.deCard and DA.deCard.statRows and DA.deCard.statRows[si]
            if sr and sr:IsShown() then
                if sr._label == "Best Exit" then deExit = plain(sr._fullVal or sr.valFs:GetText() or "")
                elseif sr._label == "DE Expected Value" then deEvStat = plain(sr._fullVal or sr.valFs:GetText() or "") end
            end
        end
        -- 1x AS clamped to 100000 -> 2x yield = 200000 (20g) vs craftC = 150000 (15g) => Profitable DE (+5g)
        -- 2x AH net = 110000 * 2 * 0.95 = 209000 (20g 90s) > 2x DE 200000 > 2x Vendor 80000 -> Best Exit: AH (20g 90s)
        check(deBadge:find("Profitable DE", 1, true) ~= nil,
            "LIST-038a: deCard scales DE EV by deYield=2 (20g vs 15g craft => Profitable DE), got: " .. deBadge)
        check(deExit:find("AH (20g 90s)", 1, true) ~= nil and deExit:find("Vendor 8g", 1, true) ~= nil and deEvStat:find("20g", 1, true) ~= nil,
            "LIST-038a: deCard Best Exit & statRows evaluate 2x AH (20g 90s), 2x clamped AS DE (20g), and 2x Vendor (8g) consistently: " .. deExit .. " | " .. deEvStat)
        ns.GetItemDEBreakdown = origDE
        ns.GetVendorSellPrice = origVSell
        db.disenchantCrafterArcaneSalvager = origPrevAS
        db.ahPrices[econ][multiDeID] = nil
    end

    -- 23b. LIST-039: Enchant/BoP/unpriced econBarCard cost-only, usedVendorFloor KPI2+econBarCard, marginPct gate, writ/crate/forged turn-in summary, overviewRows per-craft norm, range nil-floor, liveRefPrice isAbsent
    do
        -- Enchant craft hides craftBars[2..3] (no bogus red -100% bar)
        local enchRec
        for _, rr in ipairs(ns.RECIPES or {}) do
            if rr.isEnchant == true and rr.reagents and #rr.reagents > 0 then enchRec = rr; break end
        end
        if enchRec then
            app.openDeepAnalysis({ kind = "recipe", recipe = enchRec }, { tab = "recipes" })
            drain()
            local ec = left.econBarCard
            check(ec.craftFrame:IsShown() and ec.craftBars[1]:IsShown()
                and not ec.craftBars[2]:IsShown() and not ec.craftBars[3]:IsShown(),
                "LIST-039a: Enchant craft shows cost-only bar and hides Net Sale / Net Profit bars")
        end

        -- usedVendorFloor == true: KPI 2 reads cr.ahValue (vendor floor), econBarCard skips AH cut & labels "Vendor Sale"
        local vfID = 987705
        local vfRec = {
            spellID = 987706, name = "Vendor Floor Test Craft", prof = "alchemy", skill = 100,
            outputItemID = vfID, numMade = 1, reagents = { { 13468, 1 } },
        }
        local vfRow = {
            recipe = vfRec, outputItemID = vfID, name = vfRec.name, numMade = 1,
            craftCost = 6000, unitAH = 5000, ahValue = 10000, usedVendorFloor = true,
            profit = 4000, marginPct = 66.67,
        }
        app.openDeepAnalysis({ kind = "recipe", recipe = vfRec, itemID = vfID, row = vfRow }, { tab = "recipes" })
        drain()
        local k2Val = plain(DA.kpiCards[2].valueFs:GetText())
        local ec = left.econBarCard
        check(k2Val:find("1g", 1, true) ~= nil and not k2Val:find("50s", 1, true),
            "LIST-039a: usedVendorFloor KPI 2 reads cr.ahValue (1g) instead of cr.unitAH (50s), got: " .. k2Val)
        check(ec.craftBars[2]:IsShown() and ec.craftBars[2].lblFs:GetText() == "Vendor Sale"
            and plain(ec.craftBars[2].valFs:GetText()):find("1g", 1, true) ~= nil
            and plain(ec.craftBars[3].valFs:GetText()):find("+40s", 1, true) ~= nil,
            "LIST-039a: usedVendorFloor econBarCard shows 'Vendor Sale' with 0% AH cut (1g - 60s = +40s), got: "
                .. tostring(ec.craftBars[2].lblFs:GetText()) .. " / " .. plain(ec.craftBars[2].valFs:GetText()) .. " / " .. plain(ec.craftBars[3].valFs:GetText()))

        -- KPI 1 gates cr.marginPct on profitVal ~= nil (no VC marginPct leak onto '-' AH profit)
        local vcLeakID = 987707
        local vcLeakRec = {
            spellID = 987708, name = "VC Margin Leak Test", prof = "engineering", skill = 100,
            outputItemID = vcLeakID, numMade = 2, reagents = { { 13468, 1 } },
        }
        local vcLeakRow = {
            recipe = vcLeakRec, outputItemID = vcLeakID, name = vcLeakRec.name, numMade = 2,
            craftCost = 2000, avgVendor = 5000, avgProfit = 3000, profit = nil, marginPct = 150,
        }
        app.openDeepAnalysis({ kind = "recipe", recipe = vcLeakRec, itemID = vcLeakID, row = vcLeakRow }, { tab = "vendor_crafter" })
        drain()
        local k1Val = plain(DA.kpiCards[1].valueFs:GetText())
        local k1Sub = plain(DA.kpiCards[1].subFs:GetText())
        check(k1Val == "-" and k1Sub:find("Margin -", 1, true) ~= nil and k1Sub:find("150", 1, true) == nil,
            "LIST-039a: KPI 1 gates cr.marginPct on profitVal~=nil (no 150% VC leak on '-' profit), got: " .. k1Val .. " | " .. k1Sub)
        -- overviewRows normalizes per-craft VC row craftCost (20s, NOT 40s inflated 2x)
        local ovCostTxt = ""
        for oi = 1, 6 do
            local orow = left.overviewRows[oi]
            if orow and orow:IsShown() and (orow.labelFs:GetText() or "") == "Craft cost" then
                ovCostTxt = plain(orow.valueFs:GetText())
            end
        end
        check(ovCostTxt:find("20s", 1, true) ~= nil and ovCostTxt:find("40s", 1, true) == nil,
            "LIST-039a: overviewRows shows normalized per-craft cost 20s (not 40s), got: " .. ovCostTxt)

        -- Writ target renders Turn-In summary on econBarCard (NOT rangeFrame with "Live AH")
        local writRow2 = (app.quickLookRows and app.quickLookRows.writ and app.quickLookRows.writ[1])
            or (ns.WRITS and ns.WRITS[1] and { writ = ns.WRITS[1], writID = ns.WRITS[1].writID, totalPrice = 12000, writPrice = 5000 })
        if writRow2 then
            app.openDeepAnalysis({ kind = "writ", row = writRow2 }, { tab = "writs" })
            drain()
            check(left.econBarCard.craftFrame:IsShown() and not left.econBarCard.rangeFrame:IsShown()
                and left.econBarCard.craftBars[1].lblFs:GetText() == "Writ Scroll",
                "LIST-039a: Writ target hides Market Item rangeFrame and shows Turn-In cost summary")
            left.win24Btn:Click("LeftButton")
            check(not left.econBarCard.rangeFrame:IsShown(),
                "LIST-039a: Toggling 24h on Writ target keeps rangeFrame hidden")
            left.win7dBtn:Click("LeftButton")
        end

        -- econBarCard range normalizer with vFloor == nil (enchanting dust) computes true [0, 1] span instead of pinned 0.5/0.9
        local origVSell2 = ns.GetVendorSellPrice
        local origCanon2 = ns.GetCanonicalItemPrice
        local origMkt2 = ns.GetItemMarketPrice
        local dustID = 987709
        ns.GetVendorSellPrice = function(id)
            if id == dustID then return nil end
            return origVSell2 and origVSell2(id) or nil
        end
        db.ahPrices[econ][dustID] = { price = 20000, qty = 10, at = nowTs - 60 }
        db.ahDaily[econ][dustID] = {
            { d = day - 2, lastP = 10000, lastQ = 10, at = nowTs - 172800 },
            { d = day - 1, lastP = 10000, lastQ = 10, at = nowTs - 86400 },
        }
        ns.InvalidatePriceCache()
        app.openDeepAnalysis({ kind = "item", itemID = dustID, name = "No Vendor Dust" }, { tab = "all_items" })
        drain()
        local fracs = left.econBarCard._markerFracs
        check(fracs ~= nil and fracs[1] == nil and fracs[2] ~= nil and fracs[3] ~= nil and fracs[2] > fracs[3],
            string.format("LIST-039b: econBarCard range normalizer handles nil vFloor without ipairs stop (live=%.2f avg=%.2f)",
                tonumber(fracs and fracs[2]) or -1, tonumber(fracs and fracs[3]) or -1))

        -- liveRefPrice guards canonRec.isAbsent == true (no GetItemMarketPrice fallback leak onto baselineCard)
        local absentID = 987710
        ns.GetCanonicalItemPrice = function(id, ek)
            if id == absentID then return { price = nil, listed = 0, isAbsent = true } end
            return origCanon2 and origCanon2(id, ek) or nil
        end
        ns.GetItemMarketPrice = function(id, ek)
            if id == absentID then return 77700 end
            return origMkt2 and origMkt2(id, ek) or nil
        end
        app.openDeepAnalysis({ kind = "item", itemID = absentID, name = "Absent Relic" }, { tab = "all_items" })
        drain()
        local absStrip = plain(DA.baselineCard and DA.baselineCard.stripFs and DA.baselineCard.stripFs:GetText() or "")
        check(absStrip:find("Live AH -", 1, true) ~= nil and absStrip:find("7g 77s", 1, true) == nil,
            "LIST-039c: liveRefPrice respects canonRec.isAbsent without leaking GetItemMarketPrice (got: " .. absStrip .. ")")

        ns.GetVendorSellPrice = origVSell2
        ns.GetCanonicalItemPrice = origCanon2
        ns.GetItemMarketPrice = origMkt2
        db.ahPrices[econ][dustID] = nil
        db.ahDaily[econ][dustID] = nil
    end

    -- 23c. LIST-040: Dynamic AH cut (15% Neutral AH) across all 6 sites + 24h deposit durationIdx == 3
    do
        local origDynCut = ns.GetDynamicAHCut
        local origDepFn = ns.GetAHListingDeposit
        local seenDepDur = nil
        ns.GetDynamicAHCut = function() return 0.15 end
        ns.GetAHListingDeposit = function(id, durIdx, qty, loc, ek)
            if id == 13512 then seenDepDur = durIdx end
            return origDepFn and origDepFn(id, durIdx, qty, loc, ek) or 600
        end

        -- BuildCraftSpeedModel AH Sell uses dynamic 15% cut (keeps AH cut active even on usedVendorFloor)
        local neutMod = DA.BuildCraftSpeedModel({
            crec = { name = "Neutral Cut Craft", prof = "alchemy", skill = 300, numMade = 1, castTimeMs = 2000 },
            cr = { craftCost = 50000, numMade = 1, usedVendorFloor = true },
            sellUnit = 100000,
            applyAHCut = true,
        })
        check(neutMod and neutMod.rows[1] and neutMod.rows[1].key == "ah" and neutMod.rows[1].profitPerCraft == 35000,
            "LIST-040: BuildCraftSpeedModel AH Sell applies dynamic 15% Neutral AH cut (100000*0.85-50000=35000), got "
                .. tostring(neutMod and neutMod.rows[1] and neutMod.rows[1].profitPerCraft))

        app.openDeepAnalysis({ kind = "recipe", itemID = 13512, name = "Flask of Supreme Power" }, { tab = "recipes" })
        drain()
        check(seenDepDur == 3, "LIST-040b: Deep Analysis calls GetAHListingDeposit with durationIdx=3 (24h), got " .. tostring(seenDepDur))
        local k1NeutSub = plain(DA.kpiCards[1].subFs:GetText())
        check(k1NeutSub:find("AH 15%", 1, true) ~= nil, "LIST-040a: KPI 1 subtitle renders dynamic 'AH 15%', got: " .. k1NeutSub)
        -- econBarCard uses 15% cut on Net AH Sale: 685000 * 0.85 = 582250 (58g 22s 50c)
        local ecSaleTxt = plain(left.econBarCard.craftBars[2].valFs:GetText())
        check(ecSaleTxt:find("58g 22s", 1, true) ~= nil,
            "LIST-040a: econBarCard Net AH Sale applies dynamic 15% Neutral AH cut (~58g 22s), got: " .. ecSaleTxt)

        -- deCard dynamic 15% label + ahNet 85%
        local origDE40 = ns.GetItemDEBreakdown
        local de40ID = 987711
        db.ahPrices[econ][de40ID] = { price = 100000, qty = 3, at = nowTs - 60 }
        ns.GetItemDEBreakdown = function(id)
            if id == de40ID then
                return {
                    qualityName = "Uncommon", ilvl = 40, className = "Armor",
                    netCopper = 50000, minNetCopper = 40000, maxNetCopper = 60000,
                    hasSalvagerBonus = false, ahCutRate = 0.15,
                    outcomes = { { matID = 11177, name = "Small Radiant Shard", matRate = 1.0, minAmount = 1, maxAmount = 1, amountOfMats = 1, unitPrice = 58824, evNet = 50000 } },
                }
            end
            return origDE40 and origDE40(id) or nil
        end
        ns.InvalidatePriceCache()
        app.openDeepAnalysis({ kind = "item", itemID = de40ID, name = "Neutral DE Gear" }, { tab = "all_items" })
        drain()
        local de40StatTxt, de40Exit = "", ""
        for si = 1, 8 do
            local sr = DA.deCard.statRows and DA.deCard.statRows[si]
            if sr and sr:IsShown() then
                if sr._label == "DE Expected Value" then
                    de40StatTxt = plain(sr._fullVal or sr.valFs:GetText())
                elseif sr._label == "Best Exit" then
                    de40Exit = plain(sr._fullVal or sr.valFs:GetText())
                end
            end
        end
        check(de40StatTxt:find("net 15% AH", 1, true) ~= nil,
            "LIST-040a: deCard statRows show dynamic 'net 15% AH', got: " .. de40StatTxt)
        check(de40Exit:find("AH (8g 50s)", 1, true) ~= nil,
            "LIST-040a: deCard Best Exit computes AH Net with 15% Neutral AH cut (8g 50s), got: " .. de40Exit)

        ns.GetItemDEBreakdown = origDE40
        ns.GetDynamicAHCut = origDynCut
        ns.GetAHListingDeposit = origDepFn
        db.ahPrices[econ][de40ID] = nil
    end

    -- 23d. LIST-041: ledgerCard isSlowing/slowRatio & nil saleRate; vcCard status ('-'/'OVER'/'OK') & string-keyed histTbl
    do
        local origDetail = ns.Analytics and ns.Analytics.Model and ns.Analytics.Model.GetItemDetail
        if ns.Analytics and ns.Analytics.Model then
            -- Slowing item renders "Slowing (0.33x)"
            ns.Analytics.Model.GetItemDetail = function()
                return {
                    windows = { d7 = { sold = 1, profit = 5000 }, d30 = { sold = 4, profit = 20000 }, all = { sold = 10, bought = 2, profit = 50000 } },
                    saleRate = 0.50, isSlowing = true, slowRatio = 0.33, expSinceSale = 2, canSinceSale = 1,
                    inventory = { bags = 1, bank = 0, mail = 0, ah = 2, total = 3 },
                }
            end
            DA.Render({ kind = "item", itemID = 13468, name = "Black Lotus" }, false)
            local slowLbl = plain(DA.ledgerCard.saleRateRow.lblFs:GetText())
            check(DA.ledgerCard.saleRateRow:IsShown() and slowLbl:find("Slowing (0.33x)", 1, true) ~= nil,
                "LIST-041a: ledgerCard displays Slowing (0.33x) when detail.isSlowing == true, got: " .. slowLbl)

            -- Bought-only item with saleRate == nil hides saleRateRow and never renders "0.0% | ... | Healthy"
            ns.Analytics.Model.GetItemDetail = function()
                return {
                    windows = { d7 = {}, d30 = {}, all = { sold = 0, bought = 10, profit = 0 } },
                    saleRate = nil, isSlowing = false, expSinceSale = 0, canSinceSale = 0,
                    inventory = { bags = 10, bank = 0, mail = 0, ah = 0, total = 10 },
                }
            end
            DA.Render({ kind = "item", itemID = 13468, name = "Black Lotus" }, false)
            local nilSrLbl = plain(DA.ledgerCard.saleRateRow.lblFs:GetText())
            check(not DA.ledgerCard.saleRateRow:IsShown() and nilSrLbl:find("Healthy", 1, true) == nil and nilSrLbl:find("0.0%", 1, true) == nil,
                "LIST-041a: Bought-only item with saleRate==nil hides saleRateRow and never prints '0.0% | Healthy', got: " .. nilSrLbl)
            ns.Analytics.Model.GetItemDetail = origDetail
        end

        -- vcCard status ('-' on nil liveP, 'OVER' on maxBuy==0, 'OK' on liveP<=maxBuy) + string-keyed histTbl
        local Store = ns.Analytics and ns.Analytics.Store
        local origGetYield = Store and Store.GetCraftYieldStats
        local origMktVC = ns.GetItemMarketPrice
        local vcRec41 = {
            spellID = 987720, name = "VC Status & Hist Test", prof = "engineering", skill = 150,
            outputItemID = 987721, numMade = 1, reagents = { { 987722, 1 }, { 987723, 1 }, { 987724, 1 } },
        }
        if Store then
            Store.GetCraftYieldStats = function(sid)
                if sid == 987720 then
                    return { casts = 12, total = 30, avg = 2.5, minSeen = 1, maxSeen = 4, hist = { ["1"] = 2, ["2"] = 4, ["3"] = 5, ["4"] = 1 } }
                end
                return origGetYield and origGetYield(sid) or nil
            end
        end
        ns.GetItemMarketPrice = function(id, ek)
            if id == 987722 then return nil end     -- nil liveP -> "-"
            if id == 987723 then return 200 end     -- maxBuy == 0 -> "OVER"
            if id == 987724 then return 300 end     -- liveP <= maxBuy (400) -> "OK"
            return origMktVC and origMktVC(id, ek) or nil
        end
        local vcRow41 = {
            recipe = vcRec41, outputItemID = 987721, name = vcRec41.name,
            craftCost = 1000, avgVendor = 1500, minVendor = 500, maxVendor = 2000,
            minProfit = -500, avgProfit = 500, maxProfit = 1000,
            isVariableYield = true, yieldSource = "measured",
            moat = {
                reagents = {
                    { itemID = 987722, name = "Unlisted Mat", qty = 1, maxProfitableUnitPrice = 500 },
                    { itemID = 987723, name = "Zero Cap Mat", qty = 1, maxProfitableUnitPrice = 0 },
                    { itemID = 987724, name = "Good Cap Mat", qty = 1, maxProfitableUnitPrice = 400 },
                },
            },
        }
        app.openDeepAnalysis({ kind = "recipe", recipe = vcRec41, itemID = 987721, row = vcRow41 }, { tab = "vendor_crafter" })
        drain()
        local st41 = DA.GetState()
        local statusByID = {}
        for _, f in ipairs(createdFrames) do
            if f._parent == DA.vcCard and f:IsShown() and f.statusFs and f.itemID then
                statusByID[f.itemID] = plain(f.statusFs:GetText())
            end
        end
        check(statusByID[987722] == "-" and statusByID[987723] == "OVER" and statusByID[987724] == "OK",
            string.format("LIST-041b: vcCard status shows '-' (nil liveP), 'OVER' (maxBuy==0), 'OK' (liveP<=maxBuy), got: %s / %s / %s",
                tostring(statusByID[987722]), tostring(statusByID[987723]), tostring(statusByID[987724])))
        check(type(st41.vcHistBuckets) == "table" and #st41.vcHistBuckets == 4
            and st41.vcHistBuckets[3].val == 3 and st41.vcHistBuckets[3].count == 5,
            "LIST-041b: vcCard roll histogram reads string-keyed hist['3']==5 cleanly (got "
                .. tostring(st41.vcHistBuckets and st41.vcHistBuckets[3] and st41.vcHistBuckets[3].count) .. ")")
        if Store then Store.GetCraftYieldStats = origGetYield end
        ns.GetItemMarketPrice = origMktVC
    end

    -- 23e. LIST-044: Multi-yield dual chart 1x normalization (no double-divide), no 24h/7d cross-contamination, Writ labels, 24h heatStrip ticks + tz + ResolveDowHour
    do
        -- Multi-yield (made = 4) recipe: output=1000/ea, batch cost=2400 -> 1x unit cost=600 (below output 1000, NOT 2400 and NOT 150)
        local myOutID, myReagID = 987730, 987731
        local myRec = {
            spellID = 987732, name = "Quad Yield Elixir", prof = "alchemy", skill = 200,
            outputItemID = myOutID, numMade = 4, reagents = { { myReagID, 4 } },
        }
        db.ahPrices[econ][myOutID] = { price = 1000, qty = 20, at = nowTs - 60 }
        db.ahPrices[econ][myReagID] = { price = 600, qty = 40, at = nowTs - 60 }
        db.ahDaily[econ][myOutID] = {
            { d = day - 3, lastP = 950, lastQ = 10, at = nowTs - 259200 },
            { d = day - 2, lastP = 980, lastQ = 10, at = nowTs - 172800 },
            { d = day - 1, lastP = 1000, lastQ = 10, at = nowTs - 86400 },
        }
        db.ahDaily[econ][myReagID] = {
            { d = day - 3, lastP = 600, lastQ = 20, at = nowTs - 259200 },
            { d = day - 2, lastP = 600, lastQ = 20, at = nowTs - 172800 },
            { d = day - 1, lastP = 600, lastQ = 20, at = nowTs - 86400 },
        }
        ns.InvalidatePriceCache()
        app.openDeepAnalysis({ kind = "recipe", recipe = myRec, itemID = myOutID }, { tab = "recipes" })
        drain()
        local ser7 = DA.chart7d and DA.chart7d._lastSeries
        check(ser7 ~= nil and #ser7 >= 2, "LIST-044a: Multi-yield recipe plots both Sell Price and Craft Cost series on 7d chart")
        local sellPt = ser7[1].points and ser7[1].points[#ser7[1].points] and ser7[1].points[#ser7[1].points].value
        local costPt = ser7[2].points and ser7[2].points[#ser7[2].points] and ser7[2].points[#ser7[2].points].value
        check(sellPt == 1000 and costPt == 600,
            string.format("LIST-044a: Multi-yield (made=4) 7d chart aligns 1x Sell (1000) vs 1x Craft Cost (600, not 2400 or 150), got sell=%s cost=%s",
                tostring(sellPt), tostring(costPt)))
        -- 24h chart has <2 hourly points (only 1 live scan), must NOT borrow 7d data
        check(DA.GetState().charts24Pts < 2 and DA.GetState().charts7dPts >= 2,
            string.format("LIST-044a: 24h chart stays empty without borrowing 7d points (pts24=%d pts7d=%d)",
                DA.GetState().charts24Pts, DA.GetState().charts7dPts))

        -- Writ turn-in chart titles & summary use "Net vs Component Cost" / "Net / Parts"
        local origBuildQL = ns.RecipeStats and ns.RecipeStats.BuildQuickLook
        if ns.RecipeStats and origBuildQL then
            local writMockRow = { writ = { writID = 987735, name = "Test Turn-In Writ" }, writID = 987735 }
            ns.RecipeStats.BuildQuickLook = function(rowArg, ctxArg)
                if rowArg == writMockRow then
                    local w = (ctxArg and ctxArg.window) or "7d"
                    if w == "24h" then return nil end -- verify nil ql24 does NOT cross-contaminate from ql7d
                    local outS = { values = { 10000, 11000, 12000 }, last = 12000, pct = 20, count = 3, days = 3 }
                    local costS = { values = { 7000, 7500, 8000 }, last = 8000, pct = 14.3, count = 3, days = 3 }
                    return {
                        kind = "writ", window = "7d", slotCount = 3, startDay = day - 2, now = nowTs,
                        title = "Test Turn-In Writ", output = outS, cost = costS, net = outS,
                        scrollCost = 4000, kpis = { { label = "Net Turn-In Cost", value = 12000, sub = "Test" } },
                        overviewRows = {}, movers = {},
                    }
                end
                return origBuildQL(rowArg, ctxArg)
            end
            app.openDeepAnalysis({ kind = "writ", row = writMockRow }, { tab = "writs" })
            drain()
            ns.RecipeStats.BuildQuickLook = origBuildQL
            local t7 = DA.chart7d and DA.chart7d.title and DA.chart7d.title:GetText() or ""
            local s7 = DA.chart7d and DA.chart7d.summary and DA.chart7d.summary:GetText() or ""
            check(DA.GetState().charts24Pts == 0 and DA.GetState().charts7dPts == 3,
                string.format("LIST-044a: nil ql24 never borrows ql7d on writ (pts24=%d pts7d=%d)",
                    DA.GetState().charts24Pts, DA.GetState().charts7dPts))
            check(t7:find("7d Net vs Component Cost", 1, true) ~= nil and s7:find("Net / Parts", 1, true) ~= nil,
                "LIST-044a: Writ chart uses '7d Net vs Component Cost' title and 'Net / Parts' summary (got: " .. t7 .. " | " .. s7 .. ")")
        end

        -- compCard.heatStripFrame inner ticks at (h+0.5)/24 + _fallbackHeatStrip preserves tz/tzOffsetMin + nowHr uses ResolveDowHour
        local origGetStrip44 = ns.Pricing and ns.Pricing.GetItemHeatStrip24h
        local origGetHm44 = ns.Pricing and ns.Pricing.GetItemHeatmap
        local origResolveDH = ns.Pricing and ns.Pricing.ResolveDowHour
        if ns.Pricing then
            local hourly44 = {}
            for hr = 0, 23 do hourly44[hr] = { avgPrice = 10000 + hr * 100 } end
            local seenTzSpec = nil
            ns.Pricing.GetItemHeatStrip24h = function() return nil end
            ns.Pricing.GetItemHeatmap = function()
                return { hourly = hourly44, overall = { avgPrice = 11150 }, updatedAt = nowTs, tz = "Europe/Amsterdam", tzOffsetMin = 120 }
            end
            ns.Pricing.ResolveDowHour = function(ts, spec)
                if ts == nil and type(spec) == "table" then seenTzSpec = spec; return 3, 19 end
                return origResolveDH and origResolveDH(ts, spec) or 1, 12
            end
            DA.Render({ kind = "item", itemID = 13468, name = "Black Lotus" }, false)
            DA.Layout(1320, 730)
            local hsf = DA.compCard and DA.compCard.heatStripFrame
            check(seenTzSpec ~= nil and seenTzSpec.tz == "Europe/Amsterdam" and seenTzSpec.tzOffsetMin == 120
                and hsf and hsf._nowHour == 19,
                string.format("LIST-044b: _fallbackHeatStrip preserves tz/tzOffsetMin and resolves nowHr via ResolveDowHour (tz=%s off=%s hr=%s)",
                    tostring(seenTzSpec and seenTzSpec.tz), tostring(seenTzSpec and seenTzSpec.tzOffsetMin), tostring(hsf and hsf._nowHour)))
            local bodyW = hsf and hsf:GetWidth() or 0
            local tk18 = hsf and hsf.stripTicks and hsf.stripTicks[4]
            local tk18X = tk18 and tk18._points and tk18._points[1] and tonumber(tk18._points[1][4]) or -1
            local expected18X = math.floor(bodyW * (18.5 / 24) + 0.5)
            check(bodyW > 0 and math.abs(tk18X - expected18X) <= 1,
                string.format("LIST-044b: 24h heatStrip tick '18' sits at bar center (18.5/24)*W=%d (got %d)", expected18X, tk18X))
            ns.Pricing.GetItemHeatStrip24h = origGetStrip44
            ns.Pricing.GetItemHeatmap = origGetHm44
            ns.Pricing.ResolveDowHour = origResolveDH
        end

        db.ahPrices[econ][myOutID] = nil
        db.ahPrices[econ][myReagID] = nil
        db.ahDaily[econ][myOutID] = nil
        db.ahDaily[econ][myReagID] = nil
        ns.InvalidatePriceCache()
    end

    -- 24. Phase 5: AN-073 (allAh filtered summary), LIST-060, LIST-061, LIST-062
    do
        -- LIST-060: BoP / unsellable / Enchant hides searchBtn & item addBtn
        local origBoP = ns.ITEM_BOP
        ns.ITEM_BOP = setmetatable({ [999111] = true }, { __index = origBoP or {} })
        DA.Render({ kind = "item", itemID = 999111, name = "Bound Test Trinket" }, false)
        check(not DA.header.searchBtn:IsShown() and not DA.header.addBtn:IsShown(),
            "LIST-060: BoP item hides both searchBtn and item addBtn")
        ns.ITEM_BOP = origBoP

        -- LIST-061: Narrow layout compaction & scroll wheel bindings
        app.openDeepAnalysis({ kind = "recipe", itemID = 13512, name = "Flask of Supreme Power", row = flaskRow }, { tab = "recipes" })
        drain()
        DA.Layout(560, 520)
        check(DA.header.addBtn:GetText() == "+ Cart" and DA.header:GetHeight() == 86,
            string.format("LIST-061: Narrow header compacts addBtn to '+ Cart' and wraps search (lbl=%s h=%s)",
                tostring(DA.header.addBtn:GetText()), tostring(DA.header:GetHeight())))
        check(DA.compCard and DA.compCard:GetScript("OnMouseWheel") ~= nil,
            "LIST-061: compCard binds OnMouseWheel forwarding")
        if DA.chart24h and DA.chart24h.plot then
            check(DA.chart24h.plot:GetScript("OnMouseWheel") ~= nil, "LIST-061: chart24h.plot binds OnMouseWheel forwarding")
        end
        if DA.chart7d and DA.chart7d.plot then
            check(DA.chart7d.plot:GetScript("OnMouseWheel") ~= nil, "LIST-061: chart7d.plot binds OnMouseWheel forwarding")
        end
        DA.Layout(1200, 760)
        check(DA.header:GetHeight() == 54, "LIST-061: Wide layout restores 54px header height")

        -- AN-073 + LIST-061: allAh.summaryFs reflects filtered rows and barTrack/barFill sync on sort
        if DA.allAhCard and DA.allAhCard.filterBtns and ns.Pricing then
            local origGetAllAh = ns.Pricing.GetAllAuctionHousesForItem
            ns.Pricing.GetAllAuctionHousesForItem = function()
                return {
                    totalHouses = 4, listedHouses = 4, totalQty = 100,
                    lowest = { economy = "PvP-Blackwater", minBuyout = 5000 },
                    highest = { economy = "PvP-Horde", minBuyout = 9000 },
                    rows = {
                        { economy = "Normal-Alliance", faction = "Alliance", listed = true, isHome = true, minBuyout = 7000, marketValue = 7200, qty = 20, diffPct = 0 },
                        { economy = "Normal-Horde", faction = "Horde", listed = true, minBuyout = 8000, marketValue = 8200, qty = 30, diffPct = 14.3 },
                        { economy = "PvP-Horde", faction = "Horde", listed = true, minBuyout = 9000, marketValue = 9200, qty = 40, diffPct = 28.6 },
                        { economy = "PvP-Blackwater", faction = "Blackwater", listed = true, minBuyout = 5000, marketValue = 5100, qty = 10, diffPct = -28.6 },
                    },
                }
            end
            DA.Render({ kind = "recipe", itemID = 13512, name = "Flask of Supreme Power", row = flaskRow }, false)
            DA.allAhCard.filterBtns.faction8:Click("LeftButton")
            local sumFaction = plain(DA.allAhCard.summaryFs:GetText())
            check(sumFaction:find("Listed 3/3", 1, true) ~= nil and sumFaction:find("Total 90 units", 1, true) ~= nil and sumFaction:find("Blackwater", 1, true) == nil,
                "AN-073: Faction filter allAh.summaryFs computes over filtered rows only (got: " .. sumFaction .. ")")
            DA.allAhCard.filterBtns.all:Click("LeftButton")
            local sumAll = plain(DA.allAhCard.summaryFs:GetText())
            check(sumAll:find("Listed 4/4", 1, true) ~= nil and sumAll:find("Total 100 units", 1, true) ~= nil and sumAll:find("Blackwater", 1, true) ~= nil,
                "AN-073: All filter allAh.summaryFs updates to all 4 houses (got: " .. sumAll .. ")")
            local qtyBtn = DA.allAhCard.colBtns and DA.allAhCard.colBtns[5]
            if qtyBtn then qtyBtn:Click("LeftButton") end
            local ahRows = DA.GetState().allAhRows
            local r1 = ahRows and ahRows[1]
            check(r1 and r1.barTrack and r1.barTrack:IsShown() and r1.barFill and r1.barFill:IsShown(),
                "LIST-061: allAh sort syncs barTrack/barFill immediately")
            ns.Pricing.GetAllAuctionHousesForItem = origGetAllAh
        end

        -- LIST-062: macroStrip hides empty fallback and labels fallbackToAll as 'All Realm'
        local origRMM = ns.RealmMarketModel
        ns.RealmMarketModel = {
            GetDeepAnalysisMacroSummary = function()
                return { hasData = true, isFallback = true, lots = 0, idx = 100, vel = 0, mood = 0, mLbl = "Balanced", segKey = "consumables", segLabel = "Consumables", fallbackToAll = false }
            end,
            PlainMoodText = function() return "Balanced" end,
        }
        DA.Render({ kind = "item", itemID = 13512, name = "Flask of Supreme Power" }, false)
        check(DA.macroStrip and not DA.macroStrip:IsShown(),
            "LIST-062: macroStrip hides fabricated 0-lot live fallback")
        ns.RealmMarketModel = {
            GetDeepAnalysisMacroSummary = function()
                return { hasData = true, isFallback = false, lots = 42, idx = 104, vel = 3.5, mood = -0.35, mLbl = "Cheap", segKey = "consumables", segLabel = "Consumables", fallbackToAll = true }
            end,
            PlainMoodText = function() return "Good to Buy" end,
        }
        DA.Render({ kind = "item", itemID = 13512, name = "Flask of Supreme Power" }, false)
        local mTxt = DA.macroStrip and DA.macroStrip.textFs and plain(DA.macroStrip.textFs:GetText()) or ""
        check(DA.macroStrip and DA.macroStrip:IsShown() and mTxt:find("All Realm", 1, true) ~= nil and mTxt:find("Good to Buy", 1, true) ~= nil,
            "LIST-062: macroStrip shows 'All Realm' when fallbackToAll=true and shares PlainMoodText (got: " .. mTxt .. ")")
        ns.RealmMarketModel = origRMM

        -- LIST-062: k1._daAccentKey resets to 'gold' on writ/crate/forged
        local origBuildQL62 = ns.RecipeStats and ns.RecipeStats.BuildQuickLook
        if ns.RecipeStats then
            ns.RecipeStats.BuildQuickLook = function()
                return { kind = "writ", window = "7d", kpis = { { label = "Net Cost", value = 5000, sub = "Test" } }, overviewRows = {}, movers = {} }
            end
            DA.Render({ kind = "writ", row = { name = "Test Writ" } }, false)
            check(DA.kpiCards and DA.kpiCards[1] and DA.kpiCards[1]._daAccentKey == "gold",
                "LIST-062: k1._daAccentKey resets to 'gold' on writ targets")
            ns.RecipeStats.BuildQuickLook = origBuildQL62
        end
    end

    app.setTab("recipes")
    app.panel:Hide()
end

-- Restore globals
C_Timer.After = origAfter
_G.time = origTime

print(string.format("PASS: deep_analysis_ui suite (%d assertions, 0 failures)", assertions))
