-- Stage B chart and tooltip contract checks; UI view checks are appended by the UI owner.
local root = (((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./") .. "../")
local scratch = ((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./")
local harness = assert(io.open(scratch .. "test_analytics.lua", "rb"))
local harnessSource = harness:read("*a")
harness:close()
-- Keep all original assertions visible and carry their failure count through this suite.
harnessSource = harnessSource:gsub("if #failures > 0 then error%(table%.concat%(failures,.*", "return #failures")
local priorFailures = assert(loadstring(harnessSource, "@" .. scratch .. "test_analytics.lua"))()
local ns = assert(_G.MerchantMasterAnalytics)
local hostNS = assert(_G._MM_TEST_HOST)
assert(loadfile(root .. "Analytics/Tooltips.lua"))("MerchantMaster", hostNS)
local assertions = 0
local function check(value, message)
    assertions = assertions + 1
    assert(value, "accounting ui assertion " .. assertions .. ": " .. message)
end

do
    local chart = ns.Chart.CreateLineChart(UIParent, 528, 195, { formatY = tostring })
    local points = {}
    for i = 1, 12 do points[i] = { day = "D" .. i, value = i } end
    chart:SetData({ { name = "Gold", points = points } })
    check(#(chart._grids or {}) == 0, "legacy hidden grid dash textures are removed")
    chart:Layout(900, 500)
    check(chart.plotWidth == 806 and chart.plotHeight == 426, "Layout updates plot dimensions with 26px bottom X-axis pad")
    local cursor = 200
    _G.GetCursorPosition = function() return cursor, 0 end
    chart.plot:GetScript("OnMouseDown")(chart.plot)
    cursor = 200 + chart.plotWidth * 0.7
    chart.plot:GetScript("OnMouseUp")(chart.plot)
    check(chart._zoomRange and chart._zoomRange[2] - chart._zoomRange[1] >= 2, "drag selects a range spanning at least two points")
    check(chart.resetZoom:IsShown(), "zoom reveals Reset Zoom control")
    local rawPoints = {}
    for i = 1, 100 do rawPoints[i] = { day = "P" .. i, value = i } end
    local lineChart = ns.Chart.CreateLineChart(UIParent, 528, 195, { formatY = tostring })
    lineChart:SetData({ { name="Long", points=rawPoints } })
    local left = lineChart.plot:GetLeft() or 0
    cursor = left + lineChart.plotWidth * 0.1; lineChart.plot:GetScript("OnMouseDown")(lineChart.plot, "LeftButton")
    cursor = left + lineChart.plotWidth * 0.8; lineChart.plot:GetScript("OnMouseUp")(lineChart.plot, "LeftButton")
    check(lineChart._zoomRange and lineChart._zoomRange[2] - lineChart._zoomRange[1] >= 2, "100-point line chart supports range zoom")
    local rawBars = {}; for i=1,60 do rawBars[i]={day="B"..i,value=i} end
    local barChart = ns.Chart.CreateBarChart(UIParent, 528, 195, { formatY=tostring })
    barChart:SetData(rawBars)
    left = barChart.plot:GetLeft() or 0
    cursor = left + barChart.plotWidth * 0.1; barChart.plot:GetScript("OnMouseDown")(barChart.plot,"LeftButton")
    cursor = left + barChart.plotWidth * 0.8; barChart.plot:GetScript("OnMouseUp")(barChart.plot,"LeftButton")
    check(barChart._zoomRange and barChart._rawPointCount==60, "60-bar chart zoom retains the unsampled raw input")
    local beforeZoomCount = barChart._rawPointCount
    barChart:Layout(900,500)
    check(barChart._rawPointCount==beforeZoomCount and barChart._zoomRange~=nil, "chart layout resize preserves zoom and every raw bar")
    barChart.resetZoom:GetScript("OnClick")(barChart.resetZoom)
    check(barChart._rawPointCount==60 and barChart._zoomRange==nil, "Reset Zoom restores all 60 unsampled bars")
    local noZoom = ns.Chart.CreateLineChart(UIParent,528,195,{formatY=tostring})
    noZoom:SetData({{name="x",points=rawPoints}})
    cursor=0; noZoom.plot:GetScript("OnMouseDown")(noZoom.plot,"RightButton"); cursor=200
    noZoom.plot:GetScript("OnMouseUp")(noZoom.plot,"RightButton")
    check(noZoom._zoomRange==nil, "right-button drag does not zoom")
    noZoom:Clear(); noZoom:Layout(900,500)
    check(noZoom.empty:IsShown() and noZoom._rawPointCount==0, "empty chart stays empty after layout")
    chart.resetZoom:GetScript("OnClick")(chart.resetZoom)
    check(chart._zoomRange == nil and not chart.resetZoom:IsShown() and chart._rawPointCount == 12, "reset restores the full series")
end

do
    local tooltip = CreateFrame("GameTooltip", nil, UIParent)
    -- This formatting fixture executes deferred work immediately; the real timer/host
    -- contract (including cold misses) is exercised by bench_mm_perf.lua.
    local oldTooltipTimer=_G.C_Timer
    _G.C_Timer={After=function(_,fn) fn() end}
    local model, inventory = ns.Model, ns.Inventory
    local apiNS = hostNS
    local oldFormat = apiNS.FormatMoneyCompact
    apiNS.FormatMoneyCompact = function(value) return tostring(value) end
    local oldDB, oldShift = _G.MerchantMasterDB, _G.IsShiftKeyDown
    _G.MerchantMasterDB = { anTooltips = true, anTooltipInventory = true }
    _G.IsShiftKeyDown = function() return false end
    tooltip.GetItem = function() return "Sample Item", "|Hitem:12345::::::::|h[Sample Item]|h" end
    tooltip.GetTooltipData = function() return { stackCount = 4 } end
    ns.Model = {
        GetPriceSource = function(key)
            return ({ AvgSell = 300, AvgBuy = 100, CurBasis = 80, AvgProfit = 150, SaleRate = 1, NumExpires = 5 })[key]
        end,
        GetItemStats = function() return { minSell = 250, maxSell = 350, lastSoldUnit = 275 } end,
        GetSaleHint = function() return { isSlowing = true, expSinceSale = 5 } end,
    }
    ns.Inventory = { GetItemBreakdown = function()
        return { total = 9, byChar = { { char = "Mage-Realm", shortName = "Mage", bags = 2, bank = 3, mail = 1,
            inTransit = 1, ah = 2, updatedAt = time() - 1, stale = true } } }
    end }
    local function clearTooltip()
        tooltip:ClearLines()
        local onCleared = tooltip:GetScript("OnTooltipCleared")
        if onCleared then onCleared(tooltip) end
    end
    check(ns.Tooltips.OnTooltipItem(tooltip), "accounting tooltip resolves item ID from GetItem hyperlink")
    local function lines()
        return table.concat(tooltip._lines or {}, "\n")
    end
    local once = lines()
    local onceCount = tooltip:NumLines()
    check(once:find("Avg Sell", 1, true) and once:find("Slowing", 1, true), "tooltip shows sell price and slowing hint")
    check(once:find("Mage (stale)", 1, true) and once:find("Total Inventory", 1, true), "tooltip shows stale per-character inventory and total")
    check(once:find("1%", 1, true), "sale rate uses the 0-to-100 export convention")
    ns.Tooltips.OnTooltipItem(tooltip)
    check(tooltip:NumLines() == onceCount, "repeated callback for the same item does not duplicate accounting lines")
    _G.IsShiftKeyDown = function() return true end
    clearTooltip()
    ns.Tooltips.OnTooltipItem(tooltip)
    local stacked = lines()
    check(stacked:find("x4", 1, true) and stacked:find("1200", 1, true), "shift tooltip multiplies unit prices by stack size")
    check(stacked:find("1000 / 1400", 1, true) and stacked:find("Last Sold", 1, true), "min, max, and last sold unit prices use the stack multiplier")
    clearTooltip()
    ns.Tooltips.OnTooltipItem(tooltip)
    check(tooltip:NumLines() == onceCount, "recycled tooltip adds the same number of lines")
    clearTooltip()
    tooltip.GetItem = function() return nil, nil end
    tooltip.GetTooltipData = function() return {} end
    check(not ns.Tooltips.OnTooltipItem(tooltip, nil, 1) and tooltip:NumLines() == 0, "unresolved IDs add no lines")
    local secret = {}
    local oldSecret = _G.issecretvalue
    _G.issecretvalue = function(value) return value == secret end
    check(not ns.Tooltips.OnTooltipItem(tooltip, secret, 1) and tooltip:NumLines() == 0, "secret IDs are ignored without coercion")
    check(not ns.Tooltips.OnTooltipItem(tooltip, "unrecognized") and not ns.Tooltips.OnTooltipItem(tooltip, {})
        and not ns.Tooltips.OnTooltipItem(tooltip, false), "invalid item ID types are ignored safely")
    clearTooltip()
    check(ns.Tooltips.OnTooltipItem(tooltip, "item:12345") and tooltip:NumLines()>0, "item hyperlink argument resolves to its numeric ID")
    clearTooltip()
    _G.issecretvalue = oldSecret
    local oldSecretTable, oldContainer = _G.issecrettable, _G.C_Container
    local bagOwner = { GetBagID=function() return 0 end, GetID=function() return 2 end }
    tooltip.GetOwner=function() return bagOwner end
    tooltip.GetItem=function() return nil,nil end
    tooltip.GetTooltipData=function() return {} end
    _G.C_Container={GetContainerItemInfo=function(bag,slot)
        check(bag==0 and slot==2, "tooltip stack fallback queries owner bag and slot")
        return {itemID=12345,stackCount=7}
    end}
    _G.IsShiftKeyDown=function() return true end
    clearTooltip()
    check(ns.Tooltips.OnTooltipItem(tooltip) and lines():find("x7",1,true), "owner lookup resolves item and uses bag stack count")
    local poisonedOwner=setmetatable({}, {__index=function() error("secret owner access") end})
    tooltip.GetOwner=function() return poisonedOwner end
    _G.issecrettable=function(value) return value==poisonedOwner end
    clearTooltip()
    check(not ns.Tooltips.OnTooltipItem(tooltip) and tooltip:NumLines()==0, "secret owner parent is ignored safely")
    local oldBreakdown=ns.Inventory.GetItemBreakdown
    local poisonedInventory=setmetatable({}, {__index=function() error("secret inventory access") end})
    ns.Inventory.GetItemBreakdown=function() return {byChar=poisonedInventory,total=4} end
    _G.issecrettable=function(value) return value==poisonedInventory end
    tooltip.GetOwner=function() return nil end
    clearTooltip()
    local ok = pcall(ns.Tooltips.OnTooltipItem,tooltip,12345,1)
    check(ok, "secret inventory character table does not raise")
    ns.Inventory.GetItemBreakdown=oldBreakdown
    _G.issecrettable, _G.C_Container = oldSecretTable, oldContainer
    _G.MerchantMasterDB = { anTooltips = false, anTooltipInventory = true }
    clearTooltip()
    check(ns.Tooltips.OnTooltipItem(tooltip, 12345, 1) and lines():find("MerchantMaster Inventory", 1, true)
        and not lines():find("MerchantMaster Accounting", 1, true),
        "disabling accounting tooltips keeps standalone inventory section enabled")
    _G.MerchantMasterDB = { anTooltips = false, anTooltipInventory = false }
    clearTooltip()
    check(not ns.Tooltips.OnTooltipItem(tooltip, 12345, 1) and tooltip:NumLines() == 0,
        "disabling both accounting and inventory tooltips suppresses all analytics lines")
    _G.MerchantMasterDB = { ttEnabled = false }
    clearTooltip()
    check(not ns.Tooltips.OnTooltipItem(tooltip, 12345, 1) and tooltip:NumLines() == 0,
        "tooltip master toggle disables both accounting and inventory lines")
    ns.Model, ns.Inventory = model, inventory
    _G.C_Timer=oldTooltipTimer
    apiNS.FormatMoneyCompact = oldFormat
    _G.MerchantMasterDB, _G.IsShiftKeyDown = oldDB, oldShift
end

do
    local captured = {}
    local tooltip = {
        GetItem = function() return "Rich Item", "|Hitem:54321::::::::|h[Rich Item]|h" end,
        GetTooltipData = function() return { stackCount = 1 } end,
        AddDoubleLine = function(_, l, r, rL, gL, bL, rR, gR, bR)
            captured[#captured + 1] = { l, r, rL, gL, bL, rR, gR, bR }
        end,
        ClearLines = function() captured = {} end,
        NumLines = function() return #captured end,
        HookScript = function(self, ev, fn)
            self._hooks = self._hooks or {}
            self._hooks[ev] = fn
        end,
    }
    local function resetTip()
        tooltip:ClearLines()
        if tooltip._hooks and tooltip._hooks.OnTooltipCleared then
            tooltip._hooks.OnTooltipCleared(tooltip)
        end
    end
    local function nearRGB(a, b)
        return type(a) == "number" and type(b) == "number" and math.abs(a - b) < 0.02
    end
    local function findRow(prefix)
        for _, row in ipairs(captured) do
            if type(row[1]) == "string" and row[1]:find(prefix, 1, true) then
                return row
            end
        end
        return nil
    end

    local oldTimer = _G.C_Timer
    local oldDB = _G.MerchantMasterDB
    local oldShift = _G.IsShiftKeyDown
    local oldAlt = _G.IsAltKeyDown
    local oldModel = ns.Model
    local oldInv = ns.Inventory
    local oldFormat = hostNS.FormatMoneyCompact

    _G.C_Timer = { After = function(_, fn) fn() end }
    _G.IsShiftKeyDown = function() return false end
    _G.IsAltKeyDown = function() return false end
    hostNS.FormatMoneyCompact = function(v) return tostring(v) end

    local mockPrices = { AvgSell = 25000, AvgBuy = 12000, CurBasis = 0, AvgProfit = 10000, SaleRate = nil, NumExpires = 0 }
    ns.Model = {
        GetPriceSource = function(key) return mockPrices[key] end,
        GetItemStats = function() return { minSell = 20000, maxSell = 30000, lastSoldUnit = 24000 } end,
        GetSaleHint = function() return nil end,
    }
    ns.Inventory = {
        GetItemBreakdown = function()
            return {
                total = 8,
                byChar = {
                    { char = "Main-Realm", shortName = "Main", bags = 7, bank = 1, mail = 0, inTransit = 0, ah = 0, updatedAt = time() - 5, stale = false },
                    { char = "ZeroAlt-Realm", shortName = "ZeroAlt", bags = 0, bank = 0, mail = 0, inTransit = 0, ah = 0, updatedAt = time() - 5, stale = false },
                },
            }
        end,
    }

    -- 1. Default prefs: RGB colors, ttInvHideZero=true, ttHideEmpty=true, ttInvCompact=true
    _G.MerchantMasterDB = { anTooltips = true, anTooltipInventory = true }
    ns.Tooltips.Invalidate()
    resetTip()
    check(ns.Tooltips.OnTooltipItem(tooltip, 54321, 1) == true, "tooltip renders with default TooltipPrefs")

    local hdr = captured[1]
    check(hdr and hdr[1] == "MerchantMaster Accounting"
        and nearRGB(hdr[3], 1.00) and nearRGB(hdr[4], 0.82) and nearRGB(hdr[5], 0.00),
        "accounting tooltip line 1 uses Gold header 'MerchantMaster Accounting'")

    local avgSellRow = findRow("  Avg Sell")
    check(avgSellRow ~= nil
        and nearRGB(avgSellRow[3], 0.90) and nearRGB(avgSellRow[4], 0.92) and nearRGB(avgSellRow[5], 0.95)
        and nearRGB(avgSellRow[6], 0.96) and nearRGB(avgSellRow[7], 0.97) and nearRGB(avgSellRow[8], 0.99),
        "2-space indented accounting label uses off-white RGB")

    local mainAltRow = findRow("    Main")
    check(mainAltRow ~= nil
        and nearRGB(mainAltRow[3], 0.86) and nearRGB(mainAltRow[4], 0.72) and nearRGB(mainAltRow[5], 0.54)
        and mainAltRow[2] == "8 (7 bags, 1 bank, 0 mail, 0 AH)",
        "4-space indented alt row uses warm tan RGB and compact format '8 (7 bags, 1 bank, 0 mail, 0 AH)'")

    check(findRow("ZeroAlt") == nil, "ttInvHideZero=true hides 0-count characters by default")
    check(findRow("Current Basis") == nil and findRow("Sale Rate / Expires") == nil,
        "ttHideEmpty=true hides CurBasis=0 and nil SaleRate with 0 expires")

    -- 2. ttInvHideZero=false, ttHideEmpty=false, ttInvCompact=false
    _G.MerchantMasterDB.ttInvHideZero = false
    _G.MerchantMasterDB.ttHideEmpty = false
    _G.MerchantMasterDB.ttInvCompact = false
    resetTip()
    check(ns.Tooltips.OnTooltipItem(tooltip, 54321, 1) == true, "tooltip renders with verbose/non-hidden options")
    local zeroAltRow = findRow("    ZeroAlt")
    local mainVerbose = findRow("    Main")
    local basisRow = findRow("  Current Basis")
    local rateRow = findRow("  Sale Rate / Expires")
    check(zeroAltRow ~= nil, "ttInvHideZero=false shows 0-count alt rows")
    check(mainVerbose and mainVerbose[2] == "Bags 7, Bank 1, Mail 0, In-Transit 0, AH 0",
        "ttInvCompact=false uses verbose inventory format")
    check(basisRow ~= nil and rateRow ~= nil and rateRow[2] == "- / 0",
        "ttHideEmpty=false shows Current Basis=0 and Sale Rate / Expires='- / 0'")

    -- 3. ttPriceFormat = "icons" uses coin icon texture markup
    _G.MerchantMasterDB.ttPriceFormat = "icons"
    resetTip()
    ns.Tooltips.OnTooltipItem(tooltip, 54321, 1)
    local iconSellRow = findRow("  Avg Sell")
    check(iconSellRow ~= nil and iconSellRow[2]:find("|TInterface\\MoneyFrame\\UI-", 1, true) ~= nil,
        "ttPriceFormat='icons' renders WoW coin icon texture markup")

    -- 4. ttModifier = "alt" suppresses when Alt is not held and shows when Alt is held
    _G.MerchantMasterDB.ttModifier = "alt"
    _G.IsAltKeyDown = function() return false end
    resetTip()
    check(ns.Tooltips.OnTooltipItem(tooltip, 54321, 1) == false and #captured == 0,
        "ttModifier='alt' suppresses tooltip when Alt is not held")
    _G.IsAltKeyDown = function() return true end
    resetTip()
    check(ns.Tooltips.OnTooltipItem(tooltip, 54321, 1) == true and #captured > 0,
        "ttModifier='alt' displays tooltip when Alt is held")

    -- 5. ttEnabled = false disables all lines
    _G.MerchantMasterDB.ttEnabled = false
    resetTip()
    check(ns.Tooltips.OnTooltipItem(tooltip, 54321, 1) == false and #captured == 0,
        "ttEnabled=false disables all tooltip lines")

    ns.Model, ns.Inventory = oldModel, oldInv
    _G.C_Timer = oldTimer
    hostNS.FormatMoneyCompact = oldFormat
    _G.MerchantMasterDB = oldDB
    _G.IsShiftKeyDown = oldShift
    _G.IsAltKeyDown = oldAlt
    ns.Tooltips.Invalidate()
end

do
    local source = assert(io.open(root .. "Analytics/Chart.lua", "rb")):read("*a")
    check(not source:match('SetScript%s*%(%s*["\']On' .. "Update[" .. "']"), "Chart.lua contains no OnUpdate script")
    check(not source:find("C_Timer." .. "NewTicker", 1, true), "Chart.lua contains no repeating ticker")
    source = assert(io.open(root .. "Analytics/Tooltips.lua", "rb")):read("*a")
    check(not source:match('SetScript%s*%(%s*["\']On' .. "Update[" .. "']"), "Tooltips.lua contains no OnUpdate script")
    check(not source:find("C_Timer." .. "NewTicker", 1, true), "Tooltips.lua contains no repeating ticker")
end

do
    local ui = assert(ns.UI)
    local core = 0
    for _ in pairs(ui.tables or {}) do core = core + 1 end
    check(core == 8, "analytics keeps exactly eight core sortable tables")
    check(type(ui.auxTables) == "table", "auxiliary item tables have a separate registry")
    check(#ui.GetSidebarControls("an_ledger") == 5 or #ui.GetSidebarControls("an_ledger") == 6,
        "ledger toolbar additions preserve sidebar control contract")
    check(ui.Columns.an_items[2].key == "profit", "Profit remains second in default item columns")
    local avgBuyColumn; for _,col in ipairs(ui.Columns.an_items) do if col.key=="avgBuy" then avgBuyColumn=col end end
    check(avgBuyColumn and avgBuyColumn.render({avgBuy=nil})=="-", "missing average buy prices render as unavailable instead of zero")
    local total = 0
    for _, col in ipairs(ui.Columns.an_ledger) do total = total + col.width + 5 end
    check(total <= 1048, "ledger columns fit the default width")
    total = 0
    for _, col in ipairs(ui.Columns.an_items) do total = total + col.width + 5 end
    check(total <= 1048, "item columns fit the default width")
    local window = hostNS.Window
    check(window and ui.content, "window layout integration is registered with the analytics content")
    if window and ui.content then
        local overview = ui.views.an_overview
        if overview and overview.profit then
            overview:Show()
            window.LayoutAnalytics(ns, 1320)
            check(overview.profit.plotWidth == 560, "minimum window width produces the expected chart plot width")
            window.LayoutAnalytics(ns, 1920)
            check(overview.profit.plotWidth == 860, "maximum window width produces the expected chart plot width")
        end
        for _, tab in ipairs({"an_overview","an_ledger","an_items","an_portfolio","an_invest","an_writs"}) do
            local v=ui.views[tab]
            if v then v:Show(); window.LayoutAnalytics(ns,1320); window.LayoutAnalytics(ns,1920) end
        end
        window.LayoutAnalytics(ns, 1320)
        window.LayoutAnalytics(ns, 1920)
        local hostApp=hostNS.app
        check(hostApp and hostApp.layoutWindow and hostApp.panel, "host panel exposes the live analytics resize path")
        if hostApp and hostApp.layoutWindow and hostApp.panel then
            local oldActive, oldW, oldH = hostApp.activeTab, hostApp.panel:GetWidth(), hostApp.panel:GetHeight()
            hostApp.panel:Show()
            for _, size in ipairs({{1320,730},{1920,1200}}) do
                hostApp.panel:SetSize(size[1],size[2])
                for _, tab in ipairs({"an_overview","an_ledger","an_items","an_portfolio","an_invest","an_writs"}) do
                    hostApp.activeTab=tab
                    local v=ui.views[tab]; if v then v:Show() end
                    hostApp.layoutWindow()
                end
            end
            hostApp.activeTab=oldActive
            if oldW and oldH then hostApp.panel:SetSize(oldW,oldH) end
        end
        local tbl = ui.tables.an_items
        if tbl and window.LayoutTable then
            window.LayoutTable(tbl, 1320, 0)
            local minRight = tbl.colX[#tbl.columns] + tbl.columns[#tbl.columns].width
            window.LayoutTable(tbl, 1920, 0)
            local maxRight = tbl.colX[#tbl.columns] + tbl.columns[#tbl.columns].width
            check(minRight <= 1320 and maxRight <= 1920, "sortable columns stay inside both supported window widths")
        end
    end
    local items = ui.views.an_items
    if items then
        check(items.preset and items.sales and items.purchases and items.expired and items.slow,
            "item presets expose resale, sales, purchases, expired, and slowing views")
        check(items.source and items.faction and items.chars and items.group and items.rarity,
            "item toolbar exposes source, faction, character, grouping, and rarity filters")
        local oldOptional = MerchantMasterDB.anItemOptional
        ui.ShowColumnPicker()
        check(ui.columnChoices and ui.columnChoices.avgProfit and ui.choiceMenu:IsShown(), "optional column picker opens")
        ui.columnChoices.avgProfit:GetScript("OnClick")(ui.columnChoices.avgProfit)
        check(#ui.tables.an_items.columns > #ui.Columns.an_items, "optional column selection rebuilds the item table")
        MerchantMasterDB.anItemOptional = oldOptional; ui.RebuildItemColumns()
        ui.ShowColumnPicker()
        ui.columnChoices.bought:GetScript("OnClick")(ui.columnChoices.bought)
        local hasBought=false; for _,col in ipairs(ui.tables.an_items.columns) do if col.key=="bought" then hasBought=true end end
        check(not hasBought, "column picker can hide a default core metric")
        ui.ShowColumnPicker(); ui.widthModeButton:GetScript("OnClick")(ui.widthModeButton)
        check(MerchantMasterDB.anItemWidthMode=="Wide", "column picker exposes a width preset")
        ui.ShowColumnPicker(); ui.resetColumnButton:GetScript("OnClick")(ui.resetColumnButton)
        local resetBought=false; for _,col in ipairs(ui.tables.an_items.columns) do if col.key=="bought" then resetBought=true end end
        check(resetBought and MerchantMasterDB.anItemWidthMode==nil, "Reset Columns restores default visibility and widths")
        local width=0; for _,col in ipairs(ui.tables.an_items.columns) do width=width+col.width+5 end
        check(width<=1048, "item column width presets preserve the core table width budget")
        local oldDetail, requestedDetailKey = ns.Model.GetItemDetail, nil
        ns.Model.GetItemDetail = function(id)
            requestedDetailKey=id
            return { itemID=type(id)=="table" and id.itemID or id, name="Detail Item", windows={ d7={sold=2, totalSales=200}, d30={}, all={} },
                inventory={total=4,bags=1,bank=2,mail=1,byChar={{char="Alt",shortName="Alt",bags=1,bank=2,mail=1,stale=true}}},
                transactions={{eid="e1",itemID=id,time=1,type="AH_SELL",qty=1,unit=100,total=100,counterparty="Buyer"}} }
        end
        ui.ShowItemDetail(123)
        check(items.detail:IsShown() and items.detail.history, "item detail opens with its auxiliary transaction history table")
        check(items.detail.body:GetText():find("Cross%-Alt Inventory"), "detail includes cross-character inventory")
        ui.OpenItemRow({itemID=321,name="Variant Item",variant="suffix:42",itemLevel=23},"an_items","LeftButton")
        check(type(requestedDetailKey)=="table" and requestedDetailKey.itemID==321 and requestedDetailKey.variant=="suffix:42"
            and ui.detailKey.variant=="suffix:42", "clicking a specific-group row opens that exact item variant")
        check(#items.detail.history.scrollBox._dp:GetCollection()==1, "variant detail displays its transaction history")
        ns.Model.GetItemDetail = oldDetail
        ui.ShowCorrection({eid="e1"})
        check(ui.modal:IsShown(), "transaction correction opens a confirmation modal")
        local oldCorrect, corrected = ns.Store.Correct, nil
        ns.Store.Correct = function(eid, request) corrected = eid .. ":" .. request.action; return {ok=true} end
        ui.correctionConfirm:GetScript("OnClick")(ui.correctionConfirm)
        check(corrected == "e1:delete", "transaction delete confirmation calls Store.Correct")
        do
            local hostApp=hostNS.app
            local oldRefresh,oldCompute,oldDetailFn=hostApp.refresh,ns.Model.Compute,ns.Model.GetItemDetail
            local removed,detailKeySeen=false,nil
            ns.Model.Compute=function() return {rows={}} end
            ns.Model.GetItemDetail=function(key)
                detailKeySeen=key
                return {itemID=321,name="Variant Item",windows={d7={},d30={},all={}},transactions=removed and {} or
                    {{eid="remove-me",itemID=321,time=2,type="AH_SELL",qty=1,unit=10,total=10}}}
            end
            hostApp.refresh=function() ui.Refresh("an_items",ui.content) end
            ui.ShowItemDetail({itemID=321,variant="suffix:42"})
            ns.Store.Correct=function() removed=true; return {ok=true} end
            ui.ShowCorrection({eid="remove-me"}); ui.correctionConfirm:GetScript("OnClick")(ui.correctionConfirm)
            check(type(detailKeySeen)=="table" and detailKeySeen.variant=="suffix:42", "successful correction refreshes detail with the same variant key")
            check(#items.detail.history.scrollBox._dp:GetCollection()==0, "deleted transaction disappears from refreshed detail history")
            hostApp.refresh,ns.Model.Compute,ns.Model.GetItemDetail=oldRefresh,oldCompute,oldDetailFn
        end
        ns.Store.Correct=function() return {ok=false,err="blocked"} end
        ui.ShowCorrection({eid="e2"}); ui.correctionConfirm:GetScript("OnClick")(ui.correctionConfirm)
        check(ui.modal:IsShown() and ui.modal.edit:GetText():find("blocked",1,true), "failed correction remains visible with its error")
        ui.correctionCancel:GetScript("OnClick")(ui.correctionCancel)
        ui.ShowCorrection({eid="group",rawEventIDs={"e1","e2"}})
        check(not ui.correctionConfirm:IsEnabled(), "grouped ledger rows cannot delete a single event")
        ui.correctionCancel:GetScript("OnClick")(ui.correctionCancel)
        ns.Store.Correct = oldCorrect
    end
    local oldPortfolioView = MerchantMasterDB.anPortfolioView
    MerchantMasterDB.anPortfolioView = "inventory"
    if ui.content and hostNS and hostNS.app then
        ui.Refresh("an_portfolio", ui.content)
        local portfolio = ui.views.an_portfolio
        check(portfolio.inventoryPane:IsShown() and portfolio.inventoryTable, "portfolio item inventory view opens")
        check(ui.auxTables.an_inventory_matrix ~= nil, "inventory matrix table is auxiliary")
    end
    MerchantMasterDB.anPortfolioView = oldPortfolioView
    local oldCompute,oldQuery,oldHint=ns.Model.Compute,ns.Model.QueryLedger,ns.Model.GetSaleHint
    local oldIntradayPeriod=MerchantMasterDB.anPeriod; MerchantMasterDB.anPeriod="today"
    local hintCalls,logCalls=0,0
    ns.Model.Compute=function() return {kpis={profit=100,sales=200,purchases=50,depLost=0,lootValue=0,wealthChange=10,unexplained=0,
        avgDailyProfit=10,avgDailySales=20,avgDailyPurchases=5,prevProfit=80,profitDeltaPct=25,prevSales=100,salesDeltaPct=100,
        prevPurchases=25,purchasesDeltaPct=100,high52w=1000,low52w=100},top={{itemID=77,name="Hint Item"}},wealth={},profitByDay={},activityFeed={},
        intradayWealth={{label="12:34",time=time(),gold=100,items=40,listed=20,total=160}}} end
    ns.Model.GetSaleHint=function() hintCalls=hintCalls+1; return {action="reprice",reason="Test reason",expSinceSale=3,isSlowing=false} end
    ns.Model.QueryLedger=function(filters,cursor,limit)
        logCalls=logCalls+1
        check(filters.types and filters.types.AUCTION_LOG and cursor==0 and limit==5,"activity drawer queries a bounded auction-log slice")
        return {rows={{charShort="Main",type="AUCTION_LOG",extra={action="Reprice",reason="Undercut"}}}}
    end
    ui.Refresh("an_overview",ui.content)
    check(ui.views.an_overview.kpis[1].value:GetText():find("Avg/Day",1,true), "overview displays pace from nested KPI metrics")
    check(ui.views.an_overview.kpis[1].tip:find("+25.0%",1,true), "overview renders the model percentage delta without multiplying it")
    local wealthChart=ui.views.an_overview.wealth
    check(wealthChart.title:GetText():find("Intraday",1,true) and #wealthChart._inputSeries==4,
        "today wealth chart uses intraday points and the four selectable storage series")
    check(wealthChart._rawCategories[1]:match("^%d%d:%d%d$"),"intraday wealth labels use readable hour and minute times")
    MerchantMasterDB.anPeriod="30d"; ui.Refresh("an_overview",ui.content)
    check(not wealthChart.title:GetText():find("Intraday",1,true),"a historical period keeps the daily wealth graph even when today's intraday points exist")
    MerchantMasterDB.anPeriod="today"
    check(hintCalls==0 and logCalls==0,"sale diagnostics do no extra model work while the activity drawer is closed")
    local hostApp=hostNS.app; local oldRefresh=hostApp.refresh; hostApp.refresh=function() end
    ui.views.an_overview.seriesButton:GetScript("OnClick")(ui.views.an_overview.seriesButton)
    ui.seriesChoices.total:GetScript("OnClick")(ui.seriesChoices.total)
    ui.Refresh("an_overview",ui.content)
    local hasTotal=false; for _,serie in ipairs(wealthChart._inputSeries) do if serie.name=="Total" then hasTotal=true end end
    check(not hasTotal,"wealth series menu toggles displayed graph series")
    MerchantMasterDB.anWealthSeries=nil
    MerchantMasterDB.anShowActivity=true; ui.Refresh("an_overview",ui.content)
    check(hintCalls>0 and logCalls>0 and ui.views.an_overview.feed:GetText():find("Reprice: Undercut",1,true),
        "open activity drawer shows bounded sale hints and recent auction action/reason diagnostics")
    MerchantMasterDB.anShowActivity=nil; hostApp.refresh=oldRefresh
    ns.Model.Compute,ns.Model.QueryLedger,ns.Model.GetSaleHint=oldCompute,oldQuery,oldHint
    MerchantMasterDB.anPeriod=oldIntradayPeriod
    ui.ShowSettings()
    check(ui.settingsActions and ui.settingsActions.prune and ui.settingsActions.import and ui.settingsActions.export and ui.settingsActions.csv,
        "accounting settings expose prune, import, export, and CSV actions")
    check(ui.settingsActions.retention~=nil, "accounting settings expose a retention selector")
    MerchantMasterDB.anRetentionDays=90; ui.settingsActions.retention:GetScript("OnClick")(ui.settingsActions.retention)
    check(MerchantMasterDB.anRetentionDays==180, "retention selector chooses 180 days")
    ui.settingsActions.retention:GetScript("OnClick")(ui.settingsActions.retention)
    check(MerchantMasterDB.anRetentionDays==365, "retention selector chooses 365 days")
    ui.settingsActions.retention:GetScript("OnClick")(ui.settingsActions.retention)
    check(MerchantMasterDB.anRetentionDays==90, "retention selector cycles back to 90 days")
    ui.settingsActions.prune:GetScript("OnClick")(ui.settingsActions.prune)
    check(ui.prunePreview and ui.pruneConfirm and ui.pruneCancel, "prune displays preview and confirm/cancel controls")
    local oldPrune, oldPreview, pruned, previewCutoff = ns.Store.PruneBefore, ns.Store.PreviewPrune, nil, nil
    ns.Store.PreviewPrune=function(day) previewCutoff=day; return {ok=true,rowsToPrune=3,daysToPrune=2,estBytesAfter=10} end
    ui.settingsActions.prune:GetScript("OnClick")(ui.settingsActions.prune)
    check(type(previewCutoff)=="string" and previewCutoff:match("^%d%d%d%d%-%d%d%-%d%d$"), "prune preview receives a concrete ISO date cutoff")
    ns.Store.PruneBefore = function(day) pruned=day; return {ok=true} end
    ui.pruneConfirm:GetScript("OnClick")(ui.pruneConfirm)
    check(pruned ~= nil, "prune confirmation calls Store.PruneBefore")
    ns.Store.PreviewPrune=function() return {ok=false,err="preview blocked"} end
    ui.settingsActions.prune:GetScript("OnClick")(ui.settingsActions.prune)
    check(not ui.pruneConfirm:IsEnabled(), "failed prune preview disables the destructive confirmation")
    check(ui.modal.edit:GetText():find("preview blocked",1,true), "failed prune preview reports its error")
    ui.settingsActions.prune:GetScript("OnClick")(ui.settingsActions.prune)
    ui.pruneCancel:GetScript("OnClick")(ui.pruneCancel)
    check(not ui.modal:IsShown(), "prune cancel closes the preview without pruning")
    ns.Store.PruneBefore, ns.Store.PreviewPrune = oldPrune, oldPreview
    local oldExport, oldCsv, oldImport = ns.Transfer.ExportBundle, ns.Store.Export, ns.Transfer.Import
    ns.Transfer.ExportBundle = function() return "MMX1:test" end
    ns.Store.Export = function() return "header\nrow" end
    ns.Transfer.Import = function(payload) return {ok=payload=="MMX1:input",imported=1,skipped=0} end
    ui.settingsActions.export:GetScript("OnClick")(ui.settingsActions.export)
    check(ui.modal.edit:GetText()=="MMX1:test", "transfer export opens a copyable bundle modal")
    ui.settingsActions.csv:GetScript("OnClick")(ui.settingsActions.csv)
    check(ui.modal.edit:GetText():find("header",1,true), "CSV action opens a copyable ledger modal")
    ui.settingsActions.import:GetScript("OnClick")(ui.settingsActions.import)
    ui.lastModalEdit:SetText("MMX1:input")
    ui.importConfirm:GetScript("OnClick")(ui.importConfirm)
    check(ui.modal.hintFs and (ui.modal.hintFs:GetText() or ""):find("Imported 1",1,true), "transfer import validates and reports imported rows in modal.hintFs")
    check(ui.lastModalEdit:GetText()=="MMX1:input", "transfer import preserves pasted payload in edit box")
    ns.Transfer.ExportBundle, ns.Store.Export, ns.Transfer.Import = oldExport, oldCsv, oldImport
    do
        local oldQuery=ns.Model.QueryLedger
        local oldZone,oldOffset=MerchantMasterDB.anZone,MerchantMasterDB.anLedgerOffset
        local queryArgs
        ns.Model.QueryLedger=function(filters,cursor,limit)
            queryArgs={zone=filters.zone,cursor=cursor,limit=limit}
            return {rows={{itemName="Zone Sale",type="AH_SELL",qty=1,total=50},
                {itemName="Aggregate Loot",type="LOOT",qty=2,total=20}},totalMatched=2}
        end
        MerchantMasterDB.anZone="Elwynn"; MerchantMasterDB.anLedgerOffset=500
        ui.views.an_ledger.csv:GetScript("OnClick")(ui.views.an_ledger.csv)
        local exported=ui.modal.edit:GetText()
        check(queryArgs and queryArgs.zone=="Elwynn" and queryArgs.cursor==0 and queryArgs.limit==math.huge,
            "ledger CSV requests the full filtered query regardless of current page")
        check(exported:find("Zone Sale",1,true) and exported:find("Aggregate Loot",1,true),
            "ledger CSV includes zone-matched transactions and synthetic aggregate loot")
        ns.Model.QueryLedger=oldQuery; MerchantMasterDB.anZone,MerchantMasterDB.anLedgerOffset=oldZone,oldOffset
    end
    local hostApp=hostNS.app; local oldSet,oldToggle=hostApp.setActiveShoppingList,hostApp.toggleShoppingWindow
    local sent,opened=nil,false
    hostApp.setActiveShoppingList=function(rows) sent=rows end; hostApp.toggleShoppingWindow=function(show) opened=show==true end
    local oldCompute,oldMode,oldSort=ns.Model.Compute,MerchantMasterDB.anItemMode,hostApp.sortState.an_items
    MerchantMasterDB.anItemMode="profit"
    ns.Model.Compute=function() return {rows={{itemID=111,name="Lower Profit",profit=10,bought=1,avgBuy=20},
        {itemID=222,name="Higher Profit",profit=90,bought=2,avgBuy=30}}} end
    hostApp.sortState.an_items={col="profit",asc=false}
    ui.Refresh("an_items",ui.content)
    check(ui.lastItemRows[1].itemID==222,"Send Top source rows follow the table's descending profit order")
    items.shop:GetScript("OnClick")(items.shop)
    check(sent and sent[1].itemID==222 and opened, "Send Top adds the displayed top item to the shopping list")
    hostApp.sortState.an_items={col="profit",asc=true}; ui.Refresh("an_items",ui.content); sent=nil
    items.shop:GetScript("OnClick")(items.shop)
    check(sent and sent[1].itemID==111,"Send Top respects ascending header sort as well")
    sent=nil; ui.selectedItem={itemID=456,name="Selected Item",bought=1,avgBuy=10}
    items.shopSelected:GetScript("OnClick")(items.shopSelected)
    check(sent and sent[1].itemID==456, "Send Selected adds the selected item to the shopping list")
    ns.Model.Compute,MerchantMasterDB.anItemMode,hostApp.sortState.an_items=oldCompute,oldMode,oldSort
    hostApp.setActiveShoppingList,hostApp.toggleShoppingWindow=oldSet,oldToggle
end

do
    local model, host = ns.Model, hostNS
    local oldGet = host.Pricing.GetAccountingPrice
    host.Pricing.GetAccountingPrice=function(key,id) return key=="AvgSell" and id==54321 and 1234 or nil end
    check(MerchantMasterAPI.GetAccountingPrice("AvgSell",54321)==1234, "host pricing bridge forwards supported accounting price keys")
    check(MerchantMasterAPI.GetAccountingPrice({},54321)==nil and MerchantMasterAPI.GetAccountingPrice("AvgSell",{})==nil,
        "host pricing bridge rejects invalid source and item arguments")
    local secretValue={}; local oldSecret=_G.issecretvalue
    _G.issecretvalue=function(value) return value==secretValue end
    check(MerchantMasterAPI.GetAccountingPrice("AvgSell",secretValue)==nil, "host pricing bridge rejects secret item IDs")
    _G.issecretvalue=oldSecret; host.Pricing.GetAccountingPrice=oldGet
    local app=host.app; local box=app and app.ui and app.ui.searchBox
    if box and app.panel and MerchantMasterAPI.AllowItemInsert then
        local oldShown, oldFocus, oldShift=app.panel:IsShown(), box.HasFocus, _G.IsShiftKeyDown
        local oldText=box:GetText()
        app.panel:Show(); box.HasFocus=function() return true end; _G.IsShiftKeyDown=function() return true end
        check(MerchantMasterAPI.AllowItemInsert("|Hitem:54321::::::::|h[Linked Item]|h"), "focused search accepts a shifted item link")
        check(box:GetText()=="Linked Item", "shifted link inserts its plain item name")
        box.HasFocus=function() return false end
        check(not MerchantMasterAPI.AllowItemInsert("|Hitem:54321::::::::|h[Linked Item]|h"), "unfocused search ignores item links")
        box.HasFocus=function() return true end; _G.IsShiftKeyDown=function() return false end
        check(not MerchantMasterAPI.AllowItemInsert("|Hitem:54321::::::::|h[Linked Item]|h"), "unshifted item link is ignored")
        _G.IsShiftKeyDown=function() return true end; app.panel:Hide()
        check(not MerchantMasterAPI.AllowItemInsert("|Hitem:54321::::::::|h[Linked Item]|h"), "hidden analytics panel ignores item links")
        if oldShown then app.panel:Show() end; box.HasFocus=oldFocus; _G.IsShiftKeyDown=oldShift; box:SetText(oldText or "")
    else check(false, "host search exposes AllowItemInsert integration") end
    local tooltip=GameTooltip
    if tooltip and tooltip.GetScript then
        local callback=tooltip:GetScript("OnTooltipSetItem")
        if callback then
            local analyticTooltips=ns.Tooltips; local received=0
            ns.Tooltips={OnTooltipItem=function() received=received+1 end}
            tooltip.GetItem=function() return "Plain Item", "|Hitem:54321::::::::|h[Plain Item]|h" end
            callback(tooltip)
            check(received==1, "host item tooltip callback reaches accounting lines without crate bundles")
            ns.Tooltips=analyticTooltips
        else check(false, "host item tooltip hook is installed") end
    end
    ns.Model=model
end

do
    local ui,hostApp=ns.UI,hostNS.app
    local oldCreate,oldRefresh,oldActive=CreateFrame,hostApp.refresh,hostApp.activeTab
    local oldChars,oldSelected,oldOffset,oldScope=MerchantMasterDB.chars,MerchantMasterDB.anChars,MerchantMasterDB.anLedgerOffset,ui._ledgerScope
    MerchantMasterDB.chars={['Regression-A']={name='Selection Regression'}}
    MerchantMasterDB.anChars={['Regression-A']=true}; hostApp.activeTab='an_ledger'; hostApp.refresh=function() end
    local made={}
    CreateFrame=function(...) local widget=oldCreate(...); made[#made+1]=widget; return widget end
    ui.ShowCharPicker(); CreateFrame=oldCreate
    local deselect
    for _,widget in ipairs(made) do if widget.GetText and widget:GetText()=='[x] Char: Selection Regression' then deselect=widget end end
    check(deselect~=nil,'selected character is available in the picker')
    deselect:GetScript('OnClick')(deselect)
    check(MerchantMasterDB.anChars==nil,'deselecting final character deletes its key and returns to All')
    local oldQuery=ns.Model.QueryLedger; local cursor
    ns.Model.QueryLedger=function(filters,page) cursor=page; return {rows={},totalMatched=2000} end
    MerchantMasterDB.anChars={['Regression-A']=true}; ui.Refresh('an_ledger',ui.content)
    MerchantMasterDB.anLedgerOffset=500; ui.Refresh('an_ledger',ui.content)
    check(cursor==500,'same character scope retains ledger page')
    MerchantMasterDB.anChars={['Regression-B']=true}; ui.Refresh('an_ledger',ui.content)
    check(cursor==0 and MerchantMasterDB.anLedgerOffset==0,'changing selected characters resets ledger page')
    MerchantMasterDB.anChars={['Regression-B']=true,['Regression-A']=true}; ui.Refresh('an_ledger',ui.content)
    MerchantMasterDB.anLedgerOffset=500
    MerchantMasterDB.anChars={['Regression-A']=true,['Regression-B']=true,ignored=false}; ui.Refresh('an_ledger',ui.content)
    check(cursor==500,'character scope is sorted and excludes deselected keys')
    ns.Model.QueryLedger=oldQuery; hostApp.refresh,hostApp.activeTab=oldRefresh,oldActive
    MerchantMasterDB.chars,MerchantMasterDB.anChars,MerchantMasterDB.anLedgerOffset,ui._ledgerScope=oldChars,oldSelected,oldOffset,oldScope
end

do
    local ui, hostApp = ns.UI, hostNS.app
    local oldTab, oldRefresh = hostApp.activeTab, hostApp.refresh
    local oldSeries = MerchantMasterDB.anWealthSeries
    hostApp.activeTab = "an_overview"
    hostApp.refresh = function() end
    MerchantMasterDB.anWealthSeries = { total = false, gold = false, items = false, listed = false }
    ui.ShowWealthSeriesMenu()
    ui.ResetFilters()
    local enabled = MerchantMasterDB.anWealthSeries
    check(ui.seriesMenu and not ui.seriesMenu:IsShown(), "overview reset dismisses the wealth series menu")
    check(enabled.total and enabled.gold and enabled.items and enabled.listed, "overview reset enables all chart series")
    hostApp.activeTab, hostApp.refresh = oldTab, oldRefresh
    MerchantMasterDB.anWealthSeries = oldSeries
end

do
    local chart = ns.Chart.CreateLineChart(UIParent, 528, 195)
    local pts = {}
    for i = 1, 15 do pts[i] = { day = string.format("2026-11-%02d", i + 5), value = i * 25000 } end
    chart:SetData({ { name = "Gold", points = pts } })
    check(#chart._yAxisLabels >= 3 and chart._yAxisLabels[1]:GetText():find("g", 1, true), "money chart renders nice-step Y ticks with compact gold units")
    check(#chart._xAxisLabels >= 3 and chart._xAxisLabels[1]:GetText() == "Nov 06", "ISO dates format as readable month-day labels on X axis")
    chart._hits[5]:GetScript("OnEnter")(chart._hits[5])
    check(chart._hoverLine:IsShown() and chart._hoverDot:IsShown() and chart._hoverText:IsShown(), "hovering a chart slice shows crosshair, dot, and floating readout")
    chart._hits[5]:GetScript("OnLeave")(chart._hits[5])
    check(not chart._hoverLine:IsShown() and not chart._hoverDot:IsShown(), "leaving a chart slice hides crosshair and dot")

    local ui = ns.UI
    local ov = ui.views.an_overview
    check(ov and ov.tsmSummary and ov.periodBtns and #ov.periodBtns == 5, "overview includes TSM summary panel and 5 quick period buttons")
    local led = ui.views.an_ledger
    check(led and led.presetBtns and #led.presetBtns == 9 and led.footerBar, "ledger includes 9 quick preset pills and centered footer bar")
    local oldPreset = MerchantMasterDB.anLedgerPreset
    MerchantMasterDB.anLedgerPreset = "sales"
    local f = ui.Filters()
    check(f.types and f.types.AH_SELL and not f.types.AH_BUY, "sales preset filters to sale transaction types")
    MerchantMasterDB.anLedgerPreset = "craft"
    f = ui.Filters()
    check(f.types and f.types.CRAFT and f.types.DESTROY and f.types.DISENCHANT_BROKEN and f.types.DISENCHANT_RECEIVE and not f.types.AH_SELL, "craft preset filters to craft, destroy, and disenchant types")
    MerchantMasterDB.anLedgerPreset = "trade"
    f = ui.Filters()
    check(f.types and f.types.TRADE_BUY and f.types.TRADE_SELL and not f.types.AH_SELL, "trade preset filters to trade buy and trade sell types")
    MerchantMasterDB.anLedgerPreset = "loot"
    f = ui.Filters()
    check(f.types and f.types.LOOT and f.types.GATHER and f.types.MONEY_LOOT and not f.types.AH_SELL, "loot preset filters to loot and gather types")
    MerchantMasterDB.anLedgerPreset = "expired"
    f = ui.Filters()
    check(f.types and f.types.AH_EXPIRE and not f.types.AH_CANCEL, "expired preset filters to expired auctions")

    -- Verify trade preset & craft preset query filtering (including Trade gold transfer vs Mail gold transfer)
    local oldTab = hostNS.app.activeTab
    local oldLedgerDB = _G.MerchantMasterLedgerDB
    hostNS.app.activeTab = "an_ledger"
    _G.MerchantMasterLedgerDB = {}
    ns.Store.Init()
    local char, econ = ns.Store.CurrentCharAndEcon()
    local now = ns.Store.Now()
    ns.Store.Append({ type = "CRAFT", char = char, econ = econ, itemID = 12360, qty = 1, unit = 0, total = 0, where = "Alchemy", time = now, cogs = 100000, extra = { reagentCost = 100000 } })
    ns.Store.Append({ type = "TRADE_SELL", char = char, econ = econ, itemID = 12360, qty = 1, unit = 260000, total = 260000, where = "Trade", time = now + 1, extra = { gross = 260000, fee = 0, buyer = "Buyer" } })
    ns.Store.Append({ type = "MONEY_TRANSFER", char = char, econ = econ, itemID = 0, qty = 0, unit = 0, total = 50000, where = "Trade", time = now + 2, extra = { counterparty = "Tipper" } })
    ns.Store.Append({ type = "MONEY_TRANSFER", char = char, econ = econ, itemID = 0, qty = 0, unit = 0, total = 90000, where = "Mail", time = now + 3, extra = { counterparty = "Alt" } })
    MerchantMasterDB.anLedgerPreset = "craft"
    local craftRes = ns.Model.QueryLedger(ui.Filters(), 0, 500)
    check(craftRes.totalMatched == 1 and craftRes.rows[1].type == "CRAFT" and craftRes.totals.cogs == 100000, "craft preset matches CRAFT rows and aggregates craft cost")
    MerchantMasterDB.anLedgerPreset = "trade"
    local tradeRes = ns.Model.QueryLedger(ui.Filters(), 0, 500)
    check(tradeRes.totalMatched == 2, "trade preset matches TRADE_SELL and Trade MONEY_TRANSFER while excluding Mail transfer")
    local sawMail = false
    for _, r in ipairs(tradeRes.rows) do if r.where == "Mail" then sawMail = true end end
    check(not sawMail, "trade preset excludes Mail MONEY_TRANSFER rows")
    -- Verify Transaction Type dropdown includes Trade & Crafting and clears conflicting quick preset
    local savedDrop, dropOpts, dropPick = hostNS.Theme.OpenDropDown
    hostNS.Theme.OpenDropDown = function(_, list, _, cb) dropOpts, dropPick = list, cb end
    local oldType = MerchantMasterDB.anType
    ui.typeBtn:Click()
    local hasTradeOpt, hasCraftOpt = false, false
    for _, opt in ipairs(dropOpts or {}) do
        if opt.key == "trade" then hasTradeOpt = true end
        if opt.key == "craft" then hasCraftOpt = true end
    end
    check(hasTradeOpt and hasCraftOpt, "Transaction Type dropdown exposes both trade and craft options")
    MerchantMasterDB.anLedgerPreset = "sales"
    dropPick("trade")
    check(MerchantMasterDB.anType == "trade" and MerchantMasterDB.anLedgerPreset == "all", "selecting Trade type clears active quick preset")
    MerchantMasterDB.anType = oldType
    hostNS.Theme.OpenDropDown = savedDrop
    _G.MerchantMasterLedgerDB = oldLedgerDB
    ns.Store.Init()
    hostNS.app.activeTab = oldTab
    MerchantMasterDB.anLedgerPreset = oldPreset
    local negBars = ns.Chart.CreateBarChart(UIParent, 528, 195)
    negBars:SetData({ { day = "2026-11-18", value = -150000 } })
    check(negBars._bars[1]:GetWidth() <= 36, "single bar width is capped instead of stretching across the plot")
    check(negBars._yAxisLabels[#negBars._yAxisLabels]:GetText():find("0", 1, true), "negative-only bar chart anchors 0g cleanly at top")
    negBars._hits[1]:GetScript("OnEnter")(negBars._hits[1])
    check(negBars._hoverBar:IsShown() and negBars._hoverText:IsShown() and not negBars._hoverLine:IsShown(), "bar hover shows column wash and floating readout")
    negBars._hits[1]:GetScript("OnLeave")(negBars._hits[1])
    check(not negBars._hoverBar:IsShown(), "leaving a bar hides column wash")
end

do
    local barChart = ns.Chart.CreateBarChart(UIParent, 528, 195, { title = "Daily Realized Profit" })
    check(barChart._barCaps == nil, "bar chart does not allocate a rounded top cap texture pool")
    local origCreateTex = barChart.plot.CreateTexture
    local createdArtwork, usedPillCap = {}, false
    barChart.plot.CreateTexture = function(self, name, layer, ...)
        local tex = origCreateTex(self, name, layer, ...)
        if layer == "ARTWORK" then
            createdArtwork[#createdArtwork + 1] = tex
            local origSetTex = tex.SetTexture
            tex.SetTexture = function(t, path, ...)
                if type(path) == "string" and path:find("pill_fill", 1, true) then usedPillCap = true end
                return origSetTex(t, path, ...)
            end
        end
        return tex
    end
    local function countShown(tbl)
        local n = 0
        for _, w in pairs(tbl) do if w:IsShown() then n = n + 1 end end
        return n
    end
    local function makeBars(days)
        local out = {}
        for i = 1, days do
            local v = (i <= 2 and days > 1) and 0 or ((i % 3 == 0) and -45000 or (i * 25000))
            out[i] = { day = string.format("2026-11-%02d", i), value = v }
        end
        return out
    end
    -- Switch 1D -> 1W -> 1M -> 1W -> 1D -> empty, including leading zero-profit days
    local seq = { 1, 7, 30, 7, 1, 0 }
    for _, count in ipairs(seq) do
        barChart:SetData(makeBars(count))
        check(barChart._barCount == count, "bar count matches timeframe slice (" .. count .. ")")
        check(countShown(barChart._bars) == count, "visible bar textures match active count (" .. count .. ")")
        check(countShown(barChart._hits) == count, "visible bar hit strips match active count (" .. count .. ")")
        check(countShown(createdArtwork) == count, "no orphaned bar cap or extra artwork textures remain visible (" .. count .. ")")
        check(barChart.baseline:IsShown() == (count > 0), "baseline visibility matches non-empty bar state (" .. count .. ")")
    end
    check(not usedPillCap, "bar chart never assigns pill_fill rounded cap textures")
    check(barChart.empty:IsShown(), "empty timeframe shows empty state with zero lingering bar textures")

    -- Exercise the Overview Daily Realized Profit chart across 1D -> 1W -> 1M -> 1D switches
    local ui = ns.UI
    local oldCompute, oldPeriod = ns.Model.Compute, MerchantMasterDB.anPeriod
    local byPeriod = { today = makeBars(1), ["7d"] = makeBars(7), ["30d"] = makeBars(30) }
    ns.Model.Compute = function(_, filters)
        return {
            kpis = { profit = 0, sales = 0, purchases = 0, depLost = 0, lootValue = 0, wealthChange = 0, unexplained = 0 },
            top = {}, wealth = {}, activityFeed = {},
            profitByDay = byPeriod[filters.period] or {},
        }
    end
    for _, step in ipairs({ { "today", 1 }, { "7d", 7 }, { "30d", 30 }, { "7d", 7 }, { "today", 1 } }) do
        MerchantMasterDB.anPeriod = step[1]
        ui.Refresh("an_overview", ui.content)
        local profitChart = ui.views.an_overview.profit
        check(profitChart._barCaps == nil, "overview Daily Realized Profit chart has no rounded cap pool")
        check(countShown(profitChart._bars) == step[2], "overview profit bars cleanly resize on period " .. step[1])
    end
    ns.Model.Compute, MerchantMasterDB.anPeriod = oldCompute, oldPeriod
end

-- Portfolio Audit & Sync button visibility, modal rendering, /mma audit, and Sync action
do
    local ui = ns.UI
    ui.Refresh("an_overview", ui.content)
    check(ui.portfolioAuditBtn == nil or not ui.portfolioAuditBtn:IsShown(), "Audit & Sync button is hidden on Overview")
    ui.Refresh("an_portfolio", ui.content)
    if ui.portfolioAuditBtn then
        check(ui.portfolioAuditBtn:IsShown(), "Audit & Sync button is visible on Portfolio")
    end
    local box, report = ui.ShowPortfolioAudit({ bankOpen = false })
    check(box ~= nil and box:IsShown() and report ~= nil, "ShowPortfolioAudit opens modal with live analysis report")
    check(box.statusFs and box.statusFs:GetText():find("CLOSED", 1, true) ~= nil, "Audit modal shows Bank CLOSED badge")
    check(box.edit and box.edit:GetText():find("Portfolio Audit Report", 1, true) ~= nil, "Audit modal populates plain-English report text")
    box:Hide()
    ui.Slash("audit")
    check(ui.portfolioAuditModal and ui.portfolioAuditModal:IsShown(), "/mma audit opens Portfolio Audit & Sync modal")
    local syncClick = box.syncBtn and box.syncBtn:GetScript("OnClick")
    check(type(syncClick) == "function", "Audit modal exposes Sync Snapshots button")
    syncClick(box.syncBtn)
    check(box.summaryFs:GetText():find("Synced:", 1, true) ~= nil, "Sync Snapshots updates modal with before -> after summary")
    ui.ApplyTheme()
    box:Hide()
end

-- Disenchant ledger rendering, via DE origin tags, Item Detail indirect DE summary, and Items tooltip
do
    local ui = ns.UI
    local function strip(s) return tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "") end
    local ledgerCols = ui.Columns and ui.Columns.an_ledger or {}
    local totalCol, whereCol
    for _, col in ipairs(ledgerCols) do
        if col.key == "total" then totalCol = col
        elseif col.key == "where" then whereCol = col end
    end
    check(totalCol and type(totalCol.render) == "function", "an_ledger total column exposes renderer")
    check(whereCol and type(whereCol.render) == "function", "an_ledger where column exposes renderer")

    local brokenTxt = strip(totalCol.render({ type = "DISENCHANT_BROKEN", cogs = 10000, profit = 0, extra = { deSrcCost = 10000, estValue = 20000 } }))
    local recvTxt = strip(totalCol.render({ type = "DISENCHANT_RECEIVE", extra = { allocBasis = 10000, marketValue = 20000, costCarryover = true } }))
    check(brokenTxt:find("Cost", 1, true) ~= nil and brokenTxt:find("1g", 1, true) ~= nil,
        "DISENCHANT_BROKEN renders muted transferred Cost 1g (got: " .. brokenTxt .. ")")
    check(recvTxt:find("Cost", 1, true) ~= nil and recvTxt:find("1g", 1, true) ~= nil,
        "DISENCHANT_RECEIVE renders carried-over Cost 1g (got: " .. recvTxt .. ")")

    local whereTxt = strip(whereCol.render({ type = "AH_SELL", where = "Auction House", extra = { deOrigin = { srcItemID = 10504, srcName = "Green Lens", qty = 1, srcCost = 10000, share = 1 } } }))
    check(whereTxt:find("via DE: Green Lens", 1, true) ~= nil,
        "AH_SELL carrying extra.deOrigin renders 'via DE: Green Lens' in Where column (got: " .. whereTxt .. ")")

    -- ShowItemDetail renders Indirect via DE + top sold outputs without double-counting
    local oldGetDetail = ns.Model.GetItemDetail
    ns.Model.GetItemDetail = function()
        return {
            itemID = 10504, name = "Green Lens", curBasis = 10000, smartAvgBuy = 10000,
            minBuy = 10000, maxBuy = 10000, minSell = 0, maxSell = 0, saleRate = 0,
            expSinceSale = 0, canSinceSale = 0,
            deBrokenQty = 12, deBrokenCost = 120000, deSoldMatsQty = 11, deIndirectProfit = 99000,
            deSoldOutputs = { { itemID = 11178, name = "Large Radiant Shard", qty = 11, profit = 99000 } },
            windows = { d7 = { profit = 0 }, d30 = { profit = 0 }, all = { bought = 12, sold = 0, profit = 0 } },
            inventory = { bags = 0, bank = 0, mail = 0, inTransit = 0, ah = 0, total = 0, byChar = {} },
            transactions = {},
        }
    end
    ui.ShowItemDetail(10504)
    local detailBody = strip(ui.views.an_items.detail.body:GetText())
    check(detailBody:find("Indirect via DE:", 1, true) ~= nil and detailBody:find("not double-counted", 1, true) ~= nil,
        "Item Detail body shows Indirect via DE summary with non-double-counting note")
    check(detailBody:find("Large Radiant Shard x11", 1, true) ~= nil,
        "Item Detail body lists top sold DE output Large Radiant Shard x11")
    ui.views.an_items.detail:Hide()
    ns.Model.GetItemDetail = oldGetDetail

    -- Items row hover tooltip displays Indirect via DE + top sold output
    local oldCompute = ns.Model.Compute
    ns.Model.Compute = function(view)
        if view == "items" then
            return {
                rows = { {
                    itemID = 10504, name = "Green Lens", profit = 0, bought = 12, sold = 0,
                    deBrokenQty = 12, deSoldMatsQty = 11, deIndirectProfit = 99000,
                    deSoldOutputs = { { itemID = 11178, name = "Large Radiant Shard", qty = 11, profit = 99000 } },
                } },
                totals = { qtySold = 0, qtyBought = 12, gross = 0, spent = 120000, fee = 0, cogs = 0, depLost = 0, profit = 0 },
            }
        end
        return oldCompute(view)
    end
    ui.Refresh("an_items", ui.content)
    local itemRow = ui.views.an_items.table and ui.views.an_items.table.rows and ui.views.an_items.table.rows[1]
    local nameCell = itemRow and itemRow.cells and itemRow.cells[1]
    local onEnter = nameCell and nameCell.GetScript and nameCell:GetScript("OnEnter")
    if onEnter and GameTooltip then
        GameTooltip:ClearLines()
        onEnter(nameCell)
        local tipText = strip(table.concat(GameTooltip._lines or {}, "\n"))
        check(tipText:find("Indirect via DE", 1, true) ~= nil and tipText:find("Large Radiant Shard x11", 1, true) ~= nil,
            "Items row tooltip shows Indirect via DE and top sold output")
    end
    ns.Model.Compute = oldCompute
end

-- Set Item correction UI button + /mma fixitem slash command
do
    local ui = ns.UI
    local oldCorrect, calls = ns.Store.Correct, {}
    ns.Store.Correct = function(eid, request)
        calls[#calls + 1] = { eid = eid, request = request }
        return { ok = true }
    end
    ui.ShowCorrection({ eid = "e-unk", itemID = 0, extra = { unknownItem = true } })
    check(ui.modal:IsShown() and ui.correctionSetItem ~= nil and ui.correctionSetItem:IsEnabled(),
        "ShowCorrection exposes enabled Set Item button for non-grouped rows")
    check(ui.correctionConfirm and ui.correctionConfirm:GetText() == "Delete"
        and (ui.modal.edit:GetText() or "") == ""
        and ui.modal.hintFs and (ui.modal.hintFs:GetText() or "") ~= "",
        "ShowCorrection labels danger button Delete, keeps unknownItem input empty, and puts guidance in hintFs")
    local san = ui._sanitizeWowText("Bad |cffff0000|Hitem:1|h[Sword]|h|r | pipe")
    check(san == "Bad [Sword] || pipe",
        "UI._sanitizeWowText strips color/link formatting and escapes stray pipes (got: " .. tostring(san) .. ")")
    local badId = ui._parseItemSpec("|cffff0000not_an_item")
    check(badId == nil, "UI._parseItemSpec rejects non-matching spec cleanly")
    ui.modal.edit:SetText("11178 Large Radiant Shard")
    ui.correctionSetItem:GetScript("OnClick")(ui.correctionSetItem)
    check(#calls == 1 and calls[1].eid == "e-unk" and calls[1].request.action == "edit"
        and calls[1].request.itemID == 11178 and calls[1].request.extra and calls[1].request.extra.name == "Large Radiant Shard",
        "Clicking Set Item edits transaction itemID and item name via Store.Correct")
    ui.Slash("fixitem e-unk2 11178 Large Radiant Shard")
    check(#calls == 2 and calls[2].eid == "e-unk2" and calls[2].request.action == "edit"
        and calls[2].request.itemID == 11178 and calls[2].request.extra and calls[2].request.extra.name == "Large Radiant Shard",
        "/mma fixitem dispatches Store.Correct edit with itemID and name")
    if ui.modal then ui.modal:Hide() end
    ns.Store.Correct = oldCorrect
end

-- Wave 1 regressions: TooltipPalette gold, Tooltips -0c sign check, an_items in-place width resize
do
    local tpal = ns.Chart.TooltipPalette()
    check(type(tpal) == "table" and type(tpal.gold) == "table" and #tpal.gold >= 3, "Chart.TooltipPalette includes gold color")
    local negZero = tostring(ns.TooltipPrefs.FormatMoney(-0.1, false, true)):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    check(negZero:sub(1, 1) ~= "-", "TooltipPrefs.FormatMoney suppresses -0c after rounding (got: " .. tostring(negZero) .. ")")
    local ui = ns.UI
    MerchantMasterAPI.SetTab("an_items")
    if ui.views.an_items and ui.views.an_items.Show then ui.views.an_items:Show() end
    local view = ui.views.an_items
    local origTbl = view and view.table
    check(origTbl ~= nil, "an_items table exists before width resize")
    if origTbl then
        ui.Layout(860, 560)
        check(view.table == origTbl, "an_items width-only resize updates table columns in place without leaking new ScrollBox frames")
        ui.Layout(1040, 560)
        check(view.table == origTbl, "an_items second width-only resize reuses same table instance")
    end

    -- R2 regressions: 1136px minWidth budgets, an_items optional-column ScrollBox reuse, Chart:Clear & hover clamp
    local function minBudget(cols)
        local b = 4
        for _, col in ipairs(cols or {}) do b = b + (col.minWidth or col.width or 0) + 5 end
        return b
    end
    check(minBudget(ui.Columns.an_wealth) <= 890, "WEALTH_COLS minWidth budget fits 1136px viewport (" .. tostring(minBudget(ui.Columns.an_wealth)) .. ")")
    check(minBudget(ui.Columns.an_recipes) <= 890, "RECIPE_COLS minWidth budget fits 1136px viewport (" .. tostring(minBudget(ui.Columns.an_recipes)) .. ")")
    if ui.views.an_portfolio and ui.views.an_portfolio.inventoryTable then
        local invCols = ui.views.an_portfolio.inventoryTable.columns
        check(minBudget(invCols) <= 890, "INVENTORY_COLS minWidth budget fits 1136px viewport (" .. tostring(minBudget(invCols)) .. ")")
        for _, col in ipairs(invCols) do
            if col.key == "bags" or col.key == "bank" or col.key == "mail" or col.key == "gear" then
                check(col.money == nil and (col.minWidth or 999) <= 62, "INVENTORY_COLS " .. col.key .. " opts out of coin 90px minWidth")
            end
        end
    end
    local savedOpt = MerchantMasterDB.anItemOptional
    MerchantMasterDB.anItemOptional = { avgProfit = true }
    ui.Layout(1200, 560)
    local wideTbl = view.table
    local wideCols = #(wideTbl.columns or {})
    check(wideCols > #ui.Columns.an_items, "an_items wide layout includes optional avgProfit column")
    ui.Layout(890, 560)
    local narrowTbl = view.table
    check(minBudget(narrowTbl.columns) <= 868, "an_items narrow layout syncs col.minWidth <= tblW (" .. tostring(minBudget(narrowTbl.columns)) .. ")")
    ui.Layout(1200, 560)
    check(view.table == wideTbl, "an_items resizing back across optional-column threshold reuses cached ScrollBox table")
    MerchantMasterDB.anItemOptional = savedOpt
    ui.RebuildItemColumns(true)

    local chart = ns.Chart.CreateLineChart(ui.content, 360, 180, { title = "Clamp Test" })
    chart:SetData({
        { name = "Series A", colorKey = "blue", points = { { label = "D1", value = 100 }, { label = "D2", value = 200 } } },
        { name = "Series B", colorKey = "green", points = { { label = "D1", value = 120 }, { label = "D2", value = 180 } } },
    })
    chart:Clear()
    check(chart._laidOutLegendH == 0, "Chart:Clear resets _laidOutLegendH to 0")
    chart.resetZoom:Show()
    chart:_showHover(chart.plotWidth - 5, 40, "Very Long Hover Label 9999g 99s 99c", nil, true)
    local rzW = (chart.resetZoom.GetWidth and chart.resetZoom:GetWidth()) or 78
    local pillW = (chart._hoverBg and chart._hoverBg.GetWidth and chart._hoverBg:GetWidth()) or 0
    check(pillW <= chart.plotWidth - rzW - 10, "Chart _hoverText pill stays clear of Reset Zoom button")

    -- Cycle 3 #7: attachModalEscape does NOT reset SetPropagateKeyboardInput(true) inside OnHide when closed via ESCAPE
    do
        local detailBox = ui.views and ui.views.an_items and ui.views.an_items.detail
        check(detailBox ~= nil, "Cycle 3 #7: an_items.detail modal exists for Esc propagation check")
        if detailBox then
            local origSP, origEK, origCombat = detailBox.SetPropagateKeyboardInput, detailBox.EnableKeyboard, _G.InCombatLockdown
            _G.InCombatLockdown = function() return false end
            local propCalls, propState, keyState = {}, nil, false
            detailBox.SetPropagateKeyboardInput = function(self, v)
                propState = v
                propCalls[#propCalls + 1] = v
                if origSP then return origSP(self, v) end
            end
            detailBox.EnableKeyboard = function(self, v)
                keyState = v
                if origEK then return origEK(self, v) end
            end
            detailBox:Hide()
            detailBox:Show()
            propCalls = {}
            detailBox:GetScript("OnKeyDown")(detailBox, "ESCAPE")
            check(not detailBox:IsShown() and keyState == false and propState == false,
                "Cycle 3 #7: ESCAPE hides modal, disables keyboard, and keeps propagate=false so parent panel stays open")
            check(#propCalls == 1 and propCalls[1] == false,
                "Cycle 3 #7: OnHide does not reset SetPropagateKeyboardInput(true) after ESCAPE (calls=" .. tostring(#propCalls) .. ")")

            -- Normal Hide() (non-ESCAPE) still restores SetPropagateKeyboardInput(true)
            detailBox:Show()
            propCalls = {}
            detailBox:Hide()
            check(propState == true and keyState == false,
                "Cycle 3 #7: non-ESCAPE Hide() restores SetPropagateKeyboardInput(true)")
            detailBox.SetPropagateKeyboardInput = origSP
            detailBox.EnableKeyboard = origEK
            _G.InCombatLockdown = origCombat
        end
    end

    -- Cycle 3 #15: UI.ScheduleRefresh gates hidden event churn on IsVisible()
    do
        local hostApp = hostNS.app
        local savedTimer = _G.C_Timer
        local scheduled = 0
        _G.C_Timer = { After = function(_, fn) scheduled = scheduled + 1 end }
        local origShown = hostApp.panel:IsShown()
        local origTab = hostApp.activeTab
        hostApp.activeTab = "an_overview"
        hostApp.panel:Hide()
        scheduled = 0
        ui.ScheduleRefresh()
        check(scheduled == 0, "Cycle 3 #15: UI.ScheduleRefresh schedules 0 timers when panel is hidden")
        hostApp.panel:Show()
        hostApp.activeTab = "calc_rep"
        scheduled = 0
        ui.ScheduleRefresh()
        check(scheduled == 0, "Cycle 3 #15: UI.ScheduleRefresh schedules 0 timers on non-analytics tab")
        hostApp.activeTab = "an_overview"
        scheduled = 0
        ui.ScheduleRefresh()
        check(scheduled == 1, "Cycle 3 #15: UI.ScheduleRefresh schedules timer when analytics panel is visible")
        if not origShown then hostApp.panel:Hide() end
        hostApp.activeTab = origTab
        _G.C_Timer = savedTimer
    end

    -- Cycle 3 #18: Chart transitions respect Theme.AnimationsDisabled() and Tooltips cancel tweens on OnHide/OnTooltipCleared
    do
        local savedDisabled = hostNS.Theme and hostNS.Theme.AnimationsDisabled
        local savedAnim = hostNS.Theme and hostNS.Theme.Animate
        local savedStop = hostNS.Theme and hostNS.Theme.StopAnimation
        local playCount = 0
        local easeChart = ns.Chart.CreateLineChart(ui.content, 320, 160, { title = "Anim Disabled Test" })
        if easeChart._hoverLineEase and easeChart._hoverLineEase.ag then
            local origPlay = easeChart._hoverLineEase.ag.Play
            easeChart._hoverLineEase.ag.Play = function(...) playCount = playCount + 1; if origPlay then return origPlay(...) end end
            hostNS.Theme.AnimationsDisabled = function() return true end
            easeChart._hoverLineEase:Play(false)
            check(playCount == 0, "Cycle 3 #18: Chart alpha ease skips AnimationGroup:Play when Theme.AnimationsDisabled() is true")
            hostNS.Theme.AnimationsDisabled = function() return false end
            easeChart._hoverLineEase:Play(false)
            check(playCount == 1, "Cycle 3 #18: Chart alpha ease plays normally when Theme.AnimationsDisabled() is false")
            easeChart._hoverLineEase.ag.Play = origPlay
        end

        -- Tooltips cancel active tween on OnTooltipCleared and OnHide and restore alpha=1
        local activeTipTweens, stopCalls = {}, 0
        hostNS.Theme.AnimationsDisabled = function() return false end
        hostNS.Theme.Animate = function(obj, _, _, setter)
            activeTipTweens[obj] = true
            if setter then setter(0.88) end
            return true
        end
        hostNS.Theme.StopAnimation = function(obj)
            stopCalls = stopCalls + 1
            local had = activeTipTweens[obj] == true
            activeTipTweens[obj] = nil
            return had
        end
        local hooks = {}
        local tipAlpha = 1
        local mockTip = {
            _lines = {},
            AddLine = function(self, txt) self._lines[#self._lines + 1] = txt end,
            AddDoubleLine = function(self, l, r) self._lines[#self._lines + 1] = tostring(l) .. " " .. tostring(r) end,
            SetAlpha = function(_, a) tipAlpha = a end,
            Show = function() end,
            GetOwner = function() return ui.content end,
            HookScript = function(_, ev, fn) hooks[ev] = fn end,
        }
        ns.Tooltips.Invalidate()
        local savedPrepare = ns.Model.PrepareTooltipIndexes
        local pendingCb
        ns.Model.PrepareTooltipIndexes = function(cb) pendingCb = cb end
        local savedTimer = _G.C_Timer
        _G.C_Timer = { After = function(_, fn) fn() end }
        ns.Tooltips.OnTooltipItem(mockTip, 2447, 1)
        if pendingCb then pendingCb(true) end
        check(hooks.OnTooltipCleared ~= nil and hooks.OnHide ~= nil, "Cycle 3 #18: Tooltips hooks both OnTooltipCleared and OnHide")
        check(activeTipTweens[mockTip] == true and tipAlpha == 0.88, "Cycle 3 #18: async tooltip reveal starts alpha tween")
        hooks.OnHide(mockTip)
        check(activeTipTweens[mockTip] == nil and stopCalls >= 1 and tipAlpha == 1,
            "Cycle 3 #18: OnHide cancels active tooltip tween and restores alpha=1")
        activeTipTweens[mockTip] = true
        tipAlpha = 0.88
        hooks.OnTooltipCleared(mockTip)
        check(activeTipTweens[mockTip] == nil and tipAlpha == 1,
            "Cycle 3 #18: OnTooltipCleared cancels active tooltip tween and restores alpha=1")
        _G.C_Timer = savedTimer
        ns.Model.PrepareTooltipIndexes = savedPrepare
        hostNS.Theme.AnimationsDisabled = savedDisabled
        hostNS.Theme.Animate = savedAnim
        hostNS.Theme.StopAnimation = savedStop
    end

    -- Cycle 3 #20: Chart vertical gradient delegates to Theme.SetGradientFill when present and falls back safely when nil
    do
        local savedGrad = hostNS.Theme and hostNS.Theme.SetGradientFill
        local savedCreateColor = _G.CreateColor
        _G.CreateColor = function(r, g, b, a) return { r = r, g = g, b = b, a = a } end
        local gradCalls = 0
        hostNS.Theme.SetGradientFill = function(tex, orient, topC, botC)
            gradCalls = gradCalls + 1
            if savedGrad then return savedGrad(tex, orient, topC, botC) end
        end
        local gChart = ns.Chart.CreateBarChart(ui.content, 300, 140, { title = "Grad Delegate Test" })
        local origCreateTex = gChart.plot.CreateTexture
        gChart.plot.CreateTexture = function(self, ...)
            local t = origCreateTex(self, ...)
            if t and not t.SetGradient then t.SetGradient = function() end end
            return t
        end
        gChart:SetData({ { label = "D1", value = 500 }, { label = "D2", value = -200 } })
        check(gradCalls >= 2, "Cycle 3 #20: Chart bar chart delegates vertical gradients to Theme.SetGradientFill (calls=" .. tostring(gradCalls) .. ")")
        hostNS.Theme.SetGradientFill = nil
        local okNil = pcall(function()
            gChart:SetData({ { label = "D1", value = 300 }, { label = "D2", value = -100 } })
        end)
        check(okNil, "Cycle 3 #20: Chart vertical gradient falls back cleanly when Theme.SetGradientFill is nil")
        gChart.plot.CreateTexture = origCreateTex
        _G.CreateColor = savedCreateColor
        hostNS.Theme.SetGradientFill = savedGrad
    end

    -- Sell Cost & Break-Even tooltip lines (Your Craft Cost / Buy Cost (Manual) / Est. Craft Cost + Shift scaling + cache invalidation)
    do
        local tt = CreateFrame("GameTooltip", nil, UIParent)
        local capturedCost = {}
        tt.AddDoubleLine = function(_, left, right, rL, gL, bL, rR, gR, bR)
            capturedCost[#capturedCost + 1] = { left, right, rL, gL, bL, rR, gR, bR }
            tt._lines[#tt._lines + 1] = tostring(left) .. " | " .. tostring(right)
        end
        tt.AddLine = function(_, left, rL, gL, bL)
            capturedCost[#capturedCost + 1] = { left, nil, rL, gL, bL }
            tt._lines[#tt._lines + 1] = tostring(left)
        end
        local function resetCostTip()
            tt:ClearLines()
            capturedCost = {}
            local onClr = tt:GetScript("OnTooltipCleared")
            if onClr then onClr(tt) end
        end
        local function findCostRow(sub)
            for _, row in ipairs(capturedCost) do
                if type(row[1]) == "string" and row[1]:find(sub, 1, true) then return row end
            end
        end

        local savedTimer = _G.C_Timer
        local savedShift = _G.IsShiftKeyDown
        local savedFormat = hostNS.FormatMoneyCompact
        local savedDB = _G.MerchantMasterDB
        local savedModel = ns.Model
        local savedInv = ns.Inventory
        local savedGetCost = hostNS.GetItemCostBasis
        local savedSPM = hostNS.StockPortfolioModel
        local savedCutFn = hostNS.GetDynamicAHCut

        _G.C_Timer = { After = function(_, fn) fn() end }
        _G.IsShiftKeyDown = function() return false end
        hostNS.FormatMoneyCompact = function(v) return tostring(v) end
        ns.Model = {
            GetPriceSource = function() return nil end,
            GetItemStats = function() return nil end,
            GetSaleHint = function() return nil end,
        }
        ns.Inventory = { GetItemBreakdown = function() return { total = 0, byChar = {} } end }
        tt.GetItem = function() return "Crafted Boots", "|Hitem:98765::::::::|h[Crafted Boots]|h" end
        tt.GetTooltipData = function() return { stackCount = 3 } end

        local costCfg = { unit = 10000, kind = "craft_basis", be = 10527, label = "Your Craft Cost", short = "Craft" }
        hostNS.GetItemCostBasis = function(id, _, opts)
            if id == 98765 then
                if costCfg.isLoot then return 0, "loot", 0, { label = "Looted (0 cost)", shortLabel = "Looted", isLoot = true } end
                if costCfg.skipCheck and opts and opts.skipCraftEstimate then return nil, nil, nil, nil end
                return costCfg.unit, costCfg.kind, costCfg.be, { label = costCfg.label, shortLabel = costCfg.short }
            end
        end
        hostNS.StockPortfolioModel = { _mutationRev = 1 }
        hostNS.GetDynamicAHCut = function() return 0.05 end

        -- 1. Compact mode (ttAccBasis=false, ttAccBreakEven=true) shows '  Your Craft Cost' + (BE 10527)
        _G.MerchantMasterDB = { anTooltips = true, anTooltipInventory = false, ttAccBasis = false, ttAccBreakEven = true, ttHideEmpty = true }
        ns.Tooltips.Invalidate()
        resetCostTip()
        check(ns.Tooltips.OnTooltipItem(tt, 98765, 3) == true, "Sell Cost & BE renders in Compact preset even with ttAccBasis=false")
        local craftLine = findCostRow("  Your Craft Cost")
        check(craftLine ~= nil and craftLine[2]:find("10000", 1, true) and craftLine[2]:find("BE 10527", 1, true),
            "Shows '  Your Craft Cost' with unit cost and break-even")

        -- 2. Shift stack scaling (x3) scales both cost and break-even
        _G.IsShiftKeyDown = function() return true end
        resetCostTip()
        ns.Tooltips.OnTooltipItem(tt, 98765, 3)
        local shiftCraftLine = findCostRow("  Your Craft Cost")
        check(shiftCraftLine ~= nil and shiftCraftLine[2]:find("30000", 1, true) and shiftCraftLine[2]:find("BE 31579", 1, true),
            "Shift scales both Your Craft Cost and BE by stack count (x3)")
        _G.IsShiftKeyDown = function() return false end

        -- 3. StockPortfolioModel._mutationRev invalidates prepared tooltip cache for Buy Cost (Manual)
        costCfg = { unit = 20000, kind = "manual", be = 21053, label = "Buy Cost (Manual)", short = "Manual" }
        hostNS.StockPortfolioModel._mutationRev = 2
        resetCostTip()
        ns.Tooltips.OnTooltipItem(tt, 98765, 1)
        local manLine = findCostRow("  Buy Cost (Manual)")
        check(manLine ~= nil and manLine[2]:find("20000", 1, true) and manLine[2]:find("BE 21053", 1, true),
            "Bumping StockPortfolioModel._mutationRev invalidates tooltip cache to show Buy Cost (Manual)")

        -- 3b. Changing GetDynamicAHCut (5% -> 15% Neutral AH) invalidates tooltip cache via sigParts[34]
        hostNS.GetDynamicAHCut = function() return 0.15 end
        costCfg = { unit = 20000, kind = "manual", be = 23530, label = "Buy Cost (Manual)", short = "Manual" }
        resetCostTip()
        ns.Tooltips.OnTooltipItem(tt, 98765, 1)
        local neutLine = findCostRow("  Buy Cost (Manual)")
        check(neutLine ~= nil and neutLine[2]:find("BE 23530", 1, true),
            "Switching GetDynamicAHCut to 15% invalidates tooltip cache without bumping _mutationRev")
        hostNS.GetDynamicAHCut = function() return 0.05 end

        -- 4. 0-cost loot suppresses fake Est. Craft Cost warning; tooltipCraftCost=true suppresses duplicate Craft fallback
        costCfg = { isLoot = true }
        hostNS.StockPortfolioModel._mutationRev = 3
        resetCostTip()
        ns.Tooltips.OnTooltipItem(tt, 98765, 1)
        check(#capturedCost == 0, "0-cost loot adds no false craft/cost loss lines")

        costCfg = { skipCheck = true }
        _G.MerchantMasterDB.tooltipCraftCost = true
        hostNS.StockPortfolioModel._mutationRev = 4
        resetCostTip()
        ns.Tooltips.OnTooltipItem(tt, 98765, 1)
        check(#capturedCost == 0, "tooltipCraftCost=true skips Est. Craft Cost duplicate in Accounting tooltips")

        _G.C_Timer = savedTimer
        _G.IsShiftKeyDown = savedShift
        hostNS.FormatMoneyCompact = savedFormat
        _G.MerchantMasterDB = savedDB
        ns.Model = savedModel
        ns.Inventory = savedInv
        hostNS.GetItemCostBasis = savedGetCost
        hostNS.StockPortfolioModel = savedSPM
        hostNS.GetDynamicAHCut = savedCutFn
        ns.Tooltips.Invalidate()
    end

    -- P0 Regressions: AN-005, AN-006, AN-012, AN-013, AN-014, AN-018, AN-020, AN-021
    do
        -- AN-005: Non-container list button with GetID()==1 and default parent GetID()==0 must NOT steal Backpack stackCount or itemID
        local savedContainer, savedEquip, savedShift, savedTimer, savedDB = _G.C_Container, _G.GetInventoryItemID, _G.IsShiftKeyDown, _G.C_Timer, _G.MerchantMasterDB
        local savedModel, savedInv = ns.Model, ns.Inventory
        _G.C_Timer = nil
        _G.IsShiftKeyDown = function() return true end
        _G.MerchantMasterDB = { anTooltips = true, ttEnabled = true, ttAccSell = true, ttAccBasis = true, ttAccProfit = true }
        ns.Model = {
            generation = 901,
            GetPreparedTooltipStats = function(id)
                return { itemID = id, sold = 2, avgSell = 500, profit = 200, avgProfit = 100, curBasis = 300, curBasisQty = 5 }, nil, true
            end,
            PrepareTooltipIndexes = function(done) done(true) end,
        }
        ns.Inventory = { version = 1, GetItemBreakdown = function() return { total = 5, byChar = {} } end }
        _G.C_Container = {
            GetContainerItemInfo = function(bag, slot)
                if bag == 0 and slot == 1 then return { itemID = 99999, stackCount = 20 } end
            end,
        }
        _G.GetInventoryItemID = function(unit, slot)
            if unit == "player" and slot == 1 then return 88888 end
        end
        local tipLines = {}
        local tt5 = {
            GetItem = function() return "Test", "|Hitem:12345|h[Test]|h" end,
            GetOwner = function()
                return {
                    GetID = function() return 1 end,
                    GetName = function() return "MMListRowButton1" end,
                    GetParent = function() return { GetID = function() return 0 end, GetName = function() return "MMListScrollFrame" end } end,
                }
            end,
            AddLine = function(_, l) tipLines[#tipLines + 1] = tostring(l) end,
            AddDoubleLine = function(_, l, r) tipLines[#tipLines + 1] = tostring(l) .. " " .. tostring(r) end,
            Show = function() end,
        }
        ns.Tooltips.Invalidate()
        ns.Tooltips.OnTooltipItem(tt5)
        local joined5 = table.concat(tipLines, "\n")
        check(not joined5:find("x20", 1, true), "AN-005: non-container list button does NOT steal Backpack(0,1) stackCount x20")

        -- AN-005: Even verified container slot ignores stackCount if info.itemID ~= itemID
        tipLines = {}
        tt5.GetOwner = function() return { GetBagID = function() return 0 end, GetID = function() return 1 end } end
        ns.Tooltips.Invalidate()
        ns.Tooltips.OnTooltipItem(tt5)
        joined5 = table.concat(tipLines, "\n")
        check(not joined5:find("x20", 1, true), "AN-005: container slot with mismatched itemID (99999 ~= 12345) does NOT steal stackCount x20")

        -- AN-005: Unverified owner without itemID does NOT hijack equipped gear via GetInventoryItemID
        tipLines = {}
        tt5.GetItem = function() return nil, nil end
        tt5.GetOwner = function() return { GetID = function() return 1 end, GetName = function() return "GenericButton1" end } end
        ns.Tooltips.Invalidate()
        check(not ns.Tooltips.OnTooltipItem(tt5) and #tipLines == 0,
            "AN-005: generic frame with GetID()==1 does NOT hijack equipped slot 1 itemID")

        -- AN-005: Verified CharacterHeadSlot resolves equipped itemID
        tipLines = {}
        tt5.GetOwner = function() return { GetID = function() return 1 end, GetName = function() return "CharacterHeadSlot" end } end
        ns.Tooltips.Invalidate()
        check(ns.Tooltips.OnTooltipItem(tt5) == true and #tipLines > 0,
            "AN-005: verified CharacterHeadSlot resolves equipped itemID safely")

        -- AN-006: Async enqueueFormatting recovers from error inside tooltip:Show() without wedging formatQueued
        local fmtTimers = {}
        _G.C_Timer = { After = function(_, fn) fmtTimers[#fmtTimers + 1] = fn end }
        local preparedReady = false
        ns.Model = {
            generation = 902,
            GetPreparedTooltipStats = function(id)
                if not preparedReady then return nil, nil, false end
                return { itemID = id, sold = 2, avgSell = 500, profit = 200, avgProfit = 100, curBasis = 300, curBasisQty = 5 }, nil, true
            end,
            PrepareTooltipIndexes = function(done)
                preparedReady = true
                done(true)
            end,
        }
        local crashTip = {
            GetOwner = function() return nil end,
            AddLine = function() end,
            AddDoubleLine = function() end,
            Show = function() error("synthetic tooltip Show failure") end,
        }
        local goodAdded = 0
        local goodTip = {
            GetOwner = function() return nil end,
            AddLine = function() goodAdded = goodAdded + 1 end,
            AddDoubleLine = function() goodAdded = goodAdded + 1 end,
            Show = function() end,
        }
        ns.Tooltips.Invalidate()
        ns.Tooltips.OnTooltipItem(crashTip, 12345, 1)
        ns.Tooltips.OnTooltipItem(goodTip, 12346, 1)
        while #fmtTimers > 0 do
            local fn = table.remove(fmtTimers, 1)
            fn()
        end
        check(goodAdded > 0, "AN-006: enqueueFormatting recovers from tooltip:Show() error and formats subsequent tooltips")

        -- AN-014: Tooltips.InvalidateAll calls BOTH InvalidateEconTooltipCache AND InvalidateWritTooltipCache
        local econInv, writInv = 0, 0
        local savedEconInv, savedWritInv = hostNS.InvalidateEconTooltipCache, hostNS.InvalidateWritTooltipCache
        hostNS.InvalidateEconTooltipCache = function() econInv = econInv + 1 end
        hostNS.InvalidateWritTooltipCache = function() writInv = writInv + 1 end
        ns.Tooltips.InvalidateAll()
        check(econInv == 1 and writInv == 1, "AN-014: Tooltips.InvalidateAll calls both InvalidateEconTooltipCache and InvalidateWritTooltipCache")
        hostNS.InvalidateEconTooltipCache = savedEconInv
        hostNS.InvalidateWritTooltipCache = savedWritInv

        _G.C_Container, _G.GetInventoryItemID, _G.IsShiftKeyDown, _G.C_Timer, _G.MerchantMasterDB = savedContainer, savedEquip, savedShift, savedTimer, savedDB
        ns.Model, ns.Inventory = savedModel, savedInv
        ns.Tooltips.Invalidate()

        -- AN-014: UI.provider exposes Invalidate and Layout
        check(ns.UI.provider and type(ns.UI.provider.Invalidate) == "function" and type(ns.UI.provider.Layout) == "function",
            "AN-014: UI.provider exposes Invalidate and Layout hooks")

        -- AN-013: Store.onChange marks MinimizedBar dirty even on snapshot kind when minimized
        local minMarks = 0
        local savedMB, savedMinFlag = hostNS.MinimizedBar, hostNS.app._minimized
        hostNS.MinimizedBar = { MarkDirty = function() minMarks = minMarks + 1 end }
        hostNS.app._minimized = true
        if type(ns.Store.onChange) == "function" then
            ns.Store.onChange(nil, "snapshot")
        end
        check(minMarks >= 1, "AN-013: Store.onChange calls MinimizedBar.MarkDirty on snapshot when minimized")
        hostNS.MinimizedBar = savedMB
        hostNS.app._minimized = savedMinFlag

        -- AN-012: Right-clicking an_wealth / an_inventory_matrix / an_recipes maps sub-tab back to an_portfolio / an_invest
        local openedTabs = {}
        local savedOpenDA, savedActiveTab = hostNS.app.openDeepAnalysis, hostNS.app.activeTab
        hostNS.app.openDeepAnalysis = function(_, back) openedTabs[#openedTabs + 1] = back and back.tab end
        hostNS.app.activeTab = nil
        ns.UI.Refresh("an_portfolio", ns.UI.content)
        ns.UI.Refresh("an_invest", ns.UI.content)
        local subChecks = {
            { tbl = ns.UI.views.an_portfolio and ns.UI.views.an_portfolio.breakdownTable, expect = "an_portfolio" },
            { tbl = ns.UI.views.an_portfolio and ns.UI.views.an_portfolio.inventoryTable, expect = "an_portfolio" },
            { tbl = ns.UI.views.an_invest and ns.UI.views.an_invest.recipes, expect = "an_invest" },
        }
        for _, sc in ipairs(subChecks) do
            if sc.tbl and sc.tbl.rows and sc.tbl.rows[1] then
                local rBtn = sc.tbl.rows[1]
                local prevData = rBtn.data
                rBtn.data = { itemID = 2447, name = "Peacebloom" }
                openedTabs = {}
                local onClick = rBtn.GetScript and rBtn:GetScript("OnClick")
                if onClick then onClick(rBtn, "RightButton") end
                rBtn.data = prevData
                check(openedTabs[1] == sc.expect, "AN-012: right-click on " .. tostring(sc.tbl.tabKey) .. " opens Deep Analysis with return tab=" .. sc.expect .. " (got " .. tostring(openedTabs[1]) .. ")")
            end
        end
        hostNS.app.openDeepAnalysis = savedOpenDA
        hostNS.app.activeTab = savedActiveTab

        -- AN-020: Chart.lua light-mode gold fallback uses light fb.gold & UI.lua FALLBACK_PALETTES exposes gold/textBlue in both modes
        local savedTheme = hostNS.Theme
        local partialLightTheme = {
            GetMode = function() return "light" end,
            GetActivePalette = function() return { mode = "light" } end,
            GetSkin = savedTheme and savedTheme.GetSkin,
            GetTableStyle = savedTheme and savedTheme.GetTableStyle,
            ApplyFont = savedTheme and savedTheme.ApplyFont,
            FormatMoney = savedTheme and savedTheme.FormatMoney,
            RegisterWidget = savedTheme and savedTheme.RegisterWidget,
            PALETTES = nil,
            ASSETS = savedTheme and savedTheme.ASSETS,
            FONTS = savedTheme and savedTheme.FONTS,
        }
        hostNS.Theme = partialLightTheme
        ns.UI._palCacheSrc = nil
        local lightChart = ns.Chart.CreateLineChart(UIParent, 400, 160, { formatY = tostring })
        check(lightChart ~= nil, "AN-020: Chart creates cleanly in light mode with partial palette")
        ns.UI.Refresh("an_overview", ns.UI.content)
        check(type(ns.UI._palCacheOut) == "table" and type(ns.UI._palCacheOut.gold) == "table" and type(ns.UI._palCacheOut.textBlue) == "table" and ns.UI._palCacheOut.gold[1] < 0.8,
            "AN-020: UI.lua light FALLBACK_PALETTES supplies light gold and textBlue")
        partialLightTheme.GetMode = function() return "dark" end
        partialLightTheme.GetActivePalette = function() return { mode = "dark" } end
        ns.UI._palCacheSrc = nil
        ns.UI.Refresh("an_overview", ns.UI.content)
        check(type(ns.UI._palCacheOut) == "table" and type(ns.UI._palCacheOut.gold) == "table" and type(ns.UI._palCacheOut.textBlue) == "table" and ns.UI._palCacheOut.gold[1] == 1.0,
            "AN-020: UI.lua dark FALLBACK_PALETTES supplies dark gold and textBlue")
        hostNS.Theme = savedTheme
        ns.UI._palCacheSrc = nil

        -- AN-021: UI.Refresh on same tab does NOT close open UI.modal, while tab switch DOES close it, and UI.modal has Escape handler
        ns.UI.Refresh("an_items", ns.UI.content)
        if ns.UI.views.an_items and ns.UI.views.an_items.csv then
            local csvClick = ns.UI.views.an_items.csv:GetScript("OnClick")
            if csvClick then csvClick(ns.UI.views.an_items.csv) end
        end
        check(ns.UI.modal ~= nil and ns.UI.modal:IsShown(), "AN-021: Copy CSV opens UI.modal on an_items")
        check(ns.UI.modal:GetScript("OnKeyDown") ~= nil, "AN-021: UI.modal has Escape key handler attached via attachModalEscape")
        ns.UI.Refresh("an_items", ns.UI.content)
        check(ns.UI.modal:IsShown(), "AN-021: background UI.Refresh on same tab (an_items) keeps UI.modal open")
        ns.UI.Refresh("an_ledger", ns.UI.content)
        check(not ns.UI.modal:IsShown(), "AN-021: switching from an_items to an_ledger closes stale UI.modal cleanly")
        -- Also verify an_items -> an_overview closes UI.modal cleanly
        ns.UI.Refresh("an_items", ns.UI.content)
        if ns.UI.views.an_items and ns.UI.views.an_items.csv then
            local csvClick = ns.UI.views.an_items.csv:GetScript("OnClick")
            if csvClick then csvClick(ns.UI.views.an_items.csv) end
        end
        check(ns.UI.modal:IsShown(), "AN-021: reopened UI.modal on an_items")
        ns.UI.Refresh("an_overview", ns.UI.content)
        check(not ns.UI.modal:IsShown(), "AN-021: switching from an_items to an_overview closes UI.modal cleanly")

        -- AN-020 & AN-018: copyCsv('items') exports hydrated avgCost/market/craftCost and neutralizes leading-whitespace formula strings
        local savedDB2 = _G.MerchantMasterDB
        local savedMarketFn = hostNS.GetItemMarketPrice
        local savedRecipesOut = hostNS.RECIPES_BY_OUTPUT
        local savedCraftFn = hostNS.ComputeCraftCost
        local savedModel2 = ns.Model
        _G.MerchantMasterDB = _G.MerchantMasterDB or {}
        _G.MerchantMasterDB.anItemOptional = { market = true, craftCost = true }
        hostNS.GetItemMarketPrice = function(id) return id == 77777 and 9999 or nil end
        hostNS.RECIPES_BY_OUTPUT = { [77777] = { reagents = { { 1, 1 } }, numMade = 1 } }
        hostNS.ComputeCraftCost = function() return 4444 end
        ns.Model = {
            Compute = function()
                return {
                    rows = {
                        { itemID = 77777, name = " =EVIL()", sold = 2, bought = 0, cogs = 6000, gross = 12000, profit = 6000 },
                    },
                }
            end,
            QueryLedger = savedModel2.QueryLedger,
            GetItemDetail = savedModel2.GetItemDetail,
            Invalidate = savedModel2.Invalidate,
        }
        ns.UI.Refresh("an_items", ns.UI.content)
        if ns.UI.views.an_items and ns.UI.views.an_items.table then
            ns.UI.views.an_items.table.columns = {
                { key = "name", label = "Item" },
                { key = "avgCost", label = "Avg Cost" },
                { key = "market", label = "Market" },
                { key = "craftCost", label = "Craft Cost" },
            }
        end
        if ns.UI.views.an_items and ns.UI.views.an_items.csv then
            local csvClick = ns.UI.views.an_items.csv:GetScript("OnClick")
            if csvClick then csvClick(ns.UI.views.an_items.csv) end
        end
        local csvText = ns.UI.lastModalEdit and ns.UI.lastModalEdit:GetText() or ""
        check(csvText:find("3000", 1, true) ~= nil and csvText:find("9999", 1, true) ~= nil and csvText:find("4444", 1, true) ~= nil,
            "AN-020: copyCsv('items') exports hydrated avgCost (3000), market (9999), and craftCost (4444)")
        check(csvText:find("' =EVIL()", 1, true) ~= nil,
            "AN-018: copyCsv neutralizes leading-whitespace formula string")
        if ns.UI.modal and ns.UI.modal.Hide then ns.UI.modal:Hide() end
        _G.MerchantMasterDB = savedDB2
        hostNS.GetItemMarketPrice = savedMarketFn
        hostNS.RECIPES_BY_OUTPUT = savedRecipesOut
        hostNS.ComputeCraftCost = savedCraftFn
        ns.Model = savedModel2

        -- AN-035 & AN-036: an_items optional pricing wraps BeginEval/EndEval + GetCanonicalItemPrice,
        -- an_portfolio inventory skips Model.Compute('portfolio'), inventorySearch debounces & suppresses during ResetFilters
        do
            local savedBegin, savedEnd, savedCan = hostNS.BeginEval, hostNS.EndEval, hostNS.GetCanonicalItemPrice
            local savedMdl35 = ns.Model
            local savedOpt35 = _G.MerchantMasterDB.anItemOptional
            local beginCalls, endCalls, canCalls = 0, 0, 0
            hostNS.BeginEval = function() beginCalls = beginCalls + 1 end
            hostNS.EndEval = function() endCalls = endCalls + 1 end
            hostNS.GetCanonicalItemPrice = function(id)
                canCalls = canCalls + 1
                return { price = id == 88001 and 12345 or 23456 }
            end
            _G.MerchantMasterDB.anItemOptional = { market = true }
            ns.Model = {
                Compute = function()
                    return {
                        rows = {
                            { itemID = 88001, name = "A", sold = 1, bought = 0, cogs = 1000, gross = 2000, profit = 1000 },
                            { itemID = 88002, name = "B", sold = 1, bought = 0, cogs = 1000, gross = 2000, profit = 1000 },
                        },
                    }
                end,
                QueryLedger = savedMdl35.QueryLedger,
                GetItemDetail = savedMdl35.GetItemDetail,
                GetInventoryMatrix = savedMdl35.GetInventoryMatrix,
                Invalidate = savedMdl35.Invalidate,
            }
            ns.UI.Refresh("an_items", ns.UI.content)
            check(beginCalls == 1 and endCalls == 1 and canCalls == 2,
                string.format("AN-035: an_items optional market pricing uses 1 BeginEval/EndEval + GetCanonicalItemPrice (b=%d e=%d c=%d)", beginCalls, endCalls, canCalls))
            check(ns.UI.lastItemRows and #ns.UI.lastItemRows == 2 and (ns.UI.lastItemRows[1].market == 12345 or ns.UI.lastItemRows[2].market == 12345),
                "AN-035: an_items populates market price from GetCanonicalItemPrice")
            hostNS.BeginEval, hostNS.EndEval, hostNS.GetCanonicalItemPrice = savedBegin, savedEnd, savedCan
            _G.MerchantMasterDB.anItemOptional = savedOpt35
            ns.Model = savedMdl35

            -- AN-036: an_portfolio inventory skips Model.Compute('portfolio')
            local savedView36 = _G.MerchantMasterDB.anPortfolioView
            local savedComp36 = ns.Model.Compute
            local savedMat36 = ns.Model.GetInventoryMatrix
            local portCompCalls, matCalls = 0, 0
            ns.Model.Compute = function(view, ...)
                if view == "portfolio" then portCompCalls = portCompCalls + 1 end
                return savedComp36(view, ...)
            end
            ns.Model.GetInventoryMatrix = function(...)
                matCalls = matCalls + 1
                return { rows = {}, totals = { items = 0, units = 0, value = 0 } }
            end
            _G.MerchantMasterDB.anPortfolioView = "inventory"
            ns.UI.Refresh("an_portfolio", ns.UI.content)
            check(portCompCalls == 0 and matCalls == 1,
                string.format("AN-036: an_portfolio inventory skips Model.Compute('portfolio') (port=%d mat=%d)", portCompCalls, matCalls))

            -- AN-036: inventorySearch debounces rapid keystrokes (~150ms) and suppresses during ResetFilters
            local pView = ns.UI.views.an_portfolio
            local savedTimer36 = _G.C_Timer
            local savedActive36 = hostNS.app.activeTab
            local savedRefresh36 = hostNS.app.refresh
            local timers36 = {}
            local refreshCalls36 = 0
            _G.C_Timer = { After = function(delay, fn) timers36[#timers36 + 1] = { delay = delay, fn = fn } end }
            hostNS.app.activeTab = "an_portfolio"
            hostNS.app.refresh = function() refreshCalls36 = refreshCalls36 + 1 end
            local onChange = pView and pView.inventorySearch and pView.inventorySearch:GetScript("OnTextChanged")
            check(type(onChange) == "function", "AN-036: inventorySearch has OnTextChanged handler")
            if onChange then
                onChange(pView.inventorySearch)
                onChange(pView.inventorySearch)
                onChange(pView.inventorySearch)
                check(refreshCalls36 == 0 and #timers36 == 3 and math.abs((timers36[1].delay or 0) - 0.15) < 1e-6,
                    "AN-036: rapid inventorySearch edits coalesce behind 0.15s debounce timer")
                for _, t in ipairs(timers36) do t.fn() end
                check(refreshCalls36 == 1,
                    "AN-036: coalesced inventorySearch debounce fires refresh exactly once (got " .. tostring(refreshCalls36) .. ")")
                -- ResetFilters suppresses OnTextChanged and cancels pending search timer
                timers36 = {}
                refreshCalls36 = 0
                onChange(pView.inventorySearch)
                ns.UI.ResetFilters()
                for _, t in ipairs(timers36) do t.fn() end
                check(refreshCalls36 == 1,
                    "AN-036: UI.ResetFilters suppresses inventorySearch OnTextChanged and cancels stale timer (got " .. tostring(refreshCalls36) .. ")")
            end
            _G.C_Timer = savedTimer36
            hostNS.app.activeTab = savedActive36
            hostNS.app.refresh = savedRefresh36
            ns.Model.Compute = savedComp36
            ns.Model.GetInventoryMatrix = savedMat36
            _G.MerchantMasterDB.anPortfolioView = savedView36
        end

        -- Phase 3 UI regressions: AN-039, AN-048, AN-049, AN-050, AN-056-UI, AN-058-UI, AN-062-UI
        do
            local function testPhase3UI()
                local ui = ns.UI
                local hostApp = hostNS.app
                local savedQuery, savedCompute, savedMatrix = ns.Model.QueryLedger, ns.Model.Compute, ns.Model.GetInventoryMatrix
                local savedPreset, savedKnown, savedChar, savedChars, savedInvSrc, savedPView =
                    MerchantMasterDB.anLedgerPreset, MerchantMasterDB.anKnownCostOnly, MerchantMasterDB.anChar,
                    MerchantMasterDB.anChars, MerchantMasterDB.anInvPriceSource, MerchantMasterDB.anPortfolioView
                local savedActive, savedRefresh = hostApp.activeTab, hostApp.refresh
                hostApp.refresh = function() end

                -- AN-039: Ledger KPI #4 ROI vs MARGIN vs '-' + purchases bidWonSpend + split craft footer
                local function stripUI(s) return tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "") end
                local ledView = ui.views.an_ledger
                ns.Model.QueryLedger = function()
                    return {
                        rows = {}, totalMatched = 3, cursor = 0, limit = 500, hasMore = false,
                        totals = {
                            qty = 7, inflow = 2000, outflow = 1000, net = 1000, fee = 100, cogs = 500, profit = 500,
                            salesGross = 2000, salesNet = 1900, salesCogs = 500, bidWonSpend = 400,
                            craftQty = 3, craftCogs = 300, deBrokenQty = 2, deReceiveQty = 4, destroyQty = 1,
                        },
                    }
                end
                MerchantMasterDB.anLedgerPreset = "sales"
                hostApp.activeTab = "an_ledger"
                ui.Refresh("an_ledger", ui.content)
                check(stripUI(ledView.kpis[4].value:GetText()) == "+100.0%" and ledView.kpis[4]._badgeText == "+ROI",
                    "AN-039: Ledger KPI #4 shows +100.0% +ROI using realized/salesCogs (got " .. stripUI(ledView.kpis[4].value:GetText()) .. " / " .. tostring(ledView.kpis[4]._badgeText) .. ")")

                ns.Model.QueryLedger = function()
                    return {
                        rows = {}, totalMatched = 1, cursor = 0, limit = 500, hasMore = false,
                        totals = {
                            qty = 1, inflow = 2000, outflow = 0, net = 2000, fee = 100, cogs = 0, profit = 1900,
                            salesGross = 2000, salesNet = 1900, salesCogs = 0, bidWonSpend = 0,
                        },
                    }
                end
                ui.Refresh("an_ledger", ui.content)
                check(stripUI(ledView.kpis[4].value:GetText()) == "+95.0%" and ledView.kpis[4]._badgeText == "+MARGIN",
                    "AN-039: Ledger KPI #4 falls back to +MARGIN on salesGross when salesCogs==0 (got " .. stripUI(ledView.kpis[4].value:GetText()) .. " / " .. tostring(ledView.kpis[4]._badgeText) .. ")")

                ns.Model.QueryLedger = function()
                    return {
                        rows = {}, totalMatched = 2, cursor = 0, limit = 500, hasMore = false,
                        totals = {
                            qty = 2, inflow = 0, outflow = 1000, net = -1000, fee = 0, cogs = 0, profit = 0,
                            salesGross = 0, salesNet = 0, salesCogs = 0, bidWonSpend = 400,
                            craftQty = 3, craftCogs = 300, deBrokenQty = 2, deReceiveQty = 4, destroyQty = 1,
                        },
                    }
                end
                MerchantMasterDB.anLedgerPreset = "purchases"
                ui.Refresh("an_ledger", ui.content)
                check(stripUI(ledView.kpis[4].value:GetText()) == "-" and (not ledView.kpis[4].badge or not ledView.kpis[4].badge.frame:IsShown()),
                    "AN-039: Ledger KPI #4 renders '-' with hidden badge on non-sale preset")
                check(stripUI(ledView.footer:GetText()):find("14s", 1, true) ~= nil,
                    "AN-039: purchases footer includes bidWonSpend (1000+400=14s, got: " .. stripUI(ledView.footer:GetText()) .. ")")

                MerchantMasterDB.anLedgerPreset = "craft"
                ui.Refresh("an_ledger", ui.content)
                local craftFoot = stripUI(ledView.footer:GetText())
                check(craftFoot:find("3 Crafted", 1, true) ~= nil and craftFoot:find("DE: 2 broken -> 4 mats", 1, true) ~= nil and craftFoot:find("Destroyed: 1", 1, true) ~= nil,
                    "AN-039: craft footer splits Crafted vs DE vs Destroyed (got: " .. craftFoot .. ")")

                -- AN-048: Known Cost Only badge scoped on Overview vs Items
                MerchantMasterDB.anKnownCostOnly = true
                ns.Model.Compute = function() return { kpis = {}, rows = {}, top = {}, wealth = {}, profitByDay = {}, activityFeed = {} } end
                hostApp.activeTab = "an_overview"
                ui.Refresh("an_overview", ui.content)
                check((ui.filterSummaryFs:GetText() or ""):find("Top Items: Known Cost Only", 1, true) ~= nil,
                    "AN-048: Overview scopes Known Cost Only filter summary badge to Top Items")
                hostApp.activeTab = "an_items"
                ui.Refresh("an_items", ui.content)
                check((ui.filterSummaryFs:GetText() or ""):find("Known Cost Only", 1, true) ~= nil and (ui.filterSummaryFs:GetText() or ""):find("Top Items:", 1, true) == nil,
                    "AN-048: Items keeps full Known Cost Only filter summary badge")

                -- AN-049: ShowCharPicker mutually resets anChar, stays open on toggle, uses ScrollFrame capped at 360px
                local savedCharsMap = MerchantMasterDB.chars
                MerchantMasterDB.chars = {}
                for i = 1, 15 do MerchantMasterDB.chars["Normal-Horde-Forever-Alt" .. string.format("%02d", i)] = { name = "Alt" .. string.format("%02d", i) } end
                MerchantMasterDB.anChar = "Normal-Horde-Forever-Alt01"
                MerchantMasterDB.anChars = nil
                if ui._charPickerMenu then ui._charPickerMenu:Hide() end
                ui.ShowCharPicker()
                local cpBox = ui._charPickerMenu
                check(cpBox ~= nil and cpBox:IsShown() and cpBox._scrollFrame ~= nil and cpBox:GetHeight() <= 360,
                    "AN-049: ShowCharPicker hosts rows in ScrollFrame capped at 360px (h=" .. tostring(cpBox and cpBox:GetHeight()) .. ")")
                local alt2Btn
                for _, b in ipairs((cpBox._scrollChild and cpBox._scrollChild._actionPool) or {}) do
                    if b:IsShown() and (b:GetText() or ""):find("Alt02", 1, true) then alt2Btn = b; break end
                end
                check(alt2Btn ~= nil, "AN-049: ShowCharPicker renders Alt02 toggle button inside scrollChild")
                if alt2Btn then
                    alt2Btn:GetScript("OnClick")(alt2Btn)
                    check(MerchantMasterDB.anChar == "all" and MerchantMasterDB.anChars and MerchantMasterDB.anChars["Normal-Horde-Forever-Alt02"] == true,
                        "AN-049: toggling character in ShowCharPicker resets anChar='all' and sets anChars")
                    check(cpBox:IsShown() and (alt2Btn:GetText() or ""):sub(1, 4) == "[x] ",
                        "AN-049: ShowCharPicker stays open on toggle and updates [x] label in-place")
                end
                if cpBox then cpBox:Hide() end
                MerchantMasterDB.chars = savedCharsMap

                -- AN-050: an_portfolio inventory passes wealthMode=(valSource=='market')
                local seenWealthModes = {}
                ns.Model.GetInventoryMatrix = function(f)
                    seenWealthModes[#seenWealthModes + 1] = f and f.wealthMode
                    return { rows = {}, totals = { items = 0, units = 0, value = 0 } }
                end
                MerchantMasterDB.anPortfolioView = "inventory"
                MerchantMasterDB.anInvPriceSource = "market"
                hostApp.activeTab = "an_portfolio"
                ui.Refresh("an_portfolio", ui.content)
                MerchantMasterDB.anInvPriceSource = "vendor"
                ui.Refresh("an_portfolio", ui.content)
                check(seenWealthModes[1] == true and seenWealthModes[2] == false,
                    "AN-050: an_portfolio inventory passes wealthMode=true for market and false for vendor")

                -- AN-056-UI & AN-062-UI: intradayRows preserves sortKey across midnight & wealthData sets preserveColor=true
                local oldPer = MerchantMasterDB.anPeriod
                MerchantMasterDB.anPeriod = "today"
                hostApp.activeTab = "an_overview"
                local tLate = 1794438000 -- 23:00
                local tEarly = tLate + 5400 -- 00:30 next day
                ns.Model.Compute = function()
                    return {
                        kpis = {}, top = {}, wealth = {}, profitByDay = {}, activityFeed = {},
                        intradayWealth = {
                            { label = "23:00", time = tLate, gold = 100, items = 0, listed = 0, total = 100 },
                            { label = "00:30", time = tEarly, gold = 200, items = 0, listed = 0, total = 200 },
                        },
                    }
                end
                local wChart = ui.views.an_overview.wealth
                local origSetData = wChart.SetData
                local capSeries, capOpts
                wChart.SetData = function(self, s, o)
                    capSeries, capOpts = s, o
                    return origSetData(self, s, o)
                end
                ui.Refresh("an_overview", ui.content)
                wChart.SetData = origSetData
                check(capOpts and capOpts.preserveColor == true, "AN-062: wealthData passes preserveColor=true")
                check(capSeries and capSeries[1] and capSeries[1].points and #capSeries[1].points == 2
                    and capSeries[1].points[1].label == "23:00" and capSeries[1].points[1].sortKey == tLate
                    and capSeries[1].points[2].label == "00:30" and capSeries[1].points[2].sortKey == tEarly,
                    "AN-056: intradayRows carries sortKey=stamp through series() so 23:00 precedes 00:30")
                MerchantMasterDB.anPeriod = oldPer

                -- AN-058-UI & AN-062-UI: an_writs calls Compute('writs') once (no redundant 2nd call) and passes preserveColor+dualAxis
                local writCompCalls = 0
                ns.Model.Compute = function(view)
                    if view == "writs" then
                        writCompCalls = writCompCalls + 1
                        return {
                            perRep = 20, favorPrice = 20000, totalWrits = 1, pendingPouches = 0, pendingRefundEst = 0,
                            perRepByTier = {}, totalCrates = 1, totalFavor = 1, totalFavorNetCost = 20000,
                            trend = {
                                { day = "2026-11-01", label = "2026-11-01", perRep = 20, favorPrice = nil },
                                { day = "2026-11-02", label = "2026-11-02", perRep = nil, favorPrice = 20000 },
                            },
                        }
                    end
                    return { kpis = {}, rows = {}, top = {}, wealth = {}, profitByDay = {}, activityFeed = {} }
                end
                hostApp.activeTab = "an_writs"
                ui.Refresh("an_writs", ui.content)
                local wView = ui.views.an_writs
                local origTrendSet = wView.trend.SetData
                local trendOpts
                wView.trend.SetData = function(self, s, o)
                    trendOpts = o
                    return origTrendSet(self, s, o)
                end
                writCompCalls = 0
                ui.Refresh("an_writs", ui.content)
                wView.trend.SetData = origTrendSet
                check(writCompCalls == 1, "AN-058: an_writs reuses data.trend without redundant 2nd Compute('writs') call (got " .. tostring(writCompCalls) .. ")")
                check(trendOpts and trendOpts.preserveColor == true and trendOpts.dualAxis == true,
                    "AN-058/AN-062: an_writs view.trend:SetData passes preserveColor=true and dualAxis=true")

                -- AN-055: DeepAnalysis item helpers (24h deposit durationIdx=3, dense hm.hourly + seriesPct, TZ-aware rotated 24h chart)
                local DAObj = ns.DeepAnalysis or (hostNS and hostNS.DeepAnalysis)
                if DAObj and type(DAObj.Render) == "function" then
                    local savedDepFn = hostNS.GetAHListingDeposit
                    local savedPricing = hostNS.Pricing
                    local savedMS = hostNS.MarketScan
                    local savedWin = MerchantMasterDB.quickLookWindow
                    local depArgs = nil
                    hostNS.GetAHListingDeposit = function(itemID, durIdx, qty, loc, ek)
                        depArgs = { itemID = itemID, durIdx = durIdx, qty = qty, ek = ek }
                        return 600
                    end
                    local sparseHourly = {
                        [2] = { avgPrice = 1000, samples = 3 },
                        [14] = { avgPrice = 1500, samples = 3 },
                        [20] = { avgPrice = 1200, samples = 3 },
                    }
                    local tzResolved = 0
                    hostNS.Pricing = setmetatable({
                        GetItemHeatmap = function() return { hourly = sparseHourly, overall = { avgPrice = 1200 }, tzOffsetMin = -300 } end,
                        GetItemHeatStrip24h = function() return { hourly = sparseHourly, tzOffsetMin = -300 } end,
                        ResolveDowHour = function(ts, spec)
                            tzResolved = tzResolved + 1
                            if ts == nil then return 1, 14 end
                            local shifted = ts + ((type(spec) == "table" and tonumber(spec.tzOffsetMin) or 0) * 60)
                            return 1, math.floor((shifted % 86400) / 3600)
                        end,
                    }, { __index = savedPricing or {} })
                    hostNS.MarketScan = setmetatable({
                        GetItemTrend24h = function() return nil end,
                        GetItemTrend7d = function() return nil end,
                        ReadHistory = function() return nil end,
                        ReadDaily = function() return nil end,
                    }, { __index = savedMS or {} })
                    MerchantMasterDB.quickLookWindow = "24h"
                    local okDA = pcall(DAObj.Render, { kind = "item", itemID = 55001, name = "Test Herb" }, false)
                    check(okDA, "AN-055: DeepAnalysis.Render succeeds on sparse hm.hourly item target")
                    check(depArgs and depArgs.itemID == 55001 and depArgs.durIdx == 3 and depArgs.qty == 1,
                        "AN-055: buildItemDeepData requests 24h deposit with durationIdx=3 (got durIdx=" .. tostring(depArgs and depArgs.durIdx) .. ")")
                    check(tzResolved >= 1, "AN-055: buildItemChartSeries resolves clock hours via Pricing.ResolveDowHour")
                    local c24 = DAObj.chart24h
                    local pts24 = c24 and c24._inputSeries and c24._inputSeries[1] and c24._inputSeries[1].points
                    if pts24 and #pts24 == 3 then
                        -- Rotated ending at nowHour=14: hour 20 comes first, then 02, then 14 last!
                        check(pts24[1].label == "20:00" and pts24[2].label == "02:00" and pts24[3].label == "14:00",
                            string.format("AN-055: hourly fallback rotates chronologically ending at nowHour=14 (got %s, %s, %s)",
                                tostring(pts24[1].label), tostring(pts24[2].label), tostring(pts24[3].label)))
                    end
                    hostNS.GetAHListingDeposit = savedDepFn
                    hostNS.Pricing = savedPricing
                    hostNS.MarketScan = savedMS
                    MerchantMasterDB.quickLookWindow = savedWin
                end

                ns.Model.QueryLedger, ns.Model.Compute, ns.Model.GetInventoryMatrix = savedQuery, savedCompute, savedMatrix
                MerchantMasterDB.anLedgerPreset, MerchantMasterDB.anKnownCostOnly = savedPreset, savedKnown
                MerchantMasterDB.anChar, MerchantMasterDB.anChars = savedChar, savedChars
                MerchantMasterDB.anInvPriceSource, MerchantMasterDB.anPortfolioView = savedInvSrc, savedPView
                hostApp.activeTab, hostApp.refresh = savedActive, savedRefresh
            end
            testPhase3UI()

            local function testPhase5UI()
                local ui = ns.UI
                local hostApp = hostNS and hostNS.app or {}
                local savedPreset = MerchantMasterDB.anLedgerPreset
                local savedGroupBy = MerchantMasterDB.anGroupBy
                local savedInvSrc = MerchantMasterDB.anInvPriceSource
                local savedPView = MerchantMasterDB.anPortfolioView
                local savedItemOpt = MerchantMasterDB.anItemOptional
                local savedItemMode = MerchantMasterDB.anItemMode
                local savedActive = hostApp.activeTab

                -- AN-071: preset == "other" includes AH_BID
                MerchantMasterDB.anLedgerPreset = "other"
                local otherF = ui.Filters()
                check(otherF and otherF.types and otherF.types.AH_BID == true,
                    "AN-071: ledger preset 'other' includes AH_BID")

                -- AN-071: expiredCancelled footer & Restore Dismissed button
                MerchantMasterDB.anLedgerPreset = "expiredCancelled"
                hostApp.activeTab = "an_ledger"
                ui.Refresh("an_ledger", ui.content)
                local ledView = ui.views.an_ledger
                local ledFooter = ledView and ledView.footer and ledView.footer:GetText() or ""
                check(ledFooter:find("Items Expired / Cancelled", 1, true) ~= nil,
                    "AN-071: expiredCancelled ledger preset formats dedicated footer (got: " .. tostring(ledFooter) .. ")")
                local clearedDismissed = 0
                local origClearDis = ns.Store.ClearDismissedServices
                ns.Store.ClearDismissedServices = function() clearedDismissed = clearedDismissed + 1; return true end
                local pBox = ui.ShowPendingServices()
                check(pBox and pBox.restoreDismissedBtn ~= nil, "AN-071: ShowPendingServices exposes Restore Dismissed button")
                if pBox and pBox.restoreDismissedBtn then pBox.restoreDismissedBtn:Click() end
                check(clearedDismissed == 1, "AN-071: Restore Dismissed in ShowPendingServices calls Store.ClearDismissedServices()")
                ui.ShowSettings()
                check(ui.settingsActions and ui.settingsActions.restoreDismissed ~= nil,
                    "AN-071: ShowSettings exposes Restore Dismissed button")
                if ui.settingsActions and ui.settingsActions.restoreDismissed then
                    ui.settingsActions.restoreDismissed:Click()
                end
                check(clearedDismissed == 2, "AN-071: Restore Dismissed in ShowSettings calls Store.ClearDismissedServices()")
                ns.Store.ClearDismissedServices = origClearDis
                if pBox and pBox.Hide then pBox:Hide() end

                -- AN-070: optional columns fit at narrow width & pricing gated on active columns
                MerchantMasterDB.anItemOptional = { market = true, craftCost = true }
                hostApp.activeTab = "an_items"
                ui.Refresh("an_items", ui.content)
                ui.Layout(920, 520)
                local itView = ui.views.an_items
                local hasMarketCol, hasCraftCol = false, false
                for _, c in ipairs(itView and itView.table and itView.table.columns or {}) do
                    if c.key == "market" then hasMarketCol = true end
                    if c.key == "craftCost" then hasCraftCol = true end
                end
                check(hasMarketCol and hasCraftCol,
                    "AN-070: selected optional columns (market, craftCost) remain active at 920px width")

                -- AN-071: narrow toolbar wrap for an_items & RebuildItemColumns layout sync (new + cached sig)
                local origCW, origCH = ui.content:GetWidth(), ui.content:GetHeight()
                local origRefreshFn = hostApp.refresh
                hostApp.refresh = function() return ui.Refresh(hostApp.activeTab, ui.content) end
                ui.content:SetSize(460, 520)
                ui.Layout(460, 520)
                local wrappedH = itView and itView.toolbar and itView.toolbar:GetHeight() or 0
                check(wrappedH > 58,
                    "AN-071: an_items toolbar wraps and grows height at narrow width (h=" .. tostring(wrappedH) .. ")")
                -- Toggle a brand-new optional column sig at narrow width without resizing
                MerchantMasterDB.anItemOptional = { market = true, craftCost = true, lastSoldTs = true }
                ui.RebuildItemColumns()
                local _, _, _, _, hdrYNew = itView.table.headerBar:GetPoint(1)
                local minY = -(8 + itView.toolbar:GetHeight())
                check((tonumber(itView.table.analyticsY) or 0) <= minY and (tonumber(hdrYNew) or 0) <= minY,
                    string.format("AN-071: RebuildItemColumns (new sig) positions analyticsY=%s headerBarY=%s <= %s",
                        tostring(itView.table.analyticsY), tostring(hdrYNew), tostring(minY)))
                -- Round-trip back to cached sig (originally created at wide width) at narrow width without resizing
                MerchantMasterDB.anItemOptional = { market = true, craftCost = true }
                ui.RebuildItemColumns()
                local _, _, _, _, hdrYCached = itView.table.headerBar:GetPoint(1)
                local minYCached = -(8 + itView.toolbar:GetHeight())
                check((tonumber(itView.table.analyticsY) or 0) <= minYCached and (tonumber(hdrYCached) or 0) <= minYCached,
                    string.format("AN-071: RebuildItemColumns (cached sig) updates analyticsY=%s headerBarY=%s <= %s",
                        tostring(itView.table.analyticsY), tostring(hdrYCached), tostring(minYCached)))
                hostApp.refresh = origRefreshFn
                if origCW and origCW > 0 and origCH and origCH > 0 then
                    ui.content:SetSize(origCW, origCH)
                    ui.Layout(origCW, origCH)
                end

                -- AN-073: display labels for anGroupBy & anInvPriceSource + sales/purchases in MODES
                MerchantMasterDB.anGroupBy = "base"
                MerchantMasterDB.anItemMode = "sales"
                ui.Refresh("an_items", ui.content)
                check(itView and itView.group and itView.group:GetText() == "Group: Base",
                    "AN-073: anGroupBy maps to display label 'Group: Base' (got: " .. tostring(itView and itView.group and itView.group:GetText()) .. ")")
                ui.GetSidebarControls("an_items")
                check(ui.itemModeBtn and ui.itemModeBtn:GetText() == "View: Sales",
                    "AN-073: MODES includes 'sales' ('View: Sales'), got: " .. tostring(ui.itemModeBtn and ui.itemModeBtn:GetText()))

                -- AN-069 + AN-073: height & sub-pane change trigger UI.Layout, inventoryPrice display label
                hostApp.activeTab = "an_portfolio"
                MerchantMasterDB.anPortfolioView = "breakdown"
                MerchantMasterDB.anInvPriceSource = "avgSell"
                ui.Refresh("an_portfolio", ui.content)
                local pView = ui.views.an_portfolio
                local oldSub = pView and pView._layoutSubMode
                MerchantMasterDB.anPortfolioView = "inventory"
                ui.Refresh("an_portfolio", ui.content)
                check(pView and pView._layoutSubMode ~= oldSub and pView._layoutHeight ~= nil,
                    "AN-069: portfolio sub-pane switch updates _layoutSubMode and tracks _layoutHeight")
                check(pView and pView.inventoryPrice and pView.inventoryPrice:GetText() == "Price: Avg Sell",
                    "AN-073: anInvPriceSource maps 'avgSell' -> 'Price: Avg Sell' (got: " .. tostring(pView and pView.inventoryPrice and pView.inventoryPrice:GetText()) .. ")")

                -- AN-072: BuildPreviewLines decoupling, waylaid_crate header, silk_cloth toggles, visible tooltip alpha skip
                local savedDB72 = _G.MerchantMasterDB
                _G.MerchantMasterDB = { ttEnabled = true, anTooltips = false, anTooltipInventory = true, ttShiftDetails = true, ttModifier = "none" }
                local wcPrev = ns.TooltipPrefs.BuildPreviewLines("waylaid_crate")
                local sawInvHdr = false
                for _, row in ipairs(wcPrev and wcPrev.rows or {}) do
                    if row.left == "MerchantMaster Inventory" and row.enabled == true then sawInvHdr = true end
                end
                check(sawInvHdr, "AN-072: waylaid_crate preview uses enabled 'MerchantMaster Inventory' header when anTooltips=false")
                _G.MerchantMasterDB = { ttEnabled = true, anTooltips = true, anTooltipInventory = true, ttAccBreakEven = true, ttAccSlowing = true, ttShiftDetails = true, ttModifier = "none" }
                local scPrev = ns.TooltipPrefs.BuildPreviewLines("silk_cloth")
                local sawBE, sawSlow, sawHoldShift = false, false, false
                for _, row in ipairs(scPrev and scPrev.rows or {}) do
                    if row.left == "  Your Buy Cost" then sawBE = true end
                    if row.left == "  Slowing" then sawSlow = true end
                    if row.left == "  Hold Shift for details" and row.right == "" then sawHoldShift = true end
                end
                check(sawBE and sawSlow and sawHoldShift,
                    "AN-072: silk_cloth preview honors ttAccBreakEven, ttAccSlowing, and single-line '  Hold Shift for details'")
                _G.MerchantMasterDB = savedDB72

                MerchantMasterDB.anLedgerPreset = savedPreset
                MerchantMasterDB.anGroupBy = savedGroupBy
                MerchantMasterDB.anInvPriceSource = savedInvSrc
                MerchantMasterDB.anPortfolioView = savedPView
                MerchantMasterDB.anItemOptional = savedItemOpt
                MerchantMasterDB.anItemMode = savedItemMode
                hostApp.activeTab = savedActive
            end
            testPhase5UI()
        end
    end
end

print("Accounting UI suite: " .. assertions .. " chart, tooltip, and UI assertions")
if priorFailures > 0 then error("Existing analytics suite failures: " .. priorFailures) end
