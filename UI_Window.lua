-- Real window dimensions; scale remains an independent saved preference.
local _, ns = ...
local Window = {}
ns.Window = Window
local MIN_W, MIN_H, MAX_W, MAX_H = 1320, 730, 3840, 2160
local LARGE_SCREEN_W, LARGE_SCREEN_H = 2200, 1200
local LARGE_MAX_W, LARGE_MAX_H = 2240, 1300
local MIN_OPACITY, MAX_OPACITY, DEFAULT_OPACITY = 5, 100, 100

local function number(value, fallback)
    if issecretvalue and issecretvalue(value) then return fallback end
    value = tonumber(value)
    if not value or value ~= value or value == math.huge or value == -math.huge then return fallback end
    return value
end
local function clamp(value, lo, hi, fallback)
    return math.max(lo, math.min(hi, number(value, fallback)))
end
local function screen()
    return number(UIParent and UIParent.GetWidth and UIParent:GetWidth(), 1920),
        number(UIParent and UIParent.GetHeight and UIParent:GetHeight(), 1080)
end

function Window.IsLargeDisplay(sw, sh)
    if sw == nil or sh == nil then
        local curW, curH = screen()
        sw = sw or curW
        sh = sh or curH
    end
    sw = number(sw, 1920)
    sh = number(sh, 1080)
    return sw >= LARGE_SCREEN_W and sh >= LARGE_SCREEN_H
end

function Window.GetPreferredDefaultSize(baseW, baseH, sw, sh)
    local w = math.floor(clamp(baseW, MIN_W, MAX_W, MIN_W) + 0.5)
    local h = math.floor(clamp(baseH, MIN_H, MAX_H, MIN_H) + 0.5)
    if sw == nil or sh == nil then
        local curW, curH = screen()
        sw = sw or curW
        sh = sh or curH
    end
    sw = number(sw, 1920)
    sh = number(sh, 1080)
    if sw >= LARGE_SCREEN_W and sh >= LARGE_SCREEN_H then
        local capW = math.min(math.floor(sw - 40), LARGE_MAX_W)
        local capH = math.min(math.floor(sh - 40), LARGE_MAX_H)
        w = math.floor(clamp(math.max(w, capW), MIN_W, MAX_W, w) + 0.5)
        h = math.floor(clamp(math.max(h, capH), MIN_H, MAX_H, h) + 0.5)
    end
    return w, h
end

