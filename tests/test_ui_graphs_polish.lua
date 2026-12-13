-- Verification suite for P0 #4 & P1 UI Graphs / Heatmaps / Bloomberg & Brief Polish
local testsDir = (debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./"
local ns, _, hostEnv = dofile(testsDir .. "host_fixture.lua")
local check = hostEnv.check
local addonDir = hostEnv.addonDir

local Chart = ns.Analytics and ns.Analytics.Chart
local Theme = ns.Theme
local Brief = ns.DashboardBrief
local Bloom = ns.DashboardBloomberg
local BloomModel = ns.DashboardBloombergModel
local Store = ns.Analytics and ns.Analytics.Store

check(type(Chart) == "table", "Analytics.Chart loaded")
check(type(Brief) == "table", "DashboardBrief loaded")
check(type(Bloom) == "table", "DashboardBloomberg loaded")

local function stripWoWColors(s)
    if type(s) ~= "string" then return "" end
    return s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
end

local function installGradientRecorder()
    local origCreateColor = _G.CreateColor
    local origCreateFrame = _G.CreateFrame
    local gradCalls = {}

    _G.CreateColor = function(r, g, b, a)
        return { r = r, g = g, b = b, a = a }
    end

    local function wrapRegion(r)
        if type(r) ~= "table" or r._gradWrapped then return r end
        r._gradWrapped = true
        local origSetColorTex = r.SetColorTexture
        r.SetColorTexture = function(self, cr, cg, cb, ca)
            self._lastColorTex = { cr, cg, cb, ca }
            if origSetColorTex then return origSetColorTex(self, cr, cg, cb, ca) end
        end
        r.SetGradient = function(self, orient, c1, c2)
            local base = self._lastColorTex
            local whiteBefore = (type(base) == "table" and base[1] == 1 and base[2] == 1 and base[3] == 1 and base[4] == 1)
            local rec = {
                tex = self,
                orient = orient,
                c1 = c1,
                c2 = c2,
                whiteBefore = whiteBefore,
                base = base,
            }
            self._lastGradient = rec
            gradCalls[#gradCalls + 1] = rec
        end
        return r
    end

    _G.CreateFrame = function(...)
        local f = origCreateFrame(...)
        local origCreateTexture = f.CreateTexture
        f.CreateTexture = function(self, ...)
            return wrapRegion(origCreateTexture(self, ...))
        end
        return f
    end

    return gradCalls, function()
        _G.CreateColor = origCreateColor
        _G.CreateFrame = origCreateFrame
    end
end

---------------------------------------------------------------------------------------------------
-- 1. Assets/apple/line_soft.tga Binary Header & 15% Soft AA Skirt Verification
---------------------------------------------------------------------------------------------------
do
    local f = assert(io.open(addonDir .. "Assets/apple/line_soft.tga", "rb"), "open Assets/apple/line_soft.tga")
    local data = f:read("*a")
    f:close()

    check(#data == 16428, "line_soft.tga exact TGA 2.0 size 16428 bytes (got " .. tostring(#data) .. ")")
    local idLen = data:byte(1)
    local colorMap = data:byte(2)
    local imgType = data:byte(3)
    local w = data:byte(13) + data:byte(14) * 256
    local h = data:byte(15) + data:byte(16) * 256
    local bpp = data:byte(17)
    local desc = data:byte(18)
    check(idLen == 0 and colorMap == 0 and imgType == 2, "line_soft.tga is uncompressed true-color TGA (type=2)")
    check(w == 64 and h == 64 and bpp == 32 and desc == 0x08, "line_soft.tga is 64x64 32-bit BGRA with 8-bit alpha")
    check(data:sub(-18) == "TRUEVISION-XFILE.\0", "line_soft.tga has valid TGA 2.0 footer")

    local function rowPixel(y)
        local off = 18 + (y * 64 + 32) * 4
        return data:byte(off + 1), data:byte(off + 2), data:byte(off + 3), data:byte(off + 4)
    end
    local _, _, _, aTop = rowPixel(0)
    local _, _, _, aBot = rowPixel(63)
    local bMid, gMid, rMid, aMid = rowPixel(32)
    check(aTop == 0 and aBot == 0, "line_soft.tga outer edges taper to alpha 0")
    check(rMid == 255 and gMid == 255 and bMid == 255 and aMid == 255, "line_soft.tga center is pure opaque white")

    local solidRows, partialRows = 0, 0
    for y = 0, 63 do
        local _, _, _, a = rowPixel(y)
        if a == 255 then
            solidRows = solidRows + 1
        elseif a > 0 then
            partialRows = partialRows + 1
        end
    end
    local skirtPerSide = (64 - solidRows) / 2
    local skirtFrac = skirtPerSide / 64
    check(solidRows >= 42, "line_soft.tga solid core >= 65% of height (got " .. tostring(solidRows) .. "/64)")
    check(partialRows >= 12, "line_soft.tga retains smooth anti-aliased skirt rows (got " .. tostring(partialRows) .. ")")
    check(skirtFrac >= 0.12 and skirtFrac <= 0.18,
        string.format("line_soft.tga AA skirt is ~15%% per side instead of 34%% (got %.1f%%)", skirtFrac * 100))
end

---------------------------------------------------------------------------------------------------
-- 2. Fritsch-Carlson Monotone Cubic Subdivision & Overshoot Protection
---------------------------------------------------------------------------------------------------
do
    -- Step jump test: classic Runge/Catmull-Rom overshoot trap
    local stepPts = {
        { x = 0, y = 10 }, { x = 20, y = 10 }, { x = 40, y = 10 },
        { x = 60, y = 90 }, { x = 80, y = 90 }, { x = 100, y = 90 },
    }
    local sub = Chart.SubdivideMonotoneCubic(stepPts, 4, 0, 100)
    check(#sub == 1 + (#stepPts - 1) * 4, "SubdivideMonotoneCubic emits 1 + (n-1)*4 points (got " .. tostring(#sub) .. ")")
    for i = 1, #stepPts do
        local k = 1 + (i - 1) * 4
        check(math.abs(sub[k].x - stepPts[i].x) < 1e-6 and math.abs(sub[k].y - stepPts[i].y) < 1e-6,
            "Monotone cubic interpolates exact knot #" .. i)
    end
    local maxOvershoot = 0
    for i = 1, #stepPts - 1 do
        local loY = math.min(stepPts[i].y, stepPts[i + 1].y)
        local hiY = math.max(stepPts[i].y, stepPts[i + 1].y)
        for s = 0, 4 do
            local pt = sub[1 + (i - 1) * 4 + s]
            if pt.y < loY - 1e-6 then maxOvershoot = math.max(maxOvershoot, loY - pt.y) end
            if pt.y > hiY + 1e-6 then maxOvershoot = math.max(maxOvershoot, pt.y - hiY) end
        end
    end
    check(maxOvershoot == 0, "Zero overshoot across step discontinuity (got " .. tostring(maxOvershoot) .. ")")

    -- Spike oscillation test
    local spikePts = {
        { x = 0, y = 20 }, { x = 25, y = 95 }, { x = 50, y = 15 }, { x = 75, y = 92 }, { x = 100, y = 18 },
    }
    local subSpike = Chart.SubdivideMonotoneCubic(spikePts, 3, 10, 96)
    check(#subSpike == 1 + 4 * 3, "Spike subdivision emits 13 points for 3 steps/seg")
    for _, pt in ipairs(subSpike) do
        check(pt.y >= 15 - 1e-6 and pt.y <= 95 + 1e-6, "Spike curve strictly respects local extrema bounds")
    end

    -- Smooth inflection test: strictly curved (not piecewise linear) on smooth ramp
    local rampPts = {
        { x = 0, y = 10 }, { x = 30, y = 22 }, { x = 60, y = 78 }, { x = 90, y = 90 },
    }
    local subRamp = Chart.SubdivideMonotoneCubic(rampPts, 4, 0, 100)
    -- On segment 1->2 (x=0..30, y=10..22), linear at t=0.5 is 16; monotone cubic pulls toward the rising slope at knot 2
    local midPt = subRamp[3]
    check(midPt.x == 15 and midPt.y >= 10 and midPt.y <= 22 and math.abs(midPt.y - 16) > 0.2,
        "Monotone cubic produces genuine smooth curvature (mid y=" .. tostring(midPt.y) .. ")")
end

---------------------------------------------------------------------------------------------------
-- 3. Exact Threshold Crossing Split (Not Midpoint)
---------------------------------------------------------------------------------------------------
do
    -- Upward asymmetric crossing: (0, 10) -> (100, 90) across y=30 => exact xc = 25 (NOT midpoint 50!)
    local cnt, ax1, ay1, ax2, ay2, aAbove, bx1, by1, bx2, by2, bAbove = Chart.SplitSegmentAtThreshold(0, 10, 100, 90, 30)
    check(cnt == 2, "Asymmetric upward crossing splits into 2 sub-segments")
    check(ax1 == 0 and ay1 == 10 and math.abs(ax2 - 25) < 1e-6 and ay2 == 30 and aAbove == false,
        "First half ends at exact crossing (25, 30) below threshold")
    check(math.abs(bx1 - 25) < 1e-6 and by1 == 30 and bx2 == 100 and by2 == 90 and bAbove == true,
        "Second half starts at exact crossing (25, 30) above threshold")

    -- Downward asymmetric crossing: (10, 80) -> (110, 0) across y=60 => exact xc = 35
    local cnt2, c1x, c1y, c2x, c2y, c1Above, d1x, d1y, d2x, d2y, d2Above = Chart.SplitSegmentAtThreshold(10, 80, 110, 0, 60)
    check(cnt2 == 2 and math.abs(c2x - 35) < 1e-6 and c2y == 60 and c1Above == true and math.abs(d1x - 35) < 1e-6 and d2Above == false,
        "Downward crossing splits at exact xc=35 (above then below)")

    -- Non-crossing
    local cnt3, _, _, _, _, ab3 = Chart.SplitSegmentAtThreshold(0, 40, 100, 70, 30)
    local cnt4, _, _, _, _, ab4 = Chart.SplitSegmentAtThreshold(0, 10, 100, 20, 30)
    check(cnt3 == 1 and ab3 == true and cnt4 == 1 and ab4 == false, "Non-crossing segments stay intact")
end

---------------------------------------------------------------------------------------------------
-- 4. Axis Money Formatting (4,000g / 12k g — Zero 'kg') & Integer X-Axis Strides
---------------------------------------------------------------------------------------------------
do
    local pal = { mode = "dark" }
    local f4k = stripWoWColors(Chart.FormatAxisMoney(40000000, 10000000, pal))
    local f125k = stripWoWColors(Chart.FormatAxisMoney(125000000, 10000000, pal))
    local f25k = stripWoWColors(Chart.FormatAxisMoney(250000000, 10000000, pal))
    local f150k = stripWoWColors(Chart.FormatAxisMoney(1500000000, 100000000, pal))
    local fNeg4k = stripWoWColors(Chart.FormatAxisMoney(-40000000, 10000000, pal))
    check(f4k == "4,000g", "Chart.FormatAxisMoney formats 4000g as '4,000g' (got " .. tostring(f4k) .. ")")
    check(fNeg4k == "-4,000g", "Chart.FormatAxisMoney formats -4000g as '-4,000g' (got " .. tostring(fNeg4k) .. ")")
    check(f125k == "12.5k g", "Chart.FormatAxisMoney formats 12500g as '12.5k g' (got " .. tostring(f125k) .. ")")
    check(f25k == "25k g", "Chart.FormatAxisMoney formats 25000g as '25k g' (got " .. tostring(f25k) .. ")")
    check(f150k == "150k g", "Chart.FormatAxisMoney formats 150000g as '150k g' (got " .. tostring(f150k) .. ")")

    local BH = Bloom._H
    check(type(BH) == "table", "Bloomberg helper table UI._H exposed")
    check(BH.formatAxisCopper(40000000, false) == "4,000g", "Bloomberg formatAxisCopper 4000g == '4,000g'")
    check(BH.formatAxisCopper(125000000, false) == "12.5k g", "Bloomberg formatAxisCopper 12500g == '12.5k g'")
    check(Brief.FormatCopper(40000000, false) == "4,000g", "Brief.FormatCopper 4000g == '4,000g'")
    check(Brief.FormatCopper(125640000, true) == "+12,564g", "Brief.FormatCopper +12564g == '+12,564g'")

    for _, gVal in ipairs({ 1000, 2500, 4000, 9999, 10000, 12500, 50000, 250000, 1500000 }) do
        local c = gVal * 10000
        local a1 = stripWoWColors(Chart.FormatAxisMoney(c, 10000, pal))
        local a2 = BH.formatAxisCopper(c, false)
        local a3 = Brief.FormatCopper(c, false)
        check(not a1:find("kg", 1, true) and not a2:find("kg", 1, true) and not a3:find("kg", 1, true),
            "Zero 'kg' output for " .. tostring(gVal) .. "g (" .. a1 .. " / " .. a2 .. " / " .. a3 .. ")")
    end

    -- Integer stride X-axis labels: final date NEVER skipped across all n & plot widths
    for _, n in ipairs({ 4, 7, 8, 14, 15, 24, 30, 60 }) do
        for _, pw in ipairs({ 240, 420, 640 }) do
            local idxList = Chart.ComputeXAxisIndices(n, pw, 72)
            check(#idxList >= 2 and idxList[1] == 1 and idxList[#idxList] == n,
                string.format("ComputeXAxisIndices(n=%d, pw=%d) keeps first=1 and final=%d", n, pw, n))
            local stride = (#idxList >= 3) and (idxList[2] - idxList[1]) or nil
            for i = 2, #idxList do
                check(idxList[i] == math.floor(idxList[i]) and idxList[i] > idxList[i - 1],
                    "X-axis indices are strictly increasing integers")
                if stride and i < #idxList then
                    check(idxList[i] - idxList[i - 1] == stride,
                        string.format("Interior stride uniform (n=%d, pw=%d, stride=%d)", n, pw, stride))
                end
            end
        end
    end
end

---------------------------------------------------------------------------------------------------
-- 5. Chart.CreateLineChart & Chart.CreateBarChart (White-Base SetGradient, Area Fills, 26px Pad, Zero _grids)
---------------------------------------------------------------------------------------------------
do
    local gradCalls, restoreGrad = installGradientRecorder()
    local host = CreateFrame("Frame", "TestGraphsChartHost", UIParent)
    host:SetSize(560, 240)

    -- 5a. Bar chart double-tint fix
    local barChart = Chart.CreateBarChart(host, 520, 220, { title = "P&L Bars" })
    check(barChart._grids == nil, "BarChart deletes legacy 48 hidden _grids textures")
    check(barChart.plotHeight == 220 - 48 - 26, "BarChart bottom X-axis pad raised to 26px (plotHeight=" .. tostring(barChart.plotHeight) .. ")")

    local barData = {
        { day = "2026-11-01", value = -15000000 },
        { day = "2026-11-02", value = 25000000 },
        { day = "2026-11-03", value = 40000000 },
        { day = "2026-11-04", value = -8000000 },
        { day = "2026-11-05", value = 32000000 },
        { day = "2026-11-06", value = 18000000 },
        { day = "2026-11-07", value = 29000000 },
        { day = "2026-11-08", value = 44000000 },
    }
    barChart:SetData(barData)

    local barGradCount = 0
    for i = 1, #barData do
        local b = barChart._bars[i]
        check(b and b:IsShown() and b._lastGradient ~= nil, "Bar #" .. i .. " rendered with SetGradient")
        if b and b._lastGradient then
            barGradCount = barGradCount + 1
            check(b._lastGradient.orient == "VERTICAL", "Bar #" .. i .. " uses VERTICAL gradient")
            check(b._lastGradient.whiteBefore == true,
                "Bar #" .. i .. " sets SetColorTexture(1,1,1,1) BEFORE SetGradient (fixes double-tint darkening)")
        end
    end
    check(barGradCount == #barData, "All 8 profit/loss bars verified white-base gradient")

    -- Final date Nov 08 never skipped, 10pt X-axis labels
    local shownX = {}
    for _, xl in ipairs(barChart._xAxisLabels or {}) do
        if xl:IsShown() then
            shownX[#shownX + 1] = xl:GetText()
            local _, sz = xl:GetFont()
            check(sz == 10, "BarChart X-axis label uses 10pt font (got " .. tostring(sz) .. ")")
        end
    end
    check(shownX[#shownX] == "Nov 08", "BarChart final date 'Nov 08' is NEVER skipped (got " .. tostring(shownX[#shownX]) .. ")")

    -- 5b. Line chart: monotone cubic, crossing split, pooled vertical area gradient strips, 26px pad, inside-plot hover
    local lineChart = Chart.CreateLineChart(host, 520, 220, { title = "Cumulative P&L" })
    check(lineChart._grids == nil, "LineChart deletes legacy 48 hidden _grids textures")
    check(lineChart.plotHeight == 220 - 48 - 26, "LineChart bottom X-axis pad raised to 26px")

    local linePts = {
        { day = "2026-11-01", value = -12000000 },
        { day = "2026-11-02", value = -5000000 },
        { day = "2026-11-03", value = 18000000 },
        { day = "2026-11-04", value = 40000000 },
        { day = "2026-11-05", value = 22000000 },
        { day = "2026-11-06", value = -4000000 },
        { day = "2026-11-07", value = 15000000 },
        { day = "2026-11-08", value = 36000000 },
    }
    lineChart:SetData({ { name = "Net P&L", colorKey = "blue", points = linePts } })

    local shownLines, shownAreas, shownLineBars = 0, 0, 0
    local posSplitGrad, negSplitGrad, maxStripW, overlapBad = false, false, 0, false
    local prevStripXR = nil
    for _, ln in ipairs(lineChart._lines or {}) do
        if ln:IsShown() then shownLines = shownLines + 1 end
    end
    for _, b in ipairs(lineChart._bars or {}) do
        if b:IsShown() then shownLineBars = shownLineBars + 1 end
    end
    for _, st in ipairs(lineChart._areaStrips or {}) do
        if st:IsShown() then
            shownAreas = shownAreas + 1
            check(st._lastGradient and st._lastGradient.orient == "VERTICAL" and st._lastGradient.whiteBefore == true,
                "Area strip #" .. shownAreas .. " uses white-base VERTICAL SetGradient")
            local w = st:GetWidth() or 0
            if w > maxStripW then maxStripW = w end
            if prevStripXR ~= nil and (st._xL or 0) < prevStripXR then overlapBad = true end
            prevStripXR = st._xR
            local g = st._lastGradient
            if g and g.c1 and g.c2 then
                if (g.c2.a or 0) > (g.c1.a or 0) and (g.c2.g or 0) > (g.c2.r or 0) then posSplitGrad = true end
                if (g.c1.a or 0) > (g.c2.a or 0) and (g.c1.r or 0) > (g.c1.g or 0) then negSplitGrad = true end
            end
        end
    end
    check(shownLines >= (#linePts - 1) * 4,
        "LineChart uses Fritsch-Carlson subdivision (>= 28 segments for 8 pts, got " .. tostring(shownLines) .. ")")
    check(shownAreas >= 48 and maxStripW <= 4 and not overlapBad,
        string.format("LineChart renders >=48 pixel-snapped non-overlapping area strips (got %d, maxW=%d, overlap=%s)",
            shownAreas, maxStripW, tostring(overlapBad)))
    check(shownLineBars == 0, "LineChart renders 0 bars behind curve (got " .. tostring(shownLineBars) .. ")")
    check(posSplitGrad and negSplitGrad,
        "Two-tone LineChart split fill renders green fade toward splitY and red fade away from splitY")

    -- 5c. Sparse Net Worth curve (n=5): high-res contiguous pixel-snapped columns, continuous heights, 0 bars, 0 leaks on redraw
    local nwChart = Chart.CreateLineChart(host, 520, 220, { title = "Net Worth" })
    local sparsePts = {
        { day = "2026-11-01", value = 10000000 },
        { day = "2026-11-02", value = 11800000 },
        { day = "2026-11-03", value = 13400000 },
        { day = "2026-11-04", value = 12600000 },
        { day = "2026-11-05", value = 16200000 },
    }
    nwChart:SetData({ { name = "Net Worth", colorKey = "green", points = sparsePts } })

    local nwShown, nwBars, nwMaxW, nwMaxStepH = 0, 0, 0, 0
    local nwGapBad, nwOverlapBad = false, false
    local nwPrevXR, nwPrevH = nil, nil
    for _, b in ipairs(nwChart._bars or {}) do
        if b:IsShown() then nwBars = nwBars + 1 end
    end
    for _, st in ipairs(nwChart._areaStrips or {}) do
        if st:IsShown() then
            nwShown = nwShown + 1
            local sw = st:GetWidth() or 0
            local sh = st:GetHeight() or 0
            if sw > nwMaxW then nwMaxW = sw end
            if nwPrevXR ~= nil then
                if (st._xL or 0) < nwPrevXR then nwOverlapBad = true end
                if (st._xL or 0) > nwPrevXR then nwGapBad = true end
            end
            if nwPrevH ~= nil then
                local dh = math.abs(sh - nwPrevH)
                if dh > nwMaxStepH then nwMaxStepH = dh end
            end
            nwPrevXR = st._xR
            nwPrevH = sh
        end
    end
    check(nwShown >= 48 and nwMaxW <= 4 and not nwOverlapBad and not nwGapBad,
        string.format("Sparse n=5 Net Worth renders >=48 contiguous pixel-snapped strips with 0px seams/gaps (shown=%d, maxW=%d, gap=%s, overlap=%s)",
            nwShown, nwMaxW, tostring(nwGapBad), tostring(nwOverlapBad)))
    check(nwMaxStepH <= 10, "Sparse n=5 Net Worth area strip heights transition smoothly (maxStepH=" .. tostring(nwMaxStepH) .. ")")
    check(nwBars == 0, "Sparse n=5 Net Worth renders 0 bars (got " .. tostring(nwBars) .. ")")

    -- Zero runtime frame/texture/line allocations on repeated redraws (including changing point counts)
    local allocFrames, allocTex, allocLines = 0, 0, 0
    local origCF5 = _G.CreateFrame
    local origCT5 = nwChart.plot.CreateTexture
    local origCL5 = nwChart.plot.CreateLine
    _G.CreateFrame = function(...) allocFrames = allocFrames + 1; return origCF5(...) end
    nwChart.plot.CreateTexture = function(self, ...) allocTex = allocTex + 1; return origCT5(self, ...) end
    nwChart.plot.CreateLine = function(self, ...) allocLines = allocLines + 1; return origCL5(self, ...) end
    -- Warm 8-point line/hit pool once, then verify repeated redraws allocate 0 regions/frames
    nwChart:SetData({ { name = "Net Worth", colorKey = "green", points = linePts } })
    allocFrames, allocTex, allocLines = 0, 0, 0
    nwChart:SetData({ { name = "Net Worth", colorKey = "green", points = sparsePts } })
    nwChart:SetData({ { name = "Net Worth", colorKey = "green", points = linePts } })
    nwChart:SetData({ { name = "Net Worth", colorKey = "green", points = sparsePts } })
    _G.CreateFrame = origCF5
    nwChart.plot.CreateTexture = origCT5
    nwChart.plot.CreateLine = origCL5
    check(allocFrames == 0 and allocTex == 0 and allocLines == 0,
        string.format("Repeated Chart.CreateLineChart redraws allocate 0 frames/textures/lines (f=%d, t=%d, l=%d)",
            allocFrames, allocTex, allocLines))

    -- Hover pill anchored inside plot (no header collision)
    lineChart._hits[4]:GetScript("OnEnter")(lineChart._hits[4])
    local hp = lineChart._hoverText and lineChart._hoverText._points and lineChart._hoverText._points[1]
    check(lineChart._hoverText:IsShown() and hp and hp[2] == lineChart.plot,
        "LineChart hover readout anchored inside plot area with backdrop pill")
    check(lineChart._hoverBg and lineChart._hoverBg:IsShown(), "LineChart hover backdrop pill shown")
    lineChart._hits[4]:GetScript("OnLeave")(lineChart._hits[4])
    check(not lineChart._hoverBg:IsShown() and not lineChart._hoverText:IsShown(), "LineChart hover clears cleanly on leave")

    restoreGrad()
    check(#gradCalls > 20, "Gradient recorder captured " .. tostring(#gradCalls) .. " white-base SetGradient calls")
end

---------------------------------------------------------------------------------------------------
-- 6. Heatmap Smoothness (C0 Continuous Warm Stops), Cell-Bound Tooltip & Zero 20Hz Polling
---------------------------------------------------------------------------------------------------
do
    -- 6a. HeatmapCellColor continuity sweep across all warm & cool stops (dark + light)
    for _, mode in ipairs({ "dark", "light" }) do
        local pal = { mode = mode }
        local boundaries = { -30, -15, -5, 0, 5, 15, 30 }
        for _, b in ipairs(boundaries) do
            local r1, g1, b1, a1 = Chart.HeatmapCellColor(b - 0.01, "avg", pal)
            local r2, g2, b2, a2 = Chart.HeatmapCellColor(b + 0.01, "avg", pal)
            local maxDiff = math.max(math.abs(r2 - r1), math.abs(g2 - g1), math.abs(b2 - b1), math.abs(a2 - a1))
            check(maxDiff < 0.025,
                string.format("HeatmapCellColor(%s) continuous across %+d%% stop (max delta=%.4f)", mode, b, maxDiff))
        end
    end

    -- 6b. CreateHeatmapTimingDrawer: zero C_Timer.After polling, cell-bound tooltip owner, <50 frames, smooth 24h curve
    local gradCalls, restoreGrad = installGradientRecorder()
    local origAfter = _G.C_Timer and _G.C_Timer.After
    local afterCalls = 0
    _G.C_Timer = _G.C_Timer or {}
    _G.C_Timer.After = function(...)
        afterCalls = afterCalls + 1
    end

    local origCF = _G.CreateFrame
    local drawerFrames = {}
    _G.CreateFrame = function(...)
        local f = origCF(...)
        drawerFrames[#drawerFrames + 1] = f
        return f
    end

    local host = CreateFrame("Frame", "TestHeatmapPolishHost", UIParent)
    host:SetSize(740, 260)
    local drawer = Chart.CreateHeatmapTimingDrawer(host, 720, 240, { now = 1794400000 })
    _G.CreateFrame = origCF

    check(#drawerFrames < 50, "Heatmap timing drawer stays under 50 frames (got " .. tostring(#drawerFrames) .. ")")
    local onUpdateCount = 0
    for _, f in ipairs(drawerFrames) do
        if f.GetScript and f:GetScript("OnUpdate") ~= nil then
            onUpdateCount = onUpdateCount + 1
        end
    end
    check(onUpdateCount == 0, "Heatmap timing drawer has ZERO OnUpdate scripts")
    check(drawer._hoverTrackerAG ~= nil, "Heatmap timing drawer uses zero-idle AnimationGroup hover tracker")
    check(drawer._hoverCellAnchor ~= nil, "Heatmap timing drawer creates pooled _hoverCellAnchor frame")

    local cells, hourly, dayAvg = {}, {}, {}
    for d = 1, 7 do
        cells[d] = {}
        dayAvg[d] = { avgPrice = 100000 + (d - 4) * 2500, deltaPct = (d - 4) * 2.5, count = 144 }
        for h = 0, 23 do
            local delta = ((h - 12) * 3.2) + ((d - 4) * 2.5)
            local avg = math.floor(100000 * (1 + delta / 100))
            cells[d][h] = { avgPrice = avg, medianPrice = avg, minPrice = avg - 1000, deltaPct = delta, count = 6, avgListed = 12 }
        end
    end
    for h = 0, 23 do
        local delta = math.sin((h / 23) * math.pi * 2) * 22
        local avg = math.floor(100000 * (1 + delta / 100))
        hourly[h] = { avgPrice = avg, deltaPct = delta, count = 18 }
    end
    drawer:SetItem(13444, {
        cells = cells,
        hourly = hourly,
        dayAvg = dayAvg,
        overall = { avgPrice = 100000, medianPrice = 100000, totalSamples = 500, daysCovered = 7 },
        bestBuy = { dow = 2, hour = 5, avgPrice = 80000, deltaPct = -20, count = 6 },
        bestSell = { dow = 6, hour = 20, avgPrice = 128000, deltaPct = 28, count = 6 },
    })

    -- Simulate hovering cell (dow=3, hour=14) over gridArea
    drawer.gridArea.GetLeft = function() return 100 end
    drawer.gridArea.GetTop = function() return 300 end
    drawer.gridArea.GetEffectiveScale = function() return 1 end
    local gw = drawer._gridW or 480
    local gh = drawer._gridH or 84
    local origCursor = _G.GetCursorPosition
    _G.GetCursorPosition = function()
        local gx = 100 + (14.5 / 24) * gw
        local gy = 300 - (2.5 / 7) * gh
        return gx, gy
    end

    local tipOwner, tipAnchor
    local origSetOwner = _G.GameTooltip and _G.GameTooltip.SetOwner
    if _G.GameTooltip then
        _G.GameTooltip.SetOwner = function(self, owner, anchor, ox, oy)
            tipOwner = owner
            tipAnchor = anchor
            if origSetOwner then return origSetOwner(self, owner, anchor, ox, oy) end
        end
    end

    drawer.hitOverlay:GetScript("OnEnter")(drawer.hitOverlay)
    check(afterCalls == 0, "Heatmap hover OnEnter schedules ZERO C_Timer.After calls (got " .. tostring(afterCalls) .. ")")
    check(tipOwner == drawer._hoverCellAnchor, "Heatmap tooltip anchors to hovered cell bounds (_hoverCellAnchor), NOT full hitOverlay")
    check(tipAnchor == "ANCHOR_RIGHT" or tipAnchor == "ANCHOR_LEFT", "Heatmap tooltip uses clean side anchor (" .. tostring(tipAnchor) .. ")")
    local ringShown = (drawer.hoverRing.top and drawer.hoverRing.top:IsShown()) or (drawer.hoverRing[1] and drawer.hoverRing[1]:IsShown())
    check(drawer._hoverCellAnchor:IsShown() and ringShown, "Heatmap cell highlight anchor & ring shown on hover")

    drawer.hitOverlay:GetScript("OnLeave")(drawer.hitOverlay)
    check(not drawer._hoverCellAnchor:IsShown() and not drawer.colHighlight:IsShown(), "Heatmap hover clears cleanly on leave")
    check(afterCalls == 0, "Zero C_Timer.After calls across full heatmap hover lifecycle")

    -- Smooth 24h average curve subdivided + pooled area gradient strips
    local subCurveShown, curveAreasShown = 0, 0
    for i = 1, 23 do
        if drawer.curveLines[i] and drawer.curveLines[i]:IsShown() then subCurveShown = subCurveShown + 1 end
    end
    for _, ln in ipairs(drawer._curveSubLines or {}) do
        if ln:IsShown() then subCurveShown = subCurveShown + 1 end
    end
    for _, st in ipairs(drawer._curveAreaStrips or {}) do
        if st:IsShown() then
            curveAreasShown = curveAreasShown + 1
            check(st._lastGradient and st._lastGradient.whiteBefore == true,
                "Heatmap 24h curve area strip uses white-base VERTICAL gradient")
        end
    end
    check(subCurveShown >= 40, "Heatmap 24h curve renders smooth Fritsch-Carlson segments (got " .. tostring(subCurveShown) .. ")")
    check(curveAreasShown >= 20, "Heatmap 24h curve renders pooled vertical area gradient strips (got " .. tostring(curveAreasShown) .. ")")

    if _G.GameTooltip and origSetOwner then _G.GameTooltip.SetOwner = origSetOwner end
    _G.GetCursorPosition = origCursor
    _G.C_Timer.After = origAfter
    restoreGrad()
    check(#gradCalls > 0, "Heatmap 24h gradient calls recorded")
end

---------------------------------------------------------------------------------------------------
-- 7. UI_DashboardBloomberg Polish (Framed glass_r8 MiniButtons, Avg Buy Off Candles, Headlines, xNN, Natural Case)
---------------------------------------------------------------------------------------------------
do
    local gradCalls, restoreGrad = installGradientRecorder()
    local BH = Bloom._H
    local host = CreateFrame("Frame", "TestBloomPolishHost", UIParent)
    host:SetSize(1600, 642)

    -- 7a. Framed glass_r8 H.createMiniButton + 1px tactile press + combat guard + 90ms hover ease
    local clicked = 0
    local btn = BH.createMiniButton(host, "Candles", 56, 20, 10, function() clicked = clicked + 1 end)
    check(btn._framedStyle == "glass_r8", "H.createMiniButton uses framed glass_r8 style")
    check(btn.plate ~= nil or (type(btn._borders) == "table" and #btn._borders == 4),
        "H.createMiniButton renders full framed plate or 4-sided border (not open-sided)")
    check(btn.hoverTex ~= nil and btn._hoverEase ~= nil, "H.createMiniButton has zero-idle hover highlight AnimationGroup")
    check(btn:GetScript("OnUpdate") == nil, "H.createMiniButton has zero OnUpdate")

    btn:GetScript("OnEnter")(btn)
    check(btn._hovered == true and btn.hoverTex:IsShown(), "MiniButton OnEnter shows hoverTex highlight")
    btn:GetScript("OnMouseDown")(btn, "LeftButton")
    local downPt = btn.label._points and btn.label._points[1]
    check(btn._labelDown == true and downPt and downPt[4] == 4 and downPt[5] == -1,
        "MiniButton OnMouseDown applies 1px tactile press shift")
    btn:GetScript("OnMouseUp")(btn, "LeftButton")
    local upPt = btn.label._points and btn.label._points[1]
    check(btn._labelDown == false and upPt and upPt[4] == 3 and upPt[5] == 0,
        "MiniButton OnMouseUp restores label rest offset")
    btn:GetScript("OnLeave")(btn)
    check(btn._hovered == false and not btn.hoverTex:IsShown(), "MiniButton OnLeave hides hover highlight")

    -- Combat lockdown guard on protected button
    local origCombat = _G.InCombatLockdown
    _G.InCombatLockdown = function() return true end
    btn.IsProtected = function() return true end
    BH.setButtonLabelPressed(btn, true)
    check(btn._labelDown == false, "Protected button skips SetPoint shift during InCombatLockdown()")
    _G.InCombatLockdown = origCombat
    btn.IsProtected = nil

    -- 7b. Headline condensation & natural item names
    local longStory = {
        id = "deal:13444",
        category = "deals",
        title = "Major Mana Potion dipped -24.5% below your 4g 20s avg buy (now 3g 17s, 42 listed on AH)",
        detail = "Full market context preserved for tooltip.",
    }
    local shortTitle = BH.formatHeadlineTitle(longStory, 260)
    check(#shortTitle < #longStory.title and shortTitle:find("Major Mana Potion", 1, true) ~= nil,
        "formatHeadlineTitle shortens verbose deal headline cleanly (got '" .. tostring(shortTitle) .. "')")
    check(BH.formatNaturalItemName({ name = "Recipe: Major Mana Potion", shortName = "MAJOR MANA POTION" }) == "Major Mana Potion",
        "formatNaturalItemName strips recipe prefix and preserves natural Title Case (no :upper())")

    -- 7c. Full Bloomberg view render checks (Stage Avg Buy position, profit gradients, line subdivision, Most Active xNN, Rail natural case)
    local BASE_NOW = 1794400000
    local origBuildSnap = BloomModel.BuildSnapshot
    local mockPts = {}
    for i = 1, 8 do
        local v = 35000000 + ((i % 2 == 0) and 8000000 or -6000000) + i * 500000
        mockPts[i] = {
            label = string.format("Nov %02d", i),
            value = v,
            open = v - 1500000,
            close = v + ((i % 2 == 0) and 2000000 or -2000000),
            high = v + 3500000,
            low = v - 3500000,
            volume = 20 + i * 5,
        }
    end
    local mockStock1 = {
        key = "item:13444", kind = "item", itemID = 13444,
        name = "Major Mana Potion", shortName = "MAJOR MANA POTION",
        primaryPrice = 42000000, baseline = 40000000,
        deltaCopper = 2000000, deltaPct = 5.0, vol = 45, activityScore = 24,
        points = mockPts,
    }
    local mockStock2 = {
        key = "item:12360", kind = "item", itemID = 12360,
        name = "Arcanite Bar", shortName = "ARCANITE BAR",
        primaryPrice = 65000000, baseline = 68000000,
        deltaCopper = -3000000, deltaPct = -4.4, vol = 18, activityScore = 11,
        points = mockPts,
    }
    BloomModel.BuildSnapshot = function()
        return {
            econKey = "Normal-Horde", rangeKey = "7d", filterKey = "all",
            allStocks = { mockStock1, mockStock2 },
            stocks = { mockStock1, mockStock2 },
            mostActive = { mockStock1, mockStock2 },
            selectedStock = mockStock1,
            slides = {
                {
                    id = "vol_price", kind = "vol_price", title = "Major Mana Potion",
                    refValue = 40000000, refLabel = "Your Avg Buy",
                    price = 42000000, deltaPct = 5.0, points = mockPts,
                },
                {
                    id = "profit", kind = "profit", title = "Realized AH Profit",
                    points = {
                        { label = "Nov 01", value = -5000000 },
                        { label = "Nov 02", value = 12000000 },
                        { label = "Nov 03", value = 40000000 },
                        { label = "Nov 04", value = 18000000 },
                    },
                },
            },
            headlines = { longStory },
            kpis = {
                todayProfit = 40000000, todaySalesCount = 5,
                netWorth = 125000000, netWorthDeltaPct = 4.2,
                topMover = mockStock1,
            },
            timing = { econKey = "Normal-Horde", freshnessText = "Live", bestSellText = "Sat 20:00", bestBuyText = "Tue 05:00", watchlistCount = 2, trackedCraftsCount = 1 },
        }
    end

    local view = Bloom.Create(host, { getEconKey = function() return "Normal-Horde" end })
    view:Layout(1600, 642)
    view:Refresh(true, BASE_NOW)

    -- Stage Your Avg Buy positioned cleanly ABOVE plot well (off candlesticks!)
    local stg = view._stage
    check(stg.refLabelFs:IsShown(), "Stage refLabelFs ('Your Avg Buy') is shown")
    local refPt = stg.refLabelFs._points and stg.refLabelFs._points[1]
    check(refPt and refPt[1] == "TOPLEFT" and refPt[5] == -16 and stg._lastPadT == 34,
        "Your Avg Buy label sits cleanly above plot well (-16 above padT=34), completely off candlesticks")
    check(stg.refLabelFs:GetText():find("Your Avg Buy", 1, true) ~= nil, "refLabelFs displays 'Your Avg Buy'")

    -- Stage Y-axis uses 4,000g formatting & X-axis keeps final Nov 08
    local stageY1 = stg.yLabels[1]:GetText() or ""
    local stageY3 = stg.yLabels[3]:GetText() or ""
    check(not stageY1:find("kg", 1, true) and not stageY3:find("kg", 1, true),
        "Stage Y-axis labels avoid 'kg' (" .. stageY1 .. " .. " .. stageY3 .. ")")
    local lastStageX = ""
    for i = 1, #stg.xLabels do
        if stg.xLabels[i]:IsShown() then lastStageX = stg.xLabels[i]:GetText() or "" end
    end
    check(lastStageX == "Nov 08", "Stage X-axis final date 'Nov 08' never skipped (got " .. tostring(lastStageX) .. ")")

    -- Stage Line mode: Fritsch-Carlson subdivided curve + area gradient strips
    view:SetChartStyle("line")
    local stgLines, stgAreas = 0, 0
    for _, ln in ipairs(stg.linePool) do if ln:IsShown() then stgLines = stgLines + 1 end end
    for _, ar in ipairs(stg.areaPool) do
        if ar:IsShown() then
            stgAreas = stgAreas + 1
            check(ar._lastGradient and ar._lastGradient.whiteBefore == true, "Stage area strip uses white-base SetGradient")
        end
    end
    check(stgLines >= 28, "Stage Line mode subdivides smoothly with Fritsch-Carlson (got " .. tostring(stgLines) .. " segs)")
    check(stgAreas >= 20, "Stage Line mode renders pooled vertical area gradient strips (got " .. tostring(stgAreas) .. ")")

    -- Stage Profit slide: smooth area gradient in line mode, white-base SetGradient on bars in candles mode
    view:NextSlide(true)
    local profitLineAreas = 0
    for _, ar in ipairs(stg.areaPool) do
        if ar:IsShown() then
            profitLineAreas = profitLineAreas + 1
            check(ar._lastGradient and ar._lastGradient.whiteBefore == true,
                "Stage Profit line-mode area strip uses SetColorTexture(1,1,1,1) before SetGradient")
        end
    end
    check(profitLineAreas >= 20, "Stage Profit line mode renders smooth vertical area gradient strips (got " .. tostring(profitLineAreas) .. ")")
    view:SetChartStyle("candles")
    for i = 1, 4 do
        local b = stg.volPool[i]
        check(b and b:IsShown() and b._lastGradient and b._lastGradient.whiteBefore == true,
            "Stage Profit bar #" .. i .. " uses SetColorTexture(1,1,1,1) before SetGradient")
    end

    -- MOST ACTIVE separates xNN count into dedicated row.countFs
    local actRow1 = view._active.rows[1]
    check(actRow1:IsShown() and actRow1.nameFs:GetText() == "Major Mana Potion",
        "MOST ACTIVE row.nameFs holds clean item name without glued xNN (got '" .. tostring(actRow1.nameFs:GetText()) .. "')")
    check(actRow1.countFs and actRow1.countFs:GetText() == "x24",
        "MOST ACTIVE separates 'x24' into dedicated row.countFs (got '" .. tostring(actRow1.countFs and actRow1.countFs:GetText()) .. "')")

    -- Right Rail removes :upper() and uses natural Title Case + smooth sparklines
    local railTile1 = view._rail.tiles[1]
    check(railTile1:IsShown() and railTile1.nameFs:GetText() == "Major Mana Potion",
        "Right-rail item name uses natural case, NOT :upper() (got '" .. tostring(railTile1.nameFs:GetText()) .. "')")
    local railSegs = 0
    for _, ln in ipairs(railTile1.linePool) do if ln:IsShown() then railSegs = railSegs + 1 end end
    check(railSegs >= 20, "Right-rail sparkline subdivided smoothly (got " .. tostring(railSegs) .. " segs)")

    -- Top Mover lower-third also avoids :upper()
    local topMoverTxt = stg.kpiCells[3].kVal:GetText() or ""
    check(topMoverTxt:find("Major Mana", 1, true) ~= nil and not topMoverTxt:find("MAJOR MANA", 1, true),
        "Lower-third TOP MOVER uses natural case (got '" .. tostring(topMoverTxt) .. "')")

    -- Headlines row shortened, tooltip preserves full title & detail
    local newsRow1 = view._news.rows[1]
    check(newsRow1:IsShown() and #(newsRow1.titleFs:GetText() or "") < #longStory.title,
        "Market Headlines renders condensed scannable headline")
    newsRow1:GetScript("OnEnter")(newsRow1)
    local tipJoined = table.concat((_G.GameTooltip and _G.GameTooltip._lines) or {}, "\n")
    check(tipJoined:find("Full market context preserved", 1, true) ~= nil,
        "Market Headlines tooltip preserves full untruncated story detail")
    newsRow1:GetScript("OnLeave")(newsRow1)

    BloomModel.BuildSnapshot = origBuildSnap
    restoreGrad()
    check(#gradCalls > 0, "Bloomberg gradient calls recorded")
end

---------------------------------------------------------------------------------------------------
-- 8. UI_DashboardBrief Polish (Thousands Commas, Zero-Idle Hover Ease, Horizontal White-Base Gradients)
---------------------------------------------------------------------------------------------------
do
    local gradCalls, restoreGrad = installGradientRecorder()
    local origCF = _G.CreateFrame
    local briefFrames = {}
    _G.CreateFrame = function(...)
        local f = origCF(...)
        briefFrames[#briefFrames + 1] = f
        return f
    end

    local host = CreateFrame("Frame", "TestBriefPolishHost", UIParent)
    host:SetSize(1600, 642)
    local view = Brief.Create(host, {
        getEconKey = function() return "Normal-Horde" end,
        getPlayerName = function() return "Thrall" end,
    })
    _G.CreateFrame = origCF

    local onUpdateCount = 0
    for _, f in ipairs(briefFrames) do
        if f.GetScript and f:GetScript("OnUpdate") ~= nil then
            onUpdateCount = onUpdateCount + 1
        end
    end
    check(onUpdateCount == 0, "DashboardBrief view has ZERO OnUpdate scripts")
    check(view.profitChart._grids == nil and view.wealthChart._grids == nil,
        "DashboardBrief charts inherit deleted _grids textures")
    check(view.alertsPanel.rows[1]._hlEase ~= nil
        and view.salesPanel.rows[1]._hlEase ~= nil
        and view.bestPanel.rows[1]._hlEase ~= nil
        and view.bestPanel.bestSaleStrip._hlEase ~= nil
        and view.kpiBest.clickBtn._hlEase ~= nil,
        "DashboardBrief interactive rows & cards have zero-idle hover ease transitions")

    view:Layout(1600, 642)
    view:Refresh(true, 1794400000)

    -- Hover smoke test on bestSaleStrip & kpiBest
    view.bestPanel.bestSaleStrip:GetScript("OnEnter")(view.bestPanel.bestSaleStrip)
    check(view.bestPanel.bestSaleStrip.hl:IsShown(), "bestSaleStrip OnEnter shows hover highlight")
    view.bestPanel.bestSaleStrip:GetScript("OnLeave")(view.bestPanel.bestSaleStrip)
    check(not view.bestPanel.bestSaleStrip.hl:IsShown(), "bestSaleStrip OnLeave hides hover highlight")

    -- Verify horizontal white-base gradient on wealthBar segments
    local segG = view.kpiWealth.wealthBar and view.kpiWealth.wealthBar.segGold
    check(segG and segG._lastGradient and segG._lastGradient.orient == "HORIZONTAL" and segG._lastGradient.whiteBefore == true,
        "DashboardBrief wealthBar segments use white-base HORIZONTAL SetGradient")

    restoreGrad()
    check(#gradCalls > 0, "Brief gradient calls recorded")
end

---------------------------------------------------------------------------------------------------
-- 9. Non-Finite Hardening: Heatmap NaN/inf curve values + LineChart yMin/yMax/refValue/band/stepSeries
---------------------------------------------------------------------------------------------------
do
    local nan = 0 / 0
    local inf = math.huge

    -- 9a. CreateHeatmapTimingDrawer:_renderCurve handles partial and all-NaN/inf hourly values safely
    local host = CreateFrame("Frame", "TestHeatmapNaNHost", UIParent)
    host:SetSize(740, 260)
    local drawer = Chart.CreateHeatmapTimingDrawer(host, 720, 240, { now = 1794400000 })

    local cells, hourlyPartial, hourlyAllBad, dayAvg = {}, {}, {}, {}
    for d = 1, 7 do
        cells[d] = {}
        dayAvg[d] = { avgPrice = 100000, deltaPct = 0, count = 24 }
        for h = 0, 23 do
            cells[d][h] = { avgPrice = 100000, medianPrice = 100000, minPrice = 95000, deltaPct = 0, count = 4, avgListed = 10 }
        end
    end
    for h = 0, 23 do
        if h == 2 or h == 3 then
            hourlyPartial[h] = { avgPrice = nan, minPrice = nan, avgQty = nan, deltaPct = 0, count = 4 }
        elseif h == 10 then
            hourlyPartial[h] = { avgPrice = inf, minPrice = -inf, avgQty = inf, deltaPct = 0, count = 4 }
        else
            hourlyPartial[h] = { avgPrice = 100000 + h * 1200, minPrice = 95000 + h * 1000, avgQty = 10 + h, deltaPct = 0, count = 4 }
        end
        hourlyAllBad[h] = { avgPrice = (h % 2 == 0) and nan or inf, minPrice = nan, avgQty = -inf, deltaPct = 0, count = 4 }
    end

    local okPartial, errPartial = pcall(function()
        drawer:SetItem(13444, {
            cells = cells,
            hourly = hourlyPartial,
            dayAvg = dayAvg,
            overall = { avgPrice = nan, medianPrice = 100000, totalSamples = 200, daysCovered = 7 },
        })
    end)
    check(okPartial, "Heatmap drawer handles mixed NaN/inf hourly & overall.avgPrice without crashing: " .. tostring(errPartial))
    local shownPartialSegs = 0
    for i = 1, 23 do
        if drawer.curveLines[i] and drawer.curveLines[i]:IsShown() then shownPartialSegs = shownPartialSegs + 1 end
    end
    for _, ln in ipairs(drawer._curveSubLines or {}) do
        if ln:IsShown() then shownPartialSegs = shownPartialSegs + 1 end
    end
    check(shownPartialSegs > 0, "Heatmap drawer still renders valid finite runs around NaN/inf hours (segs=" .. tostring(shownPartialSegs) .. ")")

    local okAllBad, errAllBad = pcall(function()
        drawer:SetItem(13444, {
            cells = cells,
            hourly = hourlyAllBad,
            dayAvg = dayAvg,
            overall = { avgPrice = inf, medianPrice = 100000, totalSamples = 200, daysCovered = 7 },
        })
    end)
    check(okAllBad, "Heatmap drawer handles all-NaN/inf hourly data without crashing: " .. tostring(errAllBad))
    local shownBadSegs, shownBadStrips = 0, 0
    for i = 1, 23 do
        if drawer.curveLines[i] and drawer.curveLines[i]:IsShown() then shownBadSegs = shownBadSegs + 1 end
    end
    for _, ln in ipairs(drawer._curveSubLines or {}) do
        if ln:IsShown() then shownBadSegs = shownBadSegs + 1 end
    end
    for _, st in ipairs(drawer._curveAreaStrips or {}) do
        if st:IsShown() then shownBadStrips = shownBadStrips + 1 end
    end
    check(shownBadSegs == 0 and shownBadStrips == 0,
        "Heatmap drawer renders 0 curve segs and 0 area strips when all hourly values are NaN/inf")

    -- 9b. CreateLineChart degrades non-finite yMin/yMax/fixedStep/refValue/band/stepSeries cleanly
    local _, restoreGrad9 = installGradientRecorder()
    local lcHost = CreateFrame("Frame", "TestLineChartNaNHost", UIParent)
    lcHost:SetSize(460, 220)
    local lc = Chart.CreateLineChart(lcHost, 440, 200, { title = "Non-Finite Hardening" })
    local pts = {
        { label = "D1", value = 100000 },
        { label = "D2", value = 140000 },
        { label = "D3", value = 180000 },
        { label = "D4", value = 220000 },
    }
    local okLine, errLine = pcall(function()
        lc:SetData({ { name = "Price", points = pts } }, {
            yMin = -inf,
            yMax = inf,
            fixedStep = nan,
            refValue = nan,
            band = { upper = { nan, 200000, inf, 240000 }, lower = { 80000, -inf, 120000, nan } },
            stepSeries = { points = { 100000, nan, inf, 190000 } },
        })
    end)
    check(okLine, "CreateLineChart handles non-finite yMin/yMax/fixedStep/refValue/band/stepSeries without crashing: " .. tostring(errLine))

    local yTexts, nonZeroTicks = {}, 0
    for _, yl in ipairs(lc._yAxisLabels or {}) do
        if yl:IsShown() then
            local txt = stripWoWColors(tostring(yl:GetText() or ""))
            yTexts[#yTexts + 1] = txt
            if txt ~= "" and txt ~= "0g" and txt ~= "0c" then
                nonZeroTicks = nonZeroTicks + 1
            end
        end
    end
    check(#yTexts >= 2 and nonZeroTicks >= 1,
        "CreateLineChart with yMax=inf does not collapse Y-axis ticks to 0g (ticks=" .. table.concat(yTexts, ", ") .. ")")

    local redStrips, shownStrips = 0, 0
    for _, st in ipairs(lc._areaStrips or {}) do
        if st:IsShown() then
            shownStrips = shownStrips + 1
            local g = st._lastGradient
            if g and g.c1 and g.c2 and (g.c1.a or 0) > (g.c2.a or 0) and (g.c1.r or 0) > (g.c1.g or 0) then
                redStrips = redStrips + 1
            end
        end
    end
    restoreGrad9()
    check(shownStrips >= 20 and redStrips == 0,
        string.format("CreateLineChart with refValue=NaN does not pin splitY to red (shown=%d, red=%d)", shownStrips, redStrips))
end

---------------------------------------------------------------------------------------------------
-- 10. UI-036: GoblinFinanceCharts Zero-Alloc Curve Pooling, Custom outBuf Auto-Pool & Alias
---------------------------------------------------------------------------------------------------
do
    local GFCharts = ns.GoblinFinanceCharts
    check(type(GFCharts) == "table" and type(GFCharts.SmoothCurvePoints) == "function",
        "UI-036: ns.GoblinFinanceCharts.SmoothCurvePoints is exported")
    check(GFCharts.SubdivideMonotoneCubic == GFCharts.SmoothCurvePoints,
        "UI-036: ns.GoblinFinanceCharts.SubdivideMonotoneCubic aliases SmoothCurvePoints")

    local pts65, pts8, pts2 = {}, {}, { { x = 0, y = -10 }, { x = 10, y = 120 } }
    for i = 1, 65 do pts65[i] = { x = i * 3.0, y = 40 + 30 * math.sin(i * 0.22) } end
    for i = 1, 8 do pts8[i] = { x = i * 10.0, y = 20 + (i % 3) * 25 } end

    -- Explicit (outBuf, outPool) lazy-population and exact point-table reuse across shrink/regrow
    local extOut, extPool = {}, {}
    local r1 = GFCharts.SubdivideMonotoneCubic(pts65, 3, 5, 95, extOut, extPool)
    check(r1 == extOut and #extOut == 1 + 64 * 3,
        "UI-036: Explicit (outBuf, outPool) returns outBuf with 193 subdivided points")
    local savedPt100 = extOut[100]
    check(savedPt100 == extPool[100] and type(savedPt100) == "table",
        "UI-036: outPool[100] lazy-populated and bound to outBuf[100]")
    GFCharts.SubdivideMonotoneCubic(pts8, 3, 5, 95, extOut, extPool)
    check(#extOut == 1 + 7 * 3 and extOut[100] == nil,
        "UI-036: Shrinking trims outBuf cleanly while retaining outPool tables")
    GFCharts.SubdivideMonotoneCubic(pts65, 3, 5, 95, extOut, extPool)
    check(extOut[100] == savedPt100,
        "UI-036: Regrowing reuses exact outPool[100] table with 0 reallocations")

    collectgarbage("collect")
    local mem0 = collectgarbage("count")
    for _ = 1, 200 do
        GFCharts.SubdivideMonotoneCubic(pts65, 3, 5, 95, extOut, extPool)
        GFCharts.SubdivideMonotoneCubic(pts8, 3, 5, 95, extOut, extPool)
        GFCharts.SubdivideMonotoneCubic(pts2, 3, 5, 95, extOut, extPool)
    end
    local memDeltaExp = collectgarbage("count") - mem0
    check(memDeltaExp < 2.0,
        string.format("UI-036: 600x variable-length (outBuf, outPool) calls stay zero-alloc (delta=%.3f KB)", memDeltaExp))

    -- Custom outBuf without outPool auto-pools via weak-key map
    local autoOut = {}
    GFCharts.SmoothCurvePoints(pts65, 3, 5, 95, autoOut)
    local autoPt80 = autoOut[80]
    GFCharts.SmoothCurvePoints(pts8, 3, 5, 95, autoOut)
    GFCharts.SmoothCurvePoints(pts65, 3, 5, 95, autoOut)
    check(autoOut[80] == autoPt80,
        "UI-036: Custom outBuf without outPool reuses auto-pooled point tables after shrink/regrow")

    collectgarbage("collect")
    local mem1 = collectgarbage("count")
    for _ = 1, 200 do
        GFCharts.SmoothCurvePoints(pts65, 3, 5, 95, autoOut)
        GFCharts.SmoothCurvePoints(pts8, 3, 5, 95, autoOut)
    end
    local memDeltaAuto = collectgarbage("count") - mem1
    check(memDeltaAuto < 2.0,
        string.format("UI-036: 400x variable-length auto-pooled outBuf calls stay zero-alloc (delta=%.3f KB)", memDeltaAuto))

    -- Mathematical parity with Analytics.Chart.SubdivideMonotoneCubic
    local refSub = Chart.SubdivideMonotoneCubic(pts8, 4, 0, 100)
    local gfSub = GFCharts.SubdivideMonotoneCubic(pts8, 4, 0, 100, extOut, extPool)
    check(#gfSub == #refSub, "UI-036: GFCharts.SubdivideMonotoneCubic matches Chart.SubdivideMonotoneCubic length")
    for i = 1, #refSub do
        check(math.abs(gfSub[i].x - refSub[i].x) < 1e-6 and math.abs(gfSub[i].y - refSub[i].y) < 1e-6,
            "UI-036: GFCharts.SubdivideMonotoneCubic matches Chart.SubdivideMonotoneCubic at pt #" .. i)
    end
end

print("PASS ui_graphs_polish: " .. tostring(hostEnv.assertions()) .. " assertions, 0 failures")
