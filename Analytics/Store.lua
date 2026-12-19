local addonName, host = ...
host.Analytics = host.Analytics or {}
local ns = host.Analytics
_G.MerchantMasterAnalytics = ns
local function H()
    return host
end

local Store = {}; ns.Store = Store; Store.version = 1; Store.accountingVersion = 1; Store.ahSalesVersion = 1; Store.ahLedgerVersion = 1; Store.craftYieldVersion = 1; Store.craftYieldResetVersion = 1; Store.craftYieldLog = {}; Store._trackedAccountingVersion = 1
local ahOutcomeTypes = { AH_SELL = true, AH_EXPIRE = true, AH_POST = true, AH_CANCEL = true }
Store.ARCHIVE_DAY="1970-01-01"
local function secret(v)
    return (_G.issecretvalue and _G.issecretvalue(v)) or (type(v)=="table" and _G.issecrettable and _G.issecrettable(v))
end
local function nowSec()
    local t; if _G.time then t=_G.time() elseif os and os.time then t=os.time() end
    if secret(t) then return 0 end; return tonumber(t) or 0
end
local function fmtDate(fmt, t)
    local df=_G.date or (os and os.date); local value=df and df(fmt,t)
    return not secret(value) and value or "1970-01-01"
end
local DB
local UNPACKED_CACHE_MAX = 24
local unpackedCache = {}
local unpackedCacheCount = 0
local unpackedCacheClock = 0
local lastSurnameMigrationKey = nil
local charRowCountCache = nil
local liveCustody = {}
local liveServiceGroups = {}
local personalEquip = {
    refCache = {},
    dayVers = {},
    ahTypes = { AH_BUY = true, AH_SELL = true, AH_POST = true, AH_CANCEL = true, AH_EXPIRE = true },
    extraKeys = {
        eid = true, tsm = true, serviceRole = true, est = true,
        gross = true, fee = true, deposit = true, depositReturned = true,
        depLost = true, saleAt = true, link = true, itemLink = true,
        name = true, variant = true, baseName = true,
    },
    topKeys = {
        time = true, char = true, econ = true, type = true,
        itemID = true, qty = true, unit = true, total = true,
        item = true, link = true, eid = true,
    },
}
local LOT_EXPIRY_TTL_SEC = 52 * 3600
local RET_POOL_TTL_SEC = 14 * 86400
local function isLotExpired(lot, nowTs)
    if type(lot) ~= "table" then return true end
    local postedAt = tonumber(lot.postedAt) or 0
    if postedAt <= 0 then return false end
    local ts = nowTs or Store.Now()
    return ts > 0 and (ts - postedAt) > LOT_EXPIRY_TTL_SEC
end
local function pruneRetPool(pool, refTime)
    if type(pool) ~= "table" then return end
    local ts = tonumber(refTime) or Store.Now()
    if type(ts) ~= "number" or ts ~= ts or ts == math.huge or ts == -math.huge or ts <= 0 then return end
    local cutoff = ts - RET_POOL_TTL_SEC
    for i = #pool, 1, -1 do
        local entry = pool[i]
        local at = type(entry) == "table" and tonumber(entry.at) or 0
        local eq = type(entry) == "table" and tonumber(entry.qty) or 0
        if type(entry) ~= "table" or eq ~= eq or eq == math.huge or eq == -math.huge or eq <= 0 or (at == at and at ~= math.huge and at > 0 and at < cutoff) then
            table.remove(pool, i)
        end
    end
