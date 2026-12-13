-- Best-effort identities are separate from prices, which browse refresh replaces.
local ADDON, ns = ...
local SellerStats = {}
ns.SellerStats = SellerStats
-- Read-only missing-data result avoids per-recipe allocations during cold builds.
local UNAVAILABLE = {status="unavailable", display="n/a", scope="Item variants", reason="No readable item seller search is available."}
local MAX_SELLER_KEYS = 2500
local SELLER_KEY_RETENTION_SEC = 30 * 86400
local REAL_EPOCH_FLOOR = 1000000000
local compactedBanks = setmetatable({}, {__mode="k"})
local pendingTokenSeq = 0

local function readable(value)
    return not (issecretvalue and issecretvalue(value))
        and not (type(value) == "table" and issecrettable and issecrettable(value))
end
local function number(value, signed)
    return readable(value) and type(value) == "number" and value == value and value < math.huge
        and value > -math.huge and (signed or value >= 0) and value or nil
end
local function text(value)
    if not readable(value) or type(value) ~= "string" then return nil end
    return value:match("^%s*(.-)%s*$")
end

local function encodeVariantParts(l, s, p)
    l = l or 0
    s = s or 0
    p = p or 0
    if p ~= 0 then
        return string.format("%d:%d:%d", l, s, p)
    elseif s ~= 0 then
        return string.format("%d:%d", l, s)
    elseif l ~= 0 then
        return tostring(l)
    end
    return "0"
end

local function encodeVariantToken(key)
    return encodeVariantParts(key.itemLevel, key.itemSuffix, key.battlePetSpeciesID)
end

local function parseSignatureParts(signature)
    if type(signature) ~= "string" then return nil end
    local idS, lS, sS, pS = signature:match("^(%d+):(%-?%d+):(%-?%d+):(%-?%d+)$")
    if not idS then return nil end
    local id, l, s, p = tonumber(idS), tonumber(lS), tonumber(sS), tonumber(pS)
    if not id or not l or not s or not p then return nil end
    return id, l, s, p
end

local function parseVariantTokenParts(tok)
    if type(tok) ~= "string" or tok == "" then return nil, nil, nil end
    if tok == "0" then return 0, 0, 0 end
    local c1 = string.find(tok, ":", 1, true)
    local l, s, p
    if not c1 then
        l = tonumber(tok)
        if not l then return nil, nil, nil end
        s, p = 0, 0
    else
        l = tonumber(string.sub(tok, 1, c1 - 1))
        local c2 = string.find(tok, ":", c1 + 1, true)
        if not c2 then
            s = tonumber(string.sub(tok, c1 + 1))
            p = 0
        else
            s = tonumber(string.sub(tok, c1 + 1, c2 - 1))
            p = tonumber(string.sub(tok, c2 + 1))
        end
        if not l or not s or not p then return nil, nil, nil end
    end
    return l, s, p
end

local function decodeVariantSignature(itemID, tok)
    if type(tok) ~= "string" or tok == "" then return nil end
    if tok == "0" then
        return string.format("%d:0:0:0", itemID)
    end
    local l, s, p = parseVariantTokenParts(tok)
    if not l then return nil end
    return string.format("%d:%d:%d:%d", itemID, l, s, p)
end

local function decodeVariantToken(itemID, tok)
    local l, s, p = parseVariantTokenParts(tok)
    if not l then return nil, nil end
    local sig = string.format("%d:%d:%d:%d", itemID, l, s, p)
    return sig, {itemID=itemID, itemLevel=l, itemSuffix=s, battlePetSpeciesID=p}
end

local function packedHasToken(packed, tok)
    if type(packed) ~= "string" or packed == "" or type(tok) ~= "string" or tok == "" then return false end
    if packed == tok then return true end
    local tlen, plen = #tok, #packed
    if plen <= tlen then return false end
    local pos = 1
    while true do
        local s, e = string.find(packed, tok, pos, true)
        if not s then return false end
        if (s == 1 or string.byte(packed, s - 1) == 124)
            and (e == plen or string.byte(packed, e + 1) == 124) then
            return true
        end
        pos = s + 1
    end
