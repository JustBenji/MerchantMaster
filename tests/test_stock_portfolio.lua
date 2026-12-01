-- Offline Lua 5.1 verification suite for StockPortfolioModel + UI_StockPortfolio
local ns, _, host = dofile("host_fixture.lua")
local check = host.check
local app = ns.app
local Theme = ns.Theme

if not ns.StockPortfolioModel then
    local chunk = assert(loadfile(host.addonDir .. "StockPortfolioModel.lua"))
    chunk("MerchantMaster", ns)
end
if not ns.StockPortfolioUI then
    local chunk = assert(loadfile(host.addonDir .. "UI_StockPortfolio.lua"))
    chunk("MerchantMaster", ns)
end

local M = ns.StockPortfolioModel
local SP = ns.StockPortfolioUI

local function approx(a, b, eps)
    return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (eps or 0.01)
end

-- Isolate SavedVariables & helper mocks for deterministic tests
local prevDB = _G.MerchantMasterDB
_G.MerchantMasterDB = { activeEconomy = "Normal-Horde", watchlist = {} }

local Store = ns.Analytics and ns.Analytics.Store
local Model = ns.Analytics and ns.Analytics.Model
local Inv = ns.Analytics and ns.Analytics.Inventory
local prevBasis = Store and Store.Basis
local prevModelCompute = Model and Model.Compute
local prevInvBreakdown = Inv and Inv.GetItemBreakdown
local prevInvAll = Inv and Inv.GetAllItems
local prevGetEffPrice = ns.GetEffectivePrice
local prevCanonPrice = ns.GetCanonicalItemPrice
local prevTrend24 = ns.MarketScan and ns.MarketScan.GetItemTrend24h
local prevHeat24 = ns.Pricing and ns.Pricing.GetItemHeatStrip24h
local prevSnap7d = ns.Pricing and ns.Pricing.GetItemSnapshotHist7d
local prevTime = _G.time

local FIXED_NOW = 1796083200
local FIXED_DAY = math.floor(FIXED_NOW / 86400)
local FIXED_HOUR = math.floor(FIXED_NOW / 3600)
_G.time = function() return FIXED_NOW end

-- 1. Pure Math: ComputeBreakEven with 5% AH Fee vs Gross
check(M.ComputeBreakEven(10000, true) == 10527,
    "5% AH cut break-even for 1g (10000c) is ceil(10000/0.95) = 10527c")
check(math.floor(10527 * 0.95) >= 10000,
    "Selling at 5%-cut break-even nets at least full GAK (no 1c rounding loss)")
check(M.ComputeBreakEven(10000, false) == 10000,
    "Gross break-even equals GAK when 5% fee toggle is OFF")
check(M.ComputeBreakEven(nil, true) == nil and M.ComputeBreakEven(0, true) == nil and M.ComputeBreakEven(-50, true) == nil,
    "Invalid or non-positive GAK returns nil break-even")

-- 2. ParseCopperInput
check(M.ParseCopperInput("12g 50s") == 125000, "Parses '12g 50s' -> 125000c")
check(M.ParseCopperInput("12.5g") == 125000, "Parses '12.5g' -> 125000c")
check(M.ParseCopperInput("50s 25c") == 5025, "Parses '50s 25c' -> 5025c")
check(M.ParseCopperInput("15000") == 15000, "Parses raw integer '15000' -> 15000c")
check(M.ParseCopperInput("-10g") == nil and M.ParseCopperInput("abc") == nil and M.ParseCopperInput("") == nil,
    "Rejects negative/invalid/empty GAK inputs")
check(M.ParseCopperInput(".g 5s") == nil and M.ParseCopperInput("1g 2g") == nil and M.ParseCopperInput("0.4") == nil,
    "Rejects malformed unit tokens, duplicate units, and sub-1c copper")
M.SetManualGAK(98765, "invalid_gak", "Normal-Horde")
check(M.GetStore("Normal-Horde").tracked[98765] == nil,
    "SetManualGAK ignores invalid copper without creating a tracked entry")
