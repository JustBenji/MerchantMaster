local addonName, host = ...
host.Analytics = host.Analytics or {}
local ns = host.Analytics
_G.MerchantMasterAnalytics = ns
local function H()
    return host
end

local Model = { generation=1 }; ns.Model = Model
Model.TYPE_LABELS = {
    AH_BUY = "AH Buy", AH_POST = "AH Post", AH_SELL = "AH Sell",
    AH_CANCEL = "AH Cancel", AH_EXPIRE = "AH Expire",
    AH_BID = "AH Bid", AH_OUTBID = "AH Outbid",
    VENDOR_BUY = "Vendor Buy", VENDOR_SELL = "Vendor Sell", VENDOR_BUYBACK = "Buyback",
    TRAINER_FEE = "Trainer Fee",
    GUILD_DEPOSIT = "Guild Deposit", GUILD_WITHDRAW = "Guild Withdraw",
    CRAFT = "Craft", DESTROY = "Destroy",
    DISENCHANT_BROKEN = "DE Broken", DISENCHANT_RECEIVE = "DE Receive",
    WRIT_TURNIN = "Writ Turn-In", CRATE_TURNIN = "Crate Turn-In",
    POUCH_MONEY = "Coin Pouch", QUEST_MONEY = "Quest Gold",
    FAVOR_GAIN = "Favor Gain", FAVOR_SPEND = "Favor Spend",
    STANDING = "Standing", ADJUST = "Adjust",
    REPAIR = "Repair", POSTAGE = "Postage", MONEY_TRANSFER = "Transfer",
    MAIL_ITEM = "Mail Item",
    COD_BUY = "COD Buy", COD_SELL = "COD Sell",
    TRADE_BUY = "Trade Buy", TRADE_SELL = "Trade Sell",
    LOOT = "Loot", GATHER = "Gather", MONEY_LOOT = "Loot Gold",
    OTHER_INCOME = "Other Income", OTHER_EXPENSE = "Other Expense",
    AUCTION_LOG = "Auction Log",
}
local Store=ns.Store
local pairs,ipairs,next,type,tonumber,tostring=pairs,ipairs,next,type,tonumber,tostring
local floor,min,max,abs=math.floor,math.min,math.max,math.abs
local strlower,strfind=string.lower,string.find
local tsort,tconcat=table.sort,table.concat
-- Only the deferred aggregate worker yields; synchronous callers share these calculations.
local preparer,workCount
local function checkpoint()
    if preparer and coroutine.running()==preparer then
        workCount=(workCount or 0)+1
        if workCount>=40 then workCount=0; coroutine.yield() end
    end
end
local function sortRows(rows,less)
    if not preparer or coroutine.running()~=preparer then tsort(rows,less); return end
    local width,n=1,#rows
    while width<n do
        local merged={}
        for first=1,n,width*2 do
            local left,right,mid,last=first,first+width,min(n,first+width-1),min(n,first+width*2-1)
            for out=first,last do
                checkpoint()
                if left<=mid and (right>last or not less(rows[right],rows[left])) then merged[out]=rows[left]; left=left+1
                else merged[out]=rows[right]; right=right+1 end
            end
        end
        for i=1,n do checkpoint(); rows[i]=merged[i] end
        width=width*2
    end
end
local function isSecret(v)
    if _G.issecretvalue and _G.issecretvalue(v) == true then return true end
    if type(v) == "table" and _G.issecrettable and _G.issecrettable(v) == true then return true end
    return false
end
local function finiteNum(v)
    if isSecret(v) then return nil end
    local n = tonumber(v)
    if n and n == n and n ~= math.huge and n ~= -math.huge then return n end
    return nil
end
local function posNum(a, b, c)
    local n = finiteNum(a)
    if n and n > 0 then return n end
    if b ~= nil then
        n = finiteNum(b)
        if n and n > 0 then return n end
    end
    if c ~= nil then
        n = finiteNum(c)
        if n and n > 0 then return n end
    end
    return nil
end
local function saleNetRevenue(r, extra)
    if r.type == "AH_SELL" then
        local g = extra and finiteNum(extra.gross)
        if g ~= nil then
            return g - (tonumber(extra.fee) or 0)
        end
        return (tonumber(r.total) or 0) - (tonumber(extra and extra.depositReturned) or 0)
    end
    return tonumber(r.total) or 0
end
local function saleGrossRevenue(r, extra, netRev)
    local g = extra and finiteNum(extra.gross)
    if g ~= nil then return g end
    return (netRev ~= nil and netRev or saleNetRevenue(r, extra)) + (tonumber(extra and extra.fee) or 0)
end
local function nowSec()
    local t = _G.time and _G.time()
    local n = finiteNum(t)
    if n then return n end
    return (os and os.time and os.time()) or 0
end
local function tbl(v) return type(v)=="table" and v or {} end
local function db()
    local d = Store.db or _G.MerchantMasterLedgerDB
    return type(d) == "table" and d or {}
end
local function resolveCharFaction(char)
    local mmdb=type(_G.MerchantMasterDB)=="table" and _G.MerchantMasterDB or nil
    local meta=mmdb and type(mmdb.chars)=="table" and mmdb.chars[char]
    if type(meta)=="table" and type(meta.faction)=="string" and meta.faction~="" then return meta.faction end
    local invChar=tbl(db().inventory)[char]
    if type(invChar)=="table" and type(invChar.faction)=="string" and invChar.faction~="" then return invChar.faction end
    local econ=(type(meta)=="table" and (meta.economy or meta.econ))
        or (type(invChar)=="table" and (invChar.economyKey or invChar.econ))
        or Store.DeriveEcon(char,"")
    if type(econ)=="string" and econ~="" then
        local fac=econ:match("^[^%-]+%-([^%-]+)$") or econ:match("^[^%-]+%-([^%-]+)%-")
        if fac=="Horde" or fac=="Alliance" or fac=="Neutral" then return fac end
    end
    return nil
end
local function charMatches(char,f)
    if f.chars and f.chars[char]~=true then return false end
    if f.char and f.char~="all" and f.char~=char then return false end
    if f.econ then
        local mmdb=type(_G.MerchantMasterDB)=="table" and _G.MerchantMasterDB or nil
        local meta=mmdb and type(mmdb.chars)=="table" and mmdb.chars[char]
        local invChar=tbl(db().inventory)[char]
        local econ=(type(meta)=="table" and (meta.economy or meta.econ))
            or (type(invChar)=="table" and (invChar.economyKey or invChar.econ))
            or nil
        if char~=f.econ and econ~=f.econ and Store.DeriveEcon(char)~=f.econ then return false end
    end
    if f.faction and f.faction~="all" then
        if resolveCharFaction(char)~=f.faction then return false end
    end
    return true
end
local function rollKeyMatches(key,f)
    return charMatches(key,f)
end
function Model.CharShort(char)
    if type(char)~="string" or char=="" then return "-" end
    local mmdb=type(_G.MerchantMasterDB)=="table" and _G.MerchantMasterDB or nil
    local hostChars=mmdb and type(mmdb.chars)=="table" and mmdb.chars
    local info=hostChars and hostChars[char]
    if type(info)=="table" and type(info.name)=="string" and info.name~="" then
        local econ=tostring(info.economy or Store.DeriveEcon(char) or ""):gsub("%-","/")
        return econ~="" and (info.name.." ("..econ..")") or info.name
    end
    local econ,_,player=char:match("^([^%-]+%-[^%-]+)%-(.-)%-([^%-]+)$")
    if player and econ then return player.." ("..econ:gsub("%-","/")..")" end
    return char
end
function Model.NormalizeCounterparty(name)
    if (_G.issecretvalue and _G.issecretvalue(name)) or type(name)~="string" then return "" end
    local t=name:match("^%s*(.-)%s*$")
    if not t or t=="" then return "" end
    local h=H()
    local mh=(h and h.MailHelper) or ns.MailHelper
    if mh and type(mh.NormalizeCharacterName)=="function" then
        local okN,res=pcall(mh.NormalizeCharacterName,t)
        if okN and not (_G.issecretvalue and _G.issecretvalue(res)) and type(res)=="string" and res~="" then
            t=res:match("^%s*(.-)%s*$") or res
        end
    end
    local base,suffix=t:match("^(.-)%-([^%-]+)$")
    if base and base~="" and suffix and suffix~="" then
        local rawRealm=(_G.GetRealmName and _G.GetRealmName()) or ""
        if (_G.issecretvalue and _G.issecretvalue(rawRealm)) or type(rawRealm)~="string" then rawRealm="" end
        rawRealm=rawRealm:match("^%s*(.-)%s*$") or ""
        if rawRealm=="" and Store and Store.CurrentCharAndEcon then
            local curChar=Store.CurrentCharAndEcon()
            if type(curChar)=="string" then
                local _,realmPart=curChar:match("^([^%-]+%-[^%-]+)%-(.-)%-([^%-]+)$")
                if realmPart and realmPart~="" then rawRealm=realmPart:match("^%s*(.-)%s*$") or "" end
            end
        end
        if rawRealm~="" then
            local compactRealm=rawRealm:gsub("%s+","")
            local sufLow=strlower(suffix:match("^%s*(.-)%s*$") or "")
            local sufCompact=strlower(suffix:gsub("%s+",""))
            if sufLow==strlower(rawRealm) or sufLow==strlower(compactRealm) or sufCompact==strlower(compactRealm) then
                t=base:match("^%s*(.-)%s*$") or base
            end
        end
    end
    return strlower(t)
