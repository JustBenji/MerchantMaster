local addonName, host = ...
host.Analytics = host.Analytics or {}
local ns = host.Analytics
_G.MerchantMasterAnalytics = ns
local Inventory = { version=1 }
ns.Inventory = Inventory
local OWNED_AUCTION_TTL_SEC = 52 * 3600
local CANCELED_QTY_TTL_SEC = 3600
local CANCELED_CLOCK_SKEW_SEC = 120
local canonicalInventoryChars
local function db()
    local store = ns.Store
    if store and store.db then return store.db end
    local root = _G.MerchantMasterLedgerDB
    if type(root) ~= "table" then root = {}; _G.MerchantMasterLedgerDB = root end
    return root
end
local function safe(v)
    return not ((_G.issecrettable and type(v)=="table" and _G.issecrettable(v)) or (_G.issecretvalue and _G.issecretvalue(v)))
end
local function now()
    local value=_G.time and _G.time()
    if safe(value) and tonumber(value) then return tonumber(value) end
    return (os and os.time and os.time()) or 0
end
local function counts(t)
    local out = {}
    for id, qty in pairs(type(t) == "table" and t or {}) do
        id, qty = tonumber(id), tonumber(qty)
        if id and id > 0 and id == id and id ~= math.huge and qty and qty > 0 and qty == qty and qty ~= math.huge then out[id] = qty end
    end
    return out
end
local function equal(a,b)
    if a==b then return true end
    if type(a)~="table" or type(b)~="table" then return false end
    for k,v in pairs(a) do if not equal(v,b[k]) then return false end end
    for k in pairs(b) do if a[k]==nil then return false end end
    return true
end
local function equalSnapshotContent(a,b)
    if a==b then return true end
    if type(a)~="table" or type(b)~="table" then return false end
    local function eqOptMap(x,y)
        local xEmpty=(type(x)~="table" or next(x)==nil)
        local yEmpty=(type(y)~="table" or next(y)==nil)
        if xEmpty and yEmpty then return true end
        if xEmpty or yEmpty then return false end
        return equal(x,y)
    end
    return a.econ==b.econ
        and a.faction==b.faction
        and a.mailGold==b.mailGold
        and (a.mailPaginated==true)==(b.mailPaginated==true)
        and (tonumber(a.mailVisible) or 0)==(tonumber(b.mailVisible) or 0)
        and (tonumber(a.mailTotal) or 0)==(tonumber(b.mailTotal) or 0)
        and (tonumber(a.ahMailGold) or 0)==(tonumber(b.ahMailGold) or 0)
        and (tonumber(a.ahSellerUnresolvedGold) or 0)==(tonumber(b.ahSellerUnresolvedGold) or 0)
        and eqOptMap(a.ahSellerQty,b.ahSellerQty)
        and eqOptMap(a.ahSellerGoldByItem,b.ahSellerGoldByItem)
        and eqOptMap(a.ahSellerMailEntries,b.ahSellerMailEntries)
        and eqOptMap(a.ahReturnMail,b.ahReturnMail)
        and eqOptMap(a.ahExpiredMail,b.ahExpiredMail)
        and eqOptMap(a.ahCanceledMail,b.ahCanceledMail)
        and eqOptMap(a.closedCancelMailQty,b.closedCancelMailQty)
        and equal(a.bags,b.bags)
        and equal(a.bank,b.bank)
        and equal(a.mail,b.mail)
        and equal(a.gear,b.gear)
        and equal(a.boundBags,b.boundBags)
        and equal(a.boundBank,b.boundBank)
end
local function writable() local st=ns.Store; return not (st and st.readOnly) end
local function isOwnedAuctionValid(oa, ts)
    if type(oa) ~= "table" then return false end
    local upd = tonumber(oa.updatedAt) or 0
    if upd <= 0 then return false end
    local ref = tonumber(ts) or now()
    return (ref - upd) <= OWNED_AUCTION_TTL_SEC
end
local function isLotExpired(lot, ts)
    local postedAt = type(lot) == "table" and (tonumber(lot.postedAt) or 0) or 0
    if postedAt <= 0 then return false end
    local ref = tonumber(ts) or now()
    return (ref - postedAt) > OWNED_AUCTION_TTL_SEC
end
local function ensure(t, key)
    t[key] = type(t[key]) == "table" and t[key] or {}
    return t[key]
end
local function notifyOwnershipChange(reason)
    local h = host
    if not h then return end
    if h.StockBookModel and type(h.StockBookModel.Invalidate) == "function" then
        pcall(h.StockBookModel.Invalidate)
    end
    if h.StockPortfolioModel and type(h.StockPortfolioModel.Invalidate) == "function" then
        pcall(h.StockPortfolioModel.Invalidate)
    end
    local a = h.app
    if not a then return end
    local r = reason or "ownership"
    if a.stockBookProvider and type(a.stockBookProvider.Invalidate) == "function" then
        pcall(a.stockBookProvider.Invalidate, r)
    end
    if a.stockPortfolioProvider and type(a.stockPortfolioProvider.Invalidate) == "function" then
        pcall(a.stockPortfolioProvider.Invalidate, r)
    end
    if a.watchlistProvider and type(a.watchlistProvider.Invalidate) == "function" then
        pcall(a.watchlistProvider.Invalidate, r)
    end
    if a.armoryProvider and type(a.armoryProvider.OnWearContextChanged) == "function" then
        pcall(a.armoryProvider.OnWearContextChanged, "ownership")
    end
    if a._minimized and h.MinimizedBar and type(h.MinimizedBar.MarkDirty) == "function" then
        pcall(h.MinimizedBar.MarkDirty)
    end
    local p = a.panel
    local shown = p and ((p.IsVisible and p:IsVisible()) or (not p.IsVisible and p.IsShown and p:IsShown()))
    local effReason = (a.isAuctionCancelBusy and a.isAuctionCancelBusy()) and "auction_cancel" or r
    local wants = (a.activeTab == "stock_book" or a.activeTab == "stock_portfolio" or a.activeTab == "watchlist")
        and (type(a.tabAllowsRefresh) ~= "function" or a.tabAllowsRefresh(a.activeTab, effReason))
    if shown and not a._minimized and wants and type(a.scheduleRefresh) == "function" then
        pcall(a.scheduleRefresh, effReason)
    end
