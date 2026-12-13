local S=((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./")
local F=dofile(S..'wp5_fixture.lua'); local check=F.check
local ns={}; assert(loadfile(F.addon..'UI_Window.lua'))('MerchantMaster',ns)
local db={scale=1.1}; local p=F.widget(UIParent); local grip=F.widget(p); local hgrip=F.widget(p); local layouts=0
local c=ns.Window.Attach(p,grip,hgrip,{getWindowDB=function() return db end,onLayout=function() layouts=layouts+1 end})
c:ApplyFull(); check(p.width==1320 and p.height==730,'default size'); check(p.scale==1.1 and db.scale==1.1,'separate saved scale')
local left,top=p.left,p.top; F.cursor(100,100); grip:Fire('OnMouseDown','LeftButton'); F.cursor(320,-10); grip:Fire('OnUpdate',.01)
check(p.width==1520 and p.height==830,'two dimensional drag uses effective scale'); check(p.left==left and p.top==top,'top left stable')
check(db.width==1520 and db.height==830 and db.scale==1.1,'persist dimensions without changing scale')
grip:Fire('OnMouseUp','LeftButton'); check(not grip.scripts.OnUpdate,'drag stopped'); check(layouts==1,'stop flushes one layout')
c:ApplyFull(); check(p.width==1520 and p.height==830,'tab restore')
c:SetCompact(true); p:SetSize(440,520); check(db.width==1520 and db.height==830,'bags not persisted')
c:SetCompact(false); c:ApplyFull(); check(p.width==1520 and p.height==830,'leaving bags restores')
c:SetSize(1,1); check(p.width==1320 and p.height==730,'minimum bounds')
UIParent.width=5000; UIParent.height=3000; p.top=2900; c:SetSize(10000,10000); check(p.width==3840 and p.height==2160,'maximum bounds')
UIParent.width=2560; UIParent.height=1440
local oldLeft,oldTop=p.left,p.top; p.left=800; p.top=1100
c:SetSize(1920,1200)
check(p.width*p.scale+800*p.scale<=UIParent.width and p.height<=p.top,'resize respects remaining screen from top left')
p.left,p.top=oldLeft,oldTop
c:SetSize(1500,800); check(not c:IsZoomed(),'initially unzoomed')
c:ToggleZoom(); check(c:IsZoomed() and p.width==math.floor((UIParent.width-24)/p.scale+0.5) and p.height==math.floor((UIParent.height-24)/p.scale+0.5),'ToggleZoom expands to screen bounds')
c:ToggleZoom(); check(not c:IsZoomed() and p.width==1500 and p.height==800,'ToggleZoom restores pre-zoom size')
c:ToggleZoom(); check(c:IsZoomed(),'re-zoomed'); grip:Fire('OnMouseDown','RightButton'); check(not c:IsZoomed(),'right-click grip clears zoomed state')
db.width='bad'; db.height=0/0; db.scale=math.huge; c:ApplyFull(); check(p.width==1320 and p.height==730 and p.scale==1,'malformed values')
db.width=1800; db.height=1000; db.scale=1; UIParent.width=1024; UIParent.height=768; c:ApplyFull()
check(p.width==1800 and p.height==1000 and p.scale<1,'small screen keeps logical size and fits')
check(p.width*p.scale<=1000 and p.height*p.scale<=744,'both screen bounds')
check(db.scale==1,'fit does not overwrite preferred scale')
UIParent.width=2560; UIParent.height=1440; c:ApplyFull(); check(p.scale==1,'larger screen restores preference')
local before=layouts; p:SetSize(1700,950); p:SetSize(1750,960); check(layouts==before,'size events deferred')
c.pulse:Fire('OnUpdate',.02); check(layouts==before,'debounce waits'); c.pulse:Fire('OnUpdate',.04); check(layouts==before+1,'coalesced layout')
p:SetSize(1760,970); p:Hide(); check(not c.pulse.scripts.OnUpdate,'hidden layout cancelled'); check(layouts==before+1,'hidden no layout')
p:Show(); c:ApplyFull(); F.cursor(10,10); hgrip:Fire('OnMouseDown','LeftButton'); F.cursor(200,-20); hgrip:Fire('OnUpdate',.1); hgrip:Fire('OnMouseUp')
check(p.width==1760 and p.height==1000,'height grip keeps width')
UIParent.scale=.8; c:ApplyFull(); local w,h=p.width,p.height; F.cursor(0,0); grip:Fire('OnMouseDown','LeftButton'); F.cursor(80,-80); grip:Fire('OnUpdate',.1); grip:Fire('OnMouseUp')
check(p.width==w+100 and p.height==h+100,'parent scale conversion')
local p2=F.widget(UIParent); local c2=ns.Window.Attach(p2,F.widget(p2),nil,{getWindowDB=function() return db end}); c2:ApplyFull()
check(p2.width==db.width and p2.height==db.height,'reload persistence')
issecretvalue=function(v) return type(v)=='table' end; db.width={}; db.height={}; c2:ApplyFull(); check(p2.width==1320 and p2.height==730,'secret dimensions ignored')
local cell1,cell2=F.widget(),F.widget(); local row={cells={cell1,cell2}}
local tbl={columns={{width=100},{width=50}},colX={},headerBar=F.widget(),headerBtns={F.widget(),F.widget()},pool={}}
tbl.scrollBox={FullUpdate=function() end,ForEachFrame=function(_,fn) fn(row) end}
ns.Window.LayoutTable(tbl,264,1)
check(tbl.columns[1].width==200 and tbl.colX[2]==209,'headers expand name column')
check(cell1.width==200 and cell2.width==50,'visible cell geometry')
ns.Window.LayoutTable(tbl,164,1); check(tbl.columns[1].width==100 and cell1.width==100,'shrink restores original widths')
local recycled={cells={F.widget(),F.widget()}}; tbl.layoutRow(recycled); check(recycled.cells[1].width==100,'recycled cells receive current geometry')
tbl.professor=true; tbl.scrollBox.GetWidth=function() return 378 end
ns.Window.LayoutTable(tbl,400,0)
check(tbl.colX[2]+tbl.columns[2].width<=378,'Professor last cell fits narrower scroll viewport')
local layoutW, layoutH = nil, nil
ns.Window.LayoutAnalytics({ UI = { content = { GetHeight = function() return 620 end }, Layout = function(w, h) layoutW, layoutH = w, h end } }, 1500, 500)
check(layoutW == 1500 and layoutH == 620, 'LayoutAnalytics delegates width and content height to ui.Layout')
layoutW, layoutH = nil, nil
ns.Window.LayoutAnalytics({ UI = { Layout = function(w, h) layoutW, layoutH = w, h end } }, 1600, 540)
check(layoutW == 1600 and layoutH == 540, 'LayoutAnalytics falls back to explicit height when ui.content is absent')
do
    local function trackWidget(parent)
        local w=F.widget(parent)
        w._pts={}
        local origSet=w.SetPoint
        function w:SetPoint(point,rel,relPt,x,y)
            self._pts[point]={rel=rel,relPt=relPt,x=x or 0,y=y or 0}
            return origSet(self,point,rel,relPt,x,y)
        end
        return w
    end
    local function assertAligned(tbl,row,label)
        for i,col in ipairs(tbl.columns) do
            local hb=tbl.headerBtns[i]
            local cell=row.cells[i]
            local hx=hb._pts.LEFT and hb._pts.LEFT.x or nil
            local cx=cell._pts.LEFT and cell._pts.LEFT.x or nil
            check(hx==tbl.colX[i] and cx==tbl.colX[i],label..' col '..i..' x aligned ('..tostring(hx)..','..tostring(cx)..','..tostring(tbl.colX[i])..')')
            check(hb:GetWidth()==col.width and cell:GetWidth()==col.width,label..' col '..i..' width aligned')
        end
    end
    local vcDefs={
        {key='name',width=128,grow=450},{key='knownSort',width=36,grow=20},{key='cdSort',width=32,grow=10},
        {key='craftCost',width=66,grow=14},{key='minVendor',width=66,grow=14},{key='avgVendor',width=68,grow=14},
        {key='maxVendor',width=66,grow=14},{key='avgProfit',width=70,grow=18},{key='marginPct',width=50,grow=14},
        {key='moatScore',width=82,grow=45},{key='profitableCrafts',width=60,grow=16},{key='buyCeiling',width=70,grow=14},
        {key='totalProfitCap',width=70,grow=14},{key='requiredSkill',width=54,grow=14},{key='sourceLabel',width=48,grow=14},
        {key='buyCostCopper',width=64,grow=12},{key='wowheadURL',width=28,grow=8},
    }
    local byKey={}
    local btnsByKey,cellsByKey={},{}
    for _,d in ipairs(vcDefs) do
        byKey[d.key]=d
        btnsByKey[d.key]=trackWidget()
        cellsByKey[d.key]=trackWidget()
    end
    local vrow={cells={}}
    local chromeCount=0
    local vtbl={columns={},baseWidths={},growWeights={},colX={},headerBar=trackWidget(),headerBtns={},proportional=true,
        paintTableChrome=function() chromeCount=chromeCount+1 end}
    vtbl.scrollBox={FullUpdate=function() end,ForEachFrame=function(_,fn) fn(vrow) end,GetWidth=function() return 1400 end}
    local function applyOrder(order)
        vtbl.columns,vtbl.baseWidths,vtbl.growWeights,vtbl.colX,vtbl.headerBtns,vrow.cells={},{},{},{},{},{}
        local x=4
        for i,k in ipairs(order) do
            local d=byKey[k]
            vtbl.columns[i]={key=d.key,width=d.width,minWidth=d.width,grow=d.grow}
            vtbl.baseWidths[i]=d.width; vtbl.growWeights[i]=d.grow
            vtbl.colX[i]=x; x=x+d.width+5
            vtbl.headerBtns[i]=btnsByKey[k]
            vrow.cells[i]=cellsByKey[k]
        end
        vrow._layoutEpoch=nil
    end
    local defOrder={'name','knownSort','cdSort','craftCost','minVendor','avgVendor','maxVendor','avgProfit','marginPct','moatScore',
        'profitableCrafts','buyCeiling','totalProfitCap','requiredSkill','sourceLabel','buyCostCopper','wowheadURL'}
    local savedOrder={'name','knownSort','cdSort','craftCost','minVendor','avgVendor','maxVendor','avgProfit','marginPct','moatScore',
        'totalProfitCap','requiredSkill','sourceLabel','buyCostCopper','wowheadURL','profitableCrafts','buyCeiling'}
    applyOrder(defOrder)
    ns.Window.LayoutTable(vtbl,1400,1)
    assertAligned(vtbl,vrow,'default 17-col')
    applyOrder(savedOrder) -- IEEE-754 colSum collides with defOrder without changing #columns
    ns.Window.LayoutTable(vtbl,1400,1)
    check(vtbl.columns[1].width>128 and vtbl.columns[16].key=='profitableCrafts','17-col tail reorder bypasses colSum collision')
    assertAligned(vtbl,vrow,'saved 17-col reorder')
    local swappedOrder={}
    for i,k in ipairs(savedOrder) do swappedOrder[i]=k end
    swappedOrder[4],swappedOrder[7]=swappedOrder[7],swappedOrder[4]
    local beforeChrome=chromeCount
    applyOrder(swappedOrder)
    ns.Window.LayoutTable(vtbl,1400,1)
    check(vtbl.columns[4].key=='maxVendor' and chromeCount==beforeChrome+1,'equal-width key swap invalidates cache and repaints chrome')
    assertAligned(vtbl,vrow,'equal-width swap')
    vtbl.columns[11].minWidth=120
    ns.Window.LayoutTable(vtbl,1400,1)
    check(vtbl.columns[11].width>=120,'minWidth growth at same viewport width triggers relayout')
    assertAligned(vtbl,vrow,'minWidth growth')
    vtbl.scrollBox.GetWidth=function() return 0 end
    vtbl.columns[1].minWidth=140
    ns.Window.LayoutTable(vtbl,1400,1)
    check(vtbl.columns[1].width>140,'zero scrollBox width does not collapse table width to 0')
    assertAligned(vtbl,vrow,'zero scrollBox guard')
end
do
    _G.MerchantMasterDB = {}
    UIParent.width = 1920; UIParent.height = 1080
    local helper = F.widget(UIParent)
    helper:SetSize(496, 584)
    helper.scale = 1
    helper.left = 312.5
    helper.top = 740.25
    local savedRec = ns.Window.SavePosition(helper, 'disenchant_helper')
    check(savedRec ~= nil and ns.Window.HasSavedPosition('disenchant_helper'), 'SavePosition stores per-window position')
    local f2 = F.widget(UIParent); f2:SetSize(496, 584); f2.scale = 1.2
    check(ns.Window.RestorePosition(f2, 'disenchant_helper') == true, 'RestorePosition applies saved position cleanly')
    check(math.abs((f2.left * f2.scale) - 312.5) < 1 and math.abs((f2.top * f2.scale) - 740.2) < 1, 'RestorePosition normalizes UIParent coords across UI scale')
    UIParent.width = 1024; UIParent.height = 768
    f2.left = 900; f2.top = 900; f2.scale = 1
    ns.Window.ClampToScreen(f2)
    check(f2.left <= (1024 - 496) and f2.top <= 768, 'ClampToScreen keeps resized/restored window inside viewport bounds')
    UIParent.width = 1920; UIParent.height = 1080
    local anchor = F.widget(UIParent); anchor:SetSize(600, 600); anchor:Show(); anchor.left = 200; anchor.top = 800
    anchor.GetRight = function() return 800 end
    anchor.GetLeft = function() return 200 end
    local lastPts = nil
    f2.ClearAllPoints = function() lastPts = nil end
    f2.SetPoint = function(self, pt, rel, relPt, x, y) lastPts = { pt, rel, relPt, x, y } end
    check(ns.Window.PlaceBeside(f2, anchor, 'CENTER', 0, 0, 12) == true and lastPts[1] == 'TOPLEFT' and lastPts[2] == anchor and lastPts[3] == 'TOPRIGHT',
        'PlaceBeside anchors beside open Blizzard window on right when room fits')
    anchor.GetRight = function() return 1700 end; anchor.GetLeft = function() return 1100 end
    check(ns.Window.PlaceBeside(f2, anchor, 'CENTER', 0, 0, 12) == true and lastPts[1] == 'TOPRIGHT' and lastPts[2] == anchor and lastPts[3] == 'TOPLEFT',
        'PlaceBeside flips to left of Blizzard window near right screen edge')
    anchor:Hide()
    check(ns.Window.PlaceBeside(f2, anchor, 'CENTER', 0, 20, 12) == false and lastPts[1] == 'CENTER' and lastPts[5] == 20,
        'PlaceBeside falls back to CENTER when Blizzard window is hidden')
    -- Zero-hop cursor-delta dragging when GetCursorPosition + GetLeft/GetTop are available
    local fDrag = F.widget(UIParent)
    fDrag:SetSize(400, 300)
    local clearCalls, setPtCalls = 0, 0
    local origClear, origSetPt = fDrag.ClearAllPoints, fDrag.SetPoint
    fDrag.ClearAllPoints = function(self) clearCalls = clearCalls + 1; return origClear(self) end
    fDrag.SetPoint = function(self, ...) setPtCalls = setPtCalls + 1; return origSetPt(self, ...) end
    local dragStopped = false
    local hdr = F.widget(fDrag)
    fDrag.left, fDrag.top = 150, 720
    fDrag.scale = 1
    UIParent.scale = 1
    F.cursor(300, 700)
    ns.Window.MakeDragHandle(hdr, fDrag, function(t)
        dragStopped = true
        ns.Window.SavePosition(t, 'drag_key')
    end)
    hdr:Fire('OnDragStart')
    check(ns.Window.IsDragging(fDrag) and fDrag.left == 150 and fDrag.top == 720,
        'MakeDragHandle starts cursor-delta drag with zero hop (left=150, top=720)')
    check(clearCalls == 1 and setPtCalls == 1, 'OnDragStart pins initial corner once cleanly')
    -- Stationary cursor on OnUpdate does zero SetPoint/ClearAllPoints calls
    fDrag._mmDragDriver:Fire('OnUpdate', 0.016)
    check(clearCalls == 1 and setPtCalls == 1, 'Stationary cursor OnUpdate skips redundant anchor work')
    F.cursor(420, 640)
    fDrag._mmDragDriver:Fire('OnUpdate', 0.016)
    check(math.abs(fDrag.left - 270) < 0.01 and math.abs(fDrag.top - 660) < 0.01,
        'Cursor-delta drag moves target smoothly by exact cursor delta')
    check(clearCalls == 1 and setPtCalls == 2, 'Cursor-delta OnUpdate moves anchor in-place with zero ClearAllPoints')
    hdr:Fire('OnDragStop')
    check(dragStopped and not ns.Window.IsDragging(fDrag) and ns.Window.HasSavedPosition('drag_key')
        and math.abs(MerchantMasterDB.windowPositions.drag_key.x - 270) < 0.2,
        'MakeDragHandle stops cleanly and saves final dragged coordinates')

    -- OnHide mid-drag cleans up without firing onStop
    dragStopped = false
    F.cursor(100, 500)
    hdr:Fire('OnDragStart')
    check(ns.Window.IsDragging(fDrag), 'Second drag started')
    fDrag:Hide()
    check(not ns.Window.IsDragging(fDrag) and not dragStopped and not fDrag._mmDragDriver.scripts.OnUpdate,
        'Hiding target mid-drag cancels OnUpdate cleanly')
    fDrag:Show()

    -- Per-window Snap / Lock / Free mode persistence & Lock drag blocking
    check(ns.Window.GetMode('drag_key', 'snap') == 'snap', 'Default mode is snap')
    check(ns.Window.CycleMode('drag_key') == 'lock', 'CycleMode snap -> lock')
    local lockDragStopped = false
    local hdrLock = F.widget(fDrag)
    fDrag.left, fDrag.top = 200, 600
    ns.Window.MakeDragHandle(hdrLock, fDrag, function() lockDragStopped = true end, {
        canDrag = function() return ns.Window.GetMode('drag_key', 'snap') ~= 'lock' end,
    })
    F.cursor(200, 600)
    hdrLock:Fire('OnDragStart')
    check(not ns.Window.IsDragging(fDrag), 'Lock mode blocks drag start')
    F.cursor(400, 400)
    hdrLock:Fire('OnDragStop')
    check(fDrag.left == 200 and fDrag.top == 600 and not lockDragStopped, 'Locked target stays at anchored coords')
    check(ns.Window.CycleMode('drag_key') == 'free', 'CycleMode lock -> free')
    check(ns.Window.CycleMode('drag_key') == 'snap', 'CycleMode free -> snap')

    -- Native StartMoving fallback when GetCursorPosition is absent
    local origCursorFn = _G.GetCursorPosition
    _G.GetCursorPosition = nil
    local nativeMoved, nativeStopped = false, false
    local f3 = F.widget(UIParent)
    local hdr3 = F.widget(f3)
    f3.StartMoving = function() nativeMoved = true end
    f3.StopMovingOrSizing = function() nativeStopped = true end
    ns.Window.MakeDragHandle(hdr3, f3, function(t) ns.Window.SavePosition(t, 'drag_native') end)
    hdr3:Fire('OnDragStart'); hdr3:Fire('OnDragStop')
    check(nativeMoved and nativeStopped and ns.Window.HasSavedPosition('drag_native'),
        'MakeDragHandle falls back to StartMoving when GetCursorPosition is unavailable')
    _G.GetCursorPosition = origCursorFn

    ns.Window.ClearSavedPosition(nil)
    check(not ns.Window.HasSavedPosition('disenchant_helper')
        and not ns.Window.HasSavedPosition('drag_key')
        and ns.Window.GetMode('drag_key', 'snap') == 'snap',
        'ClearSavedPosition(nil) resets saved positions and window modes back to snap')
    _G.MerchantMasterDB = nil
end

do
    local curWidth = 104
    local origTheme = ns.Theme
    ns.Theme = {
        GetCurrencyColumnWidth = function(_, isSigned)
            return isSigned and (curWidth + 8) or curWidth
        end,
    }
    local cols = {
        { key = 'name', width = 120, minWidth = 100, grow = 420 },
        { key = 'cost', width = 66, minWidth = 60, grow = 14, money = true },
        { key = 'profit', width = 70, minWidth = 64, grow = 18, money = true, moneySigned = true },
        { key = 'extra', width = 80, minWidth = 70, grow = 100, prefWidth = 96 },
    }
    local tbl = {
        columns = cols, colX = {}, proportional = true,
        headerBar = F.widget(), headerBtns = { F.widget(), F.widget(), F.widget(), F.widget() },
    }
    -- Narrow width at exact sum of minWidth + gaps (4 + 100+60+64+70 + 4*5 = 318): keeps minWidth
    ns.Window.LayoutTable(tbl, 318, 1)
    check(cols[1].width == 100 and cols[2].width == 60 and cols[3].width == 64 and cols[4].width == 70,
        'LayoutTable preserves minWidth when viewport has zero extra space')

    -- Medium width: extra space (90px) goes to prefWidth/money Pass 1 first (total need = 44+48+26 = 118)
    ns.Window.LayoutTable(tbl, 408, 1)
    check(cols[1].width == 100 and cols[2].width > 60 and cols[3].width > 64 and cols[4].width > 70,
        'LayoutTable Priority Pass 1 feeds money and prefWidth cols before grow col')

    -- Wide width (1000px): money and prefWidth cols reach full target, remaining extra goes to grow cols
    ns.Window.LayoutTable(tbl, 1000, 1)
    check(cols[2].width >= 104 and cols[3].width >= 112 and cols[4].width >= 96 and cols[1].width > 400,
        'LayoutTable wide viewport satisfies all prefWidths then distributes remainder by grow')

    -- Dynamic currency width change at same viewport width invalidates cached colSig
    curWidth = 120
    ns.Window.LayoutTable(tbl, 1000, 1)
    check(cols[2].width >= 120 and cols[3].width >= 128,
        'LayoutTable invalidates colSig when Theme.GetCurrencyColumnWidth changes at same width')
    ns.Theme = origTheme
end

-- Cycle 1 defensive guards: zero-scale SetSize, narrow LayoutAnalytics, NaN wheel delta
do
    local p = F.widget(UIParent)
    p.scale = 0
    p.w, p.h = 1000, 620
    local db = {}
    local win = ns.Window.Attach(p, F.widget(p), F.widget(p), {
        getWindowDB = function() return db end,
        defaultW = 1000, defaultH = 620,
    })
    p.scale = 0
    win:SetSize(1100, 650)
    check(p:GetWidth() == p:GetWidth() and p:GetWidth() >= 960 and p:GetHeight() >= 540,
        'SetSize guards scale <= 0 without NaN or division by zero')

    local noLayoutOk = pcall(ns.Window.LayoutAnalytics, { UI = {} }, 10, 10)
    check(noLayoutOk == true, 'LayoutAnalytics safely ignores UI without Layout callback')
end

-- Cycle 2 UIUX-31: Light-mode Opacity slider thumb uses high-contrast ink + ring backing (never white-on-white)
do
    local origTheme = ns.Theme
    local origCF = _G.CreateFrame
    _G.CreateFrame = function(ft, nm, par)
        local w = F.widget(par)
        w.frameType = ft
        w.name = nm
        function w:CreateTexture()
            local t = F.widget(self)
            function t:SetTexture(p) self.tex = p end
            function t:SetVertexColor(r, g, b, a) self.vcol = { r, g, b, a } end
            function t:SetColorTexture(r, g, b, a) self.ccol = { r, g, b, a } end
            return t
        end
        function w:CreateFontString()
            local fs = F.widget(self)
            function fs:SetText(s) self.text = s end
            function fs:SetTextColor(r, g, b, a) self.tcol = { r, g, b, a } end
            return fs
        end
        function w:SetThumbTexture(t) self._thumb = t end
        function w:SetValue(v) self._val = v end
        function w:GetValue() return self._val end
        function w:SetMinMaxValues() end
        function w:SetValueStep() end
        function w:SetObeyStepOnDrag() end
        function w:SetOrientation() end
        function w:SetFrameStrata() end
        function w:SetFrameLevel() end
        return w
    end
    ns.Theme = {
        ASSETS = { circle_fill = 'circle_fill' },
        GetMode = function() return 'light' end,
        IsCustomSkin = function() return false end,
        GetActivePalette = function()
            return {
                mode = 'light',
                cardBg = { 1, 1, 1, 1 },
                borderStrong = { 0, 0, 0, 0.14 },
                text = { 0, 0, 0, 1 },
                textSecondary = { 0.24, 0.24, 0.26, 0.76 },
                textMuted = { 0.37, 0.38, 0.42, 1 },
                accentBlue = { 0, 0.533, 1, 1 },
                textBlue = { 0, 0.384, 0.800, 1 },
            }
        end,
    }
    local opDB = {}
    local opPanel = _G.CreateFrame('Frame', nil, UIParent)
    local opAnchor = _G.CreateFrame('Button', nil, opPanel)
    local opCtrl = ns.Window.CreateOpacityControl(opPanel, opAnchor, { getWindowDB = function() return opDB end })
    opCtrl:SyncTheme()
    local tc = opCtrl.thumbTex and opCtrl.thumbTex.vcol
    check(tc ~= nil and tc[1] < 0.2 and tc[2] < 0.5 and tc[3] >= 0.75,
        'UIUX-31: Light-mode opacity slider thumb tints to high-contrast textBlue instead of white-on-white')
    check(opCtrl.thumbRing ~= nil and opCtrl.thumbRing:GetWidth() == 16 and opCtrl.thumbRing:GetHeight() == 16,
        'UIUX-31: Opacity slider thumb includes 16x16 backing ring for crisp separation')
    local origSVK = _G.issecretvalue
    local secKey = { __secret = true }
    _G.issecretvalue = function(v) return v == secKey end
    check(pcall(function() opCtrl.popover.scripts.OnKeyDown(opCtrl.popover, secKey) end) == true,
        'Cycle 4: Opacity popover OnKeyDown ignores secret key safely')
    _G.issecretvalue = origSVK
    ns.Theme = origTheme
    _G.CreateFrame = origCF
end

-- Cycle 3 UIUX-45: Window.PlaceBeside clamps cleanly on-screen when neither side of anchorFrame fits
do
    UIParent.width = 1366; UIParent.height = 768; UIParent.scale = 1
    local modal = F.widget(UIParent); modal:SetSize(706, 520); modal.scale = 1
    local lastPts = nil
    modal.ClearAllPoints = function() lastPts = nil end
    modal.SetPoint = function(self, pt, rel, relPt, x, y) lastPts = { pt, rel, relPt, x, y } end

    -- Right has more room (spaceRight=366 > spaceLeft=100), neither side fits 706px outside anchor
    local wideAnchor = F.widget(UIParent); wideAnchor:Show()
    wideAnchor.GetLeft = function() return 100 end
    wideAnchor.GetRight = function() return 1000 end
    wideAnchor.GetTop = function() return 700 end
    check(ns.Window.PlaceBeside(modal, wideAnchor, 'CENTER', 0, 0, 12) == true
        and lastPts[1] == 'TOPLEFT' and lastPts[2] == UIParent and lastPts[3] == 'BOTTOMLEFT'
        and lastPts[4] >= 8 and (lastPts[4] + 706) <= (1366 - 8)
        and lastPts[5] <= (768 - 8) and (lastPts[5] - 520) >= 8,
        'UIUX-45: PlaceBeside clamps right-preferring modal inside [8..sw-w-8] when neither side fits')

    -- Left has more room (spaceLeft=400 > spaceRight=66), clamps to x=8 and lifts low anchor top >= modalH+8
    wideAnchor.GetLeft = function() return 400 end
    wideAnchor.GetRight = function() return 1300 end
    wideAnchor.GetTop = function() return 300 end
    check(ns.Window.PlaceBeside(modal, wideAnchor, 'CENTER', 0, 0, 12) == true
        and lastPts[1] == 'TOPLEFT' and lastPts[2] == UIParent and lastPts[3] == 'BOTTOMLEFT'
        and lastPts[4] == 8 and lastPts[5] == (520 + 8),
        'UIUX-45: PlaceBeside clamps left-preferring modal to x=8 and bottom-safe top when anchor is low')

    -- Cycle 4 Hardening: secret frame/fallbackPoint in PlaceBeside and secret key in Opacity OnKeyDown
    local origSVW, origSTW = _G.issecretvalue, _G.issecrettable
    local secW = setmetatable({}, { __index = function() error('secret window indexed') end })
    _G.issecretvalue = function(v) return v == secW end
    _G.issecrettable = function(v) return v == secW end
    check(ns.Window.PlaceBeside(secW, wideAnchor) == false, 'Cycle 4: PlaceBeside rejects secret target frame')
    check(ns.Window.PlaceBeside(modal, secW, secW, 0 / 0, math.huge) == false and lastPts[1] == 'CENTER',
        'Cycle 4: PlaceBeside falls back cleanly to CENTER on secret anchor/fallbackPoint and NaN/Inf offsets')
    _G.issecretvalue, _G.issecrettable = origSVW, origSTW
    UIParent.width = 1920; UIParent.height = 1080
end

-- Minimized HUD compact position persistence never corrupts saved full-window dimensions or main position
do
    _G.MerchantMasterDB = {}
    UIParent.width = 1920; UIParent.height = 1080
    local minDb = { width = 1640, height = 810, scale = 1 }
    local mp = F.widget(UIParent)
    local mc = ns.Window.Attach(mp, F.widget(mp), F.widget(mp), { getWindowDB = function() return minDb end })
    mc:ApplyFull()
    mp.left, mp.top = 120, 960
    ns.Window.SavePosition(mp, 'main')
    mc:SetCompact(true)
    mp:SetSize(792, 46)
    mp.left, mp.top = 560, 1020
    ns.Window.SavePosition(mp, 'minimized')
    check(minDb.width == 1640 and minDb.height == 810, 'Minimized 792x46 compact resize preserves full-window width/height')
    check(ns.Window.HasSavedPosition('minimized') and ns.Window.HasSavedPosition('main'),
        'Minimized HUD position saves under separate key alongside main position')
    check(math.abs(MerchantMasterDB.windowPositions.main.x - 120) < 0.2
        and math.abs(MerchantMasterDB.windowPositions.minimized.x - 560) < 0.2,
        'Minimized saved position does not overwrite main window coordinates')
    mc:SetCompact(false)
    mc:ApplyFull()
    check(mp.width == 1640 and mp.height == 810, 'Exiting compact minimized mode restores full 1640x810 dimensions')
    _G.MerchantMasterDB = nil
end

-- Cycle 1: MakeDragHandle bottom clamp keeps full window on-screen, pcall+secret IsMouseButtonDown, and Opacity popover upward flip
do
    UIParent.width = 1920; UIParent.height = 1080; UIParent.scale = 1
    local tall = F.widget(UIParent)
    tall:SetSize(1320, 730)
    tall.left, tall.top, tall.scale = 200, 900, 1
    local hdr = F.widget(tall)
    ns.Window.MakeDragHandle(hdr, tall)
    F.cursor(400, 900)
    hdr:Fire('OnDragStart')
    -- Try dragging way down past bottom edge (cy drops 1000px)
    F.cursor(400, -100)
    tall._mmDragDriver:Fire('OnUpdate', 0.016)
    check(tall.top >= 730, 'Cycle 1: MakeDragHandle clamps tall window bottom edge on-screen (top >= 730, got ' .. tostring(tall.top) .. ')')

    -- IsMouseButtonDown throwing or returning secret value never breaks OnUpdate
    local origDown = _G.IsMouseButtonDown
    local origSV = _G.issecretvalue
    _G.IsMouseButtonDown = function() error('blocked') end
    check(pcall(function() tall._mmDragDriver:Fire('OnUpdate', 0.016) end) == true and ns.Window.IsDragging(tall),
        'Cycle 1: MakeDragHandle wraps IsMouseButtonDown in pcall')
    local secDown = { __sec = true }
    _G.issecretvalue = function(v) return v == secDown end
    _G.IsMouseButtonDown = function() return secDown end
    check(pcall(function() tall._mmDragDriver:Fire('OnUpdate', 0.016) end) == true and ns.Window.IsDragging(tall),
        'Cycle 1: MakeDragHandle ignores secret IsMouseButtonDown return')
    _G.IsMouseButtonDown = origDown
    _G.issecretvalue = origSV
    hdr:Fire('OnDragStop')

    -- Opacity popover flips upward when anchor button is near screen bottom
    local origCF = _G.CreateFrame
    _G.CreateFrame = function(kind, name, parent)
        local w = F.widget(parent)
        w.kind = kind; w.name = name
        w._pts = {}
        local origSet = w.SetPoint
        function w:SetPoint(pt, rel, relPt, x, y)
            self._pts[#self._pts + 1] = { pt, rel, relPt, x or 0, y or 0 }
            return origSet(self, pt, rel, relPt, x, y)
        end
        local origClr = w.ClearAllPoints
        function w:ClearAllPoints()
            self._pts = {}
            return origClr(self)
        end
        function w:CreateTexture()
            local t = F.widget(self)
            function t:SetTexture() end
            function t:SetVertexColor() end
            function t:SetColorTexture() end
            return t
        end
        function w:CreateFontString()
            local fs = F.widget(self)
            function fs:SetText(s) self._text = s end
            function fs:SetTextColor() end
            function fs:SetJustifyH() end
            function fs:SetWordWrap() end
            return fs
        end
        return w
    end
    local opPanel = F.widget(UIParent)
    local lowBtn = F.widget(opPanel)
    lowBtn.scale = 1
    lowBtn.GetBottom = function() return 40 end
    local opCtrl = ns.Window.CreateOpacityControl(opPanel, lowBtn)
    opCtrl:Show()
    local ptLow = opCtrl.popover._pts[1]
    check(opCtrl.popover._flippedUp == true and ptLow and ptLow[1] == 'BOTTOMRIGHT' and ptLow[3] == 'TOPRIGHT' and ptLow[5] == 6,
        'Cycle 1: Opacity popover flips upward (BOTTOMRIGHT -> TOPRIGHT, +6) near screen bottom')
    lowBtn.GetBottom = function() return 800 end
    opCtrl:Show()
    local ptHigh = opCtrl.popover._pts[1]
    check(opCtrl.popover._flippedUp == false and ptHigh and ptHigh[1] == 'TOPRIGHT' and ptHigh[3] == 'BOTTOMRIGHT' and ptHigh[5] == -6,
        'Cycle 1: Opacity popover anchors below (TOPRIGHT -> BOTTOMRIGHT, -6) with ample bottom room')
    -- Cycle 2: Preset buttons forward OnMouseWheel and clear _hovered on popover OnHide
    opCtrl:SetOpacity(50, false)
    local pBtn = opCtrl.presets[1]
    check(pBtn and type(pBtn.scripts.OnMouseWheel) == 'function', 'Cycle 2: Opacity preset button binds OnMouseWheel')
    pBtn:Fire('OnMouseWheel', 1)
    check(opCtrl:GetOpacity() == 55, 'Cycle 2: Opacity preset button mousewheel adjusts opacity +5')
    pBtn:Fire('OnEnter')
    check(pBtn._hovered == true, 'Cycle 2: Preset button sets _hovered on OnEnter')
    opCtrl:Hide()
    check(pBtn._hovered == false, 'Cycle 2: Popover OnHide clears preset button _hovered state')

    -- Cycle 3: Combat-safe keyboard capture on Opacity popover (0 combat calls + PLAYER_REGEN_DISABLED/ENABLED deferred flush)
    local origInCombat = _G.InCombatLockdown
    local mockCombat = false
    _G.InCombatLockdown = function() return mockCombat end
    local pop = opCtrl.popover
    local kbOrder, combatKbCalls = {}, 0
    local kbEnabled, propInput = false, true
    local regEvents = {}
    pop.RegisterEvent = function(_, ev) regEvents[ev] = true end
    pop.UnregisterEvent = function(_, ev) regEvents[ev] = nil end
    pop.EnableKeyboard = function(_, v)
        if mockCombat then combatKbCalls = combatKbCalls + 1 end
        kbEnabled = v == true
        kbOrder[#kbOrder + 1] = 'en:' .. tostring(kbEnabled)
    end
    pop.SetPropagateKeyboardInput = function(_, v)
        if mockCombat then combatKbCalls = combatKbCalls + 1 end
        propInput = v == true
        kbOrder[#kbOrder + 1] = 'prop:' .. tostring(propInput)
    end
    -- (1) Out-of-combat Show sets propagate=true BEFORE EnableKeyboard(true) and registers combat events
    opCtrl:Show()
    check(kbOrder[1] == 'prop:true' and kbOrder[2] == 'en:true' and kbEnabled and propInput,
        'Cycle 3: Opacity Show sets SetPropagateKeyboardInput(true) before EnableKeyboard(true)')
    check(regEvents.PLAYER_REGEN_DISABLED == true and regEvents.PLAYER_REGEN_ENABLED == true,
        'Cycle 3: Opacity Show registers PLAYER_REGEN_DISABLED and PLAYER_REGEN_ENABLED')
    -- (2) PLAYER_REGEN_DISABLED pre-disables keyboard capture before combat locks
    pop:Fire('OnEvent', 'PLAYER_REGEN_DISABLED')
    check(kbEnabled == false and propInput == true and combatKbCalls == 0,
        'Cycle 3: PLAYER_REGEN_DISABLED disables EnableKeyboard(false) and keeps propagate=true')
    -- (3) Hiding while in combat lockdown makes 0 combat keyboard calls and defers cleanup to PLAYER_REGEN_ENABLED
    kbEnabled = true
    mockCombat = true
    opCtrl:Hide()
    check(combatKbCalls == 0 and pop._pendingKeyDisable == true and regEvents.PLAYER_REGEN_ENABLED == true and regEvents.PLAYER_REGEN_DISABLED == nil,
        'Cycle 3: Hide during combat makes 0 keyboard calls and defers cleanup to PLAYER_REGEN_ENABLED')
    -- (4) Leaving combat flushes deferred EnableKeyboard(false) + SetPropagateKeyboardInput(true) and unregisters
    mockCombat = false
    pop:Fire('OnEvent', 'PLAYER_REGEN_ENABLED')
    check(kbEnabled == false and propInput == true and pop._pendingKeyDisable == false and regEvents.PLAYER_REGEN_ENABLED == nil,
        'Cycle 3: PLAYER_REGEN_ENABLED flushes deferred disable and unregisters event')
    -- (5) Showing while in combat makes 0 keyboard calls, then PLAYER_REGEN_ENABLED re-arms Escape while still shown
    mockCombat = true
    opCtrl:Show()
    check(combatKbCalls == 0 and kbEnabled == false and pop:IsShown(),
        'Cycle 3: Show during combat makes 0 keyboard calls')
    mockCombat = false
    pop:Fire('OnEvent', 'PLAYER_REGEN_ENABLED')
    check(kbEnabled == true and propInput == true and combatKbCalls == 0,
        'Cycle 3: PLAYER_REGEN_ENABLED arms Escape while popover remains shown')
    opCtrl:Hide()
    _G.InCombatLockdown = origInCombat
    _G.CreateFrame = origCF
end

-- Wave 1 regressions: SetSize dedupe + applying guard, resize OnUpdate dedupe, LayoutAnalytics immediate delegation
do
    local db3 = { scale = 1 }
    local p3 = F.widget(UIParent)
    local grip3 = F.widget(p3)
    local setSizeCalls, schedCalls = 0, 0
    local origSetSize = p3.SetSize
    function p3:SetSize(w, h)
        setSizeCalls = setSizeCalls + 1
        return origSetSize(self, w, h)
    end
    local c3 = ns.Window.Attach(p3, grip3, nil, { getWindowDB = function() return db3 end })
    local origSched = c3.Schedule
    function c3:Schedule()
        schedCalls = schedCalls + 1
        return origSched(self)
    end
    c3:ApplyFull()
    setSizeCalls, schedCalls = 0, 0
    -- Unchanged SetSize is a complete no-op
    c3:SetSize(p3.width, p3.height)
    check(setSizeCalls == 0 and schedCalls == 0, 'Wave1: unchanged SetSize skips panel:SetSize and Schedule')
    -- Changed SetSize wraps panel:SetSize with applying=true so OnSizeChanged does not double-schedule
    c3:SetSize(p3.width + 40, p3.height + 20)
    check(setSizeCalls == 1 and schedCalls == 1, 'Wave1: changed SetSize schedules exactly once (got ' .. tostring(schedCalls) .. ')')
    -- Resize OnUpdate skips c:SetSize when clamped (w,h) is unchanged
    setSizeCalls, schedCalls = 0, 0
    F.cursor(100, 100)
    grip3:Fire('OnMouseDown', 'LeftButton')
    grip3:Fire('OnUpdate', 0.016)
    check(setSizeCalls == 0, 'Wave1: resize OnUpdate skips unchanged cursor frame')
    F.cursor(120, 90)
    grip3:Fire('OnUpdate', 0.016)
    grip3:Fire('OnUpdate', 0.016)
    check(setSizeCalls == 1, 'Wave1: resize OnUpdate skips duplicate clamped size across frames')
    grip3:Fire('OnMouseUp', 'LeftButton')

    -- LayoutAnalytics delegates immediately to ui.Layout(width, ui.content:GetHeight()) without corrupting chart.plot
    local plotSetSizes = 0
    local chart3 = F.widget()
    chart3.plot = F.widget()
    local origPlotSet = chart3.plot.SetSize
    function chart3.plot:SetSize(w, h) plotSetSizes = plotSetSizes + 1; return origPlotSet(self, w, h) end
    chart3.title, chart3.summary = F.widget(), F.widget()
    chart3.yLabels = { F.widget(), F.widget(), F.widget() }
    chart3.xLabels = { F.widget(), F.widget(), F.widget() }
    local view3 = F.widget(); view3.wealth = chart3
    local content3 = F.widget(); content3:SetSize(1200, 540)
    local gotW, gotH
    ns.Window.LayoutAnalytics({
        UI = {
            views = { view3 },
            content = content3,
            Layout = function(w, h) gotW, gotH = w, h end,
        },
    }, 1200, 730)
    check(gotW == 1200 and gotH == 540 and plotSetSizes == 0,
        'Wave1: LayoutAnalytics delegates immediately to ui.Layout with ui.content height without touching chart.plot')

    -- Wave 2: Collapsed SetMinimumWidth widens only when below effective minWidth and skips redundant ApplyFull/Schedule when already wide enough
    local db4 = { width = 1140, height = 730, scale = 1 }
    local p4 = F.widget(UIParent)
    local setSize4, sched4 = 0, 0
    local origSet4 = p4.SetSize
    function p4:SetSize(w, h) setSize4 = setSize4 + 1; return origSet4(self, w, h) end
    local c4 = ns.Window.Attach(p4, nil, nil, { getWindowDB = function() return db4 end })
    local origSched4 = c4.Schedule
    function c4:Schedule() sched4 = sched4 + 1; return origSched4(self) end
    c4:SetMinWidthAdjustment(-180, true)
    c4:ApplyFull()
    check(c4:GetMinimumWidth() == 1140 and p4.width == 1140, 'Wave2: collapsed ApplyFull honors 1140 minWidth')
    setSize4, sched4 = 0, 0
    c4:SetMinimumWidth(1600)
    check(c4:GetMinimumWidth() == 1420 and p4.width == 1420 and setSize4 == 1 and sched4 == 1,
        'Wave2: collapsed SetMinimumWidth(1600) widens 1140 -> 1420 once')
    c4:SetSize(1660, 730)
    setSize4, sched4 = 0, 0
    c4:SetMinimumWidth(1320)
    check(c4:GetMinimumWidth() == 1140 and p4.width == 1660 and setSize4 == 0 and sched4 == 0,
        'Wave2: lowering SetMinimumWidth(1320) while wide (1660) updates minWidth without redundant ApplyFull/Schedule')

    -- UI-003: ToggleZoom preserves saved pre-zoom db.width/db.height across ApplyFull and /reload
    local db5 = { width = 1540, height = 820, scale = 1 }
    local p5 = F.widget(UIParent)
    local c5 = ns.Window.Attach(p5, nil, nil, { getWindowDB = function() return db5 end })
    c5:ApplyFull()
    check(p5.width == 1540 and p5.height == 820 and db5.width == 1540 and db5.height == 820, 'UI-003: initial size saved')
    c5:ToggleZoom()
    check(c5:IsZoomed() and p5.width > 1540 and db5.width == 1540 and db5.height == 820,
        'UI-003: ToggleZoom expands panel without overwriting saved db.width/db.height')
    c5:ApplyFull()
    check(c5:IsZoomed() and p5.width > 1540 and db5.width == 1540 and db5.height == 820,
        'UI-003: ApplyFull while zoomed preserves zoomed geometry and pre-zoom db dimensions')
    local p5Reload = F.widget(UIParent)
    local c5Reload = ns.Window.Attach(p5Reload, nil, nil, { getWindowDB = function() return db5 end })
    c5Reload:ApplyFull()
    check(p5Reload.width == 1540 and p5Reload.height == 820,
        'UI-003: simulated /reload while zoomed restores saved pre-zoom dimensions cleanly')
    c5:ToggleZoom()
    check(not c5:IsZoomed() and p5.width == 1540 and p5.height == 820 and db5.width == 1540 and db5.height == 820,
        'UI-003: unzoom restores pre-zoom dimensions')

    -- UI-004: OnSizeChanged ignores resize when panel._mmMinimized or panel._mmSuppressResizeLayout is set
    p5._mmMinimized = true
    p5:SetSize(792, 46)
    check(db5.width == 1540 and db5.height == 820,
        'UI-004: OnSizeChanged does not clobber db.width/db.height when panel._mmMinimized is true')
    p5._mmMinimized = false
    p5._mmSuppressResizeLayout = true
    p5:SetSize(412, 46)
    p5._mmSuppressResizeLayout = false
    check(db5.width == 1540 and db5.height == 820,
        'UI-004: OnSizeChanged does not clobber db.width/db.height when panel._mmSuppressResizeLayout is true')

    -- UI-025: LayoutTable skips scrollBox:FullUpdate on cache hits, tracks cardMode, and refreshes baseWidths on column swaps
    local fullUpdates, forEachCalls, cardLayoutCalls = 0, 0, 0
    local cellA, cellB = F.widget(), F.widget()
    local row25 = { cells = { cellA, cellB } }
    local tbl25 = {
        columns = { { key = 'name', width = 100 }, { key = 'val', width = 60 } },
        colX = {},
        headerBar = F.widget(),
        headerBtns = { F.widget(), F.widget() },
        layoutCardRow = function() cardLayoutCalls = cardLayoutCalls + 1 end,
    }
    tbl25.scrollBox = {
        FullUpdate = function() fullUpdates = fullUpdates + 1 end,
        ForEachFrame = function(_, fn) forEachCalls = forEachCalls + 1; fn(row25) end,
    }
    ns.Window.LayoutTable(tbl25, 260, 1)
    check(fullUpdates == 1 and forEachCalls == 1 and tbl25.columns[1].width == 186,
        'UI-025: initial LayoutTable miss invokes FullUpdate once and lays out columns')
    -- Exact cache hit skips scrollBox:FullUpdate while still running ForEachFrame
    ns.Window.LayoutTable(tbl25, 260, 1)
    check(fullUpdates == 1 and forEachCalls == 2,
        'UI-025: exact LayoutTable cache hit skips scrollBox:FullUpdate (got ' .. tostring(fullUpdates) .. ')')
    -- Flipping tbl.cardMode at the exact same width invalidates cache and runs card layout
    tbl25.cardMode = true
    ns.Window.LayoutTable(tbl25, 260, 1)
    check(fullUpdates == 2 and cardLayoutCalls == 1,
        'UI-025: toggling tbl.cardMode at same width invalidates cache and runs layoutCardRow')
    tbl25.cardMode = false
    ns.Window.LayoutTable(tbl25, 260, 1)
    check(fullUpdates == 3 and cellA.width == 186,
        'UI-025: toggling tbl.cardMode back to false invalidates cache and restores cell layout')
    -- Swapping tbl.columns without clearing tbl.baseWidths rebuilds baseWidths on firstCol change
    tbl25.columns = { { key = 'item', width = 120 }, { key = 'price', width = 80 } }
    ns.Window.LayoutTable(tbl25, 260, 1)
    check(tbl25.baseWidths[1] == 120 and tbl25.baseWidths[2] == 80 and tbl25.columns[2].width == 80,
        'UI-025: swapping tbl.columns without clearing baseWidths rebuilds baseWidths from new columns')
    -- Changing #columns also rebuilds baseWidths cleanly
    tbl25.columns = { tbl25.columns[1], { key = 'mid', width = 40 }, { key = 'tail', width = 50 } }
    tbl25.columns[1].width = 120
    ns.Window.LayoutTable(tbl25, 300, 1)
    check(#tbl25.baseWidths == 3 and tbl25.baseWidths[2] == 40 and tbl25.baseWidths[3] == 50,
        'UI-025: changing column count rebuilds baseWidths to match new #columns')

    -- UI-024: CreateOpacityControl passes noRegister = true to inner NineApple surfaces
    local origThemeOp = ns.Theme
    local origCFOp = _G.CreateFrame
    local nineOptsSeen = {}
    _G.CreateFrame = function(ft, nm, par)
        local w = F.widget(par)
        w.frameType = ft
        function w:CreateTexture() local t = F.widget(self); function t:SetTexture() end; function t:SetVertexColor() end; function t:SetColorTexture() end; return t end
        function w:CreateFontString() local fs = F.widget(self); function fs:SetText() end; function fs:SetTextColor() end; return fs end
        function w:SetThumbTexture() end; function w:SetValue() end; function w:GetValue() return 100 end
        function w:SetMinMaxValues() end; function w:SetValueStep() end; function w:SetObeyStepOnDrag() end; function w:SetOrientation() end
        return w
    end
    ns.Theme = {
        NineApple = function(_, _, _, _, opts)
            nineOptsSeen[#nineOptsSeen + 1] = opts
            return { SetFill = function() end, SetStroke = function() end }
        end,
        RegisterWidget = function() end,
    }
    local opP = _G.CreateFrame('Frame', nil, UIParent)
    ns.Window.CreateOpacityControl(opP, _G.CreateFrame('Button', nil, opP))
    check(#nineOptsSeen == 4, 'UI-024: CreateOpacityControl creates 4 inner NineApple surfaces (popover + 3 presets)')
    for i = 1, #nineOptsSeen do
        check(type(nineOptsSeen[i]) == 'table' and nineOptsSeen[i].noRegister == true,
            'UI-024: CreateOpacityControl passes noRegister=true to inner NineApple #' .. i)
    end
    ns.Theme = origThemeOp
    _G.CreateFrame = origCFOp

    -- UI-096: Window.Attach effectiveDefaultW() consistency with minWidthAdj + MakeDragHandle captures left0/top0 after onDragStart
    local p96, g96 = F.widget(UIParent), F.widget(UIParent)
    local db96 = {}
    local c96 = ns.Window.Attach(p96, g96, nil, { getWindowDB = function() return db96 end, defaultW = 1400, defaultH = 800 })
    c96:SetMinWidthAdjustment(120, true)
    local prefW96 = c96:GetPreferredDefaultSize()
    check(prefW96 == 1520, 'UI-096: GetPreferredDefaultSize uses effectiveDefaultW() (defaultW + minWidthAdj = 1520), got ' .. tostring(prefW96))
    g96:Fire('OnMouseDown', 'RightButton')
    check(p96.width == 1520 and db96.width == 1520, 'UI-096: Right-click reset uses effectiveDefaultW() = 1520')

    local dragTgt = F.widget(UIParent)
    dragTgt:SetSize(200, 100)
    dragTgt.left, dragTgt.top = 100, 500
    function dragTgt:GetLeft() return self.left end
    function dragTgt:GetTop() return self.top end
    function dragTgt:GetEffectiveScale() return 1 end
    function dragTgt:GetScale() return 1 end
    local dragPts = {}
    function dragTgt:ClearAllPoints() dragPts = {} end
    function dragTgt:SetPoint(pt, rel, rpt, x, y) dragPts[#dragPts + 1] = { pt, rel, rpt, x, y } end
    local origCur96 = _G.GetCursorPosition
    _G.GetCursorPosition = function() return 300, 400 end
    ns.Window.MakeDragHandle(dragTgt, dragTgt, nil, {
        onDragStart = function(t)
            t.left, t.top = 260, 620
        end,
    })
    dragTgt:Fire('OnDragStart')
    check(dragPts[1] and dragPts[1][4] == 260 and dragPts[1][5] == 620,
        'UI-096: MakeDragHandle captures left0/top0 AFTER onDragStart(target) repositions target')
    dragTgt:Fire('OnDragStop')
    _G.GetCursorPosition = origCur96
end
print('WP5 window: '..F.count..' assertions, 0 failures')
