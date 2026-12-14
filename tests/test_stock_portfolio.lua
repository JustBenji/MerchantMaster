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
    check(snap.chart.returnBasisMode == "twr", "7d Rendement uses TWR basis starting at 0%")
    check(approx(snap.chart.points[1].returnPct, 0, 0.001), "7d TWR Rendement starts cleanly at 0%")
    check(snap.chart.headlineValue == 237500, "Final Portfolio Value pinned exactly to live portfolio value")

    local snapAll = M.BuildSnapshot({ econKey = "Normal-Horde", timeframe = "all", applyAHCut = true, now = FIXED_NOW })
    check(snapAll.chart.returnBasisMode == "gak" and approx(snapAll.chart.headlineReturnPct, 58.33, 0.02),
        "ALL chart uses GAK ROI (+58.33%)")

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
    local candsPort = M.FilterCandidates(M.BuildRawCandidates({ econKey = "Normal-Horde", scope = "portfolio" }), {})
    check(#candsPort == 4, "Portfolio candidates includes owned + tracked items (4)")
    local candsWl = M.FilterCandidates(M.BuildRawCandidates({ econKey = "Normal-Horde", scope = "watchlist" }), {})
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
check(view.holdingsCard.rows[1].gakBot:GetText():find("Avg Cost: ", 1, true) ~= nil
    and view.holdingsCard.rows[1].gakBot:GetText():find("BE", 1, true) == nil
    and view.holdingsCard.rows[1].gakBot:GetText():find("GAK", 1, true) == nil,
    "Holding row displays English Avg Cost without GAK/BE text")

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
local prevPreview = view.gakModal.previewFs:GetText()
check(prevPreview:find("Avg Cost:", 1, true) ~= nil and prevPreview:find("Break%-Even") == nil and prevPreview:find("BE") == nil and prevPreview:find("GAK") == nil,
    "Avg Cost modal previews pure Avg Cost + Net P/L/ea without Break-Even/GAK text, got " .. tostring(prevPreview))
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

-- 7. Two-Column Split Layout Geometry (>=700px Split vs <700px Stacked)
do
    SP.Layout(960, 640)
    check(view._layoutMode == "split", "960x640 viewport uses two-column split layout")
    check(view._leftColW >= 390 and view._rightColW >= 320,
        "Split columns honor min widths (left>=390, right>=320), got " .. tostring(view._leftColW) .. "/" .. tostring(view._rightColW))
    check(math.abs(view._leftColW / 950 - 0.55) <= 0.02, "Left column takes ~55% of split width")
    check(view.heroCard:GetWidth() == view._leftColW and view.chartCard:GetWidth() == view._leftColW and view.insightCard:GetWidth() == view._leftColW,
        "Left stack cards share exact left column width")
    check(view.holdingsCard:GetWidth() == view._rightColW and view.holdingsCard:GetHeight() == 640,
        "Right holdings card occupies right column at full viewport height")
    check(view.insightCard:GetHeight() >= 132 and view.insightCard:GetHeight() <= 150,
        "Secondary insightCard height is compact (~136-144px)")
    local hp1 = view.holdingsCard:GetPoint(1)
    check(hp1 == "TOPRIGHT", "Holdings card anchored TOPRIGHT in split mode")

    -- Narrow breakpoint (<700px) stacks Left cleanly above Right
    SP.Layout(620, 680)
    check(view._layoutMode == "stacked", "620x680 viewport (<700px) switches to stacked layout")
    check(view.heroCard:GetWidth() == 620 and view.chartCard:GetWidth() == 620 and view.insightCard:GetWidth() == 620 and view.holdingsCard:GetWidth() == 620,
        "Stacked mode stretches all 4 cards to full 620px width")
    local stackedHoldPt, stackedHoldRel = view.holdingsCard:GetPoint(1)
    check(stackedHoldPt == "TOPLEFT" and stackedHoldRel == view.insightCard,
        "Stacked mode anchors holdingsCard directly below insightCard")

    -- Restore wide split layout for remaining UI tests
    SP.Layout(960, 640)
end

-- 8. Morning Brief Total Wealth-Grade Chart Glow, Gradient Strips, Nice-Ticks & Halo Hover
do
    local plot = view.chartCard.plot
    check(#plot.fillStrips == 240, "Chart pre-allocates 240 vertical gradient area strips")
    check(#plot.glowSegs >= 200 and #plot.curveSegs >= 200, "Chart pre-allocates dual-layer glow + core line segment pools")

    -- Verify SetColorTexture(1,1,1,1) is called BEFORE SetGradient on vertical area strips
    local prevCreateColor = _G.CreateColor
    _G.CreateColor = function(r, g, b, a) return { r = r, g = g, b = b, a = a } end
    local gradCalls = 0
    local whiteBeforeGrad = true
    local gradTopAlphas = {}
    local gradBotAlphas = {}
    for i = 1, 20 do
        local st = plot.fillStrips[i]
        local origSetCol = st.SetColorTexture
        st.SetColorTexture = function(self, r, g, b, a)
            self._lastColorSeq = { r, g, b, a }
            return origSetCol(self, r, g, b, a)
        end
        st.SetGradient = function(self, orient, botC, topC)
            gradCalls = gradCalls + 1
            local lc = self._lastColorSeq
            if not (lc and lc[1] == 1 and lc[2] == 1 and lc[3] == 1 and lc[4] == 1) then
                whiteBeforeGrad = false
            end
            if orient == "VERTICAL" and botC and topC then
                gradBotAlphas[#gradBotAlphas + 1] = botC.a
                gradTopAlphas[#gradTopAlphas + 1] = topC.a
            end
        end
    end

    -- Force dark mode repaint and check glow/core/gradient specs
    if MerchantMasterAPI and MerchantMasterAPI.SetSkin then MerchantMasterAPI.SetSkin("goblin") end
    view.chartCard.tfBtns["7d"]:Click("LeftButton")
    view.chartCard.modeBtns["return"]:Click("LeftButton")

    local shownGlow, shownCore, shownStrips, shownGrid = 0, 0, 0, 0
    local glowOk, coreOk = true, true
    local expectedTex = SP.LINE_SOFT_TEX
    for _, seg in ipairs(plot.glowSegs) do
        if seg:IsShown() then
            shownGlow = shownGlow + 1
            if seg._thickness ~= 5.8 or seg._texture ~= expectedTex or not approx(seg._vertexColor and seg._vertexColor[4], 0.15, 0.01) then
                glowOk = false
            end
        end
    end
    for _, seg in ipairs(plot.curveSegs) do
        if seg:IsShown() then
            shownCore = shownCore + 1
            if seg._thickness ~= 2.5 or seg._texture ~= expectedTex then
                coreOk = false
            end
        end
    end
    for _, st in ipairs(plot.fillStrips) do
        if st:IsShown() then shownStrips = shownStrips + 1 end
    end
    for _, gl in ipairs(plot.gridLines) do
        if gl:IsShown() then shownGrid = shownGrid + 1 end
    end
    check(shownGlow > 0 and shownGlow == shownCore and glowOk and coreOk,
        "Dual-layer smooth lines render 5.8px dark glow (0.15) under 2.5px core with Assets\\apple\\line_soft.tga")
    check(shownStrips > 0 and gradCalls > 0 and whiteBeforeGrad,
        "Vertical gradient area strips call SetColorTexture(1,1,1,1) BEFORE SetGradient per sub-segment")
    check(gradBotAlphas[1] ~= nil and approx(gradBotAlphas[1], 0.01, 0.005) and approx(gradTopAlphas[1], 0.22, 0.005),
        "Dark-mode vertical gradient uses bottom alpha 0.01 and top alpha 0.22")
    check(shownGrid >= 3 and shownGrid <= 4,
        "Nice-tick Y-axis renders 3-4 crisp horizontal gridlines, got " .. tostring(shownGrid))

    -- Test light mode glowAlpha = 0.10 and areaTopAlpha = 0.15
    if MerchantMasterAPI and MerchantMasterAPI.SetSkin and Theme and Theme.SetMode then
        MerchantMasterAPI.SetSkin("standard")
        Theme.SetMode("light")
        gradTopAlphas = {}
        SP._Render.paintChart(view)
        local lightGlowA = plot.glowSegs[1] and plot.glowSegs[1]._vertexColor and plot.glowSegs[1]._vertexColor[4]
        check(approx(lightGlowA, 0.10, 0.01), "Light-mode outer glow alpha switches to 0.10, got " .. tostring(lightGlowA))
        check(gradTopAlphas[1] ~= nil and approx(gradTopAlphas[1], 0.15, 0.01),
            "Light-mode area top alpha switches to 0.15, got " .. tostring(gradTopAlphas[1]))
        Theme.SetMode("dark")
        MerchantMasterAPI.SetSkin("goblin")
    end

    -- Cleanup temporary gradient spies
    for i = 1, 20 do
        plot.fillStrips[i].SetGradient = nil
    end
    _G.CreateColor = prevCreateColor

    -- Hover haloed crosshair dot + pill + hide cleanup
    local hit1 = plot.hits[1]
    check(hit1 and hit1:IsShown() and type(hit1:GetScript("OnEnter")) == "function", "Chart hover strip is active")
    hit1:GetScript("OnEnter")(hit1)
    check(plot.hoverLine:IsShown() and plot.hoverHalo:IsShown() and plot.hoverRing:IsShown() and plot.hoverDot:IsShown() and plot.hoverPillBg:IsShown(),
        "Chart hover displays crosshair line, halo, ring, core dot, and floating readout pill")
    hit1:GetScript("OnLeave")(hit1)
    check(not plot.hoverLine:IsShown() and not plot.hoverHalo:IsShown() and not plot.hoverDot:IsShown(),
        "Chart hover leave hides crosshair and haloed dot cleanly")
end

-- 9. BuildItemFocusSeries, Allocation Insights & Zero-Snapshot Row Focus Click
do
    local targetRow = nil
    for _, r in ipairs(view._snapshot.rows) do
        if r.itemID == 13444 then targetRow = r; break end
    end
    check(targetRow ~= nil, "Major Healing Potion row available for focus test")

    local fs7 = M.BuildItemFocusSeries(targetRow, "Normal-Horde", "7d", true, FIXED_NOW)
    check(#fs7.points == 7 and fs7.currentPrice == 20000 and fs7.netCurrentPrice == 19000 and fs7.breakEvenAH == 12632,
        "BuildItemFocusSeries 7d computes 7 daily prices + netCurrentPrice (19000c) + pure breakEvenAH math (12632c)")
    check(fs7.vsBreakEven == (20000 - 12632) and approx(fs7.vsBreakEvenPct, ((20000 - 12632) / 12632) * 100, 0.05),
        "BuildItemFocusSeries computes exact spread & % vs Break-Even AH math")
    check(fs7.vsGak == (19000 - 12000) and approx(fs7.vsGakPct, ((19000 - 12000) / 12000) * 100, 0.05) and fs7.refThreshold == 12000,
        "BuildItemFocusSeries computes net vsGak (+7000c, +58.3%) and anchors refThreshold to GAK (12000c)")
    local fs24 = M.BuildItemFocusSeries(targetRow, "Normal-Horde", "24h", true, FIXED_NOW)
    check(#fs24.points == 24 and fs24.currentPrice == 20000, "BuildItemFocusSeries 24h builds 24 hourly price points")

    -- Default insightCard shows Portfolio Allocation & Top Movers
    check(view.insightCard.overviewPane:IsShown() and not view.insightCard.focusPane:IsShown(),
        "Default insightCard displays Portfolio Allocation & Top Movers")
    check(view.insightCard.allocSegs[1]:IsShown() and view.insightCard.allocSegs[2]:IsShown(),
        "Allocation stacked bar renders color-coded segments for open holdings")

    -- Clicking a right-hand holdings row focuses insightCard WITHOUT calling BuildSnapshot or AM.Compute
    local snapCalls = 0
    local origBuildSnap = M.BuildSnapshot
    M.BuildSnapshot = function(...)
        snapCalls = snapCalls + 1
        return origBuildSnap(...)
    end
    local amCallsOnFocus = 0
    local origModelComp = Model and Model.Compute
    if Model then
        Model.Compute = function(...)
            amCallsOnFocus = amCallsOnFocus + 1
            return origModelComp(...)
        end
    end

    view.holdingsCard.rows[1]:Click("LeftButton")
    check(snapCalls == 0 and amCallsOnFocus == 0,
        "Clicking holding row focuses insightCard with 0 BuildSnapshot and 0 AM.Compute calls")
    check(view._selectedItemID == view.holdingsCard.rows[1]._row.itemID,
        "Row click sets view._selectedItemID to clicked holding")
    check(view.insightCard.focusPane:IsShown() and not view.insightCard.overviewPane:IsShown(),
        "Row click switches insightCard to Selected Stock Focus pane")
    check(view.holdingsCard.rows[1].activeEdges[1]:IsShown(),
        "Focused holding row displays Baron gold active border")
    check(view.insightCard.focusPlot.beLine:IsShown() and view.insightCard.focusPlot.glowSegs[1]:IsShown(),
        "Selected Stock Focus renders glowing smooth curve and horizontal Break-Even AH reference line")

    -- Switch focus timeframe 7D -> 24H without BuildSnapshot
    view.insightCard.focusTfBtns["24h"]:Click("LeftButton")
    check(snapCalls == 0 and view._focusSeries and #view._focusSeries.points == 24,
        "Focus 24H toggle updates individual item curve to 24h with 0 BuildSnapshot calls")

    -- Click Overview quick button returns cleanly to Portfolio Allocation & Top Movers
    view.insightCard.btnOverview:Click("LeftButton")
    check(view._selectedItemID == nil and view.insightCard.overviewPane:IsShown() and not view.insightCard.focusPane:IsShown(),
        "Overview quick button clears selection and restores Portfolio Allocation & Top Movers")
    check(not view.holdingsCard.rows[1].activeEdges[1]:IsShown(),
        "Clearing focus hides Baron gold active border on holdings row")

    M.BuildSnapshot = origBuildSnap
    if Model and origModelComp then Model.Compute = origModelComp end
end

-- 10. Memoized itemStatsCache + Zero-Rescan Picker Cache + Compact Sort Cycle
do
    local amCalls = 0
    local origComp = Model and Model.Compute
    if Model then
        Model.Compute = function(viewName, opts)
            if viewName == "items" then amCalls = amCalls + 1 end
            return origComp(viewName, opts)
        end
    end

    -- Cache is already warm for Normal-Horde; toggles/timeframes must NOT call AM.Compute("items")
    view.chartCard.tfBtns["14d"]:Click("LeftButton")
    view.chartCard.tfBtns["7d"]:Click("LeftButton")
    view.heroCard.feePill:Click("LeftButton")
    view.heroCard.feePill:Click("LeftButton")
    view.holdingsCard.sortBtn:Click("LeftButton")
    view.holdingsCard.sortDirBtn:Click("LeftButton")
    view.holdingsCard.resetBtn:Click("LeftButton")
    check(amCalls == 0,
        "Timeframes, 5% AH fee toggle, sort cycle, and reset incur 0 AM.Compute('items') calls when memoized, got " .. tostring(amCalls))

    -- M.Invalidate() clears M._statsCache so next refresh recomputes once
    M.Invalidate("Normal-Horde")
    check(M._statsCache["Normal-Horde"] == nil, "M.Invalidate('Normal-Horde') clears memoized itemStatsCache")
    SP.Refresh({ econInfo = { effectiveKey = "Normal-Horde" }, counts = {} })
    check(amCalls == 1 and type(M._statsCache["Normal-Horde"]) == "table",
        "Refresh after M.Invalidate recomputes AM.Compute('items') exactly once and re-memoizes")
    SP.Refresh({ econInfo = { effectiveKey = "Normal-Horde" }, counts = {} })
    check(amCalls == 1, "Subsequent refresh reuses memoized M._statsCache with 0 extra AM.Compute calls")

    if Model and origComp then Model.Compute = origComp end
end

-- 11. Interactive Draggable Scrollbars (Holdings + Picker) & Picker Zero-Rescan on Scroll/Search/Toggle
do
    -- Seed 18 synthetic inventory items so BOTH holdingsCard and pickerModal overflow and require scrollbars
    local bigInv = {}
    local origInvAll = Inv and Inv.GetAllItems
    local origInvBd = Inv and Inv.GetItemBreakdown
    local origCanon = ns.GetCanonicalItemPrice
    local origWl = ns.Watchlist
    local invScans, wlScans = 0, 0
    for i = 1, 18 do
        local id = 60000 + i
        bigInv[i] = { itemID = id, name = "Stock Asset " .. string.format("%02d", i), total = 5 + i, bags = 5 + i }
        ns.ITEMS_BY_ID = ns.ITEMS_BY_ID or {}
        ns.ITEMS_BY_ID[id] = { name = "Stock Asset " .. string.format("%02d", i), icon = 134400, quality = (i % 5) }
        M.SetTracked(id, true, "Normal-Horde")
    end
    if Inv then
        Inv.GetAllItems = function(...)
            invScans = invScans + 1
            return bigInv
        end
        Inv.GetItemBreakdown = function(id)
            if id >= 60001 and id <= 60018 then
                local q = 5 + (id - 60000)
                return { total = q, bags = q, bank = 0, mail = 0, inTransit = 0, ah = 0, gear = 0, guild = 0 }
            end
            return origInvBd(id)
        end
    end
    ns.GetCanonicalItemPrice = function(id)
        if id >= 60001 and id <= 60018 then
            return { price = 10000 + (id - 60000) * 1000, listed = 10, source = "live", isAbsent = false }
        end
        return origCanon(id)
    end
    ns.Watchlist = {
        GetEntries = function()
            wlScans = wlScans + 1
            return { { itemID = 60001 }, { itemID = 60002 } }
        end,
    }

    SP.Layout(960, 480) -- listH ~ 406 -> fits ~7 rows out of 20 tracked -> scrollbar active!
    SP.Refresh({ econInfo = { effectiveKey = "Normal-Horde" }, counts = {} })
    local hsb = view.holdingsCard.scrollbar
    check(hsb and hsb.track:IsShown() and hsb.thumb:IsShown(), "Holdings scrollbar activates when rows exceed viewport")
    check(hsb.track:GetWidth() == 12 and hsb.rail:GetWidth() == 5, "Holdings scrollbar uses 12px hit track with 5px centered rail")
    check(hsb.thumb:GetScript("OnUpdate") == nil, "Holdings scrollbar has zero idle OnUpdate at rest")

    -- Wheel scroll (1 row) + Shift+Wheel (5 rows)
    local prevShift = _G.IsShiftKeyDown
    _G.IsShiftKeyDown = function() return false end
    local wheelFn = view.holdingsCard.listFrame:GetScript("OnMouseWheel")
    wheelFn(view.holdingsCard.listFrame, -1)
    check(view._scrollOffset == 1, "Normal wheel scroll down advances holdings by 1 row")
    _G.IsShiftKeyDown = function() return true end
    wheelFn(view.holdingsCard.listFrame, -1)
    check(view._scrollOffset == 6, "Shift+Wheel scroll down advances holdings by 5 rows (1 -> 6)")
    _G.IsShiftKeyDown = prevShift

    -- Track click jumps directly to scroll position
    local prevCursor = _G.GetCursorPosition
    hsb.track:SetHeight(300)
    hsb:Update(#view._filteredRows, view._visibleRowCap, 0, 300)
    -- track:GetTop() == 900 in host_fixture; clicking near bottom (y=610) jumps to maxOff
    _G.GetCursorPosition = function() return 900, 610 end
    hsb.track:GetScript("OnMouseDown")(hsb.track, "LeftButton")
    check(view._scrollOffset == hsb._maxOff and view._scrollOffset > 0,
        "Clicking bottom of holdings scrollbar track jumps directly to maxOffset")
    -- Clicking top (y=895) jumps back to 0
    _G.GetCursorPosition = function() return 900, 895 end
    hsb.track:GetScript("OnMouseDown")(hsb.track, "LeftButton")
    check(view._scrollOffset == 0, "Clicking top of holdings scrollbar track jumps directly to offset 0")

    -- Thumb drag installs temporary OnUpdate, repaints ONLY when integer offset changes, clears on OnMouseUp & OnHide
    local repaintCount = 0
    local origPaintRows = SP._Render.paintRowsOnly
    SP._Render.paintRowsOnly = function(...)
        repaintCount = repaintCount + 1
        return origPaintRows(...)
    end
    _G.GetCursorPosition = function() return 900, 880 end
    hsb.thumb:GetScript("OnMouseDown")(hsb.thumb, "LeftButton")
    local dragUpdate = hsb.thumb:GetScript("OnUpdate")
    check(type(dragUpdate) == "function" and hsb:IsDragging(), "Thumb OnMouseDown starts temporary OnUpdate drag loop")
    -- Sub-threshold tiny cursor move (0.1px): integer offset unchanged -> 0 row repaints!
    _G.GetCursorPosition = function() return 900, 879.9 end
    dragUpdate(hsb.thumb, 0.016)
    check(repaintCount == 0 and view._scrollOffset == 0,
        "Thumb drag skips row repaint when integer offset does not change")
    -- Meaningful downward drag (~120px): offset advances and repaints rows once
    _G.GetCursorPosition = function() return 900, 760 end
    dragUpdate(hsb.thumb, 0.016)
    check(repaintCount == 1 and view._scrollOffset > 0,
        "Thumb drag repaints rows exactly once when integer offset changes")
    -- Same cursor position on next frame: 0 additional repaints!
    dragUpdate(hsb.thumb, 0.016)
    check(repaintCount == 1, "Static cursor during drag produces 0 redundant repaints")
    hsb.thumb:GetScript("OnMouseUp")(hsb.thumb, "LeftButton")
    check(hsb.thumb:GetScript("OnUpdate") == nil and not hsb:IsDragging(),
        "Thumb OnMouseUp clears OnUpdate so idle OnUpdate = 0")

    -- OnHide during active drag must also clear OnUpdate
    _G.GetCursorPosition = function() return 900, 880 end
    hsb.thumb:GetScript("OnMouseDown")(hsb.thumb, "LeftButton")
    check(hsb.thumb:GetScript("OnUpdate") ~= nil, "Drag active before OnHide test")
    hsb.track:Hide()
    check(hsb.thumb:GetScript("OnUpdate") == nil and not hsb:IsDragging(),
        "OnHide during active thumb drag clears OnUpdate cleanly (idle OnUpdate = 0)")
    hsb.track:Show()
    SP._Render.paintRowsOnly = origPaintRows

    -- Picker modal: cache raw candidates on open, ZERO rescan on search/scroll/drag/click, ZERO paintBaronCard churn
    invScans, wlScans = 0, 0
    view._pickerScope = "portfolio"
    view._pickerSearch = ""
    view.heroCard.selectBtn:Click("LeftButton")
    check(invScans == 1 and wlScans == 0,
        "Opening picker modal scans Inventory once (1) and skips Watchlist on portfolio scope")
    local psb = view.pickerModal.scrollbar
    check(psb and psb.track:IsShown() and psb.thumb:IsShown(), "Picker modal activates interactive scrollbar for 18+ candidates")

    local baronPaints = 0
    local origPaintBaron = SP._H.paintBaronCard
    SP._H.paintBaronCard = function(...)
        baronPaints = baronPaints + 1
        return origPaintBaron(...)
    end

    -- Picker wheel scroll, scrollbar track click, thumb drag, search filter, and check toggle
    local pWheel = view.pickerModal.listArea:GetScript("OnMouseWheel")
    pWheel(view.pickerModal.listArea, -1)
    check(view._pickerOffset == 1, "Picker wheel scroll advances offset to 1")
    _G.GetCursorPosition = function() return 900, 620 end
    psb.track:SetHeight(340)
    psb:Update(#view._pickerCandidates, 10, view._pickerOffset, 340)
    psb.track:GetScript("OnMouseDown")(psb.track, "LeftButton")
    check(view._pickerOffset == psb._maxOff, "Picker scrollbar track click jumps to bottom")
    _G.GetCursorPosition = function() return 900, 895 end
    psb.track:GetScript("OnMouseDown")(psb.track, "LeftButton")
    check(view._pickerOffset == 0, "Picker scrollbar track click jumps back to top")

    -- Picker thumb drag + modal OnHide cleanup
    _G.GetCursorPosition = function() return 900, 880 end
    psb.thumb:GetScript("OnMouseDown")(psb.thumb, "LeftButton")
    check(type(psb.thumb:GetScript("OnUpdate")) == "function", "Picker thumb drag starts temporary OnUpdate")
    _G.GetCursorPosition = function() return 900, 760 end
    psb.thumb:GetScript("OnUpdate")(psb.thumb, 0.016)
    check(view._pickerOffset > 0, "Picker thumb drag updates picker offset")
    psb.thumb:GetScript("OnMouseUp")(psb.thumb, "LeftButton")
    check(psb.thumb:GetScript("OnUpdate") == nil, "Picker thumb OnMouseUp clears OnUpdate")

    -- Picker search + clear + row toggle: ZERO Inventory/Watchlist rescans & ZERO paintBaronCard churn!
    view.pickerModal.searchBox:SetText("Asset 05")
    check(#view._pickerCandidates == 1 and view._pickerCandidates[1].itemID == 60005,
        "Picker search filters cached raw candidates to Stock Asset 05")
    local beforeToggle = view._pickerCandidates[1].tracked
    view.pickerModal.rows[1]:Click("LeftButton")
    check(view._pickerCandidates[1].tracked == (not beforeToggle) and M.IsTracked(60005, "Normal-Horde") == (not beforeToggle),
        "Picker row click toggles tracked state in-place")
    view.pickerModal.searchClear:Click("LeftButton")
    check(invScans == 1 and wlScans == 0,
        "Picker scroll, drag, search, clear, and check toggle trigger ZERO Inventory or Watchlist rescans")
    check(baronPaints == 0,
        "Picker scroll, drag, search, and toggle trigger ZERO paintBaronCard theme churn (theme sig cached)")

    -- Closing picker modal mid-drag clears OnUpdate
    _G.GetCursorPosition = function() return 900, 880 end
    psb.thumb:GetScript("OnMouseDown")(psb.thumb, "LeftButton")
    view.pickerModal:Hide()
    check(psb.thumb:GetScript("OnUpdate") == nil, "Hiding pickerModal clears thumb drag OnUpdate cleanly")

    -- Cleanup synthetic 18 items and spies
    SP._H.paintBaronCard = origPaintBaron
    _G.GetCursorPosition = prevCursor
    for i = 1, 18 do M.SetTracked(60000 + i, false, "Normal-Horde") end
    if Inv then
        Inv.GetAllItems = origInvAll
        Inv.GetItemBreakdown = origInvBd
    end
    ns.GetCanonicalItemPrice = origCanon
    ns.Watchlist = origWl
    SP.Layout(960, 640)
    SP.Refresh({ econInfo = { effectiveKey = "Normal-Horde" }, counts = {} })
end

-- 12. All 6 Theme Skins (+ Standard Dark & Light) Repaint Cleanly and Update Theme Sig
do
    local allSkins = { "goblin", "human", "night_elf", "orc", "undead", "standard" }
    if MerchantMasterAPI and MerchantMasterAPI.SetSkin then
        for _, sk in ipairs(allSkins) do
            MerchantMasterAPI.SetSkin(sk)
            check(view._lastThemeSig ~= nil and view._lastThemeSig:find(sk, 1, true) ~= nil,
                "Skin '" .. sk .. "' repaints Stock Portfolio and updates _lastThemeSig")
        end
        if Theme and Theme.SetMode then
            MerchantMasterAPI.SetSkin("standard")
            Theme.SetMode("light")
            check(view._lastThemeSig == "standard:light", "Standard Light mode updates _lastThemeSig='standard:light'")
            Theme.SetMode("dark")
            check(view._lastThemeSig == "standard:dark", "Standard Dark mode updates _lastThemeSig='standard:dark'")
        end
        MerchantMasterAPI.SetSkin("goblin")
    end
end

-- 13. Cycle 2 Audit Regressions (#1-#8)
-- #1: Stacked layout (<700px) flexes cards cleanly at compact heights + SetClipsChildren
do
    check(view.holdingsCard.listFrame:DoesClipChildren() == true, "holdingsCard.listFrame enables SetClipsChildren(true)")
    check(view.pickerModal.listArea:DoesClipChildren() == true, "pickerModal.listArea enables SetClipsChildren(true)")
    for _, dims in ipairs({ { 620, 480 }, { 620, 560 }, { 620, 620 } }) do
        local sw, sh = dims[1], dims[2]
        SP.Layout(sw, sh)
        local usedTop = view.heroCard:GetHeight() + 8 + view.chartCard:GetHeight() + 8 + view.insightCard:GetHeight() + 8
        local availHold = sh - usedTop
        check(availHold >= 130 and view.holdingsCard:GetHeight() >= 130,
            string.format("Stacked %dx%d leaves >=130px for holdingsCard (got avail=%d, h=%d)", sw, sh, availHold, view.holdingsCard:GetHeight()))
        check(view.holdingsCard.listFrame:GetHeight() >= 60 and view.holdingsCard.listFrame:GetHeight() <= view.holdingsCard:GetHeight() - 70,
            string.format("Stacked %dx%d listFrame fits inside holdingsCard (>=60px, got %d)", sw, sh, view.holdingsCard.listFrame:GetHeight()))
    end
    SP.Layout(960, 640)
end

-- #2: Nearest-unit fmtMoneyShort rounding & pure English Avg Cost labels
do
    local H = SP._H
    check(H.fmtMoneyShort(131579) == "13g 16s", "fmtMoneyShort rounds 13g 15s 79c to nearest silver -> 13g 16s, got " .. tostring(H.fmtMoneyShort(131579)))
    check(H.fmtMoneyShort(999960) == "100g", "fmtMoneyShort carries 99g 99s 60c -> 100g, got " .. tostring(H.fmtMoneyShort(999960)))
    check(H.fmtMoneyShort(9960) == "1g", "fmtMoneyShort carries 99s 60c -> 1g, got " .. tostring(H.fmtMoneyShort(9960)))

    -- Verify focused item & holding row use pure English Avg Cost (zero GAK/BE labels)
    SP.Layout(960, 640)
    SP.Refresh({ econInfo = { effectiveKey = "Normal-Horde" }, counts = {} })
    local r1 = view.holdingsCard.rows[1]
    check(r1 and r1._row and r1._row.itemID == 13444, "First open row is Major Healing Potion (13444)")
    check(r1.gakBot:GetText():find("Avg Cost: 1g 20s", 1, true) ~= nil and r1.gakBot:GetText():find("BE", 1, true) == nil and r1.gakBot:GetText():find("GAK", 1, true) == nil,
        "Holding row displays pure 'Avg Cost: 1g 20s' with no BE/GAK text, got " .. tostring(r1.gakBot:GetText()))
    r1:Click("LeftButton")
    check(view.insightCard.bePanel.beValFs == nil and view.insightCard.bePanel.beLblFs == nil,
        "Focus bePanel omits retired legacy BE FontStrings")
    check(view.insightCard.bePanel.gaugeDeltaFs:GetText():find("vs Cost", 1, true) ~= nil,
        "Focus gauge compares net sell price vs Cost, got " .. tostring(view.insightCard.bePanel.gaugeDeltaFs:GetText()))
    check(view.insightCard.focusPlot.beTagFs:GetText() == "Cost 1g 20s",
        "Focus reference tag displays 'Cost 1g 20s', got " .. tostring(view.insightCard.focusPlot.beTagFs:GetText()))
    view.insightCard.btnOverview:Click("LeftButton")
end

-- #3: Narrow 700px compaction, huge gold hero scaling, and closed-only guidance
do
    SP.Layout(700, 600)
    SP.Refresh({ econInfo = { effectiveKey = "Normal-Horde" }, counts = {} })
    local r1 = view.holdingsCard.rows[1]
    check(r1.gakBot:GetText():find("Avg Cost: ", 1, true) ~= nil and r1.gakBot:GetText():find("BE", 1, true) == nil,
        "At 700px narrow split, gakBot displays pure 'Avg Cost:' without BE (" .. tostring(r1.gakBot:GetText()) .. ")")
    check(r1.dayTop == nil and r1.plTop:GetText():find("1g 90s", 1, true) ~= nil,
        "At 700px narrow split, retired dayTop is absent and plTop displays 24H profit (" .. tostring(r1.plTop:GetText()) .. ")")
    local _, _, _, _, tvY = view.heroCard.totalValFs:GetPoint(1)
    check(tvY == -31, "heroCard.totalValFs shifted to y=-31 for clean vertical clearance below feePill")

    -- Huge gold (1,250,000g) shrinks totalValFs from 20pt to 17pt at narrow leftW
    local prevTotal = view._snapshot.summary.totalValue
    view._snapshot.summary.totalValue = 12500000000
    SP._Render.paintHero(view)
    local _, heroSz = view.heroCard.totalValFs:GetFont()
    check(heroSz == 17, "Huge 1,250,000g hero value shrinks font to 17pt at 700px width, got " .. tostring(heroSz))
    view._snapshot.summary.totalValue = prevTotal

    -- Closed-only guidance on both chartCard.plot.emptyBox.fs and holdingsCard.emptyListFs
    local savedSnap = view._snapshot
    view._snapshot = {
        econ = "Normal-Horde",
        applyAHCut = true,
        timeframe = "7d",
        rows = { { itemID = 13446, name = "Closed Item", isOpen = false, qty = 0, realizedProfit = 5000 } },
        chart = { points = {} },
        summary = { totalValue = 0, totalInvestedCost = 0, openCount = 0, closedCount = 1, trackedCount = 1, applyAHCut = true },
        insights = { slices = {}, applyAHCut = true },
    }
    SP._Render.paintChart(view)
    SP._Render.paintHoldings(view)
    check(view.chartCard.plot.emptyBox:IsShown() and view.chartCard.plot.emptyBox.fs:GetText():find("Closed", 1, true) ~= nil,
        "Closed-only state shows helpful Closed/All guidance in chart emptyBox")
    check(view.holdingsCard.emptyListFs:IsShown() and view.holdingsCard.emptyListFs:GetText():find("Closed", 1, true) ~= nil,
        "Closed-only state shows helpful Closed/All guidance in holdings emptyListFs")
    view._snapshot = savedSnap
    SP.Layout(960, 640)
    SP.Refresh({ econInfo = { effectiveKey = "Normal-Horde" }, counts = {} })
end

-- #4: Picker _pickerRawCache sync on tracked untrack, watchlist 0-qty track -> portfolio, and 5% AH fee toggle
do
    -- Seed a 0-qty watchlist item (7099)
    ns.ITEMS_BY_ID = ns.ITEMS_BY_ID or {}
    ns.ITEMS_BY_ID[7099] = { name = "Zero Qty Watchlist Gem", icon = 134400, quality = 3 }
    MerchantMasterDB.watchlist.items["item:7099"] = { itemID = 7099, name = "Zero Qty Watchlist Gem" }

    view._pickerScope = "portfolio"
    view._pickerSearch = ""
    view.heroCard.selectBtn:Click("LeftButton")
    -- Switch to watchlist, track 0-qty item 7099, then switch back to portfolio -> must appear!
    view.pickerModal.scopeBtns.watchlist:Click("LeftButton")
    local idx7099 = nil
    for i, c in ipairs(view._pickerCandidates) do
        if c.itemID == 7099 then idx7099 = i; break end
    end
    check(idx7099 ~= nil, "0-qty Watchlist Gem appears in Watchlist picker tab")
    view.pickerModal.rows[idx7099]:Click("LeftButton")
    check(M.IsTracked(7099, "Normal-Horde"), "Clicking 7099 in Watchlist tab tracks it")

    view.pickerModal.scopeBtns.portfolio:Click("LeftButton")
    local foundInPort = false
    for _, c in ipairs(view._pickerCandidates) do
        if c.itemID == 7099 then foundInPort = true; break end
    end
    check(foundInPort, "Newly tracked 0-qty Watchlist item appears immediately in cached In Portfolio tab")

    -- Switch to Tracked tab, uncheck 7099, switch portfolio -> tracked -> 7099 must be gone!
    view.pickerModal.scopeBtns.tracked:Click("LeftButton")
    local tIdx7099 = nil
    for i, c in ipairs(view._pickerCandidates) do
        if c.itemID == 7099 then tIdx7099 = i; break end
    end
    check(tIdx7099 ~= nil, "7099 present in Tracked tab before uncheck")
    view.pickerModal.rows[tIdx7099]:Click("LeftButton")
    check(not M.IsTracked(7099, "Normal-Horde"), "Unchecking 7099 in Tracked tab untracks it")
    view.pickerModal.scopeBtns.portfolio:Click("LeftButton")
    view.pickerModal.scopeBtns.tracked:Click("LeftButton")
    local stillInTracked = false
    for _, c in ipairs(view._pickerCandidates) do
        if c.itemID == 7099 then stillInTracked = true; break end
    end
    check(not stillInTracked, "Unchecked item removed cleanly when returning to Tracked tab (scope filter applied)")

    -- Toggling 5% AH Fee resets picker raw cache so stale netValues don't persist
    local prevCacheTbl = view._pickerRawCache
    view.heroCard.feePill:Click("LeftButton")
    check(view._pickerRawCache ~= prevCacheTbl and view._pickerCacheCut == false,
        "Toggling 5% AH Fee resets _pickerRawCache and updates _pickerCacheCut")
    view.heroCard.feePill:Click("LeftButton")
    view.pickerModal:Hide()
    MerchantMasterDB.watchlist.items["item:7099"] = nil
end

-- #5: WCAG contrast quality colors + segmented backing tracks on tfBtns & scopeBtns
do
    local darkPal = { mode = "dark" }
    local lightPal = { mode = "light" }
    local rareD = SP._H.qualityRGB(3, darkPal)
    local epicD = SP._H.qualityRGB(4, darkPal)
    local legL = SP._H.qualityRGB(5, lightPal)
    check(approx(rareD[1], 0.38) and approx(rareD[2], 0.72) and approx(rareD[3], 1.00), "QUALITY_DARK[3] uses WCAG-compliant light blue")
    check(approx(epicD[1], 0.82) and approx(epicD[2], 0.54) and approx(epicD[3], 1.00), "QUALITY_DARK[4] uses WCAG-compliant lavender")
    check(approx(legL[1], 0.66) and approx(legL[2], 0.28) and approx(legL[3], 0.00), "QUALITY_LIGHT[5] uses WCAG-compliant deep amber")
    check(view.chartCard.tfTrack ~= nil and view.chartCard.tfTrack._bgSurf ~= nil,
        "chartCard.tfBtns sit inside NineApple cardAltBg segmented tfTrack")
    check(view.pickerModal.scopeTrack ~= nil and view.pickerModal.scopeTrack._bgSurf ~= nil,
        "pickerModal.scopeBtns sit inside NineApple cardAltBg segmented scopeTrack")
end

-- #6: HookScript preserves AttachButtonPressFeedback + insightCard click hides hl & tooltip
do
    local pb = view.heroCard.selectBtn
    if pb._mmPressState and pb:GetScript("OnMouseDown") and pb:GetScript("OnLeave") then
        pb:GetScript("OnMouseDown")(pb, "LeftButton")
        check(pb._mmPressState.pressed == true, "PlateButton OnMouseDown sets pressed state")
        pb:GetScript("OnLeave")(pb)
        check(pb._mmPressState.pressed == false, "HookScript OnLeave preserves AttachButtonPressFeedback press reset")
    end

    local seg1 = view.insightCard.allocSegs[1]
    check(seg1 and seg1:IsShown(), "Allocation segment 1 visible before click cleanup check")
    seg1:GetScript("OnEnter")(seg1)
    check(seg1.hl:IsShown() and _G.GameTooltip:IsShown(), "Hovering allocSeg shows highlight and GameTooltip")
    seg1:Click("LeftButton")
    check(not seg1.hl:IsShown() and not _G.GameTooltip:IsShown(),
        "Clicking allocSeg hides seg.hl and GameTooltip before switching to focusPane")
    view.insightCard.btnOverview:Click("LeftButton")
end

-- #7: Wheel forwarding on scrollbar track/thumb & child rows/buttons + OnHide hover reset + secret button guard
do
    local hsb = view.holdingsCard.scrollbar
    local origList = view._filteredRows
    local fakeRows = {}
    for i = 1, 20 do fakeRows[i] = view._snapshot.rows[1] end
    view._filteredRows = fakeRows
    view._scrollOffset = 0
    SP._Render.paintRowsOnly(view)
    check(hsb.track:IsShown() and hsb._maxOff > 0, "Holdings scrollbar active for wheel forwarding test")

    hsb.track:GetScript("OnMouseWheel")(hsb.track, -1)
    check(view._scrollOffset == 1, "Wheel over scrollbar track scrolls holdings by 1")
    hsb.thumb:GetScript("OnMouseWheel")(hsb.thumb, -1)
    check(view._scrollOffset == 2, "Wheel over scrollbar thumb scrolls holdings by 1")
    view.holdingsCard.rows[1]:GetScript("OnMouseWheel")(view.holdingsCard.rows[1], -1)
    check(view._scrollOffset == 3, "Wheel over holding row forwards scroll to holdings scrollbar")
    view.holdingsCard.rows[1].gakBtn:GetScript("OnMouseWheel")(view.holdingsCard.rows[1].gakBtn, 1)
    check(view._scrollOffset == 2, "Wheel over holding gakBtn forwards scroll up cleanly")

    -- OnHide clears _hovered before stopDrag
    hsb.track:GetScript("OnEnter")(hsb.track)
    check(hsb._hovered == true, "Track OnEnter sets _hovered=true")
    hsb.track:Hide()
    check(hsb._hovered == false, "Track OnHide clears _hovered=false cleanly")
    hsb.track:Show()

    -- Secret button guard on track/thumb OnMouseDown
    local prevSecFn = _G.issecretvalue
    _G.issecretvalue = function(v) return v == "SECRET_BTN" end
    local beforeOff = view._scrollOffset
    hsb.track:GetScript("OnMouseDown")(hsb.track, "SECRET_BTN")
    hsb.thumb:GetScript("OnMouseDown")(hsb.thumb, "SECRET_BTN")
    check(view._scrollOffset == beforeOff and not hsb:IsDragging(),
        "Secret button argument safely ignored by scrollbar track/thumb OnMouseDown")
    _G.issecretvalue = prevSecFn

    -- Picker row & checkBadge wheel forwarding
    check(type(view.pickerModal.rows[1]:GetScript("OnMouseWheel")) == "function"
        and type(view.pickerModal.rows[1].checkBadge:GetScript("OnMouseWheel")) == "function",
        "Picker rows and checkBadge bind mousewheel forwarding")

    view._filteredRows = origList
    view._scrollOffset = 0
    SP._Render.paintRowsOnly(view)
end

-- #8: No double 0% zeroLine when coinciding with yTicks, Store.version nil->1 invalidation, and nil CurrentEconomyInfo safety
do
    -- In return mode with all positive returns (0% .. 60%), 0% is yTicks[1] -> zeroLine stays hidden
    view.chartCard.modeBtns["return"]:Click("LeftButton")
    check(not view.chartCard.plot.zeroLine:IsShown(),
        "plot.zeroLine hides when 0% threshold coincides with an active nice-tick gridline")

    -- Store.version nil -> 1 triggers itemStatsCache recompute cleanly
    if Store and Model then
        local prevVer = Store.version
        local prevComp = Model.Compute
        local vCalls = 0
        Model.Compute = function(vn, opts)
            if vn == "items" then vCalls = vCalls + 1 end
            return prevComp(vn, opts)
        end
        M.Invalidate("Normal-Horde")
        Store.version = nil
        M.GetItemStatsCache("Normal-Horde")
        check(vCalls == 1, "Initial GetItemStatsCache with Store.version=nil computes once")
        Store.version = 1
        M.GetItemStatsCache("Normal-Horde")
        check(vCalls == 2, "Transition Store.version nil -> 1 invalidates and recomputes itemStatsCache")
        M.GetItemStatsCache("Normal-Horde")
        check(vCalls == 2, "Steady Store.version=1 reuses cached itemStatsCache")
        Store.version = prevVer
        Model.Compute = prevComp
    end

    -- SP.Refresh survives ns.CurrentEconomyInfo returning nil
    local prevCurEcon = ns.CurrentEconomyInfo
    ns.CurrentEconomyInfo = function() return nil end
    SP.Refresh({})
    check(type(view._econ) == "string" and view._econ ~= "",
        "SP.Refresh handles ns.CurrentEconomyInfo() == nil without error")
    ns.CurrentEconomyInfo = prevCurEcon
end

-- 14. Cycle 3 Audit Regressions (#1-#4)
-- #1: Compact stacked focus bePanel overlap & 620x420 realListH >= 54px
do
    SP.Refresh({ econInfo = { effectiveKey = "Normal-Horde" }, counts = {} })
    SP.Layout(620, 420)
    local used420 = view.heroCard:GetHeight() + 8 + view.chartCard:GetHeight() + 8 + view.insightCard:GetHeight() + 8
    local avail420 = 420 - used420
    check(avail420 >= 128 and view.holdingsCard:GetHeight() >= 128,
        string.format("Stacked 620x420 leaves >=128px for holdingsCard (got avail=%d, h=%d)", avail420, view.holdingsCard:GetHeight()))
    check(view.holdingsCard.listFrame:GetHeight() >= 54 and view.holdingsCard.listFrame:GetHeight() <= view.holdingsCard:GetHeight() - 74,
        string.format("Stacked 620x420 realListH >= 54px ROW_H inside holdingsCard (got %d)", view.holdingsCard.listFrame:GetHeight()))
    check(view._insightH == 102 and view.insightCard.bePanel:GetHeight() == 64,
        "Stacked 620x420 records _insightH=102 and resizes bePanel height to 64px")

    -- Focus a row in compact stacked mode (<130px insightH): gaugeTrack & gaugeDeltaFs hide to clear focusTfBtns
    view.holdingsCard.rows[1]:Click("LeftButton")
    local bp = view.insightCard.bePanel
    check(not bp.gaugeTrack:IsShown() and not bp.gaugeTrack.fill:IsShown() and not bp.gaugeTrack.dot:IsShown()
        and not bp.gaugeDeltaFs:IsShown(),
        "Compact 620x420 focus hides bePanel gaugeTrack and gaugeDeltaFs to prevent focusTfBtns overlap")

    SP.Layout(620, 480)
    check(view._insightH == 112 and bp:GetHeight() == 74 and not bp.gaugeTrack:IsShown() and not bp.gaugeDeltaFs:IsShown(),
        "Compact 620x480 focus (_insightH=112 < 130) keeps gaugeTrack and gaugeDeltaFs hidden")

    -- Restoring full split layout (960x640, _insightH=144 >= 130) re-shows gaugeTrack & gaugeDeltaFs
    SP.Layout(960, 640)
    check(view._insightH == 144 and bp:GetHeight() == 106 and bp.gaugeTrack:IsShown() and bp.gaugeDeltaFs:IsShown(),
        "Split 960x640 focus (_insightH=144 >= 130) re-shows bePanel gaugeTrack and gaugeDeltaFs")
    view.insightCard.btnOverview:Click("LeftButton")
end

-- #2: Combat lockdown keyboard taint guard & deferred cleanup on pickerModal & gakModal
do
    local prevCombat = _G.InCombatLockdown
    local prevSec = _G.issecretvalue
    local inCombatFlag = false
    _G.InCombatLockdown = function() return inCombatFlag end

    for _, spec in ipairs({
        { name = "pickerModal", modal = view.pickerModal },
        { name = "gakModal", modal = view.gakModal },
    }) do
        local m = spec.modal
        local nm = spec.name
        inCombatFlag = false
        m:Show()
        check(m.keyboard == true and m._events.PLAYER_REGEN_DISABLED == true and not m._events.PLAYER_REGEN_ENABLED,
            nm .. " OnShow enables keyboard and registers PLAYER_REGEN_DISABLED out of combat")

        -- Entering combat disables keyboard immediately & listens for PLAYER_REGEN_ENABLED
        m:GetScript("OnEvent")(m, "PLAYER_REGEN_DISABLED")
        check(m.keyboard == false and m._events.PLAYER_REGEN_ENABLED == true,
            nm .. " PLAYER_REGEN_DISABLED disables keyboard capture and registers PLAYER_REGEN_ENABLED")

        -- Leaving combat while modal still open restores keyboard capture
        m:GetScript("OnEvent")(m, "PLAYER_REGEN_ENABLED")
        check(m.keyboard == true and not m._events.PLAYER_REGEN_ENABLED,
            nm .. " PLAYER_REGEN_ENABLED restores keyboard when modal remains open")

        -- Hiding during combat lockdown defers keyboard disable without touching protected API
        inCombatFlag = true
        m:Hide()
        check(m.keyboard == true and m._pendingKeyDisable == true
            and not m._events.PLAYER_REGEN_DISABLED and m._events.PLAYER_REGEN_ENABLED == true,
            nm .. " OnHide during InCombatLockdown defers keyboard disable via _pendingKeyDisable + PLAYER_REGEN_ENABLED")

        -- Leaving combat flushes deferred keyboard disable and unregisters PLAYER_REGEN_ENABLED
        inCombatFlag = false
        m:GetScript("OnEvent")(m, "PLAYER_REGEN_ENABLED")
        check(m.keyboard == false and m._pendingKeyDisable == false and not m._events.PLAYER_REGEN_ENABLED,
            nm .. " PLAYER_REGEN_ENABLED flushes deferred keyboard disable after combat")

        -- Opening while already in combat skips protected EnableKeyboard until PLAYER_REGEN_ENABLED
        inCombatFlag = true
        m:Show()
        check(m.keyboard == false and m._events.PLAYER_REGEN_DISABLED == true and m._events.PLAYER_REGEN_ENABLED == true,
            nm .. " OnShow during InCombatLockdown defers keyboard enable to PLAYER_REGEN_ENABLED")
        inCombatFlag = false
        m:GetScript("OnEvent")(m, "PLAYER_REGEN_ENABLED")
        check(m.keyboard == true and not m._events.PLAYER_REGEN_ENABLED,
            nm .. " PLAYER_REGEN_ENABLED enables keyboard for modal opened during combat")

        -- Secret key passed to OnKeyDown is safely ignored
        _G.issecretvalue = function(v) return v == "SECRET_KEY" end
        m:GetScript("OnKeyDown")(m, "SECRET_KEY")
        check(m:IsShown() == true, nm .. " OnKeyDown ignores secret key safely")
        _G.issecretvalue = prevSec

        m:Hide()
        check(m.keyboard == false and not m._events.PLAYER_REGEN_DISABLED and not m._events.PLAYER_REGEN_ENABLED,
            nm .. " clean close leaves keyboard=false and no combat events registered")
    end

    _G.InCombatLockdown = prevCombat
    _G.issecretvalue = prevSec
end

-- #3: Unpriced open valTop '-', dayTop '24h ' width+length gate, & Watchlist->Portfolio sort order
do
    local origList = view._filteredRows
    local origOff = view._scrollOffset

    -- Unpriced open holding renders '-' in muted ink (never '0c' in gold)
    local unpricedRow = {
        itemID = 77901, name = "Unpriced Relic", icon = 134400, quality = 3,
        qty = 5, breakdown = { bags = 5 }, ahUnit = nil, netValue = 0, grossValue = 0,
        isOpen = true, gak = 10000, breakEvenAH = 10527, totalPL = nil, dayDelta = nil,
    }
    -- Short 24h delta vs long 20-char 24h delta (+1,250,000g (+17.0%))
    local shortDayRow = {
        itemID = 77902, name = "Short Delta Ore", icon = 134400, quality = 2,
        qty = 10, breakdown = { bags = 10 }, ahUnit = 10000, netValue = 95000, grossValue = 100000,
        isOpen = true, gak = 8000, breakEvenAH = 8422, totalPL = 15000, totalPLPct = 18.75,
        dayDelta = 50000, dayDeltaPct = 10.0,
    }
    local longDayRow = {
        itemID = 77903, name = "Huge Delta Crystal", icon = 134400, quality = 4,
        qty = 100, breakdown = { bags = 100 }, ahUnit = 100000000, netValue = 9500000000, grossValue = 10000000000,
        isOpen = true, gak = 80000000, breakEvenAH = 84210527, totalPL = 1500000000, totalPLPct = 18.75,
        dayDelta = 12500000000, dayDeltaPct = 17.0,
    }

    M.GetStore("Normal-Horde").overviewPeriod = "24h"
    SP.Layout(1080, 640) -- wide right col (~480px)
    view._filteredRows = { unpricedRow, shortDayRow, longDayRow }
    view._scrollOffset = 0
    SP._Render.paintRowsOnly(view)

    local pal = SP._H.getPalette()
    local r1 = view.holdingsCard.rows[1]
    local r1r, r1g, r1b = r1.valTop:GetTextColor()
    check(r1.valTop:GetText() == "-",
        "Unpriced open holding shows '-' in valTop instead of '0c' (got " .. tostring(r1.valTop:GetText()) .. ")")
    check(math.abs(r1r - pal.textMuted[1]) < 0.01 and math.abs(r1g - pal.textMuted[2]) < 0.01 and math.abs(r1b - pal.textMuted[3]) < 0.01,
        "Unpriced open holding valTop uses pal.textMuted ink instead of gold")

    local r2Txt = view.holdingsCard.rows[2].plTop:GetText()
    local r3Txt = view.holdingsCard.rows[3].plTop:GetText()
    check(r2Txt:find("+5g (+10.0%)", 1, true) ~= nil and view.holdingsCard.rows[2].dayTop == nil,
        "24h mode plTop renders 24H profit cleanly with retired dayTop absent (got " .. tostring(r2Txt) .. ")")
    check(r3Txt:find("+1,250,000g", 1, true) ~= nil and r3Txt:find("+17.0%", 1, true) ~= nil,
        "24h mode plTop renders huge 20+ char delta cleanly without clipping (got " .. tostring(r3Txt) .. ")")
    check(view.holdingsCard.rows[1].plTop:GetText() == "24H -",
        "Unpriced 24h holding plTop shows '24H -' (got " .. tostring(view.holdingsCard.rows[1].plTop:GetText()) .. ")")

    -- Switching overviewPeriod -> 'all' updates row.plTop to All-Time profit (+1g 50s (+18.8%))
    M.GetStore("Normal-Horde").overviewPeriod = "all"
    SP._Render.paintRowsOnly(view)
    local r2AllTxt = view.holdingsCard.rows[2].plTop:GetText()
    check(r2AllTxt:find("+1g 50s (+18.8%)", 1, true) ~= nil and view.holdingsCard.rows[2].dayTop == nil,
        "All-time mode plTop switches row profit to All-Time P/L (+1g 50s (+18.8%)), got " .. tostring(r2AllTxt))
    M.GetStore("Normal-Horde").overviewPeriod = "24h"

    view._filteredRows = origList
    view._scrollOffset = origOff
    SP.Layout(960, 640)
    SP._Render.paintRowsOnly(view)

    -- Watchlist -> Portfolio insert sorts portList by netValue desc, qty desc, name asc
    local econ = tostring(view._econ or "Normal-Horde")
    M.SetTracked(77801, false, econ)
    view._pickerRawCache = {
        [econ .. "|portfolio"] = {
            { itemID = 77810, name = "High Value", qty = 5, netValue = 500000, tracked = true, inPortfolio = true },
            { itemID = 77811, name = "Low Value", qty = 2, netValue = 100000, tracked = true, inPortfolio = true },
        },
        [econ .. "|watchlist"] = {
            { itemID = 77801, name = "Mid Watchlist", qty = 3, netValue = 300000, tracked = false, inWatchlist = true },
        },
    }
    view._pickerScope = "watchlist"
    view._pickerSearch = ""
    view._pickerOffset = 0
    view.pickerModal:Show()
    SP._Render.filterPickerCandidates(view)
    SP._Render.paintPickerRowsOnly(view)
    view.pickerModal.rows[1]:Click("LeftButton")
    local portList = view._pickerRawCache[econ .. "|portfolio"]
    check(#portList == 3 and portList[1].itemID == 77810 and portList[2].itemID == 77801 and portList[3].itemID == 77811,
        "Watchlist->Portfolio insert keeps portList sorted by netValue desc (500k -> 300k -> 100k)")
    view.pickerModal:Hide()
    M.SetTracked(77801, false, econ)
    view._pickerRawCache = {}
    SP.Refresh({ econInfo = { effectiveKey = econ }, counts = {} })
end

-- #4: Light Mode chart hover readout pill uses crisp (0.89, 0.90, 0.94, 0.96) backdrop
do
    if MerchantMasterAPI and MerchantMasterAPI.SetSkin and Theme and Theme.SetMode then
        MerchantMasterAPI.SetSkin("standard")
        Theme.SetMode("light")
        local h1 = view.chartCard.plot.hits and view.chartCard.plot.hits[1]
        check(h1 and h1:IsShown() and type(h1:GetScript("OnEnter")) == "function",
            "Chart hit target[1] is active for Light Mode hover pill check")
        h1:GetScript("OnEnter")(h1)
        local bg = view.chartCard.plot.hoverPillBg and view.chartCard.plot.hoverPillBg._colorTexture
        check(type(bg) == "table"
            and math.abs(bg[1] - 0.89) < 0.001
            and math.abs(bg[2] - 0.90) < 0.001
            and math.abs(bg[3] - 0.94) < 0.001
            and math.abs(bg[4] - 0.96) < 0.001,
            "Standard Light chart hover pill uses crisp (0.89, 0.90, 0.94, 0.96) backdrop")
        h1:GetScript("OnLeave")(h1)
        Theme.SetMode("dark")
        MerchantMasterAPI.SetSkin("goblin")
    end
end

-- 15. DEGIRO Parity, English Labels, Shared Menu Search & Linked 24H Default Profits
do
    local function H_dayKey(d) return os.date("!%Y-%m-%d", d * 86400) end
    local origComp = Model and Model.Compute
    local origSnap = M.BuildSnapshot
    local compCalls, snapCalls = 0, 0
    if Model then
        Model.Compute = function(v, o)
            if v == "items" then compCalls = compCalls + 1 end
            return origComp(v, o)
        end
    end
    M.BuildSnapshot = function(...)
        snapCalls = snapCalls + 1
        return origSnap(...)
    end

    -- Verify fresh store + one-time legacy 'all' migration default to '24h', while explicit 'all' persists
    local freshSt = M.GetStore("FreshTest-Econ")
    check(freshSt.overviewPeriod == "24h" and freshSt._overviewDefault24hV1 == true,
        "15a: Fresh economy store defaults overviewPeriod='24h'")
    MerchantMasterDB.stockPortfolio["LegacyTest-Econ"] = { overviewPeriod = "all" }
    local migSt = M.GetStore("LegacyTest-Econ")
    check(migSt.overviewPeriod == "24h" and migSt._overviewDefault24hV1 == true,
        "15a: Legacy pre-migration store switches one-time default to overviewPeriod='24h'")
    migSt.overviewPeriod = "all"
    check(M.GetStore("LegacyTest-Econ").overviewPeriod == "all",
        "15a: Explicit 'all' choice persists once migrated")
    MerchantMasterDB.stockPortfolio["FreshTest-Econ"] = nil
    MerchantMasterDB.stockPortfolio["LegacyTest-Econ"] = nil

    SP.Layout(960, 640)
    M.GetStore("Normal-Horde").overviewPeriod = "24h"
    M.GetStore("Normal-Horde").chartMode = "return"
    SP._Render.paintAll(view)

    -- 15a. Overview [24H | All time] toggle drives Overview + Insights + Holdings with 0 BuildSnapshot / AM.Compute calls
    check(view.heroCard.periodBtns["24h"] ~= nil and view.heroCard.periodBtns.all ~= nil,
        "15a: heroCard exposes 24H and All time period buttons")
    check(view.heroCard.subLineFs:GetText() == "24H profit", "15a: 24H default overview shows '24H profit'")
    check(view.holdingsCard.periodTagFs and view.holdingsCard.periodTagFs:GetText() == "24H Profit",
        "15a: Holdings header periodTagFs defaults to '24H Profit'")
    local d24Txt = view.heroCard.dayBadge.label and view.heroCard.dayBadge.label:GetText() or ""
    check(d24Txt:find("1g 90s", 1, true) ~= nil and d24Txt:find("8%.7%%") ~= nil,
        "15a: 24H overview badge shows 24H profit (+1g 90s +8.7%), got " .. tostring(d24Txt))
    local row1_24h = view.holdingsCard.rows[1].plTop:GetText()
    check(row1_24h:find("1g 90s", 1, true) ~= nil,
        "15a: Holdings row 1 displays 24H profit (+1g 90s) when overviewPeriod='24h', got " .. tostring(row1_24h))

    view.heroCard.periodBtns.all:Click("LeftButton")
    check(M.GetStore("Normal-Horde").overviewPeriod == "all", "15a: Clicking All time switches overviewPeriod='all'")
    check(view.heroCard.subLineFs:GetText():find("All%-time profit") ~= nil,
        "15a: All time overview shows All-time profit subtitle")
    check(view.holdingsCard.periodTagFs:GetText() == "All-Time Profit",
        "15a: All time toggle switches Holdings periodTagFs to 'All-Time Profit'")
    local allBadgeTxt = view.heroCard.dayBadge.label and view.heroCard.dayBadge.label:GetText() or ""
    check(allBadgeTxt:find("7g", 1, true) ~= nil and allBadgeTxt:find("58%.3%%") ~= nil,
        "15a: All time overview badge shows all-time profit (+7g +58.3%), got " .. tostring(allBadgeTxt))
    local row1_all = view.holdingsCard.rows[1].plTop:GetText()
    check(row1_all:find("7g", 1, true) ~= nil and row1_all:find("58%.3%%") ~= nil,
        "15a: All time toggle switches Holdings row 1 to All-Time P/L (+7g (+58.3%)), got " .. tostring(row1_all))
    check(compCalls == 0 and snapCalls == 0,
        "15a: Overview 24H / All time toggle updates Overview, Insights & Holdings with 0 AM.Compute and 0 BuildSnapshot calls")

    -- Sort by Profit uses active overviewPeriod (24H vs All time)
    M.GetStore("Normal-Horde").sortCol = "profit"
    M.GetStore("Normal-Horde").sortAsc = false
    SP._Render.paintHoldings(view)
    check(view.holdingsCard.sortBtn:GetText() == "All Profit",
        "15a: Sort button displays 'All Profit' when overviewPeriod='all'")
    view.heroCard.periodBtns["24h"]:Click("LeftButton")
    check(view.holdingsCard.sortBtn:GetText() == "24H Profit",
        "15a: Sort button switches to '24H Profit' when overviewPeriod='24h'")
    M.GetStore("Normal-Horde").sortCol = "value"
    SP._Render.paintHoldings(view)

    -- Shared main menu search (no duplicate right searchBox) + clearHostSearch preserved across Refresh
    check(view.holdingsCard.searchBox == nil, "15a: Duplicate right-side Holdings searchBox removed cleanly")
    local function btnLabel(b)
        local t = (b.GetText and b:GetText()) or ""
        if t == "" and b.fs and b.fs.GetText then t = b.fs:GetText() or "" end
        return tostring(t)
    end
    local mRetTxt = btnLabel(view.chartCard.modeBtns["return"])
    local gTitleTxt = tostring(view.gakModal.titleFs:GetText())
    local btnGakTxt = btnLabel(view.insightCard.btnGak)
    local gakLblTxt = tostring(view.insightCard.bePanel.gakLblFs:GetText())
    check(mRetTxt == "Return"
        and gTitleTxt:find("Avg Cost", 1, true) ~= nil
        and gTitleTxt:find("GAK", 1, true) == nil
        and btnGakTxt == "Edit Cost"
        and gakLblTxt == "Cost:",
        string.format("15a: English labels used across Return chart toggle, Cost focus panel, and Avg Cost modal (ret=%q title=%q btn=%q lbl=%q)",
            mRetTxt, gTitleTxt, btnGakTxt, gakLblTxt))

    SP.Refresh({ econInfo = { effectiveKey = "Normal-Horde" }, counts = {}, search = "salt" })
    check(#(view._filteredRows or {}) == 1 and view._filteredRows[1].itemID == 4289,
        "15a: Main menu search='salt' filters Holdings to 1 row (Salt)")
    app.ui.searchBox:SetText("salt")
    view.holdingsCard.resetBtn:Click("LeftButton")
    check((view._searchQuery or "") == "" and (app.ui.searchBox:GetText() or "") == "",
        "15a: Holdings Reset button clears shared main menu search even after SP.Refresh replaced ctx")
    SP.Refresh({ econInfo = { effectiveKey = "Normal-Horde" }, counts = {}, search = "" })

    -- 15b. Smooth continuous 2px non-overlapping area fill in Return & Portfolio Value with 0 bars
    view.chartCard.tfBtns["7d"]:Click("LeftButton")
    view.chartCard.modeBtns["return"]:Click("LeftButton")
    local plot = view.chartCard.plot
    local shownStrips, shownRetBars, shownRetCurves, prevXR, overlapBad = 0, 0, 0, nil, false
    for i = 1, #plot.fillStrips do
        local stp = plot.fillStrips[i]
        if stp:IsShown() then
            shownStrips = shownStrips + 1
            if prevXR ~= nil and (stp._xL or 0) < prevXR then
                overlapBad = true
            end
            prevXR = stp._xR
        end
    end
    for _, b in ipairs(plot.bars or {}) do
        if b:IsShown() then shownRetBars = shownRetBars + 1 end
    end
    for _, seg in ipairs(plot.curveSegs or {}) do
        if seg:IsShown() then shownRetCurves = shownRetCurves + 1 end
    end
    check(shownStrips >= 80 and not overlapBad,
        string.format("15b: Smooth area fill renders >=80 pixel-snapped non-overlapping strips (shown=%d, overlap=%s)",
            shownStrips, tostring(overlapBad)))
    check(shownRetBars == 0 and shownRetCurves > 0,
        string.format("15b: Return mode hides ALL plot.bars while rendering smooth curveSegs (bars=%d, segs=%d)",
            shownRetBars, shownRetCurves))

    -- Verify infoBtn tooltip describes curve + gradient fill instead of period bars
    if view.chartCard.infoBtn and view.chartCard.infoBtn:GetScript("OnEnter") then
        view.chartCard.infoBtn:GetScript("OnEnter")(view.chartCard.infoBtn)
        local infoJoined = table.concat((_G.GameTooltip and _G.GameTooltip._lines) or {}, "\n")
        check(infoJoined:find("green/red curve", 1, true) ~= nil
            and infoJoined:find("bars show each period", 1, true) == nil,
            "15b: infoBtn tooltip describes green/red curve and gradient fill instead of bars")
        if view.chartCard.infoBtn:GetScript("OnLeave") then
            view.chartCard.infoBtn:GetScript("OnLeave")(view.chartCard.infoBtn)
        end
    end

    -- Verify 0 runtime frame/texture/line allocations on repeated paintChart redraws (both Return & Value modes)
    do
        local allocF, allocT, allocL = 0, 0, 0
        local origCF = _G.CreateFrame
        local origCT = plot.CreateTexture
        local origCL = plot.CreateLine
        _G.CreateFrame = function(...) allocF = allocF + 1; return origCF(...) end
        plot.CreateTexture = function(self, ...) allocT = allocT + 1; return origCT(self, ...) end
        plot.CreateLine = function(self, ...) allocL = allocL + 1; return origCL(self, ...) end
        M.GetStore("Normal-Horde").chartMode = "return"
        SP._Render.paintChart(view)
        SP._Render.paintChart(view)
        M.GetStore("Normal-Horde").chartMode = "value"
        SP._Render.paintChart(view)
        M.GetStore("Normal-Horde").chartMode = "return"
        SP._Render.paintChart(view)
        _G.CreateFrame = origCF
        plot.CreateTexture = origCT
        plot.CreateLine = origCL
        check(allocF == 0 and allocT == 0 and allocL == 0,
            string.format("15b: Repeated paintChart redraws allocate 0 frames/textures/lines (f=%d, t=%d, l=%d)",
                allocF, allocT, allocL))
    end

    -- 15c. Independent Rendement TWR vs ALL GAK + deposit immunity
    if Store and Store.db then
        local dayBuy = H_dayKey(FIXED_DAY - 2)
        Store.db.days = Store.db.days or {}
        Store.db.days[dayBuy] = {
            r = {
                { time = (FIXED_DAY - 2) * 86400 + 3600, char = "Normal-Horde-Forever-Hero", econ = "Normal-Horde",
                  type = "AH_BUY", where = "Auction House", itemID = 13444, qty = 5, unit = 12000, total = -60000, extra = {} },
            },
        }
        local twr7 = M.BuildReturnSeries(view._snapshot.rows, "7d", "Normal-Horde", true, FIXED_NOW)
        check(twr7.returnBasisMode == "twr" and approx(twr7.points[1].returnPct, 0, 0.001),
            "15c: 7d Rendement starts cleanly at 0% TWR despite mid-window AH_BUY")
        -- Day FIXED_DAY - 2 had flat price vs FIXED_DAY - 3 -> TWR stepReturnDelta stays ~0% despite +5 qty buy!
        local buyStep = twr7.points[5]
        check(buyStep ~= nil and math.abs(buyStep.stepReturnDelta or 99) < 0.01,
            "15c: Mid-window AH_BUY of +5 units produces 0% fake spike in Rendement TWR (got " .. tostring(buyStep and buyStep.stepReturnDelta) .. ")")

        -- 15d. Return hover keeps all bars hidden & dims future curve/strips right of cursor; hideChartHover restores
        local hit2 = plot.hits[2]
        if hit2 and hit2:IsShown() then
            hit2:GetScript("OnEnter")(hit2)
            local futureDimmed = false
            local hoverBarsShown = 0
            for _, b in ipairs(plot.bars or {}) do
                if b:IsShown() then hoverBarsShown = hoverBarsShown + 1 end
            end
            for _, seg in ipairs(plot.curveSegs or {}) do
                if seg:IsShown() and (seg._midX or 0) > (hit2._px or 0) + 1 then
                    local vc = seg._vertexColor
                    if vc and math.abs(vc[1] - 0.50) < 0.05 and math.abs(vc[2] - 0.54) < 0.05 then
                        futureDimmed = true
                        break
                    end
                end
            end
            check(futureDimmed and hoverBarsShown == 0,
                "15d: Hovering earlier Return point dims future curve segments while keeping 0 bars shown")
            hit2:GetScript("OnLeave")(hit2)
        end

        -- 15e. Portfolio Value Total vs Stocks scope (sky-blue curve, smooth fill to y=0, zero bars, zero zeroLine, deposit step-up)
        Store.db.snaps = Store.db.snaps or {}
        Store.db.snaps["Normal-Horde-Forever-Hero"] = {
            [H_dayKey(FIXED_DAY - 6)] = { gold = 100000, items = 171000, listed = 0, econ = "Normal-Horde" },
            [H_dayKey(FIXED_DAY - 3)] = { gold = 600000, items = 190000, listed = 0, econ = "Normal-Horde" },
            [H_dayKey(FIXED_DAY)]     = { gold = 650000, items = 237500, listed = 0, econ = "Normal-Horde" },
        }
        if Model and Model.Invalidate then Model.Invalidate() end
        M.GetStore("Normal-Horde").valueScope = "total"
        snapCalls = 0
        compCalls = 0
        SP.Refresh({ econInfo = { effectiveKey = "Normal-Horde" }, counts = {} })
        compCalls = 0
        snapCalls = 0

        view.chartCard.modeBtns.value:Click("LeftButton")
        check(view.chartCard.valueScopeTrack:IsShown(), "15e: Portfolio Value mode reveals [Total | Stocks] toggle")
        local valBarsShown = 0
        for _, b in ipairs(plot.bars or {}) do if b:IsShown() then valBarsShown = valBarsShown + 1 end end
        check(valBarsShown == 0 and not plot.zeroLine:IsShown(),
            "15e: Portfolio Value mode hides ALL delta bars and zeroLine")
        local valSeriesTotal = view._snapshot.chart.valueSeries
        check(valSeriesTotal and valSeriesTotal.valueScope == "total" and valSeriesTotal.points[1].value == 271000 and valSeriesTotal.points[4].value == 790000,
            "15e: Total Portfolio Value tracks canonical DB.snaps (271000c -> 790000c deposit step-up)")
        check(view.chartCard.periodLblFs:GetText():find("Account", 1, true) ~= nil,
            "15e: Total scope periodLblFs shows '| Account'")

        -- Toggle Total -> Stocks without calling AM.Compute('items') or BuildSnapshot
        view.chartCard.valueScopeBtns.stocks:Click("LeftButton")
        check(compCalls == 0 and snapCalls == 0,
            "15e: [Total | Stocks] toggle runs with 0 AM.Compute and 0 BuildSnapshot calls")
        check(M.GetStore("Normal-Horde").valueScope == "stocks" and view._snapshot.chart.valueSeries.valueScope == "stocks",
            "15e: Stocks toggle switches chart.valueSeries to stocks scope")
        local stocksS = view._snapshot.chart.valueSeries
        -- Stocks Series reflects ledger +5 buy step-up: Day 1 qty=5 (13444 had 10 at end, -5 bought at FIXED_DAY-2 => 5 earlier!)
        check(stocksS.points[1].value < stocksS.points[7].value and (stocksS.points[5].capitalFlow or 0) > 0,
            "15e: Stocks Portfolio Value records positive capitalFlow on AH_BUY day and grows with holdings")
        check(view.chartCard.periodLblFs:GetText():find("Stocks", 1, true) ~= nil,
            "15e: Stocks scope periodLblFs shows '| Stocks'")

        -- Switching back to Rendement hides valueScopeTrack
        view.chartCard.modeBtns["return"]:Click("LeftButton")
        check(not view.chartCard.valueScopeTrack:IsShown(), "15e: Rendement mode hides [Total | Stocks] toggle")

        -- Clean up added snaps/days
        Store.db.snaps["Normal-Horde-Forever-Hero"] = nil
        Store.db.days[dayBuy] = nil
        if Model and Model.Invalidate then Model.Invalidate() end
        M.GetStore("Normal-Horde").valueScope = "total"
    end

    -- Fallback to Stocks when DB.snaps empty even when requestedScope=='total'
    local emptyVal = M.BuildPortfolioValueSeries(view._snapshot.rows, "7d", "Normal-Horde", "total", true, FIXED_NOW)
    check(emptyVal.requestedScope == "total" and emptyVal.usedFallback == true and emptyVal.valueScope == "stocks",
        "15f: Empty DB.snaps gracefully falls back to Stocks scope cleanly")

    if Model and origComp then Model.Compute = origComp end
    M.BuildSnapshot = origSnap
end

-- 16. Wave 1 Regression Suite: Dead Code, Lazy BuildPerformanceSeries, skipTrend, Return Math, Cache Version, Econ Guard, Hover Tint & Tiebreakers
do
    -- W1.3: Dead SP.OpenPicker removed
    check(SP.OpenPicker == nil, "W1.3: Dead SP.OpenPicker removed")

    -- W1.5a: BuildPerformanceSeries computes ONLY the active chartMode series
    do
        local origRet = M.BuildReturnSeries
        local origVal = M.BuildPortfolioValueSeries
        local retCalls, valCalls = 0, 0
        M.BuildReturnSeries = function(...)
            retCalls = retCalls + 1
            return origRet(...)
        end
        M.BuildPortfolioValueSeries = function(...)
            valCalls = valCalls + 1
            return origVal(...)
        end
        local openRows = {}
        for _, r in ipairs(view._snapshot and view._snapshot.rows or {}) do
            if r.isOpen then openRows[#openRows + 1] = r end
        end
        local cRet = M.BuildPerformanceSeries(openRows, "7d", "Normal-Horde", true, FIXED_NOW, "total", "return")
        check(retCalls == 1 and valCalls == 0 and cRet.returnSeries ~= nil and cRet.valueSeries == nil,
            "W1.5a: BuildPerformanceSeries(chartMode='return') computes ONLY returnSeries")
        retCalls, valCalls = 0, 0
        local cVal = M.BuildPerformanceSeries(openRows, "7d", "Normal-Horde", true, FIXED_NOW, "total", "value")
        check(valCalls == 1 and retCalls == 0 and cVal.valueSeries ~= nil and cVal.returnSeries == nil,
            "W1.5a: BuildPerformanceSeries(chartMode='value') computes ONLY valueSeries")

        -- Toggling mode in UI lazy-builds the missing series on demand without BuildSnapshot
        M.GetStore("Normal-Horde").chartMode = "return"
        SP.Refresh({ econInfo = { effectiveKey = "Normal-Horde" }, counts = {} })
        check(view._snapshot.chart.returnSeries ~= nil and view._snapshot.chart.valueSeries == nil,
            "W1.5a: Initial return-mode snapshot leaves chart.valueSeries nil until toggled")
        valCalls = 0
        view.chartCard.modeBtns.value:Click("LeftButton")
        check(valCalls == 1 and view._snapshot.chart.valueSeries ~= nil,
            "W1.5a: Clicking Value pill lazy-builds chart.valueSeries once")
        view.chartCard.modeBtns["return"]:Click("LeftButton")
        M.BuildReturnSeries = origRet
        M.BuildPortfolioValueSeries = origVal
    end

    -- W1.5b: BuildRawCandidates uses price-only lookup (skipTrend=true -> 0 GetItemTrend24h calls)
    do
        local trendCalls = 0
        local origTrend = ns.MarketScan.GetItemTrend24h
        ns.MarketScan.GetItemTrend24h = function(...)
            trendCalls = trendCalls + 1
            return origTrend(...)
        end
        local rawCands = M.BuildRawCandidates({ econKey = "Normal-Horde", scope = "portfolio" })
        ns.MarketScan.GetItemTrend24h = origTrend
        check(trendCalls == 0 and #rawCands > 0,
            "W1.5b: BuildRawCandidates skips 24h trend lookups (0 GetItemTrend24h calls, got " .. tostring(trendCalls) .. ")")
    end

    -- W1.5c: BuildReturnSeries ALL-timeframe GAK compares against qCur * gak & TWR qPrev==0 avoids phantom Day-1 gain
    do
        local prevSnap = ns.Pricing.GetItemSnapshotHist7d
        local prevCanon = ns.GetCanonicalItemPrice
        local prevIter = Store and Store.IterDays
        local dayBuy = FIXED_DAY - 2 -- step 5 of 7d (firstIdx = FIXED_DAY - 6)
        ns.Pricing.GetItemSnapshotHist7d = function(id)
            if id == 77701 then
                return {
                    prices = {
                        [FIXED_DAY - 6] = 10000,
                        [FIXED_DAY - 5] = 10000,
                        [FIXED_DAY - 4] = 10000,
                        [FIXED_DAY - 3] = 10000,
                        [FIXED_DAY - 2] = 20000, -- jumped 2x on buy day while qPrev == 0!
                        [FIXED_DAY - 1] = 22000, -- +10% after owning!
                        [FIXED_DAY]     = 22000,
                    },
                }
            end
            return nil
        end
        if Store then
            Store.IterDays = function(_, _, cb)
                cb("2026-11-29", {
                    { itemID = 77701, type = "AH_BUY", qty = 10, time = dayBuy * 86400 + 3600, econ = "Normal-Horde" },
                })
            end
        end
        local syntheticOpen = {
            {
                itemID = 77701,
                name = "Phantom Guard Herb",
                qty = 10,
                ahUnit = 22000,
                gak = 20000,
                investedCost = 200000,
                netValue = 209000, -- 10 * 22000 * 0.95
                grossValue = 220000,
                isOpen = true,
            },
        }
        -- TWR 7d: Days 1-4 qty=0, Day 5 (step 5) bought 10 while qPrev=0 -> step 5 return MUST be 0% (no phantom +100% Day-1 gain!)
        local twr7 = M.BuildReturnSeries(syntheticOpen, "7d", "Normal-Horde", true, FIXED_NOW)
        check(approx(twr7.points[5].stepReturnDelta, 0, 0.001),
            "W1.5c: TWR qPrev==0 yields 0% stepReturnDelta on entry day (no phantom gain), got " .. tostring(twr7.points[5].stepReturnDelta))
        check(approx(twr7.points[6].stepReturnDelta, 10.0, 0.05),
            "W1.5c: TWR measures genuine +10% gain on day after purchase, got " .. tostring(twr7.points[6].stepReturnDelta))
        check(approx(twr7.headlineReturnPct, 10.0, 0.05),
            "W1.5c: Cumulative TWR equals +10% instead of phantom +120%, got " .. tostring(twr7.headlineReturnPct))

        -- ALL GAK: Days 1-4 qty=0 -> stepGakCost=0 -> 0% / 0c (NOT -100% / -200000c!)
        local allGak = M.BuildReturnSeries(syntheticOpen, "all", "Normal-Horde", true, FIXED_NOW)
        check(allGak.returnBasisMode == "gak", "W1.5c: ALL timeframe uses GAK basis")
        check(allGak.points[1].profitCopper == 0 and approx(allGak.points[1].returnPct, 0, 0.001),
            "W1.5c: ALL GAK day with qCur==0 reports 0c / 0% (not -totalGakCost), got " .. tostring(allGak.points[1].profitCopper))
        check(allGak.points[#allGak.points].profitCopper == 9000 and approx(allGak.headlineReturnPct, 4.5, 0.05),
            "W1.5c: ALL GAK final day matches true +9000c / +4.5% ROI")

        ns.Pricing.GetItemSnapshotHist7d = prevSnap
        ns.GetCanonicalItemPrice = prevCanon
        if Store then Store.IterDays = prevIter end
    end

    -- W1.5d: GetItemStatsCache when Store.version == nil & econKey guard on GetEffectivePrice
    do
        if Store and Model then
            local prevVer, prevAccVer = Store.version, Store.accountingVersion
            local prevComp = Model.Compute
            local calls = 0
            Model.Compute = function(vn, opts)
                if vn == "items" then calls = calls + 1 end
                return prevComp(vn, opts)
            end
            M.Invalidate("Normal-Horde")
            Store.version = nil
            Store.accountingVersion = 10
            M.GetItemStatsCache("Normal-Horde")
            check(calls == 1, "W1.5d: GetItemStatsCache computes with Store.version=nil, accountingVersion=10")
            Store.accountingVersion = 11
            M.GetItemStatsCache("Normal-Horde")
            check(calls == 2, "W1.5d: Incrementing Store.accountingVersion while Store.version==nil invalidates cache")
            Store.accountingVersion = nil
            M.GetItemStatsCache("Normal-Horde")
            M.GetItemStatsCache("Normal-Horde")
            check(calls == 4, "W1.5d: Both version and accountingVersion nil never reuses stale cache")
            Store.version = prevVer
            Store.accountingVersion = prevAccVer
            Model.Compute = prevComp
        end

        local prevCan = ns.GetCanonicalItemPrice
        local prevMkt = ns.GetItemMarketPrice
        local prevLive = ns.QueryLiveAH
        local prevEff = ns.GetEffectivePrice
        ns.GetCanonicalItemPrice = function() return nil end
        ns.GetItemMarketPrice = function() return nil end
        ns.QueryLiveAH = function() return nil end
        ns.GetEffectivePrice = function() return 99999 end
        local pOther = M.ResolvePriceAndTrend24h(13444, "Hardcore-Alliance", FIXED_NOW, true)
        local pActive = M.ResolvePriceAndTrend24h(13444, "Normal-Horde", FIXED_NOW, true)
        ns.GetCanonicalItemPrice = prevCan
        ns.GetItemMarketPrice = prevMkt
        ns.QueryLiveAH = prevLive
        ns.GetEffectivePrice = prevEff
        check(pOther == nil, "W1.5d: GetEffectivePrice fallback blocked for non-active economy (got " .. tostring(pOther) .. ")")
        check(pActive == 99999, "W1.5d: GetEffectivePrice fallback allowed for active economy")
    end

    -- W1.5e: Hover updates gradient tint ONLY for _midX > px without calling paintSmoothAreaFill (0 geometry churn, cached colors)
    do
        local geoCalls, gradCalls, ccCalls = 0, 0, 0
        local origCC = _G.CreateColor
        _G.CreateColor = function(r, g, b, a)
            ccCalls = ccCalls + 1
            return { r = r, g = g, b = b, a = a }
        end
        M.GetStore("Normal-Horde").chartMode = "return"
        SP.Refresh({ econInfo = { effectiveKey = "Normal-Horde" }, counts = {} })
        ccCalls = 0
        local plot = view.chartCard.plot
        local strips = plot.fillStrips or {}
        local origClear, origSize, origGrad = {}, {}, {}
        for i = 1, #strips do
            local stp = strips[i]
            origClear[i] = stp.ClearAllPoints
            origSize[i] = stp.SetSize
            origGrad[i] = stp.SetGradient
            stp.ClearAllPoints = function(self) geoCalls = geoCalls + 1; return origClear[i](self) end
            stp.SetSize = function(self, ...) geoCalls = geoCalls + 1; return origSize[i](self, ...) end
            stp.SetGradient = function(self, ...) gradCalls = gradCalls + 1; return true end
        end
        local hit2 = plot.hits[2]
        local hit4 = plot.hits[4]
        if hit2 and hit2:IsShown() and hit4 and hit4:IsShown() then
            hit2:GetScript("OnEnter")(hit2)
            local ccAfterFirst = ccCalls
            local gradAfterFirst = gradCalls
            local dimmedRight, dimmedLeft = 0, 0
            for i = 1, #strips do
                local stp = strips[i]
                if stp:IsShown() and stp._midX then
                    if stp._midX > (hit2._px or 0) then
                        if stp._isFutureDimmed then dimmedRight = dimmedRight + 1 end
                    else
                        if stp._isFutureDimmed then dimmedLeft = dimmedLeft + 1 end
                    end
                end
            end
            check(geoCalls == 0, "W1.5e: Hover never calls ClearAllPoints/SetSize on fillStrips (no paintSmoothAreaFill), got " .. tostring(geoCalls))
            check(gradAfterFirst > 0 and dimmedRight > 0 and dimmedLeft == 0,
                "W1.5e: Hover dims only strips with _midX > px")
            -- Moving hover to another point reuses cached color objects (0 new CreateColor calls)
            hit4:GetScript("OnEnter")(hit4)
            check(ccCalls == ccAfterFirst and geoCalls == 0,
                "W1.5e: Subsequent hover move reuses cached gradient color objects with 0 CreateColor and 0 geometry calls")
            hit4:GetScript("OnLeave")(hit4)
            local anyDimmedAfterLeave = false
            for i = 1, #strips do
                if strips[i]._isFutureDimmed then anyDimmedAfterLeave = true; break end
            end
            check(not anyDimmedAfterLeave and geoCalls == 0,
                "W1.5e: Hover leave restores dimmed strips cleanly with 0 geometry calls")
        end
        for i = 1, #strips do
            strips[i].ClearAllPoints = origClear[i]
            strips[i].SetSize = origSize[i]
            strips[i].SetGradient = origGrad[i]
        end
        _G.CreateColor = origCC
    end

    -- W1.5f: Deterministic itemID/key tiebreakers in FilterAndSortRows
    do
        local tiedRows = {
            { itemID = 300, key = "k3", name = "Duplicate Herb", isOpen = true, netValue = 0, dayDelta = nil },
            { itemID = 100, key = "k1", name = "Duplicate Herb", isOpen = true, netValue = 0, dayDelta = nil },
            { itemID = 200, key = "k2", name = "duplicate herb", isOpen = true, netValue = 0, dayDelta = nil },
        }
        local sorted = M.FilterAndSortRows(tiedRows, { statusFilter = "open", sortCol = "dayDelta", sortAsc = true })
        check(sorted[1].itemID == 100 and sorted[2].itemID == 200 and sorted[3].itemID == 300,
            "W1.5f: FilterAndSortRows breaks nil+name ties deterministically by itemID")
    end

    -- R2 Regression Suite (Tasks 3-4)
    -- R2.4a: Dead H.applyVerticalGradient removed
    check(SP._H and SP._H.applyVerticalGradient == nil, "R2.4a: Dead H.applyVerticalGradient removed")

    -- R2.4b: paintChart calls hideChartHover on every redraw (not only #pts == 0) + _isFutureDimmed cleared
    do
        M.GetStore("Normal-Horde").chartMode = "return"
        SP._Render.paintChart(view)
        local plot = view.chartCard and view.chartCard.plot
        local hit2 = plot and plot.hits and plot.hits[2]
        if hit2 and hit2:IsShown() then
            hit2:GetScript("OnEnter")(hit2)
            check(plot.hoverLine:IsShown() and plot.hoverPillBg:IsShown() and plot._isFutureDimmed == true,
                "R2.4b: Chart hover activates crosshair, pill, and _isFutureDimmed")
            SP._Render.paintChart(view)
            check(not plot.hoverLine:IsShown() and not plot.hoverPillBg:IsShown() and plot._isFutureDimmed == false,
                "R2.4b: paintChart redraw with #pts > 0 hides stale hover visuals and clears _isFutureDimmed")
        end
    end

    -- R2.4c: Split-Min leftW >= 392 across 700..720px + 1136px Baron & 1140px Apple layout safety
    do
        for _, w in ipairs({ 700, 710, 719, 720 }) do
            SP.Layout(w, 620)
            check(view._layoutMode == "split" and (view._leftColW or 0) >= 392 and (view._rightColW or 0) >= 300,
                string.format("R2.4c: Split-Min w=%d clamps leftW=%d >= 392 and rightW=%d >= 300",
                    w, view._leftColW or 0, view._rightColW or 0))
        end
        for _, w in ipairs({ 1136, 1140 }) do
            SP.Layout(w, 660)
            check(view._layoutMode == "split" and (view._leftColW or 0) >= 600 and (view._rightColW or 0) >= 500,
                string.format("R2.4c: Wide layout w=%d stays split cleanly (leftW=%d, rightW=%d)",
                    w, view._leftColW or 0, view._rightColW or 0))
        end
        SP.Layout(960, 620)
    end

    -- R2.4d: view._focusSeries cached across resizes & theme repaints; rebuilt when focus timeframe changes
    do
        local firstRow = view._filteredRows and view._filteredRows[1]
        if firstRow then
            SP._Render.selectRow(view, firstRow.itemID)
            local focusBuildCalls = 0
            local origBuildFocus = M.BuildItemFocusSeries
            M.BuildItemFocusSeries = function(...)
                focusBuildCalls = focusBuildCalls + 1
                return origBuildFocus(...)
            end
            SP.Layout(980, 640)
            SP._Render.paintAll(view, true)
            check(focusBuildCalls == 0,
                "R2.4d: Resize and theme repaint reuse cached view._focusSeries (0 BuildItemFocusSeries calls, got " .. tostring(focusBuildCalls) .. ")")
            view._focusTimeframe = (view._focusTimeframe == "24h") and "7d" or "24h"
            SP._Render.paintInsightCard(view)
            check(focusBuildCalls == 1,
                "R2.4d: Switching focus timeframe invalidates cache and calls BuildItemFocusSeries once (got " .. tostring(focusBuildCalls) .. ")")
            M.BuildItemFocusSeries = origBuildFocus
        end
    end

    -- R2.4e: rf.data mutated in-place across paintRowsOnly repaints (same table identity)
    do
        local rf1 = view.holdingsCard and view.holdingsCard.rows and view.holdingsCard.rows[1]
        if rf1 and rf1._row then
            local refBefore = rf1.data
            SP._Render.paintRowsOnly(view)
            check(type(refBefore) == "table" and rf1.data == refBefore and rf1.data.itemID == rf1._row.itemID,
                "R2.4e: paintRowsOnly mutates rf.data in-place without allocating a new table per row")
        end
    end

    -- R3 #7: bindEscapeClose keeps propagate=false across Esc-triggered OnHide without locking WASD
    do
        local origCombat = _G.InCombatLockdown
        _G.InCombatLockdown = function() return false end
        for _, spec in ipairs({
            { modal = view.pickerModal, label = "pickerModal" },
            { modal = view.gakModal, label = "gakModal" },
        }) do
            local m = spec.modal
            check(m ~= nil, "R3 #7: " .. spec.label .. " exists")
            if m then
                m:Show()
                check(m:IsShown() and m.keyboard == true and m.propagate == true,
                    "R3 #7: " .. spec.label .. " enables keyboard with propagate=true on Show (WASD safe)")
                m:GetScript("OnKeyDown")(m, "W")
                check(m:IsShown() and m.propagate == true,
                    "R3 #7: " .. spec.label .. " keeps propagate=true on non-ESCAPE key 'W'")
                m:GetScript("OnKeyDown")(m, "ESCAPE")
                check(not m:IsShown() and m.keyboard == false and m.propagate == false and m._escConsumed == false,
                    "R3 #7: " .. spec.label .. " ESC consumes key (propagate=false through OnHide) and disables keyboard (got kb="
                    .. tostring(m.keyboard) .. ", prop=" .. tostring(m.propagate) .. ")")
                -- Re-opening restores propagate=true so WASD is never locked
                m:Show()
                check(m:IsShown() and m.keyboard == true and m.propagate == true,
                    "R3 #7: " .. spec.label .. " re-Show restores propagate=true and keyboard=true")
                -- Non-Esc close (X / Done button) resets propagate=true and disables keyboard
                m:Hide()
                check(not m:IsShown() and m.keyboard == false and m.propagate == true,
                    "R3 #7: " .. spec.label .. " non-Esc Hide disables keyboard and resets propagate=true")
            end
        end
        _G.InCombatLockdown = origCombat
    end

    -- W2.1: focusPlot with 90 ALL daily points reaches >= 98% of fPlotW without mid-chart truncation
    do
        local firstRow = view._filteredRows and view._filteredRows[1]
        if firstRow then
            local pts90 = {}
            local gak = 12000
            for i = 1, 90 do
                local osc = ((i % 4 == 0) and 2200 or ((i % 4 == 2) and -1800 or 400))
                local p = gak + osc + i * 12
                pts90[i] = {
                    label = string.format("D%02d", i),
                    price = p,
                    vsGak = p - gak,
                    vsGakPct = ((p - gak) / gak) * 100,
                }
            end
            local prevFocusSeries = view._focusSeries
            local prevFocusKey = view._focusSeriesKey
            local prevFocusTf = view._focusTimeframe
            view._selectedItemID = firstRow.itemID
            view._focusTimeframe = "all"
            view._focusSeries = {
                itemID = firstRow.itemID,
                timeframe = "all",
                gak = gak,
                minPrice = 9000,
                maxPrice = 16000,
                points = pts90,
            }
            view._focusSeriesKey = tostring(firstRow.itemID) .. "|all|" .. tostring(view._econ) .. "|" .. tostring(firstRow.gak or 0) .. "|1"
            SP._Render.paintInsightFocus(view, firstRow)

            local fPlot = view.insightCard.focusPlot
            local fPlotW = math.max(120, (fPlot.GetWidth and fPlot:GetWidth()) or 280)
            local lastCurveX, shownSegs = 0, 0
            for _, seg in ipairs(fPlot.curveSegs or {}) do
                if seg:IsShown() then
                    shownSegs = shownSegs + 1
                    local ep = seg._endPoint
                    local ex = (ep and tonumber(ep[3])) or seg._midX or 0
                    if ex > lastCurveX then lastCurveX = ex end
                end
            end
            local lastStripX = 0
            for _, stp in ipairs(fPlot.fillStrips or {}) do
                if stp:IsShown() and (stp._xR or 0) > lastStripX then
                    lastStripX = stp._xR
                end
            end
            check(shownSegs > 0 and lastCurveX >= fPlotW * 0.98,
                string.format("W2.1: focusPlot 90-pt ALL curve reaches >=98%% of fPlotW (lastCurveX=%.1f, fPlotW=%.1f, segs=%d)",
                    lastCurveX, fPlotW, shownSegs))
            check(lastStripX >= fPlotW * 0.98,
                string.format("W2.1: focusPlot 90-pt ALL fillStrips cover full width (lastStripX=%.1f, fPlotW=%.1f)",
                    lastStripX, fPlotW))

            -- W2.2a: n=1 single point at rest in paintInsightFocus renders centered singleDot with 0 redraw allocs
            local allocF, allocT, allocL = 0, 0, 0
            local origCF, origCT, origCL = _G.CreateFrame, fPlot.CreateTexture, fPlot.CreateLine
            _G.CreateFrame = function(...) allocF = allocF + 1; return origCF(...) end
            fPlot.CreateTexture = function(self, ...) allocT = allocT + 1; return origCT(self, ...) end
            fPlot.CreateLine = function(self, ...) allocL = allocL + 1; return origCL(self, ...) end
            view._focusSeries = {
                itemID = firstRow.itemID,
                timeframe = "24h",
                gak = gak,
                minPrice = 13500,
                maxPrice = 13500,
                points = { { label = "Now", price = 13500, vsGak = 1500, vsGakPct = 12.5 } },
            }
            SP._Render.paintInsightFocus(view, firstRow)
            _G.CreateFrame, fPlot.CreateTexture, fPlot.CreateLine = origCF, origCT, origCL
            local fSegs1, fStrips1 = 0, 0
            for _, seg in ipairs(fPlot.curveSegs or {}) do if seg:IsShown() then fSegs1 = fSegs1 + 1 end end
            for _, stp in ipairs(fPlot.fillStrips or {}) do if stp:IsShown() then fStrips1 = fStrips1 + 1 end end
            check(fPlot.singleDot and fPlot.singleDot:IsShown() and fPlot.singleHalo and fPlot.singleHalo:IsShown()
                and fSegs1 == 0 and fStrips1 == 0 and not fPlot.emptyFs:IsShown()
                and allocF == 0 and allocT == 0 and allocL == 0,
                string.format("W2.2a: focusPlot n=1 shows resting singleDot/Halo with 0 segs/strips/allocs (f=%d, t=%d, l=%d)",
                    allocF, allocT, allocL))

            view._focusSeries = prevFocusSeries
            view._focusSeriesKey = prevFocusKey
            view._focusTimeframe = prevFocusTf
            SP._Render.paintInsightFocus(view, firstRow)
            check(not fPlot.singleDot:IsShown() and not fPlot.singleHalo:IsShown(),
                "W2.2a: focusPlot hides singleDot/Halo when returning to multi-point series")
        end
    end

    -- W2.2b: n=1 single point at rest in paintChart renders centered singleDot/Halo with 0 redraw allocs
    do
        local plot = view.chartCard.plot
        local origChart = view._snapshot.chart
        local onePtChart = {
            returnSeries = {
                returnBasisMode = "twr",
                headlineReturnPct = 4.5,
                headlineProfitCopper = 50000,
                minRet = 4.5,
                maxRet = 4.5,
                points = { { label = "Today", returnPct = 4.5, profitCopper = 50000, stepReturnDelta = 4.5, value = 1050000 } },
            },
            valueSeries = {
                valueScope = "total",
                headlineValue = 1050000,
                headlineValueDelta = 0,
                headlineValuePct = 0,
                minVal = 1050000,
                maxVal = 1050000,
                points = { { label = "Today", value = 1050000, stepValueDelta = 0 } },
            },
        }
        view._snapshot.chart = onePtChart
        local allocF, allocT, allocL = 0, 0, 0
        local origCF, origCT, origCL = _G.CreateFrame, plot.CreateTexture, plot.CreateLine
        _G.CreateFrame = function(...) allocF = allocF + 1; return origCF(...) end
        plot.CreateTexture = function(self, ...) allocT = allocT + 1; return origCT(self, ...) end
        plot.CreateLine = function(self, ...) allocL = allocL + 1; return origCL(self, ...) end

        M.GetStore("Normal-Horde").chartMode = "return"
        SP._Render.paintChart(view)
        local retSingleOk = plot.singleDot and plot.singleDot:IsShown() and plot.singleHalo and plot.singleHalo:IsShown()
        M.GetStore("Normal-Horde").chartMode = "value"
        SP._Render.paintChart(view)
        local valSingleOk = plot.singleDot and plot.singleDot:IsShown() and plot.singleHalo and plot.singleHalo:IsShown()

        _G.CreateFrame, plot.CreateTexture, plot.CreateLine = origCF, origCT, origCL
        local segs1, strips1, bars1 = 0, 0, 0
        for _, seg in ipairs(plot.curveSegs or {}) do if seg:IsShown() then segs1 = segs1 + 1 end end
        for _, stp in ipairs(plot.fillStrips or {}) do if stp:IsShown() then strips1 = strips1 + 1 end end
        for _, b in ipairs(plot.bars or {}) do if b:IsShown() then bars1 = bars1 + 1 end end
        check(retSingleOk and valSingleOk and segs1 == 0 and strips1 == 0 and bars1 == 0
            and not plot.emptyBox:IsShown() and allocF == 0 and allocT == 0 and allocL == 0,
            string.format("W2.2b: paintChart n=1 shows resting singleDot/Halo in Return & Value modes with 0 segs/strips/bars/allocs (f=%d, t=%d, l=%d)",
                allocF, allocT, allocL))

        view._snapshot.chart = origChart
        M.GetStore("Normal-Horde").chartMode = "return"
        SP._Render.paintChart(view)
        check(not plot.singleDot:IsShown() and not plot.singleHalo:IsShown(),
            "W2.2b: paintChart hides singleDot/Halo when returning to multi-point series")
    end

    -- W2.3: H.paintSmoothAreaFill narrow pw=10 produces 0 overlapping strips and 0 non-positive widths
    do
        local H = SP._H
        local narrowParent = _G.CreateFrame("Frame", nil, _G.UIParent)
        local narrowStrips = {}
        for i = 1, 32 do
            narrowStrips[i] = narrowParent:CreateTexture(nil, "BACKGROUND")
            narrowStrips[i]:Hide()
        end
        local curvePts = { { x = 0, y = 12 }, { x = 5, y = 26 }, { x = 10, y = 18 } }
        local used = H.paintSmoothAreaFill(narrowStrips, 32, narrowParent, curvePts, 10, 40, 0,
            { 0.25, 0.85, 0.45, 1 }, { 0.95, 0.35, 0.35, 1 }, 0.22, false)
        local shown, overlaps, badW, prevXR = 0, 0, 0, nil
        for i = 1, #narrowStrips do
            local stp = narrowStrips[i]
            if stp:IsShown() then
                shown = shown + 1
                local w = (stp._xR or 0) - (stp._xL or 0)
                if w < 1 then badW = badW + 1 end
                if prevXR ~= nil and (stp._xL or 0) < prevXR then overlaps = overlaps + 1 end
                prevXR = stp._xR
            end
        end
        check(used == 10 and shown == 10 and overlaps == 0 and badW == 0 and prevXR == 10,
            string.format("W2.3: H.paintSmoothAreaFill pw=10 produces 10 contiguous non-overlapping 1px strips (used=%d, shown=%d, overlaps=%d, badW=%d, endX=%s)",
                used, shown, overlaps, badW, tostring(prevXR)))
    end

    -- W2.4: paintChart redraws allocate 0 CreateColor objects after warmup
    do
        local ccCalls = 0
        local origCC = _G.CreateColor
        _G.CreateColor = function(r, g, b, a)
            ccCalls = ccCalls + 1
            return { r = r, g = g, b = b, a = a }
        end
        -- Warmup both Return & Value modes once under current CreateColor
        M.GetStore("Normal-Horde").chartMode = "return"
        SP._Render.paintChart(view)
        M.GetStore("Normal-Horde").chartMode = "value"
        SP._Render.paintChart(view)
        ccCalls = 0

        -- Repeated Return, Value, and mode-switch redraws must allocate 0 CreateColor objects
        M.GetStore("Normal-Horde").chartMode = "return"
        SP._Render.paintChart(view)
        SP._Render.paintChart(view)
        M.GetStore("Normal-Horde").chartMode = "value"
        SP._Render.paintChart(view)
        M.GetStore("Normal-Horde").chartMode = "return"
        SP._Render.paintChart(view)
        _G.CreateColor = origCC
        check(ccCalls == 0,
            "W2.4: Repeated paintChart redraws & Return/Value switches allocate 0 CreateColor objects (got " .. tostring(ccCalls) .. ")")
    end

    -- Farmed / Looted (0g) Zero Avg Cost + Modal "Farmed (0g)" button regressions
    do
        -- ParseCopperInput accepts 0g/0s/0c/0 while rejecting negative/sub-1c/invalid
        check(M.ParseCopperInput("0g") == 0 and M.ParseCopperInput("0s") == 0 and M.ParseCopperInput("0c") == 0
            and M.ParseCopperInput("0g 0s 0c") == 0 and M.ParseCopperInput("0") == 0 and M.ParseCopperInput(0) == 0,
            "Farmed-0g: ParseCopperInput accepts 0g/0s/0c/0 cleanly")
        check(M.ParseCopperInput("0.4") == nil and M.ParseCopperInput("-0g") == nil and M.ParseCopperInput("0.0001c") == nil
            and M.ParseCopperInput("0g 5") == nil and M.ParseCopperInput("5 0g") == nil and M.ParseCopperInput("0g .") == nil,
            "Farmed-0g: ParseCopperInput rejects negative, non-zero sub-1c, and dangling unitless digits")

        -- ComputePositionMetrics treats gak == 0 as valid manual/farmed cost (0 invested, 100% profit = netValue, totalPLPct = nil)
        local fPm = M.ComputePositionMetrics({ qty = 4, ahUnit = 10000, gak = 0, gakSource = "manual", applyAHCut = true })
        check(fPm.gak == 0 and fPm.gakSource == "manual" and fPm.investedCost == 0 and fPm.totalPL == 38000 and fPm.totalPLPct == nil,
            "Farmed-0g: ComputePositionMetrics sets investedCost=0 and totalPL=netValue for 0g cost")

        -- FilterAndSortRows sorts 0g before >0g ascending and keeps nil Unset rows strictly last
        local sRows = {
            { itemID = 1, name = "A", gak = nil, netValue = 100 },
            { itemID = 2, name = "B", gak = 5000, netValue = 100 },
            { itemID = 3, name = "C", gak = 0, netValue = 100 },
        }
        local ascGak = M.FilterAndSortRows(sRows, { statusFilter = "all", sortCol = "gak", sortAsc = true })
        check(ascGak[1].itemID == 3 and ascGak[2].itemID == 2 and ascGak[3].itemID == 1,
            "Farmed-0g: Ascending Avg Cost sort places 0g first, >0g next, and nil Unset last")

        -- Reset tracked[4289] to open modal -> click "Farmed (0g)" button directly
        local saltRow = nil
        for _, r in ipairs(view._snapshot.rows) do if r.itemID == 4289 then saltRow = r; break end end
        check(saltRow ~= nil and view.gakModal.zeroBtn ~= nil, "Farmed-0g: Salt row and modal.zeroBtn exist")
        view._openGakModal(saltRow)
        check(view.gakModal:IsShown(), "Farmed-0g: Edit Avg Cost modal opens cleanly")
        view.gakModal.zeroBtn:Click("LeftButton")
        check(not view.gakModal:IsShown(), "Farmed-0g: Clicking 'Farmed (0g)' closes modal")
        check(M.GetStore("Normal-Horde").tracked[4289].manualGAK == 0, "Farmed-0g: 'Farmed (0g)' persists manualGAK = 0")

        local saltFarmed = nil
        for _, r in ipairs(view._snapshot.rows) do if r.itemID == 4289 then saltFarmed = r; break end end
        check(saltFarmed and saltFarmed.gak == 0 and saltFarmed.manualGAK == 0 and saltFarmed.gakSource == "manual"
            and saltFarmed.investedCost == 0 and saltFarmed.totalPL == saltFarmed.netValue and saltFarmed.totalPLPct == nil,
            "Farmed-0g: Snapshot resolves gak=0, investedCost=0, totalPL=netValue")

        -- Reopening Edit Avg Cost modal pre-fills '0g' and typing '0g' + Save Cost works too
        view._openGakModal(saltFarmed)
        check(view.gakModal.input:GetText() == "0g",
            "Farmed-0g: Reopening modal pre-fills '0g' (got " .. tostring(view.gakModal.input:GetText()) .. ")")
        check((view.gakModal.previewFs:GetText() or ""):find("0g (Farmed)", 1, true) ~= nil,
            "Farmed-0g: Preview displays '0g (Farmed)'")
        view.gakModal.input:SetText("0g")
        view.gakModal.saveBtn:Click("LeftButton")
        check(not view.gakModal:IsShown() and M.GetStore("Normal-Horde").tracked[4289].manualGAK == 0,
            "Farmed-0g: Typing '0g' and clicking Save Cost succeeds without error")

        -- Selecting item and viewing All-Time Profit displays '0g (Farmed)' in holdings, insight card, & hero badge
        M.GetStore("Normal-Horde").overviewPeriod = "all"
        SP._Render.selectRow(view, 4289)
        SP._Render.paintHoldings(view)
        local foundFarmedRow = false
        for _, rf in ipairs(view.holdingsCard.rows or {}) do
            if rf:IsShown() and rf._row and rf._row.itemID == 4289 then
                local gTxt = rf.gakBot:GetText() or ""
                local pTxt = rf.plTop:GetText() or ""
                check(gTxt:find("0g (Farmed)", 1, true) ~= nil, "Farmed-0g: Row displays '[M] Avg Cost: 0g (Farmed)' (got " .. gTxt .. ")")
                check(pTxt:find("(Farmed)", 1, true) ~= nil, "Farmed-0g: All-Time P/L displays '(Farmed)' instead of '--%%' (got " .. pTxt .. ")")
                -- Hovering gakBtn directly shows '0g (Farmed / Looted)'
                local tipLines = nil
                local origAddLine = _G.GameTooltip and _G.GameTooltip.AddLine
                local captured = {}
                if _G.GameTooltip then
                    _G.GameTooltip.AddLine = function(self, txt, ...)
                        captured[#captured + 1] = tostring(txt or "")
                        if origAddLine then return origAddLine(self, txt, ...) end
                    end
                end
                if rf.gakBtn and rf.gakBtn:GetScript("OnEnter") then
                    rf.gakBtn:GetScript("OnEnter")(rf.gakBtn)
                end
                if _G.GameTooltip and origAddLine then _G.GameTooltip.AddLine = origAddLine end
                local joinedTip = table.concat(captured, "\n")
                check(joinedTip:find("0g (Farmed / Looted)", 1, true) ~= nil,
                    "Farmed-0g: gakBtn hover tooltip shows '0g (Farmed / Looted)'")
                foundFarmedRow = true
                break
            end
        end
        check(foundFarmedRow, "Farmed-0g: Found Salt row in painted holdings")
        check((view.insightCard.bePanel.gakValFs:GetText() or "") == "0g (Farmed)",
            "Farmed-0g: Insight panel displays '0g (Farmed)' (got " .. tostring(view.insightCard.bePanel.gakValFs:GetText()) .. ")")
        check((view.insightCard.bePanel.gaugeDeltaFs:GetText() or "") == "Farmed (100%)",
            "Farmed-0g: Gauge displays 'Farmed (100%)'")

        -- Unpriced 0g item gauge shows 'No AH Price' instead of 'Set Cost'
        local noPriceFocus = M.BuildItemFocusSeries({ itemID = 999999, name = "Unpriced Ore", gak = 0, gakSource = "manual", ahUnit = nil }, "Normal-Horde", "7d", true)
        check(noPriceFocus.gak == 0 and noPriceFocus.vsGak == nil, "Farmed-0g: Unpriced focus series retains gak=0 with vsGak=nil")

        -- All-farmed 0g snapshot: summary keeps totalPL == totalValue (totalPLPct == nil),
        -- while ALL chart falls back to TWR (LIST-033b) so farmed price moves are not flattened to 0%
        local prevBasisFn = Store and Store.Basis
        if Store then Store.Basis = function() return 0, 0 end end
        local allFarmedSnap = M.BuildSnapshot({ econKey = "Normal-Horde", timeframe = "all" })
        local prev13444 = M.GetStore("Normal-Horde").tracked[13444].manualGAK
        M.SetManualGAK(13444, 0, "Normal-Horde")
        M.SetManualGAK(7077, 0, "Normal-Horde")
        local pureFarmedSnap = M.BuildSnapshot({ econKey = "Normal-Horde", timeframe = "all", itemStatsCache = {} })
        check(pureFarmedSnap.summary.totalInvestedCost == 0
            and pureFarmedSnap.summary.totalPL == pureFarmedSnap.summary.totalValue
            and pureFarmedSnap.summary.totalPLPct == nil
            and pureFarmedSnap.chart.returnBasisMode == "twr"
            and type(pureFarmedSnap.chart.headlineReturnPct) == "number"
            and pureFarmedSnap.chart.headlineReturnPct == pureFarmedSnap.chart.headlineReturnPct,
            "Farmed-0g: All-farmed ALL chart uses TWR without flattening returns to 0% or div-by-0")
        M.SetManualGAK(13444, prev13444, "Normal-Horde")
        M.SetManualGAK(7077, nil, "Normal-Horde")
        if Store and prevBasisFn then Store.Basis = prevBasisFn end

        -- Cleanup back to auto
        M.SetManualGAK(4289, nil, "Normal-Horde")
        M.GetStore("Normal-Horde").overviewPeriod = "24h"
        SP.Refresh(view._ctx)

        -- Phase-1 P0 regressions (LIST-009, LIST-015d)
        -- LIST-009(b): M.ToggleTracked guards invalid itemID and bumps _mutationRev only once on valid ID
        local revBeforeInv = M._mutationRev or 0
        local invRes = M.ToggleTracked(nil, "Normal-Horde")
        check(invRes == false and (M._mutationRev or 0) == revBeforeInv,
            "LIST-009: M.ToggleTracked(nil) returns false without bumping _mutationRev")
        local revBeforeValid = M._mutationRev or 0
        local tog1 = M.ToggleTracked(2589, "Normal-Horde")
        check(tog1 == true and (M._mutationRev or 0) == revBeforeValid + 1,
            "LIST-009: M.ToggleTracked bumps _mutationRev exactly once on enable")
        local revBeforeOff = M._mutationRev or 0
        local tog2 = M.ToggleTracked(2589, "Normal-Horde")
        check(tog2 == false and (M._mutationRev or 0) == revBeforeOff + 1,
            "LIST-009: M.ToggleTracked bumps _mutationRev exactly once on disable")

        -- LIST-009(a): M.GetItemStatsCache invalidates on Analytics.Inventory.version and Store.DayKey() changes
        if Store and Inv and Model then
            local prevDayKey = Store.DayKey
            local prevInvVer = Inv.version
            local prevComp = Model.Compute
            local scCalls = 0
            Model.Compute = function(vn, opts)
                if vn == "items" then scCalls = scCalls + 1 end
                return prevComp(vn, opts)
            end
            local fakeDay = "2026-12-13"
            Store.DayKey = function() return fakeDay end
            M.Invalidate("Normal-Horde")
            M.GetItemStatsCache("Normal-Horde")
            M.GetItemStatsCache("Normal-Horde")
            check(scCalls == 1, "LIST-009: GetItemStatsCache hits cache when version/invVer/dayKey unchanged")
            Inv.version = (prevInvVer or 1) + 1
            M.GetItemStatsCache("Normal-Horde")
            check(scCalls == 2, "LIST-009: GetItemStatsCache invalidates on Analytics.Inventory.version bump")
            fakeDay = "2026-12-14"
            M.GetItemStatsCache("Normal-Horde")
            check(scCalls == 3, "LIST-009: GetItemStatsCache invalidates on Store.DayKey() midnight rollover")
            Store.DayKey = prevDayKey
            Inv.version = prevInvVer
            Model.Compute = prevComp
        end

        -- LIST-015(d): OnHide clears modal._row as well as modal._itemID
        if view.gakModal then
            view.gakModal:Show()
            view.gakModal._itemID = 13444
            view.gakModal._row = { itemID = 13444 }
            view.gakModal:Hide()
            check(view.gakModal._itemID == nil and view.gakModal._row == nil,
                "LIST-015: StockPortfolio modal OnHide clears both _itemID and _row")
        end

        -- Phase-2 P1 Performance Regressions (LIST-019)
        -- 17a: BuildSnapshot & BuildRawCandidates wrap execution in BeginEval(bank)/EndEval() with economy guard
        do
            local origBegin, origEnd = ns.BeginEval, ns.EndEval
            local origGetBank = app.getUIPriceBank
            local sentinelBank = { _sentinel = true }
            local beginBanks, endCalls = {}, 0
            app.getUIPriceBank = function() return sentinelBank end
            ns.BeginEval = function(bank)
                beginBanks[#beginBanks + 1] = bank or false
                if origBegin then return origBegin(bank) end
            end
            ns.EndEval = function()
                endCalls = endCalls + 1
                if origEnd then return origEnd() end
            end

            M.BuildSnapshot({ econKey = "Normal-Horde", timeframe = "7d", now = FIXED_NOW })
            M.BuildRawCandidates({ econKey = "Normal-Horde", scope = "portfolio" })
            M.BuildSnapshot({ econKey = "Hardcore-Alliance", timeframe = "7d", now = FIXED_NOW })

            ns.BeginEval, ns.EndEval = origBegin, origEnd
            app.getUIPriceBank = origGetBank
            check(#beginBanks == 3 and endCalls == 3,
                string.format("LIST-019: BuildSnapshot/BuildRawCandidates pair BeginEval/EndEval (begin=%d end=%d)", #beginBanks, endCalls))
            check(beginBanks[1] == sentinelBank and beginBanks[2] == sentinelBank and beginBanks[3] == false,
                "LIST-019: BeginEval passes getUIPriceBank() for active economy and nil for cross-economy")
        end

        -- 17b: BuildRawCandidates indexes spell-only Watchlist entries via O(1) index & skips db.watchlist fallback when Watchlist.GetEntries succeeds
        do
            local origWl = ns.Watchlist
            local origRecs = ns.RECIPES
            local origBySp = ns.RECIPES_BY_SPELL
            local origDbWl = MerchantMasterDB.watchlist
            ns.RECIPES = {
                { spellID = 995501, outputItemID = 995601, name = "Spell Indexed Potion", reagents = {} },
            }
            ns.RECIPES_BY_SPELL = nil
            M.Invalidate()
            ns.Watchlist = {
                GetEntries = function()
                    return { { kind = "recipe", spellID = 995501 } }
                end,
            }
            MerchantMasterDB.watchlist = {
                version = 1,
                items = { ["item:995999"] = { itemID = 995999, name = "Fallback Only Sentinel" } },
            }
            local wlCands = M.BuildRawCandidates({ econKey = "Normal-Horde", scope = "watchlist" })
            ns.Watchlist = origWl
            ns.RECIPES = origRecs
            ns.RECIPES_BY_SPELL = origBySp
            MerchantMasterDB.watchlist = origDbWl
            M.Invalidate()

            local sawSpellOut, sawFallbackSentinel = false, false
            for _, c in ipairs(wlCands) do
                if c.itemID == 995601 then sawSpellOut = true end
                if c.itemID == 995999 then sawFallbackSentinel = true end
                check(type(c.nameLower) == "string", "LIST-019: BuildRawCandidates precomputes nameLower")
            end
            check(sawSpellOut and not sawFallbackSentinel,
                "LIST-019: BuildRawCandidates resolves spell-only Watchlist entry via spell index and skips redundant db.watchlist fallback")
        end

        -- 17c: collectItemPriceHistory & collectTrackedQtyHistory memoize across repeated refreshes and invalidate on Store.version / priceCacheEpoch
        do
            M.Invalidate("Normal-Horde")
            local snapWarm = M.BuildSnapshot({ econKey = "Normal-Horde", timeframe = "7d", now = FIXED_NOW })
            local iterCalls, readDailyCalls = 0, 0
            local origIter = Store and Store.IterDays
            local origReadDaily = ns.MarketScan and ns.MarketScan.ReadDaily
            if Store and origIter then
                Store.IterDays = function(...)
                    iterCalls = iterCalls + 1
                    return origIter(...)
                end
            end
            if ns.MarketScan and origReadDaily then
                ns.MarketScan.ReadDaily = function(...)
                    readDailyCalls = readDailyCalls + 1
                    return origReadDaily(...)
                end
            end
            -- First call populates under wrapped IterDays, second call hits both price & qty caches (0 extra calls)
            M.BuildReturnSeries(snapWarm.openRows, "7d", "Normal-Horde", true, FIXED_NOW)
            local iterAfter1, dailyAfter1 = iterCalls, readDailyCalls
            M.BuildReturnSeries(snapWarm.openRows, "7d", "Normal-Horde", true, FIXED_NOW)
            M.BuildPortfolioValueSeries(snapWarm.openRows, "7d", "Normal-Horde", "stocks", true, FIXED_NOW)
            check(iterCalls == iterAfter1 and readDailyCalls == dailyAfter1,
                string.format("LIST-019: Repeated Return/Stocks series reuse memoized price & qty histories (iter=%d/%d daily=%d/%d)",
                    iterCalls, iterAfter1, readDailyCalls, dailyAfter1))

            -- Bumping Store.version invalidates qty history cache cleanly
            if Store then
                local prevV = Store.version
                Store.version = (prevV or 1) + 1
                M.BuildReturnSeries(snapWarm.openRows, "7d", "Normal-Horde", true, FIXED_NOW)
                check(iterCalls == iterAfter1 + 1, "LIST-019: Bumping Store.version invalidates memoized qty history cache")
                Store.version = prevV
            end
            if Store and origIter then Store.IterDays = origIter end
            if ns.MarketScan and origReadDaily then ns.MarketScan.ReadDaily = origReadDaily end
        end

        -- 17d: SP.Invalidate filters untracked items and keeps M._statsCache warm on price-only invalidations
        do
            M.GetItemStatsCache("Normal-Horde", true)
            check(M._statsCache["Normal-Horde"] ~= nil, "LIST-019: M._statsCache populated before SP.Invalidate checks")
            view._dirty = false
            local sentinelFocus = { _keep = true }
            view._focusSeries = sentinelFocus
            SP.Invalidate("ownership", { ids = { [999888] = true } })
            SP.Invalidate("item_prices", { [999889] = true })
            check(view._dirty == false and view._focusSeries == sentinelFocus and M._statsCache["Normal-Horde"] ~= nil,
                "LIST-019: Untracked ownership/item_prices SP.Invalidate leaves view clean, focusSeries intact, and _statsCache warm")

            -- Tracked item_prices invalidates view._dirty & price history WITHOUT wiping M._statsCache
            SP.Invalidate("item_prices", { [13444] = true })
            check(view._dirty == true and view._focusSeries == nil and M._statsCache["Normal-Horde"] ~= nil,
                "LIST-019: Tracked item_prices SP.Invalidate marks view._dirty while keeping M._statsCache warm")
            SP.Refresh(view._ctx)
        end

        -- 17e: Hidden guards on SP.Refresh, OnSizeChanged, and Theme.RegisterWidget defer work until OnShow; active resize throttles chart redraws
        do
            local origBuildSnap = M.BuildSnapshot
            local origPaintChart = SP._Render.paintChart
            local snapCalls, chartCalls = 0, 0
            M.BuildSnapshot = function(...) snapCalls = snapCalls + 1; return origBuildSnap(...) end
            SP._Render.paintChart = function(...) chartCalls = chartCalls + 1; return origPaintChart(...) end

            -- Switch away to another tab so view is genuinely hidden (matching real cross-tab resize/skin switch)
            app.setTab("watchlist")
            check(not view:IsShown(), "LIST-019: Switching to watchlist hides StockPortfolio view")
            view._dirty = false
            view._layoutDirty = false
            view._themeDirty = false
            snapCalls, chartCalls = 0, 0

            SP.Refresh(view._ctx)
            local onSize = view:GetScript("OnSizeChanged")
            if onSize then onSize(view, 820, 600) end
            if ns.Theme and ns.Theme.SetMode then
                local curMode = ns.Theme.GetMode and ns.Theme.GetMode() or "dark"
                ns.Theme.SetMode(curMode == "dark" and "light" or "dark")
                ns.Theme.SetMode(curMode)
            end
            check(snapCalls == 0 and chartCalls == 0 and view._dirty == true and view._layoutDirty == true,
                string.format("LIST-019: Hidden SP.Refresh/OnSizeChanged/Theme skip BuildSnapshot & paintChart (snap=%d chart=%d)", snapCalls, chartCalls))

            -- Showing the view flushes deferred layout + refresh + theme once
            view:Show()
            check(snapCalls == 1 and chartCalls >= 1 and view._dirty == false and view._layoutDirty == false and view._themeDirty == false
                and view._layoutW == 820 and view._layoutH == 600,
                string.format("LIST-019: OnShow flushes deferred layout/refresh/theme cleanly (snap=%d chart=%d w=%s)",
                    snapCalls, chartCalls, tostring(view._layoutW)))

            -- Active drag-resize coalesces chart redraws via C_Timer.NewTimer (0 synchronous paintChart on each 2px step)
            local origCTimer = _G.C_Timer
            local pendingCb = nil
            local cancelledCount = 0
            _G.C_Timer = {
                NewTimer = function(_, fn)
                    pendingCb = fn
                    return { Cancel = function() cancelledCount = cancelledCount + 1; pendingCb = nil end }
                end,
            }
            chartCalls = 0
            if onSize then
                onSize(view, 840, 600)
                onSize(view, 860, 600)
                onSize(view, 880, 600)
            end
            check(chartCalls == 0 and cancelledCount == 2 and type(pendingCb) == "function",
                string.format("LIST-019: Drag-resize throttles chart redraws (syncChart=%d cancelled=%d)", chartCalls, cancelledCount))
            if pendingCb then pendingCb() end
            check(chartCalls == 1 and view._layoutW == 880,
                "LIST-019: Drag-resize debounce timer paints chart once on settle (chartCalls=" .. tostring(chartCalls) .. ")")

            _G.C_Timer = origCTimer
            M.BuildSnapshot = origBuildSnap
            SP._Render.paintChart = origPaintChart
            app.setTab("stock_portfolio")
            SP.Layout(960, 640)
        end

        -- 18. Phase-3 P2/P3 Regressions (LIST-028, LIST-029, LIST-033, LIST-046)
        -- 18a (LIST-028): ParseCopperInput strips thousands commas & _openGakModal pre-fills comma-free text
        do
            check(M.ParseCopperInput("1,500g 00s 00c") == 15000000,
                "LIST-028: ParseCopperInput('1,500g 00s 00c') == 15000000c (no 1000x corruption, got " .. tostring(M.ParseCopperInput("1,500g 00s 00c")) .. ")")
            check(M.ParseCopperInput("1,000,000g 00s 00c") == 10000000000,
                "LIST-028: ParseCopperInput('1,000,000g 00s 00c') == 10000000000c")
            check(M.ParseCopperInput("1,250,000") == 1250000,
                "LIST-028: ParseCopperInput('1,250,000') == 1250000c")
            check(M.ParseCopperInput("1,500.5g") == 15005000 and M.ParseCopperInput("12,5g") == 125000,
                "LIST-028: ParseCopperInput supports thousands+dot AND single European decimal comma")
            check(M.ParseCopperInput("1,2,3g") == nil,
                "LIST-028: ParseCopperInput rejects malformed multi-comma '1,2,3g'")

            local fakeHighRow = { itemID = 13444, name = "Major Healing Potion", quality = 1, gak = 15000000, manualGAK = 15000000, ahUnit = 20000000 }
            view._openGakModal(fakeHighRow)
            local prefill = view.gakModal.input:GetText()
            check(prefill == "1500g 00s 00c" and prefill:find(",", 1, true) == nil,
                "LIST-028: _openGakModal pre-fills 1500g without thousands comma (got " .. tostring(prefill) .. ")")
            check(M.ParseCopperInput(prefill) == 15000000,
                "LIST-028: Pre-filled modal text round-trips cleanly through ParseCopperInput")
            view.gakModal:Hide()
        end

        -- 18b (LIST-029): Active 0c Store.Basis ('loot'), cross-econ ResolvePriceAndTrend24h, dynamic Neutral AH 15% cut & UI labels
        do
            local savedBasis = Store and Store.Basis
            if Store then
                Store.Basis = function(_, id)
                    if id == 7077 then return 5, 0, "loot" end
                    return 0, 0
                end
            end
            local gLoot, srcLoot = M.ResolveGAK(7077, "Normal-Horde", {}, { [7077] = { smartAvgBuy = 99999 } })
            check(gLoot == 0 and srcLoot == "loot",
                string.format("LIST-029a: Active 0c Store.Basis returns 0/'loot' instead of stale smartAvgBuy (got %s/%s)", tostring(gLoot), tostring(srcLoot)))
            if Store and savedBasis then Store.Basis = savedBasis end

            -- 18b-ii: H.resolveEcon & ResolvePriceAndTrend24h check CurrentEconomyInfo().effectiveKey before DetectActiveEconomy
            local savedDetect = ns.DetectActiveEconomy
            local savedCurEcon = ns.CurrentEconomyInfo
            local savedResEcon = ns.ResolveEconKey
            local savedCanon = ns.GetCanonicalItemPrice
            local savedMkt = ns.GetItemMarketPrice
            local savedQueryLive = ns.QueryLiveAH
            local savedEff = ns.GetEffectivePrice
            local mktLeakCalls = 0
            ns.DetectActiveEconomy = function() return "Normal-Horde" end
            ns.CurrentEconomyInfo = function() return { effectiveKey = "Normal-Alliance" } end
            ns.ResolveEconKey = function(ov) return (ov and ov ~= "" and ov ~= "auto") and ov or "Normal-Alliance" end
            ns.GetCanonicalItemPrice = function() return { price = nil, isAbsent = false } end
            ns.GetItemMarketPrice = function() mktLeakCalls = mktLeakCalls + 1; return 88888, "AllianceLeak" end
            ns.QueryLiveAH = function() return nil end
            ns.GetEffectivePrice = function() mktLeakCalls = mktLeakCalls + 1; return 88888 end
            local leakedP = M.ResolvePriceAndTrend24h(13444, "Normal-Horde", FIXED_NOW, true)
            check(leakedP == nil and mktLeakCalls == 0,
                string.format("LIST-029b: ResolvePriceAndTrend24h does not leak selected Alliance price into physical Horde (p=%s calls=%d)", tostring(leakedP), mktLeakCalls))
            local selectedP = M.ResolvePriceAndTrend24h(13444, "Normal-Alliance", FIXED_NOW, true)
            check(selectedP == 88888 and mktLeakCalls == 1,
                "LIST-029b: ResolvePriceAndTrend24h allows market fallback when econKey matches CurrentEconomyInfo().effectiveKey")
            ns.DetectActiveEconomy = savedDetect
            ns.CurrentEconomyInfo = savedCurEcon
            ns.ResolveEconKey = savedResEcon
            ns.GetCanonicalItemPrice = savedCanon
            ns.GetItemMarketPrice = savedMkt
            ns.QueryLiveAH = savedQueryLive
            ns.GetEffectivePrice = savedEff

            -- 18b-iii: Dynamic 15% Neutral AH cut in ComputeBreakEven, ComputePositionMetrics, BuildSnapshot, and UI feePill
            check(M.ComputeBreakEven(10000, true, "Normal-Horde:neutral") == 11765,
                "LIST-029c: ComputeBreakEven(10000, true, ':neutral') == 11765 (15% Neutral AH cut)")
            local nMetrics = M.ComputePositionMetrics({
                qty = 10, ahUnit = 10000, gak = 8000, applyAHCut = true, econKey = "Normal-Horde:neutral",
            })
            check(nMetrics.netValue == 85000 and nMetrics.ahFeeTotal == 15000 and nMetrics.breakEvenAH == 9412 and nMetrics.ahCutRate == 0.15,
                string.format("LIST-029c: Neutral ComputePositionMetrics net=85000 fee=15000 be=9412 (got %s/%s/%s)",
                    tostring(nMetrics.netValue), tostring(nMetrics.ahFeeTotal), tostring(nMetrics.breakEvenAH)))

            local savedSnap = view._snapshot
            local savedEcon = view._econ
            view._econ = "Normal-Horde:neutral"
            view._snapshot = {
                econ = "Normal-Horde:neutral",
                applyAHCut = true,
                ahCutRate = 0.15,
                summary = { totalValue = 85000, totalGrossValue = 100000, applyAHCut = true, ahCutRate = 0.15, openCount = 1, closedCount = 0, trackedCount = 1 },
                insights = M.ComputePortfolioInsights({}, { totalValue = 85000, totalGrossValue = 100000, applyAHCut = true, ahCutRate = 0.15 }),
            }
            SP._Render.paintHero(view)
            check(view.heroCard.feePill:GetText() == "15% Fee: ON",
                "LIST-029c: UI hero feePill formats '15% Fee: ON' dynamically for Neutral AH (got " .. tostring(view.heroCard.feePill:GetText()) .. ")")
            view._snapshot.summary.applyAHCut = false
            SP._Render.paintHero(view)
            check(view.heroCard.feePill:GetText() == "15% Fee: OFF",
                "LIST-029c: UI hero feePill formats '15% Fee: OFF' dynamically when cut disabled")
            view._snapshot = savedSnap
            view._econ = savedEcon
            SP._Render.paintHero(view)
        end

        -- 18c (LIST-033): Ledger stock-delta replay + un-clamped reverse qty, GAK-only stepProfitCopper, absent Focus currentPrice, local DayKey total series, h7<curDay & ResolveDowHour, snap.now forwarding
        do
            local savedIter = Store and Store.IterDays
            local savedLoot = Store and Store.db and Store.db.loot
            local curDay = math.floor(FIXED_NOW / 86400)
            local d1 = (curDay - 2) * 86400 + 3600
            local d2 = (curDay - 1) * 86400 + 3600
            local d3 = curDay * 86400 + 3600
            local d2Key = (Store and Store.DayKey and Store.DayKey(d2)) or os.date("%Y-%m-%d", d2)
            local replayRows = {
                -- Item 9001: curQty = 5; day3 bought 10 (+10), day2 sold 8 (-8) -> un-clamped day1 = 3 (clamped bug gave 8!)
                { time = d3, type = "AH_BUY", itemID = 9001, qty = 10, econ = "Normal-Horde" },
                { time = d2, type = "AH_SELL", itemID = 9001, qty = 8, econ = "Normal-Horde" },
                -- Item 9002: CRAFT reagent consumption (-4) + DESTROY output (+3) + WRIT_TURNIN req (-2) + CRATE_TURNIN bundle (-1) + MAIL_ITEM external in (+6) + serviceExpensed CRAFT output skipped
                { time = d3, type = "CRAFT", itemID = 9999, qty = 1, econ = "Normal-Horde", extra = { reagentInputs = "9002:4" } },
                { time = d3, type = "CRAFT", itemID = 9002, qty = 5, econ = "Normal-Horde", extra = { serviceExpensed = true } },
                { time = d3, type = "DESTROY", itemID = 8888, qty = 1, econ = "Normal-Horde", extra = { outputs = "9002:3:100" } },
                { time = d3, type = "WRIT_TURNIN", itemID = 8887, qty = 1, econ = "Normal-Horde", extra = { reqItemID = 9002, reqQty = 2 } },
                { time = d3, type = "CRATE_TURNIN", itemID = 8886, qty = 1, econ = "Normal-Horde", extra = { bundleInputs = "9002:1" } },
                { time = d3, type = "MAIL_ITEM", itemID = 9002, qty = 6, econ = "Normal-Horde", extra = { direction = "in" } },
            }
            if Store then
                Store.IterDays = function(_, _, cb) cb("d", replayRows) end
                if Store.db then
                    Store.db.loot = {
                        [d2Key] = {
                            ["Normal-Horde-Forever-Tester"] = { ["9002|0"] = 2 },
                            ["Normal-Alliance-Forever-Other"] = { ["9002|0"] = 99 },
                        },
                    }
                end
            end
            M.Invalidate("Normal-Horde")
            local sv = M.BuildPortfolioValueSeries({
                { itemID = 9001, qty = 5, ahUnit = 10000, netValue = 47500, grossValue = 50000 },
                { itemID = 9002, qty = 10, ahUnit = 10000, netValue = 95000, grossValue = 100000 },
            }, "7d", "Normal-Horde", "stocks", false, FIXED_NOW)
            -- Day 7 (step 7, curDay): item 9001 qty=5 (d=+10 -> raw step6=-5 -> q=0; step6 d=-8 -> raw step5=3 -> q=3)
            -- Item 9002: curQty=10, step7 d = -4 + 3 - 2 - 1 + 6 = +2 -> step6 qty=8; step6 DB.loot +2 -> step5 qty=6
            -- Combined gross at step 5 (curDay-2): (3 + 6) * 10000 = 90000
            local pStep5 = sv.points[5]
            local pStep6 = sv.points[6]
            check(pStep6 and pStep6.grossValue == 80000 and pStep5 and pStep5.grossValue == 90000,
                string.format("LIST-033a: Un-clamped reverse qty + real ledger/DB.loot replay yields step6=80000 & step5=90000 (got %s / %s)",
                    tostring(pStep6 and pStep6.grossValue), tostring(pStep5 and pStep5.grossValue)))
            if Store then
                Store.IterDays = savedIter
                if Store.db then Store.db.loot = savedLoot end
            end
            M.Invalidate("Normal-Horde")

            -- 18c-ii (LIST-033b): ALL GAK stepProfitCopper excludes uncosted holding; all-farmed uses TWR with non-zero price return
            local savedHist7d = ns.Pricing and ns.Pricing.GetItemSnapshotHist7d
            if ns.Pricing then
                ns.Pricing.GetItemSnapshotHist7d = function(id)
                    if id == 9101 then
                        return { prices = { [curDay - 2] = 10000, [curDay - 1] = 10000 } } -- flat GAK holding
                    elseif id == 9102 then
                        return { prices = { [curDay - 2] = 10000, [curDay - 1] = 20000 } } -- volatile uncosted holding
                    end
                    return nil
                end
            end
            M.Invalidate("Normal-Horde")
            local mixRet = M.BuildReturnSeries({
                { itemID = 9101, qty = 10, ahUnit = 10000, gak = 8000, investedCost = 80000, netValue = 95000, grossValue = 100000 },
                { itemID = 9102, qty = 10, ahUnit = 20000, gak = nil, investedCost = nil, netValue = 190000, grossValue = 200000 },
            }, "all", "Normal-Horde", true, FIXED_NOW)
            check(mixRet.returnBasisMode == "gak" and mixRet.points[#mixRet.points - 1].stepProfitCopper == 0,
                "LIST-033b: ALL GAK stepProfitCopper tracks GAK-covered holdings only (got " .. tostring(mixRet.points[#mixRet.points - 1].stepProfitCopper) .. ")")
            local farmedOnlyRet = M.BuildReturnSeries({
                { itemID = 9102, qty = 10, ahUnit = 20000, gak = 0, investedCost = 0, netValue = 190000, grossValue = 200000 },
            }, "all", "Normal-Horde", true, FIXED_NOW)
            check(farmedOnlyRet.returnBasisMode == "twr" and farmedOnlyRet.headlineReturnPct > 50,
                string.format("LIST-033b: All-farmed (totalGakCost==0) falls back to TWR preserving +100%% price return (mode=%s pct=%.1f)",
                    tostring(farmedOnlyRet.returnBasisMode), tonumber(farmedOnlyRet.headlineReturnPct) or 0))

            -- 18c-iii (LIST-033c & 033e): Absent live AH Focus returns currentPrice=nil, skips re-query for resolved rows, ignores h7.prices[curDay], uses ResolveDowHour
            local savedResolveDow = ns.Pricing and ns.Pricing.ResolveDowHour
            local savedHeatStrip = ns.Pricing and ns.Pricing.GetItemHeatStrip24h
            local dowHourCalls = 0
            if ns.Pricing then
                ns.Pricing.GetItemSnapshotHist7d = function(id)
                    if id == 9103 then
                        return { prices = { [curDay - 1] = 15000, [curDay] = 99999 } }
                    end
                    return nil
                end
                ns.Pricing.GetItemHeatStrip24h = function(id)
                    if id == 9103 then
                        return { hourly = { [11] = 14000, [12] = 15000 }, tz = "America/New_York" }
                    end
                    return savedHeatStrip and savedHeatStrip(id) or nil
                end
                ns.Pricing.ResolveDowHour = function(ts, spec)
                    dowHourCalls = dowHourCalls + 1
                    if savedResolveDow then return savedResolveDow(ts, spec) end
                    return 1, 12
                end
            end
            M.Invalidate("Normal-Horde")
            local absentFocus = M.BuildItemFocusSeries({
                itemID = 9103, name = "Absent Item", ahUnit = nil, _priceResolved = true, gak = 10000, gakSource = "manual",
            }, "Normal-Horde", "7d", true, FIXED_NOW)
            check(#absentFocus.points == 7 and absentFocus.currentPrice == nil and absentFocus.netCurrentPrice == nil
                and absentFocus.vsBreakEven == nil and absentFocus.vsGak == nil
                and absentFocus.points[7].price == 15000,
                string.format("LIST-033c/e: Absent Focus keeps currentPrice/vs* nil AND ignores h7.prices[curDay] (cur=%s p7=%s)",
                    tostring(absentFocus.currentPrice), tostring(absentFocus.points[7] and absentFocus.points[7].price)))
            check(dowHourCalls >= 1, "LIST-033e: collectItemPriceHistory resolves strip hour via Pricing.ResolveDowHour")
            if ns.Pricing then
                ns.Pricing.GetItemSnapshotHist7d = savedHist7d
                ns.Pricing.GetItemHeatStrip24h = savedHeatStrip
                ns.Pricing.ResolveDowHour = savedResolveDow
            end

            -- 18c-iv (LIST-033d): BuildPortfolioValueSeries('total') anchors bounds & rangeLabel to local Store.DayKey
            local savedPortSeries = Model and Model.PortfolioSeries
            local savedDayKey = Store and Store.DayKey
            if Model and Store then
                -- Simulate UTC-5 timezone where local date is 1 day behind UTC date of FIXED_NOW
                local utcMinusOne = os.date("!%Y-%m-%d", FIXED_NOW - 86400)
                local utcMinusTwo = os.date("!%Y-%m-%d", FIXED_NOW - 2 * 86400)
                Store.DayKey = function(ts)
                    return os.date("!%Y-%m-%d", (ts or FIXED_NOW) - 86400)
                end
                Model.PortfolioSeries = function()
                    return {
                        latestTotal = 500000, latestGold = 500000, latestItems = 0, latestListed = 0,
                        series = {
                            { day = utcMinusTwo, total = 300000, gold = 300000, items = 0, listed = 0 },
                            { day = utcMinusOne, total = 500000, gold = 500000, items = 0, listed = 0 },
                        },
                        intraday = {},
                    }
                end
                local totSeries = M.BuildPortfolioValueSeries({}, "7d", "Normal-Horde", "total", true, FIXED_NOW)
                local lastPt = totSeries.points[#totSeries.points]
                local prevPt = totSeries.points[#totSeries.points - 1]
                check(lastPt and lastPt.rangeLabel == utcMinusOne and prevPt and prevPt.rangeLabel == utcMinusTwo and prevPt.value == 300000,
                    string.format("LIST-033d: Total Value series anchors to local Store.DayKey (last=%s prev=%s val=%s)",
                        tostring(lastPt and lastPt.rangeLabel), tostring(prevPt and prevPt.rangeLabel), tostring(prevPt and prevPt.value)))
                Model.PortfolioSeries = savedPortSeries
                Store.DayKey = savedDayKey
            end

            -- 18c-v (LIST-033f): paintInsightFocus forwards snap.now to BuildItemFocusSeries
            local origFocusFn = M.BuildItemFocusSeries
            local capturedNowArg = nil
            M.BuildItemFocusSeries = function(r, e, tf, c, nowArg)
                capturedNowArg = nowArg
                return origFocusFn(r, e, tf, c, nowArg)
            end
            view._focusSeries = nil
            SP._Render.paintInsightFocus(view, view._snapshot.rows[1])
            check(capturedNowArg == view._snapshot.now and capturedNowArg ~= nil,
                "LIST-033f: paintInsightFocus forwards snap.now into M.BuildItemFocusSeries (got " .. tostring(capturedNowArg) .. ")")
            M.BuildItemFocusSeries = origFocusFn
        end

        -- 18d (LIST-046): Focus net breakEvenAH split & red below-BE area tint, 90-point curve/hits parity, clean right Y-axis anchor
        do
            -- 18d-i: Price 10200c is above gross GAK (10000c) but below 5% net breakEvenAH (10527c) -> RED curve, RED area fill, RED hover dot, preserving 'Cost 1g' tag
            local savedFocus = M.BuildItemFocusSeries
            local testPts = {}
            for i = 1, 90 do
                testPts[i] = { index = i, ts = FIXED_NOW - (90 - i) * 86400, label = "D" .. tostring(i), rangeLabel = "D" .. tostring(i), price = 10200, value = 10200 }
            end
            M.BuildItemFocusSeries = function()
                return {
                    itemID = 13444, name = "BreakEven Test", timeframe = "all", applyAHCut = true, ahCutRate = 0.05,
                    points = testPts, hasHistory = true, currentPrice = 10200, netCurrentPrice = 9690,
                    startPrice = 10200, priceDelta = 0, priceDeltaPct = 0,
                    gak = 10000, gakSource = "manual", breakEvenAH = 10527, refThreshold = 10000,
                    vsBreakEven = -327, vsBreakEvenPct = -3.1, vsGak = -310, vsGakPct = -3.1,
                    minPrice = 10200, maxPrice = 10200,
                }
            end
            view._focusTimeframe = "all"
            view._focusSeries = nil
            SP._Render.paintInsightFocus(view, { itemID = 13444, name = "BreakEven Test", quality = 1, gak = 10000, ahUnit = 10200 })
            local fPlot = view.insightCard.focusPlot
            local pal = SP._H.getPalette()
            local lossCol = pal.accentRed or { 0.95, 0.35, 0.35, 1 }
            check(fPlot.beTagFs:GetText() == "Cost 1g",
                "LIST-046a: Focus beTagFs preserves 'Cost 1g' label (got " .. tostring(fPlot.beTagFs:GetText()) .. ")")
            check(fPlot.fillStrips[1] and fPlot.fillStrips[1]:IsShown() and fPlot.fillStrips[1]._isPos == false,
                "LIST-046a: Below-breakEvenAH Focus curve tints floor area fill negative (red) instead of green")
            check(fPlot.hits[1] and fPlot.hits[1]._col == lossCol and fPlot.hits[90] and fPlot.hits[90]:IsShown() and fPlot.hits[90]._pt == testPts[90],
                "LIST-046a/b: Focus hover hits color red below breakEvenAH and cover all 90 'all' points 1-to-1")
            M.BuildItemFocusSeries = savedFocus
            view._focusTimeframe = "7d"
            view._focusSeries = nil

            -- 18d-ii: Main chart 90-point 'all' curve/hits parity & right Y-axis single anchor (no card RIGHT y=0 conflict)
            local savedSnap = view._snapshot
            local pts90 = {}
            for i = 1, 90 do
                local v = (i % 2 == 0) and 5 or -5
                pts90[i] = { index = i, ts = FIXED_NOW - (90 - i) * 86400, label = "D" .. tostring(i), rangeLabel = "D" .. tostring(i), returnPct = v, stepReturnDelta = v, profitCopper = v * 100, stepProfitCopper = v * 100, value = 100000 }
            end
            view._snapshot = {
                econ = "Normal-Horde", applyAHCut = true, ahCutRate = 0.05, timeframe = "all", chartMode = "return", valueScope = "total",
                rows = savedSnap.rows, openRows = savedSnap.openRows, summary = savedSnap.summary, insights = savedSnap.insights,
                chart = {
                    timeframe = "all", chartMode = "return",
                    returnSeries = { mode = "return", timeframe = "all", points = pts90, hasHistory = true, returnBasisMode = "twr", headlineReturnPct = 5, headlineProfitCopper = 500, minRet = -5, maxRet = 5, maxAbsBarRet = 5 },
                    points = pts90, hasHistory = true,
                },
            }
            SP._Render.paintChart(view)
            local mPlot = view.chartCard.plot
            check(mPlot.hits[90] and mPlot.hits[90]:IsShown() and mPlot.hits[90]._pt == pts90[90],
                "LIST-046b: Main chart covers all 90 daily 'all' points with 1-to-1 hover hits")
            local yl1 = view.chartCard.yTickLabels[1]
            local numPts = yl1 and yl1.GetNumPoints and yl1:GetNumPoints() or (yl1 and yl1._points and #yl1._points or 0)
            check(numPts == 1,
                "LIST-046c: Right Y-axis tick label uses single vertical anchor (no conflicting card RIGHT y=0, got " .. tostring(numPts) .. " points)")
            view._snapshot = savedSnap
            SP.Refresh(view._ctx)
        end

        -- 19 (LIST-059): Narrow stacked chartCard Row 1 compaction + sign-after-rounding formatters
        do
            SP.Layout(360, 560)
            local cc = view.chartCard
            local modeW = cc.modeTrack:GetWidth() or 0
            local tfW = cc.tfTrack:GetWidth() or 0
            local infoW = cc.infoBtn:GetWidth() or 18
            local row1Total = 10 + modeW + 3 + infoW + tfW + 10
            check(modeW == 138 and row1Total <= 360,
                string.format("LIST-059a: Narrow stacked w=360 compacts chartCard Row 1 cleanly without collision (modeW=%d tfW=%d total=%d)", modeW, tfW, row1Total))
            SP.Layout(960, 620)
            check(cc.modeTrack:GetWidth() == 170,
                "LIST-059a: Wide layout restores chartCard modeTrack width to 170px")

            local H = SP._H
            check(H.fmtMoneyPlain(-0.4, true) == "0c" and H.fmtMoneyPlain(0.4, true) == "0c",
                "LIST-059b: fmtMoneyPlain checks sign after rounding (no '-0c'/' +0c', got " .. tostring(H.fmtMoneyPlain(-0.4, true)) .. "/" .. tostring(H.fmtMoneyPlain(0.4, true)) .. ")")
            check(H.fmtMoneyShort(-0.4, true) == "0c" and H.fmtMoneyShort(0.4, true) == "0c",
                "LIST-059b: fmtMoneyShort checks sign after rounding (no '-0c'/' +0c')")
            check(H.fmtPct(-0.04, true, 1) == "0.0%" and H.fmtPct(0.04, true, 1) == "0.0%" and H.fmtPct(-0.004, true, 2) == "0.00%",
                "LIST-059b: fmtPct clamps near-zero values to '0.0%'/'0.00%' without '-0.0%'/'+0.0%'")
        end
    end
end

-- 20. Wave 1 Spec A & B Contracts: F3 Neutrality, F6 Replay-Safe Basis Reset & Reconcile, F9 ResolveGAK, F10 ahGross, F18 Zero-Decode Vendor Sell
do
    local savedLedgerDB = _G.MerchantMasterLedgerDB
    local savedStoreBasis = Store and Store.Basis
    local savedSniper = ns.SniperEngine
    local savedIsNeutralAH = savedSniper and savedSniper.IsNeutralAH
    local savedGetDynCut = ns.GetDynamicAuctionCut
    local savedCharKey = ns.app and ns.app.charKey
    local savedActiveChar = ns.activeChar
    local savedResolveEcon = ns.ResolveEconKey
    local savedDetectEcon = ns.DetectActiveEconomy
    local savedArmoryData = ns.ArmoryData
    local savedReqLoad = ns.RequestItemDataLoad
    local savedSyncLive = ns.SyncLiveVendorSell
    local savedItemVendorSell = ns.ITEM_VENDOR_SELL
    local savedEvalCache = ns._evalCache
    local savedTimeFn = _G.time

    if Store and prevBasis then Store.Basis = prevBasis end

    local simNow = 1796000000
    _G.time = function() return simNow end
    if ns.app then ns.app.charKey = "Normal-Horde-Forever-WaveOne" end
    ns.activeChar = { economy = "Normal-Horde" }

    -- 20a (F3): ns.IsNeutralEconKey & Neutral GetItemCostBasis faction fallback + 15% cut & 5x deposit
    check(type(ns.IsNeutralEconKey) == "function", "F3: ns.IsNeutralEconKey is exported")
    check(ns.IsNeutralEconKey("Normal-Blackwater") == true, "F3: Normal-Blackwater is neutral")
    check(ns.IsNeutralEconKey("Normal-Horde:neutral") == true, "F3: Normal-Horde:neutral is neutral")
    check(ns.IsNeutralEconKey("Normal-Horde-neutral") == true, "F3: Normal-Horde-neutral is neutral")
    check(ns.IsNeutralEconKey("Normal-Horde:Blackwater") == true, "F3: Normal-Horde:Blackwater is neutral")
    check(ns.IsNeutralEconKey("neutral") == true and ns.IsNeutralEconKey("Blackwater") == true,
        "F3: bare neutral and Blackwater keys are neutral")
    check(ns.IsNeutralEconKey("Normal-Horde") == false and ns.IsNeutralEconKey("auto") == false
        and ns.IsNeutralEconKey("") == false and ns.IsNeutralEconKey(nil) == false,
        "F3: faction/auto/empty/nil keys are not neutral")
    local prevSecF3 = _G.issecretvalue
    _G.issecretvalue = function(v) return v == "SECRET_ECON" end
    check(ns.IsNeutralEconKey("SECRET_ECON") == false, "F3: secret econ key returns false safely")
    _G.issecretvalue = prevSecF3

    _G.MerchantMasterLedgerDB = {}
    Store.Init()
    Store.AddBasis("Normal-Horde", 77001, 5, 50000, nil, "buy") -- 10,000c (1g) unit cost on Normal-Horde
    local mockNeutral = false
    if savedSniper then
        savedSniper.IsNeutralAH = function() return mockNeutral end
    else
        ns.SniperEngine = { IsNeutralAH = function() return mockNeutral end }
        ns.GetDynamicAuctionCut = nil
    end
    ns.ResolveEconKey = function(raw)
        if type(raw) == "string" and raw ~= "" and raw ~= "auto" then return raw end
        return "Normal-Horde"
    end
    ns.DetectActiveEconomy = function() return "Normal-Horde" end

    local uBW, kBW, beBW, metaBW = ns.GetItemCostBasis(77001, "Normal-Blackwater")
    check(uBW == 10000 and kBW == "buy_basis" and beBW == 11765 and metaBW and approx(metaBW.cut, 0.15, 0.001),
        string.format("F3: Normal-Blackwater falls back to Normal-Horde unitCost=10000 at 15%% cut -> BE=11765 (got u=%s be=%s cut=%s)",
            tostring(uBW), tostring(beBW), tostring(metaBW and metaBW.cut)))

    local uNeu, _, beNeu, metaNeu = ns.GetItemCostBasis(77001, "Normal-Horde:neutral")
    check(uNeu == 10000 and beNeu == 11765 and metaNeu and approx(metaNeu.cut, 0.15, 0.001),
        "F3: Normal-Horde:neutral falls back to Normal-Horde unitCost=10000 at 15% cut -> BE=11765")

    -- "auto" mode at a live Neutral AH
    mockNeutral = true
    local uAuto, _, beAuto, metaAuto = ns.GetItemCostBasis(77001, "auto")
    check(uAuto == 10000 and beAuto == 11765 and metaAuto and approx(metaAuto.cut, 0.15, 0.001),
        "F3: 'auto' at live Neutral AH uses 15% cut -> BE=11765")

    -- Neutral 24h deposit fallback away from NPC = 300% (30,000c for 10,000c vendorSell)
    mockNeutral = false
    ns._evalCache = nil
    ns.SyncLiveVendorSell = function(id) if id == 77001 then return 10000 end return nil end
    local depBW = ns.GetAHListingDeposit(77001, 3, 1, nil, "Normal-Blackwater")
    check(depBW == 30000, "F3: Normal-Blackwater 24h deposit for 10000c vendorSell is 30000c (300%), got " .. tostring(depBW))

    -- 20b (F18): ns.GetVendorSellPrice zero-decode ArmoryData.GetSellPriceIfLoaded + dynFlags RequestItemDataLoad
    ns.SyncLiveVendorSell = function() return nil end
    ns.ITEM_VENDOR_SELL = {}
    local reqCalls = {}
    ns.RequestItemDataLoad = function(id) reqCalls[id] = (reqCalls[id] or 0) + 1; return true end
    local armoryLoaded = false
    ns.ArmoryData = {
        GetItem = function() error("F18 VIOLATION: GetVendorSellPrice must never call ArmoryData.GetItem synchronously!") end,
        GetSellPriceIfLoaded = function(id)
            if not armoryLoaded then return nil, nil end
            if id == 77010 then return 6961, 0 end
            if id == 77011 then return 6961, 1 end
            if id == 77012 then return 0, 0 end
            return nil, nil
        end,
    }
    check(ns.GetVendorSellPrice(77010) == nil, "F18: unloaded ArmoryData returns nil without decoding")
    armoryLoaded = true
    reqCalls = {}
    check(ns.GetVendorSellPrice(77010) == 6961 and (reqCalls[77010] or 0) == 0,
        "F18: loaded ArmoryData static item returns DB2 sellPrice=6961 without RequestItemDataLoad")
    check(ns.GetVendorSellPrice(77011) == 6961 and reqCalls[77011] == 1,
        "F18: loaded ArmoryData dynamic item (dynFlags>0) returns DB2 sellPrice=6961 AND calls RequestItemDataLoad")
    check(ns.GetVendorSellPrice(77012) == 0 and (reqCalls[77012] or 0) == 0,
        "F18: loaded ArmoryData 0c DB2 sellPrice preserved explicitly as 0")

    -- 20c (F6): verifiedZeroStock, basisResetAt 6-site persistence, Store.ReconcileItemBasis & EnsureReplayBase()
    _G.MerchantMasterLedgerDB = {}
    Store.Init()
    local charW = "Normal-Horde-Forever-WaveOne"
    local econW = "Normal-Horde"

    -- Normal AH_SELL depleting b.qty -> 0 must NOT stamp basisResetAt
    simNow = 1796001000
    Store.Append({ char = charW, econ = econW, type = "AH_BUY", itemID = 77020, qty = 2, unit = 1000, total = -2000, time = simNow })
    simNow = 1796001500
    Store.Append({ char = charW, econ = econW, type = "AH_SELL", itemID = 77020, qty = 2, unit = 1500, total = 2850, time = simNow, extra = { gross = 3000, fee = 150 } })
    check(select(1, Store.Basis(econW, 77020)) == 0 and Store.GetBasisResetAt(econW, 77020) == nil,
        "F6: ordinary AH_SELL emptying basis does NOT stamp DB.basisResetAt")

    -- Worked example 1: Day 1 buy 10@20s -> Day 2 verified zero reset -> Day 3 buy 5@40s -> Day 4 Store.Rebuild()
    local t1, t2, t3, t4 = 1796001000, 1796087400, 1796173800, 1796260200
    simNow = t1
    Store.Append({ char = charW, econ = econW, type = "AH_BUY", itemID = 77021, qty = 10, unit = 2000, total = -20000, time = t1 })
    simNow = t2
    Store.ConsumeBasis(econW, 77021, 10, { time = t2, portfolioSync = true, verifiedZeroStock = true })
    check(select(1, Store.Basis(econW, 77021)) == 0 and Store.GetBasisResetAt(econW, 77021) == t2,
        "F6: verifiedZeroStock ConsumeBasis zeroes basis and stamps DB.basisResetAt=t2")
    simNow = t3
    Store.Append({ char = charW, econ = econW, type = "AH_BUY", itemID = 77021, qty = 5, unit = 4000, total = -20000, time = t3 })
    simNow = t4
    check(Store.Rebuild().ok == true, "F6: Store.Rebuild succeeds after verifiedZeroStock + re-buy")
    local q21, avg21 = Store.Basis(econW, 77021)
    check(Store.GetBasisResetAt(econW, 77021) == t2 and q21 == 5 and avg21 == 4000,
        string.format("F6: Store.Rebuild retains basisResetAt=%d (not nil/t4) and basis=(5,4000), got resetAt=%s q=%s avg=%s",
            t2, tostring(Store.GetBasisResetAt(econW, 77021)), tostring(q21), tostring(avg21)))

    -- Worked example 2: Pre-history 6@20s + Day 3 5@40s -> ReconcileItemBasis(5, 20000, "buy") -> backward EnsureReplayBase()
    _G.MerchantMasterLedgerDB = {
        schema = 1,
        basis = { [econW] = { [77022] = { qty = 6, avg = 2000, src = "buy" } } },
        days = {},
    }
    Store.Init()
    Store.db.replayBase = nil
    simNow = t3
    Store.Append({ char = charW, econ = econW, type = "AH_BUY", itemID = 77022, qty = 5, unit = 4000, total = -20000, time = t3 })
    check(select(1, Store.Basis(econW, 77022)) == 11, "F6: pre-history 6 + Day 3 buy 5 = 11")
    check(Store.ReconcileItemBasis(econW, 77022, 5, 20000, "buy", { time = t3 + 60 }) == true,
        "F6: ReconcileItemBasis succeeds")
    local q22, avg22, src22 = Store.Basis(econW, 77022)
    check(q22 == 5 and avg22 == 4000 and src22 == "buy", "F6: ReconcileItemBasis sets exact (5, 4000, 'buy')")
    -- Clear replayBase and prove two-event backward undo() recovers exact pre-history (6, 2000)
    Store.db.replayBase = nil
    Store.EnsureReplayBase()
    local rb22 = Store.db.replayBase and Store.db.replayBase.basis and Store.db.replayBase.basis[econW] and Store.db.replayBase.basis[econW][77022]
    check(rb22 and rb22.qty == 6 and approx(rb22.avg, 2000, 0.01),
        string.format("F6: EnsureReplayBase backward undo recovers exact pre-history (6, 2000), got (%s, %s)",
            tostring(rb22 and rb22.qty), tostring(rb22 and rb22.avg)))
    -- Edit Day 3 buy from 5 to 8 and verify syncClear drains all 14 -> post-sync stays exact (5, 4000)
    local buyRow22 = Store.SelectRows({ itemID = 77022 })[1]
    check(buyRow22 and Store.Correct(buyRow22.extra.eid, { action = "edit", qty = 8, total = -32000, unit = 4000 }).ok,
        "F6: editing pre-sync buy replays through syncClear cleanly")
    local q22After, avg22After = Store.Basis(econW, 77022)
    check(q22After == 5 and avg22After == 4000,
        "F6: syncClear drains edited pre-sync qty completely so post-sync basis stays (5, 4000)")

    -- DE origin pool restore + clear across Store.Rebuild()
    Store.ReconcileItemBasis(econW, 77023, 2, 10000, "de", {
        time = t3 + 120,
        deEntries = { { srcItemID = 10504, srcName = "Green Lens", qty = 2, cost = 10000 } },
    })
    check(Store.db.deOriginPool[econW] and Store.db.deOriginPool[econW][77023] and #Store.db.deOriginPool[econW][77023] == 1,
        "F6: ReconcileItemBasis restores deOriginPool when targetSrc=='de'")
    check(Store.Rebuild().ok and Store.db.deOriginPool[econW] and Store.db.deOriginPool[econW][77023]
        and Store.db.deOriginPool[econW][77023][1].srcItemID == 10504,
        "F6: Store.Rebuild preserves reconciled deOriginPool entries")
    Store.ReconcileItemBasis(econW, 77023, 1, 5000, "buy", { time = t3 + 180 })
    check(not (Store.db.deOriginPool[econW] and Store.db.deOriginPool[econW][77023]),
        "F6: ReconcileItemBasis clears deOriginPool when targetSrc=='buy'")
    check(Store.Rebuild().ok and not (Store.db.deOriginPool[econW] and Store.db.deOriginPool[econW][77023]),
        "F6: Store.Rebuild keeps cleared deOriginPool nil for non-DE basis")

    -- DB.basisResetAt survives PruneBefore + Rebuild
    Store.ReconcileItemBasis(econW, 77024, 0, 0, nil, { time = t2 })
    check(Store.GetBasisResetAt(econW, 77024) == t2, "F6: ReconcileItemBasis(targetQty=0) stamps basisResetAt")
    local pruneCut = Store.DayKey(t3)
    check(Store.PruneBefore(pruneCut).ok and Store.Rebuild().ok and Store.GetBasisResetAt(econW, 77024) == t2,
        "F6: basisResetAt persists across PruneBefore checkpoint and subsequent Rebuild")

    -- DB.lastItemPostAt lifecycle
    simNow = t4
    Store.Append({ char = charW, econ = econW, type = "AH_POST", itemID = 77025, qty = 1, unit = 5000, total = -100, time = t4, extra = { auctionID = 881 } })
    check(Store.db.lastItemPostAt[charW] and Store.db.lastItemPostAt[charW][77025] == t4,
        "F8/Store: AH_POST records DB.lastItemPostAt[char][itemID]")
    Store.Append({ char = charW, econ = econW, type = "AH_SELL", itemID = 77025, qty = 1, unit = 5000, total = 4750, time = t4 + 60, extra = { gross = 5000, fee = 250 } })
    check(not (Store.db.lastItemPostAt[charW] and Store.db.lastItemPostAt[charW][77025]),
        "F8/Store: closing all lots via AH_SELL clears DB.lastItemPostAt[char][itemID]")

    -- 20d (F9): StockPortfolioModel M.ResolveGAK post-reset nil & nil lastBuyTs safety + manualGAK precedence
    Store.Append({ char = charW, econ = econW, type = "AH_BUY", itemID = 77030, qty = 4, unit = 2000, total = -8000, time = t1 })
    Store.ConsumeBasis(econW, 77030, 4, { time = t2, portfolioSync = true, verifiedZeroStock = true })
    do
        -- stats.lastBuyTs == nil, Store.GetLastBuyTs == t1 <= t2 -> nil, "none" without error
        local gR1, sR1 = M.ResolveGAK(77030, econW, {}, { [77030] = { smartAvgBuy = 2000, avgBuy = 2000 } })
        check(gR1 == nil and sR1 == "none",
            "F9: ResolveGAK returns nil/'none' after verified zero reset even when stats.lastBuyTs is nil")
        -- Both stats.lastBuyTs and Store.GetLastBuyTs are nil (resetAt > 0 >= 0) -> nil, "none"
        local gR2, sR2 = M.ResolveGAK(77024, econW, {}, { [77024] = { smartAvgBuy = 3000, avgBuy = 3000 } })
        check(gR2 == nil and sR2 == "none",
            "F9: ResolveGAK handles nil stats.lastBuyTs and nil Store.GetLastBuyTs safely -> nil/'none'")
        -- manualGAK remains highest priority after reset
        local gRM, sRM = M.ResolveGAK(77030, econW, { manualGAK = 3500 }, { [77030] = { smartAvgBuy = 2000 } })
        check(gRM == 3500 and sRM == "manual",
            "F9: manualGAK remains highest priority even when basisResetAt is set")
        -- New buy timestamp > resetAt allows smartAvgBuy again
        local gRN, sRN = M.ResolveGAK(77030, econW, {}, { [77030] = { smartAvgBuy = 4000, lastBuyTs = t3 } })
        check(gRN == 4000 and sRN == "smart_avg",
            "F9: purchase newer than resetAt (t3 > t2) resolves smartAvgBuy cleanly")
    end

    -- 20e (F10): DB.roll r.ahGross excluding VENDOR_SELL & O(days) Store.GetRecentAHSellAvg (zero UnpackDayString)
    simNow = t4
    Store.Append({ char = charW, econ = econW, type = "VENDOR_SELL", itemID = 77040, qty = 9, unit = 2000, total = 18000, time = t4 })
    Store.Append({ char = charW, econ = econW, type = "AH_SELL", itemID = 77040, qty = 1, unit = 20000, total = 19000, time = t4 + 10, extra = { gross = 20000, fee = 1000 } })
    local r40 = Store.db.roll[Store.DayKey(t4)][charW][77040]
    check(r40 and r40.sold == 10 and r40.gross == 38000 and r40.ahSold == 1 and r40.ahGross == 20000,
        "F10: DB.roll tracks pure r.ahGross=20000 alongside r.ahSold=1, excluding VENDOR_SELL")
    local unpackCalls = 0
    local origUnpack = Store.UnpackDayString
    Store.UnpackDayString = function(...) unpackCalls = unpackCalls + 1; return origUnpack(...) end
    local avg40, qty40, gross40 = Store.GetRecentAHSellAvg(econW, 77040, 30)
    Store.UnpackDayString = origUnpack
    check(unpackCalls == 0 and avg40 == 20000 and qty40 == 1 and gross40 == 20000,
        string.format("F10: GetRecentAHSellAvg returns 20000c (2g, not 38s) with 0 UnpackDayString calls (got avg=%s unpacks=%d)",
            tostring(avg40), unpackCalls))
    check(Store.GetRecentAHSellAvg("Normal-Alliance", 77040, 30) == nil,
        "F10: GetRecentAHSellAvg isolates economies cleanly")

    -- rollupSchema 3 -> 4 migration backfill
    local dKey4 = Store.DayKey(t4)
    _G.MerchantMasterLedgerDB = {
        schema = 1,
        subSchema = 2,
        rollupSchema = 3,
        roll = { [dKey4] = { [charW] = { [77041] = { sold = 10, gross = 38000, ahSold = 1 } } } },
        days = {
            [dKey4] = {
                r = {
                    { time = t4, char = charW, econ = econW, type = "VENDOR_SELL", itemID = 77041, qty = 9, unit = 2000, total = 18000, where = "Vendor", extra = {} },
                    { time = t4 + 5, char = charW, econ = econW, type = "AH_SELL", itemID = 77041, qty = 1, unit = 20000, total = 19000, where = "AH", extra = { gross = 20000, fee = 1000 } },
                },
            },
        },
    }
    Store.Init()
    check(Store.db.rollupSchema == 4 and Store.GetRecentAHSellAvg(econW, 77041, 30) == 20000,
        "F10: Store.Init upgrades rollupSchema 3 -> 4 and backfills r.ahGross cleanly")

    -- Restore Wave 1 test mocks
    _G.MerchantMasterLedgerDB = savedLedgerDB
    Store.Init()
    if Store and savedStoreBasis then Store.Basis = savedStoreBasis end
    if savedSniper then
        savedSniper.IsNeutralAH = savedIsNeutralAH
    end
    ns.SniperEngine = savedSniper
    ns.GetDynamicAuctionCut = savedGetDynCut
    if ns.app then ns.app.charKey = savedCharKey end
    ns.activeChar = savedActiveChar
    ns.ResolveEconKey = savedResolveEcon
    ns.DetectActiveEconomy = savedDetectEcon
    ns.ArmoryData = savedArmoryData
    ns.RequestItemDataLoad = savedReqLoad
    ns.SyncLiveVendorSell = savedSyncLive
    ns.ITEM_VENDOR_SELL = savedItemVendorSell
    ns._evalCache = savedEvalCache
    _G.time = savedTimeFn
end

-- Restore globals cleanly
M.Invalidate()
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

print("PASS: test_stock_portfolio (" .. tostring(host.assertions and host.assertions() or "ok") .. " assertions)")
