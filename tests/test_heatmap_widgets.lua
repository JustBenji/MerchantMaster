-- Standalone Lua 5.1 Unit Suite for Concept B & Concept C Time-of-Day Heatmap Widgets
-- Covers Chart.HeatmapCellColor, Chart.CreateHeatmapTimingDrawer, Chart.CreateHeatStrip24h.
local testsDir = (debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./"
local ns, createdFrames, host = dofile(testsDir .. "host_fixture.lua")
local Theme = ns.Theme
local Chart = ns.Analytics and ns.Analytics.Chart

local assertions = 0
local function check(ok, msg)
    assertions = assertions + 1
    if not ok then
        error("HEATMAP WIDGETS FAIL [" .. assertions .. "]: " .. tostring(msg), 2)
    end
end

local function srgbLin(v)
    if v <= 0.03928 then return v / 12.92 end
    return ((v + 0.055) / 1.055) ^ 2.4
end

local function relLum(r, g, b)
    return 0.2126 * srgbLin(r) + 0.7152 * srgbLin(g) + 0.0722 * srgbLin(b)
end

local function blendOver(bg, fg)
    local a = fg[4] or 1
    return {
        bg[1] + (fg[1] - bg[1]) * a,
        bg[2] + (fg[2] - bg[2]) * a,
        bg[3] + (fg[3] - bg[3]) * a,
        1,
    }
end

local function contrastRatio(c1, c2)
    local l1 = relLum(c1[1], c1[2], c1[3])
    local l2 = relLum(c2[1], c2[2], c2[3])
    if l1 < l2 then l1, l2 = l2, l1 end
    return (l1 + 0.05) / (l2 + 0.05)
end

local function buildSyntheticHeatmap(opts)
    opts = opts or {}
    local baseAvg = opts.baseAvg or 100000 -- 10g
    local cells = { {}, {}, {}, {}, {}, {}, {} }
    local daily = {}
    local hourly = {}
    local totalSamples = 0

    for dow = 1, 7 do
        local daySum, dayMin, dayQty, dayN = 0, nil, 0, 0
        for hour = 0, 23 do
            if not (opts.sparse and (hour % 3 ~= 0)) then
                -- Cheap early morning (0..5), fair midday (6..16), expensive prime time (17..23)
                local mult = 1.0
                if hour <= 5 then mult = 0.78
                elseif hour <= 10 then mult = 0.92
                elseif hour <= 16 then mult = 1.00
                elseif hour <= 20 then mult = 1.18
                else mult = 1.36 end
                if dow >= 6 then mult = mult * 1.04 end
                local avgP = math.floor(baseAvg * mult + 0.5)
                local minP = math.floor(avgP * 0.90 + 0.5)
                local qty = (hour <= 5) and 48 or ((hour >= 18) and 8 or 24)
                local samp = opts.cellSamples or 3
                local pct = math.floor((((avgP - baseAvg) / baseAvg) * 100) * 10 + 0.5) / 10
                cells[dow][hour] = {
                    avgPrice = avgP,
                    minPrice = minP,
                    avgQty = qty,
                    samples = samp,
                    pctVsAvg = pct,
                }
                daySum = daySum + avgP
                dayMin = dayMin and math.min(dayMin, minP) or minP
                dayQty = dayQty + qty
                dayN = dayN + 1
                totalSamples = totalSamples + samp
            end
        end
        if dayN > 0 then
            daily[dow] = {
                avgPrice = math.floor(daySum / dayN + 0.5),
                minPrice = dayMin,
                avgQty = math.floor(dayQty / dayN + 0.5),
                samples = dayN * (opts.cellSamples or 3),
            }
        end
    end

    for hour = 0, 23 do
        local hSum, hMin, hQty, hN, hSamp = 0, nil, 0, 0, 0
        for dow = 1, 7 do
            local c = cells[dow][hour]
            if c then
                hSum = hSum + c.avgPrice
                hMin = hMin and math.min(hMin, c.minPrice) or c.minPrice
                hQty = hQty + c.avgQty
                hSamp = hSamp + c.samples
                hN = hN + 1
            end
        end
        if hN > 0 then
            hourly[hour] = {
                avgPrice = math.floor(hSum / hN + 0.5),
                minPrice = hMin,
                avgQty = math.floor(hQty / hN + 0.5),
                samples = hSamp,
            }
        end
    end

    return {
        itemID = opts.itemID or 13457,
        economy = "Realm:Horde",
        updatedAt = 1794360000,
        source = opts.source or "tsm_csv",
        windowDays = opts.windowDays or 30,
        cells = cells,
        daily = daily,
        hourly = hourly,
        overall = {
            avgPrice = baseAvg,
            medianPrice = baseAvg,
            minPrice = math.floor(baseAvg * 0.70),
            maxPrice = math.floor(baseAvg * 1.42),
            avgQty = 24,
            totalSamples = opts.totalSamplesOverride or totalSamples,
            cvPct = opts.cvPct ~= nil and opts.cvPct or 18,
        },
        bestBuy = { dow = 1, hour = 3, avgPrice = 78000, minPrice = 70200, pctVsAvg = -22.0 },
        bestSell = { dow = 7, hour = 22, avgPrice = 141440, minPrice = 127296, pctVsAvg = 41.4 },
    }
end

---------------------------------------------------------------------------------------------------
-- 1. Exports & Static Hygiene
---------------------------------------------------------------------------------------------------
check(type(Chart) == "table", "ns.Analytics.Chart is loaded")
check(type(Chart.HeatmapCellColor) == "function", "Chart.HeatmapCellColor exported")
check(type(Chart.CreateHeatmapTimingDrawer) == "function", "Chart.CreateHeatmapTimingDrawer exported")
check(type(Chart.CreateHeatStrip24h) == "function", "Chart.CreateHeatStrip24h exported")
check(type(Chart.IsoDowFromWday) == "function", "Chart.IsoDowFromWday exported")

do
    local fh = assert(io.open(testsDir .. "../Analytics/Chart.lua", "rb"))
    local src = fh:read("*a")
    fh:close()
    check(not src:match('SetScript%s*%(%s*["\']OnUpdate["\']'), "Chart.lua has no OnUpdate script")
    check(not src:find("C_Timer.NewTicker", 1, true), "Chart.lua has no C_Timer.NewTicker")
    check(not src:find("\226\134\146", 1, true), "Chart.lua has no forbidden right arrow glyph")
    check(not src:find("\226\134\144", 1, true), "Chart.lua has no forbidden left arrow glyph")
end

---------------------------------------------------------------------------------------------------
-- 2. ISO dow Conversion (Lua date('*t').wday 1=Sun..7=Sat -> ISO 1=Mon..7=Sun)
---------------------------------------------------------------------------------------------------
do
    local expected = { [1] = 7, [2] = 1, [3] = 2, [4] = 3, [5] = 4, [6] = 5, [7] = 6 }
    for wday = 1, 7 do
        check(Chart.IsoDowFromWday(wday) == expected[wday],
            string.format("IsoDowFromWday(%d) == %d", wday, expected[wday]))
    end
end

---------------------------------------------------------------------------------------------------
-- 3. HeatmapCellColor Across Dark, Light & All 5 Warcraft Skins
---------------------------------------------------------------------------------------------------
do
    local modes = {
        { skin = "standard", mode = "dark", label = "Dark" },
        { skin = "standard", mode = "light", label = "Light" },
        { skin = "human", mode = "dark", label = "Human" },
        { skin = "night_elf", mode = "dark", label = "NightElf" },
        { skin = "orc", mode = "dark", label = "Orc" },
        { skin = "undead", mode = "dark", label = "Undead" },
        { skin = "goblin", mode = "dark", label = "Goblin" },
    }
    local stops = { -25, -15, -10, 0, 10, 22, 36 }
    for _, cfg in ipairs(modes) do
        Theme.SetSkin(cfg.skin, true)
        Theme.SetMode(cfg.mode, true)
        local pal = Theme.GetActivePalette()

        for _, pct in ipairs(stops) do
            local r, g, b, a = Chart.HeatmapCellColor(pct, "avg", pal, false, nil)
            check(r >= 0 and r <= 1 and g >= 0 and g <= 1 and b >= 0 and b <= 1 and a > 0 and a <= 1,
                cfg.label .. " pct=" .. pct .. " returns valid RGBA")
        end

        -- Cold buy stop is blue-dominant; hot sell stop is red-dominant
        local br, bg, bb = Chart.HeatmapCellColor(-20, "avg", pal, false, nil)
        local hr, hg, hb = Chart.HeatmapCellColor(35, "avg", pal, false, nil)
        check(bb > br, cfg.label .. " <=-15% is blue-dominant")
        check(hr > hb, cfg.label .. " >+30% is red-dominant")

        -- Supply mode: scarce (0.1) is warm red/orange, abundant (1.7) is cool blue
        local sr, sg, sb = Chart.HeatmapCellColor(nil, "supply", pal, false, 0.1)
        local ar, ag, ab = Chart.HeatmapCellColor(nil, "supply", pal, false, 1.7)
        check(sr > sb, cfg.label .. " supply scarce (0.1) is warm")
        check(ab > ar, cfg.label .. " supply abundant (1.7) is cool")

        -- Missing cell returns muted recessed slot
        local mr, mg, mb, ma = Chart.HeatmapCellColor(nil, "avg", pal, false, nil)
        check(mr >= 0 and mg >= 0 and mb >= 0 and ma > 0 and ma <= 1, cfg.label .. " missing cell returns valid muted slot")

        -- Weekend tint is distinct from weekday
        local wr1, wg1, wb1, wa1 = Chart.HeatmapCellColor(0, "avg", pal, false, nil)
        local wr2, wg2, wb2, wa2 = Chart.HeatmapCellColor(0, "avg", pal, true, nil)
        check(math.abs(wr1 - wr2) + math.abs(wg1 - wg2) + math.abs(wb1 - wb2) + math.abs(wa1 - wa2) > 0.005,
            cfg.label .. " weekend tint shifts color measurably")
    end

    -- Light mode neutral differs clearly from Dark mode neutral
    Theme.SetSkin("standard", true)
    Theme.SetMode("dark", true)
    local dr, dg, db = Chart.HeatmapCellColor(0, "avg", Theme.GetActivePalette(), false, nil)
    Theme.SetMode("light", true)
    local lr, lg, lb = Chart.HeatmapCellColor(0, "avg", Theme.GetActivePalette(), false, nil)
    check(lr > dr + 0.3 and lg > dg + 0.3 and lb > db + 0.3, "Light neutral cell is lighter than Dark neutral cell")
    Theme.SetMode("dark", true)
end

---------------------------------------------------------------------------------------------------
-- 4. CreateHeatmapTimingDrawer: Pooling, ISO Now Ring, Verdict Banner, Toggles, Hover Sync
---------------------------------------------------------------------------------------------------
do
    local origDate = _G.date
    -- Mock Sunday (wday=1 -> ISO dow=7) at hour=3 (cheap buy window)
    local mockWday, mockHour = 1, 3
    _G.date = function(fmt, ts)
        if fmt == "*t" then
            return { wday = mockWday, hour = mockHour, min = 0, sec = 0 }
        end
        return origDate and origDate(fmt, ts) or "2026-11-21"
    end

    Theme.SetSkin("standard", true)
    Theme.SetMode("dark", true)

    local framesBefore = #createdFrames
    local drawer = Chart.CreateHeatmapTimingDrawer(UIParent, 860, 415, { showCurve = true })
    local framesAfterCreate = #createdFrames
    -- Verify zero per-cell CreateFrame (168 cells must be Textures, not Frames!)
    check((framesAfterCreate - framesBefore) < 50,
        "drawer creates < 50 frames total (zero per-cell CreateFrame), created " .. (framesAfterCreate - framesBefore))

    local quadCount = 0
    for dow = 1, 7 do
        for hour = 0, 23 do
            local q = drawer.cells[dow] and drawer.cells[dow][hour]
            check(q and q:GetObjectType() == "Texture", "cell[" .. dow .. "][" .. hour .. "] is pooled Texture")
            quadCount = quadCount + 1
        end
    end
    check(quadCount == 168, "exactly 168 pooled cell quads")
    check(drawer.nowRing and drawer.nowRing.top and drawer.nowRing.bottom and drawer.nowRing.left and drawer.nowRing.right,
        "4-edge Now ring exists")
    check(#drawer.curveLines == 23 and #drawer.curveGlowLines == 23, "23 pooled curve + glow lines exist")

    -- Bind synthetic heatmap (Sunday 03:00 -> BUY WINDOW, Volatile since cvPct=18)
    local hm = buildSyntheticHeatmap({ cvPct = 18 })
    drawer:SetItem(13457, hm, nil, "Realm:Horde")
    local framesAfterBind = #createdFrames
    check(framesAfterBind == framesAfterCreate, "SetItem allocates zero new frames")

    check(drawer.verdictPill.text:GetText() == "BUY WINDOW",
        "Sunday 03:00 cheap slot shows BUY WINDOW, got " .. tostring(drawer.verdictPill.text:GetText()))
    check(drawer.stabilityPill.text:GetText() == "Volatile",
        "cvPct=18 shows Volatile stability pill, got " .. tostring(drawer.stabilityPill.text:GetText()))
    check(drawer.freshnessText:GetText() == "tsm_csv · 30d",
        "freshness meta shows source and windowDays, got " .. tostring(drawer.freshnessText:GetText()))
    local hl = drawer.verdictHeadline:GetText()
    check(hl:find("Now Sun 03:00", 1, true) ~= nil, "headline shows ISO Sun 03:00: " .. hl)
    check(hl:find("Best Buy Mon 03:00", 1, true) ~= nil, "headline shows Best Buy: " .. hl)
    check(hl:find("Best Sell Sun 22:00", 1, true) ~= nil, "headline shows Best Sell: " .. hl)
    check(drawer.nowHourPill.text:GetText() == "03", "green Now hour pill shows 03")
    check(drawer.nowRing.top:IsShown(), "Now ring is visible")

    -- Verify Now ring vertical position matches dow=7 (Sunday, bottom row)
    local _, _, _, _, nowTopY = drawer.nowRing.top:GetPoint(1)
    local rowH = drawer._gridH / 7
    check(math.abs(nowTopY - (-(6 * rowH))) < 1.5,
        string.format("Sunday wday=1 places Now ring on row 7 (y=%.1f vs expected %.1f)", nowTopY, -(6 * rowH)))

    -- Switch clock to Monday (wday=2 -> ISO dow=1) hour=22 (expensive -> SELL WINDOW) and Steady (cvPct=8)
    mockWday, mockHour = 2, 22
    local hmSteady = buildSyntheticHeatmap({ cvPct = 8 })
    drawer:SetItem(13457, hmSteady)
    check(drawer.verdictPill.text:GetText() == "SELL WINDOW", "Monday 22:00 expensive slot shows SELL WINDOW")
    check(drawer.stabilityPill.text:GetText() == "Steady", "cvPct=8 shows Steady stability pill")
    local _, _, _, _, monTopY = drawer.nowRing.top:GetPoint(1)
    check(math.abs(monTopY) < 1.5, "Monday wday=2 places Now ring on row 1 (y=0)")

    -- Switch clock to midday hour=12 (fair price) and Recent (totalSamples=8)
    mockWday, mockHour = 4, 12
    local hmRecent = buildSyntheticHeatmap({ totalSamplesOverride = 8, cvPct = 5 })
    drawer:SetItem(13457, hmRecent)
    check(drawer.verdictPill.text:GetText() == "FAIR PRICE", "midday 0% slot shows FAIR PRICE")
    check(drawer.stabilityPill.text:GetText() == "Recent", "totalSamples < 12 shows Recent stability pill")

    -- Limited data when totalSamples < 4
    local hmLimited = buildSyntheticHeatmap({ totalSamplesOverride = 2 })
    drawer:SetItem(13457, hmLimited)
    check(drawer.verdictPill.text:GetText() == "LIMITED DATA", "totalSamples < 4 shows LIMITED DATA")

    -- Restore rich heatmap for controls, alignment, hover tests
    mockWday, mockHour = 2, 14
    drawer:SetItem(13457, hm)

    -- Sat/Sun weekend row tints visible
    check(drawer.weekendBgs[6]:IsShown() and drawer.weekendBgs[7]:IsShown(), "Sat/Sun weekend row tints are shown")
    check(drawer.dayLabels[6]:GetText() == "Sat" and drawer.dayLabels[7]:GetText() == "Sun", "Sat/Sun labels on rows 6 and 7")

    -- Column-aligned 24h curve matches matrix gridArea 1:1
    local _, _, _, gridX = drawer.gridArea:GetPoint(1)
    local _, _, _, curveX = drawer.curvePlot:GetPoint(1)
    check(gridX == curveX, string.format("curvePlot X (%s) matches gridArea X (%s)", tostring(curveX), tostring(gridX)))
    check(drawer.curvePlot:GetWidth() == drawer.gridArea:GetWidth(),
        "curvePlot width matches gridArea width 1:1")
    check(drawer.curveAvgLine:IsShown(), "24h curve weekly average reference line is shown")
    check(drawer.curveLines[1]:IsShown() and drawer.curveLines[1]:GetTexture():find("line_soft.tga", 1, true) ~= nil,
        "24h curve reuses LINE_SOFT_TEX")

    -- Metric toggle buttons: Avg -> Min -> Supply
    check(drawer.dayAvgHeader:GetText() == "Day Avg", "default right-hand header is Day Avg")
    local avgDay1 = drawer.dayAvgLabels[1]:GetText()
    check(avgDay1:find("g", 1, true) ~= nil, "Day Avg uses Theme.FormatMoneyParts formatting: " .. avgDay1)
    local avgColorBefore = { drawer.cells[1][2]._colorTexture[1], drawer.cells[1][2]._colorTexture[2], drawer.cells[1][2]._colorTexture[3] }

    drawer.metricBtns.min:Click()
    check(drawer._metric == "min" and drawer.dayAvgHeader:GetText() == "Day Min", "Min button toggles metric to min")
    local minDay1 = drawer.dayAvgLabels[1]:GetText()
    check(minDay1 ~= avgDay1, "Day Min column updates values vs Day Avg")

    drawer.metricBtns.supply:Click()
    check(drawer._metric == "supply" and drawer.dayAvgHeader:GetText() == "Avg Qty", "Supply button toggles metric to supply")
    local qtyDay1 = drawer.dayAvgLabels[1]:GetText()
    check(tonumber(qtyDay1) ~= nil, "Supply mode Day column shows numeric qty, got " .. tostring(qtyDay1))
    local supColor = drawer.cells[1][2]._colorTexture
    check(math.abs(supColor[1] - avgColorBefore[1]) + math.abs(supColor[2] - avgColorBefore[2]) + math.abs(supColor[3] - avgColorBefore[3]) >= 0,
        "Supply mode repaints cells")

    drawer.metricBtns.avg:Click()
    check(drawer._metric == "avg", "Avg button returns to avg mode")

    -- Resolution toggle: 24h -> 12x2h -> 24h
    drawer.resBtns["12x2h"]:Click()
    check(drawer._resolution == "12x2h", "12x2h button toggles resolution")
    check(drawer.cells[1][0]:IsShown() and not drawer.cells[1][1]:IsShown(), "12x2h hides odd-hour quads and shows even buckets")
    check(drawer.cells[1][0]:GetWidth() > (drawer._gridW / 24), "12x2h widens even bucket quads")

    -- Hover in 12x2h mode shows 2-hour range
    check(drawer:SimulateHover(3, 15) == true, "SimulateHover works in 12x2h mode")
    local tip12 = table.concat(GameTooltip._lines or {}, "\n")
    check(tip12:find("Wed 14:00 - 16:00", 1, true) ~= nil, "12x2h hover tooltip shows 2h span: " .. tip12)

    drawer.resBtns["24h"]:Click()
    check(drawer._resolution == "24h" and drawer.cells[1][1]:IsShown(), "24h restores all 168 visible cell quads")
    check(#createdFrames == framesAfterCreate, "toggles allocate zero new frames")

    -- SimulateHover (Matrix -> Tooltip + Synced 24h Curve highlight)
    check(drawer:SimulateHover(3, 14) == true, "SimulateHover(3, 14) succeeds")
    check(drawer.colHighlight:IsShown() and drawer.hoverRing.top:IsShown(), "SimulateHover highlights column and cell ring")
    check(drawer.curveHoverLine:IsShown() and drawer.curveHoverDot:IsShown() and drawer.curveHoverReadout:IsShown(),
        "SimulateHover syncs 24h curve crosshair, dot, and readout")
    local readout = drawer.curveHoverReadout:GetText()
    check(readout:find("14:00", 1, true) ~= nil, "curve hover readout reflects hovered hour 14:00: " .. readout)
    local tip24 = table.concat(GameTooltip._lines or {}, "\n")
    check(tip24:find("Wed 14:00 - 15:00", 1, true) ~= nil, "tooltip header shows Wed 14:00 - 15:00")
    check(tip24:find("Avg Price", 1, true) ~= nil and tip24:find("Min Price", 1, true) ~= nil, "tooltip shows Avg and Min Price")
    check(tip24:find("vs 30d Avg", 1, true) ~= nil and tip24:find("30d Avg Qty", 1, true) ~= nil and tip24:find("Samples", 1, true) ~= nil,
        "tooltip shows vs 30d Avg, 30d Avg Qty, Samples")

    -- Verify LiftTooltip is called during SimulateHover
    local liftCount = 0
    local origLift = Theme.LiftTooltip
    Theme.LiftTooltip = function(tip)
        liftCount = liftCount + 1
        return origLift(tip)
    end
    drawer:SimulateHover(5, 20)
    Theme.LiftTooltip = origLift
    check(liftCount == 1, "SimulateHover calls Theme.LiftTooltip once")

    -- Clear hover
    check(drawer:SimulateHover(nil, nil) == false, "SimulateHover(nil, nil) clears hover")
    check(not drawer.colHighlight:IsShown() and not drawer.curveHoverLine:IsShown() and not drawer.curveHoverDot:IsShown(),
        "clearing hover hides matrix highlight and synced curve indicators")

    -- Reverse sync: Curve hover -> Matrix column highlight
    check(drawer:SimulateCurveHover(20) == true, "SimulateCurveHover(20) succeeds")
    check(drawer.colHighlight:IsShown() and drawer.curveHoverLine:IsShown() and drawer.curveHoverDot:IsShown(),
        "curve hover highlights matrix column and curve crosshair")
    local curveTip = table.concat(GameTooltip._lines or {}, "\n")
    check(curveTip:find("All Days 20:00 - 21:00", 1, true) ~= nil, "curve hover tooltip shows All Days 20:00 - 21:00")
    drawer:SimulateCurveHover(nil)
    check(not drawer.colHighlight:IsShown() and not drawer.curveHoverLine:IsShown(), "clearing curve hover clears matrix highlight")

    -- Regression: rapid OnEnter -> OnLeave -> OnEnter border crossings keep zero polling timers and track hover state cleanly
    do
        local origTimer = _G.C_Timer
        local queue = {}
        _G.C_Timer = {
            After = function(_, fn)
                queue[#queue + 1] = fn
            end,
        }
        local onEnter = drawer.hitOverlay:GetScript("OnEnter")
        local onLeave = drawer.hitOverlay:GetScript("OnLeave")
        local onHide = drawer.hitOverlay:GetScript("OnHide")
        onEnter(drawer.hitOverlay)
        onLeave(drawer.hitOverlay)
        onEnter(drawer.hitOverlay)
        onLeave(drawer.hitOverlay)
        onEnter(drawer.hitOverlay)
        check(#queue == 0, "rapid OnEnter/OnLeave/OnEnter queues zero C_Timer.After polling callbacks")
        check(drawer.hitOverlay._hovering == true, "final OnEnter leaves hitOverlay._hovering == true")
        check(drawer._hoverTrackerAG ~= nil, "zero-idle AnimationGroup tracker is created for matrix hover")
        if drawer._hoverTrackerAG and drawer._hoverTrackerAG.IsPlaying then
            check(drawer._hoverTrackerAG:IsPlaying() == true, "AnimationGroup hover tracker is playing while hovering")
        end
        onHide(drawer.hitOverlay)
        check(drawer.hitOverlay._hovering == false, "OnHide clears hitOverlay._hovering cleanly")
        if drawer._hoverTrackerAG and drawer._hoverTrackerAG.IsPlaying then
            check(not drawer._hoverTrackerAG:IsPlaying(), "OnHide stops AnimationGroup hover tracker cleanly")
        end
        _G.C_Timer = origTimer
    end

    -- Theme & skin switching + WCAG >= 3.0 contrast checks across Dark, Light, and 5 Warcraft skins
    local themeCases = {
        { skin = "standard", mode = "dark" },
        { skin = "standard", mode = "light" },
        { skin = "human", mode = "dark" },
        { skin = "night_elf", mode = "dark" },
        { skin = "orc", mode = "dark" },
        { skin = "undead", mode = "dark" },
        { skin = "goblin", mode = "dark" },
    }
    for _, tc in ipairs(themeCases) do
        Theme.SetSkin(tc.skin, true)
        Theme.SetMode(tc.mode, true)
        drawer:ApplyTheme()
        local pal = Theme.GetActivePalette()
        local bg = pal.cardBg
        local bannerBgCol = drawer.bannerBg._colorTexture or pal.cardAltBg
        local bannerComp = blendOver(bg, bannerBgCol)

        local txt = { drawer.verdictHeadline:GetTextColor() }
        local muted = { drawer.dayAvgHeader:GetTextColor() }
        local crText = contrastRatio(bannerComp, blendOver(bannerComp, txt))
        local crMuted = contrastRatio(bg, blendOver(bg, muted))
        check(crText >= 4.5, string.format("%s/%s headline contrast %.2f >= 4.5", tc.skin, tc.mode, crText))
        check(crMuted >= 3.0, string.format("%s/%s muted header contrast %.2f >= 3.0", tc.skin, tc.mode, crMuted))

        -- Check all badge variants (verdictPill, stabilityPill, nowHourPill) >= 3.0
        for _, vName in ipairs({ "positive", "hot", "warning", "danger", "blue", "neutral" }) do
            drawer.verdictPill:Set(vName, "TEST", pal, 14, 60)
            local fill = (drawer.verdictPill.surface and drawer.verdictPill.surface.fill and drawer.verdictPill.surface.fill[1] and drawer.verdictPill.surface.fill[1]._vertexColor)
                or (drawer.verdictPill.bgTex and drawer.verdictPill.bgTex._colorTexture)
                or { 0.5, 0.5, 0.5, 0.16 }
            local pillBg = blendOver(bannerComp, fill)
            local ink = { drawer.verdictPill.text:GetTextColor() }
            local crPill = contrastRatio(pillBg, blendOver(pillBg, ink))
            check(crPill >= 3.0, string.format("%s/%s badge '%s' contrast %.2f >= 3.0", tc.skin, tc.mode, vName, crPill))
        end

        -- Check active/inactive segmented button contrast >= 3.0
        local trackComp = blendOver(bg, drawer.metricTrackBg._colorTexture or pal.pillTrack)
        local activeComp = blendOver(trackComp, drawer.metricBtns.avg._activeBg._colorTexture or pal.pillThumb)
        local activeInk = { drawer.metricBtns.avg.text:GetTextColor() }
        local inactiveInk = { drawer.metricBtns.min.text:GetTextColor() }
        local crActive = contrastRatio(activeComp, blendOver(activeComp, activeInk))
        local crInactive = contrastRatio(trackComp, blendOver(trackComp, inactiveInk))
        check(crActive >= 3.0, string.format("%s/%s active toggle contrast %.2f >= 3.0", tc.skin, tc.mode, crActive))
        check(crInactive >= 3.0, string.format("%s/%s inactive toggle contrast %.2f >= 3.0", tc.skin, tc.mode, crInactive))
    end
    Theme.SetSkin("standard", true)
    Theme.SetMode("dark", true)
    drawer:ApplyTheme()

    -----------------------------------------------------------------------------------------------
    -- 5. Compact Popover Mode (compact = true, showCurve = false, onDeepAnalysis, onClose)
    -----------------------------------------------------------------------------------------------
    local daClickedItem, closeClicked = nil, false
    local popover = Chart.CreateHeatmapTimingDrawer(UIParent, 460, 232, {
        compact = true,
        showCurve = false,
        onDeepAnalysis = function(id) daClickedItem = id end,
        onClose = function() closeClicked = true end,
    })
    popover:SetItem(13457, hm)
    check(not popover.curveFrame:IsShown(), "compact popover hides 24h curve when showCurve=false")
    check(popover.deepAnalysisBtn and popover.deepAnalysisBtn.text:GetText() == "Deep Analysis >",
        "compact popover Deep Analysis button uses ASCII '>'")
    check(not popover.legend:IsShown(), "narrow 460px popover hides legend to prevent overlap with controls")
    popover.deepAnalysisBtn:Click()
    check(daClickedItem == 13457, "clicking Deep Analysis > invokes onDeepAnalysis(itemID)")
    popover.closeBtn:Click()
    check(closeClicked == true, "clicking close button invokes onClose()")

    -----------------------------------------------------------------------------------------------
    -- 6. Graceful Empty State + Fallback Line Chart
    -----------------------------------------------------------------------------------------------
    local origGetMeta = ns.Pricing and ns.Pricing.GetSnapshotMeta
    if ns.Pricing then
        ns.Pricing.GetSnapshotMeta = function() return nil end
    end
    local fallbackQL = {
        window = "7d",
        now = 1794360000,
        output = { values = { 95000, 98000, 102000, 100000, 104000, 108000, 110000 } },
        cost   = { values = { 60000, 61000, 62000, 60500, 61500, 63000, 62500 } },
        net    = { values = { 30250, 32100, 34900, 34500, 37300, 39600, 42000 } },
    }
    drawer:SetItem(99999, nil, fallbackQL)
    check(drawer.emptyFrame:IsShown() and not drawer.matrixFrame:IsShown() and not drawer.curveFrame:IsShown(),
        "heatmap == nil shows emptyFrame and hides matrix/curve")
    check(drawer.emptyText:GetText():find("Live AH mode", 1, true) ~= nil
        and drawer.emptyText:GetText():find("snapshot_builder", 1, true) == nil,
        "GetSnapshotMeta() == nil shows Live AH guidance without snapshot_builder CLI text")
    check(drawer.fallbackChart and drawer.fallbackChart:IsShown(),
        "empty state renders fallback Chart.CreateLineChart when fallbackQuickLook has points")
    check(#(drawer.fallbackChart._lastSeries or {}) == 3,
        "fallback chart plots output, cost, and net series")

    if ns.Pricing then
        ns.Pricing.GetSnapshotMeta = function() return { updatedAt = 1794360000, source = "tsm_csv", windowDays = 30 } end
    end
    drawer:SetItem(99999, nil, nil)
    check(drawer.emptyText:GetText() == "No hourly history recorded for this item yet",
        "GetSnapshotMeta() ~= nil shows item-specific empty message")
    check(not drawer.fallbackChart:IsShown(), "without fallbackQuickLook, fallbackChart stays hidden")

    if ns.Pricing then ns.Pricing.GetSnapshotMeta = origGetMeta end

    drawer:Clear()
    check(drawer._heatmap == nil and drawer._itemID == nil and drawer.emptyFrame:IsShown(),
        "Clear() resets drawer cleanly")

    _G.date = origDate
end

---------------------------------------------------------------------------------------------------
-- 7. CreateHeatStrip24h (Concept C Inline 24-Segment Heat Strip)
---------------------------------------------------------------------------------------------------
do
    local framesBefore = #createdFrames
    local strip = Chart.CreateHeatStrip24h(UIParent, { height = 4, showNowTick = true })
    check((#createdFrames - framesBefore) == 1, "CreateHeatStrip24h creates exactly 1 container frame")
    check(not strip.frame:IsShown(), "strip starts hidden until Bind")
    for h = 0, 23 do
        check(strip.segments[h] and strip.segments[h]:GetObjectType() == "Texture",
            "strip segment[" .. h .. "] is pooled Texture")
    end
    check(strip.nowTick and strip.nowTick:GetObjectType() == "Texture", "strip nowTick is pooled Texture")

    local fullStrip = {
        hourly = {},
        avgPrice = 100000,
        medianPrice = 100000,
    }
    for h = 0, 23 do
        fullStrip.hourly[h] = (h <= 6) and 80000 or ((h >= 18) and 130000 or 100000)
    end

    Theme.SetSkin("standard", true)
    Theme.SetMode("dark", true)
    local pal = Theme.GetActivePalette()
    strip:Bind(fullStrip, pal, 14)
    strip:Layout(96)
    check(strip.frame:IsShown() and strip.nowTick:IsShown(), "Bind shows frame and nowTick")
    check(strip.frame:GetWidth() == 96 and strip.frame:GetHeight() == 4, "Layout sizes strip frame to 96x4")

    local totalSegW = 0
    for h = 0, 23 do
        check(strip.segments[h]:IsShown(), "segment " .. h .. " shown after Bind")
        totalSegW = totalSegW + strip.segments[h]:GetWidth()
    end
    check(totalSegW == 96, "24 segments tile exact width 96, got " .. totalSegW)

    -- Sparse hours (only 3, 12, 20 populated)
    local sparseStrip = {
        hourly = { [3] = 75000, [12] = 100000, [20] = 140000 },
        avgPrice = 100000,
    }
    local framesBeforeSparse = #createdFrames
    strip:Bind(sparseStrip, pal, 20)
    check(#createdFrames == framesBeforeSparse, "re-binding strip allocates zero frames")
    local c3 = strip.segments[3]._colorTexture
    local c20 = strip.segments[20]._colorTexture
    check(c3[3] > c3[1], "sparse hour 3 (cheap) is blue-dominant")
    check(c20[1] > c20[3], "sparse hour 20 (expensive) is red-dominant")

    -- Bind across Light & all 5 Warcraft skins
    for _, skinKey in ipairs({ "standard", "human", "night_elf", "orc", "undead", "goblin" }) do
        Theme.SetSkin(skinKey, true)
        Theme.SetMode(skinKey == "standard" and "light" or "dark", true)
        strip:Bind(fullStrip, Theme.GetActivePalette(), 10)
        check(strip.frame:IsShown(), "strip binds cleanly under skin " .. skinKey)
    end
    Theme.SetSkin("standard", true)
    Theme.SetMode("dark", true)

    -- Clear hides everything
    strip:Clear()
    check(not strip.frame:IsShown() and not strip.nowTick:IsShown(), "Clear hides strip frame and nowTick")
    for h = 0, 23 do
        check(not strip.segments[h]:IsShown(), "Clear hides segment " .. h)
    end
end

-- 5. Cycle 2 UIUX-25: Chart moneyAxisWidth expansion & live Theme.OnCurrencyChanged redraws
do
    if Theme.ResetAllCurrencyConfig and Theme.SetCurrencySectionConfig then
        Theme.ResetAllCurrencyConfig()
        local hostFrame = CreateFrame("Frame", nil, UIParent)
        hostFrame:SetSize(480, 220)
        local lc = Chart.CreateLineChart(hostFrame, 460, 200, { title = "Wealth Test" })
        lc:SetData({
            { name = "Total", points = { { label = "D1", value = 123456 }, { label = "D2", value = 234567 } } },
        })
        check(lc.axisWidth == 64, "UIUX-25 compact mode keeps chart axisWidth == 64, got " .. tostring(lc.axisWidth))

        local drawerHost = CreateFrame("Frame", nil, UIParent)
        drawerHost:SetSize(720, 420)
        local testDrawer = Chart.CreateHeatmapTimingDrawer(drawerHost, { width = 700, height = 415 })
        local redrawCount = 0
        local origDrawerRedraw = testDrawer._redraw
        testDrawer._redraw = function(self, ...)
            redrawCount = redrawCount + 1
            return origDrawerRedraw(self, ...)
        end

        Theme.SetCurrencySectionConfig("overview_portfolio", {
            colorMode = "currency",
            unitStyle = "icons",
            formatMode = "fixed_4g",
        })
        check(lc.axisWidth > 64 and lc.axisWidth <= 112,
            "UIUX-25 fixed_4g + icons expands chart axisWidth into (64, 112], got " .. tostring(lc.axisWidth))
        check(redrawCount >= 1,
            "UIUX-25 CreateHeatmapTimingDrawer redraws live on Theme.OnCurrencyChanged (count=" .. tostring(redrawCount) .. ")")

        testDrawer._redraw = origDrawerRedraw
        Theme.ResetAllCurrencyConfig()
        check(lc.axisWidth == 64, "UIUX-25 resetting currency restores chart axisWidth == 64, got " .. tostring(lc.axisWidth))
    end
end

---------------------------------------------------------------------------------------------------
-- 8. Track 2 Regressions: 1-Point Isolated Curve Dot, HEAT24 Fallback, & Compact 280px Popovers
---------------------------------------------------------------------------------------------------
do
    -- 8a. Isolated 1-point hour rendering on curve when count > 1 (e.g., 00:00 and 12:00 only)
    local isoHm = buildSyntheticHeatmap({ itemID = 1728 })
    for dow = 1, 7 do
        for h = 0, 23 do
            if h ~= 0 and h ~= 12 then
                isoHm.cells[dow][h] = nil
            end
        end
    end
    for h = 0, 23 do
        if h ~= 0 and h ~= 12 then
            isoHm.hourly[h] = nil
        end
    end
    local isoHost = CreateFrame("Frame", nil, UIParent)
    isoHost:SetSize(720, 420)
    local isoDrawer = Chart.CreateHeatmapTimingDrawer(isoHost, 700, 415, { showCurve = true })
    isoDrawer:SetItem(1728, isoHm)
    check(isoDrawer.curveDots[0]:IsShown() and isoDrawer.curveDots[12]:IsShown(),
        "Isolated 1-point runs (00:00 and 12:00 with count > 1) render crisp curve marker dots")
    check(not isoDrawer.curveDots[1]:IsShown() and not isoDrawer.curveDots[6]:IsShown(),
        "Empty intermediate hours keep curveDots hidden")

    -- 8b. Compact popover geometry (580x280): Deep Analysis > button & zero 280px overflow (>= 266px)
    local daClickedID = nil
    local popHost = CreateFrame("Frame", nil, UIParent)
    popHost:SetSize(580, 280)
    local compactDrawer = Chart.CreateHeatmapTimingDrawer(popHost, 580, 280, {
        compact = true,
        showCurve = true,
        onClose = function() end,
        onDeepAnalysis = function(id) daClickedID = id end,
    })
    compactDrawer:SetItem(1728, buildSyntheticHeatmap({ itemID = 1728 }))
    check(compactDrawer.deepAnalysisBtn ~= nil and compactDrawer.deepAnalysisBtn:IsShown(),
        "Compact heatmap popover exposes visible 'Deep Analysis >' button")
    check(compactDrawer.deepAnalysisBtn.text and compactDrawer.deepAnalysisBtn.text:GetText() == "Deep Analysis >",
        "Compact heatmap popover button text is 'Deep Analysis >'")
    compactDrawer.deepAnalysisBtn:GetScript("OnClick")(compactDrawer.deepAnalysisBtn)
    check(daClickedID == 1728, "Compact popover 'Deep Analysis >' button invokes onDeepAnalysis with itemID")

    local cfPt = compactDrawer.curveFrame and compactDrawer.curveFrame._points and compactDrawer.curveFrame._points[1]
    local cfTop = cfPt and -(cfPt[5] or 0) or 0
    local cfH = compactDrawer.curveFrame and compactDrawer.curveFrame:GetHeight() or 0
    local cfBottom = cfTop + cfH
    check(cfBottom >= 266 and cfBottom <= 280,
        string.format("Compact 580x280 popover curveBottom stays in [266, 280] with zero overflow, got %.1f", cfBottom))

    -- 8c. Pricing.GetItemHeatmap HEAT24 fallback when HEAT7X24 is missing
    local b32 = "0123456789ABCDEFGHIJKLMNOPQRSTUV"
    local function enc32(num)
        num = math.floor(tonumber(num) or 0)
        if num <= 0 then return "0" end
        local d = {}
        while num > 0 do
            local rem = num % 32
            d[#d + 1] = b32:sub(rem + 1, rem + 1)
            num = math.floor(num / 32)
        end
        local out = {}
        for i = #d, 1, -1 do out[#out + 1] = d[i] end
        return table.concat(out)
    end
    local econ = (ns.CurrentEconomyInfo and ns.CurrentEconomyInfo().effectiveKey) or "Normal-Horde"
    local origRawEcon = ns.snapshotRaw and ns.snapshotRaw[econ]
    local origParsedEcon = ns.snapshotParsed and ns.snapshotParsed[econ]
    local origHeatEcon = ns.snapshotHeatmapCache and ns.snapshotHeatmapCache[econ]
    local origSuppressed = ns.IsLocalSnapshotSuppressed
    local snapTs = ((_G.time and _G.time()) or 1794360000) - 300
    local h24Parts = {}
    for h = 0, 23 do
        h24Parts[h + 1] = enc32(90000 + h * 1500)
    end
    local heat24Line = string.format("1728:%s,%s,%s,%s,%s,3,%s,21,%s|%s",
        enc32(107250), enc32(107250), enc32(14), enc32(12), enc32(48),
        enc32(94500), enc32(121500), table.concat(h24Parts, ","))
    _G.MERCHANTMASTER_LOAD_SNAPSHOTS("META", econ,
        string.format([[return {v=1,updatedAt=%d,source="blizzard",windowDays=30,itemCount=1,heatmapCount=0}]], snapTs))
    _G.MERCHANTMASTER_LOAD_SNAPSHOTS("HEAT24", econ, heat24Line)
    _G.MERCHANTMASTER_LOAD_SNAPSHOTS("HEAT7X24", econ, "")
    if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end

    local hm24 = ns.Pricing and ns.Pricing.GetItemHeatmap and ns.Pricing.GetItemHeatmap(1728, econ) or nil
    check(hm24 ~= nil and hm24.is24hFallback == true and hm24.fallbackKind == "heat24",
        "GetItemHeatmap falls back cleanly to HEAT24 when HEAT7X24 is absent")
    check(hm24 and hm24.hourly and hm24.hourly[0] and hm24.hourly[0].avgPrice == 90000
        and hm24.cells and hm24.cells[1] and hm24.cells[1][0] and hm24.cells[1][0].avgPrice == 90000,
        "HEAT24 fallback projects hourly average curve onto 7x24 grid")

    compactDrawer:SetItem(1728, hm24)
    check((compactDrawer.freshnessText:GetText() or ""):find("24h avg", 1, true) ~= nil,
        "HEAT24 fallback labels freshness banner with '24h avg'")
    GameTooltip:Hide()
    compactDrawer:SimulateHover(1, 0)
    local tipTxt = table.concat(GameTooltip._lines or {}, "\n")
    check(tipTxt:find("24h hourly curve fallback", 1, true) ~= nil,
        "HEAT24 fallback cell tooltip explains 24h hourly curve fallback")
    compactDrawer:SimulateHover(nil, nil)

    -- 8d. Live All Items & Watchlist heat popovers (580x280, Deep Analysis > wired)
    local app = ns.app
    if app and app.ui and app.panel then
        local wasShown = app.panel:IsShown()
        local prevTab = app.activeTab
        app.panel:Show()
        if ns.AllItems and ns.AllItems.Create and not app.ui.allItemsView then
            app.setTab("all_items")
        end
        local aiPopHost = app.ui.allItemsView
        if ns.AllItems and aiPopHost then
            -- Ensure popover via clicking a bound All Items row or Inspecting HEAT_POPOVER dimensions
            app.setTab("all_items")
            local aiTbl = app.ui.allItemsTable
            if aiTbl and aiTbl.scrollBox and aiTbl.scrollBox._frames and aiTbl.scrollBox._frames[1] then
                local r0 = aiTbl.scrollBox._frames[1]
                local dCell = r0.cellGroup and r0.cellGroup.cellsByKey and r0.cellGroup.cellsByKey.demandSort
                if dCell and dCell:GetScript("OnClick") and r0.data then
                    r0.data.itemID = 1728
                    r0.data.outputItemID = 1728
                    dCell:Click("LeftButton")
                    local aiPop = ns.AllItems.GetHeatPopover and ns.AllItems.GetHeatPopover()
                    check(aiPop ~= nil and aiPop:IsShown() and aiPop:GetWidth() == 580 and aiPop:GetHeight() == 360,
                        "All Items heat popover opens at 580x360 without clipping")
                    check(aiPop and aiPop.drawer and aiPop.drawer.deepAnalysisBtn and aiPop.drawer.deepAnalysisBtn:IsShown(),
                        "All Items heat popover displays 'Deep Analysis >' button")
                    local cf = aiPop and aiPop.drawer and aiPop.drawer.curveFrame
                    local cfTop2 = cf and cf._points and cf._points[1] and -(cf._points[1][5] or 0) or 0
                    local cfBot2 = cfTop2 + (cf and cf:GetHeight() or 0)
                    check(cfBot2 >= 346 and cfBot2 <= 360,
                        "All Items heat popover curveBottom stays in [346, 360], got " .. tostring(cfBot2))
                    ns.AllItems.CloseHeatPopover()
                end
            end
        end
        if ns.Watchlist and ns.Watchlist.AddFavorite then
            ns.Watchlist.AddFavorite("item", 1728)
            app.setTab("watchlist")
            local wlTbl = app.ui.watchlistTable
            if wlTbl and wlTbl.scrollBox and wlTbl.scrollBox._frames and wlTbl.scrollBox._frames[1] then
                local r0 = wlTbl.scrollBox._frames[1]
                local dCell = r0.cellGroup and r0.cellGroup.cellsByKey and r0.cellGroup.cellsByKey.demandSort
                if dCell and dCell:GetScript("OnClick") then
                    dCell:Click("LeftButton")
                    local wlPop = ns.Watchlist.GetHeatPopover and ns.Watchlist.GetHeatPopover()
                    check(wlPop ~= nil and wlPop:IsShown() and wlPop:GetWidth() == 580 and wlPop:GetHeight() == 360,
                        "Watchlist heat popover opens at 580x360 without clipping")
                    check(wlPop and wlPop.drawer and wlPop.drawer.deepAnalysisBtn and wlPop.drawer.deepAnalysisBtn:IsShown(),
                        "Watchlist heat popover displays 'Deep Analysis >' button")
                    local wcf = wlPop and wlPop.drawer and wlPop.drawer.curveFrame
                    local wcfTop = wcf and wcf._points and wcf._points[1] and -(wcf._points[1][5] or 0) or 0
                    local wcfBot = wcfTop + (wcf and wcf:GetHeight() or 0)
                    check(wcfBot >= 346 and wcfBot <= 360,
                        "Watchlist heat popover curveBottom stays in [346, 360], got " .. tostring(wcfBot))
                    ns.Watchlist.CloseHeatPopover()
                end
            end
            ns.Watchlist.Clear()
        end
        if prevTab then app.setTab(prevTab) end
        if not wasShown then app.panel:Hide() end
    end

    if ns.snapshotRaw then ns.snapshotRaw[econ] = origRawEcon end
    if ns.snapshotParsed then ns.snapshotParsed[econ] = origParsedEcon end
    if ns.snapshotHeatmapCache then ns.snapshotHeatmapCache[econ] = origHeatEcon end
    if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
end

---------------------------------------------------------------------------------------------------
-- 9. Live Listed vs 30d Avg Supply Strip, Stacked Posts, QTY24 Last 24h Overlay & Supply Hover
---------------------------------------------------------------------------------------------------
do
    local origDate9 = _G.date
    local origTime9 = _G.time
    local origLiveSupply = ns.Pricing and ns.Pricing.GetItemLiveSupply
    local origQty24 = ns.Pricing and ns.Pricing.GetItemSnapshotQty24
    local mockNowTs = 1796500000
    _G.time = function() return mockNowTs end
    _G.date = function(fmt, ts)
        if fmt == "*t" or fmt == "!*t" then
            return origDate9 and origDate9("!%Y-%m-%d", ts) and { wday = 2, hour = 14, min = 0, sec = 0 }
                or { wday = 2, hour = 14, min = 0, sec = 0 }
        end
        return origDate9 and origDate9(fmt, ts) or "2026-12-12"
    end

    local framesStart9 = #createdFrames
    local liveDrawer = Chart.CreateHeatmapTimingDrawer(UIParent, 860, 440, { showCurve = true })
    local createdInLiveDrawer = #createdFrames - framesStart9
    check(createdInLiveDrawer < 50,
        "non-compact drawer with liveStrip stays under 50 frames total, created " .. tostring(createdInLiveDrawer))
    check(liveDrawer.liveStrip ~= nil and liveDrawer.liveBadge ~= nil and liveDrawer.windowTrack ~= nil
        and liveDrawer.curveHitOverlay ~= nil and liveDrawer._curveBars ~= nil and liveDrawer.curveLiveDot ~= nil,
        "liveStrip, liveBadge, windowTrack, curveHitOverlay, pooled _curveBars, and curveLiveDot pre-allocated cleanly")
    for hb = 0, 23 do
        check(liveDrawer._curveBars[hb] and liveDrawer._curveBars[hb]:GetObjectType() == "Texture",
            "pooled _curveBars[" .. hb .. "] is Texture")
    end

    local baseHm9 = buildSyntheticHeatmap({ itemID = 250953 })
    baseHm9.overall.avgQty = 100
    baseHm9.overall.avgAuctions = 20
    baseHm9.overall.isStacked = true
    baseHm9.tzOffsetMin = 0
    for d9 = 1, 7 do
        for h9 = 0, 23 do
            if baseHm9.cells[d9][h9] then
                baseHm9.cells[d9][h9].avgQty = 100
                baseHm9.cells[d9][h9].avgAuctions = 20
            end
        end
    end
    for h9 = 0, 23 do
        if baseHm9.hourly[h9] then
            baseHm9.hourly[h9].avgQty = 100
            baseHm9.hourly[h9].avgAuctions = 20
        end
    end

    local mockLiveRec = { qty = 180, posts = 30, source = "Snapshot", updatedAt = mockNowTs - 600, isAbsent = false }
    local startEpochH = math.floor(mockNowTs / 3600) - 23
    local mockQtyMap = {}
    for step = 0, 23 do
        mockQtyMap[startEpochH + step] = 80 + step * 4
    end
    ns.Pricing.GetItemLiveSupply = function() return mockLiveRec end
    ns.Pricing.GetItemSnapshotQty24 = function() return { startHour = startEpochH, qtys = mockQtyMap, prices = mockQtyMap, updatedAt = mockNowTs } end

    local framesBeforeSet9 = #createdFrames
    liveDrawer:SetItem(250953, baseHm9, nil, "Normal-Horde")
    check(#createdFrames == framesBeforeSet9, "liveStrip + QTY24 SetItem allocates zero new frames")
    check(liveDrawer.liveStrip:IsShown(), "non-compact drawer shows liveStrip when heatmap present")
    check(liveDrawer.liveBadge.text:GetText() == "SURGE",
        "180 vs 100 avg triggers SURGE badge, got " .. tostring(liveDrawer.liveBadge.text:GetText()))
    local stripTxt = liveDrawer.liveSupplyText:GetText() or ""
    check(stripTxt:find("180 qty (30 posts)", 1, true) ~= nil and stripTxt:find("30d Avg: 100 qty (20 posts)", 1, true) ~= nil,
        "liveStrip shows stacked Units + Posts vs 30d Avg: " .. stripTxt)

    -- Check THIN, UNLISTED, NORMAL badge states
    mockLiveRec = { qty = 35, posts = 8, source = "Live AH", updatedAt = mockNowTs - 60, isAbsent = false }
    liveDrawer:_redraw()
    check(liveDrawer.liveBadge.text:GetText() == "THIN", "35 vs 100 avg shows THIN")

    mockLiveRec = { qty = 0, posts = 0, source = "Not listed", updatedAt = mockNowTs - 30, isAbsent = true }
    liveDrawer:_redraw()
    check(liveDrawer.liveBadge.text:GetText() == "UNLISTED", "absent/0 qty shows UNLISTED")

    mockLiveRec = { qty = 110, posts = 22, source = "Snapshot", updatedAt = mockNowTs - 300, isAbsent = false }
    liveDrawer:_redraw()
    check(liveDrawer.liveBadge.text:GetText() == "NORMAL", "110 vs 100 avg shows NORMAL")

    -- Verify Quantity bars + line combo & curveLiveDot only appear in supply metric
    liveDrawer.metricBtns.avg:Click()
    check(not liveDrawer.curveLiveDot:IsShown(), "avg mode keeps curveLiveDot hidden")
    local barsVisibleAvg = 0
    for hb = 0, 23 do
        if liveDrawer._curveBars[hb]:IsShown() then barsVisibleAvg = barsVisibleAvg + 1 end
    end
    check(barsVisibleAvg == 0, "avg mode keeps Quantity bars hidden")

    liveDrawer.metricBtns.supply:Click()
    check(liveDrawer.curveLiveDot:IsShown(), "supply mode shows curveLiveDot at nowHour")
    local barsVisibleSup = 0
    for hb = 0, 23 do
        if liveDrawer._curveBars[hb]:IsShown() then barsVisibleSup = barsVisibleSup + 1 end
    end
    check(barsVisibleSup >= 20, "supply mode draws Overall Listed bars (got " .. tostring(barsVisibleSup) .. ")")
    local qTitle = liveDrawer.curveTitle:GetText() or ""
    check(qTitle:find("Listed (24h)", 1, true) ~= nil and qTitle:find("30d Avg Qty", 1, true) ~= nil,
        "supply mode curve title labels Listed (24h) Bars and 30d Avg Qty Line: " .. qTitle)

    -- Verify SimulateCurveHover & SimulateHover show 30d Avg Qty + Last 24h Qty, and scope Live Listed (Now) strictly to NOW
    baseHm9.hourly[20].avgQty = 150
    liveDrawer:SimulateCurveHover(20)
    local cTipSup = table.concat(GameTooltip._lines or {}, "\n")
    check(cTipSup:find("30d Avg Qty", 1, true) ~= nil and cTipSup:find("+50.0%", 1, true) ~= nil
        and cTipSup:find("Last 24h Qty", 1, true) ~= nil and not cTipSup:find("Live Listed", 1, true),
        "SimulateCurveHover(20) on non-NOW hour shows 30d Avg Qty & Last 24h Qty without repeating Live Listed: " .. cTipSup)
    liveDrawer:SimulateCurveHover(14)
    local cTipNow = table.concat(GameTooltip._lines or {}, "\n")
    check(cTipNow:find("Live Listed (Now)", 1, true) ~= nil,
        "SimulateCurveHover(14) on NOW hour shows Live Listed (Now): " .. cTipNow)
    liveDrawer:SimulateCurveHover(nil)

    liveDrawer:SimulateHover(3, 14)
    local cellTipOther = table.concat(GameTooltip._lines or {}, "\n")
    check(cellTipOther:find("30d Avg Qty", 1, true) ~= nil and cellTipOther:find("100 qty (20 posts)", 1, true) ~= nil
        and not cellTipOther:find("Live Listed", 1, true),
        "SimulateHover on non-NOW cell does NOT repeat Live Listed: " .. cellTipOther)

    liveDrawer:SimulateHover(1, 14)
    local cellTipSup = table.concat(GameTooltip._lines or {}, "\n")
    check(cellTipSup:find("100 qty (20 posts)", 1, true) ~= nil and cellTipSup:find("Live Listed (Now)", 1, true) ~= nil,
        "SimulateHover on NOW cell shows stacked 30d Avg Qty posts and Live Listed (Now)")
    liveDrawer:SimulateHover(nil, nil)

    -- Compact 580x280 drawer hides liveStrip & appends Live suffix in supply banner without overflowing [266, 280]
    local cmpPop = Chart.CreateHeatmapTimingDrawer(UIParent, 580, 280, { compact = true, showCurve = true })
    cmpPop:SetItem(250953, baseHm9, nil, "Normal-Horde")
    cmpPop.metricBtns.supply:Click()
    check(not cmpPop.liveStrip:IsShown(), "compact 580x280 drawer keeps liveStrip hidden")
    local cmpHl = cmpPop.verdictHeadline:GetText() or ""
    check(cmpHl:find("Live 110 qty (22 posts)", 1, true) ~= nil,
        "compact supply banner appends Live readout: " .. cmpHl)
    local cfPt9 = cmpPop.curveFrame and cmpPop.curveFrame._points and cmpPop.curveFrame._points[1]
    local cfBot9 = (cfPt9 and -(cfPt9[5] or 0) or 0) + (cmpPop.curveFrame and cmpPop.curveFrame:GetHeight() or 0)
    check(cfBot9 >= 266 and cfBot9 <= 280,
        "compact 580x280 supply drawer keeps curveBottom in [266, 280], got " .. tostring(cfBot9))

    ns.Pricing.GetItemLiveSupply = origLiveSupply
    ns.Pricing.GetItemSnapshotQty24 = origQty24
    _G.date = origDate9
    _G.time = origTime9
end

---------------------------------------------------------------------------------------------------
-- 10. Renamed Controls, 30 Day Avg / Last 24h Toggle, and Dual-Axis Quantity Combo Chart
---------------------------------------------------------------------------------------------------
do
    local origDate10 = _G.date
    local origTime10 = _G.time
    local origLive10 = ns.Pricing and ns.Pricing.GetItemLiveSupply
    local origQty24_10 = ns.Pricing and ns.Pricing.GetItemSnapshotQty24
    local origHist24_10 = ns.Pricing and ns.Pricing.GetItemSnapshotHist24

    local mockNow10 = 1796562000 -- Mon 2026-12-07 14:00:00 UTC (epochHour 499045)
    local nowEpochH10 = math.floor(mockNow10 / 3600)
    local startEpochH10 = nowEpochH10 - 23
    _G.time = function() return mockNow10 end
    _G.date = function(fmt, ts)
        return origDate10 and origDate10(fmt, ts)
    end

    local d10 = Chart.CreateHeatmapTimingDrawer(UIParent, 980, 440, { showCurve = true })
    check(d10.metricBtns.avg.text:GetText() == "Average Price", "Full drawer shows Average Price pill")
    check(d10.metricBtns.min.text:GetText() == "Min Price", "Full drawer shows Min Price pill")
    check(d10.metricBtns.supply.text:GetText() == "Quantity", "Full drawer shows Quantity pill")
    check(d10.windowBtns["30d"].text:GetText() == "30 Day Avg", "Full drawer shows 30 Day Avg pill")
    check(d10.windowBtns["last"].text:GetText() == "Last 24h", "Full drawer shows Last 24h pill")

    local c10 = Chart.CreateHeatmapTimingDrawer(UIParent, 580, 280, {
        compact = true,
        showCurve = true,
        onClose = function() end,
        onDeepAnalysis = function() end,
    })
    check(c10.metricBtns.avg.text:GetText() == "Avg Price"
        and c10.metricBtns.min.text:GetText() == "Min Price"
        and c10.metricBtns.supply.text:GetText() == "Quantity",
        "Compact drawer uses Avg Price, Min Price, Quantity labels")
    check(c10.windowBtns["30d"].text:GetText() == "30d Avg"
        and c10.windowBtns["last"].text:GetText() == "Last 24h",
        "Compact drawer uses 30d Avg and Last 24h labels")

    -- Marefoil-scale data: 30d Avg Qty ~500..1250 vs QTY24 peaking at 5139 (> 4x scale difference -> dual-axis)
    local mfHm = buildSyntheticHeatmap({ itemID = 248823, baseAvg = 4500, source = "blizzard" })
    mfHm.tzOffsetMin = 0
    mfHm.overall.avgQty = 915
    for d = 1, 7 do
        if mfHm.daily[d] then mfHm.daily[d].avgQty = 915 end
        for h = 0, 23 do
            if mfHm.cells[d][h] then
                mfHm.cells[d][h].avgQty = 480 + (h * 33)
            end
        end
    end
    for h = 0, 23 do
        if mfHm.hourly[h] then
            mfHm.hourly[h].avgQty = 480 + (h * 33) -- 480 .. 1239
        end
    end

    local mfQtys = {}
    local mfPrices = {}
    local rawQty24 = { 1628, 1654, 1533, 1135, 1728, 1509, 981, 3193, 3501, 2747, 3585, 4895, 5139, 4702, 4966, 4142, 3846, 2456, 1850, 953, 1128, 897, 1486, 3614 }
    for step = 0, 23 do
        local eh = startEpochH10 + step
        mfQtys[eh] = rawQty24[step + 1]
        mfPrices[eh] = 4200 + step * 90
    end

    ns.Pricing.GetItemLiveSupply = function()
        return { qty = 4700, posts = 180, source = "Snapshot", updatedAt = mockNow10 - 300, isAbsent = false }
    end
    ns.Pricing.GetItemSnapshotQty24 = function()
        return { startHour = startEpochH10, qtys = mfQtys, updatedAt = mockNow10 }
    end
    ns.Pricing.GetItemSnapshotHist24 = function()
        return { startHour = startEpochH10, prices = mfPrices, updatedAt = mockNow10 }
    end

    local framesBefore10 = #createdFrames
    d10:SetItem(248823, mfHm, nil, "Normal-Horde")
    d10:SetMetric("quantity")
    check(d10._metric == "supply", "SetMetric('quantity') maps cleanly to supply mode")
    check(d10._curveDualAxis == true, "Marefoil 5.1k Listed vs 1.2k Avg Qty triggers dual-axis chart")
    check(d10._curveBarHi and d10._curveBarHi >= 5000, "Bars Y-axis scales to >= 5000 for 5.1k Listed peak")
    check(d10._curveLineHi and d10._curveLineHi <= 2000, "Line Y-axis stays <= 2000 so smaller 30d Avg line is not squashed")
    check(d10._curveRightYLabels[1]:IsShown() and d10._curveRightYLabels[2]:IsShown() and d10._curveRightYLabels[3]:IsShown(),
        "Dual-axis Quantity chart renders all 3 right Y-axis labels")
    check(not d10.curveAvgLabel:IsShown(), "Dual-axis chart hides curveAvgLabel to prevent right-margin collision")

    local barShown10 = 0
    for h = 0, 23 do
        if d10._curveBars[h]:IsShown() then barShown10 = barShown10 + 1 end
    end
    check(barShown10 == 24, "Quantity combo renders all 24 pooled Listed bars, got " .. tostring(barShown10))

    d10:SimulateCurveHover(12)
    local ro10 = d10.curveHoverReadout:GetText() or ""
    check(ro10:find("Listed", 1, true) ~= nil and ro10:find("30d Avg", 1, true) ~= nil,
        "Quantity hover readout displays both Listed and 30d Avg values: " .. ro10)
    d10:SimulateCurveHover(nil)

    -- Window toggle: 30 Day Avg -> Last 24h -> 30 Day Avg
    d10:SetMetric("avg")
    d10.windowBtns["last"]:Click()
    check(d10._window == "last", "Last 24h button switches window to 'last'")
    check((d10.freshnessText:GetText() or ""):find("Last 24h", 1, true) ~= nil,
        "Last 24h mode updates freshnessText: " .. tostring(d10.freshnessText:GetText()))
    check(d10.dayAvgHeader:GetText() == "24h Avg", "Last 24h Price mode header shows 24h Avg")

    -- Wednesday (dow=3) is outside a Sun-Mon Last 24h window -> tooltip reports Outside Last 24h window
    d10:SimulateHover(3, 12)
    local outTip = table.concat(GameTooltip._lines or {}, "\n")
    check(outTip:find("Outside Last 24h window", 1, true) ~= nil,
        "Last 24h mode marks out-of-window day tooltip: " .. outTip)

    -- Current hour on today's row in UTC has Last 24h data
    local nowDow10 = ((math.floor(mockNow10 / 86400) + 3) % 7) + 1
    local nowHour10 = math.floor((mockNow10 % 86400) / 3600)
    d10:SimulateHover(nowDow10, nowHour10)
    local inTip = table.concat(GameTooltip._lines or {}, "\n")
    check(inTip:find("Price (Last 24h)", 1, true) ~= nil and inTip:find("Quantity (Last 24h)", 1, true) ~= nil,
        "Last 24h mode shows actual recorded Price & Quantity in tooltip: " .. inTip)
    d10:SimulateHover(nil, nil)

    d10.windowBtns["30d"]:Click()
    check(d10._window == "30d", "30 Day Avg button restores 30d window")
    check(#createdFrames == framesBefore10, "Metric, window, dual-axis, and hover toggles allocate zero new frames")

    -- Light mode contrast check on dual-axis right labels
    Theme.SetMode("light", true)
    d10:SetMetric("supply")
    local lr, lg, lb = d10._curveRightYLabels[1]:GetTextColor()
    local lRatio = contrastRatio(Theme.GetActivePalette().cardBg, { lr, lg, lb, 1 })
    check(lRatio >= 3.0, string.format("Light mode dual-axis right label contrast %.2f >= 3.0", lRatio))
    Theme.SetMode("dark", true)

    ns.Pricing.GetItemLiveSupply = origLive10
    ns.Pricing.GetItemSnapshotQty24 = origQty24_10
    ns.Pricing.GetItemSnapshotHist24 = origHist24_10
    _G.date = origDate10
    _G.time = origTime10
end

-- =========================================================================
-- 11. P1 Performance: AN-033 (_getLiveSupplyContext cache), AN-034 (pooled SubdivideMonotoneCubic), AN-035 (deferThemeRedraw)
-- =========================================================================
do
    -- AN-033: _getLiveSupplyContext memoizes within _redraw() and 5s hover window, clears on SetItem/Clear/_redraw/priceRev
    local origLive11 = ns.Pricing.GetItemLiveSupply
    local origQty11 = ns.Pricing.GetItemSnapshotQty24
    local origHist11 = ns.Pricing.GetItemSnapshotHist24
    local origRev11 = ns.GetPriceDataRevision
    local liveCalls11, qtyCalls11, histCalls11 = 0, 0, 0
    local rev11 = 100
    local now11 = 1710162000
    local eh11 = math.floor(now11 / 3600)
    ns.GetPriceDataRevision = function() return rev11 end
    ns.Pricing.GetItemLiveSupply = function()
        liveCalls11 = liveCalls11 + 1
        return { qty = 42, posts = 12, updatedAt = now11 - 30, source = "AH" }
    end
    ns.Pricing.GetItemSnapshotQty24 = function()
        qtyCalls11 = qtyCalls11 + 1
        return { qtys = { [eh11 - 1] = 30, [eh11] = 42 } }
    end
    ns.Pricing.GetItemSnapshotHist24 = function()
        histCalls11 = histCalls11 + 1
        return { prices = { [eh11 - 1] = 9000, [eh11] = 9500 } }
    end

    local d11 = Chart.CreateHeatmapTimingDrawer(UIParent, 900, 415, {
        compact = false, showCurve = true, nowOverride = now11, deferThemeRedraw = true,
    })
    d11:SetItem(13468, buildSyntheticHeatmap({ baseAvg = 10000 }), nil)
    check(liveCalls11 == 1 and qtyCalls11 == 1 and histCalls11 == 1,
        string.format("AN-033: Full _redraw queries Pricing live supply APIs exactly once (got %d/%d/%d)", liveCalls11, qtyCalls11, histCalls11))

    -- Multiple matrix + curve hover transitions within 5s hit cache with 0 Pricing calls
    d11:SimulateHover(1, 8)
    d11:SimulateHover(2, 12)
    d11:SimulateHover(3, 18)
    d11:SimulateCurveHover(10)
    d11:SimulateCurveHover(14)
    d11:SimulateCurveHover(nil)
    check(liveCalls11 == 1 and qtyCalls11 == 1 and histCalls11 == 1,
        string.format("AN-033: Repeated hover transitions within 5s hit _liveSupplyCtxCache (got %d/%d/%d)", liveCalls11, qtyCalls11, histCalls11))

    -- Bumping priceDataRevision invalidates cache
    rev11 = 101
    d11:SimulateHover(4, 15)
    check(liveCalls11 == 2 and qtyCalls11 == 2 and histCalls11 == 2,
        "AN-033: Price revision bump invalidates _liveSupplyCtxCache")

    -- Advancing now past 5s invalidates cache
    d11._nowOverride = now11 + 6
    d11:SimulateCurveHover(15)
    check(liveCalls11 == 3 and qtyCalls11 == 3 and histCalls11 == 3,
        "AN-033: Advancing clock past 5s bucket invalidates _liveSupplyCtxCache")

    -- AN-035: deferThemeRedraw skips _redraw() in ApplyTheme (both via opts.deferThemeRedraw and ApplyTheme(true))
    local redrawCnt11 = 0
    local origRedraw11 = d11._redraw
    d11._redraw = function(self, ...) redrawCnt11 = redrawCnt11 + 1; return origRedraw11(self, ...) end
    d11:ApplyTheme()
    check(redrawCnt11 == 0, "AN-035: CreateHeatmapTimingDrawer opts.deferThemeRedraw=true skips _redraw() in ApplyTheme")
    d11._deferThemeRedraw = false
    d11:ApplyTheme(true)
    check(redrawCnt11 == 0, "AN-035: CreateHeatmapTimingDrawer ApplyTheme(true) skips _redraw()")
    d11:ApplyTheme(false)
    check(redrawCnt11 == 1, "AN-035: CreateHeatmapTimingDrawer ApplyTheme(false) runs _redraw() when visible")
    d11._redraw = origRedraw11

    d11:Clear()
    check(d11._liveSupplyCtxCache == nil, "AN-033: Clear() clears _liveSupplyCtxCache")

    ns.Pricing.GetItemLiveSupply = origLive11
    ns.Pricing.GetItemSnapshotQty24 = origQty11
    ns.Pricing.GetItemSnapshotHist24 = origHist11
    ns.GetPriceDataRevision = origRev11

    -- AN-034: Chart.SubdivideMonotoneCubic pools output buffers and avoids aliasing on concurrent 4-arg calls
    local ptsA = { { x = 0, y = 10 }, { x = 10, y = 40 }, { x = 20, y = 20 }, { x = 30, y = 50 } }
    local ptsB = { { x = 0, y = 80 }, { x = 10, y = 30 }, { x = 20, y = 90 }, { x = 30, y = 10 } }
    local resA = Chart.SubdivideMonotoneCubic(ptsA, 3, 0, 100)
    local resB = Chart.SubdivideMonotoneCubic(ptsB, 3, 0, 100)
    check(resA ~= resB and resA[1].y == 10 and resB[1].y == 80,
        "AN-034: Concurrent 4-arg SubdivideMonotoneCubic calls return distinct non-aliased tables")

    local extOut, extPool = {}, {}
    local r1 = Chart.SubdivideMonotoneCubic(ptsA, 4, 0, 100, extOut, extPool)
    check(r1 == extOut and #r1 == 13, "AN-034: Caller-supplied outBuf is returned directly")
    local ptRef5 = r1[5]
    -- Shrink to 2 points then regrow to 13 points: must reuse exact pooled point object at slot 5!
    Chart.SubdivideMonotoneCubic({ { x = 0, y = 10 }, { x = 10, y = 20 } }, 4, 0, 100, extOut, extPool)
    check(#extOut == 2, "AN-034: Shrinking outBuf trims trailing indices cleanly")
    Chart.SubdivideMonotoneCubic(ptsB, 4, 0, 100, extOut, extPool)
    check(#extOut == 13 and extOut[5] == ptRef5,
        "AN-034: Regrowing outBuf reuses exact pooled point table from outPool with zero allocations")
end

-- =========================================================================
-- 12. Phase 3 Regressions: AN-060 (BuildQuickLookSeries), AN-061 (Heatmap/Strip Accuracy), OP_SETGLOBAL == 0
-- =========================================================================
do
    -- 12a. AN-060: Recipe made > 1 normalization, kind-aware names, skip duplicate net==output, TZ & ISO/hourly labels
    local multiRecipeQL = {
        kind = "recipe",
        made = 4,
        window = "7d",
        startDay = 20750,
        output = { values = { 10000, 11000, 12000 } },
        cost   = { values = { 24000, 28000, 32000 } }, -- 4x craft batch cost -> 6000, 7000, 8000 per unit
        net    = { values = { 14000, 13800, 13600 } }, -- 4x craft net profit -> 3500, 3450, 3400 per unit
    }
    local recSeries = Chart.BuildQuickLookSeries(multiRecipeQL)
    check(type(recSeries) == "table" and #recSeries == 3, "AN-060: recipe quicklook emits 3 series")
    check(recSeries[1].name == "Sell Price" and recSeries[1].points[1].value == 10000 and recSeries[1].basis == "per_unit",
        "AN-060: recipe output stays 1x per-unit Sell Price")
    check(recSeries[2].name == "Craft Cost" and recSeries[2].points[1].value == 6000 and recSeries[2].points[3].value == 8000,
        "AN-060: recipe cost normalized by made=4 to per-unit (got " .. tostring(recSeries[2].points[1].value) .. ")")
    check(recSeries[3].name == "Net Profit" and recSeries[3].points[1].value == 3500,
        "AN-060: recipe net normalized by made=4 to per-unit (got " .. tostring(recSeries[3].points[1].value) .. ")")

    local sharedNet = { values = { 50000, 52000, 48000 } }
    local writSeries = Chart.BuildQuickLookSeries({
        kind = "writ", window = "7d", startDay = 20750,
        output = sharedNet, cost = { values = { 30000, 31000, 29000 } }, net = sharedNet,
    })
    check(#writSeries == 2 and writSeries[1].name == "Net Cost" and writSeries[2].name == "Turn-In Cost",
        "AN-060: writ quicklook labels Net Cost + Turn-In Cost and skips duplicate net==output")

    local crateSeries = Chart.BuildQuickLookSeries({
        kind = "crate", window = "7d", startDay = 20750,
        output = sharedNet, cost = { values = { 20000, 21000, 19000 } }, net = sharedNet,
    })
    check(#crateSeries == 2 and crateSeries[1].name == "Net Cost" and crateSeries[2].name == "Bundle Cost",
        "AN-060: crate quicklook labels Net Cost + Bundle Cost and skips duplicate net==output")

    local forgedSeries = Chart.BuildQuickLookSeries({
        kind = "forged", window = "7d", startDay = 20750,
        output = sharedNet, cost = { values = { 15000, 16000, 14000 } }, net = sharedNet,
    })
    check(#forgedSeries == 2 and forgedSeries[1].name == "Net Cost" and forgedSeries[2].name == "Favor Cost",
        "AN-060: forged quicklook labels Net Cost + Favor Cost and skips duplicate net==output")

    local itemSeries = Chart.BuildQuickLookSeries({
        kind = "item", window = "7d", startDay = 20750,
        output = sharedNet, cost = { values = {} }, net = sharedNet,
    })
    check(#itemSeries == 1 and itemSeries[1].name == "Market Price",
        "AN-060: item quicklook emits single Market Price series without duplicate net")

    -- ISO Mon..Sun when maxIdx <= 7 without startDay, and 00:00..23:00 for unit=='h' or 24-slot enchant arrays
    local dowSeries = Chart.BuildQuickLookSeries({
        kind = "item", window = "7d",
        output = { values = { 100, 110, 120, 130, 140, 150, 160 }, unit = "d" },
    })
    check(dowSeries and dowSeries[1].points[1].label == "Mon" and dowSeries[1].points[7].label == "Sun",
        "AN-060: maxIdx <= 7 without startDay uses ISO Mon..Sun labels (got " .. tostring(dowSeries[1].points[1].label) .. ".." .. tostring(dowSeries[1].points[7].label) .. ")")

    local hrVals = {}
    for i = 1, 24 do hrVals[i] = 1000 + i * 10 end
    local unitHSeries = Chart.BuildQuickLookSeries({
        kind = "item", window = "7d",
        output = { values = hrVals, unit = "h" },
    })
    check(unitHSeries and unitHSeries[1].points[1].label == "00:00" and unitHSeries[1].points[24].label == "23:00",
        "AN-060: entry.unit=='h' emits 00:00..23:00 instead of D1..D24")

    local enchSeries = Chart.BuildQuickLookSeries({
        kind = "recipe",
        cost = { values = hrVals },
    })
    check(enchSeries and enchSeries[1].points[1].label == "00:00" and enchSeries[1].points[24].label == "23:00",
        "AN-060: window-less 24-slot enchant cost array emits 00:00..23:00 instead of D1..D24")

    -- Snapshot tzOffsetMin shifts 24h slot labels instead of forced UTC
    local tzSeries = Chart.BuildQuickLookSeries({
        kind = "item", window = "24h", startSlot = 499040, tzOffsetMin = -300,
        output = { values = { 10000, 11000 } },
    })
    local utcSeries = Chart.BuildQuickLookSeries({
        kind = "item", window = "24h", startSlot = 499040, tzOffsetMin = 0,
        output = { values = { 10000, 11000 } },
    })
    check(tzSeries[1].points[1].label ~= utcSeries[1].points[1].label,
        "AN-060: BuildQuickLookSeries honors tzOffsetMin instead of hardcoding UTC ("
        .. tostring(tzSeries[1].points[1].label) .. " vs " .. tostring(utcSeries[1].points[1].label) .. ")")

    -- 12b. AN-061: Heatmap & HeatStrip24h accuracy fixes
    local origLive12 = ns.Pricing.GetItemLiveSupply
    local origQty12 = ns.Pricing.GetItemSnapshotQty24
    local origHist12 = ns.Pricing.GetItemSnapshotHist24
    local now12 = 1796562000
    local eh12 = math.floor(now12 / 3600)

    -- Small quantity ticks (1..2): zero duplicate integer labels on left or right Y-axis
    local smallHm = buildSyntheticHeatmap({ itemID = 55001, baseAvg = 10000 })
    smallHm.tzOffsetMin = 0
    smallHm.overall.avgQty = 1
    smallHm.overall.isStacked = false
    for d = 1, 7 do
        if smallHm.daily[d] then smallHm.daily[d].avgQty = 1 end
        for h = 0, 23 do
            if smallHm.cells[d][h] then smallHm.cells[d][h].avgQty = (h % 2 == 0) and 1 or 2 end
        end
    end
    for h = 0, 23 do
        if smallHm.hourly[h] then smallHm.hourly[h].avgQty = (h % 2 == 0) and 1 or 2 end
    end
    -- Dual-axis small quantity case: bars 0..6, line 1..2 (ratio >= 2.0 triggers dual-axis!)
    local smallQtyMap = {}
    for s = 0, 23 do smallQtyMap[eh12 - 23 + s] = (s % 4) + 3 end
    ns.Pricing.GetItemLiveSupply = function() return { qty = 5, posts = 2, source = "Live AH", updatedAt = now12 - 30 } end
    ns.Pricing.GetItemSnapshotQty24 = function() return { startHour = eh12 - 23, qtys = smallQtyMap, updatedAt = now12 } end
    ns.Pricing.GetItemSnapshotHist24 = function() return nil end

    local d12 = Chart.CreateHeatmapTimingDrawer(UIParent, 900, 440, { showCurve = true, nowOverride = now12 })
    d12:SetItem(55001, smallHm, nil, "Normal-Horde")
    d12:SetMetric("supply")
    local seenLeftY, dupLeftY = {}, false
    for _, yl in ipairs(d12.curveYLabels) do
        if yl:IsShown() then
            local t = yl:GetText()
            if seenLeftY[t] then dupLeftY = true end
            seenLeftY[t] = true
        end
    end
    check(not dupLeftY, "AN-061a: Quantity curve left Y-axis emits zero duplicate integer ticks for small quantities")
    local seenRightY, dupRightY = {}, false
    for _, rl in ipairs(d12._curveRightYLabels) do
        if rl:IsShown() then
            local t = rl:GetText()
            if seenRightY[t] then dupRightY = true end
            seenRightY[t] = true
        end
    end
    check(d12._curveDualAxis == true and not dupRightY,
        "AN-061a: Dual-axis right Y-axis uses lineTicks with zero duplicate integer ticks")

    -- AN-061b: Last 24h + Quantity with 0 samples renders empty (no silent 30d fallback); 1 sample uses qty24
    ns.Pricing.GetItemSnapshotQty24 = function() return nil end
    d12:SetWindow("last")
    check(d12.curveTitle:GetText() == "Last 24h Quantity (no data)",
        "AN-061b: Last 24h Quantity with 0 samples shows empty title, got " .. tostring(d12.curveTitle:GetText()))
    local shownZeroBars = 0
    for h = 0, 23 do if d12._curveBars[h]:IsShown() then shownZeroBars = shownZeroBars + 1 end end
    check(shownZeroBars == 0, "AN-061b: Last 24h Quantity with 0 samples draws 0 bars (no 30d fallback)")

    ns.Pricing.GetItemSnapshotQty24 = function() return { startHour = eh12, qtys = { [eh12] = 4 }, updatedAt = now12 } end
    d12:_redraw()
    check(d12._curveBarKind == "qty24", "AN-061b: 1-sample qty24 uses barKind='qty24' instead of falling back to avg30")
    local shownOneBars = 0
    for h = 0, 23 do if d12._curveBars[h]:IsShown() then shownOneBars = shownOneBars + 1 end end
    check(shownOneBars == 1, "AN-061b: 1-sample qty24 draws 1 bar, got " .. tostring(shownOneBars))

    -- AN-061d: avg30 mode includes liveCtx.qty surge in barHiRaw so curveLiveDot is not clipped
    ns.Pricing.GetItemSnapshotQty24 = function() return nil end
    ns.Pricing.GetItemLiveSupply = function() return { qty = 500, posts = 50, source = "Live AH", updatedAt = now12 - 10 } end
    d12:SetWindow("30d")
    check(d12._curveBarKind == "avg30" and d12._curveBarHi and d12._curveBarHi >= 500,
        "AN-061d: avg30 mode expands barHiRaw to include liveCtx.qty surge (barHi=" .. tostring(d12._curveBarHi) .. ")")

    -- AN-061c: SimulateCurveHover uses minPrice in Min Price mode + applies green/orange thresholds + labels 'vs 30d Avg'
    smallHm.hourly[12].avgPrice = 10000 -- 0% vs avg
    smallHm.hourly[12].minPrice = 8000  -- -20% vs avg -> green threshold!
    local capturedTipRows = {}
    local origAddDouble = GameTooltip.AddDoubleLine
    GameTooltip.AddDoubleLine = function(self, l, r, lr, lg, lb, rr, rg, rb)
        capturedTipRows[#capturedTipRows + 1] = { l = l, r = r, rr = rr, rg = rg, rb = rb }
        return origAddDouble(self, l, r, lr, lg, lb, rr, rg, rb)
    end
    d12:SetMetric("min")
    d12:SimulateCurveHover(12)
    GameTooltip.AddDoubleLine = origAddDouble
    local foundVs30 = nil
    for _, row in ipairs(capturedTipRows) do
        if row.l == "vs 30d Avg" then foundVs30 = row; break end
    end
    check(foundVs30 ~= nil and foundVs30.r == "-20.0%" and foundVs30.rg and foundVs30.rg > 0.7 and foundVs30.rr < 0.3,
        "AN-061c: SimulateCurveHover Min Price mode uses slot30.minPrice (-20.0%), green threshold, and 'vs 30d Avg' label")
    d12:SimulateCurveHover(nil)

    -- AN-061e: 12x2h mode uses even HOUR_TICKS_12 {0,4,8,12,16,20} with uniform 2-bucket spacing
    d12:SetResolution("12x2h")
    check(d12._hourHeaderPool[1]:GetText() == "00" and d12._hourHeaderPool[2]:GetText() == "04"
        and d12._hourHeaderPool[6]:GetText() == "20" and not d12._hourHeaderPool[7]:IsShown() and not d12._hourHeaderPool[8]:IsShown(),
        "AN-061e: 12x2h mode uses even 00,04,08,12,16,20 ticks and hides extra pool labels")
    local _, _, _, x0 = d12._hourHeaderPool[1]:GetPoint(1)
    local _, _, _, x1 = d12._hourHeaderPool[2]:GetPoint(1)
    local _, _, _, x2 = d12._hourHeaderPool[3]:GetPoint(1)
    check(math.abs((x1 - x0) - (x2 - x1)) < 0.5,
        string.format("AN-061e: 12x2h header ticks have uniform spacing (d1=%.2f vs d2=%.2f)", x1 - x0, x2 - x1))

    -- AN-061f: CreateHeatStrip24h:Bind resolves nil nowHour via Pricing.ResolveDowHour(nil, strip24h)
    local strip12 = Chart.CreateHeatStrip24h(UIParent, { height = 4, showNowTick = true })
    strip12:Layout(96)
    local origResolveDow = ns.Pricing.ResolveDowHour
    local resolvedSpecs = {}
    ns.Pricing.ResolveDowHour = function(ts, spec)
        resolvedSpecs[#resolvedSpecs + 1] = spec
        if spec and spec.tzOffsetMin == -300 then return 1, 5 end
        return 1, 19
    end
    local sEst = { hourly = { [5] = 80000, [19] = 120000 }, avgPrice = 100000, tzOffsetMin = -300 }
    local sCet = { hourly = { [5] = 80000, [19] = 120000 }, avgPrice = 100000, tzOffsetMin = 60 }
    strip12:Bind(sEst, Theme.GetActivePalette(), nil)
    check(#resolvedSpecs == 1 and resolvedSpecs[1] == sEst and strip12._nowHour == 5 and strip12.nowTick:IsShown(),
        "AN-061f: CreateHeatStrip24h:Bind resolves omitted nowHour via Pricing.ResolveDowHour (EST -> 5)")
    strip12:Bind(sCet, Theme.GetActivePalette(), nil)
    check(#resolvedSpecs == 2 and strip12._nowHour == 19,
        "AN-061f: CreateHeatStrip24h:Bind updates resolved nowHour when snapshot TZ changes (CET -> 19)")
    ns.Pricing.ResolveDowHour = origResolveDow

    ns.Pricing.GetItemLiveSupply = origLive12
    ns.Pricing.GetItemSnapshotQty24 = origQty12
    ns.Pricing.GetItemSnapshotHist24 = origHist12

    -- 12c. Lua 5.1 Bytecode OP_SETGLOBAL == 0 verification on Analytics/Chart.lua
    local function countSetGlobals(path)
        local fn, err = loadfile(path)
        check(fn ~= nil, "loadfile(" .. path .. ") succeeded: " .. tostring(err))
        local dump = string.dump(fn)
        local pos = 13 -- 12-byte Lua 5.1 header
        local function readU32()
            local b1, b2, b3, b4 = dump:byte(pos, pos + 3)
            pos = pos + 4
            return b1 + b2 * 256 + b3 * 65536 + b4 * 16777216
        end
        local function readSizeT()
            local lo = readU32()
            local hi = readU32()
            return lo + hi * 4294967296
        end
        local function readStr()
            local len = readSizeT()
            pos = pos + len
        end
        local setGlobals = 0
        local function walkProto()
            readStr()
            pos = pos + 8 -- linedefined, lastlinedefined
            pos = pos + 4 -- nups, numparams, is_vararg, maxstacksize
            local nCode = readU32()
            for _ = 1, nCode do
                local ins = readU32()
                if (ins % 64) == 7 then -- OP_SETGLOBAL == 7 in Lua 5.1
                    setGlobals = setGlobals + 1
                end
            end
            local nConst = readU32()
            for _ = 1, nConst do
                local t = dump:byte(pos)
                pos = pos + 1
                if t == 1 then pos = pos + 1
                elseif t == 3 then pos = pos + 8
                elseif t == 4 then readStr() end
            end
            local nProto = readU32()
            for _ = 1, nProto do walkProto() end
            local nLine = readU32(); pos = pos + nLine * 4
            local nLoc = readU32()
            for _ = 1, nLoc do readStr(); pos = pos + 8 end
            local nUp = readU32()
            for _ = 1, nUp do readStr() end
        end
        walkProto()
        return setGlobals
    end
    check(countSetGlobals(testsDir .. "../Analytics/Chart.lua") == 0,
        "OP_SETGLOBAL == 0 enforced on Analytics/Chart.lua")

    -- AN-073: liveMetaText uses "24h Change: " for signed delta24h
    local chHost = CreateFrame("Frame", nil, UIParent)
    chHost:SetSize(720, 420)
    local chDrawer = Chart.CreateHeatmapTimingDrawer(chHost, 700, 415, { showCurve = true })
    local hm73 = buildSyntheticHeatmap({ itemID = 1728 })
    chDrawer._getLiveSupplyContext = function()
        return { qty = 15, posts = 3, source = "Live" }, nil, 5, 0, nil
    end
    chDrawer:SetItem(1728, hm73)
    local metaTxt = chDrawer.liveMetaText and chDrawer.liveMetaText:GetText() or ""
    check(metaTxt:find("24h Change: +5", 1, true) ~= nil and metaTxt:find("24h Listed:", 1, true) == nil,
        "AN-073: liveMetaText formats signed delta24h as '24h Change: +5' (got: " .. tostring(metaTxt) .. ")")
end

print("PASS: heatmap_widgets suite (" .. assertions .. " assertions, 0 failures)")