end
local function contains(s,needle) return needle=="" or strfind(strlower(tostring(s or "")),needle,1,true)~=nil end
local function sortedKeys(t) local keys={}; for k in pairs(t) do keys[#keys+1]=k end; tsort(keys); return keys end
local function professionMatches(itemID,needle)
    local h=H(); local recipes=h and h.RECIPES_BY_OUTPUT and h.RECIPES_BY_OUTPUT[itemID]
    if type(recipes)=="table" then
        if recipes.prof or recipes.profession or recipes.professionName or recipes.profKey or recipes.category then recipes={recipes} end
        for _,recipe in pairs(recipes) do if type(recipe)=="table" and contains(recipe.prof or recipe.profession or recipe.professionName or recipe.profKey or recipe.category,needle) then return true end end
    end
    local writ=Model.GetIndexes().WRIT_BY_ITEM[itemID]
    return type(writ)=="table" and contains(writ.prof or writ.profession or writ.category or writ.tier or "",needle) or false
end
local function parseDayNoon(dayStr, fallbackTs)
    if type(dayStr)~="string" then return fallbackTs end
    local y,m,dy=dayStr:match("^(%d+)%-(%d+)%-(%d+)$")
    if not y then return fallbackTs end
    local tf=(os and os.time) or _G.time
    if not tf then return fallbackTs end
    local ok,ts=pcall(tf,{year=tonumber(y),month=tonumber(m),day=tonumber(dy),hour=12,min=0,sec=0})
    if ok and finiteNum(ts) then return ts end
    return fallbackTs
end
local function parseDayHour(dayStr, hrNum)
    if type(dayStr)~="string" then return nil end
    local y,m,dy=dayStr:match("^(%d+)%-(%d+)%-(%d+)$")
    if not y then return nil end
    local hr=finiteNum(hrNum)
    if not hr or hr<0 or hr>23 then return nil end
    local tf=(os and os.time) or _G.time
    if not tf then return nil end
    local ok,ts=pcall(tf,{year=tonumber(y),month=tonumber(m),day=tonumber(dy),hour=floor(hr),min=0,sec=0})
    if ok and finiteNum(ts) then return ts end
    return nil
end
local function shiftDayKey(dayStr, deltaDays, fallbackNow)
    deltaDays=floor((tonumber(deltaDays) or 0)+0.5)
    if deltaDays==0 and type(dayStr)=="string" then return dayStr end
    local y,m,dy
    if type(dayStr)=="string" then y,m,dy=dayStr:match("^(%d+)%-(%d+)%-(%d+)$") end
    local tf=(os and os.time) or _G.time
    if y and tf then
        local ok,ts=pcall(tf,{year=tonumber(y),month=tonumber(m),day=tonumber(dy)+deltaDays,hour=12,min=0,sec=0})
        if ok and finiteNum(ts) then return Store.DayKey(ts) end
    end
    local base=fallbackNow or nowSec()
    return Store.DayKey(base+deltaDays*86400)
end
function Model.PeriodBounds(period,now)
    now=now or nowSec(); local today=Store.DayKey(now)
    if period=="all" then return "0000-00-00","9999-99-99" end
    local n=tonumber(tostring(period or ""):match("^(%d+)d$"))
    local days=period=="today" and 0 or (n and n-1) or 29
    return shiftDayKey(today,-days,now),today
end
local indexes,indexHost
function Model.GetIndexes()
    local h=H()
    if indexes and indexHost==h then return indexes end
    indexes={RECIPE_BY_SCROLL={},RECIPE_BY_SPELL={},WRIT_BY_ITEM={},WRIT_BY_QUEST={},CRATE_BY_QUEST={}}; indexHost=h
    if not h then return indexes end
    for _,rec in pairs(h.RECIPES or {}) do
        if rec.recipeItemID and not rec.toolItemID then indexes.RECIPE_BY_SCROLL[rec.recipeItemID]=rec end
        if rec.spellID then indexes.RECIPE_BY_SPELL[rec.spellID]=rec end
    end
    for _,w in pairs(h.WRITS or {}) do
        if w.itemID then indexes.WRIT_BY_ITEM[w.itemID]=w end
        if w.questID then indexes.WRIT_BY_QUEST[w.questID]=w end
    end
    for tier,rewards in pairs(h.DEFAULT_REWARDS or {}) do for idx,r in pairs(rewards) do
        if r.questID then indexes.CRATE_BY_QUEST[r.questID]={tier=tier,idx=idx,tokens=r.tokens,copper=r.copper,sealedID=r.sealedID,unconfirmed=r.unconfirmed} end
    end end
    return indexes
end
local function safeItemQuality(itemID)
    if _G.C_Item and _G.C_Item.GetItemQualityByID then
        local ok, q = pcall(_G.C_Item.GetItemQualityByID, itemID)
        if ok then
            local n = finiteNum(q)
            if n ~= nil then return n end
        end
    end
    if _G.GetItemInfo then
        local ok, _, _, q = pcall(_G.GetItemInfo, itemID)
        if ok then
            local n = finiteNum(q)
            if n ~= nil then return n end
        end
    end
    return nil
end
function Model.ItemName(itemID)
    local h=H()
    local nm=h and h.ItemName and h.ItemName(itemID)
    if type(nm)=="string" and not isSecret(nm) and nm~="" then return nm end
    if _G.GetItemInfo then
        local ok,infoName=pcall(_G.GetItemInfo,itemID)
        if ok and type(infoName)=="string" and not isSecret(infoName) and infoName~="" then return infoName end
    end
    return "Item #"..tostring(itemID)
end
function Model.ItemIcon(itemID)
    local h=H(); return (h and h.ItemIcon and h.ItemIcon(itemID,134400)) or 134400
end
local function resolveActiveEcon(h, fallback)
    local fn = (h and h.ResolveEconKey) or (ns and ns.ResolveEconKey)
    if type(fn) == "function" then
        local ok, ek = pcall(fn)
        if ok and type(ek) == "string" and ek ~= "" then return ek end
    end
    local detected = h and h.DetectActiveEconomy and h.DetectActiveEconomy()
    if type(detected) == "string" and detected ~= "" then return detected end
    return fallback
end
local function marketOrVendorInner(h, itemID, econKey)
    local id = finiteNum(itemID)
    if not id or id <= 0 or not h then return 0 end
    if isSecret(econKey) or type(econKey) ~= "string" or econKey == "" then econKey = nil end
    local active = resolveActiveEcon(h, econKey)
    if econKey and active and active ~= econKey then
        if type(h.GetCanonicalItemPrice) == "function" then
            local okC, can = pcall(h.GetCanonicalItemPrice, id, econKey)
            if okC and type(can) == "table" and not isSecret(can) then
                local cp = finiteNum(can.price)
                if cp and cp > 0 then return cp end
            end
        end
        local hostDB = type(_G.MerchantMasterDB) == "table" and _G.MerchantMasterDB or nil
        local econPrices = hostDB and type(hostDB.ahPrices) == "table" and hostDB.ahPrices[econKey]
        if type(econPrices) == "table" and not isSecret(econPrices) then
            local rec = econPrices[id]
            local ep = (type(rec) == "table" and not isSecret(rec)) and finiteNum(rec.price or rec.marketValue or rec.minBuyout) or finiteNum(rec)
            if ep and ep > 0 then return ep end
        end
    else
        if type(h.GetItemMarketPrice) == "function" then
            local okM, mp = pcall(h.GetItemMarketPrice, id)
            local mv = okM and finiteNum(mp) or nil
            if mv and mv > 0 then return mv end
        end
    end
    if type(h.GetVendorSellPrice) == "function" then
        local okV, vp = pcall(h.GetVendorSellPrice, id)
        local vv = okV and finiteNum(vp) or nil
        if vv and vv > 0 then return vv end
    end
    return 0
end
local function makeLootPricer()
    local h = H()
    local began = false
    local memo = {}
    local function get(econ, id)
        local k = (econ or "") .. "\0" .. tostring(id)
        local cached = memo[k]
        if cached ~= nil then return cached end
        if not began and h and h.BeginEval then
            began = pcall(h.BeginEval, h.app and h.app.getUIPriceBank and h.app.getUIPriceBank())
        end
        local val = 0
        if h then
            local ok, v = pcall(marketOrVendorInner, h, id, econ)
            if ok then val = finiteNum(v) or 0 end
        end
        memo[k] = val
        return val
    end
    local function finish()
        if began and h and h.EndEval then
            began = false
            pcall(h.EndEval)
        end
    end
    return get, finish
end
function Model.MarketOrVendorPrice(itemID, econKey)
    if isSecret(itemID) then return 0 end
    local h=H(); if not h then return 0 end
    local began=false
    if h.BeginEval then began=pcall(h.BeginEval,h.app and h.app.getUIPriceBank and h.app.getUIPriceBank()) end
    local ok,value=pcall(marketOrVendorInner,h,itemID,econKey)
    if began and h.EndEval then pcall(h.EndEval) end
    return ok and (finiteNum(value) or 0) or 0
end
local function itemRows(f,from,to)
    local totals={}; local now=nowSec(); local today=Store.DayKey(now); local last7=shiftDayKey(today,-6,now); local prev7=shiftDayKey(today,-13,now); local prevEnd=shiftDayKey(today,-7,now)
    local recent={}
    for day,econs in pairs(tbl(db().roll)) do
        local inPeriod=day>=from and day<=to; local inRecent=day>=prev7 and day<=today
        if (inPeriod or inRecent) and type(econs)=="table" then for ck,items in pairs(econs) do if type(items)=="table" and rollKeyMatches(ck,f) then for id,r in pairs(items) do checkpoint();
            if inPeriod and tonumber(id) and tonumber(id)>0 then
                local row=totals[id]; if not row then row={itemID=id}; totals[id]=row end
                for _,key in ipairs(Store.ROLL_FIELDS) do row[key]=(row[key] or 0)+(r[key] or 0) end
                if r.ahSold then row.ahSold=(row.ahSold or 0)+r.ahSold end
            end
            if inRecent then
                local rr=recent[id] or {last=0,prev=0,ahLast=0,ahPrev=0}; recent[id]=rr
                if day>=last7 then rr.last=rr.last+(r.sold or 0); rr.ahLast=rr.ahLast+(r.ahSold or 0)
                elseif day<=prevEnd then rr.prev=rr.prev+(r.sold or 0); rr.ahPrev=rr.ahPrev+(r.ahSold or 0) end
            end
        end end end end
    end
    local rows={}; local needle=strlower(f.search or "")
    for id,row in pairs(totals) do checkpoint();
        row.name=Model.ItemName(id); row.icon=Model.ItemIcon(id); row.profit=row.gross-row.fee-row.cogs-row.depLost; row.est=row.estUnits>0
        row.knownRankTier=row.est and 1 or 0; row.closedTotal=row.sold+row.expired+row.cancelled; row.n=row.posted
        row.sellThrough=(row.posted>=5 and row.closedTotal>0) and row.sold/row.closedTotal or nil
        row.daysToSell=row.dtUnits>0 and (row.dtSum/row.dtUnits)/86400 or nil
        local rr=recent[id] or {last=0,prev=0,ahLast=0,ahPrev=0}; row.soldLast7=rr.last; row.soldPrev7=rr.prev; row.velocity=rr.last/7; row.prevVelocity=rr.prev/7
        row.slowRatio=rr.prev>0 and rr.last/rr.prev or nil; row.isSlowing=rr.prev>=3 and row.slowRatio~=nil and row.slowRatio<0.6 or false
        row.ahSold=row.ahSold or 0; row.ahSoldLast7=rr.ahLast; row.ahSoldPrev7=rr.ahPrev
        row.ahVelocity=rr.ahLast/7; row.ahPrevVelocity=rr.ahPrev/7
        row.ahSlowRatio=rr.ahPrev>0 and rr.ahLast/rr.ahPrev or nil
        row.ahIsSlowing=rr.ahPrev>=3 and row.ahSlowRatio~=nil and row.ahSlowRatio<0.6 or false
        row.ahSellThrough=row.ahSold+row.expired>=3 and row.ahSold/(row.ahSold+row.expired) or nil
        row.cancelChurn=row.posted>=1 and row.cancelled/row.posted or nil
        row.relists=row.relisted; row.reprices=row.repriced
        if contains(row.name,needle) and (f.knownCostOnly==false or not row.est or f.rankSeparate) then rows[#rows+1]=row end
    end
    return {rows=rows}
end

-- Accounting views use transaction records for prices and consecutive auction
-- outcomes, while rollups remain the fast source for the existing item totals.
local function selectedChar(char,f)
    return charMatches(char,f)
end
local function selectedSource(row,f)
    local choices=f.sources or (f.source and { [f.source]=true })
    if not choices or f.source=="all" then return true end
    local source=(row.extra and row.extra.source) or row.where or ""
    local kind=tostring(row.type or "")
    local map={
        AH={AH_BUY=true,AH_POST=true,AH_SELL=true,AH_EXPIRE=true,AH_CANCEL=true,AH_BID=true,AH_OUTBID=true,AUCTION_LOG=true},
        Vendor={VENDOR_BUY=true,VENDOR_SELL=true,VENDOR_BUYBACK=true,REPAIR=true,TRAINER_FEE=true},
        ["Vendor/Other"]={VENDOR_BUY=true,VENDOR_SELL=true,VENDOR_BUYBACK=true,REPAIR=true,TRAINER_FEE=true,OTHER_INCOME=true,OTHER_EXPENSE=true},
        Guild={GUILD_DEPOSIT=true,GUILD_WITHDRAW=true},
        Craft={CRAFT=true,DESTROY=true,DISENCHANT_BROKEN=true,DISENCHANT_RECEIVE=true}, COD={COD_BUY=true,COD_SELL=true},
        Trade={TRADE_BUY=true,TRADE_SELL=true}, Mail={POSTAGE=true,MONEY_TRANSFER=true,AH_OUTBID=true,MAIL_ITEM=true},
        ["Quest/Loot"]={LOOT=true,GATHER=true,MONEY_LOOT=true,QUEST_MONEY=true,WRIT_TURNIN=true,CRATE_TURNIN=true,POUCH_MONEY=true},
    }
    for k,v in pairs(choices) do
        local name=type(k)=="number" and v or k
        local types=map[name]
        if v and ((types and types[kind]) or (source~="" and source:find(name,1,true))) then return true end
    end
    return false
end
local function rowMeta(id,f)
    local result={}; local roll=tbl(db().itemStats); local economy
    if f.econ then economy=f.econ elseif f.char and f.char~="all" then economy=Store.DeriveEcon(f.char) end
    if economy then return type(roll[economy])=="table" and roll[economy][id] or {} end
    for _,items in pairs(roll) do if type(items)=="table" and type(items[id])=="table" then for k,v in pairs(items[id]) do
        if k=="minBuy" or k=="minSell" then result[k]=result[k] and min(result[k],v) or v
        elseif k=="maxBuy" or k=="maxSell" then result[k]=result[k] and max(result[k],v) or v
        elseif k=="lastSoldTs" or k=="lastBuyTs" then if not result[k] or v>result[k] then result[k]=v end
        elseif result[k]==nil then result[k]=v end
    end end end
    return result
end
local function resolveBasisForFilters(f, id)
    if f.char and f.char ~= "all" then
        if not charMatches(f.char, f) then return 0, 0 end
        return Store.Basis(f.econ or Store.DeriveEcon(f.char), id)
    elseif f.chars then
        local seenEcon = {}
        local basisQty, basisCost = 0, 0
        for char, selected in pairs(f.chars) do
            if selected == true and charMatches(char, f) then
                local econ = f.econ or Store.DeriveEcon(char)
                if not seenEcon[econ] then
                    seenEcon[econ] = true
                    local qty, unit = Store.Basis(econ, id)
                    basisQty = basisQty + qty
                    basisCost = basisCost + qty * unit
                end
            end
        end
        return basisQty, basisQty > 0 and basisCost / basisQty or 0
    elseif f.econ then
        return Store.Basis(f.econ, id)
    else
        local _, activeEcon = Store.CurrentCharAndEcon()
        return Store.Basis(activeEcon or Store.DeriveEcon(""), id)
    end
end
local baseItemRows=itemRows
local function richItemRows(f,from,to)
    local baseFilters={}; for k,v in pairs(f) do baseFilters[k]=v end
    local needle=strlower(f.search or ""); baseFilters.search=""
    local old=baseItemRows(baseFilters,from,to); local out,totals={}, {qtySold=0,qtyBought=0,gross=0,spent=0,fee=0,cogs=0,depLost=0,profit=0}
    local details,deIndirect={},{}; local now=nowSec(); local today=Store.DayKey(now); local d180=shiftDayKey(today,-179,now); local scanFrom=from<d180 and from or d180
    local function ensureDE(srcID)
        local rec=deIndirect[srcID]
        if not rec then
            rec={deBrokenQty=0,deBrokenCost=0,deSoldMatsQty=0,deIndirectGross=0,deIndirectFee=0,deIndirectCogs=0,deIndirectProfit=0,byOutput={}}
            deIndirect[srcID]=rec
        end
        return rec
    end
    local last7,prev7=shiftDayKey(today,-6,now),shiftDayKey(today,-13,now)
    local sourceFiltered=(f.source and f.source~="all") or f.sources~=nil
    local sources=f.sources or {}; local ahOnly=f.source=="AH" or (sources.AH==true or sources[1]=="AH")
    if f.sources then for k,v in pairs(sources) do if v and (type(k)=="number" and v or k)~="AH" then ahOnly=false end end end
    local recent={}
    if not sourceFiltered then
        for day,chars in pairs(tbl(db().roll)) do if type(chars)=="table" and day>=d180 and day<=to then
            for char,items in pairs(chars) do if type(items)=="table" and rollKeyMatches(char,f) then
                for id,r in pairs(items) do checkpoint();
                    local key=tonumber(id)
                    if key and key>0 then
                        local counts=recent[key] or {sold=0,expired=0}; recent[key]=counts
                        counts.sold=counts.sold+(r.sold or 0); counts.expired=counts.expired+(r.expired or 0)
                    end
                end
            end end
        end end
    end
    local groupByLevel = (f.groupBy == "level")
    local trackVariants = (groupByLevel or f.groupBy == "specific")
    Store.IterDays(scanFrom,to,function(day,rows) for _,r in ipairs(rows) do checkpoint();
                if selectedChar(r.char,f) and (not f.econ or (r.econ or Store.DeriveEcon(r.char))==f.econ) and selectedSource(r,f) then
                    local id=tonumber(r.itemID); if id and id>0 then
                        local d=details[id]
                        if not d then
                            d={sold=0,gross=0,fee=0,cogs=0,depLost=0,bought=0,spent=0,sold180=0,expired180=0,buys={},buyers={},sellers={},variants=trackVariants and {} or nil,lastSoldTs=0,lastSoldTs180=0,lastBuyTs=0}
                            details[id]=d
                        end
                        local typ=r.type; local qty=tonumber(r.qty) or 0
                        local sale=typ=="AH_SELL" or typ=="VENDOR_SELL" or typ=="COD_SELL" or typ=="TRADE_SELL"
                        if sale and day>=prev7 and day<=today then
                            local key=day>=last7 and "soldLast7" or "soldPrev7"
                            d[key]=(d[key] or 0)+qty
                            if typ=="AH_SELL" then
                                local ahKey=day>=last7 and "ahSoldLast7" or "ahSoldPrev7"
                                d[ahKey]=(d[ahKey] or 0)+qty
                            end
                        end
                        local extra=r.extra or {}
                        if day>=from and day<=to then
                            local v
                            if trackVariants then
                                local variant=tostring(extra.variant or extra.itemString or "base")
                                if groupByLevel then
                                    local level=tonumber(extra.itemLevel)
                                    if not level and type(extra.itemString)=="string" and extra.itemString:find("item:",1,true) and _G.GetDetailedItemLevelInfo then
                                        local ok,lvl=pcall(_G.GetDetailedItemLevelInfo,extra.itemString)
                                        if ok then level=tonumber(lvl) end
                                    end
                                    if not level and _G.GetItemInfo then
                                        local ok,_,_,_,itemLevel=pcall(_G.GetItemInfo,id)
                                        if ok then level=tonumber(itemLevel) end
                                    end
                                    variant="level:"..tostring(level or 0)
                                end
                                v=d.variants[variant]
                                if not v then v={sold=0,gross=0,fee=0,cogs=0,depLost=0,bought=0,spent=0}; d.variants[variant]=v end
                            end
                            if typ=="AH_SELL" then d.ahSold=(d.ahSold or 0)+qty
                            elseif typ=="AH_EXPIRE" then d.expiredPeriod=(d.expiredPeriod or 0)+qty
                            elseif typ=="AH_CANCEL" then d.cancelledPeriod=(d.cancelledPeriod or 0)+qty
                            elseif typ=="AH_POST" then d.postedPeriod=(d.postedPeriod or 0)+qty end
                            if typ=="AH_SELL" or typ=="VENDOR_SELL" or typ=="COD_SELL" or typ=="TRADE_SELL" then
                                local feeVal=tonumber(r.extra and r.extra.fee) or 0
                                local gross=posNum(r.extra and r.extra.gross, saleNetRevenue(r, extra)+feeVal) or 0
                                d.sold=d.sold+qty; d.gross=d.gross+gross; d.fee=d.fee+feeVal
                                d.cogs=d.cogs+(tonumber(r.cogs) or 0); d.depLost=d.depLost+(tonumber(r.depLost) or 0)
                                if v then v.sold=v.sold+qty; v.gross=v.gross+gross; v.fee=v.fee+feeVal; v.cogs=v.cogs+(tonumber(r.cogs) or 0); v.depLost=v.depLost+(tonumber(r.depLost) or 0) end
                                local unit=qty>0 and gross/qty or (posNum(r.unit) or 0); d.minSell=min(d.minSell or unit,unit); d.maxSell=max(d.maxSell or unit,unit)
                                if r.time>=d.lastSoldTs then d.lastSoldTs=r.time; d.lastSoldUnit=qty>0 and gross/qty or r.unit; d.lastSoldTo=r.extra and (r.extra.buyer or r.extra.counterparty) end
                                local buyer=r.extra and (r.extra.buyer or r.extra.counterparty); if buyer then local b=d.buyers[buyer] or {name=buyer,qty=0,total=0}; d.buyers[buyer]=b; b.qty=b.qty+qty; b.total=b.total+gross end
                                local origList=(type(extra.deOrigins)=="table" and #extra.deOrigins>0 and extra.deOrigins)
                                    or (type(extra.deOrigin)=="table" and (tonumber(extra.deOrigin.srcItemID) or 0)>0 and {extra.deOrigin} or nil)
                                if origList and qty>0 then
                                    local outName=Model.ItemName(id)
                                    for _,orig in ipairs(origList) do
                                        local srcID=tonumber(orig.srcItemID) or 0
                                        local oQty=tonumber(orig.qty) or 0
                                        if srcID>0 and oQty>0 then
                                            local ratio=min(1,max(0,oQty/qty))
                                            local pGross=floor(gross*ratio+0.5)
                                            local pFee=floor(feeVal*ratio+0.5)
                                            local pCogs=tonumber(orig.srcCost)
                                            if pCogs==nil then pCogs=floor((tonumber(r.cogs) or 0)*ratio+0.5) else pCogs=floor(pCogs+0.5) end
                                            local pProfit=pGross-pFee-pCogs
                                            local de=ensureDE(srcID)
                                            de.deSoldMatsQty=de.deSoldMatsQty+oQty
                                            de.deIndirectGross=de.deIndirectGross+pGross
                                            de.deIndirectFee=de.deIndirectFee+pFee
                                            de.deIndirectCogs=de.deIndirectCogs+pCogs
                                            de.deIndirectProfit=de.deIndirectProfit+pProfit
                                            local outRec=de.byOutput[id]
                                            if not outRec then
                                                outRec={itemID=id,name=outName,qty=0,gross=0,fee=0,cogs=0,profit=0}
                                                de.byOutput[id]=outRec
                                            end
                                            outRec.qty=outRec.qty+oQty
                                            outRec.gross=outRec.gross+pGross
                                            outRec.fee=outRec.fee+pFee
                                            outRec.cogs=outRec.cogs+pCogs
                                            outRec.profit=outRec.profit+pProfit
                                        end
                                    end
                                end
                            elseif typ=="AH_BUY" or typ=="VENDOR_BUY" or typ=="COD_BUY" or typ=="TRADE_BUY" or typ=="VENDOR_BUYBACK" then
                                local spent=abs(tonumber(r.total) or 0); d.bought=d.bought+qty; d.spent=d.spent+spent
                                if v then v.bought=v.bought+qty; v.spent=v.spent+spent end
                                local unit=qty>0 and spent/qty or (posNum(r.unit) or 0); d.minBuy=min(d.minBuy or unit,unit); d.maxBuy=max(d.maxBuy or unit,unit)
                                d.buys[#d.buys+1]={time=r.time,replayOrder=tonumber(extra.replayOrder or r.replayOrder),sequence=#d.buys+1,qty=qty,total=spent,unit=qty>0 and spent/qty or r.unit,from=r.extra and (r.extra.seller or r.extra.counterparty)}
                                local seller=r.extra and (r.extra.seller or r.extra.counterparty); if seller then local b=d.sellers[seller] or {name=seller,qty=0,total=0}; d.sellers[seller]=b; b.qty=b.qty+qty; b.total=b.total+spent end
                                if r.time>=d.lastBuyTs then d.lastBuyTs=r.time; d.lastBuyUnit=qty>0 and spent/qty or r.unit; d.lastBuyFrom=r.extra and (r.extra.seller or r.extra.counterparty) end
                            elseif typ=="AH_POST" or typ=="AH_CANCEL" or typ=="AH_EXPIRE" then
                                local depLost=tonumber(r.depLost) or tonumber(extra.depLost) or 0
                                d.depLost=d.depLost+depLost; if v then v.depLost=v.depLost+depLost end
                            elseif typ=="DISENCHANT_BROKEN" then
                                local de=ensureDE(id)
                                de.deBrokenQty=de.deBrokenQty+qty
                                de.deBrokenCost=de.deBrokenCost+(tonumber(r.cogs) or tonumber(extra.deSrcCost) or 0)
                            end
                        elseif typ=="AH_BUY" or typ=="VENDOR_BUY" or typ=="COD_BUY" or typ=="TRADE_BUY" or typ=="VENDOR_BUYBACK" then
                            local spent=abs(tonumber(r.total) or 0)
                            d.buys[#d.buys+1]={time=r.time,replayOrder=tonumber(extra.replayOrder or r.replayOrder),sequence=#d.buys+1,qty=qty,total=spent,unit=qty>0 and spent/qty or r.unit,from=extra.seller or extra.counterparty}
                        end
                        if day>=d180 then
                            if sale and (r.time or 0)>=(d.lastSoldTs180 or 0) then
                                d.lastSoldTs180=r.time or 0
                                d.expSinceSale=0; d.canSinceSale=0
                            end
                            if typ=="AH_SELL" then d.sold180=d.sold180+qty elseif typ=="AH_EXPIRE" then d.expired180=d.expired180+qty end
                            if (typ=="AH_EXPIRE" or typ=="AH_CANCEL") and (r.time or 0)>=(d.lastSoldTs180 or 0) then
                                if typ=="AH_EXPIRE" then d.expSinceSale=(d.expSinceSale or 0)+qty else d.canSinceSale=(d.canSinceSale or 0)+qty end
                            end
                        end
                    end
                end
            end end)
    local byID={}; for _,r in ipairs(old.rows or {}) do byID[tonumber(r.itemID)]=r end
    for srcID in pairs(deIndirect) do
        if not byID[srcID] then
            local synth={itemID=srcID,name=Model.ItemName(srcID),icon=Model.ItemIcon(srcID),profit=0,est=false,knownRankTier=0,closedTotal=0,n=0,ahSold=0,soldLast7=0,soldPrev7=0,velocity=0,prevVelocity=0,isSlowing=false,ahSoldLast7=0,ahSoldPrev7=0,ahVelocity=0,ahPrevVelocity=0,ahIsSlowing=false,relists=0,reprices=0}
            for _,key in ipairs(Store.ROLL_FIELDS) do synth[key]=0 end
            byID[srcID]=synth
        end
    end
    local invEconomy = f.econ or (f.char and f.char~="all" and Store.DeriveEcon(f.char))
    local invCtx = (ns.Inventory and ns.Inventory.PrepareBreakdownContext) and ns.Inventory.PrepareBreakdownContext(invEconomy) or nil
    local invRoot = db().inventory
    for id,r in pairs(byID) do checkpoint();
        local d=details[id] or {}; local meta=rowMeta(id,f)
        local de=deIndirect[id]
        if de then
            r.deBrokenQty=de.deBrokenQty; r.deBrokenCost=de.deBrokenCost; r.deSoldMatsQty=de.deSoldMatsQty
            r.deIndirectGross=de.deIndirectGross; r.deIndirectFee=de.deIndirectFee; r.deIndirectCogs=de.deIndirectCogs
            r.deIndirectProfit=de.deIndirectProfit
            local outs={}
            for _,o in pairs(de.byOutput) do outs[#outs+1]=o end
            tsort(outs,function(a,b)
                if a.profit~=b.profit then return a.profit>b.profit end
                if a.qty~=b.qty then return a.qty>b.qty end
                return (a.itemID or 0)<(b.itemID or 0)
            end)
            r.deSoldOutputs=outs
        else
            r.deBrokenQty=0; r.deBrokenCost=0; r.deSoldMatsQty=0
            r.deIndirectGross=0; r.deIndirectFee=0; r.deIndirectCogs=0; r.deIndirectProfit=0
            r.deSoldOutputs={}
        end
        if sourceFiltered then
            r.sold=d.sold or 0; r.gross=d.gross or 0; r.fee=d.fee or 0; r.cogs=d.cogs or 0; r.depLost=d.depLost or 0; r.bought=d.bought or 0; r.spent=d.spent or 0
            r.profit=r.gross-r.fee-r.cogs-r.depLost
            r.ahSold=d.ahSold or 0; r.expired=d.expiredPeriod or 0; r.cancelled=d.cancelledPeriod or 0; r.posted=d.postedPeriod or 0
            r.soldLast7=d.soldLast7 or 0; r.soldPrev7=d.soldPrev7 or 0
            r.velocity=r.soldLast7/7; r.prevVelocity=r.soldPrev7/7
            r.slowRatio=r.soldPrev7>0 and r.soldLast7/r.soldPrev7 or nil
            r.isSlowing=r.soldPrev7>=3 and r.slowRatio~=nil and r.slowRatio<0.6 or false
            r.ahSoldLast7=d.ahSoldLast7 or 0; r.ahSoldPrev7=d.ahSoldPrev7 or 0
            r.ahVelocity=r.ahSoldLast7/7; r.ahPrevVelocity=r.ahSoldPrev7/7
            r.ahSlowRatio=r.ahSoldPrev7>0 and r.ahSoldLast7/r.ahSoldPrev7 or nil
            r.ahIsSlowing=r.ahSoldPrev7>=3 and r.ahSlowRatio~=nil and r.ahSlowRatio<0.6 or false
            r.ahSellThrough=r.ahSold+r.expired>=3 and r.ahSold/(r.ahSold+r.expired) or nil
            r.cancelChurn=r.posted>=1 and r.cancelled/r.posted or nil
            if ahOnly then r.sellThrough=r.ahSellThrough end
        end
        r.avgBuy=r.bought>0 and r.spent/r.bought or nil
        r.avgSell=r.sold>0 and r.gross/r.sold or nil
        r.netAvgSell=r.sold>0 and (r.gross-r.fee)/r.sold or nil
        r.curBasisQty, r.curBasis = resolveBasisForFilters(f, id)
        r.smartAvgBuy=nil
        local needed=r.curBasisQty or 0
        if ns.Inventory and ns.Inventory.GetItemBreakdown then
            local breakdown=ns.Inventory.GetItemBreakdown(id,invEconomy,invCtx)
            if breakdown then
                local inventoryQty,hasSnapshot=0,false
                for _,entry in ipairs(breakdown.byChar or {}) do if selectedChar(entry.char,f) then
                    if invRoot and invRoot[entry.char] then hasSnapshot=true end
                    inventoryQty=inventoryQty+(entry.bags or 0)+(entry.bank or 0)+(entry.mail or 0)+(entry.inTransit or 0)+(entry.ah or 0)+(entry.gear or 0)
                end end
                if hasSnapshot then needed=inventoryQty end
            end
        end
        local paid,covered=0,0; sortRows(d.buys or {},function(a,b)
            if a.time~=b.time then return a.time>b.time end
            local ao,bo=a.replayOrder or 0,b.replayOrder or 0
            if ao~=bo then return ao>bo end
            return (a.sequence or 0)>(b.sequence or 0)
        end)
        for _,b in ipairs(d.buys or {}) do local take=min(max(0,needed-covered),b.qty); if take>0 then paid=paid+take*b.unit; covered=covered+take end; if covered>=needed then break end end
        if covered>0 then r.smartAvgBuy=paid/covered end
        local lifetime=f.period=="all" or (not f.period and from=="0000-00-00")
        r.minBuy=d.minBuy or (lifetime and meta.minBuy); r.maxBuy=d.maxBuy or (lifetime and meta.maxBuy); r.minSell=d.minSell or (lifetime and meta.minSell); r.maxSell=d.maxSell or (lifetime and meta.maxSell)
        r.avgProfit=r.sold>0 and r.profit/r.sold or nil; r.profitPct=r.cogs>0 and r.profit/r.cogs or nil
        local counts=sourceFiltered and {sold=d.sold180 or 0,expired=d.expired180 or 0} or (recent[id] or {sold=0,expired=0})
        r.saleRate=counts.sold+counts.expired>0 and counts.sold/(counts.sold+counts.expired) or nil
        r.expSinceSale=d.expSinceSale or meta.expSinceSale or 0; r.canSinceSale=d.canSinceSale or meta.canSinceSale or 0
        r.lastSoldTs=(d.lastSoldTs or 0)>0 and d.lastSoldTs or meta.lastSoldTs; r.lastSoldUnit=d.lastSoldUnit or meta.lastSoldUnit; r.lastSoldTo=d.lastSoldTo or meta.lastSoldTo
        r.lastBuyTs=(d.lastBuyTs or 0)>0 and d.lastBuyTs or meta.lastBuyTs; r.lastBuyUnit=d.lastBuyUnit or meta.lastBuyUnit; r.lastBuyFrom=d.lastBuyFrom or meta.lastBuyFrom
        if f.minRarity or f.rarities then
            local quality=safeItemQuality(id)
            if f.minRarity and (quality or -1)<tonumber(f.minRarity) then r._excluded=true end
            if f.rarities and not f.rarities[quality or 0] then r._excluded=true end
        end
        if f.groupBy=="level" then r.groupKey=tostring(id)..":0"
        elseif f.groupBy=="specific" then r.groupKey=tostring(id)
        else r.groupKey=tostring(id) end
        if (f.source and f.source~="all" or f.sources) and not details[id] and not deIndirect[id] then r._excluded=true end
        local prof=tostring(f.prof or f.group or "")
        if prof~="" and prof~="all" then
            if not professionMatches(id,strlower(prof)) then r._excluded=true end
        end
        if needle~="" then
            local found=contains(r.name,needle)
            if not found then for name in pairs(d.buyers or {}) do if contains(name,needle) then found=true; break end end end
            if not found then for name in pairs(d.sellers or {}) do if contains(name,needle) then found=true; break end end end
            if not found then r._excluded=true end
        else
            local sBuyers,sSellers
            for name in pairs(d.buyers or {}) do sBuyers=sBuyers or {}; sBuyers[#sBuyers+1]=strlower(tostring(name)) end
            for name in pairs(d.sellers or {}) do sSellers=sSellers or {}; sSellers[#sSellers+1]=strlower(tostring(name)) end
            r._searchBuyers=sBuyers; r._searchSellers=sSellers
        end
        if (f.groupBy=="specific" or f.groupBy=="level") and next(d.variants or {}) then
            local split={}
            for variant,v in pairs(d.variants) do
                local copy={}; for k,value in pairs(r) do copy[k]=value end
                if f.groupBy=="specific" then
                    copy.variant=variant; copy.groupKey=variant
                    if variant~="base" and variant~="" then copy.name=tostring(r.name or "").." ["..tostring(variant).."]" end
                else
                    copy.itemLevel=tonumber(variant:match("^level:(%d+)")); copy.groupKey=tostring(id)..":"..tostring(copy.itemLevel or 0)
                    if (copy.itemLevel or 0)>0 then copy.name=tostring(r.name or "").." (iLvl "..tostring(copy.itemLevel)..")" end
                end
                copy.sold=v.sold; copy.gross=v.gross; copy.fee=v.fee; copy.cogs=v.cogs; copy.depLost=v.depLost; copy.bought=v.bought; copy.spent=v.spent
                copy.profit=v.gross-v.fee-v.cogs-v.depLost; copy.avgBuy=v.bought>0 and v.spent/v.bought or nil; copy.avgSell=v.sold>0 and v.gross/v.sold or nil
                copy.netAvgSell=v.sold>0 and (v.gross-v.fee)/v.sold or nil
                copy.avgProfit=v.sold>0 and copy.profit/v.sold or nil; copy.profitPct=v.cogs>0 and copy.profit/v.cogs or nil
                split[#split+1]=copy
            end
            for _,copy in ipairs(split) do if not r._excluded then out[#out+1]=copy; totals.qtySold=totals.qtySold+copy.sold; totals.qtyBought=totals.qtyBought+copy.bought; for _,k in ipairs({"gross","spent","fee","cogs","depLost","profit"}) do totals[k]=totals[k]+(copy[k] or 0) end end end
        elseif not r._excluded then
            out[#out+1]=r; totals.qtySold=totals.qtySold+r.sold; totals.qtyBought=totals.qtyBought+r.bought
            for _,k in ipairs({"gross","spent","fee","cogs","depLost","profit"}) do totals[k]=totals[k]+(r[k] or 0) end
        end
    end
    sortRows(out,function(a,b)
        if f.knownCostOnly~=false and f.rankSeparate and a.knownRankTier~=b.knownRankTier then return (a.knownRankTier or 0)<(b.knownRankTier or 0) end
        local mode=f.mode or f.itemMode
        if mode=="turnaround" and a.daysToSell~=b.daysToSell then return (a.daysToSell or math.huge)<(b.daysToSell or math.huge)
        elseif mode=="slowing" and a.slowRatio~=b.slowRatio then return (a.slowRatio or math.huge)<(b.slowRatio or math.huge)
        elseif mode=="relists" and (a.relists or 0)~=(b.relists or 0) then return (a.relists or 0)>(b.relists or 0) end
        if (a.profit or 0)~=(b.profit or 0) then return (a.profit or 0)>(b.profit or 0) end
        if (a.itemID or 0)~=(b.itemID or 0) then return (a.itemID or 0)<(b.itemID or 0) end
        return tostring(a.groupKey or "")<tostring(b.groupKey or "")
    end)
    old.rows=out; old.totals=totals; return old
end
itemRows=richItemRows
local WEALTH_CAT_META={
    {key="gold",title="Liquid Gold"},
    {key="bags",title="Bags"},
    {key="bank",title="Bank"},
    {key="mail",title="Mail"},
    {key="gear",title="Equipped Gear"},
    {key="listed",title="Listed on AH"},
}
local function appendLiveListed(char,cats,charEcon)
    cats.listed={}
    local cap=ns and ns.Capture
    local h=H()
    local lotsByItem=Store.Lots(char)
    if cap and type(cap.ValueListedLots)=="function" and h~=nil then
        local hostDB=type(_G.MerchantMasterDB)=="table" and _G.MerchantMasterDB or {}
        local econ=Store.DeriveEcon(char,charEcon)
        local active=resolveActiveEcon(h,econ)
        if h.BeginEval then h.BeginEval(h.app and h.app.getUIPriceBank and h.app.getUIPriceBank()) end
        local ok,_,_,rows=pcall(cap.ValueListedLots,h,hostDB,econ,active,lotsByItem)
        if h.EndEval then h.EndEval() end
        if ok and type(rows)=="table" then
            cats.listed=rows
            return
        end
    end
    for itemID,lots in pairs(lotsByItem) do
        if type(lots)=="table" then
            local qtySum,valSum=0,0
            for _,lot in ipairs(lots) do if type(lot)=="table" then local q,u=tonumber(lot.qty) or 0,tonumber(lot.unit) or 0; qtySum=qtySum+q; valSum=valSum+q*u end end
            if qtySum>0 then
                cats.listed[#cats.listed+1]={id=itemID,name=Model.ItemName(itemID),qty=qtySum,unit=floor(valSum/qtySum+0.5),total=valSum,basis="AH Listing",listedUnit=floor(valSum/qtySum+0.5),listedTotal=valSum,buyoutQty=qtySum}
            end
        end
    end
    tsort(cats.listed,function(a,b) if a.total~=b.total then return a.total>b.total end; return tostring(a.name or "")<tostring(b.name or "") end)
end
local function dedupeWealthList(list,catKey)
    if type(list)~="table" then return {} end
    if #list<=1 then return list end
    local out,byKey={},{}
    local hostDB=_G.MerchantMasterDB
    local itemIDs=(catKey=="gear" and type(hostDB)=="table" and type(hostDB.itemIDs)=="table") and hostDB.itemIDs or nil
    for _,it in ipairs(list) do
        if type(it)=="table" then
            local numID=tonumber(it.id)
            if (not numID or numID<=0) and itemIDs and type(it.name)=="string" then
                numID=tonumber(itemIDs[it.name])
            end
            local base=(numID and numID>0 and ("i:"..tostring(numID)) or ("n:"..tostring(it.name or "")))
            local key=(catKey=="gear") and base or (base.."|"..(it.bound and "B" or "T"))
            local existing=byKey[key]
            if existing then
                if (not existing.id or tonumber(existing.id)<=0) and numID and numID>0 then existing.id=numID end
                existing.qty=(existing.qty or 0)+(tonumber(it.qty) or 0)
                existing.total=(existing.total or 0)+(tonumber(it.total) or 0)
                if existing.qty>0 then existing.unit=floor(existing.total/existing.qty+0.5) end
            else
                local copy={}; for k,v in pairs(it) do copy[k]=v end
                if (not copy.id or tonumber(copy.id)<=0) and numID and numID>0 then copy.id=numID end
                if catKey=="gear" then copy.bound=nil end
                byKey[key]=copy; out[#out+1]=copy
            end
        end
    end
    return out
end
local function buildCharWealthDetail(char,snap)
    local wTbl=tbl(db().wealth)
    local stored=wTbl[char]
    local h=H(); local hostDB=type(_G.MerchantMasterDB)=="table" and _G.MerchantMasterDB or {}
    if type(stored)=="table" and type(stored.cats)=="table" then
        local charEcon=Store.DeriveEcon(char,stored.econ or (snap and snap.econ))
        local active=resolveActiveEcon(h,charEcon)
        local liveCats={bags={},bank={},mail={},gear={}}
        local canValue=(ns.Capture and ns.Capture.ValueWealthItem and h~=nil)
        if h and h.BeginEval then h.BeginEval(h.app and h.app.getUIPriceBank and h.app.getUIPriceBank()) end
        local okStored,errStored=pcall(function()
            for _,catKey in ipairs({"bags","bank","mail","gear"}) do
                local deduped=dedupeWealthList(stored.cats[catKey],catKey)
                local dst=liveCats[catKey]
                for _,it in ipairs(deduped) do
                    if type(it)=="table" then
                        local copy={}; for k,v in pairs(it) do copy[k]=v end
                        local id=tonumber(copy.id)
                        if id and id>0 and canValue then
                            local unit,basis=ns.Capture.ValueWealthItem(h,hostDB,charEcon,active,id,copy.bound,catKey)
                            unit=floor((tonumber(unit) or 0)+0.5)
                            copy.unit=unit
                            copy.total=floor((copy.qty or 0)*unit+0.5)
                            if basis and basis~="" then copy.basis=basis end
                        end
                        dst[#dst+1]=copy
                    end
                end
                tsort(dst,function(a,b) if (a.total or 0)~=(b.total or 0) then return (a.total or 0)>(b.total or 0) end; return tostring(a.name or "")<tostring(b.name or "") end)
            end
            appendLiveListed(char,liveCats,charEcon)
        end)
        if h and h.EndEval then h.EndEval() end
        if not okStored then
            local fallbackCats={bags={},bank={},mail={},gear={},listed={}}
            for _,catKey in ipairs({"bags","bank","mail","gear"}) do
                local deduped=dedupeWealthList(stored.cats[catKey],catKey)
                local dst=fallbackCats[catKey]
                for _,it in ipairs(deduped) do
                    if type(it)=="table" then
                        local copy={}; for k,v in pairs(it) do copy[k]=v end
                        dst[#dst+1]=copy
                    end
                end
                tsort(dst,function(a,b) if (a.total or 0)~=(b.total or 0) then return (a.total or 0)>(b.total or 0) end; return tostring(a.name or "")<tostring(b.name or "") end)
            end
            pcall(appendLiveListed,char,fallbackCats,charEcon)
            return {at=stored.at,econ=stored.econ or charEcon,cats=fallbackCats,revalued=false}
        end
        return {at=stored.at,econ=stored.econ or charEcon,cats=liveCats,revalued=canValue}
    end
    local charTbl=type(hostDB.chars)=="table" and hostDB.chars[char] or nil
    local invChar=tbl(db().inventory)[char]
    local cats={bags={},bank={},mail={},gear={},listed={}}
    local charEcon=Store.DeriveEcon(char,
        (snap and snap.econ)
        or (type(invChar)=="table" and (invChar.economyKey or invChar.econ))
        or (type(charTbl)=="table" and (charTbl.economy or charTbl.econ)))
    if type(charTbl)=="table" and ns.Capture and ns.Capture.CollectCharEntries and ns.Capture.ValueWealthItem then
        local active=resolveActiveEcon(h,charEcon)
        local runFn=function()
            for _,entry in ipairs(ns.Capture.CollectCharEntries(h,hostDB,charTbl)) do
                local unit,basis=ns.Capture.ValueWealthItem(h,hostDB,charEcon,active,entry.id,entry.bound,entry.cat)
                local total=floor(entry.qty*unit+0.5)
                local list=cats[entry.cat]
                if list then list[#list+1]={id=entry.id,name=entry.name,qty=entry.qty,unit=floor(unit+0.5),total=total,basis=basis,bound=entry.bound or nil} end
            end
        end
        local ok=ns.Capture.WithCharEconomy and ns.Capture.WithCharEconomy(h,hostDB,charEcon,runFn) or pcall(runFn)
        if not ok then cats={bags={},bank={},mail={},gear={},listed={}} end
    end
    if type(invChar)=="table" and ns.Capture and type(ns.Capture.ValueWealthItem)=="function" and h~=nil then
        local active=resolveActiveEcon(h,charEcon)
        local evalInv=function()
            for _,catKey in ipairs({"bags","bank","mail","gear"}) do
                local srcMap=invChar[catKey]
                if #cats[catKey]==0 and type(srcMap)=="table" and next(srcMap)~=nil then
                    local boundMap=(catKey=="bags" and type(invChar.boundBags)=="table" and invChar.boundBags)
                        or (catKey=="bank" and type(invChar.boundBank)=="table" and invChar.boundBank)
                        or nil
                    local dst=cats[catKey]
                    for rawID,rawQty in pairs(srcMap) do
                        local id=tonumber(rawID)
                        local qty=tonumber(rawQty) or 0
                        if id and id>0 and qty>0 then
                            local bQty=(boundMap and tonumber(boundMap[id])) or (boundMap and tonumber(boundMap[rawID])) or 0
                            if bQty<0 then bQty=0 end
                            if bQty>qty then bQty=qty end
                            local uQty=qty-bQty
                            local nm=Model.ItemName(id)
                            local function addEntry(q,isBound)
                                if q<=0 then return end
                                local unit,basis=ns.Capture.ValueWealthItem(h,hostDB,charEcon,active,id,isBound,catKey)
                                unit=floor((tonumber(unit) or 0)+0.5)
                                dst[#dst+1]={
                                    id=id,name=nm,qty=q,unit=unit,
                                    total=floor(q*unit+0.5),
                                    basis=(basis and basis~="") and basis or "-",
                                    bound=(catKey~="gear" and isBound) and true or nil,
                                }
                            end
                            if catKey=="gear" then
                                addEntry(qty,true)
                            else
                                if uQty>0 then addEntry(uQty,false) end
                                if bQty>0 then addEntry(bQty,true) end
                            end
                        end
                    end
                end
            end
        end
        if ns.Capture.WithCharEconomy then
            pcall(ns.Capture.WithCharEconomy,h,hostDB,charEcon,evalInv)
        else
            pcall(evalInv)
        end
    end
    for _,list in pairs(cats) do
        tsort(list,function(a,b) if a.total~=b.total then return a.total>b.total end; return tostring(a.name or "")<tostring(b.name or "") end)
    end
    appendLiveListed(char,cats,charEcon)
    return {econ=charEcon,cats=cats,synthetic=true}
end
local function resolveCanonicalPortfolioChars(charSet,f)
    local root=db(); local snapsTbl=tbl(root.snaps); local wealthTbl=tbl(root.wealth)
    local hostChars=type(_G.MerchantMasterDB)=="table" and tbl(_G.MerchantMasterDB.chars) or {}
    local h=H(); local activeKey=h and h.app and h.app.charKey
    local explicitPlaceholder=(f and f.char=="Normal-Horde-Forever-Player") or (f and f.chars and f.chars["Normal-Horde-Forever-Player"]==true)
    local hasRealNH=false
    for c in pairs(charSet) do
        if c~="Normal-Horde-Forever-Player" and Store.DeriveEcon(c)=="Normal-Horde" then hasRealNH=true; break end
    end
    local groups,groupMeta,twoWordByFirst={},{},{}
    local function resolveShort(c)
        local hc=hostChars[c]
        return (type(hc)=="table" and type(hc.name)=="string" and hc.name~="" and hc.name)
            or c:match("^[^%-]+%-[^%-]+%-[^%-]*%-(.+)$")
            or c:match("%-([^%-]+)$")
            or c
    end
    for _,c in ipairs(sortedKeys(charSet)) do
        if c=="Normal-Horde-Forever-Player" and hasRealNH and not explicitPlaceholder then
            -- Skip ghost placeholder alongside real Normal-Horde characters.
        else
            local short=resolveShort(c)
            local econ=Store.DeriveEcon(c)
            local econLow,shortLow=strlower(econ),strlower(short)
            local gk=econLow.."|"..shortLow
            if not groups[gk] then
                groups[gk]={}
                local firstW,restW=shortLow:match("^([^%s]+)%s+(.+)$")
                local isTwo=(firstW~=nil and restW~=nil and restW~="")
                groupMeta[gk]={econLow=econLow,shortLow=shortLow,firstLow=isTwo and firstW or shortLow,isTwoWord=isTwo}
                if isTwo then
                    local fk=econLow.."|"..firstW
                    twoWordByFirst[fk]=twoWordByFirst[fk] or {}; twoWordByFirst[fk][#twoWordByFirst[fk]+1]=gk
                end
            end
            groups[gk][#groups[gk]+1]=c
        end
    end
    -- Fold unambiguous single-word Forever legacy keys (<First>) into matching two-word (<First> <Last>) group in same economy.
    local isDeclined=Store and type(Store.IsCharMergeDeclined)=="function" and Store.IsCharMergeDeclined or nil
    for gk,meta in pairs(groupMeta) do
        if not meta.isTwoWord and groups[gk] then
            local cands=twoWordByFirst[meta.econLow.."|"..meta.shortLow]
            if cands and #cands==1 and groups[cands[1]] then
                local dstList=groups[cands[1]]
                local conflict=false
                local dstGuid
                for _,dc in ipairs(dstList) do
                    local dh=hostChars[dc]
                    if type(dh)=="table" and dh.guid then dstGuid=dh.guid; break end
                end
                local kept,toFold={},{}
                for _,sc in ipairs(groups[gk]) do
                    if isDeclined and isDeclined(sc) then
                        kept[#kept+1]=sc
                    else
                        local sh=hostChars[sc]
                        if dstGuid and type(sh)=="table" and sh.guid and sh.guid~=dstGuid then
                            conflict=true; break
                        end
                        toFold[#toFold+1]=sc
                    end
                end
                if not conflict and #toFold>0 then
                    for _,sc in ipairs(toFold) do dstList[#dstList+1]=sc end
                    if #kept>0 then groups[gk]=kept else groups[gk]=nil end
                end
            end
        end
    end
    local function rankChar(c)
        local isExplicit=(f and ((f.char and f.char~="all" and f.char==c) or (f.chars and f.chars[c]==true))) and 1 or 0
        local isActive=(activeKey and c==activeKey) and 1 or 0
        local short=resolveShort(c)
        local hasSpace=(type(short)=="string" and short:find("%s")~=nil) and 1 or 0
        local inHost=(type(hostChars[c])=="table") and 1 or 0
        local hasRealm=(type(c)=="string" and c:find("--",1,true)==nil) and 1 or 0
        local w=wealthTbl[c]
        local wAt=(type(w)=="table" and tonumber(w.at)) or 0
        local maxDay=""
        for d in pairs(tbl(snapsTbl[c])) do if type(d)=="string" and d>maxDay then maxDay=d end end
        return isExplicit,isActive,hasSpace,inHost,hasRealm,wAt,maxDay
    end
    local function betterChar(a,b)
        local a0,a1,a2,a3,a4,a5,a6=rankChar(a); local b0,b1,b2,b3,b4,b5,b6=rankChar(b)
        if a0~=b0 then return a0>b0 end
        if a1~=b1 then return a1>b1 end
        if a2~=b2 then return a2>b2 end
        if a3~=b3 then return a3>b3 end
        if a4~=b4 then return a4>b4 end
        if a5~=b5 then return a5>b5 end
        if a6~=b6 then return a6>b6 end
        return a<b
    end
    local chars,charSnaps,aliasToCanon={},{},{}
    for _,list in pairs(groups) do
        tsort(list,betterChar)
        local canon=list[1]; chars[#chars+1]=canon
        local merged={}
        for _,srcChar in ipairs(list) do
            aliasToCanon[srcChar]=canon
            for day,snap in pairs(tbl(snapsTbl[srcChar])) do
                if merged[day]==nil and type(snap)=="table" then merged[day]=snap end
            end
        end
        charSnaps[canon]=merged
    end
    tsort(chars)
    return chars,charSnaps,aliasToCanon
end
Model.ResolveCanonicalPortfolioChars = resolveCanonicalPortfolioChars
local function collectIntradayPoints(snapsTbl, dayKeys, minTs)
    local rawPts = {}
    if type(snapsTbl) ~= "table" then return rawPts end
    local seenDay = {}
    for _, dayKey in ipairs(dayKeys) do
        if type(dayKey) == "string" and dayKey ~= "" and not seenDay[dayKey] then
            seenDay[dayKey] = true
            local intraday = snapsTbl[dayKey]
            if type(intraday) == "table" then
                local points = intraday.points or intraday
                if type(points) == "table" then
                    for k, point in pairs(points) do
                        if type(point) == "table" then
                            local ptTime = finiteNum(point.time) or finiteNum(point.at)
                            local derived = false
                            if not ptTime or ptTime <= 0 then
                                local numK = finiteNum(k)
                                if numK ~= nil and numK >= 100000 then
                                    ptTime = numK
                                    derived = true
                                else
                                    local hr = finiteNum(point.hour) or numK
                                    if hr == nil and type(k) == "string" then
                                        hr = finiteNum(k:match("^h(%d+)$"))
                                    end
                                    if hr ~= nil and hr >= 0 and hr <= 23 then
                                        ptTime = parseDayHour(dayKey, hr)
                                        derived = (ptTime ~= nil)
                                    end
                                end
                            end
                            if ptTime and (not minTs or ptTime >= minTs) then
                                if derived then
                                    local copy = {}; for pk, pv in pairs(point) do copy[pk] = pv end
                                    copy.time = ptTime
                                    rawPts[#rawPts + 1] = copy
                                else
                                    rawPts[#rawPts + 1] = point
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return rawPts
end
local function buildIntradaySeries(pointsList,f)
    if type(pointsList)~="table" or #pointsList==0 then return {} end
    f=f or {}
    local unionSet={}
    for _,point in ipairs(pointsList) do
        if type(point)=="table" and type(point.chars)=="table" then
            for char,snap in pairs(point.chars) do
                if type(snap)=="table" and selectedChar(char,f) then
                    unionSet[char]=true
                end
            end
        end
    end
    local allowed,aliasToCanon
    if next(unionSet)~=nil then
        local canons,unusedSnaps
        canons,unusedSnaps,aliasToCanon=resolveCanonicalPortfolioChars(unionSet,f)
        allowed={}
        for _,canon in ipairs(canons) do allowed[canon]=true end
    end
    local series={}
    for _,point in ipairs(pointsList) do
        if type(point)=="table" then
            local gold,items,listed=tonumber(point.gold),tonumber(point.items),tonumber(point.listed)
            local matched=false
            local anyBackfilled=false
            local anyFrozen=(point.frozen==true)
            if type(point.chars)=="table" then
                local byCanon={}
                for char,snap in pairs(point.chars) do
                    if type(snap)=="table" and selectedChar(char,f) then
                        local canon=(aliasToCanon and aliasToCanon[char]) or char
                        if not allowed or allowed[canon] then
                            local isExact=(char==canon)
                            local isFull=(type(char)=="string" and char:find("--",1,true)==nil)
                            local cur=byCanon[canon]
                            local take=(cur==nil)
                                or (isExact and not cur.isExact)
                                or (isExact==cur.isExact and isFull and not cur.isFull)
                                or (isExact==cur.isExact and isFull==cur.isFull and tostring(char)<tostring(cur.char))
                            if take then
                                byCanon[canon]={char=char,snap=snap,isExact=isExact,isFull=isFull}
                            end
                        end
                    end
                end
                gold,items,listed=0,0,0
                for _,pick in pairs(byCanon) do
                    matched=true
                    local ws=pick.snap
                    gold=gold+(tonumber(ws.gold) or 0)
                    items=items+(tonumber(ws.items) or 0)
                    listed=listed+(tonumber(ws.listed) or 0)
                    if ws.backfilled==true or (ws.backfilled==nil and point.backfilled==true) then
                        anyBackfilled=true
                    end
                    if ws.frozen==true then
                        anyFrozen=true
                    end
                end
            elseif gold~=nil or items~=nil or listed~=nil then
                if not f.econ or point.econ==nil or point.econ==f.econ then
                    matched=true
                    gold=gold or 0; items=items or 0; listed=listed or 0
                    anyBackfilled=(point.backfilled==true)
                end
            end
            if matched then
                local wealth=(type(point.chars)~="table" and tonumber(point.total or point.wealth)) or (gold+items+listed)
                local outRow={time=tonumber(point.time or point.at) or 0,gold=gold,items=items,listed=listed,total=wealth,wealth=wealth}
                if anyBackfilled then outRow.backfilled=true end
                if anyFrozen then outRow.frozen=true end
                series[#series+1]=outRow
            end
        end
    end
    tsort(series,function(a,b) return a.time<b.time end)
    while #series>1440 do table.remove(series,1) end
    return series
end
local function collectInternalTransit(f,aliasToCanon)
    local root=db()
    local list=root.inTransitMail
    if type(list)~="table" or #list==0 then return {} end
    local inv=root.inventory or {}
    local now=nowSec()
    local byCanon={}
    for _,e in ipairs(list) do
        if type(e)=="table" and e.fromChar~="Auction House"
            and type(e.toChar)=="string" and e.toChar~=""
            and (e.expiresAt==nil or (tonumber(e.expiresAt) or 0)>now) then
            local canon=(aliasToCanon and aliasToCanon[e.toChar]) or e.toChar
            if charMatches(canon,f) then
                local rec=byCanon[canon]
                local sentAt=tonumber(e.sentAt) or 0
                local invCanon=inv[canon]
                local invRaw=inv[e.toChar]
                local recMailAt=max(
                    (type(invCanon)=="table" and tonumber(invCanon.mailAt)) or 0,
                    (type(invRaw)=="table" and tonumber(invRaw.mailAt)) or 0
                )
                local includeItems=(sentAt==0 or recMailAt<=sentAt)
                local moneyVal=tonumber(e.money) or 0
                if includeItems and type(e.items)=="table" then
                    for rawID,rawQty in pairs(e.items) do
                        local id=tonumber(rawID)
                        local qty=tonumber(rawQty) or 0
                        if id and id>0 and qty>0 then
                            if not rec then rec={items={},gold=0}; byCanon[canon]=rec end
                            rec.items[id]=(rec.items[id] or 0)+qty
                        end
                    end
                end
                if moneyVal>0 then
                    if not rec then rec={items={},gold=0}; byCanon[canon]=rec end
                    rec.gold=rec.gold+moneyVal
                end
            end
        end
    end
    return byCanon
end
local function valueTransitItems(charEcon,transitItems)
    if type(transitItems)~="table" or next(transitItems)==nil then return {},0 end
    local h=H()
    local hostDB=type(_G.MerchantMasterDB)=="table" and _G.MerchantMasterDB or {}
    local active=resolveActiveEcon(h,charEcon)
    local canValue=(ns.Capture and type(ns.Capture.ValueWealthItem)=="function" and h~=nil)
    local rows,totalVal={},0
    local evalFn=function()
        for _,id in ipairs(sortedKeys(transitItems)) do
            local qty=tonumber(transitItems[id]) or 0
            if id and id>0 and qty>0 then
                local unit
                if canValue then
                    local v=ns.Capture.ValueWealthItem(h,hostDB,charEcon,active,id,false,"mail")
                    unit=tonumber(v) or 0
                else
                    unit=tonumber(Model.MarketOrVendorPrice(id)) or 0
                end
                unit=floor(unit+0.5)
                local total=floor(qty*unit+0.5)
                totalVal=totalVal+total
                rows[#rows+1]={
                    id=id,name=Model.ItemName(id),qty=qty,unit=unit,total=total,
                    basis="In-Transit Mail",inTransit=true,
                }
            end
        end
    end
    if canValue and ns.Capture and type(ns.Capture.WithCharEconomy)=="function" then
        local ok=ns.Capture.WithCharEconomy(h,hostDB,charEcon,evalFn)
        if not ok then rows,totalVal={},0 end
    else
        evalFn()
    end
    return rows,totalVal
end
local function hasStoredWealth(w)
    if type(w)~="table" or type(w.cats)~="table" then return false end
    for _,catKey in ipairs({"bags","bank","mail","gear"}) do
        local list=w.cats[catKey]
        if type(list)=="table" and #list>0 then return true end
    end
    return false
end
local function revalueStoredWealthTotal(char,snap)
    local wTbl=tbl(db().wealth)
    local stored=wTbl[char]
    if type(stored)~="table" or type(stored.cats)~="table" then return nil,false end
    local h=H()
    local hostDB=type(_G.MerchantMasterDB)=="table" and _G.MerchantMasterDB or {}
    local charEcon=Store.DeriveEcon(char,stored.econ or (snap and snap.econ))
    local active=resolveActiveEcon(h,charEcon)
    local canValue=(ns.Capture and ns.Capture.ValueWealthItem and h~=nil) and true or false
    local sum=0
    if h and h.BeginEval then h.BeginEval(h.app and h.app.getUIPriceBank and h.app.getUIPriceBank()) end
    local okRev,errRev=pcall(function()
        for _,catKey in ipairs({"bags","bank","mail","gear"}) do
            local deduped=dedupeWealthList(stored.cats[catKey],catKey)
            for _,it in ipairs(deduped) do
                if type(it)=="table" then
                    local id=tonumber(it.id)
                    if id and id>0 and canValue then
                        local unit=ns.Capture.ValueWealthItem(h,hostDB,charEcon,active,id,it.bound,catKey)
                        unit=floor((tonumber(unit) or 0)+0.5)
                        sum=sum+floor((tonumber(it.qty) or 0)*unit+0.5)
                    else
                        sum=sum+(tonumber(it.total) or 0)
                    end
                end
            end
        end
    end)
    if h and h.EndEval then h.EndEval() end
    if not okRev then
        local storedSum=0
        for _,catKey in ipairs({"bags","bank","mail","gear"}) do
            local deduped=dedupeWealthList(stored.cats[catKey],catKey)
            for _,it in ipairs(deduped) do
                if type(it)=="table" then storedSum=storedSum+(tonumber(it.total) or 0) end
            end
        end
        return storedSum,false
    end
    return sum,canValue
end
local function hasInventoryData(inv)
    if type(inv)~="table" then return false end
    if (tonumber(inv.mailGold) or 0)>0 then return true end
    for _,catKey in ipairs({"bags","bank","mail","gear"}) do
        local m=inv[catKey]
        if type(m)=="table" then
            for _,q in pairs(m) do if (tonumber(q) or 0)>0 then return true end end
        end
    end
    return false
end
local function hasExplicitCharEcon(char,meta)
    if type(meta)=="table" and ((type(meta.economy)=="string" and meta.economy~="") or (type(meta.econ)=="string" and meta.econ~="")) then
        return true
    end
    return Store.DeriveEcon(char,"")~=""
end
local function hasHostCharData(hc)
    if type(hc)~="table" then return false end
    if (tonumber(hc.money) or 0)>0 then return true end
    for _,catKey in ipairs({"bags","bank","mail","gear"}) do
        local m=hc[catKey]
        if type(m)=="table" and next(m)~=nil then return true end
    end
    return false
end
local function portfolio(f,from,to,seriesOnly)
    local todayKey=Store.DayKey()
    local includeTransit=(todayKey<=to)
    local root=db()
    local wealthTbl=tbl(root.wealth)
    local lotsTbl=tbl(root.lots)
    local invTbl=tbl(root.inventory)
    local hostCharsTbl=type(_G.MerchantMasterDB)=="table" and tbl(_G.MerchantMasterDB.chars) or {}
    local days,rawCharSet={},{}
    for char,snaps in pairs(tbl(root.snaps)) do if charMatches(char,f) then rawCharSet[char]=true end end
    for char,byItem in pairs(lotsTbl) do
        if type(byItem)=="table" and charMatches(char,f) and next(byItem)~=nil then rawCharSet[char]=true end
    end
    for char,w in pairs(wealthTbl) do
        if hasStoredWealth(w) and charMatches(char,f) then rawCharSet[char]=true end
    end
    for char,inv in pairs(invTbl) do
        if hasInventoryData(inv) and charMatches(char,f) then rawCharSet[char]=true end
    end
    local activeHostKey=H() and H().app and H().app.charKey or nil
    local hasLedgerSnaps=next(tbl(root.snaps))~=nil
    for char,hc in pairs(hostCharsTbl) do
        if hasHostCharData(hc) and hasExplicitCharEcon(char,hc) and charMatches(char,f) then
            if char~=activeHostKey or not hasLedgerSnaps or rawCharSet[char] then
                rawCharSet[char]=true
            end
        end
    end
    if includeTransit then
        local nowTs=nowSec()
        local aliasRaw={}
        for c in pairs(rawCharSet) do aliasRaw[c]=true end
        if f.char and f.char~="all" then aliasRaw[f.char]=true end
        if type(f.chars)=="table" then
            for c,on in pairs(f.chars) do if on==true then aliasRaw[c]=true end end
        end
        local transitEntries={}
        local hostChars=hostCharsTbl
        for _,e in ipairs(tbl(root.inTransitMail)) do
            if type(e)=="table" and e.fromChar~="Auction House"
                and type(e.toChar)=="string" and e.toChar~=""
                and (e.expiresAt==nil or (tonumber(e.expiresAt) or 0)>nowTs) then
                local econOK=true
                if f.econ then
                    local meta=hostChars[e.toChar]
                    local eEcon=type(meta)=="table" and (meta.economy or meta.econ) or nil
                    if e.toChar~=f.econ and eEcon~=f.econ and Store.DeriveEcon(e.toChar)~=f.econ then econOK=false end
                end
                if econOK then
                    aliasRaw[e.toChar]=true
                    transitEntries[#transitEntries+1]=e
                end
            end
        end
        if #transitEntries>0 then
            local _,_,preAlias=resolveCanonicalPortfolioChars(aliasRaw,f)
            for _,e in ipairs(transitEntries) do
                local canon=preAlias[e.toChar] or e.toChar
                if charMatches(canon,f) or charMatches(e.toChar,f) then
                    rawCharSet[e.toChar]=true
                    if canon~=e.toChar and charMatches(canon,f) then rawCharSet[canon]=true end
                end
            end
        end
    end
    if seriesOnly and next(rawCharSet)==nil then
        return {series={},latestTotal=0,latestGold=0,latestItems=0,latestListed=0,latestListedAsk=0,firstTotal=0}
    end
    local chars,charSnaps,aliasToCanon=resolveCanonicalPortfolioChars(rawCharSet,f)
    local transitByChar=includeTransit and collectInternalTransit(f,aliasToCanon) or {}
    local function charRawMailGold(canon)
        local invC=invTbl[canon]
        local mg=(type(invC)=="table" and tonumber(invC.mailGold)) or 0
        if mg<=0 then
            for src,dst in pairs(aliasToCanon) do
                if dst==canon and src~=canon and type(invTbl[src])=="table" then
                    local amg=tonumber(invTbl[src].mailGold) or 0
                    if amg>mg then mg=amg end
                end
            end
        end
        return mg>0 and mg or 0
    end
    for _,canon in ipairs(chars) do
        for day in pairs(charSnaps[canon] or {}) do if day<=to then days[day]=true end end
        if todayKey<=to and type(lotsTbl[canon])=="table" and next(lotsTbl[canon])~=nil then days[todayKey]=true end
        if todayKey<=to and (hasStoredWealth(wealthTbl[canon]) or hasInventoryData(invTbl[canon]) or hasHostCharData(hostCharsTbl[canon])) then days[todayKey]=true end
        local tr=transitByChar[canon]
        if includeTransit and ((tr and ((tr.gold or 0)>0 or next(tr.items or {})~=nil)) or charRawMailGold(canon)>0) then days[todayKey]=true end
    end
    local last,series,lastDay={},{},{}; local baseline
    for _,day in ipairs(sortedKeys(days)) do
        local row={day=day,label=day,gold=0,items=0,listed=0,total=0}
        for _,char in ipairs(chars) do
            local snap=charSnaps[char] and charSnaps[char][day]; if type(snap)=="table" then last[char]=snap; lastDay[char]=day end
            snap=last[char]
            if snap then row.gold=row.gold+(snap.gold or 0); row.items=row.items+(snap.items or 0); row.listed=row.listed+(snap.listed or 0) end
        end
        row.total=row.gold+row.items+row.listed
        if day>=from then
            if baseline and #series==0 and day>from then baseline.day=from; baseline.label=from; series[#series+1]=baseline end
            series[#series+1]=row
        else baseline=row end
    end
    if #series==0 and baseline then baseline.day=from; baseline.label=from; series[1]=baseline end
    if seriesOnly then
        if not includeTransit then
            local latestHist = series[#series] or {}
            local firstHist = series[1] or {}
            return {
                series=series,
                latestTotal=latestHist.total or 0,
                latestGold=latestHist.gold or 0,
                latestItems=latestHist.items or 0,
                latestListed=latestHist.listed or 0,
                latestListedAsk=0,
                firstTotal=firstHist.total or 0,
            }
        end
        local headGold,headItems,headListed,headListedAsk,first=0,0,0,0,series[1] or {}
        local h=H(); local hostDB=type(_G.MerchantMasterDB)=="table" and _G.MerchantMasterDB or {}
        if h and h.BeginEval then h.BeginEval(h.app and h.app.getUIPriceBank and h.app.getUIPriceBank()) end
        local okSer,errSer=pcall(function()
            for _,char in ipairs(chars) do
                local tr=transitByChar[char]
                local transitGold=(tr and tonumber(tr.gold)) or 0
                local rawMailGold=includeTransit and charRawMailGold(char) or 0
                local unlootedMailGold=includeTransit and max(0,rawMailGold-transitGold) or 0
                local hasTransit=transitGold>0 or unlootedMailGold>0 or (tr and next(tr.items or {})~=nil)
                local hasWealth=hasStoredWealth(wealthTbl[char])
                local hasInv=hasInventoryData(invTbl[char])
                local hc=hostCharsTbl[char]
                local hasHost=hasHostCharData(hc)
                local s=last[char]
                    or (type(lotsTbl[char])=="table" and next(lotsTbl[char])~=nil and {gold=0,items=0,listed=0,econ=Store.DeriveEcon(char)})
                    or (hasWealth and {gold=0,items=0,listed=0,econ=Store.DeriveEcon(char)})
                    or (hasInv and {gold=(type(hc)=="table" and tonumber(hc.money)) or 0,items=0,listed=0,econ=Store.DeriveEcon(char,invTbl[char] and (invTbl[char].economyKey or invTbl[char].econ))})
                    or (hasHost and {gold=tonumber(hc.money) or 0,items=0,listed=0,econ=Store.DeriveEcon(char,hc.economy or hc.econ)})
                    or (hasTransit and {gold=0,items=0,listed=0,econ=Store.DeriveEcon(char)})
                if s then
                    local lVal,lAsk=s.listed or 0,0
                    if type(lotsTbl[char])=="table" then
                        local charEcon=Store.DeriveEcon(char,s.econ)
                        local active=resolveActiveEcon(h,charEcon)
                        if ns.Capture and type(ns.Capture.ValueListedLots)=="function" and h~=nil then
                            lVal,lAsk=ns.Capture.ValueListedLots(h,hostDB,charEcon,active,Store.Lots(char),{skipRows=true})
                        else
                            lVal=0
                            for _,lots in pairs(Store.Lots(char)) do
                                if type(lots)=="table" then
                                    for _,lot in ipairs(lots) do if type(lot)=="table" then lVal=lVal+floor((tonumber(lot.qty) or 0)*(tonumber(lot.unit) or 0)+0.5) end end
                                end
                            end
                            lAsk=lVal
                        end
                    end
                    local tItemsVal=0
                    if tr and next(tr.items or {})~=nil then
                        local _,tv=valueTransitItems(Store.DeriveEcon(char,s.econ),tr.items)
                        tItemsVal=tv
                    end
                    local itemsVal=s.items or 0
                    if type(wealthTbl[char])=="table" and type(wealthTbl[char].cats)=="table" then
                        local revalSum,revalLive=revalueStoredWealthTotal(char,s)
                        if revalSum~=nil and (revalLive or last[char]==nil) then
                            itemsVal=revalSum
                        end
                    elseif last[char]==nil and (hasInv or hasHost) then
                        local detail=buildCharWealthDetail(char,s)
                        local cats=detail and detail.cats or {}
                        local synthSum=0
                        for _,catKey in ipairs({"bags","bank","mail","gear"}) do
                            for _,it in ipairs(cats[catKey] or {}) do synthSum=synthSum+(tonumber(it.total) or 0) end
                        end
                        itemsVal=synthSum
                    end
                    headGold=headGold+(s.gold or 0)+transitGold+unlootedMailGold
                    headItems=headItems+itemsVal+tItemsVal
                    headListed=headListed+lVal
                    headListedAsk=headListedAsk+(lAsk or 0)
                end
            end
        end)
        if h and h.EndEval then h.EndEval() end
        if not okSer then
            local fallbackLatest=series[#series] or {}
            headGold=fallbackLatest.gold or 0
            headItems=fallbackLatest.items or 0
            headListed=fallbackLatest.listed or 0
            headListedAsk=0
        end
        local headTotal=headGold+headItems+headListed
        if #series>0 and series[#series].day==todayKey then
            series[#series].gold=headGold; series[#series].items=headItems; series[#series].listed=headListed; series[#series].total=headTotal
        end
        return {series=series,latestTotal=headTotal,latestGold=headGold,latestItems=headItems,latestListed=headListed,latestListedAsk=headListedAsk,firstTotal=first.total or 0}
    end
    local needle=strlower(f.search or "")
    local catMap,categories={},{}
    for order,meta in ipairs(WEALTH_CAT_META) do
        local cat={catKey=meta.key,title=meta.title,order=order,total=0,itemCount=0,unitCount=0,items={}}
        catMap[meta.key]=cat; categories[#categories+1]=cat
    end
    local byChar={}
    local latestBags,latestBank,latestMail,latestGear,latestListedAsk=0,0,0,0,0
    local reconciledSynthetic=false
    if not includeTransit then
        for _,char in ipairs(chars) do
            local s=last[char]
            if s then
                local cShort=Model.CharShort(char)
                local cGold=tonumber(s.gold) or 0
                local cItems=tonumber(s.items) or 0
                local cListed=tonumber(s.listed) or 0
                local cBags=tonumber(s.bags) or 0
                local cBank=tonumber(s.bank) or 0
                local cMail=tonumber(s.mail) or 0
                local cGear=tonumber(s.gear) or 0
                latestBags=latestBags+cBags; latestBank=latestBank+cBank; latestMail=latestMail+cMail; latestGear=latestGear+cGear
                if cGold>0 or #chars==1 then
                    if needle=="" or contains(cShort,needle) or contains("liquid gold",needle) or contains("character cash",needle) then
                        local gCat=catMap.gold
                        gCat.total=gCat.total+cGold; gCat.itemCount=gCat.itemCount+1; gCat.unitCount=gCat.unitCount+1
                        gCat.items[#gCat.items+1]={char=char,charShort=cShort,owner=cShort,name=cShort,label=cShort,basis="Character Cash",qty=nil,unit=nil,total=cGold,isGoldRow=true}
                    end
                end
                if cItems>0 and needle=="" then
                    local bCat=catMap.bags
                    bCat.total=bCat.total+cItems; bCat.itemCount=bCat.itemCount+1
                    bCat.items[#bCat.items+1]={char=char,charShort=cShort,owner=cShort,name="Historical Snapshot Inventory ("..cShort..")",label="Historical Snapshot Inventory ("..cShort..")",basis="Snapshot Aggregate",qty=nil,unit=nil,total=cItems}
                end
                if cListed>0 and needle=="" then
                    local lCat=catMap.listed
                    lCat.total=lCat.total+cListed; lCat.itemCount=lCat.itemCount+1
                    lCat.items[#lCat.items+1]={char=char,charShort=cShort,owner=cShort,name="Historical Listed AH ("..cShort..")",label="Historical Listed AH ("..cShort..")",basis="Snapshot Aggregate",qty=nil,unit=nil,total=cListed}
                end
                byChar[#byChar+1]={
                    char=char,charShort=cShort,name=char,gold=cGold,items=cItems,
                    bags=cBags,bank=cBank,mail=cMail,gear=cGear,
                    listed=cListed,total=cGold+cItems+cListed,econ=s.econ,goldOnly=s.goldOnly,lastDay=lastDay[char],
                }
            end
        end
        local latest=series[#series] or {}; local first=series[1] or {}
        local headGold,headItems,headListed=latest.gold or 0,latest.items or 0,latest.listed or 0
        return {
            series=series,byChar=byChar,categories=categories,
            latestTotal=headGold+headItems+headListed,latestGold=headGold,latestItems=headItems,latestListed=headListed,
            latestListedAsk=0,
            latestBags=latestBags,latestBank=latestBank,latestMail=latestMail,latestGear=latestGear,
            firstTotal=first.total or 0,
        }
    end
    local hFull=H()
    if hFull and hFull.BeginEval then hFull.BeginEval(hFull.app and hFull.app.getUIPriceBank and hFull.app.getUIPriceBank()) end
    local okFull,errFull=pcall(function()
    for _,char in ipairs(chars) do
        local tr=transitByChar[char]
        local transitGold=(tr and tonumber(tr.gold)) or 0
        local rawMailGold=includeTransit and charRawMailGold(char) or 0
        local unlootedMailGold=includeTransit and max(0,rawMailGold-transitGold) or 0
        local transitItemsMap=tr and tr.items or nil
        local hasTransit=transitGold>0 or unlootedMailGold>0 or (transitItemsMap~=nil and next(transitItemsMap)~=nil)
        local hasWealth=hasStoredWealth(wealthTbl[char])
        local hasInv=hasInventoryData(invTbl[char])
        local hc=hostCharsTbl[char]
        local hasHost=hasHostCharData(hc)
        local s=last[char]
            or (type(lotsTbl[char])=="table" and next(lotsTbl[char])~=nil and {gold=0,items=0,listed=0,econ=Store.DeriveEcon(char)})
            or (hasWealth and {gold=0,items=0,listed=0,econ=Store.DeriveEcon(char)})
            or (hasInv and {gold=(type(hc)=="table" and tonumber(hc.money)) or 0,items=0,listed=0,econ=Store.DeriveEcon(char,invTbl[char] and (invTbl[char].economyKey or invTbl[char].econ))})
            or (hasHost and {gold=tonumber(hc.money) or 0,items=0,listed=0,econ=Store.DeriveEcon(char,hc.economy or hc.econ)})
            or (hasTransit and {gold=0,items=0,listed=0,econ=Store.DeriveEcon(char)})
        if s then
            local cShort=Model.CharShort(char)
            local detail=buildCharWealthDetail(char,s)
            local cats=detail and detail.cats or {}
            local detailEcon=Store.DeriveEcon(char,(detail and detail.econ) or s.econ)
            local transitRows,transitMailVal=valueTransitItems(detailEcon,transitItemsMap)
            if #transitRows>0 then
                cats.mail=cats.mail or {}
                for _,row in ipairs(transitRows) do cats.mail[#cats.mail+1]=row end
                tsort(cats.mail,function(a,b)
                    if (a.total or 0)~=(b.total or 0) then return (a.total or 0)>(b.total or 0) end
                    return tostring(a.name or "")<tostring(b.name or "")
                end)
            end
            local baseGold=s.gold or 0
            local cGold=baseGold+transitGold+unlootedMailGold
            if baseGold>0 or (#chars==1 and transitGold<=0 and unlootedMailGold<=0) then
                if needle=="" or contains(cShort,needle) or contains("liquid gold",needle) or contains("character cash",needle) then
                    local gCat=catMap.gold
                    gCat.total=gCat.total+baseGold; gCat.itemCount=gCat.itemCount+1; gCat.unitCount=gCat.unitCount+1
                    gCat.items[#gCat.items+1]={char=char,charShort=cShort,owner=cShort,name=cShort,label=cShort,basis="Character Cash",qty=nil,unit=nil,total=baseGold,isGoldRow=true}
                end
            end
            if transitGold>0 then
                local tName=cShort.." (In Mail)"
                if needle=="" or contains(tName,needle) or contains(cShort,needle) or contains("liquid gold",needle) or contains("in-transit mail",needle) or contains("in mail",needle) then
                    local gCat=catMap.gold
                    gCat.total=gCat.total+transitGold; gCat.itemCount=gCat.itemCount+1; gCat.unitCount=gCat.unitCount+1
                    gCat.items[#gCat.items+1]={char=char,charShort=cShort,owner=cShort,name=tName,label=tName,basis="In-Transit Mail",qty=nil,unit=nil,total=transitGold,isGoldRow=true,inTransit=true}
                end
            end
            if unlootedMailGold>0 then
                local mName=cShort.." (Inbox Gold)"
                if needle=="" or contains(mName,needle) or contains(cShort,needle) or contains("liquid gold",needle) or contains("unlooted mail",needle) or contains("inbox gold",needle) then
                    local gCat=catMap.gold
                    gCat.total=gCat.total+unlootedMailGold; gCat.itemCount=gCat.itemCount+1; gCat.unitCount=gCat.unitCount+1
                    gCat.items[#gCat.items+1]={char=char,charShort=cShort,owner=cShort,name=mName,label=mName,basis="Unlooted Mail",qty=nil,unit=nil,total=unlootedMailGold,isGoldRow=true,inMail=true}
                end
            end
            local charItemSum={bags=0,bank=0,mail=0,gear=0,listed=0}
            for _,catKey in ipairs({"bags","bank","mail","gear","listed"}) do
                local cat=catMap[catKey]
                for _,it in ipairs(cats[catKey] or {}) do
                    local nm=it.name or (it.id and Model.ItemName(it.id)) or "-"
                    charItemSum[catKey]=charItemSum[catKey]+(it.total or 0)
                    if catKey=="listed" then
                        latestListedAsk=latestListedAsk+(tonumber(it.listedTotal) or 0)
                    end
                    if needle=="" or contains(nm,needle) or contains(cShort,needle) or contains(it.basis,needle) or contains(cat.title,needle) then
                        cat.total=cat.total+(it.total or 0)
                        cat.itemCount=cat.itemCount+1
                        cat.unitCount=cat.unitCount+(it.qty or 0)
                        if catKey=="listed" then
                            cat.rawAskTotal=(cat.rawAskTotal or 0)+(tonumber(it.listedTotal) or 0)
                        end
                        cat.items[#cat.items+1]={
                            char=char,charShort=cShort,owner=cShort,
                            itemID=it.id,icon=it.id and Model.ItemIcon(it.id) or nil,
                            name=nm,label=nm,basis=it.basis or "-",
                            qty=it.qty or 0,unit=it.unit or 0,total=it.total or 0,
                            bound=it.bound or nil,catKey=catKey,inTransit=it.inTransit or nil,
                            listedUnit=it.listedUnit,listedTotal=it.listedTotal,buyoutQty=it.buyoutQty,
                        }
                    end
                end
            end
            local isRevalued=(detail and (detail.synthetic or detail.revalued)) and true or false
            local baseMailSum=charItemSum.mail-transitMailVal
            local accountedBaseInv=charItemSum.bags+charItemSum.bank+baseMailSum+charItemSum.gear
            local useRevaluedBase=(isRevalued and (accountedBaseInv>0 or (detail and detail.revalued))) or (last[char]==nil and accountedBaseInv>0)
            local cBags=useRevaluedBase and charItemSum.bags or (s.bags~=nil and s.bags or charItemSum.bags)
            local cBank=useRevaluedBase and charItemSum.bank or (s.bank~=nil and s.bank or charItemSum.bank)
            local cMail=useRevaluedBase and charItemSum.mail or ((s.mail~=nil and s.mail or baseMailSum)+transitMailVal)
            local cGear=useRevaluedBase and charItemSum.gear or (s.gear~=nil and s.gear or charItemSum.gear)
            latestBags=latestBags+cBags; latestBank=latestBank+cBank; latestMail=latestMail+cMail; latestGear=latestGear+cGear
            local baseInvItems=s.items or 0
            local invItems=baseInvItems
            if useRevaluedBase then
                invItems=accountedBaseInv+transitMailVal
                if invItems~=baseInvItems then reconciledSynthetic=true end
            else
                invItems=baseInvItems+transitMailVal
            end
            if transitMailVal>0 or transitGold>0 or unlootedMailGold>0 or (last[char]==nil and baseGold>0) then reconciledSynthetic=true end
            if accountedBaseInv==0 and baseInvItems>0 and needle=="" then
                local bCat=catMap.bags
                bCat.total=bCat.total+baseInvItems; bCat.itemCount=bCat.itemCount+1
                bCat.items[#bCat.items+1]={char=char,charShort=cShort,owner=cShort,name="Legacy Snapshot Inventory ("..cShort..")",label="Legacy Snapshot Inventory ("..cShort..")",basis="Snapshot Aggregate",qty=nil,unit=nil,total=baseInvItems}
            end
            local cListed=s.listed or 0
            local hasLotTable=db().lots and db().lots[char]~=nil
            if (hasLotTable or (isRevalued and charItemSum.listed>0)) and charItemSum.listed~=cListed then
                cListed=charItemSum.listed; reconciledSynthetic=true
            end
            if charItemSum.listed==0 and cListed>0 and needle=="" then
                local lCat=catMap.listed
                lCat.total=lCat.total+cListed; lCat.itemCount=lCat.itemCount+1
                lCat.items[#lCat.items+1]={char=char,charShort=cShort,owner=cShort,name="Open AH Lots ("..cShort..")",label="Open AH Lots ("..cShort..")",basis="Snapshot Aggregate",qty=nil,unit=nil,total=cListed}
            end
            byChar[#byChar+1]={
                char=char,charShort=cShort,name=char,gold=cGold,items=invItems,
                bags=cBags,bank=cBank,mail=cMail,gear=cGear,
                listed=cListed,total=cGold+invItems+cListed,econ=s.econ,goldOnly=s.goldOnly,lastDay=lastDay[char],
            }
        end
    end
    end)
    if hFull and hFull.EndEval then hFull.EndEval() end
    if not okFull then
        reconciledSynthetic=false
    end
    for _,cat in ipairs(categories) do
        tsort(cat.items,function(a,b)
            if (a.total or 0)~=(b.total or 0) then return (a.total or 0)>(b.total or 0) end
            return tostring(a.name or "")<tostring(b.name or "")
        end)
    end
    local latest=series[#series] or {}; local first=series[1] or {}
    local headGold,headItems,headListed=latest.gold or 0,latest.items or 0,latest.listed or 0
    if reconciledSynthetic and #byChar>0 then
        headGold,headItems,headListed=0,0,0
        for _,bc in ipairs(byChar) do
            headGold=headGold+(bc.gold or 0); headItems=headItems+(bc.items or 0); headListed=headListed+(bc.listed or 0)
        end
        if #series>0 and latest.day==todayKey then
            latest.gold=headGold; latest.items=headItems; latest.listed=headListed; latest.total=headGold+headItems+headListed
        end
    end
    return {
        series=series,byChar=byChar,categories=categories,
        latestTotal=headGold+headItems+headListed,latestGold=headGold,latestItems=headItems,latestListed=headListed,
        latestListedAsk=latestListedAsk,
        latestBags=latestBags,latestBank=latestBank,latestMail=latestMail,latestGear=latestGear,
        firstTotal=first.total or 0,
    }
end
local OVERVIEW_DENSE_MAX=32768
local overviewProfit={}
local overviewSaleGross={}
local overviewBuySpent={}
local overviewEst={}
local overviewIDs={}
for i=1,OVERVIEW_DENSE_MAX do
    overviewProfit[i]=false
    overviewSaleGross[i]=0
    overviewBuySpent[i]=0
end
local dayTopSingleCache={}
local dayTopSingleCount=0
local function getDayTopSingles(d,day,dayObj,dayStatsTbl,todayKey,accVer)
    local isPacked=(dayObj.s~=nil)
    local rawRows=dayObj.r
    local rLen=type(rawRows)=="table" and #rawRows or 0
    local entry=dayTopSingleCache[day]
    if entry and entry.db==d then
        if isPacked then
            if entry.s==dayObj.s then return entry.byChar end
        else
            if entry.r==rawRows and entry.rLen==rLen and entry.ver==accVer then return entry.byChar end
        end
    end
    local dsDay=dayStatsTbl[day]
    local tag=isPacked and tostring(#dayObj.s) or nil
    if isPacked and day<todayKey and type(dsDay)=="table" and next(dsDay)~=nil then
        local allTagged=true
        local byChar={}
        for c,ds in next,dsDay do
            if type(ds)=="table" then
                if ds._topSingleTag~=tag then allTagged=false; break end
                if ds.topSingleSale or ds.topSingleBuy then
                    byChar[c]={sale=ds.topSingleSale,buy=ds.topSingleBuy}
                end
            end
        end
        if allTagged then
            if dayTopSingleCount>400 then dayTopSingleCache={}; dayTopSingleCount=0 end
            if not dayTopSingleCache[day] then dayTopSingleCount=dayTopSingleCount+1 end
            dayTopSingleCache[day]={db=d,s=dayObj.s,byChar=byChar}
            return byChar
        end
    end
    local byChar={}
    Store.IterDays(day,day,function(_,raw)
        for _,r in ipairs(raw) do
            local typ=r.type
            local isSale=(typ=="AH_SELL" or typ=="VENDOR_SELL" or typ=="COD_SELL" or typ=="TRADE_SELL")
            local isBuy=(not isSale) and (typ=="AH_BUY" or typ=="VENDOR_BUY" or typ=="VENDOR_BUYBACK" or typ=="COD_BUY" or typ=="TRADE_BUY")
            if isSale or isBuy then
                local char=r.char
                local rec=byChar[char]
                if not rec then rec={}; byChar[char]=rec end
                local qty=max(1,posNum(r.qty) or 1)
                local total=abs(tonumber(r.total) or 0)
                local extra=r.extra
                if isSale then
                    local gross=posNum(extra and extra.gross, saleNetRevenue(r, extra)+(tonumber(extra and extra.fee) or 0)) or 0
                    local unit=gross/qty
                    local cur=rec.sale
                    if not cur or unit>(cur.unit or 0) or (unit==cur.unit and gross>(cur.total or 0)) then
                        rec.sale={itemID=r.itemID,unit=unit,total=gross,time=r.time,buyer=extra and (extra.buyer or extra.counterparty)}
                    end
                else
                    local unit=posNum(r.unit, total/qty) or 0
                    local cur=rec.buy
                    if not cur or unit>(cur.unit or 0) or (unit==cur.unit and total>(cur.total or 0)) then
                        rec.buy={itemID=r.itemID,unit=unit,total=total,time=r.time,seller=extra and (extra.seller or extra.counterparty)}
                    end
                end
            end
        end
    end)
    if isPacked and day<todayKey and type(dsDay)=="table" and next(dsDay)~=nil then
        local allPresent=true
        for c in next,byChar do
            if type(dsDay[c])~="table" then allPresent=false; break end
        end
        if allPresent then
            for c,ds in next,dsDay do
                if type(ds)=="table" then
                    local rec=byChar[c]
                    ds.topSingleSale=rec and rec.sale or nil
                    ds.topSingleBuy=rec and rec.buy or nil
                    ds._topSingleTag=tag
                end
            end
        end
    end
    if dayTopSingleCount>400 then dayTopSingleCache={}; dayTopSingleCount=0 end
    if not dayTopSingleCache[day] then dayTopSingleCount=dayTopSingleCount+1 end
    dayTopSingleCache[day]={db=d,s=isPacked and dayObj.s or nil,r=(not isPacked) and rawRows or nil,rLen=rLen,ver=accVer,byChar=byChar}
    return byChar
end
local function collectOverviewTopSingles(d,dayStatsTbl,from,to,isAllRange,unrestricted,f,todayKey,archiveDay)
    local topSingleSale,topSingleBuy
    local function mergeCharRec(rec)
        if not rec then return end
        local s=rec.sale
        if s and (not topSingleSale or (s.unit or 0)>(topSingleSale.unit or 0) or ((s.unit or 0)==(topSingleSale.unit or 0) and (s.total or 0)>(topSingleSale.total or 0))) then
            topSingleSale=s
        end
        local b=rec.buy
        if b and (not topSingleBuy or (b.unit or 0)>(topSingleBuy.unit or 0) or ((b.unit or 0)==(topSingleBuy.unit or 0) and (b.total or 0)>(topSingleBuy.total or 0))) then
            topSingleBuy=b
        end
    end
    if type(d.days)=="table" and next(d.days)~=nil then
        local accVer=Store.accountingVersion or Store.version
        for day,dayObj in next,d.days do
            if type(dayObj)=="table" and day~=archiveDay and (isAllRange or (day>=from and day<=to)) then
                local byChar=getDayTopSingles(d,day,dayObj,dayStatsTbl,todayKey,accVer)
                for char,rec in next,byChar do
                    if unrestricted or selectedChar(char,f) then
                        mergeCharRec(rec)
                    end
                end
            end
        end
    end
    if isAllRange and type(dayStatsTbl[archiveDay])=="table" then
        for char,ds in next,dayStatsTbl[archiveDay] do
            if type(ds)=="table" and (ds.topSingleSale or ds.topSingleBuy) and (unrestricted or selectedChar(char,f)) then
                mergeCharRec({sale=ds.topSingleSale,buy=ds.topSingleBuy})
            end
        end
    end
    if topSingleSale then
        topSingleSale={itemID=topSingleSale.itemID,name=Model.ItemName(topSingleSale.itemID),unit=topSingleSale.unit,total=topSingleSale.total,time=topSingleSale.time,buyer=topSingleSale.buyer}
    end
    if topSingleBuy then
        topSingleBuy={itemID=topSingleBuy.itemID,name=Model.ItemName(topSingleBuy.itemID),unit=topSingleBuy.unit,total=topSingleBuy.total,time=topSingleBuy.time,seller=topSingleBuy.seller}
    end
    return topSingleSale,topSingleBuy
end
local function slicePortfolioSeries(fullSeries,origFrom,origTo,pFrom,pTo)
    if origFrom==pFrom and origTo==pTo then return fullSeries end
    local sliced={}
    local baselineRow
    for i=1,#fullSeries do
        local row=fullSeries[i]
        if row.day<=origTo then
            if row.day>=origFrom then
                if baselineRow and #sliced==0 and row.day>origFrom then
                    sliced[1]={day=origFrom,label=origFrom,gold=baselineRow.gold,items=baselineRow.items,listed=baselineRow.listed,total=baselineRow.total}
                end
                sliced[#sliced+1]=row
            else
                baselineRow=row
            end
        end
    end
    if #sliced==0 and baselineRow then
        sliced[1]={day=origFrom,label=origFrom,gold=baselineRow.gold,items=baselineRow.items,listed=baselineRow.listed,total=baselineRow.total}
    end
    return sliced
end
local function overview(f,from,to)
    local d=db()
    local origFrom,origTo=from,to
    local isAllRange=(from=="0000-00-00" and to=="9999-99-99")
    local dayStatsTbl,rollTbl,lootTbl,snapsTbl=tbl(d.dayStats),tbl(d.roll),tbl(d.loot),type(d.snaps)=="table" and d.snaps or nil
    local k={profit=0,sales=0,purchases=0,depLost=0,lootValue=0,wealthChange=0,unexplained=0}; local daily={}
    local sp,sg,sb,sest,sids,nUsed=overviewProfit,overviewSaleGross,overviewBuySpent,overviewEst,overviewIDs,0
    local sparseProfit,sparseEst,sparseSales,sparseBuys={},{},{},{}
    local totalSoldQty=0
    local minRollDay
    local hasArchiveData=false
    local allChars=(not f.char or f.char=="all")
    local unrestricted=allChars and not f.chars and (not f.faction or f.faction=="all") and not f.econ
    local unrestrictedChars=unrestricted
    local trackEst=(f.knownCostOnly~=false)
    local activityByDay,activityStats,activityDaySet={},{},{}
    local activeCandidates,nTop={},0
    local nowTs=nowSec()
    local todayKey=Store.DayKey(nowTs)
    local prevProfit,prevSales,prevPurchases=0,0,0
    local prevFrom,prevTo
    if not isAllRange then
        local toTs0=parseDayNoon(to,nowTs)
        local fromTs0=parseDayNoon(from,nowTs)
        local days0=max(1,floor((toTs0-fromTs0+43200)/86400)+1)
        prevTo=shiftDayKey(from,-1,fromTs0)
        prevFrom=shiftDayKey(prevTo,-(days0-1),fromTs0)
    end
    local dayHasSummary,dayHasDepLoss,dayHasBuys={},{},{}
    local econByChar={}
    local archiveDay=Store.ARCHIVE_DAY
    for day,chars in next,dayStatsTbl do
        if type(chars)=="table" then
            local inRange=isAllRange or (day>=from and day<=to)
            local inPrev=(not isAllRange) and (day>=prevFrom and day<=prevTo)
            local selected=false
            local p,sales,buys,deposits,adj=0,0,0,0,0
            local pp,ps,pb=0,0,0
            local sumChars
            if unrestricted then
                for char,ds in next,chars do
                    if type(ds)=="table" then
                        if not selected and next(ds) then selected=true end
                        if inRange then
                            if not sumChars then sumChars={} end
                            sumChars[char]=true
                            local ec=econByChar[char]
                            if not ec then ec=Store.DeriveEcon(char); econByChar[char]=ec end
                            sumChars[ec]=true
                            p=p+(ds.profitDelta or 0); sales=sales+(ds.salesGross or 0); buys=buys+(ds.buySpent or 0); deposits=deposits+(ds.depLost or 0); adj=adj+(ds.adjustTotal or 0)
                        end
                        if inPrev then
                            pp=pp+(ds.profitDelta or 0); ps=ps+(ds.salesGross or 0); pb=pb+(ds.buySpent or 0)
                        end
                    end
                end
            else
                for char,ds in next,chars do
                    if type(ds)=="table" and selectedChar(char,f) then
                        if not selected and next(ds) then selected=true end
                        if inRange then
                            if not sumChars then sumChars={} end
                            sumChars[char]=true
                            local ec=econByChar[char]
                            if not ec then ec=Store.DeriveEcon(char); econByChar[char]=ec end
                            sumChars[ec]=true
                            p=p+(ds.profitDelta or 0); sales=sales+(ds.salesGross or 0); buys=buys+(ds.buySpent or 0); deposits=deposits+(ds.depLost or 0); adj=adj+(ds.adjustTotal or 0)
                        end
                        if inPrev then
                            pp=pp+(ds.profitDelta or 0); ps=ps+(ds.salesGross or 0); pb=pb+(ds.buySpent or 0)
                        end
                    end
                end
            end
            if day~=archiveDay and selected and (nTop<7 or day>activeCandidates[nTop]) then
                local i=min(nTop+1,7)
                while i>1 and day>activeCandidates[i-1] do activeCandidates[i]=activeCandidates[i-1]; i=i-1 end
                activeCandidates[i]=day; nTop=min(nTop+1,7)
            end
            if day==archiveDay and selected then
                hasArchiveData=true
            end
            if day~=archiveDay and selected then
                if not minRollDay or day<minRollDay then minRollDay=day end
            end
            if inRange and sumChars then
                dayHasSummary[day]=sumChars
                if deposits~=0 then dayHasDepLoss[day]=true end
                if buys~=0 then dayHasBuys[day]=true end
                if day~=archiveDay then daily[day]=p end
                k.profit=k.profit+p; k.sales=k.sales+sales; k.purchases=k.purchases+buys; k.depLost=k.depLost+deposits; k.unexplained=k.unexplained+adj
            end
            if inPrev then
                prevProfit=prevProfit+pp; prevSales=prevSales+ps; prevPurchases=prevPurchases+pb
            end
        end
    end
    for i=1,nTop do
        local day=activeCandidates[i]; activityDaySet[day]=true; activityByDay[day]={}; activityStats[day]={}
        for char,ds in next,(dayStatsTbl[day] or {}) do if unrestrictedChars or selectedChar(char,f) then
            activityByDay[day][char]={soldQty=0,salesNet=0,boughtQty=0,spent=0,expired=0,cancelled=0}
            activityStats[day][char]=ds
        end end
    end
    -- Item KPIs stay complete even when estimated-cost rankings are hidden.
    for day,econs in next,rollTbl do
        if type(econs)=="table" then
            if day==archiveDay then
                if isAllRange and not hasArchiveData then
                    for ck,items in next,econs do
                        if type(items)=="table" and next(items)~=nil and (unrestricted or selectedChar(ck,f)) then
                            hasArchiveData=true; break
                        end
                    end
                end
            elseif not minRollDay or day<minRollDay then
                for ck,items in next,econs do
                    if type(items)=="table" and next(items)~=nil and (unrestricted or selectedChar(ck,f)) then
                        minRollDay=day; break
                    end
                end
            end
            local acts=activityDaySet[day] and activityByDay[day] or nil
            local inRange=isAllRange or (day>=from and day<=to)
            if inRange then
                local sumChars=dayHasSummary[day]
                if sumChars then
                    local noDepositLoss=(not dayHasDepLoss[day])
                    local noBuys=(not dayHasBuys[day])
                    local addP,addSales,addBuys,addDep,hasUnsum=0,0,0,0,false
                    if trackEst then
                        for ck,items in next,econs do if type(items)=="table" and (unrestricted or selectedChar(ck,f)) then
                            local a=acts and acts[ck]
                            if sumChars[ck] then
                                for id,r in next,items do
                                    local gross,fee,cogs=r.gross or 0,r.fee or 0,r.cogs or 0
                                    local sold,spent=r.sold or 0,r.spent or 0
                                    totalSoldQty=totalSoldQty+sold
                                    if a then
                                        a.soldQty=a.soldQty+sold; a.salesNet=a.salesNet+gross-fee
                                        a.boughtQty=a.boughtQty+(r.bought or 0); a.spent=a.spent+spent
                                        a.expired=a.expired+(r.expired or 0); a.cancelled=a.cancelled+(r.cancelled or 0)
                                    end
                                    local v=gross-fee-cogs-(r.depLost or 0)
                                    local dp=sp[id]
                                    if dp then
                                        sp[id]=dp+v; sg[id]=sg[id]+gross; sb[id]=sb[id]+spent
                                    elseif dp==false then
                                        nUsed=nUsed+1; sids[nUsed]=id
                                        sp[id]=v; sg[id]=gross; sb[id]=spent
                                    else
                                        sparseProfit[id]=(sparseProfit[id] or 0)+v
                                        if type(id)=="number" and id>0 then
                                            if gross>0 then sparseSales[id]=(sparseSales[id] or 0)+gross end
                                            if spent>0 then sparseBuys[id]=(sparseBuys[id] or 0)+spent end
                                        end
                                    end
                                    if (r.estUnits or 0)>0 then
                                        if dp~=nil then sest[id]=true else sparseEst[id]=true end
                                    end
                                end
                            else
                                hasUnsum=true
                                for id,r in next,items do
                                    local gross,fee,cogs,lost=r.gross or 0,r.fee or 0,r.cogs or 0,r.depLost or 0
                                    local sold,spent=r.sold or 0,r.spent or 0
                                    totalSoldQty=totalSoldQty+sold
                                    if a then
                                        a.soldQty=a.soldQty+sold; a.salesNet=a.salesNet+gross-fee
                                        a.boughtQty=a.boughtQty+(r.bought or 0); a.spent=a.spent+spent
                                        a.expired=a.expired+(r.expired or 0); a.cancelled=a.cancelled+(r.cancelled or 0)
                                    end
                                    local v=gross-fee-cogs-lost
                                    addP=addP+v; addSales=addSales+gross; addBuys=addBuys+spent; addDep=addDep+lost
                                    local dp=sp[id]
                                    if dp then
                                        sp[id]=dp+v; sg[id]=sg[id]+gross; sb[id]=sb[id]+spent
                                    elseif dp==false then
                                        nUsed=nUsed+1; sids[nUsed]=id
                                        sp[id]=v; sg[id]=gross; sb[id]=spent
                                    else
                                        sparseProfit[id]=(sparseProfit[id] or 0)+v
                                        if type(id)=="number" and id>0 then
                                            if gross>0 then sparseSales[id]=(sparseSales[id] or 0)+gross end
                                            if spent>0 then sparseBuys[id]=(sparseBuys[id] or 0)+spent end
                                        end
                                    end
                                    if (r.estUnits or 0)>0 then
                                        if dp~=nil then sest[id]=true else sparseEst[id]=true end
                                    end
                                end
                            end
                        end end
                    elseif unrestricted then
                        for ck,items in next,econs do
                            if type(items)=="table" then
                                local a=acts and acts[ck]
                                if sumChars[ck] then
                                    if a then
                                        if noDepositLoss then
                                            for id,r in next,items do
                                                local gross,fee=r.gross or 0,r.fee or 0
                                                local sold,spent=r.sold or 0,r.spent or 0
                                                totalSoldQty=totalSoldQty+sold
                                                a.soldQty=a.soldQty+sold; a.salesNet=a.salesNet+gross-fee
                                                a.boughtQty=a.boughtQty+(r.bought or 0); a.spent=a.spent+spent
                                                a.expired=a.expired+(r.expired or 0); a.cancelled=a.cancelled+(r.cancelled or 0)
                                                local v=gross-fee-(r.cogs or 0)
                                                local dp=sp[id]
                                                if dp then
                                                    sp[id]=dp+v; sg[id]=sg[id]+gross; sb[id]=sb[id]+spent
                                                elseif dp==false then
                                                    nUsed=nUsed+1; sids[nUsed]=id
                                                    sp[id]=v; sg[id]=gross; sb[id]=spent
                                                else
                                                    sparseProfit[id]=(sparseProfit[id] or 0)+v
                                                    if type(id)=="number" and id>0 then
                                                        if gross>0 then sparseSales[id]=(sparseSales[id] or 0)+gross end
                                                        if spent>0 then sparseBuys[id]=(sparseBuys[id] or 0)+spent end
                                                    end
                                                end
                                            end
                                        else
                                            for id,r in next,items do
                                                local gross,fee=r.gross or 0,r.fee or 0
                                                local sold,spent=r.sold or 0,r.spent or 0
                                                totalSoldQty=totalSoldQty+sold
                                                a.soldQty=a.soldQty+sold; a.salesNet=a.salesNet+gross-fee
                                                a.boughtQty=a.boughtQty+(r.bought or 0); a.spent=a.spent+spent
                                                a.expired=a.expired+(r.expired or 0); a.cancelled=a.cancelled+(r.cancelled or 0)
                                                local v=gross-fee-(r.cogs or 0)-(r.depLost or 0)
                                                local dp=sp[id]
                                                if dp then
                                                    sp[id]=dp+v; sg[id]=sg[id]+gross; sb[id]=sb[id]+spent
                                                elseif dp==false then
                                                    nUsed=nUsed+1; sids[nUsed]=id
                                                    sp[id]=v; sg[id]=gross; sb[id]=spent
                                                else
                                                    sparseProfit[id]=(sparseProfit[id] or 0)+v
                                                    if type(id)=="number" and id>0 then
                                                        if gross>0 then sparseSales[id]=(sparseSales[id] or 0)+gross end
                                                        if spent>0 then sparseBuys[id]=(sparseBuys[id] or 0)+spent end
                                                    end
                                                end
                                            end
                                        end
                                    elseif noDepositLoss and noBuys then
                                        for id,r in next,items do
                                            local dp=sp[id]
                                            local g=r.gross or 0
                                            totalSoldQty=totalSoldQty+(r.sold or 0)
                                            if dp then
                                                sp[id]=dp+g-(r.fee or 0)-(r.cogs or 0)
                                                sg[id]=sg[id]+g
                                            elseif dp==false then
                                                nUsed=nUsed+1; sids[nUsed]=id
                                                sp[id]=g-(r.fee or 0)-(r.cogs or 0)
                                                sg[id]=g
                                            else
                                                sparseProfit[id]=(sparseProfit[id] or 0)+g-(r.fee or 0)-(r.cogs or 0)
                                                if type(id)=="number" and id>0 and g>0 then sparseSales[id]=(sparseSales[id] or 0)+g end
                                            end
                                        end
                                    elseif noDepositLoss then
                                        for id,r in next,items do
                                            local dp=sp[id]
                                            local gross,spent=r.gross or 0,r.spent or 0
                                            totalSoldQty=totalSoldQty+(r.sold or 0)
                                            if dp then
                                                sp[id]=dp+gross-(r.fee or 0)-(r.cogs or 0); sg[id]=sg[id]+gross; sb[id]=sb[id]+spent
                                            elseif dp==false then
                                                nUsed=nUsed+1; sids[nUsed]=id
                                                sp[id]=gross-(r.fee or 0)-(r.cogs or 0); sg[id]=gross; sb[id]=spent
                                            else
                                                sparseProfit[id]=(sparseProfit[id] or 0)+gross-(r.fee or 0)-(r.cogs or 0)
                                                if type(id)=="number" and id>0 then
                                                    if gross>0 then sparseSales[id]=(sparseSales[id] or 0)+gross end
                                                    if spent>0 then sparseBuys[id]=(sparseBuys[id] or 0)+spent end
                                                end
                                            end
                                        end
                                    else
                                        for id,r in next,items do
                                            local dp=sp[id]
                                            local gross,spent=r.gross or 0,r.spent or 0
                                            totalSoldQty=totalSoldQty+(r.sold or 0)
                                            if dp then
                                                sp[id]=dp+gross-(r.fee or 0)-(r.cogs or 0)-(r.depLost or 0); sg[id]=sg[id]+gross; sb[id]=sb[id]+spent
                                            elseif dp==false then
                                                nUsed=nUsed+1; sids[nUsed]=id
                                                sp[id]=gross-(r.fee or 0)-(r.cogs or 0)-(r.depLost or 0); sg[id]=gross; sb[id]=spent
                                            else
                                                sparseProfit[id]=(sparseProfit[id] or 0)+gross-(r.fee or 0)-(r.cogs or 0)-(r.depLost or 0)
                                                if type(id)=="number" and id>0 then
                                                    if gross>0 then sparseSales[id]=(sparseSales[id] or 0)+gross end
                                                    if spent>0 then sparseBuys[id]=(sparseBuys[id] or 0)+spent end
                                                end
                                            end
                                        end
                                    end
                                else
                                    hasUnsum=true
                                    for id,r in next,items do
                                        local gross,fee,cogs,lost=r.gross or 0,r.fee or 0,r.cogs or 0,r.depLost or 0
                                        local sold,spent=r.sold or 0,r.spent or 0
                                        totalSoldQty=totalSoldQty+sold
                                        if a then
                                            a.soldQty=a.soldQty+sold; a.salesNet=a.salesNet+gross-fee
                                            a.boughtQty=a.boughtQty+(r.bought or 0); a.spent=a.spent+spent
                                            a.expired=a.expired+(r.expired or 0); a.cancelled=a.cancelled+(r.cancelled or 0)
                                        end
                                        local v=gross-fee-cogs-lost
                                        addP=addP+v; addSales=addSales+gross; addBuys=addBuys+spent; addDep=addDep+lost
                                        local dp=sp[id]
                                        if dp then
                                            sp[id]=dp+v; sg[id]=sg[id]+gross; sb[id]=sb[id]+spent
                                        elseif dp==false then
                                            nUsed=nUsed+1; sids[nUsed]=id
                                            sp[id]=v; sg[id]=gross; sb[id]=spent
                                        else
                                            sparseProfit[id]=(sparseProfit[id] or 0)+v
                                            if type(id)=="number" and id>0 then
                                                if gross>0 then sparseSales[id]=(sparseSales[id] or 0)+gross end
                                                if spent>0 then sparseBuys[id]=(sparseBuys[id] or 0)+spent end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    else
                        for ck,items in next,econs do if type(items)=="table" and selectedChar(ck,f) then
                            local a=acts and acts[ck]
                            if sumChars[ck] then
                                if noDepositLoss then for id,r in next,items do
                                    local gross,fee=r.gross or 0,r.fee or 0
                                    local sold,spent=r.sold or 0,r.spent or 0
                                    totalSoldQty=totalSoldQty+sold
                                    if a then
                                        a.soldQty=a.soldQty+sold; a.salesNet=a.salesNet+gross-fee
                                        a.boughtQty=a.boughtQty+(r.bought or 0); a.spent=a.spent+spent
                                        a.expired=a.expired+(r.expired or 0); a.cancelled=a.cancelled+(r.cancelled or 0)
                                    end
                                    local v=gross-fee-(r.cogs or 0)
                                    local dp=sp[id]
                                    if dp then
                                        sp[id]=dp+v; sg[id]=sg[id]+gross; sb[id]=sb[id]+spent
                                    elseif dp==false then
                                        nUsed=nUsed+1; sids[nUsed]=id
                                        sp[id]=v; sg[id]=gross; sb[id]=spent
                                    else
                                        sparseProfit[id]=(sparseProfit[id] or 0)+v
                                        if type(id)=="number" and id>0 then
                                            if gross>0 then sparseSales[id]=(sparseSales[id] or 0)+gross end
                                            if spent>0 then sparseBuys[id]=(sparseBuys[id] or 0)+spent end
                                        end
                                    end
                                end
                                else for id,r in next,items do
                                    local gross,fee=r.gross or 0,r.fee or 0
                                    local sold,spent=r.sold or 0,r.spent or 0
                                    totalSoldQty=totalSoldQty+sold
                                    if a then
                                        a.soldQty=a.soldQty+sold; a.salesNet=a.salesNet+gross-fee
                                        a.boughtQty=a.boughtQty+(r.bought or 0); a.spent=a.spent+spent
                                        a.expired=a.expired+(r.expired or 0); a.cancelled=a.cancelled+(r.cancelled or 0)
                                    end
                                    local v=gross-fee-(r.cogs or 0)-(r.depLost or 0)
                                    local dp=sp[id]
                                    if dp then
                                        sp[id]=dp+v; sg[id]=sg[id]+gross; sb[id]=sb[id]+spent
                                    elseif dp==false then
                                        nUsed=nUsed+1; sids[nUsed]=id
                                        sp[id]=v; sg[id]=gross; sb[id]=spent
                                    else
                                        sparseProfit[id]=(sparseProfit[id] or 0)+v
                                        if type(id)=="number" and id>0 then
                                            if gross>0 then sparseSales[id]=(sparseSales[id] or 0)+gross end
                                            if spent>0 then sparseBuys[id]=(sparseBuys[id] or 0)+spent end
                                        end
                                    end
                                end end
                            else
                                hasUnsum=true
                                for id,r in next,items do
                                    local gross,fee,cogs,lost=r.gross or 0,r.fee or 0,r.cogs or 0,r.depLost or 0
                                    local sold,spent=r.sold or 0,r.spent or 0
                                    totalSoldQty=totalSoldQty+sold
                                    if a then
                                        a.soldQty=a.soldQty+sold; a.salesNet=a.salesNet+gross-fee
                                        a.boughtQty=a.boughtQty+(r.bought or 0); a.spent=a.spent+spent
                                        a.expired=a.expired+(r.expired or 0); a.cancelled=a.cancelled+(r.cancelled or 0)
                                    end
                                    local v=gross-fee-cogs-lost
                                    addP=addP+v; addSales=addSales+gross; addBuys=addBuys+spent; addDep=addDep+lost
                                    local dp=sp[id]
                                    if dp then
                                        sp[id]=dp+v; sg[id]=sg[id]+gross; sb[id]=sb[id]+spent
                                    elseif dp==false then
                                        nUsed=nUsed+1; sids[nUsed]=id
                                        sp[id]=v; sg[id]=gross; sb[id]=spent
                                    else
                                        sparseProfit[id]=(sparseProfit[id] or 0)+v
                                        if type(id)=="number" and id>0 then
                                            if gross>0 then sparseSales[id]=(sparseSales[id] or 0)+gross end
                                            if spent>0 then sparseBuys[id]=(sparseBuys[id] or 0)+spent end
                                        end
                                    end
                                end
                            end
                        end end
                    end
                    if hasUnsum then
                        if day~=archiveDay then daily[day]=(daily[day] or 0)+addP end
                        k.profit=k.profit+addP; k.sales=k.sales+addSales; k.purchases=k.purchases+addBuys; k.depLost=k.depLost+addDep
                    end
                else
                    local p,sales,buys,deposits=0,0,0,0
                    for ck,items in next,econs do if type(items)=="table" and (unrestricted or selectedChar(ck,f)) then
                        local a=acts and acts[ck]
                        for id,r in next,items do
                            local gross,fee,cogs,lost=r.gross or 0,r.fee or 0,r.cogs or 0,r.depLost or 0
                            local sold,spent=r.sold or 0,r.spent or 0
                            totalSoldQty=totalSoldQty+sold
                            if a then
                                a.soldQty=a.soldQty+sold; a.salesNet=a.salesNet+gross-fee
                                a.boughtQty=a.boughtQty+(r.bought or 0); a.spent=a.spent+spent
                                a.expired=a.expired+(r.expired or 0); a.cancelled=a.cancelled+(r.cancelled or 0)
                            end
                            local v=gross-fee-cogs-lost; p=p+v
                            sales=sales+gross; buys=buys+spent; deposits=deposits+lost
                            local dp=sp[id]
                            if dp then
                                sp[id]=dp+v; sg[id]=sg[id]+gross; sb[id]=sb[id]+spent
                            elseif dp==false then
                                nUsed=nUsed+1; sids[nUsed]=id
                                sp[id]=v; sg[id]=gross; sb[id]=spent
                            else
                                sparseProfit[id]=(sparseProfit[id] or 0)+v
                                if type(id)=="number" and id>0 then
                                    if gross>0 then sparseSales[id]=(sparseSales[id] or 0)+gross end
                                    if spent>0 then sparseBuys[id]=(sparseBuys[id] or 0)+spent end
                                end
                            end
                            if (r.estUnits or 0)>0 then
                                if dp~=nil then sest[id]=true else sparseEst[id]=true end
                            end
                        end
                    end end
                    if day~=archiveDay then daily[day]=(daily[day] or 0)+p end
                    k.profit=k.profit+p; k.sales=k.sales+sales; k.purchases=k.purchases+buys; k.depLost=k.depLost+deposits
                end
            elseif acts then
                for ck,items in next,econs do local a=acts[ck]; if a and type(items)=="table" and (unrestrictedChars or selectedChar(ck,f)) then
                    for _,r in next,items do
                        a.soldQty=a.soldQty+(r.sold or 0); a.salesNet=a.salesNet+(r.gross or 0)-(r.fee or 0)
                        a.boughtQty=a.boughtQty+(r.bought or 0); a.spent=a.spent+(r.spent or 0)
                        a.expired=a.expired+(r.expired or 0); a.cancelled=a.cancelled+(r.cancelled or 0)
                    end
                end end
            end
        end
    end
    if next(lootTbl)~=nil then
        local getLootPrice,finishLootPrice=makeLootPricer()
        local okL,errL=pcall(function()
            for day,chars in next,lootTbl do if type(chars)=="table" and (isAllRange or (day>=from and day<=to)) then for char,counters in next,chars do if type(counters)=="table" and charMatches(char,f) then
                local charEcon=Store.DeriveEcon(char)
                for key,count in next,counters do
                    local id=tonumber(type(key)=="string" and key:match("^(%d+)|")) or 0
                    if id>0 then k.lootValue=k.lootValue+count*getLootPrice(charEcon,id) else k.lootValue=k.lootValue+count end
                end
            end end end end
        end)
        finishLootPrice()
        if not okL then error(errL,0) end
    end
    local cutoff=shiftDayKey(todayKey,-364,nowTs)
    local pFrom=(origFrom<cutoff) and origFrom or cutoff
    local pTo=(origTo>todayKey) and origTo or todayKey
    local pAll=portfolio(f,pFrom,pTo,true)
    local fullSeries=pAll.series or {}
    local pSeries=slicePortfolioSeries(fullSeries,origFrom,origTo,pFrom,pTo)
    k.wealthChange=(pAll.latestTotal or 0)-((pSeries[1] and pSeries[1].total) or 0)
    local profitByDay={}
    if not isAllRange and next(daily)~=nil then
        local spanFromTs=parseDayNoon(origFrom,nowTs)
        local spanToTs=parseDayNoon(origTo,nowTs)
        local spanDays=floor((spanToTs-spanFromTs+43200)/86400)+1
        if spanDays>=1 and spanDays<=90 then
            for offset=0,spanDays-1 do
                local dKey=shiftDayKey(origFrom,offset,spanFromTs)
                profitByDay[#profitByDay+1]={day=dKey,label=dKey,value=daily[dKey] or 0}
            end
        else
            for _,day in ipairs(sortedKeys(daily)) do profitByDay[#profitByDay+1]={day=day,label=day,value=daily[day]} end
        end
    else
        for _,day in ipairs(sortedKeys(daily)) do profitByDay[#profitByDay+1]={day=day,label=day,value=daily[day]} end
    end
    local top,nTopItems={},0; local needle=strlower(f.search or "")
    local function considerItem(id,profit,isEst)
        if id==0 or (trackEst and isEst) then return end
        local nm
        if needle~="" then
            nm=Model.ItemName(id)
            if not contains(nm,needle) then return end
        end
        if nTopItems==5 and (profit<top[5].profit or (profit==top[5].profit and id>=top[5].itemID)) then return end
        local t={itemID=id,profit=profit,est=isEst or false,name=nm}
        local i=min(nTopItems+1,5)
        while i>1 and (profit>top[i-1].profit or (profit==top[i-1].profit and id<top[i-1].itemID)) do
            top[i]=top[i-1]; i=i-1
        end
        top[i]=t; nTopItems=min(nTopItems+1,5)
    end
    local topSaleItemID,topSaleItemTotal,topBuyItemID,topBuyItemTotal=nil,0,nil,0
    for i=1,nUsed do
        local id=sids[i]; local profit=sp[id]; local gSum=sg[id]; local bSum=sb[id]; local isEst=sest[id]
        sp[id]=false; sg[id]=0; sb[id]=0; sest[id]=nil
        if gSum>topSaleItemTotal or (gSum==topSaleItemTotal and gSum>0 and (not topSaleItemID or id<topSaleItemID)) then
            topSaleItemTotal=gSum; topSaleItemID=id
        end
        if bSum>topBuyItemTotal or (bSum==topBuyItemTotal and bSum>0 and (not topBuyItemID or id<topBuyItemID)) then
            topBuyItemTotal=bSum; topBuyItemID=id
        end
        considerItem(id,profit,isEst)
    end
    for id,profit in pairs(sparseProfit) do considerItem(id,profit,sparseEst[id]) end
    for id,gSum in pairs(sparseSales) do
        if gSum>topSaleItemTotal or (gSum==topSaleItemTotal and gSum>0 and (not topSaleItemID or id<topSaleItemID)) then
            topSaleItemTotal=gSum; topSaleItemID=id
        end
    end
    for id,bSum in pairs(sparseBuys) do
        if bSum>topBuyItemTotal or (bSum==topBuyItemTotal and bSum>0 and (not topBuyItemID or id<topBuyItemID)) then
            topBuyItemTotal=bSum; topBuyItemID=id
        end
    end
    for i=1,nTopItems do
        local t=top[i]; t.name=t.name or Model.ItemName(t.itemID); t.icon=Model.ItemIcon(t.itemID)
        for _,field in ipairs(Store.ROLL_FIELDS) do t[field]=t[field] or 0 end
    end
    for _,t in ipairs(top) do
        local closed=t.sold+t.expired+t.cancelled; t.n=t.posted
        t.sellThrough=t.posted>=5 and closed>0 and t.sold/closed or nil; t.daysToSell=t.dtUnits>0 and t.dtSum/t.dtUnits/86400 or nil
        t.relists=t.relisted; t.reprices=t.repriced
    end
    local topSingleSale,topSingleBuy=collectOverviewTopSingles(d,dayStatsTbl,from,to,isAllRange,unrestricted,f,todayKey,archiveDay)
    local topSaleItem=topSaleItemID and {itemID=topSaleItemID,name=Model.ItemName(topSaleItemID),icon=Model.ItemIcon(topSaleItemID),total=topSaleItemTotal} or nil
    local topBuyItem=topBuyItemID and {itemID=topBuyItemID,name=Model.ItemName(topBuyItemID),icon=Model.ItemIcon(topBuyItemID),total=topBuyItemTotal} or nil
    if f.period=="all" then
        local effFrom=minRollDay
        if hasArchiveData then
            for aDay in pairs(tbl(d.archivedDays)) do
                if type(aDay)=="string" and aDay:match("^%d%d%d%d%-%d%d%-%d%d$") and aDay~=archiveDay then
                    if not effFrom or aDay<effFrom then effFrom=aDay end
                end
            end
            local firstLive=type(d.stats)=="table" and type(d.stats.firstLive)=="table" and d.stats.firstLive or nil
            if firstLive then
                for cKey,ts in pairs(firstLive) do
                    if unrestricted or selectedChar(cKey,f) then
                        local nTs=finiteNum(ts)
                        if nTs and nTs>0 then
                            local flDay=Store.DayKey(nTs)
                            if type(flDay)=="string" and flDay~=archiveDay then
                                if not effFrom or flDay<effFrom then effFrom=flDay end
                            end
                        end
                    end
                end
            end
        end
        from=effFrom or todayKey
        to=todayKey
    end
    local toTs=parseDayNoon(to,nowTs)
    local fromTs=parseDayNoon(from,nowTs)
    local daysInPeriod=max(1,floor((toTs-fromTs+43200)/86400)+1)
    local function snapshotGoldDelta(char,day)
        local snaps=snapsTbl and type(snapsTbl[char])=="table" and snapsTbl[char] or nil
        local current=snaps and type(snaps[day])=="table" and snaps[day] or nil
        if not current or current.gold==nil then return nil end
        local previousDay=shiftDayKey(day,-1)
        local previous=type(snaps[previousDay])=="table" and snaps[previousDay] or nil
        if not previous or previous.gold==nil then return nil end
        return (tonumber(current.gold) or 0)-(tonumber(previous.gold) or 0)
    end
    for day,dayActivity in next,activityByDay do
        local chars=dayStatsTbl[day]
        local statsDay=activityStats[day]
        for char,a in next,dayActivity do
            local ds=(statsDay and statsDay[char]) or (type(chars)=="table" and chars[char] or nil)
            a.netGold=type(ds)=="table" and tonumber(ds.goldDelta) or snapshotGoldDelta(char,day)
        end
    end
    k.daysInPeriod=daysInPeriod; k.avgDailyProfit=k.profit/daysInPeriod; k.avgDailySales=k.sales/daysInPeriod; k.avgDailyPurchases=k.purchases/daysInPeriod
    k.totalSoldQty=totalSoldQty; k.avgDailySalesQty=totalSoldQty/daysInPeriod
    k.prevProfit=prevProfit; k.prevSales=prevSales; k.prevPurchases=prevPurchases
    k.profitDeltaPct=prevProfit~=0 and (k.profit-prevProfit)/abs(prevProfit)*100 or nil
    k.salesDeltaPct=prevSales~=0 and (k.sales-prevSales)/abs(prevSales)*100 or nil
    k.purchasesDeltaPct=prevPurchases~=0 and (k.purchases-prevPurchases)/abs(prevPurchases)*100 or nil
    local high,low,prevW,lastW=nil,nil,nil,nil
    for i=1,#fullSeries do
        local w=fullSeries[i]
        if w.day<=todayKey then
            prevW=lastW; lastW=w
            if w.day>=cutoff then
                local v=w.total or 0
                high=max(high or v,v); low=min(low or v,v)
            end
        end
    end
    k.high52w=high or 0; k.low52w=low or 0
    k.dailyChange=(prevW and lastW) and ((lastW.total or 0)-(prevW.total or 0)) or 0
    local acts={}; local activeDays=sortedKeys(activityByDay)
    for _,day in ipairs(activeDays) do for char,a in pairs(activityByDay[day]) do if selectedChar(char,f) then
        acts[#acts+1]={day=day,char=char,charShort=Model.CharShort(char),soldQty=a.soldQty or 0,salesNet=a.salesNet or 0,boughtQty=a.boughtQty or 0,spent=a.spent or 0,expired=a.expired or 0,cancelled=a.cancelled or 0,netGold=a.netGold}
    end end end
    tsort(acts,function(a,b) if a.day==b.day then return a.char<b.char end return a.day>b.day end); k.activityFeed=acts
    local yestKey=shiftDayKey(todayKey,-1,nowTs)
    local rawIntradayPts=collectIntradayPoints(d.intradaySnaps,{yestKey,todayKey},nowTs-86400)
    local intradayWealth=buildIntradaySeries(rawIntradayPts,f)
    return {kpis=k,profitByDay=profitByDay,wealth=pSeries,top=top,activityFeed=acts,topSingleSale=topSingleSale,topSingleBuy=topSingleBuy,
        topSaleItem=topSaleItem,topBuyItem=topBuyItem,intradayWealth=#intradayWealth>0 and intradayWealth or nil}
end
local function dayEnd(day)
    if type(day)~="string" then return 0 end
    local y,m,d=day:match("^(%d+)%-(%d+)%-(%d+)$")
    if not y then return 0 end
    local tf=(os and os.time) or _G.time
    if not tf then return 0 end
    local ok,ts=pcall(tf,{year=tonumber(y),month=tonumber(m),day=tonumber(d),hour=23,min=59,sec=59})
    return (ok and finiteNum(ts)) or 0
end
local function ledger(f,from,to)
    local rows={}; local totalMatched=0; local needle=strlower(f.search or ""); local keys={}
    for day in pairs(tbl(db().days)) do if day>=from and day<=to then keys[day]=true end end
    if not f.type or f.type=="all" or f.type=="loot" then for day in pairs(tbl(db().loot)) do if day>=from and day<=to then keys[day]=true end end end
    local days=sortedKeys(keys)
    local function matches(r)
        local typeOK=Store.MatchesTypeGroup(r.type,f.type) or ((f.type=="trade" or f.ledgerPreset=="trade") and r.type=="MONEY_TRANSFER" and r.where=="Trade")
        return charMatches(r.char,f) and typeOK and (not f.zone or f.zone=="all" or r.where==f.zone or r.zone==f.zone)
            and (needle=="" or contains(Model.ItemName(r.itemID),needle) or contains(r.where,needle) or contains(r.type,needle) or contains(r.char,needle))
    end
    local getLootPrice,finishLootPrice=makeLootPricer()
    local okL,errL=pcall(function()
    for i=#days,1,-1 do
        local day=days[i]; local chunk={}
        Store.IterDays(day,day,function(_,rs) for _,r in ipairs(rs) do if matches(r) then chunk[#chunk+1]=r end end end,{desc=true})
        if not f.type or f.type=="all" or f.type=="loot" then
            for char,counters in pairs(tbl(tbl(db().loot)[day])) do if type(counters)=="table" and charMatches(char,f) then
                local charEcon=Store.DeriveEcon(char)
                for key,count in pairs(counters) do
                    local id,src,zone=key:match("^(%d+)|([^|]+)|(.*)$"); id=tonumber(id)
                    if id then local money=src=="Money"; local price=money and count or getLootPrice(charEcon,id)
                        local r={time=dayEnd(day),char=char,econ=charEcon,type=money and "MONEY_LOOT" or src=="Mob" and "LOOT" or "GATHER",where=zone.." ("..src..")",zone=zone,itemID=id,qty=money and 1 or count,unit=price,total=money and count or 0,extra={source=src}}
                        if matches(r) then chunk[#chunk+1]=r end
                    end
                end
            end end
        end
        totalMatched=totalMatched+#chunk
        if #rows<500 and #chunk>0 then
            tsort(chunk,function(a,b) return a.time>b.time end)
            for _,r in ipairs(chunk) do
                if #rows>=500 then break end
                local copy={}; for key,value in pairs(r) do copy[key]=value end
                copy.typeLabel=Model.TYPE_LABELS[r.type] or r.type
                copy.charShort=Model.CharShort(r.char)
                copy.itemName=r.itemID>0 and Model.ItemName(r.itemID) or ""; copy.name=copy.itemName
                if r.itemID>0 then copy.icon=Model.ItemIcon(r.itemID) end
                rows[#rows+1]=copy
            end
        end
    end
    end)
    finishLootPrice()
    if not okL then error(errL,0) end
    return {rows=rows,totalMatched=totalMatched}
end
local function pending(f)
    local count,refund=0,0; local perChar={}; local idx=Model.GetIndexes(); local h=H()
    for char,tiers in pairs(tbl(db().pouches)) do if type(tiers)=="table" and charMatches(char,f) then
        local c,v=0,0
        for _,pool in pairs(tiers) do if type(pool)=="table" then for _,p in ipairs(pool) do
            if type(p)=="table" then
                local w=idx.WRIT_BY_ITEM[p.writItemID]; local value=h and h.GetWritPouchInfo and h.GetWritPouchInfo(w) or 0
                c=c+1; v=v+(tonumber(value) or 0)
            end
        end end end
        perChar[char]={count=c,refund=v}; count=count+c; refund=refund+v
    end end
    return count,refund,perChar
end
local function averages(f,from,to)
    local cost,cash,pouch,rep,favorCost,favor=0,0,0,0,0,0; local tiers,daily={},{}
    local totalWrits,totalCrates=0,0
    local nowTs=nowSec(); local trendEnd=Store.DayKey(nowTs); local trendStart=shiftDayKey(trendEnd,-29,nowTs)
    for day,chars in pairs(tbl(db().dayStats)) do
        local inPeriod=day>=from and day<=to; local inTrend=day>=trendStart and day<=trendEnd
        if (inPeriod or inTrend) and type(chars)=="table" then for char,d in pairs(chars) do if type(d)=="table" and charMatches(char,f) then
            local net=(d.writCost or 0)-(d.writQuestCash or 0)-(d.pouchCash or 0); local fn=(d.crateCost or 0)-(d.crateCash or 0)
            if inPeriod then
                cost=cost+(d.writCost or 0); cash=cash+(d.writQuestCash or 0); pouch=pouch+(d.pouchCash or 0); rep=rep+(d.writRep or 0); favorCost=favorCost+fn; favor=favor+(d.favorGained or 0)
                totalWrits=totalWrits+(d.writsDone or 0); totalCrates=totalCrates+(d.cratesDone or 0)
                for tier,td in pairs(tbl(d.tiers)) do
                    if type(td)=="table" then
                        local t=tiers[tier] or {cost=0,rep=0,gross=0,refunds=0,writs=0}; tiers[tier]=t
                        t.cost=t.cost+(tonumber(td.cost) or 0)-(tonumber(td.cash) or 0)-(tonumber(td.refund) or 0); t.rep=t.rep+(tonumber(td.rep) or 0)
                        t.gross=t.gross+(tonumber(td.cost) or 0); t.refunds=t.refunds+(tonumber(td.cash) or 0)+(tonumber(td.refund) or 0); t.writs=t.writs+(tonumber(td.writs) or 0)
                    end
                end
            end
            if inTrend then local t=daily[day] or {net=0,rep=0,favorCost=0,favor=0}; daily[day]=t; t.net=t.net+net; t.rep=t.rep+(d.writRep or 0); t.favorCost=t.favorCost+fn; t.favor=t.favor+(d.favorGained or 0) end
        end end end
    end
    local perTier={}; for order,tier in ipairs({"Apprentice","Journeyman","Expert","Artisan"}) do
        local t=tiers[tier]; perTier[tier]=t and t.rep>0 and t.cost/t.rep or nil
        perTier[#perTier+1]={tier=tier,tierOrder=order,writs=t and t.writs or 0,rep=t and t.rep or 0,grossCost=t and t.gross or 0,refunds=t and t.refunds or 0,netCost=t and t.cost or 0,perRep=perTier[tier]}
    end
    local trend={}
    if next(daily)~=nil then
        for offset=-29,0 do
            local day=shiftDayKey(trendEnd,offset,nowTs)
            local d=daily[day]
            trend[#trend+1]={
                day=day,label=day,
                perRep=(d and d.rep>0) and (d.net/d.rep) or nil,
                favorPrice=(d and d.favor>0) and max(0,d.favorCost/d.favor) or nil,
            }
        end
    end
    local pc,pv=pending(f)
    return {perRep=rep>0 and (cost-cash-pouch)/rep or nil,perRepByTier=perTier,favorPrice=favor>0 and max(0,favorCost/favor) or 0,trend=trend,pendingPouches=pc,pendingRefundEst=pv,pendingRefund=pv,grossCost=cost,questCash=cash,pouchRefund=pouch,netCost=cost-cash-pouch,repGained=rep,totalFavor=favor,totalFavorNetCost=favorCost,totalWrits=totalWrits,totalCrates=totalCrates}
end
local INVEST_PUSH_TYPES={WRIT_TURNIN=true,POUCH_MONEY=true,STANDING=true}
local INVEST_BUY_TYPES={AH_BUY=true,VENDOR_BUY=true,FAVOR_SPEND=true}
local INVEST_SELL_TYPES={AH_SELL=true,VENDOR_SELL=true,COD_SELL=true,TRADE_SELL=true}
local function investments(f,from,to)
    local idx=Model.GetIndexes(); local pushes,recipes,active={},{},{}; local allRows={}
    local function isRecipeScroll(itemID)
        if not itemID or itemID<=0 then return false,nil end
        local rec=idx.RECIPE_BY_SCROLL[itemID]
        if rec then return true,rec end
        if _G.GetItemInfoInstant then
            local okI,_,_,_,_,_,classID=pcall(_G.GetItemInfoInstant,itemID)
            if okI and finiteNum(classID)==9 then return true,nil end
        end
        return false,nil
    end
    -- Standing boundaries require history before the selected window as well.
    Store.IterDays("0000-00-00",to,function(day,rows)
        for _,r in ipairs(rows) do
            checkpoint()
            local typ=r.type
            if charMatches(r.char,f) then
                if INVEST_PUSH_TYPES[typ] then
                    allRows[#allRows+1]=r
                elseif (INVEST_BUY_TYPES[typ] or INVEST_SELL_TYPES[typ]) and (day>=from or Store.DayKey(r.time)>=from) then
                    if isRecipeScroll(r.itemID) then
                        allRows[#allRows+1]=r
                    end
                end
            end
        end
    end)
    sortRows(allRows,function(a,b) return a.time<b.time end)
    local function newPush(char,at,fromStanding) return {char=char,charShort=Model.CharShort(char),name="Active Push",label="Active Push",startTime=at,startedAt=at,fromStanding=fromStanding,toStanding="Active Push",active=true,writsDone=0,grossCost=0,questCash=0,pouchRefund=0,repGained=0,pendingPouches=0,pendingRefund=0} end
    local function finish(p)
        p.netCost=p.grossCost-p.questCash-p.pouchRefund; p.costPerRep=p.repGained>0 and p.netCost/p.repGained or nil
        if (p.writsDone>0 or p.pouchRefund>0) and Store.DayKey(p.endTime or nowSec())>=from then pushes[#pushes+1]=p end
    end
    local rawRecipes={}
    local pendingScrollBuys={}
    for _,r in ipairs(allRows) do
        checkpoint()
        local e=r.extra or {}; local p=active[r.char]
        if INVEST_PUSH_TYPES[r.type] then
            if not p then p=newPush(r.char,r.time); active[r.char]=p end
            if r.type=="WRIT_TURNIN" then
                local w=idx.WRIT_BY_ITEM[r.itemID]; p.writsDone=p.writsDone+(r.qty or 1); p.grossCost=p.grossCost+(r.cogs or 0); p.questCash=p.questCash+r.total; p.repGained=p.repGained+(tonumber(e.rep) or (w and w.rep) or 0)
            elseif r.type=="POUCH_MONEY" then p.pouchRefund=p.pouchRefund+r.total
            else
                p.endTime=r.time; p.name=e.name or r.where; p.label=p.name; p.from=e.from; p.to=e.to
                p.active=false; p.fromStanding=p.fromStanding or e.from; p.toStanding=e.name or e.to; finish(p)
                active[r.char]=newPush(r.char,r.time,e.name or e.to)
            end
        elseif INVEST_BUY_TYPES[r.type] and Store.DayKey(r.time)>=from then
            local isRecipe,rec=isRecipeScroll(r.itemID)
            if isRecipe then
                local output=rec and (rec.outputItemID or rec.itemID); local rEcon=r.econ or Store.DeriveEcon(r.char)
                local pDay=Store.DayKey(r.time)
                local qtyBought=max(1,tonumber(r.qty) or 1)
                local investment={char=r.char,charShort=Model.CharShort(r.char),itemID=r.itemID,name=Model.ItemName(r.itemID),time=r.time,purchaseDay=pDay,investCost=max(0,-r.total)+(tonumber(e.favorCopperValue) or 0),outputItemID=output,realizedProfit=0,unitsSold=0,source=r.type,_rEcon=rEcon,_origQty=qtyBought,_remQty=qtyBought}
                investment.favorSpent=r.type=="FAVOR_SPEND" and (tonumber(e.favor) or 0) or 0
                investment.copperSpent=max(0,-r.total)
                rawRecipes[#rawRecipes+1]=investment
                local sKey=rEcon..":"..tostring(r.itemID)
                local bucket=pendingScrollBuys[sKey]
                if not bucket then bucket={}; pendingScrollBuys[sKey]=bucket end
                bucket[#bucket+1]=investment
            end
        elseif INVEST_SELL_TYPES[r.type] then
            local rEcon=r.econ or Store.DeriveEcon(r.char)
            local bucket=pendingScrollBuys[rEcon..":"..tostring(r.itemID)]
            if bucket then
                local sellRem=max(1,tonumber(r.qty) or 1)
                for _,buyInv in ipairs(bucket) do
                    if sellRem<=0 then break end
                    if buyInv._remQty>0 and (r.time or 0)>=(buyInv.time or 0) then
                        local take=min(buyInv._remQty,sellRem)
                        buyInv._remQty=buyInv._remQty-take
                        sellRem=sellRem-take
                    end
                end
            end
        end
    end
    local neededOutputs={}
    local minPurchaseDay
    local purchaseDays={}
    for _,inv in ipairs(rawRecipes) do
        if (inv._remQty or 0)>0 then
            if inv._remQty<inv._origQty then
                local keepFrac=inv._remQty/inv._origQty
                inv.investCost=floor(inv.investCost*keepFrac+0.5)
                inv.copperSpent=floor(inv.copperSpent*keepFrac+0.5)
                inv.favorSpent=floor(inv.favorSpent*keepFrac+0.5)
            end
            if inv.outputItemID then
                neededOutputs[inv.outputItemID]=true
                purchaseDays[inv.purchaseDay]=true
                if not minPurchaseDay or inv.purchaseDay<minPurchaseDay then minPurchaseDay=inv.purchaseDay end
            end
            recipes[#recipes+1]=inv
        end
    end
    if minPurchaseDay and next(neededOutputs)~=nil then
        local outRollIndex={}
        local function addRollEntry(outID,key,day,profit,sold)
            local byKey=outRollIndex[outID]; if not byKey then byKey={}; outRollIndex[outID]=byKey end
            local byDay=byKey[key]; if not byDay then byDay={}; byKey[key]=byDay end
            local rec=byDay[day]
            if not rec then byDay[day]={profit=profit,sold=sold}
            else rec.profit=rec.profit+profit; rec.sold=rec.sold+sold end
        end
        for day,econs in pairs(tbl(db().roll)) do
            if type(econs)=="table" and day>=minPurchaseDay and day<=to then
                for ck,rolls in pairs(econs) do
                    if type(rolls)=="table" and rollKeyMatches(ck,f) then
                        local ckEcon=Store.DeriveEcon(ck)
                        for id,rr in pairs(rolls) do
                            if neededOutputs[id] and type(rr)=="table" then
                                checkpoint()
                                local prof=(rr.gross or 0)-(rr.fee or 0)-(rr.cogs or 0)-(rr.depLost or 0)
                                local sold=rr.sold or 0
                                addRollEntry(id,ck,day,prof,sold)
                                if ckEcon~=ck then addRollEntry(id,ckEcon,day,prof,sold) end
                            end
                        end
                    end
                end
            end
        end
        local purchaseDaySales={}
        for pDay in pairs(purchaseDays) do
            Store.IterDays(pDay,pDay,function(_,rows)
                for _,r in ipairs(rows) do
                    if INVEST_SELL_TYPES[r.type] and neededOutputs[r.itemID] and charMatches(r.char,f) then
                        local rEcon=r.econ or Store.DeriveEcon(r.char)
                        local sKey=rEcon..":"..tostring(r.itemID)..":"..pDay
                        local list=purchaseDaySales[sKey]
                        if not list then list={}; purchaseDaySales[sKey]=list end
                        local extra=r.extra or {}
                        local saleNet=saleNetRevenue(r,extra)
                        local rowProf=saleNet-(tonumber(r.cogs) or 0)-(tonumber(r.depLost) or 0)
                        list[#list+1]={time=tonumber(r.time) or 0,profit=rowProf,sold=tonumber(r.qty) or 0}
                    end
                end
            end)
        end
        local claimedDay={}
        for _,investment in ipairs(recipes) do
            local outID=investment.outputItemID
            local rEcon=investment._rEcon
            local byDay=outID and outRollIndex[outID] and outRollIndex[outID][rEcon]
            if byDay then
                local pDay=investment.purchaseDay
                local pTime=tonumber(investment.time) or 0
                for day,rec in pairs(byDay) do
                    if day>=pDay then
                        local cKey=rEcon..":"..tostring(outID)..":"..day
                        if not claimedDay[cKey] then
                            claimedDay[cKey]=true
                            local addProf,addSold=rec.profit,rec.sold
                            if day==pDay then
                                local sList=purchaseDaySales[rEcon..":"..tostring(outID)..":"..pDay]
                                if sList then
                                    local preProf,preSold=0,0
                                    for _,sr in ipairs(sList) do
                                        if sr.time<pTime then
                                            preProf=preProf+sr.profit
                                            preSold=preSold+sr.sold
                                        end
                                    end
                                    if preSold>0 then
                                        addProf=addProf-preProf
                                        addSold=max(0,addSold-preSold)
                                    end
                                end
                            end
                            investment.realizedProfit=investment.realizedProfit+addProf
                            investment.unitsSold=investment.unitsSold+addSold
                        end
                    end
                end
            end
        end
    end
    for _,investment in ipairs(recipes) do
        local output=investment.outputItemID
        investment._rEcon=nil; investment._origQty=nil; investment._remQty=nil
        investment.netPayback=investment.realizedProfit-investment.investCost; investment.isPaidBack=investment.netPayback>=0
        investment.recipeName=investment.name; investment.outputName=output and Model.ItemName(output) or "Unknown"
        investment.paidBackPct=investment.investCost>0 and investment.realizedProfit/investment.investCost or (investment.isPaidBack and 1 or 0)
    end
    local _,_,pc=pending(f)
    for char,p in pairs(active) do local pendingChar=pc[char]; if pendingChar then p.pendingPouches=pendingChar.count; p.pendingRefund=pendingChar.refund end; finish(p) end
    sortRows(pushes,function(a,b) return (a.endTime or nowSec())>(b.endTime or nowSec()) end)
    sortRows(recipes,function(a,b) return a.time>b.time end)
    return {pushes=pushes,recipes=recipes}
end
local cache,cacheOrder={},{}; local ledgerCache,ledgerCacheOrder={},{}
local itemDetailCache,itemDetailCacheOrder={},{}
local pendingServicesCache=nil
function Model.Invalidate(kind)
    if kind=="snapshot" or kind=="writs" then
        for sig,value in pairs(cache) do if value._view~="items" then cache[sig]=nil end end
        local kept={}
        for i=1,#cacheOrder do
            local sig=cacheOrder[i]
            if cache[sig]~=nil then kept[#kept+1]=sig end
        end
        cacheOrder=kept
        return
    end
    Model.generation=Model.generation+1
    cache={}; cacheOrder={}; ledgerCache={}; ledgerCacheOrder={}; itemDetailCache={}; itemDetailCacheOrder={}; pendingServicesCache=nil
    dayTopSingleCache={}; dayTopSingleCount=0
end
local function filterSetKey(value)
    if type(value)~="table" then return tostring(value or "") end
    local keys={}; for k,v in pairs(value) do if type(k)=="number" then keys[#keys+1]=tostring(type(v)=="boolean" and k or v) elseif v then keys[#keys+1]=tostring(k) end end; tsort(keys); return tconcat(keys,",")
end
local function putLedgerCache(key,entry)
    if not ledgerCache[key] then
        ledgerCacheOrder[#ledgerCacheOrder+1]=key
        if #ledgerCacheOrder>4 then
            local evict=table.remove(ledgerCacheOrder,1)
            ledgerCache[evict]=nil
        end
    end
    ledgerCache[key]=entry
    return entry
end
local function computeSig(view,filters)
    local h=H()
    local mmdb=type(_G.MerchantMasterDB)=="table" and _G.MerchantMasterDB or nil
    local priceSrc=mmdb and tostring(mmdb.priceSource or "auto") or "auto"
    local bgMode=mmdb and tostring(mmdb.backgroundPriceMode or "local") or "local"
    -- These views value synthetic/held items at current price; historical item ledgers do not.
    local marketView=view=="overview" or view=="ledger" or view=="portfolio" or view=="portfolio_series"
    local priceRev=marketView and h and tostring((h.GetPriceDataRevision and h.GetPriceDataRevision()) or h.priceCacheEpoch or 0) or "0"
    return tconcat({view=="items" and (Store.accountingVersion or Store.version) or Store.version,view,filters.char or "all",filters.type or "all",filters.zone or "all",filters.period or "30d",filters.search or "",tostring(filters.knownCostOnly~=false),priceRev,marketView and (priceSrc..":"..bgMode) or ""},"|")
        .."|"..Store.DayKey().."|"..tostring(filters.mode or filters.itemMode or "").."|"..tostring(filters.rankSeparate)
        .."|"..filterSetKey(filters.source or filters.sources).."|"..filterSetKey(filters.types).."|"..tostring(filters.groupBy).."|"..tostring(filters.minRarity).."|"..filterSetKey(filters.rarities)
        .."|"..tostring(filters.prof or filters.group).."|"..tostring(filters.econ).."|"..tostring(filters.faction).."|"..filterSetKey(filters.chars)
        .."|"..tostring(ns.Inventory and ns.Inventory.version or 0)
        .."|"..tostring(filters.offset).."|"..tostring(filters.limit).."|"..tostring(filters.coalesce)
end
function Model.Compute(view,filters)
    filters=filters or {}; view=view or "overview"
    local sig=computeSig(view,filters)
    if cache[sig] then return cache[sig] end
    if view=="items" and (filters.search or "")~="" then
        local baseFilters={}; for k,v in pairs(filters) do baseFilters[k]=v end; baseFilters.search=""
        local base=Model.Compute("items",baseFilters)
        local needle=strlower(filters.search or "")
        local filtered,totals={}, {qtySold=0,qtyBought=0,gross=0,spent=0,fee=0,cogs=0,depLost=0,profit=0}
        local byItemID={}
        for _,row in ipairs(base.rows or {}) do
            checkpoint()
            local found=contains(row.name,needle)
            if not found and row._searchBuyers then
                for i=1,#row._searchBuyers do if strfind(row._searchBuyers[i],needle,1,true) then found=true; break end end
            end
            if not found and row._searchSellers then
                for i=1,#row._searchSellers do if strfind(row._searchSellers[i],needle,1,true) then found=true; break end end
            end
            if found then
                filtered[#filtered+1]=row
                local id=tonumber(row.itemID)
                if id and not byItemID[id] then byItemID[id]=row end
                totals.qtySold=totals.qtySold+(row.sold or 0); totals.qtyBought=totals.qtyBought+(row.bought or 0)
                for _,k in ipairs({"gross","spent","fee","cogs","depLost","profit"}) do totals[k]=totals[k]+(row[k] or 0) end
            end
        end
        local value={rows=filtered,totals=totals,byItemID=byItemID,_view="items"}
        if cache[sig]==nil then cacheOrder[#cacheOrder+1]=sig end
        cache[sig]=value
        while #cacheOrder>32 do
            local evict=table.remove(cacheOrder,1)
            if evict~=sig then cache[evict]=nil end
        end
        return value
    end
    local from,to=Model.PeriodBounds(filters.period); local value
    if view=="items" then value=itemRows(filters,from,to)
    elseif view=="overview" then value=overview(filters,from,to)
    elseif view=="ledger" then value=ledger(filters,from,to)
    elseif view=="portfolio" then value=portfolio(filters,from,to)
    elseif view=="invest" then value=investments(filters,from,to)
    elseif view=="writs" or view=="averages" then value=averages(filters,from,to)
    else value={rows={}} end
    value._view=view
    if view=="items" then
        value.byItemID={}
        for _,row in ipairs(value.rows or {}) do checkpoint(); local id=tonumber(row.itemID); if id and not value.byItemID[id] then value.byItemID[id]=row end end
    end
    if cache[sig]==nil then cacheOrder[#cacheOrder+1]=sig end
    cache[sig]=value
    while #cacheOrder>32 do
        local evict=table.remove(cacheOrder,1)
        if evict~=sig then cache[evict]=nil end
    end
    return value
end

function Model.PortfolioSeries(filters)
    filters=filters or {}
    local fromDay,toDay
    if type(filters.from)=="string" and filters.from~="" and type(filters.to)=="string" and filters.to~="" then
        fromDay,toDay=filters.from,filters.to
    else
        fromDay,toDay=Model.PeriodBounds(filters.period or "all")
    end
    local skipIntraday=(filters.skipIntraday==true)
    local nowTs=tonumber(filters.now) or nowSec()
    local nowSig=skipIntraday and "" or (filters.now~=nil and tostring(filters.now) or tostring(floor(nowTs/60)))
    local sig=computeSig("portfolio_series",filters).."|"..tostring(fromDay).."|"..tostring(toDay).."|"..(skipIntraday and "1" or "0").."|"..nowSig
    if cache[sig] then return cache[sig] end
    local p=portfolio(filters,fromDay,toDay,true) or {}
    local intradayList={}
    if not skipIntraday then
        local d=db()
        local snapsTbl=type(d)=="table" and type(d.intradaySnaps)=="table" and d.intradaySnaps or nil
        if snapsTbl then
            local todayKey=Store.DayKey(nowTs)
            local yestKey=shiftDayKey(todayKey,-1,nowTs)
            local rawIntradayPts=collectIntradayPoints(snapsTbl,{yestKey,todayKey},nowTs-86400)
            intradayList=buildIntradaySeries(rawIntradayPts,filters)
        end
    end
    local value={
        _view="portfolio_series",
        series=p.series or {},
        intraday=intradayList,
        latestTotal=p.latestTotal or 0,
        latestGold=p.latestGold or 0,
        latestItems=p.latestItems or 0,
        latestListed=p.latestListed or 0,
        latestListedAsk=p.latestListedAsk or 0,
    }
    if cache[sig]==nil then cacheOrder[#cacheOrder+1]=sig end
    cache[sig]=value
    while #cacheOrder>32 do
        local evict=table.remove(cacheOrder,1)
        if evict~=sig then cache[evict]=nil end
    end
    return value
end

local function ledgerCacheKey(filters)
    local h=H()
    local priceRev=tostring((h and h.GetPriceDataRevision and h.GetPriceDataRevision()) or (h and h.priceCacheEpoch) or 0)
    return tconcat({tostring(Store.accountingVersion or Store.version),tostring(Store.DayKey()),priceRev,tostring(filters.char),tostring(filters.econ),tostring(filters.faction),filterSetKey(filters.chars),tostring(filters.period),tostring(filters.type),tostring(filters.ledgerPreset),tostring(filters.zone),tostring(filters.search),filterSetKey(filters.sources or filters.source),filterSetKey(filters.types),tostring(filters.minRarity),filterSetKey(filters.rarities),tostring(filters.prof or filters.group),tostring(filters.coalesce)},"|")
end
local function hydrateLedgerRow(r)
    local extra={}
    if type(r.extra)=="table" then for ek,ev in pairs(r.extra) do extra[ek]=ev end end
    local cp=extra.buyer or extra.seller or extra.counterparty or ""
    local c={}; for k,v in pairs(r) do c[k]=v end
    c.extra=extra; c.typeLabel=Model.TYPE_LABELS[r.type] or r.type; c.counterparty=cp; c.charShort=Model.CharShort(r.char)
    c.itemName=(tonumber(r.itemID) or 0)>0 and Model.ItemName(r.itemID) or ""; c.name=c.itemName
    c.icon=(tonumber(r.itemID) or 0)>0 and Model.ItemIcon(r.itemID) or nil; c.eid=extra.eid or r.eid; c.stackSize=extra.stackSize or r.qty; c.auctionsCount=extra.auctionsCount
    if r.type=="DISENCHANT_BROKEN" or r.type=="DISENCHANT_RECEIVE" then
        c.profit=0
    elseif r.type=="MAIL_ITEM" then
        if type(extra.serviceGroup)=="string" and extra.serviceGroup~="" and extra.serviceRole=="output_out" and (tonumber(r.cogs) or 0)>0 then
            c.profit=-(tonumber(r.cogs) or 0)
        else
            c.profit=0
        end
    elseif r.type=="MONEY_TRANSFER" and type(extra.serviceGroup)=="string" and extra.serviceGroup~="" and extra.serviceRole=="fee" then
        c.profit=tonumber(r.total) or 0
    elseif r.type=="CRAFT" and type(extra.serviceGroup)=="string" and extra.serviceGroup~="" and extra.serviceRole=="craft" then
        c.profit=(extra.serviceExpensed==true) and -(tonumber(r.cogs) or 0) or 0
    elseif c.profit==nil and (r.type=="AH_SELL" or r.type=="VENDOR_SELL" or r.type=="COD_SELL" or r.type=="TRADE_SELL") then
        c.profit=saleNetRevenue(r,extra)-(tonumber(r.cogs) or 0)-(tonumber(r.depLost) or 0)
    elseif c.profit==nil and (r.type=="AH_EXPIRE" or r.type=="AH_CANCEL") then
        c.profit=-(tonumber(extra.depLost) or tonumber(r.depLost) or 0)
    end
    return c
end
local function ledgerRows(filters)
    local key=ledgerCacheKey(filters)
    local cached=ledgerCache[key]; if cached then return cached.rows,cached end
    local from,to=Model.PeriodBounds(filters.period); local rows={}; local needle=strlower(filters.search or "")
    local hasProfFilter=tostring(filters.prof or filters.group or "")
    local profNeedle=(hasProfFilter~="" and hasProfFilter~="all") and strlower(hasProfFilter) or nil
    local isServicesPreset=(filters.ledgerPreset=="services" or filters.type=="services")
    local function add(r)
        local extra=r.extra or {}; local cp=extra.buyer or extra.seller or extra.counterparty or ""
        local sourceOK=selectedSource(r,filters)
        local isTradeGold=(filters.type=="trade" or filters.ledgerPreset=="trade") and r.type=="MONEY_TRANSFER" and r.where=="Trade"
        local hasServiceGroup=(type(extra.serviceGroup)=="string" and extra.serviceGroup~="")
        local typeGroupOK,typeOK
        if isServicesPreset then
            typeGroupOK=hasServiceGroup
            typeOK=hasServiceGroup
        else
            typeGroupOK=Store.MatchesTypeGroup(r.type,filters.type) or isTradeGold
            typeOK=not filters.types or filters.types[r.type]==true or isTradeGold
        end
        local match=selectedChar(r.char,filters) and (not filters.econ or (r.econ or Store.DeriveEcon(r.char))==filters.econ)
            and typeGroupOK and (not filters.zone or filters.zone=="all" or r.zone==filters.zone or r.where==filters.zone)
            and typeOK and sourceOK
        if match and needle~="" then
            match=contains(Model.ItemName(r.itemID),needle) or contains(r.where,needle) or contains(r.type,needle) or contains(Model.TYPE_LABELS[r.type] or "",needle) or contains(r.char,needle) or contains(cp,needle) or contains(type(extra.deOrigin)=="table" and extra.deOrigin.srcName or "",needle) or contains(extra.serviceGroup or "",needle) or contains(extra.serviceRole or "",needle) or contains(extra.mailSubject or "",needle) or contains(extra.serviceSpell or "",needle)
        end
        if match and profNeedle then
            if not professionMatches(r.itemID,profNeedle) then match=false end
        end
        if match and (filters.minRarity or filters.rarities) then
            local quality=safeItemQuality(r.itemID)
            if filters.minRarity and (quality or -1)<tonumber(filters.minRarity) then match=false end
            if filters.rarities and not filters.rarities[quality or 0] then match=false end
        end
        if match then rows[#rows+1]=r end
    end
    Store.IterDays(from,to,function(_,list) for _,r in ipairs(list) do add(r) end end,{desc=true})
    if not isServicesPreset and (not filters.type or filters.type=="all" or filters.type=="loot") then
        local getLootPrice,finishLootPrice=makeLootPricer()
        local okL,errL=pcall(function()
            for day,chars in pairs(tbl(db().loot)) do if type(chars)=="table" and day>=from and day<=to then for char,counters in pairs(chars) do
                if type(counters)=="table" and selectedChar(char,filters) then
                    local charEcon=Store.DeriveEcon(char)
                    for keyStr,count in pairs(counters) do
                        local id,src,zone=keyStr:match("^(%d+)|([^|]+)|(.*)$"); id=tonumber(id)
                        if id then
                            local money=src=="Money"; local unit=money and count or getLootPrice(charEcon,id)
                            add({time=dayEnd(day),char=char,econ=charEcon,type=money and "MONEY_LOOT" or src=="Mob" and "LOOT" or "GATHER",where=zone.." ("..src..")",zone=zone,itemID=id,qty=money and 1 or count,unit=unit,total=money and count or 0,extra={source=src}})
                        end
                    end
                end
            end end end
        end)
        finishLootPrice()
        if not okL then error(errL,0) end
    end
    tsort(rows,function(a,b) if a.time==b.time then local ao=(a.extra and a.extra.replayOrder) or 0; local bo=(b.extra and b.extra.replayOrder) or 0; if ao==bo then return tostring((a.extra and a.extra.eid) or a.eid or "")>tostring((b.extra and b.extra.eid) or b.eid or "") end; return ao>bo end return a.time>b.time end)
    local entry=putLedgerCache(key,{rows=rows})
    return rows,entry
end
function Model.QueryLedger(filters,cursor,limit)
    filters=filters or {}; cursor=max(0,floor(tonumber(cursor) or tonumber(filters.offset) or 0)); limit=tonumber(limit) or tonumber(filters.limit) or 500
    if limit<0 then limit=0 end
    local matchedRows,cached=ledgerRows(filters); local all=matchedRows; local isCoalesced=false
    if filters.coalesce and Store.CoalesceRows then
        isCoalesced=true
        if cached.coalescedRows then
            all=cached.coalescedRows
        else
            local hydrated={}; local eventCounts,eventStackSizes={},{}
            for i=1,#matchedRows do
                local raw=matchedRows[i]; hydrated[i]=hydrateLedgerRow(raw)
                local e=raw.extra or {}; local eventID=tostring(Store.EventID(raw)); local count=tonumber(e.auctionsCount or raw.auctionsCount) or 1
                eventCounts[eventID]=count; eventStackSizes[eventID]=tonumber(e.stackSize) or (tonumber(raw.qty) or 0)/max(1,count)
            end
            all=Store.CoalesceRows(hydrated,300)
            for _,r in ipairs(all) do
                local count=0; for _,eid in ipairs(r.rawEventIDs or {}) do count=count+(eventCounts[tostring(eid)] or 1) end
                r.auctionsCount=count>0 and count or 1; r.stackSize=(r.extra and r.extra.stackSize) or eventStackSizes[tostring((r.rawEventIDs or {})[1])] or r.qty
            end
            cached.coalescedRows=all
        end
    end
    local totals=cached and cached.queryTotals
    if not totals then
        local isServicesPreset=(filters.ledgerPreset=="services" or filters.type=="services")
        totals={
            qty=0,inflow=0,outflow=0,net=0,fee=0,cogs=0,profit=0,
            salesGross=0,salesNet=0,salesCogs=0,bidWonSpend=0,
            craftQty=0,craftCogs=0,deBrokenQty=0,deReceiveQty=0,destroyQty=0,
        }
        for _,r in ipairs(matchedRows) do
            local extra=r.extra
            local isFromBid=(r.type=="AH_BUY" and extra and extra.fromBid==true)
            local rawAmount=tonumber(r.total) or 0
            local amount=isFromBid and 0 or rawAmount; local fee=tonumber(extra and extra.fee) or 0
            local rQty=tonumber(r.qty) or 0; local rCogs=tonumber(r.cogs) or 0
            totals.qty=totals.qty+rQty; totals.net=totals.net+amount; totals.fee=totals.fee+fee
            if isFromBid then totals.bidWonSpend=totals.bidWonSpend+abs(rawAmount) end
            if isServicesPreset then
                if r.type=="MAIL_ITEM" and extra and type(extra.serviceGroup)=="string" and extra.serviceGroup~="" and extra.serviceRole=="output_out" and rCogs>0 then
                    totals.cogs=totals.cogs+rCogs
                elseif r.type=="CRAFT" and extra and type(extra.serviceGroup)=="string" and extra.serviceGroup~="" and extra.serviceRole=="craft" and extra.serviceExpensed==true and rCogs>0 then
                    totals.cogs=totals.cogs+rCogs
                end
            else
                totals.cogs=totals.cogs+rCogs
            end
            if r.type=="CRAFT" then
                totals.craftQty=totals.craftQty+rQty; totals.craftCogs=totals.craftCogs+rCogs
            elseif r.type=="DISENCHANT_BROKEN" then
                totals.deBrokenQty=totals.deBrokenQty+rQty
            elseif r.type=="DISENCHANT_RECEIVE" then
                totals.deReceiveQty=totals.deReceiveQty+rQty
            elseif r.type=="DESTROY" then
                totals.destroyQty=totals.destroyQty+rQty
            end
            if amount>0 then totals.inflow=totals.inflow+amount else totals.outflow=totals.outflow-min(0,amount) end
            local sale=r.type=="AH_SELL" or r.type=="VENDOR_SELL" or r.type=="COD_SELL" or r.type=="TRADE_SELL"
            local saleNet,saleGross
            if sale then
                saleNet=saleNetRevenue(r,extra)
                saleGross=saleGrossRevenue(r,extra,saleNet)
                totals.salesNet=totals.salesNet+saleNet
                totals.salesGross=totals.salesGross+saleGross
                totals.salesCogs=totals.salesCogs+rCogs
            end
            local rowProfit
            if r.type=="DISENCHANT_BROKEN" or r.type=="DISENCHANT_RECEIVE" then
                rowProfit=0
            elseif r.type=="MAIL_ITEM" then
                if extra and type(extra.serviceGroup)=="string" and extra.serviceGroup~="" and extra.serviceRole=="output_out" and rCogs>0 then
                    rowProfit=-rCogs
                else
                    rowProfit=0
                end
            elseif r.type=="MONEY_TRANSFER" and extra and type(extra.serviceGroup)=="string" and extra.serviceGroup~="" and extra.serviceRole=="fee" then
                rowProfit=rawAmount
            elseif r.type=="CRAFT" and extra and type(extra.serviceGroup)=="string" and extra.serviceGroup~="" and extra.serviceRole=="craft" then
                rowProfit=(extra.serviceExpensed==true) and -rCogs or 0
            else
                rowProfit=tonumber(r.profit)
                if rowProfit==nil then
                    if sale then rowProfit=saleNet-rCogs-(tonumber(r.depLost) or 0)
                    elseif r.type=="AH_EXPIRE" or r.type=="AH_CANCEL" then rowProfit=-(tonumber(extra and extra.depLost) or tonumber(r.depLost) or 0)
                    else rowProfit=0 end
                end
            end
            totals.profit=totals.profit+rowProfit
        end
        if cached then cached.queryTotals=totals end
    end
    local page={}; local stop=limit==math.huge and #all or min(#all,cursor+limit)
    if isCoalesced then
        for i=cursor+1,stop do page[#page+1]=all[i] end
    else
        for i=cursor+1,stop do page[#page+1]=hydrateLedgerRow(all[i]) end
    end
    return {rows=page,totalMatched=#matchedRows,cursor=cursor,limit=limit,hasMore=stop<#all,totals=totals}
end
function Model.GetItemStats(itemID,filters)
    itemID=tonumber(itemID); if not itemID or itemID<=0 then return nil end
    filters=filters or {}
    if next(filters)==nil then local _,econ=Store.CurrentCharAndEcon(); filters={char="all",econ=econ,period="all"} end
    local requested={}; for k,v in pairs(filters) do requested[k]=v end
    if requested.knownCostOnly==nil then requested.knownCostOnly=false end
    local result=Model.Compute("items",requested)
    return result.byItemID and result.byItemID[itemID]
end
-- Prime both tooltip query signatures once, with a bounded amount of Lua work per callback.
local prepareCallbacks,prepareKey,tooltipIndexes
local function tooltipIndexKey()
    local _,econ=Store.CurrentCharAndEcon()
    return tconcat({Model.generation,Store.accountingVersion or Store.version,ns.Inventory and ns.Inventory.version or 0,Store.DayKey(),tostring(econ)},"|"),econ
end
function Model.GetPreparedTooltipStats(itemID)
    local key=tooltipIndexKey()
    if not tooltipIndexes or tooltipIndexes.key~=key then return nil,nil,false end
    return tooltipIndexes.all.byItemID[itemID],tooltipIndexes.recent.byItemID[itemID],true
end
function Model.PrepareTooltipIndexes(done)
    local key,econ=tooltipIndexKey()
    if tooltipIndexes and tooltipIndexes.key==key then done(true); return end
    if prepareCallbacks and prepareKey==key then prepareCallbacks[#prepareCallbacks+1]=done; return end
    local staleCallbacks=prepareCallbacks
    prepareKey=key; prepareCallbacks={done}
    if staleCallbacks then
        for _,callback in ipairs(staleCallbacks) do if callback then callback(false) end end
    end
    local callbacks=prepareCallbacks
    local indexes={key=key}
    local worker=coroutine.create(function()
        indexes.all=Model.Compute("items",{char="all",econ=econ,period="all",knownCostOnly=false})
        indexes.recent=Model.Compute("items",{char="all",econ=econ,period="180d",knownCostOnly=false})
    end)
    local function step()
        if prepareCallbacks~=callbacks then return end
        if tooltipIndexKey()~=key then
            prepareCallbacks=nil
            for _,callback in ipairs(callbacks) do if callback then callback(false) end end
            return
        end
        preparer=worker; workCount=0; Store._prepareCheckpoint=function() coroutine.yield() end
        local ok,err=coroutine.resume(worker)
        preparer=nil; Store._prepareCheckpoint=nil
        if not ok then
            prepareCallbacks=nil
            for _,callback in ipairs(callbacks) do if callback then callback(false) end end
            if _G.geterrorhandler then _G.geterrorhandler()(err) end
            return
        end
        if coroutine.status(worker)=="dead" then
            prepareCallbacks=nil; tooltipIndexes=indexes
            for _,callback in ipairs(callbacks) do if callback then callback(true) end end
        elseif _G.C_Timer and _G.C_Timer.After then _G.C_Timer.After(0.01,step)
        else step() end
    end
    if _G.C_Timer and _G.C_Timer.After then _G.C_Timer.After(0,step) else step() end
end
local function getCachedItemRow(id,f,itemLevel,variant)
    local req={}
    for k,v in pairs(f or {}) do req[k]=v end
    if not itemLevel and not variant and req.knownCostOnly==nil then req.knownCostOnly=false end
    local cached=cache[computeSig("items",req)]
    if not cached then return nil end
    if itemLevel then
        for _,candidate in ipairs(cached.rows or {}) do
            if tonumber(candidate.itemID)==id and tonumber(candidate.itemLevel)==itemLevel then return candidate end
        end
        return false
    elseif variant then
        for _,candidate in ipairs(cached.rows or {}) do
            if tonumber(candidate.itemID)==id and candidate.variant==variant then return candidate end
        end
        return false
    end
    return (cached.byItemID and cached.byItemID[id]) or false
end
function Model.GetItemDetail(itemKey,filters)
    if isSecret(itemKey) then return nil end
    filters=(type(filters)=="table" and not isSecret(filters)) and filters or {}
    local rawItemID, rawLevel, rawVar
    if type(itemKey)=="table" then
        local fid=itemKey.itemID
        if isSecret(fid) then return nil end
        rawItemID=fid
        local flvl=itemKey.itemLevel
        if not isSecret(flvl) then rawLevel=flvl end
        local fv=itemKey.variant
        if isSecret(fv) then fv=nil end
        if fv==nil then
            local fs=itemKey.itemString
            if not isSecret(fs) then fv=fs end
        end
        rawVar=fv
    end
    local keyText=tostring(rawItemID~=nil and rawItemID or (type(itemKey)~="table" and itemKey) or "")
    local id=tonumber(rawItemID) or tonumber(keyText:match("item:(%d+)")) or tonumber(keyText:match("^(%d+)[|:]")) or tonumber(keyText)
    local itemLevel=tonumber(rawLevel) or finiteNum(filters.itemLevel)
    local filterVar
    local rawFilterVar=filters.variant
    if not isSecret(rawFilterVar) then filterVar=rawFilterVar end
    local variant=rawVar or keyText:match("^%d+[|:](.+)$") or filterVar
    if not id then return nil end

    local skipTx=(filters.skipTransactions==true)
    local detailSig
    if skipTx then
        detailSig=tconcat({
            tostring(Store.accountingVersion or Store.version),
            tostring(Model.generation or 0),
            Store.DayKey(),
            tostring(ns.Inventory and ns.Inventory.version or 0),
            tostring(id),
            tostring(itemLevel or ""),
            tostring(variant or ""),
            tostring(filters.char or "all"),
            tostring(filters.econ or ""),
            tostring(filters.faction or "all"),
            filterSetKey(filters.chars),
            tostring(filters.period or "all"),
            tostring(filters.knownCostOnly),
            filterSetKey(filters.source or filters.sources),
            tostring(filters.prof or filters.group or ""),
            tostring(filters.minRarity or ""),
            filterSetKey(filters.rarities),
        },"|")
        local hit=itemDetailCache[detailSig]
        if hit then return hit end
    end

    local statsFilters={}; for k,v in pairs(filters) do statsFilters[k]=v end
    statsFilters.skipTransactions=nil
    if itemLevel then statsFilters.groupBy="level"; statsFilters.itemLevel=itemLevel
    elseif variant then statsFilters.groupBy="specific" end
    if not itemLevel and not variant and statsFilters.knownCostOnly==nil then statsFilters.knownCostOnly=false end

    local cachedS=getCachedItemRow(id,statsFilters,itemLevel,variant)
    local winKeys={"7d","30d","all"}
    local winMap={ ["7d"]="d7", ["30d"]="d30", ["all"]="all" }
    local cachedWin={}
    local needStats=(cachedS==nil)
    for _,period in ipairs(winKeys) do
        local wf={}; for k,v in pairs(statsFilters) do wf[k]=v end; wf.period=period
        local cw=getCachedItemRow(id,wf,itemLevel,variant)
        cachedWin[period]=cw
        if cw==nil then needStats=true end
    end

    local txFilters={}; for k,v in pairs(filters) do txFilters[k]=v end
    txFilters.period=filters.period or "all"; txFilters.type="all"
    local txFrom,txTo=Model.PeriodBounds(txFilters.period)

    local specs={}
    local d180,today,last7,prev7,prevEnd
    if needStats then
        local now=nowSec(); today=Store.DayKey(now); d180=shiftDayKey(today,-179,now)
        last7=shiftDayKey(today,-6,now); prev7=shiftDayKey(today,-13,now); prevEnd=shiftDayKey(today,-7,now)
        local meta=rowMeta(id,statsFilters)
        local itemExcluded=false
        if statsFilters.minRarity or statsFilters.rarities then
            local q=safeItemQuality(id)
            if statsFilters.minRarity and (q or -1)<tonumber(statsFilters.minRarity) then itemExcluded=true end
            if statsFilters.rarities and not statsFilters.rarities[q or 0] then itemExcluded=true end
        end
        local profStr=tostring(statsFilters.prof or statsFilters.group or "")
        if not itemExcluded and profStr~="" and profStr~="all" then
            if not professionMatches(id,strlower(profStr)) then itemExcluded=true end
        end
        local function makeSpec(key,fObj,from,to,fullStats)
            local scanFrom=from<d180 and from or d180
            return {
                key=key,f=fObj,from=from,to=to,scanFrom=scanFrom,fullStats=fullStats,excluded=itemExcluded,
                meta=meta,sold=0,gross=0,fee=0,cogs=0,depLost=0,bought=0,spent=0,estUnits=0,
                posted=0,expired=0,cancelled=0,ahSold=0,expiredPeriod=0,sold180=0,expired180=0,
                recentSold=0,recentExpired=0,soldLast7=0,soldPrev7=0,buys={},lastSoldTs=0,lastSoldTs180=0,lastBuyTs=0,
                deBrokenQty=0,deBrokenCost=0,deSoldMatsQty=0,deIndirectGross=0,deIndirectFee=0,deIndirectCogs=0,deIndirectProfit=0,
                byOutput={},hasDirect=false,hasDE=false,
            }
        end
        if cachedS==nil then
            local sf,st=Model.PeriodBounds(statsFilters.period)
            specs[#specs+1]=makeSpec("s",statsFilters,sf,st,true)
        end
        for _,period in ipairs(winKeys) do
            if cachedWin[period]==nil then
                local wf={}; for k,v in pairs(statsFilters) do wf[k]=v end; wf.period=period
                local wFrom,wTo=Model.PeriodBounds(period)
                specs[#specs+1]=makeSpec(period,wf,wFrom,wTo,false)
            end
        end
    end

    local sourceFiltered=(statsFilters.source and statsFilters.source~="all") or statsFilters.sources~=nil
    if #specs>0 and not sourceFiltered and not itemLevel and not variant then
        for day,econs in pairs(tbl(db().roll)) do
            if type(econs)=="table" then
            for _,sp in ipairs(specs) do
                local inPeriod=(not sp.excluded) and day>=sp.from and day<=sp.to
                local inRecent=sp.fullStats and day>=d180 and day<=sp.to
                local inSlowWin=sp.fullStats and day>=prev7 and day<=today
                if inPeriod or inRecent or inSlowWin then
                    for ck,items in pairs(econs) do
                        local r=type(items)=="table" and items[id] or nil
                        if r and rollKeyMatches(ck,sp.f) then
                            if inPeriod then
                                sp.hasDirect=true
                                sp.sold=sp.sold+(r.sold or 0); sp.gross=sp.gross+(r.gross or 0); sp.fee=sp.fee+(r.fee or 0)
                                sp.cogs=sp.cogs+(r.cogs or 0); sp.depLost=sp.depLost+(r.depLost or 0)
                                sp.bought=sp.bought+(r.bought or 0); sp.spent=sp.spent+(r.spent or 0)
                                sp.estUnits=sp.estUnits+(r.estUnits or 0)
                                sp.posted=sp.posted+(r.posted or 0); sp.expired=sp.expired+(r.expired or 0); sp.cancelled=sp.cancelled+(r.cancelled or 0)
                                sp.ahSold=sp.ahSold+(r.ahSold or 0)
                            end
                            if inRecent then
                                sp.recentSold=sp.recentSold+(r.sold or 0)
                                sp.recentExpired=sp.recentExpired+(r.expired or 0)
                            end
                            if inSlowWin then
                                if day>=last7 then sp.soldLast7=sp.soldLast7+(r.sold or 0)
                                elseif day<=prevEnd then sp.soldPrev7=sp.soldPrev7+(r.sold or 0) end
                            end
                        end
                    end
                end
            end
            end
        end
    end

    local minScanFrom,maxScanTo
    if not skipTx then
        minScanFrom,maxScanTo=txFrom,txTo
    end
    for _,sp in ipairs(specs) do
        if not sp.excluded then
            if not minScanFrom or sp.scanFrom<minScanFrom then minScanFrom=sp.scanFrom end
            if not maxScanTo or sp.to>maxScanTo then maxScanTo=sp.to end
        end
    end

    local buyers,sellers,transactions={},{},{}
    local cachedItemLevel
    if _G.GetItemInfo then
        local okL,_,_,_,lvl=pcall(_G.GetItemInfo,id)
        cachedItemLevel=okL and finiteNum(lvl) or nil
    end
    local txNeedle=strlower(txFilters.search or "")
    local txProfStr=tostring(txFilters.prof or txFilters.group or "")
    local txProfExcluded=txProfStr~="" and txProfStr~="all" and not professionMatches(id,strlower(txProfStr))
    local txRarityExcluded=false
    if not txProfExcluded and (txFilters.minRarity or txFilters.rarities) then
        local q=safeItemQuality(id)
        if txFilters.minRarity and (q or -1)<tonumber(txFilters.minRarity) then txRarityExcluded=true end
        if txFilters.rarities and not txFilters.rarities[q or 0] then txRarityExcluded=true end
    end
    local function resolveRowVariantAndLevel(extra)
        local rowVariant=tostring(extra.variant or extra.itemString or "base")
        local rowLevel=tonumber(extra.itemLevel or extra.level)
        if not rowLevel and type(extra.itemString)=="string" and extra.itemString:find("item:",1,true) and _G.GetDetailedItemLevelInfo then
            local ok,lvl=pcall(_G.GetDetailedItemLevelInfo,extra.itemString)
            if ok then rowLevel=tonumber(lvl) end
        end
        if not rowLevel then rowLevel=cachedItemLevel end
        return rowVariant,rowLevel
    end
    local itemNameStr
    local function getItemNameStr()
        if not itemNameStr then itemNameStr=Model.ItemName(id) end
        return itemNameStr
    end
    local function maybeRecordTx(r,day,extra,rowVariant,rowLevel)
        if txProfExcluded or txRarityExcluded or day<txFrom or day>txTo then return end
        if not selectedChar(r.char,txFilters) then return end
        if txFilters.econ and (r.econ or Store.DeriveEcon(r.char))~=txFilters.econ then return end
        if txFilters.zone and txFilters.zone~="all" and r.zone~=txFilters.zone and r.where~=txFilters.zone then return end
        if not selectedSource(r,txFilters) then return end
        if txNeedle~="" then
            local cp=extra.buyer or extra.seller or extra.counterparty or ""
            local ok=contains(getItemNameStr(),txNeedle) or contains(r.where,txNeedle) or contains(r.type,txNeedle)
                or contains(Model.TYPE_LABELS[r.type] or "",txNeedle) or contains(r.char,txNeedle) or contains(cp,txNeedle)
                or contains(type(extra.deOrigin)=="table" and extra.deOrigin.srcName or "",txNeedle)
            if not ok then return end
        end
        if (variant and rowVariant~=variant) or (itemLevel and rowLevel~=itemLevel) then return end
        local typ=r.type
        local isSaleTx=(typ=="AH_SELL" or typ=="VENDOR_SELL" or typ=="COD_SELL" or typ=="TRADE_SELL")
        local isBuyTx=(typ=="AH_BUY" or typ=="VENDOR_BUY" or typ=="VENDOR_BUYBACK" or typ=="COD_BUY" or typ=="TRADE_BUY")
        local buyer=extra.buyer or (isSaleTx and extra.counterparty or nil)
        local seller=extra.seller or (isBuyTx and extra.counterparty or nil)
        if buyer and buyer~="" then
            local saleGross=saleGrossRevenue(r,extra,saleNetRevenue(r,extra))
            local b=buyers[buyer] or {name=buyer,qty=0,total=0}; buyers[buyer]=b
            b.qty=b.qty+(tonumber(r.qty) or 0); b.total=b.total+saleGross
        end
        if seller and seller~="" then
            local b=sellers[seller] or {name=seller,qty=0,total=0}; sellers[seller]=b
            b.qty=b.qty+(tonumber(r.qty) or 0); b.total=b.total+abs(tonumber(r.total) or 0)
        end
        local hRow=hydrateLedgerRow(r)
        transactions[#transactions+1]={eid=hRow.eid,time=hRow.time,type=hRow.type,charShort=hRow.charShort,counterparty=hRow.counterparty,qty=hRow.qty,unit=hRow.unit,total=hRow.total,cogs=hRow.cogs,profit=hRow.profit,where=hRow.where,extra=hRow.extra}
    end

    local function processEventForSpec(sp,r,day,rid,extra,rowVariant,rowLevel)
        if sp.excluded or day<sp.scanFrom or day>sp.to then return end
        if not selectedChar(r.char,sp.f) then return end
        if sp.f.econ and (r.econ or Store.DeriveEcon(r.char))~=sp.f.econ then return end
        if not selectedSource(r,sp.f) then return end
        local typ=r.type; local qty=tonumber(r.qty) or 0
        local isSale=(typ=="AH_SELL" or typ=="VENDOR_SELL" or typ=="COD_SELL" or typ=="TRADE_SELL")
        if isSale and day>=sp.from and day<=sp.to then
            local origList=(type(extra.deOrigins)=="table" and #extra.deOrigins>0 and extra.deOrigins)
                or (type(extra.deOrigin)=="table" and (tonumber(extra.deOrigin.srcItemID) or 0)>0 and {extra.deOrigin} or nil)
            if origList and qty>0 then
                local feeVal=tonumber(extra.fee) or 0
                local gross=posNum(extra.gross, saleNetRevenue(r,extra)+feeVal) or 0
                local outName
                for _,orig in ipairs(origList) do
                    if tonumber(orig.srcItemID)==id then
                        local oQty=tonumber(orig.qty) or 0
                        if oQty>0 then
                            sp.hasDE=true
                            local ratio=min(1,max(0,oQty/qty))
                            local pGross=floor(gross*ratio+0.5)
                            local pFee=floor(feeVal*ratio+0.5)
                            local pCogs=tonumber(orig.srcCost)
                            if pCogs==nil then pCogs=floor((tonumber(r.cogs) or 0)*ratio+0.5) else pCogs=floor(pCogs+0.5) end
                            local pProfit=pGross-pFee-pCogs
                            sp.deSoldMatsQty=sp.deSoldMatsQty+oQty
                            sp.deIndirectGross=sp.deIndirectGross+pGross
                            sp.deIndirectFee=sp.deIndirectFee+pFee
                            sp.deIndirectCogs=sp.deIndirectCogs+pCogs
                            sp.deIndirectProfit=sp.deIndirectProfit+pProfit
                            local outRec=sp.byOutput[rid]
                            if not outRec then
                                outName=outName or Model.ItemName(rid)
                                outRec={itemID=rid,name=outName,qty=0,gross=0,fee=0,cogs=0,profit=0}
                                sp.byOutput[rid]=outRec
                            end
                            outRec.qty=outRec.qty+oQty; outRec.gross=outRec.gross+pGross; outRec.fee=outRec.fee+pFee
                            outRec.cogs=outRec.cogs+pCogs; outRec.profit=outRec.profit+pProfit
                        end
                    end
                end
            end
        end
        if rid~=id then return end
        local variantMatch=true
        if itemLevel then variantMatch=(rowLevel==itemLevel)
        elseif variant then variantMatch=(rowVariant==variant) end
        sp.hasDirect=true
        local isBuy=(typ=="AH_BUY" or typ=="VENDOR_BUY" or typ=="COD_BUY" or typ=="TRADE_BUY" or typ=="VENDOR_BUYBACK")
        if day>=sp.from and day<=sp.to then
            if variantMatch then
                if typ=="AH_SELL" then sp.ahSold=sp.ahSold+qty
                elseif typ=="AH_EXPIRE" then sp.expiredPeriod=sp.expiredPeriod+qty
                elseif typ=="AH_CANCEL" then sp.cancelled=sp.cancelled+qty
                elseif typ=="AH_POST" then sp.posted=sp.posted+qty end
                if isSale then
                    local feeVal=tonumber(extra.fee) or 0
                    local gross=posNum(extra.gross, saleNetRevenue(r,extra)+feeVal) or 0
                    if sourceFiltered or itemLevel or variant then
                        sp.sold=sp.sold+qty; sp.gross=sp.gross+gross; sp.fee=sp.fee+feeVal
                        sp.cogs=sp.cogs+(tonumber(r.cogs) or 0); sp.depLost=sp.depLost+(tonumber(r.depLost) or 0)
                    end
                    if sp.fullStats then
                        local unit=qty>0 and gross/qty or (posNum(r.unit) or 0)
                        sp.minSell=min(sp.minSell or unit,unit); sp.maxSell=max(sp.maxSell or unit,unit)
                        if (r.time or 0)>=sp.lastSoldTs then sp.lastSoldTs=r.time; sp.lastSoldUnit=unit; sp.lastSoldTo=extra.buyer or extra.counterparty end
                    end
                elseif isBuy then
                    local spent=abs(tonumber(r.total) or 0)
                    if sourceFiltered or itemLevel or variant then
                        sp.bought=sp.bought+qty; sp.spent=sp.spent+spent
                    end
                    if sp.fullStats then
                        local unit=qty>0 and spent/qty or (posNum(r.unit) or 0)
                        sp.minBuy=min(sp.minBuy or unit,unit); sp.maxBuy=max(sp.maxBuy or unit,unit)
                        sp.buys[#sp.buys+1]={time=r.time,replayOrder=tonumber(extra.replayOrder or r.replayOrder),sequence=#sp.buys+1,qty=qty,total=spent,unit=qty>0 and spent/qty or r.unit,from=extra.seller or extra.counterparty}
                        if (r.time or 0)>=sp.lastBuyTs then sp.lastBuyTs=r.time; sp.lastBuyUnit=qty>0 and spent/qty or r.unit; sp.lastBuyFrom=extra.seller or extra.counterparty end
                    end
                elseif typ=="AH_POST" or typ=="AH_CANCEL" or typ=="AH_EXPIRE" then
                    if sourceFiltered or itemLevel or variant then
                        local dl=tonumber(r.depLost) or tonumber(extra.depLost) or 0
                        sp.depLost=sp.depLost+dl
                    end
                end
            end
            if typ=="DISENCHANT_BROKEN" then
                sp.deBrokenQty=sp.deBrokenQty+qty
                sp.deBrokenCost=sp.deBrokenCost+(tonumber(r.cogs) or tonumber(extra.deSrcCost) or 0)
            end
        elseif sp.fullStats and isBuy and variantMatch then
            local spent=abs(tonumber(r.total) or 0)
            sp.buys[#sp.buys+1]={time=r.time,replayOrder=tonumber(extra.replayOrder or r.replayOrder),sequence=#sp.buys+1,qty=qty,total=spent,unit=qty>0 and spent/qty or r.unit,from=extra.seller or extra.counterparty}
        end
        if sp.fullStats and variantMatch and day>=d180 then
            if isSale and (r.time or 0)>=(sp.lastSoldTs180 or 0) then
                sp.lastSoldTs180=r.time or 0
                sp.expSinceSale=0; sp.canSinceSale=0
            end
            if isSale and (sourceFiltered or itemLevel or variant) and day>=prev7 and day<=today then
                if day>=last7 then sp.soldLast7=sp.soldLast7+qty
                elseif day<=prevEnd then sp.soldPrev7=sp.soldPrev7+qty end
            end
            if typ=="AH_SELL" then sp.sold180=sp.sold180+qty elseif typ=="AH_EXPIRE" then sp.expired180=sp.expired180+qty end
            if (typ=="AH_EXPIRE" or typ=="AH_CANCEL") and (r.time or 0)>=(sp.lastSoldTs180 or 0) then
                if typ=="AH_EXPIRE" then sp.expSinceSale=(sp.expSinceSale or 0)+qty else sp.canSinceSale=(sp.canSinceSale or 0)+qty end
            end
        end
    end

    if minScanFrom and maxScanTo then
        Store.IterDays(minScanFrom,maxScanTo,function(day,list)
            for _,r in ipairs(list) do
                local rid=tonumber(r.itemID)
                local extra=r.extra
                local hasDE=(extra~=nil and (extra.deOrigins~=nil or extra.deOrigin~=nil))
                if rid==id or hasDE then
                    extra=extra or {}
                    local rv,rl
                    if rid==id and (not skipTx or itemLevel or variant) then rv,rl=resolveRowVariantAndLevel(extra) end
                    if not skipTx and rid==id then maybeRecordTx(r,day,extra,rv,rl) end
                    if #specs>0 then
                        for _,sp in ipairs(specs) do
                            processEventForSpec(sp,r,day,rid,extra,rv,rl)
                        end
                    end
                end
            end
        end)
    end

    if not skipTx then
        local getLootPrice,finishLootPrice=makeLootPricer()
        local okL,errL=pcall(function()
            for day,chars in pairs(tbl(db().loot)) do
                if type(chars)=="table" and day>=txFrom and day<=txTo then
                    for char,counters in pairs(chars) do
                        if type(counters)=="table" and selectedChar(char,txFilters) then
                            local charEcon=Store.DeriveEcon(char)
                            for keyStr,count in pairs(counters) do
                                local lid,src,zone=keyStr:match("^(%d+)|([^|]+)|(.*)$")
                                if tonumber(lid)==id then
                                    local money=src=="Money"; local unit=money and count or getLootPrice(charEcon,id)
                                    local r={time=dayEnd(day),char=char,econ=charEcon,type=money and "MONEY_LOOT" or src=="Mob" and "LOOT" or "GATHER",where=zone.." ("..src..")",zone=zone,itemID=id,qty=money and 1 or count,unit=unit,total=money and count or 0,extra={source=src}}
                                    local rv,rl=resolveRowVariantAndLevel(r.extra)
                                    maybeRecordTx(r,day,r.extra,rv,rl)
                                end
                            end
                        end
                    end
                end
            end
        end)
        finishLootPrice()
        if not okL then error(errL,0) end
        tsort(transactions,function(a,b) if a.time==b.time then local ao=(a.extra and a.extra.replayOrder) or 0; local bo=(b.extra and b.extra.replayOrder) or 0; if ao==bo then return tostring(a.eid or "")>tostring(b.eid or "") end; return ao>bo end return a.time>b.time end)
    end

    local function finalizeSpec(sp)
        if not sp then return nil end
        if sp.excluded then return {} end
        if (sp.f.knownCostOnly~=false) and not sp.f.rankSeparate and sp.estUnits>0 and not sp.hasDE then return {} end
        if ((sp.f.source and sp.f.source~="all") or sp.f.sources) and not sp.hasDirect and not sp.hasDE then return {} end
        if not sp.hasDirect and not sp.hasDE then return {} end
        local r={itemID=id}
        r.sold=sp.sold; r.gross=sp.gross; r.fee=sp.fee; r.cogs=sp.cogs; r.depLost=sp.depLost; r.bought=sp.bought; r.spent=sp.spent
        r.profit=r.gross-r.fee-r.cogs-r.depLost
        r.avgBuy=r.bought>0 and r.spent/r.bought or nil
        r.avgSell=r.sold>0 and r.gross/r.sold or nil
        r.avgProfit=r.sold>0 and r.profit/r.sold or nil
        r.deBrokenQty=sp.deBrokenQty; r.deBrokenCost=sp.deBrokenCost; r.deSoldMatsQty=sp.deSoldMatsQty
        r.deIndirectGross=sp.deIndirectGross; r.deIndirectFee=sp.deIndirectFee; r.deIndirectCogs=sp.deIndirectCogs; r.deIndirectProfit=sp.deIndirectProfit
        local outs={}; for _,o in pairs(sp.byOutput) do outs[#outs+1]=o end
        tsort(outs,function(a,b)
            if a.profit~=b.profit then return a.profit>b.profit end
            if a.qty~=b.qty then return a.qty>b.qty end
            return (a.itemID or 0)<(b.itemID or 0)
        end)
        r.deSoldOutputs=outs
        if sp.fullStats then
            r.curBasisQty, r.curBasis = resolveBasisForFilters(sp.f, id)
            local needed=r.curBasisQty or 0
            if ns.Inventory and ns.Inventory.GetItemBreakdown then
                local economy=sp.f.econ or (sp.f.char and sp.f.char~="all" and Store.DeriveEcon(sp.f.char))
                local breakdown=ns.Inventory.GetItemBreakdown(id,economy)
                if breakdown then
                    local inventoryQty,hasSnapshot=0,false
                    for _,entry in ipairs(breakdown.byChar or {}) do if selectedChar(entry.char,sp.f) then
                        if db().inventory and db().inventory[entry.char] then hasSnapshot=true end
                        inventoryQty=inventoryQty+(entry.bags or 0)+(entry.bank or 0)+(entry.mail or 0)+(entry.inTransit or 0)+(entry.ah or 0)+(entry.gear or 0)
                    end end
                    if hasSnapshot then needed=inventoryQty end
                end
            end
            tsort(sp.buys,function(a,b)
                if a.time~=b.time then return a.time>b.time end
                local ao,bo=a.replayOrder or 0,b.replayOrder or 0
                if ao~=bo then return ao>bo end
                return (a.sequence or 0)>(b.sequence or 0)
            end)
            local paid,covered=0,0
            for _,b in ipairs(sp.buys) do local take=min(max(0,needed-covered),b.qty); if take>0 then paid=paid+take*b.unit; covered=covered+take end; if covered>=needed then break end end
            if covered>0 then r.smartAvgBuy=paid/covered end
            local lifetime=sp.f.period=="all" or (not sp.f.period and sp.from=="0000-00-00")
            r.minBuy=sp.minBuy or (lifetime and sp.meta.minBuy); r.maxBuy=sp.maxBuy or (lifetime and sp.meta.maxBuy)
            r.minSell=sp.minSell or (lifetime and sp.meta.minSell); r.maxSell=sp.maxSell or (lifetime and sp.meta.maxSell)
            local counts=sourceFiltered and {sold=sp.sold180,expired=sp.expired180} or {sold=sp.recentSold,expired=sp.recentExpired}
            r.saleRate=counts.sold+counts.expired>0 and counts.sold/(counts.sold+counts.expired) or nil
            if sourceFiltered then
                r.sellThrough=(sp.ahSold+sp.expiredPeriod)>=3 and sp.ahSold/(sp.ahSold+sp.expiredPeriod) or nil
            else
                local closedTotal=r.sold+sp.expired+sp.cancelled
                r.sellThrough=(sp.posted>=5 and closedTotal>0) and r.sold/closedTotal or nil
            end
            r.expSinceSale=sp.expSinceSale or sp.meta.expSinceSale or 0; r.canSinceSale=sp.canSinceSale or sp.meta.canSinceSale or 0
            r.lastSoldTs=(sp.lastSoldTs or 0)>0 and sp.lastSoldTs or sp.meta.lastSoldTs; r.lastSoldUnit=sp.lastSoldUnit or sp.meta.lastSoldUnit
            r.lastBuyTs=(sp.lastBuyTs or 0)>0 and sp.lastBuyTs or sp.meta.lastBuyTs; r.lastBuyUnit=sp.lastBuyUnit or sp.meta.lastBuyUnit
            r.soldLast7=sp.soldLast7 or 0; r.soldPrev7=sp.soldPrev7 or 0
            r.slowRatio=r.soldPrev7>0 and (r.soldLast7/r.soldPrev7) or nil
            r.isSlowing=(r.soldPrev7>=3 and r.slowRatio~=nil and r.slowRatio<0.6) or false
        end
        return r
    end

    local finalizedByKey={}
    for _,sp in ipairs(specs) do finalizedByKey[sp.key]=finalizeSpec(sp) end
    local s=(cachedS and cachedS~=false and cachedS) or finalizedByKey["s"]
    if not s then s={itemID=id} end
    local detail={itemID=id,name=getItemNameStr(),icon=Model.ItemIcon(id),curBasis=s.curBasis,basisQty=s.curBasisQty,smartAvgBuy=s.smartAvgBuy,
        expSinceSale=s.expSinceSale or 0,canSinceSale=s.canSinceSale or 0,saleRate=s.saleRate,sellThrough=s.sellThrough,lastSoldTs=s.lastSoldTs,lastSoldUnit=s.lastSoldUnit,
        lastBuyTs=s.lastBuyTs,lastBuyUnit=s.lastBuyUnit,minBuy=s.minBuy,maxBuy=s.maxBuy,minSell=s.minSell,maxSell=s.maxSell,
        isSlowing=(s.isSlowing==true),slowRatio=s.slowRatio,soldLast7=s.soldLast7,soldPrev7=s.soldPrev7,
        deBrokenQty=s.deBrokenQty or 0,deBrokenCost=s.deBrokenCost or 0,deSoldMatsQty=s.deSoldMatsQty or 0,
        deIndirectGross=s.deIndirectGross or 0,deIndirectFee=s.deIndirectFee or 0,deIndirectCogs=s.deIndirectCogs or 0,
        deIndirectProfit=s.deIndirectProfit or 0,deSoldOutputs=s.deSoldOutputs or {},
        topBuyers={},topSellers={},transactions=transactions}
    detail.windows={}
    for _,period in ipairs(winKeys) do
        local cw=cachedWin[period]
        local rows=(cw and cw~=false and cw) or finalizedByKey[period] or {}
        detail.windows[winMap[period]]={sold=rows.sold or 0,avgSell=rows.avgSell,totalSales=rows.gross or 0,bought=rows.bought or 0,avgBuy=rows.avgBuy,totalSpent=rows.spent or 0,profit=rows.profit or 0,avgProfit=rows.avgProfit,deBrokenQty=rows.deBrokenQty or 0,deSoldMatsQty=rows.deSoldMatsQty or 0,deIndirectProfit=rows.deIndirectProfit or 0}
    end
    if not skipTx then
        local function top(map,target) for _,v in pairs(map) do target[#target+1]=v end; tsort(target,function(a,b)return a.qty>b.qty end); while #target>3 do table.remove(target) end end
        top(buyers,detail.topBuyers); top(sellers,detail.topSellers)
    end
    detail.inventory=ns.Inventory and ns.Inventory.GetItemBreakdown(id,filters.econ)
    if skipTx and detailSig then
        if itemDetailCache[detailSig]==nil then itemDetailCacheOrder[#itemDetailCacheOrder+1]=detailSig end
        itemDetailCache[detailSig]=detail
        while #itemDetailCacheOrder>64 do
            local evict=table.remove(itemDetailCacheOrder,1)
            if evict~=detailSig then itemDetailCache[evict]=nil end
        end
    end
    return detail
end
function Model.GetInventoryMatrix(filters)
    filters=filters or {}; local rows={}; local totals={items=0,units=0,value=0}; local inv=ns.Inventory
    if not inv or not inv.GetAllItems then return {rows=rows,totals=totals} end
    local _,activeEconomy=Store.CurrentCharAndEcon()
    local charFilter=filters.char and filters.char~="all" and filters.char or nil
    local hInv=H(); local mmdbInv=type(_G.MerchantMasterDB)=="table" and _G.MerchantMasterDB or {}
    local matrixEcon=filters.econ or (charFilter and Store.DeriveEcon(charFilter)) or activeEconomy
    local matrixActive=resolveActiveEcon(hInv,matrixEcon)
    if hInv and hInv.BeginEval then hInv.BeginEval(hInv.app and hInv.app.getUIPriceBank and hInv.app.getUIPriceBank()) end
    local okMat,errMat=pcall(function()
    for _,src in ipairs(inv.GetAllItems({econ=filters.econ,char=charFilter,search=filters.search,includeOffline=true})) do
        local selected=0; local filteredChars={}
        for _,c in ipairs(src.byChar or {}) do
            local keep=selectedChar(c.char,filters)
            if keep and filters.faction and filters.faction~="all" then
                keep=(resolveCharFaction(c.char)==filters.faction)
            end
            if keep then selected=selected+1; filteredChars[#filteredChars+1]=c end
        end
        if charFilter or filters.chars or (filters.faction and filters.faction~="all") then
            if selected==0 then src.total=0; src.bags=0; src.bank=0; src.mail=0; src.inTransit=0; src.ah=0; src.gear=0; if not filters.includeGuild then src.guild=0 end
            else src.byChar=filteredChars; src.bags=0; src.bank=0; src.mail=0; src.inTransit=0; src.ah=0; src.gear=0; src.guild=0
                for _,c in ipairs(filteredChars) do for _,key in ipairs({"bags","bank","mail","inTransit","ah","gear"}) do src[key]=src[key]+(tonumber(c[key]) or 0) end end
            end
        end
        local id=src.itemID; local h=hInv; local mmdb=mmdbInv; local source=filters.valSource or (mmdb and mmdb.anInvPriceSource) or "market"
        local ahQty=tonumber(src.ah) or 0
        local gear=tonumber(src.gear) or 0
        local vendorUnit=0
        if h and h.GetVendorSellPrice then
            local okV,v=pcall(h.GetVendorSellPrice,id)
            if okV then vendorUnit=finiteNum(v) or 0 end
        end
        local econUnitMemo,econAhMemo={},{}
        local function priceForEcon(econKey, wantAh)
            local ek=econKey or matrixEcon or activeEconomy or ""
            local u=econUnitMemo[ek]
            if u==nil then
                if source=="vendor" then
                    u=vendorUnit
                elseif source=="basis" then
                    local _,v=Store.Basis(ek,id); u=finiteNum(v) or 0
                elseif source=="avgSell" then
                    local fEcon={}; for fk,fv in pairs(filters) do fEcon[fk]=fv end; fEcon.econ=ek
                    u=finiteNum(Model.GetPriceSource("AvgSell",id,fEcon)) or 0
                elseif ns.Capture and type(ns.Capture.ValueWealthItem)=="function" and h~=nil then
                    local okU,vU=pcall(ns.Capture.ValueWealthItem,h,mmdb,ek,matrixActive,id,false,"bags")
                    u=(okU and finiteNum(vU)) or 0
                else
                    u=Model.MarketOrVendorPrice(id,ek)
                end
                econUnitMemo[ek]=u
            end
            local au=nil
            if wantAh and source~="vendor" and source~="basis" and source~="avgSell"
                and ns.Capture and type(ns.Capture.ValueWealthItem)=="function" and h~=nil then
                au=econAhMemo[ek]
                if au==nil then
                    local okA,vA=pcall(ns.Capture.ValueWealthItem,h,mmdb,ek,matrixActive,id,false,"listed")
                    au=(okA and finiteNum(vA)) or 0
                    econAhMemo[ek]=au
                end
            end
            return u,au
        end
        local invRoot=tbl(db().inventory)
        local totalQty=(tonumber(src.bags) or 0)+(tonumber(src.bank) or 0)+(tonumber(src.mail) or 0)+(tonumber(src.inTransit) or 0)+ahQty+gear+(filters.includeGuild and (tonumber(src.guild) or 0) or 0)
        local totalValue=0
        local byCharValued=false
        for _,c in ipairs(src.byChar or {}) do
            local cBags=tonumber(c.bags) or 0; local cBank=tonumber(c.bank) or 0
            local cMail=tonumber(c.mail) or 0; local cTr=tonumber(c.inTransit) or 0
            local cAh=tonumber(c.ah) or 0; local cGear=tonumber(c.gear) or 0
            local cQty=cBags+cBank+cMail+cTr+cAh+cGear
            if cQty>0 then
                byCharValued=true
                local cEcon=filters.econ or Store.DeriveEcon(c.char) or matrixEcon
                local u,au=priceForEcon(cEcon,cAh>0)
                if filters.wealthMode then
                    local snapshot=tbl(invRoot[c.char])
                    local bb,bk=tbl(snapshot.boundBags),tbl(snapshot.boundBank)
                    local cBound=min(cBags+cBank+cGear, cGear+(tonumber(bb[id]) or 0)+(tonumber(bk[id]) or 0))
                    local cTradeNonAh=max(0,cQty-cBound-cAh)
                    totalValue=totalValue+u*cTradeNonAh+(au or u)*cAh+vendorUnit*cBound
                elseif au~=nil and cAh>0 then
                    totalValue=totalValue+u*max(0,cQty-cAh)+au*cAh
                else
                    totalValue=totalValue+u*cQty
                end
            end
        end
        local guildQty=filters.includeGuild and (tonumber(src.guild) or 0) or 0
        if guildQty>0 then
            local gEcon=filters.econ or matrixEcon
            local gu=priceForEcon(gEcon,false)
            totalValue=totalValue+gu*guildQty
        elseif not byCharValued and totalQty>0 then
            local u,au=priceForEcon(matrixEcon,ahQty>0)
            if filters.wealthMode and gear>0 then
                local tradeNonAh=max(0,totalQty-gear-ahQty)
                totalValue=u*tradeNonAh+(au or u)*ahQty+vendorUnit*gear
            elseif au~=nil and ahQty>0 then
                totalValue=u*max(0,totalQty-ahQty)+au*ahQty
            else
                totalValue=u*totalQty
            end
        end
        local fallbackUnit=priceForEcon(matrixEcon,false)
        local weightedUnit=totalQty>0 and totalValue/totalQty or fallbackUnit
        local stale=false; for _,c in ipairs(src.byChar or {}) do if c.stale and ((c.bags or 0)+(c.bank or 0)+(c.mail or 0)+(c.inTransit or 0)+(c.ah or 0)+(c.gear or 0)>0) then stale=true end end
        local row={itemID=id,name=src.name or Model.ItemName(id),icon=Model.ItemIcon(id),bags=src.bags,bank=src.bank,mail=src.mail,inTransit=src.inTransit,ah=src.ah,gear=gear,guild=filters.includeGuild and src.guild or 0,
            totalQty=totalQty,unitValue=weightedUnit,totalValue=totalValue,charsSummary=src.byChar,updatedAt=src.updatedAt,stale=stale or (nowSec()-(tonumber(src.updatedAt) or 0)>7*86400)}
        if row.totalQty>0 then rows[#rows+1]=row; totals.items=totals.items+1; totals.units=totals.units+row.totalQty; totals.value=totals.value+row.totalValue end
    end
    end)
    if hInv and hInv.EndEval then hInv.EndEval() end
    if not okMat then return {rows=rows,totals=totals} end
    return {rows=rows,totals=totals}
end
function Model.GetPriceSource(sourceKey,itemID,filters)
    if not filters or next(filters)==nil then local _,econ=Store.CurrentCharAndEcon(); filters={char="all",econ=econ,period="all"} end
    local s=Model.GetItemStats(itemID,filters); if not s then return nil end
    local key=strlower(tostring(sourceKey or "")):gsub("[^a-z]","")
    local fields={avgsell="avgSell",minsell="minSell",maxsell="maxSell",avgbuy="avgBuy",smartavgbuy="smartAvgBuy",curbasis="curBasis",minbuy="minBuy",maxbuy="maxBuy",avgprofit="avgProfit",salerate="saleRate",numexpires="expSinceSale"}
    local field=fields[key]; if not field then return nil end
    local value=s[field]
    if key=="salerate" and value~=nil then return floor(value*100+0.5) end
    return value
end
function Model.GetSaleHint(itemID)
    local _,econ=Store.CurrentCharAndEcon(); local s=Model.GetItemStats(itemID,{char="all",econ=econ,period="180d"}); if not s then return nil end
    local slow=s.isSlowing or (s.expSinceSale or 0)>=5; local action=slow and "liquidate" or ((s.saleRate or 1)<0.25 and "reprice" or "hold")
    return {action=action,reason=slow and "Repeated expires or slowing sales" or "Based on recent sale rate",expSinceSale=s.expSinceSale or 0,saleRate=s.saleRate,isSlowing=not not s.isSlowing}
end
do
    local function parseReagents(extra)
        local list, set = {}, {}
        if type(extra) ~= "table" then return list, set end
        if type(extra.reagents) == "table" and #extra.reagents > 0 then
            for _, rg in ipairs(extra.reagents) do
                local rid = tonumber(rg and rg.itemID) or 0
                local rqty = tonumber(rg and rg.qty) or 0
                if rid > 0 and rqty > 0 then
                    list[#list + 1] = { itemID = rid, qty = rqty }
                    set[rid] = (set[rid] or 0) + rqty
                end
            end
        elseif type(extra.reagentInputs) == "string" and extra.reagentInputs ~= "" then
            for idStr, qtyStr in extra.reagentInputs:gmatch("(%d+):([%d%.]+)") do
                local rid = tonumber(idStr) or 0
                local rqty = tonumber(qtyStr) or 0
                if rid > 0 and rqty > 0 then
                    list[#list + 1] = { itemID = rid, qty = rqty }
                    set[rid] = (set[rid] or 0) + rqty
                end
            end
        end
        return list, set
    end

    local function registerOwnChar(ownByEcon, firstWordByEcon, charKey, info)
        if type(charKey) ~= "string" or charKey == "" then return end
        local econ = (type(info) == "table" and (info.economy or info.econ)) or Store.DeriveEcon(charKey)
        local econSet = ownByEcon[econ]
        if not econSet then
            econSet = {}
            ownByEcon[econ] = econSet
        end
        local fwMap = firstWordByEcon[econ]
        if not fwMap then
            fwMap = {}
            firstWordByEcon[econ] = fwMap
        end
        local function addNorm(raw)
            local norm = Model.NormalizeCounterparty(raw)
            if norm ~= "" then econSet[norm] = true end
            return norm
        end
        addNorm(charKey)
        local tail = charKey:match("^[^%-]+%-[^%-]+%-[^%-]*%-(.+)$") or charKey:match("%-([^%-]+)$")
        if tail and tail ~= "" then addNorm(tail) end
        local _, realmPart, playerPart = charKey:match("^([^%-]+%-[^%-]+)%-([^%-]*)%-(.+)$")
        if playerPart and playerPart ~= "" then
            addNorm(playerPart)
            if realmPart and realmPart ~= "" then
                addNorm(playerPart .. "-" .. realmPart)
                econSet[strlower(playerPart .. "-" .. realmPart)] = true
            end
        end
        local fullNorm = ""
        if type(info) == "table" then
            local n1 = addNorm(info.name)
            local n2 = addNorm(info.characterName)
            fullNorm = (n1 ~= "" and n1) or n2
        end
        if fullNorm == "" then
            fullNorm = Model.NormalizeCounterparty(playerPart or tail or charKey)
        end
        local identity = (type(info) == "table" and type(info.guid) == "string" and info.guid ~= "" and info.guid) or fullNorm
        local function recordFirst(rawFirst)
            local fn = Model.NormalizeCounterparty(rawFirst)
            if fn ~= "" and identity ~= "" then
                local bucket = fwMap[fn]
                if not bucket then bucket = {}; fwMap[fn] = bucket end
                bucket[identity] = true
            end
        end
        if type(info) == "table" and type(info.firstName) == "string" and info.firstName ~= "" then
            recordFirst(info.firstName)
        end
        local srcName = (type(info) == "table" and type(info.name) == "string" and info.name ~= "" and info.name)
            or playerPart or tail or ""
        local firstWord, restWord = srcName:match("^%s*([^%s]+)%s+(.+)$")
        if firstWord and restWord and restWord:match("%S") then
            recordFirst(firstWord)
        end
    end

    local function foldFirstWordsIntoOwn(ownByEcon, firstWordByEcon)
        for econ, fwMap in pairs(firstWordByEcon) do
            local econSet = ownByEcon[econ]
            if econSet then
                for firstNorm, idSet in pairs(fwMap) do
                    local idCount = 0
                    for _ in pairs(idSet) do
                        idCount = idCount + 1
                        if idCount > 1 then break end
                    end
                    if idCount == 1 then
                        econSet[firstNorm] = true
                    end
                end
            end
        end
    end

    local function buildOwnCharsByEcon(d)
        local ownByEcon, firstWordByEcon, seenChars = {}, {}, {}
        local function addTable(t)
            if type(t) ~= "table" then return end
            for charKey, info in pairs(t) do
                if type(charKey) == "string" and charKey ~= "" then
                    seenChars[charKey] = true
                    registerOwnChar(ownByEcon, firstWordByEcon, charKey, info)
                end
            end
        end
        addTable(d.stats and d.stats.chars)
        addTable(type(_G.MerchantMasterDB)=="table" and _G.MerchantMasterDB.chars)
        addTable(d.inventory)
        addTable(d.snaps)
        addTable(d.wealth)
        addTable(d.lots)
        addTable(d.pouches)
        if Store and Store.CurrentCharAndEcon then
            local curChar = Store.CurrentCharAndEcon()
            if type(curChar) == "string" and curChar ~= "" and not seenChars[curChar] then
                seenChars[curChar] = true
                registerOwnChar(ownByEcon, firstWordByEcon, curChar, nil)
            end
        end
        return ownByEcon, firstWordByEcon, seenChars
    end

    local SERVICE_ROW_TYPES = {
        CRAFT = true,
        TRADE_BUY = true,
        MAIL_ITEM = true,
        TRADE_SELL = true,
        COD_SELL = true,
        MONEY_TRANSFER = true,
    }

    local function classifyCounterpartyLeg(r, extra)
        local typ = r.type
        local total = tonumber(r.total) or 0
        if typ == "TRADE_BUY" then
            if total == 0 then return "mat_in", "trade", false, false end
            return nil
        elseif typ == "MAIL_ITEM" then
            if extra.direction == "in" then
                return "mat_in", "mail", false, false
            elseif extra.direction == "out" then
                return "output_out", "mail", false, true
            end
            return nil
        elseif typ == "TRADE_SELL" then
            if total >= 0 then return "output_out", "trade", (total == 0), false end
            return nil
        elseif typ == "COD_SELL" then
            return "output_out", "mail", false, false
        elseif typ == "MONEY_TRANSFER" then
            if total > 0 and (r.where == "Trade" or r.where == "Mail") then
                return "fee", (r.where == "Mail" and "mail" or "trade"), false, false
            end
            return nil
        end
        return nil
    end

    local function compareLegs(a, b)
        if a.time ~= b.time then return a.time < b.time end
        if a.replayOrder ~= b.replayOrder then return a.replayOrder < b.replayOrder end
        return a.eid < b.eid
    end

    local function scoreCraftCluster(craft, cl, allowIntermediate)
        local ct = craft.time
        local lo = cl.firstTime - 60
        local hi
        if cl.hasMailOrCod and not cl.hasOutputOut then
            hi = max(cl.lastTime, cl.lastMatInTime or cl.firstTime) + 14 * 86400
        else
            hi = cl.lastTime + 1800
        end
        if ct < lo or ct > hi then return nil end
        if craft.normCp ~= "" and craft.normCp ~= cl.normCp then return nil end

        local explicitCp = (craft.normCp ~= "" and craft.normCp == cl.normCp)
        local serviceSpellMatch = (craft.serviceSpell ~= "") and (craft.normCp == "" or explicitCp)
        local outputMatch = (craft.itemID > 0 and cl.outputItemSet[craft.itemID] == true)
        local matMatchCount = 0
        local interMatchCount = 0
        for rid in pairs(craft.reagentSet) do
            if cl.matInItemSet[rid] then matMatchCount = matMatchCount + 1 end
            if allowIntermediate and cl.craftOutputSet[rid] then interMatchCount = interMatchCount + 1 end
        end
        if not (serviceSpellMatch or outputMatch or matMatchCount > 0 or interMatchCount > 0) then
            return nil
        end

        local score = 0
        if explicitCp then score = score + 1000 end
        if outputMatch then score = score + 200 end
        if matMatchCount > 0 then score = score + 100 + min(50, matMatchCount * 10) end
        if interMatchCount > 0 then score = score + 90 + min(40, interMatchCount * 10) end
        if serviceSpellMatch then score = score + 80 end
        if ct >= cl.firstTime and ct <= cl.lastTime then score = score + 50 end

        local edgeDist = 0
        if ct < cl.firstTime then edgeDist = cl.firstTime - ct
        elseif ct > cl.lastTime then edgeDist = ct - cl.lastTime end
        local midDist = abs(ct - ((cl.firstTime + cl.lastTime) * 0.5))

        return {
            craft = craft,
            cluster = cl,
            score = score,
            edgeDist = edgeDist,
            midDist = midDist,
            outputMatch = outputMatch,
        }
    end

    local function comparePairs(a, b)
        if a.score ~= b.score then return a.score > b.score end
        if a.edgeDist ~= b.edgeDist then return a.edgeDist < b.edgeDist end
        if a.midDist ~= b.midDist then return a.midDist < b.midDist end
        if a.craft.time ~= b.craft.time then return a.craft.time < b.craft.time end
        return a.craft.eid < b.craft.eid
    end

    local function attachCraftToCluster(cl, craft)
        cl.legs[#cl.legs + 1] = craft
        cl.hasCraft = true
        if craft.time < cl.firstTime then cl.firstTime = craft.time end
        if craft.time > cl.lastTime then cl.lastTime = craft.time end
        if craft.itemID > 0 then
            cl.craftOutputSet[craft.itemID] = true
            cl.claimedOutputQty[craft.itemID] = (cl.claimedOutputQty[craft.itemID] or 0) + max(1, craft.qty)
        end
    end

    local function buildSummary(cl)
        local nMat, nCraft, nOut, nFee = 0, 0, 0, 0
        local primaryLabel
        for _, leg in ipairs(cl.legs) do
            if leg.role == "mat_in" then
                nMat = nMat + 1
            elseif leg.role == "craft" then
                nCraft = nCraft + 1
                if not primaryLabel and leg.serviceSpell ~= "" then primaryLabel = leg.serviceSpell end
            elseif leg.role == "output_out" then
                nOut = nOut + 1
            elseif leg.role == "fee" then
                nFee = nFee + 1
            end
        end
        if not primaryLabel then
            for _, leg in ipairs(cl.legs) do
                if leg.role == "output_out" and leg.itemID > 0 then
                    primaryLabel = Model.ItemName(leg.itemID); break
                end
            end
        end
        if not primaryLabel then
            for _, leg in ipairs(cl.legs) do
                if leg.role == "craft" and leg.itemID > 0 then
                    primaryLabel = Model.ItemName(leg.itemID); break
                end
            end
        end
        if not primaryLabel then
            for _, leg in ipairs(cl.legs) do
                if leg.role == "mat_in" and leg.itemID > 0 then
                    primaryLabel = Model.ItemName(leg.itemID); break
                end
            end
        end
        local parts = {}
        if nMat > 0 then parts[#parts + 1] = tostring(nMat) .. (nMat == 1 and " mat" or " mats") end
        if nCraft > 0 then parts[#parts + 1] = tostring(nCraft) .. (nCraft == 1 and " craft" or " crafts") end
        if nOut > 0 then parts[#parts + 1] = tostring(nOut) .. " out" end
        if nFee > 0 then parts[#parts + 1] = nFee == 1 and "fee" or (tostring(nFee) .. " fees") end
        local counts = tconcat(parts, ", ")
        if primaryLabel and primaryLabel ~= "" then
            return counts ~= "" and (primaryLabel .. " (" .. counts .. ")") or primaryLabel
        end
        return counts ~= "" and counts or "Service"
    end

    function Model.FindPendingServices(opts)
        local isDefaultOpts = (opts == nil or next(opts) == nil)
        opts = opts or {}
        local d = db()
        local days = tonumber(opts.days) or 14
        if days < 1 then days = 1 end
        local now = tonumber(opts.now) or nowSec()
        local toDay = opts.toDay or Store.DayKey(now)
        local fromDay = opts.fromDay or shiftDayKey(toDay, -(days - 1), now)
        local prunedBefore = d.prunedBefore
        if type(prunedBefore) == "string" and prunedBefore ~= "" and fromDay < prunedBefore then
            fromDay = prunedBefore
        end
        local cacheKey
        if isDefaultOpts then
            cacheKey = tostring(Store.version or 0) .. "|" .. tostring(Model.generation or 0) .. "|" .. tostring(toDay) .. "|" .. tostring(fromDay) .. "|" .. tostring(prunedBefore or "")
            if pendingServicesCache and pendingServicesCache.db == d and pendingServicesCache.key == cacheKey then
                return pendingServicesCache.result
            end
        end

        local ownByEcon, firstWordByEcon, seenChars = buildOwnCharsByEcon(d)
        local groupsByCharCp = {}
        local craftsByChar = {}
        local rawCrafts = {}
        local rawLegs = {}

        Store.IterDays(fromDay, toDay, function(day, list)
            if type(prunedBefore) == "string" and prunedBefore ~= "" and day < prunedBefore then return end
            for idx, r in ipairs(list) do
                local rc = r.char
                if type(rc) == "string" and rc ~= "" and not seenChars[rc] then
                    seenChars[rc] = true
                    registerOwnChar(ownByEcon, firstWordByEcon, rc, nil)
                end
                if SERVICE_ROW_TYPES[r.type] then
                    local extra = r.extra or {}
                    if not (type(extra.serviceGroup) == "string" and extra.serviceGroup ~= "") and extra.internal ~= true then
                        if selectedChar(rc, opts) and (not opts.econ or (r.econ or Store.DeriveEcon(rc)) == opts.econ) then
                            local rowEcon = r.econ or Store.DeriveEcon(rc)
                            local eid = tostring(extra.eid or r.eid or (Store.EventID and Store.EventID(r, day, idx)) or (tostring(day) .. ":" .. tostring(idx)))
                            local ts = tonumber(r.time) or 0
                            local repOrder = tonumber(extra.replayOrder or r.replayOrder) or idx
                            local itemID = tonumber(r.itemID) or 0
                            local qty = tonumber(r.qty) or 0

                            if r.type == "CRAFT" then
                                local craftNormCp = Model.NormalizeCounterparty(extra.counterparty)
                                if craftNormCp ~= "auction house" then
                                    local reagents, reagentSet = parseReagents(extra)
                                    rawCrafts[#rawCrafts + 1] = {
                                        eid = eid,
                                        role = "craft",
                                        row = r,
                                        extra = extra,
                                        char = rc,
                                        econ = rowEcon,
                                        time = ts,
                                        replayOrder = repOrder,
                                        itemID = itemID,
                                        qty = qty,
                                        normCp = craftNormCp,
                                        serviceSpell = type(extra.serviceSpell) == "string" and extra.serviceSpell or "",
                                        reagents = reagents,
                                        reagentSet = reagentSet,
                                    }
                                end
                            else
                                local role, channel, outputTotal0, isMailOut = classifyCounterpartyLeg(r, extra)
                                if role then
                                    local rawCp = extra.counterparty or extra.buyer or extra.seller or ""
                                    local normCp = Model.NormalizeCounterparty(rawCp)
                                    if normCp ~= "" and normCp ~= "auction house" then
                                        local displayCp = (type(rawCp) == "string" and rawCp:match("^%s*(.-)%s*$")) or normCp
                                        rawLegs[#rawLegs + 1] = {
                                            eid = eid,
                                            role = role,
                                            channel = channel,
                                            outputTotal0 = outputTotal0,
                                            isMailOut = isMailOut,
                                            row = r,
                                            extra = extra,
                                            char = rc,
                                            econ = rowEcon,
                                            time = ts,
                                            replayOrder = repOrder,
                                            itemID = itemID,
                                            qty = qty,
                                            normCp = normCp,
                                            displayCp = displayCp,
                                        }
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end)

        foldFirstWordsIntoOwn(ownByEcon, firstWordByEcon)

        for i = 1, #rawCrafts do
            local cr = rawCrafts[i]
            local ownSet = ownByEcon[cr.econ]
            if cr.normCp == "" or not (ownSet and ownSet[cr.normCp]) then
                local cList = craftsByChar[cr.char]
                if not cList then cList = {}; craftsByChar[cr.char] = cList end
                cList[#cList + 1] = cr
            end
        end
        for i = 1, #rawLegs do
            local leg = rawLegs[i]
            local ownSet = ownByEcon[leg.econ]
            if not (ownSet and ownSet[leg.normCp]) then
                local gk = tostring(leg.char) .. "\0" .. leg.normCp
                local grp = groupsByCharCp[gk]
                if not grp then
                    grp = { char = leg.char, econ = leg.econ, normCp = leg.normCp, legs = {} }
                    groupsByCharCp[gk] = grp
                end
                grp.legs[#grp.legs + 1] = leg
            end
        end

        local clustersByChar = {}
        local allClusters = {}

        for _, grp in pairs(groupsByCharCp) do
            tsort(grp.legs, compareLegs)
            local cur = nil
            local function startCluster(leg)
                local cl = {
                    char = grp.char,
                    econ = grp.econ,
                    normCp = grp.normCp,
                    displayCp = leg.displayCp,
                    legs = {},
                    firstTime = leg.time,
                    lastTime = leg.time,
                    lastMatInTime = nil,
                    hasMailOrCod = (leg.channel == "mail"),
                    hasMatIn = false,
                    hasCraft = false,
                    hasOutputOut = false,
                    hasFee = false,
                    outputTotal0 = false,
                    isMailOut = false,
                    matInItemSet = {},
                    outputItemSet = {},
                    outputItemQty = {},
                    claimedOutputQty = {},
                    craftOutputSet = {},
                }
                allClusters[#allClusters + 1] = cl
                local clist = clustersByChar[grp.char]
                if not clist then clist = {}; clustersByChar[grp.char] = clist end
                clist[#clist + 1] = cl
                return cl
            end
            local function addLegToCluster(cl, leg)
                cl.legs[#cl.legs + 1] = leg
                if leg.time < cl.firstTime then cl.firstTime = leg.time end
                if leg.time > cl.lastTime then cl.lastTime = leg.time end
                if leg.channel == "mail" then cl.hasMailOrCod = true end
                if leg.role == "mat_in" then
                    cl.hasMatIn = true
                    if not cl.lastMatInTime or leg.time > cl.lastMatInTime then cl.lastMatInTime = leg.time end
                    if leg.itemID > 0 then cl.matInItemSet[leg.itemID] = true end
                elseif leg.role == "output_out" then
                    cl.hasOutputOut = true
                    if leg.outputTotal0 then cl.outputTotal0 = true end
                    if leg.isMailOut then cl.isMailOut = true end
                    if leg.itemID > 0 then
                        cl.outputItemSet[leg.itemID] = true
                        cl.outputItemQty[leg.itemID] = (cl.outputItemQty[leg.itemID] or 0) + max(1, leg.qty)
                    end
                elseif leg.role == "fee" then
                    cl.hasFee = true
                end
            end

            for _, leg in ipairs(grp.legs) do
                if not cur then
                    cur = startCluster(leg)
                    addLegToCluster(cur, leg)
                else
                    local gap = leg.time - cur.lastTime
                    local usesMail = cur.hasMailOrCod or (leg.channel == "mail")
                    local maxGap = usesMail and (14 * 86400) or 1800
                    if gap > maxGap then
                        cur = startCluster(leg)
                    end
                    addLegToCluster(cur, leg)
                end
            end
        end

        local claimedCraft = {}
        for char, crafts in pairs(craftsByChar) do
            local clist = clustersByChar[char]
            if clist and #clist > 0 then
                tsort(crafts, compareLegs)
                local pairsPass1 = {}
                for _, craft in ipairs(crafts) do
                    for _, cl in ipairs(clist) do
                        local p = scoreCraftCluster(craft, cl, false)
                        if p then pairsPass1[#pairsPass1 + 1] = p end
                    end
                end
                tsort(pairsPass1, comparePairs)
                for _, p in ipairs(pairsPass1) do
                    if not claimedCraft[p.craft.eid] then
                        local cl = p.cluster
                        local needsFill = true
                        if p.outputMatch and p.craft.itemID > 0 then
                            local needQty = cl.outputItemQty[p.craft.itemID] or 1
                            local haveQty = cl.claimedOutputQty[p.craft.itemID] or 0
                            if haveQty >= needQty then needsFill = false end
                        end
                        if needsFill then
                            claimedCraft[p.craft.eid] = true
                            attachCraftToCluster(cl, p.craft)
                        end
                    end
                end

                local maxRounds = #crafts
                for _ = 1, maxRounds do
                    local pairsPass2 = {}
                    for _, craft in ipairs(crafts) do
                        if not claimedCraft[craft.eid] then
                            for _, cl in ipairs(clist) do
                                local p = scoreCraftCluster(craft, cl, true)
                                if p then pairsPass2[#pairsPass2 + 1] = p end
                            end
                        end
                    end
                    if #pairsPass2 == 0 then break end
                    tsort(pairsPass2, comparePairs)
                    local attachedAny = false
                    for _, p in ipairs(pairsPass2) do
                        if not claimedCraft[p.craft.eid] then
                            claimedCraft[p.craft.eid] = true
                            attachCraftToCluster(p.cluster, p.craft)
                            attachedAny = true
                            break
                        end
                    end
                    if not attachedAny then break end
                end
            end
        end

        local dismissed = d.stats and d.stats.dismissedServices
        local candidates = {}

        for _, cl in ipairs(allClusters) do
            local valid = (#cl.legs >= 2) and (
                (cl.hasMatIn and (cl.hasCraft or cl.hasOutputOut or cl.hasFee))
                or (cl.hasCraft and (cl.hasOutputOut or cl.hasFee))
                or (cl.hasOutputOut and (cl.outputTotal0 or cl.isMailOut) and cl.hasFee)
            )
            if valid then
                tsort(cl.legs, compareLegs)
                local eids = {}
                for i, leg in ipairs(cl.legs) do eids[i] = leg.eid end
                tsort(eids)
                local sig = tconcat(eids, ",")
                if not (dismissed and dismissed[sig]) then
                    local custody = {}
                    local feeCopper = 0
                    local ownCogsCopper = 0
                    for _, leg in ipairs(cl.legs) do
                        if leg.role == "mat_in" and leg.itemID > 0 and leg.qty > 0 then
                            custody[leg.itemID] = (custody[leg.itemID] or 0) + leg.qty
                        end
                    end
                    local entries = {}
                    for _, leg in ipairs(cl.legs) do
                        local r = leg.row
                        local rowTotal = tonumber(r.total) or 0
                        if leg.role == "fee" then
                            if rowTotal > 0 then feeCopper = feeCopper + rowTotal end
                        elseif leg.role == "output_out" then
                            if (r.type == "COD_SELL" or r.type == "TRADE_SELL") and rowTotal > 0 then
                                feeCopper = feeCopper + rowTotal
                            end
                            if leg.itemID > 0 and leg.qty > 0 then
                                local avail = custody[leg.itemID] or 0
                                local used = min(avail, leg.qty)
                                if used > 0 then custody[leg.itemID] = avail - used end
                                local rem = leg.qty - used
                                if rem > 0 then
                                    local bQty, bAvg = Store.Basis(cl.econ, leg.itemID)
                                    local unit = (bQty > 0 and bAvg > 0) and bAvg or (Store.EstimateCraftOrMarketCost and Store.EstimateCraftOrMarketCost(leg.itemID) or 0)
                                    local excess = floor(rem * unit + 0.5)
                                    if excess == 0 and (tonumber(r.cogs) or 0) > 0 then
                                        excess = floor((tonumber(r.cogs) or 0) + 0.5)
                                    end
                                    ownCogsCopper = ownCogsCopper + excess
                                end
                            end
                        elseif leg.role == "craft" then
                            local expensed = cl.hasOutputOut or (leg.itemID <= 0)
                            local craftOwn = 0
                            if #leg.reagents > 0 then
                                local ownReagents = {}
                                local usedAnyCustody = false
                                for _, rg in ipairs(leg.reagents) do
                                    local avail = custody[rg.itemID] or 0
                                    local used = min(avail, rg.qty)
                                    if used > 0 then
                                        custody[rg.itemID] = avail - used
                                        usedAnyCustody = true
                                    end
                                    local rem = rg.qty - used
                                    if rem > 0 then
                                        ownReagents[#ownReagents + 1] = { itemID = rg.itemID, qty = rem }
                                    end
                                end
                                if #ownReagents > 0 then
                                    local rawCogs = tonumber(r.cogs) or 0
                                    if not usedAnyCustody and rawCogs > 0 then
                                        craftOwn = floor(rawCogs + 0.5)
                                    else
                                        local est = 0
                                        for _, rg in ipairs(ownReagents) do
                                            local bQty, bAvg = Store.Basis(cl.econ, rg.itemID)
                                            local unit = (bQty > 0 and bAvg > 0) and bAvg or (Store.EstimateCraftOrMarketCost and Store.EstimateCraftOrMarketCost(rg.itemID) or 0)
                                            est = est + floor(rg.qty * unit + 0.5)
                                        end
                                        if est == 0 and rawCogs > 0 then est = floor(rawCogs + 0.5) end
                                        craftOwn = est
                                    end
                                end
                            else
                                local rawCogs = tonumber(r.cogs) or tonumber(leg.extra and leg.extra.reagentCost) or 0
                                if rawCogs > 0 then craftOwn = floor(rawCogs + 0.5) end
                            end
                            if expensed then
                                ownCogsCopper = ownCogsCopper + craftOwn
                                if leg.itemID > 0 then
                                    custody[leg.itemID] = (custody[leg.itemID] or 0) + max(1, leg.qty)
                                end
                            end
                        end
                        entries[#entries + 1] = {
                            eid = leg.eid,
                            role = leg.role,
                            row = r,
                            type = r.type,
                            itemID = leg.itemID,
                            qty = leg.qty,
                            total = rowTotal,
                            time = leg.time,
                        }
                    end

                    local latestTime = cl.lastTime
                    candidates[#candidates + 1] = {
                        sig = sig,
                        char = cl.char,
                        charShort = Model.CharShort(cl.char),
                        econ = cl.econ,
                        counterparty = cl.displayCp,
                        normCounterparty = cl.normCp,
                        firstTime = cl.firstTime,
                        latestTime = latestTime,
                        lastTime = latestTime,
                        channel = cl.hasMailOrCod and "Mail" or "Trade",
                        feeCopper = feeCopper,
                        ownCogsCopper = ownCogsCopper,
                        netProfitCopper = feeCopper - ownCogsCopper,
                        summary = buildSummary(cl),
                        entries = entries,
                        legs = entries,
                    }
                end
            end
        end

        tsort(candidates, function(a, b)
            if a.latestTime ~= b.latestTime then return a.latestTime > b.latestTime end
            return a.sig < b.sig
        end)
        if cacheKey then
            pendingServicesCache = { db = d, key = cacheKey, result = candidates }
        end
        return candidates
    end
end
Model.GetAccountingPrice=Model.GetPriceSource
ns.GetPriceSource=Model.GetPriceSource; ns.GetItemStats=Model.GetItemStats; ns.GetItemDetail=Model.GetItemDetail; ns.GetInventoryMatrix=Model.GetInventoryMatrix; ns.GetSaleHint=Model.GetSaleHint