function Window.Attach(panel, grip, heightGrip, opts)
    opts = opts or {}
    local c = { panel = panel, compact = false, applying = false }
    local baseMinWidth = MIN_W
    local minWidthAdj = 0
    local minWidth = MIN_W
    local function recalcMinWidth()
        minWidth = math.ceil(math.max(480, baseMinWidth + minWidthAdj))
        return minWidth
    end
    local defaultW = clamp(opts.defaultW, minWidth, math.max(MAX_W, minWidth), minWidth)
    local defaultH = clamp(opts.defaultH, MIN_H, MAX_H, MIN_H)
    c.pulse = CreateFrame('Frame', nil, panel)
    local function db()
        if opts.getWindowDB then return opts.getWindowDB() end
        if type(MerchantMasterDB) ~= 'table' then return {} end
        if type(MerchantMasterDB.window) ~= 'table' then MerchantMasterDB.window = {} end
        return MerchantMasterDB.window
    end
    function c:Flush()
        local pending = self.pending
        self.pending, self.waiting = false, false
        self.pulse:SetScript('OnUpdate', nil)
        if pending and not self.compact and panel:IsShown() and opts.onLayout then opts.onLayout() end
    end
    function c:Schedule()
        if self.applying or self.compact then return end
        self.pending = true
        if self.waiting then return end
        self.waiting = true
        local elapsed = 0
        self.pulse:SetScript('OnUpdate', function(_, dt)
            elapsed = elapsed + dt
            if elapsed >= 0.05 then self.waiting = false; self:Flush() end
        end)
    end
    function c:SetCompact(compact)
        self.compact = compact
        if compact then self.pending = false; self.waiting = false; self.pulse:SetScript('OnUpdate', nil) end
    end
    function c:GetPreferredDefaultSize()
        return Window.GetPreferredDefaultSize(math.max(minWidth, defaultW), defaultH)
    end
    local function computeZoomBounds(comfortable, scale)
        local sw, sh = screen()
        local useLargeCap = (comfortable == true or opts.comfortableZoom == true)
            and sw >= LARGE_SCREEN_W and sh >= LARGE_SCREEN_H
        local rawW = useLargeCap and math.min((sw - 40) / scale, LARGE_MAX_W) or ((sw - 24) / scale)
        local rawH = useLargeCap and math.min((sh - 40) / scale, LARGE_MAX_H) or ((sh - 24) / scale)
        local zw = math.floor(clamp(rawW, minWidth, math.max(MAX_W, minWidth), minWidth) + 0.5)
        local zh = math.floor(clamp(rawH, MIN_H, MAX_H, MIN_H) + 0.5)
        return zw, zh, useLargeCap, sw, sh
    end
    function c:ApplyFull()
        local saved = db()
        if self._zoomed then
            local preferred = clamp(saved.scale, 0.65, 1.35, 1)
            local zw, zh, useLargeCap, sw, sh = computeZoomBounds(self._zoomedComfortable, preferred)
            local scale = math.max(0.1, math.min(preferred, (sw - 24) / zw, (sh - 24) / zh))
            if scale ~= preferred then
                zw, zh, useLargeCap, sw, sh = computeZoomBounds(self._zoomedComfortable, scale)
            end
            self.applying = true
            panel:SetScale(scale)
            panel:ClearAllPoints()
            if useLargeCap then
                panel:SetPoint('CENTER')
            else
                panel:SetPoint('TOPLEFT', UIParent, 'BOTTOMLEFT', 12 / scale, (sh - 12) / scale)
            end
            panel:SetSize(zw, zh)
            self.applying = false
            if opts.restoreOpacity ~= false and Window.ApplyOpacity and Window.GetSavedOpacity then
                Window.ApplyOpacity(panel, Window.GetSavedOpacity({ getWindowDB = opts.getWindowDB }), false, { getWindowDB = opts.getWindowDB })
            end
            return
        end
        local defW, defH = math.max(minWidth, defaultW + minWidthAdj), defaultH
        if opts.adaptiveLargeDefault == true and saved.width == nil and saved.height == nil then
            defW, defH = self:GetPreferredDefaultSize()
            defW = math.max(minWidth, defW)
        end
        local w = math.floor(clamp(saved.width, minWidth, math.max(MAX_W, minWidth), defW) + 0.5)
        local h = math.floor(clamp(saved.height, MIN_H, MAX_H, defH) + 0.5)
        saved.width, saved.height = w, h
        local sw, sh = screen()
        local preferred = clamp(saved.scale, 0.65, 1.35, 1)
        local scale = math.max(0.1, math.min(preferred, (sw - 24) / w, (sh - 24) / h))
        self.applying = true
        local oldScale = number(panel:GetScale(), scale)
        local left, top = number(panel:GetLeft(), nil), number(panel:GetTop(), nil)
        panel:SetScale(scale)
        if oldScale > 0 and oldScale ~= scale and left and top then
            panel:ClearAllPoints()
            panel:SetPoint('TOPLEFT', UIParent, 'BOTTOMLEFT', left * oldScale / scale, top * oldScale / scale)
        end
        panel:SetSize(w, h)
        self.applying = false
        if opts.restoreOpacity ~= false and Window.ApplyOpacity and Window.GetSavedOpacity then
            Window.ApplyOpacity(panel, Window.GetSavedOpacity({ getWindowDB = opts.getWindowDB }), false, { getWindowDB = opts.getWindowDB })
        end
    end
    function c:GetMinimumWidth()
        return minWidth
    end
    function c:SetMinimumWidth(width)
        local nextBase = math.ceil(math.max(MIN_W, number(width, MIN_W)))
        if nextBase == baseMinWidth then return end
        baseMinWidth = nextBase
        recalcMinWidth()
        if not self.compact then
            local curW = math.floor(number(panel:GetWidth(), 0) + 0.5)
            local savedW = number(db().width, nil)
            if curW < minWidth or savedW == nil or savedW < minWidth then
                self:ApplyFull()
                self:Schedule()
            end
        end
    end
    function c:SetMinWidthAdjustment(delta, skipApply)
        local d = number(delta, 0)
        local nextAdj = math.floor(d + 0.5)
        if nextAdj == minWidthAdj then return minWidth end
        minWidthAdj = nextAdj
        recalcMinWidth()
        if not skipApply and not self.compact then
            local curW = math.floor(number(panel:GetWidth(), 0) + 0.5)
            local savedW = number(db().width, nil)
            if curW < minWidth or savedW == nil or savedW < minWidth then
                self:ApplyFull()
                self:Schedule()
            end
        end
        return minWidth
    end
    function c:IsZoomed()
        return self._zoomed == true
    end
    function c:ToggleZoom(comfortable)
        if self.compact then return false end
        local sw, sh = screen()
        local scale = number(panel:GetScale(), 1)
        if scale <= 0 then scale = 1 end
        if self._zoomed then
            local pre = self._preZoom or {}
            local defW = math.max(minWidth, defaultW)
            local w = math.floor(clamp(pre.width, minWidth, math.max(MAX_W, minWidth), defW) + 0.5)
            local h = math.floor(clamp(pre.height, MIN_H, MAX_H, defaultH) + 0.5)
            self._zoomed = false
            self._zoomedComfortable = nil
            self._preZoom = nil
            db().width, db().height = w, h
            self.applying = true
            panel:ClearAllPoints()
            if pre.left and pre.top then
                panel:SetPoint('TOPLEFT', UIParent, 'BOTTOMLEFT', pre.left, pre.top)
            else
                panel:SetPoint('CENTER')
            end
            panel:SetSize(w, h)
            self.applying = false
            self.pending = true
            self:Flush()
            return false
        end
        local defW = math.max(minWidth, defaultW)
        self._preZoom = {
            width = number(panel:GetWidth(), defW),
            height = number(panel:GetHeight(), defaultH),
            left = number(panel:GetLeft(), nil),
            top = number(panel:GetTop(), nil),
        }
        local zw, zh, useLargeCap = computeZoomBounds(comfortable, scale)
        self._zoomed = true
        self._zoomedComfortable = (comfortable == true)
        self.applying = true
        panel:ClearAllPoints()
        if useLargeCap then
            panel:SetPoint('CENTER')
        else
            panel:SetPoint('TOPLEFT', UIParent, 'BOTTOMLEFT', 12 / scale, (sh - 12) / scale)
        end
        panel:SetSize(zw, zh)
        self.applying = false
        self.pending = true
        self:Flush()
        return true
    end
    local function clampSize(w, h)
        local sw, sh = screen()
        local scale = number(panel:GetScale(), 1)
        if scale <= 0 then scale = 1 end
        local left = math.max(0, number(panel:GetLeft(), 0))
        local top = number(panel:GetTop(), sh / scale)
        local maxW = math.max(minWidth, math.min(math.max(MAX_W, minWidth), (sw - 24) / scale, (sw - 12) / scale - left))
        local maxH = math.max(MIN_H, math.min(MAX_H, (sh - 24) / scale, top - 12 / scale))
        return math.floor(clamp(w, minWidth, maxW, minWidth) + 0.5),
               math.floor(clamp(h, MIN_H, maxH, MIN_H) + 0.5)
    end
    function c:SetSize(w, h)
        if self.compact then return end
        self._zoomed = false
        self._zoomedComfortable = nil
        self._preZoom = nil
        w, h = clampSize(w, h)
        local curW = math.floor(number(panel:GetWidth(), 0) + 0.5)
        local curH = math.floor(number(panel:GetHeight(), 0) + 0.5)
        db().width, db().height = w, h
        if curW == w and curH == h then return end
        self.applying = true
        panel:SetSize(w, h)
        self.applying = false
        self:Schedule()
    end
    panel:HookScript('OnSizeChanged', function(_, w, h)
        if c.applying or c.compact or panel._mmMinimized or panel._mmSuppressResizeLayout then return end
        local defW = math.max(minWidth, defaultW)
        db().width = math.floor(clamp(w, minWidth, math.max(MAX_W, minWidth), defW) + 0.5)
        db().height = math.floor(clamp(h, MIN_H, MAX_H, defaultH) + 0.5)
        c:Schedule()
    end)
    local function bind(handle, heightOnly)
        if not handle then return end
        local function stop(self)
            local wasResizing = (self._resizing == true)
            self._resizing = false
            self:SetScript('OnUpdate', nil)
            c.waiting = false
            c:Flush()
            if wasResizing and opts.positionKey and Window.SavePosition and Window.HasSavedPosition then
                if panel.userMoved or Window.HasSavedPosition(opts.positionKey) then
                    Window.SavePosition(panel, opts.positionKey)
                end
            end
        end
        handle:SetScript('OnMouseDown', function(self, button)
            if c.compact then return end
            if button == 'RightButton' then
                c._zoomed = false; c._preZoom = nil
                local defW = math.max(minWidth, defaultW + minWidthAdj)
                c:SetSize(heightOnly and panel:GetWidth() or defW, defaultH); c:Flush(); return
            end
            if button ~= 'LeftButton' or not GetCursorPosition then return end
            local startX, startY = GetCursorPosition()
            startX, startY = number(startX, nil), number(startY, nil)
            if not startX or not startY then return end
            local defW = math.max(minWidth, defaultW + minWidthAdj)
            local w, h = number(panel:GetWidth(), defW), number(panel:GetHeight(), defaultH)
            local scale = number(panel:GetEffectiveScale(), 1)
            if scale <= 0 then return end
            c._zoomed = false; c._preZoom = nil
            self._resizing = true
            local left, top = number(panel:GetLeft(), nil), number(panel:GetTop(), nil)
            if left and top then
                panel:ClearAllPoints()
                panel:SetPoint('TOPLEFT', UIParent, 'BOTTOMLEFT', left, top)
            end
            panel.userMoved = true
            local lastW, lastH = clampSize(w, h)
            self:SetScript('OnUpdate', function(frame)
                if type(_G.IsMouseButtonDown) == 'function' then
                    local ok, down = pcall(_G.IsMouseButtonDown, 'LeftButton')
                    if ok and down == false then stop(frame); return end
                end
                local x, y = GetCursorPosition()
                x, y = number(x, nil), number(y, nil)
                if not x or not y then return end
                local nw, nh = clampSize(heightOnly and w or w + (x - startX) / scale, h + (startY - y) / scale)
                if nw == lastW and nh == lastH then return end
                lastW, lastH = nw, nh
                c:SetSize(nw, nh)
            end)
        end)
        handle:SetScript('OnMouseUp', stop)
        handle:SetScript('OnHide', stop)
        handle:SetScript('OnEnter', function(self)
            if not GameTooltip then return end
            GameTooltip:SetOwner(self, 'ANCHOR_RIGHT')
            GameTooltip:AddLine(heightOnly and 'Stretch Window Height' or 'Resize Window', 1, 1, 1)
            GameTooltip:AddLine('Drag to resize. Right-click to restore default dimensions.', 0.85, 0.85, 0.88, true)
            if ns.Theme and type(ns.Theme.LiftTooltip) == 'function' then
                pcall(ns.Theme.LiftTooltip, GameTooltip)
            end
            GameTooltip:Show()
        end)
        handle:SetScript('OnLeave', function()
            if GameTooltip_Hide then
                GameTooltip_Hide()
            elseif GameTooltip and GameTooltip.Hide then
                GameTooltip:Hide()
            end
        end)
    end
    bind(grip, false); bind(heightGrip, true)
    panel:HookScript('OnHide', function()
        c.pending, c.waiting = false, false
        c.pulse:SetScript('OnUpdate', nil)
        if grip then grip._resizing = false; grip:SetScript('OnUpdate', nil) end
        if heightGrip then heightGrip._resizing = false; heightGrip:SetScript('OnUpdate', nil) end
    end)
    return c
end

-- Update geometry only: never invoke a row initializer or an economics provider.
function Window.CopyColumns(columns)
    local result = {}
    for i, column in ipairs(columns) do
        result[i] = {}
        for key, value in pairs(column) do result[i][key] = value end
    end
    return result
end

local layoutScratchPref = {}
local layoutScratchBase = {}
local layoutScratchNeeds = {}