local prevSecret = _G.issecretvalue
_G.issecretvalue = function(v) return v == "SECRET_GAK" end
check(M.ParseCopperInput("SECRET_GAK") == nil, "Rejects secret input in ParseCopperInput")
_G.issecretvalue = prevSecret

-- 3. ResolveGAK Precedence: manual > Store.Basis > smartAvgBuy > avgBuy > nil
if Store then
    Store.Basis = function(_, id)
        if id == 13444 then return 10, 12000 end
        if id == 13448 then return 0, 9999 end -- qty==0 ledger basis must NOT override GAK
        return 0, 0
    end
end
local statsCache = {
    [13444] = { itemID = 13444, smartAvgBuy = 11000, avgBuy = 10500 },
    [13445] = { itemID = 13445, smartAvgBuy = 8500, avgBuy = 8000 },
    [13446] = { itemID = 13446, smartAvgBuy = nil, avgBuy = 4200 },
    [13448] = { itemID = 13448, smartAvgBuy = nil, avgBuy = nil },
}
do
    local g1, s1 = M.ResolveGAK(13444, "Normal-Horde", { manualGAK = 15000 }, statsCache)
    check(g1 == 15000 and s1 == "manual", "Manual GAK override beats ledger basis")
    local g2, s2 = M.ResolveGAK(13444, "Normal-Horde", {}, statsCache)
    check(g2 == 12000 and s2 == "ledger", "Ledger Store.Basis beats smartAvgBuy")
    local g3, s3 = M.ResolveGAK(13445, "Normal-Horde", {}, statsCache)
    check(g3 == 8500 and s3 == "smart_avg", "smartAvgBuy used when Store.Basis is 0")
    local g4, s4 = M.ResolveGAK(13446, "Normal-Horde", {}, statsCache)
    check(g4 == 4200 and s4 == "avg_buy", "avgBuy fallback when smartAvgBuy absent")
    local gZero, sZero = M.ResolveGAK(13448, "Normal-Horde", {}, statsCache)
    check(gZero == nil and sZero == "none", "Zero-qty Store.Basis with no cache stats stays nil/'none'")
    local g5, s5 = M.ResolveGAK(99999, "Normal-Horde", {}, statsCache)
    check(g5 == nil and s5 == "none", "Unknown GAK stays nil/'none' (never fabricated 0)")
    local gSub, sSub = M.ResolveGAK(99999, "Normal-Horde", { manualGAK = 0.4 }, statsCache)
    check(gSub == nil and sSub == "none", "Sub-1c manualGAK override rejected cleanly")
end

-- 4. ComputePositionMetrics (Net 5% AH cut vs Gross, Unrealized P/L & 24h Day Delta)
do
    local pm = M.ComputePositionMetrics({
        qty = 20,
        ahUnit = 20000,     -- 2g live AH
        gak = 10000,        -- 1g avg buy -> breakEvenAH = 10527 (1g 05s 27c)
        gakSource = "ledger",
        startUnit24h = 18000, -- 1g 80s 24h ago
        applyAHCut = true,
    })
    check(pm.grossValue == 400000, "Gross value = 20 * 20000 = 400000c (40g)")
    check(pm.netValue == 380000, "Net value after 5% AH cut = 380000c (38g)")
    check(pm.ahFeeTotal == 20000, "AH fee = 20000c (2g)")
    check(pm.breakEvenAH == 10527, "Break-even AH = 10527c")
    check(pm.investedCost == 200000, "Invested cost = 20 * 10000 = 200000c (20g)")
    check(pm.totalPL == 180000 and approx(pm.totalPLPct, 90.0), "Total P/L = +18g (+90.0%) after 5% AH cut")
    check(pm.dayDelta == 38000 and approx(pm.dayDeltaPct, 11.11, 0.02),
        "24h day delta = +3g 80s (+11.11%) on net basis")
    check(pm.isOpen == true, "Positive qty marks position as open")

    local closed = M.ComputePositionMetrics({ qty = 0, ahUnit = 20000, gak = 10000, applyAHCut = true })
    check(closed.isOpen == false and closed.netValue == 0 and closed.totalPL == nil,
        "Zero-qty position marked closed cleanly")
