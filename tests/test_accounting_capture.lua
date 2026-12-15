local host={Analytics={},app={}}
_G.MerchantMasterLedgerDB={schema=1,stats={chars={}}}
local ns=host.Analytics
ns.Model={GetIndexes=function() return {RECIPE_BY_SCROLL={}} end,ItemName=function(id) return 'Item '..id end}
assert(loadfile((((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./") .. "../Analytics/Store.lua")))("MerchantMaster",host)
assert(loadfile((((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./") .. "../Analytics/Inventory.lua")))("MerchantMaster",host)
ns.Store.Init()
_G.CreateFrame=function() return {SetScript=function() end,RegisterEvent=function() end} end
_G.MerchantMasterAPI={API_VERSION=1}; _G.MerchantMasterDB={chars={["Alt-Realm"]={},["Normal-Horde-Alt"]={name="Alt"},["Legacy-Realm"]={bags={["Old Item"]=6}}},itemIDs={["Old Item"]=18}}
assert(loadfile((((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./") .. "../Analytics/Capture.lua")) )("MerchantMaster",host)
local inv=assert(ns.Inventory)
ns.Capture._testReady=true
local assertions=0
local function check(cond,msg) assertions=assertions+1; if not cond then error("ASSERTION FAILED: "..tostring(msg),2) end end
local function eq(a,b,msg) check(a==b,(msg or "value")..": got "..tostring(a)..", expected "..tostring(b)) end
do
inv.RecordInTransitMail("Alt-Realm",{{itemID=17,qty=3}},0,ns.Store.Now())
local d=inv.GetItemBreakdown(17)
eq(d.inTransit,3,"pending mail count")
inv.ScanCurrentChar({char="Main-Realm",econ="Main-Realm",bags={[17]=4}})
d=inv.GetItemBreakdown(17)
eq(d.bags,4,"bag count")
eq(d.total,7,"combined count")
local rows=inv.GetAllItems()
eq(#rows,2,"flat item count includes offline alt inventory")
inv.ScanCurrentChar({char="Stale-Realm-Alt",econ="Stale-Realm",bags={},bank={[99]=2}})
local stale=ns.Store.db.inventory["Stale-Realm-Alt"]
stale.updatedAt=ns.Store.Now(); stale.bankAt=1
local staleBreakdown=inv.GetItemBreakdown(99,"Stale-Realm")
check(staleBreakdown.byChar[1].stale,"old bank snapshot stays stale after a fresh bag scan")
_G.MerchantMasterDB.chars["Stale-Realm-Alt"]={name="Alt"}
eq(inv.GetItemBreakdown(99,"Stale-Realm").byChar[1].shortName,"Alt","inventory character label uses display name")
_G.GetMoney=function() return 1000 end
local durability=50
local repairAction="none"
_G.GetInventoryItemDurability = function(slot) check(type(slot) == "number", "durability slot must be numeric"); return durability, 100 end
_G.GetRepairAllCost=function() return 200 end
_G.RepairAllItems=function(guild) if not guild and repairAction=="repair" then durability=70; _G.GetMoney=function() return 800 end end end
local composeMoney,composeCOD,composePostage=500,0,30
_G.GetSendMailMoney=nil
_G.GetSendMailCOD=nil
_G.SetSendMailMoney=function(value) composeMoney=value end
_G.SetSendMailCOD=function(value) composeCOD=value end
_G.GetSendMailPrice=function() return composePostage end
_G.SendMail=function() composeMoney,composeCOD,composePostage=0,0,0 end
_G.ATTACHMENTS_MAX_SEND=1
_G.GetSendMailItem=function() return "Item",nil,2 end
_G.GetSendMailItemLink=function() return "|Hitem:17|h" end
ns.Capture.InstallHooks()
_G.SetSendMailMoney(500); _G.SetSendMailCOD(0); _G.SendMail("Alt")
ns.Capture.OnEvent(nil,"MAIL_FAILED")
ns.Capture.OnEvent(nil,"MAIL_SEND_SUCCESS")
local failedDay=ns.Store.db.days[ns.Store.DayKey()]; local failedMailRows=failedDay and failedDay.r or {}
eq(#failedMailRows,0,"failed mail call records no accounting event")
composeMoney,composePostage=500,30
_G.SetSendMailMoney(500); _G.SetSendMailCOD(0); _G.SendMail("Alt")
ns.Capture.OnEvent(nil,"MAIL_SEND_SUCCESS")
local transit=ns.Inventory.GetItemBreakdown(17)
eq(transit.inTransit,5,"pending transfer combines across mails")
local rows=ns.Store.db.days[ns.Store.DayKey()].r
local sent,postage=false,false
for _,row in ipairs(rows) do if row.type=="MONEY_TRANSFER" and row.total==-500 then sent=true elseif row.type=="POSTAGE" and row.total==-30 then postage=true end end
check(sent and postage,"sent gold and postage only after completion")
_G.MerchantMasterDB.chars["Normal-Horde-Forever-Player"]={name="Main"}
host.app.charKey="Normal-Horde-Alt"
inv.RecordInTransitMail("Normal-Horde-Alt",{{itemID=17,qty=3}},0,ns.Store.Now(),"Another-Realm","Normal-Horde")
_G.GetInboxNumItems=function() return 1 end
_G.GetInboxItem=function(_,slot) if slot==1 then return "Item",17,nil,3 end end
_G.GetInboxItemLink=function(_,slot) if slot==1 then return "|Hitem:17|h" end end
local inbox,arrived=inv.ScanMailbox(); inv.ReceiveTransitMail("Normal-Horde-Alt",arrived)
eq(inv.GetItemBreakdown(17,"Normal-Horde").inTransit,2,"mailbox arrival decrements only received quantities")
inbox,arrived=inv.ScanMailbox(); inv.ReceiveTransitMail("Normal-Horde-Alt",arrived)
eq(inv.GetItemBreakdown(17,"Normal-Horde").inTransit,2,"repeated mailbox snapshots do not consume later mail")
_G.GetInboxHeaderInfo=function() return nil,nil,"Main","Gold transfer",500,0,30,0,false,false end
_G.GetInboxInvoiceInfo=function() return nil end
_G.GetInboxItem=function() return nil end
_G.GetMoney=function() return 1000 end
ns.Capture._preTakeMail(1)
_G.GetMoney=function() return 1500 end
ns.Capture.OnEvent(nil,"PLAYER_MONEY")
local sharedPair,incomingPair
for _,row in ipairs(ns.Store.db.days[ns.Store.DayKey()].r) do if row.type=="MONEY_TRANSFER" and row.total==-500 then sharedPair=row.extra.pairKey elseif row.type=="MONEY_TRANSFER" and row.total==500 then incomingPair=row.extra.internal and row.extra.pairKey==sharedPair end end
check(sharedPair and incomingPair,"incoming transfer reuses outgoing pair")
host.app.charKey=nil
_G.GetMoney=function() return 1000 end
ns.Capture.OnEvent(nil,"PLAYER_MONEY")
_G.GetMoney=function() return 1000 end
ns.Capture.OnEvent(nil,"PLAYER_MONEY")
_G.GetMoney=function() return 1000 end
repairAction="none"
_G.RepairAllItems(true)
ns.Capture.OnEvent(nil,"PLAYER_MONEY")
local guildRepairs=0
for _,row in ipairs(ns.Store.db.days[ns.Store.DayKey()].r) do if row.type=="REPAIR" then guildRepairs=guildRepairs+1 end end
check(guildRepairs==0,"guild bank repair is not charged to player")
repairAction="repair"
_G.GetMoney=function() return 1000 end
_G.RepairAllItems(false)
ns.Capture.OnEvent(nil,"PLAYER_MONEY")
repairAction="none"
local repair=false
for _,row in ipairs(rows) do if row.type=="REPAIR" and row.total==-200 then repair=true end end
check(repair,"repair records observed money decrease")
_G.GetInboxNumItems=function() return 1 end
local oldMaxAttachments=_G.ATTACHMENTS_MAX_RECEIVE
_G.ATTACHMENTS_MAX_RECEIVE=1
_G.GetInboxHeaderInfo=function() return nil,nil,"Seller-Realm","COD Item",0,250,30,1,false,false end
_G.GetInboxInvoiceInfo=function() return nil end
_G.GetInboxItem=function() return "COD Item",19,nil,2 end
_G.GetInboxItemLink=function() return "|Hitem:19|h" end
_G.GetMoney=function() return 1000 end
_G.GetItemCount=function(id) if id==19 then return 0 end return 0 end
ns.Capture._preTakeMail(1)
_G.GetMoney=function() return 750 end
_G.GetItemCount=function(id) if id==19 then return 2 end return 0 end
ns.Capture.OnEvent(nil,"PLAYER_MONEY")
local codBuy=false
for _,row in ipairs(ns.Store.db.days[ns.Store.DayKey()].r) do if row.type=="COD_BUY" and row.itemID==19 and row.total==-250 then codBuy=true end end
check(codBuy,"COD buy confirms money and item changes")
_G.ATTACHMENTS_MAX_RECEIVE=oldMaxAttachments
_G.MerchantMasterDB.chars["Legacy-Realm"].bags={ ["Old Item"]=6 }
local old=inv.GetItemBreakdown(18)
eq(old.bags,6,"offline legacy alt quantities map to item ids")
_G.GetInboxHeaderInfo=function() return nil,nil,"Buyer-Realm","COD Payment: Item",150,0,30,0,false,false end
_G.GetInboxInvoiceInfo=function() return nil end
_G.GetInboxItem=function() return nil end
_G.GetMoney=function() return 750 end
ns.Capture._preTakeMail(1)
_G.GetMoney=function() return 900 end
ns.Capture.OnEvent(nil,"PLAYER_MONEY")
local codSell=false
for _,row in ipairs(ns.Store.db.days[ns.Store.DayKey()].r) do if row.type=="COD_SELL" and row.total==150 then codSell=true end end
check(codSell,"COD proceeds confirm on gold receipt")
_G.GetNumTradeSlots=function() return 1 end
_G.GetTradePlayerItemInfo=function() return "Item",nil,1 end
_G.GetTradePlayerItemLink=function() return "|Hitem:21|h" end
_G.GetTradeTargetItemInfo=function() return "Item",nil,1 end
_G.GetTradeTargetItemLink=function() return "|Hitem:22|h" end
_G.GetPlayerTradeMoney=function() return 50 end
_G.GetTargetTradeMoney=function() return 0 end
_G.GetMoney=function() return 900 end
ns.Capture.OnEvent(nil,"TRADE_SHOW")
ns.Capture.OnEvent(nil,"TRADE_ACCEPT_UPDATE",1,1)
_G.GetMoney=function() return 850 end
ns.Capture.OnEvent(nil,"TRADE_CLOSED")
local tradeBuy=false
for _,row in ipairs(ns.Store.db.days[ns.Store.DayKey()].r) do if row.type=="TRADE_BUY" and row.itemID==22 then tradeBuy=true end end
check(tradeBuy,"accepted gold-for-item trade records buy")
_G.GetPlayerTradeMoney=function() return 0 end
_G.GetTargetTradeMoney=function() return 200 end
_G.GetMoney=function() return 850 end
ns.Capture.OnEvent(nil,"TRADE_SHOW")
ns.Capture.OnEvent(nil,"TRADE_ACCEPT_UPDATE",1,1)
_G.GetMoney=function() return 1050 end
ns.Capture.OnEvent(nil,"TRADE_CLOSED")
local tradeSell=false
for _,row in ipairs(ns.Store.db.days[ns.Store.DayKey()].r) do if row.type=="TRADE_SELL" and row.itemID==21 then tradeSell=true end end
check(tradeSell,"accepted item-for-gold trade records sale")
_G.GetPlayerTradeMoney=function() return 0 end; _G.GetTargetTradeMoney=function() return 0 end
_G.GetMoney=function() return 1000 end
ns.Capture._StageRepair(); ns.Capture.OnEvent(nil,"PLAYER_MONEY")
_G.GetMoney=function() return 1000 end
ns.Capture._StageRepair(); _G.GetMoney=function() return 900 end; ns.Capture.OnEvent(nil,"PLAYER_MONEY")
local destroyState={[31]=3,[32]=0,[33]=2,[34]=0,[35]=2,[36]=0,[23]=0,[25]=0}
_G.C_Container={GetContainerNumSlots=function(bag) if bag==0 then return 8 end return 0 end,GetContainerItemInfo=function(bag,slot) if bag~=0 then return nil end; local ids={31,32,33,34,35,36,23,25}; local id=ids[slot]; local n=destroyState[id] or 0; if n>0 then return {itemID=id,stackCount=n} end end}
_G.GetContainerNumSlots=nil
_G.GetItemCount=function(id) return destroyState[id] or 0 end
local char,econ=ns.Store.CurrentCharAndEcon()
ns.Store.AddBasis(econ,31,3,900)
ns.Capture.OnEvent(nil,"UNIT_SPELLCAST_SUCCEEDED","player","de",13262)
destroyState[31]=1; destroyState[32]=5
ns.Capture.OnEvent(nil,"BAG_UPDATE_DELAYED")
local deBrokenRow,deReceiveRow
for _,row in ipairs(ns.Store.db.days[ns.Store.DayKey()].r) do
    if row.type=="DISENCHANT_BROKEN" then deBrokenRow=row
    elseif row.type=="DISENCHANT_RECEIVE" then deReceiveRow=row end
end
check(deBrokenRow and deBrokenRow.itemID==31 and deBrokenRow.qty==2 and deBrokenRow.cogs==600,
    "disenchant captures DISENCHANT_BROKEN on broken item with exact consumed basis")
check(deReceiveRow and deReceiveRow.itemID==32 and deReceiveRow.qty==5 and deReceiveRow.extra.srcItemID==31
    and deBrokenRow.extra.deGroup==deReceiveRow.extra.deGroup and select(2,ns.Store.Basis(econ,32))>0,
    "disenchant captures linked DISENCHANT_RECEIVE row with deGroup, srcItemID and mat basis")
_G.GetInboxHeaderInfo=function() return nil,nil,"Seller-Realm","Auction successful: Item",0,0,30,1,false,false end
_G.GetInboxInvoiceInfo=function() return "buyer","Item","Seller-Realm",100,100,0,0,0,0,0,1 end
_G.GetInboxItem=function() return "Item",23,nil,1 end
_G.GetInboxItemLink=function() return "|Hitem:23|h" end
_G.GetItemCount=function(id) return destroyState[id] or 0 end
_G.ATTACHMENTS_MAX_RECEIVE=1
_G.GetInboxNumItems=function() return 1 end
_G.GetMoney=function() return 1000 end
local liveBuyerRow=ns.Store.Append({type="AH_BUY",itemID=23,qty=1,unit=100,total=-100,time=ns.Store.Now(),where="Auction House",extra={}})
local recordedBeforeInvoice=ns.Store.db.stats.recon[liveBuyerRow.char].recorded
ns.Capture._preTakeMail(1)
destroyState[23]=1; ns.Capture.OnEvent(nil,"BAG_UPDATE_DELAYED")
local buyerOne=false
for _,row in ipairs(ns.Store.db.days[ns.Store.DayKey()].r) do if row.type=="AH_BUY" and row.itemID==23 and row.extra.seller=="Seller-Realm" and row.total==-100 then buyerOne=true end end
check(buyerOne,"buyer invoice enriches matching live purchase with seller")
local item23Buys=0; for _,row in ipairs(ns.Store.db.days[ns.Store.DayKey()].r) do if row.type=="AH_BUY" and row.itemID==23 then item23Buys=item23Buys+1 end end
check(item23Buys==1 and ns.Store.db.stats.recon[liveBuyerRow.char].recorded==recordedBeforeInvoice,"buyer invoice does not double count live cash or basis")
_G.GetInboxInvoiceInfo=function() return "buyer","Item","Seller-Two",200,200,0,0,0,0,0,1 end
_G.GetInboxHeaderInfo=function() return nil,nil,"Seller-Two","Auction successful: Item",0,0,30,1,false,false end
ns.Capture._preTakeMail(1)
destroyState[23]=2; ns.Capture.OnEvent(nil,"BAG_UPDATE_DELAYED")
local sellerTwo=false
for _,row in ipairs(ns.Store.db.days[ns.Store.DayKey()].r) do if row.type=="AH_BUY" and row.itemID==23 and row.extra.seller=="Seller-Two" and row.total==-200 then sellerTwo=true end end
check(sellerTwo,"separate invoice retains its seller and amount")
local char,econ=ns.Store.CurrentCharAndEcon()
ns.Store.PostLot(char,econ,24,1,50,0,ns.Store.Now(),"Item")
_G.GetInboxInvoiceInfo=function() return nil end
_G.GetInboxHeaderInfo=function() return nil,nil,"Auction House","Auction cancelled: Item",0,0,30,1,false,false end
_G.GetInboxItem=function() return "Item",24,nil,1 end
_G.GetInboxItemLink=function() return "|Hitem:24|h" end
ns.Capture._preTakeMail(1)
local cancelFallback=false
for _,row in ipairs(ns.Store.db.days[ns.Store.DayKey()].r) do if row.type=="AH_CANCEL" and row.itemID==24 and row.extra.mailFallback then cancelFallback=true end end
check(cancelFallback,"cancelled AH return mail closes an open lot")
_G.GetMoney=function() return 1000 end
ns.Capture.OnEvent(nil,"PLAYER_MONEY")
_G.GetRepairAllCost=function() return 100 end
ns.Capture._StageRepair()
_G.GetMoney=function() return 900 end
ns.Capture.OnEvent(nil,"PLAYER_MONEY")
local repairCount=0
for _,row in ipairs(ns.Store.db.days[ns.Store.DayKey()].r) do if row.type=="REPAIR" then repairCount=repairCount+1 end end
check(repairCount==1,"unrelated gold loss without durability change is not repair")
_G.GetMoney=function() return 1050 end
ns.Capture.OnEvent(nil,"PLAYER_MONEY")
destroyState[25]=0
_G.GetItemCount=function(id) return destroyState[id] or 0 end
_G.GetBuybackItemInfo=function() return "Buyback",nil,100,1 end
_G.GetBuybackItemLink=function() return "|Hitem:25|h" end
_G.BuybackItem=function() _G.GetMoney=function() return 950 end; destroyState[25]=1 end
ns.Capture.InstallHooks()
_G.BuybackItem(1)
ns.Capture.OnEvent(nil,"PLAYER_MONEY")
local buyback=false
for _,row in ipairs(ns.Store.db.days[ns.Store.DayKey()].r) do if row.type=="VENDOR_BUYBACK" and row.itemID==25 and row.total==-100 then buyback=true end end
check(buyback,"buyback confirms gold drop and bag gain")
ns.Store.AddBasis(econ,33,2,600)
ns.Capture.OnEvent(nil,"UNIT_SPELLCAST_SUCCEEDED","player","mill",51005)
destroyState[33]=1; destroyState[34]=4
ns.Capture.OnEvent(nil,"BAG_UPDATE_DELAYED")
local mill=false
for _,row in ipairs(ns.Store.db.days[ns.Store.DayKey()].r) do if row.type=="DESTROY" and row.extra.spellID==51005 and row.cogs==300 then mill=true end end
check(mill,"milling carries input basis to outputs")
ns.Store.AddBasis(econ,35,2,400)
ns.Capture.OnEvent(nil,"UNIT_SPELLCAST_SUCCEEDED","player","prospect",31252)
destroyState[35]=1; destroyState[36]=2
ns.Capture.OnEvent(nil,"BAG_UPDATE_DELAYED")
local prospect=false
for _,row in ipairs(ns.Store.db.days[ns.Store.DayKey()].r) do if row.type=="DESTROY" and row.extra.spellID==31252 and row.cogs==200 then prospect=true end end
check(prospect,"prospecting carries input basis to outputs")
local tradesBefore=0
for _,row in ipairs(ns.Store.db.days[ns.Store.DayKey()].r) do if row.type=="TRADE_BUY" or row.type=="TRADE_SELL" then tradesBefore=tradesBefore+1 end end
_G.ERR_TRADE_CANCELLED="trade cancelled"
_G.GetMoney=function() return 1000 end
ns.Capture.OnEvent(nil,"TRADE_SHOW")
ns.Capture.OnEvent(nil,"TRADE_ACCEPT_UPDATE",1,1)
ns.Capture.OnEvent(nil,"UI_INFO_MESSAGE",0,"trade cancelled")
_G.GetMoney=function() return 900 end
ns.Capture.OnEvent(nil,"TRADE_CLOSED")
local tradesAfter=0
for _,row in ipairs(ns.Store.db.days[ns.Store.DayKey()].r) do if row.type=="TRADE_BUY" or row.type=="TRADE_SELL" then tradesAfter=tradesAfter+1 end end
check(tradesBefore==tradesAfter,"cancelled trade records no transactions")
local tradeStart=#ns.Store.db.days[ns.Store.DayKey()].r
_G.GetNumTradeSlots=function() return 2 end
_G.GetTradeTargetItemLink=function(slot) return slot==1 and "|Hitem:22|h" or "|Hitem:26|h" end
_G.GetTradeTargetItemInfo=function() return "Item",nil,1 end
_G.GetPlayerTradeMoney=function() return 101 end
_G.GetTargetTradeMoney=function() return 0 end
_G.GetMoney=function() return 900 end
ns.Capture.OnEvent(nil,"TRADE_SHOW")
ns.Capture.OnEvent(nil,"TRADE_ACCEPT_UPDATE",1,1)
_G.GetMoney=function() return 799 end
ns.Capture.OnEvent(nil,"TRADE_CLOSED")
local allocated=0
for i=tradeStart+1,#ns.Store.db.days[ns.Store.DayKey()].r do local row=ns.Store.db.days[ns.Store.DayKey()].r[i]; if row.type=="TRADE_BUY" then allocated=allocated-row.total end end
check(allocated==101,"multi-item trade allocation preserves every copper")
local secretTable={}
setmetatable(secretTable,{__index=function() error("secret table indexed") end})
_G.issecrettable=function(value) return value==secretTable end
_G.issecretvalue=nil
_G.C_CraftingOrders=secretTable
local safeCaps=ns.Capture.GetCapabilities()
check(not safeCaps.craftingOrders,"secret client tables are reported unavailable")
_G.BuyMerchantItem=function() end
_G.GetMerchantItemInfo=function() return 'Item',nil,0,1,nil,nil,nil,true end
_G.GetMerchantItemLink=function() return '|Hitem:25|h' end
_G.GetMerchantItemCostInfo=function() return 1 end
_G.GetMerchantItemCostItem=function() return nil,10,'|Hcurrency:3402|h','Favor',3402 end
_G.C_CurrencyInfo={GetCurrencyInfo=function() return secretTable end}
ns.Capture.InstallHooks()
local favorErrors=ns.Store.db.stats.errors.VENDOR_BUY or 0
BuyMerchantItem(1,1)
check((ns.Store.db.stats.errors.VENDOR_BUY or 0)==favorErrors,'secret currency table never indexed or counted as capture error')
_G.C_CurrencyInfo=nil
_G.issecrettable=nil; _G.C_CraftingOrders=nil
local guild=inv.CaptureGuildSnapshot("Guild", "Main-Realm", {{[17]=4}}, 1200)
local guildBreakdown=inv.GetItemBreakdown(17,"Main-Realm")
eq(guildBreakdown.guild,4,"guild bank quantities appear in breakdown")
eq(guildBreakdown.guildUpdatedAt,guild.updatedAt,"guild snapshot freshness is exposed")
ns.Store.readOnly=true
eq(inv.RecordInTransitMail("Other-Realm",{{itemID=17,qty=1}}),nil,"read-only mode blocks inventory writes")
ns.Store.readOnly=nil
local caps=ns.Capture.GetCapabilities()
check(type(caps.craftingOrders)=="boolean" and type(caps.guildBank)=="boolean")
-- Review regressions run independently so every missing behavior is visible on red.
local regressionFailures={}
local function regression(name,fn)
    local ok,err=pcall(fn)
    if not ok then regressionFailures[#regressionFailures+1]=name..": "..tostring(err); print("RED "..name..": "..tostring(err)) end
end
regression("durability takes one numeric slot",function()
    local original=_G.GetInventoryItemDurability
    _G.GetInventoryItemDurability=function(slot,...)
        assert(type(slot)=="number" and select("#",...)==0,"durability API expects one numeric slot")
        return 70,100
    end
    local ok,err=pcall(ns.Capture.OnEvent,nil,"PLAYER_LOGIN")
    _G.GetInventoryItemDurability=original
    check(ok,"strict durability login: "..tostring(err))
end)
regression("bank containers and bound counts",function()
    _G.Enum={BagIndex={Bank=-5}}
    _G.NUM_BAG_SLOTS=4; _G.NUM_BANKBAGSLOTS=2
    local visited={}
    _G.C_Container={GetContainerNumSlots=function(bag) visited[bag]=(visited[bag] or 0)+1; return 1 end,
        GetContainerItemInfo=function(bag) if bag==-1 then return {itemID=71,stackCount=2} elseif bag==-5 then return {itemID=72,stackCount=3} elseif bag==5 then return {itemID=71,stackCount=4} elseif bag==6 then return {itemID=73,stackCount=1} end end}
    _G.C_Item={ItemLocation={CreateFromBagAndSlot=function(bag,slot) return {bag=bag,slot=slot} end},IsBound=function(loc) return loc.bag==-1 or loc.bag==5 end}
    local bank=inv.ScanBank()
    eq(bank.bank[71],6,"main bank and bag quantities merged")
    eq(bank.bank[72],3,"distinct enum bank included")
    eq(bank.bank[73],1,"last supported bank bag included")
    eq(bank.boundBank[71],6,"bound main bank and bag counts merged")
    check(not visited[7],"unsupported extra bank bag not scanned")
    _G.Enum.BagIndex.Bank=-1
    bank=inv.ScanBank(); eq(bank.bank[71],6,"duplicate enum bank is scanned once")
    _G.C_Item=nil; _G.Enum=nil
end)
regression("external COD attachment allocation",function()
    local seller,economy=ns.Store.CurrentCharAndEcon()
    _G.GetMoney=function() return 2000 end
    _G.ATTACHMENTS_MAX_SEND=2
    _G.GetSendMailItem=function(slot) return "Item",nil,slot==1 and 2 or 1 end
    _G.GetSendMailItemLink=function(slot) return slot==1 and "|Hitem:81|h" or "|Hitem:82|h" end
    _G.GetSendMailPrice=function() return 0 end
    ns.Store.AddBasis(economy,81,2,200); ns.Store.AddBasis(economy,82,1,300)
    _G.SetSendMailMoney(0); _G.SetSendMailCOD(101); _G.SendMail("OutsideBuyer-Realm")
    ns.Capture.OnEvent(nil,"MAIL_SEND_SUCCESS")
    local expectation=ns.Store.db.stats.codExpectations[#ns.Store.db.stats.codExpectations]
    eq(expectation.sellerChar,seller,"COD owned by current seller")
    eq(expectation.recipient,"outsidebuyer-realm","external COD recipient normalized")
    local start=#ns.Store.db.days[ns.Store.DayKey()].r
    _G.GetInboxNumItems=function() return 1 end
    _G.GetInboxHeaderInfo=function() return nil,nil,"OutsideBuyer-Realm","COD Payment: Items",101,0,30,0,false,false end
    _G.GetInboxInvoiceInfo=function() return nil end; _G.GetInboxItem=function() return nil end
    _G.GetInboxItemLink=function() return nil end
    ns.Capture._preTakeMail(1)
    _G.GetMoney=function() return 2101 end; ns.Capture.OnEvent(nil,"PLAYER_MONEY")
    local total,count,cogs=0,0,0
    local proceeds={}
    for i=start+1,#ns.Store.db.days[ns.Store.DayKey()].r do local row=ns.Store.db.days[ns.Store.DayKey()].r[i]; if row.type=="COD_SELL" then total=total+row.total; count=count+1; cogs=cogs+row.cogs; proceeds[row.itemID]=row.total end end
    eq(total,101,"COD allocations preserve every copper"); eq(count,2,"both COD attachments retain identity"); eq(cogs,500,"both COD attachment bases consumed")
    eq(proceeds[81],67,"COD first attachment quantity share"); eq(proceeds[82],34,"COD final attachment gets copper residual")
    eq(ns.Store.Basis(economy,81),0,"first attachment basis exhausted"); eq(ns.Store.Basis(economy,82),0,"second attachment basis exhausted")
    ns.Capture.OnEvent(nil,"PLAYER_MONEY")
    eq(#ns.Store.db.days[ns.Store.DayKey()].r,start+2,"COD payment confirmed once")
end)
regression("failed cash collection and retry",function()
    local mailCash=95
    _G.GetMoney=function() return 3000 end
    _G.GetInboxNumItems=function() return 1 end
    _G.GetInboxHeaderInfo=function() return nil,nil,"Auction House","Auction successful: Item",mailCash,0,30,0,false,false end
    _G.GetInboxInvoiceInfo=function() return "seller","Item 91","CashBuyer",100,100,0,5,0,0,0,1 end
    _G.GetInboxItem=function() return nil end; _G.GetInboxItemLink=function() return nil end
    _G.TakeInboxMoney=function() end
    ns.Capture.InstallHooks(); ns.Capture.OnEvent(nil,"MAIL_SHOW")
    local char=ns.Store.CurrentCharAndEcon(); ns.Store.ReconcileGold(char,3000,"Regression baseline")
    local start=#ns.Store.db.days[ns.Store.DayKey()].r
    _G.TakeInboxMoney(1); ns.Capture.OnEvent(nil,"MAIL_INBOX_UPDATE")
    ns.Capture.OnEvent(nil,"PLAYER_MONEY")
    ns.Store.ReconcileGold(char,3000,"Failed collection")
    eq(#ns.Store.db.days[ns.Store.DayKey()].r,start,"failed take posts no cash or reconciliation adjustment")
    _G.TakeInboxMoney(1); mailCash=0; _G.GetMoney=function() return 3095 end
    ns.Capture.OnEvent(nil,"PLAYER_MONEY"); ns.Capture.OnEvent(nil,"MAIL_INBOX_UPDATE")
    ns.Store.ReconcileGold(char,3095,"Successful retry")
    eq(#ns.Store.db.days[ns.Store.DayKey()].r,start+1,"retry posts cash once without reconciliation adjustment")
    eq(ns.Store.db.days[ns.Store.DayKey()].r[start+1].total,95,"retry cash amount")
    _G.GetMoney=function() return 3190 end; ns.Capture.OnEvent(nil,"PLAYER_MONEY")
    eq(#ns.Store.db.days[ns.Store.DayKey()].r,start+1,"failed retry attempt leaves no duplicate pending cash")
end)
regression("buyback caches disappearing inputs",function()
    local char=ns.Store.CurrentCharAndEcon()
    _G.GetMoney=function() return 4000 end; ns.Capture.OnEvent(nil,"PLAYER_MONEY")
    local count=0
    _G.GetItemCount=function(id) return id==92 and count or 0 end
    _G.C_Container={GetContainerNumSlots=function() return 0 end}; ns.Inventory.ScanCurrentChar()
    _G.GetNumBuybackItems=function() return 1 end
    _G.GetBuybackItemInfo=function() if count==0 then return "Buyback",nil,101,1 end end
    _G.GetBuybackItemLink=function() if count==0 then return "|Hitem:92|h" end end
    _G.BuybackItem=function() count=1; _G.GetMoney=function() return 3899 end end
    ns.Capture.InstallHooks(); ns.Capture.OnEvent(nil,"MERCHANT_SHOW")
    local start=#ns.Store.db.days[ns.Store.DayKey()].r
    _G.BuybackItem(1); ns.Capture.OnEvent(nil,"PLAYER_MONEY")
    eq(#ns.Store.db.days[ns.Store.DayKey()].r,start+1,"buyback confirms cached item after slot disappears")
    eq(ns.Store.db.days[ns.Store.DayKey()].r[start+1].itemID,92,"buyback preserves pre-call item")
end)
regression("secure repair and buyback hooks",function()
    local registered={}
    _G.hooksecurefunc=function(owner,key,callback) registered[type(owner)=="string" and owner or key]=true end
    _G.RepairAllItems=function() end; _G.BuybackItem=function() end; _G.PickupInventoryItem=function() end
    local repair,buyback,pickup=_G.RepairAllItems,_G.BuybackItem,_G.PickupInventoryItem
    ns.Capture.InstallHooks()
    check(registered.RepairAllItems and registered.BuybackItem and registered.PickupInventoryItem,"repair and buyback use secure hooks")
    check(_G.RepairAllItems==repair and _G.BuybackItem==buyback and _G.PickupInventoryItem==pickup,"secure hook installation does not assign API globals")
    _G.hooksecurefunc=nil
end)
regression("failed invoice cannot consume another receipt",function()
    local cash=5000
    local inboxCash={100,200}
    _G.GetMoney=function() return cash end
    _G.GetInboxNumItems=function() return 2 end
    _G.GetInboxHeaderInfo=function(i) return nil,nil,"Auction House","Auction successful: Review"..i,inboxCash[i],0,30,0,false,false end
    _G.GetInboxInvoiceInfo=function(i) return "seller","Review item "..i,"ReviewBuyer",i==1 and 100 or 200,i==1 and 100 or 200,0,0,0,0,0,1 end
    _G.GetInboxItem=function() return nil end; _G.GetInboxItemLink=function() return nil end
    ns.Capture.OnEvent(nil,"MAIL_SHOW")
    local start=#ns.Store.db.days[ns.Store.DayKey()].r
    ns.Capture._preTakeMail(1); ns.Capture.OnEvent(nil,"MAIL_INBOX_UPDATE")
    cash=5100; ns.Capture.OnEvent(nil,"PLAYER_MONEY")
    eq(#ns.Store.db.days[ns.Store.DayKey()].r,start,"unrelated gold cannot confirm unchanged failed invoice")
    ns.Capture._preTakeMail(2); inboxCash[2]=0; cash=5300
    ns.Capture.OnEvent(nil,"PLAYER_MONEY")
    eq(#ns.Store.db.days[ns.Store.DayKey()].r,start+1,"distinct successful invoice bypasses failed invoice")
    local row=ns.Store.db.days[ns.Store.DayKey()].r[start+1]
    eq(row.total,200,"correct successful invoice cash")
    eq(row.extra.name,"Review item 2","correct successful invoice identity")
end)
if #regressionFailures>0 then error(table.concat(regressionFailures,"\n")) end
local transferRowsBefore=0
for _,row in ipairs(ns.Store.db.days[ns.Store.DayKey()].r) do if row.type=="MONEY_TRANSFER" and row.total==-500 then transferRowsBefore=transferRowsBefore+1 end end
host.app.charKey="Normal-Horde-Forever-Player"
_G.SetSendMailMoney(500); _G.SetSendMailCOD(0); _G.SendMail("Alt")
assert(loadfile((((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./") .. "../Analytics/Capture.lua")))("MerchantMaster",host)
local freshCapture=ns.Capture; freshCapture._testReady=true; freshCapture.InstallHooks()
freshCapture.OnEvent(nil,"MAIL_SEND_SUCCESS")
local afterOldSuccess=0
for _,row in ipairs(ns.Store.db.days[ns.Store.DayKey()].r) do if row.type=="MONEY_TRANSFER" and row.total==-500 then afterOldSuccess=afterOldSuccess+1 end end
check(afterOldSuccess==transferRowsBefore,"module reload clears staged send and updates hook callback")
_G.SetSendMailMoney(500); _G.SetSendMailCOD(0); _G.SendMail("Alt")
freshCapture.OnEvent(nil,"MAIL_SEND_SUCCESS")
local afterFreshSuccess=0
for _,row in ipairs(ns.Store.db.days[ns.Store.DayKey()].r) do if row.type=="MONEY_TRANSFER" and row.total==-500 then afterFreshSuccess=afterFreshSuccess+1 end end
check(afterFreshSuccess==transferRowsBefore+1,"reloaded capture records a new completed send once")
end
print(string.format("Accounting capture suite: %d assertions, 0 failures",assertions))










































-- Timestamp-only no-op scans must NOT thrash Inventory.version; real content changes advance it.
do
    local oldTime=_G.time; local clock=1794484800; _G.time=function() return clock end
    local snapshot={items={[901001]=2}}
    inv.AcceptMailboxSnapshot(snapshot); local before=inv.version
    inv.AcceptMailboxSnapshot(snapshot)
    eq(inv.version,before,"same quantities and timestamp preserve inventory generation")
    clock=clock+1; inv.AcceptMailboxSnapshot(snapshot)
    eq(inv.version,before,"equal mailbox quantities with timestamp-only advance do not bump inventory generation")
    inv.AcceptMailboxSnapshot({items={[901001]=3}})
    check(inv.version>before,"changed mailbox quantities advance inventory generation")
    local beforeBag = inv.version
    inv.ScanCurrentChar({char="NoOp-Realm-Hero",econ="NoOp-Realm",bags={[901001]=2}})
    beforeBag = inv.version
    clock=clock+5; inv.ScanCurrentChar({char="NoOp-Realm-Hero",econ="NoOp-Realm",bags={[901001]=2}})
    eq(inv.version,beforeBag,"equal bag scan with timestamp-only advance does not bump inventory generation")
    inv.ScanCurrentChar({char="NoOp-Realm-Hero",econ="NoOp-Realm",bags={[901001]=5}})
    check(inv.version>beforeBag,"changed bag quantities advance inventory generation")
    check(inv.ClearInTransitForChar == nil, "dead Inventory.ClearInTransitForChar removed")
    _G.time=oldTime
end
-- Every declared attachment must load before an ownership snapshot can replace totals.
do
    local attachments={[2]={"Second",902002,nil,4},[3]={"Third",902003,nil,5}}
    _G.GetInboxNumItems=function() return 1,1 end
    _G.GetInboxHeaderInfo=function() return nil,nil,"Sender","Sparse attachments",0,0,30,2,false,false end
    _G.GetInboxInvoiceInfo=function() end
    _G.ATTACHMENTS_MAX_RECEIVE=3
    _G.GetInboxItem=function(_,slot) local a=attachments[slot]; if a then return unpack(a) end end
    _G.GetInboxItemLink=function(_,slot) local a=attachments[slot]; return a and ("|Hitem:"..a[2].."|h") end
    local sparse=ns.Capture.ScanMailboxSnapshot()
    check(sparse and sparse.items[902002]==4 and sparse.items[902003]==5,"sparse attachment slots are all scanned")
    attachments={[1]={"First",902001,nil,2},[2]={"Second",902002,nil,4}}
    _G.GetInboxHeaderInfo=function() return nil,nil,"Sender","Boolean attachment flag",0,0,30,true,false,false end
    local booleanFlag=ns.Capture.ScanMailboxSnapshot()
    check(booleanFlag and booleanFlag.items[902001]==2 and booleanFlag.items[902002]==4,"boolean has-item flag permits multiple loaded attachments")
    attachments={[1]={"First",902001,nil,2}}
    _G.GetInboxHeaderInfo=function() return nil,nil,"Sender","Incomplete attachments",0,0,30,2,false,false end
    _G.GetInboxItem=function(_,slot) local a=attachments[slot]; if a then return unpack(a) end end
    _G.GetInboxItemLink=function(_,slot) local a=attachments[slot]; return a and ("|Hitem:"..a[2].."|h") end
    local incomplete=ns.Capture.ScanMailboxSnapshot()
    check(incomplete==nil,"missing declared attachment rejects entire snapshot")
end
-- Random-enchant queuePost + OWNED_AUCTIONS_UPDATED + mail sale without TSM, plus exact base item with "of".
do
    local oldTSM=_G.TradeSkillMasterDB; _G.TradeSkillMasterDB=nil
    local oldAH=_G.C_AuctionHouse
    local oldContainer=_G.C_Container
    local oldGetItemInfo=_G.GetItemInfo
    local oldCItem=_G.C_Item
    local oldItemIDsByName=host.ITEM_IDS_BY_NAME
    local oldModelItemName=ns.Model.ItemName
    local oldCharKey=host.app.charKey
    local oldMoney=_G.GetMoney
    local oldInboxNum=_G.GetInboxNumItems
    local oldInboxHeader=_G.GetInboxHeaderInfo
    local oldInboxInvoice=_G.GetInboxInvoiceInfo
    local oldInboxItem=_G.GetInboxItem
    local oldInboxLink=_G.GetInboxItemLink

    host.app.charKey="Normal-Horde-Forever-Player"
    host.ITEM_IDS_BY_NAME={ ["Green Lens"]=10504, ["Flask of Supreme Power"]=13512, ["Flask"]=99999 }
    ns.Model.ItemName=function(id)
        if id==10504 then return "Green Lens" end
        if id==13512 then return "Flask of Supreme Power" end
        if id==77777 then return "Wand of Eventide" end
        return "Item "..tostring(id)
    end

    local eagleLink="|cff1eff00|Hitem:10504::::::::60:::::::|h[Green Lens of the Eagle]|h|r"
    local owlLink="|cff1eff00|Hitem:10504::::::::60:::::::|h[Green Lens of the Owl]|h|r"
    local wandLink="|cff1eff00|Hitem:77777::::::::60:::::::|h[Wand of Eventide of the Eagle]|h|r"
    _G.C_Item=nil
    _G.C_Container={
        GetContainerItemInfo=function(b,s)
            if b==0 and s==1 then return {itemID=10504,stackCount=1,hyperlink=eagleLink} end
            if b==0 and s==2 then return {itemID=77777,stackCount=1,hyperlink=wandLink} end
        end,
        GetContainerItemLink=function(b,s)
            if b==0 and s==1 then return eagleLink end
            if b==0 and s==2 then return wandLink end
        end,
    }
    -- Intentionally return base name from GetItemInfo to verify linkName prefers exact bracketed hyperlink name first!
    _G.GetItemInfo=function(q)
        if q==eagleLink then return "Green Lens" end
        if q==owlLink then return "Green Lens" end
        if q==wandLink then return "Wand of Eventide" end
    end

    local cash=100000
    _G.GetMoney=function() return cash end
    local owned={
        { auctionID=8801, itemID=10504, itemLink=owlLink, quantity=1, status=0 },
    }
    _G.C_AuctionHouse={
        PostItem=function() end,
        PostCommodity=function() end,
        ConfirmPostItem=function() end,
        ConfirmPostCommodity=function() end,
        CancelAuction=function() end,
        CalculateItemDeposit=function() return 150 end,
        GetNumOwnedAuctions=function() return #owned end,
        GetOwnedAuctionInfo=function(i) return owned[i] end,
    }

    local cap=ns.Capture
    cap._testReady=true
    cap.InstallHooks()

    -- 1. Post "Green Lens of the Eagle" via queuePost (PostItem hook) and confirm creation
    local startRows=#ns.Store.db.days[ns.Store.DayKey()].r
    _G.C_AuctionHouse.PostItem({bagID=0,slotIndex=1},2,1,17000,17000)
    cash=cash-150
    cap.OnEvent(nil,"AUCTION_HOUSE_AUCTION_CREATED",8802)
    local postRow=ns.Store.db.days[ns.Store.DayKey()].r[startRows+1]
    check(postRow and postRow.type=="AH_POST" and postRow.itemID==10504,"Green Lens of the Eagle post stores base itemID 10504")
    eq(postRow.extra.name,"Green Lens of the Eagle","AH_POST preserves suffixed full name")
    eq(postRow.extra.variant,"Green Lens of the Eagle","AH_POST records variant full name")
    local lots=ns.Store.Lots("Normal-Horde-Forever-Player",10504)
    check(lots and #lots>=1 and lots[#lots].name=="Green Lens of the Eagle","open lot keeps full suffixed name")

    -- 2. OWNED_AUCTIONS_UPDATED indexes suffixed owned auction name into fast lookup map
    cap.OnEvent(nil,"OWNED_AUCTIONS_UPDATED")
    eq(ns.Store.ResolveItemIDByName("Normal-Horde-Forever-Player","Green Lens of the Owl"),10504,"OWNED_AUCTIONS_UPDATED indexes suffixed name -> 10504")

    -- 3. Sell "Green Lens of the Eagle" via GetInboxInvoiceInfo with TSM completely unloaded
    local inboxCash={16300, 650000}
    _G.GetInboxNumItems=function() return 2 end
    _G.GetInboxHeaderInfo=function(i)
        if i==1 then return nil,nil,"Auction House","Auction successful: Green Lens of the Eagle",inboxCash[1],0,30,0,false,false end
        return nil,nil,"Auction House","Auction successful: Flask of Supreme Power",inboxCash[2],0,30,0,false,false
    end
    _G.GetInboxInvoiceInfo=function(i)
        if i==1 then return "seller","Green Lens of the Eagle","LensBuyer",17000,17000,150,850,0,0,0,1 end
        return "seller","Flask of Supreme Power","RaidBuyer",680000,680000,0,30000,0,0,0,1
    end
    _G.GetInboxItem=function() return nil end
    _G.GetInboxItemLink=function() return nil end

    cap.OnEvent(nil,"MAIL_SHOW")
    local beforeSell=#ns.Store.db.days[ns.Store.DayKey()].r
    cap._preTakeMail(1); inboxCash[1]=0; cash=cash+16300
    cap.OnEvent(nil,"PLAYER_MONEY")
    local sellLens=ns.Store.db.days[ns.Store.DayKey()].r[beforeSell+1]
    check(sellLens and sellLens.type=="AH_SELL","Green Lens of the Eagle mail invoice recorded as AH_SELL")
    eq(sellLens.itemID,10504,"Green Lens of the Eagle resolves to itemID 10504 without TSM")
    eq(sellLens.extra.name,"Green Lens of the Eagle","AH_SELL keeps full suffixed name")
    eq(sellLens.extra.variant,"Green Lens of the Eagle","AH_SELL records random-enchant variant")

    -- 4. Sell "Flask of Supreme Power" (contains "of" in base name) -> resolves to 13512 via exact match
    cap._preTakeMail(2); inboxCash[2]=0; cash=cash+650000
    cap.OnEvent(nil,"PLAYER_MONEY")
    local sellFlask=ns.Store.db.days[ns.Store.DayKey()].r[beforeSell+2]
    check(sellFlask and sellFlask.type=="AH_SELL","Flask of Supreme Power mail invoice recorded as AH_SELL")
    eq(sellFlask.itemID,13512,"Flask of Supreme Power resolves to exact itemID 13512 without false suffix stripping")

    -- 5. Non-recipe multi-"of" BoE: post "Wand of Eventide of the Eagle" -> baseName persisted on lot -> sibling "Wand of Eventide of the Owl" resolves even after /reload!
    _G.C_AuctionHouse.PostItem({bagID=0,slotIndex=2},2,1,25000,25000)
    cash=cash-150
    cap.OnEvent(nil,"AUCTION_HOUSE_AUCTION_CREATED",8803)
    local wandLots=ns.Store.Lots("Normal-Horde-Forever-Player",77777)
    check(wandLots and #wandLots>=1 and wandLots[#wandLots].baseName=="Wand of Eventide","variant AH_POST persists baseName on open lot")
    eq(ns.Store.ResolveItemIDByName("Normal-Horde-Forever-Player","Wand of Eventide of the Owl"),77777,"queuePost indexes baseName so sibling multi-of BoE suffix resolves without TSM")
    ns.Store.Init()
    eq(ns.Store.ResolveItemIDByName("Normal-Horde-Forever-Player","Wand of Eventide of the Owl"),77777,"sibling multi-of BoE resolves from persisted lot.baseName after reload")

    -- 6. Secret numeric itemID passed to Capture.ResolveItemID must return nil (never bypass hasSecret)
    local oldIsSecret=_G.issecretvalue
    _G.issecretvalue=function(v) return v==10504 end
    eq(cap.ResolveItemID(host,_G.MerchantMasterDB,10504),nil,"Capture.ResolveItemID blocks secret numeric itemID before type(name)==number")
    _G.issecretvalue=oldIsSecret

    _G.TradeSkillMasterDB=oldTSM
    _G.C_AuctionHouse=oldAH
    _G.C_Container=oldContainer
    _G.GetItemInfo=oldGetItemInfo
    _G.C_Item=oldCItem
    host.ITEM_IDS_BY_NAME=oldItemIDsByName
    ns.Model.ItemName=oldModelItemName
    host.app.charKey=oldCharKey
    _G.GetMoney=oldMoney
    _G.GetInboxNumItems=oldInboxNum
    _G.GetInboxHeaderInfo=oldInboxHeader
    _G.GetInboxInvoiceInfo=oldInboxInvoice
    _G.GetInboxItem=oldInboxItem
    _G.GetInboxItemLink=oldInboxLink
end
-- Live WoW player-to-player trade capture regressions (single-side accept, >30s open, close before UI_INFO_MESSAGE, multi-slot/multi-item, mixed tip, cancel)
do
    local oldLedger=_G.MerchantMasterLedgerDB
    local oldTime=_G.time
    local oldMoney=_G.GetMoney
    local oldItemCount=_G.GetItemCount
    local oldNumTrade=_G.GetNumTradeSlots
    local oldPInfo=_G.GetTradePlayerItemInfo
    local oldPLink=_G.GetTradePlayerItemLink
    local oldTInfo=_G.GetTradeTargetItemInfo
    local oldTLink=_G.GetTradeTargetItemLink
    local oldPMoney=_G.GetPlayerTradeMoney
    local oldTMoney=_G.GetTargetTradeMoney
    local oldUnitName=_G.UnitName
    local oldLeComplete=_G.LE_GAME_ERR_TRADE_COMPLETE
    local oldErrComplete=_G.ERR_TRADE_COMPLETE
    local oldLeCancel=_G.LE_GAME_ERR_TRADE_CANCELLED
    local oldErrCancel=_G.ERR_TRADE_CANCELLED
    local oldCharKey=host.app.charKey
    local oldModel=ns.Model

    assert(loadfile((((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./") .. "../Analytics/Model.lua")))("MerchantMaster",host)
    _G.MerchantMasterLedgerDB={}
    ns.Store.Init()
    ns.Capture._testReady=true
    host.app.charKey="Normal-Horde-Forever-Crafter"
    local char,econ=ns.Store.CurrentCharAndEcon()
    local clock=1795390000
    _G.time=function() return clock end
    local cash=500000
    _G.GetMoney=function() return cash end
    local bagCounts={[12360]=0,[7068]=1,[7077]=1,[21]=0,[22]=0,[26]=0,[7078]=0}
    _G.GetItemCount=function(id) return bagCounts[id] or 0 end
    ns.Store.InitRecon(char,cash)

    local pSlots,tSlots,pGold,tGold,partnerName={},{},0,0,"BuyerBuddy"
    _G.GetNumTradeSlots=function() return 6 end
    _G.GetTradePlayerItemInfo=function(i) local s=pSlots[i]; if s then return s.name,nil,s.qty end end
    _G.GetTradePlayerItemLink=function(i) local s=pSlots[i]; return s and ("|Hitem:"..s.id.."|h["..s.name.."]|h") or nil end
    _G.GetTradeTargetItemInfo=function(i) local s=tSlots[i]; if s then return s.name,nil,s.qty end end
    _G.GetTradeTargetItemLink=function(i) local s=tSlots[i]; return s and ("|Hitem:"..s.id.."|h["..s.name.."]|h") or nil end
    _G.GetPlayerTradeMoney=function() return pGold end
    _G.GetTargetTradeMoney=function() return tGold end
    _G.UnitName=function(u) if u=="NPC" then return partnerName end return "Crafter" end
    _G.LE_GAME_ERR_TRADE_COMPLETE=245
    _G.ERR_TRADE_COMPLETE="Trade complete."
    _G.LE_GAME_ERR_TRADE_CANCELLED=246
    _G.ERR_TRADE_CANCELLED="Trade cancelled."

    -- 1. Craft Arcanite Bar (12360) with 10g cost, open trade > 30s, partner accepts (0,1), TRADE_CLOSED + close-time clear, then UI_INFO_MESSAGE(LE_GAME_ERR_TRADE_COMPLETE)
    ns.Store.Append({type="CRAFT",char=char,econ=econ,itemID=12360,qty=1,unit=0,total=0,where="Alchemy",time=clock,cogs=100000,extra={reagentCost=100000,name="Arcanite Bar"}})
    bagCounts[12360]=1
    clock=clock+60
    pSlots,tSlots,pGold,tGold={},{},0,0
    ns.Capture.OnEvent(nil,"TRADE_SHOW")
    pSlots[1]={id=12360,name="Arcanite Bar",qty=1}
    ns.Capture.OnEvent(nil,"TRADE_PLAYER_ITEM_CHANGED")
    tGold=260000
    ns.Capture.OnEvent(nil,"TRADE_MONEY_CHANGED")
    clock=clock+60 -- >30s open trade window must not drop pendingTrade
    ns.Capture.OnEvent(nil,"TRADE_ACCEPT_UPDATE",0,1)
    ns.Capture.OnEvent(nil,"TRADE_CLOSED")
    -- Simulate close-time trade slot clearing before UI_INFO_MESSAGE arrives
    pSlots,tSlots,pGold,tGold={},{},0,0
    ns.Capture.OnEvent(nil,"TRADE_PLAYER_ITEM_CHANGED")
    ns.Capture.OnEvent(nil,"TRADE_MONEY_CHANGED")
    cash=cash+260000
    bagCounts[12360]=0
    ns.Capture.OnEvent(nil,"UI_INFO_MESSAGE",245,"Trade complete.")

    local dayRows=ns.Store.db.days[ns.Store.DayKey(clock)].r
    local sellRow
    for _,r in ipairs(dayRows) do if r.type=="TRADE_SELL" and r.itemID==12360 then sellRow=r end end
    check(sellRow~=nil,"Arcanite Bar trade recorded after single-side accept, >30s open, TRADE_CLOSED clear, and LE_GAME_ERR_TRADE_COMPLETE")
    eq(sellRow.qty,1,"Arcanite Bar trade qty == 1")
    eq(sellRow.total,260000,"Arcanite Bar trade total == 26g (260000c)")
    eq(sellRow.where,"Trade","Arcanite Bar trade where == Trade")
    eq(sellRow.cogs,100000,"Arcanite Bar trade consumes 10g craft COGS")
    eq(sellRow.extra.buyer,"BuyerBuddy","Arcanite Bar trade records partner")
    local ov=ns.Model.Compute("overview",{char=char,period="today",knownCostOnly=false})
    eq(ov.kpis.sales,260000,"Overview Sales KPI reflects 26g Arcanite Bar trade")
    eq(ov.kpis.profit,160000,"Overview Profit KPI reflects 16g net profit (26g - 10g COGS)")
    local adj=ns.Store.ReconcileGold(char,cash,"Logout Reconciliation")
    check(adj==nil,"Logout Reconciliation produces zero unexplained delta after trade capture")

    -- 2. TRADE_BUY where player enters gold without TRADE_MONEY_CHANGED and clicks Accept (1,0), TRADE_CLOSED, then UI_INFO_MESSAGE
    clock=clock+120
    local beforeBuyCount=#dayRows
    pSlots,tSlots,pGold,tGold={},{},0,0
    partnerName="MatSeller"
    ns.Capture.OnEvent(nil,"TRADE_SHOW")
    tSlots[1]={id=7078,name="Essence of Fire",qty=2}
    ns.Capture.OnEvent(nil,"TRADE_TARGET_ITEM_CHANGED")
    pGold=50000
    ns.Capture.OnEvent(nil,"TRADE_ACCEPT_UPDATE",1,0)
    ns.Capture.OnEvent(nil,"TRADE_CLOSED")
    cash=cash-50000
    bagCounts[7078]=2
    ns.Capture.OnEvent(nil,"UI_INFO_MESSAGE",245,"Trade complete.")
    local buyRow=dayRows[beforeBuyCount+1]
    check(buyRow and buyRow.type=="TRADE_BUY" and buyRow.itemID==7078,"TRADE_BUY recorded when local player gold entered without TRADE_MONEY_CHANGED")
    eq(buyRow.total,-50000,"TRADE_BUY records -5g total")

    -- 3. Same item split across 2 slots aggregates to 1 row; 2 distinct items get distinct eids
    clock=clock+120
    local beforeMulti=#dayRows
    pSlots,tSlots,pGold,tGold={},{},0,0
    partnerName="BulkBuyer"
    ns.Capture.OnEvent(nil,"TRADE_SHOW")
    pSlots[1]={id=21,name="Item 21",qty=2}
    pSlots[2]={id=21,name="Item 21",qty=3}
    pSlots[3]={id=26,name="Item 26",qty=1}
    tGold=12000
    ns.Capture.OnEvent(nil,"TRADE_ACCEPT_UPDATE",1,1)
    cash=cash+12000
    ns.Capture.OnEvent(nil,"UI_INFO_MESSAGE",245,"Trade complete.")
    eq(#dayRows,beforeMulti+2,"same item across 2 slots aggregates into 1 row while distinct items emit 2 rows")
    eq(dayRows[beforeMulti+1].qty,5,"aggregated item sums qty across trade slots")
    check(dayRows[beforeMulti+1].extra.eid~=dayRows[beforeMulti+2].extra.eid,"multi-item trade rows keep distinct event IDs")

    -- 4. Mixed trade: mats received + gold tip received logs both TRADE_BUY (0g) and MONEY_TRANSFER (+tip, Trade)
    clock=clock+120
    local beforeMixed=#dayRows
    pSlots,tSlots,pGold,tGold={},{},0,0
    partnerName="TipClient"
    ns.Capture.OnEvent(nil,"TRADE_SHOW")
    tSlots[1]={id=22,name="Mat 22",qty=1}
    tGold=30000
    ns.Capture.OnEvent(nil,"TRADE_ACCEPT_UPDATE",1,1)
    cash=cash+30000
    bagCounts[22]=1
    ns.Capture.OnEvent(nil,"UI_INFO_MESSAGE",245,"Trade complete.")
    eq(#dayRows,beforeMixed+2,"mixed mats + tip trade logs both TRADE_BUY and MONEY_TRANSFER")
    check(dayRows[beforeMixed+1].type=="TRADE_BUY" and dayRows[beforeMixed+1].total==0,"mixed mats + tip logs 0g TRADE_BUY for mats")
    check(dayRows[beforeMixed+2].type=="MONEY_TRANSFER" and dayRows[beforeMixed+2].total==30000 and dayRows[beforeMixed+2].where=="Trade","mixed mats + tip logs +3g MONEY_TRANSFER at Trade")

    -- 5. Cancelled trade after (1,0) accept and TRADE_CLOSED records nothing
    clock=clock+120
    local beforeCancel=#dayRows
    pSlots,tSlots,pGold,tGold={},{},0,0
    ns.Capture.OnEvent(nil,"TRADE_SHOW")
    pSlots[1]={id=12360,name="Arcanite Bar",qty=1}
    tGold=260000
    ns.Capture.OnEvent(nil,"TRADE_ACCEPT_UPDATE",1,0)
    ns.Capture.OnEvent(nil,"TRADE_CLOSED")
    ns.Capture.OnEvent(nil,"UI_INFO_MESSAGE",246,"Trade cancelled.")
    eq(#dayRows,beforeCancel,"cancelled trade after single accept logs no transactions")

    _G.MerchantMasterLedgerDB=oldLedger
    ns.Store.Init()
    _G.time=oldTime
    _G.GetMoney=oldMoney
    _G.GetItemCount=oldItemCount
    _G.GetNumTradeSlots=oldNumTrade
    _G.GetTradePlayerItemInfo=oldPInfo
    _G.GetTradePlayerItemLink=oldPLink
    _G.GetTradeTargetItemInfo=oldTInfo
    _G.GetTradeTargetItemLink=oldTLink
    _G.GetPlayerTradeMoney=oldPMoney
    _G.GetTargetTradeMoney=oldTMoney
    _G.UnitName=oldUnitName
    _G.LE_GAME_ERR_TRADE_COMPLETE=oldLeComplete
    _G.ERR_TRADE_COMPLETE=oldErrComplete
    _G.LE_GAME_ERR_TRADE_CANCELLED=oldLeCancel
    _G.ERR_TRADE_CANCELLED=oldErrCancel
    host.app.charKey=oldCharKey
    ns.Model=oldModel
end
-- Portfolio container boundaries, bank open/close snapshot lifecycle, legacy preservation, and Audit & Sync tool
do
    local inv = ns.Inventory
    local oldLedger = _G.MerchantMasterLedgerDB
    local oldHostDB = _G.MerchantMasterDB
    local oldContainer = _G.C_Container
    local oldEnum = _G.Enum
    local oldNumBag = _G.NUM_BAG_SLOTS
    local oldTotalBag = _G.NUM_TOTAL_EQUIPPED_BAG_SLOTS
    local oldNumBank = _G.NUM_BANKBAGSLOTS
    local oldBankFrame = _G.BankFrame
    local oldTime = _G.time
    local oldGetMoney = _G.GetMoney
    local clock = 1794500000
    _G.time = function() return clock end
    _G.GetMoney = function() return 12345 end

    _G.MerchantMasterLedgerDB = {}
    ns.Store.Init()
    local char, econ = ns.Store.CurrentCharAndEcon()
    _G.MerchantMasterDB = {
        itemIDs = { ["Peacebloom"] = 2447, ["Silverleaf"] = 765, ["Silk Cloth"] = 4306 },
        chars = {
            [char] = {
                name = "Tester",
                economy = econ,
                bags = { ["Peacebloom"] = 2 },
                bank = { ["Silk Cloth"] = 10 },
                mail = { ["Silverleaf"] = 4 },
            },
        },
    }

    -- 1. Container boundary: ReagentBag == 5 with NUM_BAG_SLOTS == 4 must NOT include bag 5 in bags
    _G.NUM_BAG_SLOTS = 4
    _G.NUM_TOTAL_EQUIPPED_BAG_SLOTS = 4
    _G.NUM_BANKBAGSLOTS = 6
    _G.Enum = { BagIndex = { Bank = -1, ReagentBag = 5, BankBag_1 = 5 } }
    local bagIDs, bagSet = inv.GetBagContainerIDs()
    local bankIDs = inv.GetBankContainerIDs()
    check(not bagSet[5], "ReagentBag=5 with 4 normal bags must NOT be scanned as a player bag")
    local bankHas5 = false
    for _, b in ipairs(bankIDs) do if b == 5 then bankHas5 = true end end
    check(bankHas5, "Bank bag 5 remains exclusively in bank container list")

    -- 2. First BAG_UPDATE_DELAYED preserves legacy MerchantMasterDB.chars[char].bank and mail
    local liveState = {
        bags = { [0] = { { id = 2447, qty = 2, link = "|Hitem:2447|h[Peacebloom]|h" } } },
        bank = { [5] = { { id = 4306, qty = 10, link = "|Hitem:4306|h[Silk Cloth]|h" } } },
        bankShown = false,
    }
    _G.BankFrame = { IsShown = function() return liveState.bankShown end }
    _G.C_Container = {
        GetContainerNumSlots = function(bag)
            if bag >= 0 and bag <= 4 then return 4 end
            if liveState.bankShown and (bag == -1 or (bag >= 5 and bag <= 10)) then return 4 end
            return 0
        end,
        GetContainerItemInfo = function(bag, slot)
            local src = (bag >= 0 and bag <= 4) and liveState.bags[bag] or (liveState.bankShown and liveState.bank[bag] or nil)
            local entry = src and src[slot]
            if not entry then return nil end
            return { itemID = entry.id, stackCount = entry.qty, hyperlink = entry.link, isBound = entry.bound == true }
        end,
    }
    ns.Capture.OnEvent(nil, "BAG_UPDATE_DELAYED")
    local snap1 = ns.Store.db.inventory[char]
    check(snap1 and snap1.bags[2447] == 2, "first BAG_UPDATE_DELAYED captures live bags")
    check(snap1 and snap1.bank[4306] == 10 and snap1.mail[765] == 4, "first BAG_UPDATE_DELAYED preserves legacy bank and mail instead of wiping")

    -- 3. Bank-bag withdraw + BANKFRAME_CLOSED: zero double-count and closed-bank never wipes bank
    liveState.bankShown = true
    ns.Capture.OnEvent(nil, "BANKFRAME_OPENED")
    eq(ns.Store.db.inventory[char].bank[4306], 10, "BANKFRAME_OPENED scans live bank bag 5")
    -- Withdraw 4 Silk Cloth from bank bag 5 to player bag 0 (triggers BAG_UPDATE_DELAYED, NOT PLAYERBANKSLOTS_CHANGED)
    liveState.bank[5] = { { id = 4306, qty = 6, link = "|Hitem:4306|h[Silk Cloth]|h" } }
    liveState.bags[0] = {
        { id = 2447, qty = 2, link = "|Hitem:2447|h[Peacebloom]|h" },
        { id = 4306, qty = 4, link = "|Hitem:4306|h[Silk Cloth]|h" },
    }
    ns.Capture.OnEvent(nil, "BAG_UPDATE_DELAYED")
    eq(ns.Store.db.inventory[char].bags[4306], 4, "withdrawn Silk Cloth appears in bags")
    eq(ns.Store.db.inventory[char].bank[4306], 6, "BAG_UPDATE_DELAYED while bank open updates bank bag 5 without double-counting")
    -- Final withdraw while bank open fires PLAYERBANKSLOTS_CHANGED, then BANKFRAME_CLOSED updates bags without re-scanning closed bank
    liveState.bank[5] = { { id = 4306, qty = 5, link = "|Hitem:4306|h[Silk Cloth]|h" } }
    liveState.bags[0][2].qty = 5
    ns.Capture.OnEvent(nil, "PLAYERBANKSLOTS_CHANGED")
    liveState.bankShown = false
    ns.Capture.OnEvent(nil, "BANKFRAME_CLOSED")
    eq(ns.Store.db.inventory[char].bags[4306], 5, "BANKFRAME_CLOSED captures final bag qty")
    eq(ns.Store.db.inventory[char].bank[4306], 5, "BANKFRAME_CLOSED preserves final bank qty without re-scanning bank after close")
    -- Closed-bank events with 0 bank slots MUST NEVER wipe stored bank
    ns.Capture.OnEvent(nil, "PLAYERBANKSLOTS_CHANGED")
    ns.Capture.OnEvent(nil, "BAG_UPDATE_DELAYED")
    eq(ns.Store.db.inventory[char].bank[4306], 5, "closed-bank PLAYERBANKSLOTS_CHANGED and BAG_UPDATE_DELAYED never wipe bank")

    -- 4. AnalyzePortfolio (bank closed vs open) + SyncPortfolio (dedup, stale lot, transit, basis avg preservation)
    ns.Store.db.wealth[char] = {
        at = clock, econ = econ,
        cats = {
            bags = {
                { id = 2447, name = "Peacebloom", qty = 1, unit = 100, total = 100, basis = "Live AH" },
                { id = 2447, name = "Peacebloom", qty = 1, unit = 100, total = 100, basis = "Live AH" },
                { id = 4306, name = "Silk Cloth", qty = 1, unit = 200, total = 200, basis = "Live AH" },
            },
            bank = {
                { id = 4306, name = "Silk Cloth", qty = 5, unit = 200, total = 1000, basis = "Live AH" },
            },
            mail = {}, gear = {}, listed = {},
        },
    }
    ns.Store.PostLot(char, econ, 2447, 3, 500, 10, clock - 60 * 3600, "Peacebloom", 7701)
    ns.Store.db.inTransitMail = {
        { id = "tr1", fromChar = "Alt", toChar = char, econ = econ, sentAt = clock - 90 * 86400, expiresAt = clock - 10, items = { [4306] = 2 }, money = 0 },
    }
    ns.Store.AddBasis(econ, 4306, 20, 20 * 250) -- 20 units @ 250c avg vs 10 physical units (5 bags + 5 bank)
    local closedRep = inv.AnalyzePortfolio({ char = char, econ = econ, bankOpen = false, now = clock })
    check(not closedRep.bankOpen and closedRep.bankStatus:find("CLOSED", 1, true) ~= nil, "AnalyzePortfolio marks closed bank clearly")
    local hasDup, hasBagDrift, hasStaleLot, hasStaleTransit, hasBasisExcess, hasFalseBankMiss = false, false, false, false, false, false
    for _, f in ipairs(closedRep.findings) do
        if f.code == "DUP" and f.itemID == 2447 then hasDup = true end
        if f.code == "BAG_DRIFT" and f.itemID == 4306 then hasBagDrift = true end
        if f.code == "STALE_LOT" and f.itemID == 2447 then hasStaleLot = true end
        if f.code == "STALE_TRANSIT" and f.itemID == 4306 then hasStaleTransit = true end
        if f.code == "BASIS_EXCESS" and f.itemID == 4306 then hasBasisExcess = true end
        if f.code == "BANK_DRIFT" and f.liveQty == 0 then hasFalseBankMiss = true end
    end
    check(hasDup, "AnalyzePortfolio detects duplicate Wealth Breakdown bag rows")
    check(hasBagDrift, "AnalyzePortfolio detects bag snapshot drift against live bags")
    check(hasStaleLot, "AnalyzePortfolio detects stale open AH lot older than 48h")
    check(hasStaleTransit, "AnalyzePortfolio detects expired in-transit mail")
    check(hasBasisExcess, "AnalyzePortfolio detects ledger basis qty excess vs tracked inventory")
    check(not hasFalseBankMiss, "AnalyzePortfolio never falsely flags closed-bank items as missing")

    -- Sync without basis alignment preserves bank & basis while fixing duplicates, bags, stale lots, and transit
    local sync1 = inv.SyncPortfolio({ char = char, econ = econ, bankOpen = false, now = clock, reconcileBasis = false })
    check(sync1 and sync1.ok, "SyncPortfolio completes cleanly")
    check(#ns.Store.db.wealth[char].cats.bags == 2, "SyncPortfolio merges duplicate Wealth Breakdown bag rows")
    eq(ns.Store.db.inventory[char].bank[4306], 5, "SyncPortfolio preserves closed bank snapshot")
    eq(#(ns.Store.Lots(char, 2447)), 0, "SyncPortfolio prunes >52h stale open AH lot")
    eq(#(ns.Store.db.inTransitMail or {}), 0, "SyncPortfolio prunes expired in-transit mail")
    local bQty1, bAvg1 = ns.Store.Basis(econ, 4306)
    eq(bQty1, 20, "SyncPortfolio(reconcileBasis=false) preserves ledger basis qty untouched")
    eq(bAvg1, 250, "SyncPortfolio(reconcileBasis=false) preserves unit avg cost")
    check(ns.Store.db.stats.portfolioAuditLog and #ns.Store.db.stats.portfolioAuditLog >= 1, "SyncPortfolio records persistent audit receipt")

    -- Sync WITH basis alignment caps basis qty to physical stock while preserving avg unit cost
    local sync2 = inv.SyncPortfolio({ char = char, econ = econ, bankOpen = false, now = clock, reconcileBasis = true })
    check(sync2 and sync2.ok and sync2.auditEntry.basisAdjusted == 1, "SyncPortfolio(reconcileBasis=true) aligns excess basis item")
    local bQty2, bAvg2 = ns.Store.Basis(econ, 4306)
    eq(bQty2, 10, "Aligned basis qty matches tracked physical stock (5 bags + 5 bank = 10)")
    eq(bAvg2, 250, "Aligned basis strictly preserves original unit avg cost (250c)")

    _G.MerchantMasterLedgerDB = oldLedger
    _G.MerchantMasterDB = oldHostDB
    _G.C_Container = oldContainer
    _G.Enum = oldEnum
    _G.NUM_BAG_SLOTS = oldNumBag
    _G.NUM_TOTAL_EQUIPPED_BAG_SLOTS = oldTotalBag
    _G.NUM_BANKBAGSLOTS = oldNumBank
    _G.BankFrame = oldBankFrame
    _G.time = oldTime
    _G.GetMoney = oldGetMoney
    ns.Capture._bankOpen = nil
    ns.Store.Init()
end

-- Regression: PLAYER_EQUIPMENT_CHANGED updates DB.inventory.gear, AnalyzePortfolio reports GEAR_DRIFT, and SyncPortfolio cleans alias/placeholder keys + syncs gear
do
    local oldLedger = _G.MerchantMasterLedgerDB
    local oldHostDB = _G.MerchantMasterDB
    local oldContainer = _G.C_Container
    local oldGetInvID = _G.GetInventoryItemID
    local oldTime = _G.time
    local oldGetMoney = _G.GetMoney
    local oldCharKey = host.app and host.app.charKey
    local clock = 1794600000
    _G.time = function() return clock end
    _G.GetMoney = function() return 10000 end
    _G.MerchantMasterLedgerDB = { schema = 1, stats = { chars = {} } }
    ns.Store.Init()
    local char = "Normal-Horde-ExampleRealm PvE-GearHero"
    local alias = "Normal-Horde-Forever-GearHero"
    local ghost = "Normal-Horde-Forever-Player"
    local econ = "Normal-Horde"
    local bagItems, equippedItem = { [7001] = 0 }, 7001
    host.app.charKey = char
    _G.MerchantMasterDB = {
        itemIDs = { ["Explorer Tunic"] = 7001 },
        chars = {
            [char] = { name = "GearHero", economy = econ, bags = {}, bank = {}, mail = {}, gear = { ["Explorer Tunic"] = 1 } },
            [alias] = { name = "GearHero", economy = econ, bags = {}, bank = {}, mail = {}, gear = { ["Explorer Tunic"] = 1 } },
            [ghost] = { name = "Player", economy = econ, bags = {}, bank = {}, mail = {}, gear = {} },
        },
    }
    _G.C_Container = {
        GetContainerNumSlots = function(b) return b == 0 and 1 or 0 end,
        GetContainerItemInfo = function(b, s)
            if b == 0 and s == 1 and (bagItems[7001] or 0) > 0 then
                return { itemID = 7001, stackCount = bagItems[7001], hyperlink = "|Hitem:7001|h[Explorer Tunic]|h", isBound = true }
            end
            return nil
        end,
    }
    _G.GetInventoryItemID = function(_, slot)
        if slot == 5 then return equippedItem end
        return nil
    end

    inv.ScanCurrentChar({ char = char, econ = econ })
    eq(inv.GetItemBreakdown(7001, econ).gear, 1, "Initial scan sees Explorer Tunic equipped once (alias collapsed)")
    eq(inv.GetItemBreakdown(7001, econ).bags, 0, "Initial bags have 0 Explorer Tunic")

    -- Unequip into bag: PLAYER_EQUIPMENT_CHANGED + BAG_UPDATE_DELAYED must move count from Gear -> Bags (Total = 1, never 2)
    equippedItem = nil
    bagItems[7001] = 1
    ns.Capture.OnEvent(nil, "PLAYER_EQUIPMENT_CHANGED")
    ns.Capture.OnEvent(nil, "BAG_UPDATE_DELAYED")
    local bdAfter = inv.GetItemBreakdown(7001, econ)
    eq(bdAfter.bags, 1, "Unequipped item counts 1 in bags")
    eq(bdAfter.gear, 0, "PLAYER_EQUIPMENT_CHANGED clears unequipped item from DB.inventory.gear")
    eq(bdAfter.total, 1, "Total equipment count remains 1 (not 2x Bags+Gear)")

    -- Re-equip item while stored DB.inventory still had old state -> AnalyzePortfolio detects GEAR_DRIFT + ALIAS
    equippedItem = 7001
    bagItems[7001] = 0
    ns.Store.SaveSnapshot(alias, "2026-11-20", { gold = 500, items = 420, listed = 0, econ = econ })
    ns.Store.db.wealth[alias] = { at = clock - 100, econ = econ, cats = { bags = {}, bank = {}, mail = {}, gear = { { id = 7001, name = "Explorer Tunic", qty = 1, unit = 420, total = 420 } }, listed = {} } }
    local repBefore = inv.AnalyzePortfolio({ char = char, econ = econ, bankOpen = false, now = clock })
    local sawGearDrift, sawAlias = false, false
    for _, f in ipairs(repBefore.findings) do
        if f.code == "GEAR_DRIFT" and f.itemID == 7001 then sawGearDrift = true end
        if f.code == "ALIAS" then sawAlias = true end
    end
    check(sawGearDrift, "AnalyzePortfolio detects GEAR_DRIFT when live equipped gear differs from stored snapshot")
    check(sawAlias, "AnalyzePortfolio detects alias and placeholder character keys")

    local syncRes = inv.SyncPortfolio({ char = char, econ = econ, bankOpen = false, now = clock })
    check(syncRes and syncRes.ok, "SyncPortfolio completes alias cleanup and live gear sync")
    eq(ns.Store.db.inventory[char].gear[7001], 1, "SyncPortfolio syncs live equipped gear into DB.inventory")
    check(ns.Store.db.snaps[alias] == nil and ns.Store.db.wealth[alias] == nil and _G.MerchantMasterDB.chars[alias] == nil,
        "SyncPortfolio removes duplicate alias character key")
    check(ns.Store.db.snaps[char] and ns.Store.db.snaps[char]["2026-11-20"] ~= nil,
        "SyncPortfolio preserves historical snap day from merged alias key")
    check(_G.MerchantMasterDB.chars[ghost] == nil, "SyncPortfolio removes placeholder Normal-Horde-Forever-Player")

    if host.app then
        host.app.charKey = oldCharKey
    end
    _G.MerchantMasterLedgerDB = oldLedger
    _G.MerchantMasterDB = oldHostDB
    _G.C_Container = oldContainer
    _G.GetInventoryItemID = oldGetInvID
    _G.time = oldTime
    _G.GetMoney = oldGetMoney
    ns.Store.Init()
end

-- Disenchant capture: proportional cost carryover, remainder copper split, and 0-cost looted BoE
do
    local oldLedger = _G.MerchantMasterLedgerDB
    local oldContainer = _G.C_Container
    local oldGetItemCount = _G.GetItemCount
    local oldMarketPrice = host.GetItemMarketPrice
    local oldItemName = ns.Model.ItemName
    _G.MerchantMasterLedgerDB = { schema = 1, stats = { chars = {} } }
    ns.Store.Init()
    local char, econ = ns.Store.CurrentCharAndEcon()
    local bagState = { [8101] = 1, [8102] = 0, [8103] = 1, [8104] = 0, [8105] = 0, [8106] = 0, [8107] = 1, [8108] = 0 }
    local slotOrder = { 8101, 8102, 8103, 8104, 8105, 8106, 8107, 8108 }
    local prices = { [8102] = 20000, [8104] = 1000, [8105] = 1000, [8106] = 1000, [8108] = 20000 }
    local names = { [8101] = "Green Lens", [8102] = "Large Radiant Shard", [8103] = "Arcane Robe", [8107] = "Looted Belt" }
    host.GetItemMarketPrice = function(id) return prices[id] or 0 end
    ns.Model.ItemName = function(id) return names[id] or ("Item " .. tostring(id)) end
    _G.C_Container = {
        GetContainerNumSlots = function(bag) return bag == 0 and #slotOrder or 0 end,
        GetContainerItemInfo = function(bag, slot)
            if bag ~= 0 then return nil end
            local id = slotOrder[slot]
            local n = id and bagState[id] or 0
            if n > 0 then return { itemID = id, stackCount = n } end
        end,
    }
    _G.GetItemCount = function(id) return bagState[id] or 0 end

    -- Case 1: 1g Green Lens -> 2g Large Radiant Shard carries over exact 1g basis (NOT 2g marketValue)
    ns.Store.AddBasis(econ, 8101, 1, 10000)
    ns.Capture.OnEvent(nil, "UNIT_SPELLCAST_SUCCEEDED", "player", "de1", 13262)
    bagState[8101] = 0; bagState[8102] = 1
    ns.Capture.OnEvent(nil, "BAG_UPDATE_DELAYED")
    local rows = ns.Store.db.days[ns.Store.DayKey()].r
    local b1, r1
    for _, r in ipairs(rows) do
        if r.type == "DISENCHANT_BROKEN" and r.itemID == 8101 then b1 = r
        elseif r.type == "DISENCHANT_RECEIVE" and r.itemID == 8102 then r1 = r end
    end
    check(b1 and b1.cogs == 10000 and b1.profit == 0, "DE capture books 0 profit on Green Lens DISENCHANT_BROKEN")
    check(r1 and r1.extra.costCarryover == true and r1.extra.allocBasis == 10000 and r1.extra.marketValue == 20000 and r1.extra.srcName == "Green Lens",
        "DE capture stamps costCarryover=true and carries 10000c basis instead of 20000c marketValue")
    eq(select(2, ns.Store.Basis(econ, 8102)), 10000, "Large Radiant Shard basis equals 10000c source cost")

    -- Case 2: Multi-output exact integer copper split (100c across 3 equal-value outputs -> 33 + 33 + 34 = 100)
    ns.Store.AddBasis(econ, 8103, 1, 100)
    ns.Capture.OnEvent(nil, "UNIT_SPELLCAST_SUCCEEDED", "player", "de2", 13262)
    bagState[8103] = 0; bagState[8104] = 1; bagState[8105] = 1; bagState[8106] = 1
    ns.Capture.OnEvent(nil, "BAG_UPDATE_DELAYED")
    local splitRows, splitSum = {}, 0
    for _, r in ipairs(ns.Store.db.days[ns.Store.DayKey()].r) do
        if r.type == "DISENCHANT_RECEIVE" and r.extra.srcItemID == 8103 then
            splitRows[#splitRows + 1] = r
            splitSum = splitSum + (tonumber(r.extra.allocBasis) or 0)
        end
    end
    eq(#splitRows, 3, "multi-output DE emits 3 DISENCHANT_RECEIVE rows")
    eq(splitSum, 100, "multi-output DE conserves exact 100c copper total")
    eq(splitRows[1].extra.allocBasis, 33, "first multi-output share is 33c")
    eq(splitRows[2].extra.allocBasis, 33, "second multi-output share is 33c")
    eq(splitRows[3].extra.allocBasis, 34, "final multi-output share receives 34c remainder")

    -- Case 3: 0-cost looted BoE DE -> allocBasis == 0, costCarryover == true, basis == 0
    ns.Capture.OnEvent(nil, "UNIT_SPELLCAST_SUCCEEDED", "player", "de3", 13262)
    bagState[8107] = 0; bagState[8108] = 1
    ns.Capture.OnEvent(nil, "BAG_UPDATE_DELAYED")
    local r3
    for _, r in ipairs(ns.Store.db.days[ns.Store.DayKey()].r) do
        if r.type == "DISENCHANT_RECEIVE" and r.itemID == 8108 then r3 = r end
    end
    check(r3 and r3.extra.costCarryover == true and r3.extra.allocBasis == 0 and r3.extra.marketValue == 20000,
        "0-cost looted BoE DE sets allocBasis=0 with costCarryover=true even when marketValue=20000")
    eq(select(2, ns.Store.Basis(econ, 8108)), 0, "0-cost looted BoE output has 0 basis")

    host.GetItemMarketPrice = oldMarketPrice
    ns.Model.ItemName = oldItemName
    _G.C_Container = oldContainer
    _G.GetItemCount = oldGetItemCount
    _G.MerchantMasterLedgerDB = oldLedger
    ns.Store.Init()
end

-- Track D: Partial multi-item mail (slot 1 nil, slots 2-3 Heart of the Wild x20, stale Thick Leather subject)
-- across Capture.ScanMailboxSnapshot and Inventory.ScanMailbox under 5-return and 6-return GetInboxItem.
do
    local oldLedger = _G.MerchantMasterLedgerDB
    local oldHostDB = _G.MerchantMasterDB
    local oldCharKey = host.app.charKey
    local oldInboxNum = _G.GetInboxNumItems
    local oldInboxHeader = _G.GetInboxHeaderInfo
    local oldInboxInvoice = _G.GetInboxInvoiceInfo
    local oldInboxItem = _G.GetInboxItem
    local oldInboxLink = _G.GetInboxItemLink
    local oldAttachMax = _G.ATTACHMENTS_MAX_RECEIVE
    local oldRetrieving = _G.RETRIEVING_DATA
    local oldCItem = _G.C_Item
    local oldInst = _G.GetItemInfoInstant

    _G.MerchantMasterLedgerDB = { schema = 1, stats = { chars = {} } }
    _G.MerchantMasterDB = { chars = { ["Normal-Horde-Forever-Hero"] = { name = "Hero", economy = "Normal-Horde" } }, itemIDs = {} }
    host.app.charKey = "Normal-Horde-Forever-Hero"
    ns.Store.Init()
    _G.ATTACHMENTS_MAX_RECEIVE = 12
    _G.RETRIEVING_DATA = "Retrieving data"
    _G.C_Item = {
        GetItemInfoInstant = function(spec)
            if spec == "Heart of the Wild" or spec == 8140 then return 8140, "Trade Goods", "Other", "", 134334, 7, 0 end
            if spec == "Thick Leather" or spec == 4304 then return 4304, "Trade Goods", "Leather", "", 134254, 7, 0 end
            return nil
        end,
    }
    _G.GetItemInfoInstant = _G.C_Item.GetItemInfoInstant

    local modes = {
        { label = "5-return", sig5 = true, useLink = true, tex = 134334 },
        { label = "5-return-nolink", sig5 = true, useLink = false, tex = "Interface\\Icons\\INV_Misc_Organ_03" },
        { label = "6-return", sig5 = false, useLink = true, tex = 134334 },
        { label = "6-return-nolink", sig5 = false, useLink = false, tex = 134334 },
    }
    local hasCases = { 2, 1, true }

    for _, mode in ipairs(modes) do
        for _, hasVal in ipairs(hasCases) do
            -- Seed prior stale Thick Leather (4304) in mail to confirm partial rescan clears it to 0.
            inv.AcceptMailboxSnapshot({ items = { [4304] = 20, [8140] = 40 } })
            local slots = {
                [1] = nil,
                [2] = { name = "Heart of the Wild", id = 8140, tex = mode.tex, count = 20, quality = 2, canUse = true },
                [3] = { name = "Heart of the Wild", id = 8140, tex = mode.tex, count = 20, quality = 2, canUse = true },
            }
            _G.GetInboxNumItems = function() return 1, 1 end
            _G.GetInboxHeaderInfo = function()
                return nil, nil, "Auction House", "Thick Leather (20)", 0, 0, 30, hasVal, false, false
            end
            _G.GetInboxInvoiceInfo = function() return nil end
            _G.GetInboxItem = function(_, slot)
                local a = slots[slot]
                if not a then return nil end
                if mode.sig5 then
                    return a.name, a.tex, a.count, a.quality, a.canUse
                end
                return a.name, a.id, a.tex, a.count, a.quality, a.canUse
            end
            _G.GetInboxItemLink = function(_, slot)
                if not mode.useLink then return nil end
                local a = slots[slot]
                return a and ("|cffffffff|Hitem:" .. tostring(a.id) .. "::::::::60:::::|h[" .. a.name .. "]|h|r") or nil
            end

            local capSnap = ns.Capture.ScanMailboxSnapshot(true)
            check(capSnap ~= nil, "TrackD Capture.ScanMailboxSnapshot non-nil (" .. mode.label .. ", hasItem=" .. tostring(hasVal) .. ")")
            eq(capSnap.items[8140], 40, "TrackD Capture Heart of the Wild=40 (" .. mode.label .. ", hasItem=" .. tostring(hasVal) .. ")")
            eq(capSnap.items[4304] or 0, 0, "TrackD Capture Thick Leather=0 (" .. mode.label .. ", hasItem=" .. tostring(hasVal) .. ")")
            eq(capSnap.names["Heart of the Wild"], 40, "TrackD Capture Heart name qty=40 (" .. mode.label .. ", hasItem=" .. tostring(hasVal) .. ")")
            eq(capSnap.names["Thick Leather"] or 0, 0, "TrackD Capture Thick Leather name qty=0 (" .. mode.label .. ", hasItem=" .. tostring(hasVal) .. ")")

            local invSnap = inv.ScanMailbox()
            check(invSnap ~= nil and invSnap.mail ~= nil, "TrackD Inventory.ScanMailbox non-nil (" .. mode.label .. ", hasItem=" .. tostring(hasVal) .. ")")
            eq(invSnap.mail[8140], 40, "TrackD Inventory Heart of the Wild=40 (" .. mode.label .. ", hasItem=" .. tostring(hasVal) .. ")")
            eq(invSnap.mail[4304] or 0, 0, "TrackD Inventory Thick Leather=0 (" .. mode.label .. ", hasItem=" .. tostring(hasVal) .. ")")
        end

        -- Stale over-reported hasItem=3 with only 2 loaded slots rejects snapshot as incomplete (guards prior totals).
        inv.AcceptMailboxSnapshot({ items = { [8140] = 40 } })
        local overSlots = {
            [2] = { name = "Heart of the Wild", id = 8140, tex = mode.tex, count = 20, quality = 2, canUse = true },
            [3] = { name = "Heart of the Wild", id = 8140, tex = mode.tex, count = 20, quality = 2, canUse = true },
        }
        _G.GetInboxNumItems = function() return 1, 1 end
        _G.GetInboxHeaderInfo = function()
            return nil, nil, "Auction House", "Thick Leather (20)", 0, 0, 30, 3, false, false
        end
        _G.GetInboxInvoiceInfo = function() return nil end
        _G.GetInboxItem = function(_, slot)
            local a = overSlots[slot]
            if not a then return nil end
            if mode.sig5 then return a.name, a.tex, a.count, a.quality, a.canUse end
            return a.name, a.id, a.tex, a.count, a.quality, a.canUse
        end
        _G.GetInboxItemLink = function(_, slot)
            if not mode.useLink then return nil end
            local a = overSlots[slot]
            return a and ("|cffffffff|Hitem:" .. tostring(a.id) .. "::::::::60:::::|h[" .. a.name .. "]|h|r") or nil
        end
        check(ns.Capture.ScanMailboxSnapshot(true) == nil, "TrackD Capture rejects over-declared hasItem=3 with 2 loaded (" .. mode.label .. ")")
        check(inv.ScanMailbox() == nil, "TrackD Inventory rejects over-declared hasItem=3 with 2 loaded (" .. mode.label .. ")")
        eq(inv.GetItemBreakdown(8140).mail, 40, "TrackD Inventory preserves prior 40x Heart on rejected snapshot (" .. mode.label .. ")")
    end

    -- Wave 3: Classic 5-return a2 == linkID collision (textureFileID == 8140, count = 20, quality = 2, canUse = true)
    inv.AcceptMailboxSnapshot({ items = {} })
    local colSlots = {
        [2] = { name = "Heart of the Wild", id = 8140, tex = 8140, count = 20, quality = 2, canUse = true },
        [3] = { name = "Heart of the Wild", id = 8140, tex = 8140, count = 20, quality = 2, canUse = true },
    }
    _G.GetInboxNumItems = function() return 1, 1 end
    _G.GetInboxHeaderInfo = function() return nil, nil, "Auction House", "Thick Leather (20)", 0, 0, 30, 2, false, false end
    _G.GetInboxInvoiceInfo = function() return nil end
    _G.GetInboxItem = function(_, slot)
        local a = colSlots[slot]
        if not a then return nil end
        return a.name, a.tex, a.count, a.quality, a.canUse
    end
    _G.GetInboxItemLink = function(_, slot)
        local a = colSlots[slot]
        return a and ("|cffffffff|Hitem:" .. tostring(a.id) .. "::::::::60:::::|h[" .. a.name .. "]|h|r") or nil
    end
    local capCol = ns.Capture.ScanMailboxSnapshot(true)
    local invCol = inv.ScanMailbox()
    check(capCol ~= nil and capCol.items[8140] == 40, "Wave3 Capture 5-return a2==linkID collision reads count=20 (40 total), not quality=2")
    check(invCol ~= nil and invCol.mail[8140] == 40, "Wave3 Inventory 5-return a2==linkID collision reads count=20 (40 total), not quality=2")

    -- Wave 3: item:0 / a2 == 0 guard (rejects unknown itemID=0; falls back cleanly to 6-return a2 > 0 when valid)
    _G.GetInboxHeaderInfo = function() return nil, nil, "Sender", "Malformed zero item", 0, 0, 30, 1, false, false end
    _G.GetInboxItem = function(_, slot)
        if slot == 1 then return "Mystery", 0, 134400, 5, 1, true end
        return nil
    end
    _G.GetInboxItemLink = function(_, slot)
        if slot == 1 then return "|cffffffff|Hitem:0::::::::60:::::|h[Mystery]|h|r" end
        return nil
    end
    check(ns.Capture.ScanMailboxSnapshot(true) == nil, "Wave3 Capture rejects item:0 + a2=0 without polluting items[0]")
    check(inv.ScanMailbox() == nil, "Wave3 Inventory rejects item:0 + a2=0 without polluting mail[0]")
    _G.GetInboxItem = function(_, slot)
        if slot == 1 then return "Heart of the Wild", 8140, 134334, 20, 2, true end
        return nil
    end
    _G.GetInboxItemLink = function(_, slot)
        if slot == 1 then return "|cffffffff|Hitem:0::::::::60:::::|h[Heart of the Wild]|h|r" end
        return nil
    end
    local capZeroFallback = ns.Capture.ScanMailboxSnapshot(true)
    local invZeroFallback = inv.ScanMailbox()
    check(capZeroFallback ~= nil and capZeroFallback.items[0] == nil and capZeroFallback.items[8140] == 20,
        "Wave3 Capture item:0 falls back to valid 6-return a2=8140 without items[0]")
    check(invZeroFallback ~= nil and invZeroFallback.mail[0] == nil and invZeroFallback.mail[8140] == 20,
        "Wave3 Inventory item:0 falls back to valid 6-return a2=8140 without mail[0]")

    -- Wave 3: Fail-closed cod == nil / subj == nil on mails with attachments (while cash-only cod == nil stays unaffected)
    inv.AcceptMailboxSnapshot({ items = { [8140] = 20 } })
    local badHeaders = {
        { subj = "Unloaded COD", cod = nil, has = 1 },
        { subj = nil, cod = 0, has = 1 },
    }
    _G.GetInboxItem = function(_, slot)
        if slot == 1 then return "Heart of the Wild", 8140, 134334, 20, 2, true end
        return nil
    end
    _G.GetInboxItemLink = function(_, slot)
        if slot == 1 then return "|cffffffff|Hitem:8140::::::::60:::::|h[Heart of the Wild]|h|r" end
        return nil
    end
    for bi, bh in ipairs(badHeaders) do
        _G.GetInboxHeaderInfo = function() return nil, nil, "Auction House", bh.subj, 0, bh.cod, 30, bh.has, false, false end
        check(ns.Capture.ScanMailboxSnapshot(true) == nil, "Wave3 Capture fail-closed on bad attachment header #" .. bi)
        check(inv.ScanMailbox() == nil, "Wave3 Inventory fail-closed on bad attachment header #" .. bi)
    end
    _G.GetInboxHeaderInfo = function()
        return nil, nil, "Auction House", "Auction successful: Copper Bar (5)", 500, nil, 30, false, false, false
    end
    _G.GetInboxInvoiceInfo = function() return "seller", "Copper Bar", "Buyer", 500, 500, 0, 25, 0, 0, 0, 5, true end
    _G.GetInboxItem = function() return nil end
    _G.GetInboxItemLink = function() return nil end
    local capCash = ns.Capture.ScanMailboxSnapshot(true)
    local invCash = inv.ScanMailbox()
    check(capCash ~= nil and next(capCash.items) == nil, "Wave3 Capture cash-only hasItem=false with cod=nil stays non-nil")
    check(invCash ~= nil and next(invCash.mail) == nil, "Wave3 Inventory cash-only hasItem=false with cod=nil stays non-nil")

    _G.MerchantMasterLedgerDB = oldLedger
    _G.MerchantMasterDB = oldHostDB
    host.app.charKey = oldCharKey
    _G.GetInboxNumItems = oldInboxNum
    _G.GetInboxHeaderInfo = oldInboxHeader
    _G.GetInboxInvoiceInfo = oldInboxInvoice
    _G.GetInboxItem = oldInboxItem
    _G.GetInboxItemLink = oldInboxLink
    _G.ATTACHMENTS_MAX_RECEIVE = oldAttachMax
    _G.RETRIEVING_DATA = oldRetrieving
    _G.C_Item = oldCItem
    _G.GetItemInfoInstant = oldInst
    ns.Store.Init()
end

-- WoW Forever 1.60.1 (ATTACHMENTS_MAX_RECEIVE=16, 7-return GetInboxItem, Mail #18 "Retrieving data" non-COD item mail)
-- plus Inventory.ReceiveTransitMail >1h vs <1h Auction House retirement & AnalyzePortfolio /mm mergechar hint
do
    local oldLedger = _G.MerchantMasterLedgerDB
    local oldHostDB = _G.MerchantMasterDB
    local oldCharKey = host.app.charKey
    local oldTime = _G.time
    local oldInboxNum = _G.GetInboxNumItems
    local oldInboxHeader = _G.GetInboxHeaderInfo
    local oldInboxInvoice = _G.GetInboxInvoiceInfo
    local oldInboxItem = _G.GetInboxItem
    local oldInboxLink = _G.GetInboxItemLink
    local oldAttachMax = _G.ATTACHMENTS_MAX_RECEIVE
    local oldAttachGen = _G.ATTACHMENTS_MAX
    local oldRetrieving = _G.RETRIEVING_DATA
    local oldCItem = _G.C_Item
    local oldInst = _G.GetItemInfoInstant

    local clock = 1794600000
    _G.time = function() return clock end
    _G.MerchantMasterLedgerDB = { schema = 1, stats = { chars = {} } }
    _G.MerchantMasterDB = {
        chars = {
            ["Normal-Horde-Forever-The Endboss"] = { name = "The Endboss", firstName = "The", economy = "Normal-Horde", guid = "Player-16001-END" },
        },
        itemIDs = {},
    }
    host.app.charKey = "Normal-Horde-Forever-The Endboss"
    ns.Store.Init()
    _G.RETRIEVING_DATA = "Retrieving data"
    _G.C_Item = {
        GetItemInfoInstant = function(spec)
            if spec == "Wildvine" or spec == 8153 then return 8153, "Trade Goods", "Herb", "", 134410, 7, 0 end
            if spec == "Red Wolf Meat" or spec == 12203 then return 12203, "Trade Goods", "Meat", "", 134021, 7, 0 end
            return nil
        end,
    }
    _G.GetItemInfoInstant = _G.C_Item.GetItemInfoInstant

    local inbox = {}
    local function setupSevenReturnMocks(withLink)
        _G.GetInboxNumItems = function() return #inbox, #inbox end
        _G.GetInboxHeaderInfo = function(idx)
            local m = inbox[idx]
            if not m then return nil end
            return nil, nil, m.sender or "Auction House", m.subject, m.money, m.cod, 30, m.hasItem, false, false
        end
        _G.GetInboxInvoiceInfo = function(idx)
            local m = inbox[idx]
            if m and m.invoice then
                return m.invoice, m.invName or "Wildvine", "Buyer", m.money or 0, m.money or 0, 0, 0, 0, 0, 0, 1, true
            end
            return nil
        end
        _G.GetInboxItem = function(idx, slot)
            local m = inbox[idx]
            local a = m and m.slots and m.slots[slot]
            if not a then return nil end
            -- WoW Forever 1.60.1 7-return: name, itemID, texture, count, quality, canUse, isBound
            return a.name, a.id, a.tex, a.count, a.quality or 1, a.canUse == true, a.isBound == true
        end
        _G.GetInboxItemLink = function(idx, slot)
            if not withLink then return nil end
            local m = inbox[idx]
            local a = m and m.slots and m.slots[slot]
            if not a or not a.id or a.id <= 0 then return nil end
            return "|cffffffff|Hitem:" .. tostring(a.id) .. "::::::::60:::::|h[" .. tostring(a.name) .. "]|h|r"
        end
    end

    local wildvine16 = {}
    for s = 1, 16 do
        wildvine16[s] = { name = "Wildvine", id = 8153, tex = 134410, count = 20, quality = 1, canUse = true, isBound = false }
    end
    local sparseMeat12 = {}
    for s = 5, 16 do
        sparseMeat12[s] = { name = "Red Wolf Meat", id = 12203, tex = 134021, count = 20, quality = 1, canUse = false, isBound = true }
    end

    -- Test both ATTACHMENTS_MAX_RECEIVE = 16 and nil fallback (defaulting to 16), with and without links
    for _, cfg in ipairs({
        { maxRec = 16, withLink = true, label = "max16-link" },
        { maxRec = 16, withLink = false, label = "max16-nolink" },
        { maxRec = nil, withLink = true, label = "nilfallback16-link" },
    }) do
        _G.ATTACHMENTS_MAX_RECEIVE = cfg.maxRec
        _G.ATTACHMENTS_MAX = nil
        inbox = {
            { subject = "Retrieving data", money = 0, cod = 0, hasItem = 16, slots = wildvine16 },
            { subject = "Auction won: Red Wolf Meat (320)", money = 0, cod = 0, hasItem = 12, slots = sparseMeat12 },
        }
        setupSevenReturnMocks(cfg.withLink)
        local cap16 = ns.Capture.ScanMailboxSnapshot(true)
        check(cap16 ~= nil, "Forever 1.60.1 Capture succeeds (" .. cfg.label .. ")")
        eq(cap16.items[8153], 320, "Forever 1.60.1 Mail #18 Retrieving data 16x20 Wildvine=320 (" .. cfg.label .. ")")
        eq(cap16.items[12203], 240, "Forever 1.60.1 sparse slots 5..16 Red Wolf Meat=240 (" .. cfg.label .. ")")
        check(cap16.records and cap16.records[1] and cap16.records[1].subjectPending == true and cap16.records[1].subject == "Wildvine",
            "Forever 1.60.1 Mail #18 stamps subjectPending and resolved item subject (" .. cfg.label .. ")")

        local inv16 = inv.ScanMailbox()
        check(inv16 ~= nil and inv16.mail ~= nil, "Forever 1.60.1 Inventory.ScanMailbox succeeds (" .. cfg.label .. ")")
        eq(inv16.mail[8153], 320, "Forever 1.60.1 Inventory Wildvine=320 (" .. cfg.label .. ")")
        eq(inv16.mail[12203], 240, "Forever 1.60.1 Inventory sparse slots 5..16 Red Wolf Meat=240 (" .. cfg.label .. ")")
    end

    -- Fail-closed cases: cash-invoice RETRIEVING_DATA (money > 0), COD > 0, unloaded attachment name = RETRIEVING_DATA, incomplete 12/16
    _G.ATTACHMENTS_MAX_RECEIVE = 16
    setupSevenReturnMocks(true)
    local partial12 = {}
    for s = 1, 12 do
        partial12[s] = { name = "Wildvine", id = 8153, tex = 134410, count = 20, quality = 1, canUse = true, isBound = false }
    end
    local unloading16 = {}
    for s = 1, 15 do
        unloading16[s] = { name = "Wildvine", id = 8153, tex = 134410, count = 20, quality = 1, canUse = true, isBound = false }
    end
    unloading16[16] = { name = _G.RETRIEVING_DATA, id = 8153, tex = 134410, count = 20, quality = 1, canUse = true, isBound = false }

    local failCases = {
        { label = "cash-invoice RETRIEVING_DATA money>0", mail = { subject = _G.RETRIEVING_DATA, money = 950, cod = 0, hasItem = 0, invoice = "seller", slots = {} } },
        { label = "Retrieving data subject with money>0 and item", mail = { subject = "Retrieving data", money = 100, cod = 0, hasItem = 1, slots = { [1] = wildvine16[1] } } },
        { label = "Retrieving data subject with cod>0", mail = { subject = "Retrieving data", money = 0, cod = 500, hasItem = 1, slots = { [1] = wildvine16[1] } } },
        { label = "Retrieving data subject with hasItem=0", mail = { subject = "Retrieving data", money = 0, cod = 0, hasItem = 0, slots = {} } },
        { label = "Unloaded slot 16 attachment name=RETRIEVING_DATA", mail = { subject = "Auction won: Wildvine (320)", money = 0, cod = 0, hasItem = 16, slots = unloading16 } },
        { label = "Retrieving data subject with only 12/16 loaded", mail = { subject = "Retrieving data", money = 0, cod = 0, hasItem = 16, slots = partial12 } },
    }
    for _, fc in ipairs(failCases) do
        inv.AcceptMailboxSnapshot({ items = { [8153] = 320 } })
        inbox = { fc.mail }
        check(ns.Capture.ScanMailboxSnapshot(true) == nil, "Fail-closed Capture rejects: " .. fc.label)
        check(inv.ScanMailbox() == nil, "Fail-closed Inventory rejects: " .. fc.label)
        eq(inv.GetItemBreakdown(8153, "Normal-Horde").mail, 320, "Fail-closed preserves prior 320 Wildvine: " .. fc.label)
    end

    -- ReceiveTransitMail: fullScan == true retires >=1h Auction House entries while preserving <1h in-flight AH mail
    ns.Store.db.inTransitMail = {}
    inv.RecordInTransitMail("Normal-Horde-Forever-The Endboss", { { itemID = 8153, qty = 20 } }, 0, clock - 3600, "Auction House", "Normal-Horde")
    inv.RecordInTransitMail("Normal-Horde-Forever-The Endboss", { { itemID = 12203, qty = 40 } }, 0, clock - 7200, "Auction House", "Normal-Horde")
    inv.RecordInTransitMail("Normal-Horde-Forever-The Endboss", { { itemID = 8140, qty = 15 } }, 0, clock - 3599, "Auction House", "Normal-Horde")
    inv.RecordInTransitMail("Normal-Horde-Forever-The Endboss", { { itemID = 4304, qty = 10 } }, 0, clock - 60, "Normal-Horde-Forever-Alt", "Normal-Horde")

    local nonFullRemoved = inv.ReceiveTransitMail("Normal-Horde-Forever-The Endboss", {}, { fullScan = false, snapshotAt = clock })
    eq(nonFullRemoved, 0, "ReceiveTransitMail(fullScan=false) preserves >1h AH and alt transit when arrived is empty")
    eq(#(ns.Store.db.inTransitMail or {}), 4, "All 4 transit entries remain after non-fullScan")

    local fullRemoved = inv.ReceiveTransitMail("Normal-Horde-Forever-The Endboss", {}, { fullScan = true, snapshotAt = clock })
    eq(fullRemoved, 3, "ReceiveTransitMail(fullScan=true) retires >=1h AH entries (3600s, 7200s) and alt mail while preserving <1h AH")
    eq(#(ns.Store.db.inTransitMail or {}), 1, "Exactly 1 recent <1h Auction House entry remains in inTransitMail")
    eq(inv.GetItemBreakdown(8153, "Normal-Horde").inTransit, 0, ">=1h Auction House Wildvine retired from inTransit")
    eq(inv.GetItemBreakdown(12203, "Normal-Horde").inTransit, 0, "2h Auction House Red Wolf Meat retired from inTransit")
    eq(inv.GetItemBreakdown(4304, "Normal-Horde").inTransit, 0, "Alt-to-alt transit retired on fullScan")
    eq(inv.GetItemBreakdown(8140, "Normal-Horde").inTransit, 15, "<1h (3599s) in-flight Auction House Heart of the Wild preserved")

    -- AnalyzePortfolio emits /mm mergechar hint when ambiguous single-word Forever key exists
    local oldKey = "Normal-Horde-Forever-The"
    local altKey2 = "Normal-Horde-Forever-The Banker"
    _G.MerchantMasterDB.chars[oldKey] = { name = "The", economy = "Normal-Horde" }
    _G.MerchantMasterDB.chars[altKey2] = { name = "The Banker", firstName = "The", economy = "Normal-Horde", guid = "Player-16001-BNK" }
    ns.Store.db.wealth[oldKey] = { econ = "Normal-Horde", at = clock - 500, cats = { bags = {} } }
    ns.Store.db.wealth["Normal-Horde-Forever-The Endboss"] = { econ = "Normal-Horde", at = clock, cats = { bags = {} } }
    ns.Store.db.wealth[altKey2] = { econ = "Normal-Horde", at = clock, cats = { bags = {} } }
    local audit = inv.AnalyzePortfolio({ char = "Normal-Horde-Forever-The Endboss", econ = "Normal-Horde", now = clock })
    local sawMergeHint = false
    for _, f in ipairs(audit.findings or {}) do
        if f.code == "ALIAS" and type(f.reason) == "string" and f.reason:find('/mm mergechar The "The Endboss"', 1, true) then
            sawMergeHint = true
            break
        end
    end
    check(sawMergeHint, "AnalyzePortfolio ambiguous [ALIAS] finding includes /mm mergechar The \"The Endboss\" hint")

    _G.MerchantMasterLedgerDB = oldLedger
    _G.MerchantMasterDB = oldHostDB
    host.app.charKey = oldCharKey
    _G.time = oldTime
    _G.GetInboxNumItems = oldInboxNum
    _G.GetInboxHeaderInfo = oldInboxHeader
    _G.GetInboxInvoiceInfo = oldInboxInvoice
    _G.GetInboxItem = oldInboxItem
    _G.GetInboxItemLink = oldInboxLink
    _G.ATTACHMENTS_MAX_RECEIVE = oldAttachMax
    _G.ATTACHMENTS_MAX = oldAttachGen
    _G.RETRIEVING_DATA = oldRetrieving
    _G.C_Item = oldCItem
    _G.GetItemInfoInstant = oldInst
    ns.Store.Init()
end

-- Wave 3: Capture.lua subjectPending protection against AH_EXPIRE duplication and item-name false positives
do
    local oldLedger = _G.MerchantMasterLedgerDB
    local oldHostDB = _G.MerchantMasterDB
    local oldCharKey = host.app.charKey
    local oldTime = _G.time
    local oldInboxNum = _G.GetInboxNumItems
    local oldInboxHeader = _G.GetInboxHeaderInfo
    local oldInboxInvoice = _G.GetInboxInvoiceInfo
    local oldInboxItem = _G.GetInboxItem
    local oldInboxLink = _G.GetInboxItemLink
    local oldAttachMax = _G.ATTACHMENTS_MAX_RECEIVE
    local oldRetrieving = _G.RETRIEVING_DATA
    local oldMoney = _G.GetMoney

    local clock = 1794650000
    _G.time = function() return clock end
    local cash = 100000
    _G.GetMoney = function() return cash end
    _G.MerchantMasterLedgerDB = { schema = 1, stats = { chars = {} } }
    _G.MerchantMasterDB = {
        chars = { ["Normal-Horde-Forever-The Endboss"] = { name = "The Endboss", economy = "Normal-Horde" } },
        itemIDs = { ["Item 2462"] = 2462 },
    }
    host.app.charKey = "Normal-Horde-Forever-The Endboss"
    ns.Store.Init()
    ns.Capture._testReady = true
    _G.ATTACHMENTS_MAX_RECEIVE = 16
    _G.RETRIEVING_DATA = "Retrieving data"

    local char, econ = ns.Store.CurrentCharAndEcon()
    ns.Store.PostLot(char, econ, 8153, 5, 100, 15, clock - 3600, "Wildvine", 9001)
    ns.Store.PostLot(char, econ, 8155, 2, 100, 10, clock - 3600, "Cancelled Token", 9002)

    local inbox = {
        {
            subject = "Auction expired: Wildvine",
            money = 0, cod = 0, hasItem = 1,
            slots = { [1] = { name = "Wildvine", id = 8153, tex = 134410, count = 5, quality = 1, canUse = true } },
        },
    }
    _G.GetInboxNumItems = function() return #inbox, #inbox end
    _G.GetInboxHeaderInfo = function(idx)
        local m = inbox[idx]
        if not m then return nil end
        return nil, nil, "Auction House", m.subject, m.money, m.cod, 30, m.hasItem, false, false
    end
    _G.GetInboxInvoiceInfo = function(idx)
        local m = inbox[idx]
        if m and m.invoice then
            return m.invoice, m.invName, m.buyer or "BuyerA", m.gross or 600, m.gross or 600, m.deposit or 10, m.fee or 30, 0, 0, 0, m.qty or 5, true
        end
        return nil
    end
    _G.GetInboxItem = function(idx, slot)
        local m = inbox[idx]
        local a = m and m.slots and m.slots[slot]
        if not a then return nil end
        return a.name, a.id, a.tex, a.count, a.quality or 1, a.canUse == true, false
    end
    _G.GetInboxItemLink = function(idx, slot)
        local m = inbox[idx]
        local a = m and m.slots and m.slots[slot]
        if not a then return nil end
        return "|cffffffff|Hitem:" .. tostring(a.id) .. "::::::::60:::::|h[" .. tostring(a.name) .. "]|h|r"
    end

    local function countLedgerType(kind)
        local n = 0
        ns.Store.IterDays(nil, nil, function(_, dayRows)
            for _, r in ipairs(dayRows) do
                if r.type == kind then n = n + 1 end
            end
        end)
        return n
    end

    -- 1. Consumed AH_EXPIRE transiently reporting subject="Retrieving data" keeps consumed identity across restore
    ns.Capture.OnEvent(nil, "MAIL_SHOW")
    ns.Capture.OnEvent(nil, "MAIL_INBOX_UPDATE")
    ns.Capture._preTakeMail(1)
    eq(countLedgerType("AH_EXPIRE"), 1, "Initial AH_EXPIRE recorded once")

    inbox[1].subject = "Retrieving data"
    ns.Capture.OnEvent(nil, "MAIL_INBOX_UPDATE")
    local snapDuringPending = ns.Capture.ScanMailboxSnapshot(true)
    check(snapDuringPending ~= nil and snapDuringPending.items[8153] == 5,
        "Transient Retrieving data on consumed AH_EXPIRE still reports live item ownership")
    ns.Capture._preTakeMail(1)
    eq(countLedgerType("AH_EXPIRE"), 1, "Transient Retrieving data does not record extra AH_EXPIRE")

    local seenActive = 0
    for _, entry in pairs(ns.Store.db.seenMail or {}) do
        if type(entry) == "table" and not entry.gone then seenActive = seenActive + 1 end
    end
    check(seenActive == 1, "seenMail entry is not retired while subjectPending is active")

    inbox[1].subject = "Auction expired: Wildvine"
    ns.Capture.OnEvent(nil, "MAIL_INBOX_UPDATE")
    ns.Capture._preTakeMail(1)
    ns.Capture.OnEvent(nil, "CLOSE_INBOX_ITEM", 1)
    eq(countLedgerType("AH_EXPIRE"), 1,
        "Restored Auction expired subject preserves consumed state and does NOT duplicate AH_EXPIRE")

    -- 2. Non-COD item mail with subject="Retrieving data" and item names containing "expir"/"cancel" never false-log
    inbox = {
        {
            subject = "Retrieving data",
            money = 0, cod = 0, hasItem = 1,
            slots = { [1] = { name = "Expired Scroll", id = 8154, tex = 134939, count = 3, quality = 1, canUse = true } },
        },
        {
            subject = "Retrieving data",
            money = 0, cod = 0, hasItem = 1,
            slots = { [1] = { name = "Cancelled Token", id = 8155, tex = 134940, count = 2, quality = 1, canUse = true } },
        },
    }
    ns.Capture.OnEvent(nil, "MAIL_INBOX_UPDATE")
    local snapNames = ns.Capture.ScanMailboxSnapshot(true)
    check(snapNames ~= nil and snapNames.items[8154] == 3 and snapNames.items[8155] == 2,
        "ScanMailboxSnapshot captures Expired Scroll and Cancelled Token quantities under Retrieving data")
    ns.Capture._preTakeMail(1)
    ns.Capture.OnEvent(nil, "CLOSE_INBOX_ITEM", 1)
    ns.Capture._preTakeMail(2)
    ns.Capture.OnEvent(nil, "CLOSE_INBOX_ITEM", 2)
    eq(countLedgerType("AH_EXPIRE"), 1, "Expired Scroll under subjectPending never false-logs AH_EXPIRE")
    eq(countLedgerType("AH_CANCEL"), 0, "Cancelled Token under subjectPending never false-logs AH_CANCEL")

    -- 3. AH_SELL #1 looted & removed while Mail #18 (subject="Retrieving data", 16x20 Wildvine) shifts into slot 1 -> identical AH_SELL #2 records cleanly
    local wildvine16 = {}
    for s = 1, 16 do
        wildvine16[s] = { name = "Wildvine", id = 8153, tex = 134410, count = 20, quality = 1, canUse = true }
    end
    inbox = {
        {
            subject = "Auction successful: Item 2462 (5)",
            money = 580, cod = 0, hasItem = 0,
            invoice = "seller", invName = "Item 2462", buyer = "BuyerA", gross = 600, deposit = 10, fee = 30, qty = 5,
        },
        {
            subject = "Retrieving data",
            money = 0, cod = 0, hasItem = 16,
            slots = wildvine16,
        },
    }
    ns.Capture.OnEvent(nil, "MAIL_SHOW")
    ns.Capture.OnEvent(nil, "MAIL_INBOX_UPDATE")
    ns.Capture._preTakeMail(1)
    inbox[1].money = 0
    cash = cash + 580
    ns.Capture.OnEvent(nil, "PLAYER_MONEY")
    eq(countLedgerType("AH_SELL"), 1, "AH_SELL #1 recorded while Mail #18 Retrieving data sits in slot 2")

    -- Delete AH_SELL #1 so Mail #18 shifts into slot 1, then deliver identical AH_SELL #2 in slot 2
    table.remove(inbox, 1)
    ns.Capture.OnEvent(nil, "MAIL_INBOX_UPDATE")
    local snapShifted = ns.Capture.ScanMailboxSnapshot(true)
    check(snapShifted ~= nil and snapShifted.items[8153] == 320,
        "Mail #18 shifting into slot 1 retains full 320 Wildvine without inheriting deleted AH_SELL #1 cache")
    eq(countLedgerType("AH_EXPIRE"), 1, "Shifted Mail #18 does not trigger AH_EXPIRE")

    inbox[2] = {
        subject = "Auction successful: Item 2462 (5)",
        money = 580, cod = 0, hasItem = 0,
        invoice = "seller", invName = "Item 2462", buyer = "BuyerA", gross = 600, deposit = 10, fee = 30, qty = 5,
    }
    ns.Capture.OnEvent(nil, "MAIL_INBOX_UPDATE")
    ns.Capture._preTakeMail(2)
    inbox[2].money = 0
    cash = cash + 580
    ns.Capture.OnEvent(nil, "PLAYER_MONEY")
    eq(countLedgerType("AH_SELL"), 2,
        "Identical AH_SELL #2 records cleanly after AH_SELL #1 settled while Mail #18 Retrieving data remains in inbox")
    eq(countLedgerType("AH_EXPIRE"), 1, "AH_EXPIRE count remains 1 across AH_SELL turnover with Mail #18 present")

    _G.MerchantMasterLedgerDB = oldLedger
    _G.MerchantMasterDB = oldHostDB
    host.app.charKey = oldCharKey
    _G.time = oldTime
    _G.GetInboxNumItems = oldInboxNum
    _G.GetInboxHeaderInfo = oldInboxHeader
    _G.GetInboxInvoiceInfo = oldInboxInvoice
    _G.GetInboxItem = oldInboxItem
    _G.GetInboxItemLink = oldInboxLink
    _G.ATTACHMENTS_MAX_RECEIVE = oldAttachMax
    _G.RETRIEVING_DATA = oldRetrieving
    _G.GetMoney = oldMoney
    ns.Store.Init()
end

-- v3.4.1 Mail transit: ownAlt (presets/inventory/snaps/realm), gold-only internal mail,
-- ReceiveTransitMoney, inboxPlayerMoney retain/clamp/clear, SyncPortfolio gold guard,
-- ReturnInboxItem + MAIL_SUCCESS, stagedCompose >60s TTL & ATTACHMENTS_MAX_SEND clamp.
do
    local oldLedger = _G.MerchantMasterLedgerDB
    local oldHostDB = _G.MerchantMasterDB
    local oldCharKey = host.app.charKey
    local oldAppChar = host.app.char
    local oldUI = ns.UI
    local oldMailHelper = host.MailHelper
    local oldTime = _G.time
    local oldMoney = _G.GetMoney
    local oldRealm = _G.GetRealmName
    local oldAttachSend = _G.ATTACHMENTS_MAX_SEND
    local oldGetSendMoney = _G.GetSendMailMoney
    local oldGetSendCOD = _G.GetSendMailCOD
    local oldGetSendPrice = _G.GetSendMailPrice
    local oldGetSendItem = _G.GetSendMailItem
    local oldGetSendLink = _G.GetSendMailItemLink
    local oldSendMail = _G.SendMail
    local oldInboxNum = _G.GetInboxNumItems
    local oldInboxHeader = _G.GetInboxHeaderInfo
    local oldInboxInvoice = _G.GetInboxInvoiceInfo
    local oldInboxItem = _G.GetInboxItem
    local oldInboxLink = _G.GetInboxItemLink
    local oldReturnInbox = _G.ReturnInboxItem

    local clock = 1795000000
    _G.time = function() return clock end
    local mockRealm = ""
    _G.GetRealmName = function() return mockRealm end
    local cash = 100000
    _G.GetMoney = function() return cash end

    local charOrin = "Normal-Horde-Forever-Orin Vale"
    local charAldric = "Normal-Horde-Forever-Aldric Stone"
    local charMira = "Normal-Horde-Forever-Mira Frost"
    _G.MerchantMasterLedgerDB = { schema = 1, stats = { chars = {} } }
    _G.MerchantMasterDB = {
        chars = {
            [charOrin] = { name = "Orin Vale", economy = "Normal-Horde", bags = { ["Wildvine"] = 10 } },
            ["Normal-Horde-Forever-Player"] = { name = "Orin Vale", economy = "Normal-Horde" },
        },
        mailPresets = {
            byEcon = {
                ["Normal-Horde"] = {
                    bank = "Mira Frost",
                    professions = { alchemy = "Aldric Stone" },
                },
                ["PvP-Alliance"] = {
                    bank = "Cross Econ Alt",
                },
            },
        },
    }
    ns.Store.Init()
    host.app.charKey = charOrin
    host.app.char = nil
    local uiRefreshCount = 0
    ns.UI = { ScheduleRefresh = function() uiRefreshCount = uiRefreshCount + 1 end }
    host.MailHelper = nil

    -- 1. ownAlt recognizes inventory-only, snaps-only, mailPresets (Forever & realm), skips placeholder
    ns.Store.db.inventory = {
        [charAldric] = { econ = "Normal-Horde", bags = {}, updatedAt = clock },
    }
    ns.Store.db.snaps[charOrin] = { [ns.Store.DayKey(clock)] = { gold = 100000, items = 0, listed = 0, econ = "Normal-Horde" } }

    local sendMoney, sendCOD, sendPrice, sendSlots = 0, 0, 30, {}
    _G.GetSendMailMoney = function() return sendMoney end
    _G.GetSendMailCOD = function() return sendCOD end
    _G.GetSendMailPrice = function() return sendPrice end
    _G.GetSendMailItem = function(slot)
        local s = sendSlots[slot]
        if not s then return nil end
        return s.name, s.id, 134400, s.qty
    end
    _G.GetSendMailItemLink = function(slot)
        local s = sendSlots[slot]
        if not s then return nil end
        return "|Hitem:" .. tostring(s.id) .. "|h[" .. s.name .. "]|h"
    end
    _G.SendMail = function()
        sendMoney, sendCOD, sendPrice, sendSlots = 0, 0, 0, {}
    end
    _G.ReturnInboxItem = function() end
    ns.Capture.InstallHooks()

    -- 1a. Gold-only internal alt mail to inventory-only alt with outer spaces
    sendMoney, sendCOD, sendPrice, sendSlots = 50000, 0, 30, {}
    ns.Capture._SnapshotCompose()
    _G.SendMail("  Aldric Stone  ")
    ns.Capture.OnEvent(nil, "MAIL_SEND_SUCCESS")
    local transitList = ns.Store.db.inTransitMail or {}
    eq(#transitList, 1, "gold-only internal alt mail recorded in inTransitMail")
    eq(transitList[1].toChar, charAldric, "ownAlt matched inventory-only Aldric Stone with outer spaces")
    eq(transitList[1].money, 50000, "gold-only internal mail stores 50000c money")
    check(next(transitList[1].items or {}) == nil, "gold-only internal mail has empty items map")
    check(uiRefreshCount >= 1, "completeSendMail triggers ns.UI.ScheduleRefresh")

    -- 1b. Preset-only alt Mira Frost (Forever empty realm -> extracted 'Forever' from current char)
    sendMoney, sendCOD, sendPrice, sendSlots = 12000, 0, 30, {}
    ns.Capture._SnapshotCompose()
    _G.SendMail("Mira Frost")
    ns.Capture.OnEvent(nil, "MAIL_SEND_SUCCESS")
    eq(#transitList, 2, "preset-only alt Mira Frost recognized as internal alt")
    eq(transitList[2].toChar, charMira, "preset-only alt canonical key uses Forever realm when GetRealmName is empty")

    -- 1c. Preset-only alt with live realm suffix normalization (Stormrage)
    mockRealm = "Stormrage"
    sendMoney, sendCOD, sendPrice, sendSlots = 5000, 0, 30, {}
    ns.Capture._SnapshotCompose()
    _G.SendMail("Mira Frost-Stormrage")
    ns.Capture.OnEvent(nil, "MAIL_SEND_SUCCESS")
    eq(#transitList, 3, "same-realm suffix normalized against live GetRealmName")
    eq(transitList[3].toChar, "Normal-Horde-Stormrage-Mira Frost", "preset-only key uses live non-empty GetRealmName")

    -- 1d. Cross-economy preset is NOT recognized as own alt in Normal-Horde
    mockRealm = ""
    sendMoney, sendCOD, sendPrice, sendSlots = 4000, 0, 30, {}
    ns.Capture._SnapshotCompose()
    _G.SendMail("Cross Econ Alt")
    ns.Capture.OnEvent(nil, "MAIL_SEND_SUCCESS")
    eq(#transitList, 3, "cross-economy preset is not treated as internal alt")

    -- 1e. Snaps-only alt skips Normal-Horde-Forever-Player placeholder when real match exists
    host.app.charKey = charAldric
    _G.MerchantMasterDB.chars[charOrin] = nil -- Orin Vale now only in snaps + placeholder in chars
    sendMoney, sendCOD, sendPrice, sendSlots = 7000, 0, 30, {}
    ns.Capture._SnapshotCompose()
    _G.SendMail("Orin Vale")
    ns.Capture.OnEvent(nil, "MAIL_SEND_SUCCESS")
    eq(#transitList, 4, "snaps-only Orin Vale recognized as internal alt")
    eq(transitList[4].toChar, charOrin, "ownAlt skips Normal-Horde-Forever-Player when real snaps match exists")

    -- 2. stagedCompose >60s TTL (up to 1800s) & ATTACHMENTS_MAX_SEND <= 0 clamp
    host.app.charKey = charOrin
    _G.ATTACHMENTS_MAX_SEND = 0
    sendMoney, sendCOD, sendPrice = 25000, 0, 30
    sendSlots = { [1] = { name = "Wildvine", id = 8153, qty = 4 } }
    ns.Capture._SnapshotCompose()
    -- Simulate 15 minutes passing and compose UI clearing live getters before SendMail post-hook
    clock = clock + 900
    sendMoney, sendCOD, sendPrice, sendSlots = 0, 0, 0, {}
    _G.SendMail("Aldric Stone")
    ns.Capture.OnEvent(nil, "MAIL_SEND_SUCCESS")
    eq(#transitList, 5, "stagedCompose survives 900s (>60s) and ATTACHMENTS_MAX_SEND<=0 clamps to 12")
    eq(transitList[5].money, 25000, "stagedCompose retains 25000c after 900s")
    eq(transitList[5].items[8153], 4, "stagedCompose retains 4x Wildvine after 900s with ATTACHMENTS_MAX_SEND=0")

    -- Beyond 1800s TTL, stale stagedCompose is expired and ignored
    sendMoney, sendCOD, sendPrice = 15000, 0, 30
    sendSlots = { [1] = { name = "Wildvine", id = 8153, qty = 2 } }
    ns.Capture._SnapshotCompose()
    clock = clock + 1801
    sendMoney, sendCOD, sendPrice, sendSlots = 0, 0, 0, {}
    _G.SendMail("Aldric Stone")
    ns.Capture.OnEvent(nil, "MAIL_SEND_SUCCESS")
    eq(#transitList, 5, "stagedCompose older than 1800s is not reused")
    _G.ATTACHMENTS_MAX_SEND = oldAttachSend

    -- 3. Inventory.ReceiveTransitMoney: prefers matching fromChar, oldest first, preserves entries with items
    ns.Store.db.inTransitMail = {}
    local verBefore = inv.version
    inv.RecordInTransitMail(charAldric, {}, 10000, clock, charMira, "Normal-Horde")
    inv.RecordInTransitMail(charAldric, { { itemID = 8153, qty = 2 } }, 15000, clock + 10, charOrin, "Normal-Horde")
    inv.RecordInTransitMail(charAldric, {}, 20000, clock + 20, charOrin, "Normal-Horde")
    local settled1 = inv.ReceiveTransitMoney(charAldric, 15000, charOrin)
    eq(settled1, 15000, "ReceiveTransitMoney settles 15000c from matching sender first")
    check(inv.version > verBefore, "ReceiveTransitMoney bumps Inventory.version")
    eq(#ns.Store.db.inTransitMail, 3, "entry with remaining items stays when its gold hits 0")
    eq(ns.Store.db.inTransitMail[1].money, 10000, "other sender Mira Frost gold untouched")
    eq(ns.Store.db.inTransitMail[2].money, 0, "matching oldest Orin Vale entry gold drained to 0")
    eq(ns.Store.db.inTransitMail[2].items[8153], 2, "matching Orin Vale entry keeps its 2x Wildvine")
    eq(ns.Store.db.inTransitMail[3].money, 20000, "newer Orin Vale entry untouched")

    -- Partial item arrival clearing last item keeps entry when money > 0, removes when money <= 0
    inv.RecordInTransitMail(charAldric, { { itemID = 2447, qty = 3 } }, 9000, clock + 30, charOrin, "Normal-Horde")
    inv.ReceiveTransitMail(charAldric, { [2447] = 3, [8153] = 2 })
    local found2447Gold, found8153 = false, false
    for _, e in ipairs(ns.Store.db.inTransitMail) do
        if e.money == 9000 then found2447Gold = true end
        if e.items and e.items[8153] then found8153 = true end
    end
    check(found2447Gold and not found8153, "partial item clear keeps entry with money>0 and removes entry with money==0")

    -- confirmIncomingMail settles transit gold when Aldric loots mail from Orin Vale
    host.app.charKey = charAldric
    _G.GetInboxNumItems = function() return 1, 1 end
    _G.GetInboxHeaderInfo = function() return nil, nil, "Orin Vale", "Gold send", 20000, 0, 30, 0, false, false end
    _G.GetInboxInvoiceInfo = function() return nil end
    _G.GetInboxItem = function() return nil end
    _G.GetInboxItemLink = function() return nil end
    cash = 50000
    ns.Capture._preTakeMail(1)
    cash = 70000
    ns.Capture.OnEvent(nil, "PLAYER_MONEY")
    local orin20kStillThere = false
    for _, e in ipairs(ns.Store.db.inTransitMail) do
        if e.fromChar == charOrin and e.money == 20000 then orin20kStillThere = true end
    end
    check(not orin20kStillThere, "confirmIncomingMail calls ReceiveTransitMoney and removes settled gold-only entry")

    -- 4. ReceiveTransitMail with inboxPlayerMoney: retains, clamps oldest-first, clears at 0, preserves <1h AH
    ns.Store.db.inTransitMail = {}
    inv.RecordInTransitMail(charAldric, { { itemID = 8153, qty = 3 } }, 30000, clock, charOrin, "Normal-Horde")
    inv.RecordInTransitMail(charAldric, {}, 40000, clock + 10, charMira, "Normal-Horde")
    inv.RecordInTransitMail(charAldric, { { itemID = 2447, qty = 5 } }, 0, clock + 5, "Auction House", "Normal-Horde")
    inv.ReceiveTransitMail(charAldric, {}, { fullScan = true, snapshotAt = clock + 20, inboxPlayerMoney = 50000 })
    eq(#ns.Store.db.inTransitMail, 3, "inboxPlayerMoney=50000 retains both gold entries plus <1h AH")
    check(next(ns.Store.db.inTransitMail[1].items or {}) == nil, "fullScan clears arrived items from non-AH entry")
    eq(ns.Store.db.inTransitMail[1].money, 10000, "oldest non-AH gold entry clamped from 30000c to 10000c")
    eq(ns.Store.db.inTransitMail[2].money, 40000, "newer non-AH gold entry preserved at 40000c")
    eq(ns.Store.db.inTransitMail[3].fromChar, "Auction House", "<1h AH entry preserved")

    -- SyncPortfolio does NOT strip non-expired unlooted alt gold even when mailAt > sentAt
    ns.Store.db.inventory[charAldric] = { econ = "Normal-Horde", bags = {}, mail = { [2447] = 5 }, mailAt = clock + 25, updatedAt = clock + 25 }
    inv.SyncPortfolio({ char = charAldric, econ = "Normal-Horde", now = clock + 30 })
    eq(#ns.Store.db.inTransitMail, 3, "SyncPortfolio preserves unlooted alt gold entries when tr.money > 0")
    eq(ns.Store.db.inTransitMail[1].money, 10000, "SyncPortfolio preserves 10000c alt gold entry")
    eq(ns.Store.db.inTransitMail[2].money, 40000, "SyncPortfolio preserves 40000c alt gold entry")

    -- Full scan with inboxPlayerMoney=0 drops surviving non-AH gold entries cleanly
    inv.ReceiveTransitMail(charAldric, {}, { fullScan = true, snapshotAt = clock + 40, inboxPlayerMoney = 0 })
    eq(#ns.Store.db.inTransitMail, 1, "inboxPlayerMoney=0 clears all non-AH gold entries while keeping <1h AH")
    eq(ns.Store.db.inTransitMail[1].fromChar, "Auction House", "only <1h AH remains after inboxPlayerMoney=0")

    -- 5. ReturnInboxItem + MAIL_SUCCESS (and MAIL_FAILED clear + COD ignore)
    ns.Store.db.inTransitMail = {}
    host.app.charKey = charAldric
    local inboxMock = {
        [1] = { sender = "Orin Vale", subject = "Returnable", money = 12000, cod = 0, hasItem = 1, itemID = 8153, itemName = "Wildvine", qty = 5 },
        [2] = { sender = "Orin Vale", subject = "COD Mail", money = 0, cod = 500, hasItem = 1, itemID = 8153, itemName = "Wildvine", qty = 2 },
    }
    _G.GetInboxNumItems = function() return #inboxMock, #inboxMock end
    _G.GetInboxHeaderInfo = function(idx)
        local m = inboxMock[idx]
        if not m then return nil end
        return nil, nil, m.sender, m.subject, m.money, m.cod, 30, m.hasItem, false, false
    end
    _G.GetInboxInvoiceInfo = function() return nil end
    _G.GetInboxItem = function(idx, slot)
        local m = inboxMock[idx]
        if not m or slot ~= 1 then return nil end
        return m.itemName, m.itemID, 134400, m.qty, 1, true
    end
    _G.GetInboxItemLink = function(idx, slot)
        local m = inboxMock[idx]
        if not m or slot ~= 1 then return nil end
        return "|Hitem:" .. tostring(m.itemID) .. "|h[" .. m.itemName .. "]|h"
    end
    local snapRet = ns.Capture.ScanMailboxSnapshot(true)
    eq(snapRet and snapRet.inboxPlayerMoney, 12000, "ScanMailboxSnapshot computes inboxPlayerMoney=12000 excluding COD")

    _G.ReturnInboxItem(1)
    ns.Capture.OnEvent(nil, "MAIL_FAILED")
    ns.Capture.OnEvent(nil, "MAIL_SUCCESS")
    eq(#ns.Store.db.inTransitMail, 0, "MAIL_FAILED clears pendingReturnMail so subsequent MAIL_SUCCESS records nothing")

    _G.ReturnInboxItem(1)
    ns.Capture.OnEvent(nil, "MAIL_SUCCESS")
    eq(#ns.Store.db.inTransitMail, 1, "ReturnInboxItem + MAIL_SUCCESS records returned alt mail in inTransitMail")
    eq(ns.Store.db.inTransitMail[1].toChar, charOrin, "returned mail addressed back to Orin Vale")
    eq(ns.Store.db.inTransitMail[1].fromChar, charAldric, "returned mail fromChar is Aldric Stone")
    eq(ns.Store.db.inTransitMail[1].money, 12000, "returned mail preserves 12000c gold")
    eq(ns.Store.db.inTransitMail[1].items[8153], 5, "returned mail preserves 5x Wildvine")

    _G.ReturnInboxItem(2)
    ns.Capture.OnEvent(nil, "MAIL_SUCCESS")
    eq(#ns.Store.db.inTransitMail, 1, "COD mail return does not record internal transit")

    -- 5b. Review #387 fixes: ReturnInboxItem settles incoming transit & inv.mail; live Forever empty-realm ''
    --     preset key + non-fullScan ReceiveTransitMail alias + pairForIncoming alias + AH_OUTBID/invType==''
    do
        -- ReturnInboxItem settles incoming A->B transit money and decrements inv[B].mail before recording B->A
        ns.Store.db.inTransitMail = {}
        host.app.charKey = charAldric
        inv.RecordInTransitMail(charAldric, {}, 12000, clock - 5, charOrin, "Normal-Horde")
        ns.Store.db.inventory[charAldric] = { econ = "Normal-Horde", bags = {}, mail = { [8153] = 5 }, mailAt = clock, updatedAt = clock }
        _G.ReturnInboxItem(1)
        ns.Capture.OnEvent(nil, "MAIL_SUCCESS")
        eq(#ns.Store.db.inTransitMail, 1, "ReturnInboxItem settles incoming A->B gold and leaves only B->A return entry")
        eq(ns.Store.db.inTransitMail[1].toChar, charOrin, "surviving entry is B->A addressed to Orin Vale")
        eq(ns.Store.db.inTransitMail[1].money, 12000, "surviving B->A entry carries 12000c")
        eq((ns.Store.db.inventory[charAldric].mail or {})[8153], nil, "ReturnInboxItem decrements returned Wildvine from inv[B].mail")

        -- Live Forever empty-realm '' preset key & non-fullScan alias ReceiveTransitMail & pairForIncoming alias
        ns.Store.db.inTransitMail = {}
        mockRealm = ""
        local emptyOrin = "Normal-Horde--Orin Vale"
        local emptyMira = "Normal-Horde--Mira Frost"
        host.app.charKey = emptyOrin
        sendMoney, sendCOD, sendPrice, sendSlots = 9000, 0, 30, {}
        ns.Capture._SnapshotCompose()
        _G.SendMail("Mira Frost")
        ns.Capture.OnEvent(nil, "MAIL_SEND_SUCCESS")
        eq(#ns.Store.db.inTransitMail, 1, "live Forever empty-realm sender sends preset-only mail")
        eq(ns.Store.db.inTransitMail[1].toChar, emptyMira, "live Forever preset fallback preserves empty realm '' -> Normal-Horde--Mira Frost")

        -- Non-fullScan ReceiveTransitMail resolves alias keys unconditionally
        ns.Store.db.inTransitMail = {}
        inv.RecordInTransitMail(charMira, { { itemID = 2447, qty = 2 } }, 0, clock, emptyOrin, "Normal-Horde")
        local partialRemoved = inv.ReceiveTransitMail(emptyMira, { [2447] = 1 })
        eq(partialRemoved, 1, "non-fullScan ReceiveTransitMail resolves Normal-Horde-Forever-Mira Frost for Normal-Horde--Mira Frost")
        eq(ns.Store.db.inTransitMail[1].items[2447], 1, "non-fullScan ReceiveTransitMail leaves 1 remaining item")

        -- Inventory.GetAllItems({ char = emptyMira }) includes alias transit
        local miraItems = inv.GetAllItems({ char = emptyMira, econ = "Normal-Horde" })
        local foundMira2447 = false
        for _, it in ipairs(miraItems) do
            if it.itemID == 2447 and it.inTransit == 1 then foundMira2447 = true end
        end
        check(foundMira2447, "Inventory.GetAllItems({ char = emptyMira }) includes alias inTransit item")

        -- pairForIncoming matches same-econ empty-realm vs Forever alias pair
        ns.Store.db.stats.transferPairs = {
            { fromChar = charOrin, toChar = charMira, amount = 8500, at = clock, pairKey = "pair-alias-8500" },
        }
        host.app.charKey = emptyMira
        _G.MerchantMasterDB.chars[emptyOrin] = { name = "Orin Vale", economy = "Normal-Horde" }
        _G.GetInboxNumItems = function() return 1, 1 end
        _G.GetInboxHeaderInfo = function() return nil, nil, "Orin Vale", "Alias gold", 8500, 0, 30, 0, false, false end
        _G.GetInboxInvoiceInfo = function() return nil end
        _G.GetInboxItem = function() return nil end
        _G.GetInboxItemLink = function() return nil end
        cash = 10000
        ns.Capture._preTakeMail(1)
        cash = 18500
        ns.Capture.OnEvent(nil, "PLAYER_MONEY")
        local matchedAliasPair = false
        for _, row in ipairs((ns.Store.db.days[ns.Store.DayKey(clock)] or {}).r or {}) do
            if row.type == "MONEY_TRANSFER" and row.total == 8500 and row.extra and row.extra.pairKey == "pair-alias-8500" then
                matchedAliasPair = true
            end
        end
        check(matchedAliasPair, "pairForIncoming matches same-econ empty-realm vs Forever alias key")

        -- ScanMailboxSnapshot inboxPlayerMoney excludes AH_OUTBID and sold-subject invType=='' while counting player mail with invType==''
        local inboxHard = {
            [1] = { sender = "Auction House", subject = "Outbid on Wildvine", money = 7000, cod = 0, hasItem = 0, invType = nil },
            [2] = { sender = "Auction House", subject = "Auction successful: Wildvine (5)", money = 4000, cod = 0, hasItem = 0, invType = "" },
            [3] = { sender = "Orin Vale", subject = "Empty invType alt gold", money = 6000, cod = 0, hasItem = 0, invType = "" },
        }
        _G.GetInboxNumItems = function() return #inboxHard, #inboxHard end
        _G.GetInboxHeaderInfo = function(idx)
            local m = inboxHard[idx]
            if not m then return nil end
            return nil, nil, m.sender, m.subject, m.money, m.cod, 30, m.hasItem, false, false
        end
        _G.GetInboxInvoiceInfo = function(idx)
            local m = inboxHard[idx]
            return m and m.invType or nil
        end
        _G.GetInboxItem = function() return nil end
        _G.GetInboxItemLink = function() return nil end
        local snapHard = ns.Capture.ScanMailboxSnapshot(true)
        eq(snapHard and snapHard.inboxPlayerMoney, 6000, "ScanMailboxSnapshot excludes AH_OUTBID and sold-subject while counting player mail with invType==''")
    end

    -- 6. MailHelper SendMailGuard calls Capture._SnapshotCompose() before origOnClick and OnAccept
    do
        local oldBtn = _G.SendMailMailButton
        local oldEdit = _G.SendMailNameEditBox
        local oldDialogs = _G.StaticPopupDialogs
        local oldShowPopup = _G.StaticPopup_Show
        local oldHidePopup = _G.StaticPopup_Hide
        local mhOrder = {}
        local mhHost = {
            Analytics = {
                Capture = {
                    _SnapshotCompose = function() mhOrder[#mhOrder + 1] = "snapshot" end,
                },
            },
            DetectActiveEconomy = function() return "Normal-Horde" end,
        }
        assert(loadfile((((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./") .. "../MailHelper.lua")))("MerchantMaster", mhHost)
        local btnScripts = {
            OnClick = function() mhOrder[#mhOrder + 1] = "origSend" end,
        }
        _G.SendMailMailButton = {
            GetScript = function(_, ev) return btnScripts[ev] end,
            SetScript = function(_, ev, fn) btnScripts[ev] = fn end,
        }
        local recipientText = "Mira Frost"
        _G.SendMailNameEditBox = { GetText = function() return recipientText end }
        _G.StaticPopupDialogs = {}
        local shownPopup
        _G.StaticPopup_Show = function(name) shownPopup = name end
        _G.StaticPopup_Hide = function() end
        sendSlots = { [1] = { name = "Wildvine", id = 8153, qty = 2 } }

        mhHost.MailHelper.InstallSendMailGuard()
        -- Saved recipient (Mira Frost in mailPresets): direct OnClick runs snapshot then origSend
        btnScripts.OnClick(_G.SendMailMailButton, "LeftButton")
        eq(#mhOrder, 2, "MailHelper direct OnClick invokes snapshot and origSend")
        eq(mhOrder[1], "snapshot", "MailHelper direct OnClick calls _SnapshotCompose BEFORE origOnClick")
        eq(mhOrder[2], "origSend", "MailHelper direct OnClick invokes origOnClick after _SnapshotCompose")

        -- Unsaved recipient: intercepts with popup, then OnAccept runs snapshot then origSend
        mhOrder = {}
        shownPopup = nil
        recipientText = "Stranger Name"
        btnScripts.OnClick(_G.SendMailMailButton, "LeftButton")
        eq(shownPopup, mhHost.MailHelper.UNSAVED_CONFIRM_POPUP, "MailHelper intercepts unsaved recipient with confirm popup")
        eq(#mhOrder, 0, "MailHelper does not send before popup confirmation")
        _G.StaticPopupDialogs[mhHost.MailHelper.UNSAVED_CONFIRM_POPUP].OnAccept()
        eq(#mhOrder, 2, "MailHelper OnAccept invokes snapshot and origSend")
        eq(mhOrder[1], "snapshot", "MailHelper OnAccept calls _SnapshotCompose BEFORE orig")
        eq(mhOrder[2], "origSend", "MailHelper OnAccept invokes orig after _SnapshotCompose")

        _G.SendMailMailButton = oldBtn
        _G.SendMailNameEditBox = oldEdit
        _G.StaticPopupDialogs = oldDialogs
        _G.StaticPopup_Show = oldShowPopup
        _G.StaticPopup_Hide = oldHidePopup
    end

    _G.MerchantMasterLedgerDB = oldLedger
    _G.MerchantMasterDB = oldHostDB
    host.app.charKey = oldCharKey
    host.app.char = oldAppChar
    ns.UI = oldUI
    host.MailHelper = oldMailHelper
    _G.time = oldTime
    _G.GetMoney = oldMoney
    _G.GetRealmName = oldRealm
    _G.ATTACHMENTS_MAX_SEND = oldAttachSend
    _G.GetSendMailMoney = oldGetSendMoney
    _G.GetSendMailCOD = oldGetSendCOD
    _G.GetSendMailPrice = oldGetSendPrice
    _G.GetSendMailItem = oldGetSendItem
    _G.GetSendMailItemLink = oldGetSendLink
    _G.SendMail = oldSendMail
    _G.GetInboxNumItems = oldInboxNum
    _G.GetInboxHeaderInfo = oldInboxHeader
    _G.GetInboxInvoiceInfo = oldInboxInvoice
    _G.GetInboxItem = oldInboxItem
    _G.GetInboxItemLink = oldInboxLink
    _G.ReturnInboxItem = oldReturnInbox
    ns.Store.Init()
end

---------------------------------------------------------------------------------------------------
-- Chunked <=7d Background Wealth History Backfill (Zero Future Leakage, Combat Deferral, Watermark)
---------------------------------------------------------------------------------------------------
do
    local oldLedger = _G.MerchantMasterLedgerDB
    local oldHostDB = _G.MerchantMasterDB
    local oldCharKey = host.app.charKey
    local oldDetect = host.DetectActiveEconomy
    local oldPricing = host.Pricing
    local oldBrief = host.DashboardBrief
    local oldModel = ns.Model
    local oldUI = ns.UI
    local oldTime = _G.time
    local oldMoney = _G.GetMoney
    local oldCombat = _G.InCombatLockdown
    local oldTimer = _G.C_Timer
    local oldMarket = host.GetItemMarketPrice
    local oldVendor = host.GetVendorSellPrice

    local function localEpoch(y, m, d, hr, mn)
        return os.time({ year = y, month = m, day = d, hour = hr, min = mn or 0, sec = 0 })
    end

    local ECON = "Normal-Horde"
    local CHAR = "Normal-Horde-Forever-Thrall Ironfist"
    local tNow = localEpoch(2026, 11, 15, 10, 30)
    local t05 = localEpoch(2026, 11, 15, 5, 0)
    local t06 = localEpoch(2026, 11, 15, 6, 0)
    local t0715 = localEpoch(2026, 11, 15, 7, 15)
    local t0830 = localEpoch(2026, 11, 15, 8, 30)
    local t09 = localEpoch(2026, 11, 15, 9, 0)
    local h05 = math.floor(t05 / 3600)
    local h06 = math.floor(t06 / 3600)
    local h09 = math.floor(t09 / 3600)
    local h10 = math.floor(tNow / 3600)

    local snapUpdatedAt = tNow - 300
    local histCalls = 0
    local briefInvalidated = 0
    local modelInvalidated = 0
    local livePrice5501 = 360000 -- 36g at 10:00 (doubled vs 18g, 3.6x vs 05:00's 10g!)
    local hist24Map = {
        [5501] = { [h05] = 100000, [h06] = 140000, [h09] = 180000, [h10] = livePrice5501 },
        [5502] = { [h05] = 150000, [h06] = 150000, [h09] = 150000, [h10] = 300000 },
    }
    local todayNum = ns.Store.DayKeyToDayNum(ns.Store.DayKey(tNow))
    local hist7dMap = {
        [5501] = { [todayNum - 1] = 90000, [todayNum - 3] = 80000, [todayNum - 7] = 70000 },
        [5502] = { [todayNum - 1] = 120000, [todayNum - 3] = 110000, [todayNum - 7] = 100000 },
    }

    _G.time = function() return tNow end
    _G.GetMoney = function() return 400000 end -- 40g current liquid gold at 10:30
    _G.MerchantMasterLedgerDB = {}
    _G.MerchantMasterDB = {
        chars = { [CHAR] = { name = "Thrall Ironfist", economy = ECON } },
        itemIDs = {},
        -- Future local snapshot at 09:00 for item 5503 (99g) MUST NEVER leak backward into 05:00!
        ahSnapshots = { [ECON] = { [5503] = { t09, 990000, 10 } } },
        -- Live current ahPrices MUST NEVER leak into past timestamps!
        ahPrices = { [ECON] = { [5501] = { price = livePrice5501 }, [5502] = { price = 300000 }, [5503] = { price = 990000 } } },
    }
    host.app.charKey = CHAR
    host.DetectActiveEconomy = function() return ECON end
    host.GetItemMarketPrice = function(id)
        if id == 5501 then return livePrice5501 end
        if id == 5502 then return 300000 end
        if id == 5503 then return 990000 end
        return 0
    end
    host.GetVendorSellPrice = function() return 0 end
    host.Pricing = {
        GetSnapshotMeta = function() return { updatedAt = snapUpdatedAt } end,
        GetItemSnapshotHist24 = function(id)
            local m = hist24Map[id]
            return m and { startHour = h10 - 23, prices = m, updatedAt = snapUpdatedAt } or nil
        end,
        GetItemSnapshotHist7d = function(id)
            local m = hist7dMap[id]
            return m and { startDay = todayNum - 6, prices = m, updatedAt = snapUpdatedAt } or nil
        end,
        GetItemHistoricalPriceAt = function(id, epochSec)
            histCalls = histCalls + 1
            local hr = math.floor(epochSec / 3600)
            local m24 = hist24Map[id]
            if m24 and m24[hr] then return m24[hr], "hist24" end
            local d = math.floor(epochSec / 86400)
            local m7 = hist7dMap[id]
            if m7 and m7[d] then return m7[d], "hist7d" end
            return nil, nil
        end,
    }
    host.DashboardBrief = {
        InvalidateCache = function() briefInvalidated = briefInvalidated + 1 end,
    }
    ns.Model = {
        GetIndexes = function() return { RECIPE_BY_SCROLL = {} } end,
        ItemName = function(id) return "Item " .. tostring(id) end,
        Invalidate = function() modelInvalidated = modelInvalidated + 1 end,
    }
    ns.UI = nil
    ns.Store.Init()
    briefInvalidated = 0
    modelInvalidated = 0

    -- Seed >7d daily snap (today-10) and existing <=7d live daily snap (today-2)
    local dkOld10 = ns.Store.DayNumToDayKey(todayNum - 10)
    local dkLive2 = ns.Store.DayNumToDayKey(todayNum - 2)
    ns.Store.db.snaps[CHAR] = {
        [dkOld10] = { gold = 123456, items = 654321, listed = 0, econ = ECON },
        [dkLive2] = { gold = 555000, items = 111000, listed = 0, econ = ECON },
    }
    -- Current inventory at 10:30: 15x 5501 (5 bought at 07:15 for -60g), 2x 5503 (basis 5g, unobserved at 05:00)
    ns.Store.db.inventory = ns.Store.db.inventory or {}
    ns.Store.db.inventory[CHAR] = {
        updatedAt = tNow,
        econ = ECON,
        bags = { [5501] = 15, [5503] = 2 },
        bank = {},
        mail = {},
        gear = {},
    }
    ns.Store.AddBasis(ECON, 5503, 2, 100000) -- 5g avg basis for item 5503
    -- Ledger between 05:00 and 10:30:
    -- 07:15 AH_BUY 5x 5501 for -60g; 08:30 AH_SELL 2x 5502 for +30g
    ns.Store.Append({ char = CHAR, econ = ECON, type = "AH_BUY", itemID = 5501, qty = 5, unit = 120000, total = -600000, time = t0715 })
    ns.Store.Append({ char = CHAR, econ = ECON, type = "AH_SELL", itemID = 5502, qty = 2, unit = 150000, total = 300000, cogs = 200000, time = t0830, extra = { gross = 315789, fee = 15789 } })

    -- (c1) Combat deferral: InCombatLockdown() == true defers cleanly without writing anything
    local inCombatNow = true
    _G.InCombatLockdown = function() return inCombatNow end
    local okDef, reasonDef = ns.Capture.ScheduleWealthHistoryBackfill({ immediate = true, now = tNow })
    eq(okDef, false, "ScheduleWealthHistoryBackfill defers while InCombatLockdown() is true")
    eq(reasonDef, "combat_deferred", "combat deferral returns combat_deferred reason")
    eq(histCalls, 0, "combat deferral executes zero historical pricing work during combat")
    eq(ns.Store.GetWealthBackfillWatermark(ECON), nil, "combat deferral does not advance watermark")

    -- (c2) PLAYER_REGEN_ENABLED resumes deferred backfill cleanly
    inCombatNow = false
    ns.Capture.OnEvent(nil, "PLAYER_REGEN_ENABLED")

    local dkToday = ns.Store.DayKey(tNow)
    local hk05 = ns.Store.IntradayPointKey(t05)
    local hk06 = ns.Store.IntradayPointKey(t06)
    local pt05 = ns.Store.db.intradaySnaps[dkToday] and ns.Store.db.intradaySnaps[dkToday].points[hk05]
    local pt06 = ns.Store.db.intradaySnaps[dkToday] and ns.Store.db.intradaySnaps[dkToday].points[hk06]
    check(pt05 and pt05.frozen == true and pt05.chars[CHAR], "05:00 intraday point backfilled and marked frozen=true")
    check(pt06 and pt06.frozen == true and pt06.chars[CHAR], "06:00 intraday point backfilled and marked frozen=true")

    -- (b) Exact 05:00 & 06:00 wealth reconstruction (zero future leakage AND zero live Store.Basis leakage!)
    -- At 05:00: gold = 40g - 30g (undo 08:30 sell) + 60g (undo 07:15 buy) = 70g (700,000c)
    --           items = 10x 5501 @ 10g (100g) + 2x 5503 @ 0c vendor (NOT future 09:00 99g and NOT live 5g Store.Basis!) = 100g (1,000,000c)
    --           listed = 2x 5502 @ 15g (30g, rewound from 08:30 AH_SELL) = 30g (300,000c)
    eq(pt05.chars[CHAR].gold, 700000, "05:00 liquid gold rewinds 07:15 buy (+60g) and 08:30 sell (-30g) to 70g")
    eq(pt05.chars[CHAR].items, 1000000, "05:00 items valued at 05:00 10g price with zero future 09:00/10:00 or live Store.Basis leakage")
    eq(pt05.chars[CHAR].listed, 300000, "05:00 listed AH inventory rewinds 08:30 AH_SELL at 05:00 15g price")
    -- At 06:00: item 5501 price moved 10g -> 14g (+40g wealth move at 06:00!)
    eq(pt06.chars[CHAR].items, 1400000, "06:00 historical price rise (10g -> 14g) moves 06:00 item wealth accurately to 140g")

    -- (a) <=7d daily snaps filled with frozen=true; existing live snap (today-2) and >7d snap (today-10) untouched!
    local dk1 = ns.Store.DayNumToDayKey(todayNum - 1)
    local dk7 = ns.Store.DayNumToDayKey(todayNum - 7)
    local dk8 = ns.Store.DayNumToDayKey(todayNum - 8)
    check(ns.Store.db.snaps[CHAR][dk1] and ns.Store.db.snaps[CHAR][dk1].frozen == true, "today-1 daily snap backfilled with frozen=true")
    check(ns.Store.db.snaps[CHAR][dk7] and ns.Store.db.snaps[CHAR][dk7].frozen == true, "today-7 daily snap backfilled with frozen=true")
    check(ns.Store.db.snaps[CHAR][dk8] == nil, "today-8 (>7d) daily snap is never created")
    eq(ns.Store.db.snaps[CHAR][dkLive2].gold, 555000, "existing live daily snap (today-2) never overwritten")
    check(ns.Store.db.snaps[CHAR][dkLive2].frozen == nil, "existing live daily snap keeps frozen=nil")
    eq(ns.Store.db.snaps[CHAR][dkOld10].gold, 123456, ">7d daily snap (today-10) gold never mutated")
    eq(ns.Store.db.snaps[CHAR][dkOld10].items, 654321, ">7d daily snap (today-10) items never mutated")
    eq(briefInvalidated, 1, "DashboardBrief.InvalidateCache called exactly once on completion")
    eq(modelInvalidated, 1, "Model.Invalidate called exactly once on completion")

    -- (c3) Watermark idempotent early-exit (<0.05 ms, zero pricing queries)
    local wm = ns.Store.GetWealthBackfillWatermark(ECON)
    check(wm and wm.snapAt == snapUpdatedAt and wm.coveredTo == h09 * 3600, "watermark persisted with snapAt and coveredTo=09:00")
    local callsBeforeRepeat = histCalls
    local okRepeat, reasonRepeat = ns.Capture.ScheduleWealthHistoryBackfill({ immediate = true, now = tNow + 120 })
    eq(okRepeat, false, "repeated backfill in same hour + same snapAt early-exits")
    eq(reasonRepeat, "up_to_date", "repeated backfill returns up_to_date")
    eq(histCalls, callsBeforeRepeat, "up_to_date early-exit makes zero historical price lookups")

    -- (c4) Time-sliced C_Timer.After scheduling (4.0s initial delay + 0.05s ticks, <=2 hourly or <=1 daily per tick)
    local timerQueue = {}
    _G.C_Timer = {
        After = function(delay, fn)
            timerQueue[#timerQueue + 1] = { delay = delay, fn = fn }
        end,
    }
    _G.MerchantMasterLedgerDB = {}
    ns.Store.Init()
    ns.Store.db.inventory = { [CHAR] = { updatedAt = tNow, econ = ECON, bags = { [5501] = 5 }, bank = {}, mail = {}, gear = {} } }
    local okSched, reasonSched = ns.Capture.ScheduleWealthHistoryBackfill({ now = tNow })
    eq(okSched, true, "non-immediate ScheduleWealthHistoryBackfill schedules delayed job")
    eq(reasonSched, "scheduled", "returns scheduled status")
    eq(#timerQueue, 1, "exactly one lazy startup timer queued")
    eq(timerQueue[1].delay, 4.0, "initial backfill delay is 4.0s safe spot")
    -- Run initial 4.0s callback -> executes tick 1 (<=2 hourly slots) and queues 0.05s continuation
    local initialFn = table.remove(timerQueue, 1).fn
    initialFn()
    local tick1Hourly = 0
    for _, dRec in pairs(ns.Store.db.intradaySnaps or {}) do
        for _ in pairs(dRec.points or {}) do tick1Hourly = tick1Hourly + 1 end
    end
    check(tick1Hourly >= 1 and tick1Hourly <= 2, "chunked tick 1 writes at most 2 hourly slots (got " .. tostring(tick1Hourly) .. ")")
    check(#timerQueue == 1 and timerQueue[1].delay == 0.05, "subsequent chunked ticks schedule at 0.05s")
    local ticks = 1
    while #timerQueue > 0 and ticks < 100 do
        local nextEntry = table.remove(timerQueue, 1)
        eq(nextEntry.delay, 0.05, "every continuation tick uses 0.05s interval")
        local hBefore, dBefore = 0, 0
        for _, dRec in pairs(ns.Store.db.intradaySnaps or {}) do for _ in pairs(dRec.points or {}) do hBefore = hBefore + 1 end end
        for _ in pairs(ns.Store.db.snaps[CHAR] or {}) do dBefore = dBefore + 1 end
        nextEntry.fn()
        local hAfter, dAfter = 0, 0
        for _, dRec in pairs(ns.Store.db.intradaySnaps or {}) do for _ in pairs(dRec.points or {}) do hAfter = hAfter + 1 end end
        for _ in pairs(ns.Store.db.snaps[CHAR] or {}) do dAfter = dAfter + 1 end
        local dh, dd = hAfter - hBefore, dAfter - dBefore
        check((dh <= 2 and dd == 0) or (dd <= 1 and dh == 0),
            "tick budget enforces <=2 hourly or <=1 daily slot per tick (dh=" .. tostring(dh) .. ", dd=" .. tostring(dd) .. ")")
        ticks = ticks + 1
    end
    check(ns.Store.GetWealthBackfillWatermark(ECON) ~= nil, "chunked backfill completes and writes watermark")

    -- (c5) Snapshot ingest listener schedules lazy 4.0s backfill (never synchronous)
    local oldReg = host.RegisterPriceChangeListener
    local registeredListener = nil
    host.RegisterPriceChangeListener = function(fn) registeredListener = fn end
    ns.Capture._wealthBackfillState.listenerRegistered = false
    timerQueue = {}
    _G.MerchantMasterLedgerDB = {}
    ns.Store.Init()
    ns.Store.db.inventory = { [CHAR] = { updatedAt = tNow, econ = ECON, bags = { [5501] = 5 }, bank = {}, mail = {}, gear = {} } }
    ns.Capture.loggedIn = false
    ns.Capture.OnEvent(nil, "PLAYER_LOGIN")
    check(type(registeredListener) == "function", "PLAYER_LOGIN registers snapshot price-change backfill listener")
    -- PLAYER_LOGIN scheduled delayed maintenance (3s) + lazy backfill (4.0s), never ran backfill synchronously!
    eq(ns.Store.GetWealthBackfillWatermark(ECON), nil, "PLAYER_LOGIN never runs backfill synchronously")
    local sawLoginBackfill4s = false
    for _, tEntry in ipairs(timerQueue) do
        if tEntry.delay == 4.0 then sawLoginBackfill4s = true end
    end
    check(sawLoginBackfill4s, "PLAYER_LOGIN schedules lazy 4.0s backfill timer")
    timerQueue = {}
    ns.Capture._wealthBackfillState.scheduled = false
    ns.Capture._wealthBackfillState.scheduledKey = nil
    registeredListener("snapshot")
    eq(#timerQueue, 1, "snapshot ingest listener schedules one lazy backfill timer")
    eq(timerQueue[1].delay, 4.0, "snapshot ingest schedules 4.0s delay")
    eq(ns.Store.GetWealthBackfillWatermark(ECON), nil, "snapshot ingest never runs backfill synchronously")
    host.RegisterPriceChangeListener = oldReg
    ns.Capture.loggedIn = true

    -- (c6) Non-UTC local midnight boundary tests: UTC-8 (evening 20:00 PST stays in Nov 28) & UTC+2 (00:30 CEST today does NOT leak into yesterday)
    do
        local oldDate = _G.date
        local function makeTzDate(offsetSec)
            return function(fmt, ts)
                local t = (ts ~= nil and tonumber(ts)) or tNow
                if type(fmt) == "string" and fmt:sub(1, 1) == "!" then
                    return os.date(fmt, t)
                end
                return os.date("!" .. tostring(fmt or "%c"), t + offsetSec)
            end
        end

        -- Case 1: UTC-8 (PST). Now = 2026-11-29 10:00 PST (18:00 UTC).
        -- A +500g ledger entry at 2026-11-28 20:00 PST (2026-11-29 04:00 UTC > UTC Nov 28 23:59:59)
        -- MUST stay inside 2026-11-28's frozen daily snap, and HIST7D must use Nov 28 (NOT UTC Nov 29)!
        local dNov28 = ns.Store.DayKeyToDayNum("2026-11-28")
        local dNov29 = ns.Store.DayKeyToDayNum("2026-11-29")
        local tNowPST = dNov29 * 86400 + 18 * 3600       -- 2026-11-29 10:00 PST
        local tEvePST = dNov29 * 86400 + 4 * 3600        -- 2026-11-28 20:00 PST
        _G.date = makeTzDate(-8 * 3600)
        _G.time = function() return tNowPST end
        _G.GetMoney = function() return 6000000 end      -- 600g total gold at 10:00 PST Nov 29
        _G.MerchantMasterLedgerDB = {}
        host.Pricing = {
            GetSnapshotMeta = function() return { updatedAt = tNowPST - 60 } end,
            GetItemHistoricalPriceAt = function(id, epochSec)
                local d = math.floor(epochSec / 86400)
                if id == 5501 and d == dNov28 then return 100000, "hist7d" end
                if id == 5501 and d == dNov29 then return 500000, "hist7d" end
                return nil, nil
            end,
        }
        ns.Store.Init()
        ns.Store.db.inventory = { [CHAR] = { updatedAt = tNowPST, econ = ECON, bags = { [5501] = 2 }, bank = {}, mail = {}, gear = {} } }
        ns.Store.Append({ char = CHAR, econ = ECON, type = "QUEST_MONEY", itemID = 0, qty = 1, total = 5000000, time = tEvePST })
        ns.Store.AddLoot(5501, "Mob", "TestZone", 1, { char = CHAR, econ = ECON, time = tEvePST })
        local okPst, reasonPst = ns.Capture.ScheduleWealthHistoryBackfill({ immediate = true, now = tNowPST })
        eq(okPst, true, "UTC-8 daily backfill succeeds (" .. tostring(reasonPst) .. ")")
        local snapNov28 = ns.Store.db.snaps[CHAR] and ns.Store.db.snaps[CHAR]["2026-11-28"]
        local snapNov27 = ns.Store.db.snaps[CHAR] and ns.Store.db.snaps[CHAR]["2026-11-27"]
        check(snapNov28 and snapNov28.frozen == true, "UTC-8 creates frozen daily snap for 2026-11-28")
        eq(snapNov28.gold, 6000000, "UTC-8 keeps 20:00 PST (+500g) trade inside 2026-11-28 daily snap (600g)")
        eq(snapNov28.items, 200000, "UTC-8 caps daily HIST7D pricing to 2026-11-28 (2x 10g=20g, never UTC Nov 29 50g)")
        check(snapNov27 and snapNov27.gold == 1000000, "UTC-8 rewinds Nov 28 20:00 PST (+500g) out of 2026-11-27 daily snap (100g)")

        -- Case 2: UTC+2 (CEST). Now = 2026-11-29 01:30 CEST (2026-11-28 23:30 UTC).
        -- A +500g trade at 2026-11-29 00:30 CEST (2026-11-28 22:30 UTC < UTC Nov 28 23:59:59)
        -- belongs to TODAY (2026-11-29) and MUST NOT leak into 2026-11-28's frozen daily snap!
        local tNowCEST = dNov28 * 86400 + 23 * 3600 + 1800 -- 2026-11-29 01:30 CEST
        local tEarlyTodayCEST = dNov28 * 86400 + 22 * 3600 + 1800 -- 2026-11-29 00:30 CEST
        _G.date = makeTzDate(2 * 3600)
        _G.time = function() return tNowCEST end
        _G.GetMoney = function() return 6000000 end
        _G.MerchantMasterLedgerDB = {}
        ns.Store.Init()
        ns.Store.db.inventory = { [CHAR] = { updatedAt = tNowCEST, econ = ECON, bags = {}, bank = {}, mail = {}, gear = {} } }
        ns.Store.Append({ char = CHAR, econ = ECON, type = "QUEST_MONEY", itemID = 0, qty = 1, total = 5000000, time = tEarlyTodayCEST })
        local okCest, reasonCest = ns.Capture.ScheduleWealthHistoryBackfill({ immediate = true, now = tNowCEST })
        eq(okCest, true, "UTC+2 daily backfill succeeds (" .. tostring(reasonCest) .. ")")
        local snapCestNov28 = ns.Store.db.snaps[CHAR] and ns.Store.db.snaps[CHAR]["2026-11-28"]
        check(snapCestNov28 and snapCestNov28.frozen == true, "UTC+2 creates frozen daily snap for 2026-11-28")
        eq(snapCestNov28.gold, 1000000, "UTC+2 rewinds 2026-11-29 00:30 CEST (+500g) out of 2026-11-28 snap (100g, zero today leak)")

        _G.date = oldDate
    end

    -- (c7) Cycle 1 Regressions: HIST7D[curDay] no-leak, multi-econ merge + snapAt upgrade, todayKey loot,
    --      inTransitMail gold rewind, AH_BUY(fromBid), soulbound DE/DESTROY, POUCH_MONEY, staticItems alt,
    --      and combat pause/resume token + deferredOpts chaining!
    do
        local oldSellable = host.IsItemSellable
        local oldGetItemInfo = _G.GetItemInfo
        local oldCItem = _G.C_Item

        local curUtcDay = math.floor(tNow / 86400)
        local t07 = localEpoch(2026, 11, 15, 7, 0)
        local t08 = localEpoch(2026, 11, 15, 8, 0)
        local hk05 = ns.Store.IntradayPointKey(t05)
        local hk07 = ns.Store.IntradayPointKey(t07)
        local hk09 = ns.Store.IntradayPointKey(t09)
        local dkToday = ns.Store.DayKey(tNow)
        local dkYesterday = ns.Store.DayNumToDayKey(todayNum - 1)

        -- 1. ValueItemAt hourly strictly caps hist7d to nd < floor(t/86400) (NEVER curDay=500g LATEST!) and never reads Store.Basis
        _G.time = function() return tNow end
        _G.GetMoney = function() return 100000 end
        _G.InCombatLockdown = function() return false end
        _G.C_Timer = nil
        _G.MerchantMasterLedgerDB = {}
        _G.MerchantMasterDB = { chars = { [CHAR] = { name = "Thrall Ironfist", economy = ECON } }, itemIDs = {} }
        host.app.charKey = CHAR
        host.DetectActiveEconomy = function() return ECON end
        host.GetVendorSellPrice = function(id)
            if id == 7702 then return 20000 end -- 2g vendor
            if id == 7703 then return 30000 end -- 3g soulbound gear vendor
            return 0
        end
        host.IsItemSellable = function(id)
            if id == 7703 then return false end
            return true
        end
        _G.C_Item = {
            GetItemInfo = function(id)
                if id == 7704 then
                    return "BoP Helm", nil, 3, 60, 60, "Armor", "Plate", 1, "INVTYPE_HEAD", 0, 40000, 4, 4, 1
                end
            end,
        }
        local snapCur = tNow - 60
        host.Pricing = {
            GetSnapshotMeta = function() return { updatedAt = snapCur } end,
            GetItemSnapshotHist24 = function() return nil end,
            GetItemSnapshotHist7d = function(id)
                if id == 7701 then
                    return {
                        startDay = curUtcDay - 7,
                        updatedAt = snapCur,
                        prices = { [curUtcDay - 1] = 80000, [curUtcDay] = 5000000 }, -- today LATEST=500g, yesterday=8g
                    }
                end
                if id == 7703 or id == 7704 then
                    return { startDay = curUtcDay - 7, updatedAt = snapCur, prices = { [curUtcDay - 1] = 9000000 } }
                end
                return nil
            end,
            GetItemHistoricalPriceAt = function(id, epochSec)
                -- Even if a mock mistakenly returns hist7d for curUtcDay, Capture.lua hourly path MUST reject it!
                if id == 7701 and math.floor(epochSec / 86400) == curUtcDay then
                    return 5000000, "hist7d"
                end
                return nil, nil
            end,
        }
        ns.Store.Init()
        ns.Store.db.inventory = {
            [CHAR] = { updatedAt = tNow, econ = ECON, bags = { [7701] = 2, [7702] = 1 }, bank = {}, mail = {}, gear = {} },
        }
        ns.Store.AddBasis(ECON, 7702, 1, 500000) -- 50g live basis MUST NOT leak
        local okH7, rH7 = ns.Capture.ScheduleWealthHistoryBackfill({ immediate = true, now = tNow })
        eq(okH7, true, "Cycle1 hist7d no-leak backfill succeeds (" .. tostring(rH7) .. ")")
        local pt05c1 = ns.Store.db.intradaySnaps[dkToday].points[hk05]
        -- 2x 7701 @ 8g (yesterday hist7d, NOT today's 500g!) + 1x 7702 @ 2g vendor (NOT 50g basis!) = 18g (180,000c)
        eq(pt05c1.chars[CHAR].items, 180000, "hourly backfill uses strictly prior UTC day hist7d (8g) + vendor (2g), zero curDay/basis leak")

        -- 2. Multi-economy intradaySnaps non-starvation + wm.snapAt upgrade (backfilled upgraded, live preserved!)
        local ALLY_ECON = "Normal-Alliance"
        local ALLY_CHAR = "Normal-Alliance-Forever-Jaina Proudmoore"
        _G.MerchantMasterDB.chars[ALLY_CHAR] = { name = "Jaina Proudmoore", economy = ALLY_ECON }
        ns.Store.db.inventory[ALLY_CHAR] = { updatedAt = tNow, econ = ALLY_ECON, bags = { [7701] = 3 }, bank = {}, mail = {}, gear = {} }
        ns.Store.db.snaps[ALLY_CHAR] = { [dkToday] = { gold = 250000, items = 0, listed = 0, econ = ALLY_ECON } }
        local okAlly, rAlly, stAlly = ns.Capture.ScheduleWealthHistoryBackfill({ econ = ALLY_ECON, immediate = true, now = tNow })
        eq(okAlly, true, "Normal-Alliance backfill succeeds after Normal-Horde already populated intradaySnaps (" .. tostring(rAlly) .. ")")
        check(stAlly and stAlly.hourlyWritten >= 20, "Normal-Alliance writes its own hourly slots without starvation (got " .. tostring(stAlly and stAlly.hourlyWritten) .. ")")
        local pt05Mix = ns.Store.db.intradaySnaps[dkToday].points[hk05]
        eq(pt05Mix.chars[CHAR].items, 180000, "Normal-Horde char preserved when Normal-Alliance merges into 05:00 slot")
        eq(pt05Mix.chars[ALLY_CHAR].gold, 250000, "Normal-Alliance char gold merged cleanly into 05:00 slot")
        eq(pt05Mix.chars[ALLY_CHAR].items, 240000, "Normal-Alliance char items (3x 8g=24g) merged cleanly into 05:00 slot")

        -- Upgrade backfilled==true slots when wm.snapAt advances with richer HIST24/HIST7D, while keeping live snaps locked!
        local dkLive3 = ns.Store.DayNumToDayKey(todayNum - 3)
        ns.Store.SaveSnapshot(ALLY_CHAR, dkLive3, { gold = 777000, items = 111000, listed = 0, econ = ALLY_ECON, time = tNow - 3 * 86400 })
        snapCur = tNow - 10 -- newer SnapshotData.lua updatedAt!
        host.Pricing.GetItemSnapshotHist24 = function(id)
            if id == 7701 then return { startHour = h10 - 23, updatedAt = snapCur, prices = { [h05] = 150000 } } end
            return nil
        end
        host.Pricing.GetItemHistoricalPriceAt = function(id, epochSec)
            if id == 7701 and math.floor(epochSec / 3600) == h05 then return 150000, "hist24" end
            if id == 7701 and math.floor(epochSec / 86400) < curUtcDay then return 120000, "hist7d" end
            return nil, nil
        end
        local okUp, rUp = ns.Capture.ScheduleWealthHistoryBackfill({ econ = ALLY_ECON, immediate = true, now = tNow })
        eq(okUp, true, "wm.snapAt change triggers upgrade of backfilled slots (" .. tostring(rUp) .. ")")
        eq(ns.Store.db.intradaySnaps[dkToday].points[hk05].chars[ALLY_CHAR].items, 450000, "backfilled 05:00 slot upgraded from 24g to 45g (3x 15g HIST24)")
        eq(ns.Store.db.snaps[ALLY_CHAR][dkYesterday].items, 360000, "backfilled yesterday daily snap upgraded from 24g to 36g (3x 12g HIST7D)")
        eq(ns.Store.db.snaps[ALLY_CHAR][dkLive3].gold, 777000, "live non-backfilled daily snap (today-3) stays immutable during snapAt upgrade")
        eq(ns.Store.db.intradaySnaps[dkToday].points[hk05].chars[CHAR].items, 180000, "Normal-Horde char untouched during Normal-Alliance snapAt upgrade")

        -- 3. Ledger rewind accuracy: todayKey loot, inTransitMail gold, AH_BUY(fromBid), soulbound DE/DESTROY, POUCH_MONEY, staticItems alt
        local CHAR_ALT = "Normal-Horde-Forever-Baine Bloodhoof"
        local CHAR_STATIC = "Normal-Horde-Forever-Voljin Static"
        _G.MerchantMasterLedgerDB = {}
        _G.MerchantMasterDB = {
            chars = {
                [CHAR] = { name = "Thrall Ironfist", economy = ECON },
                [CHAR_ALT] = { name = "Baine Bloodhoof", economy = ECON },
                [CHAR_STATIC] = { name = "Voljin Static", economy = ECON },
            },
            itemIDs = {},
        }
        host.Pricing = {
            GetSnapshotMeta = function() return { updatedAt = tNow - 60 } end,
            GetItemSnapshotHist24 = function(id)
                if id == 7701 then return { startHour = h10 - 23, updatedAt = tNow - 60, prices = { [h05] = 100000, [h06] = 100000, [math.floor(t07 / 3600)] = 100000, [h09] = 100000 } } end
                if id == 7704 then return { startHour = h10 - 23, updatedAt = tNow - 60, prices = { [h05] = 5000000, [math.floor(t07 / 3600)] = 5000000 } } end
                return nil
            end,
            GetItemSnapshotHist7d = function(id)
                if id == 7701 then return { startDay = curUtcDay - 7, updatedAt = tNow - 60, prices = { [curUtcDay - 1] = 100000 } } end
                return nil
            end,
            GetItemHistoricalPriceAt = function(id, epochSec)
                if id == 7701 then return 100000, "hist24" end
                if id == 7704 then return 5000000, "hist24" end
                return nil, nil
            end,
        }
        _G.GetMoney = function() return 200000 end -- Thrall current gold = 20g
        ns.Store.Init()
        ns.Store.db.inventory = {
            -- Thrall holds 5x 7701 (3 looted today!), 0x 7703 (DE'd at 08:00), 0x 7704 (destroyed at 08:00), 0x pouch 284583 (opened at 08:00)
            [CHAR] = { updatedAt = tNow, econ = ECON, bags = { [7701] = 5 }, bank = {}, mail = {}, gear = {} },
            [CHAR_ALT] = { updatedAt = tNow, econ = ECON, bags = {}, bank = {}, mail = {}, gear = {} },
        }
        ns.Store.db.snaps[CHAR_ALT] = { [dkToday] = { gold = 100000, items = 0, listed = 0, econ = ECON } }
        -- Static-only alt (no inventory/wealth detail): current gold=50g, staticItems=100g (bought 30g item at 08:00 -> pre-08:00 gold=80g, items=70g!)
        ns.Store.db.snaps[CHAR_STATIC] = { [dkToday] = { gold = 500000, items = 1000000, listed = 0, econ = ECON } }
        -- (a) Today's item loot: 3x 7701 looted today -> must be rewound out of yesterday & earlier today!
        ns.Store.AddLoot(7701, "Mob", "Zone", 3, { char = CHAR, econ = ECON, time = tNow - 300 })
        -- (b) Internal alt mail gold at 08:00: Thrall sent 50g to Baine (inTransitMail + MONEY_TRANSFER -50g on Thrall)
        ns.Store.Append({ char = CHAR, econ = ECON, type = "MONEY_TRANSFER", itemID = 0, qty = 0, total = -500000, time = t08, extra = { direction = "out", internal = true } })
        ns.Inventory.RecordInTransitMail(CHAR_ALT, {}, 500000, t08, CHAR, ECON)
        -- (c) Won AH_BID (-40g at 06:00) + AH_BUY(fromBid=true, -40g at 08:00, 1x 7701) -> must NOT double-rewind gold!
        ns.Store.Append({ char = CHAR, econ = ECON, type = "AH_BID", itemID = 7701, qty = 1, unit = 400000, total = -400000, time = t06 })
        ns.Store.Append({ char = CHAR, econ = ECON, type = "AH_BUY", itemID = 7701, qty = 1, unit = 400000, total = -400000, time = t08, extra = { fromBid = true } })
        -- (d) Soulbound DISENCHANT_BROKEN (7703, IsItemSellable=false, vendor=3g) + BoP DESTROY (7704, bindType=1, vendor=0, AH=500g) at 08:00
        ns.Store.Append({ char = CHAR, econ = ECON, type = "DISENCHANT_BROKEN", itemID = 7703, qty = 1, total = 0, time = t08, extra = { nonCash = true } })
        ns.Store.Append({ char = CHAR, econ = ECON, type = "DESTROY", itemID = 7704, qty = 1, total = 0, time = t08, extra = { nonCash = true } })
        -- (e) POUCH_MONEY (+1000c, itemID=284583) at 08:00 -> rewind reduces gold -1000c and restores 1x pouch (+1000c)
        ns.Store.Append({ char = CHAR, econ = ECON, type = "POUCH_MONEY", itemID = 284583, qty = 1, unit = 1000, total = 1000, time = t08 })
        -- (f) Static alt AH_BUY (-30g at 08:00) -> must reduce staticItems by 30g when restoring +30g gold!
        ns.Store.Append({ char = CHAR_STATIC, econ = ECON, type = "AH_BUY", itemID = 7701, qty = 3, unit = 100000, total = -300000, time = t08 })

        local okRw, rRw = ns.Capture.ScheduleWealthHistoryBackfill({ immediate = true, now = tNow })
        eq(okRw, true, "Cycle1 ledger rewind backfill succeeds (" .. tostring(rRw) .. ")")
        local pt09rw = ns.Store.db.intradaySnaps[dkToday].points[hk09]
        local pt07rw = ns.Store.db.intradaySnaps[dkToday].points[hk07]
        local pt05rw = ns.Store.db.intradaySnaps[dkToday].points[hk05]
        local ySnapThrall = ns.Store.db.snaps[CHAR][dkYesterday]

        -- At 09:00 (after 08:00 mail): Thrall=20g, Baine=10g+50g(inTransit)=60g -> sum=80g
        eq(pt09rw.chars[CHAR].gold + pt09rw.chars[CHAR_ALT].gold, 800000, "09:00 post-mail Thrall+Baine gold = 80g")
        -- At 07:00 (before 08:00 mail & AH_BUY(fromBid), after 06:00 AH_BID):
        --   Thrall gold = 20g + 50g (undo mail) - 1000c (undo pouch) = 699,000c (AH_BUY fromBid skipped!)
        --   Baine gold = 60g - 50g (rewind inTransitMail) = 10g (100,000c) -> sum = 799,000c (ZERO 2x phantom mail/bid gold!)
        eq(pt07rw.chars[CHAR].gold, 699000, "07:00 Thrall gold skips AH_BUY(fromBid) rewind and undoes mail (+50g) + pouch (-1000c)")
        eq(pt07rw.chars[CHAR_ALT].gold, 100000, "07:00 Baine gold rewinds inTransitMail (-50g) cleanly with zero 2x phantom gold")
        -- At 05:00 (before 06:00 AH_BID): Thrall gold restores +40g ONCE -> 699,000 + 400,000 = 1,099,000c!
        eq(pt05rw.chars[CHAR].gold, 1099000, "05:00 Thrall gold rewinds AH_BID (+40g) exactly once (not +80g)")
        -- At 07:00 Thrall items:
        --   5x 7701 - 3x (todayKey loot) - 1x (08:00 AH_BUY) = 1x 7701 @ 10g = 100,000c
        --   + 1x 7703 (bound DE) @ 3g vendor = 30,000c
        --   + 1x 7704 (bound DESTROY, bindType=1) @ 0c vendor (NOT 500g AH!) = 0c
        --   + 1x 284583 (pouch restored) @ 1000c = 1,000c -> total = 131,000c!
        eq(pt07rw.chars[CHAR].items, 131000, "07:00 Thrall items rewind todayKey loot, route soulbound DE/DESTROY to bound (vendor), and restore pouch")
        eq(ySnapThrall.items, 131000, "yesterday daily snap never includes today's looted 3x 7701")
        -- Static alt at 07:00: gold = 50g + 30g = 80g, staticItems = 100g - 30g = 70g -> total = 150g (zero double-counted spent gold!)
        eq(pt07rw.chars[CHAR_STATIC].gold, 800000, "07:00 static-only alt gold rewinds AH_BUY (+30g) to 80g")
        eq(pt07rw.chars[CHAR_STATIC].items, 700000, "07:00 static-only alt reduces staticItems (-30g) to 70g so spent gold is never double-counted")

        -- 4. Combat pause/resume FSM: token mismatch never deadlocks bf.running, force clears pausedJob, deferredOpts chains after pausedJob!
        local tQueue = {}
        _G.C_Timer = {
            After = function(delay, fn) tQueue[#tQueue + 1] = { delay = delay, fn = fn } end,
        }
        local combatFlag = false
        _G.InCombatLockdown = function() return combatFlag end
        _G.MerchantMasterLedgerDB = {}
        ns.Store.Init()
        ns.Store.db.inventory = {
            [CHAR] = { updatedAt = tNow, econ = ECON, bags = { [7701] = 2 }, bank = {}, mail = {}, gear = {} },
            [ALLY_CHAR] = { updatedAt = tNow, econ = ALLY_ECON, bags = { [7701] = 2 }, bank = {}, mail = {}, gear = {} },
        }
        ns.Store.db.snaps[ALLY_CHAR] = { [dkToday] = { gold = 100000, items = 0, listed = 0, econ = ALLY_ECON } }
        -- Start chunked backfill for Normal-Horde -> run initial timer (tick 1) -> enter combat so tick 2 pauses job1 in bf.pausedJob!
        local okS1 = ns.Capture.ScheduleWealthHistoryBackfill({ econ = ECON, now = tNow, delay = 0 })
        eq(okS1, true, "chunked Normal-Horde backfill schedules")
        eq(#tQueue, 1, "initial delay=0 timer queued")
        table.remove(tQueue, 1).fn() -- executes tick 1 out of combat and queues tick 2!
        eq(#tQueue, 1, "continuation tick queued after tick 1")
        combatFlag = true
        table.remove(tQueue, 1).fn() -- tick 2 sees combat -> pauses job1!
        check(ns.Capture._wealthBackfillState.pausedJob ~= nil and ns.Capture._wealthBackfillState.running == false,
            "entering combat mid-job saves pausedJob and clears running")
        local stalePaused = ns.Capture._wealthBackfillState.pausedJob
        -- Simulate a non-force deferred request for Normal-Alliance arriving during combat
        local okDefA, reasonDefA = ns.Capture.ScheduleWealthHistoryBackfill({ econ = ALLY_ECON, immediate = true, now = tNow })
        eq(okDefA, false, "Normal-Alliance request during combat defers")
        eq(reasonDefA, "combat_deferred", "returns combat_deferred")
        -- Exit combat -> PLAYER_REGEN_ENABLED resumes pausedJob, drains it to completion, AND chains deferred Normal-Alliance!
        combatFlag = false
        ns.Capture.OnEvent(nil, "PLAYER_REGEN_ENABLED")
        local guard = 0
        while #tQueue > 0 and guard < 100 do
            table.remove(tQueue, 1).fn()
            guard = guard + 1
        end
        eq(ns.Capture._wealthBackfillState.running, false, "running is false after pausedJob + chained deferred job finish")
        check(ns.Store.GetWealthBackfillWatermark(ECON) ~= nil, "paused Normal-Horde job completed after combat")
        check(ns.Store.GetWealthBackfillWatermark(ALLY_ECON) ~= nil, "deferred Normal-Alliance backfill chained automatically after pausedJob completed")

        -- Verify stale pausedJob token mismatch NEVER deadlocks bf.running == true!
        ns.Capture._wealthBackfillState.pausedJob = stalePaused -- old token!
        ns.Capture._wealthBackfillState.runToken = stalePaused.token + 5
        ns.Capture._wealthBackfillState.running = false
        ns.Capture.OnEvent(nil, "PLAYER_REGEN_ENABLED")
        eq(ns.Capture._wealthBackfillState.running, false, "stale pausedJob with mismatched token never sets bf.running=true deadlock")
        eq(ns.Capture._wealthBackfillState.pausedJob, nil, "stale pausedJob cleared on resume")

        -- Force schedule clears pausedJob & running so subsequent ticks never deadlock
        ns.Capture._wealthBackfillState.pausedJob = stalePaused
        ns.Capture._wealthBackfillState.running = true
        local okForce = ns.Capture.ScheduleWealthHistoryBackfill({ econ = ECON, force = true, now = tNow })
        eq(okForce, true, "force schedule succeeds even when pausedJob/running were set")
        eq(ns.Capture._wealthBackfillState.pausedJob, nil, "force schedule clears stale pausedJob")
        eq(ns.Capture._wealthBackfillState.running, false, "force schedule clears running until delayed timer fires")

        host.IsItemSellable = oldSellable
        _G.GetItemInfo = oldGetItemInfo
        _G.C_Item = oldCItem
    end

    _G.MerchantMasterLedgerDB = oldLedger
    _G.MerchantMasterDB = oldHostDB
    host.app.charKey = oldCharKey
    host.DetectActiveEconomy = oldDetect
    host.Pricing = oldPricing
    host.DashboardBrief = oldBrief
    ns.Model = oldModel
    ns.UI = oldUI
    _G.time = oldTime
    _G.GetMoney = oldMoney
    _G.InCombatLockdown = oldCombat
    _G.C_Timer = oldTimer
    host.GetItemMarketPrice = oldMarket
    host.GetVendorSellPrice = oldVendor
    ns.Store.Init()
end

-- Cycle 1 regression: multi-chunk pendingVendorBuyQueue copper accounting (sync rapid chunks & coalesced PLAYER_MONEY)
do
    local origMoney = _G.GetMoney
    local origCMerch = _G.C_MerchantFrame
    local origGetMerch = _G.GetMerchantItemInfo
    local origGetMerchLink = _G.GetMerchantItemLink
    local origGetCostInfo = _G.GetMerchantItemCostInfo
    local origGetCostItem = _G.GetMerchantItemCostItem
    local origBuyMerch = _G.BuyMerchantItem
    local origTimer = _G.C_Timer

    local curGold = 50000
    local timers = {}
    _G.GetMoney = function() return curGold end
    _G.C_Timer = {
        After = function(sec, fn) timers[#timers + 1] = { sec = sec, fn = fn } end,
        NewTimer = function(sec, fn)
            local t = { sec = sec, fn = fn, Cancel = function() end }
            timers[#timers + 1] = t
            return t
        end,
    }
    _G.C_MerchantFrame = {
        GetItemInfo = function(idx)
            if idx == 1 then return { name = "Vial Chunk A", price = 100, stackCount = 1, itemID = 98101 } end
            if idx == 2 then return { name = "Vial Chunk B", price = 100, stackCount = 1, itemID = 98102 } end
            return nil
        end,
    }
    _G.GetMerchantItemInfo = function(idx)
        if idx == 1 then return "Vial Chunk A", 0, 100, 1, -1, true, false, false end
        if idx == 2 then return "Vial Chunk B", 0, 100, 1, -1, true, false, false end
    end
    _G.GetMerchantItemLink = function(idx)
        return idx == 1 and "|Hitem:98101|h[Vial Chunk A]|h" or "|Hitem:98102|h[Vial Chunk B]|h"
    end
    _G.GetMerchantItemCostInfo = function() return 0 end
    _G.GetMerchantItemCostItem = nil

    -- Case A: two rapid synchronous BuyMerchantItem calls (800c then 200c) where GetMoney() drops immediately inside BuyMerchantItem
    _G.BuyMerchantItem = function(idx, qty)
        curGold = curGold - (qty * 100)
    end
    ns.Capture.InstallHooks()
    ns.Capture.OnEvent(nil, "PLAYER_MONEY") -- baseline lastMoney = 50000

    local dayKey = ns.Store.DayKey()
    local rowsTbl = ns.Store.db.days[dayKey] and ns.Store.db.days[dayKey].r or {}
    local startIdx = #rowsTbl

    _G.BuyMerchantItem(1, 8) -- drops curGold 50000 -> 49200 (-800c)
    _G.BuyMerchantItem(2, 2) -- drops curGold 49200 -> 49000 (-200c)
    ns.Capture.OnEvent(nil, "PLAYER_MONEY") -- settled balance should not double-log

    local syncSum, syncCount = 0, 0
    rowsTbl = ns.Store.db.days[dayKey].r
    for i = startIdx + 1, #rowsTbl do
        local r = rowsTbl[i]
        if r.type == "VENDOR_BUY" and (r.itemID == 98101 or r.itemID == 98102) then
            syncSum = syncSum + (r.total or 0)
            syncCount = syncCount + 1
        end
    end
    eq(syncCount, 2, "rapid sync multi-chunk vendor buys log exactly 2 rows")
    eq(syncSum, -1000, "rapid sync multi-chunk vendor buys total -1000c without double-counting")

    -- Case B: two async BuyMerchantItem chunks (800c + 200c) coalesced into one PLAYER_MONEY (-1000c)
    timers = {}
    _G.BuyMerchantItem = function() end -- money does not drop synchronously
    ns.Capture.InstallHooks()
    local asyncStart = #ns.Store.db.days[dayKey].r

    _G.BuyMerchantItem(1, 8) -- queued expectedCopper=800
    _G.BuyMerchantItem(2, 2) -- queued expectedCopper=200
    curGold = curGold - 1000 -- coalesced server money update
    ns.Capture.OnEvent(nil, "PLAYER_MONEY")
    -- Fire 10s fallback timers to verify queue was completely drained (no duplicate -200c)
    for _, t in ipairs(timers) do
        if t.fn then t.fn() end
    end

    local asyncSum, asyncCount, got800, got200 = 0, 0, false, false
    rowsTbl = ns.Store.db.days[dayKey].r
    for i = asyncStart + 1, #rowsTbl do
        local r = rowsTbl[i]
        if r.type == "VENDOR_BUY" and (r.itemID == 98101 or r.itemID == 98102) then
            asyncSum = asyncSum + (r.total or 0)
            asyncCount = asyncCount + 1
            if r.itemID == 98101 and r.total == -800 then got800 = true end
            if r.itemID == 98102 and r.total == -200 then got200 = true end
        end
    end
    eq(asyncCount, 2, "coalesced PLAYER_MONEY logs 2 exact rows and drains queue before 10s timer")
    eq(asyncSum, -1000, "coalesced PLAYER_MONEY total equals -1000c")
    check(got800 and got200, "coalesced PLAYER_MONEY attributes -800c to chunk 1 and -200c to chunk 2")

    _G.GetMoney = origMoney
    _G.C_MerchantFrame = origCMerch
    _G.GetMerchantItemInfo = origGetMerch
    _G.GetMerchantItemLink = origGetMerchLink
    _G.GetMerchantItemCostInfo = origGetCostInfo
    _G.GetMerchantItemCostItem = origGetCostItem
    _G.BuyMerchantItem = origBuyMerch
    _G.C_Timer = origTimer
    ns.Capture.InstallHooks()
end

-- Cycle 2 regression: multi-alt same-economy WealthBackfillWatermark charSig persistence & backfill
do
    local oldLedger = _G.MerchantMasterLedgerDB
    local oldHostDB = _G.MerchantMasterDB
    local oldCharKey = host.app.charKey
    local oldDetect = host.DetectActiveEconomy
    local oldPricing = host.Pricing
    local oldTime = _G.time
    local oldMoney = _G.GetMoney
    local oldCombat = _G.InCombatLockdown
    local oldTimer = _G.C_Timer

    local ECON = "Normal-Horde"
    local CHAR_A = "Normal-Horde-Alpha"
    local CHAR_B = "Normal-Horde-Beta"
    local t1015 = os.time({ year = 2026, month = 11, day = 20, hour = 10, min = 15, sec = 0 })
    local t1035 = t1015 + 1200
    local nowRef = t1015

    _G.time = function() return nowRef end
    _G.InCombatLockdown = function() return false end
    _G.C_Timer = { After = function(_, fn) fn() end, NewTimer = function(_, fn) return { Cancel = function() end, fn = fn } end }
    host.DetectActiveEconomy = function() return ECON end
    host.Pricing = {
        GetSnapshotMeta = function() return { updatedAt = t1015 - 600 } end,
        GetItemHistoricalPriceAt = function() return nil end,
    }
    _G.MerchantMasterDB = { chars = { [CHAR_A] = { economy = ECON, name = "Alpha" } } }
    _G.MerchantMasterLedgerDB = {
        schema = 1, subSchema = 2,
        days = {}, roll = {}, loot = {}, basis = {}, deOriginPool = {}, lots = {}, ret = {}, pouches = {},
        snaps = {}, intradaySnaps = {}, wealth = {}, wealthBackfill = {}, seenMail = {}, stats = {}, seed = {}, probe = {},
        dayStats = {}, itemStats = {}, craftYieldStats = {}, archivedRoll = {}, archivedLoot = {}, archivedDays = {}, basisEvents = {},
        inventory = {},
    }
    ns.Store.Init()
    ns.Store.db.wealth[CHAR_A] = { econ = ECON, gold = 100000, items = 0, listed = 0, updatedAt = t1015 }
    host.app.charKey = CHAR_A
    _G.GetMoney = function() return 100000 end

    local okA, stA, resA = ns.Capture.ScheduleWealthHistoryBackfill({ immediate = true, econ = ECON, now = t1015 })
    check(okA == true and stA == "done" and resA and (resA.hourlyWritten or 0) > 0 and (resA.dailyWritten or 0) > 0,
        "2-alt backfill: Char A backfills hourly & daily snaps cleanly")
    local wmA = ns.Store.GetWealthBackfillWatermark(ECON)
    check(type(wmA) == "table" and wmA.charSig == CHAR_A,
        "2-alt backfill: watermark persists charSig for Char A (got " .. tostring(wmA and wmA.charSig) .. ")")

    -- Same hour (10:35), same snapAt, Char B logs in on same economy -> must NOT early-exit up_to_date!
    nowRef = t1035
    host.app.charKey = CHAR_B
    _G.GetMoney = function() return 250000 end
    _G.MerchantMasterDB.chars[CHAR_B] = { economy = ECON, name = "Beta" }
    ns.Store.db.wealth[CHAR_B] = { econ = ECON, gold = 250000, items = 0, listed = 0, updatedAt = t1035 }

    local okB, stB, resB = ns.Capture.ScheduleWealthHistoryBackfill({ immediate = true, econ = ECON, now = t1035 })
    check(okB == true and stB == "done" and resB and (resB.hourlyWritten or 0) > 0 and (resB.dailyWritten or 0) > 0,
        "2-alt backfill: Char B logging in same hour with same snapAt backfills instead of up_to_date (got " .. tostring(stB) .. ")")
    local dkToday = ns.Store.DayKey(t1035)
    local pt09 = ns.Store.FindIntradayPoint(ns.Store.db.intradaySnaps[dkToday], t1035 - 3600)
    check(pt09 and pt09.chars and pt09.chars[CHAR_A] and pt09.chars[CHAR_B] and pt09.chars[CHAR_B].gold == 250000,
        "2-alt backfill: earlier 09:00 intraday point contains both Char A and newly logged-in Char B")
    local wmB = ns.Store.GetWealthBackfillWatermark(ECON)
    check(type(wmB) == "table" and wmB.charSig == (CHAR_A .. "," .. CHAR_B),
        "2-alt backfill: watermark updates charSig to sorted 2-alt signature (got " .. tostring(wmB and wmB.charSig) .. ")")

    local okB2, stB2 = ns.Capture.ScheduleWealthHistoryBackfill({ immediate = true, econ = ECON, now = t1035 })
    check(okB2 == false and stB2 == "up_to_date",
        "2-alt backfill: subsequent run with unchanged charSig early-exits up_to_date")

    _G.MerchantMasterLedgerDB = oldLedger
    _G.MerchantMasterDB = oldHostDB
    host.app.charKey = oldCharKey
    host.DetectActiveEconomy = oldDetect
    host.Pricing = oldPricing
    _G.time = oldTime
    _G.GetMoney = oldMoney
    _G.InCombatLockdown = oldCombat
    _G.C_Timer = oldTimer
    ns.Store.Init()
end

-- Seller invoice blank-name regression: recover from subject, protect cache from "" clobber, and fall back to unique open lot
do
    local oldLedger, oldHostDB = _G.MerchantMasterLedgerDB, _G.MerchantMasterDB
    local oldCharKey, oldTime, oldMoney = host.app.charKey, _G.time, _G.GetMoney
    local oldNum, oldHdr, oldInv, oldItem, oldLink = _G.GetInboxNumItems, _G.GetInboxHeaderInfo, _G.GetInboxInvoiceInfo, _G.GetInboxItem, _G.GetInboxItemLink

    local now = 1796172200
    local cash = 500000
    _G.time = function() return now end
    _G.GetMoney = function() return cash end
    _G.MerchantMasterDB = {
        chars = { ["Normal-Horde--MailTester"] = { economy = "Normal-Horde", name = "MailTester" } },
        itemIDs = { ["Large Radiant Shard"] = 11178 },
    }
    _G.MerchantMasterLedgerDB = { schema = 1, stats = { chars = {} } }
    host.app.charKey = "Normal-Horde--MailTester"
    ns.Store.Init()
    ns.Capture._testReady = true

    local inbox = {}
    _G.GetInboxNumItems = function() return #inbox, #inbox end
    _G.GetInboxHeaderInfo = function(i)
        local m = inbox[i]
        if not m then return nil end
        return nil, nil, "Horde Auction House", m.subject, m.money, 0, 30, 0, false, false
    end
    _G.GetInboxInvoiceInfo = function(i)
        local m = inbox[i]
        if not m then return nil end
        return m.typ, m.invName, m.player, m.bid, m.buyout, m.deposit, m.fee, 0, 0, 0, m.count
    end
    _G.GetInboxItem = function() return nil end
    _G.GetInboxItemLink = function() return nil end

    local function latestSell()
        local last
        ns.Store.IterDays(nil, nil, function(_, dayRows)
            for _, r in ipairs(dayRows) do
                if r.type == "AH_SELL" then last = r end
            end
        end)
        return last
    end

    -- 1. Empty invoice name ("") on seller mail recovers itemName + itemID from subject "(62)"
    inbox = {
        {
            typ = "seller", invName = "", player = "", bid = 1379810, buyout = 62,
            deposit = 14, fee = 68990, count = 62, money = 1310834,
            subject = "Auction successful: Large Radiant Shard (62)",
        },
    }
    ns.Capture.OnEvent(nil, "MAIL_SHOW")
    ns.Capture._preTakeMail(1)
    inbox[1].money = 0
    cash = cash + 1310834
    ns.Capture.OnEvent(nil, "PLAYER_MONEY")
    local s1 = latestSell()
    check(s1 ~= nil and s1.itemID == 11178 and s1.qty == 62 and s1.total == 1310834,
        "Empty invoice name recovers itemID=11178 from subject (62)")
    eq(s1 and s1.extra and s1.extra.name, "Large Radiant Shard",
        "Empty invoice name recovers item name from subject")

    -- 2. Live invoice returning "" during TakeInboxMoney does NOT clobber cached valid itemName
    inbox = {
        {
            typ = "seller", invName = "Large Radiant Shard", player = "", bid = 22255, buyout = 22255,
            deposit = 0, fee = 1113, count = 1, money = 21142,
            subject = "Auction successful:",
        },
    }
    ns.Capture.OnEvent(nil, "MAIL_INBOX_UPDATE")
    inbox[1].invName = ""
    ns.Capture._preTakeMail(1)
    inbox[1].money = 0
    cash = cash + 21142
    ns.Capture.OnEvent(nil, "PLAYER_MONEY")
    local s2 = latestSell()
    check(s2 ~= nil and s2.itemID == 11178 and s2 ~= s1,
        "Blank live invoice itemName preserves cached itemName instead of clobbering it")

    -- 3. Both invoice name and subject lack item name -> unambiguous open lot at matching unit price resolves itemID=11178
    local char, econ = ns.Store.CurrentCharAndEcon()
    ns.Store.PostLot(char, econ, 11178, 5, 22255, 0, now - 60, "Large Radiant Shard", 9901)
    inbox = {
        {
            typ = "seller", invName = "", player = "", bid = 22255, buyout = 22255,
            deposit = 0, fee = 1113, count = 1, money = 21142,
            subject = "Auction successful:",
        },
    }
    ns.Capture.OnEvent(nil, "MAIL_INBOX_UPDATE")
    ns.Capture._preTakeMail(1)
    inbox[1].money = 0
    cash = cash + 21142
    ns.Capture.OnEvent(nil, "PLAYER_MONEY")
    local s3 = latestSell()
    check(s3 ~= nil and s3.itemID == 11178 and s3 ~= s2,
        "Unique open lot unit-price fallback resolves itemID=11178 when invoice and subject both lack name")

    -- 4. Ambiguous open lots sharing the exact same unit price stay itemID=0 (no guessing)
    ns.Store.PostLot(char, econ, 11178, 3, 50000, 0, now - 30, "Large Radiant Shard", 9902)
    ns.Store.PostLot(char, econ, 10504, 1, 50000, 0, now - 30, "Green Lens", 9903)
    inbox = {
        {
            typ = "seller", invName = "", player = "", bid = 50000, buyout = 50000,
            deposit = 0, fee = 2500, count = 1, money = 47500,
            subject = "Auction successful:",
        },
    }
    ns.Capture.OnEvent(nil, "MAIL_INBOX_UPDATE")
    ns.Capture._preTakeMail(1)
    inbox[1].money = 0
    cash = cash + 47500
    ns.Capture.OnEvent(nil, "PLAYER_MONEY")
    local s4 = latestSell()
    check(s4 ~= nil and s4.itemID == 0 and s4 ~= s3,
        "Ambiguous open lots sharing unit price leave itemID=0 without guessing")

    _G.MerchantMasterLedgerDB = oldLedger
    _G.MerchantMasterDB = oldHostDB
    host.app.charKey = oldCharKey
    _G.time = oldTime
    _G.GetMoney = oldMoney
    _G.GetInboxNumItems = oldNum
    _G.GetInboxHeaderInfo = oldHdr
    _G.GetInboxInvoiceInfo = oldInv
    _G.GetInboxItem = oldItem
    _G.GetInboxItemLink = oldLink
    ns.Store.Init()
end
-- Track F: Disenchant capture scans bags once per event with skipGear = true (never 2x on BAG_UPDATE_DELAYED)
do
    local oldLedger = _G.MerchantMasterLedgerDB
    local oldContainer = _G.C_Container
    local oldGetItemCount = _G.GetItemCount
    local origScan = ns.Inventory and ns.Inventory.ScanCurrentChar
    _G.MerchantMasterLedgerDB = { schema = 1, stats = { chars = {} } }
    ns.Store.Init()
    local _, econ = ns.Store.CurrentCharAndEcon()
    local bagState = { [8201] = 1, [8202] = 0 }
    local slotOrder = { 8201, 8202 }
    _G.C_Container = {
        GetContainerNumSlots = function(bag) return bag == 0 and #slotOrder or 0 end,
        GetContainerItemInfo = function(bag, slot)
            if bag ~= 0 then return nil end
            local id = slotOrder[slot]
            local n = id and bagState[id] or 0
            if n > 0 then return { itemID = id, stackCount = n } end
        end,
    }
    _G.GetItemCount = function(id) return bagState[id] or 0 end

    local scanLog = {}
    if ns.Inventory and origScan then
        ns.Inventory.ScanCurrentChar = function(opts)
            scanLog[#scanLog + 1] = { skipGear = (type(opts) == "table" and opts.skipGear == true) }
            return origScan(opts)
        end
    end

    ns.Store.AddBasis(econ, 8201, 1, 5000)
    ns.Capture.OnEvent(nil, "UNIT_SPELLCAST_SUCCEEDED", "player", "de-perf", 13262)
    eq(#scanLog, 1, "Track F: UNIT_SPELLCAST_SUCCEEDED(13262) invokes Inventory.ScanCurrentChar once")
    check(scanLog[1] and scanLog[1].skipGear == true, "Track F: UNIT_SPELLCAST_SUCCEEDED(13262) passes skipGear=true")

    scanLog = {}
    bagState[8201] = 0; bagState[8202] = 1
    ns.Capture.OnEvent(nil, "BAG_UPDATE_DELAYED")
    eq(#scanLog, 1, "Track F: BAG_UPDATE_DELAYED after Disenchant invokes Inventory.ScanCurrentChar ONLY once (not 2x)")
    check(scanLog[1] and scanLog[1].skipGear == true, "Track F: BAG_UPDATE_DELAYED after Disenchant passes skipGear=true")

    if ns.Inventory and origScan then ns.Inventory.ScanCurrentChar = origScan end
    _G.C_Container = oldContainer
    _G.GetItemCount = oldGetItemCount
    _G.MerchantMasterLedgerDB = oldLedger
    ns.Store.Init()
end

-- Track G: ownAlt Forever realm tie-breaker + PlaceBid fallback maxStack=1 clamp
do
    local origLedgerG = _G.MerchantMasterLedgerDB
    local origCharsG = _G.MerchantMasterDB and _G.MerchantMasterDB.chars
    local origPresetsG = _G.MerchantMasterDB and _G.MerchantMasterDB.mailPresets
    local origCharKeyG = host.app.charKey
    local origCAH = _G.C_AuctionHouse
    local origCItemG = _G.C_Item
    local origGetItemInfoG = _G.GetItemInfo
    local origSendMail = _G.SendMail
    local origGetSendMoney = _G.GetSendMailMoney
    local origGetSendCOD = _G.GetSendMailCOD
    local origGetSendPrice = _G.GetSendMailPrice
    local origGetSendItem = _G.GetSendMailItem
    local origGetSendLink = _G.GetSendMailItemLink
    local origGetMoney = _G.GetMoney

    _G.MerchantMasterLedgerDB = { schema = 1, stats = { chars = {}, recon = {} }, days = {}, inTransitMail = {}, inventory = {}, lots = {}, pouches = {} }
    _G.MerchantMasterDB = _G.MerchantMasterDB or {}
    _G.MerchantMasterDB.chars = {
        ["Normal-Horde-Forever-Moo Mongoose"] = { name = "Moo Mongoose", realm = "Forever", economy = "Normal-Horde", bags = {}, bank = {}, mail = {} },
        ["Normal-Horde--Crafter Alpha"] = { name = "Crafter Alpha", realm = "", economy = "Normal-Horde", bags = {}, bank = {}, mail = {} },
        ["Normal-Horde-Forever-Crafter Alpha"] = { name = "Crafter Alpha", realm = "Forever", economy = "Normal-Horde", bags = {}, bank = {}, mail = {} },
    }
    _G.MerchantMasterDB.mailPresets = nil
    ns.Store.Init()
    host.app.charKey = "Normal-Horde-Forever-Moo Mongoose"

    _G.GetSendMailMoney = function() return 0 end
    _G.GetSendMailCOD = function() return 0 end
    _G.GetSendMailPrice = function() return 30 end
    _G.GetSendMailItem = function(slot)
        if slot == 1 then return "Ultrasafe Transporter: Gadgetzan", 18986, 134400, 3 end
    end
    _G.GetSendMailItemLink = function(slot)
        if slot == 1 then return "|Hitem:18986|h[Ultrasafe Transporter: Gadgetzan]|h" end
    end
    _G.SendMail = function() end
    _G.GetMoney = function() return 1000000 end
    _G.C_Item = { GetItemMaxStackSizeByID = function(id) return (id == 18986) and 1 or 20 end }
    _G.GetItemInfo = function(q)
        if q == 18986 or tostring(q):find("18986", 1, true) then
            return "Ultrasafe Transporter: Gadgetzan", "|Hitem:18986|h[Ultrasafe Transporter: Gadgetzan]|h", 2, 52, 1, "Trade Goods", "Devices", 1
        end
    end
    _G.C_AuctionHouse = {
        PlaceBid = function() return true end,
        GetNumItemSearchResults = function() return 1 end,
        GetItemSearchResultInfo = function()
            return { auctionID = 88801, itemID = 18986, quantity = 8, buyoutAmount = 149998 }
        end,
    }
    if ns.Capture.auctionCache then
        for k in pairs(ns.Capture.auctionCache) do ns.Capture.auctionCache[k] = nil end
    end
    ns.Capture.InstallHooks()

    ns.Capture._SnapshotCompose()
    _G.SendMail("Crafter Alpha")
    ns.Capture.OnEvent(nil, "MAIL_SEND_SUCCESS")
    local trG = ns.Store.db.inTransitMail or {}
    eq(#trG, 1, "Track G: internal mail to Crafter Alpha creates 1 inTransitMail entry")
    eq(trG[1].toChar, "Normal-Horde-Forever-Crafter Alpha",
        "Track G: ownAlt prefers matching Forever realm key over stale empty-realm key")

    ns.Capture.OnEvent(nil, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 18986 })
    _G.C_AuctionHouse.PlaceBid(88801, 149998)
    _G.GetMoney = function() return 1000000 - 149998 end
    ns.Capture.OnEvent(nil, "AUCTION_HOUSE_PURCHASE_COMPLETED", 88801)
    local buyRowsG = (ns.Store.db.days[ns.Store.DayKey()] and ns.Store.db.days[ns.Store.DayKey()].r) or {}
    local ahBuyG = nil
    for _, row in ipairs(buyRowsG) do
        if row.type == "AH_BUY" and row.itemID == 18986 then ahBuyG = row end
    end
    check(ahBuyG ~= nil and ahBuyG.qty == 1 and ahBuyG.unit == 149998 and ahBuyG.total == -149998,
        "Track G: PlaceBid fallback clamps grouped auctionCache quantity=8 to maxStack=1 (qty=1, total=-149998)")

    host.app.charKey = origCharKeyG
    _G.C_AuctionHouse = origCAH
    _G.C_Item = origCItemG
    _G.GetItemInfo = origGetItemInfoG
    _G.SendMail = origSendMail
    _G.GetSendMailMoney = origGetSendMoney
    _G.GetSendMailCOD = origGetSendCOD
    _G.GetSendMailPrice = origGetSendPrice
    _G.GetSendMailItem = origGetSendItem
    _G.GetSendMailItemLink = origGetSendLink
    _G.GetMoney = origGetMoney
    _G.MerchantMasterDB.chars = origCharsG
    _G.MerchantMasterDB.mailPresets = origPresetsG
    _G.MerchantMasterLedgerDB = origLedgerG
    ns.Store.Init()
    ns.Capture.InstallHooks()
end

-- P0 Regressions: AN-008, AN-009, AN-010, AN-015, AN-016
do
    local origLedger = _G.MerchantMasterLedgerDB
    local origHostDB = _G.MerchantMasterDB
    local origApp = host.app
    local origTimer = _G.C_Timer
    local origMoney = _G.GetMoney
    local origCAH = _G.C_AuctionHouse
    local origCContainer = _G.C_Container
    local origPickup = _G.PickupContainerItem
    local origSellCursor = _G.SellCursorItem
    local origCursorInfo = _G.GetCursorInfo
    local origMerchant = _G.MerchantFrame
    local origRepairCost = _G.GetRepairAllCost
    local origRepairAll = _G.RepairAllItems
    local origDurability = _G.GetInventoryItemDurability
    local origCItem = _G.C_Item
    local origGetItemInfo = _G.GetItemInfo
    local origGetItemInfoInst = _G.GetItemInfoInstant
    local origUnitName = _G.UnitName
    local origGetPlayerTradeMoney = _G.GetPlayerTradeMoney
    local origGetTargetTradeMoney = _G.GetTargetTradeMoney
    local origGetNumTradeSlots = _G.GetNumTradeSlots
    local origGetTradePlayerItemInfo = _G.GetTradePlayerItemInfo
    local origGetTradePlayerItemLink = _G.GetTradePlayerItemLink
    local origGetTradeTargetItemInfo = _G.GetTradeTargetItemInfo
    local origGetTradeTargetItemLink = _G.GetTradeTargetItemLink
    local origGetItemCount = _G.GetItemCount
    local origValWealth = ns.Capture.ValueWealthItem
    local origValListed = ns.Capture.ValueListedLots

    _G.MerchantMasterLedgerDB = { schema = 1, stats = { chars = {} } }
    _G.MerchantMasterDB = {
        chars = {
            ["Normal-Horde-Forever-Main"] = { name = "Main", economy = "Normal-Horde", bags = {} },
            ["Normal-Horde-Forever-OwnAlt"] = { name = "OwnAlt", economy = "Normal-Horde", bags = {} },
        },
        itemIDs = {},
    }
    host.app = { charKey = "Normal-Horde-Forever-Main", char = _G.MerchantMasterDB.chars["Normal-Horde-Forever-Main"] }
    ns.Store.Init()

    -- AN-008: QueueWealthSnapshot records at most 1 error across multiple failing chunks, wraps done in safeCall, clears _snapshotRunning only in done
    local snapBagMap = {}
    for idx = 1, 60 do
        local nm = "Item" .. idx
        snapBagMap[nm] = 1
        _G.MerchantMasterDB.itemIDs[nm] = 50000 + idx
    end
    host.app.char.bags = snapBagMap
    local timerQueue = {}
    _G.C_Timer = { After = function(_, fn) timerQueue[#timerQueue + 1] = fn end }
    _G.GetMoney = function() return 10000 end
    ns.Capture.ValueWealthItem = function() error("synthetic chunk fault") end
    ns.Capture._snapshotSignature = nil
    ns.Capture._snapshotRunning = nil
    local okQ = pcall(ns.Capture.QueueWealthSnapshot, { force = true })
    check(okQ, "AN-008: async QueueWealthSnapshot catches slice fault")
    eq(ns.Capture._snapshotRunning, true, "AN-008: _snapshotRunning stays true until done finishes remaining chunks")
    while #timerQueue > 0 do
        local fn = table.remove(timerQueue, 1)
        fn()
    end
    eq(ns.Capture._snapshotRunning, nil, "AN-008: _snapshotRunning cleared in done after failed async run")
    eq(ns.Store.db.stats.errors.SNAPSHOT or 0, 1,
        "AN-008: multi-chunk snapshot failure records at most 1 SNAPSHOT error")
    check(not ns.Store.IsDisabled("SNAPSHOT"), "AN-008: single failed snapshot does not trip 5-error circuit breaker")

    -- AN-008: done() ValueListedLots error caught cleanly by safeCall without throwing on timer
    ns.Store.db.stats.errors.SNAPSHOT = nil
    ns.Capture.ValueWealthItem = function() return 100, "Test" end
    ns.Capture.ValueListedLots = function() error("synthetic listed fault") end
    ns.Capture._snapshotSignature = nil
    ns.Capture.QueueWealthSnapshot({ force = true })
    local doneOk = true
    while #timerQueue > 0 do
        local fn = table.remove(timerQueue, 1)
        local okStep = pcall(fn)
        if not okStep then doneOk = false end
    end
    check(doneOk, "AN-008: async done() error is caught by safeCall (no uncaught timer error)")
    eq(ns.Capture._snapshotRunning, nil, "AN-008: _snapshotRunning cleared on done() error")
    eq(ns.Store.db.stats.errors.SNAPSHOT or 0, 1,
        "AN-008: done() fault records 1 SNAPSHOT error")
    ns.Capture.ValueWealthItem = origValWealth
    ns.Capture.ValueListedLots = origValListed
    host.app.char.bags = {}
    ns.Store.db.stats.errors.SNAPSHOT = nil

    -- AN-009: Wealth backfill error inside immediate AND async stepJob resets bf.running so future non-forced schedules succeed
    _G.C_Timer = nil
    local savedSaveHist = ns.Store.SaveHistoricalIntradayPoint
    ns.Store.SaveHistoricalIntradayPoint = function() error("synthetic backfill fault") end
    ns.Store.db.snaps["Normal-Horde-Forever-Main"] = {
        [ns.Store.DayKey()] = { gold = 10000, items = 0, listed = 0, econ = "Normal-Horde" },
    }
    ns.Store.db.wealth["Normal-Horde-Forever-Main"] = {
        at = ns.Store.Now(), econ = "Normal-Horde",
        cats = { bags = {}, bank = {}, mail = {}, gear = {}, listed = {} },
    }
    local okBF1 = pcall(ns.Capture.ScheduleWealthHistoryBackfill, { immediate = true, force = true })
    eq(okBF1, false, "AN-009: immediate backfill re-raises synthetic fault")
    -- Test async stepJob error path too
    local bfTimers = {}
    _G.C_Timer = { After = function(_, fn) bfTimers[#bfTimers + 1] = fn end }
    local okSchedAsync, reasonAsync = ns.Capture.ScheduleWealthHistoryBackfill({ delay = 0 })
    check(okSchedAsync == true and reasonAsync ~= "already_scheduled",
        "AN-009: bf.running reset after immediate error so next non-forced schedule succeeds (got " .. tostring(reasonAsync) .. ")")
    while #bfTimers > 0 do
        local fn = table.remove(bfTimers, 1)
        fn()
    end
    ns.Store.SaveHistoricalIntradayPoint = savedSaveHist
    ns.Store.db.stats.errors.SNAPSHOT = nil
    local okSchedAfterAsync, reasonAfterAsync = ns.Capture.ScheduleWealthHistoryBackfill({ delay = 0 })
    check(okSchedAfterAsync == true and reasonAfterAsync ~= "already_scheduled",
        "AN-009: bf.running reset after async stepJob error so subsequent non-forced schedule is not stuck on already_scheduled (got " .. tostring(reasonAfterAsync) .. ")")
    while #bfTimers > 0 do
        local fn = table.remove(bfTimers, 1)
        fn()
    end
    _G.C_Timer = nil

    -- AN-010: PLAYER_MONEY repair & buyback advance ws3.lastMoney so playerMoney() does not double-book
    local curCash = 10000
    _G.GetMoney = function() return curCash end
    ns.Capture.OnEvent(nil, "PLAYER_MONEY") -- baseline ws3.lastMoney = 10000
    local durVal = 50
    _G.GetInventoryItemDurability = function() return durVal, 100 end
    _G.GetRepairAllCost = function() return 500 end
    _G.RepairAllItems = function() durVal = 100; curCash = curCash - 500 end
    _G.MerchantFrame = { IsShown = function() return true end }
    ns.Capture.InstallHooks()
    -- Seed a pending vendor buy that would wrongly consume a stale -500 delta if confirmRepair didn't advance ws3.lastMoney
    local buyMerch = function() end
    _G.BuyMerchantItem = buyMerch
    _G.GetMerchantItemLink = function() return "|Hitem:2447|h[Peacebloom]|h" end
    _G.GetMerchantItemInfo = function() return "Peacebloom", nil, 500, 1, 1, true end
    ns.Capture.InstallHooks()
    _G.BuyMerchantItem(1, 1)
    _G.RepairAllItems(false)
    ns.Capture.OnEvent(nil, "PLAYER_MONEY")
    local todayRows = (ns.Store.db.days[ns.Store.DayKey()] and ns.Store.db.days[ns.Store.DayKey()].r) or {}
    local repairCnt, vbuyCnt = 0, 0
    for _, r in ipairs(todayRows) do
        if r.type == "REPAIR" then repairCnt = repairCnt + 1 end
        if r.type == "VENDOR_BUY" then vbuyCnt = vbuyCnt + 1 end
    end
    eq(repairCnt, 1, "AN-010: confirmRepair records 1 REPAIR transaction")
    eq(vbuyCnt, 0, "AN-010: confirmRepair advances ws3.lastMoney so playerMoney() does NOT double-book VENDOR_BUY")

    -- AN-015: queuePost nil-safe when C_AuctionHouse == nil, legacy _G.PickupContainerItem fallback, deterministic destroyItems
    _G.C_Container = nil
    _G.GetContainerItemID = function(bag, slot) if bag == 0 and slot == 3 then return 2447 end end
    _G.GetContainerItemInfo = function(bag, slot) if bag == 0 and slot == 3 then return nil, 4, nil, nil, nil, nil, "|Hitem:2447|h[Peacebloom]|h" end end
    _G.PickupContainerItem = function() end
    _G.SellCursorItem = function() end
    _G.GetCursorInfo = function() return nil end
    ns.Capture.InstallHooks()
    _G.PickupContainerItem(0, 3)
    _G.SellCursorItem()
    curCash = curCash + 40
    ns.Capture.OnEvent(nil, "PLAYER_MONEY")
    local vsellFound = false
    for _, r in ipairs((ns.Store.db.days[ns.Store.DayKey()] and ns.Store.db.days[ns.Store.DayKey()].r) or {}) do
        if r.type == "VENDOR_SELL" and r.itemID == 2447 and r.qty == 4 then vsellFound = true end
    end
    check(vsellFound, "AN-015: legacy _G.PickupContainerItem fallback populates cursorItem for SellCursorItem")

    -- AN-015: destroyItems deterministically chooses valid DE armor/weapon over consumable and sorts gained by itemID
    local bagStep = 1
    _G.C_Container = {
        GetContainerNumSlots = function(bag) return bag == 0 and 4 or 0 end,
        GetContainerItemInfo = function(bag, slot)
            if bag ~= 0 then return nil end
            if bagStep == 1 then
                if slot == 1 then return { itemID = 1001, stackCount = 1 } end -- consumable (lower ID)
                if slot == 2 then return { itemID = 2002, stackCount = 1 } end -- green weapon (valid DE source!)
            else
                if slot == 1 then return { itemID = 11178, stackCount = 1 } end -- shard
                if slot == 2 then return { itemID = 10940, stackCount = 2 } end -- dust (lower ID)
            end
            return nil
        end,
    }
    _G.C_Item = {
        GetItemInfoInstant = function(id)
            if id == 1001 then return id, "Consumable", "Potion", "", 0, 0, 0 end -- classID 0
            if id == 2002 then return id, "Weapon", "Daggers", "", 0, 2, 15 end -- classID 2 (Weapon)
            return id
        end,
        GetItemInfo = function(id)
            if id == 1001 then return "Potion", nil, 1, 1, 1, "Consumable", "Potion", 20, "", 0, 0, 0, 0 end
            if id == 2002 then return "Green Dagger", nil, 2, 20, 1, "Weapon", "Daggers", 1, "", 0, 0, 2, 15 end
        end,
    }
    ns.Store.AddBasis("Normal-Horde", 2002, 1, 1000)
    ns.Capture.OnEvent(nil, "UNIT_SPELLCAST_SUCCEEDED", "player", "cast1", 13262)
    bagStep = 2
    ns.Capture.OnEvent(nil, "BAG_UPDATE_DELAYED")
    local deBroken, deRecvOrder = nil, {}
    for _, r in ipairs((ns.Store.db.days[ns.Store.DayKey()] and ns.Store.db.days[ns.Store.DayKey()].r) or {}) do
        if r.type == "DISENCHANT_BROKEN" then deBroken = r end
        if r.type == "DISENCHANT_RECEIVE" then deRecvOrder[#deRecvOrder + 1] = r.itemID end
    end
    check(deBroken ~= nil and deBroken.itemID == 2002, "AN-015: destroyItems prefers valid DE Weapon (2002) over lower-ID Consumable (1001)")
    check(#deRecvOrder == 2 and deRecvOrder[1] == 10940 and deRecvOrder[2] == 11178,
        "AN-015: destroyItems processes gained DE outputs in deterministic sorted itemID order")

    -- AN-016: Own-alt trade sets boolean internal = true on MONEY_TRANSFER, TRADE_BUY, and TRADE_SELL
    local invCount = 10
    _G.C_Item = { GetItemCount = function() return invCount end }
    _G.GetItemCount = function() return invCount end
    _G.UnitName = function(u) return u == "NPC" and "OwnAlt" or "Main" end
    _G.GetPlayerTradeMoney = function() return 1000 end
    _G.GetTargetTradeMoney = function() return 0 end
    _G.GetNumTradeSlots = function() return 0 end
    _G.GetTradePlayerItemInfo = function() return nil end
    _G.GetTradePlayerItemLink = function() return nil end
    _G.GetTradeTargetItemInfo = function() return nil end
    _G.GetTradeTargetItemLink = function() return nil end
    ns.Capture.OnEvent(nil, "TRADE_SHOW")
    ns.Capture.OnEvent(nil, "TRADE_MONEY_CHANGED")
    ns.Capture.OnEvent(nil, "TRADE_ACCEPT_UPDATE", 1, 1)
    curCash = curCash - 1000
    ns.Capture.OnEvent(nil, "UI_INFO_MESSAGE", 0, "Trade complete.")
    local mtRow
    for _, r in ipairs((ns.Store.db.days[ns.Store.DayKey()] and ns.Store.db.days[ns.Store.DayKey()].r) or {}) do
        if r.type == "MONEY_TRANSFER" and r.where == "Trade" then mtRow = r end
    end
    check(mtRow ~= nil and mtRow.extra.internal == true, "AN-016: own-alt MONEY_TRANSFER stamps boolean internal == true (not charKey string)")

    -- Own-alt item trade (TRADE_BUY + TRADE_SELL)
    _G.GetPlayerTradeMoney = function() return 0 end
    _G.GetTargetTradeMoney = function() return 0 end
    _G.GetNumTradeSlots = function() return 1 end
    _G.GetTradePlayerItemInfo = function(i) if i == 1 then return "Silk Cloth", nil, 2 end end
    _G.GetTradePlayerItemLink = function(i) if i == 1 then return "|Hitem:4306|h[Silk Cloth]|h" end end
    _G.GetTradeTargetItemInfo = function(i) if i == 1 then return "Peacebloom", nil, 3 end end
    _G.GetTradeTargetItemLink = function(i) if i == 1 then return "|Hitem:2447|h[Peacebloom]|h" end end
    ns.Capture.OnEvent(nil, "TRADE_SHOW")
    ns.Capture.OnEvent(nil, "TRADE_PLAYER_ITEM_CHANGED", 1)
    ns.Capture.OnEvent(nil, "TRADE_TARGET_ITEM_CHANGED", 1)
    ns.Capture.OnEvent(nil, "TRADE_ACCEPT_UPDATE", 1, 1)
    ns.Capture.OnEvent(nil, "UI_INFO_MESSAGE", 0, "Trade complete.")
    local tbRow, tsRow
    for _, r in ipairs((ns.Store.db.days[ns.Store.DayKey()] and ns.Store.db.days[ns.Store.DayKey()].r) or {}) do
        if r.type == "TRADE_BUY" and r.itemID == 2447 then tbRow = r end
        if r.type == "TRADE_SELL" and r.itemID == 4306 then tsRow = r end
    end
    check(tbRow ~= nil and tbRow.extra.internal == true, "AN-016: own-alt TRADE_BUY stamps boolean internal == true")
    check(tsRow ~= nil and tsRow.extra.internal == true, "AN-016: own-alt TRADE_SELL stamps boolean internal == true")

    _G.MerchantMasterLedgerDB = origLedger
    _G.MerchantMasterDB = origHostDB
    host.app = origApp
    _G.C_Timer = origTimer
    _G.GetMoney = origMoney
    _G.C_AuctionHouse = origCAH
    _G.C_Container = origCContainer
    _G.PickupContainerItem = origPickup
    _G.SellCursorItem = origSellCursor
    _G.GetCursorInfo = origCursorInfo
    _G.MerchantFrame = origMerchant
    _G.GetRepairAllCost = origRepairCost
    _G.RepairAllItems = origRepairAll
    _G.GetInventoryItemDurability = origDurability
    _G.C_Item = origCItem
    _G.GetItemInfo = origGetItemInfo
    _G.GetItemInfoInstant = origGetItemInfoInst
    _G.UnitName = origUnitName
    _G.GetPlayerTradeMoney = origGetPlayerTradeMoney
    _G.GetTargetTradeMoney = origGetTargetTradeMoney
    _G.GetNumTradeSlots = origGetNumTradeSlots
    _G.GetTradePlayerItemInfo = origGetTradePlayerItemInfo
    _G.GetTradePlayerItemLink = origGetTradePlayerItemLink
    _G.GetTradeTargetItemInfo = origGetTradeTargetItemInfo
    _G.GetTradeTargetItemLink = origGetTradeTargetItemLink
    _G.GetItemCount = origGetItemCount
    ns.Capture.ValueWealthItem = origValWealth
    ns.Capture.ValueListedLots = origValListed
    ns.Store.Init()
    ns.Capture.InstallHooks()
end

-- P1 Performance Regressions: AN-023, AN-024 PLAYER_LOGOUT, AN-026, AN-027, AN-028, AN-031
do
    local origLedger = _G.MerchantMasterLedgerDB
    local origHostDB = _G.MerchantMasterDB
    local origApp = host.app
    local origTimer = _G.C_Timer
    local origMoney = _G.GetMoney
    local origCAH = _G.C_AuctionHouse
    local origDurability = _G.GetInventoryItemDurability
    local origRepairAll = _G.RepairAllItems
    local origRepairCost = _G.GetRepairAllCost
    local origTrainerNum = _G.GetNumTrainerServices
    local origTrainerInfo = _G.GetTrainerServiceInfo
    local origTrainerCost = _G.GetTrainerServiceCost
    local origTrainerSvc = host.TrainerServices
    local origAHChan = host.AHChannel
    local origMS = host.MarketScan
    local origCancelEng = host.AHCancelEngine
    local origValWealth = ns.Capture.ValueWealthItem
    local origValListed = ns.Capture.ValueListedLots
    local origPackRows = ns.Store.PackRows
    local origDeriveEcon = ns.Store.DeriveEcon
    local origGetItemCount = _G.GetItemCount
    local origCItem = _G.C_Item
    local origInboxNum = _G.GetInboxNumItems
    local origInboxHdr = _G.GetInboxHeaderInfo
    local origInboxInv = _G.GetInboxInvoiceInfo
    local origInboxItm = _G.GetInboxItem
    local origInboxLnk = _G.GetInboxItemLink
    local origScanCur = ns.Inventory.ScanCurrentChar

    local tNow = 1796000000
    local origTime = _G.time
    _G.time = function() return tNow end
    local curGold = 50000
    _G.GetMoney = function() return curGold end
    _G.C_Timer = nil
    _G.MerchantMasterLedgerDB = { schema = 1, stats = { chars = {} } }
    host.app = {
        charKey = "Normal-Horde-Forever-PerfHero",
        char = {
            name = "PerfHero",
            economy = "Normal-Horde",
            bags = { ["Peacebloom"] = 5 },
            bank = {},
            mail = {},
            gear = {},
        },
    }
    _G.MerchantMasterDB = {
        itemIDs = { ["Peacebloom"] = 2447 },
        priceSource = "ah",
        lastRefreshAt = tNow,
        chars = {
            ["Normal-Horde-Forever-PerfHero"] = host.app.char,
            ["Normal-Horde-Forever-PerfAlt"] = { name = "PerfAlt", economy = "Normal-Horde" },
        },
    }
    ns.Store.Init()
    ns.Capture.InstallHooks()

    -- AN-023: QueueWealthSnapshot deduplicates unchanged state across Store.version bumps from SaveSnapshot
    local valCalls = 0
    ns.Capture.ValueWealthItem = function() valCalls = valCalls + 1; return 100, "AH Market" end
    ns.Capture.ValueListedLots = function() return 0, 0, {} end
    ns.Capture._snapshotSignature = nil
    ns.Capture.QueueWealthSnapshot()
    local verAfter1 = ns.Store.version
    eq(valCalls, 1, "AN-023: first QueueWealthSnapshot values items once")
    ns.Capture.QueueWealthSnapshot()
    eq(valCalls, 1, "AN-023: second unchanged QueueWealthSnapshot deduplicates (not defeated by SaveSnapshot Store.version bump)")
    eq(ns.Store.version, verAfter1, "AN-023: deduplicated QueueWealthSnapshot skips redundant SaveSnapshot")
    ns.Store.Append({ type = "AH_BUY", itemID = 2447, qty = 1, unit = 100, total = -100, where = "AH" })
    ns.Capture.QueueWealthSnapshot()
    eq(valCalls, 2, "AN-023: accountingVersion change invalidates snapshot signature and runs valuation")
    ns.Capture.QueueWealthSnapshot({ force = true })
    eq(valCalls, 3, "AN-023: force=true bypasses snapshot deduplication")

    -- AN-024: PLAYER_LOGOUT strips ARCHIVE_DAY aliases & itemMeta while preserving archivedRoll/archivedLoot
    ns.Store.Append({ type = "AH_BUY", itemID = 765, qty = 3, unit = 50, total = -150, time = tNow - 3 * 86400, where = "AH" })
    ns.Store.AddLoot(765, "Mob", "Barrens", 2, { time = tNow - 3 * 86400 })
    check(ns.Store.PruneBefore(ns.Store.DayKey(tNow)).ok, "AN-024 logout setup: PruneBefore creates archive aliases")
    check(ns.Store.db.roll[ns.Store.ARCHIVE_DAY] == ns.Store.db.archivedRoll, "AN-024 logout setup: roll ARCHIVE_DAY aliased before logout")
    ns.Capture.OnEvent(nil, "PLAYER_LOGOUT")
    check(ns.Store.db.roll[ns.Store.ARCHIVE_DAY] == nil and ns.Store.db.loot[ns.Store.ARCHIVE_DAY] == nil and ns.Store.db.itemMeta == nil,
        "AN-024: PLAYER_LOGOUT strips duplicate ARCHIVE_DAY aliases and itemMeta before SavedVariables flush")
    check(ns.Store.db.archivedRoll["Normal-Horde-Forever-PerfHero"][765].bought == 3 and ns.Store.db.archivedLoot["Normal-Horde-Forever-PerfHero"]["765|Mob|Barrens"] == 2,
        "AN-024: PLAYER_LOGOUT retains archivedRoll and archivedLoot data")
    ns.Store.Init()
    check(ns.Store.db.roll[ns.Store.ARCHIVE_DAY] == ns.Store.db.archivedRoll and ns.Store.db.loot[ns.Store.ARCHIVE_DAY] == ns.Store.db.archivedLoot,
        "AN-024: Store.Init restores ARCHIVE_DAY aliases after logout")

    -- AN-026: confirmBuyerInvoices leaves packed past day unpacked (day.r, day.s=nil) with 0 PackRows calls and invalidates once per touched day
    local pastTs = tNow - 3600 * 12
    local pastDay = ns.Store.DayKey(tNow - 86400)
    local pastRows = {
        { time = tNow - 7200, char = host.app.charKey, econ = "Normal-Horde", type = "AH_BUY", itemID = 2447, qty = 2, unit = 100, total = -200, where = "AH", extra = { eid = "b1" } },
        { time = tNow - 7100, char = host.app.charKey, econ = "Normal-Horde", type = "AH_BUY", itemID = 2447, qty = 3, unit = 100, total = -300, where = "AH", extra = { eid = "b2" } },
    }
    ns.Store.db.days[pastDay] = { s = ns.Store.PackRows(pastRows) }
    local packCalls = 0
    ns.Store.PackRows = function(r) packCalls = packCalls + 1; return origPackRows(r) end
    local invQty2447 = 0
    _G.C_Item = { GetItemCount = function(id) return id == 2447 and invQty2447 or 0 end }
    _G.GetItemCount = function(id) return id == 2447 and invQty2447 or 0 end
    _G.GetInboxNumItems = function() return 2, 2 end
    _G.GetInboxHeaderInfo = function(i) return nil, nil, "Auction House", "Auction won: Peacebloom", 0, 0, 30, 1, false, false end
    _G.GetInboxInvoiceInfo = function(i)
        if i == 1 then return "buyer", "Peacebloom", "SellerAlpha", 200, 200, 0, 0, 0, 0, 0, 2 end
        if i == 2 then return "buyer", "Peacebloom", "SellerBeta", 300, 300, 0, 0, 0, 0, 0, 3 end
    end
    _G.GetInboxItem = function(i, s)
        if s == 1 then return "Peacebloom", 2447, nil, i == 1 and 2 or 3 end
    end
    _G.GetInboxItemLink = function(i, s) if s == 1 then return "|Hitem:2447|h[Peacebloom]|h" end end
    ns.Capture._preTakeMail(1)
    ns.Capture._preTakeMail(2)
    invQty2447 = 5
    local verPreBuyer = ns.Store.version
    ns.Capture.OnEvent(nil, "BAG_UPDATE_DELAYED")
    ns.Store.PackRows = origPackRows
    eq(packCalls, 0, "AN-026: confirmBuyerInvoices does not call Store.PackRows during BAG_UPDATE_DELAYED")
    check(ns.Store.db.days[pastDay].s == nil and type(ns.Store.db.days[pastDay].r) == "table",
        "AN-026: confirmBuyerInvoices leaves touched packed day unpacked (day.r, day.s=nil)")
    eq(ns.Store.db.days[pastDay].r[1].extra.seller, "SellerAlpha", "AN-026: 1st won auction seller stamped")
    eq(ns.Store.db.days[pastDay].r[2].extra.seller, "SellerBeta", "AN-026: 2nd won auction seller stamped")
    check(ns.Store.version == verPreBuyer + 1, "AN-026: confirmBuyerInvoices calls InvalidateDayCache once per touched day (version bumped once)")

    -- AN-027: ITEM_SEARCH_RESULTS_ADDED incremental O(K) high-water, automated MarketScan/AHCancelEngine skip, lazy PlaceBid resolution
    local resultCalls = 0
    local numResults = 50
    _G.C_AuctionHouse = {
        GetNumItemSearchResults = function() return numResults end,
        GetItemSearchResultInfo = function(ik, i)
            resultCalls = resultCalls + 1
            return { auctionID = 50000 + i, itemKey = ik, itemID = ik.itemID, quantity = 1, buyoutAmount = 1000 + i }
        end,
        PlaceBid = function() return true end,
    }
    host.AHChannel = { GetOwner = function() return nil end }
    host.MarketScan = nil
    host.AHCancelEngine = nil
    ns.Capture.InstallHooks()
    ns.Capture.OnEvent(nil, "AUCTION_HOUSE_CLOSED")
    local ik27 = { itemID = 4306 }
    ns.Capture.OnEvent(nil, "ITEM_SEARCH_RESULTS_UPDATED", ik27)
    eq(resultCalls, 50, "AN-027: initial UPDATED scans 1..50 (50 calls)")
    numResults = 100
    ns.Capture.OnEvent(nil, "ITEM_SEARCH_RESULTS_ADDED", ik27)
    eq(resultCalls, 100, "AN-027: ADDED page 2 scans only 51..100 (100 total calls, O(K))")
    numResults = 150
    ns.Capture.OnEvent(nil, "ITEM_SEARCH_RESULTS_ADDED", ik27)
    eq(resultCalls, 150, "AN-027: ADDED page 3 scans only 101..150 (150 total calls, not 300)")

    -- Automated MarketScan / AHCancelEngine skips eager scan, while lazy PlaceBid still resolves from lastSearchedItemKey
    ns.Capture.OnEvent(nil, "AUCTION_HOUSE_CLOSED")
    resultCalls = 0
    numResults = 40
    local chanOwner = "market_scan"
    host.AHChannel = { GetOwner = function() return chanOwner end }
    ns.Capture.OnEvent(nil, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 7067 })
    eq(resultCalls, 0, "AN-027: automated MarketScan query skips eager GetItemSearchResultInfo scan")
    chanOwner = "ah_undercut"
    ns.Capture.OnEvent(nil, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 7067 })
    eq(resultCalls, 0, "AN-027: automated AHCancelEngine query skips eager GetItemSearchResultInfo scan")
    eq(ns.Capture.auctionCache[50015], nil, "AN-027: auction 50015 not eagerly cached during automated scan")
    _G.C_AuctionHouse.PlaceBid(50015, 1015)
    check(ns.Capture.auctionCache[50015] ~= nil and resultCalls > 0 and resultCalls <= 15,
        "AN-027: PlaceBid cache miss lazily resolves auction 50015 from lastSearchedItemKey")
    ns.Capture.OnEvent(nil, "AUCTION_HOUSE_PURCHASE_COMPLETED", 50015)
    local foundLazyBuy = false
    for _, r in ipairs((ns.Store.db.days[ns.Store.DayKey()] and ns.Store.db.days[ns.Store.DayKey()].r) or {}) do
        if r.type == "AH_BUY" and r.itemID == 7067 and r.total == -1015 then foundLazyBuy = true end
    end
    check(foundLazyBuy, "AN-027: lazy PlaceBid resolution records AH_BUY accurately on purchase completion")

    -- AN-028: (a) debounced PLAYER_EQUIPMENT_CHANGED, (b) zero durability calls on non-repair PLAYER_MONEY, (c) TrainerServices.IsScanning gate
    local equipTimers = {}
    _G.C_Timer = { After = function(d, fn) equipTimers[#equipTimers + 1] = { delay = d, fn = fn } end }
    local equipScans = 0
    ns.Inventory.ScanCurrentChar = function() equipScans = equipScans + 1 end
    for slot = 1, 16 do ns.Capture.OnEvent(nil, "PLAYER_EQUIPMENT_CHANGED", slot) end
    eq(#equipTimers, 1, "AN-028: 16x PLAYER_EQUIPMENT_CHANGED burst queues only 1 debounced timer")
    eq(equipTimers[1].delay, 0.15, "AN-028: PLAYER_EQUIPMENT_CHANGED debounce uses 0.15s delay")
    eq(equipScans, 0, "AN-028: no synchronous ScanCurrentChar during outfit swap burst")
    equipTimers[1].fn()
    eq(equipScans, 1, "AN-028: debounced timer runs ScanCurrentChar once")
    _G.C_Timer = nil
    ns.Inventory.ScanCurrentChar = origScanCur

    local durCalls, durVal28 = 0, 60
    _G.GetInventoryItemDurability = function() durCalls = durCalls + 1; return durVal28, 100 end
    ns.Capture.OnEvent(nil, "UPDATE_INVENTORY_DURABILITY")
    check(durCalls == 19, "AN-028: UPDATE_INVENTORY_DURABILITY refreshes durability baseline (19 slots)")
    durCalls = 0
    curGold = curGold + 500
    ns.Capture.OnEvent(nil, "PLAYER_MONEY")
    curGold = curGold - 200
    ns.Capture.OnEvent(nil, "PLAYER_MONEY")
    eq(durCalls, 0, "AN-028: non-repair PLAYER_MONEY calls GetInventoryItemDurability 0 times")
    _G.GetRepairAllCost = function() return 300 end
    _G.RepairAllItems = function() durVal28 = 100; curGold = curGold - 300 end
    ns.Capture.InstallHooks()
    ns.Capture.OnEvent(nil, "MERCHANT_SHOW")
    check(durCalls == 19, "AN-028: MERCHANT_SHOW refreshes durability baseline")
    _G.RepairAllItems(false)
    ns.Capture.OnEvent(nil, "PLAYER_MONEY")
    local sawRep28 = false
    for _, r in ipairs((ns.Store.db.days[ns.Store.DayKey()] and ns.Store.db.days[ns.Store.DayKey()].r) or {}) do
        if r.type == "REPAIR" and r.total == -300 then sawRep28 = true end
    end
    check(sawRep28, "AN-028: repair still confirms cleanly using MERCHANT_SHOW/UPDATE_INVENTORY_DURABILITY baseline")

    local trainerScanCalls = 0
    local trainerScanning = false
    host.TrainerServices = { IsScanning = function() return trainerScanning end }
    _G.GetNumTrainerServices = function() trainerScanCalls = trainerScanCalls + 1; return 2 end
    _G.GetTrainerServiceInfo = function(i) return "Spell " .. i, "", "available" end
    _G.GetTrainerServiceCost = function(i) return i * 100 end
    ns.Capture.OnEvent(nil, "TRAINER_SHOW")
    eq(trainerScanCalls, 1, "AN-028: TRAINER_SHOW caches trainer services when not scanning")
    trainerScanning = true
    ns.Capture.OnEvent(nil, "TRAINER_UPDATE")
    ns.Capture.OnEvent(nil, "TRAINER_SHOW")
    eq(trainerScanCalls, 1, "AN-028: TRAINER_SHOW/TRAINER_UPDATE skipped while TrainerServices.IsScanning() is true")

    -- AN-031: ownAlt pre-indexed memo avoids repeated 7-table scans across distinct strangers & invalidates on char additions
    ns.Capture.InvalidateOwnAltCache()
    local altDeriveCalls = 0
    ns.Store.DeriveEcon = function(c, fb)
        if c ~= host.app.charKey then altDeriveCalls = altDeriveCalls + 1 end
        return origDeriveEcon(c, fb)
    end
    _G.GetInboxInvoiceInfo = function() return nil end
    _G.GetInboxItem = function(_, s) if s == 1 then return "Peacebloom", 2447, nil, 1 end end
    _G.GetInboxItemLink = function(_, s) if s == 1 then return "|Hitem:2447|h[Peacebloom]|h" end end
    for sIdx = 1, 20 do
        local senderName = "StrangerPlayer" .. tostring(sIdx)
        _G.GetInboxHeaderInfo = function() return nil, nil, senderName, "Hi", 0, 0, 30, 1, false, false, false, true, false end
        ns.Capture._preTakeMail(1)
    end
    local callsAfter20 = altDeriveCalls
    check(callsAfter20 > 0, "AN-031: initial ownAlt index build inspects alt keys once")
    for sIdx = 21, 40 do
        local senderName = "StrangerPlayer" .. tostring(sIdx)
        _G.GetInboxHeaderInfo = function() return nil, nil, senderName, "Hi", 0, 0, 30, 1, false, false, false, true, false end
        ns.Capture._preTakeMail(1)
    end
    eq(altDeriveCalls, callsAfter20,
        "AN-031: ownAlt cache handles 20 additional distinct non-alt senders with 0 extra 7-table scans")
    -- Adding a brand-new alt to MerchantMasterDB.chars immediately invalidates ownAlt cache
    _G.MerchantMasterDB.chars["Normal-Horde-Forever-BrandNewAlt"] = { name = "BrandNewAlt", economy = "Normal-Horde" }
    _G.GetInboxHeaderInfo = function() return nil, nil, "BrandNewAlt", "Internal", 0, 0, 30, 1, false, false, false, true, false end
    local qBeforeAlt = #(ns.Capture._pendingMailTakeQueue or {})
    ns.Capture._preTakeMail(1)
    check(altDeriveCalls > callsAfter20, "AN-031: adding a character to MerchantMasterDB.chars invalidates ownAlt cache")
    -- Since BrandNewAlt is now ownAlt, isPlayerItemMail returns false -> no new pendingMailTakeQueue entry added!
    eq(#(ns.Capture._pendingMailTakeQueue or {}), qBeforeAlt, "AN-031: newly added alt immediately recognized by ownAlt")
    ns.Store.DeriveEcon = origDeriveEcon

    _G.time = origTime
    _G.MerchantMasterLedgerDB = origLedger
    _G.MerchantMasterDB = origHostDB
    host.app = origApp
    _G.C_Timer = origTimer
    _G.GetMoney = origMoney
    _G.C_AuctionHouse = origCAH
    _G.GetInventoryItemDurability = origDurability
    _G.RepairAllItems = origRepairAll
    _G.GetRepairAllCost = origRepairCost
    _G.GetNumTrainerServices = origTrainerNum
    _G.GetTrainerServiceInfo = origTrainerInfo
    _G.GetTrainerServiceCost = origTrainerCost
    host.TrainerServices = origTrainerSvc
    host.AHChannel = origAHChan
    host.MarketScan = origMS
    host.AHCancelEngine = origCancelEng
    ns.Capture.ValueWealthItem = origValWealth
    ns.Capture.ValueListedLots = origValListed
    ns.Store.PackRows = origPackRows
    _G.GetItemCount = origGetItemCount
    _G.C_Item = origCItem
    _G.GetInboxNumItems = origInboxNum
    _G.GetInboxHeaderInfo = origInboxHdr
    _G.GetInboxInvoiceInfo = origInboxInv
    _G.GetInboxItem = origInboxItm
    _G.GetInboxItemLink = origInboxLnk
    ns.Inventory.ScanCurrentChar = origScanCur
    ns.Store.Init()
    ns.Capture.InstallHooks()
end

-- Phase 3 Capture Regressions: AN-043-Cap, AN-044, AN-045-Cap, AN-056-StoreCap
do
    local origLedger = _G.MerchantMasterLedgerDB
    local origHostDB = _G.MerchantMasterDB
    local origApp = host.app
    local origTime = _G.time
    local origMoney = _G.GetMoney
    local origTimer = _G.C_Timer
    local origCAH = _G.C_AuctionHouse
    local origCItem = _G.C_Item
    local origGetItemInfo = _G.GetItemInfo
    local origGetItemCount = _G.GetItemCount
    local origInboxNum = _G.GetInboxNumItems
    local origInboxHdr = _G.GetInboxHeaderInfo
    local origInboxInv = _G.GetInboxInvoiceInfo
    local origInboxItm = _G.GetInboxItem
    local origInboxLnk = _G.GetInboxItemLink
    local origCodPay = _G.COD_PAYMENT
    local origDynCut = host.GetDynamicAHCut
    local origBuyMerch = _G.BuyMerchantItem
    local origCMerch = _G.C_MerchantFrame
    local origMerchInfo = _G.GetMerchantItemInfo
    local origMerchLink = _G.GetMerchantItemLink
    local origMerchCostInfo = _G.GetMerchantItemCostInfo
    local origMerchCostItem = _G.GetMerchantItemCostItem
    local origPricing = host.Pricing
    local origGetMkt = host.GetItemMarketPrice
    local origGetCan = host.GetCanonicalItemPrice
    local origCurEconInfo = host.CurrentEconomyInfo
    local origDetect = host.DetectActiveEconomy
    local origCombat = _G.InCombatLockdown

    local tNow = os.time({ year = 2026, month = 11, day = 22, hour = 11, min = 30, sec = 0 })
    local curGold = 500000
    local ECON = "Normal-Horde"
    local CHAR = "Normal-Horde-Forever-CapP3"
    local ALT = "Normal-Horde-Forever-AltP3"
    _G.time = function() return tNow end
    _G.GetMoney = function() return curGold end
    _G.C_Timer = nil
    _G.InCombatLockdown = function() return false end
    _G.MerchantMasterLedgerDB = {}
    _G.MerchantMasterDB = {
        chars = {
            [CHAR] = { name = "CapP3", economy = ECON, money = 500000 },
            [ALT] = { name = "AltP3", economy = ECON, money = 320000 },
        },
        itemIDs = { ["Silk Cloth"] = 4306, ["Peacebloom"] = 2447, ["Linen Cloth"] = 2589 },
        ahPrices = { ["Normal-Alliance"] = { [4306] = { price = 1234, qty = 5 } } },
    }
    host.app = { charKey = CHAR, char = _G.MerchantMasterDB.chars[CHAR] }
    host.DetectActiveEconomy = function() return ECON end
    ns.Store.Init()

    -- 1. AN-043-Cap + AN-044(c): PostItem bid-only (buyout=0, bid=5000) & confirmPost preserves Blizzard API p.deposit
    local bagCounts = { [4306] = 10, [2447] = 5 }
    _G.GetItemCount = function(id) return bagCounts[id] or 0 end
    _G.C_Item = nil
    _G.GetItemInfo = nil
    _G.C_AuctionHouse = {
        PostItem = function() return false end,
        ConfirmPostItem = function() end,
        CalculateItemDeposit = function() return 150 end,
        PlaceBid = function() end,
        CancelAuction = function() end,
        GetCancelCost = function() return 0 end,
        GetOwnedAuctionInfo = function(aid)
            if aid == 8801 then return { auctionID = 8801, itemKey = { itemID = 4306 }, quantity = 3, unitPrice = 0, buyoutAmount = 3000, bidAmount = 0 } end
            return nil
        end,
        GetAuctionInfoByID = function(aid)
            if aid == 8802 then return { auctionID = 8802, itemKey = { itemID = 4306 }, quantity = 5, totalNumberOfOwners = 3, buyoutAmount = 2000 } end
            return nil
        end,
    }
    ns.Capture.InstallHooks()
    local rowsBeforePost = #(ns.Store.db.days[ns.Store.DayKey(tNow)] and ns.Store.db.days[ns.Store.DayKey(tNow)].r or {})
    _G.C_AuctionHouse.PostItem({ itemID = 4306 }, 2, 1, 5000, 0) -- bid-only: buyout=0, bid=5000
    -- Concurrent spend drops curGold by 900c while exact API deposit was 150c -> confirmPost MUST keep 150c!
    curGold = curGold - 900
    ns.Capture.OnEvent(nil, "AUCTION_HOUSE_AUCTION_CREATED", 8801)
    local dayRows = ns.Store.db.days[ns.Store.DayKey(tNow)].r
    local postRow = dayRows[rowsBeforePost + 1]
    check(postRow and postRow.type == "AH_POST", "AN-043/AN-044(c): bid-only PostItem recorded AH_POST")
    eq(postRow.unit, 5000, "AN-043: PostItem with buyout=0 falls back to bid=5000 (no 0-truthiness)")
    eq(postRow.total, -150, "AN-044(c): confirmPost preserves positive Blizzard API deposit (150c) over concurrent spend delta (900c)")

    -- 2. AN-043-Cap CancelAuction unitPrice=0 falls back to buyoutAmount/qty
    _G.C_AuctionHouse.CancelAuction(8801)
    local pc8801 = ns.Capture.pendingCancels[8801]
    check(pc8801 and pc8801.qty == 3 and pc8801.unitPrice == 1000,
        "AN-043: CancelAuction with unitPrice=0 computes unit=buyoutAmount/qty (1000c, got " .. tostring(pc8801 and pc8801.unitPrice) .. ")")

    -- 3. AN-044(b): PlaceBid clamps totalNumberOfOwners > 1 multi-owner bucket to qty=1 even on cold item cache
    _G.C_AuctionHouse.PlaceBid(8802, 2000)
    -- Trigger completion via AUCTION_HOUSE_PURCHASE_COMPLETED
    local rBeforeBid = #ns.Store.db.days[ns.Store.DayKey(tNow)].r
    curGold = curGold - 2000
    ns.Capture.OnEvent(nil, "AUCTION_HOUSE_PURCHASE_COMPLETED", 8802)
    ns.Capture.OnEvent(nil, "PLAYER_MONEY")
    local buyRow = ns.Store.db.days[ns.Store.DayKey(tNow)].r[rBeforeBid + 1]
    check(buyRow and buyRow.type == "AH_BUY" and buyRow.qty == 1 and buyRow.unit == 2000,
        "AN-044(b): PlaceBid clamps totalNumberOfOwners>1 bucket to qty=1 on cold item cache (got qty=" .. tostring(buyRow and buyRow.qty) .. ")")

    -- 4. AN-043-Cap + AN-044(d): Seller mail count=0/bid=0/buyout=10000 AND Neutral 15% AH cut with fee=0, dep>0
    host.GetDynamicAHCut = function() return 0.15 end
    local mailCash1 = 8700 -- 10000 gross - 1500 (15% Neutral fee) + 200 dep
    _G.GetInboxNumItems = function() return 1, 1 end
    _G.GetInboxHeaderInfo = function() return nil, nil, "Auction House", "Auction successful: Silk Cloth", mailCash1, 0, 30, 0, false, false end
    _G.GetInboxInvoiceInfo = function() return "seller", "Silk Cloth", "NeutralBuyer", 0, 0, 200, 0, 0, 0, 0, 0 end
    _G.GetInboxItem = function() return nil end
    _G.GetInboxItemLink = function() return nil end
    local rBeforeNeut = #ns.Store.db.days[ns.Store.DayKey(tNow)].r
    ns.Capture._preTakeMail(1)
    mailCash1 = 0
    curGold = curGold + 8700
    ns.Capture.OnEvent(nil, "PLAYER_MONEY")
    local neutRow = ns.Store.db.days[ns.Store.DayKey(tNow)].r[rBeforeNeut + 1]
    check(neutRow and neutRow.type == "AH_SELL", "AN-044(d): Neutral AH seller mail recorded AH_SELL")
    eq(neutRow.qty, 1, "AN-043: seller invoice count=0 clamps to qty=1")
    eq(neutRow.extra.gross, 10000, "AN-044(d): Neutral 15% AH with fee=0, dep=200 estimates gross=10000 (not 8500)")
    eq(neutRow.extra.fee, 1500, "AN-044(d): Neutral 15% AH with fee=0, dep=200 estimates fee=1500 (not 0 or 5%)")
    host.GetDynamicAHCut = function() return 0.05 end

    -- 4b. AN-043-Cap: TakeInboxMoney cash recovery when bid=0, buyout=10000 (0-truthiness)
    _G.GetInboxHeaderInfo = function() return nil, nil, "Auction House", "Auction successful: Peacebloom", 0, 0, 30, 0, false, false end
    _G.GetInboxInvoiceInfo = function() return "seller", "Peacebloom", "BuyoutBuyer", 0, 10000, 100, 500, 0, 0, 0, 2 end
    local beforeRecGold = curGold
    curGold = curGold + 9600
    local rBeforeRec = #ns.Store.db.days[ns.Store.DayKey(tNow)].r
    ns.Capture._preTakeMail(1, nil, beforeRecGold)
    ns.Capture.OnEvent(nil, "PLAYER_MONEY")
    local recRow = ns.Store.db.days[ns.Store.DayKey(tNow)].r[rBeforeRec + 1]
    check(recRow and recRow.type == "AH_SELL" and recRow.extra.gross == 10000 and recRow.total == 9600,
        "AN-043: TakeInboxMoney recovery handles bid=0, buyout=10000 cleanly")

    -- 4c. AN-043-Cap: Buyer invoice with bid=0, buyout=4000 and count=0, attachedCount=2
    _G.GetInboxHeaderInfo = function() return nil, nil, "Auction House", "Auction won: Linen Cloth", 0, 0, 30, 1, false, false end
    _G.GetInboxInvoiceInfo = function() return "buyer", "Linen Cloth", "SellerX", 0, 4000, 0, 0, 0, 0, 0, 0 end
    _G.GetInboxItem = function(_, slot) if slot == 1 then return "Linen Cloth", 2589, nil, 2 end end
    _G.GetInboxItemLink = function(_, slot) if slot == 1 then return "|Hitem:2589|h[Linen Cloth]|h" end end
    local rBeforeBuyInv = #ns.Store.db.days[ns.Store.DayKey(tNow)].r
    ns.Capture._preTakeMail(1)
    bagCounts[2589] = (bagCounts[2589] or 0) + 2
    ns.Capture.OnEvent(nil, "BAG_UPDATE_DELAYED")
    local buyInvRow = ns.Store.db.days[ns.Store.DayKey(tNow)].r[rBeforeBuyInv + 1]
    check(buyInvRow and buyInvRow.type == "AH_BUY" and buyInvRow.qty == 2 and buyInvRow.total == -4000,
        "AN-043: buyer invoice with bid=0, buyout=4000 and count=0, attachedCount=2 records AH_BUY qty=2, total=-4000")

    -- 5. AN-044(a): confirmIncomingMail does NOT misclassify "Codex" / "Rockscale Cod" as COD_SELL, DOES match localized COD_PAYMENT
    _G.GetInboxInvoiceInfo = function() return nil end
    _G.GetInboxItem = function() return nil end
    _G.GetInboxItemLink = function() return nil end
    _G.COD_PAYMENT = "Nachnahme: %s"
    _G.GetInboxHeaderInfo = function() return nil, nil, "AltP3", "Codex of Insight", 5000, 0, 30, 0, false, false end
    local rBeforeCodex = #ns.Store.db.days[ns.Store.DayKey(tNow)].r
    ns.Capture._preTakeMail(1)
    curGold = curGold + 5000
    ns.Capture.OnEvent(nil, "PLAYER_MONEY")
    local codexRow = ns.Store.db.days[ns.Store.DayKey(tNow)].r[rBeforeCodex + 1]
    check(codexRow and codexRow.type == "MONEY_TRANSFER" and codexRow.extra.internal == true,
        "AN-044(a): alt mail subject 'Codex of Insight' records internal MONEY_TRANSFER (NOT fake COD_SELL)")

    _G.GetInboxHeaderInfo = function() return nil, nil, "Fisherman", "Rockscale Cod", 3000, 0, 30, 0, false, false end
    local rBeforeFish = #ns.Store.db.days[ns.Store.DayKey(tNow)].r
    ns.Capture._preTakeMail(1)
    curGold = curGold + 3000
    ns.Capture.OnEvent(nil, "PLAYER_MONEY")
    local fishRow = ns.Store.db.days[ns.Store.DayKey(tNow)].r[rBeforeFish + 1]
    check(fishRow and fishRow.type == "MONEY_TRANSFER" and fishRow.extra.internal == false,
        "AN-044(a): player mail subject 'Rockscale Cod' records external MONEY_TRANSFER (NOT fake COD_SELL)")

    _G.GetInboxHeaderInfo = function() return nil, nil, "GermanBuyer", "Nachnahme: Seidenstoff", 7500, 0, 30, 0, false, false end
    local rBeforeDeCod = #ns.Store.db.days[ns.Store.DayKey(tNow)].r
    ns.Capture._preTakeMail(1)
    curGold = curGold + 7500
    ns.Capture.OnEvent(nil, "PLAYER_MONEY")
    local deCodRow = ns.Store.db.days[ns.Store.DayKey(tNow)].r[rBeforeDeCod + 1]
    check(deCodRow and deCodRow.type == "COD_SELL" and deCodRow.total == 7500,
        "AN-044(a): localized _G.COD_PAYMENT prefix ('Nachnahme: ...') records COD_SELL")
    _G.COD_PAYMENT = origCodPay

    -- 6. AN-044(e): buyMerchant does NOT double-add info.currencyCosts or multiply favor by stacks^2, and guards secret currencyCosts
    _G.BuyMerchantItem = function() end
    _G.C_MerchantFrame = {
        GetItemInfo = function()
            return {
                name = "Favor Token", itemID = 4306, price = 0, stackCount = 1, hasExtendedCost = true,
                currencyID = 3402, currencyQuantity = 10,
                currencyCosts = { { currencyID = 3402, quantity = 10 } },
            }
        end,
    }
    _G.GetMerchantItemInfo = function() return "Favor Token", nil, 0, 1, nil, nil, nil, true end
    _G.GetMerchantItemLink = function() return "|Hitem:4306|h[Silk Cloth]|h" end
    _G.GetMerchantItemCostInfo = function() return 1 end
    _G.GetMerchantItemCostItem = function() return nil, 10, "|Hcurrency:3402|h", "Merchant's Favor", 3402 end
    ns.Capture.InstallHooks()
    local origCurrInfo = _G.C_CurrencyInfo
    _G.C_CurrencyInfo = nil
    ns.Capture.lastFavor = nil
    -- First call flushes any prior pendingFavorBuy and stages our 3-stack favor buy (p.favorCost = 30, NOT 120)
    _G.BuyMerchantItem(1, 3)
    local rBeforeFav = #ns.Store.db.days[ns.Store.DayKey(tNow)].r
    -- Second call flushes the staged 3-stack pendingFavorBuy using its computed p.favorCost directly
    _G.BuyMerchantItem(1, 1)
    local favRow = ns.Store.db.days[ns.Store.DayKey(tNow)].r[rBeforeFav + 1]
    check(favRow and favRow.type == "FAVOR_SPEND" and favRow.extra.favor == 30,
        "AN-044(e): buyMerchant computes exact p.favorCost=30 (no stacks^2 or currencyCosts double-count, got " .. tostring(favRow and favRow.extra and favRow.extra.favor) .. ")")
    -- Secret currencyCosts table when GetMerchantItemCostItem returns 0 must NOT throw or record error
    local secretCosts = setmetatable({}, { __index = function() error("secret currencyCosts indexed") end })
    local origSecTbl = _G.issecrettable
    _G.issecrettable = function(v) return v == secretCosts end
    _G.GetMerchantItemCostItem = function() return nil, 0, nil, nil, nil end
    _G.C_MerchantFrame = {
        GetItemInfo = function()
            return { name = "Favor Token", itemID = 4306, price = 0, stackCount = 1, hasExtendedCost = true, currencyCosts = secretCosts }
        end,
    }
    local errBeforeSec = ns.Store.db.stats.errors.VENDOR_BUY or 0
    _G.BuyMerchantItem(1, 1)
    eq(ns.Store.db.stats.errors.VENDOR_BUY or 0, errBeforeSec, "AN-044(e): secret info.currencyCosts is safely ignored via safeTable")
    _G.issecrettable = origSecTbl
    _G.C_CurrencyInfo = origCurrInfo

    -- 7. AN-045-Cap: ValueWealthItem cross-economy no leak + ValueListedLots >52h filter + buildCurrentEconState + WRIT_TURNIN pouch rewind
    host.CurrentEconomyInfo = function() return { effectiveKey = "Normal-Horde" } end
    host.GetCanonicalItemPrice = nil
    host.GetItemMarketPrice = function() return 999999, "Active Leak", 5 end
    local vCross, srcCross = ns.Capture.ValueWealthItem(host, _G.MerchantMasterDB, "Normal-Alliance", "Normal-Horde", 4306, false, "bags")
    eq(vCross, 1234, "AN-045: cross-economy ValueWealthItem falls back to hostDB.ahPrices[charEcon] (1234c, NOT active-econ 999999c)")
    check(srcCross == "Saved AH", "AN-045: cross-economy fallback source is Saved AH")

    -- AN-056: ValueListedLots skips >52h expired lots
    host.GetItemMarketPrice = function() return 1000, "Live AH", 10 end
    local listedVal = ns.Capture.ValueListedLots(host, _G.MerchantMasterDB, ECON, ECON, {
        [4306] = {
            { qty = 5, unit = 1000, postedAt = tNow - 60 * 3600 }, -- expired (>52h)
            { qty = 2, unit = 1000, postedAt = tNow - 3600 }, -- active
        },
    }, { now = tNow, skipRows = true })
    eq(listedVal, 2000, "AN-056: Capture.ValueListedLots filters out >52h expired lots (2x1000=2000c)")

    -- AN-045 + AN-043(ahDaily obsP=0) + AN-056(backfill epoch-hour): buildCurrentEconState & WRIT_TURNIN pouch rewind
    _G.MerchantMasterLedgerDB = {}
    ns.Store.Init()
    local t10 = os.time({ year = 2026, month = 11, day = 22, hour = 10, min = 0, sec = 0 })
    local t09 = t10 - 3600
    local t08 = t10 - 7200
    local dToday = math.floor(tNow / 86400)
    _G.MerchantMasterDB.ahDaily = {
        [ECON] = {
            [4306] = { { d = dToday - 1, at = t08 - 3600, obsP = 0, lastP = 5000 } }, -- obsP=0 must fall back to lastP=5000!
        },
    }
    host.Pricing = {
        GetSnapshotMeta = function() return { updatedAt = tNow - 60 } end,
        GetItemSnapshotHist24 = function() return nil end,
        GetItemSnapshotHist7d = function() return nil end,
        GetItemHistoricalPriceAt = function() return nil end,
    }
    -- Alt has NO snap, only hostChars[ALT].money=320000 + inv.mailGold=50000 + inTransitMail(money=20000, item 4306x2 sentAt=t08) with inv.mailAt=t09 (>sentAt, so mail items NOT double-added!)
    ns.Store.db.inventory = {
        [CHAR] = { updatedAt = tNow, econ = ECON, bags = { [284583] = 1 }, bank = {}, mail = {}, gear = {}, mailGold = 0 },
        [ALT] = { updatedAt = tNow, econ = ECON, bags = {}, bank = {}, mail = { [4306] = 2 }, gear = {}, mailAt = t09, mailGold = 50000 },
    }
    ns.Store.db.inTransitMail = {
        { fromChar = CHAR, toChar = ALT, econ = ECON, sentAt = t08, expiresAt = tNow + 3600, money = 20000, items = { [4306] = 2 } },
    }
    -- Main turned in an Apprentice writ at t10 (which granted pouch 284583 worth 1000c avg) -> rewinding to t09 must deduct 284583 (-1000c)!
    ns.Store.Append({ char = CHAR, econ = ECON, type = "WRIT_TURNIN", itemID = 99990, qty = 1, total = 0, time = t10, where = "Camp", extra = { pouchTier = "Apprentice" } })
    local okBf, stBf = ns.Capture.ScheduleWealthHistoryBackfill({ immediate = true, econ = ECON, now = tNow })
    check(okBf == true and stBf == "done", "AN-045: backfill with hostChars.money, mailGold, ahDaily obsP=0, and WRIT_TURNIN pouch succeeds")
    local pt09p3 = ns.Store.FindIntradayPoint(ns.Store.db.intradaySnaps[ns.Store.DayKey(tNow)], t09)
    check(pt09p3 and pt09p3.chars and pt09p3.chars[ALT] and pt09p3.chars[CHAR], "AN-045/AN-056: 09:00 point written under epoch-hour key")
    -- Alt gold = 320000 (hostChars.money) + 20000 (inTransit) + max(0, 50000 - 20000) (mailGold net) = 370000!
    eq(pt09p3.chars[ALT].gold, 370000, "AN-045: buildCurrentEconState uses hostChars.money (320k) + mailGold net of transit (50k) = 370k without double-count")
    -- Alt items = 2x 4306 @ 5000c (ahDaily obsP=0 -> lastP=5000) = 10000c (NOT 4x = 20000c because inv.mailAt > sentAt!)
    eq(pt09p3.chars[ALT].items, 10000, "AN-045/AN-043: ahDaily obsP=0 uses lastP=5000 and inv.mailAt>sentAt prevents double-counting inTransitMail items")
    -- Main items at t09: pouch 284583 (1x in bags at tNow) deducted by rewinding WRIT_TURNIN at t10 -> 0 pouch value!
    eq(pt09p3.chars[CHAR].items, 0, "AN-045: rewindEvent WRIT_TURNIN deducts granted Apprentice coin pouch (284583) at t09")

    -- 7. Cluster 1: AH_BUY transit recording (COMMODITY_PURCHASE_SUCCEEDED + AUCTION_HOUSE_PURCHASE_COMPLETED) & >52h dead-lot pruning
    local origHasNewMailC1 = _G.HasNewMail
    local origAHFrameC1 = _G.AuctionHouseFrame
    ns.Store.db.inTransitMail = {}
    _G.C_AuctionHouse.GetItemKeyInfo = function() return { itemName = "Silk Cloth" } end
    _G.C_AuctionHouse.StartCommoditiesPurchase = function() end
    _G.C_AuctionHouse.ConfirmCommoditiesPurchase = function() end
    ns.Capture.InstallHooks()
    ns.Capture.OnEvent(nil, "AUCTION_HOUSE_SHOW")
    _G.C_AuctionHouse.StartCommoditiesPurchase(4306, 4)
    _G.C_AuctionHouse.ConfirmCommoditiesPurchase(4306, 4)
    curGold = curGold - 2000
    ns.Capture.OnEvent(nil, "COMMODITY_PURCHASE_SUCCEEDED")
    local trComm = ns.Store.db.inTransitMail and ns.Store.db.inTransitMail[1]
    check(trComm and trComm.items and trComm.items[4306] == 4,
        "Cluster1: COMMODITY_PURCHASE_SUCCEEDED records AH inTransitMail entry (qty=4)")

    _G.C_AuctionHouse.PlaceBid(8802, 2000)
    curGold = curGold - 2000
    ns.Capture.OnEvent(nil, "AUCTION_HOUSE_PURCHASE_COMPLETED", 8802)
    ns.Capture.OnEvent(nil, "PLAYER_MONEY")
    check(#(ns.Store.db.inTransitMail or {}) >= 2,
        "Cluster1: AUCTION_HOUSE_PURCHASE_COMPLETED records AH inTransitMail entry")

    _G.time = function() return tNow + 120 end
    _G.HasNewMail = function() return true end
    _G.AuctionHouseFrame = { IsShown = function() return true end }
    _G.C_AuctionHouse.GetNumOwnedAuctions = function() return 0 end
    _G.C_AuctionHouse.GetOwnedAuctionInfo = function() return nil end
    ns.Store.db.lots[CHAR] = {
        [2447] = { { qty = 2, unit = 100, postedAt = (tNow + 120) - 53 * 3600, auctionID = 7001 } },
        [2589] = { { qty = 3, unit = 200, postedAt = (tNow + 120) - 10 * 3600, auctionID = 7002 } },
    }
    ns.Capture.SyncOwnedAuctions({}, 0)
    check(#(ns.Store.db.lots[CHAR][2447] or {}) == 0 and #(ns.Store.db.lots[CHAR][2589] or {}) == 1,
        "Cluster1: SyncOwnedAuctions prunes >52h dead lots even when HasNewMail() is true while keeping <=52h lots")

    ns.Store.db.lots[CHAR][2447] = { { qty = 1, unit = 100, postedAt = (tNow + 120) - 55 * 3600, auctionID = 7003 } }
    ns.Store.db.inventory[CHAR].mailPaginated = true
    ns.Capture.SyncOwnedAuctions({}, 0)
    check(#(ns.Store.db.lots[CHAR][2447] or {}) == 1,
        "Cluster1: SyncOwnedAuctions aborts lot pruning when mailPaginated == true")
    ns.Store.db.inventory[CHAR].mailPaginated = nil
    _G.HasNewMail = origHasNewMailC1
    _G.AuctionHouseFrame = origAHFrameC1
    _G.time = function() return tNow end

    _G.MerchantMasterLedgerDB = origLedger
    _G.MerchantMasterDB = origHostDB
    host.app = origApp
    _G.time = origTime
    _G.GetMoney = origMoney
    _G.C_Timer = origTimer
    _G.C_AuctionHouse = origCAH
    _G.C_Item = origCItem
    _G.GetItemInfo = origGetItemInfo
    _G.GetItemCount = origGetItemCount
    _G.GetInboxNumItems = origInboxNum
    _G.GetInboxHeaderInfo = origInboxHdr
    _G.GetInboxInvoiceInfo = origInboxInv
    _G.GetInboxItem = origInboxItm
    _G.GetInboxItemLink = origInboxLnk
    _G.COD_PAYMENT = origCodPay
    host.GetDynamicAHCut = origDynCut
    _G.BuyMerchantItem = origBuyMerch
    _G.C_MerchantFrame = origCMerch
    _G.GetMerchantItemInfo = origMerchInfo
    _G.GetMerchantItemLink = origMerchLink
    _G.GetMerchantItemCostInfo = origMerchCostInfo
    _G.GetMerchantItemCostItem = origMerchCostItem
    host.Pricing = origPricing
    host.GetItemMarketPrice = origGetMkt
    host.GetCanonicalItemPrice = origGetCan
    host.CurrentEconomyInfo = origCurEconInfo
    host.DetectActiveEconomy = origDetect
    _G.InCombatLockdown = origCombat
    ns.Store.Init()
    ns.Capture.InstallHooks()
end

print(string.format("PASS: Random-enchant ledger capture (%d total assertions)",assertions))
print("PASS: Inventory freshness generation")
