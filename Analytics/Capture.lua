local addonName, host = ...
host.Analytics = host.Analytics or {}
local ns = host.Analytics
_G.MerchantMasterAnalytics = ns
local function H()
    return host
end

local Capture = {}; ns.Capture = Capture
local Store,Model=ns.Store,ns.Model
local unpackFn=unpack or table.unpack
local hasSecret
local function ensureTable(t,k) t[k]=type(t[k])=="table" and t[k] or {}; return t[k] end
local function nowSec() local v=_G.time and _G.time(); if not hasSecret(v) and tonumber(v) then return tonumber(v) end; return (os and os.time and os.time()) or 0 end
hasSecret=function(...)
    for i=1,select("#",...) do
        local v=select(i,...)
        if _G.issecrettable and type(v)=="table" and _G.issecrettable(v) then return true end
        if _G.issecretvalue and _G.issecretvalue(v) then return true end
    end
    return false
end
local function safeTable(v) return type(v)=="table" and not hasSecret(v) end
local function posNum(...)
    for i=1,select("#",...) do
        local v=select(i,...)
        if not hasSecret(v) then
            local n=tonumber(v)
            if n and n==n and n~=math.huge and n~=-math.huge and n>0 then
                return n
            end
        end
    end
    return nil
end
local function ready()
    local h=H()
    return Store.initialized and not Store.readOnly and (Capture._testReady or (h and h.app and h.app.charKey~=nil))
end
local function safeCall(kind,fn,...)
    if Store.IsDisabled(kind) then return end
    local ok,err=pcall(fn,...); if not ok then Store.RecordError(kind,err) end
end
local function money() local v=_G.GetMoney and _G.GetMoney(); return not hasSecret(v) and (tonumber(v) or 0) or 0 end
local function zone() local v=_G.GetRealZoneText and _G.GetRealZoneText(); return not hasSecret(v) and type(v)=="string" and v or "Unknown" end
local function after(delay,fn) if _G.C_Timer and _G.C_Timer.After then _G.C_Timer.After(delay,fn) end end
local function db() return Store.db or _G.MerchantMasterLedgerDB end
local function itemCount(id)
    local fn=(_G.C_Item and _G.C_Item.GetItemCount) or _G.GetItemCount
    local n=fn and fn(id); return not hasSecret(n) and (tonumber(n) or 0) or 0
end
local function merchantOpen()
    local shown=_G.MerchantFrame and _G.MerchantFrame.IsShown and _G.MerchantFrame:IsShown()
    return not hasSecret(shown) and shown or false
end
local function itemID(link) return not hasSecret(link) and type(link)=="string" and tonumber(link:match("item:(%d+)")) or nil end
local function bagInfo(bag,slot)
    if _G.C_Container and _G.C_Container.GetContainerItemInfo then
        local t=_G.C_Container.GetContainerItemInfo(bag,slot)
        if safeTable(t) and not hasSecret(t.itemID,t.stackCount,t.hyperlink) then return t.itemID or itemID(t.hyperlink),t.stackCount or 1 end
    end
    local fn=(_G.C_Container and _G.C_Container.GetContainerItemID) or _G.GetContainerItemID
    local id=fn and fn(bag,slot)
    if _G.GetContainerItemInfo then
        local _,count,_,_,_,_,link=_G.GetContainerItemInfo(bag,slot)
        if not hasSecret(id,count,link) then return id or itemID(link),tonumber(count) or 1 end
    end
    if not hasSecret(id) then return id,1 end
end
local function locationID(loc)
    if _G.C_Item and _G.C_Item.GetItemID then local ok,id=pcall(_G.C_Item.GetItemID,loc); if ok and not hasSecret(id) and id then return id end end
    if type(loc)=="table" then
        if loc.itemID then return loc.itemID end
        local bag,slot=loc.bagID or loc.bag,loc.slotIndex or loc.slot
        if loc.GetBagAndSlot then bag,slot=loc:GetBagAndSlot() end
        if bag~=nil and slot~=nil then return bagInfo(bag,slot) end
    end
end
local function linkName(link)
    if hasSecret(link) or type(link)~="string" or link=="" then return nil end
    local bracket=link:match("%[(.-)%]")
    if bracket and bracket~="" then return bracket end
    local fn=(_G.C_Item and _G.C_Item.GetItemInfo) or _G.GetItemInfo
    if fn then
        local ok,nm=pcall(fn,link)
        if ok and not hasSecret(nm) and type(nm)=="string" and nm~="" then return nm end
    end
    return nil
end
local function locationItemName(loc)
    if hasSecret(loc) then return nil end
    if _G.C_Item and _G.C_Item.GetItemLink then
        local ok,lnk=pcall(_G.C_Item.GetItemLink,loc)
        if ok and not hasSecret(lnk) and type(lnk)=="string" and lnk~="" then
            local nm=linkName(lnk); if nm then return nm end
        end
    end
    if type(loc)=="table" then
        local bag,slot=loc.bagID or loc.bag,loc.slotIndex or loc.slot
        if loc.GetBagAndSlot then
            local ok,b,s=pcall(loc.GetBagAndSlot,loc)
            if ok and not hasSecret(b,s) then bag,slot=b,s end
        end
        if not hasSecret(bag,slot) and bag~=nil and slot~=nil then
            if _G.C_Container and _G.C_Container.GetContainerItemLink then
                local lnk=_G.C_Container.GetContainerItemLink(bag,slot)
                local nm=linkName(lnk); if nm then return nm end
            end
            if _G.C_Container and _G.C_Container.GetContainerItemInfo then
                local info=_G.C_Container.GetContainerItemInfo(bag,slot)
                if safeTable(info) and not hasSecret(info.hyperlink,info.itemName) then
                    local nm=linkName(info.hyperlink); if nm then return nm end
                    if type(info.itemName)=="string" and info.itemName~="" then return info.itemName end
                end
            end
            if _G.GetContainerItemLink then
                local lnk=_G.GetContainerItemLink(bag,slot)
                local nm=linkName(lnk); if nm then return nm end
            end
            if _G.GetContainerItemInfo then
                local _,_,_,_,_,_,lnk=_G.GetContainerItemInfo(bag,slot)
                local nm=linkName(lnk); if nm then return nm end
            end
        end
        if not hasSecret(loc.itemLink) and type(loc.itemLink)=="string" then
            local nm=linkName(loc.itemLink); if nm then return nm end
        end
        if not hasSecret(loc.hyperlink) and type(loc.hyperlink)=="string" then
            local nm=linkName(loc.hyperlink); if nm then return nm end
        end
        if not hasSecret(loc.itemName) and type(loc.itemName)=="string" and loc.itemName~="" then return loc.itemName end
    end
    if _G.C_Item and _G.C_Item.GetItemName then
        local ok,nm=pcall(_G.C_Item.GetItemName,loc)
        if ok and not hasSecret(nm) and type(nm)=="string" and nm~="" then return nm end
    end
    return nil
end
local ws3={
    pendingMoneyQueue={}, maxPendingMoney=8, pendingMoneyTTL=5,
    pendingMailTakeQueue={}, maxPendingMailTake=16,
    pendingPostQueue={}, maxPendingPosts=64,
    ahSessionID=0, ownedPrimeScheduled=false, ownedQueriedInSession=false, ownedUpdatedInSession=false, canceledInSession=false,
    ownedPrimeWanted=false, ownedPrimeWaitingThrottle=false, ownedPrimeAttempts=0, lastPrimeAttemptMono=nil, ownedPrimeTimerGen=0,
    ownedCapturedAtByChar={},
    trainerCache={}, recentAHBids={},
    pendingCancels={}, liveSoldNoticeTime={}, mailCache={},
    pendingBuyerInvoices={}, pendingSellerMail={},
    buybackCache={}, auctionCache={}, auctionCacheCount=0,
    auctionCacheRing={}, auctionCacheHead=1, auctionCacheTail=0, auctionCacheMax=4000,
    itemSearchHighWater={}, lastSearchedItemKey=nil,
    ownedByID={}, indexedOwnedItemIDs={},
    pouchIDs={[284583]="Apprentice",[284584]="Journeyman",[284585]="Expert",[284586]="Artisan"},
    hooked=setmetatable({},{__mode="k"}),
    offlineBeforeHooks={}, offlineMailHooks={},
}
Capture._pendingMoneyQueue=ws3.pendingMoneyQueue
Capture._pendingMailTakeQueue=ws3.pendingMailTakeQueue
Capture._pendingPostQueue=ws3.pendingPostQueue
Capture.auctionCache=ws3.auctionCache
Capture.pendingCancels=ws3.pendingCancels
Capture.liveSoldNoticeTime=ws3.liveSoldNoticeTime
function ws3.nowMono()
    local fn=_G.GetTime
    if type(fn)=="function" then
        local ok,v=pcall(fn)
        if ok and not hasSecret(v) and tonumber(v) then return tonumber(v) end
    end
    return nowSec()
end
function ws3.prunePendingCancels(now,cap)
    now=now or nowSec()
    local count,oldestKey,oldestAt=0,nil,nil
    for cid,entry in pairs(ws3.pendingCancels) do
        local at=type(entry)=="table" and tonumber(entry.at) or 0
        if type(entry)~="table" or now-at>30 then
            ws3.pendingCancels[cid]=nil
        else
            count=count+1
            if oldestAt==nil or at<oldestAt then oldestAt=at; oldestKey=cid end
        end
    end
    if cap and count>=cap and oldestKey~=nil then ws3.pendingCancels[oldestKey]=nil end
end
function ws3.noteCancelBurst()
    local h=H()
    if h and h.app and type(h.app.noteAuctionCancelActivity)=="function" then
        h.app.noteAuctionCancelActivity()
    end
end
function ws3.isCancelBusy()
    local h=H()
    if h and h.app and type(h.app.isAuctionCancelBusy)=="function" then
        return h.app.isAuctionCancelBusy()==true
    end
    return false
end
local ownAlt,stageRepair,transferPairs,pairForIncoming,dirtySnapshot
local function hook(target,key,kind,fn)
    if type(target)~="table" or type(target[key])~="function" then return end
    local registry=ws3.hooked[target]; if not registry then registry={}; ws3.hooked[target]=registry end
    if registry[key]==target[key] then return end
    local callback=function(...)
        if not ready() or hasSecret(...) then return end
        Store.ProbeLog(kind,"hook "..key.." args="..select("#",...))
        safeCall(kind,fn,...)
    end
    if _G.hooksecurefunc then
        if target==_G then _G.hooksecurefunc(key,callback) else _G.hooksecurefunc(target,key,callback) end
    else
        -- Offline clients without secure hooks still preserve all return values.
        local original=target[key]
        local function pack(...) return {n=select("#",...),...} end
        target[key]=function(...)
            local result=pack(original(...)); callback(...); return unpackFn(result,1,result.n)
        end
    end
    registry[key]=target[key]
end
local function installBeforeHook(target,key,fn)
    -- In live WoW prefer taint-safe hooksecurefunc backed by compose snapshots; fall back only in offline tests.
    if type(target)~="table" or type(target[key])~="function" then return end
    if _G.hooksecurefunc then
        hook(target,key,"MAIL",fn)
        return
    end
    local token=tostring(target)..":"..key
    local entry=ws3.offlineBeforeHooks[token]
    if type(entry)=="table" and target[key]==entry.wrapper then entry.callback=fn; return end
    local original=target[key]
    entry={callback=fn}
    local function pack(...) return {n=select("#",...),...} end
    entry.wrapper=function(...)
        local cur=_G.MerchantMasterAnalytics and _G.MerchantMasterAnalytics.Capture
        if cur and ready() and not hasSecret(...) then safeCall("CAPTURE",entry.callback,...) end
        local result=pack(original(...)); return unpackFn(result,1,result.n)
    end
    target[key]=entry.wrapper
    ws3.offlineBeforeHooks[token]=entry
end
local function installMailPreHook(key,dispatchField)
    -- In live WoW use taint-safe hooksecurefunc backed by mailCache + lastMoney; fall back only in offline tests.
    if type(_G[key])~="function" then return end
    if _G.hooksecurefunc then
        hook(_G,key,"MAIL",function(...)
            local cur=_G.MerchantMasterAnalytics and _G.MerchantMasterAnalytics.Capture
            local fn=cur and cur[dispatchField]
            local before=ws3.lastMoney or money()
            if fn then
                if dispatchField=="_preTakeMail" then
                    local idx,subIdx=...
                    fn(idx,subIdx,before)
                else
                    fn(...)
                end
            end
            local attempt=dispatchField=="_preTakeMail" and cur and cur._sellerMailAttempt
            if cur and cur._confirmMail then safeCall("MAIL",cur._confirmMail,attempt,before) end
            ws3.lastMoney=money()
        end)
        return
    end
    if ws3.offlineMailHooks[key]==_G[key] then return end
    local original=_G[key]
    local function pack(...) return {n=select("#",...),...} end
    local wrapper=function(...)
        local cur=_G.MerchantMasterAnalytics and _G.MerchantMasterAnalytics.Capture
        local fn=cur and cur[dispatchField]
        local before=money()
        if fn then fn(...) end
        local attempt=dispatchField=="_preTakeMail" and cur and cur._sellerMailAttempt
        local res=pack(original(...))
        if cur and cur._confirmMail then safeCall("MAIL",cur._confirmMail,attempt,before) end
        ws3.lastMoney=money()
        return unpackFn(res,1,res.n)
    end
    _G[key]=wrapper
    ws3.offlineMailHooks[key]=wrapper
end
local function append(typ,id,qty,unit,total,where,extra,ref)
    if Store.IsDisabled(typ) then return end
    return Store.Append({type=typ,itemID=id or 0,qty=qty or 0,unit=unit or 0,total=total or 0,where=where or zone(),extra=extra or {},ref=ref})
end
function ws3.isPendingPostQueued(target)
    if not target then return false end
    local q=ws3.pendingPostQueue
    for i=1,#q do if q[i]==target then return true end end
    return false
end
function ws3.removePendingPost(target)
    if not target then return nil end
    local q=ws3.pendingPostQueue
    for i=1,#q do
        if q[i]==target then return table.remove(q,i) end
    end
    return nil
end
local function bindPostAuctionID(p,aid)
    if not p or not aid or p.auctionID or p.isMultisell then return end
    p.auctionID=aid
    if p.row then
        p.row.extra=p.row.extra or {}; p.row.extra.auctionID=aid
        if p.row._lot then p.row._lot.auctionID=aid end
    end
    if p._ownedNotified and ns.Inventory and ns.Inventory.OnAuctionPosted then
        local char=Store.CurrentCharAndEcon()
        ns.Inventory.OnAuctionPosted(char,p.itemID,p.qty,aid,(p.row and p.row.time) or p.confirmedAt or nowSec(),{bindExisting=true})
    end
end
local function confirmPost(unconfirmed,auctionID,targetEntry)
    local q=ws3.pendingPostQueue
    local p
    if targetEntry then
        p=ws3.removePendingPost(targetEntry)
    elseif #q>0 then
        local pickIdx=1
        if auctionID and ws3.ownedByID and safeTable(ws3.ownedByID[auctionID]) then
            local info=ws3.ownedByID[auctionID]
            local key=safeTable(info.itemKey) and info.itemKey or nil
            local targetID=(not hasSecret(info.itemID) and tonumber(info.itemID))
                or (key and not hasSecret(key.itemID) and tonumber(key.itemID))
                or (not hasSecret(info.itemLink) and itemID(info.itemLink))
            if targetID then
                for i=1,#q do
                    if q[i].itemID==targetID then pickIdx=i; break end
                end
            end
        end
        p=table.remove(q,pickIdx)
    end
    if not p then
        if auctionID and ws3.lastConfirmedPost and not ws3.lastConfirmedPost.isMultisell and nowSec()-ws3.lastConfirmedPost.at<=30 then
            bindPostAuctionID(ws3.lastConfirmedPost,auctionID)
        end
        return
    end
    ws3.lastConfirmedPost=p
    p.confirmedAt=nowSec()
    local curMoney=money()
    local delta=math.max(0,(p.beforeMoney or curMoney)-curMoney)
    local deposit=p.deposit
    if (not deposit or deposit<=0) and delta>0 then deposit=delta end
    if q[1] then q[1].beforeMoney=curMoney end
    local lotAid=(not p.isMultisell) and (auctionID or p.auctionID) or nil
    p.auctionID=lotAid
    p.row=append("AH_POST",p.itemID,p.qty,p.unit,-(deposit or 0),"Auction House",{name=p.name,variant=p.variant,baseName=p.baseName,auctionID=lotAid,unconfirmed=unconfirmed and 1 or nil})
    if p.row and ns.Inventory and ns.Inventory.OnAuctionPosted then
        local char=Store.CurrentCharAndEcon()
        p._ownedNotified=ns.Inventory.OnAuctionPosted(char,p.itemID,p.qty,lotAid,p.row.time or p.confirmedAt)
    end
end
local function isPendingPostAwaitingConfirm(p)
    if not p then return false end
    if p.needsConfirmation or p.unverified then return true end
    local h=H(); local of=h and h.app and h.app.orderFlow
    local sl=of and of.GetState and of.GetState().stages.sell
    if sl and sl.pendingPost and sl.pendingPost.state=="awaiting_confirm" then return true end
    return false
end
local function queuePost(commodity,needsConfirmation,loc,duration,qty,bid,buyout)
    if loc==nil then return end
    local id=locationID(loc); if not id then return end
    qty=math.max(1,posNum(qty) or 1)
    local unit=commodity and (posNum(bid) or 0) or (posNum(buyout,bid) or 0)
    local ah=_G.C_AuctionHouse
    -- Under live hooksecurefunc (needsConfirmation == nil), Blizzard does not expose the return value
    -- of PostItem/PostCommodity; keep such posts unverified until AUCTION_HOUSE_AUCTION_CREATED,
    -- matching OWNED_AUCTIONS_UPDATED, or ConfirmPost* proves creation.
    local awaitConfirm=(needsConfirmation==true)
    local unverified=(needsConfirmation==nil) or awaitConfirm
    local now=nowSec()
    local q=ws3.pendingPostQueue
    for i=#q,1,-1 do
        if now-(q[i].at or 0)>35 then table.remove(q,i) end
    end
    local maxCap=ws3.maxPendingPosts or 64
    while #q>=maxCap do
        local oldest=q[1]
        if isPendingPostAwaitingConfirm(oldest) then
            table.remove(q,1)
        else
            confirmPost(true,nil,oldest)
        end
    end
    local deposit
    local calc=ah and (commodity and ah.CalculateCommodityDeposit or ah.CalculateItemDeposit) or nil
    if calc then local ok,d=pcall(calc,commodity and id or loc,duration,qty); if ok and not hasSecret(d) then deposit=tonumber(d) end end
    local baseName=Model.ItemName(id)
    local hasRealBase=type(baseName)=="string" and baseName~="" and not baseName:match("^Item%s+#?%d+$")
    local fullName=locationItemName(loc)
    local postName=(fullName and fullName~="") and fullName or baseName
    local variant=(hasRealBase and fullName and fullName~="" and fullName~=baseName) and fullName or nil
    local lotBase=variant and baseName or nil
    if Store.IndexItemName then
        if postName and postName~="" then Store.IndexItemName(postName,id) end
        if hasRealBase then Store.IndexItemName(baseName,id) end
    end
    local ownedNow=ah and ah.GetNumOwnedAuctions and ah.GetNumOwnedAuctions()
    if hasSecret(ownedNow) then ownedNow=nil else ownedNow=tonumber(ownedNow) end
    local p={
        itemID=id,qty=qty,unit=unit,deposit=deposit or 0,
        beforeMoney=ws3.lastMoney or money(),at=now,
        name=postName,variant=variant,baseName=lotBase,
        ownedCount=ownedNow,needsConfirmation=awaitConfirm,unverified=unverified,
        commodity=(commodity==true),isMultisell=(not commodity and qty>1),
    }
    q[#q+1]=p
    after(30,function()
        if ready() and ws3.isPendingPostQueued(p) then
            if isPendingPostAwaitingConfirm(p) then ws3.removePendingPost(p)
            else safeCall("AH_POST",confirmPost,true,nil,p) end
        end
    end)
end
local function ownedAuction(id)
    local ah=_G.C_AuctionHouse; if not ah then return end
    if ah.GetAuctionInfoByID then local info=ah.GetAuctionInfoByID(id); if safeTable(info) then return info end end
    if id~=nil and ws3.ownedByID then
        local cached=ws3.ownedByID[id]
        if safeTable(cached) then return cached end
    end
    if ah.GetOwnedAuctionInfo then
        if ah.GetNumOwnedAuctions then
            local count=ah.GetNumOwnedAuctions(); if hasSecret(count) then return end
            for i=1,(tonumber(count) or 0) do
                local info=ah.GetOwnedAuctionInfo(i)
                if safeTable(info) and not hasSecret(info.auctionID) and info.auctionID then
                    ws3.ownedByID[info.auctionID]=info
                    if info.auctionID==id then return info end
                end
            end
        end
        local ok,info=pcall(ah.GetOwnedAuctionInfo,id); if ok and safeTable(info) and (not info.auctionID or info.auctionID==id) then return info end
    end
end
local function ownedAuctionName(info)
    if not safeTable(info) then return nil end
    if not hasSecret(info.itemLink) and type(info.itemLink)=="string" and info.itemLink~="" then
        local nm=linkName(info.itemLink); if nm then return nm end
    end
    local key=safeTable(info.itemKey) and info.itemKey or nil
    if key and not hasSecret(key.itemID,key.itemSuffix) then
        local ah=_G.C_AuctionHouse
        if ah and ah.GetItemKeyInfo then
            local ok,keyInfo=pcall(ah.GetItemKeyInfo,key)
            if ok and safeTable(keyInfo) and not hasSecret(keyInfo.itemName) and type(keyInfo.itemName)=="string" and keyInfo.itemName~="" then
                return keyInfo.itemName
            end
        end
    end
    if not hasSecret(info.itemName) and type(info.itemName)=="string" and info.itemName~="" then return info.itemName end
    return nil
end
function Capture.CacheAuctionInfo(info, fallbackItemKey)
    if not safeTable(info) or hasSecret(info.auctionID) or info.auctionID==nil then return false end
    if fallbackItemKey and not info.itemKey then info.itemKey=fallbackItemKey end
    if next(ws3.auctionCache)==nil then
        ws3.auctionCacheCount=0
        ws3.auctionCacheRing={}
        ws3.auctionCacheHead=1
        ws3.auctionCacheTail=0
    end
    local aid=info.auctionID
    if ws3.auctionCache[aid]==nil then
        local maxCap=ws3.auctionCacheMax or 4000
        while (ws3.auctionCacheCount or 0)>=maxCap and ws3.auctionCacheHead<=ws3.auctionCacheTail do
            local oldID=ws3.auctionCacheRing[ws3.auctionCacheHead]
            ws3.auctionCacheRing[ws3.auctionCacheHead]=nil
            ws3.auctionCacheHead=ws3.auctionCacheHead+1
            if oldID~=nil and ws3.auctionCache[oldID]~=nil then
                ws3.auctionCache[oldID]=nil
                ws3.auctionCacheCount=math.max(0,(ws3.auctionCacheCount or 1)-1)
            end
        end
        if ws3.auctionCacheHead>ws3.auctionCacheTail then
            ws3.auctionCacheHead=1
            ws3.auctionCacheTail=0
        end
        ws3.auctionCacheTail=ws3.auctionCacheTail+1
        ws3.auctionCacheRing[ws3.auctionCacheTail]=aid
        ws3.auctionCacheCount=(ws3.auctionCacheCount or 0)+1
    end
    ws3.auctionCache[aid]=info
    return true
end
local function auctionItem(info)
    if not safeTable(info) or hasSecret(info.itemID,info.itemLink,info.itemKey) then return nil end
    local key=safeTable(info.itemKey) and info.itemKey or nil
    if key and hasSecret(key.itemID) then return nil end
    return info.itemID or (key and key.itemID) or itemID(info.itemLink)
end

local function isRetrievingText(s)
    return type(s)=="string" and (s==_G.RETRIEVING_DATA or s=="Retrieving data" or s=="Retrieving data...")
end
Capture._h = Capture._h or {}
Capture._h.isPlaceholderName = function(s)
    if type(s)~="string" then return true end
    local t=s:match("^%s*(.-)%s*$") or ""
    if t=="" or isRetrievingText(t) then return true end
    return t:match("^Item%s+#?%d+$")~=nil
end
Capture._h.resolveBaseName = function(id)
    local nid=tonumber(id)
    if not nid or nid<=0 then return nil end
    local h=H()
    local ad=h and h.ArmoryData
    if ad and type(ad.IsLoaded)=="function" and ad.IsLoaded()==true and type(ad.GetItem)=="function" then
        local okA,rec=pcall(ad.GetItem,nid)
        if okA and type(rec)=="table" and not Capture._h.isPlaceholderName(rec.name) then
            return rec.name:match("^%s*(.-)%s*$")
        end
    end
    local nm=(Model and type(Model.ItemName)=="function") and Model.ItemName(nid) or nil
    if not Capture._h.isPlaceholderName(nm) then
        return nm:match("^%s*(.-)%s*$")
    end
    return nil
end
Capture._h.resolveVariant = function(id, itemLink, itemName, itemKey)
    local nid=tonumber(id)
    local cleanLink=(not hasSecret(itemLink) and type(itemLink)=="string" and itemLink~="") and itemLink or nil
    local cleanName=(not hasSecret(itemName) and not Capture._h.isPlaceholderName(itemName)) and (itemName:match("^%s*(.-)%s*$")) or nil
    if not cleanName and cleanLink then
        local lnm=linkName(cleanLink)
        if not Capture._h.isPlaceholderName(lnm) then cleanName=lnm:match("^%s*(.-)%s*$") end
    end
    local key=safeTable(itemKey) and itemKey or nil
    if not cleanName and key and not hasSecret(key.itemID,key.itemSuffix) then
        local ah=_G.C_AuctionHouse
        if ah and type(ah.GetItemKeyInfo)=="function" then
            local okK,ki=pcall(ah.GetItemKeyInfo,key)
            if okK and safeTable(ki) and not hasSecret(ki.itemName) and not Capture._h.isPlaceholderName(ki.itemName) then
                cleanName=ki.itemName:match("^%s*(.-)%s*$")
            end
        end
    end
    local h=H()
    local ad=h and h.ArmoryData
    local sufID=0
    if cleanLink and ad and type(ad.ResolveSuffixFromLink)=="function" then
        local okS,_,_,lsuf=pcall(ad.ResolveSuffixFromLink,cleanLink)
        if okS and type(lsuf)=="number" and lsuf~=0 then sufID=lsuf end
    end
    if sufID==0 and key and not hasSecret(key.itemSuffix) then
        local ksuf=tonumber(key.itemSuffix) or 0
        if ksuf~=0 then sufID=ksuf end
    end
    local baseName=Capture._h.resolveBaseName(nid)
    local variant=nil
    if sufID~=0 then
        local sufName=nil
        if ad and type(ad.GetSuffixName)=="function" then
            local okSN,sn=pcall(ad.GetSuffixName,sufID)
            if okSN and type(sn)=="string" and sn~="" then sufName=sn end
        end
        if cleanName and sufName then
            local cnLow,snLow=string.lower(cleanName),string.lower(sufName)
            if cnLow:sub(-#snLow)==snLow and #cleanName>#sufName then
                variant=cleanName
            elseif baseName and baseName~="" then
                cleanName=baseName.." "..sufName
                variant=cleanName
            else
                variant=sufName
            end
        elseif cleanName then
            if baseName and cleanName==baseName then variant=nil else variant=cleanName end
        elseif sufName then
            if baseName and baseName~="" then
                cleanName=baseName.." "..sufName
                variant=cleanName
            else
                variant=sufName
            end
        end
    elseif cleanName and baseName and cleanName~=baseName and cleanName:find("%s+of%s+") then
        variant=cleanName
    end
    return cleanLink, cleanName, variant
end
Capture._h.buildPendingBid = function(id, iid, qty, amt, isBuyout, info)
    local pLink=(safeTable(info) and not hasSecret(info.itemLink) and type(info.itemLink)=="string" and info.itemLink~="") and info.itemLink or nil
    local rawKey=(safeTable(info) and safeTable(info.itemKey)) and info.itemKey or nil
    local pKey=nil
    if rawKey and not hasSecret(rawKey.itemID,rawKey.itemSuffix,rawKey.itemLevel) then
        pKey={
            itemID=tonumber(rawKey.itemID),
            itemLevel=tonumber(rawKey.itemLevel),
            itemSuffix=tonumber(rawKey.itemSuffix),
        }
    end
    local pName=(safeTable(info) and not hasSecret(info.itemName) and not Capture._h.isPlaceholderName(info.itemName)) and (info.itemName:match("^%s*(.-)%s*$")) or nil
    if not pName and pLink then
        local lnm=linkName(pLink)
        if not Capture._h.isPlaceholderName(lnm) then pName=lnm:match("^%s*(.-)%s*$") end
    end
    return {
        auctionID=id, itemID=iid, qty=qty, amount=amt, isBuyout=isBuyout, at=nowSec(),
        itemLink=pLink, itemKey=pKey, itemName=pName,
    }
end
local function parseSoldSubject(subject)
    if type(subject)~="string" or subject=="" then return nil,nil end
    local body
    if _G.AUCTION_SOLD_MAIL_SUBJECT then
        local prefix=_G.AUCTION_SOLD_MAIL_SUBJECT:match("^(.-)%%s")
        if prefix and prefix~="" and subject:sub(1,#prefix)==prefix then body=subject:sub(#prefix+1) end
    end
    if not body then body=subject:match("^[Aa]uction successful:%s*(.+)$") end
    if not body then body=subject:match("^[Aa]uction sold:%s*(.+)$") end
    if not body then return nil,nil end
    body=body:match("^%s*(.-)%s*$") or ""
    if body=="" or isRetrievingText(body) then return nil,nil end
    local itemNm,qtyStr=body:match("^(.-)%s*%((%d+)%)%s*$")
    if itemNm and itemNm~="" then return itemNm:gsub("%s+$",""),tonumber(qtyStr) or 1 end
    itemNm,qtyStr=body:match("^(.-)%s+[xX](%d+)%s*$")
    if itemNm and itemNm~="" then return itemNm:gsub("%s+$",""),tonumber(qtyStr) or 1 end
    return body,1
end
local function decodeInboxItem(nm,a2,a3,a4,a5,a6,lnk)
    local h=H()
    if h and type(h.DecodeInboxAttachment)=="function" then
        return h.DecodeInboxAttachment(nm,a2,a3,a4,a5,a6,lnk)
    end
    local linkID=itemID(lnk)
    local sid,cnt
    if linkID and linkID>0 then
        sid=linkID
        if a6==nil and type(a5)=="boolean" then
            cnt=tonumber(a3)
        elseif tonumber(a2)==linkID then
            cnt=tonumber(a4)
        else
            cnt=tonumber(a3)
            if cnt==nil then cnt=tonumber(a4) end
        end
    elseif a6~=nil then
        -- 6-return WoW API: name, itemID, texture, count, quality, canUse
        sid=tonumber(a2)
        if sid and sid<=0 then sid=nil end
        cnt=tonumber(a4)
    elseif type(a2)=="number" and a2>0 and type(a3)~="number" and type(a4)=="number" then
        -- 4-return synthetic mock or 6-return with string texture and nil canUse
        sid=a2
        cnt=a4
    elseif type(a2)=="number" and a2>0 and type(a4)=="number" and type(a5)=="number" then
        -- 6-return without canUse: name, itemID, textureFileID, count, quality
        sid=a2
        cnt=a4
    else
        -- 5-return Classic API without link: name, itemTexture, count, quality, canUse
        sid=nil
        cnt=tonumber(a3)
        if type(nm)=="string" and nm~="" and not isRetrievingText(nm) then
            local instFn=(_G.C_Item and _G.C_Item.GetItemInfoInstant) or _G.GetItemInfoInstant
            if type(instFn)=="function" then
                local okI,instID=pcall(instFn,lnk or nm)
                if okI and not hasSecret(instID) and tonumber(instID) and tonumber(instID)>0 then
                    sid=tonumber(instID)
                end
            end
        end
    end
    return sid,cnt
end
ns.DecodeInboxAttachment=decodeInboxItem
local function readMail(index,subIndex,identityOnly)
    if not _G.GetInboxHeaderInfo then return end
    local pkgIcon,stationeryIcon,sender,subject,copper,cod,daysLeft,hasItem,wasRead,wasReturned,textCreated,canReply,isGM=_G.GetInboxHeaderInfo(index)
    if hasSecret(pkgIcon,stationeryIcon,sender,subject,copper,cod,daysLeft,hasItem,wasRead,wasReturned,textCreated,canReply,isGM) or subject==nil then return end
    local subjectPending=isRetrievingText(subject)
    if subjectPending then
        if not ((tonumber(copper) or 0)==0 and tonumber(cod)==0 and (hasItem==true or (tonumber(hasItem) or 0)>0)) then return end
    end
    local m={items={},names={},itemIDs={},sender=sender,subject=subject,money=copper,cod=cod,daysLeft=daysLeft,hasItem=hasItem,wasRead=wasRead,wasReturned=wasReturned,isGM=isGM,canReply=canReply,pkgIcon=pkgIcon,stationeryIcon=stationeryIcon}
    local readNow=nowSec()
    local readDl=tonumber(daysLeft)
    m.mailArrivedAt=(readDl~=nil and readDl==readDl and readDl<30) and math.floor(readNow-math.max(0,30-readDl)*86400) or readNow
    if _G.GetInboxInvoiceInfo then
        local typ,name,player,bid,buyout,deposit,fee,delay,hour,minute,count,commerce=_G.GetInboxInvoiceInfo(index)
        if hasSecret(typ,name,player,bid,buyout,deposit,fee,delay,hour,minute,count,commerce) then return end
        if type(name)=="string" then
            name=name:match("^%s*(.-)%s*$") or ""
            if name=="" or isRetrievingText(name) then name=nil end
        end
        m.invoiceType=typ; m.itemName=name; m.player=player; m.bid=bid; m.buyout=buyout; m.deposit=deposit; m.fee=fee; m.count=count; m.delay=delay; m.hour=hour; m.minute=minute; m.commerce=commerce
    end
    if subjectPending and (m.invoiceType=="seller" or m.invoiceType=="seller_temp_invoice") then return end
    if (m.invoiceType=="seller" or m.invoiceType=="seller_temp_invoice") and (type(m.itemName)~="string" or m.itemName=="" or isRetrievingText(m.itemName)) then
        local soldName,soldQty=parseSoldSubject(subject)
        if soldName and soldName~="" then
            m.itemName=soldName
            if (tonumber(m.count) or 0)<=0 and soldQty and soldQty>0 then m.count=soldQty end
        end
    elseif (not m.invoiceType or m.invoiceType=="") and (tonumber(copper) or 0)>0 then
        local soldName,soldQty=parseSoldSubject(subject)
        if soldName then
            m.invoiceType="seller"; m.itemName=soldName; m.count=soldQty
        end
    end
    local firstNm,firstID,totalAttQty,firstLink=nil,nil,0,nil
    if _G.GetInboxItem and not (identityOnly and (m.invoiceType=="seller" or m.invoiceType=="seller_temp_invoice")) then
        local maxAtt=tonumber(_G.ATTACHMENTS_MAX_RECEIVE) or tonumber(_G.ATTACHMENTS_MAX) or 16
        if maxAtt<=0 then maxAtt=16 end
        if subIndex and tonumber(subIndex) then
            local slotIdx=tonumber(subIndex)
            local nm,a2,a3,a4,a5,a6=_G.GetInboxItem(index,slotIdx)
            local lnk=_G.GetInboxItemLink and _G.GetInboxItemLink(index,slotIdx)
            if hasSecret(nm,a2,a3,a4,a5,a6,lnk) then return end
            if isRetrievingText(nm) then return end
            local sid,cnt=decodeInboxItem(nm,a2,a3,a4,a5,a6,lnk)
            if subjectPending and (not sid or sid<=0 or type(nm)~="string" or nm=="") then return end
            firstNm=nm; firstID=(sid and sid>0) and sid or nil; totalAttQty=tonumber(cnt) or 0
            firstLink=(type(lnk)=="string" and lnk~="") and lnk or nil
        elseif hasItem==true or (tonumber(hasItem) or 0)>0 then
            if tonumber(cod)==nil then return end
            local declared=tonumber(hasItem)
            local loaded=0
            for slot=1,maxAtt do
                local nm,a2,a3,a4,a5,a6=_G.GetInboxItem(index,slot)
                local lnk=_G.GetInboxItemLink and _G.GetInboxItemLink(index,slot)
                if hasSecret(nm,a2,a3,a4,a5,a6,lnk) then return end
                if isRetrievingText(nm) then return end
                local sid,cnt=decodeInboxItem(nm,a2,a3,a4,a5,a6,lnk)
                if (nm~=nil and nm~="") or sid then
                    if not sid or sid<=0 or type(nm)~="string" or nm=="" or isRetrievingText(nm) then return end
                    loaded=loaded+1
                    local quantity=tonumber(cnt) or 1
                    m.items[sid]=(m.items[sid] or 0)+quantity
                    m.names[nm]=(m.names[nm] or 0)+quantity; m.itemIDs[nm]=sid
                    if not firstNm then firstNm=nm; firstID=sid; firstLink=(type(lnk)=="string" and lnk~="") and lnk or nil end
                    if not firstLink and sid==firstID and type(lnk)=="string" and lnk~="" then firstLink=lnk end
                    if (firstID and sid==firstID) or (not firstID and nm==firstNm) then
                        totalAttQty=totalAttQty+quantity
                    end
                end
            end
            if (declared and loaded<declared) or (hasItem==true and loaded==0) then return end
            if subjectPending and (loaded==0 or (declared and loaded<declared)) then return end
        end
        if not subIndex and hasItem==true and not firstNm and not firstID then return end
        if firstNm or firstID then
            m.attachedName=firstNm; m.attachedID=firstID; m.attachedCount=totalAttQty>0 and totalAttQty or 1; m.attachedLink=firstLink
        end
    end
    if subjectPending then
        if not firstNm or not firstID then return end
        m.subjectPending=true
        m.subject=firstNm or subject
    end
    return m
end
local function mailSlotSig(char,m)
    local fields={char,m.sender or "",m.subject or "",m.invoiceType or "",m.itemName or m.attachedName or "",m.player or "",m.bid or "",m.buyout or "",m.deposit or "",m.fee or "",m.count or m.attachedCount or "",m.money or "",m.daysLeft or "",tostring(m.wasRead or ""),m.hour or "",m.minute or "",m.delay or "",m.text or ""}
    local out={}; for i,v in ipairs(fields) do v=tostring(v); out[i]=#v..":"..v end
    return table.concat(out,"|")
end
local function mailFingerprint(char,m,occ)
    -- Length prefixes avoid collisions when localized names contain separators.
    -- Exclude m.money and async-streamed m.player for invoices so looting cash (money -> 0) or buyer-name arrival keeps the same identity.
    local isInv=(m.invoiceType=="seller" or m.invoiceType=="seller_temp_invoice")
    local moneyKey=isInv and "" or (m.money or "")
    local playerKey=isInv and "" or (m.player or "")
    local fields={char,m.sender or "",m.subject or "",m.invoiceType or "",m.itemName or m.attachedName or "",playerKey,m.bid or "",m.buyout or "",m.deposit or "",m.fee or "",m.count or m.attachedCount or "",moneyKey,m.text or ""}
    local out={}; for i,v in ipairs(fields) do v=tostring(v); out[i]=#v..":"..v end
    if occ and occ>1 then out[#out+1]="occ:"..occ end
    return table.concat(out,"|")
end
local function mailCollectable(m)
    if not m or m.subjectPending then return false end
    local typ=m.invoiceType
    if typ=="seller" or typ=="seller_temp_invoice" then
        return (tonumber(m.money) or 0)>0
    end
    local subject=string.lower(m.subject or ""); local expired=subject:find("expir",1,true)~=nil
    if _G.AUCTION_EXPIRED_MAIL_SUBJECT then
        local prefix=string.lower(_G.AUCTION_EXPIRED_MAIL_SUBJECT):match("^(.-)%%s") or string.lower(_G.AUCTION_EXPIRED_MAIL_SUBJECT)
        if prefix~="" and subject:find(prefix,1,true) then expired=true end
    end
    local canceled=subject:find("cancel",1,true)~=nil
    if not canceled and _G.AUCTION_REMOVED_MAIL_SUBJECT then
        local prefix=string.lower(_G.AUCTION_REMOVED_MAIL_SUBJECT):match("^(.-)%%s") or string.lower(_G.AUCTION_REMOVED_MAIL_SUBJECT)
        if prefix~="" and subject:find(prefix,1,true) then canceled=true end
    end
    if expired or canceled then
        return (tonumber(m.hasItem) or 0)>0 or m.hasItem==true or m.attachedID~=nil or m.attachedName~=nil
    end
    return false
end
local function mailEmptyShell(m)
    if not m or m.subjectPending then return false end
    local typ=m.invoiceType
    if (typ=="seller" or typ=="seller_temp_invoice") and (tonumber(m.money) or 0)<=0 then return true end
    local subject=string.lower(m.subject or ""); local expired=subject:find("expir",1,true)~=nil
    if _G.AUCTION_EXPIRED_MAIL_SUBJECT then
        local prefix=string.lower(_G.AUCTION_EXPIRED_MAIL_SUBJECT):match("^(.-)%%s") or string.lower(_G.AUCTION_EXPIRED_MAIL_SUBJECT)
        if prefix~="" and subject:find(prefix,1,true) then expired=true end
    end
    local canceled=subject:find("cancel",1,true)~=nil
    if not canceled and _G.AUCTION_REMOVED_MAIL_SUBJECT then
        local prefix=string.lower(_G.AUCTION_REMOVED_MAIL_SUBJECT):match("^(.-)%%s") or string.lower(_G.AUCTION_REMOVED_MAIL_SUBJECT)
        if prefix~="" and subject:find(prefix,1,true) then canceled=true end
    end
    if (expired or canceled) and not ((tonumber(m.hasItem) or 0)>0 or m.hasItem==true or m.attachedID~=nil or m.attachedName~=nil) then return true end
    return false
end
local function pruneSeenMail(seen,now)
    for k,v in pairs(seen) do
        if type(v)=="table" then if (tonumber(v.exp) or 0)<=now then seen[k]=nil end
        elseif (tonumber(v) or 0)<=now then seen[k]=nil end
    end
end
local function countIdenticalSlots(char,baseFp,totalCount)
    local unconsumed,consumed=0,0
    for i=1,totalCount do
        local m=ws3.mailCache[i] or readMail(i)
        if m and (m.baseFp or mailFingerprint(char,m,1))==baseFp then
            if m.consumed then consumed=consumed+1
            elseif mailCollectable(m) then unconsumed=unconsumed+1 end
        end
    end
    return unconsumed,consumed
end
local function scanSeenForBase(seen,baseFp,now)
    local pendingForBase,maxOcc,settledShells=0,0,0
    for fpKey,entry in pairs(seen) do
        if type(entry)=="table" then
            if entry.base==baseFp and (tonumber(entry.exp) or 0)>now then
                local occ=tonumber(entry.ord) or tonumber(type(fpKey)=="string" and fpKey:match("|occ:(%d+)$")) or 1
                if occ>maxOcc then maxOcc=occ end
                if not entry.gone then pendingForBase=pendingForBase+1
                elseif entry.shell then settledShells=settledShells+1 end
            end
        elseif type(fpKey)=="string" and (tonumber(entry) or 0)>now then
            if fpKey==baseFp then
                if maxOcc<1 then maxOcc=1 end
                pendingForBase=pendingForBase+1
            elseif fpKey:sub(1,#baseFp+5)==baseFp.."|occ:" then
                local occ=tonumber(fpKey:sub(#baseFp+6))
                if occ then
                    if occ>maxOcc then maxOcc=occ end
                    pendingForBase=pendingForBase+1
                end
            end
        end
    end
    return pendingForBase,maxOcc,settledShells
end
local cacheMail
local lastDeletedMailIndex
function Capture.InspectAndRecordMail(index,subIndex,collectedDelta)
    Capture._standaloneMailAction=true
    if not ready() or hasSecret(index,subIndex) or not tonumber(index) then return end
    index=tonumber(index)
    local totalCount=0; if _G.GetInboxNumItems then totalCount=_G.GetInboxNumItems() end
    if hasSecret(totalCount) then return end
    totalCount=tonumber(totalCount) or 0
    local char=Store.CurrentCharAndEcon(); local now=nowSec()
    if Capture._pendingSeenEmptyReset or Capture._mailObservedEmpty then
        for _,entry in pairs(db().seenMail or {}) do if type(entry)=="table" then entry.gone=true; entry.shell=nil end end
        ws3.mailCache={}; Capture._mailCachedCount=0; Capture._pendingSeenEmptyReset=nil; Capture._mailObservedEmpty=nil
    end
    local quickLive=readMail(index,subIndex)
    local previous=ws3.mailCache[index]
    local mayRecoverSeller=quickLive and (quickLive.invoiceType=="seller" or quickLive.invoiceType=="seller_temp_invoice") and (tonumber(collectedDelta) or 0)>0
    if not mailCollectable(quickLive) and not mayRecoverSeller and not (previous and (previous.consumed or mailCollectable(previous))) then return end
    if cacheMail and (not Capture._mailCachedCount or totalCount~=Capture._mailCachedCount or (previous and previous.consumed)) then
        -- Seller identity reconciliation needs invoices only; attachment ownership stays deferred.
        cacheMail(true)
    end
    local live=quickLive or readMail(index,subIndex)
    local cached=ws3.mailCache[index]
    -- Under taint-safe hooksecurefunc, TakeInboxMoney may zero live.money in C before our post-hook runs.
    -- Recover the exact invoice payout when live still carries the seller invoice and player money rose by it.
    if live and (live.invoiceType=="seller" or live.invoiceType=="seller_temp_invoice") and (tonumber(live.money) or 0)<=0 and (tonumber(collectedDelta) or 0)>0 then
        local gross=posNum(live.bid,live.buyout) or 0
        local fee=tonumber(live.fee) or 0
        local dep=tonumber(live.deposit) or 0
        local expectedCash=(gross>0) and math.max(0,gross-fee+dep) or 0
        if expectedCash>0 and collectedDelta>=expectedCash then
            live.money=expectedCash
        elseif cached and (tonumber(cached.money) or 0)>0 and collectedDelta>=(tonumber(cached.money) or 0) then
            live.money=tonumber(cached.money)
        end
    end
    local m
    if live and mailCollectable(live) then
        if (live.invoiceType=="seller" or live.invoiceType=="seller_temp_invoice")
            and (type(live.itemName)~="string" or live.itemName=="" or isRetrievingText(live.itemName))
            and cached and not cached.consumed and not cached.pendingCash
            and cached.invoiceType==live.invoiceType and cached.sender==live.sender and cached.subject==live.subject
            and tonumber(cached.bid)==tonumber(live.bid) and tonumber(cached.buyout)==tonumber(live.buyout)
            and tonumber(cached.fee)==tonumber(live.fee) and tonumber(cached.deposit)==tonumber(live.deposit)
            and tonumber(cached.count)==tonumber(live.count)
            and type(cached.itemName)=="string" and cached.itemName~="" and not isRetrievingText(cached.itemName) then
            live.itemName=cached.itemName
        end
        live.baseFp=mailFingerprint(char,live,1); live.slotSig=mailSlotSig(char,live)
        if cached and cached.baseFp==live.baseFp then
            if cached.consumed or cached.pendingCash then return end
            -- Refresh dynamic fields (such as async-streamed buyer name or attachments) from live slot before recording.
            cached.player=(live.player and live.player~="") and live.player or cached.player
            cached.itemName=(type(live.itemName)=="string" and live.itemName~="" and not isRetrievingText(live.itemName)) and live.itemName or cached.itemName
            cached.attachedID=(tonumber(live.attachedID) and tonumber(live.attachedID)>0) and live.attachedID or cached.attachedID
            cached.attachedName=(type(live.attachedName)=="string" and live.attachedName~="" and not isRetrievingText(live.attachedName)) and live.attachedName or cached.attachedName
            cached.attachedLink=(type(live.attachedLink)=="string" and live.attachedLink~="") and live.attachedLink or cached.attachedLink
            cached.attachedCount=(tonumber(live.attachedCount) and tonumber(live.attachedCount)>0) and live.attachedCount or cached.attachedCount
            cached.money=(live.money and live.money>0) and live.money or cached.money
            if live.daysLeft~=nil then cached.daysLeft=live.daysLeft; cached.mailArrivedAt=live.mailArrivedAt
            elseif cached.mailArrivedAt==nil and live.mailArrivedAt~=nil then cached.mailArrivedAt=live.mailArrivedAt end
            cached.slotSig=live.slotSig
            m=cached
        else
            -- Cached slot belonged to a previously deleted mail before inbox indices shifted; use live mail!
            m=live; ws3.mailCache[index]=live
        end
    elseif cached and not cached.consumed and mailCollectable(cached) then
        if cached.pendingCash then return end
        if live and live.player and live.player~="" then cached.player=live.player end
        m=cached
    else
        return
    end
    local mailArrivedAt=tonumber(m.mailArrivedAt)
    if not mailArrivedAt or mailArrivedAt<=0 then
        local mailDl=tonumber(m.daysLeft)
        mailArrivedAt=(mailDl~=nil and mailDl==mailDl and mailDl<30) and math.floor(now-math.max(0,30-mailDl)*86400) or now
        m.mailArrivedAt=mailArrivedAt
    end
    local baseFp=m.baseFp or mailFingerprint(char,m,1); m.baseFp=baseFp
    local seen=db().seenMail
    local inInbox,consumedInCache=countIdenticalSlots(char,baseFp,math.max(totalCount,index))
    local pendingForBase,maxOcc=scanSeenForBase(seen,baseFp,now)
    for _,p in ipairs(ws3.pendingSellerMail) do if p.base==baseFp then maxOcc=math.max(maxOcc,p.ord) end end
    local priorSessionPending=math.max(0,pendingForBase-consumedInCache)
    if inInbox<=priorSessionPending then return end
    local fp=mailFingerprint(char,m,maxOcc+1)
    local typ=m.invoiceType
    if typ=="seller" or typ=="seller_temp_invoice" then
        local cash=tonumber(m.money) or 0; if cash<=0 then return end
        local qty=math.max(1,posNum(m.count,m.attachedCount) or 1); local dep=tonumber(m.deposit) or 0; local fee=tonumber(m.fee) or 0
        local gross=posNum(m.bid,m.buyout)
        if not gross or gross<=0 then
            if fee>0 then
                gross=math.max(0,cash+fee-dep)
            else
                local h=H()
                local cut=(h and type(h.GetDynamicAHCut)=="function" and posNum(h.GetDynamicAHCut())) or 0.05
                if cut>=0.99 then cut=0.05 end
                local netMult=1-cut
                local netProceeds=math.max(0,cash-dep)
                gross=math.floor(netProceeds/netMult+0.5)
                fee=math.max(0,gross-netProceeds)
            end
        end
        local itemName=(type(m.itemName)=="string" and not isRetrievingText(m.itemName)) and (m.itemName:match("^%s*(.-)%s*$") or "") or ""
        if itemName=="" then
            local soldName=parseSoldSubject(m.subject)
            if soldName and soldName~="" then itemName=soldName end
        end
        local id=(itemName~="") and Store.ResolveItemIDByName(char,itemName) or 0
        if (not id or id<=0) and itemName~="" then
            local stripped=itemName:match("^(.-)%s*%((%d+)%)%s*$") or itemName:match("^(.-)%s+[xX](%d+)%s*$")
            if stripped then
                stripped=stripped:gsub("%s+$","")
                if stripped~="" and stripped~=itemName then
                    local rid=Store.ResolveItemIDByName(char,stripped)
                    if rid and rid>0 then id=rid; itemName=stripped end
                end
            end
        end
        if not id or id<=0 then
            local subjName=parseSoldSubject(m.subject)
            if subjName and subjName~="" and subjName~=itemName then
                local sid=Store.ResolveItemIDByName(char,subjName)
                if sid and sid>0 then id=sid; itemName=subjName end
            end
        end
        local unit=math.floor(gross/math.max(1,qty)+0.5)
        if (not id or id<=0) and Store.Lots then
            local openLots=Store.Lots(char)
            local exactID,exactName,exactCount=nil,nil,0
            local nearID,nearName,nearCount=nil,nil,0
            local tol=(unit>0 and qty>1) and math.max(1,math.floor(unit*0.02+0.5)) or 0
            for lotItemID,lotList in pairs(openLots or {}) do
                local nid=tonumber(lotItemID) or 0
                if nid>0 and type(lotList)=="table" then
                    local hasOpen,exactMatch,nearMatch=false,false,false
                    local minU,maxU,lotNm=nil,nil,nil
                    for _,lot in ipairs(lotList) do
                        local lq=tonumber(lot.qty) or 0
                        local lu=tonumber(lot.unit)
                        if lq>0 and lu and lu>0 then
                            hasOpen=true
                            if not lotNm and type(lot.name)=="string" and lot.name~="" then lotNm=lot.name end
                            if not minU or lu<minU then minU=lu end
                            if not maxU or lu>maxU then maxU=lu end
                            if lu==unit then exactMatch=true end
                            if tol>0 and math.abs(lu-unit)<=tol then nearMatch=true end
                        end
                    end
                    if hasOpen and exactMatch then
                        exactID=nid; exactName=lotNm; exactCount=exactCount+1
                    elseif hasOpen and tol>0 and (nearMatch or (minU and maxU and minU<=unit and unit<=maxU)) then
                        nearID=nid; nearName=lotNm; nearCount=nearCount+1
                    end
                end
            end
            local matchedID,matchedLotName
            if exactCount==1 then
                matchedID,matchedLotName=exactID,exactName
            elseif exactCount==0 and nearCount==1 then
                matchedID,matchedLotName=nearID,nearName
            end
            if matchedID and matchedID>0 then
                id=matchedID
                if itemName=="" then
                    local modelName=(Model and Model.ItemName) and Model.ItemName(matchedID) or nil
                    if type(modelName)=="string" and modelName~="" and not modelName:match("^Item #%d+$") then
                        itemName=modelName
                    elseif matchedLotName then
                        itemName=matchedLotName
                    end
                end
            end
        end
        if itemName~="" then m.itemName=itemName end
        local saleAt=(itemName~="" and ws3.liveSoldNoticeTime[itemName]) or math.floor(now-math.max(0,30-(tonumber(m.daysLeft) or 30))*86400)
        local buyer=(m.player and m.player~="") and m.player or nil
        local _,_,variant=Capture._h.resolveVariant(id,nil,itemName,nil)
        m.pendingCash=true; ws3.mailCache[index]=m
        ws3.pendingSellerMail[#ws3.pendingSellerMail+1]={m=m,index=index,fp=fp,base=baseFp,ord=maxOcc+1,batchCount=inInbox+consumedInCache,cashSlots=inInbox+consumedInCache,at=now,mailArrivedAt=mailArrivedAt,before=money(),
            id=id,qty=qty,unit=unit,cash=cash,extra={gross=gross,fee=fee,depositReturned=dep,saleAt=saleAt,buyer=buyer,name=(itemName~="" and itemName or m.itemName),variant=variant}}
    else
        local id=tonumber(m.attachedID) or Store.ResolveItemIDByName(char,m.attachedName)
        local qty=math.max(1,posNum(m.attachedCount,m.count) or 1)
        local subj=string.lower(m.subject or ""); local cancel=subj:find("cancel",1,true)~=nil
        if not cancel and _G.AUCTION_REMOVED_MAIL_SUBJECT then
            local prefix=string.lower(_G.AUCTION_REMOVED_MAIL_SUBJECT):match("^(.-)%%s") or string.lower(_G.AUCTION_REMOVED_MAIL_SUBJECT)
            if prefix~="" and subj:find(prefix,1,true) then cancel=true end
        end
        local lots=Store.Lots(char,id); local matched=lots and #lots>0
        local attLink,attName,variant=Capture._h.resolveVariant(id,m.attachedLink,m.attachedName,nil)
        local row
        local settled,handled=false,false
        if cancel then
            if matched then
                row=append("AH_CANCEL",id,qty,0,0,"Auction House",{name=attName or m.attachedName,variant=variant,itemLink=attLink,mailFallback=true})
                if row and id and id>0 and ns.Inventory and ns.Inventory.OnAuctionSettled then
                    ns.Inventory.OnAuctionSettled(char,id,qty,"AH_CANCEL",m.mailArrivedAt or row.time or now)
                end
            else
                if id and id>0 and ns.Inventory and ns.Inventory.OnAuctionSettled then
                    settled,handled=ns.Inventory.OnAuctionSettled(char,id,qty,"AH_CANCEL",m.mailArrivedAt or now)
                end
                if not settled and not handled then return end
            end
        else
            row=append("AH_EXPIRE",id,qty,0,0,"Auction House",{name=attName or m.attachedName,variant=variant,itemLink=attLink,mailFallback=true})
            if row and id and id>0 and ns.Inventory and ns.Inventory.OnAuctionSettled then
                ns.Inventory.OnAuctionSettled(char,id,qty,"AH_EXPIRE",m.mailArrivedAt or row.time or now)
            end
        end
        if row or settled or handled then
            if id and id>0 and ns.Inventory and ns.Inventory.DeductAHReturnMail then
                ns.Inventory.DeductAHReturnMail(char,id,qty,cancel and "AH_CANCEL" or "AH_EXPIRE",{closedAtAH=(cancel and not matched)})
            end
            m.consumed=true; m.consumedOrder=(Capture._mailConsumedSeq or 0)+1; Capture._mailConsumedSeq=m.consumedOrder; m.slotSig=m.slotSig or mailSlotSig(char,m); seen[fp]={exp=now+31*86400,base=baseFp,ord=maxOcc+1,batchCount=inInbox+consumedInCache}; m.fingerprint=fp; ws3.mailCache[index]=m
        end
    end
end
local function sellerMailCleared(p)
    local char=Store.CurrentCharAndEcon()
    local live=readMail(p.index,nil,true)
    if live and mailFingerprint(char,live,1)==p.base and (tonumber(live.money) or 0)<=0 then return true end
    local count=_G.GetInboxNumItems and _G.GetInboxNumItems()
    if hasSecret(count) or not tonumber(count) then return false end
    local cashSlots=0
    for index=1,tonumber(count) do
        local m=readMail(index,nil,true)
        if not m then return false end
        if mailFingerprint(char,m,1)==p.base and mailCollectable(m) then cashSlots=cashSlots+1 end
    end
    return cashSlots<p.cashSlots
end
local function confirmSellerMail(direct,beforeCall)
    local current=money()
    local i=1
    while i<=#ws3.pendingSellerMail do
        local p=ws3.pendingSellerMail[i]
        local baseline=p==direct and beforeCall or p.before
        local collected=p==direct and current-beforeCall>=p.cash
        if nowSec()-p.at>30 then p.m.pendingCash=nil; table.remove(ws3.pendingSellerMail,i)
        elseif current-baseline<p.cash or (not collected and not sellerMailCleared(p)) then i=i+1
        else
            table.remove(ws3.pendingSellerMail,i); p.m.pendingCash=nil
            for _,other in ipairs(ws3.pendingSellerMail) do
                other.before=math.max(other.before,baseline+p.cash)
                if other.base==p.base then other.cashSlots=math.max(0,other.cashSlots-1) end
            end
            local row=append("AH_SELL",p.id,p.qty,p.unit,p.cash,"Auction House",p.extra)
            if row then
                ws3.lastMoney=current
                if ws3.lootSession then ws3.lootSession.suppressMoney=true end
                local m=p.m; m.consumed=true; m.consumedOrder=(Capture._mailConsumedSeq or 0)+1; Capture._mailConsumedSeq=m.consumedOrder
                m.fingerprint=p.fp
                db().seenMail[p.fp]={exp=nowSec()+31*86400,base=p.base,ord=p.ord,batchCount=p.batchCount}
                local sellChar=Store.CurrentCharAndEcon()
                local settledSold=false
                local arrivedTs=p.mailArrivedAt or (p.m and p.m.mailArrivedAt) or row.time or nowSec()
                if p.id and p.id>0 and ns.Inventory and ns.Inventory.OnAuctionSettled then
                    local chg=ns.Inventory.OnAuctionSettled(sellChar,p.id,p.qty,"AH_SELL",arrivedTs)
                    settledSold=(chg==true)
                end
                if ns.Inventory and ns.Inventory.DeductAHMailGold then
                    ns.Inventory.DeductAHMailGold(sellChar,p.cash,p.id,p.qty,{preSnapshot=(not settledSold),arrivedAt=arrivedTs})
                end
            end
        end
    end
end
local stageIncomingMail
do
    local function isPlayerItemMail(m,resolvedID)
        if not m or m.subjectPending or isRetrievingText(m.subject) then return false end
        if mailCollectable(m) then return false end
        if m.invoiceType=="buyer" or m.invoiceType=="seller" or m.invoiceType=="seller_temp_invoice" then return false end
        if (tonumber(m.cod) or 0)>0 then return false end
        if m.wasReturned==true or m.wasReturned==1 then return false end
        if m.isGM==true or m.isGM==1 then return false end
        if m.canReply==false or m.canReply==0 then return false end
        if type(m.sender)~="string" then return false end
        local sTrim=m.sender:match("^%s*(.-)%s*$") or ""
        if sTrim=="" or sTrim:lower()=="auction house" then return false end
        if ownAlt(sTrim)~=nil then return false end
        if next(m.items or {})==nil and (tonumber(m.attachedID) or tonumber(resolvedID) or 0)<=0 then return false end
        return true
    end
    stageIncomingMail=function(index,subIndex,beforeMoney)
        local live=readMail(index,subIndex)
        local cached=ws3.mailCache[tonumber(index)]
        local m=live
        local usedCached=false
        if not m or (m.invoiceType~="buyer" and (tonumber(m.money) or 0)<=0 and (tonumber(m.cod) or 0)<=0 and (tonumber(m.attachedID) or 0)<=0 and next(m.items or {})==nil and cached and ((tonumber(cached.money) or 0)>0 or (tonumber(cached.cod) or 0)>0 or cached.invoiceType=="buyer" or (isPlayerItemMail(cached) and (not m or (m.sender==cached.sender and m.subject==cached.subject))))) then
            if cached then m=cached; usedCached=true end
        end
        if not m then return end
        if m.invoiceType=="seller" or m.invoiceType=="seller_temp_invoice" then return end
        local id=tonumber(m.attachedID) or Store.ResolveItemIDByName(Store.CurrentCharAndEcon(),m.attachedName or m.itemName)
        local isBuyer=m.invoiceType=="buyer"
        if isBuyer and id and id>0 then
            local qty=math.max(1,posNum(m.count,m.attachedCount) or 1)
            local amount=posNum(m.bid,m.buyout) or 0
            local now=nowSec()
            local idxNum=tonumber(index) or 0
            local inboxNum=_G.GetInboxNumItems and _G.GetInboxNumItems()
            inboxNum=(not hasSecret(inboxNum) and tonumber(inboxNum)) or 0
            -- Build stable instance key excluding mutable wasRead/daysLeft so retries of the same slot dedupe cleanly.
            local stableSig=table.concat({tostring(m.sender or ""),tostring(m.subject or ""),tostring(id),tostring(qty),tostring(amount),tostring(m.player or "")},"|")
            local instanceKey=tostring(idxNum)..":"..tostring(inboxNum)..":"..stableSig
            local bi=1
            while bi<=#ws3.pendingBuyerInvoices do
                if now-(ws3.pendingBuyerInvoices[bi].at or 0)>30 then table.remove(ws3.pendingBuyerInvoices,bi) else bi=bi+1 end
            end
            for _,existing in ipairs(ws3.pendingBuyerInvoices) do
                if existing.instanceKey==instanceKey and now-(existing.at or 0)<=15 then return end
            end
            local bLink,bName,bVar=Capture._h.resolveVariant(id,m.attachedLink,m.attachedName or m.itemName,nil)
            ws3.buyerInvoiceSeq=(ws3.buyerInvoiceSeq or 0)+1
            ws3.pendingBuyerInvoices[#ws3.pendingBuyerInvoices+1]={
                seq=ws3.buyerInvoiceSeq, instanceKey=instanceKey, index=idxNum,
                id=id, qty=qty, amount=amount, seller=m.player,
                itemLink=bLink, itemName=bName, variant=bVar,
                before=itemCount(id), at=now,
            }
            while #ws3.pendingBuyerInvoices>32 do table.remove(ws3.pendingBuyerInvoices,1) end
            return
        end
        local moneyValue=tonumber(m.money) or 0; local cod=tonumber(m.cod) or 0
        local playerItem=isPlayerItemMail(m,id)
        if moneyValue<=0 and cod<=0 and not playerItem then return end
        local itemsList,beforeItemsByID={},{}
        local hasSubSlot=(subIndex~=nil and tonumber(subIndex)~=nil and not usedCached)
        if playerItem and cod<=0 then
            if hasSubSlot and id and id>0 then
                local qQty=math.max(1,posNum(m.attachedCount,m.count) or 1)
                if qQty>0 then
                    itemsList[1]={itemID=id,qty=qQty,name=m.attachedName,recorded=0}
                    beforeItemsByID[id]=itemCount(id)
                end
            else
                local nameByID={}
                if type(m.itemIDs)=="table" then
                    for nm,iid in pairs(m.itemIDs) do
                        local nid=tonumber(iid)
                        if nid and nid>0 and type(nm)=="string" and nm~="" then nameByID[nid]=nm end
                    end
                end
                for sid,q in pairs(m.items or {}) do
                    local nid=tonumber(sid)
                    local nq=tonumber(q) or 0
                    if nid and nid>0 and nq>0 then
                        itemsList[#itemsList+1]={itemID=nid,qty=nq,name=nameByID[nid],recorded=0}
                        if beforeItemsByID[nid]==nil then beforeItemsByID[nid]=itemCount(nid) end
                    end
                end
                if #itemsList>1 then
                    table.sort(itemsList,function(a,b) return a.itemID<b.itemID end)
                elseif #itemsList==0 and id and id>0 then
                    local qQty=math.max(1,posNum(m.attachedCount,m.count) or 1)
                    if qQty>0 then
                        itemsList[1]={itemID=id,qty=qQty,name=m.attachedName,recorded=0}
                        beforeItemsByID[id]=itemCount(id)
                    end
                end
            end
        end
        local subjClean=nil
        if type(m.subject)=="string" and not m.subjectPending and not isRetrievingText(m.subject) then
            local sTrim=m.subject:match("^%s*(.-)%s*$")
            if sTrim and sTrim~="" then subjClean=sTrim end
        end
        local now=nowSec(); local q=ws3.pendingMailTakeQueue
        local qi=1
        while qi<=#q do if now-(q[qi].at or 0)>15 then table.remove(q,qi) else qi=qi+1 end end
        local idxNum=tonumber(index)
        local inboxNum=_G.GetInboxNumItems and _G.GetInboxNumItems()
        inboxNum=(not hasSecret(inboxNum) and tonumber(inboxNum)) or 0
        local matchedEntry=nil
        for k=#q,1,-1 do
            local cand=q[k]
            if cand and cand.index==idxNum and cand.inboxNum==inboxNum and cand.sender==m.sender and cand.rawSubject==m.subject and cand.cod==cod and now-(cand.at or 0)<15 then
                local itemsCompatible=true
                if not hasSubSlot and #itemsList>0 and cand.fromFullScan and cand.itemsList and #cand.itemsList>0 then
                    local byID={}
                    for _,oldIt in ipairs(cand.itemsList) do byID[oldIt.itemID]=oldIt.qty end
                    for _,newIt in ipairs(itemsList) do
                        if not byID[newIt.itemID] or newIt.qty>byID[newIt.itemID] then itemsCompatible=false; break end
                    end
                end
                if itemsCompatible then matchedEntry=cand; break end
            end
        end
        if matchedEntry then
            if moneyValue>0 and not matchedEntry.moneyDone and (matchedEntry.money or 0)<=0 then
                matchedEntry.money=moneyValue
                matchedEntry.before=beforeMoney or money()
            end
            if cod>0 and id and not matchedEntry.id then
                matchedEntry.id=id
                matchedEntry.qty=math.max(1,posNum(m.attachedCount,m.count) or 1)
                matchedEntry.beforeItems=itemCount(id)
            end
            if playerItem and cod<=0 and #itemsList>0 then
                matchedEntry.isPlayerItemMail=true
                matchedEntry.itemsList=matchedEntry.itemsList or {}
                matchedEntry.beforeItemsByID=matchedEntry.beforeItemsByID or {}
                if not matchedEntry.fromFullScan then
                    if not hasSubSlot then
                        local byID={}
                        for _,oldIt in ipairs(matchedEntry.itemsList) do byID[oldIt.itemID]=oldIt end
                        for _,newIt in ipairs(itemsList) do
                            local cur=byID[newIt.itemID]
                            if cur then
                                if newIt.qty>cur.qty then cur.qty=newIt.qty end
                            else
                                matchedEntry.itemsList[#matchedEntry.itemsList+1]=newIt
                                if matchedEntry.beforeItemsByID[newIt.itemID]==nil then
                                    matchedEntry.beforeItemsByID[newIt.itemID]=beforeItemsByID[newIt.itemID]
                                end
                            end
                        end
                        matchedEntry.fromFullScan=true
                    else
                        local slotKey=tonumber(subIndex)
                        matchedEntry.subSlots=matchedEntry.subSlots or {}
                        if slotKey and not matchedEntry.subSlots[slotKey] then
                            matchedEntry.subSlots[slotKey]=true
                            local newIt=itemsList[1]
                            if newIt then
                                local foundIt=nil
                                for _,oldIt in ipairs(matchedEntry.itemsList) do
                                    if oldIt.itemID==newIt.itemID then foundIt=oldIt; break end
                                end
                                if foundIt then foundIt.qty=foundIt.qty+newIt.qty
                                else
                                    matchedEntry.itemsList[#matchedEntry.itemsList+1]=newIt
                                    if matchedEntry.beforeItemsByID[newIt.itemID]==nil then
                                        matchedEntry.beforeItemsByID[newIt.itemID]=beforeItemsByID[newIt.itemID]
                                    end
                                end
                            end
                        end
                    end
                end
            end
            return
        end
        local subSlots=nil
        if hasSubSlot and tonumber(subIndex) then subSlots={[tonumber(subIndex)]=true} end
        local entry={
            index=idxNum,inboxNum=inboxNum,sender=m.sender,rawSubject=m.subject,subject=subjClean,
            id=id,qty=math.max(1,posNum(m.attachedCount,m.count) or 1),
            cod=cod,money=moneyValue,moneyDone=false,
            before=beforeMoney or money(),
            beforeItems=id and itemCount(id) or 0,
            isPlayerItemMail=playerItem and cod<=0 and #itemsList>0,
            itemsList=itemsList,beforeItemsByID=beforeItemsByID,
            fromFullScan=(not hasSubSlot and #itemsList>0),subSlots=subSlots,
            invoiceType=m.invoiceType,at=now,
        }
        q[#q+1]=entry
        while #q>ws3.maxPendingMailTake do table.remove(q,1) end
    end
end
local function confirmBuyerInvoices()
    local now=nowSec()
    local idx=1
    local touchedDays=nil
    while idx<=#ws3.pendingBuyerInvoices do
        local p=ws3.pendingBuyerInvoices[idx]
        if not p or now-(p.at or 0)>30 then
            table.remove(ws3.pendingBuyerInvoices,idx)
        else
            local gained=math.max(0,itemCount(p.id)-(p.before or 0))
            if gained>=p.qty then
                table.remove(ws3.pendingBuyerInvoices,idx)
                for _,other in ipairs(ws3.pendingBuyerInvoices) do
                    if other.id==p.id then
                        other.before=math.max(other.before or 0,(p.before or 0)+p.qty)
                    end
                end
                local char=Store.CurrentCharAndEcon(); local found
                local daysTbl=Store.db and Store.db.days or {}
                local fromDay=Store.DayKey((p.at or now)-172800)
                local toDay=Store.DayKey((p.at or now)+86400)
                Store.IterDays(fromDay,toDay,function(dayKey,rows)
                    local day=daysTbl[dayKey]
                    for _,row in ipairs(rows or {}) do
                        if row.char==char and row.type=="AH_BUY" and row.itemID==p.id and row.qty==p.qty and math.abs(math.abs(row.total or 0)-p.amount)<=1 and math.abs((row.time or 0)-p.at)<=86400 and not (row.extra and row.extra.seller) then
                            found={row=row,dayKey=dayKey,packed=(type(day)=="table" and day.s~=nil),rows=rows}; return false
                        end
                    end
                end,{desc=true})
                if found then
                    found.row.extra=found.row.extra or {}; found.row.extra.seller=p.seller; found.row.extra.counterparty=p.seller
                    if p.itemLink and not found.row.extra.itemLink then found.row.extra.itemLink=p.itemLink end
                    if p.itemName and not found.row.extra.itemName then found.row.extra.itemName=p.itemName end
                    if p.itemName and not found.row.extra.name then found.row.extra.name=p.itemName end
                    if p.variant and not found.row.extra.variant then found.row.extra.variant=p.variant end
                    if found.packed and daysTbl[found.dayKey] then
                        local day=daysTbl[found.dayKey]
                        day.r=found.rows; day.s=nil
                    end
                    touchedDays=touchedDays or {}
                    touchedDays[found.dayKey]=true
                    local meta=Store.db and Store.db.itemStats and Store.db.itemStats[found.row.econ] and Store.db.itemStats[found.row.econ][p.id]
                    if meta and meta.lastBuyTs==found.row.time then meta.lastBuyFrom=p.seller end
                else
                    local matchedBid,matchedBidRow
                    for bi=#ws3.recentAHBids,1,-1 do
                        local b=ws3.recentAHBids[bi]
                        if now-(b.at or 0)>172800 then table.remove(ws3.recentAHBids,bi)
                        elseif b.itemID==p.id and b.qty==p.qty and math.abs((b.amount or 0)-p.amount)<=1 then
                            matchedBid=table.remove(ws3.recentAHBids,bi); break
                        end
                    end
                    Store.IterDays(fromDay,toDay,function(dayKey,rows)
                        local day=daysTbl[dayKey]
                        for _,row in ipairs(rows or {}) do
                            if row.char==char and row.type=="AH_BID" and row.itemID==p.id and row.qty==p.qty and math.abs(math.abs(row.total or 0)-p.amount)<=1 and math.abs((row.time or 0)-p.at)<=172800 and not (row.extra and row.extra.won) then
                                matchedBidRow={row=row,dayKey=dayKey,packed=(type(day)=="table" and day.s~=nil),rows=rows}; return false
                            end
                        end
                    end,{desc=true})
                    if matchedBid or matchedBidRow then
                        local bidAid=matchedBid and matchedBid.auctionID or (matchedBidRow and matchedBidRow.row.extra and matchedBidRow.row.extra.auctionID)
                        if matchedBidRow then
                            matchedBidRow.row.extra=matchedBidRow.row.extra or {}; matchedBidRow.row.extra.won=true
                            if matchedBidRow.packed and daysTbl[matchedBidRow.dayKey] then
                                local day=daysTbl[matchedBidRow.dayKey]
                                day.r=matchedBidRow.rows; day.s=nil
                            end
                            touchedDays=touchedDays or {}
                            touchedDays[matchedBidRow.dayKey]=true
                        end
                        if p.amount>0 then
                            local invLink,invName,invVar=Capture._h.resolveVariant(p.id,p.itemLink or (matchedBid and matchedBid.itemLink),p.itemName or (matchedBid and matchedBid.itemName),matchedBid and matchedBid.itemKey)
                            Store.Append({type="AH_BUY",char=char,itemID=p.id,qty=p.qty,unit=math.floor(p.amount/math.max(1,p.qty)+0.5),total=-p.amount,time=p.at,where="Auction House Mail",extra={seller=p.seller,counterparty=p.seller,fromBid=true,auctionID=bidAid,itemLink=invLink,itemName=invName,name=invName,variant=invVar},skipRecon=true})
                        end
                    elseif p.amount>0 then
                        local invLink,invName,invVar=Capture._h.resolveVariant(p.id,p.itemLink,p.itemName,nil)
                        Store.Append({type="AH_BUY",char=char,itemID=p.id,qty=p.qty,unit=math.floor(p.amount/math.max(1,p.qty)+0.5),total=-p.amount,time=p.at,where="Auction House Mail",extra={seller=p.seller,counterparty=p.seller,nonCash=true,offlineInvoice=true,itemLink=invLink,itemName=invName,name=invName,variant=invVar},skipRecon=true})
                    end
                end
            else
                idx=idx+1
            end
        end
    end
    if touchedDays and Store.InvalidateDayCache then
        for dayKey in pairs(touchedDays) do
            Store.InvalidateDayCache(dayKey)
        end
    end
end
local function parseOutbidSubject(subject)
    if type(subject)~="string" or subject=="" then return false,nil end
    local subLow=string.lower(subject)
    local tmpl=_G.AUCTION_OUTBID_MAIL_SUBJECT
    if not hasSecret(tmpl) and type(tmpl)=="string" and tmpl~="" then
        local rawPrefix=tmpl:match("^(.-)%%s") or tmpl
        local lowPrefix=string.lower(rawPrefix):gsub("%s+$","")
        if lowPrefix~="" and subLow:find(lowPrefix,1,true) then
            local tail=subject:sub(#rawPrefix+1):gsub("^%s+",""):gsub("%s+$","")
            return true,(tail~="" and tail or nil)
        end
    end
    local pos=subLow:find("outbid",1,true)
    if pos then
        local tail=subject:match(":%s*(.+)$")
        if tail then tail=tail:gsub("%s+$","") end
        return true,(tail and tail~="" and tail or nil)
    end
    return false,nil
end
local function confirmIncomingMail()
    local q=ws3.pendingMailTakeQueue
    local now=nowSec()
    local i=1
    while i<=#q do
        local p=q[i]
        if not p or now-(p.at or 0)>15 then
            table.remove(q,i)
        else
            local curMoney=money()
            local delta=curMoney-(p.before or curMoney)
            local gained=p.id and math.max(0,itemCount(p.id)-(p.beforeItems or 0)) or 0
            if p.cod>0 then
                if delta<0 and gained>0 then
                    table.remove(q,i)
                    ws3.lastMoney=curMoney
                    if ws3.lootSession then ws3.lootSession.suppressMoney=true end
                    for _,other in ipairs(q) do
                        other.before=math.min(other.before or curMoney,(p.before or curMoney)-p.cod)
                        if other.id==p.id then other.beforeItems=math.max(other.beforeItems or 0,(p.beforeItems or 0)+gained) end
                        if other.beforeItemsByID and p.id and other.beforeItemsByID[p.id]~=nil then
                            other.beforeItemsByID[p.id]=math.max(other.beforeItemsByID[p.id] or 0,(p.beforeItems or 0)+gained)
                        end
                    end
                    append("COD_BUY",p.id,gained,math.floor(p.cod/math.max(1,gained)+0.5),-p.cod,"Mail",{seller=p.sender,counterparty=p.sender})
                else
                    i=i+1
                end
            else
                if p.money>0 and not p.moneyDone and delta>=p.money then
                    p.moneyDone=true
                    ws3.lastMoney=curMoney
                    if ws3.lootSession then ws3.lootSession.suppressMoney=true end
                    for _,other in ipairs(q) do
                        if other~=p then
                            other.before=math.max(other.before or 0,(p.before or 0)+p.money)
                        end
                    end
                    local isOutbid,outbidName=parseOutbidSubject(p.subject)
                    local subj=string.lower(p.subject or "")
                    local curChar=Store.CurrentCharAndEcon()
                    local expectations=ensureTable(db().stats,"codExpectations")
                    local buyerKey=ownAlt(p.sender) or (type(p.sender)=="string" and p.sender:lower())
                    local matchedCodIdx
                    for ei,entry in ipairs(expectations) do
                        if entry.sellerChar==curChar and entry.recipient==buyerKey and entry.cod==p.money then
                            matchedCodIdx=ei; break
                        end
                    end
                    local isCodSubject=false
                    if not matchedCodIdx and subj~="" then
                        local rawFmt=_G.COD_PAYMENT
                        if type(rawFmt)=="string" and not hasSecret(rawFmt) and rawFmt~="" then
                            local prefix=string.lower(rawFmt):match("^(.-)%%s") or string.lower(rawFmt)
                            prefix=prefix:match("^%s*(.-)%s*$") or ""
                            if prefix~="" and subj:sub(1,#prefix)==prefix then isCodSubject=true end
                        end
                        if not isCodSubject and (subj:match("^cod%s+payment") or subj:match("^cod:")) then
                            isCodSubject=true
                        end
                    end
                    if isOutbid then
                        local oid=outbidName and Store.ResolveItemIDByName(curChar,outbidName) or 0
                        append("AH_OUTBID",oid,1,p.money,p.money,"Auction House",{subject=p.subject,name=outbidName})
                    elseif matchedCodIdx or isCodSubject then
                        local matched=matchedCodIdx and table.remove(expectations,matchedCodIdx) or nil
                        if matched then
                            local quantity=0; for _,it in ipairs(matched.items) do quantity=quantity+it.qty end
                            local remaining=p.money
                            for mi,it in ipairs(matched.items) do
                                local proceeds=mi==#matched.items and remaining or math.floor(p.money*it.qty/math.max(1,quantity))
                                remaining=remaining-proceeds
                                append("COD_SELL",it.itemID,it.qty,math.floor(proceeds/math.max(1,it.qty)+0.5),proceeds,"Mail",{buyer=p.sender,counterparty=p.sender,mailSubject=p.subject})
                            end
                        else append("COD_SELL",p.id or 0,p.qty,math.floor(p.money/math.max(1,p.qty)+0.5),p.money,"Mail",{buyer=p.sender,counterparty=p.sender,mailSubject=p.subject}) end
                    else
                        local ownChar=ownAlt(p.sender); local internal=ownChar~=nil
                        append("MONEY_TRANSFER",0,0,0,p.money,"Mail",{counterparty=p.sender,direction="in",internal=internal,pairKey=internal and pairForIncoming(p.sender,p.money) or nil,mailSubject=p.subject})
                        if (p.money or 0)>0 and ns.Inventory and ns.Inventory.DeductMailGold then
                            ns.Inventory.DeductMailGold(curChar,p.money)
                        end
                        if internal and (p.money or 0)>0 and ns.Inventory and ns.Inventory.ReceiveTransitMoney then
                            ns.Inventory.ReceiveTransitMoney(curChar,p.money,ownChar)
                        end
                    end
                end
                local itemsDone=true
                if p.isPlayerItemMail and p.itemsList and #p.itemsList>0 then
                    for _,it in ipairs(p.itemsList) do
                        local baseCount=(p.beforeItemsByID and p.beforeItemsByID[it.itemID]) or 0
                        local itemGained=math.max(0,itemCount(it.itemID)-baseCount)
                        local rec=it.recorded or 0
                        local itemDelta=math.min(it.qty-rec,itemGained-rec)
                        if itemDelta>0 then
                            rec=rec+itemDelta
                            it.recorded=rec
                            append("MAIL_ITEM",it.itemID,itemDelta,0,0,"Mail",{counterparty=p.sender,direction="in",mailSubject=p.subject,nonCash=true})
                            for _,other in ipairs(q) do
                                if other~=p then
                                    if other.beforeItemsByID and other.beforeItemsByID[it.itemID]~=nil then
                                        other.beforeItemsByID[it.itemID]=math.max(other.beforeItemsByID[it.itemID] or 0,baseCount+rec)
                                    end
                                    if other.id==it.itemID then
                                        other.beforeItems=math.max(other.beforeItems or 0,baseCount+rec)
                                    end
                                end
                            end
                        end
                        if (it.recorded or 0)<it.qty then itemsDone=false end
                    end
                end
                local cashDone=(p.money<=0) or (p.moneyDone==true)
                if cashDone and itemsDone then
                    table.remove(q,i)
                else
                    i=i+1
                end
            end
        end
    end
end
Capture._confirmMail=function(attempt,beforeCall) if ready() then confirmSellerMail(attempt,beforeCall); confirmIncomingMail() end end
Capture._preTakeMail=function(index,subIndex,beforeMoney)
    if not ready() or hasSecret(index,subIndex) then return end
    Store.ProbeLog("MAIL","prehook take index="..tostring(index))
    confirmSellerMail()
    Capture._sellerMailAttempt=nil
    local prevMoney=beforeMoney or money()
    local collectedDelta=math.max(0,money()-prevMoney)
    stageIncomingMail(index,subIndex,prevMoney)
    safeCall("MAIL",Capture.InspectAndRecordMail,index,subIndex,collectedDelta)
    for _,p in ipairs(ws3.pendingSellerMail) do
        if p.m==ws3.mailCache[tonumber(index)] then p.before=prevMoney; Capture._sellerMailAttempt=p; break end
    end
end
Capture._preDeleteMail=function(index)
    Capture._standaloneMailAction=true
    if not ready() or hasSecret(index) then return end
    Store.ProbeLog("MAIL","prehook delete index="..tostring(index))
    -- An already empty invoice is retrieval evidence, even before a deferred open scan.
    local live=readMail(tonumber(index)) or ws3.mailCache[tonumber(index)]
    if live and mailEmptyShell(live) then
        local char=Store.CurrentCharAndEcon(); local base=mailFingerprint(char,live,1)
        local oldest
        for _,entry in pairs(db().seenMail or {}) do
            if type(entry)=="table" and entry.base==base and not entry.gone and (not oldest or (entry.ord or 1)<(oldest.ord or 1)) then oldest=entry end
        end
        if oldest then oldest.gone=true; oldest.shell=true end
    end
    safeCall("MAIL",function(idx) lastDeletedMailIndex=tonumber(idx); Capture.InspectAndRecordMail(idx) end,index)
end
Capture._preReturnMail=function(index)
    if not ready() or hasSecret(index) then return end
    local idx=tonumber(index)
    if not idx then return end
    Store.ProbeLog("MAIL","prehook return index="..tostring(idx))
    local live=ws3.mailCache[idx] or readMail(idx)
    if not live or (tonumber(live.cod) or 0)>0 then return end
    local toChar=ownAlt(live.sender)
    if not toChar then return end
    local nameByID={}
    if type(live.itemIDs)=="table" then
        for nm,iid in pairs(live.itemIDs) do
            local nid=tonumber(iid)
            if nid and nid>0 and type(nm)=="string" and nm~="" then nameByID[nid]=nm end
        end
    end
    local items={}
    if type(live.items)=="table" then
        for k,v in pairs(live.items) do
            if type(v)=="table" then
                local id=tonumber(v.itemID or v.id)
                local qty=tonumber(v.qty or v.count) or 0
                local nm=(type(v.name)=="string" and v.name~="" and v.name) or (id and nameByID[id]) or nil
                if id and id>0 and qty>0 then items[#items+1]={itemID=id,qty=qty,name=nm} end
            else
                local id=tonumber(k)
                local qty=tonumber(v) or 0
                if id and id>0 and qty>0 then items[#items+1]={itemID=id,qty=qty,name=nameByID[id]} end
            end
        end
    end
    if #items==0 and tonumber(live.attachedID) and tonumber(live.attachedID)>0 then
        local aid=tonumber(live.attachedID)
        local qty=math.max(1,posNum(live.attachedQty,live.attachedCount,live.count) or 1)
        local nm=(type(live.attachedName)=="string" and live.attachedName~="" and live.attachedName) or nameByID[aid] or nil
        if qty>0 then items[1]={itemID=aid,qty=qty,name=nm} end
    end
    local moneyVal=tonumber(live.money) or 0
    if #items>0 or moneyVal>0 then
        local p={toChar=toChar,items=items,money=moneyVal,at=nowSec()}
        ws3.pendingReturnMail=p
        after(30,function() if ws3.pendingReturnMail==p then ws3.pendingReturnMail=nil end end)
    end
end
cacheMail=function(identityOnly,rejectEmpty)
    if not _G.GetInboxNumItems then return end
    local count,total=_G.GetInboxNumItems()
    if hasSecret(count,total) or count==nil then return end
    count=tonumber(count) or 0
    if count==0 and (rejectEmpty or (tonumber(total) or 0)>0) then return end
    local prevIndices={}
    for idx in pairs(ws3.mailCache) do if type(idx)=="number" then prevIndices[#prevIndices+1]=idx end end
    table.sort(prevIndices)
    local prevList={}
    local prevByBase={}
    local prevShells={}
    for _,idx in ipairs(prevIndices) do
        local pm=ws3.mailCache[idx]
        if pm then
            pm._prevIdx=idx
            prevList[#prevList+1]=pm
            if pm.baseFp then
                if pm.consumed or mailCollectable(pm) then
                    prevByBase[pm.baseFp]=(prevByBase[pm.baseFp] or 0)+1
                elseif mailEmptyShell(pm) then
                    prevShells[pm.baseFp]=(prevShells[pm.baseFp] or 0)+1
                end
            end
        end
    end
    local new={}; local newList={}; local char=Store.CurrentCharAndEcon(); local now=nowSec()
    local seen=db() and db().seenMail
    local rawTotalIdentical={}
    local newShells={}
    local hasUnreadable=false
    local hasSubjectPending=false
    local totalNum=tonumber(total) or count
    local ownership={names={},items={},itemIDs={},inboxPlayerMoney=0,inboxAHSellerMoney=0,ahSellerQty={},ahSellerGoldByItem={},ahSellerUnresolvedGold=0,ahSellerMailEntries={},ahReturnMail={},ahExpiredMail={},ahCanceledMail={},visibleInbox=count,totalInbox=totalNum,paginated=(totalNum>count)}; local ownershipComplete=true; local ownershipRecords={}
    for i=1,count do
        local m=readMail(i,nil,identityOnly)
        if not m then
            hasUnreadable=true
            if ws3.mailCache[i] then
                -- Preserve previous cached slot state while header/invoice data is temporarily retrieving!
                m=ws3.mailCache[i]
                if m.baseFp then
                    if m.consumed or mailCollectable(m) then rawTotalIdentical[m.baseFp]=(rawTotalIdentical[m.baseFp] or 0)+1
                    elseif mailEmptyShell(m) then newShells[m.baseFp]=(newShells[m.baseFp] or 0)+1 end
                end
                new[i]=m; newList[#newList+1]=m
            end
        else
            local codNum=tonumber(m.cod)
            local moneyNum=tonumber(m.money) or 0
            local daysNum=tonumber(m.daysLeft)
            local mailAgeSec=(daysNum~=nil and daysNum==daysNum and daysNum<30) and math.max(0,(30-daysNum)*86400) or 0
            local withinLotWindow=(daysNum==nil or mailAgeSec<=53*3600)
            local mArrived=tonumber(m.mailArrivedAt) or ((daysNum~=nil and daysNum==daysNum and daysNum<30) and math.floor(now-mailAgeSec) or now)
            if (m.hasItem==true or (tonumber(m.hasItem) or 0)>0) and (not next(m.items or {}) or codNum==nil) then ownershipComplete=false end
            if (m.invoiceType=="seller" or m.invoiceType=="seller_temp_invoice") and moneyNum>0 and (codNum==nil or codNum==0) then
                ownership.inboxAHSellerMoney=ownership.inboxAHSellerMoney+moneyNum
                local sName=(type(m.itemName)=="string" and not isRetrievingText(m.itemName)) and (m.itemName:match("^%s*(.-)%s*$") or "") or ""
                if sName=="" then
                    local parsed=parseSoldSubject(m.subject)
                    if parsed and parsed~="" then sName=parsed end
                end
                local sID=(sName~="" and Store.ResolveItemIDByName) and Store.ResolveItemIDByName(char,sName) or 0
                if (not sID or sID<=0) and sName~="" then
                    local stripped=sName:match("^(.-)%s*%((%d+)%)%s*$") or sName:match("^(.-)%s+[xX](%d+)%s*$")
                    if stripped then
                        stripped=stripped:gsub("%s+$","")
                        if stripped~="" and stripped~=sName and Store.ResolveItemIDByName then
                            local rid=Store.ResolveItemIDByName(char,stripped)
                            if rid and rid>0 then sID=rid end
                        end
                    end
                end
                if (not sID or sID<=0) and Store.ResolveItemIDByName then
                    local subjNm=parseSoldSubject(m.subject)
                    if subjNm and subjNm~="" and subjNm~=sName then
                        local sid=Store.ResolveItemIDByName(char,subjNm)
                        if sid and sid>0 then sID=sid end
                    end
                end
                local resolvedID=(sID and sID>0) and sID or 0
                if resolvedID>0 then
                    ownership.ahSellerGoldByItem[resolvedID]=(ownership.ahSellerGoldByItem[resolvedID] or 0)+moneyNum
                    if withinLotWindow then
                        local sq=math.max(1,posNum(m.count,m.attachedCount) or 1)
                        ownership.ahSellerQty[resolvedID]=(ownership.ahSellerQty[resolvedID] or 0)+sq
                    end
                else
                    ownership.ahSellerUnresolvedGold=ownership.ahSellerUnresolvedGold+moneyNum
                end
                ownership.ahSellerMailEntries[#ownership.ahSellerMailEntries+1]={itemID=resolvedID,money=moneyNum,arrivedAt=mArrived}
            elseif moneyNum>0 and codNum~=nil and codNum==0
                and (m.invoiceType==nil or m.invoiceType=="")
                and m.sender~="Auction House"
                and not parseOutbidSubject(m.subject) then
                ownership.inboxPlayerMoney=ownership.inboxPlayerMoney+moneyNum
            end
            if codNum~=nil and codNum<=0 then
                for id,qty in pairs(m.items or {}) do ownership.items[id]=(ownership.items[id] or 0)+qty end
                for name,qty in pairs(m.names or {}) do ownership.names[name]=(ownership.names[name] or 0)+qty end
                for name,id in pairs(m.itemIDs or {}) do ownership.itemIDs[name]=id end
                if withinLotWindow and not m.subjectPending and m.invoiceType~="seller" and m.invoiceType~="seller_temp_invoice" then
                    local subjRaw=type(m.subject)=="string" and m.subject or ""
                    local subjLow=string.lower(subjRaw)
                    local isAHSender=(m.sender=="Auction House") or (type(_G.AUCTION_HOUSE_MAIL_SENDER)=="string" and m.sender==_G.AUCTION_HOUSE_MAIL_SENDER)
                    local nonPlayerReturn=(m.wasReturned~=true and m.wasReturned~=1) and (m.sender==nil or m.sender=="" or m.canReply==false or m.canReply==0)
                    local isAHExp,isAHCan=false,false
                    if isAHSender then
                        if subjLow:find("expir",1,true)~=nil then isAHExp=true end
                        if subjLow:find("cancel",1,true)~=nil then isAHCan=true end
                    end
                    if not isAHExp and (isAHSender or nonPlayerReturn) and type(_G.AUCTION_EXPIRED_MAIL_SUBJECT)=="string" then
                        local ep=string.lower(_G.AUCTION_EXPIRED_MAIL_SUBJECT):match("^(.-)%%s") or string.lower(_G.AUCTION_EXPIRED_MAIL_SUBJECT)
                        if ep~="" and subjLow:sub(1,#ep)==ep then isAHExp=true end
                    end
                    if not isAHCan and (isAHSender or nonPlayerReturn) and type(_G.AUCTION_REMOVED_MAIL_SUBJECT)=="string" then
                        local rp=string.lower(_G.AUCTION_REMOVED_MAIL_SUBJECT):match("^(.-)%%s") or string.lower(_G.AUCTION_REMOVED_MAIL_SUBJECT)
                        if rp~="" and subjLow:sub(1,#rp)==rp then isAHCan=true end
                    end
                    if isAHExp or isAHCan then
                        local dstMap=isAHCan and ownership.ahCanceledMail or ownership.ahExpiredMail
                        if next(m.items or {})~=nil then
                            for id,qty in pairs(m.items) do
                                ownership.ahReturnMail[id]=(ownership.ahReturnMail[id] or 0)+qty
                                dstMap[id]=(dstMap[id] or 0)+qty
                            end
                        elseif tonumber(m.attachedID) and tonumber(m.attachedID)>0 then
                            local aid=tonumber(m.attachedID)
                            local rq=math.max(1,posNum(m.attachedCount,m.count) or 1)
                            ownership.ahReturnMail[aid]=(ownership.ahReturnMail[aid] or 0)+rq
                            dstMap[aid]=(dstMap[aid] or 0)+rq
                        end
                    end
                end
            end
            ownershipRecords[i]=m
            if m.subjectPending then
                hasSubjectPending=true
                local cached=ws3.mailCache[i]
                local cachedMatchesItem=cached and not cached.subjectPending
                    and cached.invoiceType~="seller" and cached.invoiceType~="seller_temp_invoice"
                    and (tonumber(cached.money) or 0)==0
                    and cached.attachedID~=nil and cached.attachedID==m.attachedID
                if cachedMatchesItem then
                    if cached.baseFp then
                        if cached.consumed or mailCollectable(cached) then rawTotalIdentical[cached.baseFp]=(rawTotalIdentical[cached.baseFp] or 0)+1
                        elseif mailEmptyShell(cached) then newShells[cached.baseFp]=(newShells[cached.baseFp] or 0)+1 end
                    end
                    new[i]=cached; newList[#newList+1]=cached
                else
                    local baseFp=mailFingerprint(char,m,1); m.baseFp=baseFp; m.slotSig=mailSlotSig(char,m)
                    new[i]=m; newList[#newList+1]=m
                end
            else
                local baseFp=mailFingerprint(char,m,1); m.baseFp=baseFp; m.slotSig=mailSlotSig(char,m)
                if mailCollectable(m) then rawTotalIdentical[baseFp]=(rawTotalIdentical[baseFp] or 0)+1
                elseif mailEmptyShell(m) then newShells[baseFp]=(newShells[baseFp] or 0)+1 end
                new[i]=m; newList[#newList+1]=m
            end
        end
    end
    -- If any inbox slot is temporarily unreadable (`RETRIEVING_DATA` / secret / nil), do not overwrite `mailCache` or retire `seenMail` until headers settle!
    if hasUnreadable then return end
    local P,N=#prevList,#newList
    if P>0 and N>0 then
        local prevConsumedByBase={}
        for _,pm in ipairs(prevList) do
            if pm.consumed and pm.baseFp then
                prevConsumedByBase[pm.baseFp]=prevConsumedByBase[pm.baseFp] or {}
                prevConsumedByBase[pm.baseFp][#prevConsumedByBase[pm.baseFp]+1]=pm
            end
        end
        local settledMask={}
        for baseFp,cList in pairs(prevConsumedByBase) do
            local shellRise=math.max(0,(newShells[baseFp] or 0)-(prevShells[baseFp] or 0))
            local delta=math.max(shellRise,(prevByBase[baseFp] or 0)-(rawTotalIdentical[baseFp] or 0))
            delta=math.min(#cList,delta)
            if delta>0 then
                local marked=0
                -- 0) If a consumed slot turned into an empty shell in-place (money -> 0), mark that exact slot settled!
                if shellRise>0 then
                    for _,pm in ipairs(cList) do
                        local curAtIdx=new[pm._prevIdx]
                        if marked<delta and curAtIdx and curAtIdx.baseFp==baseFp and mailEmptyShell(curAtIdx) then
                            settledMask[pm]=true; marked=marked+1
                        end
                    end
                end
                -- 1) Next check if any consumed slot's fine-grained `slotSig` disappeared from `newList`!
                local newSigCounts={}
                for _,nm in ipairs(newList) do if nm.baseFp==baseFp and mailCollectable(nm) then newSigCounts[nm.slotSig]=(newSigCounts[nm.slotSig] or 0)+1 end end
                local prevUnconsumedSigs={}
                for _,pm in ipairs(prevList) do if not pm.consumed and pm.baseFp==baseFp and mailCollectable(pm) then prevUnconsumedSigs[pm.slotSig]=(prevUnconsumedSigs[pm.slotSig] or 0)+1 end end
                local availForConsumed={}
                for sig,cnt in pairs(newSigCounts) do availForConsumed[sig]=math.max(0,cnt-(prevUnconsumedSigs[sig] or 0)) end
                local distinctSigs=false
                local firstSig=cList[1] and cList[1].slotSig
                for k=2,#cList do if cList[k].slotSig~=firstSig then distinctSigs=true; break end end
                if distinctSigs then
                    for _,pm in ipairs(cList) do
                        if marked<delta and not settledMask[pm] and (availForConsumed[pm.slotSig] or 0)<=0 then
                            settledMask[pm]=true; marked=marked+1
                        elseif not settledMask[pm] and (availForConsumed[pm.slotSig] or 0)>0 then
                            availForConsumed[pm.slotSig]=availForConsumed[pm.slotSig]-1
                        end
                    end
                end
                -- 2) If all identical mails share identical `slotSig`, check `lastDeletedMailIndex`, else FIFO `consumedOrder` (earliest action settles first)!
                if marked<delta and lastDeletedMailIndex then
                    for _,pm in ipairs(cList) do
                        if marked<delta and not settledMask[pm] and pm._prevIdx==lastDeletedMailIndex then
                            settledMask[pm]=true; marked=marked+1
                        end
                    end
                end
                if marked<delta then
                    local ordered={}; for k,v in ipairs(cList) do ordered[k]=v end
                    table.sort(ordered,function(a,b) return (a.consumedOrder or 0)<(b.consumedOrder or 0) end)
                    for _,pm in ipairs(ordered) do
                        if marked<delta and not settledMask[pm] then settledMask[pm]=true; marked=marked+1 end
                    end
                end
            end
        end
        -- Filter out settled consumed slots from `prevSurvivors`, then align `prevSurvivors` 1-to-1 per `baseFp` with `newList`!
        local survivorsByBase={}
        for _,pm in ipairs(prevList) do
            if pm.baseFp and (pm.consumed or mailCollectable(pm)) and not settledMask[pm] then
                survivorsByBase[pm.baseFp]=survivorsByBase[pm.baseFp] or {}
                survivorsByBase[pm.baseFp][#survivorsByBase[pm.baseFp]+1]=pm
            end
        end
        for baseFp,surv in pairs(survivorsByBase) do
            local targets={}
            for _,nm in ipairs(newList) do if nm.baseFp==baseFp and mailCollectable(nm) then targets[#targets+1]=nm end end
            -- Exact order-preserving alignment (preferring matching `slotSig` when distinct, otherwise 1-to-1 positional among survivors!)
            local S,T=#surv,#targets
            if S==1 and T==1 then
                local pm,nm=surv[1],targets[1]
                if pm.consumed then nm.consumed=true; nm.fingerprint=pm.fingerprint; nm.consumedOrder=pm.consumedOrder end
                if pm.pendingCash then
                    nm.pendingCash=true
                    for _,p in ipairs(ws3.pendingSellerMail) do if p.m==pm then p.m=nm end end
                end
            elseif S>0 and T>0 then
                local allSameSig=true
                local sig0=surv[1] and surv[1].slotSig
                for i=1,S do if surv[i].slotSig~=sig0 then allSameSig=false; break end end
                if allSameSig then
                    for j=1,T do if targets[j].slotSig~=sig0 then allSameSig=false; break end end
                end
                if allSameSig then
                    local kMax=math.min(S,T)
                    for k=1,kMax do
                        if surv[k].consumed then targets[k].consumed=true; targets[k].fingerprint=surv[k].fingerprint; targets[k].consumedOrder=surv[k].consumedOrder end
                        if surv[k].pendingCash then
                            targets[k].pendingCash=true
                            for _,p in ipairs(ws3.pendingSellerMail) do if p.m==surv[k] then p.m=targets[k] end end
                        end
                    end
                else
                    local stride=T+2
                    local dp={}
                    for i=0,(S+2)*stride-1 do dp[i+1]=0 end
                    for i=S,1,-1 do
                        for j=T,1,-1 do
                            local at=i*stride+j+1
                            local best=math.max(dp[at+stride],dp[at+1])
                            local score=(surv[i].slotSig==targets[j].slotSig and 1001 or 1000)+dp[at+stride+1]
                            if score>best then best=score end
                            dp[at]=best
                        end
                    end
                    local i,j=1,1
                    while i<=S and j<=T do
                        local at=i*stride+j+1
                        local score=(surv[i].slotSig==targets[j].slotSig and 1001 or 1000)+dp[at+stride+1]
                        if dp[at]==score then
                            if surv[i].consumed then targets[j].consumed=true; targets[j].fingerprint=surv[i].fingerprint; targets[j].consumedOrder=surv[i].consumedOrder end
                            if surv[i].pendingCash then
                                targets[j].pendingCash=true
                                for _,p in ipairs(ws3.pendingSellerMail) do if p.m==surv[i] then p.m=targets[j] end end
                            end
                            i=i+1; j=j+1
                        elseif dp[at+stride]>=dp[at+1] then i=i+1 else j=j+1 end
                    end
                end
            end
        end
    end
    lastDeletedMailIndex=nil
    if seen then
        local activeConsumedFp={}
        for i=1,count do
            local m=new[i]
            if m and m.consumed and m.fingerprint then activeConsumedFp[m.fingerprint]=true end
        end
        local pendingByBase={}
        local shellGoneByBase={}
        for fpKey,entry in pairs(seen) do
            if type(entry)=="table" and (entry.exp or 0)>now and entry.base then
                if not entry.gone then
                    pendingByBase[entry.base]=pendingByBase[entry.base] or {}
                    pendingByBase[entry.base][#pendingByBase[entry.base]+1]={key=fpKey,entry=entry}
                elseif entry.shell then
                    shellGoneByBase[entry.base]=shellGoneByBase[entry.base] or {}
                    shellGoneByBase[entry.base][#shellGoneByBase[entry.base]+1]=entry
                end
            end
        end
        -- If empty shells themselves were later deleted (`shells < #shellGone`), clear excess `.shell` flags so future shells aren't undercounted!
        for baseFp,sList in pairs(shellGoneByBase) do
            local isSellerBase=baseFp:find("|6:seller|",1,true)~=nil or baseFp:find("|19:seller_temp_invoice|",1,true)~=nil
            if not hasSubjectPending or isSellerBase then
                local curShells=newShells[baseFp] or 0
                for idx=curShells+1,#sList do sList[idx].shell=nil end
            end
        end
        for baseFp,list in pairs(pendingByBase) do
            local isSellerBase=baseFp:find("|6:seller|",1,true)~=nil or baseFp:find("|19:seller_temp_invoice|",1,true)~=nil
            if not hasSubjectPending or isSellerBase then
                table.sort(list,function(a,b) return (a.entry.ord or 0)<(b.entry.ord or 0) end)
                local raw=rawTotalIdentical[baseFp] or 0
                local shells=newShells[baseFp] or 0
                local priorShellGone=math.min(shells,#(shellGoneByBase[baseFp] or {}))
                local maxBatch=0
                for _,item in ipairs(list) do maxBatch=math.max(maxBatch,item.entry.batchCount or item.entry.initCount or 1) end
                -- Every new empty shell (`shells - priorShellGone`) or batch drop (`maxBatch - raw`) settles pending entries in the current batch!
                local newShellSettled=math.max(0,shells-priorShellGone)
                local batchSettled=math.max(newShellSettled,math.max(0,maxBatch-raw))
                local targetPending=math.min(raw,math.max(0,#list-batchSettled))
                local toRetire=math.max(0,#list-targetPending)
                local markShellLeft=newShellSettled
                for _,item in ipairs(list) do
                    if toRetire<=0 then break end
                    if not activeConsumedFp[item.key] then
                        item.entry.gone=true
                        if markShellLeft>0 then item.entry.shell=true; markShellLeft=markShellLeft-1 end
                        toRetire=toRetire-1
                    end
                end
                for _,item in ipairs(list) do
                    if toRetire<=0 then break end
                    if not item.entry.gone then
                        item.entry.gone=true
                        if markShellLeft>0 then item.entry.shell=true; markShellLeft=markShellLeft-1 end
                        toRetire=toRetire-1
                    end
                end
                for _,item in ipairs(list) do
                    if not item.entry.gone then item.entry.batchCount=raw end
                end
            end
        end
    end
    ws3.mailCache=new; Capture._mailCachedCount=count
    if ownershipComplete then ownership.records=ownershipRecords; return ownership end
end
function Capture.ScanMailboxSnapshot(allowEmpty)
    if not ready() then return end
    confirmSellerMail()
    return cacheMail(nil,allowEmpty==false)
end
local function currencyQuantity()
    local h=H(); local id=h and h.FAVOR_CURRENCY_ID or 3402
    local info=_G.C_CurrencyInfo and _G.C_CurrencyInfo.GetCurrencyInfo and _G.C_CurrencyInfo.GetCurrencyInfo(id)
    if not safeTable(info) then return end
    local value=info.quantity; if not hasSecret(value) then return tonumber(value) end
end
local consumedFavor
local function confirmFavor(spent)
    local p=ws3.pendingFavorBuy; if not p then return end
    ws3.pendingFavorBuy=nil
    spent=tonumber(spent) or p.favorCost
    if p.isCamp or money()>=(p.beforeMoney or money()) then p.copperCost=0 end
    append("FAVOR_SPEND",p.itemID,p.qty,0,-p.copperCost,p.where,{favor=spent,recipe=p.isRecipe and 1 or nil})
end
local function confirmVendor(entry,paid,unconfirmed)
    local p=entry
    if not p then
        local q=ws3.pendingVendorBuyQueue
        p=q and table.remove(q,1) or nil
    end
    if not p then return end
    if ws3.pendingVendorBuyQueue then
        for i,cur in ipairs(ws3.pendingVendorBuyQueue) do if cur==p then table.remove(ws3.pendingVendorBuyQueue,i); break end end
    end
    paid=paid or p.expectedCopper
    append("VENDOR_BUY",p.itemID,p.qty,math.floor(paid/math.max(1,p.qty)+0.5),-paid,p.where,{unconfirmed=unconfirmed and 1 or nil})
end
local function settlePendingVendorPayment(paid,fallbackEntry)
    local q=ws3.pendingVendorBuyQueue
    if not q or #q==0 or not paid or paid<=0 then return false end
    for i,entry in ipairs(q) do
        if entry.expectedCopper==paid then
            table.remove(q,i)
            confirmVendor(entry,paid)
            return true
        end
    end
    local sum=0
    for k=1,#q do
        local exp=tonumber(q[k].expectedCopper) or 0
        if exp<=0 then break end
        sum=sum+exp
        if sum==paid then
            local matched={}
            for j=1,k do matched[j]=table.remove(q,1) end
            for _,entry in ipairs(matched) do
                confirmVendor(entry,entry.expectedCopper)
            end
            return true
        elseif sum>paid then
            break
        end
    end
    if #ws3.pendingPostQueue==0 and not ws3.pendingBid and not ws3.pendingCommodity and not ws3.pendingFavorBuy then
        local entry=fallbackEntry
        if entry then
            for i,cur in ipairs(q) do
                if cur==entry then table.remove(q,i); break end
            end
        else
            entry=table.remove(q,1)
        end
        if entry then
            confirmVendor(entry,paid)
            return true
        end
    end
    return false
end
local function buyMerchant(index,quantity)
    local merchantAPI=_G.C_MerchantFrame
    local infoFn=merchantAPI and (merchantAPI.GetItemInfo or merchantAPI.GetMerchantItemInfo)
    local info=infoFn and infoFn(index)
    if hasSecret(info) then return end
    local name,price,stack
    if safeTable(info) then name=info.name; price=info.price or info.buyPrice; stack=info.stackCount or info.quantity or info.stackSize end
    if _G.GetMerchantItemInfo and (not name or price==nil) then
        local n,_,p,s=_G.GetMerchantItemInfo(index); name=name or n; price=price or p; stack=stack or s
    end
    local link=_G.GetMerchantItemLink and _G.GetMerchantItemLink(index); local id=safeTable(info) and info.itemID or nil
    if hasSecret(name,price,stack,link,id,quantity) then return end
    id=id or itemID(link) or Store.ResolveItemIDByName(Store.CurrentCharAndEcon(),name); if not id or id<=0 then return end
    stack=math.max(1,tonumber(stack) or 1)
    local buyUnits=(quantity==nil) and stack or math.max(1,tonumber(quantity) or stack); local stacks=buyUnits/stack
    local copper=(tonumber(price) or 0)*stacks; local favor=0; local h=H(); local favorID=h and h.FAVOR_CURRENCY_ID or 3402
    if _G.GetMerchantItemCostItem then
        local n=_G.GetMerchantItemCostInfo and _G.GetMerchantItemCostInfo(index) or 1
        if hasSecret(n) then return end
        for i=1,n do
            local _,cost,costLink,currencyName,currencyID=_G.GetMerchantItemCostItem(index,i)
            if hasSecret(cost,costLink,currencyName,currencyID) then return end
            local cid=currencyID or (type(costLink)=="string" and tonumber(costLink:match("currency:(%d+)")))
            if cid==favorID or currencyName=="Merchant's Favor" or (type(costLink)=="string" and costLink:find("Merchant's Favor",1,true)) then favor=favor+(tonumber(cost) or 0)*stacks end
        end
    end
    if favor==0 and safeTable(info) then
        if hasSecret(info.currencyID,info.currencyQuantity,info.currencyCost) then return end
        if info.currencyID==favorID then
            local q=posNum(info.currencyQuantity,info.currencyCost)
            if q then favor=q*stacks end
        end
        if favor==0 and safeTable(info.currencyCosts) then
            for _,c in pairs(info.currencyCosts) do
                if safeTable(c) and not hasSecret(c.currencyID,c.quantity,c.amount) and c.currencyID==favorID then
                    local q=posNum(c.quantity,c.amount)
                    if q then favor=favor+q*stacks end
                end
            end
        end
    end
    if favor>0 then
        if ws3.pendingFavorBuy then confirmFavor() end
        local recipe=Model.GetIndexes().RECIPE_BY_SCROLL[id]
        local isRecipe=recipe~=nil
        if not isRecipe and _G.GetItemInfoInstant then
            local _,_,_,_,_,classID=_G.GetItemInfoInstant(id)
            if not hasSecret(classID) then isRecipe=classID==9 end
        end
        local isCamp=recipe and (recipe.acqType=="camp" or recipe.source=="camp") or false
        local p={itemID=id,qty=buyUnits,copperCost=copper,favorCost=favor,name=name,at=nowSec(),where=zone(),isRecipe=isRecipe,isCamp=isCamp,beforeMoney=ws3.lastMoney or money(),beforeFavor=Capture.lastFavor or currencyQuantity()}
        ws3.pendingFavorBuy=p
        local current=currencyQuantity()
        if Capture.lastFavor and current and Capture.lastFavor>current then
            local spent=Capture.lastFavor-current; confirmFavor(spent); consumedFavor={qty=spent,at=nowSec()}
        end
        if current then Capture.lastFavor=current end
    else
        ws3.pendingVendorBuyQueue=type(ws3.pendingVendorBuyQueue)=="table" and ws3.pendingVendorBuyQueue or {}
        local q=ws3.pendingVendorBuyQueue
        local now=nowSec()
        for i=#q,1,-1 do if now-(q[i].at or 0)>10 then table.remove(q,i) end end
        if #q>=16 then local oldest=table.remove(q,1); if oldest then confirmVendor(oldest,nil,true) end end
        local beforeMoney=ws3.lastMoney or money()
        local p={itemID=id,qty=buyUnits,expectedCopper=copper,beforeMoney=beforeMoney,at=now,where=zone()}; q[#q+1]=p
        local curMoney=money()
        local paid=beforeMoney-curMoney
        local pConfirmed=false
        if paid>0 and (#ws3.pendingPostQueue==0 and not ws3.pendingPouch) then
            if settlePendingVendorPayment(paid,p) then
                ws3.lastMoney=curMoney
                pConfirmed=true
                for _,cur in ipairs(q) do if cur==p then pConfirmed=false; break end end
            end
        end
        if not pConfirmed then
            after(10,function()
                if ready() and ws3.pendingVendorBuyQueue then
                    for _,cur in ipairs(ws3.pendingVendorBuyQueue) do
                        if cur==p then safeCall("VENDOR_BUY",confirmVendor,p,nil,true); break end
                    end
                end
            end)
        end
    end
end
local function queueVendorSell(id,qty)
    if not id then return end
    ws3.pendingVendorSell={itemID=id,qty=qty or 1,beforeMoney=ws3.lastMoney or money(),at=nowSec(),where=zone()}
end
local function queueJunkSale()
    if not merchantOpen() then return end
    local container=_G.C_Container; local entries={}; local expected=0
    if container and container.GetContainerNumSlots and container.GetContainerItemInfo then
        for bag=0,(_G.NUM_BAG_SLOTS or 4) do
            local slots=container.GetContainerNumSlots(bag); if hasSecret(slots) then return end
            for slot=1,(tonumber(slots) or 0) do
            local info=container.GetContainerItemInfo(bag,slot)
            if safeTable(info) and not hasSecret(info.itemID,info.stackCount,info.quality) then
                local quality,value=info.quality,info.sellPrice
                local getter=(_G.C_Item and _G.C_Item.GetItemInfo) or _G.GetItemInfo
                if getter and (quality==nil or value==nil) then
                    local _,_,q,_,_,_,_,_,_,_,v=getter(info.itemID)
                    if not hasSecret(q,v) then quality=quality or q; value=value or v end
                end
                if quality==0 and (tonumber(value) or 0)>0 then
                    local qty=tonumber(info.stackCount) or 1; local amount=qty*value
                    entries[#entries+1]={itemID=info.itemID,qty=qty,amount=amount}; expected=expected+amount
                end
            end
        end end
    end
    if #entries>0 then
        queueVendorSell(0,1)
        ws3.pendingVendorSell.entries=entries; ws3.pendingVendorSell.expected=expected
    end
end
local function repairMode() local v=_G.InRepairMode and _G.InRepairMode(); return not hasSecret(v) and v==true end
local function useBag(bag,slot)
    local id,qty=bagInfo(bag,slot); if not id then return end
    if repairMode() then return end
    if merchantOpen() then queueVendorSell(id,qty)
    elseif ws3.pouchIDs[id] then ws3.pendingPouch={itemID=id,tier=ws3.pouchIDs[id],beforeMoney=ws3.lastMoney or money(),at=nowSec()} end
end
local function stashQuest()
    local q={npc=_G.UnitName and _G.UnitName("npc"),zone=zone(),subzone=_G.GetSubZoneText and _G.GetSubZoneText(),at=nowSec()}
    if _G.C_Map and _G.C_Map.GetBestMapForUnit and _G.C_Map.GetPlayerMapPosition then
        local map=_G.C_Map.GetBestMapForUnit("player"); if hasSecret(map) then return end
        local pos=map and _G.C_Map.GetPlayerMapPosition(map,"player")
        if safeTable(pos) then if type(pos.GetXY)=="function" then q.x,q.y=pos:GetXY() else q.x,q.y=pos.x,pos.y end end
    end
    if not hasSecret(q.npc,q.zone,q.subzone,q.x,q.y) then ws3.questContext=q end
end
do
    local ownAltCache = nil
    local function countKeys(t)
        if type(t) ~= "table" then return 0 end
        local n = 0
        for _ in pairs(t) do n = n + 1 end
        return n
    end
    local function collapseFirstBucket(list, chars, curChar)
        local uniqueList, byGuid = {}, {}
        for _, c in ipairs(list) do
            local hc = chars[c]
            local guid = type(hc) == "table" and type(hc.guid) == "string" and hc.guid ~= "" and hc.guid or nil
            if guid then
                if not byGuid[guid] then
                    byGuid[guid] = c
                    uniqueList[#uniqueList + 1] = c
                elseif c == curChar or (type(chars[c]) == "table" and type(chars[byGuid[guid]]) ~= "table") then
                    for ui, uv in ipairs(uniqueList) do
                        if uv == byGuid[guid] then uniqueList[ui] = c; break end
                    end
                    byGuid[guid] = c
                end
            else
                uniqueList[#uniqueList + 1] = c
            end
        end
        if #uniqueList == 1 then return uniqueList[1] end
        return false
    end
    local function buildOwnAltIndex(curChar, econ, rawRealm, mh, hostDB, chars, presets, ledger, inv, snaps, wealth, statsChars, lots, pouches)
        local seenSet, allEconChars = {}, {}
        local entryMeta = {}
        local function gather(tbl)
            if type(tbl) ~= "table" then return end
            for key, entry in pairs(tbl) do
                local canonical = tostring(key)
                if Store.DeriveEcon(canonical) == econ then
                    if not seenSet[canonical] then
                        seenSet[canonical] = true
                        allEconChars[#allEconChars + 1] = canonical
                    end
                    local meta = entryMeta[canonical]
                    if not meta then
                        local hc = chars[canonical]
                        meta = {
                            entryName = type(hc) == "table" and (hc.name or hc.characterName) or nil,
                            firstField = type(hc) == "table" and hc.firstName or nil,
                        }
                        entryMeta[canonical] = meta
                    end
                    if type(entry) == "table" then
                        if not meta.entryName and (entry.name or entry.characterName) then
                            meta.entryName = entry.name or entry.characterName
                        end
                        if not meta.firstField and entry.firstName then
                            meta.firstField = entry.firstName
                        end
                    end
                end
            end
        end
        gather(chars); gather(inv); gather(snaps); gather(wealth); gather(statsChars); gather(lots); gather(pouches)

        local econPfx = tostring(econ or "") .. "-"
        local curRealm = (type(curChar) == "string" and curChar:sub(1, #econPfx) == econPfx)
            and curChar:sub(#econPfx + 1):match("^([^%-]*)%-") or nil
        local function realmOf(c)
            if type(c) == "string" and c:sub(1, #econPfx) == econPfx then
                return c:sub(#econPfx + 1):match("^([^%-]*)%-") or ""
            end
            return ""
        end
        local function freshOf(c)
            local hc = chars[c]
            local iv = inv[c]
            return math.max(
                tonumber(type(hc) == "table" and hc.updatedAt) or 0,
                tonumber(type(iv) == "table" and iv.updatedAt) or 0,
                tonumber(type(iv) == "table" and iv.mailAt) or 0
            )
        end
        table.sort(allEconChars, function(a, b)
            local ap = (a == "Normal-Horde-Forever-Player") and 1 or 0
            local bp = (b == "Normal-Horde-Forever-Player") and 1 or 0
            if ap ~= bp then return ap < bp end
            local ah = (type(chars[a]) == "table") and 1 or 0
            local bh = (type(chars[b]) == "table") and 1 or 0
            if ah ~= bh then return ah > bh end
            local ai = (inv[a] ~= nil or snaps[a] ~= nil) and 1 or 0
            local bi = (inv[b] ~= nil or snaps[b] ~= nil) and 1 or 0
            if ai ~= bi then return ai > bi end
            if curRealm ~= nil then
                local arm = (realmOf(a) == curRealm) and 1 or 0
                local brm = (realmOf(b) == curRealm) and 1 or 0
                if arm ~= brm then return arm > brm end
            end
            local anr = (realmOf(a) ~= "") and 1 or 0
            local bnr = (realmOf(b) ~= "") and 1 or 0
            if anr ~= bnr then return anr > bnr end
            local af, bf = freshOf(a), freshOf(b)
            if af ~= bf then return af > bf end
            return a < b
        end)

        local rankByChar, byCanon, byName = {}, {}, {}
        local firstBuckets, firstSeen = {}, {}
        for idx, c in ipairs(allEconChars) do
            rankByChar[c] = idx
            local cLow = c:lower()
            if not byCanon[cLow] then byCanon[cLow] = c end
            local tailShort = Store.ExtractCharTail(c):lower()
            if tailShort ~= "" and not byName[tailShort] then byName[tailShort] = c end
            local meta = entryMeta[c]
            local en = meta and meta.entryName or nil
            local eLow = (type(en) == "string" and en ~= "") and (en:match("^%s*(.-)%s*$") or en):lower() or nil
            if eLow and eLow ~= "" and not byName[eLow] then byName[eLow] = c end

            if c ~= "Normal-Horde-Forever-Player" then
                local function addFirst(fk)
                    if not fk or fk == "" then return end
                    local seen = firstSeen[fk]
                    if not seen then
                        seen = {}; firstSeen[fk] = seen
                        firstBuckets[fk] = {}
                    end
                    if not seen[c] then
                        seen[c] = true
                        local b = firstBuckets[fk]
                        b[#b + 1] = c
                    end
                end
                local firstFromTail, isTwoTail = Store.SplitForeverName(tailShort)
                if isTwoTail then addFirst(firstFromTail) end
                local ff = meta and meta.firstField or nil
                if type(ff) == "string" and ff ~= "" then
                    addFirst((ff:match("^%s*(.-)%s*$") or ff):lower())
                end
                if eLow then
                    local firstFromEntry, isTwoEntry = Store.SplitForeverName(eLow)
                    if isTwoEntry then addFirst(firstFromEntry) end
                end
            end
        end

        local byFirstUnique = {}
        for fk, list in pairs(firstBuckets) do
            byFirstUnique[fk] = collapseFirstBucket(list, chars, curChar)
        end

        local presetExact, presetBare = {}, {}
        if type(presets) == "table" then
            local presetRealm = (rawRealm ~= "") and rawRealm or nil
            if presetRealm == nil and type(curChar) == "string" and curChar ~= "Normal-Horde-Forever-Player" and type(econ) == "string" and econ ~= "" then
                local prefix = econ .. "-"
                if curChar:sub(1, #prefix) == prefix then
                    local extracted = curChar:sub(#prefix + 1):match("^([^%-]*)%-")
                    if extracted ~= nil then presetRealm = extracted end
                end
            end
            if presetRealm == nil then presetRealm = "Forever" end
            local prio = 0
            local function regPreset(rawVal)
                if type(rawVal) ~= "string" or rawVal == "" then return end
                local pNorm = Store.NormalizeCharName(rawVal, rawRealm)
                if pNorm == "" then return end
                prio = prio + 1
                local pLow = pNorm:lower()
                local pBare = ((pNorm:match("^([^%-]+)%-") or pNorm):match("^%s*(.-)%s*$") or pNorm):lower()
                local val = econ .. "-" .. presetRealm .. "-" .. pNorm
                if not presetExact[pLow] then presetExact[pLow] = { prio = prio, val = val } end
                if not presetBare[pBare] then presetBare[pBare] = { prio = prio, val = val } end
            end
            for _, field in ipairs({ "bank", "investmentStorage", "auction", "mainCrafter" }) do
                regPreset(presets[field])
            end
            if type(presets.professions) == "table" then
                local pKeys = {}
                for k in pairs(presets.professions) do pKeys[#pKeys + 1] = k end
                table.sort(pKeys, function(a, b) return tostring(a) < tostring(b) end)
                for _, k in ipairs(pKeys) do regPreset(presets.professions[k]) end
            end
        end

        return {
            rankByChar = rankByChar,
            byCanon = byCanon,
            byName = byName,
            firstBuckets = firstBuckets,
            byFirstUnique = byFirstUnique,
            presetExact = presetExact,
            presetBare = presetBare,
            results = {},
            resultCount = 0,
        }
    end

    function Capture.InvalidateOwnAltCache()
        ownAltCache = nil
    end

    ownAlt = function(name)
        if type(name) ~= "string" then return nil end
        local trimmed = name:match("^%s*(.-)%s*$")
        if not trimmed or trimmed == "" then return nil end
        local h = H()
        local mh = (h and h.MailHelper) or ns.MailHelper
        local curChar, econ = Store.CurrentCharAndEcon()
        local rawRealm = ""
        if type(_G.GetRealmName) == "function" then
            local okR, r = pcall(_G.GetRealmName)
            if okR and not hasSecret(r) and type(r) == "string" then
                rawRealm = r:match("^%s*(.-)%s*$") or ""
            end
        end
        local hostDB = type(_G.MerchantMasterDB) == "table" and _G.MerchantMasterDB or {}
        local chars = type(hostDB.chars) == "table" and hostDB.chars or {}
        local presets = type(hostDB.mailPresets) == "table" and type(hostDB.mailPresets.byEcon) == "table" and hostDB.mailPresets.byEcon[econ] or nil
        local presetsProf = type(presets) == "table" and type(presets.professions) == "table" and presets.professions or nil
        local ledger = db() or {}
        local inv = type(ledger.inventory) == "table" and ledger.inventory or {}
        local snaps = type(ledger.snaps) == "table" and ledger.snaps or {}
        local wealth = type(ledger.wealth) == "table" and ledger.wealth or {}
        local statsChars = (type(ledger.stats) == "table" and type(ledger.stats.chars) == "table") and ledger.stats.chars or {}
        local lots = type(ledger.lots) == "table" and ledger.lots or {}
        local pouches = type(ledger.pouches) == "table" and ledger.pouches or {}
        local ver = Store.version or 0
        local invVer = (ns.Inventory and ns.Inventory.version) or 0
        local ownRev = (h and h.app and h.app.ownershipRev) or 0
        local cN, iN, sN, wN, scN, lN, pN = countKeys(chars), countKeys(inv), countKeys(snaps), countKeys(wealth), countKeys(statsChars), countKeys(lots), countKeys(pouches)
        local pb = type(presets) == "table" and presets.bank or nil
        local pi = type(presets) == "table" and presets.investmentStorage or nil
        local pa = type(presets) == "table" and presets.auction or nil
        local pm = type(presets) == "table" and presets.mainCrafter or nil
        local ppN = countKeys(presetsProf)

        local cache = ownAltCache
        if not cache
            or cache.ver ~= ver or cache.invVer ~= invVer or cache.ownRev ~= ownRev
            or cache.curChar ~= curChar or cache.econ ~= econ or cache.rawRealm ~= rawRealm or cache.mh ~= mh
            or cache.hostDB ~= hostDB or cache.chars ~= chars or cache.presets ~= presets or cache.presetsProf ~= presetsProf
            or cache.ledger ~= ledger or cache.inv ~= inv or cache.snaps ~= snaps or cache.wealth ~= wealth
            or cache.statsChars ~= statsChars or cache.lots ~= lots or cache.pouches ~= pouches
            or cache.cN ~= cN or cache.iN ~= iN or cache.sN ~= sN or cache.wN ~= wN or cache.scN ~= scN or cache.lN ~= lN or cache.pN ~= pN
            or cache.pb ~= pb or cache.pi ~= pi or cache.pa ~= pa or cache.pm ~= pm or cache.ppN ~= ppN then
            cache = buildOwnAltIndex(curChar, econ, rawRealm, mh, hostDB, chars, presets, ledger, inv, snaps, wealth, statsChars, lots, pouches)
            cache.ver, cache.invVer, cache.ownRev = ver, invVer, ownRev
            cache.curChar, cache.econ, cache.rawRealm, cache.mh = curChar, econ, rawRealm, mh
            cache.hostDB, cache.chars, cache.presets, cache.presetsProf = hostDB, chars, presets, presetsProf
            cache.ledger, cache.inv, cache.snaps, cache.wealth, cache.statsChars, cache.lots, cache.pouches = ledger, inv, snaps, wealth, statsChars, lots, pouches
            cache.cN, cache.iN, cache.sN, cache.wN, cache.scN, cache.lN, cache.pN = cN, iN, sN, wN, scN, lN, pN
            cache.pb, cache.pi, cache.pa, cache.pm, cache.ppN = pb, pi, pa, pm, ppN
            ownAltCache = cache
        end

        local memo = cache.results[trimmed]
        if memo ~= nil then
            return memo ~= false and memo or nil
        end

        local normalized = Store.NormalizeCharName(trimmed, rawRealm)
        local rawLow = trimmed:lower()
        local normLow = normalized:lower()
        local bareLow = ((trimmed:match("^([^%-]+)%-") or trimmed):match("^%s*(.-)%s*$") or trimmed):lower()

        local rankByChar = cache.rankByChar
        local best, bestRank = nil, nil
        local function considerCand(c)
            if not c then return end
            local r = rankByChar[c]
            if r and (not bestRank or r < bestRank) then
                best, bestRank = c, r
            end
        end

        -- Primary exact match (exactScore == 1): cLow == normLow/rawLow or tail/entryName == normLow
        considerCand(cache.byCanon[normLow])
        considerCand(cache.byCanon[rawLow])
        considerCand(cache.byName[normLow])
        if not best then
            -- Secondary name match (exactScore == 0): tail/entryName == rawLow or bareLow
            considerCand(cache.byName[rawLow])
            considerCand(cache.byName[bareLow])
        end

        if not best then
            -- Unambiguous first-name fallback
            if rawLow == normLow and normLow == bareLow then
                local hit = cache.byFirstUnique[normLow]
                if hit then best = hit end
            else
                local b1 = cache.firstBuckets[rawLow]
                local b2 = (normLow ~= rawLow) and cache.firstBuckets[normLow] or nil
                local b3 = (bareLow ~= rawLow and bareLow ~= normLow) and cache.firstBuckets[bareLow] or nil
                local nHit = (b1 and 1 or 0) + (b2 and 1 or 0) + (b3 and 1 or 0)
                if nHit == 1 then
                    local hk = (b1 and rawLow) or (b2 and normLow) or bareLow
                    local hit = cache.byFirstUnique[hk]
                    if hit then best = hit end
                elseif nHit > 1 then
                    local merged, seenM = {}, {}
                    for _, b in ipairs({ b1, b2, b3 }) do
                        if b then
                            for _, c in ipairs(b) do
                                if not seenM[c] then seenM[c] = true; merged[#merged + 1] = c end
                            end
                        end
                    end
                    local hit = collapseFirstBucket(merged, chars, curChar)
                    if hit then best = hit end
                end
            end
        end

        if not best then
            local pBest, pPrio = nil, nil
            local function checkP(rec)
                if rec and (not pPrio or rec.prio < pPrio) then
                    pBest, pPrio = rec.val, rec.prio
                end
            end
            checkP(cache.presetExact[normLow])
            checkP(cache.presetExact[bareLow])
            checkP(cache.presetBare[normLow])
            checkP(cache.presetBare[bareLow])
            best = pBest
        end

        if cache.resultCount < 256 then
            cache.results[trimmed] = best or false
            cache.resultCount = cache.resultCount + 1
        end
        return best
    end
end
local function sendMailItems()
    local out={}; local maxSlots=tonumber(_G.ATTACHMENTS_MAX_SEND) or 12
    if maxSlots<=0 then maxSlots=12 end
    for slot=1,maxSlots do
        local name,arg2,arg3,arg4,arg5
        if _G.GetSendMailItem then name,arg2,arg3,arg4,arg5=_G.GetSendMailItem(slot) end
        local link=_G.GetSendMailItemLink and _G.GetSendMailItemLink(slot)
        if hasSecret(name,arg2,arg3,arg4,arg5,link) then return {} end
        local idFromLink=tonumber(type(link)=="string" and link:match("item:(%d+)"))
        local id,count
        if type(arg2)=="number" and arg2>0 and (idFromLink==nil or arg2==idFromLink) and tonumber(arg4) then
            id,count=arg2,tonumber(arg4)
        else
            id,count=idFromLink,tonumber(arg3)
        end
        if id and id>0 then out[#out+1]={itemID=id,qty=count or 1,name=(type(name)=="string" and name~="") and name or nil} end
    end
    return out
end
local function snapshotCompose()
    local moneySent,cod,postage=0,0,0
    if _G.GetSendMailMoney then moneySent=_G.GetSendMailMoney() elseif ws3.stagedSendMoney then moneySent=ws3.stagedSendMoney end
    if _G.GetSendMailCOD then cod=_G.GetSendMailCOD() elseif ws3.stagedSendCOD then cod=ws3.stagedSendCOD end
    if _G.GetSendMailPrice then postage=_G.GetSendMailPrice() end
    local subj=_G.SendMailSubjectEditBox and _G.SendMailSubjectEditBox.GetText and _G.SendMailSubjectEditBox:GetText() or nil
    if hasSecret(moneySent,cod,postage) then return end
    if hasSecret(subj) or type(subj)~="string" then subj=nil else subj=subj:match("^%s*(.-)%s*$"); if subj=="" then subj=nil end end
    ws3.stagedCompose={money=tonumber(moneySent) or 0,cod=tonumber(cod) or 0,postage=tonumber(postage) or 0,subject=subj,items=sendMailItems(),at=nowSec()}
end
Capture._SnapshotCompose=snapshotCompose
local function stageSendMail(recipient,subject)
    if hasSecret(recipient) then return end
    if type(recipient)~="string" or recipient=="" then return end
    local moneySent,cod,postage=0,0,0
    if _G.GetSendMailMoney then moneySent=_G.GetSendMailMoney() elseif ws3.stagedSendMoney then moneySent=ws3.stagedSendMoney end
    if _G.GetSendMailCOD then cod=_G.GetSendMailCOD() elseif ws3.stagedSendCOD then cod=ws3.stagedSendCOD end
    if _G.GetSendMailPrice then postage=_G.GetSendMailPrice() end
    if hasSecret(moneySent,cod,postage) then return end
    local items=sendMailItems()
    local snap=ws3.stagedCompose and (nowSec()-(ws3.stagedCompose.at or 0)<=1800) and ws3.stagedCompose or nil
    local subj=nil
    if not hasSecret(subject) and type(subject)=="string" then
        local trimmed=subject:match("^%s*(.-)%s*$")
        if trimmed and trimmed~="" then subj=trimmed end
    elseif subject==nil and snap and snap.subject then
        subj=snap.subject
    end
    local mVal=tonumber(moneySent) or 0
    local cVal=tonumber(cod) or 0
    local pVal=tonumber(postage) or 0
    if mVal<=0 then mVal=tonumber(ws3.stagedSendMoney) or (snap and snap.money) or 0 end
    if cVal<=0 then cVal=tonumber(ws3.stagedSendCOD) or (snap and snap.cod) or 0 end
    if pVal<=0 and snap and (snap.postage or 0)>0 then pVal=snap.postage end
    if #items==0 and snap and snap.items and #snap.items>0 then items=snap.items end
    local p={recipient=recipient,subject=subj,money=mVal,cod=cVal,postage=pVal,items=items,at=nowSec()}
    ws3.pendingSendMail=p
    after(60,function() if ws3.pendingSendMail==p then ws3.pendingSendMail=nil; ws3.stagedSendMoney=nil; ws3.stagedSendCOD=nil; ws3.stagedCompose=nil end end)
end
transferPairs=function()
    local stats=ensureTable(db().stats,"transferPairs"); return stats
end
pairForIncoming=function(sender,amount)
    local current=Store.CurrentCharAndEcon(); local from=ownAlt(sender)
    if not from then return nil end
    local now=nowSec()
    local list=transferPairs()
    for _,entry in ipairs(list) do
        if not entry.consumed and entry.toChar==current and entry.fromChar==from and entry.amount==amount and now-entry.at<=30*86400 then
            entry.consumed=true; return entry.pairKey
        end
    end
    local hostChars=_G.MerchantMasterDB and _G.MerchantMasterDB.chars or {}
    local function shortOf(k)
        local hc=hostChars[k]
        local nm=(type(hc)=="table" and type(hc.name)=="string" and hc.name~="" and hc.name)
            or k:match("%-([^%-]+)$") or k
        return (nm:match("^%s*(.-)%s*$") or nm):lower()
    end
    local function sameEconAlias(a,b)
        if a==b then return true end
        if type(a)~="string" or type(b)~="string" or a=="" or b=="" then return false end
        if Store.DeriveEcon(a)~=Store.DeriveEcon(b) then return false end
        local sa,sb=shortOf(a),shortOf(b)
        if sa==sb then return true end
        local fa,ra=sa:match("^([^%s]+)%s+(.+)$")
        local fb,rb=sb:match("^([^%s]+)%s+(.+)$")
        if (fa and ra and not fb and fa==sb) or (fb and rb and not fa and fb==sa) then
            local ha,hb=hostChars[a],hostChars[b]
            if type(ha)=="table" and type(hb)=="table" and ha.guid and hb.guid and ha.guid~=hb.guid then return false end
            return true
        end
        return false
    end
    for _,entry in ipairs(list) do
        if not entry.consumed and sameEconAlias(entry.toChar,current) and sameEconAlias(entry.fromChar,from) and entry.amount==amount and now-entry.at<=30*86400 then
            entry.consumed=true; return entry.pairKey
        end
    end
end
local function completeSendMail()
    local p=ws3.pendingSendMail; ws3.pendingSendMail=nil; ws3.stagedSendMoney=nil; ws3.stagedSendCOD=nil; if not p then return end
    local ownChar=ownAlt(p.recipient); local internal=ownChar~=nil; local pair
    if internal then
        local stats=ensureTable(db(),"stats")
        stats.transferSeq=(tonumber(stats.transferSeq) or 0)+1
        pair=tostring(Store.CurrentCharAndEcon())..":"..ownChar..":"..tostring(stats.transferSeq)
    end
    if p.postage>0 then append("POSTAGE",0,0,0,-p.postage,"Mail",{recipient=p.recipient}) end
    if p.money>0 then
        append("MONEY_TRANSFER",0,0,0,-p.money,"Mail",{counterparty=p.recipient,direction="out",internal=internal,pairKey=pair,mailSubject=p.subject})
        if internal then local from=Store.CurrentCharAndEcon(); transferPairs()[#transferPairs()+1]={fromChar=from,toChar=ownChar,amount=p.money,at=p.at,pairKey=pair} end
    end
    if p.cod>0 and #p.items>0 then local cod=ensureTable(db().stats,"codExpectations"); cod[#cod+1]={sellerChar=Store.CurrentCharAndEcon(),recipient=ownChar or p.recipient:lower(),items=p.items,cod=p.cod,at=p.at} end
    if not internal and p.cod<=0 and #p.items>0 then
        for _,it in ipairs(p.items) do
            if it.itemID and it.itemID>0 and (tonumber(it.qty) or 0)>0 then
                append("MAIL_ITEM",it.itemID,it.qty,0,0,"Mail",{counterparty=p.recipient,direction="out",mailSubject=p.subject,nonCash=true})
            end
        end
    end
    if internal and (#p.items>0 or (p.money or 0)>0) and p.cod<=0 and ns.Inventory then
        local char,econ=Store.CurrentCharAndEcon()
        ns.Inventory.RecordInTransitMail(ownChar,p.items,p.money,p.at,char,econ)
        local invChar=db().inventory and db().inventory[char]
        local invBags=invChar and invChar.bags
        local h=H()
        local app=h and h.app
        local isCurrentAppChar=(app and app.charKey==char)
        local charBags=(isCurrentAppChar and app.char and app.char.bags) or nil
        local appCachedBags=(isCurrentAppChar and app.cachedBagCounts) or nil
        local appByID=(isCurrentAppChar and app.cachedBagCountsByID) or nil
        for _,sent in ipairs(p.items) do
            local sid=tonumber(sent and sent.itemID)
            local sqty=tonumber(sent and sent.qty) or 0
            if sid and sid>0 and sqty>0 then
                if invBags and invBags[sid] then
                    local nextInv=invBags[sid]-sqty
                    invBags[sid]=nextInv>0 and nextInv or nil
                end
                if appByID and appByID[sid] then
                    local nextAppID=appByID[sid]-sqty
                    appByID[sid]=nextAppID>0 and nextAppID or nil
                end
                if charBags or appCachedBags then
                    local rawInfoName=(_G.GetItemInfo and _G.GetItemInfo(sid)) or nil
                    if hasSecret(rawInfoName) or type(rawInfoName)~="string" then rawInfoName=nil end
                    local nm=(h and h.ItemName and h.ItemName(sid))
                        or rawInfoName
                        or sent.name
                    local bagKey=(charBags and nm and charBags[nm] and nm)
                        or (charBags and sent.name and charBags[sent.name] and sent.name)
                        or nm
                    local cacheKey=(appCachedBags and nm and appCachedBags[nm] and nm)
                        or (appCachedBags and sent.name and appCachedBags[sent.name] and sent.name)
                        or bagKey
                    if bagKey and charBags and charBags[bagKey] then
                        local nextApp=charBags[bagKey]-sqty
                        charBags[bagKey]=nextApp>0 and nextApp or nil
                    end
                    if cacheKey and appCachedBags and appCachedBags[cacheKey] then
                        local nextCached=appCachedBags[cacheKey]-sqty
                        appCachedBags[cacheKey]=nextCached>0 and nextCached or nil
                    end
                end
            end
        end
        if isCurrentAppChar and #p.items>0 then
            app.ownershipRev=(app.ownershipRev or 0)+1
            app._cachedOwnedCounts=nil
            app._cachedOwnedCountsByID=nil
            if app.invalidateRecipeStats then app.invalidateRecipeStats("ownership") end
        end
        Capture._snapshotSignature=nil
        if ready() and h and h.app and h.app.char then
            safeCall("SNAPSHOT",Capture.QueueWealthSnapshot,{force=true,sync=true})
        else
            dirtySnapshot()
        end
        if ns.UI and ns.UI.ScheduleRefresh then pcall(ns.UI.ScheduleRefresh) end
    end
end
function Capture.ReconcileNewlyRegisteredChar(charKey)
    if not ready() or type(charKey)~="string" or charKey=="" or charKey=="Normal-Horde-Forever-Player" then return 0 end
    local ledger=db()
    if type(ledger)~="table" or type(ledger.days)~="table" then return 0 end
    local econ=Store.DeriveEcon(charKey)
    local hostDB=_G.MerchantMasterDB or {}
    local hostChars=type(hostDB.chars)=="table" and hostDB.chars or {}
    local targetFull=Store.ExtractCharTail(charKey, hostChars):lower()
    if targetFull=="" then return 0 end
    local targetFirst
    do
        local hc=hostChars[charKey]
        if type(hc)=="table" and type(hc.firstName)=="string" and hc.firstName~="" then
            targetFirst=(hc.firstName:match("^%s*(.-)%s*$") or hc.firstName):lower()
        else
            local f,isTwo=Store.SplitForeverName(targetFull)
            if isTwo then targetFirst=f end
        end
    end
    -- Only allow first-name matching when no other character in the same economy shares targetFirst.
    local firstUnambiguous=false
    if targetFirst and targetFirst~="" and targetFirst~=targetFull then
        local targetGuid=(type(hostChars[charKey])=="table" and hostChars[charKey].guid) or nil
        local seenOthers=false
        local function checkConflict(tbl)
            if type(tbl)~="table" or seenOthers then return end
            for ck in pairs(tbl) do
                if type(ck)=="string" and ck~=charKey and ck~="Normal-Horde-Forever-Player" and Store.DeriveEcon(ck)==econ then
                    local oh=hostChars[ck]
                    local oGuid=type(oh)=="table" and oh.guid or nil
                    if not (targetGuid and oGuid and targetGuid==oGuid) then
                        local oName=Store.ExtractCharTail(ck, hostChars):lower()
                        local oFirst=(type(oh)=="table" and type(oh.firstName)=="string" and oh.firstName~="" and oh.firstName:lower())
                            or select(1, Store.SplitForeverName(oName))
                        if oFirst==targetFirst then seenOthers=true; return end
                    end
                end
            end
        end
        checkConflict(hostChars); checkConflict(ledger.inventory); checkConflict(ledger.snaps); checkConflict(ledger.wealth)
        if type(ledger.stats)=="table" then checkConflict(ledger.stats.chars) end
        firstUnambiguous=not seenOthers
    end
    local function matchesTargetCounterparty(raw)
        if type(raw)~="string" or raw=="" then return false end
        local trimmed=raw:match("^%s*(.-)%s*$") or ""
        if trimmed=="" then return false end
        local low=trimmed:lower()
        local bare=((trimmed:match("^([^%-]+)%-") or trimmed):match("^%s*(.-)%s*$") or trimmed):lower()
        if low==targetFull or bare==targetFull or low==charKey:lower() then return true end
        if firstUnambiguous and (low==targetFirst or bare==targetFirst) then return true end
        return false
    end

    local now=nowSec()
    local cutoffTs=now-30*86400
    local fromDay=Store.DayKey(cutoffTs)
    local toDay=Store.DayKey(now)
    local invRec=type(ledger.inventory)=="table" and ledger.inventory[charKey] or nil
    local invMailAt=(type(invRec)=="table" and tonumber(invRec.mailAt)) or 0
    local pairsList=transferPairs()
    local existingPairs={}
    for _,tp in ipairs(pairsList) do
        if type(tp)=="table" and tp.pairKey then existingPairs[tp.pairKey]=true end
    end

    local reconciledCount=0
    local touchedDays={}
    for day,d in pairs(ledger.days) do
        if type(day)=="string" and day>=fromDay and day<=toDay and type(d)=="table" then
            local rows,wasPacked
            if type(d.r)=="table" then
                rows=d.r; wasPacked=false
            elseif type(d.s)=="string" and d.s~="" then
                if d.s:find("MONEY_TRANSFER",1,true) or d.s:find("MAIL_ITEM",1,true) then
                    rows=Store.UnpackDayString(d.s); wasPacked=true
                end
            end
            if type(rows)=="table" then
                local dayDirty=false
                for idx,r in ipairs(rows) do
                    if type(r)=="table" and r.char~=charKey
                        and (r.econ==econ or Store.DeriveEcon(r.char)==econ)
                        and (tonumber(r.time) or 0)>=cutoffTs then
                        local e=type(r.extra)=="table" and r.extra or nil
                        if e and e.direction=="out" and matchesTargetCounterparty(e.counterparty) then
                            if r.type=="MONEY_TRANSFER" and e.internal~=true then
                                e.internal=true
                                local eid=e.eid or (day..":"..tostring(idx))
                                local pk=e.pairKey or (tostring(r.char)..":"..charKey..":reconcile:"..tostring(eid))
                                e.pairKey=pk
                                local amt=math.abs(tonumber(r.total) or 0)
                                if amt>0 and not existingPairs[pk] then
                                    pairsList[#pairsList+1]={fromChar=r.char,toChar=charKey,amount=amt,at=tonumber(r.time) or now,pairKey=pk}
                                    existingPairs[pk]=true
                                end
                                if amt>0 and (tonumber(r.time) or 0)>invMailAt and e.reconciledTransit~=true and ns.Inventory and ns.Inventory.RecordInTransitMail then
                                    ns.Inventory.RecordInTransitMail(charKey,{},amt,tonumber(r.time) or now,r.char,econ)
                                    e.reconciledTransit=true
                                end
                                dayDirty=true; reconciledCount=reconciledCount+1
                            elseif r.type=="MAIL_ITEM" and (tonumber(r.itemID) or 0)>0 and (tonumber(r.qty) or 0)>0 then
                                if (tonumber(r.time) or 0)>invMailAt and e.reconciledTransit~=true and ns.Inventory and ns.Inventory.RecordInTransitMail then
                                    ns.Inventory.RecordInTransitMail(charKey,{{itemID=tonumber(r.itemID),qty=tonumber(r.qty)}},0,tonumber(r.time) or now,r.char,econ)
                                    e.reconciledTransit=true
                                    dayDirty=true; reconciledCount=reconciledCount+1
                                end
                            end
                        end
                    end
                end
                if dayDirty then
                    if wasPacked then d.s=Store.PackRows(rows) end
                    touchedDays[#touchedDays+1]=day
                end
            end
        end
    end
    for _,day in ipairs(touchedDays) do
        if Store.InvalidateDayCache then Store.InvalidateDayCache(day) end
    end
    return reconciledCount
end
local function durabilitySnapshot()
    if type(_G.GetInventoryItemDurability)~="function" then return nil end
    local values={}
    for slot=1,19 do local current,maximum=_G.GetInventoryItemDurability(slot); if hasSecret(current,maximum) then return nil end; if current~=nil or maximum~=nil then values[#values+1]=slot..":"..tostring(current or "")..":"..tostring(maximum or "") end end
    return table.concat(values,";")
end
stageRepair=function()
    local expected=0; if _G.GetRepairAllCost then expected=_G.GetRepairAllCost() end
    if hasSecret(expected) then return end
    ws3.pendingRepair={before=ws3.lastMoney or money(),expected=tonumber(expected) or 0,beforeDurability=ws3.lastDurability or durabilitySnapshot(),at=nowSec()}
end
local function confirmRepair(current)
    local p=ws3.pendingRepair
    if not p or nowSec()-p.at>15 then ws3.pendingRepair=nil; return end
    local curMoney=tonumber(current) or money()
    local spent=p.before-curMoney
    local afterDurability=durabilitySnapshot()
    local changedDurability=not p.beforeDurability or not afterDurability or p.beforeDurability~=afterDurability
    if spent>0 and changedDurability and (p.expected<=0 or spent>=p.expected) then
        local row=append("REPAIR",0,0,0,-(p.expected>0 and p.expected or spent),"Repair",{})
        if row then
            ws3.lastMoney=curMoney
            if ws3.lootSession then ws3.lootSession.suppressMoney=true end
        end
    end
    ws3.pendingRepair=nil
    if afterDurability then ws3.lastDurability=afterDurability end
end
local function readBuyback(index)
    local name,texture,price,quantity
    if _G.GetBuybackItemInfo then name,texture,price,quantity=_G.GetBuybackItemInfo(index) end
    local link=_G.GetBuybackItemLink and _G.GetBuybackItemLink(index)
    if hasSecret(name,texture,price,quantity,link) then return end
    local id=itemID(link)
    if id then return {itemID=id,qty=math.max(1,posNum(quantity) or 1),cost=tonumber(price) or 0} end
end
local function cacheBuybackItems()
    ws3.buybackCache={}
    local count=_G.GetNumBuybackItems and _G.GetNumBuybackItems() or 12
    if hasSecret(count) then return end
    for index=1,tonumber(count) or 0 do
        local entry=readBuyback(index)
        if entry then entry.beforeCount=itemCount(entry.itemID); ws3.buybackCache[index]=entry end
    end
end
local tradeItems,stageTrade,completeTrade
do
    local function readTradeEnchantSlot()
        local tName,tTex,tNum,tQual,t5,t6
        if _G.GetTradeTargetItemInfo then tName,tTex,tNum,tQual,t5,t6=_G.GetTradeTargetItemInfo(7) end
        local tLink=_G.GetTradeTargetItemLink and _G.GetTradeTargetItemLink(7)
        if hasSecret(tName,tTex,tNum,tQual,t5,t6,tLink) then return nil end
        local pName,pTex,pNum,pQual,pUsable,pEnchant
        if _G.GetTradePlayerItemInfo then pName,pTex,pNum,pQual,pUsable,pEnchant=_G.GetTradePlayerItemInfo(7) end
        local pLink=_G.GetTradePlayerItemLink and _G.GetTradePlayerItemLink(7)
        if hasSecret(pName,pTex,pNum,pQual,pUsable,pEnchant,pLink) then return nil end
        local tEnch=(type(t5)=="string" and t5~="" and t5) or (type(t6)=="string" and t6~="" and t6) or nil
        local pEnch=(type(pEnchant)=="string" and pEnchant~="" and pEnchant) or (type(pUsable)=="string" and pUsable~="" and pUsable) or nil
        local tID=tonumber(type(tLink)=="string" and tLink:match("item:(%d+)"))
        if (not tID or tID<=0) and type(tName)=="string" and tName~="" and not isRetrievingText(tName) and not hasSecret(tName) and Capture.ResolveItemID then
            tID=Capture.ResolveItemID(H(),_G.MerchantMasterDB,tName)
        end
        local pID=tonumber(type(pLink)=="string" and pLink:match("item:(%d+)"))
        if (not pID or pID<=0) and type(pName)=="string" and pName~="" and not isRetrievingText(pName) and not hasSecret(pName) and Capture.ResolveItemID then
            pID=Capture.ResolveItemID(H(),_G.MerchantMasterDB,pName)
        end
        local cleanTName=(type(tName)=="string" and tName~="" and not isRetrievingText(tName)) and tName or nil
        local cleanPName=(type(pName)=="string" and pName~="" and not isRetrievingText(pName)) and pName or nil
        if not tID and not pID and not tEnch and not pEnch and not cleanTName and not cleanPName then return nil end
        return {
            targetItemID=tID,targetName=cleanTName,targetEnchant=tEnch,
            playerItemID=pID,playerName=cleanPName,playerEnchant=pEnch,
            enchantment=tEnch or pEnch,
        }
    end
    local function copyTradeList(list)
        local out={}
        for i,it in ipairs(list or {}) do
            out[i]={itemID=it.itemID,qty=it.qty,before=it.before}
        end
        return out
    end
    local function copyEnchantSlot(es)
        if type(es)~="table" then return nil end
        local out={}
        for k,v in pairs(es) do out[k]=v end
        return out
    end
    local function makeFrozenTradeSnapshot(p,fallback)
        local fb=fallback
        local give=(#p.give>0 and p.give) or (fb and fb.give) or {}
        local take=(#p.take>0 and p.take) or (fb and fb.take) or {}
        local pGold=(p.playerGold>0 and p.playerGold) or (fb and fb.playerGold) or 0
        local tGold=(p.targetGold>0 and p.targetGold) or (fb and fb.targetGold) or 0
        local partner=(p.partner and p.partner~="" and p.partner) or (fb and fb.partner) or nil
        local ench=p.enchantSlot or (fb and fb.enchantSlot) or nil
        return {
            partner=partner,
            playerGold=pGold,
            targetGold=tGold,
            give=copyTradeList(give),
            take=copyTradeList(take),
            enchantSlot=copyEnchantSlot(ench),
        }
    end
    local function hasNonEmptyTradeEdit(live,snap)
        if not live or not snap then return false end
        local liveHasData=(#live.give>0 or #live.take>0 or (live.playerGold or 0)>0 or (live.targetGold or 0)>0)
        if not liveHasData then return false end
        if (live.playerGold or 0)>0 and live.playerGold~=(snap.playerGold or 0) then return true end
        if (live.targetGold or 0)>0 and live.targetGold~=(snap.targetGold or 0) then return true end
        local function listEdited(curList,snapList)
            if #curList==0 then return false end
            if #curList>#snapList then return true end
            local snapByID={}
            for _,s in ipairs(snapList) do snapByID[s.itemID]=(snapByID[s.itemID] or 0)+s.qty end
            for _,c in ipairs(curList) do
                if not snapByID[c.itemID] or c.qty~=snapByID[c.itemID] then return true end
            end
            return false
        end
        if listEdited(live.give,snap.give or {}) then return true end
        if listEdited(live.take,snap.take or {}) then return true end
        return false
    end
    local function emitTradeItems(kind,items,total,negative,party)
        local weights,sum={},0
        for i,it in ipairs(items) do
            local unit=Store.EstimateCraftOrMarketCost and Store.EstimateCraftOrMarketCost(it.itemID) or 0
            weights[i]=math.max(1,math.floor((tonumber(unit) or 0)*it.qty+0.5)); sum=sum+weights[i]
        end
        local used=0
        for i,it in ipairs(items) do
            local amount=i==#items and total-used or math.floor(total*weights[i]/math.max(1,sum)+0.5); used=used+amount
            local extra={}
            for k,v in pairs(party) do extra[k]=v end
            append(kind,it.itemID,it.qty,math.floor(amount/math.max(1,it.qty)+0.5),negative and -amount or amount,"Trade",extra)
        end
    end
    tradeItems=function(which,prevItems)
        local out,byID,prevBefore={},{},{}
        for _,it in ipairs(prevItems or {}) do
            if it.itemID and prevBefore[it.itemID]==nil then prevBefore[it.itemID]=it.before end
        end
        local countFn=_G.GetNumTradeSlots
        local n=6; if countFn then n=countFn(which) end
        if hasSecret(n) then return out end
        for i=1,tonumber(n) or 6 do
            local name,texture,num,quality,isUsable
            local infoFn=_G[which==1 and "GetTradePlayerItemInfo" or "GetTradeTargetItemInfo"]
            if infoFn then name,texture,num,quality,isUsable=infoFn(i) end
            local link=_G[which==1 and "GetTradePlayerItemLink" or "GetTradeTargetItemLink"] and _G[which==1 and "GetTradePlayerItemLink" or "GetTradeTargetItemLink"](i)
            if hasSecret(name,texture,num,quality,isUsable,link) then return {} end
            local id=tonumber(type(link)=="string" and link:match("item:(%d+)"))
            if (not id or id<=0) and type(name)=="string" and name~="" and not isRetrievingText(name) and not hasSecret(name) and Capture.ResolveItemID then
                id=Capture.ResolveItemID(H(),_G.MerchantMasterDB,name)
            end
            if id and id>0 then
                local q=math.max(1,posNum(num) or 1)
                local existing=byID[id]
                if existing then
                    existing.qty=existing.qty+q
                else
                    local entry={itemID=id,qty=q,before=prevBefore[id]~=nil and prevBefore[id] or itemCount(id)}
                    byID[id]=entry
                    out[#out+1]=entry
                end
            end
        end
        return out
    end
    stageTrade=function(isNew)
        local previous=not isNew and ws3.pendingTrade or nil
        if previous and (previous.closed or previous.confirmed) then return end
        local setting=(_G.MerchantMasterDB or {}).anTrackTrades or "auto"
        if setting=="off" then ws3.pendingTrade=nil; return end
        local partner=_G.UnitName and _G.UnitName("NPC")
        local playerGold,targetGold=0,0
        if _G.GetPlayerTradeMoney then playerGold=_G.GetPlayerTradeMoney() end
        if _G.GetTargetTradeMoney then targetGold=_G.GetTargetTradeMoney() end
        if hasSecret(partner,playerGold,targetGold) then return end
        local prevSnap=previous and previous.frozenSnapshot or nil
        if (not partner or partner=="") and previous then partner=previous.partner or (prevSnap and prevSnap.partner) end
        playerGold=tonumber(playerGold) or 0; targetGold=tonumber(targetGold) or 0
        local give=tradeItems(1,previous and (#previous.give>0 and previous.give or (prevSnap and prevSnap.give)))
        local take=tradeItems(2,previous and (#previous.take>0 and previous.take or (prevSnap and prevSnap.take)))
        local enchantSlot=readTradeEnchantSlot()
        ws3.pendingTrade={
            partner=partner,playerGold=playerGold,targetGold=targetGold,
            give=give,take=take,enchantSlot=enchantSlot,
            frozenSnapshot=prevSnap,
            beforeMoney=previous and previous.beforeMoney or money(),
            at=nowSec(),
            accepted=previous and previous.accepted or false,
            acceptSeen=previous and previous.acceptSeen or false,
            confirmed=false,closed=false,closedAt=nil,
        }
    end
    ws3.acceptTradeUpdate=function(player,target)
        local pAcc,tAcc=tonumber(player)==1,tonumber(target)==1
        if pAcc or tAcc then
            local prevBefore=ws3.pendingTrade
            if not ws3.pendingTrade or (not ws3.pendingTrade.closed and not ws3.pendingTrade.confirmed) then stageTrade(false) end
            if ws3.pendingTrade then
                ws3.pendingTrade.acceptSeen=true
                ws3.pendingTrade.accepted=(pAcc and tAcc)
                ws3.pendingTrade.at=nowSec()
                if pAcc and tAcc then
                    ws3.pendingTrade.frozenSnapshot=makeFrozenTradeSnapshot(ws3.pendingTrade,prevBefore and (prevBefore.frozenSnapshot or prevBefore) or nil)
                elseif ws3.pendingTrade.frozenSnapshot and hasNonEmptyTradeEdit(ws3.pendingTrade,ws3.pendingTrade.frozenSnapshot) then
                    ws3.pendingTrade.frozenSnapshot=nil
                end
            end
        elseif ws3.pendingTrade and not ws3.pendingTrade.closed and not ws3.pendingTrade.confirmed then
            if ws3.pendingTrade.frozenSnapshot then
                stageTrade(false)
                if ws3.pendingTrade and hasNonEmptyTradeEdit(ws3.pendingTrade,ws3.pendingTrade.frozenSnapshot) then
                    ws3.pendingTrade.frozenSnapshot=nil
                    ws3.pendingTrade.accepted=false
                    ws3.pendingTrade.acceptSeen=false
                end
            else
                ws3.pendingTrade.accepted=false; ws3.pendingTrade.acceptSeen=false
            end
        end
    end
    completeTrade=function(force)
        local p=ws3.pendingTrade
        if not p then return end
        local now=nowSec()
        if p.closedAt and now-p.closedAt>15 then ws3.pendingTrade=nil; return end
        if not p.closedAt and now-p.at>600 then ws3.pendingTrade=nil; return end
        if force then p.confirmed=true end
        if not p.confirmed and not (p.closed and p.accepted) then return end
        local snap=p.frozenSnapshot
        if snap then
            if #p.give<#snap.give then p.give=copyTradeList(snap.give) end
            if #p.take<#snap.take then p.take=copyTradeList(snap.take) end
            if p.playerGold==0 and (snap.playerGold or 0)>0 then p.playerGold=snap.playerGold end
            if p.targetGold==0 and (snap.targetGold or 0)>0 then p.targetGold=snap.targetGold end
            if (not p.partner or p.partner=="") and snap.partner and snap.partner~="" then p.partner=snap.partner end
            if not p.enchantSlot and snap.enchantSlot then p.enchantSlot=copyEnchantSlot(snap.enchantSlot) end
        end
        local partner=p.partner or ""
        local ownChar=ownAlt(partner); local internal=(ownChar~=nil); local curMoney=money(); local delta=curMoney-p.beforeMoney
        local internalFlag=internal or nil
        local netSpend=math.max(0,p.playerGold-p.targetGold)
        local netReceive=math.max(0,p.targetGold-p.playerGold)
        local function changedItems(items,gain)
            for _,it in ipairs(items) do
                local afterCount=itemCount(it.itemID)
                if (gain and afterCount>(it.before or 0)) or (not gain and afterCount<(it.before or 0)) then return true end
            end
            return false
        end
        local function finishCashSync(cashMoved)
            local latest=money()
            if cashMoved or latest~=p.beforeMoney then
                ws3.lastMoney=latest
                if ws3.lootSession then ws3.lootSession.suppressMoney=true end
            end
        end
        if #p.give>0 and #p.take>0 then
            local okSwap=false
            if netSpend>0 then okSwap=p.confirmed or delta<=-netSpend or changedItems(p.take,true) or changedItems(p.give,false)
            elseif netReceive>0 then okSwap=p.confirmed or delta>=netReceive or changedItems(p.give,false) or changedItems(p.take,true)
            else okSwap=p.confirmed or changedItems(p.take,true) or changedItems(p.give,false) end
            if not okSwap then return end
            ws3.pendingTrade=nil
            emitTradeItems("TRADE_BUY",p.take,netSpend,true,{seller=partner,counterparty=partner,internal=internalFlag})
            emitTradeItems("TRADE_SELL",p.give,netReceive,false,{buyer=partner,counterparty=partner,internal=internalFlag})
            finishCashSync(netSpend>0 or netReceive>0)
            return
        end
        local kind,items,total,negative,party,transferDelta
        if #p.take>0 and netSpend>0 then
            if p.confirmed or delta<=-netSpend or changedItems(p.take,true) then
                kind,items,total,negative,party="TRADE_BUY",p.take,netSpend,true,{seller=partner,counterparty=partner,internal=internalFlag}
            end
        elseif #p.give>0 and netReceive>0 then
            if p.confirmed or delta>=netReceive or changedItems(p.give,false) then
                kind,items,total,negative,party="TRADE_SELL",p.give,netReceive,false,{buyer=partner,counterparty=partner,internal=internalFlag}
            end
        elseif #p.take>0 and #p.give==0 and netReceive>0 then
            if p.confirmed or delta>=netReceive or changedItems(p.take,true) then
                kind,items,total,negative,party="TRADE_BUY",p.take,0,true,{seller=partner,counterparty=partner,internal=internalFlag}
                transferDelta=netReceive
            end
        elseif #p.give>0 and #p.take==0 and netSpend>0 then
            if p.confirmed or delta<=-netSpend or changedItems(p.give,false) then
                kind,items,total,negative,party="TRADE_SELL",p.give,0,false,{buyer=partner,counterparty=partner,internal=internalFlag}
                transferDelta=-netSpend
            end
        elseif #p.take>0 and p.playerGold==p.targetGold and (p.confirmed or changedItems(p.take,true)) then
            kind,items,total,negative,party="TRADE_BUY",p.take,0,true,{seller=partner,counterparty=partner,internal=internalFlag}
        elseif #p.give>0 and (p.confirmed or changedItems(p.give,false)) then
            kind,items,total,negative,party="TRADE_SELL",p.give,0,false,{buyer=partner,counterparty=partner,internal=internalFlag}
        elseif #p.give==0 and #p.take==0 then
            local expected=p.targetGold-p.playerGold
            if p.confirmed and expected~=0 then
                ws3.pendingTrade=nil
                append("MONEY_TRANSFER",0,0,0,expected,"Trade",{counterparty=partner,direction=expected<0 and "out" or "in",internal=internalFlag,pairKey=internal and (tostring(Store.CurrentCharAndEcon())..":"..partner..":"..tostring(p.at)) or nil})
                finishCashSync(true)
                return
            elseif delta~=0 and ((p.playerGold>p.targetGold and delta<0) or (p.targetGold>p.playerGold and delta>0)) then
                ws3.pendingTrade=nil
                append("MONEY_TRANSFER",0,0,0,delta,"Trade",{counterparty=partner,direction=delta<0 and "out" or "in",internal=internalFlag,pairKey=internal and (tostring(Store.CurrentCharAndEcon())..":"..partner..":"..tostring(p.at)) or nil})
                finishCashSync(true)
                return
            end
        end
        if not kind then return end
        ws3.pendingTrade=nil
        emitTradeItems(kind,items,total,negative,party)
        if transferDelta and transferDelta~=0 then
            append("MONEY_TRANSFER",0,0,0,transferDelta,"Trade",{counterparty=partner,direction=transferDelta<0 and "out" or "in",internal=internalFlag,pairKey=internal and (tostring(Store.CurrentCharAndEcon())..":"..partner..":"..tostring(p.at)) or nil})
        end
        finishCashSync(total>0 or (transferDelta~=nil and transferDelta~=0))
    end
end
local function snapshotGuildBank(opts)
    if not Capture.GetCapabilities or not Capture.GetCapabilities().guildBank or not ns.Inventory then return end
    local guild=_G.GetGuildInfo and _G.GetGuildInfo("player")
    local n=_G.GetNumGuildBankTabs and _G.GetNumGuildBankTabs()
    if hasSecret(guild,n) or type(guild)~="string" or guild=="" then return end
    local activeTab = _G.GetCurrentGuildBankTab and _G.GetCurrentGuildBankTab()
    if hasSecret(activeTab) then activeTab = nil else activeTab = tonumber(activeTab) end
    local tabs={}
    for tab=1,tonumber(n) or 0 do
        local slots={}
        for slot=1,98 do
            local texture,count
            if _G.GetGuildBankItemInfo then texture,count=_G.GetGuildBankItemInfo(tab,slot) end
            local link=_G.GetGuildBankItemLink and _G.GetGuildBankItemLink(tab,slot)
            if hasSecret(texture,count,link) then return end
            local id=tonumber(type(link)=="string" and link:match("item:(%d+)"))
            if id and id>0 then slots[id]=(slots[id] or 0)+(tonumber(count) or 1) end
        end
        tabs[tab]=slots
    end
    local _,econ=Store.CurrentCharAndEcon()
    local gold=0; if _G.GetGuildBankMoney then gold=_G.GetGuildBankMoney() end
    if not hasSecret(gold) then
        ns.Inventory.CaptureGuildSnapshot(guild,econ,tabs,gold,{ activeTab = activeTab, preserveEmpty = type(opts)=="table" and opts.preserveEmpty == true })
    end
end
local function prunePendingMoney(now)
    local q=ws3.pendingMoneyQueue
    local i=1
    while i<=#q do
        if now-(q[i].at or 0)>ws3.pendingMoneyTTL then table.remove(q,i) else i=i+1 end
    end
end
local function enqueuePendingMoney(entry)
    local now=nowSec()
    prunePendingMoney(now)
    entry.at=entry.at or now
    local q=ws3.pendingMoneyQueue
    q[#q+1]=entry
    while #q>ws3.maxPendingMoney do table.remove(q,1) end
end
local function clearPendingMoneyQueue()
    local q=ws3.pendingMoneyQueue
    for i=#q,1,-1 do q[i]=nil end
end
local function cacheTrainerServices()
    local h=H()
    if h and h.TrainerServices and type(h.TrainerServices.IsScanning)=="function" then
        local okS,scanning=pcall(h.TrainerServices.IsScanning)
        if okS and not hasSecret(scanning) and scanning==true then return end
    end
    ws3.trainerCache={}
    if type(_G.GetNumTrainerServices)~="function" then return end
    local n=_G.GetNumTrainerServices()
    if hasSecret(n) or not tonumber(n) then return end
    for i=1,tonumber(n) do
        local name,subText,category
        if type(_G.GetTrainerServiceInfo)=="function" then name,subText,category=_G.GetTrainerServiceInfo(i) end
        local cost
        if type(_G.GetTrainerServiceCost)=="function" then cost=_G.GetTrainerServiceCost(i) end
        if not hasSecret(name,subText,category,cost) and type(name)=="string" and name~="" then
            ws3.trainerCache[i]={name=name,cost=tonumber(cost) or 0}
        end
    end
end
local function consumePendingMoney(delta)
    if not delta or delta==0 then return false end
    local q=ws3.pendingMoneyQueue
    local now=nowSec()
    prunePendingMoney(now)
    if #q==0 then return false end
    local spent=delta<0 and (-delta) or 0
    local gained=delta>0 and delta or 0
    local function matchesSign(e)
        if delta<0 then return e.kind=="TRAINER_FEE" or e.kind=="GUILD_DEPOSIT" or e.kind=="AH_BID" end
        return e.kind=="GUILD_WITHDRAW"
    end
    local matchIdx
    for i=1,#q do
        local e=q[i]
        if matchesSign(e) then
            local expected=(delta<0) and (posNum(e.cost,e.amount) or 0) or (posNum(e.amount) or 0)
            local actual=(delta<0) and spent or gained
            if expected>0 and actual==expected then matchIdx=i; break end
        end
    end
    if not matchIdx then
        for i=1,#q do
            if matchesSign(q[i]) then matchIdx=i; break end
        end
    end
    if not matchIdx then return false end
    local e=table.remove(q,matchIdx)
    if e.kind=="TRAINER_FEE" then
        append("TRAINER_FEE",0,1,spent,-spent,"Trainer",{name=e.name})
    elseif e.kind=="GUILD_DEPOSIT" then
        append("GUILD_DEPOSIT",0,1,spent,-spent,"Guild Bank",{guild=e.guild,direction="out"})
    elseif e.kind=="GUILD_WITHDRAW" then
        append("GUILD_WITHDRAW",0,1,gained,gained,"Guild Bank",{guild=e.guild,direction="in"})
    elseif e.kind=="AH_BID" then
        local qty=math.max(1,tonumber(e.qty) or 1)
        local unit=math.floor(spent/qty+0.5)
        append("AH_BID",e.itemID or 0,qty,unit,-spent,"Auction House",{auctionID=e.auctionID,isBid=true,name=e.name,itemLink=e.itemLink})
        ws3.recentAHBids[#ws3.recentAHBids+1]={itemID=e.itemID or 0,auctionID=e.auctionID,qty=qty,amount=spent,at=now,itemLink=e.itemLink,itemKey=e.itemKey,itemName=e.itemName}
        while #ws3.recentAHBids>128 do table.remove(ws3.recentAHBids,1) end
    end
    return true
end
function Capture.GetCapabilities()
    local function exists(tbl,key) return safeTable(tbl) and type(tbl[key])=="function" end
    local bank=_G.C_Bank; local bankEnum
    if safeTable(_G.Enum) and type(_G.Enum)=="table" and safeTable(_G.Enum.BankType) then bankEnum=_G.Enum.BankType end
    local accountBank=bankEnum and bankEnum.Account
    return {craftingOrders=safeTable(_G.C_CraftingOrders) and type(_G.C_CraftingOrders)=="table",garrison=safeTable(_G.C_Garrison) and type(_G.C_Garrison)=="table",warbank=safeTable(bank) and type(bank)=="table" and safeTable(bankEnum) and not hasSecret(accountBank) and type(accountBank)=="number",guildBank=exists(_G,"CanGuildBankRepair") or exists(_G,"GetGuildBankMoney") or (type(_G.GetNumGuildBankTabs)=="function" and type(_G.GetGuildBankItemInfo)=="function")}
end
function Capture._StageSendMail(name,subject) stageSendMail(name,subject) end
function Capture._StageRepair() stageRepair() end
function Capture.InstallHooks()
    ws3.lastMoney=ws3.lastMoney or money()
    if ws3.lastDurability==nil then ws3.lastDurability=durabilitySnapshot() end
    local ah=_G.C_AuctionHouse
    if ah and not (_G.IsUsingLegacyAuctionClient and _G.IsUsingLegacyAuctionClient()) then
        hook(ah,"StartCommoditiesPurchase","AH_BUY",function(id,qty) ws3.pendingCommodity={itemID=id,qty=qty,unit=0,total=0} end)
        hook(ah,"CancelCommoditiesPurchase","AH_BUY",function() ws3.pendingCommodity=nil end)
        hook(ah,"PlaceBid","AH_BUY",function(id,amount)
            if hasSecret(id,amount) then return end
            local amt=tonumber(amount) or 0
            if amt<=0 then return end
            local info
            if type(ah.GetAuctionInfoByID)=="function" then
                local okAI,liveInfo=pcall(ah.GetAuctionInfoByID,id)
                if okAI and safeTable(liveInfo) and auctionItem(liveInfo) then info=liveInfo end
            end
            if not info then info=ownedAuction(id) or ws3.auctionCache[id] end
            if not info and ws3.lastSearchedItemKey~=nil and ah.GetNumItemSearchResults and ah.GetItemSearchResultInfo then
                local count=ah.GetNumItemSearchResults(ws3.lastSearchedItemKey)
                if not hasSecret(count) and tonumber(count) then
                    local limit=math.min(tonumber(count),ws3.auctionCacheMax or 4000)
                    for i=1,limit do
                        local r=ah.GetItemSearchResultInfo(ws3.lastSearchedItemKey,i)
                        if safeTable(r) and not hasSecret(r.auctionID) and r.auctionID==id then
                            Capture.CacheAuctionInfo(r,ws3.lastSearchedItemKey)
                            info=r
                            break
                        end
                    end
                end
            end
            if not info and ah.GetBrowseResults then local results=ah.GetBrowseResults(); if safeTable(results) then for _,r in ipairs(results) do if safeTable(r) and not hasSecret(r.auctionID) and r.auctionID==id then info=r; break end end end end
            if not safeTable(info) then return end
            local iid=auctionItem(info)
            if not iid or hasSecret(iid,info.quantity,info.buyoutAmount) then return end
            local qty=math.max(1,posNum(info.quantity) or 1)
            if qty>1 then
                local isMultiOwnerBucket=false
                if not hasSecret(info.totalNumberOfOwners) and (tonumber(info.totalNumberOfOwners) or 0)>1 then
                    isMultiOwnerBucket=true
                elseif safeTable(info.owners) and #info.owners>1 then
                    isMultiOwnerBucket=true
                end
                if isMultiOwnerBucket then
                    qty=1
                else
                    local maxStack
                    if _G.C_Item and type(_G.C_Item.GetItemMaxStackSizeByID)=="function" then
                        local okMS,ms=pcall(_G.C_Item.GetItemMaxStackSizeByID,iid)
                        if okMS and not hasSecret(ms) and tonumber(ms) and tonumber(ms)>=1 then maxStack=tonumber(ms) end
                    end
                    if not maxStack then
                        local getInfo=(_G.C_Item and type(_G.C_Item.GetItemInfo)=="function" and _G.C_Item.GetItemInfo) or _G.GetItemInfo
                        if type(getInfo)=="function" then
                            local query=(not hasSecret(info.itemLink) and type(info.itemLink)=="string" and info.itemLink~="" and info.itemLink) or iid
                            local okGI,_,_,_,_,_,_,_,ms=pcall(getInfo,query)
                            if okGI and not hasSecret(ms) and tonumber(ms) and tonumber(ms)>=1 then maxStack=tonumber(ms) end
                        end
                    end
                    if maxStack then qty=math.min(qty,math.floor(maxStack)) end
                end
            end
            local buyout=tonumber(info.buyoutAmount)
            if buyout and buyout>0 and buyout==amt then
                ws3.pendingBid=Capture._h.buildPendingBid(id,iid,qty,amt,true,info)
            else
                local pb=Capture._h.buildPendingBid(id,iid,qty,amt,false,info)
                ws3.pendingBid=pb
                local nm=pb.itemName or (Model and Model.ItemName and Model.ItemName(iid))
                enqueuePendingMoney({kind="AH_BID",amount=amt,cost=amt,auctionID=id,itemID=iid,qty=qty,name=nm,itemLink=pb.itemLink,itemKey=pb.itemKey,itemName=pb.itemName})
            end
        end)
        local function hookPost(key,isCommodity)
            if type(ah[key])~="function" then return end
            if _G.hooksecurefunc then
                hook(ah,key,"AH_POST",function(...) queuePost(isCommodity,nil,...) end)
                return
            end
            local registry=ws3.hooked[ah]; if not registry then registry={}; ws3.hooked[ah]=registry end
            if registry[key]==ah[key] then return end
            local original=ah[key]
            local function pack(...) return {n=select("#",...),...} end
            ah[key]=function(...)
                local result=pack(original(...))
                if ready() and not hasSecret(...) then
                    local nc=(not hasSecret(result[1]) and result[1]==true)
                    Store.ProbeLog("AH_POST","hook "..key.." args="..select("#",...))
                    safeCall("AH_POST",queuePost,isCommodity,nc,...)
                end
                return unpackFn(result,1,result.n)
            end
            registry[key]=ah[key]
        end
        hookPost("PostItem",false)
        hookPost("PostCommodity",true)
        local function handleConfirmPost(isCommodity,...)
            local q=ws3.pendingPostQueue
            local loc=...
            local targetID=loc~=nil and locationID(loc) or nil
            local p=nil
            for i=#q,1,-1 do
                local cand=q[i]
                if (not targetID or cand.itemID==targetID) and (cand.commodity==isCommodity) then
                    p=cand; break
                end
            end
            if not p and #q>0 then p=q[#q] end
            if p then
                p.needsConfirmation=false; p.unverified=false; p.at=nowSec()
                after(30,function()
                    if ready() and ws3.isPendingPostQueued(p) and not isPendingPostAwaitingConfirm(p) then
                        safeCall("AH_POST",confirmPost,true,nil,p)
                    end
                end)
            elseif not (ws3.lastConfirmedPost and nowSec()-ws3.lastConfirmedPost.at<30) then
                queuePost(isCommodity,false,...)
            end
        end
        hook(ah,"ConfirmPostItem","AH_POST",function(...) handleConfirmPost(false,...) end)
        hook(ah,"ConfirmPostCommodity","AH_POST",function(...) handleConfirmPost(true,...) end)
        hook(ah,"QueryOwnedAuctions","INVENTORY",function()
            ws3.ownedQueriedInSession=true
        end)
        hook(ah,"CancelAuction","AH_CANCEL",function(id)
            ws3.noteCancelBurst()
            ws3.canceledInSession=true
            local info=ownedAuction(id); local iid=auctionItem(info); if not iid then return end
            local cost=ah.GetCancelCost and ah.GetCancelCost(id) or 0
            if hasSecret(iid,info.quantity,cost,info.unitPrice,info.buyoutAmount,info.bidAmount) then return end
            local qty=math.max(1,posNum(info.quantity) or 1)
            local unit=posNum(info.unitPrice) or math.floor((posNum(info.buyoutAmount,info.bidAmount) or 0)/qty+0.5)
            local now=nowSec()
            local nm=ownedAuctionName(info)
            local _,cName,variant=Capture._h.resolveVariant(iid,info.itemLink,nm,info.itemKey)
            nm=cName or nm
            ws3.prunePendingCancels(now,ws3.pendingCancels[id]==nil and 256 or nil)
            ws3.pendingCancels[id]={auctionID=id,itemID=iid,qty=qty,unitPrice=unit,cost=tonumber(cost) or 0,at=now,name=nm,variant=variant}
        end)
    end
    for _,name in ipairs({"TakeInboxMoney","AutoLootMailItem","TakeInboxItem"}) do installMailPreHook(name,"_preTakeMail") end
    installMailPreHook("ReturnInboxItem","_preReturnMail")
    installBeforeHook(_G,"SendMail",function(recipient,subject) stageSendMail(recipient,subject) end)
    hook(_G,"SetSendMailMoney","MAIL",function(amount) if not hasSecret(amount) then ws3.stagedSendMoney=tonumber(amount); snapshotCompose() end end)
    hook(_G,"SetSendMailCOD","MAIL",function(amount) if not hasSecret(amount) then ws3.stagedSendCOD=tonumber(amount); snapshotCompose() end end)
    hook(_G,"ClickSendMailItemButton","MAIL",function() snapshotCompose() end)
    hook(_G,"RepairAllItems","REPAIR",function(guild) if not guild then stageRepair() end end)
    hook(_G,"BuybackItem","VENDOR_BUYBACK",function(index)
        local entry=ws3.buybackCache[index] or readBuyback(index); if not entry then return end
        local id=entry.itemID
        local inventory=(db().inventory or {})[Store.CurrentCharAndEcon()]
        local beforeCount=entry.beforeCount or (inventory and inventory.bags and (inventory.bags[id] or 0)) or itemCount(id)
        ws3.pendingBuyback={itemID=id,qty=entry.qty,cost=entry.cost,before=ws3.lastMoney or money(),at=nowSec(),beforeCount=beforeCount}
    end)
    hook(_G,"PickupInventoryItem","REPAIR",function(slot) if repairMode() and not hasSecret(slot) then stageRepair() end end)
    installMailPreHook("DeleteInboxItem","_preDeleteMail")
    hook(_G,"BuyMerchantItem","VENDOR_BUY",buyMerchant)
    local function usedContainer(bag,slot,...) if repairMode() then stageRepair() end; ws3.recentContainer={at=nowSec()}; useBag(bag,slot,...) end
    hook(_G.C_Container,"UseContainerItem","CONTAINER",usedContainer)
    hook(_G,"UseContainerItem","CONTAINER",usedContainer)
    local function pickedContainer(bag,slot)
        local id,qty=bagInfo(bag,slot); if id then ws3.cursorItem={itemID=id,qty=qty} end
    end
    hook(_G.C_Container,"PickupContainerItem","CONTAINER",pickedContainer)
    hook(_G,"PickupContainerItem","CONTAINER",pickedContainer)
    hook(_G,"SellCursorItem","VENDOR_SELL",function()
        if not merchantOpen() then return end
        if _G.GetCursorInfo then
            local typ,id,link=_G.GetCursorInfo()
            if not hasSecret(typ,id,link) and typ=="item" then queueVendorSell(tonumber(id) or itemID(link),ws3.cursorItem and ws3.cursorItem.qty or 1); ws3.cursorItem=nil; return end
        end
        if ws3.cursorItem then queueVendorSell(ws3.cursorItem.itemID,ws3.cursorItem.qty); ws3.cursorItem=nil end
    end)
    hook(_G.C_MerchantFrame,"SellAllJunkItems","VENDOR_SELL",queueJunkSale)
    hook(_G,"GetQuestReward","QUEST",stashQuest)
    hook(_G,"BuyTrainerService","TRAINER_FEE",function(index)
        if hasSecret(index) then return end
        local idx=tonumber(index)
        local cached=idx and ws3.trainerCache[idx] or nil
        local cost=cached and cached.cost or 0
        local name=cached and cached.name or nil
        if (not name or cost<=0) and idx then
            if type(_G.GetTrainerServiceInfo)=="function" then
                local n=_G.GetTrainerServiceInfo(idx)
                if not hasSecret(n) and type(n)=="string" and n~="" then name=name or n end
            end
            if cost<=0 and type(_G.GetTrainerServiceCost)=="function" then
                local c=_G.GetTrainerServiceCost(idx)
                if not hasSecret(c) and tonumber(c) then cost=tonumber(c) end
            end
        end
        if cost>0 then
            enqueuePendingMoney({kind="TRAINER_FEE",cost=cost,amount=cost,name=name or "Trainer Service"})
        end
    end)
    hook(_G,"DepositGuildBankMoney","GUILD_DEPOSIT",function(amount)
        if hasSecret(amount) then return end
        local amt=tonumber(amount) or 0
        if amt<=0 then return end
        local guild=_G.GetGuildInfo and _G.GetGuildInfo("player")
        if hasSecret(guild) then guild=nil end
        enqueuePendingMoney({kind="GUILD_DEPOSIT",amount=amt,cost=amt,guild=guild})
    end)
    hook(_G,"WithdrawGuildBankMoney","GUILD_WITHDRAW",function(amount)
        if hasSecret(amount) then return end
        local amt=tonumber(amount) or 0
        if amt<=0 then return end
        local guild=_G.GetGuildInfo and _G.GetGuildInfo("player")
        if hasSecret(guild) then guild=nil end
        enqueuePendingMoney({kind="GUILD_WITHDRAW",amount=amt,guild=guild})
    end)
end

local function coinText(s)
    if type(s)~="string" then return 0 end
    local gold=tonumber(s:match("(%d+)%s*[Gg]old")) or tonumber(s:match("(%d+)%s*g%f[%A]")) or 0
    local silver=tonumber(s:match("(%d+)%s*[Ss]ilver")) or tonumber(s:match("(%d+)%s*s%f[%A]")) or 0
    local copper=tonumber(s:match("(%d+)%s*[Cc]opper")) or tonumber(s:match("(%d+)%s*c%f[%A]")) or 0
    return gold*10000+silver*100+copper
end
local lootItems
local function lootOpen()
    if ws3.lootSession and not ws3.lootSession.closedAt and (next(ws3.lootSession.items) ~= nil or next(ws3.lootSession.slots) ~= nil) then return end
    if ws3.lootSession and ws3.lootSession.closedAt and lootItems then lootItems() end
    local s=(ws3.lootSession and not ws3.lootSession.closedAt) and ws3.lootSession or {items={},slots={},zone=zone(),beforeMoney=ws3.lastMoney or money(),coinRecorded=0,at=nowSec()}
    ws3.lootSession=s
    local fishing=_G.IsFishingLoot and _G.IsFishingLoot()
    local n=0; if _G.GetNumLootItems then n=_G.GetNumLootItems() end
    if hasSecret(n) then return end
    n=tonumber(n) or 0
    local moneySlotType=_G.LOOT_SLOT_MONEY or (_G.Enum and _G.Enum.LootSlotType and _G.Enum.LootSlotType.Money) or 2
    local currencySlotType=_G.LOOT_SLOT_CURRENCY or (_G.Enum and _G.Enum.LootSlotType and _G.Enum.LootSlotType.Currency) or 3
    for slot=1,n do
        local typ=_G.GetLootSlotType and _G.GetLootSlotType(slot)
        local link=_G.GetLootSlotLink and _G.GetLootSlotLink(slot)
        local _,name,qty,_,_,_,_,_,_,isCoin=_G.GetLootSlotInfo(slot)
        if not hasSecret(typ,link,name,qty,isCoin) then
            if typ==moneySlotType or isCoin then
                s.slots[slot]={coin=coinText(name)}
            elseif typ~=currencySlotType then
                local id=itemID(link); local source="Mob"
                if fishing then source="Fishing"
                elseif ws3.recentGather and nowSec()-ws3.recentGather.at<=5 then source=ws3.recentGather.source
                elseif ws3.recentContainer and nowSec()-ws3.recentContainer.at<=3 then source="Container"
                elseif _G.GetLootSourceInfo then
                    local sources={_G.GetLootSourceInfo(slot)}
                    for _,guid in ipairs(sources) do
                        if not hasSecret(guid) and type(guid)=="string" and guid:match("^GameObject%-") then source="Node"; break end
                    end
                end
                if id then
                    if not s.items[id] then s.items[id]={before=itemCount(id),source=source,recorded=0,offered=0} end
                    s.items[id].offered=s.items[id].offered+(tonumber(qty) or 1)
                end
                s.slots[slot]={itemID=id,qty=tonumber(qty) or 1}
            end
        end
    end
end
local recentlyDestroyedOutputs={}
lootItems = function()
    if not ws3.lootSession then return end
    if ws3.pendingDestroy and nowSec() - ws3.pendingDestroy.at <= 10 then return end
    for id,entry in pairs(ws3.lootSession.items) do
        if recentlyDestroyedOutputs[id] and nowSec()-recentlyDestroyedOutputs[id]<5 then entry.recorded=entry.offered
        else local gained=math.min(entry.offered,math.max(0,itemCount(id)-entry.before)); local delta=gained-entry.recorded; if delta>0 then Store.AddLoot(id,entry.source,ws3.lootSession.zone,delta); entry.recorded=gained end end
    end
end
local function lootMoney(delta)
    if not ws3.lootSession or delta<=0 then return end
    Store.AddLoot(0,"Money",ws3.lootSession.zone,delta); ws3.lootSession.coinRecorded=ws3.lootSession.coinRecorded+delta
end
local gatherSources={Herbalism="Herbalism",["Herb Gathering"]="Herbalism",Mining="Mining",Skinning="Skinning",Disenchant="Disenchant",["Pick Pocket"]="Pick Pocket"}
local craftItems
local function parseCreatedLootMessage(msg)
    if hasSecret(msg) or type(msg)~="string" or msg=="" then return nil end
    local matched=msg:find("^You create:")~=nil
    if not matched then
        for _,fmt in ipairs({_G.LOOT_ITEM_CREATED_SELF_MULTIPLE,_G.LOOT_ITEM_CREATED_SELF}) do
            if type(fmt)=="string" and not hasSecret(fmt) then
                local prefix=fmt:match("^(.-)%%s")
                if prefix and prefix~="" and msg:sub(1,#prefix)==prefix then matched=true; break end
            end
        end
    end
    if not matched then return nil end
    local id=tonumber(msg:match("|Hitem:(%d+):"))
    if not id or id<=0 then return nil end
    local qty=tonumber(msg:match("|h|r%s*x(%d+)") or msg:match("%]%s*x(%d+)")) or 1
    return id,math.max(1,math.floor(qty+0.5))
end
local function chatMsgLoot(msg)
    local p=ws3.pendingCraft; if not p then return end
    if nowSec()-p.at>5 then ws3.pendingCraft=nil; return end
    local id,qty=parseCreatedLootMessage(msg)
    if id and id==p.itemID and qty and qty>0 then
        p.rolls=type(p.rolls)=="table" and p.rolls or {}
        p.rolls[#p.rolls+1]=qty
        p.lootTotal=(tonumber(p.lootTotal) or 0)+qty
        p.at=nowSec()
    end
end
local function castSucceeded(unit,castGUID,spellID)
    if unit~="player" or hasSecret(spellID) then return end
    if spellID==13262 or spellID==51005 or spellID==31252 then
        if ws3.pendingCraft and craftItems then craftItems() end
        if lootItems then lootItems() end
        local snap=ns.Inventory and ns.Inventory.ScanCurrentChar({ skipGear = true }) or nil
        ws3.pendingDestroy={spellID=spellID,before=snap and snap.bags or {},at=nowSec()}
        return
    end
    local activeTrade=ws3.pendingTrade and not ws3.pendingTrade.closed and (nowSec()-(ws3.pendingTrade.at or 0)<=600) and ws3.pendingTrade or nil
    local tradePartner=activeTrade and ((activeTrade.partner and activeTrade.partner~="" and activeTrade.partner) or (activeTrade.frozenSnapshot and activeTrade.frozenSnapshot.partner)) or nil
    if spellID==1804 then
        if activeTrade then
            append("CRAFT",0,0,0,0,"Lockpicking",{spellID=1804,serviceSpell="Pick Lock",counterparty=tradePartner,nonCash=true})
        end
        return
    end
    local idx=Model.GetIndexes and Model.GetIndexes()
    local rec=idx and idx.RECIPE_BY_SPELL and idx.RECIPE_BY_SPELL[spellID]
    if rec then
        local id=rec.outputItemID or rec.itemID
        local isTradeEnchant=activeTrade~=nil and type(rec.prof)=="string" and rec.prof:lower()=="enchanting"
        if (not rec.outputItemID and not rec.itemID) or (tonumber(id)==0) or isTradeEnchant then
            if ws3.pendingCraft and craftItems then craftItems() end
            local reagents={}
            for _,r in ipairs(rec.reagents or {}) do reagents[#reagents+1]={itemID=r.itemID or r[1],qty=(r.qty or r[2] or 0)} end
            append("CRAFT",0,0,0,0,rec.prof or "Enchanting",{reagents=reagents,spellID=spellID,casts=1,serviceSpell=rec.name,counterparty=tradePartner,nonCash=true})
            return
        end
        if id then
            if ws3.pendingCraft and ws3.pendingCraft.spellID==spellID and nowSec()-ws3.pendingCraft.at<=5 then
                ws3.pendingCraft.casts=(ws3.pendingCraft.casts or 1)+1
                ws3.pendingCraft.at=nowSec()
            else
                if ws3.pendingCraft and craftItems then craftItems() end
                ws3.pendingCraft={recipe=rec,spellID=spellID,itemID=id,before=itemCount(id),casts=1,rolls={},lootTotal=0,at=nowSec()}
            end
        end
        return
    end
    local name=(_G.C_Spell and _G.C_Spell.GetSpellName and _G.C_Spell.GetSpellName(spellID)) or (_G.GetSpellInfo and _G.GetSpellInfo(spellID))
    if not hasSecret(name) and gatherSources[name] then ws3.recentGather={source=gatherSources[name],at=nowSec()} end
end
local deGroupSeq = 0
local function resolveDEOutputUnitPrice(id)
    local h = H()
    if h and h.GetItemMarketPrice then
        local usedEval = false
        if h.BeginEval then
            pcall(h.BeginEval, h.app and h.app.getUIPriceBank and h.app.getUIPriceBank())
            usedEval = true
        end
        local ok, val = pcall(h.GetItemMarketPrice, id)
        if usedEval and h.EndEval then pcall(h.EndEval) end
        if ok and not hasSecret(val) and type(val) == "number" and val > 0 then
            return val
        end
    end
    if Store.EstimateCraftOrMarketCost then
        local ok, val = pcall(Store.EstimateCraftOrMarketCost, id)
        if ok and not hasSecret(val) and type(val) == "number" and val > 0 then
            return val
        end
    end
    return 0
end
local function isPreferredDestroySource(spellID, id, qty)
    if not id or id <= 0 then return false end
    local instFn = (_G.C_Item and _G.C_Item.GetItemInfoInstant) or _G.GetItemInfoInstant
    local classID, subClassID
    if type(instFn) == "function" then
        local ok, _, _, _, _, _, cid, scid = pcall(instFn, id)
        if ok and not hasSecret(cid, scid) then
            classID = tonumber(cid)
            subClassID = tonumber(scid)
        end
    end
    if spellID == 13262 then
        local infoFn = (_G.C_Item and _G.C_Item.GetItemInfo) or _G.GetItemInfo
        local quality
        if type(infoFn) == "function" then
            local ok, _, _, q, _, _, _, _, _, _, _, _, cid = pcall(infoFn, id)
            if ok and not hasSecret(q, cid) then
                quality = tonumber(q)
                if not classID then classID = tonumber(cid) end
            end
        end
        if classID == 2 or classID == 4 then
            return quality == nil or (quality >= 2 and quality <= 4)
        end
        return false
    elseif spellID == 51005 then
        if classID == 7 and subClassID == 9 then return true end
        return (qty or 0) >= 5
    elseif spellID == 31252 then
        if classID == 7 and subClassID == 7 then return true end
        return (qty or 0) >= 5
    end
    return false
end
local function destroyItems()
    local p=ws3.pendingDestroy; if not p then return false end
    if nowSec()-p.at>10 then ws3.pendingDestroy=nil; return false end
    local snap=ns.Inventory and ns.Inventory.ScanCurrentChar({ skipGear = true }) or nil; if not snap then return false end
    local lost, gained={},{}
    for id,qty in pairs(p.before or {}) do local nid=tonumber(id); local n=math.max(0,qty-((snap.bags or {})[id] or 0)); if nid and nid>0 and n>0 then lost[#lost+1]={itemID=nid,qty=n} end end
    for id,qty in pairs(snap.bags or {}) do local nid=tonumber(id); local n=math.max(0,qty-((p.before or {})[id] or 0)); if nid and nid>0 and n>0 then gained[#gained+1]={itemID=nid,qty=n} end end
    if #lost==0 or #gained==0 then return true end
    table.sort(lost, function(a, b)
        local pa = isPreferredDestroySource(p.spellID, a.itemID, a.qty)
        local pb = isPreferredDestroySource(p.spellID, b.itemID, b.qty)
        if pa ~= pb then return pa end
        return a.itemID < b.itemID
    end)
    table.sort(gained, function(a, b) return a.itemID < b.itemID end)
    ws3.pendingDestroy=nil
    local source=lost[1]; local outputs={}; local totalWeight=0
    db().destroyHistory=type(db().destroyHistory)=="table" and db().destroyHistory or {}
    if p.spellID==13262 then
        local deItems,totalMarketValue,totalUnits={},0,0
        for _,o in ipairs(gained) do
            local unit=resolveDEOutputUnitPrice(o.itemID)
            local mval=math.floor(unit*o.qty+0.5)
            local weight=math.max(1,mval)
            totalWeight=totalWeight+weight
            totalMarketValue=totalMarketValue+mval
            totalUnits=totalUnits+o.qty
            deItems[#deItems+1]={itemID=o.itemID,qty=o.qty,unit=unit,marketValue=mval,weight=weight}
            outputs[#outputs+1]=tostring(o.itemID)..":"..tostring(o.qty)..":"..tostring(weight)
        end
        local encoded=table.concat(outputs,";")
        deGroupSeq=deGroupSeq+1
        local deGroup="de:"..tostring(nowSec())..":"..tostring(source.itemID)..":"..tostring(deGroupSeq)
        for _,o in ipairs(gained) do recentlyDestroyedOutputs[o.itemID]=nowSec() end
        local row=append("DISENCHANT_BROKEN",source.itemID,source.qty,0,0,"Disenchanting",{spellID=p.spellID,deGroup=deGroup,outputs=encoded,estValue=totalMarketValue,nonCash=true})
        local srcBasis=(row and tonumber(row.cogs)) or 0
        local srcName=(Model and Model.ItemName and Model.ItemName(source.itemID)) or ("Item #"..tostring(source.itemID))
        local usedBasis,histOutputs=0,{}
        for idx,o in ipairs(deItems) do
            local allocBasis=0
            if srcBasis>0 then
                if idx==#deItems then
                    allocBasis=math.max(0,srcBasis-usedBasis)
                else
                    local ratio=(totalMarketValue>0) and (o.marketValue/totalMarketValue) or (o.qty/math.max(1,totalUnits))
                    allocBasis=math.floor(srcBasis*ratio)
                end
                usedBasis=usedBasis+allocBasis
            end
            o.allocBasis=allocBasis
            local unitBasis=math.floor(allocBasis/math.max(1,o.qty)+0.5)
            histOutputs[#histOutputs+1]={itemID=o.itemID,qty=o.qty,allocCost=allocBasis,marketValue=o.marketValue}
            append("DISENCHANT_RECEIVE",o.itemID,o.qty,unitBasis,0,"From: "..srcName,{
                spellID=p.spellID,deGroup=deGroup,srcItemID=source.itemID,srcName=srcName,
                srcQty=source.qty,allocBasis=allocBasis,marketValue=o.marketValue,costCarryover=true,nonCash=true,
            })
        end
        if row then
            local history=db().destroyHistory
            history[#history+1]={time=row.time,spellID=p.spellID,srcItemID=source.itemID,srcQty=source.qty,srcBasis=srcBasis,estValue=totalMarketValue,outputs=histOutputs}
            while #history>100 do table.remove(history,1) end
        end
        return true
    end
    for _,o in ipairs(gained) do
        local unit=Store.EstimateCraftOrMarketCost and Store.EstimateCraftOrMarketCost(o.itemID) or 0
        local weight=math.max(1,math.floor(unit*o.qty+0.5)); totalWeight=totalWeight+weight
        outputs[#outputs+1]=tostring(o.itemID)..":"..tostring(o.qty)..":"..tostring(weight)
    end
    local encoded=table.concat(outputs,";")
    for _,o in ipairs(gained) do recentlyDestroyedOutputs[o.itemID]=nowSec() end
    local row=append("DESTROY",source.itemID,source.qty,0,0,"Destroying",{spellID=p.spellID,outputs=encoded,nonCash=true})
    if row then
        local history=db().destroyHistory; history[#history+1]={time=row.time,spellID=p.spellID,srcItemID=source.itemID,srcQty=source.qty,srcBasis=row.cogs or 0,outputs={}}
        for seg in tostring(row.extra.outputs or ""):gmatch("[^;]+") do local id,qty,cost=seg:match("^(%d+):(%d+):(%d+)$"); if id then history[#history].outputs[#history[#history].outputs+1]={itemID=tonumber(id),qty=tonumber(qty),allocCost=tonumber(cost)} end end
        while #history>100 do table.remove(history,1) end
    end
    return true
end
craftItems = function()
    local p=ws3.pendingCraft; if not p then return end
    if nowSec()-p.at>5 then ws3.pendingCraft=nil; return end
    local made=itemCount(p.itemID)-p.before
    if made>0 then
        ws3.pendingCraft=nil
        if ws3.pendingDestroy and type(ws3.pendingDestroy.before)=="table" then
            ws3.pendingDestroy.before[p.itemID]=(ws3.pendingDestroy.before[p.itemID] or 0)+made
        end
        local rec=p.recipe
        local casts=math.max(1,tonumber(p.casts) or 1)
        if type(p.rolls)=="table" and #p.rolls>casts then casts=#p.rolls end
        local batches=casts
        local reagents={}
        for _,r in ipairs(rec.reagents or {}) do reagents[#reagents+1]={itemID=r.itemID or r[1],qty=(r.qty or r[2] or 0)*batches} end
        local sid=p.spellID or rec.spellID
        append("CRAFT",p.itemID,made,0,0,rec.prof or "Crafting",{reagents=reagents,spellID=sid,casts=casts})
        if Store.RecordCraftYield and sid then
            local rolls=(type(p.rolls)=="table" and #p.rolls>0 and p.lootTotal==made) and p.rolls or nil
            Store.RecordCraftYield(sid,p.itemID,made,casts,rolls)
        end
    end
end
function Capture.SanitizeLearnedWritZones(learnedTbl)
    if not safeTable(learnedTbl) then return false end
    local removed=false
    for id,entry in pairs(learnedTbl) do
        if safeTable(entry) and not hasSecret(id,entry.source)
            and (entry.source=="quest_accept" or entry.source=="bettermaps") then
            learnedTbl[id]=nil
            removed=true
        end
    end
    return removed
end
-- The host's ADDON_LOADED handler runs before MerchantMasterAPI is exposed.
host.SanitizeLearnedWritZones=Capture.SanitizeLearnedWritZones
function Capture.SyncActiveWritQuests()
    local hostDB=_G.MerchantMasterDB
    if safeTable(hostDB) and Capture.SanitizeLearnedWritZones(hostDB.learnedWritZones) then
        Model.Invalidate("writs")
    end
    return 0
end
local function normCoord(v)
    v=tonumber(v)
    if not v or v<=0 then return nil end
    if v<=1 then v=math.floor(v*1000+0.5)/10 end
    return v
end
local function questTurnedIn(questID,xpReward,moneyReward)
    local idx=Model.GetIndexes(); local w,cr=idx.WRIT_BY_QUEST[questID],idx.CRATE_BY_QUEST[questID]
    local context=ws3.questContext and nowSec()-ws3.questContext.at<=5 and ws3.questContext or {}; local where=context.zone or zone(); ws3.questContext=nil
    local copper=tonumber(moneyReward) or 0; local h=H()
    if w then
        if h and h.RecordWritTurnInCooldown then h.RecordWritTurnInCooldown(questID, nowSec()) end
        local hostDB=_G.MerchantMasterDB
        if hostDB and where and where~="" then
            hostDB.learnedWritZones=hostDB.learnedWritZones or {}
            local prev=hostDB.learnedWritZones[w.itemID]
            hostDB.learnedWritZones[w.itemID]={
                zone=where,
                subzone=context.subzone or (prev and prev.subzone),
                npc=context.npc or (prev and prev.npc),
                x=normCoord(context.x) or (prev and prev.x),
                y=normCoord(context.y) or (prev and prev.y),
                source="turnin",
                at=nowSec(),
            }
        end
        local tier=w.tier; if h and h.GetWritPouchInfo then local _,_,t=h.GetWritPouchInfo(w); tier=t or tier end
        append("WRIT_TURNIN",w.itemID,1,copper,copper,where or "Turn-In",{questID=questID,reqItemID=w.requiredItemID,reqQty=w.qty,rep=w.rep,pouchTier=tier},tostring(questID))
    elseif cr then
        local reward=tonumber(moneyReward) or cr.copper or 0
        ws3.recentCrateFavorGain={tokens=cr.tokens,at=nowSec()}
        append("CRATE_TURNIN",cr.sealedID or 0,1,reward,reward,where or "Waylaid Turn-In",{questID=questID,favor=cr.tokens,tier=cr.tier},tostring(questID))
    elseif copper>0 then append("QUEST_MONEY",0,1,copper,copper,where or "Quest",nil,tostring(questID)) end
end
local function currencyUpdate(currencyType,quantity,change,source,reason)
    local h=H(); if currencyType~=(h and h.FAVOR_CURRENCY_ID or 3402) then return end
    -- Some clients omit change; an open vendor purchase can still be confirmed
    -- by the currency balance, without synthesizing unattributed currency rows.
    if change==nil and ws3.pendingFavorBuy and nowSec()-ws3.pendingFavorBuy.at<=5 then
        local current=tonumber(quantity) or currencyQuantity()
        if current and ws3.pendingFavorBuy.beforeFavor and current<ws3.pendingFavorBuy.beforeFavor then
            confirmFavor(ws3.pendingFavorBuy.beforeFavor-current); Capture.lastFavor=current; return
        end
    end
    change=tonumber(change); Capture.lastFavor=tonumber(quantity) or Capture.lastFavor
    if not change or change==0 then return end
    if change>0 then
        if ws3.recentCrateFavorGain and nowSec()-ws3.recentCrateFavorGain.at<=2 and change==(tonumber(ws3.recentCrateFavorGain.tokens) or 0) then ws3.recentCrateFavorGain=nil; return end
        append("FAVOR_GAIN",0,change,0,0,"Merchant's Favor",{favor=change,source=source})
    else
        if consumedFavor and nowSec()-consumedFavor.at<=5 and consumedFavor.qty==-change then consumedFavor=nil; return end
        if ws3.pendingFavorBuy and nowSec()-ws3.pendingFavorBuy.at<=5 then confirmFavor(-change)
        else ws3.pendingFavorBuy=nil; append("FAVOR_SPEND",0,-change,0,0,"Merchant's Favor",{favor=-change,reason=reason}) end
    end
end
local function standing(updateOnly)
    local h=H(); local rep=h and h.GetMerchantReputation and h.GetMerchantReputation()
    if not safeTable(rep) or hasSecret(rep.standingID,rep.standingName,rep.totalFromNeutral) or not rep.standingID then return end
    local char=Store.CurrentCharAndEcon(); local previous=db().stats.lastStanding[char]
    if not updateOnly and previous and rep.standingID>previous then append("STANDING",0,rep.standingID,0,0,rep.standingName or "Standing",{from=previous,to=rep.standingID,name=rep.standingName,totalRep=rep.totalFromNeutral}) end
    db().stats.lastStanding[char]=rep.standingID
end
local function playerMoney()
    local current=money(); local delta=current-(ws3.lastMoney or current); ws3.lastMoney=current
    if ws3.pendingPouch and (not ws3.pendingPouch.expires or nowSec()<=ws3.pendingPouch.expires) and delta>0 then
        local p=ws3.pendingPouch; ws3.pendingPouch=nil; append("POUCH_MONEY",p.itemID,1,delta,delta,"Coin Pouch",{tier=p.tier},p.tier)
        if ws3.lootSession then ws3.lootSession.beforeMoney=ws3.lootSession.beforeMoney+delta end
        return
    end
    if delta~=0 and #ws3.pendingMoneyQueue>0 and consumePendingMoney(delta) then return end
    if ws3.pendingVendorBuyQueue and #ws3.pendingVendorBuyQueue>0 and delta<0 then
        local q=ws3.pendingVendorBuyQueue; local now=nowSec(); local paid=-delta
        for i=#q,1,-1 do if now-(q[i].at or 0)>10 then table.remove(q,i) end end
        if settlePendingVendorPayment(paid,nil) then return end
    end
    if ws3.pendingPostQueue[1] and not isPendingPostAwaitingConfirm(ws3.pendingPostQueue[1]) and delta<0 then confirmPost(false,nil,ws3.pendingPostQueue[1]); return end
    if ws3.pendingVendorSell and nowSec()-ws3.pendingVendorSell.at<=10 and delta>0 then
        local p=ws3.pendingVendorSell; ws3.pendingVendorSell=nil; local received=current-p.beforeMoney
        if received>0 then
            if p.entries then
                local left=received
                for i,entry in ipairs(p.entries) do
                    local amount=i==#p.entries and left or math.min(left,math.floor(received*entry.amount/p.expected+0.5)); left=left-amount
                    append("VENDOR_SELL",entry.itemID,entry.qty,math.floor(amount/math.max(1,entry.qty)+0.5),amount,p.where)
                end
            else append("VENDOR_SELL",p.itemID,p.qty,math.floor(received/math.max(1,p.qty)+0.5),received,p.where) end
        end
        return
    end
    if ws3.lootSession and not ws3.lootSession.suppressMoney and delta>0 and not merchantOpen() and not ws3.pendingPouch and not ws3.pendingFavorBuy and not ws3.questContext and not ws3.pendingTrade and not (_G.MailFrame and _G.MailFrame.IsShown and _G.MailFrame:IsShown()) then lootMoney(delta) end
end

local POUCH_CASH_AVG={[284583]=1000,[284584]=7500,[284585]=18750,[284586]=45000}
local POUCH_TIER_TO_ID={Apprentice=284583,Journeyman=284584,Expert=284585,Artisan=284586}
function Capture.ResolveItemID(h,hostDB,name)
    if hasSecret(name) then return nil end
    if type(name)=="number" then return name end
    if type(name)~="string" or name=="" then return nil end
    local fallbackID=tonumber(name:match("^Item #(%d+)$"))
    if fallbackID and fallbackID>0 then return fallbackID end
    local id=(hostDB and hostDB.itemIDs and hostDB.itemIDs[name]) or (h and h.ITEM_IDS_BY_NAME and h.ITEM_IDS_BY_NAME[name]) or (h and h.app and h.app.itemIDs and h.app.itemIDs[name])
    if id then return tonumber(id) end
    local instant=(_G.C_Item and _G.C_Item.GetItemInfoInstant and _G.C_Item.GetItemInfoInstant(name)) or (_G.GetItemInfoInstant and _G.GetItemInfoInstant(name))
    if not hasSecret(instant) and tonumber(instant) then return tonumber(instant) end
    local resolved=Store.ResolveItemIDByName and Store.ResolveItemIDByName(Store.CurrentCharAndEcon(),name) or 0
    return (resolved and resolved>0) and resolved or nil
end
Capture._pendingItemIDs={}
function Capture.WithCharEconomy(h,hostDB,charEcon,fn,evalBank)
    local prevEcon=hostDB and hostDB.economy
    local curInfo=h and h.CurrentEconomyInfo and h.CurrentEconomyInfo()
    local sameEffective=(type(curInfo)=="table" and curInfo.effectiveKey==charEcon)
    local switched=false
    if hostDB and charEcon and charEcon~="" and not sameEffective and prevEcon~=charEcon then
        hostDB.economy=charEcon
        switched=true
    end
    local prevCache=nil
    local isolated=false
    local began=false
    if h and h.BeginEval then
        if switched then
            prevCache=h._evalCache
            h._evalCache=nil
            isolated=true
        end
        local cache=h.BeginEval(evalBank or (not switched and h.app and h.app.getUIPriceBank and h.app.getUIPriceBank() or nil)); began=true
        if evalBank and safeTable(cache) then for k,v in pairs(cache) do if safeTable(v) then evalBank[k]=v end end end
    end
    local ok,err=pcall(fn)
    if began and h and h.EndEval then h.EndEval() end
    if isolated and h then h._evalCache=prevCache end
    if switched then hostDB.economy=prevEcon end
    return ok,err
end
function Capture.ValueWealthItem(h,hostDB,charEcon,activeEcon,id,isBound,catKey,opts)
    if not id or id<=0 then return 0,"Unscanned" end
    if POUCH_CASH_AVG[id] then return POUCH_CASH_AVG[id],"Pouch Avg" end
    local rawVendor=h and h.GetVendorSellPrice and h.GetVendorSellPrice(id) or nil
    if rawVendor==nil then Capture._pendingItemIDs[id]=true end
    local vendor=tonumber(rawVendor) or 0
    if catKey=="gear" then return vendor,"Vendor (Gear)" end
    if isBound or (h and h.IsItemSellable and h.IsItemSellable(id)==false) then return vendor,"Vendor (Bound)" end
    local mkt,src,liveListed,liveKind=nil,nil,nil,nil
    local uiEcon=h and h.CurrentEconomyInfo and h.CurrentEconomyInfo()
    local sameEcon=uiEcon and uiEcon.effectiveKey==charEcon or (activeEcon==charEcon and (not hostDB or not hostDB.economy or hostDB.economy=="auto" or hostDB.economy==charEcon))
    if sameEcon and h and h.GetItemMarketPrice then
        mkt,src,liveListed=h.GetItemMarketPrice(id)
        if h.GetCanonicalItemPrice then
            local can=h.GetCanonicalItemPrice(id)
            if type(can)=="table" then
                liveKind=can.kind
                if liveListed==nil then liveListed=can.listed end
            end
        end
    elseif h and h.GetCanonicalItemPrice then
        local can=h.GetCanonicalItemPrice(id,charEcon)
        mkt=can and can.price or nil
        src=can and can.source or nil
        liveListed=can and can.listed or nil
        liveKind=can and can.kind or nil
    else
        local pool=hostDB and hostDB.ahPrices and hostDB.ahPrices[charEcon]
        local rec=pool and pool[id]
        mkt=type(rec)=="table" and (rec.price or rec.lastPrice) or tonumber(rec)
        liveListed=type(rec)=="table" and tonumber(rec.qty) or nil
        liveKind=mkt and "live" or nil
        src=mkt and "Saved AH" or nil
    end
    mkt=tonumber(mkt) or 0
    if mkt~=mkt or mkt==math.huge or mkt==-math.huge or mkt<0 then mkt=0 end
    liveListed=tonumber(liveListed)

    local anchor,anchorSrc=nil,nil
    if h and type(h.GetWealthMarketAnchor)=="function" then
        local okA,av,asrc=pcall(h.GetWealthMarketAnchor,id,charEcon)
        if okA then
            local na=tonumber(av)
            if na and na==na and na~=math.huge and na>0 then
                anchor=math.floor(na+0.5)
                anchorSrc=asrc
            end
        end
    end

    local selfEcho=false
    local isLiveSpot=(liveKind=="live" or src=="Live AH" or src=="Saved AH Scan" or src=="Saved AH" or src=="Live AH Scan")
    if (not anchor or anchor<=0) and mkt>0 and isLiveSpot and liveListed and liveListed>0 then
        local optQty=type(opts)=="table" and tonumber(opts.ownListedQty) or nil
        local optMinAsk=type(opts)=="table" and tonumber(opts.ownMinAsk) or nil
        local econQty,econMinAsk=nil,nil
        if ns.Store and type(ns.Store.GetEconListedSummary)=="function" and charEcon and charEcon~="" then
            econQty,econMinAsk=ns.Store.GetEconListedSummary(charEcon,id)
        end
        local ownQty=math.max(tonumber(econQty) or 0, optQty or 0)
        local ownMinAsk=nil
        if econMinAsk and econMinAsk>0 then ownMinAsk=econMinAsk end
        if optMinAsk and optMinAsk>0 and (not ownMinAsk or optMinAsk<ownMinAsk) then ownMinAsk=optMinAsk end
        if ownQty>0 and liveListed<=ownQty and (not ownMinAsk or ownMinAsk<=0 or mkt>=ownMinAsk) then
            mkt=0
            selfEcho=true
        end
    end

    local isListed=(catKey=="listed")
    local val,basis=0,nil
    if isListed then
        if mkt>0 and anchor and anchor>0 then
            if mkt>anchor then
                val=anchor; basis="Market (Capped)"
            else
                val=mkt; basis=src or "AH Market"
            end
        elseif mkt>0 then
            val=mkt; basis=src or "AH Market"
        elseif anchor and anchor>0 then
            val=anchor; basis=anchorSrc or "Market Anchor"
        elseif vendor>0 then
            return vendor,selfEcho and "Vendor (Self-Listed)" or "Vendor (No Mkt)"
        else
            return 0,selfEcho and "Self-Listed" or "Unpriced (No Mkt)"
        end
    else
        if mkt>0 and anchor and anchor>0 and mkt>anchor*2.5 then
            val=anchor; basis="Market (Capped)"
        elseif mkt>0 then
            val=mkt; basis=src or "AH Market"
        elseif liveKind~="absent" and anchor and anchor>0 then
            val=anchor; basis=anchorSrc or "Market Anchor"
        elseif vendor>0 then
            return vendor,selfEcho and "Vendor (Self-Listed)" or "Vendor"
        else
            return 0,"No Price"
        end
    end

    if val>0 and val>=vendor then return val,basis or "AH Market" end
    if vendor>0 then return vendor,isListed and "Vendor (Floor)" or "Vendor" end
    return 0,basis or "No Price"
end
function Capture.ValueListedLots(h,hostDB,charEcon,activeEcon,lotsByItem,opts)
    local skipRows=type(opts)=="table" and opts.skipRows==true
    local nowTs=(type(opts)=="table" and tonumber(opts.now)) or nowSec()
    local totalVal,totalAsk=0,0
    local rows=skipRows and nil or {}
    if type(lotsByItem)~="table" then
        return 0,0,rows
    end
    for itemID,lots in pairs(lotsByItem) do
        local numID=tonumber(itemID)
        if numID and numID>0 and type(lots)=="table" then
            local qtySum,askSum,buyoutQty,minAsk=0,0,0,nil
            for _,lot in ipairs(lots) do
                if type(lot)=="table" then
                    local postedAt=tonumber(lot.postedAt) or 0
                    if postedAt<=0 or nowTs<=0 or (nowTs-postedAt)<=52*3600 then
                        local q=tonumber(lot.qty) or 0
                        local u=tonumber(lot.unit) or 0
                        if q>0 and q==q and q~=math.huge then
                            qtySum=qtySum+q
                            if u>0 and u==u and u~=math.huge then
                                askSum=askSum+q*u
                                buyoutQty=buyoutQty+q
                                if not minAsk or u<minAsk then minAsk=u end
                            end
                        end
                    end
                end
            end
            if qtySum>0 then
                local unit,basis=Capture.ValueWealthItem(h,hostDB,charEcon,activeEcon,numID,false,"listed",{
                    ownListedQty=qtySum,
                    ownMinAsk=minAsk,
                })
                local nUnit=tonumber(unit)
                if not nUnit or nUnit~=nUnit or nUnit==math.huge or nUnit==-math.huge or nUnit<0 then nUnit=0 end
                nUnit=math.floor(nUnit+0.5)
                local valSum=math.floor(qtySum*nUnit+0.5)
                local askTotal=math.floor(askSum+0.5)
                totalVal=totalVal+valSum
                totalAsk=totalAsk+askTotal
                if rows then
                    local nm=(h and h.ItemName and h.ItemName(numID)) or ("Item #"..tostring(numID))
                    rows[#rows+1]={
                        id=numID,
                        name=nm,
                        qty=qtySum,
                        unit=nUnit,
                        total=valSum,
                        basis=basis or "AH Market",
                        listedUnit=(buyoutQty>0) and math.floor(askSum/buyoutQty+0.5) or 0,
                        listedTotal=askTotal,
                        buyoutQty=buyoutQty,
                    }
                end
            end
        end
    end
    if rows then
        table.sort(rows,function(a,b)
            if a.total~=b.total then return a.total>b.total end
            return tostring(a.name or "")<tostring(b.name or "")
        end)
    end
    return totalVal,totalAsk,rows
end
function Capture.ValueCharListed(h,hostDB,charEcon,activeEcon,char,opts)
    local nowTs=(type(opts)=="table" and tonumber(opts.now)) or nowSec()
    local lotsByItem
    if ns.Inventory and type(ns.Inventory.GetEffectiveListedLots)=="function" then
        lotsByItem=ns.Inventory.GetEffectiveListedLots(char,nowTs)
    else
        lotsByItem=Store.Lots(char)
    end
    return Capture.ValueListedLots(h,hostDB,charEcon,activeEcon,lotsByItem,opts)
end
function Capture.CollectCharEntries(h,hostDB,charTbl)
    local entries={}
    local function push(catKey,srcTbl,boundTbl)
        local merged,order,hasBoth={},{},{}
        local function addMerged(id,disp,qty,isBound)
            if qty<=0 then return end
            local baseKey=(id and id>0) and ("i:"..tostring(id)) or ("n:"..tostring(disp))
            local bKey=baseKey.."|"..(isBound and "B" or "T")
            local bucket=hasBoth[baseKey]
            if not bucket then bucket={t=false,b=false}; hasBoth[baseKey]=bucket end
            if isBound then bucket.b=true else bucket.t=true end
            local rec=merged[bKey]
            if rec then
                rec.qty=rec.qty+qty
                if (not rec.id or rec.id<=0) and id and id>0 then rec.id=id end
            else
                rec={cat=catKey,id=id,name=disp,qty=qty,bound=isBound,baseKey=baseKey}
                merged[bKey]=rec
                order[#order+1]=rec
            end
        end
        for name,value in pairs(srcTbl or {}) do
            local qty=tonumber(type(value)=="table" and (value.count or value.qty) or value) or 0
            if qty>0 then
                local id=Capture.ResolveItemID(h,hostDB,name)
                local disp=type(name)=="string" and name or ((h and h.ItemName and id and h.ItemName(id)) or ("Item #"..tostring(id)))
                local bQty=math.min(qty,math.max(0,tonumber(boundTbl and boundTbl[name]) or 0))
                local tQty=qty-bQty
                if tQty>0 then addMerged(id,disp,tQty,false) end
                if bQty>0 then addMerged(id,disp,bQty,true) end
            end
        end
        for _,rec in ipairs(order) do
            local both=hasBoth[rec.baseKey]
            local label=rec.name
            if rec.bound and both and both.t and both.b and type(label)=="string" and not label:find("(Bound)",1,true) then
                label=label.." (Bound)"
            end
            entries[#entries+1]={cat=rec.cat,id=rec.id,name=label,qty=rec.qty,bound=rec.bound}
        end
    end
    push("bags",charTbl.bags,charTbl.boundBags)
    push("bank",charTbl.bank,charTbl.boundBank)
    local mailCombined={}
    for name,v in pairs(charTbl.mail or {}) do
        local q=tonumber(type(v)=="table" and (v.count or v.qty) or v) or 0
        if q>0 then mailCombined[name]=(mailCombined[name] or 0)+q end
    end
    push("mail",mailCombined,nil)
    push("gear",charTbl.gear,nil)
    return entries
end
local wealthEvalBank,wealthEvalEpoch={},nil
local lastWealthSnapAt
function Capture.QueueWealthSnapshot(opts)
    if type(opts)~="table" then opts={} end
    if not ready() or Store.IsDisabled("SNAPSHOT") then return end
    local hCheck=H()
    local busySnap=ws3.isCancelBusy()
        or (hCheck and hCheck.app and ((hCheck.app.isCraftingBusy and hCheck.app.isCraftingBusy())
            or (hCheck.app.isAHSellBusy and hCheck.app.isAHSellBusy())))
    if not opts.sync and not opts.force and busySnap then
        if not Capture._snapshotQueued then
            Capture._snapshotQueued=true
            after(2.0,function() Capture._snapshotQueued=nil; if ready() then safeCall("SNAPSHOT",Capture.QueueWealthSnapshot) end end)
        end
        return
    end
    if Capture._snapshotRunning then Capture._snapshotAgain=true; return end
    local h=H(); if not (h and h.app and h.app.char) then return end
    local priceVersion=(h.GetPriceDataRevision and h.GetPriceDataRevision()) or (h.GetEffectivePriceVersion and h.GetEffectivePriceVersion()) or h.priceCacheEpoch or 0
    Capture._snapshotRunning=true
    lastWealthSnapAt=nowSec()
    if h.app.scanGear then pcall(h.app.scanGear) end
    local char,charEcon=Store.CurrentCharAndEcon(); charEcon=Store.DeriveEcon(char,charEcon)
    local hostDB=_G.MerchantMasterDB or {}
    local epochKey=tostring(priceVersion).."|"..tostring(charEcon).."|"..tostring(hostDB.priceSource).."|"..tostring(math.floor(nowSec()/86400))
    if wealthEvalEpoch~=epochKey then wealthEvalBank={}; wealthEvalEpoch=epochKey end
    if not (type(h.app.charKey)=="string" and h.app.charKey~="") and char=="Normal-Horde-Forever-Player" then
        local root=db()
        local skipGhost=(not Capture._testReady and Capture.loggedIn~=true)
        if not skipGhost then
            for _,tbl in ipairs({root and root.snaps,root and root.wealth,root and root.inventory,hostDB.chars}) do
                if type(tbl)=="table" then
                    for k in pairs(tbl) do
                        if type(k)=="string" and k~="" and k~="Normal-Horde-Forever-Player" then skipGhost=true; break end
                    end
                end
                if skipGhost then break end
            end
        end
        if skipGhost then Capture._snapshotRunning=nil; Capture._snapshotAgain=nil; return end
    end
    local allEntries=Capture.CollectCharEntries(h,hostDB,h.app.char)
    local batches,batch={},{}
    for _,e in ipairs(allEntries) do
        batch[#batch+1]=e
        if #batch==25 then batches[#batches+1]=batch; batch={} end
    end
    if #batch>0 then batches[#batches+1]=batch end
    local todayKey=Store.DayKey()
    local parts={char,charEcon,tostring(money()),todayKey,tostring(Store.accountingVersion or 0),tostring(ns.Inventory and ns.Inventory.version or 0),tostring(priceVersion),tostring(hostDB.priceSource),tostring(hostDB.lastRefreshAt)}
    for _,e in ipairs(allEntries) do parts[#parts+1]=table.concat({tostring(e.cat),tostring(e.id),tostring(e.qty),tostring(e.bound)},":") end
    table.sort(parts)
    local inputSignature=table.concat(parts,"|")
    local rootSnap=db()
    local hasTodaySnap=type(rootSnap)=="table" and type(rootSnap.snaps)=="table" and type(rootSnap.snaps[char])=="table" and rootSnap.snaps[char][todayKey]~=nil
    if not opts.force and not opts.sync and hasTodaySnap and Capture._snapshotSignature==inputSignature then Capture._snapshotRunning=nil; Capture._snapshotAgain=nil; return end
    local catTotals={bags=0,bank=0,mail=0,gear=0}
    local detailCats={bags={},bank={},mail={},gear={},listed={}}
    local itemsVal,failed,reportedErr=0,false,false
    local function slice(entries)
        if failed then return end
        local resolveFn = (h and h.ResolveEconKey) or (ns and ns.ResolveEconKey)
        local active
        if type(resolveFn) == "function" then
            local ok, ek = pcall(resolveFn)
            if ok and type(ek) == "string" and ek ~= "" then active = ek end
        end
        if not active then
            active = (h.DetectActiveEconomy and h.DetectActiveEconomy()) or charEcon
        end
        local ok,err=Capture.WithCharEconomy(h,hostDB,charEcon,function()
            for _,entry in ipairs(entries) do
                local unit,basis=Capture.ValueWealthItem(h,hostDB,charEcon,active,entry.id,entry.bound,entry.cat)
                unit=tonumber(unit)
                if not unit or unit~=unit or unit==math.huge or unit==-math.huge then unit=0 end
                local total=math.floor(entry.qty*unit+0.5)
                itemsVal=itemsVal+total
                catTotals[entry.cat]=(catTotals[entry.cat] or 0)+total
                local list=detailCats[entry.cat]
                list[#list+1]={id=entry.id,name=entry.name,qty=entry.qty,unit=math.floor(unit+0.5),total=total,basis=basis,bound=entry.bound or nil}
            end
        end,wealthEvalBank)
        if not ok then
            failed=true
            if not reportedErr then reportedErr=true; error(err) end
            return
        end
    end
    local function done()
        if failed then
            Capture._snapshotRunning=nil
            if Capture._snapshotAgain then Capture._snapshotAgain=nil; after(0,function() safeCall("SNAPSHOT",Capture.QueueWealthSnapshot) end) end
            return
        end
        local listed=0
        local resolveFn = (h and h.ResolveEconKey) or (ns and ns.ResolveEconKey)
        local active
        if type(resolveFn) == "function" then
            local ok, ek = pcall(resolveFn)
            if ok and type(ek) == "string" and ek ~= "" then active = ek end
        end
        if not active then
            active = (h.DetectActiveEconomy and h.DetectActiveEconomy()) or charEcon
        end
        local okL,errL=Capture.WithCharEconomy(h,hostDB,charEcon,function()
            local totalVal,_,rows=Capture.ValueCharListed(h,hostDB,charEcon,active,char)
            listed=totalVal
            detailCats.listed=rows
        end,wealthEvalBank)
        if not okL then
            failed=true
            Capture._snapshotRunning=nil
            if Capture._snapshotAgain then Capture._snapshotAgain=nil; after(0,function() safeCall("SNAPSHOT",Capture.QueueWealthSnapshot) end) end
            if not reportedErr then reportedErr=true; error(errL) end
            return
        end
        for _,list in pairs(detailCats) do
            table.sort(list,function(a,b) if a.total~=b.total then return a.total>b.total end; return tostring(a.name or "")<tostring(b.name or "") end)
        end
        if not failed then
            Capture._snapshotSignature=inputSignature
            Store.SaveSnapshot(char,Store.DayKey(),{
                gold=money(),items=math.floor(itemsVal+0.5),
                bags=math.floor(catTotals.bags+0.5),bank=math.floor(catTotals.bank+0.5),
                mail=math.floor(catTotals.mail+0.5),gear=math.floor(catTotals.gear+0.5),
                listed=listed,econ=charEcon,
            },{at=nowSec(),econ=charEcon,cats=detailCats})
        end
        Capture._snapshotRunning=nil
        if Capture._snapshotAgain then Capture._snapshotAgain=nil; after(0,function() safeCall("SNAPSHOT",Capture.QueueWealthSnapshot) end) end
    end
    if opts.sync then
        local okSync,errSync=pcall(function()
            for _,entries in ipairs(batches) do
                if failed then break end
                slice(entries)
            end
            done()
        end)
        if not okSync then
            Capture._snapshotRunning=nil
            error(errSync)
        end
    else
        Store.Chunk(batches,1,
            function(entries) if not failed then safeCall("SNAPSHOT",slice,entries) end end,
            function() safeCall("SNAPSHOT",done) end)
    end
end
dirtySnapshot=function(throttle)
    if Capture._snapshotQueued then return end; Capture._snapshotQueued=true
    local delay=throttle and lastWealthSnapAt and math.max(1,30-(nowSec()-lastWealthSnapAt)) or 1
    after(delay,function() Capture._snapshotQueued=nil; if ready() then safeCall("SNAPSHOT",Capture.QueueWealthSnapshot) end end)
end
Capture.MailboxSnapshotCommitted=dirtySnapshot

local resumeWealthBackfillAfterCombat, registerSnapshotBackfillListener
do
    local BACKFILL_DELAY_SEC = 4.0
    local BACKFILL_TICK_SEC = 0.05
    local BACKFILL_DAYS = 7
    local BACKFILL_HOURS = 23

    local bf = {
        runToken = 0,
        running = false,
        scheduled = false,
        scheduledKey = nil,
        deferredByCombat = false,
        deferredOpts = nil,
        pausedJob = nil,
        activeJob = nil,
        listenerRegistered = false,
        lastDB = nil,
    }
    Capture._wealthBackfillState = bf

    local function syncBackfillDB(root)
        if bf.lastDB ~= root then
            bf.runToken = bf.runToken + 1
            bf.running = false
            bf.scheduled = false
            bf.scheduledKey = nil
            bf.deferredByCombat = false
            bf.deferredOpts = nil
            bf.pausedJob = nil
            bf.activeJob = nil
            bf.lastDB = root
        end
    end

    local BUY_TYPES = {
        AH_BUY = true, VENDOR_BUY = true, COD_BUY = true,
        TRADE_BUY = true, VENDOR_BUYBACK = true,
    }
    local SELL_TYPES = {
        AH_SELL = true, VENDOR_SELL = true, COD_SELL = true, TRADE_SELL = true,
    }

    local function finNum(v)
        local n = tonumber(v)
        return (n and n == n and n ~= math.huge and n ~= -math.huge) and n or nil
    end

    function bf.localDayEndTs(dayKey, fallbackDayNum)
        local dNum = fallbackDayNum or (Store.DayKeyToDayNum and Store.DayKeyToDayNum(dayKey))
        local df = _G.date or (os and os.date)
        if type(dayKey) == "string" then
            local y, m, d = dayKey:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
            if y then
                local tf = (os and os.time) or _G.time
                if type(tf) == "function" then
                    local ok, ts = pcall(tf, { year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 23, min = 59, sec = 59 })
                    local nts = ok and not hasSecret(ts) and finNum(ts) or nil
                    if nts and nts > 0 then
                        if not df then return nts end
                        local okD, chkDay = pcall(df, "%Y-%m-%d", nts)
                        local okH, chkHr = pcall(df, "%H", nts)
                        if okD and okH and not hasSecret(chkDay, chkHr) and chkDay == dayKey and tonumber(chkHr) == 23 then
                            return nts
                        end
                    end
                end
            end
        end
        if dNum and df and Store.DayKeyToDayNum then
            local targetLocalSec = dNum * 86400 + 86399
            local probeTs = dNum * 86400 + 43200
            local function localSecAt(ts)
                local okD, ds = pcall(df, "%Y-%m-%d", ts)
                local okH, hs = pcall(df, "%H", ts)
                local okM, ms = pcall(df, "%M", ts)
                local okS, ss = pcall(df, "%S", ts)
                if not (okD and okH and okM and okS) or hasSecret(ds, hs, ms, ss) then return nil end
                local dn = Store.DayKeyToDayNum(ds)
                local hn, mn, sn = tonumber(hs), tonumber(ms), tonumber(ss)
                if not (dn and hn and mn and sn) then return nil end
                return dn * 86400 + hn * 3600 + mn * 60 + sn
            end
            local locProbe = localSecAt(probeTs)
            if locProbe then
                local cand = targetLocalSec - (locProbe - probeTs)
                local locCand = localSecAt(cand)
                if locCand and locCand ~= targetLocalSec then
                    cand = cand + (targetLocalSec - locCand)
                end
                return cand
            end
        end
        return dNum and (dNum * 86400 + 86399) or 0
    end

    local function inCombat()
        if type(_G.InCombatLockdown) ~= "function" then return false end
        local ok, locked = pcall(_G.InCombatLockdown)
        return ok and not hasSecret(locked) and locked == true
    end

    local function econMatches(rowEcon, rowChar, targetEcon)
        if not targetEcon or targetEcon == "all" then return true end
        local eff = (type(rowEcon) == "string" and rowEcon ~= "") and rowEcon
            or (type(rowChar) == "string" and Store.DeriveEcon(rowChar)) or nil
        return eff == targetEcon
    end

    local function getSnapMetaUpdatedAt(h, econKey)
        if not (h and h.Pricing and type(h.Pricing.GetSnapshotMeta) == "function") then return 0 end
        local ok, meta = pcall(h.Pricing.GetSnapshotMeta, econKey)
        if ok and safeTable(meta) and not hasSecret(meta.updatedAt) then
            local ts = finNum(meta.updatedAt)
            if ts and ts > 0 then return math.floor(ts + 0.5) end
        end
        return 0
    end

    local function addQty(tbl, id, delta)
        local nid = finNum(id)
        local d = finNum(delta)
        if not nid or nid <= 0 or not d or d == 0 then return end
        local nextQ = (tbl[nid] or 0) + d
        if nextQ > 0 then tbl[nid] = nextQ else tbl[nid] = nil end
    end

    local function latestCharSnap(snapsByDay)
        if type(snapsByDay) ~= "table" then return nil end
        local bestDay, bestSnap = nil, nil
        for dKey, snap in pairs(snapsByDay) do
            if type(dKey) == "string" and type(snap) == "table" then
                if not bestDay or dKey > bestDay then
                    bestDay, bestSnap = dKey, snap
                end
            end
        end
        return bestSnap
    end

    local function collectEconChars(root, hostDB, econKey, curChar)
        local set = {}
        local hasRealNH = false
        local function consider(ck, explicitEcon)
            if type(ck) ~= "string" or ck == "" then return end
            if not econMatches(explicitEcon, ck, econKey) then return end
            set[ck] = true
            if ck ~= "Normal-Horde-Forever-Player" and econKey == "Normal-Horde" then
                hasRealNH = true
            end
        end
        if type(curChar) == "string" and curChar ~= "" then
            consider(curChar, Store.DeriveEcon(curChar, econKey))
        end
        for ck, inv in pairs(type(root.inventory) == "table" and root.inventory or {}) do
            consider(ck, type(inv) == "table" and inv.econ or nil)
        end
        for ck, w in pairs(type(root.wealth) == "table" and root.wealth or {}) do
            consider(ck, type(w) == "table" and w.econ or nil)
        end
        for ck, snaps in pairs(type(root.snaps) == "table" and root.snaps or {}) do
            local ls = latestCharSnap(snaps)
            consider(ck, ls and ls.econ or nil)
        end
        for ck, byItem in pairs(type(root.lots) == "table" and root.lots or {}) do
            if type(byItem) == "table" and next(byItem) ~= nil then consider(ck, nil) end
        end
        local hostChars = safeTable(hostDB) and safeTable(hostDB.chars) and hostDB.chars or nil
        if hostChars then
            for ck, ch in pairs(hostChars) do
                consider(ck, safeTable(ch) and (ch.economy or ch.econ) or nil)
            end
        end
        local list = {}
        for ck in pairs(set) do
            if not (ck == "Normal-Horde-Forever-Player" and hasRealNH) then
                list[#list + 1] = ck
            end
        end
        table.sort(list)
        return list
    end

    local function buildCurrentEconState(h, hostDB, root, econKey, curChar, charList, now)
        local byChar = {}
        local hostChars = safeTable(hostDB) and safeTable(hostDB.chars) and hostDB.chars or nil
        for _, c in ipairs(charList) do
            local st = {
                gold = 0,
                held = {},
                bound = {},
                listed = {},
                staticItems = 0,
                hasItemDetail = false,
            }
            local ls = latestCharSnap(type(root.snaps) == "table" and root.snaps[c] or nil)
            local w = type(root.wealth) == "table" and type(root.wealth[c]) == "table" and root.wealth[c] or nil
            if c == curChar and type(_G.GetMoney) == "function" then
                st.gold = money()
            elseif ls and finNum(ls.gold) then
                st.gold = math.max(0, finNum(ls.gold))
            elseif hostChars and safeTable(hostChars[c]) and finNum(hostChars[c].money) then
                st.gold = math.max(0, finNum(hostChars[c].money))
            elseif w and finNum(w.gold) then
                st.gold = math.max(0, finNum(w.gold))
            end

            local inv = type(root.inventory) == "table" and type(root.inventory[c]) == "table" and root.inventory[c] or nil
            if inv and (type(inv.bags) == "table" or type(inv.bank) == "table" or type(inv.mail) == "table" or type(inv.gear) == "table") then
                st.hasItemDetail = true
                local bb = type(inv.boundBags) == "table" and inv.boundBags or {}
                for id, q in pairs(type(inv.bags) == "table" and inv.bags or {}) do
                    local nid, nq = finNum(id), finNum(q)
                    if nid and nid > 0 and nq and nq > 0 then
                        local bq = math.min(nq, math.max(0, finNum(bb[id]) or finNum(bb[nid]) or 0))
                        if nq - bq > 0 then addQty(st.held, nid, nq - bq) end
                        if bq > 0 then addQty(st.bound, nid, bq) end
                    end
                end
                local bk = type(inv.boundBank) == "table" and inv.boundBank or {}
                for id, q in pairs(type(inv.bank) == "table" and inv.bank or {}) do
                    local nid, nq = finNum(id), finNum(q)
                    if nid and nid > 0 and nq and nq > 0 then
                        local bq = math.min(nq, math.max(0, finNum(bk[id]) or finNum(bk[nid]) or 0))
                        if nq - bq > 0 then addQty(st.held, nid, nq - bq) end
                        if bq > 0 then addQty(st.bound, nid, bq) end
                    end
                end
                for id, q in pairs(type(inv.mail) == "table" and inv.mail or {}) do
                    addQty(st.held, id, q)
                end
                for id, q in pairs(type(inv.gear) == "table" and inv.gear or {}) do
                    addQty(st.bound, id, q)
                end
            elseif w and type(w.cats) == "table" then
                st.hasItemDetail = true
                for _, catKey in ipairs({ "bags", "bank", "mail", "gear" }) do
                    local rows = w.cats[catKey]
                    if type(rows) == "table" then
                        for _, entry in ipairs(rows) do
                            if type(entry) == "table" then
                                local nid = finNum(entry.id)
                                local nq = finNum(entry.qty)
                                if nid and nid > 0 and nq and nq > 0 then
                                    if catKey == "gear" or entry.bound == true then
                                        addQty(st.bound, nid, nq)
                                    else
                                        addQty(st.held, nid, nq)
                                    end
                                end
                            end
                        end
                    end
                end
            elseif hostChars and safeTable(hostChars[c]) then
                local entries = Capture.CollectCharEntries(h, hostDB, hostChars[c])
                if #entries > 0 then
                    st.hasItemDetail = true
                    for _, entry in ipairs(entries) do
                        if entry.id and entry.id > 0 and entry.qty and entry.qty > 0 then
                            if entry.cat == "gear" or entry.bound then
                                addQty(st.bound, entry.id, entry.qty)
                            else
                                addQty(st.held, entry.id, entry.qty)
                            end
                        end
                    end
                end
            end
            if not st.hasItemDetail and ls and finNum(ls.items) and finNum(ls.items) > 0 then
                st.staticItems = math.floor(finNum(ls.items) + 0.5)
            end

            local effListedLots=(ns.Inventory and type(ns.Inventory.GetEffectiveListedLots)=="function" and ns.Inventory.GetEffectiveListedLots(c,now)) or Store.Lots(c)
            for itemID, lots in pairs(effListedLots) do
                if type(lots) == "table" then
                    for _, lot in ipairs(lots) do
                        if type(lot) == "table" then
                            local postedAt = finNum(lot.postedAt) or 0
                            if postedAt <= 0 or now <= 0 or (now - postedAt) <= 52 * 3600 then
                                addQty(st.listed, itemID, lot.qty)
                            end
                        end
                    end
                end
            end
            byChar[c] = st
        end

        local transitGoldByChar = {}
        local invRoot = type(root.inventory) == "table" and root.inventory or nil
        if type(root.inTransitMail) == "table" then
            for _, m in ipairs(root.inTransitMail) do
                if type(m) == "table" and m.fromChar ~= "Auction House"
                    and type(m.toChar) == "string" and byChar[m.toChar]
                    and (m.expiresAt == nil or (finNum(m.expiresAt) or 0) > now) then
                    local st = byChar[m.toChar]
                    local mg = finNum(m.money) or 0
                    if mg > 0 then
                        st.gold = st.gold + mg
                        transitGoldByChar[m.toChar] = (transitGoldByChar[m.toChar] or 0) + mg
                    end
                    local invC = invRoot and type(invRoot[m.toChar]) == "table" and invRoot[m.toChar] or nil
                    local sentAt = finNum(m.sentAt) or 0
                    local invMailAt = (invC and finNum(invC.mailAt)) or 0
                    if (sentAt == 0 or invMailAt <= sentAt) and type(m.items) == "table" then
                        for id, q in pairs(m.items) do addQty(st.held, id, q) end
                    end
                end
            end
        end
        if invRoot then
            for c, st in pairs(byChar) do
                local invC = type(invRoot[c]) == "table" and invRoot[c] or nil
                local mailGold = invC and finNum(invC.mailGold) or 0
                if mailGold > 0 then
                    local extraMailGold = math.max(0, mailGold - (transitGoldByChar[c] or 0))
                    if extraMailGold > 0 then
                        st.gold = st.gold + extraMailGold
                    end
                end
            end
        end
        return byChar
    end

    local function buildLocalObsForItem(h, hostDB, econKey, itemID)
        local obs = {}
        if not safeTable(hostDB) then return obs end
        local MS = h and h.MarketScan or nil
        local snapsRoot = safeTable(hostDB.ahSnapshots) and hostDB.ahSnapshots[econKey] or nil
        if safeTable(snapsRoot) and snapsRoot[itemID] ~= nil then
            local raw = snapsRoot[itemID]
            local arr = (MS and type(MS.ReadSnapshots) == "function") and MS.ReadSnapshots(raw)
                or (type(raw) == "table" and raw or nil)
            if type(arr) == "table" then
                for i = 1, #arr - 2, 3 do
                    local ts = finNum(arr[i])
                    local p = finNum(arr[i + 1])
                    if ts and ts > 0 and p and p > 0 then
                        obs[#obs + 1] = { ts = ts, price = p, kind = "snap", hour = math.floor(ts / 3600) }
                    end
                end
            end
        end
        local histRoot = safeTable(hostDB.ahHistory) and hostDB.ahHistory[econKey] or nil
        if safeTable(histRoot) and histRoot[itemID] ~= nil then
            local raw = histRoot[itemID]
            local arr = (MS and type(MS.ReadHistory) == "function") and MS.ReadHistory(raw)
                or (type(raw) == "table" and raw or nil)
            if type(arr) == "table" then
                for _, entry in ipairs(arr) do
                    if type(entry) == "table" then
                        local ts = finNum(entry.t)
                        local p = finNum(entry.p)
                        if ts and ts > 0 and p and p > 0 then
                            obs[#obs + 1] = { ts = ts, price = p, kind = "snap", hour = math.floor(ts / 3600) }
                        end
                    end
                end
            end
        end
        local dailyRoot = safeTable(hostDB.ahDaily) and hostDB.ahDaily[econKey] or nil
        if safeTable(dailyRoot) and dailyRoot[itemID] ~= nil then
            local raw = dailyRoot[itemID]
            local arr = (MS and type(MS.ReadDaily) == "function") and MS.ReadDaily(raw)
                or (type(raw) == "table" and raw or nil)
            if type(arr) == "table" then
                for _, b in ipairs(arr) do
                    if type(b) == "table" then
                        local d = finNum(b.d)
                        local ts = posNum(b.at) or (d and (d * 86400 + 86399) or nil)
                        local p = posNum(b.obsP, b.lastP)
                        if ts and ts > 0 and p and p > 0 then
                            obs[#obs + 1] = { ts = ts, price = p, kind = "daily", day = d or math.floor(ts / 86400) }
                        end
                    end
                end
            end
        end
        if #obs > 1 then
            table.sort(obs, function(a, b)
                if a.ts ~= b.ts then return a.ts < b.ts end
                return (a.kind == "daily" and b.kind == "snap")
            end)
        end
        return obs
    end

    local function valueItemAt(job, itemID, t, isBound, maxDayNum)
        if not itemID or itemID <= 0 then return 0 end
        if POUCH_CASH_AVG[itemID] then return POUCH_CASH_AVG[itemID] end
        local h = job.h
        local vendor = job.vendorCache[itemID]
        if vendor == nil then
            local rawV = h and h.GetVendorSellPrice and h.GetVendorSellPrice(itemID) or 0
            vendor = (not hasSecret(rawV) and finNum(rawV)) or 0
            if vendor < 0 then vendor = 0 end
            job.vendorCache[itemID] = vendor
        end
        if isBound then return vendor end
        local sellable = job.sellableCache[itemID]
        if sellable == nil then
            sellable = not (h and h.IsItemSellable and h.IsItemSellable(itemID) == false)
            job.sellableCache[itemID] = sellable
        end
        if not sellable then return vendor end

        local targetHour = math.floor(t / 3600)
        local targetDay = maxDayNum and math.min(math.floor(t / 86400), maxDayNum) or math.floor(t / 86400)
        local mkt, src = nil, nil
        if h and h.Pricing and type(h.Pricing.GetItemHistoricalPriceAt) == "function" then
            local ok, p, s = pcall(h.Pricing.GetItemHistoricalPriceAt, itemID, t, job.econKey)
            if ok and not hasSecret(p, s) then
                local np = finNum(p)
                if np and np > 0 then mkt, src = np, s end
            end
            -- Hourly backfill (maxDayNum == nil) must NEVER accept same-day hist7d closing/LATEST prices.
            if src == "hist7d" and maxDayNum == nil then
                mkt, src = nil, nil
            end
            -- In negative UTC offsets (e.g. UTC-8), local 23:59:59 falls in UTC day+1; never leak day+1 hist7d.
            if src == "hist7d" and maxDayNum and math.floor(t / 86400) > maxDayNum then
                mkt, src = nil, nil
                local cappedTs = math.min(t, maxDayNum * 86400 + 86399)
                local ok2, p2, s2 = pcall(h.Pricing.GetItemHistoricalPriceAt, itemID, cappedTs, job.econKey)
                if ok2 and not hasSecret(p2, s2) then
                    local np2 = finNum(p2)
                    if np2 and np2 > 0 then mkt, src = np2, s2 end
                end
            end
        end

        local obs = job.localObsCache[itemID]
        if obs == nil then
            obs = buildLocalObsForItem(h, job.hostDB, job.econKey, itemID)
            job.localObsCache[itemID] = obs
        end

        -- Prefer exact-hour local observation <= t when hist24 did not have that exact hour.
        local latestLocalPrice, latestLocalSameHour = nil, nil
        for i = #obs, 1, -1 do
            local e = obs[i]
            if e.ts <= t then
                if latestLocalPrice == nil then latestLocalPrice = e.price end
                if e.kind == "snap" and e.hour == targetHour then
                    latestLocalSameHour = e.price
                    break
                end
                if e.ts < targetHour * 3600 then break end
            end
        end
        if src ~= "hist24" and latestLocalSameHour then
            mkt = latestLocalSameHour
        end

        -- Unobserved at exact t: fall back ONLY to prior <= t historical quote, local <= t quote, or vendor/0.
        -- NEVER read LATEST / current live price, live cost basis, or any future (> t) quote!
        if not mkt then
            if h and h.Pricing and type(h.Pricing.GetItemSnapshotHist24) == "function" then
                local h24 = job.hist24Cache[itemID]
                if h24 == nil then
                    local ok, rec = pcall(h.Pricing.GetItemSnapshotHist24, itemID, job.econKey)
                    h24 = (ok and safeTable(rec) and type(rec.prices) == "table") and rec.prices or false
                    job.hist24Cache[itemID] = h24
                end
                if h24 then
                    local bestHr, bestP = nil, nil
                    for hr, p in pairs(h24) do
                        local nh = finNum(hr)
                        local np = finNum(p)
                        if nh and nh <= targetHour and np and np > 0 then
                            if not bestHr or nh > bestHr then bestHr, bestP = nh, np end
                        end
                    end
                    if bestP then mkt = bestP end
                end
            end
        end
        if not mkt then
            if h and h.Pricing and type(h.Pricing.GetItemSnapshotHist7d) == "function" then
                local h7 = job.hist7dCache[itemID]
                if h7 == nil then
                    local ok, rec = pcall(h.Pricing.GetItemSnapshotHist7d, itemID, job.econKey)
                    h7 = (ok and safeTable(rec) and type(rec.prices) == "table") and rec.prices or false
                    job.hist7dCache[itemID] = h7
                end
                if h7 then
                    local refTs = (job.snapAt and job.snapAt > 0) and job.snapAt or job.now
                    local refDay = (refTs and refTs > 0) and math.floor(refTs / 86400) or nil
                    local maxHist7dDay = maxDayNum and targetDay or (math.floor(t / 86400) - 1)
                    if refDay and maxHist7dDay >= refDay then
                        maxHist7dDay = refDay - 1
                    end
                    local bestD, bestP = nil, nil
                    for d, p in pairs(h7) do
                        local nd = finNum(d)
                        local np = finNum(p)
                        if nd and nd <= maxHist7dDay and np and np > 0 then
                            if not bestD or nd > bestD then bestD, bestP = nd, np end
                        end
                    end
                    if bestP then mkt = bestP end
                end
            end
        end
        if not mkt and latestLocalPrice then
            mkt = latestLocalPrice
        end

        if mkt and mkt > 0 and mkt >= vendor then return mkt end
        return vendor
    end

    local function collectEventsDesc(root, econKey, fromTs, toTs)
        local events = {}
        local seq = 0
        local fromDay = Store.DayKey(fromTs - 86400)
        local toDay = Store.DayKey(toTs)
        if Store.IterDays then
            Store.IterDays(fromDay, toDay, function(_, rows)
                for _, row in ipairs(rows or {}) do
                    if type(row) == "table" then
                        local rt = finNum(row.time)
                        local e = type(row.extra) == "table" and row.extra or {}
                        if rt and rt >= fromTs - 86400 and rt <= toTs
                            and not (e.tsm ~= nil and e.tsm ~= false)
                            and econMatches(row.econ, row.char, econKey) then
                            seq = seq + 1
                            events[#events + 1] = {
                                kind = "row",
                                time = rt,
                                order = finNum(e.replayOrder) or seq,
                                tie = seq,
                                row = row,
                            }
                        end
                    end
                end
            end)
        end
        if type(root.basisEvents) == "table" then
            for _, ev in ipairs(root.basisEvents) do
                if type(ev) == "table" and finNum(ev.cash) and finNum(ev.cash) ~= 0 then
                    local et = finNum(ev.time)
                    if et and et >= fromTs - 86400 and et <= toTs and econMatches(nil, ev.char, econKey) then
                        seq = seq + 1
                        events[#events + 1] = {
                            kind = "cash_loot",
                            time = et,
                            order = finNum(ev.order) or seq,
                            tie = seq,
                            char = ev.char,
                            cash = finNum(ev.cash),
                        }
                    end
                end
            end
        end
        local todayKey = Store.DayKey(toTs)
        if type(root.loot) == "table" and Store.DayKeyToDayNum then
            for day, byChar in pairs(root.loot) do
                if type(day) == "string" and day ~= Store.ARCHIVE_DAY and day >= fromDay and day <= todayKey and type(byChar) == "table" then
                    local dNum = Store.DayKeyToDayNum(day)
                    if dNum then
                        local lootTs = (day == todayKey) and toTs or math.min(toTs, bf.localDayEndTs(day, dNum))
                        for char, counters in pairs(byChar) do
                            if econMatches(nil, char, econKey) and type(counters) == "table" then
                                for key, q in pairs(counters) do
                                    local idStr = type(key) == "string" and key:match("^(%d+)|")
                                    local iid = idStr and tonumber(idStr) or 0
                                    local nq = finNum(q)
                                    if iid > 0 and nq and nq > 0 then
                                        seq = seq + 1
                                        events[#events + 1] = {
                                            kind = "item_loot",
                                            time = lootTs,
                                            order = seq,
                                            tie = seq,
                                            char = char,
                                            itemID = iid,
                                            qty = nq,
                                        }
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        if type(root.inTransitMail) == "table" then
            for _, m in ipairs(root.inTransitMail) do
                if type(m) == "table" and m.fromChar ~= "Auction House"
                    and type(m.toChar) == "string" and econMatches(m.econ, m.toChar, econKey)
                    and (m.expiresAt == nil or (finNum(m.expiresAt) or 0) > toTs) then
                    local sentAt = finNum(m.sentAt)
                    local mg = finNum(m.money) or 0
                    local hasItems = (type(m.items) == "table" and next(m.items) ~= nil)
                    if sentAt and sentAt > 0 and sentAt >= fromTs - 86400 and sentAt <= toTs and (mg > 0 or hasItems) then
                        seq = seq + 1
                        events[#events + 1] = {
                            kind = "in_transit_mail",
                            time = sentAt,
                            order = seq,
                            tie = seq,
                            toChar = m.toChar,
                            fromChar = m.fromChar,
                            money = mg,
                            items = hasItems and m.items or nil,
                        }
                    end
                end
            end
        end
        table.sort(events, function(a, b)
            if a.time ~= b.time then return a.time > b.time end
            if a.order ~= b.order then return a.order > b.order end
            return a.tie > b.tie
        end)
        return events
    end

    local function isItemKnownBound(job, id, extra)
        if type(extra) == "table" and (extra.bound == true or extra.soulbound == true or extra.wasEquipped == true) then
            return true
        end
        if not id or id <= 0 then return false end
        local cache = job and job.boundCache
        if cache and cache[id] ~= nil then return cache[id] end
        local h = job and job.h
        local bound = false
        if h and type(h.IsItemSellable) == "function" and h.IsItemSellable(id) == false then
            bound = true
        else
            local getInfo = (_G.C_Item and _G.C_Item.GetItemInfo) or _G.GetItemInfo
            if type(getInfo) == "function" then
                local ok, _, _, _, _, _, _, _, _, _, _, _, _, _, bindType = pcall(getInfo, id)
                if ok and not hasSecret(bindType) and (bindType == 1 or bindType == 4) then
                    bound = true
                end
            end
        end
        if cache then cache[id] = bound end
        return bound
    end

    local function rewindEvent(stateByChar, ev, job)
        if ev.kind == "cash_loot" then
            local st = ev.char and stateByChar[ev.char]
            if st then st.gold = math.max(0, st.gold - (ev.cash or 0)) end
            return
        elseif ev.kind == "item_loot" then
            local st = ev.char and stateByChar[ev.char]
            if st then addQty(st.held, ev.itemID, -(ev.qty or 0)) end
            return
        elseif ev.kind == "in_transit_mail" then
            local toSt = ev.toChar and stateByChar[ev.toChar]
            if toSt then
                if (ev.money or 0) > 0 then
                    toSt.gold = math.max(0, toSt.gold - ev.money)
                end
                if type(ev.items) == "table" and toSt.hasItemDetail then
                    local fromSt = ev.fromChar and stateByChar[ev.fromChar]
                    if fromSt and fromSt.hasItemDetail then
                        for iid, q in pairs(ev.items) do
                            addQty(toSt.held, iid, -q)
                            addQty(fromSt.held, iid, q)
                        end
                    end
                end
            end
            return
        end
        local row = ev.row
        if not row then return end
        local st = row.char and stateByChar[row.char]
        if not st then return end
        local typ = row.type
        local e = type(row.extra) == "table" and row.extra or {}
        local id = finNum(row.itemID) or 0
        local qty = finNum(row.qty) or 0
        local total = finNum(row.total) or 0

        if not e.nonCash and typ ~= "AUCTION_LOG" and typ ~= "MAIL_ITEM"
            and not (typ == "AH_BUY" and e.fromBid == true) and total ~= 0 then
            st.gold = math.max(0, st.gold - total)
        end

        if BUY_TYPES[typ] or (typ == "FAVOR_SPEND" and id > 0 and qty > 0) then
            if st.hasItemDetail then
                addQty(st.held, id, -qty)
            elseif BUY_TYPES[typ] and total < 0 and not e.nonCash then
                st.staticItems = math.max(0, (st.staticItems or 0) - (-total))
            end
        elseif SELL_TYPES[typ] then
            if typ == "AH_SELL" then
                addQty(st.listed, id, qty)
            elseif st.hasItemDetail then
                addQty(st.held, id, qty)
            else
                local cogsVal = finNum(row.cogs)
                local restoreVal = (cogsVal and cogsVal > 0) and cogsVal or math.max(0, total)
                if restoreVal > 0 then
                    st.staticItems = (st.staticItems or 0) + restoreVal
                end
            end
        elseif typ == "AH_POST" then
            local take = math.min(st.listed[id] or 0, qty)
            if take > 0 then
                addQty(st.listed, id, -take)
                if st.hasItemDetail then
                    addQty(st.held, id, take)
                else
                    local unitVal = finNum(row.unit) or 0
                    if unitVal > 0 then
                        st.staticItems = (st.staticItems or 0) + math.floor(take * unitVal + 0.5)
                    end
                end
            end
        elseif typ == "AH_CANCEL" or typ == "AH_EXPIRE" then
            local take = math.min(st.held[id] or 0, qty)
            if take > 0 then
                addQty(st.held, id, -take)
                addQty(st.listed, id, take)
            end
        elseif typ == "CRAFT" then
            if id > 0 and qty > 0 then addQty(st.held, id, -qty) end
            if type(e.reagents) == "table" then
                for _, rg in ipairs(e.reagents) do
                    if type(rg) == "table" then
                        addQty(st.held, rg.itemID or rg[1], rg.qty or rg[2])
                    end
                end
            elseif type(e.reagentInputs) == "string" and e.reagentInputs ~= "" then
                for rid, rqty in e.reagentInputs:gmatch("(%d+):([%d%.]+)") do
                    addQty(st.held, tonumber(rid), tonumber(rqty))
                end
            end
        elseif typ == "DISENCHANT_BROKEN" then
            if isItemKnownBound(job, id, e) then
                addQty(st.bound, id, qty)
            else
                addQty(st.held, id, qty)
            end
        elseif typ == "DISENCHANT_RECEIVE" then
            addQty(st.held, id, -qty)
        elseif typ == "DESTROY" then
            if isItemKnownBound(job, id, e) then
                addQty(st.bound, id, qty)
            else
                addQty(st.held, id, qty)
            end
            if type(e.outputs) == "string" and e.outputs ~= "" then
                for oid, oq in e.outputs:gmatch("(%d+):(%d+):%d+") do
                    addQty(st.held, tonumber(oid), -(tonumber(oq) or 0))
                end
            end
        elseif typ == "WRIT_TURNIN" then
            if id > 0 then addQty(st.held, id, math.max(1, qty)) end
            if finNum(e.reqItemID) and finNum(e.reqQty) then
                addQty(st.held, e.reqItemID, e.reqQty)
            end
            local pTier = type(e.pouchTier) == "string" and e.pouchTier or nil
            if not pTier and id > 0 and Model and Model.GetIndexes then
                local idxW = Model.GetIndexes()
                local wInfo = idxW and idxW.WRIT_BY_ITEM and idxW.WRIT_BY_ITEM[id]
                pTier = wInfo and wInfo.tier or nil
            end
            local pouchID = pTier and POUCH_TIER_TO_ID[pTier] or nil
            if pouchID then
                addQty(st.held, pouchID, -math.max(1, qty))
            end
        elseif typ == "CRATE_TURNIN" then
            if id > 0 then addQty(st.held, id, math.max(1, qty)) end
            if type(e.bundleInputs) == "string" and e.bundleInputs ~= "" then
                for bid, bq in e.bundleInputs:gmatch("(%d+):([%d%.]+)") do
                    addQty(st.held, tonumber(bid), tonumber(bq))
                end
            end
        elseif typ == "MAIL_ITEM" then
            if e.direction == "out" then
                addQty(st.held, id, qty)
            elseif e.direction == "in" then
                addQty(st.held, id, -qty)
            end
        elseif typ == "POUCH_MONEY" then
            if id > 0 and POUCH_CASH_AVG[id] then
                addQty(st.held, id, math.max(1, qty))
            end
        elseif typ == "LOOT" or typ == "GATHER" then
            addQty(st.held, id, -qty)
        end
    end

    local function evaluateCharsAt(job, t, maxDayNum)
        local charsMap = {}
        for _, c in ipairs(job.charList) do
            local st = job.stateByChar[c]
            if st then
                local itemsVal = st.hasItemDetail and 0 or (st.staticItems or 0)
                if st.hasItemDetail then
                    for iid, q in pairs(st.held) do
                        if q > 0 then
                            itemsVal = itemsVal + math.floor(q * valueItemAt(job, iid, t, false, maxDayNum) + 0.5)
                        end
                    end
                    for iid, q in pairs(st.bound) do
                        if q > 0 then
                            itemsVal = itemsVal + math.floor(q * valueItemAt(job, iid, t, true, maxDayNum) + 0.5)
                        end
                    end
                end
                local listedVal = 0
                for iid, q in pairs(st.listed) do
                    if q > 0 then
                        listedVal = listedVal + math.floor(q * valueItemAt(job, iid, t, false, maxDayNum) + 0.5)
                    end
                end
                charsMap[c] = {
                    gold = math.max(0, math.floor((st.gold or 0) + 0.5)),
                    items = math.max(0, math.floor(itemsVal + 0.5)),
                    listed = math.max(0, math.floor(listedVal + 0.5)),
                    econ = job.econKey,
                }
            end
        end
        return charsMap
    end

    local function processTask(job, task)
        local events = job.events
        while job.evIdx <= #events and events[job.evIdx].time > task.t do
            rewindEvent(job.stateByChar, events[job.evIdx], job)
            job.evIdx = job.evIdx + 1
        end
        local charsMap = evaluateCharsAt(job, task.t, task.kind == "daily" and task.dayNum or nil)
        local saveOpts = { now = job.now, silent = true, upgradeBackfilled = job.allowUpgrade }
        if task.kind == "hourly" then
            if Store.SaveHistoricalIntradayPoint(task.dayKey, task.t, charsMap, saveOpts) then
                job.hourlyWritten = job.hourlyWritten + 1
                job.writtenCount = job.writtenCount + 1
            end
        else
            for _, c in ipairs(job.charList) do
                local snap = charsMap[c]
                if snap and Store.SaveHistoricalDailySnap(c, task.dayKey, snap, saveOpts) then
                    job.dailyWritten = job.dailyWritten + 1
                    job.writtenCount = job.writtenCount + 1
                end
            end
        end
    end

    local function finishJob(job)
        if bf.activeJob == job then bf.activeJob = nil end
        bf.running = false
        bf.pausedJob = nil
        Store.SetWealthBackfillWatermark(job.econKey, {
            snapAt = job.snapAt,
            coveredTo = job.targetEndHour,
            lastRunAt = job.now,
            charSig = job.charSig or "",
        })
        if job.writtenCount > 0 then
            local h = job.h
            if h and h.DashboardBrief then
                if type(h.DashboardBrief.Invalidate) == "function" then
                    pcall(h.DashboardBrief.Invalidate)
                elseif type(h.DashboardBrief.InvalidateCache) == "function" then
                    pcall(h.DashboardBrief.InvalidateCache)
                end
            end
            if ns.Model and type(ns.Model.Invalidate) == "function" then
                pcall(ns.Model.Invalidate)
            end
            if ns.UI and type(ns.UI.ScheduleRefresh) == "function" then
                pcall(ns.UI.ScheduleRefresh)
            end
        end
        if bf.deferredByCombat and not inCombat() then
            local pending = bf.deferredOpts
            bf.deferredByCombat = false
            bf.deferredOpts = nil
            Capture.ScheduleWealthHistoryBackfill(pending)
        end
    end

    local function stepJob(job)
        if job.token ~= bf.runToken then
            if bf.activeJob == job or bf.activeJob == nil then
                bf.activeJob = nil
                bf.running = false
            end
            return
        end
        if not ready() or Store.IsDisabled("SNAPSHOT") then
            bf.activeJob = nil
            bf.pausedJob = nil
            bf.running = false
            return
        end
        if inCombat() then
            bf.pausedJob = job
            bf.activeJob = nil
            bf.running = false
            return
        end
        local okStep, errStep = pcall(function()
            local processedHourly, processedDaily = 0, 0
            while job.idx <= #job.tasks do
                local task = job.tasks[job.idx]
                if task.kind == "daily" then
                    if processedHourly > 0 or processedDaily >= 1 then break end
                    processTask(job, task)
                    processedDaily = processedDaily + 1
                    job.idx = job.idx + 1
                else
                    if processedDaily > 0 or processedHourly >= 2 then break end
                    processTask(job, task)
                    processedHourly = processedHourly + 1
                    job.idx = job.idx + 1
                end
            end
            if job.idx > #job.tasks then
                finishJob(job)
            end
        end)
        if not okStep then
            if bf.activeJob == job or bf.activeJob == nil then
                bf.running = false
                bf.activeJob = nil
            end
            error(errStep)
        end
        if job.idx <= #job.tasks then
            if _G.C_Timer and _G.C_Timer.After then
                _G.C_Timer.After(BACKFILL_TICK_SEC, function()
                    safeCall("SNAPSHOT", stepJob, job)
                end)
            else
                stepJob(job)
            end
        end
    end

    local function executeBackfill(opts)
        if not ready() or Store.IsDisabled("SNAPSHOT") then return false, "not_ready" end
        local root = db()
        if type(root) ~= "table" then return false, "no_db" end
        syncBackfillDB(root)
        if inCombat() then
            if type(opts) == "table" and opts.force == true then bf.pausedJob = nil end
            bf.deferredByCombat = true
            bf.deferredOpts = opts
            return false, "combat_deferred"
        end
        local h = H()
        local hostDB = _G.MerchantMasterDB
        local curChar, activeEcon = Store.CurrentCharAndEcon()
        local econKey = (type(opts) == "table" and type(opts.econ) == "string" and opts.econ ~= "") and opts.econ or activeEcon
        if type(econKey) ~= "string" or econKey == "" then return false, "no_econ" end
        local now = (type(opts) == "table" and finNum(opts.now)) or nowSec()
        if not now or now <= 0 then return false, "no_time" end
        local curHourFloor = math.floor(now / 3600) * 3600
        local targetEndHour = curHourFloor - 3600
        local snapAt = getSnapMetaUpdatedAt(h, econKey)
        local force = (type(opts) == "table" and opts.force == true)

        local charList = collectEconChars(root, hostDB, econKey, curChar)
        local charSig = table.concat(charList, ",")

        -- O(1) watermark early-exit (< 0.05 ms)
        local wm = Store.GetWealthBackfillWatermark and Store.GetWealthBackfillWatermark(econKey) or nil
        local wmSnapAt = (type(wm) == "table" and tonumber(wm.snapAt)) or 0
        local wmCoveredTo = (type(wm) == "table" and tonumber(wm.coveredTo)) or 0
        local wmCharSig = (type(wm) == "table" and type(wm.charSig) == "string") and wm.charSig or ""
        if not force and type(wm) == "table"
            and wmSnapAt == snapAt
            and wmCoveredTo >= targetEndHour
            and wmCharSig == charSig then
            return false, "up_to_date"
        end
        local allowUpgrade = force or (snapAt > 0 and snapAt ~= wmSnapAt)

        if #charList == 0 then
            if Store.SetWealthBackfillWatermark then
                Store.SetWealthBackfillWatermark(econKey, { snapAt = snapAt, coveredTo = targetEndHour, lastRunAt = now, charSig = charSig })
            end
            return false, "no_chars"
        end

        -- Scan missing (or upgradeable backfilled) hourly (<=24h within 7d window) and daily (<=7d) slots for THIS economy
        local tasks = {}
        local minTs7d = now - BACKFILL_DAYS * 86400
        local hourlyFloor = math.max(minTs7d, curHourFloor - BACKFILL_HOURS * 3600)
        local scanHourlyStart = hourlyFloor
        if not force and type(wm) == "table" and wmSnapAt == snapAt and wmCoveredTo > 0 and wmCharSig == charSig then
            scanHourlyStart = math.max(hourlyFloor, wmCoveredTo + 3600)
        end
        local intraday = type(root.intradaySnaps) == "table" and root.intradaySnaps or {}
        for slotTs = targetEndHour, scanHourlyStart, -3600 do
            local dk = Store.DayKey(slotTs)
            local ek = (Store.IntradayPointKey and Store.IntradayPointKey(slotTs)) or tostring(math.floor(slotTs / 3600) * 3600)
            local dayRec = intraday[dk]
            local pt = (Store.FindIntradayPoint and Store.FindIntradayPoint(dayRec, slotTs)) or nil
            if not pt and type(dayRec) == "table" and type(dayRec.points) == "table" then
                pt = dayRec.points[ek]
            end
            local ptChars = type(pt) == "table" and type(pt.chars) == "table" and pt.chars or nil
            local needsSlot = false
            for _, c in ipairs(charList) do
                local existing = ptChars and ptChars[c] or nil
                if type(existing) ~= "table" then
                    needsSlot = true
                    break
                elseif allowUpgrade and (existing.backfilled == true or (existing.backfilled == nil and pt.backfilled == true)) then
                    needsSlot = true
                    break
                end
            end
            if needsSlot then
                tasks[#tasks + 1] = { kind = "hourly", t = slotTs, dayKey = dk, hourKey = ek }
            end
        end

        local todayKey = Store.DayKey(now)
        local todayNum = Store.DayKeyToDayNum and Store.DayKeyToDayNum(todayKey) or nil
        if todayNum and Store.DayNumToDayKey then
            local snapsRoot = type(root.snaps) == "table" and root.snaps or {}
            for dOff = 1, BACKFILL_DAYS do
                local dNum = todayNum - dOff
                local dk = Store.DayNumToDayKey(dNum)
                if dk then
                    local needsDay = false
                    for _, c in ipairs(charList) do
                        local cs = snapsRoot[c]
                        local existing = type(cs) == "table" and cs[dk] or nil
                        if existing == nil then
                            needsDay = true
                            break
                        elseif allowUpgrade and type(existing) == "table" and existing.backfilled == true then
                            needsDay = true
                            break
                        end
                    end
                    if needsDay then
                        local dayCloseTs = math.min(now, bf.localDayEndTs(dk, dNum))
                        tasks[#tasks + 1] = { kind = "daily", t = dayCloseTs, dayKey = dk, dayNum = dNum }
                    end
                end
            end
        end

        if #tasks == 0 then
            if Store.SetWealthBackfillWatermark then
                Store.SetWealthBackfillWatermark(econKey, { snapAt = snapAt, coveredTo = targetEndHour, lastRunAt = now, charSig = charSig })
            end
            return false, "no_missing_slots"
        end

        table.sort(tasks, function(a, b)
            if a.t ~= b.t then return a.t > b.t end
            return (a.kind == "hourly" and b.kind == "daily")
        end)

        bf.runToken = bf.runToken + 1
        bf.pausedJob = nil
        local job = {
            token = bf.runToken,
            h = h,
            hostDB = hostDB,
            econKey = econKey,
            now = now,
            snapAt = snapAt,
            allowUpgrade = allowUpgrade,
            targetEndHour = targetEndHour,
            charList = charList,
            charSig = charSig,
            stateByChar = buildCurrentEconState(h, hostDB, root, econKey, curChar, charList, now),
            events = collectEventsDesc(root, econKey, minTs7d, now),
            evIdx = 1,
            tasks = tasks,
            idx = 1,
            writtenCount = 0,
            hourlyWritten = 0,
            dailyWritten = 0,
            vendorCache = {},
            sellableCache = {},
            boundCache = {},
            localObsCache = {},
            hist24Cache = {},
            hist7dCache = {},
        }
        bf.running = true
        bf.activeJob = job

        if type(opts) == "table" and opts.immediate == true then
            local okImm, errImm = pcall(function()
                while job.idx <= #job.tasks do
                    processTask(job, job.tasks[job.idx])
                    job.idx = job.idx + 1
                end
                finishJob(job)
            end)
            if not okImm then
                if bf.activeJob == job or bf.activeJob == nil then
                    bf.running = false
                    bf.activeJob = nil
                end
                error(errImm)
            end
            return true, "done", { hourlyWritten = job.hourlyWritten, dailyWritten = job.dailyWritten }
        end

        stepJob(job)
        return true, bf.running and "running" or "done", { hourlyWritten = job.hourlyWritten, dailyWritten = job.dailyWritten }
    end

    function Capture.ScheduleWealthHistoryBackfill(opts)
        opts = type(opts) == "table" and opts or {}
        if not ready() or Store.IsDisabled("SNAPSHOT") then return false, "not_ready" end
        syncBackfillDB(db())
        if inCombat() then
            if opts.force == true then bf.pausedJob = nil end
            bf.deferredByCombat = true
            bf.deferredOpts = opts
            return false, "combat_deferred"
        end
        if opts.immediate == true then
            bf.scheduled = false
            bf.scheduledKey = nil
            bf.pausedJob = nil
            if opts.force == true then
                bf.activeJob = nil
                bf.running = false
            end
            return executeBackfill(opts)
        end
        local delay = finNum(opts.delay)
        if delay == nil or delay < 0 then delay = BACKFILL_DELAY_SEC end
        local curChar, activeEcon = Store.CurrentCharAndEcon()
        local econKey = (type(opts.econ) == "string" and opts.econ ~= "") and opts.econ or activeEcon
        local snapAt = getSnapMetaUpdatedAt(H(), econKey)
        local now = finNum(opts.now) or nowSec()
        local targetEndHour = math.floor(now / 3600) * 3600 - 3600
        local charSig = table.concat(collectEconChars(db(), _G.MerchantMasterDB, econKey, curChar), ",")
        local wm = Store.GetWealthBackfillWatermark and Store.GetWealthBackfillWatermark(econKey) or nil
        if not opts.force and type(wm) == "table"
            and (tonumber(wm.snapAt) or 0) == snapAt
            and (tonumber(wm.coveredTo) or 0) >= targetEndHour
            and (type(wm.charSig) == "string" and wm.charSig or "") == charSig then
            return false, "up_to_date"
        end
        local schedKey = tostring(econKey) .. "|" .. tostring(snapAt) .. "|" .. tostring(targetEndHour) .. "|" .. charSig
        if (bf.scheduled and bf.scheduledKey == schedKey) or (bf.running and not opts.force) then
            return false, "already_scheduled"
        end
        if _G.C_Timer and _G.C_Timer.After then
            bf.scheduled = true
            bf.scheduledKey = schedKey
            bf.pausedJob = nil
            bf.activeJob = nil
            bf.running = false
            local schedToken = bf.runToken + 1
            bf.runToken = schedToken
            _G.C_Timer.After(delay, function()
                if bf.runToken ~= schedToken then return end
                bf.scheduled = false
                bf.scheduledKey = nil
                safeCall("SNAPSHOT", executeBackfill, opts)
            end)
            return true, "scheduled"
        end
        if delay == 0 then
            bf.pausedJob = nil
            return executeBackfill(opts)
        end
        return false, "no_timer"
    end

    resumeWealthBackfillAfterCombat = function()
        if inCombat() or not ready() or Store.IsDisabled("SNAPSHOT") then return end
        local forceDeferred = (bf.deferredByCombat and type(bf.deferredOpts) == "table" and bf.deferredOpts.force == true)
        if bf.pausedJob then
            local job = bf.pausedJob
            bf.pausedJob = nil
            if not forceDeferred and job.token == bf.runToken then
                bf.activeJob = job
                bf.running = true
                if _G.C_Timer and _G.C_Timer.After then
                    _G.C_Timer.After(BACKFILL_TICK_SEC, function()
                        safeCall("SNAPSHOT", stepJob, job)
                    end)
                else
                    stepJob(job)
                end
                return
            end
        end
        if bf.deferredByCombat then
            local pending = bf.deferredOpts
            bf.deferredByCombat = false
            bf.deferredOpts = nil
            Capture.ScheduleWealthHistoryBackfill(pending)
        end
    end

    registerSnapshotBackfillListener = function()
        if bf.listenerRegistered then return end
        local h = H()
        if h and type(h.RegisterPriceChangeListener) == "function" then
            bf.listenerRegistered = true
            h.RegisterPriceChangeListener(function(reason)
                if reason == "snapshot" and ready() then
                    Capture.ScheduleWealthHistoryBackfill({ delay = BACKFILL_DELAY_SEC })
                end
            end)
        end
    end
end
local handlers={}
local function recordAHBuyInTransit(buyRow, itemID, qty)
    local iid = tonumber(itemID) or 0
    local q = tonumber(qty) or 0
    if iid <= 0 or q <= 0 or not (ns.Inventory and type(ns.Inventory.RecordInTransitMail) == "function") then return end
    local c, ek
    if type(buyRow) == "table" and type(buyRow.char) == "string" and buyRow.char ~= "" then
        c, ek = buyRow.char, buyRow.econ
    elseif Store and type(Store.CurrentCharAndEcon) == "function" then
        c, ek = Store.CurrentCharAndEcon()
    end
    if type(c) == "string" and c ~= "" then
        pcall(ns.Inventory.RecordInTransitMail, c, { { itemID = iid, qty = q } }, 0, (type(buyRow) == "table" and tonumber(buyRow.time)) or nowSec(), "Auction House", ek, { dedupWindowSec = 5, ahSource = "capture" })
    end
end
handlers.COMMODITY_PRICE_UPDATED=function(unit,total) if ws3.pendingCommodity then ws3.pendingCommodity.unit=tonumber(unit) or 0; ws3.pendingCommodity.total=tonumber(total) or 0 end end
handlers.COMMODITY_PURCHASE_SUCCEEDED=function()
    local p=ws3.pendingCommodity; ws3.pendingCommodity=nil
    if p then
        local buyRow = append("AH_BUY",p.itemID,p.qty,p.unit,-p.total,"Auction House")
        recordAHBuyInTransit(buyRow, p.itemID, p.qty)
    end
end
handlers.COMMODITY_PURCHASE_FAILED=function() ws3.pendingCommodity=nil end
local function isBankOpen()
    if ns.Inventory and ns.Inventory.IsBankOpen then return ns.Inventory.IsBankOpen() end
    local h=H()
    if Capture._bankOpen==true or (h and h.app and h.app.atBank==true) then return true end
    local shown=_G.BankFrame and _G.BankFrame.IsShown and _G.BankFrame:IsShown()
    return not hasSecret(shown) and shown==true or false
end
function Capture.ResetOwnedAuctionsSession()
    ws3.ahSessionID=(ws3.ahSessionID or 0)+1
    ws3.ownedPrimeScheduled=false
    ws3.ownedQueriedInSession=false
    ws3.ownedUpdatedInSession=false
    ws3.canceledInSession=false
    ws3.ownedPrimeWanted=false
    ws3.ownedPrimeWaitingThrottle=false
    ws3.ownedPrimeAttempts=0
    ws3.lastPrimeAttemptMono=nil
    ws3.ownedPrimeTimerGen=(ws3.ownedPrimeTimerGen or 0)+1
end
function ws3.scheduleOwnedPrimeTimer(session,delay,isRetry,fromThrottleEvent)
    ws3.ownedPrimeScheduled=true
    ws3.ownedPrimeTimerGen=(ws3.ownedPrimeTimerGen or 0)+1
    local gen=ws3.ownedPrimeTimerGen
    after(delay,function()
        if (ws3.ownedPrimeTimerGen or 0)~=gen then return end
        ws3.ownedPrimeScheduled=false
        ws3.runOwnedPrimeAttempt(session,isRetry,fromThrottleEvent)
    end)
end
function ws3.runOwnedPrimeAttempt(session,isRetry,fromThrottleEvent)
    if not ready() or (ws3.ahSessionID or 0)~=session or ws3.ownedQueriedInSession or ws3.ownedUpdatedInSession then
        ws3.ownedPrimeWanted=false
        ws3.ownedPrimeWaitingThrottle=false
        return
    end
    local ahFrame=_G.AuctionHouseFrame
    local ahShown=ahFrame and ahFrame.IsShown and ahFrame:IsShown()
    if hasSecret(ahShown) or ahShown~=true then
        ws3.ownedPrimeWanted=false
        ws3.ownedPrimeWaitingThrottle=false
        return
    end
    local curAH=_G.C_AuctionHouse
    if not curAH or type(curAH.QueryOwnedAuctions)~="function" then
        ws3.ownedPrimeWanted=false
        ws3.ownedPrimeWaitingThrottle=false
        return
    end
    local h=H()
    local cancelEng=h and h.AHCancelEngine
    local cSt=cancelEng and type(cancelEng.GetState)=="function" and cancelEng.GetState() or nil
    if type(cSt)=="table" and (cSt.ownedLoaded==true or (tonumber(cSt.lastOwnedQueryAt) or 0)>0) then
        ws3.ownedPrimeWanted=false
        ws3.ownedPrimeWaitingThrottle=false
        return
    end
    local nowM=ws3.nowMono()
    if isRetry and not fromThrottleEvent and ws3.lastPrimeAttemptMono~=nil and nowM<=ws3.lastPrimeAttemptMono then
        return
    end
    if (ws3.ownedPrimeAttempts or 0)>=6 then
        ws3.ownedPrimeWanted=false
        ws3.ownedPrimeWaitingThrottle=false
        return
    end
    ws3.lastPrimeAttemptMono=nowM
    ws3.ownedPrimeAttempts=(ws3.ownedPrimeAttempts or 0)+1
    if type(curAH.IsThrottledMessageSystemReady)=="function" then
        local okR,isReady=pcall(curAH.IsThrottledMessageSystemReady)
        if not okR or hasSecret(isReady) or isReady~=true then
            ws3.ownedPrimeWaitingThrottle=true
            if ws3.ownedPrimeAttempts<6 then
                ws3.scheduleOwnedPrimeTimer(session,2.0,true,false)
            end
            return
        end
    end
    ws3.ownedPrimeWaitingThrottle=false
    local busy=(h and h.app and h.app._ahBuyingMode==true) or false
    if not busy then
        local ms=h and h.MarketScan
        if ms then
            local msSt=type(ms.GetState)=="function" and ms.GetState() or nil
            if type(msSt)=="table" and msSt.active then busy=true end
            if not busy and type(ms.HasActiveBagScan)=="function" and ms.HasActiveBagScan() then busy=true end
        end
    end
    if not busy and h and h.AHChannel and type(h.AHChannel.IsBusy)=="function" and h.AHChannel.IsBusy() then
        busy=true
    end
    if not busy and type(cSt)=="table" and (cSt.scanning or cSt.pendingOwnedRefresh) then
        busy=true
    end
    if busy then
        if ws3.ownedPrimeAttempts<6 then
            local delays={1.5,3.0,5.0}
            local delay=delays[math.min(ws3.ownedPrimeAttempts,#delays)] or 5.0
            ws3.scheduleOwnedPrimeTimer(session,delay,true,false)
        else
            ws3.ownedPrimeWanted=false
        end
        return
    end
    if ws3.ownedQueriedInSession or ws3.ownedUpdatedInSession then
        ws3.ownedPrimeWanted=false
        return
    end
    ws3.ownedQueriedInSession=true
    ws3.ownedPrimeWanted=false
    local okQ=pcall(curAH.QueryOwnedAuctions,{})
    if not okQ then
        ws3.ownedQueriedInSession=false
    end
end
function Capture.PrimeOwnedAuctionsQuery()
    if ws3.ownedPrimeScheduled or ws3.ownedQueriedInSession or ws3.ownedUpdatedInSession then return false end
    local ah=_G.C_AuctionHouse
    if not ah or type(ah.QueryOwnedAuctions)~="function" then return false end
    ws3.ownedPrimeWanted=true
    local session=ws3.ahSessionID or 0
    ws3.scheduleOwnedPrimeTimer(session,0.25,false,false)
    return true
end
handlers.AUCTION_HOUSE_SHOW=function()
    Capture.PrimeOwnedAuctionsQuery()
end
handlers.AUCTION_HOUSE_THROTTLED_SYSTEM_READY=function()
    if not ws3.ownedPrimeWanted or not ws3.ownedPrimeWaitingThrottle then return end
    if ws3.ownedQueriedInSession or ws3.ownedUpdatedInSession then
        ws3.ownedPrimeWanted=false
        ws3.ownedPrimeWaitingThrottle=false
        return
    end
    ws3.ownedPrimeWaitingThrottle=false
    local session=ws3.ahSessionID or 0
    ws3.scheduleOwnedPrimeTimer(session,0.15,true,true)
end
handlers.AUCTION_HOUSE_CLOSED=function()
    Capture.ResetOwnedAuctionsSession()
    local hClosed=H()
    local cancelEng=hClosed and hClosed.AHCancelEngine
    local cSt=cancelEng and type(cancelEng.GetState)=="function" and cancelEng.GetState() or nil
    if cancelEng and type(cancelEng.OnAuctionHouseClosed)=="function"
        and type(cSt)=="table" and (cSt.ownedLoaded or (tonumber(cSt.lastOwnedQueryAt) or 0)>0) then
        pcall(cancelEng.OnAuctionHouseClosed)
    end
    ws3.pendingCommodity=nil; ws3.pendingBid=nil
    for i=#ws3.pendingPostQueue,1,-1 do
        if isPendingPostAwaitingConfirm(ws3.pendingPostQueue[i]) then
            table.remove(ws3.pendingPostQueue,i)
        end
    end
    for k in pairs(ws3.auctionCache) do ws3.auctionCache[k]=nil end
    ws3.auctionCacheCount=0
    ws3.auctionCacheRing={}
    ws3.auctionCacheHead=1
    ws3.auctionCacheTail=0
    ws3.itemSearchHighWater={}
    ws3.lastSearchedItemKey=nil
    for k in pairs(ws3.ownedByID) do ws3.ownedByID[k]=nil end
    ws3.prunePendingCancels(nowSec())
    if ns.Inventory then
        ns.Inventory.ScanCurrentChar({ skipGear = true })
        if ns.Inventory.NotifyOwnershipChange then ns.Inventory.NotifyOwnershipChange("ownership") end
    end
    dirtySnapshot()
end
handlers.AUCTION_HOUSE_PURCHASE_COMPLETED=function(id)
    local p=ws3.pendingBid
    if p and p.isBuyout~=false and (id==nil or id==p.auctionID) and nowSec()-p.at<=30 then
        ws3.pendingBid=nil
        local buyLink,buyName,buyVar=Capture._h.resolveVariant(p.itemID,p.itemLink,p.itemName,p.itemKey)
        local extra=(buyLink or buyName or buyVar) and {itemLink=buyLink,itemName=buyName,name=buyName,variant=buyVar} or nil
        local buyRow = append("AH_BUY",p.itemID,p.qty,math.floor(p.amount/math.max(1,p.qty)+0.5),-p.amount,"Auction House",extra)
        recordAHBuyInTransit(buyRow, p.itemID, p.qty)
    end
end
handlers.AUCTION_HOUSE_AUCTION_CREATED=function(id) confirmPost(false,not hasSecret(id) and tonumber(id) or nil) end
local function hasCollectableAHMail()
    for _,m in pairs(ws3.mailCache) do
        if type(m)=="table" and not m.consumed and mailCollectable(m) then return true end
    end
    return false
end
function ws3.hasRecentUnsettledSaleNotice(char,windowSec,refNow)
    if type(char)~="string" or char=="" then return false end
    local notices=ws3.liveSoldNoticeTime
    if type(notices)~="table" or next(notices)==nil then return false end
    local nowTs=tonumber(refNow) or nowSec()
    local win=tonumber(windowSec) or 3900
    local openLots=Store.Lots and Store.Lots(char) or nil
    if type(openLots)~="table" or next(openLots)==nil then return false end
    local openByID,openNames={},{}
    for rawID,lotList in pairs(openLots) do
        local nid=tonumber(rawID)
        if nid and nid>0 and type(lotList)=="table" then
            for _,lot in ipairs(lotList) do
                if type(lot)=="table" and (tonumber(lot.qty) or 0)>0 then
                    local pAt=tonumber(lot.postedAt) or 0
                    if pAt<=0 or nowTs<=0 or (nowTs-pAt)<=52*3600 then
                        openByID[nid]=true
                        if type(lot.name)=="string" and lot.name~="" then openNames[lot.name]=true end
                        if type(lot.baseName)=="string" and lot.baseName~="" then openNames[lot.baseName]=true end
                        local mName=Model and Model.ItemName and Model.ItemName(nid) or nil
                        if type(mName)=="string" and mName~="" then openNames[mName]=true end
                    end
                end
            end
        end
    end
    if next(openByID)==nil then return false end
    for soldName,at in pairs(notices) do
        local ts=tonumber(at) or 0
        if ts>0 and (nowTs-ts)>=0 and (nowTs-ts)<win then
            if openNames[soldName] then return true end
            local rid=Store.ResolveItemIDByName and Store.ResolveItemIDByName(char,soldName) or 0
            if rid and rid>0 and openByID[rid] then return true end
        end
    end
    return false
end
Capture.HasRecentUnsettledSaleNotice=ws3.hasRecentUnsettledSaleNotice
function Capture.ReconcileCleanMailboxCommit(char,snapshot)
    if type(char)~="string" or char=="" or type(snapshot)~="table" then return 0 end
    if snapshot.partial==true or snapshot.paginated==true or snapshot.mailPaginated==true then return 0 end
    if (tonumber(snapshot.inboxAHSellerMoney) or 0)>0 then return 0 end
    if type(snapshot.ahSellerQty)=="table" and next(snapshot.ahSellerQty)~=nil then return 0 end
    if type(snapshot.ahReturnMail)=="table" and next(snapshot.ahReturnMail)~=nil then return 0 end
    if hasCollectableAHMail() then return 0 end
    if ws3.hasRecentUnsettledSaleNotice(char,3900) then return 0 end
    local root=db()
    local oa=type(root)=="table" and type(root.ownedAuctions)=="table" and root.ownedAuctions[char] or nil
    if type(oa)~="table" then return 0 end
    local hadNewMailBefore=(oa.hadNewMail==true)
    oa.hadNewMail=nil
    if hadNewMailBefore and ns.Inventory then
        ns.Inventory.version=(ns.Inventory.version or 1)+1
        if ns.Inventory.NotifyOwnershipChange then ns.Inventory.NotifyOwnershipChange("ownership") end
    end
    local capturedAt=ws3.ownedCapturedAtByChar and ws3.ownedCapturedAtByChar[char] or nil
    local oaAt=tonumber(oa.updatedAt) or 0
    if not capturedAt or oaAt<=0 or capturedAt~=oaAt then return 0 end
    if #ws3.pendingPostQueue>0 or (ws3.lastConfirmedPost and nowSec()-ws3.lastConfirmedPost.at<=30) then return 0 end
    local activeIDs,counts={},{}
    if type(oa.byAuctionID)=="table" then
        for aid,entry in pairs(oa.byAuctionID) do
            if type(entry)=="table" and (entry.status==nil or entry.status==0 or entry.status==1) then
                activeIDs[tonumber(aid) or aid]=true
            end
        end
    end
    if type(oa.active)=="table" then
        for id,q in pairs(oa.active) do
            local nid=tonumber(id)
            if nid and nid>0 and (tonumber(q) or 0)>0 then counts[nid]=(counts[nid] or 0)+tonumber(q) end
        end
    end
    if type(oa.soldPending)=="table" then
        for id,q in pairs(oa.soldPending) do
            local nid=tonumber(id)
            if nid and nid>0 and (tonumber(q) or 0)>0 then counts[nid]=(counts[nid] or 0)+tonumber(q) end
        end
    end
    return Store.PruneMissingLots and Store.PruneMissingLots(char,activeIDs,counts,oaAt-60) or 0
end
function Capture.SyncOwnedAuctions(preList,preCount)
    local ah=_G.C_AuctionHouse
    if not preList and (not ah or not ah.GetNumOwnedAuctions or not ah.GetOwnedAuctionInfo) then return 0 end
    if not (_G.AuctionHouseFrame and _G.AuctionHouseFrame.IsShown and _G.AuctionHouseFrame:IsShown()) then return 0 end
    if #ws3.pendingPostQueue>0 or (ws3.lastConfirmedPost and nowSec()-ws3.lastConfirmedPost.at<=30) then return 0 end
    local hasNewMail=_G.HasNewMail and _G.HasNewMail()
    if hasSecret(hasNewMail) then return 0 end
    local char=Store.CurrentCharAndEcon()
    local root=db()
    local invChar=type(root)=="table" and type(root.inventory)=="table" and root.inventory[char] or nil
    if type(invChar)=="table" and invChar.mailPaginated==true then return 0 end
    local deadOnly=(not Capture.visitedMailboxThisSession and hasNewMail~=false) or hasNewMail==true or hasCollectableAHMail() or ws3.hasRecentUnsettledSaleNotice(char,3900)
    local n=preCount
    if n==nil then n=ah and ah.GetNumOwnedAuctions and ah.GetNumOwnedAuctions() end
    if n==nil or hasSecret(n) then return 0 end
    n=tonumber(n); if not n then return 0 end
    local activeIDs,counts={},{}
    for i=1,n do
        local info=preList and preList[i] or ah.GetOwnedAuctionInfo(i)
        if safeTable(info) then
            if hasSecret(info.auctionID,info.status,info.quantity) then return 0 end
            local id=auctionItem(info)
            if info.auctionID then activeIDs[info.auctionID]=true end
            -- Both active (0) and sold-awaiting-mail (1) remain open until mail arrives.
            if id and (info.status==nil or info.status==0 or info.status==1) then
                counts[id]=(counts[id] or 0)+(tonumber(info.quantity) or 1)
            end
        end
    end
    local cutoff = deadOnly and (nowSec() - 52 * 3600) or (nowSec() - 60)
    return Store.PruneMissingLots and Store.PruneMissingLots(char,activeIDs,counts,cutoff) or 0
end
local function indexOwnedAuctionNames(preList,preCount)
    local ah=_G.C_AuctionHouse
    if not preList and (not ah or not ah.GetNumOwnedAuctions or not ah.GetOwnedAuctionInfo) then return 0 end
    local n=preCount
    if n==nil then n=ah and ah.GetNumOwnedAuctions and ah.GetNumOwnedAuctions() end
    if hasSecret(n) or not tonumber(n) then return 0 end
    for k in pairs(ws3.ownedByID) do ws3.ownedByID[k]=nil end
    local indexed=0
    for i=1,tonumber(n) do
        local info=preList and preList[i] or ah.GetOwnedAuctionInfo(i)
        if safeTable(info) then
            if not hasSecret(info.auctionID) and info.auctionID~=nil then
                ws3.ownedByID[info.auctionID]=info
            end
            local id=auctionItem(info)
            if id and id>0 and not ws3.indexedOwnedItemIDs[id] then
                local nm=ownedAuctionName(info)
                if nm and nm~="" then
                    if Store.IndexItemName then Store.IndexItemName(nm,id) end
                    ws3.indexedOwnedItemIDs[id]=true
                    indexed=indexed+1
                end
            end
        end
    end
    return indexed
end
function ws3.captureOwnedAuctionsSnapshot(fromOwnedEvent,preList,preCount)
    local ah=_G.C_AuctionHouse
    if not preList and (not ah or not ah.GetNumOwnedAuctions or not ah.GetOwnedAuctionInfo) then return false end
    local ahFrame=_G.AuctionHouseFrame
    local ahShown=ahFrame and ahFrame.IsShown and ahFrame:IsShown()
    if hasSecret(ahShown) then return false end
    local n=preCount
    if n==nil then n=ah and ah.GetNumOwnedAuctions and ah.GetNumOwnedAuctions() end
    if n==nil or hasSecret(n) then return false end
    n=tonumber(n)
    if not n or n<0 then return false end
    if not ahShown and n==0 then return false end
    if n==0 and not fromOwnedEvent then return false end
    local activeMap,soldPendingMap,byAuctionID={},{},{}
    local resolvedRows=0
    local soldPendingGold=0
    local soldPendingGoldByItem={}
    local h=H()
    local char,econ=Store.CurrentCharAndEcon()
    local cut=(h and type(h.GetDynamicAHCut)=="function" and posNum(h.GetDynamicAHCut(econ))) or 0.05
    if cut>=0.99 then cut=0.05 end
    for i=1,n do
        local info=preList and preList[i] or ah.GetOwnedAuctionInfo(i)
        if hasSecret(info) then return false end
        if safeTable(info) then
            if hasSecret(info.auctionID,info.status,info.quantity,info.itemID,info.itemLink,info.itemKey) then return false end
            local id=auctionItem(info)
            if id and id>0 then
                resolvedRows=resolvedRows+1
                local qty=tonumber(info.quantity) or 1
                local st=tonumber(info.status) or 0
                if qty>0 then
                    local payout=nil
                    if st==1 then
                        soldPendingMap[id]=(soldPendingMap[id] or 0)+qty
                        local buyoutAmt=(not hasSecret(info.buyoutAmount)) and posNum(info.buyoutAmount) or nil
                        local bidAmt=(not hasSecret(info.bidAmount)) and posNum(info.bidAmount) or nil
                        local unitAmt=(not hasSecret(info.unitPrice)) and posNum(info.unitPrice) or nil
                        local rawGross=buyoutAmt or bidAmt or ((unitAmt or 0)*qty)
                        if rawGross and rawGross>0 then
                            payout=math.floor(rawGross*(1-cut)+0.5)
                            soldPendingGold=soldPendingGold+payout
                            soldPendingGoldByItem[id]=(soldPendingGoldByItem[id] or 0)+payout
                        end
                    elseif st==0 or info.status==nil then
                        activeMap[id]=(activeMap[id] or 0)+qty
                    end
                    if info.auctionID~=nil then
                        local naid=tonumber(info.auctionID)
                        if naid and naid>0 then
                            byAuctionID[naid]={itemID=id,qty=qty,status=st,payout=(st==1 and payout and payout>0) and payout or nil}
                        end
                    end
                end
            end
        end
    end
    if n>0 and resolvedRows~=n then return false end
    if ns.Inventory and ns.Inventory.AcceptOwnedAuctionsSnapshot then
        local allowEmpty=(n==0 and (ws3.ownedQueriedInSession==true or ws3.canceledInSession==true))
        local hasNewMail=_G.HasNewMail and _G.HasNewMail()
        if hasSecret(hasNewMail) then hasNewMail=nil end
        local hadNewMail=(hasNewMail~=false or hasCollectableAHMail()) or nil
        local stamp=nowSec()
        local snap,snapChanged=ns.Inventory.AcceptOwnedAuctionsSnapshot(char,econ,activeMap,soldPendingMap,byAuctionID,stamp,{
            allowEmpty=allowEmpty,
            soldPendingGold=soldPendingGold,
            soldPendingGoldByItem=soldPendingGoldByItem,
            hadNewMail=hadNewMail,
        })
        if n==0 and not allowEmpty then return false end
        if snap and snap.updatedAt then
            ws3.ownedCapturedAtByChar=ws3.ownedCapturedAtByChar or {}
            ws3.ownedCapturedAtByChar[char]=snap.updatedAt
        end
        if snapChanged==true then
            if Store.UpdateTodayListedSnap then Store.UpdateTodayListedSnap(char) end
            dirtySnapshot()
        end
        return true
    end
    return false
end
handlers.OWNED_AUCTIONS_UPDATED=function()
    local ah=_G.C_AuctionHouse
    local rawList,rawCount=nil,nil
    if ah and ah.GetNumOwnedAuctions and ah.GetOwnedAuctionInfo then
        local rn=ah.GetNumOwnedAuctions()
        if not hasSecret(rn) and tonumber(rn) then
            rawCount=tonumber(rn)
            rawList={}
            for i=1,rawCount do
                rawList[i]=ah.GetOwnedAuctionInfo(i)
            end
        end
    end
    indexOwnedAuctionNames(rawList,rawCount)
    local char=Store.CurrentCharAndEcon()
    local function collectAssignedLotIDs()
        local assigned={}
        for _,lots in pairs(Store.Lots(char)) do
            if type(lots)=="table" then
                for _,lot in ipairs(lots) do
                    if type(lot)=="table" and lot.auctionID then
                        assigned[tonumber(lot.auctionID) or lot.auctionID]=true
                    end
                end
            end
        end
        return assigned
    end
    local function latestOwnedID(targetItem,usedIDs)
        if not rawCount then return nil end
        local bestUnassigned,bestAny=nil,nil
        for i=1,rawCount do
            local info=rawList[i]
            if safeTable(info) and not hasSecret(info.auctionID,info.status) and auctionItem(info)==targetItem then
                local st=tonumber(info.status) or 0
                local aid=tonumber(info.auctionID)
                if aid and aid>0 and st==0 then
                    if not (usedIDs and usedIDs[aid]) then
                        if not bestUnassigned or aid>bestUnassigned then bestUnassigned=aid end
                    end
                    if not bestAny or aid>bestAny then bestAny=aid end
                end
            end
        end
        return bestUnassigned or bestAny
    end
    local q=ws3.pendingPostQueue
    local curCount=rawCount
    if #q>0 then
        local usedIDs=collectAssignedLotIDs()
        local ownedItemCounts={}
        if curCount and curCount>0 then
            for i=1,curCount do
                local info=rawList[i]
                if safeTable(info) and not hasSecret(info.status) then
                    local st=tonumber(info.status) or 0
                    local iid=auctionItem(info)
                    if iid and iid>0 and st==0 then
                        ownedItemCounts[iid]=(ownedItemCounts[iid] or 0)+1
                    end
                end
            end
        end
        local maxConfirms=0
        if curCount then
            local minBase=nil
            for i=1,#q do
                local oc=tonumber(q[i].ownedCount)
                if oc and (not minBase or oc<minBase) then minBase=oc end
            end
            if minBase and curCount>minBase then
                maxConfirms=curCount-minBase
            end
        end
        local confirmed=0
        while confirmed<maxConfirms and #q>0 do
            local pick=nil
            for i=1,#q do
                local cand=q[i]
                if cand.ownedCount and curCount>cand.ownedCount and ownedItemCounts[cand.itemID] and ownedItemCounts[cand.itemID]>0 then
                    pick=cand; break
                end
            end
            if not pick then
                for i=1,#q do
                    local cand=q[i]
                    if cand.ownedCount and curCount>cand.ownedCount and not isPendingPostAwaitingConfirm(cand) then
                        pick=cand; break
                    end
                end
            end
            if not pick then break end
            local slots=(pick.isMultisell and math.max(1,tonumber(pick.qty) or 1)) or 1
            if ownedItemCounts[pick.itemID] then
                ownedItemCounts[pick.itemID]=math.max(0,ownedItemCounts[pick.itemID]-slots)
            end
            local aid=latestOwnedID(pick.itemID,usedIDs)
            if aid then usedIDs[aid]=true end
            confirmPost(false,aid,pick)
            confirmed=confirmed+slots
        end
        local i=1
        while i<=#q do
            local cand=q[i]
            if not isPendingPostAwaitingConfirm(cand) and (not cand.ownedCount or not curCount or curCount>cand.ownedCount) then
                local aid=latestOwnedID(cand.itemID,usedIDs)
                if aid then usedIDs[aid]=true end
                confirmPost(false,aid,cand)
            else
                i=i+1
            end
        end
    elseif ws3.lastConfirmedPost and not ws3.lastConfirmedPost.auctionID and not ws3.lastConfirmedPost.isMultisell and nowSec()-ws3.lastConfirmedPost.at<=30 then
        local usedIDs=collectAssignedLotIDs()
        local aid=latestOwnedID(ws3.lastConfirmedPost.itemID,usedIDs)
        if aid then bindPostAuctionID(ws3.lastConfirmedPost,aid) end
    end
    if ws3.captureOwnedAuctionsSnapshot(true,rawList,rawCount) then
        ws3.ownedUpdatedInSession=true
        ws3.ownedPrimeWanted=false
        ws3.ownedPrimeWaitingThrottle=false
    end
    Capture.SyncOwnedAuctions(rawList,rawCount)
end
handlers.AUCTION_CANCELED=function(id)
    ws3.noteCancelBurst()
    ws3.canceledInSession=true
    if ws3.ownedByID and id~=nil then ws3.ownedByID[id]=nil end
    local p=ws3.pendingCancels[id]; ws3.pendingCancels[id]=nil
    local appended=nil
    if p and nowSec()-p.at<=30 then appended=append("AH_CANCEL",p.itemID,p.qty,p.unitPrice or 0,-p.cost,"Auction House",{auctionID=p.auctionID or id,unitPrice=p.unitPrice,name=p.name,variant=p.variant}) end
    local invNotified=false
    if ns.Inventory then
        local char=Store.CurrentCharAndEcon()
        if appended and p and p.itemID and (tonumber(p.qty) or 0)>0 and ns.Inventory.RecordClosedCancelMail then
            ns.Inventory.RecordClosedCancelMail(char,p.itemID,p.qty)
        end
        if ns.Inventory.OnAuctionCanceled and id~=nil then
            invNotified=ns.Inventory.OnAuctionCanceled(char,id)
        end
        if not appended and not invNotified and ns.Inventory.NotifyOwnershipChange then
            ns.Inventory.NotifyOwnershipChange("auction_cancel")
        end
    end
end
handlers.CHAT_MSG_SYSTEM=function(msg)
    if type(msg)~="string" or msg=="" then return end
    local soldName
    if type(_G.ERR_AUCTION_SOLD_S)=="string" and _G.ERR_AUCTION_SOLD_S:find("%%s",1,true) then
        local pat="^".._G.ERR_AUCTION_SOLD_S:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])","%%%1"):gsub("%%%%s","(.+)").."$"
        soldName=msg:match(pat)
    end
    if not soldName then soldName=msg:match("^A buyer has been found for your auction of (.+)%.$") end
    if soldName and soldName~="" then
        local now=nowSec()
        if ws3.liveSoldNoticeTime[soldName]==nil then
            local count,oldestKey,oldestAt=0,nil,nil
            for k,at in pairs(ws3.liveSoldNoticeTime) do
                local ts=tonumber(at) or 0
                if now-ts>7200 then
                    ws3.liveSoldNoticeTime[k]=nil
                else
                    count=count+1
                    if oldestAt==nil or ts<oldestAt then oldestAt=ts; oldestKey=k end
                end
            end
            if count>=256 and oldestKey~=nil then ws3.liveSoldNoticeTime[oldestKey]=nil end
        end
        ws3.liveSoldNoticeTime[soldName]=now
        if ns.Inventory then
            ns.Inventory.version=(ns.Inventory.version or 1)+1
        end
        if Model and Model.Invalidate then Model.Invalidate() end
    end
end
handlers.CLOSE_INBOX_ITEM=function(index,subIndex)
    confirmSellerMail(); Capture.InspectAndRecordMail(index,subIndex)
    local h=H(); local pending=h and h.app and h.app.mailboxScanPending
    local mhActive=h and h.MailHelper and h.MailHelper.IsActive and h.MailHelper.IsActive()
    if h and h.app and h.app.QueueMailboxScan and not mhActive and not (pending and pending.actionPending) then h.app.QueueMailboxScan("take") end
end
handlers.MAIL_INBOX_UPDATE=function()
    -- Retrieval accounting can confirm here; unsolicited notifications never scan ownership.
    confirmSellerMail()
    ws3.lastMoney=money()
    local count,total
    if _G.GetInboxNumItems then count,total=_G.GetInboxNumItems() end
    if not hasSecret(count,total) and count~=nil then
        local cNum=tonumber(count) or 0
        local tNum=tonumber(total) or cNum
        if cNum==0 and tNum==0 then
            Capture._mailObservedEmpty=true
            Capture._pendingSeenEmptyReset=true
        elseif cNum>0 or tNum>0 then
            Capture._mailObservedEmpty=nil
        end
    end
    local h=H()
    if not (h and h.app and h.app.QueueMailboxScan) and Capture._standaloneMailAction then
        Capture._standaloneMailAction=nil; cacheMail()
    end
end
handlers.MAIL_SHOW=function()
    Capture.visitedMailboxThisSession=true
    Capture._mailObservedEmpty=nil
    ws3.lastMoney=money()
    local h=H()
    if not (h and h.app and h.app.QueueMailboxScan) then
        local snapshot=Capture.ScanMailboxSnapshot()
        if snapshot and ns.Inventory then
            local char=Store.CurrentCharAndEcon()
            local _,arrived=ns.Inventory.AcceptMailboxSnapshot(snapshot)
            local ahSettled={}
            ns.Inventory.ReceiveTransitMail(char,arrived,{
                fullScan=(snapshot.partial~=true and snapshot.paginated~=true),
                inboxPlayerMoney=(snapshot.paginated~=true) and snapshot.inboxPlayerMoney or nil,
                snapshotAt=nowSec(),
                ahSettledByID=ahSettled,
            })
            if next(ahSettled)~=nil and h and h.app and h.app.orderFlow and type(h.app.orderFlow.OnAHTransitSettled)=="function" then
                for sid,sq in pairs(ahSettled) do
                    h.app.orderFlow.OnAHTransitSettled(sid,sq)
                end
            end
            Capture.ReconcileCleanMailboxCommit(char,snapshot)
        end
    end
end
handlers.MAIL_SEND_INFO_UPDATE=function() snapshotCompose() end
local bankSlotScanPending=false
local function runBankSlotScan()
    bankSlotScanPending=false
    if not isBankOpen() then return end
    if ns.Inventory then
        ns.Inventory.ScanBank()
        ns.Inventory.ScanCurrentChar({ skipGear = true })
        if ns.Inventory.NotifyOwnershipChange then ns.Inventory.NotifyOwnershipChange("ownership") end
    end
    Capture._snapshotSignature=nil
    dirtySnapshot()
end
local function scheduleBankSlotScan()
    if not isBankOpen() then return end
    if _G.C_Timer and _G.C_Timer.After then
        if bankSlotScanPending then return end
        bankSlotScanPending=true
        _G.C_Timer.After(0.15,runBankSlotScan)
    else
        runBankSlotScan()
    end
end
local guildBankOpen=false
local guildBankScanGen=0
local guildBankSlotScanPending=false
local function runGuildBankSlotScan(gen)
    if gen~=nil and gen~=guildBankScanGen then return end
    guildBankSlotScanPending=false
    if not guildBankOpen then return end
    snapshotGuildBank()
end
local function scheduleGuildBankSlotScan()
    if not guildBankOpen then return end
    if _G.C_Timer and _G.C_Timer.After then
        if guildBankSlotScanPending then return end
        guildBankSlotScanPending=true
        local gen=guildBankScanGen
        _G.C_Timer.After(0.15,function() runGuildBankSlotScan(gen) end)
    else
        runGuildBankSlotScan(guildBankScanGen)
    end
end
handlers.BANKFRAME_OPENED=function()
    Capture._bankOpen=true
    bankSlotScanPending=false
    if ns.Inventory then ns.Inventory.ScanBank(); ns.Inventory.ScanCurrentChar({ skipGear = true }) end
    Capture._snapshotSignature=nil
    dirtySnapshot()
end
handlers.BANKFRAME_CLOSED=function()
    Capture._bankOpen=false
    bankSlotScanPending=false
    if ns.Inventory then
        ns.Inventory.ScanCurrentChar({ skipGear = true })
        if ns.Inventory.NotifyOwnershipChange then ns.Inventory.NotifyOwnershipChange("ownership") end
    end
    Capture._snapshotSignature=nil
    dirtySnapshot()
end
handlers.PLAYERBANKSLOTS_CHANGED=function()
    scheduleBankSlotScan()
end
handlers.PLAYERREAGENTBANKSLOTS_CHANGED=handlers.PLAYERBANKSLOTS_CHANGED
handlers.REAGENTBANK_PURCHASED=handlers.PLAYERBANKSLOTS_CHANGED
handlers.PLAYERBANKBAGSLOTS_CHANGED=handlers.PLAYERBANKSLOTS_CHANGED
handlers.GUILDBANKFRAME_OPENED=function()
    guildBankOpen=true
    guildBankScanGen=guildBankScanGen+1
    guildBankSlotScanPending=false
    snapshotGuildBank()
end
handlers.GUILDBANKBAGSLOTS_CHANGED=function() scheduleGuildBankSlotScan() end
handlers.GUILDBANK_UPDATE_MONEY=function() scheduleGuildBankSlotScan() end
handlers.GUILDBANKFRAME_CLOSED=function()
    guildBankOpen=false
    guildBankScanGen=guildBankScanGen+1
    guildBankSlotScanPending=false
    snapshotGuildBank({ preserveEmpty = true })
end
do
    local equipScanPending=false
    local function runEquipScan()
        equipScanPending=false
        if ns.Inventory and ns.Inventory.ScanCurrentChar then ns.Inventory.ScanCurrentChar() end
        Capture._snapshotSignature=nil
        dirtySnapshot()
    end
    handlers.PLAYER_EQUIPMENT_CHANGED=function()
        if _G.C_Timer and _G.C_Timer.After then
            if equipScanPending then return end
            equipScanPending=true
            _G.C_Timer.After(0.15,function()
                if not ready() then equipScanPending=false; return end
                safeCall("INVENTORY",runEquipScan)
            end)
        else
            runEquipScan()
        end
    end
end
handlers.GET_ITEM_INFO_RECEIVED=function(itemID)
    local id=not hasSecret(itemID) and tonumber(itemID) or nil
    if id and Capture._pendingItemIDs[id] then
        Capture._pendingItemIDs[id]=nil; Capture._snapshotSignature=nil
        dirtySnapshot()
    end
end
local merchantSession=0
local merchantSlots,merchantUpdateQueued={},false
local function primeMerchantItems()
    if not _G.GetMerchantNumItems then return end
    local count=_G.GetMerchantNumItems(); if hasSecret(count) then return end
    local ids={}
    for slot=1,tonumber(count) or 0 do
        local link=_G.GetMerchantItemLink and _G.GetMerchantItemLink(slot)
        local id=not hasSecret(link) and itemID(link)
        if not id then
            local api=_G.C_MerchantFrame; local fn=api and (api.GetItemInfo or api.GetMerchantItemInfo)
            local info=fn and fn(slot); if safeTable(info) and not hasSecret(info.itemID) then id=tonumber(info.itemID) end
        end
        if id and merchantSlots[slot]~=id then merchantSlots[slot]=id; ids[#ids+1]=id end
    end
    if ns.Tooltips and #ids>0 then local session=merchantSession; ns.Tooltips.PrimeItems(ids,function() return merchantSession==session end) end
end
handlers.MERCHANT_SHOW=function()
    merchantSession=merchantSession+1; merchantSlots={}; merchantUpdateQueued=false
    ws3.lastDurability=durabilitySnapshot() or ws3.lastDurability
    cacheBuybackItems(); Capture.lastFavor=currencyQuantity() or Capture.lastFavor
    primeMerchantItems()
end
handlers.UPDATE_INVENTORY_DURABILITY=function()
    ws3.lastDurability=durabilitySnapshot() or ws3.lastDurability
end
handlers.MERCHANT_UPDATE=function()
    if merchantUpdateQueued then return end
    merchantUpdateQueued=true; local session=merchantSession
    after(1,function() if session~=merchantSession then return end; merchantUpdateQueued=false; primeMerchantItems() end)
end
handlers.MERCHANT_CLOSED=function() ws3.pendingVendorSell=nil; merchantSession=merchantSession+1; merchantSlots={}; merchantUpdateQueued=false; if ns.Inventory then ns.Inventory.ScanCurrentChar({ skipGear = true }) end; dirtySnapshot() end
do
    local function itemSearchKeySig(itemKey)
        if safeTable(itemKey) then
            local iid=not hasSecret(itemKey.itemID) and tonumber(itemKey.itemID) or 0
            local ilvl=not hasSecret(itemKey.itemLevel) and tonumber(itemKey.itemLevel) or 0
            local isuf=not hasSecret(itemKey.itemSuffix) and tonumber(itemKey.itemSuffix) or 0
            local pet=not hasSecret(itemKey.battlePetSpeciesID) and tonumber(itemKey.battlePetSpeciesID) or 0
            if iid>0 or pet>0 then
                return iid..":"..ilvl..":"..isuf..":"..pet
            end
        elseif not hasSecret(itemKey) and itemKey~=nil then
            return tostring(itemKey)
        end
        return nil
    end
    local function isAutomatedSearchOwner()
        local h=H()
        if not h then return false end
        local ch=h.AHChannel
        if type(ch)=="table" and type(ch.GetOwner)=="function" then
            local okO,owner=pcall(ch.GetOwner)
            if okO and not hasSecret(owner) and owner~=nil then
                return owner=="market_scan" or owner=="ah_undercut"
            end
        end
        local ms=h.MarketScan
        if type(ms)=="table" then
            if type(ms.GetState)=="function" then
                local okS,st=pcall(ms.GetState)
                if okS and safeTable(st) and st.active==true then return true end
            end
            if type(ms.HasActiveBagScan)=="function" then
                local okB,activeBag=pcall(ms.HasActiveBagScan)
                if okB and not hasSecret(activeBag) and activeBag==true then return true end
            end
        end
        local ce=h.AHCancelEngine
        if type(ce)=="table" and type(ce.GetState)=="function" then
            local okC,cSt=pcall(ce.GetState)
            if okC and safeTable(cSt) and cSt.scanning==true then return true end
        end
        return false
    end
    local function scanItemSearchResults(itemKey,incremental)
        if itemKey==nil or hasSecret(itemKey) then return end
        ws3.lastSearchedItemKey=itemKey
        local sig=itemSearchKeySig(itemKey)
        if isAutomatedSearchOwner() then
            if not incremental and sig then ws3.itemSearchHighWater[sig]=0 end
            return
        end
        local ah=_G.C_AuctionHouse
        if not ah or not ah.GetNumItemSearchResults or not ah.GetItemSearchResultInfo then return end
        local count=ah.GetNumItemSearchResults(itemKey); if hasSecret(count) then return end
        local total=tonumber(count) or 0
        if total<=0 then
            if sig then ws3.itemSearchHighWater[sig]=0 end
            return
        end
        local startIdx=1
        if incremental and sig then
            local prev=ws3.itemSearchHighWater[sig] or 0
            if prev>0 and prev<=total then
                startIdx=prev+1
            end
        end
        local maxCap=ws3.auctionCacheMax or 4000
        local endIdx=total
        if (endIdx-startIdx+1)>maxCap then
            endIdx=startIdx+maxCap-1
        end
        for i=startIdx,endIdx do
            local info=ah.GetItemSearchResultInfo(itemKey,i)
            if safeTable(info) and not hasSecret(info.auctionID) and info.auctionID then
                Capture.CacheAuctionInfo(info,itemKey)
            end
        end
        if sig then ws3.itemSearchHighWater[sig]=endIdx end
    end
    handlers.ITEM_SEARCH_RESULTS_UPDATED=function(itemKey)
        scanItemSearchResults(itemKey,false)
    end
    handlers.ITEM_SEARCH_RESULTS_ADDED=function(itemKey)
        scanItemSearchResults(itemKey,true)
    end
end
handlers.MAIL_SEND_SUCCESS=function() ws3.stagedCompose=nil; completeSendMail() end
handlers.MAIL_SUCCESS=function()
    local p=ws3.pendingReturnMail; ws3.pendingReturnMail=nil
    if not p or nowSec()-(p.at or 0)>30 then return end
    local fromChar,econ=Store.CurrentCharAndEcon()
    local retCounts={}
    for _,sent in ipairs(p.items or {}) do
        local sid=tonumber(sent and sent.itemID)
        local sqty=tonumber(sent and sent.qty) or 0
        if sid and sid>0 and sqty>0 then
            retCounts[sid]=(retCounts[sid] or 0)+sqty
        end
    end
    if ns.Inventory then
        if (p.money or 0)>0 and ns.Inventory.DeductMailGold then
            ns.Inventory.DeductMailGold(fromChar,p.money)
        end
        if (p.money or 0)>0 and ns.Inventory.ReceiveTransitMoney then
            ns.Inventory.ReceiveTransitMoney(fromChar,p.money,p.toChar)
        end
        if next(retCounts)~=nil and ns.Inventory.ReceiveTransitMail then
            ns.Inventory.ReceiveTransitMail(fromChar,retCounts,{fromChar=p.toChar})
        end
        if ns.Inventory.RecordInTransitMail then
            ns.Inventory.RecordInTransitMail(p.toChar,p.items,p.money,p.at or nowSec(),fromChar,econ)
        end
    end
    local h=H()
    local app=h and h.app
    local isCurrentAppChar=(app and app.charKey==fromChar)
    if next(retCounts)~=nil then
        local invChar=db().inventory and db().inventory[fromChar]
        local invMail=invChar and invChar.mail
        local charMail=(isCurrentAppChar and app.char and app.char.mail) or nil
        local appMailItems=(isCurrentAppChar and app.mailboxItems) or nil
        for _,sent in ipairs(p.items or {}) do
            local sid=tonumber(sent and sent.itemID)
            local sqty=tonumber(sent and sent.qty) or 0
            if sid and sid>0 and sqty>0 then
                if invMail and invMail[sid] then
                    local nextInv=invMail[sid]-sqty
                    invMail[sid]=nextInv>0 and nextInv or nil
                end
                if appMailItems and appMailItems[sid] then
                    local nextAppID=appMailItems[sid]-sqty
                    appMailItems[sid]=nextAppID>0 and nextAppID or nil
                end
                if charMail then
                    local hName=(h and h.ItemName and h.ItemName(sid)) or nil
                    local infoName=(_G.GetItemInfo and _G.GetItemInfo(sid)) or nil
                    if hasSecret(infoName) or type(infoName)~="string" then infoName=nil end
                    local mailKey=(sent.name and charMail[sent.name] and sent.name)
                        or (hName and charMail[hName] and hName)
                        or (infoName and charMail[infoName] and infoName)
                        or sent.name or hName or infoName
                    if mailKey and charMail[mailKey] then
                        local nextMail=charMail[mailKey]-sqty
                        charMail[mailKey]=nextMail>0 and nextMail or nil
                    end
                end
            end
        end
        if isCurrentAppChar then
            app.ownershipRev=(app.ownershipRev or 0)+1
            app._cachedOwnedCounts=nil
            app._cachedOwnedCountsByID=nil
            if app.invalidateRecipeStats then app.invalidateRecipeStats("ownership") end
        end
    end
    Capture._snapshotSignature=nil
    if ready() and h and h.app and h.app.char then
        safeCall("SNAPSHOT",Capture.QueueWealthSnapshot,{force=true,sync=true})
    else
        dirtySnapshot()
    end
    if ns.UI and ns.UI.ScheduleRefresh then pcall(ns.UI.ScheduleRefresh) end
end
handlers.MAIL_FAILED=function() ws3.pendingSendMail=nil; ws3.pendingReturnMail=nil; ws3.stagedSendMoney=nil; ws3.stagedSendCOD=nil; ws3.stagedCompose=nil end
handlers.MAIL_CLOSED=function()
    ws3.pendingSendMail=nil; ws3.pendingReturnMail=nil; ws3.stagedSendMoney=nil; ws3.stagedSendCOD=nil; ws3.stagedCompose=nil; lastDeletedMailIndex=nil; Capture._standaloneMailAction=nil; Capture._deferredBagScan=nil
    local observedEmpty=(Capture._mailObservedEmpty==true)
    Capture._mailObservedEmpty=nil
    if ns.Inventory then
        local curChar=Store.CurrentCharAndEcon()
        if observedEmpty then
            local emptySnap={items={},visibleInbox=0,totalInbox=0,paginated=false,inboxPlayerMoney=0,inboxAHSellerMoney=0,ahSellerQty={},ahReturnMail={}}
            if ns.Inventory.AcceptMailboxSnapshot then
                ns.Inventory.AcceptMailboxSnapshot(emptySnap)
            end
            Capture.ReconcileCleanMailboxCommit(curChar,emptySnap)
        end
        ns.Inventory.ScanCurrentChar({ skipGear = true })
        if observedEmpty and ns.Inventory.ReceiveTransitMail then
            ns.Inventory.ReceiveTransitMail(curChar, {}, { fullScan = true, inboxPlayerMoney = 0, snapshotAt = nowSec() })
        end
        if ns.Inventory.NotifyOwnershipChange then ns.Inventory.NotifyOwnershipChange("ownership") end
    end
    dirtySnapshot()
end
handlers.TRADE_SHOW=function() stageTrade(true) end
handlers.TRADE_PLAYER_ITEM_CHANGED=function() if ws3.pendingTrade and not ws3.pendingTrade.closed and not ws3.pendingTrade.confirmed then stageTrade(false) end end
handlers.TRADE_TARGET_ITEM_CHANGED=function() if ws3.pendingTrade and not ws3.pendingTrade.closed and not ws3.pendingTrade.confirmed then stageTrade(false) end end
handlers.TRADE_MONEY_CHANGED=function() if ws3.pendingTrade and not ws3.pendingTrade.closed and not ws3.pendingTrade.confirmed then stageTrade(false) end end
handlers.TRADE_ACCEPT_UPDATE=function(player,target) ws3.acceptTradeUpdate(player,target) end
handlers.TRADE_CLOSED=function()
    if ws3.pendingTrade and (ws3.pendingTrade.confirmed or ws3.pendingTrade.accepted or ws3.pendingTrade.acceptSeen) then
        ws3.pendingTrade.closed=true; ws3.pendingTrade.closedAt=ws3.pendingTrade.closedAt or nowSec(); ws3.pendingTrade.at=nowSec(); completeTrade(false)
    else
        ws3.pendingTrade=nil
    end
    if ns.Inventory then ns.Inventory.ScanCurrentChar({ skipGear = true }) end
    dirtySnapshot()
end
handlers.UI_INFO_MESSAGE=function(errorType,message)
    local isComplete=(_G.LE_GAME_ERR_TRADE_COMPLETE~=nil and errorType==_G.LE_GAME_ERR_TRADE_COMPLETE)
        or (_G.ERR_TRADE_COMPLETE~=nil and message==_G.ERR_TRADE_COMPLETE)
        or (type(message)=="string" and message=="Trade complete.")
    local isCancelled=(_G.LE_GAME_ERR_TRADE_CANCELLED~=nil and errorType==_G.LE_GAME_ERR_TRADE_CANCELLED)
        or (_G.ERR_TRADE_CANCELLED~=nil and message==_G.ERR_TRADE_CANCELLED)
        or (type(message)=="string" and message=="Trade cancelled.")
    if isComplete then
        if ws3.pendingTrade then ws3.pendingTrade.accepted=true; ws3.pendingTrade.acceptSeen=true; ws3.pendingTrade.confirmed=true; ws3.pendingTrade.at=nowSec() end
        completeTrade(true)
    elseif isCancelled then
        ws3.pendingTrade=nil
    end
end
handlers.TRAINER_SHOW=cacheTrainerServices
handlers.TRAINER_UPDATE=cacheTrainerServices
handlers.TRAINER_CLOSED=function() ws3.trainerCache={} end
handlers.UI_ERROR_MESSAGE=function(errorType,message)
    local hasVBuy=ws3.pendingVendorBuyQueue and #ws3.pendingVendorBuyQueue>0
    if #ws3.pendingMoneyQueue==0 and not (ws3.pendingBid and ws3.pendingBid.isBuyout==false) and not hasVBuy then return end
    local msg=(type(message)=="string") and string.lower(message) or ""
    if msg=="" or msg:find("money",1,true) or msg:find("afford",1,true) or msg:find("bid",1,true)
        or msg:find("auction",1,true) or msg:find("guild",1,true) or msg:find("withdraw",1,true)
        or msg:find("deposit",1,true) or msg:find("train",1,true) or msg:find("skill",1,true)
        or msg:find("learn",1,true) or msg:find("gold",1,true) or msg:find("permission",1,true)
        or msg:find("rank",1,true) or msg:find("fund",1,true) or msg:find("purchase",1,true)
        or msg:find("buy",1,true) or msg:find("fail",1,true) or msg:find("cannot",1,true)
        or msg:find("can't",1,true) or msg:find("invalid",1,true) or msg:find("unavailable",1,true)
        or msg:find("inventory",1,true) or msg:find("bag",1,true) or msg:find("carry",1,true)
        or msg:find("merchant",1,true) or msg:find("sold",1,true) or msg:find("far",1,true)
        or msg:find("reputation",1,true) or msg:find("require",1,true) then
        clearPendingMoneyQueue()
        if ws3.pendingBid and ws3.pendingBid.isBuyout==false then ws3.pendingBid=nil end
        if hasVBuy and (msg=="" or msg:find("money",1,true) or msg:find("afford",1,true) or msg:find("gold",1,true)
            or msg:find("inventory",1,true) or msg:find("bag",1,true) or msg:find("carry",1,true)
            or msg:find("merchant",1,true) or msg:find("sold",1,true) or msg:find("far",1,true)
            or msg:find("reputation",1,true) or msg:find("require",1,true) or msg:find("buy",1,true) or msg:find("cannot",1,true) or msg:find("can't",1,true)) then
            ws3.pendingVendorBuyQueue={}
        end
    end
end
handlers.PLAYER_MONEY=function()
    local current=money()
    confirmSellerMail()
    if ws3.pendingTrade and (ws3.pendingTrade.confirmed or ws3.pendingTrade.closed) then completeTrade(false) end
    confirmIncomingMail()
    if ws3.pendingRepair then confirmRepair(current) end
    local b=ws3.pendingBuyback
    if b and nowSec()-b.at<=10 and b.before-current>=b.cost and itemCount(b.itemID)>b.beforeCount then
        ws3.pendingBuyback=nil
        local row=append("VENDOR_BUYBACK",b.itemID,b.qty,math.floor(b.cost/math.max(1,b.qty)+0.5),-b.cost,"Buyback",{})
        if row then
            ws3.lastMoney=current
            if ws3.lootSession then ws3.lootSession.suppressMoney=true end
        end
    end
    playerMoney(); dirtySnapshot(true)
end
function Capture.FlushDeferredBagScan()
    if not Capture._deferredBagScan then return false end
    Capture._deferredBagScan=nil
    if ns.Inventory then
        if isBankOpen() then ns.Inventory.ScanBank({ skipBasisReconcile = true }) end
        ns.Inventory.ScanCurrentChar({ skipGear = true, skipBasisReconcile = true })
        if ns.Inventory.ScheduleBasisReconcile then
            ns.Inventory.ScheduleBasisReconcile()
        end
    end
    dirtySnapshot(true)
    return true
end
handlers.BAG_UPDATE_DELAYED=function()
    if ws3.pendingTrade and (ws3.pendingTrade.confirmed or ws3.pendingTrade.closed) then completeTrade(false) end
    craftItems(); local scannedBagsInDestroy = destroyItems(); lootItems(); confirmBuyerInvoices(); confirmIncomingMail()
    if ws3.pendingBuyback and nowSec()-ws3.pendingBuyback.at<=10 and itemCount(ws3.pendingBuyback.itemID)>ws3.pendingBuyback.beforeCount then
        local b=ws3.pendingBuyback
        local curM=money()
        if b.before-curM>=b.cost then
            ws3.pendingBuyback=nil
            local row=append("VENDOR_BUYBACK",b.itemID,b.qty,math.floor(b.cost/math.max(1,b.qty)+0.5),-b.cost,"Buyback",{})
            if row then
                ws3.lastMoney=curM
                if ws3.lootSession then ws3.lootSession.suppressMoney=true end
            end
        end
    end
    local h=H()
    local mailBusy=(h and h.MailHelper and h.MailHelper.IsActive and h.MailHelper.IsActive())
        or (h and h.app and h.app.orderFlow and h.app.orderFlow.IsCollectAllActive and h.app.orderFlow.IsCollectAllActive())
    if mailBusy then
        Capture._deferredBagScan=true
        return
    end
    Capture._deferredBagScan=nil
    if ns.Inventory then
        if isBankOpen() then
            scheduleBankSlotScan()
            return
        end
        if not scannedBagsInDestroy then
            ns.Inventory.ScanCurrentChar({ skipGear = true })
        end
    end
    dirtySnapshot(true)
end
handlers.UNIT_SPELLCAST_SUCCEEDED=castSucceeded
handlers.CHAT_MSG_LOOT=chatMsgLoot
handlers.LOOT_READY=lootOpen
handlers.LOOT_OPENED=lootOpen
handlers.LOOT_SLOT_CLEARED=function() lootItems() end
handlers.LOOT_CLOSED=function()
    lootItems(); local s=ws3.lootSession
    if s then
        local unrecorded=money()-s.beforeMoney-s.coinRecorded
        if unrecorded>0 and not ws3.pendingPouch and not merchantOpen() and not ws3.questContext and not ws3.pendingTrade and not s.suppressMoney and not (_G.MailFrame and _G.MailFrame.IsShown and _G.MailFrame:IsShown()) then lootMoney(unrecorded) end
        s.closedAt=nowSec(); after(2,function() if ws3.lootSession==s then safeCall("LOOT",lootItems); ws3.lootSession=nil end end)
    end
    local p=ws3.pendingPouch; if p then p.expires=nowSec()+2; after(2,function() if ws3.pendingPouch==p then ws3.pendingPouch=nil end end) end
end
handlers.QUEST_TURNED_IN=questTurnedIn
handlers.CURRENCY_DISPLAY_UPDATE=currencyUpdate
handlers.UPDATE_FACTION=function() standing(false) end
handlers.PLAYER_REGEN_ENABLED=function()
    resumeWealthBackfillAfterCombat()
    if ns.Inventory and ns.Inventory.FlushDeferredBasisReconcile then
        ns.Inventory.FlushDeferredBasisReconcile()
    end
end
handlers.PLAYER_LOGOUT=function()
    local char,econ=Store.CurrentCharAndEcon(); Store.ReconcileGold(char,money(),"Logout Reconciliation")
    local h=H()
    if h and h.app and h.app.char then pcall(Capture.QueueWealthSnapshot,{sync=true}) end
    local d=db(); local charSnaps=d and type(d.snaps)=="table" and d.snaps[char]
    local snap=type(charSnaps)=="table" and charSnaps[Store.DayKey()] or {items=0,listed=0,econ=econ,goldOnly=true}
    snap.gold=money(); Store.SaveSnapshot(char,Store.DayKey(),snap)
    if Store.PrepareForLogout then Store.PrepareForLogout() end
end
local eventKinds={COMMODITY_PRICE_UPDATED="AH_BUY",COMMODITY_PURCHASE_SUCCEEDED="AH_BUY",COMMODITY_PURCHASE_FAILED="AH_BUY",AUCTION_HOUSE_PURCHASE_COMPLETED="AH_BUY",AUCTION_HOUSE_AUCTION_CREATED="AH_POST",OWNED_AUCTIONS_UPDATED="AH_POST",AUCTION_CANCELED="AH_CANCEL",CLOSE_INBOX_ITEM="MAIL",MAIL_INBOX_UPDATE="MAIL",MAIL_SHOW="MAIL",LOOT_READY="LOOT",LOOT_OPENED="LOOT",LOOT_CLOSED="LOOT",LOOT_SLOT_CLEARED="LOOT",QUEST_TURNED_IN="QUEST",CURRENCY_DISPLAY_UPDATE="FAVOR",UPDATE_FACTION="STANDING"}
function Capture.OnEvent(self,event,...)
    if hasSecret(...) then return end
    if event=="ADDON_LOADED" then
        local loaded=...
        if loaded==addonName then Store.Init() end
        return
    elseif event=="PLAYER_LOGIN" then
        Capture.SyncActiveWritQuests()
        if Capture.loggedIn then return end
        if not Store.initialized or Store.db ~= _G.MerchantMasterLedgerDB then Store.Init() end
        if Store.MigrateForeverSurnames then
            local h = H()
            Store.MigrateForeverSurnames(_G.MerchantMasterDB and _G.MerchantMasterDB.chars, h and h.app and h.app.charKey)
        end
        Capture.InstallHooks(); if not ready() then return end
        registerSnapshotBackfillListener()
        ws3.lastDurability=durabilitySnapshot()
        Capture.loggedIn = true
        local char=Store.CurrentCharAndEcon(); Store.InitRecon(char,money()); ws3.lastMoney=money(); Capture.lastFavor=currencyQuantity()
        if ns.Inventory then safeCall("INVENTORY",ns.Inventory.ScanCurrentChar) end
        safeCall("STANDING",standing,true)
        after(3,function()
            if not ready() then return end
            safeCall("RECONCILE",Capture.ReconcileNewlyRegisteredChar,char)
            safeCall("MAINTENANCE",function()
                pruneSeenMail(db().seenMail,nowSec())
                Store.PackOldDays(1); Capture.QueueWealthSnapshot()
            end)
        end)
        Capture.ScheduleWealthHistoryBackfill({ delay = 4.0 })
        return
    end
    if not ready() then return end
    Store.ProbeLog(event,"args="..select("#",...))
    local fn=handlers[event]
    if fn then safeCall(eventKinds[event] or event,fn,...) end
end
Capture.frame=_G.CreateFrame("Frame")
Capture.frame:SetScript("OnEvent",Capture.OnEvent)
Capture.frame:RegisterEvent("ADDON_LOADED"); Capture.frame:RegisterEvent("PLAYER_LOGIN")
for event in pairs(handlers) do
    -- Event availability differs between modern Forever and legacy clients.
    pcall(Capture.frame.RegisterEvent,Capture.frame,event)
end
registerSnapshotBackfillListener()