end

-- 5. Full BuildSnapshot + Chart Series Reconstruction (ahDaily + ahHistory + Missing GAK Subset Alignment)
-- Items:
--   13444 (Major Healing Potion): qty=10, AH=20000, 24h start=18000, ledger GAK=12000
--   4289  (Salt):                 qty=100, AH=500, 24h start=500, NO GAK (un-costed!)
--   13446 (Closed item):          qty=0,   AH=1000, avgBuy=4200 (should appear only in Closed/All)
local lastModelOpts = nil
if Model then
    Model.Compute = function(viewName, opts)
        lastModelOpts = opts
        if viewName == "items" then
            return { rows = { statsCache[13444], statsCache[13446] } }
        end
        return {}
    end
end
if Inv then
    Inv.GetItemBreakdown = function(id)
        if id == 13444 then return { total = 10, bags = 4, bank = 3, mail = 1, inTransit = 0, ah = 2, gear = 0, guild = 0 } end
        if id == 4289  then return { total = 100, bags = 100, bank = 0, mail = 0, inTransit = 0, ah = 0, gear = 0, guild = 0 } end
        return { total = 0, bags = 0, bank = 0, mail = 0, inTransit = 0, ah = 0, gear = 0, guild = 0 }
    end
    Inv.GetAllItems = function()
        return {
            { itemID = 13444, name = "Major Healing Potion", total = 10, bags = 4, bank = 3, mail = 1, ah = 2 },
            { itemID = 4289,  name = "Salt",                 total = 100, bags = 100 },
            { itemID = 7077,  name = "Heart of Fire",        total = 5, bags = 5 },
        }
    end
end
ns.GetCanonicalItemPrice = function(id)
    if id == 13444 then return { price = 20000, listed = 14, source = "live", isAbsent = false } end
    if id == 4289  then return { price = 500,   listed = 40, source = "live", isAbsent = false } end
    if id == 7077  then return { price = 5000,  listed = 8,  source = "live", isAbsent = false } end
    if id == 13446 then return { price = 1000,  listed = 2,  source = "live", isAbsent = false } end
    return { price = nil, listed = 0, isAbsent = true }
end
ns.GetEffectivePrice = nil
if ns.MarketScan then
    ns.MarketScan.GetItemTrend24h = function(id)
        if id == 13444 then return { currentPrice = 20000, startPrice24h = 18000, hoursCollected = 6, trendPct = 11.11 } end
        if id == 4289  then return { currentPrice = 500,   startPrice24h = 500,   hoursCollected = 6, trendPct = 0 } end
        return nil
    end
end

MerchantMasterDB.ahDaily = {
    ["Normal-Horde"] = {
        [13444] = {
            { d = FIXED_DAY - 10, lastP = 14000 },
            { d = FIXED_DAY - 4,  lastP = 17000 },
            { d = FIXED_DAY - 1,  lastP = 18000 },
            { d = FIXED_DAY,      lastP = 20000 },
        },
        [4289] = {
            { d = FIXED_DAY - 6, lastP = 400 },
            { d = FIXED_DAY,     lastP = 500 },
        },
    },
}
MerchantMasterDB.ahHistory = {
    ["Normal-Horde"] = {
        [13444] = {
            { t = (FIXED_HOUR - 20) * 3600, p = 18000, q = 10 },
            { t = (FIXED_HOUR - 5) * 3600,  p = 19000, q = 12 },
            { t = FIXED_HOUR * 3600,        p = 20000, q = 14 },
        },
    },
}
MerchantMasterDB.watchlist = {
    version = 1,
    items = { ["item:7077"] = { itemID = 7077, name = "Heart of Fire" } },
}

M.SetTracked(13444, true, "Normal-Horde")
M.SetTracked(4289, true, "Normal-Horde")
M.SetTracked(13446, true, "Normal-Horde")
check(M.GetTrackedCount("Normal-Horde") == 3, "Tracks 3 configured items in Stock Portfolio")