end

local function compactCoverageEntry(raw)
    if type(raw) == "string" then
        return raw ~= "" and raw or nil
    end
    if type(raw) ~= "table" then return nil end
    local parts, seen = {}, {}
    for sig, val in pairs(raw) do
        local tok
        if type(val) == "table" then
            tok = encodeVariantToken(val)
        elseif val then
            local _, l, s, p = parseSignatureParts(sig)
            if l ~= nil then tok = encodeVariantParts(l, s, p) end
        end
        if tok and not seen[tok] then
            seen[tok] = true
            parts[#parts + 1] = tok
        end
    end
    if #parts == 0 then return nil end
    if #parts > 1 then table.sort(parts) end
    return table.concat(parts, "|")
end

local function coverageHas(raw, signature, key)
    if type(raw) == "string" then
        if raw == "" then return false end
        local tok
        if type(key) == "table" then
            tok = encodeVariantToken(key)
        else
            local _, l, s, p = parseSignatureParts(signature)
            if l ~= nil then tok = encodeVariantParts(l, s, p) end
        end
        return tok ~= nil and packedHasToken(raw, tok)
    elseif type(raw) == "table" then
        return raw[signature] ~= nil
    end
    return false
end

local function decodeCoverageSet(itemID, raw)
    if type(raw) == "string" then
        if raw == "" then return nil end
        local set = {}
        for tok in string.gmatch(raw, "([^|]+)") do
            local sig = decodeVariantSignature(itemID, tok)
            if sig then set[sig] = true end
        end
        return next(set) ~= nil and set or nil
    elseif type(raw) == "table" then
        return next(raw) ~= nil and raw or nil
    end
    return nil
end

local function nextPendingToken(saved, signature)
    local existing = saved and saved.pendingBrowse and saved.pendingBrowse[signature]
    if type(existing) == "number" and existing >= pendingTokenSeq then
        pendingTokenSeq = existing
    end
    pendingTokenSeq = pendingTokenSeq + 1
    return pendingTokenSeq
end

local COMMODITY_STUB_REASON = "Commodity seller identities are unavailable."

local function removeKeyFromItems(saved, sig, record)
    if type(saved.items) ~= "table" then return end
    local id = (type(record) == "table" and type(record.key) == "table" and record.key.itemID)
        or parseSignatureParts(sig)
    if id and type(saved.items[id]) == "table" then
        saved.items[id][sig] = nil
        if next(saved.items[id]) == nil then
            saved.items[id] = nil
        end
    end
end

local function pruneStaleKeys(saved)
    if type(saved) ~= "table" or type(saved.keys) ~= "table" then return 0 end
    local now = type(time) == "function" and time() or 0
    local useAge = type(now) == "number" and now > REAL_EPOCH_FLOOR
    local cutoff = useAge and (now - SELLER_KEY_RETENTION_SEC) or 0
    local liveCount, pruned = 0, 0
    for sig, record in pairs(saved.keys) do
        local at = type(record) == "table" and type(record.at) == "number" and record.at or 0
        if type(record) ~= "table" or (useAge and at > REAL_EPOCH_FLOOR and at < cutoff) then
            saved.keys[sig] = nil
            removeKeyFromItems(saved, sig, record)
            pruned = pruned + 1
        else
            liveCount = liveCount + 1
        end
    end
    if liveCount > MAX_SELLER_KEYS then
        local kept = {}
        for sig, record in pairs(saved.keys) do
            local at = type(record) == "table" and type(record.at) == "number" and record.at or 0
            kept[#kept + 1] = {sig=sig, at=at, rec=record}
        end
        table.sort(kept, function(a, b)
            if a.at ~= b.at then return a.at < b.at end
            return a.sig < b.sig
        end)
        local dropCount = #kept - MAX_SELLER_KEYS
        for i = 1, dropCount do
            local entry = kept[i]
            saved.keys[entry.sig] = nil
            removeKeyFromItems(saved, entry.sig, entry.rec)
            pruned = pruned + 1
        end
    end
    return pruned
end

local function compactBank(saved)
    if type(saved) ~= "table" then return 0 end
    local changed = 0
    if type(saved.coverage) == "table" then
        for itemID, raw in pairs(saved.coverage) do
            if type(raw) == "table" then
                saved.coverage[itemID] = compactCoverageEntry(raw)
                changed = changed + 1
            elseif raw == "" then
                saved.coverage[itemID] = nil
                changed = changed + 1
            end
        end
    end
    if type(saved.pendingBrowse) == "table" then
        local hasAny = false
        for sig, tok in pairs(saved.pendingBrowse) do
            hasAny = true
            if type(tok) ~= "number" then
                pendingTokenSeq = pendingTokenSeq + 1
                saved.pendingBrowse[sig] = pendingTokenSeq
                changed = changed + 1
            elseif tok > pendingTokenSeq then
                pendingTokenSeq = tok
            end
        end
        if not hasAny then
            saved.pendingBrowse = nil
            changed = changed + 1
        end
    end
    if type(saved.keys) == "table" then
        for sig, record in pairs(saved.keys) do
            if type(record) == "table" then
                if record.status == "unavailable" and record.reason == COMMODITY_STUB_REASON then
                    saved.keys[sig] = nil
                    removeKeyFromItems(saved, sig, record)
                    changed = changed + 1
                else
                    if record.count == 0 and type(record.names) == "table" and next(record.names) == nil then
                        record.names = nil
                        changed = changed + 1
                    end
                    if record.status == "complete" and record.reason ~= nil then
                        record.reason = nil
                        changed = changed + 1
                    end
                end
            end
        end
        changed = changed + pruneStaleKeys(saved)
    end
    compactedBanks[saved] = true
    return changed
end

local UNKNOWN_GLOBAL_LABELS = {"UNKNOWN", "UNKNOWNOBJECT", "RETRIEVING_DATA"}
local EMPTY_TABLE = {}

local function parseKeyParts(key)
    if not readable(key) or type(key) ~= "table" then return nil end
    local id = number(key.itemID)
    if not id or id == 0 or id ~= math.floor(id) then return nil end
    local l = key.itemLevel
    if readable(l) and l == nil then l = 0 end
    l = number(l)
    if not l or l ~= math.floor(l) then return nil end
    local s = key.itemSuffix
    if readable(s) and s == nil then s = 0 end
    s = number(s, true)
    if not s or s ~= math.floor(s) then return nil end
    local p = key.battlePetSpeciesID
    if readable(p) and p == nil then p = 0 end
    p = number(p)
    if not p or p ~= math.floor(p) then return nil end
    return id, l, s, p
end

function SellerStats.Key(key)
    local id, l, s, p = parseKeyParts(key)
    if not id then return nil end
    return string.format("%d:%d:%d:%d", id, l, s, p), {itemID=id, itemLevel=l, itemSuffix=s, battlePetSpeciesID=p}
end

local function bank(economy, create)
    economy = text(economy)
    if not economy or economy == "" or type(MerchantMasterDB) ~= "table" then return nil end
    if create then
        MerchantMasterDB.sellerStats = MerchantMasterDB.sellerStats or {}
        local s = MerchantMasterDB.sellerStats[economy]
        if type(s) ~= "table" then
            s = {keys={}, coverage={}, incompleteItems={}}
            MerchantMasterDB.sellerStats[economy] = s
        else
            if type(s.keys) ~= "table" then s.keys = {} end
            if type(s.coverage) ~= "table" then s.coverage = {} end
            if type(s.incompleteItems) ~= "table" then s.incompleteItems = {} end
        end
    end
    local saved = MerchantMasterDB.sellerStats and MerchantMasterDB.sellerStats[economy]
    if saved then
        if not compactedBanks[saved] then
            compactBank(saved)
        end
        if not saved.items then
            saved.items = {}
            for signature, record in pairs(saved.keys or {}) do
                local id = (type(record) == "table" and type(record.key) == "table" and record.key.itemID)
                    or parseSignatureParts(signature)
                if id then
                    saved.items[id] = saved.items[id] or {}
                    saved.items[id][signature] = true
                end
            end
        end
    end
    return saved
end

function SellerStats.Compact(economy)
    local saved = bank(economy)
    if not saved then return 0 end
    compactedBanks[saved] = nil
    local n = compactBank(saved)
    if not saved.items then
        saved.items = {}
        for signature, record in pairs(saved.keys or {}) do
            local id = (type(record) == "table" and type(record.key) == "table" and record.key.itemID)
                or parseSignatureParts(signature)
            if id then
                saved.items[id] = saved.items[id] or {}
                saved.items[id][signature] = true
            end
        end
    end
    return n
end

function SellerStats.CompactAll()
    if type(MerchantMasterDB) ~= "table" or type(MerchantMasterDB.sellerStats) ~= "table" then
        return 0
    end
    local total = 0
    for econ, saved in pairs(MerchantMasterDB.sellerStats) do
        if type(econ) == "string" and type(saved) == "table" then
            compactedBanks[saved] = nil
            total = total + compactBank(saved)
        end
    end
    return total
end

local function unknown(value)
    local lower = value:lower()
    if lower == "?" or lower == "unknown" or lower == "unknownobject" or lower == "retrieving data" then return true end
    for _, label in ipairs(UNKNOWN_GLOBAL_LABELS) do
        local unknown = text(_G[label])
        if unknown and lower == unknown:lower() then return true end
    end
end

local function identity(value)
    value = text(value)
    if not value or value == "" or unknown(value) then return nil end
    local lower = value:lower()
    if lower == "player" then
        local name, realm
        if ns.GetPlayerFullName then
            name = ns.GetPlayerFullName()
            if UnitFullName then
                local _, r = UnitFullName("player")
                realm = r
            end
        elseif UnitFullName then
            name, realm = UnitFullName("player")
        elseif UnitName then
            name, realm = UnitName("player")
        end
        name, realm = text(name), text(realm)
        if not name or name == "" then return nil end
        value = name .. (realm and realm ~= "" and ("-" .. realm) or "")
    end
    local name, realm = value:match("^([^%-]+)%-(.+)$")
    if not name then
        name = value
        realm = GetNormalizedRealmName and text(GetNormalizedRealmName()) or GetRealmName and text(GetRealmName())
    end
    name, realm = text(name), text(realm)
    if name then name = name:match("^%s*(.-)%s*$") end
    if not name or name == "" or unknown(name) or not realm or realm == "" then return nil end
    if name:find("[%p%d]") or name:find("%s%s") then return nil end
    local normRealm = realm:gsub("[%s%-']", ""):lower()
    if normRealm == "" then return nil end
    return name:lower() .. "-" .. normRealm
end

function SellerStats.Begin(key, economy)
    local signature, copy = SellerStats.Key(key)
    if not signature then return nil end
    return {signature=signature, key=copy, economy=economy, names={}, observed=false, complete=false}
end

function SellerStats.Observe(observation, rows, full, hasSupply)
    if not readable(observation) or type(observation) ~= "table" then return end
    observation.names, observation.observed = {}, true
    if readable(hasSupply) and hasSupply then observation.hasSupply = true end
    local exposed = readable(rows) and type(rows) == "table"
    if exposed then
        for _, row in ipairs(rows) do
            local owners = readable(row) and type(row) == "table" and row.owners
            local total = readable(row) and type(row) == "table" and number(row.totalNumberOfOwners)
            local bucket, count = {}, 0
            if readable(owners) and type(owners) == "table" then
                for _, owner in pairs(owners) do
                    local name = identity(owner)
                    if name then
                        if not bucket[name] then bucket[name], count = true, count + 1 end
                        observation.names[name] = true
                    else exposed = false end
                end
            else exposed = false end
            if not total or total < 1 or count ~= total then exposed = false end
            if readable(row) and type(row) == "table" then
                if not readable(row.containsOwnerItem) then exposed = false
                elseif row.containsOwnerItem then
                    local player = identity("player")
                    if not player or not bucket[player] then exposed = false end
                end
            end
        end
    end
    observation.complete = readable(full) and full == true and exposed
    local saved = observation.complete and bank(observation.economy)
    observation.browseDiscovery = saved and saved.pendingBrowse and saved.pendingBrowse[observation.signature]
    observation.reason = not exposed and "Some auction owner identities are hidden or truncated."
        or "Item search paging is incomplete."
end

local function mergeBrowseKey(coverage, signature, key)
    local itemID = key.itemID
    local cur = coverage[itemID]
    if type(cur) == "table" then
        cur = compactCoverageEntry(cur)
        coverage[itemID] = cur
    end
    local tok = encodeVariantToken(key)
    if type(cur) ~= "string" or cur == "" then
        coverage[itemID] = tok
        return true
    end
    if packedHasToken(cur, tok) then return false end
    coverage[itemID] = cur .. "|" .. tok
    return true
end

local function mergeBrowseKeys(coverage, keys)
    if not readable(keys) or type(keys) ~= "table" then return false end
    local changed = false
    local pendingByItem = nil
    for _, key in pairs(keys) do
        local signature, copy = SellerStats.Key(key)
        if signature then
            local itemID = copy.itemID
            local cur = coverage[itemID]
            if type(cur) == "table" then
                cur = compactCoverageEntry(cur)
                coverage[itemID] = cur
            end
            local tok = encodeVariantToken(copy)
            if not packedHasToken(cur, tok) then
                if not pendingByItem then pendingByItem = {} end
                local bucket = pendingByItem[itemID]
                if not bucket then
                    bucket = {list={}, seen={}}
                    pendingByItem[itemID] = bucket
                end
                if not bucket.seen[tok] then
                    bucket.seen[tok] = true
                    bucket.list[#bucket.list + 1] = tok
                    changed = true
                end
            end
        end
    end
    if pendingByItem then
        for itemID, bucket in pairs(pendingByItem) do
            local list = bucket.list
            if #list > 1 then table.sort(list) end
            local joined = table.concat(list, "|")
            local cur = coverage[itemID]
            if type(cur) == "string" and cur ~= "" then
                coverage[itemID] = cur .. "|" .. joined
            else
                coverage[itemID] = joined
            end
        end
    end
    return changed
end

local function notifySellersChanged()
    if ns.RecipeStats and type(ns.RecipeStats.Invalidate) == "function" then
        ns.RecipeStats.Invalidate("sellers")
    end
end

local function sellerNamesEqual(a, b, count)
    if count == 0 then
        return (a == nil or next(a) == nil) and (b == nil or next(b) == nil)
    end
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    local seen = 0
    for name in pairs(a) do
        if not b[name] then return false end
        seen = seen + 1
    end
    return seen == count
end

function SellerStats.Publish(observation, reason)
    if not readable(observation) or type(observation) ~= "table" or type(observation.key) ~= "table" then return end
    local saved = bank(observation.economy, true)
    if not saved then return end
    local names, count = nil, 0
    if type(observation.names) == "table" then
        for name in pairs(observation.names) do
            if not names then names = {} end
            names[name], count = true, count + 1
        end
    end
    local complete = observation.complete and not reason and observation.observed
    local changed = false
    if complete and saved.pendingBrowse and saved.pendingBrowse[observation.signature] == observation.browseDiscovery then
        saved.pendingBrowse[observation.signature] = nil
        if next(saved.pendingBrowse) == nil then saved.pendingBrowse = nil end
        changed = true
    end
    local id = observation.key.itemID
    local rawCov = saved.coverage[id]
    if observation.hasSupply and rawCov ~= nil and not coverageHas(rawCov, observation.signature, observation.key) then
        if mergeBrowseKey(saved.coverage, observation.signature, observation.key) then
            changed = true
        end
        if not saved.incompleteItems[id] then
            saved.incompleteItems[id] = true
            changed = true
        end
    end
    local status = complete and "complete" or count > 0 and "partial" or "unavailable"
    local newReason = (not complete) and (reason or observation.reason) or nil
    local prev = saved.keys[observation.signature]
    if type(prev) ~= "table"
        or prev.status ~= status
        or prev.count ~= count
        or prev.reason ~= newReason
        or not sellerNamesEqual(prev.names, names, count) then
        changed = true
    end
    saved.keys[observation.signature] = {
        key=observation.key,
        names=names,
        count=count,
        at=type(time) == "function" and time() or 0,
        status=status,
        reason=newReason,
        scope="Item variant",
    }
    if type(saved.items[id]) ~= "table" then saved.items[id] = {} end
    saved.items[id][observation.signature] = true
    if pruneStaleKeys(saved) > 0 then
        changed = true
    end
    if changed then notifySellersChanged() end
end

function SellerStats.Commodity(key, economy)
    local id, l, s, p = parseKeyParts(key)
    if not id then return end
    local saved = bank(economy)
    if not saved then return end
    local items = type(saved.items) == "table" and saved.items[id] or nil
    local hasItems = type(items) == "table" and next(items) ~= nil
    local hasCov = type(saved.coverage) == "table" and saved.coverage[id] ~= nil
    local hasIncomp = type(saved.incompleteItems) == "table" and saved.incompleteItems[id] ~= nil
    local pb = type(saved.pendingBrowse) == "table" and saved.pendingBrowse or nil
    if not hasItems and items == nil and not hasCov and not hasIncomp and not pb then
        return
    end
    local changed = false
    if hasItems then
        for sig in pairs(items) do
            if type(saved.keys) == "table" and saved.keys[sig] ~= nil then
                saved.keys[sig] = nil
                changed = true
            end
            if pb and pb[sig] ~= nil then
                pb[sig] = nil
                changed = true
            end
        end
        saved.items[id] = nil
        changed = true
    elseif items ~= nil then
        saved.items[id] = nil
        changed = true
    end
    if pb ~= nil or (not hasItems and type(saved.keys) == "table" and items ~= nil) then
        local sig = string.format("%d:%d:%d:%d", id, l, s, p)
        if type(saved.keys) == "table" and saved.keys[sig] ~= nil then
            saved.keys[sig] = nil
            changed = true
        end
        if pb and pb[sig] ~= nil then
            pb[sig] = nil
            changed = true
        end
    end
    if pb and next(pb) == nil then
        saved.pendingBrowse = nil
    end
    if hasCov then
        saved.coverage[id] = nil
        changed = true
    end
    if hasIncomp then
        saved.incompleteItems[id] = nil
        changed = true
    end
    if changed then notifySellersChanged() end
end

local function markBrowsePending(saved, signature, activeVariant)
    local pending = saved.pendingBrowse and saved.pendingBrowse[signature]
    local record = saved.keys[signature]
    if activeVariant or pending or (record and record.status == "complete" and record.count == 0) then
        saved.pendingBrowse = saved.pendingBrowse or {}
        -- Give each discovery its own monotonic token so an older observation cannot clear it.
        saved.pendingBrowse[signature] = nextPendingToken(saved, signature)
        return true, not pending
    end
    return false, false
end

function SellerStats.MergeBrowseKeys(economy, keys, stockedKeys)
    local saved = bank(economy, true)
    if not saved then return end
    local changed = mergeBrowseKeys(saved.coverage, keys)
    for signature, activeVariant in pairs(stockedKeys or EMPTY_TABLE) do
        local _, isNew = markBrowsePending(saved, signature, activeVariant)
        if isNew then changed = true end
    end
    if changed then notifySellersChanged() end
end

function SellerStats.NoteBrowseSupply(economy, stockedKeys, scanKeys)
    local saved = bank(economy)
    if not saved or not readable(stockedKeys) or type(stockedKeys) ~= "table" then return end
    local changed = false
    for signature, key in pairs(stockedKeys) do
        local pending, isNew = markBrowsePending(saved, signature)
        if pending then
            if type(scanKeys) == "table" then scanKeys[signature] = key end
            if mergeBrowseKey(saved.coverage, signature, key) or isNew then changed = true end
        end
    end
    if changed then notifySellersChanged() end
end

local function coverageTablesEqual(a, b)
    if a == b then return true end
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    local countA = 0
    for k, v in pairs(a) do
        if b[k] ~= v then return false end
        countA = countA + 1
    end
    local countB = 0
    for _ in pairs(b) do countB = countB + 1 end
    return countA == countB
end

-- Only a full browse can replace the economy's set of known variants.
function SellerStats.RecordBrowse(economy, keys, complete, incompleteItems)
    local saved = bank(economy, true)
    if not saved then return end
    local isComplete = (complete == true)
    local prevComplete = (saved.coverageComplete == true)
    local prevCoverage = saved.coverage
    local changed = (prevComplete ~= isComplete)
    local coverage = isComplete and {} or (saved.coverage or {})
    local merged = mergeBrowseKeys(coverage, keys)
    if isComplete then
        if not changed and not coverageTablesEqual(prevCoverage, coverage) then
            changed = true
        end
    elseif merged then
        changed = true
    end
    saved.coverage = coverage
    saved.coverageComplete = isComplete
    if saved.coverageComplete then
        if type(saved.incompleteItems) == "table" and next(saved.incompleteItems) ~= nil then
            changed = true
        end
        saved.incompleteItems = {}
        if type(saved.pendingBrowse) == "table" then
            for sig in pairs(saved.pendingBrowse) do
                local id = parseSignatureParts(sig)
                local inCov = id and coverageHas(coverage[id], sig)
                if not inCov and not saved.keys[sig] then
                    saved.pendingBrowse[sig] = nil
                    changed = true
                end
            end
            if next(saved.pendingBrowse) == nil then saved.pendingBrowse = nil end
        end
        if pruneStaleKeys(saved) > 0 then
            changed = true
        end
    elseif incompleteItems then
        for itemID in pairs(incompleteItems) do
            if not saved.incompleteItems[itemID] then
                saved.incompleteItems[itemID] = true
                changed = true
            end
        end
    end
    if changed then notifySellersChanged() end
end

function SellerStats.NoteIncompleteCoverage(itemID, economy)
    local saved = bank(economy, true)
    if not saved or saved.incompleteItems[itemID] then return end
    saved.incompleteItems[itemID] = true
    notifySellersChanged()
end

function SellerStats.HasIncompleteCoverage(itemID, economy)
    local saved = bank(economy)
    return saved ~= nil and saved.incompleteItems ~= nil and saved.incompleteItems[itemID] == true
end

function SellerStats.GetKeys(itemID, economy)
    local saved, result = bank(economy), {}
    local rawCov = saved and saved.coverage and saved.coverage[itemID]
    if type(rawCov) == "string" and rawCov ~= "" then
        for tok in string.gmatch(rawCov, "([^|]+)") do
            local sig, key = decodeVariantToken(itemID, tok)
            if sig then
                result[#result + 1] = {signature=sig, key=key}
            end
        end
    elseif type(rawCov) == "table" then
        for signature, key in pairs(rawCov) do
            if type(key) == "table" then
                result[#result + 1] = {signature=signature, key=key}
            elseif key then
                local id, l, s, p = parseSignatureParts(signature)
                if id then
                    result[#result + 1] = {signature=signature, key={itemID=id, itemLevel=l, itemSuffix=s, battlePetSpeciesID=p}}
                end
            end
        end
    end
    table.sort(result, function(a,b) return a.signature < b.signature end)
    local keys = {}
    for _, entry in ipairs(result) do keys[#keys + 1] = entry.key end
    return keys
end

function SellerStats.Get(itemID, economy)
    itemID = number(itemID)
    if not itemID or itemID == 0 then return UNAVAILABLE end
    local saved = bank(economy)
    local records = saved and type(saved.items) == "table" and saved.items[itemID]
    if type(records) ~= "table" or type(saved.keys) ~= "table" then return UNAVAILABLE end
    local rawCov = saved.coverage and saved.coverage[itemID]
    -- Zero-intermediate-alloc fast path for single-variant items (e.g. base token "0").
    if type(rawCov) == "string" and rawCov ~= "" and not string.find(rawCov, "|", 1, true) then
        local singleSig = decodeVariantSignature(itemID, rawCov)
        if singleSig then
            local complete = saved.coverageComplete
                and not (saved.incompleteItems and saved.incompleteItems[itemID]) or false
            local reason = (not complete) and "Full item-variant coverage is unavailable." or nil
            local record = records[singleSig] and saved.keys[singleSig] or nil
            local recItemID = type(record) == "table"
                and ((type(record.key) == "table" and record.key.itemID) or parseSignatureParts(singleSig))
            local found, count, at = false, 0, nil
            if type(record) == "table" and recItemID == itemID then
                found = true
                at = number(record.at)
                if record.status ~= "complete" then complete, reason = false, record.reason end
                if type(record.names) == "table" then
                    for _ in pairs(record.names) do count = count + 1 end
                end
            end
            local pending
            if saved.pendingBrowse and saved.pendingBrowse[singleSig] then
                complete, pending = false, true
            elseif not saved.keys[singleSig] then
                complete, reason = false, "Some item variants have not been searched."
            end
            if pending then reason = "Some live item variants are awaiting a fresh seller search." end
            if not found or (count == 0 and not complete and not pending) then
                if at == nil and (reason == nil or reason == UNAVAILABLE.reason) then
                    return UNAVAILABLE
                end
                return {status="unavailable", display="n/a", scope="Item variants", at=at, reason=reason or UNAVAILABLE.reason}
            end
            return {count=count, status=complete and "complete" or "partial", at=at, scope="Item variants",
                display=tostring(count) .. (complete and "" or "+"), reason=not complete and reason or nil}
        end
    end
    local coverage = decodeCoverageSet(itemID, rawCov)
    local names, count, at, found = nil, 0, nil, false
    local complete = saved.coverageComplete and coverage and next(coverage) ~= nil
        and not (saved.incompleteItems and saved.incompleteItems[itemID]) or false
    local reason = (not complete) and "Full item-variant coverage is unavailable." or nil
    local singleRecSig = (not coverage) and next(records) or nil
    local isSingleRecOnly = singleRecSig ~= nil and next(records, singleRecSig) == nil
    for signature in pairs(records) do
        local record = saved.keys[signature]
        local recItemID = type(record) == "table" and ((type(record.key) == "table" and record.key.itemID) or parseSignatureParts(signature))
        if type(record) == "table" and recItemID == itemID and (not coverage or coverage[signature]) then
            found = true
            local recAt = number(record.at)
            if recAt then
                at = at and math.min(at, recAt) or recAt
            end
            if record.status ~= "complete" then complete, reason = false, record.reason end
            if type(record.names) == "table" then
                if isSingleRecOnly then
                    for _ in pairs(record.names) do count = count + 1 end
                else
                    if not names then names = {} end
                    for name in pairs(record.names) do
                        if not names[name] then names[name], count = true, count + 1 end
                    end
                end
            end
        end
    end
    local pending
    for signature in pairs(coverage or EMPTY_TABLE) do
        if saved.pendingBrowse and saved.pendingBrowse[signature] then
            complete, pending = false, true
        elseif not saved.keys[signature] then
            complete, reason = false, "Some item variants have not been searched."
        end
    end
    if pending then reason = "Some live item variants are awaiting a fresh seller search." end
    if not found or (count == 0 and not complete and not pending) then
        if at == nil and (reason == nil or reason == UNAVAILABLE.reason) then
            return UNAVAILABLE
        end
        return {status="unavailable", display="n/a", scope="Item variants", at=at, reason=reason or UNAVAILABLE.reason}
    end
    return {count=count, status=complete and "complete" or "partial", at=at, scope="Item variants",
        display=tostring(count) .. (complete and "" or "+"), reason=not complete and reason or nil}
end