function Window.LayoutTable(tbl, width, headerY, deferScrollRefresh)
    local columns = tbl.columns
    if not columns or not tbl.headerBar then return end
    if tbl.scrollBox and tbl.scrollBox.GetWidth then
        local sbW = tbl.scrollBox:GetWidth()
        if type(sbW) == 'number' and sbW > 0 then width = math.min(width, sbW) end
    end
    local nCols = #columns
    local firstCol = columns[1]
    if not tbl.baseWidths
        or #tbl.baseWidths ~= nCols
        or (tbl.baseWidths == tbl._lastBaseWidths and tbl._lastFirstCol ~= nil and tbl._lastFirstCol ~= firstCol) then
        local bw = tbl.baseWidths or {}
        for i = 1, nCols do
            local col = columns[i]
            bw[i] = col and col.width or 0
        end
        for i = nCols + 1, #bw do bw[i] = nil end
        tbl.baseWidths = bw
    end
    local getCurW = ns.Theme and ns.Theme.GetCurrencyColumnWidth
    local hasCurW = type(getCurW) == 'function'
    local tblSec = tbl.currencySection
    local hy = headerY or 0
    local prop = tbl.proportional and true or false
    local cardMode = tbl.cardMode and true or false
    local baseWidths = tbl.baseWidths
    local growWeights = tbl.growWeights
    local colCache = tbl._lastColCache
    local sameCols = (colCache ~= nil and tbl._lastNCols == nCols)
    for i = 1, nCols do
        local col = columns[i]
        local bw = baseWidths[i] or (col and col.width) or 0
        local mw = (col and col.minWidth) or bw
        local gw = (growWeights and growWeights[i]) or (col and col.grow) or bw
        local pw = (col and col.prefWidth) or 0
        if col and col.money and hasCurW then
            local cw = getCurW(col.currencySection or tblSec, col.moneySigned)
            if cw > pw then pw = cw end
        end
        layoutScratchPref[i] = pw
        if sameCols then
            local off = (i - 1) * 5
            local key = (col and col.key) or i
            if colCache[off + 1] ~= key
                or colCache[off + 2] ~= bw
                or colCache[off + 3] ~= mw
                or colCache[off + 4] ~= gw
                or colCache[off + 5] ~= pw then
                sameCols = false
            end
        end
    end
    if not tbl._layoutDirty and sameCols
        and tbl._lastLayoutW == width
        and tbl._lastLayoutHY == hy
        and tbl._lastFirstCol == firstCol
        and tbl._lastProp == prop
        and tbl._lastCardMode == cardMode
        and tbl.layoutRow then
        if tbl.scrollBox then
            tbl.scrollBox:ForEachFrame(tbl.layoutRow)
        elseif tbl.pool then
            for _, r in ipairs(tbl.pool) do if r:IsShown() then tbl.layoutRow(r) end end
        end
        return
    end
    tbl._layoutDirty = nil
    tbl._lastLayoutW = width
    tbl._lastLayoutHY = hy
    tbl._lastFirstCol = firstCol
    tbl._lastBaseWidths = baseWidths
    tbl._lastProp = prop
    tbl._lastCardMode = cardMode
    tbl._lastNCols = nCols
    if not colCache then
        colCache = {}
        tbl._lastColCache = colCache
    end
    local budget, weight, needTotal = 4, 0, 0
    for i = 1, nCols do
        local col = columns[i]
        local bw = baseWidths[i] or (col and col.width) or 0
        local mw = (col and col.minWidth) or bw
        local gw = (growWeights and growWeights[i]) or (col and col.grow) or bw
        local pw = layoutScratchPref[i] or 0
        local key = (col and col.key) or i
        local off = (i - 1) * 5
        colCache[off + 1] = key
        colCache[off + 2] = bw
        colCache[off + 3] = mw
        colCache[off + 4] = gw
        colCache[off + 5] = pw
        local baseW = prop and mw or bw
        layoutScratchBase[i] = baseW
        local need = math.max(0, pw - baseW)
        layoutScratchNeeds[i] = need
        needTotal = needTotal + need
        budget = budget + baseW + 5
        weight = weight + gw
    end
    for i = nCols * 5 + 1, #colCache do colCache[i] = nil end
    local extra = math.max(0, width - budget)
    local pass1Pool = (needTotal > 0 and extra > 0) and math.min(extra, needTotal) or 0
    local remExtra = extra - pass1Pool
    local x, used1, cumNeed, used2, cumGrow = 4, 0, 0, 0, 0
    local hdrList = tbl.headerBtns or tbl.hdrBtns
    for i = 1, nCols do
        local col = columns[i]
        cumNeed = cumNeed + (layoutScratchNeeds[i] or 0)
        local share1 = needTotal > 0 and math.floor(pass1Pool * cumNeed / needTotal) or 0
        local add1 = share1 - used1
        used1 = share1
        if prop then
            local g = (growWeights and growWeights[i]) or col.grow or baseWidths[i]
            cumGrow = cumGrow + g
            local share2 = weight > 0 and math.floor(remExtra * cumGrow / weight) or 0
            col.width = layoutScratchBase[i] + add1 + share2 - used2
            used2 = share2
        else
            col.width = layoutScratchBase[i] + add1 + (i == 1 and remExtra or 0)
        end
        tbl.colX[i] = x
        local header = hdrList and hdrList[i]
        if header then
            header:ClearAllPoints(); header:SetPoint('LEFT', tbl.headerBar, 'LEFT', x + (tbl.professor and 4 or 0), hy)
            header:SetWidth(col.width)
        end
        x = x + col.width + 5
    end
    if tbl.paintTableChrome then tbl.paintTableChrome() end
    tbl._layoutEpoch=(tbl._layoutEpoch or 0)+1
    local function row(r)
        if tbl.cardMode then
            if r.SetWidth and width and width > 0 then r:SetWidth(width) end
            if tbl.layoutCardRow then tbl.layoutCardRow(r, width) end
            r._layoutEpoch = tbl._layoutEpoch
            return
        end
        if not r.cells or r._layoutEpoch==tbl._layoutEpoch then return end
        for i, cell in ipairs(r.cells) do
            if columns[i] then
                cell:ClearAllPoints(); cell:SetPoint('LEFT', r, 'LEFT', tbl.colX[i], 0)
                cell:SetWidth(columns[i].width)
            end
        end
        r._layoutEpoch=tbl._layoutEpoch
    end
    tbl.layoutRow = row
    if tbl.scrollBox then
        if not deferScrollRefresh and tbl.scrollBox.FullUpdate then
            tbl.scrollBox:FullUpdate(ScrollBoxConstants and ScrollBoxConstants.UpdateImmediately)
        end
        tbl.scrollBox:ForEachFrame(row)
    elseif tbl.pool then
        for _, r in ipairs(tbl.pool) do if r:IsShown() then row(r) end end
    end
end

function Window.LayoutAnalytics(analytics, width, height)
    local ui = analytics and analytics.UI
    if not ui then return end
    if type(ui.Layout) == 'function' then
        local contentH = ui.content and ui.content.GetHeight and ui.content:GetHeight()
        ui.Layout(width, (type(contentH) == 'number' and contentH > 0) and contentH or height)
        return
    end
    for _, view in pairs(ui.views or {}) do
        if (view.IsVisible and view:IsVisible()) or (not view.IsVisible and view:IsShown()) then
            local cards = view.kpis or {}
            local cardWidth = #cards > 0 and math.max(1, (width - (#cards - 1) * 6) / #cards) or 0
            for i, card in ipairs(cards) do
                card:SetWidth(cardWidth); card:ClearAllPoints(); card:SetPoint('TOPLEFT', (i - 1) * (cardWidth + 6), -4)
                card.title:SetWidth(math.max(1, cardWidth - 16)); card.value:SetWidth(math.max(1, cardWidth - 16))
            end
            -- Chart's retained points are already evaluated; a redraw uses no ledger queries.
            for _, key in ipairs({ 'profit', 'wealth', 'trend' }) do
                local chart = view[key]
                if chart then
                    local half = view.profit ~= nil
                    local chartWidth = math.max(1, half and (width - 12) / 2 or width)
                    local height = chart:GetHeight()
                    chart:SetWidth(chartWidth)
                    if half and key == 'wealth' then chart:ClearAllPoints(); chart:SetPoint('TOPLEFT', chartWidth + 12, -64) end
                    chart.plotWidth, chart.plotHeight = math.max(1, chartWidth - 94), math.max(1, height - 66)
                    chart.plot:SetSize(chart.plotWidth, chart.plotHeight)
                    chart.title:SetWidth(math.max(1, chartWidth * 0.66)); chart.summary:SetWidth(math.max(1, chartWidth * 0.28))
                    for i = 1, 3 do
                        local fraction = (i - 1) / 2
                        chart.yLabels[i]:ClearAllPoints()
                        chart.yLabels[i]:SetPoint('RIGHT', chart.plot, 'BOTTOMLEFT', -8, chart.plotHeight * fraction)
                        chart.xLabels[i]:ClearAllPoints()
                        chart.xLabels[i]:SetPoint(i == 1 and 'LEFT' or (i == 3 and 'RIGHT' or 'CENTER'), chart.plot, 'BOTTOMLEFT', chart.plotWidth * fraction, -16)
                    end
                    if chart.Layout then
                        chart:Layout(chartWidth, height)
                    else
                        local data = key == 'profit' and chart._lastBars or chart._lastSeries
                        if data and chart.SetData then chart:SetData(data) end
                    end
                end
            end
            for _, tbl in pairs(ui.tables or {}) do
                local rp = tbl.resizeParent
                if rp and ((rp.IsVisible and rp:IsVisible()) or (not rp.IsVisible and rp:IsShown())) and Window.LayoutTable then
                    Window.LayoutTable(tbl, width, 1)
                end
            end
            for _, tbl in pairs(ui.auxTables or {}) do
                local rp = tbl.resizeParent
                if rp and ((rp.IsVisible and rp:IsVisible()) or (not rp.IsVisible and rp:IsShown())) and Window.LayoutTable then
                    Window.LayoutTable(tbl, width, 1)
                end
            end
        end
    end
end

local fallbackPositions = {}
local fallbackModes = {}
Window.VALID_MODES = { snap = true, lock = true, free = true }

local function positionsDB()
    if type(MerchantMasterDB) == 'table' then
        if type(MerchantMasterDB.windowPositions) ~= 'table' then
            MerchantMasterDB.windowPositions = {}
        end
        return MerchantMasterDB.windowPositions
    end
    return fallbackPositions
end

local function modesDB()
    if type(MerchantMasterDB) == 'table' then
        if type(MerchantMasterDB.windowModes) ~= 'table' then
            MerchantMasterDB.windowModes = {}
        end
        return MerchantMasterDB.windowModes
    end
    return fallbackModes
end

