-- Synthetic WP11 model contracts.
local root=(((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./") .. "../")
local now=1794484800; time=function() return now end; date=os.date
local char="Normal-Horde-Tester"; local host={app={charKey=char},DetectActiveEconomy=function()return "Normal-Horde"end,
 GetItemMarketPrice=function()return 100 end,GetVendorSellPrice=function()return 5 end,ItemName=function(id)return "Item "..id end}
MerchantMasterAPI={ns=host}; MerchantMasterDB={chars={[char]={}}}
assert(loadfile(root.."Analytics/Store.lua"))("MerchantMaster",host)
assert(loadfile(root.."Analytics/Inventory.lua"))("MerchantMaster",host)
assert(loadfile(root.."Analytics/Model.lua"))("MerchantMaster",host)
local S,M=host.Analytics.Store,host.Analytics.Model; S.Init()
local assertions=0; local function check(v,m) assertions=assertions+1; assert(v,m) end
local function add(t,q,total,at,extra) return S.Append({type=t,itemID=101,qty=q,total=total,time=at or now,unit=q>0 and math.abs(total)/q or 0,extra=extra or {}}) end
add("AH_BUY",10,-1000,now-86400,{seller="Seller"})
add("AH_SELL",4,760,now,{gross=800,fee=40,buyer="Buyer"})
add("AH_EXPIRE",2,0,now,{})
local r=M.GetItemStats(101,{period="all"})
check(r and r.bought==10 and r.avgBuy==100,"historical average buy")
check(r.curBasis==100 and r.smartAvgBuy==100,"remaining and smart basis")
check(r.avgSell==200 and r.netAvgSell==190 and r.avgProfit~=nil,"sale metrics")
check(r.saleRate==2/3 and r.sellThrough==nil,"180 day sale rate is separate")
check(r.lastSoldTo=="Buyer" and r.lastBuyFrom=="Seller","counterparties available")
check(M.GetPriceSource("AvgSell",101,{period="all"})==200,"named source exported")
local q=M.QueryLedger({period="all"},0,1); check(q.totalMatched==3 and #q.rows==1 and q.hasMore,"ledger pagination")
local q2=M.QueryLedger({period="all"},0,math.huge); check(q2.totals.qty==16 and #q2.rows==3,"ledger complete totals")
check(M.GetItemDetail(101,{period="all"}).windows.all.sold==4,"item detail windows")
check(M.GetItemStats(999,{period="all"})==nil,"missing item returns nil")
add("AH_BUY",2,-400,now,{seller="Seller B"})
add("AH_SELL",1,190,now,{gross=200,fee=10,buyer="Buyer B"})
add("AH_SELL",1,290,now,{gross=300,fee=10,buyer="Buyer C"})
add("AH_EXPIRE",1,0,now,{})
add("AH_CANCEL",1,0,now,{})
r=M.GetItemStats(101,{period="all"})
check(r.minBuy==100 and r.maxBuy==200 and r.minSell==200 and r.maxSell==300,"buy and sell extrema")
check(r.lastBuyFrom=="Seller B" and r.lastSoldTo=="Buyer C" and r.avgProfit~=nil and r.profitPct~=nil,"last transaction and margin fields")
check(r.saleRate==2/3,"sale rate counts sales and expires, excluding cancels")
check(r.expSinceSale==1 and r.canSinceSale==1,"since sale expiry and cancel counters")
check(#M.GetItemDetail(101,{period="all"}).topBuyers<=3 and #M.GetItemDetail(101,{period="all"}).topSellers<=3,"top counterparties capped at three")
add("VENDOR_SELL",1,25,now,{source="Vendor",variant="quality:2"})
local vendor=M.Compute("items",{period="all",source="Vendor",knownCostOnly=false})
check(#vendor.rows==1 and vendor.rows[1].sold==1 and vendor.rows[1].gross==25,"source filter recomputes row totals")
local grouped=M.Compute("items",{period="all",groupBy="specific"})
check(#grouped.rows>=2,"variant grouping splits item variants")
add("AH_BUY",1,-80,now,{itemLevel=10,seller="Level Seller"})
add("AH_SELL",1,150,now,{gross=160,fee=10,itemLevel=10,buyer="Level Buyer"})
add("AH_BUY",1,-120,now,{itemLevel=20,seller="Level Seller"})
add("AH_SELL",1,230,now,{gross=240,fee=10,itemLevel=20,buyer="Level Buyer"})
local levels=M.Compute("items",{period="all",groupBy="level",knownCostOnly=false})
local levelRows={}; for _,v in ipairs(levels.rows) do if v.itemID==101 then levelRows[v.itemLevel]=v end end
check(levelRows[10] and levelRows[20],"level grouping creates independent item-level rows")
check(levelRows[10].avgSell==160 and levelRows[20].avgSell==240,"level-specific averages use group totals")
check(levelRows[10].avgProfit==nil or levelRows[10].avgProfit~=levelRows[20].avgProfit,"level-specific ratios are recomputed")
local vendorArray=M.Compute("items",{period="all",sources={"Vendor"},knownCostOnly=false})
local ahArray=M.Compute("items",{period="all",sources={"AH"},knownCostOnly=false})
check(vendorArray.rows[1].gross==25 and ahArray.rows[1].gross>25,"array source values produce distinct cached results")
local vendorDetail=M.GetItemDetail(101,{period="all",source="Vendor"})
check(vendorDetail.windows.all.sold==1 and #vendorDetail.transactions==1,"item detail preserves source filter across windows and history")
local previousQuality=_G.C_Item
_G.C_Item={GetItemQualityByID=function() return 2 end}
local rare=M.Compute("items",{period="all",rarities={[2]=true},knownCostOnly=false})
local common=M.Compute("items",{period="all",rarities={[1]=true},knownCostOnly=false})
check(#rare.rows>0 and #common.rows==0,"rarity sets filter items and invalidate cached results")
_G.C_Item=previousQuality
local allPages=M.QueryLedger({period="all"},0,math.huge)
for i=1,501 do add("ADJUST",0,0,now,{source="Synthetic"}) end
local p1=M.QueryLedger({period="all"},0,250); local p2=M.QueryLedger({period="all"},250,250); local all=M.QueryLedger({period="all"},0,math.huge)
check(all.totalMatched>=500 and #p1.rows==250 and #p2.rows==250,"ledger supports histories over 500 rows")
check(p1.totals.net==p2.totals.net and all.totals.net==p1.totals.net,"ledger totals independent of page size")
check(p1.rows[1].eid~=p2.rows[1].eid,"ledger pages have no duplicate boundary row")
local noData=M.GetPriceSource("AvgSell",999,{period="all"}); check(noData==nil,"unknown item source returns nil")
check(M.GetPriceSource("SaleRate",101,{period="all"})==75,"named unfiltered sale rate includes vendor sales and uses 0..100 scale")
S.db.inventory={[char]={econ="Normal-Horde",updatedAt=now-8*86400,bags={[101]=5},bank={[101]=2},mail={},gear={[101]=1}}}
local matrix=M.GetInventoryMatrix({wealthMode=true,valSource="market"}); local invRow
for _,v in ipairs(matrix.rows) do if v.itemID==101 then invRow=v end end
check(invRow and invRow.totalQty==8 and invRow.totalValue==705,"inventory valuation separates gear vendor cap")
check(invRow.stale==true,"inventory matrix marks stale snapshots")

-- Every named transaction source maps to the intended type family.
local sourceCases={
 {"AH","AH_SELL"},{"Vendor","VENDOR_SELL"},{"Craft","CRAFT"},{"COD","COD_SELL"},
 {"Trade","TRADE_SELL"},{"Mail","POSTAGE"},{"Quest/Loot","QUEST_MONEY"},
}
for i,case in ipairs(sourceCases) do
 local id=500+i; S.Append({char=char,type=case[2],itemID=id,qty=1,total=20,time=now,extra={source=case[1]}})
 local got=M.Compute("items",{period="all",source=case[1],knownCostOnly=false})
 local found=false; for _,item in ipairs(got.rows) do if tonumber(item.itemID)==id then found=true end end
 check(found,"source family included: "..case[1])
end

-- Character selection and faction filters compose instead of overriding each other.
local alt="Normal-Horde-Alt"; MerchantMasterDB.chars[alt]={faction="Horde",name="Alt"}
S.Append({char=alt,type="AH_SELL",itemID=777,qty=1,total=99,time=now,extra={gross=100,buyer="Alt Buyer"}})
local horde=M.Compute("items",{period="all",chars={[char]=true,[alt]=true},faction="Horde",knownCostOnly=false})
local alliance=M.Compute("items",{period="all",chars={[char]=true,[alt]=true},faction="Alliance",knownCostOnly=false})
local function hasID(result,id) for _,item in ipairs(result.rows) do if tonumber(item.itemID)==id then return true end end return false end
check(hasID(horde,777),"multi-character faction composition keeps matching alt")
check(not hasID(alliance,777),"multi-character faction composition excludes other faction")
check(not hasID(M.Compute("items",{period="all",char=char,chars={[alt]=true},knownCostOnly=false}),777),"single char composes with chars set")

-- Specific-variant drilldown, counterparty filters, and query caching.
local variantDetail=M.GetItemDetail("101|quality:2",{period="all"})
check(variantDetail.itemID==101 and #variantDetail.transactions>0,"detail accepts item variant key")
local buyerSearch=M.Compute("items",{period="all",search="Buyer C",knownCostOnly=false})
check(#buyerSearch.rows==1 and buyerSearch.rows[1].itemID==101,"buyer names participate in item keyword search")
local vendorAgain=M.QueryLedger({period="all",source="Vendor"},0,20)
local ahAgain=M.QueryLedger({period="all",source="AH"},0,20)
check(vendorAgain.totalMatched~=ahAgain.totalMatched,"ledger cache separates source filters")

-- Explicit ledger type maps, counterparty search, and grouped auction counts.
local expired=M.QueryLedger({period="all",types={AH_EXPIRE=true,AH_CANCEL=true}},0,math.huge)
check(expired.totalMatched==3,"ledger type sets select expires and cancels")
local byBuyer=M.QueryLedger({period="all",search="Buyer"},0,math.huge)
check(byBuyer.totalMatched>=4,"ledger search matches counterparties")
local groupedAuctions=M.QueryLedger({period="all",type="all",coalesce=true},0,math.huge)
local auctionTotal=0; for _,row in ipairs(groupedAuctions.rows) do auctionTotal=auctionTotal+(row.auctionsCount or 0) end
check(auctionTotal>=7,"coalesced ledger preserves auction event counts")
check(groupedAuctions.totals.profit~=groupedAuctions.totals.net,"ledger profit excludes fees and cost basis correctly")

-- Price-source defaults use active economy and lifetime metrics.
check(M.GetPriceSource("avgBuy",101)==M.GetItemStats(101,{char=char,econ="Normal-Horde",period="all"}).avgBuy,"default price source scopes active economy")
check(M.GetPriceSource("unknown",101)==nil,"unknown named price source returns nil")
check(M.GetSaleHint(101).expSinceSale==M.GetItemStats(101,{char=char,econ="Normal-Horde",period="180d"}).expSinceSale,"sale hint uses active economy")

-- Overview retains KPI compatibility and produces pace, prior period, wealth and activity fields.
S.Append({char=char,type="AH_SELL",itemID=888,qty=1,total=500,time=now,extra={gross=500,buyer="Single"}})
S.Append({char=char,type="AH_SELL",itemID=889,qty=10,total=2000,time=now,extra={gross=2000,buyer="Bulk"}})
local overview=M.Compute("overview",{period="all",knownCostOnly=false})
check(overview.kpis.profit~=nil and overview.kpis.sales~=nil and overview.kpis.purchases~=nil,"overview keeps legacy KPI fields")
check(overview.kpis.daysInPeriod>=1 and overview.kpis.avgDailySales~=nil,"overview calculates days and daily pace")
check(overview.kpis.prevProfit~=nil and (overview.kpis.profitDeltaPct~=nil or overview.kpis.prevProfit==0),"overview calculates previous period delta safely")
check(overview.kpis.high52w~=nil and overview.kpis.low52w~=nil,"overview reports 52 week wealth bounds")
check(#overview.activityFeed>0 and overview.activityFeed[1].soldQty>0,"overview activity contains transaction quantities")
check(overview.topSingleSale.itemID==888 and overview.topSingleSale.unit==500,"overview top sale ranks unit price over stack total")
check(overview.topSingleBuy~=nil and overview.topSingleBuy.unit>0,"overview reports highest unit price buy")

-- Inventory matrix applies character/faction selectors and includes guild only on request.
S.db.inventory[alt]={econ="Normal-Horde",updatedAt=now,bags={[902]=4},bank={},mail={},gear={},boundBags={},boundBank={}}
local byAlt=M.GetInventoryMatrix({char="all",chars={[alt]=true},valSource="vendor"})
local altInventory; for _,row in ipairs(byAlt.rows) do if row.itemID==902 then altInventory=row end end
check(altInventory and altInventory.totalQty==4,"inventory matrix handles char all with chars set")
local byAlliance=M.GetInventoryMatrix({faction="Alliance",valSource="vendor"})
local excludedAlt; for _,row in ipairs(byAlliance.rows) do if row.itemID==902 then excludedAlt=row end end
check(excludedAlt==nil,"inventory matrix filters characters by faction")
S.db.guildInventory={Guild={econ="Normal-Horde",updatedAt=now,tabItems={[903]=3}}}
local noGuild=M.GetInventoryMatrix({valSource="vendor"}); local withGuild=M.GetInventoryMatrix({valSource="vendor",includeGuild=true})
local function findMatrix(result,id) for _,row in ipairs(result.rows) do if row.itemID==id then return row end end end
check(findMatrix(noGuild,903)==nil,"guild-only items stay hidden when guild inclusion is off")
check(findMatrix(withGuild,903) and findMatrix(withGuild,903).totalQty==3,"guild-only items appear when guild inclusion is on")

-- Complete item-detail windows and top counterparties remain populated.
local drill=M.GetItemDetail(101,{period="all"})
check(drill.windows.d7~=nil and drill.windows.d30~=nil and drill.windows.all~=nil,"detail exposes all requested windows")
check(drill.windows.all.sold>=drill.windows.d7.sold,"all-time window includes recent sales")
check(#drill.topBuyers<=3 and #drill.topSellers<=3,"detail counterparties stay capped at three")
check(drill.curBasis~=nil and drill.smartAvgBuy~=nil,"detail exposes current and smart basis")
check(drill.minBuy==80 and drill.maxBuy==200,"detail reports lifetime purchase range")
check(drill.minSell~=nil and drill.maxSell~=nil,"detail reports lifetime sale range")

-- Filtered summary totals match the rows exposed to the caller.
local filtered=M.Compute("items",{period="all",source="Vendor",knownCostOnly=false})
local sumQty,sumGross,sumProfit=0,0,0; for _,item in ipairs(filtered.rows) do sumQty=sumQty+item.sold; sumGross=sumGross+item.gross; sumProfit=sumProfit+item.profit end
check(filtered.totals.qtySold==sumQty,"filtered totals quantity is from returned matching scope")
check(filtered.totals.gross==sumGross,"filtered totals gross is complete")
check(filtered.totals.profit==sumProfit,"filtered totals profit matches item rows")
check(M.QueryLedger({period="all",types={AH_EXPIRE=true}},0,1).totals.qty==3,"ledger page totals include all matching expires")
check(M.QueryLedger({period="all",types={AH_EXPIRE=true}},1,1).totals.qty==3,"ledger totals do not change with cursor")
check(M.QueryLedger({period="all",types={AH_EXPIRE=true}},0,1).totalMatched==2,"ledger type filters return complete match count")
check(M.GetPriceSource("NumExpires",101,{period="all"})==M.GetItemStats(101,{period="all"}).expSinceSale,"named expiration source returns expiration count")
check(M.GetPriceSource("CurBasis",101,{period="all"})==M.GetItemStats(101,{period="all"}).curBasis,"named basis source returns copper per unit")
check(M.GetPriceSource("SmartAvgBuy",101,{period="all"})==M.GetItemStats(101,{period="all"}).smartAvgBuy,"named smart average source returns copper per unit")
check(M.PeriodBounds("3d",now)==S.DayKey(now-2*86400),"extended three day period bounds are supported")
check(M.PeriodBounds("60d",now)==S.DayKey(now-59*86400),"extended sixty day period bounds are supported")
check(M.GetPriceSource("MinBuy",101,{period="all"})==M.GetItemStats(101,{period="all"}).minBuy,"min buy named source returns transaction copper")
check(M.GetPriceSource("MaxSell",101,{period="all"})==M.GetItemStats(101,{period="all"}).maxSell,"max sell named source returns transaction copper")
host.RECIPES_BY_OUTPUT={[101]={{profession="Alchemy"}}}
local alchemyItems=M.Compute("items",{period="all",prof="alchemy",knownCostOnly=false})
check(hasID(alchemyItems,101),"profession filter matches recipe output index")
check(not hasID(M.Compute("items",{period="all",prof="Blacksmithing",knownCostOnly=false}),101),"profession filter excludes unmatched output")
local alchemyLedger=M.QueryLedger({period="all",prof="Alchemy"},0,math.huge)
check(alchemyLedger.totalMatched>0,"ledger profession filter uses output index")
local coalescedExpired=M.QueryLedger({period="all",types={AH_EXPIRE=true},coalesce=true},0,math.huge)
check(coalescedExpired.totalMatched>=1 and coalescedExpired.totals.qty==3,"coalescing keeps matched records and quantity totals")
local inventoryVendor=M.GetInventoryMatrix({valSource="vendor"}); local inventoryMarket=M.GetInventoryMatrix({valSource="market"})
local debugVendor=findMatrix(inventoryVendor,902); check(debugVendor and debugVendor.totalValue==20,"vendor valuation uses vendor unit price")
local debugMarket=findMatrix(inventoryMarket,902); check(debugMarket and debugMarket.totalValue==400,"market valuation uses market unit price")
local inventoryBasis=M.GetInventoryMatrix({valSource="basis"})
local debugBasis=findMatrix(inventoryBasis,902); check(debugBasis and debugBasis.unitValue==0,"basis valuation returns zero when no item basis exists")
S.db.intradaySnaps=S.db.intradaySnaps or {}; S.db.intradaySnaps[S.DayKey()]={{time=now,gold=123}}
check(M.Compute("overview",{period="today",knownCostOnly=false}).intradayWealth~=nil,"overview exposes intraday wealth snapshots")
local ratioStats=M.GetItemStats(101,{period="all"})
check(ratioStats.profitPct==ratioStats.profit/ratioStats.cogs,"profit percentage is recomputed from profit and cogs")
check(ratioStats.avgProfit==ratioStats.profit/ratioStats.sold,"average profit is per sold unit")
check(ratioStats.netAvgSell==(ratioStats.gross-ratioStats.fee)/ratioStats.sold,"net average sell subtracts auction fees")
check(M.GetPriceSource("SaleRate",999,{period="all"})==nil,"sale rate is nil for unknown item")
local today=S.DayKey(now); S.db.roll[today]=S.db.roll[today] or {}; S.db.roll[today][char]=S.db.roll[today][char] or {}
S.db.roll[today][char][990]={gross=100,sold=1,estUnits=1}; M.Invalidate()
check(M.GetItemStats(990,{period="all",knownCostOnly=false})~=nil,"item stats include estimated item when requested")
check(M.GetItemStats(990,{period="all",knownCostOnly=true})==nil,"item stats honor estimated cost exclusion")
S.Append({char=char,type="AH_SELL",itemID=915,qty=1,total=190,time=now,unit=200,extra={gross=200,fee=10,auctionsCount=2,buyer="Lot Buyer"}})
S.Append({char=char,type="AH_SELL",itemID=915,qty=1,total=190,time=now,unit=200,extra={gross=200,fee=10,auctionsCount=3,buyer="Lot Buyer"}})
local groupedLot=M.QueryLedger({period="all",coalesce=true,search="Lot Buyer"},0,math.huge)
check(groupedLot.totalMatched==2 and #groupedLot.rows==1,"coalesced ledger combines compatible sale events")
check(groupedLot.rows[1].auctionsCount==5,"coalesced auction count sums source event counts")
check(groupedLot.totals.fee==20 and groupedLot.totals.net==380,"coalesced fee and net totals preserve source values")
S.Append({char=char,type="AH_EXPIRE",itemID=916,qty=1,total=0,time=now,extra={depLost=15,tsm=true}})
local depositLoss=M.QueryLedger({period="all",types={AH_EXPIRE=true}},0,math.huge)
check(depositLoss.totals.profit==-15,"ledger expiration profit includes lost deposit "..tostring(depositLoss.totals.profit))
-- Legacy roll-only and summary-backed days merge the same item's profit numerically.
local overviewBeforeMixed=M.Compute("overview",{period="all",knownCostOnly=false}).kpis.profit
local mixedLegacyDay=S.DayKey(now-500*86400); local mixedSummaryDay=S.DayKey(now-499*86400); local mixedItem=12001
S.db.roll[mixedLegacyDay]=S.db.roll[mixedLegacyDay] or {}; S.db.roll[mixedLegacyDay][char]=S.db.roll[mixedLegacyDay][char] or {}
S.db.roll[mixedLegacyDay][char][mixedItem]={gross=40000,fee=5,cogs=5,depLost=0,sold=1,bought=0,spent=0}
S.db.roll[mixedSummaryDay]=S.db.roll[mixedSummaryDay] or {}; S.db.roll[mixedSummaryDay][char]=S.db.roll[mixedSummaryDay][char] or {}
S.db.roll[mixedSummaryDay][char][mixedItem]={gross=60020,fee=10,cogs=10,depLost=0,sold=1,bought=0,spent=0}
S.db.dayStats=S.db.dayStats or {}; S.db.dayStats[mixedLegacyDay]=nil
S.db.dayStats[mixedSummaryDay]={[char]={profitDelta=60000,salesGross=60020,buySpent=0,depLost=0,adjustTotal=0}}
M.Invalidate()
local mixedOverview=M.Compute("overview",{period="all",knownCostOnly=false})
check(mixedOverview.kpis.profit-overviewBeforeMixed==99990,"overview sums KPI profit across roll-only and summary-backed days")
local mixedTop
for _,item in ipairs(mixedOverview.top) do if item.itemID==mixedItem then mixedTop=item end end
check(mixedTop and mixedTop.profit==99990,"overview sums same-item profit across both day schemas")
-- Profession filters accept the recipe.prof schema for arrays and singleton output entries.
local recipeArrayItem,recipeSingleItem=12002,12003
host.RECIPES_BY_OUTPUT[recipeArrayItem]={{prof="Alchemy"}}
host.RECIPES_BY_OUTPUT[recipeSingleItem]={prof="Alchemy"}
S.Append({char=char,type="AH_SELL",itemID=recipeArrayItem,qty=1,total=40,time=now,extra={gross=40}})
S.Append({char=char,type="AH_SELL",itemID=recipeSingleItem,qty=1,total=60,time=now,extra={gross=60}})
local profItems=M.Compute("items",{period="all",prof="Alchemy",knownCostOnly=false})
check(hasID(profItems,recipeArrayItem) and hasID(profItems,recipeSingleItem),"profession item filter accepts recipe.prof array and singleton entries")
local profLedger=M.QueryLedger({period="all",prof="Alchemy"},0,math.huge)
local profArraySeen,profSingleSeen=false,false
for _,row in ipairs(profLedger.rows) do
 if row.itemID==recipeArrayItem then profArraySeen=true elseif row.itemID==recipeSingleItem then profSingleSeen=true end
end
check(profArraySeen and profSingleSeen,"profession ledger filter accepts recipe.prof array and singleton entries")
-- Same item sales stay scoped by economy while defaults aggregate only active-economy characters.
local scopeHordeAlt="Normal-Horde-ScopeAlt"; local scopeAlliance="Normal-Alliance-ScopeAlt"; local scopeItem=12004
MerchantMasterDB.chars[scopeHordeAlt]={name="Horde Scope",faction="Horde"}
MerchantMasterDB.chars[scopeAlliance]={name="Alliance Scope",faction="Alliance"}
S.Append({char=char,econ="Normal-Horde",type="AH_SELL",itemID=scopeItem,qty=1,total=100,time=now,extra={gross=100}})
S.Append({char=scopeHordeAlt,econ="Normal-Horde",type="AH_SELL",itemID=scopeItem,qty=1,total=300,time=now,extra={gross=300}})
S.Append({char=scopeAlliance,econ="Normal-Alliance",type="AH_SELL",itemID=scopeItem,qty=1,total=900,time=now,extra={gross=900}})
check(M.GetPriceSource("AvgSell",scopeItem)==200,"default price source averages same-item sales across active-economy alts only")
local allianceScope=M.Compute("items",{period="all",econ="Normal-Alliance",knownCostOnly=false})
local allianceRow
for _,item in ipairs(allianceScope.rows) do if item.itemID==scopeItem then allianceRow=item end end
check(allianceRow and allianceRow.sold==1 and allianceRow.gross==900 and allianceRow.avgSell==900,
    "explicit economy filter keeps same-item sale metrics within Alliance")
-- Overview activity uses the latest seven active days per real character, independent of KPI period.
local activityChar="Normal-Horde-ActivityTester"; local peerChar="Normal-Horde-ActivityPeer"; local activityItem=12030
MerchantMasterDB.chars[activityChar]={name="Activity",faction="Horde"}
MerchantMasterDB.chars[peerChar]={name="Activity Peer",faction="Horde"}
for _,offset in ipairs({0,2,4,6,8,10,12,14}) do
 S.Append({char=activityChar,econ="Normal-Horde",type="AH_SELL",itemID=activityItem,qty=1,total=10,time=now-offset*86400,extra={gross=10}})
end
S.Append({char=peerChar,econ="Normal-Horde",type="AH_SELL",itemID=activityItem,qty=1,total=20,time=now,extra={gross=20}})
M.Invalidate()
local activityToday=M.Compute("overview",{period="today",char=activityChar,knownCostOnly=false})
check(#activityToday.activityFeed==7,"activity feed keeps seven active days across gaps beyond seven calendar days")
check(activityToday.activityFeed[1].day==S.DayKey(now) and activityToday.activityFeed[7].day==S.DayKey(now-12*86400),
    "activity feed sorts recent active days and omits the eighth older day")
check(activityToday.kpis.sales==10,"today KPI totals exclude older days shown in the activity feed")
local allToday=M.Compute("overview",{period="today",knownCostOnly=false})
local todayChars,hasAllActivity={},false
for _,entry in ipairs(allToday.activityFeed) do
 if entry.day==S.DayKey(now) then todayChars[entry.char]=true end
 if entry.char=="all" then hasAllActivity=true end
end
check(todayChars[activityChar] and todayChars[peerChar] and not hasAllActivity,
    "unrestricted overview emits separate real-character activity rows")

-- Day summaries without item rolls still appear; unknown gold delta stays unknown.
local cashOnlyChar="Normal-Horde-CashOnly"; local cashOnlyDay=S.DayKey(now-86400)
S.db.dayStats[cashOnlyDay]=S.db.dayStats[cashOnlyDay] or {}
S.db.dayStats[cashOnlyDay][cashOnlyChar]={adjustTotal=-25}
M.Invalidate()
local cashOnlyOverview=M.Compute("overview",{period="all",char=cashOnlyChar,knownCostOnly=false})
check(not (S.db.roll[cashOnlyDay] and S.db.roll[cashOnlyDay][cashOnlyChar]),"cash-only fixture has no item roll")
check(#cashOnlyOverview.activityFeed==1 and cashOnlyOverview.activityFeed[1].char==cashOnlyChar
    and cashOnlyOverview.activityFeed[1].day==cashOnlyDay,"cash-only dayStats entry appears in activity")
check(cashOnlyOverview.activityFeed[1].netGold==nil and cashOnlyOverview.kpis.unexplained==-25,
    "unknown activity gold stays nil while cash adjustment remains accounted")

local snapshotChar="Normal-Horde-SnapshotDelta"; local snapshotPrev=S.DayKey(now-2*86400); local snapshotDay=S.DayKey(now-86400)
S.db.dayStats[snapshotDay]=S.db.dayStats[snapshotDay] or {}
S.db.dayStats[snapshotDay][snapshotChar]={adjustTotal=0}
S.db.snaps[snapshotChar]={
 [snapshotPrev]={gold=500,econ="Normal-Horde"},
 [snapshotDay]={gold=730,econ="Normal-Horde"},
}
M.Invalidate()
local oldClock=_G.time
_G.time=function(value) if type(value)=="table" then return os.time(value) end return now end
local snapshotOverview=M.Compute("overview",{period="all",char=snapshotChar,knownCostOnly=false})
_G.time=oldClock
check(#snapshotOverview.activityFeed==1 and snapshotOverview.activityFeed[1].netGold==230,
    "activity net gold uses adjacent character snapshot delta when dayStats lacks goldDelta")
-- Wealth inventory prices gear and bound units at vendor value, with active faction/character selectors.
local boundItem=12040
MerchantMasterDB.chars[char]={name="Tester",faction="Horde"}
local mainInventory=S.db.inventory[char]
mainInventory.bags[boundItem]=5; mainInventory.bank[boundItem]=2; mainInventory.mail[boundItem]=1; mainInventory.gear[boundItem]=2
mainInventory.boundBags={[boundItem]=2}; mainInventory.boundBank={[boundItem]=1}
local altInventory=S.db.inventory[alt]
altInventory.bags[boundItem]=1; altInventory.gear[boundItem]=1
altInventory.boundBags={[boundItem]=1}; altInventory.boundBank={}
S.db.guildInventory.Guild.tabItems[boundItem]=3
M.Invalidate()
local hordeWealth=M.GetInventoryMatrix({char="all",faction="Horde",wealthMode=true,valSource="market"})
local hordeBound=findMatrix(hordeWealth,boundItem)
check(hordeBound and hordeBound.totalQty==12 and hordeBound.totalValue==535,
    "Horde wealth values seven bound/gear units at vendor and five unbound units at market")
local mainWealth=M.GetInventoryMatrix({char="all",chars={[char]=true},faction="Horde",wealthMode=true,valSource="market"})
local mainBound=findMatrix(mainWealth,boundItem)
check(mainBound and mainBound.totalQty==10 and mainBound.totalValue==525,
    "char all plus character/faction selectors scopes bound inventory to the selected character")
local guildWealth=M.GetInventoryMatrix({char="all",includeGuild=true,wealthMode=true,valSource="market"})
local guildBound=findMatrix(guildWealth,boundItem)
check(guildBound and guildBound.totalQty==15 and guildBound.totalValue==835,
    "optional guild units add market value without changing character-bound valuation")
-- Item detail honors row-level specific variant and item-level selection keys.
local explicitVariant=M.GetItemDetail({itemID=101,variant="quality:2"},{period="all"})
check(explicitVariant.windows.all.sold==1 and explicitVariant.windows.all.totalSales==25,
    "table-key specific variant detail has only its own sales")
check(#explicitVariant.transactions==1 and explicitVariant.transactions[1].type=="VENDOR_SELL",
    "specific variant transaction history excludes other variants")
local explicitLevel=M.GetItemDetail({itemID=101,itemLevel=10},{period="all"})
check(explicitLevel.windows.all.sold==1 and explicitLevel.windows.all.totalSales==160
    and explicitLevel.windows.all.bought==1 and explicitLevel.windows.all.totalSpent==80,
    "item-level detail windows use only the selected item's level")
check(#explicitLevel.transactions==2,"item-level detail history excludes other item levels and base transactions")
-- Same-second buys honor replay order when valuing the one unit still in inventory.
local replayItem=12050
S.Append({char=char,econ="Normal-Horde",type="AH_BUY",itemID=replayItem,qty=1,unit=100,total=-100,time=now,extra={seller="First Seller"}})
S.Append({char=char,econ="Normal-Horde",type="AH_BUY",itemID=replayItem,qty=1,unit=300,total=-300,time=now,extra={seller="Later Seller"}})
S.Append({char=char,econ="Normal-Horde",type="AH_SELL",itemID=replayItem,qty=1,unit=500,total=500,time=now,extra={gross=500}})
S.db.inventory[char].bags[replayItem]=1
local replayStats=M.GetItemStats(replayItem,{char=char,econ="Normal-Horde",period="all"})
check(replayStats.avgBuy==200 and replayStats.curBasis==200 and replayStats.curBasisQty==1 and replayStats.smartAvgBuy==300,
    "same-second smart average selects the higher replay-order buy while historical average and current basis stay weighted")
-- AH source filtering and variant grouping preserve losses from posts and returns.
local lossItem=12060
local function loss(typ,qty,total,extra)
 return S.Append({char=char,econ="Normal-Horde",type=typ,itemID=lossItem,qty=qty,total=total,time=now,extra=extra})
end
loss("AH_BUY",4,-400,{variant="loss",itemLevel=30})
loss("AH_SELL",1,300,{gross=300,variant="loss",itemLevel=30})
loss("VENDOR_SELL",1,700,{gross=700,variant="vendor",itemLevel=40})
loss("AH_POST",1,-15,{auctionID=12060,variant="loss",itemLevel=30})
local expired=loss("AH_EXPIRE",1,0,{auctionID=12060,variant="loss",itemLevel=30})
loss("AH_POST",1,-20,{auctionID=12061,variant="loss",itemLevel=30})
local cancelled=loss("AH_CANCEL",1,-5,{auctionID=12061,variant="loss",itemLevel=30})
check(expired.extra.depLost==15 and cancelled.extra.depLost==25,"loss fixture closes exact deposits and cancellation fee")
-- Legacy raw rows may carry an already-recorded loss on the row or in metadata.
local legacyPost=loss("AH_POST",0,0,{variant="loss",itemLevel=30,depLost=99}); legacyPost.depLost=7
loss("AH_POST",0,0,{variant="loss",itemLevel=30,depLost=9})
for _,groupBy in ipairs({"item","specific","level"}) do
 local result=M.Compute("items",{period="all",source="AH",groupBy=groupBy,knownCostOnly=false})
 local row; for _,entry in ipairs(result.rows) do if entry.itemID==lossItem then row=entry end end
 check(row and row.depLost==56 and row.profit==144,"AH "..groupBy.." profit includes post, expired and cancelled deposits without double counting row metadata")
 check(row.gross==300 and row.sold==1,"AH "..groupBy.." excludes vendor sales")
end

-- Daily rolls retain complete purchase averages and the rolling sale-rate window.
local retentionItem=12062; local oldTime=now-120*86400
local function retain(owner,economy,typ,qty,total,at)
 S.Append({char=owner,econ=economy,type=typ,itemID=retentionItem,qty=qty,total=total,time=at,extra={gross=total>0 and total or nil}})
end
retain(char,"Normal-Horde","AH_BUY",10,-1000,oldTime)
retain(char,"Normal-Horde","AH_SELL",2,400,oldTime)
retain(char,"Normal-Horde","AH_EXPIRE",2,0,oldTime)
retain(char,"Normal-Horde","AH_BUY",2,-600,now)
retain(char,"Normal-Horde","VENDOR_SELL",1,300,now)
retain(char,"Normal-Horde","AH_EXPIRE",1,0,now)
retain(char,"Normal-Horde","AH_SELL",7,1400,now-181*86400)
retain(alt,"Normal-Horde","AH_SELL",9,1800,now)
retain(scopeAlliance,"Normal-Alliance","AH_EXPIRE",9,0,now)
local retentionFilters={period="all",char="all",chars={[char]=true},econ="Normal-Horde",knownCostOnly=false}
local beforeRetention=M.GetItemStats(retentionItem,retentionFilters)
check(beforeRetention.bought==12 and beforeRetention.spent==1600 and beforeRetention.avgBuy==1600/12,"complete purchase average before pruning")
check(beforeRetention.saleRate==1/2,"unfiltered rate includes vendor sale, excludes other characters and sales before the window")
check(M.GetItemStats(retentionItem,{period="all",char=char,source="AH",knownCostOnly=false}).saleRate==2/5,"AH-filtered rate counts only auction sales and expirations")
check(S.PruneBefore(S.DayKey(now-90*86400)).ok,"retention fixture prunes historical raw transactions")
M.Invalidate()
local afterRetention=M.GetItemStats(retentionItem,retentionFilters)
check(afterRetention.bought==beforeRetention.bought and afterRetention.spent==beforeRetention.spent
 and afterRetention.avgBuy==beforeRetention.avgBuy,"pruned purchases keep historical quantities, spending and average")
check(afterRetention.saleRate==beforeRetention.saleRate,"pruned sale and expiry counters keep rolling sale rate")
local allSource=M.GetItemStats(retentionItem,{period="all",char=char,source="all",knownCostOnly=false})
check(allSource.avgBuy==beforeRetention.avgBuy and allSource.saleRate==beforeRetention.saleRate,"all source selector uses complete unfiltered rolls")
check(M.GetItemStats(retentionItem,{period="all",char=char,source="AH",knownCostOnly=false}).saleRate==0,"AH source path continues using surviving source-filtered raw records")
print("PASS accounting model "..assertions.." assertions; ledger rows "..all.totalMatched)

-- Performance regression: simultaneous query signatures must survive alternating callers.
local retained=M.Compute("items",{char="all",econ="Normal-Horde",period="all",knownCostOnly=false})
for i=1,20 do M.GetSaleHint(101); M.GetItemStats(101) end
check(M.Compute("items",{char="all",econ="Normal-Horde",period="all",knownCostOnly=false})==retained,"all-time cache survives recent tooltip queries")
local accountingBefore=S.accountingVersion
S.SaveSnapshot(char,S.DayKey(),{gold=1,items=0,listed=0})
check(S.accountingVersion==accountingBefore,"wealth snapshots preserve accounting generation")
check(M.Compute("items",{char="all",econ="Normal-Horde",period="all",knownCostOnly=false})==retained,"wealth snapshots preserve item aggregates")
print("PASS: Accounting performance cache domains")

-- Deferred index calculations must exactly match synchronous calculations and yield.
local expectedAll=M.GetItemStats(101)
local expectedRecent=M.GetItemStats(101,{char="all",econ="Normal-Horde",period="180d"})
M.Invalidate()
local deferred,steps={},0
local oldTimer=_G.C_Timer
_G.C_Timer={After=function(_,fn) deferred[#deferred+1]=fn end}
local prepared=false
M.PrepareTooltipIndexes(function() prepared=true end)
check(not prepared,"cold aggregate preparation starts asynchronously")
while #deferred>0 do local fn=table.remove(deferred,1); steps=steps+1; fn() end
check(prepared and steps>2,"aggregate worker yields across bounded callbacks")
for _,pair in ipairs({{expectedAll,M.GetItemStats(101)},{expectedRecent,M.GetItemStats(101,{char="all",econ="Normal-Horde",period="180d"})}}) do
    for key,value in pairs(pair[1]) do if type(value)=="number" then check(pair[2][key]==value,"deferred/synchronous parity: "..key) end end
end
_G.C_Timer=oldTimer
print("PASS: Accounting deferred aggregate parity and work slices")

local indexed=M.Compute("items",{char="all",econ="Normal-Horde",period="all",knownCostOnly=false})
local originalRows=indexed.rows; indexed.rows={}
check(M.GetItemStats(101)==indexed.byItemID[101],"item lookup uses its index without traversing result rows")
indexed.rows=originalRows
print("PASS: Accounting item lookup is indexed")

local pinned=M.GetPreparedTooltipStats(101)
for i=1,35 do M.Compute("items",{period="all",search="cache-pressure-"..i}) end
local oldIter=S.IterDays; local indexedTraversals=0
S.IterDays=function(...) indexedTraversals=indexedTraversals+1; return oldIter(...) end
local stillReady=false; M.PrepareTooltipIndexes(function() stillReady=true end)
check(stillReady and M.GetPreparedTooltipStats(101)==pinned and indexedTraversals==0,"tooltip aggregate indexes survive bounded query-cache eviction")
S.IterDays=oldIter
print("PASS: Pinned tooltip indexes survive query cache pressure")

-- Portfolio deduplication on read + seriesOnly listed valuation regression (Model.lua:478)
do
    local dupChar = "Normal-Horde-Forever-DupTest"
    S.SaveSnapshot(dupChar, S.DayKey(), { gold = 1000, items = 900, bags = 600, bank = 300, listed = 0, econ = "Normal-Horde" }, {
        at = now, econ = "Normal-Horde",
        cats = {
            bags = {
                { id = 2447, name = "Peacebloom", qty = 3, unit = 100, total = 300, basis = "Live AH" },
                { id = 2447, name = "Peacebloom", qty = 3, unit = 100, total = 300, basis = "Live AH" },
            },
            bank = {
                { id = 765, name = "Silverleaf", qty = 2, unit = 150, total = 300, basis = "Live AH" },
                { id = 765, name = "Silverleaf", qty = 1, unit = 150, total = 150, basis = "Live AH" },
            },
            mail = {}, gear = {}, listed = {},
        },
    })
    S.PostLot(dupChar, "Normal-Horde", 2447, 4, 500, 10, now - 60, "Peacebloom", 8801)
    M.Invalidate()
    local pf = M.Compute("portfolio", { char = dupChar, period = "30d" })
    local byCat = {}
    for _, c in ipairs(pf.categories or {}) do byCat[c.catKey] = c end
    check(byCat.bags and #byCat.bags.items == 1 and byCat.bags.items[1].qty == 6 and byCat.bags.items[1].total == 600,
        "buildCharWealthDetail deduplicates legacy duplicate bag entries on read")
    check(byCat.bank and #byCat.bank.items == 1 and byCat.bank.items[1].qty == 3 and byCat.bank.items[1].total == 450,
        "buildCharWealthDetail deduplicates legacy duplicate bank entries on read")
    local ov = M.Compute("overview", { char = dupChar, period = "30d", knownCostOnly = false })
    local lastWealth = ov.wealth and ov.wealth[#ov.wealth]
    check(lastWealth and lastWealth.total == 1000 + 900 + 2000,
        "overview seriesOnly portfolio accurately includes live Store.Lots listed value (got " .. tostring(lastWealth and lastWealth.total) .. ")")
    print("PASS: Portfolio wealth deduplication and seriesOnly listed valuation")
end

-- Regression: Portfolio collapses alias charKeys + placeholder key, preserves snap history, and dedupes split gear rows
do
    local heroCanon = "Normal-Horde-ExampleRealm PvE-Hero"
    local heroAlias = "Normal-Horde-Forever-Hero"
    local ghostKey = "Normal-Horde-Forever-Player"
    local prevHostDB = _G.MerchantMasterDB
    local prevHostApp = host.app
    _G.MerchantMasterDB = {
        itemIDs = { ["Serrated Raptor Claw"] = 280805 },
        chars = {
            [heroCanon] = { name = "Hero", economy = "Normal-Horde" },
            [heroAlias] = { name = "Hero", economy = "Normal-Horde" },
        },
    }
    host.app = { charKey = heroCanon }
    local yest = S.DayKey(now - 86400)
    S.SaveSnapshot(heroAlias, yest, { gold = 2500, items = 6199, bags = 0, bank = 0, mail = 0, gear = 6199, listed = 0, econ = "Normal-Horde" }, {
        at = now - 86400, econ = "Normal-Horde",
        cats = { bags = {}, bank = {}, mail = {}, gear = { { id = 280805, name = "Serrated Raptor Claw", qty = 1, unit = 6199, total = 6199, basis = "Vendor (Gear)" } }, listed = {} },
    })
    S.SaveSnapshot(heroCanon, S.DayKey(), { gold = 3000, items = 6199, bags = 0, bank = 0, mail = 0, gear = 6199, listed = 0, econ = "Normal-Horde" }, {
        at = now, econ = "Normal-Horde",
        cats = {
            bags = {}, bank = {}, mail = {},
            gear = {
                { id = 280805, name = "Serrated Raptor Claw", qty = 1, unit = 6199, total = 6199, basis = "Vendor (Gear)", bound = true },
                { id = nil, name = "Serrated Raptor Claw", qty = 1, unit = 6199, total = 6199, basis = "Vendor (Gear)", bound = false },
            },
            listed = {},
        },
    })
    S.SaveSnapshot(ghostKey, S.DayKey(), { gold = 999, items = 500, bags = 500, bank = 0, mail = 0, gear = 0, listed = 0, econ = "Normal-Horde" })
    M.Invalidate()

    local pf = M.Compute("portfolio", { char = "all", econ = "Normal-Horde", period = "30d" })
    local byCat = {}
    for _, c in ipairs(pf.categories or {}) do byCat[c.catKey] = c end
    local heroCount = 0
    for _, bc in ipairs(pf.byChar or {}) do
        if bc.char == heroCanon then heroCount = heroCount + 1 end
        check(bc.char ~= heroAlias and bc.char ~= ghostKey, "Portfolio excludes alias and placeholder keys from byChar")
    end
    check(heroCount == 1, "Portfolio lists canonical Hero character exactly once")
    check(byCat.gear and #byCat.gear.items == 1 and byCat.gear.items[1].itemID == 280805,
        "Equipped Gear is not duplicated across alias charKeys or bound/id splits")
    local pfHero = M.Compute("portfolio", { chars = { [heroCanon] = true, [heroAlias] = true }, econ = "Normal-Horde", period = "30d" })
    check(pfHero.series and #pfHero.series == 2 and pfHero.series[1].day == yest and pfHero.series[1].gold == 2500 and pfHero.series[2].gold == 3000,
        "Portfolio preserves historical snap day from alias charKey on chart series")
    _G.MerchantMasterDB = prevHostDB
    host.app = prevHostApp
    print("PASS: Portfolio canonical char alias collapse and gear dedup")
end

do
    local brokenID, shardID = 12901, 12902
    local prevItemName = host.ItemName
    host.ItemName = function(id)
        if id == brokenID then return "Green Lens" end
        if id == shardID then return "Large Radiant Shard" end
        if id == 12903 then return "Blue Staff" end
        return prevItemName and prevItemName(id) or ("Item #" .. tostring(id))
    end
    local prevOverview = M.Compute("overview", { period = "all", char = char, knownCostOnly = false })
    local baseProfit = prevOverview.kpis.profit or 0

    S.Append({char=char,econ="Normal-Horde",type="AH_BUY",itemID=brokenID,qty=1,unit=10000,total=-10000,time=now})
    S.Append({char=char,econ="Normal-Horde",type="DISENCHANT_BROKEN",itemID=brokenID,qty=1,unit=0,total=0,time=now,
        where="Disenchanting",extra={spellID=13262,deGroup="de:m:1",estValue=20000,outputs="12902:1:20000",nonCash=true}})
    S.Append({char=char,econ="Normal-Horde",type="DISENCHANT_RECEIVE",itemID=shardID,qty=1,unit=10000,total=0,time=now,
        where="From: Green Lens",extra={spellID=13262,deGroup="de:m:1",srcItemID=brokenID,srcName="Green Lens",srcQty=1,allocBasis=10000,marketValue=20000,costCarryover=true,nonCash=true}})
    S.Append({char=char,econ="Normal-Horde",type="AH_SELL",itemID=shardID,qty=1,unit=20000,total=19000,time=now,
        extra={gross=20000,fee=1000}})
    M.Invalidate()

    local items = M.Compute("items", {period="all",char=char,knownCostOnly=false})
    local brokenRow, shardRow
    for _, r in ipairs(items.rows or {}) do
        if r.itemID == brokenID then brokenRow = r elseif r.itemID == shardID then shardRow = r end
    end
    check(brokenRow and brokenRow.profit == 0 and brokenRow.sold == 0,
        "Model Items view keeps 0 direct profit and 0 sold on broken Green Lens (got profit=" .. tostring(brokenRow and brokenRow.profit) .. ")")
    check(brokenRow and brokenRow.deBrokenQty == 1 and brokenRow.deSoldMatsQty == 1 and brokenRow.deIndirectProfit == 9000,
        "Model Items view exposes deBrokenQty=1, deSoldMatsQty=1, deIndirectProfit=+9000c on Green Lens")
    check(brokenRow and brokenRow.deSoldOutputs and #brokenRow.deSoldOutputs == 1 and brokenRow.deSoldOutputs[1].itemID == shardID and brokenRow.deSoldOutputs[1].profit == 9000,
        "Model Items view exposes top sold DE output Large Radiant Shard (+9000c) on Green Lens")
    check(shardRow and shardRow.profit == 9000 and shardRow.deIndirectProfit == 0,
        "Model Items view records real +9000c profit on sold Large Radiant Shard")

    local afterOverview = M.Compute("overview", { period = "all", char = char, knownCostOnly = false })
    check((afterOverview.kpis.profit - baseProfit) == 9000,
        "Total Account Profit increases by exact +9000c with ZERO double-counting (got " .. tostring(afterOverview.kpis.profit - baseProfit) .. ")")

    local detail = M.GetItemDetail(brokenID, { period = "all", char = char })
    check(detail and detail.deBrokenQty == 1 and detail.deSoldMatsQty == 1 and detail.deIndirectProfit == 9000 and #detail.deSoldOutputs == 1,
        "GetItemDetail exposes indirect DE summary for Green Lens")

    local led = M.QueryLedger({char=char,period="all",ledgerPreset="craft",types={CRAFT=true,DESTROY=true,DISENCHANT_BROKEN=true,DISENCHANT_RECEIVE=true}})
    local foundBroken, foundRecv = false, false
    for _, r in ipairs(led.rows or {}) do
        if r.type == "DISENCHANT_BROKEN" and r.itemID == brokenID then
            foundBroken = true
            check(r.profit == 0 and r.typeLabel == "DE Broken", "Ledger DE Broken carries profit=0 (no fake paper profit)")
        elseif r.type == "DISENCHANT_RECEIVE" and r.itemID == shardID then
            foundRecv = true
            check(r.profit == 0 and r.typeLabel == "DE Receive" and r.extra and r.extra.srcItemID == brokenID and r.extra.allocBasis == 10000,
                "Ledger DE Receive carries profit=0, srcItemID, and carried-over allocBasis")
        end
    end
    check(foundBroken and foundRecv and led.totals and led.totals.profit == 0,
        "Ledger craft preset books 0 total profit for DE Broken + DE Receive")

    local allLed = M.QueryLedger({char=char,period="all",search="Green Lens"})
    local foundShardViaDE = false
    for _, r in ipairs(allLed.rows or {}) do
        if r.type == "AH_SELL" and r.itemID == shardID and r.extra and r.extra.deOrigin and r.extra.deOrigin.srcItemID == brokenID then
            foundShardViaDE = true
            check(r.profit == 9000, "Ledger AH_SELL for shard reports real +9000c profit and links via DE: Green Lens")
        end
    end
    check(foundShardViaDE, "Ledger search for Green Lens surfaces linked shard AH_SELL via deOrigin")

    -- Multi-source DE sale prorates indirect profit cleanly across both source items without double-counting
    local staffID = 12903
    S.Append({char=char,econ="Normal-Horde",type="AH_BUY",itemID=brokenID,qty=1,unit=10000,total=-10000,time=now+1})
    S.Append({char=char,econ="Normal-Horde",type="DISENCHANT_BROKEN",itemID=brokenID,qty=1,unit=0,total=0,time=now+1,
        where="Disenchanting",extra={spellID=13262,deGroup="de:m:2",estValue=20000,outputs="12902:1:20000",nonCash=true}})
    S.Append({char=char,econ="Normal-Horde",type="DISENCHANT_RECEIVE",itemID=shardID,qty=1,unit=10000,total=0,time=now+1,
        where="From: Green Lens",extra={spellID=13262,deGroup="de:m:2",srcItemID=brokenID,srcName="Green Lens",srcQty=1,allocBasis=10000,marketValue=20000,costCarryover=true,nonCash=true}})
    S.Append({char=char,econ="Normal-Horde",type="AH_BUY",itemID=staffID,qty=1,unit=14000,total=-14000,time=now+1})
    S.Append({char=char,econ="Normal-Horde",type="DISENCHANT_BROKEN",itemID=staffID,qty=1,unit=0,total=0,time=now+1,
        where="Disenchanting",extra={spellID=13262,deGroup="de:m:3",estValue=20000,outputs="12902:1:20000",nonCash=true}})
    S.Append({char=char,econ="Normal-Horde",type="DISENCHANT_RECEIVE",itemID=shardID,qty=1,unit=14000,total=0,time=now+1,
        where="From: Blue Staff",extra={spellID=13262,deGroup="de:m:3",srcItemID=staffID,srcName="Blue Staff",srcQty=1,allocBasis=14000,marketValue=20000,costCarryover=true,nonCash=true}})
    S.Append({char=char,econ="Normal-Horde",type="AH_SELL",itemID=shardID,qty=2,unit=20000,total=38000,time=now+2,
        extra={gross=40000,fee=2000}})
    M.Invalidate()

    local items2 = M.Compute("items", {period="all",char=char,knownCostOnly=false})
    local lens2, staff2, shard2 = items2.byItemID[brokenID], items2.byItemID[staffID], items2.byItemID[shardID]
    check(lens2 and lens2.deBrokenQty == 2 and lens2.deSoldMatsQty == 2 and lens2.deIndirectProfit == 18000 and lens2.profit == 0,
        "Multi-source DE prorates +9000c second shard to Green Lens (total indirect +18000c, direct profit 0)")
    check(staff2 and staff2.deBrokenQty == 1 and staff2.deSoldMatsQty == 1 and staff2.deIndirectProfit == 5000 and staff2.profit == 0,
        "Multi-source DE prorates +5000c (19000-14000) to Blue Staff (direct profit 0)")
    check(shard2 and shard2.profit == 23000,
        "Shard direct profit equals exact sum of indirect DE profits (9000+9000+5000=23000c)")
    local ov2 = M.Compute("overview", { period = "all", char = char, knownCostOnly = false })
    check((ov2.kpis.profit - baseProfit) == 23000,
        "Total Account Profit matches exact 23000c with zero double-counting across multiple DE sources")

    host.ItemName = prevItemName
end

-- Step 2 performance & parity regressions: LRU ledgerCache, decoupled search, and cold/warm GetItemDetail
do
    local brokenID = 12901
    M.Invalidate()

    -- (a) Multi-entry ledgerCache LRU preserves alternating period queries without IterDays rescan
    local q30 = M.QueryLedger({ char = char, period = "30d" })
    local qAll = M.QueryLedger({ char = char, period = "all" })
    M.QueryLedger({ char = char, period = "7d" })
    M.QueryLedger({ char = char, period = "14d" })
    local origIter = S.IterDays
    local iterCalls = 0
    S.IterDays = function(...)
        iterCalls = iterCalls + 1
        return origIter(...)
    end
    local q30Hit = M.QueryLedger({ char = char, period = "30d" })
    local qAllHit = M.QueryLedger({ char = char, period = "all" })
    S.IterDays = origIter
    check(iterCalls == 0, "4-entry ledgerCache LRU keeps 30d and all cached without IterDays rescan, got iterCalls=" .. tostring(iterCalls))
    check(q30Hit.totalMatched == q30.totalMatched and q30Hit.totals.profit == q30.totals.profit,
        "Cached 30d ledger preserves totalMatched and totals")
    check(qAllHit.totalMatched == qAll.totalMatched and qAllHit.totals.profit == qAll.totals.profit,
        "Cached all ledger preserves totalMatched and totals")

    -- (b) Decoupled filters.search on items matches unfiltered baseline filtering on rows & totals
    local unfilteredItems = M.Compute("items", { period = "all", char = char, knownCostOnly = false })
    local searchedItems = M.Compute("items", { period = "all", char = char, search = "Item 12901", knownCostOnly = false })
    check(#(searchedItems.rows or {}) == 1 and searchedItems.rows[1].itemID == brokenID,
        "Decoupled items search matches exact item row for Item 12901")
    local directRow = unfilteredItems.byItemID[brokenID]
    check(searchedItems.totals and directRow
        and searchedItems.totals.qtySold == directRow.sold
        and searchedItems.totals.qtyBought == directRow.bought
        and searchedItems.totals.gross == directRow.gross
        and searchedItems.totals.spent == directRow.spent
        and searchedItems.totals.profit == directRow.profit,
        "Decoupled items search preserves exact totals")
    local sellerSearch = M.Compute("items", { period = "all", search = "Seller B", knownCostOnly = false })
    check(#(sellerSearch.rows or {}) == 1 and sellerSearch.rows[1].itemID == 101,
        "Decoupled items search matches counterparty seller on cached base rows")

    -- (c) Cold single-item GetItemDetail matches warm full-Compute GetItemDetail across all metrics & windows
    local function assertDetailParity(itemID, queryFilters, label)
        M.Invalidate()
        for _, p in ipairs({ "7d", "30d", "all" }) do
            local wf = {}
            for k, v in pairs(queryFilters) do wf[k] = v end
            wf.period = p
            wf.knownCostOnly = false
            M.Compute("items", wf)
        end
        local warm = M.GetItemDetail(itemID, queryFilters)

        M.Invalidate()
        local origIterDetail = S.IterDays
        local coldIterCount = 0
        S.IterDays = function(...)
            coldIterCount = coldIterCount + 1
            return origIterDetail(...)
        end
        local cold = M.GetItemDetail(itemID, queryFilters)
        S.IterDays = origIterDetail

        check(coldIterCount <= 1, label .. " cold GetItemDetail runs at most 1 IterDays pass, got " .. tostring(coldIterCount))
        check(cold ~= nil and warm ~= nil, label .. " cold and warm details both returned")
        check(cold.curBasis == warm.curBasis and cold.basisQty == warm.basisQty and cold.smartAvgBuy == warm.smartAvgBuy,
            label .. " curBasis/basisQty/smartAvgBuy parity")
        check(cold.expSinceSale == warm.expSinceSale and cold.canSinceSale == warm.canSinceSale and cold.saleRate == warm.saleRate,
            label .. " expSinceSale/canSinceSale/saleRate parity")
        check(cold.deBrokenQty == warm.deBrokenQty and cold.deSoldMatsQty == warm.deSoldMatsQty
            and cold.deIndirectProfit == warm.deIndirectProfit and #(cold.deSoldOutputs or {}) == #(warm.deSoldOutputs or {}),
            label .. " DE indirect fields parity")
        check(#(cold.transactions or {}) == #(warm.transactions or {}),
            label .. " transactions count parity")
        for _, wk in ipairs({ "d7", "d30", "all" }) do
            local cw, ww = cold.windows[wk], warm.windows[wk]
            check(cw.sold == ww.sold and cw.bought == ww.bought
                and cw.totalSales == ww.totalSales and cw.totalSpent == ww.totalSpent
                and cw.profit == ww.profit and cw.deBrokenQty == ww.deBrokenQty
                and cw.deSoldMatsQty == ww.deSoldMatsQty and cw.deIndirectProfit == ww.deIndirectProfit,
                label .. " window " .. wk .. " parity")
        end
    end
    assertDetailParity(brokenID, { period = "all", char = char }, "Green Lens")
    assertDetailParity(101, { period = "all" }, "Item 101")
end

-- R2 regressions: bounded k.unexplained no double-count, AvgProfit GetPriceSource, FindPendingServices memo
do
    local adjChar = "Normal-Horde-Forever-AdjOnly"
    local adjDay = S.DayKey(now - 2 * 86400)
    S.db.dayStats[adjDay] = S.db.dayStats[adjDay] or {}
    S.db.dayStats[adjDay][adjChar] = { profitDelta = 0, salesGross = 0, buySpent = 0, depLost = 0, adjustTotal = 7777 }
    S.db.roll[adjDay] = nil
    M.Invalidate()
    local ov30 = M.Compute("overview", { char = adjChar, period = "30d", knownCostOnly = false })
    check(ov30.kpis.unexplained == 7777,
        "bounded 30d overview counts adjust-only day k.unexplained once (got " .. tostring(ov30.kpis.unexplained) .. ")")
    local ovAll = M.Compute("overview", { char = adjChar, period = "all", knownCostOnly = false })
    check(ovAll.kpis.unexplained == 7777,
        "all-time overview counts adjust-only day k.unexplained once (got " .. tostring(ovAll.kpis.unexplained) .. ")")

    local st101 = M.GetItemStats(101, { char = "all", econ = "Normal-Horde", period = "all" })
    local avgProf = M.GetPriceSource("AvgProfit", 101, { char = "all", econ = "Normal-Horde", period = "all" })
    check(st101 and st101.avgProfit ~= nil and avgProf == st101.avgProfit,
        "Model.GetPriceSource('AvgProfit') resolves avgProfit field")

    local ps1 = M.FindPendingServices()
    local ps2 = M.FindPendingServices()
    check(ps1 == ps2, "Model.FindPendingServices memoizes default call on Store.version")
    S.version = (S.version or 1) + 1
    local ps3 = M.FindPendingServices()
    check(ps3 ~= ps1, "Model.FindPendingServices invalidates when Store.version advances")
    print("PASS: R2 model regressions (unexplained, AvgProfit, FindPendingServices memo)")
end

-- Cycle 3 #6: overview() dayHasSummary tracked per (day, char) so CharB dayStats never drops CharA roll
do
    local charA = "Normal-Horde-Forever-DaySumA"
    local charB = "Normal-Horde-Forever-DaySumB"
    local sharedDay = S.DayKey(now - 5 * 86400)
    local itemA = 19901
    S.db.dayStats[sharedDay] = {
        [charB] = { profitDelta = 9000, salesGross = 15000, buySpent = 4000, depLost = 200, adjustTotal = 0 },
    }
    S.db.roll[sharedDay] = {
        [charA] = {
            [itemA] = { sold = 2, gross = 5000, fee = 250, cogs = 1500, depLost = 120, bought = 1, spent = 800 },
        },
        [charB] = {
            [itemA] = { sold = 1, gross = 15000, fee = 750, cogs = 5050, depLost = 200, bought = 1, spent = 4000 },
        },
    }
    M.Invalidate()
    local ovA = M.Compute("overview", { char = charA, period = "30d", knownCostOnly = false })
    check(ovA.kpis.sales == 5000, "Cycle 3 #6: CharA filtered overview keeps roll sales (got " .. tostring(ovA.kpis.sales) .. ")")
    check(ovA.kpis.profit == (5000 - 250 - 1500 - 120), "Cycle 3 #6: CharA filtered overview keeps roll profit (got " .. tostring(ovA.kpis.profit) .. ")")
    check(ovA.kpis.purchases == 800, "Cycle 3 #6: CharA filtered overview keeps roll purchases (got " .. tostring(ovA.kpis.purchases) .. ")")
    check(ovA.kpis.depLost == 120, "Cycle 3 #6: CharA filtered overview keeps roll depLost (got " .. tostring(ovA.kpis.depLost) .. ")")

    local ovB = M.Compute("overview", { char = charB, period = "30d", knownCostOnly = false })
    check(ovB.kpis.sales == 15000 and ovB.kpis.profit == 9000 and ovB.kpis.depLost == 200,
        "Cycle 3 #6: CharB filtered overview uses dayStats without double-counting roll")

    local ovBoth = M.Compute("overview", { char = "all", chars = { [charA] = true, [charB] = true }, period = "30d", knownCostOnly = false })
    check(ovBoth.kpis.sales == 20000 and ovBoth.kpis.profit == (9000 + 5000 - 250 - 1500 - 120) and ovBoth.kpis.depLost == 320,
        "Cycle 3 #6: multi-char overview combines CharB dayStats + CharA roll without drop or double-count")
    S.db.dayStats[sharedDay] = nil
    S.db.roll[sharedDay] = nil
    M.Invalidate()
    print("PASS: Cycle 3 #6 per-(day,char) dayHasSummary in overview()")
end

-- Intraday wealth character alias deduplication (Normal-Horde--X vs Normal-Horde-Forever-X)
do
    local savedIntraday = S.db.intradaySnaps
    local curNow = S.Now()
    local tDay = S.DayKey(curNow)
    local h20Ts = curNow - (curNow % 3600)
    local h19Ts = h20Ts - 3600
    S.db.intradaySnaps = {
        [tDay] = {
            points = {
                ["19"] = {
                    time = h19Ts,
                    hour = 19,
                    chars = {
                        ["Normal-Horde--The Investments"] = { gold = 0, items = 6103000, listed = 337500, econ = "Normal-Horde" },
                    },
                },
                ["20"] = {
                    time = h20Ts,
                    hour = 20,
                    chars = {
                        ["Normal-Horde-Forever-The Investments"] = { gold = 90900, items = 7580600, listed = 6245400, econ = "Normal-Horde" },
                        ["Normal-Horde--The Investments"] = { gold = 0, items = 6103000, listed = 337500, econ = "Normal-Horde" },
                        ["Normal-Horde-Forever-Player"] = { gold = 99999999, items = 0, listed = 0, econ = "Normal-Horde" },
                    },
                },
            },
        },
    }
    M.Invalidate()
    local ovToday = M.Compute("overview", { econ = "Normal-Horde", period = "today", knownCostOnly = false })
    check(type(ovToday.intradayWealth) == "table" and #ovToday.intradayWealth == 2,
        "overview intradayWealth keeps both hourly points")
    check(ovToday.intradayWealth[1].total == 6440500,
        "hour 19 carries legacy-only alias when full key absent (got " .. tostring(ovToday.intradayWealth[1].total) .. ")")
    check(ovToday.intradayWealth[2].total == 13916900,
        "hour 20 deduplicates legacy alias + ghost placeholder in favor of canonical Forever key (got " .. tostring(ovToday.intradayWealth[2].total) .. ")")

    local pSer = M.PortfolioSeries({ econ = "Normal-Horde", period = "today", now = h20Ts + 600 })
    check(type(pSer.intraday) == "table" and #pSer.intraday == 2,
        "PortfolioSeries intraday exposes both hourly points")
    check(pSer.intraday[1].total == 6440500 and pSer.intraday[2].total == 13916900,
        "PortfolioSeries deduplicates intraday char aliases cleanly")
    S.db.intradaySnaps = savedIntraday
    M.Invalidate()
    print("PASS: Intraday wealth alias deduplication")
end

-- P0 Regressions: AN-006 (PrepareTooltipIndexes rollover), AN-011 (issecrettable + valuation fault degradation), AN-019 (ledgerCacheKey DayKey + accountingVersion)
do
    -- AN-011: isSecret catches issecrettable and GetItemDetail returns nil safely (including plain table with secret field)
    local savedST = _G.issecrettable
    local savedSV = _G.issecretvalue
    local secTbl = setmetatable({}, { __index = function() error("secret table indexed") end })
    _G.issecrettable = function(v) return v == secTbl end
    local okDet, resDet = pcall(M.GetItemDetail, secTbl)
    check(okDet and resDet == nil, "AN-011: Model.GetItemDetail guards secret table without indexing")
    local secField = {}
    _G.issecretvalue = function(v) return v == secField end
    local okDetField, resDetField = pcall(M.GetItemDetail, { itemID = secField })
    check(okDetField and resDetField == nil, "AN-011: Model.GetItemDetail guards secret itemID field before truthiness check")
    local okDetVar, resDetVar = pcall(M.GetItemDetail, { itemID = 2447, variant = secField, itemString = "v1" })
    check(okDetVar and type(resDetVar) == "table", "AN-011: Model.GetItemDetail guards secret variant field before fallback")
    _G.issecrettable = savedST
    _G.issecretvalue = savedSV

    -- AN-011: Valuation faults degrade gracefully to stored snapshot totals instead of throwing
    local savedCap = host.Analytics.Capture
    local savedInv = host.Analytics.Inventory
    local savedWealth = S.db.wealth
    local savedSnaps = S.db.snaps
    local faultChar = "Normal-Horde-Forever-FaultTester"
    local todayK = S.DayKey()
    S.db.snaps = { [faultChar] = { [todayK] = { gold = 1000, items = 5000, listed = 2000, econ = "Normal-Horde" } } }
    S.db.wealth = {
        [faultChar] = {
            at = S.Now(), econ = "Normal-Horde",
            cats = {
                bags = { { id = 2447, name = "Peacebloom", qty = 5, unit = 1000, total = 5000, basis = "Stored" } },
                bank = {}, mail = {}, gear = {}, listed = {},
            },
        },
    }
    host.Analytics.Capture = {
        ValueWealthItem = function() error("synthetic valuation fault") end,
        ValueListedLots = function() error("synthetic listed fault") end,
    }
    host.Analytics.Inventory = {
        GetAllItems = function()
            return { { itemID = 2447, name = "Peacebloom", bags = 5, bank = 0, mail = 0, inTransit = 0, ah = 0, gear = 0, guild = 0, byChar = { { char = faultChar, bags = 5 } }, updatedAt = S.Now() } }
        end,
    }
    M.Invalidate()
    local okPortSer, pSerFault = pcall(M.PortfolioSeries, { char = faultChar, econ = "Normal-Horde", period = "7d" })
    check(okPortSer and pSerFault and pSerFault.latestGold == 1000 and pSerFault.latestItems == 5000,
        "AN-011: PortfolioSeries degrades gracefully to stored snapshot totals on valuation fault")
    local okPortFull, pFullFault = pcall(M.Compute, "portfolio", { char = faultChar, econ = "Normal-Horde", period = "7d" })
    check(okPortFull and pFullFault and pFullFault.latestGold == 1000 and pFullFault.latestItems == 5000,
        "AN-011: Compute('portfolio') degrades gracefully on valuation fault")
    local okMat, matFault = pcall(M.GetInventoryMatrix, { char = faultChar, econ = "Normal-Horde" })
    check(okMat and type(matFault) == "table" and type(matFault.rows) == "table" and #matFault.rows == 1,
        "AN-011: GetInventoryMatrix degrades gracefully on valuation fault")
    host.Analytics.Capture = savedCap
    host.Analytics.Inventory = savedInv
    S.db.wealth = savedWealth
    S.db.snaps = savedSnaps
    M.Invalidate()

    -- AN-019: ledgerCacheKey invalidates on DayKey rollover & survives snapshot-only Store.version bump
    local savedDayKey = S.DayKey
    local savedPeriodBounds = M.PeriodBounds
    local fakeDay = "2026-10-10"
    S.DayKey = function() return fakeDay end
    local iterCalls = 0
    local origIter = S.IterDays
    S.IterDays = function(...) iterCalls = iterCalls + 1; return origIter(...) end
    M.Invalidate()
    M.QueryLedger({ period = "today" }, 0, 50)
    local afterFirst = iterCalls
    -- Bump Store.version (like a wealth snapshot) without bumping Store.accountingVersion
    S.version = S.version + 1
    M.QueryLedger({ period = "today" }, 0, 50)
    check(iterCalls == afterFirst, "AN-019: ledgerCacheKey ignores snapshot-only Store.version bumps")
    -- Advance DayKey across midnight -> cache must miss and requery
    fakeDay = "2026-10-11"
    M.QueryLedger({ period = "today" }, 0, 50)
    check(iterCalls > afterFirst, "AN-019: ledgerCacheKey invalidates when Store.DayKey rolls over midnight")
    S.IterDays = origIter
    S.DayKey = savedDayKey
    M.PeriodBounds = savedPeriodBounds

    -- AN-006: PrepareTooltipIndexes invokes ready(false) when tooltipIndexKey rolls over mid-prepare
    local queuedTimers = {}
    local savedTimer = _G.C_Timer
    _G.C_Timer = { After = function(_, fn) queuedTimers[#queuedTimers + 1] = fn end }
    M.Invalidate()
    local gotResult = nil
    M.PrepareTooltipIndexes(function(ok) gotResult = ok end)
    -- Mutate accountingVersion before deferred step runs -> tooltipIndexKey mismatches
    S.accountingVersion = (S.accountingVersion or 1) + 1
    while #queuedTimers > 0 do
        local fn = table.remove(queuedTimers, 1)
        fn()
    end
    _G.C_Timer = savedTimer
    check(gotResult == false, "AN-006: PrepareTooltipIndexes invokes callback(false) on key rollover instead of stranding waiters")
    print("PASS: P0 Model regressions (AN-006, AN-011, AN-019)")
end

-- P1 Performance Regressions: AN-024, AN-029, AN-030, AN-031 (Model half), AN-037
do
    local function testAN024()
    -- AN-024: rowMeta reads strictly from DB.itemStats (never falling back to DB.itemMeta)
    local savedItemStats, savedItemMeta = S.db.itemStats, S.db.itemMeta
    S.db.itemStats = nil
    S.db.itemMeta = { ["Normal-Horde"] = { [77123] = { minSell = 99999, maxSell = 99999, expSinceSale = 7 } } }
    M.Invalidate()
    local detNoMeta = M.GetItemDetail(77123, { econ = "Normal-Horde", period = "all" })
    check(detNoMeta ~= nil and detNoMeta.minSell == nil and detNoMeta.expSinceSale == 0,
        "AN-024: Model ignores legacy DB.itemMeta when DB.itemStats is absent")
    S.db.itemStats = savedItemStats
    S.db.itemMeta = savedItemMeta
    end
    testAN024()
end

do
    local function testAN029()
    -- AN-029: overview() computes totalSoldQty/topSaleItem/topBuyItem from rollups (incl. ARCHIVE_DAY),
    -- caches packed historical day topSingleSale/topSingleBuy on dayStats, and runs single portfolio pass
    local savedDays, savedRoll, savedDayStats, savedSnaps = S.db.days, S.db.roll, S.db.dayStats, S.db.snaps
    local savedArchivedRoll = S.db.archivedRoll
    local char29 = "Normal-Horde-Forever-PerfOv"
    local oldDay = S.DayKey(S.Now() - 5 * 86400)
    local packedRows = {
        { time = S.Now() - 5 * 86400 + 10, char = char29, econ = "Normal-Horde", type = "AH_SELL", itemID = 4401, qty = 2, unit = 5000, total = 9500, cogs = 2000, extra = { gross = 10000, fee = 500, buyer = "BuyerA" } },
        { time = S.Now() - 5 * 86400 + 20, char = char29, econ = "Normal-Horde", type = "AH_BUY", itemID = 4402, qty = 1, unit = 7500, total = -7500, cogs = 0, extra = { seller = "SellerB" } },
    }
    local packedStr = S.PackRows(packedRows)
    S.db.days = { [oldDay] = { s = packedStr } }
    S.db.archivedRoll = { [char29] = { [4403] = { sold = 10, bought = 0, gross = 50000, spent = 0, fee = 2500, cogs = 10000, depLost = 0, posted = 10, expired = 0, cancelled = 0, estUnits = 0, dtSum = 0, dtUnits = 0, relisted = 0, repriced = 0 } } }
    S.db.roll = {
        [S.ARCHIVE_DAY] = S.db.archivedRoll,
        [oldDay] = {
            [char29] = {
                [4401] = { sold = 2, bought = 0, gross = 10000, spent = 0, fee = 500, cogs = 2000, depLost = 0, posted = 2, expired = 0, cancelled = 0, estUnits = 0, dtSum = 0, dtUnits = 0, relisted = 0, repriced = 0 },
                [4402] = { sold = 0, bought = 1, gross = 0, spent = 7500, fee = 0, cogs = 0, depLost = 0, posted = 0, expired = 0, cancelled = 0, estUnits = 0, dtSum = 0, dtUnits = 0, relisted = 0, repriced = 0 },
            },
        },
    }
    S.db.dayStats = {
        [oldDay] = { [char29] = { profitDelta = 7500, salesGross = 10000, buySpent = 7500, depLost = 0, adjustTotal = 0 } },
    }
    S.db.snaps = {
        [char29] = {
            [oldDay] = { gold = 10000, items = 5000, listed = 0, econ = "Normal-Horde" },
            [S.DayKey()] = { gold = 20000, items = 5000, listed = 0, econ = "Normal-Horde" },
        },
    }
    local iter29 = 0
    local origIter29 = S.IterDays
    S.IterDays = function(...) iter29 = iter29 + 1; return origIter29(...) end
    M.Invalidate()
    local ov1 = M.Compute("overview", { char = char29, period = "all", knownCostOnly = false })
    check(ov1.kpis.totalSoldQty == 12, "AN-029: overview totalSoldQty includes archived rollups (expected 12, got " .. tostring(ov1.kpis.totalSoldQty) .. ")")
    check(ov1.topSaleItem and ov1.topSaleItem.itemID == 4403 and ov1.topSaleItem.total == 50000,
        "AN-029: overview topSaleItem comes from rollups including archived history")
    check(ov1.topBuyItem and ov1.topBuyItem.itemID == 4402 and ov1.topBuyItem.total == 7500,
        "AN-029: overview topBuyItem comes from rollups")
    check(ov1.topSingleSale and ov1.topSingleSale.itemID == 4401 and ov1.topSingleSale.unit == 5000,
        "AN-029: overview computes topSingleSale accurately")
    check(ov1.topSingleBuy and ov1.topSingleBuy.itemID == 4402 and ov1.topSingleBuy.unit == 7500,
        "AN-029: overview computes topSingleBuy accurately")
    check(ov1.kpis.high52w == 25000 and ov1.kpis.low52w == 15000 and ov1.kpis.wealthChange == 10000,
        "AN-029: single-pass portfolio computes high52w/low52w/wealthChange accurately")
    local iterAfterFirst29 = iter29
    -- Invalidate in-memory caches (simulating /reload) — packed day persisted on dayStats must skip IterDays!
    M.Invalidate()
    local ov2 = M.Compute("overview", { char = char29, period = "all", knownCostOnly = false })
    check(iter29 == iterAfterFirst29,
        "AN-029: persisted dayStats topSingleSale/topSingleBuy avoids unpacking historical packed day on reload (iter delta=" .. tostring(iter29 - iterAfterFirst29) .. ")")
    check(ov2.topSingleSale and ov2.topSingleSale.itemID == 4401 and ov2.topSingleBuy and ov2.topSingleBuy.itemID == 4402,
        "AN-029: reloaded overview preserves topSingleSale and topSingleBuy from dayStats")
    -- Also verify investments() single-pass roll index & type pre-filter
    local recScrollID, recOutID = 91001, 91002
    local origRecipesHost = host.RECIPES
    host.RECIPES = { { recipeItemID = recScrollID, outputItemID = recOutID, name = "Test Elixir" } }
    local origIdx = M.GetIndexes
    -- Reset cached indexes by calling with new host table entry? Wait: GetIndexes caches by host ref, add directly to existing indexes
    M.GetIndexes().RECIPE_BY_SCROLL[recScrollID] = { recipeItemID = recScrollID, outputItemID = recOutID, name = "Test Elixir" }
    S.db.days[oldDay] = {
        r = {
            { time = S.Now() - 5 * 86400 + 5, char = char29, econ = "Normal-Horde", type = "AH_POST", itemID = 4401, qty = 1, unit = 100, total = -10, extra = {} },
            { time = S.Now() - 5 * 86400 + 10, char = char29, econ = "Normal-Horde", type = "AH_BUY", itemID = recScrollID, qty = 1, unit = 4000, total = -4000, extra = {} },
        },
    }
    S.db.roll[oldDay][char29][recOutID] = { sold = 3, bought = 0, gross = 10000, spent = 0, fee = 500, cogs = 3500, depLost = 0, posted = 3, expired = 0, cancelled = 0, estUnits = 0, dtSum = 0, dtUnits = 0, relisted = 0, repriced = 0 }
    M.Invalidate()
    local invRes = M.Compute("invest", { char = char29, period = "30d" })
    check(#invRes.recipes == 1 and invRes.recipes[1].realizedProfit == 6000 and invRes.recipes[1].unitsSold == 3
        and invRes.recipes[1].netPayback == 2000 and invRes.recipes[1].isPaidBack == true and invRes.recipes[1].source == "AH_BUY",
        "AN-029: investments() single-pass roll index computes recipe payback accurately")
    M.GetIndexes().RECIPE_BY_SCROLL[recScrollID] = nil
    host.RECIPES = origRecipesHost
    S.IterDays = origIter29
    S.db.days, S.db.roll, S.db.dayStats, S.db.snaps, S.db.archivedRoll = savedDays, savedRoll, savedDayStats, savedSnaps, savedArchivedRoll
    M.Invalidate()
    end
    testAN029()
end

do
    local function testAN030()
    -- AN-030: PortfolioSeries caching, skipIntraday, hour-keyed timestamp derivation, backfilled/frozen flags, ResolveCanonicalPortfolioChars
    check(type(M.ResolveCanonicalPortfolioChars) == "function",
        "AN-030: Model.ResolveCanonicalPortfolioChars is exported")
    local savedIntraday30, savedSnaps30 = S.db.intradaySnaps, S.db.snaps
    local now30 = S.Now()
    local today30 = S.DayKey(now30)
    local char30 = "Normal-Horde-Forever-SeriesHero"
    S.db.snaps = { [char30] = { [today30] = { gold = 50000, items = 10000, listed = 2000, econ = "Normal-Horde" } } }
    S.db.intradaySnaps = {
        [today30] = {
            points = {
                -- Hour-keyed point WITHOUT explicit time/at, WITH backfilled & frozen flags
                ["08"] = {
                    backfilled = true,
                    frozen = true,
                    chars = { [char30] = { gold = 40000, items = 5000, listed = 0, backfilled = true, frozen = true } },
                },
            },
        },
    }
    M.Invalidate()
    -- Pass explicit `now` at today 12:00 so hour 08 is strictly within 24h regardless of wall clock
    local y30, m30, d30 = today30:match("^(%d+)%-(%d+)%-(%d+)$")
    local noon30 = os.time({ year = tonumber(y30), month = tonumber(m30), day = tonumber(d30), hour = 12, min = 0, sec = 0 })
    local ps1 = M.PortfolioSeries({ char = char30, econ = "Normal-Horde", period = "7d", now = noon30 })
    local ps2 = M.PortfolioSeries({ char = char30, econ = "Normal-Horde", period = "7d", now = noon30 })
    check(ps1 == ps2, "AN-030: Model.PortfolioSeries returns cached table on repeat call")
    check(#ps1.intraday == 1 and ps1.intraday[1].total == 45000
        and ps1.intraday[1].backfilled == true and ps1.intraday[1].frozen == true and ps1.intraday[1].time > 0,
        "AN-030: PortfolioSeries derives hour-keyed timestamp and preserves backfilled/frozen flags")
    local psSkip = M.PortfolioSeries({ char = char30, econ = "Normal-Horde", period = "7d", skipIntraday = true })
    local psSkip2 = M.PortfolioSeries({ char = char30, econ = "Normal-Horde", period = "7d", skipIntraday = true })
    check(psSkip == psSkip2 and #psSkip.intraday == 0 and psSkip.latestTotal == 62000,
        "AN-030: PortfolioSeries honors skipIntraday=true and caches cleanly (total=" .. tostring(psSkip and psSkip.latestTotal) .. ")")
    -- Price revision bump must invalidate PortfolioSeries cache
    host.priceCacheEpoch = (host.priceCacheEpoch or 0) + 1
    local psAfterPrice = M.PortfolioSeries({ char = char30, econ = "Normal-Horde", period = "7d", skipIntraday = true })
    check(psAfterPrice ~= psSkip, "AN-030: PortfolioSeries cache busts on priceCacheEpoch bump")
    S.db.intradaySnaps, S.db.snaps = savedIntraday30, savedSnaps30
    M.Invalidate()
    end
    testAN030()
end

do
    local function testAN031()
    -- AN-031 (Model half): loot pricer memoizes (econ, id) inside ONE BeginEval/EndEval scope;
    -- FindPendingServices memoizes seenChars and folds newly discovered two-word first names into ownByEcon
    local savedLoot31 = S.db.loot
    local d31a, d31b = S.DayKey(S.Now()), S.DayKey(S.Now() - 86400)
    local char31 = "Normal-Horde-Forever-LootHero"
    S.db.loot = {
        [d31a] = { [char31] = { ["5555|Mob|Elwynn"] = 3, ["5555|Gather|Westfall"] = 2 } },
        [d31b] = { [char31] = { ["5555|Mob|Durotar"] = 4 } },
    }
    local beginCnt, endCnt, mktCnt = 0, 0, 0
    local origBegin31, origEnd31, origMkt31 = host.BeginEval, host.EndEval, host.GetItemMarketPrice
    host.BeginEval = function() beginCnt = beginCnt + 1 end
    host.EndEval = function() endCnt = endCnt + 1 end
    host.GetItemMarketPrice = function(itemId) mktCnt = mktCnt + 1; return itemId == 5555 and 250 or 100 end
    M.Invalidate()
    local qLoot = M.QueryLedger({ char = char31, period = "7d", type = "loot" }, 0, 50)
    check(beginCnt == 1 and endCnt == 1 and mktCnt == 1 and #qLoot.rows == 3,
        string.format("AN-031: QueryLedger loot pricer runs 1 BeginEval/EndEval and 1 price lookup across 3 duplicate entries (b=%d e=%d m=%d)", beginCnt, endCnt, mktCnt))
    host.BeginEval, host.EndEval, host.GetItemMarketPrice = origBegin31, origEnd31, origMkt31
    S.db.loot = savedLoot31

    -- AN-031 FindPendingServices: newly discovered two-word r.char folds first word into ownByEcon
    local savedDays31, savedStats31 = S.db.days, S.db.stats
    local svcDay = S.DayKey(S.Now())
    local altA = "Normal-Horde-Forever-CrafterOne"
    local altB = "Normal-Horde-Forever-Zephyr Stone"
    S.db.stats = { chars = { [altA] = true } }
    S.db.days = {
        [svcDay] = {
            r = {
                -- Mail from first-word alias "Zephyr" arrives BEFORE altB appears in ledger
                { time = S.Now() - 120, char = altA, econ = "Normal-Horde", type = "MAIL_ITEM", itemID = 2447, qty = 5, unit = 0, total = 0, extra = { direction = "in", counterparty = "Zephyr" } },
                { time = S.Now() - 60, char = altA, econ = "Normal-Horde", type = "CRAFT", itemID = 2447, qty = 1, unit = 0, total = 0, extra = { reagents = { { 2447, 5 } } } },
                { time = S.Now() - 30, char = altA, econ = "Normal-Horde", type = "MAIL_ITEM", itemID = 2447, qty = 1, unit = 0, total = 0, extra = { direction = "out", counterparty = "Zephyr" } },
                -- altB only appears later in the same scan via an AH row
                { time = S.Now() - 10, char = altB, econ = "Normal-Horde", type = "AH_SELL", itemID = 2447, qty = 1, unit = 100, total = 95, extra = {} },
            },
        },
    }
    M.Invalidate()
    local pend31 = M.FindPendingServices({ days = 7 })
    check(#pend31 == 0,
        "AN-031: FindPendingServices folds newly discovered two-word alt first word ('Zephyr') into ownByEcon before cluster matching (got " .. tostring(#pend31) .. ")")
    S.db.days, S.db.stats = savedDays31, savedStats31
    M.Invalidate()
    end
    testAN031()
end

do
    local function testAN037()
    -- AN-037: GetItemDetail exports isSlowing/slowRatio and caches skipTransactions=true summary path
    local savedRoll37, savedDays37, savedLoot37 = S.db.roll, S.db.days, S.db.loot
    local slowID = 66100
    local slowChar = "Normal-Horde-Forever-SlowHero"
    local dRecent = S.DayKey(S.Now() - 1 * 86400)
    local dPrev = S.DayKey(S.Now() - 9 * 86400)
    S.db.roll = {
        [dPrev] = { [slowChar] = { [slowID] = { sold = 10, bought = 0, gross = 10000, spent = 0, fee = 500, cogs = 4000, depLost = 0, posted = 10, expired = 0, cancelled = 0, estUnits = 0, dtSum = 0, dtUnits = 0, relisted = 0, repriced = 0 } } },
        [dRecent] = { [slowChar] = { [slowID] = { sold = 2, bought = 0, gross = 2000, spent = 0, fee = 100, cogs = 800, depLost = 0, posted = 2, expired = 0, cancelled = 0, estUnits = 0, dtSum = 0, dtUnits = 0, relisted = 0, repriced = 0 } } },
    }
    S.db.days = {
        [dRecent] = { r = { { time = S.Now() - 86400, char = slowChar, econ = "Normal-Horde", type = "AH_SELL", itemID = slowID, qty = 2, unit = 1000, total = 1900, cogs = 800, extra = { gross = 2000, fee = 100, buyer = "FastBuyer" } } } },
    }
    S.db.loot = {}
    M.Invalidate()
    local iter37 = 0
    local origIter37 = S.IterDays
    S.IterDays = function(...) iter37 = iter37 + 1; return origIter37(...) end
    local detFast1 = M.GetItemDetail(slowID, { char = "all", period = "all", skipTransactions = true })
    check(detFast1 ~= nil and detFast1.isSlowing == true and math.abs((detFast1.slowRatio or 0) - 0.2) < 1e-6,
        "AN-037: GetItemDetail populates isSlowing=true and slowRatio=0.2 (got isSlowing=" .. tostring(detFast1 and detFast1.isSlowing) .. ", ratio=" .. tostring(detFast1 and detFast1.slowRatio) .. ")")
    check(#detFast1.transactions == 0 and #detFast1.topBuyers == 0 and #detFast1.topSellers == 0,
        "AN-037: GetItemDetail skipTransactions=true omits transactions/topBuyers/topSellers")
    local iterAfterFast1 = iter37
    local detFast2 = M.GetItemDetail(slowID, { char = "all", period = "all", skipTransactions = true })
    check(detFast2 == detFast1 and iter37 == iterAfterFast1,
        "AN-037: GetItemDetail skipTransactions=true returns cached summary with 0 IterDays calls on repeat")
    local detFull = M.GetItemDetail(slowID, { char = "all", period = "all" })
    check(detFull.isSlowing == true and #detFull.transactions == 1 and #detFull.topBuyers == 1,
        "AN-037: GetItemDetail default (full) path preserves transactions/topBuyers AND exposes isSlowing")
    S.IterDays = origIter37
    S.db.roll, S.db.days, S.db.loot = savedRoll37, savedDays37, savedLoot37
    M.Invalidate()

    print("PASS: P1 Model performance regressions (AN-024, AN-029, AN-030, AN-031, AN-037)")
    end
    testAN037()
end

-- Phase 3 P2/P3 Model regressions: AN-039, AN-040-Mod, AN-043-Mod, AN-045-Mod, AN-046, AN-047, AN-048, AN-049, AN-050, AN-056, AN-058
do
    local function testAN039_040()
        local savedDays, savedRoll, savedDayStats = S.db.days, S.db.roll, S.db.dayStats
        local d0 = S.DayKey(now)
        local c39 = "Normal-Horde-Forever-P3Ledger"
        S.db.days = {
            [d0] = {
                r = {
                    -- AH_SELL with depositReturned=+100 included in r.total (gross=1000, fee=50, depRet=100 -> total=1050, cogs=400)
                    { time = now - 10, char = c39, econ = "Normal-Horde", type = "AH_SELL", itemID = 39001, qty = 1, unit = 1000, total = 1050, cogs = 400, extra = { eid = "e39_s1", gross = 1000, fee = 50, depositReturned = 100, buyer = "B1" } },
                    -- Second compatible AH_SELL for coalescing test
                    { time = now - 8, char = c39, econ = "Normal-Horde", type = "AH_SELL", itemID = 39001, qty = 1, unit = 1000, total = 1050, cogs = 400, extra = { eid = "e39_s2", gross = 1000, fee = 50, depositReturned = 100, buyer = "B1" } },
                    -- AH_EXPIRE and AH_CANCEL with depLost
                    { time = now - 6, char = c39, econ = "Normal-Horde", type = "AH_EXPIRE", itemID = 39001, qty = 1, unit = 0, total = 0, extra = { eid = "e39_e1", depLost = 25 } },
                    { time = now - 5, char = c39, econ = "Normal-Horde", type = "AH_CANCEL", itemID = 39001, qty = 1, unit = 0, total = 0, depLost = 15, extra = { eid = "e39_c1", depLost = 15 } },
                    -- Bid-won AH_BUY (fromBid=true)
                    { time = now - 4, char = c39, econ = "Normal-Horde", type = "AH_BUY", itemID = 39002, qty = 2, unit = 500, total = -1000, extra = { eid = "e39_b1", fromBid = true, seller = "S1" } },
                    -- Craft + DE + Destroy rows
                    { time = now - 3, char = c39, econ = "Normal-Horde", type = "CRAFT", itemID = 39003, qty = 3, unit = 0, total = 0, cogs = 600, extra = { eid = "e39_cr1" } },
                    { time = now - 2, char = c39, econ = "Normal-Horde", type = "DISENCHANT_BROKEN", itemID = 39004, qty = 2, unit = 0, total = 0, cogs = 300, extra = { eid = "e39_db1" } },
                    { time = now - 2, char = c39, econ = "Normal-Horde", type = "DISENCHANT_RECEIVE", itemID = 39005, qty = 4, unit = 0, total = 0, extra = { eid = "e39_dr1" } },
                    { time = now - 1, char = c39, econ = "Normal-Horde", type = "DESTROY", itemID = 39006, qty = 1, unit = 0, total = 0, extra = { eid = "e39_ds1" } },
                    -- Services rows: non-expensed craft (cogs=500) + expensed output_out (cogs=500) + fee (+1500)
                    { time = now - 1, char = c39, econ = "Normal-Horde", type = "CRAFT", itemID = 39007, qty = 1, unit = 0, total = 0, cogs = 500, extra = { eid = "e39_sc", serviceGroup = "sg39", serviceRole = "craft", serviceExpensed = false } },
                    { time = now - 1, char = c39, econ = "Normal-Horde", type = "MAIL_ITEM", itemID = 39007, qty = 1, unit = 0, total = 0, cogs = 500, extra = { eid = "e39_so", serviceGroup = "sg39", serviceRole = "output_out" } },
                    { time = now - 1, char = c39, econ = "Normal-Horde", type = "MONEY_TRANSFER", itemID = 0, qty = 0, unit = 0, total = 1500, extra = { eid = "e39_sf", serviceGroup = "sg39", serviceRole = "fee" } },
                },
            },
        }
        M.Invalidate()
        local qAll = M.QueryLedger({ char = c39, period = "all" }, 0, 50)
        -- AH_SELL profit per row: (1000 - 50) - 400 = 550 (NOT 650!). Two sales = 1100; expire -25, cancel -15; service +1500 - 500 = +1000 -> total profit = 2060
        check(qAll.totals.salesGross == 2000 and qAll.totals.salesNet == 1900 and qAll.totals.salesCogs == 800,
            string.format("AN-039: salesGross=%s salesNet=%s salesCogs=%s", tostring(qAll.totals.salesGross), tostring(qAll.totals.salesNet), tostring(qAll.totals.salesCogs)))
        check(qAll.totals.bidWonSpend == 1000 and qAll.totals.outflow == 0,
            "AN-039: bidWonSpend captures fromBid AH_BUY spend without double-counting outflow")
        check(qAll.totals.profit == 2060, "AN-039: QueryLedger totals.profit excludes depositReturned (expected 2060, got " .. tostring(qAll.totals.profit) .. ")")
        local byEid = {}
        for _, row in ipairs(qAll.rows) do byEid[row.eid] = row end
        check(byEid.e39_s1 and byEid.e39_s1.profit == 550, "AN-039: hydrated AH_SELL profit excludes depositReturned (got " .. tostring(byEid.e39_s1 and byEid.e39_s1.profit) .. ")")
        check(byEid.e39_e1 and byEid.e39_e1.profit == -25, "AN-039: hydrated AH_EXPIRE sets c.profit = -depLost")
        check(byEid.e39_c1 and byEid.e39_c1.profit == -15, "AN-039: hydrated AH_CANCEL sets c.profit = -depLost")
        -- Craft breakdown totals
        local qCraft = M.QueryLedger({ char = c39, period = "all", types = { CRAFT = true, DESTROY = true, DISENCHANT_BROKEN = true, DISENCHANT_RECEIVE = true } }, 0, 50)
        check(qCraft.totals.craftQty == 4 and qCraft.totals.craftCogs == 1100 and qCraft.totals.deBrokenQty == 2
            and qCraft.totals.deReceiveQty == 4 and qCraft.totals.destroyQty == 1,
            "AN-039: QueryLedger exposes craftQty/craftCogs/deBrokenQty/deReceiveQty/destroyQty")
        -- Services preset scopes totals.cogs strictly to expensed COGS (500, not 1000)
        local qSvc = M.QueryLedger({ char = c39, period = "all", ledgerPreset = "services" }, 0, 50)
        check(qSvc.totals.cogs == 500 and qSvc.totals.profit == 1000,
            "AN-039: services preset scopes totals.cogs to expensed COGS only (got cogs=" .. tostring(qSvc.totals.cogs) .. " profit=" .. tostring(qSvc.totals.profit) .. ")")
        -- AN-040: coalescing sums profit and additive extra without mutating raw DB.days rows
        local origExtraGross = S.db.days[d0].r[1].extra.gross
        local qCoal = M.QueryLedger({ char = c39, period = "all", types = { AH_SELL = true }, coalesce = true }, 0, 50)
        check(#qCoal.rows == 1 and qCoal.rows[1].profit == 1100 and qCoal.rows[1].qty == 2,
            "AN-040: coalesced AH_SELL sums profit cleanly (got rows=" .. tostring(#qCoal.rows) .. " profit=" .. tostring(qCoal.rows[1] and qCoal.rows[1].profit) .. ")")
        check(S.db.days[d0].r[1].extra.gross == origExtraGross, "AN-040: coalescing does not mutate cached raw DB.days extra table")
        S.db.days, S.db.roll, S.db.dayStats = savedDays, savedRoll, savedDayStats
        M.Invalidate()
    end
    testAN039_040()
end

do
    local function testAN043_045()
        -- AN-043-Mod: getDayTopSingles recovers total/qty when r.unit == 0
        local savedDays, savedRoll, savedDayStats = S.db.days, S.db.roll, S.db.dayStats
        local d0 = S.DayKey(now)
        local c43 = "Normal-Horde-Forever-P3Zero"
        S.db.days = {
            [d0] = {
                r = {
                    { time = now - 5, char = c43, econ = "Normal-Horde", type = "AH_BUY", itemID = 43001, qty = 2, unit = 0, total = -6000, extra = { seller = "ZeroUnitSeller" } },
                },
            },
        }
        S.db.roll = {}
        S.db.dayStats = {}
        M.Invalidate()
        local ov43 = M.Compute("overview", { char = c43, period = "7d", knownCostOnly = false })
        check(ov43.topSingleBuy and ov43.topSingleBuy.itemID == 43001 and ov43.topSingleBuy.unit == 3000,
            "AN-043: topSingleBuy falls back to total/qty when r.unit==0 (got " .. tostring(ov43.topSingleBuy and ov43.topSingleBuy.unit) .. ")")
        S.db.days, S.db.roll, S.db.dayStats = savedDays, savedRoll, savedDayStats
        M.Invalidate()

        -- AN-045-Mod: MarketOrVendorPrice 0-market fallback, isSecret guard, cross-econ lookup, GetInventoryMatrix per-char economy
        local origMkt, origVend, origCan = host.GetItemMarketPrice, host.GetVendorSellPrice, host.GetCanonicalItemPrice
        local savedInv, savedDB = S.db.inventory, _G.MerchantMasterDB
        local savedSV = _G.issecretvalue
        host.GetItemMarketPrice = function(id) if id == 45001 then return 0 elseif id == 45002 then return 100 end return 100 end
        host.GetVendorSellPrice = function(id) return id == 45001 and 77 or 5 end
        host.GetCanonicalItemPrice = function(id, ek)
            if id == 45002 and ek == "Normal-Alliance" then return { price = 500 } end
            return nil
        end
        check(M.MarketOrVendorPrice(45001, "Normal-Horde") == 77,
            "AN-045: MarketOrVendorPrice falls back to vendor sell when market returns 0")
        check(M.MarketOrVendorPrice(45002, "Normal-Alliance") == 500,
            "AN-045: MarketOrVendorPrice uses non-active econ price instead of active econ GetItemMarketPrice")
        local secID = {}
        _G.issecretvalue = function(v) return v == secID end
        check(M.MarketOrVendorPrice(secID, "Normal-Horde") == 0,
            "AN-045: MarketOrVendorPrice returns 0 safely for secret itemID")
        _G.issecretvalue = savedSV
        local hordeC = "Normal-Horde-Forever-MtxH"
        local alliC = "Normal-Alliance-Forever-MtxA"
        S.db.inventory = {
            [hordeC] = { econ = "Normal-Horde", updatedAt = now, bags = { [45002] = 2 }, bank = {}, mail = {}, gear = {} },
            [alliC] = { econ = "Normal-Alliance", updatedAt = now, bags = { [45002] = 3 }, bank = {}, mail = {}, gear = {} },
        }
        local mtx = M.GetInventoryMatrix({ valSource = "market" })
        local row45
        for _, r in ipairs(mtx.rows) do if r.itemID == 45002 then row45 = r end end
        -- 2 * 100 (Horde) + 3 * 500 (Alliance) = 1700
        check(row45 and row45.totalQty == 5 and row45.totalValue == 1700,
            "AN-045: GetInventoryMatrix values each character stack in its own economy (expected 1700, got " .. tostring(row45 and row45.totalValue) .. ")")
        host.GetItemMarketPrice, host.GetVendorSellPrice, host.GetCanonicalItemPrice = origMkt, origVend, origCan
        S.db.inventory, _G.MerchantMasterDB = savedInv, savedDB
        M.Invalidate()
    end
    testAN043_045()
end

do
    local function testAN046_047_049()
        local savedDays, savedRoll, savedMeta, savedBasis = S.db.days, S.db.roll, S.db.itemStats, S.db.basis
        local c46 = "Normal-Horde-Forever-P3Items"
        local dOld30 = S.DayKey(now - 30 * 86400)
        local dOld20 = S.DayKey(now - 20 * 86400)
        local dOld10 = S.DayKey(now - 10 * 86400)
        local dNow = S.DayKey(now)
        local tOld30, tOld20, tOld10 = now - 30 * 86400, now - 20 * 86400, now - 10 * 86400
        S.db.days = {
            [dOld30] = {
                r = {
                    -- 4 pre-sale expires + variant traded outside 7d window
                    { time = tOld30, char = c46, econ = "Normal-Horde", type = "AH_EXPIRE", itemID = 46001, qty = 4, unit = 0, total = 0, extra = { itemLevel = 15, variant = "old_var" } },
                },
            },
            [dOld20] = {
                r = {
                    -- Sale inside 180d but BEFORE 7d window: must reset expSinceSale!
                    { time = tOld20, char = c46, econ = "Normal-Horde", type = "AH_SELL", itemID = 46001, qty = 1, unit = 1000, total = 950, cogs = 400, extra = { gross = 1000, fee = 50, buyer = "EarlyBuyer" } },
                },
            },
            [dOld10] = {
                r = {
                    -- 1 post-sale expire
                    { time = tOld10, char = c46, econ = "Normal-Horde", type = "AH_EXPIRE", itemID = 46001, qty = 1, unit = 0, total = 0, extra = {} },
                },
            },
            [dNow] = {
                r = {
                    -- Active 7d buy (with stray r.cogs=999 that must NOT be added to d.cogs!) + sale with depositReturned and counterparty fallback
                    { time = now - 60, char = c46, econ = "Normal-Horde", type = "AH_BUY", itemID = 46001, qty = 1, unit = 500, total = -500, cogs = 999, extra = { itemLevel = 25, variant = "new_var", counterparty = "CP_Seller" } },
                    { time = now - 30, char = c46, econ = "Normal-Horde", type = "AH_SELL", itemID = 46001, qty = 1, unit = 1200, total = 1240, cogs = 500, extra = { gross = 1200, fee = 60, depositReturned = 100, itemLevel = 25, variant = "new_var", counterparty = "CP_Buyer" } },
                    -- Second item with higher profit to test sorting in richItemRows
                    { time = now - 20, char = c46, econ = "Normal-Horde", type = "AH_SELL", itemID = 46002, qty = 1, unit = 5000, total = 4750, cogs = 1000, extra = { gross = 5000, fee = 250, buyer = "HighBuyer" } },
                },
            },
        }
        S.db.roll = {
            [dNow] = {
                [c46] = {
                    [46001] = { sold = 1, bought = 1, gross = 1200, spent = 500, fee = 60, cogs = 500, depLost = 0, posted = 1, expired = 0, cancelled = 0, estUnits = 0, dtSum = 0, dtUnits = 0, relisted = 0, repriced = 0 },
                    [46002] = { sold = 1, bought = 0, gross = 5000, spent = 0, fee = 250, cogs = 1000, depLost = 0, posted = 1, expired = 0, cancelled = 0, estUnits = 0, dtSum = 0, dtUnits = 0, relisted = 0, repriced = 0 },
                },
            },
        }
        S.db.itemStats = {}
        S.db.basis = { ["Normal-Horde"] = { [46001] = { qty = 5, avg = 500 } } }
        M.Invalidate()

        -- AN-046: expSinceSale is reset by sale in [d180, from-1] AND by sale today -> 0 (not 5!)
        local it7 = M.Compute("items", { char = c46, period = "7d", knownCostOnly = false })
        check(#it7.rows == 2 and it7.rows[1].itemID == 46002 and it7.rows[2].itemID == 46001,
            "AN-047: richItemRows returns rows sorted descending by profit")
        local r46 = it7.byItemID[46001]
        check(r46 and r46.expSinceSale == 0, "AN-046: richItemRows resets expSinceSale on sales in d180..to (got " .. tostring(r46 and r46.expSinceSale) .. ")")
        -- Check scenario where there is NO sale in 7d (only pre-7d sale at dOld20 and post-sale expire at dOld10) -> expSinceSale == 1 (NOT 5!)
        S.db.days[dNow].r[2] = { time = now - 30, char = c46, econ = "Normal-Horde", type = "AH_BUY", itemID = 46001, qty = 1, unit = 500, total = -500, cogs = 999, extra = { itemLevel = 25, variant = "new_var", counterparty = "CP_Seller" } }
        M.Invalidate()
        local r46NoNowSale = M.GetItemStats(46001, { char = c46, period = "7d", knownCostOnly = false })
        check(r46NoNowSale and r46NoNowSale.expSinceSale == 1,
            "AN-046: richItemRows resets expSinceSale on [d180, from-1] sale -> expSinceSale=1 (not 5, got " .. tostring(r46NoNowSale and r46NoNowSale.expSinceSale) .. ")")
        local det46 = M.GetItemDetail(46001, { char = c46, period = "7d" })
        check(det46 and det46.expSinceSale == 1,
            "AN-046: GetItemDetail resets expSinceSale on [d180, from-1] sale -> expSinceSale=1 (got " .. tostring(det46 and det46.expSinceSale) .. ")")

        -- Restore dNow sale to test AN-047 variants, buy cogs, and GetItemDetail counterparty/gross
        S.db.days[dNow].r[2] = { time = now - 30, char = c46, econ = "Normal-Horde", type = "AH_SELL", itemID = 46001, qty = 1, unit = 1200, total = 1240, cogs = 500, extra = { gross = 1200, fee = 60, depositReturned = 100, itemLevel = 25, variant = "new_var", counterparty = "CP_Buyer" } }
        M.Invalidate()
        local lvl7 = M.Compute("items", { char = c46, period = "7d", groupBy = "level", knownCostOnly = false })
        local foundOldLvl, foundNewLvl = false, nil
        for _, row in ipairs(lvl7.rows) do
            if row.itemID == 46001 then
                if row.itemLevel == 15 then foundOldLvl = true
                elseif row.itemLevel == 25 then foundNewLvl = row end
            end
        end
        check(not foundOldLvl and foundNewLvl ~= nil, "AN-047: groupBy=level scopes variants strictly to [from, to]")
        check(foundNewLvl.name:find("(iLvl 25)", 1, true) ~= nil, "AN-047: groupBy=level appends (iLvl 25) to row name")
        check(foundNewLvl.netAvgSell == 1140, "AN-047: variant split recomputes netAvgSell=(gross-fee)/sold")
        check(foundNewLvl.cogs == 500, "AN-047: buy row r.cogs is not added to item cogs (got " .. tostring(foundNewLvl.cogs) .. ")")
        local det47 = M.GetItemDetail(46001, { char = c46, period = "7d" })
        check(det47.topBuyers[1] and det47.topBuyers[1].name == "CP_Buyer" and det47.topBuyers[1].total == 1200,
            "AN-047: GetItemDetail topBuyers uses gross (1200) and falls back to sale-gated counterparty")
        check(det47.topSellers[1] and det47.topSellers[1].name == "CP_Seller" and det47.topSellers[1].total == 500,
            "AN-047: GetItemDetail topSellers falls back to buy-gated counterparty")

        -- AN-049: curBasis intersects f.char, f.chars, and f.econ
        S.db.basis["Normal-Alliance"] = { [46001] = { qty = 10, avg = 9000 } }
        local alliOther = "Normal-Alliance-Forever-Alli49"
        local detMismatch = M.GetItemDetail(46001, { char = c46, chars = { [alliOther] = true }, period = "7d" })
        check(detMismatch and (detMismatch.basisQty or 0) == 0 and (detMismatch.curBasis or 0) == 0,
            "AN-049: GetItemDetail curBasis with disjoint char+chars never leaks c46 basis (got qty=" .. tostring(detMismatch and detMismatch.basisQty) .. ")")
        local detIntersect = M.GetItemDetail(46001, { char = "all", chars = { [c46] = true, [alliOther] = true }, econ = "Normal-Horde", period = "7d" })
        check(detIntersect and detIntersect.basisQty == 5 and detIntersect.curBasis == 500,
            "AN-049: GetItemDetail curBasis intersects f.chars with f.econ (expected 5/500, got " .. tostring(detIntersect and detIntersect.basisQty) .. "/" .. tostring(detIntersect and detIntersect.curBasis) .. ")")
        local itemIntersect = M.Compute("items", { char = "all", chars = { [c46] = true, [alliOther] = true }, econ = "Normal-Horde", period = "7d", knownCostOnly = false })
        local r49 = itemIntersect.byItemID[46001]
        check(r49 and r49.curBasisQty == 5 and r49.curBasis == 500,
            "AN-049: richItemRows curBasis intersects f.chars with f.econ (expected 5/500, got " .. tostring(r49 and r49.curBasisQty) .. "/" .. tostring(r49 and r49.curBasis) .. ")")

        -- AN-047(d): investments() excludes flipped scrolls, excludes pre-purchase same-day output sales, and attributes output roll once
        local scID, outID = 94701, 94702
        M.GetIndexes().RECIPE_BY_SCROLL[scID] = { recipeItemID = scID, outputItemID = outID, name = "Scroll 94701" }
        S.db.days = {
            [dNow] = {
                r = {
                    -- Output sold BEFORE recipe purchase (must be subtracted from pDay roll!)
                    { time = now - 500, char = c46, econ = "Normal-Horde", type = "AH_SELL", itemID = outID, qty = 1, unit = 2000, total = 1900, cogs = 900, extra = { gross = 2000, fee = 100 } },
                    -- Scroll purchase #1 FLIPPED (sold back) -> excluded!
                    { time = now - 400, char = c46, econ = "Normal-Horde", type = "AH_BUY", itemID = scID, qty = 1, unit = 1000, total = -1000, extra = {} },
                    { time = now - 350, char = c46, econ = "Normal-Horde", type = "AH_SELL", itemID = scID, qty = 1, unit = 1500, total = 1425, extra = { gross = 1500, fee = 75 } },
                    -- Scroll purchase #2 KEPT + Scroll purchase #3 duplicate KEPT
                    { time = now - 300, char = c46, econ = "Normal-Horde", type = "AH_BUY", itemID = scID, qty = 1, unit = 1000, total = -1000, extra = {} },
                    { time = now - 200, char = c46, econ = "Normal-Horde", type = "AH_BUY", itemID = scID, qty = 1, unit = 1000, total = -1000, extra = {} },
                    -- Output sold AFTER recipe purchase -> +3000 profit (qty 2)
                    { time = now - 100, char = c46, econ = "Normal-Horde", type = "AH_SELL", itemID = outID, qty = 2, unit = 2000, total = 3800, cogs = 800, extra = { gross = 4000, fee = 200 } },
                },
            },
        }
        S.db.roll = {
            [dNow] = {
                [c46] = {
                    [outID] = { sold = 3, bought = 0, gross = 6000, spent = 0, fee = 300, cogs = 1700, depLost = 0, posted = 3, expired = 0, cancelled = 0, estUnits = 0, dtSum = 0, dtUnits = 0, relisted = 0, repriced = 0 },
                },
            },
        }
        M.Invalidate()
        local inv47 = M.Compute("invest", { char = c46, period = "7d" })
        check(#inv47.recipes == 2, "AN-047: investments() excludes flipped recipe scroll (expected 2 kept, got " .. tostring(#inv47.recipes) .. ")")
        local sumRecProf = (inv47.recipes[1].realizedProfit or 0) + (inv47.recipes[2].realizedProfit or 0)
        local sumRecUnits = (inv47.recipes[1].unitsSold or 0) + (inv47.recipes[2].unitsSold or 0)
        check(sumRecProf == 3000 and sumRecUnits == 2,
            string.format("AN-047: investments() attributes post-purchase output profit once (got prof=%s units=%s)", tostring(sumRecProf), tostring(sumRecUnits)))
        M.GetIndexes().RECIPE_BY_SCROLL[scID] = nil

        S.db.days, S.db.roll, S.db.itemStats, S.db.basis = savedDays, savedRoll, savedMeta, savedBasis
        M.Invalidate()
    end
    testAN046_047_049()
end

do
    local function testAN048_050_056_058()
        local savedDays, savedRoll, savedDayStats, savedArchDays, savedStats = S.db.days, S.db.roll, S.db.dayStats, S.db.archivedDays, S.db.stats
        local savedSnaps, savedWealth, savedLots, savedIntraday = S.db.snaps, S.db.wealth, S.db.lots, S.db.intradaySnaps
        local oldAlt = "Normal-Horde-Forever-OldAlt48"
        local newAlt = "Normal-Horde-Forever-NewAlt48"
        local d200 = S.DayKey(now - 199 * 86400)
        local d2 = S.DayKey(now - 2 * 86400)
        local d0 = S.DayKey(now)
        S.db.days = {}
        S.db.dayStats = {
            [d200] = { [oldAlt] = { profitDelta = 1000, salesGross = 1000, buySpent = 0, depLost = 0, adjustTotal = 0 } },
            [d2] = { [newAlt] = { profitDelta = 3000, salesGross = 3000, buySpent = 0, depLost = 0, adjustTotal = 0 } },
        }
        S.db.roll = {
            [d200] = { [oldAlt] = { [48001] = { sold = 1, gross = 1000, fee = 0, cogs = 0, depLost = 0 } } },
            [d2] = { [newAlt] = { [48001] = { sold = 1, gross = 3000, fee = 0, cogs = 0, depLost = 0 } } },
        }
        S.db.archivedDays = {}
        S.db.stats = { firstLive = {} }
        M.Invalidate()
        local ovNew = M.Compute("overview", { char = newAlt, period = "all", knownCostOnly = false })
        check(ovNew.kpis.daysInPeriod == 3 and ovNew.kpis.avgDailyProfit == 1000,
            string.format("AN-048: newer alt period=all daysInPeriod ignores other alt's 200d history (days=%s avg=%s)", tostring(ovNew.kpis.daysInPeriod), tostring(ovNew.kpis.avgDailyProfit)))

        -- AN-048 ARCHIVE_DAY bounding under period=all
        local d60 = S.DayKey(now - 59 * 86400)
        S.db.roll[S.ARCHIVE_DAY] = { [newAlt] = { [48001] = { sold = 10, gross = 57000, fee = 0, cogs = 0, depLost = 0 } } }
        S.db.archivedDays = { [d60] = true }
        M.Invalidate()
        local ovArch = M.Compute("overview", { char = newAlt, period = "all", knownCostOnly = false })
        check(ovArch.kpis.daysInPeriod == 60,
            "AN-048: period=all with ARCHIVE_DAY bounds daysInPeriod by earliest archivedDays (expected 60, got " .. tostring(ovArch.kpis.daysInPeriod) .. ")")

        -- AN-056 profitByDay zero-fills bounded <=90d periods
        local ov7 = M.Compute("overview", { char = newAlt, period = "7d", knownCostOnly = false })
        check(#ov7.profitByDay == 7, "AN-056: bounded 7d overview zero-fills profitByDay to 7 bars (got " .. tostring(#ov7.profitByDay) .. ")")

        -- AN-056 rolling 24h intraday across yesterday + today with epoch-hour keys
        local yestKey = S.DayKey(now - 86400)
        local yestPtTs = now - 6 * 3600
        local todayPtTs = now - 3600
        local yestEpochKey = tostring(math.floor(yestPtTs / 3600) * 3600)
        local todayEpochKey = tostring(math.floor(todayPtTs / 3600) * 3600)
        S.db.intradaySnaps = {
            [yestKey] = { points = { [yestEpochKey] = { chars = { [newAlt] = { gold = 1000, items = 500, listed = 0 } } } } },
            [d0] = { points = { [todayEpochKey] = { chars = { [newAlt] = { gold = 1200, items = 500, listed = 0 } } } } },
        }
        M.Invalidate()
        local ovIntra = M.Compute("overview", { char = newAlt, period = "today", knownCostOnly = false })
        check(ovIntra.intradayWealth and #ovIntra.intradayWealth == 2 and ovIntra.intradayWealth[1].total == 1500 and ovIntra.intradayWealth[2].total == 1700,
            "AN-056: overview intradayWealth reads rolling 24h epoch-hour keys across yesterday+today (got " .. tostring(ovIntra.intradayWealth and #ovIntra.intradayWealth) .. ")")

        -- AN-050 historical to < todayKey skips live wealthTbl/lots revaluation & AN-056 adds todayKey when older snap + wealthTbl exist
        local d5 = S.DayKey(now - 5 * 86400)
        S.db.snaps = { [newAlt] = { [d5] = { gold = 1000, items = 2000, listed = 500, econ = "Normal-Horde" } } }
        S.db.wealth = {
            [newAlt] = {
                at = now, econ = "Normal-Horde",
                cats = { bags = { { id = 2447, name = "Peacebloom", qty = 50, unit = 100, total = 5000, basis = "Live AH" } }, bank = {}, mail = {}, gear = {}, listed = {} },
            },
        }
        S.db.lots = { [newAlt] = { [2447] = { { qty = 10, unit = 100, deposit = 10, postedAt = now - 60 } } } }
        M.Invalidate()
        local histSer = M.PortfolioSeries({ char = newAlt, from = d5, to = d2, skipIntraday = true })
        check(histSer.latestTotal == 3500 and histSer.latestItems == 2000 and histSer.latestListed == 500,
            "AN-050: historical PortfolioSeries (to < today) derives latest* strictly from snapshots (got total=" .. tostring(histSer.latestTotal) .. ")")
        local livePf = M.Compute("portfolio", { char = newAlt, period = "30d" })
        check(#livePf.series >= 2 and livePf.series[#livePf.series].day == d0 and livePf.series[#livePf.series].total == livePf.latestTotal,
            "AN-056: portfolio adds todayKey when older snap + stored wealth exist, syncing rightmost chart point with latestTotal")

        -- AN-058 dense 30d date spine in averages().trend
        S.db.dayStats = {
            [d2] = { [newAlt] = { writCost = 2000, writQuestCash = 0, pouchCash = 0, writRep = 100, writsDone = 1, crateCost = 0, crateCash = 0, favorGained = 0, cratesDone = 0 } },
            [d0] = { [newAlt] = { writCost = 0, writQuestCash = 0, pouchCash = 0, writRep = 0, writsDone = 0, crateCost = 40000, crateCash = 0, favorGained = 2, cratesDone = 1 } },
        }
        M.Invalidate()
        local av58 = M.Compute("writs", { char = newAlt, period = "30d" })
        check(type(av58.trend) == "table" and #av58.trend == 30,
            "AN-058: averages().trend emits dense 30d date spine (got " .. tostring(av58.trend and #av58.trend) .. ")")
        check(av58.trend[28].day == d2 and av58.trend[28].perRep == 20 and av58.trend[28].favorPrice == nil,
            "AN-058: averages().trend day -2 has perRep=20 and favorPrice=nil")
        check(av58.trend[30].day == d0 and av58.trend[30].perRep == nil and av58.trend[30].favorPrice == 20000,
            "AN-058: averages().trend today has perRep=nil and favorPrice=20000")
        check(av58.trend[1].perRep == nil and av58.trend[1].favorPrice == nil,
            "AN-058: averages().trend empty days carry nil gaps")

        S.db.days, S.db.roll, S.db.dayStats, S.db.archivedDays, S.db.stats = savedDays, savedRoll, savedDayStats, savedArchDays, savedStats
        S.db.snaps, S.db.wealth, S.db.lots, S.db.intradaySnaps = savedSnaps, savedWealth, savedLots, savedIntraday
        M.Invalidate()
    end
    testAN048_050_056_058()
    print("PASS: Phase 3 Model regressions (AN-039, AN-040, AN-043, AN-045, AN-046, AN-047, AN-048, AN-049, AN-050, AN-056, AN-058)")
end

-- ============================================================================
-- Wave 1 (Spec A & Spec B): Inventory.ReconcileBasisSafe (F3, F7, F8) &
-- Capture.lua AH_BUY Variant Logging (F20)
-- ============================================================================
do
    local function runWave1Suite()
        local saved = {
            ledger = _G.MerchantMasterLedgerDB,
            hostDB = _G.MerchantMasterDB,
            time = _G.time,
            timer = _G.C_Timer,
            combat = _G.InCombatLockdown,
            bank = _G.C_Bank,
            enum = _G.Enum,
            container = _G.C_Container,
            getItemInfo = _G.GetItemInfo,
            cItem = _G.C_Item,
            cah = _G.C_AuctionHouse,
            getMoney = _G.GetMoney,
            getInboxNum = _G.GetInboxNumItems,
            getInboxHdr = _G.GetInboxHeaderInfo,
            getInboxInv = _G.GetInboxInvoiceInfo,
            getInboxItem = _G.GetInboxItem,
            getInboxLink = _G.GetInboxItemLink,
            itemCount = _G.GetItemCount,
            bankFrame = _G.BankFrame,
            numBag = _G.NUM_BAG_SLOTS,
            numBankBag = _G.NUM_BANKBAGSLOTS,
            createFrame = _G.CreateFrame,
            appCharKey = host.app and host.app.charKey,
            itemNameFn = host.ItemName,
        }

        local w1Assertions = 0
        local function w1Check(cond, msg)
            w1Assertions = w1Assertions + 1
            check(cond, "Wave1 [" .. w1Assertions .. "]: " .. tostring(msg))
        end
        local function w1Eq(a, b, msg)
            w1Check(a == b, string.format("%s (got %s, expected %s)", tostring(msg), tostring(a), tostring(b)))
        end

        local Inv = host.Analytics.Inventory
        local clock = 1798000000
        _G.time = function() return clock end
        _G.InCombatLockdown = function() return false end
        _G.C_Bank = nil
        _G.Enum = { BagIndex = { Bank = -1, AccountBankTab_1 = 13 } }
        _G.GetItemInfo = nil
        _G.C_Item = nil
        _G.C_Container = nil
        _G.BankFrame = { IsShown = function() return false end }

        local mainChar = "Normal-Horde-Forever-MainTrader"
        local econ = "Normal-Horde"
        local itemHerb = 13446

        local function resetWave1(t0)
            clock = t0 or 1798000000
            _G.MerchantMasterLedgerDB = {}
            _G.MerchantMasterDB = {
                itemIDs = {},
                chars = {
                    [mainChar] = { name = "MainTrader", economy = econ, faction = "Horde" },
                },
            }
            host.app.charKey = mainChar
            S.Init()
            S.db.inventory = S.db.inventory or {}
            S.db.inventory[mainChar] = {
                econ = econ,
                updatedAt = clock,
                bankAt = clock,
                mailAt = clock,
                bags = {},
                bank = {},
                mail = {},
                gear = {},
                boundBags = {},
                boundBank = {},
            }
            Inv.version = Inv.version + 1
        end

        local function testLifoAndCogs()
            -- 1. Online zero-stock reset + re-buy + Store.Rebuild preservation
            resetWave1(1798000000)
            S.Append({ char = mainChar, econ = econ, type = "AH_BUY", itemID = itemHerb, qty = 10, unit = 2000, total = -20000, time = clock - 3000 })
            S.Append({ char = mainChar, econ = econ, type = "AH_SELL", itemID = itemHerb, qty = 4, unit = 3000, total = 11400, time = clock - 2000, extra = { gross = 12000, fee = 600 } })
            local resOnlineZero = Inv.ReconcileBasisSafe({ char = mainChar, econ = econ, now = clock - 1000 })
            w1Check(resOnlineZero and resOnlineZero.ok and resOnlineZero.adjusted == 1, "Online zero-stock ReconcileBasisSafe adjusts 1 item")
            local q0, avg0 = S.Basis(econ, itemHerb)
            w1Eq(q0, 0, "Online zero-stock empties DB.basis qty to 0")
            w1Eq(avg0, 0, "Online zero-stock empties DB.basis avg to 0")
            w1Eq(S.GetBasisResetAt and S.GetBasisResetAt(econ, itemHerb), clock - 1000, "Verified zero-stock stamps DB.basisResetAt")
            S.Append({ char = mainChar, econ = econ, type = "AH_BUY", itemID = itemHerb, qty = 5, unit = 4000, total = -20000, time = clock })
            S.db.inventory[mainChar].bags = { [itemHerb] = 5 }
            local q1, avg1 = S.Basis(econ, itemHerb)
            w1Eq(q1, 5, "Post-online-reset buy holds 5 qty")
            w1Eq(avg1, 4000, "Post-online-reset buy holds exact 40s 00c avg")
            S.Rebuild()
            local q1r, avg1r = S.Basis(econ, itemHerb)
            w1Eq(q1r, 5, "Store.Rebuild preserves DB.basis qty after online zero-reset + re-buy")
            w1Eq(avg1r, 4000, "Store.Rebuild preserves DB.basis avg (40s) after online zero-reset + re-buy")
            w1Eq(S.GetBasisResetAt and S.GetBasisResetAt(econ, itemHerb), clock - 1000, "Store.Rebuild preserves DB.basisResetAt")

            -- 1b. Offline same-day stock-out + re-buy (6 ghost @ 20s + 5 new @ 40s -> 40s 00c)
            resetWave1(1798010000)
            S.Append({ char = mainChar, econ = econ, type = "AH_BUY", itemID = itemHerb, qty = 10, unit = 2000, total = -20000, time = clock - 3000 })
            S.Append({ char = mainChar, econ = econ, type = "AH_SELL", itemID = itemHerb, qty = 4, unit = 3000, total = 11400, time = clock - 2000, extra = { gross = 12000, fee = 600 } })
            S.Append({ char = mainChar, econ = econ, type = "AH_BUY", itemID = itemHerb, qty = 5, unit = 4000, total = -20000, time = clock - 100 })
            S.db.inventory[mainChar].bags = { [itemHerb] = 5 }
            local qBeforeOff, avgBeforeOff = S.Basis(econ, itemHerb)
            w1Eq(qBeforeOff, 11, "Before offline LIFO reconcile, legacy MWA has 11 qty (6 ghost + 5 new)")
            w1Check(math.abs(avgBeforeOff - (32000 / 11)) < 0.01, "Before offline LIFO reconcile, legacy MWA blends to 29s 09c")
            local resOff = Inv.ReconcileBasisSafe({ char = mainChar, econ = econ, now = clock })
            w1Check(resOff and resOff.ok and resOff.adjusted == 1, "Offline round-trip ReconcileBasisSafe adjusts item")
            local qOff, avgOff = S.Basis(econ, itemHerb)
            w1Eq(qOff, 5, "Offline round-trip sets exact physQty=5")
            w1Eq(avgOff, 4000, "Offline round-trip recovers exact 40s 00c (4000c) newest batch")
            S.Rebuild()
            local qOffR, avgOffR = S.Basis(econ, itemHerb)
            w1Eq(qOffR, 5, "Store.Rebuild preserves offline LIFO qty=5")
            w1Eq(avgOffR, 4000, "Store.Rebuild preserves offline LIFO avg=4000c")

            -- 1c. 15-ghost counterfactual (15 ghost @ 20s + 5 new @ 40s -> 25s -> 40s 00c)
            resetWave1(1798020000)
            S.Append({ char = mainChar, econ = econ, type = "AH_BUY", itemID = itemHerb, qty = 19, unit = 2000, total = -38000, time = clock - 4000 })
            S.Append({ char = mainChar, econ = econ, type = "AH_SELL", itemID = itemHerb, qty = 4, unit = 3000, total = 11400, time = clock - 3000, extra = { gross = 12000, fee = 600 } })
            S.Append({ char = mainChar, econ = econ, type = "AH_BUY", itemID = itemHerb, qty = 5, unit = 4000, total = -20000, time = clock - 100 })
            S.db.inventory[mainChar].bags = { [itemHerb] = 5 }
            local qGhost, avgGhost = S.Basis(econ, itemHerb)
            w1Eq(qGhost, 20, "15-ghost counterfactual starts at qty=20")
            w1Eq(avgGhost, 2500, "15-ghost counterfactual legacy MWA is 25s 00c (2500c)")
            Inv.ReconcileBasisSafe({ char = mainChar, econ = econ, now = clock })
            local qGhost2, avgGhost2 = S.Basis(econ, itemHerb)
            w1Eq(qGhost2, 5, "15-ghost counterfactual reconciles to qty=5")
            w1Eq(avgGhost2, 4000, "15-ghost counterfactual recovers exact 40s 00c (4000c)")

            -- 2. Disjoint DB.days + DB.basisEvents (NO DB.loot double-count: 2x loot + 3x@40s -> 24s)
            resetWave1(1798030000)
            S.Append({ char = mainChar, econ = econ, type = "AH_BUY", itemID = itemHerb, qty = 10, unit = 2000, total = -20000, time = clock - 5000 })
            S.Append({ char = mainChar, econ = econ, type = "AH_SELL", itemID = itemHerb, qty = 4, unit = 3000, total = 11400, time = clock - 4000, extra = { gross = 12000, fee = 600 } })
            S.Append({ char = mainChar, econ = econ, type = "AH_BUY", itemID = itemHerb, qty = 3, unit = 4000, total = -12000, time = clock - 200 })
            S.AddLoot(itemHerb, "Mob", "Winterspring", 2, { char = mainChar, econ = econ, time = clock - 100 })
            w1Check(S.db.loot and next(S.db.loot) ~= nil, "AddLoot populated DB.loot as well as DB.basisEvents")
            S.db.inventory[mainChar].bags = { [itemHerb] = 5 }
            Inv.ReconcileBasisSafe({ char = mainChar, econ = econ, now = clock })
            local qMix, avgMix, srcMix = S.Basis(econ, itemHerb)
            w1Eq(qMix, 5, "Loot+Buy non-double-count sets qty=5")
            w1Eq(avgMix, 2400, "Loot+Buy non-double-count gives exact 24s 00c (2400c, NOT 8s 00c)")
            w1Eq(srcMix, "mixed", "Loot+Buy sets lifoSrc='mixed'")

            -- 2b. DISENCHANT_RECEIVE deOriginPool restoration + Store.Rebuild preservation
            local itemDust = 10940
            S.Append({ char = mainChar, econ = econ, type = "AH_BUY", itemID = itemDust, qty = 4, unit = 500, total = -2000, time = clock - 3000 })
            S.Append({ char = mainChar, econ = econ, type = "AH_SELL", itemID = itemDust, qty = 1, unit = 800, total = 760, time = clock - 2000, extra = { gross = 800, fee = 40 } })
            S.Append({ char = mainChar, econ = econ, type = "DISENCHANT_RECEIVE", itemID = itemDust, qty = 2, unit = 0, total = 0, time = clock - 50, extra = { allocBasis = 1600, srcItemID = 10504, srcName = "Green Lens" } })
            S.db.inventory[mainChar].bags[itemDust] = 2
            Inv.ReconcileBasisSafe({ char = mainChar, econ = econ, now = clock, force = true })
            local qDe, avgDe, srcDe = S.Basis(econ, itemDust)
            w1Eq(qDe, 2, "DE offline round-trip sets qty=2")
            w1Eq(avgDe, 800, "DE offline round-trip sets allocBasis avg=800c")
            w1Eq(srcDe, "de", "DE offline round-trip preserves src='de'")
            w1Check(S.db.deOriginPool[econ] and S.db.deOriginPool[econ][itemDust] and S.db.deOriginPool[econ][itemDust][1].srcItemID == 10504,
                "DE offline round-trip restores DB.deOriginPool entry")
            S.Rebuild()
            local qDeR, avgDeR, srcDeR = S.Basis(econ, itemDust)
            w1Eq(qDeR, 2, "Store.Rebuild preserves DE reconciled qty=2")
            w1Eq(avgDeR, 800, "Store.Rebuild preserves DE reconciled avg=800c")
            w1Eq(srcDeR, "de", "Store.Rebuild preserves DE reconciled src='de'")
            w1Check(S.db.deOriginPool[econ] and S.db.deOriginPool[econ][itemDust] and S.db.deOriginPool[econ][itemDust][1].srcItemID == 10504,
                "Store.Rebuild preserves DB.deOriginPool after ReconcileItemBasis")

            -- 2c. DESTROY outputs, FAVOR_SPEND, and skipping tsm / mat_in
            local itemPigment, itemFavor, itemOre = 39151, 55001, 10620
            S.Append({ char = mainChar, econ = econ, type = "AH_BUY", itemID = itemOre, qty = 5, unit = 1000, total = -5000, time = clock - 2000 })
            S.Append({ char = mainChar, econ = econ, type = "AH_BUY", itemID = itemPigment, qty = 6, unit = 200, total = -1200, time = clock - 2000 })
            S.Append({ char = mainChar, econ = econ, type = "AH_SELL", itemID = itemPigment, qty = 1, unit = 500, total = 475, time = clock - 1500, extra = { gross = 500, fee = 25 } })
            S.Append({ char = mainChar, econ = econ, type = "DESTROY", itemID = itemOre, qty = 5, unit = 0, total = 0, time = clock - 100, extra = { outputs = tostring(itemPigment) .. ":2:5000" } })
            S.Append({ char = mainChar, econ = econ, type = "AH_BUY", itemID = itemPigment, qty = 2, unit = 10, total = -20, time = clock - 50, extra = { tsm = true } })
            S.Append({ char = mainChar, econ = econ, type = "TRADE_BUY", itemID = itemPigment, qty = 2, unit = 10, total = -20, time = clock - 40, extra = { serviceGroup = "svc:1", serviceRole = "mat_in" } })
            S.db.inventory[mainChar].bags[itemPigment] = 2
            S.Append({ char = mainChar, econ = econ, type = "AH_BUY", itemID = itemFavor, qty = 4, unit = 100, total = -400, time = clock - 2000 })
            S.Append({ char = mainChar, econ = econ, type = "AH_SELL", itemID = itemFavor, qty = 1, unit = 200, total = 190, time = clock - 1500, extra = { gross = 200, fee = 10 } })
            S.Append({ char = mainChar, econ = econ, type = "FAVOR_SPEND", itemID = itemFavor, qty = 2, unit = 500, total = -1000, time = clock - 60, extra = { favor = 10, favorCopperValue = 3000 } })
            S.db.inventory[mainChar].bags[itemFavor] = 2
            Inv.ReconcileBasisSafe({ char = mainChar, econ = econ, now = clock, force = true })
            local qPig, avgPig, srcPig = S.Basis(econ, itemPigment)
            w1Eq(qPig, 2, "DESTROY output LIFO sets qty=2")
            w1Eq(avgPig, 2500, "DESTROY output LIFO sets 2500c/u while skipping tsm & mat_in rows")
            w1Eq(srcPig, "destroy", "DESTROY output sets src='destroy'")
            local qFav, avgFav, srcFav = S.Basis(econ, itemFavor)
            w1Eq(qFav, 2, "FAVOR_SPEND LIFO sets qty=2")
            w1Eq(avgFav, 2000, "FAVOR_SPEND LIFO uses cash + favorCopperValue (2000c/u)")
            w1Eq(srcFav, "favor", "FAVOR_SPEND sets src='favor'")

            -- 3. COGS Wave Conservation (10x@20s + 5x@40s -> sell 5x -> lose 1x -> MWA 26s 67c preserved) + >60d seasonal stock
            resetWave1(1798040000)
            S.Append({ char = mainChar, econ = econ, type = "AH_BUY", itemID = itemHerb, qty = 10, unit = 2000, total = -20000, time = clock - 3000 })
            S.Append({ char = mainChar, econ = econ, type = "AH_BUY", itemID = itemHerb, qty = 5, unit = 4000, total = -20000, time = clock - 2000 })
            S.Append({ char = mainChar, econ = econ, type = "AH_SELL", itemID = itemHerb, qty = 5, unit = 5000, total = 23750, time = clock - 1000, extra = { gross = 25000, fee = 1250 } })
            local qPreShrink, avgPreShrink = S.Basis(econ, itemHerb)
            w1Eq(qPreShrink, 10, "COGS wave setup: 10 units remain in basis after selling 5 of 15")
            w1Check(math.abs(avgPreShrink - (40000 / 15)) < 0.01, "COGS wave setup: MWA is 2666.67c")
            S.db.inventory[mainChar].bags = { [itemHerb] = 9 }
            Inv.ReconcileBasisSafe({ char = mainChar, econ = econ, now = clock })
            local qPostShrink, avgPostShrink = S.Basis(econ, itemHerb)
            w1Eq(qPostShrink, 9, "COGS wave conservation drops qty 10 -> 9")
            w1Check(math.abs(avgPostShrink - avgPreShrink) < 0.01, "COGS wave conservation preserves MWA 26s 67c (no phantom COGS inflation)")

            local itemSeasonal = 22789
            S.Append({ char = mainChar, econ = econ, type = "AH_BUY", itemID = itemSeasonal, qty = 10, unit = 5000, total = -50000, time = clock - 90 * 86400 })
            S.db.inventory[mainChar].bags[itemSeasonal] = 8
            Inv.ReconcileBasisSafe({ char = mainChar, econ = econ, now = clock, force = true })
            local qSeas, avgSeas = S.Basis(econ, itemSeasonal)
            w1Eq(qSeas, 8, "Seasonal >60d stock aligns qty 10 -> 8")
            w1Eq(avgSeas, 5000, "Seasonal >60d stock preserves original 50s unit avg")
        end

        local function testAllSixGuardsAndDebounce()
            -- (a) 0-tab Warbank on 16001 passes; >0 purchased tabs blocks until ScanBank persists DB.warbank
            resetWave1(1798050000)
            _G.Enum = { BagIndex = { Bank = -1, AccountBankTab_1 = 13 }, BankType = { Account = 2 } }
            local purchasedTabs = {}
            _G.C_Bank = { FetchPurchasedBankTabIDs = function(bt) return bt == 2 and purchasedTabs or {} end }
            S.Append({ char = mainChar, econ = econ, type = "AH_BUY", itemID = itemHerb, qty = 5, unit = 2000, total = -10000, time = clock - 100 })
            local resWb0 = Inv.ReconcileBasisSafe({ char = mainChar, econ = econ, now = clock })
            w1Check(resWb0 and resWb0.adjusted == 1 and S.Basis(econ, itemHerb) == 0,
                "Guard #3 (Warbank): 0 purchased tabs on 16001 passes immediately and resets basis")

            purchasedTabs = { 13 }
            S.Append({ char = mainChar, econ = econ, type = "AH_BUY", itemID = itemHerb, qty = 5, unit = 3000, total = -15000, time = clock + 10 })
            local resWbBlocked = Inv.ReconcileBasisSafe({ char = mainChar, econ = econ, now = clock + 20, force = true })
            w1Check(resWbBlocked and resWbBlocked.skipped == true and resWbBlocked.code == "warbank" and S.Basis(econ, itemHerb) == 5,
                "Guard #3 (Warbank): >0 purchased tabs blocks reset when DB.warbank.scannedAt == 0")
            local wbReason = Inv.GetBasisAutoResetPauseReason(econ, itemHerb)
            w1Check(type(wbReason) == "string" and wbReason:find("Warbank", 1, true) ~= nil,
                "GetBasisAutoResetPauseReason reports crisp Warbank pause reason")
            _G.NUM_BAG_SLOTS = 4
            _G.NUM_BANKBAGSLOTS = 0
            _G.C_Container = {
                GetContainerNumSlots = function(bag) return (bag == -1 or bag == 13) and 4 or 0 end,
                GetContainerItemInfo = function(bag, slot)
                    if bag == 13 and slot == 1 then
                        return { itemID = itemHerb, stackCount = 5, hyperlink = "|Hitem:" .. itemHerb .. "|h[Potion]|h", isBound = false }
                    end
                    return nil
                end,
            }
            Inv.ScanBank({ skipBasisReconcile = true })
            w1Check(S.db.warbank and (S.db.warbank.scannedAt or 0) > 0 and S.db.warbank.items[itemHerb] == 5,
                "ScanBank persists DB.warbank = { items, scannedAt } when tabs > 0")
            local resWbCounted = Inv.ReconcileBasisSafe({ char = mainChar, econ = econ, now = clock + 30, force = true })
            w1Check(resWbCounted and not resWbCounted.skipped and resWbCounted.adjusted == 0 and S.Basis(econ, itemHerb) == 5,
                "Guard #3 (Warbank): DB.warbank.items[id] counts in physQty so warbank stock is never wiped")
            _G.C_Bank = nil
            _G.C_Container = nil

            -- (b) >90d cold-storage bank alt (MerchantMasterDB.chars[alt].bank) -> basis preserved
            resetWave1(1798060000)
            local arcaniteID = 12360
            local coldBankAlt = "Normal-Horde-Forever-ColdVault"
            _G.MerchantMasterDB.itemIDs["Arcanite Bar"] = arcaniteID
            _G.MerchantMasterDB.chars[coldBankAlt] = {
                name = "ColdVault", economy = econ, faction = "Horde",
                bank = { ["Arcanite Bar"] = 20 },
            }
            S.Append({ char = mainChar, econ = econ, type = "AH_BUY", itemID = arcaniteID, qty = 20, unit = 50000, total = -1000000, time = clock - 120 * 86400 })
            local resCold = Inv.ReconcileBasisSafe({ char = mainChar, econ = econ, now = clock, force = true })
            w1Check(resCold and resCold.adjusted == 0 and S.Basis(econ, arcaniteID) == 20,
                "Guard #4 (Cold Storage): >90d bank alt holding 20x Arcanite Bar in hostChars.bank preserves basis")

            -- (c) Unrelated level-12 PvP alt (bankAt==0, mailAt==0) does NOT block main; touched alt DOES block
            resetWave1(1798070000)
            local pvpAlt = "Normal-Horde-Forever-PvpTwink"
            local touchedAlt = "Normal-Horde-Forever-HerbAlt"
            _G.MerchantMasterDB.chars[pvpAlt] = { name = "PvpTwink", economy = econ, faction = "Horde" }
            S.db.inventory[pvpAlt] = { econ = econ, updatedAt = clock, bags = {}, bank = {}, mail = {}, gear = {}, boundBags = {}, boundBank = {} }
            S.Append({ char = mainChar, econ = econ, type = "AH_BUY", itemID = itemHerb, qty = 5, unit = 2000, total = -10000, time = clock - 200 })
            S.db.guildInventory = { ["Normal-Horde:MainGuild"] = { econ = econ, guild = "MainGuild", updatedAt = clock - 14 * 86400, tabItems = {} } }
            local resUnrel = Inv.ReconcileBasisSafe({ char = mainChar, econ = econ, now = clock, force = true })
            w1Check(resUnrel and resUnrel.adjusted == 1 and S.Basis(econ, itemHerb) == 0,
                "Guard #4/#5: Unrelated unscanned PvP alt + 14d-old guild snapshot (0 deposits) do NOT block main's reset")

            _G.MerchantMasterDB.chars[touchedAlt] = { name = "HerbAlt", economy = econ, faction = "Horde" }
            S.db.inventory[touchedAlt] = { econ = econ, updatedAt = clock, bags = {}, bank = {}, mail = {}, gear = {}, boundBags = {}, boundBank = {} }
            S.Append({ char = touchedAlt, econ = econ, type = "AH_BUY", itemID = itemHerb, qty = 4, unit = 2500, total = -10000, time = clock - 100 })
            local resTouched = Inv.ReconcileBasisSafe({ char = mainChar, econ = econ, now = clock, force = true })
            w1Check(resTouched and resTouched.adjusted == 0 and resTouched.paused == 1 and S.Basis(econ, itemHerb) == 4,
                "Guard #4: Touched unscanned alt (DB.roll history) blocks itemHerb reset")
            w1Eq(Inv.GetBasisAutoResetPauseReason(econ, itemHerb), "Auto-reset paused: open Bank/Mail on HerbAlt",
                "GetBasisAutoResetPauseReason returns exact ASCII alt Bank/Mail pause reason")

            -- (d) Soulbound BoE copy (boundBank) subtracted from tradable physQty
            resetWave1(1798080000)
            local boeID = 10504
            S.Append({ char = mainChar, econ = econ, type = "AH_BUY", itemID = boeID, qty = 1, unit = 100000, total = -100000, time = clock - 500 })
            S.db.inventory[mainChar].bank = { [boeID] = 1 }
            S.db.inventory[mainChar].boundBank = { [boeID] = 1 }
            local resBound = Inv.ReconcileBasisSafe({ char = mainChar, econ = econ, now = clock, force = true })
            w1Check(resBound and resBound.adjusted == 1 and S.Basis(econ, boeID) == 0,
                "Guard #1 (Soulbound BoE): 1 soulbound banked copy subtracted from tradable physQty so BoE basis resets cleanly")

            -- (e) 32d Mail Safety: DB.lastItemPostAt[char][id] > mailAt within 32*86400s blocks
            resetWave1(1798090000)
            S.db.inventory[mainChar].mailAt = clock - 1000
            S.Append({ char = mainChar, econ = econ, type = "AH_BUY", itemID = itemHerb, qty = 5, unit = 2000, total = -10000, time = clock - 500 })
            S.Append({ char = mainChar, econ = econ, type = "AH_POST", itemID = itemHerb, qty = 5, unit = 3000, total = -100, time = clock - 400 })
            Inv.OnAuctionPosted(mainChar, itemHerb, 5, nil, clock - 400)
            w1Check(S.db.lastItemPostAt and S.db.lastItemPostAt[mainChar] and S.db.lastItemPostAt[mainChar][itemHerb] == clock - 400,
                "AH_POST / OnAuctionPosted records DB.lastItemPostAt")
            local t10d = clock + 10 * 86400
            local resPost32 = Inv.ReconcileBasisSafe({ char = mainChar, econ = econ, now = t10d, force = true })
            w1Check(resPost32 and resPost32.adjusted == 0 and resPost32.paused == 1 and S.Basis(econ, itemHerb) == 5,
                "Guard #4 (32d Mail Safety): lastPostAt > mailAt within 32d blocks auto-reset after 52h lot TTL")
            S.db.inventory[mainChar].mailAt = t10d
            local resPostOpened = Inv.ReconcileBasisSafe({ char = mainChar, econ = econ, now = t10d + 10, force = true })
            w1Check(resPostOpened and resPostOpened.adjusted == 1 and S.Basis(econ, itemHerb) == 0,
                "Guard #4 (32d Mail Safety): opening mailbox (mailAt >= lastPostAt) unblocks reset cleanly")

            -- (f) Guard #2 (bagInc, bankUnreadable, mailPaginated) + Guard #5 (Concrete Guild Deposit)
            resetWave1(1798100000)
            S.Append({ char = mainChar, econ = econ, type = "AH_BUY", itemID = itemHerb, qty = 5, unit = 2000, total = -10000, time = clock - 400 })
            local resBagInc = Inv.ReconcileBasisSafe({ char = mainChar, econ = econ, now = clock, bagInc = true, force = true })
            w1Check(resBagInc and resBagInc.skipped == true and resBagInc.code == "bag_incomplete" and S.Basis(econ, itemHerb) == 5,
                "Guard #2: bagInc blocks basis reset")
            local resBankUnr = Inv.ReconcileBasisSafe({ char = mainChar, econ = econ, now = clock, bankUnreadable = true, force = true })
            w1Check(resBankUnr and resBankUnr.skipped == true and resBankUnr.code == "bank_unreadable" and S.Basis(econ, itemHerb) == 5,
                "Guard #2: bankUnreadable blocks basis reset")
            S.db.inventory[mainChar].mailPaginated = true
            local resPag = Inv.ReconcileBasisSafe({ char = mainChar, econ = econ, now = clock, force = true })
            w1Check(resPag and resPag.skipped == true and resPag.code == "mail_paginated" and S.Basis(econ, itemHerb) == 5,
                "Guard #2: mailPaginated blocks basis reset")
            S.db.inventory[mainChar].mailPaginated = nil

            S.db.guildInventory = { ["Normal-Horde:BankGuild"] = { econ = econ, guild = "BankGuild", updatedAt = clock - 500, tabItems = {} } }
            S.Append({ char = mainChar, econ = econ, type = "GUILD_DEPOSIT", itemID = itemHerb, qty = 5, unit = 0, total = 0, time = clock - 100, extra = { guild = "BankGuild" } })
            local resGuildBlock = Inv.ReconcileBasisSafe({ char = mainChar, econ = econ, now = clock, force = true })
            w1Check(resGuildBlock and resGuildBlock.adjusted == 0 and resGuildBlock.paused == 1 and S.Basis(econ, itemHerb) == 5,
                "Guard #5 (Guild): GUILD_DEPOSIT newer than g.updatedAt blocks zero-reset")
            w1Check((Inv.GetBasisAutoResetPauseReason(econ, itemHerb) or ""):find("Guild Bank", 1, true) ~= nil,
                "GetBasisAutoResetPauseReason reports Guild Bank pause reason")

            -- (g) Neutral "Normal-Blackwater" / ":neutral" & empty charEntries fail-closed (F3 #4)
            resetWave1(1798110000)
            S.AddBasis("Normal-Blackwater", itemHerb, 5, 10000, nil, "buy")
            local resNeut = Inv.ReconcileBasisSafe({ char = mainChar, econ = "Normal-Blackwater", now = clock, force = true })
            w1Check(resNeut and resNeut.skipped == true and resNeut.code == "neutral" and S.Basis("Normal-Blackwater", itemHerb) == 5,
                "Guard #1 (Neutral): Normal-Blackwater fails closed and never wipes basis")
            S.AddBasis("Normal-Horde:neutral", itemHerb, 5, 10000, nil, "buy")
            local resNeut2 = Inv.ReconcileBasisSafe({ char = mainChar, econ = "Normal-Horde:neutral", now = clock, force = true })
            w1Check(resNeut2 and resNeut2.skipped == true and resNeut2.code == "neutral" and S.Basis("Normal-Horde:neutral", itemHerb) == 5,
                "Guard #1 (Neutral): Normal-Horde:neutral fails closed and never wipes basis")
            S.AddBasis("Empty-Alliance", itemHerb, 5, 10000, nil, "buy")
            local resEmpty = Inv.ReconcileBasisSafe({ char = "Empty-Alliance-Nobody", econ = "Empty-Alliance", now = clock, force = true })
            w1Check(resEmpty and resEmpty.skipped == true and resEmpty.code == "empty_roster" and S.Basis("Empty-Alliance", itemHerb) == 5,
                "Guard #1 (Empty Roster): #charEntries == 0 fails closed and never wipes basis")

            -- (h) Out-of-combat 2.5s trailing debounce + PLAYER_REGEN_ENABLED flush + memoization
            resetWave1(1798120000)
            S.Append({ char = mainChar, econ = econ, type = "AH_BUY", itemID = itemHerb, qty = 5, unit = 2000, total = -10000, time = clock - 100 })
            local queuedTimers = {}
            _G.C_Timer = { After = function(d, fn) queuedTimers[#queuedTimers + 1] = { delay = d, fn = fn } end }
            local inCombatFlag = true
            _G.InCombatLockdown = function() return inCombatFlag end
            w1Check(Inv.ScheduleBasisReconcile() == false and #queuedTimers == 0,
                "Combat lockdown defers ScheduleBasisReconcile without scheduling timer")
            inCombatFlag = false
            w1Check(Inv.FlushDeferredBasisReconcile() == true and #queuedTimers == 1 and queuedTimers[1].delay == 2.5,
                "FlushDeferredBasisReconcile schedules 2.5s trailing timer after combat ends")
            Inv.ScheduleBasisReconcile()
            w1Eq(#queuedTimers, 2, "Second ScheduleBasisReconcile queues newer trailing timer")
            queuedTimers[1].fn()
            w1Eq(S.Basis(econ, itemHerb), 5, "Superseded timer generation does not fire")
            queuedTimers[2].fn()
            w1Eq(S.Basis(econ, itemHerb), 0, "Latest trailing timer reconciles verified-zero basis cleanly")
            _G.C_Timer = nil
            _G.InCombatLockdown = function() return false end

            -- (i) Memoization skips repeated DB.days LIFO walks when (itemID, b.qty, physQty, accVer, guardSig) unchanged
            resetWave1(1798125000)
            local memoAlt = "Normal-Horde-Forever-MemoAlt"
            _G.MerchantMasterDB.chars[memoAlt] = { name = "MemoAlt", economy = econ, faction = "Horde" }
            S.db.inventory[memoAlt] = { econ = econ, updatedAt = clock, bags = {}, bank = {}, mail = {}, gear = {}, boundBags = {}, boundBank = {} }
            S.Append({ char = memoAlt, econ = econ, type = "AH_BUY", itemID = itemHerb, qty = 6, unit = 2000, total = -12000, time = clock - 500 })
            S.db.inventory[mainChar].bags = { [itemHerb] = 2 }
            local iterCount = 0
            local origIter = S.IterDays
            S.IterDays = function(...) iterCount = iterCount + 1; return origIter(...) end
            Inv.ReconcileBasisSafe({ char = mainChar, econ = econ, now = clock })
            Inv.ReconcileBasisSafe({ char = mainChar, econ = econ, now = clock + 1 })
            S.IterDays = origIter
            w1Eq(iterCount, 0, "Memoized paused/unchanged ReconcileBasisSafe executes 0 DB.days IterDays scans")

            -- (j) N4: Special-mode ReconcileBasisSafe (ignoreUnscannedMailAt / strictAllAltBanks) must NOT read/write pauseReasonCache
            resetWave1(1798130000)
            S.db.inventory[mainChar].mailAt = 0
            S.Append({ char = mainChar, econ = econ, type = "AH_BUY", itemID = itemHerb, qty = 5, unit = 2000, total = -10000, time = clock - 100 })
            local normalPauseBefore = Inv.GetBasisAutoResetPauseReason(econ, itemHerb)
            w1Check(type(normalPauseBefore) == "string" and normalPauseBefore:find("Mail", 1, true) ~= nil,
                "N4: Normal mode reports Mail pause reason when mainChar mailAt==0")
            local resSpecialMail = Inv.ReconcileBasisSafe({
                char = mainChar, econ = econ, now = clock,
                ignoreUnscannedMailAt = true,
                liveBags = { [itemHerb] = 5 }, liveBagSlots = 1,
            })
            w1Check(resSpecialMail and resSpecialMail.ok and resSpecialMail.adjusted == 0,
                "N4: Special-mode ignoreUnscannedMailAt call with matching liveBags finishes with adjusted==0")
            local normalPauseAfter = Inv.GetBasisAutoResetPauseReason(econ, itemHerb)
            w1Eq(normalPauseAfter, normalPauseBefore,
                "N4: Special-mode ignoreUnscannedMailAt does NOT pollute pauseReasonCache for GetBasisAutoResetPauseReason")
            local strictAlt = "Normal-Horde-Forever-StrictAlt"
            _G.MerchantMasterDB.chars[strictAlt] = { name = "StrictAlt", economy = econ, faction = "Horde" }
            S.db.inventory[strictAlt] = { econ = econ, updatedAt = clock, bags = {}, bank = {}, mail = {}, gear = {}, boundBags = {}, boundBank = {} }
            local resSpecialStrict = Inv.ReconcileBasisSafe({
                char = mainChar, econ = econ, now = clock,
                strictAllAltBanks = true,
            })
            w1Check(resSpecialStrict and resSpecialStrict.skipped == true and resSpecialStrict.code == "strict_alt_bank",
                "N4: Special-mode strictAllAltBanks skips on unscanned alt bank")
            w1Eq(Inv.GetBasisAutoResetPauseReason(econ, itemHerb), normalPauseBefore,
                "N4: Special-mode strictAllAltBanks does NOT leak into pauseReasonCache for GetBasisAutoResetPauseReason")
        end

        local function testCaptureVariantAndG10()
            if not _G.CreateFrame then
                _G.CreateFrame = function()
                    return {
                        RegisterEvent = function() end,
                        UnregisterEvent = function() end,
                        SetScript = function() end,
                    }
                end
            end
            if not host.ArmoryData then
                assert(loadfile(root .. "ArmoryData.lua"))("MerchantMaster", host)
            end
            if not host.Analytics.Capture then
                assert(loadfile(root .. "Analytics/Capture.lua"))("MerchantMaster", host)
            end
            local Cap = host.Analytics.Capture
            resetWave1(1798130000)
            Cap._testReady = true
            host.ItemName = function(id) return "Item #" .. tostring(id) end
            local origModelItemName = M.ItemName
            M.ItemName = function(id) return "Item #" .. tostring(id) end
            local origADIsLoaded = host.ArmoryData.IsLoaded
            host.ArmoryData.IsLoaded = function() return false end

            local glID = 10504
            local glLink = "|cff1eff00|Hitem:10504::::::::::::1:12761|h[Green Lens of Shadow Wrath]|h|r"
            local rodID = 12985
            local rodLink = "|cff0070dd|Hitem:12985:::::::::::::|h[Ring of Defense]|h|r"
            local bagCounts = {}
            local curGold = 500000
            _G.GetItemCount = function(id) return bagCounts[id] or 0 end
            _G.GetMoney = function() return curGold end

            local ahInfoByID = {
                [91001] = { auctionID = 91001, itemID = glID, itemLink = glLink, itemName = "Green Lens of Shadow Wrath", itemKey = { itemID = glID, itemLevel = 45, itemSuffix = 14340 }, quantity = 1, buyoutAmount = 150000 },
                [91002] = { auctionID = 91002, itemID = glID, itemKey = { itemID = glID, itemLevel = 45, itemSuffix = 14340 }, quantity = 1, buyoutAmount = 160000 },
                [91003] = { auctionID = 91003, itemID = rodID, itemLink = rodLink, itemName = "Ring of Defense", itemKey = { itemID = rodID, itemLevel = 22, itemSuffix = 0 }, quantity = 1, buyoutAmount = 50000 },
                [91004] = { auctionID = 91004, itemID = rodID, itemLink = rodLink, quantity = 1, buyoutAmount = 50000 },
                [91005] = { auctionID = 91005, itemID = glID, itemLink = glLink, itemName = "Green Lens of Shadow Wrath", itemKey = { itemID = glID, itemLevel = 45, itemSuffix = 14340 }, quantity = 1, buyoutAmount = 300000 },
            }
            _G.C_AuctionHouse = {
                GetAuctionInfoByID = function(aid) return ahInfoByID[aid] end,
                PlaceBid = function() end,
                CancelAuction = function() end,
                GetCancelCost = function() return 0 end,
                GetNumOwnedAuctions = function() return 0 end,
            }
            Cap.InstallHooks()

            _G.C_AuctionHouse.PlaceBid(91001, 150000)
            Cap.OnEvent(nil, "AUCTION_HOUSE_PURCHASE_COMPLETED", 91001)
            _G.C_AuctionHouse.PlaceBid(91002, 160000)
            Cap.OnEvent(nil, "AUCTION_HOUSE_PURCHASE_COMPLETED", 91002)
            _G.C_AuctionHouse.PlaceBid(91003, 50000)
            Cap.OnEvent(nil, "AUCTION_HOUSE_PURCHASE_COMPLETED", 91003)
            _G.C_AuctionHouse.CancelAuction(91004)
            Cap.OnEvent(nil, "AUCTION_CANCELED", 91004)
            -- Non-buyout bid -> PLAYER_MONEY records AH_BID + recentAHBids with link/key -> later won-bid mail invoice (L1274)
            _G.C_AuctionHouse.PlaceBid(91005, 195000)
            curGold = curGold - 195000
            Cap.OnEvent(nil, "PLAYER_MONEY")

            local liveBuyNoMeta = S.Append({ char = mainChar, econ = econ, type = "AH_BUY", itemID = glID, qty = 1, unit = 175000, total = -175000, time = clock - 10, where = "Auction House", extra = {} })
            local inbox = {
                [1] = { subj = "Auction won: Green Lens of Shadow Wrath", itemName = "Green Lens of Shadow Wrath", id = glID, qty = 1, bid = 175000, seller = "LensSellerA", link = glLink },
                [2] = { subj = "Auction won: Green Lens of Shadow Wrath", itemName = "Green Lens of Shadow Wrath", id = glID, qty = 1, bid = 185000, seller = "LensSellerB", link = glLink },
                [3] = { subj = "Auction won: Ring of Defense", itemName = "Ring of Defense", id = rodID, qty = 1, bid = 45000, seller = "RingSeller", link = rodLink },
                [4] = { subj = "Auction won: Green Lens of Shadow Wrath", itemName = "Green Lens of Shadow Wrath", id = glID, qty = 1, bid = 195000, seller = "BidSeller", link = glLink },
            }
            _G.GetInboxNumItems = function() return #inbox, #inbox end
            _G.GetInboxHeaderInfo = function(idx)
                local m = inbox[idx]; if not m then return nil end
                return 134400, 134400, "Auction House", m.subj, 0, 0, 29, 1, false, false, false, false, false
            end
            _G.GetInboxInvoiceInfo = function(idx)
                local m = inbox[idx]; if not m then return nil end
                return "buyer", m.itemName, m.seller, m.bid, m.bid, 0, 0, 0, 0, 0, m.qty, false
            end
            _G.GetInboxItem = function(idx, slot)
                local m = inbox[idx]; if not m or slot ~= 1 then return nil end
                return m.itemName, m.id, 134400, m.qty, 2, true
            end
            _G.GetInboxItemLink = function(idx, slot)
                local m = inbox[idx]; if not m or slot ~= 1 then return nil end
                return m.link
            end
            Cap.OnEvent(nil, "MAIL_SHOW")
            Cap.OnEvent(nil, "MAIL_INBOX_UPDATE")
            for slotIdx, iid in ipairs({ glID, glID, rodID, glID }) do
                Cap._preTakeMail(slotIdx, 1)
                bagCounts[iid] = (bagCounts[iid] or 0) + 1
                Cap.OnEvent(nil, "BAG_UPDATE_DELAYED")
            end

            local todayKey = S.DayKey(clock)
            local buyRowsByAmt = {}
            local cancelRodRow = nil
            S.IterDays(todayKey, todayKey, function(_, rows)
                for _, r in ipairs(rows or {}) do
                    if r.type == "AH_BUY" then
                        buyRowsByAmt[math.abs(r.total or 0)] = r
                    elseif r.type == "AH_CANCEL" and r.itemID == rodID then
                        cancelRodRow = r
                    end
                end
            end)

            local r91001 = buyRowsByAmt[150000]
            w1Check(r91001 and r91001.extra.itemLink == glLink and r91001.extra.itemName == "Green Lens of Shadow Wrath"
                and r91001.extra.variant == "Green Lens of Shadow Wrath",
                "PlaceBid->AH_BUY preserves itemLink, itemName, and variant on bonus-ID Green Lens of Shadow Wrath")
            local r91002 = buyRowsByAmt[160000]
            w1Check(r91002 and r91002.extra.variant == "of Shadow Wrath",
                "PlaceBid->AH_BUY with uncached itemKey-only resolves canonical suffix variant via ArmoryData.GetSuffixName")
            local r91003 = buyRowsByAmt[50000]
            w1Check(r91003 and r91003.extra.itemLink == rodLink and r91003.extra.itemName == "Ring of Defense" and r91003.extra.variant == nil,
                "PlaceBid->AH_BUY on uncached Ring of Defense keeps itemLink/itemName with variant==nil (no bogus 'of Defense')")
            w1Check(cancelRodRow and cancelRodRow.extra.variant == nil,
                "CancelAuction on uncached Ring of Defense keeps variant==nil (rejects ^Item #%d+$ placeholder)")
            w1Check(liveBuyNoMeta.extra.seller == "LensSellerA" and liveBuyNoMeta.extra.itemLink == glLink
                and liveBuyNoMeta.extra.itemName == "Green Lens of Shadow Wrath"
                and liveBuyNoMeta.extra.variant == "Green Lens of Shadow Wrath",
                "confirmBuyerInvoices enrichment (L1236) populates itemLink, itemName, and variant on existing AH_BUY")
            local rOffInv = buyRowsByAmt[185000]
            w1Check(rOffInv and rOffInv.extra.offlineInvoice == true and rOffInv.extra.itemLink == glLink
                and rOffInv.extra.itemName == "Green Lens of Shadow Wrath"
                and rOffInv.extra.variant == "Green Lens of Shadow Wrath",
                "confirmBuyerInvoices offline invoice (L1277) preserves itemLink, itemName, and variant on AH_BUY")
            local rBidInv = buyRowsByAmt[195000]
            w1Check(rBidInv and rBidInv.extra.fromBid == true and rBidInv.extra.itemLink == glLink
                and rBidInv.extra.itemName == "Green Lens of Shadow Wrath"
                and rBidInv.extra.variant == "Green Lens of Shadow Wrath",
                "confirmBuyerInvoices won-bid invoice (L1274) preserves itemLink, itemName, and variant on AH_BUY")
            local rRodInv = buyRowsByAmt[45000]
            w1Check(rRodInv and rRodInv.extra.itemLink == rodLink and rRodInv.extra.itemName == "Ring of Defense" and rRodInv.extra.variant == nil,
                "confirmBuyerInvoices on uncached Ring of Defense keeps variant==nil (no bogus 'of Defense')")

            -- Guard #2 _deferredBagScan + FlushDeferredBagScan trigger
            Cap._deferredBagScan = true
            S.AddBasis(econ, itemHerb, 5, 10000, nil, "buy")
            local resDef = Inv.ReconcileBasisSafe({ char = mainChar, econ = econ, now = clock, force = true })
            w1Check(resDef and resDef.skipped == true and resDef.code == "deferred_bag_scan",
                "Guard #2: Capture._deferredBagScan blocks ReconcileBasisSafe")
            local flushTimers = {}
            _G.C_Timer = { After = function(d, fn) flushTimers[#flushTimers + 1] = { delay = d, fn = fn } end }
            w1Check(Cap.FlushDeferredBagScan() == true and Cap._deferredBagScan == nil and #flushTimers == 1 and flushTimers[1].delay == 2.5,
                "Capture.FlushDeferredBagScan triggers 2.5s ReconcileBasisSafe debounce cleanly")
            _G.C_Timer = nil

            host.ArmoryData.IsLoaded = origADIsLoaded
            M.ItemName = origModelItemName
            Cap._testReady = nil

            -- Lua 5.1 Bytecode & Pure ASCII Audit (G10)
            local function auditLua51File(filePath)
                local fh = assert(io.open(filePath, "rb"))
                local src = fh:read("*a")
                fh:close()
                local nonAscii = 0
                for i = 1, #src do
                    if src:byte(i) > 127 then nonAscii = nonAscii + 1 end
                end
                local fn, err = loadfile(filePath)
                w1Check(fn ~= nil, "Compile " .. filePath .. ": " .. tostring(err))
                local dump = string.dump(fn)
                local intSize, sizeT, instSize, numSize = dump:byte(8), dump:byte(9), dump:byte(10), dump:byte(11)
                local pos = 13
                local function readU8() local b = dump:byte(pos); pos = pos + 1; return b end
                local function readInt(sz)
                    local v = 0
                    for i = 0, sz - 1 do v = v + dump:byte(pos + i) * (256 ^ i) end
                    pos = pos + sz
                    return v
                end
                local function skipStr() local sl = readInt(sizeT); pos = pos + sl end
                local maxLocals, maxUpvalues, setGlobalCount = 0, 0, 0
                local function readProto()
                    skipStr(); readInt(intSize); readInt(intSize)
                    local nups = readU8(); local numparams = readU8(); readU8(); readU8()
                    if nups > maxUpvalues then maxUpvalues = nups end
                    local codeN = readInt(intSize)
                    for _ = 1, codeN do
                        if dump:byte(pos) % 64 == 7 then setGlobalCount = setGlobalCount + 1 end
                        pos = pos + instSize
                    end
                    local constN = readInt(intSize)
                    for _ = 1, constN do
                        local t = readU8()
                        if t == 1 then pos = pos + 1
                        elseif t == 3 then pos = pos + numSize
                        elseif t == 4 then skipStr() end
                    end
                    local subN = readInt(intSize)
                    for _ = 1, subN do readProto() end
                    local lineN = readInt(intSize)
                    pos = pos + lineN * intSize
                    local locN = readInt(intSize)
                    local evs = {}
                    for _ = 1, locN do
                        skipStr()
                        local spc, epc = readInt(intSize), readInt(intSize)
                        evs[#evs + 1] = { pc = spc, d = 1 }
                        evs[#evs + 1] = { pc = epc + 1, d = -1 }
                    end
                    table.sort(evs, function(a, b) if a.pc ~= b.pc then return a.pc < b.pc end; return a.d < b.d end)
                    local cur = numparams
                    if cur > maxLocals then maxLocals = cur end
                    for i = 1, #evs do cur = cur + evs[i].d; if cur > maxLocals then maxLocals = cur end end
                    local upN = readInt(intSize)
                    for _ = 1, upN do skipStr() end
                end
                readProto()
                return nonAscii, maxLocals, maxUpvalues, setGlobalCount
            end

            for _, rel in ipairs({ "Analytics/Inventory.lua", "Analytics/Capture.lua" }) do
                local na, ml, mu, sg = auditLua51File(root .. rel)
                w1Eq(na, 0, "G10: " .. rel .. " is pure ASCII")
                w1Eq(sg, 0, "G10: " .. rel .. " has OP_SETGLOBAL == 0")
                w1Check(ml <= 180 and mu <= 52, string.format("G10: %s Lua 5.1 caps safe (locals=%d/200, upvalues=%d/60)", rel, ml, mu))
            end
        end

        local function testCluster1BuyAndSellerMailGuards()
            -- (1) AH_BUY after mailAt > 0 pauses ReconcileBasisSafe (lb > mailAt) and releases when mailAt >= lb
            resetWave1(1798200000)
            local buyAt = clock - 100
            S.db.inventory[mainChar].mailAt = clock - 300
            S.Append({ char = mainChar, econ = econ, type = "AH_BUY", itemID = itemHerb, qty = 5, unit = 2000, total = -10000, time = buyAt })
            local resBuyPause = Inv.ReconcileBasisSafe({ char = mainChar, econ = econ, now = clock, force = true })
            w1Check(resBuyPause and resBuyPause.adjusted == 0 and resBuyPause.paused == 1 and S.Basis(econ, itemHerb) == 5,
                "Cluster1: AH_BUY newer than mailAt pauses ReconcileBasisSafe and preserves basis")
            S.db.inventory[mainChar].mailAt = clock
            local resBuyRelease = Inv.ReconcileBasisSafe({ char = mainChar, econ = econ, now = clock + 10, force = true })
            w1Check(resBuyRelease and resBuyRelease.adjusted == 1 and S.Basis(econ, itemHerb) == 0,
                "Cluster1: opening mailbox (mailAt >= lastItemBuyAt) unblocks basis reset")

            -- (2) AH_BUY RecordInTransitMail 5s cross-source dedup + unrelated AcceptMailboxSnapshot within 3600s preserves basis
            resetWave1(1798210000)
            S.db.inventory[mainChar].mailAt = clock - 1000
            S.Append({ char = mainChar, econ = econ, type = "AH_BUY", itemID = itemHerb, qty = 5, unit = 2000, total = -10000, time = clock - 10 })
            Inv.RecordInTransitMail(mainChar, { { itemID = itemHerb, qty = 5 } }, 0, clock - 10, "Auction House", econ, { ahSource = "cart_buyer", dedupWindowSec = 5 })
            Inv.RecordInTransitMail(mainChar, { { itemID = itemHerb, qty = 5 } }, 0, clock - 8, "Auction House", econ, { ahSource = "capture", dedupWindowSec = 5 })
            local trCount = #(S.db.inTransitMail or {})
            local bdBeforeSnap = Inv.GetItemBreakdown(itemHerb, econ)
            w1Check(trCount == 1 and bdBeforeSnap and (bdBeforeSnap.inTransit or 0) == 5,
                "Cluster1: 5s cross-source dedup merges cart_buyer and capture AH in-transit records (count=" .. tostring(trCount) .. ")")
            Inv.AcceptMailboxSnapshot(mainChar, {}, { fullScan = true, snapshotAt = clock + 1200 })
            local bdAfterSnap = Inv.GetItemBreakdown(itemHerb, econ)
            local resSnapKeep = Inv.ReconcileBasisSafe({ char = mainChar, econ = econ, now = clock + 1210, force = true })
            w1Check(#(S.db.inTransitMail or {}) == 1 and (bdAfterSnap.inTransit or 0) == 5
                and resSnapKeep and resSnapKeep.adjusted == 0 and S.Basis(econ, itemHerb) == 5,
                "Cluster1: empty mailbox snapshot within 3600s does not clear AH inTransitMail or wipe basis")

            -- (3) Open mailbox unlooted AH seller gold (item-specific & unresolved) pauses ReconcileBasisSafe before AH_SELL
            resetWave1(1798220000)
            local itemOther = 4306
            S.AddBasis(econ, itemHerb, 5, 10000, nil, "buy")
            S.AddBasis(econ, itemOther, 5, 10000, nil, "buy")
            S.db.inventory[mainChar].mailAt = clock - 10
            S.db.inventory[mainChar].ahSellerGoldByItem = { [itemHerb] = 5000 }
            local resSellerItem = Inv.ReconcileBasisSafe({ char = mainChar, econ = econ, now = clock, force = true })
            w1Check(resSellerItem and resSellerItem.paused == 1 and S.Basis(econ, itemHerb) == 5 and S.Basis(econ, itemOther) == 0,
                "Cluster1: ahSellerGoldByItem pauses only the pending AH-sale item and preserves basis before AH_SELL")
            w1Check((Inv.GetBasisAutoResetPauseReason(econ, itemHerb) or ""):find("collect AH sale mail", 1, true) ~= nil,
                "Cluster1: pause reason reports 'collect AH sale mail'")

            S.AddBasis(econ, itemOther, 5, 10000, nil, "buy")
            S.db.inventory[mainChar].ahSellerUnresolvedGold = 12000
            local resSellerGlobal = Inv.ReconcileBasisSafe({ char = mainChar, econ = econ, now = clock + 10, force = true })
            w1Check(resSellerGlobal and resSellerGlobal.adjusted == 0 and S.Basis(econ, itemOther) == 5,
                "Cluster1: ahSellerUnresolvedGold globally pauses basis reset across economy")
        end

        testLifoAndCogs()
        testAllSixGuardsAndDebounce()
        testCaptureVariantAndG10()
        testCluster1BuyAndSellerMailGuards()

        -- Restore globals cleanly
        host.ItemName = saved.itemNameFn
        host.app.charKey = saved.appCharKey
        _G.MerchantMasterLedgerDB = saved.ledger
        _G.MerchantMasterDB = saved.hostDB
        _G.time = saved.time
        _G.C_Timer = saved.timer
        _G.InCombatLockdown = saved.combat
        _G.C_Bank = saved.bank
        _G.Enum = saved.enum
        _G.C_Container = saved.container
        _G.GetItemInfo = saved.getItemInfo
        _G.C_Item = saved.cItem
        _G.C_AuctionHouse = saved.cah
        _G.GetMoney = saved.getMoney
        _G.GetInboxNumItems = saved.getInboxNum
        _G.GetInboxHeaderInfo = saved.getInboxHdr
        _G.GetInboxInvoiceInfo = saved.getInboxInv
        _G.GetInboxItem = saved.getInboxItem
        _G.GetInboxItemLink = saved.getInboxLink
        _G.GetItemCount = saved.itemCount
        _G.BankFrame = saved.bankFrame
        _G.NUM_BAG_SLOTS = saved.numBag
        _G.NUM_BANKBAGSLOTS = saved.numBankBag
        _G.CreateFrame = saved.createFrame
        S.Init()
        M.Invalidate()

        print(string.format("PASS: Wave 1 Inventory safe basis reconciliation & Capture AH_BUY variant suite (%d assertions)", w1Assertions))
    end
    runWave1Suite()
end