end
local function stripZeroOriginPool(poolRoot)
    if type(poolRoot) ~= "table" then return end
    for econKey, byItem in pairs(poolRoot) do
        if type(byItem) == "table" then
            for itemID, list in pairs(byItem) do
                if type(list) == "table" then
                    local kept = {}
                    for _, entry in ipairs(list) do
                        if type(entry) == "table" and (tonumber(entry.srcItemID) or 0) > 0 and (tonumber(entry.qty) or 0) > 1e-9 then
                            kept[#kept + 1] = entry
                        end
                    end
                    byItem[itemID] = #kept > 0 and kept or nil
                else
                    byItem[itemID] = nil
                end
            end
            if next(byItem) == nil then
                poolRoot[econKey] = nil
            end
        end
    end
end
local function clearUnpackedCache(day)
    if day ~= nil then
        if unpackedCache[day] ~= nil then
            unpackedCache[day] = nil
            unpackedCacheCount = unpackedCacheCount - 1
        end
    else
        unpackedCache = {}
        unpackedCacheCount = 0
        unpackedCacheClock = 0
    end
end
Store.ClearUnpackedCache = clearUnpackedCache
local function finite(n) return type(n)=="number" and n==n and n~=math.huge and n~=-math.huge end
local function fin(v) local n=tonumber(v); return finite(n) and n or 0 end
local suffixedNameIndex = {}
Store.suffixedNameIndex = suffixedNameIndex
function Store.IndexItemName(name, id)
    if secret(name) or secret(id) then return end
    if type(name) ~= "string" or name == "" then return end
    local numID = tonumber(id)
    if not numID or numID <= 0 then return end
    suffixedNameIndex[name] = numID
end
local floor, max, min = math.floor, math.max, math.min
local type, tostring, tonumber = type, tostring, tonumber
local strsub, strfind, tconcat = string.sub, string.find, table.concat
local function ensure(t, k)
    if type(t) ~= "table" then return {} end
    if type(t[k]) ~= "table" then t[k] = {} end
    return t[k]
end
local function mergeDayStatsChar(dstStats, srcStats)
    if type(srcStats) ~= "table" then return end
    for k, v in pairs(srcStats) do
        if k == "tiers" and type(v) == "table" then
            local dstTiers = ensure(dstStats, "tiers")
            for tier, td in pairs(v) do
                if type(td) == "table" then
                    local dt = ensure(dstTiers, tier)
                    for tk, tv in pairs(td) do
                        if type(tv) == "number" then
                            dt[tk] = (tonumber(dt[tk]) or 0) + tv
                        elseif dt[tk] == nil then
                            dt[tk] = tv
                        end
                    end
                end
            end
        elseif type(v) == "number" then
            dstStats[k] = (tonumber(dstStats[k]) or 0) + v
        elseif dstStats[k] == nil then
            dstStats[k] = v
        end
    end
end
local function copy(t)
    if type(t)~="table" then return t end
    local out={}; for k,v in pairs(t) do if k~="_lot" and k~="_day" then out[k]=copy(v) end end; return out
end
local function changed(row,kind,salesChanged)
    Store.version = Store.version + 1
    if kind~="snapshot" then
        Store.accountingVersion=Store.accountingVersion+1
        Store._trackedAccountingVersion=Store.accountingVersion
        if kind=="craft_yield" then
            Store.craftYieldVersion=(Store.craftYieldVersion or 1)+1
        end
        if salesChanged==true or (salesChanged~=false and kind~="loot" and kind~="basis" and (row==nil or ahOutcomeTypes[row.type])) then
            Store.ahSalesVersion=(Store.ahSalesVersion or 1)+1
        end
        if row and (ahOutcomeTypes[row.type] or row.type=="AH_BUY" or row.type=="TRADE_BUY" or row.type=="COD_BUY") then
            Store.ahLedgerVersion=(Store.ahLedgerVersion or 1)+1
        end
    end
    if Store._replaying or Store._suppressNotify then return end
    if Store.onChange then
        pcall(Store.onChange,row,kind or "accounting")
    elseif kind ~= "snapshot" then
        if ns.Inventory and type(ns.Inventory.NotifyOwnershipChange) == "function" then
            pcall(ns.Inventory.NotifyOwnershipChange, "ownership")
        else
            local h = H()
            if h then
                if h.StockBookModel and type(h.StockBookModel.Invalidate) == "function" then
                    pcall(h.StockBookModel.Invalidate)
                end
                if h.StockPortfolioModel and type(h.StockPortfolioModel.Invalidate) == "function" then
                    pcall(h.StockPortfolioModel.Invalidate)
                end
                if h.app and h.app._minimized and h.MinimizedBar and type(h.MinimizedBar.MarkDirty) == "function" then
                    pcall(h.MinimizedBar.MarkDirty)
                end
            end
        end
    end
end
local rollFields = { "sold", "gross", "fee", "cogs", "estUnits", "bought", "spent", "posted", "cancelled", "expired", "depLost", "looted", "dtSum", "dtUnits", "relisted", "repriced" }
Store.ROLL_FIELDS = rollFields
Store.TYPES = {}
for _, k in ipairs({ "AH_BUY", "AH_POST", "AH_SELL", "AH_CANCEL", "AH_EXPIRE", "VENDOR_BUY", "VENDOR_SELL", "CRAFT", "WRIT_TURNIN", "CRATE_TURNIN", "POUCH_MONEY", "QUEST_MONEY", "FAVOR_GAIN", "FAVOR_SPEND", "STANDING", "ADJUST" }) do Store.TYPES[k] = true end
Store.TYPE_GROUPS = {
    all = {}, buys = { AH_BUY=true, VENDOR_BUY=true }, sells = { AH_SELL=true, VENDOR_SELL=true },
    auctions = { AH_BUY=true, AH_POST=true, AH_SELL=true, AH_CANCEL=true, AH_EXPIRE=true },
    vendor = { VENDOR_BUY=true, VENDOR_SELL=true, FAVOR_SPEND=true }, loot = { LOOT=true, GATHER=true, MONEY_LOOT=true },
    craft = { CRAFT=true }, quests = { WRIT_TURNIN=true, CRATE_TURNIN=true, POUCH_MONEY=true, QUEST_MONEY=true, STANDING=true },
    favor = { CRATE_TURNIN=true, FAVOR_GAIN=true, FAVOR_SPEND=true },
}
for k in pairs(Store.TYPES) do Store.TYPE_GROUPS.all[k] = true end
for k in pairs(Store.TYPE_GROUPS.loot) do Store.TYPE_GROUPS.all[k] = true end
local buyTypes={AH_BUY=true,VENDOR_BUY=true,COD_BUY=true,TRADE_BUY=true,VENDOR_BUYBACK=true}
local sellTypes={AH_SELL=true,VENDOR_SELL=true,COD_SELL=true,TRADE_SELL=true}
for group,types in pairs({buys={"COD_BUY","TRADE_BUY","VENDOR_BUYBACK"},sells={"COD_SELL","TRADE_SELL"},
    vendor={"REPAIR","VENDOR_BUYBACK","TRAINER_FEE"},expenses={"REPAIR","POSTAGE","TRAINER_FEE"},mail={"POSTAGE","MONEY_TRANSFER","COD_BUY","COD_SELL","AH_OUTBID","MAIL_ITEM"},
    transfers={"MONEY_TRANSFER","GUILD_DEPOSIT","GUILD_WITHDRAW"},trade={"TRADE_BUY","TRADE_SELL"},craft={"DESTROY","DISENCHANT_BROKEN","DISENCHANT_RECEIVE"},other={"OTHER_INCOME","OTHER_EXPENSE","GUILD_DEPOSIT","GUILD_WITHDRAW"},auctions={"AUCTION_LOG","AH_BID","AH_OUTBID"}}) do
    for _,typ in ipairs(types) do Store.TYPES[typ]=true; Store.TYPE_GROUPS.all[typ]=true; ensure(Store.TYPE_GROUPS,group)[typ]=true end
end
function Store.MatchesTypeGroup(rowType, groupKey)
    if not groupKey or groupKey == "all" then return not not (Store.TYPE_GROUPS.all[rowType]) end
    if rowType == groupKey and Store.TYPES[rowType] then return true end
    return not not ((Store.TYPE_GROUPS[groupKey] or {})[rowType])
end
function Store.Now() return nowSec() end
function Store.DayKey(t) return fmtDate("%Y-%m-%d", t or Store.Now()) end
function Store.DeriveEcon(char, fallback)
    return type(char) == "string" and (char:match("^([^%-]+%-[^%-]+)%-") or char:match("^([^%-]+)%-")) or fallback or "Normal-Horde"
end
function Store.ExtractCharTail(charKey, hostChars)
    if type(charKey) ~= "string" or charKey == "" then return "" end
    local hc = type(hostChars) == "table" and hostChars[charKey] or nil
    if type(hc) == "table" and not secret(hc.name) and type(hc.name) == "string" and hc.name ~= "" then
        return hc.name:match("^%s*(.-)%s*$") or hc.name
    end
    local _, _, nm = charKey:match("^([^%-]+%-[^%-]+)%-([^%-]*)%-(.+)$")
    if nm and nm ~= "" then return nm:match("^%s*(.-)%s*$") or nm end
    local tail = charKey:match("%-([^%-]+)$") or charKey
    return tail:match("^%s*(.-)%s*$") or tail
end
function Store.SplitForeverName(rawName)
    if type(rawName) ~= "string" or rawName == "" then return "", false end
    local shortLow = string.lower(rawName:match("^%s*(.-)%s*$") or rawName)
    local firstW, restW = shortLow:match("^([^%s]+)%s+(.+)$")
    if firstW and restW and restW:match("%S") then
        return firstW, true
    end
    return shortLow, false
end
function Store.NormalizeCharName(name, rawRealmOpt)
    if secret(name) or type(name) ~= "string" then return "" end
    local t = name:match("^%s*(.-)%s*$")
    if not t or t == "" then return "" end
    local h = H()
    local mh = (h and h.MailHelper) or ns.MailHelper
    if mh and type(mh.NormalizeCharacterName) == "function" then
        local okN, res = pcall(mh.NormalizeCharacterName, t)
        if okN and not secret(res) and type(res) == "string" and res ~= "" then
            t = res:match("^%s*(.-)%s*$") or res
        end
    end
    local base, suffix = t:match("^(.-)%-([^%-]+)$")
    if base and base ~= "" and suffix and suffix ~= "" then
        local rawRealm
        if rawRealmOpt ~= nil then
            rawRealm = type(rawRealmOpt) == "string" and (rawRealmOpt:match("^%s*(.-)%s*$") or "") or ""
        else
            rawRealm = (_G.GetRealmName and _G.GetRealmName()) or ""
            if secret(rawRealm) or type(rawRealm) ~= "string" then rawRealm = "" end
            rawRealm = rawRealm:match("^%s*(.-)%s*$") or ""
            if rawRealm == "" and Store.CurrentCharAndEcon then
                local curChar = Store.CurrentCharAndEcon()
                if type(curChar) == "string" then
                    local _, realmPart = curChar:match("^([^%-]+%-[^%-]+)%-(.-)%-([^%-]+)$")
                    if realmPart and realmPart ~= "" then rawRealm = realmPart:match("^%s*(.-)%s*$") or "" end
                end
            end
        end
        if rawRealm ~= "" then
            local compactRealm = rawRealm:gsub("%s+", "")
            local sufLow = string.lower(suffix:match("^%s*(.-)%s*$") or "")
            local sufCompact = string.lower(suffix:gsub("%s+", ""))
            if sufLow == string.lower(rawRealm) or sufLow == string.lower(compactRealm) or sufCompact == string.lower(compactRealm) then
                t = base:match("^%s*(.-)%s*$") or base
            end
        end
    end
    return t
end
function Store.FoldForeverLegacyAliases(groups, groupMeta, twoWordByFirst, hostChars, isListMode, onFold)
    local isDeclined = type(Store.IsCharMergeDeclined) == "function" and Store.IsCharMergeDeclined or nil
    for gk, meta in pairs(groupMeta) do
        if not meta.isTwoWord and groups[gk] then
            local cands = twoWordByFirst[meta.econLow .. "|" .. meta.shortLow]
            if cands and #cands == 1 and groups[cands[1]] then
                if isListMode then
                    local dstList = groups[cands[1]]
                    local conflict = false
                    local dstGuid
                    for _, dc in ipairs(dstList) do
                        local dh = hostChars[dc]
                        if type(dh) == "table" and dh.guid then dstGuid = dh.guid; break end
                    end
                    local kept, toFold = {}, {}
                    for _, sc in ipairs(groups[gk]) do
                        if isDeclined and isDeclined(sc) then
                            kept[#kept + 1] = sc
                        else
                            local sh = hostChars[sc]
                            if dstGuid and type(sh) == "table" and sh.guid and sh.guid ~= dstGuid then
                                conflict = true; break
                            end
                            toFold[#toFold + 1] = sc
                        end
                    end
                    if not conflict and #toFold > 0 then
                        for _, sc in ipairs(toFold) do dstList[#dstList + 1] = sc end
                        if #kept > 0 then groups[gk] = kept else groups[gk] = nil end
                    end
                else
                    local oldKey = groups[gk].char
                    local newKey = groups[cands[1]].char
                    local declined = isDeclined and isDeclined(oldKey)
                    local oldRec = hostChars[oldKey]
                    local newRec = hostChars[newKey]
                    if not declined and not (type(oldRec) == "table" and type(newRec) == "table" and oldRec.guid and newRec.guid and oldRec.guid ~= newRec.guid) then
                        if onFold then onFold(oldKey, newKey) end
                        groups[gk] = nil
                    end
                end
            end
        end
    end
end
function Store.CurrentCharAndEcon()
    local h = H(); local char = h and h.app and h.app.charKey
    if not char then return "Normal-Horde-Forever-Player", "Normal-Horde" end
    local econ
    local resolveFn = (h and h.ResolveEconKey) or (ns and ns.ResolveEconKey)
    if type(resolveFn) == "function" then
        local ok, ek = pcall(resolveFn)
        if ok and not secret(ek) and type(ek) == "string" and ek ~= "" then econ = ek end
    end
    if not econ then
        econ = h and h.DetectActiveEconomy and h.DetectActiveEconomy()
        if secret(econ) then econ = nil end
    end
    return char, econ or Store.DeriveEcon(char)
end
function Store.Init()
    local prevDB = DB
    clearUnpackedCache()
    lastSurnameMigrationKey = nil
    charRowCountCache = nil
    liveCustody = {}
    liveServiceGroups = {}
    personalEquip.refCache = {}
    personalEquip.dayVers = {}
    personalEquip.index = nil
    suffixedNameIndex = {}
    Store.suffixedNameIndex = suffixedNameIndex
    DB = _G.MerchantMasterLedgerDB
    if type(DB) ~= "table" then DB = {}; _G.MerchantMasterLedgerDB = DB end
    Store.db = DB; Store.initialized = true; Store.readOnly = nil
    if prevDB ~= nil and prevDB ~= DB then
        Store.version = (Store.version or 1) + 1
        Store.accountingVersion = (Store.accountingVersion or 1) + 1
        Store._trackedAccountingVersion = Store.accountingVersion
        Store.ahSalesVersion = (Store.ahSalesVersion or 1) + 1
        Store.ahLedgerVersion = (Store.ahLedgerVersion or 1) + 1
        Store.craftYieldVersion = (Store.craftYieldVersion or 1) + 1
        Store.craftYieldResetVersion = (Store.craftYieldResetVersion or 1) + 1
        Store.craftYieldLog = {}
        if ns.Model and ns.Model.Invalidate then ns.Model.Invalidate() end
    end
    if (tonumber(DB.schema) or 0)>1 then Store.readOnly = true; return DB end
    DB.schema = 1
    DB.subSchema=2
    for _, k in ipairs({ "days", "roll", "loot", "basis", "basisResetAt", "lastItemPostAt", "lastItemBuyAt", "deOriginPool", "lots", "ownedAuctions", "ret", "pouches", "snaps", "intradaySnaps", "wealth", "wealthBackfill", "seenMail", "stats", "seed", "probe", "dayStats", "itemStats", "craftYieldStats", "archivedRoll", "archivedLoot", "archivedDays", "basisEvents" }) do ensure(DB, k) end
    DB.personalEquipIndex = nil
    if type(DB.itemMeta) == "table" and DB.itemMeta ~= DB.itemStats then
        for econKey, items in pairs(DB.itemMeta) do
            if type(items) == "table" then
                local dstEcon = ensure(DB.itemStats, econKey)
                for itemID, meta in pairs(items) do
                    if dstEcon[itemID] == nil and type(meta) == "table" then
                        dstEcon[itemID] = meta
                    end
                end
            end
        end
    end
    DB.itemMeta = nil
    stripZeroOriginPool(DB.deOriginPool)
    if type(DB.replayBase) == "table" then stripZeroOriginPool(DB.replayBase.deOriginPool) end
    for _, k in ipairs({ "firstLive", "errors", "disabled", "recon", "lastStanding", "chars", "zones", "tsmSyncedSales", "importedOrigins", "dismissedServices", "importedServiceGroups", "declinedCharMerges" }) do ensure(DB.stats, k) end
    -- Re-alias DB.loot[Store.ARCHIVE_DAY] to DB.archivedLoot after SavedVariables reload (merge any diverged keys without doubling).
    if type(DB.loot[Store.ARCHIVE_DAY]) == "table" and DB.loot[Store.ARCHIVE_DAY] ~= DB.archivedLoot then
        for cKey, cmap in pairs(DB.loot[Store.ARCHIVE_DAY]) do
            if type(cmap) == "table" then
                local dst = ensure(DB.archivedLoot, cKey)
                for k, v in pairs(cmap) do
                    if type(v) == "number" then
                        dst[k] = max(tonumber(dst[k]) or 0, v)
                    elseif dst[k] == nil then
                        dst[k] = v
                    end
                end
            end
        end
    end
    if next(DB.archivedLoot) ~= nil then
        DB.loot[Store.ARCHIVE_DAY] = DB.archivedLoot
    end
    -- Re-alias DB.roll[Store.ARCHIVE_DAY] to DB.archivedRoll after SavedVariables reload (merge any diverged keys without doubling).
    if type(DB.roll[Store.ARCHIVE_DAY]) == "table" and DB.roll[Store.ARCHIVE_DAY] ~= DB.archivedRoll then
        for cKey, items in pairs(DB.roll[Store.ARCHIVE_DAY]) do
            if type(items) == "table" then
                local dstChar = ensure(DB.archivedRoll, cKey)
                for id, r in pairs(items) do
                    if type(r) == "table" then
                        local dst = ensure(dstChar, id)
                        for k, v in pairs(r) do
                            if type(v) == "number" then
                                dst[k] = max(tonumber(dst[k]) or 0, v)
                            elseif dst[k] == nil then
                                dst[k] = v
                            end
                        end
                    end
                end
            end
        end
    end
    -- Migrate pre-patch archived DBs: strip surviving DB.roll[day]/DB.dayStats[day] for already-archived days before aliasing ARCHIVE_DAY.
    local hadPreArchivedRoll = next(DB.archivedRoll) ~= nil
    for day in pairs(DB.archivedDays) do
        if day ~= Store.ARCHIVE_DAY then
            if type(DB.roll[day]) == "table" then
                if not hadPreArchivedRoll then
                    for c, items in pairs(DB.roll[day]) do
                        if type(items) == "table" then
                            local dstChar = ensure(DB.archivedRoll, c)
                            for id, r in pairs(items) do
                                if type(r) == "table" then
                                    local dst = ensure(dstChar, id)
                                    for _, key in ipairs(rollFields) do dst[key] = (dst[key] or 0) + (r[key] or 0) end
                                    if (r.ahSold or 0) ~= 0 then dst.ahSold = (dst.ahSold or 0) + r.ahSold end
                                    if (r.ahGross or 0) ~= 0 then dst.ahGross = (dst.ahGross or 0) + r.ahGross end
                                end
                            end
                        end
                    end
                end
                DB.roll[day] = nil
            end
            if type(DB.dayStats[day]) == "table" then
                local dstDay = ensure(DB.dayStats, Store.ARCHIVE_DAY)
                for c, ds in pairs(DB.dayStats[day]) do
                    if type(ds) == "table" then
                        mergeDayStatsChar(ensure(dstDay, c), ds)
                    end
                end
                DB.dayStats[day] = nil
            end
        end
    end
    if next(DB.archivedRoll) ~= nil then
        DB.roll[Store.ARCHIVE_DAY] = DB.archivedRoll
    end
    -- Backfill DB.stats.chars from existing ledger tables so ownAlt / discovery never misses ledger-only alts.
    do
        local function markCharKey(ck)
            if type(ck) == "string" and ck ~= "" and not ck:match("^%d%d%d%d%-%d%d%-%d%d$") then
                DB.stats.chars[ck] = true
            end
        end
        for ck in pairs(DB.snaps) do markCharKey(ck) end
        for ck in pairs(DB.lots) do markCharKey(ck) end
        for ck in pairs(DB.ownedAuctions) do markCharKey(ck) end
        for _, byChar in pairs(DB.roll) do
            if type(byChar) == "table" then for ck in pairs(byChar) do markCharKey(ck) end end
        end
        for _, byChar in pairs(DB.dayStats) do
            if type(byChar) == "table" then for ck in pairs(byChar) do markCharKey(ck) end end
        end
    end
    DB.stats.favorCostSum = DB.stats.favorCostSum or 0; DB.stats.favorGainSum = DB.stats.favorGainSum or 0
    if DB.probe.enabled == nil then DB.probe.enabled = false end
    ensure(DB.probe, "log")
    if (tonumber(DB.rollupSchema) or 0) < 4 then
        -- Backfill only retained days; archived and roll-only history has no raw evidence.
        Store.IterDays(nil,nil,function(day,rows)
            for _,items in pairs(DB.roll[day] or {}) do for _,r in pairs(items) do r.ahSold=nil; r.ahGross=nil end end
            for _,row in ipairs(rows) do if row.type=="AH_SELL" then
                local r=ensure(ensure(ensure(DB.roll,day),row.char),row.itemID)
                local e=type(row.extra)=="table" and row.extra or nil
                local fee=tonumber(e and e.fee) or 0
                local gross=tonumber(e and e.gross) or max(0,(tonumber(row.total) or 0)+fee)
                r.ahSold=(r.ahSold or 0)+(tonumber(row.qty) or 0)
                r.ahGross=(r.ahGross or 0)+gross
            end end
        end)
        DB.rollupSchema=4
    end
    if not DB.replayBase and next(DB.days)==nil then
        DB.replayBase={basis=copy(DB.basis),basisResetAt=copy(DB.basisResetAt),lastItemPostAt=copy(DB.lastItemPostAt),lastItemBuyAt=copy(DB.lastItemBuyAt),deOriginPool=copy(DB.deOriginPool),lots=copy(DB.lots),ret=copy(DB.ret),pouches=copy(DB.pouches),itemStats=copy(DB.itemStats),favorCostSum=DB.stats.favorCostSum,favorGainSum=DB.stats.favorGainSum}
    elseif not DB.replayBase and Store.EnsureReplayBase then
        Store.EnsureReplayBase()
    end
    if (tonumber(DB.deBasisVersion) or 0) < 2 then
        local hasDE = false
        Store.IterDays(nil, nil, function(_, rows)
            for _, row in ipairs(rows) do
                if row.type == "DISENCHANT_BROKEN" or row.type == "DISENCHANT_RECEIVE" then
                    hasDE = true
                    return false
                end
            end
        end)
        if hasDE and not Store.readOnly and Store.Rebuild then
            local res = Store.Rebuild()
            if res and res.ok then DB.deBasisVersion = 2 end
        else
            DB.deBasisVersion = 2
        end
    end
    return DB
end
function Store.PrepareForLogout()
    if not DB or Store.readOnly then return end
    DB.itemMeta = nil
    DB.personalEquipIndex = nil
    if type(DB.roll) == "table" and DB.roll[Store.ARCHIVE_DAY] == DB.archivedRoll then
        DB.roll[Store.ARCHIVE_DAY] = nil
    end
    if type(DB.loot) == "table" and DB.loot[Store.ARCHIVE_DAY] == DB.archivedLoot then
        DB.loot[Store.ARCHIVE_DAY] = nil
    end
end
local function writable() if not DB then Store.Init() end; return not Store.readOnly end
local function replayOrder()
    DB.stats.nextReplayOrder=(DB.stats.nextReplayOrder or 0)+1; return DB.stats.nextReplayOrder
end
local function roll(day, char, id)
    local r = ensure(ensure(ensure(DB.roll, day), char), id)
    for _, k in ipairs(rollFields) do r[k] = r[k] or 0 end
    return r
end
function Store.Basis(econ, itemID)
    local b = DB and DB.basis and DB.basis[econ] and DB.basis[econ][itemID]
    return b and b.qty or 0, b and b.avg or 0, b and b.src or nil
end
function Store.GetBasisResetAt(econ, itemID)
    if not DB or type(DB.basisResetAt) ~= "table" then return nil end
    if type(econ) ~= "string" or econ == "" then return nil end
    local id = tonumber(itemID)
    if not finite(id) or id <= 0 then return nil end
    local byItem = DB.basisResetAt[econ]
    if type(byItem) ~= "table" then return nil end
    local ts = tonumber(byItem[id])
    return (finite(ts) and ts > 0) and ts or nil
end
function Store.GetLastBuyTs(econ, itemID)
    if not DB or type(DB.itemStats) ~= "table" then return nil end
    if type(econ) ~= "string" or econ == "" then return nil end
    local id = tonumber(itemID)
    if not finite(id) or id <= 0 then return nil end
    local byItem = DB.itemStats[econ]
    local meta = type(byItem) == "table" and byItem[id] or nil
    local ts = type(meta) == "table" and tonumber(meta.lastBuyTs) or nil
    return (finite(ts) and ts > 0) and ts or nil
end
local unescapes={ ["25"]="%", ["2C"]=",", ["2c"]=",", ["0A"]="\n", ["0a"]="\n", ["0D"]="\r", ["0d"]="\r", ["3B"]=";", ["3b"]=";", ["3D"]="=", ["3d"]="=", ["7C"]="|", ["7c"]="|" }
local function unescape(s)
    -- One pass leaves decoded percent signs untouched (%25 is effectively last).
    if not s:find("%",1,true) then return s end
    return (s:gsub("%%(%x%x)",unescapes))
end
local function escOriginName(s)
    return tostring(s or ""):gsub("%%","%%25"):gsub("|","%%7C"):gsub(";","%%3B")
end
local function roundNearInt(n)
    local r=floor(n+0.5)
    if math.abs(n-r)<1e-6 then return r end
    return n
end
local function encodeDeOrigins(origins)
    if type(origins)~="table" or #origins==0 then return nil end
    local parts={}
    for _,o in ipairs(origins) do
        parts[#parts+1]=tostring(tonumber(o.srcItemID) or 0).."|"..tostring(o.qty or 0).."|"..tostring(tonumber(o.srcCost) or 0).."|"..escOriginName(o.srcName or "")
    end
    return tconcat(parts,";")
end
local function applyDeOrigin(e, origins, saleQty, clearWhenEmpty)
    if origins and #origins > 0 then
        local totalDeQty, totalDeCost = 0, 0
        for _, orig in ipairs(origins) do
            totalDeQty = totalDeQty + (tonumber(orig.qty) or 0)
            totalDeCost = totalDeCost + (tonumber(orig.srcCost) or 0)
        end
        local primary = origins[1]
        e.deOrigin = {
            srcItemID = primary.srcItemID,
            srcName = primary.srcName,
            qty = roundNearInt(totalDeQty),
            srcCost = totalDeCost,
            share = min(1, totalDeQty / max(1, saleQty)),
        }
        e.deOrigins = #origins > 1 and origins or nil
        e.deOriginPack = encodeDeOrigins(origins)
    elseif clearWhenEmpty then
        e.deOrigin = nil; e.deOrigins = nil; e.deOriginPack = nil
    end
end
local function hydrateDeOrigin(row)
    local e=row and row.extra
    if type(e)~="table" or type(e.deOriginPack)~="string" or e.deOriginPack=="" or type(e.deOrigin)=="table" then return end
    local list={}
    local totalQty,totalCost,segCount=0,0,0
    for seg in e.deOriginPack:gmatch("[^;]+") do
        segCount=segCount+1
        if segCount>32 then break end
        local sid,q,c,nm=seg:match("^(%d+)|([^|]+)|([^|]+)|(.*)$")
        local srcID=tonumber(sid) or 0
        local qty=tonumber(q) or 0
        local cost=tonumber(c) or 0
        if srcID>0 and qty>0 then
            local name=unescape(nm or "")
            name=tostring(name):gsub("|","||"):gsub("[%z\1-\31]",""):sub(1,128)
            if name=="" then name="Item #"..tostring(srcID) end
            list[#list+1]={srcItemID=srcID,srcName=name,qty=roundNearInt(qty),srcCost=cost}
            totalQty=totalQty+qty; totalCost=totalCost+cost
        end
    end
    if #list>0 then
        local primary=list[1]
        local saleQty=max(1,tonumber(row.qty) or 1)
        e.deOrigin={
            srcItemID=primary.srcItemID,
            srcName=primary.srcName,
            qty=roundNearInt(totalQty),
            srcCost=totalCost,
            share=min(1,totalQty/saleQty),
        }
        e.deOrigins=#list>1 and list or nil
    end
end
local function addOriginPool(econ, itemID, addQty, paid, deMeta)
    if not DB or itemID<=0 or addQty<=0 then return end
    local srcID=(type(deMeta)=="table" and tonumber(deMeta.srcItemID)) or 0
    if srcID<=0 then return end
    local poolRoot=ensure(DB,"deOriginPool")
    local econPool=ensure(poolRoot,econ)
    local list=ensure(econPool,itemID)
    local srcName=(type(deMeta.srcName)=="string" and deMeta.srcName~="") and deMeta.srcName or nil
    local cost=max(0,tonumber(paid) or 0)
    for _,entry in ipairs(list) do
        if (tonumber(entry.srcItemID) or 0)==srcID then
            entry.qty=(tonumber(entry.qty) or 0)+addQty
            entry.cost=(tonumber(entry.cost) or 0)+cost
            if srcName and (not entry.srcName or entry.srcName=="") then entry.srcName=srcName end
            return
        end
    end
    list[#list+1]={srcItemID=srcID,srcName=srcName,qty=addQty,cost=cost}
end
local function restoreOriginPoolEntries(econ, itemID, deEntries)
    if not DB or not econ or not itemID or itemID <= 0 then return end
    if DB.deOriginPool and DB.deOriginPool[econ] then
        DB.deOriginPool[econ][itemID] = nil
    end
    if type(deEntries) ~= "table" or #deEntries == 0 then return end
    for _, de in ipairs(deEntries) do
        if type(de) == "table" then
            local sid = tonumber(de.srcItemID) or 0
            local eq = tonumber(de.qty) or 0
            local ec = tonumber(de.cost)
            if ec == nil then ec = tonumber(de.paid) end
            if ec == nil then ec = tonumber(de.allocBasis) end
            if sid > 0 and finite(eq) and eq > 0 then
                addOriginPool(econ, itemID, eq, max(0, finite(ec) and ec or 0), {
                    srcItemID = sid,
                    srcName = de.srcName,
                })
            end
        end
    end
end
local function consumeOriginPool(econ, itemID, takeQty, clearAll, preConsumeBQty)
    if not DB or not DB.deOriginPool or not DB.deOriginPool[econ] then return nil end
    local list=DB.deOriginPool[econ][itemID]
    if type(list)~="table" or #list==0 then return nil end
    if takeQty<=0 then
        if clearAll then DB.deOriginPool[econ][itemID]=nil end
        return nil
    end
    local dePoolQty=0
    for _,entry in ipairs(list) do
        if (tonumber(entry.srcItemID) or 0)>0 then
            dePoolQty=dePoolQty+max(0,tonumber(entry.qty) or 0)
        end
    end
    if dePoolQty<=0 then
        DB.deOriginPool[econ][itemID]=nil
        return nil
    end
    local denom=max(tonumber(preConsumeBQty) or 0,dePoolQty)
    local consumeAll=clearAll or (takeQty>=denom-1e-9)
    local frac=consumeAll and 1 or (takeQty/denom)
    local consumedDE,kept={},{}
    for _,entry in ipairs(list) do
        local sid=tonumber(entry.srcItemID) or 0
        local eq=max(0,tonumber(entry.qty) or 0)
        local ec=max(0,tonumber(entry.cost) or 0)
        if sid>0 and eq>0 then
            local dq=consumeAll and eq or (eq*frac)
            local dc=consumeAll and ec or min(ec,floor(ec*frac+0.5))
            if dq>1e-9 then
                consumedDE[#consumedDE+1]={
                    srcItemID=sid,
                    srcName=(type(entry.srcName)=="string" and entry.srcName~="") and entry.srcName or ("Item #"..tostring(sid)),
                    qty=roundNearInt(dq),
                    srcCost=dc,
                }
            end
            if not consumeAll then
                local remQ=eq-dq
                local remC=max(0,ec-dc)
                if remQ>1e-9 then
                    entry.qty=remQ; entry.cost=remC; kept[#kept+1]=entry
                end
            end
        end
    end
    DB.deOriginPool[econ][itemID]=#kept>0 and kept or nil
    if #consumedDE==0 then return nil end
    table.sort(consumedDE,function(a,b)
        if a.qty~=b.qty then return a.qty>b.qty end
        if a.srcCost~=b.srcCost then return a.srcCost>b.srcCost end
        return a.srcItemID<b.srcItemID
    end)
    return consumedDE
end
function Store.AddBasis(econ, itemID, addQty, paid, deMeta, src)
    if not writable() then return end
    itemID, addQty, paid = tonumber(itemID), tonumber(addQty), tonumber(paid)
    if not itemID or itemID <= 0 or not addQty or addQty <= 0 or addQty ~= addQty or addQty == math.huge then return end
    if not paid or paid ~= paid or paid == math.huge or paid == -math.huge then return end
    local cleanSrc = (type(src) == "string" and src ~= "") and src or nil
    if not Store._appending and not Store._replaying then DB.basisEvents[#DB.basisEvents+1]={time=Store._basisTime or Store.Now(),econ=econ,itemID=itemID,qty=addQty,paid=paid,src=cleanSrc,order=replayOrder()} end
    local b = ensure(ensure(DB.basis, econ), itemID)
    local old = (type(b.qty) == "number" and b.qty == b.qty and b.qty ~= math.huge and b.qty ~= -math.huge) and b.qty or 0
    local oldAvg = (type(b.avg) == "number" and b.avg == b.avg and b.avg ~= math.huge and b.avg ~= -math.huge) and b.avg or 0
    local qty = old + addQty
    b.avg = (oldAvg * old + paid) / qty; b.qty = qty
    if old <= 0 then
        b.src = cleanSrc
    elseif cleanSrc ~= nil then
        if b.src == nil then
            b.src = cleanSrc
        elseif b.src ~= cleanSrc then
            b.src = "mixed"
        end
    end
    addOriginPool(econ, itemID, addQty, paid, deMeta)
    if not Store._appending and not Store._replaying and not Store._suppressBasisChanged then changed(nil,"basis") end
end
function Store.ConsumeBasis(econ, itemID, takeQty, opts)
    local isTableOpts = type(opts) == "table"
    local syncClear = isTableOpts and opts.syncClear == true
    local verifiedZeroStock = isTableOpts and opts.verifiedZeroStock == true
    takeQty = tonumber(takeQty)
    if not syncClear and (not takeQty or takeQty ~= takeQty or takeQty == math.huge or takeQty == -math.huge or takeQty <= 0) then return 0, 0 end
    if not writable() then return 0, (takeQty and finite(takeQty) and takeQty > 0) and takeQty or 0 end
    local b = ensure(ensure(DB.basis, econ), itemID)
    local curQty = (type(b.qty) == "number" and b.qty == b.qty and b.qty ~= math.huge and b.qty ~= -math.huge) and b.qty or 0
    local curAvg = (type(b.avg) == "number" and b.avg == b.avg and b.avg ~= math.huge and b.avg ~= -math.huge) and b.avg or 0
    local effectiveTake = syncClear and max(0, curQty) or max(0, takeQty)
    local event
    local evTime = (isTableOpts and finite(tonumber(opts.time)) and tonumber(opts.time)) or Store.Now()
    local suppressChanged = isTableOpts and opts.suppressChanged == true
    if not Store._appending and not Store._replaying then
        event={time=evTime,econ=econ,itemID=itemID,qty=-effectiveTake,order=replayOrder()}
        if isTableOpts and opts.portfolioSync == true then event.portfolioSync = true end
        if verifiedZeroStock then event.verifiedZeroStock = true end
        if syncClear then event.syncClear = true end
        DB.basisEvents[#DB.basisEvents+1]=event
    end
    local known = min(effectiveTake, curQty)
    local cost = floor(known * curAvg + 0.5)
    if event then event.paid=-cost; event.known=known end
    b.qty = curQty - known
    if b.qty <= 0 then
        b.qty = 0
        b.avg = 0
        b.src = nil
        if verifiedZeroStock then
            local resetMap = ensure(ensure(DB, "basisResetAt"), econ)
            local prevReset = tonumber(resetMap[itemID]) or 0
            if evTime >= prevReset then
                resetMap[itemID] = evTime
            end
        end
    end
    local deConsumed = consumeOriginPool(econ, itemID, known, b.qty <= 0, curQty)
    if not Store._appending and not Store._replaying and not suppressChanged and (known > 0 or (verifiedZeroStock and b.qty <= 0)) then changed(nil,"basis") end
    local requestedQty = (takeQty and finite(takeQty) and takeQty > 0) and takeQty or effectiveTake
    return cost, max(0, requestedQty - known), deConsumed
end
function Store.ReconcileItemBasis(econ, itemID, targetQty, targetTotalPaid, targetSrc, opts)
    if not writable() then return false end
    if type(econ) ~= "string" or econ == "" then return false end
    itemID = tonumber(itemID)
    targetQty = tonumber(targetQty)
    targetTotalPaid = tonumber(targetTotalPaid) or 0
    if not finite(itemID) or itemID <= 0 then return false end
    if not finite(targetQty) or targetQty < 0 then return false end
    if not finite(targetTotalPaid) or targetTotalPaid < 0 then targetTotalPaid = 0 end
    if not DB.replayBase and Store.EnsureReplayBase then Store.EnsureReplayBase() end
    local isTableOpts = type(opts) == "table"
    local ts = (isTableOpts and finite(tonumber(opts.time)) and tonumber(opts.time)) or Store.Now()
    local suppressChanged = isTableOpts and opts.suppressChanged == true
    local curB = DB.basis and DB.basis[econ] and DB.basis[econ][itemID]
    local curQty = (type(curB) == "table" and finite(tonumber(curB.qty))) and max(0, tonumber(curB.qty)) or 0
    Store.ConsumeBasis(econ, itemID, curQty, {
        time = ts,
        portfolioSync = true,
        syncClear = true,
        verifiedZeroStock = (targetQty <= 0),
        suppressChanged = true,
    })
    if targetQty > 0 then
        local cleanSrc = (type(targetSrc) == "string" and targetSrc ~= "") and targetSrc or (targetTotalPaid == 0 and "loot" or nil)
        local keepDE = (cleanSrc == "de" or cleanSrc == "mixed")
        local savedDeEntries = (keepDE and isTableOpts and type(opts.deEntries) == "table" and #opts.deEntries > 0) and copy(opts.deEntries) or nil
        if not Store._appending and not Store._replaying then
            DB.basisEvents[#DB.basisEvents + 1] = {
                time = ts,
                econ = econ,
                itemID = itemID,
                qty = targetQty,
                paid = targetTotalPaid,
                src = cleanSrc,
                deEntries = savedDeEntries,
                portfolioSync = true,
                order = replayOrder(),
            }
        end
        local b = ensure(ensure(DB.basis, econ), itemID)
        b.qty = targetQty
        b.avg = targetTotalPaid / targetQty
        b.src = cleanSrc
        if savedDeEntries then
            restoreOriginPoolEntries(econ, itemID, savedDeEntries)
        elseif DB.deOriginPool and DB.deOriginPool[econ] then
            DB.deOriginPool[econ][itemID] = nil
        end
    end
    if not Store._appending and not Store._replaying and not suppressChanged then
        changed(nil, "basis")
    end
    return true
end
function Store.IntradayPointKey(ts)
    local n = tonumber(ts)
    if not finite(n) or n <= 0 then return nil end
    return tostring(floor(n / 3600) * 3600)
end
function Store.FindIntradayPoint(dayRec, ts)
    if type(dayRec) ~= "table" or type(dayRec.points) ~= "table" then return nil, nil end
    local n = tonumber(ts)
    if not finite(n) or n <= 0 then return nil, nil end
    local epochTs = floor(n / 3600) * 3600
    local epochKey = tostring(epochTs)
    local pts = dayRec.points
    if type(pts[epochKey]) == "table" then
        return pts[epochKey], epochKey
    end
    local hr = tonumber(fmtDate("%H", epochTs)) or 0
    if hr < 0 then hr = 0 elseif hr > 23 then hr = 23 end
    local legKey = string.format("%02d", hr)
    local legPt = pts[legKey]
    if type(legPt) == "table" then
        local ptTime = tonumber(legPt.time)
        if ptTime == nil or floor(ptTime / 3600) * 3600 == epochTs then
            return legPt, legKey
        end
    end
    for k, pt in pairs(pts) do
        if type(pt) == "table" then
            local ptTime = tonumber(pt.time)
            if ptTime and floor(ptTime / 3600) * 3600 == epochTs then
                return pt, k
            end
        end
    end
    return nil, nil
end
function Store.Lots(char, itemID)
    local byChar = type(DB) == "table" and type(DB.lots) == "table" and DB.lots[char] or nil
    local lots = type(byChar) == "table" and byChar or {}
    if itemID == nil then return lots end
    local itemLots = lots[itemID]
    return type(itemLots) == "table" and itemLots or {}
end
function Store.GetEconListedSummary(econ, itemID)
    local byChar = type(DB) == "table" and type(DB.lots) == "table" and DB.lots or nil
    if not byChar or not econ or econ == "" or not itemID then return 0, nil end
    local nowTs = Store.Now()
    local qtySum, minAsk = 0, nil
    for c, items in pairs(byChar) do
        if type(items) == "table" and Store.DeriveEcon(c) == econ then
            local lots = items[itemID]
            if type(lots) == "table" then
                for _, lot in ipairs(lots) do
                    if type(lot) == "table" and not isLotExpired(lot, nowTs) then
                        local q = tonumber(lot.qty) or 0
                        if q > 0 and q == q and q ~= math.huge then
                            qtySum = qtySum + q
                            local u = tonumber(lot.unit) or 0
                            if u > 0 and u == u and u ~= math.huge and (not minAsk or u < minAsk) then
                                minAsk = u
                            end
                        end
                    end
                end
            end
        end
    end
    return qtySum, minAsk
end
function Store.UpdateTodayListedSnap(char)
    if Store._replaying or not writable() or not char then return end
    local nowTs = Store.Now()
    local today = Store.DayKey(nowTs)
    local snaps = type(DB) == "table" and type(DB.snaps) == "table" and type(DB.snaps[char]) == "table" and DB.snaps[char] or nil
    local snap = snaps and type(snaps[today]) == "table" and snaps[today] or nil
    if not snap then return end
    local total = 0
    local cap = ns and ns.Capture
    local h = H()
    local effLots = (ns and ns.Inventory and type(ns.Inventory.GetEffectiveListedLots) == "function")
        and ns.Inventory.GetEffectiveListedLots(char, nowTs) or Store.Lots(char)
    if cap and type(cap.ValueListedLots) == "function" and h ~= nil then
        local hostDB = type(_G.MerchantMasterDB) == "table" and _G.MerchantMasterDB or {}
        local charEcon = Store.DeriveEcon(char, snap.econ)
        local active = (h.ResolveEconKey and h.ResolveEconKey()) or (h.DetectActiveEconomy and h.DetectActiveEconomy()) or charEcon
        if h.BeginEval then h.BeginEval(h.app and h.app.getUIPriceBank and h.app.getUIPriceBank()) end
        local ok, val = pcall(function()
            return cap.ValueListedLots(h, hostDB, charEcon, active, effLots, { skipRows = true, now = nowTs })
        end)
        if h.EndEval then h.EndEval() end
        if not ok or type(val) ~= "number" then return end
        total = val
    else
        for _, lots in pairs(effLots) do
            if type(lots) == "table" then
                for _, lot in ipairs(lots) do
                    if type(lot) == "table" and not isLotExpired(lot, nowTs) then
                        total = total + (tonumber(lot.qty) or 0) * (tonumber(lot.unit) or 0)
                    end
                end
            end
        end
    end
    local invC = type(DB) == "table" and type(DB.inventory) == "table" and DB.inventory[char] or nil
    if type(invC) == "table" and invC.mailPaginated == true and total < fin(snap.listed) then
        return
    end
    snap.listed = total
    local intraday = type(DB.intradaySnaps) == "table" and DB.intradaySnaps[today] or nil
    if type(intraday) == "table" then
        local pt = Store.FindIntradayPoint(intraday, nowTs)
        if type(pt) == "table" and type(pt.chars) == "table" and type(pt.chars[char]) == "table" then
            pt.chars[char].listed = total
        end
    end
end
function Store.PostLot(char, econ, itemID, qty, unitBuyout, deposit, postedAt, name, auctionID, baseName)
    if not writable() then return 0, 0 end
    qty = tonumber(qty)
    if not qty or qty ~= qty or qty == math.huge or qty == -math.huge or qty <= 0 then return 0, 0 end
    postedAt = postedAt or Store.Now()
    local charRet = type(DB.ret) == "table" and DB.ret[char] or nil
    local pool = type(charRet) == "table" and charRet[itemID] or nil
    local left, relisted, repriced = qty, 0, 0
    if type(pool) == "table" then
        pruneRetPool(pool, postedAt)
        while left > 0 and #pool > 0 do
            local entry = pool[1]; local take = min(left, entry.qty)
            if entry.reason == "cancel" and postedAt - entry.at <= 3600 then repriced = repriced + take else relisted = relisted + take end
            left = left - take; entry.qty = entry.qty - take
            if entry.qty <= 0 then table.remove(pool, 1) end
        end
        if #pool == 0 then charRet[itemID] = nil end
    end
    local lots = ensure(ensure(DB.lots, char), itemID)
    local validBase = (type(baseName) == "string" and baseName ~= "") and baseName or nil
    local lot = { qty=qty, unit=unitBuyout or 0, deposit=deposit or 0, postedAt=postedAt, name=name, auctionID=auctionID, baseName=validBase }
    lots[#lots+1] = lot
    if type(char) == "string" and char ~= "" and tonumber(itemID) and tonumber(itemID) > 0 then
        local lpChar = ensure(ensure(DB, "lastItemPostAt"), char)
        if postedAt > (tonumber(lpChar[itemID]) or 0) then
            lpChar[itemID] = postedAt
        end
    end
    if tonumber(itemID) and tonumber(itemID) > 0 then
        if name and name ~= "" then Store.IndexItemName(name, itemID) end
        if validBase then Store.IndexItemName(validBase, itemID) end
    end
    Store.UpdateTodayListedSnap(char)
    if not Store._appending and not Store._replaying then changed() end
    return relisted, repriced, lot
end
function Store.CloseUnits(char, itemID, qty, reason, atTime, opts)
    if not writable() then return 0, 0, 0 end
    qty = tonumber(qty)
    if not finite(qty) or qty <= 0 then return 0, 0, 0 end
    atTime = atTime or Store.Now(); opts = opts or {}
    local lots = Store.Lots(char, itemID); local left, matched, dep, dt = max(0, qty), 0, 0, 0
    local function pickLotIndex()
        if opts.auctionID then
            for i, lot in ipairs(lots) do if lot.auctionID == opts.auctionID then return i end end
            local hasUnassigned = false
            for _, lot in ipairs(lots) do if lot.auctionID == nil then hasUnassigned = true; break end end
            if not hasUnassigned then return nil end
        end
        if reason == "sell" then
            if opts.name and opts.name ~= "" then
                if opts.unit and opts.unit > 0 then
                    for i, lot in ipairs(lots) do if lot.name == opts.name and lot.unit == opts.unit and (not opts.auctionID or lot.auctionID == nil) then return i end end
                end
                for i, lot in ipairs(lots) do if lot.name == opts.name and (not opts.auctionID or lot.auctionID == nil) then return i end end
            end
            if opts.unit and opts.unit > 0 then
                for i, lot in ipairs(lots) do if lot.unit == opts.unit and (not opts.auctionID or lot.auctionID == nil) then return i end end
            end
        elseif reason == "cancel" and opts.unit and opts.unit > 0 then
            for i = #lots, 1, -1 do if lots[i].unit == opts.unit and lots[i].qty == left and (not opts.auctionID or lots[i].auctionID == nil) then return i end end
            for i = #lots, 1, -1 do if lots[i].unit == opts.unit and (not opts.auctionID or lots[i].auctionID == nil) then return i end end
            for i = #lots, 1, -1 do if (lots[i].unit or 0) == 0 and (not opts.auctionID or lots[i].auctionID == nil) then return i end end
            return nil
        end
        for i, lot in ipairs(lots) do if not opts.auctionID or lot.auctionID == nil then return i end end
        return nil
    end
    while left > 0 and #lots > 0 do
        local idx = pickLotIndex(); if not idx then break end
        local lot = lots[idx]; local take = min(left, lot.qty)
        local slice = lot.qty > 0 and floor((lot.deposit or 0) * take / lot.qty + 0.5) or 0
        dep = dep + slice; matched = matched + take; left = left - take
        if reason == "sell" then dt = dt + take * max(0, atTime - (lot.postedAt or atTime)) end
        lot.deposit = (lot.deposit or 0) - slice; lot.qty = lot.qty - take
        if lot.qty <= 0 then table.remove(lots, idx) end
    end
    if (reason == "sell" or reason == "cancel") and #lots == 0
        and type(DB.lastItemPostAt) == "table" and type(DB.lastItemPostAt[char]) == "table" then
        DB.lastItemPostAt[char][itemID] = nil
        if next(DB.lastItemPostAt[char]) == nil then DB.lastItemPostAt[char] = nil end
    end
    if (reason == "cancel" or reason == "expire") and qty > 0 then
        local pool = ensure(ensure(DB.ret, char), itemID)
        pruneRetPool(pool, atTime)
        pool[#pool+1] = { qty=qty, at=atTime, reason=reason }
    end
    if matched > 0 then
        Store.UpdateTodayListedSnap(char)
        if not Store._appending and not Store._replaying then changed() end
    end
    return matched, dep, dt
end
function Store.PruneMissingLots(char, activeAuctionIDs, activeCountsByItem, maxPostedAt)
    if not writable() or not char or not DB.lots or not DB.lots[char] then return 0 end
    local pruned = 0
    maxPostedAt = maxPostedAt or (Store.Now() - 60)
    for itemID, lots in pairs(DB.lots[char]) do
        for i = #lots, 1, -1 do
            local lot = lots[i]
            if (lot.postedAt or 0) <= maxPostedAt and lot.auctionID and not activeAuctionIDs[lot.auctionID] then
                pruned = pruned + (lot.qty or 0)
                table.remove(lots, i)
            end
        end
        local recentQty, oldQty = 0, 0
        for _, lot in ipairs(lots) do
            if (lot.postedAt or 0) > maxPostedAt then recentQty = recentQty + (lot.qty or 0)
            else oldQty = oldQty + (lot.qty or 0) end
        end
        local allowedOld = max(0, (activeCountsByItem[itemID] or 0) - recentQty)
        local excess = oldQty - allowedOld
        while excess > 0 and #lots > 0 do
            local idx
            for i, lot in ipairs(lots) do if (lot.postedAt or 0) <= maxPostedAt then idx = i; break end end
            if not idx then break end
            local lot = lots[idx]; local take = min(excess, lot.qty or 0)
            local slice = (lot.qty or 0) > 0 and floor((lot.deposit or 0) * take / lot.qty + 0.5) or 0
            lot.deposit = max(0, (lot.deposit or 0) - slice)
            lot.qty = (lot.qty or 0) - take
            excess = excess - take; pruned = pruned + take
            if lot.qty <= 0 then table.remove(lots, idx) end
        end
    end
    if pruned > 0 then
        if not Store._appending and not Store._replaying then
            DB.basisEvents[#DB.basisEvents+1]={time=Store.Now(),order=replayOrder(),pruneLots=true,char=char,activeIDs=copy(activeAuctionIDs),activeCounts=copy(activeCountsByItem),maxPostedAt=maxPostedAt}
        end
        Store.UpdateTodayListedSnap(char); changed()
    end
    return pruned
end
local function resolveExactItemIDByName(char, name)
    if secret(name) or type(name) ~= "string" or name == "" then return 0 end
    local indexed = suffixedNameIndex[name]
    if indexed and indexed > 0 then return indexed end
    local lotBaseMatch = 0
    for id, lots in pairs(Store.Lots(char)) do
        for _, lot in ipairs(lots) do
            if lot.name == name then return id end
            if lotBaseMatch == 0 and type(lot.baseName) == "string" and lot.baseName == name then
                lotBaseMatch = id
            end
        end
    end
    local h, db = H(), _G.MerchantMasterDB
    local found = (h and h.ITEM_IDS_BY_NAME and h.ITEM_IDS_BY_NAME[name]) or (db and db.itemIDs and db.itemIDs[name])
    if not found and _G.C_Item and _G.C_Item.GetItemInfoInstant then
        found=_G.C_Item.GetItemInfoInstant(name); if secret(found) then return 0 end
    end
    if not found and _G.GetItemInfoInstant then found=_G.GetItemInfoInstant(name); if secret(found) then return 0 end end
    if not secret(found) and tonumber(found) and tonumber(found) > 0 then return tonumber(found) end
    if lotBaseMatch > 0 then return lotBaseMatch end
    return 0
end
function Store.ResolveItemIDByName(char, name)
    if secret(name) or type(name) ~= "string" or name == "" then return 0 end
    local exact = resolveExactItemIDByName(char, name)
    if exact > 0 then return exact end
    -- Random-enchant fallback: strip " of ..." / " of the ..." suffix only after exact lookup misses,
    -- so real base items containing "of" (e.g. "Flask of Supreme Power") resolve cleanly via exact match first.
    local baseLast = name:match("^(.+)%s+of%s+")
    if baseLast and baseLast ~= "" then
        baseLast = baseLast:gsub("%s+$", "")
        local resolved = resolveExactItemIDByName(char, baseLast)
        if resolved > 0 then
            Store.IndexItemName(name, resolved)
            return resolved
        end
    end
    local baseFirst = name:match("^(.-)%s+of%s+")
    if baseFirst and baseFirst ~= "" then
        baseFirst = baseFirst:gsub("%s+$", "")
        if baseFirst ~= baseLast then
            local resolved = resolveExactItemIDByName(char, baseFirst)
            if resolved > 0 then
                Store.IndexItemName(name, resolved)
                return resolved
            end
        end
    end
    return 0
end
local function evaluate(fn)
    local h = H(); if not h then return 0 end
    if h.BeginEval then h.BeginEval(h.app and h.app.getUIPriceBank and h.app.getUIPriceBank()) end
    local ok, value = pcall(fn, h)
    if h.EndEval then h.EndEval() end
    if ok and not secret(value) then return tonumber(value) or 0 end
    return 0
end
function Store.EstimateCraftOrMarketCost(itemID)
    return evaluate(function(h)
        local list = h.RECIPES_BY_OUTPUT and h.RECIPES_BY_OUTPUT[itemID]
        local rec = list and (list.reagents and list or list[1])
        local cost = rec and h.ComputeCraftCost and h.ComputeCraftCost(rec.reagents, rec.numMade, itemID)
        if secret(cost) then return 0 end
        if cost~=nil then return cost end
        if h.GetItemMarketPrice then cost=h.GetItemMarketPrice(itemID); if secret(cost) then return 0 end end
        if cost~=nil then return cost end
        if h.GetVendorSellPrice then cost=h.GetVendorSellPrice(itemID); if secret(cost) then return 0 end end
        return cost or 0
    end)
end
local function consumeCost(econ, id, qty, marketOnly, rowTime)
    id, qty = tonumber(id) or 0, tonumber(qty) or 0
    if id <= 0 or qty <= 0 then return 0, 0 end
    local cost, missing, deConsumed = Store.ConsumeBasis(econ, id, qty, rowTime and { time = rowTime } or nil)
    if missing>0 then
        local unit
        if marketOnly then unit=evaluate(function(h)
            local value=h.GetItemMarketPrice and h.GetItemMarketPrice(id)
            if secret(value) then return 0 end
            if value~=nil then return value end
            if h.GetVendorSellPrice then value=h.GetVendorSellPrice(id); if secret(value) then return 0 end end
            return value or 0
        end)
        else unit=Store.EstimateCraftOrMarketCost(id) end
        cost=cost+floor(missing*unit+0.5)
    end
    return cost, missing, deConsumed
end
function Store.GetRunningFavorPrice()
    if DB and DB.stats and (DB.stats.favorGainSum or 0) > 0 then return max(0, DB.stats.favorCostSum / DB.stats.favorGainSum) end
    return 0
end
local function popPouch(char, econ, tier)
    local pools = DB.pouches[char]; local pool = pools and pools[tier]
    if pool and #pool > 0 then return table.remove(pool, 1) end
    local oldest, owner
    for c, tiers in pairs(DB.pouches) do
        local p = tiers[tier]
        if Store.DeriveEcon(c) == econ and p and p[1] and (not oldest or p[1].at < oldest.at) then oldest, owner = p[1], p end
    end
    if owner then return table.remove(owner, 1) end
end
local function dailyStats(row, day)
    local typ, e = row.type, row.extra
    if typ == "MAIL_ITEM" then
        if e.serviceGroup and e.serviceRole == "output_out" and (row.cogs or 0) > 0 then
            local d = ensure(ensure(DB.dayStats, day), row.char)
            local cogs = tonumber(row.cogs) or 0
            d.serviceCogs = (d.serviceCogs or 0) + cogs
            d.profitDelta = (d.profitDelta or 0) - cogs
        end
        return
    end
    local d = ensure(ensure(DB.dayStats, day), row.char)
    local function add(k, n) d[k] = (d[k] or 0) + (tonumber(n) or 0) end
    if sellTypes[typ] then
        local fee = tonumber(e.fee) or 0; local gross = tonumber(e.gross) or max(0, row.total+fee)
        add("salesGross", gross); add("profitDelta", gross - fee - (row.cogs or 0))
    elseif buyTypes[typ] then
        if not (e.serviceGroup and e.serviceRole == "mat_in" and row.total == 0) then
            add("buySpent", math.abs(row.total))
        end
    elseif typ == "MONEY_TRANSFER" and e.serviceGroup and e.serviceRole == "fee" and row.total > 0 then
        add("serviceFee", row.total); add("salesGross", row.total); add("profitDelta", row.total)
    elseif typ == "CRAFT" and e.serviceGroup and e.serviceRole == "craft" and e.serviceExpensed == true and (row.cogs or 0) > 0 then
        add("serviceCogs", row.cogs); add("profitDelta", -(row.cogs or 0))
    elseif typ == "AH_CANCEL" or typ == "AH_EXPIRE" then add("depLost", e.depLost); add("profitDelta", -(e.depLost or 0))
    elseif typ == "ADJUST" then add("adjustTotal", row.total)
    elseif typ == "WRIT_TURNIN" then
        add("writCost", row.cogs); add("writQuestCash", row.total); add("writRep", e.rep); add("writsDone", row.qty)
        local tier = e.pouchTier
        if not tier and ns.Model and ns.Model.GetIndexes then local w = ns.Model.GetIndexes().WRIT_BY_ITEM[row.itemID]; tier = w and w.tier end
        if not tier then local h = H(); if h and h.WRITS then for _, w in ipairs(h.WRITS) do if w.itemID == row.itemID then tier = w.tier; break end end end end
        if tier then local td = ensure(ensure(d, "tiers"), tier); td.writs=(td.writs or 0)+row.qty; td.cost=(td.cost or 0)+(row.cogs or 0); td.cash=(td.cash or 0)+row.total; td.rep=(td.rep or 0)+(e.rep or 0) end
    elseif typ == "POUCH_MONEY" then
        add("pouchCash", row.total)
        local tier = e.tier or row.ref
        if tier then local td=ensure(ensure(d,"tiers"),tier); td.refund=(td.refund or 0)+row.total end
    elseif typ == "CRATE_TURNIN" then add("crateCost", row.cogs); add("crateCash", max(0,row.total)); add("favorGained", e.favor); add("cratesDone", row.qty)
    elseif typ == "FAVOR_GAIN" then add("favorGained", tonumber(e.favor) or row.qty) end
end
local function itemMeta(row)
    if row.itemID<=0 then return end
    local e=row.extra or {}
    if row.type=="MAIL_ITEM" then return end
    if e.serviceGroup and (e.serviceRole=="mat_in" or e.serviceRole=="output_out") then return end
    local meta=ensure(ensure(DB.itemStats,row.econ),row.itemID)
    local function update(m)
        if buyTypes[row.type] then
            local u=row.qty>0 and math.abs(row.total)/row.qty or row.unit
            if u>0 then
                m.minBuy=min(m.minBuy or u,u); m.maxBuy=max(m.maxBuy or u,u)
            end
            if row.time>=(m.lastBuyTs or 0) then m.lastBuyTs=row.time; m.lastBuyUnit=u; m.lastBuyFrom=e.seller or e.counterparty end
        elseif sellTypes[row.type] then
            local u=row.qty>0 and (tonumber(e.gross) or (row.total+(tonumber(e.fee) or 0)))/row.qty or row.unit
            if u>0 then
                m.minSell=min(m.minSell or u,u); m.maxSell=max(m.maxSell or u,u)
            end
            if row.time>=(m.lastSoldTs or 0) then
                m.lastSoldTs=row.time; m.lastSoldUnit=u; m.lastSoldTo=e.buyer or e.counterparty
                m.expSinceSale=0; m.canSinceSale=0
            end
        elseif row.time>=(m.lastSoldTs or 0) then
            if row.type=="AH_EXPIRE" then m.expSinceSale=(m.expSinceSale or 0)+row.qty
            elseif row.type=="AH_CANCEL" then m.canSinceSale=(m.canSinceSale or 0)+row.qty end
        end
    end
    update(meta)
    local variant=e.itemString or e.variant
    if variant then update(ensure(ensure(meta,"variants"),variant)) end
end
function Store.EventID(row,day,index)
    local extra = type(row) == "table" and type(row.extra) == "table" and row.extra or nil
    return (extra and extra.eid) or ((day or Store.DayKey(type(row) == "table" and row.time or nil))..":"..tostring(index or 0))
end
local positiveQtyTypes = {
    AH_BUY=true, AH_SELL=true, AH_CANCEL=true, AH_EXPIRE=true,
    VENDOR_BUY=true, VENDOR_SELL=true, VENDOR_BUYBACK=true,
    COD_BUY=true, COD_SELL=true, TRADE_BUY=true, TRADE_SELL=true,
    DESTROY=true, DISENCHANT_BROKEN=true, DISENCHANT_RECEIVE=true,
    MAIL_ITEM=true, LOOT=true, GATHER=true,
}
function Store.Append(row)
    if not writable() or type(row) ~= "table" or not Store.TYPES[row.type] then return nil end
    for _,k in ipairs({"time","itemID","qty","unit","total","cogs"}) do
        local n=row[k]~=nil and tonumber(row[k])
        if row[k]~=nil and (not n or n~=n or n==math.huge or n==-math.huge) then return nil end
    end
    if type(row.extra)=="table" then for _,k in ipairs({"rep","gross","fee","deposit","depositReturned","saleAt","estUnits","unitPrice","reagentCost","bundleCost","favor","favorCopperValue","reqItemID","reqQty","replayOrder","spellID","casts"}) do
        local v=row.extra[k]; if v~=nil and (type(v)~="number" or v~=v or v==math.huge or v==-math.huge) then return nil end
    end end
    local checkQty = tonumber(row.qty) or 0
    if checkQty < 0 then return nil end
    if positiveQtyTypes[row.type] and checkQty <= 0 then return nil end
    if row.type == "CRAFT" and checkQty <= 0 and (tonumber(row.itemID) or 0) > 0 and not (type(row.extra) == "table" and row.extra.serviceSpell ~= nil) then return nil end
    local perfT0 = (host._consolePerfOn == true and _G.debugprofilestop) and _G.debugprofilestop() or nil
    local curChar, curEcon = Store.CurrentCharAndEcon()
    row.time = tonumber(row.time) or Store.Now(); row.char = row.char or curChar; row.econ = row.econ or Store.DeriveEcon(row.char, curEcon)
    row.itemID=tonumber(row.itemID) or 0; row.qty=tonumber(row.qty) or 0; row.unit=tonumber(row.unit) or 0
    row.total=floor((tonumber(row.total) or 0)+0.5); row.where=tostring(row.where or ""); row.ref=row.ref and tostring(row.ref) or nil
    row.extra=type(row.extra)=="table" and row.extra or {}; row.cogs=tonumber(row.cogs)
    local storedDay = row._day
    row._day = nil
    local day = (Store._replaying and type(storedDay) == "string" and storedDay ~= "") and storedDay or Store.DayKey(row.time)
    local char, econ, id, qty, total, typ, e = row.char, row.econ, row.itemID, row.qty, row.total, row.type, row.extra
    if not e.eid then DB.stats.nextEventID=(DB.stats.nextEventID or 0)+1; e.eid=day..":e"..DB.stats.nextEventID end
    if not e.replayOrder then e.replayOrder=replayOrder() end
    if typ=="AUCTION_LOG" then e.nonCash=true; if total~=0 then e.logAmount=total end; row.total=0; total=0 end
    if typ=="MAIL_ITEM" then e.nonCash=true; row.total=0; total=0; row.unit=0 end
    if not Store._replaying and type(e.serviceGroup)=="string" and e.serviceGroup~="" then
        local sgSalt, sgNum = e.serviceGroup:match("^svc:([^:]+):(%d+)$")
        if e.imported==true then
            local localSalt = DB.stats.serviceSalt
            if not sgSalt or (localSalt and sgSalt == localSalt) then
                local remoteOrigin=(type(e.originID)=="string" and e.originID:match("^([^/]+)/")) or "import"
                local map=ensure(DB.stats,"importedServiceGroups")
                local mapKey=remoteOrigin.."|"..e.serviceGroup
                if map[mapKey] then
                    e.serviceGroup=map[mapKey]
                else
                    local nextId=(DB.stats.nextServiceGroupID or 0)+1
                    DB.stats.nextServiceGroupID=nextId
                    local prefix = (type(localSalt)=="string" and localSalt~="") and ("svc:"..localSalt..":") or "svc:"
                    local mapped=prefix..tostring(nextId)
                    map[mapKey]=mapped
                    e.serviceGroup=mapped
                end
            end
        else
            local sn=tonumber(sgNum or e.serviceGroup:match("^svc:(%d+)$"))
            if sn and (not sgSalt or sgSalt == DB.stats.serviceSalt) and sn>(DB.stats.nextServiceGroupID or 0) then
                DB.stats.nextServiceGroupID=sn
            end
        end
    end
    Store._appending=true
    DB.stats.chars[char] = true
    if row.where ~= "" then DB.stats.zones[row.where] = true end
    local skipRecon = row.skipRecon == true; row.skipRecon = nil
    if skipRecon then e.reconSkip=true end
    local isHistorical = (e.tsm ~= nil and e.tsm ~= false)
    local firstChanged = false
    if not isHistorical then
        local prevFirst = DB.stats.firstLive[char]
        DB.stats.firstLive[char] = min(prevFirst or row.time, row.time)
        firstChanged = (DB.stats.firstLive[char] ~= prevFirst)
        if typ ~= "ADJUST" and not skipRecon and not e.reconSkip and not e.nonCash then local recon=ensure(DB.stats.recon,char); recon.recorded=(recon.recorded or 0)+total end
    end
    local r = (typ ~= "MAIL_ITEM") and roll(day,char,id) or nil
    local needsServiceRebuild = false
    if not row.skipLifecycle then
        local sg = (type(e.serviceGroup)=="string" and e.serviceGroup~="") and e.serviceGroup or nil
        local custody = Store._replayCustody or liveCustody
        local serviceGroups = Store._replayServiceGroups or liveServiceGroups
        local sgrp = sg and serviceGroups and serviceGroups[sg] or nil
        if sg and not Store._replaying then
            if not sgrp then
                sgrp = { hasOutputOut = false, hasFee = false, hasCraft = false, hasMatIn = false, hasUnexpensedCraft = false, roles = {} }
                serviceGroups[sg] = sgrp
            end
            local sr = type(e.serviceRole) == "string" and e.serviceRole or nil
            if sr and sr ~= "" then
                sgrp.roles[sr] = (sgrp.roles[sr] or 0) + 1
                if sr == "output_out" then sgrp.hasOutputOut = true
                elseif sr == "fee" then sgrp.hasFee = true
                elseif sr == "craft" then sgrp.hasCraft = true
                elseif sr == "mat_in" then sgrp.hasMatIn = true end
            end
        end
        if isHistorical then
            if r then
                if buyTypes[typ] then
                    r.bought=r.bought+qty; r.spent=r.spent+math.abs(total)
                elseif sellTypes[typ] then
                    local fee=tonumber(e.fee) or 0; local gross=tonumber(e.gross) or max(0,total+fee)
                    r.sold=r.sold+qty; r.gross=r.gross+gross; r.fee=r.fee+fee; r.cogs=r.cogs+(row.cogs or 0); r.estUnits=r.estUnits+(tonumber(e.estUnits) or 0)
                    if typ=="AH_SELL" then r.ahSold=(r.ahSold or 0)+qty; r.ahGross=(r.ahGross or 0)+gross end
                elseif typ == "AH_CANCEL" then r.cancelled=r.cancelled+qty
                elseif typ == "AH_EXPIRE" then r.expired=r.expired+qty end
            end
        elseif sg and (buyTypes[typ] or typ=="MAIL_ITEM") and e.serviceRole=="mat_in" then
            if id > 0 and qty > 0 and custody then
                local pool=ensure(custody,sg)
                pool[id]=(pool[id] or 0)+qty
            end
            if r and total ~= 0 then
                r.bought=r.bought+qty; r.spent=r.spent+math.abs(total)
            end
        elseif sg and (sellTypes[typ] or typ=="MAIL_ITEM") and e.serviceRole=="output_out" then
            if not Store._replaying and not Store._suppressNotify and sgrp and sgrp.hasUnexpensedCraft then
                needsServiceRebuild = true
            end
            local excessCost,excessMissing,excessDE=0,0,nil
            if id > 0 and qty > 0 then
                local pool=custody and custody[sg] or nil
                local fromCustody=0
                if pool and (pool[id] or 0) > 0 then
                    fromCustody=min(qty,pool[id])
                    pool[id]=pool[id]-fromCustody
                    if pool[id] <= 0 then pool[id]=nil end
                end
                local rem=qty-fromCustody
                if rem > 0 then
                    excessCost,excessMissing,excessDE=consumeCost(econ,id,rem,nil,row.time)
                end
            end
            if sellTypes[typ] then
                local fee=tonumber(e.fee) or 0; local gross=tonumber(e.gross) or max(0,total+fee)
                if typ=="AH_SELL" then
                    local matched, _, dt=Store.CloseUnits(char,id,qty,"sell",tonumber(e.saleAt) or row.time,{unit=row.unit,name=e.name})
                    if r then r.dtSum=r.dtSum+dt; r.dtUnits=r.dtUnits+matched end
                end
                if row.cogs==nil or e.recomputeCost or typ=="TRADE_SELL" or Store._replaying then
                    row.cogs=excessCost
                    e.autoCost=true; e.recomputeCost=nil
                    if excessMissing > 0 then e.est=1; e.estUnits=excessMissing else e.est=nil; e.estUnits=nil end
                    applyDeOrigin(e, excessDE, qty, true)
                end
                if r then
                    r.sold=r.sold+qty; r.gross=r.gross+gross; r.fee=r.fee+fee; r.cogs=r.cogs+(row.cogs or 0); r.estUnits=r.estUnits+(tonumber(e.estUnits) or 0)
                    if typ=="AH_SELL" then r.ahSold=(r.ahSold or 0)+qty; r.ahGross=(r.ahGross or 0)+gross end
                end
            else
                row.cogs=excessCost
                e.autoCost=true; e.recomputeCost=nil
                if excessMissing > 0 then e.est=1; e.estUnits=excessMissing else e.est=nil; e.estUnits=nil end
            end
        elseif typ=="MAIL_ITEM" then
            row.cogs=nil; e.autoCost=nil; e.recomputeCost=nil; e.est=nil; e.estUnits=nil
        elseif buyTypes[typ] then
            if id > 0 and qty > 0 then
                Store.AddBasis(econ,id,qty,math.abs(total),nil,"buy")
                if typ == "AH_BUY" and type(char) == "string" and char ~= "" then
                    local lbChar = ensure(ensure(DB, "lastItemBuyAt"), char)
                    local bt = tonumber(row.time) or 0
                    if bt > (tonumber(lbChar[id]) or 0) then lbChar[id] = bt end
                end
            end
            if r then r.bought=r.bought+qty; r.spent=r.spent+math.abs(total) end
        elseif typ == "AH_POST" then
            if id > 0 and qty > 0 then
                local lotBase = (e.variant ~= nil and type(e.baseName) == "string" and e.baseName ~= "") and e.baseName or nil
                local relisted, repriced, lot=Store.PostLot(char,econ,id,qty,row.unit,max(0,-total),row.time,e.name,e.auctionID,lotBase)
                row._lot=lot
                if r then r.posted=r.posted+qty; r.relisted=r.relisted+relisted; r.repriced=r.repriced+repriced end
                e.relisted=relisted>0 and relisted or nil; e.repriced=repriced>0 and repriced or nil
            end
        elseif sellTypes[typ] then
            local fee=tonumber(e.fee) or 0; local gross=tonumber(e.gross) or max(0,total+fee)
            if typ=="AH_SELL" then local matched, _, dt=Store.CloseUnits(char,id,qty,"sell",tonumber(e.saleAt) or row.time,{unit=row.unit,name=e.name}); if r then r.dtSum=r.dtSum+dt; r.dtUnits=r.dtUnits+matched end end
            if (row.cogs==nil or e.recomputeCost) and id>0 and qty>0 then
                local cost,missing,deConsumed=consumeCost(econ,id,qty,nil,row.time); row.cogs=cost
                e.autoCost=true; e.recomputeCost=nil
                if missing>0 then e.est=1; e.estUnits=missing end
                applyDeOrigin(e, deConsumed, qty, Store._replaying)
            end
            if r then
                r.sold=r.sold+qty; r.gross=r.gross+gross; r.fee=r.fee+fee; r.cogs=r.cogs+(row.cogs or 0); r.estUnits=r.estUnits+(tonumber(e.estUnits) or 0)
                if typ=="AH_SELL" then r.ahSold=(r.ahSold or 0)+qty; r.ahGross=(r.ahGross or 0)+gross end
            end
        elseif typ=="AH_CANCEL" or typ=="AH_EXPIRE" then
            local _,dep=Store.CloseUnits(char,id,qty,typ=="AH_CANCEL" and "cancel" or "expire",row.time,{auctionID=e.auctionID,unit=e.unitPrice or row.unit})
            if typ=="AH_CANCEL" then dep=dep+max(0,-total); if r then r.cancelled=r.cancelled+qty end elseif r then r.expired=r.expired+qty end
            e.depLost=dep; if r then r.depLost=r.depLost+dep end
        elseif typ=="CRAFT" then
            if sg and e.serviceRole=="craft" then
                local cost=tonumber(e.reagentCost) or (not e.reagentInputs and tonumber(row.cogs))
                if type(e.reagents)=="table" then
                    local encoded={}; for _,v in ipairs(e.reagents) do encoded[#encoded+1]=(v.itemID or v[1])..":"..(v.qty or v[2]) end
                    e.reagentInputs=table.concat(encoded,";")
                    local pool=custody and ensure(custody,sg) or nil
                    cost=0
                    for _, reagent in ipairs(e.reagents) do
                        local rid=tonumber(reagent.itemID or reagent[1]) or 0
                        local rqty=tonumber(reagent.qty or reagent[2]) or 0
                        if rid > 0 and rqty > 0 then
                            local fromCustody=0
                            if pool and (pool[rid] or 0) > 0 then
                                fromCustody=min(rqty,pool[rid])
                                pool[rid]=pool[rid]-fromCustody
                                if pool[rid] <= 0 then pool[rid]=nil end
                            end
                            local rem=rqty-fromCustody
                            if rem > 0 then
                                cost=cost+consumeCost(econ,rid,rem,true,row.time)
                            end
                        end
                    end
                    e.reagents=nil
                end
                e.recomputeCost=nil
                local ownCost=cost or 0
                row.cogs=ownCost
                local grp=serviceGroups and serviceGroups[sg] or nil
                if (grp and grp.hasOutputOut) or e.serviceExpensed==true or id <= 0 or qty <= 0 then
                    e.serviceExpensed=true
                    if id > 0 and qty > 0 and custody then
                        local pool=ensure(custody,sg)
                        pool[id]=(pool[id] or 0)+qty
                    end
                else
                    e.serviceExpensed=nil
                    if grp and not Store._replaying then grp.hasUnexpensedCraft = true end
                    Store.AddBasis(econ,id,qty,ownCost,nil,"craft")
                end
            else
                e.serviceExpensed=nil
                local cost=tonumber(e.reagentCost) or (not e.reagentInputs and tonumber(row.cogs))
                if type(e.reagents)=="table" then
                    local encoded={}; for _,v in ipairs(e.reagents) do encoded[#encoded+1]=(v.itemID or v[1])..":"..(v.qty or v[2]) end
                    e.reagentInputs=table.concat(encoded,";")
                    cost=0
                    for _, reagent in ipairs(e.reagents) do cost=cost+consumeCost(econ,reagent.itemID or reagent[1],reagent.qty or reagent[2],true,row.time) end
                    e.reagents=nil
                end
                e.recomputeCost=nil
                if cost then
                    if id > 0 and qty > 0 then Store.AddBasis(econ,id,qty,cost,nil,"craft") end
                    row.cogs=cost
                end
            end
        elseif typ=="DESTROY" and id>0 and qty>0 then
            local cost=Store.ConsumeBasis(econ,id,qty,{time=row.time}); row.cogs=cost
            local outputs,weight={},0
            e.outputWeights=e.outputWeights or e.outputs
            for oid,oq,alloc in tostring(e.outputWeights or ""):gmatch("(%d+):(%d+):(%d+)") do
                local o={itemID=tonumber(oid),qty=tonumber(oq),allocCost=tonumber(alloc)}
                outputs[#outputs+1]=o; weight=weight+o.allocCost
            end
            local units=0; for _,o in ipairs(outputs) do units=units+o.qty end
            local used,encoded=0,{}
            -- Proportional integer allocation; the final output receives the copper remainder.
            for i,o in ipairs(outputs) do
                o.allocCost=i==#outputs and cost-used or floor(cost*(weight>0 and o.allocCost/weight or o.qty/max(1,units)))
                used=used+o.allocCost; Store.AddBasis(econ,o.itemID,o.qty,o.allocCost,nil,"destroy")
                encoded[#encoded+1]=o.itemID..":"..o.qty..":"..o.allocCost
            end
            e.outputs=table.concat(encoded,";"); e.nonCash=true
        elseif typ=="DISENCHANT_BROKEN" and id>0 and qty>0 then
            local cost=Store.ConsumeBasis(econ,id,qty,{time=row.time}); row.cogs=cost
            row.profit=0
            e.nonCash=true
            e.deSrcCost=cost
        elseif typ=="DISENCHANT_RECEIVE" and id>0 and qty>0 then
            local basis=max(0,tonumber(e.allocBasis) or 0)
            local srcID=tonumber(e.srcItemID) or 0
            local srcName=(type(e.srcName)=="string" and e.srcName~="" and e.srcName)
                or (type(row.where)=="string" and row.where:match("^From:%s*(.+)$"))
                or (ns.Model and ns.Model.ItemName and srcID>0 and ns.Model.ItemName(srcID))
                or (srcID>0 and ("Item #"..tostring(srcID)) or nil)
            if srcID>0 and (type(e.srcName)~="string" or e.srcName=="") and srcName then e.srcName=srcName end
            Store.AddBasis(econ,id,qty,basis,srcID>0 and {srcItemID=srcID,srcName=srcName} or nil,"de")
            row.profit=0
            e.nonCash=true
        elseif typ=="WRIT_TURNIN" then
            if row.cogs==nil then e.autoCost=true; row.cogs=consumeCost(econ,id,1,true,row.time)+consumeCost(econ,e.reqItemID,e.reqQty,nil,row.time) end
            if e.pouchTier then local p=ensure(ensure(DB.pouches,char),e.pouchTier); p[#p+1]={writItemID=id,questID=e.questID,at=row.time} end
        elseif typ=="POUCH_MONEY" then
            local tier=e.tier or row.ref
            local popped=tier and popPouch(char,econ,tier); if popped then e.writItemID=popped.writItemID end
        elseif typ=="CRATE_TURNIN" then
            if row.cogs==nil then
                e.autoCost=true
                row.cogs=consumeCost(econ,id,max(1,qty),true,row.time)+(tonumber(e.bundleCost) or tonumber(e.reagentCost) or 0)
                if type(e.bundles)=="table" then
                    local inputs={}; for _, b in ipairs(e.bundles) do
                        inputs[#inputs+1]=(b.itemID or b[1])..":"..(b.qty or b[2]); row.cogs=row.cogs+consumeCost(econ,b.itemID or b[1],b.qty or b[2],true,row.time)
                    end
                    e.bundleInputs=table.concat(inputs,";"); e.bundles=nil
                end
            end
            DB.stats.favorCostSum=DB.stats.favorCostSum+(row.cogs or 0)-max(0,total); DB.stats.favorGainSum=DB.stats.favorGainSum+(tonumber(e.favor) or 0)
        elseif typ=="FAVOR_GAIN" then DB.stats.favorGainSum=DB.stats.favorGainSum+(tonumber(e.favor) or qty)
        elseif typ=="FAVOR_SPEND" then
            local favor=tonumber(e.favor) or qty
            if e.favorCopperValue==nil then e.favorCopperValue=floor(favor*Store.GetRunningFavorPrice()+0.5) end
            if id>0 and qty>0 then Store.AddBasis(econ,id,qty,max(0,-total)+(tonumber(e.favorCopperValue) or 0),nil,"favor") end
        end
    end
    itemMeta(row)
    dailyStats(row,day)
    local d=ensure(DB.days,day)
    if d.s then d.r=Store.UnpackDayString(d.s); d.s=nil end
    d.r=d.r or {}; d.r[#d.r+1]=row
    if personalEquip.ahTypes[typ] and personalEquip.invalidateDay then
        personalEquip.invalidateDay(day)
    end
    Store._appending=nil
    if needsServiceRebuild then
        Store.Rebuild()
        local rebuiltDay = DB.days[day]
        local rebuiltList = rebuiltDay and (rebuiltDay.r or (rebuiltDay.s and Store.UnpackDayString(rebuiltDay.s))) or nil
        if type(rebuiltList) == "table" and e.eid then
            for i = #rebuiltList, 1, -1 do
                local rr = rebuiltList[i]
                if rr and rr.extra and rr.extra.eid == e.eid then
                    row = rr
                    break
                end
            end
        end
    else
        changed(row,nil,firstChanged or nil)
    end
    if perfT0 and host.ConsoleEngine and host.ConsoleEngine.RecordTxTiming then
        host.ConsoleEngine.RecordTxTiming(typ, _G.debugprofilestop() - perfT0)
    end
    return row
end
function Store.AddLoot(itemID, source, zone, qty, opts)
    if not writable() then return end
    opts=opts or {}; local curChar,curEcon=Store.CurrentCharAndEcon()
    local t=opts.time or Store.Now(); local day=Store.DayKey(t); local char=opts.char or curChar; local econ=opts.econ or Store.DeriveEcon(char,curEcon)
    local rawID=(itemID==nil) and 0 or tonumber(itemID)
    local numQty=tonumber(qty)
    if not finite(rawID) or rawID<0 or rawID~=floor(rawID) then return end
    if not finite(numQty) or numQty<=0 then return end
    itemID, qty = rawID, numQty
    zone=(zone and zone~="") and tostring(zone):gsub("|","/") or "Unknown"; source=(source and source~="") and tostring(source):gsub("|","/") or "Mob"
    DB.stats.chars[char]=true; DB.stats.zones[zone]=true; DB.stats.zones[zone.." ("..source..")"]=true
    local counters=ensure(ensure(DB.loot,day),char); local key
    if itemID==0 or source=="Money" then
        key="0|Money|"..zone; local recon=ensure(DB.stats.recon,char); recon.recorded=(recon.recorded or 0)+qty
        DB.basisEvents[#DB.basisEvents+1]={time=t,char=char,cash=qty,order=replayOrder()}
    else
        key=tostring(itemID).."|"..source.."|"..zone
        Store._basisTime=t; Store._suppressBasisChanged=true
        local okB,errB=pcall(Store.AddBasis,econ,itemID,qty,0,nil,"loot")
        Store._suppressBasisChanged=nil; Store._basisTime=nil
        if not okB then error(errB) end
        local r=roll(day,char,itemID); r.looted=r.looted+qty
    end
    counters[key]=(counters[key] or 0)+qty
    local prevFirst=DB.stats.firstLive[char]
    DB.stats.firstLive[char]=min(prevFirst or t,t)
    changed(nil,"loot",DB.stats.firstLive[char]~=prevFirst or nil)
end

local function numberString(n)
    if n==floor(n) and n>-100000000000000 and n<100000000000000 then return tostring(n) end
    return string.format("%.17g",n)
end
local packedFields={"time","char","econ","type","where","itemID","qty","unit","total","cogs","ref"}
-- Bounded scalar caches avoid repeating CRT float conversion when the same
-- packed history is queried again. They contain no rows or character objects.
local preciseNumbers, preciseCount = {}, 0
local decodedNumbers, decodedCount = {}, 0
local emptyExtra, packValues, lenPrefixCache = {}, {}, {}
local function lengthPrefix(len)
    local prefix=lenPrefixCache[len]
    if not prefix then
        prefix=tostring(len)..":"
        -- Cache only short lengths so arbitrary payloads cannot grow it forever.
        if len<=4096 then lenPrefixCache[len]=prefix end
    end
    return prefix
end
function Store.PackRows(rows)
    local type,tostring,floor,huge=type,tostring,floor,math.huge
    local pairs,ipairs,strformat=pairs,ipairs,string.format
    local nRows=#rows
    local nPacked=#packedFields
    local numCache,numCount=preciseNumbers,preciseCount
    local fields,seen,extraRows={},{},{}
    for i=1,nPacked do fields[i]=packedFields[i] end
    for i=1,nRows do
        local row=rows[i]
        row._lot=nil
        row._day=nil
        local ex=row.extra
        if ex then
            extraRows[i]=ex
            for k,v in pairs(ex) do
                if not seen[k] then
                    local typ=type(v)
                    if typ=="number" or typ=="boolean" or typ=="string" then fields[#fields+1]=k; seen[k]=true end
                end
            end
        else extraRows[i]=emptyExtra end
    end
    local nFields=#fields
    if nFields>nPacked then
        local extras={}; for i=nPacked+1,nFields do extras[#extras+1]=fields[i] end
        table.sort(extras,function(a,b) if type(a)~=type(b) then return type(a)<type(b) end; return a<b end)
        for i=1,#extras do fields[nPacked+i]=extras[i] end
    end
    local parts={"MM1:",nRows,":",nFields-nPacked,":"}; local p=5; local encoded={}
    local function field(v)
        if v==nil then return "z:" end
        local typ=type(v)
        if typ=="number" and (v~=v or v==huge or v==-huge) then return "z:" end
        local enc=encoded[v]
        if enc==nil then
            enc=(typ=="number" and "n"..numberString(v)..":") or (typ=="boolean" and (v and "t:" or "f:")) or (typ=="string" and "s"..lengthPrefix(#v)..v) or "z:"
            encoded[v]=enc
        end
        return enc
    end
    for col=nPacked+1,nFields do p=p+1; parts[p]=field(fields[col]) end
    for col=1,nFields do
        local key=fields[col]
        local source=col<=nPacked and rows or extraRows
        local first=source[1] and source[1][key]
        local constant=true
        for i=2,nRows do if source[i][key]~=first then constant=false; break end end
        local kind=type(first); local numeric,strings=kind=="number",kind=="string"
        local integers,large=numeric,false
        local values=packValues
        if not constant then
            for i=1,nRows do
                local value=source[i][key]; values[i]=value
                if type(value)~=kind then numeric=false; strings=false; integers=false
                elseif numeric and (value~=value or value==huge or value==-huge) then numeric=false; integers=false
                elseif integers then
                    if value~=floor(value) or value < -9007199254740992 or value > 9007199254740992 then integers=false
                    elseif value<=-100000000000000 or value>=100000000000000 then large=true end
                end
            end
        end
        if constant then p=p+1; parts[p]="c"..field(first)
        elseif numeric then
            p=p+1; parts[p]="n"
            if integers then
                -- Lua 5.1 concat uses 14 significant digits for numbers. Format
                -- large exact integers explicitly so this fast path stays lossless.
                if large then
                    for i=1,nRows do
                        local v=values[i]; local s=numCache[v]
                        if not s then
                            s=strformat("%.17g",v)
                            if numCount>=4096 then numCache={}; numCount=0 end
                            numCache[v]=s; numCount=numCount+1
                        end
                        values[i]=s
                    end
                else
                    for i=1,nRows do
                        local v=values[i]; local s=numCache[v]
                        if not s then
                            s=tostring(v)
                            if numCount>=4096 then numCache={}; numCount=0 end
                            numCache[v]=s; numCount=numCount+1
                        end
                        values[i]=s
                    end
                end
            else
                for i=1,nRows do
                    local v=values[i]; local s=numCache[v]
                    if not s then
                        s=strformat("%.17g",v)
                        if numCount>=4096 then numCache={}; numCount=0 end
                        if v==v then numCache[v]=s; numCount=numCount+1 end
                    end
                    values[i]=s
                end
            end
            parts[p+1]=tconcat(values,",",1,nRows); parts[p+2]=","; parts[p+3]=":"; p=p+3
        elseif strings then
            p=p+1; parts[p]="s"
            for i=1,nRows do
                local value=values[i]
                local len=#value
                local lp=lenPrefixCache[len] or lengthPrefix(len)
                parts[p+1]=lp; parts[p+2]=value; p=p+2
            end
        else
            p=p+1; parts[p]="v"
            for i=1,nRows do p=p+1; parts[p]=field(values[i]) end
        end
    end
    -- Constant columns and bulk numeric formatting keep packing within one frame.
    preciseNumbers,preciseCount=numCache,numCount
    if nRows > 256 then
        packValues = {}
    else
        for i = 1, nRows do packValues[i] = nil end
    end
    return tconcat(parts)
end
function Store.PackDay(day)
    if not writable() then return end
    local d=DB.days[day]; if not d or d.s then return d and d.s end
    d.s=Store.PackRows(d.r or {}); d.r=nil; Store._bytesCacheVer=nil
    if personalEquip.invalidateDay then personalEquip.invalidateDay(day) end
    return d.s
end
function Store.UnpackDayString(str)
    local strfind,strsub,tonumber,strbyte=strfind,strsub,tonumber,string.byte
    local work=Store._prepareCheckpoint
    local numberCache,numberCount=decodedNumbers,decodedCount
    local rows,decoded,scalars={},{},{}
    if type(str)=="string" and str:sub(1,4)=="MM1:" then
        local count,extras,pos=str:match("^MM1:(%d+):(%d+):()")
        count,extras=tonumber(count),tonumber(extras)
        local strLen=#str
        if not count or not extras or not pos or count<0 or extras<0 or count>100000 or extras>64 or (count*(11+extras))>2000000 then return rows end
        local function scalar()
            if not pos then return nil end
            local typ,value,nextPos=str:match("^([snzft])([^:]*):()",pos)
            if not nextPos then pos=nil; return nil end
            pos=nextPos
            if typ=="s" then
                local len=tonumber(value)
                if not len or len~=len or len==math.huge or len<0 or (pos+len-1)>strLen then pos=nil; return nil end
                local finish=pos+len; value=str:sub(pos,finish-1); pos=finish
            elseif typ=="n" then value=tonumber(value)
            elseif typ=="t" then value=true elseif typ=="f" then value=false else value=nil end
            return value
        end
        local fields,hasDeOriginPack={},false
        for _,key in ipairs(packedFields) do fields[#fields+1]=key end
        for i=1,extras do
            local key=scalar()
            local kt=type(key)
            if not ((kt=="string" and key~="") or (kt=="number" and key==key and key~=math.huge and key~=-math.huge)) then
                return {}
            end
            if key=="deOriginPack" then hasDeOriginPack=true end
            fields[#fields+1]=key
        end
        local extraRows={}
        -- Nil constructor fields reserve row capacity without adding absent keys.
        if work then
            for i=1,count do
                if i%40==0 then work() end
                local ex={}; rows[i]={extra=ex,time=nil,char=nil,econ=nil,type=nil,where=nil,itemID=nil,qty=nil,unit=nil,total=nil,cogs=nil,ref=nil}
                if extras>0 then extraRows[i]=ex end
            end
        elseif extras>0 then
            for i=1,count do
                local ex={}; extraRows[i]=ex
                rows[i]={extra=ex,time=nil,char=nil,econ=nil,type=nil,where=nil,itemID=nil,qty=nil,unit=nil,total=nil,cogs=nil,ref=nil}
            end
        else
            for i=1,count do rows[i]={extra={},time=nil,char=nil,econ=nil,type=nil,where=nil,itemID=nil,qty=nil,unit=nil,total=nil,cogs=nil,ref=nil} end
        end
        local nPacked=#packedFields
        local nFields=#fields
        for col=1,nFields do
            local key=fields[col]
            if not pos or pos>strLen then break end
            local targets=col<=nPacked and rows or extraRows
            local mode=strsub(str,pos,pos); pos=pos+1
            if mode=="c" then
                local value=scalar()
                if work then
                    for i=1,count do if i%40==0 then work() end; targets[i][key]=value end
                elseif value~=nil then
                    for i=1,count do targets[i][key]=value end
                end
            elseif mode=="n" then
                if work then
                    for i=1,count do
                        if i%40==0 then work() end
                        local comma=strfind(str,",",pos,true)
                        if not comma then pos=nil; break end
                        local token=strsub(str,pos,comma-1)
                        local value=numberCache[token]
                        if value==nil then
                            value=tonumber(token)
                            if numberCount>=4096 then numberCache={}; numberCount=0 end
                            numberCache[token]=value; numberCount=numberCount+1
                        end
                        targets[i][key]=value; pos=comma+1
                    end
                else
                    for i=1,count do
                        local comma=strfind(str,",",pos,true)
                        if not comma then pos=nil; break end
                        local token=strsub(str,pos,comma-1)
                        local value=numberCache[token]
                        if value==nil then
                            value=tonumber(token)
                            if numberCount>=4096 then numberCache={}; numberCount=0 end
                            numberCache[token]=value; numberCount=numberCount+1
                        end
                        targets[i][key]=value; pos=comma+1
                    end
                end
                if pos then pos=pos+1 end
            elseif mode=="s" then
                if work then
                    for i=1,count do
                        if i%40==0 then work() end
                        local len=0; local b=strbyte(str,pos)
                        while b and b~=58 do
                            if b<48 or b>57 then b=nil; break end
                            len=len*10+(b-48); pos=pos+1; b=strbyte(str,pos)
                        end
                        if not b then pos=nil; break end
                        local nextPos=pos+1+len
                        if nextPos>strLen+1 then pos=nil; break end
                        targets[i][key]=strsub(str,pos+1,nextPos-1); pos=nextPos
                    end
                else
                    for i=1,count do
                        local len=0; local b=strbyte(str,pos)
                        while b and b~=58 do
                            if b<48 or b>57 then b=nil; break end
                            len=len*10+(b-48); pos=pos+1; b=strbyte(str,pos)
                        end
                        if not b then pos=nil; break end
                        local nextPos=pos+1+len
                        if nextPos>strLen+1 then pos=nil; break end
                        targets[i][key]=strsub(str,pos+1,nextPos-1); pos=nextPos
                    end
                end
            elseif mode=="v" then
                if work then
                    for i=1,count do if i%40==0 then work() end; if not pos then break end; targets[i][key]=scalar() end
                else
                    for i=1,count do if not pos then break end; targets[i][key]=scalar() end
                end
            else
                break
            end
        end
        decodedNumbers,decodedCount=numberCache,numberCount
        if hasDeOriginPack then
            for i=1,count do hydrateDeOrigin(rows[i]) end
        end
        return rows
    end
    local function text(s)
        if decoded[s]==nil then decoded[s]=unescape(s) end
        return decoded[s]
    end
    for line in (str or ""):gmatch("[^\n]+") do if work then work() end;
        local t,char,econ,typ,where,id,qty,unit,total,cogs,ref,extra=line:match("^([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),(.*)$")
        if t then
            local row={time=tonumber(t),char=text(char),econ=text(econ),type=text(typ),where=text(where),itemID=tonumber(id),qty=tonumber(qty),unit=tonumber(unit),total=tonumber(total),cogs=tonumber(cogs),ref=ref~="" and text(ref) or nil,extra={}}
            for pair in extra:gmatch("[^;]+") do
                local scalarValue=scalars[pair]
                if not scalarValue then
                    local at=pair:find("=",1,true)
                    if at then
                        local k,p,v=pair:sub(1,at-1),pair:sub(at+1,at+1),pair:sub(at+3)
                        local value
                        if p=="n" then value=tonumber(v) elseif p=="b" then value=v=="true" elseif p=="s" then value=text(v) end
                        scalarValue={key=text(k),value=value}; scalars[pair]=scalarValue
                    end
                end
                if scalarValue then row.extra[scalarValue.key]=scalarValue.value end
            end
            if row.extra.deOriginPack then hydrateDeOrigin(row) end
            rows[#rows+1]=row
        end
    end
    return rows
end
function Store.Chunk(items,perFrame,stepFn,doneFn)
    local idx=1; perFrame=max(1,tonumber(perFrame) or 1)
    if not (_G.C_Timer and _G.C_Timer.After) then for i,item in ipairs(items) do stepFn(item,i) end; if doneFn then doneFn() end; return end
    local function step()
        local last=min(#items,idx+perFrame-1)
        while idx<=last do local i=idx; idx=idx+1; stepFn(items[i],i) end
        if idx<=#items then _G.C_Timer.After(0,step) elseif doneFn then doneFn() end
    end
    step()
end
function Store.PackOldDays(maxDays)
    if not writable() then return end
    local today=Store.DayKey(); local days={}
    for day,d in pairs(DB.days) do if day<today and d.r then days[#days+1]=day end end
    table.sort(days); Store.Chunk(days,maxDays or 1,Store.PackDay)
end
function Store.IterDays(fromDay,toDay,fn,opts)
    if not DB or type(DB.days)~="table" then return end
    opts=opts or {}; local keys={}
    for day in pairs(DB.days) do if day>=(fromDay or "0000-00-00") and day<=(toDay or "9999-99-99") then keys[#keys+1]=day end end
    table.sort(keys,function(a,b) if opts.desc then return a>b end; return a<b end)
    for _,day in ipairs(keys) do
        local d=DB.days[day]
        if type(d)=="table" then
            local rows=type(d.r)=="table" and d.r or nil
            if rows then clearUnpackedCache(day)
            elseif type(d.s)=="string" then
                local entry=unpackedCache[day]
                if not entry or entry.raw~=d.s then
                    if not entry then
                        while unpackedCacheCount >= UNPACKED_CACHE_MAX do
                            local oldestDay, oldestTick
                            for cd, ce in pairs(unpackedCache) do
                                if oldestTick == nil or ce.tick < oldestTick then
                                    oldestDay, oldestTick = cd, ce.tick
                                end
                            end
                            if oldestDay == nil then break end
                            unpackedCache[oldestDay] = nil
                            unpackedCacheCount = unpackedCacheCount - 1
                        end
                        unpackedCacheCount = unpackedCacheCount + 1
                    end
                    unpackedCacheClock = unpackedCacheClock + 1
                    entry={raw=d.s,rows=Store.UnpackDayString(d.s),tick=unpackedCacheClock}
                    unpackedCache[day]=entry
                else
                    unpackedCacheClock = unpackedCacheClock + 1
                    entry.tick = unpackedCacheClock
                end
                rows=entry.rows
            else
                rows={}
            end
            if fn(day,rows)==false then break end
        end
    end
end
do
    local ahTypes = personalEquip.ahTypes
    local extraKeys = personalEquip.extraKeys
    local topKeys = personalEquip.topKeys
    local strbyte = string.byte

    local function ensureIndex()
        if not DB then return nil end
        local idx = personalEquip.index
        if type(idx) ~= "table" or idx.v ~= 1 then
            idx = { v = 1, days = {}, sigs = {} }
            personalEquip.index = idx
            personalEquip.refCache = {}
        else
            if type(idx.days) ~= "table" then idx.days = {} end
            if type(idx.sigs) ~= "table" then idx.sigs = {} end
        end
        return idx
    end

    function personalEquip.invalidateDay(day)
        if day == nil then return end
        personalEquip.dayVers[day] = (personalEquip.dayVers[day] or 0) + 1
        personalEquip.refCache[day] = nil
        local idx = personalEquip.index
        if type(idx) == "table" then
            if type(idx.days) == "table" then idx.days[day] = nil end
            if type(idx.sigs) == "table" then idx.sigs[day] = nil end
        end
    end

    function personalEquip.resetAll()
        personalEquip.refCache = {}
        personalEquip.dayVers = {}
        local idx = personalEquip.index
        if type(idx) == "table" then
            idx.days = {}
            idx.sigs = {}
        end
    end

    function personalEquip.pruneBefore(beforeDay)
        for day in pairs(personalEquip.refCache) do
            if day < beforeDay then personalEquip.refCache[day] = nil end
        end
        for day in pairs(personalEquip.dayVers) do
            if day < beforeDay then personalEquip.dayVers[day] = nil end
        end
        local idx = personalEquip.index
        if type(idx) == "table" then
            if type(idx.days) == "table" then
                for day in pairs(idx.days) do
                    if day < beforeDay then idx.days[day] = nil end
                end
            end
            if type(idx.sigs) == "table" then
                for day in pairs(idx.sigs) do
                    if day < beforeDay then idx.sigs[day] = nil end
                end
            end
        end
    end

    local function fastStrSig(s)
        local len = #s
        if len == 0 then return "0:0" end
        local h = len
        local step = max(1, floor(len / 32))
        for i = 1, len, step do
            h = (h * 131 + strbyte(s, i)) % 2147483647
        end
        h = (h * 131 + strbyte(s, len)) % 2147483647
        return tostring(len) .. ":" .. tostring(h)
    end

    local function lastRowMarker(rows)
        local n = #rows
        if n == 0 then return "" end
        local r = rows[n]
        if type(r) ~= "table" then return "" end
        local e = r.extra
        if type(e) == "table" and e.eid ~= nil then
            return tostring(e.eid)
        end
        return tostring(r.time or "") .. ":" .. tostring(r.type or "")
    end

    local function readScalar(str, pos, strLen)
        if not pos then return nil, nil end
        local typ, value, nextPos = str:match("^([snzft])([^:]*):()", pos)
        if not nextPos then return nil, nil end
        pos = nextPos
        if typ == "s" then
            local len = tonumber(value)
            if not len or len ~= len or len == math.huge or len < 0 or (pos + len - 1) > strLen then
                return nil, nil
            end
            local finish = pos + len
            value = strsub(str, pos, finish - 1)
            pos = finish
        elseif typ == "n" then
            value = tonumber(value)
        elseif typ == "t" then
            value = true
        elseif typ == "f" then
            value = false
        else
            value = nil
        end
        return value, pos
    end

    local function skipScalar(str, pos, strLen)
        if not pos then return nil end
        local typ, value, nextPos = str:match("^([snzft])([^:]*):()", pos)
        if not nextPos then return nil end
        if typ == "s" then
            local len = tonumber(value)
            if not len or len ~= len or len == math.huge or len < 0 or (nextPos + len - 1) > strLen then
                return nil
            end
            return nextPos + len
        end
        return nextPos
    end

    local function skipCol(str, pos, count, strLen)
        if not pos or pos > strLen then return nil end
        local mode = strsub(str, pos, pos)
        pos = pos + 1
        if mode == "c" then
            return skipScalar(str, pos, strLen)
        elseif mode == "n" then
            for _ = 1, count do
                local comma = strfind(str, ",", pos, true)
                if not comma then return nil end
                pos = comma + 1
            end
            return pos + 1
        elseif mode == "s" then
            for _ = 1, count do
                local len = 0
                local b = strbyte(str, pos)
                while b and b ~= 58 do
                    if b < 48 or b > 57 then return nil end
                    len = len * 10 + (b - 48)
                    pos = pos + 1
                    b = strbyte(str, pos)
                end
                if not b then return nil end
                pos = pos + 1 + len
                if pos > strLen + 1 then return nil end
            end
            return pos
        elseif mode == "v" then
            for _ = 1, count do
                pos = skipScalar(str, pos, strLen)
                if not pos then return nil end
            end
            return pos
        end
        return nil
    end

    local function readColForMatches(str, pos, count, strLen, key, outRows, matchSlot, isExtra)
        if not pos or pos > strLen then return nil end
        local mode = strsub(str, pos, pos)
        pos = pos + 1
        local nOut = #outRows
        if mode == "c" then
            local value
            value, pos = readScalar(str, pos, strLen)
            if value ~= nil then
                if isExtra then
                    for j = 1, nOut do outRows[j].extra[key] = value end
                else
                    for j = 1, nOut do outRows[j][key] = value end
                end
            end
            return pos
        elseif mode == "n" then
            for i = 1, count do
                local comma = strfind(str, ",", pos, true)
                if not comma then return nil end
                local slot = matchSlot[i]
                if slot then
                    local value = tonumber(strsub(str, pos, comma - 1))
                    if isExtra then outRows[slot].extra[key] = value else outRows[slot][key] = value end
                end
                pos = comma + 1
            end
            return pos + 1
        elseif mode == "s" then
            for i = 1, count do
                local len = 0
                local b = strbyte(str, pos)
                while b and b ~= 58 do
                    if b < 48 or b > 57 then return nil end
                    len = len * 10 + (b - 48)
                    pos = pos + 1
                    b = strbyte(str, pos)
                end
                if not b then return nil end
                local nextPos = pos + 1 + len
                if nextPos > strLen + 1 then return nil end
                local slot = matchSlot[i]
                if slot then
                    local value = strsub(str, pos + 1, nextPos - 1)
                    if isExtra then outRows[slot].extra[key] = value else outRows[slot][key] = value end
                end
                pos = nextPos
            end
            return pos
        elseif mode == "v" then
            for i = 1, count do
                local slot = matchSlot[i]
                if slot then
                    local value
                    value, pos = readScalar(str, pos, strLen)
                    if not pos then return nil end
                    if isExtra then outRows[slot].extra[key] = value else outRows[slot][key] = value end
                else
                    pos = skipScalar(str, pos, strLen)
                    if not pos then return nil end
                end
            end
            return pos
        end
        return nil
    end

    local function hasAnyAHType(str)
        return strfind(str, "AH_BUY", 1, true) ~= nil
            or strfind(str, "AH_SELL", 1, true) ~= nil
            or strfind(str, "AH_POST", 1, true) ~= nil
            or strfind(str, "AH_CANCEL", 1, true) ~= nil
            or strfind(str, "AH_EXPIRE", 1, true) ~= nil
    end

    local function compactRow(row)
        local ex = type(row.extra) == "table" and row.extra or nil
        local outEx = {}
        if ex then
            for k in pairs(extraKeys) do
                if ex[k] ~= nil then outEx[k] = ex[k] end
            end
        end
        local out = {
            time = row.time,
            char = row.char,
            econ = row.econ,
            type = row.type,
            itemID = row.itemID,
            qty = row.qty,
            unit = row.unit,
            total = row.total,
            extra = outEx,
        }
        if row.eid ~= nil then out.eid = row.eid end
        if row.item ~= nil then out.item = row.item end
        if row.link ~= nil then out.link = row.link end
        return out
    end

    local function extractMM1(str, isEquipFn)
        if not hasAnyAHType(str) then return {} end
        local count, extras, pos = str:match("^MM1:(%d+):(%d+):()")
        count, extras = tonumber(count), tonumber(extras)
        local strLen = #str
        if not count or not extras or not pos or count <= 0 or extras < 0 or count > 100000 or extras > 64 or (count * (11 + extras)) > 2000000 then
            return {}
        end
        local fields = {}
        local nPacked = #packedFields
        for i = 1, nPacked do fields[i] = packedFields[i] end
        for i = 1, extras do
            local key
            key, pos = readScalar(str, pos, strLen)
            if not pos then return {} end
            fields[nPacked + i] = key
        end
        local colPos = {}
        for col = 1, 3 do
            colPos[col] = pos
            pos = skipCol(str, pos, count, strLen)
            if not pos then return {} end
        end
        if pos > strLen then return {} end
        local typeMode = strsub(str, pos, pos)
        pos = pos + 1
        local outRows, matchSlot = {}, {}
        local matchCount = 0
        if typeMode == "c" then
            local val
            val, pos = readScalar(str, pos, strLen)
            if not pos or not ahTypes[val] then return {} end
            for i = 1, count do
                matchCount = matchCount + 1
                matchSlot[i] = matchCount
                outRows[matchCount] = { type = val, extra = {} }
            end
        elseif typeMode == "s" then
            for i = 1, count do
                local len = 0
                local b = strbyte(str, pos)
                while b and b ~= 58 do
                    if b < 48 or b > 57 then return {} end
                    len = len * 10 + (b - 48)
                    pos = pos + 1
                    b = strbyte(str, pos)
                end
                if not b then return {} end
                local nextPos = pos + 1 + len
                if nextPos > strLen + 1 then return {} end
                if len >= 6 and len <= 9 then
                    local val = strsub(str, pos + 1, nextPos - 1)
                    if ahTypes[val] then
                        matchCount = matchCount + 1
                        matchSlot[i] = matchCount
                        outRows[matchCount] = { type = val, extra = {} }
                    end
                end
                pos = nextPos
            end
        elseif typeMode == "v" then
            for i = 1, count do
                local val
                val, pos = readScalar(str, pos, strLen)
                if not pos then return {} end
                if ahTypes[val] then
                    matchCount = matchCount + 1
                    matchSlot[i] = matchCount
                    outRows[matchCount] = { type = val, extra = {} }
                end
            end
        else
            return {}
        end
        if matchCount == 0 then return {} end
        for col = 1, 3 do
            local key = fields[col]
            if not readColForMatches(str, colPos[col], count, strLen, key, outRows, matchSlot, false) then
                return {}
            end
        end
        local nFields = #fields
        for col = 5, nFields do
            local key = fields[col]
            if not pos or pos > strLen then break end
            if col <= nPacked then
                if topKeys[key] then
                    pos = readColForMatches(str, pos, count, strLen, key, outRows, matchSlot, false)
                else
                    pos = skipCol(str, pos, count, strLen)
                end
            else
                if extraKeys[key] then
                    pos = readColForMatches(str, pos, count, strLen, key, outRows, matchSlot, true)
                else
                    pos = skipCol(str, pos, count, strLen)
                end
            end
            if not pos then break end
        end
        if not isEquipFn then return outRows end
        local filtered = {}
        for i = 1, matchCount do
            local r = outRows[i]
            if isEquipFn(r) then filtered[#filtered + 1] = r end
        end
        return filtered
    end

    local function extractLegacy(str, isEquipFn)
        if not hasAnyAHType(str) then return {} end
        local decoded = {}
        local function text(s)
            if decoded[s] == nil then decoded[s] = unescape(s) end
            return decoded[s]
        end
        local out = {}
        for line in (str or ""):gmatch("[^\n]+") do
            if hasAnyAHType(line) then
                local t, char, econ, typ, _, id, qty, unit, total, _, _, extra = line:match("^([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),(.*)$")
                if t then
                    local decTyp = text(typ)
                    if ahTypes[decTyp] then
                        local row = {
                            time = tonumber(t),
                            char = text(char),
                            econ = text(econ),
                            type = decTyp,
                            itemID = tonumber(id),
                            qty = tonumber(qty),
                            unit = tonumber(unit),
                            total = tonumber(total),
                            extra = {},
                        }
                        for pair in extra:gmatch("[^;]+") do
                            local at = pair:find("=", 1, true)
                            if at then
                                local k = text(pair:sub(1, at - 1))
                                if extraKeys[k] then
                                    local p, v = pair:sub(at + 1, at + 1), pair:sub(at + 3)
                                    if p == "n" then row.extra[k] = tonumber(v)
                                    elseif p == "b" then row.extra[k] = (v == "true")
                                    elseif p == "s" then row.extra[k] = text(v) end
                                end
                            end
                        end
                        if not isEquipFn or isEquipFn(row) then
                            out[#out + 1] = row
                        end
                    end
                end
            end
        end
        return out
    end

    local function scanUnpacked(rows, isEquipFn)
        local out = {}
        for i = 1, #rows do
            local r = rows[i]
            if type(r) == "table" and ahTypes[r.type] then
                if not isEquipFn or isEquipFn(r) then
                    out[#out + 1] = compactRow(r)
                end
            end
        end
        return out
    end

    function Store.GetPersonalEquipDaySigs()
        local idx = personalEquip.index
        return (type(idx) == "table" and type(idx.sigs) == "table") and idx.sigs or nil
    end

    function Store.IterPersonalEquip(fromDay, toDay, cb, isEquipFn)
        if not DB or type(DB.days) ~= "table" or type(cb) ~= "function" then return end
        local idx = ensureIndex()
        if not idx then return end
        local daysTbl = DB.days
        local idxDays, idxSigs = idx.days, idx.sigs
        local refCache, dayVers = personalEquip.refCache, personalEquip.dayVers

        for dKey in pairs(idxDays) do
            if daysTbl[dKey] == nil then
                idxDays[dKey] = nil
                idxSigs[dKey] = nil
                refCache[dKey] = nil
            end
        end
        for dKey in pairs(idxSigs) do
            if daysTbl[dKey] == nil then
                idxSigs[dKey] = nil
                refCache[dKey] = nil
            end
        end

        local lo = fromDay or "0000-00-00"
        local hi = toDay or "9999-99-99"
        local keys = {}
        for dKey in pairs(daysTbl) do
            if type(dKey) == "string" and dKey >= lo and dKey <= hi then
                keys[#keys + 1] = dKey
            end
        end
        if #keys > 1 then table.sort(keys) end

        local wantFiltered = (isEquipFn ~= nil)
        for ki = 1, #keys do
            local dKey = keys[ki]
            local dRec = daysTbl[dKey]
            if type(dRec) == "table" then
                local curS = dRec.s
                local curR = dRec.r
                local isR = (type(curR) == "table")
                local isS = (type(curS) == "string")
                local curLen = isR and #curR or -1
                local curVer = dayVers[dKey] or 0
                local cached = idxDays[dKey]
                local psig = idxSigs[dKey]
                local mem = refCache[dKey]
                local hit = false
                local cachedFiltered = false

                if mem and mem.s == curS and mem.r == curR and mem.len == curLen and mem.ver == curVer and cached ~= nil and psig ~= nil then
                    if not (not wantFiltered and mem.filtered == true) then
                        hit = true
                        cachedFiltered = mem.filtered
                    end
                elseif type(psig) == "table" and type(cached) == "table" then
                    if not (not wantFiltered and psig.f == true) then
                        if isS and psig.k == "s" and psig.l == #curS and psig.h == fastStrSig(curS) then
                            hit = true
                            cachedFiltered = (psig.f == true)
                            refCache[dKey] = { s = curS, r = curR, len = curLen, ver = curVer, filtered = cachedFiltered }
                        elseif isR and psig.k == "r" and psig.l == curLen and psig.e == lastRowMarker(curR) then
                            hit = true
                            cachedFiltered = (psig.f == true)
                            refCache[dKey] = { s = curS, r = curR, len = curLen, ver = curVer, filtered = cachedFiltered }
                        elseif not isR and not isS and psig.k == "e" then
                            hit = true
                            cachedFiltered = (psig.f == true)
                            refCache[dKey] = { s = curS, r = curR, len = curLen, ver = curVer, filtered = cachedFiltered }
                        end
                    end
                end

                local outRows
                if hit then
                    if wantFiltered and not cachedFiltered then
                        outRows = {}
                        for i = 1, #cached do
                            local r = cached[i]
                            if isEquipFn(r) then outRows[#outRows + 1] = r end
                        end
                    else
                        outRows = cached
                    end
                else
                    if isR then
                        outRows = scanUnpacked(curR, isEquipFn)
                        psig = { k = "r", l = curLen, e = lastRowMarker(curR), f = wantFiltered }
                    elseif isS then
                        if strsub(curS, 1, 4) == "MM1:" then
                            outRows = extractMM1(curS, isEquipFn)
                        else
                            outRows = extractLegacy(curS, isEquipFn)
                        end
                        psig = { k = "s", l = #curS, h = fastStrSig(curS), f = wantFiltered }
                    else
                        outRows = {}
                        psig = { k = "e", l = 0, f = wantFiltered }
                    end
                    idxDays[dKey] = outRows
                    idxSigs[dKey] = psig
                    refCache[dKey] = { s = curS, r = curR, len = curLen, ver = curVer, filtered = wantFiltered }
                end

                if cb(dKey, outRows) == false then break end
            end
        end
    end
end
local INTRADAY_RETENTION_DAYS = 7

local function latestSnapUpTo(snapsByDay, maxDay)
    if type(snapsByDay) ~= "table" then return nil end
    local bestDay, bestSnap = nil, nil
    for dKey, dSnap in pairs(snapsByDay) do
        if type(dKey) == "string" and dKey <= maxDay and type(dSnap) == "table" then
            if not bestDay or dKey > bestDay then
                bestDay, bestSnap = dKey, dSnap
            end
        end
    end
    return bestSnap
end

local function dayKeyToDayNum(dayKey)
    if type(dayKey) ~= "string" then return nil end
    local y, m, d = dayKey:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
    y, m, d = tonumber(y), tonumber(m), tonumber(d)
    if not y or y < 1970 or not m or m < 1 or m > 12 or not d or d < 1 then return nil end
    local lengths = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
    if y % 4 == 0 and (y % 100 ~= 0 or y % 400 == 0) then lengths[2] = 29 end
    if d > lengths[m] then return nil end
    if m <= 2 then y = y - 1 end
    local era = floor(y / 400)
    local yoe = y - era * 400
    local mp = m + (m > 2 and -3 or 9)
    local doy = floor((153 * mp + 2) / 5) + d - 1
    local doe = yoe * 365 + floor(yoe / 4) - floor(yoe / 100) + doy
    return era * 146097 + doe - 719468
end
local function dayNumToDayKey(z)
    local n = tonumber(z)
    if not n or n ~= n or n == math.huge or n == -math.huge then return nil end
    local zz = floor(n) + 719468
    local era = floor(zz / 146097)
    local doe = zz - era * 146097
    local yoe = floor((doe - floor(doe / 1460) + floor(doe / 36524) - floor(doe / 146096)) / 365)
    local y = yoe + era * 400
    local doy = doe - (365 * yoe + floor(yoe / 4) - floor(yoe / 100))
    local mp = floor((5 * doy + 2) / 153)
    local d = doy - floor((153 * mp + 2) / 5) + 1
    local m = mp + (mp < 10 and 3 or -9)
    if m <= 2 then y = y + 1 end
    return string.format("%04d-%02d-%02d", y, m, d)
end
Store.DayKeyToDayNum = dayKeyToDayNum
Store.DayNumToDayKey = dayNumToDayKey

function Store.GetRecentAHSellAvg(econ, itemID, days)
    if not DB or type(DB.roll) ~= "table" then return nil, 0, 0 end
    local id = tonumber(itemID)
    if not finite(id) or id <= 0 then return nil, 0, 0 end
    local wantEcon = (type(econ) == "string" and econ ~= "") and econ or nil
    local winDays = tonumber(days)
    if not finite(winDays) or winDays <= 0 then winDays = 30 else winDays = max(1, floor(winDays)) end
    local today = Store.DayKey()
    local todayNum = dayKeyToDayNum(today)
    local totGross, totSold = 0, 0
    if todayNum then
        local rollTbl = DB.roll
        local archRoll = DB.archivedRoll
        local derive = Store.DeriveEcon
        for offset = 0, winDays - 1 do
            local dayKey = dayNumToDayKey(todayNum - offset)
            local byChar = dayKey and rollTbl[dayKey] or nil
            if type(byChar) == "table" and byChar ~= archRoll then
                for cKey, items in pairs(byChar) do
                    if type(items) == "table" and (not wantEcon or derive(cKey) == wantEcon) then
                        local r = items[id]
                        if type(r) == "table" then
                            local s = tonumber(r.ahSold) or 0
                            local g = tonumber(r.ahGross) or 0
                            if s > 0 and g > 0 then
                                totSold = totSold + s
                                totGross = totGross + g
                            end
                        end
                    end
                end
            end
        end
    end
    if totSold > 0 and totGross > 0 then
        return floor(totGross / totSold + 0.5), totSold, totGross
    end
    return nil, 0, 0
end

local function pruneIntradaySnaps(intraday, refDayKey)
    if type(intraday) ~= "table" then return end
    local dayKeys = {}
    local newestDay = type(refDayKey) == "string" and refDayKey or nil
    for dKey in pairs(intraday) do
        if type(dKey) == "string" then
            dayKeys[#dayKeys + 1] = dKey
            if not newestDay or dKey > newestDay then newestDay = dKey end
        end
    end
    local newestNum = newestDay and dayKeyToDayNum(newestDay) or nil
    local minKeepDay = newestNum and dayNumToDayKey(newestNum - (INTRADAY_RETENTION_DAYS - 1)) or nil
    if minKeepDay then
        local kept = {}
        for _, dKey in ipairs(dayKeys) do
            if dKey < minKeepDay then
                intraday[dKey] = nil
            else
                kept[#kept + 1] = dKey
            end
        end
        dayKeys = kept
    end
    if #dayKeys <= INTRADAY_RETENTION_DAYS then return end
    table.sort(dayKeys)
    for i = 1, #dayKeys - INTRADAY_RETENTION_DAYS do
        intraday[dayKeys[i]] = nil
    end
end

function Store.IntradaySnaps()
    return DB and DB.intradaySnaps or {}
end

function Store.SaveSnapshot(char,day,snap,detail)
    if not writable() or type(char)~="string" or char=="" or type(day)~="string" or type(snap)~="table" then return end
    local rawItems,rawMail=fin(snap.items),snap.mail
    local sGold,sItems,sListed=fin(snap.gold),rawItems,fin(snap.listed)
    local sBags,sBank,sMail,sGear,sGoldOnly=snap.bags,snap.bank,rawMail,snap.gear,snap.goldOnly
    local preserveWealthDetail=false
    local invC = type(DB.inventory) == "table" and type(DB.inventory[char]) == "table" and DB.inventory[char] or nil
    if invC and invC.mailPaginated == true then
        local cSnaps = type(DB.snaps) == "table" and DB.snaps[char] or nil
        local prevSnap = type(cSnaps) == "table" and (cSnaps[day] or latestSnapUpTo(cSnaps, day)) or nil
        if type(prevSnap) == "table" and (sGold + sItems + sListed) < (fin(prevSnap.gold) + fin(prevSnap.items) + fin(prevSnap.listed)) then
            if rawItems < fin(prevSnap.items) or (rawMail ~= nil and prevSnap.mail ~= nil and fin(rawMail) < fin(prevSnap.mail)) then
                preserveWealthDetail = true
            end
            sGold, sItems, sListed = fin(prevSnap.gold), fin(prevSnap.items), fin(prevSnap.listed)
            sBags, sBank, sMail, sGear, sGoldOnly = prevSnap.bags, prevSnap.bank, prevSnap.mail, prevSnap.gear, prevSnap.goldOnly
        end
    end
    ensure(DB.snaps,char)[day]={
        gold=sGold,items=sItems,listed=sListed,
        bags=sBags,bank=sBank,mail=sMail,gear=sGear,
        econ=snap.econ,goldOnly=sGoldOnly or nil,
    }
    if detail and not (preserveWealthDetail and type(DB.wealth) == "table" and type(DB.wealth[char]) == "table") then
        ensure(DB,"wealth")[char]=detail
    end
    local snapTime = tonumber(snap.time or snap.at)
    if not snapTime or snapTime ~= snapTime or snapTime == math.huge or snapTime == -math.huge then snapTime = Store.Now() end
    local hr = tonumber(fmtDate("%H", snapTime)) or 0
    if hr < 0 then hr = 0 elseif hr > 23 then hr = 23 end
    local epochTs = floor(snapTime / 3600) * 3600
    local epochKey = tostring(epochTs)
    local intraday = ensure(DB, "intradaySnaps")
    local dayRec = ensure(intraday, day)
    local pts = ensure(dayRec, "points")
    local existingPt, existingKey = Store.FindIntradayPoint(dayRec, snapTime)
    local chars = {}
    if type(existingPt) == "table" and type(existingPt.chars) == "table" then
        for ck, entry in pairs(existingPt.chars) do
            if type(ck) == "string" and ck ~= "" and type(entry) == "table" then
                local copied = {
                    gold = fin(entry.gold),
                    items = fin(entry.items),
                    listed = fin(entry.listed),
                    econ = (type(entry.econ) == "string" and entry.econ ~= "") and entry.econ or Store.DeriveEcon(ck),
                }
                if entry.backfilled == true or (entry.backfilled == nil and existingPt.backfilled == true) then
                    copied.backfilled = true
                end
                if entry.frozen == true or (entry.frozen == nil and existingPt.frozen == true) then
                    copied.frozen = true
                end
                chars[ck] = copied
            end
        end
    end
    for oc, ocSnaps in pairs(DB.snaps or {}) do
        if oc == char then
            chars[oc] = {
                gold = sGold,
                items = sItems,
                listed = sListed,
                econ = snap.econ or Store.DeriveEcon(oc),
            }
        else
            local carried = latestSnapUpTo(ocSnaps, day)
            if carried then
                local prev = chars[oc]
                if not prev or prev.backfilled == true then
                    chars[oc] = {
                        gold = fin(carried.gold),
                        items = fin(carried.items),
                        listed = fin(carried.listed),
                        econ = carried.econ or Store.DeriveEcon(oc),
                    }
                end
            end
        end
    end
    if existingKey and existingKey ~= epochKey then
        pts[existingKey] = nil
    end
    pts[epochKey] = {
        time = epochTs,
        hour = hr,
        chars = chars,
    }
    pruneIntradaySnaps(intraday, day)
    changed(nil,"snapshot")
end

do
    local function optFin(v)
        if v == nil then return nil end
        local n = tonumber(v)
        return (n and n == n and n ~= math.huge and n ~= -math.huge) and max(0, floor(n + 0.5)) or nil
    end

    local function isCharEntryBackfilled(pt, entry)
        if type(entry) ~= "table" then return false end
        if entry.backfilled == true then return true end
        if entry.backfilled == false then return false end
        return type(pt) == "table" and pt.backfilled == true
    end

    function Store.SaveHistoricalIntradayPoint(dayKey, hourTs, charsMap, opts)
        if not writable() then return false end
        local ts = tonumber(hourTs)
        if not ts or ts ~= ts or ts == math.huge or ts == -math.huge or ts <= 0 then return false end
        if type(charsMap) ~= "table" or next(charsMap) == nil then return false end
        local now = (type(opts) == "table" and tonumber(opts.now)) or Store.Now()
        if not now or now ~= now or now == math.huge or now == -math.huge or now <= 0 then return false end
        if ts < (now - INTRADAY_RETENTION_DAYS * 86400) or ts > now then return false end
        local dk = (type(dayKey) == "string" and dayKey ~= "") and dayKey or Store.DayKey(ts)
        if not dayKeyToDayNum(dk) then return false end
        local todayKey = Store.DayKey(now)
        local todayNum = dayKeyToDayNum(todayKey)
        local minKeepDay = todayNum and dayNumToDayKey(todayNum - (INTRADAY_RETENTION_DAYS - 1)) or nil
        if minKeepDay and dk < minKeepDay then return false end
        local hr = tonumber(fmtDate("%H", ts)) or 0
        if hr < 0 then hr = 0 elseif hr > 23 then hr = 23 end
        local epochTs = floor(ts / 3600) * 3600
        local epochKey = tostring(epochTs)
        local allowUpgrade = not (type(opts) == "table" and opts.upgradeBackfilled == false)
        local intraday = ensure(DB, "intradaySnaps")
        local existingDay = intraday[dk]
        local existingPt, existingKey = Store.FindIntradayPoint(existingDay, ts)
        local hasExisting = (type(existingPt) == "table" and type(existingPt.chars) == "table" and next(existingPt.chars) ~= nil)
        local toWrite, count = {}, 0
        for ck, snap in pairs(charsMap) do
            if type(ck) == "string" and ck ~= "" and type(snap) == "table" then
                local prev = hasExisting and existingPt.chars[ck] or nil
                local canWrite = (prev == nil) or (allowUpgrade and isCharEntryBackfilled(existingPt, prev))
                if canWrite then
                    toWrite[ck] = {
                        gold = max(0, floor(fin(snap.gold) + 0.5)),
                        items = max(0, floor(fin(snap.items) + 0.5)),
                        listed = max(0, floor(fin(snap.listed) + 0.5)),
                        econ = (type(snap.econ) == "string" and snap.econ ~= "") and snap.econ or Store.DeriveEcon(ck),
                        frozen = true,
                        backfilled = true,
                    }
                    count = count + 1
                end
            end
        end
        if count == 0 then return false end
        local dayRec = ensure(intraday, dk)
        local pts = ensure(dayRec, "points")
        if hasExisting then
            for ck, entry in pairs(toWrite) do
                existingPt.chars[ck] = entry
            end
            if existingPt.time == nil then existingPt.time = epochTs end
            if existingPt.hour == nil then existingPt.hour = hr end
            if existingKey and existingKey ~= epochKey then
                pts[epochKey] = existingPt
                pts[existingKey] = nil
            end
        else
            if existingKey and existingKey ~= epochKey then
                pts[existingKey] = nil
            end
            pts[epochKey] = {
                time = epochTs,
                hour = hr,
                chars = toWrite,
                frozen = true,
                backfilled = true,
            }
        end
        pruneIntradaySnaps(intraday, todayKey)
        if type(opts) == "table" and opts.silent == true then
            Store.version = Store.version + 1
        else
            changed(nil, "snapshot")
        end
        return true
    end

    function Store.SaveHistoricalDailySnap(char, dayKey, snap, opts)
        if not writable() or type(char) ~= "string" or char == "" or type(dayKey) ~= "string" or type(snap) ~= "table" then
            return false
        end
        local dayNum = dayKeyToDayNum(dayKey)
        if not dayNum then return false end
        local now = (type(opts) == "table" and tonumber(opts.now)) or Store.Now()
        if not now or now ~= now or now == math.huge or now == -math.huge or now <= 0 then return false end
        local todayNum = (type(opts) == "table" and opts.utc == true)
            and floor(now / 86400)
            or dayKeyToDayNum(Store.DayKey(now))
        if not todayNum or dayNum < (todayNum - 7) or dayNum >= todayNum then return false end
        local allowUpgrade = not (type(opts) == "table" and opts.upgradeBackfilled == false)
        local charSnaps = type(DB.snaps) == "table" and DB.snaps[char] or nil
        local existing = type(charSnaps) == "table" and charSnaps[dayKey] or nil
        if existing ~= nil then
            if not (allowUpgrade and type(existing) == "table" and existing.backfilled == true) then
                return false
            end
        end
        ensure(DB.snaps, char)[dayKey] = {
            gold = max(0, floor(fin(snap.gold) + 0.5)),
            items = max(0, floor(fin(snap.items) + 0.5)),
            listed = max(0, floor(fin(snap.listed) + 0.5)),
            bags = optFin(snap.bags),
            bank = optFin(snap.bank),
            mail = optFin(snap.mail),
            gear = optFin(snap.gear),
            econ = (type(snap.econ) == "string" and snap.econ ~= "") and snap.econ or Store.DeriveEcon(char),
            goldOnly = snap.goldOnly or nil,
            frozen = true,
            backfilled = true,
        }
        if type(opts) == "table" and opts.silent == true then
            Store.version = Store.version + 1
        else
            changed(nil, "snapshot")
        end
        return true
    end

    function Store.GetWealthBackfillWatermark(econKey)
        if type(DB) ~= "table" or type(DB.wealthBackfill) ~= "table" or type(econKey) ~= "string" or econKey == "" then
            return nil
        end
        local rec = DB.wealthBackfill[econKey]
        return type(rec) == "table" and rec or nil
    end

    function Store.SetWealthBackfillWatermark(econKey, wm)
        if not writable() or type(econKey) ~= "string" or econKey == "" or type(wm) ~= "table" then
            return false
        end
        local wb = ensure(DB, "wealthBackfill")
        wb[econKey] = {
            snapAt = floor(fin(wm.snapAt) + 0.5),
            coveredTo = floor(fin(wm.coveredTo) + 0.5),
            lastRunAt = floor(fin(wm.lastRunAt) + 0.5),
            charSig = type(wm.charSig) == "string" and wm.charSig or "",
        }
        return true
    end
end
function Store.InitRecon(char,currentGold)
    if not writable() then return end
    currentGold=tonumber(currentGold)
    if not currentGold or currentGold~=currentGold or currentGold==math.huge or currentGold==-math.huge then return end
    if not DB.stats.recon[char] or DB.stats.recon[char].gold==nil then DB.stats.recon[char]={gold=currentGold,recorded=0,at=Store.Now(),order=DB.stats.nextReplayOrder or 0} end
end
function Store.ReconcileGold(char,currentGold,whereLabel)
    if not writable() then return end
    currentGold=tonumber(currentGold)
    if not currentGold or currentGold~=currentGold or currentGold==math.huge or currentGold==-math.huge then return end
    local r=DB.stats.recon[char]; if not r or r.gold==nil then Store.InitRecon(char,currentGold); return end
    local diff=currentGold-r.gold-(r.recorded or 0); DB.stats.recon[char]={gold=currentGold,recorded=0,at=Store.Now(),order=DB.stats.nextReplayOrder or 0}
    if diff~=0 then return Store.Append({char=char,type="ADJUST",total=diff,where=whereLabel or "Session Reconciliation"}) end
end

function Store.EstimateBytes()
    if type(DB)~="table" then return 0 end
    if Store._bytesCacheDB==DB and Store._bytesCacheVer==Store.version then return Store._bytesCacheVal end
    local n=256
    for day,d in pairs(type(DB.days)=="table" and DB.days or {}) do
        if type(d)=="table" then
            n=n+#tostring(day)+16+(type(d.s)=="string" and #d.s or (type(d.r)=="table" and #d.r*140 or 0))
        end
    end
    for day,chars in pairs(type(DB.roll)=="table" and DB.roll or {}) do
        n=n+#tostring(day)+16
        if type(chars)=="table" then
            for ck,items in pairs(chars) do
                n=n+#tostring(ck)+16
                if type(items)=="table" then
                    for _ in pairs(items) do n=n+180 end
                end
            end
        end
    end
    for day,chars in pairs(type(DB.loot)=="table" and DB.loot or {}) do
        n=n+#tostring(day)+16
        if type(chars)=="table" then
            for ck,counters in pairs(chars) do
                n=n+#tostring(ck)+16
                if type(counters)=="table" then
                    for k in pairs(counters) do n=n+#tostring(k)+16 end
                end
            end
        end
    end
    for _,snaps in pairs(type(DB.snaps)=="table" and DB.snaps or {}) do if type(snaps)=="table" then for _ in pairs(snaps) do n=n+112 end end end
    for day,dayRec in pairs(type(DB.intradaySnaps)=="table" and DB.intradaySnaps or {}) do
        n=n+#tostring(day)+24
        local pts=type(dayRec)=="table" and dayRec.points
        if type(pts)=="table" then
            for _,pt in pairs(pts) do
                n=n+48
                if type(pt)=="table" and type(pt.chars)=="table" then
                    for ck in pairs(pt.chars) do n=n+#tostring(ck)+80 end
                end
            end
        end
    end
    for _,w in pairs(type(DB.wealth)=="table" and DB.wealth or {}) do
        n=n+128
        if type(w)=="table" and type(w.cats)=="table" then
            for _,list in pairs(w.cats) do if type(list)=="table" then n=n+(#list)*88 end end
        end
    end
    for fp in pairs(type(DB.seenMail)=="table" and DB.seenMail or {}) do n=n+#tostring(fp)+16 end
    for ek in pairs(type(DB.wealthBackfill)=="table" and DB.wealthBackfill or {}) do n=n+#tostring(ek)+48 end
    for _,entry in ipairs(type(DB.probe)=="table" and type(DB.probe.log)=="table" and DB.probe.log or {}) do if type(entry)=="table" then n=n+#tostring(entry.msg or "")+48 end end
    local function countNested(tbl, perInner)
        if type(tbl)~="table" then return end
        for outer, inner in pairs(tbl) do
            n=n+#tostring(outer)+16
            if type(inner)=="table" then
                for _ in pairs(inner) do n=n+perInner end
            end
        end
    end
    local function countNestedLists(tbl, perElem)
        if type(tbl)~="table" then return end
        for outer, inner in pairs(tbl) do
            n=n+#tostring(outer)+16
            if type(inner)=="table" then
                for _, list in pairs(inner) do
                    if type(list)=="table" then n=n+16+(#list)*perElem end
                end
            end
        end
    end
    local function countItemStats(tbl)
        if type(tbl)~="table" then return end
        for ek, items in pairs(tbl) do
            n=n+#tostring(ek)+16
            if type(items)=="table" then
                for _, meta in pairs(items) do
                    n=n+112
                    if type(meta)=="table" and type(meta.variants)=="table" then
                        for _ in pairs(meta.variants) do n=n+80 end
                    end
                end
            end
        end
    end
    countNested(DB.basis, 64)
    countNested(DB.basisResetAt, 24)
    countNested(DB.lastItemPostAt, 24)
    countNested(DB.lastItemBuyAt, 24)
    countNestedLists(DB.deOriginPool, 72)
    countItemStats(DB.itemStats)
    if type(DB.archivedRoll)=="table" and (type(DB.roll)~="table" or DB.roll[Store.ARCHIVE_DAY]~=DB.archivedRoll) then
        countNested(DB.archivedRoll, 180)
    end
    if type(DB.archivedLoot)=="table" and (type(DB.loot)~="table" or DB.loot[Store.ARCHIVE_DAY]~=DB.archivedLoot) then
        for ck, counters in pairs(DB.archivedLoot) do
            n=n+#tostring(ck)+16
            if type(counters)=="table" then
                for k in pairs(counters) do n=n+#tostring(k)+16 end
            end
        end
    end
    if type(DB.dayStats)=="table" then
        for day, chars in pairs(DB.dayStats) do
            n=n+#tostring(day)+16
            if type(chars)=="table" then
                for ck, ds in pairs(chars) do
                    n=n+#tostring(ck)+96
                    if type(ds)=="table" and type(ds.tiers)=="table" then
                        for _ in pairs(ds.tiers) do n=n+64 end
                    end
                end
            end
        end
    end
    if type(DB.basisEvents)=="table" then n=n+(#DB.basisEvents)*96 end
    if type(DB.replayBase)=="table" then
        local rb=DB.replayBase
        n=n+64
        countNested(rb.basis, 64)
        countNested(rb.basisResetAt, 24)
        countNested(rb.lastItemPostAt, 24)
        countNested(rb.lastItemBuyAt, 24)
        countNestedLists(rb.deOriginPool, 72)
        countNestedLists(rb.lots, 88)
        countNestedLists(rb.ret, 48)
        countNestedLists(rb.pouches, 56)
        countItemStats(rb.itemStats)
        countNested(rb.historicalBasis, 64)
        if type(rb.recon)=="table" then for ck in pairs(rb.recon) do n=n+#tostring(ck)+64 end end
    end
    countNestedLists(DB.lots, 88)
    countNestedLists(DB.ret, 48)
    countNestedLists(DB.pouches, 56)
    if type(DB.craftYieldStats)=="table" then
        for _, rec in pairs(DB.craftYieldStats) do
            n=n+80
            if type(rec)=="table" and type(rec.rolls)=="table" then
                for _ in pairs(rec.rolls) do n=n+24 end
            end
        end
    end
    if type(DB.inventory)=="table" then
        for ck, inv in pairs(DB.inventory) do
            n=n+#tostring(ck)+128
            if type(inv)=="table" then
                for _, k in ipairs({"bags","bank","mail","gear","boundBags","boundBank"}) do
                    local sub=inv[k]
                    if type(sub)=="table" then for _ in pairs(sub) do n=n+20 end end
                end
            end
        end
    end
    if type(DB.ownedAuctions)=="table" then
        for ck, oa in pairs(DB.ownedAuctions) do
            n=n+#tostring(ck)+96
            if type(oa)=="table" then
                for _, k in ipairs({"active","soldPending","byAuctionID","canceledIDs","unkeyed"}) do
                    local sub=oa[k]
                    if type(sub)=="table" then for _ in pairs(sub) do n=n+24 end end
                end
            end
        end
    end
    if type(DB.guildInventory)=="table" then
        for gk, g in pairs(DB.guildInventory) do
            n=n+#tostring(gk)+80
            if type(g)=="table" and type(g.tabItems)=="table" then
                for _ in pairs(g.tabItems) do n=n+20 end
            end
        end
    end
    if type(DB.inTransitMail)=="table" then
        for _, tr in ipairs(DB.inTransitMail) do
            n=n+96
            if type(tr)=="table" and type(tr.items)=="table" then
                for _ in pairs(tr.items) do n=n+20 end
            end
        end
    end
    if type(DB.stats)=="table" and type(DB.stats.importedOrigins)=="table" then
        for okKey in pairs(DB.stats.importedOrigins) do n=n+#tostring(okKey)+24 end
    end
    Store._bytesCacheDB=DB; Store._bytesCacheVer=Store.version; Store._bytesCacheVal=n
    return n
end
function Store.RecordError(kind,err)
    if not writable() then return end
    local stats=ensure(DB,"stats")
    local errors=ensure(stats,"errors")
    local disabled=ensure(stats,"disabled")
    errors[kind]=(errors[kind] or 0)+1
    if errors[kind]>=5 then disabled[kind]=true end
    Store.ProbeLog(kind,tostring(err)); changed()
end
function Store.IsDisabled(kind) return Store.readOnly or (type(DB)=="table" and type(DB.stats)=="table" and type(DB.stats.disabled)=="table" and DB.stats.disabled[kind]) or false end
function Store.ResetErrors()
    if writable() then
        local stats=ensure(DB,"stats")
        stats.errors={}; stats.disabled={}; changed()
    end
end
function Store.ProbeLog(tag,msg)
    if not writable() or type(DB.probe)~="table" or not DB.probe.enabled then return end
    local log=ensure(DB.probe,"log"); log[#log+1]={at=Store.Now(),tag=tostring(tag),msg=tostring(msg)}; if #log>500 then table.remove(log,1) end
end

local function rowName(row)
    local h=H(); local name=type(row.extra)=="table" and row.extra.name or nil
    if not name and h and h.ItemName and row.itemID then name=h.ItemName(row.itemID) end
    if secret(name) then return "" end
    return name or ("Item "..tostring(row.itemID or 0))
end
function Store.SelectRows(filters)
    filters=filters or {}; local from,to=filters.from,filters.to
    if filters.period and filters.period~="all" then
        local count=filters.period=="today" and 0 or tonumber(filters.period:match("^(%d+)d$"))
        if count then
            local today=Store.DayKey()
            local todayNum=dayKeyToDayNum(today)
            if todayNum then
                from=from or dayNumToDayKey(todayNum-max(0,count-1))
            else
                from=from or Store.DayKey(Store.Now()-max(0,count-1)*86400)
            end
            to=to or today
        end
    end
    local fromDay=type(from)=="number" and Store.DayKey(from) or from
    local toDay=type(to)=="number" and Store.DayKey(to) or to
    local out={}; local needle=string.lower(filters.search or "")
    Store.IterDays(fromDay,toDay,function(day,rows)
        for idx,row in ipairs(rows or {}) do
            if type(row)=="table" then
                local rTime=tonumber(row.time) or 0
                if (not filters.char or filters.char=="all" or filters.char==row.char)
                    and (not filters.econ or filters.econ==row.econ)
                    and (not filters.itemID or tonumber(filters.itemID)==row.itemID)
                    and (not filters.type or filters.type=="all" or row.type==filters.type or Store.MatchesTypeGroup(row.type,filters.type))
                    and (type(from)~="number" or rTime>=from) and (type(to)~="number" or rTime<=to) then
                    local matchSearch = (needle == "")
                    if not matchSearch then
                        local e=type(row.extra)=="table" and row.extra or {}
                        local searchable=table.concat({tostring(rowName(row) or ""),tostring(row.type or ""),tostring(row.char or ""),tostring(row.where or ""),tostring(e.counterparty or e.buyer or e.seller or "")}," "):lower()
                        matchSearch = searchable:find(needle,1,true) ~= nil
                    end
                    if matchSearch then
                        local r=copy(row); r.extra=type(r.extra)=="table" and r.extra or {}; r.extra.eid=Store.EventID(row,day,idx); out[#out+1]=r
                    end
                end
            end
        end
    end)
    table.sort(out,function(a,b)
        local ta,tb=tonumber(a.time) or 0,tonumber(b.time) or 0
        if ta~=tb then return ta<tb end
        local ae=type(a.extra)=="table" and a.extra.eid or ""
        local be=type(b.extra)=="table" and b.extra.eid or ""
        return tostring(ae)<tostring(be)
    end)
    return out
end
local function csvField(v)
    if v==nil then return "" end
    local s=tostring(v)
    if type(v)=="string" and s:match("^%s*[=+%-%@\t\r\n]") then s="'"..s end
    if s:find('[,"\r\n]') then return '"'..s:gsub('"','""')..'"' end; return s
end
function Store.Export(filters)
    local lines={"time,date,char,econ,type,itemID,itemName,qty,unit,total,cogs,fee,counterparty,where,eid"}
    for _,r in ipairs(Store.SelectRows(filters)) do
        local e=type(r.extra)=="table" and r.extra or {}; local fields={r.time,fmtDate("%Y-%m-%d %H:%M:%S",r.time),r.char,r.econ,r.type,r.itemID,rowName(r),r.qty,r.unit,r.total,r.cogs or "",e.fee or "",e.counterparty or e.buyer or e.seller or "",r.where,e.eid}
        for i=1,15 do fields[i]=csvField(fields[i]) end; lines[#lines+1]=table.concat(fields,",")
    end
    return table.concat(lines,"\n")
end
local coalesceAdditiveExtras = { "gross", "depLost", "allocBasis", "depositReturned", "estUnits", "rep", "favor", "relisted", "repriced", "deSrcCost" }
function Store.CoalesceRows(rows,windowSec)
    if type(rows)~="table" then return {} end
    local w=tonumber(windowSec)
    if not w or w~=w or w==math.huge or w==-math.huge then w=300 end
    local out={}; local window=max(0,w)
    for _,row in ipairs(rows) do
        if type(row)=="table" then
            local e=type(row.extra)=="table" and row.extra or {}; local party=e.counterparty or e.buyer or e.seller or ""
            local last=out[#out]; local le=last and type(last.extra)=="table" and last.extra or {}
            local rTime=tonumber(row.time); local lTime=last and tonumber(last.time) or nil
            local timesValid=rTime and lTime and rTime==rTime and lTime==lTime and rTime~=math.huge and rTime~=-math.huge and lTime~=math.huge and lTime~=-math.huge
            if last and row.char==last.char and row.type==last.type and row.itemID==last.itemID and row.unit==last.unit
                and party==(le.counterparty or le.buyer or le.seller or "")
                and (e.serviceGroup or "")==(le.serviceGroup or "")
                and (e.serviceRole or "")==(le.serviceRole or "")
                and (e.direction or "")==(le.direction or "")
                and timesValid and math.abs(rTime-lTime)<=window then
                last.qty=(tonumber(last.qty) or 0)+(tonumber(row.qty) or 0)
                last.total=(tonumber(last.total) or 0)+(tonumber(row.total) or 0)
                local rc=tonumber(row.cogs)
                if rc~=nil then last.cogs=(tonumber(last.cogs) or 0)+rc end
                local rp=tonumber(row.profit)
                if rp~=nil then last.profit=(tonumber(last.profit) or 0)+rp end
                local rd=tonumber(row.depLost)
                if rd~=nil then last.depLost=(tonumber(last.depLost) or 0)+rd end
                last.fee=(tonumber(last.fee) or 0)+(tonumber(e.fee) or 0)
                if type(last.extra)~="table" then last.extra={} end
                if last.fee~=0 or last.extra.fee~=nil or e.fee~=nil then last.extra.fee=last.fee end
                for _,k in ipairs(coalesceAdditiveExtras) do
                    local ev=tonumber(e[k])
                    if ev~=nil then last.extra[k]=(tonumber(last.extra[k]) or 0)+ev end
                end
                if (tonumber(last.extra.estUnits) or 0)>0 or e.est then
                    last.extra.est=1
                end
                last.rawEventIDs[#last.rawEventIDs+1]=Store.EventID(row)
            else
                local r=copy(row); r.fee=tonumber(e.fee) or 0; r.rawEventIDs={Store.EventID(row)}; out[#out+1]=r
            end
        end
    end
    return out
end

local function stateSnapshot(source)
    return {basis=copy(source.basis),basisResetAt=copy(source.basisResetAt or {}),lastItemPostAt=copy(source.lastItemPostAt or {}),lastItemBuyAt=copy(source.lastItemBuyAt or {}),deOriginPool=copy(source.deOriginPool or {}),lots=copy(source.lots),ret=copy(source.ret),pouches=copy(source.pouches),itemStats=copy(source.itemStats),
        recon=copy(source.stats.recon),historicalBasis=copy(source.historicalBasis),favorCostSum=source.stats.favorCostSum,favorGainSum=source.stats.favorGainSum}
end
local function allRows()
    local out={}; Store.IterDays(nil,nil,function(day,rows)
        for i,r in ipairs(rows) do local v=copy(r); v._day=day; v.extra=v.extra or {}; v.extra.eid=Store.EventID(r,day,i); out[#out+1]=v end
    end)
    return out
end
function Store.EnsureReplayBase()
    if DB.replayBase then return end
    local base=stateSnapshot(DB); local rows=allRows()
    local positions={}; for i,r in ipairs(rows) do positions[r]=i end
    local function sequence(r) return r.extra.replayOrder or positions[r] end
    table.sort(rows,function(a,b) if a.time~=b.time then return a.time>b.time end; return sequence(a)>sequence(b) end)
    local function undo(econ,id,qty,cost)
        if id<=0 or qty==0 then return end
        local b=ensure(ensure(base.basis,econ),id)
        local value=(b.qty or 0)*(b.avg or 0)+cost; b.qty=max(0,(b.qty or 0)+qty)
        if b.qty>0 then
            b.avg=max(0,value)/b.qty
        else
            b.avg=0
            b.src=nil
        end
    end
    if DB.seed.tsm then
        local seeded,already={},{}
        for _,ev in ipairs(DB.basisEvents) do if ev.tsmRemainder then ensure(already,ev.econ)[ev.itemID]=true end end
        for i=#rows,1,-1 do
            local r=rows[i]
            if r.extra.tsm and r.itemID>0 then
                local b=ensure(ensure(seeded,r.econ),r.itemID); b.qty=b.qty or 0; b.avg=b.avg or 0
                if buyTypes[r.type] and r.qty>0 then b.avg=(b.qty*b.avg+math.abs(r.total))/(b.qty+r.qty); b.qty=b.qty+r.qty
                elseif sellTypes[r.type] then b.qty=max(0,b.qty-r.qty) end
            end
        end
        for econ,items in pairs(seeded) do
            local live=false; for c in pairs(DB.stats.firstLive) do if Store.DeriveEcon(c)==econ then live=true; break end end
            if not live then for id,b in pairs(items) do
                if b.qty>0 and not (already[econ] and already[econ][id]) then
                    local seedAt=type(DB.seed.tsm)=="table" and DB.seed.tsm.at or nil
                    DB.basisEvents[#DB.basisEvents+1]={time=seedAt or Store.Now(),econ=econ,itemID=id,qty=b.qty,paid=b.qty*b.avg,tsmRemainder=true,order=replayOrder()}
                end
            end end
        end
    end
    local backwards={}
    for _,r in ipairs(rows) do backwards[#backwards+1]={time=r.time,order=sequence(r),row=r} end
    for _,ev in ipairs(DB.basisEvents) do backwards[#backwards+1]={time=ev.time,order=ev.order or 0,event=ev} end
    table.sort(backwards,function(a,b) if a.time~=b.time then return a.time>b.time end; return a.order>b.order end)
    for _,entry in ipairs(backwards) do
        if entry.event then
            local ev=entry.event
            if ev.econ and ev.itemID and ev.qty then
                local b=base.basis[ev.econ] and base.basis[ev.econ][ev.itemID]
                local paid=ev.paid or ev.qty*(b and b.avg or 0)
                local reverseQty=ev.qty<0 and (ev.known or -ev.qty) or -ev.qty
                undo(ev.econ,ev.itemID,reverseQty,-paid)
            end
            if ev.verifiedZeroStock and ev.econ and ev.itemID
                and type(base.basisResetAt)=="table" and type(base.basisResetAt[ev.econ])=="table"
                and base.basisResetAt[ev.econ][ev.itemID]==ev.time then
                base.basisResetAt[ev.econ][ev.itemID]=nil
            end
        else
        local r=entry.row
        local e=r.extra
        if not e.tsm then
            if buyTypes[r.type] then
                if not (e.serviceGroup and e.serviceGroup~="" and e.serviceRole=="mat_in") then
                    undo(r.econ,r.itemID,-r.qty,-math.abs(r.total))
                end
            elseif sellTypes[r.type] then
                if not (e.serviceGroup and e.serviceGroup~="" and e.serviceRole=="output_out") then
                    local known=max(0,r.qty-(tonumber(e.estUnits) or 0))
                    local cost=max(0,(r.cogs or 0)-(tonumber(e.estUnits) or 0)*Store.EstimateCraftOrMarketCost(r.itemID))
                    undo(r.econ,r.itemID,known,cost)
                    e.autoCost=true
                end
            elseif r.type=="CRAFT" then
                if not (e.serviceGroup and e.serviceGroup~="" and e.serviceRole=="craft") then
                    if r.itemID>0 and r.qty>0 then
                        undo(r.econ,r.itemID,-r.qty,-(r.cogs or e.reagentCost or 0))
                    end
                    if type(e.reagentInputs)=="string" and e.reagentInputs~="" then
                        local inputs={}
                        for rid,rqty in e.reagentInputs:gmatch("(%d+):([%d%.]+)") do
                            local nid,nq=tonumber(rid),tonumber(rqty)
                            if nid and nid>0 and nq and nq>0 then inputs[#inputs+1]={id=nid,qty=nq} end
                        end
                        if #inputs>0 then
                            local sum=0
                            for _,v in ipairs(inputs) do
                                local b=base.basis[r.econ] and base.basis[r.econ][v.id]
                                v.weight=v.qty*((b and b.qty>0 and b.avg) or Store.EstimateCraftOrMarketCost(v.id))
                                sum=sum+v.weight
                            end
                            local cost=max(0,r.cogs or e.reagentCost or 0)
                            local assigned=0
                            for i,v in ipairs(inputs) do
                                local share=i==#inputs and cost-assigned or floor(cost*(sum>0 and v.weight/sum or 1/#inputs))
                                undo(r.econ,v.id,v.qty,share); assigned=assigned+share
                            end
                        end
                    end
                end
            elseif r.type=="DESTROY" then
                if type(e.outputs)=="string" and e.outputs~="" then
                    for oid,oq,alloc in e.outputs:gmatch("(%d+):([%d%.]+):([%d%.]+)") do
                        local nid,nq,nc=tonumber(oid),tonumber(oq),tonumber(alloc)
                        if nid and nid>0 and nq and nq>0 then
                            undo(r.econ,nid,-nq,-(nc or 0))
                        end
                    end
                end
                if r.itemID>0 and r.qty>0 then
                    undo(r.econ,r.itemID,r.qty,r.cogs or 0)
                end
            elseif r.type=="DISENCHANT_BROKEN" then
                undo(r.econ,r.itemID,r.qty,r.cogs or 0)
            elseif r.type=="DISENCHANT_RECEIVE" then
                local prevBasis=(e.costCarryover==true) and (tonumber(e.allocBasis) or 0) or (tonumber(e.allocBasis) or tonumber(e.marketValue) or 0)
                undo(r.econ,r.itemID,-r.qty,-prevBasis)
            elseif r.type=="WRIT_TURNIN" or r.type=="CRATE_TURNIN" then
                local inputs={{id=r.itemID,qty=r.type=="WRIT_TURNIN" and 1 or max(1,r.qty)}}
                if r.type=="WRIT_TURNIN" and (tonumber(e.reqItemID) or 0)>0 and (tonumber(e.reqQty) or 0)>0 then inputs[#inputs+1]={id=e.reqItemID,qty=e.reqQty} end
                if e.bundleInputs then for id,qty in e.bundleInputs:gmatch("(%d+):([%d%.]+)") do inputs[#inputs+1]={id=tonumber(id),qty=tonumber(qty)} end end
                local sum=0
                for _,v in ipairs(inputs) do
                    local b=base.basis[r.econ] and base.basis[r.econ][v.id]
                    v.weight=v.qty*((b and b.qty>0 and b.avg) or Store.EstimateCraftOrMarketCost(v.id)); sum=sum+v.weight
                end
                local cost=max(0,(r.cogs or 0)-(r.type=="CRATE_TURNIN" and (e.bundleCost or e.reagentCost or 0) or 0)); local assigned=0
                for i,v in ipairs(inputs) do
                    local share=i==#inputs and cost-assigned or floor(cost*(sum>0 and v.weight/sum or 1/#inputs))
                    undo(r.econ,v.id,v.qty,share); assigned=assigned+share
                end
                if r.type=="CRATE_TURNIN" then
                    base.favorCostSum=(base.favorCostSum or 0)-((r.cogs or 0)-max(0,r.total or 0))
                    base.favorGainSum=max(0,(base.favorGainSum or 0)-(tonumber(e.favor) or 0))
                end
                e.autoCost=true
                if #inputs>1 then e.replayEstimated=1 end
            elseif r.type=="FAVOR_GAIN" then
                base.favorGainSum=max(0,(base.favorGainSum or 0)-(tonumber(e.favor) or r.qty or 0))
            elseif r.type=="FAVOR_SPEND" then
                if r.itemID>0 and r.qty>0 then
                    undo(r.econ,r.itemID,-r.qty,-(max(0,-(r.total or 0))+(tonumber(e.favorCopperValue) or 0)))
                end
            end
        end
        end
    end
    base.itemStats={}; base.pouches={}; base.ret={}; base.recon={}; base.deOriginPool={}; base.lastItemPostAt={}; base.lastItemBuyAt={}
    -- Preserve lots created before raw coverage, while replay owns the recorded posts.
    for c,items in pairs(base.lots) do for id,lots in pairs(items) do
        for i=#lots,1,-1 do for _,r in ipairs(rows) do
            if r.type=="AH_POST" and r.char==c and r.itemID==id and ((r.extra.auctionID and r.extra.auctionID==lots[i].auctionID) or r.time==lots[i].postedAt) then table.remove(lots,i); break end
        end end
        for _, lot in ipairs(lots) do
            local pt = type(lot)=="table" and tonumber(lot.postedAt) or 0
            if pt > 0 then
                local lpC = ensure(base.lastItemPostAt, c)
                if pt > (tonumber(lpC[id]) or 0) then lpC[id] = pt end
            end
        end
    end end
    DB.replayBase=base
    if next(DB.itemStats)==nil then
        table.sort(rows,function(a,b) if a.time~=b.time then return a.time<b.time end; return sequence(a)<sequence(b) end)
        for _,r in ipairs(rows) do itemMeta(r) end
    end
    -- Persist identities and inferred auto-cost flags without changing the packed format.
    local derived={}; for _,r in ipairs(rows) do derived[r.extra.eid]=r.extra end
    for day,d in pairs(DB.days) do
        local list=d.r or Store.UnpackDayString(d.s)
        for i,r in ipairs(list) do
            r.extra=r.extra or {}; r.extra.eid=Store.EventID(r,day,i)
            if sellTypes[r.type] and not r.extra.tsm then r.extra.autoCost=true end
            local e=derived[r.extra.eid]
            if e and e.autoCost then r.extra.autoCost=true; r.extra.replayEstimated=e.replayEstimated end
        end
        if d.s then d.s=Store.PackRows(list) else d.r=list end
    end
end
-- Explicit correction runs in a private database; publish only after a complete replay.
local function replay(source,rows,events,base)
    local original,originalStore=DB,Store.db
    local work=copy(source); local b=base or {}
    work.days={}; work.roll={}; work.dayStats={}
    local hasArchivedRoll = type(source.archivedRoll) == "table" and next(source.archivedRoll) ~= nil
    if not hasArchivedRoll then
        for day in pairs(source.archivedDays or {}) do
            if day ~= Store.ARCHIVE_DAY and source.roll[day] then work.roll[day] = copy(source.roll[day]) end
        end
    end
    for day in pairs(source.archivedDays or {}) do
        if day ~= Store.ARCHIVE_DAY and source.dayStats[day] then work.dayStats[day] = copy(source.dayStats[day]) end
    end
    if hasArchivedRoll then
        work.roll[Store.ARCHIVE_DAY] = copy(source.archivedRoll)
    end
    if type(source.dayStats) == "table" and type(source.dayStats[Store.ARCHIVE_DAY]) == "table" then
        work.dayStats[Store.ARCHIVE_DAY] = copy(source.dayStats[Store.ARCHIVE_DAY])
    end
    work.basis=copy(b.basis or {}); work.basisResetAt=copy(b.basisResetAt or {}); work.lastItemPostAt=copy(b.lastItemPostAt or {}); work.lastItemBuyAt=copy(b.lastItemBuyAt or {}); work.deOriginPool=copy(b.deOriginPool or {}); work.lots=copy(b.lots or {}); work.ret=copy(b.ret or {}); work.pouches=copy(b.pouches or {})
    work.itemStats=copy(b.itemStats or {}); work.itemMeta=nil
    work.stats.favorCostSum=b.favorCostSum or 0; work.stats.favorGainSum=b.favorGainSum or 0
    for c,r in pairs(work.stats.recon) do
        local previous=b.recon and b.recon[c]
        r.recorded=(previous and previous.at==r.at and previous.gold==r.gold and previous.order==r.order) and (previous.recorded or 0) or 0
    end
    local deBrokenKey={}
    for i,r in ipairs(rows) do
        if r.type=="DISENCHANT_BROKEN" then
            local e=type(r.extra)=="table" and r.extra or nil
            local gk=(e and type(e.deGroup)=="string" and e.deGroup~="") and e.deGroup or nil
            if gk then
                local ord=(e and e.replayOrder) or i
                local cur=deBrokenKey[gk]
                if not cur or r.time>cur.time or (r.time==cur.time and ord>cur.order) then
                    deBrokenKey[gk]={time=r.time,order=ord}
                end
            end
        end
    end
    local timeline={}
    for i,r in ipairs(rows) do
        local e=type(r.extra)=="table" and r.extra or nil
        local ord=(e and e.replayOrder) or i
        local sortTime,sortOrder,dePhase=r.time,ord,0
        if r.type=="DISENCHANT_RECEIVE" then
            local gk=(e and type(e.deGroup)=="string" and e.deGroup~="") and e.deGroup or nil
            local bk=gk and deBrokenKey[gk] or nil
            if bk then
                dePhase=1
                if sortTime<bk.time or (sortTime==bk.time and sortOrder<bk.order) then
                    sortTime=bk.time; sortOrder=bk.order
                end
            end
        end
        timeline[#timeline+1]={time=r.time,sortTime=sortTime,sortOrder=sortOrder,dePhase=dePhase,row=r,order=ord,tie=i}
    end
    for i,event in ipairs(events or {}) do
        local ord=event.order or 0
        timeline[#timeline+1]={time=event.time,sortTime=event.time,sortOrder=ord,dePhase=0,event=event,order=ord,tie=i}
    end
    table.sort(timeline,function(a,b)
        if a.sortTime~=b.sortTime then return a.sortTime<b.sortTime end
        if a.sortOrder~=b.sortOrder then return a.sortOrder<b.sortOrder end
        if a.dePhase~=b.dePhase then return a.dePhase<b.dePhase end
        if not a.row~=not b.row then return a.event~=nil end
        return a.tie<b.tie
    end)
    local deGroupOutputs,deGroupResolved,repairedDEItems={},{},{}
    local serviceGroups,custodyPool={},{}
    for _,entry in ipairs(timeline) do
        local row=entry.row
        if row then
            local e=row.extra or {}; row.extra=e
            if row.type=="DISENCHANT_RECEIVE" then
                local gk=(type(e.deGroup)=="string" and e.deGroup~="") and e.deGroup or nil
                if gk then
                    local grp=deGroupOutputs[gk]
                    if not grp then grp={}; deGroupOutputs[gk]=grp end
                    grp[#grp+1]={row=row,weight=max(0,tonumber(e.marketValue) or 0),qty=max(0,tonumber(row.qty) or 0)}
                end
            end
            local sg=(type(e.serviceGroup)=="string" and e.serviceGroup~="") and e.serviceGroup or nil
            if sg then
                local sgrp=serviceGroups[sg]
                if not sgrp then sgrp={hasOutputOut=false,hasFee=false,hasCraft=false,hasMatIn=false,roles={}}; serviceGroups[sg]=sgrp end
                local sr=type(e.serviceRole)=="string" and e.serviceRole or nil
                if sr and sr~="" then
                    sgrp.roles[sr]=(sgrp.roles[sr] or 0)+1
                    if sr=="output_out" then sgrp.hasOutputOut=true
                    elseif sr=="fee" then sgrp.hasFee=true
                    elseif sr=="craft" then sgrp.hasCraft=true
                    elseif sr=="mat_in" then sgrp.hasMatIn=true end
                end
            end
        end
    end
    DB=work; Store.db=work; Store._replaying=true
    Store._replayCustody=custodyPool; Store._replayServiceGroups=serviceGroups
    local historicalBasis=copy(b.historicalBasis or {}); work.historicalBasis=historicalBasis
    local version,accountingVersion,ahSalesVersion,ahLedgerVersion,craftYieldVersion,craftYieldResetVersion,trackedAccountingVersion=Store.version,Store.accountingVersion,Store.ahSalesVersion,Store.ahLedgerVersion,Store.craftYieldVersion,Store.craftYieldResetVersion,Store._trackedAccountingVersion
    local craftYieldLog=Store.craftYieldLog
    local ok,err=pcall(function()
        for _,entry in ipairs(timeline) do
            if entry.event then
                local ev=entry.event
                if ev.cash then
                    local r=ensure(work.stats.recon,ev.char)
                    if (r.order and (ev.order or 0)>r.order) or (not r.order and (not r.at or ev.time>=r.at)) then r.recorded=(r.recorded or 0)+ev.cash end
                elseif ev.pruneLots then Store.PruneMissingLots(ev.char,ev.activeIDs,ev.activeCounts,ev.maxPostedAt)
                elseif ev.tsmRemainder then
                    local b=historicalBasis[ev.econ] and historicalBasis[ev.econ][ev.itemID]
                    if b and b.qty>0 then Store.AddBasis(ev.econ,ev.itemID,b.qty,b.qty*b.avg,nil,ev.src or b.src) end
                elseif ev.qty and ev.qty>0 then
                    Store.AddBasis(ev.econ,ev.itemID,ev.qty,ev.paid or 0,nil,ev.src or ((ev.paid or 0)==0 and "loot" or nil))
                    if ev.portfolioSync then
                        if (ev.src=="de" or ev.src=="mixed") and type(ev.deEntries)=="table" and #ev.deEntries>0 then
                            restoreOriginPoolEntries(ev.econ,ev.itemID,ev.deEntries)
                        elseif DB.deOriginPool and DB.deOriginPool[ev.econ] then
                            DB.deOriginPool[ev.econ][ev.itemID]=nil
                        end
                    end
                elseif ev.syncClear or (ev.qty or 0)<0 then
                    Store.ConsumeBasis(ev.econ,ev.itemID,-(ev.qty or 0),{
                        time=ev.time,
                        portfolioSync=ev.portfolioSync,
                        verifiedZeroStock=ev.verifiedZeroStock,
                        syncClear=ev.syncClear,
                    })
                end
            else
                local row=entry.row; local e=row.extra or {}; row.extra=e
                if e.tsm and row.itemID>0 then
                    local b=ensure(ensure(historicalBasis,row.econ),row.itemID); b.qty=b.qty or 0; b.avg=b.avg or 0
                    if buyTypes[row.type] and row.qty>0 then
                        b.avg=(b.qty*b.avg+math.abs(row.total))/(b.qty+row.qty); b.qty=b.qty+row.qty
                    elseif sellTypes[row.type] then
                        local known=min(row.qty,b.qty); local missing=row.qty-known
                        row.cogs=floor(known*b.avg+0.5)+floor(missing*Store.EstimateCraftOrMarketCost(row.itemID)+0.5)
                        b.qty=b.qty-known; e.est=missing>0 and 1 or nil; e.estUnits=missing>0 and missing or nil
                    end
                end
                if not e.tsm and (e.autoCost or e.recomputeCost or (sellTypes[row.type] and repairedDEItems[row.itemID] and not e.manualCost)) then
                    if row.type~="CRAFT" or e.reagentInputs or e.reagentCost then
                        row.cogs=nil; e.est=nil; e.estUnits=nil
                    end
                    if sellTypes[row.type] then e.deOrigin=nil; e.deOrigins=nil; e.deOriginPack=nil end
                end
                if row.type=="DISENCHANT_RECEIVE" and e.costCarryover~=true then
                    local gk=(type(e.deGroup)=="string" and e.deGroup~="") and e.deGroup or nil
                    if not (gk and deGroupResolved[gk]) then
                        e.allocBasis=0; e.costCarryover=true; row.unit=0
                        if row.itemID and row.itemID>0 then repairedDEItems[row.itemID]=true end
                    end
                end
                if row.type=="CRAFT" and e.reagentInputs then
                    e.reagents={}; for id,qty in e.reagentInputs:gmatch("(%d+):([%d%.]+)") do e.reagents[#e.reagents+1]={itemID=tonumber(id),qty=tonumber(qty)} end
                end
                if row.type=="CRATE_TURNIN" and e.bundleInputs then
                    e.bundles={}; for id,qty in e.bundleInputs:gmatch("(%d+):([%d%.]+)") do e.bundles[#e.bundles+1]={itemID=tonumber(id),qty=tonumber(qty)} end
                end
                local recon=work.stats.recon[row.char]
                if recon and recon.gold~=nil and ((recon.order and (e.replayOrder or 0)<=recon.order) or (not recon.order and recon.at and row.time<recon.at)) then row.skipRecon=true end
                assert(Store.Append(row),"replay rejected event")
                if row.type=="DISENCHANT_BROKEN" then
                    local gk=(type(e.deGroup)=="string" and e.deGroup~="") and e.deGroup or nil
                    local grp=gk and deGroupOutputs[gk] or nil
                    if grp and #grp>0 then
                        local srcCost=max(0,tonumber(row.cogs) or tonumber(e.deSrcCost) or 0)
                        local totalMV,totalUnits=0,0
                        for _,item in ipairs(grp) do
                            totalMV=totalMV+item.weight
                            totalUnits=totalUnits+item.qty
                        end
                        local used=0
                        for idx,item in ipairs(grp) do
                            local share=0
                            if srcCost>0 then
                                if idx==#grp then
                                    share=max(0,srcCost-used)
                                else
                                    local ratio=(totalMV>0) and (item.weight/totalMV) or (item.qty/max(1,totalUnits))
                                    share=floor(srcCost*ratio)
                                end
                                used=used+share
                            end
                            local ie=item.row.extra
                            local wasLegacy=(ie.costCarryover~=true) or (tonumber(ie.allocBasis)~=share)
                            ie.allocBasis=share
                            ie.costCarryover=true
                            item.row.unit=floor(share/max(1,item.qty)+0.5)
                            if wasLegacy and item.row.itemID and item.row.itemID>0 then
                                repairedDEItems[item.row.itemID]=true
                            end
                        end
                        deGroupResolved[gk]=true
                    end
                end
            end
        end
        -- Loot counters remain authoritative; basis mutations are replayed from the separate journal.
        for day,chars in pairs(source.roll or {}) do
            if day~=Store.ARCHIVE_DAY and not work.archivedDays[day] then for c,items in pairs(chars) do for id,r in pairs(items) do
                if (r.looted or 0)~=0 then roll(day,c,id).looted=r.looted end
            end end end
        end
    end)
    DB=original; Store.db=originalStore; Store._replaying=nil; Store._appending=nil; Store._replayCustody=nil; Store._replayServiceGroups=nil; Store.version=version; Store.accountingVersion=accountingVersion; Store.ahSalesVersion=ahSalesVersion; Store.ahLedgerVersion=ahLedgerVersion; Store.craftYieldVersion=craftYieldVersion; Store.craftYieldResetVersion=craftYieldResetVersion; Store.craftYieldLog=craftYieldLog; Store._trackedAccountingVersion=trackedAccountingVersion
    if not ok then return nil,tostring(err) end
    work._liveCustody=custodyPool; work._liveServiceGroups=serviceGroups
    return work
end
local function publishReplay(work)
    liveCustody=work._liveCustody or {}; liveServiceGroups=work._liveServiceGroups or {}
    work._liveCustody=nil; work._liveServiceGroups=nil
    for day,d in pairs(DB.days) do if d.s and work.days[day] then work.days[day]={s=Store.PackRows(work.days[day].r)} end end
    for _,k in ipairs({"days","roll","dayStats","basis","basisResetAt","lastItemPostAt","lastItemBuyAt","deOriginPool","lots","ret","pouches","itemStats"}) do DB[k]=work[k] end
    if type(DB.archivedRoll)=="table" and next(DB.archivedRoll)~=nil then DB.roll[Store.ARCHIVE_DAY]=DB.archivedRoll end
    clearUnpackedCache()
    personalEquip.resetAll()
    charRowCountCache=nil
    DB.itemMeta=nil; DB.stats.recon=work.stats.recon; DB.stats.favorCostSum=work.stats.favorCostSum; DB.stats.favorGainSum=work.stats.favorGainSum
    DB.stats.nextReplayOrder=max(DB.stats.nextReplayOrder or 0,work.stats.nextReplayOrder or 0)
    for c in pairs(DB.stats.chars) do Store.UpdateTodayListedSnap(c) end
    Store.craftYieldResetVersion=(Store.craftYieldResetVersion or 1)+1
    Store.craftYieldLog={}
    Store.ahLedgerVersion=(Store.ahLedgerVersion or 1)+1
    changed()
end
function Store.Rebuild()
    if not writable() then return {ok=false,err="store is read-only"} end
    local work,err=replay(DB,allRows(),DB.basisEvents,DB.replayBase)
    if not work then return {ok=false,err=err} end
    publishReplay(work); return {ok=true}
end
function Store.RecordCraftYield(spellID, itemID, madeQty, castsCount, rolls)
    if not writable() then return nil end
    local sid = tonumber(spellID)
    local made = tonumber(madeQty)
    local casts = tonumber(castsCount) or 1
    if not finite(sid) or sid <= 0 or not finite(made) or made <= 0 or not finite(casts) then return nil end
    sid = floor(sid + 0.5)
    casts = max(1, floor(casts + 0.5))
    DB.craftYieldStats = type(DB.craftYieldStats) == "table" and DB.craftYieldStats or {}
    local rec = DB.craftYieldStats[sid]
    if type(rec) ~= "table" then
        rec = { itemID = 0, casts = 0, totalOutput = 0, hist = {}, lastAt = 0 }
        DB.craftYieldStats[sid] = rec
    end
    local outID = tonumber(itemID)
    if finite(outID) and outID > 0 then rec.itemID = floor(outID + 0.5) end
    rec.casts = (tonumber(rec.casts) or 0) + casts
    rec.totalOutput = (tonumber(rec.totalOutput) or 0) + made
    rec.lastAt = Store.Now()
    rec.hist = type(rec.hist) == "table" and rec.hist or {}
    if type(rolls) == "table" and #rolls > 0 then
        for _, rv in ipairs(rolls) do
            local r = tonumber(rv)
            if finite(r) and r > 0 then
                r = floor(r + 0.5)
                rec.minSeen = rec.minSeen and min(rec.minSeen, r) or r
                rec.maxSeen = rec.maxSeen and max(rec.maxSeen, r) or r
                rec.hist[r] = (tonumber(rec.hist[r]) or 0) + 1
            end
        end
    elseif casts == 1 then
        local r = max(1, floor(made + 0.5))
        rec.minSeen = rec.minSeen and min(rec.minSeen, r) or r
        rec.maxSeen = rec.maxSeen and max(rec.maxSeen, r) or r
        rec.hist[r] = (tonumber(rec.hist[r]) or 0) + 1
    end
    local nextVer = (Store.craftYieldVersion or 1) + 1
    Store.craftYieldLog = Store.craftYieldLog or {}
    local logOutID = (finite(outID) and outID > 0) and floor(outID + 0.5) or (tonumber(rec.itemID) or 0)
    Store.craftYieldLog[nextVer] = { itemID = logOutID, spellID = sid }
    local pruneBefore = nextVer - 64
    for k in pairs(Store.craftYieldLog) do
        if type(k) == "number" and k <= pruneBefore then
            Store.craftYieldLog[k] = nil
        end
    end
    changed(nil, "craft_yield", false)
    return rec
end
function Store.GetCraftYieldStats(spellID)
    local sid = tonumber(spellID)
    if not DB or type(DB.craftYieldStats) ~= "table" or not finite(sid) or sid <= 0 then return nil end
    local rec = DB.craftYieldStats[floor(sid + 0.5)]
    if type(rec) ~= "table" then return nil end
    local casts = tonumber(rec.casts) or 0
    local total = tonumber(rec.totalOutput) or 0
    if casts <= 0 or total <= 0 then return nil end
    return {
        spellID = floor(sid + 0.5),
        itemID = tonumber(rec.itemID) or 0,
        casts = casts,
        totalOutput = total,
        avg = total / casts,
        minSeen = rec.minSeen,
        maxSeen = rec.maxSeen,
        hist = copy(rec.hist or {}),
        lastAt = rec.lastAt,
    }
end
local function validateEditCorrection(correction)
    for _,k in ipairs({"itemID","qty","unit","total"}) do
        local n=correction[k]; if n~=nil and (not finite(n) or (k~="total" and n<0) or ((k=="qty" or k=="itemID") and n~=floor(n))) then return false,"invalid "..k end
    end
    if correction.extra~=nil then
        if type(correction.extra)~="table" then return false,"invalid metadata" end
        for k,v in pairs(correction.extra) do if k=="eid" or (type(v)~="string" and type(v)~="number" and type(v)~="boolean") or (type(v)=="number" and not finite(v)) then return false,"invalid metadata" end end
    end
    return true
end
local function applyEditToRow(row,correction)
    row.extra=row.extra or {}
    local effItemID=correction.itemID~=nil and correction.itemID or (tonumber(row.itemID) or 0)
    local effQty=correction.qty~=nil and correction.qty or (tonumber(row.qty) or 0)
    if positiveQtyTypes[row.type] and effQty<=0 then return false,"invalid qty" end
    local hasServiceSpell=(correction.extra and correction.extra.serviceSpell~=nil) or (row.extra.serviceSpell~=nil)
    if row.type=="CRAFT" and effQty<=0 and effItemID>0 and not hasServiceSpell then return false,"invalid qty" end
    local itemChanged=(correction.itemID~=nil and correction.itemID~=row.itemID)
    for _,k in ipairs({"itemID","qty","unit","total"}) do if correction[k]~=nil then row[k]=correction[k] end end
    for k,v in pairs(correction.extra or {}) do row.extra[k]=v end
    if itemChanged then
        if row.extra.name=="" and (tonumber(row.itemID) or 0)>0 then row.extra.name=nil end
        if sellTypes[row.type] then
            row.cogs=nil; row.extra.est=nil; row.extra.estUnits=nil
            row.extra.deOrigin=nil; row.extra.deOrigins=nil; row.extra.deOriginPack=nil
            if not (correction.extra and correction.extra.manualCost~=nil) then row.extra.manualCost=nil end
            row.extra.recomputeCost=true
        end
    end
    if sellTypes[row.type] and (correction.total~=nil or correction.unit~=nil or correction.qty~=nil) then
        if not (correction.extra and correction.extra.gross~=nil) then row.extra.gross=nil end
        if not (correction.extra and correction.extra.fee~=nil) then
            if row.extra.gross~=nil and row.type=="AH_SELL" then
                row.extra.fee=max(0,(tonumber(row.extra.gross) or 0)-max(0,tonumber(row.total) or 0))
            else
                row.extra.fee=nil
            end
        end
        if not (correction.extra and correction.extra.manualCost~=nil) and not row.extra.manualCost then
            row.cogs=nil; row.extra.est=nil; row.extra.estUnits=nil
            row.extra.deOrigin=nil; row.extra.deOrigins=nil; row.extra.deOriginPack=nil
            row.extra.recomputeCost=true
        end
    end
    return true
end
local function markRecomputeIfNeeded(r)
    if sellTypes[r.type] or r.type == "MAIL_ITEM" or (r.type == "CRAFT" and (r.extra.reagentInputs or r.extra.reagentCost)) then
        r.extra.recomputeCost = true
    end
end
local function cleanupOrphanGroup(rows, groupID)
    if type(groupID) ~= "string" or groupID == "" then return end
    local siblings = {}
    local hasAnchor = false
    for _, r in ipairs(rows) do
        if r.extra and r.extra.serviceGroup == groupID then
            siblings[#siblings + 1] = r
            local sr = r.extra.serviceRole
            if sr == "fee" or sr == "output_out" or sr == "craft" then hasAnchor = true end
        end
    end
    if #siblings < 2 or not hasAnchor then
        for _, r in ipairs(siblings) do
            r.extra.serviceGroup = nil
            r.extra.serviceRole = nil
            r.extra.serviceExpensed = nil
            markRecomputeIfNeeded(r)
        end
    else
        for _, r in ipairs(siblings) do
            markRecomputeIfNeeded(r)
        end
    end
end
function Store.Correct(eventID,correction)
    if not writable() then return {ok=false,err="store is read-only"} end
    if type(correction)~="table" or (correction.action~="delete" and correction.action~="edit") then return {ok=false,err="invalid correction"} end
    local validC,errC=validateEditCorrection(correction)
    if not validC then return {ok=false,err=errC} end
    local rows=allRows(); local target
    for i,r in ipairs(rows) do if r.extra.eid==eventID then target=i; break end end
    if not target then
        local day,idx=tostring(eventID):match("^(%d%d%d%d%-%d%d%-%d%d):(%d+)$")
        local d=day and DB.days[day]; local list=d and (d.r or Store.UnpackDayString(d.s))
        local r=list and list[tonumber(idx)]
        if r then local eid=Store.EventID(r,day,tonumber(idx)); for i,v in ipairs(rows) do if v.extra.eid==eid then target=i; break end end end
    end
    if not target then return {ok=false,err="event not found (raw history may have been pruned)"} end
    if correction.action=="delete" then
        local deletedRow=table.remove(rows,target)
        local deletedGroup=deletedRow and deletedRow.extra and deletedRow.extra.serviceGroup
        cleanupOrphanGroup(rows, deletedGroup)
    else
        local okE,errE=applyEditToRow(rows[target],correction)
        if not okE then return {ok=false,err=errE} end
    end
    local work,err=replay(DB,rows,DB.basisEvents,DB.replayBase)
    if not work then return {ok=false,err=err} end
    -- Keep the SavedVariables root identity for existing consumers.
    publishReplay(work); return {ok=true,eid=eventID,action=correction.action}
end
function Store.CorrectBatch(edits)
    if not writable() then return {ok=false,err="store is read-only",repaired=0} end
    if type(edits)~="table" or #edits==0 then return {ok=true,repaired=0} end
    local rows=allRows()
    local byEid={}
    for i,r in ipairs(rows) do
        if r.extra and r.extra.eid then byEid[r.extra.eid]=i end
    end
    local repaired=0
    for _,item in ipairs(edits) do
        if type(item)=="table" and item.eid~=nil and type(item.correction)=="table" and item.correction.action=="edit" then
            if validateEditCorrection(item.correction) then
                local idx=byEid[item.eid]
                if not idx then
                    local day,rowIdx=tostring(item.eid):match("^(%d%d%d%d%-%d%d%-%d%d):(%d+)$")
                    local d=day and DB.days[day]; local list=d and (d.r or Store.UnpackDayString(d.s))
                    local r0=list and list[tonumber(rowIdx)]
                    if r0 then idx=byEid[Store.EventID(r0,day,tonumber(rowIdx))] end
                end
                if idx and applyEditToRow(rows[idx],item.correction) then
                    repaired=repaired+1
                end
            end
        end
    end
    if repaired==0 then return {ok=true,repaired=0} end
    local work,err=replay(DB,rows,DB.basisEvents,DB.replayBase)
    if not work then return {ok=false,err=err,repaired=0} end
    publishReplay(work)
    return {ok=true,repaired=repaired}
end

do
    local VALID_SERVICE_ROLES = { mat_in = true, craft = true, output_out = true, fee = true }
    local MAX_DISMISSED_SERVICES = 200

    local function serviceSaltHash(text)
        local h = 5381
        for i = 1, #text do
            h = ((h * 33) + string.byte(text, i)) % 4294967296
        end
        return string.format("%08x", h)
    end

    local function ensureServiceSalt()
        if type(DB.stats.serviceSalt) == "string" and DB.stats.serviceSalt ~= "" then
            return DB.stats.serviceSalt
        end
        local seed = tostring(DB.stats.originID or "") .. ":" .. tostring(Store.Now()) .. ":" .. tostring(DB) .. ":" .. tostring(Store.CurrentCharAndEcon())
        if type(_G.UnitGUID) == "function" then
            local ok, guid = pcall(_G.UnitGUID, "player")
            if ok and not secret(guid) and type(guid) == "string" then seed = seed .. ":" .. guid end
        end
        local randomFn = _G.random or (math and math.random)
        if randomFn then
            local ok, rv = pcall(randomFn, 1, 2147483646)
            if ok and not secret(rv) and type(rv) == "number" and finite(rv) then seed = seed .. ":" .. tostring(rv) end
        end
        return serviceSaltHash(seed)
    end

    function Store.LinkServiceGroup(entries, roleMap)
        if not writable() then return { ok = false, err = "store is read-only" } end
        if type(entries) ~= "table" or #entries == 0 then return { ok = false, err = "entries required" } end
        local normalized = {}
        local seen = {}
        for _, item in ipairs(entries) do
            local eid, role
            if type(item) == "table" then
                eid = item.eid or item.eventID
                role = item.role
            elseif type(item) == "string" then
                eid = item
                role = type(roleMap) == "table" and roleMap[eid] or nil
            end
            if type(eid) ~= "string" or eid == "" then
                return { ok = false, err = "invalid event id" }
            end
            if type(role) ~= "string" or not VALID_SERVICE_ROLES[role] then
                return { ok = false, err = "invalid service role" }
            end
            if seen[eid] then
                if seen[eid] ~= role then return { ok = false, err = "conflicting role for event" } end
            else
                seen[eid] = role
                normalized[#normalized + 1] = { eid = eid, role = role }
            end
        end
        local rows = allRows()
        local byEid = {}
        for _, r in ipairs(rows) do
            if r.extra and r.extra.eid then byEid[r.extra.eid] = r end
        end
        local matchedRows = {}
        local prunedBefore = DB.prunedBefore
        for _, entry in ipairs(normalized) do
            local r = byEid[entry.eid]
            if not r then
                return { ok = false, err = "event not found (raw history may have been pruned)" }
            end
            if prunedBefore and (r._day or Store.DayKey(r.time)) < prunedBefore then
                return { ok = false, err = "cannot link event before pruned cutoff" }
            end
            matchedRows[#matchedRows + 1] = { row = r, role = entry.role }
        end
        local salt = ensureServiceSalt()
        local maxId = DB.stats.nextServiceGroupID or 0
        for _, r in ipairs(rows) do
            local rsg = r.extra and r.extra.serviceGroup
            if type(rsg) == "string" then
                local rSalt, rNum = rsg:match("^svc:([^:]+):(%d+)$")
                local n = (rSalt == salt and tonumber(rNum)) or tonumber(rsg:match("^svc:(%d+)$"))
                if n and n > maxId then maxId = n end
            end
        end
        local nextId = maxId + 1
        local groupID = "svc:" .. salt .. ":" .. tostring(nextId)
        local affectedOldGroups = {}
        for _, item in ipairs(matchedRows) do
            local r = item.row
            local prevGroup = r.extra.serviceGroup
            if type(prevGroup) == "string" and prevGroup ~= "" and prevGroup ~= groupID then
                affectedOldGroups[prevGroup] = true
            end
            r.extra.serviceGroup = groupID
            r.extra.serviceRole = item.role
            markRecomputeIfNeeded(r)
        end
        for oldGroup in pairs(affectedOldGroups) do
            cleanupOrphanGroup(rows, oldGroup)
        end
        local work, err = replay(DB, rows, DB.basisEvents, DB.replayBase)
        if not work then return { ok = false, err = err } end
        DB.stats.serviceSalt = salt
        DB.stats.nextServiceGroupID = nextId
        publishReplay(work)
        return { ok = true, groupID = groupID, count = #matchedRows }
    end

    function Store.UnlinkServiceGroup(groupID)
        if not writable() then return { ok = false, err = "store is read-only" } end
        if type(groupID) ~= "string" or groupID == "" then return { ok = false, err = "invalid groupID" } end
        local rows = allRows()
        local cleared = 0
        local prunedBefore = DB.prunedBefore
        for _, r in ipairs(rows) do
            if r.extra and r.extra.serviceGroup == groupID then
                if prunedBefore and (r._day or Store.DayKey(r.time)) < prunedBefore then
                    return { ok = false, err = "cannot unlink event before pruned cutoff" }
                end
                r.extra.serviceGroup = nil
                r.extra.serviceRole = nil
                r.extra.serviceExpensed = nil
                markRecomputeIfNeeded(r)
                cleared = cleared + 1
            end
        end
        if cleared == 0 then return { ok = true, groupID = groupID, count = 0 } end
        local work, err = replay(DB, rows, DB.basisEvents, DB.replayBase)
        if not work then return { ok = false, err = err } end
        publishReplay(work)
        return { ok = true, groupID = groupID, count = cleared }
    end

    function Store.DismissServiceCandidate(sig)
        if not writable() then return false end
        if type(sig) ~= "string" or sig == "" then return false end
        local dismissed = ensure(DB.stats, "dismissedServices")
        dismissed[sig] = Store.Now()
        local list = {}
        for k, v in pairs(dismissed) do
            list[#list + 1] = { key = k, ts = tonumber(v) or 0 }
        end
        if #list > MAX_DISMISSED_SERVICES then
            table.sort(list, function(a, b)
                if a.ts ~= b.ts then return a.ts < b.ts end
                if a.key == sig then return false end
                if b.key == sig then return true end
                return tostring(a.key) < tostring(b.key)
            end)
            for i = 1, #list - MAX_DISMISSED_SERVICES do
                dismissed[list[i].key] = nil
            end
        end
        changed(nil, "accounting", false)
        return true
    end

    function Store.ClearDismissedServices()
        if not writable() then return false end
        DB.stats.dismissedServices = {}
        changed(nil, "accounting", false)
        return true
    end
end

function Store.PreviewPrune(beforeDay)
    if not DB then Store.Init() end
    if Store.readOnly then return {ok=false,err="store is read-only"} end
    if dayKeyToDayNum(beforeDay)==nil then return {ok=false,err="invalid cutoff day"} end
    local p={daysToPrune=0,rowsToPrune=0,rollDaysToFold=0,snapsToPrune=0,estBytesBefore=Store.EstimateBytes(),estBytesAfter=0}
    local saved=0
    for day,d in pairs(DB.days) do if day<beforeDay then
        p.daysToPrune=p.daysToPrune+1; p.rowsToPrune=p.rowsToPrune+#(d.r or Store.UnpackDayString(d.s)); saved=saved+#day+16+(d.s and #d.s or #(d.r or {})*140)
    end end
    for day,chars in pairs(DB.roll) do if day~=Store.ARCHIVE_DAY and day<beforeDay then
        if not DB.archivedDays[day] then p.rollDaysToFold=p.rollDaysToFold+1 end
        saved=saved+#tostring(day)+16
        if type(chars)=="table" then
            for ck,items in pairs(chars) do
                saved=saved+#tostring(ck)+16
                if type(items)=="table" then for _ in pairs(items) do saved=saved+180 end end
            end
        end
    end end
    for _,snaps in pairs(type(DB.snaps)=="table" and DB.snaps or {}) do
        if type(snaps)=="table" then
            for day in pairs(snaps) do if day<beforeDay then p.snapsToPrune=p.snapsToPrune+1; saved=saved+112 end end
        end
    end
    for day,chars in pairs(DB.loot) do if day~=Store.ARCHIVE_DAY and day<beforeDay then
        saved=saved+#day+16; for ck,counters in pairs(chars) do saved=saved+#tostring(ck)+16; for key in pairs(counters) do saved=saved+#key+16 end end
    end end
    p.estBytesAfter=max(0,p.estBytesBefore-saved); return p
end
function Store.PruneBefore(beforeDay)
    if not writable() then return {ok=false,err="store is read-only"} end
    local preview=Store.PreviewPrune(beforeDay); if preview.ok==false then return preview end
    if DB.prunedBefore and beforeDay<DB.prunedBefore then return {ok=false,err="cutoff precedes archived checkpoint"} end
    local rows=allRows()
    local svcBefore,svcAfter={},{}
    for _,r in ipairs(rows) do
        local sg=r.extra and r.extra.serviceGroup
        if type(sg)=="string" and sg~="" then
            if (r._day or Store.DayKey(r.time))<beforeDay then svcBefore[sg]=true else svcAfter[sg]=true end
        end
    end
    for sg in pairs(svcBefore) do
        if svcAfter[sg] then return {ok=false,err="cutoff splits active service group "..sg} end
    end
    local oldRows,oldEvents,keepEvents={},{},{}
    for _,r in ipairs(rows) do if (r._day or Store.DayKey(r.time))<beforeDay then oldRows[#oldRows+1]=r end end
    for _,ev in ipairs(DB.basisEvents) do if Store.DayKey(ev.time)<beforeDay then oldEvents[#oldEvents+1]=ev else keepEvents[#keepEvents+1]=ev end end
    local checkpoint,err=replay(DB,oldRows,oldEvents,DB.replayBase)
    if not checkpoint then return {ok=false,err=err} end
    for day,chars in pairs(DB.roll) do if day~=Store.ARCHIVE_DAY and day<beforeDay then
        if not DB.archivedDays[day] then
            for c,items in pairs(chars) do for id,r in pairs(items) do
                local archived=ensure(ensure(DB.archivedRoll,c),id)
                for _,key in ipairs(rollFields) do archived[key]=(archived[key] or 0)+(r[key] or 0) end
                if (r.ahSold or 0)~=0 then archived.ahSold=(archived.ahSold or 0)+r.ahSold end
                if (r.ahGross or 0)~=0 then archived.ahGross=(archived.ahGross or 0)+r.ahGross end
            end end
            DB.archivedDays[day]=true
        end
        DB.roll[day]=nil
    end end
    if next(DB.archivedRoll) then DB.roll[Store.ARCHIVE_DAY]=DB.archivedRoll end
    for day,chars in pairs(DB.dayStats) do if day~=Store.ARCHIVE_DAY and day<beforeDay then
        if type(chars)=="table" then
            local dstDay=ensure(DB.dayStats,Store.ARCHIVE_DAY)
            for c,ds in pairs(chars) do
                if type(ds)=="table" then
                    mergeDayStatsChar(ensure(dstDay,c),ds)
                end
            end
        end
        DB.dayStats[day]=nil
    end end
    for day in pairs(DB.days) do if day<beforeDay then DB.days[day]=nil end end
    personalEquip.pruneBefore(beforeDay)
    for c,snaps in pairs(DB.snaps) do
        if type(snaps)=="table" then
            for day in pairs(snaps) do if day<beforeDay then snaps[day]=nil end end
            if next(snaps)==nil then DB.snaps[c]=nil end
        end
    end
    for day,chars in pairs(DB.loot) do if day~=Store.ARCHIVE_DAY and day<beforeDay then
        for c,counters in pairs(chars) do for key,qty in pairs(counters) do
            local dest=ensure(DB.archivedLoot,c); dest[key]=(dest[key] or 0)+qty
        end end
        DB.loot[day]=nil
    end end
    -- A reserved epoch-day aggregate exposes all-time totals to the schema-1 Model.
    -- Real daily counters are removed; rolling periods never include this projection.
    if next(DB.archivedLoot) then DB.loot[Store.ARCHIVE_DAY]=DB.archivedLoot end
    clearUnpackedCache()
    personalEquip.resetAll()
    charRowCountCache=nil
    DB.replayBase=stateSnapshot(checkpoint); DB.basisEvents=keepEvents; DB.prunedBefore=beforeDay
    Store.ahLedgerVersion=(Store.ahLedgerVersion or 1)+1
    changed(); preview.ok=true; return preview
end

local function splitForeverCharKey(cKey)
    if type(cKey) ~= "string" or cKey == "" then return nil end
    if cKey == "Normal-Horde-Forever-Player" then return nil end
    if cKey:match("^%d%d%d%d%-%d%d%-%d%d$") then return nil end
    local econ, tail = cKey:match("^([^%-]+%-[^%-]+)%-(.*)$")
    local prefix, realm, name
    if econ and tail then
        if tail:sub(1, 1) == "-" then
            realm = ""
            name = tail:sub(2)
            prefix = econ .. "-"
        else
            local rTwo, nTwo = tail:match("^(.*)%-([^%s%-]+%s+[^%s]+)$")
            if rTwo and nTwo then
                realm, name = rTwo, nTwo
                prefix = econ .. "-" .. realm
            else
                local rOne, nOne = tail:match("^(.*)%-([^%-]+)$")
                if rOne and nOne then
                    realm, name = rOne, nOne
                    prefix = econ .. "-" .. realm
                elseif tail ~= "" then
                    prefix, name, realm = econ, tail, ""
                end
            end
        end
    else
        local p2, n2 = cKey:match("^([^%-]+%-[^%-]*)%-(.+)$")
        if p2 and n2 then
            prefix, name, realm = p2, n2, ""
        else
            return nil
        end
    end
    if not prefix or prefix == "" or not name or name == "" then return nil end
    name = (name:match("^%s*(.-)%s*$") or ""):gsub("%s+", " ")
    if name == "" then return nil end
    local first, rest = name:match("^([^%s]+)%s+(.+)$")
    if first and rest and rest ~= "" then
        return prefix, name, first, true, realm
    end
    return prefix, name, name, false, realm
end

function Store.InvalidateDayCache(day)
    clearUnpackedCache(day)
    charRowCountCache = nil
    if ns.Model and ns.Model.Invalidate then ns.Model.Invalidate() end
    Store.ahLedgerVersion = (Store.ahLedgerVersion or 1) + 1
    changed(nil, "accounting", true)
end

function Store.IsCharMergeDeclined(oldKey)
    if type(oldKey) ~= "string" or oldKey == "" then return false end
    return type(DB) == "table" and type(DB.stats) == "table"
        and type(DB.stats.declinedCharMerges) == "table"
        and DB.stats.declinedCharMerges[oldKey] == true
end

function Store.SetCharMergeDeclined(oldKey, declined)
    if not writable() or type(oldKey) ~= "string" or oldKey == "" then return false end
    local map = ensure(DB.stats, "declinedCharMerges")
    map[oldKey] = declined and true or nil
    lastSurnameMigrationKey = nil
    if ns.Inventory then
        ns.Inventory._canonCache = nil
        ns.Inventory.version = (ns.Inventory.version or 1) + 1
    end
    if ns.Model and ns.Model.Invalidate then ns.Model.Invalidate() end
    changed(nil, "accounting", true)
    return true
end

local function mergeRollItemMap(dstItems, srcItems)
    if type(srcItems) ~= "table" then return end
    for itemID, sr in pairs(srcItems) do
        if type(sr) == "table" then
            local dr = ensure(dstItems, itemID)
            for k, v in pairs(sr) do
                if type(v) == "number" then
                    dr[k] = (tonumber(dr[k]) or 0) + v
                elseif dr[k] == nil then
                    dr[k] = v
                end
            end
        end
    end
end

local function mergeCounterMap(dstMap, srcMap)
    if type(srcMap) ~= "table" then return end
    for k, v in pairs(srcMap) do
        if type(v) == "number" then
            dstMap[k] = (tonumber(dstMap[k]) or 0) + v
        elseif dstMap[k] == nil then
            dstMap[k] = v
        end
    end
end

local function copyLiveStateKey(rootTbl, oldKey, newKey, allowEmptyOverwrite)
    if type(rootTbl) ~= "table" or rootTbl[oldKey] == nil then return false end
    local dst = rootTbl[newKey]
    if dst == nil or (allowEmptyOverwrite and type(dst) == "table" and next(dst) == nil) then
        rootTbl[newKey] = rootTbl[oldKey]
    end
    rootTbl[oldKey] = nil
    return true
end

local function packedDayContainsChar(raw, charKey)
    if type(raw) ~= "string" or raw == "" or type(charKey) ~= "string" or charKey == "" then return false end
    if strsub(raw, 1, 4) == "MM1:" then
        return strfind(raw, tostring(#charKey) .. ":" .. charKey, 1, true) ~= nil
    end
    return strfind(raw, "," .. charKey .. ",", 1, true) ~= nil
end

local function rewriteDayContainer(dayTbl, migrationMap, oldKeyList, clearCache)
    if type(dayTbl) ~= "table" then return false end
    local touched = false
    for day, d in pairs(dayTbl) do
        if type(d) == "table" then
            if type(d.r) == "table" then
                local dayChanged = false
                for _, row in ipairs(d.r) do
                    if type(row) == "table" and row.char and migrationMap[row.char] then
                        row.char = migrationMap[row.char]
                        dayChanged = true
                    end
                end
                if dayChanged then
                    touched = true
                    if clearCache then clearUnpackedCache(day) end
                end
            elseif type(d.s) == "string" and d.s ~= "" then
                local maybeHit = false
                for _, oldKey in ipairs(oldKeyList) do
                    if packedDayContainsChar(d.s, oldKey) then
                        maybeHit = true
                        break
                    end
                end
                if maybeHit then
                    local rows = Store.UnpackDayString(d.s)
                    local dayChanged = false
                    for _, row in ipairs(rows) do
                        if type(row) == "table" and row.char and migrationMap[row.char] then
                            row.char = migrationMap[row.char]
                            dayChanged = true
                        end
                    end
                    if dayChanged then
                        d.s = Store.PackRows(rows)
                        touched = true
                        if clearCache then clearUnpackedCache(day) end
                    end
                end
            end
        end
    end
    return touched
end

local function mergeLotsForChar(lotsRoot, oldKey, newKey, skipEmptyDst)
    if type(lotsRoot) ~= "table" or type(lotsRoot[oldKey]) ~= "table" then return false end
    local oldLots = lotsRoot[oldKey]
    if type(lotsRoot[newKey]) ~= "table" then
        lotsRoot[newKey] = oldLots
        lotsRoot[oldKey] = nil
        return true
    end
    local dstCharLots = lotsRoot[newKey]
    if skipEmptyDst and next(dstCharLots) == nil then
        lotsRoot[oldKey] = nil
        return true
    end
    for itemID, lots in pairs(oldLots) do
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
    lotsRoot[oldKey] = nil
    return true
end

local function applyCharKeyMigration(migrationMap, oldKeyList, hostChars, opts)
    local changedAny = false
    local clearBackfillOpt = type(opts) == "table" and opts.clearWealthBackfill == true
    local mergeLotsOpt = type(opts) == "table" and opts.mergeLots == true
    for _, oldKey in ipairs(oldKeyList) do
        local newKey = migrationMap[oldKey]
        local prevNewInv = type(DB.inventory) == "table" and DB.inventory[newKey] or nil
        local oldInv = type(DB.inventory) == "table" and DB.inventory[oldKey] or nil
        local dstHadBankScan = (tonumber(prevNewInv and prevNewInv.bankAt) or 0) > 0
        local dstHadMailScan = (tonumber(prevNewInv and prevNewInv.mailAt) or 0) > 0
        -- 1. Live/current-state tables: backfill unscanned bank/mail into existing DB.inventory[newKey], merge non-dup lots
        if type(prevNewInv) == "table" and type(oldInv) == "table" then
            if not dstHadBankScan and next(prevNewInv.bank or {}) == nil and type(oldInv.bank) == "table" and next(oldInv.bank) ~= nil then
                prevNewInv.bank = copy(oldInv.bank)
                if type(oldInv.boundBank) == "table" and next(oldInv.boundBank) ~= nil then
                    prevNewInv.boundBank = copy(oldInv.boundBank)
                end
                if oldInv.bankAt ~= nil then prevNewInv.bankAt = oldInv.bankAt end
                changedAny = true
            end
            if not dstHadMailScan then
                if next(prevNewInv.mail or {}) == nil and type(oldInv.mail) == "table" and next(oldInv.mail) ~= nil then
                    prevNewInv.mail = copy(oldInv.mail)
                    changedAny = true
                end
                if (tonumber(prevNewInv.mailGold) or 0) <= 0 and (tonumber(oldInv.mailGold) or 0) > 0 then
                    prevNewInv.mailGold = tonumber(oldInv.mailGold) or 0
                    changedAny = true
                end
                if oldInv.mailAt ~= nil and (tonumber(oldInv.mailAt) or 0) > 0 then
                    prevNewInv.mailAt = oldInv.mailAt
                    changedAny = true
                end
                if oldInv.mailPaginated == true and prevNewInv.mailPaginated ~= true then
                    prevNewInv.mailPaginated = true
                    changedAny = true
                end
                if oldInv.mailVisible ~= nil and prevNewInv.mailVisible == nil then
                    prevNewInv.mailVisible = oldInv.mailVisible
                    changedAny = true
                end
                if oldInv.mailTotal ~= nil and prevNewInv.mailTotal == nil then
                    prevNewInv.mailTotal = oldInv.mailTotal
                    changedAny = true
                end
                if (tonumber(prevNewInv.ahMailGold) or 0) <= 0 and (tonumber(oldInv.ahMailGold) or 0) > 0 then
                    prevNewInv.ahMailGold = tonumber(oldInv.ahMailGold) or 0
                    changedAny = true
                end
                if (tonumber(prevNewInv.ahSellerUnresolvedGold) or 0) <= 0 and (tonumber(oldInv.ahSellerUnresolvedGold) or 0) > 0 then
                    prevNewInv.ahSellerUnresolvedGold = tonumber(oldInv.ahSellerUnresolvedGold) or 0
                    changedAny = true
                end
                for _, mField in ipairs({ "ahSellerQty", "ahSellerGoldByItem", "ahSellerMailEntries", "ahReturnMail", "ahExpiredMail", "ahCanceledMail", "closedCancelMailQty" }) do
                    if (type(prevNewInv[mField]) ~= "table" or next(prevNewInv[mField]) == nil)
                        and type(oldInv[mField]) == "table" and next(oldInv[mField]) ~= nil then
                        prevNewInv[mField] = copy(oldInv[mField])
                        changedAny = true
                    end
                end
            end
        end
        if copyLiveStateKey(DB.wealth, oldKey, newKey, false) then changedAny = true end
        if copyLiveStateKey(DB.inventory, oldKey, newKey, false) then changedAny = true end
        if type(DB.ownedAuctions) == "table" and type(DB.ownedAuctions[oldKey]) == "table" then
            local dstOwned = DB.ownedAuctions[newKey]
            local srcOwned = DB.ownedAuctions[oldKey]
            if type(dstOwned) ~= "table" or (tonumber(srcOwned.updatedAt) or 0) > (tonumber(dstOwned.updatedAt) or 0) then
                DB.ownedAuctions[newKey] = srcOwned
            end
            DB.ownedAuctions[oldKey] = nil
            changedAny = true
        end
        if mergeLotsOpt then
            if mergeLotsForChar(DB.lots, oldKey, newKey, true) then changedAny = true end
        else
            if copyLiveStateKey(DB.lots, oldKey, newKey, false) then changedAny = true end
        end
        if copyLiveStateKey(DB.seenMail, oldKey, newKey, false) then changedAny = true end
        if type(DB.seenMail) == "table" then
            local oldPrefix = tostring(#oldKey) .. ":" .. oldKey .. "|"
            local newPrefix = tostring(#newKey) .. ":" .. newKey .. "|"
            local oldPrefixLen = #oldPrefix
            local moveFps = {}
            for fpKey in pairs(DB.seenMail) do
                if type(fpKey) == "string" and strsub(fpKey, 1, oldPrefixLen) == oldPrefix then
                    moveFps[#moveFps + 1] = fpKey
                end
            end
            for _, oldFp in ipairs(moveFps) do
                local entry = DB.seenMail[oldFp]
                local newFp = newPrefix .. strsub(oldFp, oldPrefixLen + 1)
                if DB.seenMail[newFp] == nil then
                    if type(entry) == "table" and type(entry.base) == "string" and strsub(entry.base, 1, oldPrefixLen) == oldPrefix then
                        entry.base = newPrefix .. strsub(entry.base, oldPrefixLen + 1)
                    end
                    DB.seenMail[newFp] = entry
                end
                DB.seenMail[oldFp] = nil
                changedAny = true
            end
        end
        if copyLiveStateKey(DB.stats and DB.stats.lastStanding, oldKey, newKey, false) then changedAny = true end
        if copyLiveStateKey(DB.stats and DB.stats.recon, oldKey, newKey, false) then changedAny = true end
        if copyLiveStateKey(DB.ret, oldKey, newKey, true) then changedAny = true end
        if copyLiveStateKey(DB.pouches, oldKey, newKey, true) then changedAny = true end
        if type(DB.lastItemPostAt) == "table" and type(DB.lastItemPostAt[oldKey]) == "table" then
            local dstLP = ensure(DB.lastItemPostAt, newKey)
            for itemID, ts in pairs(DB.lastItemPostAt[oldKey]) do
                if (tonumber(ts) or 0) > (tonumber(dstLP[itemID]) or 0) then dstLP[itemID] = tonumber(ts) end
            end
            DB.lastItemPostAt[oldKey] = nil
            changedAny = true
        end
        if type(DB.lastItemBuyAt) == "table" and type(DB.lastItemBuyAt[oldKey]) == "table" then
            local dstLB = ensure(DB.lastItemBuyAt, newKey)
            for itemID, ts in pairs(DB.lastItemBuyAt[oldKey]) do
                if (tonumber(ts) or 0) > (tonumber(dstLB[itemID]) or 0) then dstLB[itemID] = tonumber(ts) end
            end
            DB.lastItemBuyAt[oldKey] = nil
            changedAny = true
        end

        -- 2. Historical snaps & intradaySnaps: copy missing days/chars and let real snaps overwrite backfilled == true
        local replacedBackfilled = false
        if type(DB.snaps) == "table" and type(DB.snaps[oldKey]) == "table" then
            local dstSnaps = ensure(DB.snaps, newKey)
            for day, snap in pairs(DB.snaps[oldKey]) do
                local cur = dstSnaps[day]
                if cur == nil then
                    dstSnaps[day] = snap
                elseif type(cur) == "table" and cur.backfilled == true and (type(snap) ~= "table" or snap.backfilled ~= true) then
                    dstSnaps[day] = snap
                    replacedBackfilled = true
                end
            end
            DB.snaps[oldKey] = nil
            changedAny = true
        end
        if type(DB.intradaySnaps) == "table" then
            for _, dayRec in pairs(DB.intradaySnaps) do
                local pts = type(dayRec) == "table" and dayRec.points
                if type(pts) == "table" then
                    for _, pt in pairs(pts) do
                        local ptChars = type(pt) == "table" and pt.chars
                        if type(ptChars) == "table" and ptChars[oldKey] ~= nil then
                            local cur = ptChars[newKey]
                            local src = ptChars[oldKey]
                            if cur == nil then
                                ptChars[newKey] = src
                            elseif type(cur) == "table" and cur.backfilled == true and (type(src) ~= "table" or src.backfilled ~= true) then
                                ptChars[newKey] = src
                                replacedBackfilled = true
                            end
                            ptChars[oldKey] = nil
                            changedAny = true
                        end
                    end
                end
            end
        end
        if (replacedBackfilled or clearBackfillOpt) and type(DB.wealthBackfill) == "table" then
            local newEcon = Store.DeriveEcon and Store.DeriveEcon(newKey) or nil
            if newEcon and DB.wealthBackfill[newEcon] ~= nil then
                DB.wealthBackfill[newEcon] = nil
                changedAny = true
            end
        end

        -- 3. Historical roll & archivedRoll (avoid double-merging Store.ARCHIVE_DAY alias)
        if type(DB.roll) == "table" then
            for _, byChar in pairs(DB.roll) do
                if type(byChar) == "table" and byChar ~= DB.archivedRoll and type(byChar[oldKey]) == "table" then
                    mergeRollItemMap(ensure(byChar, newKey), byChar[oldKey])
                    byChar[oldKey] = nil
                    changedAny = true
                end
            end
        end
        if type(DB.archivedRoll) == "table" then
            if type(DB.archivedRoll[oldKey]) == "table" then
                mergeRollItemMap(ensure(DB.archivedRoll, newKey), DB.archivedRoll[oldKey])
                DB.archivedRoll[oldKey] = nil
                changedAny = true
            end
            for day, byChar in pairs(DB.archivedRoll) do
                if type(day) == "string" and day:match("^%d%d%d%d%-%d%d%-%d%d$")
                    and type(byChar) == "table" and type(byChar[oldKey]) == "table" then
                    mergeRollItemMap(ensure(byChar, newKey), byChar[oldKey])
                    byChar[oldKey] = nil
                    changedAny = true
                end
            end
        end

        -- 4. Historical loot & archivedLoot (avoid double-merging Store.ARCHIVE_DAY alias)
        if type(DB.loot) == "table" then
            for _, byChar in pairs(DB.loot) do
                if type(byChar) == "table" and byChar ~= DB.archivedLoot and type(byChar[oldKey]) == "table" then
                    mergeCounterMap(ensure(byChar, newKey), byChar[oldKey])
                    byChar[oldKey] = nil
                    changedAny = true
                end
            end
        end
        if type(DB.archivedLoot) == "table" and type(DB.archivedLoot[oldKey]) == "table" then
            mergeCounterMap(ensure(DB.archivedLoot, newKey), DB.archivedLoot[oldKey])
            DB.archivedLoot[oldKey] = nil
            changedAny = true
        end

        -- 5. Daily summary stats
        if type(DB.dayStats) == "table" then
            for _, byChar in pairs(DB.dayStats) do
                if type(byChar) == "table" and type(byChar[oldKey]) == "table" then
                    mergeDayStatsChar(ensure(byChar, newKey), byChar[oldKey])
                    byChar[oldKey] = nil
                    changedAny = true
                end
            end
        end

        -- 6. Basis (legacy char-keyed basis if present)
        if type(DB.basis) == "table" and type(DB.basis[oldKey]) == "table" then
            local dstBasis = ensure(DB.basis, newKey)
            for itemID, sb in pairs(DB.basis[oldKey]) do
                if type(sb) == "table" then
                    local dbRec = dstBasis[itemID]
                    if type(dbRec) ~= "table" then
                        dstBasis[itemID] = copy(sb)
                    else
                        local q1 = tonumber(dbRec.qty) or 0
                        local q2 = tonumber(sb.qty) or 0
                        local a1 = tonumber(dbRec.avg) or 0
                        local a2 = tonumber(sb.avg) or 0
                        local totQ = q1 + q2
                        dbRec.qty = totQ
                        dbRec.avg = totQ > 0 and ((a1 * q1 + a2 * q2) / totQ) or 0
                        if totQ <= 0 then
                            dbRec.src = nil
                        elseif q1 <= 0 then
                            dbRec.src = sb.src
                        elseif q2 > 0 then
                            if sb.src and dbRec.src and dbRec.src ~= sb.src then
                                dbRec.src = "mixed"
                            else
                                dbRec.src = dbRec.src or sb.src
                            end
                        end
                    end
                end
            end
            DB.basis[oldKey] = nil
            changedAny = true
        end

        -- 7. Stats chars, firstLive, declinedCharMerges
        if DB.stats.chars[oldKey] ~= nil then
            DB.stats.chars[newKey] = true
            DB.stats.chars[oldKey] = nil
            changedAny = true
        end
        if DB.stats.firstLive[oldKey] ~= nil then
            local oldT = tonumber(DB.stats.firstLive[oldKey])
            local newT = tonumber(DB.stats.firstLive[newKey])
            if oldT then
                DB.stats.firstLive[newKey] = newT and min(newT, oldT) or oldT
            end
            DB.stats.firstLive[oldKey] = nil
            changedAny = true
        end
        if type(DB.stats.declinedCharMerges) == "table" and DB.stats.declinedCharMerges[oldKey] ~= nil then
            DB.stats.declinedCharMerges[oldKey] = nil
            changedAny = true
        end

        -- 8. replayBase consistency
        if type(DB.replayBase) == "table" then
            mergeLotsForChar(DB.replayBase.lots, oldKey, newKey)
            copyLiveStateKey(DB.replayBase.ret, oldKey, newKey, true)
            copyLiveStateKey(DB.replayBase.pouches, oldKey, newKey, true)
            copyLiveStateKey(DB.replayBase.recon, oldKey, newKey, false)
            if type(DB.replayBase.lastItemPostAt) == "table" and type(DB.replayBase.lastItemPostAt[oldKey]) == "table" then
                local dstLP = ensure(DB.replayBase.lastItemPostAt, newKey)
                for itemID, ts in pairs(DB.replayBase.lastItemPostAt[oldKey]) do
                    if (tonumber(ts) or 0) > (tonumber(dstLP[itemID]) or 0) then dstLP[itemID] = tonumber(ts) end
                end
                DB.replayBase.lastItemPostAt[oldKey] = nil
            end
            if type(DB.replayBase.lastItemBuyAt) == "table" and type(DB.replayBase.lastItemBuyAt[oldKey]) == "table" then
                local dstLB = ensure(DB.replayBase.lastItemBuyAt, newKey)
                for itemID, ts in pairs(DB.replayBase.lastItemBuyAt[oldKey]) do
                    if (tonumber(ts) or 0) > (tonumber(dstLB[itemID]) or 0) then dstLB[itemID] = tonumber(ts) end
                end
                DB.replayBase.lastItemBuyAt[oldKey] = nil
            end
        end

        -- 9. Host MerchantMasterDB.chars & auxiliary per-character host tables
        local _, oldName, _, _, oldRealm = splitForeverCharKey(oldKey)
        local _, newName, newFirst, _, newRealm = splitForeverCharKey(newKey)
        local oldEcon = Store.DeriveEcon and Store.DeriveEcon(oldKey) or nil
        if type(hostChars) == "table" and type(hostChars[oldKey]) == "table" then
            local oldChar = hostChars[oldKey]
            local targetChar = hostChars[newKey]
            if type(targetChar) ~= "table" then
                targetChar = {
                    name = newName or oldChar.name,
                    firstName = newFirst or oldChar.firstName,
                    realm = (newRealm and newRealm ~= "" and newRealm) or oldChar.realm,
                    faction = oldChar.faction,
                    economy = oldChar.economy,
                    guid = oldChar.guid,
                    bags = {},
                    boundBags = {},
                }
                hostChars[newKey] = targetChar
            else
                if newName and (type(targetChar.name) ~= "string" or targetChar.name == "") then targetChar.name = newName end
                if newFirst and (type(targetChar.firstName) ~= "string" or targetChar.firstName == "") then targetChar.firstName = newFirst end
                if targetChar.guid == nil and oldChar.guid ~= nil then targetChar.guid = oldChar.guid end
                if targetChar.realm == nil and oldChar.realm ~= nil then targetChar.realm = oldChar.realm end
                if targetChar.faction == nil and oldChar.faction ~= nil then targetChar.faction = oldChar.faction end
                if targetChar.economy == nil and oldChar.economy ~= nil then targetChar.economy = oldChar.economy end
                if targetChar.bags == nil and type(oldChar.bags) == "table" then targetChar.bags = copy(oldChar.bags) end
                if targetChar.boundBags == nil and type(oldChar.boundBags) == "table" then targetChar.boundBags = copy(oldChar.boundBags) end
            end
            if not dstHadBankScan and type(oldChar.bank) == "table" and (type(targetChar.bank) ~= "table" or next(targetChar.bank) == nil) then
                targetChar.bank = copy(oldChar.bank)
                if type(oldChar.boundBank) == "table" and (type(targetChar.boundBank) ~= "table" or next(targetChar.boundBank) == nil) then
                    targetChar.boundBank = copy(oldChar.boundBank)
                end
            end
            if not dstHadMailScan and type(oldChar.mail) == "table" and (type(targetChar.mail) ~= "table" or next(targetChar.mail) == nil) then
                targetChar.mail = copy(oldChar.mail)
            end
            for _, fld in ipairs({ "knownSpells", "knownOutputs", "knownNames", "scannedProfs", "cooldowns", "cooldownGroups", "writCooldowns", "completedWrits" }) do
                if type(oldChar[fld]) == "table" then
                    targetChar[fld] = type(targetChar[fld]) == "table" and targetChar[fld] or {}
                    for k, v in pairs(oldChar[fld]) do
                        if targetChar[fld][k] == nil then
                            targetChar[fld][k] = v
                        end
                    end
                end
            end
            hostChars[oldKey] = nil
            changedAny = true
        end

        if type(_G.MerchantMasterDB) == "table" then
            local mdb = _G.MerchantMasterDB
            if type(mdb.armoryWishlist) == "table" and type(mdb.armoryWishlist[oldKey]) == "table" then
                local dstW = ensure(mdb.armoryWishlist, newKey)
                for k, v in pairs(mdb.armoryWishlist[oldKey]) do
                    if dstW[k] == nil then dstW[k] = copy(v) end
                end
                mdb.armoryWishlist[oldKey] = nil
                changedAny = true
            end
            if type(mdb.armorySchool) == "table" and mdb.armorySchool[oldKey] ~= nil then
                if mdb.armorySchool[newKey] == nil then mdb.armorySchool[newKey] = mdb.armorySchool[oldKey] end
                mdb.armorySchool[oldKey] = nil
                changedAny = true
            end
            if type(mdb.professor) == "table" and oldName and newName and oldName ~= newName then
                local rOld = (type(oldRealm) == "string" and oldRealm ~= "") and oldRealm or "Forever"
                local rNew = (type(newRealm) == "string" and newRealm ~= "") and newRealm or rOld
                local newPK = newName .. "-" .. rNew
                local oldPKs = { oldName .. "-" .. rOld }
                if rNew ~= rOld then oldPKs[#oldPKs + 1] = oldName .. "-" .. rNew end
                for _, field in ipairs({ "knownSpells", "lockedRoutesByChar" }) do
                    local tbl = mdb.professor[field]
                    if type(tbl) == "table" then
                        for _, oldPK in ipairs(oldPKs) do
                            if oldPK ~= newPK and type(tbl[oldPK]) == "table" then
                                local dstP = ensure(tbl, newPK)
                                for k, v in pairs(tbl[oldPK]) do
                                    if dstP[k] == nil then dstP[k] = copy(v) end
                                end
                                tbl[oldPK] = nil
                                changedAny = true
                            end
                        end
                    end
                end
            end
            if oldEcon and oldName and newName and oldName:lower() ~= newName:lower() then
                local byEcon = mdb.mailPresets and mdb.mailPresets.byEcon
                local presets = type(byEcon) == "table" and byEcon[oldEcon]
                if type(presets) == "table" then
                    local oldLow = oldName:lower()
                    local function maybeReplacePreset(v)
                        if type(v) ~= "string" then return v, false end
                        local tr = v:match("^%s*(.-)%s*$") or ""
                        if tr:lower() == oldLow then return newName, true end
                        return v, false
                    end
                    for _, field in ipairs({ "bank", "investmentStorage", "auction", "mainCrafter" }) do
                        local nv, rep = maybeReplacePreset(presets[field])
                        if rep then presets[field] = nv; changedAny = true end
                    end
                    if type(presets.professions) == "table" then
                        for pk, pv in pairs(presets.professions) do
                            local nv, rep = maybeReplacePreset(pv)
                            if rep then presets.professions[pk] = nv; changedAny = true end
                        end
                    end
                end
            end
        end
    end

    -- Rewrite transferPairs and codExpectations
    if type(DB.stats) == "table" and type(DB.stats.transferPairs) == "table" then
        for _, tp in ipairs(DB.stats.transferPairs) do
            if type(tp) == "table" then
                if tp.fromChar and migrationMap[tp.fromChar] then
                    tp.fromChar = migrationMap[tp.fromChar]
                    changedAny = true
                end
                if tp.toChar and migrationMap[tp.toChar] then
                    tp.toChar = migrationMap[tp.toChar]
                    changedAny = true
                end
            end
        end
    end
    if type(DB.stats) == "table" and type(DB.stats.codExpectations) == "table" then
        for _, ce in ipairs(DB.stats.codExpectations) do
            if type(ce) == "table" then
                if ce.sellerChar and migrationMap[ce.sellerChar] then
                    ce.sellerChar = migrationMap[ce.sellerChar]
                    changedAny = true
                end
                if ce.recipient and migrationMap[ce.recipient] then
                    ce.recipient = migrationMap[ce.recipient]
                    changedAny = true
                elseif type(ce.recipient) == "string" and ce.recipient ~= "" and ce.sellerChar then
                    local sellerEcon = Store.DeriveEcon and Store.DeriveEcon(ce.sellerChar) or nil
                    for _, oldKey in ipairs(oldKeyList) do
                        local _, oldName = splitForeverCharKey(oldKey)
                        local oldEcon = Store.DeriveEcon and Store.DeriveEcon(oldKey) or nil
                        if oldName and sellerEcon == oldEcon and ce.recipient:lower() == oldName:lower() then
                            ce.recipient = migrationMap[oldKey]
                            changedAny = true
                            break
                        end
                    end
                end
            end
        end
    end

    -- Rewrite raw day rows (unpacked + packed) and basisEvents in a single pass
    if rewriteDayContainer(DB.days, migrationMap, oldKeyList, true) then changedAny = true end
    if rewriteDayContainer(DB.archivedDays, migrationMap, oldKeyList, false) then changedAny = true end
    if type(DB.basisEvents) == "table" then
        for _, ev in ipairs(DB.basisEvents) do
            if type(ev) == "table" and ev.char and migrationMap[ev.char] then
                ev.char = migrationMap[ev.char]
                changedAny = true
            end
        end
    end
    if type(DB.inTransitMail) == "table" then
        for _, m in ipairs(DB.inTransitMail) do
            if type(m) == "table" then
                if m.toChar and migrationMap[m.toChar] then
                    m.toChar = migrationMap[m.toChar]
                    changedAny = true
                end
                if m.fromChar and migrationMap[m.fromChar] then
                    m.fromChar = migrationMap[m.fromChar]
                    changedAny = true
                end
            end
        end
    end

    -- Update saved Analytics character filters (single & multi-select) if pointing at migrated keys
    if type(_G.MerchantMasterDB) == "table" then
        if _G.MerchantMasterDB.anChar and migrationMap[_G.MerchantMasterDB.anChar] then
            _G.MerchantMasterDB.anChar = migrationMap[_G.MerchantMasterDB.anChar]
            changedAny = true
        end
        if type(_G.MerchantMasterDB.anChars) == "table" then
            local toMigrate = {}
            for k, v in pairs(_G.MerchantMasterDB.anChars) do
                if v and migrationMap[k] then
                    toMigrate[#toMigrate + 1] = k
                end
            end
            for _, oldK in ipairs(toMigrate) do
                _G.MerchantMasterDB.anChars[migrationMap[oldK]] = true
                _G.MerchantMasterDB.anChars[oldK] = nil
                changedAny = true
            end
        end
    end
    return changedAny
end

local function collectAllCharKeys(hostChars, activeKey)
    local allKeys = {}
    local function addKey(k)
        if type(k) == "string" and k ~= "" and not k:match("^%d%d%d%d%-%d%d%-%d%d$") then
            allKeys[k] = true
        end
    end
    local function addKeysFrom(tbl)
        if type(tbl) ~= "table" then return end
        for k in pairs(tbl) do addKey(k) end
    end
    local function addNestedCharKeys(byDay)
        if type(byDay) ~= "table" then return end
        for _, byChar in pairs(byDay) do
            if type(byChar) == "table" then
                for cKey in pairs(byChar) do addKey(cKey) end
            end
        end
    end

    addKeysFrom(DB.wealth)
    addKeysFrom(DB.snaps)
    if type(DB.intradaySnaps) == "table" then
        for _, dayRec in pairs(DB.intradaySnaps) do
            local pts = type(dayRec) == "table" and dayRec.points
            if type(pts) == "table" then
                for _, pt in pairs(pts) do
                    if type(pt) == "table" then addKeysFrom(pt.chars) end
                end
            end
        end
    end
    addKeysFrom(DB.inventory)
    addKeysFrom(DB.lots)
    addKeysFrom(DB.ownedAuctions)
    addKeysFrom(DB.ret)
    addKeysFrom(DB.pouches)
    addKeysFrom(DB.lastItemPostAt)
    addKeysFrom(DB.lastItemBuyAt)
    if type(DB.basis) == "table" then
        for k in pairs(DB.basis) do
            if type(k) == "string" then
                local pfx = k:match("^(.+)%-([^%-]+)$")
                if pfx and strfind(pfx, "-", 1, true) then addKey(k) end
            end
        end
    end
    if type(DB.stats) == "table" then
        addKeysFrom(DB.stats.chars)
        addKeysFrom(DB.stats.firstLive)
        addKeysFrom(DB.stats.lastStanding)
        addKeysFrom(DB.stats.recon)
        if type(DB.stats.transferPairs) == "table" then
            for _, tp in ipairs(DB.stats.transferPairs) do
                if type(tp) == "table" then
                    addKey(tp.fromChar)
                    addKey(tp.toChar)
                end
            end
        end
        if type(DB.stats.codExpectations) == "table" then
            for _, ce in ipairs(DB.stats.codExpectations) do
                if type(ce) == "table" then
                    addKey(ce.sellerChar)
                    if type(ce.recipient) == "string" and strfind(ce.recipient, "-", 1, true) then
                        addKey(ce.recipient)
                    end
                end
            end
        end
    end
    addNestedCharKeys(DB.roll)
    if type(DB.archivedRoll) == "table" then
        for k, v in pairs(DB.archivedRoll) do
            if type(k) == "string" and k:match("^%d%d%d%d%-%d%d%-%d%d$") and type(v) == "table" then
                for cKey in pairs(v) do addKey(cKey) end
            else
                addKey(k)
            end
        end
    end
    addNestedCharKeys(DB.loot)
    addKeysFrom(DB.archivedLoot)
    addNestedCharKeys(DB.dayStats)
    for _, dayTbl in ipairs({ DB.days, DB.archivedDays }) do
        if type(dayTbl) == "table" then
            for _, d in pairs(dayTbl) do
                if type(d) == "table" and type(d.r) == "table" then
                    for _, row in ipairs(d.r) do
                        if type(row) == "table" then addKey(row.char) end
                    end
                end
            end
        end
    end
    if type(DB.basisEvents) == "table" then
        for _, ev in ipairs(DB.basisEvents) do
            if type(ev) == "table" then addKey(ev.char) end
        end
    end
    if type(DB.inTransitMail) == "table" then
        for _, m in ipairs(DB.inTransitMail) do
            if type(m) == "table" then
                addKey(m.toChar)
                addKey(m.fromChar)
            end
        end
    end
    addKeysFrom(hostChars)
    addKey(activeKey)
    return allKeys
end

local function packedDaysHaveChar(charKey)
    for _, dayTbl in ipairs({ DB.days, DB.archivedDays }) do
        if type(dayTbl) == "table" then
            for _, d in pairs(dayTbl) do
                if type(d) == "table" and packedDayContainsChar(d.s, charKey) then
                    return true
                end
            end
        end
    end
    return false
end

local function keyEconLower(cKey)
    local e = Store.DeriveEcon and Store.DeriveEcon(cKey) or ""
    return tostring(e):lower()
end

local function collectForeverBuckets(allKeys)
    local twoWordByBucket = {}
    local prefixesByEcon = {}
    local singleKeys = {}
    local singleSeen = {}
    for cKey in pairs(allKeys) do
        local prefix, _, first, isTwoWord = splitForeverCharKey(cKey)
        if prefix and first then
            local econLow = keyEconLower(cKey)
            local pSet = ensure(prefixesByEcon, econLow)
            pSet[prefix] = true
            local bucket = econLow .. "|" .. first:lower()
            if isTwoWord then
                local list = ensure(twoWordByBucket, bucket)
                list[#list + 1] = cKey
            else
                singleKeys[#singleKeys + 1] = cKey
                singleSeen[cKey] = true
            end
        end
    end
    for _, list in pairs(twoWordByBucket) do
        table.sort(list)
        if #list >= 1 then
            local pfx, _, fst = splitForeverCharKey(list[1])
            local econ = Store.DeriveEcon and Store.DeriveEcon(list[1]) or nil
            if fst and econ then
                local probePrefixes, probeSeen = {}, {}
                local function addProbe(p)
                    if type(p) == "string" and p ~= "" and not probeSeen[p] then
                        probeSeen[p] = true
                        probePrefixes[#probePrefixes + 1] = p
                    end
                end
                addProbe(pfx)
                addProbe(econ .. "-Forever")
                addProbe(econ .. "-")
                for ep in pairs(prefixesByEcon[econ:lower()] or {}) do addProbe(ep) end
                for _, candPfx in ipairs(probePrefixes) do
                    local synthOld = candPfx .. "-" .. fst
                    if not singleSeen[synthOld] and packedDaysHaveChar(synthOld) then
                        singleKeys[#singleKeys + 1] = synthOld
                        singleSeen[synthOld] = true
                    end
                end
            end
        end
    end
    table.sort(singleKeys)
    return twoWordByBucket, singleKeys
end

local function countMapKeys(t)
    if type(t) ~= "table" then return 0 end
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

local function surnameMigrationFingerprint(hostChars, activeKey)
    local hParts = {}
    if type(hostChars) == "table" then
        for ck, hc in pairs(hostChars) do
            hParts[#hParts + 1] = tostring(ck) .. "=" .. tostring(type(hc) == "table" and hc.guid or "")
        end
        table.sort(hParts)
    end
    local stats = type(DB.stats) == "table" and DB.stats or nil
    return tconcat({
        tostring(Store.version or 0),
        tostring(activeKey or ""),
        tostring(countMapKeys(stats and stats.chars)),
        tostring(countMapKeys(stats and stats.declinedCharMerges)),
        tostring(countMapKeys(DB.inventory)),
        tostring(countMapKeys(DB.ownedAuctions)),
        tostring(countMapKeys(DB.snaps)),
        tostring(countMapKeys(DB.intradaySnaps)),
        tostring(countMapKeys(DB.wealth)),
        tostring(countMapKeys(DB.days)),
        tostring(countMapKeys(DB.archivedDays)),
        tconcat(hParts, ";"),
    }, "|")
end

function Store.MigrateForeverSurnames(hostChars, activeKey)
    if not writable() then return 0, {} end
    local h = H()
    if hostChars == nil and type(_G.MerchantMasterDB) == "table" then
        hostChars = _G.MerchantMasterDB.chars
    end
    if activeKey == nil and h and h.app then
        activeKey = h.app.charKey
    end
    local fp = surnameMigrationFingerprint(hostChars, activeKey)
    if lastSurnameMigrationKey == fp then
        return 0, {}
    end

    local allKeys = collectAllCharKeys(hostChars, activeKey)
    local twoWordByBucket, singleKeys = collectForeverBuckets(allKeys)

    local migrationMap = {}
    local oldKeyList = {}
    for _, oldKey in ipairs(singleKeys) do
        if not Store.IsCharMergeDeclined(oldKey) and not (activeKey and oldKey == activeKey) then
            local prefix, name = splitForeverCharKey(oldKey)
            local bucket = prefix and name and (keyEconLower(oldKey) .. "|" .. name:lower())
            local cands = bucket and twoWordByBucket[bucket] or nil
            if cands and #cands > 0 then
                local oldHost = type(hostChars) == "table" and hostChars[oldKey] or nil
                local oldGuid = type(oldHost) == "table" and oldHost.guid or nil
                local target = nil
                if #cands == 1 then
                    local cand = cands[1]
                    local candHost = type(hostChars) == "table" and hostChars[cand] or nil
                    local candGuid = type(candHost) == "table" and candHost.guid or nil
                    if not (oldGuid and candGuid and oldGuid ~= candGuid) then
                        target = cand
                    end
                elseif activeKey then
                    local activeInCands = false
                    for _, c in ipairs(cands) do
                        if c == activeKey then activeInCands = true; break end
                    end
                    if activeInCands and oldGuid then
                        local actHost = type(hostChars) == "table" and hostChars[activeKey] or nil
                        local actGuid = type(actHost) == "table" and actHost.guid or nil
                        if actGuid and oldGuid == actGuid then
                            target = activeKey
                        end
                    end
                end
                if target and target ~= oldKey then
                    migrationMap[oldKey] = target
                    oldKeyList[#oldKeyList + 1] = oldKey
                end
            end
        end
    end

    if #oldKeyList == 0 then
        lastSurnameMigrationKey = fp
        return 0, {}
    end

    local changedAny = applyCharKeyMigration(migrationMap, oldKeyList, hostChars)
    if changedAny then
        clearUnpackedCache()
        lastSurnameMigrationKey = nil
        charRowCountCache = nil
        if ns.Inventory then
            ns.Inventory._canonCache = nil
            ns.Inventory.version = (ns.Inventory.version or 1) + 1
        end
        if ns.Model and ns.Model.Invalidate then ns.Model.Invalidate() end
        Store.ahLedgerVersion = (Store.ahLedgerVersion or 1) + 1
        changed(nil, "accounting", true)
        return #oldKeyList, migrationMap
    end
    lastSurnameMigrationKey = fp
    return 0, {}
end

local function getCharLedgerRowCounts()
    local daysTbl = type(DB) == "table" and DB.days or nil
    local archTbl = type(DB) == "table" and DB.archivedDays or nil
    local daysN = countMapKeys(daysTbl)
    local archN = countMapKeys(archTbl)
    if charRowCountCache
        and charRowCountCache.db == DB
        and charRowCountCache.ver == Store.version
        and charRowCountCache.daysRef == daysTbl
        and charRowCountCache.archRef == archTbl
        and charRowCountCache.daysN == daysN
        and charRowCountCache.archN == archN then
        return charRowCountCache.counts
    end
    local counts = {}
    Store.IterDays(nil, nil, function(_, rows)
        for _, r in ipairs(rows or {}) do
            if type(r) == "table" and type(r.char) == "string" and r.char ~= "" then
                counts[r.char] = (counts[r.char] or 0) + 1
            end
        end
    end)
    if type(archTbl) == "table" then
        for _, d in pairs(archTbl) do
            if type(d) == "table" then
                local rows = type(d.r) == "table" and d.r
                    or (type(d.s) == "string" and d.s ~= "" and Store.UnpackDayString(d.s))
                    or nil
                if rows then
                    for _, r in ipairs(rows) do
                        if type(r) == "table" and type(r.char) == "string" and r.char ~= "" then
                            counts[r.char] = (counts[r.char] or 0) + 1
                        end
                    end
                end
            end
        end
    end
    charRowCountCache = {
        db = DB,
        ver = Store.version,
        daysRef = daysTbl,
        archRef = archTbl,
        daysN = daysN,
        archN = archN,
        counts = counts,
    }
    return counts
end

local function charHasStoredInventory(charKey, hostChars)
    local inv = type(DB.inventory) == "table" and DB.inventory[charKey] or nil
    if type(inv) == "table" then
        if next(inv.bags or {}) ~= nil or next(inv.bank or {}) ~= nil or next(inv.mail or {}) ~= nil or next(inv.gear or {}) ~= nil
            or (tonumber(inv.mailGold) or 0) > 0 or (tonumber(inv.ahMailGold) or 0) > 0 or inv.mailPaginated == true then
            return true
        end
    end
    local oa = type(DB.ownedAuctions) == "table" and DB.ownedAuctions[charKey] or nil
    if type(oa) == "table" then
        if next(oa.active or {}) ~= nil or next(oa.soldPending or {}) ~= nil then
            return true
        end
    end
    if type(DB.wealth) == "table" and type(DB.wealth[charKey]) == "table" then return true end
    local hc = type(hostChars) == "table" and hostChars[charKey] or nil
    if type(hc) == "table" then
        if next(hc.bags or {}) ~= nil or next(hc.bank or {}) ~= nil or next(hc.mail or {}) ~= nil then
            return true
        end
    end
    return false
end

function Store.ListPendingCharMerges(hostChars, opts)
    opts = type(opts) == "table" and opts or {}
    local includeDismissed = opts.includeDismissed == true
    local h = H()
    if hostChars == nil and type(_G.MerchantMasterDB) == "table" then
        hostChars = _G.MerchantMasterDB.chars
    end
    local activeKey = h and h.app and h.app.charKey or nil
    local allKeys = collectAllCharKeys(hostChars, activeKey)
    local _, packedSingles = collectForeverBuckets(allKeys)
    for _, sk in ipairs(packedSingles) do allKeys[sk] = true end

    local twoWordByEconFirst = {}
    local allTwoWordByEcon = {}
    local singleKeys = {}
    local singleSeen = {}
    for cKey in pairs(allKeys) do
        local prefix, _, first, isTwoWord = splitForeverCharKey(cKey)
        if prefix and first then
            local eLow = keyEconLower(cKey)
            if isTwoWord then
                local bucket = eLow .. "|" .. first:lower()
                local list = ensure(twoWordByEconFirst, bucket)
                list[#list + 1] = cKey
                local eList = ensure(allTwoWordByEcon, eLow)
                eList[#eList + 1] = cKey
            elseif not singleSeen[cKey] then
                singleKeys[#singleKeys + 1] = cKey
                singleSeen[cKey] = true
            end
        end
    end
    for _, list in pairs(twoWordByEconFirst) do table.sort(list) end
    for _, list in pairs(allTwoWordByEcon) do table.sort(list) end
    table.sort(singleKeys)

    local regionalUniqueOn = false
    if type(_G.RegionalUniqueNamesEnabled) == "function" then
        local okR, valR = pcall(_G.RegionalUniqueNamesEnabled)
        if okR and not secret(valR) and valR == true then regionalUniqueOn = true end
    end

    local out = {}
    local rowCounts = nil
    for _, oldKey in ipairs(singleKeys) do
        local skip = (oldKey == "Normal-Horde-Forever-Player")
            or (activeKey ~= nil and oldKey == activeKey)
            or (not includeDismissed and Store.IsCharMergeDeclined(oldKey))
        if not skip then
            local prefix, name, _, _, realm = splitForeverCharKey(oldKey)
            local oldEcon = Store.DeriveEcon and Store.DeriveEcon(oldKey) or ""
            local eLow = tostring(oldEcon):lower()
            local oldHost = type(hostChars) == "table" and hostChars[oldKey] or nil
            local oldGuid = type(oldHost) == "table" and oldHost.guid or nil
            if (not realm or realm == "") and type(oldHost) == "table" and type(oldHost.realm) == "string" then
                realm = oldHost.realm
            end
            local bucket = prefix and name and (eLow .. "|" .. name:lower())
            local cands = bucket and twoWordByEconFirst[bucket] or {}
            local candKeys, candNames, candSet = {}, {}, {}
            for _, cKey in ipairs(cands) do
                local cHost = type(hostChars) == "table" and hostChars[cKey] or nil
                local cGuid = type(cHost) == "table" and cHost.guid or nil
                if not (oldGuid and cGuid and oldGuid ~= cGuid) then
                    local _, cName = splitForeverCharKey(cKey)
                    if (not cName or cName == "") and type(cHost) == "table" then cName = cHost.name end
                    candKeys[#candKeys + 1] = cKey
                    candNames[#candNames + 1] = cName or cKey
                    candSet[cKey] = true
                end
            end

            local hasForeverInEcon = regionalUniqueOn or (allTwoWordByEcon[eLow] ~= nil and #allTwoWordByEcon[eLow] > 0)
            if #candKeys >= 1 or hasForeverInEcon then
                local suggestedKey, suggestedName = nil, nil
                if #candKeys >= 1 then
                    local pickIdx = 1
                    if activeKey then
                        for idx, ck in ipairs(candKeys) do
                            if ck == activeKey then pickIdx = idx; break end
                        end
                    end
                    suggestedKey = candKeys[pickIdx]
                    suggestedName = candNames[pickIdx]
                end

                local allCharOptions = {}
                for idx, ck in ipairs(candKeys) do
                    allCharOptions[#allCharOptions + 1] = { key = ck, name = candNames[idx], isMatchingFirst = true }
                end
                for _, ck in ipairs(allTwoWordByEcon[eLow] or {}) do
                    if not candSet[ck] then
                        local cHost = type(hostChars) == "table" and hostChars[ck] or nil
                        local cGuid = type(cHost) == "table" and cHost.guid or nil
                        if not (oldGuid and cGuid and oldGuid ~= cGuid) then
                            local _, cName = splitForeverCharKey(ck)
                            if (not cName or cName == "") and type(cHost) == "table" then cName = cHost.name end
                            allCharOptions[#allCharOptions + 1] = { key = ck, name = cName or ck, isMatchingFirst = false }
                        end
                    end
                end

                rowCounts = rowCounts or getCharLedgerRowCounts()
                out[#out + 1] = {
                    oldKey = oldKey,
                    shortName = name,
                    econ = oldEcon,
                    realm = realm or "",
                    suggestedKey = suggestedKey,
                    suggestedName = suggestedName,
                    candidates = candKeys,
                    candidateNames = candNames,
                    allCharOptions = allCharOptions,
                    rowCount = rowCounts[oldKey] or 0,
                    hasInventory = charHasStoredInventory(oldKey, hostChars),
                    isAmbiguous = (#candKeys > 1),
                    isOrphan = (#candKeys == 0),
                }
            end
        end
    end
    return out
end
Store.ListLegacyMergeCandidates = Store.ListPendingCharMerges

function Store.ListAmbiguousCharKeys(hostChars)
    local pending = Store.ListPendingCharMerges(hostChars, { includeDismissed = true })
    local out = {}
    for _, entry in ipairs(pending) do
        if entry.candidates and #entry.candidates >= 1 then
            out[#out + 1] = {
                oldKey = entry.oldKey,
                shortName = entry.shortName,
                candidates = entry.candidates,
                candidateNames = entry.candidateNames,
            }
        end
    end
    return out
end

function Store.MergeCharKey(oldRef, newRef, hostChars, opts)
    if not writable() then return false, "Analytics store is read-only" end
    opts = type(opts) == "table" and opts or {}
    if secret(oldRef) or secret(newRef) or type(oldRef) ~= "string" or type(newRef) ~= "string" then
        return false, "Both old and new character names are required"
    end
    oldRef = oldRef:match("^%s*(.-)%s*$") or ""
    newRef = newRef:match("^%s*(.-)%s*$") or ""
    if oldRef == "" or newRef == "" then
        return false, "Both old and new character names are required"
    end

    local h = H()
    if hostChars == nil and type(_G.MerchantMasterDB) == "table" then
        hostChars = _G.MerchantMasterDB.chars
    end
    local curChar, curEcon = Store.CurrentCharAndEcon()
    local activeKey = (h and h.app and h.app.charKey) or curChar
    local activeEcon = curEcon or (activeKey and Store.DeriveEcon and Store.DeriveEcon(activeKey)) or nil

    local allKeys = collectAllCharKeys(hostChars, activeKey)
    local _, singleKeys = collectForeverBuckets(allKeys)
    for _, sk in ipairs(singleKeys) do allKeys[sk] = true end
    if not allKeys[oldRef] and packedDaysHaveChar(oldRef) then
        allKeys[oldRef] = true
    end

    local function keyEcon(k)
        if type(hostChars) == "table" and type(hostChars[k]) == "table" and type(hostChars[k].economy) == "string" and hostChars[k].economy ~= "" then
            return hostChars[k].economy
        end
        return Store.DeriveEcon and Store.DeriveEcon(k) or nil
    end

    local function resolveRef(ref, role, preferEcon)
        if allKeys[ref] then return ref end
        local refLow = ref:lower()
        local ciExact = {}
        for k in pairs(allKeys) do
            if k:lower() == refLow then ciExact[#ciExact + 1] = k end
        end
        if #ciExact == 1 then return ciExact[1] end
        if #ciExact > 1 then
            if preferEcon then
                local econHits = {}
                for _, k in ipairs(ciExact) do
                    if keyEcon(k) == preferEcon then econHits[#econHits + 1] = k end
                end
                if #econHits == 1 then return econHits[1] end
            end
            table.sort(ciExact)
            return nil, string.format("Ambiguous %s character '%s': matches %s (use full key)", role, ref, table.concat(ciExact, ", "))
        end

        local splitMatches, matches = {}, {}
        for k in pairs(allKeys) do
            local _, splitName = splitForeverCharKey(k)
            local hRec = type(hostChars) == "table" and hostChars[k] or nil
            local hostName = type(hRec) == "table" and type(hRec.name) == "string" and hRec.name ~= "" and hRec.name or nil
            local hitSplit = (splitName and splitName:lower() == refLow)
            local hitHost = (hostName and hostName:lower() == refLow)
            if hitSplit then splitMatches[#splitMatches + 1] = k end
            if hitSplit or hitHost then
                matches[#matches + 1] = k
            end
        end
        if #splitMatches == 1 then
            return splitMatches[1]
        end
        if #splitMatches > 1 then
            matches = splitMatches
        end
        if #matches == 0 then
            return nil, string.format("Character '%s' not found (%s)", ref, role)
        end
        if #matches == 1 then
            return matches[1]
        end
        if preferEcon then
            local econHits = {}
            for _, k in ipairs(matches) do
                if keyEcon(k) == preferEcon then econHits[#econHits + 1] = k end
            end
            if #econHits == 1 then return econHits[1] end
        end
        table.sort(matches)
        return nil, string.format("Ambiguous %s character '%s': matches %s (use full key)", role, ref, table.concat(matches, ", "))
    end

    local newKey, newErr = resolveRef(newRef, "target", activeEcon)
    local oldPreferEcon = (newKey and keyEcon(newKey)) or activeEcon
    local oldKey, oldErr = resolveRef(oldRef, "source", oldPreferEcon)
    if not newKey and oldKey then
        newKey, newErr = resolveRef(newRef, "target", keyEcon(oldKey) or activeEcon)
    end
    if not oldKey then return false, oldErr end

    local createdNew = false
    if not newKey and opts.allowNewTarget == true then
        local cleaned = (newRef:match("^%s*(.-)%s*$") or ""):gsub("%s+", " ")
        if cleaned == "" or #cleaned > 48 or cleaned:find("[%z\1-\31|:,;]") then
            return false, "Invalid custom character name (max 48 chars, no control or separator characters)"
        end
        local oldEconForNew = keyEcon(oldKey) or activeEcon or "Normal-Horde"
        local _, _, _, _, oldRealm = splitForeverCharKey(oldKey)
        local activeRealm = nil
        if activeKey then
            local _, _, _, _, ar = splitForeverCharKey(activeKey)
            if type(ar) == "string" and ar ~= "" then activeRealm = ar end
        end
        -- Strip trailing -<realm> if user entered "First Last-Forever" or "First Last-<activeRealm>"
        -- Supports hyphenated surnames (e.g. "Mira Stone-Hammer-Forever") and hyphenated/spaced realms (e.g. "Azjol-Nerub", "Area 52").
        local lowCleanForStrip = cleaned:lower()
        local stripRealms = { "forever" }
        if activeRealm and activeRealm ~= "" then stripRealms[#stripRealms + 1] = activeRealm:lower() end
        if type(oldRealm) == "string" and oldRealm ~= "" then stripRealms[#stripRealms + 1] = oldRealm:lower() end
        for _, rLow in ipairs(stripRealms) do
            local suf = "-" .. rLow
            if #lowCleanForStrip > #suf and lowCleanForStrip:sub(-#suf) == suf then
                local candidateBase = cleaned:sub(1, #cleaned - #suf)
                if candidateBase:match("^[^%s%-]+%s+[^%s]+$") then
                    cleaned = candidateBase
                    break
                end
            end
        end
        local lowCleaned = cleaned:lower()
        if lowCleaned == "all" or lowCleaned == "player" or lowCleaned == "fallback player" or cleaned:match("^%d%d%d%d%-%d%d%-%d%d$") then
            return false, "Reserved name cannot be used as target character"
        end
        local w1, w2 = cleaned:match("^([^%s%-]+)%s+([^%s]+)$")
        if not w1 or not w2 then
            return false, 'Target name must be a full two-word name ("First Last")'
        end
        local function capWord(w)
            if w == w:lower() and w:match("^[a-z]") then
                return w:sub(1, 1):upper() .. w:sub(2)
            end
            return w
        end
        local canonFirst = capWord(w1)
        local canonLast = capWord(w2)
        local canonName = canonFirst .. " " .. canonLast

        -- Re-check resolveRef with normalized name in case case/realm stripping now matches an existing key
        local existingHit = resolveRef(canonName, "target", oldEconForNew)
        if existingHit then
            newKey = existingHit
        else
            local canonRealm = nil
            if activeKey and keyEcon(activeKey) and keyEcon(activeKey):lower() == oldEconForNew:lower() and activeRealm and activeRealm ~= "" then
                canonRealm = activeRealm
            end
            if not canonRealm and type(hostChars) == "table" then
                local sortedH = {}
                for hk in pairs(hostChars) do sortedH[#sortedH + 1] = hk end
                table.sort(sortedH)
                for _, hk in ipairs(sortedH) do
                    local _, _, _, isTwo, hr = splitForeverCharKey(hk)
                    if isTwo and keyEcon(hk) and keyEcon(hk):lower() == oldEconForNew:lower() and type(hr) == "string" and hr ~= "" then
                        canonRealm = hr
                        break
                    end
                end
            end
            if not canonRealm and type(oldRealm) == "string" and oldRealm ~= "" then
                canonRealm = oldRealm
            end
            if not canonRealm or canonRealm == "" then
                canonRealm = "Forever"
            end
            newKey = oldEconForNew .. "-" .. canonRealm .. "-" .. canonName
            createdNew = true
            if type(hostChars) == "table" and hostChars[newKey] == nil then
                local oldHostRec = hostChars[oldKey]
                local oldInvRec = type(DB.inventory) == "table" and DB.inventory[oldKey] or nil
                local oldFaction = (type(oldHostRec) == "table" and oldHostRec.faction)
                    or (type(oldInvRec) == "table" and oldInvRec.faction)
                    or oldEconForNew:match("^[^%-]+%-([^%-]+)$")
                hostChars[newKey] = {
                    name = canonName,
                    firstName = canonFirst,
                    realm = canonRealm,
                    faction = oldFaction,
                    economy = oldEconForNew,
                    bags = {},
                    boundBags = {},
                }
            end
        end
    end

    if not newKey then return false, newErr end
    if oldKey == newKey then
        return false, string.format("Source and target character are the same ('%s')", oldKey)
    end
    local oldEcon = keyEcon(oldKey)
    local newEcon = keyEcon(newKey)
    if oldEcon and newEcon and oldEcon:lower() ~= newEcon:lower() then
        return false, string.format("Cannot merge across different economies ('%s' in %s vs '%s' in %s)", oldKey, oldEcon, newKey, newEcon)
    end
    if activeKey and oldKey == activeKey then
        return false, string.format("Cannot merge active character '%s' as source (swap arguments to merge into it)", oldKey)
    end
    local oldHost = type(hostChars) == "table" and hostChars[oldKey] or nil
    local newHost = type(hostChars) == "table" and hostChars[newKey] or nil
    local oldGuid = type(oldHost) == "table" and oldHost.guid or nil
    local newGuid = type(newHost) == "table" and newHost.guid or nil
    if oldGuid and newGuid and oldGuid ~= newGuid then
        return false, string.format("Cannot merge distinct characters with different GUIDs ('%s' vs '%s')", oldKey, newKey)
    end

    applyCharKeyMigration({ [oldKey] = newKey }, { oldKey }, hostChars, { clearWealthBackfill = true, mergeLots = true })
    clearUnpackedCache()
    lastSurnameMigrationKey = nil
    charRowCountCache = nil
    if ns.Inventory then
        ns.Inventory._canonCache = nil
        ns.Inventory.version = (ns.Inventory.version or 1) + 1
    end
    if ns.Model and ns.Model.Invalidate then ns.Model.Invalidate() end
    Store.ahLedgerVersion = (Store.ahLedgerVersion or 1) + 1
    changed(nil, "accounting", true)
    return true, { oldKey = oldKey, newKey = newKey, createdNew = createdNew }
end