function Window.GetMode(key, defaultMode)
    local def = (type(defaultMode) == 'string' and Window.VALID_MODES[defaultMode]) and defaultMode or 'snap'
    if type(key) ~= 'string' or key == '' then return def end
    local mode = modesDB()[key]
    if type(mode) == 'string' and Window.VALID_MODES[mode] then
        return mode
    end
    return def
end

function Window.SetMode(key, mode)
    local norm = (type(mode) == 'string' and Window.VALID_MODES[mode]) and mode or 'snap'
    if type(key) == 'string' and key ~= '' then
        modesDB()[key] = norm
    end
    return norm
end

function Window.CycleMode(key, defaultMode)
    local cur = Window.GetMode(key, defaultMode)
    local nextMode = (cur == 'snap' and 'lock') or (cur == 'lock' and 'free') or 'snap'
    return Window.SetMode(key, nextMode)
end

function Window.ClearMode(key)
    if key == nil then
        local mdb = modesDB()
        for k in pairs(mdb) do mdb[k] = nil end
        if type(MerchantMasterDB) == 'table' then
            MerchantMasterDB.windowModes = {}
        end
        fallbackModes = {}
        return true
    end
    if type(key) == 'string' and key ~= '' then
        modesDB()[key] = nil
        return true
    end
    return false
end

local function isFrameObject(f)
    local t = type(f)
    if t == 'table' then
        if issecrettable and issecrettable(f) then return false end
        return true
    elseif t == 'userdata' then
        if issecretvalue and issecretvalue(f) then return false end
        return true
    end
    return false
end

local function isFrameShownSafe(f)
    if not isFrameObject(f) or type(f.IsShown) ~= 'function' then return false end
    local ok, v = pcall(f.IsShown, f)
    if not ok or (issecretvalue and issecretvalue(v)) then return false end
    return v == true
end

local function isCombatBlocked(frame)
    if not (frame and frame._mmCombatSafeDrag) then return false end
    if type(InCombatLockdown) == 'function' then
        local ok, inCombat = pcall(InCombatLockdown)
        if ok and not (issecretvalue and issecretvalue(inCombat)) and inCombat == true then
            return true
        end
    end
    return false
end

function Window.HasSavedPosition(key)
    if type(key) ~= 'string' or key == '' then return false end
    local rec = positionsDB()[key]
    if type(rec) ~= 'table' then return false end
    local x = number(rec.x, nil)
    local y = number(rec.y, nil)
    return x ~= nil and y ~= nil
end

function Window.ClearSavedPosition(key)
    if key == nil then
        local db = positionsDB()
        for k in pairs(db) do db[k] = nil end
        if type(MerchantMasterDB) == 'table' then
            MerchantMasterDB.windowPositions = {}
        end
        fallbackPositions = {}
        Window.ClearMode(nil)
        return true
    end
    if type(key) == 'string' and key ~= '' then
        positionsDB()[key] = nil
        return true
    end
    return false
end

function Window.ClampToScreen(frame)
    if not isFrameObject(frame) then return false end
    if isCombatBlocked(frame) then return false end
    local left = frame.GetLeft and number(frame:GetLeft(), nil) or nil
    local top = frame.GetTop and number(frame:GetTop(), nil) or nil
    if left == nil or top == nil then return false end
    local sw, sh = screen()
    local scale = frame.GetScale and number(frame:GetScale(), 1) or 1
    if scale <= 0 then scale = 1 end
    local fw = (frame.GetWidth and number(frame:GetWidth(), 0) or 0) * scale
    local fh = (frame.GetHeight and number(frame:GetHeight(), 0) or 0) * scale
    local uiX = left * scale
    local uiY = top * scale
    local clampedX = clamp(uiX, 0, math.max(0, sw - math.min(fw, sw)), uiX)
    local minTop = math.min(math.max(40, fh), sh)
    local clampedY = clamp(uiY, minTop, sh, uiY)
    if math.abs(clampedX - uiX) > 0.5 or math.abs(clampedY - uiY) > 0.5 then
        if frame.ClearAllPoints then frame:ClearAllPoints() end
        if frame.SetPoint then
            frame:SetPoint('TOPLEFT', UIParent, 'BOTTOMLEFT', clampedX / scale, clampedY / scale)
        end
    end
    return true
end

function Window.SavePosition(frame, key)
    if not isFrameObject(frame) or type(key) ~= 'string' or key == '' then return nil end
    local scale = frame.GetScale and number(frame:GetScale(), 1) or 1
    if scale <= 0 then scale = 1 end
    local left = frame.GetLeft and number(frame:GetLeft(), nil) or nil
    local top = frame.GetTop and number(frame:GetTop(), nil) or nil
    local db = positionsDB()
    if left ~= nil and top ~= nil then
        local sw, sh = screen()
        local fw = (frame.GetWidth and number(frame:GetWidth(), 0) or 0) * scale
        local fh = (frame.GetHeight and number(frame:GetHeight(), 0) or 0) * scale
        local uiX = clamp(left * scale, 0, math.max(0, sw - math.min(fw, sw)), left * scale)
        local minTop = math.min(math.max(40, fh), sh)
        local uiY = clamp(top * scale, minTop, sh, top * scale)
        local rec = {
            space = 'uiparent',
            point = 'TOPLEFT',
            relPoint = 'BOTTOMLEFT',
            x = math.floor(uiX * 10 + 0.5) / 10,
            y = math.floor(uiY * 10 + 0.5) / 10,
        }
        db[key] = rec
        frame._mmHasSavedPos = true
        return rec
    end
    if frame.GetPoint then
        local pt, rel, relPt, x, y = frame:GetPoint(1)
        local nx, ny = number(x, nil), number(y, nil)
        if type(pt) == 'string' and (rel == nil or rel == UIParent) and nx ~= nil and ny ~= nil then
            local rec = {
                space = 'point',
                point = pt,
                relPoint = (type(relPt) == 'string' and relPt) or pt,
                x = nx,
                y = ny,
            }
            db[key] = rec
            frame._mmHasSavedPos = true
            return rec
        end
    end
    return nil
end

function Window.RestorePosition(frame, key)
    if not isFrameObject(frame) or type(key) ~= 'string' or key == '' then return false end
    if isCombatBlocked(frame) then return false end
    local rec = positionsDB()[key]
    if type(rec) ~= 'table' then return false end
    local rx = number(rec.x, nil)
    local ry = number(rec.y, nil)
    if rx == nil or ry == nil then return false end
    if frame.SetDontSavePosition then frame:SetDontSavePosition(true) end
    if frame.SetUserPlaced then frame:SetUserPlaced(false) end
    if rec.space == 'uiparent' or (rec.point == 'TOPLEFT' and rec.relPoint == 'BOTTOMLEFT') then
        local sw, sh = screen()
        local scale = frame.GetScale and number(frame:GetScale(), 1) or 1
        if scale <= 0 then scale = 1 end
        local fw = (frame.GetWidth and number(frame:GetWidth(), 0) or 0) * scale
        local fh = (frame.GetHeight and number(frame:GetHeight(), 0) or 0) * scale
        local uiX = clamp(rx, 0, math.max(0, sw - math.min(fw, sw)), 0)
        local minTop = math.min(math.max(40, fh), sh)
        local uiY = clamp(ry, minTop, sh, sh)
        if frame.ClearAllPoints then frame:ClearAllPoints() end
        if frame.SetPoint then
            frame:SetPoint('TOPLEFT', UIParent, 'BOTTOMLEFT', uiX / scale, uiY / scale)
        end
    else
        local pt = (type(rec.point) == 'string' and rec.point) or 'CENTER'
        local relPt = (type(rec.relPoint) == 'string' and rec.relPoint) or pt
        if frame.ClearAllPoints then frame:ClearAllPoints() end
        if frame.SetPoint then
            frame:SetPoint(pt, UIParent, relPt, rx, ry)
        end
    end
    frame._mmHasSavedPos = true
    return true
end

