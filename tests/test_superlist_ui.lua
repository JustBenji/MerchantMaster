local S=((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./")
MerchantMasterDB={superListColumns={hidden={wowheadURL=true},order={'name','cdSort','knownSort'}}}
local ns, frames, hostEnv = dofile(S .. 'host_fixture.lua')
local TOTAL_RECIPES = #ns.RecipeStats.GetCatalog()
local n=0
local function check(ok,msg) n=n+1; assert(ok,msg) end
local function plain(value) return (value:gsub('|c%x%x%x%x%x%x%x%x', ''):gsub('|r', '')) end
local app, provider=ns.app,ns.SuperList
local tbl=app.ui.recipesTable
check(#tbl.columns==19 and tbl.columns[2].key=='cdSort','startup uses the saved hidden column and order')
check(provider.ResetColumns(),'reset restores a column hidden at startup')
check(tbl.headerBtns[20] and tbl.headerBtns[20]:IsShown(),'reset shows the startup-hidden Wowhead header')
check(#tbl.columns==20,'Super List has the twenty unified columns')
local keys={'name','knownSort','cdSort','ownedOutputQty','listed','goodScore','buyCostCopper','craftCost','unitAH','salesPerDay','turnoverPerDay','demandSort','profit','requiredSkill','skillupSort','sourceLabel','sourceCost','repSort','bisSort','wowheadURL'}
local widths={128,48,34,34,40,104,62,62,62,58,66,48,64,54,74,48,66,46,40,28}
for i,key in ipairs(keys) do
    check(tbl.columns[i].key==key,'column identity '..key)
    check((tbl.baseWidths and tbl.baseWidths[i] or tbl.columns[i].width)==widths[i],'base width '..key)
end
check(type(provider.Cancel)=='function','pending evaluation is cancellable on hide')
check(type(provider.Invalidate)=='function','host invalidation reaches cached list')
check(app.ui.recipesView.sourceButton~=app.ui.recipeSourcesBtn,'source selection is local to Super List')
app.activeTab='recipes'; app.panel:Show(); provider.Invalidate()
-- Model the native scrollbox's bounded pool; invoke the real factory initializer.
local box=tbl.scrollBox
local pool,offset,capacity={},1,16
box._frames=pool
box.GetHeight=function() return capacity*app.ui.ROW_H end
local function render()
    if not box._dp then return end
    local items=box._dp:GetCollection()
    for i=1,math.min(capacity,#items) do
        local r=pool[i]
        if not r then r=CreateFrame('Button',nil,box); pool[i]=r end
        r:Show(); box._view._initFn(r,items[offset+i-1])
    end
    for i=math.min(capacity,#items)+1,#pool do pool[i]:Hide() end
    box._frames=pool
end
function box:SetDataProvider(dp) self._dp=dp; offset=math.min(offset,math.max(1,#dp:GetCollection()-capacity+1)); render() end
function box:FullUpdate() render() end
local queued={}
local oldAfter=C_Timer.After
C_Timer.After=function(_,fn) queued[#queued+1]=fn end
local ciScale=(os and os.getenv and (os.getenv('CI')=='true' or os.getenv('GITHUB_ACTIONS')=='true')) and 2.5 or 1.0
local oldProfile=debugprofilestop
debugprofilestop=function() return os.clock()*1000 end
local maxCallback=0
local function runCallback(fn)
    local before=os.clock()
    fn()
    local elapsed=(os.clock()-before)*1000
    if elapsed>maxCallback then
        maxCallback=elapsed
        if elapsed>4.001 then
            local info=debug.getinfo(fn,'Su')
            for i=1,info.nups do
                local name,value=debug.getupvalue(fn,i)
                if name=='fn' and type(value)=='function' then info=debug.getinfo(value,'S'); break end
            end
            print('WP6 CALLBACK '..info.short_src..':'..info.linedefined..' ms='..elapsed)
        end
    end
end
local function drain()
    local count=0
    while #queued>0 do
        runCallback(table.remove(queued,1))
        count=count+1; assert(count<10000,'no runaway jobs')
    end
    return count
end
local starts,gets,sorts,searches=0,0,0,0
local oldStart,oldGet,oldSort,oldSearch=ns.SuperListModel.Start,ns.RecipeStats.Get,ns.SuperListModel.FilterSort,app.searchAH
ns.SuperListModel.Start=function(...) starts=starts+1; return oldStart(...) end
ns.RecipeStats.Get=function(...)
    gets=gets+1; local at=os.clock(); local row=oldGet(...)
    if (os.clock()-at)*1000>3 then print('WP6 SLOW GET '..row.name..' ms='..(os.clock()-at)*1000) end
    return row
end
ns.SuperListModel.FilterSort=function(...) sorts=sorts+1; return oldSort(...) end
app.searchAH=function() searches=searches+1 end
local context={db={superListSources={},applyAHCut=true},search='',profFilter='all',unlockFilter='all',knownRecipesOnly=false,
    subCraftMode='smart',counts={},profMap={},repState={standing=4},econInfo=ns.CurrentEconomyInfo(),revision=1,charKey=app.charKey}
collectgarbage('collect')
local before=os.clock()
for i=1,40 do provider.Refresh(context) end
check(#queued==1,'event storms coalesce to one build kickoff')
drain()
local cold=(os.clock()-before)*1000
local all=box._dp:GetCollection()
check(#all== TOTAL_RECIPES,'all non-gather recipes shown without learned professions')
check(starts==1 and gets== TOTAL_RECIPES,'one incremental catalog build for event storm')
check(searches==0,'opening, evaluating and filtering issue no AH searches')
check(#pool<=capacity+4,'visible row pool bounded by capacity plus four')
do
    local savedMode = MerchantMasterDB.priceDisplayMode
    local row = pool[1]
    local data = row.data
    local profitColumn
    for index, column in ipairs(tbl.columns) do
        if column.key == 'profit' then profitColumn = index; break end
    end
    MerchantMasterDB.priceDisplayMode = 'no_copper'
    for _, value in ipairs({-49, 49}) do
        data.profit = value
        box._view._initFn(row, data)
        check(plain(row.cells[profitColumn].fs:GetText()) == '0s',
            'All Recipes signed profit rounds '..tostring(value)..'c to neutral 0s')
        local cells = row.cellGroup.cellsByKey
        check(row:GetScript('OnEnter') == nil and row.cells[profitColumn]:GetScript('OnEnter') == nil
            and cells.craftCost:GetScript('OnEnter') == nil, 'only the name cell owns the recipe tooltip')
        cells.name:GetScript('OnEnter')(cells.name)
        local tooltipProfit
        for _, line in ipairs(GameTooltip._lines or {}) do
            if line:find('Profit per output | ', 1, true) then
                tooltipProfit = line:match('Profit per output | (.*)')
            end
        end
        check(tooltipProfit and plain(tooltipProfit) == '0s',
            'All Recipes profit tooltip rounds '..tostring(value)..'c to neutral 0s')
        cells.name:GetScript('OnLeave')(cells.name)
    end
    MerchantMasterDB.priceDisplayMode = savedMode
    box._view._initFn(row, data)
end
local warm
local skillView=app.ui.recipesView
do
local allIDs={}; for _,row in ipairs(all) do check(not allIDs[row.key],'duplicate recipe identity absent'); allIDs[row.key]=true end
check(cold<=1000*ciScale,'cold completion under one second in synthetic harness')
-- The entire scheduled pipeline is checked, including the final sort callback.
check(maxCallback<=4.001*ciScale,'maximum scheduled callback under four milliseconds: '..maxCallback)
-- Record the native layout options missing from the lightweight host fixture.
local originalCreateFrame=CreateFrame
CreateFrame=function(...)
    local frame=originalCreateFrame(...)
    frame.EnableMouseWheel=function(self,value) self.mouseWheel=value end
    local createFontString=frame.CreateFontString
    frame.CreateFontString=function(self,...)
        local fs=createFontString(self,...)
        local setTextColor=fs.SetTextColor
        function fs:SetTextColor(r,g,b,a)
            self._lastColor={r,g,b,a}
            return setTextColor(self,r,g,b,a)
        end
        fs.SetWordWrap=function(self,value) self.wordWrap=value end
        fs.SetNonSpaceWrap=function(self,value) self.nonSpaceWrap=value end
        fs.SetMaxLines=function(self,value) self.maxLines=value end
        fs.SetJustifyH=function(self,value) self.justifyH=value end
        return fs
    end
    return frame
end
local first=pool[1]
for _,fr in ipairs(pool) do
    local d=fr.data
    if d and d.outputItemID and d.sellable~=false and d.isBoP~=true and not (d.recipe and d.recipe.bop==true) then
        first=fr; break
    end
end
first:Click('LeftButton')
CreateFrame=originalCreateFrame
local selected=app.selectedRecipeItemID
local framesBefore=#frames; local getsBefore=gets
offset=#all-capacity+1; render()
check(pool[capacity].data.key==all[#all].key,'last row reachable')
check(gets==getsBefore and searches==1,'scrolling does not value recipes or search the AH')
offset=1; render()
for i=1,10 do
    app.sortState.recipes.asc=i%2==0
    provider.Refresh(context); drain()
end
check(#frames==framesBefore,'repeated sorting reuses row widgets')
check(gets==getsBefore and starts==1,'warm sorting never evaluates economics')
check(app.selectedRecipeItemID==selected,'selection survives refresh and sorting')
local warmBefore=os.clock(); provider.Refresh(context); drain()
warm=(os.clock()-warmBefore)*1000
check(warm<=50*ciScale,'warm presentation within fifty milliseconds')
context.db.superListSources={vendor=true,writ=true}; provider.Refresh(context); drain()
local filtered=box._dp:GetCollection(); local seenWrit=false
for _,row in ipairs(filtered) do check(row.sourceBucket=='vendor' or row.isWrit,'Writ and vendor combine with OR'); seenWrit=seenWrit or row.isWrit end
check(seenWrit,'Writ filter includes catalog Writ recipes')
check(gets==getsBefore,'source changes reuse evaluated catalog')
context.search='zzzz-not-a-recipe'; provider.Refresh(context); drain()
check(#box._dp:GetCollection()==0,'search composes with selected sources using AND')
check(pool[1].data==nil,'hidden recycled row clears click and tooltip identity')
local searchBefore=searches; pool[1]:Click('LeftButton'); check(searches==searchBefore,'hidden row cannot search previous recipe')
context.search=''; context.db.superListSources={}; provider.Refresh(context); drain()
context.db.merchantVendorOnly=true; context.db.superListSources=nil
provider.Refresh(context); drain()
check(context.db.superListSources.merchant==true and context.db.merchantVendorOnly==false,'legacy merchant selection migrates into visible sources')
for _,row in ipairs(box._dp:GetCollection()) do check(row.sourceBucket=='merchant','migrated source applies merchant filter') end
context.db.merchantVendorOnly=true; context.db.superListSources={vendor=true}
provider.Refresh(context); drain()
check(context.db.superListSources.vendor and not context.db.superListSources.merchant and context.db.merchantVendorOnly==false,'explicit source selection survives legacy flag')
context.db.superListSources={}; provider.Refresh(context); drain()
end

do
local getsBeforeSkill=gets
local originalRefresh=app.refresh
app.refresh=function() provider.Refresh(context) end
check(skillView.skillControl and skillView.skillMin and skillView.skillMax,'skill controls exposed')
local function enter(edit,value)
    edit:SetText(value); edit:GetScript('OnEnterPressed')(edit); drain()
end
enter(skillView.skillMin,'1'); enter(skillView.skillMax,'75')
check(context.db.superListSkillMin==1 and context.db.superListSkillMax==75,'skill bounds persisted as integers')
check(#box._dp:GetCollection()>0,'valid skill range has matches')
for _,row in ipairs(box._dp:GetCollection()) do check(row.requiredSkill>=1 and row.requiredSkill<=75,'inclusive recipe skill range') end
context.db.superListSources={merchant=true,vendor=true}; context.db.bisOnly=true
provider.Refresh(context); drain()
for _,row in ipairs(box._dp:GetCollection()) do
    check(row.requiredSkill>=1 and row.requiredSkill<=75 and row.bisInfo.isBiS and (row.sourceBucket=='merchant' or row.sourceBucket=='vendor'),'skill/source/Best combine with AND')
end
enter(skillView.skillMin,'76')
check(#box._dp:GetCollection()==0 and skillView.skillError:GetText()=='Min exceeds max','inverted range reports error without swapping')
enter(skillView.skillMin,'bad'); check(context.db.superListSkillMin==76 and skillView.skillMin:GetText()=='76','invalid edit restores previous value')
enter(skillView.skillMin,'1.5'); check(context.db.superListSkillMin==76,'fraction rejected')
skillView.skillMin:SetText('99'); skillView.skillMin:GetScript('OnEscapePressed')(skillView.skillMin)
check(context.db.superListSkillMin==76 and skillView.skillMin:GetText()=='76','Escape restores previous bound')
skillView.skillMin:SetText('0'); skillView.skillMin:GetScript('OnEditFocusLost')(skillView.skillMin); drain()
check(context.db.superListSkillMin==0,'focus loss commits known zero skill')
enter(skillView.skillMin,''); enter(skillView.skillMax,'')
check(context.db.superListSkillMin==nil and context.db.superListSkillMax==nil and skillView.skillError:GetText()=='','empty removes both bounds')
check(gets==getsBeforeSkill,'skill/source/Best presentation does not revalue recipes')
context.db.superListSkillMin='2'; context.db.superListSkillMax='75'; provider.Refresh(context); drain()
check(skillView.skillMin:GetText()=='2' and skillView.skillMax:GetText()=='75' and context.db.superListSkillMin==2,'restored saved range normalized without recursive refresh')
context.db.superListSkillMin=nil; context.db.superListSkillMax=nil
context.db.superListSources={}; context.db.bisOnly=false
app.sortState.recipes.col='uniqueSellers'; app.sortState.recipes.asc=true
provider.Refresh(context); drain()
check(app.sortState.recipes.col=='profit' and not app.sortState.recipes.asc,'obsolete Sellers sort migrates to Profit descending')
app.sortState.recipes.col='bisSort'; app.sortState.recipes.asc=false; provider.Refresh(context); drain()
local sortedBest=box._dp:GetCollection()
for i=2,#sortedBest do check((sortedBest[i-1].bisSort or -math.huge)>=(sortedBest[i].bisSort or -math.huge),'Best numeric order across merged runs') end
app.sortState.recipes.col='knownSort'; app.sortState.recipes.asc=false; provider.Refresh(context); drain()
local sortedKnown=box._dp:GetCollection()
for i=2,#sortedKnown do check((sortedKnown[i-1].knownSort or -math.huge)>=(sortedKnown[i].knownSort or -math.huge),'Known numeric order across merged runs') end
app.sortState.recipes.col='listed'; app.sortState.recipes.asc=true; provider.Refresh(context); drain()
local sortedListed=box._dp:GetCollection()
for i=2,#sortedListed do
    local a,b=sortedListed[i-1].listed,sortedListed[i].listed
    if a==nil then check(b==nil,'Listed nil sorted last')
    elseif b~=nil then check(a<=b,'Listed ascending order') end
end
app.sortState.recipes.col='goodScore'; app.sortState.recipes.asc=false; provider.Refresh(context); drain()
local sortedGood=box._dp:GetCollection()
for i=2,#sortedGood do
    local a,b=sortedGood[i-1].goodScore,sortedGood[i].goodScore
    if a==nil then check(b==nil,'Why It Sells nil sorted last')
    elseif b~=nil then check(a>=b,'Why It Sells descending order') end
end
app.sortState.recipes.col='repSort'; app.sortState.recipes.asc=true; provider.Refresh(context); drain()
local sortedRep=box._dp:GetCollection()
for i=2,#sortedRep do
    local a,b=sortedRep[i-1].repSort,sortedRep[i].repSort
    if a==nil then check(b==nil,'Rep nil sorted last')
    elseif b~=nil then check(a<=b,'Rep ascending order') end
end
app.sortState.recipes.col='profit'; app.sortState.recipes.asc=false; provider.Refresh(context); drain()
app.refresh=originalRefresh
end

do
-- Verify clean Source labels across evaluated catalog rows and live rep invalidation.
local seenSource={}
local repTarget
for _,r in ipairs(box._dp:GetCollection()) do
    seenSource[r.sourceLabel]=true
    check(not tostring(r.sourceLabel or ''):find('Favor',1,true) and not tostring(r.sourceLabel or ''):find('Vendor (',1,true),
        'clean Source label has no coin/Favor text: '..tostring(r.sourceLabel))
    if r.sourceBucket=='merchant' and (r.reqRep or 0)>=6 and not repTarget then repTarget=r end
end
check(seenSource['Merchant'] and seenSource['Vendor'] and seenSource['Trainer'],'clean Source labels include Merchant, Vendor, Trainer')
check(repTarget~=nil and repTarget.repMet==false and repTarget.repLabel==ns.STANDING_NAMES[repTarget.reqRep],'rep requirement unmet at Neutral')
local getsBeforeRep=gets
context.repState={standing=8}
provider.Invalidate('rep'); provider.Refresh(context); drain()
check(gets==getsBeforeRep,'live rep invalidation patches metadata without full rebuild')
check(repTarget.repMet==true,'live rep invalidation updates repMet when standing increases')
context.repState={standing=4}
provider.Invalidate('rep'); provider.Refresh(context); drain()
end

do
-- Spy cell text colors on pool[1] without editing shared host_fixture.lua.
for _,cell in ipairs(pool[1].cells) do
    local fs=cell.fs
    if fs and not fs._wp6ColorSpy then
        fs._wp6ColorSpy=true
        local orig=fs.SetTextColor
        fs.SetTextColor=function(self,r,g,b,a)
            self._lastColor={r,g,b,a}
            return orig(self,r,g,b,a)
        end
    end
end
-- Bind a row with every optional metric, then one without them, onto the same widget.
local rich={key='rich',name='Favor recipe',prof='alchemy',requiredSkill=75,skillYellow=100,skillGreen=125,skillGray=150,skillupSort=150,ownedOutputQty=12,ownedScrollQty=2,
    known=true,knownSort=1,cdInfo={hasCooldown=false},listed=0,goodScore=45,goodShort='|cffffd200Best: Tank|r',goodFull='|cffffd200Best: Tank|r',goodPlain='Best: Tank',
    reqRep=6,repSort=6,repLabel='Honored',repMet=false,
    buyCostCopper=10000,buyCostEstimated=true,craftCost=250,unitAH=500,profit=225,salesPerDay=0,turnoverPerDay=0,
    sourceCost={known=true,currencies={[3402]=150}},sourceLabel='Merchant',sellerStatus='partial',uniqueSellers=3,
    bisInfo={hasEval=true,isBiS=true,cellText='Best'},bisSort=10001,
    salesScope='Personal',salesWindowDays=7,sellerAt=123,sellerScope='named items',sellable=true,isSlowing=true,
    wowheadURL='https://www.wowhead.com/forever/spell=123',craftAbility={},demand={heatBadge='Hot'},icon=123,rowIndex=1}
box._view._initFn(pool[1],rich)
check(pool[1].cells[2].fs:GetText()=='Yes','Known displays Yes when learned')
check(pool[1].cellGroup.cellsByKey.cdSort.fs:GetText()=='-','CD displays a hyphen when the recipe has no cooldown')
check(pool[1].cells[4].fs:GetText()=='12','Owned displays output quantity rather than scrolls')
check(pool[1].cells[5].fs:GetText()=='0','Listed displays active listing count')
check((pool[1].cells[6].fs:GetText() or ''):find('Best: Tank',1,true)~=nil,'Why It Sells displays goodShort without asterisk')
check(pool[1].cells[10].fs:GetText()==ns.Theme.FormatSalesPerDay(0),'known zero sales distinct from unknown using house formatting')
check(plain(pool[1].cells[15].fs:GetText())=='100/125/150','Y/G/Gr displays yellow/green/gray skill-up thresholds')
check(pool[1].cells[16].fs:GetText()=='Merchant','Source displays clean Merchant label')
check(pool[1].cells[17].fs:GetText()=='150 Favor','actual Favor currency shown without copper or abbreviation')
check(pool[1].cells[18].fs:GetText()=='Honored','Rep displays standing name')
check(pool[1].cells[19].fs:GetText()=='Best','Best displays existing effect-class evaluation without asterisk')
local prevLightSkin = ns.Theme.GetSkin()
ns.Theme.SetSkin('standard', true)
ns.Theme.SetMode('light')
box._view._initFn(pool[1],rich)
local lightWhy=pool[1].cells[6].fs:GetText() or ''
check(lightWhy:find('|cff9e4b00',1,true)~=nil and not lightWhy:find('|cffffd200',1,true),'Why It Sells re-themes for light mode')
local repColLight=pool[1].cells[18].fs._lastColor
check(repColLight and math.abs(repColLight[1]-0.722)<0.01 and repColLight[2]<0.1,'unmet Rep uses accessible #B8141A in light mode')
local cdColLight=pool[1].cellGroup.cellsByKey.cdSort.fs._lastColor
check(cdColLight and cdColLight[1]==0 and cdColLight[2]==0 and cdColLight[3]==0 and cdColLight[4]==1,'CD hyphen uses primary black text in light mode')
rich.known=false; rich.repMet=true
box._view._initFn(pool[1],rich)
check(pool[1].cells[2].fs:GetText()=='No','Known displays No when unlearned')
local knownColLight=pool[1].cells[2].fs._lastColor
check(knownColLight and math.abs(knownColLight[1]-0.722)<0.01 and knownColLight[2]<0.1,'unlearned Known uses accessible #B8141A in light mode')
local repMetCol=pool[1].cells[18].fs._lastColor
check(repMetCol and repMetCol[2]>repMetCol[1],'met Rep uses accentGreen')
ns.Theme.SetMode('dark')
rich.known=true; rich.repMet=false
box._view._initFn(pool[1],rich)
local cdColDark=pool[1].cellGroup.cellsByKey.cdSort.fs._lastColor
check(cdColDark and cdColDark[1]==1 and cdColDark[2]==1 and cdColDark[3]==1 and cdColDark[4]==1,'CD hyphen uses primary white text in dark mode')
check((pool[1].cells[6].fs:GetText() or ''):find('|cff',1,true)~=nil and not (pool[1].cells[6].fs:GetText() or ''):find('|cff9e4b00',1,true),'Why It Sells restores dark theme')
ns.Theme.SetSkin(prevLightSkin, true)
rich.sourceCost.copper=100
box._view._initFn(pool[1],rich)
check(pool[1].cells[17].fs:GetText()==ns.FormatMoneyCompact(100)..' + 150 Favor','explicit mixed cost remains visible for auditing')
rich.sourceCost.copper=nil; box._view._initFn(pool[1],rich)
check(type(pool[1].cells[10]:GetScript('OnEnter')) == 'function', 'the Sales per day cell has a dedicated tooltip script')
local richNameCell = pool[1].cellGroup.cellsByKey.name
richNameCell:GetScript('OnEnter')(richNameCell)
local tip=table.concat(GameTooltip._lines,' ')
check(tip:find('Your AH Sales (Floor)',1,true) and tip:find('7d personal',1,true),'sales tooltip identifies scope and window')
check(tip:find('not realized ledger revenue',1,true),'turnover tooltip states gross estimate')
check(tip:find('Why Buyers Need It',1,true) and tip:find('Reputation required',1,true) and tip:find('Hold Shift:',1,true),'tooltip includes Why Buyers Need It, Reputation required, and Shift hint')
check(not tip:find('Sellers:',1,true) and not tip:find('Seller observation:',1,true),'seller statistics absent from Super List tooltip')
check(not tip:find('Sales/day: Personal seven-day',1,true),'column header hint is not injected into row item tooltip')
pool[1].cells[20]:Click('LeftButton')
check(app.ui.wowheadModal.currentURL==rich.wowheadURL,'Wowhead button uses row spell URL in existing copy popup')
local bare={key='bare',name='No output',prof='enchanting',craftAbility={},sourceCost={known=false},sellerStatus='unavailable'}
box._view._initFn(pool[1],bare)
check(pool[1].cells[2].fs:GetText()=='No','recycling resets Known to No')
check(pool[1].cells[18].fs:GetText()=='—','recycling clears Rep to dash')
check(pool[1].cellGroup.cellsByKey.cdSort.fs:GetText()=='-','recycling clears the cooldown to a hyphen')
for _,i in ipairs({5,6,7,8,9,10,11,13,15,17,19,20}) do check(pool[1].cells[i].fs:GetText()=='n/a','recycling clears missing metric '..i) end
pool[1].cells[20]:Click('LeftButton'); check(app.ui.wowheadModal.currentURL==rich.wowheadURL,'recycled unavailable URL cannot open previous URL')
pool[1].cells[1]:GetScript('OnEnter')(pool[1].cells[1]); check(not table.concat(GameTooltip._lines,' '):find('Favor recipe',1,true),'recycled tooltip uses new identity')
-- Host hide and tab transitions stop jobs before another row is evaluated.
local searchBeforeHide=searches
provider.Invalidate(); provider.Refresh(context); table.remove(queued,1)()
local interrupted=gets; app.panel:Hide(); drain()
check(gets==interrupted,'hidden window cancels incremental jobs')
check(searches==searchBeforeHide,'no background AH searches')
end

do
collectgarbage('collect')
app.activeTab='recipes'; app.panel:Show(); provider.Invalidate(); provider.Refresh(context)
context.revision=2; context.econInfo={effectiveKey='Hardcore-Horde',label='Hardcore'}; provider.Refresh(context); drain()
check(#box._dp:GetCollection()== TOTAL_RECIPES,'replacement economy completes its own build')
local minimum=4; for _,col in ipairs(tbl.columns) do minimum=minimum+col.minWidth+5 end
check(minimum<=1430,'minimum width invariant <= 1430: '..minimum)
local available=minimum
box.GetWidth=function() return available end; tbl.headerBar.GetWidth=function() return available end
provider.Layout(available+24,600)
local right=tbl.colX[20]+tbl.columns[20].width
check(right<=available,'all columns fit measured minimum viewport with scrollbar reserved')
local getsBeforeLayout=gets
local narrow={}; for i,col in ipairs(tbl.columns) do narrow[i]=col.width end
available=minimum+600; provider.Layout(available+24,900)
check(tbl.columns[1].width>170,'Name expands first')
for i=2,20 do check(tbl.columns[i].width>narrow[i],'all columns expand proportionally '..i) end
local expanded=tbl.columns[1].width; provider.Layout(available+24,900); check(tbl.columns[1].width==expanded,'resizing is idempotent')
check(gets==getsBeforeLayout,'geometry only uses retained row data')
local expandedWidths={}; for i,col in ipairs(tbl.columns) do expandedWidths[i]=col.width end
available=minimum; provider.Layout(available+24,600)
for i,col in ipairs(tbl.columns) do
    check(col.width==col.minWidth,'minimum widths restored after shrink '..i)
    check(pool[1].cells[i]:GetWidth()==col.width and tbl.headerBtns[i]:GetWidth()==col.width,'header and visible cell widths align '..i)
end
local measure=skillView.measure
for _,index in ipairs({7,8,9,11,13,17}) do
    measure:SetText(ns.Theme.FormatMoneyText(99999999,index==13,false,'full_fixed')..(index==7 and '*' or ''))
    check(tbl.columns[index].align=='RIGHT' and tbl.columns[index].minWidth>=math.max(90,math.ceil(measure:GetStringWidth()+4)),
        'right-aligned full coin price and estimate marker fit '..index)
end
measure:SetText(ns.Theme.FormatMoneyText(-99999999,true,false,'full_fixed'))
check(tbl.columns[13].minWidth>=math.ceil(measure:GetStringWidth()+4),'negative full coin Profit fits')
available=minimum+600; provider.Layout(available+24,900)
for i,col in ipairs(tbl.columns) do check(col.width==expandedWidths[i],'shrink/expand preserves stable proportions '..i) end
-- Actual notification storms must preserve partial work and the last displayed table.
collectgarbage('collect')
context.db.superListSources={}; context.search=''; context.revision=3
local visible=box._dp:GetCollection()
provider.Refresh(context)
check(box._dp:GetCollection()==visible,'refresh keeps old rows visible while new economics load')
while gets==getsBeforeLayout and #queued>0 do table.remove(queued,1)() end
local partialGets=gets
check(partialGets>getsBeforeLayout,'new version made partial progress')
local jobStarts=starts
for i=1,20 do
    provider.Invalidate('ownership'); provider.Invalidate('snapshot'); provider.Invalidate('trainer')
    provider.Invalidate('items',{[987654321]=true}); provider.Refresh(context)
end
check(gets==partialGets and starts==jobStarts,'notifications never restart the active job')
provider.Cancel(); drain()
check(gets==partialGets,'pause cancels queued evaluation')
provider.Refresh(context); drain()
check(gets-partialGets== TOTAL_RECIPES-(partialGets-getsBeforeLayout),'reopen evaluates only unfinished recipes')
local completeGets=gets
provider.Cancel(); provider.Refresh(context); drain()
check(gets==completeGets,'completed dataset persists between opens')
collectgarbage('collect')
local store=ns.Analytics and ns.Analytics.Store
if store then
    local oldVersion,oldAccounting=store.version,store.accountingVersion
    store.accountingVersion=oldAccounting or 700
    provider.Refresh(context); drain()
    local baseGets=gets
    store.version=(oldVersion or 0)+1
    provider.Invalidate('snapshot'); provider.Refresh(context); drain()
    check(gets==baseGets,'snapshot-only ledger version cannot restart recipes')
    store.accountingVersion=store.accountingVersion+1
    provider.Refresh(context); drain()
    check(gets==baseGets+TOTAL_RECIPES,'accounting version builds replacement exactly once')
    store.version,store.accountingVersion=oldVersion,oldAccounting
    provider.Refresh(context); drain()
end
local beforeSkillGets=gets
context.profMap={alchemy=310}; provider.Invalidate('skills'); drain()
check(gets==beforeSkillGets,'sliced skill patch updates metadata without rebuilding')
local patchedAlch=false
for _,r in ipairs(box._dp:GetCollection()) do
    if r.prof=='alchemy' and r.unlock and r.unlock.playerSkill==310 then patchedAlch=true break end
end
check(patchedAlch,'sliced skill patch updates alchemy unlock playerSkill')
end

do
-- Best only moved to SEARCH & VIEW; Reset Filters / Reset All Filters buttons reset all filters in 1 refresh.
local function listContains(list, target)
    for _, item in ipairs(list or {}) do
        if item == target then return true end
    end
    return false
end
check(app.ui.bisOnlyCheck ~= nil, 'bisOnlyCheck exists in UI')
check(skillView.resetButton ~= nil and skillView.resetFiltersButton ~= nil, 'Super List Reset Filters and Reset All Filters buttons exist')
skillView.resetFiltersButton:GetScript('OnEnter')(skillView.resetFiltersButton)
check(GameTooltip._lines[1]=='Reset All Recipe Filters','sidebar reset tooltip uses the Recipe Filters label')
skillView.resetFiltersButton:GetScript('OnLeave')(skillView.resetFiltersButton)
local slControls = provider.GetSidebarControls()
check(not listContains(slControls, app.ui.bisOnlyCheck), 'GetSidebarControls excludes bisOnlyCheck after moving it to SEARCH & VIEW')
check(listContains(slControls, skillView.categoryButton), 'GetSidebarControls includes categoryButton')
check(listContains(slControls, skillView.resetFiltersButton), 'GetSidebarControls includes resetFiltersButton')
check(not listContains(app.allDynamicSidebarControls, app.ui.bisOnlyCheck), 'allDynamicSidebarControls excludes global bisOnlyCheck')
check(listContains(app.allDynamicSidebarControls, skillView.categoryButton), 'allDynamicSidebarControls registers categoryButton for tab toggling')
check(listContains(app.allDynamicSidebarControls, skillView.resetFiltersButton), 'allDynamicSidebarControls registers resetFiltersButton for tab toggling')

app.setTab('dashboard'); app.refresh(); drain()
check(not skillView.resetFiltersButton:IsShown(), 'resetFiltersButton hides on dashboard tab')
check(app.ui.bisOnlyCheck:IsShown(), 'bisOnlyCheck stays visible in SEARCH & VIEW on other tabs')

app.setTab('recipes'); app.resetSuperListFilters(); drain()
check(not skillView.resetFiltersButton:IsShown() and skillView.resetButton:IsShown() and skillView.filtersButton:IsShown(),
    'inline Reset Filters and Filters buttons show on recipes tab while legacy sidebar reset stays hidden in tools mode')
check(#box._dp:GetCollection() == TOTAL_RECIPES, 'all 2057 recipes shown before Reset Filters checks')

local function applyAllNonDefaultFilters()
    MerchantMasterDB.profFilter = 'alchemy'
    MerchantMasterDB.unlockFilter = 'unlocked'
    MerchantMasterDB.knownRecipesOnly = true
    MerchantMasterDB.bisOnly = true
    MerchantMasterDB.craftableFilter = 'craftable'
    MerchantMasterDB.demandFilter = 'fast'
    MerchantMasterDB.sellableFilter = 'profitable'
    MerchantMasterDB.superListSources = { vendor = true }
    MerchantMasterDB.superListItemCategory = 'equipment'
    MerchantMasterDB.superListSkillMin = 50
    MerchantMasterDB.superListSkillMax = 200
    app.ui.searchBox:SetText('viridian')
    app.refresh(); drain()
    check(#box._dp:GetCollection() < TOTAL_RECIPES, 'active filters + search narrow Super List before reset')
end

local function assertAllFiltersReset(label)
    check(MerchantMasterDB.profFilter == 'all', label .. ': profFilter reset')
    check(MerchantMasterDB.unlockFilter == 'all', label .. ': unlockFilter reset')
    check(MerchantMasterDB.knownRecipesOnly == false, label .. ': knownRecipesOnly reset')
    check(MerchantMasterDB.bisOnly == false, label .. ': bisOnly reset')
    check(MerchantMasterDB.craftableFilter == 'all', label .. ': craftableFilter reset')
    check(MerchantMasterDB.demandFilter == 'all', label .. ': demandFilter reset')
    check(MerchantMasterDB.sellableFilter == 'all', label .. ': sellableFilter reset')
    check(next(MerchantMasterDB.superListSources or {}) == nil, label .. ': superListSources cleared')
    check(MerchantMasterDB.superListItemCategory == 'all', label .. ': superListItemCategory reset')
    check(MerchantMasterDB.superListSkillMin == nil and MerchantMasterDB.superListSkillMax == nil, label .. ': skill range cleared')
    check(app.ui.searchBox:GetText() == '', label .. ': searchBox cleared')
    check(skillView.skillMin:GetText() == '' and skillView.skillMax:GetText() == '' and skillView.skillError:GetText() == '',
        label .. ': skill edit boxes and error cleared')
    check(#box._dp:GetCollection() == TOTAL_RECIPES, label .. ': all 2057 recipes restored')
end

applyAllNonDefaultFilters()
local getsBeforeReset1 = gets
skillView.resetButton:Click('LeftButton'); drain()
check(gets == getsBeforeReset1, 'top bar Reset Filters button triggers zero recipe re-evaluation')
assertAllFiltersReset('top bar Reset Filters')

applyAllNonDefaultFilters()
local getsBeforeReset2 = gets
skillView.resetFiltersButton:Click('LeftButton'); drain()
check(gets == getsBeforeReset2, 'sidebar Reset All Filters button triggers zero recipe re-evaluation')
assertAllFiltersReset('sidebar Reset All Filters')

-- Sidebar min-height clearance (MIN_H=730 -> sidebar=604px -> shopCard top at -546)
local resetPt = skillView.resetFiltersButton._points and skillView.resetFiltersButton._points[1]
local resetBottom = (resetPt and resetPt[5] or 0) - skillView.resetFiltersButton:GetHeight()
check(resetBottom >= -540, 'resetFiltersButton clears shopCard at MIN_H=730: bottom=' .. tostring(resetBottom))

-- Focus-loss commit during Reset Filters should not fire a duplicate refresh
local sortsBeforeBaseline = sorts
MerchantMasterDB.superListSkillMin = 50
app.refresh(); drain()
local sortsPerPresent = sorts - sortsBeforeBaseline
check(sortsPerPresent > 0, 'baseline skill filter triggers one chunked FilterSort presentation')
local origClearFocus = skillView.skillMin.ClearFocus
local focusedMin = true
skillView.skillMin.ClearFocus = function(self)
    if focusedMin then
        focusedMin = false
        local onLost = self:GetScript('OnEditFocusLost')
        if onLost then onLost(self) end
    end
end
skillView.skillMin:SetText('120')
local refreshCount, providerRefreshCount = 0, 0
local origAppRefresh = app.refresh
local origProviderRefresh = provider.Refresh
app.refresh = function(...)
    refreshCount = refreshCount + 1
    return origAppRefresh(...)
end
provider.Refresh = function(...)
    providerRefreshCount = providerRefreshCount + 1
    return origProviderRefresh(...)
end
local sortsBeforeFocusReset = sorts
skillView.resetButton:Click('LeftButton'); drain()
app.refresh = origAppRefresh
provider.Refresh = origProviderRefresh
skillView.skillMin.ClearFocus = origClearFocus
check(refreshCount == 1, 'Reset Filters with uncommitted focused skill input calls app.refresh only once: ' .. refreshCount)
check(providerRefreshCount == 1, 'Reset Filters with uncommitted focused skill input calls provider.Refresh only once: ' .. providerRefreshCount)
check(sorts == sortsBeforeFocusReset, 'Reset Filters with uncommitted focused skill input hits LRU cache with 0 FilterSort re-runs')
check(skillView.skillMin:GetText() == '' and MerchantMasterDB.superListSkillMin == nil, 'uncommitted skill input cleared cleanly')
end

do
-- Shift-hold quick-add mode: stepper -/qty/+, Shift-Left/Right-Click, 0 AH searches, header badge, [Nx] prefix
app.clearCraftingOrderQueue(); drain()
render()
local shopLbl = (skillView.shopButton._mmLabel and skillView.shopButton._mmLabel:GetText()) or skillView.shopButton:GetText()
check(shopLbl == 'Shopping List', 'shopButton text stays strictly Shopping List: ' .. tostring(shopLbl))
check(skillView.shiftBadge ~= nil and not skillView.shiftBadge:IsShown(), 'shiftBadge hidden when Shift not active')
local firstRowData = pool[1].data
check(firstRowData ~= nil, 'first row bound before Shift mode test')
local searchesBeforeShift = searches
local oldShiftFn = _G.IsShiftKeyDown
_G.IsShiftKeyDown = function() return true end
provider.SetShiftMode(true)
check(skillView.shiftBadge:IsShown(), 'shiftBadge visible in Shift quick-add mode')
check(pool[1].shiftStepper ~= nil and pool[1].shiftStepper:IsShown(), 'row stepper visible in Shift mode')
check(not pool[1].cells[19]:IsShown() and not pool[1].cells[20]:IsShown(), 'Best and WH cells hidden behind stepper in Shift mode')
check(pool[1].shiftStepper.qtyFs:GetText() == '0', 'stepper qty starts at 0')
check(pool[1].stripe._colorTexture and pool[1].stripe._colorTexture[3] > 0.5, 'unqueued row has subtle blue stripe in Shift mode')
pool[1].shiftStepper.plusBtn:Click('LeftButton')
check(app.getRecipeShoppingQty(firstRowData) == 1 and pool[1].shiftStepper.qtyFs:GetText() == '1', 'stepper + LeftClick adds 1')
check(pool[1].stripe._colorTexture and pool[1].stripe._colorTexture[2] > pool[1].stripe._colorTexture[1], 'queued row turns green stripe in Shift mode')
pool[1].shiftStepper.plusBtn:Click('RightButton')
check(app.getRecipeShoppingQty(firstRowData) == 6 and pool[1].shiftStepper.qtyFs:GetText() == '6', 'stepper + RightClick adds 5')
pool[1].shiftStepper.minusBtn:Click('LeftButton')
check(app.getRecipeShoppingQty(firstRowData) == 5 and pool[1].shiftStepper.qtyFs:GetText() == '5', 'stepper - LeftClick subtracts 1')
pool[1].shiftStepper.minusBtn:Click('RightButton')
check(app.getRecipeShoppingQty(firstRowData) == 0 and pool[1].shiftStepper.qtyFs:GetText() == '0', 'stepper - RightClick removes all')
pool[1].cells[1]:Click('LeftButton')
check(app.activeTab == 'recipes' and app.getRecipeShoppingQty(firstRowData) == 1, 'Shift-Left-Click on cell stays on All Recipes and adds 1')
pool[1].cells[1]:Click('RightButton')
check(app.activeTab == 'recipes' and app.getRecipeShoppingQty(firstRowData) == 0, 'Shift-Right-Click on cell subtracts 1 back to 0')
check(searches == searchesBeforeShift, 'Shift quick-add issues 0 AH searches')
pool[1].shiftStepper.plusBtn:Click('LeftButton')
pool[1].shiftStepper.plusBtn:Click('LeftButton')
_G.IsShiftKeyDown = oldShiftFn
provider.SetShiftMode(false)
check(not skillView.shiftBadge:IsShown() and not pool[1].shiftStepper:IsShown(), 'Shift release hides shiftBadge and row stepper')
check(pool[1].cells[19]:IsShown() and pool[1].cells[20]:IsShown(), 'Shift release restores Best and WH cells')
check((pool[1].cells[1].fs:GetText() or ''):find('[2x]', 1, true) ~= nil, 'Queued recipe displays green [2x] prefix on Name when Shift released')
app.clearCraftingOrderQueue(); drain()
check((pool[1].cells[1].fs:GetText() or ''):find('[2x]', 1, true) == nil, 'Clearing queue repaints Name without [2x] prefix')
end

C_Timer.After=oldAfter; debugprofilestop=oldProfile
check(maxCallback<=4.001,'full pipeline retains callback budget after filters and economy replacement')
ns.SuperListModel.Start=oldStart; ns.RecipeStats.Get=oldGet; ns.SuperListModel.FilterSort=oldSort; app.searchAH=oldSearch

do
    local name, itemID
    app.searchAH=function(term,_,id) name,itemID=term,id end
    local frame=CreateFrame('Button',nil,box)
    box._view._initFn(frame,{key='transmute-output',name='Transmute: Arcanite',outputItemID=12360})
    frame:Click('LeftButton')
    check(name=='Arcanite Bar' and itemID==12360,'an uncached transmute searches by its catalog output name')
    name,itemID=nil,nil
    box._view._initFn(frame,{key='unknown-output',name='Spell Name',outputItemID=99004403})
    frame:Click('LeftButton')
    check(not name and itemID==99004403 and ns.pendingItemLoads[99004403],
        'an unresolved output requests item data and forwards its ID so searchAH can cancel the previous search')
    app.searchAH=oldSearch
end

-- Phase 2 + Phase 3: Recipe cooldowns, shared Alchemy Transmute cooldowns, Salt Shaker, and Shift stepper guards
do
    local entryBySpell = {}
    for _, entry in ipairs(ns.RecipeStats.GetCatalog()) do
        if entry.recipe and entry.recipe.spellID then entryBySpell[entry.recipe.spellID] = entry end
    end
    local arcEntry = entryBySpell[17187]
    local eleEntry = entryBySpell[25146]
    local arcanite = arcEntry and arcEntry.recipe
    local undeath = entryBySpell[17563] and entryBySpell[17563].recipe
    local legionite = entryBySpell[1317279] and entryBySpell[1317279].recipe
    local ironToGold = entryBySpell[11479] and entryBySpell[11479].recipe
    local mithrilToTruesilver = entryBySpell[11480] and entryBySpell[11480].recipe
    local airToFire = entryBySpell[17559] and entryBySpell[17559].recipe
    local elemFire = eleEntry and eleEntry.recipe
    local mooncloth = entryBySpell[18560] and entryBySpell[18560].recipe
    local ruggedHide = entryBySpell[19047] and entryBySpell[19047].recipe
    local refinedSalt = entryBySpell[19566] and entryBySpell[19566].recipe
    check(arcanite and undeath and legionite and ironToGold and mithrilToTruesilver and airToFire and elemFire and mooncloth and ruggedHide and refinedSalt,
        'all expected cooldown recipes present in catalog')
    check(refinedSalt.outputItemID == 15409 and refinedSalt.toolItemID == 15846 and refinedSalt.recipeItemID == 15846
        and refinedSalt.prof == 'leatherworking' and refinedSalt.skill == 250,
        'Refined Deeprock Salt uses Salt Shaker (15846) under Leatherworking (250)')
    check(ns.GetRecipeBaseCooldown(ruggedHide) == nil and ns.GetRecipeCooldownInfo(ruggedHide) == nil,
        'Cured Rugged Hide (19047) has no cooldown')

    local ch = ns.activeChar or app.char
    local savedKnown = {}
    local cooldownSpells = {17187, 17563, 1317279, 11479, 11480, 17559, 25146, 18560, 19566}
    for _, sid in ipairs(cooldownSpells) do
        savedKnown[sid] = ch.knownSpells and ch.knownSpells[sid]
    end
    local savedCD = ch.cooldowns
    local savedCDGroups = ch.cooldownGroups
    local oldGetSpellCooldown = _G.GetSpellCooldown
    local oldGetItemCooldown = _G.GetItemCooldown
    local oldGetItemInfo = C_Item.GetItemInfo
    local oldGetRecipeCooldown = _G.C_TradeSkillUI and _G.C_TradeSkillUI.GetRecipeCooldown
    local oldCSpellGet = _G.C_Spell and _G.C_Spell.GetSpellCooldown
    local oldGetProfs = _G.GetProfessions
    local oldGetProfInfo = _G.GetProfessionInfo

    _G.GetProfessions = function() return 1, 2, nil, nil, 3, nil end
    _G.GetProfessionInfo = function(idx)
        if idx == 1 then return "Alchemy", 136240, 300, 300, 0, 0, 171 end
        if idx == 2 then return "Tailoring", 136249, 250, 300, 0, 0, 197 end
        if idx == 3 then return "Leatherworking", 133611, 250, 300, 0, 0, 165 end
    end
    if ns.ResetEval then ns.ResetEval() end

    ch.knownSpells = ch.knownSpells or {}
    ch.knownSpells[17187] = true
    ch.knownSpells[25146] = true
    ch.knownSpells[18560] = true
    ch.knownSpells[19047] = true
    ch.knownSpells[17563] = nil
    ch.knownSpells[1317279] = nil
    ch.knownSpells[11479] = true
    ch.knownSpells[11480] = true
    ch.cooldowns = {}
    ch.cooldownGroups = {}

    local activeSpells = {}
    local activeItems = {}
    _G.GetSpellCooldown = function(sid)
        local rem = activeSpells[sid]
        if rem then return (GetTime() - 10), rem + 10 end
        return 0, 0
    end
    _G.GetItemCooldown = function(iid)
        local rem = activeItems[iid]
        if rem then return (GetTime() - 5), rem + 5 end
        return 0, 0
    end
    if _G.C_TradeSkillUI then _G.C_TradeSkillUI.GetRecipeCooldown = nil end
    if _G.C_Spell then _G.C_Spell.GetSpellCooldown = nil end

    local readyInfo = ns.GetRecipeCooldownInfo(arcanite)
    check(readyInfo and readyInfo.hasCooldown and readyInfo.baseSeconds == 169200
        and readyInfo.nominalSeconds == 172800 and readyInfo.windowLabel == '48h'
        and math.abs(readyInfo.maxPerDay - 0.5) < 0.001
        and readyInfo.sharedGroup == 'alchemy_transmute' and readyInfo.isShared == true
        and readyInfo.available == true and readyInfo.availableLabel == 'Yes',
        'Transmute: Arcanite reports 48h shared cooldown and ready state')

    local elemReady = ns.GetRecipeCooldownInfo(elemFire)
    check(elemReady and elemReady.windowLabel == '10m' and elemReady.sharedGroup == nil and elemReady.isShared == false,
        'Transmute: Elemental Fire (10m) is independent with no sharedGroup')
    local moonReady = ns.GetRecipeCooldownInfo(mooncloth)
    check(moonReady and moonReady.windowLabel == '4d' and moonReady.sharedGroup == nil and moonReady.available == true,
        'Mooncloth (4d) is independent with no sharedGroup')

    -- Arcanite locks only shared transmutes.
    activeSpells[17187] = 36000
    local arcCD = ns.GetRecipeCooldownInfo(arcanite)
    local undCD = ns.GetRecipeCooldownInfo(undeath)
    local legCD = ns.GetRecipeCooldownInfo(legionite)
    local irnCD = ns.GetRecipeCooldownInfo(ironToGold)
    local mitCD = ns.GetRecipeCooldownInfo(mithrilToTruesilver)
    local eleCD = ns.GetRecipeCooldownInfo(elemFire)
    local mooCD = ns.GetRecipeCooldownInfo(mooncloth)
    check(arcCD.onCooldown == true and arcCD.available == false and arcCD.availableLabel == 'No',
        'Active Arcanite timer marks 17187 onCooldown')
    check(undCD.onCooldown and legCD.onCooldown and undCD.sharedGroup == 'alchemy_transmute'
        and legCD.sharedGroup == 'alchemy_transmute', 'Arcanite cooldown locks Undeath to Water and Legionite')
    for _, info in ipairs({irnCD, mitCD}) do
        check(info.baseSeconds == 3600 and info.sharedGroup == nil and info.isShared == false and info.available,
            'One-hour transmute stays ready during Arcanite cooldown')
    end
    activeSpells[11479] = 1800
    check(ns.GetRecipeCooldownInfo(ironToGold).onCooldown and ns.GetRecipeCooldownInfo(mithrilToTruesilver).available,
        'Iron to Gold does not lock Mithril to Truesilver')
    activeSpells[11479], activeSpells[11480] = nil, 1800
    check(ns.GetRecipeCooldownInfo(mithrilToTruesilver).onCooldown and ns.GetRecipeCooldownInfo(ironToGold).available,
        'Mithril to Truesilver does not lock Iron to Gold')
    activeSpells[11480] = nil
    check(eleCD.onCooldown == false and eleCD.available == true and mooCD.onCooldown == false and mooCD.available == true,
        'Independent recipes 25146 (10m) and 18560 (4d) remain CD: Yes')
    check(tonumber(ch.cooldowns[17187]) ~= nil and tonumber(ch.cooldownGroups.alchemy_transmute) ~= nil,
        'Active shared cooldown persists in char.cooldowns and char.cooldownGroups')

    -- Salt Shaker 15846 item ownership + cooldown maps onto Refined Deeprock Salt 19566 (not Cured Rugged Hide 19047)
    local savedSaltShakerBag = ch.bags and ch.bags['Salt Shaker']
    ch.bags = ch.bags or {}
    ch.bags['Salt Shaker'] = nil
    ch.knownSpells[19566] = nil
    if ns.ResetEval then ns.ResetEval() end
    check(ns.IsRecipeKnown(refinedSalt) == false, 'Refined Deeprock Salt requires owning Salt Shaker')
    ch.bags['Salt Shaker'] = 1
    if ns.ResetEval then ns.ResetEval() end
    local saltReady = ns.GetRecipeCooldownInfo(refinedSalt)
    check(ns.IsRecipeKnown(refinedSalt) == true and saltReady and saltReady.available == true and saltReady.windowLabel == '72h',
        'Owning Salt Shaker at LW 250 marks Refined Deeprock Salt known and ready (72h)')
    activeItems[15846] = 7200
    local saltCD = ns.GetRecipeCooldownInfo(refinedSalt)
    local hideCD = ns.GetRecipeCooldownInfo(ruggedHide)
    check(saltCD.onCooldown == true and saltCD.sharedGroup == nil and saltCD.windowLabel == '72h',
        'Salt Shaker 15846 cooldown marks Refined Deeprock Salt 19566 onCooldown')
    check(hideCD == nil,
        'Salt Shaker 15846 cooldown leaves Cured Rugged Hide 19047 without a cooldown')
    activeItems[15846] = nil
    ch.bags['Salt Shaker'] = savedSaltShakerBag

    -- Row binding & tooltip assertions for cooldown recipes
    local cdCtx = { db = context.db, search = '', profFilter = 'all', unlockFilter = 'all', knownRecipesOnly = false,
        subCraftMode = 'smart', ownedCounts = {}, profMap = { alchemy = 300 }, repState = { standing = 4 }, econInfo = context.econInfo, revision = 99 }
    C_Item.GetItemInfo = function(id)
        if id == 3577 then return 'Gold Bar' end
        if id == 6037 then return 'Truesilver Bar' end
        return oldGetItemInfo(id)
    end
    cdCtx.ownedCounts['Gold Bar'] = 3
    local ironRow = ns.RecipeStats.Get(ironToGold, cdCtx)
    local mithrilRow = ns.RecipeStats.Get(mithrilToTruesilver, cdCtx)
    check(ironRow.name == 'Transmute: Iron to Gold' and mithrilRow.name == 'Transmute: Mithril to Truesilver',
        'Transmutes display their recipe names when the native item API returns bar names')
    check(ironRow.ownedOutputQty == 3, 'Iron to Gold counts Gold Bar inventory by item name')
    local goldRows = ns.SuperListModel.FilterSort({ironRow, mithrilRow}, {search='Gold Bar'}, {})
    check(#goldRows == 1 and goldRows[1] == ironRow, 'Searching Gold Bar finds Transmute: Iron to Gold')
    C_Item.GetItemInfo = oldGetItemInfo
    local arcRow = ns.RecipeStats.Get(arcanite, cdCtx)
    local elemRow = ns.RecipeStats.Get(elemFire, cdCtx)
    check(arcRow.cdSort > 1 and elemRow.cdSort == 0, 'cdSort ranks ready (0) before active cooldown (>1)')
    box._view._initFn(pool[1], arcRow)
    check(not (pool[1].cells[1].fs:GetText() or ''):find('CD:', 1, true),
        'Name cell omits inline CD badge after moving to dedicated CD column')
    check((pool[1].cells[3].fs:GetText() or '') == '10h',
        'On-cooldown recipe displays remaining hours in CD cell, got ' .. tostring(pool[1].cells[3].fs:GetText()))
    local arcCdCol = pool[1].cells[3].fs._lastColor
    check(arcCdCol and arcCdCol[1] > arcCdCol[2], 'On-cooldown CD cell uses red text')
    pool[1].cells[1]:GetScript('OnEnter')(pool[1].cells[1])
    local cdTipOn = table.concat(GameTooltip._lines, ' ')
    check(cdTipOn:find('Item:' .. tostring(arcanite.outputItemID), 1, true) ~= nil,
        'Row hover triggers native GameTooltip:SetItemByID for output item')
    check(cdTipOn:find('(Shared Alchemy Transmute CD)', 1, true) ~= nil and cdTipOn:find('Cooldown Available', 1, true) ~= nil,
        'Shared Transmute tooltip displays Shared Alchemy Transmute CD and Cooldown Available')

    -- Shift quick-add catalog caps cooldown recipe at 1 and blocks conflicting shared transmute
    local oldShiftFn2 = _G.IsShiftKeyDown
    _G.IsShiftKeyDown = function() return true end
    provider.SetShiftMode(true)
    app.clearCraftingOrderQueue()
    box._view._initFn(pool[1], arcRow)
    pool[1].shiftStepper.plusBtn:Click('LeftButton')
    pool[1].shiftStepper.plusBtn:Click('LeftButton')
    check(app.getRecipeShoppingQty(arcanite) == 1, 'Shift stepper caps cooldown craft at 1')
    local blockedShared = app.adjustRecipeShoppingQty(airToFire, 1)
    check(blockedShared == 0 and app.getRecipeShoppingQty(airToFire) == 0,
        'All Recipes Shift catalog blocks queueing conflicting shared Transmute Air to Fire')
    local allowedIndep = app.adjustRecipeShoppingQty(elemFire, 1)
    check(allowedIndep == 1 and app.getRecipeShoppingQty(elemFire) == 1,
        'All Recipes Shift catalog allows independent Transmute Elemental Fire alongside Arcanite')
    for _, recipe in ipairs({ironToGold, mithrilToTruesilver, elemFire}) do
        app.adjustRecipeShoppingQty(recipe, 1)
        app.adjustRecipeShoppingQty(recipe, 1)
        check(app.getRecipeShoppingQty(recipe) > 1, recipe.name .. ' can queue more than one batch')
    end
    app.clearCraftingOrderQueue()
    _G.IsShiftKeyDown = oldShiftFn2
    provider.SetShiftMode(false)

    -- Clearing live cooldown marks shared group ready again
    activeSpells[17187] = nil
    local arcCleared = ns.GetRecipeCooldownInfo(arcanite)
    check(arcCleared.onCooldown == false and arcCleared.available == true and ch.cooldownGroups.alchemy_transmute == nil,
        'Expired live cooldown clears char.cooldownGroups and restores ready state')
    ns.RecipeStats.PatchMeta({ arcRow, elemRow }, cdCtx)
    check(arcRow.cdSort == 0, 'PatchMeta updates cdSort to 0 when cooldown clears')
    box._view._initFn(pool[1], arcRow)
    check((pool[1].cells[3].fs:GetText() or '') == 'R',
        'Ready cooldown recipe displays R in dedicated CD cell, got ' .. tostring(pool[1].cells[3].fs:GetText()))
    local readyCdCol = pool[1].cells[3].fs._lastColor
    check(readyCdCol and readyCdCol[2] > readyCdCol[1], 'Ready CD cell uses green text')

    -- Enchanting recipe without outputItemID falls back to SetSpellByID / spell: hyperlink
    local enchSpellRec
    for _, entry in ipairs(ns.RecipeStats.GetCatalog()) do
        if entry.recipe and not entry.recipe.outputItemID and entry.recipe.spellID then
            enchSpellRec = entry.recipe
            break
        end
    end
    if enchSpellRec then
        local enchRow = ns.RecipeStats.Get(enchSpellRec, cdCtx)
        box._view._initFn(pool[1], enchRow)
        pool[1].cells[1]:GetScript('OnEnter')(pool[1].cells[1])
        local enchTip = table.concat(GameTooltip._lines, ' ')
        check(enchTip:find('spell:' .. tostring(enchSpellRec.spellID), 1, true) ~= nil,
            'Recipe without outputItemID uses spell: tooltip hyperlink')
    end

    box._view._initFn(pool[1], elemRow)
    pool[1].cells[1]:GetScript('OnEnter')(pool[1].cells[1])
    check(table.concat(GameTooltip._lines, ' '):find('(Independent CD)', 1, true) ~= nil,
        'Independent cooldown tooltip displays (Independent CD)')

    _G.GetProfessions = oldGetProfs
    _G.GetProfessionInfo = oldGetProfInfo
    _G.GetSpellCooldown = oldGetSpellCooldown
    _G.GetItemCooldown = oldGetItemCooldown
    if _G.C_TradeSkillUI then _G.C_TradeSkillUI.GetRecipeCooldown = oldGetRecipeCooldown end
    if _G.C_Spell then _G.C_Spell.GetSpellCooldown = oldCSpellGet end
    for _, sid in ipairs(cooldownSpells) do ch.knownSpells[sid] = savedKnown[sid] end
    ch.cooldowns = savedCD
    ch.cooldownGroups = savedCDGroups
    if ns.ResetEval then ns.ResetEval() end
end

-- Phase 5: Column Customizer hide, reorder, persistence, popover toggle, and zero recipe re-evals
do
    local getsBeforeCol = 0
    local origGetCol = ns.RecipeStats.Get
    ns.RecipeStats.Get = function(...) getsBeforeCol = getsBeforeCol + 1; return origGetCol(...) end

    check(skillView.colSettingsBtn ~= nil and skillView.colSettingsPopover ~= nil, 'Column Customizer button and popover exist')
    check(not skillView.colSettingsPopover:IsShown(), 'Column Customizer popover starts hidden')
    skillView.colSettingsBtn:Click('LeftButton')
    check(skillView.colSettingsPopover:IsShown(), 'Clicking colSettingsBtn opens Column Customizer popover')
    check(#skillView.colSettingsPopover.rows == 20, 'Customizer popover has 20 column rows')

    check(provider.SetColumnVisible('name', false) == false, 'Name column cannot be hidden')
    check(provider.SetColumnVisible('wowheadURL', false) == true, 'Can hide wowheadURL column')
    check(#tbl.columns == 19, 'Hiding 1 column updates active table to 19 columns')
    check(provider.MoveColumn('cdSort', -1) == true, 'Can move cdSort column before knownSort')
    check(tbl.columns[2].key == 'cdSort' and tbl.columns[3].key == 'knownSort', 'Column reorder updates active column order')
    local cfg = provider.GetColumnConfig()
    check(cfg.hidden.wowheadURL == true and cfg.order[2] == 'cdSort', 'Column customizations persist in MerchantMasterDB.superListColumns')
    check(getsBeforeCol == 0, 'Column customizations trigger zero recipe re-evaluations')

    check(provider.ResetColumns() == true, 'ResetColumns restores defaults')
    check(#tbl.columns == 20 and tbl.columns[2].key == 'knownSort' and tbl.columns[3].key == 'cdSort', 'ResetColumns restores 20 columns and original order')
    skillView.colSettingsPopover.closeBtn:Click('LeftButton')
    check(not skillView.colSettingsPopover:IsShown(), 'Popover close button hides Customizer')

    ns.RecipeStats.Get = origGetCol
end

-- Phase 6: World faction reputation tooltip, live invalidation & search filtering
do
    local getsRep, origGetRep = 0, ns.RecipeStats.Get
    ns.RecipeStats.Get = function(...) getsRep = getsRep + 1; return origGetRep(...) end

    local savedRep = context.repState
    context.repState = { standing = 8, playerFaction = 'Horde' }
    provider.Invalidate('rep'); provider.Refresh(context); drain()

    local allRows = box._dp:GetCollection()
    local waterRow
    for _, r in ipairs(allRows) do
        if r.recipe and r.recipe.recipeItemID == 13484 then waterRow = r; break end
    end
    check(waterRow ~= nil, 'Transmute: Earth to Water appears in All Recipes')
    check(waterRow.reqRep == 5 and waterRow.repLabel == 'Friendly' and waterRow.repFactionName == 'Timbermaw Hold' and waterRow.repMet == false,
        'Timbermaw Hold Friendly stays unmet even when Camp is Exalted')

    box._view._initFn(pool[1], waterRow)
    local onEnter = pool[1].cells[1]:GetScript('OnEnter')
    GameTooltip._lines = {}
    onEnter(pool[1].cells[1])
    local tipRequired = table.concat(GameTooltip._lines or {}, ' ')
    check(tipRequired:find('Timbermaw Hold - Friendly (Required)', 1, true) ~= nil, 'Tooltip surfaces Timbermaw Hold - Friendly (Required)')

    local getsBeforeFaction = getsRep
    context.repState = { standing = 8, playerFaction = 'Horde', factions = { [576] = 5 } }
    provider.Invalidate('rep'); provider.Refresh(context); drain()
    check(getsRep == getsBeforeFaction, 'Live per-faction rep invalidation patches metadata without full rebuild')
    check(waterRow.repMet == true, 'Setting Timbermaw Hold standing 5 updates repMet to true')

    box._view._initFn(pool[1], waterRow)
    GameTooltip._lines = {}
    onEnter(pool[1].cells[1])
    local tipMet = table.concat(GameTooltip._lines or {}, ' ')
    check(tipMet:find('Timbermaw Hold - Friendly (Met)', 1, true) ~= nil, 'Tooltip updates to Timbermaw Hold - Friendly (Met)')

    local matchesTimber = ns.SuperListModel.FilterSort(allRows, { search = 'timbermaw' }, { key = 'profit', ascending = false })
    local foundWater = false
    for _, mr in ipairs(matchesTimber) do
        if mr == waterRow then foundWater = true end
    end
    check(#matchesTimber >= 11 and foundWater, 'Searching "timbermaw" matches all Timbermaw Hold recipes')

    context.repState = savedRep
    provider.Invalidate('rep'); provider.Refresh(context); drain()
    ns.RecipeStats.Get = origGetRep
end

-- Sustained All Recipes interaction and recovery checks.
do
    local stressOldProfile=debugprofilestop
    debugprofilestop=function() return os.clock()*1000 end
    local stressOldStart=ns.SuperListModel.Start
    ns.SuperListModel.Start=function(...)
        starts=starts+1
        return stressOldStart(...)
    end
    local stressRows=box._dp:GetCollection()
    local stressStarts=starts
    check(#stressRows==TOTAL_RECIPES,'stress catalog includes every recipe')
    local registeredWidgets
    for index=1,12 do
        local name,value=debug.getupvalue(ns.Theme.RegisterWidget,index)
        if not name then break end
        if name=='registeredWidgets' then registeredWidgets=value; break end
    end
    local registeredAtStart=registeredWidgets and #registeredWidgets or 0
    local originalGetTime=GetTime
    local virtualSeconds=0
    GetTime=function() return originalGetTime()+virtualSeconds end
    for i=1,600 do
        virtualSeconds=i/10
        offset=i==600 and (#stressRows-capacity+1) or (((i*17-1)%(#stressRows-capacity+1))+1)
        render()
    end
    GetTime=originalGetTime
    check(virtualSeconds==60 and offset==#stressRows-capacity+1,'600 scroll steps cover 60 virtual seconds and reach the last row')
    check(#pool<=capacity+4,'600 scroll steps keep the row pool bounded')
    check(starts==stressStarts,'scrolling the complete catalog does not restart its build')
    local cellLayoutCalls=0
    for _,widget in ipairs(pool) do
        for _,cell in ipairs(widget.cells or {}) do
            local clear=cell.ClearAllPoints
            cell.ClearAllPoints=function(self,...)
                cellLayoutCalls=cellLayoutCalls+1
                return clear(self,...)
            end
        end
    end
    local layoutBaseline=cellLayoutCalls
    for i=1,10 do offset=1; render() end
    check(cellLayoutCalls==layoutBaseline,'recycled rows skip unchanged cell layout work')

    local hoverCell=pool[1].cells[1]
    local onEnter=hoverCell:GetScript('OnEnter')
    local onLeave=hoverCell:GetScript('OnLeave')
    for i=1,200 do
        onEnter(hoverCell)
        onLeave(hoverCell)
    end
    check(not GameTooltip:IsShown(),'200 hover sweeps leave no tooltip open')
    local oldSetTooltipOwner=GameTooltip.SetOwner
    local ownerCalls=0
    GameTooltip.SetOwner=function(self,...)
        ownerCalls=ownerCalls+1
        return oldSetTooltipOwner(self,...)
    end
    onEnter(hoverCell); onEnter(hoverCell)
    check(ownerCalls==1,'repeated hover on the same row reuses its tooltip')
    onLeave(hoverCell); onEnter(hoverCell)
    check(ownerCalls==2,'leaving and re-entering refreshes the tooltip')
    onLeave(hoverCell)
    GameTooltip.SetOwner=oldSetTooltipOwner

    local oldPrint=print
    local chatLines={}
    print=function(line) chatLines[#chatLines+1]=tostring(line) end
    local oldAH=AuctionHouseFrame
    local immediateSearches,raises=0,0
    local ah={SearchBar={
        FilterButton={},
        SearchBox={SetText=function() end},
        SetSearchText=function() end,
        StartSearch=function() immediateSearches=immediateSearches+1 end,
    },IsShown=function() return true end,Raise=function() raises=raises+1 end,
        SetDisplayMode=function() end}
    AuctionHouseFrame=ah
    local searchTimers={}
    local maxClick=0
    local function timedClick(widget,button)
        local before=os.clock()
        widget:Click(button)
        maxClick=math.max(maxClick,(os.clock()-before)*1000)
    end
    C_Timer.After=function(delay,fn)
        if delay==0.18 then searchTimers[#searchTimers+1]=fn else queued[#queued+1]=fn end
    end
    local searchRowIndex
    for i,row in ipairs(stressRows) do
        if row.outputItemID and row.sellable~=false and row.isBoP~=true and not (row.recipe and row.recipe.bop==true) then searchRowIndex=i; break end
    end
    check(searchRowIndex~=nil,'stress catalog has an AH-searchable output row')
    offset=searchRowIndex
    render()
    provider.CloseQuickLook()
    for i=1,60 do
        timedClick(pool[1],'LeftButton')
    end
    check(raises==0,'recipe row clicks never raise the Auction House over the recipes panel')
    check(immediateSearches==0,'rapid recipe clicks defer coalesced AH searches')
    check(#searchTimers==30 and not provider.GetQuickLookFrame():IsShown(),
        'only the left clicks that open Quick Look schedule Auction House searches')
    for _,fn in ipairs(searchTimers) do runCallback(fn) end
    check(immediateSearches==1,'rapid AH searches coalesce to the final request')

    ah.IsShown=function() return false end
    searchTimers={}
    for i=1,120 do
        offset=((i-1)%math.max(1,#stressRows-capacity+1))+1
        render()
        timedClick(pool[1],'LeftButton')
    end
    local openAHMessages=0
    for _,line in ipairs(chatLines) do
        if line:find('Open the Auction House',1,true) then openAHMessages=openAHMessages+1 end
    end
    check(openAHMessages==0,'recipe clicks with AH closed do not print open-AH messages')
    drain()
    check(maxClick<=5.001*ciScale,'synchronous row clicks stay within five milliseconds: '..maxClick)
    check(maxCallback<=4.001,'row-click callbacks stay under four milliseconds: '..maxCallback)
    local rowClickMax=maxClick
    AuctionHouseFrame=oldAH
    C_Timer.After=function(_,fn) queued[#queued+1]=fn end
    print=oldPrint

    local modal,shopPanel=app.ui.shopModal,app.ui.shopPanel
    modal:Hide()
    local originalSetRows,shopBinds=shopPanel.table.setRows,0
    shopPanel.table.setRows=function(displayRows)
        shopBinds=shopBinds+1
        originalSetRows(displayRows)
    end
    local preview={{itemID=2447,name='Peacebloom',qty=1,lineCost=15,role='Reagent'}}
    app.setActiveShoppingList(preview)
    check(shopBinds==0 and shopPanel.rawRows==preview and shopPanel.currentRows==app.activeShoppingRows
        and #app.activeShoppingRows==1,'hidden shopping modal keeps preview data without rebinding')
    modal:Show()
    check(shopBinds==1,'showing the shopping modal binds the latest preview once')
    modal:Hide()
    drain()
    shopPanel.table.setRows=originalSetRows

    local oldShiftStress=IsShiftKeyDown
    IsShiftKeyDown=function() return true end
    provider.SetShiftMode(true)
    offset=1
    render()
    local stepper=pool[1].shiftStepper
    check(stepper~=nil,'Shift mode exposes recipe quantity steppers')
    local quickRow=pool[1].data
    check(#(MerchantMasterDB.craftOrderQueue or {})==0,'stress quick-add starts with an empty queue')
    local originalForEachFrame,paints=box.ForEachFrame,0
    box.ForEachFrame=function(self,fn)
        paints=paints+1
        return originalForEachFrame(self,fn)
    end
    maxClick=0
    for i=1,60 do
        timedClick(pool[1],'LeftButton')
        check(stepper.qtyFs:GetText()=='1','Shift-click updates the stepper immediately')
        timedClick(pool[1],'RightButton')
    end
    for i=1,60 do
        timedClick(stepper.plusBtn,'LeftButton')
        check(stepper.qtyFs:GetText()=='1','plus button updates the stepper immediately')
        timedClick(stepper.minusBtn,'LeftButton')
    end
    box.ForEachFrame=originalForEachFrame
    check(paints==240,'each Shift-click or stepper change repaints visible rows once: '..paints)
    check(app.getRecipeShoppingQty(quickRow)==0,'60 Shift click and stepper pairs preserve zero queued quantity')
    check(stepper.qtyFs:GetText()=='0','decrement clears the displayed quantity')
    timedClick(stepper.plusBtn,'LeftButton')
    check(drain()==1,'a burst of quantity changes schedules one basket rebuild')
    check(app.rawUnifiedShoppingRows[1] and app.rawUnifiedShoppingRows[1].isMainRow,
        'the deferred refresh publishes the current nonempty basket')
    timedClick(stepper.minusBtn,'LeftButton')
    drain()
    check(maxClick<=4.001*ciScale,'synchronous Shift and stepper clicks stay within four milliseconds: '..maxClick)
    check(maxCallback<=4.001,'Shift and stepper callbacks stay under four milliseconds: '..maxCallback)
    print(string.format('WP6 MEASURE row_click_max_ms=%.3f shift_and_stepper_max_ms=%.3f',rowClickMax,maxClick))
    provider.SetShiftMode(false)
    IsShiftKeyDown=oldShiftStress

    local repairRows=box._dp:GetCollection()
    local repairTargets,repairTargetCount={},0
    for _,row in ipairs(repairRows) do
        if row.outputItemID and row.vendorSell~=nil and not repairTargets[row.outputItemID] then
            repairTargets[row.outputItemID]=row
            repairTargetCount=repairTargetCount+1
            if repairTargetCount>=25 then break end
        end
    end
    local oldGetVendorSell=ns.GetVendorSellPrice
    local oldRepairSlice=ns.RecipeStats.RepairSlice
    local changedPrices={}
    local repairElapsed=0
    ns.GetVendorSellPrice=function(id)
        if changedPrices[id] then return changedPrices[id] end
        return oldGetVendorSell and oldGetVendorSell(id)
    end
    ns.RecipeStats.RepairSlice=function(...)
        local before=os.clock()
        local done,repaired,needFull=oldRepairSlice(...)
        repairElapsed=math.max(repairElapsed,(os.clock()-before)*1000)
        return done,repaired,needFull
    end
    local repairIds={}
    for id in pairs(repairTargets) do repairIds[#repairIds+1]=id end
    table.sort(repairIds)
    local startsBeforeRepair=starts
    check(repairTargetCount>=25,'stress catalog has 25 distinct repair targets')
    local id=repairIds[1]
    local sourceRow=repairTargets[id]
    collectgarbage('collect')
    for i=1,25 do
        changedPrices[id]=(sourceRow.vendorSell or 0)+i+1
        ns.pendingItemLoads[id]=true
        hostEnv.eventFrame._scripts.OnEvent(hostEnv.eventFrame,'GET_ITEM_INFO_RECEIVED',id,true)
        drain()
        local repairedRow
        for _,current in ipairs(box._dp:GetCollection()) do
            if current.outputItemID==id then repairedRow=current; break end
        end
        check(repairedRow and repairedRow.vendorSell==changedPrices[id],
            'streamed item repair updates the matching result row '..i)
        check(starts==startsBeforeRepair,'streamed item repair avoids a full catalog rebuild '..i)
        check(repairElapsed<=4.001*ciScale,'in-place repair evaluation stays under four milliseconds '..i..': '..repairElapsed)
        check(maxCallback<=4.001,'item repair callback stays under four milliseconds after batch '..i..': '..maxCallback)
    end
    ns.GetVendorSellPrice=oldGetVendorSell
    ns.RecipeStats.RepairSlice=oldRepairSlice

    local threadID=14341
    local threadPrice=ns.VENDOR_REAGENTS[threadID]
    local threadRows={}
    local threadCount=0
    for _,row in ipairs(box._dp:GetCollection()) do
        for _,reagent in ipairs(row.recipe.reagents or {}) do
            if reagent[1]==threadID then
                threadRows[row.key]=row
                threadCount=threadCount+1
                break
            end
        end
    end
    check(threadCount>=268,'common reagent fixture covers at least 268 recipes')
    ns.VENDOR_REAGENTS[threadID]=12000
    offset=math.floor(#repairRows/2)
    render()
    ns.pendingItemLoads[threadID]=true
    hostEnv.eventFrame._scripts.OnEvent(hostEnv.eventFrame,'GET_ITEM_INFO_RECEIVED',threadID,true)
    drain()
    local refreshed=0
    for _,row in ipairs(box._dp:GetCollection()) do
        if threadRows[row.key] and threadRows[row.key]~=row then refreshed=refreshed+1 end
    end
    check(refreshed==threadCount and starts==startsBeforeRepair,'mid-scroll repair updates every Rune Thread consumer in place')
    check(maxCallback<=4.001,'common reagent repair callback stays under four milliseconds: '..maxCallback)
    ns.VENDOR_REAGENTS[threadID]=threadPrice
    app.sortState.recipes.col='profit'; app.sortState.recipes.asc=false
    provider.Refresh(context); drain()
    context.search='zzzz-stress-no-match'; provider.Refresh(context); drain()
    check(#box._dp:GetCollection()==0,'search remains responsive after item repair batches')
    context.search=''; provider.Refresh(context); drain()
    check(#box._dp:GetCollection()==TOTAL_RECIPES,'all rows return after clearing stress search')
    skillView.profPills[2]:Click('LeftButton'); drain()
    check(context.profFilter=='alchemy' or (context.db and context.db.profFilter=='alchemy'),
        'profession pill remains responsive after item repair')
    skillView.profPills[2]:Click('LeftButton'); drain()
    local othersPill = skillView.profPills[#skillView.profPills]
    check(othersPill and othersPill.key == 'others', 'All Recipes header bar includes Others filter pill')
    othersPill:Click('LeftButton'); drain()
    check(#box._dp:GetCollection()==15, 'Others pill filters All Recipes to all 15 Darkmoon Deck and item-combine/tool exceptions')
    othersPill:Click('LeftButton'); drain()
    check(#box._dp:GetCollection()==TOTAL_RECIPES, 'Clicking Others pill again restores all recipes')
    check(provider.SetColumnVisible('wowheadURL',false),'column controls remain responsive after repairs')
    check(provider.ResetColumns(),'column reset remains responsive after repairs')
    context.profFilter='all'
    context.db.profFilter='all'
    provider.Refresh(context); drain()

    local oldGetStress=ns.RecipeStats.Get
    local previousRows=box._dp:GetCollection()
    previousRows[1].known=true
    ns.RecipeStats.Get=function(...)
        local row=oldGetStress(...)
        row.known=false
        return row
    end
    context.revision=(context.revision or 1)+1
    provider.Refresh(context)
    table.remove(queued,1)() -- Kick off the replacement build before asking to filter the previous rows.
    context.knownRecipesOnly=true
    provider.Refresh(context)
    local stalePresentation=table.remove(queued)
    drain()
    check(#box._dp:GetCollection()==0,'completed replacement has no known recipes')
    stalePresentation()
    drain()
    check(#box._dp:GetCollection()==0,'late presentation of previous rows cannot overwrite the empty replacement')
    ns.RecipeStats.Get=oldGetStress
    context.knownRecipesOnly=false
    provider.Refresh(context); drain()

    local beforeFault=pool[1].data
    local newRows={}
    local failedOnce=false
    ns.RecipeStats.Get=function(...)
        if not failedOnce then failedOnce=true; error('one-shot stress evaluation failure') end
        local row=oldGetStress(...)
        gets=gets+1
        newRows[row]=true
        return row
    end
    context.revision=(context.revision or 1)+1000
    provider.Refresh(context)
    local injectedFailureSeen=false
    local function drainWithRecovery()
        local count=0
        while #queued>0 do
            local fn=table.remove(queued,1)
            local before=os.clock()
            local ok,err=pcall(fn)
            local elapsed=(os.clock()-before)*1000
            if elapsed>maxCallback then maxCallback=elapsed end
            if not ok then
                local message=tostring(err)
                check(not injectedFailureSeen and message:find('one-shot stress evaluation failure',1,true)~=nil,
                    'only the injected one-shot callback failure is swallowed')
                injectedFailureSeen=true
            end
            count=count+1
            assert(count<10000,'fault recovery leaves no runaway callbacks')
        end
    end
    drainWithRecovery()
    local function getRefreshUpvalue(name)
        local i=1
        while true do
            local key,value=debug.getupvalue(provider.Refresh,i)
            if not key then break end
            if key==name then return value end
            i=i+1
        end
    end
    local recoveredBuild=getRefreshUpvalue('buildState')
    check(failedOnce and injectedFailureSeen and recoveredBuild and recoveredBuild.running==false,
        'one-shot evaluation failure clears the running build state')
    check(getRefreshUpvalue('cancelBuild')==nil,'one-shot evaluation failure clears its cancellation handle')
    check(getRefreshUpvalue('pending')==false,'one-shot evaluation failure clears pending state')
    local getsBeforeRetry=gets
    provider.Refresh(context); drainWithRecovery()
    local afterFault=pool[1].data
    check(gets==getsBeforeRetry+TOTAL_RECIPES and getRefreshUpvalue('buildState').completed
        and #box._dp:GetCollection()==TOTAL_RECIPES,'retry evaluates and completes the new catalog')
    check(afterFault~=beforeFault and newRows[afterFault],'visible slot binds a row evaluated by the retry')
    ns.RecipeStats.Get=oldGetStress
    pool[1]:Click('LeftButton')
    provider.Refresh(context); drainWithRecovery()
    check(maxCallback<=4.001,'stress callbacks stay under four milliseconds: '..maxCallback)
    check(not registeredWidgets or #registeredWidgets<=registeredAtStart+capacity+4,
        'theme widget registrations stay bounded by the visible row pool')
    ns.SuperListModel.Start=stressOldStart
    debugprofilestop=stressOldProfile
    C_Timer.After=oldAfter
end

local function checkQuickLookWindow(hud, window)
    local hourly = window == '24h'
    check(hud.window == window and hud.data.window == window and hud.slotCount == (hourly and 24 or 7)
        and hud.heading:GetText() == hud.kind:upper()..' QUICK LOOK | '..(hourly and '24 HOURS' or '7 DAYS'),
        hud.kind..' shows the '..window..' history window in its heading')
    check(hud.win24Btn:IsShown() and hud.win24Btn.fs:GetText() == '24h' and hud.win24Btn._mmPlate.active == hourly
        and hud.win7dBtn:IsShown() and hud.win7dBtn.fs:GetText() == '7d' and hud.win7dBtn._mmPlate.active == not hourly
        and hud.win24Btn:GetParent() == hud.win7dBtn:GetParent(), 'the header pills show the selected history window')
    local offsets, widths = {10,206,258,374,440,534}, {192,48,110,62,92,50}
    local trend, impact = window:upper()..' TREND', window:upper()..' IMPACT'
    for _, section in ipairs({{hud.overviewHeaders, 'OVERVIEW', 'VALUE'}, {hud.moverHeaders, 'REAGENT', 'PRICE'},
            {hud.scrollHeaders, 'RECIPE SCROLL', 'PRICE'}}) do
        local headers, title = section[1], section[2]
        local labels = {title, 'QTY', section[3], trend, impact, '%'}
        check(#headers == 6, title..' has six columns')
        for i, label in ipairs(labels) do
            local header = headers[i]
            local alignment = i == 1 and 'LEFT' or (i == 4 and 'CENTER' or 'RIGHT')
            check(header:GetText() == label and header._points[1][4] == offsets[i] and header._points[1][5] == -4
                and header:GetWidth() == widths[i] and header:GetHeight() == 15 and header.justifyH == alignment
                and select(2, header:GetFont()) == 10, title..' column header '..label)
        end
        check(headers[4]:GetStringWidth() <= headers[4]:GetWidth() and headers[4].wordWrap == false,
            title..' fits '..trend..' on one line')
    end
end

local function checkMetricColumns(widgets, label)
    local columns = {{widgets.name,24,168}, {widgets.qty,196,48}, {widgets.price,248,110},
        {widgets.spark,364,62}, {widgets.impact,430,92}, {widgets.pct,524,50}}
    check(widgets.coverage == nil, label..' omits legacy HRS/DAYS coverage column')
    check(widgets.expandBtn ~= nil and widgets.expandBtn._points[1][4] == 578 and widgets.expandBtn:GetWidth() == 20,
        label..' places dedicated expandBtn at right end')
    check(widgets:GetWidth() == 598 and widgets.name.wordWrap == false and widgets.name.nonSpaceWrap == false
        and widgets.name.maxLines == 1, label..' keeps its name on one line')
    check(widgets.rule._points[1][4] == 24 and widgets.rule:GetWidth() == widgets:GetWidth() - 24
        and widgets.rule:GetHeight() == 1, label..' insets the separator to the name column')
    for i, column in ipairs(columns) do
        local widget = column[1]
        check(widget._points[1][4] == column[2] and widget:GetWidth() == column[3], label..' column '..i)
        if i ~= 1 and i ~= 4 then check(widget.justifyH == 'RIGHT', label..' right aligns column '..i) end
    end
end

local function checkOverview(hud, labels)
    check(#hud.overviewRows == #labels, hud.kind..' displays six overview rows')
    for i, label in ipairs(labels) do
        local widgets = hud.overviewRows[i]
        check(widgets:IsShown() and widgets.name:GetText() == label and widgets:GetHeight() == 24
            and widgets._points[1][5] == -(22+(i-1)*24), hud.kind..' overview row '..i..' is '..label)
        checkMetricColumns(widgets, label)
    end
end

local function checkBelow(hud, lower, upper, label)
    local point, upperPoint = lower._points[1], upper._points[1]
    check(point[1] == 'TOPLEFT' and point[2] == hud and point[3] == 'TOPLEFT'
        and point[4] == upperPoint[4] and point[5] == upperPoint[5] - upper:GetHeight() - 6, label)
end

local function sameColor(actual, expected)
    return actual and actual[1] == expected[1] and actual[2] == expected[2] and actual[3] == expected[3]
        and actual[4] == expected[4]
end

local function quickLookInk(hud, role)
    return (hud.inks and hud.inks[role]) or hud.palette[role]
end

local function checkTraceGap(trace, values, first, last, label)
    check(values[first] ~= nil and values[last] ~= nil and trace.dots[first]:IsShown() and trace.dots[last]:IsShown(),
        label..' draws both observed dots')
    for slot = first+1, last-1 do
        check(values[slot] == nil and not trace.dots[slot]:IsShown() and not trace.lines[slot]:IsShown(),
            label..' leaves slot '..slot..' unobserved')
    end
    local line = trace.lines[last]
    local from, to = trace.dots[first]._points[1], trace.dots[last]._points[1]
    check(line:IsShown() and line._startPoint[1] == 'BOTTOMLEFT' and line._endPoint[1] == 'BOTTOMLEFT'
        and line._startPoint[2] == from[4] and line._startPoint[3] == from[5]
        and line._endPoint[2] == to[4] and line._endPoint[3] == to[5],
        label..' draws a straight segment between the observed dots across the gap')
end

local function checkUnavailableScroll(hud, source)
    local data, listings = hud.data, hud.scrollListedRow
    check(not data.canTradeScroll and not data.scrollInfo.canTrade
        and data.scrollLiveListed == nil and data.scrollInfo.liveListed == nil
        and (not data.scrollListed or data.scrollListed.count == 0), source..' has no AH quantity or listing history')
    check(hud.scrollRow.fixed:IsShown() and hud.scrollRow.fixed:GetText() == source
        and listings:IsShown() and listings.fixed:IsShown() and listings.fixed:GetText() == source
        and not listings.spark:IsShown(),
        source..' displays its source tag without sparkline')
end

local function checkQuickLookWowhead(hud, url)
    local modal = app.ui.wowheadModal
    modal:Hide()
    check(hud.wowheadButton:IsShown() and type(url) == 'string', hud.kind..' has a Wowhead source link')
    local mouseDown = hud:GetScript('OnEvent')
    hud.mouseOver = true
    mouseDown(hud, 'GLOBAL_MOUSE_DOWN', 'LeftButton')
    hud.wowheadButton:Click('LeftButton')
    hud.mouseOver = false
    check(hud:IsShown() and modal:IsShown() and modal.currentURL == url and modal.urlBox:GetText() == url,
        hud.kind..' opens the Wowhead copy modal with its source URL')
    for _, target in ipairs({modal, modal.urlBox}) do
        target.mouseOver = true
        mouseDown(hud, 'GLOBAL_MOUSE_DOWN', 'LeftButton')
        target.mouseOver = false
        check(hud:IsShown() and modal:IsShown(), hud.kind..' keeps Quick Look open while using the Wowhead modal')
    end
    modal:Hide()
end

local function checkRecipeQuickLook()
    local initialQuickLook=provider.GetQuickLookFrame()
    check(initialQuickLook and initialQuickLook:IsShown() and initialQuickLook.pinned,
        'the initial normal row click opens a pinned Quick Look')
    provider.CloseQuickLook()
    check(not initialQuickLook:IsShown(),'CloseQuickLook closes the HUD')
    check(provider.OpenQuickLook('missing recipe',true)==nil,'unknown Quick Look keys return nil')
    local econ,day=ns.CurrentEconomyInfo().effectiveKey,math.floor(time()/86400)
    local oldDaily,oldHistory=MerchantMasterDB.ahDaily,MerchantMasterDB.ahHistory
    local oldSnapshots,oldWindow,oldMode=MerchantMasterDB.ahSnapshots,MerchantMasterDB.quickLookWindow,MerchantMasterDB.priceDisplayMode
    local livePrices=MerchantMasterDB.ahPrices[econ]
    local oldScrollQuote=livePrices[13521]
    local daily,snapshots={},{}
    MerchantMasterDB.ahDaily={[econ]=daily}
    MerchantMasterDB.ahHistory={}
    MerchantMasterDB.ahSnapshots={[econ]=snapshots}
    MerchantMasterDB.quickLookWindow='7d'
    MerchantMasterDB.priceDisplayMode='compact'
    local function seed(id,values,quantities)
        local buckets={}
        for i=1,7 do
            if values[i] then
                local point={d=day-7+i,lastP=values[i],lastQ=quantities and quantities[i] or 21-i,at=time()-(7-i)*86400-240}
                if id==13512 and i~=2 then
                    point.scanSeconds,point.scanPairs,point.scanUnits=7200,2,(10+i)/4
                end
                buckets[#buckets+1]=point
            end
        end
        daily[id]=buckets
    end
    seed(13512,{600000,610000,606000,636000,644000,670000,685000})
    seed(13468,{320000,323500,321800,346000,356000,372000,382000})
    seed(13463,{4800,4590,4690,4500,4470,4320,4200})
    seed(13465,{7300,nil,7480,nil,nil,7610,7800})
    seed(13521,{1480000,1450000,1410000,1415000,1340000,1290000,1220000},{8,7,6,5,4,3,2})
    livePrices[13521]={price=1220000,qty=2,at=time()-60,itemWide=true}

    local recipe,recipeKey
    for _,entry in ipairs(ns.RecipeStats.GetCatalog()) do
        if entry.recipe.outputItemID==13512 then recipe,recipeKey=entry.recipe,entry.key; break end
    end
    local options={economy=econ,applyAHCut=true,charKey=app.charKey}
    local realRow=ns.RecipeStats.Get(recipe,options)
    local row={}; for k,v in pairs(realRow) do row[k]=v end
    row.profit,row.listed,row.salesPerDay,row.demand=64250,14,7,nil
    local vendor=ns.GetRecipeVendorBuyPrice(8925,ns.VENDOR_REAGENTS[8925])
    check(vendor and vendor>0,'Crystal Vial has a real vendor price')
    local priorVialMarket = ns.GetItemMarketPrice
    ns.GetItemMarketPrice = function(id, ...)
        if id == 8925 then return vendor + 1, 'AH' end
        return priorVialMarket(id, ...)
    end
    local data=ns.RecipeStats.BuildQuickLook(row,options,time())
    local movers=data.movers
    check(data.startDay==day-6 and data.output.days==7 and data.output.values[7]==685000
        and math.abs(data.output.pct-14.1666667)<0.0001,'output uses the seven daily slots and computes the sell delta')
    check(data.cost.days==4 and data.cost.values[1]==537000+vendor and data.cost.values[7]==586000+vendor
        and data.cost.values[2]==nil and data.cost.values[4]==nil and data.cost.values[5]==nil,
        'craft cost is per craft and only exists when all required prices are recorded')
    check(data.net.values[7]==64750-vendor and data.net.change==31750 and data.net.values[2]==nil,
        'net profit deducts the configured AH cut and inherits cost gaps')
    check(ns.RecipeStats.BuildQuickLook(row,{economy=econ,applyAHCut=false},time()).net.values[7]==99000-vendor,
        'net profit honors a disabled auction cut')
    check(data.sales.days==6 and data.sales.values[2]==nil and data.sales.values[7]==17
        and data.salesSource=='Local scan estimate','sales use recorded scan velocity and preserve missing days')
    check(data.scroll.days==7 and data.scroll.first==1480000 and data.scrollCost==1220000
        and data.breakEvenCrafts==19,'scroll history and positive per-output profit drive break-even')
    check(data.canTradeScroll and data.scrollLiveListed==2 and data.scrollListed.count==7
        and data.scrollListed.first==8 and data.scrollListed.last==2 and data.scrollListed.change==-6
        and data.scrollListed.pct==-75,'tradeable scroll exposes its live count and weekly listing history')
    check(data.scrollInfo.canTrade and data.scrollInfo.listed==data.scrollListed and data.scrollInfo.liveListed==2,
        'scroll source info carries the same market listing metrics')
    local multiOutputRow={}
    for key,value in pairs(row) do multiOutputRow[key]=value end
    multiOutputRow.numMade,multiOutputRow.profit=3,100
    local multiScrollID=multiOutputRow.recipe.recipeItemID
    local originalMultiScroll=daily[multiScrollID]
    local originalMultiQuote=livePrices[multiScrollID]
    livePrices[multiScrollID]=nil
    seed(multiScrollID,{1130,1140,1150,1160,1170,1180,1200})
    local multiOutputLook=ns.RecipeStats.BuildQuickLook(multiOutputRow,options,time())
    check(multiOutputLook.scrollCost==1200 and multiOutputLook.breakEvenCrafts==4,
        'Break-even craft count divides scroll cost across all output units')
    daily[multiScrollID]=originalMultiScroll
    livePrices[multiScrollID]=originalMultiQuote
    row.profit=0
    check(ns.RecipeStats.BuildQuickLook(row,options).breakEvenCrafts==nil,'nonpositive current profit has no break-even')
    row.profit=64250
    check(movers[1].itemID==13468 and movers[1].impact==62000 and movers[2].itemID==13463
        and movers[2].impact==-18000 and movers[3].impact==5000,'movers rank by absolute price impact times reagent quantity')
    check(data.bottleneck==movers[3] and movers[3].series.days==4 and movers[3].series.values[2]==nil
        and movers[4].fixed and movers[4].impact==0 and movers[4].series.values[2]==vendor,'partial and vendor fixed prices remain distinct')

    local dailyOutput=daily[13512]
    local lastScan=day*86400-86400+43200
    MerchantMasterDB.ahHistory[econ]={[13512]={
        {t=lastScan-1800,p=650000,q=20}, {t=lastScan-900,p=660000,q=19}, {t=lastScan,p=670000,q=17},
    }}
    daily[13512]=nil
    local legacy=ns.RecipeStats.BuildQuickLook(row,options,time())
    check(legacy.output.values[6]==670000 and legacy.output.pct==nil and legacy.output.values[7]==nil
        and legacy.sales.values[6]==12 and legacy.sales.days==1,'legacy scan history gives observed prices and daily velocity only')
    MerchantMasterDB.ahHistory[econ]=nil
    local store=ns.Analytics.Store
    local oldIter=store.IterDays
    store.IterDays=function(_,_,visit)
        visit(nil,{
            {type='AH_SELL',itemID=13512,econ=econ,char=app.charKey,time=lastScan,qty=3},
            {type='AH_SELL',itemID=13512,econ=econ,char=app.charKey,time=time(),qty=9,extra={saleAt=lastScan}},
            {type='AH_SELL',itemID=13512,econ=econ,char='Other character',time=time(),qty=11},
        })
    end
    local personal=ns.RecipeStats.BuildQuickLook(row,options,time())
    store.IterDays=oldIter
    check(personal.salesSource=='Personal sales' and personal.sales.values[6]==12 and personal.sales.values[7]==nil,
        'personal history uses actual sale time and the selected character without filling empty days')
    daily[13512]=dailyOutput

    local oldAlt,oldShift=_G.IsAltKeyDown,_G.IsShiftKeyDown
    local oldModified,oldChatInsert=_G.IsModifiedClick,_G.ChatEdit_InsertLink
    local oldItemInfo=C_Item.GetItemInfo
    local oldAH,ahCalls=app.searchAH,0
    local oldWowhead,wowheadCalls=app.openWowheadPopup,0
    local searchRow=row
    app.searchAH=function(name,qty,id)
        check(name==searchRow.name and qty==1 and id==searchRow.outputItemID,
            'AH uses the selected recipe output')
        ahCalls=ahCalls+1
    end
    app.openWowheadPopup=function() wowheadCalls=wowheadCalls+1 end
    app.clearCraftingOrderQueue()
    box._view._initFn(pool[1],row)
    local nameCell=pool[1].cellGroup.cellsByKey.name
    _G.IsAltKeyDown=function() return false end
    _G.IsShiftKeyDown=function() return true end
    _G.IsModifiedClick=function(key) return key=='CHATLINK' end
    C_Item.GetItemInfo=function(id) return 'Test item','|Hitem:'..tostring(id)..'|h[Test item]|h' end
    _G.ChatEdit_InsertLink=function() return 'chat-result' end
    nameCell:Click('LeftButton')
    check(not provider.GetQuickLookFrame():IsShown() and app.getRecipeShoppingQty(row)==1,
        'truthy non-boolean chat result falls through to Shift quick-add')
    local beforeAcceptedLink=app.getRecipeShoppingQty(row)
    _G.ChatEdit_InsertLink=function(link)
        check(link:find('item:13512',1,true)~=nil,'C_Item.GetItemInfo supplies the chat item link')
        return true
    end
    nameCell:Click('LeftButton')
    check(app.getRecipeShoppingQty(row)==beforeAcceptedLink and not provider.GetQuickLookFrame():IsShown(),
        'accepted Shift chat link inserts without queueing a craft')
    nameCell:Click('RightButton')
    check(not provider.GetQuickLookFrame():IsShown() and app.getRecipeShoppingQty(row)==0,
        'Shift-right-click removes one craft and leaves Quick Look closed (qty='..tostring(app.getRecipeShoppingQty(row))..')')
    app.clearCraftingOrderQueue()
    do
        local searchBox=app.ui.searchBox
        local oldHasFocus,oldSearchText=searchBox.HasFocus,searchBox:GetText()
        _G.IsModifiedClick=function() return false end
        searchBox.HasFocus=function() return true end
        check(app.tryQuickLookChatLink(row.outputItemID)==true and searchBox:GetText()=='Test item',
            'focused search box accepts a C_Item link when chat-link modifier is inactive')
        searchBox.HasFocus=oldHasFocus
        searchBox:SetText(oldSearchText)
    end
    box._view._initFn(pool[1],row)
    _G.IsShiftKeyDown=function() return false end
    provider.SetShiftMode(false)
    _G.IsModifiedClick,_G.ChatEdit_InsertLink=oldModified,oldChatInsert
    C_Item.GetItemInfo=oldItemInfo
    local prevTabBeforeRight = app.activeTab
    nameCell:Click('RightButton')
    check(not provider.GetQuickLookFrame():IsShown() and ahCalls==0
        and app.selectedRecipeItemID==13512 and app.activeTab=='deep_analysis',
        'right-click opens Deep Analysis and selects without Quick Look or AH search')
    if app.returnFromDeepAnalysis then app.returnFromDeepAnalysis() end
    if prevTabBeforeRight and app.activeTab ~= prevTabBeforeRight then app.setTab(prevTabBeforeRight) end
    box._view._initFn(pool[1], row)
    local whCell=pool[1].cellGroup.cellsByKey.wowheadURL
    whCell:Click('LeftButton')
    check(wowheadCalls==1 and not provider.GetQuickLookFrame():IsShown() and ahCalls==0,
        'Wowhead left-click opens its popup without Quick Look or AH search')
    whCell:Click('RightButton')
    check(wowheadCalls==1 and not provider.GetQuickLookFrame():IsShown() and ahCalls==0
        and app.selectedRecipeItemID==13512 and app.activeTab=='deep_analysis',
        'Wowhead right-click follows recipe selection and opens Deep Analysis without opening the popup or Quick Look')
    if app.returnFromDeepAnalysis then app.returnFromDeepAnalysis() end
    if prevTabBeforeRight and app.activeTab ~= prevTabBeforeRight then app.setTab(prevTabBeforeRight) end
    box._view._initFn(pool[1], row)
    nameCell:Click('LeftButton')
    local frame=provider.GetQuickLookFrame()
    check(frame and frame.pinned and frame:IsShown() and frame.keyboard and frame._events.GLOBAL_MOUSE_DOWN
        and frame.row==row and frame:GetWidth()==654 and frame.chart==nil and not frame.expandChart:IsShown() and ahCalls==1,
        'plain left-click opens the 654 px Quick Look with its inline chart collapsed and searches AH')
    GameTooltip:Hide()
    nameCell:GetScript('OnEnter')(nameCell)
    check(GameTooltip:IsShown() and #GameTooltip._lines>0,
        'hovering the selected recipe name still shows its tooltip while Quick Look is open')
    nameCell:GetScript('OnLeave')(nameCell)
    pool[1].mouseOver=true
    frame:GetScript('OnEvent')(frame,'GLOBAL_MOUSE_DOWN','LeftButton')
    pool[1].mouseOver=false
    check(frame:IsShown(),'mouse-down over the selected recipe leaves the toggle to its name cell')
    nameCell:Click('LeftButton')
    check(not frame:IsShown() and ahCalls==1,'clicking the same name cell closes Quick Look without a second AH search')
    nameCell:Click('LeftButton')
    check(frame:IsShown() and frame.row==row and ahCalls==2,'the same name cell reopens Quick Look')
    local secondRow
    for _,candidate in ipairs(all) do
        if candidate.outputItemID and candidate.outputItemID~=row.outputItemID and candidate.recipe
            and candidate.sellable~=false and candidate.isBoP~=true and not candidate.recipe.bop then
            secondRow=candidate
            break
        end
    end
    check(secondRow~=nil,'catalog has another recipe for click switching')
    box._view._initFn(pool[2],secondRow)
    pool[2].mouseOver=true
    frame:GetScript('OnEvent')(frame,'GLOBAL_MOUSE_DOWN','LeftButton')
    check(frame:IsShown(),'clicking another visible recipe does not dismiss Quick Look on mouse-down')
    searchRow=secondRow
    pool[2].cellGroup.cellsByKey.name:Click('LeftButton')
    check(frame:IsShown() and frame.row==secondRow and frame.pinned and ahCalls==3,
        'plain left-click on another recipe switches the pinned Quick Look and searches AH')
    pool[2].mouseOver=false
    searchRow=row
    provider.OpenQuickLook(row,true)
    check(pool[1].cellGroup.cellsByKey.cdSort.fs:GetText()=='-','opening Quick Look preserves the non-cooldown hyphen')
    checkQuickLookWindow(frame, '7d')
    checkOverview(frame, {'Profit', 'Sell price', 'Craft cost', 'Sales per day', 'AH listed', 'Demand'})
    local overview, chart = frame.overviewRows, frame.expandChart
    local weeklyPercent = {string.format('%+.1f%%',31750/(33000-vendor)*100), '+14.2%',
        string.format('%+.1f%%',49000/(537000+vendor)*100), '+54.5%', '-30.0%', '+120.8%'}
    for i, expected in ipairs(weeklyPercent) do
        check(overview[i].pct:GetText()==expected, overview[i].name:GetText()..' shows its weekly percentage change')
    end
    checkTraceGap(overview[3].trace,frame.data.cost.values,1,3,'weekly Craft cost sparkline')
    check(overview[4].price:GetText()=='7.0/d' and overview[5].price:GetText()=='14'
        and overview[6].qty:GetText()=='Hot/Cold' and plain(overview[6].price:GetText())=='Warm'
        and frame.data.overviewRows[6].liveValue==7/14, 'Demand shows Warm at seven daily sales for fourteen listings (ratio 0.5 normalized)')
    check(overview[6].qty:GetWidth()==48 and overview[6].qty:GetStringWidth()<=overview[6].qty:GetWidth()
        and overview[6].qty.wordWrap==false, 'the full Hot/Cold label fits the Quantity cell on one line')
    row.salesPerDay=0.5
    provider.RefreshQuickLook()
    check(overview[4].price:GetText()=='0.5/d' and overview[5].price:GetText()=='14'
        and plain(overview[6].price:GetText())=='Cold' and frame.data.overviewRows[6].liveValue==0.5/14,
        'Demand repaints as Cold when sales drop against the same listing count')
    row.salesPerDay=7
    provider.RefreshQuickLook()

    local vial=frame.movers[4]
    check(#frame.movers==4 and vial.name:GetText()=='Crystal Vial'
        and vial.fixed:IsShown() and vial.fixed:GetText()=='VENDOR' and not vial.spark:IsShown()
        and vial.pct:GetText()=='0.0%' and frame.data.movers[4].pureVendor,
        'Crystal Vial displays VENDOR and zero percent')
    check(frame.craftButton==nil and frame.more==nil,'Quick Look has no full crafting action or hidden-reagent summary')
    check(frame.overviewPanel._points[1][4]==15 and frame.overviewPanel:GetWidth()==624 and frame.overviewPanel:GetHeight()==172,
        'the overview card is inset evenly inside the HUD')
    checkBelow(frame,frame.moverPanel,frame.overviewPanel,'the reagent panel follows the overview')
    check(frame.moverPanel:GetWidth()==624 and frame.moverPanel:GetHeight()==132 and not frame.moverScrollTrack:IsShown(),
        'four reagents fit the fixed panel with the scrollbar hidden')
    for i,mover in ipairs(frame.movers) do
        check(mover:IsShown() and mover._points[1][4]==10 and mover._points[1][5]==-(22+(i-1)*26)
            and mover:GetHeight()==26 and mover.qty:GetText()==frame.data.movers[i].qty..'x'
            and mover.qty.wordWrap==false and mover.price.wordWrap==false and mover.mouseWheel, 'visible reagent slot '..i)
        checkMetricColumns(mover, mover.name:GetText())
    end
    check(frame.movers[1].pct:GetText()=='+19.4%' and frame.movers[2].pct:GetText()=='-12.5%',
        'market reagents have percentage changes in their own column')

    local scroll, listings=frame.scrollRow, frame.scrollListedRow
    checkMetricColumns(scroll, 'Recipe scroll')
    checkMetricColumns(listings, 'Scroll AH listed')
    checkBelow(frame,frame.scrollPanel,frame.moverPanel,'the scroll panel follows the reagent panel')
    check(frame.scrollPanel:GetWidth()==624 and frame.scrollPanel:GetHeight()==96 and scroll._points[1][5]==-22
        and listings._points[1][5]==-46, 'the recipe scroll panel reserves two metric rows')
    check(scroll:IsShown() and scroll.name:GetText()=='Recipe scroll' and scroll.qty:GetText()=='1x'
        and plain(scroll.price:GetText())=='122g' and scroll.pct:GetText()=='-17.6%'
        and frame.scrollHeaders[1]:IsShown(), 'the recipe scroll has its own six-column metric row')
    check(listings:IsShown() and listings.name:GetText()=='Scroll AH listed' and listings.qty:GetText()=='AH'
        and listings.price:GetText()=='2' and listings.impact:GetText()=='-6' and listings.pct:GetText()=='-75.0%'
        and sameColor(listings.impact._lastColor,quickLookInk(frame,'accentRed'))
        and sameColor(listings.pct._lastColor,quickLookInk(frame,'accentRed')), 'the weekly scroll listing row paints the live count and red decline')
    check(listings.spark:IsShown() and listings.trace.dots[1]:IsShown() and listings.trace.dots[7]:IsShown()
        and listings.trace.lines[7]:IsShown(), 'the weekly listing sparkline connects its observed counts')
    check(frame.whereToBuy:GetText()=='Where to buy: '..row.craftAbility.howDetail
        and frame.breakEven:IsShown() and frame.breakEven:GetText()=='Break-even: 19 crafts',
        'the recipe scroll shows its acquisition source and break-even crafts')
    local wowheadPoint=frame.wowheadButton._points[1]
    check(frame.whereToBuy._points[1][5]==-72 and frame.breakEven._points[1][5]==-84
        and wowheadPoint[4]==512 and wowheadPoint[5]==-71 and frame.wowheadButton:GetWidth()==100
        and frame.wowheadButton:GetHeight()==22, 'source, break-even and Wowhead fit below both recipe scroll rows')
    app.openWowheadPopup=oldWowhead
    checkQuickLookWowhead(frame, 'https://www.wowhead.com/forever/item=13521')

    do
        local vendorRow, favorRow = {}, {}
        for k,v in pairs(row) do vendorRow[k],favorRow[k]=v,v end
        vendorRow.key,vendorRow.sourceLabel='quick-look-vendor-scroll','Vendor'
        vendorRow.craftAbility={howCategory='vendor',vendorCopperCost=250000,howDetail='Test vendor'}
        provider.OpenQuickLook(vendorRow,true)
        local look=frame.data
        check(look.scrollFixed and look.scrollCost==250000 and look.scroll.first==250000 and look.scroll.last==250000,
            'a copper vendor fixes the scroll price even when AH prices exist')
        check(look.canTradeScroll and look.scrollLiveListed==2 and look.scrollListed.count==7 and look.scrollListed.change==-6
            and look.scrollInfo.canTrade and look.scrollInfo.liveListed==2 and look.scrollInfo.listed==look.scrollListed,
            'a copper vendor leaves the same scroll tradeable with independently tracked AH quantities')
        check(scroll.fixed:IsShown() and scroll.fixed:GetText()=='VENDOR' and plain(scroll.price:GetText())=='25g'
            and listings.price:GetText()=='2',
            'vendor scroll price and observed AH listings appear together on separate rows')
        local scrollQuote=livePrices[13521]
        livePrices[13521]={qty=0,at=time()-300,itemWide=true,absent=true}
        provider.RefreshQuickLook()
        check(frame.data.scrollLiveListed==0 and frame.data.scrollInfo.liveListed==0 and frame.data.scrollListed.last==2
            and listings.price:GetText()=='0' and listings.impact:GetText()=='-6',
            'zero live listings stay distinct from a nonzero trend endpoint')
        livePrices[13521]=scrollQuote

        favorRow.key,favorRow.sourceLabel='quick-look-favor-scroll','Merchant'
        favorRow.craftAbility={vendorFavorCost=5,vendorCostText='5 Favor'}
        provider.OpenQuickLook(favorRow,true)
        checkUnavailableScroll(frame,'FAVOR')
        provider.OpenQuickLook(row,true)
    end

    do
        local hour=math.floor(time()/3600)*3600
        local function snapshot(id, slot, price, qty, seconds)
            local points=snapshots[id] or {}
            points[#points+1]=hour+(slot-24)*3600+(seconds or 0)
            points[#points+1]=price
            points[#points+1]=qty
            snapshots[id]=points
        end
        snapshot(13512,2,605000,22)
        snapshot(13512,2,610000,20,300)
        snapshot(13512,2,615000,19,900)
        snapshot(13512,7,630000,17)
        snapshot(13512,7,640000,15,900)
        snapshot(13512,18,650000,16,900)
        snapshot(13512,24,670000,15)
        snapshot(13512,24,680000,14,900)
        for id, prices in pairs({[13468]={300000,310000,320000,360000}, [13463]={5000,4800,4600,4300},
                [13465]={7000,7200,7500,7700}}) do
            for i, slot in ipairs({2,7,18,24}) do snapshot(id,slot,prices[i],20-i) end
        end
        local scrollPrices,scrollCounts={1400000,1350000,1290000,1220000},{6,5,4,2}
        for i, slot in ipairs({2,7,18,24}) do snapshot(13521,slot,scrollPrices[i],scrollCounts[i]) end

        frame.win24Btn:Click('LeftButton')
        check(MerchantMasterDB.quickLookWindow=='24h','the 24h pill saves the hourly window')
        checkQuickLookWindow(frame,'24h')
        check(frame.data.output.values[2]==615000 and frame.data.output.values[7]==640000
            and overview[2].pct:GetText()=='+10.6%', 'hourly sell price uses the latest snapshot in each observed hour')
        checkTraceGap(overview[2].trace,frame.data.output.values,2,7,'Sell price sparkline')
        checkTraceGap(overview[4].trace,frame.data.sales.values,2,7,'Sales per day sparkline')
        checkTraceGap(frame.movers[1].trace,frame.data.movers[1].series.values,2,7,'Black Lotus sparkline')

        local closedHeight=frame:GetHeight()
        check(listings.price:GetText()=='2' and listings.impact:GetText()=='-4' and listings.pct:GetText()=='-66.7%',
            'the listing row uses an exact signed count')
        checkTraceGap(listings.trace,frame.data.scrollListed.values,2,7,'hourly scroll listing sparkline')
        listings.expandBtn:Click('LeftButton')
        check(chart:IsShown() and chart.title:GetText()=='Scroll AH listed — 24h' and listings.active:IsShown()
            and chart.value:GetText()=='2' and chart.impact:GetText()=='-4' and chart.pct:GetText()=='-66.7%'
            and chart.axis[1]:GetText()=='6' and chart.axis[3]:GetText()=='2'
            and frame:GetHeight()==closedHeight+chart:GetHeight()+6, 'the listing expandBtn expands its own integer chart')
        checkBelow(frame,chart,frame.scrollPanel,'the listing chart opens directly below the scroll panel')
        checkBelow(frame,frame.footer,chart,'the footer follows the expanded listing chart')
        checkTraceGap(chart.trace,frame.data.scrollListed.values,2,7,'expanded scroll listing chart')
        listings.expandBtn:Click('LeftButton')
        check(not chart:IsShown() and not listings.active:IsShown() and frame:GetHeight()==closedHeight,
            'clicking the listing expandBtn again collapses its chart and restores the HUD height')
        checkBelow(frame,frame.footer,frame.scrollPanel,'the footer returns below the scroll panel')

        local firstCount=3 -- AH snapshots are stored as timestamp, price, quantity triples.
        snapshots[13521][firstCount]=1
        provider.RefreshQuickLook()
        check(listings.price:GetText()=='2' and listings.impact:GetText()=='+1' and listings.pct:GetText()=='+100.0%'
            and sameColor(listings.impact._lastColor,quickLookInk(frame,'accentGreen'))
            and sameColor(listings.pct._lastColor,quickLookInk(frame,'accentGreen')), 'a rising listing count is signed and green')
        snapshots[13521][firstCount]=scrollCounts[1]
        provider.RefreshQuickLook()

        overview[4].expandBtn:Click('LeftButton')
        check(chart:IsShown() and chart.title:GetText()=='Sales per day — 24h' and overview[4].active:IsShown()
            and frame:GetHeight()==closedHeight+chart:GetHeight()+6, 'Sales per day expandBtn expands the hourly chart')
        checkBelow(frame,chart,frame.overviewPanel,'the chart opens directly below the overview')
        checkBelow(frame,frame.moverPanel,chart,'the reagent panel moves below the expanded overview chart')
        checkTraceGap(chart.trace,frame.data.sales.values,2,7,'expanded Sales per day chart')
        check(chart.hits[24]:IsShown() and chart.ticks[1]:GetText()=='-23h'
            and chart.ticks[2]:GetText()=='-18h' and chart.ticks[3]:GetText()=='-12h'
            and chart.ticks[4]:GetText()=='-6h' and chart.ticks[5]:GetText()=='Now'
            and not chart.ticks[6]:IsShown() and chart.axis[1]:GetText()=='96.0/d' and chart.axis[3]:GetText()=='3.1/d',
            'the hourly Sales per day chart shows the hourly ticks and rate axis')
        local hit=chart.hits[7]
        hit:GetScript('OnEnter')(hit)
        local stamp=os.date('!%a %d %b %H:%M UTC',hour-17*3600)
        check(frame.readout:IsShown() and frame.dayReadout:GetText()==stamp..'  |  48.0/d',
            'hover displays the observed UTC hour and sales rate')
        hit:GetScript('OnLeave')(hit)
        check(not frame.readout:IsShown(),'leaving the chart point hides the readout')
        overview[4].expandBtn:Click('LeftButton')
        check(not chart:IsShown() and not overview[4].active:IsShown() and frame:GetHeight()==closedHeight,
            'clicking Sales per day expandBtn again collapses the chart and restores the height')
        checkBelow(frame,frame.moverPanel,frame.overviewPanel,'collapsing the chart restores the reagent panel position')

        overview[1].expandBtn:Click('LeftButton')
        check(chart:IsShown() and chart.title:GetText()=='Profit — 24h','Profit expandBtn opens its own hourly series')
        checkBelow(frame,chart,frame.overviewPanel,'the Profit chart follows the overview')
        local expandedHeight=frame:GetHeight()
        frame.movers[1].expandBtn:Click('LeftButton')
        check(chart:IsShown() and chart.title:GetText()=='Black Lotus — 24h' and frame.movers[1].active:IsShown()
            and not overview[1].active:IsShown() and frame:GetHeight()==expandedHeight,
            'selecting the first reagent moves the one expanded chart without stacking a second chart')
        checkBelow(frame,frame.moverPanel,frame.overviewPanel,'the overview reclaims the space under it')
        checkBelow(frame,chart,frame.moverPanel,'the reagent chart opens directly below the reagent panel')
        checkBelow(frame,frame.scrollPanel,chart,'the recipe scroll stays below the reagent chart')
        checkTraceGap(chart.trace,frame.data.movers[1].series.values,2,7,'expanded Black Lotus chart')
        check(plain(chart.axis[1]:GetText())=='36g 00s' and plain(chart.axis[3]:GetText())=='30g 00s',
            'the hourly Black Lotus axis uses hourly prices')

        frame.win7dBtn:Click('LeftButton')
        check(MerchantMasterDB.quickLookWindow=='7d','the 7d pill saves the weekly window')
        checkQuickLookWindow(frame,'7d')
        check(chart:IsShown() and chart.title:GetText()=='Black Lotus — 7d' and frame.movers[1].active:IsShown()
            and frame:GetHeight()==expandedHeight and chart.trace.dots[1]:IsShown() and not chart.trace.dots[24]:IsShown()
            and chart.hits[7]:IsShown() and not chart.hits[8]:IsShown() and chart.ticks[7]:IsShown()
            and chart.ticks[7]:GetText()==os.date('!%a',day*86400)
            and plain(chart.axis[1]:GetText())=='38g 20s' and plain(chart.axis[3]:GetText())=='32g 00s',
            'switching windows preserves the selected reagent chart and replaces the series, axis, and hover slots')
        checkBelow(frame,chart,frame.moverPanel,'the weekly chart keeps its inline placement')
    end
    do
        local theme = ns.Theme
        local cases = {
            compact = {{0, '0c'}, {500, '5s 00c'}, {123456, '12g 34s 56c'}},
            no_copper = {{12349, '1g 23s'}, {12350, '1g 24s'}, {49, '0s'}, {50, '1s'}, {123456, '12g 35s'}, {9950, '1g 00s'}},
            full_fixed = {{0, '00g 00s 00c'}, {500, '00g 05s 00c'}, {50000, '05g 00s 00c'},
                {123456, '12g 34s 56c'}, {-990000, '-99g 00s 00c'}},
        }
        for mode, values in pairs(cases) do
            MerchantMasterDB.priceDisplayMode = mode
            for _, case in ipairs(values) do
                local copper, expected = case[1], case[2]
                check(plain(theme.FormatMoneyText(copper)) == expected and plain(theme.FormatMoneyParts(copper).text) == expected,
                    mode .. ' formats ' .. tostring(copper) .. ' as ' .. expected)
            end
        end
        MerchantMasterDB.priceDisplayMode='no_copper'
        for _, case in ipairs({{-49,'0s'},{49,'0s'},{-50,'-1s'}}) do
            local copper,expected=case[1],case[2]
            check(plain(theme.FormatMoneyText(copper,true))==expected,
                'signed no-copper formatting '..tostring(copper)..' as '..expected)
        end
        check(plain(theme.FormatMoneyText(9950))=='1g 00s',
            'no-copper rounding preserves the 1g boundary')
        check(plain(theme.FormatMoneyFable(123456, false, {priceDisplayMode='full_fixed'})) == '12g 34s 56c'
            and plain(theme.FormatMoneyFable(123456, false, {priceDisplayMode='compact'})) == '12g 34s',
            'Fable formatter honors the override and its compact gold/silver behavior')
        MerchantMasterDB.priceDisplayMode = 'compact'

        local oldOpen, oldInvalidate, oldRefresh = theme.OpenDropDown, provider.Invalidate, app.refresh
        local refreshes, invalidations = 0, 0
        local selection = 'full_fixed'
        theme.OpenDropDown = function(_, modes, current, choose)
            check(modes == ns.PRICE_DISPLAY_MODES and current == theme.GetPriceDisplayMode(),
                'Price Format dropdown offers the shared modes and selected value')
            choose(selection)
        end
        provider.Invalidate = function(reason)
            check(reason == 'prices', 'Changing price mode invalidates Super List prices')
            invalidations = invalidations + 1
        end
        app.refresh = function() refreshes = refreshes + 1 end
        local gear, canvas = app.ui.priceFmtBtn, app.ui.optPriceFmtBtn
        local firstProfession = app.ui.profBtns.all
        check(gear._points[1][3] - gear:GetHeight() > firstProfession._points[1][3]
            and gear:GetParent():GetHeight() == 292 and not firstProfession:IsShown(),
            'Gear Price Format sits in the compact Settings & Tools popover with profession filters moved out')
        local moverPrice = frame.movers[1].price
        gear:Click('LeftButton')
        check(theme.GetPriceDisplayMode() == 'full_fixed' and gear:GetText():find('00g 00s 00c', 1, true),
            'Gear Settings saves Full Fixed and displays its label')
        check(frame:IsShown() and plain(moverPrice:GetText()):match('%d+g %d%ds %d%dc$') and moverPrice.justifyH == 'RIGHT',
            'Changing price mode refreshes the open Quick Look with right-aligned fixed money values')
        local axis = frame.expandChart.axis[1]
        check(frame.expandChart:IsShown() and axis:GetWidth() == 90 and axis.justifyH == 'RIGHT'
            and plain(axis:GetText()) == '38g 20s 00c' and axis:GetStringWidth() <= axis:GetWidth(),
            'The open chart repaints its right-aligned money axis in Full Fixed')
        local chart = ns.Analytics.Chart.CreateBarChart(app.panel, 400, 180)
        local bars = {{day='Today', value=-990000}}
        chart:SetData(bars)
        check(chart.yLabels[1]:GetWidth() == 90 and plain(chart.yLabels[1]:GetText()):find('00s 00c', 1, true),
            'Analytics chart reserves space for fixed money axis labels')
        local options = canvas:GetParent()
        options:GetScript('OnShow')(options)
        check(canvas:GetText():find('00g 00s 00c', 1, true), 'Blizzard Settings reflects the saved price mode on show')
        selection = 'no_copper'
        canvas:Click('LeftButton')
        check(theme.GetPriceDisplayMode() == 'no_copper' and not plain(moverPrice:GetText()):find('c', 1, true),
            'Blizzard Settings changes the mode and refreshes Quick Look without copper')
        local repaints = 0
        local origRepaintVisible = provider.RepaintVisible
        provider.RepaintVisible = function(self, ...)
            repaints = repaints + 1
            if origRepaintVisible then return origRepaintVisible(self, ...) end
        end
        canvas:Click('RightButton')
        chart:SetData(bars)
        check(chart.yLabels[1]:GetWidth() == 64, 'Analytics chart restores its Standard axis spacing after reset')
        chart:Hide()
        check(theme.GetPriceDisplayMode() == 'compact' and refreshes == 3 and invalidations == 0 and repaints >= 1,
            'Right-click restores Standard and currency switches repaint without invalidating catalog prices')
        provider.RepaintVisible = origRepaintVisible
        theme.OpenDropDown, provider.Invalidate, app.refresh = oldOpen, oldInvalidate, oldRefresh
    end
    check(frame.addButton._points[1][4]==0 and frame.addButton:GetWidth()==132
        and frame.searchButton._points[1][4]==535 and frame.searchButton:GetWidth()==89,
        'Quick Look exposes the cart and search actions at opposite footer edges')
    do
        local function blend(foreground, background)
            local alpha=foreground[4] or 1
            return {foreground[1]*alpha+background[1]*(1-alpha), foreground[2]*alpha+background[2]*(1-alpha),
                foreground[3]*alpha+background[3]*(1-alpha)}
        end
        local function luminance(rgb)
            local function linear(channel)
                return channel <= 0.04045 and channel/12.92 or ((channel+0.055)/1.055)^2.4
            end
            return 0.2126*linear(rgb[1])+0.7152*linear(rgb[2])+0.0722*linear(rgb[3])
        end
        local function assertContrast(ink, background, label)
            check(ink ~= nil, label..' has painted ink')
            local foreground, backdrop=luminance(blend(ink, background)), luminance(background)
            local ratio=(math.max(foreground,backdrop)+0.05)/(math.min(foreground,backdrop)+0.05)
            check(ratio>=3, string.format('%s contrast is %.2f:1', label, ratio))
        end
        local function assertColor(actual, expected, label)
            check(sameColor(actual,expected), label..' repaints with the current palette')
        end
        local function assertTextContrast(fs, background, label)
            assertContrast(fs._lastColor, background, label)
            for a,r,g,b in fs:GetText():gmatch('|c(%x%x)(%x%x)(%x%x)(%x%x)') do
                assertContrast({tonumber(r,16)/255,tonumber(g,16)/255,tonumber(b,16)/255,tonumber(a,16)/255},
                    background, label..' embedded color')
            end
        end
        local function surfaceBackground(widget, asset, expected, base, label, radius)
            for _, texture in ipairs({widget:GetRegions()}) do
                if texture._layer=='BACKGROUND' and texture:GetTexture()==asset then
                    if radius then
                        check(texture:GetWidth()==radius and texture:GetHeight()==radius, label..' has concentric corner slices')
                    end
                    assertColor(texture._vertexColor,expected,label)
                    return blend(texture._vertexColor,base)
                end
            end
            error(label..' is missing its background texture')
        end
        local function checkMetricTheme(widgets, background, pal)
            local label=widgets.name:GetText()
            assertColor(widgets.name._lastColor,pal.text,label..' name')
            assertColor(widgets.qty._lastColor,pal.textSecondary,label..' quantity')
            assertColor(widgets.price._lastColor,pal.text,label..' value')
            assertColor(widgets.rule._colorTexture,{pal.textMuted[1],pal.textMuted[2],pal.textMuted[3],0.78},label..' rule')
            assertColor(widgets.active._colorTexture,pal.glassHover,label..' selection')
            if widgets.active:IsShown() then background=blend(widgets.active._colorTexture,background) end
            for _, key in ipairs({'name','qty','price','impact','pct','fixed'}) do
                if widgets[key]:IsShown() then assertTextContrast(widgets[key],background,label..' '..key) end
            end
        end

        local line=chart.trace.lines[7]
        local prevQlSkin=ns.Theme.GetSkin()
        ns.Theme.SetSkin('standard',true)
        for _, mode in ipairs({'light','dark'}) do
            ns.Theme.SetMode(mode)
            local pal,assets=ns.Theme.PALETTES[mode],ns.Theme.ASSETS
            local muted,red=quickLookInk(frame,'textMuted'),quickLookInk(frame,'accentRed')
            local hudCorner=frame.surface.fill.pieces[1]
            local hudFill=hudCorner._vertexColor
            check(frame.surface.kind=='glass_r22' and frame.surface.specular==nil and hudCorner:GetWidth()==22,
                'Quick Look uses the curved outer glass surface')
            assertColor(hudFill,mode=='dark' and pal.toolbarBg or pal.winBg,'Quick Look surface')
            local hudBackground=blend(hudFill,pal.winBg)
            check(frame:IsShown() and frame.palette==pal and chart:IsShown() and chart.trace.lines[7]==line and line:IsShown(),
                mode..' theme preserves the pinned HUD and its expanded chart')
            local scrollBackground
            for _, section in ipairs({{frame.overviewPanel,frame.overviewHeaders,overview,pal.cardBg},
                    {frame.moverPanel,frame.moverHeaders,frame.movers,pal.cardBg},
                    {frame.scrollPanel,frame.scrollHeaders,{scroll,listings},pal.cardBg}}) do
                local title=section[2][1]:GetText()
                local background=surfaceBackground(section[1],assets.glass_r12_fill,section[4],hudBackground,title,12)
                if section[1]==frame.scrollPanel then scrollBackground=background end
                for _, header in ipairs(section[2]) do
                    assertColor(header._lastColor,muted,header:GetText())
                    assertTextContrast(header,background,header:GetText())
                end
                for _, widgets in ipairs(section[3]) do checkMetricTheme(widgets,background,pal) end
            end
            for _, fs in ipairs({frame.whereToBuy,frame.breakEven}) do
                assertColor(fs._lastColor,pal.textSecondary,fs:GetText())
                assertTextContrast(fs,scrollBackground,fs:GetText())
            end
            assertColor(listings.trace.lines[7]._colorTexture,red,'scroll listing sparkline')
            assertContrast(listings.trace.lines[7]._colorTexture,scrollBackground,'scroll listing sparkline')
            local pills=surfaceBackground(frame.win24Btn:GetParent(),assets.pill_fill,pal.glassFill,hudBackground,'history control')
            for _, button in ipairs({frame.win24Btn,frame.win7dBtn}) do
                local label=button.fs:GetText()
                local fill=button._mmPlate.active and pal.pillThumb or pal.pillTrack
                local background=surfaceBackground(button,assets.pill_fill,fill,pills,label..' pill')
                assertColor(button.fs._lastColor,pal.text,label..' label')
                assertTextContrast(button.fs,background,label..' label')
            end
            local chartBackground=surfaceBackground(chart,assets.glass_r12_fill,pal.cardBg,hudBackground,'expanded chart',12)
            assertColor(chart.title._lastColor,pal.text,'expanded chart title')
            assertColor(chart.value._lastColor,pal.text,'expanded chart value')
            assertColor(chart.pct._lastColor,red,'rising reagent chart percentage')
            for _, key in ipairs({'title','value','impact','pct'}) do
                assertTextContrast(chart[key],chartBackground,'expanded chart '..key)
            end
            for _, axis in ipairs(chart.axis) do
                assertColor(axis._lastColor,muted,'chart axis')
                assertTextContrast(axis,chartBackground,'chart axis')
            end
            for _, tick in ipairs(chart.ticks) do
                assertColor(tick._lastColor,pal.textSecondary,'chart tick')
                assertTextContrast(tick,chartBackground,'chart tick')
            end
            assertColor(line._colorTexture,red,'chart line')
            assertColor(chart.trace.dots[7]._vertexColor,red,'chart dot')
            assertContrast(line._colorTexture,chartBackground,'chart line')
            local hit=chart.hits[7]
            hit:GetScript('OnEnter')(hit)
            local readoutBackground=surfaceBackground(frame.readout,assets.glass_r8_fill,pal.cardAltBg,chartBackground,'chart readout')
            assertColor(frame.dayReadout._lastColor,pal.textSecondary,'chart readout text')
            assertTextContrast(frame.dayReadout,readoutBackground,'chart readout text')
            hit:GetScript('OnLeave')(hit)
        end
        ns.Theme.SetSkin(prevQlSkin,true)
    end
    scroll.expandBtn:Click('LeftButton')
    check(chart:IsShown() and chart.title:GetText()=='Recipe scroll — 7d' and chart.trace.dots[7]:IsShown(),
        'the recipe scroll expandBtn expands its own weekly price chart')
    checkBelow(frame,chart,frame.scrollPanel,'the recipe scroll chart opens directly below the source panel')
    checkBelow(frame,frame.footer,chart,'the footer moves below the recipe scroll chart')
    frame.mouseOver=true
    frame:GetScript('OnEvent')(frame,'GLOBAL_MOUSE_DOWN','LeftButton')
    check(frame:IsShown(),'inside clicks leave Quick Look open')
    frame.mouseOver=false
    frame:GetScript('OnEvent')(frame,'GLOBAL_MOUSE_DOWN','LeftButton')
    check(not frame:IsShown() and not frame.keyboard and not frame._events.GLOBAL_MOUSE_DOWN,'outside clicks close and release listeners')
    check(provider.OpenQuickLook(recipeKey,true)==frame,'recipe key opens the same frame')
    frame:GetScript('OnKeyDown')(frame,'A')
    check(frame:IsShown() and frame.propagate,'ordinary keys still propagate')
    frame:GetScript('OnKeyDown')(frame,'ESCAPE')
    check(not frame:IsShown() and not frame.propagate,'Escape dismisses Quick Look')
    check(provider.OpenQuickLook(13512,true)==frame,'item ID opens the same frame')
    frame.closeButton:Click()
    check(not frame:IsShown(),'circular close button dismisses Quick Look')
    provider.OpenQuickLook(row,false)
    frame:GetScript('OnUpdate')(frame,0.25)
    check(not frame:IsShown(),'unpinned Quick Look closes after the pointer leaves')

    local extraRow={}
    for k,v in pairs(row) do extraRow[k]=v end
    extraRow.key='quick-look-five-reagents'
    extraRow.recipe={outputItemID=13512,reagents={{13468,1},{13463,30},{13465,10},{8925,1},{3371,2}}}
    extraRow.sourceLabel,extraRow.craftAbility='Trainer',nil
    provider.OpenQuickLook(extraRow,true)
    local track,thumb=frame.moverScrollTrack,frame.moverScrollThumb
    check(track:IsShown() and frame.moverOffset==0 and #frame.movers==4 and frame.moverPanel:GetHeight()==132
        and frame.whereToBuy:GetText()=='Where to buy: Trainer' and frame.scrollRow.fixed:GetText()=='TRAINER',
        'five reagents show four visible slots and the trainer source in the fixed layout')
    checkUnavailableScroll(frame,'TRAINER')
    check(track:GetHeight()==102 and thumb:GetHeight()==82 and track._points[1][4]==612 and track._points[1][5]==-23,
        'five reagents have a proportional scrollbar thumb')
    frame.SetMoverScroll(99)
    check(frame.moverOffset==1,'the reagent scroll setter clamps at the final row')
    frame.SetMoverScroll(-99)
    check(frame.moverOffset==0,'the reagent scroll setter clamps at the first row')
    frame.moverPanel:GetScript('OnMouseWheel')(frame.moverPanel,-1)
    check(frame.moverOffset==1 and frame.movers[4].name:GetText()==frame.data.movers[5].name
        and frame.movers[1].pct:GetText()=='-12.5%' and thumb._points[1][5]==-20,
        'wheel down reveals the fifth reagent and repaints its percentage in the recycled slot')
    track:GetScript('OnMouseWheel')(track,-1)
    check(frame.moverOffset==1,'wheel scrolling clamps at the final reagent')
    frame.movers[1]:GetScript('OnMouseWheel')(frame.movers[1],1)
    check(frame.moverOffset==0,'wheel up over a reagent returns to the first row')
    local oldCursor=GetCursorPosition
    GetCursorPosition=function() return 0,track:GetTop()-100 end
    track:GetScript('OnMouseDown')(track,'LeftButton')
    check(frame.moverOffset==1,'clicking below the scrollbar thumb scrolls down')
    GetCursorPosition=function() return 0,track:GetTop() end
    track:GetScript('OnMouseDown')(track,'LeftButton')
    check(frame.moverOffset==0,'clicking above the scrollbar thumb scrolls up')
    local oldTrackScale=track:GetScale()
    track:SetScale(1.25)
    GetCursorPosition=function() return 0,(track:GetTop()-100)*track:GetEffectiveScale() end
    track:GetScript('OnMouseDown')(track,'LeftButton')
    check(frame.moverOffset==1,'scrollbar track clicks account for the effective UI scale')
    track:SetScale(oldTrackScale)
    GetCursorPosition=oldCursor
    provider.OpenQuickLook(row,true)
    check(frame.moverOffset==0 and not frame.moverScrollTrack:IsShown(),'opening another recipe resets reagent scrolling')
    local emptyRow={}
    for k,v in pairs(row) do emptyRow[k]=v end
    emptyRow.key='quick-look-no-reagents'
    emptyRow.recipe={outputItemID=13512,reagents={}}
    provider.OpenQuickLook(emptyRow,true)
    check(frame.moverEmpty:IsShown() and frame.moverEmpty:GetText()=='No reagents listed'
        and frame.moverEmpty.justifyH=='CENTER' and not frame.movers[1]:IsShown()
        and not frame.moverScrollTrack:IsShown(),'recipes without reagents show the centered empty state')
    provider.OpenQuickLook(row,true)
    frame.addButton:Click()
    check(frame.addButton:GetText()=='Added (1x)' and app.getRecipeShoppingQty(row)==1,'cart action queues one craft and confirms the addition')
    AuctionHouseFrame:Hide()
    local beforeClosedSearch=ahCalls
    frame.searchButton:Click()
    check(frame.banner:IsShown() and ahCalls==beforeClosedSearch and frame.bannerText:GetText():find('14 listed',1,true)
        and frame.bannerText:GetText():find('4m ago',1,true),'closed AH shows the local scan price, listing count and age')
    frame.searchButton:Click()
    check(not frame.banner:IsShown(),'closed AH button toggles the inline result')
    local previousQuote = livePrices[13512]
    local quotedAt, scannedAt = time()-3600, time()-120
    livePrices[13512] = { lastPrice = 1, lastAt = quotedAt, qty = 3, at = scannedAt }
    local function checkBidOnlyBanner(source)
        provider.RefreshQuickLook()
        for _, mode in ipairs({ 'dark', 'light' }) do
            ns.Theme.SetMode(mode)
            frame.searchButton:Click()
            local bannerText = frame.bannerText:GetText()
            check(frame.banner:IsShown() and bannerText:find('No buyout',1,true) and bannerText:find('3 listed',1,true)
                and bannerText:find('2m ago',1,true) and not bannerText:find('Lowest',1,true),
                mode .. ' bid-only ' .. source .. ' banner displays current quantity and age without a stale buyout')
            frame.searchButton:Click()
        end
    end
    checkBidOnlyBanner('Browse')
    local oldAHAPI, oldTime, oldOutputDaily = C_AuctionHouse, time, daily[13512]
    local oldLots = MerchantMasterDB.ahLots
    daily[13512], MerchantMasterDB.ahLots = nil, nil
    _G.time = function() return scannedAt end
    _G.C_AuctionHouse = setmetatable({
        HasFullItemSearchResults = function() return true end,
        GetNumItemSearchResults = function() return 3 end,
        GetItemSearchResultInfo = function() return { quantity = 1, buyoutAmount = 0 } end,
    }, { __index = oldAHAPI })
    ns.MarketScan.HandleEvent('ITEM_SEARCH_RESULTS_UPDATED', { itemID = 13512 })
    _G.C_AuctionHouse, _G.time = oldAHAPI, oldTime
    check(livePrices[13512].price == nil and livePrices[13512].qty == 3 and not livePrices[13512].absent and livePrices[13512].lastAt == quotedAt,
        'Complete bid-only ItemSearch leaves no buyout price, records listed qty=3 (not absent), and preserves the last positive quote timestamp')
    checkBidOnlyBanner('ItemSearch')
    daily[13512], MerchantMasterDB.ahLots = oldOutputDaily, oldLots
    ns.Theme.SetMode('dark')
    livePrices[13512] = previousQuote
    AuctionHouseFrame:Show()
    frame.searchButton:Click()
    check(ahCalls==beforeClosedSearch+1 and not frame.banner:IsShown(),'open AH dispatches the existing search')
    AuctionHouseFrame:Hide()
    provider.CloseQuickLook()
    app.searchAH=oldAH
    _G.IsAltKeyDown,_G.IsShiftKeyDown=oldAlt,oldShift
    ns.GetItemMarketPrice = priorVialMarket
    livePrices[13521]=oldScrollQuote
    MerchantMasterDB.ahDaily,MerchantMasterDB.ahHistory=oldDaily,oldHistory
    MerchantMasterDB.ahSnapshots,MerchantMasterDB.quickLookWindow,MerchantMasterDB.priceDisplayMode=oldSnapshots,oldWindow,oldMode
end
checkRecipeQuickLook()

do
    local db, scanner = MerchantMasterDB, ns.MarketScan
    local oldAH, oldTime, oldTheme = C_AuctionHouse, time, ns.Theme.GetMode()
    local oldMode, oldRefreshAt = db.priceDisplayMode, db.lastRefreshAt
    local oldAppPrices, oldNSPrices = app.ahPrices, ns.ahPrices
    local saved, economy = {}, ns.DetectActiveEconomy()
    local fields = { 'ahPrices', 'ahDaily', 'ahHistory', 'ahSnapshots', 'ahLots', 'ahVariants', 'sellerStats', 'econSnapshots', 'regionSalesCache' }
    for _, field in ipairs(fields) do
        saved[field], db[field] = db[field], {}
    end
    local hood, vial = 7048, 8925
    local latest = math.floor(time() / 86400) * 86400 + 3600
    local browseAt = latest - 600
    local day = math.floor(browseAt / 86400)
    local hoodRow = { recipe = ns.RECIPES_BY_OUTPUT[hood][1], name = ns.ItemName(hood), outputItemID = hood }
    local vialRow = { recipe = { outputItemID = 13512, reagents = {{vial, 2}} }, name = ns.ItemName(13512) }
    local vendor = assert(ns.GetRecipeVendorBuyPrice(vial, ns.VENDOR_REAGENTS[vial]))
    db.priceDisplayMode = 'no_copper'
    _G.time = function() return browseAt end
    _G.C_AuctionHouse = setmetatable({
        GetBrowseResults = function() return {
            { itemKey = { itemID = hood }, totalQuantity = 3, minPrice = 300 },
            { itemKey = { itemID = hood, itemSuffix = 9 }, totalQuantity = 9, minPrice = 100 },
        } end,
        HasFullItemSearchResults = function() return true end,
        GetNumItemSearchResults = function() return 1 end,
        GetItemSearchResultInfo = function() return { quantity = 3, buyoutAmount = 900 } end,
    }, { __index = oldAH })
    AuctionHouseFrame:Show()
    check(app.refreshAllMarketValues(), 'Full Browse starts for the Quick Look fixtures')
    scanner.HandleEvent('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED')
    local prices, daily, history = db.ahPrices[economy], db.ahDaily[economy], db.ahHistory[economy]
    check(daily[vial][1].at == browseAt and daily[vial][1].lastQ == 0 and daily[vial][1].obsP == 0,
        'Full Browse records the Crystal Vial empty-market snapshot')
    _G.time = function() return latest end
    scanner.HandleEvent('ITEM_SEARCH_RESULTS_UPDATED', { itemID = hood })
    check(prices[hood].at == latest and prices[hood].qty == 3 and daily[hood][1].lastQ == 12,
        'Newer base Search updates the Hood price cache while Browse retains all 12 listings')
    AuctionHouseFrame:Hide()
    local function banner(row)
        local frame = provider.OpenQuickLook(row, true)
        frame.searchButton:Click()
        local text = frame.bannerText:GetText():gsub('|c%x%x%x%x%x%x%x%x', ''):gsub('|r', '')
        provider.CloseQuickLook()
        return text
    end
    local browseBucket, browseRing, searchPrice = daily[hood][1], history[hood], prices[hood]
    for _, theme in ipairs({ 'dark', 'light' }) do
        ns.Theme.SetMode(theme)
        local text = banner(hoodRow)
        check(text:find('Lowest 1s', 1, true) and text:find('12 listed', 1, true) and text:find('10m ago', 1, true),
            theme .. ' Quick Look uses the Azure Silk Hood Browse price, quantity and age after a base-only Search')

        local legacyAt = browseAt - 86400
        local legacyBucket = { d = day - 1, at = legacyAt, lastP = 100, lastQ = 12 }
        daily[hood][1], prices[hood] = legacyBucket, nil
        history[hood] = { { t = legacyAt, p = 100, q = 12 }, { t = legacyAt + 600, p = 300, q = 3 } }
        check(banner(hoodRow):find('Lowest 1s', 1, true), theme .. ' legacy daily bucket recovers its exact history buyout')
        history[hood] = nil
        check(banner(hoodRow):find('No buyout', 1, true), theme .. ' legacy daily bucket needs confirmation for its last price')
        prices[hood] = { at = legacyAt, price = 100, qty = 12 }
        db.ahVariants[economy][hood] = nil
        local sellerCoverage = db.sellerStats[economy].coverage
        local coveredHoodKeys = sellerCoverage[hood]
        sellerCoverage[hood] = nil
        check(banner(hoodRow):find('Lowest 1s', 1, true), theme .. ' legacy daily bucket recovers its exact cached buyout')
        sellerCoverage[hood] = coveredHoodKeys
        legacyBucket.obsP = 0
        history[hood] = { { t = legacyAt, p = 100, q = 12 } }
        check(banner(hoodRow):find('No buyout', 1, true), theme .. ' explicit zero stays No buyout with matching positive quotes')
        daily[hood][1], history[hood], prices[hood] = browseBucket, browseRing, searchPrice
        db.ahVariants[economy][hood] = true

        local frame = provider.OpenQuickLook(vialRow, true)
        local mover = frame.movers[1]
        check(frame.data.movers[1].pureVendor and mover.fixed:IsShown() and mover.fixed:GetText() == 'VENDOR'
            and mover.pct:GetText() == '0.0%',
            theme .. ' empty Browse market keeps Crystal Vial VENDOR and 0.0%')
        check(frame.data.cost.days == 7, theme .. ' Crystal Vial craft cost uses all seven days')
        for i = 1, 7 do
            check(frame.data.cost.values[i] == 2 * vendor, theme .. ' Crystal Vial keeps the vendor cost on day ' .. i)
        end
        provider.CloseQuickLook()

        db.priceDisplayMode = 'compact'
        local thread, today = 2321, math.floor(latest / 86400)
        prices[thread] = { at = latest, price = 100, qty = 12 }
        daily[thread] = { { d = today - 1, at = today * 86400 - 1, lastP = 1, obsP = 1, lastQ = 1 } }
        local function checkThreadQuote(label)
            local threadFrame = provider.OpenQuickLook(hoodRow, true)
            local threadData, threadWidgets
            for i, reagent in ipairs(threadFrame.data.movers) do
                if reagent.itemID == thread then
                    threadData, threadWidgets = reagent, threadFrame.movers[i]
                    break
                end
            end
            check(threadData and not threadData.pureVendor and threadWidgets.fixed:IsShown()
                and threadWidgets.fixed:GetText() == 'VENDOR'
                and threadWidgets.impact:GetText():gsub('|c%x%x%x%x%x%x%x%x', ''):gsub('|r', '') == '+99c',
                theme .. ' Fine Thread ' .. label .. ' renders VENDOR and +99c')
            provider.CloseQuickLook()
        end
        checkThreadQuote('legacy quote with a yesterday observation')
        daily[thread][2] = { d = today, at = latest - 300, lastP = 1, obsP = 1, lastQ = 1 }
        prices[thread].itemWide = true
        checkThreadQuote('newer item-wide quote after an earlier observation today')
        db.priceDisplayMode = 'no_copper'
    end
    for _, field in ipairs(fields) do db[field] = saved[field] end
    app.ahPrices, ns.ahPrices = oldAppPrices, oldNSPrices
    db.priceDisplayMode, db.lastRefreshAt = oldMode, oldRefreshAt
    _G.C_AuctionHouse, _G.time = oldAH, oldTime
    ns.Theme.SetMode(oldTheme)
end

do
    local db, ui, stats = MerchantMasterDB, app.ui, ns.RecipeStats
    local oldDaily, oldHistory, oldShopping, oldQueue = db.ahDaily, db.ahHistory, db.shoppingList, db.writTurnInQueue
    local oldShift, oldMode = _G.IsShiftKeyDown, db.priceDisplayMode
    local oldSnapshots, oldWindow, oldWritMode, oldCrateMode = db.ahSnapshots, db.quickLookWindow, db.writMode, db.crateMode
    local oldQuickLookRows = app.quickLookRows
    local economy, now = ns.CurrentEconomyInfo().effectiveKey, time()
    local today, hour = math.floor(now / 86400), math.floor(now / 3600) * 3600
    local daily, snapshots = {}, {}
    db.ahDaily, db.ahHistory, db.shoppingList, db.writTurnInQueue = { [economy] = daily }, {}, {}, {}
    db.ahSnapshots, db.quickLookWindow, db.writMode, db.crateMode = { [economy] = snapshots }, '7d', 'buy', 'buy'
    app.quickLookRows = {}
    _G.IsShiftKeyDown = function() return false end
    local function seed(id, price)
        daily[id] = {}
        for day = 1, 7 do
            daily[id][day] = { d = today - 7 + day, lastP = price + day * 10, lastQ = 19 - day,
                at = now - (7 - day) * 86400 }
        end
        snapshots[id] = { hour - 17 * 3600, price + 15, 18, now, price + 90, 12 }
    end
    for id, price in pairs({ [264066] = 1234, [8949] = 3400, [3821] = 180, [3820] = 231,
        [248704] = 2219, [4359] = 860, [2840] = 118, [4361] = 1800, [4363] = 2500 }) do seed(id, price) end

    local function find(rows, match)
        for _, row in ipairs(rows) do if match(row) then return row end end
    end
    local writRows = ns.BuildWritRows({ search = 'Elixir of Agility' })
    local writ = assert(find(writRows, function(row) return row.writID == 264066 end))
    local crateRows = ns.BuildCrateRows({ search = 'Apprentice Parts' })
    local crate = assert(find(crateRows, function(row) return row.crateID == 248704 and row.reagentID == 4359 end))
    writ.totalPrice, writ.writPrice, writ.pouchRefund, writ.pricePerRep = 4321, 1304, 7480, 4321 / writ.rep
    writ.cdInfo, writ.cdAvailable, writ.cdText = { available = false, shortText = '35m' }, false, '35m'
    writ.zone, writ.npc = 'The Hinterlands', 'Juo'
    writ.listed, writ.salesPerDay, writ.demand = 12, 6, nil
    crate.totalPrice, crate.cratePrice, crate.reward, crate.pricePerToken = 5432, 2289, 1000, 5432 / crate.tokens
    crate.listed, crate.salesPerDay, crate.demand = 12, 0.48, nil
    local options = { economy = economy, writMode = 'buy', crateMode = 'buy', ownedCounts = { [264066] = 2 } }
    local writLook = stats.BuildWritQuickLook(writ, options, now)
    local crateLook = stats.BuildCrateQuickLook(crate, options, now)
    local function checkModel(data, rowID, targetID, tag, targetTag, chartKey, refundKey)
        check(#data.days == 7 and data.chartSeries.netCost.days == 7 and data.chartSeries[chartKey].days == 7,
            data.kind .. ' uses seven aligned observations')
        local last = data.days[7]
        local primaryPrice = last.writPrice or last.cratePrice
        check(last.d == today and last.netCost == primaryPrice + last[chartKey] - last[refundKey],
            data.kind .. ' subtracts its cashback from the combined acquisition cost')
        check(data.movers[1].itemID == rowID and data.movers[1].qty == 1 and data.movers[1].tag == tag
            and data.movers[2].itemID == targetID and data.movers[2].tag == targetTag,
            data.kind .. ' pins the two acquisition items in order')
        local hasIndentedReagent = false
        for _, m in ipairs(data.movers) do
            if (m.indent or 0) > 0 and m.tag == 'Reagent' then hasIndentedReagent = true; break end
        end
        check(data.movers[1].days == 7 and data.movers[1].impact == 60 and data.movers[1].deltaPct > 0
            and not hasIndentedReagent,
            data.kind .. ' carries history trends and omits craft reagent movers in Buy mode')
        local overview = data.overviewRows
        check(#overview == 6 and overview[4].fixed and overview[4].liveValue == last[refundKey]
            and overview[1].series == data.chartSeries.netCost and overview[1].series.pct > 0,
            data.kind .. ' supplies a fixed cashback row and a percentage change for net cost')
    end
    checkModel(writLook, 264066, 8949, 'Writ', 'Turn-In', 'turnInCost', 'pouchRefund')
    checkModel(crateLook, 248704, 4359, 'Crate', 'Bundle', 'bundleCost', 'reward')
    local craftWrit={}
    for key,value in pairs(writ) do craftWrit[key]=value end
    craftWrit.mode='Craft'
    local craftWritLook=stats.BuildWritQuickLook(craftWrit,{economy=economy,writMode='craft',ownedCounts={[264066]=2}},now)
    check(#craftWritLook.movers >= 4 and craftWritLook.movers[3].indent > 0 and craftWritLook.movers[3].tag == 'Reagent',
        'Writ Craft mode carries an indented recipe breakdown')
    local craftCrate={}
    for key,value in pairs(crate) do craftCrate[key]=value end
    craftCrate.mode='Craft'
    local craftCrateLook=stats.BuildCrateQuickLook(craftCrate,{economy=economy,crateMode='craft',ownedCounts={[264066]=2}},now)
    check(#craftCrateLook.movers >= 4 and craftCrateLook.movers[3].indent > 0 and craftCrateLook.movers[3].tag == 'Reagent',
        'Crate Craft mode carries an indented recipe breakdown')
    local selectedBundle
    for _,mover in ipairs(craftCrateLook.movers) do
        if mover.itemID==craftCrate.reagentID and mover.tag=='Bundle' then selectedBundle=mover; break end
    end
    check(selectedBundle and craftCrateLook.chartSeries.bundleCost.values[7]
        == selectedBundle.series.values[7]*selectedBundle.qty,
        'Crate Craft override keeps selected bundle chart and mover series aligned')
    local unavailableWrit={}
    for key,value in pairs(writ) do unavailableWrit[key]=value end
    unavailableWrit.mode,unavailableWrit.craftCost,unavailableWrit.buyCost=nil,nil,nil
    local unavailableWritLook = stats.BuildWritQuickLook(unavailableWrit,options,now)
    check(unavailableWritLook.subtitle:find('Price unavailable',1,true)
        and unavailableWritLook.meta.mode == 'Price unavailable',
        'Unpriced Writ shows unavailable pricing instead of Buy AH')
    local unavailableCrate={}
    for key,value in pairs(crate) do unavailableCrate[key]=value end
    unavailableCrate.mode,unavailableCrate.craftTotal,unavailableCrate.buyTotal=nil,nil,nil
    check(stats.BuildCrateQuickLook(unavailableCrate,options,now).subtitle:find('Price unavailable',1,true),
        'Unpriced Crate shows unavailable pricing instead of Buy AH')
    check(writLook.movers[1].owned == 2 and writLook.meta.canQueue and writLook.meta.cdText == '35m'
        and writLook.subtitle:find('The Hinterlands', 1, true) and writLook.subtitle:find('Juo', 1, true),
        'Writ HUD includes ownership, turn-in area, NPC, and remaining cooldown')
    check(crateLook.meta.canAddToList and crateLook.badge:find('Favor', 1, true) and crateLook.subtitle:find('Cashback', 1, true),
        'Crate HUD includes Favor, cashback, and cart action')
    check(stats.BuildQuickLook(writ, options, now).kind == 'writ' and stats.BuildQuickLook(crate, options, now).kind == 'crate',
        'The shared Quick Look builder recognizes both turn-in row types')
    local ammo = find(ns.BuildWritRows({ search = 'Crafted Solid Shot' }), function(row) return row.writID == 264037 end)
    local craftAmmo = {}
    for k, v in pairs(ammo) do craftAmmo[k] = v end
    craftAmmo.mode = 'Craft'
    local ammoLook = stats.BuildWritQuickLook(craftAmmo, { economy = economy, writMode = 'craft' }, now)
    check(ammoLook.movers[2].qty == 200 and ammoLook.movers[3].qty == 1 and ammoLook.movers[4].qty == 1,
        'A Writ requiring 200 bullets shows the materials for one 200-bullet craft')

    local function openFromRow(tab, row, tableWidget, second)
        app.setTab(tab)
        local rows = { row, second }
        tableWidget.setRows(rows)
        app.quickLookRows[row.writID and 'writ' or 'crate'] = rows
        local first = tableWidget.scrollBox._frames[1]
        first.cells[1]:Click('LeftButton')
        local frame = provider.GetQuickLookFrame()
        check(frame:IsShown() and frame.row == row and frame.pinned, tab .. ' row left-click opens the shared HUD')
        return frame, first
    end
    local function checkNameCellToggle(tab, row, tableWidget, expectedID)
        local oldSearch, ahShown = app.searchAH, AuctionHouseFrame:IsShown()
        local searches = 0
        AuctionHouseFrame:Show()
        app.searchAH = function(_, qty, itemID)
            check(qty == 1 and itemID == expectedID, tab .. ' name searches for one of the selected item')
            searches = searches + 1
        end
        local hud, rowFrame = openFromRow(tab, row, tableWidget)
        check(searches == 1, tab .. ' name searches the AH when it opens Quick Look')
        rowFrame.cells[1]:Click('LeftButton')
        check(not hud:IsShown() and searches == 1, tab .. ' name closes Quick Look without another AH search')
        app.searchAH = oldSearch
        AuctionHouseFrame:SetShown(ahShown)
    end
    local function checkModes(frame)
        local oldOpen = ns.Theme.OpenDropDown
        for _, mode in ipairs({ 'compact', 'no_copper', 'full_fixed' }) do
            ns.Theme.OpenDropDown = function(_, _, _, choose) choose(mode) end
            ui.priceFmtBtn:Click('LeftButton')
            local price, reward = frame.movers[1].price, frame.overviewRows[4].price
            check(frame:IsShown() and price.justifyH == 'RIGHT' and reward.justifyH == 'RIGHT'
                and plain(price:GetText()) == plain(ns.Theme.FormatMoneyText(frame.data.movers[1].unitPrice))
                and plain(reward:GetText()) == plain(ns.Theme.FormatMoneyText(frame.data.overviewRows[4].liveValue)),
                frame.data.kind .. ' live Options repaint aligns and formats prices in ' .. mode)
        end
        ns.Theme.OpenDropDown = oldOpen
        local oldMode, optionsShown = db.priceDisplayMode, ui.optionsFrame:IsShown()
        ui.optionsFrame:Show()
        ui.optPriceFmtBtn:Click('LeftButton')
        local menu = ns.Theme.GetDropDownMenu()
        check(menu and menu:IsShown(), 'Options Price Format opens its theme dropdown')
        ui.optionsFrame.mouseOver = true
        frame:GetScript('OnEvent')(frame, 'GLOBAL_MOUSE_DOWN', 'LeftButton')
        check(frame:IsShown(), 'GLOBAL_MOUSE_DOWN over Options preserves Quick Look')
        ui.optionsFrame.mouseOver = false
        ui.priceFmtBtn.mouseOver = true
        frame:GetScript('OnEvent')(frame, 'GLOBAL_MOUSE_DOWN', 'LeftButton')
        check(frame:IsShown(), 'GLOBAL_MOUSE_DOWN over the sidebar Price Format control preserves Quick Look')
        ui.priceFmtBtn.mouseOver = false
        ui.optPriceFmtBtn.mouseOver = true
        frame:GetScript('OnEvent')(frame, 'GLOBAL_MOUSE_DOWN', 'LeftButton')
        check(frame:IsShown(), 'GLOBAL_MOUSE_DOWN over the Options Price Format control preserves Quick Look')
        ui.optPriceFmtBtn.mouseOver = false
        menu.mouseOver = true
        frame:GetScript('OnEvent')(frame, 'GLOBAL_MOUSE_DOWN', 'LeftButton')
        check(frame:IsShown(), 'GLOBAL_MOUSE_DOWN over a visible theme dropdown preserves Quick Look')
        menu.mouseOver = false
        local oldBlizzardDropdown = _G.DropDownList1
        _G.DropDownList1 = CreateFrame('Frame')
        _G.DropDownList1.mouseOver = true
        frame:GetScript('OnEvent')(frame, 'GLOBAL_MOUSE_DOWN', 'LeftButton')
        check(frame:IsShown(), 'GLOBAL_MOUSE_DOWN over a visible Blizzard dropdown preserves Quick Look')
        _G.DropDownList1 = oldBlizzardDropdown
        local option = menu.rows[2]
        option.mouseOver = true
        frame:GetScript('OnEvent')(frame, 'GLOBAL_MOUSE_DOWN', 'LeftButton')
        option:Click('LeftButton')
        option.mouseOver = false
        check(frame:IsShown() and db.priceDisplayMode == 'no_copper' and not menu:IsShown()
            and plain(frame.overviewRows[4].price:GetText()) == plain(ns.Theme.FormatMoneyText(frame.data.overviewRows[4].liveValue)),
            'Selecting the visible Price Format option keeps Quick Look open and repaints the values')
        ui.optionsFrame:SetShown(optionsShown)
        db.priceDisplayMode = oldMode
    end

    local function checkBannerLayout(frame)
        local kind = frame.kind
        local height, footerY = frame:GetHeight(), frame.footer._points[1][5]
        local chartY = frame.expandChart._points[1][5]
        frame.searchButton:Click()
        check(frame.banner:IsShown() and frame.bannerText:GetText():find('12 listed', 1, true)
            and frame:GetHeight() == height + frame.banner:GetHeight() + 6
            and frame.expandChart:IsShown() and frame.expandChart._points[1][5] == chartY,
            kind .. ' adds the closed-AH banner without moving the expanded chart')
        checkBelow(frame, frame.banner, frame.scrollPanel, kind .. ' banner follows the turn-in source')
        checkBelow(frame, frame.footer, frame.banner, kind .. ' footer moves below the banner')
        frame.searchButton:Click()
        check(not frame.banner:IsShown() and frame:GetHeight() == height and frame.footer._points[1][5] == footerY,
            kind .. ' hiding the banner restores the standard footer and HUD height')
    end

    local function checkTurnInHUD(frame, expect)
        local overview, chart, kind = frame.overviewRows, frame.expandChart, frame.kind
        check(frame:GetWidth() == 654 and frame.chart == nil and not chart:IsShown(), kind .. ' shares the collapsed Quick Look layout')
        checkQuickLookWindow(frame, '7d')
        checkOverview(frame, expect.labels)
        check(overview[2].pct:GetText() == expect.pricePct and overview[4].pct:GetText() == '0.0%'
            and overview[4].fixed:GetText() == 'FIXED',
            kind .. ' shows the acquisition price change and fixed reward')
        check(overview[5].price:GetText() == '12' and overview[5].pct:GetText() == '-33.3%'
            and plain(overview[6].price:GetText()) == expect.demand and overview[6].pct:GetText() == '+50.0%'
            and frame.data.overviewRows[6].liveValue == expect.ratio,
            kind .. ' derives Demand from listings and daily sales and shows both percentage changes')
        local dailyPct = overview[1].pct:GetText()
        check(dailyPct:match('^%+%d+%.%d%%$') and sameColor(overview[1].pct._lastColor, quickLookInk(frame, 'accentRed'))
            and sameColor(overview[1].price._lastColor, frame.palette.text),
            kind .. ' uses red ink for rising net cost and normal ink for its live value')
        local minMovers = (kind == 'writ' and (not frame.row or frame.row.mode ~= 'Craft') and db.writMode == 'buy') and 2 or 4
        check(frame.movers[minMovers]:IsShown() and frame.movers[1].pct:GetText() == expect.pricePct,
            kind .. ' displays its material rows with its acquisition price trend')
        check(frame.scrollPanel:GetHeight() == 36 and not frame.scrollRow:IsShown() and not frame.scrollListedRow:IsShown()
            and not frame.scrollHeaders[1]:IsShown() and not frame.breakEven:IsShown()
            and frame.whereToBuy:GetText() == expect.source, kind .. ' shows only the turn-in source in the compact source panel')
        check(frame.data.sourceInfo.whereToBuy == expect.source:sub(#'Turn-in source: ' + 1),
            kind .. ' model supplies the source detail for the caption')
        checkQuickLookWowhead(frame, expect.url)

        local collapsedHeight, label = frame:GetHeight(), expect.labels[1]
        overview[1].expandBtn:Click('LeftButton')
        check(chart:IsShown() and chart.title:GetText() == label .. ' — 7d' and chart.pct:GetText() == dailyPct
            and chart.trace.dots[1]:IsShown() and chart.trace.dots[7]:IsShown()
            and frame:GetHeight() == collapsedHeight + chart:GetHeight() + 6, kind .. ' expandBtn expands the weekly net cost chart')
        checkBelow(frame, chart, frame.overviewPanel, kind .. ' chart follows the overview panel')
        checkBannerLayout(frame)
        frame.win24Btn:Click('LeftButton')
        check(db.quickLookWindow == '24h', kind .. ' saves the hourly window')
        checkQuickLookWindow(frame, '24h')
        check(chart:IsShown() and chart.title:GetText() == label .. ' — 24h' and chart.trace.dots[24]:IsShown()
            and not chart.trace.dots[1]:IsShown(),
            kind .. ' keeps the chart open and plots the 24h timeline')
        frame.win7dBtn:Click('LeftButton')
        check(db.quickLookWindow == '7d' and chart:IsShown() and chart.title:GetText() == label .. ' — 7d'
            and not chart.hits[24]:IsShown(),
            kind .. ' restores the weekly chart')
        overview[1].expandBtn:Click('LeftButton')
        check(not chart:IsShown() and frame:GetHeight() == collapsedHeight, kind .. ' collapses the inline chart on a second expandBtn click')
    end

    local frame = openFromRow('writs', writ, ui.writsTable)
    check(frame.data.kind == 'writ' and frame.addButton:GetText() == '+ Queue Writ', 'Writ row selects Writ HUD labels and CTA')
    checkTurnInHUD(frame, {
        labels = {'Net turn-in cost', 'Writ scroll', 'Turn-in item', 'Coin pouch', 'AH listed', 'Demand'},
        pricePct = '+4.8%', demand = 'Warm', ratio = 6 / 12,
        source = 'Turn-in source: The Hinterlands — Juo (35m)', url = 'https://www.wowhead.com/forever/item=264066',
    })
    checkModes(frame)
    frame.addButton:Click('LeftButton')
    check(db.writTurnInQueue[writ.writID] == 1 and frame:IsShown(), 'Writ CTA queues one turn-in and keeps its HUD open')
    frame.addButton:Click('LeftButton')
    check(db.writTurnInQueue[writ.writID] == 2, 'Writ CTA increments a previously queued turn-in')
    app.setTab('crates')
    check(not frame:IsShown(), 'Changing tabs closes the Writ HUD')
    check(openFromRow('crates', crate, ui.cratesTable) == frame and frame.data.kind == 'crate', 'Crates reuse the same HUD')
    checkTurnInHUD(frame, {
        labels = {'Net crate cost', 'Empty crate', 'Bundle cost', 'Turn-in reward', 'AH listed', 'Demand'},
        pricePct = '+2.7%', demand = 'Cold', ratio = 0.48 / 12,
        source = 'Turn-in source: Waylaid Crate: Apprentice Parts (+' .. crate.tokens .. ' Favor, Mode ' .. crateLook.meta.mode .. ')',
        url = 'https://www.wowhead.com/forever/item=248704',
    })
    checkModes(frame)
    frame.addButton:Click('LeftButton')
    local demands = {}
    for _, entry in ipairs(db.shoppingList) do
        if entry.itemID then demands[entry.itemID] = entry.qty end
        for _, demand in ipairs(entry.demandList or {}) do demands[demand.itemID] = demand.qty end
    end
    check(demands[crate.crateID] == 1 and demands[crate.reagentID] == crate.reagentQty and frame:IsShown(),
        'Crate CTA adds the empty crate and the selected bundle to the unified cart')
    frame:GetScript('OnEvent')(frame, 'GLOBAL_MOUSE_DOWN', 'LeftButton')
    check(not frame:IsShown(), 'Outside click closes the Crate HUD')
    local otherCrate = assert(find(crateRows, function(row) return row.reagentID ~= crate.reagentID end))
    local _, first = openFromRow('crates', crate, ui.cratesTable, otherCrate)
    local second = ui.cratesTable.scrollBox._frames[2]
    second.mouseOver = true
    frame:GetScript('OnEvent')(frame, 'GLOBAL_MOUSE_DOWN', 'LeftButton')
    check(frame:IsShown(), 'Mouse down over another crate keeps the HUD open for in-place switching')
    second:Click('LeftButton')
    check(frame:IsShown() and frame.row == otherCrate, 'Clicking another crate updates the same HUD in place')
    second.mouseOver = false
    first:Click('LeftButton')
    check(frame:IsShown() and frame.row == crate, 'Clicking back restores the original crate')
    first:Click('LeftButton')
    check(not frame:IsShown(), 'Clicking the selected crate row toggles the HUD closed')
    checkNameCellToggle('writs', writ, ui.writsTable, writ.writID)
    checkNameCellToggle('crates', crate, ui.cratesTable, crate.crateID)
    openFromRow('crates', crate, ui.cratesTable)
    app.setTab('recipes')
    provider.OpenQuickLook(13512,true)
    provider.RefreshQuickLook()
    local sales=frame.overviewRows[4]
    check(frame.data.kind=='recipe' and sales.name:GetText()=='Sales per day' and not sales.fixed:IsShown()
        and sameColor(sales.price._lastColor,frame.palette.text) and frame.scrollRow:IsShown()
        and frame.scrollListedRow:IsShown() and frame.scrollPanel:GetHeight()==96,
        'reusing the HUD restores the recipe sales row and scroll section')
    frame = openFromRow('writs', writ, ui.writsTable)
    frame:GetScript('OnKeyDown')(frame, 'ESCAPE')
    check(not frame:IsShown(), 'Escape closes the Writ HUD')
    db.ahDaily, db.ahHistory, db.shoppingList, db.writTurnInQueue = oldDaily, oldHistory, oldShopping, oldQueue
    db.ahSnapshots, db.quickLookWindow, db.writMode, db.crateMode = oldSnapshots, oldWindow, oldWritMode, oldCrateMode
    app.quickLookRows = oldQuickLookRows
    _G.IsShiftKeyDown, db.priceDisplayMode = oldShift, oldMode
end

-- Real Azure Silk Hood inputs keep All Recipes and Writ acquisition decisions aligned.
do
    local oldMarket, oldTrend = ns.GetItemMarketPrice, ns.MarketScan.GetItemTrend7d
    local oldTheme = ns.Theme.GetMode()
    local now, economy = time(), ns.CurrentEconomyInfo().effectiveKey
    local today = math.floor(now / 86400)
    local prices = { [264049] = 100, [7048] = 900, [2321] = 1, [6260] = 50, [4305] = 100 }
    local threadHistory, threadToday, interiorThread
    ns.GetItemMarketPrice = function(id) return prices[id], 'AH' end
    ns.MarketScan.GetItemTrend7d = function(id)
        local points = {}
        for day = 1, 7 do
            local price = prices[id]
            if id == 2321 then
                if interiorThread then price = interiorThread[day]
                else price = (day == 7 and threadToday) or threadHistory or (day == 1 and 200) or (day == 2 and 1) or price end
            end
            if price then points[#points + 1] = { d = today - 7 + day, price = price } end
        end
        return { points = points }
    end
    local recipe = assert(ns.RECIPES_BY_OUTPUT[7048][1])
    local function findMover(data, id)
        for _, mover in ipairs(data.movers) do if mover.itemID == id then return mover end end
    end
    for _, theme in ipairs({ 'dark', 'light' }) do
        ns.Theme.SetMode(theme, true)
        local opts = { economy = economy, profMap = { tailoring = 300 }, subCraftMode = 'never', writMode = 'craft' }
        local row = { recipe = recipe, outputItemID = 7048 }
        local recipeLook = ns.RecipeStats.BuildQuickLook(row, opts, now)
        local writ = assert((function()
            for _, candidate in ipairs(ns.BuildWritRows(opts)) do
                if candidate.writID == 264049 then return candidate end
            end
        end)())
        local writLook = ns.RecipeStats.BuildWritQuickLook(writ, opts, now)
        check(recipeLook.cost.values[7] == 301 and writLook.cost.values[7] == 301,
            theme .. ' All Recipes and Writ use 1c AH Fine Thread in the 301c craft')
        check(findMover(recipeLook, 2321).series.values[1] == 100
            and not findMover(recipeLook, 2321).fixed and not findMover(writLook, 2321).fixed,
            theme .. ' per-day Fine Thread quote selects vendor or AH and current AH removes VENDOR badge')
        threadHistory = 200
        recipeLook = findMover(ns.RecipeStats.BuildQuickLook(row, opts, now), 2321)
        writLook = findMover(ns.RecipeStats.BuildWritQuickLook(writ, opts, now), 2321)
        check(not recipeLook.fixed and recipeLook.unitPrice == 1 and not writLook.fixed and writLook.unitPrice == 1,
            theme .. ' live AH undercut removes VENDOR badges even with vendor-only history')
        prices[2321], threadHistory = 200, 1
        recipeLook = findMover(ns.RecipeStats.BuildQuickLook(row, opts, now), 2321)
        writLook = findMover(ns.RecipeStats.BuildWritQuickLook(writ, opts, now), 2321)
        check(recipeLook.fixed and recipeLook.unitPrice == 100 and writLook.fixed and writLook.unitPrice == 100,
            theme .. ' current vendor selection restores VENDOR badges despite past AH undercuts')
        threadToday = 200
        local frame = provider.OpenQuickLook(writ, true, nil, { kind = 'writ' })
        local threadWidgets
        for i, mover in ipairs(frame.data.movers) do
            if mover.itemID == 2321 then
                if i > #frame.movers and frame.SetMoverScroll then
                    frame.SetMoverScroll(i - #frame.movers)
                end
                threadWidgets = frame.movers[i - (frame.moverOffset or 0)]
                break
            end
        end
        check(threadWidgets and threadWidgets.fixed:IsShown()
            and threadWidgets.impact:GetText():gsub('|c%x%x%x%x%x%x%x%x', ''):gsub('|r', '') == '+99c',
            theme .. ' Fine Thread keeps VENDOR and displays its 99c weekly impact')
        provider.CloseQuickLook()
        interiorThread = { [2] = 1, [5] = 100 }
        local interiorRecipe = ns.RecipeStats.BuildQuickLook(row, opts, now)
        local interiorWrit = ns.RecipeStats.BuildWritQuickLook(writ, opts, now)
        check(interiorRecipe.cost.days == 7 and interiorRecipe.cost.values[1] == 400
            and interiorWrit.cost.days == 7 and interiorWrit.cost.values[7] == 400,
            theme .. ' missing Fine Thread observations still use the 100c vendor quote in both cost curves')
        check(findMover(interiorRecipe, 2321).impact == 99 and findMover(interiorWrit, 2321).impact == 99,
            theme .. ' both Fine Thread movers measure 99c from the two interior observations')
        frame = provider.OpenQuickLook(writ, true, nil, { kind = 'writ' })
        threadWidgets = nil
        for i, mover in ipairs(frame.data.movers) do
            if mover.itemID == 2321 then
                if i > #frame.movers and frame.SetMoverScroll then
                    frame.SetMoverScroll(i - #frame.movers)
                end
                threadWidgets = frame.movers[i - (frame.moverOffset or 0)]
                break
            end
        end
        check(threadWidgets and threadWidgets.fixed:IsShown()
            and threadWidgets.impact:GetText():gsub('|c%x%x%x%x%x%x%x%x', ''):gsub('|r', '') == '+99c',
            theme .. ' Fine Thread keeps VENDOR with +99c impact')
        provider.CloseQuickLook()
        interiorThread = nil
        threadToday = nil
        threadHistory = nil
        prices[2321], prices[4305], prices[7048] = 200, 150, 1
        opts.writMode, opts.subCraftOverrides = 'cheapest', { [7048] = 'craft' }
        local function checkChoice(expectedMode, expectedCost, label)
            local live
            for _, candidate in ipairs(ns.BuildWritRows(opts)) do
                if candidate.writID == 264049 then live = candidate; break end
            end
            local look = ns.RecipeStats.BuildWritQuickLook(assert(live), opts, now)
            check(live.mode == expectedMode and look.meta.mode == (expectedMode == 'Buy' and 'Buy AH' or 'Craft')
                and look.cost.values[7] == expectedCost
                and live.grossTotal == live.writPrice + expectedCost,
                theme .. ' Writ 264049 live row, caption and chart agree: ' .. label)
        end
        checkChoice('Craft', 500, 'Craft override beats cheaper 1c AH')
        opts.writMode = 'buy'
        checkChoice('Buy', 1, 'explicit Buy mode precedes Craft override')
        opts.writMode, opts.subCraftOverrides[7048] = 'craft', 'buy'
        checkChoice('Craft', 500, 'explicit Craft mode precedes Buy override')
        opts.writMode, opts.subCraftOverrides[7048], prices[7048] = 'cheapest', 'buy', 900
        checkChoice('Buy', 900, 'Buy override beats cheaper Craft')
        prices[7048] = nil
        checkChoice('Craft', 500, 'missing override buy price falls back to Craft')
        opts.subCraftOverrides[7048], prices[7048], prices[4305] = 'craft', 1, nil
        checkChoice('Buy', 1, 'missing override craft inputs fall back to Buy')
        prices[2321], prices[4305], prices[7048] = 1, 100, 900
    end
    ns.GetItemMarketPrice, ns.MarketScan.GetItemTrend7d = oldMarket, oldTrend
    ns.Theme.SetMode(oldTheme, true)
end

-- Forged Delivery uses the same Quick Look and cart interactions as the other turn-ins.
do
    local db, ui, stats = MerchantMasterDB, app.ui, ns.RecipeStats
    local saved = {}
    for key, value in pairs(db) do saved[key] = value end
    local priorTab, priorShown, priorSearch = app.activeTab, app.panel:IsShown(), ui.searchBox:GetText()
    local priorRows, addItem = app.quickLookRows, app.addQuickLookItem
    local priorRepTab, solveRep = app.lastSubTab.reputation, ns.SolveRepShoppingList
    local economy, now, crateID = 'Normal-Horde', time(), 248683
    local day = math.floor(now / 86400)
    local prices, daily, snapshots = { _scannedAt = now }, {}, {}
    for id, price in pairs({ [crateID] = 400, [248682] = 250, [2447] = 10 }) do
        prices[id], daily[id] = { price = price, qty = 15, at = now }, {}
        for i = 1, 7 do
            daily[id][i] = { d = day - 7 + i, lastP = price + i - 7, lastQ = 22 - i, at = now - (7 - i) * 86400 }
        end
        snapshots[id] = { now - 3600, price - 1, 16, now, price, 15 }
    end
    local labels = { 'COST / REP (SELF-FUNDED)', 'EMPTY CRATE (AH)', '15X FAVOR SOURCING', 'QUEST REFUNDS', 'AH LISTED', 'DEMAND' }
    local view, initRow, priorInlineSearch
    local ok, failure = pcall(function()
        db.economy, db.priceSource, db.crateMode = economy, 'live_ah', 'buy'
        db.ahPrices, db.ahDaily, db.ahSnapshots = { [economy] = prices }, { [economy] = daily }, { [economy] = snapshots }
        db.forgedTurnInQueue, db.shoppingList, db.rewards = {}, {}, {}
        db.forgedMode, db.forgedTierFilter, db.forgedHumanDiplomacy = 'self_funded', 'all', false
        db.quickLookWindow, db.priceDisplayMode = '7d', 'compact'
        app.quickLookRows = {}
        ns.InvalidatePriceCache()

        local function metricValue(metric)
            return metric.liveValue or metric.value
        end
        check(type(stats.BuildForgedQuickLook) == 'function' and type(stats.BuildQuickLook) == 'function',
            'Forged Quick Look has direct and shared builders')
        for _, mode in ipairs({ 'self_funded', 'banked' }) do
            local opts = { economy = economy, forgedMode = mode, humanDiplomacy = false, crateMode = 'buy', window = '7d' }
            local result, row = ns.BuildForgedDeliveryRows(opts), nil
            for _, candidate in ipairs(result.rows) do
                if candidate.crateID == crateID then row = candidate; break end
            end
            check(row and row.available, 'Forged Quick Look uses a priced empty crate')
            local banked = mode == 'banked'
            for _, build in ipairs({ stats.BuildForgedQuickLook, stats.BuildQuickLook }) do
                local model = build(row, opts, now)
                check(model and model.kind == 'forged' and #model.days == 7 and #model.movers > 0
                    and type(model.chartSeries) == 'table' and type(model.sourceInfo) == 'table' and type(model.meta) == 'table'
                    and model.title and model.badge and model.subtitle, mode .. ' has a Quick Look v2 model')
                local metrics = model.overviewRows
                check(model.meta.forgedMode == mode and metricValue(metrics[1]) == (banked and 6 or 18)
                    and metricValue(metrics[2]) == 400 and metricValue(metrics[3]) == (banked and 0 or 600)
                    and metricValue(metrics[4]) == (banked and 100 or 850), mode .. ' shows its cost per rep, crate quote, Favor cost, and refunds')
            end
        end

        ui.searchBox:SetText('')
        priorInlineSearch = ui.forgedSearchBox:GetText()
        ui.forgedSearchBox:SetText('')
        local tableWidget = ui.forgedTable
        view, initRow = tableWidget.scrollBox._view, tableWidget.scrollBox._view._initFn
        -- Hook row FontString creation before app.setTab('forged') renders forgedTable.
        view._initFn = function(frame, data)
            local createFontString = frame.CreateFontString
            frame.CreateFontString = function(self, ...)
                local fs = createFontString(self, ...)
                function fs:SetJustifyH(value) self.justifyH = value end
                return fs
            end
            initRow(frame, data)
            frame.CreateFontString = createFontString
        end
        app.panel:Show()
        app.setTab('forged')
        check(ui.forgedView and ui.forgedView:IsShown() and ui.forgedTable, 'Forged Delivery tab shows its table')
        local function visibleRow()
            for _, frame in ipairs(tableWidget.scrollBox._frames) do
                if frame.data and frame.data.crateID == crateID then return frame end
            end
            error('Forged Delivery table must render the priced Apprentice Ore crate', 2)
        end
        app.refresh()
        local row = visibleRow()
        local nameCell = row.cells[1]
        check(row.data.forged and row:GetScript('OnEnter') == nil, 'Forged rows leave tooltips to the empty crate name')
        for i = 2, #row.cells do
            check(row.cells[i]:GetScript('OnEnter') == nil, 'Forged non-name cell ' .. i .. ' has no tooltip')
        end
        GameTooltip:Hide()
        nameCell:GetScript('OnEnter')(nameCell)
        local forgedTip = plain(table.concat(GameTooltip._lines or {}, '\n'))
        check(GameTooltip:IsShown() and GameTooltip._lines[1] == 'Item:' .. crateID
            and forgedTip:find('Fill Cost', 1, true) ~= nil
            and forgedTip:find('Reputation', 1, true) ~= nil
            and forgedTip:find('Cost / Rep (inc. crate)', 1, true) ~= nil
            and forgedTip:find('Cost / Rep (ex. crate)', 1, true) ~= nil,
            'The empty crate name shows the matching item tooltip and compact crate breakdown on hover')
        nameCell:GetScript('OnLeave')(nameCell)
        check(not GameTooltip:IsShown(), 'Leaving the empty crate name hides its tooltip')

        db.crateTooltips = false
        GameTooltip:Hide()
        nameCell:GetScript('OnEnter')(nameCell)
        check(GameTooltip:IsShown() and #GameTooltip._lines == 1 and GameTooltip._lines[1] == 'Item:' .. crateID,
            'Disabling crateTooltips suppresses crate breakdown on forgedTable name hover')
        nameCell:GetScript('OnLeave')(nameCell)
        check(not GameTooltip:IsShown(), 'Leaving forgedTable name hides tooltip when crateTooltips is false')
        db.crateTooltips = true

        row:Click('LeftButton')
        local hud = provider.GetQuickLookFrame()
        check(hud and hud:IsShown() and hud.data.kind == 'forged' and hud.row.crateID == crateID,
            'Clicking a Forged row opens Quick Look for that empty crate')
        local feederMoverWidget
        for _, mw in ipairs(hud.movers or {}) do
            if mw:IsShown() and mw.spec and mw.spec.itemID == 248682 then
                feederMoverWidget = mw
                break
            end
        end
        check(feederMoverWidget ~= nil, 'Forged Quick Look mover row carries feeder crate itemID 248682')
        GameTooltip:Hide()
        feederMoverWidget:GetScript('OnEnter')(feederMoverWidget)
        local moverCrateTip = plain(table.concat(GameTooltip._lines or {}, '\n'))
        check(GameTooltip:IsShown() and GameTooltip._lines[1] == 'Item:248682'
            and moverCrateTip:find('Fill Cost', 1, true) ~= nil
            and moverCrateTip:find('Cost / Rep', 1, true) ~= nil,
            'Hovering a Quick Look crate mover row shows item tooltip and compact crate breakdown')
        feederMoverWidget:GetScript('OnLeave')(feederMoverWidget)
        check(not GameTooltip:IsShown(), 'Leaving Quick Look mover row hides tooltip cleanly')
        feederMoverWidget.expandBtn:Click('LeftButton')
        check(hud.expandChart:IsShown(), 'Clicking a Quick Look mover expandBtn expands its chart')
        feederMoverWidget.expandBtn:Click('LeftButton')
        check(not hud.expandChart:IsShown(), 'Clicking the Quick Look mover expandBtn again collapses its chart')
        for i, label in ipairs(labels) do
            check(hud.overviewRows[i]:IsShown() and plain(hud.overviewRows[i].name:GetText()):upper() == label,
                'Forged Quick Look displays ' .. label)
        end
        local crateMetric = hud.overviewRows[2]
        check(not hud.expandChart:IsShown(), 'Forged Quick Look opens with its chart collapsed')
        crateMetric.expandBtn:Click('LeftButton')
        check(hud.expandChart:IsShown(), 'Clicking the crate expandBtn expands its inline chart')
        for _, window in ipairs({ { '24h', hud.win24Btn }, { '7d', hud.win7dBtn } }) do
            window[2]:Click('LeftButton')
            check(db.quickLookWindow == window[1] and hud.data.window == window[1] and hud.expandChart:IsShown(),
                'Forged inline chart switches to ' .. window[1])
        end
        crateMetric.expandBtn:Click('LeftButton')
        check(not hud.expandChart:IsShown(), 'Clicking the same expandBtn collapses the chart')

        local priceKeys = { emptyPrice = true, costPerRep = true, netCost = true, favorCost = true, totalRefund = true }
        for mode, expected in pairs({ compact = '4s 00c', no_copper = '4s', full_fixed = '00g 04s 00c' }) do
            db.priceDisplayMode = mode
            app.refresh()
            provider.RefreshQuickLook()
            row = visibleRow()
            local emptyPriceCell, priceCount = nil, 0
            for i, column in ipairs(tableWidget.columns) do
                if priceKeys[column.key] then
                    local fs = row.cells[i].fs or row.cells[i]
                    check(fs.justifyH == 'RIGHT', 'Forged ' .. column.key .. ' is right aligned in ' .. mode)
                    priceCount = priceCount + 1
                    if column.key == 'emptyPrice' then emptyPriceCell = fs end
                end
            end
            check(priceCount == 5 and emptyPriceCell and plain(emptyPriceCell:GetText()) == expected
                and plain(crateMetric.price:GetText()) == expected,
                'The Forged table and Quick Look format the same crate price in ' .. mode)
            for i = 1, 4 do
                check(hud.overviewRows[i].price.justifyH == 'RIGHT', labels[i] .. ' is right aligned in ' .. mode)
            end
        end
        local function clickAgain(target)
            target.mouseOver = true
            hud:GetScript('OnEvent')(hud, 'GLOBAL_MOUSE_DOWN', 'LeftButton')
            target.mouseOver = nil
            check(hud:IsShown(), 'Mouse-down over the selected crate leaves Quick Look open for its click handler')
            target:Click('LeftButton')
        end
        clickAgain(row)
        check(not hud:IsShown(), 'Clicking the same Forged row again closes Quick Look')
        nameCell = row.cells[1]
        nameCell:Click('LeftButton')
        check(hud:IsShown() and hud.data.kind == 'forged', 'Clicking the empty crate name opens Forged Quick Look')
        clickAgain(nameCell)
        check(not hud:IsShown(), 'Clicking the same empty crate name again closes Quick Look')

        local queuedKind, queuedID
        app.addQuickLookItem = function(kind, selected)
            queuedKind, queuedID = kind, selected.crateID
            return addItem(kind, selected)
        end
        nameCell:Click('LeftButton')
        check(hud.addButton:IsShown() and hud.addButton:GetText() == '+ Add to Cart', 'Forged Quick Look offers Add to Cart')
        hud.addButton:Click('LeftButton')
        local queue = db.forgedTurnInQueue
        check(queuedKind == 'forged' and queuedID == crateID and #queue == 1
            and queue[1].crateID == crateID and queue[1].count == 1,
            'Add to Cart passes the Forged row and queues one turn-in')

        db.forgedMode, db.forgedTierFilter = 'banked', 'Journeyman'
        ui.searchBox:SetText('Apprentice Ore')
        ui.forgedSearchBox:SetText('Apprentice Ore')
        app.refresh()
        ui.forgedResetBtn:Click('LeftButton')
        check(db.forgedMode == 'self_funded' and db.forgedTierFilter == 'all'
            and ui.searchBox:GetText() == '' and ui.forgedSearchBox:GetText() == '',
            'Reset Filters restores Self-Funded mode, all tiers, and an empty search')

        local solvedMode
        ns.SolveRepShoppingList = function(opts)
            solvedMode = opts.repSourceMode
            return solveRep(opts)
        end
        db.calcRepTarget = 5
        app.setTab('calc_rep')
        local source = ui.repSourceSeg
        check(source.frame:IsShown(), 'The Rep Calculator shows its Source Mode control')
        for _, mode in ipairs({ 'forged_only', 'writs_only', 'hybrid' }) do
            source.buttons[mode]:Click('LeftButton')
            check(db.repSourceMode == mode and solvedMode == mode, 'Source Mode passes ' .. mode .. ' to the reputation solver')
        end
    end)
    if view then view._initFn = initRow end
    app.addQuickLookItem, app.quickLookRows = addItem, priorRows
    ns.SolveRepShoppingList = solveRep
    provider.CloseQuickLook()
    GameTooltip:Hide()
    for key in pairs(db) do db[key] = saved[key] end
    for key, value in pairs(saved) do db[key] = value end
    ns.InvalidatePriceCache()
    ui.searchBox:SetText(priorSearch)
    if priorInlineSearch then ui.forgedSearchBox:SetText(priorInlineSearch) end
    app.setTab(priorTab)
    app.lastSubTab.reputation = priorRepTab
    db.activeTab = saved.activeTab
    if app.panel:IsShown() ~= priorShown then app.panel:SetShown(priorShown) end
    if not ok then error(failure, 0) end
end

do
    local ui, db = app.ui, MerchantMasterDB
    local savedChars, savedActive = db.chars, ns.activeChar
    local savedKnown, savedUnlock, savedAll = db.knownRecipesOnly, db.unlockFilter, db.craftableAllChars
    local savedTab, savedSkin = app.activeTab, ns.Theme.GetSkin()
    ns.Theme.SetSkin('standard', true)
    local ok, err = pcall(function()
        local bankChar = { name='BankerUI', realm='Forever', faction='Horde', economy=ns.CurrentEconomyInfo().effectiveKey,
            knownSpells={}, knownOutputs={}, knownNames={}, scannedProfs={}, cooldowns={}, cooldownGroups={}, writCooldowns={} }
        local alchChar = { name='AlchUI', realm='Forever', faction='Horde', economy=ns.CurrentEconomyInfo().effectiveKey,
            profs={ alchemy=300 }, knownSpells={ [11449]=true }, knownOutputs={}, knownNames={}, scannedProfs={ alchemy=true },
            cooldowns={}, cooldownGroups={}, writCooldowns={} }
        db.chars = { ['Normal-Horde-Forever-BankerUI']=bankChar, ['Normal-Horde-Forever-AlchUI']=alchChar }
        ns.activeChar = bankChar
        app.setTab('recipes')
        db.knownRecipesOnly, db.unlockFilter, db.craftableAllChars = false, 'all', false
        app.refresh()
        check(ui.scopeSeg == nil and ui.charScopeSeg == nil, 'scopeSeg and charScopeSeg widgets are removed cleanly')
        db.knownRecipesOnly, db.unlockFilter = true, 'known'
        app.setCraftableAllChars(false)
        check(db.knownRecipesOnly == true and not db.craftableAllChars,
            'Enabling knownRecipesOnly via Filters/DB defaults craftableAllChars to This Char')
        app.setCraftableAllChars(true)
        check(db.craftableAllChars == true and ui.knownAllCharsCheck:GetChecked(),
            'Enabling All Chars updates SavedVariables and syncs sidebar All Chars checkbox')
        local allCtx = app.buildSuperListContext()
        check(allCtx.craftableAllChars == true and allCtx.statsContext.craftableAllChars == true,
            'SuperList and RecipeStats contexts propagate craftableAllChars=true')
        local countAll, altRow = 0, nil
        for _, entry in ipairs(ns.RecipeStats.GetCatalog()) do
            local r = ns.RecipeStats.Get(entry.recipe, allCtx.statsContext)
            if r.known then
                countAll = countAll + 1
                if not altRow and r.craftAbility and r.craftAbility.knownOnActive == false then
                    altRow = r
                end
            end
        end
        check(altRow ~= nil, 'Found an alt-learned recipe row for cell and tooltip attribution check')
        box._view._initFn(pool[1], altRow)
        check(pool[1].cells[2].fs:GetText() == 'Alt', 'Alt-known recipe displays Alt in SuperList Known cell')
        local altNameCell = pool[1].cellGroup.cellsByKey.name
        altNameCell:GetScript('OnEnter')(altNameCell)
        local altTip = table.concat(GameTooltip._lines or {}, ' ')
        check(altTip:find('Yes (AlchUI)', 1, true) ~= nil, 'Alt-known row tooltip identifies AlchUI in Recipe learned')
        GameTooltip:Hide()
        app.setCraftableAllChars(false)
        local selfCtx = app.buildSuperListContext()
        local countSelf, countProfSelf = 0, 0
        for _, entry in ipairs(ns.RecipeStats.GetCatalog()) do
            local r = ns.RecipeStats.Get(entry.recipe, selfCtx.statsContext)
            if r.known then
                countSelf = countSelf + 1
                if not entry.recipe.anyChar then countProfSelf = countProfSelf + 1 end
            end
        end
        check(countAll > countSelf and countSelf == 14 and countProfSelf == 0,
            string.format('Switching This Char -> All Chars changes SuperList known count (%d -> %d)', countSelf, countAll))
        db.knownRecipesOnly, db.unlockFilter = false, 'all'
        app.refresh()
        check(db.knownRecipesOnly == false and db.unlockFilter == 'all', 'Returning to All restores unlockFilter cleanly')
    end)
    db.chars, ns.activeChar = savedChars, savedActive
    db.knownRecipesOnly, db.unlockFilter, db.craftableAllChars = savedKnown, savedUnlock, savedAll
    if app.invalidateCraftableScope then app.invalidateCraftableScope() end
    app.setTab(savedTab)
    ns.Theme.SetSkin(savedSkin, true)
    if not ok then error(err, 0) end
end

-- QuickLook non-crate reagent mover hover & OnHide cleanup.
do
    local savedTab, savedShown = app.activeTab, app.panel:IsShown()
    local ok, err = pcall(function()
        app.panel:Show()
        app.setTab('recipes')
        provider.Refresh(context); drain()
        local firstRow = pool[1]
        check(firstRow and firstRow.data, 'Recipes table renders first row for QuickLook mover hover check')
        firstRow:Click('LeftButton')
        local hud = provider.GetQuickLookFrame()
        check(hud and hud:IsShown(), 'Clicking recipe row opens QuickLook')
        local reagentMover
        for _, mw in ipairs(hud.movers or {}) do
            if mw:IsShown() and mw.spec and tonumber(mw.spec.itemID) and mw.spec.itemID > 0
                and not ns.CRATE_BY_ID[mw.spec.itemID] and not ns.SEALED_CRATE_BY_ID[mw.spec.itemID] then
                reagentMover = mw
                break
            end
        end
        check(reagentMover ~= nil, 'Recipe QuickLook exposes a non-crate mover row with itemID')
        GameTooltip:Hide()
        reagentMover:GetScript('OnEnter')(reagentMover)
        local expectedID = tonumber(reagentMover.spec.itemID)
        check(GameTooltip:IsShown() and #GameTooltip._lines == 1 and GameTooltip._lines[1] == 'Item:' .. expectedID,
            'Hovering non-crate QuickLook mover shows item tooltip without crate lines')
        hud:Hide()
        check(not GameTooltip:IsShown(), 'Hiding QuickLook cleans up active mover tooltip')
    end)
    provider.CloseQuickLook()
    GameTooltip:Hide()
    app.setTab(savedTab)
    if app.panel:IsShown() ~= savedShown then app.panel:SetShown(savedShown) end
    if not ok then error(err, 0) end
end

-- Ancestor view hide/show must not leave visible ScrollBox rows with nil data (dead hover/click/stepper).
do
    local savedTab, savedShown = app.activeTab, app.panel:IsShown()
    local savedFullUpdate = box.FullUpdate
    local ok, err = pcall(function()
        app.panel:Show()
        app.setTab('recipes')
        provider.Refresh(context); drain()
        check(pool[1] and pool[1].data and pool[5] and pool[5].data,
            'SuperList renders rows 1 and 5 before ancestor hide')
        -- Simulate real WoW: hiding recipesView fires OnHide on visible child rows while r:IsShown() stays true.
        local recipesView = app.ui.recipesView
        recipesView:Hide()
        for i = 1, #pool do
            if pool[i]:IsShown() then
                local onHide = pool[i]:GetScript('OnHide')
                if onHide then onHide(pool[i]) end
            end
        end
        check(pool[5].data ~= nil and pool[5].cellGroup.data ~= nil,
            'Ancestor view hide keeps active row data intact when row itself remains shown')
        -- Simulate real WoW ScrollBox where FullUpdate() does NOT re-invoke ElementInitializer on acquired frames.
        box.FullUpdate = function() end
        recipesView:Show()
        -- Even before any async refresh completes, row 5 must immediately support hover, click QuickLook, and Shift stepper.
        GameTooltip:Hide()
        local nameCell = pool[5].cellGroup.cellsByKey.name
        nameCell:GetScript('OnEnter')(nameCell)
        check(GameTooltip:IsShown(), 'Row 5 hover tooltip works immediately after view re-show')
        GameTooltip:Hide()
        pool[5]:Click('LeftButton')
        local hud = provider.GetQuickLookFrame()
        check(hud and hud:IsShown(), 'Row 5 left-click opens QuickLook immediately after view re-show')
        provider.CloseQuickLook()
        provider.SetShiftMode(true)
        check(pool[5].shiftStepper and pool[5].shiftStepper:IsShown(),
            'Row 5 Shift Quick-Add stepper shows immediately after view re-show')
        provider.SetShiftMode(false)
        -- Belt-and-suspenders: if a shown row somehow loses r.data, OnShow rebinds via GetElementData even when FullUpdate is a no-op.
        local expectedRow5 = pool[5].data
        pool[5].GetElementData = function() return expectedRow5 end
        pool[5].data = nil
        pool[5].cellGroup.data = nil
        recipesView:Hide()
        recipesView:Show()
        check(pool[5].data == expectedRow5 and pool[5].cellGroup.data == expectedRow5,
            'OnShow rebinds stale shown row via GetElementData even when FullUpdate is a no-op')
        pool[5].GetElementData = nil
    end)
    box.FullUpdate = savedFullUpdate
    provider.SetShiftMode(false)
    provider.CloseQuickLook()
    GameTooltip:Hide()
    app.setTab(savedTab)
    if app.panel:IsShown() ~= savedShown then app.panel:SetShown(savedShown) end
    if not ok then error(err, 0) end
end

-- Regression: 20-col tail reorder (float colSum collision) aligns All Recipes headers & cells without adding/removing a column.
do
    local savedTab, savedShown = app.activeTab, app.panel:IsShown()
    local savedCols = context.db.superListColumns
    local origBoxW = box.GetWidth
    local origHdrW = tbl.headerBar.GetWidth
    local origParentW = app.ui.mainArea and app.ui.mainArea.GetWidth
    local ok, err = pcall(function()
        box.GetWidth = function() return 1800 end
        tbl.headerBar.GetWidth = function() return 1800 end
        if app.ui.mainArea then app.ui.mainArea.GetWidth = function() return 1824 end end
        app.panel:Show()
        app.setTab('recipes')
        provider.ResetColumns()
        provider.Refresh(context); drain()
        context.db.superListColumns = {
            order = {
                'name','knownSort','cdSort','ownedOutputQty','listed','goodScore','buyCostCopper','craftCost',
                'unitAH','salesPerDay','turnoverPerDay','demandSort','profit','requiredSkill',
                'sourceLabel','sourceCost','repSort','bisSort','wowheadURL','skillupSort',
            },
            hidden = {},
        }
        provider.Refresh(context); drain()
        check(#tbl.columns == 20 and tbl.columns[20].key == 'skillupSort',
            'Saved 20-col reorder moves skillupSort to column 20 cleanly')
        check(tbl.columns[1].width > 128,
            'Reordered 20-col SuperList expands Name column rather than stalling on colSum collision')
        for i = 1, #tbl.columns do
            local hb = tbl.headerBtns[i]
            local _, _, _, hx = hb:GetPoint(1)
            check(hx == tbl.colX[i] and hb:GetWidth() == tbl.columns[i].width,
                'SuperList header ' .. i .. ' aligns with colX and width after reorder')
        end
        local checkedRow = false
        for _, r in ipairs(pool) do
            if r:IsShown() and r.cells then
                checkedRow = true
                for i = 1, #tbl.columns do
                    local cell = r.cells[i]
                    local _, _, _, cx = cell:GetPoint(1)
                    check(cx == tbl.colX[i] and cell:GetWidth() == tbl.columns[i].width,
                        'SuperList cell ' .. i .. ' aligns with header without toggling columns')
                end
            end
        end
        check(checkedRow, 'At least one visible SuperList row checked for header/cell alignment')
    end)
    box.GetWidth = origBoxW
    tbl.headerBar.GetWidth = origHdrW
    if app.ui.mainArea then app.ui.mainArea.GetWidth = origParentW end
    context.db.superListColumns = savedCols
    provider.ResetColumns()
    provider.Refresh(context); drain()
    app.setTab(savedTab)
    if app.panel:IsShown() ~= savedShown then app.panel:SetShown(savedShown) end
    if not ok then error(err, 0) end
end

-- Regression (Bug 1): redundant Refresh mid-present does not abort FilterSort, warm filter miss updates summary immediately, and away-tab changes refresh cleanly on return.
do
    local savedTab, savedShown = app.activeTab, app.panel:IsShown()
    local savedProf = MerchantMasterDB.profFilter
    local savedKnown = MerchantMasterDB.knownRecipesOnly
    local savedUnlock = MerchantMasterDB.unlockFilter
    local savedSearch = app.ui.searchBox and app.ui.searchBox:GetText() or ''
    local savedAfter = C_Timer.After
    local savedProfile = debugprofilestop
    local savedFilterSort = ns.SuperListModel.FilterSort
    local regSorts, fakeClock = 0, 0
    local function drainReg()
        local count = 0
        while #queued > 0 do
            table.remove(queued, 1)()
            count = count + 1
            assert(count < 10000, 'no runaway jobs in Bug 1 regression')
        end
        return count
    end
    C_Timer.After = function(_, fn) queued[#queued + 1] = fn end
    debugprofilestop = function() return fakeClock end
    ns.SuperListModel.FilterSort = function(...)
        regSorts = regSorts + 1
        fakeClock = fakeClock + 0.6
        return savedFilterSort(...)
    end
    local ok, err = pcall(function()
        MerchantMasterDB.profFilter = 'all'
        MerchantMasterDB.knownRecipesOnly = false
        MerchantMasterDB.unlockFilter = 'all'
        app.panel:Show()
        app.setTab('recipes')
        if app.ui.searchBox then app.ui.searchBox:SetText('') end
        drainReg()
        check(box._dp and #box._dp:GetCollection() == TOTAL_RECIPES, 'All Recipes baseline starts with full catalog')

        -- Search 'green lens' -> switch to dashboard -> clear search -> return to recipes:
        -- warm filter cache miss updates summary immediately and redundant app.refresh() mid-present does not abort FilterSort.
        app.ui.searchBox._text = 'green lens'
        app.ui.searchBox:GetScript('OnTextChanged')(app.ui.searchBox, false)
        drainReg()
        check(box._dp and #box._dp:GetCollection() == 1, 'Search narrows All Recipes to 1 row before navigation')

        app.setTab('dashboard')
        drainReg()
        app.ui.searchBox._mmClearBtn:GetScript('OnClick')(app.ui.searchBox._mmClearBtn)
        drainReg()
        local sortsBefore = regSorts
        app.setTab('recipes')
        check(regSorts == sortsBefore and box._dp and #box._dp:GetCollection() == TOTAL_RECIPES,
            'Returning to previously-visited empty search hits 8-entry LRU cache synchronously with 0 FilterSort calls')

        -- Switch to dashboard and apply a never-visited filter (true LRU miss) to test immediate feedback + redundant Refresh mid-present.
        app.setTab('dashboard')
        drainReg()
        app.ui.searchBox._text = 'potion'
        app.ui.searchBox:GetScript('OnTextChanged')(app.ui.searchBox, false)
        drainReg()
        local sortsMissBefore = regSorts
        app.setTab('recipes')
        check(app.ui.recipesView.summary:GetText() == 'Filtering recipes...',
            'Warm filter cache miss on return sets immediate Filtering recipes... feedback: got=' .. tostring(app.ui.recipesView.summary:GetText()))

        -- Run kickoff until FilterSort starts (while still mid-present), then fire a redundant app.refresh()
        local stepGuard = 0
        while #queued > 0 and regSorts == sortsMissBefore and stepGuard < 200 do
            stepGuard = stepGuard + 1
            table.remove(queued, 1)()
        end
        local sortsMid = regSorts
        local expectedBlocks = math.ceil(TOTAL_RECIPES / 96)
        check(sortsMid > sortsMissBefore and sortsMid < sortsMissBefore + expectedBlocks and #queued > 0,
            'present() FilterSort is actively mid-flight before redundant Refresh (mid=' .. tostring(sortsMid - sortsMissBefore) .. ', q=' .. tostring(#queued) .. ')')
        app.refresh()
        drainReg()
        local sortsUsed = regSorts - sortsMissBefore
        check(sortsUsed <= expectedBlocks + 2,
            'Redundant Refresh mid-present does not abort/restart FilterSort (blocks=' .. tostring(sortsUsed) .. ', expected<=' .. tostring(expectedBlocks + 2) .. ')')
        check(box._dp and #box._dp:GetCollection() > 0 and #box._dp:GetCollection() < TOTAL_RECIPES, 'All Recipes finishes with filtered potion rows after redundant Refresh')
        app.ui.searchBox._mmClearBtn:GetScript('OnClick')(app.ui.searchBox._mmClearBtn)
        drainReg()
        check(box._dp and #box._dp:GetCollection() == TOTAL_RECIPES, 'All Recipes restores full catalog cleanly after clearing search')

        -- Away-tab sibling triggers: ownership (metaDirty), profFilter, knownRecipesOnly
        app.setTab('dashboard'); drainReg()
        app.invalidateRecipeStats('ownership')
        MerchantMasterDB.profFilter = 'alchemy'
        app.setTab('recipes'); drainReg()
        local alchRows = box._dp and box._dp:GetCollection() or {}
        check(#alchRows > 0 and #alchRows < TOTAL_RECIPES, 'Away-tab ownership + profFilter change updates All Recipes cleanly on return')
        for _, r in ipairs(alchRows) do
            check(r.prof == 'alchemy', 'Returned rows reflect away-tab profFilter=alchemy')
        end

        app.setTab('dashboard'); drainReg()
        MerchantMasterDB.profFilter = 'all'
        app.invalidateRecipeStats('items', { [10504] = true })
        app.setTab('recipes'); drainReg()
        check(box._dp and #box._dp:GetCollection() == TOTAL_RECIPES, 'Away-tab items invalidation + filter clear updates All Recipes cleanly on return')
    end)
    MerchantMasterDB.profFilter = savedProf
    MerchantMasterDB.knownRecipesOnly = savedKnown
    MerchantMasterDB.unlockFilter = savedUnlock
    if app.ui.searchBox then app.ui.searchBox:SetText(savedSearch) end
    app.setTab(savedTab)
    if app.panel:IsShown() ~= savedShown then app.panel:SetShown(savedShown) end
    drainReg()
    ns.SuperListModel.FilterSort = savedFilterSort
    debugprofilestop = savedProfile
    C_Timer.After = savedAfter
    if not ok then error(err, 0) end
end

-- Regression: All Recipes Y/G/Gr skill-up column renders numeric thresholds (not n/a) and tooltip exposes Skill-Up (Y / G / Gr).
do
    local savedTab, savedShown = app.activeTab, app.panel:IsShown()
    local savedProf = MerchantMasterDB.profFilter
    local savedSearch = app.ui.searchBox and app.ui.searchBox:GetText() or ''
    local savedCols = context.db.superListColumns
    local skillupColIdx
    for idx, col in ipairs(tbl.columns or {}) do
        if col.key == 'skillupSort' then skillupColIdx = idx; break end
    end
    check(skillupColIdx ~= nil, 'skillupSort (Y/G/Gr) column exists in All Recipes')
    MerchantMasterDB.profFilter = 'engineering'
    if app.ui.searchBox then app.ui.searchBox:SetText('Green Lens') end
    app.panel:Show(); app.setTab('recipes'); drain()
    local foundTarget, formattedCell, foundTip
    for _, r in ipairs(pool) do
        if r:IsShown() and r.data and r.data.name == 'Green Lens' then
            foundTarget = r
            local sc = (r.cellGroup and r.cellGroup.cellsByKey and r.cellGroup.cellsByKey.skillupSort) or (r.cells and r.cells[skillupColIdx])
            formattedCell = sc and ((sc.fs and sc.fs:GetText()) or (sc.GetText and sc:GetText()))
            local nc = (r.cellGroup and r.cellGroup.cellsByKey and r.cellGroup.cellsByKey.name) or (r.cells and r.cells[1])
            if nc and nc.GetScript and nc:GetScript('OnEnter') then
                nc:GetScript('OnEnter')(nc)
                for _, line in ipairs(GameTooltip._lines or {}) do
                    local txt = type(line) == 'table' and line.left or line
                    if tostring(txt or ''):find('Skill%-Up %(Y / G / Gr%)') then
                        foundTip = type(line) == 'table' and line.right or txt
                    end
                end
            end
            break
        end
    end
    check(foundTarget ~= nil, 'Green Lens row rendered in All Recipes')
    check(type(foundTarget.data.skillYellow) == 'number' and type(foundTarget.data.skillGreen) == 'number' and type(foundTarget.data.skillGray) == 'number',
        'Green Lens row carries numeric skillYellow/skillGreen/skillGray')
    local plainCell = tostring(formattedCell or ''):gsub('|c%x%x%x%x%x%x%x%x', ''):gsub('|r', '')
    check(plainCell ~= '' and plainCell ~= 'n/a' and plainCell:match('^%d+/%d+/%d+$') ~= nil,
        'Y/G/Gr cell renders numeric Y/G/Gr instead of n/a (got=' .. tostring(plainCell) .. ')')
    check(type(foundTip) == 'string' and foundTip:gsub('|c%x%x%x%x%x%x%x%x', ''):gsub('|r', ''):match('%d+%s*/%s*%d+%s*/%s*%d+') ~= nil,
        'Row tooltip displays Skill-Up (Y / G / Gr) thresholds')
    MerchantMasterDB.profFilter = savedProf
    if app.ui.searchBox then app.ui.searchBox:SetText(savedSearch) end
    context.db.superListColumns = savedCols
    app.setTab(savedTab)
    if app.panel:IsShown() ~= savedShown then app.panel:SetShown(savedShown) end
    drain()
end

-- Scoped Quick Refresh icon-only button in Quick Look HUD (scopeKey = 'quicklook')
do
    local origStart = ns.MarketScan and ns.MarketScan.StartScopedQuickRefresh
    local origCancel = ns.MarketScan and ns.MarketScan.CancelQuickRefresh
    local origGetState = ns.MarketScan and ns.MarketScan.GetQuickRefreshState
    local origVendor = ns.VENDOR_REAGENTS
    local origDE = ns.GetItemDEBreakdown
    local origAHShown = AuctionHouseFrame and AuctionHouseFrame:IsShown()

    local startCalls, cancelCalls, mockState = {}, {}, nil
    ns.MarketScan = ns.MarketScan or {}
    ns.MarketScan.StartScopedQuickRefresh = function(ids, opts)
        startCalls[#startCalls + 1] = { ids = ids, opts = opts }
        mockState = { active = true, scopeKey = opts and opts.scopeKey, done = 1, total = #(ids or {}), label = opts and opts.label }
        return true, 'started'
    end
    ns.MarketScan.CancelQuickRefresh = function(scopeKey)
        cancelCalls[#cancelCalls + 1] = scopeKey
        mockState = nil
        return true
    end
    ns.MarketScan.GetQuickRefreshState = function(scopeKey)
        if mockState and mockState.scopeKey == scopeKey then return mockState end
        return nil
    end

    local vendorReagID = 880001
    local ahReag1, ahReag2, outID, scrollID, deMatID = 880002, 880003, 880004, 880005, 880006
    ns.VENDOR_REAGENTS = setmetatable({ [vendorReagID] = 500 }, { __index = origVendor or {} })
    ns.GetItemDEBreakdown = function(id)
        if id == outID then
            return { outcomes = { { matID = deMatID, matRate = 1.0, minAmount = 1, maxAmount = 2 } } }
        end
        return origDE and origDE(id) or nil
    end

    local testRecipe = {
        spellID = 880901,
        name = 'Quick Refresh Test Flask',
        prof = 'alchemy',
        skill = 300,
        outputItemID = outID,
        recipeItemID = scrollID,
        numMade = 1,
        reagents = {
            { itemID = ahReag1, qty = 2 },
            { itemID = ahReag2, qty = 1 },
            { itemID = ahReag1, qty = 1 }, -- duplicate
            { itemID = vendorReagID, qty = 1 }, -- pure vendor, must skip
        },
    }
    local testRow = {
        key = 'qr_test_recipe',
        name = 'Quick Refresh Test Flask',
        prof = 'alchemy',
        skill = 300,
        outputItemID = outID,
        recipe = testRecipe,
        deEligible = true,
        deOutcomes = { { itemID = deMatID } },
    }

    if AuctionHouseFrame then AuctionHouseFrame:Hide() end
    local hud = provider.OpenQuickLook(testRow, true, nil, { kind = 'recipe' })
    check(hud ~= nil and hud:IsShown(), 'Quick Look opens for Scoped Quick Refresh checks')

    local rb = hud.refreshButton
    check(rb ~= nil and rb:IsShown(), 'hud.refreshButton exists and is visible')
    check(rb:GetWidth() == 25 and rb:GetHeight() == 25, 'hud.refreshButton is 25x25')
    check((rb.fs and rb.fs:GetText() or '') == '', 'hud.refreshButton is icon-only (no text label)')
    check(rb._mmIcon ~= nil and tostring(rb._mmIcon._texture or ''):find('icon_refresh', 1, true) ~= nil,
        'hud.refreshButton uses T.ASSETS.icon_refresh')

    -- Zero header overlap check across title, favButton, refreshButton, windowControl, closeButton
    local favX = hud.favButton._points[1][4]
    local refX = rb._points[1][4]
    local winCtrl = hud.win24Btn:GetParent()
    local winX = winCtrl._points[1][4]
    local closeX = hud.closeButton._points[1][4]
    check(hud.title._points[1][4] + hud.title:GetWidth() < favX
        and favX + hud.favButton:GetWidth() < refX
        and refX + rb:GetWidth() < winX
        and winX + winCtrl:GetWidth() < closeX
        and closeX + hud.closeButton:GetWidth() <= hud:GetWidth(),
        string.format('Quick Look header controls have zero overlap (fav=%d ref=%d win=%d close=%d)', favX, refX, winX, closeX))

    -- Scope collection check: target + AH reagents + DE outcomes + tradeable scroll; deduped; vendor skipped
    local ids = hud.CollectQuickRefreshItems()
    local idSet = {}
    for _, id in ipairs(ids) do idSet[id] = (idSet[id] or 0) + 1 end
    check(idSet[outID] == 1 and idSet[ahReag1] == 1 and idSet[ahReag2] == 1
        and idSet[deMatID] == 1 and idSet[scrollID] == 1 and idSet[vendorReagID] == nil and #ids == 5,
        'Quick Look CollectQuickRefreshItems collects output+reagents+DE+scroll deduped & skips pure vendor (count=' .. tostring(#ids) .. ')')

    -- Non-tradeable / favor-locked scroll must be excluded
    local favorRow = {
        key = 'qr_favor_recipe',
        name = 'Favor Locked Test',
        prof = 'alchemy',
        skill = 300,
        outputItemID = outID,
        sourceLabel = 'Merchant',
        craftAbility = { vendorFavorCost = 10 },
        recipe = testRecipe,
    }
    provider.OpenQuickLook(favorRow, true, nil, { kind = 'recipe' })
    local favorIds = hud.CollectQuickRefreshItems()
    local favorSet = {}
    for _, id in ipairs(favorIds) do favorSet[id] = true end
    check(favorSet[scrollID] == nil and favorSet[outID] == true and favorSet[ahReag1] == true,
        'Quick Look CollectQuickRefreshItems skips favor-locked recipe scroll')

    -- Re-open tradeable recipe for AH-closed vs AH-open + click/cancel/complete checks
    provider.OpenQuickLook(testRow, true, nil, { kind = 'recipe' })
    check(rb:IsShown() and rb._qrState == 'ah_closed' and (rb:GetAlpha() or 1) < 0.8,
        'Quick Look refreshButton stays visible but dimmed when AH is closed')
    rb:GetScript('OnEnter')(rb)
    local closedTip = table.concat(GameTooltip._lines or {}, '\n')
    check(closedTip:find('Quick Refresh (5 items)', 1, true) ~= nil
        and closedTip:find('reagents, and DE outputs', 1, true) ~= nil
        and closedTip:find('Open the Auction House to scan these items.', 1, true) ~= nil,
        'AH-closed hover tooltip shows item count, scope (reagents + DE), and AH prompt (got: ' .. closedTip .. ')')
    rb:Click('LeftButton')
    check(#startCalls == 0 and hud.banner:IsShown(),
        'Clicking Quick Look refreshButton while AH closed is safe, does not scan, and shows banner')

    -- Classic AH (AuctionFrame shown without C_AuctionHouse): matches MarketScan.IsAHOpen() readiness
    local origCAH = _G.C_AuctionHouse
    local origAF = _G.AuctionFrame
    _G.C_AuctionHouse = nil
    _G.AuctionFrame = { IsShown = function() return true end }
    hud.SyncRefreshButton()
    check(rb._qrState == 'ah_closed' and rb._qrAHOpen == false,
        'Classic AuctionFrame without C_AuctionHouse stays dimmed (ah_closed) matching engine readiness')
    rb:Click('LeftButton')
    check(#startCalls == 0 and hud.banner:IsShown()
        and tostring(hud.bannerText:GetText() or ''):find('modern Auction House', 1, true) ~= nil,
        'Clicking Quick Look refreshButton on Classic AH without C_AuctionHouse shows modern-AH banner')
    _G.C_AuctionHouse = origCAH
    _G.AuctionFrame = origAF

    -- AH open: tooltip, start, scanning progress, cancel, and onComplete refresh
    if AuctionHouseFrame then AuctionHouseFrame:Show() end
    hud.SyncRefreshButton()
    check(rb._qrState == 'ready' and (rb:GetAlpha() or 0) == 1,
        'Quick Look refreshButton brightens to ready when AH opens')
    rb:GetScript('OnEnter')(rb)
    local openTip = table.concat(GameTooltip._lines or {}, '\n')
    check(openTip:find('Quick Refresh (5 items)', 1, true) ~= nil
        and openTip:find('Scans live AH prices for target, reagents, and DE outputs (5 items).', 1, true) ~= nil,
        'AH-open hover tooltip explains Quick Look scope (reagents + DE) and item count (got: ' .. openTip .. ')')

    -- Empty scope click while AH open shows clear banner notice instead of silent no-op
    local emptyRec = { spellID = 880909, name = 'Pure Vendor Test', prof = 'alchemy', skill = 1, outputItemID = vendorReagID, numMade = 1, reagents = { { itemID = vendorReagID, qty = 1 } } }
    local emptyRow = { key = 'qr_empty_vendor', name = 'Pure Vendor Test', prof = 'alchemy', skill = 1, outputItemID = vendorReagID, recipe = emptyRec }
    provider.OpenQuickLook(emptyRow, true, nil, { kind = 'recipe' })
    hud.banner:Hide()
    check(rb._qrState == 'empty', 'Quick Look refreshButton enters empty state when 0 scannable items')
    rb:Click('LeftButton')
    check(#startCalls == 0 and hud.banner:IsShown()
        and tostring(hud.bannerText:GetText() or ''):find('No AH-scannable items', 1, true) ~= nil,
        'Clicking Quick Look refreshButton when empty shows clear banner notice')
    provider.OpenQuickLook(testRow, true, nil, { kind = 'recipe' })
    hud.SyncRefreshButton()

    rb:Click('LeftButton')
    check(#startCalls == 1 and startCalls[1].opts.scopeKey == 'quicklook'
        and startCalls[1].opts.label == 'Quick Look' and #startCalls[1].ids == 5,
        'Clicking Quick Look refreshButton starts scoped quick refresh with scopeKey="quicklook"')
    check(rb._qrState == 'scanning', 'Quick Look refreshButton enters scanning state while active')
    mockState.done = 2
    rb:GetScript('OnEnter')(rb)
    local scanTip = table.concat(GameTooltip._lines or {}, '\n')
    check(scanTip:find('Scanning 2/5... (click to cancel)', 1, true) ~= nil,
        'Scanning tooltip shows live progress and cancel hint (got: ' .. scanTip .. ')')

    -- Second click cancels cleanly
    rb:Click('LeftButton')
    check(#cancelCalls == 1 and cancelCalls[1] == 'quicklook' and rb._qrState == 'ready',
        'Clicking Quick Look refreshButton while scanning calls CancelQuickRefresh("quicklook")')

    -- Completion callback refreshes Quick Look immediately when visible
    local origRefreshQL = provider.RefreshQuickLook
    local qlRefreshed = 0
    provider.RefreshQuickLook = function()
        qlRefreshed = qlRefreshed + 1
        return origRefreshQL()
    end
    startCalls[1].opts.onComplete()
    provider.RefreshQuickLook = origRefreshQL
    check(qlRefreshed == 1, 'Quick Look onComplete refreshes Quick Look HUD immediately')

    -- Secret-value / secret-table AuctionHouseFrame regression (Bug #2a): never throws, never treats secret as open
    local origIsSecretVal, origIsSecretTbl = _G.issecretvalue, _G.issecrettable
    local origAHFrame = _G.AuctionHouseFrame
    local secretTbl = setmetatable({}, { __index = function() error('secret table indexed') end })
    _G.issecrettable = function(v) return v == secretTbl end
    _G.AuctionHouseFrame = secretTbl
    local okSecTbl = pcall(function()
        hud.SyncRefreshButton()
        rb:GetScript('OnEnter')(rb)
        rb:Click('LeftButton')
    end)
    check(okSecTbl and rb._qrState == 'ah_closed' and rb._qrAHOpen == false and #startCalls == 1,
        'Quick Look refreshButton handles secret-table AuctionHouseFrame without crashing or treating AH as open')

    local secretBool = {}
    _G.issecrettable = function() return false end
    _G.issecretvalue = function(v) return v == secretBool end
    _G.AuctionHouseFrame = { IsShown = function() return secretBool end }
    local okSecVal = pcall(function()
        hud.SyncRefreshButton()
        rb:GetScript('OnEnter')(rb)
        rb:Click('LeftButton')
    end)
    check(okSecVal and rb._qrState == 'ah_closed' and rb._qrAHOpen == false and #startCalls == 1,
        'Quick Look refreshButton handles secret IsShown() return without crashing or treating AH as open')

    _G.AuctionHouseFrame = origAHFrame
    _G.issecretvalue, _G.issecrettable = origIsSecretVal, origIsSecretTbl

    provider.CloseQuickLook()
    if AuctionHouseFrame then AuctionHouseFrame:SetShown(origAHShown == true) end
    ns.VENDOR_REAGENTS = origVendor
    ns.GetItemDEBreakdown = origDE
    ns.MarketScan.StartScopedQuickRefresh = origStart
    ns.MarketScan.CancelQuickRefresh = origCancel
    ns.MarketScan.GetQuickRefreshState = origGetState
end

-- Quick Look stable anchor on refresh/Reposition + row-body click disabled vs dedicated expandBtn
do
    local ownerBtn = CreateFrame('Button', nil, app.panel)
    ownerBtn:ClearAllPoints()
    ownerBtn:SetPoint('TOPLEFT', app.panel, 'TOPLEFT', 220, -240)
    ownerBtn:SetSize(280, 26)
    ownerBtn:Show()

    local stableRow = {
        key = 'item:250516',
        name = 'Green Lens',
        itemID = 250516,
        outputItemID = 250516,
        unitAH = 20245,
        qty = 4,
    }
    ownerBtn.data = stableRow

    local prevResolve = app.resolveQuickLookRow
    local prevBuild = ns.RecipeStats and ns.RecipeStats.BuildQuickLook
    app.resolveQuickLookRow = function(kind, prev)
        if kind == 'item' and prev and prev.itemID == 250516 then
            return stableRow
        end
        return prevResolve and prevResolve(kind, prev) or prev
    end
    ns.RecipeStats.BuildQuickLook = function(row, ctx)
        local vals = { 20100, 20200, 20245, 20300, 20400, 20500, 20600 }
        return {
            kind = 'item',
            title = 'Green Lens',
            badge = 'ITEM',
            subtitle = 'Quick Look Anchor Test',
            window = (ctx and ctx.window) or '7d',
            now = 1796050000,
            overviewRows = {
                { key = 'sell', name = 'Sell price', value = 20245, valueKind = 'money', series = { values = vals, last = 20600, change = 500, pct = 2.5 } },
            },
            movers = {},
        }
    end

    app.openQuickLook('item', stableRow, { owner = ownerBtn, toggle = false })
    local hud = assert(provider.GetQuickLookFrame(), 'Quick Look HUD must be open')
    check(hud:IsShown() and hud._points and hud._points[1], 'Quick Look opened with owner anchor')
    local x0, y0 = hud._points[1][4], hud._points[1][5]

    -- Simulate background table re-sort mutating ownerBtn.data to a different object before RefreshQuickLook / Reposition
    ownerBtn.data = { key = 'item:999999', itemID = 999999, name = 'Other Row' }
    provider.RefreshQuickLook()
    hud.Reposition()
    check(math.abs((hud._points[1][4] or 0) - x0) < 0.01 and math.abs((hud._points[1][5] or 0) - y0) < 0.01,
        string.format('Quick Look does not hop when owner.data mutates before RefreshQuickLook/Reposition (got %.2f,%.2f expected %.2f,%.2f)',
            hud._points[1][4] or -1, hud._points[1][5] or -1, x0, y0))

    -- Clicking row bar body does NOT expand/collapse chart; dedicated expandBtn at right end toggles chart and restores anchor
    local ovRow = hud.overviewRows[1]
    check(ovRow:GetScript('OnClick') == nil, 'Quick Look metric row body has no OnClick script')
    ovRow:Click('LeftButton')
    check(not hud.expandChart:IsShown(), 'Clicking Quick Look metric row body does not open expandChart')

    check(ovRow.expandBtn ~= nil and ovRow.expandBtn._expanded == false, 'Metric row exposes dedicated collapsed expandBtn')
    -- Position owner with realistic 1400x900 UIParent and 1100x700 panel bounds so collapsed fits below owner near bottom,
    -- while expanding (+expandChart) shifts Quick Look UPWARD and preserves identical width & scale.
    ownerBtn.data = stableRow
    local qParent = hud:GetParent() or app.panel
    local origPW, origPH = qParent.GetWidth, qParent.GetHeight
    local origUW, origUH = UIParent.GetWidth, UIParent.GetHeight
    UIParent.GetWidth = function() return 1400 end
    UIParent.GetHeight = function() return 900 end
    qParent.GetWidth = function() return 1100 end
    qParent.GetHeight = function() return 700 end
    local collapsedH = hud:GetHeight() or 216
    local ownerTopY = 900 - math.max(40, math.floor(700 - collapsedH - 52))
    ownerBtn.GetLeft = function() return 400 end
    ownerBtn.GetTop = function() return ownerTopY end
    provider.CloseQuickLook()
    app.openQuickLook('item', stableRow, { owner = ownerBtn, toggle = false })
    local lowX0, lowY0 = hud._points[1][4], hud._points[1][5]
    local lowScale0 = hud:GetScale()
    local lowEffW0 = (hud:GetWidth() or 0) * lowScale0
    ovRow.expandBtn:Click('LeftButton')
    check(hud.expandChart:IsShown() and ovRow.expandBtn._expanded == true, 'Clicking row.expandBtn expands chart and flips state')
    check(math.abs((hud:GetScale() or 0) - lowScale0) < 0.0001 and math.abs(((hud:GetWidth() or 0) * (hud:GetScale() or 0)) - lowEffW0) < 0.01,
        string.format('Expanding Quick Look keeps identical width & scale (collapsed=%.2f expanded=%.2f)',
            lowEffW0, (hud:GetWidth() or 0) * (hud:GetScale() or 0)))
    check((hud._points[1][5] or -9999) > lowY0,
        string.format('Expanding Quick Look near bottom moves frame upward instead of shrinking width (lowY0=%.2f now=%.2f)',
            lowY0 or -1, hud._points[1][5] or -1))
    -- Short parent height must ALSO preserve width & scale rather than shrinking horizontally to fit vertically
    qParent.GetHeight = function() return 280 end
    hud.Reposition(true)
    check(math.abs((hud:GetScale() or 0) - lowScale0) < 0.0001 and math.abs(((hud:GetWidth() or 0) * (hud:GetScale() or 0)) - lowEffW0) < 0.01,
        'Short parent height still preserves Quick Look width & scale on expand')
    qParent.GetHeight = function() return 700 end
    ovRow.expandBtn:GetScript('OnEnter')(ovRow.expandBtn)
    check(GameTooltip:IsShown(), 'Hovering row.expandBtn shows tooltip')
    ovRow.expandBtn:GetScript('OnLeave')(ovRow.expandBtn)
    ovRow.expandBtn:Click('LeftButton')
    check(not hud.expandChart:IsShown() and ovRow.expandBtn._expanded == false, 'Clicking row.expandBtn again collapses chart')
    check(math.abs((hud._points[1][4] or 0) - lowX0) < 0.01 and math.abs((hud._points[1][5] or 0) - lowY0) < 0.01,
        'Collapsing expandChart restores original Quick Look TOPLEFT position without drift')
    qParent.GetWidth, qParent.GetHeight = origPW, origPH
    UIParent.GetWidth, UIParent.GetHeight = origUW, origUH

    provider.CloseQuickLook()
    ownerBtn:Hide()
    app.resolveQuickLookRow = prevResolve
    if prevBuild then ns.RecipeStats.BuildQuickLook = prevBuild end
end

-- Option C Baron Quick Look skin art: jeweled chrome + mini crest + tufted velvet header + socket + panel_hdr ribbons + cta_bg
do
    local prevSkin = ns.Theme.GetSkin()
    ns.Theme.SetSkin('goblin', true)
    local baronRow = {
        key = 'baron_skin_recipe',
        name = 'Green Lens',
        prof = 'engineering',
        skill = 245,
        outputItemID = 250516,
        recipe = { outputItemID = 250516, spellID = 12345, reagents = {} },
    }
    local opened = provider.OpenQuickLook(baronRow, true, nil, { kind = 'recipe' })
    check(opened and opened:IsShown(), 'Quick Look opens cleanly in Goblin (Trade Baron) skin')
    local goblinPath = function(asset) return ns.Theme.GetSkinAsset('goblin', asset) end
    check(opened.warcraftChrome ~= nil and opened.warcraftChrome.frame:IsShown()
        and not opened.warcraftChrome.crest:IsShown(),
        'Goblin Quick Look shows compact jeweled chrome while hiding top crest ornament')
    check(opened.skinHdrTile:IsShown() and opened.skinHdrTile:GetTexture() == goblinPath('header_tile')
        and opened.skinHdrBg:IsShown() and opened.skinHdrBg:GetTexture() == goblinPath('header_bg'),
        'Goblin Quick Look renders tufted crimson header_tile + header_bg banner')
    check(opened.skinSurface:IsShown() and opened.skinSurface:GetTexture() == goblinPath('surface')
        and opened.outputSocket:IsShown() and opened.outputSocket:GetTexture() == goblinPath('socket'),
        'Goblin Quick Look renders felt surface and painted item socket')
    for _, sect in ipairs({ opened.overviewPanel, opened.moverPanel, opened.scrollPanel }) do
        check(sect.skinBg:IsShown() and sect.skinBg:GetTexture() == goblinPath('kpi_bg')
            and sect.skinHdrBar:IsShown() and sect.skinHdrBar:GetTexture() == goblinPath('panel_hdr'),
            'Goblin Quick Look section renders kpi_bg card and panel_hdr section bar')
    end
    check(opened.addButton.skinCta:IsShown() and opened.addButton.skinCta:GetTexture() == goblinPath('cta_bg'),
        'Goblin Quick Look renders painted crimson-gold cta_bg on + Add to Cart button')

    ns.Theme.SetSkin('standard', true)
    check(not opened.warcraftChrome.frame:IsShown() and not opened.skinHdrTile:IsShown()
        and not opened.outputSocket:IsShown() and not opened.addButton.skinCta:IsShown(),
        'Switching back to Standard hides all Warcraft Option C skin layers cleanly')
    for _, sect in ipairs({ opened.overviewPanel, opened.moverPanel, opened.scrollPanel }) do
        check(not sect.skinBg:IsShown() and not sect.skinHdrBar:IsShown(),
            'Switching back to Standard hides section kpi_bg and panel_hdr overlays cleanly')
    end
    provider.CloseQuickLook()
    ns.Theme.SetSkin(prevSkin, true)
end

-- Enchants first-class support: Enchants pill, Sellable='enchant', trainer fee fallback, Quick Look subtitle & Formula Search AH
do
    local rv = app.ui.recipesView
    check(rv and rv.profPills, 'All Recipes exposes profPills')
    local enchIdx, enchantsPill, enchPill, allPill
    for i, p in ipairs(rv.profPills) do
        if p.key == 'all' then allPill = p end
        if p.key == 'enchanting' then enchIdx = i; enchPill = p end
        if p.key == 'enchants' then enchantsPill = p end
    end
    check(enchIdx ~= nil and rv.profPills[enchIdx + 1] == enchantsPill and enchantsPill ~= nil,
        'Enchants pill sits directly after Ench on All Recipes')

    local savedTab, savedShown = app.activeTab, app.panel:IsShown()
    local prevProf = MerchantMasterDB.profFilter
    local prevSell = MerchantMasterDB.sellableFilter
    local prevDemand = MerchantMasterDB.demandFilter
    local prevCraft = MerchantMasterDB.craftableFilter
    local prevUnlock = MerchantMasterDB.unlockFilter
    local prevKnown = MerchantMasterDB.knownRecipesOnly
    local prevBis = MerchantMasterDB.bisOnly
    local prevSearch = MerchantMasterDB.search

    MerchantMasterDB.profFilter = 'all'
    MerchantMasterDB.sellableFilter = 'all'
    MerchantMasterDB.demandFilter = 'hot'
    MerchantMasterDB.craftableFilter = 'all'
    MerchantMasterDB.unlockFilter = 'all'
    MerchantMasterDB.knownRecipesOnly = false
    MerchantMasterDB.bisOnly = false
    MerchantMasterDB.search = ''
    app.panel:Show(); app.setTab('recipes'); drain()

    enchantsPill:Click('LeftButton'); drain()
    check(MerchantMasterDB.profFilter == 'enchanting' and MerchantMasterDB.sellableFilter == 'enchant',
        'Clicking Enchants pill sets profFilter=enchanting and sellableFilter=enchant')
    check(MerchantMasterDB.demandFilter == 'all',
        'Clicking Enchants pill clears active demandFilter so non-sold Enchants remain visible')

    local enchRows = box._dp and box._dp:GetCollection() or {}
    check(#enchRows == 170, 'Enchants pill shows all 170 isEnchant recipes, got ' .. tostring(#enchRows))
    local srcSeen = {}
    local trainerWithCost, crusaderRow
    for _, r in ipairs(enchRows) do
        check(r.recipe and r.recipe.isEnchant == true and not r.sellable,
            'Enchants filter excludes non-enchant items: ' .. tostring(r.name))
        if r.sourceLabel then srcSeen[r.sourceLabel] = true end
        if r.sourceBucket == 'trainer' and r.recipe.trainerCost and r.recipe.trainerCost > 0 and not trainerWithCost then
            trainerWithCost = r
        end
        if r.recipe.name == 'Enchant Weapon - Crusader' then crusaderRow = r end
    end
    for _, reqSrc in ipairs({ 'Trainer', 'Vendor', 'AH', 'Merchant', 'Drop' }) do
        check(srcSeen[reqSrc] == true, 'Enchants view exposes source ' .. reqSrc)
    end
    check(trainerWithCost ~= nil and type(trainerWithCost.buyCostCopper) == 'number'
        and trainerWithCost.buyCostCopper == trainerWithCost.recipe.trainerCost,
        'Trainer Enchant falls back to static trainerCost when live trainerCosts lacks an entry')

    -- Explicit live 0 fee overrides static trainerCost fallback
    local zeroRec = trainerWithCost.recipe
    local liveZeroStats = ns.RecipeStats.Get(zeroRec, {
        trainerCosts = { [zeroRec.spellID] = 0 },
        profMap = {}, repState = {}, ownedCounts = {},
    })
    check(liveZeroStats.buyCostCopper == 0, 'Explicit live 0 trainer cost still overrides static trainerCost')

    -- Quick Look on Crusader shows clean Enchant subtitle & Search AH targets Formula itemID
    check(crusaderRow ~= nil and crusaderRow.recipe and crusaderRow.recipe.recipeItemID == 16252,
        'Enchant Weapon - Crusader present with Formula itemID 16252')
    local hud = provider.OpenQuickLook(crusaderRow, true, nil, { kind = 'recipe' })
    check(hud and hud:IsShown(), 'Quick Look opens on Enchant Weapon - Crusader')
    check(hud.subtitle:GetText() == 'Enchanting 300  |  Enchant  |  Source: AH',
        'Quick Look Enchant subtitle shows Enchant + Source instead of Listings unavailable, got: ' .. tostring(hud.subtitle:GetText()))

    local origIsAHOpen = ns.MarketScan and ns.MarketScan.IsAHOpen
    local origSearchAH = app.searchAH
    local prevAHOpen = _G.AuctionHouseFrame and _G.AuctionHouseFrame.IsShown and _G.AuctionHouseFrame:IsShown()
    if _G.AuctionHouseFrame and _G.AuctionHouseFrame.SetShown then _G.AuctionHouseFrame:SetShown(true) end
    if ns.MarketScan then ns.MarketScan.IsAHOpen = function() return true, true end end
    local ahCalls = {}
    app.searchAH = function(name, qty, itemID, opts)
        ahCalls[#ahCalls + 1] = { name = name, qty = qty, itemID = itemID, opts = opts }
    end
    hud.searchButton:Click('LeftButton')
    check(#ahCalls == 1 and ahCalls[1].itemID == 16252,
        'Quick Look Search AH on AH Enchant searches Formula itemID 16252')
    if ns.MarketScan then ns.MarketScan.IsAHOpen = origIsAHOpen end
    app.searchAH = origSearchAH
    if _G.AuctionHouseFrame and _G.AuctionHouseFrame.SetShown then _G.AuctionHouseFrame:SetShown(prevAHOpen == true) end
    provider.CloseQuickLook()

    -- Clicking Ench clears sellableFilter='enchant' and restores all 235 Enchanting recipes
    enchPill:Click('LeftButton'); drain()
    check(MerchantMasterDB.profFilter == 'enchanting' and MerchantMasterDB.sellableFilter == 'all',
        'Clicking Ench clears sellableFilter=enchant')
    check(#(box._dp and box._dp:GetCollection() or {}) == 235,
        'Ench shows all 235 Enchanting recipes once sellableFilter clears')

    allPill:Click('LeftButton'); drain()
    MerchantMasterDB.profFilter = prevProf or 'all'
    MerchantMasterDB.sellableFilter = prevSell or 'all'
    MerchantMasterDB.demandFilter = prevDemand or 'all'
    MerchantMasterDB.craftableFilter = prevCraft or 'all'
    MerchantMasterDB.unlockFilter = prevUnlock or 'all'
    MerchantMasterDB.knownRecipesOnly = prevKnown == true
    MerchantMasterDB.bisOnly = prevBis == true
    MerchantMasterDB.search = prevSearch
    if savedTab then app.setTab(savedTab) end
    if not savedShown then app.panel:Hide() end
    provider.Refresh(context); drain()
end

-- Item Category dropdown filter across All Recipes (Equipment, Armor, Weapons, Consumables, Trade Goods, Bags, Enchants, Ammo, Quest, Misc)
do
    app.panel:Show(); app.setTab('recipes'); app.resetSuperListFilters(); drain()
    check(skillView.categoryButton ~= nil and (skillView.categoryButton:GetText() or '') == 'Category: All',
        'All Recipes categoryButton defaults to Category: All')

    local function setCat(catKey)
        MerchantMasterDB.superListItemCategory = catKey
        app.refresh(); drain()
        return box._dp and box._dp:GetCollection() or {}
    end

    local eq = setCat('equipment')
    check(#eq > 500 and (skillView.categoryButton:GetText() or '') == 'Category: Equipment',
        'Category: Equipment updates label and returns crafted armor+weapons, got ' .. tostring(#eq))
    for _, r in ipairs(eq) do
        local cls = ns.ResolveItemClassID(r.outputItemID)
        check((cls == 2 or cls == 4) and not (r.recipe and r.recipe.isEnchant),
            'Equipment recipe filter returns only Armor/Weapon results: ' .. tostring(r.name))
    end

    local arm = setCat('armor')
    local wep = setCat('weapon')
    check(#arm > 500 and #wep > 50 and (#arm + #wep) == #eq,
        string.format('Armor (%d) + Weapons (%d) partitions Equipment (%d)', #arm, #wep, #eq))

    local cons = setCat('consumable')
    check(#cons > 200, 'Category: Consumables returns potions/elixirs/food, got ' .. tostring(#cons))
    local tg = setCat('trade_goods')
    check(#tg > 50, 'Category: Trade Goods returns trade goods/reagents, got ' .. tostring(#tg))
    local bags = setCat('bags')
    check(#bags >= 20, 'Category: Bags & Quivers returns bags/quivers, got ' .. tostring(#bags))
    local ench = setCat('enchant')
    check(#ench == 170, 'Category: Enchants returns all 170 enchants, got ' .. tostring(#ench))
    for _, r in ipairs(ench) do
        check(r.recipe and r.recipe.isEnchant == true, 'Category: Enchants excludes non-enchants')
    end
    local ammo = setCat('ammo')
    check(#ammo >= 4, 'Category: Ammo returns ammo recipes, got ' .. tostring(#ammo))
    local quest = setCat('quest')
    check(#quest >= 3, 'Category: Quest Items returns quest craft recipes, got ' .. tostring(#quest))
    local misc = setCat('misc')
    check(#misc >= 15, 'Category: Misc & Other returns misc recipes, got ' .. tostring(#misc))

    app.resetSuperListFilters(); drain()
    check(MerchantMasterDB.superListItemCategory == 'all'
        and (skillView.categoryButton:GetText() or '') == 'Category: All'
        and #(box._dp and box._dp:GetCollection() or {}) == TOTAL_RECIPES,
        'resetSuperListFilters restores Category: All and full recipe count')
    app.panel:Hide()
end

-- Cycle 1 Audit Regressions: Enchants pill vs Category/BiS, Tier-1 Priority Warm, Enchant Quick Look, Thumb Drag, QR Cache/Alpha, Tooltips, Viewport Clamp, Context DB
do
    app.panel:Show(); app.setTab('recipes'); app.resetSuperListFilters(); drain()

    local enchantsPill, alchPill, allPill
    for _, pb in ipairs(skillView.profPills or {}) do
        if pb.key == 'enchants' then enchantsPill = pb
        elseif pb.key == 'alchemy' then alchPill = pb
        elseif pb.key == 'all' then allPill = pb end
    end
    check(enchantsPill ~= nil and alchPill ~= nil and allPill ~= nil, 'Enchants, Alchemy, and All pills present')

    -- 1. Enchants pill clears incompatible Category + bisOnly (no 0-row dead-end)
    MerchantMasterDB.superListItemCategory = 'equipment'
    MerchantMasterDB.bisOnly = true
    if app.ui.bisOnlyCheck and app.ui.bisOnlyCheck.SetChecked then app.ui.bisOnlyCheck:SetChecked(true) end
    app.refresh(); drain()
    enchantsPill:Click('LeftButton'); drain()
    check(MerchantMasterDB.bisOnly == false, 'Enchants pill clears bisOnly=true')
    check(MerchantMasterDB.superListItemCategory == 'all'
        and (skillView.categoryButton:GetText() or '') == 'Category: All',
        'Enchants pill resets incompatible superListItemCategory=equipment to all')
    check(#(box._dp and box._dp:GetCollection() or {}) == 170,
        'Enchants pill yields all 170 enchant recipes after clearing equipment/bisOnly')

    -- Switching to non-Enchanting prof pill while category==enchant clears category to all
    MerchantMasterDB.superListItemCategory = 'enchant'
    app.refresh(); drain()
    alchPill:Click('LeftButton'); drain()
    check(MerchantMasterDB.superListItemCategory == 'all'
        and (skillView.categoryButton:GetText() or '') == 'Category: All',
        'Switching to Alchemy pill clears superListItemCategory=enchant to all')
    check(#(box._dp and box._dp:GetCollection() or {}) > 0,
        'Alchemy pill shows recipes instead of 0-row dead-end after category=enchant')

    -- 2. All Recipes Tier-1 priority warm respects itemCategory and enchantOnly
    local catalog = ns.RecipeStats.GetCatalog()
    local bagState = { index = 1, catalog = catalog }
    local bagOrder = ns.SuperListModel.Reprioritize(bagState, {
        profFilter = 'all', itemCategory = 'bags', key = 'cycle1_t1_bags',
    })
    local bagT1 = bagState.tier1Target
    check(type(bagOrder) == 'table' and bagState.tier1Authoritative == true and bagT1 > 0 and bagT1 < #catalog,
        'Tier-1 priority warm narrows All Recipes for itemCategory=bags (t1=' .. tostring(bagT1) .. ')')
    for i = 1, bagT1 do
        local rec = catalog[bagOrder[i]].recipe
        check(ns.MatchesItemCategory(rec.outputItemID, rec.isEnchant == true, 'bags'),
            'Tier-1 bags entry matches bags category')
    end
    local enchState = { index = 1, catalog = catalog }
    local enchOrder = ns.SuperListModel.Reprioritize(enchState, {
        profFilter = 'all', enchantOnly = true, key = 'cycle1_t1_ench',
    })
    local enchT1 = enchState.tier1Target
    check(enchState.tier1Authoritative == true and enchT1 == 170,
        'Tier-1 priority warm narrows All Recipes to 170 entries for enchantOnly=true (got ' .. tostring(enchT1) .. ')')
    for i = 1, enchT1 do
        check(catalog[enchOrder[i]].recipe.isEnchant == true, 'Tier-1 enchantOnly entry has isEnchant=true')
    end

    -- 3. Non-market Trainer Enchant Quick Look: ENCHANT overview rows, dimmed searchButton, informative banner (not AH closed)
    local origIsAHOpen = ns.MarketScan and ns.MarketScan.IsAHOpen
    if ns.MarketScan then ns.MarketScan.IsAHOpen = function() return true, true end end
    local trainerEnchRow = {
        key = 'cycle1-trainer-ench',
        name = 'Enchant Bracer - Minor Health',
        prof = 'enchanting',
        requiredSkill = 1,
        sourceLabel = 'Trainer',
        craftCost = 250,
        recipe = {
            spellID = 7418,
            name = 'Enchant Bracer - Minor Health',
            prof = 'enchanting',
            skill = 1,
            isEnchant = true,
            reagents = { { 10940, 1 } },
        },
        craftAbility = { howCategory = 'trainer', howDetail = 'Enchanting Trainer' },
    }
    provider.OpenQuickLook(trainerEnchRow, true)
    local hud = assert(provider.GetQuickLookFrame(), 'Quick Look opens for Trainer Enchant')
    check(hud.data.overviewRows[1].tag == 'ENCHANT' and hud.data.overviewRows[1].fixed == true
        and hud.data.overviewRows[1].valueText == 'N/A',
        'Trainer Enchant Profit overview row marked fixed/ENCHANT/N/A')
    check(hud.data.overviewRows[2].tag == 'ENCHANT' and hud.data.overviewRows[4].tag == 'ENCHANT'
        and hud.data.overviewRows[5].tag == 'ENCHANT' and hud.data.overviewRows[6].tag == 'ENCHANT',
        'Trainer Enchant market overview rows marked ENCHANT')
    check(hud.data.overviewRows[3].key == 'craftCost' and not hud.data.overviewRows[3].fixed and hud.data.overviewRows[3].tag == nil,
        'Trainer Enchant Craft cost row keeps live trend')
    check(hud.overviewRows[1].fixed:GetText() == 'ENCHANT' and hud.overviewRows[1].price:GetText() == 'N/A'
        and hud.overviewRows[1].pct:GetText() == '-',
        'Trainer Enchant UI renders ENCHANT tag, N/A value, and - pct')
    check(hud.searchButton._enchantNoAH == true and (hud.searchButton:GetAlpha() or 1) < 0.7,
        'Trainer Enchant dims Quick Look Search AH button')
    hud.searchButton:Click('LeftButton')
    check(hud.banner:IsShown()
        and (hud.bannerText:GetText() or ''):find('Enchanting spell - applies directly to gear', 1, true) ~= nil
        and (hud.bannerText:GetText() or ''):find('Auction House closed', 1, true) == nil,
        'Trainer Enchant Search AH banner explains non-AH spell instead of Auction House closed')

    -- 4. Quick Look QR double-alpha fix (ic alpha 1.0 when btn alpha 0.55) + CollectQuickRefreshItems cache + closeButton tooltip + Warcraft skinCtaHover
    if ns.MarketScan then ns.MarketScan.IsAHOpen = function() return false, false end end
    local icColor
    if hud.refreshButton and hud.refreshButton._mmIcon then
        local ic = hud.refreshButton._mmIcon
        local origVC = ic.SetVertexColor
        ic.SetVertexColor = function(self, r, g, b, a)
            icColor = { r, g, b, a }
            if origVC then return origVC(self, r, g, b, a) end
        end
    end
    hud.SyncRefreshButton()
    check((hud.refreshButton:GetAlpha() or 1) == 0.55 and (not icColor or icColor[4] == 1),
        'Quick Look disabled Quick Refresh avoids double-alpha (btn=0.55, icon alpha=1.0)')
    local qr1 = hud.CollectQuickRefreshItems()
    local qr2 = hud.CollectQuickRefreshItems()
    check(qr1 == qr2, 'Quick Look CollectQuickRefreshItems caches result table between calls')

    hud.closeButton:GetScript('OnEnter')(hud.closeButton)
    check(GameTooltip:IsShown() and GameTooltip._lines and GameTooltip._lines[1] == 'Close Quick Look',
        'Quick Look closeButton shows Close Quick Look tooltip')
    local prevSkin = ns.Theme.GetSkin()
    ns.Theme.SetSkin('goblin', true)
    check(hud.addButton.skinCtaHover ~= nil and hud.addButton.skinCtaHover:IsShown(),
        'Warcraft skin enables Quick Look addButton skinCtaHover highlight')
    ns.Theme.SetSkin('standard', true)
    check(hud.addButton.skinCtaHover ~= nil and not hud.addButton.skinCtaHover:IsShown(),
        'Standard skin hides Quick Look addButton skinCtaHover highlight')
    ns.Theme.SetSkin(prevSkin, true)

    -- 5. Quick Look moverScrollTrack hit insets + smooth thumb dragging
    local dragRow = {
        key = 'cycle1-five-reagents',
        name = 'Five Reagent Drag Test',
        prof = 'alchemy',
        requiredSkill = 300,
        outputItemID = 13512,
        sourceLabel = 'Trainer',
        recipe = { outputItemID = 13512, reagents = { { 13468, 1 }, { 13463, 30 }, { 13465, 10 }, { 8925, 1 }, { 3371, 2 } } },
    }
    provider.OpenQuickLook(dragRow, true)
    local track = hud.moverScrollTrack
    check(track:IsShown() and hud.moverOffset == 0, 'Five-reagent Quick Look shows scrollbar at offset 0')
    local oldCursor = GetCursorPosition
    local oldMouseDown = _G.IsMouseButtonDown
    local curY = track:GetTop() - 10
    local mouseHeld = true
    GetCursorPosition = function() return 0, curY end
    _G.IsMouseButtonDown = function() return mouseHeld end
    track:GetScript('OnMouseDown')(track, 'LeftButton')
    check(track._dragging == true and type(track:GetScript('OnUpdate')) == 'function',
        'Pressing Quick Look scrollbar thumb starts drag OnUpdate')
    curY = track:GetTop() - 32
    track:GetScript('OnUpdate')(track, 0.016)
    check(hud.moverOffset == 1, 'Dragging Quick Look scrollbar thumb updates moverOffset smoothly')
    mouseHeld = false
    track:GetScript('OnUpdate')(track, 0.016)
    check(track._dragging == false and track:GetScript('OnUpdate') == nil,
        'Releasing mouse stops Quick Look scrollbar drag and clears OnUpdate')
    GetCursorPosition = oldCursor
    _G.IsMouseButtonDown = oldMouseDown

    -- 6. Quick Look setWindow respects hud.context.db without mutating _G.MerchantMasterDB
    local customDB = { quickLookWindow = '7d' }
    local origGlobalWin = MerchantMasterDB.quickLookWindow
    MerchantMasterDB.quickLookWindow = '7d'
    hud.context.db = customDB
    hud.win24Btn:Click('LeftButton')
    check(customDB.quickLookWindow == '24h' and MerchantMasterDB.quickLookWindow == '7d',
        'Quick Look setWindow writes to hud.context.db without bare global SETGLOBAL')
    MerchantMasterDB.quickLookWindow = origGlobalWin

    -- 7. Quick Look reposition viewport-height clamp only when height*fit > available screen height
    local qParent = hud:GetParent() or app.panel
    local origPW, origPH = qParent.GetWidth, qParent.GetHeight
    local origUW, origUH = UIParent.GetWidth, UIParent.GetHeight
    qParent.GetWidth = function() return 1100 end
    qParent.GetHeight = function() return 700 end
    UIParent.GetWidth = function() return 1400 end
    UIParent.GetHeight = function() return 900 end
    hud.Reposition(true)
    check(math.abs(hud:GetScale() - 1) < 0.001, 'Quick Look uses scale=1 on normal 1400x900 viewport')
    UIParent.GetHeight = function() return 360 end
    hud.Reposition(true)
    check(hud:GetScale() < 1 and (hud:GetHeight() * hud:GetScale()) <= 345,
        'Quick Look clamps scale when viewport height is shorter than HUD')
    UIParent.GetHeight = function() return 900 end
    hud.Reposition(true)
    check(math.abs(hud:GetScale() - 1) < 0.001, 'Quick Look restores scale=1 on normal viewport height')
    qParent.GetWidth, qParent.GetHeight = origPW, origPH
    UIParent.GetWidth, UIParent.GetHeight = origUW, origUH

    provider.CloseQuickLook()
    check(not GameTooltip:IsShown(), 'Closing Quick Look hides any open Quick Look tooltip')
    if ns.MarketScan then ns.MarketScan.IsAHOpen = origIsAHOpen end
    allPill:Click('LeftButton'); drain()
    app.resetSuperListFilters(); drain()
    app.panel:Hide()
end

-- Cycle 2 Audit Regressions: Combat-safe keyboard capture, Shift header wrap, reverse Category dropdown, fixed expandBtn hide, searchButton tooltip, nil/secret drag guard
do
    app.panel:Show(); app.setTab('recipes'); app.resetSuperListFilters(); drain()

    -- 1. Combat-safe keyboard capture on Quick Look HUD (0 EnableKeyboard calls in combat + deferred PLAYER_REGEN_ENABLED flush)
    local qlRow = {
        key = 'cycle2-combat-ql',
        name = 'Enchant Bracer - Minor Health',
        prof = 'enchanting',
        requiredSkill = 1,
        sourceLabel = 'Trainer',
        craftCost = 250,
        recipe = { spellID = 7418, name = 'Enchant Bracer - Minor Health', prof = 'enchanting', skill = 1, isEnchant = true, reagents = { { 10940, 1 } } },
        craftAbility = { howCategory = 'trainer', howDetail = 'Enchanting Trainer' },
    }
    local origCombat = _G.InCombatLockdown
    local inCombat = false
    _G.InCombatLockdown = function() return inCombat end
    provider.OpenQuickLook(qlRow, true)
    local hud = assert(provider.GetQuickLookFrame(), 'Cycle 2 Quick Look opened')
    check(hud.keyboard == true, 'Quick Look enables keyboard out of combat')
    hud:GetScript('OnEvent')(hud, 'PLAYER_REGEN_DISABLED')
    check(hud.keyboard == false and hud.propagate == true, 'PLAYER_REGEN_DISABLED pre-disables Quick Look keyboard capture')
    hud:GetScript('OnEvent')(hud, 'PLAYER_REGEN_ENABLED')
    check(hud.keyboard == true, 'PLAYER_REGEN_ENABLED restores Quick Look keyboard capture while shown')

    -- Closing Quick Look during combat must make 0 EnableKeyboard calls and defer to PLAYER_REGEN_ENABLED
    local combatKbCalls = 0
    local origEnableKb = hud.EnableKeyboard
    hud.EnableKeyboard = function(self, v)
        if inCombat then combatKbCalls = combatKbCalls + 1 end
        return origEnableKb(self, v)
    end
    inCombat = true
    provider.CloseQuickLook()
    check(combatKbCalls == 0 and hud._pendingKeyDisable == true and hud._events.PLAYER_REGEN_ENABLED == true,
        'Closing Quick Look in combat makes 0 EnableKeyboard calls and defers cleanup to PLAYER_REGEN_ENABLED')
    inCombat = false
    hud:GetScript('OnEvent')(hud, 'PLAYER_REGEN_ENABLED')
    check(hud.keyboard == false and hud._pendingKeyDisable == false and not hud._events.PLAYER_REGEN_ENABLED,
        'Leaving combat flushes deferred Quick Look keyboard disable and unregisters PLAYER_REGEN_ENABLED')
    hud.EnableKeyboard = origEnableKb
    _G.InCombatLockdown = origCombat

    -- 2. Fixed/ENCHANT rows hide expandBtn and guard toggleExpanded + searchButton shows non-AH Enchant tooltip
    provider.OpenQuickLook(qlRow, true)
    check(not hud.overviewRows[1].expandBtn:IsShown(), 'ENCHANT Profit row hides dead expandBtn')
    check(hud.overviewRows[3].expandBtn:IsShown(), 'Live Craft cost row keeps expandBtn shown')
    hud.overviewRows[1].expandBtn:Click('LeftButton')
    check(not hud.expandChart:IsShown(), 'Clicking hidden ENCHANT expandBtn is guarded and does not open expandChart')
    hud.searchButton:GetScript('OnEnter')(hud.searchButton)
    local sTip = table.concat(GameTooltip._lines or {}, ' ')
    check(GameTooltip:IsShown() and sTip:find('Enchanting spell - applies directly to gear', 1, true) ~= nil,
        'Dimmed Quick Look searchButton tooltip explains non-AH Enchanting spell')
    provider.CloseQuickLook()
    check(not GameTooltip:IsShown(), 'Closing Quick Look cleans up searchButton tooltip')

    -- 3. moverScrollTrack nil cursor guard stops drag cleanly without arithmetic error
    local fiveRow = {
        key = 'cycle2-five-reagents',
        name = 'Five Reagent Guard Test',
        prof = 'alchemy',
        requiredSkill = 300,
        outputItemID = 13512,
        sourceLabel = 'Trainer',
        recipe = { outputItemID = 13512, reagents = { { 13468, 1 }, { 13463, 30 }, { 13465, 10 }, { 8925, 1 }, { 3371, 2 } } },
    }
    provider.OpenQuickLook(fiveRow, true)
    local track = hud.moverScrollTrack
    local oldCursor, oldMouse = GetCursorPosition, _G.IsMouseButtonDown
    GetCursorPosition = function() return 0, track:GetTop() - 10 end
    _G.IsMouseButtonDown = function() return true end
    track:GetScript('OnMouseDown')(track, 'LeftButton')
    check(track._dragging == true, 'moverScrollTrack enters drag state on thumb press')
    GetCursorPosition = function() return nil, nil end
    local okNilDrag = pcall(track:GetScript('OnUpdate'), track, 0.016)
    check(okNilDrag and track._dragging == false and track:GetScript('OnUpdate') == nil,
        'moverScrollTrack OnUpdate stops drag safely when cursor returns nil')
    GetCursorPosition, _G.IsMouseButtonDown = oldCursor, oldMouse
    provider.CloseQuickLook()

    -- 4. All Recipes 12-pill header wraps when Shift mode activates at 1152px content width
    local origHdrW = skillView.headerBar.GetWidth
    skillView.headerBar.GetWidth = function() return 1152 end
    provider.SetShiftMode(true)
    check(skillView._row1Wrap == true and skillView.headerBar:GetHeight() == 66,
        'Shift mode at 1152px content width wraps 12-pill header to row 2 to avoid shiftBadge collision')
    provider.SetShiftMode(false)
    skillView.headerBar.GetWidth = origHdrW

    -- 5. Reverse Category dropdown vs Enchants / Alchemy pill conflict
    local enchantsPill, alchPill, allPill
    for _, pb in ipairs(skillView.profPills or {}) do
        if pb.key == 'enchants' then enchantsPill = pb
        elseif pb.key == 'alchemy' then alchPill = pb
        elseif pb.key == 'all' then allPill = pb end
    end
    local origOpenDD = ns.Theme.OpenDropDown
    local function pickCategoryDropdown(targetKey)
        ns.Theme.OpenDropDown = function(_, _, _, onSelect) onSelect(targetKey) end
        skillView.categoryButton:Click('LeftButton'); drain()
        ns.Theme.OpenDropDown = origOpenDD
    end

    enchantsPill:Click('LeftButton'); drain()
    check(MerchantMasterDB.sellableFilter == 'enchant', 'Enchants pill activates sellableFilter=enchant')
    pickCategoryDropdown('consumable')
    check(MerchantMasterDB.sellableFilter == 'all' and MerchantMasterDB.superListItemCategory == 'consumable'
        and #(box._dp and box._dp:GetCollection() or {}) > 0,
        'Picking Category: Consumables while Enchants pill active clears sellableFilter=enchant and shows recipes')

    alchPill:Click('LeftButton'); drain()
    MerchantMasterDB.bisOnly = true
    MerchantMasterDB.demandFilter = 'fast'
    pickCategoryDropdown('enchant')
    check(MerchantMasterDB.profFilter == 'all' and MerchantMasterDB.bisOnly == false
        and MerchantMasterDB.demandFilter == 'all'
        and #(box._dp and box._dp:GetCollection() or {}) == 170,
        'Picking Category: Enchants while Alchemy+BiS+Demand active clears conflicts and shows all 170 enchants')

    allPill:Click('LeftButton'); drain()
    app.resetSuperListFilters(); drain()

    -- R2 regressions: skillupSort numeric sort (no boolean<number crash), 1136px squeeze & minWidth cap, RepaintShoppingQty [Nx] badge
    do
        local prevSort = app.sortState.recipes
        app.sortState.recipes = { col = 'skillupSort', asc = true }
        local okAsc, errAsc = pcall(function() provider.Refresh(context); drain() end)
        check(okAsc, 'Sorting All Recipes by skillupSort ascending does not crash: ' .. tostring(errAsc))
        app.sortState.recipes = { col = 'skillupSort', asc = false }
        local okDesc, errDesc = pcall(function() provider.Refresh(context); drain() end)
        check(okDesc, 'Sorting All Recipes by skillupSort descending does not crash: ' .. tostring(errDesc))
        app.sortState.recipes = prevSort
        provider.Refresh(context); drain()

        -- 1136px Baron / 1140px Apple narrow layout squeezes All Recipes columns with 0px overflow and caps minWidth <= 1320
        local origBoxW, origHdrW2 = box.GetWidth, tbl.headerBar.GetWidth
        box.GetWidth = function() return 1072 end
        tbl.headerBar.GetWidth = function() return 1072 end
        provider.Layout(1096, 600)
        local right1136 = tbl.colX[#tbl.columns] + tbl.columns[#tbl.columns].width
        check(right1136 <= 1072, 'All Recipes 1136px layout squeezes columns <= 1072px with 0px overflow (got ' .. tostring(right1136) .. ')')
        box.GetWidth, tbl.headerBar.GetWidth = origBoxW, origHdrW2
        provider.Layout(1576, 730)

        -- Disenchantment Crafter does NOT force minWidth=1405 and squeezes cleanly at 1136px
        local dcProv = ns.DisenchantCrafter
        local dcTbl = app.ui.disenchantCrafterTable
        if dcProv and dcTbl then
            local origDCBoxW = dcTbl.scrollBox and dcTbl.scrollBox.GetWidth
            local origDCHdrW = dcTbl.headerBar and dcTbl.headerBar.GetWidth
            if dcTbl.scrollBox then dcTbl.scrollBox.GetWidth = function() return 1072 end end
            if dcTbl.headerBar then dcTbl.headerBar.GetWidth = function() return 1072 end end
            app.activeTab = 'disenchant_crafter'
            dcProv.Layout(1096, 600)
            local dcRight = dcTbl.colX[#dcTbl.columns] + dcTbl.columns[#dcTbl.columns].width
            check(dcRight <= 1072, 'Disenchantment Crafter 1136px layout squeezes columns <= 1072px (got ' .. tostring(dcRight) .. ')')
            if app.window and app.window.GetMinimumWidth then
                check(app.window:GetMinimumWidth() <= 1320, 'Disenchantment Crafter never widens base minimum width above 1320 (got ' .. tostring(app.window:GetMinimumWidth()) .. ')')
            end
            if dcTbl.scrollBox then dcTbl.scrollBox.GetWidth = origDCBoxW end
            if dcTbl.headerBar then dcTbl.headerBar.GetWidth = origDCHdrW end
            app.activeTab = 'recipes'
        end

        -- RepaintShoppingQty refreshes visible row [Nx] badge in Name cell without Shift held
        local r1 = pool[1]
        if r1 and r1.data and r1.cellGroup and r1.cellGroup.cellsByKey and r1.cellGroup.cellsByKey.name then
            local savedList = MerchantMasterDB.shoppingList
            MerchantMasterDB.shoppingList = {}
            provider.SetShiftMode(false)
            provider.RepaintShoppingQty()
            local nameBefore = plain(r1.cellGroup.cellsByKey.name.fs:GetText() or '')
            app.adjustRecipeShoppingQty(r1.data, 3)
            provider.RepaintShoppingQty()
            local nameAfter = plain(r1.cellGroup.cellsByKey.name.fs:GetText() or '')
            check(nameAfter:find('[3x]', 1, true) ~= nil and nameBefore ~= nameAfter,
                'All Recipes RepaintShoppingQty refreshes visible row [3x] badge in Name cell: ' .. tostring(nameAfter))
            MerchantMasterDB.shoppingList = savedList or {}
            provider.RepaintShoppingQty()
        end

        -- Audit #15: MODIFIER_STATE_CHANGED registered only when shown and guarded by IsVisible() on SuperList & Crafters
        do
            local origIsShift = _G.IsShiftKeyDown
            local viewsToCheck = {
                { name = 'SuperList', frame = app.ui.recipesView, prov = provider },
                { name = 'VendorCrafter', frame = app.ui.vendorCrafterView, prov = ns.VendorCrafter },
                { name = 'DisenchantCrafter', frame = app.ui.disenchantCrafterView, prov = ns.DisenchantCrafter },
            }
            for _, spec in ipairs(viewsToCheck) do
                local f, p = spec.frame, spec.prov
                if f and p then
                    local wasShown = f:IsShown()
                    local origIsVisible = f.IsVisible
                    local origSetShift = p.SetShiftMode
                    local onEvent = f:GetScript('OnEvent')

                    f:Hide()
                    check(f._events and f._events.MODIFIER_STATE_CHANGED == nil,
                        spec.name .. ' unregisters MODIFIER_STATE_CHANGED on Hide')

                    f:Show()
                    check(f._events and f._events.MODIFIER_STATE_CHANGED == true,
                        spec.name .. ' registers MODIFIER_STATE_CHANGED on Show')

                    local shiftCalls = 0
                    p.SetShiftMode = function(on)
                        shiftCalls = shiftCalls + 1
                        return origSetShift(on)
                    end
                    f.IsVisible = function() return false end
                    _G.IsShiftKeyDown = function() return true end
                    if onEvent then onEvent(f, 'MODIFIER_STATE_CHANGED') end
                    check(shiftCalls == 0,
                        spec.name .. ' skips SetShiftMode repaint when IsVisible() is false (minimized/closed)')

                    f.IsVisible = origIsVisible
                    if onEvent then onEvent(f, 'MODIFIER_STATE_CHANGED') end
                    check(shiftCalls == 1,
                        spec.name .. ' fires SetShiftMode when visible')

                    _G.IsShiftKeyDown = function() return false end
                    if onEvent then onEvent(f, 'MODIFIER_STATE_CHANGED') end
                    p.SetShiftMode = origSetShift
                    f.IsVisible = origIsVisible
                    if not wasShown then f:Hide() else f:Show() end
                end
            end
            _G.IsShiftKeyDown = origIsShift
        end
    end

    -- LIST-004 & LIST-005 regressions: QuickLook hidden-tab click-outside dismissal + context mode invalidation + RefreshQuickLook
    do
        app.panel:Show()
        app.setTab('recipes')
        drain()
        local qlRow = box._dp and box._dp:GetCollection() and box._dp:GetCollection()[1]
        if qlRow then
            -- LIST-005: Hidden recipesView rows with retained frame.data & IsMouseOver()==true must NOT block click-outside QuickLook dismissal
            local ql = provider.OpenQuickLook(qlRow, true)
            check(ql ~= nil and ql:IsShown(), 'LIST-005: QuickLook opened on recipes tab')
            local recView = app.ui.recipesView
            local origViewVis = recView.IsVisible
            recView.IsVisible = function() return false end
            local touchedFrame
            box:ForEachFrame(function(fr)
                if not touchedFrame and fr.data then
                    touchedFrame = fr
                    fr._savedMouseOver = fr.mouseOver
                    fr.mouseOver = true
                end
            end)
            ql.mouseOver = false
            local qlOnEv = ql:GetScript('OnEvent')
            if qlOnEv then qlOnEv(ql, 'GLOBAL_MOUSE_DOWN', 'LeftButton') end
            check(not ql:IsShown(), 'LIST-005: Hidden recipesView row with mouseOver=true does not block click-outside QuickLook dismissal')
            recView.IsVisible = origViewVis
            if touchedFrame then touchedFrame.mouseOver = touchedFrame._savedMouseOver; touchedFrame._savedMouseOver = nil end

            -- LIST-004(b): OpenQuickLook does not early-return stale hud when subCraftMode changes
            local savedSubMode = MerchantMasterDB.subCraftMode
            MerchantMasterDB.subCraftMode = 'smart'
            local ql1 = provider.OpenQuickLook(qlRow, true, nil, { kind = 'recipe' })
            check(ql1 and ql1._evalSubCraftMode == 'smart', 'LIST-004: OpenQuickLook stamps context subCraftMode')
            MerchantMasterDB.subCraftMode = 'buy_only'
            local ql2 = provider.OpenQuickLook(qlRow, true, nil, { kind = 'recipe' })
            check(ql2 and ql2._evalSubCraftMode == 'buy_only', 'LIST-004: OpenQuickLook refreshes when subCraftMode changes instead of returning stale hud')
            provider.CloseQuickLook()
            MerchantMasterDB.subCraftMode = savedSubMode
        end
    end

    -- Phase-2 P1 regressions: LIST-017, LIST-018, LIST-022, LIST-024
    do
        -- LIST-017(a): All Recipes Invalidate('items') reconcile honors ns.app.isBusyDeferringRefresh() fallback
        do
            app.panel:Show()
            app.setTab('recipes')
            drain()
            local origBusy = app.isBusyDeferringRefresh
            local origSched = app.scheduleRefresh
            local origRefresh = provider.Refresh
            local schedReasons, directRefreshes = {}, 0
            local ok17a, err17a = pcall(function()
                app.isBusyDeferringRefresh = function() return true end
                app.scheduleRefresh = function(reason) schedReasons[#schedReasons + 1] = reason end
                provider.Refresh = function(...)
                    directRefreshes = directRefreshes + 1
                    return origRefresh(...)
                end
                provider.Invalidate('items', { [2770] = true })
                drain()
                check(directRefreshes == 0 and #schedReasons == 1 and schedReasons[1] == 'provider_reconcile',
                    string.format('LIST-017(a): All Recipes items reconcile defers via ns.app.isBusyDeferringRefresh fallback (direct=%d sched=%d reason=%s)',
                        directRefreshes, #schedReasons, tostring(schedReasons[1])))
            end)
            app.isBusyDeferringRefresh = origBusy
            app.scheduleRefresh = origSched
            provider.Refresh = origRefresh
            if not ok17a then error(err17a, 0) end
        end

        -- LIST-017(b): Vendor Crafter vcProvider.Refresh gates epoch bumps & FilterSort on RepairItems changedCount > 0
        do
            local vcProv = ns.VendorCrafter
            local VC = ns.VendorCrafterModel
            if vcProv and VC then
                app.panel:Show()
                app.setTab('vendor_crafter')
                drain()
                local origRepair = VC.RepairItems
                local origFilter = VC.FilterSort
                local filterCalls = 0
                local returnChanged = 0
                local ok17b, err17b = pcall(function()
                    VC.RepairItems = function() return returnChanged end
                    VC.FilterSort = function(...)
                        filterCalls = filterCalls + 1
                        return origFilter(...)
                    end
                    vcProv.Invalidate('items', { [999888] = true })
                    drain()
                    check(filterCalls == 0,
                        'LIST-017(b): Vendor Crafter RepairItems returning 0 skips epoch bump and FilterSort (calls=' .. tostring(filterCalls) .. ')')
                    returnChanged = 1
                    vcProv.Invalidate('items', { [999888] = true })
                    drain()
                    check(filterCalls >= 1,
                        'LIST-017(b): Vendor Crafter RepairItems returning >0 clears cache and runs FilterSort (calls=' .. tostring(filterCalls) .. ')')
                end)
                VC.RepairItems = origRepair
                VC.FilterSort = origFilter
                app.setTab('recipes')
                drain()
                if not ok17b then error(err17b, 0) end
            end
        end

        -- LIST-018: QuickLook CollectQuickRefreshItems skips BoP (IsItemSellable=false), keeps VENDOR_REAGENTS skip, walks sub-crafts up to depth 4 & breaks cycles
        do
            local origSellable = ns.IsItemSellable
            local origByOut = ns.RECIPES_BY_OUTPUT
            local origVendor = ns.VENDOR_REAGENTS
            local bopOut = 881001
            local bopReag = 881002
            local vendReag = 881003
            local sub1 = 881011 -- depth 1 (BoP intermediate whose leaf reagents are tradeable!)
            local sub2 = 881012 -- depth 2
            local sub3 = 881013 -- depth 3
            local sub4 = 881014 -- depth 4
            local leaf4 = 881015 -- reagent of sub4 (collected at depth 4)
            local sub5 = 881016 -- reagent of leaf4 (depth 5 -> beyond depth 4 cap, must NOT be walked)
            local cycA, cycB = 881020, 881021
            local ok18, err18 = pcall(function()
                ns.VENDOR_REAGENTS = setmetatable({ [vendReag] = 100 }, { __index = origVendor or {} })
                ns.IsItemSellable = function(id, staticSellable, isEnchant)
                    if id == bopOut or id == bopReag or id == sub1 then return false end
                    if origSellable then return origSellable(id, staticSellable, isEnchant) end
                    return true
                end
                local recSub1 = { spellID = 881101, outputItemID = sub1, reagents = { { itemID = sub2, qty = 1 }, { itemID = cycA, qty = 1 } } }
                local recSub2 = { spellID = 881102, outputItemID = sub2, reagents = { { itemID = sub3, qty = 1 } } }
                local recSub3 = { spellID = 881103, outputItemID = sub3, reagents = { { itemID = sub4, qty = 1 } } }
                local recSub4 = { spellID = 881104, outputItemID = sub4, reagents = { { itemID = leaf4, qty = 1 } } }
                local recLeaf4 = { spellID = 881105, outputItemID = leaf4, reagents = { { itemID = sub5, qty = 1 } } }
                local recCycA = { spellID = 881106, outputItemID = cycA, reagents = { { itemID = cycB, qty = 1 } } }
                local recCycB = { spellID = 881107, outputItemID = cycB, reagents = { { itemID = cycA, qty = 1 } } }
                ns.RECIPES_BY_OUTPUT = setmetatable({
                    [sub1] = { recSub1 },
                    [sub2] = { recSub2 },
                    [sub3] = { recSub3 },
                    [sub4] = { recSub4 },
                    [leaf4] = { recLeaf4 },
                    [cycA] = { recCycA },
                    [cycB] = { recCycB },
                }, { __index = origByOut or {} })
                local rootRec = {
                    spellID = 881100,
                    name = 'Deep BoP Craft',
                    prof = 'alchemy',
                    skill = 300,
                    outputItemID = bopOut,
                    numMade = 1,
                    reagents = {
                        { itemID = bopReag, qty = 1 },
                        { itemID = vendReag, qty = 1 },
                        { itemID = sub1, qty = 1 },
                    },
                }
                local rootRow = { key = 'qr_list018', name = 'Deep BoP Craft', prof = 'alchemy', skill = 300, outputItemID = bopOut, recipe = rootRec }
                local hud18 = provider.OpenQuickLook(rootRow, true, nil, { kind = 'recipe' })
                local ids18 = hud18.CollectQuickRefreshItems()
                local set18 = {}
                for _, id in ipairs(ids18) do set18[id] = (set18[id] or 0) + 1 end
                check(set18[bopOut] == nil and set18[bopReag] == nil and set18[sub1] == nil,
                    'LIST-018: CollectQuickRefreshItems skips BoP output, BoP reagent, and BoP intermediate')
                check(set18[vendReag] == nil,
                    'LIST-018: CollectQuickRefreshItems preserves VENDOR_REAGENTS skip')
                check(set18[sub2] == 1 and set18[sub3] == 1 and set18[sub4] == 1 and set18[leaf4] == 1
                    and set18[cycA] == 1 and set18[cycB] == 1,
                    'LIST-018: CollectQuickRefreshItems walks sub-craft leaf reagents up to depth 4 and breaks cycles safely')
                check(set18[sub5] == nil,
                    'LIST-018: CollectQuickRefreshItems stops recursion past depth 4 cap')
                provider.CloseQuickLook()
            end)
            ns.IsItemSellable = origSellable
            ns.RECIPES_BY_OUTPUT = origByOut
            ns.VENDOR_REAGENTS = origVendor
            if not ok18 then error(err18, 0) end
        end

        -- LIST-022: Column config counter skips applyColumnConfig on steady Refresh, shallow-copies statsContext, and WarmInBackground skips prewarm while dirty
        do
            app.panel:Show()
            app.setTab('recipes')
            provider.Refresh(context); drain()
            local applyCalls = 0
            local origApply = skillView._applyColumnConfig
            skillView._applyColumnConfig = function(dbArg)
                applyCalls = applyCalls + 1
                return origApply(dbArg)
            end
            provider.GetColumnConfig()
            provider.Refresh(context); drain()
            provider.Refresh(context); drain()
            check(applyCalls == 0, 'LIST-022: Steady All Recipes Refresh skips _applyColumnConfig (calls=' .. tostring(applyCalls) .. ')')
            provider.SetColumnVisible('wowheadURL', false)
            check(applyCalls == 1, 'LIST-022: SetColumnVisible bumps counter and applies column config once')
            provider.ResetColumns()
            check(applyCalls == 2, 'LIST-022: ResetColumns bumps counter and applies column config once')
            skillView._applyColumnConfig = origApply

            -- Shallow-copy statsContext top-level keys (shares ownedCounts table ref, does not mutate statsContext)
            local capturedEval
            local origStart = ns.SuperListModel.Start
            local sharedOwned = { ['Peacebloom'] = 42 }
            local sc = { ownedCounts = sharedOwned, profMap = { alchemy = 300 }, repState = {}, economy = 'Normal-Horde', revision = 77 }
            local ok22s, err22s = pcall(function()
                ns.SuperListModel.Start = function(ev, ...)
                    capturedEval = ev
                    return origStart(ev, ...)
                end
                local ctx22 = {}
                for k, v in pairs(context) do ctx22[k] = v end
                ctx22.statsContext = sc
                provider.Invalidate()
                provider.Refresh(ctx22)
                drain()
                check(capturedEval ~= nil and capturedEval ~= sc,
                    'LIST-022: syncEvaluationState copies statsContext top-level table')
                check(capturedEval.ownedCounts == sharedOwned and sc.revision == 77 and capturedEval.revision == nil,
                    'LIST-022: syncEvaluationState shallow-copies statsContext without deep-cloning ownedCounts or mutating caller revision')
            end)
            ns.SuperListModel.Start = origStart
            provider.Invalidate()
            provider.Refresh(context); drain()
            if not ok22s then error(err22s, 0) end

            -- WarmInBackground skips prewarmPresentation when dirty itemChanges are pending, and notifies warm completion
            local origFS = ns.SuperListModel.FilterSort
            local origNotify = app.onSuperListWarmComplete
            local warmFilterCalls, warmDoneCalls = 0, 0
            local ok22w, err22w = pcall(function()
                app.setTab('dashboard')
                drain()
                ns.SuperListModel.FilterSort = function(...)
                    warmFilterCalls = warmFilterCalls + 1
                    return origFS(...)
                end
                app.onSuperListWarmComplete = function()
                    warmDoneCalls = warmDoneCalls + 1
                end
                provider.Invalidate('items', { [2770] = true })
                provider.WarmInBackground(context)
                drain()
                check(warmFilterCalls == 0 and warmDoneCalls >= 1,
                    string.format('LIST-022: WarmInBackground skips prewarmPresentation while dirty (filterCalls=%d warmDone=%d)', warmFilterCalls, warmDoneCalls))
            end)
            ns.SuperListModel.FilterSort = origFS
            app.onSuperListWarmComplete = origNotify
            app.setTab('recipes')
            provider.Refresh(context); drain()
            if not ok22w then error(err22w, 0) end
        end

        -- LIST-024: Badge-less heat strip avoids redundant SetText churn & recycled 'n/a' demand cell clears leaked heatStrip + tooltip
        do
            local origHasSnaps = ns.HasSnapshots
            local origGetStrip = ns.Pricing and ns.Pricing.GetItemHeatStrip24h
            local sampleStrip = { hourly = {}, avgPrice = 1000, medianPrice = 1000, minPrice = 800, maxPrice = 1200, count = 24 }
            for h = 0, 23 do sampleStrip.hourly[h] = 800 + h * 15 end
            local stripID = 882001
            local ok24, err24 = pcall(function()
                ns.HasSnapshots = function() return true end
                if ns.Pricing then
                    ns.Pricing.GetItemHeatStrip24h = function(id)
                        if id == stripID then return sampleStrip end
                        return nil
                    end
                end
                local rFrame = pool[1]
                check(rFrame ~= nil and rFrame.cellGroup and rFrame.cellGroup.cellsByKey and rFrame.cellGroup.cellsByKey.demandSort,
                    'LIST-024: Sample visible row exposes demandSort cell')
                local dCell = rFrame.cellGroup.cellsByKey.demandSort
                local heatRow = {
                    key = 'list024_heat', name = 'Heat Only Recipe', prof = 'alchemy', outputItemID = stripID,
                    known = true, listed = 5, demand = { heatBadge = '-' }, craftAbility = {}, sourceCost = {},
                }
                local naRow = {
                    key = 'list024_na', name = 'NA Demand Recipe', prof = 'alchemy', outputItemID = 882002,
                    known = true, listed = 0, demand = { heatBadge = 'n/a' }, craftAbility = {}, sourceCost = {},
                }
                box._view._initFn(rFrame, heatRow)
                check(dCell._heatStripBound == true and dCell._heatTipBound == true and dCell:GetScript('OnEnter') ~= nil,
                    'LIST-024: Badge-less heat row binds heatStrip and tooltip cleanly')
                check(plain(dCell.fs:GetText() or '') == '', 'LIST-024: Badge-less heat row renders empty text')
                local setTextCalls = 0
                local origSetText = dCell.fs.SetText
                dCell.fs.SetText = function(self, ...)
                    setTextCalls = setTextCalls + 1
                    return origSetText(self, ...)
                end
                box._view._initFn(rFrame, heatRow)
                dCell.fs.SetText = origSetText
                check(setTextCalls == 0,
                    'LIST-024: Repainting badge-less heat-strip row makes 0 redundant SetText calls (got ' .. tostring(setTextCalls) .. ')')
                -- Rebind same pooled row frame to 'n/a' demand row with NO heat strip -> must clear heatStrip + tooltip
                box._view._initFn(rFrame, naRow)
                check(dCell._heatStripBound == false and dCell._heatTipBound == false and dCell:GetScript('OnEnter') == nil,
                    'LIST-024: Rebinding recycled cell to n/a demand clears heatStrip and tooltip handlers without leakage')
                check(plain(dCell.fs:GetText() or '') == 'n/a',
                    'LIST-024: Rebound n/a demand cell displays n/a text cleanly')
            end)
            ns.HasSnapshots = origHasSnaps
            if ns.Pricing then ns.Pricing.GetItemHeatStrip24h = origGetStrip end
            provider.Refresh(context); drain()
            if not ok24 then error(err24, 0) end
        end

        -- LIST-025-SLUI: VC/DC QuickLook per-craft normalization, buyCaps preservation, no double-division, titleHover tooltip
        do
            local multiEntry
            for _, e in ipairs(ns.RecipeStats.GetCatalog()) do
                if e.recipe and (e.recipe.numMade or 1) >= 2 and e.recipe.outputItemID and not e.recipe.isEnchant then
                    multiEntry = e
                    break
                end
            end
            check(multiEntry ~= nil, 'LIST-025-SLUI: Catalog contains a multi-yield recipe')
            local rec = multiEntry.recipe
            local made = math.max(2, rec.numMade or 2)
            local buyCaps = { [999001] = 1234 }
            local rawVcRow = {
                key = multiEntry.key,
                name = rec.name,
                prof = rec.prof,
                spellID = rec.spellID,
                outputItemID = rec.outputItemID,
                recipe = rec,
                numMade = made,
                craftCost = 2000 * made, -- per-craft cost (batch total)
                avgVendor = 2500 * made,
                minVendor = 2500 * made,
                maxVendor = 2500 * made,
                reagentBuyCaps = buyCaps,
                moat = { tier = 'deep', short = 'Deep' },
            }
            local capturedAddOpts = nil
            local origAdj = app.adjustRecipeShoppingQty
            local origGetQty = app.getRecipeShoppingQty
            local ok25, err25 = pcall(function()
                app.setTab('vendor_crafter')
                provider.CloseQuickLook()
                local ql = provider.OpenQuickLook(rawVcRow, true, rec, { kind = 'recipe' })
                check(ql ~= nil and ql:IsShown(), 'LIST-025-SLUI: OpenQuickLook succeeds for raw VC/DC multi-yield row')
                check(ql.row._craftCostBasis == 'per_unit' and ql.row.craftCostIsPerCraft == false,
                    'LIST-025-SLUI: Normalized VC/DC QuickLook row stamps per-unit craftCost basis')
                check(ql.row.batchCraftCost == rawVcRow.craftCost and math.abs((ql.row.craftCost or 0) - 2000) < 0.01,
                    'LIST-025-SLUI: Normalized VC/DC row preserves batchCraftCost and per-unit craftCost without made^2 inflation')
                check(ql.buyCaps == buyCaps and ql.row.reagentBuyCaps == buyCaps,
                    'LIST-025-SLUI: OpenQuickLook preserves reagentBuyCaps on hud and normalized row')
                check(ql.row._orig == rawVcRow, 'LIST-025-SLUI: Normalized row retains _orig reference')
                -- Early-return guard hits when re-opening exact same raw VC/DC row
                local qlSame = provider.OpenQuickLook(rawVcRow, true, rec, { kind = 'recipe' })
                check(qlSame == ql and ql.row.batchCraftCost == rawVcRow.craftCost,
                    'LIST-025-SLUI: Re-opening same raw VC/DC row hits cache without double-dividing')
                -- Already-normalized row (as from app.buildRecipeQuickLookRow) must NOT double-divide
                local preNorm = {}
                for k, v in pairs(ql.row) do preNorm[k] = v end
                provider.CloseQuickLook()
                local qlPre = provider.OpenQuickLook(preNorm, true, rec, { kind = 'recipe' })
                check(qlPre ~= nil and math.abs((qlPre.row.craftCost or 0) - 2000) < 0.01
                    and qlPre.row.batchCraftCost == rawVcRow.craftCost,
                    'LIST-025-SLUI: Already-normalized per_unit row is not double-divided')
                -- RefreshQuickLook preserves buyCaps even when host resolves to a plain row
                local refreshed = provider.RefreshQuickLook()
                check(refreshed == true and qlPre.buyCaps == buyCaps and qlPre.row.reagentBuyCaps == buyCaps,
                    'LIST-025-SLUI: RefreshQuickLook preserves reagentBuyCaps')
                -- + Add to Cart forwards buyCaps from hud.buyCaps / row.reagentBuyCaps
                local fakeQty = 0
                app.getRecipeShoppingQty = function() return fakeQty end
                app.adjustRecipeShoppingQty = function(_, delta, opts)
                    capturedAddOpts = opts
                    fakeQty = fakeQty + (delta or 1)
                    return fakeQty
                end
                qlPre.addButton:Click('LeftButton')
                check(capturedAddOpts and capturedAddOpts.buyCaps == buyCaps,
                    'LIST-025-SLUI: QuickLook + Add to Cart forwards preserved reagentBuyCaps')
                -- titleHover tooltip displays normalized per-unit craftCost cleanly
                GameTooltip:Hide()
                qlPre.titleHover:GetScript('OnEnter')(qlPre.titleHover)
                local tipText = table.concat(GameTooltip._lines or {}, '\n')
                check(GameTooltip:IsShown() and tipText:find('Craft / AH Price', 1, true) ~= nil,
                    'LIST-025-SLUI: titleHover renders recipe tooltip on normalized VC/DC row')
                qlPre.titleHover:GetScript('OnLeave')(qlPre.titleHover)
                provider.CloseQuickLook()
                check(qlPre.buyCaps == nil and qlPre._rawRow == nil,
                    'LIST-025-SLUI: QuickLook OnHide clears buyCaps and _rawRow')
            end)
            app.adjustRecipeShoppingQty = origAdj
            app.getRecipeShoppingQty = origGetQty
            provider.CloseQuickLook()
            app.setTab('recipes')
            provider.Refresh(context); drain()
            if not ok25 then error(err25, 0) end
        end

        -- LIST-036-SLUI: AllItems syncEvaluationState + computeDatasetSig hash subCraft/outlier/profMap + Invalidate('skills')
        do
            local aiProv = ns.AllItems
            local aiModel = ns.AllItemsModel
            if aiProv and aiModel then
                local origStart = aiModel.Start
                local origDBSub = MerchantMasterDB.subCraftMode
                local origDBSubOv = MerchantMasterDB.subCraftOverrides
                local origDBOut = MerchantMasterDB.outlierPrices
                local startLog = {}
                local ok36, err36 = pcall(function()
                    aiProv.Invalidate()
                    app.setTab('all_items')
                    aiModel.Start = function(evalCtx, onProg, onDone, resumeState, onTier)
                        startLog[#startLog + 1] = {
                            subCraftMode = evalCtx and evalCtx.subCraftMode,
                            subCraftOverrides = evalCtx and evalCtx.subCraftOverrides,
                            outlierPrices = evalCtx and evalCtx.outlierPrices,
                            profMap = evalCtx and evalCtx.profMap,
                        }
                        local st = { completed = true, running = false, rows = {}, order = {} }
                        if onDone then onDone(st.rows) end
                        return function() end, st
                    end
                    local aiCtx = {
                        db = MerchantMasterDB,
                        econInfo = ns.CurrentEconomyInfo(),
                        profMap = { alchemy = 225 },
                        subCraftMode = 'smart',
                        subCraftOverrides = { [100] = 'buy' },
                        outlierPrices = { [200] = 5000 },
                        counts = {},
                        charKey = app.charKey,
                        defer = false,
                    }
                    aiProv.Refresh(aiCtx); drain()
                    check(#startLog == 1, 'LIST-036-SLUI: Initial AllItems Refresh runs 1 Start (got ' .. tostring(#startLog) .. ')')
                    check(startLog[1].subCraftMode == 'smart'
                        and type(startLog[1].subCraftOverrides) == 'table' and startLog[1].subCraftOverrides[100] == 'buy'
                        and type(startLog[1].outlierPrices) == 'table' and startLog[1].outlierPrices[200] == 5000
                        and type(startLog[1].profMap) == 'table' and startLog[1].profMap.alchemy == 225,
                        'LIST-036-SLUI: syncEvaluationState copies subCraftMode, subCraftOverrides, outlierPrices, profMap')
                    -- Unchanged Invalidate('skills') must NOT force full rebuild
                    aiProv.Invalidate('skills'); drain()
                    aiProv.Refresh(aiCtx); drain()
                    check(#startLog == 1, 'LIST-036-SLUI: Invalidate(skills) with unchanged profMap does not restart Start')
                    -- Skill-up in profMap + Invalidate('skills') triggers rebuild with updated profMap
                    aiCtx.profMap = { alchemy = 300 }
                    aiProv.Invalidate('skills'); drain()
                    aiProv.Refresh(aiCtx); drain()
                    check(#startLog == 2 and startLog[2].profMap and startLog[2].profMap.alchemy == 300,
                        'LIST-036-SLUI: Skill-up profMap change + Invalidate(skills) rebuilds AllItems with new skill level')
                    -- Changing subCraftMode triggers rebuild
                    aiCtx.subCraftMode = 'buy_all'
                    aiProv.Refresh(aiCtx); drain()
                    check(#startLog == 3 and startLog[3].subCraftMode == 'buy_all',
                        'LIST-036-SLUI: Changing subCraftMode invalidates AllItems dataset signature')
                    -- Changing subCraftOverrides triggers rebuild
                    aiCtx.subCraftOverrides = { [100] = 'craft' }
                    aiProv.Refresh(aiCtx); drain()
                    check(#startLog == 4 and startLog[4].subCraftOverrides and startLog[4].subCraftOverrides[100] == 'craft',
                        'LIST-036-SLUI: Changing subCraftOverrides invalidates AllItems dataset signature')
                    -- Changing outlierPrices triggers rebuild
                    aiCtx.outlierPrices = { [200] = 9000 }
                    aiProv.Refresh(aiCtx); drain()
                    check(#startLog == 5 and startLog[5].outlierPrices and startLog[5].outlierPrices[200] == 9000,
                        'LIST-036-SLUI: Changing outlierPrices invalidates AllItems dataset signature')
                end)
                aiModel.Start = origStart
                MerchantMasterDB.subCraftMode = origDBSub
                MerchantMasterDB.subCraftOverrides = origDBSubOv
                MerchantMasterDB.outlierPrices = origDBOut
                aiProv.Invalidate()
                app.setTab('recipes')
                provider.Refresh(context); drain()
                if not ok36 then error(err36, 0) end
            end
        end

        -- LIST-037-SLUI: DC avgDE uses avgDEBase (cell + tooltip + cache), Crafter planCrafts + post-OptimizePortfolio re-sort + no silent topOnly avgProfit override
        do
            local dcProv = ns.DisenchantCrafter
            local dcModel = ns.DisenchantCrafterModel
            if dcProv and dcModel then
                local origStart = dcModel.Start
                local origOpt = dcModel.OptimizePortfolio
                local origTopOnly = MerchantMasterDB.disenchantCrafterTopOnly
                local origSort = app.sortState.disenchant_crafter and { col = app.sortState.disenchant_crafter.col, asc = app.sortState.disenchant_crafter.asc } or nil
                local ok37, err37 = pcall(function()
                    app.setTab('disenchant_crafter')
                    local rowA = {
                        key = 'dc37_a', name = 'Alpha Craft', prof = 'tailoring', requiredSkill = 100,
                        craftCost = 1000, minDE = 1500, avgDEBase = 2000, avgDE = 2400, avgDEAS = 2400, maxDE = 3000,
                        arcaneSalvager = true, hasSalvagerBonus = true, deEligible = true, deSummary = 'Dust',
                        avgProfit = 1400, minProfit = 500, maxProfit = 2000, marginPct = 140,
                        profitableCrafts = 100, totalProfitCap = 140000, moatScore = 50,
                        moat = { tier = 'deep', short = 'Deep', badgeKind = 'pos' }, sourceLabel = 'Trainer', sourceBucket = 'trainer', craftAbility = {},
                    }
                    local rowB = {
                        key = 'dc37_b', name = 'Beta Craft', prof = 'tailoring', requiredSkill = 100,
                        craftCost = 1000, minDE = 1800, avgDEBase = 2500, avgDE = 3000, avgDEAS = 3000, maxDE = 3600,
                        arcaneSalvager = true, hasSalvagerBonus = true, deEligible = true, deSummary = 'Shard',
                        avgProfit = 2000, minProfit = 800, maxProfit = 2600, marginPct = 200,
                        profitableCrafts = 10, totalProfitCap = 20000, moatScore = 50,
                        moat = { tier = 'deep', short = 'Deep', badgeKind = 'pos' }, sourceLabel = 'Trainer', sourceBucket = 'trainer', craftAbility = {},
                    }
                    dcModel.Start = function(_, _, onDone)
                        local st = { completed = true, running = false, rows = { rowA, rowB }, order = {} }
                        if onDone then onDone(st.rows) end
                        return function() end, st
                    end
                    -- Plan gives rowA (lower avgProfit) rank 1 with 20 crafts / 30000 profit,
                    -- and rowB (higher avgProfit) rank 2 with 80 crafts / 90000 profit.
                    dcModel.OptimizePortfolio = function()
                        return {
                            recipeCount = 2,
                            totalCrafts = 100,
                            totalProfit = 120000,
                            totalSpend = 100000,
                            entries = {
                                { key = 'dc37_a', rank = 1, crafts = 20, profit = 30000, spend = 20000, row = rowA },
                                { key = 'dc37_b', rank = 2, crafts = 80, profit = 90000, spend = 80000, row = rowB },
                            },
                            byKey = {
                                dc37_a = { key = 'dc37_a', rank = 1, crafts = 20, profit = 30000, spend = 20000, row = rowA },
                                dc37_b = { key = 'dc37_b', rank = 2, crafts = 80, profit = 90000, spend = 80000, row = rowB },
                            },
                        }
                    end
                    dcProv.Invalidate()

                    -- 1. topOnly + avgProfit desc must keep avgProfit order (rowB 2000 > rowA 1400), NOT silent planRank order (rowA #1)
                    MerchantMasterDB.disenchantCrafterTopOnly = true
                    app.sortState.disenchant_crafter = { col = 'avgProfit', asc = false }
                    app.refresh(); drain()
                    local dcTbl = app.ui.disenchantCrafterTable
                    local colRows = dcTbl and dcTbl.scrollBox and dcTbl.scrollBox._dp and dcTbl.scrollBox._dp:GetCollection() or {}
                    check(#colRows == 2 and colRows[1].key == 'dc37_b' and colRows[2].key == 'dc37_a',
                        'LIST-037-SLUI: topOnly preserves avgProfit descending order instead of silently sorting by planRank')

                    -- 2. Bind rowA and verify Avg DE cell uses avgDEBase (20s) != Avg DE (AS) (24s), and Max Crafts shows planCrafts (20x)
                    local f1 = CreateFrame('Button', nil, dcTbl.scrollBox)
                    dcTbl.scrollBox._view._initFn(f1, rowA)
                    local cells = f1.cellGroup and f1.cellGroup.cellsByKey
                    local avgDETxt = plain(cells.avgDE.fs:GetText() or '')
                    local avgDEASTxt = plain(cells.avgDEAS.fs:GetText() or '')
                    local maxCraftsTxt = plain(cells.profitableCrafts.fs:GetText() or '')
                    check(avgDETxt ~= avgDEASTxt and avgDETxt == plain(ns.Theme.FormatMoneyText(2000, false, false, nil, 'table_disenchant_crafter')),
                        'LIST-037-SLUI: Avg DE cell renders avgDEBase (20s) distinct from Avg DE (AS) (24s), got ' .. avgDETxt .. ' vs ' .. avgDEASTxt)
                    check(maxCraftsTxt == '20x',
                        'LIST-037-SLUI: Max Crafts cell displays planCrafts (20x) alongside plan-overridden Profit Cap, got ' .. maxCraftsTxt)
                    -- Mutating avgDEBase invalidates cellValueCache
                    rowA.avgDEBase = 2100
                    dcTbl.scrollBox._view._initFn(f1, rowA)
                    local avgDETxt2 = plain(cells.avgDE.fs:GetText() or '')
                    check(avgDETxt2 == plain(ns.Theme.FormatMoneyText(2100, false, false, nil, 'table_disenchant_crafter')),
                        'LIST-037-SLUI: Mutating avgDEBase invalidates Crafter cellValueCache, got ' .. avgDETxt2)
                    -- Tooltip Disenchant EV line uses avgDEBase while Arcane Salvager EV uses avgDEAS
                    GameTooltip:Hide()
                    cells.name:GetScript('OnEnter')(cells.name)
                    local tipStr = plain(table.concat(GameTooltip._lines or {}, '\n'))
                    cells.name:GetScript('OnLeave')(cells.name)
                    check(tipStr:find('Disenchant EV', 1, true) ~= nil and tipStr:find('Arcane Salvager EV (+20%)', 1, true) ~= nil
                        and tipStr:find(avgDETxt2, 1, true) ~= nil and tipStr:find(avgDEASTxt, 1, true) ~= nil,
                        'LIST-037-SLUI: Disenchant Crafter tooltip shows distinct base DE EV and Arcane Salvager EV')

                    -- 3. Sorting by totalProfitCap and profitableCrafts re-sorts after OptimizePortfolio on plan values (rowB 90k/80x > rowA 30k/20x)
                    MerchantMasterDB.disenchantCrafterTopOnly = false
                    app.sortState.disenchant_crafter = { col = 'totalProfitCap', asc = false }
                    app.refresh(); drain()
                    colRows = dcTbl.scrollBox._dp:GetCollection()
                    check(#colRows == 2 and colRows[1].key == 'dc37_b' and colRows[2].key == 'dc37_a',
                        'LIST-037-SLUI: totalProfitCap desc re-sorts after OptimizePortfolio (planProfit 90k > 30k)')
                    app.sortState.disenchant_crafter = { col = 'profitableCrafts', asc = false }
                    app.refresh(); drain()
                    colRows = dcTbl.scrollBox._dp:GetCollection()
                    check(#colRows == 2 and colRows[1].key == 'dc37_b' and colRows[2].key == 'dc37_a',
                        'LIST-037-SLUI: profitableCrafts desc re-sorts after OptimizePortfolio (planCrafts 80x > 20x)')
                end)
                dcModel.Start = origStart
                dcModel.OptimizePortfolio = origOpt
                MerchantMasterDB.disenchantCrafterTopOnly = origTopOnly
                if origSort then app.sortState.disenchant_crafter = origSort end
                dcProv.Invalidate()
                app.setTab('recipes')
                provider.Refresh(context); drain()
                if not ok37 then error(err37, 0) end
            end
        end

        -- LIST-042-SLUI: sourceCost sorts via sourceCostSort & lazy Y/G/Gr writes back skillupSort and invalidates cellValues cache
        do
            local origFS = ns.SuperListModel.FilterSort
            local origSortCol, origSortAsc = app.sortState.recipes.col, app.sortState.recipes.asc
            local origMP = ns.MP
            local seenSortKey = nil
            local ok42, err42 = pcall(function()
                ns.SuperListModel.FilterSort = function(rList, f, s, ws, yb)
                    seenSortKey = s and s.key
                    return origFS(rList, f, s, ws, yb)
                end
                app.sortState.recipes.col = 'sourceCost'
                app.sortState.recipes.asc = true
                provider.Refresh(context); drain()
                check(seenSortKey == 'sourceCostSort',
                    'LIST-042-SLUI: sourceCost column aliases sort key to sourceCostSort (got ' .. tostring(seenSortKey) .. ')')
                -- Lazy Y/G/Gr threshold lookup writes back onto data and invalidates cached 'n/a'
                local fakeSpellID = 9876543
                local lazyRow = {
                    key = 'lazy_skillup_42', name = 'Lazy Threshold Recipe', prof = 'alchemy', spellID = fakeSpellID,
                    requiredSkill = 150, known = true, craftAbility = {}, sourceCost = {},
                }
                local savedBySpell = ns.MP and ns.MP.RECIPES_BY_SPELL and ns.MP.RECIPES_BY_SPELL[fakeSpellID]
                local savedBySpell2 = ns.MP and ns.MP.RECIPE_BY_SPELL and ns.MP.RECIPE_BY_SPELL[fakeSpellID]
                if ns.MP and ns.MP.RECIPES_BY_SPELL then ns.MP.RECIPES_BY_SPELL[fakeSpellID] = nil end
                if ns.MP and ns.MP.RECIPE_BY_SPELL then ns.MP.RECIPE_BY_SPELL[fakeSpellID] = nil end
                box._view._initFn(pool[1], lazyRow)
                local skCell = pool[1].cellGroup.cellsByKey.skillupSort
                check(plain(skCell.fs:GetText() or '') == 'n/a' and lazyRow.skillupSort == nil,
                    'LIST-042-SLUI: Before MerchantProfessor registers thresholds, Y/G/Gr caches as n/a')
                -- Now register thresholds on ns.MP and rebind same row object (no epoch bump!)
                local stubMP = {
                    RECIPES_BY_SPELL = { [fakeSpellID] = { id = fakeSpellID } },
                    GetEffectiveThresholds = function() return 150, 175, 195, 215 end,
                }
                ns.MP = stubMP
                box._view._initFn(pool[1], lazyRow)
                check(lazyRow.skillYellow == 175 and lazyRow.skillGreen == 195 and lazyRow.skillGray == 215 and lazyRow.skillupSort == 215,
                    'LIST-042-SLUI: Lazy Y/G/Gr lookup writes skillYellow/Green/Gray and skillupSort back onto row')
                check(plain(skCell.fs:GetText() or '') == '175/195/215',
                    'LIST-042-SLUI: cellValues cache invalidates on newly resolved skillGray without epoch bump (got ' .. tostring(plain(skCell.fs:GetText() or '')) .. ')')
                ns.MP = origMP
                if ns.MP and ns.MP.RECIPES_BY_SPELL then ns.MP.RECIPES_BY_SPELL[fakeSpellID] = savedBySpell end
                if ns.MP and ns.MP.RECIPE_BY_SPELL then ns.MP.RECIPE_BY_SPELL[fakeSpellID] = savedBySpell2 end
            end)
            ns.MP = origMP
            ns.SuperListModel.FilterSort = origFS
            app.sortState.recipes.col, app.sortState.recipes.asc = origSortCol, origSortAsc
            provider.Refresh(context); drain()
            if not ok42 then error(err42, 0) end
        end

        -- LIST-045-SLUI: ResolveDowHour nowTick parity, expandChart flat/odd-int Y-axis + No sample hover, AllItems 580x360 popover + demandSort heat tooltip
        do
            local origHasSnaps = ns.HasSnapshots
            local origGetStrip = ns.Pricing and ns.Pricing.GetItemHeatStrip24h
            local origResolveDow = ns.Pricing and ns.Pricing.ResolveDowHour
            local ok45, err45 = pcall(function()
                -- 1. ResolveDowHour overrides OS-local hour in applyDemandHeatLayout & showHeatCellTooltip
                local tzStrip = { hourly = {}, avgPrice = 1000, medianPrice = 1000, minPrice = 800, maxPrice = 1200, count = 24, tz = 'UTC', tzOffsetMin = 0 }
                for h = 0, 23 do tzStrip.hourly[h] = 800 + h * 10 end
                local stripID = 884501
                ns.HasSnapshots = function() return true end
                ns.Pricing.GetItemHeatStrip24h = function(id)
                    if id == stripID then return tzStrip end
                    return nil
                end
                ns.Pricing.ResolveDowHour = function(_, spec)
                    if spec == tzStrip then return 3, 5 end
                    return 3, 5
                end
                local rFrame = pool[1]
                local dCell = rFrame.cellGroup.cellsByKey.demandSort
                local origBind = dCell.heatStrip and dCell.heatStrip.Bind
                local boundNowHour = nil
                if dCell.heatStrip and origBind then
                    dCell.heatStrip.Bind = function(self, st, p, hr)
                        boundNowHour = hr
                        return origBind(self, st, p, hr)
                    end
                end
                local tzRow = {
                    key = 'list045_tz', name = 'TZ Heat Recipe', prof = 'alchemy', outputItemID = stripID,
                    known = true, listed = 5, demand = { heatBadge = '-' }, craftAbility = {}, sourceCost = {},
                }
                box._view._initFn(rFrame, tzRow)
                if dCell.heatStrip and origBind then dCell.heatStrip.Bind = origBind end
                check(boundNowHour == 5,
                    'LIST-045-SLUI: applyDemandHeatLayout passes Pricing.ResolveDowHour hour (5) to heatStrip:Bind, got ' .. tostring(boundNowHour))
                GameTooltip:Hide()
                dCell:GetScript('OnEnter')(dCell)
                local heatTip = table.concat(GameTooltip._lines or {}, '\n')
                dCell:GetScript('OnLeave')(dCell)
                check(heatTip:find('Now 05:00', 1, true) ~= nil,
                    'LIST-045-SLUI: showHeatCellTooltip matches ResolveDowHour (Now 05:00)')

                -- 2. QuickLook expandChart flat series, odd-span int series, and nil slot hover ('No sample')
                local qlSampleRow
                for _, cand in ipairs(all) do
                    if cand.recipe and cand.outputItemID and not cand.recipe.isEnchant then qlSampleRow = cand; break end
                end
                check(qlSampleRow ~= nil, 'LIST-045-SLUI: Found sample recipe for QuickLook chart checks')
                local origBuildQL = ns.RecipeStats.BuildQuickLook
                local mockMode = 'flat'
                ns.RecipeStats.BuildQuickLook = function()
                    local vals
                    if mockMode == 'flat' then
                        vals = { [1] = 10000, [4] = 10000, [7] = 10000 }
                    else
                        vals = { [1] = 2, [4] = nil, [7] = 3 }
                    end
                    local s = { values = vals, days = 2, count = 2, first = vals[1], last = vals[7], change = vals[7] - vals[1], pct = 0 }
                    return {
                        kind = 'recipe', title = qlSampleRow.name, window = '7d', slotCount = 7,
                        startDay = math.floor(time() / 86400) - 6, now = time(), made = 1,
                        output = s, cost = s, net = s, sales = s, listed = s, scroll = s, scrollListed = s,
                        movers = {},
                        overviewRows = {
                            { key = 'ahListed', label = 'AH listed', qtyText = 'AH', liveValue = vals[7],
                                valueKind = mockMode == 'flat' and 'money' or 'int', series = s, lowerIsBetter = true },
                        },
                    }
                end
                local prevWin = MerchantMasterDB.quickLookWindow
                MerchantMasterDB.quickLookWindow = '7d'
                provider.CloseQuickLook()
                local ql = provider.OpenQuickLook(qlSampleRow, true, qlSampleRow.recipe, { kind = 'recipe' })
                ql.overviewRows[1].expandBtn:Click('LeftButton')
                local ec = ql.expandChart
                check(ec:IsShown() and ec.axis[1]:GetText() == '' and ec.axis[2]:GetText() ~= '' and ec.axis[3]:GetText() == '',
                    'LIST-045-SLUI: Flat series blanks top and bottom Y-axis labels, keeping centered middle label')
                -- Hover unobserved slot 2 -> 'No sample'
                ec.hits[2]:GetScript('OnEnter')(ec.hits[2])
                check(ql.readout:IsShown() and (ql.dayReadout:GetText() or ''):find('|  No sample', 1, true) ~= nil,
                    'LIST-045-SLUI: Hovering nil slot displays No sample readout, got ' .. tostring(ql.dayReadout:GetText()))
                ec.hits[2]:GetScript('OnLeave')(ec.hits[2])
                -- Odd-span int series (low=2, high=3) -> top='3', mid='', bot='2' (no duplicate '3')
                mockMode = 'odd_int'
                provider.RefreshQuickLook()
                check(ec.axis[1]:GetText() == '3' and ec.axis[2]:GetText() == '' and ec.axis[3]:GetText() == '2',
                    string.format('LIST-045-SLUI: Odd-span int series blanks duplicate middle axis label (%s / %s / %s)',
                        tostring(ec.axis[1]:GetText()), tostring(ec.axis[2]:GetText()), tostring(ec.axis[3]:GetText())))
                ns.RecipeStats.BuildQuickLook = origBuildQL
                MerchantMasterDB.quickLookWindow = prevWin
                provider.CloseQuickLook()

                -- 3. AllItems heat popover opens at 580x360 with showCurve=true + skipInitialRedraw=true, and demandSort hover shows 24h Price Heat tooltip
                if ns.AllItems then
                    app.setTab('all_items')
                    local aiTbl = app.ui.allItemsTable
                    if aiTbl and aiTbl.scrollBox then
                        local aiRowFrame = (aiTbl.scrollBox._frames and aiTbl.scrollBox._frames[1]) or CreateFrame('Button', nil, aiTbl.scrollBox)
                        local aiData = {
                            key = 'ai45_item', itemID = stripID, outputItemID = stripID, name = 'TZ AllItem',
                            categoryLabel = 'Material', sourceLabel = 'Gather', demand = { heatBadge = '-' },
                        }
                        if aiTbl.scrollBox._view and aiTbl.scrollBox._view._initFn then
                            aiTbl.scrollBox._view._initFn(aiRowFrame, aiData)
                        end
                        local aiDCell = aiRowFrame.cellGroup and aiRowFrame.cellGroup.cellsByKey and aiRowFrame.cellGroup.cellsByKey.demandSort
                        check(aiDCell ~= nil, 'LIST-045-SLUI: AllItems row exposes demandSort cell')
                        GameTooltip:Hide()
                        aiDCell:GetScript('OnEnter')(aiDCell)
                        local aiHeatTip = table.concat(GameTooltip._lines or {}, '\n')
                        aiDCell:GetScript('OnLeave')(aiDCell)
                        check(aiHeatTip:find('24h Price Heat', 1, true) ~= nil and aiHeatTip:find('Now 05:00', 1, true) ~= nil,
                            'LIST-045-SLUI: AllItems demandSort hover displays 24h Price Heat tooltip with ResolveDowHour')
                        aiDCell:Click('LeftButton')
                        local aiPop = ns.AllItems.GetHeatPopover and ns.AllItems.GetHeatPopover()
                        check(aiPop ~= nil and aiPop:IsShown() and aiPop:GetWidth() == 580 and aiPop:GetHeight() == 360,
                            'LIST-045-SLUI: AllItems heat popover opens at 580x360')
                        check(aiPop.drawer and aiPop.drawer._showCurve == true,
                            'LIST-045-SLUI: AllItems heat popover keeps showCurve=true')
                        ns.AllItems.CloseHeatPopover()
                    end
                end
            end)
            ns.HasSnapshots = origHasSnaps
            if ns.Pricing then
                ns.Pricing.GetItemHeatStrip24h = origGetStrip
                ns.Pricing.ResolveDowHour = origResolveDow
            end
            app.setTab('recipes')
            provider.Refresh(context); drain()
            if not ok45 then error(err45, 0) end
        end
    end

    app.panel:Hide()
end

print(string.format('WP6 MEASURE cold_ms=%.3f callback_max_ms=%.3f warm_ms=%.3f pool=%d rows=%d',cold,maxCallback,warm,#pool,#all))
print('WP6 UI: '..n..' assertions, 0 failures')