end
Inventory.NotifyOwnershipChange = notifyOwnershipChange
function Inventory.RecordInTransitMail(toChar, items, money, at, fromChar, econ)
    if not writable() or type(toChar) ~= "string" or toChar == "" then return nil end
    local root = db(); root.inTransitMail = type(root.inTransitMail) == "table" and root.inTransitMail or {}
    local packed = {}
    for _, item in pairs(type(items) == "table" and items or {}) do
        if type(item) == "table" then
            local id, qty = tonumber(item.itemID or item.id), tonumber(item.qty or item.count)
            if id and id > 0 and qty and qty > 0 then packed[id] = (packed[id] or 0) + qty end
        end
    end
    at = tonumber(at) or now()
    root.inventorySeq = (tonumber(root.inventorySeq) or 0) + 1
    local id = tostring(fromChar or "") .. ":" .. toChar .. ":" .. tostring(at) .. ":" .. tostring(root.inventorySeq)
    local entry = { id=id, fromChar=fromChar, toChar=toChar, econ=econ, sentAt=at, expiresAt=at+30*86400, items=packed, money=tonumber(money) or 0 }
    root.inTransitMail[#root.inTransitMail+1] = entry
    Inventory.version=Inventory.version+1
    notifyOwnershipChange("ownership")
    return entry
end
local function hasPositiveItems(tbl)
    if type(tbl) ~= "table" then return false end
    for _, qty in pairs(tbl) do
        if (tonumber(qty) or 0) > 0 then return true end
    end
    return false
end
function Inventory.ReceiveTransitMoney(toChar, amount, fromChar)
    if not writable() or type(toChar) ~= "string" or toChar == "" then return 0 end
    local remaining = tonumber(amount) or 0
    if remaining <= 0 then return 0 end
    local root = db()
    local list = root.inTransitMail
    if type(list) ~= "table" or #list == 0 then return 0 end
    local aliasMap
    if type(canonicalInventoryChars) == "function" then
        local raw = { [toChar] = true }
        for _, e in ipairs(list) do
            if e and e.toChar then raw[e.toChar] = true end
        end
        local _, resolved = canonicalInventoryChars(raw, toChar)
        aliasMap = resolved
    end
    local canonTarget = (aliasMap and aliasMap[toChar]) or toChar
    local function matchesRecipient(recChar)
        if not recChar then return false end
        if recChar == toChar or recChar == canonTarget then return true end
        if aliasMap and (aliasMap[recChar] == toChar or aliasMap[recChar] == canonTarget) then return true end
        return false
    end
    local ts = now()
    local cands = {}
    for idx, e in ipairs(list) do
        if type(e) == "table" and e.fromChar ~= "Auction House"
            and matchesRecipient(e.toChar)
            and (e.expiresAt == nil or (tonumber(e.expiresAt) or 0) > ts)
            and (tonumber(e.money) or 0) > 0 then
            cands[#cands + 1] = {
                idx = idx,
                entry = e,
                fromMatch = (fromChar ~= nil and e.fromChar == fromChar) and 1 or 0,
                sentAt = tonumber(e.sentAt) or 0,
            }
        end
    end
    if #cands == 0 then return 0 end
    table.sort(cands, function(a, b)
        if a.fromMatch ~= b.fromMatch then return a.fromMatch > b.fromMatch end
        if a.sentAt ~= b.sentAt then return a.sentAt < b.sentAt end
        return a.idx < b.idx
    end)
    local settled = 0
    local touched = {}
    for _, c in ipairs(cands) do
        if remaining <= 0 then break end
        local e = c.entry
        local avail = tonumber(e.money) or 0
        local take = math.min(remaining, avail)
        if take > 0 then
            e.money = avail - take
            remaining = remaining - take
            settled = settled + take
            touched[e] = true
        end
    end
    local removedCount = 0
    for i = #list, 1, -1 do
        local e = list[i]
        if touched[e] and (tonumber(e.money) or 0) <= 0 and not hasPositiveItems(e.items) then
            table.remove(list, i)
            removedCount = removedCount + 1
        end
    end
    if settled > 0 or removedCount > 0 then Inventory.version = Inventory.version + 1; notifyOwnershipChange("ownership") end
    return settled
end
function Inventory.ReceiveTransitMail(toChar, items, opts)
    if not writable() then return 0 end
    local root = db(); local list = type(root.inTransitMail) == "table" and root.inTransitMail or {}; local want = counts(items); local removed = 0; local expired = false; local changed = false
    local fullScan = type(opts) == "table" and opts.fullScan == true
    local snapAt = type(opts) == "table" and tonumber(opts.snapshotAt) or now()
    local aliasMap = type(opts) == "table" and opts.aliasMap or nil
    local filterFrom = type(opts) == "table" and opts.fromChar or nil
    local hasInboxMoney = type(opts) == "table" and opts.inboxPlayerMoney ~= nil
    local inboxMoney = hasInboxMoney and math.max(0, tonumber(opts.inboxPlayerMoney) or 0) or nil
    local ahSettledOut = (type(opts) == "table" and type(opts.ahSettledByID) == "table") and opts.ahSettledByID or nil
    if not aliasMap and type(canonicalInventoryChars) == "function" then
        local raw = { [toChar] = true }
        for _, e in ipairs(list) do
            if e and e.toChar then raw[e.toChar] = true end
        end
        local _, resolved = canonicalInventoryChars(raw, toChar)
        aliasMap = resolved
    end
    local canonTarget = (aliasMap and aliasMap[toChar]) or toChar
    local function matchesRecipient(recChar)
        if not recChar then return false end
        if recChar == toChar or recChar == canonTarget then return true end
        if aliasMap and (aliasMap[recChar] == toChar or aliasMap[recChar] == canonTarget) then return true end
        return false
    end
    local ts = now()
    local partialCands = {}
    for i = #list, 1, -1 do
        local e = list[i]
        if e.expiresAt ~= nil and (tonumber(e.expiresAt) or 0) <= ts then
            table.remove(list, i); expired = true
        elseif matchesRecipient(e.toChar) and (not filterFrom or e.fromChar == filterFrom) then
            local sentAt = tonumber(e.sentAt) or 0
            local isAH = (e.fromChar == "Auction House")
            if fullScan and hasInboxMoney and not isAH and sentAt <= snapAt then
                if hasPositiveItems(e.items) then
                    e.items = {}
                    changed = true
                else
                    e.items = {}
                end
                local em = tonumber(e.money) or 0
                if em > 0 and inboxMoney <= 0 then
                    e.money = 0
                    changed = true
                end
                if not hasPositiveItems(e.items) and (tonumber(e.money) or 0) <= 0 then
                    table.remove(list, i); removed = removed + 1
                end
            else
                local retireFull = fullScan and (
                    (not isAH and sentAt <= snapAt)
                    or (isAH and sentAt > 0 and (snapAt - sentAt) >= 3600)
                )
                if not items or retireFull then
                    table.remove(list, i); removed = removed + 1
                else
                    partialCands[#partialCands + 1] = { idx = i, entry = e, sentAt = sentAt, isAH = isAH }
                end
            end
        end
    end
    if #partialCands > 0 then
        table.sort(partialCands, function(a, b)
            if a.sentAt ~= b.sentAt then return a.sentAt < b.sentAt end
            return a.idx < b.idx
        end)
        local touchedEntries = {}
        for _, cand in ipairs(partialCands) do
            local e = cand.entry
            if type(e.items) == "table" then
                for id, qty in pairs(want) do
                    if qty > 0 then
                        local avail = tonumber(e.items[id]) or 0
                        local n = math.min(qty, avail)
                        if n > 0 then
                            local rem = avail - n
                            e.items[id] = rem > 0 and rem or nil
                            want[id] = qty - n
                            removed = removed + n
                            touchedEntries[e] = true
                            if cand.isAH and ahSettledOut then ahSettledOut[id] = (ahSettledOut[id] or 0) + n end
                        end
                    end
                end
            end
        end
        for i = #list, 1, -1 do
            local e = list[i]
            if touchedEntries[e] and not hasPositiveItems(e.items) and (tonumber(e.money) or 0) <= 0 then
                table.remove(list, i)
            end
        end
    end
    if fullScan and hasInboxMoney and inboxMoney > 0 then
        local survivors = {}
        local totalMoney = 0
        for idx, e in ipairs(list) do
            if type(e) == "table" and e.fromChar ~= "Auction House"
                and matchesRecipient(e.toChar)
                and (not filterFrom or e.fromChar == filterFrom)
                and (tonumber(e.sentAt) or 0) <= snapAt
                and (tonumber(e.money) or 0) > 0 then
                local em = tonumber(e.money) or 0
                totalMoney = totalMoney + em
                survivors[#survivors + 1] = { idx = idx, entry = e, sentAt = tonumber(e.sentAt) or 0 }
            end
        end
        local excess = totalMoney - inboxMoney
        if excess > 0 then
            table.sort(survivors, function(a, b)
                if a.sentAt ~= b.sentAt then return a.sentAt < b.sentAt end
                return a.idx < b.idx
            end)
            local trimmedEntries = {}
            for _, s in ipairs(survivors) do
                if excess <= 0 then break end
                local e = s.entry
                local em = tonumber(e.money) or 0
                local cut = math.min(excess, em)
                if cut > 0 then
                    e.money = em - cut
                    excess = excess - cut
                    changed = true
                    trimmedEntries[e] = true
                end
            end
            for i = #list, 1, -1 do
                local e = list[i]
                if trimmedEntries[e] and (tonumber(e.money) or 0) <= 0 and not hasPositiveItems(e.items) then
                    table.remove(list, i); removed = removed + 1
                end
            end
        end
    end
    if removed > 0 or expired or changed then Inventory.version = Inventory.version + 1; notifyOwnershipChange("ownership") end
    return removed
end
local function charEconomy(char)
    local store = ns.Store
    return store and store.DeriveEcon and store.DeriveEcon(char) or tostring(char):match("^[^-]+%-[^-]+") or ""
end
local function econSame(a, b)
    if a == b then return true end
    if type(a) == "string" and type(b) == "string" then return a:lower() == b:lower() end
    return false
end
local legacyCache = { invVer = -1, hostRev = -1, idsRef = nil, idsCount = -1, reverse = nil, byChar = {} }
local function legacySnapshot(char, econ)
    local hostDB = type(_G.MerchantMasterDB) == "table" and _G.MerchantMasterDB or {}
    local hostChars = type(hostDB.chars) == "table" and hostDB.chars or nil
    local c = hostChars and hostChars[char]
    if type(c) ~= "table" then return nil end
    local ids = type(hostDB.itemIDs) == "table" and hostDB.itemIDs or {}
    local idsCount = 0
    for _ in pairs(ids) do idsCount = idsCount + 1 end
    local hostRev = (host and host.app and host.app.ownershipRev) or 0
    if legacyCache.invVer ~= Inventory.version or legacyCache.hostRev ~= hostRev or legacyCache.idsRef ~= ids or legacyCache.idsCount ~= idsCount then
        legacyCache.invVer = Inventory.version
        legacyCache.hostRev = hostRev
        legacyCache.idsRef = ids
        legacyCache.idsCount = idsCount
        legacyCache.reverse = nil
        legacyCache.byChar = {}
    end
    local hit = legacyCache.byChar[char]
    if hit and hit._charRef == c and hit.econ == econ then
        return hit
    end
    local h = host
    local catalogByName = h and h.ITEM_IDS_BY_NAME or nil
    local reverse = legacyCache.reverse
    if not reverse then
        reverse = {}
        for name, id in pairs(type(catalogByName) == "table" and catalogByName or {}) do
            local nid = tonumber(id)
            if nid and nid > 0 then reverse[name] = nid end
        end
        for name, id in pairs(ids) do
            local nid = tonumber(id)
            if nid and nid > 0 then reverse[name] = nid end
        end
        legacyCache.reverse = reverse
    end
    local hasUnresolved = false
    local function mapped(src)
        local out = {}
        for name, value in pairs(type(src) == "table" and src or {}) do
            local id = tonumber(name) or reverse[name] or (type(name) == "string" and tonumber(name:match("^Item #(%d+)$")))
            if (not id or id <= 0) and type(name) == "string" and ns.Store and ns.Store.ResolveItemIDByName then
                local r = ns.Store.ResolveItemIDByName(char, name)
                if r and r > 0 then id = r end
            end
            local qty = tonumber(type(value) == "table" and (value.count or value.qty) or value)
            if qty and qty > 0 then
                if id and id > 0 then
                    out[id] = (out[id] or 0) + qty
                else
                    hasUnresolved = true
                end
            end
        end
        return out
    end
    local snap = { _charRef = c, updatedAt=0, econ=econ, faction=c.faction, bags=mapped(c.bags), bank=mapped(c.bank), mail=mapped(c.mail), gear=mapped(c.gear), boundBags=mapped(c.boundBags), boundBank=mapped(c.boundBank) }
    if not hasUnresolved then
        legacyCache.byChar[char] = snap
    end
    return snap
end
local function getContainerSlotsQuick(bag)
    local c = _G.C_Container
    local fn = (c and c.GetContainerNumSlots) or _G.GetContainerNumSlots
    if type(fn) ~= "function" then return 0 end
    local ok, n = pcall(fn, bag)
    if ok and safe(n) and tonumber(n) then return tonumber(n) end
    return 0
end
local function getBagContainerIDs()
    local numBags = tonumber(_G.NUM_BAG_SLOTS) or 4
    local list, seen = {}, {}
    for bag = 0, numBags do
        list[#list + 1] = bag
        seen[bag] = true
    end
    local totalEquipped = tonumber(_G.NUM_TOTAL_EQUIPPED_BAG_SLOTS) or 0
    local bagIdx = _G.Enum and _G.Enum.BagIndex
    local reagentBag = type(bagIdx) == "table" and tonumber(bagIdx.ReagentBag) or nil
    local bankBag1 = type(bagIdx) == "table" and tonumber(bagIdx.BankBag_1) or nil
    local hasCharTabs = type(bagIdx) == "table" and tonumber(bagIdx.CharacterBankTab_1) ~= nil
    if reagentBag and reagentBag > numBags and (bankBag1 == nil or reagentBag ~= bankBag1) and not seen[reagentBag] then
        if totalEquipped > numBags or hasCharTabs or getContainerSlotsQuick(reagentBag) > 0 then
            list[#list + 1] = reagentBag
            seen[reagentBag] = true
        end
    end
    return list, seen
end
local function getBankContainerIDs()
    local bagList, bagSet = getBagContainerIDs()
    local lastBag = bagList[#bagList] or (tonumber(_G.NUM_BAG_SLOTS) or 4)
    local rawBankBags = tonumber(_G.NUM_BANKBAGSLOTS)
    local numBankBags = rawBankBags or 7
    local list, seen, accountBankSet = {}, {}, {}
    local bagIdx = _G.Enum and _G.Enum.BagIndex
    if type(bagIdx) == "table" then
        for ai = 1, 5 do
            local aid = tonumber(bagIdx["AccountBankTab_" .. ai])
            if aid then accountBankSet[aid] = true end
        end
    end
    local function add(bag)
        if type(bag) == "number" and not seen[bag] and not bagSet[bag] and not accountBankSet[bag] then
            seen[bag] = true
            list[#list + 1] = bag
        end
    end
    local charTab1 = type(bagIdx) == "table" and tonumber(bagIdx.CharacterBankTab_1) or nil
    local hasCharTabs = charTab1 ~= nil and (
        (type(_G.C_Bank) == "table" and _G.C_Bank.FetchPurchasedBankTabIDs ~= nil)
        or getContainerSlotsQuick(charTab1) > 0
    )
    if hasCharTabs then
        if tonumber(bagIdx.Bank) then add(tonumber(bagIdx.Bank)) end
        for ti = 1, 9 do
            local tid = tonumber(bagIdx["CharacterBankTab_" .. ti])
            if tid then add(tid) end
        end
        return list
    end
    add(-1)
    if type(bagIdx) == "table" then add(tonumber(bagIdx.Bank)) end
    local reagentUnlocked = false
    if type(_G.IsReagentBankUnlocked) == "function" then
        local ok, unlocked = pcall(_G.IsReagentBankUnlocked)
        if ok and safe(unlocked) and unlocked == true then reagentUnlocked = true end
    end
    if reagentUnlocked then
        local reagentBankID = (type(bagIdx) == "table" and tonumber(bagIdx.Reagentbank)) or -3
        add(reagentBankID)
    end
    if numBankBags > 0 then
        local bankBag1 = type(bagIdx) == "table" and tonumber(bagIdx.BankBag_1) or nil
        local first = bankBag1 or (lastBag + 1)
        local last = first + numBankBags - 1
        for bag = first, last do add(bag) end
    end
    return list
end
Inventory.GetBagContainerIDs = getBagContainerIDs
Inventory.GetBankContainerIDs = getBankContainerIDs
local function scanContainerIndices(indices, wantBound, nameResolver)
    local out, boundOut, totalSlots, incomplete = {}, wantBound and {} or nil, 0, false
    local byName, boundByName = nameResolver and {} or nil, (nameResolver and wantBound) and {} or nil
    local c = _G.C_Container
    local api = wantBound and _G.C_Item or nil
    local itemLoc = (api and api.ItemLocation) or _G.ItemLocation
    local canBound = api and type(api.IsBound) == "function" and itemLoc and type(itemLoc.CreateFromBagAndSlot) == "function"
    local function checkBound(bag, slot, rawBound)
        if rawBound ~= nil and not safe(rawBound) then
            incomplete = true
            return false
        end
        local isBound = (rawBound == true)
        if not isBound and rawBound == nil and canBound then
            local ok, loc
            if itemLoc == _G.ItemLocation or (type(_G.ItemLocationMixin) == "table" and itemLoc == _G.ItemLocationMixin) then
                ok, loc = pcall(itemLoc.CreateFromBagAndSlot, itemLoc, bag, slot)
            else
                ok, loc = pcall(itemLoc.CreateFromBagAndSlot, bag, slot)
            end
            if not (ok and safe(loc)) then
                incomplete = true
            else
                local boundOk, bound = pcall(api.IsBound, loc)
                if not (boundOk and safe(bound)) then
                    incomplete = true
                elseif bound then
                    isBound = true
                end
            end
        end
        return isBound
    end
    for _, bag in ipairs(indices or {}) do
        local n = nil
        if c and c.GetContainerNumSlots then n = c.GetContainerNumSlots(bag) end
        if not safe(n) then return out, boundOut or {}, totalSlots, true, byName, boundByName end
        if n == nil and _G.GetContainerNumSlots then n = _G.GetContainerNumSlots(bag) end
        if not safe(n) then return out, boundOut or {}, totalSlots, true, byName, boundByName end
        n = tonumber(n) or 0
        totalSlots = totalSlots + n
        for slot = 1, n do
            local id, qty, link, isBound
            if c and c.GetContainerItemInfo then
                local info = c.GetContainerItemInfo(bag, slot)
                if info ~= nil then
                    if not safe(info) or type(info) ~= "table" or not safe(info.itemID) or not safe(info.stackCount) or not safe(info.hyperlink) then
                        incomplete = true
                    else
                        link = info.hyperlink
                        id = tonumber(info.itemID) or tonumber(type(link) == "string" and link:match("item:(%d+)"))
                        qty = tonumber(info.stackCount)
                        if wantBound and id and id > 0 then
                            isBound = checkBound(bag, slot, info.isBound)
                        end
                    end
                end
            elseif _G.GetContainerItemInfo then
                local icon, count, _, _, _, _, l, _, _, itemIDRet, bound = _G.GetContainerItemInfo(bag, slot)
                if not (safe(icon) and safe(count) and safe(l) and safe(itemIDRet)) or (wantBound and not safe(bound)) then
                    incomplete = true
                elseif icon ~= nil or count ~= nil or l ~= nil or itemIDRet ~= nil then
                    link = l
                    id = tonumber(type(l) == "string" and l:match("item:(%d+)")) or tonumber(itemIDRet)
                    qty = tonumber(count)
                    if wantBound and id and id > 0 then
                        isBound = checkBound(bag, slot, bound)
                    end
                end
            end
            if id and id > 0 then
                qty = qty or 1
                out[id] = (out[id] or 0) + qty
                if isBound and boundOut then
                    boundOut[id] = (boundOut[id] or 0) + qty
                end
                if byName then
                    local nm = (type(link) == "string" and link:match("%[(.-)%]")) or nameResolver(id)
                    if nm and nm ~= "" then
                        byName[nm] = (byName[nm] or 0) + qty
                        if isBound and boundByName then
                            boundByName[nm] = (boundByName[nm] or 0) + qty
                        end
                    end
                end
            end
        end
    end
    return out, boundOut or {}, totalSlots, incomplete, byName, boundByName
end
function Inventory.IsBankOpen()
    local cap = ns.Capture
    local h = host
    local pim = _G.C_PlayerInteractionManager
    local pimBankOpen = false
    if type(pim) == "table" and type(pim.IsInteractingNpcOfType) == "function" then
        local pit = _G.Enum and _G.Enum.PlayerInteractionType
        local bankerTypes = { (pit and pit.Banker) or 8 }
        if pit and pit.CharacterBanker then bankerTypes[#bankerTypes + 1] = pit.CharacterBanker end
        for _, bt in ipairs(bankerTypes) do
            local okP, resP = pcall(pim.IsInteractingNpcOfType, bt)
            if okP and safe(resP) and resP == true then pimBankOpen = true; break end
        end
    end
    local bf = _G.BankFrame
    local hasBankFrame = (bf ~= nil and type(bf.IsShown) == "function")
    local bankFrameShown = false
    local bankFrameSuppressed = false
    if hasBankFrame then
        local ok, shown = pcall(bf.IsShown, bf)
        if ok and safe(shown) and shown == true then bankFrameShown = true end
        if not bankFrameShown then
            if type(bf.IsEventRegistered) == "function" then
                local okReg, reg = pcall(bf.IsEventRegistered, bf, "BANKFRAME_OPENED")
                if okReg and safe(reg) and reg == false then bankFrameSuppressed = true end
            end
            if not bankFrameSuppressed and type(bf.GetParent) == "function" then
                local okPar, parent = pcall(bf.GetParent, bf)
                if okPar and parent and safe(parent) and parent ~= _G.UIParent and type(parent.IsShown) == "function" then
                    local okPS, pShown = pcall(parent.IsShown, parent)
                    if okPS and safe(pShown) and pShown == false then bankFrameSuppressed = true end
                end
            end
            if not bankFrameSuppressed and not pimBankOpen then return false end
        end
    end
    local flagged = (cap and cap._bankOpen == true) or (h and h.app and h.app.atBank == true) or bankFrameShown or pimBankOpen
    if not flagged then return false end
    local c = _G.C_Container
    local slotFn = (c and c.GetContainerNumSlots) or _G.GetContainerNumSlots
    if type(slotFn) == "function" then
        local slots = 0
        for _, bag in ipairs(getBankContainerIDs()) do
            local n = slotFn(bag)
            if safe(n) and tonumber(n) then slots = slots + tonumber(n) end
        end
        if slots <= 0 then return false end
    end
    return true
end
function Inventory.ScanBank(opts)
    if not writable() then return nil end
    local store=ns.Store; local char,econ
    if store and store.CurrentCharAndEcon then char,econ=store.CurrentCharAndEcon() end
    if not char then return nil end
    local bank, bound, totalSlots, incomplete = scanContainerIndices(getBankContainerIDs(), true)
    local root=db(); local inv=ensure(root,"inventory")
    local existing = inv[char]
    if incomplete then
        return existing
    end
    if totalSlots == 0 and not (opts and opts.allowEmpty) and existing and type(existing.bank) == "table" and next(existing.bank) ~= nil then
        return existing
    end
    local legacy = not existing and legacySnapshot(char, econ) or nil
    local snap = existing or {
        econ = econ,
        faction = legacy and legacy.faction or nil,
        bags = legacy and counts(legacy.bags) or {},
        mail = legacy and counts(legacy.mail) or {},
        gear = legacy and counts(legacy.gear) or {},
        boundBags = legacy and counts(legacy.boundBags) or {},
        boundBank = {},
    }
    local priorBank, priorBound = snap.bank, snap.boundBank
    snap.bank=bank; snap.boundBank=bound; snap.bankAt=now(); snap.updatedAt=now(); snap.econ=econ; inv[char]=snap
    if not existing or not equal(priorBank, bank) or not equal(priorBound, bound) then Inventory.version=Inventory.version+1; notifyOwnershipChange("ownership") end
    return snap
end
function Inventory.AcceptOwnedAuctionsSnapshot(char, econ, activeMap, soldPendingMap, byAuctionID, ts, opts)
    if not writable() or type(char) ~= "string" or char == "" then return nil, false end
    if activeMap == nil and soldPendingMap == nil and byAuctionID == nil then
        local root0 = db()
        return type(root0.ownedAuctions) == "table" and root0.ownedAuctions[char] or nil, false
    end
    local root = db()
    local ownedRoot = ensure(root, "ownedAuctions")
    local existing = type(ownedRoot[char]) == "table" and ownedRoot[char] or nil
    if econ ~= nil and (not safe(econ) or type(econ) ~= "string" or econ == "") then econ = nil end
    econ = econ or (existing and existing.econ) or charEconomy(char)
    local stamp = (safe(ts) and tonumber(ts)) or now()
    if not stamp or stamp <= 0 then stamp = now() end
    local cleanActive = counts(activeMap)
    local cleanSold = counts(soldPendingMap)
    local cleanByID = {}
    local byIDPayoutSum = 0
    local byIDPayoutByItem = {}
    if type(byAuctionID) == "table" and safe(byAuctionID) then
        for rawAid, entry in pairs(byAuctionID) do
            if safe(rawAid) and safe(entry) and type(entry) == "table" then
                local naid = tonumber(rawAid)
                local iid = safe(entry.itemID) and tonumber(entry.itemID) or nil
                local qty = safe(entry.qty) and tonumber(entry.qty) or nil
                local st = safe(entry.status) and tonumber(entry.status) or 0
                local pay = safe(entry.payout) and tonumber(entry.payout) or nil
                if pay and pay > 0 and pay == pay and pay ~= math.huge then
                    pay = math.floor(pay + 0.5)
                else
                    pay = nil
                end
                if naid and naid > 0 and iid and iid > 0 and qty and qty > 0 then
                    cleanByID[naid] = { itemID = iid, qty = qty, status = st, payout = (st == 1 and pay) or nil }
                    if st == 1 and pay then
                        byIDPayoutSum = byIDPayoutSum + pay
                        byIDPayoutByItem[iid] = (byIDPayoutByItem[iid] or 0) + pay
                    end
                end
            end
        end
    end
    local cleanSoldPendingGold = byIDPayoutSum
    if type(opts) == "table" and safe(opts.soldPendingGold) and tonumber(opts.soldPendingGold) ~= nil then
        local optGold = tonumber(opts.soldPendingGold)
        if optGold == optGold and optGold ~= math.huge and optGold ~= -math.huge then
            cleanSoldPendingGold = math.max(0, math.floor(optGold + 0.5))
        end
    end
    local cleanSoldGoldByItem = (type(opts) == "table" and type(opts.soldPendingGoldByItem) == "table")
        and counts(opts.soldPendingGoldByItem) or byIDPayoutByItem
    if next(cleanSold) == nil then
        cleanSoldPendingGold = 0
        cleanSoldGoldByItem = {}
    elseif cleanSoldPendingGold > 0 and next(cleanSoldGoldByItem) == nil then
        -- Proportional fallback when synthetic caller provides soldPendingGold without byAuctionID/soldPendingGoldByItem
        local totQ = 0
        for _, sq in pairs(cleanSold) do totQ = totQ + (tonumber(sq) or 0) end
        if totQ > 0 then
            for sid, sq in pairs(cleanSold) do
                local share = math.floor(cleanSoldPendingGold * (tonumber(sq) or 0) / totQ + 0.5)
                if share > 0 then cleanSoldGoldByItem[sid] = share end
            end
        end
    end
    if next(cleanSoldGoldByItem) == nil then cleanSoldGoldByItem = nil end
    local invForBase = type(root.inventory) == "table" and type(root.inventory[char]) == "table" and root.inventory[char] or nil
    local baselineByItem, baselineUnresolved = nil, 0
    if invForBase and (tonumber(invForBase.mailAt) or 0) > 0 and (tonumber(invForBase.mailAt) or 0) <= stamp then
        local rawBase = counts(invForBase.ahSellerGoldByItem)
        if next(rawBase) ~= nil then baselineByItem = rawBase end
        baselineUnresolved = math.max(0, math.floor(tonumber(invForBase.ahSellerUnresolvedGold) or 0))
        if baselineByItem == nil and baselineUnresolved == 0 and (tonumber(invForBase.ahMailGold) or 0) > 0 then
            baselineUnresolved = math.max(0, math.floor(tonumber(invForBase.ahMailGold) or 0))
        end
    end
    local cleanHadNewMail = (type(opts) == "table" and opts.hadNewMail == true) and true or nil
    local isEmptySnap = (next(cleanActive) == nil and next(cleanSold) == nil and next(cleanByID) == nil)
    local allowEmpty = (type(opts) == "table" and opts.allowEmpty == true)
    if isEmptySnap and not allowEmpty then
        return existing, false
    end
    local preservedCancelQty, preservedCancelAt, preservedCancelExp
    local prunedCancel = false
    if existing and isOwnedAuctionValid(existing, stamp) and type(existing.canceledQty) == "table" then
        local baseAt = tonumber(existing.updatedAt) or stamp
        local srcAt = type(existing.canceledAt) == "table" and existing.canceledAt or nil
        local srcExp = type(existing.canceledExp) == "table" and existing.canceledExp or nil
        for rawId, rawVal in pairs(existing.canceledQty) do
            local iid = tonumber(rawId)
            local qty, firstAt, expAt
            if type(rawVal) == "table" then
                qty = tonumber(rawVal.qty) or 0
                firstAt = tonumber(rawVal.at) or baseAt
                expAt = tonumber(rawVal.expiresAt) or (firstAt + CANCELED_QTY_TTL_SEC)
            else
                qty = tonumber(rawVal) or 0
                firstAt = (srcAt and tonumber(srcAt[iid] or srcAt[rawId])) or baseAt
                expAt = (srcExp and tonumber(srcExp[iid] or srcExp[rawId])) or (firstAt + CANCELED_QTY_TTL_SEC)
            end
            if iid and iid > 0 and qty > 0 and stamp <= expAt then
                preservedCancelQty = preservedCancelQty or {}
                preservedCancelAt = preservedCancelAt or {}
                preservedCancelExp = preservedCancelExp or {}
                preservedCancelQty[iid] = qty
                preservedCancelAt[iid] = firstAt
                preservedCancelExp[iid] = expAt
            else
                prunedCancel = true
            end
        end
    elseif existing and type(existing.canceledQty) == "table" and next(existing.canceledQty) ~= nil then
        prunedCancel = true
    end
    local hadPendingMeta = existing and (
        (type(existing.unkeyed) == "table" and next(existing.unkeyed) ~= nil)
        or (type(existing.canceledIDs) == "table" and next(existing.canceledIDs) ~= nil)
        or prunedCancel
    ) or false
    local changed = (not existing)
        or (tonumber(existing.updatedAt) or 0) <= 0
        or not isOwnedAuctionValid(existing, stamp)
        or existing.econ ~= econ
        or hadPendingMeta
        or (tonumber(existing.soldPendingGold) or 0) ~= cleanSoldPendingGold
        or (existing.hadNewMail == true) ~= (cleanHadNewMail == true)
        or not equal(existing.active, cleanActive)
        or not equal(existing.soldPending, cleanSold)
        or not equal(existing.byAuctionID, cleanByID)
    local snap = {
        updatedAt = stamp,
        econ = econ,
        active = cleanActive,
        soldPending = cleanSold,
        soldPendingGold = cleanSoldPendingGold,
        soldPendingGoldByItem = cleanSoldGoldByItem,
        baselineSellerGoldByItem = baselineByItem,
        baselineUnresolvedSellerGold = baselineUnresolved > 0 and baselineUnresolved or nil,
        hadNewMail = cleanHadNewMail,
        byAuctionID = cleanByID,
        canceledQty = preservedCancelQty,
        canceledAt = preservedCancelAt,
        canceledExp = preservedCancelExp,
    }
    ownedRoot[char] = snap
    if changed then
        Inventory.version = Inventory.version + 1
        notifyOwnershipChange("ownership")
    end
    return snap, changed
end
function Inventory.OnAuctionCanceled(char, auctionID)
    if not writable() or type(char) ~= "string" or char == "" or not safe(auctionID) then return false end
    local aid = tonumber(auctionID)
    if not aid or aid <= 0 then return false end
    local root = db()
    local oa = type(root.ownedAuctions) == "table" and root.ownedAuctions[char] or nil
    if type(oa) ~= "table" or (tonumber(oa.updatedAt) or 0) <= 0 then return false end
    local byID = type(oa.byAuctionID) == "table" and oa.byAuctionID or nil
    local entry = byID and (byID[aid] or byID[tostring(aid)]) or nil
    oa.canceledIDs = type(oa.canceledIDs) == "table" and oa.canceledIDs or {}
    local wasCanceled = (oa.canceledIDs[aid] == true)
    oa.canceledIDs[aid] = true
    if type(entry) ~= "table" then
        if not wasCanceled then
            Inventory.version = Inventory.version + 1
            notifyOwnershipChange("ownership")
            return true
        end
        return false
    end
    byID[aid] = nil
    byID[tostring(aid)] = nil
    local iid = tonumber(entry.itemID) or 0
    local qty = tonumber(entry.qty) or 0
    local st = tonumber(entry.status) or 0
    if iid > 0 and qty > 0 then
        local map = (st == 1) and oa.soldPending or oa.active
        if type(map) == "table" and map[iid] then
            local cur = tonumber(map[iid]) or 0
            local take = math.min(cur, qty)
            local rem = cur - take
            map[iid] = rem > 0 and rem or nil
            if st == 1 then
                local pay = tonumber(entry.payout) or 0
                if pay > 0 and (tonumber(oa.soldPendingGold) or 0) > 0 then
                    oa.soldPendingGold = math.max(0, (tonumber(oa.soldPendingGold) or 0) - pay)
                end
                if pay > 0 and type(oa.soldPendingGoldByItem) == "table" and (tonumber(oa.soldPendingGoldByItem[iid]) or 0) > 0 then
                    local nxtItemG = math.max(0, (tonumber(oa.soldPendingGoldByItem[iid]) or 0) - pay)
                    oa.soldPendingGoldByItem[iid] = nxtItemG > 0 and nxtItemG or nil
                    if next(oa.soldPendingGoldByItem) == nil then oa.soldPendingGoldByItem = nil end
                end
                if type(oa.soldPending) ~= "table" or next(oa.soldPending) == nil then
                    oa.soldPendingGold = 0
                    oa.soldPendingGoldByItem = nil
                end
            end
            if st ~= 1 and take > 0 then
                local cancelTs = now()
                local updTs = tonumber(oa.updatedAt) or 0
                if updTs > cancelTs then cancelTs = updTs end
                oa.canceledQty = type(oa.canceledQty) == "table" and oa.canceledQty or {}
                oa.canceledAt = type(oa.canceledAt) == "table" and oa.canceledAt or {}
                oa.canceledExp = type(oa.canceledExp) == "table" and oa.canceledExp or {}
                local prevQty = type(oa.canceledQty[iid]) == "table" and (tonumber(oa.canceledQty[iid].qty) or 0) or (tonumber(oa.canceledQty[iid]) or 0)
                local prevAt = type(oa.canceledQty[iid]) == "table" and tonumber(oa.canceledQty[iid].at) or tonumber(oa.canceledAt[iid])
                local prevExp = type(oa.canceledQty[iid]) == "table" and tonumber(oa.canceledQty[iid].expiresAt) or tonumber(oa.canceledExp[iid])
                if prevQty > 0 and prevExp and cancelTs > prevExp then
                    prevQty = 0
                    prevAt = nil
                    prevExp = nil
                end
                oa.canceledQty[iid] = prevQty + take
                oa.canceledAt[iid] = (prevQty > 0 and prevAt) and math.min(prevAt, cancelTs) or cancelTs
                oa.canceledExp[iid] = math.max(prevExp or 0, cancelTs + CANCELED_QTY_TTL_SEC)
            end
        end
    end
    Inventory.version = Inventory.version + 1
    notifyOwnershipChange("ownership")
    return true
end
function Inventory.OnAuctionSettled(char, itemID, qty, kind, settledAt)
    if not writable() or type(char) ~= "string" or char == "" then return false, false end
    if not safe(itemID) or not safe(qty) or not safe(kind) or not safe(settledAt) then return false, false end
    local iid = tonumber(itemID)
    local q = tonumber(qty)
    if not iid or iid <= 0 or not q or q <= 0 then return false, false end
    local k = type(kind) == "string" and kind or ""
    if k ~= "AH_SELL" and k ~= "AH_EXPIRE" and k ~= "AH_CANCEL" then return false, false end
    local root = db()
    local oa = type(root.ownedAuctions) == "table" and root.ownedAuctions[char] or nil
    if type(oa) ~= "table" then return false, false end
    local snapAt = tonumber(oa.updatedAt) or 0
    if snapAt <= 0 then return false, false end
    local sat = nil
    if settledAt ~= nil then
        sat = tonumber(settledAt)
        if not sat then return false, false end
    end
    local rem = q
    local changed = false
    local handled = false
    if k == "AH_CANCEL" and type(oa.canceledQty) == "table" and oa.canceledQty[iid] ~= nil then
        local rawVal = oa.canceledQty[iid]
        local already, firstAt, expAt
        if type(rawVal) == "table" then
            already = tonumber(rawVal.qty) or 0
            firstAt = tonumber(rawVal.at) or snapAt
            expAt = tonumber(rawVal.expiresAt) or (firstAt + CANCELED_QTY_TTL_SEC)
        else
            already = tonumber(rawVal) or 0
            firstAt = (type(oa.canceledAt) == "table" and tonumber(oa.canceledAt[iid])) or snapAt
            expAt = (type(oa.canceledExp) == "table" and tonumber(oa.canceledExp[iid])) or (firstAt + CANCELED_QTY_TTL_SEC)
        end
        local refTs = sat or now()
        if already <= 0 or refTs > expAt then
            oa.canceledQty[iid] = nil
            if type(oa.canceledAt) == "table" then oa.canceledAt[iid] = nil end
            if type(oa.canceledExp) == "table" then oa.canceledExp[iid] = nil end
        elseif sat == nil or sat >= snapAt or sat >= (firstAt - CANCELED_CLOCK_SKEW_SEC) then
            local absorb = math.min(rem, already)
            local nxtCancel = already - absorb
            if nxtCancel > 0 then
                oa.canceledQty[iid] = nxtCancel
                oa.canceledAt = type(oa.canceledAt) == "table" and oa.canceledAt or {}
                oa.canceledExp = type(oa.canceledExp) == "table" and oa.canceledExp or {}
                oa.canceledAt[iid] = firstAt
                oa.canceledExp[iid] = expAt
            else
                oa.canceledQty[iid] = nil
                if type(oa.canceledAt) == "table" then oa.canceledAt[iid] = nil end
                if type(oa.canceledExp) == "table" then oa.canceledExp[iid] = nil end
            end
            rem = rem - absorb
            handled = true
        end
    end
    if sat ~= nil and sat < snapAt then
        return false, handled
    end
    if k == "AH_SELL" then
        if type(oa.soldPending) == "table" and (tonumber(oa.soldPending[iid]) or 0) > 0 then
            local cur = tonumber(oa.soldPending[iid]) or 0
            local take = math.min(rem, cur)
            local nxt = cur - take
            local totalSoldBefore = 0
            for _, sq in pairs(oa.soldPending) do totalSoldBefore = totalSoldBefore + (tonumber(sq) or 0) end
            local leftForGold = take
            local goldDeducted = 0
            if type(oa.byAuctionID) == "table" and leftForGold > 0 then
                local matchAids = {}
                for rawAid, entry in pairs(oa.byAuctionID) do
                    if type(entry) == "table" and tonumber(entry.status) == 1 and tonumber(entry.itemID) == iid and (tonumber(entry.qty) or 0) > 0 then
                        matchAids[#matchAids + 1] = rawAid
                    end
                end
                table.sort(matchAids, function(a, b) return (tonumber(a) or 0) < (tonumber(b) or 0) end)
                for _, rawAid in ipairs(matchAids) do
                    if leftForGold <= 0 then break end
                    local entry = oa.byAuctionID[rawAid]
                    local eq = tonumber(entry.qty) or 0
                    local ep = tonumber(entry.payout) or 0
                    if eq > 0 then
                        if eq <= leftForGold then
                            if ep > 0 then goldDeducted = goldDeducted + ep end
                            oa.byAuctionID[rawAid] = nil
                            leftForGold = leftForGold - eq
                        else
                            if ep > 0 then
                                local part = math.floor(ep * leftForGold / eq + 0.5)
                                goldDeducted = goldDeducted + part
                                entry.payout = math.max(0, ep - part)
                            end
                            entry.qty = eq - leftForGold
                            leftForGold = 0
                        end
                    end
                end
            end
            local curGold = tonumber(oa.soldPendingGold) or 0
            local totalDeduct = goldDeducted
            if curGold > 0 then
                local remGold = math.max(0, curGold - goldDeducted)
                if leftForGold > 0 and remGold > 0 then
                    local curItemG = type(oa.soldPendingGoldByItem) == "table" and (tonumber(oa.soldPendingGoldByItem[iid]) or 0) or 0
                    local prop = 0
                    if curItemG > goldDeducted and cur > (take - leftForGold) then
                        local itemRemG = math.max(0, curItemG - goldDeducted)
                        local itemRemQ = math.max(leftForGold, cur - (take - leftForGold))
                        prop = math.floor(itemRemG * leftForGold / itemRemQ + 0.5)
                    else
                        local denom = math.max(leftForGold, totalSoldBefore - (take - leftForGold))
                        if denom > 0 then
                            prop = math.floor(remGold * leftForGold / denom + 0.5)
                        end
                    end
                    prop = math.min(remGold, math.max(0, prop))
                    remGold = math.max(0, remGold - prop)
                    totalDeduct = totalDeduct + prop
                end
                oa.soldPendingGold = remGold
            end
            if type(oa.soldPendingGoldByItem) == "table" and oa.soldPendingGoldByItem[iid] ~= nil then
                if nxt <= 0 then
                    oa.soldPendingGoldByItem[iid] = nil
                elseif totalDeduct > 0 then
                    local nxtIG = math.max(0, (tonumber(oa.soldPendingGoldByItem[iid]) or 0) - totalDeduct)
                    oa.soldPendingGoldByItem[iid] = nxtIG > 0 and nxtIG or nil
                end
                if next(oa.soldPendingGoldByItem) == nil then oa.soldPendingGoldByItem = nil end
            end
            oa.soldPending[iid] = nxt > 0 and nxt or nil
            if next(oa.soldPending) == nil then
                oa.soldPendingGold = 0
                oa.soldPendingGoldByItem = nil
            end
            rem = rem - take
            changed = true
            handled = true
        end
        if rem > 0 and type(oa.active) == "table" and (tonumber(oa.active[iid]) or 0) > 0 then
            local cur = tonumber(oa.active[iid]) or 0
            local take = math.min(rem, cur)
            local nxt = cur - take
            oa.active[iid] = nxt > 0 and nxt or nil
            if type(oa.unkeyed) == "table" and (tonumber(oa.unkeyed[iid]) or 0) > nxt then
                oa.unkeyed[iid] = nxt > 0 and nxt or nil
            end
            rem = rem - take
            changed = true
            handled = true
        end
    else
        if rem > 0 and type(oa.active) == "table" and (tonumber(oa.active[iid]) or 0) > 0 then
            local cur = tonumber(oa.active[iid]) or 0
            local take = math.min(rem, cur)
            local nxt = cur - take
            oa.active[iid] = nxt > 0 and nxt or nil
            if type(oa.unkeyed) == "table" and (tonumber(oa.unkeyed[iid]) or 0) > nxt then
                oa.unkeyed[iid] = nxt > 0 and nxt or nil
            end
            rem = rem - take
            changed = true
            handled = true
        end
    end
    if changed then
        Inventory.version = Inventory.version + 1
        notifyOwnershipChange("ownership")
    end
    return changed, handled
end
function Inventory.OnAuctionPosted(char, itemID, qty, auctionID, ts, opts)
    if not writable() or type(char) ~= "string" or char == "" then return false end
    if not safe(itemID) or not safe(qty) or not safe(auctionID) then return false end
    local iid = tonumber(itemID)
    local q = tonumber(qty)
    if not iid or iid <= 0 or not q or q <= 0 then return false end
    local root = db()
    local oa = type(root.ownedAuctions) == "table" and root.ownedAuctions[char] or nil
    if type(oa) ~= "table" or (tonumber(oa.updatedAt) or 0) <= 0 then return false end
    oa.active = type(oa.active) == "table" and oa.active or {}
    oa.byAuctionID = type(oa.byAuctionID) == "table" and oa.byAuctionID or {}
    local aid = tonumber(auctionID)
    if aid and aid > 0 then
        if oa.byAuctionID[aid] ~= nil then return false end
        oa.byAuctionID[aid] = { itemID = iid, qty = q, status = 0 }
        if type(oa.canceledIDs) == "table" then oa.canceledIDs[aid] = nil end
        local addActive = q
        if type(opts) == "table" and opts.bindExisting == true and type(oa.unkeyed) == "table" and (tonumber(oa.unkeyed[iid]) or 0) > 0 then
            local take = math.min(q, tonumber(oa.unkeyed[iid]) or 0)
            local rem = (tonumber(oa.unkeyed[iid]) or 0) - take
            oa.unkeyed[iid] = rem > 0 and rem or nil
            addActive = q - take
        end
        if addActive > 0 then
            oa.active[iid] = (tonumber(oa.active[iid]) or 0) + addActive
        end
    else
        oa.active[iid] = (tonumber(oa.active[iid]) or 0) + q
        oa.unkeyed = type(oa.unkeyed) == "table" and oa.unkeyed or {}
        oa.unkeyed[iid] = (tonumber(oa.unkeyed[iid]) or 0) + q
    end
    Inventory.version = Inventory.version + 1
    notifyOwnershipChange("ownership")
    return true
end
function Inventory.AcceptMailboxSnapshot(snapshot)
    local store=ns.Store; local char,econ
    if store and store.CurrentCharAndEcon then char,econ=store.CurrentCharAndEcon() end
    if not writable() or not char or not snapshot or not snapshot.items then return end
    local root=db(); local inv=ensure(root,"inventory")
    local existing=inv[char]
    local legacy=not existing and legacySnapshot(char, econ) or nil
    local snap=existing or {
        econ=econ,
        faction=legacy and legacy.faction or nil,
        bags=legacy and counts(legacy.bags) or {},
        bank=legacy and counts(legacy.bank) or {},
        gear=legacy and counts(legacy.gear) or {},
        boundBags=legacy and counts(legacy.boundBags) or {},
        boundBank=legacy and counts(legacy.boundBank) or {},
    }
    local arrived={}
    for id,qty in pairs(snapshot.items) do local n=qty-((snap.mail and snap.mail[id]) or 0); if n>0 then arrived[id]=n end end
    local stamp=now()
    local nextMailGold = snap.mailGold
    local isPaginated = (snapshot.paginated == true or snapshot.mailPaginated == true)
    if not isPaginated then
        nextMailGold = math.max(0, tonumber(snapshot.inboxPlayerMoney) or 0)
    end
    local nextMail=counts(snapshot.items)
    local nextPaginated = isPaginated and true or nil
    local rawVis = snapshot.visibleInbox ~= nil and snapshot.visibleInbox or snapshot.mailVisible
    local rawTot = snapshot.totalInbox ~= nil and snapshot.totalInbox or snapshot.mailTotal
    local nextVisible = rawVis ~= nil and math.max(0, math.floor(tonumber(rawVis) or 0)) or snap.mailVisible
    local nextTotal = rawTot ~= nil and math.max(0, math.floor(tonumber(rawTot) or 0)) or snap.mailTotal
    local rawAHGold = snapshot.inboxAHSellerMoney ~= nil and snapshot.inboxAHSellerMoney or snapshot.ahMailGold
    local nextAHMailGold = (rawAHGold ~= nil) and math.max(0, math.floor(tonumber(rawAHGold) or 0)) or 0
    local rawAHSeller = counts(snapshot.ahSellerQty)
    local nextAHSellerQty = (next(rawAHSeller) ~= nil) and rawAHSeller or nil
    local rawAHSellerGoldByItem = counts(snapshot.ahSellerGoldByItem)
    local nextAHSellerGoldByItem = (next(rawAHSellerGoldByItem) ~= nil) and rawAHSellerGoldByItem or nil
    local nextAHSellerUnresolvedGold = math.max(0, math.floor(tonumber(snapshot.ahSellerUnresolvedGold) or 0))
    local nextAHSellerEntries = nil
    if type(snapshot.ahSellerMailEntries) == "table" then
        for _, ent in ipairs(snapshot.ahSellerMailEntries) do
            if type(ent) == "table" and (tonumber(ent.money) or 0) > 0 then
                nextAHSellerEntries = nextAHSellerEntries or {}
                nextAHSellerEntries[#nextAHSellerEntries + 1] = {
                    itemID = tonumber(ent.itemID) or 0,
                    money = math.floor((tonumber(ent.money) or 0) + 0.5),
                    arrivedAt = tonumber(ent.arrivedAt) or stamp,
                }
            end
        end
    end
    local rawAHReturn = counts(snapshot.ahReturnMail)
    local nextAHReturnMail = (next(rawAHReturn) ~= nil) and rawAHReturn or nil
    local rawAHExpired = counts(snapshot.ahExpiredMail)
    local nextAHExpiredMail = (next(rawAHExpired) ~= nil) and rawAHExpired or nil
    local rawAHCanceled = counts(snapshot.ahCanceledMail)
    local nextAHCanceledMail = (next(rawAHCanceled) ~= nil) and rawAHCanceled or nil
    local nextClosedCancel = nil
    if type(snap.closedCancelMailQty) == "table" then
        for cid, cq in pairs(snap.closedCancelMailQty) do
            local ncid, ncq = tonumber(cid), tonumber(cq) or 0
            if ncid and ncid > 0 and ncq > 0 then
                if not isPaginated then
                    local visCan = (nextAHCanceledMail and tonumber(nextAHCanceledMail[ncid])) or 0
                    ncq = math.min(ncq, visCan)
                end
                if ncq > 0 then
                    nextClosedCancel = nextClosedCancel or {}
                    nextClosedCancel[ncid] = ncq
                end
            end
        end
    end
    local function optMapDiff(prevM, nextM)
        local pEmpty = (type(prevM) ~= "table" or next(prevM) == nil)
        local nEmpty = (type(nextM) ~= "table" or next(nextM) == nil)
        if pEmpty and nEmpty then return false end
        if pEmpty ~= nEmpty then return true end
        return not equal(prevM, nextM)
    end
    local oaChar = type(root.ownedAuctions) == "table" and root.ownedAuctions[char] or nil
    local oaAt = type(oaChar) == "table" and (tonumber(oaChar.updatedAt) or 0) or 0
    local prevMailAt = tonumber(snap.mailAt) or 0
    local crossedOwnedCutoff = (oaAt > 0 and prevMailAt < oaAt and stamp >= oaAt)
    local changed=not existing
        or crossedOwnedCutoff
        or not equal(snap.mail,nextMail)
        or snap.econ~=econ
        or snap.mailGold~=nextMailGold
        or (snap.mailPaginated==true)~=(nextPaginated==true)
        or (tonumber(snap.mailVisible) or 0)~=(tonumber(nextVisible) or 0)
        or (tonumber(snap.mailTotal) or 0)~=(tonumber(nextTotal) or 0)
        or (tonumber(snap.ahMailGold) or 0)~=nextAHMailGold
        or (tonumber(snap.ahSellerUnresolvedGold) or 0)~=nextAHSellerUnresolvedGold
        or optMapDiff(snap.ahSellerQty, nextAHSellerQty)
        or optMapDiff(snap.ahSellerGoldByItem, nextAHSellerGoldByItem)
        or optMapDiff(snap.ahSellerMailEntries, nextAHSellerEntries)
        or optMapDiff(snap.ahReturnMail, nextAHReturnMail)
        or optMapDiff(snap.ahExpiredMail, nextAHExpiredMail)
        or optMapDiff(snap.ahCanceledMail, nextAHCanceledMail)
        or optMapDiff(snap.closedCancelMailQty, nextClosedCancel)
    snap.mail=nextMail; snap.mailAt=stamp; snap.updatedAt=stamp; snap.econ=econ
    if not isPaginated then snap.mailGold = nextMailGold end
    snap.mailPaginated = nextPaginated
    snap.mailVisible = nextVisible
    snap.mailTotal = nextTotal
    snap.ahMailGold = nextAHMailGold
    snap.ahSellerQty = nextAHSellerQty
    snap.ahSellerGoldByItem = nextAHSellerGoldByItem
    snap.ahSellerUnresolvedGold = nextAHSellerUnresolvedGold > 0 and nextAHSellerUnresolvedGold or nil
    snap.ahSellerMailEntries = nextAHSellerEntries
    snap.ahReturnMail = nextAHReturnMail
    snap.ahExpiredMail = nextAHExpiredMail
    snap.ahCanceledMail = nextAHCanceledMail
    snap.closedCancelMailQty = nextClosedCancel
    inv[char]=snap
    if changed then Inventory.version=Inventory.version+1; notifyOwnershipChange("ownership") end
    return snap,arrived
end
function Inventory.ScanMailbox()
    local store = ns.Store; local char
    if store and store.CurrentCharAndEcon then char = store.CurrentCharAndEcon() end
    if not writable() or not char or not _G.GetInboxNumItems or not _G.GetInboxItem then return nil end
    local snapshot
    if _G.GetInboxHeaderInfo and ns.Capture and type(ns.Capture.ScanMailboxSnapshot) == "function" then
        snapshot = ns.Capture.ScanMailboxSnapshot(true)
    elseif not _G.GetInboxHeaderInfo then
        local n, total = _G.GetInboxNumItems()
        if not safe(n) or not safe(total) then return nil end
        local visibleInbox = tonumber(n) or 0
        local totalInbox = tonumber(total) or visibleInbox
        if visibleInbox == 0 and totalInbox > 0 then return nil end
        local mail = {}
        local maxAtt = tonumber(_G.ATTACHMENTS_MAX_RECEIVE) or tonumber(_G.ATTACHMENTS_MAX) or 16
        if maxAtt <= 0 then maxAtt = 16 end
        local decode = ns.DecodeInboxAttachment or (host and host.DecodeInboxAttachment)
        for i = 1, visibleInbox do
            for slot = 1, maxAtt do
                local name, a2, a3, a4, a5, a6 = _G.GetInboxItem(i, slot)
                local link = _G.GetInboxItemLink and _G.GetInboxItemLink(i, slot)
                if not safe(name) or not safe(a2) or not safe(a3) or not safe(a4) or not safe(a5) or not safe(a6) or not safe(link) then return nil end
                local id, qty
                if decode then id, qty = decode(name, a2, a3, a4, a5, a6, link) end
                if (name ~= nil and name ~= "") and not (id and id > 0) then return nil end
                if id and id > 0 then mail[id] = (mail[id] or 0) + (tonumber(qty) or 1) end
            end
        end
        snapshot = { items = mail, visibleInbox = visibleInbox, totalInbox = totalInbox, paginated = (totalInbox > visibleInbox), inboxPlayerMoney = 0, inboxAHSellerMoney = 0, ahSellerQty = {}, ahReturnMail = {} }
    elseif host and type(host.ReadMailboxSnapshot) == "function" then
        snapshot = host.ReadMailboxSnapshot(true, false)
    end
    if not snapshot then return nil end
    return Inventory.AcceptMailboxSnapshot(snapshot)
end
function Inventory.DeductMailGold(char, amount)
    if not writable() or type(char) ~= "string" or char == "" then return 0 end
    local deduct = tonumber(amount) or 0
    if deduct <= 0 then return 0 end
    local root = db()
    local inv = type(root.inventory) == "table" and root.inventory[char] or nil
    if type(inv) ~= "table" then return 0 end
    local cur = tonumber(inv.mailGold) or 0
    if cur <= 0 then return 0 end
    local nextVal = math.max(0, cur - deduct)
    if nextVal ~= cur then
        inv.mailGold = nextVal
        Inventory.version = Inventory.version + 1
        notifyOwnershipChange("ownership")
    end
    return cur - nextVal
end
function Inventory.DeductAHMailGold(char, amount, itemID, qty, opts)
    if not writable() or type(char) ~= "string" or char == "" then return 0 end
    local root = db()
    local inv = type(root.inventory) == "table" and root.inventory[char] or nil
    if type(inv) ~= "table" then return 0 end
    local changed = false
    local deducted = 0
    local deduct = tonumber(amount) or 0
    local iid = tonumber(itemID) or 0
    if deduct > 0 then
        local cur = tonumber(inv.ahMailGold) or 0
        if cur > 0 then
            local nextVal = math.max(0, cur - deduct)
            if nextVal ~= cur then
                inv.ahMailGold = nextVal
                deducted = cur - nextVal
                changed = true
            end
        end
        if iid > 0 and type(inv.ahSellerGoldByItem) == "table" and (tonumber(inv.ahSellerGoldByItem[iid]) or 0) > 0 then
            local remIG = math.max(0, (tonumber(inv.ahSellerGoldByItem[iid]) or 0) - deduct)
            inv.ahSellerGoldByItem[iid] = remIG > 0 and remIG or nil
            if next(inv.ahSellerGoldByItem) == nil then inv.ahSellerGoldByItem = nil end
            changed = true
        elseif iid <= 0 and (tonumber(inv.ahSellerUnresolvedGold) or 0) > 0 then
            local remUG = math.max(0, (tonumber(inv.ahSellerUnresolvedGold) or 0) - deduct)
            inv.ahSellerUnresolvedGold = remUG > 0 and remUG or nil
            changed = true
        end
        if type(inv.ahSellerMailEntries) == "table" and #inv.ahSellerMailEntries > 0 then
            local wantArrived = type(opts) == "table" and tonumber(opts.arrivedAt) or nil
            local bestIdx, bestScore = nil, nil
            for idx, ent in ipairs(inv.ahSellerMailEntries) do
                if type(ent) == "table" and (tonumber(ent.money) or 0) > 0 then
                    local entID = tonumber(ent.itemID) or 0
                    if entID == iid or (iid > 0 and entID == 0) then
                        local exactMoney = (tonumber(ent.money) == deduct) and 0 or 1
                        local exactID = (entID == iid) and 0 or 2
                        local ageDiff = wantArrived and math.abs((tonumber(ent.arrivedAt) or 0) - wantArrived) or 0
                        local score = exactID * 1000000 + exactMoney * 100000 + math.min(99999, ageDiff)
                        if bestScore == nil or score < bestScore then
                            bestScore = score; bestIdx = idx
                        end
                    end
                end
            end
            if bestIdx then
                local ent = inv.ahSellerMailEntries[bestIdx]
                local remE = math.max(0, (tonumber(ent.money) or 0) - deduct)
                if remE <= 0 then
                    table.remove(inv.ahSellerMailEntries, bestIdx)
                else
                    ent.money = remE
                end
                if #inv.ahSellerMailEntries == 0 then inv.ahSellerMailEntries = nil end
                changed = true
            end
        end
        if type(opts) == "table" and opts.preSnapshot == true then
            local oa = type(root.ownedAuctions) == "table" and root.ownedAuctions[char] or nil
            if type(oa) == "table" then
                if iid > 0 and type(oa.baselineSellerGoldByItem) == "table" and (tonumber(oa.baselineSellerGoldByItem[iid]) or 0) > 0 then
                    local remB = math.max(0, (tonumber(oa.baselineSellerGoldByItem[iid]) or 0) - deduct)
                    oa.baselineSellerGoldByItem[iid] = remB > 0 and remB or nil
                    if next(oa.baselineSellerGoldByItem) == nil then oa.baselineSellerGoldByItem = nil end
                    changed = true
                elseif (tonumber(oa.baselineUnresolvedSellerGold) or 0) > 0 then
                    local remUB = math.max(0, (tonumber(oa.baselineUnresolvedSellerGold) or 0) - deduct)
                    oa.baselineUnresolvedSellerGold = remUB > 0 and remUB or nil
                    changed = true
                end
            end
        end
    end
    local q = tonumber(qty) or 0
    if iid > 0 and q > 0 and type(inv.ahSellerQty) == "table" then
        local curQ = tonumber(inv.ahSellerQty[iid]) or 0
        if curQ > 0 then
            local remQ = curQ - q
            inv.ahSellerQty[iid] = remQ > 0 and remQ or nil
            if next(inv.ahSellerQty) == nil then inv.ahSellerQty = nil end
            changed = true
        end
    end
    if changed then
        Inventory.version = Inventory.version + 1
        notifyOwnershipChange("ownership")
    end
    return deducted
end
function Inventory.RecordClosedCancelMail(char, itemID, qty)
    if not writable() or type(char) ~= "string" or char == "" then return 0 end
    local iid = tonumber(itemID)
    local q = tonumber(qty) or 0
    if not iid or iid <= 0 or q <= 0 then return 0 end
    local root = db()
    local invRoot = ensure(root, "inventory")
    local inv = type(invRoot[char]) == "table" and invRoot[char] or nil
    if not inv then
        inv = { econ = charEconomy(char), bags = {}, bank = {}, mail = {}, gear = {}, boundBags = {}, boundBank = {}, updatedAt = now() }
        invRoot[char] = inv
    end
    inv.closedCancelMailQty = type(inv.closedCancelMailQty) == "table" and inv.closedCancelMailQty or {}
    inv.closedCancelMailQty[iid] = (tonumber(inv.closedCancelMailQty[iid]) or 0) + q
    Inventory.version = Inventory.version + 1
    notifyOwnershipChange("ownership")
    return inv.closedCancelMailQty[iid]
end
function Inventory.DeductAHReturnMail(char, itemID, qty, kind, opts)
    if not writable() or type(char) ~= "string" or char == "" then return 0 end
    local iid = tonumber(itemID)
    local q = tonumber(qty) or 0
    if not iid or iid <= 0 or q <= 0 then return 0 end
    local root = db()
    local inv = type(root.inventory) == "table" and root.inventory[char] or nil
    if type(inv) ~= "table" then return 0 end
    local changed = false
    local take = 0
    local function decMap(field)
        local m = inv[field]
        if type(m) ~= "table" then return 0 end
        local curQ = tonumber(m[iid]) or 0
        if curQ <= 0 then return 0 end
        local tk = math.min(curQ, q)
        local remQ = curQ - tk
        m[iid] = remQ > 0 and remQ or nil
        if next(m) == nil then inv[field] = nil end
        changed = true
        return tk
    end
    take = decMap("ahReturnMail")
    if kind == "AH_CANCEL" then
        local tkC = decMap("ahCanceledMail")
        if tkC > take then take = tkC end
        if type(opts) == "table" and opts.closedAtAH == true then
            decMap("closedCancelMailQty")
        end
    elseif kind == "AH_EXPIRE" then
        local tkE = decMap("ahExpiredMail")
        if tkE > take then take = tkE end
    else
        local tkE = decMap("ahExpiredMail")
        local tkC = decMap("ahCanceledMail")
        if tkE > take then take = tkE end
        if tkC > take then take = tkC end
    end
    if changed then
        Inventory.version = Inventory.version + 1
        notifyOwnershipChange("ownership")
    end
    return take
end
function Inventory.GetEffectiveListedLots(char, ts)
    if type(char) ~= "string" or char == "" then return {}, false end
    local refTs = tonumber(ts) or now()
    local store = ns.Store
    local rawLotsByItem = (store and type(store.Lots) == "function" and store.Lots(char)) or {}
    local root = db()
    local oa = type(root.ownedAuctions) == "table" and root.ownedAuctions[char] or nil
    if not isOwnedAuctionValid(oa, refTs) then
        return rawLotsByItem, false
    end
    local snapAt = tonumber(oa.updatedAt) or 0
    local byID = type(oa.byAuctionID) == "table" and oa.byAuctionID or nil
    local canceledIDs = type(oa.canceledIDs) == "table" and oa.canceledIDs or nil
    local itemSet = {}
    if type(oa.active) == "table" then
        for id, q in pairs(oa.active) do
            local nid = tonumber(id)
            if nid and nid > 0 and (tonumber(q) or 0) > 0 then itemSet[nid] = true end
        end
    end
    for id, lots in pairs(rawLotsByItem) do
        local nid = tonumber(id)
        if nid and nid > 0 and type(lots) == "table" and #lots > 0 then itemSet[nid] = true end
    end
    local out = {}
    for iid in pairs(itemSet) do
        local ahActive = (type(oa.active) == "table" and tonumber(oa.active[iid])) or 0
        local unkeyedDelta = 0
        local rawLots = rawLotsByItem[iid]
        local unexpiredLots = {}
        local rawQtySum, rawAskSum, rawBuyoutQty = 0, 0, 0
        if type(rawLots) == "table" then
            for _, lot in ipairs(rawLots) do
                if type(lot) == "table" and not isLotExpired(lot, refTs) then
                    local lq = tonumber(lot.qty) or 0
                    if lq > 0 then
                        unexpiredLots[#unexpiredLots + 1] = lot
                        rawQtySum = rawQtySum + lq
                        local lu = tonumber(lot.unit) or 0
                        if lu > 0 then
                            rawAskSum = rawAskSum + lq * lu
                            rawBuyoutQty = rawBuyoutQty + lq
                        end
                        if (tonumber(lot.postedAt) or 0) > snapAt then
                            local aid = lot.auctionID
                            local naid = aid and tonumber(aid) or nil
                            local tracked = naid and ((byID and byID[naid] ~= nil) or (canceledIDs and canceledIDs[naid]))
                            if not tracked then
                                if naid then
                                    ahActive = ahActive + lq
                                else
                                    unkeyedDelta = unkeyedDelta + lq
                                end
                            end
                        end
                    end
                end
            end
        end
        if unkeyedDelta > 0 then
            local alreadyUnkeyed = (type(oa.unkeyed) == "table" and tonumber(oa.unkeyed[iid])) or 0
            if unkeyedDelta > alreadyUnkeyed then
                ahActive = ahActive + (unkeyedDelta - alreadyUnkeyed)
            end
        end
        if ahActive > 0 then
            if rawQtySum == ahActive and #unexpiredLots > 0 then
                out[iid] = unexpiredLots
            else
                local avgAsk = (rawBuyoutQty > 0) and math.floor(rawAskSum / rawBuyoutQty + 0.5) or 0
                local synth = {}
                local rem = ahActive
                for i = #unexpiredLots, 1, -1 do
                    if rem <= 0 then break end
                    local lot = unexpiredLots[i]
                    local lq = tonumber(lot.qty) or 0
                    if lq > 0 then
                        local take = math.min(rem, lq)
                        synth[#synth + 1] = { qty = take, unit = tonumber(lot.unit) or 0, postedAt = tonumber(lot.postedAt) or snapAt }
                        rem = rem - take
                    end
                end
                if rem > 0 then
                    synth[#synth + 1] = { qty = rem, unit = avgAsk, postedAt = snapAt }
                end
                out[iid] = synth
            end
        end
    end
    return out, true
end
function Inventory.HasUnseenAHMail(char, ts)
    if type(char) ~= "string" or char == "" then return false end
    local refTs = tonumber(ts) or now()
    local root = db()
    local inv = type(root.inventory) == "table" and type(root.inventory[char]) == "table" and root.inventory[char] or nil
    if inv and inv.mailPaginated == true then return true end
    local store = ns.Store
    local curChar = store and type(store.CurrentCharAndEcon) == "function" and store.CurrentCharAndEcon() or nil
    local isCurChar = (curChar ~= nil and char == curChar)
    local oa = type(root.ownedAuctions) == "table" and type(root.ownedAuctions[char]) == "table" and root.ownedAuctions[char] or nil
    if isOwnedAuctionValid(oa, refTs) and (tonumber(oa.updatedAt) or 0) > (tonumber(inv and inv.mailAt) or 0) then
        if oa.hadNewMail == true then return true end
        if isCurChar and _G.HasNewMail then
            local okH, hnm = pcall(_G.HasNewMail)
            if okH and safe(hnm) and hnm ~= false then return true end
        end
    end
    if isCurChar and ns.Capture and type(ns.Capture.HasRecentUnsettledSaleNotice) == "function" then
        if ns.Capture.HasRecentUnsettledSaleNotice(char, 3900, refTs) then return true end
    end
    return false
end
function Inventory.GetUnseenAHMailLots(char, ts)
    local out = {}
    if not Inventory.HasUnseenAHMail(char, ts) then return out end
    local refTs = tonumber(ts) or now()
    local store = ns.Store
    local rawLotsByItem = (store and type(store.Lots) == "function" and store.Lots(char)) or {}
    if type(rawLotsByItem) ~= "table" or next(rawLotsByItem) == nil then return out end
    local effLots, usedOwned = Inventory.GetEffectiveListedLots(char, refTs)
    if not usedOwned then return out end
    local root = db()
    local oa = type(root.ownedAuctions) == "table" and type(root.ownedAuctions[char]) == "table" and root.ownedAuctions[char] or nil
    local oaValid = isOwnedAuctionValid(oa, refTs)
    local inv = type(root.inventory) == "table" and type(root.inventory[char]) == "table" and root.inventory[char] or nil
    for rawID, lotList in pairs(rawLotsByItem) do
        local iid = tonumber(rawID)
        if iid and iid > 0 and type(lotList) == "table" then
            local totalOpen = 0
            for _, lot in ipairs(lotList) do
                if type(lot) == "table" and not isLotExpired(lot, refTs) then
                    totalOpen = totalOpen + (tonumber(lot.qty) or 0)
                end
            end
            if totalOpen > 0 then
                local effQty = 0
                if type(effLots[iid]) == "table" then
                    for _, el in ipairs(effLots[iid]) do effQty = effQty + (tonumber(el.qty) or 0) end
                end
                local soldQty = (oaValid and type(oa.soldPending) == "table" and (tonumber(oa.soldPending[iid]) or 0)) or 0
                local retQty = 0
                if inv then
                    if inv.ahExpiredMail ~= nil or inv.ahCanceledMail ~= nil then
                        local expQ = (type(inv.ahExpiredMail) == "table" and (tonumber(inv.ahExpiredMail[iid]) or 0)) or 0
                        local canQ = (type(inv.ahCanceledMail) == "table" and (tonumber(inv.ahCanceledMail[iid]) or 0)) or 0
                        local closedCanQ = (type(inv.closedCancelMailQty) == "table" and (tonumber(inv.closedCancelMailQty[iid]) or 0)) or 0
                        retQty = expQ + math.max(0, canQ - closedCanQ)
                    elseif type(inv.ahReturnMail) == "table" then
                        retQty = tonumber(inv.ahReturnMail[iid]) or 0
                    end
                end
                local selQty = (inv and type(inv.ahSellerQty) == "table" and (tonumber(inv.ahSellerQty[iid]) or 0)) or 0
                local unseen = math.max(0, totalOpen - effQty - soldQty - retQty - selQty)
                if unseen > 0 then out[iid] = unseen end
            end
        end
    end
    return out
end
function Inventory.GetCharMailSummary(char, ts)
    if type(char) ~= "string" or char == "" then return nil end
    local refTs = tonumber(ts) or now()
    local root = db()
    local inv = type(root.inventory) == "table" and type(root.inventory[char]) == "table" and root.inventory[char] or nil
    local oa = type(root.ownedAuctions) == "table" and type(root.ownedAuctions[char]) == "table" and root.ownedAuctions[char] or nil
    local oaValid = isOwnedAuctionValid(oa, refTs)
    local ahMailGold = (inv and math.max(0, tonumber(inv.ahMailGold) or 0)) or 0
    local rawSoldGold = (oaValid and math.max(0, tonumber(oa.soldPendingGold) or 0)) or 0
    local soldPendingGold = rawSoldGold
    if rawSoldGold > 0 and ahMailGold > 0 and inv and (tonumber(inv.mailAt) or 0) >= (tonumber(oa.updatedAt) or 0) then
        local cutoff = (tonumber(oa.updatedAt) or 0) - 60
        local hasStructuredMail = (type(inv.ahSellerMailEntries) == "table" and #inv.ahSellerMailEntries > 0)
            or (type(inv.ahSellerGoldByItem) == "table" and next(inv.ahSellerGoldByItem) ~= nil)
            or ((tonumber(inv.ahSellerUnresolvedGold) or 0) > 0)
        if hasStructuredMail and type(oa.soldPendingGoldByItem) == "table" and next(oa.soldPendingGoldByItem) ~= nil then
            local postByItem, totByItem = {}, {}
            local postUnres, totUnres = 0, 0
            if type(inv.ahSellerMailEntries) == "table" and #inv.ahSellerMailEntries > 0 then
                for _, ent in ipairs(inv.ahSellerMailEntries) do
                    if type(ent) == "table" then
                        local em = math.max(0, tonumber(ent.money) or 0)
                        local eid = tonumber(ent.itemID) or 0
                        local earr = tonumber(ent.arrivedAt)
                        local isPost = (earr == nil or earr >= cutoff)
                        if em > 0 then
                            if eid > 0 then
                                totByItem[eid] = (totByItem[eid] or 0) + em
                                if isPost then postByItem[eid] = (postByItem[eid] or 0) + em end
                            else
                                totUnres = totUnres + em
                                if isPost then postUnres = postUnres + em end
                            end
                        end
                    end
                end
            else
                for rawId, mg in pairs(type(inv.ahSellerGoldByItem) == "table" and inv.ahSellerGoldByItem or {}) do
                    local nid, nmg = tonumber(rawId), math.max(0, tonumber(mg) or 0)
                    if nid and nid > 0 and nmg > 0 then
                        totByItem[nid] = nmg; postByItem[nid] = nmg
                    end
                end
                totUnres = math.max(0, tonumber(inv.ahSellerUnresolvedGold) or 0)
                postUnres = totUnres
            end
            local baseByItem = type(oa.baselineSellerGoldByItem) == "table" and oa.baselineSellerGoldByItem or nil
            local baseUnres = math.max(0, tonumber(oa.baselineUnresolvedSellerGold) or 0)
            local overlapSum = 0
            local unmatchedPending = 0
            for rawId, pg in pairs(oa.soldPendingGoldByItem) do
                local nid, npg = tonumber(rawId), math.max(0, tonumber(pg) or 0)
                if nid and nid > 0 and npg > 0 then
                    local baseG = (baseByItem and math.max(0, tonumber(baseByItem[nid]) or 0)) or 0
                    local netNew = math.min(postByItem[nid] or 0, math.max(0, (totByItem[nid] or 0) - baseG))
                    local ov = math.min(npg, netNew)
                    overlapSum = overlapSum + ov
                    unmatchedPending = unmatchedPending + (npg - ov)
                end
            end
            local unresNew = math.min(postUnres, math.max(0, totUnres - baseUnres))
            if unresNew > 0 and unmatchedPending > 0 then
                overlapSum = overlapSum + math.min(unmatchedPending, unresNew)
            end
            soldPendingGold = math.max(0, rawSoldGold - overlapSum)
        else
            local baseUnres = math.max(0, tonumber(oa.baselineUnresolvedSellerGold) or 0)
            local netNew = math.max(0, ahMailGold - baseUnres)
            soldPendingGold = math.max(0, rawSoldGold - netNew)
        end
    end
    local store = ns.Store
    local curChar = store and type(store.CurrentCharAndEcon) == "function" and store.CurrentCharAndEcon() or nil
    local isCurChar = (curChar ~= nil and char == curChar)
    local curHasNewMail = false
    if isCurChar and _G.HasNewMail then
        local okH, hnm = pcall(_G.HasNewMail)
        if okH and safe(hnm) and hnm ~= false then curHasNewMail = true end
    end
    local hasUnreadHint = oaValid
        and (tonumber(oa.updatedAt) or 0) > (tonumber(inv and inv.mailAt) or 0)
        and (oa.hadNewMail == true or curHasNewMail)
    return {
        oaValid = oaValid,
        soldPendingGold = soldPendingGold,
        ahMailGold = ahMailGold,
        mailPaginated = (inv and inv.mailPaginated == true) or false,
        mailVisible = (inv and tonumber(inv.mailVisible)) or 0,
        mailTotal = (inv and tonumber(inv.mailTotal)) or 0,
        unseenAHMail = Inventory.GetUnseenAHMailLots(char, refTs),
        hasUnreadHint = hasUnreadHint and true or false,
    }
end
function Inventory.ScanCurrentChar(opts)
    if not writable() then return nil end
    opts = opts or {}
    local store = ns.Store
    local currentChar, currentEcon
    if store and store.CurrentCharAndEcon then currentChar, currentEcon = store.CurrentCharAndEcon() end
    local char = opts.char or currentChar
    if type(char) ~= "string" or char == "" then return nil end
    local isCurrentChar = (currentChar == nil) or (char == currentChar)
    local econ = opts.econ or (isCurrentChar and currentEcon) or charEconomy(char) or currentEcon
    local root = db(); local inv = ensure(root, "inventory")
    if type(root.inTransitMail)=="table" then for i=#root.inTransitMail,1,-1 do local e=root.inTransitMail[i]; if type(e)~="table" or (tonumber(e.expiresAt) or 0)<=now() then table.remove(root.inTransitMail,i) end end end
    local existing = inv[char]
    local legacy = not existing and legacySnapshot(char, econ) or nil
    local prior = existing or legacy or {}
    local bagIDs = getBagContainerIDs()
    local bags, boundBags
    if opts.bags and opts.boundBags then
        bags, boundBags = counts(opts.bags), counts(opts.boundBags)
    elseif opts.bags then
        bags = counts(opts.bags)
        if isCurrentChar then
            local _, bOut, _, inc = scanContainerIndices(bagIDs, true)
            boundBags = inc and counts(prior.boundBags) or bOut
        else
            boundBags = counts(prior.boundBags)
        end
    elseif opts.boundBags then
        if isCurrentChar then
            local bItems, _, _, inc = scanContainerIndices(bagIDs, false)
            bags = inc and counts(prior.bags) or bItems
        else
            bags = counts(prior.bags)
        end
        boundBags = counts(opts.boundBags)
    elseif isCurrentChar then
        local bItems, bOut, _, inc = scanContainerIndices(bagIDs, true)
        if inc then
            if not existing and not legacy then return nil end
            bags, boundBags = counts(prior.bags), counts(prior.boundBags)
        else
            bags, boundBags = bItems, bOut
        end
    else
        if not existing and not legacy and not opts.bank and not opts.mail and not opts.gear and not opts.boundBank and not opts.faction then
            return nil
        end
        bags, boundBags = counts(prior.bags), counts(prior.boundBags)
    end
    local gear=opts.gear and counts(opts.gear) or ((opts.skipGear or not isCurrentChar) and prior.gear and counts(prior.gear)) or {}
    if isCurrentChar and not opts.gear and not opts.skipGear and _G.GetInventoryItemID then for slot=1,19 do local id=_G.GetInventoryItemID("player",slot); if safe(id) and tonumber(id) and id>0 then gear[tonumber(id)]=(gear[tonumber(id)] or 0)+1 end end end
    local faction
    if isCurrentChar and _G.UnitFactionGroup then local token,value=_G.UnitFactionGroup("player"); if safe(token) and type(token)=="string" then faction=token elseif safe(value) and type(value)=="string" then faction=value end end
    local priorAHSeller = type(prior.ahSellerQty) == "table" and counts(prior.ahSellerQty) or nil
    local priorAHSellerGold = type(prior.ahSellerGoldByItem) == "table" and counts(prior.ahSellerGoldByItem) or nil
    local priorAHReturn = type(prior.ahReturnMail) == "table" and counts(prior.ahReturnMail) or nil
    local priorAHExpired = type(prior.ahExpiredMail) == "table" and counts(prior.ahExpiredMail) or nil
    local priorAHCanceled = type(prior.ahCanceledMail) == "table" and counts(prior.ahCanceledMail) or nil
    local priorClosedCancel = type(prior.closedCancelMailQty) == "table" and counts(prior.closedCancelMailQty) or nil
    local priorSellerEntries = nil
    if type(prior.ahSellerMailEntries) == "table" and #prior.ahSellerMailEntries > 0 then
        priorSellerEntries = {}
        for _, ent in ipairs(prior.ahSellerMailEntries) do
            if type(ent) == "table" and (tonumber(ent.money) or 0) > 0 then
                priorSellerEntries[#priorSellerEntries + 1] = {
                    itemID = tonumber(ent.itemID) or 0,
                    money = tonumber(ent.money) or 0,
                    arrivedAt = tonumber(ent.arrivedAt) or prior.mailAt,
                }
            end
        end
        if #priorSellerEntries == 0 then priorSellerEntries = nil end
    end
    local result = {
        updatedAt=now(), econ=econ, faction=opts.faction or faction or prior.faction,
        bags=bags, bank=counts(prior.bank), bankAt=prior.bankAt,
        mail=counts(prior.mail), mailAt=prior.mailAt, mailGold=prior.mailGold,
        mailPaginated=(prior.mailPaginated == true) and true or nil,
        mailVisible=prior.mailVisible,
        mailTotal=prior.mailTotal,
        ahMailGold=prior.ahMailGold,
        ahSellerQty=(priorAHSeller and next(priorAHSeller) ~= nil) and priorAHSeller or nil,
        ahSellerGoldByItem=(priorAHSellerGold and next(priorAHSellerGold) ~= nil) and priorAHSellerGold or nil,
        ahSellerUnresolvedGold=(tonumber(prior.ahSellerUnresolvedGold) or 0) > 0 and prior.ahSellerUnresolvedGold or nil,
        ahSellerMailEntries=priorSellerEntries,
        ahReturnMail=(priorAHReturn and next(priorAHReturn) ~= nil) and priorAHReturn or nil,
        ahExpiredMail=(priorAHExpired and next(priorAHExpired) ~= nil) and priorAHExpired or nil,
        ahCanceledMail=(priorAHCanceled and next(priorAHCanceled) ~= nil) and priorAHCanceled or nil,
        closedCancelMailQty=(priorClosedCancel and next(priorClosedCancel) ~= nil) and priorClosedCancel or nil,
        gear=gear, boundBags=boundBags, boundBank=counts(opts.boundBank or prior.boundBank),
    }
    if opts.bank then result.bank=counts(opts.bank); result.bankAt=now() end
    if opts.mail then result.mail=counts(opts.mail); result.mailAt=now() end
    inv[char] = result
    if not existing or not equalSnapshotContent(existing,result) then Inventory.version=Inventory.version+1; notifyOwnershipChange("ownership") end
    return result
end
canonicalInventoryChars = function(rawChars, explicitChar)
    local root = db()
    local inventories = type(root.inventory) == "table" and root.inventory or {}
    local ownedRoot = type(root.ownedAuctions) == "table" and root.ownedAuctions or {}
    local hostChars = (type(_G.MerchantMasterDB) == "table" and type(_G.MerchantMasterDB.chars) == "table") and _G.MerchantMasterDB.chars or {}
    local h = host
    local activeKey = h and h.app and h.app.charKey
    local cacheKeys = {}
    for c in pairs(type(rawChars) == "table" and rawChars or {}) do
        cacheKeys[#cacheKeys + 1] = tostring(c)
    end
    table.sort(cacheKeys)
    local sigParts = { tostring(Inventory.version), tostring(explicitChar or ""), tostring(activeKey or "") }
    for _, ck in ipairs(cacheKeys) do
        local invC = type(inventories[ck]) == "table" and inventories[ck] or nil
        local legC = type(hostChars[ck]) == "table" and hostChars[ck] or nil
        sigParts[#sigParts + 1] = ck .. ":" .. tostring(invC and invC.updatedAt or 0) .. ":" .. tostring(legC and safe(legC.name) and legC.name or "") .. ":" .. tostring(legC and safe(legC.guid) and legC.guid or "")
    end
    local canonSig = table.concat(sigParts, "|")
    if Inventory._canonCache and Inventory._canonCache.sig == canonSig then
        return Inventory._canonCache.out, Inventory._canonCache.alias
    end
    local hasRealNH = false
    for c in pairs(type(rawChars) == "table" and rawChars or {}) do
        if c ~= "Normal-Horde-Forever-Player" then
            local inv = type(inventories[c]) == "table" and inventories[c] or nil
            local oa = type(ownedRoot[c]) == "table" and ownedRoot[c] or nil
            local econ = (inv and type(inv.econ) == "string" and inv.econ) or (oa and type(oa.econ) == "string" and oa.econ) or charEconomy(c)
            if econ == "Normal-Horde" then hasRealNH = true; break end
        end
    end
    local groups, groupMeta, twoWordByFirst, aliasToTarget = {}, {}, {}, {}
    for c in pairs(type(rawChars) == "table" and rawChars or {}) do
        if c == "Normal-Horde-Forever-Player" and hasRealNH and explicitChar ~= "Normal-Horde-Forever-Player" then
            -- Skip fallback placeholder when real Normal-Horde characters exist.
        else
            local inv = type(inventories[c]) == "table" and inventories[c] or nil
            local oa = type(ownedRoot[c]) == "table" and ownedRoot[c] or nil
            local econ = (inv and type(inv.econ) == "string" and inv.econ) or (oa and type(oa.econ) == "string" and oa.econ) or charEconomy(c)
            local legacy = type(hostChars[c]) == "table" and hostChars[c] or nil
            local short = ns.Store.ExtractCharTail(c, hostChars)
            local econLow, shortLow = tostring(econ):lower(), tostring(short):lower()
            local gk = econLow .. "|" .. shortLow
            if not groupMeta[gk] then
                local firstW, isTwo = ns.Store.SplitForeverName(short)
                groupMeta[gk] = { econLow = econLow, shortLow = shortLow, isTwoWord = isTwo }
                if isTwo then
                    local fk = econLow .. "|" .. firstW
                    twoWordByFirst[fk] = twoWordByFirst[fk] or {}
                    twoWordByFirst[fk][#twoWordByFirst[fk] + 1] = gk
                end
            end
            local cur = groups[gk]
            local cAct = (activeKey and c == activeKey) and 1 or 0
            local cSpace = shortLow:find("%s") and 1 or 0
            local cInv = inv and 1 or 0
            local cUpd = (inv and tonumber(inv.updatedAt)) or 0
            local cHost = legacy and 1 or 0
            local better = false
            if not cur then
                better = true
            elseif cAct ~= cur.act then better = cAct > cur.act
            elseif cSpace ~= cur.space then better = cSpace > cur.space
            elseif cInv ~= cur.inv then better = cInv > cur.inv
            elseif cUpd ~= cur.upd then better = cUpd > cur.upd
            elseif cHost ~= cur.host then better = cHost > cur.host
            else better = c < cur.char end
            if better then
                if cur and cur.char then
                    aliasToTarget[cur.char] = c
                end
                groups[gk] = { char = c, act = cAct, space = cSpace, inv = cInv, upd = cUpd, host = cHost }
            elseif cur and cur.char then
                aliasToTarget[c] = cur.char
            end
        end
    end
    -- Drop unambiguous single-word Forever alias when exactly one two-word match exists in same economy (unless declined).
    ns.Store.FoldForeverLegacyAliases(groups, groupMeta, twoWordByFirst, hostChars, false, function(oldKey, newKey)
        aliasToTarget[oldKey] = newKey
    end)
    local resolvedAlias = {}
    for k, target in pairs(aliasToTarget) do
        local cur = target
        local guard = 0
        while aliasToTarget[cur] and aliasToTarget[cur] ~= cur and guard < 8 do
            cur = aliasToTarget[cur]
            guard = guard + 1
        end
        resolvedAlias[k] = cur
    end
    local out = {}
    for _, grp in pairs(groups) do out[grp.char] = true end
    Inventory._canonCache = { sig = canonSig, out = out, alias = resolvedAlias }
    return out, resolvedAlias
end
function Inventory.PrepareBreakdownContext(econFilter, nowTs, opts)
    local includeOffline = not (type(opts) == "table" and opts.includeOffline == false)
    local root = db()
    local inventories = type(root.inventory) == "table" and root.inventory or {}
    local hostChars = (type(_G.MerchantMasterDB) == "table" and type(_G.MerchantMasterDB.chars) == "table") and _G.MerchantMasterDB.chars or {}
    local lotsRoot = type(root.lots) == "table" and root.lots or {}
    local ownedRoot = type(root.ownedAuctions) == "table" and root.ownedAuctions or {}
    local transitList = type(root.inTransitMail) == "table" and root.inTransitMail or {}
    local rawChars = {}
    for char in pairs(inventories) do rawChars[char] = true end
    if includeOffline then
        for char in pairs(hostChars) do rawChars[char] = true end
    end
    for char in pairs(lotsRoot) do rawChars[char] = true end
    for char in pairs(ownedRoot) do rawChars[char] = true end
    for _, pending in ipairs(transitList) do
        if type(pending) == "table" and pending.toChar then rawChars[pending.toChar] = true end
    end
    local chars, aliasMap = canonicalInventoryChars(rawChars)
    local ts = tonumber(nowTs) or now()
    local store = ns.Store
    local curChar = (store and store.CurrentCharAndEcon and store.CurrentCharAndEcon()) or (host and host.app and host.app.charKey) or nil
    local canonCurChar = (curChar and aliasMap and aliasMap[curChar]) or curChar
    local transitByChar = {}
    local nextTransitExpiry = nil
    for _, e in ipairs(transitList) do
        local exp = type(e) == "table" and (tonumber(e.expiresAt) or 0) or 0
        if type(e) == "table" and exp > ts and (not econFilter or econSame(e.econ or charEconomy(e.toChar), econFilter)) then
            if not nextTransitExpiry or exp < nextTransitExpiry then
                nextTransitExpiry = exp
            end
            local target = (aliasMap and e.toChar and aliasMap[e.toChar]) or e.toChar
            if target and chars[target] and type(e.items) == "table" then
                local map = transitByChar[target]
                if not map then map = {}; transitByChar[target] = map end
                for iid, q in pairs(e.items) do
                    local n = tonumber(q) or 0
                    if n > 0 then map[iid] = (map[iid] or 0) + n end
                end
            end
        end
    end
    local sortedChars = {}
    for char in pairs(chars) do sortedChars[#sortedChars + 1] = char end
    table.sort(sortedChars)
    local charEntries = {}
    local anyOwnedSnap = false
    local curCharOwnedSnap = false
    for _, char in ipairs(sortedChars) do
        local inv = type(inventories[char]) == "table" and inventories[char] or nil
        local oa = type(ownedRoot[char]) == "table" and ownedRoot[char] or nil
        local legacy = includeOffline and hostChars[char] or nil
        local legEcon = (type(legacy) == "table" and type(legacy.economy) == "string" and legacy.economy ~= "") and legacy.economy or nil
        local econ = (inv and inv.econ) or (oa and oa.econ) or legEcon or charEconomy(char)
        if not econFilter or econSame(econ, econFilter) then
            local hasSnap = inv ~= nil
            local legSnap = nil
            local function getLegSnap()
                if not includeOffline then return nil end
                if legSnap == nil then legSnap = legacySnapshot(char, econ) or false end
                return legSnap or nil
            end
            inv = inv or getLegSnap() or {}
            local hcMeta = hostChars[char]
            local short = (type(hcMeta) == "table" and safe(hcMeta.name) and hcMeta.name) or char:match("%-([^%-]+)$") or char
            local updatedAt = tonumber(inv.updatedAt) or 0
            local bankAt = tonumber(inv.bankAt) or 0
            local mailAt = tonumber(inv.mailAt) or 0
            local bankTbl = type(inv.bank) == "table" and inv.bank or nil
            local mailTbl = type(inv.mail) == "table" and inv.mail or nil
            local boundBagsTbl, boundBagsFromLegacy
            if hasSnap then
                boundBagsTbl = type(inv.boundBags) == "table" and inv.boundBags or nil
                boundBagsFromLegacy = false
            else
                boundBagsTbl = (type(inv.boundBags) == "table" and next(inv.boundBags) ~= nil) and inv.boundBags or nil
                boundBagsFromLegacy = includeOffline
            end
            local boundBankTbl, boundBankFromLegacy
            if hasSnap then
                boundBankTbl = type(inv.boundBank) == "table" and inv.boundBank or nil
                boundBankFromLegacy = false
            else
                boundBankTbl = (type(inv.boundBank) == "table" and next(inv.boundBank) ~= nil) and inv.boundBank or nil
                boundBankFromLegacy = includeOffline
            end
            if includeOffline and hasSnap and inv.bankAt == nil and (not bankTbl or next(bankTbl) == nil) then
                local ls = getLegSnap()
                if ls and type(ls.bank) == "table" and next(ls.bank) ~= nil then
                    bankTbl = ls.bank
                    if not boundBankTbl or next(boundBankTbl) == nil then
                        boundBankTbl = (type(ls.boundBank) == "table" and next(ls.boundBank) ~= nil) and ls.boundBank or nil
                        boundBankFromLegacy = true
                    end
                end
            elseif includeOffline and hasSnap and inv.bankAt == nil and boundBankTbl and next(boundBankTbl) == nil
                and type(legacy) == "table" and type(legacy.boundBank) == "table" and next(legacy.boundBank) ~= nil then
                local ls = getLegSnap()
                boundBankTbl = (ls and type(ls.boundBank) == "table" and next(ls.boundBank) ~= nil) and ls.boundBank or nil
                boundBankFromLegacy = true
            end
            if includeOffline and hasSnap and inv.mailAt == nil and (not mailTbl or next(mailTbl) == nil) then
                local ls = getLegSnap()
                if ls and type(ls.mail) == "table" and next(ls.mail) ~= nil then
                    mailTbl = ls.mail
                end
            end
            local oaValid = isOwnedAuctionValid(oa, ts)
            if oaValid then
                anyOwnedSnap = true
                if curChar and (char == curChar or char == canonCurChar) then
                    curCharOwnedSnap = true
                end
            end
            charEntries[#charEntries + 1] = {
                char = char,
                shortName = short,
                bagsTbl = type(inv.bags) == "table" and inv.bags or nil,
                bankTbl = bankTbl,
                mailTbl = mailTbl,
                gearTbl = type(inv.gear) == "table" and inv.gear or nil,
                boundBagsTbl = boundBagsTbl,
                boundBankTbl = boundBankTbl,
                boundBagsFromLegacy = boundBagsFromLegacy,
                boundBankFromLegacy = boundBankFromLegacy,
                legacyBoundBags = (includeOffline and type(legacy) == "table" and type(legacy.boundBags) == "table") and legacy.boundBags or nil,
                legacyBoundBank = (includeOffline and type(legacy) == "table" and type(legacy.boundBank) == "table") and legacy.boundBank or nil,
                updatedAt = updatedAt,
                bankAt = bankAt,
                mailAt = mailAt,
                baseStale = (updatedAt <= 0 or ts - updatedAt > 86400),
                bankStale = (bankAt <= 0 or ts - bankAt > 86400),
                mailStale = (mailAt <= 0 or ts - mailAt > 86400),
                transitMap = transitByChar[char],
                charLots = type(lotsRoot[char]) == "table" and lotsRoot[char] or nil,
                charOwned = oaValid and oa or nil,
                hasOwnedSnap = oaValid,
                hasSnapshot = hasSnap,
            }
        end
    end
    local guildList = {}
    for _, g in pairs(type(root.guildInventory) == "table" and root.guildInventory or {}) do
        if type(g) == "table" and (not econFilter or econSame(g.econ, econFilter)) then
            guildList[#guildList + 1] = {
                tabItems = type(g.tabItems) == "table" and g.tabItems or nil,
                updatedAt = tonumber(g.updatedAt) or 0,
            }
        end
    end
    return {
        econFilter = econFilter,
        includeOffline = includeOffline,
        ts = ts,
        _builtAt = ts,
        nextTransitExpiry = nextTransitExpiry,
        curChar = curChar,
        canonCurChar = canonCurChar,
        hasOwnedSnap = anyOwnedSnap,
        hasCurCharOwnedSnap = curCharOwnedSnap,
        chars = chars,
        aliasMap = aliasMap,
        charEntries = charEntries,
        guildList = guildList,
    }
end
function Inventory.GetItemBreakdown(itemID, econFilter, ctx, nowTs)
    itemID = tonumber(itemID); if not itemID or itemID <= 0 then return nil end
    local c = (type(ctx) == "table" and ctx.charEntries and econSame(ctx.econFilter, econFilter)) and ctx or nil
    local ts = tonumber(nowTs) or (c and tonumber(c.ts)) or now()
    if c and c.nextTransitExpiry and ts >= c.nextTransitExpiry then
        c = nil
    end
    if not c then
        c = Inventory.PrepareBreakdownContext(econFilter, ts)
    end
    local liveStaleCheck = (c._builtAt ~= nil and ts ~= c._builtAt)
    local total = { total = 0, bags = 0, bank = 0, mail = 0, inTransit = 0, ah = 0, ahActive = 0, ahSoldPending = 0, gear = 0, guild = 0, boundBags = 0, boundBank = 0, readyBags = 0, readyBank = 0, readyQty = 0, sellable = 0, byChar = {}, guildUpdatedAt = 0, hasOwnedSnap = false, hasCurCharOwnedSnap = false }
    local byChar = total.byChar
    local hasOwnedSnap = false
    local hasCurCharOwnedSnap = false
    local itemName, nameResolved = nil, false
    local function getItemName()
        if nameResolved then return itemName end
        nameResolved = true
        local h = host
        if h and h.ItemName then
            local ok, v = pcall(h.ItemName, itemID)
            if ok and safe(v) and type(v) == "string" and v ~= "" then itemName = v end
        end
        if not itemName and h and type(h.ITEM_NAMES_BY_ID) == "table" and safe(h.ITEM_NAMES_BY_ID[itemID]) and type(h.ITEM_NAMES_BY_ID[itemID]) == "string" and h.ITEM_NAMES_BY_ID[itemID] ~= "" then
            itemName = h.ITEM_NAMES_BY_ID[itemID]
        end
        if not itemName and h and type(h.ITEMS) == "table" and type(h.ITEMS[itemID]) == "table" and safe(h.ITEMS[itemID].name) and type(h.ITEMS[itemID].name) == "string" and h.ITEMS[itemID].name ~= "" then
            itemName = h.ITEMS[itemID].name
        end
        return itemName
    end
    local function safeQty(tbl, key)
        if type(tbl) ~= "table" or key == nil then return nil end
        local v = tbl[key]
        if not safe(v) then return nil end
        return tonumber(v)
    end
    local idStr = tostring(itemID)
    for _, ce in ipairs(c.charEntries) do
        local bagsQty = (ce.bagsTbl and tonumber(ce.bagsTbl[itemID])) or 0
        local bankQty = (ce.bankTbl and tonumber(ce.bankTbl[itemID])) or 0
        local mailQty = (ce.mailTbl and tonumber(ce.mailTbl[itemID])) or 0
        local gearQty = (ce.gearTbl and tonumber(ce.gearTbl[itemID])) or 0
        local inTransit = (ce.transitMap and ce.transitMap[itemID]) or 0
        local bBags = 0
        if ce.boundBagsTbl then
            local v = safeQty(ce.boundBagsTbl, itemID) or safeQty(ce.boundBagsTbl, idStr)
            if v == nil and ce.boundBagsFromLegacy and ce.legacyBoundBags then
                v = safeQty(ce.legacyBoundBags, itemID) or safeQty(ce.legacyBoundBags, idStr)
                if not v then
                    local nm = getItemName()
                    if nm then v = safeQty(ce.legacyBoundBags, nm) end
                end
            end
            bBags = v or 0
        elseif ce.legacyBoundBags then
            local v = safeQty(ce.legacyBoundBags, itemID) or safeQty(ce.legacyBoundBags, idStr)
            if not v then
                local nm = getItemName()
                if nm then v = safeQty(ce.legacyBoundBags, nm) end
            end
            bBags = v or 0
        end
        if bBags < 0 then bBags = 0 end
        local bBank = 0
        if ce.boundBankTbl then
            local v = safeQty(ce.boundBankTbl, itemID) or safeQty(ce.boundBankTbl, idStr)
            if v == nil and ce.boundBankFromLegacy and ce.legacyBoundBank then
                v = safeQty(ce.legacyBoundBank, itemID) or safeQty(ce.legacyBoundBank, idStr)
                if not v then
                    local nm = getItemName()
                    if nm then v = safeQty(ce.legacyBoundBank, nm) end
                end
            end
            bBank = v or 0
        elseif ce.legacyBoundBank then
            local v = safeQty(ce.legacyBoundBank, itemID) or safeQty(ce.legacyBoundBank, idStr)
            if not v then
                local nm = getItemName()
                if nm then v = safeQty(ce.legacyBoundBank, nm) end
            end
            bBank = v or 0
        end
        if bBank < 0 then bBank = 0 end
        local ah, ahActive, ahSoldPending = 0, 0, 0
        local itemLots = ce.charLots and ce.charLots[itemID]
        local charHasOwnedSnap = (ce.charOwned ~= nil and isOwnedAuctionValid(ce.charOwned, ts))
        if charHasOwnedSnap then
            hasOwnedSnap = true
            if c.curChar and (ce.char == c.curChar or (c.canonCurChar and ce.char == c.canonCurChar)) then
                hasCurCharOwnedSnap = true
            end
            local owned = ce.charOwned
            local snapAt = tonumber(owned.updatedAt) or 0
            local byID = type(owned.byAuctionID) == "table" and owned.byAuctionID or nil
            local canceledIDs = type(owned.canceledIDs) == "table" and owned.canceledIDs or nil
            ahActive = (type(owned.active) == "table" and tonumber(owned.active[itemID])) or 0
            ahSoldPending = (type(owned.soldPending) == "table" and tonumber(owned.soldPending[itemID])) or 0
            local unkeyedDelta = 0
            if type(itemLots) == "table" then
                for _, lot in ipairs(itemLots) do
                    if type(lot) == "table" and (tonumber(lot.postedAt) or 0) > snapAt and not isLotExpired(lot, ts) then
                        local aid = lot.auctionID
                        local naid = aid and tonumber(aid) or nil
                        local tracked = naid and ((byID and byID[naid] ~= nil) or (canceledIDs and canceledIDs[naid]))
                        if not tracked then
                            if naid then
                                ahActive = ahActive + (tonumber(lot.qty) or 0)
                            else
                                unkeyedDelta = unkeyedDelta + (tonumber(lot.qty) or 0)
                            end
                        end
                    end
                end
            end
            if unkeyedDelta > 0 then
                local alreadyUnkeyed = (type(owned.unkeyed) == "table" and tonumber(owned.unkeyed[itemID])) or 0
                if unkeyedDelta > alreadyUnkeyed then
                    ahActive = ahActive + (unkeyedDelta - alreadyUnkeyed)
                end
            end
            ah = ahActive
        else
            if type(itemLots) == "table" then
                for _, lot in ipairs(itemLots) do
                    if type(lot) == "table" and not isLotExpired(lot, ts) then
                        ah = ah + (tonumber(lot.qty) or 0)
                    end
                end
            end
            ahActive = ah
            ahSoldPending = 0
        end
        local readyBags = math.max(0, bagsQty - bBags)
        local readyBank = math.max(0, bankQty - bBank)
        local readyChar = readyBags + readyBank
        local sellableChar = readyChar + mailQty + inTransit + ah
        local stale
        if liveStaleCheck then
            stale = (ce.updatedAt <= 0 or ts - ce.updatedAt > 86400)
            if bankQty > 0 and ((ce.bankAt or 0) <= 0 or ts - (ce.bankAt or 0) > 86400) then stale = true end
            if mailQty > 0 and ((ce.mailAt or 0) <= 0 or ts - (ce.mailAt or 0) > 86400) then stale = true end
        else
            stale = ce.baseStale
            if bankQty > 0 and ce.bankStale then stale = true end
            if mailQty > 0 and ce.mailStale then stale = true end
        end
        byChar[#byChar + 1] = {
            char = ce.char, shortName = ce.shortName,
            bags = bagsQty, bank = bankQty, mail = mailQty,
            inTransit = inTransit, ah = ah, ahActive = ahActive, ahSoldPending = ahSoldPending, gear = gearQty,
            boundBags = bBags, boundBank = bBank,
            readyBags = readyBags, readyBank = readyBank,
            readyQty = readyChar, sellable = sellableChar,
            hasOwnedSnap = charHasOwnedSnap,
            updatedAt = ce.updatedAt, stale = stale,
        }
        total.bags = total.bags + bagsQty
        total.bank = total.bank + bankQty
        total.mail = total.mail + mailQty
        total.inTransit = total.inTransit + inTransit
        total.ah = total.ah + ah
        total.ahActive = total.ahActive + ahActive
        total.ahSoldPending = total.ahSoldPending + ahSoldPending
        total.gear = total.gear + gearQty
        total.boundBags = total.boundBags + bBags
        total.boundBank = total.boundBank + bBank
        total.readyBags = total.readyBags + readyBags
        total.readyBank = total.readyBank + readyBank
        total.readyQty = total.readyQty + readyChar
        total.sellable = total.sellable + sellableChar
    end
    for _, g in ipairs(c.guildList) do
        if g.tabItems and g.tabItems[itemID] then
            total.guild = total.guild + g.tabItems[itemID]
        end
        if g.updatedAt > total.guildUpdatedAt then total.guildUpdatedAt = g.updatedAt end
    end
    total.hasOwnedSnap = hasOwnedSnap
    total.hasCurCharOwnedSnap = hasCurCharOwnedSnap
    total.total = total.bags + total.bank + total.mail + total.inTransit + total.ah + total.gear + total.guild
    return total
end
function Inventory.GetAllItems(filters)
    filters=filters or {}; local ids={}; local root=db(); local invs=type(root.inventory)=="table" and root.inventory or {}; local hostChars=(type(_G.MerchantMasterDB)=="table" and type(_G.MerchantMasterDB.chars)=="table") and _G.MerchantMasterDB.chars or {}
    local transitList=type(root.inTransitMail)=="table" and root.inTransitMail or {}
    local ts = now()
    local includeOffline = (filters.includeOffline ~= false)
    local allowedChars, aliasMap = nil, nil
    do
        local rawChars={}
        for c in pairs(invs) do rawChars[c]=true end
        if includeOffline then
            for c in pairs(hostChars) do rawChars[c]=true end
        end
        for c in pairs(type(root.lots)=="table" and root.lots or {}) do rawChars[c]=true end
        for c in pairs(type(root.ownedAuctions)=="table" and root.ownedAuctions or {}) do rawChars[c]=true end
        for _, pending in ipairs(transitList) do
            if type(pending)=="table" and pending.toChar and (tonumber(pending.expiresAt) or 0) > ts then rawChars[pending.toChar]=true end
        end
        if filters.char then rawChars[filters.char]=true end
        local canonSet, resolved = canonicalInventoryChars(rawChars, filters.char)
        aliasMap = resolved
        if not filters.char then allowedChars = canonSet end
    end
    local filterCanon = filters.char and ((aliasMap and aliasMap[filters.char]) or filters.char) or nil
    local function matchesFilterChar(c)
        if not filters.char then return true end
        if c == filters.char or c == filterCanon then return true end
        return aliasMap and (aliasMap[c] == filters.char or aliasMap[c] == filterCanon) or false
    end
    local function gather(t) for id, qty in pairs(type(t)=="table" and t or {}) do if tonumber(id) and (tonumber(qty) or 0)>0 then ids[tonumber(id)]=true end end end
    for char, inv in pairs(invs) do if type(inv)=="table" and (not allowedChars or allowedChars[char]) and (not filters.econ or econSame(inv.econ or charEconomy(char), filters.econ)) and matchesFilterChar(char) then for _, k in ipairs({"bags","bank","mail","gear"}) do gather(inv[k]) end end end
    if includeOffline then
        for char, hc in pairs(hostChars) do
            local hcEcon = (type(hc)=="table" and type(hc.economy)=="string" and hc.economy~="" and hc.economy) or charEconomy(char)
            if (not allowedChars or allowedChars[char]) and (not filters.econ or econSame(hcEcon, filters.econ)) and matchesFilterChar(char) then
                local old=legacySnapshot(char,hcEcon)
                if old then for _,k in ipairs({"bags","bank","mail","gear"}) do gather(old[k]) end end
            end
        end
    end
    local ownedRoot = type(root.ownedAuctions)=="table" and root.ownedAuctions or {}
    for char, lotItems in pairs(type(root.lots)=="table" and root.lots or {}) do
        local invC = type(invs[char])=="table" and invs[char] or nil
        local oaC = type(ownedRoot[char])=="table" and ownedRoot[char] or nil
        local lotEcon = (invC and invC.econ) or (oaC and oaC.econ) or charEconomy(char)
        if type(lotItems)=="table" and (not allowedChars or allowedChars[char]) and (not filters.econ or econSame(lotEcon, filters.econ)) and matchesFilterChar(char) then
            for id, lots in pairs(lotItems) do
                if type(lots)=="table" then
                    for _, lot in ipairs(lots) do
                        if type(lot)=="table" and (tonumber(lot.qty) or 0)>0 and not isLotExpired(lot, ts) then
                            ids[tonumber(id)]=true; break
                        end
                    end
                end
            end
        end
    end
    for char, oa in pairs(ownedRoot) do
        if isOwnedAuctionValid(oa, ts) and (not allowedChars or allowedChars[char]) and (not filters.econ or econSame(oa.econ or charEconomy(char), filters.econ)) and matchesFilterChar(char) then
            gather(oa.active); gather(oa.soldPending)
        end
    end
    for _, pending in ipairs(transitList) do
        if type(pending)=="table" and (tonumber(pending.expiresAt) or 0) > ts and matchesFilterChar(pending.toChar) and (not filters.econ or econSame(pending.econ or charEconomy(pending.toChar), filters.econ)) then
            gather(pending.items)
        end
    end
    for _, guild in pairs(type(root.guildInventory)=="table" and root.guildInventory or {}) do
        if type(guild)=="table" and (not filters.econ or econSame(guild.econ, filters.econ)) then
            gather(guild.tabItems)
        end
    end
    local breakdownCtx = Inventory.PrepareBreakdownContext(filters.econ, ts, { includeOffline = includeOffline })
    local searchLow = filters.search and tostring(filters.search):lower() or nil
    local out={}; for id in pairs(ids) do local d=Inventory.GetItemBreakdown(id,filters.econ,breakdownCtx); if filters.char and d then local kept={}; for _,b in ipairs(d.byChar) do if matchesFilterChar(b.char) then kept[#kept+1]=b end end; d.byChar=kept; d.bags=0; d.bank=0; d.mail=0; d.inTransit=0; d.ah=0; d.ahActive=0; d.ahSoldPending=0; d.gear=0; d.boundBags=0; d.boundBank=0; d.readyBags=0; d.readyBank=0; d.readyQty=0; d.sellable=0; for _,b in ipairs(kept) do d.bags=d.bags+b.bags; d.bank=d.bank+b.bank; d.mail=d.mail+b.mail; d.inTransit=d.inTransit+b.inTransit; d.ah=d.ah+b.ah; d.ahActive=d.ahActive+(b.ahActive or b.ah or 0); d.ahSoldPending=d.ahSoldPending+(b.ahSoldPending or 0); d.gear=d.gear+b.gear; d.boundBags=d.boundBags+(b.boundBags or 0); d.boundBank=d.boundBank+(b.boundBank or 0); d.readyBags=d.readyBags+(b.readyBags or 0); d.readyBank=d.readyBank+(b.readyBank or 0); d.readyQty=d.readyQty+(b.readyQty or 0); d.sellable=d.sellable+(b.sellable or 0) end; d.total=d.bags+d.bank+d.mail+d.inTransit+d.ah+d.gear end; if filters.char and d then d.guild=0 end; if d and d.total>0 then
        local name; local h=host
        if h and h.ItemName then local ok,v=pcall(h.ItemName,id); if ok and safe(v) then name=v end end
        name=name or ("Item #"..id); if not searchLow or name:lower():find(searchLow,1,true) then local updatedAt=0; for _,b in ipairs(d.byChar) do updatedAt=math.max(updatedAt,b.updatedAt or 0) end; out[#out+1]={itemID=id,name=name,bags=d.bags,bank=d.bank,mail=d.mail,inTransit=d.inTransit,ah=d.ah,ahActive=d.ahActive or d.ah,ahSoldPending=d.ahSoldPending or 0,gear=d.gear,guild=d.guild,boundBags=d.boundBags or 0,boundBank=d.boundBank or 0,readyBags=d.readyBags or 0,readyBank=d.readyBank or 0,readyQty=d.readyQty or 0,sellable=d.sellable or 0,total=d.total,byChar=d.byChar,updatedAt=updatedAt,guildUpdatedAt=d.guildUpdatedAt} end
    end end
    table.sort(out,function(a,b) return a.itemID<b.itemID end); return out
end
function Inventory.CaptureGuildSnapshot(guildKey, econ, tabs, gold, opts)
    if not writable() or not safe(guildKey) or type(guildKey)~="string" or guildKey=="" then return nil end
    if econ~=nil and (not safe(econ) or type(econ)~="string") then econ=nil end
    opts = type(opts) == "table" and opts or nil
    local root=db(); root.guildInventory=type(root.guildInventory)=="table" and root.guildInventory or {}
    local storageKey = guildKey
    if econ and econ ~= "" then
        local econPrefix = econ .. ":"
        if guildKey:sub(1, #econPrefix) ~= econPrefix then
            storageKey = econPrefix .. guildKey
        end
    end
    local prev = type(root.guildInventory[storageKey]) == "table" and root.guildInventory[storageKey] or nil
    if not prev and storageKey ~= guildKey and type(root.guildInventory[guildKey]) == "table" then
        local leg = root.guildInventory[guildKey]
        if leg.econ == nil or leg.econ == econ then
            prev = leg
            root.guildInventory[guildKey] = nil
        end
    end
    local mergedTabs = {}
    if type(prev) == "table" and type(prev.tabs) == "table" then
        for tIdx, tSlots in pairs(prev.tabs) do
            if type(tSlots) == "table" then
                mergedTabs[tIdx] = counts(tSlots)
            end
        end
    end
    local activeTab = opts and tonumber(opts.activeTab) or nil
    local preserveEmpty = opts and opts.preserveEmpty == true
    if safe(tabs) and type(tabs)=="table" then
        for tIdx, tab in pairs(tabs) do
            if safe(tab) and type(tab)=="table" then
                local cleanSlots = {}
                for rawID, rawQty in pairs(tab) do
                    if safe(rawID) and safe(rawQty) then
                        local id, qty = tonumber(rawID), tonumber(rawQty)
                        if id and qty and id>0 and id<math.huge and id==math.floor(id) and qty>0 and qty<math.huge and qty==qty then
                            cleanSlots[id]=(cleanSlots[id] or 0)+qty
                        end
                    end
                end
                local hasItems = next(cleanSlots) ~= nil
                local shouldOverwrite
                if preserveEmpty then
                    shouldOverwrite = hasItems
                elseif activeTab ~= nil then
                    shouldOverwrite = (tonumber(tIdx) == activeTab) or hasItems
                else
                    shouldOverwrite = true
                end
                if shouldOverwrite then
                    mergedTabs[tIdx] = cleanSlots
                end
            end
        end
    end
    local items={}
    for _, tabSlots in pairs(mergedTabs) do
        if type(tabSlots) == "table" then
            for id, qty in pairs(tabSlots) do
                items[id] = (items[id] or 0) + qty
            end
        end
    end
    local gVal = safe(gold) and tonumber(gold) or nil
    if not gVal or gVal~=gVal or gVal==math.huge or gVal==-math.huge or gVal<0 then gVal=0 end
    if preserveEmpty and gVal == 0 and type(prev) == "table" and (tonumber(prev.gold) or 0) > 0 then
        local gbShown = _G.GuildBankFrame and _G.GuildBankFrame.IsShown and _G.GuildBankFrame:IsShown()
        if not gbShown then gVal = tonumber(prev.gold) or 0 end
    end
    local snap={updatedAt=now(),econ=econ,guild=guildKey,tabs=mergedTabs,tabItems=items,gold=gVal}
    root.guildInventory[storageKey]=snap; Inventory.version=Inventory.version+1; notifyOwnershipChange("ownership"); return snap
end

-- Portfolio Audit & Sync Engine (scoped to consume 0 top-level locals)
do
    local function buildTransitAliasMatcher(root, targetChar)
        if type(canonicalInventoryChars) ~= "function" then
            return function(c) return c == targetChar end
        end
        local raw = { [targetChar] = true }
        for _, tr in ipairs(type(root.inTransitMail) == "table" and root.inTransitMail or {}) do
            if type(tr) == "table" and tr.toChar then raw[tr.toChar] = true end
        end
        local _, aliasMap = canonicalInventoryChars(raw, targetChar)
        local canonTarget = (aliasMap and aliasMap[targetChar]) or targetChar
        return function(c)
            if not c then return false end
            if c == targetChar or c == canonTarget then return true end
            return aliasMap and (aliasMap[c] == targetChar or aliasMap[c] == canonTarget) or false
        end
    end
    local function itemNameOf(id, fallback)
        if type(fallback) == "string" and fallback ~= "" then return fallback end
        local n = tonumber(id)
        if not n or n <= 0 then return "Unknown Item" end
        local h = host
        if h and h.ItemName then
            local ok, v = pcall(h.ItemName, n)
            if ok and safe(v) and type(v) == "string" and v ~= "" then return v end
        end
        if ns.Model and ns.Model.ItemName then
            local ok, v = pcall(ns.Model.ItemName, n)
            if ok and safe(v) and type(v) == "string" and v ~= "" then return v end
        end
        return "Item #" .. tostring(n)
    end

    local function resolveNameMapToIDs(src)
        local out = {}
        local hostDB = type(_G.MerchantMasterDB) == "table" and _G.MerchantMasterDB or {}
        local ids = type(hostDB.itemIDs) == "table" and hostDB.itemIDs or {}
        local h = host
        local byName = (h and type(h.ITEM_IDS_BY_NAME) == "table") and h.ITEM_IDS_BY_NAME or {}
        for key, value in pairs(type(src) == "table" and src or {}) do
            local qty = tonumber(type(value) == "table" and (value.count or value.qty) or value) or 0
            if qty > 0 then
                local id = tonumber(key) or tonumber(ids[key]) or tonumber(byName[key]) or (type(key) == "string" and tonumber(key:match("^Item #(%d+)$")))
                if not id and ns.Store and ns.Store.ResolveItemIDByName then
                    local curChar = ns.Store.CurrentCharAndEcon and ns.Store.CurrentCharAndEcon() or ""
                    local r = ns.Store.ResolveItemIDByName(curChar, tostring(key))
                    if r and r > 0 then id = r end
                end
                if id and id > 0 then out[id] = (out[id] or 0) + qty end
            end
        end
        return out
    end

    local function wealthCatToIDs(list)
        local out = {}
        local hostDB = _G.MerchantMasterDB
        local ids = (type(hostDB) == "table" and type(hostDB.itemIDs) == "table") and hostDB.itemIDs or nil
        for _, it in ipairs(type(list) == "table" and list or {}) do
            if type(it) == "table" then
                local id = tonumber(it.id)
                if (not id or id <= 0) and ids and type(it.name) == "string" then
                    id = tonumber(ids[it.name])
                end
                local qty = tonumber(it.qty) or 0
                if id and id > 0 and qty > 0 then out[id] = (out[id] or 0) + qty end
            end
        end
        return out
    end

    local function scanLiveByName(indices)
        local byID, boundByID, totalSlots, incomplete, byName, boundByName = scanContainerIndices(indices, true, itemNameOf)
        return byName, boundByName, byID, boundByID, totalSlots, incomplete
    end

    local function scanLiveBagsByName()
        return scanLiveByName(getBagContainerIDs())
    end

    local function scanLiveBankByName()
        return scanLiveByName(getBankContainerIDs())
    end

    local function scanLiveGearByID(opts)
        if type(opts) == "table" and type(opts.liveGear) == "table" then
            return counts(opts.liveGear), 19
        end
        if type(_G.GetInventoryItemID) ~= "function" then
            return nil, 0
        end
        local out = {}
        for slot = 1, 19 do
            local ok, id = pcall(_G.GetInventoryItemID, "player", slot)
            if ok and safe(id) and tonumber(id) and tonumber(id) > 0 then
                local nid = tonumber(id)
                out[nid] = (out[nid] or 0) + 1
            end
        end
        return out, 19
    end

    local function dedupeWealthTableInPlace(wealthChar)
        if type(wealthChar) ~= "table" or type(wealthChar.cats) ~= "table" then return 0 end
        local merged = 0
        local hostDB = _G.MerchantMasterDB
        local itemIDs = (type(hostDB) == "table" and type(hostDB.itemIDs) == "table") and hostDB.itemIDs or nil
        for _, catKey in ipairs({ "bags", "bank", "mail", "gear" }) do
            local list = wealthChar.cats[catKey]
            if type(list) == "table" and #list > 1 then
                local out, byKey = {}, {}
                for _, it in ipairs(list) do
                    if type(it) == "table" then
                        local numID = tonumber(it.id)
                        if catKey == "gear" and (not numID or numID <= 0) and itemIDs and type(it.name) == "string" then
                            numID = tonumber(itemIDs[it.name])
                        end
                        local base = (numID and numID > 0 and ("i:" .. tostring(numID)) or ("n:" .. tostring(it.name or "")))
                        local key = (catKey == "gear") and base or (base .. "|" .. (it.bound and "B" or "T"))
                        local existing = byKey[key]
                        if existing then
                            if (not existing.id or tonumber(existing.id) <= 0) and numID and numID > 0 then existing.id = numID end
                            existing.qty = (tonumber(existing.qty) or 0) + (tonumber(it.qty) or 0)
                            existing.total = (tonumber(existing.total) or 0) + (tonumber(it.total) or 0)
                            if existing.qty > 0 then existing.unit = math.floor(existing.total / existing.qty + 0.5) end
                            merged = merged + 1
                        else
                            if (not it.id or tonumber(it.id) <= 0) and numID and numID > 0 then it.id = numID end
                            if catKey == "gear" then it.bound = nil end
                            byKey[key] = it
                            out[#out + 1] = it
                        end
                    end
                end
                wealthChar.cats[catKey] = out
            end
        end
        return merged
    end

    local function shortPlayerName(charKey, hostChars)
        local c = hostChars and hostChars[charKey]
        if type(c) == "table" and type(c.name) == "string" and c.name ~= "" then return c.name end
        return tostring(charKey):match("%-([^%-]+)$") or tostring(charKey)
    end

    local function formatReportText(report)
        local lines = {}
        local s = report.summary or {}
        lines[#lines + 1] = "Portfolio Audit Report  |  Char: " .. tostring(report.char or "-")
        lines[#lines + 1] = "Bank Status: " .. tostring(report.bankStatus or "-")
        lines[#lines + 1] = string.format("Issues Found: %d total (Duplicates: %d, Bag/Bank Drift: %d, Stale AH/Transit: %d, Basis/Ledger: %d)",
            s.totalIssues or 0, s.duplicates or 0, s.drift or 0, s.stale or 0, s.ledger or 0)
        lines[#lines + 1] = "------------------------------------------------------------------------"
        if #(report.findings or {}) == 0 then
            lines[#lines + 1] = "No discrepancies detected. Bags, bank snapshots, and ledger are aligned."
        else
            for idx, f in ipairs(report.findings) do
                if idx > 80 then
                    lines[#lines + 1] = string.format("... and %d more findings (click Sync to resolve snapshot issues).", #report.findings - 80)
                    break
                end
                local tag = "[" .. tostring(f.code or "INFO") .. "]"
                local subject = f.name or f.char or "Portfolio"
                lines[#lines + 1] = string.format("%d. %s %s -- %s", idx, tag, tostring(subject), tostring(f.reason or ""))
            end
        end
        return table.concat(lines, "\n")
    end

    local function isTransitStuckAfterMail(tr, invSnap, matchesTransitChar)
        if type(tr) ~= "table" or not invSnap or not matchesTransitChar(tr.toChar) then return false end
        local mailAt = tonumber(invSnap.mailAt) or 0
        local sentAt = tonumber(tr.sentAt) or 0
        if tr.fromChar == "Auction House" then
            return mailAt > 0 and (mailAt - sentAt) >= 3600
        end
        return mailAt > sentAt
    end

    local function computeBasisDiffs(root, char, econ, ts, liveBags, liveBagSlots, bankOpen, liveBank, liveBoundBags, liveBoundBank, pushFn)
        local econBasis = (type(root.basis) == "table" and type(root.basis[econ]) == "table") and root.basis[econ] or {}
        local econStats = (type(root.itemStats) == "table" and type(root.itemStats[econ]) == "table") and root.itemStats[econ] or {}
        local basisCheckIDs = {}
        for id, b in pairs(econBasis) do
            if tonumber(id) and tonumber(id) > 0 and type(b) == "table" and (tonumber(b.qty) or 0) > 0 then basisCheckIDs[tonumber(id)] = true end
        end
        if pushFn then
            for id in pairs(econStats) do
                if tonumber(id) and tonumber(id) > 0 then basisCheckIDs[tonumber(id)] = true end
            end
        end
        local basisSorted = {}
        for id in pairs(basisCheckIDs) do basisSorted[#basisSorted + 1] = id end
        table.sort(basisSorted)
        local basisDiffs = {}
        local breakdownCtx = Inventory.PrepareBreakdownContext(econ, ts)
        local unseenByChar = {}
        for _, ce in ipairs(breakdownCtx.charEntries or {}) do
            if ce.char then
                local uMap = Inventory.GetUnseenAHMailLots(ce.char, ts)
                if type(uMap) == "table" and next(uMap) ~= nil then
                    unseenByChar[ce.char] = uMap
                end
            end
        end
        for _, id in ipairs(basisSorted) do
            local b = type(econBasis[id]) == "table" and econBasis[id] or nil
            local basisQty = b and (tonumber(b.qty) or 0) or 0
            local basisAvg = b and (tonumber(b.avg) or 0) or 0
            local bd = Inventory.GetItemBreakdown(id, econ, breakdownCtx)
            local phys = 0
            local boundCur = 0
            local seenChar = false
            if bd then
                for _, entry in ipairs(bd.byChar or {}) do
                    if entry.char == char then
                        seenChar = true
                        local bq = liveBagSlots > 0 and (liveBags[id] or 0) or (entry.bags or 0)
                        local bkq = (bankOpen and liveBank) and (liveBank[id] or 0) or (entry.bank or 0)
                        phys = phys + bq + bkq + (entry.mail or 0) + (entry.inTransit or 0) + (entry.ah or 0) + (entry.ahSoldPending or 0)
                        local bb = (liveBagSlots > 0 and liveBoundBags) and (liveBoundBags[id] or 0) or (entry.boundBags or 0)
                        local bbk = (bankOpen and liveBoundBank) and (liveBoundBank[id] or 0) or (entry.boundBank or 0)
                        boundCur = boundCur + bb + bbk
                    else
                        phys = phys + (entry.bags or 0) + (entry.bank or 0) + (entry.mail or 0) + (entry.inTransit or 0) + (entry.ah or 0) + (entry.ahSoldPending or 0)
                        boundCur = boundCur + (entry.boundBags or 0) + (entry.boundBank or 0)
                    end
                end
                phys = phys + (tonumber(bd.guild) or 0)
            end
            for _, uMap in pairs(unseenByChar) do
                local uq = tonumber(uMap[id]) or 0
                if uq > 0 then phys = phys + uq end
            end
            if not seenChar then
                boundCur = boundCur + (liveBoundBags and liveBoundBags[id] or 0) + (liveBoundBank and liveBoundBank[id] or 0)
            end
            if basisQty > phys then
                local excess = basisQty - phys
                basisDiffs[id] = { basisQty = basisQty, physQty = phys, avg = basisAvg, excess = excess }
                if pushFn then
                    pushFn({
                        severity = "warn", code = "BASIS_EXCESS", char = char, itemID = id, name = itemNameOf(id), category = "basis",
                        liveQty = phys, storedQty = basisQty,
                        reason = string.format("Ledger cost-basis excess: basis tracks %d units vs %d in inventory (+%d) - likely consumed, mailed out, guild-banked, deleted, or missing a sale/craft posting",
                            basisQty, phys, excess),
                    })
                end
            elseif pushFn and phys > basisQty and (basisQty > 0 or econStats[id] ~= nil) then
                local deficit = phys - basisQty
                if deficit > boundCur then
                    pushFn({
                        severity = "info", code = "BASIS_DEFICIT", char = char, itemID = id, name = itemNameOf(id), category = "basis",
                        liveQty = phys, storedQty = basisQty,
                        reason = string.format("Untracked stock above ledger basis: inventory has %d units vs %d in basis (+%d) - looted, quested, guild-withdrawn, or owned pre-tracking (future sales estimate COGS)",
                            phys, basisQty, deficit),
                    })
                end
            end
        end
        return basisDiffs
    end

    function Inventory.AnalyzePortfolio(opts)
        opts = opts or {}
        local store = ns.Store
        local root = db()
        local hostDB = type(_G.MerchantMasterDB) == "table" and _G.MerchantMasterDB or {}
        local hostChars = type(hostDB.chars) == "table" and hostDB.chars or {}
        local curChar, curEcon = "Normal-Horde-Forever-Player", "Normal-Horde"
        if store and store.CurrentCharAndEcon then curChar, curEcon = store.CurrentCharAndEcon() end
        local char = opts.char or curChar
        local isCurrentChar = (char == curChar)
        local econ = opts.econ or (isCurrentChar and curEcon) or charEconomy(char) or curEcon
        local ts = tonumber(opts.now) or now()
        local bankOpen
        if opts.bankOpen ~= nil then bankOpen = (opts.bankOpen == true) elseif isCurrentChar then bankOpen = Inventory.IsBankOpen() else bankOpen = false end

        local liveBags, liveBoundBags, liveBagSlots, liveBagsIncomplete = {}, {}, 0, false
        if type(opts.liveBags) == "table" then
            liveBags, liveBoundBags, liveBagSlots = counts(opts.liveBags), counts(opts.liveBoundBags), 1
        elseif isCurrentChar and not opts._skipLiveBagScan then
            liveBags, liveBoundBags, liveBagSlots, liveBagsIncomplete = scanContainerIndices(getBagContainerIDs(), true)
            if liveBagsIncomplete then liveBagSlots = 0 end
        end
        local liveBank, liveBoundBank, liveBankSlots, liveBankIncomplete = nil, nil, 0, false
        if bankOpen then
            if type(opts.liveBank) == "table" then
                liveBank, liveBoundBank, liveBankSlots = counts(opts.liveBank), counts(opts.liveBoundBank), 1
            elseif isCurrentChar and not opts._skipLiveBankScan then
                liveBank, liveBoundBank, liveBankSlots, liveBankIncomplete = scanContainerIndices(getBankContainerIDs(), true)
                if liveBankSlots == 0 or liveBankIncomplete then bankOpen = false end
            else
                bankOpen = false
            end
        end
        local liveGear, liveGearSlots = nil, 0
        if type(opts.liveGear) == "table" then
            liveGear, liveGearSlots = counts(opts.liveGear), 19
        elseif isCurrentChar and not opts._skipLiveGearScan then
            liveGear, liveGearSlots = scanLiveGearByID(opts)
        end

        local findings = {}
        local summary = { totalIssues = 0, error = 0, warn = 0, info = 0, duplicates = 0, drift = 0, stale = 0, ledger = 0 }
        local function push(f)
            findings[#findings + 1] = f
            summary.totalIssues = summary.totalIssues + 1
            local sev = f.severity or "warn"
            summary[sev] = (summary[sev] or 0) + 1
            if f.code == "DUP" or f.code == "ALIAS" then summary.duplicates = summary.duplicates + 1
            elseif f.code == "BAG_DRIFT" or f.code == "BANK_DRIFT" or f.code == "GEAR_DRIFT" then summary.drift = summary.drift + 1
            elseif f.code == "STALE_LOT" or f.code == "STALE_TRANSIT" or f.code == "STALE_OWNED_AH" then summary.stale = summary.stale + 1
            else summary.ledger = summary.ledger + 1 end
        end

        -- 1. [DUP] Duplicate rows inside DB.wealth[c].cats.{bags,bank,mail,gear}
        local hostItemIDs = type(hostDB.itemIDs) == "table" and hostDB.itemIDs or nil
        for cKey, w in pairs(type(root.wealth) == "table" and root.wealth or {}) do
            if type(w) == "table" and type(w.cats) == "table" and charEconomy(cKey) == econ then
                for _, catKey in ipairs({ "bags", "bank", "mail", "gear" }) do
                    local seen = {}
                    local catList = type(w.cats[catKey]) == "table" and w.cats[catKey] or {}
                    for _, it in ipairs(catList) do
                        if type(it) == "table" then
                            local id = tonumber(it.id)
                            if catKey == "gear" and (not id or id <= 0) and hostItemIDs and type(it.name) == "string" then
                                id = tonumber(hostItemIDs[it.name])
                            end
                            local base = (id and id > 0 and ("i:" .. tostring(id)) or ("n:" .. tostring(it.name or "")))
                            local k = (catKey == "gear") and base or (base .. "|" .. (it.bound and "B" or "T"))
                            local rec = seen[k]
                            if rec then
                                rec.count = rec.count + 1
                                rec.qty = rec.qty + (tonumber(it.qty) or 0)
                            else
                                seen[k] = { count = 1, id = id, name = it.name or itemNameOf(id), qty = tonumber(it.qty) or 0, bound = it.bound }
                            end
                        end
                    end
                    for _, rec in pairs(seen) do
                        if rec.count > 1 then
                            push({
                                severity = "error", code = "DUP", char = cKey, itemID = rec.id, name = rec.name, category = catKey,
                                storedQty = rec.qty,
                                reason = string.format("Duplicate snapshot row in Wealth Breakdown (%s on %s): %s appears %dx (total qty %d)",
                                    catKey, shortPlayerName(cKey, hostChars), rec.name, rec.count, rec.qty),
                            })
                        end
                    end
                end
            end
        end

        -- 2. [ALIAS] Duplicate / ghost character keys for same (econ, shortPlayerName)
        local allCharKeys = {}
        for cKey in pairs(type(root.snaps) == "table" and root.snaps or {}) do if type(cKey) == "string" and not cKey:match("^%d%d%d%d%-%d%d%-%d%d$") then allCharKeys[cKey] = true end end
        for cKey in pairs(type(root.wealth) == "table" and root.wealth or {}) do if type(cKey) == "string" then allCharKeys[cKey] = true end end
        for cKey in pairs(type(root.inventory) == "table" and root.inventory or {}) do if type(cKey) == "string" then allCharKeys[cKey] = true end end
        for cKey in pairs(type(root.lots) == "table" and root.lots or {}) do if type(cKey) == "string" then allCharKeys[cKey] = true end end
        for cKey in pairs(type(root.ownedAuctions) == "table" and root.ownedAuctions or {}) do if type(cKey) == "string" then allCharKeys[cKey] = true end end
        for cKey in pairs(hostChars) do if type(cKey) == "string" then allCharKeys[cKey] = true end end
        local byEconPlayer, bucketMeta, twoWordBucketsByFirst = {}, {}, {}
        local realCharsInEcon = 0
        for cKey in pairs(allCharKeys) do
            local cEcon = charEconomy(cKey)
            if cEcon == econ then
                local short = shortPlayerName(cKey, hostChars)
                local shortLow = short:lower()
                local bucketKey = cEcon .. "|" .. shortLow
                if not byEconPlayer[bucketKey] then
                    byEconPlayer[bucketKey] = { name = short, keys = {} }
                    local firstW, restW = shortLow:match("^([^%s]+)%s+(.+)$")
                    local isTwo = (firstW ~= nil and restW ~= nil and restW ~= "")
                    bucketMeta[bucketKey] = { econ = cEcon, shortLow = shortLow, isTwoWord = isTwo }
                    if isTwo then
                        local fk = cEcon .. "|" .. firstW
                        twoWordBucketsByFirst[fk] = twoWordBucketsByFirst[fk] or {}
                        twoWordBucketsByFirst[fk][#twoWordBucketsByFirst[fk] + 1] = bucketKey
                    end
                end
                byEconPlayer[bucketKey].keys[#byEconPlayer[bucketKey].keys + 1] = cKey
                if cKey ~= "Normal-Horde-Forever-Player" then realCharsInEcon = realCharsInEcon + 1 end
            end
        end
        local emittedAliasKeys = {}
        local isDeclined = (store and store.IsCharMergeDeclined) or function() return false end
        for bk, meta in pairs(bucketMeta) do
            if not meta.isTwoWord and byEconPlayer[bk] then
                local cands = twoWordBucketsByFirst[meta.econ .. "|" .. meta.shortLow]
                if cands and #cands == 1 and byEconPlayer[cands[1]] then
                    local dst = byEconPlayer[cands[1]]
                    local dstGuid = nil
                    for _, dc in ipairs(dst.keys) do
                        local dh = hostChars[dc]
                        if type(dh) == "table" and dh.guid then dstGuid = dh.guid; break end
                    end
                    local conflict = false
                    for _, sc in ipairs(byEconPlayer[bk].keys) do
                        if isDeclined(sc) then conflict = true; break end
                        local sh = hostChars[sc]
                        if dstGuid and type(sh) == "table" and sh.guid and sh.guid ~= dstGuid then conflict = true; break end
                    end
                    if not conflict then
                        for _, sc in ipairs(byEconPlayer[bk].keys) do
                            dst.keys[#dst.keys + 1] = sc
                        end
                        byEconPlayer[bk] = nil
                    end
                elseif cands and #cands > 1 then
                    local activeSrcKeys = {}
                    local srcGuids = {}
                    for _, sc in ipairs(byEconPlayer[bk].keys) do
                        if not isDeclined(sc) then
                            activeSrcKeys[#activeSrcKeys + 1] = sc
                            local sh = hostChars[sc]
                            if type(sh) == "table" and sh.guid then srcGuids[sh.guid] = true end
                        end
                    end
                    if #activeSrcKeys > 0 then
                        local validNames = {}
                        for _, cbk in ipairs(cands) do
                            local candGrp = byEconPlayer[cbk]
                            if candGrp then
                                local conflict = false
                                if next(srcGuids) ~= nil then
                                    for _, dc in ipairs(candGrp.keys) do
                                        local dh = hostChars[dc]
                                        if type(dh) == "table" and dh.guid and not srcGuids[dh.guid] then
                                            conflict = true
                                            break
                                        end
                                    end
                                end
                                if not conflict then
                                    validNames[#validNames + 1] = candGrp.name
                                end
                            end
                        end
                        table.sort(validNames)
                        if #validNames >= 1 then
                            local oldFirst = byEconPlayer[bk].name
                            table.sort(activeSrcKeys)
                            local hints = {}
                            for _, cn in ipairs(validNames) do
                                hints[#hints + 1] = string.format('/mm mergechar %s "%s"', oldFirst, cn)
                            end
                            emittedAliasKeys[activeSrcKeys[1]] = true
                            push({
                                severity = "warn", code = "ALIAS", char = activeSrcKeys[1], name = oldFirst,
                                reason = string.format("Ambiguous legacy single-word key '%s' in %s matches multiple characters (%s) - run %s",
                                    oldFirst, econ, table.concat(validNames, ", "), table.concat(hints, " or ")),
                            })
                        end
                    end
                end
            end
        end
        for _, grp in pairs(byEconPlayer) do
            table.sort(grp.keys)
            if #grp.keys > 1 then
                for _, gk in ipairs(grp.keys) do emittedAliasKeys[gk] = true end
                push({
                    severity = "error", code = "ALIAS", char = grp.keys[1], name = grp.name,
                    reason = string.format("Multiple character keys share '%s' in %s (%s) - causes duplicated bag/bank rows and inflated wealth",
                        grp.name, econ, table.concat(grp.keys, " vs ")),
                })
            end
        end
        if store and store.ListPendingCharMerges then
            for _, entry in ipairs(store.ListPendingCharMerges(hostChars) or {}) do
                if entry and entry.econ == econ and not emittedAliasKeys[entry.oldKey] then
                    emittedAliasKeys[entry.oldKey] = true
                    local reason
                    if entry.isOrphan then
                        reason = string.format("Orphaned legacy single-word key '%s' in %s has no matching 'First Last' character - click Merge Ledgers or run /mm mergechar",
                            tostring(entry.shortName or entry.oldKey), econ)
                    elseif entry.isAmbiguous then
                        local hints = {}
                        for _, cn in ipairs(entry.candidateNames or {}) do
                            hints[#hints + 1] = string.format('/mm mergechar %s "%s"', tostring(entry.shortName), tostring(cn))
                        end
                        reason = string.format("Ambiguous legacy single-word key '%s' in %s matches multiple characters (%s) - run %s",
                            tostring(entry.shortName), econ, table.concat(entry.candidateNames or {}, ", "), table.concat(hints, " or "))
                    else
                        reason = string.format("Unmerged legacy single-word key '%s' in %s matches '%s' - click Merge Ledgers or run /mm mergechar %s \"%s\"",
                            tostring(entry.shortName), econ, tostring(entry.suggestedName or ""), tostring(entry.shortName), tostring(entry.suggestedName or ""))
                    end
                    push({
                        severity = "warn", code = "ALIAS", char = entry.oldKey, name = entry.shortName,
                        isOrphan = entry.isOrphan, isAmbiguous = entry.isAmbiguous,
                        reason = reason,
                    })
                end
            end
        end
        if allCharKeys["Normal-Horde-Forever-Player"] and realCharsInEcon > 0 and char ~= "Normal-Horde-Forever-Player" then
            push({
                severity = "warn", code = "ALIAS", char = "Normal-Horde-Forever-Player", name = "Fallback Player",
                reason = "Fallback placeholder character key 'Normal-Horde-Forever-Player' exists alongside real character records",
            })
        end

        -- 3. [BAG_DRIFT] Live Bags vs DB.inventory, MerchantMasterDB.chars, and DB.wealth
        local invSnap = (type(root.inventory) == "table" and type(root.inventory[char]) == "table") and root.inventory[char] or nil
        local hostChar = type(hostChars[char]) == "table" and hostChars[char] or nil
        local wealthChar = (type(root.wealth) == "table" and type(root.wealth[char]) == "table") and root.wealth[char] or nil
        local wealthCats = (wealthChar and type(wealthChar.cats) == "table") and wealthChar.cats or nil
        local invBags = invSnap and counts(invSnap.bags) or nil
        local hostBags = hostChar and resolveNameMapToIDs(hostChar.bags) or nil
        local wealthBags = wealthCats and wealthCatToIDs(wealthCats.bags) or nil
        local storedBankForOverlap = (invSnap and counts(invSnap.bank)) or (hostChar and resolveNameMapToIDs(hostChar.bank)) or {}

        if liveBagSlots > 0 then
            local bagUnion = {}
            for id in pairs(liveBags) do bagUnion[id] = true end
            for id in pairs(invBags or {}) do bagUnion[id] = true end
            for id in pairs(hostBags or {}) do bagUnion[id] = true end
            for id in pairs(wealthBags or {}) do bagUnion[id] = true end
            local bagIDsSorted = {}
            for id in pairs(bagUnion) do bagIDsSorted[#bagIDsSorted + 1] = id end
            table.sort(bagIDsSorted)
            for _, id in ipairs(bagIDsSorted) do
                local lq = liveBags[id] or 0
                local iq = invBags and (invBags[id] or 0) or nil
                local hq = hostBags and (hostBags[id] or 0) or nil
                local wq = wealthBags and (wealthBags[id] or 0) or nil
                local mismatch = (iq ~= nil and iq ~= lq) or (hq ~= nil and hq ~= lq) or (wq ~= nil and wq ~= lq)
                if mismatch then
                    local parts = {}
                    if iq ~= nil and iq ~= lq then parts[#parts + 1] = "Item Inventory=" .. tostring(iq) end
                    if hq ~= nil and hq ~= lq then parts[#parts + 1] = "Host Cache=" .. tostring(hq) end
                    if wq ~= nil and wq ~= lq then parts[#parts + 1] = "Wealth Breakdown=" .. tostring(wq) end
                    local bankHint = ""
                    if (storedBankForOverlap[id] or 0) > 0 and lq > (iq or hq or wq or 0) and not bankOpen then
                        bankHint = " (item also in stored bank - open Bank and Sync to clear transfer double-count)"
                    end
                    push({
                        severity = "error", code = "BAG_DRIFT", char = char, itemID = id, name = itemNameOf(id), category = "bags",
                        liveQty = lq, storedQty = iq or wq or hq or 0,
                        reason = string.format("Bag snapshot drift: live bags=%d vs %s%s", lq, table.concat(parts, ", "), bankHint),
                    })
                end
            end
        end

        -- 4. [BANK_DRIFT] Live Bank (ONLY when bankOpen) OR cross-store consistency when closed
        local invBank = invSnap and counts(invSnap.bank) or nil
        local hostBank = hostChar and resolveNameMapToIDs(hostChar.bank) or nil
        local wealthBank = wealthCats and wealthCatToIDs(wealthCats.bank) or nil
        local bankUnion = {}
        for id in pairs(liveBank or {}) do bankUnion[id] = true end
        for id in pairs(invBank or {}) do bankUnion[id] = true end
        for id in pairs(hostBank or {}) do bankUnion[id] = true end
        for id in pairs(wealthBank or {}) do bankUnion[id] = true end
        local bankIDsSorted = {}
        for id in pairs(bankUnion) do bankIDsSorted[#bankIDsSorted + 1] = id end
        table.sort(bankIDsSorted)
        for _, id in ipairs(bankIDsSorted) do
            local iq = invBank and (invBank[id] or 0) or nil
            local hq = hostBank and (hostBank[id] or 0) or nil
            local wq = wealthBank and (wealthBank[id] or 0) or nil
            if bankOpen and liveBank then
                local lq = liveBank[id] or 0
                local mismatch = (iq ~= nil and iq ~= lq) or (hq ~= nil and hq ~= lq) or (wq ~= nil and wq ~= lq)
                if mismatch then
                    local parts = {}
                    if iq ~= nil and iq ~= lq then parts[#parts + 1] = "Item Inventory=" .. tostring(iq) end
                    if hq ~= nil and hq ~= lq then parts[#parts + 1] = "Host Cache=" .. tostring(hq) end
                    if wq ~= nil and wq ~= lq then parts[#parts + 1] = "Wealth Breakdown=" .. tostring(wq) end
                    push({
                        severity = "error", code = "BANK_DRIFT", char = char, itemID = id, name = itemNameOf(id), category = "bank",
                        liveQty = lq, storedQty = iq or wq or hq or 0,
                        reason = string.format("Bank snapshot drift: live bank=%d vs %s (stale bank-bag transfer or missed bank close)",
                            lq, table.concat(parts, ", ")),
                    })
                end
            else
                -- Bank is closed: NEVER flag stored bank items against 0; check only internal store mismatch
                local ref = wq or hq or iq
                local storeMismatch = (iq ~= nil and ref ~= nil and iq ~= ref) or (hq ~= nil and wq ~= nil and hq ~= wq)
                if storeMismatch then
                    push({
                        severity = "warn", code = "BANK_DRIFT", char = char, itemID = id, name = itemNameOf(id), category = "bank",
                        storedQty = ref or 0,
                        reason = string.format("Bank snapshot mismatch across stores (Wealth=%s, Host=%s, Inventory=%s) - open Bank and click Sync to verify live slots",
                            tostring(wq or "-"), tostring(hq or "-"), tostring(iq or "-")),
                    })
                end
            end
        end

        -- 4b. [GEAR_DRIFT] Live Equipped Gear vs DB.inventory, MerchantMasterDB.chars, and DB.wealth
        if liveGearSlots > 0 and liveGear then
            local invGear = invSnap and counts(invSnap.gear) or nil
            local hostGear = hostChar and resolveNameMapToIDs(hostChar.gear) or nil
            local wealthGear = wealthCats and wealthCatToIDs(wealthCats.gear) or nil
            local gearUnion = {}
            for id in pairs(liveGear) do gearUnion[id] = true end
            for id in pairs(invGear or {}) do gearUnion[id] = true end
            for id in pairs(hostGear or {}) do gearUnion[id] = true end
            for id in pairs(wealthGear or {}) do gearUnion[id] = true end
            local gearIDsSorted = {}
            for id in pairs(gearUnion) do gearIDsSorted[#gearIDsSorted + 1] = id end
            table.sort(gearIDsSorted)
            for _, id in ipairs(gearIDsSorted) do
                local lq = liveGear[id] or 0
                local iq = invGear and (invGear[id] or 0) or nil
                local hq = hostGear and (hostGear[id] or 0) or nil
                local wq = wealthGear and (wealthGear[id] or 0) or nil
                local mismatch = (iq ~= nil and iq ~= lq) or (hq ~= nil and hq ~= lq) or (wq ~= nil and wq ~= lq)
                if mismatch then
                    local parts = {}
                    if iq ~= nil and iq ~= lq then parts[#parts + 1] = "Item Inventory=" .. tostring(iq) end
                    if hq ~= nil and hq ~= lq then parts[#parts + 1] = "Host Cache=" .. tostring(hq) end
                    if wq ~= nil and wq ~= lq then parts[#parts + 1] = "Wealth Breakdown=" .. tostring(wq) end
                    push({
                        severity = "error", code = "GEAR_DRIFT", char = char, itemID = id, name = itemNameOf(id), category = "gear",
                        liveQty = lq, storedQty = iq or wq or hq or 0,
                        reason = string.format("Equipped gear snapshot drift: live gear=%d vs %s", lq, table.concat(parts, ", ")),
                    })
                end
            end
        end

        -- 5. [STALE_LOT] & [STALE_TRANSIT]
        do
            local lotsRoot = type(root.lots) == "table" and root.lots or nil
            if lotsRoot then
                local lotCharKeys = {}
                for cKey in pairs(lotsRoot) do lotCharKeys[#lotCharKeys + 1] = cKey end
                table.sort(lotCharKeys)
                for _, cKey in ipairs(lotCharKeys) do
                    local lotsByItem = lotsRoot[cKey]
                    if type(lotsByItem) == "table" and charEconomy(cKey) == econ then
                        for id, lots in pairs(lotsByItem) do
                            local staleQty, oldestAge = 0, 0
                            if type(lots) == "table" then
                                for _, lot in ipairs(lots) do
                                    if type(lot) == "table" then
                                        local postedAt = tonumber(lot.postedAt) or 0
                                        local age = postedAt > 0 and (ts - postedAt) or 0
                                        if age > OWNED_AUCTION_TTL_SEC then
                                            staleQty = staleQty + (tonumber(lot.qty) or 0)
                                            if age > oldestAge then oldestAge = age end
                                        end
                                    end
                                end
                            end
                            if staleQty > 0 then
                                push({
                                    severity = "warn", code = "STALE_LOT", char = cKey, itemID = tonumber(id), name = itemNameOf(id), category = "listed",
                                    storedQty = staleQty,
                                    reason = string.format("Open AH lot on %s (%dx) posted %dh ago exceeds 52h max auction TTL - likely expired/sold offline and double-counted",
                                        shortPlayerName(cKey, hostChars), staleQty, math.floor(oldestAge / 3600)),
                                })
                            end
                        end
                    end
                end
            end
        end
        do
            local ownedRoot = type(root.ownedAuctions) == "table" and root.ownedAuctions or nil
            if ownedRoot then
                local staleOwnedKeys = {}
                for cKey in pairs(ownedRoot) do staleOwnedKeys[#staleOwnedKeys + 1] = cKey end
                table.sort(staleOwnedKeys)
                for _, cKey in ipairs(staleOwnedKeys) do
                    local oa = ownedRoot[cKey]
                    if type(oa) == "table" then
                        local oaEcon = (type(oa.econ) == "string" and oa.econ ~= "") and oa.econ or charEconomy(cKey)
                        local upd = tonumber(oa.updatedAt) or 0
                        if oaEcon == econ and upd > 0 and (ts - upd) > OWNED_AUCTION_TTL_SEC then
                            local totalUnits = 0
                            for _, q in pairs(type(oa.active) == "table" and oa.active or {}) do totalUnits = totalUnits + (tonumber(q) or 0) end
                            for _, q in pairs(type(oa.soldPending) == "table" and oa.soldPending or {}) do totalUnits = totalUnits + (tonumber(q) or 0) end
                            if totalUnits > 0 then
                                push({
                                    severity = "warn", code = "STALE_OWNED_AH", char = cKey, category = "listed",
                                    storedQty = totalUnits,
                                    reason = string.format("Owned AH snapshot on %s (%dx) is %dh old (>52h TTL) and ignored - visit AH or click Sync to clear",
                                        shortPlayerName(cKey, hostChars), totalUnits, math.floor((ts - upd) / 3600)),
                                })
                            end
                        end
                    end
                end
            end
        end
        local matchesTransitChar = buildTransitAliasMatcher(root, char)
        for _, tr in ipairs(type(root.inTransitMail) == "table" and root.inTransitMail or {}) do
            if type(tr) == "table" and (not tr.econ or tr.econ == econ) then
                local expired = (tonumber(tr.expiresAt) or 0) <= ts
                local stuckAfterMail = isTransitStuckAfterMail(tr, invSnap, matchesTransitChar)
                if expired or stuckAfterMail then
                    for id, qty in pairs(type(tr.items) == "table" and tr.items or {}) do
                        if (tonumber(qty) or 0) > 0 then
                            local stillInMail = invSnap and type(invSnap.mail) == "table" and (tonumber(invSnap.mail[tonumber(id)]) or 0) > 0
                            if expired or not stillInMail then
                                push({
                                    severity = "warn", code = "STALE_TRANSIT", char = tr.toChar, itemID = tonumber(id), name = itemNameOf(id), category = "mail",
                                    storedQty = tonumber(qty) or 0,
                                    reason = expired and string.format("Expired in-transit mail (%dx) still counted in Transit", tonumber(qty) or 0)
                                        or string.format("Stuck in-transit mail (%dx to %s) after mailbox was already checked - double-counted in Transit + Bags",
                                            tonumber(qty) or 0, shortPlayerName(tr.toChar, hostChars)),
                                })
                            end
                        end
                    end
                end
            end
        end

        -- 5b. [MAILBOX_OVERFLOW] check across characters in this economy
        do
            local ovSeen = {}
            local function checkOverflowChar(cKey)
                if type(cKey) ~= "string" or cKey == "" or ovSeen[cKey] then return end
                ovSeen[cKey] = true
                local invC = (type(root.inventory) == "table" and type(root.inventory[cKey]) == "table") and root.inventory[cKey] or nil
                if invC and invC.mailPaginated == true then
                    local vis = tonumber(invC.mailVisible) or 0
                    local tot = tonumber(invC.mailTotal) or vis
                    push({
                        severity = "warn", code = "MAILBOX_OVERFLOW", char = cKey, itemID = 0,
                        name = "Mailbox Overflow", category = "mail",
                        liveQty = vis, storedQty = tot,
                        reason = string.format("Mailbox overflow (%d/%d shown) on %s - collect mail to reveal hidden items; basis auto-reconciliation paused",
                            vis, tot, shortPlayerName(cKey, hostChars)),
                    })
                end
            end
            checkOverflowChar(char)
            local ovCtx = Inventory.PrepareBreakdownContext(econ, ts)
            for _, ce in ipairs(ovCtx.charEntries or {}) do
                checkOverflowChar(ce.char)
            end
        end

        -- 6. [BASIS_EXCESS] / [BASIS_DEFICIT] & [DUP_LEDGER] / [BLANK_ITEM]
        local basisDiffs = computeBasisDiffs(root, char, econ, ts, liveBags, liveBagSlots, bankOpen, liveBank, liveBoundBags, liveBoundBank, push)

        if store and store.IterDays and store.DayKey then
            local fromDay = store.DayKey(ts - 30 * 86400)
            local toDay = store.DayKey(ts)
            local recentBySig = {}
            local blankFindings = {}
            store.IterDays(nil, nil, function(day, dayRows)
                local inDupWindow = (day >= fromDay and day <= toDay)
                for idx, r in ipairs(dayRows or {}) do
                    if type(r) == "table" and (r.econ == econ or charEconomy(r.char) == econ) then
                        local numID = tonumber(r.itemID) or 0
                        if inDupWindow and r.type ~= "ADJUST" and r.type ~= "MAIL_ITEM" and numID > 0 then
                            local e = type(r.extra) == "table" and r.extra or {}
                            local cp = tostring(e.buyer or e.seller or e.counterparty or "")
                            local sig = table.concat({ tostring(r.char), tostring(r.type), tostring(r.itemID), tostring(r.qty), tostring(r.total), cp, tostring(e.direction or ""), tostring(e.serviceRole or "") }, "|")
                            local prev = recentBySig[sig]
                            local rTime = tonumber(r.time) or 0
                            if prev and math.abs(rTime - prev.time) <= 10 then
                                local suspicious = (e.tsmCatchup or prev.tsmCatchup or e.offlineInvoice or prev.offlineInvoice or e.mailFallback or prev.mailFallback) ~= nil
                                    or (rTime == prev.time and (tonumber(r.total) or 0) ~= 0)
                                if suspicious then
                                    local eid = store.EventID and store.EventID(r, day, idx) or (day .. ":" .. tostring(idx))
                                    push({
                                        severity = "warn", code = "DUP_LEDGER", char = r.char, itemID = numID, name = itemNameOf(numID), category = "ledger",
                                        storedQty = tonumber(r.qty) or 0,
                                        reason = string.format("Suspected duplicate %s posting (%dx, %dc within %ds; eids %s & %s) - likely live capture + TSM catchup/mail fallback overlap",
                                            tostring(r.type), tonumber(r.qty) or 0, tonumber(r.total) or 0, math.abs(rTime - prev.time), tostring(prev.eid), tostring(eid)),
                                    })
                                end
                            end
                            recentBySig[sig] = {
                                time = rTime,
                                eid = store.EventID and store.EventID(r, day, idx) or (day .. ":" .. tostring(idx)),
                                tsmCatchup = e.tsmCatchup,
                                offlineInvoice = e.offlineInvoice,
                                mailFallback = e.mailFallback,
                            }
                        elseif (r.type == "AH_SELL" or r.type == "COD_SELL" or r.type == "AH_BUY") and numID <= 0 then
                            local e = type(r.extra) == "table" and r.extra or {}
                            local eid = store.EventID and store.EventID(r, day, idx) or (day .. ":" .. tostring(idx))
                            local gross = tonumber(e.gross) or math.abs(tonumber(r.total) or 0)
                            local buyerStr = (type(e.buyer) == "string" and e.buyer ~= "") and (" buyer=" .. e.buyer) or ""
                            local rawName = (type(e.name) == "string" and e.name ~= "") and e.name or ""
                            local nameNote = rawName ~= "" and (" name=\"" .. rawName .. "\"") or ""
                            blankFindings[#blankFindings + 1] = {
                                severity = "warn", code = "BLANK_ITEM", char = r.char, itemID = 0, eid = eid, day = day,
                                name = rawName ~= "" and rawName or "Unknown Item",
                                rawName = rawName ~= "" and rawName or nil,
                                category = "ledger",
                                storedQty = tonumber(r.qty) or 0,
                                reason = string.format("Blank itemID on %s (%s on %s, %s, %dx, %.2fg%s%s) - Click row in Ledger -> Set Item or /mm fixitem %s <itemLink>",
                                    tostring(r.type), tostring(eid), tostring(day), shortPlayerName(r.char, hostChars),
                                    tonumber(r.qty) or 0, gross / 10000, buyerStr, nameNote, tostring(eid)),
                            }
                        end
                    end
                end
            end)
            for _, bf in ipairs(blankFindings) do push(bf) end
        end

        local bankStatus = bankOpen and "OPEN (live bank containers verified)"
            or "CLOSED (bank snapshot preserved - open Bank to verify bank slots)"
        local report = {
            at = ts,
            char = char,
            econ = econ,
            bankOpen = bankOpen,
            bankStatus = bankStatus,
            summary = summary,
            findings = findings,
            basisDiffs = basisDiffs,
            liveBags = liveBags,
            liveBank = liveBank,
        }
        report.text = formatReportText(report)
        return report
    end

    local function cleanupAliasChars(root, hostDB, char, econ)
        local removed = {}
        local hostChars = type(hostDB.chars) == "table" and hostDB.chars or {}
        local allKeys = {}
        for k in pairs(type(root.snaps) == "table" and root.snaps or {}) do if type(k) == "string" and not k:match("^%d%d%d%d%-%d%d%-%d%d$") then allKeys[k] = true end end
        for k in pairs(type(root.wealth) == "table" and root.wealth or {}) do if type(k) == "string" then allKeys[k] = true end end
        for k in pairs(type(root.inventory) == "table" and root.inventory or {}) do if type(k) == "string" then allKeys[k] = true end end
        for k in pairs(type(root.lots) == "table" and root.lots or {}) do if type(k) == "string" then allKeys[k] = true end end
        for k in pairs(type(root.ownedAuctions) == "table" and root.ownedAuctions or {}) do if type(k) == "string" then allKeys[k] = true end end
        for k in pairs(hostChars) do if type(k) == "string" then allKeys[k] = true end end

        local targetShort = shortPlayerName(char, hostChars):lower()
        local hasRealNH = char ~= "Normal-Horde-Forever-Player" and econ == "Normal-Horde"
        if not hasRealNH then
            for k in pairs(allKeys) do
                if k ~= "Normal-Horde-Forever-Player" and charEconomy(k) == "Normal-Horde" then hasRealNH = true; break end
            end
        end

        local function purgeKey(k)
            if type(root.snaps) == "table" then root.snaps[k] = nil end
            if type(root.wealth) == "table" then root.wealth[k] = nil end
            if type(root.inventory) == "table" then root.inventory[k] = nil end
            if type(root.lots) == "table" then root.lots[k] = nil end
            if type(root.ownedAuctions) == "table" then root.ownedAuctions[k] = nil end
            if type(hostDB.chars) == "table" then hostDB.chars[k] = nil end
            if type(root.stats) == "table" and type(root.stats.chars) == "table" then root.stats.chars[k] = nil end
        end

        if allKeys["Normal-Horde-Forever-Player"] and hasRealNH and char ~= "Normal-Horde-Forever-Player" then
            purgeKey("Normal-Horde-Forever-Player")
            removed[#removed + 1] = "Normal-Horde-Forever-Player"
            allKeys["Normal-Horde-Forever-Player"] = nil
        end

        local store = ns.Store
        local targetHost = type(hostChars[char]) == "table" and hostChars[char] or nil
        local targetGuid = targetHost and safe(targetHost.guid) and type(targetHost.guid) == "string" and targetHost.guid ~= "" and targetHost.guid or nil
        local aliases = {}
        for k in pairs(allKeys) do
            if k ~= char and charEconomy(k) == econ and shortPlayerName(k, hostChars):lower() == targetShort then
                local declined = store and type(store.IsCharMergeDeclined) == "function" and store.IsCharMergeDeclined(k)
                local otherHost = type(hostChars[k]) == "table" and hostChars[k] or nil
                local otherGuid = otherHost and safe(otherHost.guid) and type(otherHost.guid) == "string" and otherHost.guid ~= "" and otherHost.guid or nil
                local distinctGuid = (targetGuid ~= nil and otherGuid ~= nil and targetGuid ~= otherGuid)
                if not declined and not distinctGuid then
                    aliases[#aliases + 1] = k
                end
            end
        end
        table.sort(aliases)
        for _, otherKey in ipairs(aliases) do
            if store and type(store.MergeCharKey) == "function" then
                local okM = store.MergeCharKey(otherKey, char, hostChars)
                if okM == true then
                    removed[#removed + 1] = otherKey
                end
            else
                if type(root.snaps) == "table" and type(root.snaps[otherKey]) == "table" then
                    local dstSnaps = ensure(ensure(root, "snaps"), char)
                    for day, snap in pairs(root.snaps[otherKey]) do
                        if dstSnaps[day] == nil then dstSnaps[day] = snap end
                    end
                end
                if type(root.lots) == "table" and type(root.lots[otherKey]) == "table" then
                    local dstCharLots = ensure(ensure(root, "lots"), char)
                    for itemID, lots in pairs(root.lots[otherKey]) do
                        if type(lots) == "table" then
                            if type(dstCharLots[itemID]) ~= "table" then
                                dstCharLots[itemID] = lots
                            else
                                local seenAuction, seenSig = {}, {}
                                for _, l in ipairs(dstCharLots[itemID]) do
                                    if type(l) == "table" then
                                        if l.auctionID then seenAuction[l.auctionID] = true end
                                        seenSig[tostring(l.postedAt or 0) .. "|" .. tostring(l.qty or 0) .. "|" .. tostring(l.unit or 0)] = true
                                    end
                                end
                                for _, l in ipairs(lots) do
                                    if type(l) == "table" then
                                        local sig = tostring(l.postedAt or 0) .. "|" .. tostring(l.qty or 0) .. "|" .. tostring(l.unit or 0)
                                        if (not l.auctionID or not seenAuction[l.auctionID]) and not seenSig[sig] then
                                            dstCharLots[itemID][#dstCharLots[itemID] + 1] = l
                                            if l.auctionID then seenAuction[l.auctionID] = true end
                                            seenSig[sig] = true
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
                if type(root.ownedAuctions) == "table" and type(root.ownedAuctions[otherKey]) == "table" then
                    local dstOwned = root.ownedAuctions[char]
                    local srcOwned = root.ownedAuctions[otherKey]
                    if type(dstOwned) ~= "table" or (tonumber(srcOwned.updatedAt) or 0) > (tonumber(dstOwned.updatedAt) or 0) then
                        root.ownedAuctions[char] = srcOwned
                    end
                end
                purgeKey(otherKey)
                removed[#removed + 1] = otherKey
            end
        end
        return removed
    end

    function Inventory.SyncPortfolio(opts)
        if not writable() then return { ok = false, err = "store is read-only" } end
        opts = opts or {}
        local store = ns.Store
        local root = db()
        local hostDB = type(_G.MerchantMasterDB) == "table" and _G.MerchantMasterDB or {}
        local curChar, curEcon = "Normal-Horde-Forever-Player", "Normal-Horde"
        if store and store.CurrentCharAndEcon then curChar, curEcon = store.CurrentCharAndEcon() end
        local char = opts.char or curChar
        local isCurrentChar = (char == curChar)
        local econ = opts.econ or (isCurrentChar and curEcon) or charEconomy(char) or curEcon
        local ts = tonumber(opts.now) or now()
        local bankOpen
        if opts.bankOpen ~= nil then bankOpen = (opts.bankOpen == true) elseif isCurrentChar then bankOpen = Inventory.IsBankOpen() else bankOpen = false end

        -- Single upfront live scan reused across before, Steps 1-2, basisDiffs, and after
        local bagNames, boundBagNames, effLiveBags, effLiveBoundBags, effLiveBagSlots, bagInc = nil, nil, nil, nil, 0, false
        if type(opts.liveBags) == "table" then
            effLiveBags, effLiveBoundBags, effLiveBagSlots = counts(opts.liveBags), counts(opts.liveBoundBags), 1
        elseif isCurrentChar then
            bagNames, boundBagNames, effLiveBags, effLiveBoundBags, effLiveBagSlots, bagInc = scanLiveBagsByName()
            if effLiveBagSlots <= 0 or bagInc then
                effLiveBags, effLiveBoundBags, effLiveBagSlots = nil, nil, 0
            end
        end
        local bankNames, boundBankNames, effLiveBank, effLiveBoundBank, effLiveBankSlots, bankInc = nil, nil, nil, nil, 0, false
        local bankUnreadable = false
        local bankOfflineSkip = false
        if bankOpen then
            if type(opts.liveBank) == "table" then
                effLiveBank, effLiveBoundBank, effLiveBankSlots = counts(opts.liveBank), counts(opts.liveBoundBank), 1
            elseif isCurrentChar then
                bankNames, boundBankNames, effLiveBank, effLiveBoundBank, effLiveBankSlots, bankInc = scanLiveBankByName()
                if effLiveBankSlots <= 0 or bankInc then
                    effLiveBank, effLiveBoundBank, effLiveBankSlots = nil, nil, 0
                    bankOpen = false
                    bankUnreadable = true
                end
            else
                bankOpen = false
                bankOfflineSkip = true
            end
        end
        local liveGear, liveGearSlots = nil, 0
        if type(opts.liveGear) == "table" or isCurrentChar then
            liveGear, liveGearSlots = scanLiveGearByID(opts)
        end
        local effLiveGear = (liveGearSlots > 0 and liveGear) or nil

        local analyzeArgs = {
            char = char, econ = econ, bankOpen = bankOpen, now = ts,
            liveBags = effLiveBags, liveBoundBags = effLiveBoundBags, _skipLiveBagScan = true,
            liveBank = effLiveBank, liveBoundBank = effLiveBoundBank, _skipLiveBankScan = true,
            liveGear = effLiveGear, _skipLiveGearScan = true,
        }
        local before = Inventory.AnalyzePortfolio(analyzeArgs)
        local actions = {}

        -- 0. Migrate any unambiguous legacy single-word Forever character keys across LedgerDB & hostDB
        local mMap = nil
        if store and store.MigrateForeverSurnames then
            local mCnt
            mCnt, mMap = store.MigrateForeverSurnames(type(hostDB.chars) == "table" and hostDB.chars or nil, char)
            if (tonumber(mCnt) or 0) > 0 then
                actions[#actions + 1] = string.format("Migrated %d legacy single-word Forever character key(s)", mCnt)
            end
        end

        -- 0b. Auto-repair BLANK_ITEM rows (itemID <= 0) reusing before.findings in a single batched replay
        if store and store.ResolveItemIDByName and (store.CorrectBatch or store.Correct) then
            local blankEdits = {}
            for _, f in ipairs(before.findings or {}) do
                if f.code == "BLANK_ITEM" and f.eid and type(f.rawName) == "string" and f.rawName ~= "" then
                    local fChar = (type(mMap) == "table" and mMap[f.char]) or f.char
                    local resolvedID = store.ResolveItemIDByName(fChar, f.rawName)
                    if resolvedID and resolvedID > 0 then
                        blankEdits[#blankEdits + 1] = { eid = f.eid, correction = { action = "edit", itemID = resolvedID } }
                    end
                end
            end
            local repairedBlank = 0
            if #blankEdits > 0 then
                if store.CorrectBatch then
                    local res = store.CorrectBatch(blankEdits)
                    if res and res.ok then repairedBlank = tonumber(res.repaired) or 0 end
                else
                    for _, edit in ipairs(blankEdits) do
                        local res = store.Correct(edit.eid, edit.correction)
                        if res and res.ok then repairedBlank = repairedBlank + 1 end
                    end
                end
            end
            if repairedBlank > 0 then
                actions[#actions + 1] = string.format("Auto-repaired %d blank-item ledger row(s) by item name", repairedBlank)
            end
        end

        -- 1. Authoritative live bag (+ gear) rescan into both DB.inventory and MerchantMasterDB.chars
        local h = host
        local hostChar = (h and h.app and h.app.charKey == char and type(h.app.char) == "table" and h.app.char)
            or (type(hostDB.chars) == "table" and type(hostDB.chars[char]) == "table" and hostDB.chars[char]) or nil
        local function syncHostGear()
            if type(hostChar) ~= "table" or liveGearSlots <= 0 then return end
            if type(opts.liveGear) == "table" then
                local g = {}
                for id, q in pairs(liveGear or {}) do
                    if q > 0 then local nm = itemNameOf(id); g[nm] = (g[nm] or 0) + q end
                end
                hostChar.gear = g
            elseif isCurrentChar and h and h.app and h.app.scanGear then
                pcall(h.app.scanGear)
            end
        end
        if type(opts.liveBags) == "table" then
            Inventory.ScanCurrentChar({ char = char, econ = econ, bags = effLiveBags, boundBags = effLiveBoundBags or {}, gear = liveGear, skipGear = (liveGearSlots == 0) })
            syncHostGear()
            actions[#actions + 1] = liveGearSlots > 0 and "Rescanned live bags and gear into DB.inventory" or "Rescanned live bags into DB.inventory"
        elseif isCurrentChar then
            if effLiveBagSlots > 0 and effLiveBags then
                Inventory.ScanCurrentChar({ char = char, econ = econ, bags = effLiveBags, boundBags = effLiveBoundBags or {}, gear = liveGear, skipGear = (liveGearSlots == 0) })
                if type(hostChar) == "table" then
                    hostChar.bags = bagNames
                    hostChar.boundBags = boundBagNames
                    syncHostGear()
                    if h and h.app then
                        h.app.bagCountsDirty = true
                        h.app.ownershipRev = (h.app.ownershipRev or 0) + 1
                    end
                end
                actions[#actions + 1] = "Rescanned live bags and gear"
            elseif liveGearSlots > 0 and liveGear then
                local inv = ensure(root, "inventory")
                local snap = type(inv[char]) == "table" and inv[char] or { econ = econ, bags = {}, bank = {}, mail = {}, gear = {}, boundBags = {}, boundBank = {} }
                snap.gear = counts(liveGear); snap.updatedAt = ts; inv[char] = snap
                syncHostGear()
                actions[#actions + 1] = "Rescanned live equipped gear"
            end
        elseif liveGearSlots > 0 and liveGear then
            local inv = ensure(root, "inventory")
            local snap = type(inv[char]) == "table" and inv[char] or { econ = econ, bags = {}, bank = {}, mail = {}, gear = {}, boundBags = {}, boundBank = {} }
            snap.gear = counts(liveGear); snap.updatedAt = ts; inv[char] = snap
            syncHostGear()
            actions[#actions + 1] = "Updated equipped gear snapshot"
        end

        -- 2. Live bank rescan ONLY when bank is verified open (NEVER wipe when closed!)
        if bankOpen then
            if type(opts.liveBank) == "table" then
                local inv = ensure(root, "inventory")
                local snap = type(inv[char]) == "table" and inv[char] or { econ = econ, bags = {}, mail = {}, gear = {}, boundBags = {}, boundBank = {} }
                snap.bank = counts(effLiveBank)
                snap.boundBank = counts(effLiveBoundBank)
                snap.bankAt = ts; snap.updatedAt = ts; snap.econ = econ
                inv[char] = snap
                actions[#actions + 1] = "Rescanned live bank (Bank Open)"
            elseif isCurrentChar and effLiveBankSlots > 0 and effLiveBank then
                local inv = ensure(root, "inventory")
                local snap = type(inv[char]) == "table" and inv[char] or { econ = econ, bags = {}, mail = {}, gear = {}, boundBags = {}, boundBank = {} }
                snap.bank = effLiveBank
                snap.boundBank = effLiveBoundBank or {}
                snap.bankAt = ts; snap.updatedAt = ts; snap.econ = econ
                inv[char] = snap
                if type(hostChar) == "table" then
                    hostChar.bank = bankNames
                    hostChar.boundBank = boundBankNames
                    if h and h.app then h.app.ownershipRev = (h.app.ownershipRev or 0) + 1 end
                end
                actions[#actions + 1] = "Rescanned live bank (Bank Open)"
            end
        elseif bankUnreadable then
            actions[#actions + 1] = "Preserved stored bank snapshot (bank slots unreadable)"
        elseif bankOfflineSkip then
            actions[#actions + 1] = "Preserved stored bank snapshot (offline character)"
        else
            -- Backfill empty DB.inventory.bank from hostChar.bank without ever wiping
            local inv = ensure(root, "inventory")
            local snap = type(inv[char]) == "table" and inv[char] or nil
            if snap and (type(snap.bank) ~= "table" or next(snap.bank) == nil) and type(hostChar) == "table" and type(hostChar.bank) == "table" and next(hostChar.bank) ~= nil then
                snap.bank = resolveNameMapToIDs(hostChar.bank)
                snap.boundBank = resolveNameMapToIDs(hostChar.boundBank)
                actions[#actions + 1] = "Backfilled missing DB.inventory bank from host snapshot (Bank Closed)"
            else
                actions[#actions + 1] = "Preserved stored bank snapshot (Bank Closed)"
            end
        end

        -- 3. Remove alias/placeholder character keys and deduplicate DB.wealth + rebuild active char snapshot
        local removedAliases = cleanupAliasChars(root, hostDB, char, econ)
        if #removedAliases > 0 then
            actions[#actions + 1] = string.format("Merged and removed %d alias/placeholder character key(s): %s",
                #removedAliases, table.concat(removedAliases, ", "))
        end
        local mergedRows = 0
        for _, w in pairs(type(root.wealth) == "table" and root.wealth or {}) do
            mergedRows = mergedRows + dedupeWealthTableInPlace(w)
        end
        if mergedRows > 0 then
            actions[#actions + 1] = string.format("Merged %d duplicate Wealth Breakdown row(s)", mergedRows)
        end
        if ns.Capture and ns.Capture.QueueWealthSnapshot and h and h.app and h.app.char and h.app.charKey == char then
            ns.Capture._snapshotSignature = nil
            pcall(ns.Capture.QueueWealthSnapshot, { sync = true, force = true })
            actions[#actions + 1] = "Rebuilt authoritative wealth snapshot"
        end

        -- 4. Prune expired/stuck inTransitMail and >52h stale open AH lots
        if opts.pruneTransit ~= false and type(root.inTransitMail) == "table" then
            local prunedTransit = 0
            local invSnap = (type(root.inventory) == "table" and type(root.inventory[char]) == "table") and root.inventory[char] or nil
            local matchesTransitChar = buildTransitAliasMatcher(root, char)
            for i = #root.inTransitMail, 1, -1 do
                local tr = root.inTransitMail[i]
                local expired = type(tr) == "table" and (tonumber(tr.expiresAt) or 0) <= ts
                local stuck = isTransitStuckAfterMail(tr, invSnap, matchesTransitChar)
                if expired then
                    table.remove(root.inTransitMail, i)
                    prunedTransit = prunedTransit + 1
                elseif stuck then
                    local anyStillInMail = false
                    local clearedTakenItems = false
                    if type(tr.items) == "table" then
                        local toClear = {}
                        for id, qty in pairs(tr.items) do
                            local numQty = tonumber(qty) or 0
                            local numID = tonumber(id)
                            local stillInMail = numQty > 0 and numID and invSnap and type(invSnap.mail) == "table" and (tonumber(invSnap.mail[numID]) or 0) > 0
                            if stillInMail then
                                anyStillInMail = true
                            else
                                toClear[#toClear + 1] = id
                            end
                        end
                        for _, k in ipairs(toClear) do
                            tr.items[k] = nil
                            clearedTakenItems = true
                        end
                    end
                    if not anyStillInMail and (tonumber(tr.money) or 0) <= 0 then
                        table.remove(root.inTransitMail, i)
                        prunedTransit = prunedTransit + 1
                    elseif clearedTakenItems then
                        prunedTransit = prunedTransit + 1
                    end
                end
            end
            if prunedTransit > 0 then
                actions[#actions + 1] = string.format("Pruned %d expired/stuck in-transit mail entry(ies)", prunedTransit)
            end
        end

        local prunedLotUnits = 0
        if opts.pruneStaleLots ~= false and type(root.lots) == "table" then
            for cKey, charLots in pairs(root.lots) do
                if type(charLots) == "table" and charEconomy(cKey) == econ then
                    local charPruned = 0
                    for _, lots in pairs(charLots) do
                        if type(lots) == "table" then
                            for i = #lots, 1, -1 do
                                local lot = lots[i]
                                if type(lot) == "table" then
                                    local postedAt = tonumber(lot.postedAt) or 0
                                    if postedAt > 0 and (ts - postedAt) > OWNED_AUCTION_TTL_SEC then
                                        charPruned = charPruned + (tonumber(lot.qty) or 0)
                                        table.remove(lots, i)
                                    end
                                end
                            end
                        end
                    end
                    if charPruned > 0 then
                        prunedLotUnits = prunedLotUnits + charPruned
                        if store and store.UpdateTodayListedSnap then store.UpdateTodayListedSnap(cKey) end
                    end
                end
            end
            if prunedLotUnits > 0 then
                actions[#actions + 1] = string.format("Pruned %d stale open AH lot unit(s) older than 52h", prunedLotUnits)
            end
        end

        if opts.pruneStaleOwnedAuctions ~= false and opts.pruneStaleLots ~= false and type(root.ownedAuctions) == "table" then
            local prunedOwnedChars = 0
            local toPrune = {}
            for cKey, oa in pairs(root.ownedAuctions) do
                if type(oa) == "table" then
                    local oaEcon = (type(oa.econ) == "string" and oa.econ ~= "") and oa.econ or charEconomy(cKey)
                    if oaEcon == econ and not isOwnedAuctionValid(oa, ts) then
                        toPrune[#toPrune + 1] = cKey
                    end
                else
                    toPrune[#toPrune + 1] = cKey
                end
            end
            for _, cKey in ipairs(toPrune) do
                root.ownedAuctions[cKey] = nil
                prunedOwnedChars = prunedOwnedChars + 1
            end
            if prunedOwnedChars > 0 then
                actions[#actions + 1] = string.format("Pruned %d expired owned AH snapshot(s) older than 52h", prunedOwnedChars)
            end
        end

        -- 5. Optional basis qty alignment (preserves avg unit cost, never deletes trade history)
        local basisAdjusted = 0
        if opts.reconcileBasis == true then
            local hostCharsMap = type(hostDB.chars) == "table" and hostDB.chars or {}
            local function charHasBankKnowledge(cKey)
                if cKey == char and bankOpen then return true end
                local invC = (type(root.inventory) == "table" and type(root.inventory[cKey]) == "table") and root.inventory[cKey] or nil
                if invC and (tonumber(invC.bankAt) or 0) > 0 then return true end
                local hc = type(hostCharsMap[cKey]) == "table" and hostCharsMap[cKey] or nil
                if hc and type(hc.bank) == "table" and next(hc.bank) ~= nil then return true end
                return false
            end
            local hasBankKnowledge = charHasBankKnowledge(char)
            local missingBankChar = not hasBankKnowledge and char or nil
            local paginatedChar, paginatedVis, paginatedTot = nil, 0, 0
            local function checkPaginated(cKey)
                if paginatedChar or type(cKey) ~= "string" or cKey == "" then return end
                local invC = (type(root.inventory) == "table" and type(root.inventory[cKey]) == "table") and root.inventory[cKey] or nil
                if invC and invC.mailPaginated == true then
                    paginatedChar = cKey
                    paginatedVis = tonumber(invC.mailVisible) or 0
                    paginatedTot = tonumber(invC.mailTotal) or paginatedVis
                end
            end
            checkPaginated(char)
            local econCtx = Inventory.PrepareBreakdownContext(econ, ts)
            for _, ce in ipairs(econCtx.charEntries or {}) do
                if ce.char then
                    checkPaginated(ce.char)
                    if hasBankKnowledge and ce.char ~= char and not charHasBankKnowledge(ce.char) then
                        hasBankKnowledge = false
                        missingBankChar = ce.char
                    end
                end
            end
            if paginatedChar then
                actions[#actions + 1] = string.format("Skipped basis qty alignment (mailbox overflow %d/%d shown on %s - collect mail first so hidden mail stock is not written off)",
                    paginatedVis, paginatedTot, tostring(paginatedChar))
            elseif not hasBankKnowledge then
                if missingBankChar and missingBankChar ~= char then
                    actions[#actions + 1] = string.format("Skipped basis qty alignment (open Bank once on %s first so economy bank stock is known)", tostring(missingBankChar))
                else
                    actions[#actions + 1] = "Skipped basis qty alignment (open Bank once first so bank stock is known)"
                end
            else
                local econBasis = (type(root.basis) == "table" and type(root.basis[econ]) == "table") and root.basis[econ] or {}
                local postBasisDiffs = computeBasisDiffs(root, char, econ, ts, effLiveBags or {}, effLiveBagSlots, bankOpen, effLiveBank, effLiveBoundBags, effLiveBoundBank, nil)
                for id, diff in pairs(postBasisDiffs or {}) do
                    local b = type(econBasis[id]) == "table" and econBasis[id] or nil
                    if b and (tonumber(b.qty) or 0) > diff.physQty then
                        local drop = (tonumber(b.qty) or 0) - diff.physQty
                        if drop > 0 then
                            if store and type(store.ConsumeBasis) == "function" then
                                store.ConsumeBasis(econ, id, drop, { time = ts, portfolioSync = true, suppressChanged = true })
                            else
                                local savedAvg = tonumber(b.avg) or 0
                                local costRemoved = math.floor(drop * savedAvg + 0.5)
                                b.qty = diff.physQty
                                b.avg = b.qty > 0 and savedAvg or 0
                                if b.qty <= 0 then b.src = nil end
                                local dePool = type(root.deOriginPool) == "table" and type(root.deOriginPool[econ]) == "table" and root.deOriginPool[econ][id] or nil
                                if type(dePool) == "table" and b.qty <= 0 then
                                    root.deOriginPool[econ][id] = nil
                                end
                                root.basisEvents = type(root.basisEvents) == "table" and root.basisEvents or {}
                                root.stats = type(root.stats) == "table" and root.stats or {}
                                root.stats.nextReplayOrder = (tonumber(root.stats.nextReplayOrder) or 0) + 1
                                root.basisEvents[#root.basisEvents + 1] = {
                                    time = ts,
                                    econ = econ,
                                    itemID = id,
                                    qty = -drop,
                                    paid = -costRemoved,
                                    known = drop,
                                    order = root.stats.nextReplayOrder,
                                    portfolioSync = true,
                                }
                            end
                            basisAdjusted = basisAdjusted + 1
                        end
                    end
                end
                if basisAdjusted > 0 then
                    actions[#actions + 1] = string.format("Aligned ledger basis qty on %d item(s) (preserved unit avg cost)", basisAdjusted)
                end
            end
        end

        Inventory.version = Inventory.version + 1
        notifyOwnershipChange("ownership")
        if store then
            store.version = (store.version or 1) + 1
            if basisAdjusted > 0 or prunedLotUnits > 0 then
                store.accountingVersion = (store.accountingVersion or 1) + 1
                store._trackedAccountingVersion = store.accountingVersion
            end
        end
        if ns.Model and ns.Model.Invalidate then ns.Model.Invalidate() end
        analyzeArgs.bankOpen = bankOpen
        local after = Inventory.AnalyzePortfolio(analyzeArgs)

        local stats = ensure(root, "stats")
        local auditLog = ensure(stats, "portfolioAuditLog")
        local auditEntry = {
            at = ts,
            char = char,
            econ = econ,
            bankOpen = bankOpen,
            reconcileBasis = opts.reconcileBasis == true,
            beforeIssues = before.summary.totalIssues,
            afterIssues = after.summary.totalIssues,
            mergedRows = mergedRows,
            removedAliases = removedAliases,
            basisAdjusted = basisAdjusted,
            actions = actions,
        }
        auditLog[#auditLog + 1] = auditEntry
        while #auditLog > 25 do table.remove(auditLog, 1) end

        local summaryLines = {
            string.format("Sync Complete (%s)  |  Issues: %d -> %d", bankOpen and "Bank Open" or "Bank Closed", before.summary.totalIssues, after.summary.totalIssues),
            "Actions taken:",
        }
        for _, a in ipairs(actions) do summaryLines[#summaryLines + 1] = "  - " .. a end
        summaryLines[#summaryLines + 1] = ""
        summaryLines[#summaryLines + 1] = after.text

        return {
            ok = true,
            before = before,
            after = after,
            actions = actions,
            auditEntry = auditEntry,
            summaryText = table.concat(summaryLines, "\n"),
        }
    end
end

return Inventory