function Window.PlaceBeside(frame, anchorFrame, fallbackPoint, fallbackX, fallbackY, gap)
    if not isFrameObject(frame) then return false end
    if isCombatBlocked(frame) then return false end
    if frame.ClearAllPoints then frame:ClearAllPoints() end
    if isFrameShownSafe(anchorFrame) then
        local gapPx = number(gap, 12)
        local sw, sh = screen()
        local scale = frame.GetScale and number(frame:GetScale(), 1) or 1
        if scale <= 0 then scale = 1 end
        local modalW = (frame.GetWidth and number(frame:GetWidth(), 400) or 400) * scale
        local modalH = (frame.GetHeight and number(frame:GetHeight(), 300) or 300) * scale
        local uiEffScale = number(UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale(), 1)
        if uiEffScale <= 0 then uiEffScale = 1 end
        local anchorEff = anchorFrame.GetEffectiveScale and number(anchorFrame:GetEffectiveScale(), uiEffScale) or uiEffScale
        local anchorScale = anchorEff / uiEffScale
        if anchorScale <= 0 then anchorScale = 1 end
        local rawRight = anchorFrame.GetRight and number(anchorFrame:GetRight(), nil) or nil
        local rawLeft = anchorFrame.GetLeft and number(anchorFrame:GetLeft(), nil) or nil
        local rawTop = anchorFrame.GetTop and number(anchorFrame:GetTop(), nil) or nil
        local anchorRight = rawRight and (rawRight * anchorScale) or nil
        local anchorLeft = rawLeft and (rawLeft * anchorScale) or nil
        local anchorTop = rawTop and (rawTop * anchorScale) or nil
        local fitsRight = (anchorRight == nil) or ((anchorRight + modalW + gapPx) <= sw)
        local fitsLeft = (anchorLeft == nil) or ((anchorLeft - modalW - gapPx) >= 0)
        if fitsRight then
            frame:SetPoint('TOPLEFT', anchorFrame, 'TOPRIGHT', gapPx / scale, 0)
        elseif fitsLeft then
            frame:SetPoint('TOPRIGHT', anchorFrame, 'TOPLEFT', -gapPx / scale, 0)
        else
            local pad = 8
            local spaceRight = sw - (anchorRight or sw)
            local spaceLeft = anchorLeft or 0
            local desiredX
            if spaceRight >= spaceLeft then
                desiredX = (anchorRight or (sw - modalW)) + gapPx
            else
                desiredX = (anchorLeft or 0) - modalW - gapPx
            end
            local maxX = math.max(pad, sw - modalW - pad)
            local targetX = clamp(desiredX, pad, maxX, pad)
            local minTop = math.min(sh - pad, modalH + pad)
            local desiredTop = anchorTop or (sh - pad)
            local targetTop = clamp(desiredTop, minTop, sh - pad, sh - pad)
            frame:SetPoint('TOPLEFT', UIParent, 'BOTTOMLEFT', targetX / scale, targetTop / scale)
        end
        return true
    end
    local fp = (not (issecretvalue and issecretvalue(fallbackPoint)) and type(fallbackPoint) == 'string' and fallbackPoint) or 'CENTER'
    frame:SetPoint(fp, UIParent, fp, number(fallbackX, 0), number(fallbackY, 0))
    return false
end

function Window.ApplyPosition(frame, key, defaultFn)
    if Window.RestorePosition(frame, key) then
        return 'saved'
    end
    if type(defaultFn) == 'function' then
        defaultFn(frame)
    end
    return 'default'
end

function Window.DetachToUIParent(frame)
    if not isFrameObject(frame) then return nil, nil end
    if isCombatBlocked(frame) then return nil, nil end
    local left = frame.GetLeft and number(frame:GetLeft(), nil) or nil
    local top = frame.GetTop and number(frame:GetTop(), nil) or nil
    if left ~= nil and top ~= nil then
        if frame.SetDontSavePosition then frame:SetDontSavePosition(true) end
        if frame.SetUserPlaced then frame:SetUserPlaced(false) end
        if frame.ClearAllPoints then frame:ClearAllPoints() end
        if frame.SetPoint then
            frame:SetPoint('TOPLEFT', UIParent, 'BOTTOMLEFT', left, top)
        end
        return left, top
    end
    return nil, nil
end

function Window.IsDragging(frame)
    return (isFrameObject(frame) and frame._mmDragging == true) and true or false
end

function Window.MakeDragHandle(handle, target, onStop, opts)
    if not isFrameObject(handle) or not isFrameObject(target) then return false end
    local effOpts = type(opts) == 'table' and opts or target._mmDragOpts
    if handle.EnableMouse then handle:EnableMouse(true) end
    if handle.RegisterForDrag then handle:RegisterForDrag('LeftButton') end

    local function stopDrag(callOnStop)
        local wasDragging = (target._mmDragging == true)
        target._mmDragging = false
        if target._mmDragDriver and target._mmDragDriver.SetScript then
            target._mmDragDriver:SetScript('OnUpdate', nil)
        end
        if target._mmDragUsedNative then
            target._mmDragUsedNative = false
            if target.StopMovingOrSizing then target:StopMovingOrSizing() end
        end
        if not wasDragging then return end
        if callOnStop ~= false then
            local stopFn = (type(onStop) == 'function' and onStop) or (effOpts and effOpts.onStop)
            if type(stopFn) == 'function' then stopFn(target) end
        end
    end

    local function startDrag()
        if isCombatBlocked(target) then return end
        local canFn = (effOpts and effOpts.canDrag) or target._mmCanDrag
        if type(canFn) == 'function' and canFn(target) == false then
            return
        end
        local left0 = target.GetLeft and number(target:GetLeft(), nil) or nil
        local top0 = target.GetTop and number(target:GetTop(), nil) or nil
        local onStartFn = (effOpts and effOpts.onDragStart) or target._mmOnDragStart
        if type(onStartFn) == 'function' then
            onStartFn(target)
        end

        local curFn = _G and _G.GetCursorPosition
        local cx0, cy0 = nil, nil
        if type(curFn) == 'function' then
            cx0, cy0 = curFn()
            cx0 = number(cx0, nil)
            cy0 = number(cy0, nil)
        end

        if cx0 ~= nil and cy0 ~= nil and left0 ~= nil and top0 ~= nil
            and type(target.ClearAllPoints) == 'function' and type(target.SetPoint) == 'function' then
            local effScale = target.GetEffectiveScale and number(target:GetEffectiveScale(), nil) or nil
            if not effScale or effScale <= 0 then
                effScale = target.GetScale and number(target:GetScale(), 1) or 1
            end
            if not effScale or effScale <= 0 then effScale = 1 end
            local scale = target.GetScale and number(target:GetScale(), 1) or 1
            if not scale or scale <= 0 then scale = 1 end

            if target.SetDontSavePosition then target:SetDontSavePosition(true) end
            if target.SetUserPlaced then target:SetUserPlaced(false) end
            -- Pin exact current screen corner BEFORE moving so delta tracking starts at (0, 0).
            target:ClearAllPoints()
            target:SetPoint('TOPLEFT', UIParent, 'BOTTOMLEFT', left0, top0)

            local isClamped = (not target.IsClampedToScreen) or (target:IsClampedToScreen() ~= false)
            local sw, sh = screen()
            local invEffScale = 1 / effScale
            local invScale = 1 / scale
            local curW = (target.GetWidth and number(target:GetWidth(), 0) or 0) * scale
            local curH = (target.GetHeight and number(target:GetHeight(), 0) or 0) * scale
            local hiX = math.max(math.max(0, sw - math.min(curW, sw)), left0 * scale)
            local minX = math.min(0, left0 * scale)
            local minY = math.min(math.min(math.max(40, curH), sh), top0 * scale)
            local hiY = math.max(sh, top0 * scale)
            local lastCx, lastCy = cx0, cy0
            local lastL, lastT = left0, top0

            if not target._mmDragDriver and type(_G.CreateFrame) == 'function' then
                target._mmDragDriver = _G.CreateFrame('Frame', nil, target)
            end
            target._mmDragging = true
            target._mmDragUsedNative = false

            if target._mmDragDriver and target._mmDragDriver.SetScript then
                target._mmDragDriver:SetScript('OnUpdate', function()
                    if not target._mmDragging or isCombatBlocked(target) then
                        stopDrag(target._mmDragging)
                        return
                    end
                    if target.IsShown and not target:IsShown() then
                        stopDrag(false)
                        return
                    end
                    if _G and type(_G.IsMouseButtonDown) == 'function' then
                        local okBtn, down = pcall(_G.IsMouseButtonDown, 'LeftButton')
                        if okBtn and not (issecretvalue and issecretvalue(down)) and down == false then
                            stopDrag(true)
                            return
                        end
                    end
                    local cur = _G and _G.GetCursorPosition
                    if type(cur) ~= 'function' then return end
                    local cx, cy = cur()
                    cx, cy = number(cx, nil), number(cy, nil)
                    if cx == nil or cy == nil or (cx == lastCx and cy == lastCy) then return end
                    lastCx, lastCy = cx, cy
                    local rawL = left0 + (cx - cx0) * invEffScale
                    local rawT = top0 + (cy - cy0) * invEffScale
                    if isClamped then
                        local uiX = clamp(rawL * scale, minX, hiX, rawL * scale)
                        local uiY = clamp(rawT * scale, minY, hiY, rawT * scale)
                        rawL = uiX * invScale
                        rawT = uiY * invScale
                    end
                    if rawL == lastL and rawT == lastT then return end
                    lastL, lastT = rawL, rawT
                    target:SetPoint('TOPLEFT', UIParent, 'BOTTOMLEFT', rawL, rawT)
                end)
            end
            return
        end

        target._mmDragging = true
        target._mmDragUsedNative = true
        if target.StartMoving then target:StartMoving() end
    end

    if handle.SetScript then
        handle:SetScript('OnDragStart', startDrag)
        handle:SetScript('OnDragStop', function()
            stopDrag(true)
        end)
    end
    if not handle._mmDragHideHooked and type(handle.HookScript) == 'function' then
        handle._mmDragHideHooked = true
        handle:HookScript('OnHide', function()
            stopDrag(false)
        end)
    end
    if target ~= handle and not target._mmDragHideHooked and type(target.HookScript) == 'function' then
        target._mmDragHideHooked = true
        target:HookScript('OnHide', function()
            stopDrag(false)
        end)
    end
    return true
end