do
    local snap = M.BuildSnapshot({ econKey = "Normal-Horde", timeframe = "7d", applyAHCut = true, now = FIXED_NOW })
    local sum = snap.summary
    check(lastModelOpts ~= nil and lastModelOpts.knownCostOnly == false,
        "Model.Compute called with knownCostOnly=false so ledger fallback stays populated")
    -- Total open market value (net 5%): (10 * 20000 * 0.95 = 190000) + (100 * 500 * 0.95 = 47500) = 237500
    check(sum.totalValue == 237500, "Total Stock Value includes all open holdings after 5% AH fee (237500c), got " .. tostring(sum.totalValue))
    -- P/L must compare ONLY GAK-costed open item (13444: net 190000 vs cost 120000 = +70000, +58.33%)
    check(sum.totalInvestedCost == 120000 and sum.pricedWithGAKValue == 190000,
        "Missing-GAK item (Salt) excluded from cost-basis numerator/denominator")
    check(sum.totalPL == 70000 and approx(sum.totalPLPct, 58.33, 0.02),
        "Total P/L stays mathematically pure (+70000c, +58.33%), got " .. tostring(sum.totalPL))
    check(sum.openCount == 2 and sum.closedCount == 1 and sum.missingGAKCount == 1,
        "Summary counts 2 Open, 1 Closed, 1 Missing GAK")
    -- Chart 7d prior-to-window carry-forward + forward-fill + live pin
    -- Day 1 (FIXED_DAY - 6): item 13444 carries 14000 (from FIXED_DAY - 10) * 10 * 0.95 = 133000 + Salt 400 * 100 * 0.95 = 38000 => 171000
    check(snap.chart and #snap.chart.points == 7, "7d chart builds 7 daily points, got " .. tostring(snap.chart and #snap.chart.points))
    check(snap.chart.points[1].value == 171000,
        "Day 1 carries prior-to-window price (14000c) cleanly instead of back-filling newer price, got " .. tostring(snap.chart.points[1].value))
    check(snap.chart.returnBasisMode == "gak", "Uses GAK basis mode when GAK cost > 0")
    check(approx(snap.chart.headlineReturnPct, 58.33, 0.02), "7d chart headline Return % matches GAK ROI (+58.33%)")
    check(snap.chart.points[7].value == 237500, "Final 7d chart point pinned exactly to live portfolio value")

    local snapGrossOpt = M.BuildSnapshot({ econKey = "Normal-Horde", timeframe = "7d", applyAHCut = false, now = FIXED_NOW })
    check(snapGrossOpt.summary.totalValue == 250000,
        "Explicit applyAHCut=false option overrides store applyAHCut=true cleanly")

    local snap24 = M.BuildSnapshot({ econKey = "Normal-Horde", timeframe = "24h", applyAHCut = true, now = FIXED_NOW })
    check(snap24.chart and #snap24.chart.points == 24, "24h chart builds 24 hourly points")
    local snap30 = M.BuildSnapshot({ econKey = "Normal-Horde", timeframe = "30d", applyAHCut = true, now = FIXED_NOW })
    check(snap30.chart and #snap30.chart.points == 30, "30d chart builds 30 daily points")

    -- Filter & sort
    local openOnly = M.FilterAndSortRows(snap.rows, { statusFilter = "open", sortCol = "value", sortAsc = false })
    check(#openOnly == 2 and openOnly[1].itemID == 13444, "Open filter returns 2 items sorted highest Stock Value first")
    local closedOnly = M.FilterAndSortRows(snap.rows, { statusFilter = "closed" })
    check(#closedOnly == 1 and closedOnly[1].itemID == 13446, "Closed filter returns 1 zero-qty item")
    local searched = M.FilterAndSortRows(snap.rows, { statusFilter = "open", search = "major pot" })
    check(#searched == 1 and searched[1].itemID == 13444, "Multi-token search 'major pot' finds Major Healing Potion")

    -- Candidate picker
    local candsPort = M.BuildPortfolioCandidates({ econKey = "Normal-Horde", scope = "portfolio" })
    check(#candsPort == 4, "Portfolio candidates includes owned + tracked items (4)")
    local candsWl = M.BuildPortfolioCandidates({ econKey = "Normal-Horde", scope = "watchlist" })
    check(#candsWl == 1 and candsWl[1].itemID == 7077, "Watchlist candidates tab surfaces Watchlist items")
end

-- 6. Full Host UI Integration & All 6 Theme Skins
if not app.panel:IsShown() then app.togglePanel("stock_portfolio") else app.setTab("stock_portfolio") end
check(app.activeTab == "stock_portfolio" and app.ui.stockPortfolioView and app.ui.stockPortfolioView:IsShown(),
    "Sidebar/API tab 'stock_portfolio' shows UI_StockPortfolio view")

local qStrId = M.ResolveInventoryBreakdown(55555, "Normal-Horde", { ["55555"] = 17 })
local qStrName = M.ResolveInventoryBreakdown(55556, "Normal-Horde", { ["Test Ore"] = 19 }, "Test Ore")
check(qStrId == 17 and qStrName == 19,
    "ResolveInventoryBreakdown resolves both string-ID and item-name counts")

local view = app.ui.stockPortfolioView
SP.Refresh({ econInfo = { effectiveKey = "Normal-Horde" }, counts = {} })
check(view.holdingsCard and view.holdingsCard.rows[1]:IsShown() and view.holdingsCard.rows[2]:IsShown(),
    "Stock Portfolio displays both open holdings rows")
check(view.holdingsCard.rows[1].gakBot:GetText():find("BE:", 1, true) ~= nil,
    "Holding row displays GAK and 5% AH fee Break-Even")

-- Switch chart Value / Return% modes & timeframes
view.chartCard.modeBtns.value:Click("LeftButton")
check(M.GetStore("Normal-Horde").chartMode == "value", "Clicking Value pill switches chartMode='value'")
view.chartCard.modeBtns["return"]:Click("LeftButton")
check(M.GetStore("Normal-Horde").chartMode == "return", "Clicking Return % pill switches chartMode='return'")
view.chartCard.tfBtns["30d"]:Click("LeftButton")
check(M.GetStore("Normal-Horde").timeframe == "30d" and #view._snapshot.chart.points == 30,
    "Clicking 30D pill refreshes chart to 30 points")

-- Status filter Closed & 5% AH Fee toggle
view.holdingsCard.statusBtns.closed:Click("LeftButton")
check(M.GetStore("Normal-Horde").statusFilter == "closed" and #(view._filteredRows or {}) == 1,
    "Clicking Closed pill shows 1 closed position")
view.holdingsCard.resetBtn:Click("LeftButton")
check(M.GetStore("Normal-Horde").statusFilter == "open" and M.GetStore("Normal-Horde").sortCol == "value",
    "Reset button restores Open status filter and default value sort")

view.heroCard.feePill:Click("LeftButton")
check(M.GetStore("Normal-Horde").applyAHCut == false and view._snapshot.summary.totalValue == 250000,
    "Toggling 5% AH Fee OFF switches totalValue to gross 250000c")
view.heroCard.feePill:Click("LeftButton")
check(M.GetStore("Normal-Horde").applyAHCut == true and view._snapshot.summary.totalValue == 237500,
    "Toggling 5% AH Fee back ON restores net 237500c")

-- Picker modal: open, add Heart of Fire (7077) live, close
view.heroCard.selectBtn:Click("LeftButton")
check(view.pickerModal and view.pickerModal:IsShown(), "Clicking '+ Select Stocks' opens pickerModal")
view.pickerModal.scopeBtns.watchlist:Click("LeftButton")
check(view.pickerModal.rows[1]:IsShown() and view.pickerModal.rows[1]._cand.itemID == 7077,
    "Picker Watchlist tab shows Heart of Fire")
view.pickerModal.searchBox:SetText("fire")
check(view.pickerModal.searchClear:IsShown(), "Picker searchClear button reveals when search non-empty")
view.pickerModal.searchClear:Click("LeftButton")
check((view._pickerSearch or "") == "" and not view.pickerModal.searchClear:IsShown(),
    "Picker searchClear clears query and hides clear button")
view.pickerModal.rows[1]:Click("LeftButton")
check(M.IsTracked(7077, "Normal-Horde") and #view._snapshot.rows == 4,
    "Clicking picker row immediately tracks Heart of Fire and updates Portfolio live")
local escHandler = view.pickerModal:GetScript("OnKeyDown")
check(escHandler ~= nil, "Picker modal binds OnKeyDown Escape handler")
if escHandler then
    escHandler(view.pickerModal, "ESCAPE")
    check(not view.pickerModal:IsShown() and app.panel:IsShown(),
        "Pressing Escape on pickerModal closes modal without hiding main panel")
end
view.heroCard.selectBtn:Click("LeftButton")
view.pickerModal.doneBtn:Click("LeftButton")
check(not view.pickerModal:IsShown(), "Done button closes pickerModal")

-- Edit GAK modal: set manual GAK '15g' on Salt (4289) -> Break-Even 157895c, then reset via Use Auto
local saltRow = nil
for _, r in ipairs(view._snapshot.rows) do if r.itemID == 4289 then saltRow = r; break end end
check(saltRow ~= nil, "Salt row present before GAK edit")
view._openGakModal(saltRow)
check(view.gakModal and view.gakModal:IsShown(), "Opening Edit GAK modal shows gakModal")
view.gakModal.input:SetText("15g")
check(view.gakModal.previewFs:GetText():find("Break%-Even") ~= nil, "GAK modal previews Break-Even live")
view.gakModal.saveBtn:Click("LeftButton")
check(not view.gakModal:IsShown(), "Save GAK closes modal")
local saltAfter = nil
for _, r in ipairs(view._snapshot.rows) do if r.itemID == 4289 then saltAfter = r; break end end
check(saltAfter and saltAfter.gak == 150000 and saltAfter.gakSource == "manual" and saltAfter.breakEvenAH == 157895,
    "Saved manual GAK 15g sets breakEvenAH = ceil(150000/0.95) = 157895c")

view._openGakModal(saltAfter)
view.gakModal.autoBtn:Click("LeftButton")
check(M.GetStore("Normal-Horde").tracked[4289].manualGAK == nil, "Use Auto clears manual GAK override")

-- Leaving Stock Portfolio closes open modals automatically
view.heroCard.selectBtn:Click("LeftButton")
check(view.pickerModal:IsShown(), "Picker reopens before tab switch")
app.setTab("watchlist")
check(not view.pickerModal:IsShown(), "Switching away from Stock Portfolio closes pickerModal cleanly")
app.setTab("stock_portfolio")

-- Slash commands /mm stocks & /mm stockportfolio (while /mm portfolio preserves wealth portfolio)
app.setTab("dashboard")
_G.SlashCmdList.MERCHANTMASTER("stocks")
check(app.activeTab == "stock_portfolio", "'/mm stocks' opens Stock Portfolio tab")
app.setTab("dashboard")
_G.SlashCmdList.MERCHANTMASTER("stockportfolio")
check(app.activeTab == "stock_portfolio", "'/mm stockportfolio' opens Stock Portfolio tab")

-- All 6 Theme skins repaint without error
if Theme and Theme.ApplySkin and Theme.SKINS then
    for _, skin in ipairs(Theme.SKINS) do
        Theme.ApplySkin(skin.key or skin)
    end
    Theme.ApplySkin("goblin")
end

-- Restore globals cleanly
_G.MerchantMasterDB = prevDB
if Store and prevBasis then Store.Basis = prevBasis end
if Model and prevModelCompute then Model.Compute = prevModelCompute end
if Inv then
    Inv.GetItemBreakdown = prevInvBreakdown
    Inv.GetAllItems = prevInvAll
end
ns.GetEffectivePrice = prevGetEffPrice
ns.GetCanonicalItemPrice = prevCanonPrice
if ns.MarketScan then ns.MarketScan.GetItemTrend24h = prevTrend24 end
if ns.Pricing then
    ns.Pricing.GetItemHeatStrip24h = prevHeat24
    ns.Pricing.GetItemSnapshotHist7d = prevSnap7d
end
_G.time = prevTime

print("PASS: test_stock_portfolio (" .. tostring(host.checks or "ok") .. ")")
