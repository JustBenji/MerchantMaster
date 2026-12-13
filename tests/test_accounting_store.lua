-- Standalone accounting persistence contracts; all identities and money are synthetic.
local root = (((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./") .. "../")
local now, char, econ = 1794484800, "Normal-Horde-Forever-Tester", "Normal-Horde"
time = function() return now end; date = os.date
local host = {app={charKey=char}, DetectActiveEconomy=function() return econ end,
    GetItemMarketPrice=function() return 25 end, ItemName=function(id) return id==1 and 'Herb,"Rare"\nleaf' or ('Item '..id) end}
MerchantMasterAPI={ns=host}; MerchantMasterDB={chars={[char]={}},itemIDs={}}
assert(loadfile(root.."Analytics/Store.lua"))("MerchantMaster",host)
local S=host.Analytics.Store
local assertions, cases = 0, 0
local function check(v,msg) assertions=assertions+1; assert(v,msg) end
local function fresh() MerchantMasterLedgerDB={}; TradeSkillMasterDB=nil; S.Init(); return S.db end
local function rows() local out={}; S.IterDays(nil,nil,function(_,r) for _,v in ipairs(r) do out[#out+1]=v end end); return out end
local function add(typ,id,qty,total,t,extra) return S.Append({type=typ,itemID=id,qty=qty,total=total,time=t or now,unit=qty>0 and math.abs(total)/qty or 0,extra=extra}) end
local function test(name,fn) fresh(); fn(); cases=cases+1; print('PASS '..name) end

test('legacy TSM importer/reconciler removed while passive historical tsm rows load and replay',function()
    check(S.SeedTSM==nil and S.ReconcileTSMSales==nil,'SeedTSM and ReconcileTSMSales removed in pure standalone mode')
    MerchantMasterLedgerDB={schema=1,seed={tsm={at=now-86400,imported=2}},basis={[econ]={[1]={qty=2,avg=10}}},days={[S.DayKey(now-86400)]={r={
        {time=now-86400,char=char,econ=econ,type='AH_BUY',itemID=1,qty=4,unit=10,total=-40,where='Auction House',extra={tsm=1,seller='Seller'}},
        {time=now-86300,char=char,econ=econ,type='AH_SELL',itemID=1,qty=2,unit=100,total=190,cogs=20,where='Auction House',extra={tsm=1,gross=200,fee=10,buyer='Buyer'}},
    }}}}
    S.Init()
    local list=rows()
    check(#list==2 and list[1].extra.tsm==1 and list[2].extra.tsm==1,'passive historical extra.tsm rows load cleanly')
    check(list[2].total==190 and list[2].extra.buyer=='Buyer' and list[1].extra.seller=='Seller','historical counterparties and totals preserved')
    check(S.db.schema==1,'schema remains rollback compatible')
end)

test('normalized buys and sales feed basis, cash and item metadata',function()
    for _,typ in ipairs({'COD_BUY','TRADE_BUY','VENDOR_BUYBACK'}) do add(typ,1,2,-100,now-100) end
    local sold=add('COD_SELL',1,2,160,now,{fee=10,buyer='Buyer',variant='suffix:7'})
    check(sold.cogs==100,'COD consumes known basis')
    check(S.Basis(econ,1)==4,'new buy types build shared basis')
    local roll=S.db.roll[S.DayKey()][char][1]
    check(roll.bought==6 and roll.spent==300 and roll.sold==2 and roll.gross==170 and roll.fee==10,'rollups cover normalized trade types')
    local meta=S.db.itemStats[econ][1]
    check(meta.minBuy==50 and meta.maxBuy==50 and meta.lastBuyTs==now-100,'buy price bounds')
    check(meta.lastSoldTo=='Buyer' and meta.lastSoldTs==now,'last-sale metadata')
    check(meta.variants['suffix:7'].lastSoldTo=='Buyer','variant stats alongside base item')
    add('REPAIR',0,0,-30); add('POSTAGE',0,0,-5); add('MONEY_TRANSFER',0,0,100); add('OTHER_INCOME',0,0,7); add('OTHER_EXPENSE',0,0,-2)
    check(S.db.stats.recon[char].recorded==-70,'all cash changes reconcile')
    local log=add('AUCTION_LOG',0,0,900,nil,{nonCash=true}); check(log.total==0 and S.db.stats.recon[char].recorded==-70,'operational log never adds ledger cash')
end)

test('expiry counters reset on chronological sale and ignore older returns',function()
    add('AH_EXPIRE',1,2,0,now-10); add('AH_CANCEL',1,1,0,now-9)
    local m=S.db.itemStats[econ][1]; check(m.expSinceSale==2 and m.canSinceSale==1,'returns tracked')
    add('TRADE_SELL',1,1,50,now); check(m.expSinceSale==0 and m.canSinceSale==0,'trade sale resets counts')
    add('AH_EXPIRE',1,3,0,now-8); check(m.expSinceSale==0,'out of order return does not resurrect counter')
end)

test('stable IDs survive packed format, legacy data and CSV escaping',function()
    local a=add('TRADE_BUY',1,2,-100,now-86400,{seller='A,"B"',mixed=false,[7]=true,time='extra'})
    local b=add('ADJUST',0,0,0,now-86400,{mixed=0}); b.ref=''
    local id=a.extra.eid; check(type(id)=='string' and id~=b.extra.eid,'stable unique identity')
    local packed=S.PackDay(S.DayKey(now-86400)); local decoded=S.UnpackDayString(packed)
    check(decoded[1].extra.eid==id and decoded[1].extra[7] and decoded[2].ref=='','MM1 metadata preserves types')
    check(S.UnpackDayString('123,C,Normal-Horde,ADJUST,W,0,1,0,-1,,,x=n:1')[1].extra.x==1,'legacy CSV remains readable')
    local csv=S.Export({type='buys',itemID=1,search='rare'})
    check(csv:sub(1,14)=='time,date,char','CSV header')
    check(csv:find('"Herb,""Rare""\nleaf"',1,true) and csv:find('"A,""B"""',1,true),'CSV escaped names and counterparties')
    check(S.Export({type='sells'}):find('\n')==nil,'empty selection is header only')
end)

test('packed edit replays later sales, lots, cash and metadata',function()
    local buy=add('AH_BUY',1,10,-1000,now-172800)
    add('AH_POST',1,4,-20,now-86400,{auctionID=77,name='Herb'})
    local sale=add('AH_SELL',1,4,760,now,{gross=800,fee=40,buyer='Old'})
    check(sale.cogs==400 and S.Basis(econ,1)==6,'initial basis')
    local day=S.DayKey(buy.time); S.PackDay(day)
    local result=S.Correct(buy.extra.eid,{action='edit',total=-2000,unit=200})
    check(result.ok and S.db.days[day].s~=nil,'packed day edited and repacked')
    local r=rows(); check(r[#r].cogs==800,'later sale COGS replayed')
    local qty,avg=S.Basis(econ,1); check(qty==6 and avg==200,'remaining weighted basis replayed')
    check(#S.Lots(char,1)==0 and S.db.roll[S.DayKey()][char][1].cogs==800,'lots and rollups replayed')
    check(S.db.stats.recon[char].recorded==-1260,'cash reconciliation rebuilt')
    check(S.Correct(sale.extra.eid,{action='delete'}).ok,'sale deleted')
    check(S.Basis(econ,1)==10 and S.Lots(char,1)[1].qty==4,'deletion restores basis and open lot')
    check(S.db.itemStats[econ][1].lastSoldTs==nil,'deleted sale metadata removed')
    check(not S.Correct('missing',{action='delete'}).ok,'unknown ID rejected')
    check(not S.Correct(buy.extra.eid,{action='edit',qty=-1}).ok,'invalid edit rejected before mutation')
end)

test('prune preview and repeated prune preserve aggregate and basis continuity',function()
    local d1, d2 = S.DayKey(now-172800), S.DayKey(now-86400)
    add('AH_BUY',1,10,-1000,now-172800); add('TRADE_SELL',1,2,400,now-86400)
    S.AddLoot(2,'Mob','Test',3,{time=now-172800})
    local cutoff=S.DayKey(now)
    S.SaveSnapshot(char,d1,{gold=123,econ=econ})
    S.SaveSnapshot(char,cutoff,{gold=456,econ=econ})
    local version=S.version; local p=S.PreviewPrune(cutoff)
    check(p.daysToPrune==2 and p.rowsToPrune==2 and p.rollDaysToFold==2 and p.snapsToPrune==1,'preview exact counts')
    check(p.estBytesBefore>p.estBytesAfter and S.version==version,'preview estimates without mutation')
    local qty,avg=S.Basis(econ,1); local result=S.PruneBefore(cutoff)
    check(result.ok and next(S.db.days)==nil and S.db.loot[d1]==nil,'raw days and loot removed')
    check(S.db.roll[d1]==nil and S.db.roll[d2]==nil and S.db.roll[S.ARCHIVE_DAY]==S.db.archivedRoll,'pre-cutoff roll days pruned and folded into archive day')
    check(S.db.archivedRoll[char][1].bought==10 and S.db.archivedRoll[char][1].sold==2,'archive preserves all-time aggregates')
    check(S.Basis(econ,1)==qty and select(2,S.Basis(econ,1))==avg,'pruning retains basis')
    check(S.db.snaps[char][d1]==nil and S.db.snaps[char][cutoff] and S.db.snaps[char][cutoff].gold==456,'pre-cutoff snapshots pruned while cutoff snapshot survives')
    check(S.db.archivedLoot[char]['2|Mob|Test']==3,'all-time loot aggregate survives')
    S.PruneBefore(cutoff); check(S.db.archivedRoll[char][1].sold==2,'repeated prune does not refold')
    local later=add('TRADE_SELL',1,1,300,now)
    check(S.Correct(later.extra.eid,{action='edit',qty=2,total=600}).ok,'correction after prune uses checkpoint')
    check(S.Basis(econ,1)==6,'archived basis checkpoint survives correction')
end)

test('grouped presentation conserves raw identities and exact cash',function()
    local a=add('TRADE_BUY',1,2,-100,now-200,{seller='Seller',fee=1})
    local b=add('TRADE_BUY',1,3,-150,now-100,{seller='Seller',fee=2})
    add('TRADE_BUY',1,1,-50,now+301,{seller='Seller'})
    local grouped=S.CoalesceRows(rows())
    check(#grouped==2 and grouped[1].qty==5 and grouped[1].total==-250 and grouped[1].fee==3,'grouped totals')
    check(#grouped[1].rawEventIDs==2 and grouped[1].rawEventIDs[1]==a.extra.eid and grouped[1].rawEventIDs[2]==b.extra.eid,'raw event identities retained')
    check(#rows()==3 and a.qty==2,'raw ledger unchanged')
end)

test('portable transfer deterministic, duplicate safe and validates before mutation',function()
    assert(loadfile(root..'Analytics/Transfer.lua'))('MerchantMaster',host)
    local T=host.Analytics.Transfer
    add('TRADE_BUY',1,3,-150,now-1,{seller='Seller'}); add('TRADE_SELL',1,1,90,now,{buyer='Buyer'})
    local payload=T.ExportBundle({}); check(payload:sub(1,5)=='MMX1:' and payload==T.ExportBundle({}),'deterministic export')
    fresh(); local r=T.Import(payload); check(r.ok and r.imported==2 and r.skipped==0,'new account import')
    local second=T.Import(payload); check(second.ok and second.imported==0 and second.skipped==2 and #rows()==2,'duplicate origins skipped')
    for _,bad in ipairs({'',payload:sub(1,-2),payload..'x',payload:gsub('MMX1:','MMX2:',1),'MMX1:1:0:x'}) do
        local call,result=pcall(T.Import,bad); check(call and not result.ok and #rows()==2,'malformed transfer rejected atomically')
    end
end)

test('pre-retention transfers are rejected before database mutation',function()
    assert(loadfile(root..'Analytics/Transfer.lua'))('MerchantMaster',host); local T=host.Analytics.Transfer
    add('AH_BUY',1,10,-1000,now-120*86400); add('AH_SELL',1,2,400,now-120*86400)
    add('AH_BUY',1,1,-300,now)
    local payload=T.ExportBundle({}); local current=T.ExportBundle({period='today'})
    fresh(); add('AH_BUY',1,10,-1000,now-120*86400); add('AH_SELL',1,2,400,now-120*86400)
    local cutoff=S.DayKey(now-90*86400); check(S.PruneBefore(cutoff).ok,'historical rows pruned')
    S.db.stats.importedOrigins=nil; S.db.stats.originID=nil
    local database,stats,version=S.db,S.db.stats,S.version
    local function copy(value)
        if type(value)~='table' then return value end
        local out={}; for key,child in pairs(value) do out[key]=copy(child) end; return out
    end
    local function same(a,b)
        if type(a)~='table' or type(b)~='table' then return a==b end
        for key,value in pairs(a) do if not same(value,b[key]) then return false end end
        for key in pairs(b) do if a[key]==nil then return false end end
        return true
    end
    local snapshot=copy(database)
    local qty,avg=S.Basis(econ,1)
    local rejected=T.Import(payload)
    check(not rejected.ok and rejected.err=='bundle contains transactions before pruned retention cutoff ('..cutoff..')'
        and rejected.imported==0 and rejected.skipped==0,'pre-retention import rejected with exact cutoff')
    check(S.db==database and S.db.stats==stats and S.version==version and next(S.db.days)==nil,'rejection leaves database identity, version and raw rows unchanged')
    check(stats.importedOrigins==nil and stats.originID==nil,'rejection does not initialize origin or dedupe metadata')
    check(same(database,snapshot),'rejection preserves the complete database value')
    check(S.Basis(econ,1)==qty and select(2,S.Basis(econ,1))==avg,'rejection leaves basis unchanged')
    for i=1,2 do
        check(S.Rebuild().ok,'rebuild after rejected import succeeds')
        check(S.db.roll[S.DayKey(now-120*86400)]==nil,'pruned roll day stays removed across rebuild')
        local roll=S.db.roll[S.ARCHIVE_DAY][char][1]
        check(roll.bought==10 and roll.spent==1000 and roll.sold==2,'rebuild cannot inflate archived totals')
    end
    check(T.Import(current).imported==1,'retained-day transactions may still import')
    local mixed=T.Import(payload)
    check(not mixed.ok and mixed.imported==0 and mixed.skipped==1 and #rows()==1,'rejection reports duplicates while appending no pending rows')
end)

test('future schemas remain read only',function()
    MerchantMasterLedgerDB={schema=2}; S.Init(); check(S.readOnly and S.Append({type='REPAIR',total=-1})==nil,'unknown future schema protected')
end)
test('replay preserves quest inputs, crafted inputs, loot cash and external basis ordering',function()
    add('AH_BUY',1,4,-400,now-2)
    add('WRIT_TURNIN',1,1,0,now-1,{reqItemID=0,reqQty=0})
    add('CRATE_TURNIN',1,1,0,now,{bundles={{itemID=1,qty=1}}})
    S.AddBasis(econ,2,2,80)
    add('CRAFT',3,1,0,now,{reagents={{itemID=2,qty=1}}})
    S.AddLoot(0,'Money','Test',7)
    local fix=add('ADJUST',0,0,1,now)
    S.AddBasis(econ,3,1,60)
    check(S.Correct(fix.extra.eid,{action='delete'}).ok,'correction succeeds')
    check(S.Basis(econ,1)==1 and S.Basis(econ,2)==1 and S.Basis(econ,3)==2,'writ/crate/craft inputs consumed exactly once')
    check(select(2,S.Basis(econ,3))==50,'external basis after same-time craft retains order')
    check(S.db.stats.recon[char].recorded==-393,'loot cash retained in reconciliation')
end)
test('same-second reconciliation checkpoint excludes already settled cash',function()
    S.InitRecon(char,1000); add('REPAIR',0,0,-10); S.ReconcileGold(char,990)
    local row=add('REPAIR',0,0,-20)
    check(S.Correct(row.extra.eid,{action='edit',total=-30}).ok,'repair corrected')
    check(S.db.stats.recon[char].recorded==-30,'cash before checkpoint not counted again')
end)
test('auction reconciliation remains closed through later correction',function()
    add('AH_POST',1,1,-10,now-100,{auctionID=77}); S.PruneMissingLots(char,{}, {},now)
    local repair=add('REPAIR',0,0,-20)
    check(S.Correct(repair.extra.eid,{action='edit',total=-30}).ok,'repair corrected after AH reconciliation')
    check(#S.Lots(char,1)==0,'missing auction stays closed')
end)
test('historical corrections recompute downstream COGS on pre-existing tsm-flagged rows',function()
    MerchantMasterLedgerDB={schema=1,seed={tsm={at=now}},basis={[econ]={[1]={qty=1,avg=100}}},days={[S.DayKey(now-100)]={r={
        {time=now-100,char=char,econ=econ,type='AH_BUY',itemID=1,qty=2,unit=100,total=-200,where='Auction House',extra={tsm=1,seller='Seller'}},
        {time=now-90,char=char,econ=econ,type='AH_SELL',itemID=1,qty=1,unit=300,total=285,cogs=100,where='Auction House',extra={tsm=1,gross=300,fee=15,buyer='Buyer'}},
    }}}}
    S.Init()
    local list=rows(); check(list[2].cogs==100,'initial historical cost')
    check(S.Correct(S.DayKey(now-100)..':1',{action='edit',total=-400,unit=200}).ok,'historical buy corrected')
    check(rows()[2].cogs==200,'historical downstream cost recalculated')
    check(select(2,S.Basis(econ,1))==200,'remaining basis recalculated')
end)
test('legacy upgrade preserves unjournaled loot basis during corrections',function()
    MerchantMasterLedgerDB={schema=1,days={[S.DayKey()]={r={{time=now,char=char,econ=econ,type='REPAIR',itemID=0,qty=0,unit=0,total=-10,where='Vendor',extra={}}}}},
        basis={[econ]={[2]={qty=3,avg=0}}},loot={[S.DayKey()]={[char]={['2|Mob|Test']=3}}}}
    S.Init(); check(S.Correct(S.DayKey()..':1',{action='edit',total=-20}).ok,'legacy correction succeeds')
    check(S.Basis(econ,2)==3,'legacy unjournaled loot retained')
end)
test('transfer origins are distinct from local identities and preserve equal-time order',function()
    assert(loadfile(root..'Analytics/Transfer.lua'))('MerchantMaster',host); local T=host.Analytics.Transfer
    for i=1,8 do add('ADJUST',0,0,i) end
    add('AH_BUY',1,2,-200); local sale=add('AH_SELL',1,1,300)
    local payload=T.ExportBundle({itemID=1})
    local own=T.Import(payload); check(own.ok and own.imported==0 and own.skipped==2,'self-import skipped')
    fresh(); check(T.Import(payload).imported==2,'new account accepts bundle')
    local list=rows(); check(list[2].type=='AH_SELL' and list[2].cogs==100 and S.Basis(econ,1)==1,'same-time ordering survives e9/e10')
    local localRow=add('REPAIR',0,0,-5); check(localRow.extra.eid~=list[1].extra.eid,'imported and local event IDs distinct')
    check(S.Correct(localRow.extra.eid,{action='delete'}).ok and #rows()==2,'local correction targets correct event')
end)
test('separate older transfer bundle recomputes an already imported sale',function()
    assert(loadfile(root..'Analytics/Transfer.lua'))('MerchantMaster',host); local T=host.Analytics.Transfer
    add('AH_BUY',1,2,-200,now-100); add('AH_SELL',1,1,300,now)
    local buy=T.ExportBundle({type='buys'}); local sell=T.ExportBundle({type='sells'})
    fresh(); check(T.Import(sell).imported==1 and rows()[1].cogs==25,'sale starts estimated')
    check(T.Import(buy).imported==1,'older buy imported')
    local list=rows(); check(list[2].cogs==100 and S.Basis(econ,1)==1,'cross-bundle replay repairs sale basis')
end)
test('transfer append failure restores database and notifications atomically',function()
    assert(loadfile(root..'Analytics/Transfer.lua'))('MerchantMaster',host); local T=host.Analytics.Transfer
    add('AH_BUY',1,2,-200,now-100); add('AH_SELL',1,1,300,now)
    local payload=T.ExportBundle({}); fresh(); local original=S.Append; local calls=0; local originalRoot=S.db; local v=S.version
    S.Append=function(row) calls=calls+1; if calls==2 then error('synthetic append failure') end; return original(row) end
    local ok,result=pcall(T.Import,payload); S.Append=original
    check(ok and not result.ok and result.imported==0,'import errors returned as failed result')
    check(S.db==originalRoot and MerchantMasterLedgerDB==originalRoot and #rows()==0 and next(S.db.basis)==nil,'rollback preserves root identity and all data')
    check(S.version==v and not S._appending and next(S.db.stats.importedOrigins)==nil,'rollback restores flags and dedupe')
end)
test('destroyed basis conserves copper and retains allocation weights through corrections',function()
    local buy=add('AH_BUY',1,1,-1,now-2)
    local destroyed=add('DESTROY',1,1,0,now-1,{spellID=13262,outputs='2:1:1;3:1:1',nonCash=true})
    check(destroyed.cogs==1 and S.Basis(econ,1)==0,'known source basis consumed')
    check(select(2,S.Basis(econ,2))==0 and select(2,S.Basis(econ,3))==1,'last output receives exact copper remainder')
    check(S.Correct(buy.extra.eid,{action='edit',total=-100,unit=100}).ok,'source buy corrected')
    check(select(2,S.Basis(econ,2))==50 and select(2,S.Basis(econ,3))==50,'original weights retained rather than rounded allocation')
    local sum=select(2,S.Basis(econ,2))+select(2,S.Basis(econ,3)); check(sum==100,'output basis conserves corrected cost')
end)
test('unmodified Model all-time totals survive raw retention',function()
    assert(loadfile(root..'Analytics/Model.lua'))('MerchantMaster',host); local M=host.Analytics.Model
    add('AH_BUY',1,4,-400,now-86400); add('AH_SELL',1,2,600,now-86400,{gross=600,fee=0})
    S.AddLoot(2,'Mob','Test',3,{time=now-86400}); S.AddLoot(0,'Money','Test',7,{time=now-86400})
    local before=M.Compute('overview',{period='all',knownCostOnly=false})
    check(S.PruneBefore(S.DayKey()).ok,'raw retention succeeds')
    M.Invalidate(); local after=M.Compute('overview',{period='all',knownCostOnly=false})
    check(after.kpis.profit==before.kpis.profit and after.kpis.salesGross==before.kpis.salesGross,'existing Model profit and revenue continuous')
    check(after.kpis.lootValue==before.kpis.lootValue,'existing Model all-time loot value continuous')
    M.Invalidate(); local recent=M.Compute('overview',{period='today',knownCostOnly=false})
    check(recent.kpis.lootValue==0,'archive does not enter recent periods')
    check(M.Compute('ledger',{period='all',knownCostOnly=false}).rows~=nil,'legacy ledger safely reads aggregate projection')
end)
test('same-time accounts have distinct portable origins without client random API',function()
    assert(loadfile(root..'Analytics/Transfer.lua'))('MerchantMaster',host); local T=host.Analytics.Transfer
    add('REPAIR',0,0,-10); local a=T.ExportBundle({})
    fresh(); add('REPAIR',0,0,-20); local b=T.ExportBundle({})
    fresh(); check(T.Import(a).imported==1 and T.Import(b).imported==1,'different accounts do not collide at same second')
    check(#rows()==2,'both distinct histories imported')
end)
test('legacy opening inference reverses surviving external basis journal',function()
    MerchantMasterLedgerDB={schema=1,basis={[econ]={[3]={qty=3,avg=260/3}}},
        days={[S.DayKey()]={r={
            {time=now-2,char=char,econ=econ,type='CRAFT',itemID=3,qty=1,unit=0,total=0,cogs=100,where='Craft',extra={}},
            {time=now,char=char,econ=econ,type='ADJUST',itemID=0,qty=0,unit=0,total=1,where='Test',extra={}},
        }}},basisEvents={{time=now-1,econ=econ,itemID=3,qty=2,paid=160,order=1}}}
    S.Init(); check(S.Correct(S.DayKey()..':2',{action='delete'}).ok,'legacy correction with surviving journal succeeds')
    check(S.Basis(econ,3)==3 and math.abs(select(2,S.Basis(econ,3))-260/3)<0.00001,'external journal not counted twice')
end)
test('legacy historical seed residual follows corrected purchase price',function()
    MerchantMasterLedgerDB={schema=1,seed={tsm={at=now}},basis={[econ]={[1]={qty=1,avg=100}}},days={[S.DayKey()]={r={
        {time=now-2,char=char,econ=econ,type='AH_BUY',itemID=1,qty=2,unit=100,total=-200,where='AH',extra={tsm=1}},
        {time=now-1,char=char,econ=econ,type='AH_SELL',itemID=1,qty=1,unit=300,total=285,cogs=100,where='AH',extra={tsm=1,gross=300,fee=15}},
    }}}}
    S.Init(); check(S.Correct(S.DayKey()..':1',{action='edit',total=-400,unit=200}).ok,'legacy TSM buy corrected')
    check(rows()[2].cogs==200 and select(2,S.Basis(econ,1))==200,'legacy seeded residual follows historical price edit')
end)
test('legacy quest turn-ins consume inputs again after purchase correction',function()
    for _,typ in ipairs({'WRIT_TURNIN','CRATE_TURNIN'}) do
        MerchantMasterLedgerDB={schema=1,basis={[econ]={[1]={qty=1,avg=100}}},days={[S.DayKey()]={r={
            {time=now-2,char=char,econ=econ,type='AH_BUY',itemID=1,qty=2,unit=100,total=-200,where='AH',extra={}},
            {time=now-1,char=char,econ=econ,type=typ,itemID=1,qty=1,unit=0,total=0,cogs=100,where='Quest',extra={reqItemID=0,reqQty=0}},
        }}}}
        S.Init(); check(S.Correct(S.DayKey()..':1',{action='edit',total=-400,unit=200}).ok,'legacy quest purchase corrected')
        check(S.Basis(econ,1)==1 and rows()[2].cogs==200,'legacy quest consumes corrected input basis')
    end
end)
test('accounting generations distinguish wealth from every accounting mutation',function()
    local notify=S.onChange; local kinds={}
    S.onChange=function(_,kind) kinds[#kinds+1]=kind end
    local function mutation(fn,label)
        local before=S.accountingVersion; fn(); check(S.accountingVersion>before,label..' advances accounting generation')
    end
    mutation(function() add('AH_BUY',1,5,-500) end,'transactions and coverage')
    local before,legacy=S.accountingVersion,S.version
    S.SaveSnapshot(char,S.DayKey(),{gold=100,items=20,listed=0})
    check(S.accountingVersion==before and S.version>legacy,'wealth advances only compatibility version')
    check(kinds[#kinds]=='snapshot','wealth subscribers receive snapshot kind')
    mutation(function() S.AddBasis(econ,1,1,100) end,'external basis additions')
    mutation(function() S.ConsumeBasis(econ,1,1) end,'external basis consumption')
    mutation(function() S.PostLot(char,econ,1,1,200,5,now-120,'Item',42) end,'external lots')
    mutation(function() S.PruneMissingLots(char,{},{}) end,'lot pruning')
    mutation(function() S.Rebuild() end,'replay')
    mutation(function() S.RecordError('AH_BUY','synthetic') end,'capture error state')
    mutation(function() S.ResetErrors() end,'disabled-state reset')
    check(kinds[#kinds]=='accounting','accounting subscribers receive accounting kind')
    S.onChange=notify
end)
test('random-enchant suffix fallback resolves without TSM while exact base items with of stay intact',function()
    local oldMap=host.ITEM_IDS_BY_NAME
    local oldInstant=_G.GetItemInfoInstant
    local oldCItem=_G.C_Item
    TradeSkillMasterDB=nil
    host.ITEM_IDS_BY_NAME={
        ['Green Lens']=10504,
        ['Flask of Supreme Power']=13512,
        ['Flask']=99999,
        ['Ring of Protection']=99123,
    }
    _G.GetItemInfoInstant=nil; _G.C_Item=nil
    check(S.ResolveItemIDByName(char,'Flask of Supreme Power')==13512,'exact match resolves Flask of Supreme Power without suffix stripping')
    check(S.ResolveItemIDByName(char,'Green Lens of the Eagle')==10504,'of the ... suffix strips cleanly to Green Lens 10504 without TSM')
    check(S.ResolveItemIDByName(char,'Green Lens of Stamina')==10504,'of ... suffix strips cleanly to Green Lens 10504 without TSM')
    check(S.ResolveItemIDByName(char,'Ring of Protection of the Owl')==99123,'multi-of base item strips only trailing random-enchant suffix')
    host.ITEM_IDS_BY_NAME={}
    _G.GetItemInfoInstant=function(nm) if nm=='Green Lens' then return 10504 end end
    S.Init()
    check(S.ResolveItemIDByName(char,'Green Lens of the Bear')==10504,'suffix fallback resolves through GetItemInfoInstant when catalog misses')
    _G.GetItemInfoInstant=nil
    S.IndexItemName('Green Lens of the Whale',10504)
    check(S.ResolveItemIDByName(char,'Green Lens of the Whale')==10504,'fast suffixed name index resolves immediately')
    -- Non-recipe multi-"of" BoE sibling suffix resolves via persisted variant lot.baseName after /reload (empty suffixedNameIndex, no catalog, no TSM)
    S.PostLot(char,econ,77777,1,25000,150,now-3600,'Wand of Eventide of the Eagle',9901,'Wand of Eventide')
    -- Normal non-variant "X of Y" lot MUST NOT hijack unrelated "X of Z" items or poison suffixedNameIndex!
    S.PostLot(char,econ,13452,1,45000,150,now-3600,'Elixir of Mongoose',9902)
    S.Init() -- simulates /reload wiping in-memory suffixedNameIndex while keeping DB.lots
    check(S.ResolveItemIDByName(char,'Wand of Eventide of the Owl')==77777,'non-recipe BoE sibling suffix resolves from persisted variant lot.baseName after reload without TSM')
    check(S.ResolveItemIDByName(char,'Elixir of Forever Power')==0,'unrelated Elixir of Mongoose lot cannot hijack Elixir of Forever Power')
    check(S.suffixedNameIndex['Elixir of Forever Power']==nil,'failed unrelated lookup does not poison suffixedNameIndex')
    check(S.ResolveItemIDByName(char,'Elixir of Mongoose')==13452,'exact match on Elixir of Mongoose lot still resolves to 13452')
    host.ITEM_IDS_BY_NAME=oldMap
    _G.GetItemInfoInstant=oldInstant
    _G.C_Item=oldCItem
end)
test('CloseUnits matches suffixed AH_SELL by lot.name before FIFO',function()
    add('AH_POST',10504,1,-150,now-5400,{name='Green Lens of the Whale',variant='Green Lens of the Whale',auctionID=901})
    -- Set posted unit prices equal (17000c) at distinct timestamps: Whale @ T-5400, Eagle @ T-1800
    S.Lots(char,10504)[1].unit=17000
    S.PostLot(char,econ,10504,1,17000,150,now-1800,'Green Lens of the Eagle',902)
    add('AH_SELL',10504,1,16300,now,{gross=17000,fee=850,depositReturned=150,saleAt=now,name='Green Lens of the Eagle',variant='Green Lens of the Eagle'})
    local remaining=S.Lots(char,10504)
    check(#remaining==1 and remaining[1].name=='Green Lens of the Whale','selling Eagle closes Eagle lot and keeps Whale lot open')
    local r=S.db.roll[S.DayKey()][char][10504]
    check(r.dtUnits==1 and r.dtSum==1800,'dt uses matched Eagle lot postedAt (1800s) instead of older Whale lot (5400s)')
end)
test('Store.Init DB swap advances all versions and invalidates cached Model queries',function()
    assert(loadfile(root..'Analytics/Model.lua'))('MerchantMaster',host)
    local M=host.Analytics.Model
    add('AH_SELL',10504,7,119000,now,{gross=125000,fee=6000})
    local beforeItems=M.Compute('items',{period='7d',knownCostOnly=false})
    check(beforeItems.rows and #beforeItems.rows==1 and beforeItems.rows[1].sold==7,'initial DB populates cached 7d items query')
    local v,av,sv,gen=S.version,S.accountingVersion,S.ahSalesVersion,M.generation
    MerchantMasterLedgerDB={}
    S.Init()
    check(S.version>v and S.accountingVersion>av and S._trackedAccountingVersion==S.accountingVersion and S.ahSalesVersion>sv,'DB swap advances version, accountingVersion, and ahSalesVersion')
    check((M.generation or 0)>(gen or 0),'DB swap invalidates Analytics.Model cache generation')
    local afterItems=M.Compute('items',{period='7d',knownCostOnly=false})
    check(afterItems.rows and #afterItems.rows==0,'Model.Compute reflects swapped empty DB without stale cached sales')
end)
test('native Trade and COD ledger rows preserve zero AH fee and counterparties',function()
    add('TRADE_BUY',12360,2,-200000,now-86400,{seller='SellerA'})
    add('COD_BUY',12360,1,-110000,now-86400,{seller='SellerB'})
    add('TRADE_SELL',12360,1,260000,now-43200,{gross=260000,fee=0,buyer='BuyerA'})
    add('COD_SELL',12360,1,270000,now-43200,{gross=270000,fee=0,buyer='BuyerB'})
    local tradeBuy,codBuy,tradeSell,codSell
    for _,r in ipairs(rows()) do
        if r.type=='TRADE_BUY' then tradeBuy=r
        elseif r.type=='COD_BUY' then codBuy=r
        elseif r.type=='TRADE_SELL' then tradeSell=r
        elseif r.type=='COD_SELL' then codSell=r end
    end
    check(tradeBuy and tradeBuy.total==-200000 and tradeBuy.extra.seller=='SellerA','native Trade buy preserved')
    check(codBuy and codBuy.total==-110000 and codBuy.extra.seller=='SellerB','native COD buy preserved')
    check(tradeSell and tradeSell.total==260000 and (tradeSell.extra.fee or 0)==0 and tradeSell.extra.buyer=='BuyerA','native Trade sale has zero AH cut')
    check(codSell and codSell.total==270000 and (codSell.extra.fee or 0)==0 and codSell.extra.buyer=='BuyerB','native COD sale has zero AH cut')
end)
test('Store.craftYieldVersion advances only on RecordCraftYield and DB swap',function()
    local y0,s0,a0=S.craftYieldVersion,S.ahSalesVersion,S.accountingVersion
    add('AH_BUY',10504,2,-2000)
    check(S.craftYieldVersion==y0,'AH_BUY does not advance craftYieldVersion')
    add('AH_SELL',10504,1,1500,now,{gross=1500,fee=75})
    check(S.craftYieldVersion==y0 and S.ahSalesVersion>s0,'AH_SELL advances ahSalesVersion without advancing craftYieldVersion')
    S.AddLoot(10504,'Mob','Zone',2)
    check(S.craftYieldVersion==y0,'AddLoot does not advance craftYieldVersion')
    S.SaveSnapshot(char,S.DayKey(),{gold=500,items=100,listed=0})
    check(S.craftYieldVersion==y0,'SaveSnapshot does not advance craftYieldVersion')
    local sBefore=S.ahSalesVersion
    local rec=S.RecordCraftYield(3946,4378,5,1,{5})
    check(rec~=nil and S.craftYieldVersion==y0+1,'RecordCraftYield advances craftYieldVersion by 1')
    check(S.ahSalesVersion==sBefore and S.accountingVersion>a0,'RecordCraftYield leaves ahSalesVersion unchanged while advancing accountingVersion')
    local yBeforeRebuild=S.craftYieldVersion
    S.Rebuild()
    check(S.craftYieldVersion==yBeforeRebuild,'Store.Rebuild preserves craftYieldVersion')
    MerchantMasterLedgerDB={}
    S.Init()
    check(S.craftYieldVersion>yBeforeRebuild,'Store.Init DB swap advances craftYieldVersion')
end)
test('DISENCHANT cost carryover books 0 at DE time, real profit on shard sale, and provenance survives pack/rebuild',function()
    local buy=add('AH_BUY',101,1,-10000,now-3)
    local broken=add('DISENCHANT_BROKEN',101,1,0,now-2,{spellID=13262,deGroup='de:test:101',estValue=20000,outputs='102:1:20000',nonCash=true})
    local recv=add('DISENCHANT_RECEIVE',102,1,10000,now-2,{spellID=13262,deGroup='de:test:101',srcItemID=101,srcName='Green Lens',srcQty=1,allocBasis=10000,marketValue=20000,costCarryover=true,nonCash=true})
    local dayKey=S.DayKey(now)
    local brokenRoll=S.db.roll[dayKey][char][101]
    local dayStat=S.db.dayStats[dayKey][char]
    check(broken.cogs==10000 and broken.profit==0 and broken.extra.deSrcCost==10000,'DISENCHANT_BROKEN carries 10000c basis with 0 paper profit')
    check((brokenRoll.sold or 0)==0 and (brokenRoll.gross or 0)==0 and (brokenRoll.cogs or 0)==0,'DISENCHANT_BROKEN does not inflate roll sold/gross/cogs')
    check((dayStat.profitDelta or 0)==0,'DISENCHANT_BROKEN books 0 daily profitDelta')
    check(S.Basis(econ,101)==0 and S.Basis(econ,102)==1 and select(2,S.Basis(econ,102))==10000,'broken item basis cleared and shard basis set to carried-over 10000c')
    local sale=add('AH_SELL',102,1,19000,now-1,{gross=20000,fee=1000})
    check(sale.cogs==10000,'selling 2g shard (10s fee) uses carried-over 1g basis -> +90s profit')
    check((S.db.dayStats[dayKey][char].profitDelta or 0)==9000,'daily profitDelta equals exact +9000c realized profit')
    check(sale.extra.deOrigin and sale.extra.deOrigin.srcItemID==101 and sale.extra.deOrigin.srcName=='Green Lens' and sale.extra.deOrigin.qty==1 and sale.extra.deOrigin.srcCost==10000 and sale.extra.deOrigin.share==1,'AH_SELL stamps deOrigin for Green Lens')
    local dayTbl=S.db.days[dayKey]
    dayTbl.s=S.PackRows(dayTbl.r); dayTbl.r=nil
    local unpacked=S.UnpackDayString(dayTbl.s)
    local unpackedSale=unpacked[#unpacked]
    check(unpackedSale and unpackedSale.extra.deOrigin and unpackedSale.extra.deOrigin.srcItemID==101 and unpackedSale.extra.deOrigin.srcName=='Green Lens' and unpackedSale.extra.deOrigin.srcCost==10000,'packed day preserves deOrigin after unpack')
    S.Rebuild()
    check(S.Basis(econ,101)==0 and S.Basis(econ,102)==0,'Store.Rebuild replays packed DISENCHANT_BROKEN and DISENCHANT_RECEIVE cleanly')
    check(S.db.dayStats[dayKey][char].profitDelta==9000,'Store.Rebuild preserves exact +9000c profitDelta')
end)
test('0-cost looted BoE DE carries 0 basis and mixed/multi-source DE provenance tracks exact shares',function()
    -- Looted 0-cost BoE -> shard marketValue 20000c, allocBasis 0 -> sale at 19000c net yields +19000c profit
    local broken0=add('DISENCHANT_BROKEN',201,1,0,now-5,{spellID=13262,deGroup='de:loot:1',estValue=20000,outputs='202:1:20000',nonCash=true})
    local recv0=add('DISENCHANT_RECEIVE',202,1,0,now-5,{spellID=13262,deGroup='de:loot:1',srcItemID=201,srcName='Looted Bracers',srcQty=1,allocBasis=0,marketValue=20000,costCarryover=true,nonCash=true})
    check(broken0.cogs==0 and broken0.profit==0,'0-cost looted BoE DE has 0 cogs and 0 profit')
    check(S.Basis(econ,202)==1 and select(2,S.Basis(econ,202))==0,'0-cost looted BoE shard carries 0 basis (never marketValue fallback)')
    local sale0=add('AH_SELL',202,1,19000,now-4,{gross=20000,fee=1000})
    check(sale0.cogs==0 and sale0.extra.deOrigin and sale0.extra.deOrigin.srcItemID==201 and sale0.extra.deOrigin.srcCost==0,'0-cost looted BoE shard sale yields +19000c profit with deOrigin')
    -- Mixed non-DE buy + two distinct DE sources
    add('AH_BUY',301,1,-10000,now-3)
    add('DISENCHANT_BROKEN',301,1,0,now-3,{spellID=13262,deGroup='de:m:1',estValue=20000,outputs='303:1:20000',nonCash=true})
    add('DISENCHANT_RECEIVE',303,1,10000,now-3,{spellID=13262,deGroup='de:m:1',srcItemID=301,srcName='Green Lens',srcQty=1,allocBasis=10000,marketValue=20000,costCarryover=true,nonCash=true})
    add('AH_BUY',302,1,-14000,now-3)
    add('DISENCHANT_BROKEN',302,1,0,now-3,{spellID=13262,deGroup='de:m:2',estValue=20000,outputs='303:1:20000',nonCash=true})
    add('DISENCHANT_RECEIVE',303,1,14000,now-3,{spellID=13262,deGroup='de:m:2',srcItemID=302,srcName='Blue Staff',srcQty=1,allocBasis=14000,marketValue=20000,costCarryover=true,nonCash=true})
    add('AH_BUY',303,2,-36000,now-2) -- non-DE inventory stays srcItemID=0
    local mixSale=add('AH_SELL',303,4,76000,now-1,{gross=80000,fee=4000})
    check(mixSale.cogs==60000,'mixed 4-unit sale consumes exact 10k+14k+36k=60k basis')
    check(mixSale.extra.deOrigin and mixSale.extra.deOrigin.qty==2 and mixSale.extra.deOrigin.share==0.5 and mixSale.extra.deOrigin.srcCost==24000,'mixed sale reports 50% DE share and 24000c DE cost')
    check(type(mixSale.extra.deOrigins)=='table' and #mixSale.extra.deOrigins==2,'multi-source DE sale stamps deOrigins array of 2 sources')
    local dayTbl=S.db.days[S.DayKey(now)]
    dayTbl.s=S.PackRows(dayTbl.r); dayTbl.r=nil
    local unpacked=S.UnpackDayString(dayTbl.s)
    local uMix=unpacked[#unpacked]
    check(uMix.extra.deOrigins and #uMix.extra.deOrigins==2 and uMix.extra.deOrigin.share==0.5,'multi-source deOrigins survives PackRows/UnpackDayString')
end)
test('Store.Init automatically repairs legacy v3.3.2 DE ledgers with negative shard sales and multi-output remainder split',function()
    local dayKey=S.DayKey(now)
    -- Craft a legacy v3.3.2 SavedVariables DB (no deBasisVersion, no costCarryover, inflated allocBasis=marketValue)
    MerchantMasterLedgerDB={
        schema=1,subSchema=2,rollupSchema=3,
        stats={chars={[char]=true},firstLive={[char]=now-100},recon={},errors={},disabled={},zones={},tsmSyncedSales={},importedOrigins={},lastStanding={},favorCostSum=0,favorGainSum=0},
        basis={[econ]={[401]={qty=0,avg=0},[402]={qty=0,avg=0},[403]={qty=0,avg=0},[404]={qty=0,avg=0}}},
        roll={[dayKey]={[char]={[401]={sold=1,gross=25000,fee=0,cogs=10000,bought=1,spent=10000},[402]={sold=1,gross=20000,fee=1000,cogs=25000}}}},
        dayStats={[dayKey]={[char]={salesGross=20000,buySpent=10000,profitDelta=9000}}},
        days={[dayKey]={r={
            -- Legacy 1g Green Lens -> DE into 2 outputs (15000 + 5000 market weights, 10001c source cost -> 7500 + 2501 remainder split!)
            {time=now-10,char=char,econ=econ,type='AH_BUY',itemID=401,qty=1,unit=10001,total=-10001,where='Auction House',extra={eid='leg:1',replayOrder=1}},
            {time=now-9,char=char,econ=econ,type='DISENCHANT_BROKEN',itemID=401,qty=1,unit=0,total=0,cogs=10001,profit=9999,where='Disenchanting',extra={eid='leg:2',replayOrder=2,spellID=13262,deGroup='de:v332:1',estValue=20000,outputs='402:1:15000;403:1:5000',nonCash=true}},
            {time=now-9,char=char,econ=econ,type='DISENCHANT_RECEIVE',itemID=402,qty=1,unit=15000,total=0,where='From: Green Lens',extra={eid='leg:3',replayOrder=3,spellID=13262,deGroup='de:v332:1',srcItemID=401,srcQty=1,allocBasis=15000,marketValue=15000,nonCash=true}},
            {time=now-9,char=char,econ=econ,type='DISENCHANT_RECEIVE',itemID=403,qty=1,unit=5000,total=0,where='From: Green Lens',extra={eid='leg:4',replayOrder=4,spellID=13262,deGroup='de:v332:1',srcItemID=401,srcQty=1,allocBasis=5000,marketValue=5000,nonCash=true}},
            -- Shard sold at 14000c gross (-700c fee = 13300c net) -> under v3.3.2 this had cogs=15000 (-1700c fake loss!), should repair to cogs=7500 (+5800c profit!)
            {time=now-8,char=char,econ=econ,type='AH_SELL',itemID=402,qty=1,unit=14000,total=13300,cogs=15000,where='Auction House',extra={eid='leg:5',replayOrder=5,gross=14000,fee=700,autoCost=true}},
            -- Also legacy 0-cost looted BoE DE -> output 404 had allocBasis=20000, must repair to 0
            {time=now-7,char=char,econ=econ,type='DISENCHANT_BROKEN',itemID=405,qty=1,unit=0,total=0,cogs=0,profit=20000,where='Disenchanting',extra={eid='leg:6',replayOrder=6,spellID=13262,deGroup='de:v332:2',estValue=20000,outputs='404:1:20000',nonCash=true}},
            {time=now-7,char=char,econ=econ,type='DISENCHANT_RECEIVE',itemID=404,qty=1,unit=20000,total=0,where='From: Looted Helm',extra={eid='leg:7',replayOrder=7,spellID=13262,deGroup='de:v332:2',srcItemID=405,srcQty=1,allocBasis=20000,marketValue=20000,nonCash=true}},
            {time=now-6,char=char,econ=econ,type='AH_SELL',itemID=404,qty=1,unit=20000,total=19000,cogs=20000,where='Auction House',extra={eid='leg:8',replayOrder=8,gross=20000,fee=1000,autoCost=true}},
        }}},
    }
    S.Init()
    check(S.db.deBasisVersion==2,'Store.Init bumps deBasisVersion to 2 after legacy migration')
    local repaired=S.db.days[dayKey].r
    check(repaired[2].profit==0 and repaired[2].cogs==10001,'legacy DISENCHANT_BROKEN profit repaired to 0')
    check(repaired[3].extra.costCarryover==true and repaired[3].extra.allocBasis==7500,'legacy first output receives floor(10001*15000/20000)=7500c')
    check(repaired[4].extra.costCarryover==true and repaired[4].extra.allocBasis==2501,'legacy final output receives remainder 2501c (7500+2501=10001)')
    check(repaired[5].cogs==7500 and repaired[5].extra.deOrigin and repaired[5].extra.deOrigin.srcItemID==401 and repaired[5].extra.deOrigin.srcName=='Green Lens','legacy negative shard sale repaired from 15000c to 7500c COGS (+5800c profit) with deOrigin')
    check(repaired[7].extra.costCarryover==true and repaired[7].extra.allocBasis==0,'legacy 0-cost looted BoE DE output repaired to 0 basis')
    check(repaired[8].cogs==0 and repaired[8].extra.deOrigin and repaired[8].extra.deOrigin.srcItemID==405,'legacy 0-cost looted BoE shard sale repaired to 0 COGS (+19000c profit)')
    check(S.db.dayStats[dayKey][char].profitDelta==(13300-7500)+(19000-0),'legacy dayStats profitDelta repaired to exact +24800c')
    check(S.Basis(econ,403)==1 and select(2,S.Basis(econ,403))==2501,'unsold second output retains exact 2501c carried basis')
end)
test('ListAmbiguousCharKeys and MergeCharKey migrate all ledger tables and hostChars while preserving MigrateForeverSurnames ambiguity guard',function()
    local oldHostDB=MerchantMasterDB
    local oldHostCharKey=host.app.charKey
    local pfx='Normal-Horde-Forever'
    local oldThe=pfx..'-The'
    local newEndboss=pfx..'-The Endboss'
    local newBanker=pfx..'-The Banker'
    local pvpThe='PvP-Alliance-Forever-The'
    local rpThe='RP-Alliance-Forever-The'
    local day1,day2='2026-11-18','2026-11-19'

    MerchantMasterDB={
        chars={
            [oldThe]={name='The',realm='Forever',faction='Horde',economy='Normal-Horde',bags={['Wildvine']=99},bank={['Peacebloom']=12},boundBank={['Peacebloom']=2},mail={['Silverleaf']=8},knownSpells={[2329]=true}},
            [newEndboss]={name='The Endboss',firstName='The',realm='Forever',faction='Horde',economy='Normal-Horde',guid='Player-16001-END',bags={['Wildvine']=16},bank={},mail={},knownSpells={[3170]=true}},
            [newBanker]={name='The Banker',firstName='The',realm='Forever',faction='Horde',economy='Normal-Horde',guid='Player-16001-BNK',bags={['Silverleaf']=4}},
            [pvpThe]={name='The',realm='Forever',faction='Alliance',economy='PvP-Alliance'},
            [rpThe]={name='The',realm='Forever',faction='Alliance',economy='RP-Alliance'},
        },
        itemIDs={},
        anChar=oldThe,
        anChars={[oldThe]=true},
    }
    host.app.charKey=newEndboss

    -- Seed all ledger tables for oldThe + live authoritative records on newEndboss + untouched newBanker
    for _,k in ipairs({'wealth','inventory','lots','seenMail','ret','pouches','snaps','intradaySnaps','days','archivedDays','roll','archivedRoll','loot','archivedLoot','dayStats','basis','basisEvents'}) do
        S.db[k]=S.db[k] or {}
    end
    S.db.stats.lastStanding=S.db.stats.lastStanding or {}
    S.db.stats.recon=S.db.stats.recon or {}

    S.db.wealth[oldThe]={econ='Normal-Horde',at=now-500,cats={bags={{id=8153,name='Wildvine',qty=99,unit=100,total=9900}}}}
    S.db.wealth[newEndboss]={econ='Normal-Horde',at=now,cats={bags={{id=8153,name='Wildvine',qty=16,unit=100,total=1600}}}}
    S.db.wealth[newBanker]={econ='Normal-Horde',at=now,cats={bags={{id=765,name='Silverleaf',qty=4,unit=50,total=200}}}}

    S.db.inventory[oldThe]={updatedAt=now-500,econ='Normal-Horde',bags={[8153]=99},bank={[2447]=12},mail={[765]=8},gear={}}
    S.db.inventory[newEndboss]={updatedAt=now,econ='Normal-Horde',bags={[8153]=16},bank={},mail={},gear={}}

    -- Empty live lots on newEndboss must NOT resurrect stale ghost lots from oldThe!
    S.db.lots[oldThe]={[9999]={{qty=30,unit=400,postedAt=now-7200}}}
    S.db.lots[newEndboss]={}

    S.db.seenMail[oldThe]={fp1={exp=now+86400,base='b1',ord=1}}
    S.db.ret[oldThe]={[2447]={{qty=2,postedAt=now-300}}}
    S.db.pouches[oldThe]={{qty=1,cost=100,at=now-300}}
    S.db.snaps[oldThe]={[day1]={gold=1000,items=9900,listed=0,econ='Normal-Horde'},[day2]={gold=2000,items=100,listed=0,econ='Normal-Horde'}}
    S.db.snaps[newEndboss]={[day2]={gold=3500,items=1600,listed=0,econ='Normal-Horde'}}
    S.db.intradaySnaps[day2]={
        points={
            {ts=now-3600,chars={[oldThe]={total=1100,gold=500,items=600,listed=0,econ='Normal-Horde'}}},
            {ts=now-1800,chars={[oldThe]={total=999,gold=99,items=900,listed=0,econ='Normal-Horde'},[newEndboss]={total=5100,gold=3500,items=1600,listed=0,econ='Normal-Horde'}}},
        },
    }
    S.db.days[day1]={s=S.PackRows({{time=now-86400,char=oldThe,econ='Normal-Horde',type='AH_BUY',where='Auction House',itemID=8153,qty=10,unit=100,total=-1000,extra={}}})}
    S.db.days[day2]={r={{time=now-100,char=oldThe,econ='Normal-Horde',type='VENDOR_SELL',where='Vendor',itemID=8153,qty=2,unit=50,total=100,extra={}}}}
    S.db.archivedDays={[day1]={r={{time=now-172800,char=oldThe,econ='Normal-Horde',type='REPAIR',where='Vendor',itemID=0,qty=0,unit=0,total=-25,extra={}}}}}
    S.db.roll[day1]={[oldThe]={[8153]={bought=10,spent=1000}},[newEndboss]={[8153]={bought=5,spent=500}}}
    S.db.archivedRoll[oldThe]={[765]={bought=3,spent=300}}
    S.db.loot[day1]={[oldThe]={['8153|Mob|STV']=4},[newEndboss]={['8153|Mob|STV']=2}}
    S.db.archivedLoot[oldThe]={['765|Gather|Durotar']=6}
    S.db.dayStats[day1]={[oldThe]={buySpent=1000,profitDelta=200},[newEndboss]={buySpent=500,profitDelta=100}}
    S.db.basis[oldThe]={[8153]={qty=10,avg=100}}
    S.db.basis[newEndboss]={[8153]={qty=10,avg=200}}
    S.db.basisEvents[#S.db.basisEvents+1]={time=now-400,char=oldThe,cash=500,order=1}
    S.db.inTransitMail={{id='tr:the',fromChar=oldThe,toChar=oldThe,econ='Normal-Horde',sentAt=now-100,expiresAt=now+3600,items={[8153]=4},money=0}}
    S.db.stats.chars[oldThe]=true; S.db.stats.chars[newEndboss]=true; S.db.stats.chars[newBanker]=true
    S.db.stats.firstLive[oldThe]=now-90000; S.db.stats.firstLive[newEndboss]=now-1000
    S.db.stats.lastStanding[oldThe]=6
    S.db.stats.recon[oldThe]={recorded=500,at=now-500}
    S.db.replayBase={lots={[oldThe]={[777]={{qty=1,unit=10}}}},ret={[oldThe]={[777]={{qty=1}}}},pouches={[oldThe]={{qty=1,cost=50}}},recon={[oldThe]={recorded=100}}}

    -- 1. MigrateForeverSurnames blind ambiguity guard (#cands > 1 without matching GUID) stays intact
    local autoCount,autoMap=S.MigrateForeverSurnames(MerchantMasterDB.chars,newEndboss)
    check(autoCount==0 and autoMap[oldThe]==nil and S.db.wealth[oldThe]~=nil and MerchantMasterDB.chars[oldThe]~=nil,
        'MigrateForeverSurnames ambiguity guard refuses blind merge of The when The Endboss and The Banker both exist')

    -- 2. ListAmbiguousCharKeys surfaces oldThe with both candidates
    local amb=S.ListAmbiguousCharKeys(MerchantMasterDB.chars)
    local theEntry
    for _,entry in ipairs(amb) do
        if entry.oldKey==oldThe then theEntry=entry; break end
    end
    check(theEntry~=nil and theEntry.shortName=='The' and #theEntry.candidates==2,
        'ListAmbiguousCharKeys detects Normal-Horde-Forever-The with 2 candidates')
    check(theEntry.candidates[1]==newBanker and theEntry.candidates[2]==newEndboss
        and theEntry.candidateNames[1]=='The Banker' and theEntry.candidateNames[2]=='The Endboss',
        'ListAmbiguousCharKeys sorts candidates The Banker and The Endboss cleanly')

    -- 3. MergeCharKey error guards (missing, identical, cross-econ ambiguity, read-only)
    local badMiss=S.MergeCharKey('MissingAlt','The Endboss',MerchantMasterDB.chars)
    check(badMiss==false,'MergeCharKey rejects unknown source character')
    local badSame=S.MergeCharKey('The Endboss','The Endboss',MerchantMasterDB.chars)
    check(badSame==false,'MergeCharKey rejects identical source and target')
    local badCross=S.MergeCharKey('The','Missing Target',MerchantMasterDB.chars)
    check(badCross==false,'MergeCharKey rejects unknown target character')
    -- Removing Normal-Horde-Forever-The later would leave two Alliance 'The' entries; verify read-only guard first
    local oldRO=S.readOnly; S.readOnly=true
    local badRO=S.MergeCharKey('The','The Endboss',MerchantMasterDB.chars)
    S.readOnly=oldRO
    check(badRO==false,'MergeCharKey rejects merge when store is read-only')

    -- 4. Explicit MergeCharKey('The', 'The Endboss', hostChars) migrates every table + hostChars cleanly
    local vBefore,avBefore=S.version,S.accountingVersion
    local ok,info=S.MergeCharKey('The','The Endboss',MerchantMasterDB.chars)
    check(ok==true and info and info.oldKey==oldThe and info.newKey==newEndboss,
        'MergeCharKey("The", "The Endboss") resolves active economy pair and succeeds')
    check(S.version>vBefore and S.accountingVersion>avBefore,'MergeCharKey advances both Store.version and accountingVersion')

    -- Live tables & ghost guard
    check(S.db.wealth[oldThe]==nil and S.db.wealth[newEndboss].cats.bags[1].qty==16 and S.db.wealth[newBanker].cats.bags[1].qty==4,
        'wealth deletes oldThe, keeps live newEndboss, and leaves newBanker untouched')
    check(S.db.inventory[oldThe]==nil and S.db.inventory[newEndboss].bags[8153]==16,
        'inventory deletes oldThe and keeps live newEndboss bags')
    check(S.db.lots[oldThe]==nil and S.db.lots[newEndboss][9999]==nil,
        'lots deletes oldThe without resurrecting ghost lot 9999 onto empty newEndboss lots')
    check(S.db.seenMail[oldThe]==nil and S.db.seenMail[newEndboss] and S.db.seenMail[newEndboss].fp1~=nil,
        'seenMail migrated from oldThe to newEndboss')
    check(S.db.ret[oldThe]==nil and S.db.ret[newEndboss] and #S.db.ret[newEndboss][2447]==1,
        'ret migrated from oldThe to newEndboss')
    check(S.db.pouches[oldThe]==nil and S.db.pouches[newEndboss] and #S.db.pouches[newEndboss]==1,
        'pouches migrated from oldThe to newEndboss')

    -- Snaps & intradaySnaps
    check(S.db.snaps[oldThe]==nil and S.db.snaps[newEndboss][day1].gold==1000 and S.db.snaps[newEndboss][day2].gold==3500,
        'snaps backfills day1 and keeps newer newEndboss day2')
    check(S.db.intradaySnaps[day2].points[1].chars[oldThe]==nil
        and S.db.intradaySnaps[day2].points[1].chars[newEndboss].total==1100
        and S.db.intradaySnaps[day2].points[2].chars[oldThe]==nil
        and S.db.intradaySnaps[day2].points[2].chars[newEndboss].total==5100,
        'intradaySnaps backfills missing points and preserves existing newEndboss point')

    -- Days, archivedDays, roll, archivedRoll, loot, archivedLoot, dayStats, basis, basisEvents, inTransitMail
    local unpacked1=S.UnpackDayString(S.db.days[day1].s)
    check(#unpacked1==1 and unpacked1[1].char==newEndboss,'packed day1 rewritten to newEndboss')
    check(S.db.days[day2].r[1].char==newEndboss,'unpacked day2 rewritten to newEndboss')
    check(S.db.archivedDays[day1].r[1].char==newEndboss,'archivedDays rewritten to newEndboss')
    check(S.db.roll[day1][oldThe]==nil and S.db.roll[day1][newEndboss][8153].bought==15 and S.db.roll[day1][newEndboss][8153].spent==1500,
        'roll summed cleanly into newEndboss')
    check(S.db.archivedRoll[oldThe]==nil and S.db.archivedRoll[newEndboss][765].bought==3,'archivedRoll migrated to newEndboss')
    check(S.db.loot[day1][oldThe]==nil and S.db.loot[day1][newEndboss]['8153|Mob|STV']==6,'loot summed cleanly into newEndboss')
    check(S.db.archivedLoot[oldThe]==nil and S.db.archivedLoot[newEndboss]['765|Gather|Durotar']==6,'archivedLoot migrated to newEndboss')
    check(S.db.dayStats[day1][oldThe]==nil and S.db.dayStats[day1][newEndboss].buySpent==1500 and S.db.dayStats[day1][newEndboss].profitDelta==300,
        'dayStats summed cleanly into newEndboss')
    check(S.db.basis[oldThe]==nil and S.db.basis[newEndboss][8153].qty==20 and S.db.basis[newEndboss][8153].avg==150,
        'char basis merged with weighted average')
    check(S.db.basisEvents[#S.db.basisEvents].char==newEndboss,'basisEvents char rewritten to newEndboss')
    check(S.db.inTransitMail[1].fromChar==newEndboss and S.db.inTransitMail[1].toChar==newEndboss,'inTransitMail fromChar/toChar rewritten to newEndboss')

    -- Stats, replayBase, hostChars, UI char filters
    check(S.db.stats.chars[oldThe]==nil and S.db.stats.chars[newEndboss]==true
        and S.db.stats.firstLive[oldThe]==nil and S.db.stats.firstLive[newEndboss]==now-90000
        and S.db.stats.lastStanding[oldThe]==nil and S.db.stats.lastStanding[newEndboss]==6
        and S.db.stats.recon[oldThe]==nil and S.db.stats.recon[newEndboss].recorded==500,
        'stats.chars, firstLive, lastStanding, and recon migrated cleanly')
    check(S.db.replayBase.lots[oldThe]==nil and S.db.replayBase.lots[newEndboss][777]~=nil
        and S.db.replayBase.ret[oldThe]==nil and S.db.replayBase.ret[newEndboss][777]~=nil
        and S.db.replayBase.pouches[oldThe]==nil and S.db.replayBase.pouches[newEndboss]~=nil
        and S.db.replayBase.recon[oldThe]==nil and S.db.replayBase.recon[newEndboss].recorded==100,
        'replayBase tables migrated cleanly')
    check(MerchantMasterDB.chars[oldThe]==nil
        and MerchantMasterDB.chars[newEndboss].bags['Wildvine']==16
        and MerchantMasterDB.chars[newEndboss].bank['Peacebloom']==12
        and MerchantMasterDB.chars[newEndboss].boundBank['Peacebloom']==2
        and MerchantMasterDB.chars[newEndboss].mail['Silverleaf']==8
        and MerchantMasterDB.chars[newEndboss].knownSpells[2329]==true
        and MerchantMasterDB.chars[newEndboss].knownSpells[3170]==true
        and MerchantMasterDB.chars[newEndboss].guid=='Player-16001-END',
        'hostChars deletes oldThe, preserves live newEndboss bags/guid, and backfills missing bank/mail/spells')
    check(MerchantMasterDB.anChar==newEndboss and MerchantMasterDB.anChars[oldThe]==nil and MerchantMasterDB.anChars[newEndboss]==true,
        'MerchantMasterDB.anChar and anChars updated to newEndboss')

    -- ListAmbiguousCharKeys no longer lists oldThe; cross-econ ambiguous 'The' without active match returns false
    local ambAfter=S.ListAmbiguousCharKeys(MerchantMasterDB.chars)
    local stillHasOldThe=false
    for _,entry in ipairs(ambAfter) do if entry.oldKey==oldThe then stillHasOldThe=true end end
    check(not stillHasOldThe,'ListAmbiguousCharKeys no longer lists oldThe after MergeCharKey')
    local ambCrossErr=S.MergeCharKey('The','The Endboss',MerchantMasterDB.chars)
    check(ambCrossErr==false,'MergeCharKey rejects ambiguous cross-economy short name when active-economy source no longer exists')

    MerchantMasterDB=oldHostDB
    host.app.charKey=oldHostCharKey
end)
test('ListAmbiguousCharKeys matches legacy realm key against empty-realm Forever keys while excluding distinct GUIDs and cross-econ keys',function()
    local oldHostDB=MerchantMasterDB
    local oldHostCharKey=host.app.charKey
    local oldRealmThe='Normal-Horde-Forever-The'
    local emptyEndboss='Normal-Horde--The Endboss'
    local emptyBanker='Normal-Horde--The Banker'
    local pvpEnemy='PvP-Alliance--The Enemy'
    local oldGuidKey='Normal-Horde-Forever-Aldric'
    local matchGuidKey='Normal-Horde--Aldric Match'
    local distinctGuidKey='Normal-Horde--Aldric Distinct'

    S.db.wealth=S.db.wealth or {}
    S.db.wealth[oldRealmThe]={econ='Normal-Horde',at=now-500,cats={bags={}}}
    S.db.wealth[emptyEndboss]={econ='Normal-Horde',at=now,cats={bags={}}}
    S.db.wealth[emptyBanker]={econ='Normal-Horde',at=now,cats={bags={}}}
    S.db.wealth[pvpEnemy]={econ='PvP-Alliance',at=now,cats={bags={}}}
    S.db.wealth[oldGuidKey]={econ='Normal-Horde',at=now-500,cats={bags={}}}
    S.db.wealth[matchGuidKey]={econ='Normal-Horde',at=now,cats={bags={}}}
    S.db.wealth[distinctGuidKey]={econ='Normal-Horde',at=now,cats={bags={}}}

    MerchantMasterDB={
        chars={
            [oldRealmThe]={name='The',realm='Forever',faction='Horde',economy='Normal-Horde'},
            [emptyEndboss]={name='The Endboss',firstName='The',realm='',faction='Horde',economy='Normal-Horde',guid='Player-16001-END'},
            [emptyBanker]={name='The Banker',firstName='The',realm='',faction='Horde',economy='Normal-Horde',guid='Player-16001-BNK'},
            [pvpEnemy]={name='The Enemy',firstName='The',realm='',faction='Alliance',economy='PvP-Alliance'},
            [oldGuidKey]={name='Aldric',realm='Forever',faction='Horde',economy='Normal-Horde',guid='Player-16001-A1'},
            [matchGuidKey]={name='Aldric Match',firstName='Aldric',realm='',faction='Horde',economy='Normal-Horde',guid='Player-16001-A1'},
            [distinctGuidKey]={name='Aldric Distinct',firstName='Aldric',realm='',faction='Horde',economy='Normal-Horde',guid='Player-16001-OTHER'},
        },
        itemIDs={},
    }
    host.app.charKey=emptyEndboss

    local amb=S.ListAmbiguousCharKeys(MerchantMasterDB.chars)
    local byOld={}
    for _,entry in ipairs(amb) do byOld[entry.oldKey]=entry end

    local theEntry=byOld[oldRealmThe]
    check(theEntry~=nil and theEntry.shortName=='The' and #theEntry.candidates==2,
        'ListAmbiguousCharKeys detects Normal-Horde-Forever-The against empty-realm Normal-Horde--The Banker/Endboss')
    check(theEntry.candidates[1]==emptyBanker and theEntry.candidates[2]==emptyEndboss,
        'ListAmbiguousCharKeys excludes cross-economy PvP-Alliance--The Enemy from Normal-Horde candidates')

    local aldricEntry=byOld[oldGuidKey]
    check(aldricEntry~=nil and #aldricEntry.candidates==1 and aldricEntry.candidates[1]==matchGuidKey,
        'ListAmbiguousCharKeys excludes distinct-GUID Aldric Distinct while retaining matching-GUID Aldric Match')

    local ok,info=S.MergeCharKey('The','The Endboss',MerchantMasterDB.chars)
    check(ok==true and info and info.oldKey==oldRealmThe and info.newKey==emptyEndboss,
        'MergeCharKey migrates Normal-Horde-Forever-The into empty-realm Normal-Horde--The Endboss')
    check(S.db.wealth[oldRealmThe]==nil and MerchantMasterDB.chars[oldRealmThe]==nil,
        'Legacy realm key removed after MergeCharKey into empty-realm target')

    MerchantMasterDB=oldHostDB
    host.app.charKey=oldHostCharKey
end)
test('MergeCharKey rejects cross-econ, active source, distinct GUIDs, rewrites flat seenMail, and guards scanned empty mail/bank',function()
    local oldHostDB=MerchantMasterDB
    local oldHostCharKey=host.app.charKey
    local oldThe='Normal-Horde-Forever-The'
    local endboss='Normal-Horde--The Endboss'
    local banker='Normal-Horde--The Banker'
    local pvpThe='PvP-Alliance-Forever-PvpThe'

    S.db.wealth=S.db.wealth or {}
    S.db.inventory=S.db.inventory or {}
    S.db.seenMail=S.db.seenMail or {}
    S.db.wealth[oldThe]={econ='Normal-Horde',at=now-500,cats={bags={}}}
    S.db.wealth[endboss]={econ='Normal-Horde',at=now,cats={bags={}}}
    S.db.wealth[banker]={econ='Normal-Horde',at=now,cats={bags={}}}
    S.db.wealth[pvpThe]={econ='PvP-Alliance',at=now-500,cats={bags={}}}

    -- Scanned empty target (mailAt > 0, mail = {}, bankAt > 0, bank = {}) vs stale oldThe mail/bank
    S.db.inventory[oldThe]={updatedAt=now-500,mailAt=now-500,bankAt=now-500,econ='Normal-Horde',bags={[8153]=99},bank={[2447]=12},mail={[765]=8},gear={}}
    S.db.inventory[endboss]={updatedAt=now,mailAt=now,bankAt=now,econ='Normal-Horde',bags={[8153]=16},bank={},mail={},gear={}}

    local oldPrefix=tostring(#oldThe)..':'..oldThe..'|'
    local newPrefix=tostring(#endboss)..':'..endboss..'|'
    local oldFp1=oldPrefix..'sell|ItemA|100'
    local oldFp2=oldPrefix..'sell|ItemB|200'
    local newFp1=newPrefix..'sell|ItemA|100'
    local newFp2=newPrefix..'sell|ItemB|200'
    S.db.seenMail[oldFp1]={exp=now+86400,base=oldPrefix..'sell|ItemA',ord=1}
    S.db.seenMail[oldFp2]={exp=now+86400,base=oldPrefix..'sell|ItemB',ord=2}
    S.db.seenMail[newFp2]={exp=now+86400,base=newPrefix..'sell|ItemB',ord=9,preserved=true}

    MerchantMasterDB={
        chars={
            [oldThe]={name='The',realm='Forever',faction='Horde',economy='Normal-Horde',guid='Player-16001-END',bags={['Wildvine']=99},bank={['Peacebloom']=12},boundBank={['Peacebloom']=2},mail={['Silverleaf']=8}},
            [endboss]={name='The Endboss',firstName='The',realm='',faction='Horde',economy='Normal-Horde',guid='Player-16001-END',bags={['Wildvine']=16},bank={},mail={}},
            [banker]={name='The Banker',firstName='The',realm='',faction='Horde',economy='Normal-Horde',guid='Player-16001-BNK',bags={}},
            [pvpThe]={name='PvpThe',realm='Forever',faction='Alliance',economy='PvP-Alliance',bags={['Peacebloom']=5}},
        },
        itemIDs={},
    }
    host.app.charKey=endboss

    -- (a) Cross-economy merge rejected cleanly
    local okCross,errCross=S.MergeCharKey('PvpThe','The Endboss',MerchantMasterDB.chars)
    check(okCross==false and type(errCross)=='string' and S.db.wealth[pvpThe]~=nil and MerchantMasterDB.chars[pvpThe]~=nil,
        'MergeCharKey rejects cross-economy merge and preserves PvP-Alliance source')

    -- (b) Active logged-in oldKey == activeKey rejected cleanly (swapped args safety)
    local okActive,errActive=S.MergeCharKey('The Endboss','The',MerchantMasterDB.chars)
    check(okActive==false and type(errActive)=='string' and MerchantMasterDB.chars[endboss]~=nil,
        'MergeCharKey rejects merging active logged-in character as source')

    -- (c) Distinct explicit GUIDs rejected cleanly
    local okGuid,errGuid=S.MergeCharKey('The','The Banker',MerchantMasterDB.chars)
    check(okGuid==false and type(errGuid)=='string' and S.db.wealth[oldThe]~=nil and MerchantMasterDB.chars[oldThe]~=nil,
        'MergeCharKey rejects distinct explicit GUIDs without deleting source')

    -- (d) + (e) Valid merge rewrites flat seenMail without overwriting existing, and never resurrects stale mail/bank onto scanned empty target
    local okMerge=S.MergeCharKey('The','The Endboss',MerchantMasterDB.chars)
    check(okMerge==true,'MergeCharKey succeeds for matching economy/GUID non-active source')
    check(S.db.seenMail[oldFp1]==nil and S.db.seenMail[oldFp2]==nil,
        'Flat old seenMail fingerprint keys removed after MergeCharKey')
    check(S.db.seenMail[newFp1]~=nil and S.db.seenMail[newFp1].ord==1 and S.db.seenMail[newFp1].base==newPrefix..'sell|ItemA',
        'Flat seenMail key and entry.base migrated cleanly to newKey prefix')
    check(S.db.seenMail[newFp2]~=nil and S.db.seenMail[newFp2].ord==9 and S.db.seenMail[newFp2].preserved==true,
        'Existing target flat seenMail fingerprint is never overwritten by oldKey entry')
    check(next(MerchantMasterDB.chars[endboss].mail)==nil and next(MerchantMasterDB.chars[endboss].bank)==nil,
        'Scanned empty target (mailAt>0, bankAt>0) never resurrects stale oldChar.mail or oldChar.bank')

    -- (e2) Target-missing prevNewInv == nil (never scanned yet) STILL backfills oldChar.mail and oldChar.bank even though oldKey has mailAt/bankAt > 0
    local legacyOld='Normal-Horde-Forever-NeverOld'
    local neverNew='Normal-Horde--NeverOld Target'
    S.db.wealth[legacyOld]={econ='Normal-Horde',at=now-500,cats={bags={}}}
    S.db.inventory[legacyOld]={updatedAt=now-500,mailAt=now-500,bankAt=now-500,econ='Normal-Horde',bags={},bank={[2447]=7},mail={[765]=3},gear={}}
    S.db.inventory[neverNew]=nil
    MerchantMasterDB.chars[legacyOld]={name='NeverOld',realm='Forever',faction='Horde',economy='Normal-Horde',bank={['Peacebloom']=7},boundBank={['Peacebloom']=1},mail={['Silverleaf']=3}}
    MerchantMasterDB.chars[neverNew]={name='NeverOld Target',firstName='NeverOld',realm='',faction='Horde',economy='Normal-Horde',bags={},bank={},mail={}}
    local okNever=S.MergeCharKey(legacyOld,neverNew,MerchantMasterDB.chars)
    check(okNever==true,'MergeCharKey succeeds when target has prevNewInv == nil')
    check(MerchantMasterDB.chars[neverNew].mail['Silverleaf']==3 and MerchantMasterDB.chars[neverNew].bank['Peacebloom']==7
        and MerchantMasterDB.chars[neverNew].boundBank['Peacebloom']==1,
        'Never-scanned target (prevNewInv == nil) still backfills oldChar.mail, bank, and boundBank cleanly')

    MerchantMasterDB=oldHostDB
    host.app.charKey=oldHostCharKey
end)

test('immutable <=7d historical intraday/daily snaps and wealthBackfill watermark persistence',function()
    local dayToday = S.DayKey(now)
    local day3 = S.DayKey(now - 3 * 86400)
    local day7 = S.DayKey(now - 7 * 86400)
    local day8 = S.DayKey(now - 8 * 86400)
    local day10 = S.DayKey(now - 10 * 86400)
    local dayTomorrow = S.DayKey(now + 86400)

    -- Seed an existing >7d daily snap and a live <=7d snap
    S.db.snaps[char] = S.db.snaps[char] or {}
    S.db.snaps[char][day10] = { gold = 111000, items = 222000, listed = 0, econ = econ }
    S.SaveSnapshot(char, day3, { gold = 500000, items = 100000, listed = 50000, econ = econ, time = now - 3 * 86400 })

    -- SaveHistoricalDailySnap accepts <=7d missing days and marks frozen=true
    local ok7 = S.SaveHistoricalDailySnap(char, day7, { gold = 300000, items = 400000, listed = 10000, econ = econ })
    check(ok7 == true, 'SaveHistoricalDailySnap accepts exact 7d boundary day')
    local snap7 = S.db.snaps[char][day7]
    check(snap7 and snap7.frozen == true and snap7.gold == 300000 and snap7.items == 400000 and snap7.listed == 10000,
        'saved historical daily snap stores exact amounts and frozen=true')

    -- Refuses overwriting existing live snaps, while allowing upgrade of backfilled==true snaps (unless upgradeBackfilled=false)
    check(S.SaveHistoricalDailySnap(char, day3, { gold = 999, items = 999, listed = 0, econ = econ }) == false,
        'SaveHistoricalDailySnap never overwrites existing live daily snap')
    check(S.db.snaps[char][day3].gold == 500000, 'existing live daily snap stays intact')
    check(S.SaveHistoricalDailySnap(char, day7, { gold = 999, items = 999, listed = 0, econ = econ }, { upgradeBackfilled = false }) == false,
        'SaveHistoricalDailySnap respects upgradeBackfilled=false on existing backfilled daily snap')
    check(S.db.snaps[char][day7].gold == 300000, 'backfilled daily snap stays intact when upgradeBackfilled=false')
    check(S.SaveHistoricalDailySnap(char, day7, { gold = 305000, items = 410000, listed = 10000, econ = econ }) == true,
        'SaveHistoricalDailySnap allows upgrading existing backfilled==true daily snap')
    check(S.db.snaps[char][day7].gold == 305000 and S.db.snaps[char][day7].items == 410000 and S.db.snaps[char][day7].backfilled == true,
        'upgraded backfilled daily snap persists new values with backfilled=true')

    -- Refuses today, future, and >7d days without touching existing >7d rows
    check(S.SaveHistoricalDailySnap(char, dayToday, { gold = 1, items = 0, listed = 0, econ = econ }) == false,
        'SaveHistoricalDailySnap refuses today')
    check(S.SaveHistoricalDailySnap(char, dayTomorrow, { gold = 1, items = 0, listed = 0, econ = econ }) == false,
        'SaveHistoricalDailySnap refuses future day')
    check(S.SaveHistoricalDailySnap(char, day8, { gold = 1, items = 0, listed = 0, econ = econ }) == false,
        'SaveHistoricalDailySnap refuses day older than 7d (today-8)')
    check(S.db.snaps[char][day8] == nil, 'refused >7d day is not created')
    check(S.SaveHistoricalDailySnap(char, day10, { gold = 1, items = 0, listed = 0, econ = econ }) == false,
        'SaveHistoricalDailySnap refuses existing >7d day (today-10)')
    check(S.db.snaps[char][day10].gold == 111000 and S.db.snaps[char][day10].items == 222000 and S.db.snaps[char][day10].frozen == nil,
        '>7d daily snap is completely untouched')

    -- SaveHistoricalIntradayPoint: <=7d accepted, >7d/future refused, live entries immutable, multi-economy merge & backfilled upgrade
    local tPast5h = math.floor(now / 3600) * 3600 - 5 * 3600
    local dk5h = S.DayKey(tPast5h)
    local hk5h = S.IntradayPointKey(tPast5h)
    local okIntra = S.SaveHistoricalIntradayPoint(dk5h, tPast5h, {
        [char] = { gold = 250000, items = 150000, listed = 25000, econ = econ },
    })
    check(okIntra == true, 'SaveHistoricalIntradayPoint accepts <=7d missing hourly slot')
    local pt5h = S.db.intradaySnaps[dk5h] and S.db.intradaySnaps[dk5h].points[hk5h]
    check(pt5h and pt5h.frozen == true and pt5h.chars[char].gold == 250000 and pt5h.chars[char].items == 150000 and pt5h.chars[char].backfilled == true,
        'historical intraday point persisted with frozen=true, backfilled=true, and exact values')

    -- Respects upgradeBackfilled=false, upgrades backfilled==true by default, and merges missing second-economy chars
    check(S.SaveHistoricalIntradayPoint(dk5h, tPast5h, {
        [char] = { gold = 999999, items = 999999, listed = 0, econ = econ },
    }, { upgradeBackfilled = false }) == false, 'SaveHistoricalIntradayPoint respects upgradeBackfilled=false on backfilled char')
    check(S.db.intradaySnaps[dk5h].points[hk5h].chars[char].gold == 250000, 'backfilled char unchanged when upgradeBackfilled=false')
    check(S.SaveHistoricalIntradayPoint(dk5h, tPast5h, {
        [char] = { gold = 255000, items = 165000, listed = 25000, econ = econ },
    }) == true, 'SaveHistoricalIntradayPoint upgrades existing backfilled==true char entry')
    check(S.db.intradaySnaps[dk5h].points[hk5h].chars[char].items == 165000, 'upgraded backfilled intraday char stores richer item valuation')

    -- Live intraday point (SaveSnapshot): refuses overwriting live char, merges missing second-economy char, and only upgrades backfilled char
    local tPast6h = tPast5h - 3600
    local dk6h = S.DayKey(tPast6h)
    local hk6h = S.IntradayPointKey(tPast6h)
    local allyChar = 'Normal-Alliance-Forever-Jaina Proudmoore'
    S.SaveSnapshot(char, dk6h, { gold = 420000, items = 80000, listed = 0, econ = econ, time = tPast6h })
    check(S.SaveHistoricalIntradayPoint(dk6h, tPast6h, {
        [char] = { gold = 999999, items = 999999, listed = 0, econ = econ },
    }) == false, 'SaveHistoricalIntradayPoint NEVER overwrites live recorded intraday char')
    check(S.db.intradaySnaps[dk6h].points[hk6h].chars[char].gold == 420000, 'live intraday char gold remains 420000')
    check(S.SaveHistoricalIntradayPoint(dk6h, tPast6h, {
        [char] = { gold = 999999, items = 999999, listed = 0, econ = econ },
        [allyChar] = { gold = 180000, items = 90000, listed = 0, econ = 'Normal-Alliance' },
    }) == true, 'SaveHistoricalIntradayPoint merges missing second-economy char into existing live point')
    local pt6h = S.db.intradaySnaps[dk6h].points[hk6h]
    check(pt6h.backfilled == nil and pt6h.chars[char].gold == 420000 and pt6h.chars[char].backfilled == nil,
        'merging second-economy char keeps existing live char intact and non-backfilled')
    check(pt6h.chars[allyChar] and pt6h.chars[allyChar].gold == 180000 and pt6h.chars[allyChar].backfilled == true and pt6h.chars[allyChar].frozen == true,
        'merged second-economy char is tagged backfilled=true and frozen=true')
    check(S.SaveHistoricalIntradayPoint(dk6h, tPast6h, {
        [char] = { gold = 111, items = 111, listed = 0, econ = econ },
        [allyChar] = { gold = 180000, items = 125000, listed = 0, econ = 'Normal-Alliance' },
    }) == true, 'subsequent upgrade updates only backfilled second-economy char without touching live char')
    check(pt6h.chars[char].gold == 420000 and pt6h.chars[allyChar].items == 125000,
        'mixed live+backfilled point protects live char while upgrading backfilled char')

    -- Allows filling an explicitly empty legacy %02d chars slot and migrates it to epoch-hour key
    local tPast4h = tPast5h + 3600
    local dk4h = S.DayKey(tPast4h)
    local leg4h = string.format('%02d', tonumber(date('%H', tPast4h)) or 0)
    local hk4h = S.IntradayPointKey(tPast4h)
    S.db.intradaySnaps[dk4h] = S.db.intradaySnaps[dk4h] or { points = {} }
    S.db.intradaySnaps[dk4h].points[leg4h] = { time = tPast4h, hour = tonumber(leg4h), chars = {} }
    check(S.SaveHistoricalIntradayPoint(dk4h, tPast4h, {
        [char] = { gold = 260000, items = 140000, listed = 0, econ = econ },
    }) == true, 'SaveHistoricalIntradayPoint fills explicitly missing empty chars slot')
    check(S.db.intradaySnaps[dk4h].points[leg4h] == nil
        and S.db.intradaySnaps[dk4h].points[hk4h] ~= nil
        and S.db.intradaySnaps[dk4h].points[hk4h].frozen == true
        and S.db.intradaySnaps[dk4h].points[hk4h].chars[char].gold == 260000,
        'empty legacy chars slot migrated to epoch-hour key with frozen=true')

    -- Refuses timestamps older than 7d or in the future
    local tOld8d = now - 8 * 86400
    check(S.SaveHistoricalIntradayPoint(S.DayKey(tOld8d), tOld8d, {
        [char] = { gold = 1, items = 0, listed = 0, econ = econ },
    }) == false, 'SaveHistoricalIntradayPoint refuses >7d timestamp')
    check(S.db.intradaySnaps[S.DayKey(tOld8d)] == nil, 'refused >7d intraday day is not created')
    check(S.SaveHistoricalIntradayPoint(dayToday, now + 60, {
        [char] = { gold = 1, items = 0, listed = 0, econ = econ },
    }) == false, 'SaveHistoricalIntradayPoint refuses future timestamp')

    -- Watermark persistence in DB.wealthBackfill + preservation across Init/MigrateForeverSurnames/EstimateBytes
    check(type(S.db.wealthBackfill) == 'table', 'Store.Init ensures DB.wealthBackfill')
    local bytesBeforeWm = S.EstimateBytes()
    check(S.SetWealthBackfillWatermark(econ, { snapAt = 1794480000, coveredTo = tPast4h, lastRunAt = now }) == true,
        'SetWealthBackfillWatermark saves watermark')
    local wm = S.GetWealthBackfillWatermark(econ)
    check(wm and wm.snapAt == 1794480000 and wm.coveredTo == tPast4h and wm.lastRunAt == now,
        'GetWealthBackfillWatermark reads exact persisted watermark')
    S.Init()
    local wmAfterInit = S.GetWealthBackfillWatermark(econ)
    check(wmAfterInit and wmAfterInit.snapAt == 1794480000 and wmAfterInit.coveredTo == tPast4h,
        'DB.wealthBackfill survives Store.Init')
    local oldShort = 'Normal-Horde-Forever-BackfillGuy'
    local newFull = 'Normal-Horde-Forever-BackfillGuy Smith'
    S.db.snaps[oldShort] = { [day7] = { gold = 1000, items = 0, listed = 0, econ = econ, frozen = true } }
    S.MigrateForeverSurnames({ [newFull] = { name = 'BackfillGuy Smith', economy = econ } }, newFull)
    check(S.db.snaps[newFull] and S.db.snaps[newFull][day7] and S.db.snaps[newFull][day7].frozen == true,
        'MigrateForeverSurnames preserves frozen historical daily snaps')
    check(S.GetWealthBackfillWatermark(econ) and S.GetWealthBackfillWatermark(econ).snapAt == 1794480000,
        'MigrateForeverSurnames preserves DB.wealthBackfill watermark')
    S.version = S.version + 1
    check(S.EstimateBytes() >= bytesBeforeWm, 'EstimateBytes accounts for DB.wealthBackfill')
end)

test('Store.Correct edits itemID and replays DE basis, origin, lots and rollups',function()
    add('AH_BUY',252567,62,-930000,now-400)
    add('DISENCHANT_BROKEN',252567,62,0,now-300,{deGroup='de:1:252567:1',estValue=1379810,nonCash=true})
    add('DISENCHANT_RECEIVE',11178,62,0,now-300,{deGroup='de:1:252567:1',srcItemID=252567,srcName="Skycaller's Mail Shoulders",srcQty=62,allocBasis=930000,costCarryover=true,marketValue=1379810,nonCash=true})
    add('AH_POST',11178,62,-14,now-200,{name='Large Radiant Shard',auctionID=991})
    local badSell=S.Append({
        type='AH_SELL',char=char,econ=econ,itemID=0,qty=62,unit=22255,total=1310834,time=now-100,where='Auction House',
        extra={gross=1379810,fee=68990,depositReturned=14,saleAt=now-100,name=''}
    })
    check(badSell and badSell.itemID==0 and S.Basis(econ,11178)==62,'pre-correction basis still holds 62 shards')
    local res=S.Correct(badSell.extra.eid,{action='edit',itemID=11178,extra={name='Large Radiant Shard'}})
    check(res and res.ok==true,'Store.Correct accepts itemID edit')
    local r=rows(); local fixed
    for _,row in ipairs(r) do if row.extra and row.extra.eid==badSell.extra.eid then fixed=row; break end end
    check(fixed and fixed.itemID==11178,'replayed sale updates itemID to 11178')
    check(fixed and fixed.extra.name=='Large Radiant Shard' and fixed.extra.gross==1379810,'replayed sale updates name while keeping gross=1379810')
    check(fixed and fixed.cogs==930000,'replayed sale computes exact DE COGS')
    check(fixed and fixed.extra.deOrigin and fixed.extra.deOrigin.srcItemID==252567 and fixed.extra.deOrigin.srcName=="Skycaller's Mail Shoulders",'replayed sale attaches DE origin')
    check(fixed and type(fixed.extra.deOriginPack)=='string' and fixed.extra.deOriginPack~='','replayed sale packs DE origin')
    check(S.Basis(econ,11178)==0 and #S.Lots(char,11178)==0,'replayed sale consumes 62 shard basis and closes open AH lot')
    local dayRoll=S.db.roll[S.DayKey(now-100)][char]
    check((not dayRoll[0] or (dayRoll[0].sold or 0)==0) and dayRoll[11178] and dayRoll[11178].sold==62 and dayRoll[11178].gross==1379810,
        'rollup counters move from itemID 0 to 11178')
    check(not S.Correct(badSell.extra.eid,{action='edit',itemID=-1}).ok,'negative itemID rejected')
    check(not S.Correct(badSell.extra.eid,{action='edit',itemID=1.5}).ok,'fractional itemID rejected')
    check(not S.Correct(badSell.extra.eid,{action='edit',itemID=0/0}).ok,'NaN itemID rejected')
end)
test('security bounds on UnpackDayString, Transfer.Import, and CSV formula neutralisation',function()
    assert(loadfile(root..'Analytics/Transfer.lua'))('MerchantMaster',host); local T=host.Analytics.Transfer
    check(#S.UnpackDayString('MM1:1:1:1:1:1:1:1:1:1:1:1:65:1:2:3') == 0, 'UnpackDayString rejects extras > 64')
    check(#S.UnpackDayString('MM1:200000:1') == 0, 'UnpackDayString rejects amplification count * stride > 2000000')
    check(#S.UnpackDayString('MM1:1:sinf:99:abc') == 0, 'UnpackDayString rejects truncated sinf: length')
    check(#S.UnpackDayString('MM1:1:1:1:1:1:1:1:1:1:1:1:1:1,,') == 0, 'UnpackDayString rejects double-comma empty extra tokens')
    local badPayloads = {
        'MMX1:1:1:' .. 'MM1:1:1:1:1:1:1:1:1:1:1:1:65:',
        'MMX1:1:0:MM1:200000:0:',
        'MMX1:1:0:MM1:1:1:1:1:1:1:1:1:1:1:1:1:1,,',
    }
    for _, badP in ipairs(badPayloads) do
        local okImp, resImp = pcall(T.Import, badP)
        check(okImp and type(resImp) == 'table' and resImp.ok == false, 'Transfer.Import rejects malformed/amplified payload safely')
    end
    fresh()
    add('AH_BUY', 11178, 1, -100, now - 2, { counterparty = '=HYPERLINK("http://x","y")' })
    add('AH_BUY', 11178, 1, -100, now - 1, { counterparty = '+cmd' })
    add('AH_BUY', 11178, 1, -100, now, { seller = '@evil' })
    local csv = S.Export({ econ = econ })
    check(csv:find("'=HYPERLINK", 1, true) ~= nil and csv:find("'+cmd", 1, true) ~= nil and csv:find("'@evil", 1, true) ~= nil,
        'Store.Export prefixes leading CSV formula characters with single quote')
end)
test('Wave 1: Transfer.Import accepts hydrated deOrigin/deOrigins and MergeCharKey merges non-empty lots',function()
    assert(loadfile(root..'Analytics/Transfer.lua'))('MerchantMaster',host); local T=host.Analytics.Transfer
    fresh()
    add('AH_SELL', 11178, 3, 900, now - 10, {
        gross = 950, fee = 50,
        deOriginPack = '252567|2|200|Skycaller Shoulders;252568|1|100|Other Item',
    })
    local bundle, bErr = T.ExportBundle()
    check(type(bundle) == 'string' and bundle:sub(1, 5) == 'MMX1:', 'ExportBundle succeeds with deOriginPack: ' .. tostring(bErr))
    fresh()
    local res = T.Import(bundle)
    check(res and res.ok == true and res.imported == 1, 'Transfer.Import accepts hydrated deOrigin/deOrigins tables: ' .. tostring(res and res.err))
    local res2 = T.Import(bundle)
    check(res2 and res2.ok == true and res2.imported == 0 and res2.skipped == 1, 'Transfer.Import early-returns when #pending == 0')

    -- MergeCharKey merges live lots when both oldKey and newKey have active lots
    fresh()
    local oldK = 'Normal-Horde-Azjol-Nerub-Alice'
    local newK = 'Normal-Horde-Azjol-Nerub-Alice Stone'
    local hc = {
        [oldK] = { name = 'Alice', realm = 'Azjol-Nerub', economy = 'Normal-Horde' },
        [newK] = { name = 'Alice Stone', realm = 'Azjol-Nerub', economy = 'Normal-Horde' },
    }
    S.db.lots[oldK] = { [2447] = { { qty = 5, unit = 100, postedAt = now - 500, auctionID = 101 } } }
    S.db.lots[newK] = { [4306] = { { qty = 10, unit = 200, postedAt = now - 100, auctionID = 202 } } }
    local okM, infoM = S.MergeCharKey(oldK, newK, hc)
    check(okM == true and infoM and infoM.newKey == newK, 'MergeCharKey resolves hyphenated realm keys cleanly')
    check(S.db.lots[oldK] == nil and S.db.lots[newK][2447] ~= nil and S.db.lots[newK][4306] ~= nil,
        'MergeCharKey merges non-empty oldKey lots into non-empty newKey lots instead of dropping them')
    check(S.Roll == nil, 'dead Store.Roll removed')
end)
test('Cycle 3 #12 & #20: PruneBefore prunes DB.roll/DB.snaps before cutoff and CurrentCharAndEcon uses ResolveEconKey',function()
    fresh()
    local oldDay1 = S.DayKey(now - 3 * 86400)
    local oldDay2 = S.DayKey(now - 2 * 86400)
    local keepDay = S.DayKey(now)
    local altChar = 'Normal-Horde-Realm-OldAlt'
    add('AH_BUY', 765, 5, -500, now - 3 * 86400)
    add('AH_SELL', 765, 2, 400, now - 2 * 86400, { gross = 400, fee = 0 })
    add('AH_SELL', 765, 1, 250, now, { gross = 250, fee = 0 })
    S.SaveSnapshot(char, oldDay1, { gold = 100, econ = econ })
    S.SaveSnapshot(char, oldDay2, { gold = 200, econ = econ })
    S.SaveSnapshot(char, keepDay, { gold = 300, econ = econ })
    S.SaveSnapshot(altChar, oldDay1, { gold = 50, econ = econ })
    local res = S.PruneBefore(keepDay)
    check(res and res.ok == true, 'PruneBefore succeeds')
    check(S.db.roll[oldDay1] == nil and S.db.roll[oldDay2] == nil, 'DB.roll entries before cutoff pruned')
    check(S.db.roll[keepDay] ~= nil and S.db.roll[keepDay][char][765].sold == 1, 'DB.roll entry on cutoff retained')
    check(S.db.roll[S.ARCHIVE_DAY] == S.db.archivedRoll and S.db.archivedRoll[char][765].sold == 2, 'folded roll retained in ARCHIVE_DAY alias')
    check(S.db.snaps[char][oldDay1] == nil and S.db.snaps[char][oldDay2] == nil, 'DB.snaps entries before cutoff pruned')
    check(S.db.snaps[char][keepDay] and S.db.snaps[char][keepDay].gold == 300, 'DB.snaps entry on cutoff retained')
    check(S.db.snaps[altChar] == nil, 'empty character snap table cleaned up after pruning all old snaps')
    -- Simulate SavedVariables reload separating DB.roll[ARCHIVE_DAY] table identity
    S.db.roll[S.ARCHIVE_DAY] = { [char] = { [765] = { sold = 2, bought = 5, gross = 400 } } }
    S.Init()
    check(S.db.roll[S.ARCHIVE_DAY] == S.db.archivedRoll and S.db.archivedRoll[char][765].sold == 2, 'Store.Init re-aliases DB.roll[ARCHIVE_DAY] without doubling')

    -- #20: ResolveEconKey delegation with nil fallback
    local savedResolve = host.ResolveEconKey
    host.ResolveEconKey = function() return 'Hardcore-Alliance' end
    local _, resolvedEcon = S.CurrentCharAndEcon()
    check(resolvedEcon == 'Hardcore-Alliance', 'CurrentCharAndEcon delegates to host.ResolveEconKey when present')
    host.ResolveEconKey = nil
    local _, fallbackEcon = S.CurrentCharAndEcon()
    check(fallbackEcon == econ, 'CurrentCharAndEcon falls back cleanly when ResolveEconKey is nil')
    host.ResolveEconKey = savedResolve
end)
test('Basis source tracking (src): 6th arg preserves deMeta, rebuilds from basisEvents, resets on depletion, and merges mixed lots',function()
    fresh()
    -- 1. Craft + Buy + DE + Loot tagging with Store.Basis 3rd return value
    S.AddBasis(econ, 91001, 4, 40000, nil, 'craft')
    local q1, a1, s1 = S.Basis(econ, 91001)
    check(q1 == 4 and a1 == 10000 and s1 == 'craft', 'AddBasis 6th arg sets src=craft and Store.Basis returns it as 3rd value')

    -- Adding same source retains src; adding different source marks mixed
    S.AddBasis(econ, 91001, 2, 20000, nil, 'craft')
    local q2, a2, s2 = S.Basis(econ, 91001)
    check(q2 == 6 and a2 == 10000 and s2 == 'craft', 'Repeated AddBasis with same src keeps src=craft')

    S.AddBasis(econ, 91001, 2, 12000, nil, 'buy')
    local q3, a3, s3 = S.Basis(econ, 91001)
    check(q3 == 8 and a3 == 9000 and s3 == 'mixed', 'Mixing craft and buy lots flips src to mixed')

    -- Rebuild from DB.basisEvents preserves src (and defaults legacy 0-paid events to loot)
    local rb = S.Rebuild()
    check(rb and rb.ok == true, 'Store.Rebuild succeeds with basisEvents src metadata')
    local qr, ar, sr = S.Basis(econ, 91001)
    check(qr == 8 and ar == 9000 and sr == 'mixed', 'Store.Rebuild preserves mixed basis src across basisEvents replay')

    -- ConsumeBasis clears b.src once qty hits 0 so future lots start fresh
    S.ConsumeBasis(econ, 91001, 8)
    local q0, a0, s0 = S.Basis(econ, 91001)
    check(q0 == 0 and a0 == 0 and s0 == nil, 'ConsumeBasis clears b.src when qty reaches 0')
    S.AddBasis(econ, 91001, 3, 15000, nil, 'buy')
    local qf, af, sf = S.Basis(econ, 91001)
    check(qf == 3 and af == 5000 and sf == 'buy', 'Fresh lot after depletion takes clean src=buy instead of stale mixed')

    -- deMeta (5th arg) and src (6th arg) work together on AddBasis and AddLoot tags loot
    S.AddBasis(econ, 91002, 2, 6000, { srcItemID = 4304, srcName = 'Dense Stone' }, 'de')
    local qde, ade, sde = S.Basis(econ, 91002)
    check(qde == 2 and ade == 3000 and sde == 'de' and S.db.deOriginPool[econ][91002] ~= nil,
        '5th arg deMeta and 6th arg src=de both persist cleanly')

    S.AddLoot(91003, 'Mob', 'Dungeon', 5)
    local ql, al, sl = S.Basis(econ, 91003)
    check(ql == 5 and al == 0 and sl == 'loot', 'AddLoot sets 0-cost basis with src=loot')

    -- MergeCharKey merges legacy DB.basis src cleanly
    local oldHostDB = MerchantMasterDB
    local oldHostChar = host.app.charKey
    local oldLegacy = 'Normal-Horde-Forever-LegacyBasis'
    local newTarget = 'Normal-Horde--LegacyBasis Target'
    S.db.wealth = S.db.wealth or {}
    S.db.wealth[oldLegacy] = { econ = 'Normal-Horde', at = now - 100, cats = { bags = {} } }
    S.db.wealth[newTarget] = { econ = 'Normal-Horde', at = now, cats = { bags = {} } }
    S.db.basis[oldLegacy] = {
        [91004] = { qty = 2, avg = 1000, src = 'craft' },
        [91005] = { qty = 1, avg = 500, src = 'craft' },
    }
    S.db.basis[newTarget] = {
        [91005] = { qty = 1, avg = 700, src = 'buy' },
    }
    MerchantMasterDB = {
        chars = {
            [oldLegacy] = { name = 'LegacyBasis', realm = 'Forever', faction = 'Horde', economy = 'Normal-Horde' },
            [newTarget] = { name = 'LegacyBasis Target', firstName = 'LegacyBasis', realm = '', faction = 'Horde', economy = 'Normal-Horde' },
        },
        itemIDs = {},
    }
    host.app.charKey = newTarget
    local okM = S.MergeCharKey(oldLegacy, newTarget, MerchantMasterDB.chars)
    check(okM == true and S.db.basis[newTarget][91004].src == 'craft' and S.db.basis[newTarget][91005].src == 'mixed',
        'MergeCharKey merges basis src (preserving matching craft and flagging craft+buy as mixed)')
    MerchantMasterDB = oldHostDB
    host.app.charKey = oldHostChar
end)
test('P0 regressions AN-007, AN-013, AN-018: Transfer export/sanitize/rollback, AddLoot guards, Correct qty/fee/recompute, CSV whitespace, headless fallback',function()
    assert(loadfile(root..'Analytics/Transfer.lua'))('MerchantMaster',host); local T=host.Analytics.Transfer
    -- AN-007: ExportBundle does not mutate importedOrigins and deleted local backup can be re-imported
    fresh()
    local b1 = add('AH_BUY', 11178, 2, -200, now - 10)
    local s1 = add('AH_SELL', 11178, 1, 300, now - 5, { gross = 315, fee = 15 })
    local bundle = T.ExportBundle({})
    check(next(S.db.stats.importedOrigins) == nil, 'AN-007: ExportBundle does not populate importedOrigins')
    check(S.Correct(s1.extra.eid, { action = 'delete' }).ok, 'AN-007: local row deleted')
    local reimp = T.Import(bundle)
    check(reimp and reimp.ok and reimp.imported == 1 and reimp.skipped == 1, 'AN-007: deleted exported row can be re-imported cleanly')

    -- AN-007: deOriginPack sanitized (non-sell stripped, sell capped <=4096 & control chars removed) + origins sanitized
    fresh()
    local bigPack = '252567|1|100|Item\n\r\tName' .. string.rep('A', 5000)
    add('AH_BUY', 11178, 1, -100, now - 20, { deOriginPack = '252567|1|100|BadOnBuy' })
    add('AH_SELL', 11178, 1, 200, now - 10, { gross = 200, fee = 0, deOriginPack = bigPack, tsm = true })
    local secBundle = T.ExportBundle({})
    fresh()
    local capturedPacks = {}
    local spyOrigAppend = S.Append
    S.Append = function(r)
        capturedPacks[r.type] = r.extra and r.extra.deOriginPack
        return spyOrigAppend(r)
    end
    local impSec = T.Import(secBundle)
    S.Append = spyOrigAppend
    check(impSec and impSec.ok and impSec.imported == 2, 'AN-007: sanitized bundle imports cleanly')
    local secRows = rows()
    check(capturedPacks.AH_BUY == nil and secRows[1].extra.deOriginPack == nil, 'AN-007: deOriginPack stripped on non-sell row')
    check(type(capturedPacks.AH_SELL) == 'string' and #capturedPacks.AH_SELL == 4096 and not capturedPacks.AH_SELL:find('[%z\1-\31]')
        and type(secRows[2].extra.deOriginPack) == 'string' and #secRows[2].extra.deOriginPack <= 4096 and not secRows[2].extra.deOriginPack:find('[%z\1-\31]'),
        'AN-007: deOriginPack capped <=4096 bytes and stripped of control chars on sell row')

    -- AN-007 rollback restores craftYieldResetVersion and skips cloning untouched snaps/wealth
    fresh()
    local untouchedSnaps = S.db.snaps
    local untouchedWealth = S.db.wealth
    local prevResetVer = S.craftYieldResetVersion
    local origRebuild = S.Rebuild
    S.Rebuild = function() S.craftYieldResetVersion = prevResetVer + 9; return false end
    local rbFail = T.Import(secBundle)
    S.Rebuild = origRebuild
    check(rbFail and rbFail.ok == false and S.craftYieldResetVersion == prevResetVer
        and S.db.snaps == untouchedSnaps and S.db.wealth == untouchedWealth,
        'AN-007: rollback restores craftYieldResetVersion and leaves untouched snaps/wealth intact')

    -- AN-018: Store.AddLoot finite/non-negative guards & single notification
    fresh()
    local changeKinds = {}
    S.onChange = function(_, kind) changeKinds[#changeKinds + 1] = kind end
    S.AddLoot(0/0, 'Mob', 'Zone', 1)
    S.AddLoot(-5, 'Mob', 'Zone', 1)
    S.AddLoot(1.5, 'Mob', 'Zone', 1)
    S.AddLoot(11178, 'Mob', 'Zone', 0/0)
    S.AddLoot(11178, 'Mob', 'Zone', math.huge)
    S.AddLoot(11178, 'Mob', 'Zone', -2)
    check(#changeKinds == 0 and next(S.db.loot) == nil and next(S.db.basis) == nil, 'AN-018: AddLoot rejects NaN/inf/negative/fractional inputs')
    S.AddLoot(11178, 'Mob', 'Zone', 3)
    check(#changeKinds == 1 and changeKinds[1] == 'loot' and S.Basis(econ, 11178) == 3,
        'AN-018: AddLoot fires exactly 1 loot notification (no redundant basis changed)')
    S.onChange = nil
    check(S.Rebuild().ok and S.Basis(econ, 11178) == 3, 'AN-018: AddLoot still records basisEvents for Rebuild')

    -- AN-018: Store.Correct rejects qty=0 on positiveQtyTypes up front & clears stale fee + recomputes COGS on sale edit
    fresh()
    add('AH_BUY', 11178, 5, -500, now - 30)
    local saleC = add('AH_SELL', 11178, 2, 380, now - 20, { gross = 400, fee = 20 })
    check(saleC.cogs == 200, 'AN-018 setup: initial 2-unit sale cogs=200')
    local badZero = S.Correct(saleC.extra.eid, { action = 'edit', qty = 0 })
    check(badZero and badZero.ok == false and badZero.err == 'invalid qty', 'AN-018: Store.Correct rejects qty=0 on positiveQtyTypes up front')
    local editedSale = S.Correct(saleC.extra.eid, { action = 'edit', qty = 4, total = 760, unit = 190 })
    check(editedSale and editedSale.ok == true, 'AN-018: Store.Correct edits sale qty/total cleanly')
    local editedRow = rows()[2]
    check(editedRow.cogs == 400 and editedRow.extra.fee == nil and editedRow.extra.gross == nil,
        'AN-018: Store.Correct clears stale fee/gross and recomputes COGS for edited qty (400)')

    -- AN-018: CSV formula neutralization with leading whitespace or newline
    fresh()
    add('AH_BUY', 11178, 1, -100, now - 3, { counterparty = '  =1+1' })
    add('AH_BUY', 11178, 1, -100, now - 2, { counterparty = '\n+cmd' })
    add('AH_BUY', 11178, 1, -100, now - 1, { seller = '\t-2+3' })
    local csvWS = S.Export({ econ = econ })
    check(csvWS:find("'  =1+1", 1, true) ~= nil and csvWS:find("'\n+cmd", 1, true) ~= nil and csvWS:find("'\t-2+3", 1, true) ~= nil,
        'AN-018: Store.Export neutralizes leading-whitespace and newline CSV formula prefixes')

    -- AN-013: Store headless changed() fallback invalidates StockPortfolioModel and marks MinimizedBar dirty
    fresh()
    local spmCalls, minCalls = 0, 0
    local savedInv = host.Analytics.Inventory
    local savedSPM, savedMB, savedMin = host.StockPortfolioModel, host.MinimizedBar, host.app._minimized
    host.Analytics.Inventory = nil
    host.StockPortfolioModel = { Invalidate = function() spmCalls = spmCalls + 1 end }
    host.MinimizedBar = { MarkDirty = function() minCalls = minCalls + 1 end }
    host.app._minimized = true
    S.onChange = nil
    add('AH_BUY', 11178, 1, -100, now)
    check(spmCalls >= 1 and minCalls >= 1, 'AN-013: Store headless changed() invalidates StockPortfolioModel and marks MinimizedBar dirty')
    host.Analytics.Inventory = savedInv
    host.StockPortfolioModel = savedSPM
    host.MinimizedBar = savedMB
    host.app._minimized = savedMin
end)
test('P1 performance regressions AN-022, AN-024, AN-025 CorrectBatch, AN-032',function()
    assert(loadfile(root..'Analytics/Transfer.lua'))('MerchantMaster',host); local T=host.Analytics.Transfer
    -- AN-022: Store.Rebuild and Transfer.Import do not trigger O(N) NotifyOwnershipChange storms when onChange is nil or set
    fresh()
    for i=1,20 do add('AH_BUY', 11178, 1, -100, now - 100 + i) end
    local payload20 = T.ExportBundle({})
    local notifyCalls = 0
    local savedInv = host.Analytics.Inventory
    host.Analytics.Inventory = { NotifyOwnershipChange = function() notifyCalls = notifyCalls + 1 end }
    local onChangeSawNil = false
    local onChangeCalls = 0
    S.onChange = function() onChangeCalls = onChangeCalls + 1 end
    local origAppend = S.Append
    S.Append = function(row)
        if S._replaying and S.onChange == nil then onChangeSawNil = true end
        return origAppend(row)
    end
    check(S.Rebuild().ok, 'AN-022: Store.Rebuild succeeds with onChange preserved')
    S.Append = origAppend
    check(not onChangeSawNil and onChangeCalls == 1 and notifyCalls == 0,
        'AN-022: Store.Rebuild preserves onChange, fires it once at publish, and triggers 0 NotifyOwnershipChange during replay')
    S.onChange = nil
    notifyCalls = 0
    check(S.Rebuild().ok and notifyCalls == 1,
        'AN-022: headless Store.Rebuild fires NotifyOwnershipChange once at publish (not 20x per replayed row)')

    -- AN-022: Transfer.Import suppresses per-row notifications and fires 0 on rollback, 1 on commit
    fresh()
    notifyCalls = 0
    S.onChange = nil
    local impOk = T.Import(payload20)
    check(impOk and impOk.ok and impOk.imported == 20 and notifyCalls == 1,
        'AN-022: headless Transfer.Import of 20 rows fires NotifyOwnershipChange exactly once (got ' .. tostring(notifyCalls) .. ')')
    fresh()
    notifyCalls = 0
    onChangeCalls = 0
    S.onChange = function() onChangeCalls = onChangeCalls + 1 end
    local origRebuild = S.Rebuild
    S.Rebuild = function() return { ok = false, err = 'forced' } end
    local impFail = T.Import(payload20)
    S.Rebuild = origRebuild
    check(impFail and impFail.ok == false and notifyCalls == 0 and onChangeCalls == 0 and S._suppressNotify == nil and type(S.onChange) == 'function',
        'AN-022: failed Transfer.Import rollback fires 0 notifications, restores _suppressNotify, and never nils Store.onChange')
    S.onChange = nil
    host.Analytics.Inventory = savedInv

    -- AN-024: itemMeta migrated & nilled, PrepareForLogout strips ARCHIVE_DAY aliases, deOriginPool omits non-DE entries & uses max(preConsumeBQty, dePoolQty)
    fresh()
    MerchantMasterLedgerDB = {
        schema = 1,
        itemStats = {},
        itemMeta = { [econ] = { [2447] = { minSell = 123, maxSell = 456 } } },
        deOriginPool = { [econ] = { [9991] = { { srcItemID = 0, qty = 5, cost = 500 } }, [9992] = { { srcItemID = 0, qty = 2, cost = 100 }, { srcItemID = 4304, srcName = 'Dense Stone', qty = 4, cost = 4000 } } } },
    }
    S.Init()
    check(S.db.itemMeta == nil and S.db.itemStats[econ][2447] and S.db.itemStats[econ][2447].minSell == 123,
        'AN-024: Store.Init migrates legacy DB.itemMeta into DB.itemStats and nils DB.itemMeta')
    check(S.db.deOriginPool[econ][9991] == nil and S.db.deOriginPool[econ][9992] and #S.db.deOriginPool[econ][9992] == 1 and S.db.deOriginPool[econ][9992][1].srcItemID == 4304,
        'AN-024: Store.Init strips legacy srcItemID=0 entries from DB.deOriginPool')
    check(S.Rebuild().ok and S.db.itemMeta == nil, 'AN-024: Store.Rebuild keeps DB.itemMeta == nil')

    fresh()
    S.AddBasis(econ, 88001, 10, 5000, nil, 'buy')
    check(S.db.deOriginPool[econ] == nil or S.db.deOriginPool[econ][88001] == nil,
        'AN-024: non-DE AddBasis does not allocate DB.deOriginPool entry')
    S.AddBasis(econ, 88002, 4, 4000, { srcItemID = 4304, srcName = 'Dense Stone' }, 'de')
    S.AddBasis(econ, 88002, 6, 3000, nil, 'buy')
    check(S.db.deOriginPool[econ][88002] and #S.db.deOriginPool[econ][88002] == 1,
        'AN-024: mixed DE + Buy keeps only srcItemID > 0 entry in deOriginPool')
    local c1, m1, de1 = S.ConsumeBasis(econ, 88002, 5)
    check(m1 == 0 and c1 == 3500 and de1 and #de1 == 1 and de1[1].srcItemID == 4304 and de1[1].qty == 2 and de1[1].srcCost == 2000,
        'AN-024: mixed ConsumeBasis(5 of 10) allocates proportional 2/4 DE origin (cost 2000) via denom=max(preConsumeBQty, dePoolQty)')
    local c2, m2, de2 = S.ConsumeBasis(econ, 88002, 5)
    check(m2 == 0 and c2 == 3500 and de2 and #de2 == 1 and de2[1].qty == 2 and de2[1].srcCost == 2000 and S.db.deOriginPool[econ][88002] == nil,
        'AN-024: depleting mixed basis consumes remaining DE origin and clears pool entry')

    fresh()
    add('AH_BUY', 765, 5, -500, now - 3 * 86400)
    S.AddLoot(765, 'Mob', 'Zone', 4, { time = now - 3 * 86400 })
    check(S.PruneBefore(S.DayKey(now)).ok, 'AN-024 setup: PruneBefore creates ARCHIVE_DAY aliases')
    check(S.db.roll[S.ARCHIVE_DAY] == S.db.archivedRoll and S.db.loot[S.ARCHIVE_DAY] == S.db.archivedLoot,
        'AN-024: ARCHIVE_DAY aliases active at runtime')
    S.PrepareForLogout()
    check(S.db.roll[S.ARCHIVE_DAY] == nil and S.db.loot[S.ARCHIVE_DAY] == nil and S.db.itemMeta == nil,
        'AN-024: PrepareForLogout strips duplicate ARCHIVE_DAY aliases and itemMeta')
    check(S.db.archivedRoll[char][765].bought == 5 and S.db.archivedLoot[char]['765|Mob|Zone'] == 4,
        'AN-024: PrepareForLogout preserves archivedRoll and archivedLoot intact')
    S.Init()
    check(S.db.roll[S.ARCHIVE_DAY] == S.db.archivedRoll and S.db.loot[S.ARCHIVE_DAY] == S.db.archivedLoot,
        'AN-024: subsequent Store.Init re-aliases ARCHIVE_DAY cleanly without doubling')
    check(S.db.archivedRoll[char][765].bought == 5 and S.db.archivedLoot[char]['765|Mob|Zone'] == 4,
        'AN-024: archivedRoll/archivedLoot counts stay exact across logout + reload')

    -- AN-025 helper: Store.CorrectBatch repairs multiple rows in a single replay/version bump
    fresh()
    add('AH_BUY', 2447, 10, -1000, now - 100)
    local bRow1 = add('AH_SELL', 0, 2, 400, now - 50, { name = 'Peacebloom', gross = 400, fee = 0 })
    local bRow2 = add('AH_SELL', 0, 3, 600, now - 40, { name = 'Peacebloom', gross = 600, fee = 0 })
    local verBeforeBatch = S.version
    local bRes = S.CorrectBatch({
        { eid = bRow1.extra.eid, correction = { action = 'edit', itemID = 2447 } },
        { eid = bRow2.extra.eid, correction = { action = 'edit', itemID = 2447 } },
    })
    check(bRes and bRes.ok and bRes.repaired == 2 and S.version == verBeforeBatch + 1,
        'AN-025: Store.CorrectBatch repairs 2 blank rows in a single replay (version bumped once)')
    check(S.Basis(econ, 2447) == 5, 'AN-025: Store.CorrectBatch recomputes FIFO basis across both repaired sales (10 - 2 - 3 = 5)')

    -- AN-032: ListPendingCharMerges tallies rowCount in a single cached pass over DB.days (not O(Candidates * Days))
    fresh()
    local dA, dB, dC = S.DayKey(now - 3 * 86400), S.DayKey(now - 2 * 86400), S.DayKey(now - 86400)
    local old1, old2, old3 = 'Normal-Horde-Forever-Alpha', 'Normal-Horde-Forever-Beta', 'Normal-Horde-Forever-Gamma'
    local new1, new2, new3 = 'Normal-Horde-Forever-Alpha One', 'Normal-Horde-Forever-Beta Two', 'Normal-Horde-Forever-Gamma Three'
    local hc32 = {
        [old1] = { name = 'Alpha', realm = 'Forever', economy = 'Normal-Horde' },
        [old2] = { name = 'Beta', realm = 'Forever', economy = 'Normal-Horde' },
        [old3] = { name = 'Gamma', realm = 'Forever', economy = 'Normal-Horde' },
        [new1] = { name = 'Alpha One', realm = 'Forever', economy = 'Normal-Horde' },
        [new2] = { name = 'Beta Two', realm = 'Forever', economy = 'Normal-Horde' },
        [new3] = { name = 'Gamma Three', realm = 'Forever', economy = 'Normal-Horde' },
    }
    S.db.days[dA] = { s = S.PackRows({
        { time = now - 3 * 86400, char = old1, econ = 'Normal-Horde', type = 'AH_BUY', itemID = 2447, qty = 1, unit = 10, total = -10, where = 'AH', extra = { eid = 'c1' } },
        { time = now - 3 * 86400 + 1, char = old2, econ = 'Normal-Horde', type = 'AH_BUY', itemID = 2447, qty = 1, unit = 10, total = -10, where = 'AH', extra = { eid = 'c2' } },
    }) }
    S.db.days[dB] = { s = S.PackRows({
        { time = now - 2 * 86400, char = old1, econ = 'Normal-Horde', type = 'AH_BUY', itemID = 2447, qty = 1, unit = 10, total = -10, where = 'AH', extra = { eid = 'c3' } },
        { time = now - 2 * 86400 + 1, char = old3, econ = 'Normal-Horde', type = 'AH_BUY', itemID = 2447, qty = 1, unit = 10, total = -10, where = 'AH', extra = { eid = 'c4' } },
    }) }
    S.db.days[dC] = { s = S.PackRows({
        { time = now - 86400, char = old3, econ = 'Normal-Horde', type = 'AH_BUY', itemID = 2447, qty = 1, unit = 10, total = -10, where = 'AH', extra = { eid = 'c5' } },
    }) }
    S.db.archivedDays[dA] = { r = {
        { time = now - 5 * 86400, char = old2, econ = 'Normal-Horde', type = 'REPAIR', itemID = 0, qty = 0, unit = 0, total = -5, where = 'V', extra = { eid = 'c6' } },
    } }
    S.ClearUnpackedCache()
    local unpackCalls = 0
    local origUnpack = S.UnpackDayString
    S.UnpackDayString = function(str) unpackCalls = unpackCalls + 1; return origUnpack(str) end
    local pend1 = S.ListPendingCharMerges(hc32)
    local unpackAfter1 = unpackCalls
    local pend2 = S.ListPendingCharMerges(hc32)
    local unpackAfter2 = unpackCalls
    S.UnpackDayString = origUnpack
    local rcByKey = {}
    for _, e in ipairs(pend1) do rcByKey[e.oldKey] = e.rowCount end
    check(rcByKey[old1] == 2 and rcByKey[old2] == 2 and rcByKey[old3] == 2,
        'AN-032: single-pass tally computes exact rowCount across DB.days and legacy DB.archivedDays tables')
    check(unpackAfter1 == 3 and unpackAfter2 == 3,
        'AN-032: ListPendingCharMerges unpacks 3 packed days once across 3 candidates and 0 times on cached repeat (got ' .. tostring(unpackAfter1) .. ', ' .. tostring(unpackAfter2) .. ')')
    check(#pend2 == #pend1, 'AN-032: cached repeat returns identical candidate count')
end)

test('Phase 3 Store regressions: AN-040, AN-042, AN-053, AN-054, AN-056', function()
    -- AN-040-Store: CoalesceRows direction bucket, nil cogs preservation, profit/extra summing, est promotion
    fresh()
    local coalSales = S.CoalesceRows({
        { time = now - 60, char = char, econ = econ, type = 'AH_SELL', itemID = 4306, qty = 2, unit = 500, total = 980, cogs = 400, profit = 550, extra = { gross = 1000, fee = 50, depositReturned = 30, rep = 10, favor = 5, relisted = 1, repriced = 2, deSrcCost = 300, allocBasis = 120, depLost = 15, eid = 'cs1' } },
        { time = now - 30, char = char, econ = econ, type = 'AH_SELL', itemID = 4306, qty = 3, unit = 500, total = 1470, cogs = 600, profit = 825, extra = { gross = 1500, fee = 75, depositReturned = 45, estUnits = 2, rep = 20, favor = 10, relisted = 3, repriced = 4, deSrcCost = 450, allocBasis = 180, depLost = 25, eid = 'cs2' } },
    }, 300)
    check(#coalSales == 1, 'AN-040: two matching AH_SELL rows coalesce into 1')
    local cs = coalSales[1]
    check(cs.qty == 5 and cs.total == 2450 and cs.cogs == 1000 and cs.profit == 1375 and cs.fee == 125,
        'AN-040: coalesced row sums qty, total, cogs, profit, and fee')
    check(cs.extra.gross == 2500 and cs.extra.depositReturned == 75 and cs.extra.estUnits == 2 and cs.extra.est == 1,
        'AN-040: coalesced row sums gross/depositReturned/estUnits and sets est=1 when estUnits>0')
    check(cs.extra.rep == 30 and cs.extra.favor == 15 and cs.extra.relisted == 4 and cs.extra.repriced == 6 and cs.extra.deSrcCost == 750 and cs.extra.allocBasis == 300 and cs.extra.depLost == 40,
        'AN-040: coalesced row sums all additive extra fields')
    local coalBuys = S.CoalesceRows({
        { time = now - 60, char = char, econ = econ, type = 'AH_BUY', itemID = 4306, qty = 1, unit = 100, total = -100, extra = { eid = 'cb1' } },
        { time = now - 50, char = char, econ = econ, type = 'AH_BUY', itemID = 4306, qty = 2, unit = 100, total = -200, extra = { eid = 'cb2' } },
    }, 300)
    check(#coalBuys == 1 and coalBuys[1].cogs == nil and coalBuys[1].profit == nil,
        'AN-040: coalesced AH_BUY keeps nil cogs and nil profit (never coerces nil to 0)')
    local coalDir = S.CoalesceRows({
        { time = now - 60, char = char, econ = econ, type = 'MAIL_ITEM', itemID = 4306, qty = 5, unit = 0, total = 0, extra = { direction = 'in', counterparty = 'Alt', eid = 'cd1' } },
        { time = now - 50, char = char, econ = econ, type = 'MAIL_ITEM', itemID = 4306, qty = 5, unit = 0, total = 0, extra = { direction = 'out', counterparty = 'Alt', eid = 'cd2' } },
    }, 300)
    check(#coalDir == 2, 'AN-040: opposing extra.direction (in vs out) never coalesces')

    -- AN-042: Live serviceGroup custody in Store.Append + CRAFT qty==0 serviceSpell guard
    fresh()
    add('AH_BUY', 4306, 10, -1000, now - 500) -- own 10 Silk @ 100c
    -- Customer sends 4 Silk (mat_in), crafter crafts Robe (item 7058) consuming 4 Silk, then mails Robe (output_out)
    S.Append({ time = now - 400, char = char, econ = econ, type = 'MAIL_ITEM', itemID = 4306, qty = 4, total = 0, where = 'Mail', extra = { serviceGroup = 'svc:live:1', serviceRole = 'mat_in', direction = 'in' } })
    S.Append({ time = now - 350, char = char, econ = econ, type = 'CRAFT', itemID = 7058, qty = 1, total = 0, where = 'Tailoring', extra = { serviceGroup = 'svc:live:1', serviceRole = 'craft', reagents = { { 4306, 4 } } } })
    local liveQtyAfterCraft = S.Basis(econ, 4306)
    check(liveQtyAfterCraft == 10, 'AN-042: live service craft draws customer reagents from live custody without consuming crafter basis (got ' .. tostring(liveQtyAfterCraft) .. ')')
    local outRow = S.Append({ time = now - 300, char = char, econ = econ, type = 'MAIL_ITEM', itemID = 7058, qty = 1, total = 0, where = 'Mail', extra = { serviceGroup = 'svc:live:1', serviceRole = 'output_out', direction = 'out' } })
    check(outRow and outRow.cogs == 0 and S.Basis(econ, 7058) == 0 and S.Basis(econ, 4306) == 10,
        'AN-042: live output_out reconciles serviceExpensed and custody matching replay (own silk=10, robe basis=0)')
    -- CRAFT with qty==0, itemID>0, extra.serviceSpell must NEVER add phantom 1-unit basis
    local svcSpellRow = S.Append({ time = now - 200, char = char, econ = econ, type = 'CRAFT', itemID = 7058, qty = 0, total = 0, where = 'Enchanting', extra = { serviceSpell = 'Enchant Chest', reagents = { { 4306, 1 } } } })
    check(svcSpellRow ~= nil and svcSpellRow.cogs == 100 and S.Basis(econ, 7058) == 0 and S.Basis(econ, 4306) == 9,
        'AN-042: CRAFT with qty==0 and serviceSpell consumes reagent cost without creating phantom 1-unit output basis')

    -- AN-053: EnsureReplayBase reverses CRAFT reagents, DESTROY, FAVOR_SPEND, CRATE_TURNIN/FAVOR_GAIN; replay orders DE; PruneBefore _day + cache
    fresh()
    -- Seed raw rows then wipe DB.replayBase to exercise EnsureReplayBase backward undo + Rebuild
    S.AddBasis(econ, 2447, 10, 1000) -- opening reagent stock (10 @ 100c)
    S.Append({ time = now - 900, char = char, econ = econ, type = 'CRAFT', itemID = 2448, qty = 2, total = 0, where = 'Alchemy', extra = { reagents = { { 2447, 4 } } } }) -- basis 2447:6, 2448:2@200c
    S.Append({ time = now - 800, char = char, econ = econ, type = 'DESTROY', itemID = 2448, qty = 1, total = 0, where = 'Mill', extra = { outputs = '2449:2:200' } }) -- basis 2448:1@200, 2449:2@100
    S.Append({ time = now - 700, char = char, econ = econ, type = 'CRATE_TURNIN', itemID = 2447, qty = 1, total = 50, where = 'Crate', extra = { favor = 100 } }) -- cogs=100, favorCostSum+=50, favorGainSum+=100
    S.Append({ time = now - 650, char = char, econ = econ, type = 'FAVOR_GAIN', itemID = 0, qty = 50, total = 0, where = 'Quest', extra = { favor = 50 } }) -- favorGainSum+=50 -> 150
    S.Append({ time = now - 600, char = char, econ = econ, type = 'FAVOR_SPEND', itemID = 2450, qty = 1, total = -200, where = 'Vendor', extra = { favor = 100, favorCopperValue = 300 } }) -- 2450:1@500c
    local preFavCost, preFavGain = S.db.stats.favorCostSum, S.db.stats.favorGainSum
    local preB2447, preB2448, preB2449, preB2450 = S.Basis(econ, 2447), S.Basis(econ, 2448), S.Basis(econ, 2449), S.Basis(econ, 2450)
    -- Simulate pre-replayBase legacy DB (remove basisEvents for opening stock so opening stock lives in DB.basis only)
    S.db.basisEvents = {}
    S.db.replayBase = nil
    S.EnsureReplayBase()
    local rbRes = S.Rebuild()
    check(rbRes and rbRes.ok, 'AN-053: Rebuild after EnsureReplayBase succeeds cleanly')
    check(S.db.stats.favorCostSum == preFavCost and S.db.stats.favorGainSum == preFavGain,
        'AN-053: EnsureReplayBase reverses CRATE_TURNIN/FAVOR_GAIN without doubling favor sums (cost ' .. tostring(S.db.stats.favorCostSum) .. '/' .. tostring(preFavCost) .. ', gain ' .. tostring(S.db.stats.favorGainSum) .. '/' .. tostring(preFavGain) .. ')')
    check(S.Basis(econ, 2447) == preB2447 and S.Basis(econ, 2448) == preB2448 and S.Basis(econ, 2449) == preB2449 and S.Basis(econ, 2450) == preB2450,
        'AN-053: EnsureReplayBase accurately reverses CRAFT reagents, DESTROY outputs, and FAVOR_SPEND basis')

    -- AN-053(b): replay() orders DISENCHANT_BROKEN ahead of DISENCHANT_RECEIVE even if RECEIVE timestamp is earlier
    fresh()
    add('AH_BUY', 9001, 1, -1000, now - 500)
    S.Append({ time = now - 300, char = char, econ = econ, type = 'DISENCHANT_RECEIVE', itemID = 10940, qty = 2, unit = 0, total = 0, where = 'DE', extra = { deGroup = 'dg_ooo', srcItemID = 9001, allocBasis = 0, marketValue = 500, costCarryover = true } })
    S.Append({ time = now - 290, char = char, econ = econ, type = 'DISENCHANT_BROKEN', itemID = 9001, qty = 1, unit = 0, total = 0, where = 'DE', extra = { deGroup = 'dg_ooo' } })
    local deRes = S.Rebuild()
    check(deRes and deRes.ok, 'AN-053: out-of-order DE rebuild succeeds')
    local dq, davg = S.Basis(econ, 10940)
    check(dq == 2 and davg == 500, 'AN-053: DISENCHANT_BROKEN executes before DISENCHANT_RECEIVE in same deGroup (qty=2, avg=500, got ' .. tostring(dq) .. '@' .. tostring(davg) .. ')')

    -- AN-053(c): PruneBefore respects stored _day bucket key (TZ/DST shift) and clears unpackedCache
    fresh()
    local dShiftOld = '2026-03-01'
    local dShiftCut = '2026-03-02'
    -- Store row under 2026-03-01 even though row.time maps to a later day in current TZ
    S.db.days[dShiftOld] = { s = S.PackRows({
        { time = now - 3600, char = char, econ = econ, type = 'AH_BUY', itemID = 9991, qty = 3, unit = 100, total = -300, where = 'AH', extra = { eid = 'tz1' } },
    }) }
    S.db.days[dShiftCut] = { r = {} }
    S.SelectRows({ from = dShiftOld, to = dShiftCut }) -- warm unpackedCache for dShiftOld
    local prRes = S.PruneBefore(dShiftCut)
    check(prRes and prRes.ok and S.db.days[dShiftOld] == nil, 'AN-053: PruneBefore deletes stored bucket < cutoff')
    local bShiftQty = S.Basis(econ, 9991)
    local rbShift = S.Rebuild()
    check(rbShift and rbShift.ok and S.Basis(econ, 9991) == 3,
        'AN-053: PruneBefore checkpointed row by stored _day bucket so Rebuild preserves basis=3 (got ' .. tostring(S.Basis(econ, 9991)) .. ', pre=' .. tostring(bShiftQty) .. ')')

    -- AN-054: DB.ret 14d TTL, CloseUnits validation & no-match guard, itemMeta 0c guard, EstimateBytes 16 tables + PackDay cache bust, SelectRows DST-safe
    fresh()
    S.db.ret[char] = { [4306] = { { qty = 5, at = now - 15 * 86400, reason = 'expire' } } }
    local relOld, repOld = S.PostLot(char, econ, 4306, 5, 200, 10, now)
    check(relOld == 0 and repOld == 0 and S.db.ret[char][4306] == nil,
        'AN-054: DB.ret entries older than 14d are pruned on PostLot and empty item pool removed')
    local verBeforeBadClose = S.version
    local mBad1, mBad2, mBad3 = S.CloseUnits(char, 4306, nil, 'sell', now)
    local mBadInf = S.CloseUnits(char, 4306, math.huge, 'cancel', now)
    local mNoMatch = S.CloseUnits(char, 99999, 2, 'sell', now)
    check(mBad1 == 0 and mBad2 == 0 and mBad3 == 0 and mBadInf == 0 and mNoMatch == 0 and S.version == verBeforeBadClose,
        'AN-054: CloseUnits rejects nil/inf qty and does not bump version or UpdateTodayListedSnap on matched==0')
    S.Append({ time = now - 100, char = char, econ = econ, type = 'TRADE_SELL', itemID = 4306, qty = 1, unit = 0, total = 0, where = 'Trade' })
    S.Append({ time = now - 90, char = char, econ = econ, type = 'TRADE_SELL', itemID = 4306, qty = 1, unit = 500, total = 500, where = 'Trade', extra = { gross = 500 } })
    local meta4306 = S.db.itemStats[econ] and S.db.itemStats[econ][4306]
    check(meta4306 and meta4306.minSell == 500 and meta4306.maxSell == 500,
        'AN-054: itemMeta skips 0c free trades for minSell/maxSell')
    local bEmpty = S.EstimateBytes()
    S.db.inventory = { [char] = { bags = { [4306] = 20, [2447] = 10 }, bank = { [4306] = 5 } } }
    S.db.guildInventory = { ['GuildA'] = { econ = econ, tabItems = { [4306] = 10 } } }
    S.db.ownedAuctions = { [char] = { active = { [4306] = 5 }, updatedAt = now } }
    S.db.inTransitMail = { { toChar = char, items = { [4306] = 3 } } }
    S.db.craftYieldStats = { [1234] = { rolls = { [1] = 2, [2] = 3 } } }
    S.db.stats.importedOrigins['origin_a'] = 1
    S.version = S.version + 1
    local bWithExtra = S.EstimateBytes()
    check(bWithExtra > bEmpty + 400, 'AN-054: EstimateBytes counts inventory/guild/ownedAuctions/inTransitMail/craftYieldStats/importedOrigins')
    local todayKey = S.DayKey(now)
    S.PackDay(todayKey)
    check(S._bytesCacheVer == nil, 'AN-054: PackDay clears _bytesCacheVer')
    local sel7d = S.SelectRows({ period = '7d' })
    check(type(sel7d) == 'table' and #sel7d >= 2, 'AN-054: SelectRows civil-day 7d query returns rows cleanly')

    -- AN-056-StoreCap: UpdateTodayListedSnap intraday sync, >52h lot filter, DST repeated hour non-collision, alt preservation, 7-day parity
    fresh()
    local tCur = math.floor(now / 3600) * 3600 + 600
    local origNow = _G.time
    _G.time = function() return tCur end
    local dkCur = S.DayKey(tCur)
    local ekCur = S.IntradayPointKey(tCur)
    local otherChar = 'Normal-Alliance-Forever-Jaina'
    S.SaveSnapshot(char, dkCur, { gold = 100000, items = 50000, listed = 0, econ = econ, time = tCur })
    -- Add second-economy char into same intraday point, then re-save char -> must preserve otherChar!
    S.SaveHistoricalIntradayPoint(dkCur, tCur, { [otherChar] = { gold = 75000, items = 25000, listed = 0, econ = 'Normal-Alliance' } }, { now = tCur })
    S.SaveSnapshot(char, dkCur, { gold = 110000, items = 50000, listed = 0, econ = econ, time = tCur })
    local ptCur = S.FindIntradayPoint(S.db.intradaySnaps[dkCur], tCur)
    check(ptCur and ptCur.chars[otherChar] and ptCur.chars[otherChar].gold == 75000 and ptCur.chars[otherChar].backfilled == true,
        'AN-056: SaveSnapshot preserves existing chars (incl. backfilled second-economy chars) in same intraday point')
    -- Post fresh lot + expired >52h lot; UpdateTodayListedSnap must sync intraday listed and exclude >52h lot
    S.PostLot(char, econ, 4306, 2, 1000, 10, tCur - 60 * 3600) -- >52h expired
    S.PostLot(char, econ, 4306, 3, 2000, 10, tCur - 60) -- fresh: 6000c
    local sumQty, sumMin = S.GetEconListedSummary(econ, 4306)
    check(sumQty == 3 and sumMin == 2000, 'AN-056: GetEconListedSummary excludes >52h expired lots')
    check(S.db.snaps[char][dkCur].listed == 6000 and ptCur.chars[char].listed == 6000,
        'AN-056: UpdateTodayListedSnap filters >52h lots and syncs active intraday point listed (got snap=' .. tostring(S.db.snaps[char][dkCur].listed) .. ', intra=' .. tostring(ptCur.chars[char].listed) .. ')')
    -- DST repeated hour simulation: two epoch hours producing same local %H both survive in intradaySnaps
    local tDst1 = tCur - 3 * 3600
    local tDst2 = tDst1 + 3600
    local origDate = _G.date
    _G.date = function(fmt, t)
        if fmt == '%H' and (t == math.floor(tDst1 / 3600) * 3600 or t == math.floor(tDst2 / 3600) * 3600 or t == tDst1 or t == tDst2) then
            return '01'
        end
        return origDate(fmt, t)
    end
    S.SaveHistoricalIntradayPoint(dkCur, tDst1, { [char] = { gold = 1000, items = 0, listed = 0, econ = econ } }, { now = tCur })
    S.SaveHistoricalIntradayPoint(dkCur, tDst2, { [char] = { gold = 2000, items = 0, listed = 0, econ = econ } }, { now = tCur })
    _G.date = origDate
    local pDst1 = S.FindIntradayPoint(S.db.intradaySnaps[dkCur], tDst1)
    local pDst2 = S.FindIntradayPoint(S.db.intradaySnaps[dkCur], tDst2)
    check(pDst1 and pDst2 and pDst1 ~= pDst2 and pDst1.chars[char].gold == 1000 and pDst2.chars[char].gold == 2000,
        'AN-056: DST fall-back repeated hour stores both epoch-hour points without overwriting')
    -- 7-day calendar parity: today-7 (8th calendar day) rejected by SaveHistoricalIntradayPoint
    local curDayNum = S.DayKeyToDayNum(dkCur)
    local dk7Ago = S.DayNumToDayKey(curDayNum - 7)
    local t7Ago = tCur - 7 * 86400 + 60
    check(S.SaveHistoricalIntradayPoint(dk7Ago, t7Ago, { [char] = { gold = 500, items = 0, listed = 0, econ = econ } }, { now = tCur }) == false,
        'AN-056: SaveHistoricalIntradayPoint rejects 8th calendar day (today-7) matching 7-day SaveSnapshot pruning')
    _G.time = origNow
end)
print(string.format('Accounting store: %d cases, %d assertions, 0 failures',cases,assertions))
