local addonName, host = ...
host.Analytics = host.Analytics or {}
local ns = host.Analytics
local Transfer = {}
ns.Transfer = Transfer

local function db()
    local store = ns.Store
    if not store then return nil end
    if not store.db and store.Init then store.Init() end
    return store.db
end

local function checksum(value)
    local n = 0
    for i = 1, #value do n = (n * 33 + value:byte(i)) % 4294967296 end
    return string.format("%08x", n)
end

local function secret(value)
    for _, name in ipairs({ "issecretvalue", "issecrettable" }) do
        local checker = _G[name]
        if type(checker) == "function" then
            local ok, result = pcall(checker, value)
            if not ok or result then return true end
        end
    end
    return false
end

local function safeText(value, fallback)
    if secret(value) then return fallback end
    if type(value) == "string" and #value <= 256 then return value end
    return fallback
end

local function field(value)
    value = tostring(value or "")
    return tostring(#value) .. ":" .. value
end

local function clone(value, seen)
    if type(value) ~= "table" then return value end
    seen = seen or {}
    if seen[value] then return seen[value] end
    local out = {}
    seen[value] = out
    for key, child in pairs(value) do out[clone(key, seen)] = clone(child, seen) end
    return out
end

local function readField(payload, pos, maxLength)
    local colon = payload:find(":", pos, true)
    if not colon then return nil end
    local raw = payload:sub(pos, colon - 1)
    if raw == "" or not raw:match("^%d+$") or #raw > 10 then return nil end
    local size = tonumber(raw)
    if not size or size > maxLength then return nil end
    local first, last = colon + 1, colon + size
    if last > #payload then return nil end
    return payload:sub(first, last), last + 1
end

local function accountID(database)
    local stats = type(database.stats) == "table" and database.stats or {}
    database.stats = stats
    if type(stats.originID) == "string" and stats.originID ~= "" then return stats.originID end
    local now = 0
    if type(_G.time) == "function" then
        local ok, value = pcall(_G.time)
        if ok and not secret(value) and type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge then now = value end
    elseif os and type(os.time) == "function" then
        local ok, value = pcall(os.time)
        if ok and type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge then now = value end
    end
    local realm
    if type(_G.GetRealmName) == "function" then
        local ok, value = pcall(_G.GetRealmName)
        if ok then realm = safeText(value, nil) end
    end
    local seed = tostring(now) .. ":" .. tostring(realm or "realm")
    if type(_G.UnitGUID)=="function" then
        local ok,value=pcall(_G.UnitGUID,"player")
        if ok then local guid=safeText(value,nil); if guid then seed=seed..":"..guid end end
    end
    local randomFn=_G.random or (math and math.random)
    if randomFn then
        local ok, random = pcall(randomFn, 1, 2147483646)
        if ok and not secret(random) and type(random) == "number" and random == random and random ~= math.huge and random ~= -math.huge then seed = seed .. ":" .. tostring(random) end
    end
    seed=seed..":"..tostring(database)
    stats.originID = checksum(seed) .. checksum(seed:reverse())
    return stats.originID
end

function Transfer.ExportBundle(filters)
    local store, database = ns.Store, db()
    if not store or not database or store.readOnly then return nil, "store unavailable" end
    local rows
    if store.SelectRows then
        rows = store.SelectRows(filters or {})
    else
        rows = {}
        store.IterDays((filters and filters.from) or "0000-00-00", (filters and filters.to) or "9999-99-99", function(day, dayRows)
            for index, row in ipairs(dayRows or {}) do
                local ok = not filters or not filters.char or row.char == filters.char
                if ok and filters and filters.type then ok = row.type == filters.type end
                if ok then
                    local copy = {}
                    for key, value in pairs(row) do copy[key] = value end
                    rows[#rows + 1] = { row = copy, day = day, index = index }
                end
            end
        end)
        for i, item in ipairs(rows) do rows[i] = item.row end
    end
    if type(rows) ~= "table" then return nil, "row selection failed" end
    local ordered = {}
    for i, row in ipairs(rows) do ordered[i] = { row = row, index = i } end
    table.sort(ordered, function(a, b)
        local at, bt = tonumber(a.row.time) or 0, tonumber(b.row.time) or 0
        if at ~= bt then return at < bt end
        local ao = tonumber(type(a.row.extra) == "table" and a.row.extra.replayOrder or nil)
        local bo = tonumber(type(b.row.extra) == "table" and b.row.extra.replayOrder or nil)
        if ao and bo and ao ~= bo then return ao < bo end
        return a.index < b.index
    end)
    rows = {}
    for i, entry in ipairs(ordered) do rows[i] = entry.row end
    if type(store.PackRows) ~= "function" then return nil, "row packing unavailable" end
    local ok, packed = pcall(store.PackRows, rows)
    if not ok or type(packed) ~= "string" or packed:sub(1, 4) ~= "MM1:" then return nil, "row packing failed" end
    local origin = accountID(database)
    local origins = {}
    for i, row in ipairs(rows) do
        local ex = type(row.extra) == "table" and row.extra or nil
        local eid = row.eid or (ex and ex.eid) or (store.EventID and store.EventID(row)) or (tostring(store.DayKey(row.time)) .. ":" .. tostring(i))
        origins[i] = (ex and ex.originID) or (origin .. "/" .. tostring(row.char or "") .. "/" .. tostring(eid))
    end
    local parts = { field(origin), tostring(#rows), ":" }
    for _, id in ipairs(origins) do
        parts[#parts + 1] = field(id)
    end
    parts[#parts + 1] = field(packed)
    local body = table.concat(parts)
    return "MMX1:" .. checksum(body) .. ":" .. #body .. ":" .. body
end

local function finite(value)
    return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function sanitizeWowText(s, maxLen)
    local clean = tostring(s or ""):gsub("|", "||"):gsub("[%z\1-\31]", "")
    if maxLen and #clean > maxLen then
        return clean:sub(1, maxLen)
    end
    return clean
end

local function validatePacked(packed, expectedRows)
    local count, extras, pos = packed:match("^MM1:(%d+):(%d+):()")
    count, extras = tonumber(count), tonumber(extras)
    if not count or not extras or count ~= expectedRows or count > 100000 or extras > 64 or (count * (11 + extras)) > 2000000 then return false end
    local function scalar(keyOnly)
        local kind, value, nextPos = packed:match("^([snzft])([^:]*):()", pos)
        if not kind then return false end
        pos = nextPos
        if kind == "s" then
            if not value:match("^%d+$") or #value > 10 then return false end
            local size = tonumber(value)
            if not size or size > #packed or pos + size - 1 > #packed then return false end
            if keyOnly and size == 0 then return false end
            pos = pos + size
        elseif kind == "n" then
            local number = tonumber(value)
            if not finite(number) then return false end
        elseif keyOnly then
            return false
        elseif value ~= "" then
            return false
        end
        return true
    end
    for _ = 1, extras do if not scalar(true) then return false end end
    local columns = 11 + extras
    for column = 1, columns do
        local mode = packed:sub(pos, pos)
        if mode == "" then return false end
        pos = pos + 1
        if mode == "c" then
            if not scalar() then return false end
        elseif mode == "v" then
            for _ = 1, count do if not scalar() then return false end end
        elseif mode == "s" then
            for _ = 1, count do
                local size, start = packed:match("^(%d+):()", pos)
                if not size or #size > 10 then return false end
                size = tonumber(size)
                if not size or size > #packed or start + size - 1 > #packed then return false end
                pos = start + size
            end
        elseif mode == "n" then
            local finish = packed:find(":", pos, true)
            if not finish then return false end
            local values = packed:sub(pos, finish - 1)
            if values ~= "" and (values:sub(1, 1) == "," or values:find(",,", 1, true)) then return false end
            local seen = 0
            for token in values:gmatch("([^,]+),") do
                local number = tonumber(token)
                if not finite(number) then return false end
                seen = seen + 1
            end
            if seen ~= count or (count > 0 and values:sub(-1) ~= ",") then return false end
            pos = finish + 1
        else
            return false
        end
    end
    return pos == #packed + 1
end

local POSITIVE_QTY_IMPORT_TYPES = {
    AH_BUY = true, AH_SELL = true, AH_CANCEL = true, AH_EXPIRE = true,
    VENDOR_BUY = true, VENDOR_SELL = true, VENDOR_BUYBACK = true,
    COD_BUY = true, COD_SELL = true, TRADE_BUY = true, TRADE_SELL = true,
    DESTROY = true, DISENCHANT_BROKEN = true, DISENCHANT_RECEIVE = true,
    MAIL_ITEM = true, LOOT = true, GATHER = true,
}

local SELL_IMPORT_TYPES = {
    AH_SELL = true, VENDOR_SELL = true, COD_SELL = true, TRADE_SELL = true,
}

local ROLLBACK_DB_KEYS = {
    "days", "stats", "roll", "dayStats", "basis", "deOriginPool",
    "lots", "ret", "pouches", "itemStats",
}

function Transfer.Import(payload)
    local store, database = ns.Store, db()
    if not store or not database then return { ok = false, err = "store unavailable" } end
    if store.readOnly then return { ok = false, err = "store is read-only" } end
    if (_G.issecretvalue and _G.issecretvalue(payload)) or type(payload) ~= "string" or #payload > 16777216 then return { ok = false, err = "invalid payload" } end
    local digest, length, start = payload:match("^MMX1:([%da-fA-F]+):(%d+):()")
    length = tonumber(length)
    if not digest or #digest ~= 8 or not length or length > 16777180 or start + length - 1 ~= #payload then
        return { ok = false, err = "malformed or truncated payload" }
    end
    local body = payload:sub(start)
    if checksum(body) ~= digest:lower() then return { ok = false, err = "checksum mismatch" } end
    local pos = 1
    local origin; origin, pos = readField(body, pos, 256)
    local countEnd = body:find(":", pos, true)
    if not origin or not countEnd then return { ok = false, err = "invalid bundle header" } end
    local rawCount = body:sub(pos, countEnd - 1)
    local count = tonumber(rawCount)
    if rawCount == "" or not rawCount:match("^%d+$") or not count or count > 100000 then
        return { ok = false, err = "invalid row count" }
    end
    pos = countEnd + 1
    local origins = {}
    for i = 1, count do
        local rawOrigin
        rawOrigin, pos = readField(body, pos, 1024)
        if not rawOrigin or rawOrigin == "" then return { ok = false, err = "invalid event identity" } end
        local cleanOrigin = sanitizeWowText(rawOrigin, 1024)
        if cleanOrigin == "" then return { ok = false, err = "invalid event identity" } end
        origins[i] = cleanOrigin
    end
    local packed; packed, pos = readField(body, pos, 16777216)
    if not packed or pos ~= #body + 1 or packed:sub(1, 4) ~= "MM1:" then return { ok = false, err = "invalid row data" } end
    if not validatePacked(packed, count) then return { ok = false, err = "invalid packed structure" } end
    local ok, rows = pcall(store.UnpackDayString, packed)
    if not ok or type(rows) ~= "table" or #rows ~= count then return { ok = false, err = "invalid packed rows" } end
    for i, row in ipairs(rows) do
        if type(row) ~= "table" or type(row.type) ~= "string" or not store.TYPES[row.type]
            or type(row.char) ~= "string" or row.char == "" or type(row.econ) ~= "string"
            or not finite(row.time) or row.time < 0 or row.time > 4102444800
            or not finite(row.total) or not finite(row.itemID) or row.itemID < 0 or row.itemID ~= math.floor(row.itemID)
            or not finite(row.qty) or row.qty < 0 or row.qty ~= math.floor(row.qty)
            or (POSITIVE_QTY_IMPORT_TYPES[row.type] and row.qty <= 0)
            or (row.type == "CRAFT" and row.qty <= 0 and row.itemID > 0 and not (type(row.extra) == "table" and row.extra.serviceSpell ~= nil))
            or not finite(row.unit) or (row.cogs ~= nil and not finite(row.cogs)) then
            return { ok = false, err = "invalid event row" }
        end
        row.char = sanitizeWowText(row.char, 128)
        row.econ = sanitizeWowText(row.econ, 64)
        if row.char == "" then return { ok = false, err = "invalid event row" } end
        if type(row.where) == "string" then row.where = sanitizeWowText(row.where, 256) end
        if type(row.ref) == "string" then row.ref = sanitizeWowText(row.ref, 256) end
        row.extra = type(row.extra) == "table" and row.extra or {}
        local function sanitizeDeOriginEntry(entry)
            if type(entry) ~= "table" then return false end
            for ek, ev in pairs(entry) do
                if type(ek) ~= "string" then return false end
                if ek == "srcName" then
                    if type(ev) ~= "string" then return false end
                    entry.srcName = sanitizeWowText(ev, 128)
                elseif ek == "srcItemID" or ek == "qty" or ek == "srcCost" or ek == "share" then
                    if not finite(ev) then return false end
                else
                    return false
                end
            end
            return true
        end
        for key, value in pairs(row.extra) do
            if type(key) ~= "string" and type(key) ~= "number" then
                return { ok = false, err = "unsupported event metadata" }
            end
            if key == "deOrigin" and type(value) == "table" then
                if not sanitizeDeOriginEntry(value) then
                    return { ok = false, err = "unsupported event metadata" }
                end
            elseif key == "deOrigins" and type(value) == "table" then
                local n = 0
                for idx, entry in pairs(value) do
                    if type(idx) ~= "number" or idx < 1 or idx ~= math.floor(idx) or idx > 32 or not sanitizeDeOriginEntry(entry) then
                        return { ok = false, err = "unsupported event metadata" }
                    end
                    n = n + 1
                end
                if n ~= #value then
                    return { ok = false, err = "unsupported event metadata" }
                end
            elseif (type(value) ~= "string" and type(value) ~= "number" and type(value) ~= "boolean")
                or (type(value) == "number" and not finite(value)) then
                return { ok = false, err = "unsupported event metadata" }
            elseif key == "deOriginPack" and type(value) == "string" then
                if not SELL_IMPORT_TYPES[row.type] then
                    row.extra.deOriginPack = nil
                else
                    local cleanPack = value:gsub("[%z\1-\31]", "")
                    if #cleanPack > 4096 then cleanPack = cleanPack:sub(1, 4096) end
                    row.extra.deOriginPack = cleanPack
                end
            elseif type(value) == "string" then
                row.extra[key] = sanitizeWowText(value, 512)
            end
        end
    end
    if type(database.stats) ~= "table" then database.stats = {} end
    local importedOrigins = database.stats.importedOrigins
    if type(importedOrigins) ~= "table" then importedOrigins = {} end
    local currentOrigins = {}
    local origin = database.stats.originID
    local originPrefix = type(origin) == "string" and origin ~= "" and (origin .. "/") or nil
    local iterOk = pcall(store.IterDays, "0000-00-00", "9999-99-99", function(day, dayRows)
        for index, row in ipairs(dayRows or {}) do
            if type(row) == "table" then
                local ex = type(row.extra) == "table" and row.extra or nil
                local eid = row.eid or (ex and ex.eid)
                    or (store.EventID and store.EventID(row, day, index)) or (tostring(day) .. ":" .. tostring(index))
                local id = (ex and ex.originID) or (originPrefix and (originPrefix .. tostring(row.char or "") .. "/" .. tostring(eid)))
                if id then currentOrigins[id] = true end
            end
        end
    end)
    if not iterOk then
        return { ok = false, err = "existing rows unavailable" }
    end
    local pending, skipped, pendingIDs = {}, 0, {}
    for i, row in ipairs(rows) do
        local id = origins[i]
        if importedOrigins[id] or currentOrigins[id] or pendingIDs[id] then skipped = skipped + 1
        else pendingIDs[id] = true; pending[#pending + 1] = { id = id, row = row, sequence = i } end
    end
    local prunedBefore = database.prunedBefore
    if prunedBefore then
        for _, entry in ipairs(pending) do
            if store.DayKey(entry.row.time) < prunedBefore then
                return { ok = false, err = "bundle contains transactions before pruned retention cutoff (" .. prunedBefore .. ")", imported = 0, skipped = skipped }
            end
        end
    end
    if #pending == 0 then
        return { ok = true, imported = 0, skipped = skipped }
    end
    local archiveDay = store.ARCHIVE_DAY or "1970-01-01"
    local archivedRollRef = database.archivedRoll
    local hadRollArchiveAlias = (type(database.roll) == "table" and database.roll[archiveDay] ~= nil and database.roll[archiveDay] == archivedRollRef)
    local hadItemMeta = (database.itemMeta ~= nil)
    local partialSnapshot = {}
    for _, key in ipairs(ROLLBACK_DB_KEYS) do
        if key == "roll" and type(database.roll) == "table" and hadRollArchiveAlias then
            local rollCopy = {}
            for dayKey, val in pairs(database.roll) do
                if dayKey ~= archiveDay then rollCopy[dayKey] = clone(val) end
            end
            partialSnapshot.roll = rollCopy
        elseif database[key] ~= nil then
            partialSnapshot[key] = clone(database[key])
        end
    end
    local versionSnapshot, accVerSnapshot, salesVerSnapshot, yieldVerSnapshot, yieldResetVerSnapshot, trackedVerSnapshot, appendFlagSnapshot, suppressNotifySnapshot =
        store.version, store.accountingVersion, store.ahSalesVersion, store.craftYieldVersion, store.craftYieldResetVersion, store._trackedAccountingVersion, store._appending, store._suppressNotify
    local craftYieldLogSnapshot = store.craftYieldLog
    database.stats.importedOrigins = importedOrigins
    table.sort(pending, function(a, b)
        if a.row.time ~= b.row.time then return a.row.time < b.row.time end
        return a.sequence < b.sequence
    end)
    local imported = 0
    local inserted = {}
    local function rollback(err)
        for _, key in ipairs(ROLLBACK_DB_KEYS) do
            database[key] = partialSnapshot[key]
        end
        if hadRollArchiveAlias and type(database.roll) == "table" then
            database.roll[archiveDay] = archivedRollRef
        end
        if hadItemMeta then
            database.itemMeta = database.itemStats
        end
        _G.MerchantMasterLedgerDB = database
        store.db = database
        store.version, store.accountingVersion, store.ahSalesVersion, store.craftYieldVersion, store.craftYieldResetVersion, store._trackedAccountingVersion, store._appending, store._suppressNotify =
            versionSnapshot, accVerSnapshot, salesVerSnapshot, yieldVerSnapshot, yieldResetVerSnapshot, trackedVerSnapshot, appendFlagSnapshot, suppressNotifySnapshot
        store.craftYieldLog = craftYieldLogSnapshot
        if type(store.ClearUnpackedCache) == "function" then
            store.ClearUnpackedCache()
        end
        return { ok = false, err = err, imported = 0, skipped = skipped }
    end
    store._suppressNotify = true
    for _, entry in ipairs(pending) do
        entry.row.extra.originID = entry.id
        entry.row.extra.imported = true
        entry.row.extra.eid = nil
        entry.row.extra.replayOrder = nil
        entry.row.extra.recomputeCost = true
        entry.row.skipRecon = true
        local callOk, appended = pcall(store.Append, entry.row)
        if not callOk or not appended then
            return rollback("append failed")
        end
        inserted[#inserted + 1] = entry.id
        imported = imported + 1
    end
    if imported > 0 then
        if type(store.Rebuild) ~= "function" then
            return rollback("chronological rebuild unavailable")
        end
        local callOk, rebuildResult = pcall(store.Rebuild)
        if not callOk or rebuildResult == false or (type(rebuildResult) == "table" and rebuildResult.ok == false) then
            return rollback("chronological rebuild failed")
        end
        for _, id in ipairs(inserted) do importedOrigins[id] = true end
    end
    store._suppressNotify = suppressNotifySnapshot
    if imported > 0 and not store._suppressNotify then
        if store.onChange then
            pcall(store.onChange)
        elseif ns.Inventory and type(ns.Inventory.NotifyOwnershipChange) == "function" then
            pcall(ns.Inventory.NotifyOwnershipChange, "ownership")
        elseif host then
            if host.StockBookModel and type(host.StockBookModel.Invalidate) == "function" then
                pcall(host.StockBookModel.Invalidate)
            end
            if host.StockPortfolioModel and type(host.StockPortfolioModel.Invalidate) == "function" then
                pcall(host.StockPortfolioModel.Invalidate)
            end
            if host.app and host.app._minimized and host.MinimizedBar and type(host.MinimizedBar.MarkDirty) == "function" then
                pcall(host.MinimizedBar.MarkDirty)
            end
        end
    end
    return { ok = true, imported = imported, skipped = skipped }
end