---------------------------------------------------------------------------------------------------
-- Window Opacity Persistence & Popover Slider Control (5% - 100%)
---------------------------------------------------------------------------------------------------
local OPACITY_PRESETS = { 25, 50, 100 }

local function clampOpacity(pct)
    return math.floor(clamp(pct, MIN_OPACITY, MAX_OPACITY, DEFAULT_OPACITY) + 0.5)
end

local function readOpacityDB(opts, createIfMissing)
    if type(opts) == 'table' and type(opts.getWindowDB) == 'function' then
        local wdb = opts.getWindowDB()
        if type(wdb) == 'table' then return wdb end
    end
    if type(MerchantMasterDB) == 'table' then
        if type(MerchantMasterDB.window) ~= 'table' then
            if not createIfMissing then return nil end
            MerchantMasterDB.window = {}
        end
        return MerchantMasterDB.window
    end
    return nil
end

local function inCombatSafe()
    if type(InCombatLockdown) == 'function' then
        local ok, inCombat = pcall(InCombatLockdown)
        if ok and not (issecretvalue and issecretvalue(inCombat)) and inCombat == true then
            return true
        end
    end
    return false
end

function Window.GetSavedOpacity(opts)
    local wdb = readOpacityDB(opts, false)
    if type(wdb) ~= 'table' or wdb.opacity == nil then
        return DEFAULT_OPACITY
    end
    return clampOpacity(wdb.opacity)
end

function Window.ApplyOpacity(panel, pct, persist, opts)
    if pct == nil then
        pct = Window.GetSavedOpacity(opts)
    end
    local clamped = clampOpacity(pct)
    if persist ~= false then
        local wdb = readOpacityDB(opts, true)
        if type(wdb) == 'table' then
            wdb.opacity = clamped
        end
    end
    if isFrameObject(panel) then
        panel._mmOpacityPct = clamped
        if type(panel.SetAlpha) == 'function' then
            panel:SetAlpha(clamped / 100)
        end
    end
    return clamped
end

function Window.CreateOpacityControl(panel, anchorBtn, opts)
    opts = type(opts) == 'table' and opts or {}
    if isFrameObject(panel) and panel._mmOpacityControl then
        local existing = panel._mmOpacityControl
        existing._opts = opts
        if anchorBtn ~= nil then
            existing:SetAnchor(anchorBtn)
        end
        existing:SyncTheme()
        existing:RefreshValue()
        return existing
    end

    local T = ns.Theme
    local ctrl = {
        panel = panel,
        anchorBtn = anchorBtn,
        _opts = opts,
        _value = Window.GetSavedOpacity(opts),
        _syncing = false,
        presets = {},
        presetByPct = {},
    }

    local function applyStrataAndLevel(frame, strata, level)
        if not isFrameObject(frame) then return end
        if frame.SetFrameStrata then frame:SetFrameStrata(strata) end
        if frame.SetFixedFrameStrata then frame:SetFixedFrameStrata(true) end
        if frame.SetFrameLevel then frame:SetFrameLevel(level) end
        if frame.SetFixedFrameLevel then frame:SetFixedFrameLevel(true) end
    end

    local catcher = CreateFrame('Button', nil, UIParent)
    if catcher.SetAllPoints then catcher:SetAllPoints(UIParent) end
    applyStrataAndLevel(catcher, 'FULLSCREEN_DIALOG', 1)
    if catcher.RegisterForClicks then catcher:RegisterForClicks('AnyUp') end
    catcher:Hide()
    ctrl.catcher = catcher

    local popW, popH = 216, 108
    local trackW = popW - 24
    local popover = CreateFrame('Frame', opts.name, UIParent)
    popover:SetSize(popW, popH)
    applyStrataAndLevel(popover, 'FULLSCREEN_DIALOG', 50)
    if popover.SetClampedToScreen then popover:SetClampedToScreen(true) end
    if popover.EnableMouse then popover:EnableMouse(true) end
    if popover.EnableMouseWheel then popover:EnableMouseWheel(true) end
    if popover.SetIgnoreParentAlpha then popover:SetIgnoreParentAlpha(true) end
    if popover.SetAlpha then popover:SetAlpha(1) end
    popover:Hide()
    popover._mmOwnedFrame = true
    ctrl.popover = popover

    if T and type(T.NineApple) == 'function' then
        popover.surface = T.NineApple(popover, 'glass_r12', 'cardBg', 'borderStrong', { cornerSize = 10, noRegister = true })
    else
        local bg = popover:CreateTexture(nil, 'BACKGROUND')
        bg:SetAllPoints(popover)
        bg:SetColorTexture(0.08, 0.08, 0.10, 0.96)
        popover._fallbackBg = bg
    end

    local readoutFs = popover:CreateFontString(nil, 'OVERLAY', 'GameFontHighlightSmall')
    readoutFs:SetPoint('TOPLEFT', popover, 'TOPLEFT', 12, -11)
    if readoutFs.SetJustifyH then readoutFs:SetJustifyH('LEFT') end
    if readoutFs.SetWordWrap then readoutFs:SetWordWrap(false) end
    if T and type(T.ApplyFont) == 'function' then
        T.ApplyFont(readoutFs, 12, 'semibold')
    end
    ctrl.readoutFs = readoutFs

    local rangeFs = popover:CreateFontString(nil, 'OVERLAY', 'GameFontHighlightSmall')
    rangeFs:SetPoint('TOPRIGHT', popover, 'TOPRIGHT', -12, -12)
    if rangeFs.SetJustifyH then rangeFs:SetJustifyH('RIGHT') end
    if rangeFs.SetWordWrap then rangeFs:SetWordWrap(false) end
    if T and type(T.ApplyFont) == 'function' then
        T.ApplyFont(rangeFs, 10, 'regular')
    end
    rangeFs:SetText('5% - 100%')
    ctrl.rangeFs = rangeFs

    local slider = CreateFrame('Slider', nil, popover)
    slider:SetSize(trackW, 20)
    slider:SetPoint('TOPLEFT', popover, 'TOPLEFT', 12, -35)
    applyStrataAndLevel(slider, 'FULLSCREEN_DIALOG', 55)
    if slider.SetHitRectInsets then slider:SetHitRectInsets(0, 0, -6, -6) end
    if slider.SetOrientation then slider:SetOrientation('HORIZONTAL') end
    if slider.SetMinMaxValues then slider:SetMinMaxValues(MIN_OPACITY, MAX_OPACITY) end
    if slider.SetValueStep then slider:SetValueStep(1) end
    if slider.SetObeyStepOnDrag then slider:SetObeyStepOnDrag(true) end
    if slider.EnableMouse then slider:EnableMouse(true) end
    if slider.EnableMouseWheel then slider:EnableMouseWheel(true) end
    ctrl.slider = slider

    local trackBg = slider:CreateTexture(nil, 'ARTWORK', nil, 0)
    trackBg:SetSize(trackW, 4)
    trackBg:SetPoint('LEFT', slider, 'LEFT', 0, 0)
    trackBg:SetPoint('RIGHT', slider, 'RIGHT', 0, 0)
    ctrl.trackBg = trackBg

    local trackFill = slider:CreateTexture(nil, 'ARTWORK', nil, 1)
    trackFill:SetSize(trackW, 4)
    trackFill:SetPoint('LEFT', trackBg, 'LEFT', 0, 0)
    ctrl.trackFill = trackFill

    local thumbTex = slider:CreateTexture(nil, 'OVERLAY', nil, 2)
    thumbTex:SetSize(14, 14)
    if T and T.ASSETS and T.ASSETS.circle_fill and thumbTex.SetTexture then
        thumbTex:SetTexture(T.ASSETS.circle_fill)
    elseif thumbTex.SetColorTexture then
        thumbTex:SetColorTexture(1, 1, 1, 1)
    end
    if slider.SetThumbTexture then
        slider:SetThumbTexture(thumbTex)
    end
    ctrl.thumbTex = thumbTex

    local thumbRing = slider:CreateTexture(nil, 'OVERLAY', nil, 1)
    thumbRing:SetSize(16, 16)
    thumbRing:SetPoint('CENTER', thumbTex, 'CENTER', 0, 0)
    if T and T.ASSETS and T.ASSETS.circle_fill and thumbRing.SetTexture then
        thumbRing:SetTexture(T.ASSETS.circle_fill)
    elseif thumbRing.SetColorTexture then
        thumbRing:SetColorTexture(0, 0, 0, 0.35)
    end
    ctrl.thumbRing = thumbRing

    local function getPalette()
        local pal = (T and T.GetActivePalette and T.GetActivePalette())
            or (T and T.GetPalette and T.GetPalette())
            or (T and T.PALETTE)
            or {}
        local isCustom = (T and T.IsCustomSkin and T.IsCustomSkin()) and true or false
        local isLight = (not isCustom) and ((T and T.GetMode and T.GetMode() == 'light') or pal.mode == 'light')
        return pal, isCustom, isLight
    end

    local function paintPresetButton(btn)
        local pal, isCustom, isLight = getPalette()
        local active = (btn.pct == ctrl._value)
        local hovered = (btn._hovered == true)
        local accent = isCustom and (pal.gold or { 0.82, 0.64, 0.24, 1 }) or (pal.accentBlue or { 0.20, 0.56, 0.96, 1 })
        local fill, stroke, txt
        if active then
            if isCustom then
                fill = { accent[1] * 0.34, accent[2] * 0.28, accent[3] * 0.16, 0.96 }
                stroke = { accent[1], accent[2], accent[3], 0.95 }
                txt = { 1, 0.96, 0.84, 1 }
            elseif isLight then
                fill = { accent[1], accent[2], accent[3], 0.18 }
                stroke = { accent[1], accent[2], accent[3], 0.85 }
                txt = { accent[1] * 0.72, accent[2] * 0.72, accent[3] * 0.85, 1 }
            else
                fill = { accent[1], accent[2], accent[3], 0.28 }
                stroke = { accent[1], accent[2], accent[3], 0.92 }
                txt = { 1, 1, 1, 1 }
            end
        else
            local baseFill = isCustom and (pal.toolbarBg or pal.cardAltBg or { 0.12, 0.08, 0.08, 0.92 })
                or (pal.pillTrack or pal.toolbarBg or { 0.14, 0.15, 0.18, 0.86 })
            local baseStroke = isCustom and (pal.frameBorder or pal.borderStrong or { 0.68, 0.50, 0.20, 0.72 })
                or (pal.borderStrong or pal.border or { 0.35, 0.38, 0.44, 0.55 })
            if hovered then
                local bump = isLight and -0.05 or 0.07
                fill = {
                    clamp((baseFill[1] or 0.14) + bump, 0, 1, 0.18),
                    clamp((baseFill[2] or 0.14) + bump, 0, 1, 0.18),
                    clamp((baseFill[3] or 0.16) + bump, 0, 1, 0.20),
                    math.max(baseFill[4] or 0.88, 0.88),
                }
                stroke = { accent[1], accent[2], accent[3], 0.82 }
                txt = pal.text or { 0.95, 0.95, 0.97, 1 }
            else
                fill = { baseFill[1] or 0.14, baseFill[2] or 0.14, baseFill[3] or 0.16, baseFill[4] or 0.86 }
                stroke = { baseStroke[1] or 0.4, baseStroke[2] or 0.4, baseStroke[3] or 0.45, baseStroke[4] or 0.65 }
                txt = pal.textSecondary or pal.text or { 0.82, 0.84, 0.88, 1 }
            end
        end
        if btn.surface and btn.surface.SetFill and btn.surface.SetStroke then
            btn.surface:SetFill(fill[1], fill[2], fill[3], fill[4] or 0.92)
            btn.surface:SetStroke(stroke[1], stroke[2], stroke[3], stroke[4] or 0.80)
        elseif btn._fallbackBg and btn._fallbackBg.SetColorTexture then
            btn._fallbackBg:SetColorTexture(fill[1], fill[2], fill[3], fill[4] or 0.92)
        end
        if btn.labelFs and btn.labelFs.SetTextColor then
            btn.labelFs:SetTextColor(txt[1], txt[2], txt[3], txt[4] or 1)
        end
    end

    local function syncVisuals(pct, fromSlider)
        ctrl._value = pct
        readoutFs:SetText('Opacity: ' .. tostring(pct) .. '%')
        local frac = (pct - MIN_OPACITY) / (MAX_OPACITY - MIN_OPACITY)
        local fillW = math.max(2, math.floor(trackW * frac + 0.5))
        trackFill:SetWidth(fillW)
        local curSliderVal = slider.GetValue and tonumber(slider:GetValue()) or nil
        if slider.SetValue and ((not fromSlider) or curSliderVal == nil or math.abs(curSliderVal - pct) > 0.5) then
            ctrl._syncing = true
            slider:SetValue(pct)
            ctrl._syncing = false
        end
        for i = 1, #ctrl.presets do
            paintPresetButton(ctrl.presets[i])
        end
    end

    local pillW, pillH, pillGap = 60, 24, 6
    for i = 1, #OPACITY_PRESETS do
        local presetPct = OPACITY_PRESETS[i]
        local btn = CreateFrame('Button', nil, popover)
        btn:SetSize(pillW, pillH)
        btn:SetPoint('TOPLEFT', popover, 'TOPLEFT', 12 + (i - 1) * (pillW + pillGap), -70)
        applyStrataAndLevel(btn, 'FULLSCREEN_DIALOG', 55)
        if btn.SetPushedTextOffset then btn:SetPushedTextOffset(0, 0) end
        btn.pct = presetPct
        if T and type(T.NineApple) == 'function' then
            btn.surface = T.NineApple(btn, 'glass_r8', 'pillTrack', 'borderStrong', { cornerSize = 6, noSpecular = true, noRegister = true })
        else
            local pbg = btn:CreateTexture(nil, 'BACKGROUND')
            pbg:SetAllPoints(btn)
            btn._fallbackBg = pbg
        end
        local lfs = btn:CreateFontString(nil, 'OVERLAY', 'GameFontHighlightSmall')
        lfs:SetPoint('CENTER', btn, 'CENTER', 0, 0)
        if lfs.SetJustifyH then lfs:SetJustifyH('CENTER') end
        if lfs.SetWordWrap then lfs:SetWordWrap(false) end
        if T and type(T.ApplyFont) == 'function' then
            T.ApplyFont(lfs, 11, 'semibold')
        end
        lfs:SetText(tostring(presetPct) .. '%')
        btn.labelFs = lfs
        btn:SetScript('OnClick', function()
            ctrl:SetOpacity(presetPct, true)
        end)
        btn:SetScript('OnEnter', function(self)
            self._hovered = true
            paintPresetButton(self)
        end)
        btn:SetScript('OnLeave', function(self)
            self._hovered = false
            paintPresetButton(self)
        end)
        ctrl.presets[i] = btn
        ctrl.presetByPct[presetPct] = btn
    end

    local function positionPopover()
        popover:ClearAllPoints()
        local anchor = ctrl.anchorBtn
        if isFrameObject(anchor) then
            local flipUp = false
            if type(anchor.GetBottom) == 'function' then
                local okB, rawB = pcall(anchor.GetBottom, anchor)
                local anchorBottom = okB and number(rawB, nil) or nil
                if anchorBottom ~= nil then
                    local scale = (anchor.GetEffectiveScale and number(anchor:GetEffectiveScale(), nil))
                        or (anchor.GetScale and number(anchor:GetScale(), 1)) or 1
                    local uiScale = (UIParent and UIParent.GetEffectiveScale and number(UIParent:GetEffectiveScale(), 1)) or 1
                    if scale <= 0 then scale = 1 end
                    if uiScale <= 0 then uiScale = 1 end
                    local relScale = scale / uiScale
                    if (anchorBottom * relScale - popH - 10) < 8 then
                        flipUp = true
                    end
                end
            end
            popover._flippedUp = flipUp
            if flipUp then
                popover:SetPoint('BOTTOMRIGHT', anchor, 'TOPRIGHT', 0, 6)
            else
                popover:SetPoint('TOPRIGHT', anchor, 'BOTTOMRIGHT', 0, -6)
            end
        elseif isFrameObject(panel) then
            popover._flippedUp = false
            popover:SetPoint('TOPRIGHT', panel, 'TOPRIGHT', -12, -56)
        else
            popover._flippedUp = false
            popover:SetPoint('CENTER', UIParent, 'CENTER', 0, 0)
        end
    end

    function ctrl:GetOpacity()
        return clampOpacity(self._value)
    end

    function ctrl:SetOpacity(pct, persist, fromSlider)
        local applied = Window.ApplyOpacity(panel, pct, persist ~= false, self._opts)
        syncVisuals(applied, fromSlider)
        if self._opts and type(self._opts.onChange) == 'function' then
            self._opts.onChange(applied)
        end
        return applied
    end

    function ctrl:RefreshValue()
        local saved = Window.GetSavedOpacity(self._opts)
        local applied = Window.ApplyOpacity(panel, saved, false, self._opts)
        syncVisuals(applied)
        return applied
    end

    function ctrl:SyncTheme()
        local pal, isCustom, isLight = getPalette()
        if popover.surface and popover.surface.SetFill and popover.surface.SetStroke then
            if isCustom then
                local bg = pal.cardBg or pal.toolbarBg or { 0.11, 0.07, 0.08, 0.97 }
                local fb = pal.frameBorder or pal.borderStrong or { 0.78, 0.56, 0.20, 0.90 }
                popover.surface:SetFill(bg[1], bg[2], bg[3], 0.97)
                popover.surface:SetStroke(fb[1], fb[2], fb[3], 0.92)
            else
                local bg = pal.cardBg or pal.toolbarBg or (isLight and { 0.96, 0.97, 0.99, 0.97 } or { 0.10, 0.11, 0.14, 0.96 })
                local bd = pal.borderStrong or pal.border or (isLight and { 0.68, 0.72, 0.78, 0.85 } or { 0.32, 0.36, 0.44, 0.75 })
                popover.surface:SetFill(bg[1], bg[2], bg[3], math.max(bg[4] or 0.96, 0.95))
                popover.surface:SetStroke(bd[1], bd[2], bd[3], math.max(bd[4] or 0.80, 0.70))
            end
        elseif popover._fallbackBg and popover._fallbackBg.SetColorTexture then
            local bg = pal.cardBg or { 0.10, 0.11, 0.14, 0.96 }
            popover._fallbackBg:SetColorTexture(bg[1], bg[2], bg[3], 0.96)
        end
        local titleCol = isCustom and (pal.headGold or pal.text) or (pal.text or { 0.95, 0.95, 0.98, 1 })
        if titleCol and readoutFs.SetTextColor then
            readoutFs:SetTextColor(titleCol[1], titleCol[2], titleCol[3], titleCol[4] or 1)
        end
        local mutedCol = pal.textMuted or pal.textSecondary or { 0.62, 0.64, 0.70, 1 }
        if mutedCol and rangeFs.SetTextColor then
            rangeFs:SetTextColor(mutedCol[1], mutedCol[2], mutedCol[3], mutedCol[4] or 0.9)
        end
        local trackCol = isLight and { 0.78, 0.80, 0.85, 0.95 } or { 0.24, 0.26, 0.30, 0.92 }
        if isCustom then
            trackCol = { 0.22, 0.16, 0.14, 0.95 }
        end
        if trackBg.SetColorTexture then
            trackBg:SetColorTexture(trackCol[1], trackCol[2], trackCol[3], trackCol[4])
        end
        local accent = isCustom and (pal.gold or { 0.84, 0.66, 0.26, 1 }) or (pal.accentBlue or { 0.22, 0.58, 0.98, 1 })
        if trackFill.SetColorTexture then
            trackFill:SetColorTexture(accent[1], accent[2], accent[3], 0.95)
        end
        local lightThumb = pal.textBlue or accent
        local thumbCol = isCustom and { 0.98, 0.86, 0.52, 1 }
            or (isLight and { lightThumb[1], lightThumb[2], lightThumb[3], 1 } or { 0.96, 0.97, 1, 1 })
        if thumbTex.SetVertexColor then
            thumbTex:SetVertexColor(thumbCol[1], thumbCol[2], thumbCol[3], 1)
        elseif thumbTex.SetColorTexture then
            thumbTex:SetColorTexture(thumbCol[1], thumbCol[2], thumbCol[3], 1)
        end
        if thumbRing then
            local ringCol = isCustom and { 0.12, 0.08, 0.06, 0.65 }
                or (isLight and { 1, 1, 1, 0.94 } or { 0, 0, 0, 0.42 })
            if thumbRing.SetVertexColor then
                thumbRing:SetVertexColor(ringCol[1], ringCol[2], ringCol[3], ringCol[4])
            elseif thumbRing.SetColorTexture then
                thumbRing:SetColorTexture(ringCol[1], ringCol[2], ringCol[3], ringCol[4])
            end
        end
        for i = 1, #self.presets do
            paintPresetButton(self.presets[i])
        end
    end

    function ctrl:SetAnchor(btn)
        self.anchorBtn = btn
        if popover:IsShown() then
            positionPopover()
        end
    end

    function ctrl:IsShown()
        return popover:IsShown() and true or false
    end

    local function setPopoverKeyboard(enabled, resetPropagate)
        if inCombatSafe() then
            if not enabled then
                popover._pendingKeyDisable = true
                if popover.RegisterEvent then pcall(popover.RegisterEvent, popover, 'PLAYER_REGEN_ENABLED') end
            end
            return false
        end
        if enabled then
            popover._pendingKeyDisable = false
            if popover.SetPropagateKeyboardInput then pcall(popover.SetPropagateKeyboardInput, popover, true) end
            if popover.EnableKeyboard then pcall(popover.EnableKeyboard, popover, true) end
        else
            popover._pendingKeyDisable = false
            if resetPropagate ~= false and popover.SetPropagateKeyboardInput then
                pcall(popover.SetPropagateKeyboardInput, popover, true)
            end
            if popover.EnableKeyboard then pcall(popover.EnableKeyboard, popover, false) end
        end
        return true
    end

    local function syncCombatKeyEvents(shown)
        if not (popover.RegisterEvent and popover.UnregisterEvent) then return end
        if shown then
            pcall(popover.RegisterEvent, popover, 'PLAYER_REGEN_DISABLED')
            pcall(popover.RegisterEvent, popover, 'PLAYER_REGEN_ENABLED')
        else
            pcall(popover.UnregisterEvent, popover, 'PLAYER_REGEN_DISABLED')
            if not popover._pendingKeyDisable then
                pcall(popover.UnregisterEvent, popover, 'PLAYER_REGEN_ENABLED')
            end
        end
    end

    function ctrl:Hide()
        local keepProp = (popover._escConsumed == true)
        setPopoverKeyboard(false, not keepProp)
        if popover:IsShown() then
            popover:Hide()
        else
            popover._escConsumed = false
            syncCombatKeyEvents(false)
        end
        if catcher:IsShown() then
            catcher:Hide()
        end
    end

    function ctrl:Show()
        if T and type(T.CloseDropDown) == 'function' then
            T.CloseDropDown()
        end
        self:SyncTheme()
        self:RefreshValue()
        positionPopover()
        if popover.SetIgnoreParentAlpha then popover:SetIgnoreParentAlpha(true) end
        if popover.SetAlpha then popover:SetAlpha(1) end
        applyStrataAndLevel(catcher, 'FULLSCREEN_DIALOG', 1)
        applyStrataAndLevel(popover, 'FULLSCREEN_DIALOG', 50)
        applyStrataAndLevel(slider, 'FULLSCREEN_DIALOG', 55)
        for i = 1, #self.presets do
            applyStrataAndLevel(self.presets[i], 'FULLSCREEN_DIALOG', 55)
        end
        popover._escConsumed = false
        catcher:Show()
        popover:Show()
        setPopoverKeyboard(true)
        syncCombatKeyEvents(true)
    end

    function ctrl:Toggle()
        if self:IsShown() then
            self:Hide()
        else
            self:Show()
        end
    end

    local function onWheel(_, delta)
        local d = number(delta, 0)
        if d == 0 then return end
        local step = (d > 0) and 5 or -5
        ctrl:SetOpacity(ctrl:GetOpacity() + step, true)
    end
    popover:SetScript('OnMouseWheel', onWheel)
    slider:SetScript('OnMouseWheel', onWheel)
    for _, pBtn in ipairs(ctrl.presets) do
        if pBtn.EnableMouseWheel then pBtn:EnableMouseWheel(true) end
        if pBtn.SetScript then pBtn:SetScript('OnMouseWheel', onWheel) end
    end

    slider:SetScript('OnValueChanged', function(_, val)
        if ctrl._syncing then return end
        ctrl:SetOpacity(val, true, true)
    end)

    popover:SetScript('OnKeyDown', function(self, key)
        if (issecretvalue and issecretvalue(key)) or type(key) ~= 'string' then return end
        if key == 'ESCAPE' then
            if not inCombatSafe() and self.SetPropagateKeyboardInput then
                pcall(self.SetPropagateKeyboardInput, self, false)
                self._escConsumed = true
            end
            ctrl:Hide()
        else
            if not inCombatSafe() and self.SetPropagateKeyboardInput then
                pcall(self.SetPropagateKeyboardInput, self, true)
            end
        end
    end)

    popover:SetScript('OnEvent', function(self, ev)
        if (issecretvalue and issecretvalue(ev)) or type(ev) ~= 'string' then return end
        if ev == 'PLAYER_REGEN_DISABLED' then
            setPopoverKeyboard(false, true)
        elseif ev == 'PLAYER_REGEN_ENABLED' then
            if self._pendingKeyDisable or not self:IsShown() then
                setPopoverKeyboard(false, true)
                syncCombatKeyEvents(false)
            else
                setPopoverKeyboard(true)
            end
        end
    end)

    catcher:SetScript('OnClick', function()
        if popover and popover.IsMouseOver then
            local okOver, over = pcall(popover.IsMouseOver, popover)
            if okOver and not (issecretvalue and issecretvalue(over)) and over == true then
                return
            end
        end
        ctrl:Hide()
    end)

    popover:HookScript('OnHide', function()
        for _, pBtn in ipairs(ctrl.presets) do
            if pBtn._hovered then
                pBtn._hovered = false
                paintPresetButton(pBtn)
            end
        end
        local keepProp = (popover._escConsumed == true)
        popover._escConsumed = false
        setPopoverKeyboard(false, not keepProp)
        syncCombatKeyEvents(false)
        if catcher:IsShown() then
            catcher:Hide()
        end
    end)

    if isFrameObject(panel) and type(panel.HookScript) == 'function' and not panel._mmOpacityHideHooked then
        panel._mmOpacityHideHooked = true
        panel:HookScript('OnHide', function()
            if panel._mmOpacityControl then
                panel._mmOpacityControl:Hide()
            end
        end)
    end

    if T and type(T.RegisterWidget) == 'function' then
        T.RegisterWidget(popover, function()
            ctrl:SyncTheme()
        end)
    end

    ctrl:SyncTheme()
    ctrl:RefreshValue()
    if isFrameObject(panel) then
        panel._mmOpacityControl = ctrl
    end
    return ctrl
end
