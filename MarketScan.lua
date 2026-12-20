-- Market browse, bag pricing and order-book scanning share one event owner.
local ADDON, ns = ...
local MarketScan = {}
ns.MarketScan = MarketScan

local function readable(value)
	return not (issecretvalue and issecretvalue(value))
		and not (type(value) == "table" and issecrettable and issecrettable(value))
end
local function safeNumber(value, signed)
	return readable(value) and type(value) == "number" and value == value and value < math.huge
		and value > -math.huge and (signed or value >= 0) and value or nil
end
local function tableValue(value)
	if readable(value) and type(value) == "table" then return value end
end

-- Shared Auction House Channel Lease (MarketScan, CartBuyer, SniperEngine)
do
	local activeOwner = nil
	local activeKind = nil
	local preemptBrowseFn = nil

	local AHChannel = {}

	function AHChannel._SetBrowsePreemptor(fn)
		preemptBrowseFn = (type(fn) == "function") and fn or nil
	end

	function AHChannel.GetOwner()
		return activeOwner
	end

	function AHChannel.GetKind()
		return activeKind
	end

	function AHChannel.IsBusy(exceptOwner)
		if activeOwner == nil then return false end
		if exceptOwner ~= nil and activeOwner == exceptOwner then return false end
		return true
	end

	function AHChannel.TryAcquire(owner, kindOrOpts)
		if not readable(owner) or type(owner) ~= "string" or owner == "" then
			return false, "invalid_owner"
		end
		local kind = nil
		local preemptScan = false
		if type(kindOrOpts) == "table" then
			if readable(kindOrOpts.kind) and type(kindOrOpts.kind) == "string" then
				kind = kindOrOpts.kind
			end
			preemptScan = (kindOrOpts.preemptScan == true)
		elseif readable(kindOrOpts) and type(kindOrOpts) == "string" then
			kind = kindOrOpts
		end

		if activeOwner ~= nil and activeOwner ~= owner then
			if activeOwner == "market_scan" and preemptScan then
				activeOwner = nil
				activeKind = nil
				if preemptBrowseFn then
					pcall(preemptBrowseFn)
				end
			else
				return false, "busy:" .. tostring(activeOwner)
			end
		elseif preemptScan and owner ~= "market_scan" and preemptBrowseFn then
			pcall(preemptBrowseFn)
		end

		activeOwner = owner
		activeKind = kind or activeKind or "default"
		return true, nil
	end

	function AHChannel.Release(owner)
		if owner == nil or activeOwner == owner then
			activeOwner = nil
			activeKind = nil
			return true
		end
		return false
	end

	function AHChannel.Reset()
		activeOwner = nil
		activeKind = nil
	end

	ns.AHChannel = AHChannel
end

local function lastPositiveQuote(value)
	local previous = tableValue(value)
	if not previous then return end
	local price = safeNumber(previous.price)
	if price and price > 0 then return price, safeNumber(previous.at) end
	price = safeNumber(previous.lastPrice)
	if price and price > 0 then return price, safeNumber(previous.lastAt) end
end

local function recordVelocity(point, dt, oldPrice, newPrice, oldQty, newQty)
	if dt < 60 or dt > 43200 then return end
	local weight = newPrice > oldPrice and 1 or (newPrice == oldPrice and 0.55 or 0.20)
	point.scanUnits = (safeNumber(point.scanUnits) or 0) + math.max(0, oldQty - newQty) * weight
	point.scanSeconds = (safeNumber(point.scanSeconds) or 0) + dt
	point.scanPairs = (safeNumber(point.scanPairs) or 0) + 1
end

local function dailyVelocity(point)
	local seconds = safeNumber(point.scanSeconds) or 0
	if seconds >= 900 and (safeNumber(point.scanPairs) or 0) >= 2 then
		return (safeNumber(point.scanUnits) or 0) / math.max(seconds / 86400, 0.25)
	end
end

local function hourlyVelocity(point)
	local seconds = safeNumber(point.scanSeconds) or 0
	if seconds >= 900 and (safeNumber(point.scanPairs) or 0) >= 1 then
		return (safeNumber(point.scanUnits) or 0) / math.max(seconds / 86400, 900 / 86400)
	end
end

local function pruneDaily(buckets, day)
	for i = #buckets, 1, -1 do
		local bucket = tableValue(buckets[i])
		local d = bucket and safeNumber(bucket.d)
		if not d or d < day - 14 then table.remove(buckets, i) end
	end
end

local SNAPSHOT_MAX_AGE, SNAPSHOT_MAX_VALUES = 36 * 3600, 96 * 3

local function pruneSnapshots(snap, cutoff)
	local n = #snap
	local limit = math.max(n, SNAPSHOT_MAX_VALUES)
	-- A gap can hide later triplets from Lua's length operator.
	for i in pairs(snap) do
		if type(i) ~= "number" or i < 1 or i > limit or i % 1 ~= 0 then
			snap[i] = nil
		elseif i > n then
			n = i
		end
	end
	local kept = 0
	for i = 1, n - 2, 3 do
		local t, p, q = safeNumber(snap[i]), safeNumber(snap[i + 1]), safeNumber(snap[i + 2])
		if t and t >= cutoff and p and q then
			if kept + 1 ~= i then snap[kept + 1], snap[kept + 2], snap[kept + 3] = t, p, q end
			kept = kept + 3
		end
	end
	for i = kept + 1, n do snap[i] = nil end
	return kept
end

local PACK_PREFIX = "v1:"
local READ_CACHE_MAX = 8192
local packedReadCaches = {}

local function makePackedCodec(decodeBody)
	local cache, count = {}, 0
	packedReadCaches[#packedReadCaches + 1] = function()
		cache, count = {}, 0
	end
	local function decodeFresh(val)
		if not readable(val) or type(val) ~= "string" or val:sub(1, 3) ~= PACK_PREFIX then return nil end
		local body = val:sub(4)
		if body == "" then return nil end
		return decodeBody(body)
	end
	local function readCached(val)
		local tbl = tableValue(val)
		if tbl then return tbl end
		if not readable(val) or type(val) ~= "string" or val:sub(1, 3) ~= PACK_PREFIX then return nil end
		local cached = cache[val]
		if cached then return cached end
		local decoded = decodeFresh(val)
		if not decoded then return nil end
		if count >= READ_CACHE_MAX then
			cache, count = {}, 0
		end
		cache[val] = decoded
		count = count + 1
		return decoded
	end
	return decodeFresh, readCached
end

local function packNum(v)
	if not safeNumber(v, true) then return "" end
	if v == 0 then return "0" end
	if v == math.floor(v) then return string.format("%.0f", v) end
	return string.format("%.12g", v)
end

local function decodeHistoryBody(body)
	local out = {}
	for rec in string.gmatch(body, "([^;]+)") do
		local ts, ps, qs = rec:match("^([^,]+),([^,]+),([^,]+)$")
		local t, p, q = safeNumber(tonumber(ts)), safeNumber(tonumber(ps)), safeNumber(tonumber(qs))
		if t and p and q then
			out[#out + 1] = { t = t, p = p, q = q }
		end
	end
	return #out > 0 and out or nil
end

local function decodeSnapshotsBody(body)
	local out = {}
	for rec in string.gmatch(body, "([^;]+)") do
		local ts, ps, qs = rec:match("^([^,]+),([^,]+),([^,]+)$")
		local t, p, q = safeNumber(tonumber(ts)), safeNumber(tonumber(ps)), safeNumber(tonumber(qs))
		if t and p and q then
			local n = #out
			out[n + 1], out[n + 2], out[n + 3] = t, p, q
		end
	end
	return #out >= 3 and out or nil
end

local function decodeDailyBody(body)
	local out = {}
	for rec in string.gmatch(body, "([^;]+)") do
		local f = {}
		local pos, idx = 1, 1
		while idx <= 11 do
			local comma = string.find(rec, ",", pos, true)
			local rawField = comma and rec:sub(pos, comma - 1) or rec:sub(pos)
			if rawField ~= "" then
				f[idx] = safeNumber(tonumber(rawField))
			end
			if not comma then break end
			pos = comma + 1
			idx = idx + 1
		end
		if f[1] then
			out[#out + 1] = {
				d = f[1],
				minP = f[2],
				maxP = f[3],
				lastP = f[4],
				obsP = f[5],
				lastQ = f[6],
				maxQ = f[7],
				at = f[8],
				scanUnits = f[9],
				scanSeconds = f[10],
				scanPairs = f[11],
			}
		end
	end
	return #out > 0 and out or nil
end

local decodeHistoryFresh, readHistoryCached = makePackedCodec(decodeHistoryBody)
local decodeDailyFresh, readDailyCached = makePackedCodec(decodeDailyBody)
local decodeSnapshotsFresh, readSnapshotsCached = makePackedCodec(decodeSnapshotsBody)
MarketScan.ReadHistory = readHistoryCached
MarketScan.ReadDaily = readDailyCached
MarketScan.ReadSnapshots = readSnapshotsCached

function MarketScan.PackHistoryRing(val)
	if readable(val) and type(val) == "string" and val:sub(1, 3) == PACK_PREFIX then return val end
	local tbl = tableValue(val)
	if not tbl then return nil end
	local parts = {}
	for i = 1, #tbl do
		local e = tableValue(tbl[i])
		if e and safeNumber(e.t) and safeNumber(e.p) and safeNumber(e.q) then
			parts[#parts + 1] = packNum(e.t) .. "," .. packNum(e.p) .. "," .. packNum(e.q)
		end
	end
	return #parts > 0 and (PACK_PREFIX .. table.concat(parts, ";")) or nil
end

function MarketScan.PackSnapshots(val)
	if readable(val) and type(val) == "string" and val:sub(1, 3) == PACK_PREFIX then return val end
	local tbl = tableValue(val)
	if not tbl then return nil end
	local parts = {}
	for i = 1, #tbl - 2, 3 do
		local t, p, q = safeNumber(tbl[i]), safeNumber(tbl[i + 1]), safeNumber(tbl[i + 2])
		if t and p and q then
			parts[#parts + 1] = packNum(t) .. "," .. packNum(p) .. "," .. packNum(q)
		end
	end
	return #parts > 0 and (PACK_PREFIX .. table.concat(parts, ";")) or nil
end

function MarketScan.PackDailyBuckets(val)
	if readable(val) and type(val) == "string" and val:sub(1, 3) == PACK_PREFIX then return val end
	local tbl = tableValue(val)
	if not tbl then return nil end
	local parts = {}
	for i = 1, #tbl do
		local b = tableValue(tbl[i])
		if b and safeNumber(b.d) then
			parts[#parts + 1] = table.concat({
				packNum(b.d), packNum(b.minP), packNum(b.maxP), packNum(b.lastP),
				packNum(b.obsP), packNum(b.lastQ), packNum(b.maxQ), packNum(b.at),
				packNum(b.scanUnits), packNum(b.scanSeconds), packNum(b.scanPairs),
			}, ",")
		end
	end
	return #parts > 0 and (PACK_PREFIX .. table.concat(parts, ";")) or nil
end

function MarketScan.PackHistoryForSave(db)
	db = tableValue(db) or tableValue(MerchantMasterDB)
	if not db then return 0 end
	local packed = 0
	for _, spec in ipairs({
		{ "ahHistory", MarketScan.PackHistoryRing },
		{ "ahDaily", MarketScan.PackDailyBuckets },
		{ "ahSnapshots", MarketScan.PackSnapshots },
	}) do
		local root = tableValue(db[spec[1]])
		if root then
			local packFn = spec[2]
			for _, econTbl in pairs(root) do
				if tableValue(econTbl) then
					for itemID, entry in pairs(econTbl) do
						if safeNumber(itemID) and tableValue(entry) then
							econTbl[itemID] = packFn(entry)
							packed = packed + 1
						end
					end
				end
			end
		end
	end
	return packed
end

local function resolveQueryEconKey(econKey)
	if readable(econKey) and type(econKey) == "string" and econKey ~= "" then
		local low = econKey:lower()
		if low ~= "auto" and low ~= "tsm_alt" and low ~= "region" then
			return econKey
		end
		econKey = nil
	end
	if econKey ~= nil then
		return nil
	end
	if type(ns.ResolveEconKey) == "function" then
		local ok, resolved = pcall(ns.ResolveEconKey, nil)
		if ok and readable(resolved) and type(resolved) == "string" and resolved ~= "" then
			return resolved
		end
	end
	if type(ns.DetectActiveEconomy) == "function" then
		local detected = ns.DetectActiveEconomy()
		if readable(detected) and type(detected) == "string" and detected ~= "" then
			return detected
		end
	end
	return nil
end

do
	local DEFAULT_PRUNE_MAX_AGE_DAYS = 30
	local DEFAULT_PRUNE_MAX_LOTS_DAYS = 3
	local DEFAULT_PRUNE_MAX_ITEMS = 10000
	local DEFAULT_MAX_LOT_TIERS = 20
	local DEFAULT_PRUNE_CHUNK_SIZE = 50

	local function isCatalogID(id)
		local cat = ns.ALL_CATALOG_IDS
		return type(cat) == "table" and cat[id] ~= nil
	end

	local function cmpCapEntry(a, b)
		if a.cat ~= b.cat then return a.cat < b.cat end
		if a.ts ~= b.ts then return a.ts < b.ts end
		return a.id < b.id
	end

	-- Zero-alloc scanner over packed "v1:" strings to extract min/max stamp (t or d)
	-- without invoking gmatch/table decoders on all-fresh or all-stale entries.
	local function scanPackedStamps(raw, requireTriplet)
		if not readable(raw) or type(raw) ~= "string" then return nil, nil, 0, true end
		local len = #raw
		if len <= 3 or raw:sub(1, 3) ~= PACK_PREFIX then return nil, nil, 0, true end
		local pos = 4
		local minV, maxV, recCnt = nil, nil, 0
		while pos <= len do
			local sep = string.find(raw, ";", pos, true)
			local segEnd = sep and (sep - 1) or len
			if segEnd >= pos then
				local c1 = string.find(raw, ",", pos, true)
				if requireTriplet then
					if not c1 or c1 > segEnd then return nil, nil, 0, true end
					local c2 = string.find(raw, ",", c1 + 1, true)
					if not c2 or c2 >= segEnd then return nil, nil, 0, true end
					local c3 = string.find(raw, ",", c2 + 1, true)
					if c3 and c3 <= segEnd then return nil, nil, 0, true end
					local t = safeNumber(tonumber(raw:sub(pos, c1 - 1)))
					local p = safeNumber(tonumber(raw:sub(c1 + 1, c2 - 1)))
					local q = safeNumber(tonumber(raw:sub(c2 + 1, segEnd)))
					if not (t and p and q) then return nil, nil, 0, true end
					if not minV or t < minV then minV = t end
					if not maxV or t > maxV then maxV = t end
					recCnt = recCnt + 1
				else
					local fieldEnd = (c1 and c1 <= segEnd) and (c1 - 1) or segEnd
					local d = safeNumber(tonumber(raw:sub(pos, fieldEnd)))
					if not d then return nil, nil, 0, true end
					if not minV or d < minV then minV = d end
					if not maxV or d > maxV then maxV = d end
					recCnt = recCnt + 1
				end
			end
			if not sep then break end
			pos = sep + 1
		end
		return minV, maxV, recCnt, false
	end

	local function collectNumericIDs(tbl)
		if not tbl then return nil end
		local ids = {}
		local n = 0
		for id in pairs(tbl) do
			if safeNumber(id) then
				n = n + 1
				ids[n] = id
			end
		end
		return n > 0 and ids or nil
	end

	local function enforceCapFromStamps(tbl, maxItems, stampByID)
		if not tbl or not maxItems or maxItems <= 0 or not stampByID then return 0, nil end
		local entries = {}
		local n = 0
		for id, ts in pairs(stampByID) do
			if tbl[id] ~= nil then
				n = n + 1
				entries[n] = {
					id = id,
					cat = isCatalogID(id) and 1 or 0,
					ts = ts or 0,
				}
			end
		end
		if n <= maxItems then return 0, nil end
		table.sort(entries, cmpCapEntry)
		local excess = n - maxItems
		local evicted = {}
		for i = 1, excess do
			local id = entries[i].id
			tbl[id] = nil
			evicted[id] = true
		end
		return excess, evicted
	end

	function MarketScan.InvalidateTrendOverlays(econKey)
		MarketScan.trendRevision = (MarketScan.trendRevision or 0) + 1
		if type(ns.snapshotRaw) == "table" then
			local clearedSpecific = false
			if readable(econKey) and type(econKey) == "string" and econKey ~= "" then
				local raw = tableValue(ns.snapshotRaw[econKey])
				if raw then
					raw.heat7x24OverlayCache = nil
					raw.heat24OverlayCache = nil
					clearedSpecific = true
				end
			end
			if not clearedSpecific then
				for _, raw in pairs(ns.snapshotRaw) do
					if type(raw) == "table" then
						raw.heat7x24OverlayCache = nil
						raw.heat24OverlayCache = nil
					end
				end
			end
		end
	end

	function MarketScan.PruneStaleData(optsOrMaxAgeDays, maxLotsDaysArg, maxItemsArg)
		local opts = (type(optsOrMaxAgeDays) == "table") and optsOrMaxAgeDays or nil
		local db = (opts and tableValue(opts.db)) or tableValue(MerchantMasterDB)
		local stats = {
			prices = 0,
			history = 0,
			daily = 0,
			snapshots = 0,
			lots = 0,
			lotPrev = 0,
			trimmedLotTiers = 0,
		}
		local onComplete = (opts and type(opts.onComplete) == "function") and opts.onComplete or nil
		if not db then
			if onComplete then onComplete(0, stats, false) end
			return 0, stats
		end

		local now = (opts and safeNumber(opts.now)) or (time and safeNumber(time())) or 0
		if not now or now <= 0 then
			if onComplete then onComplete(0, stats, false) end
			return 0, stats
		end

		local maxAgeDays = safeNumber(opts and opts.maxAgeDays or (not opts and optsOrMaxAgeDays)) or DEFAULT_PRUNE_MAX_AGE_DAYS
		if maxAgeDays <= 0 then maxAgeDays = DEFAULT_PRUNE_MAX_AGE_DAYS end
		local maxLotsDays = safeNumber(opts and opts.maxLotsDays or maxLotsDaysArg) or DEFAULT_PRUNE_MAX_LOTS_DAYS
		if maxLotsDays <= 0 then maxLotsDays = DEFAULT_PRUNE_MAX_LOTS_DAYS end
		local maxItems = safeNumber(opts and opts.maxItems or maxItemsArg) or DEFAULT_PRUNE_MAX_ITEMS
		if maxItems < 1 then maxItems = DEFAULT_PRUNE_MAX_ITEMS end
		maxItems = math.floor(maxItems)
		local maxLotTiers = safeNumber(opts and opts.maxLotTiers) or DEFAULT_MAX_LOT_TIERS
		if maxLotTiers < 1 then maxLotTiers = DEFAULT_MAX_LOT_TIERS end
		maxLotTiers = math.floor(maxLotTiers)
		local targetEcon = (opts and readable(opts.econKey) and type(opts.econKey) == "string" and opts.econKey ~= "") and opts.econKey or nil
		local historyOnly = (opts and opts.historyOnly == true) and true or false
		local wantChunked = (opts and opts.chunked == true) and (_G.C_Timer and type(_G.C_Timer.After) == "function") and true or false
		local chunkSize = (opts and safeNumber(opts.chunkSize)) or DEFAULT_PRUNE_CHUNK_SIZE
		if chunkSize < 1 then chunkSize = DEFAULT_PRUNE_CHUNK_SIZE end
		chunkSize = math.floor(chunkSize)
		local pauseIfBusy = (opts and opts.pauseIfBusy == true) and true or false

		local ageCutoff = now - maxAgeDays * 86400
		local lotsCutoff = now - maxLotsDays * 86400
		local dayCutoff = math.floor(ageCutoff / 86400)
		local snapCutoff = math.max(now - SNAPSHOT_MAX_AGE, ageCutoff)

		local pricesRoot = tableValue(db.ahPrices)
		local histRoot = tableValue(db.ahHistory)
		local dailyRoot = tableValue(db.ahDaily)
		local snapRoot = tableValue(db.ahSnapshots)
		local lotsRoot = tableValue(db.ahLots)
		local lotPrevRoot = tableValue(db.ahLotPrev)

		local bundles = {}
		local function addBundle(pT, hT, dT, sT, lT, lpT)
			if historyOnly then
				pT, lT, lpT = nil, nil, nil
			end
			if pT or hT or dT or sT or lT or lpT then
				bundles[#bundles + 1] = { pT, hT, dT, sT, lT, lpT }
			end
		end
		if targetEcon then
			addBundle(
				pricesRoot and tableValue(pricesRoot[targetEcon]),
				histRoot and tableValue(histRoot[targetEcon]),
				dailyRoot and tableValue(dailyRoot[targetEcon]),
				snapRoot and tableValue(snapRoot[targetEcon]),
				lotsRoot and tableValue(lotsRoot[targetEcon]),
				lotPrevRoot and tableValue(lotPrevRoot[targetEcon])
			)
		else
			local economies = {}
			for _, key in ipairs({ "ahPrices", "ahHistory", "ahDaily", "ahSnapshots", "ahLots", "ahLotPrev" }) do
				local root = tableValue(db[key])
				if root then
					for econKey, econTbl in pairs(root) do
						if readable(econKey) and type(econKey) == "string" and tableValue(econTbl) then
							economies[econKey] = true
						end
					end
				end
			end
			for econKey in pairs(economies) do
				addBundle(
					pricesRoot and tableValue(pricesRoot[econKey]),
					histRoot and tableValue(histRoot[econKey]),
					dailyRoot and tableValue(dailyRoot[econKey]),
					snapRoot and tableValue(snapRoot[econKey]),
					lotsRoot and tableValue(lotsRoot[econKey]),
					lotPrevRoot and tableValue(lotPrevRoot[econKey])
				)
			end
			addBundle(pricesRoot, histRoot, dailyRoot, snapRoot, lotsRoot, lotPrevRoot)
		end

		local packedTouched = false
		local bundleIdx = 1
		local stageIdx = 1 -- 1=prices, 2=history, 3=daily, 4=snapshots, 5=lots, 6=lotPrev
		local curIDs, curPos, curKept, curStamps = nil, 1, 0, nil
		local ranAsync = false
		local busyPauses = 0

		local function pruneOnePrice(pricesTbl, id)
			local rec = pricesTbl[id]
			if rec == nil then return end
			local row = tableValue(rec)
			if not row then
				pricesTbl[id] = nil
				stats.prices = stats.prices + 1
				return
			end
			local at = safeNumber(row.at)
			local lastAt = safeNumber(row.lastAt)
			local seen = math.max(at or 0, lastAt or 0)
			if (row.at ~= nil or row.lastAt ~= nil) and seen < ageCutoff then
				pricesTbl[id] = nil
				stats.prices = stats.prices + 1
				return
			end
			curKept = curKept + 1
			if curStamps then curStamps[id] = seen end
		end

		local function pruneOneHistory(histTbl, id)
			local raw = histTbl[id]
			if raw == nil then return end
			local isPacked = readable(raw) and type(raw) == "string"
			if isPacked then
				local minT, maxT, recCnt, malformed = scanPackedStamps(raw, true)
				if not malformed then
					if recCnt == 0 or not maxT or maxT < ageCutoff then
						packedTouched = true
						histTbl[id] = nil
						stats.history = stats.history + 1
						return
					elseif minT >= ageCutoff then
						curKept = curKept + 1
						if curStamps then curStamps[id] = maxT end
						return
					end
				end
			end
			local ring = isPacked and decodeHistoryFresh(raw) or tableValue(raw)
			if not ring or #ring == 0 then
				if isPacked then packedTouched = true end
				histTbl[id] = nil
				stats.history = stats.history + 1
				return
			end
			local maxT, hasStale = nil, false
			for i = 1, #ring do
				local e = tableValue(ring[i])
				local t = e and safeNumber(e.t)
				if not t or t < ageCutoff or not safeNumber(e.p) or not safeNumber(e.q) then
					hasStale = true
				elseif not maxT or t > maxT then
					maxT = t
				end
			end
			if not maxT or maxT < ageCutoff then
				if isPacked then packedTouched = true end
				histTbl[id] = nil
				stats.history = stats.history + 1
				return
			end
			if hasStale then
				local kept = {}
				for i = 1, #ring do
					local e = tableValue(ring[i])
					local t = e and safeNumber(e.t)
					if t and t >= ageCutoff and safeNumber(e.p) and safeNumber(e.q) then
						kept[#kept + 1] = { t = t, p = e.p, q = e.q }
					end
				end
				if #kept == 0 then
					if isPacked then packedTouched = true end
					histTbl[id] = nil
					stats.history = stats.history + 1
					return
				elseif isPacked then
					packedTouched = true
					histTbl[id] = MarketScan.PackHistoryRing(kept)
				else
					histTbl[id] = kept
				end
			end
			curKept = curKept + 1
			if curStamps then curStamps[id] = maxT end
		end

		local function pruneOneDaily(dailyTbl, id)
			local raw = dailyTbl[id]
			if raw == nil then return end
			local isPacked = readable(raw) and type(raw) == "string"
			if isPacked then
				local minD, maxD, recCnt, malformed = scanPackedStamps(raw, false)
				if not malformed then
					if recCnt == 0 or not maxD or maxD < dayCutoff then
						packedTouched = true
						dailyTbl[id] = nil
						stats.daily = stats.daily + 1
						return
					elseif minD >= dayCutoff then
						curKept = curKept + 1
						if curStamps then curStamps[id] = maxD * 86400 end
						return
					end
				end
			end
			local arr = isPacked and decodeDailyFresh(raw) or tableValue(raw)
			if not arr or #arr == 0 then
				if isPacked then packedTouched = true end
				dailyTbl[id] = nil
				stats.daily = stats.daily + 1
				return
			end
			local maxD, hasStale = nil, false
			for i = 1, #arr do
				local b = tableValue(arr[i])
				local d = b and safeNumber(b.d)
				if not d or d < dayCutoff then
					hasStale = true
				elseif not maxD or d > maxD then
					maxD = d
				end
			end
			if not maxD or maxD < dayCutoff then
				if isPacked then packedTouched = true end
				dailyTbl[id] = nil
				stats.daily = stats.daily + 1
				return
			end
			if hasStale then
				local kept = {}
				for i = 1, #arr do
					local b = tableValue(arr[i])
					local d = b and safeNumber(b.d)
					if d and d >= dayCutoff then
						kept[#kept + 1] = b
					end
				end
				if #kept == 0 then
					if isPacked then packedTouched = true end
					dailyTbl[id] = nil
					stats.daily = stats.daily + 1
					return
				elseif isPacked then
					packedTouched = true
					dailyTbl[id] = MarketScan.PackDailyBuckets(kept)
				else
					dailyTbl[id] = kept
				end
			end
			curKept = curKept + 1
			if curStamps then curStamps[id] = maxD * 86400 end
		end

		local function pruneOneSnapshot(snapTbl, id)
			local raw = snapTbl[id]
			if raw == nil then return end
			local isPacked = readable(raw) and type(raw) == "string"
			if isPacked then
				local minT, maxT, recCnt, malformed = scanPackedStamps(raw, true)
				if not malformed then
					if recCnt == 0 or not maxT or maxT < snapCutoff then
						packedTouched = true
						snapTbl[id] = nil
						stats.snapshots = stats.snapshots + 1
						return
					elseif minT >= snapCutoff then
						curKept = curKept + 1
						if curStamps then curStamps[id] = maxT end
						return
					end
				end
			end
			local arr = isPacked and decodeSnapshotsFresh(raw) or tableValue(raw)
			if not arr or #arr < 3 then
				if isPacked then packedTouched = true end
				snapTbl[id] = nil
				stats.snapshots = stats.snapshots + 1
				return
			end
			local minT, maxT, hasBad = nil, nil, false
			for i = 1, #arr - 2, 3 do
				local t, p, q = safeNumber(arr[i]), safeNumber(arr[i + 1]), safeNumber(arr[i + 2])
				if t and p and q then
					if not minT or t < minT then minT = t end
					if not maxT or t > maxT then maxT = t end
				else
					hasBad = true
				end
			end
			if not maxT or maxT < snapCutoff then
				if isPacked then packedTouched = true end
				snapTbl[id] = nil
				stats.snapshots = stats.snapshots + 1
				return
			end
			if hasBad or (minT and minT < snapCutoff) then
				local copy = {}
				local k = 0
				for i = 1, #arr - 2, 3 do
					local t, p, q = safeNumber(arr[i]), safeNumber(arr[i + 1]), safeNumber(arr[i + 2])
					if t and t >= snapCutoff and p and q then
						copy[k + 1], copy[k + 2], copy[k + 3] = t, p, q
						k = k + 3
					end
				end
				if k == 0 then
					if isPacked then packedTouched = true end
					snapTbl[id] = nil
					stats.snapshots = stats.snapshots + 1
					return
				elseif isPacked then
					packedTouched = true
					snapTbl[id] = MarketScan.PackSnapshots(copy)
				else
					snapTbl[id] = copy
				end
			end
			curKept = curKept + 1
			if curStamps then curStamps[id] = maxT end
		end

		local function pruneOneLots(lotsTbl, id)
			local rec = lotsTbl[id]
			if rec == nil then return end
			local row = tableValue(rec)
			local tiers = row and tableValue(row.lots)
			local at = row and safeNumber(row.at)
			if not row or not tiers or #tiers == 0 or (row.at ~= nil and (at or 0) < lotsCutoff) then
				lotsTbl[id] = nil
				stats.lots = stats.lots + 1
				return
			elseif #tiers > maxLotTiers then
				for i = #tiers, maxLotTiers + 1, -1 do
					tiers[i] = nil
					stats.trimmedLotTiers = stats.trimmedLotTiers + 1
				end
			end
			curKept = curKept + 1
			if curStamps then curStamps[id] = at or 0 end
		end

		local function pruneOneLotPrev(lotPrevTbl, id)
			local rec = lotPrevTbl[id]
			if rec == nil then return end
			local row = tableValue(rec)
			local t = row and safeNumber(row.t)
			if not row or (row.t ~= nil and (t or 0) < ageCutoff) then
				lotPrevTbl[id] = nil
				stats.lotPrev = stats.lotPrev + 1
				return
			end
			curKept = curKept + 1
			if curStamps then curStamps[id] = t or 0 end
		end

		local function finishCurrentStage(bundle)
			local tbl = bundle[stageIdx]
			if tbl and curKept > maxItems and curStamps then
				local capped, evicted = enforceCapFromStamps(tbl, maxItems, curStamps)
				if capped > 0 then
					if stageIdx == 1 then
						stats.prices = stats.prices + capped
						if evicted then
							local histTbl, dailyTbl, snapTbl, lotsTbl, lotPrevTbl = bundle[2], bundle[3], bundle[4], bundle[5], bundle[6]
							for id in pairs(evicted) do
								if histTbl and histTbl[id] ~= nil then
									if type(histTbl[id]) == "string" then packedTouched = true end
									histTbl[id] = nil
									stats.history = stats.history + 1
								end
								if dailyTbl and dailyTbl[id] ~= nil then
									if type(dailyTbl[id]) == "string" then packedTouched = true end
									dailyTbl[id] = nil
									stats.daily = stats.daily + 1
								end
								if snapTbl and snapTbl[id] ~= nil then
									if type(snapTbl[id]) == "string" then packedTouched = true end
									snapTbl[id] = nil
									stats.snapshots = stats.snapshots + 1
								end
								if lotsTbl and lotsTbl[id] ~= nil then
									lotsTbl[id] = nil
									stats.lots = stats.lots + 1
								end
								if lotPrevTbl and lotPrevTbl[id] ~= nil then
									lotPrevTbl[id] = nil
									stats.lotPrev = stats.lotPrev + 1
								end
							end
						end
					elseif stageIdx == 2 then
						packedTouched = true
						stats.history = stats.history + capped
					elseif stageIdx == 3 then
						packedTouched = true
						stats.daily = stats.daily + capped
					elseif stageIdx == 4 then
						packedTouched = true
						stats.snapshots = stats.snapshots + capped
					elseif stageIdx == 5 then
						stats.lots = stats.lots + capped
					elseif stageIdx == 6 then
						stats.lotPrev = stats.lotPrev + capped
					end
				end
			end
			curIDs, curPos, curKept, curStamps = nil, 1, 0, nil
			stageIdx = stageIdx + 1
			if stageIdx > 6 then
				stageIdx = 1
				bundleIdx = bundleIdx + 1
			end
		end

		local function finalizePrune()
			if packedTouched then
				for i = 1, #packedReadCaches do packedReadCaches[i]() end
			end
			if not (opts and opts.skipStamp == true) then
				db._ahStalePrunedAt = now
			end
			if (stats.prices > 0 or stats.lots > 0) and not (opts and opts.deferInvalidate == true) then
				if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
			elseif packedTouched and not (opts and opts.deferInvalidate == true) then
				MarketScan.InvalidateTrendOverlays(targetEcon)
			end
			local totalRemoved = stats.prices + stats.history + stats.daily + stats.snapshots + stats.lots + stats.lotPrev
			if onComplete then onComplete(totalRemoved, stats, ranAsync) end
			return totalRemoved, stats, false
		end

		local stepPrune
		stepPrune = function()
			if ranAsync and pauseIfBusy then
				local inCombat = (type(_G.InCombatLockdown) == "function") and _G.InCombatLockdown() == true
				local scanSt = (type(MarketScan.GetState) == "function") and MarketScan.GetState() or nil
				local scanning = type(scanSt) == "table" and scanSt.active == true
				local bagScanning = (type(MarketScan.HasActiveBagScan) == "function") and MarketScan.HasActiveBagScan() == true
				if inCombat or scanning or bagScanning then
					busyPauses = busyPauses + 1
					if busyPauses <= 3 and _G.C_Timer and type(_G.C_Timer.After) == "function" then
						_G.C_Timer.After(5.0, stepPrune)
						return 0, stats, true
					end
				end
			end
			local budget = wantChunked and chunkSize or math.huge
			local done = 0
			while bundleIdx <= #bundles and done < budget do
				local bundle = bundles[bundleIdx]
				local tbl = bundle[stageIdx]
				if not tbl then
					stageIdx = stageIdx + 1
					if stageIdx > 6 then
						stageIdx = 1
						bundleIdx = bundleIdx + 1
					end
				else
					if not curIDs then
						curIDs = collectNumericIDs(tbl)
						curPos = 1
						curKept = 0
						curStamps = (curIDs and #curIDs > maxItems) and {} or nil
					end
					if not curIDs then
						stageIdx = stageIdx + 1
						if stageIdx > 6 then
							stageIdx = 1
							bundleIdx = bundleIdx + 1
						end
					else
						local nIDs = #curIDs
						if stageIdx == 1 then
							while done < budget and curPos <= nIDs do
								pruneOnePrice(tbl, curIDs[curPos])
								curPos = curPos + 1
								done = done + 1
							end
						elseif stageIdx == 2 then
							while done < budget and curPos <= nIDs do
								pruneOneHistory(tbl, curIDs[curPos])
								curPos = curPos + 1
								done = done + 1
							end
						elseif stageIdx == 3 then
							while done < budget and curPos <= nIDs do
								pruneOneDaily(tbl, curIDs[curPos])
								curPos = curPos + 1
								done = done + 1
							end
						elseif stageIdx == 4 then
							while done < budget and curPos <= nIDs do
								pruneOneSnapshot(tbl, curIDs[curPos])
								curPos = curPos + 1
								done = done + 1
							end
						elseif stageIdx == 5 then
							while done < budget and curPos <= nIDs do
								pruneOneLots(tbl, curIDs[curPos])
								curPos = curPos + 1
								done = done + 1
							end
						else
							while done < budget and curPos <= nIDs do
								pruneOneLotPrev(tbl, curIDs[curPos])
								curPos = curPos + 1
								done = done + 1
							end
						end
						if curPos > nIDs then
							finishCurrentStage(bundle)
						end
					end
				end
			end
			if bundleIdx <= #bundles then
				ranAsync = true
				_G.C_Timer.After(0, stepPrune)
				return 0, stats, true
			end
			return finalizePrune()
		end

		return stepPrune()
	end
end

local function cmpBucketDay(a, b)
	return (safeNumber(a.d) or 0) < (safeNumber(b.d) or 0)
end

local function recordHistorySnapshot(econKey, itemID, minPrice, totalQty, stamp)
	itemID, minPrice, totalQty, stamp = safeNumber(itemID), safeNumber(minPrice), safeNumber(totalQty), safeNumber(stamp)
	if not MerchantMasterDB or not readable(econKey) or type(econKey) ~= "string"
		or not itemID or itemID <= 0 or not minPrice or not totalQty or not stamp or stamp <= 0 then return end
	local db = MerchantMasterDB
	local dayIndex = math.floor(stamp / 86400)
	db.ahDaily = tableValue(db.ahDaily) or {}
	db.ahDaily[econKey] = tableValue(db.ahDaily[econKey]) or {}
	local daily = db.ahDaily[econKey]
	local rawBuckets = daily[itemID]
	local buckets = tableValue(rawBuckets) or decodeDailyFresh(rawBuckets) or {}
	daily[itemID] = buckets
	pruneDaily(buckets, dayIndex)
	local bucket
	for i = #buckets, 1, -1 do
		if buckets[i].d == dayIndex then
			bucket = buckets[i]
			break
		end
	end
	if not bucket then
		local prevLast = buckets[#buckets]
		local prevLastD = prevLast and safeNumber(prevLast.d) or nil
		bucket = { d = dayIndex }
		buckets[#buckets + 1] = bucket
		if #buckets > 1 and (not prevLastD or dayIndex < prevLastD) then
			table.sort(buckets, cmpBucketDay)
		end
	end
	db.ahHistory = tableValue(db.ahHistory) or {}
	db.ahHistory[econKey] = tableValue(db.ahHistory[econKey]) or {}
	local rawRing = db.ahHistory[econKey][itemID]
	local ring = tableValue(rawRing) or decodeHistoryFresh(rawRing) or {}
	db.ahHistory[econKey][itemID] = ring
	local previousAt, previousQty = safeNumber(bucket.at), safeNumber(bucket.lastQ)
	local isLatest = stamp >= (previousAt or 0)
	if previousAt and previousQty and isLatest then
		local previousObsP = safeNumber(bucket.obsP)
		if previousObsP == nil then
			local last = tableValue(ring[#ring])
			if last and safeNumber(last.t) == previousAt then previousObsP = safeNumber(last.p) end
			previousObsP = previousObsP or (previousQty > 0 and safeNumber(bucket.lastP)) or 0
		end
		recordVelocity(bucket, stamp - previousAt, previousObsP, minPrice, previousQty, totalQty)
	end
	if minPrice > 0 and totalQty > 0 then
		local oldMin, oldMax = safeNumber(bucket.minP), safeNumber(bucket.maxP)
		bucket.minP = oldMin and oldMin > 0 and math.min(oldMin, minPrice) or minPrice
		bucket.maxP = oldMax and math.max(oldMax, minPrice) or minPrice
		if isLatest or not safeNumber(bucket.lastP) then bucket.lastP = minPrice end
	end
	bucket.maxQ = math.max(safeNumber(bucket.maxQ) or 0, totalQty)
	if isLatest then
		bucket.lastQ, bucket.obsP = totalQty, minPrice
		bucket.at = stamp
	end
	while #buckets > 14 do table.remove(buckets, 1) end

	db.ahSnapshots = tableValue(db.ahSnapshots) or {}
	db.ahSnapshots[econKey] = tableValue(db.ahSnapshots[econKey]) or {}
	local snapshots = db.ahSnapshots[econKey]
	local rawSnap = snapshots[itemID]
	local snap = tableValue(rawSnap) or decodeSnapshotsFresh(rawSnap) or {}
	snapshots[itemID] = snap
	local n = pruneSnapshots(snap, stamp - SNAPSHOT_MAX_AGE)
	local lastT = n >= 3 and safeNumber(snap[n - 2]) or nil
	if lastT and stamp == lastT then
		snap[n - 1], snap[n] = minPrice, totalQty
	elseif not lastT or stamp > lastT then
		if n >= 6 and snap[n - 4] == minPrice and snap[n - 3] == totalQty
			and snap[n - 1] == minPrice and snap[n] == totalQty
			and math.floor(lastT / 3600) == math.floor(stamp / 3600) then
			snap[n - 2] = stamp
		else
			snap[n + 1], snap[n + 2], snap[n + 3] = stamp, minPrice, totalQty
		end
	end
	while #snap > SNAPSHOT_MAX_VALUES do
		table.remove(snap, 1)
		table.remove(snap, 1)
		table.remove(snap, 1)
	end

	for i = #ring, 1, -1 do
		local r = ring[i]
		if not readable(r) or type(r) ~= "table" or not safeNumber(r.t) or not safeNumber(r.p)
			or not safeNumber(r.q) or r.t < stamp - 14*86400 then table.remove(ring, i) end
	end
	local last = ring[#ring]
	if last and stamp < last.t then return end
	if not last or stamp-last.t >= 600 then
		ring[#ring+1] = {t=stamp, p=minPrice, q=totalQty}
	elseif last.p ~= minPrice or last.q ~= totalQty then
		if totalQty < last.q and stamp-last.t >= 120 then
			ring[#ring+1] = {t=stamp, p=minPrice, q=totalQty}
		else last.t, last.p, last.q = stamp, minPrice, totalQty end
	end
	while #ring > 16 do table.remove(ring, 1) end
end

local function trendResult(points, source, curDay)
	local inRange, seen = {}, {}
	for _, point in ipairs(points or {}) do
		local day = tableValue(point) and safeNumber(point.d)
		if day and day % 1 == 0 and day >= curDay - 6 and day <= curDay and not seen[day] then
			seen[day] = true
			inRange[#inRange + 1] = { d = day,
				price = safeNumber(point.lastP) or safeNumber(point.price),
				observedPrice = safeNumber(point.obsP),
				qty = safeNumber(point.lastQ) or safeNumber(point.qty),
				at = safeNumber(point.at), salesPerDay = dailyVelocity(point),
				source = point.source }
		end
	end
	table.sort(inRange, function(a, b) return a.d < b.d end)
	local startPrice, currentPrice
	local priceCount = 0
	for _, point in ipairs(inRange) do
		if point.price and point.price > 0 then
			priceCount = priceCount + 1
			startPrice = startPrice or point.price
			currentPrice = point.price
		end
	end
	local pct = priceCount >= 2 and (currentPrice - startPrice) / startPrice * 100 or nil
	local direction = "insufficient"
	if pct then direction = pct > 0 and "up" or (pct < 0 and "down" or "flat") end
	return { daysCollected = #inRange, hasFullWeek = #inRange >= 7, currentPrice = currentPrice,
		startPrice7d = startPrice, trendPct = pct, direction = direction, points = inRange, source = source }
end

local function appendHistoryDays(points, ring, curDay)
	local byDay, previous = {}, nil
	for _, entry in ipairs(ring or {}) do
		if tableValue(entry) then
			local stamp, price, qty = safeNumber(entry.t), safeNumber(entry.p), safeNumber(entry.q)
			local day = stamp and math.floor(stamp / 86400)
			if day and day >= curDay - 6 and day <= curDay and price and qty then
				local point = byDay[day]
				if not point then
					point = { d = day }
					byDay[day] = point
					points[#points + 1] = point
				end
				if previous and previous.day == day then
					recordVelocity(point, stamp - previous.stamp, previous.price, price, previous.qty, qty)
				end
				previous = { day = day, stamp = stamp, price = price, qty = qty }
				if not point.at or stamp >= point.at then point.at, point.qty, point.obsP = stamp, qty, price end
				if price > 0 and (not point.priceAt or stamp >= point.priceAt) then
					point.priceAt, point.price = stamp, price
				end
			end
		end
	end
end

function MarketScan.GetItemTrend7d(itemID, econKey, nowOverride)
	itemID = safeNumber(itemID)
	local now = safeNumber(nowOverride) or (time and safeNumber(time())) or 0
	local curDay = math.floor(now / 86400)
	econKey = resolveQueryEconKey(econKey)
	if not itemID or itemID <= 0 or not readable(econKey) or type(econKey) ~= "string" then
		return trendResult(nil, "none", curDay)
	end
	local db = tableValue(MerchantMasterDB)
	local daily = db and tableValue(db.ahDaily)
	local econDaily = daily and tableValue(daily[econKey])
	local buckets = econDaily and MarketScan.ReadDaily(econDaily[itemID])
	local points = {}
	for _, bucket in ipairs(buckets or {}) do
		local day = tableValue(bucket) and safeNumber(bucket.d)
		if day and day % 1 == 0 and day >= curDay - 6 and day <= curDay then
			points[#points + 1] = bucket
		end
	end
	local source = #points > 0 and "ahDaily" or "ahHistory"
	local history = db and tableValue(db.ahHistory)
	local econHistory = history and tableValue(history[econKey])
	-- trendResult keeps the first point for a day, so daily buckets take precedence.
	appendHistoryDays(points, econHistory and MarketScan.ReadHistory(econHistory[itemID]), curDay)
	local liveDays, liveCount = {}, 0
	for _, pt in ipairs(points) do
		local d = tableValue(pt) and safeNumber(pt.d)
		if d and d % 1 == 0 and d >= curDay - 6 and d <= curDay and not liveDays[d] then
			liveDays[d] = true
			liveCount = liveCount + 1
		end
	end
	if liveCount >= 7 then
		return trendResult(points, source, curDay)
	end
	local snapAdded = 0
	local snapSuppressed = (type(ns.IsLocalSnapshotSuppressed) == "function" and ns.IsLocalSnapshotSuppressed() == true)
	if liveCount < 7 and ns.Pricing and not snapSuppressed then
		local hist7d = nil
		if type(ns.Pricing.GetItemSnapshotHist7d) == "function" then
			local okH, resH = pcall(ns.Pricing.GetItemSnapshotHist7d, itemID, econKey)
			if okH and tableValue(resH) and tableValue(resH.prices) then
				hist7d = resH
			end
		end
		local hasEconHist7d = (hist7d ~= nil)
		if not hasEconHist7d then
			if type(ns.Pricing.HasSnapshotHist7d) == "function" then
				local okHas, hasFlag = pcall(ns.Pricing.HasSnapshotHist7d, econKey)
				if okHas and hasFlag == true then hasEconHist7d = true end
			end
			if not hasEconHist7d and type(ns.Pricing.GetSnapshotMeta) == "function" then
				local okM, meta = pcall(ns.Pricing.GetSnapshotMeta, econKey)
				if okM and tableValue(meta) and (safeNumber(meta.hist7dCount) or 0) > 0 then
					hasEconHist7d = true
				end
			end
		end
		if hist7d then
			local qty7d = nil
			if type(ns.Pricing.GetItemSnapshotQty7d) == "function" then
				local okQ7, resQ7 = pcall(ns.Pricing.GetItemSnapshotQty7d, itemID, econKey)
				if okQ7 and tableValue(resQ7) and tableValue(resQ7.qtys) then
					qty7d = resQ7
				end
			end
			for d = curDay - 6, curDay do
				if not liveDays[d] then
					local p = safeNumber(hist7d.prices[d])
					if p and p > 0 then
						local q7 = qty7d and safeNumber(qty7d.qtys[d]) or nil
						points[#points + 1] = {
							d = d,
							lastP = p,
							obsP = p,
							lastQ = (q7 and q7 >= 0) and q7 or nil,
							at = math.min(now, d * 86400),
							source = "snapshot",
						}
						snapAdded = snapAdded + 1
					end
				end
			end
		elseif not hasEconHist7d and type(ns.Pricing.GetItemHeatmap) == "function" then
			local ok, hm = pcall(ns.Pricing.GetItemHeatmap, itemID, econKey)
			if ok and tableValue(hm) and tableValue(hm.daily) and hm.fallbackKind ~= "live_snapshots" then
				local resolveDowHour = (type(ns.Pricing.ResolveDowHour) == "function") and ns.Pricing.ResolveDowHour or nil
				for d = curDay - 6, curDay do
					if not liveDays[d] then
						-- Unix day 0 (1970-01-01) was Thursday (ISO dow=4 in Mon=1..Sun=7).
						local dow
						if resolveDowHour then
							local okTz, resolvedDow = pcall(resolveDowHour, d * 86400 + 43200, hm)
							if okTz and safeNumber(resolvedDow) and resolvedDow >= 1 and resolvedDow <= 7 then
								dow = resolvedDow
							end
						end
						if not dow then
							dow = ((d + 3) % 7) + 1
						end
						local dayRec = tableValue(hm.daily[dow])
						local avgP = dayRec and safeNumber(dayRec.avgPrice)
						if avgP and avgP > 0 then
							local avgQ = safeNumber(dayRec.avgQty)
							points[#points + 1] = {
								d = d,
								lastP = avgP,
								obsP = avgP,
								lastQ = (avgQ and avgQ > 0) and avgQ or nil,
								at = math.min(now, d * 86400),
								source = "snapshot",
							}
							snapAdded = snapAdded + 1
						end
					end
				end
			end
		end
	end
	if liveCount > 0 and snapAdded > 0 then
		return trendResult(points, "merged", curDay)
	elseif liveCount > 0 then
		return trendResult(points, source, curDay)
	elseif snapAdded > 0 then
		return trendResult(points, "snapshot", curDay)
	end
	return trendResult(nil, "none", curDay)
end

local function localClockHour(ts)
	local fn = date or (os and os.date)
	if type(fn) == "function" then
		local ok, t = pcall(fn, "*t", ts)
		if ok and type(t) == "table" and type(t.hour) == "number" then
			return t.hour
		end
	end
	return math.floor((ts % 86400) / 3600)
end

function MarketScan.GetItemTrend24h(itemID, econKey, nowOverride)
	itemID = safeNumber(itemID)
	local now = safeNumber(nowOverride) or (time and safeNumber(time())) or 0
	local curHour = math.floor(now / 3600)
	local startHour = curHour - 23
	econKey = resolveQueryEconKey(econKey)

	local byStamp, hourSource = {}, {}
	local liveSource
	local liveHourCount = 0
	local function addObservation(stamp, price, qty, from)
		stamp, price, qty = safeNumber(stamp), safeNumber(price), safeNumber(qty)
		if not stamp or stamp < startHour * 3600 or stamp > now or not price or not qty then return end
		local hour = math.floor(stamp / 3600)
		local coveredBy = hourSource[hour]
		if coveredBy and (coveredBy ~= from or from == "ahDaily") then return end
		if not coveredBy then liveHourCount = liveHourCount + 1 end
		hourSource[hour] = from
		liveSource = liveSource or from
		byStamp[stamp] = { stamp = stamp, price = price, qty = qty }
	end
	local function itemEntries(root, reader)
		root = tableValue(root)
		local economy = root and tableValue(root[econKey])
		return economy and reader(economy[itemID])
	end
	local db = tableValue(MerchantMasterDB)
	if db and itemID and itemID > 0 and readable(econKey) and type(econKey) == "string" then
		local snap = itemEntries(db.ahSnapshots, MarketScan.ReadSnapshots)
		if snap then
			for i = 1, #snap - 2, 3 do
				addObservation(snap[i], snap[i + 1], snap[i + 2], "ahSnapshots")
			end
		end
		for _, entry in ipairs(itemEntries(db.ahHistory, MarketScan.ReadHistory) or {}) do
			if tableValue(entry) then addObservation(entry.t, entry.p, entry.q, "ahHistory") end
		end
		for _, bucket in ipairs(itemEntries(db.ahDaily, MarketScan.ReadDaily) or {}) do
			if tableValue(bucket) then
				local price, qty = bucket.obsP, safeNumber(bucket.lastQ)
				if readable(price) and price == nil and qty and qty > 0 then price = bucket.lastP end
				if readable(price) and price == nil then price = 0 end
				addObservation(bucket.at, price, qty, "ahDaily")
			end
		end
	end

	-- Bidirectional merge: fill missing hours in [startHour, curHour] from chronological HIST24
	-- matched by exact epochHour (falling back to HEAT24 only when HIST24 is absent/empty for that economy),
	-- while live scans always win on overlapping hours.
	local snapAdded = 0
	local snapSuppressed = (type(ns.IsLocalSnapshotSuppressed) == "function" and ns.IsLocalSnapshotSuppressed() == true)
	if liveHourCount < 24 and itemID and itemID > 0 and readable(econKey) and type(econKey) == "string" and ns.Pricing and not snapSuppressed then
		local hist24 = nil
		if type(ns.Pricing.GetItemSnapshotHist24) == "function" then
			local okH, resH = pcall(ns.Pricing.GetItemSnapshotHist24, itemID, econKey)
			if okH and tableValue(resH) and tableValue(resH.prices) then
				hist24 = resH
			end
		end
		local hasEconHist24 = (hist24 ~= nil)
		if not hasEconHist24 then
			if type(ns.Pricing.HasSnapshotHist24) == "function" then
				local okHas, hasFlag = pcall(ns.Pricing.HasSnapshotHist24, econKey)
				if okHas and hasFlag == true then hasEconHist24 = true end
			end
			if not hasEconHist24 and type(ns.Pricing.GetSnapshotMeta) == "function" then
				local okM, meta = pcall(ns.Pricing.GetSnapshotMeta, econKey)
				if okM and tableValue(meta) and (safeNumber(meta.hist24Count) or 0) > 0 then
					hasEconHist24 = true
				end
			end
		end
		if hist24 then
			local qty24 = nil
			if type(ns.Pricing.GetItemSnapshotQty24) == "function" then
				local okQ24, resQ24 = pcall(ns.Pricing.GetItemSnapshotQty24, itemID, econKey)
				if okQ24 and tableValue(resQ24) and tableValue(resQ24.qtys) then
					qty24 = resQ24
				end
			end
			for h = startHour, curHour do
				if not hourSource[h] then
					local p = safeNumber(hist24.prices[h])
					if p and p > 0 then
						local q24 = qty24 and safeNumber(qty24.qtys[h]) or nil
						local stamp = math.min(now, h * 3600)
						byStamp[stamp] = {
							stamp = stamp,
							price = p,
							qty = (q24 and q24 >= 0) and q24 or nil,
							fromSnapshot = true,
						}
						hourSource[h] = "snapshot"
						snapAdded = snapAdded + 1
					end
				end
			end
		elseif not hasEconHist24 then
			local hourlyPrices, fallbackQty, stripSpec = nil, nil, nil
			if type(ns.Pricing.GetItemHeatStrip24h) == "function" then
				local ok, strip = pcall(ns.Pricing.GetItemHeatStrip24h, itemID, econKey)
				if ok and tableValue(strip) and tableValue(strip.hourly) then
					stripSpec = strip
					hourlyPrices = strip.hourly
					local sQ = safeNumber(strip.avgQty)
					fallbackQty = (sQ and sQ > 0) and sQ or nil
				end
			end
			local resolveDowHour = (type(ns.Pricing.ResolveDowHour) == "function") and ns.Pricing.ResolveDowHour or nil
			local function resolveClockHour(ts, spec)
				if resolveDowHour then
					local okTz, _, hr = pcall(resolveDowHour, ts, spec)
					if okTz and safeNumber(hr) and hr >= 0 and hr <= 23 then
						return hr
					end
				end
				return localClockHour(ts)
			end
			local hmHourly, hmSpec = nil, nil
			local needHeatmap = false
			if not hourlyPrices then
				needHeatmap = true
			else
				for h = startHour, curHour do
					if not hourSource[h] then
						local p = safeNumber(hourlyPrices[resolveClockHour(h * 3600, stripSpec)])
						if not p or p <= 0 then needHeatmap = true; break end
					end
				end
			end
			if needHeatmap and type(ns.Pricing.GetItemHeatmap) == "function" then
				local ok, hm = pcall(ns.Pricing.GetItemHeatmap, itemID, econKey)
				if ok and tableValue(hm) and tableValue(hm.hourly) and hm.fallbackKind ~= "live_snapshots" then
					hmSpec = hm
					hmHourly = hm.hourly
				end
			end
			if hourlyPrices or hmHourly then
				local fallbackSpec = stripSpec or hmSpec
				for h = startHour, curHour do
					if not hourSource[h] then
						local stripHour = resolveClockHour(h * 3600, stripSpec or fallbackSpec)
						local p = hourlyPrices and safeNumber(hourlyPrices[stripHour])
						local q = fallbackQty
						if (not p or p <= 0) and hmHourly then
							local hmHour = hmSpec and resolveClockHour(h * 3600, hmSpec) or stripHour
							local hRec = tableValue(hmHourly[hmHour])
							if hRec then
								p = safeNumber(hRec.avgPrice)
								local hQ = safeNumber(hRec.avgQty)
								if hQ and hQ > 0 then q = hQ end
							end
						end
						if p and p > 0 then
							local stamp = math.min(now, h * 3600)
							byStamp[stamp] = { stamp = stamp, price = p, qty = q, fromSnapshot = true }
							hourSource[h] = "snapshot"
							snapAdded = snapAdded + 1
						end
					end
				end
			end
		end
	end

	local raw = {}
	for _, observation in pairs(byStamp) do raw[#raw + 1] = observation end
	table.sort(raw, function(a, b) return a.stamp < b.stamp end)
	local inRange, point = {}, nil
	local lastLiveObs, lastLivePoint = nil, nil
	for _, observation in ipairs(raw) do
		local hour = math.floor(observation.stamp / 3600)
		if not point or point.h ~= hour then
			point = { h = hour }
			inRange[#inRange + 1] = point
		end
		if not observation.fromSnapshot then
			if lastLiveObs then
				local dt = observation.stamp - lastLiveObs.stamp
				if dt >= 60 and dt <= 43200 then
					local weight = observation.price > lastLiveObs.price and 1
						or (observation.price == lastLiveObs.price and 0.55 or 0.20)
					local dropUnits = math.max(0, lastLiveObs.qty - observation.qty) * weight
					local prevHour = math.floor(lastLiveObs.stamp / 3600)
					if prevHour == hour then
						point.scanUnits = (safeNumber(point.scanUnits) or 0) + dropUnits
						point.scanSeconds = (safeNumber(point.scanSeconds) or 0) + dt
						point.scanPairs = (safeNumber(point.scanPairs) or 0) + 1
					else
						local dtPrev = ((prevHour + 1) * 3600) - lastLiveObs.stamp
						if dtPrev > 0 and lastLivePoint then
							lastLivePoint.scanUnits = (safeNumber(lastLivePoint.scanUnits) or 0) + dropUnits * (dtPrev / dt)
							lastLivePoint.scanSeconds = (safeNumber(lastLivePoint.scanSeconds) or 0) + dtPrev
							lastLivePoint.scanPairs = (safeNumber(lastLivePoint.scanPairs) or 0) + 1
						end
						local dtCur = observation.stamp - (hour * 3600)
						if dtCur > 0 then
							point.scanUnits = (safeNumber(point.scanUnits) or 0) + dropUnits * (dtCur / dt)
							point.scanSeconds = (safeNumber(point.scanSeconds) or 0) + dtCur
							point.scanPairs = (safeNumber(point.scanPairs) or 0) + 1
						end
					end
				end
			end
			lastLiveObs = observation
			lastLivePoint = point
		end
		point.at, point.qty, point.observedPrice = observation.stamp, observation.qty, observation.price
		if observation.price > 0 then point.price = observation.price end
		point.source = observation.fromSnapshot and "snapshot" or hourSource[hour]
	end

	local startPrice, currentPrice
	local priceCount = 0
	for _, hourly in ipairs(inRange) do
		hourly.salesPerDay = hourlyVelocity(hourly)
		hourly.scanUnits, hourly.scanSeconds, hourly.scanPairs = nil, nil, nil
		if hourly.price then
			priceCount = priceCount + 1
			startPrice = startPrice or hourly.price
			currentPrice = hourly.price
		end
	end
	local pct = priceCount >= 2 and (currentPrice - startPrice) / startPrice * 100 or nil
	local direction = "insufficient"
	if pct then direction = pct > 0 and "up" or (pct < 0 and "down" or "flat") end
	local finalSource
	if liveSource and snapAdded > 0 then
		finalSource = "merged"
	elseif liveSource then
		finalSource = liveSource
	elseif snapAdded > 0 then
		finalSource = "snapshot"
	else
		finalSource = "none"
	end
	return { hoursCollected = #inRange, hasFullDay = #inRange >= 24, currentPrice = currentPrice,
		startPrice24h = startPrice, trendPct = pct, direction = direction, points = inRange,
		rawPoints = raw, source = finalSource, startHour = startHour, curHour = curHour }
end

local function recordFrontTier(econKey, itemID, floor, qty, minRemain, stamp, complete)
	if not complete or not MerchantMasterDB then return end
	local db = MerchantMasterDB
	db.ahLotPrev = db.ahLotPrev or {}; db.ahLotPrev[econKey] = db.ahLotPrev[econKey] or {}
	local prev = db.ahLotPrev[econKey][itemID]
	if not readable(prev) or type(prev) ~= "table" or not safeNumber(prev.t) then prev = nil end
	local clears = prev and prev.clears
	if not readable(clears) or type(clears) ~= "table" then clears = {} end
	if prev then
		local dt = stamp-prev.t
		if dt >= 60 and dt <= 43200 and floor and safeNumber(prev.p) and floor > prev.p
			and safeNumber(prev.q) and safeNumber(prev.minRemain) and prev.minRemain > dt+60 then
			clears[#clears+1] = {t=stamp, dt=dt, q=prev.q}
		end
	end
	for i = #clears, 1, -1 do
		local c = clears[i]
		if not readable(c) or type(c) ~= "table" or not safeNumber(c.t) or c.t < stamp-72*3600 then table.remove(clears, i) end
	end
	while #clears > 16 do table.remove(clears, 1) end
	db.ahLotPrev[econKey][itemID] = {t=stamp, p=floor, q=qty, minRemain=minRemain, clears=clears}
end

local EMPTY_LOCAL_VELOCITY = { scanPairs = 0, confidence = "None" }

function MarketScan.GetLocalVelocity(itemID, econKey, nowOverride)
	itemID = safeNumber(itemID)
	if not itemID or itemID <= 0 or not readable(econKey) then return EMPTY_LOCAL_VELOCITY end
	econKey = resolveQueryEconKey(econKey)
	if type(econKey) ~= "string" then return EMPTY_LOCAL_VELOCITY end
	local db = MerchantMasterDB
	local econHist = db and tableValue(db.ahHistory) and tableValue(db.ahHistory[econKey])
	if not econHist then return EMPTY_LOCAL_VELOCITY end
	local ring = MarketScan.ReadHistory(econHist[itemID])
	if not ring then return EMPTY_LOCAL_VELOCITY end
	local result = { scanPairs = 0, confidence = "None" }
	local last = ring[#ring]
	result.latestQty = readable(last) and type(last) == "table" and safeNumber(last.q) or nil
	local now, previous, totalDt, units, spanStart, spanEnd = safeNumber(nowOverride) or safeNumber(time and time()), nil, 0, 0
	if not now then return result end
	for _, r in ipairs(ring) do
		if readable(r) and type(r) == "table" and safeNumber(r.t) and safeNumber(r.p) and safeNumber(r.q)
			and r.t >= now-72*3600 and r.t <= now then
			result.latestQty = r.q
			if previous then
				local dt = r.t-previous.t
				if dt >= 60 and dt <= 43200 then
					local weight = r.p > previous.p and 1 or (r.p == previous.p and 0.55 or 0.20)
					units = units + math.max(0, previous.q-r.q)*weight
					totalDt = totalDt+dt; result.scanPairs = result.scanPairs+1
					spanStart = spanStart or previous.t; spanEnd = r.t
				end
			end
			previous = r
		end
	end
	if result.scanPairs < 2 or not spanStart or spanEnd-spanStart < 900 or totalDt < 900 then
		if spanStart and spanEnd and spanEnd >= spanStart then
			result.spanHours = (spanEnd - spanStart) / 3600
		end
		if result.scanPairs > 0 then result.confidence = "Low" end
		return result
	end
	local prev = db.ahLotPrev and db.ahLotPrev[econKey] and db.ahLotPrev[econKey][itemID]
	local clears = readable(prev) and type(prev) == "table" and prev.clears
	if not readable(clears) or type(clears) ~= "table" then clears = {} end
	local verified, verifiedDt = 0, 0
	for _, c in ipairs(clears) do
		if readable(c) and type(c) == "table" and safeNumber(c.t) and safeNumber(c.dt) and safeNumber(c.q)
			and c.dt >= 60 and c.dt <= 43200 and c.t-c.dt >= spanStart and c.t <= spanEnd then
			verified=verified+c.q; verifiedDt=verifiedDt+c.dt
		end
	end
	-- Verified floor clears may be hidden by new listings; do not count both signals twice.
	result.spanHours = (spanEnd - spanStart) / 3600
	result.clearsPerDay = math.max(units, verified)/math.max(totalDt/86400, verifiedDt/86400, 0.25)
	result.confidence = (verified > 0 and result.scanPairs >= 3 and totalDt >= 21600) and "High" or "Med"
	return result
end

local function itemKeySignature(key)
	if ns.SellerStats then return ns.SellerStats.Key(key) end
	if not readable(key) or type(key) ~= "table" then return nil end
	local id = safeNumber(key.itemID)
	if not id or id == 0 then return nil end
	local rawLvl, rawSuf, rawPet = key.itemLevel, key.itemSuffix, key.battlePetSpeciesID
	if not readable(rawLvl) or not readable(rawSuf) or not readable(rawPet) then return nil end
	local lvl = safeNumber(rawLvl) or 0
	local suf = safeNumber(rawSuf, true) or 0
	local pet = safeNumber(rawPet) or 0
	return string.format("%d:%d:%d:%d", id, lvl, suf, pet), key
end

local function isBaseItemKey(key)
	if not tableValue(key) then return false end
	local itemLevel, itemSuffix, speciesID = key.itemLevel, key.itemSuffix, key.battlePetSpeciesID
	return readable(itemLevel) and readable(itemSuffix) and readable(speciesID)
		and (itemLevel or 0) == 0 and (itemSuffix or 0) == 0 and (speciesID or 0) == 0
end

local function variantMarkers(economy, create)
	local db = tableValue(MerchantMasterDB)
	if not db then return end
	local root = tableValue(db.ahVariants)
	local markers = root and tableValue(root[economy])
	if not markers and create then
		root = root or {}
		markers = {}
		db.ahVariants, root[economy] = root, markers
	end
	return markers
end

local function noteVariant(key, economy)
	if key and not isBaseItemKey(key) then
		local markers = variantMarkers(economy, true)
		if markers then markers[key.itemID] = true end
		return true
	end
end

function MarketScan.HasKnownVariants(itemID, economy)
	local markers = variantMarkers(economy)
	if markers and (markers._unidentified == true or markers[itemID] == true) then return true end
	local sellers = ns.SellerStats
	if not sellers then return false end
	if sellers.HasIncompleteCoverage(itemID, economy) then return true end
	for _, key in ipairs(sellers.GetKeys(itemID, economy)) do
		local _, copy = itemKeySignature(key)
		if copy and not isBaseItemKey(copy) then return true end
	end
	return false
end

function MarketScan.IsAHOpen()
	local rawCAH = _G.C_AuctionHouse
	if rawCAH ~= nil and not readable(rawCAH) then
		return false, false
	end
	local hasModernAH = (tableValue(rawCAH) ~= nil) and true or false
	local ah = _G.AuctionHouseFrame
	if ah ~= nil then
		if not readable(ah) then return false, false end
		if (type(ah) == "table" or type(ah) == "userdata")
			and readable(ah.IsShown) and type(ah.IsShown) == "function" then
			local ok, vis = pcall(ah.IsShown, ah)
			if not ok or not readable(vis) then return false, hasModernAH end
			if vis == true then return true, hasModernAH end
		end
	end
	local af = _G.AuctionFrame
	if af ~= nil then
		if not readable(af) then return false, hasModernAH end
		if (type(af) == "table" or type(af) == "userdata")
			and readable(af.IsShown) and type(af.IsShown) == "function" then
			local ok, vis = pcall(af.IsShown, af)
			if not ok or not readable(vis) then return false, hasModernAH end
			if vis == true then return true, hasModernAH end
		end
	end
	return false, hasModernAH
end

function MarketScan.Initialize(app, context)
	if MarketScan.initialized then return end
	MarketScan.initialized = true
	local L, say = context.labels, context.say
	local missingFor, lookupID = context.missingFor, context.lookupID
	local lotsPrice, lotsFor = context.lotsPrice, context.lotsFor
	local ownedCounts, bagCrates, atAH = context.ownedCounts, context.bagCrates, context.atAH

local marketScan = { economy = nil, partial = false, equipmentOnly = false, armoryEquipmentOnly = false, generation = 0, active = false, internal = false, hooked = false, matched = {}, matchedCount = 0, seenKeys = {}, itemKeys = {}, itemVariants = {}, incompleteItems = {}, page = 0, seen = 0, started = 0, timer = nil }
local bagScan = { queue = {}, quickScopes = {} }
marketScan._stateView = {}
function marketScan.flushAHCloseRefresh()
	marketScan._ahCloseRefreshCoalesce = false
	marketScan._ahCloseRefreshScheduled = false
	if marketScan._ahCloseRefreshPending then
		marketScan._ahCloseRefreshPending = false
		if app.refresh then app.refresh() end
	end
end
function marketScan.requestRefresh()
	if not app.refresh then return end
	if marketScan._ahCloseRefreshCoalesce then
		marketScan._ahCloseRefreshPending = true
		return
	end
	app.refresh()
end
function bagScan.releaseQRChannel()
	if not marketScan.active and (not bagScan.quickScopes or not next(bagScan.quickScopes)) then
		if ns.AHChannel and ns.AHChannel.GetOwner and ns.AHChannel.GetOwner() == "market_scan"
			and ns.AHChannel.GetKind and ns.AHChannel.GetKind() == "quick_refresh" then
			ns.AHChannel.Release("market_scan")
		end
	end
end
function bagScan.notifyCancelledScopes(cancelledScopes)
	if not cancelledScopes then return end
	for i = 1, #cancelledScopes do
		local st = cancelledScopes[i]
		if type(st.onProgress) == "function" then
			pcall(st.onProgress, {
				active = false,
				cancelled = true,
				scopeKey = st.scopeKey,
				done = st.done or 0,
				total = st.total or 0,
				label = st.label or st.scopeKey,
			})
		end
	end
end
function bagScan.buildBaseKey(id)
	local cah = tableValue(C_AuctionHouse)
	local makeKeyFn = cah and readable(cah.MakeItemKey) and type(cah.MakeItemKey) == "function" and cah.MakeItemKey or nil
	local key = nil
	if makeKeyFn then
		local okK, made = pcall(makeKeyFn, id)
		if okK then key = tableValue(made) end
	end
	local sig, fullKey = nil, nil
	if key then
		sig, fullKey = itemKeySignature(key)
	end
	if not fullKey then
		local fallbackKey = { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
		sig, fullKey = itemKeySignature(fallbackKey)
		if not fullKey then fullKey = fallbackKey end
	end
	return sig, fullKey
end
function bagScan.expandKeysForID(id, economy, suppliedList)
	local keys, seenSigs = {}, {}
	local function addKey(rawKey)
		local sig, fullKey = itemKeySignature(rawKey)
		if sig and fullKey and fullKey.itemID == id and not seenSigs[sig] then
			seenSigs[sig] = true
			keys[#keys + 1] = fullKey
		end
	end
	if type(suppliedList) == "table" then
		for i = 1, #suppliedList do
			addKey(suppliedList[i])
		end
	end
	local sellers = ns.SellerStats
	if sellers and type(sellers.GetKeys) == "function" then
		local okG, knownKeys = pcall(sellers.GetKeys, id, economy)
		if okG and type(knownKeys) == "table" then
			for i = 1, #knownKeys do
				addKey(knownKeys[i])
			end
		end
	end
	local baseSig, baseKey = bagScan.buildBaseKey(id)
	if baseSig and baseKey and not seenSigs[baseSig] then
		seenSigs[baseSig] = true
		keys[#keys + 1] = baseKey
	elseif #keys == 0 and baseKey then
		keys[1] = baseKey
	end
	return keys
end
function bagScan.buildBatchJobs(idsList, keysByID, economy, scopeKey, label, maxKeysPerBatch, fallbackDepth, markFirst)
	local cap = math.max(1, math.min(50, maxKeysPerBatch or 50))
	local jobs = {}
	local chunkIDs, chunkKeys, chunkSet, chunkKeysByID = {}, {}, {}, {}
	local function flushChunk()
		if #chunkKeys == 0 then return end
		jobs[#jobs + 1] = {
			item = label,
			economy = economy,
			targets = {},
			orderBookQty = 1,
			maxPages = 4,
			isQuickRefresh = true,
			isQuickRefreshBatch = true,
			quickRefreshScope = scopeKey,
			quickRefreshFirst = (markFirst and #jobs == 0) or nil,
			batchIDs = chunkIDs,
			batchKeys = chunkKeys,
			batchIDSet = chunkSet,
			batchKeysByID = chunkKeysByID,
			fallbackDepth = fallbackDepth or 0,
		}
		chunkIDs, chunkKeys, chunkSet, chunkKeysByID = {}, {}, {}, {}
	end
	for i = 1, #idsList do
		local id = idsList[i]
		local idKeys = (keysByID and keysByID[id]) or {}
		if #idKeys == 0 then
			local _, bk = bagScan.buildBaseKey(id)
			idKeys = { bk }
		end
		if #idKeys <= cap then
			if #chunkKeys + #idKeys > cap and #chunkKeys > 0 then
				flushChunk()
			end
			chunkIDs[#chunkIDs + 1] = id
			chunkSet[id] = true
			chunkKeysByID[id] = idKeys
			for k = 1, #idKeys do
				chunkKeys[#chunkKeys + 1] = idKeys[k]
			end
		else
			flushChunk()
			local totalSlices = math.ceil(#idKeys / cap)
			for sliceIdx = 1, totalSlices do
				local startK = (sliceIdx - 1) * cap + 1
				local endK = math.min(sliceIdx * cap, #idKeys)
				local sliceKeys = {}
				for k = startK, endK do
					sliceKeys[#sliceKeys + 1] = idKeys[k]
				end
				jobs[#jobs + 1] = {
					item = label,
					economy = economy,
					targets = {},
					orderBookQty = 1,
					maxPages = 4,
					isQuickRefresh = true,
					isQuickRefreshBatch = true,
					quickRefreshScope = scopeKey,
					quickRefreshFirst = (markFirst and #jobs == 0) or nil,
					batchIDs = { id },
					batchKeys = sliceKeys,
					batchIDSet = { [id] = true },
					batchKeysByID = { [id] = sliceKeys },
					fallbackDepth = fallbackDepth or 0,
					splitPendingID = (sliceIdx < totalSlices) and id or nil,
					splitFinalID = (sliceIdx == totalSlices) and id or nil,
				}
			end
		end
	end
	flushChunk()
	return jobs
end
local pendingSearchSeq = 0
local wantedDispatch, bagBrowseDispatch

local function invalidatePendingSearch()
	pendingSearchSeq = pendingSearchSeq + 1
	local wanted = app.wanted
	if wanted then wanted.open, wanted.dispatched, wanted.pendingBar = false, nil, nil end
end

-- Live scan feedback for the toolbar status capsule / refresh button (set by the host UI).
local function notifyScanProgress()
	if app.onScanProgress then app.onScanProgress() end
end

local function scanToast(msg, variant, duration)
	local toast = app.ui and app.ui.toast
	if toast and toast.ShowToast then toast.ShowToast(msg, variant, duration) end
end

local function setBuyQuantity(itemID)
	local name = itemID and ns.ItemName(itemID)
	local w = app.wanted
	local matchedWanted = w and w.dispatched and ((w.itemID and w.itemID == itemID) or (name and w.name and w.name:lower() == name:lower()))
	local bagsTabVisible = app.activeTab == "bags" and app.panel and app.panel.IsShown and app.panel:IsShown()
	if not matchedWanted and not bagsTabVisible then return end
	local qty = matchedWanted and w.qty or (name and missingFor(name) or 0)
	if matchedWanted then w.dispatched = nil end
	if not qty or qty <= 0 then return end
	if AuctionHouseFrame and AuctionHouseFrame.TriggerEvent and AuctionHouseFrameMixin and AuctionHouseFrameMixin.Event then
		AuctionHouseFrame:TriggerEvent(AuctionHouseFrameMixin.Event.CommoditiesQuantitySelectionChanged, qty)
	end
end

local function hookBuyFrame()
	local buyFrame = not app.buyHooked and AuctionHouseFrame and AuctionHouseFrame.CommoditiesBuyFrame
	if not buyFrame or not buyFrame.SetItemIDAndPrice then return end
	app.buyHooked = true
	hooksecurefunc(buyFrame, "SetItemIDAndPrice", function(_, itemID)
		C_Timer.After(0, function() setBuyQuantity(itemID) end)
	end)
end

local activeEconomyPrices
local function normalizedSearchName(name)
	if readable(name) and type(name) == "string" then
		return name:match("^%s*(.-)%s*$"):lower()
	end
end

local function isItemSearchName(name)
	local normalized = normalizedSearchName(name)
	return normalized and normalized ~= "" and not normalized:match("^item #%d+")
end

local function itemSearchName(itemID)
	if not safeNumber(itemID) or itemID <= 0 then return nil end
	local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)
	if not isItemSearchName(name) then name = C_Item and C_Item.GetItemInfo and C_Item.GetItemInfo(itemID) end
	if not isItemSearchName(name) then name = GetItemInfo and GetItemInfo(itemID) end
	if isItemSearchName(name) then return name end
	local locale = GetLocale and GetLocale()
	if not locale or locale == "enUS" or locale == "enGB" then name = ns.ItemName(itemID) end
	if isItemSearchName(name) then return name end
	if ns.RequestItemDataLoad then ns.RequestItemDataLoad(itemID) end
end

local function openWanted(updated, addedBatch)
	local chOwner = ns.AHChannel and ns.AHChannel.GetOwner and ns.AHChannel.GetOwner()
	if chOwner == "ah_buy" or chOwner == "ah_undercut" or chOwner == "orderflow_sell"
		or chOwner == "ah_sell" or chOwner == "ah_seller" or chOwner == "sniper" then
		return
	end
	local w = app.wanted
	if not (w and w.open and C_AuctionHouse and C_AuctionHouse.GetBrowseResults) then return end
	local batch
	if updated then
		w.seenRows, w.seenBySig = nil, nil
		batch = tableValue(C_AuctionHouse.GetBrowseResults())
	else
		batch = tableValue(addedBatch)
	end
	if not batch then return end
	w.seenRows, w.seenBySig = w.seenRows or {}, w.seenBySig or {}
	local results, seenBySig, changedRows = w.seenRows, w.seenBySig, {}
	for _, result in ipairs(batch) do
		local signature = itemKeySignature(tableValue(result) and tableValue(result.itemKey))
		local index = signature and seenBySig[signature] or #results + 1
		results[index], changedRows[index] = result, true
		if signature then seenBySig[signature] = index end
	end
	local full = C_AuctionHouse.HasFullBrowseResults and C_AuctionHouse.HasFullBrowseResults()
	if not readable(full) then full = nil end
	if full == false and C_AuctionHouse.RequestMoreBrowseResults and w.requestedAt ~= #results then
		w.requestedAt = #results
		C_AuctionHouse.RequestMoreBrowseResults()
	end

	local totalQty = 0
	local firstResult, bestResult, minPosPrice
	local allQtyValid, allPricesValid, allKeysReadable = true, true, true
	local observedKeys, stockedKeys = {}, {}
	local wantedName = not w.itemID and w.name and w.name:lower()
	local economy = ns.DetectActiveEconomy()
	for index, result in ipairs(results) do
		local key = tableValue(result) and tableValue(result.itemKey)
		local signature, copy = itemKeySignature(key)
		if not signature then allKeysReadable = false end
		local itemID = copy and copy.itemID or key and safeNumber(key.itemID)
		local matches = itemID and itemID == w.itemID
		if matches and w.suffixID and w.suffixID ~= 0 then
			local rSuf = (copy and safeNumber(copy.itemSuffix, true)) or (key and safeNumber(key.itemSuffix, true)) or 0
			matches = (rSuf == w.suffixID)
		end
		if wantedName and signature then
			local info = C_AuctionHouse.GetItemKeyInfo and tableValue(C_AuctionHouse.GetItemKeyInfo(key))
			local name = info and info.itemName
			if not isItemSearchName(name) then name = itemSearchName(itemID) end
			matches = readable(name) and type(name) == "string" and name:lower() == wantedName
		end
		if matches then
			local price, qty = safeNumber(result.minPrice), safeNumber(result.totalQuantity)
			if signature then
				local variant = noteVariant(copy, economy)
				if changedRows[index] and qty and qty > 0 then stockedKeys[signature] = variant == true end
				observedKeys[signature] = copy
				firstResult = firstResult or result
			end
			if qty then totalQty = totalQty + qty else allQtyValid = false end
			if not signature or (qty == 0 and price and price > 0) then allQtyValid = false end
			if price and price > 0 and qty and qty > 0 then
				if signature and (not minPosPrice or price < minPosPrice) then minPosPrice, bestResult = price, result end
			elseif not price then
				allPricesValid = false
			end
		end
	end
	local selected = bestResult or firstResult
	local targetID = w.itemID or (selected and selected.itemKey.itemID)
	local unrestricted = w.unrestricted and targetID and not w.suffixID
		and normalizedSearchName(w.name) == normalizedSearchName(itemSearchName(targetID))
	local completeKeys = full == true and allKeysReadable
	local absent = totalQty == 0
	local confirmed = completeKeys and allQtyValid and allPricesValid and safeNumber(totalQty)
	if confirmed then w.open = false end
	if ns.SellerStats then
		local suppressSellers = confirmed and unrestricted and w.itemID and ns.RecipeStats and ns.RecipeStats.Invalidate or nil
		if suppressSellers then
			ns.RecipeStats.Invalidate = function(reason, ids)
				if reason == "sellers" then return end
				return suppressSellers(reason, ids)
			end
		end
		local ok = pcall(function()
			if targetID and not (completeKeys and unrestricted) then
				ns.SellerStats.NoteIncompleteCoverage(targetID, economy)
			end
			if next(observedKeys) then ns.SellerStats.MergeBrowseKeys(economy, observedKeys, stockedKeys) end
		end)
		if suppressSellers then ns.RecipeStats.Invalidate = suppressSellers end
		if not ok then
			-- Never re-throw inside event/timer callbacks
		end
	end
	if confirmed and unrestricted and w.itemID then
		local activeEcon = ns.DetectActiveEconomy()
		MarketScan.RecordLiveItemPrice(w.itemID, minPosPrice, totalQty, {
			itemWide = true,
			recordHistory = true,
			deferInvalidate = false,
		})
		if ns.ConsoleEngine and ns.ConsoleEngine.RecordAHScan then
			ns.ConsoleEngine.RecordAHScan("single", { itemID = w.itemID, economy = activeEcon })
		end
		if app.scheduleRecipeRefresh then app.scheduleRecipeRefresh() end
	end
	if selected and AuctionHouseFrame and AuctionHouseFrame.SelectBrowseResult then
		AuctionHouseFrame:SelectBrowseResult(selected)
	end
end

local function resetModernFilters(ah)
	local bar = ah and ah.SearchBar
	if not bar then return end
	local filter = bar.FilterButton
	if bar.ResetFilters then
		bar:ResetFilters()
	elseif filter and filter.Reset then
		filter:Reset()
	elseif filter and filter.ClearFiltersButton and filter.ClearFiltersButton:IsShown() then
		filter.ClearFiltersButton:Click()
	end
	if ah.CategoriesList and ah.CategoriesList.SetSelectedCategory then
		ah.CategoriesList:SetSelectedCategory(nil)
	end
end

local function resetClassicFilters()
	if AuctionFrameBrowse_Reset and BrowseResetButton then
		AuctionFrameBrowse_Reset(BrowseResetButton)
		return
	end
	if BrowseMinLevel then BrowseMinLevel:SetText("") end
	if BrowseMaxLevel then BrowseMaxLevel:SetText("") end
	if IsUsableCheckButton then IsUsableCheckButton:SetChecked(false) end
	if BrowseDropDown and UIDropDownMenu_SetSelectedValue then
		UIDropDownMenu_SetSelectedValue(BrowseDropDown, -1)
	end
end

activeEconomyPrices = function()
	local activeEcon = ns.DetectActiveEconomy()
	if MerchantMasterDB then
		MerchantMasterDB.ahPrices = MerchantMasterDB.ahPrices or {}
		MerchantMasterDB.ahPrices[activeEcon] = MerchantMasterDB.ahPrices[activeEcon] or {}
		app.ahPrices = MerchantMasterDB.ahPrices[activeEcon]
		ns.ahPrices = app.ahPrices
	end
	return app.ahPrices, activeEcon
end

function MarketScan.RecordLiveItemPrice(itemID, price, qty, opts)
	local id = safeNumber(itemID)
	if not id or id <= 0 then return false end
	id = math.floor(id)
	local ahTbl, activeEcon = activeEconomyPrices()
	if not ahTbl then return false end
	opts = tableValue(opts)
	local stamp = (opts and safeNumber(opts.stamp)) or time()
	local rawQty = safeNumber(qty) or 0
	local q = math.max(0, math.floor(rawQty))
	local rawP = safeNumber(price)
	local minP = (rawP and rawP > 0 and q > 0) and math.max(1, math.floor(rawP + 0.5)) or nil
	local isAbsent = (q == 0)
	local prev = tableValue(ahTbl[id])
	local prevLast, prevLastAt = lastPositiveQuote(prev)
	local itemWide
	if opts and opts.itemWide ~= nil then
		itemWide = (opts.itemWide == true)
	else
		itemWide = (prev and prev.itemWide == true) or false
	end
	if isAbsent and (not itemWide) then
		return false
	end
	local clearLots = not (opts and opts.clearLots == false)
	if clearLots and MerchantMasterDB and MerchantMasterDB.ahLots and MerchantMasterDB.ahLots[activeEcon] then
		local oldLots = tableValue(MerchantMasterDB.ahLots[activeEcon][id])
		local oldAt = oldLots and safeNumber(oldLots.at) or nil
		if oldLots and (not oldAt or oldAt < stamp
			or (oldAt == stamp and (type(prev) ~= "table" or prev.price ~= minP or prev.qty ~= q or prev.absent ~= isAbsent))) then
			MerchantMasterDB.ahLots[activeEcon][id] = nil
		end
	end
	local changed = (type(prev) ~= "table"
		or prev.price ~= minP
		or prev.qty ~= q
		or prev.absent ~= isAbsent
		or prev.itemWide ~= itemWide
		or not prev.at
		or stamp - prev.at > 1800
		or stamp < prev.at)
	if not changed and ns.QueryLocalSnapshot then
		local _, srec = ns.QueryLocalSnapshot(id, activeEcon)
		local snapAt = srec and safeNumber(srec.updatedAt) or 0
		if snapAt > 0 and prev and safeNumber(prev.at) and prev.at <= snapAt and stamp > snapAt then
			changed = true
		end
	end
	if type(prev) == "table" then
		prev.price = minP
		prev.lastPrice = minP or prevLast
		prev.lastAt = minP and stamp or prevLastAt
		prev.qty = q
		prev.absent = isAbsent
		prev.at = stamp
		prev.itemWide = itemWide
	else
		ahTbl[id] = {
			price = minP,
			lastPrice = minP or prevLast,
			lastAt = minP and stamp or prevLastAt,
			qty = q,
			absent = isAbsent,
			at = stamp,
			itemWide = itemWide,
		}
	end
	if opts and opts.recordHistory == true and itemWide == true then
		recordHistorySnapshot(activeEcon, id, minP or 0, q, stamp)
	end
	if changed and not (opts and opts.deferInvalidate == true) then
		local changedIDs = { [id] = true }
		if ns.InvalidateItemPrices then ns.InvalidateItemPrices(changedIDs)
		elseif ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
		if app.invalidateRecipeStats then app.invalidateRecipeStats("items", changedIDs) end
	end
	return changed
end

local function savePartialMarketMatches()
	if marketScan.unknownItem then return end
	local ahTbl = activeEconomyPrices()
	if not ahTbl then return end
	local stamp = time()
	local changedIDs = {}
	for id, entry in pairs(marketScan.matched) do
		local existing = tableValue(ahTbl[id])
		if not entry.incomplete and safeNumber(entry.qty) and entry.qty > 0
			and safeNumber(entry.minPrice) and entry.minPrice > 0
			and (not existing or not existing.at or existing.at < stamp) then
			if MarketScan.RecordLiveItemPrice(id, entry.minPrice, entry.qty, {
				stamp = stamp,
				itemWide = (existing and existing.itemWide == true) or false,
				deferInvalidate = true,
			}) then
				changedIDs[id] = true
			end
		end
	end
	if next(changedIDs) then
		if ns.InvalidateItemPrices then ns.InvalidateItemPrices(changedIDs)
		elseif ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
		if app.invalidateRecipeStats then app.invalidateRecipeStats("items", changedIDs) end
	end
end

function app.cancelMarketScan(savePartial)
	if not marketScan.active then return end
	local econ = marketScan.economy
	local isEquipmentOnly = (marketScan.equipmentOnly == true)
	local isArmoryOnly = (marketScan.armoryEquipmentOnly == true)
	marketScan.partial = savePartial and true or false
	if savePartial and not isEquipmentOnly and not isArmoryOnly and ns.DetectActiveEconomy() == econ then
		savePartialMarketMatches()
		if ns.ConsoleEngine and ns.ConsoleEngine.RecordAHScan then
			ns.ConsoleEngine.RecordAHScan("partial", { economy = econ, items = 0, at = time() })
		end
	end
	if not isEquipmentOnly and not isArmoryOnly and ns.SellerStats and (marketScan.unknownItem or next(marketScan.incompleteItems)) then
		ns.SellerStats.RecordBrowse(econ, marketScan.itemKeys, false, marketScan.incompleteItems)
	end
	marketScan.active = false
	marketScan.equipmentOnly = false
	marketScan.armoryEquipmentOnly = false
	marketScan.onReady = nil
	marketScan.wedgeSince = nil
	if marketScan.timer then
		marketScan.timer:Cancel()
		marketScan.timer = nil
	end
	if ns.AHChannel and ns.AHChannel.Release then
		ns.AHChannel.Release("market_scan")
	end
	if econ and ns.ArmoryDB and type(ns.ArmoryDB.FinishBrowseScan) == "function" then
		app._inArmoryBrowseFinish = true
		pcall(ns.ArmoryDB.FinishBrowseScan, econ, true)
		app._inArmoryBrowseFinish = false
	end
	if app.ui and app.ui.statusText then
		app.ui.statusText:SetText("")
	end
	marketScan.requestRefresh()
	notifyScanProgress()
	if not isArmoryOnly and ns.SniperEngine and type(ns.SniperEngine.OnBrowseScanCancelled) == "function" then
		pcall(ns.SniperEngine.OnBrowseScanCancelled, econ, marketScan.partial)
	end
end

if ns.AHChannel and ns.AHChannel._SetBrowsePreemptor then
	ns.AHChannel._SetBrowsePreemptor(function()
		if marketScan.active then
			app.cancelMarketScan(false)
		end
		if MarketScan.CancelQuickRefresh and bagScan.quickScopes and next(bagScan.quickScopes) ~= nil then
			MarketScan.CancelQuickRefresh()
		end
		if (bagScan.job or #(bagScan.queue or {}) > 0) and app.cancelOrderBookScan then
			app.cancelOrderBookScan()
		end
	end)
end

function app.multiSearchBuyer(titleOrTerms, maybeRows)
	invalidatePendingSearch()
	local hasExplicitTitle = readable(titleOrTerms) and (type(titleOrTerms) == "string")
	local caller = (hasExplicitTitle and titleOrTerms ~= "") and titleOrTerms or ADDON
	local rawList = tableValue(hasExplicitTitle and maybeRows or titleOrTerms)
	if not rawList or #rawList == 0 then return false end

	local cartTerms = {}
	local firstRow = nil
	for _, rawEntry in ipairs(rawList) do
		local entry = tableValue(rawEntry)
		if entry then
			local eid = safeNumber(entry.itemID)
			if not (eid and eid > 0 and eid == math.floor(eid)) then eid = nil end
			local rawS = (readable(entry.searchString) and type(entry.searchString) == "string") and entry.searchString
				or ((readable(entry.name) and type(entry.name) == "string") and entry.name or nil)
			local s = (eid and itemSearchName(eid)) or rawS
			local q = safeNumber(entry.quantity) or safeNumber(entry.qty) or 0
			if isItemSearchName(s) then
				if not firstRow then
					firstRow = { name = s, qty = q > 0 and q or nil, itemID = eid }
				end
				cartTerms[#cartTerms + 1] = {
					searchString = s,
					isExact = (not readable(entry.isExact)) or (entry.isExact ~= false),
					quantity = q > 0 and math.floor(q + 0.5) or 1,
					itemID = eid,
					unitPrice = safeNumber(entry.unitPrice) or safeNumber(entry.ahUnitPrice),
					maxBuyUnit = safeNumber(entry.maxBuyUnit),
					breakEvenUnit = safeNumber(entry.breakEvenUnit),
					provenance = tableValue(entry.provenance) or {},
				}
			end
		elseif readable(rawEntry) and isItemSearchName(rawEntry) then
			if not firstRow then firstRow = { name = rawEntry } end
			cartTerms[#cartTerms + 1] = { searchString = rawEntry, isExact = true, quantity = 1 }
		end
	end
	if #cartTerms == 0 then return false end

	if app.openCartBuyer then
		return app.openCartBuyer(cartTerms, hasExplicitTitle and caller or nil)
	end
	if MarketScan.CartBuyer and MarketScan.CartBuyer.LoadTerms then
		MarketScan.CartBuyer.LoadTerms(cartTerms, hasExplicitTitle and caller or nil)
		return true
	end
	if atAH() and firstRow then
		return app.searchAH(firstRow.name, firstRow.qty, firstRow.itemID)
	end
	if hasExplicitTitle then
		say(L.openAH)
	end
	return false
end

local function mergeProvenanceEntry(list, qty, subCraftName, targetName, sourceKind, sourceLabel, subCraftItemID, targetItemID, subCraftProf)
	if type(list) ~= "table" then return end
	local tName = (type(targetName) == "string" and targetName ~= "") and targetName or "Shopping List"
	local sName = (type(subCraftName) == "string" and subCraftName ~= "") and subCraftName or nil
	local sKind = (type(sourceKind) == "string" and sourceKind ~= "") and sourceKind or "shopping"
	local sLabel = (type(sourceLabel) == "string" and sourceLabel ~= "") and sourceLabel or "Shopping"
	local sID = safeNumber(subCraftItemID)
	if (not sID or sID <= 0) and sName and lookupID then sID = safeNumber(lookupID(sName)) end
	local tID = safeNumber(targetItemID)
	if (not tID or tID <= 0) and tName and lookupID then tID = safeNumber(lookupID(tName)) end
	local sProf = (type(subCraftProf) == "string" and subCraftProf ~= "") and subCraftProf or nil
	local addQty = math.max(1, math.floor((tonumber(qty) or 1) + 0.5))
	for _, p in ipairs(list) do
		if p.targetName == tName and p.subCraftName == sName and p.sourceKind == sKind then
			p.qty = (tonumber(p.qty) or 0) + addQty
			if (not p.sourceLabel or p.sourceLabel == "Shopping") and sLabel ~= "Shopping" then
				p.sourceLabel = sLabel
			end
			if (not p.subCraftItemID or p.subCraftItemID <= 0) and sID and sID > 0 then p.subCraftItemID = sID end
			if (not p.targetItemID or p.targetItemID <= 0) and tID and tID > 0 then p.targetItemID = tID end
			if not p.subCraftProf and sProf then p.subCraftProf = sProf end
			return
		end
	end
	list[#list + 1] = {
		qty = addQty,
		subCraftName = sName,
		subCraftItemID = (sID and sID > 0) and sID or nil,
		subCraftProf = sProf,
		targetName = tName,
		targetItemID = (tID and tID > 0) and tID or nil,
		sourceKind = sKind,
		sourceLabel = sLabel,
	}
end

function app.sendShoppingRowsToBuyer(rows, callerLabel)
	if MarketScan.OrderFlow and app.enterOrderFlowMode then
		local cartSig = (app.getOrderFlowCartSignature and app.getOrderFlowCartSignature()) or nil
		local ofEnv = MarketScan.OrderFlow.GetState().env
		local reused = MarketScan.OrderFlow.HasActiveSessionForSig and MarketScan.OrderFlow.HasActiveSessionForSig(cartSig)
		local counts
		if not reused then
			local curOfState = MarketScan.OrderFlow.GetState and MarketScan.OrderFlow.GetState() or nil
			local prevSig = curOfState and curOfState.cartSig
			local prevDone = (MarketScan.OrderFlow.IsCraftCycleComplete and MarketScan.OrderFlow.IsCraftCycleComplete())
				or (MarketScan.OrderFlow.IsPipelineComplete and MarketScan.OrderFlow.IsPipelineComplete())
				or false
			local canPreserve = (not prevDone) and (type(cartSig) == "string" and cartSig ~= ""
				and type(prevSig) == "string" and prevSig ~= "")
			local ownedMode = (app.getShoppingOwnedMode and app.getShoppingOwnedMode())
				or ((MerchantMasterDB and MerchantMasterDB.craftOrderDeductOwned == true) and "all" or "none")
			counts = MarketScan.OrderFlow.LoadFromShoppingRows(rows, {
				title = callerLabel,
				ownershipProvider = app.getItemOwnershipBreakdown,
				includeAlts = (ownedMode == "all"),
				preserveProgress = canPreserve,
				cartSig = cartSig,
			})
		else
			local pipe = MarketScan.OrderFlow.GetPipelineSummary and MarketScan.OrderFlow.GetPipelineSummary() or {}
			counts = { ah = 0, collect = 0, vendor = 0, craft = 0 }
			for _, s in ipairs(pipe) do counts[s.key] = s.total or 0 end
		end
		local totalAny = (counts.ah or 0) + (counts.collect or 0) + (counts.vendor or 0) + (counts.craft or 0)
		if totalAny <= 0 then
			say("No actionable items needed in this shopping list.")
			return false
		end
		local stAH = MarketScan.OrderFlow.GetStageStats and MarketScan.OrderFlow.GetStageStats("ah")
		local stCol = MarketScan.OrderFlow.GetStageStats and MarketScan.OrderFlow.GetStageStats("collect")
		local stVen = MarketScan.OrderFlow.GetStageStats and MarketScan.OrderFlow.GetStageStats("vendor")
		local stCr = MarketScan.OrderFlow.GetStageStats and MarketScan.OrderFlow.GetStageStats("craft")
		local initialStage
		if atAH() and stAH and not stAH.empty and not stAH.complete then
			initialStage = "ah"
		elseif ofEnv and (ofEnv.atBank or ofEnv.atMail) and stCol and not stCol.empty and (stCol.actionableRemaining or 0) > 0 then
			initialStage = "collect"
		elseif ofEnv and ofEnv.atVendor and stVen and not stVen.empty and not stVen.complete then
			initialStage = "vendor"
		elseif reused then
			local curSt = MarketScan.OrderFlow.GetActiveStage and MarketScan.OrderFlow.GetActiveStage() or "ah"
			local curStats = MarketScan.OrderFlow.GetStageStats and MarketScan.OrderFlow.GetStageStats(curSt)
			if curStats and not curStats.empty and not curStats.complete then
				initialStage = curSt
			else
				initialStage = (stAH and not stAH.empty and not stAH.complete and "ah")
					or (stCol and not stCol.empty and (stCol.actionableRemaining or 0) > 0 and "collect")
					or (stVen and not stVen.empty and not stVen.complete and "vendor")
					or (stCr and not stCr.empty and not stCr.complete and "craft")
					or curSt
			end
		else
			initialStage = (counts.ah or 0) > 0 and "ah"
				or ((stCol and not stCol.empty and (stCol.actionableRemaining or 0) > 0) and "collect")
				or ((counts.vendor or 0) > 0 and "vendor")
				or ((counts.collect or 0) > 0 and "collect")
				or "craft"
		end
		local prevStageBefore = MarketScan.OrderFlow.GetActiveStage and MarketScan.OrderFlow.GetActiveStage() or nil
		MarketScan.OrderFlow.SetActiveStage(initialStage)
		return app.enterOrderFlowMode(initialStage, prevStageBefore)
	end
	local terms = {}
	local termByKey = {}
	local cartMetaByKey = {}
	local mainItemByGroup = {}
	local subItemByGroup = {}
	local subProfByGroup = {}
	for _, row in ipairs(rows or {}) do
		if row.isMainRow and row.mainGroupKey and safeNumber(row.itemID) then
			mainItemByGroup[row.mainGroupKey] = safeNumber(row.itemID)
		elseif row.isSubBranchRoot and row.subGroupKey then
			if safeNumber(row.itemID) then subItemByGroup[row.subGroupKey] = safeNumber(row.itemID) end
			if type(row.craftProf) == "string" and row.craftProf ~= "" then subProfByGroup[row.subGroupKey] = row.craftProf
			elseif type(row.prof) == "string" and row.prof ~= "" then subProfByGroup[row.subGroupKey] = row.prof end
		end
	end
	for _, row in ipairs(rows or {}) do
		if not row.isMainRow and not row.makeMyself and not row.isVendor and row.qty and row.qty > 0 then
			local key = row.itemID or row.name
			local rowUnit = safeNumber(row.ahUnitPrice) or safeNumber(row.ahUnit) or safeNumber(row.unitPrice)
			if (not rowUnit or rowUnit <= 0) and safeNumber(row.lineCost) and row.lineCost > 0 and row.qty > 0 then
				rowUnit = math.floor(row.lineCost / row.qty + 0.5)
			end
			local existing = key and termByKey[key] or nil
			if existing then
				existing.quantity = existing.quantity + row.qty
				local meta = key and cartMetaByKey[key]
				if meta then
					if rowUnit and rowUnit > 0 then
						meta.costSum = meta.costSum + rowUnit * row.qty
						meta.pricedQty = meta.pricedQty + row.qty
					end
					local rCap = tonumber(row.maxBuyUnit)
					if rCap and rCap > 0 then
						meta.maxBuyUnit = (meta.maxBuyUnit and meta.maxBuyUnit > 0) and math.min(meta.maxBuyUnit, rCap) or rCap
					end
					local rBE = tonumber(row.breakEvenUnit)
					if rBE and rBE > 0 then
						meta.breakEvenUnit = (meta.breakEvenUnit and meta.breakEvenUnit > 0) and math.min(meta.breakEvenUnit, rBE) or rBE
					end
				end
			else
				local term = { searchString = row.name, isExact = true, quantity = row.qty, itemID = row.itemID }
				terms[#terms + 1] = term
				if key then
					termByKey[key] = term
					local rCap = tonumber(row.maxBuyUnit)
					local rBE = tonumber(row.breakEvenUnit)
					cartMetaByKey[key] = {
						costSum = (rowUnit and rowUnit > 0) and (rowUnit * row.qty) or 0,
						pricedQty = (rowUnit and rowUnit > 0) and row.qty or 0,
						maxBuyUnit = (rCap and rCap > 0) and rCap or nil,
						breakEvenUnit = (rBE and rBE > 0) and rBE or nil,
						provenance = {},
					}
				end
			end
			local meta = key and cartMetaByKey[key]
			if meta and meta.provenance then
				local grpMainID = row.mainGroupKey and mainItemByGroup[row.mainGroupKey] or row.targetItemID
				local grpSubID = (row.isSubRow and row.subGroupKey and subItemByGroup[row.subGroupKey]) or row.subCraftItemID
				local grpSubProf = (row.isSubRow and row.subGroupKey and subProfByGroup[row.subGroupKey]) or row.subCraftProf
				if type(row.provenance) == "table" and #row.provenance > 0 then
					for _, p in ipairs(row.provenance) do
						if type(p) == "table" then
							mergeProvenanceEntry(
								meta.provenance,
								p.qty or row.qty,
								p.subCraftName,
								p.targetName or callerLabel or "Shopping List",
								p.sourceKind or row.sourceKind or "shopping",
								p.sourceLabel or row.sourceLabel or "Shopping",
								p.subCraftItemID or grpSubID,
								p.targetItemID or grpMainID,
								p.subCraftProf or grpSubProf
							)
						end
					end
				else
					local subCraftName = (row.isSubRow and row.parentSubName) or row.subCraftName or nil
					local targetName = (type(row.categoryName) == "string" and row.categoryName ~= "" and row.categoryName)
						or (type(row.targetName) == "string" and row.targetName ~= "" and row.targetName)
						or callerLabel
						or "Shopping List"
					mergeProvenanceEntry(
						meta.provenance,
						row.qty,
						subCraftName,
						targetName,
						row.sourceKind or "shopping",
						row.sourceLabel or "Shopping",
						grpSubID,
						grpMainID,
						grpSubProf
					)
				end
			end
		end
	end
	if #terms == 0 then
		say("No Auction House items needed in this shopping list.")
		return false
	end
	if app.openCartBuyer then
		local cartTerms = {}
		for _, t in ipairs(terms) do
			local key = t.itemID or t.searchString
			local meta = key and cartMetaByKey[key]
			local targetUnit = (meta and meta.pricedQty > 0) and math.floor(meta.costSum / meta.pricedQty + 0.5) or nil
			cartTerms[#cartTerms + 1] = {
				searchString = t.searchString,
				isExact = t.isExact,
				quantity = t.quantity,
				itemID = t.itemID,
				unitPrice = targetUnit,
				maxBuyUnit = meta and meta.maxBuyUnit or nil,
				breakEvenUnit = meta and meta.breakEvenUnit or nil,
				provenance = meta and meta.provenance or {},
			}
		end
		return app.openCartBuyer(cartTerms, callerLabel)
	end
	local firstTerm = terms[1]
	if firstTerm then
		return app.searchAH(firstTerm.searchString, firstTerm.quantity, firstTerm.itemID)
	end
	return false
end

local function unrestrictedBrowse(query)
	for _, field in ipairs({"itemClassFilters", "filters"}) do
		local value = query[field]
		if not readable(value) or (value ~= nil and (type(value) ~= "table" or next(value))) then
			return false
		end
	end
	for _, field in ipairs({"minLevel", "maxLevel"}) do
		local value = query[field]
		if not readable(value) or (value ~= nil and value ~= 0) then return false end
	end
	local sorts = query.sorts
	if not readable(sorts) then return false end
	if sorts ~= nil then
		if type(sorts) ~= "table" then return false end
		for _, sort in pairs(sorts) do
			if not tableValue(sort) or not readable(sort.sortOrder) or not readable(sort.reverseSort) then
				return false
			end
		end
	end
	return true
end

local function ensureMarketScanHooks()
	if not tableValue(C_AuctionHouse) or marketScan.hooked == C_AuctionHouse or not hooksecurefunc then return end
	marketScan.hooked = C_AuctionHouse
	for _, fnName in ipairs({ "SendBrowseQuery", "SearchForItemKeys", "SearchForFavorites", "ReplicateItems" }) do
		if readable(C_AuctionHouse[fnName]) and type(C_AuctionHouse[fnName]) == "function" then
			local isBrowse = fnName == "SendBrowseQuery"
			local isItemKeys = fnName == "SearchForItemKeys"
			hooksecurefunc(C_AuctionHouse, fnName, function(query)
				local job = bagScan.job
				local isOwnBagBrowse = isBrowse and bagBrowseDispatch ~= nil and readable(query) and query == bagBrowseDispatch
				local isOwnBagItemKeys = isItemKeys and bagScan.itemKeysDispatch ~= nil and readable(query) and query == bagScan.itemKeysDispatch
				if fnName ~= "ReplicateItems" and job and job.browseToken
					and not isOwnBagBrowse and not isOwnBagItemKeys then
					job.browseToken, job.answered, job.browseRows = nil, nil, nil
				end
				if isBrowse and wantedDispatch and app.wanted == wantedDispatch then
					local browseQuery = tableValue(query)
					local searchName = browseQuery and normalizedSearchName(browseQuery.searchString)
					if not searchName or searchName ~= normalizedSearchName(wantedDispatch.name) then
						wantedDispatch.open, wantedDispatch.dispatched = false, false
						app.wanted = nil
						return
					end
					wantedDispatch.open, wantedDispatch.dispatched = true, true
					local scopeReadable, unrestricted = pcall(unrestrictedBrowse, browseQuery)
					wantedDispatch.unrestricted = scopeReadable and unrestricted
				elseif not marketScan.internal and not isOwnBagItemKeys then
					invalidatePendingSearch()
					if marketScan.active then app.cancelMarketScan(false) end
				end
			end)
		end
	end
end

local function sendWantedWhenReady(wanted, bar)
	if ns.AHChannel and ns.AHChannel.IsBusy and ns.AHChannel.IsBusy("cart_buyer") then
		wanted.pendingBar = nil
		wanted.open = false
		return
	end
	if C_AuctionHouse and C_AuctionHouse.IsThrottledMessageSystemReady and not C_AuctionHouse.IsThrottledMessageSystemReady() then
		wanted.pendingBar = bar
		return
	end
	wanted.pendingBar = nil
	wantedDispatch = wanted
	local ok = pcall(bar.StartSearch, bar)
	wantedDispatch = nil
	if not ok then
		wanted.open = false
		return false
	end
end

function app.searchAH(name, qty, itemID, opts)
	if InCombatLockdown and InCombatLockdown() then
		return false, "combat"
	end
	local chOwner = ns.AHChannel and ns.AHChannel.GetOwner and ns.AHChannel.GetOwner()
	if chOwner ~= nil and chOwner ~= "cart_buyer" and chOwner ~= "market_scan" then
		return false, "busy"
	end
	invalidatePendingSearch()
	opts = readable(opts) and type(opts) == "table" and opts or nil
	local fromArmory = (opts and opts.fromArmory == true) and true or false
	local rawSuffix = opts and safeNumber(opts.suffixID, true)
	local suffixID = rawSuffix and math.floor(rawSuffix) or 0
	local fallbackName = (opts and readable(opts.fallbackName) and type(opts.fallbackName) == "string") and opts.fallbackName or nil
	local origName = (readable(name) and type(name) == "string") and name or nil
	if fromArmory then
		local modernOpen = AuctionHouseFrame and AuctionHouseFrame:IsShown() and AuctionHouseFrame.SearchBar
			and (AuctionHouseFrame.SearchBar.SetSearchText or AuctionHouseFrame.SearchBar.SearchBox)
		local classicOpen = AuctionFrame and AuctionFrame:IsShown() and BrowseName
		if not modernOpen and not classicOpen then
			return false, "ah_closed"
		end
		if suffixID ~= 0 then
			local suffixed = (isItemSearchName(origName) and origName)
				or (isItemSearchName(fallbackName) and fallbackName)
				or nil
			if not suffixed and itemID then
				local base = itemSearchName(itemID)
				if base and ns.ArmoryData and type(ns.ArmoryData.IsLoaded) == "function" and ns.ArmoryData.IsLoaded()
					and type(ns.ArmoryData.GetSuffixName) == "function" then
					local sfx = ns.ArmoryData.GetSuffixName(suffixID)
					if type(sfx) == "string" and sfx ~= "" and not base:find(sfx, 1, true) then
						suffixed = base .. " " .. sfx
					end
				end
				suffixed = suffixed or base
			end
			name = suffixed
		else
			local resolved = itemID and itemSearchName(itemID) or nil
			name = (isItemSearchName(resolved) and resolved)
				or (isItemSearchName(fallbackName) and fallbackName)
				or origName
		end
	elseif itemID then
		name = itemSearchName(itemID)
	end
	if not isItemSearchName(name) then return false end
	app.cancelMarketScan(false)
	local wanted = { name = name, qty = qty, itemID = itemID, suffixID = (suffixID ~= 0) and suffixID or nil, open = false }
	app.wanted = wanted
	if app.markCurrent then app.markCurrent() end
	if AuctionHouseFrame and AuctionHouseFrame:IsShown() then
		if AuctionHouseFrame.SetDisplayMode and AuctionHouseFrameDisplayMode then
			AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy)
		end
		resetModernFilters(AuctionHouseFrame)
		local bar = AuctionHouseFrame.SearchBar
		if bar and (bar.SetSearchText or bar.SearchBox) then
			ensureMarketScanHooks()
			if bar.SetSearchText then bar:SetSearchText(name) else bar.SearchBox:SetText(name) end
			if opts and opts.coalesce and C_Timer and C_Timer.After then
				local token = pendingSearchSeq
				local frame = AuctionHouseFrame
				C_Timer.After(0.18, function()
					if token ~= pendingSearchSeq or marketScan.active or bagScan.job then return end
					if AuctionHouseFrame ~= frame or not frame:IsShown() then return end
					sendWantedWhenReady(wanted, bar)
				end)
			else
				sendWantedWhenReady(wanted, bar)
			end
			if AuctionHouseFrame.Raise and (fromArmory or not (app.panel and app.panel:IsShown() and app.activeTab ~= "bags")) then AuctionHouseFrame:Raise() end
			return true
		end
	end
	if AuctionFrame and AuctionFrame:IsShown() and BrowseName then
		if AuctionFrameTab1 and PanelTemplates_GetSelectedTab(AuctionFrame) ~= 1 then
			AuctionFrameTab1:Click()
		end
		resetClassicFilters()
		BrowseName:SetText(name)
		AuctionFrameBrowse_Search()
		if AuctionFrame.Raise and fromArmory then AuctionFrame:Raise() end
		return true
	end
	if not (opts and (opts.silentNoAH or fromArmory)) then say(L.openAH) end
	return false, fromArmory and "ah_closed" or nil
end

local function armMarketTimeout()
	if marketScan.timer then marketScan.timer:Cancel() end
	if not (C_Timer and C_Timer.NewTimer) then return end
	marketScan.timer = C_Timer.NewTimer(15, function()
		if marketScan.active then
			app.cancelMarketScan(true)
			say(L.noAnswer)
		end
	end)
end

MarketScan.WEDGE_VALVE_SECONDS = 10

local function sendWhenAHReady(fn)
	if not marketScan.active then return end
	local cah = tableValue(C_AuctionHouse)
	local readyFn = cah and readable(cah.IsThrottledMessageSystemReady)
		and type(cah.IsThrottledMessageSystemReady) == "function" and cah.IsThrottledMessageSystemReady or nil
	local ahReady = true
	if readyFn then
		local okR, rVal = pcall(readyFn)
		ahReady = (okR and readable(rVal) and rVal and true or false)
	end
	local now = GetTime and GetTime() or 0
	if not ahReady then
		if not marketScan.wedgeSince or now < marketScan.wedgeSince then
			marketScan.wedgeSince = now
		elseif (now - marketScan.wedgeSince) >= (MarketScan.WEDGE_VALVE_SECONDS or 10) then
			ahReady = true
		end
	else
		marketScan.wedgeSince = nil
	end
	if ahReady then
		marketScan.wedgeSince = nil
		armMarketTimeout()
		marketScan.internal = true
		local ok, err = pcall(fn)
		marketScan.internal = false
		if not ok then
			app.cancelMarketScan(true)
			if err then say(tostring(err)) end
		end
	else
		local retry
		retry = function()
			if not marketScan.active then return end
			sendWhenAHReady(fn)
		end
		marketScan.onReady = retry
		if C_Timer and C_Timer.After then
			C_Timer.After(0.25, function()
				if marketScan.onReady == retry then
					marketScan.onReady = nil
					retry()
				end
			end)
		end
	end
end

local function finishMarketScan()
	if not marketScan.active then return end
	if ns.DetectActiveEconomy() ~= marketScan.economy then app.cancelMarketScan(false); return end
	local isEquipmentOnly = (marketScan.equipmentOnly == true)
	local isArmoryOnly = (marketScan.armoryEquipmentOnly == true)
	local ahTbl, activeEcon = activeEconomyPrices()
	local elapsed = math.max(0.1, (GetTime and GetTime() or 1) - marketScan.started)
	local stamp = time()
	local updated = 0
	if not isEquipmentOnly and not isArmoryOnly then
		if marketScan.coverageComplete then
			local markers = variantMarkers(activeEcon)
			if markers then
				markers._unidentified = nil
				for id in pairs(markers) do
					if marketScan.itemVariants[id] == false then markers[id] = nil end
				end
			end
		end
		-- An unidentified row could belong to any item, including one with readable variants.
		local pendingHistory = {}
		local pendingHistLen = 0
		if not marketScan.unknownItem then
			local handled = {}
			local lotsRoot = MerchantMasterDB and MerchantMasterDB.ahLots and MerchantMasterDB.ahLots[activeEcon]
			for id in pairs(ns.ALL_CATALOG_IDS) do
				handled[id] = true
				local entry = marketScan.matched[id]
				if not entry or (not entry.incomplete and safeNumber(entry.qty)) then
					local prevRow = tableValue(ahTbl[id])
					local prevLast, prevLastAt = lastPositiveQuote(prevRow)
					local price, qty = entry and entry.minPrice, entry and entry.qty or 0
					if lotsRoot then
						local oldLots = tableValue(lotsRoot[id])
						if oldLots and (not safeNumber(oldLots.at) or oldLots.at < stamp) then
							lotsRoot[id] = nil
						end
					end
					local wasAbsent = (prevRow ~= nil) and ((prevRow.absent == true) or ((safeNumber(prevRow.qty) or 0) <= 0))
					ahTbl[id] = { price = price, lastPrice = price or prevLast, lastAt = price and stamp or prevLastAt,
						qty = qty, absent = qty == 0, at = stamp, itemWide = true }
					if qty > 0 or not wasAbsent then
						pendingHistory[pendingHistLen + 1] = id
						pendingHistory[pendingHistLen + 2] = price or 0
						pendingHistory[pendingHistLen + 3] = qty
						pendingHistLen = pendingHistLen + 3
					end
					if qty > 0 then updated = updated + 1 end
				end
			end
			local fullScanOpts = {
				stamp = stamp,
				itemWide = true,
				recordHistory = false,
				deferInvalidate = true,
			}
			for id, entry in pairs(marketScan.matched) do
				if not handled[id] then
					if entry.incomplete then
						handled[id] = true
					else
						local eq = safeNumber(entry.qty)
						local ep = safeNumber(entry.minPrice)
						if eq and eq > 0 then
							if ep and ep > 0 then
								handled[id] = true
								MarketScan.RecordLiveItemPrice(id, ep, eq, fullScanOpts)
								pendingHistory[pendingHistLen + 1] = id
								pendingHistory[pendingHistLen + 2] = math.max(1, math.floor(ep + 0.5))
								pendingHistory[pendingHistLen + 3] = math.max(0, math.floor(eq))
								pendingHistLen = pendingHistLen + 3
							elseif ahTbl[id] ~= nil then
								handled[id] = true
								MarketScan.RecordLiveItemPrice(id, nil, eq, fullScanOpts)
								pendingHistory[pendingHistLen + 1] = id
								pendingHistory[pendingHistLen + 2] = 0
								pendingHistory[pendingHistLen + 3] = math.max(0, math.floor(eq))
								pendingHistLen = pendingHistLen + 3
							end
						end
					end
				end
			end
			local missingNonCat = {}
			for id, prevRec in pairs(ahTbl) do
				if safeNumber(id) and not handled[id]
					and not (marketScan.incompleteItems and marketScan.incompleteItems[id]) then
					missingNonCat[#missingNonCat + 1] = id
				end
			end
			for i = 1, #missingNonCat do
				local id = missingNonCat[i]
				local prevRow = tableValue(ahTbl[id])
				local wasAbsent = (prevRow ~= nil) and ((prevRow.absent == true) or ((safeNumber(prevRow.qty) or 0) <= 0))
				MarketScan.RecordLiveItemPrice(id, nil, 0, fullScanOpts)
				if not wasAbsent then
					pendingHistory[pendingHistLen + 1] = id
					pendingHistory[pendingHistLen + 2] = 0
					pendingHistory[pendingHistLen + 3] = 0
					pendingHistLen = pendingHistLen + 3
				end
			end
		end
		local historyRoot = MerchantMasterDB and tableValue(MerchantMasterDB.ahHistory)
		local history = historyRoot and tableValue(historyRoot[activeEcon])
		local prunedAt = history and safeNumber(history._prunedAt)
		local shouldPrune = not prunedAt or stamp - prunedAt >= 86400
		if shouldPrune and MerchantMasterDB then
			MerchantMasterDB.ahHistory = tableValue(MerchantMasterDB.ahHistory) or {}
			MerchantMasterDB.ahHistory[activeEcon] = tableValue(MerchantMasterDB.ahHistory[activeEcon]) or {}
			history = MerchantMasterDB.ahHistory[activeEcon]
			history._prunedAt = stamp
		end
		if pendingHistLen > 0 or shouldPrune then
			local CHUNK_SIZE = 50
			local canDefer = (C_Timer and type(C_Timer.After) == "function") and true or false
			local histPos = 1
			local ranAsync = false
			local function finishPostScanOverlays(pruneWasAsync)
				if ranAsync or pruneWasAsync then
					MarketScan.InvalidateTrendOverlays(activeEcon)
				end
			end
			local function stepPostScanWork()
				local budget = canDefer and CHUNK_SIZE or math.huge
				local done = 0
				while done < budget and histPos <= pendingHistLen do
					recordHistorySnapshot(activeEcon, pendingHistory[histPos], pendingHistory[histPos + 1], pendingHistory[histPos + 2], stamp)
					histPos = histPos + 3
					done = done + 1
				end
				if histPos <= pendingHistLen then
					ranAsync = true
					C_Timer.After(0, stepPostScanWork)
				elseif shouldPrune then
					shouldPrune = false
					MarketScan.PruneStaleData({
						db = MerchantMasterDB,
						econKey = activeEcon,
						now = stamp,
						historyOnly = true,
						skipStamp = true,
						deferInvalidate = true,
						chunked = canDefer,
						chunkSize = CHUNK_SIZE,
						onComplete = function(_, _, pruneWasAsync)
							finishPostScanOverlays(pruneWasAsync)
						end,
					})
				else
					finishPostScanOverlays(false)
				end
			end
			stepPostScanWork()
		end
	end
	marketScan.partial = not marketScan.coverageComplete or marketScan.quoteIncomplete
	local isPartial = (marketScan.partial == true)
	if not isEquipmentOnly and not isArmoryOnly then
		if not marketScan.partial then
			ahTbl._scannedAt = stamp
			if MerchantMasterDB then MerchantMasterDB.lastRefreshAt = stamp end
		end
		if ns.ConsoleEngine and ns.ConsoleEngine.RecordAHScan then
			ns.ConsoleEngine.RecordAHScan(marketScan.partial and "partial" or "full", {
				economy = activeEcon,
				items = updated,
				elapsed = elapsed,
				at = stamp,
			})
		end
		if ns.SellerStats then
			ns.SellerStats.RecordBrowse(activeEcon, marketScan.itemKeys, marketScan.coverageComplete, marketScan.incompleteItems)
		end
	end
	local seenCount = marketScan.seen or 0
	if not isEquipmentOnly and not isArmoryOnly then
		if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
		if ns.MP and ns.MP.app then ns.MP.app.lastPathResult = nil end
		local summary = marketScan.partial
			and "Live AH scan (%s) partial: %d catalog items updated in %.1fs (incomplete results)."
			or "Live AH scan (%s) complete: %d catalog items updated in %.1fs."
		say(string.format(summary, activeEcon, updated, elapsed))
	elseif isArmoryOnly then
		local summary = marketScan.partial
			and "Armory equipment AH scan (%s) partial: %d items scanned in %.1fs (incomplete results)."
			or "Armory equipment AH scan (%s) complete: %d items scanned in %.1fs."
		say(string.format(summary, activeEcon, seenCount, elapsed))
	else
		local equipChanged = {}
		if not marketScan.unknownItem then
			for id, entry in pairs(marketScan.matched) do
				if not entry.incomplete and safeNumber(entry.qty) and entry.qty > 0
					and safeNumber(entry.minPrice) and entry.minPrice > 0 then
					if MarketScan.RecordLiveItemPrice(id, entry.minPrice, entry.qty, {
						stamp = stamp,
						itemWide = false,
						deferInvalidate = true,
					}) then
						equipChanged[id] = true
					end
				end
			end
		end
		if next(equipChanged) then
			if ns.InvalidateItemPrices then ns.InvalidateItemPrices(equipChanged)
			elseif ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
			if app.invalidateRecipeStats then app.invalidateRecipeStats("items", equipChanged) end
		end
		local summary = marketScan.partial
			and "Equipment AH scan (%s) partial: %d items scanned in %.1fs (incomplete results)."
			or "Equipment AH scan (%s) complete: %d items scanned in %.1fs."
		say(string.format(summary, activeEcon, seenCount, elapsed))
	end
	if ns.ArmoryDB and type(ns.ArmoryDB.FinishBrowseScan) == "function" then
		local armoryPartial = isPartial or (isEquipmentOnly and not isArmoryOnly)
		app._inArmoryBrowseFinish = true
		pcall(ns.ArmoryDB.FinishBrowseScan, activeEcon, armoryPartial, { async = true })
		app._inArmoryBrowseFinish = false
	end
	marketScan.active = false
	marketScan.equipmentOnly = false
	marketScan.armoryEquipmentOnly = false
	marketScan.onReady = nil
	marketScan.wedgeSince = nil
	if marketScan.timer then
		marketScan.timer:Cancel()
		marketScan.timer = nil
	end
	if ns.AHChannel and ns.AHChannel.Release then
		ns.AHChannel.Release("market_scan")
	end
	if app.ui and app.ui.statusText then
		app.ui.statusText:SetText("")
	end
	marketScan.requestRefresh()
	notifyScanProgress()
	if isArmoryOnly then
		if isPartial then
			scanToast(string.format("Armory Equipment Scan Partial - %d items scanned", seenCount), "warning", 3.2)
		else
			scanToast(string.format("Armory Equipment Scan Complete - %d items scanned", seenCount), "success", 3.2)
		end
	elseif isEquipmentOnly then
		if marketScan.partial then
			scanToast(string.format("Equipment AH Scan Partial - %d items scanned", seenCount), "warning", 3.2)
		else
			scanToast(string.format("Equipment AH Scan Complete - %d items scanned", seenCount), "success", 3.2)
		end
	elseif marketScan.partial then
		scanToast(string.format("AH Scan Partial · %d items updated", updated), "warning", 3.2)
	else
		scanToast(string.format("AH Scan Complete · %d items updated", updated), "success", 3.2)
	end
	if not isEquipmentOnly and not isArmoryOnly and app.warmSuperListCache and not (app.panel and app.panel:IsShown() and app.activeTab == "recipes") then
		app.warmSuperListCache(0.05)
	end
	if not isArmoryOnly and ns.SniperEngine and type(ns.SniperEngine.OnBrowseScanComplete) == "function" then
		pcall(ns.SniperEngine.OnBrowseScanComplete, activeEcon, marketScan.partial)
	end
end

local function handleMarketBrowseResults(addedBatch)
	if not marketScan.active or not marketScan.querySent then return end
	if ns.DetectActiveEconomy() ~= marketScan.economy then app.cancelMarketScan(false); return end
	local results = tableValue(addedBatch or C_AuctionHouse.GetBrowseResults())
	if not results then return end
	marketScan.seen = (marketScan.seen or 0) + #results
	local stockedKeys = {}
	local batchRows = {}
	local isEquipmentOnly = (marketScan.equipmentOnly == true)
	local isArmoryOnly = (marketScan.armoryEquipmentOnly == true)
	local getKeyInfo = readable(C_AuctionHouse) and type(C_AuctionHouse) == "table"
		and readable(C_AuctionHouse.GetItemKeyInfo) and type(C_AuctionHouse.GetItemKeyInfo) == "function"
		and C_AuctionHouse.GetItemKeyInfo or nil
	for _, entry in ipairs(results) do
		local key = tableValue(entry) and tableValue(entry.itemKey)
		local sig, copy = itemKeySignature(key)
		local id = key and safeNumber(key.itemID)
		local qty, minP, quoteValid
		if sig then
			if not isArmoryOnly then
				marketScan.itemVariants[id] = marketScan.itemVariants[id] or noteVariant(copy, marketScan.economy) or false
			end
			qty, minP = safeNumber(entry.totalQuantity), safeNumber(entry.minPrice)
			if not isArmoryOnly and qty and qty > 0 then stockedKeys[sig] = copy end
			quoteValid = qty and minP and (qty > 0 or minP == 0)
			if not quoteValid then marketScan.quoteIncomplete = true end
			if id and id > 0 and qty and qty > 0 and minP and minP > 0 then
				local rowLink = readable(entry.itemLink) and type(entry.itemLink) == "string" and entry.itemLink or nil
				local rowQuality = (readable(entry.quality) and type(entry.quality) == "number") and entry.quality or nil
				local rowIsCommodity
				if readable(entry.isCommodity) and type(entry.isCommodity) == "boolean" then
					rowIsCommodity = entry.isCommodity
				elseif isArmoryOnly then
					rowIsCommodity = false
				end
				if getKeyInfo and not isArmoryOnly and (rowQuality == nil or rowIsCommodity == nil) then
					local okInfo, rawInfo = pcall(getKeyInfo, copy, true)
					local keyInfo = okInfo and tableValue(rawInfo) or nil
					if keyInfo then
						if rowQuality == nil and readable(keyInfo.quality) and type(keyInfo.quality) == "number" then
							rowQuality = keyInfo.quality
						end
						if rowIsCommodity == nil and readable(keyInfo.isCommodity) and type(keyInfo.isCommodity) == "boolean" then
							rowIsCommodity = keyInfo.isCommodity
						end
					end
				end
				batchRows[#batchRows + 1] = {
					itemID = id,
					itemKey = copy,
					minPrice = minP,
					totalQuantity = qty,
					itemLink = rowLink,
					quality = rowQuality,
					isCommodity = rowIsCommodity,
				}
			end
		else
			marketScan.coverageComplete = false
			if id and id > 0 then marketScan.incompleteItems[id] = true end
		end
		if not isArmoryOnly then
			if not id or id <= 0 then
				if not marketScan.unknownItem then
					local markers = variantMarkers(marketScan.economy, true)
					if markers then markers._unidentified = true end
				end
				marketScan.unknownItem = true
			else
				if sig then marketScan.itemKeys[sig] = copy end
				if not quoteValid or not marketScan.seenKeys[sig] then
					if sig then marketScan.seenKeys[sig] = true end
					local rec = marketScan.matched[id]
					if not rec then
						if ns.ALL_CATALOG_IDS and ns.ALL_CATALOG_IDS[id] then
							marketScan.matchedCount = (marketScan.matchedCount or 0) + 1
						end
						rec = { qty = 0 }
						marketScan.matched[id] = rec
					end
					if quoteValid then
						rec.qty = rec.qty + qty
						if qty > 0 and minP > 0 then rec.minPrice = rec.minPrice and math.min(minP, rec.minPrice) or minP end
					else
						rec.incomplete = true
					end
				end
			end
		elseif not id or id <= 0 then
			marketScan.unknownItem = true
		end
	end
	if #batchRows > 0 and not isArmoryOnly and ns.SniperEngine and type(ns.SniperEngine.OnBrowseBatch) == "function" then
		pcall(ns.SniperEngine.OnBrowseBatch, batchRows, marketScan.economy)
	end
	if #batchRows > 0 and ns.ArmoryDB and type(ns.ArmoryDB.IngestBrowseBatch) == "function" then
		pcall(ns.ArmoryDB.IngestBrowseBatch, batchRows, marketScan.economy)
	end
	if not isArmoryOnly and ns.SellerStats and next(stockedKeys) then
		ns.SellerStats.NoteBrowseSupply(marketScan.economy, stockedKeys, marketScan.itemKeys)
	end
	marketScan.page = marketScan.page + 1
	if app.ui and app.ui.statusText and app.ui.statusText:IsVisible() then
		app.ui.statusText:SetText(string.format("Scanning Live AH… page %d", marketScan.page))
	end
	notifyScanProgress()
	local full = C_AuctionHouse.HasFullBrowseResults and C_AuctionHouse.HasFullBrowseResults()
	if readable(full) and full == true then
		finishMarketScan()
	elseif C_AuctionHouse.RequestMoreBrowseResults then
		sendWhenAHReady(function() C_AuctionHouse.RequestMoreBrowseResults() end)
	end
end

local function buildEquipQualityFilters(includeLegendary)
	local eqFilters = {}
	if Enum and Enum.AuctionHouseFilter then
		local keys = includeLegendary
			and { "UncommonQuality", "RareQuality", "EpicQuality", "LegendaryQuality" }
			or { "UncommonQuality", "RareQuality", "EpicQuality" }
		for _, key in ipairs(keys) do
			local val = Enum.AuctionHouseFilter[key]
			if val ~= nil then
				eqFilters[#eqFilters + 1] = val
			end
		end
	end
	return eqFilters
end

local function startMarketBrowseScan(equipmentOnly, armoryEquipmentOnly)
	if InCombatLockdown and InCombatLockdown() then
		return false, "combat"
	end
	invalidatePendingSearch()
	local ahFrame = readable(AuctionHouseFrame) and AuctionHouseFrame or nil
	local ahFrameType = type(ahFrame)
	local ahOpen = false
	if ahFrame and (ahFrameType == "table" or ahFrameType == "userdata")
		and readable(ahFrame.IsShown) and type(ahFrame.IsShown) == "function" then
		local ok, shown = pcall(ahFrame.IsShown, ahFrame)
		ahOpen = ok and readable(shown) and shown == true
	end
	local sendBrowse = readable(C_AuctionHouse) and type(C_AuctionHouse) == "table"
		and readable(C_AuctionHouse.SendBrowseQuery) and type(C_AuctionHouse.SendBrowseQuery) == "function"
	if not ahOpen or not sendBrowse then return false, "ah_closed" end
	if ns.AHChannel and ns.AHChannel.IsBusy and ns.AHChannel.IsBusy("market_scan") then
		return false, "busy"
	end
	marketScan._ahCloseRefreshCoalesce = false
	if marketScan.active then
		app.cancelMarketScan(false)
	end
	if app.cancelOrderBookScan then app.cancelOrderBookScan() end
	if ns.AHChannel and ns.AHChannel.TryAcquire then
		ns.AHChannel.TryAcquire("market_scan", "browse")
	end
	if ns.MP and ns.MP.app then ns.MP.app.lastPathResult = nil end
	-- Ensure manual Live AH scan feeds into active economy
	ensureMarketScanHooks()
	marketScan.active = true
	marketScan.wedgeSince = nil
	marketScan.equipmentOnly = (equipmentOnly == true)
	marketScan.armoryEquipmentOnly = (armoryEquipmentOnly == true)
	marketScan.querySent = false
	marketScan.economy = ns.DetectActiveEconomy()
	if ns.ArmoryDB and type(ns.ArmoryDB.BeginScanSession) == "function" then
		pcall(ns.ArmoryDB.BeginScanSession, marketScan.economy)
	end
	marketScan.generation = marketScan.generation + 1
	marketScan.partial = false
	marketScan.coverageComplete = true
	marketScan.quoteIncomplete = false
	marketScan.unknownItem = false
	wipe(marketScan.matched)
	marketScan.matchedCount = 0
	wipe(marketScan.seenKeys)
	wipe(marketScan.itemKeys)
	wipe(marketScan.itemVariants)
	wipe(marketScan.incompleteItems)
	marketScan.page = 0
	marketScan.seen = 0
	marketScan.started = GetTime and GetTime() or 0
	if app.refresh then app.refresh() end
	notifyScanProgress()
	if marketScan.equipmentOnly then
		scanToast("Scanning All Equipment on AH...", "info", 2.2)
		local eqFilters = buildEquipQualityFilters(false)
		sendWhenAHReady(function()
			marketScan.querySent = true
			C_AuctionHouse.SendBrowseQuery({
				searchString = "",
				sorts = {},
				filters = eqFilters,
				itemClassFilters = { { classID = 2 }, { classID = 4 } },
			})
		end)
	elseif marketScan.armoryEquipmentOnly then
		scanToast("Scanning Armory Equipment on AH...", "info", 2.2)
		local eqFilters = buildEquipQualityFilters(true)
		sendWhenAHReady(function()
			marketScan.querySent = true
			C_AuctionHouse.SendBrowseQuery({
				searchString = "",
				sorts = {},
				filters = eqFilters,
				itemClassFilters = { { classID = 2 }, { classID = 4 } },
			})
		end)
	else
		scanToast("Scanning Live Auction House...", "info", 2.2)
		sendWhenAHReady(function()
			marketScan.querySent = true
			C_AuctionHouse.SendBrowseQuery({
				searchString = "",
				sorts = {},
				filters = {},
				itemClassFilters = {},
			})
		end)
	end
	return true, "started"
end

function app.refreshAllMarketValues()
	invalidatePendingSearch()
	if marketScan.active then
		app.cancelMarketScan(true)
		return true
	end
	local ok = startMarketBrowseScan(false, false)
	return ok
end

function MarketScan.StartEquipmentBrowseScan()
	if marketScan.active and marketScan.equipmentOnly then
		return true, "already_active"
	end
	return startMarketBrowseScan(true, false)
end

function MarketScan.StartArmoryEquipmentScan()
	if InCombatLockdown and InCombatLockdown() then
		return false, "combat"
	end
	if marketScan.active and marketScan.armoryEquipmentOnly then
		return true, "already_active"
	end
	return startMarketBrowseScan(false, true)
end

function MarketScan.EnsureBrowseRunning()
	if marketScan.active then
		return true, "already_active"
	end
	if app.refreshAllMarketValues() then
		return true, "started"
	end
	return false, "ah_closed"
end

function MarketScan.CancelBrowseScan(savePartial)
	if not marketScan.active then return false end
	app.cancelMarketScan(savePartial ~= false)
	return true
end

---------------------------------------------------------------------------------------------------
-- Bag-Crate Targeted Price Scanner (My Bag Crates tab)

bagScan.PRICE_SORT = Enum and Enum.AuctionHouseSortOrder and { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } } or {}
bagScan.QUERY_GAP, bagScan.ANSWER_WAIT, bagScan.TRIES = 1, 6, 3
bagScan.SNIPER_QUERY_GAP, bagScan.SNIPER_MAX_GAP, bagScan.SNIPER_ANSWER_WAIT, bagScan.SNIPER_TRIES = 0.05, 0.35, 4, 1
local nextBagJob, sendBagJob

function bagScan.whenBagScanReady(fn, job, moreAttempt)
	if job and bagScan.job ~= job then return end
	if moreAttempt and (not job or job.moreAttempt ~= moreAttempt) then return end
	if job then
		local ahOpen, hasModernAH = MarketScan.IsAHOpen()
		if job.economy ~= ns.DetectActiveEconomy() or not (ahOpen and hasModernAH) then
			app.cancelOrderBookScan()
			return
		end
	end
	local isCheck = (job and job.sniperKind == "check")
	if ns.AHChannel and ns.AHChannel.IsBusy and ns.AHChannel.IsBusy("market_scan") then
		if C_Timer and C_Timer.After then
			C_Timer.After(isCheck and 0.10 or 0.25, function() bagScan.whenBagScanReady(fn, job, moreAttempt) end)
		end
		return
	end
	if job and job.sniperKind == "queue" and ns.SniperEngine and ns.SniperEngine.purchase ~= nil then
		if C_Timer and C_Timer.After then
			C_Timer.After(0.25, function() bagScan.whenBagScanReady(fn, job, moreAttempt) end)
		end
		return
	end
	local now = GetTime and GetTime() or 0
	local fastGap = (job and (job.isSniper or job.isQuickRefresh)) and true or false
	local isUnthrottledCheck = isCheck and not (job and job.throttled)
	local isFirstQR = (job and job.isQuickRefresh and job.quickRefreshFirst and not job.throttled
		and (job.batchPages or 0) == 0 and (job.pagesFetched or 0) == 0) and true or false
	local gap
	if isUnthrottledCheck or isFirstQR then
		gap = 0
	elseif job and job.isQuickRefresh then
		if job.throttled then
			gap = bagScan.sniperGap or bagScan.SNIPER_QUERY_GAP
		else
			gap = job.isQuickRefreshBatch and 0 or bagScan.SNIPER_QUERY_GAP
		end
	elseif fastGap then
		gap = bagScan.sniperGap or bagScan.SNIPER_QUERY_GAP
	else
		gap = bagScan.QUERY_GAP
	end
	local wait = (isUnthrottledCheck or isFirstQR) and 0 or ((bagScan.lastSent or 0) + gap - now)
	local cah = tableValue(C_AuctionHouse)
	local readyFn = cah and readable(cah.IsThrottledMessageSystemReady)
		and type(cah.IsThrottledMessageSystemReady) == "function" and cah.IsThrottledMessageSystemReady or nil
	local ahReady = true
	if readyFn then
		local okR, rVal = pcall(readyFn)
		ahReady = (okR and readable(rVal) and rVal and true or false)
	end
	if not ahReady then
		if bagScan.wedgeJob ~= job or not bagScan.wedgeSince or now < bagScan.wedgeSince then
			bagScan.wedgeJob = job
			bagScan.wedgeSince = now
		elseif (now - bagScan.wedgeSince) >= (MarketScan.WEDGE_VALVE_SECONDS or 10) then
			ahReady = true
		end
	else
		bagScan.wedgeSince, bagScan.wedgeJob = nil, nil
	end
	if wait > 0 and C_Timer and C_Timer.After then
		C_Timer.After(wait, function() bagScan.whenBagScanReady(fn, job, moreAttempt) end)
	elseif ahReady then
		bagScan.wedgeSince, bagScan.wedgeJob = nil, nil
		bagScan.lastSent = now
		fn()
	else
		if job and job.isQuickRefresh then job.throttled = true end
		if fastGap and not isCheck then
			bagScan.sniperGap = math.min(bagScan.SNIPER_MAX_GAP, (bagScan.sniperGap or bagScan.SNIPER_QUERY_GAP) + 0.10)
		end
		local again = function() bagScan.whenBagScanReady(fn, job, moreAttempt) end
		bagScan.onReady = again
		local pollWait = isCheck and 0.10 or (fastGap and 0.25 or 0.5)
		if C_Timer and C_Timer.After then
			C_Timer.After(pollWait, function()
				if bagScan.onReady == again then
					bagScan.onReady = nil
					again()
				end
			end)
		end
	end
end

function bagScan.updateBagScanning()
	wipe(app.scanning)
	local activeJob = bagScan.job
	if activeJob and activeJob.targets then
		for _, target in ipairs(activeJob.targets) do app.scanning[target.crate] = true end
	end
	for i = 1, #bagScan.queue do
		local job = bagScan.queue[i]
		if job and job.targets then
			for _, target in ipairs(job.targets) do app.scanning[target.crate] = true end
		end
	end
end

local function resolveItemAuctionLotQty(itemID, info, auctionIDOverride)
	local rawQty = math.max(1, math.floor(safeNumber(info and info.quantity) or 1))
	local lotQty = rawQty
	local resolvedByAid = false
	local aid = safeNumber(auctionIDOverride or (info and info.auctionID))
	if lotQty > 1 and aid and aid > 0 and C_AuctionHouse and type(C_AuctionHouse.GetAuctionInfoByID) == "function" then
		local okA, aInfo = pcall(C_AuctionHouse.GetAuctionInfoByID, aid)
		local aTbl = okA and tableValue(aInfo) or nil
		local aQty = aTbl and safeNumber(aTbl.quantity) or nil
		if aQty and aQty >= 1 then
			lotQty = math.min(lotQty, math.floor(aQty))
			resolvedByAid = true
		end
	end
	if lotQty > 1 then
		local id = safeNumber(itemID)
		if (not id or id <= 0) and tableValue(info) then
			local ik = tableValue(info.itemKey)
			id = (ik and safeNumber(ik.itemID)) or safeNumber(info.itemID)
		end
		local maxStack = nil
		if id and id > 0 and C_Item and type(C_Item.GetItemMaxStackSizeByID) == "function" then
			local okMS, ms = pcall(C_Item.GetItemMaxStackSizeByID, id)
			local msNum = okMS and safeNumber(ms) or nil
			if msNum and msNum >= 1 then maxStack = math.floor(msNum) end
		end
		if not maxStack then
			local getInfo = (C_Item and type(C_Item.GetItemInfo) == "function" and C_Item.GetItemInfo) or _G.GetItemInfo
			local query = (info and readable(info.itemLink) and type(info.itemLink) == "string" and info.itemLink ~= "" and info.itemLink) or id
			if type(getInfo) == "function" and query then
				local okGI, _, _, _, _, _, _, _, ms = pcall(getInfo, query)
				local msNum = okGI and safeNumber(ms) or nil
				if msNum and msNum >= 1 then maxStack = math.floor(msNum) end
			end
		end
		local totalOwners = tableValue(info) and (safeNumber(info.totalNumberOfOwners) or 0) or 0
		local ownersTbl = tableValue(info) and tableValue(info.owners) or nil
		local ownerCount = math.max(totalOwners, ownersTbl and #ownersTbl or 0)
		if maxStack then
			lotQty = math.min(lotQty, maxStack)
			if not resolvedByAid and lotQty > 1 and ownerCount > 1 then
				lotQty = math.max(1, math.min(lotQty, math.floor(rawQty / ownerCount)))
			end
		elseif ownerCount > 1 then
			lotQty = 1
		end
	end
	return math.max(1, lotQty), rawQty
end
MarketScan._ResolveItemAuctionLotQty = resolveItemAuctionLotQty

local function recordOrderBookLots(itemID, lots, whole, economy, complete, marketMinPrice, marketQty, itemKey, deferInvalidate)
	if not (MerchantMasterDB and safeNumber(itemID) and itemID > 0 and readable(lots) and type(lots) == "table") then return end
	if not isBaseItemKey(itemKey) then return end
	if economy ~= ns.DetectActiveEconomy() then return end
	local ahTbl, activeEcon = activeEconomyPrices()
	MerchantMasterDB.ahLots = MerchantMasterDB.ahLots or {}
	MerchantMasterDB.ahLots[activeEcon] = MerchantMasterDB.ahLots[activeEcon] or {}

	local merged = {}
	local totalQty = 0
	local MAX_LOT_TIERS = 20
	for _, lot in ipairs(lots) do
		local q = safeNumber(lot.n) or safeNumber(lot.qty) or 0
		local p = safeNumber(lot.price) or 0
		if q > 0 and p > 0 then
			local lotQ = whole and (safeNumber(lot.lotQty) or q) or 1
			local unitP = math.max(1, whole and math.floor((p / lotQ) + 0.5) or math.floor(p + 0.5))
			if unitP > 0 then
				totalQty = totalQty + q
				local last = merged[#merged]
				if last and last.price == unitP then
					last.qty = last.qty + q
					last.minRemain = last.minRemain and safeNumber(lot.minRemain) and math.min(last.minRemain, lot.minRemain) or nil
				elseif #merged < MAX_LOT_TIERS then
					merged[#merged + 1] = { price = unitP, qty = q, minRemain = safeNumber(lot.minRemain) }
				end
			end
		end
	end

	if not complete and #merged == 0 then return end
	local stamp = time()
	local changed = false
	local itemWide = (complete == true) and not MarketScan.HasKnownVariants(itemID, activeEcon)
	local prev = ahTbl and tableValue(ahTbl[itemID]) or nil
	local mQty = safeNumber(marketQty) or 0
	if totalQty == 0 and mQty <= 0 and (not itemWide) then
		return
	end
	MerchantMasterDB.ahLots[activeEcon][itemID] = { at = stamp, lots = merged }
	if ahTbl then
		local prevLast, prevLastAt = lastPositiveQuote(prev)
		local newPrice = merged[1] and merged[1].price or nil
		local writePrice = newPrice
		local writeQty = totalQty
		local writeAbsent = (totalQty == 0)
		local skipPoisonWrite = false
		local shieldPromoted = false
		if totalQty == 0 and mQty > 0 then
			local mMin = safeNumber(marketMinPrice)
			writePrice = (mMin and mMin > 0) and math.max(1, math.floor(mMin + 0.5)) or nil
			writeQty = math.floor(mQty)
			writeAbsent = false
		elseif writePrice and writePrice > 0 then
			local bodyP = (ns.Pricing and type(ns.Pricing.GetNormalizedBodyPrice) == "function")
				and ns.Pricing.GetNormalizedBodyPrice(itemID, activeEcon) or nil
			if #merged >= 2 and ns.MarketDefense and type(ns.MarketDefense.EvalDepthBodyFloor) == "function" then
				local lotOpts = bagScan._lotDepthOpts
				if not lotOpts then
					lotOpts = {}
					bagScan._lotDepthOpts = lotOpts
				end
				lotOpts.refHistC = (bodyP and bodyP > 0) and bodyP or nil
				local bf, _, isLow = ns.MarketDefense.EvalDepthBodyFloor(merged, #merged, lotOpts)
				if isLow and bf and bf > 0 then
					if not (bodyP and bodyP > 0 and bf >= bodyP * 2.0) then
						writePrice = math.floor(bf + 0.5)
						shieldPromoted = (writePrice ~= newPrice)
					end
				end
			elseif #merged == 1 and (merged[1].qty or 1) == 1 and mQty <= 1 and not (prev and prev.price == writePrice) then
				if bodyP and bodyP > 0 and (writePrice >= bodyP * 2.0 or writePrice <= bodyP * 0.75) then
					skipPoisonWrite = true
				end
			end
		end
		if not skipPoisonWrite then
			changed = type(prev) ~= "table" or prev.price ~= writePrice or prev.qty ~= writeQty or prev.absent ~= writeAbsent
				or prev.itemWide ~= itemWide or not prev.at or stamp - prev.at > 1800 or stamp < prev.at
			if not changed and ns.QueryLocalSnapshot then
				local _, srec = ns.QueryLocalSnapshot(itemID, activeEcon)
				local snapAt = srec and safeNumber(srec.updatedAt) or 0
				if snapAt > 0 and prev and safeNumber(prev.at) and prev.at <= snapAt and stamp > snapAt then
					changed = true
				end
			end
			ahTbl[itemID] = {
				price = writePrice,
				lastPrice = writePrice or prevLast,
				lastAt = writePrice and stamp or prevLastAt,
				qty = writeQty,
				absent = writeAbsent,
				at = stamp,
				itemWide = itemWide,
			}
			-- A truncated result set cannot establish that supply disappeared.
			-- A base-key search cannot measure the supply of other known item variants.
			if itemWide then
				if marketQty == nil then marketQty, marketMinPrice = writeQty, writePrice end
				local histPrice = (shieldPromoted and writePrice and writePrice > 0) and writePrice or (marketMinPrice or 0)
				recordHistorySnapshot(activeEcon, itemID, histPrice, marketQty, stamp)
			end
		end
		local front = merged[1]
		recordFrontTier(activeEcon, itemID, newPrice, front and front.qty or 0, front and front.minRemain, stamp, itemWide)
	end
	if changed and not deferInvalidate then
		local changedIDs = { [itemID] = true }
		if ns.InvalidateItemPrices then ns.InvalidateItemPrices(changedIDs)
		elseif ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
		if app.invalidateRecipeStats then app.invalidateRecipeStats("items", changedIDs) end
	end
end

bagScan.ITEM_TIME_LEFT = { [0] = 0, [1] = 1800, [2] = 7200, [3] = 43200 }

local function readSearchLot(info, commodity, itemID)
	if not tableValue(info) then return nil, false end
	local qty = safeNumber(info.quantity)
	local competitorQty, rawPrice, price, remain, lotQty
	if commodity then
		local owned = info.numOwnerItems
		if not readable(owned) then return nil, false end
		owned = owned == nil and 0 or safeNumber(owned)
		if not qty or not owned or owned > qty then return nil, false end
		competitorQty = qty - owned
		rawPrice = info.unitPrice
		remain = safeNumber(info.timeLeftSeconds)
		lotQty = 1
	else
		local owned = info.containsOwnerItem
		if not readable(owned) then return nil, false end
		competitorQty = owned and 0 or qty
		rawPrice = info.buyoutAmount
		remain = bagScan.ITEM_TIME_LEFT[safeNumber(info.timeLeft)]
		if qty and qty > 0 then
			lotQty = resolveItemAuctionLotQty(itemID, info)
		else
			lotQty = 1
		end
	end
	if not readable(rawPrice) then return nil, false end
	if rawPrice ~= nil then
		price = safeNumber(rawPrice)
		if not price then return nil, false end
	else
		price = 0
	end
	if not qty then return nil, false end
	if competitorQty == 0 or price == 0 then return nil, true, qty, price, lotQty end
	return { n = competitorQty, lotQty = (not commodity) and lotQty or nil, price = price, minRemain = remain }, true, qty, price, lotQty
end

local function addMarketLot(marketQty, marketMinPrice, qty, price, commodity, lotQty)
	if not qty or qty <= 0 then return marketQty, marketMinPrice end
	marketQty = marketQty + qty
	if not price or price <= 0 then return marketQty, marketMinPrice end
	local denom = commodity and 1 or ((lotQty and lotQty > 0) and lotQty or qty)
	local unitPrice = math.max(1, math.floor((price / denom) + 0.5))
	return marketQty, marketMinPrice and math.min(marketMinPrice, unitPrice) or unitPrice
end

-- Price checks opened by the Blizzard AH also contribute complete item history.
local function recordCompletedSearch(value, commodity, itemID)
	if marketScan.active or not C_AuctionHouse then return end
	local ah = C_AuctionHouse
	if not itemID or itemID <= 0 then return end
	if not commodity and not isBaseItemKey(value) then
		local _, key = itemKeySignature(value)
		if not key or not ah.GetNumItemSearchResults or not ah.GetItemSearchResultInfo then return end
		local count = safeNumber(ah.GetNumItemSearchResults(value))
		if not count or count % 1 ~= 0 then return end
		for i = 1, count do
			local row = tableValue(ah.GetItemSearchResultInfo(value, i))
			local qty = row and safeNumber(row.quantity)
			if qty and qty > 0 then
				noteVariant(key, ns.DetectActiveEconomy())
				break
			end
		end
		return
	end
	-- The AH can deliver multiple events for the order book we just processed this frame.
	if not bagScan.job and bagScan.recordedItemID == itemID and bagScan.recordedAt == GetTime() then return end
	local hasFull, getNum, getInfo
	if commodity then
		hasFull, getNum, getInfo = ah.HasFullCommoditySearchResults, ah.GetNumCommoditySearchResults, ah.GetCommoditySearchResultInfo
	else
		hasFull, getNum, getInfo = ah.HasFullItemSearchResults, ah.GetNumItemSearchResults, ah.GetItemSearchResultInfo
	end
	if not hasFull or not getNum or not getInfo then return end
	local full = hasFull(value)
	local count = safeNumber(getNum(value))
	if not count or count % 1 ~= 0 then return end
	local chOwner = (ns.AHChannel and ns.AHChannel.GetOwner) and ns.AHChannel.GetOwner() or nil
	if chOwner == "orderflow_sell" or chOwner == "ah_sell" or chOwner == "ah_seller"
		or chOwner == "cart_buyer" or chOwner == "sniper" then
		return
	end
	local isUndercutScan = (chOwner == "ah_undercut")
	if isUndercutScan or chOwner == "ah_buy" then
		local ucQty, ucMin = 0, nil
		for i = 1, count do
			local info = getInfo(value, i)
			if tableValue(info) then
				local qty = safeNumber(info.quantity)
				local rawPrice = commodity and info.unitPrice or info.buyoutAmount
				if qty and qty > 0 and readable(rawPrice) then
					local price = rawPrice ~= nil and safeNumber(rawPrice) or 0
					if price then
						local lotQ = commodity and 1 or resolveItemAuctionLotQty(itemID, info)
						ucQty, ucMin = addMarketLot(ucQty, ucMin, qty, price, commodity, lotQ)
					end
				end
			end
		end
		local isFull = (readable(full) and full == true)
		if (ucMin and ucMin > 0 and ucQty > 0) or (isFull and count == 0) then
			local itemWide = isFull and not MarketScan.HasKnownVariants(itemID, ns.DetectActiveEconomy())
			local optKey = (isUndercutScan and (itemWide and "_ucOptsWide" or "_ucOptsNarrow"))
				or (itemWide and "_buyOptsWide" or "_buyOptsNarrow")
			local ucOpts = bagScan[optKey]
			if not ucOpts then
				ucOpts = { itemWide = itemWide, deferInvalidate = isUndercutScan }
				bagScan[optKey] = ucOpts
			end
			MarketScan.RecordLiveItemPrice(itemID, ucMin, ucQty, ucOpts)
			if isUndercutScan then
				bagScan.undercutChangedIDs = bagScan.undercutChangedIDs or {}
				bagScan.undercutChangedIDs[itemID] = true
				bagScan.pendingUndercutRecipeRefresh = true
			end
		end
		return
	end
	if not readable(full) or full ~= true then
		local p1Qty, p1Min = 0, nil
		for i = 1, count do
			local _, valid, qty, price, lotQ = readSearchLot(getInfo(value, i), commodity, itemID)
			if valid then
				p1Qty, p1Min = addMarketLot(p1Qty, p1Min, qty, price, commodity, lotQ)
			end
		end
		if p1Min and p1Min > 0 and p1Qty > 0 then
			MarketScan.RecordLiveItemPrice(itemID, p1Min, p1Qty, { itemWide = false, deferInvalidate = false })
			if ns.ConsoleEngine and ns.ConsoleEngine.RecordAHScan then
				ns.ConsoleEngine.RecordAHScan("single", { itemID = itemID })
			end
			if app.scheduleRecipeRefresh then
				app.scheduleRecipeRefresh()
			end
		end
		return
	end
	local lots, marketQty, marketMinPrice = {}, 0, nil
	for i = 1, count do
		local lot, valid, qty, price, lotQ = readSearchLot(getInfo(value, i), commodity, itemID)
		if not valid then return end
		marketQty, marketMinPrice = addMarketLot(marketQty, marketMinPrice, qty, price, commodity, lotQ)
		if lot then lots[#lots + 1] = lot end
	end
	table.sort(lots, function(a, b)
		local da = commodity and 1 or (a.lotQty or a.n)
		local db = commodity and 1 or (b.lotQty or b.n)
		return a.price / da < b.price / db
	end)
	recordOrderBookLots(itemID, lots, not commodity, ns.DetectActiveEconomy(), true, marketMinPrice, marketQty,
		commodity and { itemID = itemID } or value, false)
	if ns.ConsoleEngine and ns.ConsoleEngine.RecordAHScan then
		ns.ConsoleEngine.RecordAHScan("single", { itemID = itemID })
	end
	if app.scheduleRecipeRefresh then
		app.scheduleRecipeRefresh()
	end
end

function MarketScan.FlushUndercutRefresh()
	local changedIDs = bagScan.undercutChangedIDs
	local hadRefresh = bagScan.pendingUndercutRecipeRefresh
	bagScan.undercutChangedIDs = nil
	bagScan.pendingUndercutRecipeRefresh = false
	if type(changedIDs) == "table" and next(changedIDs) ~= nil then
		if ns.InvalidateItemPrices then ns.InvalidateItemPrices(changedIDs)
		elseif ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
		if app.invalidateRecipeStats then app.invalidateRecipeStats("items", changedIDs) end
	end
	if hadRefresh and app.scheduleRecipeRefresh then
		app.scheduleRecipeRefresh()
	end
end

local function finishBagJob(lots, whole, failed, complete, marketMinPrice, marketQty, rawRows)
	local job = bagScan.job
	if not job then return end
	bagScan.job = nil
	if bagScan.wedgeJob == job then bagScan.wedgeSince, bagScan.wedgeJob = nil, nil end
	if bagScan.timer then bagScan.timer:Cancel(); bagScan.timer = nil end
	if job.isOrderBookScan then
		app.lotScanDone = app.lotScanDone + 1
	end
	if job.sellers and ns.SellerStats then
		ns.SellerStats.Publish(job.sellers, failed and "Item search timed out before completion." or nil)
	end
	local batchDone, batchUpdated, batchFailed = 1, (failed and 0 or 1), (failed and 1 or 0)
	local skipQuickRefreshUI = false
	if job.isQuickRefreshBatch then
		local ids = job.batchIDs or {}
		local scopeStateRef = job.quickRefreshScope and bagScan.quickScopes and bagScan.quickScopes[job.quickRefreshScope] or nil
		batchDone = #ids
		if failed or job.economy ~= ns.DetectActiveEconomy() then
			if job.splitPendingID then
				if scopeStateRef and scopeStateRef.active then
					scopeStateRef.splitAgg = scopeStateRef.splitAgg or {}
					scopeStateRef.splitAgg[job.splitPendingID] = { qty = 0, minPrice = nil, incomplete = true }
				end
				batchDone, batchUpdated, batchFailed = 0, 0, 0
			else
				if job.splitFinalID and scopeStateRef and scopeStateRef.splitAgg then
					scopeStateRef.splitAgg[job.splitFinalID] = nil
				end
				batchUpdated, batchFailed = 0, batchDone
			end
		else
			local ahTbl, activeEcon = activeEconomyPrices()
			local payload = tableValue(rawRows)
			local rows = (payload and type(payload.results) == "table") and payload.results or {}
			local batchComplete = (complete == true) and not (payload and payload.incomplete == true)
			local hasUnknownSecretRow = false
			local agg = {}
			local idSet = job.batchIDSet or {}
			for i = 1, #rows do
				local row = tableValue(rows[i])
				if not row then
					hasUnknownSecretRow = true
				else
					local key = tableValue(row.itemKey)
					if not key then
						hasUnknownSecretRow = true
					else
						local id = safeNumber(key.itemID)
						if not id or id <= 0 or id ~= math.floor(id) then
							hasUnknownSecretRow = true
						else
							local sig, copy = itemKeySignature(key)
							if copy then noteVariant(copy, activeEcon) end
							if idSet[id] then
								local rawQty = row.totalQuantity
								local rawPrice = row.minPrice
								local qty = safeNumber(rawQty)
								local minP = safeNumber(rawPrice)
								local qtyOk = (qty ~= nil)
								local priceOk = (readable(rawPrice) and (rawPrice == nil or minP ~= nil))
								local rec = agg[id]
								if not rec then
									rec = { qty = 0, minPrice = nil, incomplete = false, seenSigs = {} }
									agg[id] = rec
								end
								if not sig or not qtyOk or not priceOk or (qty == 0 and minP and minP > 0) then
									rec.incomplete = true
								elseif rec.seenSigs[sig] then
									if qty > 0 and minP and minP > 0 then
										local unitP = math.max(1, math.floor(minP + 0.5))
										rec.minPrice = rec.minPrice and math.min(rec.minPrice, unitP) or unitP
									end
								else
									rec.seenSigs[sig] = true
									if qty > 0 then
										rec.qty = rec.qty + math.floor(qty)
										if minP and minP > 0 then
											local unitP = math.max(1, math.floor(minP + 0.5))
											rec.minPrice = rec.minPrice and math.min(rec.minPrice, unitP) or unitP
										end
									end
								end
							end
						end
					end
				end
			end
			local stamp = time()
			local changedIDs = {}
			local requeueIDs = nil
			if job.splitPendingID then
				if scopeStateRef then
					local sid = job.splitPendingID
					scopeStateRef.splitAgg = scopeStateRef.splitAgg or {}
					local acc = scopeStateRef.splitAgg[sid]
					local src = agg[sid]
					if src or not batchComplete or hasUnknownSecretRow then
						if not acc then
							acc = { qty = 0, minPrice = nil, incomplete = false }
							scopeStateRef.splitAgg[sid] = acc
						end
						if not batchComplete or hasUnknownSecretRow or (src and src.incomplete) then
							acc.incomplete = true
						end
						if src and not src.incomplete and not acc.incomplete then
							acc.qty = acc.qty + (src.qty or 0)
							if src.minPrice and src.minPrice > 0 then
								acc.minPrice = acc.minPrice and math.min(acc.minPrice, src.minPrice) or src.minPrice
							end
						end
					end
				end
				batchDone, batchUpdated, batchFailed = 0, 0, 0
			else
				if job.splitFinalID and scopeStateRef and scopeStateRef.splitAgg and scopeStateRef.splitAgg[job.splitFinalID] then
					local sid = job.splitFinalID
					local acc = scopeStateRef.splitAgg[sid]
					scopeStateRef.splitAgg[sid] = nil
					local cur = agg[sid]
					if not cur then
						agg[sid] = acc
					else
						if acc.incomplete then cur.incomplete = true end
						if not acc.incomplete then
							cur.qty = (cur.qty or 0) + (acc.qty or 0)
							if acc.minPrice and acc.minPrice > 0 then
								cur.minPrice = cur.minPrice and math.min(cur.minPrice, acc.minPrice) or acc.minPrice
							end
						end
					end
				end
				batchUpdated, batchFailed = 0, 0
				if ahTbl then
					for i = 1, #ids do
						local id = ids[i]
						local rec = agg[id]
						if rec and not rec.incomplete and rec.qty > 0 then
							local writePrice = (rec.minPrice and rec.minPrice > 0) and rec.minPrice or nil
							local itemWide = batchComplete and not hasUnknownSecretRow
								and not MarketScan.HasKnownVariants(id, activeEcon)
							if MarketScan.RecordLiveItemPrice(id, writePrice, rec.qty, {
								stamp = stamp,
								itemWide = itemWide,
								recordHistory = true,
								deferInvalidate = true,
							}) then
								changedIDs[id] = true
							end
							batchUpdated = batchUpdated + 1
						elseif (not rec or not rec.incomplete) and batchComplete and not hasUnknownSecretRow
							and not MarketScan.HasKnownVariants(id, activeEcon) then
							if MarketScan.RecordLiveItemPrice(id, nil, 0, {
								stamp = stamp,
								itemWide = true,
								recordHistory = true,
								deferInvalidate = true,
							}) then
								changedIDs[id] = true
							end
							batchUpdated = batchUpdated + 1
						elseif payload and payload.truncated == true and (not rec or (not rec.incomplete and rec.qty == 0)) then
							requeueIDs = requeueIDs or {}
							requeueIDs[#requeueIDs + 1] = id
						else
							batchFailed = batchFailed + 1
						end
					end
					if next(changedIDs) then
						if ns.InvalidateItemPrices then ns.InvalidateItemPrices(changedIDs)
						elseif ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
						if app.invalidateRecipeStats then app.invalidateRecipeStats("items", changedIDs) end
					end
					if requeueIDs and #requeueIDs > 0 then
						local cah = tableValue(C_AuctionHouse)
						local searchKeysFn = cah and readable(cah.SearchForItemKeys)
							and type(cah.SearchForItemKeys) == "function" and cah.SearchForItemKeys or nil
						local sendSearchFn = cah and readable(cah.SendSearchQuery)
							and type(cah.SendSearchQuery) == "function" and cah.SendSearchQuery or nil
						local requeueJobs = nil
						local parentKeyCount = #(job.batchKeys or {})
						local nextDepth = (job.fallbackDepth or 0) + 1
						if searchKeysFn and (job.fallbackDepth or 0) == 0 and #requeueIDs > 1 and parentKeyCount > 2 then
							local smallerCap = math.max(1, math.min(10, math.floor((parentKeyCount - 1) / 2)))
							requeueJobs = bagScan.buildBatchJobs(
								requeueIDs, job.batchKeysByID, job.economy,
								job.quickRefreshScope, job.item, smallerCap, nextDepth, false
							)
						elseif sendSearchFn then
							requeueJobs = {}
							for r = 1, #requeueIDs do
								local rid = requeueIDs[r]
								local list = job.batchKeysByID and job.batchKeysByID[rid]
								local chosen = (type(list) == "table" and list[1]) or nil
								local sig, fk
								if chosen then sig, fk = itemKeySignature(chosen) end
								if not fk then sig, fk = bagScan.buildBaseKey(rid) end
								requeueJobs[#requeueJobs + 1] = {
									item = ns.ItemName(rid),
									itemID = rid,
									itemKey = fk,
									keySig = sig,
									economy = job.economy,
									targets = {},
									orderBookQty = 1,
									maxPages = 1,
									isQuickRefresh = true,
									quickRefreshScope = job.quickRefreshScope,
								}
							end
						end
						if requeueJobs and #requeueJobs > 0 then
							local insertAt = 1
							while insertAt <= #bagScan.queue do
								local qj = bagScan.queue[insertAt]
								if qj and qj.sniperKind == "check" then
									insertAt = insertAt + 1
								else
									break
								end
							end
							for r = 1, #requeueJobs do
								table.insert(bagScan.queue, insertAt + r - 1, requeueJobs[r])
							end
							batchDone = math.max(0, batchDone - #requeueIDs)
						else
							batchFailed = batchFailed + #requeueIDs
						end
					end
				else
					batchFailed = batchDone
				end
			end
		end
	elseif job.isSniper then
		if job.itemID and not failed then
			if complete and isBaseItemKey(job.itemKey) then
				recordOrderBookLots(job.itemID, lots or {}, whole, job.economy, true, marketMinPrice, marketQty, job.itemKey)
			elseif safeNumber(marketMinPrice) and marketMinPrice > 0 and job.economy == ns.DetectActiveEconomy() then
				MarketScan.RecordLiveItemPrice(job.itemID, marketMinPrice, marketQty or 1, { itemWide = false })
			end
			bagScan.recordedItemID, bagScan.recordedAt = job.itemID, GetTime()
		end
	elseif job.isQuickRefresh then
		local qrWrote = false
		if job.itemID and not failed then
			if isBaseItemKey(job.itemKey) and (complete or #(lots or {}) > 0) then
				if #(lots or {}) > 0 or not MarketScan.HasKnownVariants(job.itemID, job.economy) then
					recordOrderBookLots(job.itemID, lots or {}, whole, job.economy, complete, marketMinPrice, marketQty, job.itemKey)
					qrWrote = (job.economy == ns.DetectActiveEconomy())
				end
			elseif safeNumber(marketMinPrice) and marketMinPrice > 0 and job.economy == ns.DetectActiveEconomy() then
				MarketScan.RecordLiveItemPrice(job.itemID, marketMinPrice, marketQty or 1, { itemWide = false })
				qrWrote = true
			end
			if qrWrote then
				bagScan.recordedItemID, bagScan.recordedAt = job.itemID, GetTime()
			end
		end
		if not failed then
			batchUpdated = qrWrote and 1 or 0
			batchFailed = qrWrote and 0 or 1
		end
	elseif job.itemID and not failed and not job.sellerOnly and isBaseItemKey(job.itemKey) then
		recordOrderBookLots(job.itemID, lots or {}, whole, job.economy, complete, marketMinPrice, marketQty, job.itemKey)
		if complete then bagScan.recordedItemID, bagScan.recordedAt = job.itemID, GetTime() end
	end
	if not failed and not job.isOrderBookScan and not job.isQuickRefresh and job.itemID and (job.sniperKind == "check" or not job.isSniper) then
		if ns.ConsoleEngine and ns.ConsoleEngine.RecordAHScan then
			ns.ConsoleEngine.RecordAHScan("single", { itemID = job.itemID, economy = job.economy })
		end
	end
	if job.isQuickRefresh and job.quickRefreshScope and bagScan.quickScopes then
		local scopeKey = job.quickRefreshScope
		local scopeState = bagScan.quickScopes[scopeKey]
		if scopeState and scopeState.active then
			scopeState.done = (scopeState.done or 0) + batchDone
			scopeState.failed = (scopeState.failed or 0) + batchFailed
			scopeState.updated = (scopeState.updated or 0) + batchUpdated
			local hasMoreForScope = false
			for i = 1, #bagScan.queue do
				local qj = bagScan.queue[i]
				if qj and qj.isQuickRefresh and qj.quickRefreshScope == scopeKey then
					hasMoreForScope = true
					break
				end
			end
			if hasMoreForScope then
				skipQuickRefreshUI = true
				if type(scopeState.onProgress) == "function" then
					pcall(scopeState.onProgress, MarketScan.GetQuickRefreshState(scopeKey))
				end
			else
				scopeState.active = false
				bagScan.quickScopes[scopeKey] = nil
				bagScan.releaseQRChannel()
				local summary = {
					scopeKey = scopeKey,
					label = scopeState.label,
					total = scopeState.total,
					done = scopeState.done,
					updated = scopeState.updated,
					failed = scopeState.failed,
					cancelled = false,
					economy = scopeState.economy,
					itemIDs = scopeState.itemIDs,
				}
				if type(scopeState.onProgress) == "function" then
					pcall(scopeState.onProgress, {
						active = false,
						scopeKey = scopeKey,
						done = scopeState.done,
						total = scopeState.total,
						label = scopeState.label,
					})
				end
				if ns.ConsoleEngine and ns.ConsoleEngine.RecordAHScan then
					ns.ConsoleEngine.RecordAHScan("quick_refresh", {
						scope = scopeKey,
						items = scopeState.updated,
						total = scopeState.total,
						economy = scopeState.economy,
					})
				end
				if type(scopeState.onComplete) == "function" then
					pcall(scopeState.onComplete, summary)
				end
			end
		end
	end
	if type(job.onResult) == "function" then
		pcall(job.onResult, {
			itemID = job.itemID,
			itemKey = job.itemKey,
			isCommodity = job.isCommodity,
			lots = lots or {},
			rawRows = rawRows,
			whole = whole,
			failed = failed == true,
			complete = complete == true,
			marketMinPrice = marketMinPrice,
			marketQty = marketQty,
			economy = job.economy,
		})
	end
	if not job.isSniper then
		for _, target in ipairs(job.targets or {}) do
			local cost, short, kept
			if lots and not failed then
				cost, short = lotsPrice(lots, whole, target.qty)
				kept = lotsFor(lots, target.qty)
			end
			if not cost and not failed then short = target.qty end
			app.costs[target.crate] = app.costs[target.crate] or {}
			app.costs[target.crate][job.item] = {
				qty = target.qty, cost = cost, short = short, failed = failed,
				at = time(), lots = kept, whole = whole,
			}
		end
		if #bagScan.queue == 0 then
			local doneLots = app.lotScanDone or 0
			app.lotScanTotal, app.lotScanDone = 0, 0
			if doneLots > 0 and ns.ConsoleEngine and ns.ConsoleEngine.RecordAHScan then
				ns.ConsoleEngine.RecordAHScan("deep_lot", { items = doneLots, economy = job.economy })
			end
		end
		bagScan.updateBagScanning()
		if not skipQuickRefreshUI and app.refresh then app.refresh() end
		notifyScanProgress()
	elseif #bagScan.queue == 0 then
		local doneLots = app.lotScanDone or 0
		app.lotScanTotal, app.lotScanDone = 0, 0
		if doneLots > 0 and ns.ConsoleEngine and ns.ConsoleEngine.RecordAHScan then
			ns.ConsoleEngine.RecordAHScan("deep_lot", { items = doneLots, economy = job.economy })
		end
	end
	if not bagScan.job then
		nextBagJob(job.isSniper or job.isQuickRefresh)
	end
end

function bagScan.largestQty(job)
	local qty = job.orderBookQty or 0
	for _, target in ipairs(job.targets or {}) do qty = math.max(qty, target.qty) end
	return math.max(1, qty)
end

local function armBagTimeout(job)
	if bagScan.timer then bagScan.timer:Cancel(); bagScan.timer = nil end
	if not (C_Timer and C_Timer.NewTimer) then return end
	local answerWait
	if job and job.isSniper then
		answerWait = bagScan.SNIPER_ANSWER_WAIT
	elseif job and job.isQuickRefresh then
		answerWait = job.isQuickRefreshBatch and 2.5 or 1.5
	else
		answerWait = bagScan.ANSWER_WAIT
	end
	bagScan.timer = C_Timer.NewTimer(answerWait, function()
		if bagScan.job ~= job then return end
		local maxTries
		if job and job.isSniper then
			maxTries = bagScan.SNIPER_TRIES
		elseif job and job.isQuickRefresh then
			maxTries = job.throttled and 2 or 1
		else
			maxTries = bagScan.TRIES
		end
		job.tries = (job.tries or 1) + 1
		if job.tries > maxTries then finishBagJob(nil, nil, true) else sendBagJob(job) end
	end)
end

function bagScan.commodityKind(key)
	local info = C_AuctionHouse.GetItemKeyInfo and tableValue(C_AuctionHouse.GetItemKeyInfo(key))
	local kind = info and info.isCommodity
	if readable(kind) and type(kind) == "boolean" then return kind end
end

sendBagJob = function(job)
	if bagScan.job ~= job then return end
	if job.economy ~= ns.DetectActiveEconomy() then app.cancelOrderBookScan(); return end
	job.attempt = (job.attempt or 0) + 1
	job.stage = nil
	job.browseToken = nil
	local attempt = job.attempt
	if bagScan.timer then bagScan.timer:Cancel(); bagScan.timer = nil end
	if not job.isSniper then notifyScanProgress() end
	bagScan.whenBagScanReady(function()
		if bagScan.job ~= job or job.attempt ~= attempt then return end
		job.quickRefreshFirst = nil
		job.answered, job.received = nil, nil
		job.morePending, job.moreAttempt, job.browseRows = nil, nil, nil
		job.batchPages, job.batchIncomplete = nil, nil
		armBagTimeout(job)
		if job.isQuickRefreshBatch then
			job.stage = "batch_keys"
			ensureMarketScanHooks()
			local cah = tableValue(C_AuctionHouse)
			local searchKeysFn = cah and readable(cah.SearchForItemKeys)
				and type(cah.SearchForItemKeys) == "function" and cah.SearchForItemKeys or nil
			if searchKeysFn and type(job.batchKeys) == "table" and #job.batchKeys > 0 then
				job.browseToken = attempt
				bagScan.itemKeysDispatch = job.batchKeys
				local okCall = pcall(searchKeysFn, job.batchKeys, bagScan.PRICE_SORT)
				bagScan.itemKeysDispatch = nil
				if not okCall then
					job.browseToken = nil
					finishBagJob(nil, nil, true)
				end
			else
				finishBagJob(nil, nil, true)
			end
		elseif job.itemID then
			job.stage = "search"
			local key = job.itemKey or C_AuctionHouse.MakeItemKey(job.itemID)
			job.itemKey = key
			job.isCommodity = bagScan.commodityKind(key)
			if ns.SellerStats and not job.sellers and not job.isSniper and not job.isQuickRefresh then job.sellers = ns.SellerStats.Begin(key, job.economy) end
			local hasResults = C_AuctionHouse.HasSearchResults and C_AuctionHouse.HasSearchResults(key)
			if job.isSniper and job.isCommodity ~= true and C_AuctionHouse.SendSearchQuery then
				C_AuctionHouse.SendSearchQuery(key, bagScan.PRICE_SORT, true)
			elseif hasResults and job.isCommodity == true and C_AuctionHouse.RefreshCommoditySearchResults then
				C_AuctionHouse.RefreshCommoditySearchResults(job.itemID)
			elseif hasResults and job.isCommodity == false and C_AuctionHouse.RefreshItemSearchResults then
				C_AuctionHouse.RefreshItemSearchResults(key)
			elseif C_AuctionHouse.SendSearchQuery then
				C_AuctionHouse.SendSearchQuery(key, bagScan.PRICE_SORT, job.isSniper == true)
			else finishBagJob(nil, nil, true)
			end
		else
			job.stage = "browse"
			ensureMarketScanHooks()
			local query = { searchString = job.item, sorts = bagScan.PRICE_SORT, filters = {}, itemClassFilters = {} }
			job.browseToken, bagBrowseDispatch = attempt, query
			C_AuctionHouse.SendBrowseQuery(query)
			bagBrowseDispatch = nil
		end
	end, job)
end

function bagScan.restoreAHView()
	local ah = AuctionHouseFrame
	if not (ah and ah:IsShown() and ah.RefreshSearchResults and AuctionHouseSearchContext) then return end
	local buy = ah.CommoditiesBuyFrame
	if buy and buy:IsShown() and buy:GetItemID() then
		ah:RefreshSearchResults(AuctionHouseSearchContext.BuyCommodities, C_AuctionHouse.MakeItemKey(buy:GetItemID()))
	elseif ah.ItemBuyFrame and ah.ItemBuyFrame:IsShown() and ah.ItemBuyFrame.GetItemKey and ah.ItemBuyFrame:GetItemKey() then
		ah:RefreshSearchResults(AuctionHouseSearchContext.BuyItems, ah.ItemBuyFrame:GetItemKey())
	elseif ah.BrowseResultsFrame and ah.BrowseResultsFrame:IsShown() and ah.SearchBar then
		local text = ah.SearchBar.SearchBox:GetText()
		if text and text:match("%S") then ah.SearchBar:StartSearch() end
	end
end

nextBagJob = function(prevWasSniper)
	local job = table.remove(bagScan.queue, 1)
	if not job then
		if not prevWasSniper then bagScan.restoreAHView() end
		return
	end
	local ahOpen, hasModernAH = MarketScan.IsAHOpen()
	if not (ahOpen and hasModernAH) then
		local cancelledSniper
		if job.isSniper and type(job.onResult) == "function" then
			cancelledSniper = { job }
		end
		for i = 1, #bagScan.queue do
			local qJob = bagScan.queue[i]
			if qJob and qJob.isSniper and type(qJob.onResult) == "function" then
				cancelledSniper = cancelledSniper or {}
				cancelledSniper[#cancelledSniper + 1] = qJob
			end
		end
		wipe(bagScan.queue)
		local cancelledScopes
		if bagScan.quickScopes then
			for k, st in pairs(bagScan.quickScopes) do
				bagScan.quickScopes[k] = nil
				if type(st) == "table" then
					st.active = false
					cancelledScopes = cancelledScopes or {}
					cancelledScopes[#cancelledScopes + 1] = st
				end
			end
		end
		bagScan.releaseQRChannel()
		wipe(app.scanning)
		if cancelledSniper then
			for i = 1, #cancelledSniper do
				local cJob = cancelledSniper[i]
				pcall(cJob.onResult, { cancelled = true, itemID = cJob.itemID, itemKey = cJob.itemKey })
			end
		end
		bagScan.notifyCancelledScopes(cancelledScopes)
		if not job.isSniper or cancelledScopes then
			if not job.isSniper and not job.isQuickRefresh then say(L.openAH) end
			if app.refresh then app.refresh() end
			if cancelledScopes then notifyScanProgress() end
		end
		return
	end
	bagScan.job = job
	job.economy = job.economy or ns.DetectActiveEconomy()
	if job.economy ~= ns.DetectActiveEconomy() then app.cancelOrderBookScan(); return end
	if not job.isQuickRefreshBatch then
		job.itemID = job.itemID or lookupID(job.item)
	end
	if not job.isSniper and not job.isQuickRefresh and app.refresh then app.refresh() end
	sendBagJob(job)
end

function bagScan.scanQuickRefreshBatch(updated, addedBatch)
	local job = bagScan.job
	if not job or not job.isQuickRefreshBatch or job.stage ~= "batch_keys"
		or not job.browseToken or not job.answered then
		return
	end
	if job.economy ~= ns.DetectActiveEconomy() then
		app.cancelOrderBookScan()
		return
	end
	local cah = tableValue(C_AuctionHouse)
	local getBrowseFn = cah and readable(cah.GetBrowseResults)
		and type(cah.GetBrowseResults) == "function" and cah.GetBrowseResults or nil
	local results = job.browseRows
	if updated or not results then
		results = {}
		job.morePending = nil
		if not getBrowseFn then
			finishBagJob(nil, nil, true)
			return
		end
		local okR, rawRes = pcall(getBrowseFn)
		if not okR or not readable(rawRes) then
			job.batchIncomplete = true
		elseif type(rawRes) == "table" then
			for i = 1, #rawRes do
				results[#results + 1] = rawRes[i]
			end
		elseif rawRes ~= nil then
			job.batchIncomplete = true
		end
		job.browseRows = results
		job.batchPages = 1
	else
		if addedBatch ~= nil then
			local addedTbl = tableValue(addedBatch)
			if addedTbl then
				for i = 1, #addedTbl do
					results[#results + 1] = addedTbl[i]
				end
			else
				job.batchIncomplete = true
			end
		elseif getBrowseFn then
			local okR, rawRes = pcall(getBrowseFn)
			if okR and readable(rawRes) and type(rawRes) == "table" then
				results = {}
				for i = 1, #rawRes do
					results[#results + 1] = rawRes[i]
				end
				job.browseRows = results
			elseif not okR or not readable(rawRes) then
				job.batchIncomplete = true
			end
		end
		job.batchPages = (job.batchPages or 1) + 1
	end

	local hasFullFn = cah and readable(cah.HasFullBrowseResults)
		and type(cah.HasFullBrowseResults) == "function" and cah.HasFullBrowseResults or nil
	local full = true
	if hasFullFn then
		local okF, rawFull = pcall(hasFullFn)
		if okF and readable(rawFull) and type(rawFull) == "boolean" then
			full = rawFull
		else
			full = false
			job.batchIncomplete = true
		end
	end

	if not full then
		local reqMoreFn = cah and readable(cah.RequestMoreBrowseResults)
			and type(cah.RequestMoreBrowseResults) == "function" and cah.RequestMoreBrowseResults or nil
		local maxPages = job.maxPages or 4
		local count = #results
		local stalled = (job.morePending ~= nil and count <= job.morePending)
		if reqMoreFn and (job.batchPages or 1) < maxPages and not stalled then
			job.morePending = count
			job.moreAttempt = (job.moreAttempt or 0) + 1
			local moreAttempt = job.moreAttempt
			local token = job.browseToken
			if bagScan.timer then bagScan.timer:Cancel(); bagScan.timer = nil end
			bagScan.whenBagScanReady(function()
				if bagScan.job == job and job.browseToken == token and job.morePending == count and job.moreAttempt == moreAttempt then
					armBagTimeout(job)
					local okM = pcall(reqMoreFn)
					if not okM then
						finishBagJob(nil, nil, false, false, nil, nil, {
							results = job.browseRows or {},
							incomplete = true,
							truncated = not job.batchIncomplete,
						})
					end
				end
			end, job, moreAttempt)
			return
		end
	end

	local batchComplete = full and not job.batchIncomplete
	finishBagJob(nil, nil, false, batchComplete, nil, nil, {
		results = results,
		incomplete = not batchComplete,
		truncated = (not full) and (not job.batchIncomplete),
	})
end

local function scanBrowsed(addedBatch)
	local job = bagScan.job
	if not job or job.stage ~= "browse" or job.itemID or not job.browseToken or not job.answered then return end
	if job.economy ~= ns.DetectActiveEconomy() then app.cancelOrderBookScan(); return end
	local results, added = job.browseRows, tableValue(addedBatch)
	if results and added then
		for _, row in ipairs(added) do results[#results + 1] = row end
	else
		local snapshot = tableValue(C_AuctionHouse.GetBrowseResults())
		if snapshot and (not results or #snapshot >= #results) then
			results = {}
			for _, row in ipairs(snapshot) do results[#results + 1] = row end
		end
	end
	job.browseRows = results
	local full = C_AuctionHouse.HasFullBrowseResults and C_AuctionHouse.HasFullBrowseResults()
	full = readable(full) and full == true
	local wantedName = normalizedSearchName(job.item)
	local selectedKey, selectedID, unknownName
	local unknownItem = not results
	local incompleteItems = {}
	for _, result in ipairs(results or {}) do
		local key = tableValue(result) and tableValue(result.itemKey)
		local itemID = key and safeNumber(key.itemID)
		local _, copy = itemKeySignature(key)
		noteVariant(copy, job.economy)
		if not itemID or itemID <= 0 then
			unknownItem = true
		elseif not copy then
			incompleteItems[itemID] = true
		elseif not selectedKey then
			local info = C_AuctionHouse.GetItemKeyInfo and tableValue(C_AuctionHouse.GetItemKeyInfo(key))
			local name = info and info.itemName
			if not isItemSearchName(name) then
				unknownName = true
				name = ns.ItemName(itemID)
			end
			if normalizedSearchName(name) == wantedName then
				selectedKey, selectedID = key, itemID
			end
		end
	end
	if selectedKey then
		if ns.SellerStats then
			local observedKeys, activeVariants = {}, {}
			for _, result in ipairs(results) do
				local key = tableValue(result) and tableValue(result.itemKey)
				local signature, copy = itemKeySignature(key)
				if copy and copy.itemID == selectedID then
					observedKeys[signature] = copy
					local qty = safeNumber(result.totalQuantity)
					if not isBaseItemKey(copy) and qty and qty > 0 then activeVariants[signature] = true end
				end
			end
			ns.SellerStats.MergeBrowseKeys(job.economy, observedKeys, activeVariants)
			if unknownItem or incompleteItems[selectedID] or not full then
				ns.SellerStats.NoteIncompleteCoverage(selectedID, job.economy)
			end
		end
		job.itemID, job.itemKey, job.tries = selectedID, selectedKey, nil
		app.itemIDs[job.item] = selectedID
		sendBagJob(job)
	elseif full and not unknownItem and not unknownName and not next(incompleteItems) then
		finishBagJob(nil)
	elseif not full and C_AuctionHouse.RequestMoreBrowseResults then
		local count = results and #results or 0
		if job.morePending == count then return end
		job.morePending = count
		local token = job.browseToken
		if bagScan.timer then bagScan.timer:Cancel(); bagScan.timer = nil end
		bagScan.whenBagScanReady(function()
			if not job.itemID and job.browseToken == token and job.morePending == count then
				armBagTimeout(job)
				C_AuctionHouse.RequestMoreBrowseResults()
			end
		end, job)
	end
end

local function scanCommodity(itemID)
	local job = bagScan.job
	if not job or job.stage ~= "search" or job.itemID ~= itemID or not job.received then return end
	if job.economy ~= ns.DetectActiveEconomy() then app.cancelOrderBookScan(); return end
	if ns.SellerStats then ns.SellerStats.Commodity(job.itemKey, job.economy); job.sellers = nil end
	local lots, marketQty, marketMinPrice = {}, 0, nil
	local rawRows = job.collectRawRows and {} or nil
	local num = C_AuctionHouse.GetNumCommoditySearchResults and safeNumber(C_AuctionHouse.GetNumCommoditySearchResults(itemID))
	if not num or not C_AuctionHouse.GetCommoditySearchResultInfo then finishBagJob(nil, nil, true); return end
	local valid = true
	for i = 1, num do
		local info = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, i)
		local lot, readableLot, qty, price = readSearchLot(info, true)
		valid = valid and readableLot
		marketQty, marketMinPrice = addMarketLot(marketQty, marketMinPrice, qty, price, true)
		if lot then lots[#lots + 1] = lot end
		if rawRows and readableLot and price and price > 0 and qty and qty > 0 then
			rawRows[#rawRows + 1] = {
				unitPrice = price,
				quantity = qty,
				competitorQty = lot and lot.n or 0,
			}
		end
	end
	job.pagesFetched = (job.pagesFetched or 0) + 1
	local _, short = lotsPrice(lots, false, bagScan.largestQty(job))
	local full = C_AuctionHouse.HasFullCommoditySearchResults and C_AuctionHouse.HasFullCommoditySearchResults(itemID)
	full = readable(full) and full == true
	local maxPages = job.maxPages or 20
	local underPageCap = job.pagesFetched < maxPages
	local stalled = job.morePending and num <= job.morePending
	if short and not full and underPageCap and not stalled and C_AuctionHouse.RequestMoreCommoditySearchResults then
		job.morePending = num
		if bagScan.timer then bagScan.timer:Cancel(); bagScan.timer = nil end
		bagScan.whenBagScanReady(function()
			if bagScan.job == job then
				armBagTimeout(job)
				C_AuctionHouse.RequestMoreCommoditySearchResults(itemID)
			end
		end, job)
		return
	end
	finishBagJob(lots, false, nil, full and valid and not stalled, marketMinPrice, marketQty, rawRows)
end

local function scanItems(itemKey, precomputedSig)
	local job = bagScan.job
	if not job or job.stage ~= "search" then return end
	if job.economy ~= ns.DetectActiveEconomy() then app.cancelOrderBookScan(); return end
	local signature = precomputedSig or itemKeySignature(itemKey)
	local jobSig = job.keySig or itemKeySignature(job.itemKey)
	if jobSig then job.keySig = jobSig end
	if not signature or signature ~= jobSig then return end
	local lots, valid, marketQty, marketMinPrice = {}, true, 0, nil
	local rows = job.sellers and {} or nil
	local rawRows = job.collectRawRows and {} or nil
	local hasSupply = false
	local num = C_AuctionHouse.GetNumItemSearchResults and safeNumber(C_AuctionHouse.GetNumItemSearchResults(itemKey))
	if not num or not C_AuctionHouse.GetItemSearchResultInfo then finishBagJob(nil, nil, true); return end
	for i = 1, num do
		local row = tableValue(C_AuctionHouse.GetItemSearchResultInfo(itemKey, i))
		if rows then rows[#rows + 1] = row or false end
		local lot, readableLot, qty, price, lotQ = readSearchLot(row, false, job.itemID)
		if not hasSupply then
			local rowQty = qty or (row and safeNumber(row.quantity))
			hasSupply = rowQty ~= nil and rowQty > 0
		end
		valid = valid and readableLot
		marketQty, marketMinPrice = addMarketLot(marketQty, marketMinPrice, qty, price, false, lotQ)
		if lot then lots[#lots + 1] = lot end
		if rawRows and row then
			local aid = safeNumber(row.auctionID)
			local buyout = safeNumber(row.buyoutAmount)
			local rLotQty = lotQ or resolveItemAuctionLotQty(job.itemID, row, aid)
			local rLink = readable(row.itemLink) and type(row.itemLink) == "string" and row.itemLink or nil
			local ownerReadable = readable(row.containsOwnerItem)
			local acctReadable = readable(row.containsAccountItem)
			local numOwnerReadable = readable(row.numOwnerItems)
			local numOwner = numOwnerReadable and (safeNumber(row.numOwnerItems) or 0) or nil
			local containsAcct = (not acctReadable) or (row.containsAccountItem == true)
			local owned = (not ownerReadable)
				or (not acctReadable)
				or (not numOwnerReadable)
				or (row.containsOwnerItem == true)
				or (row.containsAccountItem == true)
				or ((numOwner or 0) > 0)
			if aid and buyout and buyout > 0 then
				rawRows[#rawRows + 1] = {
					auctionID = aid,
					buyoutAmount = buyout,
					quantity = rLotQty or 1,
					itemLink = rLink,
					itemKey = tableValue(row.itemKey) or job.itemKey,
					quality = safeNumber(row.quality),
					containsOwnerItem = owned,
					containsAccountItem = containsAcct,
					numOwnerItems = numOwnerReadable and (numOwner or 0) or nil,
				}
			end
		end
	end
	job.pagesFetched = (job.pagesFetched or 0) + 1
	local full = C_AuctionHouse.HasFullItemSearchResults and C_AuctionHouse.HasFullItemSearchResults(itemKey)
	full = readable(full) and full == true
	if hasSupply then noteVariant(job.itemKey, job.economy) end
	if job.sellers then ns.SellerStats.Observe(job.sellers, rows, full, hasSupply) end
	table.sort(lots, function(a, b) return a.price / (a.lotQty or a.n) < b.price / (b.lotQty or b.n) end)
	local _, short = lotsPrice(lots, true, bagScan.largestQty(job))
	local maxPages = job.maxPages or 20
	local underPageCap = job.pagesFetched < maxPages
	local stalled = job.morePending and num <= job.morePending
	if (short or job.countSellers) and not full and underPageCap and not stalled and C_AuctionHouse.RequestMoreItemSearchResults then
		job.morePending = num
		if bagScan.timer then bagScan.timer:Cancel(); bagScan.timer = nil end
		bagScan.whenBagScanReady(function()
			if bagScan.job == job then
				armBagTimeout(job)
				C_AuctionHouse.RequestMoreItemSearchResults(job.itemKey)
			end
		end, job)
		return
	end
	finishBagJob(lots, true, nil, full and valid and not stalled, marketMinPrice, marketQty, rawRows)
end

local function queueBagCrate(crate, counts, jobsByItem)
	app.folded[crate.name] = nil
	for _, b in ipairs(crate.bundles) do
		local missing = math.max(0, b.count - (counts[b.name] or 0))
		if missing > 0 then
			local job = jobsByItem and jobsByItem[b.name] or nil
			if not job and not jobsByItem then
				if bagScan.job and bagScan.job.item == b.name then
					job = bagScan.job
				else
					for i = 1, #bagScan.queue do
						local j = bagScan.queue[i]
						if j and j.item == b.name then
							job = j
							break
						end
					end
				end
			end
			if not job then
				job = { item = b.name, targets = {} }
				bagScan.queue[#bagScan.queue + 1] = job
				if jobsByItem then jobsByItem[b.name] = job end
			end
			local joined = false
			for _, target in ipairs(job.targets) do
				if target.crate == crate.name then target.qty, joined = missing, true end
			end
			if not joined then job.targets[#job.targets + 1] = { crate = crate.name, qty = missing } end
		end
	end
end

local function scanBagCrates(crates)
	if not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) then
		say(L.openAH)
		return
	end
	marketScan._ahCloseRefreshCoalesce = false
	invalidatePendingSearch()
	app.cancelMarketScan(false)
	local counts = ownedCounts()
	local jobsByItem = {}
	if bagScan.job and bagScan.job.item then
		jobsByItem[bagScan.job.item] = bagScan.job
	end
	for i = 1, #bagScan.queue do
		local j = bagScan.queue[i]
		if j and j.item then jobsByItem[j.item] = j end
	end
	for _, crate in ipairs(crates or bagCrates()) do queueBagCrate(crate, counts, jobsByItem) end
	bagScan.updateBagScanning()
	if app.refresh then app.refresh() end
	if not bagScan.job then nextBagJob() end
end

function app.cancelOrderBookScan()
	local hadActiveWork = (bagScan.job ~= nil or #bagScan.queue > 0 or next(app.scanning) ~= nil or (app.lotScanTotal or 0) > 0 or bagScan.timer ~= nil)
	if not hadActiveWork and bagScan.quickScopes and next(bagScan.quickScopes) ~= nil then
		hadActiveWork = true
	end
	invalidatePendingSearch()
	if bagScan.timer then bagScan.timer:Cancel(); bagScan.timer = nil end
	if bagScan.job and bagScan.job.sellers and ns.SellerStats then
		ns.SellerStats.Publish(bagScan.job.sellers, "Item search was cancelled before completion.")
	end
	local cancelledSniper
	if bagScan.job and bagScan.job.isSniper and type(bagScan.job.onResult) == "function" then
		cancelledSniper = { bagScan.job }
	end
	for i = 1, #bagScan.queue do
		local qJob = bagScan.queue[i]
		if qJob and qJob.isSniper and type(qJob.onResult) == "function" then
			cancelledSniper = cancelledSniper or {}
			cancelledSniper[#cancelledSniper + 1] = qJob
		end
	end
	bagScan.job, bagScan.onReady, bagScan.itemKeysDispatch, bagScan.wedgeSince, bagScan.wedgeJob = nil, nil, nil, nil, nil
	wipe(bagScan.queue)
	local cancelledScopes
	if bagScan.quickScopes then
		for k, st in pairs(bagScan.quickScopes) do
			bagScan.quickScopes[k] = nil
			if type(st) == "table" then
				st.active = false
				cancelledScopes = cancelledScopes or {}
				cancelledScopes[#cancelledScopes + 1] = st
			end
		end
	end
	bagScan.releaseQRChannel()
	wipe(app.scanning)
	app.lotScanTotal, app.lotScanDone = 0, 0
	if cancelledSniper then
		for i = 1, #cancelledSniper do
			local cJob = cancelledSniper[i]
			pcall(cJob.onResult, { cancelled = true, itemID = cJob.itemID, itemKey = cJob.itemKey })
		end
	end
	bagScan.notifyCancelledScopes(cancelledScopes)
	if hadActiveWork then marketScan.requestRefresh() end
	notifyScanProgress()
end

function app.scanOrderBookItems(itemIDList, maxUnitsPerItem, options)
	marketScan._ahCloseRefreshCoalesce = false
	invalidatePendingSearch()
	if app.lotScanTotal > 0 then
		app.cancelOrderBookScan()
		say("Stopped Deep AH Lot Scan.")
		return
	end
	local ahOpen, hasModernAH = MarketScan.IsAHOpen()
	if not (ahOpen and hasModernAH) then
		say("Open the Auction House to scan live multi-price order-book lots (Local Snapshot / saved AH stock counts are active right now).")
		return
	end
	app.cancelMarketScan(false)
	local countSellers = type(options) == "table" and options.sellers == true
	local queued = {}
	local activeJob = bagScan.job
	if activeJob and activeJob.itemID then
		local signature = itemKeySignature(activeJob.itemKey or C_AuctionHouse.MakeItemKey(activeJob.itemID))
		if signature then queued[signature] = activeJob end
	end
	for i = 1, #bagScan.queue do
		local job = bagScan.queue[i]
		if job and job.itemID then
			local signature = itemKeySignature(job.itemKey or C_AuctionHouse.MakeItemKey(job.itemID))
			if signature then queued[signature] = job end
		end
	end
	local added = 0
	local economy = ns.DetectActiveEconomy()
	for _, value in ipairs(itemIDList or {}) do
		local id = safeNumber(value)
		local _, copy
		if not id then _, copy = itemKeySignature(value); id = copy and copy.itemID end
		if id and id > 0 and not (ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[id]) then
			local keys = copy and {copy} or countSellers and ns.SellerStats and ns.SellerStats.GetKeys(id, economy) or {}
			if #keys == 0 then keys = {C_AuctionHouse.MakeItemKey(id)} end
			for _, key in ipairs(keys) do
				local sig, fullKey = itemKeySignature(key)
				if sig and queued[sig] then
					if countSellers then queued[sig].countSellers = true end
				elseif sig then
					local job = {
						item = ns.ItemName(id), itemID = id, itemKey = fullKey, economy = economy,
						targets = {}, orderBookQty = maxUnitsPerItem or 400, isOrderBookScan = true,
						countSellers = countSellers,
						sellerOnly = #keys > 1 or (fullKey.itemLevel or 0) ~= 0 or (fullKey.itemSuffix or 0) ~= 0 or (fullKey.battlePetSpeciesID or 0) ~= 0,
					}
					queued[sig] = job
					bagScan.queue[#bagScan.queue + 1] = job
					added = added + 1
				end
			end
		end
	end
	if added == 0 then
		say("No candidate items to scan.")
		return
	end
	app.lotScanTotal = added
	app.lotScanDone = 0
	say(string.format("Deep scanning multi-price AH order-book lots for %d candidate items…", added))
	if app.refresh then app.refresh() end
	if not bagScan.job then nextBagJob() end
end

function MarketScan.CancelSniperQueue()
	for i = #bagScan.queue, 1, -1 do
		if bagScan.queue[i] and bagScan.queue[i].sniperKind == "queue" then
			table.remove(bagScan.queue, i)
		end
	end
	if bagScan.job and bagScan.job.sniperKind == "queue" then
		if bagScan.timer then bagScan.timer:Cancel(); bagScan.timer = nil end
		bagScan.job, bagScan.onReady, bagScan.wedgeSince, bagScan.wedgeJob = nil, nil, nil, nil
		if #bagScan.queue > 0 then
			nextBagJob(true)
		end
	end
end

function MarketScan.CancelSniperCheck()
	local cancelled = false
	for i = #bagScan.queue, 1, -1 do
		if bagScan.queue[i] and bagScan.queue[i].sniperKind == "check" then
			table.remove(bagScan.queue, i)
			cancelled = true
		end
	end
	if bagScan.job and bagScan.job.sniperKind == "check" then
		if bagScan.timer then bagScan.timer:Cancel(); bagScan.timer = nil end
		bagScan.job, bagScan.onReady, bagScan.wedgeSince, bagScan.wedgeJob = nil, nil, nil, nil
		cancelled = true
		if #bagScan.queue > 0 then
			nextBagJob(true)
		end
	end
	return cancelled
end

function MarketScan.StartSniperQueue(items, onResult, opts)
	local ahOpen, hasModernAH = MarketScan.IsAHOpen()
	if not (ahOpen and hasModernAH) then
		return false, "ah_closed"
	end
	MarketScan.CancelSniperQueue()
	local maxPages = (tableValue(opts) and safeNumber(opts.maxPages)) or 1
	if maxPages < 1 then maxPages = 1 end
	local economy = ns.DetectActiveEconomy()
	local added = 0
	for _, value in ipairs(tableValue(items) or {}) do
		local id = safeNumber(value)
		local _, copy
		if not id then _, copy = itemKeySignature(value); id = copy and copy.itemID end
		if id and id > 0 then
			local key = copy or (C_AuctionHouse.MakeItemKey and C_AuctionHouse.MakeItemKey(id)) or { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
			local sig, fullKey = itemKeySignature(key)
			if fullKey then
				bagScan.queue[#bagScan.queue + 1] = {
					item = ns.ItemName(id),
					itemID = id,
					itemKey = fullKey,
					keySig = sig,
					economy = economy,
					targets = {},
					orderBookQty = math.huge,
					maxPages = maxPages,
					collectRawRows = true,
					isSniper = true,
					sniperKind = "queue",
					onResult = onResult,
				}
				added = added + 1
			end
		end
	end
	if added == 0 then return false, "empty" end
	if not bagScan.job then nextBagJob(true) end
	return true, added
end

function MarketScan.CheckItemLive(itemIDOrKey, onResult)
	local ahOpen, hasModernAH = MarketScan.IsAHOpen()
	if not (ahOpen and hasModernAH) then
		return false, "ah_closed"
	end
	local id = safeNumber(itemIDOrKey)
	local _, copy
	if not id then _, copy = itemKeySignature(itemIDOrKey); id = copy and copy.itemID end
	if not id or id <= 0 then return false, "invalid_item" end
	local key = copy or (C_AuctionHouse.MakeItemKey and C_AuctionHouse.MakeItemKey(id)) or { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
	local sig, fullKey = itemKeySignature(key)
	if not fullKey then return false, "invalid_key" end
	-- Preempt active AH browse immediately so partial deals flush and AHChannel/throttle free up
	if marketScan.active then
		app.cancelMarketScan(true)
	end
	-- Purge stale queued interactive checks and preempt any active bagScan.job immediately
	local cancelledChecks
	for i = #bagScan.queue, 1, -1 do
		local qJob = bagScan.queue[i]
		if qJob and qJob.sniperKind == "check" then
			table.remove(bagScan.queue, i)
			if type(qJob.onResult) == "function" then
				cancelledChecks = cancelledChecks or {}
				cancelledChecks[#cancelledChecks + 1] = qJob
			end
		end
	end
	local prevJob = bagScan.job
	if prevJob then
		if bagScan.timer then bagScan.timer:Cancel(); bagScan.timer = nil end
		bagScan.onReady = nil
		bagScan.job = nil
		bagScan.wedgeSince, bagScan.wedgeJob = nil, nil
		if prevJob.sniperKind == "check" then
			if type(prevJob.onResult) == "function" then
				cancelledChecks = cancelledChecks or {}
				cancelledChecks[#cancelledChecks + 1] = prevJob
			end
		else
			prevJob.stage = nil
			prevJob.answered = nil
			prevJob.received = nil
			prevJob.morePending = nil
			prevJob.browseToken = nil
			prevJob.tries = nil
			prevJob.pagesFetched = nil
			prevJob.browseRows = nil
			prevJob.batchPages = nil
			prevJob.batchIncomplete = nil
			table.insert(bagScan.queue, 1, prevJob)
		end
	end
	if cancelledChecks then
		for i = 1, #cancelledChecks do
			local cJob = cancelledChecks[i]
			pcall(cJob.onResult, { cancelled = true, itemID = cJob.itemID, itemKey = cJob.itemKey })
		end
	end
	local job = {
		item = ns.ItemName(id),
		itemID = id,
		itemKey = fullKey,
		keySig = sig,
		economy = ns.DetectActiveEconomy(),
		targets = {},
		orderBookQty = math.huge,
		maxPages = 1,
		collectRawRows = true,
		isSniper = true,
		sniperKind = "check",
		onResult = onResult,
	}
	table.insert(bagScan.queue, 1, job)
	nextBagJob(true)
	return true
end

function MarketScan.GetQuickRefreshState(scopeKey)
	local scopes = bagScan.quickScopes
	if not scopes then return nil end
	local st = nil
	if readable(scopeKey) and type(scopeKey) == "string" and scopeKey ~= "" then
		st = scopes[scopeKey]
	else
		local curJob = bagScan.job
		if curJob and curJob.isQuickRefresh and curJob.quickRefreshScope then
			st = scopes[curJob.quickRefreshScope]
		end
		if not st then
			for _, candidate in pairs(scopes) do
				if type(candidate) == "table" and candidate.active then
					st = candidate
					break
				end
			end
		end
	end
	if not st or not st.active then return nil end
	local view = st._stateView
	if not view then
		view = { active = true }
		st._stateView = view
	end
	view.active = true
	view.scopeKey = st.scopeKey
	view.done = st.done or 0
	view.total = st.total or 0
	view.label = st.label or st.scopeKey
	return view
end

function MarketScan.CancelQuickRefresh(scopeKey)
	local matchAll = (scopeKey == nil)
	if not matchAll and (not readable(scopeKey) or type(scopeKey) ~= "string" or scopeKey == "") then
		return false
	end
	local cancelled = false
	for i = #bagScan.queue, 1, -1 do
		local qJob = bagScan.queue[i]
		if qJob and qJob.isQuickRefresh and (matchAll or qJob.quickRefreshScope == scopeKey) then
			table.remove(bagScan.queue, i)
			cancelled = true
		end
	end
	local activeMatched = bagScan.job and bagScan.job.isQuickRefresh
		and (matchAll or bagScan.job.quickRefreshScope == scopeKey)
	if activeMatched then
		if bagScan.timer then bagScan.timer:Cancel(); bagScan.timer = nil end
		bagScan.onReady = nil
		if bagScan.job.sellers and ns.SellerStats then
			ns.SellerStats.Publish(bagScan.job.sellers, "Item search was cancelled before completion.")
		end
		bagScan.job = nil
		bagScan.itemKeysDispatch = nil
		bagScan.wedgeSince, bagScan.wedgeJob = nil, nil
		cancelled = true
	end
	local cancelledStates = nil
	if bagScan.quickScopes then
		for k, st in pairs(bagScan.quickScopes) do
			if matchAll or k == scopeKey then
				bagScan.quickScopes[k] = nil
				if type(st) == "table" then
					st.active = false
					cancelledStates = cancelledStates or {}
					cancelledStates[#cancelledStates + 1] = st
				end
				cancelled = true
			end
		end
	end
	if not cancelled then return false end
	bagScan.releaseQRChannel()
	bagScan.notifyCancelledScopes(cancelledStates)
	marketScan.requestRefresh()
	notifyScanProgress()
	if activeMatched and #bagScan.queue > 0 then
		nextBagJob(true)
	end
	return true
end

function MarketScan.StartScopedQuickRefresh(itemIDList, opts)
	local o = tableValue(opts) or {}
	local scopeKey = (readable(o.scopeKey) and type(o.scopeKey) == "string" and o.scopeKey ~= "")
		and o.scopeKey or "quick_refresh"
	local label = (readable(o.label) and type(o.label) == "string" and o.label ~= "")
		and o.label or scopeKey
	local keepVendor = tableValue(o.keepVendorTargets)
	local onProgress = (type(o.onProgress) == "function") and o.onProgress or nil
	local onComplete = (type(o.onComplete) == "function") and o.onComplete or nil

	if MarketScan.GetQuickRefreshState(scopeKey) ~= nil then
		MarketScan.CancelQuickRefresh(scopeKey)
		return true, "cancelled"
	end

	local ahOpen, hasModernAH = MarketScan.IsAHOpen()
	local cah = hasModernAH and tableValue(C_AuctionHouse) or nil
	if not (ahOpen and cah) then
		return false, "ah_closed"
	end
	if ns.AHChannel and ns.AHChannel.IsBusy and ns.AHChannel.IsBusy("market_scan") then
		return false, "busy"
	end

	local seen = {}
	local validIDs = {}
	local suppliedKeysByID = {}
	for _, rawVal in ipairs(tableValue(itemIDList) or {}) do
		local id = safeNumber(rawVal)
		local suppliedKey = nil
		if id and id > 0 then
			id = math.floor(id)
		else
			local _, copy = itemKeySignature(rawVal)
			if copy and copy.itemID and copy.itemID > 0 then
				id = math.floor(copy.itemID)
				suppliedKey = copy
			end
		end
		if id and id > 0 then
			local isVendor = (ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[id] ~= nil) and true or false
			if (not isVendor) or (keepVendor and keepVendor[id]) then
				if not seen[id] then
					seen[id] = true
					validIDs[#validIDs + 1] = id
				end
				if suppliedKey then
					local list = suppliedKeysByID[id]
					if not list then
						list = {}
						suppliedKeysByID[id] = list
					end
					list[#list + 1] = suppliedKey
				end
			end
		end
	end
	if #validIDs == 0 then
		return false, "empty"
	end

	marketScan._ahCloseRefreshCoalesce = false
	invalidatePendingSearch()
	if marketScan.active then
		app.cancelMarketScan(true)
	end
	if ns.AHChannel and ns.AHChannel.TryAcquire then
		local okCh = ns.AHChannel.TryAcquire("market_scan", "quick_refresh")
		if not okCh then
			return false, "busy"
		end
	end

	local economy = ns.DetectActiveEconomy()
	bagScan.quickScopes = bagScan.quickScopes or {}
	bagScan.quickScopes[scopeKey] = {
		active = true,
		scopeKey = scopeKey,
		label = label,
		total = #validIDs,
		done = 0,
		updated = 0,
		failed = 0,
		economy = economy,
		onProgress = onProgress,
		onComplete = onComplete,
		itemIDs = validIDs,
		splitAgg = {},
	}

	local searchKeysFn = readable(cah.SearchForItemKeys) and type(cah.SearchForItemKeys) == "function" and cah.SearchForItemKeys or nil
	local newJobs
	if searchKeysFn then
		local keysByID = {}
		for i = 1, #validIDs do
			local id = validIDs[i]
			keysByID[id] = bagScan.expandKeysForID(id, economy, suppliedKeysByID[id])
		end
		newJobs = bagScan.buildBatchJobs(validIDs, keysByID, economy, scopeKey, label, 50, 0, true)
	else
		newJobs = {}
		for i = 1, #validIDs do
			local id = validIDs[i]
			local supplied = suppliedKeysByID[id] and suppliedKeysByID[id][1] or nil
			local sig, fullKey
			if supplied then
				sig, fullKey = itemKeySignature(supplied)
			end
			if not fullKey then
				sig, fullKey = bagScan.buildBaseKey(id)
			end
			newJobs[#newJobs + 1] = {
				item = ns.ItemName(id),
				itemID = id,
				itemKey = fullKey,
				keySig = sig,
				economy = economy,
				targets = {},
				orderBookQty = 1,
				maxPages = 1,
				isQuickRefresh = true,
				quickRefreshScope = scopeKey,
				quickRefreshFirst = (i == 1),
			}
		end
	end

	-- Preempt an idle (not-yet-dispatched) background order-book lot job so Quick Refresh doesn't stall behind deep lot scans
	local prevJob = bagScan.job
	if prevJob and prevJob.isOrderBookScan and prevJob.stage == nil and not prevJob.sellers then
		if bagScan.timer then bagScan.timer:Cancel(); bagScan.timer = nil end
		bagScan.onReady = nil
		bagScan.job = nil
		bagScan.wedgeSince, bagScan.wedgeJob = nil, nil
		table.insert(bagScan.queue, 1, prevJob)
	end
	local insertAt = 1
	while insertAt <= #bagScan.queue do
		local qj = bagScan.queue[insertAt]
		if qj and (qj.sniperKind == "check" or qj.isQuickRefresh) then
			insertAt = insertAt + 1
		else
			break
		end
	end
	for i = 1, #newJobs do
		table.insert(bagScan.queue, insertAt + i - 1, newJobs[i])
	end

	if onProgress then
		pcall(onProgress, MarketScan.GetQuickRefreshState(scopeKey))
	end
	notifyScanProgress()
	if not bagScan.job then nextBagJob(true) end
	return true, #validIDs
end


function MarketScan.GetState()
	local economy = marketScan.active and marketScan.economy or ns.DetectActiveEconomy()
	local prices = MerchantMasterDB and MerchantMasterDB.ahPrices and MerchantMasterDB.ahPrices[economy]
	local view = marketScan._stateView
	view.active = marketScan.active
	view.economy = economy
	view.armoryEquipmentOnly = (marketScan.armoryEquipmentOnly == true)
	view.equipmentOnly = (marketScan.equipmentOnly == true)
	view.completedAt = prices and prices._scannedAt or nil
	view.partial = marketScan.partial
	view.generation = marketScan.generation
	view.matchedCount = marketScan.matchedCount or 0
	view.page = marketScan.page
	view.seen = marketScan.seen or 0
	return view
end

function MarketScan.GetBagStatus()
	return bagScan.job, #bagScan.queue
end

function MarketScan.HasActiveBagScan()
	return bagScan.job ~= nil or #bagScan.queue > 0
end

local function handleSearchResult(value, commodity, received)
	local itemID
	if commodity then
		itemID = safeNumber(value)
	elseif tableValue(value) then
		itemID = safeNumber(value.itemID)
	end
	local job = bagScan.job
	if job and job.stage == "search" then
		local unkeyed = commodity and readable(value) and value == nil
		if itemID == job.itemID or unkeyed then
			if job.isCommodity == nil then job.isCommodity = bagScan.commodityKind(job.itemKey) end
			if job.isCommodity ~= nil and commodity ~= job.isCommodity then return end
			if commodity then
				if not isBaseItemKey(job.itemKey) or (unkeyed and job.isCommodity ~= true) then return end
				if received or unkeyed then job.received = true end
				scanCommodity(job.itemID)
				return
			end
			local signature = itemKeySignature(value)
			local jobSig = job.keySig or itemKeySignature(job.itemKey)
			if jobSig then job.keySig = jobSig end
			if signature and signature == jobSig then
				scanItems(value, signature)
				return
			end
		end
	end
	recordCompletedSearch(value, commodity, itemID)
end

---------------------------------------------------------------------------------------------------
-- Unified 4-Stage Order & Crafting Task Flow Engine (AH -> Vendor -> Collect Owned -> Craft Tasks)
-- Zero-taint compliance: never invokes protected APIs; all vendor/bank/mail/craft calls execute
-- strictly from user hardware click handlers. CartBuyer remains a 100% backward-compatible facade.

local cartBuyer = {
	title = "Shopping List",
	items = {},
	activeIndex = 1,
	active = false,
	waitingForAH = false,
	spentCopper = 0,
	selectedDestKey = nil,
	pendingExternal = nil,
	pendingExternalBid = nil,
	directBuy = nil,
	notice = nil,
	noticeKind = "info",
	onUpdate = nil,
}

local orderFlow = {
	title = "Shopping List",
	cartSig = nil,
	includeAlts = nil,
	activeStage = "ah",
	active = false,
	selectedDestKey = nil,
	stageCompletePrompt = nil,
	notice = nil,
	noticeKind = "info",
	onUpdate = nil,
	ownershipRev = 0,
	destCache = nil,
	env = {
		atAH = false,
		atVendor = false,
		vendorName = nil,
		_merchantEventOpen = false,
		_merchantEventFrame = nil,
		_merchantFrameSeenShown = false,
		_merchantAwaitFrameHide = false,
		_vendorAutoSwitched = false,
		atBank = false,
		_bankEventOpen = false,
		_bankEventFrame = nil,
		_bankFrameSeenShown = false,
		_bankAwaitFrameHide = false,
		_bankAutoSwitched = false,
		atMail = false,
		_mailEventOpen = false,
		_mailEventFrame = nil,
		_mailFrameSeenShown = false,
		_mailAwaitFrameHide = false,
		_mailAutoSwitched = false,
		openProfKey = nil,
		openProfFrame = nil,
	},
	liveVendorSlots = {},
	liveVendorSlotsByName = {},
	liveBankSlots = {},
	liveMailSlots = {},
	stages = {
		ah = {
			items = cartBuyer.items,
			activeIndex = 1,
			waitingForAH = true,
			spentCopper = 0,
			pendingExternal = nil,
			pendingExternalBid = nil,
			directBuy = nil,
			selfBidInFlight = false,
			directBuySerial = 0,
		},
		vendor = {
			items = {},
			activeIndex = 1,
			spentCopper = 0,
			baselineBagQty = {},
			pendingBuy = nil,
		},
		collect = {
			items = {},
			activeIndex = 1,
			baselineBagQty = {},
			pendingTake = nil,
			collectAll = nil,
		},
		craft = {
			tasks = {},
			activeIndex = 1,
			pendingCraft = nil,
			activeCast = nil,
			craftingBatch = nil,
		},
		sell = {
			items = {},
			activeIndex = 1,
			duration = 2,
			equipDuration = 2,
			undercutMode = "match",
			undercutPct = 1,
			notice = nil,
			noticeKind = "info",
			pendingPost = nil,
			pendingSearch = nil,
			pendingKeyPrime = nil,
			pendingVendorSell = nil,
			warningConfirm = nil,
			lastItemInfo = nil,
			lastItemListings = nil,
			totalEarnedCopper = 0,
			totalListedCopper = 0,
			throttleBlockedAt = nil,
			postSerial = 0,
			searchSerial = 0,
		},
	},
}

local OrderFlow = {}
MarketScan.OrderFlow = OrderFlow
app.orderFlow = OrderFlow

local CartBuyer = {}
MarketScan.CartBuyer = CartBuyer
app.cartBuyer = CartBuyer

local handleCartBuyerEvent

do
	local STAGE_META = {
		{ key = "ah",      index = 1, label = "1. AH",      shortLabel = "AH" },
		{ key = "collect", index = 2, label = "2. Collect", shortLabel = "Collect" },
		{ key = "vendor",  index = 3, label = "3. Vendor",  shortLabel = "Vendor" },
		{ key = "craft",   index = 4, label = "4. Craft",   shortLabel = "Craft" },
	}
	local STAGE_INDEX_BY_KEY = { ah = 1, collect = 2, vendor = 3, craft = 4 }
	local STAGE_LABEL_BY_KEY = { ah = "1. AH", collect = "2. Collect", vendor = "3. Vendor", craft = "4. Craft" }

	local matchProfKeyByName, resolveProfMeta
	do -- Cycle 4: profession lookup tables scoped (frees 2 Initialize-level locals)
	local PROF_META_MAP = {
		alchemy        = { key = "alchemy",        name = "Alchemy",        badge = "ALCH" },
		blacksmithing  = { key = "blacksmithing",  name = "Blacksmithing",  badge = "BS" },
		enchanting     = { key = "enchanting",     name = "Enchanting",     badge = "ENCH" },
		engineering    = { key = "engineering",    name = "Engineering",    badge = "ENG" },
		leatherworking = { key = "leatherworking", name = "Leatherworking", badge = "LW" },
		tailoring      = { key = "tailoring",      name = "Tailoring",      badge = "TAIL" },
		mining         = { key = "mining",         name = "Mining",         badge = "MINE" },
		cooking        = { key = "cooking",        name = "Cooking",        badge = "COOK" },
		firstaid       = { key = "firstaid",       name = "First Aid",      badge = "FA" },
		poisons        = { key = "poisons",        name = "Poisons",        badge = "POIS" },
	}
	local PROF_NAME_TO_KEY = {
		["alchemy"] = "alchemy",
		["alch"] = "alchemy",
		["blacksmithing"] = "blacksmithing",
		["bs"] = "blacksmithing",
		["enchanting"] = "enchanting",
		["ench"] = "enchanting",
		["engineering"] = "engineering",
		["eng"] = "engineering",
		["leatherworking"] = "leatherworking",
		["lw"] = "leatherworking",
		["tailoring"] = "tailoring",
		["tailor"] = "tailoring",
		["mining"] = "mining",
		["smelting"] = "mining",
		["cooking"] = "cooking",
		["cook"] = "cooking",
		["first aid"] = "firstaid",
		["firstaid"] = "firstaid",
		["fa"] = "firstaid",
		["poisons"] = "poisons",
		["poison"] = "poisons",
	}

	function matchProfKeyByName(raw)
		if not readable(raw) or type(raw) ~= "string" then return nil end
		local norm = raw:match("^%s*(.-)%s*$"):lower()
		if norm == "" then return nil end
		if PROF_NAME_TO_KEY[norm] then return PROF_NAME_TO_KEY[norm] end
		for _, p in ipairs(ns.PROFESSIONS or {}) do
			if p.key and p.key ~= "all" and p.key ~= "mine_profs" then
				if (p.key:lower() == norm)
					or (p.label and p.label:lower() == norm)
					or (p.full and p.full:lower() == norm) then
					return p.key
				end
			end
		end
		return nil
	end

	function resolveProfMeta(profKeyOrName)
		local pk = matchProfKeyByName(profKeyOrName)
		if pk and PROF_META_MAP[pk] then
			local m = PROF_META_MAP[pk]
			return m.key, m.name, m.badge
		end
		local fallbackKey = (type(profKeyOrName) == "string" and profKeyOrName ~= "") and profKeyOrName:lower() or "crafting"
		local fallbackName = (type(profKeyOrName) == "string" and profKeyOrName ~= "") and profKeyOrName or "Crafting"
		local fallbackBadge = fallbackKey:sub(1, 4):upper()
		return fallbackKey, fallbackName, fallbackBadge
	end
	end -- Cycle 4: end profession lookup scope

	local function syncCartBuyerMirror()
		local ah = orderFlow.stages.ah
		cartBuyer.title = orderFlow.title
		cartBuyer.items = ah.items
		cartBuyer.activeIndex = ah.activeIndex
		cartBuyer.active = orderFlow.active
		cartBuyer.waitingForAH = ah.waitingForAH
		cartBuyer.spentCopper = ah.spentCopper
		cartBuyer.selectedDestKey = orderFlow.selectedDestKey
		cartBuyer.pendingExternal = ah.pendingExternal
		cartBuyer.pendingExternalBid = ah.pendingExternalBid
		cartBuyer.directBuy = ah.directBuy
		cartBuyer.notice = orderFlow.notice
		cartBuyer.noticeKind = orderFlow.noticeKind
	end

	local function updateStageCompletePrompt()
		local stKey = orderFlow.activeStage or "ah"
		local stats = OrderFlow.GetStageStats(stKey)
		if stats and not stats.empty and stats.complete then
			if OrderFlow.IsPipelineComplete and OrderFlow.IsPipelineComplete() then
				orderFlow.stageCompletePrompt = {
					from = stKey,
					action = "clear_queue",
					label = "Clear Queue ->",
				}
				return
			end
			local nextKey = OrderFlow.GetNextIncompleteStage(stKey)
			if nextKey then
				orderFlow.stageCompletePrompt = {
					from = stKey,
					nextStage = nextKey,
					label = "Next: " .. (STAGE_LABEL_BY_KEY[nextKey] or nextKey) .. " ->",
				}
				return
			end
		end
		orderFlow.stageCompletePrompt = nil
	end

	local function clearSellSlotCache()
		orderFlow._sellSlotCache = nil
		orderFlow._sellSlotCacheRev = nil
		orderFlow._sellSlotCacheAppRev = nil
		orderFlow._sellSlotCacheCont = nil
		orderFlow._sellSlotCacheAH = nil
		orderFlow._sellSlotCacheCI = nil
	end

	local function bumpOwnershipRev()
		orderFlow.ownershipRev = (orderFlow.ownershipRev or 0) + 1
		clearSellSlotCache()
	end

	local function resolveTaskCastTimeMs(task)
		if type(task) ~= "table" then return 2000 end
		local ms = nil
		if ns.GetRecipeCastTimeMs then
			local ok, val = pcall(ns.GetRecipeCastTimeMs, task.spellID, task)
			if ok and safeNumber(val) then ms = val end
		end
		if ms == nil then
			ms = safeNumber(task.castTimeMs) or 2000
		end
		return math.max(0, ms)
	end

	local clonePersistArray
	do -- Cycle 4: persist-clone helpers scoped (frees 2 Initialize-level locals)
	local PERSIST_SKIP_KEYS = {
		inStockHere = true,
		merchantSlot = true,
		maxStack = true,
		stackCount = true,
		numAvailable = true,
		hasExtendedCost = true,
		availableHere = true,
		liveUnit = true,
		liveTotal = true,
		priceDeltaPct = true,
		priceDiffCopper = true,
		priceDiffTotalCopper = true,
		priceAlert = true,
		vendorCheaperAlert = true,
		vendorOverpayCopper = true,
		buyCapMarginCopper = true,
		overBuyCap = true,
		liveCheckedAt = true,
		liveIsOwn = true,
		currentListings = true,
		listingsScanned = true,
		priceThreshold = true,
		existingValue = true,
		inBags = true,
	}

	local function clonePersistValue(v, depth)
		depth = depth or 0
		if depth > 8 then return nil end
		local tp = type(v)
		if tp == "string" or tp == "number" or tp == "boolean" then
			return v
		elseif tp ~= "table" then
			return nil
		end
		local out = {}
		for k, val in pairs(v) do
			if (type(k) == "string" or type(k) == "number") and not PERSIST_SKIP_KEYS[k] then
				local cv = clonePersistValue(val, depth + 1)
				if cv ~= nil then
					out[k] = cv
				end
			end
		end
		return out
	end

	function clonePersistArray(list, normalizeFn)
		local out = {}
		for _, entry in ipairs(type(list) == "table" and list or {}) do
			if type(entry) == "table" then
				local c = clonePersistValue(entry, 0)
				if type(c) == "table" then
					if normalizeFn then normalizeFn(c) end
					out[#out + 1] = c
				end
			end
		end
		return out
	end
	end -- Cycle 4: end persist-clone scope

	function OrderFlow.SerializeState()
		local ah = orderFlow.stages.ah or {}
		local col = orderFlow.stages.collect or {}
		local ven = orderFlow.stages.vendor or {}
		local cr = orderFlow.stages.craft or {}
		local sl = orderFlow.stages.sell or {}
		local nTotal = #(ah.items or {}) + #(col.items or {}) + #(ven.items or {}) + #(cr.tasks or {}) + #(sl.items or {})
		if nTotal <= 0 then
			return nil
		end
		return {
			version = 2,
			ownerCharKey = orderFlow.ownerCharKey or (app and app.charKey) or nil,
			title = orderFlow.title or "Shopping List",
			cartSig = (type(orderFlow.cartSig) == "string" and orderFlow.cartSig ~= "") and orderFlow.cartSig or nil,
			includeAlts = (type(orderFlow.includeAlts) == "boolean") and orderFlow.includeAlts or nil,
			activeStage = (orderFlow.activeStage and STAGE_INDEX_BY_KEY[orderFlow.activeStage]) and orderFlow.activeStage or "ah",
			selectedDestKey = (type(orderFlow.selectedDestKey) == "string" and orderFlow.selectedDestKey ~= "") and orderFlow.selectedDestKey or nil,
			stages = {
				ah = {
					items = clonePersistArray(ah.items, function(c)
						if c.status == "active" or c.status == "confirming" then c.status = "pending" end
					end),
					activeIndex = tonumber(ah.activeIndex) or 1,
					spentCopper = tonumber(ah.spentCopper) or 0,
				},
				collect = {
					items = clonePersistArray(col.items),
					activeIndex = tonumber(col.activeIndex) or 1,
				},
				vendor = {
					items = clonePersistArray(ven.items),
					activeIndex = tonumber(ven.activeIndex) or 1,
					spentCopper = tonumber(ven.spentCopper) or 0,
				},
				craft = {
					tasks = clonePersistArray(cr.tasks),
					activeIndex = tonumber(cr.activeIndex) or 1,
				},
				sell = {
					duration = (sl.duration == 1 or sl.duration == 2 or sl.duration == 3) and sl.duration or 2,
					equipDuration = (sl.equipDuration == 1 or sl.equipDuration == 2 or sl.equipDuration == 3) and sl.equipDuration or 2,
					undercutMode = (sl.undercutMode == "match" or sl.undercutMode == "1c" or sl.undercutMode == "1s" or sl.undercutMode == "pct") and sl.undercutMode or "match",
					undercutPct = tonumber(sl.undercutPct) or 1,
					items = clonePersistArray(sl.items),
					activeIndex = tonumber(sl.activeIndex) or 1,
					totalEarnedCopper = tonumber(sl.totalEarnedCopper) or 0,
					totalListedCopper = tonumber(sl.totalListedCopper) or 0,
				},
			},
		}
	end

	function OrderFlow.SaveState()
		orderFlow._saveDirty = false
		orderFlow._saveScheduled = false
		orderFlow._saveTimerFn = nil
		orderFlow._saveSerial = (orderFlow._saveSerial or 0) + 1
		if type(_G.MerchantMasterDB) ~= "table" then return false end
		_G.MerchantMasterDB.orderFlowState = OrderFlow.SerializeState()
		return true
	end

	local function scheduleOrderFlowSave()
		if type(_G.MerchantMasterDB) ~= "table" then return false end
		orderFlow._saveDirty = true
		local afterFn = (_G.C_Timer and type(_G.C_Timer.After) == "function") and _G.C_Timer.After or nil
		if afterFn then
			if not orderFlow._saveScheduled or orderFlow._saveTimerFn ~= afterFn then
				orderFlow._saveScheduled = true
				orderFlow._saveTimerFn = afterFn
				local serial = (orderFlow._saveSerial or 0) + 1
				orderFlow._saveSerial = serial
				afterFn(0.5, function()
					if orderFlow._saveSerial == serial then
						orderFlow._saveScheduled = false
						orderFlow._saveTimerFn = nil
					end
					if orderFlow._saveDirty then
						OrderFlow.SaveState()
					end
				end)
			end
			return true
		end
		return OrderFlow.SaveState()
	end

	function OrderFlow.HasAnyItems()
		local st = orderFlow.stages
		return (#(st.ah.items or {}) + #(st.collect.items or {}) + #(st.vendor.items or {}) + #(st.craft.tasks or {})) > 0
	end

	function OrderFlow.HasSellItems()
		local sl = orderFlow.stages and orderFlow.stages.sell
		return sl ~= nil and #(sl.items or {}) > 0
	end

	function OrderFlow.IsPipelineComplete()
		if not OrderFlow.HasAnyItems() then return false end
		for _, meta in ipairs(STAGE_META) do
			local stats = OrderFlow.GetStageStats(meta.key)
			if stats and not stats.empty then
				if meta.key == "collect" then
					if (stats.actionableRemaining or 0) > 0 then return false end
				elseif not stats.complete then
					return false
				end
			end
		end
		return true
	end

	function OrderFlow.IsCraftCycleComplete()
		if OrderFlow.IsPipelineComplete() then return true end
		local crStats = OrderFlow.GetStageStats("craft")
		local ahStats = OrderFlow.GetStageStats("ah")
		local venStats = OrderFlow.GetStageStats("vendor")
		return crStats ~= nil and not crStats.empty and crStats.complete == true
			and (ahStats == nil or ahStats.complete == true)
			and (venStats == nil or venStats.complete == true)
	end

	function OrderFlow.HasActiveSessionForSig(sig)
		if type(sig) ~= "string" or sig == "" then return false end
		if not OrderFlow.HasAnyItems() then return false end
		if OrderFlow.IsCraftCycleComplete() then return false end
		return orderFlow.cartSig == sig
	end

	local function setSellNotice(msg, kind)
		local sl = orderFlow.stages and orderFlow.stages.sell
		if not sl then return end
		sl.notice = msg
		sl.noticeKind = kind or "info"
	end

	local function notifyOrderFlow(skipPersist)
		orderFlow.destCache = nil
		updateStageCompletePrompt()
		syncCartBuyerMirror()
		if not skipPersist then
			scheduleOrderFlowSave()
		end
		local fn1 = orderFlow.onUpdate
		local fn2 = cartBuyer.onUpdate
		if type(fn1) == "function" then
			pcall(fn1, orderFlow)
		end
		if type(fn2) == "function" and fn2 ~= fn1 then
			pcall(fn2, cartBuyer)
		end
		if ns.AHSellTab and type(ns.AHSellTab.OnStateUpdated) == "function" then
			pcall(ns.AHSellTab.OnStateUpdated, orderFlow)
		end
	end

	local function itemDestQty(item, destKey)
		if not (item and destKey and destKey ~= "") then return nil end
		local prov = item.provenance
		if type(prov) ~= "table" then return nil end
		local matched, sumQty = false, 0
		for _, p in ipairs(prov) do
			if p and p.targetName == destKey then
				matched = true
				sumQty = sumQty + (tonumber(p.qty) or 0)
			end
		end
		if not matched then return nil end
		return (sumQty > 0) and sumQty or (item.needed or item.neededCrafts or 1)
	end

	local function cloneProvenanceList(prov, scaleNum, scaleDen)
		local out = {}
		if type(prov) ~= "table" then return out end
		for _, p in ipairs(prov) do
			if type(p) == "table" then
				local q = tonumber(p.qty) or 1
				if scaleNum and scaleDen and scaleDen > 0 and scaleNum ~= scaleDen then
					q = math.max(1, math.floor((q * scaleNum / scaleDen) + 0.5))
				end
				out[#out + 1] = {
					qty = q,
					subCraftName = p.subCraftName,
					subCraftItemID = p.subCraftItemID,
					subCraftProf = p.subCraftProf,
					targetName = p.targetName,
					targetItemID = p.targetItemID,
					sourceKind = p.sourceKind,
					sourceLabel = p.sourceLabel,
				}
			end
		end
		return out
	end

	local function getContainerNumSlotsSafe(bag)
		if C_Container and C_Container.GetContainerNumSlots then
			local ok, n = pcall(C_Container.GetContainerNumSlots, bag)
			if ok and safeNumber(n) then return n end
		end
		if GetContainerNumSlots then
			local ok, n = pcall(GetContainerNumSlots, bag)
			if ok and safeNumber(n) then return n end
		end
		return 0
	end

	local function getContainerSlotInfoSafe(bag, slot)
		if C_Container and C_Container.GetContainerItemInfo then
			local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
			if ok and tableValue(info) then
				local id = safeNumber(info.itemID)
				if (not id or id <= 0) and type(info.hyperlink) == "string" then
					id = tonumber(info.hyperlink:match("item:(%d+)"))
				end
				local cnt = safeNumber(info.stackCount) or 1
				local locked = (readable(info.isLocked) and info.isLocked == true)
				return id, cnt, locked
			end
		end
		if C_Container and C_Container.GetContainerItemID then
			local ok, id = pcall(C_Container.GetContainerItemID, bag, slot)
			if ok and safeNumber(id) and id > 0 then
				return id, 1, false
			end
		end
		if GetContainerItemInfo then
			local ok, _, cnt, locked, _, _, _, link, _, _, id = pcall(GetContainerItemInfo, bag, slot)
			if ok then
				id = safeNumber(id)
				if (not id or id <= 0) and type(link) == "string" then
					id = tonumber(link:match("item:(%d+)"))
				end
				if id and id > 0 then
					return id, safeNumber(cnt) or 1, locked == true
				end
			end
		end
		return nil, 0, false
	end

	local function getBagContainerList()
		if type(app.getBagContainers) == "function" then
			local ok, list = pcall(app.getBagContainers)
			if ok and type(list) == "table" and #list > 0 then
				return list
			end
		end
		local bags = {}
		local maxBag = safeNumber(NUM_BAG_SLOTS) or 4
		for b = 0, maxBag do
			bags[#bags + 1] = b
		end
		local enumIdx = _G.Enum and _G.Enum.BagIndex
		local reagentBag = enumIdx and safeNumber(enumIdx.ReagentBag)
		local enumBankBag1 = enumIdx and safeNumber(enumIdx.BankBag_1)
		local numTotal = safeNumber(_G.NUM_TOTAL_EQUIPPED_BAG_SLOTS) or 0
		local charBankTab1 = enumIdx and safeNumber(enumIdx.CharacterBankTab_1)
		local hasCharTabs = charBankTab1 ~= nil and (
			(_G.C_Bank and _G.C_Bank.FetchPurchasedBankTabIDs ~= nil)
			or getContainerNumSlotsSafe(charBankTab1) > 0
		)
		if reagentBag and reagentBag > maxBag and (not enumBankBag1 or reagentBag ~= enumBankBag1) then
			if numTotal > maxBag or hasCharTabs or getContainerNumSlotsSafe(reagentBag) > 0 then
				bags[#bags + 1] = reagentBag
			end
		end
		return bags
	end

	local function getBankContainerList()
		if type(app.getBankContainers) == "function" then
			local ok, list = pcall(app.getBankContainers)
			if ok and type(list) == "table" and #list > 0 then
				return list
			end
		end
		local out, seen, accountBankSet = {}, {}, {}
		local bagSet = {}
		for _, b in ipairs(getBagContainerList()) do
			bagSet[b] = true
		end
		local numBags = safeNumber(NUM_BAG_SLOTS) or 4
		local enumIdx = _G.Enum and _G.Enum.BagIndex
		if enumIdx then
			for ai = 1, 5 do
				local aid = safeNumber(enumIdx["AccountBankTab_" .. ai], true)
				if aid then accountBankSet[aid] = true end
			end
		end
		local function add(id)
			if type(id) == "number" and not seen[id] and not accountBankSet[id] then
				seen[id] = true
				out[#out + 1] = id
			end
		end
		local reagentBag = enumIdx and safeNumber(enumIdx.ReagentBag)
		local enumBankBag1 = enumIdx and safeNumber(enumIdx.BankBag_1)
		local charBankTab1 = enumIdx and safeNumber(enumIdx.CharacterBankTab_1)
		local hasCharTabs = charBankTab1 ~= nil and (
			(_G.C_Bank and _G.C_Bank.FetchPurchasedBankTabIDs ~= nil)
			or getContainerNumSlotsSafe(charBankTab1) > 0
		)
		if hasCharTabs then
			local bRoot = enumIdx and safeNumber(enumIdx.Bank, true)
			if bRoot and not bagSet[bRoot] then add(bRoot) end
			for ti = 1, 9 do
				local tid = enumIdx and safeNumber(enumIdx["CharacterBankTab_" .. ti])
				if tid and not bagSet[tid] then add(tid) end
			end
			return out
		end
		add(safeNumber(BANK_CONTAINER, true) or -1)
		local rb = safeNumber(REAGENTBANK_CONTAINER, true) or -3
		if rb and type(_G.IsReagentBankUnlocked) == "function" and _G.IsReagentBankUnlocked() == true then
			add(rb)
		end
		local numBankBags = safeNumber(_G.NUM_BANKBAGSLOTS) or 7
		local firstBankBag = enumBankBag1 or ((reagentBag and bagSet[reagentBag]) and (reagentBag + 1) or (numBags + 1))
		for b = firstBankBag, firstBankBag + numBankBags - 1 do
			if not bagSet[b] then
				add(b)
			end
		end
		return out
	end

	local function getLiveBagCount(itemID)
		itemID = safeNumber(itemID)
		if not itemID or itemID <= 0 then return 0 end
		if type(app.getBagCountByID) == "function" then
			local ok, qty = pcall(app.getBagCountByID, itemID)
			if ok and safeNumber(qty) then return math.max(0, math.floor(qty)) end
		end
		local total = 0
		for _, b in ipairs(getBagContainerList()) do
			local numSlots = getContainerNumSlotsSafe(b)
			for s = 1, numSlots do
				local sid, cnt = getContainerSlotInfoSafe(b, s)
				if sid == itemID and cnt and cnt > 0 then
					total = total + cnt
				end
			end
		end
		return total
	end

	local function createSellBagLocation(bag, slot)
		local il = _G.ItemLocation
		if (type(il) == "table" or type(il) == "userdata") and type(il.CreateFromBagAndSlot) == "function" then
			local ok, loc = pcall(il.CreateFromBagAndSlot, il, bag, slot)
			if ok and loc ~= nil then return loc end
		end
		return { bagID = bag, slotIndex = slot }
	end

	local function isSellSlotBound(loc, info)
		if tableValue(info) and readable(info.isBound) and info.isBound == true then
			return true
		end
		local ci = _G.C_Item
		if ci and type(ci.IsBound) == "function" and loc ~= nil then
			local okB, bnd = pcall(ci.IsBound, loc)
			if okB and readable(bnd) and bnd == true then
				return true
			end
		end
		return false
	end

	local function normalizeSellLinkKey(link)
		if type(link) ~= "string" or link == "" then return nil end
		local sp, petLvl, petQual = link:match("battlepet:(%d+):(%d*):(%d*)")
		if not sp then
			sp = link:match("battlepet:(%d+)")
		end
		if sp then
			return "battlepet:" .. sp .. ":" .. ((petLvl and petLvl ~= "") and petLvl or "0") .. ":" .. ((petQual and petQual ~= "") and petQual or "0")
		end
		local payload = link:match("|Hitem:([^|]+)|h") or link:match("^item:([^|]+)$")
		if payload then
			local fields = {}
			local idx = 0
			for part in (payload .. ":"):gmatch("([^:]*):") do
				idx = idx + 1
				fields[idx] = part
			end
			if idx >= 1 then
				for i = 2, math.min(idx, 13) do
					if i == 8 or i == 9 or i == 10 then
						fields[i] = ""
					elseif fields[i] == "0" then
						fields[i] = ""
					end
				end
				local lastNonEmpty = 1
				for i = 2, idx do
					if fields[i] ~= "" and fields[i] ~= "0" then
						lastNonEmpty = i
					end
				end
				return "item:" .. table.concat(fields, ":", 1, lastNonEmpty)
			end
		end
		return link
	end

	local function sellLinksMatch(slotLink, expectedLink, isCommodity)
		if isCommodity == true then return true end
		if (not expectedLink) or expectedLink == "" then return true end
		if (not slotLink) or slotLink == "" then return true end
		if slotLink == expectedLink then return true end
		return normalizeSellLinkKey(slotLink) == normalizeSellLinkKey(expectedLink)
	end

	local function getSellableBagCount(itemID, forVendor, expectedLink, includeLocked, isCommodity)
		itemID = safeNumber(itemID)
		if not itemID or itemID <= 0 then return 0 end
		local ci = _G.C_Item
		local ah = _G.C_AuctionHouse
		local total = 0
		local hasCInfo = (C_Container and type(C_Container.GetContainerItemInfo) == "function")
		for _, bag in ipairs(getBagContainerList()) do
			local slots = getContainerNumSlotsSafe(bag)
			for slot = 1, slots do
				local sid, cnt, locked, info = nil, 0, false, nil
				if hasCInfo then
					local okI, rawInfo = pcall(C_Container.GetContainerItemInfo, bag, slot)
					if okI and tableValue(rawInfo) then
						info = rawInfo
						sid = safeNumber(rawInfo.itemID)
						if (not sid or sid <= 0) and readable(rawInfo.hyperlink) and type(rawInfo.hyperlink) == "string" then
							sid = tonumber(rawInfo.hyperlink:match("item:(%d+)"))
						end
						cnt = safeNumber(rawInfo.stackCount) or 1
						locked = (readable(rawInfo.isLocked) and rawInfo.isLocked == true)
					end
				else
					sid, cnt, locked = getContainerSlotInfoSafe(bag, slot)
				end
				if sid == itemID and (includeLocked or not locked) and cnt and cnt > 0 then
					local slotLink = (info and readable(info.hyperlink) and type(info.hyperlink) == "string") and info.hyperlink or nil
					local linkOk = sellLinksMatch(slotLink, expectedLink, isCommodity == true)
					if linkOk then
						local loc = createSellBagLocation(bag, slot)
						local exists = true
						if ci and type(ci.DoesItemExist) == "function" then
							local okE, ex = pcall(ci.DoesItemExist, loc)
							exists = (okE and readable(ex) and ex == true)
						end
						if exists then
							if forVendor then
								total = total + cnt
							elseif not isSellSlotBound(loc, info) then
								local sellable = true
								if (not includeLocked) and ah and type(ah.IsSellItemValid) == "function" then
									local okV, v = pcall(ah.IsSellItemValid, loc, false)
									if okV and readable(v) and v == false then sellable = false end
								end
								if sellable then
									total = total + cnt
								end
							end
						end
					end
				end
			end
		end
		return total
	end

	local function applySellableBagCounts(sellItems)
		clearSellSlotCache()
		if type(sellItems) ~= "table" or #sellItems == 0 then return end
		local wanted, queries, anyWanted = {}, {}, false
		for _, it in ipairs(sellItems) do
			local id = safeNumber(it and it.itemID)
			if id and id > 0 then
				wanted[id] = true
				anyWanted = true
				queries[#queries + 1] = {
					item = it,
					itemID = id,
					forVendor = (it.channel == "vendor"),
					isCommodity = (it.isCommodity == true),
					expectedLink = (it.itemLink and it.itemLink ~= "") and it.itemLink or nil,
					total = 0,
					lockedTotal = 0,
				}
			end
		end
		if not anyWanted then return end
		local ci = _G.C_Item
		local ah = _G.C_AuctionHouse
		local hasCInfo = (C_Container and type(C_Container.GetContainerItemInfo) == "function")
		for _, bag in ipairs(getBagContainerList()) do
			local slots = getContainerNumSlotsSafe(bag)
			for slot = 1, slots do
				local sid, cnt, locked, info = nil, 0, false, nil
				if hasCInfo then
					local okI, rawInfo = pcall(C_Container.GetContainerItemInfo, bag, slot)
					if okI and tableValue(rawInfo) then
						info = rawInfo
						sid = safeNumber(rawInfo.itemID)
						if (not sid or sid <= 0) and readable(rawInfo.hyperlink) and type(rawInfo.hyperlink) == "string" then
							sid = tonumber(rawInfo.hyperlink:match("item:(%d+)"))
						end
						cnt = safeNumber(rawInfo.stackCount) or 1
						locked = (readable(rawInfo.isLocked) and rawInfo.isLocked == true)
					end
				else
					sid, cnt, locked = getContainerSlotInfoSafe(bag, slot)
				end
				if sid and wanted[sid] and cnt and cnt > 0 then
					local loc = createSellBagLocation(bag, slot)
					local exists = true
					if ci and type(ci.DoesItemExist) == "function" then
						local okE, ex = pcall(ci.DoesItemExist, loc)
						exists = (okE and readable(ex) and ex == true)
					end
					if exists then
						local slotLink = (info and readable(info.hyperlink) and type(info.hyperlink) == "string") and info.hyperlink or nil
						local boundChecked, slotBound = false, false
						local ahChecked, slotSellable = false, true
						for _, q in ipairs(queries) do
							if q.itemID == sid and sellLinksMatch(slotLink, q.expectedLink, q.isCommodity) then
								if q.forVendor then
									if locked then
										q.lockedTotal = q.lockedTotal + cnt
									else
										q.total = q.total + cnt
									end
								else
									if not boundChecked then
										slotBound = isSellSlotBound(loc, info)
										boundChecked = true
									end
									if not slotBound then
										if locked then
											q.lockedTotal = q.lockedTotal + cnt
										else
											if not ahChecked then
												if ah and type(ah.IsSellItemValid) == "function" then
													local okV, v = pcall(ah.IsSellItemValid, loc, false)
													if okV and readable(v) and v == false then slotSellable = false end
												end
												ahChecked = true
											end
											if slotSellable then
												q.total = q.total + cnt
											end
										end
									end
								end
							end
						end
					end
				end
			end
		end
		for _, q in ipairs(queries) do
			if q.item._bagLagCap and q.item._bagLagCap > 0 and q.lockedTotal > 0 and q.total < q.item._bagLagCap then
				q.item.inBags = math.min(q.item._bagLagCap, q.total + q.lockedTotal)
			else
				q.item._bagLagCap = nil
				q.item.inBags = q.total
			end
		end
	end

	local function defaultOwnershipProvider(itemID, name, opts)
		local id = safeNumber(itemID)
		local bags = getLiveBagCount(id)
		local bank, mail, inTransit = 0, 0, 0
		local db = tableValue(MerchantMasterDB)
		local ch = tableValue(app.char)
		local ldb = tableValue(_G.MerchantMasterLedgerDB)
		local invTable = ldb and tableValue(ldb.inventory) or nil
		local curInv = (invTable and type(app.charKey) == "string") and tableValue(invTable[app.charKey]) or nil
		local wantBank = (not db or db.includeBank ~= false)
		local wantMail = (not db or db.includeMail ~= false)
		local nowT = (_G.time and safeNumber(_G.time())) or (os and os.time and os.time()) or 0

		local function readIDOrName(invMap, invAt, nameMap)
			if id and id > 0 and invMap and (next(invMap) ~= nil or (invAt ~= nil and (not nameMap or next(nameMap) == nil))) then
				return math.max(0, safeNumber(invMap[id]) or 0)
			end
			if nameMap and type(name) == "string" and name ~= "" then
				return math.max(0, safeNumber(nameMap[name]) or 0)
			end
			return 0
		end

		local function transitFor(targetKey, targetName, targetEcon)
			if not (id and id > 0) then return 0 end
			local trList = ldb and tableValue(ldb.inTransitMail) or nil
			if not trList then return 0 end
			local tLow = type(targetName) == "string" and targetName ~= "" and targetName:lower() or nil
			local tFirst = tLow and tLow:match("^([^%s]+)%s+") or nil
			local sum = 0
			for _, e in ipairs(trList) do
				if tableValue(e) then
					local expAt = safeNumber(e.expiresAt) or 0
					local eTo = (readable(e.toChar) and type(e.toChar) == "string") and e.toChar or nil
					local eEcon = (readable(e.econ) and type(e.econ) == "string") and e.econ or (eTo and eTo:match("^([^%-]+%-[^%-]+)%-")) or nil
					if expAt > nowT and (not targetEcon or not eEcon or eEcon == targetEcon) and eTo then
						local eShort = (eTo:match("^[^%-]+%-[^%-]+%-[^%-]*%-(.+)$") or eTo:match("%-([^%-]+)$") or eTo):lower()
						local matched = (targetKey and eTo == targetKey)
							or (tLow and eShort == tLow)
							or (tFirst and eShort == tFirst)
						if matched then
							local items = tableValue(e.items)
							if items then
								sum = sum + math.max(0, safeNumber(items[id]) or 0)
							end
						end
					end
				end
			end
			return sum
		end

		if ch or curInv then
			if wantBank then
				bank = readIDOrName(curInv and tableValue(curInv.bank), curInv and curInv.bankAt, ch and tableValue(ch.bank))
			end
			if wantMail then
				local mbItems = tableValue(app.mailboxItems)
				if id and id > 0 and mbItems and (next(mbItems) ~= nil or not (ch and tableValue(ch.mail) and next(ch.mail) ~= nil)) then
					mail = math.max(0, safeNumber(mbItems[id]) or 0)
				else
					mail = readIDOrName(curInv and tableValue(curInv.mail), curInv and curInv.mailAt, ch and tableValue(ch.mail))
				end
				inTransit = transitFor(app.charKey, ch and ch.name, ch and ch.economy)
				mail = mail + inTransit
			end
		end

		local altsOut = {}
		local wantAlts
		if type(opts) == "table" and opts.includeAlts ~= nil then
			wantAlts = (opts.includeAlts == true)
		else
			wantAlts = (db and db.includeAlts == true) and true or false
		end
		if wantAlts then
			local altList = (type(app.getAlts) == "function") and app.getAlts() or nil
			if type(altList) == "table" then
				for _, c in ipairs(altList) do
					if tableValue(c) then
						local cKey = readable(c._charKey) and type(c._charKey) == "string" and c._charKey or nil
						if not cKey and db and tableValue(db.chars) then
							for k, v in pairs(db.chars) do if v == c then cKey = k; break end end
						end
						local cInv = (invTable and type(cKey) == "string") and tableValue(invTable[cKey]) or nil
						local cName = (readable(c.name) and type(c.name) == "string" and c.name ~= "") and c.name or "Alt"
						local bq = readIDOrName(cInv and tableValue(cInv.bags), cInv and cInv.bagsAt, tableValue(c.bags))
						if bq > 0 then altsOut[#altsOut + 1] = { name = cName, location = "Bags", qty = bq } end
						if wantBank then
							local bkq = readIDOrName(cInv and tableValue(cInv.bank), cInv and cInv.bankAt, tableValue(c.bank))
							if bkq > 0 then altsOut[#altsOut + 1] = { name = cName, location = "Bank", qty = bkq } end
						end
						if wantMail then
							local mq = readIDOrName(cInv and tableValue(cInv.mail), cInv and cInv.mailAt, tableValue(c.mail))
							if mq > 0 then altsOut[#altsOut + 1] = { name = cName, location = "Mail", qty = mq } end
							local tq = transitFor(cKey, c.name, c.economy or (ch and ch.economy))
							if tq > 0 then altsOut[#altsOut + 1] = { name = cName, location = "In-Transit", qty = tq } end
						end
					end
				end
			end
		end
		return { bags = bags, bank = bank, mail = mail, inTransit = inTransit, alts = altsOut }
	end

	do -- Cycle 4: vendor pin index scoped (frees 2 Initialize-level locals)
	local vendorPinIndex = nil
	local function getVendorPinIndex()
		if vendorPinIndex then return vendorPinIndex end
		vendorPinIndex = {}
		if type(ns.NPC_PINS) ~= "table" then return vendorPinIndex end
		for npcID, npc in pairs(ns.NPC_PINS) do
			if type(npc) == "table" and npc.kind == "vendor" and type(npc.recipeKeys) == "table" then
				local spawn = type(npc.spawns) == "table" and npc.spawns[1] or nil
				local rec = {
					npcID = safeNumber(npcID),
					name = npc.name,
					faction = npc.faction or "AH",
					uiMapID = spawn and safeNumber(spawn.uiMapID) or nil,
				}
				for _, rk in ipairs(npc.recipeKeys) do
					if type(rk) == "string" then
						local iid = tonumber(rk:match(":i:(%d+)$"))
						if iid and iid > 0 then
							vendorPinIndex[iid] = vendorPinIndex[iid] or {}
							vendorPinIndex[iid][#vendorPinIndex[iid] + 1] = rec
						end
					end
				end
			end
		end
		return vendorPinIndex
	end

	function OrderFlow.LookupVendorHint(itemID, playerFaction)
		itemID = safeNumber(itemID)
		local fCode = nil
		local rawFac = playerFaction or (UnitFactionGroup and UnitFactionGroup("player"))
		if rawFac == "Alliance" or rawFac == "A" then
			fCode = "A"
		elseif rawFac == "Horde" or rawFac == "H" then
			fCode = "H"
		end
		if itemID and itemID > 0 then
			local idx = getVendorPinIndex()
			local matches = idx[itemID]
			if type(matches) == "table" and #matches > 0 then
				local best = nil
				for _, rec in ipairs(matches) do
					if not fCode or rec.faction == "AH" or rec.faction == fCode then
						best = rec
						break
					end
				end
				best = best or matches[1]
				if best and type(best.name) == "string" and best.name ~= "" then
					local zone = nil
					if best.uiMapID and C_Map and C_Map.GetMapInfo then
						local ok, minfo = pcall(C_Map.GetMapInfo, best.uiMapID)
						if ok and tableValue(minfo) and type(minfo.name) == "string" and minfo.name ~= "" then
							zone = minfo.name
						end
					end
					local label = zone and (best.name .. " (" .. zone .. ")") or best.name
					return label, best.npcID
				end
			end
			local db = tableValue(MerchantMasterDB)
			local liveGlob = db and tableValue(db.liveVendorBuyGlobal) and tableValue(db.liveVendorBuyGlobal[itemID])
			if liveGlob then
				local vn = liveGlob.vendorName or liveGlob.npcName
				if readable(vn) and type(vn) == "string" and vn ~= "" then
					return vn, safeNumber(liveGlob.npcID)
				end
			end
			if ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[itemID] ~= nil then
				return "Trade Goods Vendor", nil
			end
		end
		return "Trade Goods Vendor", nil
	end
	end -- Cycle 4: end vendor pin scope

	local function isFrameShownSafe(frame)
		if not (readable(frame) and frame and type(frame) == "table") then return false end
		local fn = frame.IsShown
		if type(fn) ~= "function" then return false end
		local ok, shown = pcall(fn, frame)
		return (ok and readable(shown) and shown == true) and true or false
	end

	local function readLiveVendorName()
		if type(UnitName) == "function" then
			local ok, npcName = pcall(UnitName, "npc")
			if ok and readable(npcName) and type(npcName) == "string" and npcName ~= "" then
				return npcName
			end
		end
		if MerchantNameText and type(MerchantNameText.GetText) == "function" then
			local ok, npcName = pcall(MerchantNameText.GetText, MerchantNameText)
			if ok and readable(npcName) and type(npcName) == "string" and npcName ~= "" then
				return npcName
			end
		end
		return nil
	end

	local function isLiveStationOpen(frame, eventOpenKey, eventFrameKey, seenShownKey, awaitHideKey)
		local env = orderFlow.env
		local frameShown = isFrameShownSafe(frame)
		if frameShown then
			if env[awaitHideKey] then
				return false
			end
			env[seenShownKey] = true
			return true
		end
		env[awaitHideKey] = false
		if env[eventOpenKey] == true then
			if frame == nil or (env[eventFrameKey] == frame and not env[seenShownKey]) then
				return true
			end
			env[eventOpenKey] = false
			env[eventFrameKey] = nil
			env[seenShownKey] = false
		end
		return false
	end

	local function isLiveMerchantOpen()
		return isLiveStationOpen(_G.MerchantFrame, "_merchantEventOpen", "_merchantEventFrame", "_merchantFrameSeenShown", "_merchantAwaitFrameHide")
	end

	local function isLiveBankOpen()
		return isLiveStationOpen(_G.BankFrame, "_bankEventOpen", "_bankEventFrame", "_bankFrameSeenShown", "_bankAwaitFrameHide")
	end

	local function isLiveMailOpen()
		return isLiveStationOpen(_G.MailFrame, "_mailEventOpen", "_mailEventFrame", "_mailFrameSeenShown", "_mailAwaitFrameHide")
	end

	local function hasCollectItemsOfSource(src)
		for _, it in ipairs(orderFlow.stages.collect.items or {}) do
			if it and it.source == src then return true end
		end
		return false
	end

	local function syncLiveEnvironmentInternal()
		orderFlow.env.atAH = atAH() and true or false
		orderFlow.stages.ah.waitingForAH = (not orderFlow.env.atAH)

		if isLiveMerchantOpen() then
			local becameOpen = not orderFlow.env.atVendor
			orderFlow.env.atVendor = true
			local vn = readLiveVendorName()
			if vn then orderFlow.env.vendorName = vn end
			local vSt = orderFlow.stages.vendor
			local vBase = vSt.baselineBagQty
			for _, it in ipairs(vSt.items or {}) do
				if it.itemID and ((becameOpen and vSt.pendingBuy == nil) or vBase[it.itemID] == nil) then
					vBase[it.itemID] = getLiveBagCount(it.itemID)
				end
			end
			if becameOpen or (next(orderFlow.liveVendorSlots) == nil and next(orderFlow.liveVendorSlotsByName or {}) == nil and #(vSt.items or {}) > 0) then
				OrderFlow.ScanOpenVendor()
			end
		elseif orderFlow.env.atVendor then
			orderFlow.env.atVendor = false
			orderFlow.env.vendorName = nil
			OrderFlow.ScanOpenVendor()
		end

		if isLiveBankOpen() then
			local becameBank = not orderFlow.env.atBank
			orderFlow.env.atBank = true
			local cSt = orderFlow.stages.collect
			local cBase = cSt.baselineBagQty
			for _, it in ipairs(cSt.items or {}) do
				if it.source == "bank" and it.itemID then
					local liveQty = getLiveBagCount(it.itemID)
					if cBase[it.itemID] == nil or liveQty < cBase[it.itemID] then
						cBase[it.itemID] = liveQty
					end
				end
			end
			if becameBank or (next(orderFlow.liveBankSlots) == nil and hasCollectItemsOfSource("bank")) then
				OrderFlow.ScanOpenBank()
			end
		elseif orderFlow.env.atBank then
			orderFlow.env.atBank = false
			OrderFlow.ScanOpenBank()
		end

		if isLiveMailOpen() then
			local becameMail = not orderFlow.env.atMail
			orderFlow.env.atMail = true
			local cSt = orderFlow.stages.collect
			local cBase = cSt.baselineBagQty
			for _, it in ipairs(cSt.items or {}) do
				if (it.source == "mail" or it.source == "alt") and it.itemID then
					local liveQty = getLiveBagCount(it.itemID)
					if cBase[it.itemID] == nil or liveQty < cBase[it.itemID] then
						cBase[it.itemID] = liveQty
					end
				end
			end
			local batchMailActive = (cSt.collectAll and cSt.collectAll.active and cSt.collectAll.source == "mail") and true or false
			if becameMail or (not batchMailActive and (orderFlow.env._mailDirty or (next(orderFlow.liveMailSlots) == nil and (hasCollectItemsOfSource("mail") or hasCollectItemsOfSource("alt") or hasCollectItemsOfSource("bank"))))) then
				orderFlow.env._mailDirty = false
				OrderFlow.ScanOpenMailbox()
			end
		elseif orderFlow.env.atMail then
			orderFlow.env.atMail = false
			orderFlow.env._mailDirty = false
			OrderFlow.ScanOpenMailbox()
		end

		local pk, pf = OrderFlow.GetOpenProfession()
		orderFlow.env.openProfKey = pk
		orderFlow.env.openProfFrame = pf
	end

	OrderFlow.SyncLiveEnvironment = syncLiveEnvironmentInternal

	local function refreshLiveEnvFlags()
		syncLiveEnvironmentInternal()
	end

	local function selectNextPendingAH(fromIndex)
		local ah = orderFlow.stages.ah
		local n = #ah.items
		if n == 0 then
			ah.activeIndex = 1
			return nil
		end
		local start = fromIndex or ah.activeIndex or 1
		local destKey = orderFlow.selectedDestKey
		if destKey and destKey ~= "" then
			for offset = 0, n - 1 do
				local idx = ((start - 1 + offset) % n) + 1
				local item = ah.items[idx]
				if item and item.remaining > 0 and item.status ~= "done" and item.status ~= "skipped" and itemDestQty(item, destKey) ~= nil then
					ah.activeIndex = idx
					return idx
				end
			end
		end
		for offset = 0, n - 1 do
			local idx = ((start - 1 + offset) % n) + 1
			local item = ah.items[idx]
			if item and item.remaining > 0 and item.status ~= "done" and item.status ~= "skipped" then
				ah.activeIndex = idx
				return idx
			end
		end
		return nil
	end

	local function selectNextPendingVendorInternal(fromIndex, preferInStock)
		local vSt = orderFlow.stages.vendor
		local n = #vSt.items
		if n == 0 then
			vSt.activeIndex = 1
			return nil
		end
		local start = fromIndex or vSt.activeIndex or 1
		local destKey = orderFlow.selectedDestKey
		local function pick(requireDest, requireStock)
			for offset = 0, n - 1 do
				local idx = ((start - 1 + offset) % n) + 1
				local it = vSt.items[idx]
				if it and (it.remaining or 0) > 0 and it.status ~= "done" and it.status ~= "skipped" then
					local destOk = (not requireDest) or (itemDestQty(it, destKey) ~= nil)
					local stockOk = (not requireStock) or (it.inStockHere == true and not it.hasExtendedCost and it.numAvailable ~= 0)
					if destOk and stockOk then
						vSt.activeIndex = idx
						return idx
					end
				end
			end
			return nil
		end
		if destKey and destKey ~= "" then
			if preferInStock then
				local r = pick(true, true)
				if r then return r end
			end
			local r = pick(true, false)
			if r then return r end
		end
		if preferInStock then
			local r = pick(false, true)
			if r then return r end
		end
		return pick(false, false)
	end

	local function sortCollectItems()
		local cSt = orderFlow.stages.collect
		local activeItem = cSt.items[cSt.activeIndex]
		local preferBankHere = (orderFlow.env.atBank and not orderFlow.env.atMail)
		local function rank(src)
			if preferBankHere then
				if src == "bank" then return 1
				elseif src == "mail" then return 2
				elseif src == "alt" then return 3
				else return 4 end
			else
				if src == "mail" then return 1
				elseif src == "bank" then return 2
				elseif src == "alt" then return 3
				else return 4 end
			end
		end
		table.sort(cSt.items, function(a, b)
			local ra, rb = rank(a.source), rank(b.source)
			if ra ~= rb then return ra < rb end
			return (a._order or 0) < (b._order or 0)
		end)
		if activeItem then
			for i, it in ipairs(cSt.items) do
				if it == activeItem then
					cSt.activeIndex = i
					break
				end
			end
		end
	end

	local function selectNextPendingCollectInternal(fromIndex, preferSource)
		local cSt = orderFlow.stages.collect
		local n = #cSt.items
		if n == 0 then
			cSt.activeIndex = 1
			return nil
		end
		local start = fromIndex or cSt.activeIndex or 1
		local destKey = orderFlow.selectedDestKey
		local function pick(requireDest, requireSource)
			for offset = 0, n - 1 do
				local idx = ((start - 1 + offset) % n) + 1
				local it = cSt.items[idx]
				if it and (it.source == "bank" or it.source == "mail")
					and (it.remaining or 0) > 0 and it.status ~= "done" and it.status ~= "skipped" then
					local destOk = (not requireDest) or (itemDestQty(it, destKey) ~= nil)
					local srcOk = (not requireSource) or (it.source == requireSource)
					if destOk and srcOk then
						cSt.activeIndex = idx
						return idx
					end
				end
			end
			return nil
		end
		if destKey and destKey ~= "" then
			if preferSource then
				local r = pick(true, preferSource)
				if r then return r end
			end
			local r = pick(true, nil)
			if r then return r end
		end
		if preferSource then
			local r = pick(false, preferSource)
			if r then return r end
		end
		return pick(false, nil)
	end

	local function areDependenciesSatisfied(task, byKeyOverride)
		if not (task and type(task.dependsOn) == "table" and #task.dependsOn > 0) then
			return true
		end
		local byKey = byKeyOverride
		if not byKey then
			byKey = {}
			for _, t in ipairs(orderFlow.stages.craft.tasks or {}) do
				if t and t.taskKey then byKey[t.taskKey] = t end
			end
		end
		for _, depKey in ipairs(task.dependsOn) do
			local dep = byKey[depKey]
			if dep and (dep.remainingCrafts or 0) > 0 and dep.status ~= "done" and dep.status ~= "skipped" then
				return false
			end
		end
		return true
	end

	local selectNextPendingSellInternal

	local function selectNextPendingCraftInternal(fromIndex, preferProfKey)
		local crSt = orderFlow.stages.craft
		local n = #crSt.tasks
		if n == 0 then
			crSt.activeIndex = 1
			return nil
		end
		local start = fromIndex or crSt.activeIndex or 1
		local destKey = orderFlow.selectedDestKey
		local byKey = nil
		local function getByKey()
			if not byKey then
				byKey = {}
				for i = 1, n do
					local tk = crSt.tasks[i]
					if tk and tk.taskKey then byKey[tk.taskKey] = tk end
				end
			end
			return byKey
		end
		local function pick(requireDest, requireProf, requireUnblocked)
			for offset = 0, n - 1 do
				local idx = ((start - 1 + offset) % n) + 1
				local t = crSt.tasks[idx]
				if t and (t.remainingCrafts or 0) > 0 and t.status ~= "done" and t.status ~= "skipped" then
					local destOk = (not requireDest) or (itemDestQty(t, destKey) ~= nil)
					local profOk = (not requireProf) or (t.profKey == requireProf)
					local depOk = (not requireUnblocked)
						or (not (type(t.dependsOn) == "table" and #t.dependsOn > 0))
						or areDependenciesSatisfied(t, getByKey())
					if destOk and profOk and depOk then
						crSt.activeIndex = idx
						return idx
					end
				end
			end
			return nil
		end
		if destKey and destKey ~= "" then
			if preferProfKey then
				local r = pick(true, preferProfKey, true)
				if r then return r end
			end
			local r = pick(true, nil, true) or pick(true, nil, false)
			if r then return r end
		end
		if preferProfKey then
			local r = pick(false, preferProfKey, true)
			if r then return r end
		end
		return pick(false, nil, true) or pick(false, nil, false)
	end

	function OrderFlow.EvaluateVendorCheaperAlert(item, priceOverride)
		if type(item) ~= "table" then return false end
		local id = safeNumber(item.itemID)
		if (not id or id <= 0) and type(item.name) == "string" and lookupID then
			id = safeNumber(lookupID(item.name))
			if id and id > 0 then item.itemID = id end
		end
		if not (id and id > 0) or type(ns.GetVendorVsAHChoice) ~= "function" then
			item.vendorCheaperAlert = nil
			item.vendorOverpayCopper = nil
			if item.priceAlert == "vendor_cheaper" then item.priceAlert = nil end
			return false
		end
		local checkUnit = safeNumber(priceOverride) or safeNumber(item.liveUnit) or safeNumber(item.targetUnit)
		local choice = ns.GetVendorVsAHChoice(id, { liveAHUnit = checkUnit })
		if choice and choice.isVendorItem and choice.vendorUnit and choice.vendorUnit > 0 then
			item.vendorUnitPrice = choice.vendorUnit
			item.vendorDiscountLabel = choice.discountLabel
			if checkUnit and checkUnit > choice.vendorUnit then
				item.vendorCheaperAlert = true
				item.vendorOverpayCopper = checkUnit - choice.vendorUnit
				item.priceAlert = "vendor_cheaper"
				return true, choice
			end
		else
			item.vendorUnitPrice = nil
			item.vendorDiscountLabel = nil
		end
		item.vendorCheaperAlert = nil
		item.vendorOverpayCopper = nil
		if item.priceAlert == "vendor_cheaper" then item.priceAlert = nil end
		return false, choice
	end

	local function buildAHEntryFromTerm(t, defaultTitle)
		local id = safeNumber(t.itemID)
		if (not id or id <= 0) and t.searchString and lookupID then
			id = safeNumber(lookupID(t.searchString))
		end
		local name = (id and id > 0 and itemSearchName(id)) or t.searchString or t.name
		local qty = math.max(1, math.floor((tonumber(t.quantity or t.qty) or 1) + 0.5))
		if not (name and name ~= "") then return nil end
		local targetUnit = safeNumber(t.unitPrice)
		if not targetUnit or targetUnit <= 0 then
			targetUnit = (id and id > 0 and ns.GetItemMarketPrice and safeNumber(ns.GetItemMarketPrice(id))) or 0
		end
		local prov = {}
		if type(t.provenance) == "table" and #t.provenance > 0 then
			for _, p in ipairs(t.provenance) do
				if type(p) == "table" then
					mergeProvenanceEntry(
						prov,
						p.qty or qty,
						p.subCraftName,
						p.targetName or defaultTitle,
						p.sourceKind or "shopping",
						p.sourceLabel or "Shopping",
						p.subCraftItemID,
						p.targetItemID,
						p.subCraftProf
					)
				end
			end
		elseif (type(t.targetName) == "string" and t.targetName ~= "") or (type(t.categoryName) == "string" and t.categoryName ~= "") then
			mergeProvenanceEntry(
				prov,
				qty,
				t.subCraftName,
				t.targetName or t.categoryName,
				t.sourceKind or "shopping",
				t.sourceLabel or "Shopping",
				t.subCraftItemID,
				t.targetItemID,
				t.subCraftProf
			)
		end
		local maxBuyUnit = safeNumber(t.maxBuyUnit)
		if maxBuyUnit and maxBuyUnit <= 0 then maxBuyUnit = nil end
		local breakEvenUnit = safeNumber(t.breakEvenUnit)
		if breakEvenUnit and breakEvenUnit <= 0 then breakEvenUnit = nil end
		local ahEntry = {
			itemID = id,
			name = name,
			needed = qty,
			bought = 0,
			remaining = qty,
			targetUnit = targetUnit,
			unitPrice = targetUnit,
			totalPrice = targetUnit * qty,
			maxBuyUnit = maxBuyUnit,
			breakEvenUnit = breakEvenUnit,
			overBuyCap = nil,
			buyCapMarginCopper = nil,
			liveUnit = nil,
			liveTotal = nil,
			priceDeltaPct = nil,
			priceDiffCopper = nil,
			priceDiffTotalCopper = nil,
			priceAlert = nil,
			vendorUnitPrice = nil,
			vendorDiscountLabel = nil,
			vendorCheaperAlert = nil,
			vendorOverpayCopper = nil,
			status = "pending",
			provenance = prov,
		}
		if OrderFlow.EvaluateVendorCheaperAlert then
			OrderFlow.EvaluateVendorCheaperAlert(ahEntry, targetUnit)
		end
		return ahEntry
	end

	local function extractRecipeReagents(recipe)
		local out = {}
		if type(recipe) ~= "table" or type(recipe.reagents) ~= "table" then return out end
		for _, rg in ipairs(recipe.reagents) do
			if type(rg) == "table" then
				local id = safeNumber(rg.itemID or rg.id or rg[1])
				local q = safeNumber(rg.qtyPerCraft or rg.qty or rg.count or rg[2])
				if id and id > 0 and q and q > 0 then
					local nm = (type(rg.name) == "string" and rg.name ~= "" and rg.name)
						or itemSearchName(id)
						or (ns.ItemName and ns.ItemName(id))
						or ("Item #" .. tostring(id))
					out[#out + 1] = { itemID = id, name = nm, qtyPerCraft = math.max(1, math.floor(q + 0.5)) }
				end
			end
		end
		return out
	end

	local function resetAllStages(title)
		if CartBuyer.CancelDirectBuy and orderFlow.stages.ah and orderFlow.stages.ah.directBuy then
			CartBuyer.CancelDirectBuy(nil, { silent = true, cancelServer = true })
		end
		local prevSerial = (orderFlow.stages.ah and orderFlow.stages.ah.directBuySerial) or 0
		local prevExtSerial = (orderFlow.stages.ah and orderFlow.stages.ah.externalBidSerial) or 0
		orderFlow.title = (type(title) == "string" and title ~= "") and title or "Shopping List"
		orderFlow.cartSig = nil
		orderFlow.includeAlts = nil
		orderFlow.selectedDestKey = nil
		orderFlow.stageCompletePrompt = nil
		orderFlow.notice = nil
		orderFlow.noticeKind = "info"
		orderFlow.destCache = nil
		bumpOwnershipRev()
		orderFlow.liveVendorSlots = {}
		orderFlow.liveVendorSlotsByName = {}
		orderFlow.liveBankSlots = {}
		orderFlow.liveMailSlots = {}
		orderFlow.env._vendorAutoSwitched = false
		orderFlow.env._bankAutoSwitched = false
		orderFlow.env._mailAutoSwitched = false
		orderFlow.stages.ah = {
			items = {},
			activeIndex = 1,
			waitingForAH = (not atAH()),
			spentCopper = 0,
			pendingExternal = nil,
			pendingExternalBid = nil,
			directBuy = nil,
			selfBidInFlight = false,
			directBuySerial = prevSerial + 1,
			externalBidSerial = prevExtSerial + 1,
		}
		orderFlow.stages.vendor = {
			items = {},
			activeIndex = 1,
			spentCopper = 0,
			baselineBagQty = {},
			pendingBuy = nil,
		}
		orderFlow.stages.collect = {
			items = {},
			activeIndex = 1,
			baselineBagQty = {},
			pendingTake = nil,
			collectAll = nil,
		}
		if orderFlow._setCollectActionListening then
			orderFlow._setCollectActionListening(false)
		end
		orderFlow.stages.craft = {
			tasks = {},
			activeIndex = 1,
			pendingCraft = nil,
			activeCast = nil,
			craftingBatch = nil,
		}
		local prevPostSer = (orderFlow.stages.sell and orderFlow.stages.sell.postSerial) or 0
		local prevSrchSer = (orderFlow.stages.sell and orderFlow.stages.sell.searchSerial) or 0
		orderFlow.stages.sell = {
			items = {},
			activeIndex = 1,
			duration = 2,
			equipDuration = 2,
			undercutMode = "match",
			undercutPct = 1,
			notice = nil,
			noticeKind = "info",
			pendingPost = nil,
			pendingSearch = nil,
			pendingKeyPrime = nil,
			pendingVendorSell = nil,
			warningConfirm = nil,
			lastItemInfo = nil,
			lastItemListings = nil,
			totalEarnedCopper = 0,
			totalListedCopper = 0,
			throttleBlockedAt = nil,
			postSerial = prevPostSer + 1,
			searchSerial = prevSrchSer + 1,
		}
		if ns.AHChannel and ns.AHChannel.Release then
			ns.AHChannel.Release("orderflow_sell")
		end
		refreshLiveEnvFlags()
	end

	function OrderFlow.ClearSavedState()
		resetAllStages("Shopping List")
		orderFlow.activeStage = "ah"
		orderFlow.active = false
		orderFlow._saveDirty = false
		orderFlow._saveScheduled = false
		orderFlow._saveTimerFn = nil
		orderFlow._saveSerial = (orderFlow._saveSerial or 0) + 1
		syncCartBuyerMirror()
		if type(_G.MerchantMasterDB) == "table" then
			_G.MerchantMasterDB.orderFlowState = nil
		end
		notifyOrderFlow(true)
		return true
	end

	function OrderFlow.RestoreState(saved)
		saved = saved or (type(_G.MerchantMasterDB) == "table" and _G.MerchantMasterDB.orderFlowState) or nil
		if type(saved) ~= "table" or type(saved.stages) ~= "table" then return false end
		local sAh = type(saved.stages.ah) == "table" and saved.stages.ah or {}
		local sCol = type(saved.stages.collect) == "table" and saved.stages.collect or {}
		local sVen = type(saved.stages.vendor) == "table" and saved.stages.vendor or {}
		local sCr = type(saved.stages.craft) == "table" and saved.stages.craft or {}
		local sSl = type(saved.stages.sell) == "table" and saved.stages.sell or {}
		local totalCount = #(sAh.items or {}) + #(sCol.items or {}) + #(sVen.items or {}) + #(sCr.tasks or {}) + #(sSl.items or {})
		if totalCount <= 0 then return false end

		resetAllStages(saved.title)
		orderFlow.ownerCharKey = (type(saved.ownerCharKey) == "string" and saved.ownerCharKey ~= "") and saved.ownerCharKey or nil
		orderFlow.cartSig = (type(saved.cartSig) == "string" and saved.cartSig ~= "") and saved.cartSig or nil
		orderFlow.includeAlts = (type(saved.includeAlts) == "boolean") and saved.includeAlts or nil
		orderFlow.selectedDestKey = (type(saved.selectedDestKey) == "string" and saved.selectedDestKey ~= "") and saved.selectedDestKey or nil
		local isCharSwitched = (orderFlow.ownerCharKey ~= nil and app and type(app.charKey) == "string" and app.charKey ~= "" and orderFlow.ownerCharKey ~= app.charKey)

		local ah = orderFlow.stages.ah
		ah.items = clonePersistArray(sAh.items, function(it)
			it.needed = math.max(1, math.floor((tonumber(it.needed) or 1) + 0.5))
			it.bought = math.max(0, math.min(it.needed, math.floor((tonumber(it.bought) or 0) + 0.5)))
			if it.status == "done" then
				it.bought = math.max(it.bought, it.needed)
				it.remaining = 0
			elseif it.status == "skipped" then
				it.remaining = math.max(0, it.needed - it.bought)
			else
				it.remaining = math.max(0, it.needed - it.bought)
				it.status = (it.remaining <= 0) and "done" or "pending"
			end
			it.unitPrice = tonumber(it.targetUnit or it.unitPrice) or 0
			it.totalPrice = it.unitPrice * it.remaining
		end)
		ah.spentCopper = math.max(0, tonumber(sAh.spentCopper) or 0)
		ah.activeIndex = (#ah.items > 0) and math.max(1, math.min(#ah.items, math.floor(tonumber(sAh.activeIndex) or 1))) or 1

		local selfAltNames = {}
		local function addSelfAltName(raw)
			if not readable(raw) or type(raw) ~= "string" then return end
			local trimmed = raw:match("^%s*(.-)%s*$")
			if not trimmed or trimmed == "" then return end
			selfAltNames[trimmed:lower()] = true
			local base = trimmed:match("^([^%-]+)")
			if base then
				base = base:match("^%s*(.-)%s*$")
				if base and base ~= "" then
					selfAltNames[base:lower()] = true
					local firstW = base:match("^([^%s]+)%s+")
					if firstW and firstW ~= "" then
						selfAltNames[firstW:lower()] = true
					end
				end
			end
		end
		if type(app.char) == "table" then
			addSelfAltName(app.char.name)
			addSelfAltName(app.char.firstName)
		end
		if ns.GetPlayerFullName then
			local okU, uFull, uFirst = pcall(ns.GetPlayerFullName)
			if okU then
				addSelfAltName(uFull)
				addSelfAltName(uFirst)
			end
		elseif type(_G.UnitName) == "function" then
			local okU, uName = pcall(_G.UnitName, "player")
			if okU then addSelfAltName(uName) end
		end
		local function isSelfAltOwnerName(raw)
			if not readable(raw) or type(raw) ~= "string" then return false end
			local trimmed = raw:match("^%s*(.-)%s*$")
			if not trimmed or trimmed == "" then return false end
			if selfAltNames[trimmed:lower()] then return true end
			local base = trimmed:match("^([^%-]+)")
			if base then
				base = base:match("^%s*(.-)%s*$")
				if base and base ~= "" and selfAltNames[base:lower()] then return true end
			end
			return false
		end

		local col = orderFlow.stages.collect
		local rawColItems = clonePersistArray(sCol.items, function(it)
			it.needed = math.max(1, math.floor((tonumber(it.needed) or 1) + 0.5))
			it.collected = math.max(0, math.min(it.needed, math.floor((tonumber(it.collected) or 0) + 0.5)))
			it._createdByAH = (it._createdByAH == true) and true or nil
			it.purchasedFromAH = (it.purchasedFromAH == true) and true or nil
			it.mailFromAlt = (it.mailFromAlt == true) and true or nil
			local rawAhAdd = tonumber(it._ahAddedQty)
			it._ahAddedQty = (rawAhAdd and rawAhAdd > 0) and math.min(it.needed, math.floor(rawAhAdd + 0.5)) or nil
			local rawSet = tonumber(it._ahTransitSettled)
			it._ahTransitSettled = (rawSet and rawSet > 0) and math.floor(rawSet + 0.5) or nil
			local hasAltMeta = (type(it.altOwners) == "table" and #it.altOwners > 0)
				or (type(it.altLabel) == "string" and it.altLabel ~= "")
			if it.source == "alt" or it.status == "alt_info" or (it.source == "mail" and hasAltMeta) then
				it.source = "alt"
				it.status = "alt_info"
				it.remaining = math.max(0, it.needed - it.collected)
			elseif it.status == "done" or it.source == "bags" then
				it.collected = math.max(it.collected, it.needed)
				it.remaining = 0
				it.status = "done"
			elseif it.status == "skipped" then
				it.remaining = math.max(0, it.needed - it.collected)
			else
				it.remaining = math.max(0, it.needed - it.collected)
				it.status = (it.remaining <= 0) and "done" or "pending"
			end
			if it.itemID and it.itemID > 0 then
				col.baselineBagQty[it.itemID] = getLiveBagCount(it.itemID)
			end
		end)
		local filteredColItems = {}
		for _, it in ipairs(rawColItems) do
			local dropItem = false
			if not isCharSwitched and (it.source == "alt" or it.status == "alt_info") then
				if type(it.altOwners) == "table" and #it.altOwners > 0 then
					local keptAlts = {}
					for _, a in ipairs(it.altOwners) do
						if type(a) == "table" and not isSelfAltOwnerName(a.name) then
							keptAlts[#keptAlts + 1] = a
						end
					end
					if #keptAlts == 0 then
						dropItem = true
					elseif #keptAlts < #it.altOwners then
						it.altOwners = keptAlts
						local altParts = {}
						local altQtySum = 0
						for _, a in ipairs(keptAlts) do
							local aq = math.max(0, math.floor((tonumber(a.qty) or 0) + 0.5))
							altQtySum = altQtySum + aq
							altParts[#altParts + 1] = string.format("%s (%s %dx)", tostring(a.name or "Alt"), tostring(a.location or "Bags"), aq)
						end
						it.altLabel = "On Alt: " .. table.concat(altParts, ", ")
						if altQtySum > 0 and altQtySum < (it.needed or 1) then
							it.needed = altQtySum
							it.collected = math.min(it.collected or 0, it.needed)
							it.remaining = math.max(0, it.needed - it.collected)
						end
					end
				elseif type(it.altLabel) == "string" and not it.altLabel:find(",", 1, true) then
					local lblName = it.altLabel:match("^On Alt:%s*([^%(]+)")
					if lblName and isSelfAltOwnerName(lblName) then
						dropItem = true
					end
				end
			end
			if not dropItem then
				if it._ahTransitSettled then
					it._ahTransitSettled = (it.remaining > 0) and math.min(it.remaining, it._ahTransitSettled) or nil
				end
				filteredColItems[#filteredColItems + 1] = it
			end
		end
		col.items = filteredColItems
		col.activeIndex = (#col.items > 0) and math.max(1, math.min(#col.items, math.floor(tonumber(sCol.activeIndex) or 1))) or 1

		local ven = orderFlow.stages.vendor
		ven.items = clonePersistArray(sVen.items, function(it)
			it.needed = math.max(1, math.floor((tonumber(it.needed) or 1) + 0.5))
			it.bought = math.max(0, math.min(it.needed, math.floor((tonumber(it.bought) or 0) + 0.5)))
			if it.status == "done" then
				it.bought = math.max(it.bought, it.needed)
				it.remaining = 0
			elseif it.status == "skipped" then
				it.remaining = math.max(0, it.needed - it.bought)
			else
				it.remaining = math.max(0, it.needed - it.bought)
				it.status = (it.remaining <= 0) and "done" or "pending"
			end
			it.unitPrice = tonumber(it.unitPrice) or 0
			it.totalPrice = it.unitPrice * it.remaining
			if it.itemID and it.itemID > 0 then
				ven.baselineBagQty[it.itemID] = getLiveBagCount(it.itemID)
			end
		end)
		ven.spentCopper = math.max(0, tonumber(sVen.spentCopper) or 0)
		ven.activeIndex = (#ven.items > 0) and math.max(1, math.min(#ven.items, math.floor(tonumber(sVen.activeIndex) or 1))) or 1

		local cr = orderFlow.stages.craft
		cr.tasks = clonePersistArray(sCr.tasks, function(t)
			t.neededCrafts = math.max(1, math.floor((tonumber(t.neededCrafts) or 1) + 0.5))
			t.completedCrafts = math.max(0, math.min(t.neededCrafts, math.floor((tonumber(t.completedCrafts) or 0) + 0.5)))
			if t.status == "done" then
				t.completedCrafts = math.max(t.completedCrafts, t.neededCrafts)
				t.remainingCrafts = 0
			elseif t.status == "skipped" then
				t.remainingCrafts = math.max(0, t.neededCrafts - t.completedCrafts)
			else
				t.remainingCrafts = math.max(0, t.neededCrafts - t.completedCrafts)
				t.status = (t.remainingCrafts <= 0) and "done" or "pending"
			end
		end)
		cr.activeIndex = (#cr.tasks > 0) and math.max(1, math.min(#cr.tasks, math.floor(tonumber(sCr.activeIndex) or 1))) or 1

		-- Self-heal persisted Collect Owned rows inflated beyond total craft-order demand
		if #cr.tasks > 0 and #col.items > 0 then
			local craftNeedByID = {}
			for _, t in ipairs(cr.tasks) do
				local nCrafts = math.max(0, tonumber(t.neededCrafts) or 0)
				if nCrafts > 0 then
					for _, rg in ipairs(t.reagents or {}) do
						local rID = safeNumber(rg.itemID)
						local rQty = math.max(0, tonumber(rg.qtyPerCraft) or 0)
						if rID and rID > 0 and rQty > 0 then
							craftNeedByID[rID] = (craftNeedByID[rID] or 0) + (nCrafts * rQty)
						end
					end
				end
			end
			local colByID = {}
			for _, it in ipairs(col.items) do
				if it.status ~= "skipped" and it.itemID and it.itemID > 0 then
					local list = colByID[it.itemID]
					if not list then
						list = {}
						colByID[it.itemID] = list
					end
					list[#list + 1] = it
				end
			end
			local dropSet = {}
			for itemID, rows in pairs(colByID) do
				local craftCap = craftNeedByID[itemID] or 0
				if craftCap > 0 then
					local allCraftProv = true
					local totalNeed = 0
					for _, it in ipairs(rows) do
						totalNeed = totalNeed + math.max(0, tonumber(it.needed) or 0)
						if type(it.provenance) ~= "table" or #it.provenance == 0 then
							allCraftProv = false
						else
							for _, p in ipairs(it.provenance) do
								if type(p) ~= "table" or (p.sourceKind ~= "craft_order" and p.sourceKind ~= "sub_craft") then
									allCraftProv = false
									break
								end
							end
						end
					end
					if allCraftProv and totalNeed > craftCap then
						local excess = totalNeed - craftCap
						local function trimRow(it)
							if excess <= 0 or it.status == "done" or (it.remaining or 0) <= 0 then return end
							local cut = math.min(excess, it.remaining or 0)
							if cut <= 0 then return end
							it.needed = math.max(0, (it.needed or 0) - cut)
							it.remaining = math.max(0, it.needed - (it.collected or 0))
							if it._ahAddedQty then
								local remAh = math.max(0, it._ahAddedQty - cut)
								it._ahAddedQty = (remAh > 0) and math.min(it.needed, remAh) or nil
							end
							if it._ahTransitSettled then
								it._ahTransitSettled = (it.remaining > 0) and math.min(it.remaining, it._ahTransitSettled) or nil
							end
							if it.needed <= 0 then
								dropSet[it] = true
							elseif it.remaining <= 0 then
								it.status = "done"
							end
							excess = excess - cut
						end
						for _, it in ipairs(rows) do
							if it.source == "mail" and it.purchasedFromAH == true then trimRow(it) end
						end
						for _, it in ipairs(rows) do
							if it.source == "alt" or it.status == "alt_info" then trimRow(it) end
						end
						for _, it in ipairs(rows) do
							trimRow(it)
						end
					end
				end
			end
			if next(dropSet) ~= nil then
				local healed = {}
				for _, it in ipairs(col.items) do
					if not dropSet[it] then healed[#healed + 1] = it end
				end
				col.items = healed
				col.activeIndex = (#col.items > 0) and math.max(1, math.min(#col.items, col.activeIndex or 1)) or 1
			end
		end

		local sl = orderFlow.stages.sell
		sl.duration = (sSl.duration == 1 or sSl.duration == 2 or sSl.duration == 3) and sSl.duration or 2
		sl.equipDuration = (sSl.equipDuration == 1 or sSl.equipDuration == 2 or sSl.equipDuration == 3) and sSl.equipDuration or 2
		sl.undercutMode = (sSl.undercutMode == "match" or sSl.undercutMode == "1c" or sSl.undercutMode == "1s" or sSl.undercutMode == "pct") and sSl.undercutMode or "match"
		sl.undercutPct = math.max(0, math.min(50, tonumber(sSl.undercutPct) or 1))
		sl.totalEarnedCopper = math.max(0, tonumber(sSl.totalEarnedCopper) or 0)
		sl.totalListedCopper = math.max(0, tonumber(sSl.totalListedCopper) or 0)
		sl.items = clonePersistArray(sSl.items, function(it)
			it.totalQty = math.max(1, math.floor((tonumber(it.totalQty or it.needed) or 1) + 0.5))
			it.needed = it.totalQty
			it.soldQty = math.max(0, math.min(it.totalQty, math.floor((tonumber(it.soldQty) or 0) + 0.5)))
			if it.status == "done" then
				it.soldQty = math.max(it.soldQty, it.totalQty)
				it.remaining = 0
			elseif it.status == "skipped" then
				it.remaining = math.max(0, it.totalQty - it.soldQty)
			else
				it.remaining = math.max(0, it.totalQty - it.soldQty)
				it.status = (it.remaining <= 0) and "done" or "pending"
			end
			it.channel = (it.channel == "vendor") and "vendor" or "ah"
			it.bidPrice = 0
			it.inBags = 0
			if it.postQty ~= nil then
				it.postQty = math.max(0, math.floor((tonumber(it.postQty) or 0) + 0.5))
			end
			if it.status ~= "done" and it.customPrice ~= nil
				and safeNumber(it.selectedListingPrice) and safeNumber(it.selectedListingPrice) > 0 then
				it.selectedListingPrice = OrderFlow.NormalizeSellPrice(it.selectedListingPrice)
				it.selectedListingForceMatch = (it.selectedListingForceMatch == true)
				it.selectedListingIsOwn = (it.selectedListingIsOwn == true)
			else
				it.selectedListingPrice = nil
				it.selectedListingForceMatch = nil
				it.selectedListingIsOwn = nil
			end
		end)
		applySellableBagCounts(sl.items)
		sl.activeIndex = (#sl.items > 0) and math.max(1, math.min(#sl.items, math.floor(tonumber(sSl.activeIndex) or 1))) or 1

		orderFlow.activeStage = (saved.activeStage and STAGE_INDEX_BY_KEY[saved.activeStage]) and saved.activeStage or "ah"
		orderFlow.active = true
		refreshLiveEnvFlags()
		if orderFlow.env.atVendor then OrderFlow.ScanOpenVendor() end
		if orderFlow.env.atBank then OrderFlow.ScanOpenBank() end
		if orderFlow.env.atMail then OrderFlow.ScanOpenMailbox() end
		if isCharSwitched and OrderFlow.RefreshCollectForCurrentChar then
			OrderFlow.RefreshCollectForCurrentChar({ silent = true, preserveStage = true, charSwitched = true })
		end
		notifyOrderFlow(true)
		return true
	end

	-----------------------------------------------------------------------------------------------
	-- 4.1 Core Lifecycle & Stage Navigation
	-----------------------------------------------------------------------------------------------
	function OrderFlow.GetState()
		return orderFlow
	end

	function OrderFlow.SetOnUpdate(fn)
		orderFlow.onUpdate = fn
	end

	function OrderFlow.GetActiveStage()
		return orderFlow.activeStage or "ah"
	end

	function OrderFlow.SetActiveStage(stageKey)
		if not STAGE_INDEX_BY_KEY[stageKey] then return false end
		if orderFlow.activeStage == "ah" and stageKey ~= "ah" and orderFlow.stages.ah and orderFlow.stages.ah.directBuy then
			CartBuyer.CancelDirectBuy(nil, { silent = true, cancelServer = true })
		end
		orderFlow.activeStage = stageKey
		syncLiveEnvironmentInternal()
		OrderFlow.FlushDirtyBagsIfHidden()
		if stageKey == "ah" then
			if orderFlow.env.atAH then
				orderFlow.active = true
			end
		elseif stageKey == "vendor" and orderFlow.env.atVendor then
			local stocked = OrderFlow.ScanOpenVendor()
			if stocked > 0 then
				local vSt = orderFlow.stages.vendor
				local curV = vSt.items and vSt.items[vSt.activeIndex]
				if not curV or not curV.inStockHere or (curV.remaining or 0) <= 0 or curV.status == "done" or curV.status == "skipped" then
					selectNextPendingVendorInternal(1, true)
				end
			end
		elseif stageKey == "collect" then
			if orderFlow.env.atBank then OrderFlow.ScanOpenBank() end
			if orderFlow.env.atMail then OrderFlow.ScanOpenMailbox() end
			sortCollectItems()
		elseif stageKey == "craft" then
			local pk, pf = OrderFlow.GetOpenProfession()
			orderFlow.env.openProfKey = pk
			orderFlow.env.openProfFrame = pf
		end
		notifyOrderFlow()
		return true
	end

	function OrderFlow.GetStageStats(stageKey)
		stageKey = stageKey or orderFlow.activeStage or "ah"
		if stageKey == "ah" then
			local ah = orderFlow.stages.ah
			local total, done, remaining = 0, 0, 0
			local totalUnits, doneUnits, remainingUnits = 0, 0, 0
			local totalEstCopper, remainingEstCopper = 0, 0
			for _, it in ipairs(ah.items or {}) do
				total = total + 1
				local needed = math.max(0, tonumber(it.needed) or 0)
				local bought = math.max(0, math.min(needed, tonumber(it.bought) or 0))
				local rem = math.max(0, tonumber(it.remaining) or (needed - bought))
				local targetU = tonumber(it.targetUnit) or tonumber(it.unitPrice) or 0
				local liveOrTarget = (it.liveUnit and it.liveUnit > 0) and it.liveUnit or targetU
				totalUnits = totalUnits + needed
				doneUnits = doneUnits + bought
				totalEstCopper = totalEstCopper + (targetU * needed)
				if it.status == "done" or it.status == "skipped" or rem <= 0 then
					done = done + 1
				else
					remaining = remaining + 1
					remainingUnits = remainingUnits + rem
					remainingEstCopper = remainingEstCopper + (liveOrTarget * rem)
				end
			end
			return {
				total = total,
				done = done,
				remaining = remaining,
				actionableRemaining = remaining,
				empty = (total == 0),
				complete = (remaining == 0),
				totalUnits = totalUnits,
				doneUnits = doneUnits,
				remainingUnits = remainingUnits,
				spentCopper = tonumber(ah.spentCopper) or 0,
				remainingEstCopper = remainingEstCopper,
				totalEstCopper = totalEstCopper,
			}
		elseif stageKey == "vendor" then
			local vSt = orderFlow.stages.vendor
			local total, done, remaining = 0, 0, 0
			local totalUnits, doneUnits, remainingUnits = 0, 0, 0
			local totalEstCopper, remainingEstCopper = 0, 0
			for _, it in ipairs(vSt.items or {}) do
				total = total + 1
				local needed = math.max(0, tonumber(it.needed) or 0)
				local bought = math.max(0, math.min(needed, tonumber(it.bought) or 0))
				local rem = math.max(0, tonumber(it.remaining) or (needed - bought))
				local unitP = tonumber(it.unitPrice) or 0
				local liveOrEst = (it.liveUnit and it.liveUnit > 0) and it.liveUnit or unitP
				totalUnits = totalUnits + needed
				doneUnits = doneUnits + bought
				totalEstCopper = totalEstCopper + (unitP * needed)
				if it.status == "done" or it.status == "skipped" or rem <= 0 then
					done = done + 1
				else
					remaining = remaining + 1
					remainingUnits = remainingUnits + rem
					remainingEstCopper = remainingEstCopper + (liveOrEst * rem)
				end
			end
			return {
				total = total,
				done = done,
				remaining = remaining,
				actionableRemaining = remaining,
				empty = (total == 0),
				complete = (remaining == 0),
				totalUnits = totalUnits,
				doneUnits = doneUnits,
				remainingUnits = remainingUnits,
				spentCopper = tonumber(vSt.spentCopper) or 0,
				remainingEstCopper = remainingEstCopper,
				totalEstCopper = totalEstCopper,
			}
		elseif stageKey == "collect" then
			local cSt = orderFlow.stages.collect
			local total, done, actionableRemaining, altCount, bagsCount = 0, 0, 0, 0, 0
			local totalUnits, doneUnits, remainingUnits = 0, 0, 0
			for _, it in ipairs(cSt.items or {}) do
				total = total + 1
				local needed = math.max(0, tonumber(it.needed) or 0)
				local coll = math.max(0, math.min(needed, tonumber(it.collected) or 0))
				local rem = math.max(0, tonumber(it.remaining) or (needed - coll))
				totalUnits = totalUnits + needed
				doneUnits = doneUnits + coll
				if it.source == "bags" then
					bagsCount = bagsCount + 1
				end
				if it.status == "done" or it.status == "skipped" or rem <= 0 then
					done = done + 1
				elseif it.source == "alt" or it.status == "alt_info" then
					altCount = altCount + 1
				else
					actionableRemaining = actionableRemaining + 1
					remainingUnits = remainingUnits + rem
				end
			end
			return {
				total = total,
				done = done,
				remaining = actionableRemaining,
				actionableRemaining = actionableRemaining,
				altCount = altCount,
				bagsCount = bagsCount,
				empty = (total == 0),
				complete = (actionableRemaining == 0 and altCount == 0),
				totalUnits = totalUnits,
				doneUnits = doneUnits,
				remainingUnits = remainingUnits,
				spentCopper = 0,
				remainingEstCopper = 0,
				totalEstCopper = 0,
			}
		elseif stageKey == "craft" then
			local crSt = orderFlow.stages.craft
			local total, done, remaining, ready = 0, 0, 0, 0
			local totalUnits, doneUnits, remainingUnits = 0, 0, 0
			for _, t in ipairs(crSt.tasks or {}) do
				total = total + 1
				local needed = math.max(0, tonumber(t.neededCrafts) or 0)
				local comp = math.max(0, math.min(needed, tonumber(t.completedCrafts) or 0))
				local rem = math.max(0, tonumber(t.remainingCrafts) or (needed - comp))
				totalUnits = totalUnits + needed
				doneUnits = doneUnits + comp
				if t.status == "done" or t.status == "skipped" or rem <= 0 then
					done = done + 1
				else
					remaining = remaining + 1
					remainingUnits = remainingUnits + rem
					local rd = OrderFlow.ComputeTaskReadiness and OrderFlow.ComputeTaskReadiness(t) or nil
					if rd and (rd.canCraftNow or 0) > 0 then
						ready = ready + 1
					end
				end
			end
			return {
				total = total,
				done = done,
				remaining = remaining,
				ready = ready,
				actionableRemaining = remaining,
				empty = (total == 0),
				complete = (remaining == 0),
				totalUnits = totalUnits,
				doneUnits = doneUnits,
				remainingUnits = remainingUnits,
				spentCopper = 0,
				remainingEstCopper = 0,
				totalEstCopper = 0,
			}
		elseif stageKey == "sell" then
			local sl = orderFlow.stages.sell
			local total, done, remaining = 0, 0, 0
			local totalUnits, doneUnits, remainingUnits = 0, 0, 0
			local ahCount, vendorCount = 0, 0
			for _, it in ipairs(sl.items or {}) do
				total = total + 1
				local needed = math.max(0, tonumber(it.totalQty or it.needed) or 0)
				local sold = math.max(0, math.min(needed, tonumber(it.soldQty) or 0))
				local rem = math.max(0, tonumber(it.remaining) or (needed - sold))
				totalUnits = totalUnits + needed
				doneUnits = doneUnits + sold
				if it.channel == "vendor" then vendorCount = vendorCount + 1 else ahCount = ahCount + 1 end
				if it.status == "done" or it.status == "skipped" or rem <= 0 then
					done = done + 1
				else
					remaining = remaining + 1
					remainingUnits = remainingUnits + rem
				end
			end
			return {
				total = total,
				done = done,
				remaining = remaining,
				actionableRemaining = remaining,
				empty = (total == 0),
				complete = (remaining == 0),
				totalUnits = totalUnits,
				doneUnits = doneUnits,
				remainingUnits = remainingUnits,
				spentCopper = 0,
				earnedCopper = tonumber(sl.totalEarnedCopper) or 0,
				listedCopper = tonumber(sl.totalListedCopper) or 0,
				remainingEstCopper = 0,
				totalEstCopper = 0,
				ahCount = ahCount,
				vendorCount = vendorCount,
			}
		end
		return {
			total = 0, done = 0, remaining = 0, actionableRemaining = 0,
			empty = true, complete = true, totalUnits = 0, doneUnits = 0,
			remainingUnits = 0, spentCopper = 0, remainingEstCopper = 0, totalEstCopper = 0,
		}
	end

	function OrderFlow.GetPipelineSummary()
		local out = {}
		for i, meta in ipairs(STAGE_META) do
			local st = OrderFlow.GetStageStats(meta.key)
			out[i] = {
				key = meta.key,
				index = meta.index,
				label = meta.label,
				shortLabel = meta.shortLabel,
				done = st.done,
				total = st.total,
				remaining = st.remaining,
				actionableRemaining = st.actionableRemaining,
				complete = st.complete,
				empty = st.empty,
				active = (orderFlow.activeStage == meta.key),
			}
		end
		return out
	end

	function OrderFlow.GetNextIncompleteStage(fromStageKey)
		local fromIdx = STAGE_INDEX_BY_KEY[fromStageKey or orderFlow.activeStage] or 1
		for i = fromIdx + 1, #STAGE_META do
			local k = STAGE_META[i].key
			local st = OrderFlow.GetStageStats(k)
			if not st.empty and not st.complete then return k end
		end
		for i = 1, fromIdx - 1 do
			local k = STAGE_META[i].key
			local st = OrderFlow.GetStageStats(k)
			if not st.empty and not st.complete then return k end
		end
		return nil
	end

	function OrderFlow.AdvanceToNextStage()
		local nextKey = OrderFlow.GetNextIncompleteStage(orderFlow.activeStage)
		if nextKey then
			OrderFlow.SetActiveStage(nextKey)
			return nextKey
		end
		return nil
	end

	function OrderFlow.GetWaitingMessage(stageKey)
		stageKey = stageKey or orderFlow.activeStage or "ah"
		syncLiveEnvironmentInternal()
		if stageKey == "ah" then
			if not orderFlow.env.atAH then return "Please open Auction House to start." end
			return nil
		elseif stageKey == "vendor" then
			if not orderFlow.env.atVendor then return "Please open a Vendor to start." end
			return nil
		elseif stageKey == "collect" then
			return OrderFlow.GetCollectWaitingMessage()
		elseif stageKey == "craft" then
			local crSt = orderFlow.stages.craft
			local task = crSt.tasks[crSt.activeIndex]
			if not task or (task.remainingCrafts or 0) <= 0 or task.status == "done" or task.status == "skipped" then
				local idx = selectNextPendingCraftInternal(1, nil)
				task = idx and crSt.tasks[idx] or nil
			end
			if task and (task.remainingCrafts or 0) > 0 and task.status ~= "done" and task.status ~= "skipped" then
				local openKey = OrderFlow.GetOpenProfession()
				orderFlow.env.openProfKey = openKey
				if openKey ~= task.profKey then
					return "Please open " .. tostring(task.profName or "Profession") .. " to start."
				end
			end
			return nil
		end
		return nil
	end

	function OrderFlow.OnWindowHide()
		if orderFlow.stages.ah and orderFlow.stages.ah.directBuy and CartBuyer.CancelDirectBuy then
			CartBuyer.CancelDirectBuy(nil, { silent = true, cancelServer = true })
		end
		orderFlow.active = false
		orderFlow.destCache = nil
		orderFlow.stages.ah.pendingExternal = nil
		orderFlow.stages.ah.pendingExternalBid = nil
		orderFlow.stages.ah.externalBidSerial = (orderFlow.stages.ah.externalBidSerial or 0) + 1
		orderFlow.stages.ah.directBuy = nil
		orderFlow.stages.ah.selfBidInFlight = false
		local sl = orderFlow.stages.sell
		if sl and sl.pendingPost and sl.pendingPost.multisellActive
			and C_AuctionHouse and type(C_AuctionHouse.CancelSell) == "function" then
			pcall(C_AuctionHouse.CancelSell)
		end
		if ns.AHChannel and ns.AHChannel.Release then
			ns.AHChannel.Release("cart_buyer")
			ns.AHChannel.Release("orderflow_sell")
		end
		orderFlow.stages.vendor.pendingBuy = nil
		orderFlow.stages.collect.pendingTake = nil
		if orderFlow.stages.collect.collectAll then
			orderFlow.stages.collect.collectAll.active = false
			orderFlow.stages.collect.collectAll = nil
		end
		if orderFlow._setCollectActionListening then
			orderFlow._setCollectActionListening(false)
		end
		local crSt = orderFlow.stages.craft
		crSt.pendingCraft = nil
		crSt.activeCast = nil
		crSt.craftingBatch = nil
		if sl then
			sl.pendingVendorSell = nil
			sl.warningConfirm = nil
			sl.pendingPost = nil
			sl.pendingSearch = nil
			sl.pendingKeyPrime = nil
			sl.pendingRetryScan = nil
			sl.scanRetrySerial = (sl.scanRetrySerial or 0) + 1
		end
		syncCartBuyerMirror()
	end

	function OrderFlow.LoadAHTerms(terms, title)
		resetAllStages(title)
		orderFlow.activeStage = "ah"
		orderFlow.active = false
		local items = orderFlow.stages.ah.items
		for _, t in ipairs(terms or {}) do
			local entry = buildAHEntryFromTerm(t, orderFlow.title)
			if entry then
				items[#items + 1] = entry
			end
		end
		notifyOrderFlow()
		return #items
	end

	function OrderFlow.LoadFromShoppingRows(rows, opts)
		opts = type(opts) == "table" and opts or {}
		local title = opts.title or "Shopping List"
		local preserveProgress = (opts.preserveProgress == true)
		local prevSnap = nil
		if preserveProgress and OrderFlow.HasAnyItems and OrderFlow.HasAnyItems() then
			local prevDone = (OrderFlow.IsCraftCycleComplete and OrderFlow.IsCraftCycleComplete())
				or (OrderFlow.IsPipelineComplete and OrderFlow.IsPipelineComplete())
				or false
			local st = orderFlow.stages
			prevSnap = {
				pipelineComplete = prevDone,
				ahSpent = (not prevDone and st.ah and tonumber(st.ah.spentCopper)) or 0,
				venSpent = (not prevDone and st.vendor and tonumber(st.vendor.spentCopper)) or 0,
				ah = {},
				collect = {},
				ownedUsedByKey = {},
				mailCollectedByKey = {},
				ahMail = {},
				vendor = {},
				craft = {},
				craftBySpell = {},
				sell = {},
				sellMeta = st.sell and {
					duration = st.sell.duration,
					equipDuration = st.sell.equipDuration,
					undercutMode = st.sell.undercutMode,
					undercutPct = st.sell.undercutPct,
					totalEarnedCopper = st.sell.totalEarnedCopper,
					totalListedCopper = st.sell.totalListedCopper,
					notice = st.sell.notice,
					noticeKind = st.sell.noticeKind,
				} or nil,
			}
			if not prevDone then
				for _, it in ipairs((st.ah and st.ah.items) or {}) do
					local k = it.itemID or (type(it.name) == "string" and it.name:lower())
					if k then prevSnap.ah[k] = { bought = tonumber(it.bought) or 0, skipped = (it.status == "skipped") } end
				end
				for _, it in ipairs((st.collect and st.collect.items) or {}) do
					local base = it.itemID or (type(it.name) == "string" and it.name:lower())
					if base and it.source then
						prevSnap.collect[tostring(it.source) .. ":" .. tostring(base)] = { collected = tonumber(it.collected) or 0, skipped = (it.status == "skipped") }
						local itNeeded = tonumber(it.needed) or 0
						local ahAdded = 0
						if it.source == "mail" and it.purchasedFromAH == true then
							local rawAdd = tonumber(it._ahAddedQty)
							ahAdded = rawAdd and math.min(itNeeded, math.max(0, rawAdd)) or itNeeded
						end
						local ownedPortion = math.max(0, itNeeded - ahAdded)
						if ownedPortion > 0 then
							prevSnap.ownedUsedByKey[base] = (prevSnap.ownedUsedByKey[base] or 0) + ownedPortion
						end
						if it.source == "mail" then
							prevSnap.mailCollectedByKey[base] = (prevSnap.mailCollectedByKey[base] or 0) + (tonumber(it.collected) or 0)
						end
						local ahRem = (it.source == "mail" and it.purchasedFromAH == true and it.status ~= "skipped")
							and math.min(tonumber(it.remaining) or 0, ahAdded)
							or 0
						if ahRem > 0 then
							local ahSet = math.min(ahRem, math.max(0, tonumber(it._ahTransitSettled) or 0))
							local prevM = prevSnap.ahMail[base]
							if prevM then
								prevM.needed = prevM.needed + ahRem
								prevM.remaining = prevM.remaining + ahRem
								prevM.ahTransitSettled = (prevM.ahTransitSettled or 0) + ahSet
							else
								prevSnap.ahMail[base] = {
									itemID = it.itemID,
									name = it.name,
									itemLink = it.itemLink,
									needed = ahRem,
									remaining = ahRem,
									ahTransitSettled = ahSet,
									provenance = cloneProvenanceList(it.provenance),
								}
							end
						end
					end
				end
				for _, it in ipairs((st.vendor and st.vendor.items) or {}) do
					local k = it.itemID or (type(it.name) == "string" and it.name:lower())
					if k then prevSnap.vendor[k] = { bought = tonumber(it.bought) or 0, skipped = (it.status == "skipped") } end
				end
				for _, t in ipairs((st.craft and st.craft.tasks) or {}) do
					local rec = {
						completedCrafts = tonumber(t.completedCrafts) or 0,
						skipped = (t.status == "skipped"),
						measuredCastMs = safeNumber(t.measuredCastMs),
					}
					if t.taskKey then prevSnap.craft[t.taskKey] = rec end
					if t.profKey and t.spellID then
						prevSnap.craftBySpell[tostring(t.profKey) .. ":" .. tostring(t.spellID)] = rec
					end
				end
			end
			for _, it in ipairs((st.sell and st.sell.items) or {}) do
				local k = it.itemID or (type(it.name) == "string" and it.name:lower())
				if k then
					prevSnap.sell[k] = {
						isFromBag = (it.isFromBag == true),
						soldQty = tonumber(it.soldQty) or 0,
						totalQty = tonumber(it.totalQty) or nil,
						postQty = it.postQty,
						customQty = (it.customQty == true),
						skipped = (it.status == "skipped"),
						channel = it.channel,
						customPrice = it.customPrice,
						selectedListingPrice = it.selectedListingPrice,
						selectedListingForceMatch = it.selectedListingForceMatch,
						selectedListingIsOwn = it.selectedListingIsOwn,
						bidPrice = it.bidPrice,
					}
				end
			end
		end
		resetAllStages(title)
		orderFlow.ownerCharKey = (app and app.charKey) or nil
		orderFlow.cartSig = (type(opts.cartSig) == "string" and opts.cartSig ~= "") and opts.cartSig or nil
		orderFlow.includeAlts = (type(opts.includeAlts) == "boolean") and opts.includeAlts or nil

		local profMap = opts.profMap
			or (ns.GetLivePlayerProfessions and ns.GetLivePlayerProfessions())
			or (ns.GetPlayerProfessions and ns.GetPlayerProfessions())
			or {}
		local ownershipFn = (type(opts.ownershipProvider) == "function" and opts.ownershipProvider)
			or (type(app.getItemOwnershipBreakdown) == "function" and app.getItemOwnershipBreakdown)
			or defaultOwnershipProvider

		local mainItemByGroup, mainNameByGroup = {}, {}
		local subItemByGroup, subProfByGroup = {}, {}
		for _, row in ipairs(rows or {}) do
			if type(row) == "table" then
				if row.isMainRow and row.mainGroupKey then
					if safeNumber(row.itemID) then mainItemByGroup[row.mainGroupKey] = safeNumber(row.itemID) end
					if type(row.name) == "string" and row.name ~= "" then mainNameByGroup[row.mainGroupKey] = row.name end
				elseif row.isSubBranchRoot and row.subGroupKey then
					if safeNumber(row.itemID) then subItemByGroup[row.subGroupKey] = safeNumber(row.itemID) end
					if type(row.craftProf) == "string" and row.craftProf ~= "" then
						subProfByGroup[row.subGroupKey] = row.craftProf
					elseif type(row.prof) == "string" and row.prof ~= "" then
						subProfByGroup[row.subGroupKey] = row.prof
					end
				end
			end
		end

		local ahTerms, ahByKey, ahMetaByKey = {}, {}, {}
		local vendorOrder, vendorByKey = {}, {}
		local ownedOrder, ownedByKey = {}, {}
		local craftTasksByKey, craftTaskOrder = {}, {}
		local craftStack = {}
		local childReagentsByParent = {}
		local deductedMats = {}
		if preserveProgress and type(rows) == "table" and type(rows._deductedReagentsTotal) == "table" then
			for rk, rq in pairs(rows._deductedReagentsTotal) do
				local nq = safeNumber(rq) or 0
				if nq > 0 then deductedMats[rk] = (deductedMats[rk] or 0) + nq end
			end
		end
		local discoverySeq = 0

		local function resolveRowRecipe(row, isMain)
			local spID = safeNumber(row.spellID)
			local outID = safeNumber(row.itemID)
			local rProf = (type(row.craftProf) == "string" and row.craftProf ~= "" and row.craftProf)
				or (type(row.prof) == "string" and row.prof ~= "" and row.prof)
				or nil
			local rec = nil
			if ns.ResolveCraftingOrderRecipe and ((spID and spID > 0) or (outID and outID > 0)) then
				local ok, resolved = pcall(ns.ResolveCraftingOrderRecipe, {
					spellID = spID,
					outputItemID = outID,
					prof = rProf,
				}, profMap, false)
				if ok and tableValue(resolved) then rec = resolved end
			end
			if not rec and outID and outID > 0 and type(ns.RECIPES_BY_OUTPUT) == "table" then
				local list = ns.RECIPES_BY_OUTPUT[outID]
				if type(list) == "table" and list[1] then
					rec = list[1]
					if rProf then
						for _, cand in ipairs(list) do
							if cand and cand.prof == rProf then rec = cand; break end
						end
					end
				end
			end
			if not rec then
				local isCraftKind = (row.sourceKind == "craft_order" or row.sourceKind == "writ_craft"
					or row.sourceKind == "spread" or row.sourceKind == "leveling" or row.asCraft == true)
				if (not isMain and row.makeMyself == true)
					or (isMain and (isCraftKind or (spID and spID > 0) or type(row.reagents) == "table")) then
					rec = {
						spellID = spID,
						outputItemID = outID,
						name = row.name,
						recipeName = row.recipeName or row.name,
						prof = rProf or "crafting",
						numMade = safeNumber(row.numMade or row.outputsPerCraft) or 1,
						reagents = type(row.reagents) == "table" and row.reagents or {},
					}
				end
			end
			return rec
		end

		local function addDepEdge(subTask, parentTask)
			if not (subTask and parentTask and subTask.taskKey ~= parentTask.taskKey) then return end
			local existsDep = false
			for _, k in ipairs(parentTask.dependsOn) do
				if k == subTask.taskKey then existsDep = true; break end
			end
			if not existsDep then
				parentTask.dependsOn[#parentTask.dependsOn + 1] = subTask.taskKey
			end
			local existsFeed = false
			for _, k in ipairs(subTask.feedsTasks) do
				if k == parentTask.taskKey then existsFeed = true; break end
			end
			if not existsFeed then
				subTask.feedsTasks[#subTask.feedsTasks + 1] = parentTask.taskKey
			end
		end

		local function addOrMergeCraftTask(tier, depth, recipe, row, targetName, targetItemID)
			local isSub = (tier == "sub_craft")
			local spID = safeNumber(recipe and recipe.spellID) or safeNumber(row.spellID)
			local outID = safeNumber(recipe and recipe.outputItemID) or safeNumber(row.itemID)
			local dispName = (type(row.name) == "string" and row.name ~= "" and row.name)
				or (recipe and recipe.name)
				or (outID and itemSearchName(outID))
				or "Recipe"
			local recName = (recipe and type(recipe.recipeName) == "string" and recipe.recipeName ~= "" and recipe.recipeName)
				or (type(row.recipeName) == "string" and row.recipeName ~= "" and row.recipeName)
				or (recipe and recipe.name)
				or dispName
			local rawProf = (recipe and recipe.prof) or row.craftProf or row.prof or "crafting"
			local profKey, profName, profBadge = resolveProfMeta(rawProf)
			local numMade = math.max(1, math.floor((safeNumber(recipe and recipe.numMade) or safeNumber(row.numMade) or 1) + 0.5))
			local dedCrafts = (preserveProgress and not isSub) and math.max(0, math.floor((tonumber(row._completedCraftsDeducted) or 0) + 0.5)) or 0
			local origOutputs = (preserveProgress and not isSub and dedCrafts > 0 and tonumber(row._origOrderQty) and tonumber(row._origOrderQty) > 0)
				and math.floor(tonumber(row._origOrderQty) + 0.5)
				or nil
			local addOutputs = origOutputs or (math.max(1, math.floor((tonumber(row.qty) or 1) + 0.5)) + (dedCrafts * numMade))
			if preserveProgress and type(rows._deductedReagentsTotal) ~= "table" and type(row._deductedReagents) == "table" then
				for rk, rq in pairs(row._deductedReagents) do
					local nq = tonumber(rq) or 0
					if nq > 0 then deductedMats[rk] = (deductedMats[rk] or 0) + nq end
				end
			end
			local idKey = (spID and spID > 0) and ("s:" .. tostring(spID))
				or ((outID and outID > 0) and ("i:" .. tostring(outID)) or ("n:" .. tostring(dispName)))
			local taskKey = (isSub and "sub:" or "main:") .. idKey
			local existing = craftTasksByKey[taskKey]
			if existing then
				existing.neededOutputs = existing.neededOutputs + addOutputs
				existing.neededCrafts = math.max(1, math.ceil(existing.neededOutputs / math.max(1, existing.outputsPerCraft)))
				existing.remainingCrafts = math.max(0, existing.neededCrafts - existing.completedCrafts)
				existing.depth = math.max(existing.depth or 0, depth)
				if #existing.reagents == 0 and recipe then
					existing.reagents = extractRecipeReagents(recipe)
				end
				mergeProvenanceEntry(
					existing.provenance,
					addOutputs,
					isSub and dispName or nil,
					targetName or dispName,
					row.sourceKind or "craft_order",
					row.sourceLabel or "Craft Order",
					isSub and outID or nil,
					targetItemID or (not isSub and outID or nil),
					isSub and profKey or nil
				)
				return existing
			end
			discoverySeq = discoverySeq + 1
			local reagents = extractRecipeReagents(recipe)
			if #reagents == 0 and type(row.reagents) == "table" then
				reagents = extractRecipeReagents({ reagents = row.reagents })
			end
			local neededCrafts = math.max(1, math.ceil(addOutputs / numMade))
			local prov = {}
			mergeProvenanceEntry(
				prov,
				addOutputs,
				isSub and dispName or nil,
				targetName or dispName,
				row.sourceKind or "craft_order",
				row.sourceLabel or "Craft Order",
				isSub and outID or nil,
				targetItemID or (not isSub and outID or nil),
				isSub and profKey or nil
			)
			local castTimeMs = (ns.GetRecipeCastTimeMs and ns.GetRecipeCastTimeMs(spID, recipe)) or 2000
			if not safeNumber(castTimeMs) or castTimeMs < 0 then castTimeMs = 2000 end
			local task = {
				taskKey = taskKey,
				tier = isSub and "sub_craft" or "main_order",
				isSubCraft = isSub,
				depth = depth,
				itemID = (outID and outID > 0) and outID or nil,
				spellID = (spID and spID > 0) and spID or nil,
				name = dispName,
				recipeName = recName,
				profKey = profKey,
				profName = profName,
				profBadge = profBadge,
				castTimeMs = castTimeMs,
				outputsPerCraft = numMade,
				neededOutputs = addOutputs,
				neededCrafts = neededCrafts,
				completedCrafts = 0,
				remainingCrafts = neededCrafts,
				reagents = reagents,
				dependsOn = {},
				feedsTasks = {},
				discoveryOrder = discoverySeq,
				status = "pending",
				provenance = prov,
			}
			craftTasksByKey[taskKey] = task
			craftTaskOrder[#craftTaskOrder + 1] = task
			return task
		end

		local function appendRowProvenance(destList, row, qty, grpMainID, grpSubID, grpSubProf, mainNameFallback)
			if type(row.provenance) == "table" and #row.provenance > 0 then
				for _, p in ipairs(row.provenance) do
					if type(p) == "table" then
						mergeProvenanceEntry(
							destList,
							p.qty or qty,
							p.subCraftName,
							p.targetName or mainNameFallback or title,
							p.sourceKind or row.sourceKind or "shopping",
							p.sourceLabel or row.sourceLabel or "Shopping",
							p.subCraftItemID or grpSubID,
							p.targetItemID or grpMainID,
							p.subCraftProf or grpSubProf
						)
					end
				end
			else
				local subCraftName = (row.isSubRow and row.parentSubName) or row.subCraftName or nil
				local targetName = (type(row.categoryName) == "string" and row.categoryName ~= "" and row.categoryName)
					or (type(row.targetName) == "string" and row.targetName ~= "" and row.targetName)
					or mainNameFallback
					or title
				mergeProvenanceEntry(
					destList,
					qty,
					subCraftName,
					targetName,
					row.sourceKind or "shopping",
					row.sourceLabel or "Shopping",
					grpSubID,
					grpMainID,
					grpSubProf
				)
			end
		end

		-- Pass 1: Row classification & craft tree reconstruction
		local currentMainName, currentMainID = nil, nil
		for _, row in ipairs(rows or {}) do
			if type(row) == "table" then
				if row.isMainRow then
					craftStack = {}
					currentMainName = (type(row.name) == "string" and row.name ~= "") and row.name or nil
					currentMainID = safeNumber(row.itemID)
					local isCraftCandidate = (safeNumber(row.spellID) ~= nil)
						or (row.sourceKind == "craft_order" or row.sourceKind == "writ_craft"
							or row.sourceKind == "spread" or row.sourceKind == "leveling")
						or (row.asCraft == true)
					if isCraftCandidate then
						local rec = resolveRowRecipe(row, true)
						if rec then
							local mainTask = addOrMergeCraftTask("main_order", 0, rec, row, row.name, safeNumber(row.itemID))
							craftStack[0] = mainTask
						end
					end
				else
					local d = safeNumber(row.indent)
					if d and d >= 1 then
						d = math.floor(d)
					else
						d = row.isSubRow and 2 or 1
					end
					for k in pairs(craftStack) do
						if k >= d then craftStack[k] = nil end
					end
					local parentTask = nil
					for k = d - 1, 0, -1 do
						if craftStack[k] then parentTask = craftStack[k]; break end
					end

					local grpMainID = (row.mainGroupKey and mainItemByGroup[row.mainGroupKey]) or safeNumber(row.targetItemID) or currentMainID
					local grpMainName = (row.mainGroupKey and mainNameByGroup[row.mainGroupKey]) or currentMainName
					local grpSubID = (row.isSubRow and row.subGroupKey and subItemByGroup[row.subGroupKey]) or safeNumber(row.subCraftItemID)
					local grpSubProf = (row.isSubRow and row.subGroupKey and subProfByGroup[row.subGroupKey]) or row.subCraftProf

					local rowID = safeNumber(row.itemID)
					if (not rowID or rowID <= 0) and type(row.name) == "string" and lookupID then
						rowID = safeNumber(lookupID(row.name))
					end
					local rowName = (rowID and rowID > 0 and itemSearchName(rowID)) or row.name or (rowID and ("Item #" .. tostring(rowID))) or ""
					local rowQty = safeNumber(row.qty) or 0
					local ownedUsed = safeNumber(row.ownedUsed) or 0

					-- Record direct child reagent hint for synthetic recipes that lack catalog reagents
					if parentTask and rowID and rowID > 0 and (rowQty + ownedUsed) > 0 then
						local pList = childReagentsByParent[parentTask.taskKey]
						if not pList then
							pList = {}
							childReagentsByParent[parentTask.taskKey] = pList
						end
						pList[#pList + 1] = { itemID = rowID, name = rowName, totalQty = rowQty + ownedUsed }
					end

					-- Stage 3 (Owned Allocation): fires even on split rows that also have qty > 0
					if ownedUsed > 0 and rowName ~= "" then
						local oKey = (rowID and rowID > 0) and rowID or rowName:lower()
						local oRec = ownedByKey[oKey]
						if not oRec then
							oRec = {
								itemID = (rowID and rowID > 0) and rowID or nil,
								name = rowName,
								totalNeeded = 0,
								provenance = {},
							}
							ownedByKey[oKey] = oRec
							ownedOrder[#ownedOrder + 1] = oRec
						end
						oRec.totalNeeded = oRec.totalNeeded + math.max(1, math.floor(ownedUsed + 0.5))
						appendRowProvenance(oRec.provenance, row, ownedUsed, grpMainID, grpSubID, grpSubProf, grpMainName)
					end

					if rowQty > 0 then
						if row.makeMyself == true then
							-- Stage 4 (Sub-Craft)
							local rec = resolveRowRecipe(row, false)
							if rec then
								local tName = (type(row.categoryName) == "string" and row.categoryName ~= "" and row.categoryName)
									or grpMainName or title
								local subTask = addOrMergeCraftTask("sub_craft", d, rec, row, tName, grpMainID)
								if parentTask then addDepEdge(subTask, parentTask) end
								craftStack[d] = subTask
							end
						elseif row.isVendor == true then
							-- Stage 2 (Vendor Leaf)
							local vKey = (rowID and rowID > 0) and rowID or rowName:lower()
							if vKey and vKey ~= "" then
								local addQ = math.max(1, math.floor(rowQty + 0.5))
								local rowUnit = safeNumber(row.vendorUnitPrice) or safeNumber(row.ahUnitPrice) or safeNumber(row.unitPrice)
								if (not rowUnit or rowUnit <= 0) and safeNumber(row.lineCost) and row.lineCost > 0 then
									rowUnit = math.floor(row.lineCost / addQ + 0.5)
								end
								if (not rowUnit or rowUnit <= 0) and rowID and rowID > 0 and ns.GetVendorBuyPrice then
									rowUnit = safeNumber(ns.GetVendorBuyPrice(rowID, ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[rowID], true))
								end
								local vRec = vendorByKey[vKey]
								if not vRec then
									vRec = {
										itemID = (rowID and rowID > 0) and rowID or nil,
										name = rowName,
										needed = 0,
										costSum = 0,
										pricedQty = 0,
										provenance = {},
									}
									vendorByKey[vKey] = vRec
									vendorOrder[#vendorOrder + 1] = vRec
								end
								vRec.needed = vRec.needed + addQ
								if rowUnit and rowUnit > 0 then
									vRec.costSum = vRec.costSum + (rowUnit * addQ)
									vRec.pricedQty = vRec.pricedQty + addQ
								end
								appendRowProvenance(vRec.provenance, row, addQ, grpMainID, grpSubID, grpSubProf, grpMainName)
							end
						else
							-- Stage 1 (AH Leaf)
							local aKey = (rowID and rowID > 0) and rowID or rowName:lower()
							if aKey and aKey ~= "" then
								local addQ = math.max(1, math.floor(rowQty + 0.5))
								local rowUnit = safeNumber(row.ahUnitPrice) or safeNumber(row.ahUnit) or safeNumber(row.unitPrice)
								if (not rowUnit or rowUnit <= 0) and safeNumber(row.lineCost) and row.lineCost > 0 then
									rowUnit = math.floor(row.lineCost / addQ + 0.5)
								end
								local existing = ahByKey[aKey]
								if existing then
									existing.quantity = existing.quantity + addQ
									local meta = ahMetaByKey[aKey]
									if meta then
										if rowUnit and rowUnit > 0 then
											meta.costSum = meta.costSum + rowUnit * addQ
											meta.pricedQty = meta.pricedQty + addQ
										end
										local rCap = safeNumber(row.maxBuyUnit)
										if rCap and rCap > 0 then
											meta.maxBuyUnit = (meta.maxBuyUnit and meta.maxBuyUnit > 0) and math.min(meta.maxBuyUnit, rCap) or rCap
										end
										local rBE = safeNumber(row.breakEvenUnit)
										if rBE and rBE > 0 then
											meta.breakEvenUnit = (meta.breakEvenUnit and meta.breakEvenUnit > 0) and math.min(meta.breakEvenUnit, rBE) or rBE
										end
									end
								else
									local term = { searchString = rowName, isExact = true, quantity = addQ, itemID = (rowID and rowID > 0) and rowID or nil }
									ahTerms[#ahTerms + 1] = term
									ahByKey[aKey] = term
									local rCap = safeNumber(row.maxBuyUnit)
									local rBE = safeNumber(row.breakEvenUnit)
									ahMetaByKey[aKey] = {
										costSum = (rowUnit and rowUnit > 0) and (rowUnit * addQ) or 0,
										pricedQty = (rowUnit and rowUnit > 0) and addQ or 0,
										maxBuyUnit = (rCap and rCap > 0) and rCap or nil,
										breakEvenUnit = (rBE and rBE > 0) and rBE or nil,
										provenance = {},
									}
								end
								local meta = ahMetaByKey[aKey]
								if meta then
									appendRowProvenance(meta.provenance, row, addQ, grpMainID, grpSubID, grpSubProf, grpMainName)
								end
							end
						end
					end
				end
			end
		end

		-- Populate Stage 1 (AH)
		local ahItems = orderFlow.stages.ah.items
		for _, t in ipairs(ahTerms) do
			local aKey = t.itemID or (type(t.searchString) == "string" and t.searchString:lower() or t.searchString)
			local meta = aKey and ahMetaByKey[aKey]
			local targetUnit = (meta and meta.pricedQty > 0) and math.floor(meta.costSum / meta.pricedQty + 0.5) or nil
			local entry = buildAHEntryFromTerm({
				searchString = t.searchString,
				isExact = t.isExact,
				quantity = t.quantity,
				itemID = t.itemID,
				unitPrice = targetUnit,
				maxBuyUnit = meta and meta.maxBuyUnit or nil,
				breakEvenUnit = meta and meta.breakEvenUnit or nil,
				provenance = meta and meta.provenance or {},
			}, title)
			if entry then
				ahItems[#ahItems + 1] = entry
			end
		end

		-- Populate Stage 2 (Vendor)
		local vItems = orderFlow.stages.vendor.items
		local vBase = orderFlow.stages.vendor.baselineBagQty
		for _, vRec in ipairs(vendorOrder) do
			local unitP = (vRec.pricedQty > 0) and math.floor(vRec.costSum / vRec.pricedQty + 0.5) or 0
			local hint, npcID = OrderFlow.LookupVendorHint(vRec.itemID)
			vItems[#vItems + 1] = {
				itemID = vRec.itemID,
				name = vRec.name,
				needed = vRec.needed,
				bought = 0,
				remaining = vRec.needed,
				unitPrice = unitP,
				liveUnit = nil,
				totalPrice = unitP * vRec.needed,
				inStockHere = false,
				merchantSlot = nil,
				maxStack = nil,
				stackCount = 1,
				numAvailable = -1,
				hasExtendedCost = false,
				vendorHint = hint,
				vendorNpcID = npcID,
				status = "pending",
				provenance = vRec.provenance,
			}
			if vRec.itemID and vRec.itemID > 0 then
				vBase[vRec.itemID] = getLiveBagCount(vRec.itemID)
			end
		end

		-- Pass 2: Owned Bucket Splitting (Stage 2 Collect priority: Inventory/bags -> mail -> bank -> alt)
		local cItems = orderFlow.stages.collect.items
		local cBase = orderFlow.stages.collect.baselineBagQty
		local newOwnedUsedByKey = {}
		local collectSeq = 0
		local ownOpts = (type(orderFlow.includeAlts) == "boolean") and { includeAlts = orderFlow.includeAlts } or nil
		for _, oRec in ipairs(ownedOrder) do
			local oKey = oRec.itemID or (type(oRec.name) == "string" and oRec.name:lower())
			if oKey then newOwnedUsedByKey[oKey] = (newOwnedUsedByKey[oKey] or 0) + oRec.totalNeeded end
			local ok, owned = pcall(ownershipFn, oRec.itemID, oRec.name, ownOpts)
			owned = (ok and type(owned) == "table") and owned or { bags = getLiveBagCount(oRec.itemID), bank = 0, mail = 0, alts = {} }
			local bagsHave = math.max(0, math.floor((tonumber(owned.bags) or 0) + 0.5))
			local bankHave = math.max(0, math.floor((tonumber(owned.bank) or 0) + 0.5))
			local mailHave = math.max(0, math.floor((tonumber(owned.mail) or 0) + 0.5))
			if oRec.itemID and oRec.itemID > 0 then
				cBase[oRec.itemID] = bagsHave
			end
			local rem = oRec.totalNeeded
			local idStr = tostring(oRec.itemID or oRec.name)

			local useBags = math.min(rem, bagsHave)
			if useBags > 0 then
				collectSeq = collectSeq + 1
				cItems[#cItems + 1] = {
					_order = collectSeq,
					key = idStr .. ":bags",
					itemID = oRec.itemID,
					name = oRec.name,
					source = "bags",
					needed = useBags,
					collected = useBags,
					remaining = 0,
					altOwners = {},
					altLabel = nil,
					availableHere = useBags,
					status = "done",
					provenance = cloneProvenanceList(oRec.provenance, useBags, oRec.totalNeeded),
				}
				rem = rem - useBags
			end

			local useMail = math.min(rem, mailHave)
			if useMail > 0 then
				collectSeq = collectSeq + 1
				cItems[#cItems + 1] = {
					_order = collectSeq,
					key = idStr .. ":mail",
					itemID = oRec.itemID,
					name = oRec.name,
					source = "mail",
					needed = useMail,
					collected = 0,
					remaining = useMail,
					altOwners = {},
					altLabel = nil,
					availableHere = 0,
					status = "pending",
					provenance = cloneProvenanceList(oRec.provenance, useMail, oRec.totalNeeded),
				}
				rem = rem - useMail
			end

			local useBank = math.min(rem, bankHave)
			if useBank > 0 then
				collectSeq = collectSeq + 1
				cItems[#cItems + 1] = {
					_order = collectSeq,
					key = idStr .. ":bank",
					itemID = oRec.itemID,
					name = oRec.name,
					source = "bank",
					needed = useBank,
					collected = 0,
					remaining = useBank,
					altOwners = {},
					altLabel = nil,
					availableHere = 0,
					status = "pending",
					provenance = cloneProvenanceList(oRec.provenance, useBank, oRec.totalNeeded),
				}
				rem = rem - useBank
			end

			local altStockSum = 0
			if orderFlow.includeAlts ~= false and rem > 0 and type(owned.alts) == "table" and #owned.alts > 0 then
				local matchedAlts = {}
				for _, a in ipairs(owned.alts) do
					local aq = type(a) == "table" and math.floor((tonumber(a.qty) or 0) + 0.5) or 0
					if aq > 0 then
						matchedAlts[#matchedAlts + 1] = {
							name = tostring(a.name or "Alt"),
							location = tostring(a.location or "Bags"),
							qty = aq,
						}
						altStockSum = altStockSum + aq
					end
				end
				if #matchedAlts > 0 and altStockSum > 0 then
					local altTake = math.min(rem, altStockSum)
					local altParts = {}
					for _, a in ipairs(matchedAlts) do
						altParts[#altParts + 1] = string.format("%s (%s %dx)", a.name, a.location, a.qty)
					end
					collectSeq = collectSeq + 1
					cItems[#cItems + 1] = {
						_order = collectSeq,
						key = idStr .. ":alt",
						itemID = oRec.itemID,
						name = oRec.name,
						source = "alt",
						needed = altTake,
						collected = 0,
						remaining = altTake,
						altOwners = matchedAlts,
						altLabel = "On Alt: " .. table.concat(altParts, ", "),
						availableHere = 0,
						status = "alt_info",
						provenance = cloneProvenanceList(oRec.provenance, altTake, oRec.totalNeeded),
					}
					rem = rem - altTake
				end
			end

			if rem > 0 then
				if (bagsHave + mailHave + bankHave + altStockSum) > 0 then
					if oKey and newOwnedUsedByKey[oKey] then
						newOwnedUsedByKey[oKey] = math.max(0, newOwnedUsedByKey[oKey] - rem)
					end
					local oNameLow = (type(oRec.name) == "string" and oRec.name ~= "") and oRec.name:lower() or nil
					local defProv = cloneProvenanceList(oRec.provenance, rem, oRec.totalNeeded)
					local isVendorDeficit = (oRec.itemID and ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[oRec.itemID] ~= nil) and true or false
					if isVendorDeficit then
						local existingV = nil
						for _, vIt in ipairs(vItems) do
							if (oRec.itemID and vIt.itemID == oRec.itemID)
								or (oNameLow and type(vIt.name) == "string" and vIt.name:lower() == oNameLow) then
								existingV = vIt
								break
							end
						end
						if existingV then
							existingV.needed = (existingV.needed or 0) + rem
							existingV.remaining = math.max(0, existingV.needed - (existingV.bought or 0))
							existingV.totalPrice = (existingV.unitPrice or 0) * existingV.remaining
							existingV.provenance = existingV.provenance or {}
							for _, p in ipairs(defProv) do
								mergeProvenanceEntry(existingV.provenance, p.qty, p.subCraftName, p.targetName, p.sourceKind, p.sourceLabel, p.subCraftItemID, p.targetItemID, p.subCraftProf)
							end
						else
							local vStatic = ns.VENDOR_REAGENTS[oRec.itemID]
							local vUnit = (ns.GetVendorBuyPrice and safeNumber(ns.GetVendorBuyPrice(oRec.itemID, vStatic, true)))
								or safeNumber(vStatic) or 0
							local hint, npcID = OrderFlow.LookupVendorHint(oRec.itemID)
							vItems[#vItems + 1] = {
								itemID = oRec.itemID,
								name = oRec.name,
								needed = rem,
								bought = 0,
								remaining = rem,
								unitPrice = vUnit,
								liveUnit = nil,
								totalPrice = vUnit * rem,
								inStockHere = false,
								merchantSlot = nil,
								maxStack = nil,
								stackCount = 1,
								numAvailable = -1,
								hasExtendedCost = false,
								vendorHint = hint,
								vendorNpcID = npcID,
								status = "pending",
								provenance = defProv,
							}
							if oRec.itemID and oRec.itemID > 0 and vBase[oRec.itemID] == nil then
								vBase[oRec.itemID] = getLiveBagCount(oRec.itemID)
							end
						end
					else
						local existingAH = nil
						for _, ahIt in ipairs(ahItems) do
							if (oRec.itemID and ahIt.itemID == oRec.itemID)
								or (oNameLow and type(ahIt.name) == "string" and ahIt.name:lower() == oNameLow) then
								existingAH = ahIt
								break
							end
						end
						if existingAH then
							existingAH.needed = (existingAH.needed or 0) + rem
							existingAH.remaining = math.max(0, existingAH.needed - (existingAH.bought or 0))
							existingAH.totalPrice = (existingAH.unitPrice or 0) * existingAH.remaining
							existingAH.provenance = existingAH.provenance or {}
							for _, p in ipairs(defProv) do
								mergeProvenanceEntry(existingAH.provenance, p.qty, p.subCraftName, p.targetName, p.sourceKind, p.sourceLabel, p.subCraftItemID, p.targetItemID, p.subCraftProf)
							end
						else
							local deficitEntry = buildAHEntryFromTerm({
								searchString = oRec.name,
								isExact = true,
								quantity = rem,
								itemID = oRec.itemID,
								provenance = defProv,
							}, title)
							if deficitEntry then
								ahItems[#ahItems + 1] = deficitEntry
							end
						end
					end
				else
					collectSeq = collectSeq + 1
					cItems[#cItems + 1] = {
						_order = collectSeq,
						key = idStr .. ":bags",
						itemID = oRec.itemID,
						name = oRec.name,
						source = "bags",
						needed = rem,
						collected = rem,
						remaining = 0,
						altOwners = {},
						altLabel = nil,
						availableHere = rem,
						status = "done",
						provenance = cloneProvenanceList(oRec.provenance, rem, oRec.totalNeeded),
					}
				end
			end
		end
		sortCollectItems()
		selectNextPendingCollectInternal(1, nil)

		-- Pass 3: Bottom-Up Topological Sort (Kahn's Algorithm for Stage 4)
		for _, task in ipairs(craftTaskOrder) do
			if #task.reagents == 0 and childReagentsByParent[task.taskKey] then
				local seenRg = {}
				local crafts = math.max(1, task.neededCrafts)
				for _, cr in ipairs(childReagentsByParent[task.taskKey]) do
					if not seenRg[cr.itemID] then
						seenRg[cr.itemID] = true
						task.reagents[#task.reagents + 1] = {
							itemID = cr.itemID,
							name = cr.name,
							qtyPerCraft = math.max(1, math.floor((cr.totalQty / crafts) + 0.5)),
						}
					end
				end
			end
		end

		local inDegree = {}
		local dependents = {}
		for _, task in ipairs(craftTaskOrder) do
			inDegree[task.taskKey] = 0
			dependents[task.taskKey] = {}
		end
		for _, task in ipairs(craftTaskOrder) do
			local seenDep = {}
			for _, depKey in ipairs(task.dependsOn or {}) do
				if depKey ~= task.taskKey and craftTasksByKey[depKey] and not seenDep[depKey] then
					seenDep[depKey] = true
					inDegree[task.taskKey] = inDegree[task.taskKey] + 1
					dependents[depKey][#dependents[depKey] + 1] = task.taskKey
				end
			end
		end

		local function compareReadyTasks(a, b)
			if (a.depth or 0) ~= (b.depth or 0) then
				return (a.depth or 0) > (b.depth or 0)
			end
			if (a.isSubCraft == true) ~= (b.isSubCraft == true) then
				return a.isSubCraft == true
			end
			if (a.profKey or "") ~= (b.profKey or "") then
				return (a.profKey or "") < (b.profKey or "")
			end
			return (a.discoveryOrder or 0) < (b.discoveryOrder or 0)
		end

		local ready = {}
		for _, task in ipairs(craftTaskOrder) do
			if inDegree[task.taskKey] == 0 then
				ready[#ready + 1] = task
			end
		end
		local sortedTasks = {}
		local emitted = {}
		while #ready > 0 do
			table.sort(ready, compareReadyTasks)
			local cur = table.remove(ready, 1)
			sortedTasks[#sortedTasks + 1] = cur
			emitted[cur.taskKey] = true
			for _, parentKey in ipairs(dependents[cur.taskKey] or {}) do
				inDegree[parentKey] = inDegree[parentKey] - 1
				if inDegree[parentKey] == 0 and not emitted[parentKey] then
					ready[#ready + 1] = craftTasksByKey[parentKey]
				end
			end
		end
		if #sortedTasks < #craftTaskOrder then
			local cyclic = {}
			for _, task in ipairs(craftTaskOrder) do
				if not emitted[task.taskKey] then
					cyclic[#cyclic + 1] = task
				end
			end
			table.sort(cyclic, function(a, b)
				if (a.depth or 0) ~= (b.depth or 0) then return (a.depth or 0) > (b.depth or 0) end
				if (a.isSubCraft == true) ~= (b.isSubCraft == true) then return a.isSubCraft == true end
				return (a.discoveryOrder or 0) < (b.discoveryOrder or 0)
			end)
			for _, task in ipairs(cyclic) do
				sortedTasks[#sortedTasks + 1] = task
			end
		end
		orderFlow.stages.craft.tasks = sortedTasks
		orderFlow.stages.craft.activeIndex = 1

		-- Pass 4: Populate Stage 5 (Sell) from Main Order craft outputs (default: AH Sell)
		local sellItems, sellByKey = {}, {}
		local function getDefaultSellPricing(itemID)
			local vendorSell = 0
			if ns.GetVendorSellPrice and itemID and itemID > 0 then
				local okV, v = pcall(ns.GetVendorSellPrice, itemID)
				if okV and safeNumber(v) and v > 0 then vendorSell = math.floor(v) end
			end
			local costBasis = 0
			if type(ns.GetItemCostBasis) == "function" and itemID and itemID > 0 then
				local okC, c = pcall(ns.GetItemCostBasis, itemID)
				if okC and safeNumber(c) and c > 0 then costBasis = math.floor(c) end
			elseif ns.GetItemCraftOption and itemID and itemID > 0 then
				local okC, opt = pcall(ns.GetItemCraftOption, itemID)
				if okC and tableValue(opt) and safeNumber(opt.unitCraftCost) and opt.unitCraftCost > 0 then
					costBasis = math.floor(opt.unitCraftCost + 0.5)
				end
			end
			local marketRef = 0
			if ns.GetItemMarketPrice and itemID and itemID > 0 then
				local okM, mp = pcall(ns.GetItemMarketPrice, itemID)
				if okM and safeNumber(mp) and mp > 0 then marketRef = math.floor(mp + 0.5) end
			end
			return vendorSell, costBasis, marketRef
		end

		for _, task in ipairs(sortedTasks) do
			if not task.isSubCraft and task.itemID and task.itemID > 0 then
				local sKey = task.itemID
				local craftsN = math.max(1, math.floor((tonumber(task.neededCrafts) or 1) + 0.5))
				local perCraft = math.max(1, math.floor((tonumber(task.outputsPerCraft) or 1) + 0.5))
				local addQty = math.max(1, craftsN * perCraft, math.floor((tonumber(task.neededOutputs) or 1) + 0.5))
				local existing = sellByKey[sKey]
				if existing then
					existing.totalQty = existing.totalQty + addQty
					existing.needed = existing.totalQty
					existing.remaining = math.max(0, existing.totalQty - (existing.soldQty or 0))
				else
					local vendorSell, costBasis, marketRef = getDefaultSellPricing(task.itemID)
					local ciInfo = (_G.C_Item and _G.C_Item.GetItemInfo) or _G.GetItemInfo
					local qMeta, iLvlMeta, classMeta, linkMeta, isReagMeta = 1, 0, nil, nil, false
					if type(ciInfo) == "function" then
						local okI, _, lnk, q, ilvl, _, _, _, _, _, _, sp, cid, _, _, _, _, isReag = pcall(ciInfo, task.itemID)
						if okI then
							if readable(lnk) and type(lnk) == "string" then linkMeta = lnk end
							if safeNumber(q) then qMeta = math.floor(q) end
							if safeNumber(ilvl) then iLvlMeta = math.floor(ilvl) end
							if safeNumber(cid) then classMeta = math.floor(cid) end
							if vendorSell <= 0 and safeNumber(sp) and sp > 0 then vendorSell = math.floor(sp) end
							if readable(isReag) then isReagMeta = (isReag == true) end
						end
					end
					local entry = {
						itemID = task.itemID,
						itemLink = linkMeta,
						name = task.name or itemSearchName(task.itemID) or ("Item #" .. tostring(task.itemID)),
						quality = qMeta,
						itemLevel = iLvlMeta,
						classID = classMeta,
						isCraftingReagent = isReagMeta,
						isFromBag = false,
						totalQty = addQty,
						needed = addQty,
						soldQty = 0,
						remaining = addQty,
						postQty = nil,
						inBags = 0,
						channel = "ah",
						liveUnit = nil,
						liveIsOwn = false,
						liveCheckedAt = 0,
						existingValue = nil,
						priceThreshold = nil,
						currentListings = nil,
						listingsScanned = false,
						marketRef = marketRef,
						vendorSell = vendorSell,
						costBasis = costBasis,
						customPrice = nil,
						bidPrice = 0,
						status = "pending",
						provenance = cloneProvenanceList(task.provenance, addQty, addQty),
					}
					sellByKey[sKey] = entry
					sellItems[#sellItems + 1] = entry
				end
			end
		end
		orderFlow.stages.sell.items = sellItems
		orderFlow.stages.sell.activeIndex = 1
		applySellableBagCounts(sellItems)

		if prevSnap then
			local keptAHSpent, keptVenSpent = false, false
			local dbCfg = _G.MerchantMasterDB
			local deductOwnedOn
			if opts.deductOwned ~= nil then
				deductOwnedOn = (opts.deductOwned == true)
			elseif app and type(app.getShoppingOwnedMode) == "function" then
				deductOwnedOn = (app.getShoppingOwnedMode(dbCfg) ~= "none") or (type(dbCfg) == "table" and dbCfg.deductOwnedMats == true)
			else
				deductOwnedOn = (type(dbCfg) == "table") and ((dbCfg.craftOrderDeductOwned == true) or (dbCfg.deductOwnedMats == true))
			end
			for _, it in ipairs(ahItems) do
				local k = it.itemID or (type(it.name) == "string" and it.name:lower())
				local old = k and prevSnap.ah[k]
				if old then
					local mailCollected = deductOwnedOn and ((prevSnap.mailCollectedByKey and prevSnap.mailCollectedByKey[k]) or 0) or 0
					local ownedGrowth = math.max(0, (newOwnedUsedByKey[k] or 0) - ((prevSnap.ownedUsedByKey and prevSnap.ownedUsedByKey[k]) or 0))
					local accounted = math.max(mailCollected, ownedGrowth) + (deductedMats[k] or 0)
					local netBought = math.max(0, (tonumber(old.bought) or 0) - accounted)
					local b = math.max(0, math.min(it.needed or 1, math.floor(netBought + 0.5)))
					if b > 0 then
						it.bought = b
						it.remaining = math.max(0, (it.needed or 1) - b)
						it.totalPrice = (it.unitPrice or 0) * it.remaining
						keptAHSpent = true
					end
					if it.remaining <= 0 then
						it.status = "done"
					elseif old.skipped then
						it.status = "skipped"
					end
				end
			end
			if keptAHSpent and prevSnap.ahSpent > 0 then
				orderFlow.stages.ah.spentCopper = prevSnap.ahSpent
			end
			for _, it in ipairs(cItems) do
				if it.source ~= "bags" and it.source ~= "alt" then
					local base = it.itemID or (type(it.name) == "string" and it.name:lower())
					local old = base and prevSnap.collect[tostring(it.source or "") .. ":" .. tostring(base)]
					if old and old.skipped then
						it.status = "skipped"
					end
				end
			end
			if not prevSnap.pipelineComplete and type(prevSnap.ahMail) == "table" then
				local maxOrd = 0
				local planTotalNeedByKey = {}
				local collectAllocatedByKey = {}
				for k, q in pairs(newOwnedUsedByKey or {}) do
					planTotalNeedByKey[k] = (planTotalNeedByKey[k] or 0) + math.max(0, tonumber(q) or 0)
				end
				for _, it in ipairs(ahItems or {}) do
					local k = it.itemID or (type(it.name) == "string" and it.name:lower())
					if k then
						planTotalNeedByKey[k] = (planTotalNeedByKey[k] or 0) + math.max(0, tonumber(it.needed) or 0)
					end
				end
				for _, it in ipairs(vItems or {}) do
					local k = it.itemID or (type(it.name) == "string" and it.name:lower())
					if k then
						planTotalNeedByKey[k] = (planTotalNeedByKey[k] or 0) + math.max(0, tonumber(it.needed) or 0)
					end
				end
				for _, it in ipairs(cItems) do
					if (it._order or 0) > maxOrd then maxOrd = it._order end
					local k = it.itemID or (type(it.name) == "string" and it.name:lower())
					if k then
						collectAllocatedByKey[k] = (collectAllocatedByKey[k] or 0) + math.max(0, tonumber(it.needed) or 0)
					end
				end
				for k, oldMail in pairs(prevSnap.ahMail) do
					local ownedGrowth = math.max(0, (newOwnedUsedByKey[k] or 0) - ((prevSnap.ownedUsedByKey and prevSnap.ownedUsedByKey[k]) or 0))
					local maxKeep = math.max(0, (planTotalNeedByKey[k] or 0) - (collectAllocatedByKey[k] or 0))
					local keepRem = math.min(maxKeep, math.max(0, (tonumber(oldMail.remaining) or 0) - ownedGrowth))
					if keepRem > 0 then
						collectAllocatedByKey[k] = (collectAllocatedByKey[k] or 0) + keepRem
						local keepSettled = math.min(keepRem, math.max(0, tonumber(oldMail.ahTransitSettled) or 0))
						local mergedAH = nil
						local oldMailNameLow = (type(oldMail.name) == "string" and oldMail.name ~= "") and oldMail.name:lower() or nil
						for _, it in ipairs(cItems) do
							if it.source == "mail" and it.mailFromAlt ~= true
								and ((oldMail.itemID and it.itemID == oldMail.itemID)
									or (oldMailNameLow and type(it.name) == "string" and it.name:lower() == oldMailNameLow)) then
								mergedAH = it
								break
							end
						end
						if mergedAH then
							mergedAH.purchasedFromAH = true
							mergedAH._ahAddedQty = (tonumber(mergedAH._ahAddedQty) or 0) + keepRem
							if keepSettled > 0 then
								mergedAH._ahTransitSettled = math.min((mergedAH.remaining or 0) + keepRem, (tonumber(mergedAH._ahTransitSettled) or 0) + keepSettled)
							end
							mergedAH.needed = (mergedAH.needed or 0) + keepRem
							mergedAH.remaining = (mergedAH.remaining or 0) + keepRem
							if mergedAH.status == "done" then mergedAH.status = "pending" end
						else
							maxOrd = maxOrd + 1
							local idStr = tostring(oldMail.itemID or oldMail.name or "item")
							cItems[#cItems + 1] = {
								_order = maxOrd,
								key = idStr .. ":mail",
								itemID = oldMail.itemID,
								name = oldMail.name or ("Item #" .. idStr),
								itemLink = oldMail.itemLink,
								source = "mail",
								needed = keepRem,
								collected = 0,
								remaining = keepRem,
								altOwners = {},
								altLabel = nil,
								availableHere = 0,
								status = "pending",
								purchasedFromAH = true,
								_createdByAH = true,
								_ahAddedQty = keepRem,
								_ahTransitSettled = (keepSettled > 0) and keepSettled or nil,
								provenance = cloneProvenanceList(oldMail.provenance),
							}
						end
					end
				end
			end
			for _, it in ipairs(vItems) do
				local k = it.itemID or (type(it.name) == "string" and it.name:lower())
				local old = k and prevSnap.vendor[k]
				if old then
					local ownedGrowth = math.max(0, (newOwnedUsedByKey[k] or 0) - ((prevSnap.ownedUsedByKey and prevSnap.ownedUsedByKey[k]) or 0))
					local accounted = ownedGrowth + (deductedMats[k] or 0)
					local netBought = math.max(0, (tonumber(old.bought) or 0) - accounted)
					local b = math.max(0, math.min(it.needed or 1, math.floor(netBought + 0.5)))
					if b > 0 then
						it.bought = b
						it.remaining = math.max(0, (it.needed or 1) - b)
						it.totalPrice = (it.unitPrice or 0) * it.remaining
						keptVenSpent = true
					end
					if it.remaining <= 0 then
						it.status = "done"
					elseif old.skipped then
						it.status = "skipped"
					end
				end
			end
			if keptVenSpent and prevSnap.venSpent > 0 then
				orderFlow.stages.vendor.spentCopper = prevSnap.venSpent
			end
			for _, t in ipairs(sortedTasks) do
				local old = (t.taskKey and prevSnap.craft[t.taskKey])
					or ((t.profKey and t.spellID) and prevSnap.craftBySpell[tostring(t.profKey) .. ":" .. tostring(t.spellID)])
				if old then
					if old.measuredCastMs and old.measuredCastMs > 0 then
						t.measuredCastMs = old.measuredCastMs
					end
					local oldCC = math.max(0, math.floor(old.completedCrafts + 0.5))
					if t.isSubCraft and oldCC > 0 then
						local outPer = math.max(1, tonumber(t.outputsPerCraft) or 1)
						local tk = t.itemID or (type(t.name) == "string" and t.name:lower())
						local subOwnedGrowth = tk and math.max(0, (newOwnedUsedByKey[tk] or 0) - ((prevSnap.ownedUsedByKey and prevSnap.ownedUsedByKey[tk]) or 0)) or 0
						local subConsumed = tk and (deductedMats[tk] or 0) or 0
						local subAlreadyReduced = math.min(oldCC * outPer, subConsumed + (deductOwnedOn and subOwnedGrowth or 0))
						if subAlreadyReduced > 0 then
							t.neededOutputs = (t.neededOutputs or 0) + subAlreadyReduced
							t.neededCrafts = math.max(1, math.ceil(t.neededOutputs / outPer))
							t.remainingCrafts = math.max(0, t.neededCrafts - (t.completedCrafts or 0))
						end
					end
					local cc = math.max(0, math.min(t.neededCrafts or 1, oldCC))
					if cc > 0 then
						t.completedCrafts = cc
						t.remainingCrafts = math.max(0, (t.neededCrafts or 1) - cc)
					end
					if (t.remainingCrafts or 0) <= 0 then
						t.status = "done"
					elseif old.skipped then
						t.status = "skipped"
					end
				end
			end
			if prevSnap.sellMeta then
				local sl = orderFlow.stages.sell
				sl.duration = (prevSnap.sellMeta.duration == 1 or prevSnap.sellMeta.duration == 2 or prevSnap.sellMeta.duration == 3) and prevSnap.sellMeta.duration or 2
				sl.equipDuration = (prevSnap.sellMeta.equipDuration == 1 or prevSnap.sellMeta.equipDuration == 2 or prevSnap.sellMeta.equipDuration == 3) and prevSnap.sellMeta.equipDuration or 2
				sl.undercutMode = (prevSnap.sellMeta.undercutMode == "match" or prevSnap.sellMeta.undercutMode == "1c" or prevSnap.sellMeta.undercutMode == "1s" or prevSnap.sellMeta.undercutMode == "pct") and prevSnap.sellMeta.undercutMode or "match"
				sl.undercutPct = tonumber(prevSnap.sellMeta.undercutPct) or 1
				sl.totalEarnedCopper = tonumber(prevSnap.sellMeta.totalEarnedCopper) or 0
				sl.totalListedCopper = tonumber(prevSnap.sellMeta.totalListedCopper) or 0
				sl.notice = prevSnap.sellMeta.notice
				sl.noticeKind = prevSnap.sellMeta.noticeKind or "info"
			end
			for _, it in ipairs(sellItems) do
				local k = it.itemID or (type(it.name) == "string" and it.name:lower())
				local old = k and prevSnap.sell and prevSnap.sell[k]
				if old and (not prevSnap.pipelineComplete or old.isFromBag) then
					if old.channel == "vendor" or old.channel == "ah" then it.channel = old.channel end
					if old.customPrice ~= nil then
						it.customPrice = old.customPrice
						if safeNumber(old.selectedListingPrice) and safeNumber(old.selectedListingPrice) > 0 then
							it.selectedListingPrice = OrderFlow.NormalizeSellPrice(old.selectedListingPrice)
							it.selectedListingForceMatch = (old.selectedListingForceMatch == true)
							it.selectedListingIsOwn = (old.selectedListingIsOwn == true)
						end
					end
					if old.bidPrice ~= nil then it.bidPrice = math.max(0, math.floor((tonumber(old.bidPrice) or 0) + 0.5)) end
					if old.postQty ~= nil then it.postQty = math.max(0, math.floor((tonumber(old.postQty) or 0) + 0.5)) end
					if old.customQty and old.totalQty and old.totalQty > 0 then
						it.totalQty = math.max(1, math.floor(old.totalQty + 0.5))
						it.needed = it.totalQty
						it.customQty = true
						it.remaining = math.max(0, it.totalQty - (it.soldQty or 0))
					end
					local sq = math.max(0, math.min(it.totalQty or 1, math.floor((tonumber(old.soldQty) or 0) + 0.5)))
					if sq > 0 then
						it.soldQty = sq
						it.remaining = math.max(0, (it.totalQty or 1) - sq)
					end
					if (it.remaining or 0) <= 0 then
						it.status = "done"
					elseif old.skipped then
						it.status = "skipped"
					end
				end
			end
			sortCollectItems()
			selectNextPendingAH(1)
			selectNextPendingCollectInternal(1, nil)
			selectNextPendingVendorInternal(1, orderFlow.env.atVendor)
			selectNextPendingCraftInternal(1, orderFlow.env.openProfKey)
		end

		-- Live scans if any supported WoW frame is already open
		if orderFlow.env.atVendor then OrderFlow.ScanOpenVendor() end
		if orderFlow.env.atBank then OrderFlow.ScanOpenBank() end
		if orderFlow.env.atMail then OrderFlow.ScanOpenMailbox() end

		-- Pick initial stage (1. AH -> 2. Collect -> 3. Vendor -> 4. Craft)
		local ahRem = OrderFlow.GetStageStats("ah").remaining or 0
		local colActRem = OrderFlow.GetStageStats("collect").actionableRemaining or 0
		local venRem = OrderFlow.GetStageStats("vendor").remaining or 0
		local crRem = OrderFlow.GetStageStats("craft").remaining or 0
		if ahRem > 0 then
			orderFlow.activeStage = "ah"
		elseif colActRem > 0 then
			orderFlow.activeStage = "collect"
		elseif venRem > 0 then
			orderFlow.activeStage = "vendor"
		elseif crRem > 0 then
			orderFlow.activeStage = "craft"
		elseif #ahItems > 0 then
			orderFlow.activeStage = "ah"
		elseif #cItems > 0 then
			orderFlow.activeStage = "collect"
		elseif #vItems > 0 then
			orderFlow.activeStage = "vendor"
		elseif #sortedTasks > 0 then
			orderFlow.activeStage = "craft"
		else
			orderFlow.activeStage = "ah"
		end

		notifyOrderFlow()
		return {
			ah = #ahItems,
			collect = #cItems,
			vendor = #vItems,
			craft = #sortedTasks,
			sell = #sellItems,
		}
	end

	-----------------------------------------------------------------------------------------------
	-- 4.2 Cross-Stage Destination Filter
	-----------------------------------------------------------------------------------------------
	function OrderFlow.GetAllDestinations()
		if orderFlow.destCache then
			return orderFlow.destCache
		end
		local out = {}
		local byKey = {}

		local function collectFromStage(stageKey, list)
			for idx, it in ipairs(list or {}) do
				local provList = it.provenance
				local ahAdded = 0
				local ownedMailCap = nil
				if stageKey == "collect" and it.purchasedFromAH == true then
					local rawAdd = tonumber(it._ahAddedQty)
					if rawAdd and rawAdd > 0 then
						ahAdded = math.min(tonumber(it.needed) or 0, rawAdd)
						ownedMailCap = math.max(0, (tonumber(it.needed) or 0) - ahAdded)
					elseif it._createdByAH == true then
						ownedMailCap = 0
					end
				end
				local skipCollectAH = (stageKey == "collect") and (it._createdByAH == true or (ownedMailCap ~= nil and ownedMailCap <= 0))
				if not skipCollectAH and type(provList) == "table" and #provList > 0 then
					local isSkipped = (it.status == "skipped")
					local isDone, uPrice, neededTotal, doneCount
					if stageKey == "craft" then
						local outPer = math.max(1, math.floor((tonumber(it.outputsPerCraft) or 1) + 0.5))
						isDone = (it.status == "done" or isSkipped or (it.remainingCrafts or 0) <= 0)
						uPrice = 0
						neededTotal = (tonumber(it.neededOutputs) and tonumber(it.neededOutputs) > 0)
							and math.floor(tonumber(it.neededOutputs) + 0.5)
							or ((it.neededCrafts or 1) * outPer)
						doneCount = math.min(neededTotal, (it.completedCrafts or 0) * outPer)
					elseif stageKey == "collect" then
						uPrice = 0
						neededTotal = ownedMailCap or (it.needed or 1)
						doneCount = math.min(it.collected or 0, neededTotal)
						isDone = (doneCount >= neededTotal) or (it.status == "done" or isSkipped or (it.remaining or 0) <= 0)
					else
						isDone = (it.status == "done" or isSkipped or (it.remaining or 0) <= 0)
						uPrice = (it.liveUnit and it.liveUnit > 0) and it.liveUnit or (it.targetUnit or it.unitPrice or 0)
						neededTotal = it.needed or 1
						doneCount = math.min(neededTotal, it.bought or 0)
					end
					local seenForItem = {}
					local ownedRemCap = ownedMailCap
					local remDoneCount = math.max(0, doneCount or 0)
					for _, p in ipairs(provList) do
						local tName = p.targetName or orderFlow.title or "Shopping List"
						local sKind = p.sourceKind or "shopping"
						local sLabel = p.sourceLabel or "Shopping"
						local dKey = tName
						local dest = byKey[dKey]
						if not dest then
							dest = {
								key = dKey,
								targetName = tName,
								sourceKind = sKind,
								sourceLabel = sLabel,
								items = {},
								itemIndices = {},
								totalItems = 0,
								boughtItems = 0,
								totalUnits = 0,
								boughtUnits = 0,
								estCopper = 0,
							}
							byKey[dKey] = dest
							out[#out + 1] = dest
						end
						local pQty = math.max(1, math.floor((tonumber(p.qty) or neededTotal or 1) + 0.5))
						if ownedRemCap ~= nil then
							pQty = math.min(pQty, math.max(0, ownedRemCap))
							ownedRemCap = math.max(0, ownedRemCap - pQty)
						end
						if pQty > 0 then
							dest.items[#dest.items + 1] = {
								stage = stageKey,
								index = idx,
								itemID = it.itemID,
								name = it.name,
								qty = pQty,
								subCraftName = p.subCraftName,
								done = isDone,
								priceAlert = it.priceAlert,
								priceDeltaPct = it.priceDeltaPct,
							}
							dest.totalUnits = dest.totalUnits + pQty
							if isDone and not isSkipped then
								dest.boughtUnits = dest.boughtUnits + pQty
							elseif neededTotal > 0 and remDoneCount > 0 then
								local takeDone = math.min(pQty, remDoneCount)
								dest.boughtUnits = dest.boughtUnits + takeDone
								remDoneCount = math.max(0, remDoneCount - takeDone)
							end
							dest.estCopper = dest.estCopper + (uPrice * pQty)
							local itemKey = stageKey .. ":" .. tostring(idx) .. ":" .. dKey
							if not seenForItem[itemKey] then
								seenForItem[itemKey] = true
								if stageKey == "ah" then
									dest.itemIndices[#dest.itemIndices + 1] = idx
								end
								dest.totalItems = dest.totalItems + 1
								if isDone then
									dest.boughtItems = dest.boughtItems + 1
								end
							end
						end
					end
				end
			end
		end

		collectFromStage("ah", orderFlow.stages.ah.items)
		collectFromStage("collect", orderFlow.stages.collect.items)
		collectFromStage("vendor", orderFlow.stages.vendor.items)
		collectFromStage("craft", orderFlow.stages.craft.tasks)
		orderFlow.destCache = out
		return out
	end

	function OrderFlow.GetDestinationFilter()
		return orderFlow.selectedDestKey
	end

	function OrderFlow.GetVisibleStageEntries(stageKey)
		stageKey = stageKey or orderFlow.activeStage or "ah"
		local list = (stageKey == "craft") and (orderFlow.stages.craft.tasks or {})
			or ((orderFlow.stages[stageKey] and orderFlow.stages[stageKey].items) or {})
		local out = {}
		local destKey = orderFlow.selectedDestKey
		for idx, it in ipairs(list) do
			if not destKey or destKey == "" then
				out[#out + 1] = { index = idx, item = it, destQty = it.needed or it.neededCrafts or 1 }
			else
				local dQty = itemDestQty(it, destKey)
				if dQty ~= nil then
					out[#out + 1] = { index = idx, item = it, destQty = dQty }
				end
			end
		end
		return out
	end

	function OrderFlow.SetDestinationFilter(destKeyOrNil)
		if destKeyOrNil == nil or destKeyOrNil == "" or destKeyOrNil == orderFlow.selectedDestKey then
			orderFlow.selectedDestKey = nil
			notifyOrderFlow()
			return nil
		end
		orderFlow.selectedDestKey = destKeyOrNil
		local stKey = orderFlow.activeStage or "ah"
		local stObj = orderFlow.stages[stKey]
		local vis = OrderFlow.GetVisibleStageEntries(stKey)
		if stObj and #vis > 0 then
			local curInVis = false
			for _, v in ipairs(vis) do
				if v.index == stObj.activeIndex then
					curInVis = true
					break
				end
			end
			if not curInVis then
				local picked = nil
				for _, v in ipairs(vis) do
					local it = v.item
					local rem = (stKey == "craft") and (it and it.remainingCrafts or 0) or (it and it.remaining or 0)
					if it and rem > 0 and it.status ~= "done" and it.status ~= "skipped" and it.status ~= "alt_info" then
						picked = v.index
						break
					end
				end
				stObj.activeIndex = picked or vis[1].index
			end
		end
		notifyOrderFlow()
		return orderFlow.selectedDestKey
	end

	-----------------------------------------------------------------------------------------------
	-- Stage 1 (AH) Event Hooks
	-----------------------------------------------------------------------------------------------
	function OrderFlow.OnAuctionHouseShow()
		orderFlow.env.atAH = atAH() and true or false
		orderFlow.stages.ah.waitingForAH = (not orderFlow.env.atAH)
		OrderFlow.FlushDirtyBagsIfHidden()
		local ah = orderFlow.stages.ah
		local sl = orderFlow.stages.sell
		local ahRem = OrderFlow.GetStageStats("ah").remaining or 0
		if sl and sl.items then
			sl._sellBagsDirty = nil
			applySellableBagCounts(sl.items)
		end
		if #ah.items == 0 then
			notifyOrderFlow()
			return false
		end
		if orderFlow.env.atAH and ahRem > 0 then
			orderFlow.activeStage = "ah"
		end
		local idx = selectNextPendingAH(ah.activeIndex or 1)
		if idx and orderFlow.env.atAH then
			return CartBuyer.OpenInAH(idx)
		end
		notifyOrderFlow()
		return false
	end

	function OrderFlow.OnAuctionHouseClosed()
		if orderFlow.stages.ah and orderFlow.stages.ah.directBuy and CartBuyer.CancelDirectBuy then
			CartBuyer.CancelDirectBuy(nil, { silent = true, cancelServer = false })
		end
		orderFlow.env.atAH = false
		orderFlow.active = false
		orderFlow.stages.ah.waitingForAH = true
		orderFlow.stages.ah.pendingExternal = nil
		orderFlow.stages.ah.pendingExternalBid = nil
		orderFlow.stages.ah.externalBidSerial = (orderFlow.stages.ah.externalBidSerial or 0) + 1
		orderFlow.stages.ah.directBuy = nil
		orderFlow.stages.ah.selfBidInFlight = false
		local sl = orderFlow.stages.sell
		if sl then
			sl.postSerial = (sl.postSerial or 0) + 1
			sl.searchSerial = (sl.searchSerial or 0) + 1
			sl.scanRetrySerial = (sl.scanRetrySerial or 0) + 1
			sl.pendingPost = nil
			sl.pendingSearch = nil
			sl.pendingKeyPrime = nil
			sl.pendingRetryScan = nil
			sl.warningConfirm = nil
			sl.throttleBlockedAt = nil
		end
		if ns.AHChannel and ns.AHChannel.Release then
			ns.AHChannel.Release("cart_buyer")
			ns.AHChannel.Release("orderflow_sell")
		end
		for _, it in ipairs(orderFlow.stages.ah.items or {}) do
			if it.status == "active" and (it.remaining or 0) > 0 then
				it.status = "pending"
			end
		end
		notifyOrderFlow()
	end

	-----------------------------------------------------------------------------------------------
	-- 4.3 Stage 2 (Vendor) API
	-----------------------------------------------------------------------------------------------
	function OrderFlow.ScanOpenVendor()
		orderFlow.liveVendorSlots = {}
		orderFlow.liveVendorSlotsByName = {}
		local vItems = orderFlow.stages.vendor.items
		if not orderFlow.env.atVendor or not GetMerchantNumItems then
			for _, it in ipairs(vItems) do
				it.inStockHere = false
				it.merchantSlot = nil
				it.liveUnit = nil
				if it.status == "in_stock" and (it.remaining or 0) > 0 then
					it.status = "pending"
				end
			end
			return 0
		end
		if #vItems == 0 then
			return 0
		end
		local okNum, rawNum = pcall(GetMerchantNumItems)
		local numItems = (okNum and safeNumber(rawNum)) or 0
		local merchantInfoFn = C_MerchantFrame and (C_MerchantFrame.GetItemInfo or C_MerchantFrame.GetMerchantItemInfo)
		for slot = 1, numItems do
			local itemID = nil
			if GetMerchantItemID then
				local okId, mid = pcall(GetMerchantItemID, slot)
				if okId then itemID = safeNumber(mid) end
			end
			local name, price, stackCount, numAvailable, isPurchasable, hasExtendedCost
			if merchantInfoFn then
				local ok, info = pcall(merchantInfoFn, slot)
				if ok and tableValue(info) then
					name = readable(info.name) and info.name or nil
					price = safeNumber(info.price) or safeNumber(info.buyPrice)
					stackCount = safeNumber(info.stackCount) or safeNumber(info.quantity) or safeNumber(info.stackSize)
					numAvailable = safeNumber(info.numAvailable, true)
					if info.isPurchasable ~= nil then
						isPurchasable = (info.isPurchasable ~= false)
					end
					if info.hasExtendedCost ~= nil then
						hasExtendedCost = (info.hasExtendedCost == true)
					end
					if not hasExtendedCost then
						local infoCurrID = safeNumber(info.currencyID)
						local infoCurrCosts = tableValue(info.currencyCosts)
						if (infoCurrID and infoCurrID > 0) or (infoCurrCosts and #infoCurrCosts > 0) then
							hasExtendedCost = true
						end
					end
					if (not itemID or itemID <= 0) and info.itemID then
						itemID = safeNumber(info.itemID)
					end
				end
			end
			if (name == nil or price == nil or stackCount == nil or numAvailable == nil or isPurchasable == nil or hasExtendedCost == nil) and GetMerchantItemInfo then
				local ok, mName, _, mPrice, mQty, mAvail, mPurch, _, mExt = pcall(GetMerchantItemInfo, slot)
				if ok then
					if name == nil and readable(mName) then name = mName end
					if price == nil then price = safeNumber(mPrice) end
					if stackCount == nil then stackCount = safeNumber(mQty) end
					if numAvailable == nil then numAvailable = safeNumber(mAvail, true) end
					if isPurchasable == nil then isPurchasable = (mPurch ~= false) end
					if hasExtendedCost == nil then hasExtendedCost = (mExt == true) end
				end
			end
			if not hasExtendedCost and type(_G.GetMerchantItemCostInfo) == "function" then
				local okC, itemCostCnt, currCostCnt = pcall(_G.GetMerchantItemCostInfo, slot)
				if okC and ((safeNumber(itemCostCnt) or 0) > 0 or (safeNumber(currCostCnt) or 0) > 0) then
					hasExtendedCost = true
				end
			end
			if (not itemID or itemID <= 0) and GetMerchantItemLink then
				local okL, link = pcall(GetMerchantItemLink, slot)
				if okL and readable(link) and type(link) == "string" then
					itemID = tonumber(link:match("item:(%d+)"))
				end
			end
			if (not itemID or itemID <= 0) and readable(name) and type(name) == "string" and name ~= "" and lookupID then
				local okLid, lid = pcall(lookupID, name)
				if okLid then itemID = safeNumber(lid) end
			end
			if (itemID and itemID > 0) or (readable(name) and type(name) == "string" and name ~= "") then
				local maxStack = 20
				if GetMerchantItemMaxStack then
					local okMs, ms = pcall(GetMerchantItemMaxStack, slot)
					if okMs and safeNumber(ms) and ms > 0 then
						maxStack = ms
					end
				end
				stackCount = math.max(1, stackCount or 1)
				local dispName = (readable(name) and type(name) == "string" and name ~= "") and name
					or (itemID and itemSearchName(itemID))
					or ("Item #" .. tostring(itemID or slot))
				local slotEntry = {
					slot = slot,
					itemID = (itemID and itemID > 0) and itemID or nil,
					name = dispName,
					price = price or 0,
					stackCount = stackCount,
					numAvailable = (numAvailable ~= nil) and numAvailable or -1,
					maxStack = math.max(1, maxStack),
					isPurchasable = (isPurchasable ~= false),
					hasExtendedCost = (hasExtendedCost == true),
				}
				if itemID and itemID > 0 and not orderFlow.liveVendorSlots[itemID] then
					orderFlow.liveVendorSlots[itemID] = slotEntry
				end
				if type(dispName) == "string" and dispName ~= "" and not orderFlow.liveVendorSlotsByName[dispName:lower()] then
					orderFlow.liveVendorSlotsByName[dispName:lower()] = slotEntry
				end
			end
		end

		local stockedCount = 0
		for _, it in ipairs(vItems) do
			local slotInfo = (it.itemID and orderFlow.liveVendorSlots[it.itemID])
				or (type(it.name) == "string" and orderFlow.liveVendorSlotsByName[it.name:lower()])
				or nil
			if slotInfo then
				if (not it.itemID or it.itemID <= 0) and slotInfo.itemID then
					it.itemID = slotInfo.itemID
				end
				it.inStockHere = true
				it.merchantSlot = slotInfo.slot
				it.stackCount = slotInfo.stackCount
				it.packPrice = slotInfo.price
				it.maxStack = slotInfo.maxStack
				it.numAvailable = slotInfo.numAvailable
				it.isPurchasable = (slotInfo.isPurchasable ~= false)
				it.hasExtendedCost = slotInfo.hasExtendedCost
				it.liveUnit = (slotInfo.price > 0) and math.floor((slotInfo.price / slotInfo.stackCount) + 0.5) or it.unitPrice
				if (it.remaining or 0) > 0 and it.status ~= "done" and it.status ~= "skipped" then
					it.status = "in_stock"
				end
				stockedCount = stockedCount + 1
			else
				it.inStockHere = false
				it.merchantSlot = nil
				it.packPrice = nil
				it.isPurchasable = nil
				it.liveUnit = nil
				if it.status == "in_stock" and (it.remaining or 0) > 0 then
					it.status = "pending"
				end
			end
		end
		return stockedCount
	end

	function OrderFlow.OnMerchantShow()
		local wasAtVendor = (orderFlow.env.atVendor == true)
		orderFlow.env._merchantEventOpen = true
		orderFlow.env._merchantEventFrame = _G.MerchantFrame
		orderFlow.env._merchantFrameSeenShown = isFrameShownSafe(_G.MerchantFrame)
		orderFlow.env._merchantAwaitFrameHide = false
		orderFlow.env.atVendor = true
		OrderFlow.FlushDirtyBagsIfHidden()
		local sl = orderFlow.stages and orderFlow.stages.sell
		if sl and sl._sellBagsDirty then
			sl._sellBagsDirty = nil
			applySellableBagCounts(sl.items)
		end
		local vn = readLiveVendorName()
		if vn then
			orderFlow.env.vendorName = vn
		elseif not wasAtVendor then
			orderFlow.env.vendorName = nil
		end
		local vStShow = orderFlow.stages.vendor
		local vBase = vStShow.baselineBagQty
		for _, it in ipairs(vStShow.items or {}) do
			if it.itemID and (vStShow.pendingBuy == nil or vBase[it.itemID] == nil) then
				vBase[it.itemID] = getLiveBagCount(it.itemID)
			end
		end
		local stocked = OrderFlow.ScanOpenVendor()
		local vStats = OrderFlow.GetStageStats("vendor")
		local ahStats = OrderFlow.GetStageStats("ah")
		local cStats = OrderFlow.GetStageStats("collect")
		if stocked > 0 then
			local vSt = orderFlow.stages.vendor
			local curV = vSt.items and vSt.items[vSt.activeIndex]
			if not wasAtVendor or not curV or not curV.inStockHere or (curV.remaining or 0) <= 0 or curV.status == "done" or curV.status == "skipped" then
				selectNextPendingVendorInternal(1, true)
			end
		end
		if not orderFlow.env._vendorAutoSwitched and vStats.remaining > 0 and (stocked > 0 or ((ahStats.empty or ahStats.complete) and (cStats.empty or cStats.complete))) then
			orderFlow.env._vendorAutoSwitched = true
			orderFlow.activeStage = "vendor"
		end
		notifyOrderFlow()
	end

	function OrderFlow.OnMerchantUpdate()
		if not orderFlow.env.atVendor then
			if isLiveMerchantOpen() then
				OrderFlow.OnMerchantShow()
			end
			return
		end
		local vn = readLiveVendorName()
		if vn then orderFlow.env.vendorName = vn end
		local stocked = OrderFlow.ScanOpenVendor()
		local vStats = OrderFlow.GetStageStats("vendor")
		if stocked > 0 and not orderFlow.env._vendorAutoSwitched and vStats.remaining > 0 then
			orderFlow.env._vendorAutoSwitched = true
			orderFlow.activeStage = "vendor"
			selectNextPendingVendorInternal(1, true)
		end
		notifyOrderFlow()
	end

	function OrderFlow.OnMerchantClosed()
		orderFlow.env._merchantEventOpen = false
		orderFlow.env._merchantEventFrame = nil
		orderFlow.env._merchantFrameSeenShown = false
		orderFlow.env._merchantAwaitFrameHide = isFrameShownSafe(_G.MerchantFrame)
		orderFlow.env._vendorAutoSwitched = false
		orderFlow.env.atVendor = false
		orderFlow.env.vendorName = nil
		orderFlow.stages.vendor.pendingBuy = nil
		OrderFlow.ScanOpenVendor()
		notifyOrderFlow()
	end

	do -- Cycle 4: vendor-chunk / collect-all / craft-open helpers scoped (frees 17 Initialize-level locals)
	local function computeVendorBuyChunk(remaining, stackCount, maxStack, availUnits, slotPrice, unitCopper)
		stackCount = math.max(1, tonumber(stackCount) or 1)
		maxStack = math.max(1, tonumber(maxStack) or 20)
		local chunkMax = (stackCount > 1 and maxStack >= stackCount)
			and (math.floor(maxStack / stackCount) * stackCount)
			or math.max(stackCount, maxStack)
		local rawUnits = math.min(remaining, chunkMax)
		if availUnits and availUnits < math.huge then
			rawUnits = math.min(rawUnits, availUnits)
		end
		if rawUnits <= 0 then
			return 0, 0, 0
		end
		local packs = (stackCount > 1) and math.max(1, math.ceil(rawUnits / stackCount)) or rawUnits
		local buyUnits = (stackCount > 1) and (packs * stackCount) or rawUnits
		if stackCount > 1 and buyUnits > chunkMax then
			packs = math.max(1, math.floor(chunkMax / stackCount))
			buyUnits = packs * stackCount
		end
		if availUnits and availUnits < math.huge and buyUnits > availUnits then
			packs = (stackCount > 1) and math.floor(availUnits / stackCount) or math.floor(availUnits)
			buyUnits = (stackCount > 1) and (packs * stackCount) or packs
			if buyUnits <= 0 then
				return 0, 0, 0
			end
		end
		local chunkCost = (stackCount > 1) and (packs * (slotPrice or 0)) or (buyUnits * (unitCopper or 0))
		return buyUnits, chunkCost
	end

	local function isReagentItemSafe(itemID)
		if not itemID or itemID <= 0 then return false end
		local ci = _G.C_Item
		local hasApi = false
		local getInfo = (ci and ci.GetItemInfo) or _G.GetItemInfo
		if type(getInfo) == "function" then
			hasApi = true
			local ok, _, _, _, _, _, _, _, _, _, _, _, classID, _, _, _, _, isCraftingReagent = pcall(getInfo, itemID)
			if ok then
				if readable(isCraftingReagent) and isCraftingReagent == true then return true end
				local cid = safeNumber(classID)
				if cid == 7 then return true end
				if cid ~= nil then return false end
			end
		end
		local getInstant = (ci and ci.GetItemInfoInstant) or _G.GetItemInfoInstant
		if type(getInstant) == "function" then
			hasApi = true
			local okI, _, _, _, _, _, classID = pcall(getInstant, itemID)
			if okI then
				local cid = safeNumber(classID)
				if cid == 7 then return true end
				if cid ~= nil then return false end
			end
		end
		return not hasApi
	end

	local function findFreeGeneralBagSlot(itemID)
		local maxBag = safeNumber(NUM_BAG_SLOTS) or 4
		for b = 0, maxBag do
			local bagFamily = 0
			if b > 0 and C_Container and C_Container.GetContainerNumFreeSlots then
				local ok, _, fam = pcall(C_Container.GetContainerNumFreeSlots, b)
				if ok and safeNumber(fam) then bagFamily = fam end
			elseif b > 0 and GetContainerNumFreeSlots then
				local ok, _, fam = pcall(GetContainerNumFreeSlots, b)
				if ok and safeNumber(fam) then bagFamily = fam end
			end
			if bagFamily == 0 then
				local numSlots = getContainerNumSlotsSafe(b)
				for s = 1, numSlots do
					local sid = getContainerSlotInfoSafe(b, s)
					if not sid then
						return b, s
					end
				end
			end
		end
		-- Forever 16001 / Retail ReagentBag (bag 5) when appropriate for crafting reagents
		local enumIdx = _G.Enum and _G.Enum.BagIndex
		local reagentBag = enumIdx and safeNumber(enumIdx.ReagentBag)
		if reagentBag and reagentBag > maxBag and (itemID == nil or isReagentItemSafe(itemID)) then
			local numSlots = getContainerNumSlotsSafe(reagentBag)
			for s = 1, numSlots do
				local sid = getContainerSlotInfoSafe(reagentBag, s)
				if not sid then
					return reagentBag, s
				end
			end
		end
		return nil, nil
	end

	local function hasBagSpaceForItem(itemID, incomingQty, maxStackOverride)
		local totalSlots = 0
		for _, b in ipairs(getBagContainerList()) do
			totalSlots = totalSlots + getContainerNumSlotsSafe(b)
		end
		if totalSlots <= 0 then
			-- Headless mocks without bag slots configured
			return true
		end
		local fb = findFreeGeneralBagSlot(itemID)
		if fb ~= nil then return true end
		if itemID and itemID > 0 then
			local maxS = safeNumber(maxStackOverride)
			if not maxS or maxS < 1 then
				local ci = _G.C_Item
				local getInfo = (ci and ci.GetItemInfo) or _G.GetItemInfo
				if type(getInfo) == "function" then
					local ok, _, _, _, _, _, _, _, ms = pcall(getInfo, itemID)
					if ok and safeNumber(ms) and ms >= 1 then maxS = math.floor(ms) end
				end
			end
			maxS = math.max(1, math.floor(maxS or 20))
			if maxS > 1 then
				local need = math.max(1, math.floor(safeNumber(incomingQty) or 1))
				local spareRoom = 0
				for _, b in ipairs(getBagContainerList()) do
					local nSlots = getContainerNumSlotsSafe(b)
					for s = 1, nSlots do
						local sid, cnt, locked = getContainerSlotInfoSafe(b, s)
						if sid == itemID and not locked and cnt and cnt > 0 and cnt < maxS then
							spareRoom = spareRoom + (maxS - cnt)
							if spareRoom >= need then return true end
						end
					end
				end
			end
		end
		return false
	end

	function OrderFlow.BuyVendorItem(index)
		if ns.VendorHelper and type(ns.VendorHelper.IsActive) == "function" and ns.VendorHelper.IsActive() then
			orderFlow.notice = "Vendor Helper is currently active - wait or click Stop first."
			orderFlow.noticeKind = "info"
			notifyOrderFlow()
			return false, "vendor_helper_active"
		end
		local vSt = orderFlow.stages.vendor
		local idx = index or vSt.activeIndex
		local item = vSt.items[idx]
		if not item then return false, "no_item" end
		syncLiveEnvironmentInternal()
		if not orderFlow.env.atVendor then
			orderFlow.notice = "Please open a Vendor to start."
			orderFlow.noticeKind = "warning"
			notifyOrderFlow()
			return false, "vendor_closed"
		end
		if (item.remaining or 0) <= 0 or item.status == "done" or item.status == "skipped" then
			return false, "already_done"
		end
		local slotInfo = (item.itemID and orderFlow.liveVendorSlots[item.itemID])
			or (type(item.name) == "string" and orderFlow.liveVendorSlotsByName and orderFlow.liveVendorSlotsByName[item.name:lower()])
			or nil
		if not slotInfo then
			OrderFlow.ScanOpenVendor()
			slotInfo = (item.itemID and orderFlow.liveVendorSlots[item.itemID])
				or (type(item.name) == "string" and orderFlow.liveVendorSlotsByName and orderFlow.liveVendorSlotsByName[item.name:lower()])
				or nil
		end
		if not (slotInfo and item.inStockHere) then
			orderFlow.notice = "This vendor does not stock " .. tostring(item.name) .. "."
			orderFlow.noticeKind = "warning"
			notifyOrderFlow()
			return false, "not_in_stock"
		end
		if slotInfo.hasExtendedCost then
			orderFlow.notice = tostring(item.name) .. " requires special currency - buy manually."
			orderFlow.noticeKind = "warning"
			notifyOrderFlow()
			return false, "extended_cost"
		end
		if slotInfo.isPurchasable == false then
			orderFlow.notice = tostring(item.name) .. " is locked (reputation or level requirement)."
			orderFlow.noticeKind = "warning"
			notifyOrderFlow()
			return false, "not_purchasable"
		end
		if slotInfo.numAvailable == 0 then
			orderFlow.notice = tostring(item.name) .. " is sold out at this vendor."
			orderFlow.noticeKind = "warning"
			notifyOrderFlow()
			return false, "sold_out"
		end
		if not BuyMerchantItem then return false, "no_api" end

		local maxStack = math.max(1, tonumber(slotInfo.maxStack) or 20)
		local stackCount = math.max(1, tonumber(slotInfo.stackCount) or 1)
		local availUnits = (slotInfo.numAvailable and slotInfo.numAvailable > 0)
			and (slotInfo.numAvailable * stackCount) or math.huge
		local unitCopper = (item.liveUnit and item.liveUnit > 0) and item.liveUnit or (item.unitPrice or 0)
		local buyUnits, chunkCost = computeVendorBuyChunk(item.remaining, stackCount, maxStack, availUnits, slotInfo.price, unitCopper)
		if buyUnits <= 0 then
			orderFlow.notice = tostring(item.name) .. " is sold out at this vendor."
			orderFlow.noticeKind = "warning"
			notifyOrderFlow()
			return false, "sold_out"
		end
		if not hasBagSpaceForItem(item.itemID, buyUnits, nil) then
			orderFlow.notice = "Bags full - free bag space before buying " .. tostring(item.name) .. "."
			orderFlow.noticeKind = "warning"
			notifyOrderFlow()
			return false, "bags_full"
		end
		if type(GetMoney) == "function" then
			local money = safeNumber(GetMoney())
			if money ~= nil and chunkCost > 0 and money < chunkCost then
				orderFlow.notice = "Not enough gold to buy " .. tostring(item.name) .. "."
				orderFlow.noticeKind = "warning"
				notifyOrderFlow()
				return false, "insufficient_funds"
			end
		end
		if item.itemID and (not vSt.pendingBuy or vSt.pendingBuy.itemID ~= item.itemID) then
			vSt.baselineBagQty[item.itemID] = getLiveBagCount(item.itemID)
		end
		vSt.activeIndex = idx
		vSt.pendingBuy = {
			itemID = item.itemID,
			expectedQty = buyUnits,
			unitCopper = unitCopper,
			ts = (GetTime and GetTime()) or 0,
		}
		local ok = pcall(BuyMerchantItem, slotInfo.slot, buyUnits)
		if not ok then
			vSt.pendingBuy = nil
			return false, "buy_failed"
		end
		orderFlow.notice = string.format("Buying %dx %s from vendor...", buyUnits, tostring(item.name))
		orderFlow.noticeKind = "info"
		notifyOrderFlow()
		return true
	end

	function OrderFlow.BuyAllAtCurrentVendor()
		if ns.VendorHelper and type(ns.VendorHelper.IsActive) == "function" and ns.VendorHelper.IsActive() then
			orderFlow.notice = "Vendor Helper is currently active - wait or click Stop first."
			orderFlow.noticeKind = "info"
			notifyOrderFlow()
			return 0, "vendor_helper_active"
		end
		syncLiveEnvironmentInternal()
		if not orderFlow.env.atVendor or not BuyMerchantItem then return 0 end
		OrderFlow.ScanOpenVendor()
		local vSt = orderFlow.stages.vendor
		local vis = OrderFlow.GetVisibleStageEntries("vendor")
		local budget = (type(GetMoney) == "function") and safeNumber(GetMoney()) or nil
		local totalChunks = 0
		local itemsPurchased = 0
		local skippedNoGold = 0
		local skippedBagsFull = 0
		local skippedLocked = 0

		local totalBagSlots, freeGeneralSlots, freeReagentSlots = 0, 0, 0
		local maxBag = safeNumber(NUM_BAG_SLOTS) or 4
		local enumIdx = _G.Enum and _G.Enum.BagIndex
		local reagentBag = enumIdx and safeNumber(enumIdx.ReagentBag)
		for _, b in ipairs(getBagContainerList()) do
			local nSlots = getContainerNumSlotsSafe(b)
			totalBagSlots = totalBagSlots + nSlots
			local isGeneral = (b == 0)
			local isReag = (reagentBag ~= nil and b == reagentBag)
			if not isGeneral and not isReag and b > 0 and b <= maxBag then
				local bagFamily = 0
				if C_Container and C_Container.GetContainerNumFreeSlots then
					local okF, _, fam = pcall(C_Container.GetContainerNumFreeSlots, b)
					if okF and safeNumber(fam) then bagFamily = fam end
				elseif GetContainerNumFreeSlots then
					local okF, _, fam = pcall(GetContainerNumFreeSlots, b)
					if okF and safeNumber(fam) then bagFamily = fam end
				end
				isGeneral = (bagFamily == 0)
			end
			if isGeneral or isReag then
				for s = 1, nSlots do
					local sid = getContainerSlotInfoSafe(b, s)
					if not sid then
						if isReag then
							freeReagentSlots = freeReagentSlots + 1
						else
							freeGeneralSlots = freeGeneralSlots + 1
						end
					end
				end
			end
		end
		local plannedSpareRoom = {}
		local plannedBagMaxStack = {}
		local function getPlannedBagSpace(itemID)
			if plannedBagMaxStack[itemID] ~= nil then
				return plannedBagMaxStack[itemID], plannedSpareRoom[itemID] or 0
			end
			local bagMaxS = nil
			local ci = _G.C_Item
			if itemID and itemID > 0 and ci and type(ci.GetItemMaxStackSizeByID) == "function" then
				local okMS, ms = pcall(ci.GetItemMaxStackSizeByID, itemID)
				if okMS and safeNumber(ms) and ms >= 1 then bagMaxS = math.floor(ms) end
			end
			if not bagMaxS and itemID and itemID > 0 then
				local getInfo = (ci and ci.GetItemInfo) or _G.GetItemInfo
				if type(getInfo) == "function" then
					local okGI, _, _, _, _, _, _, _, ms = pcall(getInfo, itemID)
					if okGI and safeNumber(ms) and ms >= 1 then bagMaxS = math.floor(ms) end
				end
			end
			bagMaxS = math.max(1, math.floor(bagMaxS or 20))
			local spare = 0
			if itemID and itemID > 0 and bagMaxS > 1 then
				for _, b in ipairs(getBagContainerList()) do
					local nSlots = getContainerNumSlotsSafe(b)
					for s = 1, nSlots do
						local sid, cnt, locked = getContainerSlotInfoSafe(b, s)
						if sid == itemID and not locked and cnt and cnt > 0 and cnt < bagMaxS then
							spare = spare + (bagMaxS - cnt)
						end
					end
				end
			end
			plannedBagMaxStack[itemID] = bagMaxS
			plannedSpareRoom[itemID] = spare
			return bagMaxS, spare
		end

		local purchasedIDs = {}
		for _, entry in ipairs(vis) do
			if totalChunks >= 32 then break end
			local item = entry.item
			if item and (item.remaining or 0) > 0 and item.status ~= "done" and item.status ~= "skipped"
				and item.inStockHere and not item.hasExtendedCost and item.numAvailable ~= 0 then
				local slotInfo = (item.itemID and orderFlow.liveVendorSlots[item.itemID])
					or (type(item.name) == "string" and orderFlow.liveVendorSlotsByName and orderFlow.liveVendorSlotsByName[item.name:lower()])
					or nil
				if slotInfo and not slotInfo.hasExtendedCost and slotInfo.numAvailable ~= 0 then
					if slotInfo.isPurchasable == false or item.isPurchasable == false then
						skippedLocked = skippedLocked + 1
					else
						if item.itemID then
							vSt.baselineBagQty[item.itemID] = getLiveBagCount(item.itemID)
						end
						local left = item.remaining
						local stackCount = math.max(1, tonumber(slotInfo.stackCount) or 1)
						local maxStack = math.max(1, tonumber(slotInfo.maxStack) or 20)
						local availUnits = (slotInfo.numAvailable and slotInfo.numAvailable > 0)
							and (slotInfo.numAvailable * stackCount) or math.huge
						local unitCopper = (item.liveUnit and item.liveUnit > 0) and item.liveUnit or (item.unitPrice or 0)
						local boughtAny = false
						while left > 0 and availUnits > 0 and totalChunks < 32 do
							local buyUnits, chunkCost = computeVendorBuyChunk(left, stackCount, maxStack, availUnits, slotInfo.price, unitCopper)
							if buyUnits <= 0 then
								break
							end
							local canFit = true
							local fromSpare, overflow, needSlots, bagMaxS, canReagent = 0, 0, 0, 20, false
							if totalBagSlots > 0 then
								local keyID = item.itemID or 0
								bagMaxS = select(1, getPlannedBagSpace(keyID))
								local spare = plannedSpareRoom[keyID] or 0
								fromSpare = math.min(buyUnits, spare)
								overflow = buyUnits - fromSpare
								needSlots = (overflow > 0) and math.ceil(overflow / bagMaxS) or 0
								canReagent = (item.itemID ~= nil and isReagentItemSafe(item.itemID))
								local availSlots = freeGeneralSlots + (canReagent and freeReagentSlots or 0)
								if needSlots > availSlots then
									canFit = false
								end
							end
							if not canFit then
								skippedBagsFull = skippedBagsFull + 1
								break
							end
							if budget ~= nil and chunkCost > 0 and chunkCost > budget then
								skippedNoGold = skippedNoGold + 1
								break
							end
							local ok = pcall(BuyMerchantItem, slotInfo.slot, buyUnits)
							if not ok then break end
							if totalBagSlots > 0 then
								local keyID = item.itemID or 0
								local remSpare = math.max(0, (plannedSpareRoom[keyID] or 0) - fromSpare)
								if needSlots > 0 then
									local takeReag = canReagent and math.min(needSlots, freeReagentSlots) or 0
									freeReagentSlots = freeReagentSlots - takeReag
									freeGeneralSlots = math.max(0, freeGeneralSlots - (needSlots - takeReag))
									remSpare = remSpare + math.max(0, (needSlots * bagMaxS) - overflow)
								end
								plannedSpareRoom[keyID] = remSpare
							end
							totalChunks = totalChunks + 1
							boughtAny = true
							left = math.max(0, left - buyUnits)
							if availUnits < math.huge then
								availUnits = math.max(0, availUnits - buyUnits)
							end
							if budget ~= nil and chunkCost > 0 then
								budget = budget - chunkCost
							end
						end
						if boughtAny then
							itemsPurchased = itemsPurchased + 1
							if item.itemID then purchasedIDs[item.itemID] = true end
						end
					end
				end
			end
		end

		if itemsPurchased > 0 then
			vSt.pendingBuy = { bulk = true, itemIDs = purchasedIDs, ts = (GetTime and GetTime()) or 0 }
			local suffix = ""
			if skippedNoGold > 0 then suffix = " (stopped: not enough gold)"
			elseif skippedBagsFull > 0 then suffix = " (stopped: bags full)" end
			orderFlow.notice = string.format("Purchased %d stocked vendor item(s)%s.", itemsPurchased, suffix)
			orderFlow.noticeKind = (suffix ~= "") and "warning" or "positive"
			notifyOrderFlow()
		elseif skippedNoGold > 0 then
			orderFlow.notice = "Not enough gold to buy stocked vendor items."
			orderFlow.noticeKind = "warning"
			notifyOrderFlow()
		elseif skippedBagsFull > 0 then
			orderFlow.notice = "Bags full - free bag space before buying from vendor."
			orderFlow.noticeKind = "warning"
			notifyOrderFlow()
		elseif skippedLocked > 0 then
			orderFlow.notice = "Stocked vendor item(s) locked (reputation or level requirement)."
			orderFlow.noticeKind = "warning"
			notifyOrderFlow()
		end
		return itemsPurchased
	end

	function OrderFlow.MarkVendorBought(index)
		local vSt = orderFlow.stages.vendor
		local idx = index or vSt.activeIndex
		local item = vSt.items[idx]
		if not item then return false end
		local remBefore = math.max(0, tonumber(item.remaining) or 0)
		local paidUnit = (item.liveUnit and item.liveUnit > 0) and item.liveUnit or (item.unitPrice or 0)
		vSt.spentCopper = (tonumber(vSt.spentCopper) or 0) + (paidUnit * remBefore)
		item.bought = item.needed
		item.remaining = 0
		item.totalPrice = 0
		item.status = "done"
		if item.itemID then
			vSt.baselineBagQty[item.itemID] = getLiveBagCount(item.itemID)
		end
		local nextIdx = selectNextPendingVendorInternal(idx + 1, orderFlow.env.atVendor)
		if not nextIdx then
			orderFlow.notice = "All vendor items are bought!"
			orderFlow.noticeKind = "positive"
		end
		notifyOrderFlow()
		return true
	end

	function OrderFlow.SkipVendorItem(index)
		local vSt = orderFlow.stages.vendor
		local idx = index or vSt.activeIndex
		local item = vSt.items[idx]
		if not item then return false end
		item.status = "skipped"
		selectNextPendingVendorInternal(idx + 1, orderFlow.env.atVendor)
		notifyOrderFlow()
		return true
	end

	function OrderFlow.SelectVendorItem(index)
		local vSt = orderFlow.stages.vendor
		if not index or index < 1 or index > #vSt.items then return end
		vSt.activeIndex = index
		notifyOrderFlow()
	end

	-----------------------------------------------------------------------------------------------
	-- 4.4 Stage 3 (Collect Owned: Bags / Bank / Mail / Alts) API
	-----------------------------------------------------------------------------------------------
	function OrderFlow.ScanOpenBank()
		orderFlow.liveBankSlots = {}
		local cItems = orderFlow.stages.collect.items
		if not orderFlow.env.atBank then
			for _, it in ipairs(cItems) do
				if it.source == "bank" then
					it.availableHere = 0
					if it.status == "ready" and (it.remaining or 0) > 0 then it.status = "pending" end
				end
			end
			return 0
		end
		if not hasCollectItemsOfSource("bank") then
			return 0
		end
		local bankContainers = getBankContainerList()
		local seenBag = {}
		for _, bag in ipairs(bankContainers) do
			if not seenBag[bag] then
				seenBag[bag] = true
				local numSlots = getContainerNumSlotsSafe(bag)
				if numSlots > 0 then
					for slot = 1, numSlots do
						local itemID, count, locked = getContainerSlotInfoSafe(bag, slot)
						if itemID and itemID > 0 and count and count > 0 then
							local list = orderFlow.liveBankSlots[itemID]
							if not list then
								list = {}
								orderFlow.liveBankSlots[itemID] = list
							end
							list[#list + 1] = { bag = bag, slot = slot, count = count, locked = locked }
						end
					end
				end
			end
		end
		local matchedCount = 0
		for _, it in ipairs(cItems) do
			if it.source == "bank" then
				local total = 0
				for _, entry in ipairs((it.itemID and orderFlow.liveBankSlots[it.itemID]) or {}) do
					if not entry.locked then
						total = total + (entry.count or 0)
					end
				end
				it.availableHere = total
				if total > 0 and (it.remaining or 0) > 0 and it.status ~= "done" and it.status ~= "skipped" then
					it.status = "ready"
					matchedCount = matchedCount + 1
				elseif it.status == "ready" and (it.remaining or 0) > 0 then
					it.status = "pending"
				end
			end
		end
		return matchedCount
	end

	function OrderFlow.ScanOpenMailbox()
		orderFlow.liveMailSlots = {}
		orderFlow.liveMailMeta = {}
		local cItems = orderFlow.stages.collect.items
		if not orderFlow.env.atMail or not GetInboxNumItems then
			for _, it in ipairs(cItems) do
				if it.source == "mail" then
					it.availableHere = 0
					if it.status == "ready" and (it.remaining or 0) > 0 then it.status = "pending" end
				end
			end
			return 0
		end
		if not (hasCollectItemsOfSource("mail") or hasCollectItemsOfSource("alt") or hasCollectItemsOfSource("bank")) then
			return 0
		end
		orderFlow.env._mailDirty = false
		local numMail = safeNumber(GetInboxNumItems()) or 0
		local maxAttach = safeNumber(ATTACHMENTS_MAX_RECEIVE) or safeNumber(ATTACHMENTS_MAX) or 16
		if maxAttach <= 0 then maxAttach = 16 end
		for mailIdx = 1, numMail do
			local skipMail = false
			local isRetrievingMail = false
			local declaredCount = nil
			local sender, subject, hasItem = nil, nil, true
			local mailMoney, mailCod = 0, 0
			if GetInboxHeaderInfo then
				local ok, _, _, sdr, subj, money, codAmount, _, hItem = pcall(GetInboxHeaderInfo, mailIdx)
				if not ok then
					skipMail = true
				elseif not readable(codAmount) or not readable(subj) or not readable(hItem) or not readable(money) then
					skipMail = true
				elseif subj == nil or subj == "" or safeNumber(codAmount) == nil then
					skipMail = true
				elseif safeNumber(codAmount) > 0 then
					-- Critical safety guard: never auto-take COD mail attachments
					skipMail = true
				else
					mailMoney = math.max(0, safeNumber(money) or 0)
					mailCod = math.max(0, safeNumber(codAmount) or 0)
					local isRetrieving = ((RETRIEVING_DATA and subj == RETRIEVING_DATA)
						or subj == "Retrieving data" or subj == "Retrieving data...")
					if isRetrieving then
						if safeNumber(codAmount) == 0 and (safeNumber(money) or 0) == 0
							and (hItem == true or (safeNumber(hItem) or 0) > 0) then
							isRetrievingMail = true
							declaredCount = (type(hItem) == "number") and hItem or nil
							sender = readable(sdr) and sdr or nil
							subject = subj
							hasItem = true
						else
							skipMail = true
						end
					else
						sender = readable(sdr) and sdr or nil
						subject = subj
						if hItem == false or (type(hItem) == "number" and hItem <= 0) then
							hasItem = false
						end
					end
				end
			end
			if not skipMail and hasItem and GetInboxItem then
				local mailSlots = {}
				local sawRetrievingAtt = false
				for attachIdx = 1, maxAttach do
					local ok, r1, r2, r3, r4, r5, r6 = pcall(GetInboxItem, mailIdx, attachIdx)
					if ok and readable(r1) and ((RETRIEVING_DATA and r1 == RETRIEVING_DATA)
						or r1 == "Retrieving data" or r1 == "Retrieving data...") then
						sawRetrievingAtt = true
					elseif ok and readable(r1) and r1 ~= nil and r1 ~= ""
						and readable(r2) and readable(r3) and readable(r4) and readable(r5) and readable(r6) then
						local linkID = nil
						if GetInboxItemLink then
							local lok, link = pcall(GetInboxItemLink, mailIdx, attachIdx)
							if lok and readable(link) and type(link) == "string" then
								linkID = tonumber(link:match("item:(%d+)"))
							end
						end
						local attItemID, attCount
						if linkID and linkID > 0 then
							attItemID = linkID
							if r6 == nil and type(r5) == "boolean" then
								attCount = safeNumber(r3) or 1
							elseif safeNumber(r2) == linkID and safeNumber(r4) then
								attCount = safeNumber(r4)
							else
								attCount = safeNumber(r3) or safeNumber(r4) or 1
							end
						elseif r6 ~= nil or (type(r2) == "number" and type(r4) == "number" and type(r5) == "number") then
							attItemID = safeNumber(r2)
							attCount = safeNumber(r4) or 1
						else
							attCount = safeNumber(r3) or safeNumber(r4) or 1
							local instFn = (_G.C_Item and _G.C_Item.GetItemInfoInstant) or _G.GetItemInfoInstant
							if type(instFn) == "function" then
								local okI, instID = pcall(instFn, r1)
								if okI and readable(instID) then
									attItemID = safeNumber(instID)
								end
							end
							if (not attItemID or attItemID <= 0) and app and type(app.itemIDs) == "table" then
								attItemID = safeNumber(app.itemIDs[r1])
							end
						end
						if attItemID and attItemID > 0 and attCount and attCount > 0 then
							mailSlots[#mailSlots + 1] = {
								itemID = attItemID,
								mailIdx = mailIdx,
								attachIdx = attachIdx,
								count = attCount,
								sender = sender,
								subject = subject,
							}
						end
					end
				end
				if not (isRetrievingMail and (sawRetrievingAtt or #mailSlots == 0 or (declaredCount and #mailSlots < declaredCount))) then
					local firstID = (#mailSlots > 0) and mailSlots[1].itemID or nil
					local singleID = firstID
					local totalUnits = 0
					for _, entry in ipairs(mailSlots) do
						totalUnits = totalUnits + (entry.count or 0)
						if singleID and entry.itemID ~= singleID then
							singleID = nil
						end
						local list = orderFlow.liveMailSlots[entry.itemID]
						if not list then
							list = {}
							orderFlow.liveMailSlots[entry.itemID] = list
						end
						list[#list + 1] = {
							mailIdx = entry.mailIdx,
							attachIdx = entry.attachIdx,
							count = entry.count,
							sender = entry.sender,
							subject = entry.subject,
						}
					end
					if #mailSlots > 0 then
						orderFlow.liveMailMeta[mailIdx] = {
							money = mailMoney,
							cod = mailCod,
							slotCount = #mailSlots,
							singleItemID = singleID,
							totalUnits = totalUnits,
							sender = sender,
							subject = subject,
							reliable = (not isRetrievingMail and not sawRetrievingAtt) and true or false,
						}
					end
				end
			end
		end
		local matchedCount = 0
		local mailNeededByID = {}
		local mailAvailByID = {}
		for _, it in ipairs(cItems) do
			if it.source == "mail" then
				local total = 0
				for _, entry in ipairs((it.itemID and orderFlow.liveMailSlots[it.itemID]) or {}) do
					total = total + (entry.count or 0)
				end
				if it.itemID then mailAvailByID[it.itemID] = total end
				it.availableHere = total
				if (it.remaining or 0) > 0 and it.status ~= "done" and it.status ~= "skipped" then
					if it.itemID then
						mailNeededByID[it.itemID] = (mailNeededByID[it.itemID] or 0) + (it.remaining or 0)
					end
					if total > 0 then
						it.status = "ready"
						matchedCount = matchedCount + 1
					elseif it.status == "ready" then
						it.status = "pending"
					end
				elseif it.status == "ready" and (it.remaining or 0) > 0 then
					it.status = "pending"
				end
			end
		end
		-- Split genuine non-AH mail sent directly by an alt into its own MAIL item without ever converting AH mail or overwriting ALT bank entries
		local function normalizeMailSenderName(raw)
			if not readable(raw) or type(raw) ~= "string" then return "" end
			local trimmed = raw:match("^%s*(.-)%s*$") or ""
			return (trimmed:gsub("%-.*$", "")):lower()
		end
		local function isEntryAuctionHouseMail(entry, matchedKnownAlt)
			local mIdx = entry and entry.mailIdx
			local meta = mIdx and orderFlow.liveMailMeta and orderFlow.liveMailMeta[mIdx] or nil
			if meta then
				if meta.isAHMailBase == nil then
					local invType = nil
					if _G.GetInboxInvoiceInfo and mIdx then
						local okI, itype = pcall(_G.GetInboxInvoiceInfo, mIdx)
						if okI and readable(itype) and type(itype) == "string" then invType = itype:lower() end
					end
					local sdr = (readable(meta.sender) and type(meta.sender) == "string") and meta.sender:lower() or nil
					local subj = (readable(meta.subject) and type(meta.subject) == "string") and meta.subject:lower() or nil
					local baseAH = (invType == "buyer" or invType == "seller" or invType == "seller_temp_invoice" or invType == "auction")
						or (sdr ~= nil and (sdr:find("auction house", 1, true) ~= nil or sdr:find("blackwater auction", 1, true) ~= nil))
					local subjAH = (subj ~= nil and (subj:find("^auction ") ~= nil or subj:find("^outbid on ") ~= nil))
					meta.isAHMailBase = baseAH and true or false
					meta.isAHMailSubj = subjAH and true or false
					meta.isAHMail = (baseAH or subjAH) and true or false
				end
				if meta.isAHMailBase then return true end
				if (not matchedKnownAlt) and meta.isAHMailSubj then return true end
				return false
			end
			local invType, sdr, subj
			if _G.GetInboxInvoiceInfo and mIdx then
				local okI, itype = pcall(_G.GetInboxInvoiceInfo, mIdx)
				if okI and readable(itype) and type(itype) == "string" then invType = itype:lower() end
			end
			if invType == "buyer" or invType == "seller" or invType == "seller_temp_invoice" or invType == "auction" then
				return true
			end
			if _G.GetInboxHeaderInfo and mIdx then
				local okH, _, _, hSender, hSubj = pcall(_G.GetInboxHeaderInfo, mIdx)
				if okH then
					if readable(hSender) and type(hSender) == "string" then sdr = hSender:lower() end
					if readable(hSubj) and type(hSubj) == "string" then subj = hSubj:lower() end
				end
			end
			if sdr and (sdr:find("auction house", 1, true) ~= nil or sdr:find("blackwater auction", 1, true) ~= nil) then
				return true
			end
			if not matchedKnownAlt and subj and (subj:find("^auction ") ~= nil or subj:find("^outbid on ") ~= nil) then
				return true
			end
			return false
		end
		local function entrySenderMatchesAltOwner(it, entry)
			local owners = type(it.altOwners) == "table" and it.altOwners or nil
			if not owners or #owners == 0 then return false end
			local mIdx = entry and entry.mailIdx
			local hSender = entry and entry.sender
			if not readable(hSender) or type(hSender) ~= "string" or hSender == "" then
				local meta = mIdx and orderFlow.liveMailMeta and orderFlow.liveMailMeta[mIdx] or nil
				if meta then
					hSender = meta.sender
				elseif _G.GetInboxHeaderInfo and mIdx then
					local okH, _, _, sdr = pcall(_G.GetInboxHeaderInfo, mIdx)
					if okH then hSender = sdr end
				end
			end
			local senderNorm = normalizeMailSenderName(hSender)
			if senderNorm == "" then return false end
			for _, a in ipairs(owners) do
				local ownerNorm = normalizeMailSenderName(a and a.name)
				if ownerNorm ~= "" and ownerNorm == senderNorm then
					return true
				end
			end
			return false
		end
		local cSt = orderFlow.stages.collect
		local activeItemBefore = cItems[cSt.activeIndex]
		local maxCollectOrder = 0
		for _, it in ipairs(cItems) do
			if (it._order or 0) > maxCollectOrder then
				maxCollectOrder = it._order
			end
		end
		local function getEntrySenderNorm(entry)
			local mIdx = entry and entry.mailIdx
			local hSender = entry and entry.sender
			if not readable(hSender) or type(hSender) ~= "string" or hSender == "" then
				local meta = mIdx and orderFlow.liveMailMeta and orderFlow.liveMailMeta[mIdx] or nil
				if meta then
					hSender = meta.sender
				elseif _G.GetInboxHeaderInfo and mIdx then
					local okH, _, _, sdr = pcall(_G.GetInboxHeaderInfo, mIdx)
					if okH then hSender = sdr end
				end
			end
			return normalizeMailSenderName(hSender)
		end
		local altMailClaimedByID = {}
		local altMailClaimedBySender = {}
		for _, it in ipairs(cItems) do
			if it.source == "mail" and it.mailFromAlt == true and it.itemID
				and (it.remaining or 0) > 0 and it.status ~= "done" and it.status ~= "skipped" then
				altMailClaimedByID[it.itemID] = (altMailClaimedByID[it.itemID] or 0) + (it.remaining or 0)
			end
		end
		local altSplitToAdd = {}
		local emptyAltRows = {}
		for idxAlt, it in ipairs(cItems) do
			if it.source == "alt" and (it.remaining or 0) > 0 and it.status ~= "done" and it.status ~= "skipped" and it.itemID then
				local owners = type(it.altOwners) == "table" and it.altOwners or nil
				local ownerNormSet = {}
				if owners then
					for _, a in ipairs(owners) do
						local oNorm = normalizeMailSenderName(a and a.name)
						if oNorm ~= "" then ownerNormSet[oNorm] = true end
					end
				end
				local totalFromAlt = 0
				local rawBySender = {}
				for _, entry in ipairs(orderFlow.liveMailSlots[it.itemID] or {}) do
					local ec = entry.count or 0
					if ec > 0 then
						local sNorm = getEntrySenderNorm(entry)
						if sNorm ~= "" and ownerNormSet[sNorm] and not isEntryAuctionHouseMail(entry, true) then
							totalFromAlt = totalFromAlt + ec
							rawBySender[sNorm] = (rawBySender[sNorm] or 0) + ec
						end
					end
				end
				local altMailAvail = math.max(0, totalFromAlt - (altMailClaimedByID[it.itemID] or 0))
				if altMailAvail > 0 then
					local maxSplit = math.min(it.remaining or 0, altMailAvail)
					local availBySender = {}
					for sNorm, sq in pairs(rawBySender) do
						local sk = tostring(it.itemID) .. "\031" .. sNorm
						availBySender[sNorm] = math.max(0, sq - (altMailClaimedBySender[sk] or 0))
					end
					local splitQty = 0
					local usedBySender = {}
					local keptOwners, altParts = {}, {}
					if owners and #owners > 0 then
						local capLeft = maxSplit
						for _, a in ipairs(owners) do
							local aq = math.max(0, math.floor(tonumber(a and a.qty) or 0))
							local oNorm = normalizeMailSenderName(a and a.name)
							local sAvail = (oNorm ~= "" and availBySender[oNorm]) or 0
							if capLeft > 0 and aq > 0 and sAvail > 0 then
								local take = math.min(aq, capLeft, sAvail)
								aq = aq - take
								capLeft = capLeft - take
								availBySender[oNorm] = sAvail - take
								usedBySender[oNorm] = (usedBySender[oNorm] or 0) + take
								splitQty = splitQty + take
							end
							if aq > 0 then
								a.qty = aq
								keptOwners[#keptOwners + 1] = a
								altParts[#altParts + 1] = string.format("%s (%s %dx)", tostring(a.name or "Alt"), tostring(a.location or "Bags"), aq)
							end
						end
						if splitQty == 0 then
							-- Fallback if altOwners had 0 recorded qty despite remaining > 0
							splitQty = maxSplit
						end
					else
						splitQty = maxSplit
					end
					if splitQty > 0 then
						local origNeeded = math.max(1, tonumber(it.needed) or splitQty)
						local splitProv = cloneProvenanceList(it.provenance, splitQty, origNeeded)
						it.needed = math.max(0, (it.needed or 0) - splitQty)
						it.remaining = math.max(0, it.needed - (it.collected or 0))
						if it.needed <= 0 and (it.collected or 0) <= 0 then
							emptyAltRows[idxAlt] = true
						else
							if (it.remaining or 0) <= 0 then it.status = "done" end
							if owners and #owners > 0 then
								it.altOwners = keptOwners
								it.altLabel = #altParts > 0 and ("On Alt: " .. table.concat(altParts, ", ")) or (it.altLabel or "On Alt")
							end
							if type(it.provenance) == "table" and #it.provenance > 0 then
								it.provenance = cloneProvenanceList(it.provenance, it.needed, origNeeded)
							end
						end
						altSplitToAdd[#altSplitToAdd + 1] = {
							itemID = it.itemID,
							name = it.name,
							itemLink = it.itemLink,
							needed = splitQty,
							availableHere = mailAvailByID[it.itemID] or altMailAvail,
							provenance = splitProv,
							wasActive = (it == activeItemBefore and emptyAltRows[idxAlt] == true),
						}
						mailNeededByID[it.itemID] = (mailNeededByID[it.itemID] or 0) + splitQty
						altMailClaimedByID[it.itemID] = (altMailClaimedByID[it.itemID] or 0) + splitQty
						for sNorm, uq in pairs(usedBySender) do
							local sk = tostring(it.itemID) .. "\031" .. sNorm
							altMailClaimedBySender[sk] = (altMailClaimedBySender[sk] or 0) + uq
						end
						matchedCount = matchedCount + 1
					end
				end
			end
		end
		if next(emptyAltRows) ~= nil then
			for idxAlt = #cItems, 1, -1 do
				if emptyAltRows[idxAlt] then table.remove(cItems, idxAlt) end
			end
		end
		for _, add in ipairs(altSplitToAdd) do
			local merged = nil
			for _, it in ipairs(cItems) do
				if it.source == "mail" and it.mailFromAlt == true and it.itemID == add.itemID and it.status ~= "skipped" and it.purchasedFromAH ~= true then
					merged = it
					break
				end
			end
			if merged then
				merged.needed = (merged.needed or 0) + add.needed
				merged.remaining = math.max(0, merged.needed - (merged.collected or 0))
				merged.availableHere = math.max(merged.availableHere or 0, add.availableHere or 0)
				if type(add.provenance) == "table" and #add.provenance > 0 then
					merged.provenance = merged.provenance or {}
					for _, p in ipairs(add.provenance) do
						mergeProvenanceEntry(
							merged.provenance,
							p.qty,
							p.subCraftName,
							p.targetName or orderFlow.title or "Shopping List",
							p.sourceKind or "shopping",
							p.sourceLabel or "Shopping",
							p.subCraftItemID,
							p.targetItemID,
							p.subCraftProf
						)
					end
				end
				if merged.remaining > 0 then merged.status = "ready" end
				if add.wasActive then activeItemBefore = merged end
			else
				maxCollectOrder = maxCollectOrder + 1
				local newRow = {
					_order = maxCollectOrder,
					key = tostring(add.itemID or add.name or "item") .. ":mail:alt",
					itemID = add.itemID,
					name = add.name,
					itemLink = add.itemLink,
					source = "mail",
					mailFromAlt = true,
					needed = add.needed,
					collected = 0,
					remaining = add.needed,
					availableHere = add.availableHere,
					status = "ready",
					provenance = add.provenance or {},
				}
				cItems[#cItems + 1] = newRow
				if add.wasActive then activeItemBefore = newRow end
			end
		end
		-- If a pending Bank row's item is sitting as surplus in this character's open Mailbox, promote that surplus into Mail
		local bankSplitToAdd = {}
		local emptyBankRows = {}
		for idxBank, it in ipairs(cItems) do
			if it.source == "bank" and (it.remaining or 0) > 0 and it.status ~= "done" and it.status ~= "skipped" and it.itemID then
				local totalAll = mailAvailByID[it.itemID]
				if totalAll == nil then
					totalAll = 0
					for _, entry in ipairs(orderFlow.liveMailSlots[it.itemID] or {}) do
						totalAll = totalAll + (entry.count or 0)
					end
					mailAvailByID[it.itemID] = totalAll
				end
				local surplus = math.max(0, totalAll - (mailNeededByID[it.itemID] or 0))
				local splitQty = math.min(it.remaining or 0, surplus)
				if splitQty > 0 then
					local origNeeded = math.max(1, tonumber(it.needed) or splitQty)
					local splitProv = cloneProvenanceList(it.provenance, splitQty, origNeeded)
					it.needed = math.max(0, (it.needed or 0) - splitQty)
					it.remaining = math.max(0, it.needed - (it.collected or 0))
					if it.needed <= 0 and (it.collected or 0) <= 0 then
						emptyBankRows[idxBank] = true
					else
						if (it.remaining or 0) <= 0 then
							it.status = "done"
						end
						if type(it.provenance) == "table" and #it.provenance > 0 then
							it.provenance = cloneProvenanceList(it.provenance, it.needed, origNeeded)
						end
					end
					bankSplitToAdd[#bankSplitToAdd + 1] = {
						itemID = it.itemID,
						name = it.name,
						itemLink = it.itemLink,
						needed = splitQty,
						availableHere = totalAll,
						provenance = splitProv,
						wasActive = (it == activeItemBefore and emptyBankRows[idxBank] == true),
					}
					mailNeededByID[it.itemID] = (mailNeededByID[it.itemID] or 0) + splitQty
					matchedCount = matchedCount + 1
				end
			end
		end
		if next(emptyBankRows) ~= nil then
			for idxBank = #cItems, 1, -1 do
				if emptyBankRows[idxBank] then table.remove(cItems, idxBank) end
			end
		end
		for _, add in ipairs(bankSplitToAdd) do
			local merged = nil
			for _, it in ipairs(cItems) do
				if it.source == "mail" and it.itemID == add.itemID and it.status ~= "skipped" and it.purchasedFromAH ~= true and it.mailFromAlt ~= true then
					merged = it
					break
				end
			end
			if merged then
				merged.needed = (merged.needed or 0) + add.needed
				merged.remaining = math.max(0, merged.needed - (merged.collected or 0))
				merged.availableHere = math.max(merged.availableHere or 0, add.availableHere or 0)
				if type(add.provenance) == "table" and #add.provenance > 0 then
					merged.provenance = merged.provenance or {}
					for _, p in ipairs(add.provenance) do
						mergeProvenanceEntry(
							merged.provenance,
							p.qty,
							p.subCraftName,
							p.targetName or orderFlow.title or "Shopping List",
							p.sourceKind or "shopping",
							p.sourceLabel or "Shopping",
							p.subCraftItemID,
							p.targetItemID,
							p.subCraftProf
						)
					end
				end
				if merged.remaining > 0 then merged.status = "ready" end
				if add.wasActive then activeItemBefore = merged end
			else
				maxCollectOrder = maxCollectOrder + 1
				local newRow = {
					_order = maxCollectOrder,
					key = tostring(add.itemID or add.name or "item") .. ":mail",
					itemID = add.itemID,
					name = add.name,
					itemLink = add.itemLink,
					source = "mail",
					needed = add.needed,
					collected = 0,
					remaining = add.needed,
					availableHere = add.availableHere,
					status = "ready",
					provenance = add.provenance or {},
				}
				cItems[#cItems + 1] = newRow
				if add.wasActive then activeItemBefore = newRow end
			end
		end
		if activeItemBefore then
			local restoredIdx = nil
			for i, it in ipairs(cItems) do
				if it == activeItemBefore then
					restoredIdx = i
					break
				end
			end
			if restoredIdx then
				cSt.activeIndex = restoredIdx
			else
				cSt.activeIndex = math.max(1, math.min(cSt.activeIndex or 1, math.max(1, #cItems)))
			end
		elseif #cItems == 0 then
			cSt.activeIndex = 1
		elseif (cSt.activeIndex or 1) > #cItems then
			cSt.activeIndex = #cItems
		end
		if (#altSplitToAdd > 0 or #bankSplitToAdd > 0) and sortCollectItems then
			sortCollectItems()
		end
		return matchedCount
	end

	local collectAllSerial = 0
	local stepCollectAllInternal
	local scheduleNextCollectAllStep
	local armCollectAllWatchdog

	local function hasCollectableForSource(src)
		local cSt = orderFlow.stages.collect
		if not cSt then return false end
		for _, it in ipairs(cSt.items or {}) do
			if it and it.source == src and (it.remaining or 0) > 0
				and it.status ~= "done" and it.status ~= "skipped" then
				if src == "bank" then
					local slots = it.itemID and orderFlow.liveBankSlots[it.itemID] or nil
					local unlocked = false
					for _, e in ipairs(slots or {}) do
						if not e.locked and (e.count or 0) > 0 then unlocked = true; break end
					end
					if (it.availableHere or 0) > 0 or unlocked then
						return true
					end
				elseif src == "mail" then
					local atts = it.itemID and orderFlow.liveMailSlots[it.itemID] or nil
					if (it.availableHere or 0) > 0 or (atts and #atts > 0) then
						return true
					end
				end
			end
		end
		return false
	end

	local function hasPendingForSource(src)
		local cSt = orderFlow.stages.collect
		if not cSt then return false end
		for _, it in ipairs(cSt.items or {}) do
			if it and it.source == src and (it.remaining or 0) > 0
				and it.status ~= "done" and it.status ~= "skipped" then
				return true
			end
		end
		return false
	end

	local function isCollectActionBlocked(addonArg, funcName)
		-- Reject foreign readable addonArg first so unrelated addons never abort our Collect All
		if readable(addonArg) and addonArg ~= nil and addonArg ~= "" then
			if type(addonArg) ~= "string" or (addonArg ~= ADDON and addonArg ~= "MerchantMaster") then
				return false
			end
		end
		-- Fail closed if WoW passes unreadable secret args while a collect take is in flight
		if (addonArg ~= nil and not readable(addonArg)) or (funcName ~= nil and not readable(funcName)) then
			local cSt = orderFlow.stages and orderFlow.stages.collect
			return (cSt and cSt.pendingTake ~= nil) and true or false
		end
		if type(funcName) == "string" then
			if funcName == "UseContainerItem" or funcName == "SplitContainerItem"
				or funcName == "PickupContainerItem" or funcName == "TakeInboxItem"
				or funcName == "AutoLootMailItem"
				or funcName:find("UseContainerItem", 1, true)
				or funcName:find("SplitContainerItem", 1, true)
				or funcName:find("PickupContainerItem", 1, true)
				or funcName:find("TakeInboxItem", 1, true)
				or funcName:find("AutoLootMailItem", 1, true) then
				return true
			end
		end
		if addonArg == ADDON or addonArg == "MerchantMaster" then
			return true
		end
		return funcName == nil and addonArg == nil
	end

	function OrderFlow.HasPendingCollectTake()
		local cSt = orderFlow.stages and orderFlow.stages.collect
		if not cSt then return false end
		if cSt.pendingTake ~= nil then return true end
		local grace = cSt._recentCloseGrace
		if grace and grace.closedAt then
			local nowT = (GetTime and GetTime()) or 0
			if (nowT - grace.closedAt) <= 3.0 and (grace.hadPendingTake or grace.source == "mail") then
				return true
			end
		end
		return false
	end

	function OrderFlow.HasActiveBagWatcher()
		local env = orderFlow.env or {}
		if env.atVendor or env.atBank or env.atMail or env.atAH then return true end
		local vSt = orderFlow.stages and orderFlow.stages.vendor
		if vSt and vSt.pendingBuy ~= nil then return true end
		local sl = orderFlow.stages and orderFlow.stages.sell
		if sl and sl.pendingVendorSell ~= nil then return true end
		if OrderFlow.HasPendingCollectTake() then return true end
		if env.openProfKey ~= nil then
			local crSt = orderFlow.stages and orderFlow.stages.craft
			for _, t in ipairs((crSt and crSt.tasks) or {}) do
				if (t.remainingCrafts or 0) > 0 and t.status ~= "done" and t.status ~= "skipped" then
					return true
				end
			end
		end
		return false
	end

	function OrderFlow.MarkBagsDirtyWhileHidden()
		orderFlow._bagsDirtyWhileHidden = true
	end

	function OrderFlow.FlushDirtyBagsIfHidden()
		if not orderFlow._bagsDirtyWhileHidden then return false end
		orderFlow._bagsDirtyWhileHidden = nil
		if OrderFlow.OnBagUpdateDelayed then
			OrderFlow.OnBagUpdateDelayed()
		end
		return true
	end

	function OrderFlow.OnBankShow()
		local wasAtBank = (orderFlow.env.atBank == true)
		orderFlow.env._bankEventOpen = true
		orderFlow.env._bankEventFrame = _G.BankFrame
		orderFlow.env._bankFrameSeenShown = isFrameShownSafe(_G.BankFrame)
		orderFlow.env._bankAwaitFrameHide = false
		orderFlow.env.atBank = true
		OrderFlow.FlushDirtyBagsIfHidden()
		local cStShow = orderFlow.stages.collect
		cStShow._recentCloseGrace = nil
		local cBase = cStShow.baselineBagQty
		for _, it in ipairs(cStShow.items or {}) do
			if it.source == "bank" and it.itemID then
				local liveQty = getLiveBagCount(it.itemID)
				if cBase[it.itemID] == nil or liveQty < cBase[it.itemID] then
					cBase[it.itemID] = liveQty
				end
			end
		end
		local matched = OrderFlow.ScanOpenBank()
		sortCollectItems()
		if matched > 0 then
			selectNextPendingCollectInternal(1, "bank")
		end
		local cStats = OrderFlow.GetStageStats("collect")
		local ahStats = OrderFlow.GetStageStats("ah")
		if (not wasAtBank or not orderFlow.env._bankAutoSwitched) and cStats.actionableRemaining > 0
			and (matched > 0 or ahStats.empty or ahStats.complete) then
			orderFlow.env._bankAutoSwitched = true
			orderFlow.activeStage = "collect"
		end
		notifyOrderFlow()
	end

	function OrderFlow.OnBankClosed()
		orderFlow.env._bankEventOpen = false
		orderFlow.env._bankEventFrame = nil
		orderFlow.env._bankFrameSeenShown = false
		orderFlow.env._bankAwaitFrameHide = isFrameShownSafe(_G.BankFrame)
		orderFlow.env._bankAutoSwitched = false
		orderFlow.env.atBank = false
		local cStClose = orderFlow.stages.collect
		local hadBankPending = (cStClose.pendingTake and cStClose.pendingTake.source == "bank") and true or false
		cStClose._recentCloseGrace = {
			source = "bank",
			closedAt = (GetTime and GetTime()) or 0,
			hadPendingTake = hadBankPending,
		}
		if hadBankPending then
			cStClose.pendingTake = nil
		end
		if cStClose.collectAll and cStClose.collectAll.active and cStClose.collectAll.source == "bank" then
			OrderFlow.StopCollectAll("bank_closed")
		end
		OrderFlow.ScanOpenBank()
		notifyOrderFlow()
	end

	function OrderFlow.OnBankSlotsChanged()
		if orderFlow.env.atBank then
			OrderFlow.ScanOpenBank()
			notifyOrderFlow()
			local cSt = orderFlow.stages.collect
			local ca = cSt and cSt.collectAll
			if ca and ca.active and ca.source == "bank" and cSt.pendingTake == nil and not ca.stepScheduled then
				scheduleNextCollectAllStep(ca.serial)
			end
		end
	end

	function OrderFlow.OnMailShow()
		local wasAtMail = (orderFlow.env.atMail == true)
		orderFlow.env._mailEventOpen = true
		orderFlow.env._mailEventFrame = _G.MailFrame
		orderFlow.env._mailFrameSeenShown = isFrameShownSafe(_G.MailFrame)
		orderFlow.env._mailAwaitFrameHide = false
		orderFlow.env._mailDirty = false
		orderFlow.env.atMail = true
		OrderFlow.FlushDirtyBagsIfHidden()
		local cStShow = orderFlow.stages.collect
		cStShow._recentCloseGrace = nil
		local cBase = cStShow.baselineBagQty
		for _, it in ipairs(cStShow.items or {}) do
			if (it.source == "mail" or it.source == "alt") and it.itemID then
				local liveQty = getLiveBagCount(it.itemID)
				if cBase[it.itemID] == nil or liveQty < cBase[it.itemID] then
					cBase[it.itemID] = liveQty
				end
			end
		end
		local matched = OrderFlow.ScanOpenMailbox()
		sortCollectItems()
		if matched > 0 then
			selectNextPendingCollectInternal(1, "mail")
		end
		local cStats = OrderFlow.GetStageStats("collect")
		local ahStats = OrderFlow.GetStageStats("ah")
		if (not wasAtMail or not orderFlow.env._mailAutoSwitched) and cStats.actionableRemaining > 0
			and (matched > 0 or ahStats.empty or ahStats.complete) then
			orderFlow.env._mailAutoSwitched = true
			orderFlow.activeStage = "collect"
		end
		notifyOrderFlow()
	end

	function OrderFlow.OnMailInboxUpdate()
		if not OrderFlow.HasAnyItems() then return end
		orderFlow.env._mailDirty = true
		if ns.MailHelper and type(ns.MailHelper.IsActive) == "function" and ns.MailHelper.IsActive() then
			return
		end
		if orderFlow.env.atMail then
			local cSt = orderFlow.stages.collect
			local ca = cSt and cSt.collectAll
			if ca and ca.active and ca.source == "mail" then
				if cSt.pendingTake == nil and not ca.stepScheduled then
					scheduleNextCollectAllStep(ca.serial)
				end
				return
			end
			orderFlow.env._mailDirty = false
			OrderFlow.ScanOpenMailbox()
			notifyOrderFlow()
		end
	end

	function OrderFlow.OnMailClosed()
		orderFlow.env._mailEventOpen = false
		orderFlow.env._mailEventFrame = nil
		orderFlow.env._mailFrameSeenShown = false
		orderFlow.env._mailAwaitFrameHide = isFrameShownSafe(_G.MailFrame)
		orderFlow.env._mailAutoSwitched = false
		orderFlow.env._mailDirty = false
		orderFlow.env.atMail = false
		local cStClose = orderFlow.stages.collect
		local hadMailPending = (cStClose.pendingTake and cStClose.pendingTake.source == "mail") and true or false
		cStClose._recentCloseGrace = {
			source = "mail",
			closedAt = (GetTime and GetTime()) or 0,
			hadPendingTake = hadMailPending,
			itemID = hadMailPending and cStClose.pendingTake.itemID or nil,
			expectedQty = hadMailPending and cStClose.pendingTake.expectedQty or nil,
		}
		if hadMailPending then
			cStClose.pendingTake = nil
		end
		if cStClose.collectAll and cStClose.collectAll.active and cStClose.collectAll.source == "mail" then
			OrderFlow.StopCollectAll("mail_closed")
		end
		OrderFlow.ScanOpenMailbox()
		notifyOrderFlow()
	end

	function OrderFlow.GetCollectWaitingMessage()
		local needBank, needMail = false, false
		for _, it in ipairs(orderFlow.stages.collect.items or {}) do
			if (it.remaining or 0) > 0 and it.status ~= "done" and it.status ~= "skipped" then
				if it.source == "bank" then needBank = true
				elseif it.source == "mail" then needMail = true end
			end
		end
		if needBank and needMail and not orderFlow.env.atBank and not orderFlow.env.atMail then
			return "Please open Mailbox or Bank to start."
		end
		if needBank and not needMail and not orderFlow.env.atBank then
			return "Please open Bank to start."
		end
		if needMail and not needBank and not orderFlow.env.atMail then
			return "Please open Mailbox to start."
		end
		return nil
	end

	function OrderFlow.WithdrawFromBank(index)
		local cSt = orderFlow.stages.collect
		local idx = index or cSt.activeIndex
		local item = cSt.items[idx]
		if not item then return false, "no_item" end
		if item.source ~= "bank" then return false, "not_bank_item" end
		syncLiveEnvironmentInternal()
		if not orderFlow.env.atBank then
			orderFlow.notice = "Please open Bank to start."
			orderFlow.noticeKind = "warning"
			notifyOrderFlow()
			return false, "bank_closed"
		end
		if (item.remaining or 0) <= 0 or item.status == "done" or item.status == "skipped" then
			return false, "already_done"
		end
		local slots = item.itemID and orderFlow.liveBankSlots[item.itemID] or nil
		if not slots or #slots == 0 then
			OrderFlow.ScanOpenBank()
			slots = item.itemID and orderFlow.liveBankSlots[item.itemID] or nil
		end
		local slotEntry = nil
		for _, e in ipairs(slots or {}) do
			if not e.locked and (e.count or 0) > 0 then
				slotEntry = e
				break
			end
		end
		if not slotEntry then
			orderFlow.notice = tostring(item.name) .. " was not found in Bank."
			orderFlow.noticeKind = "warning"
			notifyOrderFlow()
			return false, "not_in_bank"
		end

		local useFn = (C_Container and C_Container.UseContainerItem) or UseContainerItem
		local splitFn = (C_Container and C_Container.SplitContainerItem) or SplitContainerItem
		local pickupFn = (C_Container and C_Container.PickupContainerItem) or PickupContainerItem

		if item.itemID then
			cSt.baselineBagQty[item.itemID] = getLiveBagCount(item.itemID)
		end
		cSt.activeIndex = idx

		if slotEntry.count <= item.remaining then
			if not hasBagSpaceForItem(item.itemID, slotEntry.count, nil) then
				orderFlow.notice = "Bags full - free 1 slot before withdrawing from Bank."
				orderFlow.noticeKind = "warning"
				notifyOrderFlow()
				return false, "bags_full"
			end
			if not useFn then return false, "no_api" end
			cSt.pendingTake = {
				source = "bank",
				itemID = item.itemID,
				expectedQty = slotEntry.count,
				ts = (GetTime and GetTime()) or 0,
			}
			local ok = pcall(useFn, slotEntry.bag, slotEntry.slot)
			if not ok then
				cSt.pendingTake = nil
				return false, "withdraw_failed"
			end
		else
			local freeBag, freeSlot = findFreeGeneralBagSlot(item.itemID)
			if not freeBag then
				orderFlow.notice = "Bags full - free 1 slot to split stack."
				orderFlow.noticeKind = "warning"
				notifyOrderFlow()
				return false, "bags_full"
			end
			if not (splitFn and pickupFn) then return false, "no_api" end
			if ClearCursor then pcall(ClearCursor) end
			cSt.pendingTake = {
				source = "bank",
				itemID = item.itemID,
				expectedQty = item.remaining,
				ts = (GetTime and GetTime()) or 0,
			}
			local ok1 = pcall(splitFn, slotEntry.bag, slotEntry.slot, item.remaining)
			local ok2 = ok1 and pcall(pickupFn, freeBag, freeSlot)
			if not ok2 then
				if ClearCursor then pcall(ClearCursor) end
				cSt.pendingTake = nil
				return false, "split_failed"
			end
		end

		orderFlow.notice = string.format("Withdrawing %dx %s from Bank...", cSt.pendingTake.expectedQty, tostring(item.name))
		orderFlow.noticeKind = "info"
		notifyOrderFlow()
		return true
	end

	function OrderFlow.CollectFromMail(index)
		if ns.MailHelper and type(ns.MailHelper.IsActive) == "function" and ns.MailHelper.IsActive() then
			orderFlow.notice = "Mail Helper is currently looting the inbox - wait or click Stop first."
			orderFlow.noticeKind = "info"
			notifyOrderFlow()
			return false, "mail_helper_active"
		end
		local cSt = orderFlow.stages.collect
		local idx = index or cSt.activeIndex
		local item = cSt.items[idx]
		if not item then return false, "no_item" end
		syncLiveEnvironmentInternal()
		if item.source ~= "mail" then
			return false, "not_mail_item"
		end
		if not orderFlow.env.atMail then
			orderFlow.notice = "Please open Mailbox to start."
			orderFlow.noticeKind = "warning"
			notifyOrderFlow()
			return false, "mail_closed"
		end
		if (item.remaining or 0) <= 0 or item.status == "done" or item.status == "skipped" then
			return false, "already_done"
		end
		if orderFlow.env._mailDirty ~= false or next(orderFlow.liveMailSlots) == nil then
			orderFlow.env._mailDirty = false
			OrderFlow.ScanOpenMailbox()
		end
		for i, it in ipairs(cSt.items or {}) do
			if it == item then
				idx = i
				break
			end
		end
		local atts = item.itemID and orderFlow.liveMailSlots[item.itemID] or nil
		if not atts or #atts == 0 then
			orderFlow.notice = tostring(item.name) .. " was not found in Mailbox."
			orderFlow.noticeKind = "warning"
			notifyOrderFlow()
			return false, "not_in_mail"
		end
		local remNeed = math.max(1, math.floor(tonumber(item.remaining) or 1))
		local isBatch = (cSt.collectAll and cSt.collectAll.active) and true or false
		if isBatch and type(_G.AutoLootMailItem) == "function" and item.itemID then
			local totalBagSlots, freeBagSlots = 0, 0
			local maxBag = safeNumber(NUM_BAG_SLOTS) or 4
			local enumIdx = _G.Enum and _G.Enum.BagIndex
			local reagentBag = enumIdx and safeNumber(enumIdx.ReagentBag)
			local allowReagent = isReagentItemSafe(item.itemID)
			for _, b in ipairs(getBagContainerList()) do
				local nSlots = getContainerNumSlotsSafe(b)
				totalBagSlots = totalBagSlots + nSlots
				local bagEligible = false
				if b == 0 then
					bagEligible = true
				elseif reagentBag and b == reagentBag then
					bagEligible = allowReagent
				elseif b > 0 and b <= maxBag then
					local bagFamily = 0
					if C_Container and C_Container.GetContainerNumFreeSlots then
						local okF, _, fam = pcall(C_Container.GetContainerNumFreeSlots, b)
						if okF and safeNumber(fam) then bagFamily = fam end
					elseif GetContainerNumFreeSlots then
						local okF, _, fam = pcall(GetContainerNumFreeSlots, b)
						if okF and safeNumber(fam) then bagFamily = fam end
					end
					bagEligible = (bagFamily == 0)
				end
				if bagEligible then
					for s = 1, nSlots do
						local sid = getContainerSlotInfoSafe(b, s)
						if not sid then freeBagSlots = freeBagSlots + 1 end
					end
				end
			end
			local autoMailIdx, autoUnits = nil, 0
			for _, cand in ipairs(atts) do
				local mIdx = cand and cand.mailIdx
				local meta = mIdx and orderFlow.liveMailMeta and orderFlow.liveMailMeta[mIdx] or nil
				if meta and meta.reliable == true and meta.cod == 0 and meta.money == 0
					and (meta.slotCount or 0) >= 2 and meta.singleItemID == item.itemID
					and (meta.totalUnits or 0) > 0 and meta.totalUnits <= remNeed
					and (totalBagSlots == 0 or freeBagSlots >= meta.slotCount) then
					if not autoMailIdx or mIdx > autoMailIdx then
						autoMailIdx = mIdx
						autoUnits = meta.totalUnits
					end
				end
			end
			if autoMailIdx then
				cSt.baselineBagQty[item.itemID] = getLiveBagCount(item.itemID)
				cSt.activeIndex = idx
				cSt.pendingTake = {
					source = "mail",
					itemID = item.itemID,
					expectedQty = autoUnits,
					mailIdx = autoMailIdx,
					isAutoLoot = true,
					ts = (GetTime and GetTime()) or 0,
				}
				orderFlow.env._mailDirty = true
				local okAuto = pcall(_G.AutoLootMailItem, autoMailIdx)
				if not okAuto then
					cSt.pendingTake = nil
					return false, "take_failed"
				end
				orderFlow.notice = string.format("Collecting %dx %s from Mailbox...", autoUnits, tostring(item.name))
				orderFlow.noticeKind = "info"
				notifyOrderFlow()
				return true
			end
		end
		local att = nil
		local bestFitCount, bestSmallOverCount = -1, math.huge
		for _, cand in ipairs(atts) do
			local cnt = tonumber(cand and cand.count) or 0
			if cnt > 0 and cnt <= remNeed then
				if cnt > bestFitCount or (cnt == bestFitCount and att and ((cand.mailIdx or 0) > (att.mailIdx or 0)
					or ((cand.mailIdx or 0) == (att.mailIdx or 0) and (cand.attachIdx or 0) > (att.attachIdx or 0)))) then
					bestFitCount = cnt
					att = cand
				end
			elseif cnt > remNeed and bestFitCount < 0 then
				if cnt < bestSmallOverCount or (cnt == bestSmallOverCount and att and ((cand.mailIdx or 0) > (att.mailIdx or 0)
					or ((cand.mailIdx or 0) == (att.mailIdx or 0) and (cand.attachIdx or 0) > (att.attachIdx or 0)))) then
					bestSmallOverCount = cnt
					att = cand
				end
			end
		end
		if not att then att = atts[1] end
		if not att then
			orderFlow.notice = tostring(item.name) .. " was not found in Mailbox."
			orderFlow.noticeKind = "warning"
			notifyOrderFlow()
			return false, "not_in_mail"
		end
		if not hasBagSpaceForItem(item.itemID, att.count, nil) then
			orderFlow.notice = "Bags full - free 1 slot before looting mail."
			orderFlow.noticeKind = "warning"
			notifyOrderFlow()
			return false, "bags_full"
		end
		if not TakeInboxItem then return false, "no_api" end

		if item.itemID then
			cSt.baselineBagQty[item.itemID] = getLiveBagCount(item.itemID)
		end
		cSt.activeIndex = idx
		cSt.pendingTake = {
			source = "mail",
			itemID = item.itemID,
			expectedQty = att.count,
			ts = (GetTime and GetTime()) or 0,
		}
		orderFlow.env._mailDirty = true
		local ok = pcall(TakeInboxItem, att.mailIdx, att.attachIdx)
		if not ok then
			cSt.pendingTake = nil
			return false, "take_failed"
		end
		orderFlow.notice = string.format("Collecting %dx %s from Mailbox...", att.count, tostring(item.name))
		orderFlow.noticeKind = "info"
		notifyOrderFlow()
		return true
	end

	function OrderFlow.IsCollectAllActive()
		local cSt = orderFlow.stages.collect
		return (cSt and cSt.collectAll and cSt.collectAll.active == true) and true or false
	end

	function OrderFlow.GetCollectAllMode()
		local cSt = orderFlow.stages.collect
		local ca = cSt and cSt.collectAll
		if ca and ca.active == true then
			return ca.mode or "all"
		end
		return nil
	end

	function OrderFlow.GetCollectAllSummary()
		syncLiveEnvironmentInternal()
		local cSt = orderFlow.stages.collect
		local activeMode = OrderFlow.GetCollectAllMode()
		local atBank = (orderFlow.env.atBank == true)
		local atMail = (orderFlow.env.atMail == true)
		local src = nil
		if atBank and atMail then
			local cur = cSt and cSt.items and cSt.items[cSt.activeIndex]
			if cur and (cur.source == "bank" or cur.source == "mail") and hasCollectableForSource(cur.source) then
				src = cur.source
			elseif hasCollectableForSource("bank") then
				src = "bank"
			elseif hasCollectableForSource("mail") then
				src = "mail"
			elseif cur and (cur.source == "bank" or cur.source == "mail") then
				src = cur.source
			else
				src = "bank"
			end
		elseif atBank then
			src = "bank"
		elseif atMail then
			src = "mail"
		end
		local itemCount, unitCount = 0, 0
		if src and cSt then
			for _, it in ipairs(cSt.items or {}) do
				if it and it.source == src and (it.remaining or 0) > 0
					and it.status ~= "done" and it.status ~= "skipped" then
					local hasSlot = false
					if src == "bank" then
						local slots = it.itemID and orderFlow.liveBankSlots[it.itemID] or nil
						local unlocked = false
						for _, e in ipairs(slots or {}) do
							if not e.locked and (e.count or 0) > 0 then unlocked = true; break end
						end
						hasSlot = ((it.availableHere or 0) > 0) or unlocked
					else
						local atts = it.itemID and orderFlow.liveMailSlots[it.itemID] or nil
						hasSlot = ((it.availableHere or 0) > 0) or (atts ~= nil and #atts > 0)
					end
					if hasSlot then
						itemCount = itemCount + 1
						unitCount = unitCount + (it.remaining or 0)
					end
				end
			end
		end
		return {
			source = src,
			itemCount = itemCount,
			unitCount = unitCount,
			activeMode = activeMode,
		}
	end

	function OrderFlow.HasCollectableAtCurrentSource()
		syncLiveEnvironmentInternal()
		if orderFlow.env.atBank and hasCollectableForSource("bank") then
			return true
		end
		if orderFlow.env.atMail and hasCollectableForSource("mail") then
			return true
		end
		return false
	end

	function OrderFlow.StopCollectAll(reason)
		local cSt = orderFlow.stages.collect
		local ca = cSt and cSt.collectAll
		local wasActive = (ca and ca.active == true) and true or false
		local mode = (ca and ca.mode) or "all"
		local targetItem = ca and ca.targetItem or nil
		local targetName = ca and (ca.targetName or (targetItem and targetItem.name)) or "item"
		local src = ca and ca.source or nil
		local count = ca and (ca.collectedCount or 0) or 0
		if ca then
			ca.active = false
			ca.stepScheduled = false
		end
		collectAllSerial = collectAllSerial + 1
		if cSt then
			cSt.collectAll = nil
		end
		if orderFlow._setCollectActionListening then
			orderFlow._setCollectActionListening(false)
		end
		if not wasActive then
			return false
		end
		local srcLabel = (src == "bank") and "Bank" or ((src == "mail") and "Mailbox" or "container")
		if reason == "done" then
			if mode == "item" then
				if targetItem and (targetItem.remaining or 0) <= 0 then
					orderFlow.notice = string.format("Collected all needed %s from %s!", tostring(targetName), srcLabel)
					orderFlow.noticeKind = "positive"
				elseif count > 0 then
					orderFlow.notice = string.format("Collected available %s (%d/%d) from %s.",
						tostring(targetName), (targetItem and targetItem.collected) or count, (targetItem and targetItem.needed) or count, srcLabel)
					orderFlow.noticeKind = "info"
				else
					orderFlow.notice = string.format("No matching %s found at %s.", tostring(targetName), srcLabel)
					orderFlow.noticeKind = "warning"
				end
			elseif count > 0 then
				local hasPendingSrc = src and hasPendingForSource(src) or false
				local mailOverflow = 0
				if src == "mail" and _G.GetInboxNumItems then
					local okM, cnt, tot = pcall(_G.GetInboxNumItems)
					if okM then
						mailOverflow = math.max(0, (safeNumber(tot) or 0) - (safeNumber(cnt) or 0))
					end
				end
				if mailOverflow > 0 and hasPendingSrc then
					orderFlow.notice = string.format("Collected %d item(s) from Mailbox (%d more mail in inbox - close/reopen to load more).", count, mailOverflow)
					orderFlow.noticeKind = "warning"
				elseif hasPendingSrc then
					orderFlow.notice = string.format("Collected %d item(s) from %s (some needed items still pending).", count, srcLabel)
					orderFlow.noticeKind = "info"
				else
					orderFlow.notice = "Collected all needed items from " .. srcLabel .. "!"
					orderFlow.noticeKind = "positive"
				end
			else
				orderFlow.notice = "No matching pending items found at " .. srcLabel .. "."
				orderFlow.noticeKind = "warning"
			end
			if count > 0 and ns.Sounds and ns.Sounds.OnCollectAllDone then
				ns.Sounds.OnCollectAllDone(count)
			end
		elseif reason == "user_stop" then
			orderFlow.notice = (mode == "item")
				and ("Stopped collecting " .. tostring(targetName) .. ".")
				or "Stopped Collect All."
			orderFlow.noticeKind = "info"
		elseif reason == "bank_closed" then
			orderFlow.notice = "Stopped Collect All - Bank closed."
			orderFlow.noticeKind = "warning"
		elseif reason == "mail_closed" then
			orderFlow.notice = "Stopped Collect All - Mailbox closed."
			orderFlow.noticeKind = "warning"
		elseif reason == "action_blocked" then
			orderFlow.notice = "Collect All stopped - hardware action blocked. Click item button manually."
			orderFlow.noticeKind = "warning"
		elseif reason == "timeout" then
			orderFlow.notice = "Collect All paused - waiting on server timed out. Click Collect All to retry."
			orderFlow.noticeKind = "warning"
		elseif reason == "mail_helper_active" then
			orderFlow.notice = "Mail Helper is currently looting - wait or click Stop first."
			orderFlow.noticeKind = "info"
		elseif reason == "not_in_bank" or reason == "not_in_mail" then
			orderFlow.notice = tostring(targetName) .. " was not found in " .. srcLabel .. "."
			orderFlow.noticeKind = "warning"
		elseif reason == "bags_full" then
			if not orderFlow.notice or orderFlow.notice == "" then
				orderFlow.notice = "Bags full - free 1 slot before collecting."
			end
			orderFlow.noticeKind = "warning"
		elseif reason == "withdraw_failed" or reason == "split_failed" then
			orderFlow.notice = "Stopped Collect All - bank withdrawal failed."
			orderFlow.noticeKind = "warning"
		elseif reason == "take_failed" then
			orderFlow.notice = "Stopped Collect All - mail collection failed."
			orderFlow.noticeKind = "warning"
		elseif reason == "no_api" then
			orderFlow.notice = "Stopped Collect All - container API unavailable."
			orderFlow.noticeKind = "warning"
		elseif type(reason) == "string" and reason ~= "" then
			orderFlow.notice = reason
			orderFlow.noticeKind = "info"
		end
		if src == "mail" and orderFlow.env.atMail and reason ~= "mail_closed" then
			orderFlow.env._mailDirty = false
			OrderFlow.ScanOpenMailbox()
			if type(app.QueueMailboxScan) == "function" then
				pcall(app.QueueMailboxScan, "settled")
			end
		end
		if type(app.flushDeferredMailBagResync) == "function" then
			pcall(app.flushDeferredMailBagResync, { skipOrderFlowNotify = true })
		end
		notifyOrderFlow()
		return true
	end

	function OrderFlow.PauseMailCollect()
		local stopped = OrderFlow.StopCollectAll("mail_helper_active")
		local cSt = orderFlow.stages and orderFlow.stages.collect
		if cSt and cSt.pendingTake and cSt.pendingTake.source == "mail" then
			cSt.pendingTake = nil
			stopped = true
		end
		return stopped
	end

	function OrderFlow.OnActionBlocked(addonArg, funcName)
		local cSt = orderFlow.stages.collect
		if cSt and cSt.collectAll and cSt.collectAll.active and isCollectActionBlocked(addonArg, funcName) then
			cSt.pendingTake = nil
			OrderFlow.StopCollectAll("action_blocked")
			return true
		end
		return false
	end

	armCollectAllWatchdog = function(serial, takeToken)
		if not (C_Timer and type(C_Timer.After) == "function") then return end
		local arming = true
		C_Timer.After(4.0, function()
			if arming then return end
			local cSt = orderFlow.stages.collect
			local ca = cSt and cSt.collectAll
			if ca and ca.active and ca.serial == serial and cSt.pendingTake == takeToken then
				cSt.pendingTake = nil
				OrderFlow.StopCollectAll("timeout")
			end
		end)
		arming = false
	end

	scheduleNextCollectAllStep = function(serial)
		local cSt = orderFlow.stages.collect
		local ca = cSt and cSt.collectAll
		if not (ca and ca.active and ca.serial == serial) then return end
		if ca.stepScheduled then return end
		if C_Timer and type(C_Timer.After) == "function" then
			ca.stepScheduled = true
			C_Timer.After(0.02, function()
				local curCSt = orderFlow.stages.collect
				local curCa = curCSt and curCSt.collectAll
				if not (curCa and curCa.active and curCa.serial == serial) then return end
				curCa.stepScheduled = false
				stepCollectAllInternal(serial)
			end)
		else
			ca.stepScheduled = false
			stepCollectAllInternal(serial)
		end
	end

	stepCollectAllInternal = function(serial)
		local cSt = orderFlow.stages.collect
		local ca = cSt and cSt.collectAll
		if not (ca and ca.active and ca.serial == serial) then
			return false, "inactive"
		end
		syncLiveEnvironmentInternal()
		local src = ca.source
		if src == "bank" and not orderFlow.env.atBank then
			OrderFlow.StopCollectAll("bank_closed")
			return false, "bank_closed"
		elseif src == "mail" and not orderFlow.env.atMail then
			OrderFlow.StopCollectAll("mail_closed")
			return false, "mail_closed"
		end
		if src == "mail" and ns.MailHelper and type(ns.MailHelper.IsActive) == "function" and ns.MailHelper.IsActive() then
			OrderFlow.StopCollectAll("mail_helper_active")
			return false, "mail_helper_active"
		end
		if cSt.pendingTake ~= nil then
			return false, "pending"
		end

		if ca.mode == "item" and ca.targetItem then
			local targetIdx = nil
			for idx, it in ipairs(cSt.items or {}) do
				if it == ca.targetItem then
					targetIdx = idx
					break
				end
			end
			if not targetIdx or (ca.targetItem.remaining or 0) <= 0
				or ca.targetItem.status == "done" or ca.targetItem.status == "skipped" then
				local finishedCount = ca.collectedCount or 0
				OrderFlow.StopCollectAll("done")
				return finishedCount > 0, finishedCount > 0 and "done" or "already_done"
			end
			cSt.activeIndex = targetIdx
			local ok, err
			if src == "bank" then
				ok, err = OrderFlow.WithdrawFromBank(targetIdx)
			else
				ok, err = OrderFlow.CollectFromMail(targetIdx)
			end
			if ok then
				if cSt.pendingTake ~= nil then
					armCollectAllWatchdog(serial, cSt.pendingTake)
				end
				return true
			elseif err == "not_in_bank" or err == "not_in_mail" then
				if (ca.collectedCount or 0) > 0 then
					OrderFlow.StopCollectAll("done")
					return true, "done"
				end
				OrderFlow.StopCollectAll(err)
				return false, err
			else
				OrderFlow.StopCollectAll(err or "failed")
				return false, err or "failed"
			end
		end

		local maxSteps = math.max(1, #(cSt.items or {})) + 2
		for _ = 1, maxSteps do
			if not (cSt.collectAll == ca and ca.active and ca.serial == serial) then
				return false, "inactive"
			end
			local nextIdx, nextItem = nil, nil
			for idx, it in ipairs(cSt.items or {}) do
				if it and it.source == src and (it.remaining or 0) > 0
					and it.status ~= "done" and it.status ~= "skipped"
					and not (ca.skippedIdx and ca.skippedIdx[idx])
					and not (ca.skippedItems and ca.skippedItems[it]) then
					nextIdx = idx
					nextItem = it
					break
				end
			end
			if not nextIdx then
				local finishedCount = ca.collectedCount or 0
				OrderFlow.StopCollectAll("done")
				return finishedCount > 0, finishedCount > 0 and "done" or "nothing_to_collect"
			end

			local ok, err
			if src == "bank" then
				ok, err = OrderFlow.WithdrawFromBank(nextIdx)
			else
				ok, err = OrderFlow.CollectFromMail(nextIdx)
			end

			if ok then
				if cSt.pendingTake ~= nil then
					armCollectAllWatchdog(serial, cSt.pendingTake)
				end
				return true
			elseif err == "not_in_bank" or err == "not_in_mail" or err == "already_done" then
				ca.skippedIdx[nextIdx] = true
				ca.skippedItems[nextItem] = true
			else
				OrderFlow.StopCollectAll(err or "failed")
				return false, err or "failed"
			end
		end

		local finishedCount = ca.collectedCount or 0
		OrderFlow.StopCollectAll("done")
		return finishedCount > 0, "done"
	end

	function OrderFlow.CollectAllForItem(index)
		local cSt = orderFlow.stages.collect
		local idx = index or (cSt and cSt.activeIndex)
		local item = cSt and cSt.items and cSt.items[idx]
		if not item then return false, "no_item" end
		if item.source ~= "bank" and item.source ~= "mail" then
			return false, "not_collectable_source"
		end
		syncLiveEnvironmentInternal()
		if item.source == "bank" and not orderFlow.env.atBank then
			orderFlow.notice = "Please open Bank to start."
			orderFlow.noticeKind = "warning"
			notifyOrderFlow()
			return false, "bank_closed"
		elseif item.source == "mail" and not orderFlow.env.atMail then
			orderFlow.notice = "Please open Mailbox to start."
			orderFlow.noticeKind = "warning"
			notifyOrderFlow()
			return false, "mail_closed"
		end
		if item.source == "mail" and ns.MailHelper and type(ns.MailHelper.IsActive) == "function" and ns.MailHelper.IsActive() then
			orderFlow.notice = "Mail Helper is currently looting - wait or click Stop first."
			orderFlow.noticeKind = "info"
			notifyOrderFlow()
			return false, "mail_helper_active"
		end
		if (item.remaining or 0) <= 0 or item.status == "done" or item.status == "skipped" then
			return false, "already_done"
		end

		if item.source == "bank" then
			OrderFlow.ScanOpenBank()
		elseif orderFlow.env._mailDirty ~= false or next(orderFlow.liveMailSlots) == nil then
			orderFlow.env._mailDirty = false
			OrderFlow.ScanOpenMailbox()
		end
		sortCollectItems()
		for i, it in ipairs(cSt.items or {}) do
			if it == item then
				cSt.activeIndex = i
				break
			end
		end

		collectAllSerial = collectAllSerial + 1
		local serial = collectAllSerial
		cSt.collectAll = {
			active = true,
			mode = "item",
			targetItem = item,
			targetItemID = item.itemID,
			targetName = item.name,
			source = item.source,
			serial = serial,
			skippedIdx = {},
			skippedItems = {},
			collectedCount = 0,
			stepScheduled = false,
		}
		if orderFlow._setCollectActionListening then
			orderFlow._setCollectActionListening(true)
		end
		return stepCollectAllInternal(serial)
	end

	function OrderFlow.CollectAllAtCurrentSource()
		syncLiveEnvironmentInternal()
		local atBank = (orderFlow.env.atBank == true)
		local atMail = (orderFlow.env.atMail == true)
		if not atBank and not atMail then
			orderFlow.notice = "Please open Bank or Mailbox to collect all."
			orderFlow.noticeKind = "warning"
			notifyOrderFlow()
			return false, "source_closed"
		end

		local cSt = orderFlow.stages.collect
		local src = nil
		if atBank and atMail then
			local cur = cSt.items and cSt.items[cSt.activeIndex]
			if cur and (cur.source == "bank" or cur.source == "mail")
				and hasPendingForSource(cur.source) then
				if hasCollectableForSource(cur.source) then
					src = cur.source
				else
					local other = (cur.source == "bank") and "mail" or "bank"
					src = hasCollectableForSource(other) and other or cur.source
				end
			elseif hasCollectableForSource("bank") then
				src = "bank"
			elseif hasCollectableForSource("mail") then
				src = "mail"
			elseif hasPendingForSource("bank") then
				src = "bank"
			else
				src = "mail"
			end
		elseif atBank then
			src = "bank"
		else
			src = "mail"
		end

		if src == "mail" and ns.MailHelper and type(ns.MailHelper.IsActive) == "function" and ns.MailHelper.IsActive() then
			orderFlow.notice = "Mail Helper is currently looting - wait or click Stop first."
			orderFlow.noticeKind = "info"
			notifyOrderFlow()
			return false, "mail_helper_active"
		end

		if src == "bank" then
			OrderFlow.ScanOpenBank()
		elseif orderFlow.env._mailDirty ~= false or next(orderFlow.liveMailSlots) == nil then
			orderFlow.env._mailDirty = false
			OrderFlow.ScanOpenMailbox()
		end
		sortCollectItems()
		selectNextPendingCollectInternal(1, src)

		collectAllSerial = collectAllSerial + 1
		local serial = collectAllSerial
		cSt.collectAll = {
			active = true,
			mode = "all",
			targetItem = nil,
			source = src,
			serial = serial,
			skippedIdx = {},
			skippedItems = {},
			collectedCount = 0,
			stepScheduled = false,
		}
		if orderFlow._setCollectActionListening then
			orderFlow._setCollectActionListening(true)
		end
		return stepCollectAllInternal(serial)
	end

	function OrderFlow.RefreshCollectForCurrentChar(opts)
		opts = type(opts) == "table" and opts or {}
		local cSt = orderFlow.stages and orderFlow.stages.collect
		if not cSt then return false, "no_state" end

		if cSt.pendingTake and opts.force ~= true then
			return false, "take_in_flight"
		end

		if OrderFlow.IsCollectAllActive and OrderFlow.IsCollectAllActive() then
			OrderFlow.StopCollectAll("user_stop")
		end
		cSt.pendingTake = nil
		cSt._recentCloseGrace = nil

		syncLiveEnvironmentInternal()
		local atBank = (orderFlow.env.atBank == true)
		local atMail = (orderFlow.env.atMail == true)

		if opts.skipLiveScan ~= true then
			app.bagsDirty = true
			app.bagCountsDirty = true
			if ns.AHSellTab and type(ns.AHSellTab.MarkBagsDirty) == "function" then
				ns.AHSellTab.MarkBagsDirty()
			end
			if type(app.scanBags) == "function" then
				pcall(app.scanBags)
			end
			if ns.Analytics and ns.Analytics.Inventory and type(ns.Analytics.Inventory.ScanCurrentChar) == "function" then
				pcall(ns.Analytics.Inventory.ScanCurrentChar, { skipGear = true })
			end
		end

		local mailOverflow = 0
		if atMail then
			if _G.GetInboxNumItems then
				local okM, cnt, tot = pcall(_G.GetInboxNumItems)
				if okM then
					mailOverflow = math.max(0, (safeNumber(tot) or 0) - (safeNumber(cnt) or 0))
				end
			end
			if opts.skipLiveScan ~= true then
				local capture = ns.Analytics and ns.Analytics.Capture
				local mailSnap = nil
				if capture and type(capture.ScanMailboxSnapshot) == "function" then
					local okS, snap = pcall(capture.ScanMailboxSnapshot, true)
					if okS and type(snap) == "table" then mailSnap = snap end
				end
				if type(mailSnap) ~= "table" and type(app.readMailboxOwnership) == "function" then
					local okR, fallbackSnap = pcall(app.readMailboxOwnership, true, false)
					if okR and type(fallbackSnap) == "table" then mailSnap = fallbackSnap end
				end
				if type(mailSnap) == "table" and type(app.CommitMailboxSnapshot) == "function" then
					pcall(app.CommitMailboxSnapshot, mailSnap)
				end
			end
		end

		if atBank and opts.skipLiveScan ~= true and type(app.scanBank) == "function" then
			pcall(app.scanBank)
		end

		app.ownershipRev = (app.ownershipRev or 0) + 1
		app._cachedOwnedCounts = nil
		app._cachedOwnedCountsByID = nil
		if type(app.invalidateRecipeStats) == "function" then
			app.invalidateRecipeStats("ownership")
		end
		bumpOwnershipRev()

		local ownershipFn = (type(opts.ownershipProvider) == "function" and opts.ownershipProvider)
			or (type(app.getItemOwnershipBreakdown) == "function" and app.getItemOwnershipBreakdown)
			or defaultOwnershipProvider

		local groups, groupOrder, skippedRows = {}, {}, {}
		for _, it in ipairs(cSt.items or {}) do
			if it.status == "skipped" then
				skippedRows[#skippedRows + 1] = it
			else
				local k = (it.itemID and it.itemID > 0) and it.itemID or (type(it.name) == "string" and it.name:lower())
				local g = k and groups[k]
				if not g and k then
					g = {
						key = k,
						itemID = it.itemID,
						name = it.name,
						itemLink = it.itemLink,
						minOrder = it._order or 999999,
						totalNeeded = 0,
						alreadyCollected = 0,
						fallbackSource = nil,
						fallbackAltOwners = nil,
						fallbackAltLabel = nil,
						purchasedFromAH = false,
						ahAddedQty = 0,
						ahTransitSettled = 0,
						hasCreatedByAH = false,
						hasBaseOwned = false,
						provenance = {},
					}
					groups[k] = g
					groupOrder[#groupOrder + 1] = g
				end
				if g then
					g.minOrder = math.min(g.minOrder, it._order or 999999)
					g.totalNeeded = g.totalNeeded + math.max(0, tonumber(it.needed) or 0)
					g.alreadyCollected = g.alreadyCollected + math.max(0, tonumber(it.collected) or 0)
					if not g.itemLink and it.itemLink then g.itemLink = it.itemLink end
					if it._createdByAH == true then
						g.hasCreatedByAH = true
					else
						g.hasBaseOwned = true
					end
					if it.purchasedFromAH then
						g.purchasedFromAH = true
						if it.source == "mail" or it.source == "bags" then
							local ahAdd = tonumber(it._ahAddedQty) or (it._createdByAH and tonumber(it.needed)) or tonumber(it.needed) or 0
							g.ahAddedQty = g.ahAddedQty + math.max(0, math.min(tonumber(it.needed) or 0, ahAdd))
							if it.source == "mail" then
								local rowSet = math.max(0, math.min(tonumber(it.remaining) or 0, tonumber(it._ahTransitSettled) or 0))
								g.ahTransitSettled = g.ahTransitSettled + rowSet
							end
						end
					end
					if (it.remaining or 0) > 0 and not g.fallbackSource and it.source ~= "bags" then
						g.fallbackSource = it.source
						if it.source == "alt" then
							g.fallbackAltOwners = it.altOwners
							g.fallbackAltLabel = it.altLabel
						end
					end
					for _, p in ipairs(it.provenance or {}) do
						if type(p) == "table" then
							mergeProvenanceEntry(
								g.provenance,
								p.qty or (tonumber(it.needed) or 1),
								p.subCraftName,
								p.targetName or orderFlow.title or "Shopping List",
								p.sourceKind or "shopping",
								p.sourceLabel or "Shopping",
								p.subCraftItemID,
								p.targetItemID,
								p.subCraftProf
							)
						end
					end
				end
			end
		end

		table.sort(groupOrder, function(a, b) return a.minOrder < b.minOrder end)

		local newItems = {}
		local seq = 0
		local ownOpts = (type(orderFlow.includeAlts) == "boolean") and { includeAlts = orderFlow.includeAlts } or nil
		for _, g in ipairs(groupOrder) do
			local okO, owned = pcall(ownershipFn, g.itemID, g.name, ownOpts)
			owned = (okO and type(owned) == "table") and owned or { bags = getLiveBagCount(g.itemID), bank = 0, mail = 0, alts = {} }
			local bagsHave = math.max(0, math.floor((tonumber(owned.bags) or 0) + 0.5))
			local mailHave = math.max(0, math.floor((tonumber(owned.mail) or 0) + 0.5))
			local bankHave = math.max(0, math.floor((tonumber(owned.bank) or 0) + 0.5))
			local idStr = tostring(g.itemID or g.name or "item")

			local inBagsDone
			if opts.charSwitched == true then
				inBagsDone = math.min(g.totalNeeded, bagsHave)
			else
				inBagsDone = math.min(g.totalNeeded, math.max(g.alreadyCollected, bagsHave))
			end
			local rem = math.max(0, g.totalNeeded - inBagsDone)
			local pureCreatedByAH = (g.hasCreatedByAH and not g.hasBaseOwned) and true or nil
			local baseOwnedQty = math.max(0, g.totalNeeded - (g.ahAddedQty or 0))
			local bagsAhQty = math.min(g.ahAddedQty or 0, math.max(0, inBagsDone - baseOwnedQty))
			local remAhAdded = math.min(rem, math.max(0, (g.ahAddedQty or 0) - bagsAhQty))
			local remAhSettled = math.min(rem, g.ahTransitSettled or 0)

			if inBagsDone > 0 then
				seq = seq + 1
				newItems[#newItems + 1] = {
					_order = seq,
					key = idStr .. ":bags",
					itemID = g.itemID,
					name = g.name,
					itemLink = g.itemLink,
					source = "bags",
					needed = inBagsDone,
					collected = inBagsDone,
					remaining = 0,
					altOwners = {},
					altLabel = nil,
					availableHere = inBagsDone,
					status = "done",
					purchasedFromAH = (bagsAhQty > 0 or pureCreatedByAH) and true or nil,
					_createdByAH = pureCreatedByAH,
					_ahAddedQty = (bagsAhQty > 0) and bagsAhQty or nil,
					provenance = cloneProvenanceList(g.provenance, inBagsDone, g.totalNeeded),
				}
			end

			local useMail = math.min(rem, mailHave)
			if useMail > 0 then
				local addAH = math.min(useMail, remAhAdded)
				remAhAdded = math.max(0, remAhAdded - addAH)
				local setAH = (g.purchasedFromAH or addAH > 0) and math.min(useMail, remAhSettled) or 0
				if setAH > 0 then remAhSettled = math.max(0, remAhSettled - setAH) end
				seq = seq + 1
				newItems[#newItems + 1] = {
					_order = seq,
					key = idStr .. ":mail",
					itemID = g.itemID,
					name = g.name,
					itemLink = g.itemLink,
					source = "mail",
					needed = useMail,
					collected = 0,
					remaining = useMail,
					altOwners = {},
					altLabel = nil,
					availableHere = 0,
					status = "pending",
					purchasedFromAH = (g.purchasedFromAH or addAH > 0) and true or nil,
					_createdByAH = pureCreatedByAH,
					_ahAddedQty = (addAH > 0) and addAH or nil,
					_ahTransitSettled = (setAH > 0) and setAH or nil,
					provenance = cloneProvenanceList(g.provenance, useMail, g.totalNeeded),
				}
				rem = rem - useMail
			end

			local useBank = math.min(rem, bankHave)
			if useBank > 0 then
				seq = seq + 1
				newItems[#newItems + 1] = {
					_order = seq,
					key = idStr .. ":bank",
					itemID = g.itemID,
					name = g.name,
					itemLink = g.itemLink,
					source = "bank",
					needed = useBank,
					collected = 0,
					remaining = useBank,
					altOwners = {},
					altLabel = nil,
					availableHere = 0,
					status = "pending",
					provenance = cloneProvenanceList(g.provenance, useBank, g.totalNeeded),
				}
				rem = rem - useBank
			end

			if orderFlow.includeAlts ~= false and rem > 0 and type(owned.alts) == "table" and #owned.alts > 0 then
				local matchedAlts, altParts = {}, {}
				local altStockSum = 0
				for _, a in ipairs(owned.alts) do
					local aq = type(a) == "table" and math.floor((tonumber(a.qty) or 0) + 0.5) or 0
					if aq > 0 then
						matchedAlts[#matchedAlts + 1] = { name = tostring(a.name or "Alt"), location = tostring(a.location or "Bags"), qty = aq }
						altParts[#altParts + 1] = string.format("%s (%s %dx)", tostring(a.name or "Alt"), tostring(a.location or "Bags"), aq)
						altStockSum = altStockSum + aq
					end
				end
				if #matchedAlts > 0 and altStockSum > 0 then
					local altTake = math.min(rem, altStockSum)
					seq = seq + 1
					newItems[#newItems + 1] = {
						_order = seq,
						key = idStr .. ":alt",
						itemID = g.itemID,
						name = g.name,
						itemLink = g.itemLink,
						source = "alt",
						needed = altTake,
						collected = 0,
						remaining = altTake,
						altOwners = matchedAlts,
						altLabel = "On Alt: " .. table.concat(altParts, ", "),
						availableHere = 0,
						status = "alt_info",
						provenance = cloneProvenanceList(g.provenance, altTake, g.totalNeeded),
					}
					rem = rem - altTake
				end
			end

			if rem > 0 then
				local keepSrc = g.fallbackSource or "mail"
				local mergedRow = nil
				for idxN = #newItems, 1, -1 do
					local cand = newItems[idxN]
					if cand.itemID == g.itemID and cand.name == g.name and cand.source == keepSrc and cand.mailFromAlt ~= true then
						mergedRow = cand
						break
					end
				end
				if mergedRow then
					local addAH = (keepSrc == "mail") and math.min(rem, remAhAdded) or 0
					if addAH > 0 then
						remAhAdded = math.max(0, remAhAdded - addAH)
						mergedRow._ahAddedQty = (tonumber(mergedRow._ahAddedQty) or 0) + addAH
						mergedRow.purchasedFromAH = true
					end
					local setAH = (keepSrc == "mail" and (g.purchasedFromAH or addAH > 0 or (tonumber(mergedRow._ahAddedQty) or 0) > 0))
						and math.min(rem, remAhSettled) or 0
					if setAH > 0 then
						remAhSettled = math.max(0, remAhSettled - setAH)
						mergedRow._ahTransitSettled = (tonumber(mergedRow._ahTransitSettled) or 0) + setAH
					end
					mergedRow.needed = mergedRow.needed + rem
					mergedRow.remaining = mergedRow.remaining + rem
					mergedRow.provenance = cloneProvenanceList(g.provenance, mergedRow.needed, g.totalNeeded)
				else
					local addAH = (keepSrc == "mail") and math.min(rem, remAhAdded) or 0
					if addAH > 0 then remAhAdded = math.max(0, remAhAdded - addAH) end
					local setAH = (keepSrc == "mail" and (g.purchasedFromAH or addAH > 0)) and math.min(rem, remAhSettled) or 0
					if setAH > 0 then remAhSettled = math.max(0, remAhSettled - setAH) end
					seq = seq + 1
					newItems[#newItems + 1] = {
						_order = seq,
						key = idStr .. ":" .. keepSrc,
						itemID = g.itemID,
						name = g.name,
						itemLink = g.itemLink,
						source = keepSrc,
						needed = rem,
						collected = 0,
						remaining = rem,
						altOwners = (keepSrc == "alt" and g.fallbackAltOwners) or {},
						altLabel = (keepSrc == "alt" and g.fallbackAltLabel) or nil,
						availableHere = 0,
						status = (keepSrc == "alt") and "alt_info" or "pending",
						purchasedFromAH = (keepSrc == "mail" and (g.purchasedFromAH or addAH > 0)) and true or nil,
						_createdByAH = (keepSrc == "mail" and pureCreatedByAH) or nil,
						_ahAddedQty = (keepSrc == "mail" and addAH > 0) and addAH or nil,
						_ahTransitSettled = (keepSrc == "mail" and setAH > 0) and setAH or nil,
						provenance = cloneProvenanceList(g.provenance, rem, g.totalNeeded),
					}
				end
			end
		end

		for _, sk in ipairs(skippedRows) do
			seq = seq + 1
			sk._order = seq
			newItems[#newItems + 1] = sk
		end

		cSt.items = newItems
		orderFlow.ownerCharKey = (app and app.charKey) or orderFlow.ownerCharKey
		cSt.baselineBagQty = {}
		for _, it in ipairs(cSt.items) do
			if it.itemID and it.itemID > 0 then
				cSt.baselineBagQty[it.itemID] = getLiveBagCount(it.itemID)
			end
		end

		if atBank then OrderFlow.ScanOpenBank() end
		if atMail then OrderFlow.ScanOpenMailbox() end
		sortCollectItems()
		selectNextPendingCollectInternal(1, nil)

		local crSt = orderFlow.stages.craft
		for _, t in ipairs((crSt and crSt.tasks) or {}) do
			t._readiness = OrderFlow.ComputeTaskReadiness(t)
		end
		local slSt = orderFlow.stages.sell
		applySellableBagCounts(slSt and slSt.items)

		local sum = OrderFlow.GetCollectAllSummary()
		if type(sum) == "table" then sum.mailOverflow = mailOverflow end
		local cStats = OrderFlow.GetStageStats("collect")
		if opts.silent ~= true then
			if cStats.complete then
				orderFlow.notice = "Refreshed - all owned items are ready in your bags!"
				orderFlow.noticeKind = "positive"
			elseif mailOverflow > 0 then
				orderFlow.notice = string.format("Refreshed - %d item(s) ready in Mailbox (%d more mail behind 50-mail cap).", sum.itemCount or 0, mailOverflow)
				orderFlow.noticeKind = "warning"
			elseif sum.source and (sum.itemCount or 0) > 0 then
				local lbl = (sum.source == "bank") and "Bank" or "Mailbox"
				orderFlow.notice = string.format("Refreshed - %d item(s) (%dx) ready in %s.", sum.itemCount, sum.unitCount or 0, lbl)
				orderFlow.noticeKind = "positive"
			elseif not atBank and not atMail then
				orderFlow.notice = "Refreshed bags (Bank & Mail closed - cached snapshots kept)."
				orderFlow.noticeKind = "info"
			else
				local lbl = atBank and "Bank" or "Mailbox"
				orderFlow.notice = string.format("Refreshed - no pending items found in open %s.", lbl)
				orderFlow.noticeKind = "warning"
			end
		end
		if opts.skipNotify ~= true then
			notifyOrderFlow(opts.skipSave == true)
		end
		return true, sum
	end

	local function removeAHItemAdjustIndices(ah, removedIdx)
		table.remove(ah.items, removedIdx)
		if ah.directBuy and type(ah.directBuy.index) == "number" then
			if ah.directBuy.index > removedIdx then
				ah.directBuy.index = ah.directBuy.index - 1
			elseif ah.directBuy.index == removedIdx then
				ah.directBuy = nil
			end
		end
		if ah.pendingExternalBid and type(ah.pendingExternalBid.index) == "number" then
			if ah.pendingExternalBid.index > removedIdx then
				ah.pendingExternalBid.index = ah.pendingExternalBid.index - 1
			elseif ah.pendingExternalBid.index == removedIdx then
				ah.pendingExternalBid = nil
			end
		end
		if ah.pendingExternal and type(ah.pendingExternal.index) == "number" then
			if ah.pendingExternal.index > removedIdx then
				ah.pendingExternal.index = ah.pendingExternal.index - 1
			elseif ah.pendingExternal.index == removedIdx then
				ah.pendingExternal.index = nil
			end
		end
	end

	function OrderFlow.MoveAHItemToVendor(index)
		local ah = orderFlow.stages and orderFlow.stages.ah
		local vSt = orderFlow.stages and orderFlow.stages.vendor
		if not (ah and vSt) then return false, "no_state" end
		local idx = index or ah.activeIndex
		local item = ah.items[idx]
		if not item or (item.remaining or 0) <= 0 or item.status == "done" or item.status == "skipped" then
			return false, "no_pending_item"
		end
		if ah.directBuy and ah.directBuy.index == idx and CartBuyer.CancelDirectBuy then
			CartBuyer.CancelDirectBuy(nil, { silent = true, cancelServer = true })
		end
		local moveQty = math.max(1, math.floor(tonumber(item.remaining) or 1))
		local prevNeeded = math.max(moveQty, math.floor(tonumber(item.needed) or moveQty))
		local movedProv = cloneProvenanceList(item.provenance, moveQty, prevNeeded)
		local choice = (type(ns.GetVendorVsAHChoice) == "function") and ns.GetVendorVsAHChoice(item.itemID) or nil
		local vPrice = (choice and choice.vendorUnit) or item.vendorUnitPrice or 0
		local existingV = nil
		for _, vit in ipairs(vSt.items) do
			if vit.status ~= "skipped" and ((item.itemID and vit.itemID == item.itemID) or (item.name and vit.name == item.name)) then
				existingV = vit
				break
			end
		end
		if existingV then
			existingV.needed = (existingV.needed or 0) + moveQty
			existingV.remaining = (existingV.remaining or 0) + moveQty
			if vPrice > 0 then
				existingV.unitPrice = vPrice
			end
			existingV.totalPrice = (existingV.unitPrice or 0) * (existingV.remaining or 0)
			if existingV.remaining > 0 and existingV.status == "done" then
				existingV.status = "pending"
			end
			for _, p in ipairs(movedProv) do
				existingV.provenance = existingV.provenance or {}
				mergeProvenanceEntry(existingV.provenance, p.qty or moveQty, p.subCraftName, p.targetName, p.sourceKind, p.sourceLabel, p.subCraftItemID, p.targetItemID, p.subCraftProf)
			end
		else
			local hint, npcID = OrderFlow.LookupVendorHint(item.itemID)
			vSt.items[#vSt.items + 1] = {
				itemID = item.itemID,
				name = item.name,
				needed = moveQty,
				bought = 0,
				remaining = moveQty,
				unitPrice = vPrice,
				liveUnit = nil,
				totalPrice = vPrice * moveQty,
				inStockHere = false,
				merchantSlot = nil,
				maxStack = nil,
				stackCount = 1,
				numAvailable = -1,
				hasExtendedCost = false,
				vendorHint = hint,
				vendorNpcID = npcID,
				status = "pending",
				provenance = movedProv,
			}
			if item.itemID and item.itemID > 0 and vSt.baselineBagQty and vSt.baselineBagQty[item.itemID] == nil then
				vSt.baselineBagQty[item.itemID] = getLiveBagCount(item.itemID)
			end
		end
		if (item.bought or 0) > 0 then
			item.needed = item.bought
			item.remaining = 0
			item.totalPrice = 0
			item.status = "done"
			item.provenance = cloneProvenanceList(item.provenance, item.bought, prevNeeded)
			item.vendorCheaperAlert = nil
			item.vendorOverpayCopper = nil
		else
			removeAHItemAdjustIndices(ah, idx)
		end
		local nextIdx = selectNextPendingAH(1)
		if nextIdx then
			ah.activeIndex = nextIdx
		elseif #ah.items > 0 then
			ah.activeIndex = math.min(#ah.items, math.max(1, idx))
		else
			ah.activeIndex = 1
		end
		if orderFlow.env and orderFlow.env.atVendor and OrderFlow.ScanOpenVendor then
			OrderFlow.ScanOpenVendor()
		end
		local priceTxt = (vPrice > 0) and (" at " .. ns.FormatMoneyCompact(vPrice) .. " ea") or ""
		orderFlow.notice = string.format("Moved %dx %s to Stage 3 (Vendor)%s.", moveQty, tostring(item.name or "item"), priceTxt)
		orderFlow.noticeKind = "positive"
		notifyOrderFlow()
		return true
	end

	function OrderFlow.RebalanceVendorVsAH(opts)
		opts = type(opts) == "table" and opts or {}
		local ah = orderFlow.stages and orderFlow.stages.ah
		local vSt = orderFlow.stages and orderFlow.stages.vendor
		if not (ah and vSt) or type(ns.GetVendorVsAHChoice) ~= "function" then
			return { movedToAH = 0, movedToVendor = 0 }
		end
		local movedToAH, movedToVendor = 0, 0
		local liveAHByID = type(opts.liveAHByID) == "table" and opts.liveAHByID or nil

		local iV = #vSt.items
		while iV >= 1 do
			local vit = vSt.items[iV]
			if vit and vit.status ~= "done" and vit.status ~= "skipped" and (vit.remaining or 0) > 0 then
				local liveOverride = vit.itemID and liveAHByID and liveAHByID[vit.itemID] or nil
				local choice = ns.GetVendorVsAHChoice(vit.itemID, { liveAHUnit = liveOverride })
				if choice.vendorUnit and choice.vendorUnit > 0 then
					vit.unitPrice = choice.vendorUnit
					vit.totalPrice = choice.vendorUnit * (vit.remaining or 0)
				end
				if choice.route == "ah" and choice.ahUnit and choice.ahUnit > 0
					and choice.vendorUnit and choice.ahUnit < choice.vendorUnit then
					local moveQty = math.max(1, math.floor(tonumber(vit.remaining) or 1))
					local prevNeeded = math.max(moveQty, math.floor(tonumber(vit.needed) or moveQty))
					local movedProv = cloneProvenanceList(vit.provenance, moveQty, prevNeeded)
					local existingAH = nil
					for _, ait in ipairs(ah.items) do
						if ait.status ~= "skipped" and ((vit.itemID and ait.itemID == vit.itemID) or (vit.name and ait.name == vit.name)) then
							existingAH = ait
							break
						end
					end
					if existingAH then
						existingAH.needed = (existingAH.needed or 0) + moveQty
						existingAH.remaining = (existingAH.remaining or 0) + moveQty
						existingAH.targetUnit = existingAH.targetUnit or choice.ahUnit
						existingAH.unitPrice = choice.ahUnit
						existingAH.totalPrice = choice.ahUnit * (existingAH.remaining or 0)
						if existingAH._baseMaxBuyUnit == nil and existingAH.maxBuyUnit and existingAH.maxBuyUnit > 0 then
							existingAH._baseMaxBuyUnit = existingAH.maxBuyUnit
						end
						existingAH.maxBuyUnit = (existingAH._baseMaxBuyUnit and existingAH._baseMaxBuyUnit > 0)
							and math.min(existingAH._baseMaxBuyUnit, choice.vendorUnit) or choice.vendorUnit
						if existingAH.remaining > 0 and existingAH.status == "done" then
							existingAH.status = "pending"
						end
						for _, p in ipairs(movedProv) do
							existingAH.provenance = existingAH.provenance or {}
							mergeProvenanceEntry(existingAH.provenance, p.qty or moveQty, p.subCraftName, p.targetName, p.sourceKind, p.sourceLabel, p.subCraftItemID, p.targetItemID, p.subCraftProf)
						end
					else
						local entry = buildAHEntryFromTerm({
							searchString = vit.name,
							isExact = true,
							quantity = moveQty,
							itemID = vit.itemID,
							unitPrice = choice.ahUnit,
							maxBuyUnit = choice.vendorUnit,
							provenance = movedProv,
						}, orderFlow.title)
						if entry then
							ah.items[#ah.items + 1] = entry
						end
					end
					if (vit.bought or 0) > 0 then
						vit.needed = vit.bought
						vit.remaining = 0
						vit.totalPrice = 0
						vit.status = "done"
						vit.provenance = cloneProvenanceList(vit.provenance, vit.bought, prevNeeded)
					else
						table.remove(vSt.items, iV)
					end
					movedToAH = movedToAH + 1
				end
			end
			iV = iV - 1
		end

		local iA = #ah.items
		while iA >= 1 do
			local ait = ah.items[iA]
			if ait and ait.status ~= "done" and ait.status ~= "skipped" and (ait.remaining or 0) > 0 then
				local liveOverride = ait.itemID and liveAHByID and liveAHByID[ait.itemID] or nil
				if not liveOverride and opts.useScannedMarket ~= true and ait.liveUnit and ait.liveUnit > 0 then
					liveOverride = ait.liveUnit
				end
				local choice = ns.GetVendorVsAHChoice(ait.itemID, { liveAHUnit = liveOverride })
				if choice.isVendorItem and choice.route == "vendor" then
					if ah.directBuy and ah.directBuy.index == iA and CartBuyer.CancelDirectBuy then
						CartBuyer.CancelDirectBuy(nil, { silent = true, cancelServer = true })
					end
					local moveQty = math.max(1, math.floor(tonumber(ait.remaining) or 1))
					local prevNeeded = math.max(moveQty, math.floor(tonumber(ait.needed) or moveQty))
					local movedProv = cloneProvenanceList(ait.provenance, moveQty, prevNeeded)
					local vPrice = choice.vendorUnit or 0
					local existingV = nil
					for _, vit in ipairs(vSt.items) do
						if vit.status ~= "skipped" and ((ait.itemID and vit.itemID == ait.itemID) or (ait.name and vit.name == ait.name)) then
							existingV = vit
							break
						end
					end
					if existingV then
						existingV.needed = (existingV.needed or 0) + moveQty
						existingV.remaining = (existingV.remaining or 0) + moveQty
						if vPrice > 0 then existingV.unitPrice = vPrice end
						existingV.totalPrice = (existingV.unitPrice or 0) * (existingV.remaining or 0)
						if existingV.remaining > 0 and existingV.status == "done" then
							existingV.status = "pending"
						end
						for _, p in ipairs(movedProv) do
							existingV.provenance = existingV.provenance or {}
							mergeProvenanceEntry(existingV.provenance, p.qty or moveQty, p.subCraftName, p.targetName, p.sourceKind, p.sourceLabel, p.subCraftItemID, p.targetItemID, p.subCraftProf)
						end
					else
						local hint, npcID = OrderFlow.LookupVendorHint(ait.itemID)
						vSt.items[#vSt.items + 1] = {
							itemID = ait.itemID,
							name = ait.name,
							needed = moveQty,
							bought = 0,
							remaining = moveQty,
							unitPrice = vPrice,
							liveUnit = nil,
							totalPrice = vPrice * moveQty,
							inStockHere = false,
							merchantSlot = nil,
							maxStack = nil,
							stackCount = 1,
							numAvailable = -1,
							hasExtendedCost = false,
							vendorHint = hint,
							vendorNpcID = npcID,
							status = "pending",
							provenance = movedProv,
						}
						if ait.itemID and ait.itemID > 0 and vSt.baselineBagQty and vSt.baselineBagQty[ait.itemID] == nil then
							vSt.baselineBagQty[ait.itemID] = getLiveBagCount(ait.itemID)
						end
					end
					if (ait.bought or 0) > 0 then
						ait.needed = ait.bought
						ait.remaining = 0
						ait.totalPrice = 0
						ait.status = "done"
						ait.provenance = cloneProvenanceList(ait.provenance, ait.bought, prevNeeded)
						ait.vendorCheaperAlert = nil
						ait.vendorOverpayCopper = nil
					else
						removeAHItemAdjustIndices(ah, iA)
					end
					movedToVendor = movedToVendor + 1
				else
					if opts.useScannedMarket == true and choice and choice.ahUnit and choice.ahUnit > 0 then
						if not ait.targetUnit or ait.targetUnit <= 0 then
							ait.targetUnit = choice.ahUnit
						end
						ait.unitPrice = choice.ahUnit
						ait.totalPrice = choice.ahUnit * (ait.remaining or 0)
						ait.liveUnit = choice.ahUnit
					end
					if choice and choice.isVendorItem and choice.vendorUnit and choice.vendorUnit > 0 then
						if ait._baseMaxBuyUnit == nil and ait.maxBuyUnit and ait.maxBuyUnit > 0 then
							ait._baseMaxBuyUnit = ait.maxBuyUnit
						end
						ait.maxBuyUnit = (ait._baseMaxBuyUnit and ait._baseMaxBuyUnit > 0) and math.min(ait._baseMaxBuyUnit, choice.vendorUnit) or choice.vendorUnit
					elseif ait._baseMaxBuyUnit ~= nil then
						ait.maxBuyUnit = ait._baseMaxBuyUnit
					end
					if OrderFlow.EvaluateVendorCheaperAlert then
						OrderFlow.EvaluateVendorCheaperAlert(ait, (choice and choice.ahUnit) or liveOverride or ait.liveUnit or ait.targetUnit)
					end
				end
			end
			iA = iA - 1
		end

		if (movedToAH > 0 or movedToVendor > 0) and orderFlow.env and orderFlow.env.atVendor and OrderFlow.ScanOpenVendor then
			OrderFlow.ScanOpenVendor()
		end
		local nextAH = selectNextPendingAH(1)
		if nextAH then ah.activeIndex = nextAH elseif #ah.items == 0 then ah.activeIndex = 1 end
		local vFound = nil
		for idx, vit in ipairs(vSt.items) do
			if vit.status ~= "done" and vit.status ~= "skipped" and (vit.remaining or 0) > 0 then
				vFound = idx; break
			end
		end
		if vFound then vSt.activeIndex = vFound elseif #vSt.items == 0 then vSt.activeIndex = 1 end
		if opts.skipSave ~= true then
			syncCartBuyerMirror()
			updateStageCompletePrompt()
			scheduleOrderFlowSave()
		end
		return { movedToAH = movedToAH, movedToVendor = movedToVendor }
	end

	function OrderFlow.RefreshAllStages(opts)
		opts = type(opts) == "table" and opts or {}
		if ns.InvalidateVendorDiscountCache then
			ns.InvalidateVendorDiscountCache()
		end
		if OrderFlow.IsCollectAllActive and OrderFlow.IsCollectAllActive() then
			OrderFlow.StopCollectAll("user_stop")
		end
		syncLiveEnvironmentInternal()

		local colOk, colSum = OrderFlow.RefreshCollectForCurrentChar({
			silent = true,
			skipLiveScan = opts.skipLiveScan,
			ownershipProvider = opts.ownershipProvider,
			force = opts.force,
			skipNotify = true,
			skipSave = true,
		})
		local colOverflow = (type(colSum) == "table" and tonumber(colSum.mailOverflow)) or 0
		local colItemCount = (type(colSum) == "table" and tonumber(colSum.itemCount)) or 0

		if orderFlow.env and orderFlow.env.atVendor and opts.skipLiveScan ~= true then
			if type(ns.CaptureMerchantVendorPrices) == "function" then
				pcall(ns.CaptureMerchantVendorPrices)
			end
			if OrderFlow.ScanOpenVendor then
				OrderFlow.ScanOpenVendor()
			end
		end

		local vSt = orderFlow.stages and orderFlow.stages.vendor
		if vSt and type(ns.GetVendorBuyPrice) == "function" then
			for _, vit in ipairs(vSt.items or {}) do
				if vit and vit.status ~= "done" and vit.status ~= "skipped" and (vit.remaining or 0) > 0 and vit.itemID then
					local vp = ns.GetVendorBuyPrice(vit.itemID, ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[vit.itemID], true)
					if vp and vp > 0 then
						vit.unitPrice = vp
						vit.totalPrice = vp * (vit.remaining or 0)
					end
				end
			end
		end

		local reb = OrderFlow.RebalanceVendorVsAH({
			liveAHByID = opts.liveAHByID,
			useScannedMarket = opts.useScannedMarket,
			skipSave = true,
		})

		if not colOk then
			local crSt = orderFlow.stages and orderFlow.stages.craft
			for _, t in ipairs((crSt and crSt.tasks) or {}) do
				t._readiness = OrderFlow.ComputeTaskReadiness(t)
			end
			local slSt = orderFlow.stages and orderFlow.stages.sell
			applySellableBagCounts(slSt and slSt.items)
		end

		local startedAHScan, scanAlreadyActive, scanBusy = false, false, false
		if opts.skipAHScan ~= true then
			local ahOpen, hasModern = MarketScan.IsAHOpen()
			if ahOpen and hasModern then
				local activeQR = MarketScan.GetQuickRefreshState and MarketScan.GetQuickRefreshState("orderflow_refresh") or nil
				if activeQR then
					scanAlreadyActive = true
				else
					local scanIDs, seenScan, keepVendor = {}, {}, {}
					for _, ait in ipairs((orderFlow.stages.ah and orderFlow.stages.ah.items) or {}) do
						if ait and ait.itemID and ait.itemID > 0 and (ait.remaining or 0) > 0 and ait.status ~= "done" and ait.status ~= "skipped" then
							if not seenScan[ait.itemID] then
								seenScan[ait.itemID] = true
								scanIDs[#scanIDs + 1] = ait.itemID
							end
							if ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[ait.itemID] then
								keepVendor[ait.itemID] = true
							end
						end
					end
					for _, vit in ipairs((orderFlow.stages.vendor and orderFlow.stages.vendor.items) or {}) do
						if vit and vit.itemID and vit.itemID > 0 and (vit.remaining or 0) > 0 and vit.status ~= "done" and vit.status ~= "skipped" then
							if not seenScan[vit.itemID] then
								seenScan[vit.itemID] = true
								scanIDs[#scanIDs + 1] = vit.itemID
							end
							keepVendor[vit.itemID] = true
						end
					end
					if #scanIDs > 0 and type(MarketScan.StartScopedQuickRefresh) == "function" then
						local okQR, qrErr = MarketScan.StartScopedQuickRefresh(scanIDs, {
							scopeKey = "orderflow_refresh",
							label = "Trade Strip",
							keepVendorTargets = keepVendor,
							onProgress = function(st)
								if st and st.cancelled then
									orderFlow.notice = "AH price scan cancelled."
									orderFlow.noticeKind = "warning"
								end
								notifyOrderFlow(true)
							end,
							onComplete = function()
								OrderFlow.RefreshAllStages({ skipAHScan = true, skipLiveScan = true, useScannedMarket = true })
							end,
						})
						startedAHScan = (okQR == true)
						if not startedAHScan and qrErr == "busy" then
							scanBusy = true
						end
					end
				end
			end
		end

		local mailWarn = (colOverflow > 0)
			and string.format("Refreshed - %d item(s) ready in Mailbox (%d more mail behind 50-mail cap).", colItemCount, colOverflow)
			or nil
		local parts = {}
		if reb.movedToAH > 0 then
			parts[#parts + 1] = string.format("%d moved Vendor -> AH", reb.movedToAH)
		end
		if reb.movedToVendor > 0 then
			parts[#parts + 1] = string.format("%d moved AH -> Vendor", reb.movedToVendor)
		end
		if startedAHScan or scanAlreadyActive then
			parts[#parts + 1] = "scanning live AH prices..."
		elseif scanBusy then
			parts[#parts + 1] = "AH busy - live AH prices not refreshed"
		end

		if mailWarn then
			orderFlow.notice = mailWarn
			orderFlow.noticeKind = "warning"
		elseif #parts > 0 then
			orderFlow.notice = "Refreshed all stages (" .. table.concat(parts, ", ") .. ")."
			orderFlow.noticeKind = (startedAHScan or scanAlreadyActive) and "info" or (scanBusy and "warning" or "positive")
		else
			local discTxt = ""
			if type(ns.GetEffectiveVendorDiscount) == "function" then
				local _, _, _, lbl = ns.GetEffectiveVendorDiscount()
				if lbl and lbl ~= "Base" then discTxt = " (" .. lbl .. ")" end
			end
			orderFlow.notice = "Refreshed AH, Collect, Vendor" .. discTxt .. " & Craft."
			orderFlow.noticeKind = "positive"
		end

		notifyOrderFlow()
		return true, reb, startedAHScan
	end

	if type(_G.CreateFrame) == "function" then
		local okF, af = pcall(_G.CreateFrame, "Frame")
		if okF and af and type(af.SetScript) == "function" and type(af.RegisterEvent) == "function" then
			af:SetScript("OnEvent", function(_, event, arg1, arg2)
				if event == "ADDON_ACTION_BLOCKED" then
					OrderFlow.OnActionBlocked(arg1, arg2)
				end
			end)
			OrderFlow._collectActionFrame = af
		end
	end
	orderFlow._setCollectActionListening = function(active)
		local af = OrderFlow._collectActionFrame
		if not af then return end
		if active then
			if not af._mmActionBlockedReg and type(af.RegisterEvent) == "function" then
				pcall(af.RegisterEvent, af, "ADDON_ACTION_BLOCKED")
				af._mmActionBlockedReg = true
			end
		elseif af._mmActionBlockedReg and type(af.UnregisterEvent) == "function" then
			pcall(af.UnregisterEvent, af, "ADDON_ACTION_BLOCKED")
			af._mmActionBlockedReg = false
		end
	end

	function OrderFlow.OnAHTransitSettled(itemID, qty)
		local id = safeNumber(itemID)
		local q = math.max(0, math.floor((tonumber(qty) or 0) + 0.5))
		local cSt = orderFlow.stages and orderFlow.stages.collect
		if not (id and id > 0 and q > 0 and cSt and type(cSt.items) == "table") then return 0 end
		local left = q
		local marked = 0
		for _, it in ipairs(cSt.items) do
			if left <= 0 then break end
			if it.itemID == id and it.source == "mail" and it.purchasedFromAH == true and (it.remaining or 0) > 0 then
				local already = math.max(0, tonumber(it._ahTransitSettled) or 0)
				local room = math.max(0, (it.remaining or 0) - already)
				local take = math.min(left, room)
				if take > 0 then
					it._ahTransitSettled = already + take
					left = left - take
					marked = marked + take
				end
			end
		end
		return marked
	end

	function OrderFlow.MarkCollected(index)
		local cSt = orderFlow.stages.collect
		local idx = index or cSt.activeIndex
		local item = cSt.items[idx]
		if not item then return false end
		local remDone = math.max(0, tonumber(item.remaining) or ((item.needed or 0) - (item.collected or 0)))
		item.collected = item.needed
		item.remaining = 0
		item.status = "done"
		if item.source == "mail" and item.purchasedFromAH == true and item.itemID and remDone > 0 then
			local already = math.max(0, tonumber(item._ahTransitSettled) or 0)
			local consume = math.min(remDone, already)
			local remSet = already - consume
			item._ahTransitSettled = (remSet > 0) and remSet or nil
			local unsettled = remDone - consume
			local inv = ns.Analytics and ns.Analytics.Inventory
			if unsettled > 0 and inv and type(inv.ReceiveTransitMail) == "function" and app.charKey and app.charKey ~= "" then
				pcall(inv.ReceiveTransitMail, app.charKey, { [item.itemID] = unsettled }, { fromChar = "Auction House" })
			end
		end
		if item.itemID then
			cSt.baselineBagQty[item.itemID] = getLiveBagCount(item.itemID)
		end
		local pref = (orderFlow.env.atBank and not orderFlow.env.atMail) and "bank" or "mail"
		local nextIdx = selectNextPendingCollectInternal(idx + 1, pref)
		if not nextIdx then
			orderFlow.notice = "All owned items collected!"
			orderFlow.noticeKind = "positive"
		end
		notifyOrderFlow()
		return true
	end

	function OrderFlow.SkipCollectItem(index)
		local cSt = orderFlow.stages.collect
		local idx = index or cSt.activeIndex
		local item = cSt.items[idx]
		if not item then return false end
		item.status = "skipped"
		local pref = (orderFlow.env.atBank and not orderFlow.env.atMail) and "bank" or "mail"
		selectNextPendingCollectInternal(idx + 1, pref)
		notifyOrderFlow()
		return true
	end

	function OrderFlow.SelectCollectItem(index)
		local cSt = orderFlow.stages.collect
		if not index or index < 1 or index > #cSt.items then return end
		cSt.activeIndex = index
		notifyOrderFlow()
	end

	-----------------------------------------------------------------------------------------------
	-- 4.5 Stage 4 (Crafting Task List) API
	-----------------------------------------------------------------------------------------------
	function OrderFlow.GetOpenProfession()
		if ns.IsForeignTradeSkill and ns.IsForeignTradeSkill() then
			return nil, nil
		end
		local profShown = isFrameShownSafe(ProfessionsFrame)
		local tsShown = isFrameShownSafe(TradeSkillFrame)
		local craftShown = isFrameShownSafe(CraftFrame)

		-- Priority 1: Modern C_TradeSkillUI when ProfessionsFrame or TradeSkillFrame is open
		if (profShown or tsShown) and C_TradeSkillUI and C_TradeSkillUI.GetBaseProfessionInfo then
			local ok, info = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
			if ok and tableValue(info) then
				local pk = (safeNumber(info.professionID) and ns.PROF_BY_SKILLLINE and ns.PROF_BY_SKILLLINE[info.professionID])
					or matchProfKeyByName(info.professionName)
				if pk then
					return pk, profShown and "ProfessionsFrame" or "TradeSkillFrame"
				end
			end
		end
		-- Priority 2: Classic TradeSkillFrame
		if tsShown and GetTradeSkillLine then
			local ok, skillName = pcall(GetTradeSkillLine)
			if ok then
				local pk = matchProfKeyByName(skillName)
				if pk then return pk, "TradeSkillFrame" end
			end
		end
		-- Priority 3: Classic CraftFrame (Enchanting / Poisons / Beast Training)
		if craftShown then
			local craftName = nil
			if GetCraftDisplaySkillLine then
				local ok, cname = pcall(GetCraftDisplaySkillLine)
				if ok then craftName = cname end
			end
			local pk = matchProfKeyByName(craftName) or "enchanting"
			return pk, "CraftFrame"
		end
		return nil, nil
	end

	local PROF_OPEN_SPELL_MAP = {
		alchemy        = { spellID = 2259,  fallback = "Alchemy" },
		blacksmithing  = { spellID = 2018,  fallback = "Blacksmithing" },
		enchanting     = { spellID = 7411,  fallback = "Enchanting" },
		engineering    = { spellID = 4036,  fallback = "Engineering" },
		leatherworking = { spellID = 2108,  fallback = "Leatherworking" },
		tailoring      = { spellID = 3908,  fallback = "Tailoring" },
		mining         = { spellID = 2656,  fallback = "Smelting" },
		cooking        = { spellID = 2550,  fallback = "Cooking" },
		firstaid       = { spellID = 3273,  fallback = "First Aid" },
		poisons        = { spellID = 2842,  fallback = "Poisons" },
	}

	local function resolveOpenProfessionSpell(profKey, profName)
		local spec = profKey and PROF_OPEN_SPELL_MAP[profKey] or nil
		local spellID = spec and spec.spellID or nil
		local resolvedName = nil
		if spellID and C_Spell and type(C_Spell.GetSpellName) == "function" then
			local ok, sName = pcall(C_Spell.GetSpellName, spellID)
			if ok and readable(sName) and type(sName) == "string" and sName ~= "" then
				resolvedName = sName
			end
		end
		if (not resolvedName or resolvedName == "") and spellID and type(GetSpellInfo) == "function" then
			local ok, sName = pcall(GetSpellInfo, spellID)
			if ok and readable(sName) and type(sName) == "string" and sName ~= "" then
				resolvedName = sName
			end
		end
		if not resolvedName or resolvedName == "" then
			resolvedName = (spec and spec.fallback) or profName
		end
		return spellID, resolvedName
	end

	function OrderFlow.GetPendingCraftProfession()
		local crSt = orderFlow.stages.craft
		local tasks = crSt.tasks or {}
		local task = tasks[crSt.activeIndex]
		if not task or (task.remainingCrafts or 0) <= 0 or task.status == "done" or task.status == "skipped" then
			local idx = selectNextPendingCraftInternal(1, nil)
			task = idx and tasks[idx] or nil
		end
		if not task or (task.remainingCrafts or 0) <= 0 or task.status == "done" or task.status == "skipped" then
			return nil
		end
		local openKey = OrderFlow.GetOpenProfession()
		orderFlow.env.openProfKey = openKey
		if openKey == task.profKey then
			return nil
		end
		local profKey = task.profKey
		local _, defName = resolveProfMeta(profKey)
		local profName = (type(task.profName) == "string" and task.profName ~= "") and task.profName or defName
		local spellID, spellName = resolveOpenProfessionSpell(profKey, profName)
		return {
			profKey = profKey,
			profName = profName,
			spellID = spellID,
			spellName = spellName,
		}
	end

	function OrderFlow.ComputeTaskReadiness(task)
		if type(task) ~= "table" then
			return { matsReadyCount = 0, totalReagents = 0, canCraftNow = 0, reagentsWithStock = {} }
		end
		local rev = orderFlow.ownershipRev or 0
		local remCrafts = math.max(0, tonumber(task.remainingCrafts) or 0)
		local cache = task._readinessCache
		if cache and cache.rev == rev and cache.rem == remCrafts and cache.data then
			return cache.data
		end
		local reagents = task.reagents or {}
		local result
		if #reagents == 0 then
			result = {
				matsReadyCount = 0,
				totalReagents = 0,
				canCraftNow = remCrafts,
				reagentsWithStock = {},
			}
		else
			local matsReadyCount = 0
			local minCrafts = math.huge
			local withStock = {}
			for _, r in ipairs(reagents) do
				local have = (r.itemID and r.itemID > 0) and getLiveBagCount(r.itemID) or 0
				local needPer = math.max(1, tonumber(r.qtyPerCraft) or 1)
				local needTotal = needPer * remCrafts
				local craftsPossible = math.floor(have / needPer)
				local ready = (have >= needPer)
				if ready then matsReadyCount = matsReadyCount + 1 end
				if craftsPossible < minCrafts then minCrafts = craftsPossible end
				withStock[#withStock + 1] = {
					itemID = r.itemID,
					name = r.name,
					qtyPerCraft = needPer,
					have = have,
					needPerCraft = needPer,
					needTotal = needTotal,
					craftsPossible = craftsPossible,
					ready = ready,
				}
			end
			local canCraftNow = (minCrafts < math.huge) and math.min(remCrafts, minCrafts) or remCrafts
			result = {
				matsReadyCount = matsReadyCount,
				totalReagents = #reagents,
				canCraftNow = math.max(0, canCraftNow),
				reagentsWithStock = withStock,
			}
		end
		task._readinessCache = { rev = rev, rem = remCrafts, data = result }
		return result
	end

	function OrderFlow.FindRecipeIndexInOpenWindow(task)
		if type(task) ~= "table" then return nil end
		local openKey, openFrame = OrderFlow.GetOpenProfession()
		if not openKey or (task.profKey and openKey ~= task.profKey) then
			return nil
		end
		local targetName = type(task.recipeName) == "string" and task.recipeName or task.name
		local targetNameLower = type(targetName) == "string" and targetName:lower() or nil
		local altNameLower = type(task.name) == "string" and task.name:lower() or nil

		-- Modern ProfessionsFrame / C_TradeSkillUI
		if openFrame == "ProfessionsFrame" and task.spellID and C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo then
			local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, task.spellID)
			if ok and tableValue(info) and info.learned ~= false then
				return { api = "modern", spellID = task.spellID, index = nil }
			end
		end

		-- Classic TradeSkillFrame
		if openFrame == "TradeSkillFrame" and GetNumTradeSkills and GetTradeSkillInfo then
			local num = safeNumber(GetNumTradeSkills()) or 0
			local nameMatch = nil
			for i = 1, num do
				local ok, sName, sType = pcall(GetTradeSkillInfo, i)
				if ok and readable(sName) and sType ~= "header" then
					if task.spellID and GetTradeSkillRecipeLink then
						local lok, link = pcall(GetTradeSkillRecipeLink, i)
						if lok and readable(link) and type(link) == "string" then
							local lid = tonumber(link:match("enchant:(%d+)")) or tonumber(link:match("spell:(%d+)"))
							if lid and lid == task.spellID then
								return { api = "tradeskill", index = i, spellID = task.spellID }
							end
						end
					end
					if not nameMatch and type(sName) == "string" then
						local low = sName:lower()
						if sName == targetName or sName == task.name or (targetNameLower and low == targetNameLower) or (altNameLower and low == altNameLower) then
							nameMatch = i
						end
					end
				end
			end
			if nameMatch then
				return { api = "tradeskill", index = nameMatch, spellID = task.spellID }
			end
		end

		-- Classic CraftFrame
		if openFrame == "CraftFrame" and GetNumCrafts and GetCraftInfo then
			local num = safeNumber(GetNumCrafts()) or 0
			local nameMatch = nil
			for i = 1, num do
				local ok, cName, _, cType = pcall(GetCraftInfo, i)
				if ok and readable(cName) and cType ~= "header" then
					if task.spellID and GetCraftRecipeLink then
						local lok, link = pcall(GetCraftRecipeLink, i)
						if lok and readable(link) and type(link) == "string" then
							local lid = tonumber(link:match("enchant:(%d+)")) or tonumber(link:match("spell:(%d+)"))
							if lid and lid == task.spellID then
								return { api = "craft", index = i, spellID = task.spellID }
							end
						end
					end
					if not nameMatch and type(cName) == "string" then
						local low = cName:lower()
						if cName == targetName or cName == task.name or (targetNameLower and low == targetNameLower) or (altNameLower and low == altNameLower) then
							nameMatch = i
						end
					end
				end
			end
			if nameMatch then
				return { api = "craft", index = nameMatch, spellID = task.spellID }
			end
		end

		-- Fallback: modern C_TradeSkillUI when TradeSkillFrame is open on Forever 16001 without classic GetNumTradeSkills
		if task.spellID and C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo and C_TradeSkillUI.CraftRecipe then
			local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, task.spellID)
			if ok and tableValue(info) and info.learned ~= false then
				return { api = "modern", spellID = task.spellID, index = nil }
			end
		end

		return nil
	end

	function OrderFlow.SelectCraftRecipe(index, fromHardwareClick)
		local crSt = orderFlow.stages.craft
		local idx = index or crSt.activeIndex
		local task = crSt.tasks[idx]
		if not task then return false end
		local hit = OrderFlow.FindRecipeIndexInOpenWindow(task)
		if not hit then return false end
		if hit.api == "modern" then
			local rlist = ProfessionsFrame and ProfessionsFrame.CraftingPage and ProfessionsFrame.CraftingPage.RecipeList
			if rlist and type(rlist.SelectRecipe) == "function" and C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo then
				local iok, info = pcall(C_TradeSkillUI.GetRecipeInfo, hit.spellID)
				if iok and tableValue(info) then
					pcall(rlist.SelectRecipe, rlist, info, true)
					return true
				end
			end
			if fromHardwareClick == true and C_TradeSkillUI and C_TradeSkillUI.OpenRecipe then
				pcall(C_TradeSkillUI.OpenRecipe, hit.spellID)
				return true
			end
			return false
		elseif hit.api == "tradeskill" then
			if SelectTradeSkill then pcall(SelectTradeSkill, hit.index) end
			if TradeSkillFrame_SetSelection then pcall(TradeSkillFrame_SetSelection, hit.index) end
			return true
		elseif hit.api == "craft" then
			if SelectCraft then pcall(SelectCraft, hit.index) end
			if CraftFrame_SetSelection then pcall(CraftFrame_SetSelection, hit.index) end
			return true
		end
		return false
	end

	function OrderFlow.GetTaskListBadgeCount()
		local count = 0
		for _, t in ipairs(orderFlow.stages.craft.tasks or {}) do
			if (t.remainingCrafts or 0) > 0 and t.status ~= "done" and t.status ~= "skipped" then
				count = count + 1
			end
		end
		return count
	end

	function OrderFlow.CraftActiveTask(index, qtyOverride)
		local crSt = orderFlow.stages.craft
		local idx = index or crSt.activeIndex
		local task = crSt.tasks[idx]
		if not task then return false, "no_task" end
		if (task.remainingCrafts or 0) <= 0 or task.status == "done" then
			return false, "already_done"
		end
		if InCombatLockdown and InCombatLockdown() then
			orderFlow.notice = "Cannot craft during combat."
			orderFlow.noticeKind = "warning"
			notifyOrderFlow()
			return false, "in_combat"
		end
		local openKey, openFrame = OrderFlow.GetOpenProfession()
		orderFlow.env.openProfKey = openKey
		orderFlow.env.openProfFrame = openFrame
		if not openKey or openKey ~= task.profKey then
			orderFlow.notice = "Please open " .. tostring(task.profName or "Profession") .. " to start."
			orderFlow.noticeKind = "warning"
			notifyOrderFlow()
			return false, "wrong_profession"
		end
		local readiness = OrderFlow.ComputeTaskReadiness(task)
		if readiness.canCraftNow <= 0 then
			orderFlow.notice = "Missing reagents in bags."
			orderFlow.noticeKind = "warning"
			notifyOrderFlow()
			return false, "missing_reagents"
		end
		local hit = OrderFlow.FindRecipeIndexInOpenWindow(task)
		if not hit then
			orderFlow.notice = "Recipe not found in open " .. tostring(task.profName or "Profession") .. " window."
			orderFlow.noticeKind = "warning"
			notifyOrderFlow()
			return false, "recipe_not_found"
		end
		local qty
		if qtyOverride ~= nil then
			local q = safeNumber(qtyOverride)
			if not q or q < 1 then
				return false, "invalid_qty"
			end
			qty = math.max(1, math.min(math.floor(q), readiness.canCraftNow))
		else
			qty = math.max(1, readiness.canCraftNow)
		end
		local okCraft = false
		if hit.api == "modern" then
			OrderFlow.SelectCraftRecipe(idx, true)
			if not C_TradeSkillUI.CraftRecipe then return false, "no_api" end
			okCraft = pcall(C_TradeSkillUI.CraftRecipe, hit.spellID, qty)
		elseif hit.api == "tradeskill" then
			if SelectTradeSkill then pcall(SelectTradeSkill, hit.index) end
			if TradeSkillFrame_SetSelection then pcall(TradeSkillFrame_SetSelection, hit.index) end
			if not DoTradeSkill then return false, "no_api" end
			okCraft = pcall(DoTradeSkill, hit.index, qty)
		elseif hit.api == "craft" then
			qty = 1
			if SelectCraft then pcall(SelectCraft, hit.index) end
			if CraftFrame_SetSelection then pcall(CraftFrame_SetSelection, hit.index) end
			if not DoCraft then return false, "no_api" end
			okCraft = pcall(DoCraft, hit.index)
		else
			return false, "unknown_api"
		end
		if not okCraft then
			orderFlow.notice = "Could not start crafting " .. tostring(task.name) .. "."
			orderFlow.noticeKind = "warning"
			notifyOrderFlow()
			return false, "craft_failed"
		end
		crSt.activeIndex = idx
		task.status = "active"
		crSt.pendingCraft = {
			taskKey = task.taskKey,
			spellID = task.spellID,
			requestedQty = qty,
			ts = (GetTime and GetTime()) or 0,
			startSoundPlayed = true,
		}
		if ns.Sounds and ns.Sounds.OnCraftTaskStart then
			ns.Sounds.OnCraftTaskStart()
		end
		orderFlow.notice = string.format("Crafting %dx %s...", qty, tostring(task.name))
		orderFlow.noticeKind = "info"
		notifyOrderFlow()
		return true
	end

	-----------------------------------------------------------------------------------------------
	-- 4.5b Recipe Batch Total-Time Loading Bar
	-----------------------------------------------------------------------------------------------
	function OrderFlow.FormatDuration(sec)
		local n = safeNumber(sec)
		if not n or n <= 0 then return "0s" end
		if n < 10 then return string.format("%.1fs", n) end
		local total = math.ceil(n)
		if total < 60 then return string.format("0:%02d", total) end
		if total < 3600 then
			local m = math.floor(total / 60)
			local s = total % 60
			return string.format("%dm %02ds", m, s)
		end
		local h = math.floor(total / 3600)
		local m = math.floor((total % 3600) / 60)
		return string.format("%dh %02dm", h, m)
	end

	local INTER_CRAFT_GRACE_SEC = 1.5

	local function resolveEffectiveUnitSec(task)
		if type(task) ~= "table" then return 2.0 end
		local ac = orderFlow.stages.craft.activeCast
		if ac and ac.taskKey == task.taskKey and safeNumber(ac.castMs) and ac.castMs > 0 then
			return ac.castMs / 1000
		end
		if safeNumber(task.measuredCastMs) and task.measuredCastMs > 0 then
			return task.measuredCastMs / 1000
		end
		return resolveTaskCastTimeMs(task) / 1000
	end

	local function findCraftTaskByKey(taskKey)
		if not taskKey then return nil, nil end
		local tasks = (orderFlow.stages.craft and orderFlow.stages.craft.tasks) or {}
		for i, t in ipairs(tasks) do
			if t.taskKey == taskKey then return t, i end
		end
		return nil, nil
	end

	function OrderFlow.GetActiveCraftingTaskKey(nowSec)
		local now = safeNumber(nowSec) or (GetTime and safeNumber(GetTime())) or 0
		local crSt = orderFlow.stages.craft
		local ac = crSt.activeCast
		if ac and ac.taskKey then
			local t = findCraftTaskByKey(ac.taskKey)
			if t and t.status ~= "done" and t.status ~= "skipped" and (t.remainingCrafts or 0) > 0 then
				return ac.taskKey
			end
		end
		local batch = crSt.craftingBatch
		if batch and batch.taskKey then
			local t = findCraftTaskByKey(batch.taskKey)
			if not t or t.status == "done" or t.status == "skipped" or (t.remainingCrafts or 0) <= 0 then
				return nil
			end
			if batch.graceUntilSec and now > batch.graceUntilSec then
				return nil
			end
			return batch.taskKey
		end
		return nil
	end

	function OrderFlow.ExpireCraftingBatchIfNeeded(nowSec)
		local crSt = orderFlow.stages.craft
		if crSt.craftingBatch and not crSt.activeCast then
			if not OrderFlow.GetActiveCraftingTaskKey(nowSec) then
				crSt.craftingBatch = nil
				notifyOrderFlow(true)
				return true
			end
		end
		return false
	end

	function OrderFlow.GetTaskEtaSec(task, nowSec)
		if type(task) ~= "table" then return 0 end
		if task.status == "done" or task.status == "skipped" then return 0 end
		local rem = math.max(0, tonumber(task.remainingCrafts) or 0)
		if rem <= 0 then return 0 end
		local unitSec = resolveEffectiveUnitSec(task)
		local ac = orderFlow.stages.craft.activeCast
		if ac and ac.taskKey == task.taskKey then
			local now = safeNumber(nowSec) or (GetTime and safeNumber(GetTime())) or 0
			local curLeft = math.max(0, (tonumber(ac.endSec) or now) - now)
			return curLeft + math.max(0, rem - 1) * unitSec
		end
		return rem * unitSec
	end

	function OrderFlow.GetCraftTimingSummary(nowSec)
		local now = safeNumber(nowSec) or (GetTime and safeNumber(GetTime())) or 0
		local crSt = orderFlow.stages.craft
		local tasks = crSt.tasks or {}
		local activeTask = tasks[crSt.activeIndex]
		local ac = crSt.activeCast
		local batch = crSt.craftingBatch
		local craftingKey = OrderFlow.GetActiveCraftingTaskKey(now)
		local craftingTask, craftingTaskIdx = findCraftTaskByKey(craftingKey)

		-- Spotlight strictly reflects the selected task; NEVER follow another background craft onto a clicked task.
		local targetTask = activeTask
		local isSelectedTaskCrafting = (targetTask ~= nil and craftingKey ~= nil and targetTask.taskKey == craftingKey)
		local isOtherTaskCrafting = (craftingKey ~= nil and not isSelectedTaskCrafting)
		local casting = isSelectedTaskCrafting
		local castLeftSec, castTotalSec, castFrac = 0, 0, 0
		if isSelectedTaskCrafting and ac and targetTask and ac.taskKey == targetTask.taskKey then
			local s = tonumber(ac.startSec) or now
			local e = tonumber(ac.endSec) or now
			castTotalSec = math.max(0, e - s)
			castLeftSec = math.max(0, e - now)
			if castTotalSec > 0 then
				castFrac = math.max(0, math.min(1, (now - s) / castTotalSec))
			else
				castFrac = 1
			end
		end

		local neededCrafts = targetTask and math.max(0, tonumber(targetTask.neededCrafts) or 0) or 0
		local completedCrafts = targetTask and math.max(0, tonumber(targetTask.completedCrafts) or 0) or 0
		local unitSec = targetTask and resolveEffectiveUnitSec(targetTask) or 0
		local taskTotalSec = neededCrafts * unitSec
		local taskLeftSec, taskElapsedSec, taskFrac = 0, 0, 0

		if targetTask then
			if isSelectedTaskCrafting and ac and ac.taskKey == targetTask.taskKey then
				local rawLeft = OrderFlow.GetTaskEtaSec(targetTask, now)
				if rawLeft > taskTotalSec then taskTotalSec = rawLeft end
				local rawFrac = (taskTotalSec > 0) and math.max(0, math.min(1, (taskTotalSec - rawLeft) / taskTotalSec)) or 0
				local floorFrac = (batch and batch.taskKey == targetTask.taskKey and safeNumber(batch.lastFrac)) or 0
				taskFrac = math.max(floorFrac, rawFrac)
				if batch and batch.taskKey == targetTask.taskKey then
					batch.lastFrac = taskFrac
				end
				taskElapsedSec = taskTotalSec * taskFrac
				taskLeftSec = math.max(0, math.min(rawLeft, taskTotalSec - taskElapsedSec))
			elseif isSelectedTaskCrafting then
				local floorFrac = (batch and batch.taskKey == targetTask.taskKey and safeNumber(batch.lastFrac)) or 0
				local compFrac = (neededCrafts > 0) and math.max(0, math.min(1, completedCrafts / neededCrafts)) or 0
				taskFrac = math.max(floorFrac, compFrac)
				taskElapsedSec = taskTotalSec * taskFrac
				taskLeftSec = math.max(0, taskTotalSec - taskElapsedSec)
			else
				taskLeftSec = (targetTask.status ~= "done" and targetTask.status ~= "skipped")
					and (math.max(0, tonumber(targetTask.remainingCrafts) or 0) * unitSec) or 0
				if taskLeftSec > taskTotalSec then taskTotalSec = taskLeftSec end
				taskElapsedSec = math.max(0, taskTotalSec - taskLeftSec)
				taskFrac = (taskTotalSec > 0) and math.max(0, math.min(1, taskElapsedSec / taskTotalSec)) or 0
				if targetTask.status == "done" or (targetTask.remainingCrafts or 0) <= 0 then
					taskFrac = (taskTotalSec > 0) and 1 or 0
					taskLeftSec = 0
					taskElapsedSec = taskTotalSec
				end
			end
		end

		local targetProf = (isSelectedTaskCrafting and ac and ac.profKey) or orderFlow.env.openProfKey or (targetTask and targetTask.profKey) or nil
		local profLeftSec, queueLeftSec, queueTotalSec = 0, 0, 0
		for _, t in ipairs(tasks) do
			if t.status ~= "skipped" then
				local tTotal = math.max(0, tonumber(t.neededCrafts) or 0) * resolveEffectiveUnitSec(t)
				local eta = OrderFlow.GetTaskEtaSec(t, now)
				if eta > tTotal then tTotal = eta end
				queueTotalSec = queueTotalSec + tTotal
				queueLeftSec = queueLeftSec + eta
				if targetProf and t.profKey == targetProf then
					profLeftSec = profLeftSec + eta
				end
			end
		end
		local queueElapsedSec = math.max(0, queueTotalSec - queueLeftSec)
		local queueFrac = (queueTotalSec > 0) and math.max(0, math.min(1, queueElapsedSec / queueTotalSec)) or 0
		return {
			casting = casting,
			isSelectedTaskCrafting = isSelectedTaskCrafting,
			isOtherTaskCrafting = isOtherTaskCrafting,
			batchActive = (craftingKey ~= nil),
			craftingTaskKey = craftingKey,
			craftingTaskIndex = craftingTaskIdx,
			craftingTaskName = craftingTask and craftingTask.name or nil,
			castLeftSec = castLeftSec,
			castTotalSec = castTotalSec,
			castFrac = castFrac,
			taskTotalSec = taskTotalSec,
			taskLeftSec = taskLeftSec,
			taskElapsedSec = taskElapsedSec,
			taskFrac = taskFrac,
			profLeftSec = profLeftSec,
			queueTotalSec = queueTotalSec,
			queueLeftSec = queueLeftSec,
			queueElapsedSec = queueElapsedSec,
			queueFrac = queueFrac,
			completedCrafts = completedCrafts,
			neededCrafts = neededCrafts,
			taskName = (targetTask and targetTask.name) or nil,
			activeCast = (isSelectedTaskCrafting and ac) or nil,
		}
	end

	function OrderFlow.OnSpellcastStart(unit, spellID, castGUID)
		if not readable(unit) or not readable(spellID) then return false end
		if unit ~= "player" or type(spellID) ~= "number" or spellID <= 0 then return false end
		local crSt = orderFlow.stages.craft
		local tasks = crSt.tasks or {}
		local matchedTask = nil
		if crSt.craftingBatch and crSt.craftingBatch.spellID == spellID and crSt.craftingBatch.taskKey then
			local bt = findCraftTaskByKey(crSt.craftingBatch.taskKey)
			if bt and (bt.remainingCrafts or 0) > 0 and bt.status ~= "done" and bt.status ~= "skipped" then
				matchedTask = bt
			end
		end
		if not matchedTask then
			local cur = tasks[crSt.activeIndex]
			if cur and cur.spellID == spellID and (cur.remainingCrafts or 0) > 0 and cur.status ~= "done" and cur.status ~= "skipped" then
				matchedTask = cur
			else
				for _, t in ipairs(tasks) do
					if t.spellID == spellID and (t.remainingCrafts or 0) > 0 and t.status ~= "done" and t.status ~= "skipped" then
						matchedTask = t
						break
					end
				end
			end
		end
		if not matchedTask then return false end
		local now = (GetTime and safeNumber(GetTime())) or 0
		local startSec, endSec, castMs = nil, nil, nil
		if type(UnitCastingInfo) == "function" then
			local ok, _, _, _, startTimeMS, endTimeMS = pcall(UnitCastingInfo, "player")
			if ok and readable(startTimeMS) and readable(endTimeMS) then
				local sMs, eMs = safeNumber(startTimeMS), safeNumber(endTimeMS)
				if sMs and eMs and eMs > sMs then
					startSec = sMs / 1000
					endSec = eMs / 1000
					castMs = eMs - sMs
				end
			end
		end
		if not startSec or not endSec then
			castMs = resolveTaskCastTimeMs(matchedTask)
			startSec = now
			endSec = now + (castMs / 1000)
		end
		if castMs and castMs > 0 then
			matchedTask.measuredCastMs = castMs
		end
		crSt.activeCast = {
			taskKey = matchedTask.taskKey,
			spellID = spellID,
			castGUID = (readable(castGUID) and castGUID) or nil,
			name = matchedTask.name,
			profKey = matchedTask.profKey,
			startSec = startSec,
			endSec = endSec,
			castMs = castMs,
		}
		local prevBatch = crSt.craftingBatch
		local shouldPlayStart = (not prevBatch or prevBatch.taskKey ~= matchedTask.taskKey)
			and not (crSt.pendingCraft and crSt.pendingCraft.taskKey == matchedTask.taskKey and crSt.pendingCraft.startSoundPlayed)
		local compFrac = ((matchedTask.neededCrafts or 0) > 0) and ((matchedTask.completedCrafts or 0) / matchedTask.neededCrafts) or 0
		local keepFrac = (prevBatch and prevBatch.taskKey == matchedTask.taskKey and safeNumber(prevBatch.lastFrac))
			and math.max(prevBatch.lastFrac, compFrac) or compFrac
		crSt.craftingBatch = {
			taskKey = matchedTask.taskKey,
			spellID = spellID,
			name = matchedTask.name,
			lastFrac = keepFrac,
			graceUntilSec = nil,
		}
		if crSt.pendingCraft and crSt.pendingCraft.taskKey == matchedTask.taskKey then
			crSt.pendingCraft.startSoundPlayed = true
		end
		if shouldPlayStart and ns.Sounds and ns.Sounds.OnCraftTaskStart then
			ns.Sounds.OnCraftTaskStart()
		end
		notifyOrderFlow(true)
		return true
	end

	function OrderFlow.OnSpellcastStop(unit, spellID, interrupted, castGUID)
		if not readable(unit) or unit ~= "player" then return false end
		if spellID ~= nil and not readable(spellID) then return false end
		if castGUID ~= nil and not readable(castGUID) then return false end
		local crSt = orderFlow.stages.craft
		if crSt.activeCast and crSt.activeCast.castGUID ~= nil and castGUID ~= nil
			and crSt.activeCast.castGUID ~= castGUID then
			return false
		end
		local now = (GetTime and safeNumber(GetTime())) or 0
		local changed = false
		if interrupted == true then
			local activeSp = (crSt.activeCast and crSt.activeCast.spellID)
				or (crSt.craftingBatch and crSt.craftingBatch.spellID)
				or (crSt.pendingCraft and crSt.pendingCraft.spellID)
			if spellID ~= nil and activeSp ~= nil and spellID ~= activeSp then
				return false
			end
			if crSt.activeCast or crSt.craftingBatch or crSt.pendingCraft then
				local targetKey = (crSt.activeCast and crSt.activeCast.taskKey)
					or (crSt.craftingBatch and crSt.craftingBatch.taskKey)
					or (crSt.pendingCraft and crSt.pendingCraft.taskKey)
				crSt.activeCast = nil
				crSt.craftingBatch = nil
				crSt.pendingCraft = nil
				if targetKey then
					local t = findCraftTaskByKey(targetKey)
					if t and t.status == "active" and (t.remainingCrafts or 0) > 0 then
						t.status = "pending"
					end
				end
				orderFlow.notice = "Crafting interrupted."
				orderFlow.noticeKind = "warning"
				changed = true
			end
		elseif crSt.activeCast and (spellID == nil or crSt.activeCast.spellID == spellID) then
			local ac = crSt.activeCast
			local matchedTask = findCraftTaskByKey(ac.taskKey)
			local curFrac = (crSt.craftingBatch and crSt.craftingBatch.taskKey == ac.taskKey and safeNumber(crSt.craftingBatch.lastFrac)) or 0
			if matchedTask then
				local unitSec = resolveEffectiveUnitSec(matchedTask)
				local totalSec = math.max(0, tonumber(matchedTask.neededCrafts) or 0) * unitSec
				local rawLeft = OrderFlow.GetTaskEtaSec(matchedTask, now)
				if rawLeft > totalSec then totalSec = rawLeft end
				if totalSec > 0 then
					curFrac = math.max(curFrac, math.min(1, (totalSec - rawLeft) / totalSec))
				end
			end
			crSt.craftingBatch = {
				taskKey = ac.taskKey,
				spellID = ac.spellID,
				name = ac.name,
				lastFrac = curFrac,
				graceUntilSec = now + INTER_CRAFT_GRACE_SEC,
			}
			crSt.activeCast = nil
			changed = true
		end
		if changed then
			notifyOrderFlow(true)
		end
		return changed
	end

	function OrderFlow.OnSpellcastSucceeded(unit, spellID)
		if not readable(unit) or not readable(spellID) then return false end
		if unit ~= "player" or type(spellID) ~= "number" or spellID <= 0 then return false end
		local crSt = orderFlow.stages.craft
		local tasks = crSt.tasks or {}
		local matchedIdx = nil
		if crSt.activeCast and crSt.activeCast.spellID == spellID and crSt.activeCast.taskKey then
			local t, i = findCraftTaskByKey(crSt.activeCast.taskKey)
			if t and (t.remainingCrafts or 0) > 0 and t.status ~= "done" and t.status ~= "skipped" then
				matchedIdx = i
			end
		end
		if not matchedIdx and crSt.craftingBatch and crSt.craftingBatch.spellID == spellID and crSt.craftingBatch.taskKey then
			local t, i = findCraftTaskByKey(crSt.craftingBatch.taskKey)
			if t and (t.remainingCrafts or 0) > 0 and t.status ~= "done" and t.status ~= "skipped" then
				matchedIdx = i
			end
		end
		if not matchedIdx then
			local cur = tasks[crSt.activeIndex]
			if cur and cur.spellID == spellID and (cur.remainingCrafts or 0) > 0 and cur.status ~= "done" and cur.status ~= "skipped" then
				matchedIdx = crSt.activeIndex
			else
				for i, t in ipairs(tasks) do
					if t.spellID == spellID and (t.remainingCrafts or 0) > 0 and t.status ~= "done" and t.status ~= "skipped" then
						matchedIdx = i
						break
					end
				end
			end
		end
		if not matchedIdx then return false end
		local task = tasks[matchedIdx]
		local now = (GetTime and safeNumber(GetTime())) or 0
		if crSt.activeCast and (crSt.activeCast.spellID == spellID or crSt.activeCast.taskKey == task.taskKey) then
			crSt.activeCast = nil
		end
		bumpOwnershipRev()
		task.completedCrafts = (task.completedCrafts or 0) + 1
		task.remainingCrafts = math.max(0, (task.neededCrafts or 1) - task.completedCrafts)
		if task.remainingCrafts <= 0 then
			task.status = "done"
			if crSt.pendingCraft and crSt.pendingCraft.taskKey == task.taskKey then
				crSt.pendingCraft = nil
			end
			if crSt.craftingBatch and crSt.craftingBatch.taskKey == task.taskKey then
				crSt.craftingBatch = nil
			end
			local viewingCompleted = (matchedIdx == crSt.activeIndex)
			local nextIdx = nil
			if viewingCompleted then
				nextIdx = selectNextPendingCraftInternal(matchedIdx + 1, orderFlow.env.openProfKey)
				if nextIdx then
					local nextTask = tasks[nextIdx]
					if orderFlow.env.openProfKey and nextTask and nextTask.profKey == orderFlow.env.openProfKey then
						OrderFlow.SelectCraftRecipe(nextIdx, false)
					end
					orderFlow.notice = string.format("Finished %s! Next: %s.", tostring(task.name), tostring(nextTask and nextTask.name or ""))
					orderFlow.noticeKind = "positive"
					if ns.Sounds and ns.Sounds.OnCraftTaskStep then
						ns.Sounds.OnCraftTaskStep()
					end
				else
					orderFlow.notice = "All crafting tasks complete!"
					orderFlow.noticeKind = "positive"
					if ns.Sounds and ns.Sounds.OnCraftCycleComplete then
						ns.Sounds.OnCraftCycleComplete()
					end
				end
			else
				orderFlow.notice = string.format("Finished %s!", tostring(task.name))
				orderFlow.noticeKind = "positive"
				if OrderFlow.GetStageStats("craft").complete then
					if ns.Sounds and ns.Sounds.OnCraftCycleComplete then
						ns.Sounds.OnCraftCycleComplete()
					end
				elseif ns.Sounds and ns.Sounds.OnCraftTaskStep then
					ns.Sounds.OnCraftTaskStep()
				end
			end
		else
			if ns.Sounds and ns.Sounds.OnCraftTaskStep then
				ns.Sounds.OnCraftTaskStep()
			end
			local prevBatch = crSt.craftingBatch
			local compFrac = ((task.neededCrafts or 0) > 0) and (task.completedCrafts / task.neededCrafts) or 0
			local keepFrac = (prevBatch and prevBatch.taskKey == task.taskKey and safeNumber(prevBatch.lastFrac))
				and math.max(prevBatch.lastFrac, compFrac) or compFrac
			crSt.craftingBatch = {
				taskKey = task.taskKey,
				spellID = spellID,
				name = task.name,
				lastFrac = keepFrac,
				graceUntilSec = now + INTER_CRAFT_GRACE_SEC,
			}
			orderFlow.notice = string.format("Crafted %s (%d/%d).", tostring(task.name), task.completedCrafts, task.neededCrafts)
			orderFlow.noticeKind = "info"
		end
		notifyOrderFlow()
		return true
	end

	local function handleProfessionOpened()
		bumpOwnershipRev()
		local pk, pf = OrderFlow.GetOpenProfession()
		orderFlow.env.openProfKey = pk
		orderFlow.env.openProfFrame = pf
		if pk then
			local crStats = OrderFlow.GetStageStats("craft")
			if crStats.remaining > 0 then
				local ahDone = OrderFlow.GetStageStats("ah").complete
				local cDone = OrderFlow.GetStageStats("collect").complete
				local vDone = OrderFlow.GetStageStats("vendor").complete
				local matchingIdx = nil
				local profTasks = orderFlow.stages.craft.tasks or {}
				local profByKey = nil
				for i, t in ipairs(profTasks) do
					if t.profKey == pk and (t.remainingCrafts or 0) > 0 and t.status ~= "done" and t.status ~= "skipped" then
						local depOk = true
						if type(t.dependsOn) == "table" and #t.dependsOn > 0 then
							if not profByKey then
								profByKey = {}
								for j = 1, #profTasks do
									local tk = profTasks[j]
									if tk and tk.taskKey then profByKey[tk.taskKey] = tk end
								end
							end
							depOk = areDependenciesSatisfied(t, profByKey)
						end
						if depOk then
							matchingIdx = i
							break
						end
					end
				end
				if orderFlow.activeStage == "craft" or (ahDone and cDone and vDone) then
					orderFlow.activeStage = "craft"
					if matchingIdx then
						orderFlow.stages.craft.activeIndex = matchingIdx
						OrderFlow.SelectCraftRecipe(matchingIdx, false)
					end
				end
			end
		end
		notifyOrderFlow()
	end

	function OrderFlow.OnTradeSkillShow()
		handleProfessionOpened()
		OrderFlow.FlushDirtyBagsIfHidden()
	end

	function OrderFlow.OnCraftShow()
		handleProfessionOpened()
		OrderFlow.FlushDirtyBagsIfHidden()
	end

	function OrderFlow.OnTradeSkillUpdate()
		local prevKey, prevFrame = orderFlow.env.openProfKey, orderFlow.env.openProfFrame
		local pk, pf = OrderFlow.GetOpenProfession()
		orderFlow.env.openProfKey = pk
		orderFlow.env.openProfFrame = pf
		if prevKey ~= pk or prevFrame ~= pf then
			notifyOrderFlow()
		end
	end

	function OrderFlow.OnTradeSkillClosed()
		local pk, pf = OrderFlow.GetOpenProfession()
		orderFlow.env.openProfKey = pk
		orderFlow.env.openProfFrame = pf
		local crSt = orderFlow.stages.craft
		crSt.pendingCraft = nil
		crSt.activeCast = nil
		crSt.craftingBatch = nil
		notifyOrderFlow(true)
	end

	function OrderFlow.OnBagUpdateDelayed()
		bumpOwnershipRev()
		syncLiveEnvironmentInternal()
		-- 1. Reconcile Stage 2 (Vendor) bag deltas
		local vSt = orderFlow.stages.vendor
		if orderFlow.env.atVendor or vSt.pendingBuy ~= nil then
			local vendorCompletedAny = false
			local reconciledAny = false
			local pb = vSt.pendingBuy
			for _, it in ipairs(vSt.items or {}) do
				if it.itemID and (it.remaining or 0) > 0 and it.status ~= "done" and it.status ~= "skipped" then
					local liveQty = getLiveBagCount(it.itemID)
					local base = vSt.baselineBagQty[it.itemID]
					if base == nil then
						vSt.baselineBagQty[it.itemID] = liveQty
					elseif liveQty > base then
						local delta = liveQty - base
						vSt.baselineBagQty[it.itemID] = liveQty
						local applied = math.min(it.remaining, delta)
						local pbMatch = (type(pb) == "table") and (pb.itemID == it.itemID
							or (pb.bulk == true and (type(pb.itemIDs) ~= "table" or pb.itemIDs[it.itemID] == true)))
						if it.inStockHere == true or pbMatch then
							local sc = math.max(1, math.floor(tonumber(it.stackCount) or 1))
							local addSpent
							if sc > 1 and (tonumber(it.packPrice) or 0) > 0 then
								addSpent = math.ceil(delta / sc) * math.floor(tonumber(it.packPrice))
							else
								local unitC = (it.liveUnit and it.liveUnit > 0) and it.liveUnit or (it.unitPrice or 0)
								addSpent = applied * unitC
							end
							vSt.spentCopper = (tonumber(vSt.spentCopper) or 0) + addSpent
						end
						it.bought = (it.bought or 0) + applied
						it.remaining = math.max(0, (it.needed or 0) - it.bought)
						it.totalPrice = (it.unitPrice or 0) * it.remaining
						reconciledAny = true
						if it.remaining <= 0 then
							it.status = "done"
							vendorCompletedAny = true
						end
					end
				end
			end
			if reconciledAny then
				vSt.pendingBuy = nil
			end
			if vendorCompletedAny then
				local nextIdx = selectNextPendingVendorInternal((vSt.activeIndex or 1) + 1, orderFlow.env.atVendor)
				if not nextIdx then
					orderFlow.notice = "All vendor items are bought!"
					orderFlow.noticeKind = "positive"
				end
			end
		end

		-- 2. Reconcile Stage 3 (Collect Owned: Bank / Mail) bag deltas
		local cSt = orderFlow.stages.collect
		local nextCollectAllSerial = nil
		local stopItemCollectAllDone = false
		local grace = cSt._recentCloseGrace
		local graceActive = (grace and grace.closedAt and (((GetTime and GetTime()) or 0) - grace.closedAt) <= 3.0 and (grace.hadPendingTake or grace.source == "mail")) and true or false
		if orderFlow.env.atBank or orderFlow.env.atMail or cSt.pendingTake ~= nil or graceActive then
			local activeSrc = (cSt.pendingTake and cSt.pendingTake.source)
				or (orderFlow.env.atBank and "bank")
				or (orderFlow.env.atMail and "mail")
				or (graceActive and grace.source)
				or nil
			local pendingIDs = {}
			local seenID = {}
			for _, it in ipairs(cSt.items or {}) do
				if it.itemID and (it.source == "bank" or it.source == "mail")
					and (it.remaining or 0) > 0 and it.status ~= "done" and it.status ~= "skipped"
					and not seenID[it.itemID] then
					seenID[it.itemID] = true
					pendingIDs[#pendingIDs + 1] = it.itemID
				end
			end
			local collectCompletedAny = false
			local reconciledCollect = false
			local mailReconciledClosedByID = {}
			local ahMailCollectedByID = {}
			for _, itemID in ipairs(pendingIDs) do
				local liveQty = getLiveBagCount(itemID)
				local base = cSt.baselineBagQty[itemID]
				if base == nil then
					cSt.baselineBagQty[itemID] = liveQty
				elseif liveQty > base then
					local rawDelta = liveQty - base
					local delta = rawDelta
					cSt.baselineBagQty[itemID] = liveQty
					local closedMailApplied = 0
					local closedMailName = nil
					local function applyToSource(matchSrc)
						for _, it in ipairs(cSt.items or {}) do
							if delta <= 0 then break end
							if it.itemID == itemID and it.source == matchSrc
								and (it.remaining or 0) > 0 and it.status ~= "done" and it.status ~= "skipped" then
								local applied = math.min(it.remaining, delta)
								it.collected = (it.collected or 0) + applied
								it.remaining = math.max(0, (it.needed or 0) - it.collected)
								delta = delta - applied
								reconciledCollect = true
								if matchSrc == "mail" and it.purchasedFromAH == true then
									local already = math.max(0, tonumber(it._ahTransitSettled) or 0)
									local consume = math.min(applied, already)
									local remSet = already - consume
									it._ahTransitSettled = (remSet > 0) and remSet or nil
									local unsettled = applied - consume
									if unsettled > 0 then
										ahMailCollectedByID[itemID] = (ahMailCollectedByID[itemID] or 0) + unsettled
									end
								end
								if matchSrc == "mail" and not orderFlow.env.atMail then
									closedMailApplied = closedMailApplied + applied
									if not closedMailName then closedMailName = it.name or itemSearchName(itemID) end
								end
								if it.remaining <= 0 then
									it.status = "done"
									collectCompletedAny = true
								end
							end
						end
					end
					if activeSrc then applyToSource(activeSrc) end
					-- Never spill across Bank & Mail unless the other container is also open
					if delta > 0 then
						if activeSrc ~= "bank" and orderFlow.env.atBank then applyToSource("bank") end
						if delta > 0 and activeSrc ~= "mail" and orderFlow.env.atMail then applyToSource("mail") end
					end
					if closedMailApplied > 0 then
						local dec = (graceActive and grace.itemID == itemID and grace.expectedQty)
							and math.min(rawDelta, grace.expectedQty)
							or rawDelta
						dec = math.max(closedMailApplied, dec)
						mailReconciledClosedByID[itemID] = (mailReconciledClosedByID[itemID] or 0) + dec
						local mName = closedMailName or itemSearchName(itemID)
						if app.char and type(app.char.mail) == "table" and mName and app.char.mail[mName] then
							local nx = app.char.mail[mName] - dec
							app.char.mail[mName] = nx > 0 and nx or nil
						end
					end
				end
			end
			if next(ahMailCollectedByID) ~= nil then
				local inv = ns.Analytics and ns.Analytics.Inventory
				if inv and type(inv.ReceiveTransitMail) == "function" and app.charKey and app.charKey ~= "" then
					pcall(inv.ReceiveTransitMail, app.charKey, ahMailCollectedByID, { fromChar = "Auction House" })
				end
			end
			if next(mailReconciledClosedByID) ~= nil then
				local ldb = ns.Analytics and ns.Analytics.Store and ns.Analytics.Store.db
				local invMail = ldb and ldb.inventory and app.charKey and ldb.inventory[app.charKey] and ldb.inventory[app.charKey].mail
				for mid, decQty in pairs(mailReconciledClosedByID) do
					if type(app.mailboxItems) == "table" and app.mailboxItems[mid] then
						local nx = app.mailboxItems[mid] - decQty
						app.mailboxItems[mid] = nx > 0 and nx or nil
					end
					if type(invMail) == "table" and invMail[mid] then
						local nx = invMail[mid] - decQty
						invMail[mid] = nx > 0 and nx or nil
					end
				end
				if ns.Analytics and ns.Analytics.Inventory and ns.Analytics.Inventory.version then
					ns.Analytics.Inventory.version = ns.Analytics.Inventory.version + 1
				end
				app.ownershipRev = (app.ownershipRev or 0) + 1
				app._cachedOwnedCounts = nil
				app._cachedOwnedCountsByID = nil
			end
			if reconciledCollect then
				cSt.pendingTake = nil
			end
			-- Always refresh open Bank / Mailbox slot caches so Forever Character Bank Tabs & multi-click loot never hit stale slot #1
			if orderFlow.env.atBank then OrderFlow.ScanOpenBank() end
			if orderFlow.env.atMail then
				if cSt.collectAll and cSt.collectAll.active and cSt.collectAll.source == "mail" then
					orderFlow.env._mailDirty = true
				else
					orderFlow.env._mailDirty = false
					OrderFlow.ScanOpenMailbox()
				end
			end
			if collectCompletedAny then
				local pref = (orderFlow.env.atBank and not orderFlow.env.atMail) and "bank" or "mail"
				local nextIdx = selectNextPendingCollectInternal((cSt.activeIndex or 1) + 1, pref)
				if not nextIdx then
					local cStats = OrderFlow.GetStageStats("collect")
					if (cStats.altCount or 0) > 0 then
						orderFlow.notice = string.format("Collected available items (%d item(s) still on Alt).", cStats.altCount)
						orderFlow.noticeKind = "info"
					else
						orderFlow.notice = "All owned items collected!"
						orderFlow.noticeKind = "positive"
					end
				end
			end
			if reconciledCollect and cSt.collectAll and cSt.collectAll.active then
				local ca = cSt.collectAll
				if activeSrc == nil or ca.source == activeSrc then
					ca.collectedCount = (ca.collectedCount or 0) + 1
					if ca.mode == "item" and ca.targetItem
						and ((ca.targetItem.remaining or 0) <= 0 or ca.targetItem.status == "done") then
						stopItemCollectAllDone = true
					else
						nextCollectAllSerial = ca.serial
					end
				end
			end
		end

		-- 3. Recompute Stage 4 (Craft) live bag readiness
		local crSt = orderFlow.stages.craft
		for _, t in ipairs(crSt.tasks or {}) do
			t._readiness = OrderFlow.ComputeTaskReadiness(t)
		end

		-- 4. Recompute Stage 5 (Sell) live bag counts & reconcile pending vendor sell(s)
		local sl = orderFlow.stages.sell
		if sl and type(sl.items) == "table" then
			local shouldScanSellBags = (sl.pendingVendorSell ~= nil)
				or (orderFlow.env and (orderFlow.env.atAH or orderFlow.env.atVendor))
			if shouldScanSellBags then
				sl._sellBagsDirty = nil
				applySellableBagCounts(sl.items)
			elseif #sl.items > 0 then
				sl._sellBagsDirty = true
			end
			if sl.pendingVendorSell then
				local entries = (type(sl.pendingVendorSell[1]) == "table") and sl.pendingVendorSell or { sl.pendingVendorSell }
				local vendDoneAny = false
				for _, pv in ipairs(entries) do
					local it = pv and sl.items[pv.itemIndex]
					if it and it.itemID == pv.itemID then
						local curBags = getSellableBagCount(it.itemID, true, it.itemLink, false, it.isCommodity == true)
						it.inBags = curBags
						local delta = math.max(0, (pv.beforeBags or curBags) - curBags)
						if delta > 0 then
							local applied = math.min(it.remaining or 0, delta)
							it.soldQty = (it.soldQty or 0) + applied
							it.remaining = math.max(0, (it.totalQty or 0) - it.soldQty)
							sl.totalEarnedCopper = (sl.totalEarnedCopper or 0) + applied * (it.vendorSell or 0)
							if it.remaining <= 0 then
								it.status = "done"
								vendDoneAny = true
							end
						end
					end
				end
				sl.pendingVendorSell = nil
				if vendDoneAny and selectNextPendingSellInternal then
					selectNextPendingSellInternal(1, "vendor")
				end
			end
		end

		if stopItemCollectAllDone then
			OrderFlow.StopCollectAll("done")
		else
			notifyOrderFlow()
		end
		if nextCollectAllSerial then
			scheduleNextCollectAllStep(nextCollectAllSerial)
		end
	end

	function OrderFlow.MarkCraftDone(index)
		local crSt = orderFlow.stages.craft
		local idx = index or crSt.activeIndex
		local task = crSt.tasks[idx]
		if not task then return false end
		local wasPending = (task.status ~= "done" and task.status ~= "skipped" and (task.remainingCrafts or 0) > 0)
		bumpOwnershipRev()
		if crSt.activeCast and crSt.activeCast.taskKey == task.taskKey then
			crSt.activeCast = nil
		end
		if crSt.craftingBatch and crSt.craftingBatch.taskKey == task.taskKey then
			crSt.craftingBatch = nil
		end
		if crSt.pendingCraft and crSt.pendingCraft.taskKey == task.taskKey then
			crSt.pendingCraft = nil
		end
		task.completedCrafts = task.neededCrafts
		task.remainingCrafts = 0
		task.status = "done"
		local nextIdx = selectNextPendingCraftInternal(idx + 1, orderFlow.env.openProfKey)
		if nextIdx then
			local nextTask = crSt.tasks[nextIdx]
			if orderFlow.env.openProfKey and nextTask and nextTask.profKey == orderFlow.env.openProfKey then
				OrderFlow.SelectCraftRecipe(nextIdx, false)
			end
		else
			orderFlow.notice = "All crafting tasks complete!"
			orderFlow.noticeKind = "positive"
			if wasPending and ns.Sounds and ns.Sounds.OnCraftCycleComplete then
				ns.Sounds.OnCraftCycleComplete()
			end
		end
		notifyOrderFlow()
		return true
	end

	function OrderFlow.SkipCraftTask(index)
		local crSt = orderFlow.stages.craft
		local idx = index or crSt.activeIndex
		local task = crSt.tasks[idx]
		if not task then return false end
		bumpOwnershipRev()
		if crSt.activeCast and crSt.activeCast.taskKey == task.taskKey then
			crSt.activeCast = nil
		end
		if crSt.craftingBatch and crSt.craftingBatch.taskKey == task.taskKey then
			crSt.craftingBatch = nil
		end
		if crSt.pendingCraft and crSt.pendingCraft.taskKey == task.taskKey then
			crSt.pendingCraft = nil
		end
		task.status = "skipped"
		selectNextPendingCraftInternal(idx + 1, orderFlow.env.openProfKey)
		notifyOrderFlow()
		return true
	end

	function OrderFlow.SelectCraftTask(index)
		local crSt = orderFlow.stages.craft
		if not index or index < 1 or index > #crSt.tasks then return end
		crSt.activeIndex = index
		local task = crSt.tasks[index]
		if task and orderFlow.env.openProfKey and task.profKey == orderFlow.env.openProfKey then
			OrderFlow.SelectCraftRecipe(index, false)
		end
		notifyOrderFlow()
	end
	end -- Cycle 4: end collect-all / craft-open scope

	-----------------------------------------------------------------------------------------------
	-- 4.5 Stage 5 (Sell: Auctionator-Parity AH Selling + Vendor Channel)
	-----------------------------------------------------------------------------------------------
	local SELL_UNDERCUT_ORDER = { "match", "1c", "1s", "pct" }
	local SELL_POST_WATCHDOG_SEC = 15
	local SELL_SEARCH_WATCHDOG_SEC = 15
	local SELL_THROTTLE_WEDGE_SEC = 8

	local function nowSellMono(overrideSec)
		local ov = safeNumber(overrideSec)
		if ov ~= nil then return ov end
		if type(GetTime) == "function" then
			local ok, t = pcall(GetTime)
			if ok and safeNumber(t) then return t end
		end
		if type(time) == "function" then
			local ok, t = pcall(time)
			if ok and safeNumber(t) then return t end
		end
		return 0
	end

	local function isSellLegacyAH()
		return (_G.IsUsingLegacyAuctionClient and _G.IsUsingLegacyAuctionClient()) == true
	end

	local function isSellThrottledReady(nowSec)
		local sl = orderFlow.stages.sell
		if not (C_AuctionHouse and type(C_AuctionHouse.IsThrottledMessageSystemReady) == "function") then
			if sl then sl.throttleBlockedAt = nil end
			return true
		end
		local ok, ready = pcall(C_AuctionHouse.IsThrottledMessageSystemReady)
		if (not ok) or (readable(ready) and ready ~= false) then
			if sl then sl.throttleBlockedAt = nil end
			return true
		end
		local now = nowSellMono(nowSec)
		if sl then
			if not sl.throttleBlockedAt or now < sl.throttleBlockedAt then
				sl.throttleBlockedAt = now
				return false
			end
			if (now - sl.throttleBlockedAt) >= SELL_THROTTLE_WEDGE_SEC then
				return true
			end
		end
		return false
	end

	-- Forever 16001 supports full 1c copper precision (no 1s Retail rounding)
	function OrderFlow.NormalizeSellPrice(price)
		local n = safeNumber(price)
		if not n or n <= 0 then return 0 end
		return math.max(1, math.floor(n + 0.5))
	end

	local function isSellEquipmentClass(classID)
		return classID == 2 or classID == 4 or classID == 19
	end

	local function extractBattlePetInfo(link)
		if type(link) ~= "string" or not link:find("battlepet:", 1, true) then return nil, nil end
		local sp, lvl = link:match("battlepet:(%d+):(%d+)")
		if not sp then
			sp = link:match("battlepet:(%d+)")
		end
		return sp and tonumber(sp) or nil, lvl and tonumber(lvl) or 0
	end

	local function doesSellItemMatchFromKey(origKey, origLink, targetKey, targetLink)
		local origSpecies, origPetLvl = extractBattlePetInfo(origLink)
		if origSpecies then
			local tgtSpecies, tgtPetLvl = extractBattlePetInfo(targetLink)
			if tgtSpecies and tgtSpecies ~= origSpecies then return false end
			local tKeyTbl = tableValue(targetKey)
			local tKeySpecies = tKeyTbl and safeNumber(tKeyTbl.battlePetSpeciesID) or 0
			if not tgtSpecies and tKeySpecies > 0 and tKeySpecies ~= origSpecies then
				return false
			end
			local effTgtLvl = (tgtPetLvl and tgtPetLvl > 0) and tgtPetLvl
				or (tKeyTbl and safeNumber(tKeyTbl.itemLevel) or 0)
			if origPetLvl and origPetLvl > 0 and effTgtLvl > 0 then
				return origPetLvl == effTgtLvl
			end
			return true
		end
		if not tableValue(origKey) or not tableValue(targetKey) then return true end
		local oLvl = safeNumber(origKey.itemLevel) or 0
		local tLvl = safeNumber(targetKey.itemLevel) or 0
		local oSuf = safeNumber(origKey.itemSuffix, true) or 0
		local tSuf = safeNumber(targetKey.itemSuffix, true) or 0
		if oLvl > 0 and tLvl > 0 and oLvl ~= tLvl then return false end
		if (oSuf ~= 0 or tSuf ~= 0) and oSuf ~= tSuf then return false end
		return true
	end

	local sellPriceSortSpec
	do
		local SELL_SORT_COMM = { { sortOrder = 0, reverseSort = false } }
		local SELL_SORT_ITEM = { { sortOrder = 4, reverseSort = false } }
		function sellPriceSortSpec(isCommodity)
			local enum = _G.Enum and _G.Enum.AuctionHouseSortOrder
			if isCommodity then
				local priceOrder = (type(enum) == "table" and enum.Price ~= nil) and enum.Price or 0
				SELL_SORT_COMM[1].sortOrder = priceOrder
				return SELL_SORT_COMM
			else
				local buyoutOrder = (type(enum) == "table" and enum.Buyout ~= nil) and enum.Buyout or 4
				SELL_SORT_ITEM[1].sortOrder = buyoutOrder
				return SELL_SORT_ITEM
			end
		end
	end

	local function dispatchSellSearchQuery(ah, key, isCommodity, isEquipment)
		if not ah or not key then return false end
		local sorts = sellPriceSortSpec(isCommodity)
		local ok = false
		if isEquipment then
			if type(ah.SendSellSearchQuery) == "function" then
				ok = pcall(ah.SendSellSearchQuery, key, sorts, true)
			end
			if not ok and type(ah.SendSearchQuery) == "function" then
				ok = pcall(ah.SendSearchQuery, key, sorts, true)
			end
		else
			if type(ah.SendSearchQuery) == "function" then
				ok = pcall(ah.SendSearchQuery, key, sorts, true)
			end
			if not ok and type(ah.SendSellSearchQuery) == "function" then
				ok = pcall(ah.SendSellSearchQuery, key, sorts, true)
			end
		end
		return ok
	end

	local MAX_COMMODITY_STACKS_PER_AUCTION = 40

	local function makeSellItemKeys(itemID, loc, isCommodity, itemLink, isEquipment, itemLevelHint)
		local ah = _G.C_AuctionHouse
		local speciesID = extractBattlePetInfo(itemLink)
		local actualKey = nil
		if ah and type(ah.GetItemKeyFromItem) == "function" and loc ~= nil then
			local ok, k = pcall(ah.GetItemKeyFromItem, loc)
			if ok and tableValue(k) and safeNumber(k.itemID) then
				actualKey = {
					itemID = math.floor(safeNumber(k.itemID) or itemID),
					itemLevel = isCommodity and 0 or math.floor(safeNumber(k.itemLevel) or 0),
					itemSuffix = isCommodity and 0 or math.floor(safeNumber(k.itemSuffix) or 0),
					battlePetSpeciesID = math.floor(safeNumber(k.battlePetSpeciesID) or (speciesID or 0)),
				}
			end
		end
		if not actualKey then
			if ah and type(ah.MakeItemKey) == "function" then
				local ok, k = pcall(ah.MakeItemKey, itemID, (not isCommodity and itemLevelHint) or 0, 0, speciesID or 0)
				if ok and tableValue(k) then
					actualKey = {
						itemID = math.floor(safeNumber(k.itemID) or itemID),
						itemLevel = isCommodity and 0 or math.floor(safeNumber(k.itemLevel) or (itemLevelHint or 0)),
						itemSuffix = isCommodity and 0 or math.floor(safeNumber(k.itemSuffix) or 0),
						battlePetSpeciesID = math.floor(safeNumber(k.battlePetSpeciesID) or (speciesID or 0)),
					}
				end
			end
		end
		if not actualKey then
			actualKey = {
				itemID = itemID,
				itemLevel = isCommodity and 0 or (itemLevelHint or 0),
				itemSuffix = 0,
				battlePetSpeciesID = speciesID or 0,
			}
		end
		if (not isCommodity) and (actualKey.itemLevel or 0) <= 0 and (itemLevelHint or 0) > 0 then
			actualKey.itemLevel = math.floor(itemLevelHint)
		end

		local queryKey
		if isEquipment and not isCommodity then
			-- Auctionator SaleItem.lua:404: equipment queries itemLevel=0/itemSuffix=0 and filters locally
			queryKey = { itemID = itemID, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
		elseif speciesID then
			queryKey = { itemID = itemID, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = speciesID }
		elseif isCommodity then
			queryKey = { itemID = itemID, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
		else
			queryKey = {
				itemID = actualKey.itemID,
				itemLevel = actualKey.itemLevel or 0,
				itemSuffix = actualKey.itemSuffix or 0,
				battlePetSpeciesID = actualKey.battlePetSpeciesID or 0,
			}
		end
		return queryKey, actualKey
	end

	local function sellItemKeySig(k)
		if not tableValue(k) then return "" end
		return tostring(math.floor(safeNumber(k.itemID) or 0)) .. ":"
			.. tostring(math.floor(safeNumber(k.itemLevel) or 0)) .. ":"
			.. tostring(math.floor(safeNumber(k.itemSuffix) or 0)) .. ":"
			.. tostring(math.floor(safeNumber(k.battlePetSpeciesID) or 0))
	end

	OrderFlow.MakeSellItemKeys = makeSellItemKeys
	OrderFlow.DoesSellItemMatchFromKey = doesSellItemMatchFromKey
	OrderFlow.SellPriceSortSpec = sellPriceSortSpec
	OrderFlow.SellItemKeySig = sellItemKeySig

	local function resolveSellItemInfoSafe(itemID, link)
		local ci = _G.C_Item
		local getInfo = (ci and ci.GetItemInfo) or _G.GetItemInfo
		local name, outLink, quality, itemLevel, className, maxStack, icon, sellPrice, classID, isReagent = nil, link, 1, 0, nil, 1, nil, 0, nil, false
		if type(getInfo) == "function" then
			local okM, nm, lnk, q, ilvl, _, iType, _, ms, _, ic, sp, cid, _, _, _, _, isReag = pcall(getInfo, link or itemID)
			if okM then
				if readable(nm) and type(nm) == "string" and nm ~= "" then name = nm end
				if (not outLink or outLink == "") and readable(lnk) and type(lnk) == "string" then outLink = lnk end
				if safeNumber(q) then quality = math.floor(q) end
				if safeNumber(ilvl) and ilvl > 0 then itemLevel = math.floor(ilvl) end
				if readable(iType) and type(iType) == "string" and iType ~= "" then className = iType end
				if safeNumber(ms) and ms >= 1 then maxStack = math.floor(ms) end
				if readable(ic) then icon = ic end
				if safeNumber(sp) and sp > 0 then sellPrice = math.floor(sp) end
				if safeNumber(cid) then classID = math.floor(cid) end
				if readable(isReag) then isReagent = (isReag == true) end
			end
		end
		if ci and type(ci.GetDetailedItemLevelInfo) == "function" and (outLink or itemID) then
			local okD, dLvl = pcall(ci.GetDetailedItemLevelInfo, outLink or itemID)
			if okD and safeNumber(dLvl) and dLvl > 0 then
				itemLevel = math.floor(dLvl)
			end
		end
		return {
			name = name,
			itemLink = outLink,
			quality = quality,
			itemLevel = itemLevel,
			className = className,
			maxStack = maxStack,
			icon = icon,
			vendorSell = sellPrice,
			classID = classID,
			isCraftingReagent = isReagent,
		}
	end

	local function getItemMaxStackSafe(itemID, link)
		local meta = resolveSellItemInfoSafe(itemID, link)
		return meta.maxStack or 1
	end

	local function findSellableBagSlot(itemID, requiredQty, expectedLink)
		itemID = safeNumber(itemID)
		if not itemID or itemID <= 0 then return nil end
		local req = math.max(1, math.floor(safeNumber(requiredQty) or 1))
		local ci = _G.C_Item
		local ah = _G.C_AuctionHouse
		local cc = _G.C_Container
		local curRev = orderFlow.ownershipRev or 0
		local curAppRev = (app and app.ownershipRev) or 0
		local cache = orderFlow._sellSlotCache
		if not cache
			or orderFlow._sellSlotCacheRev ~= curRev
			or orderFlow._sellSlotCacheAppRev ~= curAppRev
			or orderFlow._sellSlotCacheCont ~= cc
			or orderFlow._sellSlotCacheAH ~= ah
			or orderFlow._sellSlotCacheCI ~= ci then
			cache = {}
			orderFlow._sellSlotCache = cache
			orderFlow._sellSlotCacheRev = curRev
			orderFlow._sellSlotCacheAppRev = curAppRev
			orderFlow._sellSlotCacheCont = cc
			orderFlow._sellSlotCacheAH = ah
			orderFlow._sellSlotCacheCI = ci
		end
		local cacheKey = tostring(itemID) .. "\031" .. (type(expectedLink) == "string" and expectedLink or "")
		local cached = cache[cacheKey]
		local bagsDirty = (app and app.bagsDirty == true) and true or false
		if cached == false then
			if not bagsDirty then
				return nil
			end
		elseif type(cached) == "table" then
			local cacheValid = not bagsDirty
			if not cacheValid and not cached.multiStack then
				-- O(1) single-slot spot check when bagsDirty is set without an ownershipRev bump
				local sid, cnt, locked, info = nil, 0, false, nil
				if cc and type(cc.GetContainerItemInfo) == "function" then
					local okI, rawInfo = pcall(cc.GetContainerItemInfo, cached.bag, cached.slot)
					if okI and tableValue(rawInfo) then
						info = rawInfo
						sid = safeNumber(rawInfo.itemID)
						if (not sid or sid <= 0) and readable(rawInfo.hyperlink) and type(rawInfo.hyperlink) == "string" then
							sid = tonumber(rawInfo.hyperlink:match("item:(%d+)"))
						end
						cnt = safeNumber(rawInfo.stackCount) or 1
						locked = (readable(rawInfo.isLocked) and rawInfo.isLocked == true)
					end
				else
					sid, cnt, locked = getContainerSlotInfoSafe(cached.bag, cached.slot)
				end
				if sid == itemID and not locked and cnt == cached.stackCount and not isSellSlotBound(cached.location, info) then
					local exists = true
					if ci and type(ci.DoesItemExist) == "function" then
						local okE, ex = pcall(ci.DoesItemExist, cached.location)
						exists = (okE and readable(ex) and ex == true)
					end
					if exists then
						local sellable = true
						if ah and type(ah.IsSellItemValid) == "function" then
							local okV, v = pcall(ah.IsSellItemValid, cached.location, false)
							if okV and readable(v) and v == false then sellable = false end
						end
						if sellable then
							cacheValid = true
						end
					end
				end
			end
			if cacheValid then
				cached.enoughForReq = ((cached.maxPostQty or 0) >= req)
				return cached
			end
		end

		local bestLoc, bestBag, bestSlot, bestCount, bestComm, bestLink, bestMaxStack, totalAvail = nil, nil, nil, 0, nil, nil, 1, 0
		local bestMeta = nil
		local matchedSlots = 0
		local hasCInfo = (cc and type(cc.GetContainerItemInfo) == "function")
		for _, bag in ipairs(getBagContainerList()) do
			local slots = getContainerNumSlotsSafe(bag)
			for slot = 1, slots do
				local sid, cnt, locked, info = nil, 0, false, nil
				if hasCInfo then
					local okI, rawInfo = pcall(cc.GetContainerItemInfo, bag, slot)
					if okI and tableValue(rawInfo) then
						info = rawInfo
						sid = safeNumber(rawInfo.itemID)
						if (not sid or sid <= 0) and readable(rawInfo.hyperlink) and type(rawInfo.hyperlink) == "string" then
							sid = tonumber(rawInfo.hyperlink:match("item:(%d+)"))
						end
						cnt = safeNumber(rawInfo.stackCount) or 1
						locked = (readable(rawInfo.isLocked) and rawInfo.isLocked == true)
					end
				else
					sid, cnt, locked = getContainerSlotInfoSafe(bag, slot)
				end
				if sid == itemID and not locked and cnt and cnt > 0 then
					local slotLink = (info and readable(info.hyperlink) and type(info.hyperlink) == "string") and info.hyperlink or nil
					local loc = createSellBagLocation(bag, slot)
					local exists = true
					if ci and type(ci.DoesItemExist) == "function" then
						local okE, ex = pcall(ci.DoesItemExist, loc)
						exists = (okE and readable(ex) and ex == true)
					end
					if exists and not isSellSlotBound(loc, info) then
						local sellable = true
						if ah and type(ah.IsSellItemValid) == "function" then
							local okV, v = pcall(ah.IsSellItemValid, loc, false)
							if okV and readable(v) and v == false then sellable = false end
						end
						if sellable then
							local meta = resolveSellItemInfoSafe(itemID, slotLink)
							local maxStack = meta.maxStack or 1
							local isComm = nil
							if ah and type(ah.GetItemCommodityStatus) == "function" then
								local okS, st = pcall(ah.GetItemCommodityStatus, loc)
								local stNum = okS and safeNumber(st) or nil
								local enum = _G.Enum and _G.Enum.ItemCommodityStatus
								local commVal = (enum and safeNumber(enum.Commodity)) or 2
								local itemVal = (enum and safeNumber(enum.Item)) or 1
								if stNum == commVal then
									isComm = true
								elseif stNum == itemVal then
									isComm = false
								end
							end
							if isComm == nil then
								isComm = (maxStack > 1)
							end
							local linkMatch = sellLinksMatch(slotLink, expectedLink, isComm)
							if linkMatch then
								matchedSlots = matchedSlots + 1
								totalAvail = totalAvail + cnt
								if not bestLoc or cnt > bestCount then
									bestLoc, bestBag, bestSlot, bestCount, bestComm, bestLink, bestMaxStack = loc, bag, slot, cnt, isComm, slotLink, maxStack
									bestMeta = meta
								end
							end
						end
					end
				end
			end
		end
		if not bestLoc then
			cache[cacheKey] = false
			return nil
		end
		local apiAvail = nil
		if ah and type(ah.GetAvailablePostCount) == "function" then
			local okA, availCnt = pcall(ah.GetAvailablePostCount, bestLoc)
			local nAvail = okA and safeNumber(availCnt) or nil
			if nAvail ~= nil and nAvail >= 0 then
				apiAvail = math.floor(nAvail)
			end
		end
		local maxPostQty
		if bestComm then
			local commCap = math.max(1, bestMaxStack) * MAX_COMMODITY_STACKS_PER_AUCTION
			maxPostQty = apiAvail ~= nil and math.min(totalAvail, apiAvail, commCap) or math.min(totalAvail, commCap)
		else
			maxPostQty = apiAvail ~= nil and math.min(totalAvail, apiAvail) or totalAvail
		end
		if maxPostQty < 1 then
			cache[cacheKey] = false
			return nil
		end
		local result = {
			location = bestLoc,
			bag = bestBag,
			slot = bestSlot,
			stackCount = bestCount,
			totalAvail = totalAvail,
			maxPostQty = maxPostQty,
			maxStack = bestMaxStack,
			itemLink = bestLink or (bestMeta and bestMeta.itemLink) or nil,
			isCommodity = bestComm == true,
			enoughForReq = (maxPostQty >= req),
			multiStack = (matchedSlots > 1),
			classID = bestMeta and bestMeta.classID or nil,
			itemLevel = bestMeta and bestMeta.itemLevel or 0,
			quality = bestMeta and bestMeta.quality or 1,
			vendorSell = bestMeta and bestMeta.vendorSell or 0,
			isCraftingReagent = bestMeta and bestMeta.isCraftingReagent == true or false,
		}
		cache[cacheKey] = result
		return result
	end

	function OrderFlow.IsSellItemCommodity(item)
		if not tableValue(item) or not item.itemID or item.itemID <= 0 then return false end
		if item.isCommodity ~= nil then return item.isCommodity == true end
		local bagInfo = findSellableBagSlot(item.itemID, 1, item.itemLink)
		if bagInfo then
			item.isCommodity = (bagInfo.isCommodity == true)
			return item.isCommodity
		end
		return getItemMaxStackSafe(item.itemID, item.itemLink) > 1
	end

	function OrderFlow.GetSellPostLimit(itemOrIndex)
		local sl = orderFlow.stages.sell
		local it = type(itemOrIndex) == "table" and itemOrIndex
			or (sl and sl.items and sl.items[itemOrIndex or sl.activeIndex])
		if not tableValue(it) or not it.itemID or it.itemID <= 0 then return 0, nil end
		if it.channel == "vendor" then
			local cnt = getSellableBagCount(it.itemID, true, it.itemLink)
			return cnt, nil
		end
		local bagInfo = findSellableBagSlot(it.itemID, 1, it.itemLink)
		if not bagInfo then
			if it._bagLagCap and it._bagLagCap > 0 and it.status ~= "done" and it.status ~= "skipped" and (it.remaining or 0) > 0 then
				return it._bagLagCap, nil
			end
			return 0, nil
		end
		local lim = bagInfo.maxPostQty or 0
		if it._bagLagCap then
			if (bagInfo.totalAvail or lim) <= it._bagLagCap then
				it._bagLagCap = nil
			elseif lim > it._bagLagCap then
				lim = it._bagLagCap
			end
		end
		return lim, bagInfo
	end

	local function resolveDefaultSellPostQty(it, limit)
		if limit <= 0 then return 0 end
		if it.isFromBag then
			local cid = it.classID
			local isSingle = (cid == 2 or cid == 4 or cid == 17 or cid == 19)
				or (type(it.itemLink) == "string" and it.itemLink:find("battlepet:", 1, true) ~= nil)
			if isSingle then return 1 end
			return limit
		end
		local rem = math.max(0, math.floor(tonumber(it.remaining) or 0))
		if rem <= 0 then return 0 end
		return math.min(rem, limit)
	end

	function OrderFlow.GetSellPostQty(itemOrIndex)
		local sl = orderFlow.stages.sell
		local it = type(itemOrIndex) == "table" and itemOrIndex
			or (sl and sl.items and sl.items[itemOrIndex or sl.activeIndex])
		if not tableValue(it) then return 0, 0 end
		if it.channel == "vendor" then
			local limit = OrderFlow.GetSellPostLimit(it)
			local q = math.max(0, math.floor(tonumber(it.remaining) or 0))
			return q, limit
		end
		local limit = OrderFlow.GetSellPostLimit(it)
		if limit <= 0 then
			if it.status == "done" or it.status == "skipped" or (it.remaining or 0) <= 0 then
				it.postQty = 0
			end
			return 0, 0
		end
		if it.postQty == nil then
			it.postQty = resolveDefaultSellPostQty(it, limit)
		elseif it.postQty > limit then
			it.postQty = limit
		elseif it.postQty == 0 and (not it.customQty) and it.status ~= "done" and it.status ~= "skipped" and (it.remaining or 0) > 0 then
			it.postQty = resolveDefaultSellPostQty(it, limit)
		end
		return math.max(0, math.floor(it.postQty or 0)), limit
	end

	local QUALITY_HEX_FALLBACK = {
		[0] = "9d9d9d",
		[1] = "ffffff",
		[2] = "1eff00",
		[3] = "0070dd",
		[4] = "a335ee",
		[5] = "ff8000",
		[6] = "e6cc80",
		[7] = "00ccff",
	}

	function OrderFlow.FormatSellItemTitle(item)
		if not tableValue(item) then return "" end
		local base = tostring(item.name or "Item")
		local _, petLvl = extractBattlePetInfo(item.itemLink)
		local cid = item.classID
		local ilvl = safeNumber(item.itemLevel) or 0
		if (cid == nil or ilvl <= 0 or item.quality == nil) and item.itemID and item.itemID > 0 then
			local meta = resolveSellItemInfoSafe(item.itemID, item.itemLink)
			if cid == nil then cid = meta.classID; item.classID = cid end
			if ilvl <= 0 and (meta.itemLevel or 0) > 0 then ilvl = meta.itemLevel; item.itemLevel = ilvl end
			if item.quality == nil and meta.quality ~= nil then item.quality = meta.quality end
		end
		if petLvl and petLvl > 0 then
			base = string.format("%s (%d)", base, math.floor(petLvl))
		elseif isSellEquipmentClass(cid) and ilvl > 0 then
			base = string.format("%s (%d)", base, math.floor(ilvl))
		end
		local q = math.floor(safeNumber(item.quality) or 1)
		local qColors = _G.ITEM_QUALITY_COLORS
		local qc = type(qColors) == "table" and qColors[q] or nil
		if qc and qc.color and type(qc.color.WrapTextInColorCode) == "function" then
			local okW, wrapped = pcall(qc.color.WrapTextInColorCode, qc.color, base)
			if okW and type(wrapped) == "string" then return wrapped end
		elseif qc and type(qc.hex) == "string" and qc.hex ~= "" then
			return qc.hex .. base .. "|r"
		end
		local hex = QUALITY_HEX_FALLBACK[q] or "ffffff"
		return "|cff" .. hex .. base .. "|r"
	end

	local function applySellUndercut(basePrice, undercutMode, undercutPct)
		local p = math.max(1, math.floor(safeNumber(basePrice) or 1))
		if undercutMode == "match" then
			return p
		elseif undercutMode == "1c" then
			return math.max(1, p - 1)
		elseif undercutMode == "1s" then
			return math.max(1, p - 100)
		elseif undercutMode == "pct" then
			local pct = math.max(0, math.min(50, safeNumber(undercutPct) or 1))
			return math.max(1, math.floor(p * (100 - pct) / 100))
		end
		return p
	end

	function OrderFlow.CalculateItemPriceFromPrice(basePrice, undercutMode, undercutPct)
		local sl = orderFlow.stages.sell
		local mode = undercutMode or (sl and sl.undercutMode) or "match"
		local pct = undercutPct or (sl and sl.undercutPct) or 1
		return applySellUndercut(basePrice, mode, pct)
	end

	selectNextPendingSellInternal = function(fromIndex, channelFilter)
		local sl = orderFlow.stages.sell
		local n = #(sl.items or {})
		if n == 0 then sl.activeIndex = 1; return nil end
		local start = fromIndex or sl.activeIndex or 1
		for offset = 0, n - 1 do
			local idx = ((start - 1 + offset) % n) + 1
			local it = sl.items[idx]
			if it and (it.remaining or 0) > 0 and it.status ~= "done" and it.status ~= "skipped" then
				if not channelFilter or it.channel == channelFilter then
					sl.activeIndex = idx
					return idx
				end
			end
		end
		return nil
	end

	function OrderFlow.HasOtherPendingSellItem(index)
		local sl = orderFlow.stages.sell
		local idx = index or (sl and sl.activeIndex) or 1
		for i, it in ipairs((sl and sl.items) or {}) do
			if i ~= idx and it and (it.remaining or 0) > 0 and it.status ~= "done" and it.status ~= "skipped" then
				return true
			end
		end
		return false
	end

	function OrderFlow.IsSellItemEquipment(it)
		if not tableValue(it) then return false end
		if it.isEquipment ~= nil then return it.isEquipment == true end
		if it.isCommodity == true then return false end
		local cid = safeNumber(it.classID)
		if cid ~= nil then return isSellEquipmentClass(cid) end
		local itemID = math.floor(safeNumber(it.itemID) or 0)
		if itemID > 0 then
			local ci = _G.C_Item
			local instFn = (ci and readable(ci.GetItemInfoInstant) and ci.GetItemInfoInstant)
				or (readable(_G.GetItemInfoInstant) and _G.GetItemInfoInstant)
				or nil
			if type(instFn) == "function" then
				local okI, _, _, _, _, _, instCid = pcall(instFn, it.itemLink or itemID)
				local nc = okI and safeNumber(instCid) or nil
				if nc ~= nil then
					return isSellEquipmentClass(nc)
				end
			end
			local meta = resolveSellItemInfoSafe(itemID, it.itemLink)
			if meta and meta.classID ~= nil then
				return isSellEquipmentClass(meta.classID)
			end
			local bc = tableValue(ns.BoECatalog)
			if bc and type(bc.IsLoaded) == "function" and bc.IsLoaded() == true then
				if type(bc.GetItemIfLoaded) == "function" then
					local okB, bRec = pcall(bc.GetItemIfLoaded, itemID)
					if okB and tableValue(bRec) then
						local bcid = safeNumber(bRec.classID)
						return (bcid == nil) or isSellEquipmentClass(bcid)
					end
				end
				if type(bc.GetBaseItemLevel) == "function" then
					local okBL, bIlvl = pcall(bc.GetBaseItemLevel, itemID)
					if okBL and safeNumber(bIlvl) and bIlvl > 0 then
						return true
					end
				end
			end
			local ad = tableValue(ns.ArmoryData)
			if ad and type(ad.IsLoaded) == "function" and ad.IsLoaded() == true
				and type(ad.GetItem) == "function" then
				local okA, aRec = pcall(ad.GetItem, itemID)
				if okA and tableValue(aRec) then
					return true
				end
			end
		end
		return false
	end

	function OrderFlow.GetEffectiveSellDuration(it)
		local sl = orderFlow.stages.sell
		local rawDur
		if it and OrderFlow.IsSellItemEquipment(it) then
			rawDur = sl and safeNumber(sl.equipDuration)
		else
			rawDur = sl and safeNumber(sl.duration)
		end
		local d = math.floor(rawDur or 2)
		if d ~= 1 and d ~= 2 and d ~= 3 then d = 2 end
		return d
	end

	function OrderFlow.SetSellDuration(durIdx, targetItem)
		local sl = orderFlow.stages.sell
		local d = math.floor(safeNumber(durIdx) or 2)
		if d ~= 1 and d ~= 2 and d ~= 3 then d = 2 end
		local it = targetItem or (sl.items and sl.items[sl.activeIndex])
		if it and OrderFlow.IsSellItemEquipment(it) then
			sl.equipDuration = d
		else
			sl.duration = d
		end
		sl.warningConfirm = nil
		notifyOrderFlow()
		return d
	end

	function OrderFlow.SetSellUndercutMode(mode)
		local sl = orderFlow.stages.sell
		if mode ~= "match" and mode ~= "1c" and mode ~= "1s" and mode ~= "pct" then
			return sl.undercutMode or "match"
		end
		sl.undercutMode = mode
		sl.warningConfirm = nil
		local it = sl.items and sl.items[sl.activeIndex]
		if it and it.customPrice ~= nil then
			if it.selectedListingPrice and it.selectedListingPrice > 0
				and not it.selectedListingForceMatch and not it.selectedListingIsOwn then
				if it.selectedListingIsBidOnly and not OrderFlow.IsSellItemCommodity(it) then
					local newBid = OrderFlow.CalculateItemPriceFromPrice(it.selectedListingPrice, sl.undercutMode)
					it.customPrice = 0
					it.bidPrice = OrderFlow.NormalizeSellPrice(newBid)
				else
					local newBuyout = OrderFlow.CalculateItemPriceFromPrice(it.selectedListingPrice, sl.undercutMode)
					it.customPrice = OrderFlow.NormalizeSellPrice(newBuyout)
					if not OrderFlow.IsSellItemCommodity(it) then
						local existingBid = safeNumber(it.bidPrice) or 0
						if existingBid >= it.customPrice then
							it.bidPrice = 0
						end
					end
				end
			else
				setSellNotice("Rule saved; price locked by Custom override (click Custom to reset to Live AH).", "info")
			end
		end
		notifyOrderFlow()
		return sl.undercutMode
	end

	function OrderFlow.CycleSellUndercutMode()
		local sl = orderFlow.stages.sell
		local cur = sl.undercutMode or "match"
		local nextMode = "match"
		for i, m in ipairs(SELL_UNDERCUT_ORDER) do
			if m == cur then
				nextMode = SELL_UNDERCUT_ORDER[(i % #SELL_UNDERCUT_ORDER) + 1]
				break
			end
		end
		return OrderFlow.SetSellUndercutMode(nextMode)
	end

	function OrderFlow.SetSellItemQty(index, qty)
		local sl = orderFlow.stages.sell
		local idx = index or sl.activeIndex
		local it = sl.items[idx]
		if not it then return false end
		sl.warningConfirm = nil
		local rawQ = math.max(0, math.floor((safeNumber(qty) or 0) + 0.5))
		if it.channel == "vendor" then
			local q = math.max(1, rawQ)
			it.remaining = q
			it.totalQty = (it.soldQty or 0) + q
			it.needed = it.totalQty
			it.postQty = q
			it.customQty = true
			if it.itemID and it.itemID > 0 then
				it.inBags = getSellableBagCount(it.itemID, true, it.itemLink)
			end
			if it.status == "done" or it.status == "skipped" then
				it.status = "pending"
			end
			notifyOrderFlow()
			return true
		end
		local limit = OrderFlow.GetSellPostLimit(it)
		local clamped = (limit > 0) and math.min(rawQ, limit) or 0
		it.postQty = clamped
		it.customQty = true
		if it.itemID and it.itemID > 0 then
			it.inBags = getSellableBagCount(it.itemID, false, it.itemLink, false, it.isCommodity == true)
		end
		if clamped > 0 then
			if it.status == "done" or it.status == "skipped" then
				it.status = "pending"
			end
			if (it.remaining or 0) < clamped then
				it.remaining = clamped
				it.totalQty = (it.soldQty or 0) + clamped
				it.needed = it.totalQty
			end
		end
		notifyOrderFlow()
		return true
	end

	function OrderFlow.SetSellItemMaxQty(index)
		local sl = orderFlow.stages.sell
		local idx = index or sl.activeIndex
		local it = sl.items[idx]
		if not it then return false end
		local limit = OrderFlow.GetSellPostLimit(it)
		if limit <= 0 then return false end
		return OrderFlow.SetSellItemQty(idx, limit)
	end

	function OrderFlow.SetSellItemPrice(index, buyoutCopper, bidCopper, keepSelectedListing)
		local sl = orderFlow.stages.sell
		local idx = index or sl.activeIndex
		local it = sl.items[idx]
		if not it then return false end
		sl.warningConfirm = nil
		local isComm = OrderFlow.IsSellItemCommodity(it)
		if buyoutCopper == nil then
			it.customPrice = nil
		else
			local normBuyout = OrderFlow.NormalizeSellPrice(buyoutCopper)
			if isComm and normBuyout <= 0 then
				it.customPrice = nil
			else
				it.customPrice = normBuyout
			end
		end
		if buyoutCopper == nil or not keepSelectedListing then
			it.selectedListingPrice = nil
			it.selectedListingForceMatch = nil
			it.selectedListingIsOwn = nil
			it.selectedListingIsBidOnly = nil
		end
		if isComm then
			it.bidPrice = 0
			it.bidFromListing = false
		elseif bidCopper ~= nil then
			it.bidPrice = OrderFlow.NormalizeSellPrice(bidCopper)
			if not keepSelectedListing then
				it.bidFromListing = false
			end
		elseif buyoutCopper == nil and it.bidFromListing then
			it.bidPrice = 0
			it.bidFromListing = false
		end
		notifyOrderFlow()
		return true
	end

	function OrderFlow.SetSellItemBidPrice(index, bidCopper)
		local sl = orderFlow.stages.sell
		local idx = index or sl.activeIndex
		local it = sl.items[idx]
		if not it then return false end
		sl.warningConfirm = nil
		if OrderFlow.IsSellItemCommodity(it) then
			it.bidPrice = 0
			it.bidFromListing = false
			return false
		end
		it.bidPrice = OrderFlow.NormalizeSellPrice(bidCopper)
		it.bidFromListing = false
		notifyOrderFlow()
		return true
	end

	function OrderFlow.SelectSellListingPrice(listingRow, forceMatch)
		local sl = orderFlow.stages.sell
		local it = sl and sl.items and sl.items[sl.activeIndex]
		if not it or it.status == "done" or (it.remaining or 0) <= 0 or not tableValue(listingRow) then return false end
		local isComm = OrderFlow.IsSellItemCommodity(it)
		local rawBuyout = safeNumber(listingRow.price)
		local rawBid = safeNumber(listingRow.bidPrice)
		local isOwnerRow = readable(listingRow.containsOwnerItem) and listingRow.containsOwnerItem == true
		local shouldUndercut = (forceMatch ~= true) and (not isOwnerRow)
		if (not isComm) and (not rawBuyout or rawBuyout <= 0) and rawBid and rawBid > 0 then
			local normBid = OrderFlow.NormalizeSellPrice(rawBid)
			local newBid = shouldUndercut and OrderFlow.CalculateItemPriceFromPrice(normBid) or normBid
			it.selectedListingPrice = normBid
			it.selectedListingForceMatch = (forceMatch == true)
			it.selectedListingIsOwn = isOwnerRow
			it.selectedListingIsBidOnly = true
			it.bidFromListing = true
			return OrderFlow.SetSellItemPrice(sl.activeIndex, 0, newBid, true)
		end
		local basePrice = rawBuyout
		if not basePrice or basePrice <= 0 then
			basePrice = rawBid
		end
		if not basePrice or basePrice <= 0 then return false end
		local normBase = OrderFlow.NormalizeSellPrice(basePrice)
		local newBuyout = shouldUndercut
			and OrderFlow.CalculateItemPriceFromPrice(normBase)
			or normBase
		local newBid = 0
		local fromListing = false
		if not isComm then
			local rowBid = rawBid or 0
			local existingBid = safeNumber(it.bidPrice) or 0
			if rowBid > 0 and rowBid < newBuyout then
				newBid = OrderFlow.NormalizeSellPrice(rowBid)
				fromListing = true
			elseif rowBid <= 0 and (not it.bidFromListing) and existingBid > 0 and existingBid < newBuyout then
				newBid = OrderFlow.NormalizeSellPrice(existingBid)
				fromListing = false
			else
				newBid = 0
				fromListing = false
			end
		end
		it.selectedListingPrice = normBase
		it.selectedListingForceMatch = (forceMatch == true)
		it.selectedListingIsOwn = isOwnerRow
		it.selectedListingIsBidOnly = false
		it.bidFromListing = fromListing
		return OrderFlow.SetSellItemPrice(sl.activeIndex, newBuyout, newBid, true)
	end

	local function isExclusivelyOwnRow(r, isComm)
		if not tableValue(r) then return false end
		local isOwn = (readable(r.containsOwnerItem) and r.containsOwnerItem == true)
			or (readable(r.containsAccountItem) and r.containsAccountItem == true)
		if isComm then
			local ownQ = math.max(0, math.floor(safeNumber(r.numOwnerItems) or 0))
			local totQ = math.max(1, math.floor(safeNumber(r.quantity) or 1))
			if (not isOwn) and ownQ > 0 and r.containsOwnerItem == nil and r.containsAccountItem == nil then
				isOwn = true
			end
			return isOwn and (ownQ >= totQ)
		end
		return isOwn
	end
	OrderFlow.IsExclusivelyOwnRow = isExclusivelyOwnRow

	-- Hoisted zero-allocation scratch tables & shield helpers packed onto OrderFlow._sh (+0 active locals)
	OrderFlow._sh = {
		bodyOpts = {},
		shieldOpts = {},
		costOpts = { channel = "ah" },
	}

	function OrderFlow._sh.isShieldedPricingState(st)
		return st == "lowball_wick"
			or st == "lowball_wick_solo"
			or st == "upward_spike"
			or st == "sandwich_clamped"
			or st == "self_lowball"
	end

	function OrderFlow._sh.isSellItemRandomSuffixBoE(item)
		if not tableValue(item) then return false, 0, false end
		local isEquip = OrderFlow.IsSellItemEquipment(item)
		if not isEquip then return false, 0, false end
		local suffixID = math.floor(safeNumber(item.suffixID, true) or 0)
		local ad = tableValue(ns.ArmoryData)
		if suffixID == 0 and readable(item.itemLink) and type(item.itemLink) == "string" and item.itemLink ~= "" then
			if ad and type(ad.ResolveSuffixFromLink) == "function" then
				local okS, _, _, linkSuf = pcall(ad.ResolveSuffixFromLink, item.itemLink)
				local nsuf = okS and safeNumber(linkSuf, true) or nil
				if nsuf and nsuf ~= 0 then suffixID = math.floor(nsuf) end
			else
				local rawSuf = item.itemLink:match("item:%d+:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:([%-]?%d+)")
				if rawSuf then
					local nsuf = tonumber(rawSuf)
					if nsuf and nsuf ~= 0 then suffixID = math.floor(nsuf) end
				end
			end
		end
		if suffixID ~= 0 then
			return true, suffixID, true
		end
		local itemID = math.floor(safeNumber(item.itemID) or 0)
		local dynFlags = nil
		if itemID > 0 and ad then
			if type(ad.GetSellPriceIfLoaded) == "function" then
				local okD, _, df = pcall(ad.GetSellPriceIfLoaded, itemID)
				if okD and safeNumber(df) then dynFlags = safeNumber(df) end
			end
			if dynFlags == nil and type(ad.GetItem) == "function"
				and (type(ad.IsLoaded) ~= "function" or ad.IsLoaded() == true) then
				local okI, rec = pcall(ad.GetItem, itemID)
				if okI and tableValue(rec) then
					dynFlags = safeNumber(rec.dynFlags) or 0
				end
			end
			if dynFlags == nil and type(ad.GetItemSuffixPool) == "function" then
				local okP, pool = pcall(ad.GetItemSuffixPool, itemID)
				if okP and tableValue(pool) and next(pool) ~= nil then
					dynFlags = 1
				end
			end
		end
		return ((dynFlags or 0) > 0), suffixID, true
	end

	function OrderFlow._sh.resolveSellCutRateFast(econKey, isVendor)
		if isVendor then return 0 end
		local cutRate = (type(ns.GetDynamicAHCut) == "function" and safeNumber(ns.GetDynamicAHCut(econKey))) or 0.05
		if cutRate < 0 or cutRate >= 1 then cutRate = 0.05 end
		return cutRate
	end

	-- Zero-alloc steady-state cached scalar cost basis resolver for hot Sell Tab calls
	function OrderFlow._sh.resolveCachedSellCostScalars(item, econKey, cutRate)
		if not tableValue(item) or not item.itemID or item.itemID <= 0 then
			return 0, false, true, false, 0
		end
		local store = (tableValue(ns.Analytics) and tableValue(ns.Analytics.Store)) or nil
		local accVer = (store and (store.accountingVersion or store.version)) or 0
		local priceRev = ns.priceCacheEpoch or 0
		local recRev = ns.recipeStateEpoch or 0
		local spRev = (tableValue(ns.StockPortfolioModel) and ns.StockPortfolioModel._mutationRev) or 0
		local fnRef = ns.GetItemCostBasis
		local chan = item.channel or "ah"
		local manCost = item.costBasis
		if item._scFn == fnRef and item._scID == item.itemID and item._scAcc == accVer
			and item._scPr == priceRev and item._scRec == recRev and item._scSp == spRev
			and item._scCut == cutRate and item._scManual == manCost
			and item._scChan == chan and item._scLink == item.itemLink
			and item._scEcon == econKey then
			return item._scUnit or 0, item._scIsLoot == true, item._scIsZero == true,
				item._scIsShared == true, item._scBE or 0
		end
		local unitCost, isLoot, isZero = 0, false, true
		if type(fnRef) == "function" then
			local cOpts = OrderFlow._sh.costOpts
			cOpts.channel = chan
			local okC, rawU, kind = pcall(fnRef, item.itemID, econKey, cOpts)
			local nu = okC and safeNumber(rawU) or nil
			if nu and nu >= 0 then
				unitCost = math.floor(nu + 0.5)
				isLoot = (kind == "loot")
				isZero = (unitCost == 0)
			end
		end
		if isZero and (not isLoot) and safeNumber(manCost) and manCost > 0 then
			unitCost = math.floor(manCost + 0.5)
			isZero = false
		end
		local isShared = OrderFlow._sh.isSellItemRandomSuffixBoE(item)
		local costBE = 0
		if unitCost > 0 and (not isLoot) and (not isZero) then
			if ns.MarketDefense and type(ns.MarketDefense.ComputeBreakEvenCopper) == "function" then
				costBE = ns.MarketDefense.ComputeBreakEvenCopper(unitCost, cutRate)
			else
				costBE = math.ceil(unitCost / math.max(0.01, 1 - cutRate))
			end
		end
		item._scFn = fnRef
		item._scID = item.itemID
		item._scAcc = accVer
		item._scPr = priceRev
		item._scRec = recRev
		item._scSp = spRev
		item._scCut = cutRate
		item._scManual = manCost
		item._scChan = chan
		item._scLink = item.itemLink
		item._scEcon = econKey
		item._scUnit = unitCost
		item._scIsLoot = isLoot
		item._scIsZero = isZero
		item._scIsShared = isShared
		item._scBE = costBE
		return unitCost, isLoot, isZero, isShared, costBE
	end

	function OrderFlow.SetSellShieldBypass(index, bypass)
		local sl = orderFlow.stages.sell
		if not sl or not sl.items then return false end
		local idx = index or sl.activeIndex
		local it = sl.items[idx]
		if not it then return false end
		local wantBypass = (bypass == true)
		it.shieldBypassed = wantBypass
		it.customPrice = nil
		it.selectedListingPrice = nil
		it.selectedListingForceMatch = nil
		it.selectedListingIsOwn = nil
		it.selectedListingIsBidOnly = nil
		sl.warningConfirm = nil
		local bypassMsg = (it.shieldState == "self_lowball")
			and "Shield ignored: matching own listing."
			or "Shield ignored: using Ask #1."
		setSellNotice(
			wantBypass and bypassMsg or "Lowball Shield re-enabled.",
			wantBypass and "warning" or "info"
		)
		notifyOrderFlow()
		return true
	end

	function OrderFlow.ApplySellBodyPrice(index)
		local sl = orderFlow.stages.sell
		if not sl or not sl.items then return false end
		local idx = index or sl.activeIndex
		local it = sl.items[idx]
		local bp = it and safeNumber(it.shieldBodyPrice) or nil
		if not (it and bp and bp > 0) then return false end
		return OrderFlow.SetSellItemPrice(idx, math.floor(bp + 0.5), nil)
	end

	function OrderFlow.IsSellItemBelowBreakEven(itemOrIndex, opts)
		local sl = orderFlow.stages.sell
		local it = type(itemOrIndex) == "table" and itemOrIndex
			or (sl and sl.items and sl.items[itemOrIndex or sl.activeIndex])
		if not tableValue(it) or it.channel == "vendor" then return false, 0, 0, 0 end
		local isComm = OrderFlow.IsSellItemCommodity(it)
		local buyout, _, bid = OrderFlow.ComputeSellUnitPrice(it)
		if type(opts) == "table" then
			if opts.unitPrice ~= nil then buyout = math.max(0, math.floor(safeNumber(opts.unitPrice) or 0)) end
			if opts.bidPrice ~= nil then bid = math.max(0, math.floor(safeNumber(opts.bidPrice) or 0)) end
		end
		if isComm then bid = 0 end
		local effP = (buyout > 0) and buyout or bid
		if effP <= 0 then return false, 0, 0, 0 end
		local econKey = (type(opts) == "table") and opts.econKey or nil
		local sh = OrderFlow._sh
		local cutRate = sh.resolveSellCutRateFast(econKey, false)
		local unitCost, isLoot, isZero, isShared = sh.resolveCachedSellCostScalars(it, econKey, cutRate)
		local md = ns.MarketDefense
		if md and type(md.CheckSellBreakEven) == "function" then
			local isBelow, costBE, _, _, netUnit, lossUnit = md.CheckSellBreakEven(
				effP, nil, unitCost, cutRate, isLoot, isZero, isShared, false)
			return isBelow, costBE, netUnit, lossUnit
		end
		return false, 0, 0, 0
	end

	function OrderFlow.ComputeSellUnitPrice(item)
		if not tableValue(item) then return 0, "none", 0 end
		local sl = orderFlow.stages.sell
		local sh = OrderFlow._sh
		local isComm = OrderFlow.IsSellItemCommodity(item)
		local bid = isComm and 0 or math.max(0, math.floor(safeNumber(item.bidPrice) or 0))
		if item.customPrice ~= nil then
			return math.max(0, math.floor(safeNumber(item.customPrice) or 0)), "custom", bid
		end

		local db = tableValue(_G.MerchantMasterDB)
		local forceBeClamp = (db ~= nil and db.sellBeFloorClamp == true)
		local md = ns.MarketDefense
		local checkBE = md and md.CheckSellBreakEven

		-- Priority 2: Active Lowball / Spike Shield anchor
		local shState = item.shieldState
		if item.shieldBypassed ~= true and sh.isShieldedPricingState(shState) then
			local shAnchor = safeNumber(item.shieldAnchorPrice)
			if shAnchor and shAnchor > 0 then
				local srcTag = (shState == "upward_spike" or shState == "sandwich_clamped")
					and "shield_spike" or "shield_bait"
				if item.shieldAnchorIsSynthetic == true then
					return math.max(1, math.floor(shAnchor + 0.5)), srcTag, bid
				end
				local out = applySellUndercut(shAnchor, sl.undercutMode or "match", sl.undercutPct or 1)
				if checkBE then
					local cutRate = sh.resolveSellCutRateFast(nil, item.channel == "vendor")
					local uCost, isLoot, isZero, isShared = sh.resolveCachedSellCostScalars(item, nil, cutRate)
					if uCost > 0 and not isLoot and not isZero and not isShared then
						local _, _, clamped = checkBE(out, shAnchor, uCost, cutRate, isLoot, isZero, isShared, forceBeClamp)
						if clamped and clamped > 0 then out = clamped end
					end
				end
				return out, srcTag, bid
			end
		end

		-- Priority 2b: Bid-only market (never auto-fill raw starting bid into Buyout)
		if shState == "bid_only" then
			local shAnchor = safeNumber(item.shieldAnchorPrice)
			if shAnchor and shAnchor > 0 then
				return math.max(1, math.floor(shAnchor + 0.5)), "market_db", bid
			end
			return 0, "none", bid
		end

		-- Priority 3: Live AH Ask #1 (own top, normal undercut, bypassed shield, or deep wall)
		local live = safeNumber(item.liveUnit)
		if live and live > 0 then
			if item.liveIsOwn then
				return math.max(1, math.floor(live)), "live_own", bid
			end
			local out = applySellUndercut(live, sl.undercutMode or "match", sl.undercutPct or 1)
			if checkBE then
				local cutRate = sh.resolveSellCutRateFast(nil, item.channel == "vendor")
				local uCost, isLoot, isZero, isShared = sh.resolveCachedSellCostScalars(item, nil, cutRate)
				if uCost > 0 and not isLoot and not isZero and not isShared then
					local _, _, clamped = checkBE(out, live, uCost, cutRate, isLoot, isZero, isShared, forceBeClamp)
					if clamped and clamped > 0 then out = clamped end
				end
			end
			local srcTag = (item.shieldBypassed == true) and "shield_bypass"
				or ((shState == "deep_lowball_wall") and "shield_wall" or "live_ah")
			return out, srcTag, bid
		end

		-- Priority 4: Canonical market_db (NEVER pool base-ID snapshots onto random-suffix BoEs!)
		local isRandSuf, sufID, isEq = sh.isSellItemRandomSuffixBoE(item)
		if isRandSuf then
			if item.itemID and ns.Pricing and type(ns.Pricing.GetNormalizedBodyPrice) == "function" then
				local bOpts = sh.bodyOpts
				bOpts.econKey = nil
				bOpts.isRandomSuffixBoE = true
				bOpts.itemLink = item.itemLink
				bOpts.itemLevel = item.itemLevel
				bOpts.suffixID = sufID
				bOpts.isEquip = isEq
				bOpts.conservativeAsk = false
				bOpts.allowMarketValueFloor = false
				local bp, _, _, bSrc = ns.Pricing.GetNormalizedBodyPrice(item.itemID, bOpts)
				if bp and bp > 0 then
					item.marketRef = bp
					item.marketRefSource = bSrc or "ef_variant"
					return bp, "market_db", bid
				end
			end
			if (item.marketRefSource == "ef_variant" or item.marketRefSource == "ef_personal") then
				local mref = math.floor(safeNumber(item.marketRef) or 0)
				if mref > 0 then return mref, "market_db", bid end
			end
		else
			local can = (item.itemID and ns.GetCanonicalItemPrice) and ns.GetCanonicalItemPrice(item.itemID) or nil
			if can and safeNumber(can.price) and can.price > 0 then
				local cp = math.floor(can.price + 0.5)
				if ns.Pricing and type(ns.Pricing.GetNormalizedBodyPrice) == "function"
					and (can.kind == "live" or can.kind == "snap") and (safeNumber(can.listed) or 99) <= 2 then
					local bp = ns.Pricing.GetNormalizedBodyPrice(item.itemID)
					if bp and bp > 0 and cp >= bp * 2.0 then
						cp = math.max(1, math.floor(bp * 1.50 + 0.5))
					end
				end
				item.marketRef = cp
				item.marketRefSource = can.kind or "snap"
				return cp, "market_db", bid
			end
			local mref = math.floor(safeNumber(item.marketRef) or 0)
			if mref > 0 then
				return mref, "market_db", bid
			end
		end
		local vs = math.floor(safeNumber(item.vendorSell) or 0)
		if vs > 0 then
			return vs * 2, "vendor_fallback", bid
		end
		return 0, "none", bid
	end

	do
		local function resolveSellEconKey(econKey)
			if readable(econKey) and type(econKey) == "string" and econKey ~= "" then
				local low = econKey:lower()
				if low ~= "auto" and low ~= "tsm_alt" and low ~= "region" then
					return econKey
				end
			end
			if type(ns.ResolveEconKey) == "function" then
				local ok, resolved = pcall(ns.ResolveEconKey, nil)
				if ok and readable(resolved) and type(resolved) == "string" and resolved ~= "" then
					return resolved
				end
			end
			if type(ns.CurrentEconomyInfo) == "function" then
				local ok, info = pcall(ns.CurrentEconomyInfo)
				local ek = (ok and tableValue(info)) and (info.effectiveKey or info.key) or nil
				if readable(ek) and type(ek) == "string" and ek ~= "" then
					return ek
				end
			end
			if type(ns.DetectActiveEconomy) == "function" then
				local ok, det = pcall(ns.DetectActiveEconomy)
				if ok and readable(det) and type(det) == "string" and det ~= "" then
					return det
				end
			end
			return nil
		end

		local function resolveSellCutRate(econKey)
			if type(ns.GetDynamicAHCut) == "function" then
				local ok, c = pcall(ns.GetDynamicAHCut, econKey)
				local n = ok and safeNumber(c) or nil
				if n and n >= 0 and n < 0.99 then
					return n
				end
			end
			if type(ns.IsNeutralEconKey) == "function" and ns.IsNeutralEconKey(econKey) == true then
				return 0.15
			end
			if type(ns.IsNeutralAHActive) == "function" and ns.IsNeutralAHActive(econKey) == true then
				return 0.15
			end
			return 0.05
		end

		local function calcCostBreakEven(unitCost, cutRate)
			if not unitCost or unitCost <= 0 then return 0 end
			if not cutRate or cutRate <= 0 then return unitCost end
			local mult = 1 - cutRate
			if mult <= 0 then return unitCost end
			local be = math.max(1, math.ceil(unitCost / mult))
			if math.floor(be * mult + 1e-9) < unitCost then be = be + 1 end
			if be > 1 and math.floor((be - 1) * mult + 1e-9) >= unitCost then be = be - 1 end
			return be
		end

		local function roundUpNice(copper)
			local c = math.max(1, math.ceil(copper))
			local step = (c < 500 and 1) or (c < 5000 and 100) or (c < 50000 and 500) or 2500
			return math.ceil(c / step) * step
		end

		local function readDailyMedian7d(itemID, econKey)
			if not itemID or itemID <= 0 or type(econKey) ~= "string" or econKey == "" then
				return nil, 0
			end
			local db = tableValue(_G.MerchantMasterDB)
			local daily = db and tableValue(db.ahDaily)
			local econDaily = daily and tableValue(daily[econKey])
			local raw = econDaily and econDaily[itemID]
			if raw == nil then return nil, 0 end
			local buckets = (MarketScan.ReadDaily and MarketScan.ReadDaily(raw)) or tableValue(raw)
			if not tableValue(buckets) or #buckets == 0 then return nil, 0 end
			local nowTs = (type(time) == "function" and safeNumber(time()))
				or (type(os) == "table" and type(os.time) == "function" and safeNumber(os.time()))
				or 0
			local curDay = (nowTs > 0) and math.floor(nowTs / 86400) or 0
			local byDay = {}
			for i = 1, #buckets do
				local b = buckets[i]
				local d = tableValue(b) and safeNumber(b.d)
				if d and d % 1 == 0 and (curDay <= 0 or (d >= curDay - 7 and d <= curDay)) then
					local p = safeNumber(b.lastP)
					if not p or p <= 0 then p = safeNumber(b.price) end
					if not p or p <= 0 then p = safeNumber(b.obsP) end
					if not p or p <= 0 then p = safeNumber(b.minP) end
					if p and p > 0 then
						byDay[d] = math.floor(p + 0.5)
					end
				end
			end
			local prices = {}
			for _, p in pairs(byDay) do
				prices[#prices + 1] = p
			end
			local n = #prices
			if n == 0 then return nil, 0 end
			table.sort(prices)
			local mid = math.floor(n / 2)
			local med = ((n % 2) == 1) and prices[mid + 1] or math.floor((prices[mid] + prices[mid + 1]) * 0.5 + 0.5)
			return med, n
		end

		function OrderFlow.ComputeSellDeposit(item, durIdx, qty, econKey)
			if not tableValue(item) then return 0, false end
			local d = math.floor(safeNumber(durIdx) or OrderFlow.GetEffectiveSellDuration(item) or 2)
			if d ~= 1 and d ~= 2 and d ~= 3 then d = 2 end
			local count = math.max(0, math.floor(safeNumber(qty) or 0))
			if count <= 0 then return 0, false end
			local explicitNeutral = (econKey ~= nil and type(ns.IsNeutralEconKey) == "function" and ns.IsNeutralEconKey(econKey) == true)
			local ah = _G.C_AuctionHouse
			if atAH() and ah then
				local allowLive = true
				if explicitNeutral then
					local se = tableValue(ns.SniperEngine)
					allowLive = (se ~= nil and type(se.IsNeutralAH) == "function" and select(2, pcall(se.IsNeutralAH)) == true)
				end
				if allowLive then
					local bagInfo = (item.itemID and item.itemID > 0) and findSellableBagSlot(item.itemID, 1, item.itemLink) or nil
					if bagInfo and bagInfo.isCommodity and type(ah.CalculateCommodityDeposit) == "function" then
						local ok, dep = pcall(ah.CalculateCommodityDeposit, item.itemID, d, count)
						local n = ok and safeNumber(dep) or nil
						if n and n >= 0 then return OrderFlow.NormalizeSellPrice(n), true end
					elseif bagInfo and (not bagInfo.isCommodity) and bagInfo.location and type(ah.CalculateItemDeposit) == "function" then
						local ok, dep = pcall(ah.CalculateItemDeposit, bagInfo.location, d, count)
						local n = ok and safeNumber(dep) or nil
						if n and n >= 0 then return OrderFlow.NormalizeSellPrice(n), true end
					elseif (not bagInfo) and item.itemID and item.itemID > 0 and OrderFlow.IsSellItemCommodity(item)
						and type(ah.CalculateCommodityDeposit) == "function" then
						local ok, dep = pcall(ah.CalculateCommodityDeposit, item.itemID, d, count)
						local n = ok and safeNumber(dep) or nil
						if n and n >= 0 then return OrderFlow.NormalizeSellPrice(n), true end
					end
				end
			end
			local effEcon = (econKey ~= nil) and econKey or resolveSellEconKey(nil)
			local isNeutral = explicitNeutral
				or (type(ns.IsNeutralAHActive) == "function" and ns.IsNeutralAHActive(effEcon) == true)
				or (type(ns.IsNeutralEconKey) == "function" and ns.IsNeutralEconKey(effEcon) == true)
			local durRec = ns.POST_DURATIONS and ns.POST_DURATIONS[d]
			local baseMult = (durRec and safeNumber(durRec.mult)) or ((d == 1 and 0.05) or (d == 2 and 0.20) or 0.60)
			local mult = isNeutral
				and ((durRec and safeNumber(durRec.neutralMult)) or (baseMult * 5))
				or baseMult
			local sell = safeNumber(item.vendorSell) or 0
			if sell <= 0 and item.itemID and ns.GetVendorSellPrice then
				local okV, v = pcall(ns.GetVendorSellPrice, item.itemID)
				if okV and safeNumber(v) and v > 0 then sell = v end
			end
			local dep = (sell > 0) and math.max(100, math.floor(sell * count * mult + 0.5)) or 100
			return OrderFlow.NormalizeSellPrice(dep), false
		end

		function OrderFlow.ResolveSellSuggestRef(it, costRef, econKey)
			if not tableValue(it) or it.channel == "vendor" or it.isSoulbound == true then
				return nil
			end
			local sl = orderFlow.stages and orderFlow.stages.sell
			local itemID = math.floor(safeNumber(it.itemID) or 0)
			local effEcon = resolveSellEconKey(econKey)
			local cutRate = resolveSellCutRate(effEcon or econKey)
			local hasCost = (tableValue(costRef) and safeNumber(costRef.unitCost) ~= nil) and true or false
			local costPerUnit = hasCost and math.max(0, math.floor(safeNumber(costRef.unitCost) + 0.5)) or 0
			local vendorSell = 0
			if it.vendorSell ~= nil then
				vendorSell = math.max(0, math.floor((safeNumber(it.vendorSell) or 0) + 0.5))
			elseif itemID > 0 and type(ns.GetVendorSellPrice) == "function" then
				local okV, v = pcall(ns.GetVendorSellPrice, itemID)
				local vn = okV and safeNumber(v) or nil
				if vn and vn > 0 then
					vendorSell = math.floor(vn + 0.5)
				end
			end
			local costBE = (costPerUnit > 0) and calcCostBreakEven(costPerUnit, cutRate) or 0
			local vendorBE = (vendorSell > 0) and calcCostBreakEven(vendorSell, cutRate) or 0
			local floorCopper = math.max(costBE, vendorBE)

			local hintQty = safeNumber(it.postQty)
			local livePostQty = (OrderFlow.GetSellPostQty and safeNumber(OrderFlow.GetSellPostQty(it))) or 0
			if livePostQty <= 0 and hintQty and hintQty > 0 and it.remaining == nil and it.postQty == 0 then
				it.postQty = hintQty
			end
			local postQty = math.max(1, math.floor((livePostQty > 0 and livePostQty) or (hintQty and hintQty > 0 and hintQty) or 1))
			local durIdx = OrderFlow.GetEffectiveSellDuration(it)
			local rawDep = OrderFlow.ComputeSellDeposit(it, durIdx, postQty, effEcon or econKey)
			local stackDeposit = math.max(0, math.floor(safeNumber(rawDep) or 0))
			local unitDeposit = math.ceil(stackDeposit / postQty)
			local baseCostOrVendor = math.max(costPerUnit, vendorSell)
			local oneFailBE = (baseCostOrVendor + unitDeposit > 0)
				and calcCostBreakEven(baseCostOrVendor + unitDeposit, cutRate)
				or 0

			local isComm
			if it.isCommodity ~= nil then
				isComm = (it.isCommodity == true)
			elseif it.isEquipment == true then
				isComm = false
			else
				isComm = OrderFlow.IsSellItemCommodity(it)
			end
			local ad = tableValue(ns.ArmoryData)
			local isEquip = OrderFlow.IsSellItemEquipment(it)

			local suffixID = math.floor(safeNumber(it.suffixID, true) or 0)
			if suffixID == 0 and readable(it.itemLink) and type(it.itemLink) == "string" and it.itemLink ~= "" then
				if ad and type(ad.ResolveSuffixFromLink) == "function" then
					local okS, _, _, linkSuf = pcall(ad.ResolveSuffixFromLink, it.itemLink)
					local nsuf = okS and safeNumber(linkSuf, true) or nil
					if nsuf and nsuf ~= 0 then suffixID = math.floor(nsuf) end
				else
					local rawSuf = it.itemLink:match("item:%d+:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:([%-]?%d+)")
					if rawSuf then
						local nsuf = tonumber(rawSuf)
						if nsuf and nsuf ~= 0 then suffixID = math.floor(nsuf) end
					end
				end
			end

			local dynFlags = nil
			if isEquip and itemID > 0 and ad then
				if type(ad.GetSellPriceIfLoaded) == "function" then
					local okD, _, df = pcall(ad.GetSellPriceIfLoaded, itemID)
					if okD and safeNumber(df) then dynFlags = safeNumber(df) end
				end
				if dynFlags == nil and type(ad.GetItem) == "function"
					and (type(ad.IsLoaded) ~= "function" or ad.IsLoaded() == true) then
					local okI, rec = pcall(ad.GetItem, itemID)
					if okI and tableValue(rec) then
						dynFlags = safeNumber(rec.dynFlags) or 0
					end
				end
				if dynFlags == nil and type(ad.GetItemSuffixPool) == "function" then
					local okP, pool = pcall(ad.GetItemSuffixPool, itemID)
					if okP and tableValue(pool) and next(pool) ~= nil then
						dynFlags = 1
					end
				end
			end
			local isRandomSuffixBoE = isEquip and ((suffixID ~= 0) or ((dynFlags or 0) > 0))

			-- Pre-scan live competitor listings once for Step 2 and tooltip netVsLive metadata
			local compMin = nil
			local liveUndercut = nil
			if it.shieldBypassed ~= true and OrderFlow._sh.isShieldedPricingState(it.shieldState)
				and safeNumber(it.shieldAnchorPrice) and it.shieldAnchorPrice > 0 then
				compMin = math.floor(it.shieldAnchorPrice + 0.5)
				if it.shieldAnchorIsSynthetic == true then
					liveUndercut = compMin
				else
					liveUndercut = applySellUndercut(compMin, (sl and sl.undercutMode) or "match", (sl and sl.undercutPct) or 1)
				end
			else
				local listings = tableValue(it.currentListings)
				if listings then
					for i = 1, #listings do
						local r = listings[i]
						if tableValue(r) and not isExclusivelyOwnRow(r, isComm) then
							local p = safeNumber(r.price)
							if (not p or p <= 0) and isComm then
								p = safeNumber(r.unitPrice)
							end
							if p and p > 0 then
								local pInt = math.floor(p + 0.5)
								if not compMin or pInt < compMin then
									compMin = pInt
								end
							end
						end
					end
				end
				if compMin and compMin > 0 then
					liveUndercut = applySellUndercut(compMin, (sl and sl.undercutMode) or "match", (sl and sl.undercutPct) or 1)
				end
			end

			local suggestCopper, tag, source, sourceLabel = nil, nil, nil, nil
			local belowFloor = false
			local liveMarketCopper = liveUndercut
			local recoveryTarget = (floorCopper > 0) and roundUpNice(math.ceil(floorCopper * 1.05)) or nil
			local singleDayDailyFallback = nil

			-- Step 1: Cached Equipment Flipper Target (zero cold build)
			local efe = tableValue(ns.EquipFlipperEngine)
			if isEquip and efe and type(efe.GetCachedVariantRow) == "function" then
				local okRow, efRow = pcall(efe.GetCachedVariantRow, effEcon or econKey, it.itemLink, safeNumber(it.itemLevel) or 0)
				if okRow and tableValue(efRow) then
					local cand = safeNumber(efRow.targetEvalPrice)
					if not cand or cand <= 0 then cand = safeNumber(efRow.avgSellCopper) end
					if not cand or cand <= 0 then cand = safeNumber(efRow.testTargetCopper) end
					if cand and cand > 0 then
						local candInt = math.floor(cand + 0.5)
						if candInt >= floorCopper then
							suggestCopper = candInt
							tag = (efRow.isCompCapped == true) and "Cap"
								or ("T" .. tostring(math.floor(safeNumber(efRow.priceTier) or 0)))
							source = "flipper"
							sourceLabel = (efRow.isCompCapped == true)
								and "Equipment Flipper (Comp Cap)"
								or ("Equipment Flipper (" .. tag .. ")")
						end
					end
				end
			end

			-- Step 2: Live AH Competitor Undercut
			if not suggestCopper and liveUndercut and liveUndercut > 0 then
				if liveUndercut >= floorCopper then
					suggestCopper = liveUndercut
					tag = "Live"
					source = "live"
					sourceLabel = "Live AH Undercut"
				else
					belowFloor = true
					liveMarketCopper = liveUndercut
				end
			end

			-- Step 3: 7-Day Realm Value (skip random-suffix BoEs; standalone ahDaily fallback)
			if not suggestCopper and not isRandomSuffixBoE and itemID > 0 then
				local mv7 = nil
				local mv7Label = "7d Realm Value"
				if type(ns.QueryLocalSnapshot) == "function" then
					local okS, sVal, sRec = pcall(ns.QueryLocalSnapshot, itemID, effEcon, "marketValue")
					if okS then
						if tableValue(sRec) then
							local rmv = safeNumber(sRec.marketValue)
							if rmv and rmv > 0 then
								mv7 = rmv
							else
								local rhist = safeNumber(sRec.historical)
								if rhist and rhist > 0 then
									mv7 = rhist
									mv7Label = "Historical Realm Value"
								end
							end
						elseif sRec == nil and safeNumber(sVal) and safeNumber(sVal) > 0 then
							mv7 = safeNumber(sVal)
						end
					end
				end
				if (not mv7 or mv7 <= 0) and type(ns.GetItemMarketValue7d) == "function" then
					local ok7, v7, src7 = pcall(ns.GetItemMarketValue7d, itemID, effEcon)
					local n7 = ok7 and safeNumber(v7) or nil
					if n7 and n7 > 0 then
						mv7 = n7
						if readable(src7) and type(src7) == "string" and src7 ~= "" then
							mv7Label = src7
						end
					end
				end
				if mv7 and mv7 > 0 then
					local mvInt = math.floor(mv7 + 0.5)
					if mvInt >= floorCopper then
						suggestCopper = mvInt
						tag = "7d"
						source = "market_7d"
						sourceLabel = mv7Label
					end
				else
					local dailyMed, dailyDays = readDailyMedian7d(itemID, effEcon)
					if dailyMed and dailyMed > 0 and dailyMed >= floorCopper then
						if dailyDays >= 2 then
							suggestCopper = dailyMed
							tag = "7d"
							source = "market_7d"
							sourceLabel = "7d Local AH Median"
						else
							singleDayDailyFallback = dailyMed
						end
					end
				end
			end

			-- Step 4: Pure AH_SELL 30d Realized Avg (<0.02ms DB.roll / warm Flipper personal record)
			if not suggestCopper and itemID > 0 then
				if isRandomSuffixBoE then
					if efe and type(efe.GetCachedPersonalRecord) == "function" then
						local okP, pRec = pcall(efe.GetCachedPersonalRecord, effEcon or econKey, itemID, suffixID)
						if okP and tableValue(pRec) then
							local sc = safeNumber(pRec.soldCount) or 0
							local mg = safeNumber(pRec.medianGross)
							if not mg or mg <= 0 then mg = safeNumber(pRec.avgGross) end
							if sc >= 1 and mg and mg > 0 then
								local avgInt = math.floor(mg + 0.5)
								if avgInt >= floorCopper then
									suggestCopper = avgInt
									tag = "Avg"
									source = "personal_avg"
									sourceLabel = "Personal Variant Avg"
								end
							end
						end
					end
				else
					local store = (tableValue(ns.Analytics) and tableValue(ns.Analytics.Store))
						or (tableValue(_G.MerchantMasterAnalytics) and tableValue(_G.MerchantMasterAnalytics.Store))
						or tableValue(ns.AnalyticsStore)
					if store and type(store.GetRecentAHSellAvg) == "function" then
						local okA, avgC, totSold = pcall(store.GetRecentAHSellAvg, effEcon, itemID, 30)
						local nAvg = okA and safeNumber(avgC) or nil
						local nSold = okA and (safeNumber(totSold) or 0) or 0
						if nAvg and nAvg > 0 and nSold >= 1 then
							local avgInt = math.floor(nAvg + 0.5)
							if avgInt >= floorCopper then
								suggestCopper = avgInt
								tag = "Avg"
								source = "personal_avg"
								sourceLabel = "30d AH Realized Avg"
							end
						end
					end
				end
			end

			-- If Step 4 also missed, accept 1-day local ahDaily fallback from Step 3
			if not suggestCopper and singleDayDailyFallback and singleDayDailyFallback >= floorCopper then
				suggestCopper = singleDayDailyFallback
				tag = "7d"
				source = "market_7d"
				sourceLabel = "Local AH Daily (1d)"
			end

			-- Step 5: Constructive Margin Floor (or Recovery Target when live < floor)
			if not suggestCopper then
				if belowFloor and recoveryTarget and recoveryTarget > 0 then
					suggestCopper = recoveryTarget
					tag = "+5%"
					source = "recovery"
					sourceLabel = "Recovery Floor (+5% over BE)"
				elseif floorCopper <= 0 then
					return nil
				else
					suggestCopper = roundUpNice(math.ceil(floorCopper * 1.15))
					tag = "+15%"
					source = "floor"
					sourceLabel = "Constructive Floor (+15%)"
				end
			end

			local netUnit = math.floor(suggestCopper * (1 - cutRate) + 1e-9)
			local estProfitPerItem = netUnit - costPerUnit
			local roiPct = (costPerUnit > 0) and ((estProfitPerItem / costPerUnit) * 100) or nil
			local marginPct = (suggestCopper > 0) and ((estProfitPerItem / suggestCopper) * 100) or nil
			local netVsLive = (compMin and compMin > 0) and (suggestCopper - compMin) or nil
			local depositCaution = (estProfitPerItem > 0 and unitDeposit > 0.35 * estProfitPerItem) and true or false

			return {
				suggestCopper = suggestCopper,
				tag = tag,
				source = source,
				sourceLabel = sourceLabel,
				floorCopper = floorCopper,
				costBE = costBE,
				vendorBE = vendorBE,
				costPerUnit = costPerUnit,
				hasCost = hasCost,
				vendorSell = vendorSell,
				cutRate = cutRate,
				postQty = postQty,
				stackDeposit = stackDeposit,
				unitDeposit = unitDeposit,
				oneFailBE = oneFailBE,
				depositCaution = depositCaution,
				netUnit = netUnit,
				estProfitPerItem = estProfitPerItem,
				roiPct = roiPct,
				marginPct = marginPct,
				belowFloor = belowFloor,
				liveMarketCopper = liveMarketCopper,
				liveMinCopper = compMin,
				netVsLive = netVsLive,
				recoveryTarget = recoveryTarget,
				econKey = effEcon,
				isEquipment = isEquip,
				isRandomSuffixBoE = isRandomSuffixBoE,
				suffixID = suffixID,
			}
		end
	end

	-- Exact Auctionator PriceWarningThreshold.lua formula
	function OrderFlow.ComputeCommodityPriceWarningThreshold(unitPrice)
		local u = safeNumber(unitPrice) or 0
		if u <= 0 then return 0 end
		local mult = 0.3 + 0.4 * math.min(1, 10000 / u)
		return u * mult
	end

	-- Exact Auctionator IsVendorable.lua rule
	function OrderFlow.IsSellItemVendorable(item)
		if not tableValue(item) then return false, 0 end
		local sell = safeNumber(item.vendorSell) or 0
		local quality = item.quality
		local isReagent = (item.isCraftingReagent == true)
		if (sell <= 0 or quality == nil) and item.itemID and item.itemID > 0 then
			local meta = resolveSellItemInfoSafe(item.itemID, item.itemLink)
			if sell <= 0 and (meta.vendorSell or 0) > 0 then sell = meta.vendorSell end
			if quality == nil then quality = meta.quality end
			if not isReagent and meta.isCraftingReagent then isReagent = true end
		end
		if sell <= 0 and item.itemID and ns.GetVendorSellPrice then
			local okV, v = pcall(ns.GetVendorSellPrice, item.itemID)
			if okV and safeNumber(v) and v > 0 then sell = math.floor(v) end
		end
		local enumQ = _G.Enum and _G.Enum.ItemQuality
		local artQ = (enumQ and safeNumber(enumQ.Artifact)) or 6
		local legQ = (enumQ and safeNumber(enumQ.Legendary)) or 5
		local isArtifact = (quality == artQ)
		local isLegendary = (quality == legQ)
		local okVend = (sell > 0) and (not isArtifact) and (isReagent or not isLegendary)
		return okVend, sell
	end

	function OrderFlow.GetSellConfirmationWarning(itemOrIndex, opts)
		local sl = orderFlow.stages.sell
		local it = type(itemOrIndex) == "table" and itemOrIndex
			or (sl and sl.items and sl.items[itemOrIndex or sl.activeIndex])
		if not tableValue(it) or it.channel == "vendor" then return nil, nil end
		opts = type(opts) == "table" and opts or {}
		local qty = safeNumber(opts.qty)
		if qty == nil then qty = OrderFlow.GetSellPostQty(it) end
		qty = math.max(0, math.floor(qty or 0))
		local buyout, _, bid = OrderFlow.ComputeSellUnitPrice(it)
		if opts.unitPrice ~= nil then buyout = math.max(0, math.floor(safeNumber(opts.unitPrice) or 0)) end
		if opts.bidPrice ~= nil then bid = math.max(0, math.floor(safeNumber(opts.bidPrice) or 0)) end
		local isComm = OrderFlow.IsSellItemCommodity(it)
		if isComm then bid = 0 end
		local effectiveUnitPrice = (buyout > 0) and buyout or bid
		if qty <= 0 or effectiveUnitPrice <= 0 then return nil, nil end

		local isVend, vendorPrice = OrderFlow.IsSellItemVendorable(it)
		local cutRate = (type(ns.GetDynamicAHCut) == "function" and safeNumber(ns.GetDynamicAHCut(opts.econKey))) or 0.05
		if cutRate < 0 or cutRate >= 1 then cutRate = 0.05 end
		local netMult = 1 - cutRate
		local cutPct = math.floor(cutRate * 100 + 0.5)
		local netUnit = math.floor(effectiveUnitPrice * netMult + 1e-9)
		if isVend and vendorPrice > 0
			and ((vendorPrice * qty) > math.floor(effectiveUnitPrice * qty * netMult + 1e-9) or vendorPrice > netUnit) then
			return "below_vendor", string.format(
				"Below vendor value! After %d%% AH cut you receive %s/ea, while a vendor pays %s/ea. Confirm to post anyway.",
				cutPct,
				ns.FormatMoneyCompact(netUnit),
				ns.FormatMoneyCompact(vendorPrice)
			)
		end
		local dur = safeNumber(opts.duration) or OrderFlow.GetEffectiveSellDuration(it)
		dur = (dur == 1 or dur == 2 or dur == 3) and dur or 2
		local isEquip = OrderFlow.IsSellItemEquipment(it)

		-- Resolve cost basis once for both high_deposit_24h and below_breakeven gates
		-- Gate 2 (restored severity order): Far below market price threshold (both commodities and non-commodities)
		if it.priceThreshold ~= nil and it.priceThreshold > 0 and effectiveUnitPrice <= it.priceThreshold then
			return "low_price", string.format("Price %s is far below market. Click Confirm Low Price to post anyway.",
				ns.FormatMoneyCompact(effectiveUnitPrice))
		end

		local sh = OrderFlow._sh
		local costPerUnit, isLoot, isZeroCost, isSharedBasis = 0, false, true, false
		if type(opts.costRef) == "table" then
			local optC = safeNumber(opts.costRef.unitCost) or safeNumber(opts.costRef.costPerUnit)
			if optC ~= nil and optC >= 0 then
				costPerUnit = math.floor(optC + 0.5)
				isLoot = (opts.costRef.kind == "loot")
				isZeroCost = (costPerUnit == 0)
			end
			if opts.costRef.isSharedBasis ~= nil then
				isSharedBasis = (opts.costRef.isSharedBasis == true)
			else
				isSharedBasis = sh.isSellItemRandomSuffixBoE(it)
			end
		else
			costPerUnit, isLoot, isZeroCost, isSharedBasis = sh.resolveCachedSellCostScalars(it, opts.econKey, cutRate)
		end

		-- Gate 3 (Track C): Hard Break-Even Post Gate (blocks Spacebar -> Confirm Loss Post)
		if costPerUnit > 0 and (not isLoot) and (not isZeroCost) and (not isSharedBasis) then
			local md = ns.MarketDefense
			local isBelowBE, lossPerUnit
			if md and type(md.CheckSellBreakEven) == "function" then
				local bFlag, _, _, _, _, lossU = md.CheckSellBreakEven(
					effectiveUnitPrice, nil, costPerUnit, cutRate, isLoot, isZeroCost, isSharedBasis, false)
				isBelowBE = bFlag
				lossPerUnit = lossU
			else
				isBelowBE = (netUnit < costPerUnit)
				lossPerUnit = netUnit - costPerUnit
			end
			if isBelowBE then
				return "below_breakeven", string.format(
					"Below Break-Even! Net %s vs cost %s (-%s/ea). Click Confirm Loss Post to list anyway.",
					ns.FormatMoneyCompact(netUnit),
					ns.FormatMoneyCompact(costPerUnit),
					ns.FormatMoneyCompact(math.max(1, -(lossPerUnit or 0)))
				)
			end
		end

		-- Gate 4 (V8 fix): 24h equipment deposit burn warning (estProfit <= 0 no longer silences it!)
		local estProfit = netUnit - costPerUnit
		if dur == 3 and isEquip then
			local rawDep = OrderFlow.ComputeSellDeposit(it, dur, qty, opts.econKey)
			local dep = math.max(0, math.floor(safeNumber(rawDep) or 0))
			local unitDep = (qty > 0) and math.ceil(dep / qty) or 0
			if unitDep > 0 and (estProfit <= 0 or unitDep > 0.35 * estProfit) then
				if estProfit <= 0 then
					return "high_deposit_24h", string.format(
						"High 24h equipment deposit (%s, zero/negative est. profit). Consider 8h, or click Confirm 24h Post.",
						ns.FormatMoneyCompact(dep)
					)
				end
				return "high_deposit_24h", string.format(
					"High 24h equipment deposit (%s, >35%% of est. profit). Consider 8h, or click Confirm 24h Post.",
					ns.FormatMoneyCompact(dep)
				)
			end
		end
		return nil, nil
	end

	-- Exact Auctionator SaleItem.lua:598-633 GetPostButtonState gate
	function OrderFlow.GetSellPostButtonState(index, opts)
		local sl = orderFlow.stages.sell
		if not sl then return false, "no_stage" end
		if isSellLegacyAH() then return false, "legacy_ah" end
		if not atAH() then return false, "ah_closed" end
		if sl.pendingPost ~= nil then return false, "post_in_flight" end
		if not isSellThrottledReady() then return false, "throttled" end

		local idx = index or sl.activeIndex
		local it = sl.items[idx]
		if not it then return false, "no_item" end
		if it.channel == "vendor" then return false, "vendor_channel" end
		if (it.remaining or 0) <= 0 or it.status == "done" or it.status == "skipped" then
			return false, "already_done"
		end

		local limit, bagInfo = OrderFlow.GetSellPostLimit(it)
		if not bagInfo or (bagInfo.totalAvail or 0) <= 0 or limit <= 0 then
			return false, "not_in_bags"
		end
		local ci = _G.C_Item
		if ci and type(ci.DoesItemExist) == "function" then
			local okE, ex = pcall(ci.DoesItemExist, bagInfo.location)
			if not (okE and readable(ex) and ex == true) then
				return false, "missing_location"
			end
		end

		opts = type(opts) == "table" and opts or {}
		local qty = safeNumber(opts.qty)
		if qty == nil then qty = OrderFlow.GetSellPostQty(it) end
		qty = math.floor(qty or 0)
		if qty <= 0 or qty > limit then
			return false, "invalid_qty"
		end

		local isComm = bagInfo.isCommodity == true
		local buyout, _, bid = OrderFlow.ComputeSellUnitPrice(it)
		if opts.unitPrice ~= nil then buyout = math.max(0, math.floor(safeNumber(opts.unitPrice) or 0)) end
		if opts.bidPrice ~= nil then bid = math.max(0, math.floor(safeNumber(opts.bidPrice) or 0)) end
		if isComm then bid = 0 end

		local priceValid = false
		if buyout > 0 then
			if isComm or bid < buyout then
				priceValid = true
			else
				return false, "bid_ge_buyout"
			end
		elseif (not isComm) and buyout == 0 and bid > 0 then
			priceValid = true
		end
		if not priceValid then
			return false, "invalid_price"
		end

		local dur = safeNumber(opts.duration) or OrderFlow.GetEffectiveSellDuration(it)
		dur = (dur == 1 or dur == 2 or dur == 3) and dur or 2
		local dep = OrderFlow.ComputeSellDeposit(it, dur, qty)
		if type(_G.GetMoney) == "function" then
			local okM, rawMoney = pcall(_G.GetMoney)
			local playerCopper = okM and safeNumber(rawMoney) or nil
			if playerCopper ~= nil and dep and playerCopper < dep then
				return false, "insufficient_money", dep
			end
		end

		return true, nil, dep
	end

	function OrderFlow.SelectSellItem(index)
		local sl = orderFlow.stages.sell
		if not index or index < 1 or index > #(sl.items or {}) then return false end
		sl.activeIndex = index
		sl.warningConfirm = nil
		sl.pendingRetryScan = nil
		sl.scanRetrySerial = (sl.scanRetrySerial or 0) + 1
		local it = sl.items[index]
		if it then
			if OrderFlow.IsSellItemCommodity(it) or it.status == "done" or it.status == "skipped" then
				it.bidPrice = 0
				it.bidFromListing = false
			end
			if it.customPrice == nil or not (safeNumber(it.selectedListingPrice) and safeNumber(it.selectedListingPrice) > 0) then
				it.selectedListingPrice = nil
				it.selectedListingForceMatch = nil
				it.selectedListingIsOwn = nil
				it.selectedListingIsBidOnly = nil
			else
				it.selectedListingPrice = OrderFlow.NormalizeSellPrice(it.selectedListingPrice)
				it.selectedListingForceMatch = (it.selectedListingForceMatch == true)
				it.selectedListingIsOwn = (it.selectedListingIsOwn == true)
				it.selectedListingIsBidOnly = (it.selectedListingIsBidOnly == true)
			end
			if it.itemID and it.itemID > 0 then
				it.inBags = getSellableBagCount(it.itemID, it.channel == "vendor", it.itemLink, false, it.isCommodity == true)
			end
			OrderFlow.GetSellPostQty(it)
		end
		if atAH() and it and it.channel == "ah"
			and (it.remaining or 0) > 0 and it.status ~= "done" and it.status ~= "skipped" then
			OrderFlow.ScanSellItemMarket(index, "select")
		end
		notifyOrderFlow()
		return true
	end

	local SELL_CATEGORY_META = {
		[2]  = { name = "Weapon",        order = 1 },
		[4]  = { name = "Armor",         order = 2 },
		[0]  = { name = "Consumable",    order = 3 },
		[7]  = { name = "Trade Goods",   order = 4 },
		[5]  = { name = "Reagent",       order = 5 },
		[3]  = { name = "Gem",           order = 6 },
		[9]  = { name = "Recipe",        order = 7 },
		[1]  = { name = "Container",     order = 8 },
		[17] = { name = "Battle Pets",   order = 9 },
		[15] = { name = "Miscellaneous",        order = 10 },
		[19] = { name = "Profession Equipment", order = 11 },
	}

	function OrderFlow.ScanSellableBags()
		clearSellSlotCache()
		local sl = orderFlow.stages.sell
		local inQueueByKey = {}
		for _, it in ipairs((sl and sl.items) or {}) do
			if it.itemID and it.status ~= "done" and it.status ~= "skipped" then
				local itComm
				if it.isCommodity ~= nil then
					itComm = (it.isCommodity == true)
				else
					itComm = OrderFlow.IsSellItemCommodity(it)
				end
				if (not itComm) and it.itemLink and it.itemLink ~= "" then
					local canonKey = normalizeSellLinkKey(it.itemLink)
					if canonKey then inQueueByKey[canonKey] = true end
					inQueueByKey[it.itemLink] = true
				else
					inQueueByKey[it.itemID] = true
				end
			end
		end
		local ci = _G.C_Item
		local ah = _G.C_AuctionHouse
		local hasCInfo = (C_Container and type(C_Container.GetContainerItemInfo) == "function")
		local enumComm = _G.Enum and _G.Enum.ItemCommodityStatus
		local commVal = (enumComm and safeNumber(enumComm.Commodity)) or 2
		local itemVal = (enumComm and safeNumber(enumComm.Item)) or 1
		local byKey = {}
		local out = {}
		for _, bag in ipairs(getBagContainerList()) do
			local slots = getContainerNumSlotsSafe(bag)
			for slot = 1, slots do
				local sid, cnt, locked = nil, 0, false
				local rawInfo, iconTex, quality, link = nil, nil, nil, nil
				if hasCInfo then
					local okI, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
					if okI and tableValue(info) then
						rawInfo = info
						sid = safeNumber(info.itemID)
						if readable(info.hyperlink) and type(info.hyperlink) == "string" then
							link = info.hyperlink
							if not sid or sid <= 0 then
								sid = tonumber(link:match("item:(%d+)"))
							end
						end
						cnt = safeNumber(info.stackCount) or 1
						locked = (readable(info.isLocked) and info.isLocked == true)
						if readable(info.iconFileID) then iconTex = info.iconFileID end
						if readable(info.quality) then quality = safeNumber(info.quality) end
					end
				else
					sid, cnt, locked = getContainerSlotInfoSafe(bag, slot)
				end
				if sid and sid > 0 and not locked and cnt and cnt > 0 then
					-- Fast-path duplicate commodity stacks without repeating item/AH API calls
					local existing = byKey[sid]
					if existing and existing.isCommodity then
						local boundKnown = (rawInfo ~= nil and readable(rawInfo.isBound) and type(rawInfo.isBound) == "boolean")
						local isBnd = boundKnown and (rawInfo.isBound == true)
							or ((not boundKnown) and isSellSlotBound(createSellBagLocation(bag, slot), rawInfo))
						if not isBnd then
							existing.totalCount = existing.totalCount + cnt
						end
					else
						local loc = createSellBagLocation(bag, slot)
						local exists = true
						if ci and type(ci.DoesItemExist) == "function" then
							local okE, ex = pcall(ci.DoesItemExist, loc)
							exists = (okE and readable(ex) and ex == true)
						end
						if exists and not isSellSlotBound(loc, rawInfo) then
							local ahValid = true
							if ah and type(ah.IsSellItemValid) == "function" then
								local okV, v = pcall(ah.IsSellItemValid, loc, false)
								if okV and readable(v) and v == false then ahValid = false end
							end
							local vendorSell = 0
							if ns.GetVendorSellPrice then
								local okVS, vs = pcall(ns.GetVendorSellPrice, sid)
								if okVS and safeNumber(vs) and vs > 0 then vendorSell = math.floor(vs) end
							end
							local meta = resolveSellItemInfoSafe(sid, link)
							local itemName = meta.name
							local classID = meta.classID
							local maxStack = meta.maxStack or 1
							if quality == nil then quality = meta.quality end
							if not iconTex then iconTex = meta.icon end
							if vendorSell <= 0 and (meta.vendorSell or 0) > 0 then vendorSell = meta.vendorSell end
							-- Match Auctionator: hide Poor (grey) non-equipment from AH posting
							if quality == 0 and classID ~= 2 and classID ~= 4 and classID ~= 19 then
								ahValid = false
							end
							if ahValid or vendorSell > 0 then
								local isComm = nil
								if ah and type(ah.GetItemCommodityStatus) == "function" then
									local okS, st = pcall(ah.GetItemCommodityStatus, loc)
									local stNum = okS and safeNumber(st) or nil
									if stNum == commVal then isComm = true
									elseif stNum == itemVal then isComm = false end
								end
								if isComm == nil then isComm = (maxStack > 1) end
								local normLink = ((not isComm) and link and link ~= "") and normalizeSellLinkKey(link) or nil
								local recKey = normLink or sid
								local rec = byKey[recKey]
								if rec then
									rec.totalCount = rec.totalCount + cnt
									if ahValid then rec.ahValid = true end
								else
									local catMeta = classID and SELL_CATEGORY_META[classID] or nil
									local catName = (catMeta and catMeta.name)
										or ((meta.className and meta.className ~= "" and meta.className ~= "Misc") and meta.className)
										or "Miscellaneous"
									local catOrder = (catMeta and catMeta.order) or 10
									local inQ = (inQueueByKey[recKey] == true)
										or ((not isComm) and link and link ~= "" and inQueueByKey[link] == true)
										or ((not isComm) and (not link or link == "") and inQueueByKey[sid] == true)
									rec = {
										itemID = sid,
										itemLink = link,
										name = itemName or itemSearchName(sid) or ("Item #" .. tostring(sid)),
										icon = iconTex,
										quality = quality or 1,
										itemLevel = meta.itemLevel or 0,
										classID = classID,
										className = catName,
										catOrder = catOrder,
										totalCount = cnt,
										vendorSell = vendorSell,
										ahValid = ahValid,
										isCommodity = isComm == true,
										inQueue = inQ,
									}
									byKey[recKey] = rec
									out[#out + 1] = rec
								end
							end
						end
					end
				end
			end
		end
		table.sort(out, function(a, b)
			if (a.catOrder or 99) ~= (b.catOrder or 99) then return (a.catOrder or 99) < (b.catOrder or 99) end
			if (a.quality or 1) ~= (b.quality or 1) then return (a.quality or 1) > (b.quality or 1) end
			if (a.name or "") ~= (b.name or "") then return (a.name or "") < (b.name or "") end
			return (a.itemID or 0) < (b.itemID or 0)
		end)
		return out
	end

	function OrderFlow.AddBagItemToSell(itemID, qtyOverride, opts)
		itemID = safeNumber(itemID)
		if not itemID or itemID <= 0 then return false, "invalid_item" end
		opts = type(opts) == "table" and opts or {}
		local sl = orderFlow.stages.sell
		sl.warningConfirm = nil
		local defaultChannel = (opts.channel == "vendor") and "vendor" or "ah"
		local reqLink = (type(opts.itemLink) == "string" and opts.itemLink ~= "") and opts.itemLink or nil
		local bagInfoAdd = findSellableBagSlot(itemID, 1, reqLink)
		local meta = resolveSellItemInfoSafe(itemID, reqLink or (bagInfoAdd and bagInfoAdd.itemLink))
		local isCommAdd
		if bagInfoAdd and bagInfoAdd.isCommodity ~= nil then
			isCommAdd = (bagInfoAdd.isCommodity == true)
		else
			isCommAdd = ((meta.maxStack or 1) > 1)
		end
		local inBags = getSellableBagCount(itemID, defaultChannel == "vendor", reqLink, false, isCommAdd)
		if opts.requireInBags == true and inBags <= 0 then
			return false, "not_in_bags"
		end
		local explicitQty = safeNumber(qtyOverride)
		local addQty = math.max(1, math.floor(explicitQty or (inBags > 0 and inBags or 1)))
		local classID = (bagInfoAdd and bagInfoAdd.classID) or opts.classID or meta.classID
		local itemLevel = (bagInfoAdd and bagInfoAdd.itemLevel) or opts.itemLevel or meta.itemLevel or 0
		local quality = (bagInfoAdd and bagInfoAdd.quality) or opts.quality or meta.quality or 1
		local effLink = reqLink or (bagInfoAdd and bagInfoAdd.itemLink) or meta.itemLink
		local isSingleDefault = (classID == 2 or classID == 4 or classID == 17 or classID == 19)
			or (type(effLink) == "string" and effLink:find("battlepet:", 1, true) ~= nil)
			or OrderFlow.IsSellItemEquipment({ itemID = itemID, itemLink = effLink, classID = classID, isCommodity = isCommAdd })

		-- If already present, select & refresh/reactivate (keep non-commodity random-suffix variants separate by canonical link)
		for idx, it in ipairs(sl.items or {}) do
			local linkMatch = sellLinksMatch(it.itemLink, reqLink, isCommAdd)
			if it.itemID == itemID and linkMatch then
				if effLink and (not it.itemLink or it.itemLink == "") then it.itemLink = effLink end
				it.classID = classID or it.classID
				it.itemLevel = (itemLevel > 0) and itemLevel or it.itemLevel
				it.quality = quality or it.quality
				it.inBags = inBags
				if isCommAdd then
					it.bidPrice = 0
					it.bidFromListing = false
				end
				if it.status == "done" or it.status == "skipped" then
					it.totalQty = math.max(addQty, inBags)
					it.needed = it.totalQty
					it.soldQty = 0
					it.remaining = it.totalQty
					it.status = "pending"
					it.customPrice = nil
					it.bidPrice = 0
					it.bidFromListing = false
					it.selectedListingPrice = nil
					it.selectedListingForceMatch = nil
					it.selectedListingIsOwn = nil
					it.selectedListingIsBidOnly = nil
				else
					local nextTot = math.max(it.totalQty or 1, (it.soldQty or 0) + addQty, inBags)
					it.totalQty = nextTot
					it.needed = nextTot
					it.remaining = math.max(0, nextTot - (it.soldQty or 0))
				end
				local lim = OrderFlow.GetSellPostLimit(it)
				if explicitQty ~= nil then
					it.postQty = (lim > 0) and math.min(math.floor(explicitQty), lim) or 0
				elseif isSingleDefault then
					it.postQty = (lim > 0) and 1 or 0
				else
					it.postQty = lim
				end
				sl.activeIndex = idx
				if atAH() and it.channel == "ah" then
					OrderFlow.ScanSellItemMarket(idx, "select")
				end
				setSellNotice("Updated " .. tostring(it.name) .. " in Sell list.", "positive")
				notifyOrderFlow()
				return true, idx
			end
		end

		local vendorSell = (meta.vendorSell or 0)
		if vendorSell <= 0 and ns.GetVendorSellPrice then
			local okV, v = pcall(ns.GetVendorSellPrice, itemID)
			if okV and safeNumber(v) and v > 0 then vendorSell = math.floor(v) end
		end
		local costBasis = 0
		if type(ns.GetItemCostBasis) == "function" then
			local okC, c = pcall(ns.GetItemCostBasis, itemID)
			if okC and safeNumber(c) and c > 0 then costBasis = math.floor(c) end
		end
		local marketRef = 0
		local isRandSufAdd = OrderFlow._sh.isSellItemRandomSuffixBoE({
			itemID = itemID,
			itemLink = effLink,
			classID = classID,
			isCommodity = isCommAdd == true,
		})
		if (not isRandSufAdd) and ns.GetItemMarketPrice then
			local okM, mp = pcall(ns.GetItemMarketPrice, itemID)
			if okM and safeNumber(mp) and mp > 0 then marketRef = math.floor(mp + 0.5) end
		end

		local dispName = (type(opts.name) == "string" and opts.name ~= "" and opts.name)
			or meta.name
			or itemSearchName(itemID)
			or ("Item #" .. tostring(itemID))
		local initLimit = (defaultChannel == "vendor") and inBags or (bagInfoAdd and bagInfoAdd.maxPostQty or 0)
		local initPostQty
		if defaultChannel == "vendor" then
			initPostQty = addQty
		elseif initLimit <= 0 then
			initPostQty = 0
		elseif explicitQty ~= nil and opts.useDefaultQty ~= true then
			initPostQty = math.min(math.floor(explicitQty), initLimit)
		elseif isSingleDefault then
			initPostQty = 1
		else
			initPostQty = initLimit
		end

		local entry = {
			itemID = itemID,
			itemLink = effLink,
			name = dispName,
			quality = quality,
			itemLevel = itemLevel,
			classID = classID,
			isCommodity = isCommAdd == true,
			isCraftingReagent = (meta.isCraftingReagent == true),
			isFromBag = true,
			totalQty = addQty,
			needed = addQty,
			soldQty = 0,
			remaining = addQty,
			postQty = initPostQty,
			inBags = inBags,
			channel = defaultChannel,
			liveUnit = nil,
			liveIsOwn = false,
			liveCheckedAt = 0,
			existingValue = nil,
			priceThreshold = nil,
			currentListings = nil,
			listingsScanned = false,
			marketRef = marketRef,
			vendorSell = vendorSell,
			costBasis = costBasis,
			customPrice = nil,
			bidPrice = 0,
			status = "pending",
			provenance = {},
		}
		sl.items[#sl.items + 1] = entry
		local newIdx = #sl.items
		sl.activeIndex = newIdx
		if atAH() and entry.channel == "ah" then
			OrderFlow.ScanSellItemMarket(newIdx, "select")
		end
		setSellNotice("Added " .. tostring(dispName) .. " (" .. tostring(addQty) .. "x) to Sell list.", "positive")
		notifyOrderFlow()
		return true, newIdx
	end

	function OrderFlow.RemoveSellItem(index)
		local sl = orderFlow.stages.sell
		local idx = index or sl.activeIndex
		if not idx or idx < 1 or idx > #(sl.items or {}) then return false end
		local removed = table.remove(sl.items, idx)
		sl.warningConfirm = nil
		sl.pendingRetryScan = nil
		sl.scanRetrySerial = (sl.scanRetrySerial or 0) + 1
		if sl.pendingPost then
			if sl.pendingPost.itemIndex == idx then
				if sl.pendingPost.multisellActive and C_AuctionHouse and type(C_AuctionHouse.CancelSell) == "function" then
					pcall(C_AuctionHouse.CancelSell)
				end
				sl.pendingPost = nil
				sl.postSerial = (sl.postSerial or 0) + 1
				if sl.pendingSearch == nil and ns.AHChannel and ns.AHChannel.Release then
					ns.AHChannel.Release("orderflow_sell")
				end
			elseif sl.pendingPost.itemIndex and sl.pendingPost.itemIndex > idx then
				sl.pendingPost.itemIndex = sl.pendingPost.itemIndex - 1
			end
		end
		if sl.pendingSearch then
			if sl.pendingSearch.itemIndex == idx then
				sl.pendingSearch = nil
				sl.pendingKeyPrime = nil
				sl.searchSerial = (sl.searchSerial or 0) + 1
				if sl.pendingPost == nil and ns.AHChannel and ns.AHChannel.Release then
					ns.AHChannel.Release("orderflow_sell")
				end
			elseif sl.pendingSearch.itemIndex and sl.pendingSearch.itemIndex > idx then
				sl.pendingSearch.itemIndex = sl.pendingSearch.itemIndex - 1
			end
		end
		if #sl.items == 0 then
			sl.activeIndex = 1
		else
			if sl.activeIndex > #sl.items then
				sl.activeIndex = #sl.items
			elseif sl.activeIndex > idx then
				sl.activeIndex = sl.activeIndex - 1
			end
		end
		setSellNotice("Removed " .. tostring(removed and removed.name or "item") .. " from Sell list.", "info")
		notifyOrderFlow()
		return true
	end

	function OrderFlow.ClearSellQueue()
		local sl = orderFlow.stages and orderFlow.stages.sell
		if not sl then return false end
		if sl.pendingPost then
			if sl.pendingPost.multisellActive and _G.C_AuctionHouse and type(_G.C_AuctionHouse.CancelSell) == "function" then
				pcall(_G.C_AuctionHouse.CancelSell)
			end
			sl.pendingPost = nil
			sl.postSerial = (sl.postSerial or 0) + 1
		end
		if sl.pendingSearch then
			sl.pendingSearch = nil
			sl.pendingKeyPrime = nil
			sl.searchSerial = (sl.searchSerial or 0) + 1
		end
		if ns.AHChannel and ns.AHChannel.Release then
			ns.AHChannel.Release("orderflow_sell")
		end
		sl.items = {}
		sl.activeIndex = 1
		sl.warningConfirm = nil
		sl.pendingRetryScan = nil
		sl.scanRetrySerial = (sl.scanRetrySerial or 0) + 1
		sl.lastItemInfo = nil
		sl.lastItemListings = nil
		setSellNotice("Cleared Sell Queue.", "info")
		notifyOrderFlow()
		return true
	end

	function OrderFlow.AddCursorItemToSell(bag, slot)
		local ci = _G.C_Item
		local ah = _G.C_AuctionHouse
		local cc = _G.C_Container
		local itemID, link, quality = nil, nil, nil
		if bag ~= nil and slot ~= nil then
			bag = safeNumber(bag)
			slot = safeNumber(slot)
			if not bag or not slot then return false, "invalid_slot" end
			local rawInfo = nil
			if cc and type(cc.GetContainerItemInfo) == "function" then
				local okI, info = pcall(cc.GetContainerItemInfo, bag, slot)
				if okI and tableValue(info) then
					rawInfo = info
					itemID = safeNumber(info.itemID)
					if readable(info.hyperlink) and type(info.hyperlink) == "string" then link = info.hyperlink end
					if readable(info.quality) then quality = safeNumber(info.quality) end
				end
			end
			if not itemID then
				local sid = getContainerSlotInfoSafe(bag, slot)
				itemID = sid
			end
			if not itemID or itemID <= 0 then return false, "empty_slot" end
			local loc = createSellBagLocation(bag, slot)
			if ci and type(ci.DoesItemExist) == "function" then
				local okE, ex = pcall(ci.DoesItemExist, loc)
				if not (okE and readable(ex) and ex == true) then
					return false, "missing_item"
				end
			end
			if isSellSlotBound(loc, rawInfo) then
				if type(_G.ClearCursor) == "function" then pcall(_G.ClearCursor) end
				setSellNotice("Cannot sell soulbound item.", "warning")
				notifyOrderFlow()
				return false, "bound"
			end
			if ah and type(ah.IsSellItemValid) == "function" then
				local okV, v = pcall(ah.IsSellItemValid, loc, false)
				if okV and readable(v) and v == false then
					if type(_G.ClearCursor) == "function" then pcall(_G.ClearCursor) end
					setSellNotice("Item cannot be sold on Auction House.", "warning")
					notifyOrderFlow()
					return false, "not_sellable"
				end
			end
		elseif type(_G.GetCursorInfo) == "function" then
			local okC, cType, cId, cLink = pcall(_G.GetCursorInfo)
			if okC and cType == "item" then
				itemID = safeNumber(cId)
				if readable(cLink) and type(cLink) == "string" then link = cLink end
			elseif okC and cType == "battlepet" and cId then
				-- Battlepet cages have itemID 82800 when caged
				itemID = 82800
				if readable(cLink) and type(cLink) == "string" then link = cLink end
			end
			if not itemID or itemID <= 0 then return false, "no_cursor_item" end
			local loc = (_G.C_Cursor and type(_G.C_Cursor.GetCursorItem) == "function") and _G.C_Cursor.GetCursorItem() or nil
			if loc then
				if isSellSlotBound(loc, nil) then
					if type(_G.ClearCursor) == "function" then pcall(_G.ClearCursor) end
					setSellNotice("Cannot sell soulbound item.", "warning")
					notifyOrderFlow()
					return false, "bound"
				end
				if ah and type(ah.IsSellItemValid) == "function" then
					local okV, v = pcall(ah.IsSellItemValid, loc, false)
					if okV and readable(v) and v == false then
						if type(_G.ClearCursor) == "function" then pcall(_G.ClearCursor) end
						setSellNotice("Item cannot be sold on Auction House.", "warning")
						notifyOrderFlow()
						return false, "not_sellable"
					end
				end
			end
		else
			return false, "no_cursor_item"
		end
		if type(_G.ClearCursor) == "function" then
			pcall(_G.ClearCursor)
		end
		return OrderFlow.AddBagItemToSell(itemID, nil, {
			itemLink = link,
			quality = quality,
			useDefaultQty = true,
		})
	end

	local dispatchSellScanInternal

	local function scheduleSellScanRetry(targetInfo, itemIndex, reason, attempt)
		local sl = orderFlow.stages and orderFlow.stages.sell
		if not (sl and targetInfo and targetInfo.itemID and targetInfo.itemID > 0) then return end
		local nextAttempt = (tonumber(attempt) or 0) + 1
		local isPostRefresh = (reason == "post_refresh" or reason == "post_complete_refresh")
		local maxAttempts = isPostRefresh and 4 or 2
		if nextAttempt > maxAttempts then return end
		sl.scanRetrySerial = (sl.scanRetrySerial or 0) + 1
		local retrySerial = sl.scanRetrySerial
		local baseSearchSerial = sl.searchSerial or 0
		local targetItemID = targetInfo.itemID
		sl.pendingRetryScan = {
			targetInfo = targetInfo,
			itemIndex = itemIndex,
			reason = reason or "retry",
			attempt = nextAttempt,
			retrySerial = retrySerial,
			baseSearchSerial = baseSearchSerial,
			targetItemID = targetItemID,
		}
		if not (C_Timer and type(C_Timer.After) == "function") then return end
		C_Timer.After(0.45, function()
			local s = orderFlow.stages and orderFlow.stages.sell
			if not (s and s.scanRetrySerial == retrySerial and (s.searchSerial or 0) == baseSearchSerial) then return end
			s.pendingRetryScan = nil
			if not atAH() or s.pendingPost ~= nil or s.pendingSearch ~= nil then return end
			if isPostRefresh then
				local cur = (itemIndex ~= nil) and s.items and s.items[itemIndex] or nil
				local matchesCur = (cur ~= nil and cur.itemID == targetItemID)
				local matchesLast = (s.lastItemInfo ~= nil and s.lastItemInfo.itemID == targetItemID)
				if not (matchesCur or matchesLast) then return end
				dispatchSellScanInternal(targetInfo, itemIndex, reason, nextAttempt)
				return
			end
			if itemIndex ~= nil then
				local cur = s.items and s.items[s.activeIndex]
				if s.activeIndex ~= itemIndex or not cur or cur.channel ~= "ah"
					or cur.itemID ~= targetItemID
					or (cur.remaining or 0) <= 0 or cur.status == "done" or cur.status == "skipped" then
					return
				end
			else
				if (s.items and s.items[s.activeIndex]) or not (s.lastItemInfo and s.lastItemInfo.itemID == targetItemID) then
					return
				end
			end
			dispatchSellScanInternal(targetInfo, itemIndex, "retry", nextAttempt)
		end)
	end

	dispatchSellScanInternal = function(targetInfo, itemIndex, reason, attempt)
		local sl = orderFlow.stages.sell
		if not targetInfo or not targetInfo.itemID or targetInfo.itemID <= 0 then return false, "no_item" end
		if isSellLegacyAH() then return false, "legacy_ah" end
		if not atAH() then return false, "ah_closed" end
		if sl.pendingPost ~= nil then return false, "post_in_flight" end
		local curAttempt = tonumber(attempt) or 0
		if not isSellThrottledReady() then
			if reason ~= "retry" or curAttempt > 0 then
				scheduleSellScanRetry(targetInfo, itemIndex, reason, curAttempt)
			end
			return false, "throttled"
		end
		local ah = _G.C_AuctionHouse
		if not ah then return false, "api_unavailable" end

		if sl.pendingSearch then
			sl.pendingSearch = nil
			sl.pendingKeyPrime = nil
			sl.searchSerial = (sl.searchSerial or 0) + 1
		end

		if ns.AHChannel and ns.AHChannel.TryAcquire then
			local okCh = ns.AHChannel.TryAcquire("orderflow_sell", { preemptScan = true })
			if not okCh then
				if reason ~= "retry" or curAttempt > 0 then
					scheduleSellScanRetry(targetInfo, itemIndex, reason, curAttempt)
				end
				return false, "channel_busy"
			end
		end
		sl.pendingRetryScan = nil
		sl.scanRetrySerial = (sl.scanRetrySerial or 0) + 1

		local bagInfo = findSellableBagSlot(targetInfo.itemID, 1, targetInfo.itemLink)
		local isComm = (bagInfo and bagInfo.isCommodity == true)
		if not bagInfo then
			if targetInfo.isCommodity ~= nil then
				isComm = (targetInfo.isCommodity == true)
			else
				isComm = getItemMaxStackSafe(targetInfo.itemID, targetInfo.itemLink) > 1
			end
		end
		local cid = (bagInfo and bagInfo.classID) or targetInfo.classID
		local ilvl = (bagInfo and bagInfo.itemLevel) or targetInfo.itemLevel or 0
		local isEquip = (not isComm) and isSellEquipmentClass(cid)
		local queryKey, compareKey = makeSellItemKeys(targetInfo.itemID, bagInfo and bagInfo.location or nil, isComm, targetInfo.itemLink, isEquip, ilvl)
		local sig = sellItemKeySig(queryKey)

		sl.searchSerial = (sl.searchSerial or 0) + 1
		local serial = sl.searchSerial
		sl.pendingSearch = {
			itemIndex = itemIndex,
			isLastItem = (itemIndex == nil),
			itemID = targetInfo.itemID,
			itemLink = targetInfo.itemLink or (bagInfo and bagInfo.itemLink),
			itemKey = queryKey,
			compareKey = compareKey,
			sig = sig,
			isCommodity = isComm,
			isEquipment = isEquip,
			retriedEmpty = false,
			reason = reason or "select",
			serial = serial,
			startedAt = nowSellMono(),
		}

		if C_Timer and type(C_Timer.After) == "function" then
			C_Timer.After(SELL_SEARCH_WATCHDOG_SEC, function()
				local s = orderFlow.stages.sell
				if s and s.pendingSearch and s.pendingSearch.serial == serial then
					s.pendingSearch = nil
					s.pendingKeyPrime = nil
					if s.pendingPost == nil and ns.AHChannel and ns.AHChannel.Release then
						ns.AHChannel.Release("orderflow_sell")
					end
					notifyOrderFlow()
				end
			end)
		end

		local needPrime = false
		if type(ah.GetItemKeyInfo) == "function" then
			local okK, ki = pcall(ah.GetItemKeyInfo, queryKey)
			if not (okK and tableValue(ki)) then needPrime = true end
		end
		if needPrime then
			sl.pendingKeyPrime = {
				itemIndex = itemIndex,
				itemID = targetInfo.itemID,
				itemKey = queryKey,
				sig = sig,
				isCommodity = isComm,
				isEquipment = isEquip,
				serial = serial,
			}
			if C_Timer and type(C_Timer.After) == "function" then
				C_Timer.After(1.5, function()
					local s = orderFlow.stages.sell
					if s and s.pendingKeyPrime and s.pendingKeyPrime.serial == serial
						and s.pendingSearch and s.pendingSearch.serial == serial then
						local pk = s.pendingKeyPrime
						s.pendingKeyPrime = nil
						local okDisp = dispatchSellSearchQuery(_G.C_AuctionHouse, pk.itemKey, pk.isCommodity, pk.isEquipment)
						if not okDisp then
							s.pendingSearch = nil
							if s.pendingPost == nil and ns.AHChannel and ns.AHChannel.Release then
								ns.AHChannel.Release("orderflow_sell")
							end
							notifyOrderFlow()
						end
					end
				end)
			end
		else
			sl.pendingKeyPrime = nil
			local okDisp = dispatchSellSearchQuery(ah, queryKey, isComm, isEquip)
			if not okDisp then
				sl.pendingSearch = nil
				if sl.pendingPost == nil and ns.AHChannel and ns.AHChannel.Release then
					ns.AHChannel.Release("orderflow_sell")
				end
				notifyOrderFlow()
				return false, "dispatch_failed"
			end
		end
		notifyOrderFlow(true)
		return true
	end

	function OrderFlow.ScanSellItemMarket(index, reason)
		if app and app.noteAHSellActivity then app.noteAHSellActivity(2.5) end
		local sl = orderFlow.stages.sell
		local idx = index or sl.activeIndex
		local it = sl.items[idx]
		if not it or not it.itemID or it.itemID <= 0 then return false, "no_item" end
		return dispatchSellScanInternal(it, idx, reason or "select")
	end

	function OrderFlow.RefreshSellSearch(reason)
		if app and app.noteAHSellActivity then app.noteAHSellActivity(2.5) end
		local sl = orderFlow.stages.sell
		if not sl then return false, "no_stage" end
		local cur = sl.items[sl.activeIndex]
		if cur and cur.channel == "ah" and cur.itemID and cur.itemID > 0 then
			local clearedOverride = false
			if sl.pendingPost == nil and reason ~= "retry" then
				local hadBypass = (cur.shieldBypassed == true)
				cur.shieldBypassed = false
				local shSt = cur.shieldState
				local hasActiveBaitOrWall = (shSt == "deep_lowball_wall" or OrderFlow._sh.isShieldedPricingState(shSt))
				local keepManualShieldOverride = (cur.customPrice ~= nil
					and cur.selectedListingPrice == nil
					and hasActiveBaitOrWall
					and (cur.shieldRawAsk1 or 0) > 0
					and cur.customPrice ~= cur.shieldRawAsk1)
				if not keepManualShieldOverride then
					clearedOverride = (cur.customPrice ~= nil or cur.selectedListingPrice ~= nil or cur.bidFromListing == true or hadBypass)
					cur.customPrice = nil
					cur.selectedListingPrice = nil
					cur.selectedListingForceMatch = nil
					cur.selectedListingIsOwn = nil
					cur.selectedListingIsBidOnly = nil
					if cur.bidFromListing then
						cur.bidPrice = 0
						cur.bidFromListing = false
					end
				elseif hadBypass then
					clearedOverride = true
				end
				if clearedOverride then
					sl.warningConfirm = nil
				end
			end
			local ok, err = dispatchSellScanInternal(cur, sl.activeIndex, reason or "refresh")
			if not ok and clearedOverride then
				notifyOrderFlow()
			end
			return ok, err
		elseif sl.lastItemInfo and sl.lastItemInfo.itemID and sl.lastItemInfo.itemID > 0 then
			return dispatchSellScanInternal(sl.lastItemInfo, nil, (reason == "retry") and "retry" or "refresh_last")
		end
		return false, "no_item"
	end

	local function handleSellSearchResults(isCommodity, itemIDOrKey)
		local sl = orderFlow.stages.sell
		local ps = sl and sl.pendingSearch
		if not ps then return false end
		if isCommodity then
			local id = safeNumber(itemIDOrKey)
			if id and ps.itemID ~= id then return false end
			ps.isCommodity = true
		else
			local key = tableValue(itemIDOrKey)
			if key then
				local kID = safeNumber(key.itemID)
				if kID and ps.itemID and kID ~= ps.itemID then return false end
				local psSuf = ps.itemKey and safeNumber(ps.itemKey.itemSuffix) or 0
				local kSuf = safeNumber(key.itemSuffix) or 0
				if psSuf ~= 0 and kSuf ~= 0 and psSuf ~= kSuf then return false end
				local psPet = ps.itemKey and safeNumber(ps.itemKey.battlePetSpeciesID) or 0
				local kPet = safeNumber(key.battlePetSpeciesID) or 0
				if psPet ~= 0 and kPet ~= 0 and psPet ~= kPet then return false end
			end
			ps.isCommodity = false
		end

		local ah = _G.C_AuctionHouse
		-- Empty-result retry guard (Auctionator SearchScan.lua:45,59)
		if ah and not ps.retriedEmpty then
			local hasSearch = nil
			if type(ah.HasSearchResults) == "function" then
				local okH, hs = pcall(ah.HasSearchResults, isCommodity and ps.itemKey or (tableValue(itemIDOrKey) or ps.itemKey))
				if okH and readable(hs) then hasSearch = (hs == true) end
			end
			local shouldRetry = false
			if hasSearch == false then
				shouldRetry = true
			elseif hasSearch == true then
				if isCommodity and type(ah.HasFullCommoditySearchResults) == "function" then
					local okF, full = pcall(ah.HasFullCommoditySearchResults, ps.itemID)
					local q = 0
					if type(ah.GetCommoditySearchResultsQuantity) == "function" then
						local okQ, qv = pcall(ah.GetCommoditySearchResultsQuantity, ps.itemID)
						q = okQ and math.floor(safeNumber(qv) or 0) or 0
					elseif type(ah.GetNumCommoditySearchResults) == "function" then
						q = math.floor(safeNumber(ah.GetNumCommoditySearchResults(ps.itemID)) or 0)
					end
					if okF and readable(full) and full == false and q == 0 then
						shouldRetry = true
					end
				elseif (not isCommodity) and type(ah.HasFullItemSearchResults) == "function" then
					local qKey = tableValue(itemIDOrKey) or ps.itemKey
					local okF, full = pcall(ah.HasFullItemSearchResults, qKey)
					local n = type(ah.GetNumItemSearchResults) == "function" and math.floor(safeNumber(ah.GetNumItemSearchResults(qKey)) or 0) or 0
					if okF and readable(full) and full == false and n == 0 then
						shouldRetry = true
					end
				end
			end
			if shouldRetry then
				ps.retriedEmpty = true
				local okRetry = dispatchSellSearchQuery(ah, ps.itemKey, ps.isCommodity, ps.isEquipment)
				if okRetry then
					return true
				end
			end
		end

		local idx = ps.itemIndex
		local it = idx and sl.items[idx] or nil

		local listings = {}
		local priceThreshold = nil
		local chosenPrice = nil
		local chosenIsOwn = false
		local sellObservedQty = 0
		local sellBuyoutMin = nil
		local allObservedQty = 0
		local allBuyoutMin = nil
		local ownObservedQty = 0
		local sawRandomSuffix = false
		local sellHasFull = false
		local sellNeedMore = false
		local sellQueryKey = nil
		local sellResultCount = 0

		if isCommodity and ah and ah.GetNumCommoditySearchResults and ah.GetCommoditySearchResultInfo then
			if type(ah.HasFullCommoditySearchResults) == "function" then
				local okFC, fc = pcall(ah.HasFullCommoditySearchResults, ps.itemID)
				if okFC and readable(fc) and fc == true then sellHasFull = true end
			end
			local n = math.floor(safeNumber(ah.GetNumCommoditySearchResults(ps.itemID)) or 0)
			sellResultCount = n
			local sumQty = 0
			for i = 1, n do
				local okR, info = pcall(ah.GetCommoditySearchResultInfo, ps.itemID, i)
				if okR and tableValue(info) then
					local up = safeNumber(info.unitPrice)
					local qty = math.max(1, math.floor(safeNumber(info.quantity) or 1))
					local ownQty = math.max(0, math.floor(safeNumber(info.numOwnerItems) or 0))
					local owners = tableValue(info.owners) or {}
					local totalOwners = math.max(#owners, math.floor(safeNumber(info.totalNumberOfOwners) or #owners))
					local isAccountRow = (readable(info.containsAccountItem) and info.containsAccountItem == true)
					local isOwnRow = (readable(info.containsOwnerItem) and info.containsOwnerItem == true) or isAccountRow or (ownQty > 0)
					if up and up > 0 then
						local upInt = math.floor(up)
						sumQty = sumQty + qty
						local row = {
							price = upInt,
							bidPrice = nil,
							quantity = qty,
							numOwnerItems = ownQty,
							containsOwnerItem = isOwnRow,
							containsAccountItem = isAccountRow,
							owners = owners,
							totalNumberOfOwners = totalOwners,
							timeLeftSeconds = safeNumber(info.timeLeftSeconds),
							auctionID = safeNumber(info.auctionID),
							isCommodity = true,
							itemID = ps.itemID,
							itemLink = ps.itemLink,
						}
						listings[#listings + 1] = row
						if isExclusivelyOwnRow(row, true) then
							ownObservedQty = ownObservedQty + qty
						else
							sellBuyoutMin = sellBuyoutMin and math.min(sellBuyoutMin, upInt) or upInt
						end
					end
				end
			end
			local totalQty = sumQty
			if type(ah.GetCommoditySearchResultsQuantity) == "function" then
				local okTQ, tq = pcall(ah.GetCommoditySearchResultsQuantity, ps.itemID)
				if okTQ and safeNumber(tq) and tq > 0 then
					totalQty = math.floor(tq)
				end
			end
			sellObservedQty = totalQty
			if #listings > 0 then
				local r1 = listings[1]
				chosenPrice = r1.price
				-- Auctionator SaleItem.lua:524 self-match check
				if r1.containsOwnerItem and ((tableValue(r1.owners) and readable(r1.owners[1]) and r1.owners[1] == "player")
					or ((r1.numOwnerItems or 0) >= (r1.quantity or 1))) then
					chosenIsOwn = true
				else
					chosenIsOwn = false
				end
			end
		elseif (not isCommodity) and ah and ah.GetNumItemSearchResults and ah.GetItemSearchResultInfo then
			local qKey = tableValue(itemIDOrKey) or ps.itemKey
			sellQueryKey = qKey
			if type(ah.HasFullItemSearchResults) == "function" then
				local okFI, fi = pcall(ah.HasFullItemSearchResults, qKey)
				if okFI and readable(fi) and fi == true then sellHasFull = true end
			end
			local n = math.floor(safeNumber(ah.GetNumItemSearchResults(qKey)) or 0)
			sellResultCount = n
			if (not sellHasFull) and ps.isEquipment == true then
				sellNeedMore = true
			end
			local firstBuyoutRow = nil
			local firstBidOnlyRow = nil
			local groupedByKey = {}
			local isBaseQuery = isBaseItemKey(ps.itemKey)
			local activeEconForVar = ns.DetectActiveEconomy()
			for i = 1, n do
				local okR, info = pcall(ah.GetItemSearchResultInfo, qKey, i)
				if okR and tableValue(info) then
					local bo = safeNumber(info.buyoutAmount)
					local bid = safeNumber(info.bidAmount) or safeNumber(info.minBid)
					local lotQty, bucketQty = resolveItemAuctionLotQty(ps.itemID, info)
					local boInt = (bo and bo > 0) and math.floor(bo) or nil
					local bidInt = (bid and bid > 0) and math.floor(bid) or nil
					local boUnit = boInt and math.max(1, math.floor(boInt / lotQty + 0.5)) or nil
					local bidUnit = bidInt and math.max(1, math.floor(bidInt / lotQty + 0.5)) or nil
					local rowKey = tableValue(info.itemKey)
					if rowKey and not isBaseItemKey(rowKey) then
						noteVariant(rowKey, activeEconForVar)
					end
					if rowKey and (safeNumber(rowKey.itemSuffix, true) or 0) ~= 0 then
						sawRandomSuffix = true
					end
					local isOwn = (readable(info.containsOwnerItem) and info.containsOwnerItem == true)
					local isAccount = (readable(info.containsAccountItem) and info.containsAccountItem == true)
					local isExclOwn = isExclusivelyOwnRow(info, false)
					if isBaseQuery and (boUnit or bidUnit) then
						allObservedQty = allObservedQty + bucketQty
						if isExclOwn then
							ownObservedQty = ownObservedQty + bucketQty
						elseif boUnit then
							allBuyoutMin = allBuyoutMin and math.min(allBuyoutMin, boUnit) or boUnit
						end
					end
					if doesSellItemMatchFromKey(ps.compareKey, ps.itemLink, info.itemKey, info.itemLink) then
						local owners = tableValue(info.owners) or {}
						local totalOwners = math.max(#owners, math.floor(safeNumber(info.totalNumberOfOwners) or #owners))
						local rowLvl = math.floor((rowKey and safeNumber(rowKey.itemLevel)) or safeNumber(info.itemLevel) or 0)
						if boUnit or bidUnit then
							sellObservedQty = sellObservedQty + bucketQty
							if boUnit and not isExclOwn then
								sellBuyoutMin = sellBuyoutMin and math.min(sellBuyoutMin, boUnit) or boUnit
							end
							local gKey = tostring(boUnit or 0) .. ":" .. tostring(bidUnit or 0) .. ":" .. tostring(rowLvl) .. ":" .. (isOwn and "1" or "0") .. ":" .. (isAccount and "1" or "0")
							local existingRow = groupedByKey[gKey]
							if existingRow then
								existingRow.quantity = (existingRow.quantity or 0) + bucketQty
								existingRow.auctionCount = (existingRow.auctionCount or 1) + 1
								if isOwn then
									existingRow.numOwnerItems = (existingRow.numOwnerItems or 0) + bucketQty
								end
								local exOwners = tableValue(existingRow.owners)
								if #owners > 0 then
									if not exOwners or #exOwners == 0 then
										existingRow.owners = owners
										existingRow.totalNumberOfOwners = math.max(existingRow.totalNumberOfOwners or 0, totalOwners)
									else
										local addedDistinct = 0
										for oi = 1, #owners do
											local oname = owners[oi]
											if readable(oname) and type(oname) == "string" and oname ~= "" then
												local dup = false
												for ei = 1, #exOwners do
													if exOwners[ei] == oname then dup = true; break end
												end
												if not dup then
													if not existingRow._ownersCopied then
														local copy = {}
														for ci = 1, #exOwners do copy[ci] = exOwners[ci] end
														exOwners = copy
														existingRow.owners = copy
														existingRow._ownersCopied = true
													end
													exOwners[#exOwners + 1] = oname
													addedDistinct = addedDistinct + 1
												end
											end
										end
										local prevTot = existingRow.totalNumberOfOwners or #exOwners
										existingRow.totalNumberOfOwners = math.max(#exOwners, prevTot + addedDistinct)
										if totalOwners > #owners then
											existingRow.totalNumberOfOwners = math.max(existingRow.totalNumberOfOwners, totalOwners)
										end
									end
								elseif totalOwners > 0 then
									existingRow.totalNumberOfOwners = (existingRow.totalNumberOfOwners or 0) + totalOwners
								end
								if (existingRow.totalNumberOfOwners or 0) > 1 then
									existingRow.multiSeller = true
								end
							else
								local row = {
									price = boUnit,
									bidPrice = bidUnit,
									quantity = bucketQty,
									lotQty = lotQty,
									auctionCount = 1,
									multiSeller = (totalOwners > 1),
									numOwnerItems = isOwn and bucketQty or 0,
									itemLevel = rowLvl,
									containsOwnerItem = isOwn,
									containsAccountItem = isAccount,
									owners = owners,
									totalNumberOfOwners = totalOwners,
									timeLeft = safeNumber(info.timeLeft),
									timeLeftSeconds = safeNumber(info.timeLeftSeconds),
									auctionID = safeNumber(info.auctionID),
									itemLink = (readable(info.itemLink) and type(info.itemLink) == "string") and info.itemLink or ps.itemLink,
									isCommodity = false,
									itemID = ps.itemID,
								}
								groupedByKey[gKey] = row
								listings[#listings + 1] = row
								if boUnit and not firstBuyoutRow then
									firstBuyoutRow = row
								elseif (not boUnit) and bidUnit and not firstBidOnlyRow then
									firstBidOnlyRow = row
								end
							end
						end
					end
				end
			end
			local pick = firstBuyoutRow or firstBidOnlyRow
			if pick then
				chosenPrice = pick.price or pick.bidPrice
				chosenIsOwn = (pick.containsOwnerItem == true)
			end
		end

		local now = nowSellMono()
		if not it and ps.isLastItem then
			local activeIt = sl.items and sl.items[sl.activeIndex]
			if activeIt and activeIt.itemID == ps.itemID then
				local aPet = extractBattlePetInfo(activeIt.itemLink)
				local pPet = ps.itemKey and safeNumber(ps.itemKey.battlePetSpeciesID) or 0
				if pPet == 0 or (aPet or 0) == 0 or pPet == aPet then
					it = activeIt
				end
			end
		end

		-- Track C Lowball / Upward Spike Shield evaluation (zero-alloc via hoisted scratch opts)
		local activeEconForShield = ns.DetectActiveEconomy and ns.DetectActiveEconomy() or nil
		local isRandSufScan = sawRandomSuffix
		local scanSufID = (tableValue(ps.compareKey) and math.floor(safeNumber(ps.compareKey.itemSuffix, true) or 0))
			or (tableValue(ps.itemKey) and math.floor(safeNumber(ps.itemKey.itemSuffix, true) or 0))
			or 0
		local isEquipScan = (not isCommodity) and ((ps.isEquipment == true) or (it ~= nil and OrderFlow.IsSellItemEquipment(it)))
		local sh = OrderFlow._sh
		local bOpts = sh.bodyOpts
		if not isCommodity then
			if it then
				local rSuf, rSufID = sh.isSellItemRandomSuffixBoE(it)
				if rSuf then isRandSufScan = true end
				if scanSufID == 0 and rSufID ~= 0 then scanSufID = rSufID end
			elseif scanSufID ~= 0 then
				isRandSufScan = true
			end
		end

		local bodyPrice = nil
		if ps.itemID and ps.itemID > 0 and ns.Pricing and type(ns.Pricing.GetNormalizedBodyPrice) == "function" then
			bOpts.econKey = activeEconForShield
			bOpts.isRandomSuffixBoE = (not isCommodity) and isRandSufScan
			bOpts.itemLink = (it and it.itemLink) or ps.itemLink
			bOpts.itemLevel = (it and safeNumber(it.itemLevel)) or (tableValue(ps.itemKey) and safeNumber(ps.itemKey.itemLevel)) or 0
			bOpts.suffixID = scanSufID
			bOpts.isEquip = isEquipScan
			bOpts.conservativeAsk = false
			bOpts.allowMarketValueFloor = false
			bodyPrice = ns.Pricing.GetNormalizedBodyPrice(ps.itemID, bOpts)
		end

		local safeExitCap = nil
		if isEquipScan and ns.EquipFlipperEngine and type(ns.EquipFlipperEngine.GetCachedVariantRow) == "function" then
			local linkForEf = (it and it.itemLink) or ps.itemLink
			if readable(linkForEf) and type(linkForEf) == "string" and linkForEf ~= "" then
				local okEf, efRow = pcall(ns.EquipFlipperEngine.GetCachedVariantRow, activeEconForShield, linkForEf, bOpts.itemLevel or 0)
				if okEf and tableValue(efRow) then
					safeExitCap = safeNumber(efRow.safeExitCap) or safeNumber(efRow.compCeilingCap)
				end
			end
		end

		local shieldCostBE, shieldShared = 0, isRandSufScan
		if it then
			local cutForShield = sh.resolveSellCutRateFast(activeEconForShield, it.channel == "vendor")
			local _, _, _, isSh, cBE = sh.resolveCachedSellCostScalars(it, activeEconForShield, cutForShield)
			shieldCostBE = cBE or 0
			shieldShared = isSh == true
		end

		local shield = nil
		if ns.MarketDefense and type(ns.MarketDefense.EvaluateSellListings) == "function" then
			local ownAltSet = (ns.AHChrome and type(ns.AHChrome.BuildOwnAltSet) == "function") and ns.AHChrome.BuildOwnAltSet() or nil
			local isOwnAltFn = (ns.AHChrome and type(ns.AHChrome.IsOwnAltOwner) == "function") and ns.AHChrome.IsOwnAltOwner or nil
			local sOpts = sh.shieldOpts
			sOpts.ownAltSet = ownAltSet
			sOpts.isOwnAltFn = isOwnAltFn
			sOpts.isExclOwnFn = isExclusivelyOwnRow
			sOpts.safeExitCap = safeExitCap
			sOpts.costBE = shieldCostBE
			sOpts.isSharedBasis = shieldShared
			shield = ns.MarketDefense.EvaluateSellListings(listings, isCommodity, sellObservedQty, bodyPrice, sOpts)
		end

		-- Compute fixed priceThreshold (L16227 totalQty<=4 fix + spike cap + non-commodity threshold)
		if isCommodity then
			if #listings > 0 then
				local target = math.max(1, math.min(5000, math.floor(sellObservedQty * 0.2)))
				if shield and (shield.state == "lowball_wick_solo" or shield.state == "sandwich_clamped") and bodyPrice and bodyPrice > 0 then
					priceThreshold = OrderFlow.ComputeCommodityPriceWarningThreshold(bodyPrice)
				else
					local startIdx = (shield and shield.anchorRowIdx and shield.anchorRowIdx >= 1) and shield.anchorRowIdx or 1
					local accum = 0
					for li = startIdx, #listings do
						local row = listings[li]
						accum = accum + (row.quantity or 1)
						if accum >= target then
							local refP = row.price
							if bodyPrice and bodyPrice > 0 then
								local maxRef = math.floor(bodyPrice * 1.50 + 0.5)
								if refP > maxRef then refP = maxRef end
							end
							priceThreshold = OrderFlow.ComputeCommodityPriceWarningThreshold(refP)
							break
						end
					end
					if (not sellHasFull) and target > 0 and accum < target then
						sellNeedMore = true
					end
				end
			end
		else
			if bodyPrice and bodyPrice > 0 then
				priceThreshold = math.max(1, math.floor(bodyPrice * 0.50 + 0.5))
			elseif shield and (shield.anchorPrice or 0) > 0 and (shield.totalCompQty or 0) >= 2 and shield.state ~= "bid_only" then
				priceThreshold = math.max(1, math.floor(shield.anchorPrice * 0.50 + 0.5))
			end
		end

		if it then
			local prevRawAsk1 = it.shieldRawAsk1
			it.currentListings = listings
			it.listingsScanned = true
			it.priceThreshold = priceThreshold
			it.isCommodity = (isCommodity == true)
			if shield then
				it.shieldState = shield.state
				it.shieldAnchorPrice = shield.anchorPrice
				it.shieldAnchorIsOwn = shield.anchorIsOwn
				it.shieldAnchorIsSynthetic = shield.anchorIsSynthetic
				it.shieldAnchorRowIdx = shield.anchorRowIdx
				it.shieldCleanMarketPrice = shield.cleanMarketPrice
				it.shieldRawAsk1 = shield.rawAsk1
				it.shieldAsk1Qty = shield.ask1Qty
				it.shieldAsk1Sellers = shield.ask1Sellers
				it.shieldAsk1DepthPct = shield.ask1DepthPct
				it.shieldAsk2Price = shield.ask2Price
				it.shieldAsk2Qty = shield.ask2Qty
				it.shieldAsk2Sellers = shield.ask2Sellers
				it.shieldSkippedTiers = shield.skippedTiers
				it.shieldSkippedQty = shield.skippedQty
				it.shieldTotalCompQty = shield.totalCompQty
				it.shieldCompSellers = shield.totalCompSellers
				it.shieldBodyPrice = shield.bodyPrice
				it.shieldRawSpikePrice = shield.rawSpikePrice
				it.shieldFirstBidOnlyPrice = shield.firstBidOnlyPrice
				it.shieldScanSerial = (it.shieldScanSerial or 0) + 1
				if (prevRawAsk1 ~= nil and prevRawAsk1 ~= shield.rawAsk1) or ps.reason == "refresh" then
					it.shieldBypassed = false
				end
				if shield.state == "bid_only" then
					it.liveUnit = nil
					it.liveIsOwn = false
					it.existingValue = nil
				elseif shield.anchorIsOwn and (shield.anchorPrice or 0) > 0 then
					it.liveUnit = shield.anchorPrice
					it.liveIsOwn = true
					it.existingValue = shield.anchorPrice
				elseif shield.state == "self_lowball" and (shield.ownTopPrice or 0) > 0 then
					it.liveUnit = shield.ownTopPrice
					it.liveIsOwn = true
					it.existingValue = shield.ownTopPrice
				elseif (shield.rawAsk1 or 0) > 0 then
					it.liveUnit = shield.rawAsk1
					it.liveIsOwn = false
					it.existingValue = shield.rawAsk1
				elseif chosenPrice and chosenPrice > 0 then
					it.liveUnit = chosenPrice
					it.liveIsOwn = chosenIsOwn
					it.existingValue = chosenPrice
				else
					it.liveUnit = nil
					it.liveIsOwn = false
					it.existingValue = nil
				end
			elseif chosenPrice and chosenPrice > 0 then
				it.liveUnit = chosenPrice
				it.liveIsOwn = chosenIsOwn
				it.existingValue = chosenPrice
			else
				it.liveUnit = nil
				it.liveIsOwn = false
				it.existingValue = nil
			end
			it.liveCheckedAt = now
		end
		if ps.isLastItem or (sl.lastItemInfo and sl.lastItemInfo.itemID == ps.itemID) then
			sl.lastItemListings = listings
		end

		local recMin = isCommodity and sellBuyoutMin or allBuyoutMin
		if shield then
			-- Anti-poisoning: write clean shielded anchor (Ask #2 / body), NEVER 1u lowball bait or 1u upward spike!
			if shield.state == "lowball_wick_solo" or shield.state == "upward_spike"
				or shield.state == "sandwich_clamped" or shield.state == "bid_only" then
				recMin = nil
			elseif (isCommodity or OrderFlow._sh.isShieldedPricingState(shield.state)) and (shield.cleanMarketPrice or 0) > 0 then
				if isCommodity or not isRandSufScan then
					recMin = shield.cleanMarketPrice
				end
			end
		end
		local recQty = isCommodity and sellObservedQty or allObservedQty
		if sellNeedMore and ah then
			ps.pagesFetched = (ps.pagesFetched or 0) + 1
			local prevCount = ps.lastResultCount or 0
			local stalled = (ps.morePending == true and sellResultCount <= prevCount)
			local underPageCap = (ps.pagesFetched < 10)
			local hasReqFn = (isCommodity and type(ah.RequestMoreCommoditySearchResults) == "function")
				or ((not isCommodity) and type(ah.RequestMoreItemSearchResults) == "function")
			if underPageCap and not stalled and hasReqFn then
				local reqSerial = ps.serial
				local reqKey = sellQueryKey or ps.itemKey
				local reqItemID = ps.itemID
				local reqIsBase = isCommodity or isBaseItemKey(ps.itemKey)
				local reqRandomSuffix = false
				if not isCommodity then
					if sawRandomSuffix
						or (tableValue(ps.itemKey) and (safeNumber(ps.itemKey.itemSuffix, true) or 0) ~= 0)
						or (tableValue(ps.compareKey) and (safeNumber(ps.compareKey.itemSuffix, true) or 0) ~= 0) then
						reqRandomSuffix = true
					elseif reqItemID and reqItemID > 0 and tableValue(ns.ArmoryData)
						and type(ns.ArmoryData.GetSellPriceIfLoaded) == "function" then
						local okDF, _, df = pcall(ns.ArmoryData.GetSellPriceIfLoaded, reqItemID)
						if okDF and (safeNumber(df) or 0) > 0 then
							reqRandomSuffix = true
						end
					end
				end
				local function finalizePartialSellSearch()
					local s = orderFlow.stages and orderFlow.stages.sell
					if not (s and s.pendingSearch and s.pendingSearch.serial == reqSerial) then return end
					s.pendingSearch = nil
					s.pendingKeyPrime = nil
					if s.pendingPost == nil and ns.AHChannel and ns.AHChannel.Release then
						ns.AHChannel.Release("orderflow_sell")
					end
					if reqItemID and reqItemID > 0 and reqIsBase and recMin and recMin > 0 and recQty > 0
						and (isCommodity or not reqRandomSuffix) then
						MarketScan.RecordLiveItemPrice(reqItemID, recMin, recQty, { itemWide = false })
					end
					notifyOrderFlow()
				end
				local function dispatchRequestMore(attempt)
					local s = orderFlow.stages and orderFlow.stages.sell
					if not (s and s.pendingSearch and s.pendingSearch.serial == reqSerial) then return false end
					local curAH = _G.C_AuctionHouse
					if not (atAH() and curAH) then
						finalizePartialSellSearch()
						return false
					end
					if not isSellThrottledReady() then
						local nextAttempt = (attempt or 0) + 1
						if nextAttempt <= 8 and C_Timer and type(C_Timer.After) == "function" then
							C_Timer.After(0.25, function()
								dispatchRequestMore(nextAttempt)
							end)
							return true
						end
						finalizePartialSellSearch()
						return false
					end
					local okCall, hasMore
					if isCommodity and type(curAH.RequestMoreCommoditySearchResults) == "function" then
						okCall, hasMore = pcall(curAH.RequestMoreCommoditySearchResults, reqItemID)
					elseif (not isCommodity) and type(curAH.RequestMoreItemSearchResults) == "function" then
						okCall, hasMore = pcall(curAH.RequestMoreItemSearchResults, reqKey)
					else
						finalizePartialSellSearch()
						return false
					end
					if okCall and (not readable(hasMore) or hasMore ~= false) then
						return true
					end
					finalizePartialSellSearch()
					return false
				end
				ps.morePending = true
				ps.lastResultCount = sellResultCount
				if isSellThrottledReady() then
					local okCall, hasMore
					if isCommodity then
						okCall, hasMore = pcall(ah.RequestMoreCommoditySearchResults, reqItemID)
					else
						okCall, hasMore = pcall(ah.RequestMoreItemSearchResults, reqKey)
					end
					if okCall and (not readable(hasMore) or hasMore ~= false) then
						notifyOrderFlow()
						return true
					end
					if not (sl.pendingSearch and sl.pendingSearch.serial == reqSerial) then
						return true
					end
				elseif C_Timer and type(C_Timer.After) == "function" then
					notifyOrderFlow()
					C_Timer.After(0.25, function()
						dispatchRequestMore(1)
					end)
					return true
				end
			end
		end

		sl.pendingSearch = nil
		sl.pendingKeyPrime = nil
		if sl.pendingPost == nil and ns.AHChannel and ns.AHChannel.Release then
			ns.AHChannel.Release("orderflow_sell")
		end

		if ps.itemID and ps.itemID > 0 and (isCommodity or isBaseItemKey(ps.itemKey)) then
			if app and app.noteAHSellActivity then app.noteAHSellActivity(2.5) end
			local recItemWide = (sellHasFull == true) and (isCommodity == true or (isBaseItemKey(ps.itemKey) and not MarketScan.HasKnownVariants(ps.itemID, ns.DetectActiveEconomy())))
			if recMin and recMin > 0 and recQty > 0 then
				MarketScan.RecordLiveItemPrice(ps.itemID, recMin, recQty, {
					itemWide = recItemWide,
				})
			elseif sellHasFull and recQty == 0 and ownObservedQty == 0 then
				MarketScan.RecordLiveItemPrice(ps.itemID, nil, 0, { itemWide = recItemWide })
			end
		end

		notifyOrderFlow()
		return true
	end

	function OrderFlow.FormatAuctionPostedMessage(info)
		if type(info) ~= "table" then return "" end
		local name = tostring(info.itemLink or info.name or "Item")
		local qty = math.max(1, math.floor(safeNumber(info.quantity or info.qty) or 1))
		local buyout = math.max(0, math.floor(safeNumber(info.buyoutAmount or info.buyout) or 0))
		local bid = math.max(0, math.floor(safeNumber(info.bidAmount or info.startBid) or 0))
		if qty > 1 then
			local eff = (buyout > 0) and buyout or bid
			return string.format("Posted %sx%d for %s (at %s each)",
				name, qty, ns.FormatMoneyCompact(qty * eff), ns.FormatMoneyCompact(eff))
		end
		local parts = {}
		if bid > 0 then
			parts[#parts + 1] = "bidding at " .. ns.FormatMoneyCompact(bid)
		end
		if buyout > 0 then
			parts[#parts + 1] = "buyout at " .. ns.FormatMoneyCompact(buyout)
		end
		if #parts > 0 then
			return string.format("Posted %s %s", name, table.concat(parts, ", "))
		end
		return string.format("Posted %s", name)
	end

	function OrderFlow.CancelPendingSellPost(reason)
		clearSellSlotCache()
		local sl = orderFlow.stages.sell
		local hadPost = (sl.pendingPost ~= nil)
		local hadWarn = (sl.warningConfirm ~= nil)
		if sl.pendingPost and sl.pendingPost.multisellActive
			and C_AuctionHouse and type(C_AuctionHouse.CancelSell) == "function" then
			pcall(C_AuctionHouse.CancelSell)
		end
		sl.postSerial = (sl.postSerial or 0) + 1
		sl.pendingPost = nil
		sl.warningConfirm = nil
		if sl.pendingSearch == nil and ns.AHChannel and ns.AHChannel.Release then
			ns.AHChannel.Release("orderflow_sell")
		end
		if hadPost or hadWarn then
			setSellNotice(reason or "Post cancelled.", "info")
			notifyOrderFlow()
		end
		return true
	end

	local function armSellPostWatchdog(serial, timeoutMsg)
		if C_Timer and type(C_Timer.After) == "function" then
			C_Timer.After(SELL_POST_WATCHDOG_SEC, function()
				local s = orderFlow.stages.sell
				if s and s.pendingPost and s.pendingPost.serial == serial then
					s.pendingPost = nil
					if s.pendingSearch == nil and ns.AHChannel and ns.AHChannel.Release then
						ns.AHChannel.Release("orderflow_sell")
					end
					setSellNotice(timeoutMsg or "Auction post timed out.", "warning")
					notifyOrderFlow()
				end
			end)
		end
	end

	-- Synchronous hardware-click posting (Auctionator SaleItem.lua parity)
	function OrderFlow.PostSellItem(index, opts)
		if app and app.noteAHSellActivity then app.noteAHSellActivity(2.5) end
		local sl = orderFlow.stages.sell
		opts = type(opts) == "table" and opts or {}
		local idx = index or sl.activeIndex
		local it = sl.items[idx]
		if not it then return false, "no_item" end

		local canPost, blockReason, depCost = OrderFlow.GetSellPostButtonState(idx, opts)
		if not canPost then
			if blockReason == "not_in_bags" or blockReason == "missing_location" then
				it.inBags = 0
				setSellNotice("No sellable " .. tostring(it.name) .. " found in bags.", "warning")
				notifyOrderFlow()
			elseif blockReason == "insufficient_money" then
				setSellNotice("Not enough gold for AH deposit (" .. ns.FormatMoneyCompact(depCost or 0) .. ").", "warning")
				notifyOrderFlow()
			elseif blockReason == "bid_ge_buyout" then
				setSellNotice("Bid price must be lower than Buyout price.", "warning")
				notifyOrderFlow()
			end
			return false, blockReason, depCost
		end

		local bagInfo = findSellableBagSlot(it.itemID, 1, it.itemLink)
		if not bagInfo then return false, "not_in_bags" end
		it.inBags = bagInfo.totalAvail

		local wantQty = safeNumber(opts.qty)
		if wantQty == nil then
			wantQty = OrderFlow.GetSellPostQty(it)
		end
		local qty = math.max(1, math.min(math.floor(wantQty or 1), bagInfo.maxPostQty))

		local buyout, _, bid = OrderFlow.ComputeSellUnitPrice(it)
		if opts.unitPrice ~= nil then buyout = OrderFlow.NormalizeSellPrice(opts.unitPrice) end
		if opts.bidPrice ~= nil then bid = OrderFlow.NormalizeSellPrice(opts.bidPrice) end
		if bagInfo.isCommodity then bid = 0 end

		local dur = safeNumber(opts.duration) or OrderFlow.GetEffectiveSellDuration(it)
		dur = (dur == 1 or dur == 2 or dur == 3) and dur or 2

		-- Low-price & below-vendor confirmation gate (Auctionator SaleItem.lua:635-703)
		if opts.confirmed ~= true then
			local warnReason, warnMsg = OrderFlow.GetSellConfirmationWarning(it, {
				qty = qty,
				unitPrice = buyout,
				bidPrice = bid,
				duration = dur,
			})
			if warnReason then
				sl.warningConfirm = {
					itemIndex = idx,
					reason = warnReason,
					message = warnMsg,
					unitPrice = buyout,
					bidPrice = bid,
					qty = qty,
					duration = dur,
				}
				setSellNotice(warnMsg, "warning")
				notifyOrderFlow()
				return false, "confirm_low_price", warnReason
			end
		end
		sl.warningConfirm = nil

		local ah = _G.C_AuctionHouse
		if not ah then return false, "api_unavailable" end
		if bagInfo.isCommodity and type(ah.PostCommodity) ~= "function" then return false, "api_unavailable" end
		if (not bagInfo.isCommodity) and type(ah.PostItem) ~= "function" then return false, "api_unavailable" end

		if sl.pendingSearch then
			sl.pendingSearch = nil
			sl.pendingKeyPrime = nil
			sl.searchSerial = (sl.searchSerial or 0) + 1
		end

		if ns.AHChannel and ns.AHChannel.TryAcquire then
			local okCh = ns.AHChannel.TryAcquire("orderflow_sell", { preemptScan = true })
			if not okCh then return false, "channel_busy" end
		end

		local countedBefore = it.itemID and getSellableBagCount(it.itemID, it.channel == "vendor", it.itemLink, true, bagInfo.isCommodity == true) or 0
		local beforeBags = math.max(countedBefore, bagInfo.totalAvail or 0)

		local startBidArg = nil
		local buyoutArg = nil
		local okCall, needsConfirm
		if bagInfo.isCommodity then
			buyoutArg = buyout
			okCall, needsConfirm = pcall(ah.PostCommodity, bagInfo.location, dur, qty, buyoutArg)
		else
			if bid > 0 then
				startBidArg = bid
				buyoutArg = (buyout > 0) and buyout or nil
			else
				startBidArg = nil
				buyoutArg = buyout
			end
			okCall, needsConfirm = pcall(ah.PostItem, bagInfo.location, dur, qty, startBidArg, buyoutArg)
		end
		if not okCall then
			if ns.AHChannel and ns.AHChannel.Release then ns.AHChannel.Release("orderflow_sell") end
			return false, "api_error"
		end
		clearSellSlotCache()

		local now = nowSellMono(opts.nowSec)
		local confirmReq = (readable(needsConfirm) and needsConfirm == true)
		local effectiveUnit = (buyoutArg and buyoutArg > 0) and buyoutArg or (startBidArg or 0)
		sl.postSerial = (sl.postSerial or 0) + 1
		local serial = sl.postSerial
		sl.activeIndex = idx
		sl.pendingPost = {
			itemIndex = idx,
			itemID = it.itemID,
			itemLink = bagInfo.itemLink or it.itemLink,
			name = it.name,
			classID = it.classID or bagInfo.classID,
			itemLevel = it.itemLevel or bagInfo.itemLevel or 0,
			quality = it.quality or bagInfo.quality or 1,
			isCommodity = bagInfo.isCommodity == true,
			kind = bagInfo.isCommodity and "commodity" or "item",
			location = bagInfo.location,
			bag = bagInfo.bag,
			slot = bagInfo.slot,
			qty = qty,
			beforeBags = beforeBags,
			unitPrice = effectiveUnit,
			startBid = startBidArg,
			buyout = buyoutArg,
			duration = dur,
			state = confirmReq and "awaiting_confirm" or "posting",
			multisellActive = false,
			multisellCreated = 0,
			multisellTotal = (not bagInfo.isCommodity and qty > 1) and qty or nil,
			serial = serial,
			startedAt = now,
		}

		armSellPostWatchdog(serial, "Auction post timed out.")

		setSellNotice(
			confirmReq
				and string.format("Click Confirm Post to list %dx %s @ %s.", qty, tostring(it.name), ns.FormatMoneyCompact(effectiveUnit))
				or string.format("Posting %dx %s @ %s...", qty, tostring(it.name), ns.FormatMoneyCompact(effectiveUnit)),
			"info"
		)
		local postState = sl.pendingPost and sl.pendingPost.state
		notifyOrderFlow()
		return true, (sl.pendingPost and sl.pendingPost.state) or postState
	end

	function OrderFlow.ConfirmLowPriceSellPost()
		local sl = orderFlow.stages.sell
		local wc = sl and sl.warningConfirm
		if not wc then return false, "no_warning_confirm" end
		sl.warningConfirm = nil
		return OrderFlow.PostSellItem(wc.itemIndex, {
			qty = wc.qty,
			unitPrice = wc.unitPrice,
			bidPrice = wc.bidPrice,
			duration = wc.duration,
			confirmed = true,
		})
	end

	function OrderFlow.ConfirmPendingSellPost()
		local sl = orderFlow.stages.sell
		local p = sl.pendingPost
		if not p or p.state ~= "awaiting_confirm" then return false, "no_pending_confirm" end
		if isSellLegacyAH() then return false, "legacy_ah" end
		if not atAH() then return false, "ah_closed" end
		if not isSellThrottledReady() then return false, "throttled" end

		local ah = _G.C_AuctionHouse
		if not ah then
			OrderFlow.CancelPendingSellPost("AH API unavailable.")
			return false, "api_unavailable"
		end

		clearSellSlotCache()
		local bagInfo = findSellableBagSlot(p.itemID, p.qty, p.itemLink)
		if not bagInfo or not bagInfo.enoughForReq then
			OrderFlow.CancelPendingSellPost("Item moved or missing in bags.")
			return false, "stale_slot"
		end
		p.location = bagInfo.location
		p.bag = bagInfo.bag
		p.slot = bagInfo.slot
		local countedBefore = p.itemID and getSellableBagCount(p.itemID, false, p.itemLink, true, bagInfo.isCommodity == true) or 0
		p.beforeBags = math.max(countedBefore, bagInfo.totalAvail or 0)
		p.state = "confirming"
		sl.postSerial = (sl.postSerial or 0) + 1
		local serial = sl.postSerial
		p.serial = serial
		p.startedAt = nowSellMono()
		armSellPostWatchdog(serial, "Auction post confirmation timed out.")

		local okCall
		if p.kind == "commodity" then
			if type(ah.ConfirmPostCommodity) ~= "function" then
				OrderFlow.CancelPendingSellPost("ConfirmPostCommodity unavailable.")
				return false, "api_unavailable"
			end
			okCall = pcall(ah.ConfirmPostCommodity, p.location, p.duration, p.qty, p.buyout or p.unitPrice)
		else
			if type(ah.ConfirmPostItem) ~= "function" then
				OrderFlow.CancelPendingSellPost("ConfirmPostItem unavailable.")
				return false, "api_unavailable"
			end
			okCall = pcall(ah.ConfirmPostItem, p.location, p.duration, p.qty, p.startBid, p.buyout)
		end
		if not okCall then
			OrderFlow.CancelPendingSellPost("Confirm post failed.")
			return false, "api_error"
		end
		clearSellSlotCache()
		setSellNotice("Confirming post...", "info")
		notifyOrderFlow()
		return true, "confirming"
	end

	-- Vendor Selling (synchronous hardware click when MerchantFrame is open)
	function OrderFlow.SellToVendor(index)
		if ns.VendorHelper and type(ns.VendorHelper.IsActive) == "function" and ns.VendorHelper.IsActive() then
			setSellNotice("Vendor Helper is currently active - wait or click Stop first.", "info")
			notifyOrderFlow()
			return false, "vendor_helper_active"
		end
		local sl = orderFlow.stages.sell
		syncLiveEnvironmentInternal()
		if not orderFlow.env.atVendor then
			setSellNotice("Please open a Vendor to sell.", "warning")
			notifyOrderFlow()
			return false, "vendor_closed"
		end
		local idx = index or sl.activeIndex
		local it = sl.items[idx]
		if not it then return false, "no_item" end
		if (it.remaining or 0) <= 0 or it.status == "done" then return false, "already_done" end
		if not OrderFlow.IsSellItemVendorable(it) then
			setSellNotice(tostring(it.name or "Item") .. " cannot be sold to a vendor.", "warning")
			notifyOrderFlow()
			return false, "not_vendorable"
		end
		local useFn = (C_Container and C_Container.UseContainerItem) or _G.UseContainerItem
		if type(useFn) ~= "function" then return false, "no_api" end

		local beforeBags = getSellableBagCount(it.itemID, true, it.itemLink, false, it.isCommodity == true)
		if beforeBags <= 0 then
			setSellNotice("No " .. tostring(it.name) .. " in bags to vendor.", "warning")
			notifyOrderFlow()
			return false, "not_in_bags"
		end

		local hasCInfo = (C_Container and type(C_Container.GetContainerItemInfo) == "function")
		local soldSlots = 0
		local soldEst = 0
		local leftToSell = it.remaining or beforeBags
		local skippedOversize = false
		local minOversizeCnt = nil
		for _, bag in ipairs(getBagContainerList()) do
			if soldSlots >= 12 or leftToSell <= 0 then break end
			local slots = getContainerNumSlotsSafe(bag)
			for slot = 1, slots do
				if soldSlots >= 12 or leftToSell <= 0 then break end
				local sid, cnt, locked, rawInfo = nil, 0, false, nil
				if hasCInfo then
					local okI, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
					if okI and tableValue(info) then
						rawInfo = info
						sid = safeNumber(info.itemID)
						if (not sid or sid <= 0) and readable(info.hyperlink) and type(info.hyperlink) == "string" then
							sid = tonumber(info.hyperlink:match("item:(%d+)"))
						end
						cnt = safeNumber(info.stackCount) or 1
						locked = (readable(info.isLocked) and info.isLocked == true)
					end
				else
					sid, cnt, locked = getContainerSlotInfoSafe(bag, slot)
				end
				if sid == it.itemID and not locked and cnt and cnt > 0 then
					local slotLink = (rawInfo and readable(rawInfo.hyperlink) and type(rawInfo.hyperlink) == "string") and rawInfo.hyperlink or nil
					local linkOk = sellLinksMatch(slotLink, it.itemLink, it.isCommodity == true)
					local loc = createSellBagLocation(bag, slot)
					local boundOk = (it.allowBound == true) or (not isSellSlotBound(loc, rawInfo))
					if linkOk and boundOk then
						if cnt > leftToSell then
							skippedOversize = true
							if not minOversizeCnt or cnt < minOversizeCnt then minOversizeCnt = cnt end
						else
							local ok = pcall(useFn, bag, slot)
							if ok then
								soldSlots = soldSlots + 1
								soldEst = soldEst + cnt
								leftToSell = math.max(0, leftToSell - cnt)
							end
						end
					end
				end
			end
		end
		if soldSlots <= 0 then
			if skippedOversize then
				setSellNotice(string.format("Split %s stack (%dx > %d to sell) before vendoring.",
					tostring(it.name), minOversizeCnt or 0, leftToSell), "warning")
				notifyOrderFlow()
				return false, "split_needed"
			end
			return false, "sell_failed"
		end

		clearSellSlotCache()
		if ns.AHSellTab and type(ns.AHSellTab.MarkBagsDirty) == "function" then
			ns.AHSellTab.MarkBagsDirty()
		end
		local afterBags = getSellableBagCount(it.itemID, true, it.itemLink, false, it.isCommodity == true)
		local immediateDelta = math.max(0, beforeBags - afterBags)
		if immediateDelta > 0 then
			local applied = math.min(it.remaining or 0, immediateDelta)
			it.soldQty = (it.soldQty or 0) + applied
			it.remaining = math.max(0, (it.totalQty or 0) - it.soldQty)
			it.inBags = afterBags
			sl.totalEarnedCopper = (sl.totalEarnedCopper or 0) + applied * (it.vendorSell or 0)
			if it.remaining <= 0 then
				it.status = "done"
				selectNextPendingSellInternal(idx + 1, "vendor")
			end
			sl.pendingVendorSell = nil
		else
			sl.pendingVendorSell = { { itemIndex = idx, itemID = it.itemID, beforeBags = beforeBags, expectedQty = soldEst, ts = nowSellMono() } }
		end
		setSellNotice(
			skippedOversize
				and string.format("Sold %dx %s to vendor (split remaining %dx stack to finish).", math.min(soldEst, beforeBags), tostring(it.name), minOversizeCnt or 0)
				or string.format("Sold %dx %s to vendor.", math.min(soldEst, beforeBags), tostring(it.name)),
			skippedOversize and "warning" or "positive"
		)
		notifyOrderFlow()
		return true
	end

	function OrderFlow.GetSellPrimaryAction()
		local sl = orderFlow.stages.sell
		local inAH = atAH() and true or false
		local ready = isSellThrottledReady()
		local p = sl.pendingPost
		if p then
			if p.state == "awaiting_confirm" then
				return {
					label = "Confirm Post",
					enabled = inAH and ready,
					wideConfirm = true,
					state = "awaiting_confirm",
					action = "confirm",
				}
			end
			return { label = "Posting...", enabled = false, wideConfirm = true, state = "posting", action = "none" }
		end
		if sl.warningConfirm then
			local canPost = OrderFlow.GetSellPostButtonState(sl.warningConfirm.itemIndex)
			local wReason = sl.warningConfirm.reason
			local warnLbl = (wReason == "high_deposit_24h") and "Confirm 24h Post"
				or ((wReason == "below_breakeven") and "Confirm Loss Post" or "Confirm Low Price")
			return {
				label = warnLbl,
				enabled = canPost,
				wideConfirm = true,
				state = "confirm_warning",
				action = "confirm_warning",
			}
		end
		local cur = sl.items[sl.activeIndex]
		if not cur or cur.status == "done" or cur.status == "skipped" or (cur.remaining or 0) <= 0 then
			local hasOtherPending = OrderFlow.HasOtherPendingSellItem(sl.activeIndex)
			if hasOtherPending then
				local lbl = (cur and cur.status == "skipped") and "Skipped" or "Item Posted"
				return { label = lbl, enabled = false, wideConfirm = false, state = "item_done", action = "none" }
			end
			return { label = "All Posted!", enabled = false, wideConfirm = false, state = "done", action = "none" }
		end
		if cur.channel == "vendor" then
			local canVend = orderFlow.env.atVendor and getSellableBagCount(cur.itemID, true, cur.itemLink) > 0
			return {
				label = "Sell Vendor",
				enabled = canVend,
				wideConfirm = false,
				state = "vendor",
				action = "sell_vendor",
			}
		end
		local canPost, blockReason = OrderFlow.GetSellPostButtonState(sl.activeIndex)
		return {
			label = "Post",
			enabled = canPost,
			wideConfirm = false,
			state = "ah",
			action = "post_ah",
			reason = blockReason,
		}
	end

	local SELL_AH_UI_ERROR_GLOBALS = {
		"ERR_ITEM_NOT_FOUND",
		"ERR_AUCTION_DATABASE_ERROR",
		"ERR_AUCTION_REPAIR_ITEM",
		"ERR_AUCTION_LIMITED_DURATION_ITEM",
		"ERR_AUCTION_USED_CHARGES",
		"ERR_AUCTION_WRAPPED_ITEM",
		"ERR_AUCTION_BAG",
		"ERR_NOT_ENOUGH_MONEY",
		"ERR_AUCTION_HIGHER_BID",
		"ERR_AUCTION_MIN_BID",
		"ERR_AUCTION_HOUSE_UNAVAILABLE",
		"ERR_AUCTION_HOUSE_BUSY",
		"ERR_AUCTION_REMOVED",
	}

	local function isSellAHUIError(msg)
		if type(msg) ~= "string" or msg == "" then return false end
		for _, gName in ipairs(SELL_AH_UI_ERROR_GLOBALS) do
			local val = _G[gName]
			if readable(val) and type(val) == "string" and val ~= "" and msg == val then
				return true
			end
		end
		local lower = msg:lower()
		return lower:find("auction", 1, true) ~= nil
			or lower:find("not enough money", 1, true) ~= nil
			or lower:find("item not found", 1, true) ~= nil
			or lower:find("repair", 1, true) ~= nil
			or lower:find("deposit", 1, true) ~= nil
			or lower:find("cannot sell", 1, true) ~= nil
	end

	local function completePendingSellPost(auctionID)
		local sl = orderFlow.stages.sell
		local p = sl and sl.pendingPost
		if not p then return false end
		clearSellSlotCache()
		sl.pendingPost = nil
		sl.warningConfirm = nil
		if sl.pendingSearch == nil and ns.AHChannel and ns.AHChannel.Release then
			ns.AHChannel.Release("orderflow_sell")
		end

		sl.lastItemInfo = {
			itemID = p.itemID,
			itemLink = p.itemLink,
			name = p.name,
			classID = p.classID,
			itemLevel = p.itemLevel,
			quality = p.quality,
			isCommodity = p.isCommodity,
		}

		local it = sl.items[p.itemIndex]
		local postedQty = math.max(1, math.floor(p.qty or 1))
		local stayOnItem = false
		if it then
			local isCommPost = (p.isCommodity == true) or (it.isCommodity == true)
			local liveBags = it.itemID and getSellableBagCount(it.itemID, it.channel == "vendor", it.itemLink, false, isCommPost) or 0
			if isCommPost then it.bidPrice = 0 end
			sl.totalListedCopper = (sl.totalListedCopper or 0) + (postedQty * (p.unitPrice or 0))
			it.soldQty = (it.soldQty or 0) + postedQty
			local rawTotalBags = it.itemID and getSellableBagCount(it.itemID, it.channel == "vendor", it.itemLink, true, isCommPost) or 0
			local unlockedBags = liveBags
			local beforeBags = (p.beforeBags ~= nil) and p.beforeBags or math.max(liveBags, rawTotalBags)
			local expectedRemaining = math.max(0, beforeBags - postedQty)
			local bagLagged = (rawTotalBags >= beforeBags)
			local remainingBags
			if bagLagged then
				remainingBags = math.max(0, rawTotalBags - postedQty)
			elseif rawTotalBags == 0 and expectedRemaining > 0 then
				local rawLive = it.itemID and getLiveBagCount(it.itemID) or 0
				if rawLive > 0 then
					remainingBags = math.min(expectedRemaining, rawLive)
					bagLagged = true
				else
					remainingBags = 0
				end
			else
				remainingBags = rawTotalBags
			end
			it.inBags = remainingBags
			it._bagLagCap = ((bagLagged or unlockedBags < remainingBags) and remainingBags > 0) and remainingBags or nil
			if remainingBags > 0 then
				if not isCommPost then
					local nextSlot = findSellableBagSlot(it.itemID, 1, it.itemLink)
					if nextSlot and nextSlot.itemLink and nextSlot.itemLink ~= "" then
						it.itemLink = nextSlot.itemLink
					end
				end
				if it.isFromBag == true then
					it.remaining = math.max(math.max(0, (it.totalQty or 0) - it.soldQty), remainingBags)
					it.totalQty = math.max(it.totalQty or 0, it.soldQty + it.remaining)
					local newLimit = OrderFlow.GetSellPostLimit(it)
					local effectiveLimit = (newLimit > 0) and math.min(newLimit, remainingBags) or remainingBags
					it.postQty = math.min(math.max(1, postedQty), it.remaining, effectiveLimit)
					if it.status == "done" or it.status == "skipped" then
						it.status = "pending"
					end
					stayOnItem = true
				else
					it.remaining = math.max(0, (it.totalQty or 0) - it.soldQty)
					if it.remaining <= 0 then
						it.status = "done"
						it.postQty = 0
						it.customQty = false
						stayOnItem = false
					else
						local newLimit = OrderFlow.GetSellPostLimit(it)
						local effectiveLimit = (newLimit > 0) and math.min(newLimit, remainingBags) or remainingBags
						it.postQty = math.min(math.max(1, postedQty), it.remaining, effectiveLimit)
						stayOnItem = true
					end
				end
			else
				it.totalQty = math.max(it.totalQty or 0, it.soldQty)
				it.remaining = 0
				it.inBags = 0
				it._bagLagCap = nil
				it.status = "done"
				it.postQty = 0
				it.customQty = false
				stayOnItem = false
			end
			if not stayOnItem then
				it.bidPrice = 0
				it.customPrice = nil
				it.selectedListingPrice = nil
				it.selectedListingForceMatch = nil
				it.selectedListingIsOwn = nil
				it.selectedListingIsBidOnly = nil
				it.bidFromListing = false
			end
		end

		if stayOnItem and p.itemIndex and atAH() then
			sl.activeIndex = p.itemIndex
			OrderFlow.ScanSellItemMarket(p.itemIndex, "post_refresh")
		else
			if p.itemIndex and sl.items[p.itemIndex] then
				sl.activeIndex = p.itemIndex
			end
			if atAH() and sl.lastItemInfo then
				local refreshIdx = (p.itemIndex and sl.items[p.itemIndex]) and p.itemIndex or nil
				dispatchSellScanInternal(sl.lastItemInfo, refreshIdx, "post_complete_refresh")
			end
		end

		if ns.AHSellTab and type(ns.AHSellTab.MarkBagsDirty) == "function" then
			ns.AHSellTab.MarkBagsDirty()
		end
		setSellNotice(OrderFlow.FormatAuctionPostedMessage({
			name = p.name,
			itemLink = p.name,
			quantity = postedQty,
			buyoutAmount = p.buyout or 0,
			bidAmount = p.startBid or 0,
		}), "positive")
		notifyOrderFlow()
		return true
	end

	local function handleSellAuctionCreated(auctionID)
		local sl = orderFlow.stages.sell
		local p = sl and sl.pendingPost
		if not p or (p.state ~= "posting" and p.state ~= "confirming") then return false end
		if p.kind == "item" and (p.qty or 1) > 1 then
			-- Wait for AUCTION_MULTISELL_UPDATE(created == total) on multi-auction PostItem
			return false
		end
		return completePendingSellPost(auctionID)
	end

	-----------------------------------------------------------------------------------------------
	-- Backward-Compatible Stage 1 CartBuyer Facade + Direct One-Click Buying (WS4)
	-----------------------------------------------------------------------------------------------
	local DIRECT_QUOTE_TIMEOUT = 30
	local DIRECT_BUY_TIMEOUT = 15

	local function isLegacyAuctionClient()
		return (_G.IsUsingLegacyAuctionClient and _G.IsUsingLegacyAuctionClient()) == true
	end

	local function getPlayerCopper()
		if type(GetMoney) ~= "function" then return nil end
		local ok, m = pcall(GetMoney)
		return ok and safeNumber(m) or nil
	end

	local function armDirectBuyWatchdog(serial, expectedState, timeoutSec, msg, cancelServer)
		if C_Timer and type(C_Timer.After) == "function" then
			C_Timer.After(timeoutSec, function()
				local d = orderFlow.stages.ah and orderFlow.stages.ah.directBuy
				if d and d.serial == serial and d.state == expectedState then
					CartBuyer.CancelDirectBuy(msg, cancelServer)
				end
			end)
		end
	end

	function CartBuyer.GetState()
		syncCartBuyerMirror()
		return cartBuyer
	end

	function CartBuyer.SetOnUpdate(fn)
		cartBuyer.onUpdate = fn
	end

	function CartBuyer.GetOverviewStats()
		local st = OrderFlow.GetStageStats("ah")
		return {
			totalItems = st.total,
			boughtItems = st.done,
			remainingItems = st.remaining,
			totalUnits = st.totalUnits,
			boughtUnits = st.doneUnits,
			remainingUnits = st.remainingUnits,
			totalEstCopper = st.totalEstCopper,
			spentCopper = st.spentCopper,
			remainingEstCopper = st.remainingEstCopper,
		}
	end

	function CartBuyer.IsPurchaseInFlight()
		local ah = orderFlow.stages.ah
		return ah.directBuy ~= nil or ah.pendingExternal ~= nil or ah.pendingExternalBid ~= nil
	end

	function CartBuyer.CancelDirectBuy(reason, cancelServerOrOpts)
		local ah = orderFlow.stages.ah
		local d = ah.directBuy
		local silent = false
		local cancelServer = true
		if type(cancelServerOrOpts) == "table" then
			silent = (cancelServerOrOpts.silent == true)
			if cancelServerOrOpts.cancelServer ~= nil then
				cancelServer = (cancelServerOrOpts.cancelServer == true)
			end
		elseif cancelServerOrOpts ~= nil then
			cancelServer = (cancelServerOrOpts == true)
		end

		if d and d.kind == "commodity"
			and (d.state == "quoting" or d.state == "awaiting_confirm" or d.state == "confirming") then
			if cancelServer and C_AuctionHouse and type(C_AuctionHouse.CancelCommoditiesPurchase) == "function" then
				pcall(C_AuctionHouse.CancelCommoditiesPurchase)
			end
		end

		ah.directBuy = nil
		if ah.pendingExternal and ah.pendingExternal.fromDirectBuy then
			ah.pendingExternal = nil
		end
		ah.pendingExternalBid = nil
		ah.externalBidSerial = (ah.externalBidSerial or 0) + 1
		ah.selfBidInFlight = false
		ah.directBuySerial = (ah.directBuySerial or 0) + 1

		if ns.AHChannel and ns.AHChannel.Release then
			ns.AHChannel.Release("cart_buyer")
		end

		if not silent then
			if type(reason) == "string" and reason ~= "" then
				orderFlow.notice = reason
				orderFlow.noticeKind = "warning"
			end
			notifyOrderFlow()
		else
			syncCartBuyerMirror()
		end
		return d ~= nil
	end

	function CartBuyer.LoadTerms(terms, title)
		if orderFlow.stages.ah.directBuy then
			CartBuyer.CancelDirectBuy(nil, { silent = true, cancelServer = true })
		end
		return OrderFlow.LoadAHTerms(terms, title)
	end

	function CartBuyer.GetAllDestinations()
		return OrderFlow.GetAllDestinations()
	end

	function CartBuyer.GetDestinationFilter()
		return OrderFlow.GetDestinationFilter()
	end

	function CartBuyer.GetVisibleItems()
		return OrderFlow.GetVisibleStageEntries("ah")
	end

	function CartBuyer.SetDestinationFilter(destKeyOrNil)
		return OrderFlow.SetDestinationFilter(destKeyOrNil)
	end

	function CartBuyer.OnAuctionHouseShow()
		return OrderFlow.OnAuctionHouseShow()
	end

	function CartBuyer.OpenInAH(index)
		local ah = orderFlow.stages.ah
		local idx = index or ah.activeIndex
		if ns.AHChannel and ns.AHChannel.IsBusy and ns.AHChannel.IsBusy("cart_buyer") then
			orderFlow.notice = "Auction House channel is busy (" .. tostring(ns.AHChannel.GetOwner() or "busy") .. "). Try again shortly."
			orderFlow.noticeKind = "warning"
			notifyOrderFlow()
			return false, "ah_busy"
		end
		if ah.directBuy then
			local dbState = ah.directBuy.state
			local isSameActiveQuote = (ah.directBuy.index == idx)
				and (dbState == "quoting" or dbState == "awaiting_confirm" or dbState == "confirming" or dbState == "buying")
			if isSameActiveQuote then
				ah.activeIndex = idx
				orderFlow.active = true
				notifyOrderFlow()
				return true
			end
			CartBuyer.CancelDirectBuy(nil, { silent = true, cancelServer = true })
		end
		local item = ah.items[idx]
		if not item then return false end
		ah.activeIndex = idx
		orderFlow.active = true
		if item.remaining <= 0 or item.status == "done" or item.status == "skipped" then
			notifyOrderFlow()
			return false
		end
		if not atAH() then
			orderFlow.env.atAH = false
			ah.waitingForAH = true
			orderFlow.notice = "Please open Auction House to start."
			orderFlow.noticeKind = "warning"
			notifyOrderFlow()
			return false
		end
		orderFlow.env.atAH = true
		ah.waitingForAH = false
		for i, it in ipairs(ah.items) do
			if it.status == "active" and i ~= idx then
				it.status = (it.remaining > 0) and "pending" or "done"
			end
		end
		item.status = "active"
		local isVendCheaper = OrderFlow.EvaluateVendorCheaperAlert and OrderFlow.EvaluateVendorCheaperAlert(item, item.liveUnit or item.targetUnit)
		if isVendCheaper then
			orderFlow.notice = string.format("VENDOR CHEAPER! %s is %s at Vendor (%s) vs %s AH - save %s/ea at NPC!",
				tostring(item.name),
				ns.FormatMoneyCompact(item.vendorUnitPrice),
				tostring(item.vendorDiscountLabel or "Base"),
				ns.FormatMoneyCompact(item.liveUnit or item.targetUnit),
				ns.FormatMoneyCompact(item.vendorOverpayCopper))
			orderFlow.noticeKind = "danger"
		else
			orderFlow.notice = string.format("Loaded %s (Qty %d) in Blizzard AH - click Buy in the AH window.", tostring(item.name), item.remaining)
			orderFlow.noticeKind = "info"
		end
		app.searchAH(item.name, item.remaining, item.itemID)
		notifyOrderFlow()
		return true
	end

	function CartBuyer.SelectItem(index)
		local ah = orderFlow.stages.ah
		if not index or index < 1 or index > #ah.items then return end
		if ah.directBuy then
			CartBuyer.CancelDirectBuy(nil, { silent = true, cancelServer = true })
		end
		ah.activeIndex = index
		local item = ah.items[index]
		if item and item.remaining > 0 and item.status ~= "done" and item.status ~= "skipped" and atAH() then
			CartBuyer.OpenInAH(index)
		else
			notifyOrderFlow()
		end
	end

	function CartBuyer.SelectNextPending()
		local ah = orderFlow.stages.ah
		if ah.directBuy then
			CartBuyer.CancelDirectBuy(nil, { silent = true, cancelServer = true })
		end
		local nextIdx = selectNextPendingAH((ah.activeIndex or 1) + 1)
		if nextIdx then
			if atAH() then
				CartBuyer.OpenInAH(nextIdx)
			else
				notifyOrderFlow()
			end
			return nextIdx
		end
		orderFlow.notice = "All items in the shopping cart are bought!"
		orderFlow.noticeKind = "positive"
		notifyOrderFlow()
		return nil
	end

	local recordPurchasedToCollectMail

	local function recordAHInTransit(item, qtyBought)
		local qty = math.max(0, math.floor((tonumber(qtyBought) or 0) + 0.5))
		if not (item and qty > 0) then return end
		local itemID = safeNumber(item.itemID)
		if (not itemID or itemID <= 0) and type(item.name) == "string" and lookupID then
			itemID = safeNumber(lookupID(item.name))
		end
		if not (itemID and itemID > 0) then return end
		local inv = ns.Analytics and ns.Analytics.Inventory
		local store = ns.Analytics and ns.Analytics.Store
		local toChar = app and app.charKey
		if inv and type(inv.RecordInTransitMail) == "function" and toChar and toChar ~= "" then
			local econ = (app.char and app.char.economy)
				or (store and type(store.DeriveEcon) == "function" and store.DeriveEcon(toChar))
				or nil
			local nowT = (type(_G.time) == "function" and _G.time()) or (os and os.time and os.time()) or 0
			pcall(inv.RecordInTransitMail, toChar, { { itemID = itemID, qty = qty } }, 0, nowT, "Auction House", econ, { dedupWindowSec = 5, ahSource = "cart_buyer" })
		end
	end

	function CartBuyer.MarkBought(index)
		local ah = orderFlow.stages.ah
		if ah.directBuy then
			CartBuyer.CancelDirectBuy(nil, { silent = true, cancelServer = true })
		end
		ah.pendingExternalBid = nil
		ah.externalBidSerial = (ah.externalBidSerial or 0) + 1
		local idx = index or ah.activeIndex
		local item = ah.items[idx]
		if not item then return false end
		local remBefore = math.max(0, tonumber(item.remaining) or ((item.needed or 0) - (item.bought or 0)))
		local paidUnit = (item.liveUnit and item.liveUnit > 0) and item.liveUnit or (item.targetUnit or item.unitPrice or 0)
		ah.spentCopper = (tonumber(ah.spentCopper) or 0) + (paidUnit * remBefore)
		item.bought = item.needed
		item.remaining = 0
		item.totalPrice = 0
		item.status = "done"
		if remBefore > 0 then
			if recordPurchasedToCollectMail then
				recordPurchasedToCollectMail(item, remBefore)
			end
			recordAHInTransit(item, remBefore)
		end
		local nextIdx = selectNextPendingAH(idx + 1)
		if nextIdx then
			if atAH() then
				CartBuyer.OpenInAH(nextIdx)
			else
				notifyOrderFlow()
			end
		else
			orderFlow.notice = "All items in the shopping cart are bought!"
			orderFlow.noticeKind = "positive"
			notifyOrderFlow()
		end
		return true
	end

	CartBuyer._ResolveItemAuctionLotQty = resolveItemAuctionLotQty

	-- Synchronous hardware-click direct buy (Click 1 for commodity, 1-click for item buyout)
	function CartBuyer.StartDirectBuy(index)
		local ah = orderFlow.stages.ah
		local idx = index or ah.activeIndex
		local item = ah.items[idx]
		if not item then return false, "no_item" end
		if not atAH() then
			orderFlow.notice = "Please open Auction House to start."
			orderFlow.noticeKind = "warning"
			notifyOrderFlow()
			return false, "ah_closed"
		end
		if isLegacyAuctionClient() then
			orderFlow.notice = "Direct AH buying is not supported on the legacy Auction House client."
			orderFlow.noticeKind = "warning"
			notifyOrderFlow()
			return false, "legacy_ah"
		end
		if (item.remaining or 0) <= 0 or item.status == "done" or item.status == "skipped" then
			return false, "already_done"
		end
		if ah.directBuy ~= nil then
			return false, "purchase_in_flight"
		end
		if item.overBuyCap == true then
			orderFlow.notice = "Live AH price exceeds Max Buy cap - use Open in AH to inspect."
			orderFlow.noticeKind = "danger"
			notifyOrderFlow()
			return false, "over_buy_cap"
		end
		if OrderFlow.EvaluateVendorCheaperAlert and OrderFlow.EvaluateVendorCheaperAlert(item, item.liveUnit or item.targetUnit) then
			orderFlow.notice = string.format("VENDOR CHEAPER! %s is %s at Vendor (%s) vs %s AH - use Move -> Vendor!",
				tostring(item.name),
				ns.FormatMoneyCompact(item.vendorUnitPrice),
				tostring(item.vendorDiscountLabel or "Base"),
				ns.FormatMoneyCompact(item.liveUnit or item.targetUnit))
			orderFlow.noticeKind = "danger"
			notifyOrderFlow()
			return false, "vendor_cheaper"
		end
		if not C_AuctionHouse then
			return false, "api_unavailable"
		end
		if type(C_AuctionHouse.IsThrottledMessageSystemReady) == "function"
			and not C_AuctionHouse.IsThrottledMessageSystemReady() then
			orderFlow.notice = "Auction House busy - click Buy again in a moment."
			orderFlow.noticeKind = "warning"
			notifyOrderFlow()
			return false, "throttled"
		end

		local money = getPlayerCopper()

		if item.liveKind == "commodity" then
			if type(C_AuctionHouse.StartCommoditiesPurchase) ~= "function" then
				return false, "api_unavailable"
			end
			local itemID = safeNumber(item.itemID)
			if not itemID or itemID <= 0 then
				return false, "invalid_item"
			end
			local remQty = math.max(1, math.floor(safeNumber(item.remaining) or 1))
			local availQty = safeNumber(item.liveAvailQty)
			local buyQty = (availQty and availQty > 0) and math.min(remQty, math.floor(availQty)) or remQty
			local expectedTotal = nil
			if availQty and availQty > 0 and safeNumber(item.liveTotal) and item.liveTotal > 0 and buyQty == math.floor(availQty) then
				expectedTotal = math.floor(item.liveTotal)
			elseif safeNumber(item.liveUnit) and item.liveUnit > 0 then
				expectedTotal = math.floor(item.liveUnit * buyQty)
			end
			if not expectedTotal or expectedTotal <= 0 then
				return false, "no_live_price"
			end
			local maxCap = (safeNumber(item.maxBuyUnit) and item.maxBuyUnit > 0) and item.maxBuyUnit or nil
			if maxCap and safeNumber(item.liveUnit) and item.liveUnit > maxCap then
				orderFlow.notice = "Live AH price exceeds Max Buy cap - purchase blocked."
				orderFlow.noticeKind = "danger"
				notifyOrderFlow()
				return false, "over_buy_cap"
			end
			if money ~= nil and expectedTotal > money then
				orderFlow.notice = "Not enough gold for this purchase."
				orderFlow.noticeKind = "danger"
				notifyOrderFlow()
				return false, "insufficient_gold"
			end

			local tolMax = math.max(expectedTotal + buyQty, math.ceil(expectedTotal * 1.05))
			local capOrTolMax = maxCap and math.min(tolMax, math.floor(maxCap * buyQty)) or tolMax

			if ns.AHChannel and ns.AHChannel.TryAcquire then
				local okLease, errLease = ns.AHChannel.TryAcquire("cart_buyer", { kind = "commodity", preemptScan = true })
				if not okLease then
					orderFlow.notice = "Auction House channel busy (" .. tostring(errLease or "busy") .. ")."
					orderFlow.noticeKind = "warning"
					notifyOrderFlow()
					return false, errLease or "channel_busy"
				end
			end

			ah.directBuySerial = (ah.directBuySerial or 0) + 1
			local serial = ah.directBuySerial
			local d = {
				kind = "commodity",
				state = "quoting",
				index = idx,
				itemID = itemID,
				name = item.name,
				qty = buyQty,
				expectedTotal = expectedTotal,
				maxTotal = capOrTolMax,
				maxBuyUnit = maxCap,
				serial = serial,
				startedAt = (GetTime and GetTime()) or 0,
			}
			ah.directBuy = d
			ah.activeIndex = idx
			orderFlow.active = true
			orderFlow.notice = string.format("Quoting %dx %s...", buyQty, tostring(item.name))
			orderFlow.noticeKind = "info"
			notifyOrderFlow()

			-- Strictly 2 arguments: StartCommoditiesPurchase(itemID, buyQty)
			local ok, accepted = pcall(C_AuctionHouse.StartCommoditiesPurchase, itemID, buyQty)
			if ah.directBuy ~= d then
				return false, "aborted_during_call"
			end
			if not ok or accepted == false then
				CartBuyer.CancelDirectBuy("Could not start commodity purchase.", false)
				return false, "start_failed"
			end
			armDirectBuyWatchdog(serial, "quoting", DIRECT_QUOTE_TIMEOUT, "Commodity quote timed out (30s) - retry.", true)
			return true
		elseif item.liveKind == "item" then
			if type(C_AuctionHouse.PlaceBid) ~= "function" then
				return false, "api_unavailable"
			end
			local auctionID = safeNumber(item.liveAuctionID)
			local buyout = safeNumber(item.liveBuyout)
			local auctionQty = CartBuyer._ResolveItemAuctionLotQty(item.itemID, { auctionID = auctionID, quantity = item.liveAuctionQty }, auctionID)
			if not auctionID or auctionID <= 0 or not buyout or buyout <= 0 then
				return false, "no_live_auction"
			end
			buyout = math.floor(buyout)
			local unitBuyout = buyout / auctionQty
			local maxCap = (safeNumber(item.maxBuyUnit) and item.maxBuyUnit > 0) and item.maxBuyUnit or nil
			if maxCap and unitBuyout > maxCap then
				orderFlow.notice = "Live AH unit buyout exceeds Max Buy cap - purchase blocked."
				orderFlow.noticeKind = "danger"
				notifyOrderFlow()
				return false, "over_buy_cap"
			end
			if money ~= nil and buyout > money then
				orderFlow.notice = "Not enough gold for this auction."
				orderFlow.noticeKind = "danger"
				notifyOrderFlow()
				return false, "insufficient_gold"
			end

			if ns.AHChannel and ns.AHChannel.TryAcquire then
				local okLease, errLease = ns.AHChannel.TryAcquire("cart_buyer", { kind = "item", preemptScan = true })
				if not okLease then
					orderFlow.notice = "Auction House channel busy (" .. tostring(errLease or "busy") .. ")."
					orderFlow.noticeKind = "warning"
					notifyOrderFlow()
					return false, errLease or "channel_busy"
				end
			end

			ah.directBuySerial = (ah.directBuySerial or 0) + 1
			local serial = ah.directBuySerial
			local d = {
				kind = "item",
				state = "buying",
				index = idx,
				itemID = item.itemID,
				name = item.name,
				auctionID = auctionID,
				buyoutAmount = buyout,
				qty = auctionQty,
				serial = serial,
				startedAt = (GetTime and GetTime()) or 0,
			}
			ah.directBuy = d
			ah.activeIndex = idx
			orderFlow.active = true
			orderFlow.notice = string.format("Buying %dx %s for %s...", auctionQty, tostring(item.name), ns.FormatMoneyCompact(buyout))
			orderFlow.noticeKind = "info"
			notifyOrderFlow()

			local cap = ns.Analytics and ns.Analytics.Capture
			if cap and type(cap.CacheAuctionInfo) == "function" then
				local seedKey = { itemID = item.itemID }
				pcall(cap.CacheAuctionInfo, {
					auctionID = auctionID,
					itemKey = seedKey,
					itemID = item.itemID,
					buyoutAmount = buyout,
					quantity = auctionQty,
				}, seedKey)
			end
			ah.selfBidInFlight = true
			local ok, accepted = pcall(C_AuctionHouse.PlaceBid, auctionID, buyout)
			ah.selfBidInFlight = false
			if ah.directBuy ~= d then
				return false, "aborted_during_call"
			end
			if not ok or accepted == false then
				CartBuyer.CancelDirectBuy("Buyout failed - listing may have moved.", false)
				return false, "bid_failed"
			end
			armDirectBuyWatchdog(serial, "buying", DIRECT_BUY_TIMEOUT, "Item buyout timed out (15s) - listing may have been sniped.", false)
			return true
		end

		return false, "needs_live_search"
	end

	-- Synchronous hardware-click Click 2 for Commodity Buy
	function CartBuyer.ConfirmDirectBuy(index)
		local ah = orderFlow.stages.ah
		local d = ah.directBuy
		if not d or d.kind ~= "commodity" or d.state ~= "awaiting_confirm" then
			return false, "not_awaiting_confirm"
		end
		if index ~= nil and index ~= d.index then
			return false, "index_mismatch"
		end
		if not atAH() then
			CartBuyer.CancelDirectBuy("Auction House closed before confirm.", false)
			return false, "ah_closed"
		end
		if isLegacyAuctionClient() then
			CartBuyer.CancelDirectBuy("Legacy AH client unsupported.", false)
			return false, "legacy_ah"
		end
		if not (C_AuctionHouse and type(C_AuctionHouse.ConfirmCommoditiesPurchase) == "function") then
			CartBuyer.CancelDirectBuy("ConfirmCommoditiesPurchase unavailable.", true)
			return false, "api_unavailable"
		end
		if type(C_AuctionHouse.GetQuoteDurationRemaining) == "function" then
			local okQ, rem = pcall(C_AuctionHouse.GetQuoteDurationRemaining)
			local remNum = okQ and safeNumber(rem) or nil
			if remNum ~= nil and remNum <= 0 then
				CartBuyer.CancelDirectBuy("Commodity quote expired - click Buy again.", true)
				return false, "quote_expired"
			end
		end

		local money = getPlayerCopper()
		if money ~= nil and d.verifiedTotal and d.verifiedTotal > money then
			CartBuyer.CancelDirectBuy("Not enough gold for Blizzard's quote.", true)
			return false, "insufficient_gold"
		end

		ah.directBuySerial = (ah.directBuySerial or 0) + 1
		local serial = ah.directBuySerial
		d.serial = serial
		d.state = "confirming"
		ah.pendingExternal = {
			index = d.index,
			itemID = d.itemID,
			quantity = d.qty,
			verifiedTotal = d.verifiedTotal,
			fromDirectBuy = true,
		}
		orderFlow.notice = string.format("Confirming %dx %s...", d.qty, tostring(d.name))
		orderFlow.noticeKind = "info"
		notifyOrderFlow()

		local ok, accepted = pcall(C_AuctionHouse.ConfirmCommoditiesPurchase, d.itemID, d.qty)
		if ah.directBuy ~= d then
			return false, "aborted_during_call"
		end
		if not ok or accepted == false then
			CartBuyer.CancelDirectBuy("Commodity purchase confirmation failed.", true)
			return false, "confirm_failed"
		end
		armDirectBuyWatchdog(serial, "confirming", DIRECT_QUOTE_TIMEOUT, "Commodity purchase timed out (30s).", false)
		return true
	end

	function CartBuyer.GetPrimaryAction()
		local ah = orderFlow.stages.ah
		local inAH = atAH() and true or false
		local d = ah.directBuy
		if d then
			if d.state == "quoting" then
				return { label = "Quoting...", enabled = false, wideConfirm = false, state = "quoting", action = "none" }
			elseif d.state == "awaiting_confirm" then
				local amt = d.verifiedTotal or d.expectedTotal or 0
				return {
					label = "Confirm " .. ns.FormatMoneyCompact(amt),
					enabled = inAH,
					wideConfirm = true,
					state = "awaiting_confirm",
					action = "confirm",
				}
			elseif d.state == "confirming" then
				return { label = "Buying...", enabled = false, wideConfirm = true, state = "confirming", action = "none" }
			elseif d.state == "buying" then
				return { label = "Buying...", enabled = false, wideConfirm = false, state = "buying", action = "none" }
			end
		end

		local cur = ah.items[ah.activeIndex]
		if not cur then
			return { label = "Open in AH", enabled = false, wideConfirm = false, state = "idle", action = "none" }
		end
		if cur.status == "done" or cur.status == "skipped" or (cur.remaining or 0) <= 0 then
			local stats = OrderFlow.GetStageStats("ah")
			return {
				label = (stats and stats.complete) and "All Bought!" or "Open in AH",
				enabled = false,
				wideConfirm = false,
				state = "idle",
				action = "none",
			}
		end
		if cur.vendorCheaperAlert == true then
			return {
				label = "Move -> Vendor",
				enabled = true,
				wideConfirm = false,
				state = "vendor_alert",
				action = "move_to_vendor",
			}
		end
		if not inAH then
			return { label = "Open in AH", enabled = false, wideConfirm = false, state = "idle", action = "none" }
		end
		if isLegacyAuctionClient() or cur.overBuyCap == true then
			return { label = "Open in AH", enabled = true, wideConfirm = false, state = "idle", action = "open_in_ah" }
		end
		if cur.liveKind == "commodity" and (safeNumber(cur.liveUnit) or 0) > 0 then
			local remQty = math.max(1, math.floor(safeNumber(cur.remaining) or 1))
			local availQty = safeNumber(cur.liveAvailQty)
			local buyQty = (availQty and availQty > 0) and math.min(remQty, math.floor(availQty)) or remQty
			return {
				label = string.format("Buy %dx", buyQty),
				enabled = true,
				wideConfirm = false,
				state = "idle",
				action = "start_buy",
			}
		elseif cur.liveKind == "item" and safeNumber(cur.liveAuctionID) and (safeNumber(cur.liveBuyout) or 0) > 0 then
			local aQty = math.max(1, math.floor(safeNumber(cur.liveAuctionQty) or 1))
			local overStack = aQty > (safeNumber(cur.remaining) or 1)
			return {
				label = overStack and string.format("Buy %dx (!)", aQty) or string.format("Buy %dx", aQty),
				enabled = true,
				wideConfirm = false,
				state = "idle",
				action = "start_buy",
				overbuyStackWarning = overStack,
			}
		end
		return { label = "Open in AH", enabled = true, wideConfirm = false, state = "idle", action = "open_in_ah" }
	end

	function CartBuyer.ExecutePrimaryAction()
		local pa = CartBuyer.GetPrimaryAction()
		if not pa or not pa.enabled then
			return false, "disabled"
		end
		if pa.action == "confirm" then
			return CartBuyer.ConfirmDirectBuy()
		elseif pa.action == "start_buy" then
			return CartBuyer.StartDirectBuy()
		elseif pa.action == "move_to_vendor" then
			return OrderFlow.MoveAHItemToVendor()
		elseif pa.action == "open_in_ah" then
			return CartBuyer.OpenInAH()
		end
		return false, "none"
	end

	function CartBuyer.GetCancelAction()
		local ah = orderFlow.stages.ah
		if ah.directBuy ~= nil then
			return { label = "Cancel Buy", enabled = true, active = true, action = "cancel_buy" }
		end
		local cur = ah.items[ah.activeIndex]
		if cur and cur.status ~= "done" and cur.status ~= "skipped" and (cur.remaining or 0) > 0 and cur.vendorCheaperAlert == true then
			return { label = "Open in AH", enabled = (atAH() and true or false), active = false, action = "open_in_ah" }
		end
		local canMark = cur ~= nil and cur.status ~= "done" and cur.status ~= "skipped" and (cur.remaining or 0) > 0
		return { label = "Mark Bought", enabled = canMark, active = false, action = "mark_bought" }
	end

	function CartBuyer.OnCommodityPurchaseConfirmed(itemID, quantity)
		local chOwner = ns.AHChannel and ns.AHChannel.GetOwner and ns.AHChannel.GetOwner()
		if chOwner == "sniper" or chOwner == "ah_buy" then
			return
		end
		local ah = orderFlow.stages.ah
		if ah.directBuy and ah.directBuy.kind == "commodity" and ah.directBuy.state == "confirming" then
			return
		end
		if not orderFlow.active or #ah.items == 0 then return end
		local id = safeNumber(itemID)
		local qty = safeNumber(quantity)
		if id and id > 0 and qty and qty > 0 then
			ah.pendingExternal = { itemID = id, quantity = qty }
			syncCartBuyerMirror()
		end
	end

	function CartBuyer.OnItemBidPlaced(auctionID, bidAmount)
		local ah = orderFlow.stages.ah
		-- Ignore self-initiated CartBuyer PlaceBid and SniperEngine bids
		if ah.selfBidInFlight then return end
		local aid = safeNumber(auctionID)
		if ah.directBuy and ah.directBuy.kind == "item" and aid and ah.directBuy.auctionID == aid then
			return
		end
		local chOwner = ns.AHChannel and ns.AHChannel.GetOwner and ns.AHChannel.GetOwner()
		if chOwner == "sniper" or chOwner == "ah_buy" then
			return
		end
		if not orderFlow.active or #ah.items == 0 then return end
		local amt = safeNumber(bidAmount)
		if not aid or aid <= 0 or not amt or amt <= 0 then return end
		local matchedIdx = nil
		local aInfo = nil
		local cur = ah.items[ah.activeIndex]
		if cur and cur.remaining > 0 and cur.status ~= "done" and cur.status ~= "skipped" and cur.liveAuctionID == aid then
			matchedIdx = ah.activeIndex
		else
			for i, it in ipairs(ah.items) do
				if it.remaining > 0 and it.status ~= "done" and it.status ~= "skipped" and it.liveAuctionID == aid then
					matchedIdx = i
					break
				end
			end
		end
		if not matchedIdx and C_AuctionHouse and type(C_AuctionHouse.GetAuctionInfoByID) == "function" then
			local okA, rawInfo = pcall(C_AuctionHouse.GetAuctionInfoByID, aid)
			aInfo = okA and tableValue(rawInfo) or nil
			local aItemID = aInfo and (safeNumber(aInfo.itemID) or (tableValue(aInfo.itemKey) and safeNumber(aInfo.itemKey.itemID))) or nil
			local aBuyout = aInfo and safeNumber(aInfo.buyoutAmount) or nil
			if aItemID and aItemID > 0 and aBuyout and aBuyout > 0 and math.floor(amt) == math.floor(aBuyout) then
				if cur and cur.itemID == aItemID and cur.remaining > 0 and cur.status ~= "done" and cur.status ~= "skipped" then
					matchedIdx = ah.activeIndex
				else
					for i, it in ipairs(ah.items) do
						if it.itemID == aItemID and it.remaining > 0 and it.status ~= "done" and it.status ~= "skipped" then
							matchedIdx = i
							break
						end
					end
				end
			end
		end
		if not matchedIdx then return end
		local item = ah.items[matchedIdx]
		local verifiedBuyout = (aInfo and safeNumber(aInfo.buyoutAmount)) or safeNumber(item.liveBuyout)
		if not verifiedBuyout or verifiedBuyout <= 0 or math.floor(amt) ~= math.floor(verifiedBuyout) then
			return
		end
		local qty = CartBuyer._ResolveItemAuctionLotQty(item.itemID, aInfo or { auctionID = aid, quantity = item.liveAuctionQty }, aid)
		ah.externalBidSerial = (ah.externalBidSerial or 0) + 1
		local extSerial = ah.externalBidSerial
		local entry = {
			auctionID = aid,
			buyoutAmount = math.floor(amt),
			itemID = item.itemID,
			index = matchedIdx,
			qty = math.max(1, math.floor(qty)),
			serial = extSerial,
		}
		ah.pendingExternalBid = entry
		syncCartBuyerMirror()
		if C_Timer and type(C_Timer.After) == "function" then
			C_Timer.After(DIRECT_BUY_TIMEOUT, function()
				local curAh = orderFlow.stages.ah
				if curAh == ah and curAh.pendingExternalBid == entry and curAh.externalBidSerial == extSerial then
					curAh.pendingExternalBid = nil
					syncCartBuyerMirror()
				end
			end)
		end
	end

	function CartBuyer.OnWindowHide()
		OrderFlow.OnWindowHide()
	end

	local function clearItemLiveAH(cur)
		if not cur then return end
		cur.liveKind = nil
		cur.liveUnit = nil
		cur.liveUnitExact = nil
		cur.liveAvailQty = nil
		cur.liveTotal = nil
		cur.liveAuctionID = nil
		cur.liveBuyout = nil
		cur.liveAuctionQty = nil
		cur.overbuyStackWarning = nil
		cur.overBuyCap = nil
		cur.buyCapMarginCopper = nil
		cur.priceAlert = nil
		cur.vendorCheaperAlert = nil
		cur.vendorOverpayCopper = nil
		cur.priceDiffCopper = nil
		cur.priceDiffTotalCopper = nil
		cur.priceDeltaPct = nil
	end

	recordPurchasedToCollectMail = function(item, qtyBought)
		local col = orderFlow.stages and orderFlow.stages.collect
		local qty = math.max(0, math.floor((tonumber(qtyBought) or 0) + 0.5))
		if not (col and type(col.items) == "table" and item and qty > 0) then return false end
		local itemID = item.itemID
		local itemName = item.name or (itemID and itemSearchName(itemID)) or nil
		if itemID and itemID > 0 and col.baselineBagQty and col.baselineBagQty[itemID] == nil then
			col.baselineBagQty[itemID] = getLiveBagCount(itemID)
		end
		local mailEntry = nil
		local maxOrder = 0
		for _, it in ipairs(col.items) do
			if (it._order or 0) > maxOrder then maxOrder = it._order end
			if it.source == "mail" and it.mailFromAlt ~= true
				and ((itemID and it.itemID == itemID) or (itemName and it.name == itemName)) then
				mailEntry = it
			end
		end
		local provDenom = math.max(1, tonumber(item.needed) or qty)
		local scaledProv = cloneProvenanceList(item.provenance, qty, provDenom)
		if mailEntry then
			mailEntry.purchasedFromAH = true
			mailEntry._ahAddedQty = (tonumber(mailEntry._ahAddedQty) or 0) + qty
			mailEntry.needed = (mailEntry.needed or 0) + qty
			mailEntry.remaining = (mailEntry.remaining or 0) + qty
			if #scaledProv > 0 then
				mailEntry.provenance = mailEntry.provenance or {}
				for _, p in ipairs(scaledProv) do
					mergeProvenanceEntry(
						mailEntry.provenance,
						p.qty,
						p.subCraftName,
						p.targetName or orderFlow.title or "Shopping List",
						p.sourceKind or "shopping",
						p.sourceLabel or "Shopping",
						p.subCraftItemID,
						p.targetItemID,
						p.subCraftProf
					)
				end
			end
			if mailEntry.status == "done" or mailEntry.status == "skipped" then
				mailEntry.status = ((mailEntry.availableHere or 0) > 0) and "ready" or "pending"
			end
		else
			local idStr = tostring(itemID or itemName or "item")
			mailEntry = {
				_order = maxOrder + 1,
				key = idStr .. ":mail",
				itemID = itemID,
				name = itemName or ("Item #" .. idStr),
				source = "mail",
				purchasedFromAH = true,
				_createdByAH = true,
				_ahAddedQty = qty,
				needed = qty,
				collected = 0,
				remaining = qty,
				altOwners = {},
				altLabel = nil,
				availableHere = 0,
				status = "pending",
				provenance = scaledProv,
			}
			col.items[#col.items + 1] = mailEntry
		end
		sortCollectItems()
		local cur = col.items[col.activeIndex]
		if not cur or cur.status == "done" or cur.status == "skipped" or cur.source == "alt" or (cur.remaining or 0) <= 0 then
			selectNextPendingCollectInternal(1, "mail")
		end
		return true
	end

	local function completePurchasedItem(ah, matchedIdx, qtyBought, spentCopperAdd)
		local item = ah.items[matchedIdx]
		if not item then return false end
		local paidUnit = (item.liveUnit and item.liveUnit > 0) and item.liveUnit or (item.targetUnit or item.unitPrice or 0)
		local addCopper = (spentCopperAdd and spentCopperAdd > 0) and spentCopperAdd or (paidUnit * qtyBought)
		local remBefore = math.max(0, (item.needed or 0) - (item.bought or 0))
		local collectQty = (remBefore > 0) and math.min(qtyBought, remBefore) or 0
		ah.spentCopper = (tonumber(ah.spentCopper) or 0) + addCopper
		item.bought = (item.bought or 0) + qtyBought
		item.remaining = math.max(0, (item.needed or 0) - item.bought)
		item.totalPrice = (item.unitPrice or 0) * item.remaining
		clearItemLiveAH(item)
		if collectQty > 0 then
			recordPurchasedToCollectMail(item, collectQty)
		end
		recordAHInTransit(item, qtyBought)
		if item.remaining <= 0 then
			item.status = "done"
			local nextIdx = selectNextPendingAH(matchedIdx + 1)
			if nextIdx then
				orderFlow.notice = string.format("Bought %dx %s! Loading next item...", qtyBought, tostring(item.name))
				orderFlow.noticeKind = "positive"
				notifyOrderFlow()
				if atAH() then
					if C_Timer and C_Timer.After then
						C_Timer.After(0.25, function()
							if orderFlow.active and atAH() and ah.activeIndex == nextIdx then
								CartBuyer.OpenInAH(nextIdx)
							end
						end)
					else
						CartBuyer.OpenInAH(nextIdx)
					end
				end
			else
				orderFlow.notice = string.format("Bought %dx %s - All shopping cart items complete!", qtyBought, tostring(item.name))
				orderFlow.noticeKind = "positive"
				notifyOrderFlow()
			end
		else
			orderFlow.notice = string.format("Bought %dx %s (%d still needed).", qtyBought, tostring(item.name), item.remaining)
			orderFlow.noticeKind = "info"
			notifyOrderFlow()
			if atAH() then
				if C_Timer and C_Timer.After then
					C_Timer.After(0.25, function()
						if orderFlow.active and atAH() and ah.activeIndex == matchedIdx then
							CartBuyer.OpenInAH(matchedIdx)
						end
					end)
				else
					CartBuyer.OpenInAH(matchedIdx)
				end
			end
		end
		return true
	end

	handleCartBuyerEvent = function(event, arg1, arg2)
		local ah = orderFlow.stages.ah
		if event == "AUCTION_HOUSE_CLOSED" then
			OrderFlow.OnAuctionHouseClosed()
			return false
		elseif event == "COMMODITY_PRICE_UPDATED" then
			local chOwner = ns.AHChannel and ns.AHChannel.GetOwner and ns.AHChannel.GetOwner()
			if chOwner == "sniper" or chOwner == "ah_buy" then return false end
			local d = ah.directBuy
			if not (d and d.kind == "commodity" and (d.state == "quoting" or d.state == "awaiting_confirm")) then
				return false
			end
			local unit = safeNumber(arg1)
			local total = safeNumber(arg2)
			if not unit or unit <= 0 or not total or total <= 0 then
				CartBuyer.CancelDirectBuy("Invalid commodity quote received - retry.", true)
				return true
			end
			unit = math.floor(unit)
			total = math.floor(total)
			local money = getPlayerCopper()
			if money ~= nil and total > money then
				CartBuyer.CancelDirectBuy("Quote exceeds available gold - cancelled.", true)
				return true
			end
			if d.maxBuyUnit and unit > d.maxBuyUnit then
				CartBuyer.CancelDirectBuy(string.format("Quote %s ea exceeds Max Buy cap %s - cancelled.",
					ns.FormatMoneyCompact(unit), ns.FormatMoneyCompact(d.maxBuyUnit)), true)
				return true
			end
			if d.itemID and type(ns.GetVendorVsAHChoice) == "function" then
				local ch = ns.GetVendorVsAHChoice(d.itemID, { liveAHUnit = unit })
				if ch and ch.isVendorItem and ch.vendorUnit and unit > ch.vendorUnit then
					local qItem = ah.items[d.index or ah.activeIndex]
					if qItem and OrderFlow.EvaluateVendorCheaperAlert then
						OrderFlow.EvaluateVendorCheaperAlert(qItem, unit)
					end
					CartBuyer.CancelDirectBuy(string.format("VENDOR CHEAPER! Quote %s ea > Vendor %s ea (%s) - cancelled. Buy at NPC!",
						ns.FormatMoneyCompact(unit), ns.FormatMoneyCompact(ch.vendorUnit), tostring(ch.discountLabel or "Base")), true)
					orderFlow.noticeKind = "danger"
					notifyOrderFlow()
					return true
				end
			end
			if d.maxTotal and total > d.maxTotal then
				CartBuyer.CancelDirectBuy(string.format("Quote %s jumped above limit %s - cancelled.",
					ns.FormatMoneyCompact(total), ns.FormatMoneyCompact(d.maxTotal)), true)
				return true
			end
			ah.directBuySerial = (ah.directBuySerial or 0) + 1
			local serial = ah.directBuySerial
			d.serial = serial
			d.verifiedUnit = unit
			d.verifiedTotal = total
			d.state = "awaiting_confirm"

			local window = DIRECT_QUOTE_TIMEOUT
			if C_AuctionHouse and type(C_AuctionHouse.GetQuoteDurationRemaining) == "function" then
				local okQ, rem = pcall(C_AuctionHouse.GetQuoteDurationRemaining)
				local remNum = okQ and safeNumber(rem) or nil
				if remNum and remNum > 0 then
					window = math.max(5, math.min(120, remNum))
				end
			end

			orderFlow.notice = string.format("Quote locked: %dx %s for %s. Click Confirm to buy.",
				d.qty, tostring(d.name), ns.FormatMoneyCompact(total))
			orderFlow.noticeKind = "positive"
			notifyOrderFlow()
			armDirectBuyWatchdog(serial, "awaiting_confirm", window, "Commodity quote expired before Confirm.", true)
			return true
		elseif event == "COMMODITY_PRICE_UNAVAILABLE" then
			local chOwner = ns.AHChannel and ns.AHChannel.GetOwner and ns.AHChannel.GetOwner()
			if chOwner == "sniper" or chOwner == "ah_buy" then return false end
			if ah.directBuy and ah.directBuy.kind == "commodity" then
				CartBuyer.CancelDirectBuy("Commodity price unavailable - retry.", true)
				return true
			end
			return false
		elseif event == "COMMODITY_PURCHASE_SUCCEEDED" then
			local chOwner = ns.AHChannel and ns.AHChannel.GetOwner and ns.AHChannel.GetOwner()
			if chOwner == "sniper" or chOwner == "ah_buy" then
				return false
			end
			local d = ah.directBuy
			local ext = ah.pendingExternal
			ah.pendingExternal = nil
			if d and d.kind == "commodity" and d.state == "confirming" then
				if not ext then
					ext = { index = d.index, itemID = d.itemID, quantity = d.qty, verifiedTotal = d.verifiedTotal, fromDirectBuy = true }
				else
					if ext.index == nil then ext.index = d.index end
					if not ext.verifiedTotal and d.verifiedTotal then
						ext.verifiedTotal = d.verifiedTotal
					end
				end
				ah.directBuy = nil
				ah.directBuySerial = (ah.directBuySerial or 0) + 1
				if ns.AHChannel and ns.AHChannel.Release then
					ns.AHChannel.Release("cart_buyer")
				end
			end
			if not (orderFlow.active and ext and ext.itemID and ext.quantity) then return false end
			local matchedIdx = nil
			local extIt = ext.index and ah.items[ext.index] or nil
			if extIt and extIt.itemID == ext.itemID and extIt.remaining > 0 and extIt.status ~= "done" and extIt.status ~= "skipped" then
				matchedIdx = ext.index
			else
				local cur = ah.items[ah.activeIndex]
				if cur and cur.itemID == ext.itemID and cur.remaining > 0 and cur.status ~= "done" and cur.status ~= "skipped" then
					matchedIdx = ah.activeIndex
				else
					for i, it in ipairs(ah.items) do
						if it.itemID == ext.itemID and it.remaining > 0 and it.status ~= "done" and it.status ~= "skipped" then
							matchedIdx = i
							break
						end
					end
				end
			end
			if not matchedIdx then return false end
			completePurchasedItem(ah, matchedIdx, ext.quantity, ext.verifiedTotal)
			return false
		elseif event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then
			local chOwner = ns.AHChannel and ns.AHChannel.GetOwner and ns.AHChannel.GetOwner()
			if chOwner == "sniper" or chOwner == "ah_buy" then
				return false
			end
			local aid = safeNumber(arg1)
			local d = ah.directBuy
			local extBid = ah.pendingExternalBid
			local target = nil
			if d and d.kind == "item" and d.state == "buying" then
				if arg1 == nil or (aid and aid == d.auctionID) then
					target = d
					ah.directBuy = nil
					ah.directBuySerial = (ah.directBuySerial or 0) + 1
					if ns.AHChannel and ns.AHChannel.Release then
						ns.AHChannel.Release("cart_buyer")
					end
				end
			elseif extBid then
				if arg1 == nil or (aid and aid == extBid.auctionID) then
					target = extBid
					ah.pendingExternalBid = nil
				end
			end
			if not target then return false end
			local matchedIdx = nil
			local tgtIt = target.index and ah.items[target.index] or nil
			if tgtIt and tgtIt.remaining > 0 and tgtIt.status ~= "done" and tgtIt.status ~= "skipped" then
				matchedIdx = target.index
			elseif target.itemID then
				local cur = ah.items[ah.activeIndex]
				if cur and cur.itemID == target.itemID and cur.remaining > 0 and cur.status ~= "done" and cur.status ~= "skipped" then
					matchedIdx = ah.activeIndex
				else
					for i, it in ipairs(ah.items) do
						if it.itemID == target.itemID and it.remaining > 0 and it.status ~= "done" and it.status ~= "skipped" then
							matchedIdx = i
							break
						end
					end
				end
			end
			if not matchedIdx then return false end
			app.bagsDirty = true
			app.bagCountsDirty = true
			if ns.AHSellTab and type(ns.AHSellTab.MarkBagsDirty) == "function" then
				ns.AHSellTab.MarkBagsDirty()
			end
			if app.invalidateRecipeStats then app.invalidateRecipeStats("ownership") end
			completePurchasedItem(ah, matchedIdx, math.max(1, math.floor(target.qty or 1)), target.buyoutAmount)
			return true
		elseif event == "COMMODITY_SEARCH_RESULTS_RECEIVED" or event == "COMMODITY_SEARCH_RESULTS_UPDATED" or event == "COMMODITY_SEARCH_RESULTS_ADDED" then
			if handleSellSearchResults(true, arg1) then
				return true
			end
			local chOwner = ns.AHChannel and ns.AHChannel.GetOwner and ns.AHChannel.GetOwner()
			if chOwner == "orderflow_sell" or chOwner == "ah_seller" or chOwner == "ah_sell" or chOwner == "ah_undercut" or chOwner == "ah_buy" or chOwner == "sniper"
				or (bagScan.job and bagScan.job.sniperKind == "check") then
				return false
			end
			if orderFlow.active and C_AuctionHouse and C_AuctionHouse.GetNumCommoditySearchResults and C_AuctionHouse.GetCommoditySearchResultInfo then
				local id = safeNumber(arg1)
				local cur = ah.items[ah.activeIndex]
				if cur and cur.itemID and (id == cur.itemID or id == nil) and cur.remaining > 0 and cur.status ~= "done" and cur.status ~= "skipped" then
					local count = safeNumber(C_AuctionHouse.GetNumCommoditySearchResults(cur.itemID)) or 0
					local qtyLeft, total, filled = cur.remaining, 0, 0
					local mktFirstUnit, mktTotalQty = nil, 0
					for i = 1, count do
						local info = C_AuctionHouse.GetCommoditySearchResultInfo(cur.itemID, i)
						if tableValue(info) then
							local u = safeNumber(info.unitPrice)
							local q = safeNumber(info.quantity)
							if u and u > 0 and q and q > 0 then
								mktTotalQty = mktTotalQty + math.floor(q)
								if not isExclusivelyOwnRow(info, true) then
									mktFirstUnit = mktFirstUnit and math.min(mktFirstUnit, u) or u
								end
							end
							if qtyLeft > 0 then
								local ownQ = math.max(0, math.floor(safeNumber(info.numOwnerItems) or 0))
								local buyableQ = (q and q > 0) and math.max(0, math.floor(q) - ownQ) or 0
								if u and u > 0 and buyableQ > 0 then
									local take = math.min(qtyLeft, buyableQ)
									total = total + take * u
									filled = filled + take
									qtyLeft = qtyLeft - take
								end
							end
						end
					end
					if type(C_AuctionHouse.GetCommoditySearchResultsQuantity) == "function" then
						local okTQ, tq = pcall(C_AuctionHouse.GetCommoditySearchResultsQuantity, cur.itemID)
						if okTQ and safeNumber(tq) and tq > 0 then
							mktTotalQty = math.max(mktTotalQty, math.floor(tq))
						end
					end
					if mktFirstUnit and mktFirstUnit > 0 and mktTotalQty > 0 then
						MarketScan.RecordLiveItemPrice(cur.itemID, mktFirstUnit, mktTotalQty, { itemWide = false })
					end
					if filled > 0 then
						local liveUnit = math.ceil(total / filled)
						cur.liveKind = "commodity"
						cur.liveAvailQty = filled
						cur.liveUnit = liveUnit
						cur.liveTotal = total
						cur.liveAuctionID = nil
						cur.liveBuyout = nil
						cur.liveAuctionQty = nil
						cur.overbuyStackWarning = nil
						if cur.maxBuyUnit and cur.maxBuyUnit > 0 then
							cur.buyCapMarginCopper = cur.maxBuyUnit - liveUnit
							cur.overBuyCap = (liveUnit > cur.maxBuyUnit)
						else
							cur.buyCapMarginCopper = nil
							cur.overBuyCap = nil
						end
						if cur.targetUnit and cur.targetUnit > 0 then
							local diff = liveUnit - cur.targetUnit
							local pct = math.floor((diff / cur.targetUnit) * 100 + 0.5)
							cur.priceDeltaPct = pct
							cur.priceDiffCopper = diff
							cur.priceDiffTotalCopper = diff * (cur.remaining or 0)
							if pct >= 20 then
								cur.priceAlert = "high"
								orderFlow.notice = string.format("PRICE JUMP! Cart expected %s ea, live AH is %s ea (+%d%%).",
									ns.FormatMoneyCompact(cur.targetUnit), ns.FormatMoneyCompact(liveUnit), pct)
								orderFlow.noticeKind = "danger"
							elseif pct > 0 then
								cur.priceAlert = "up"
								orderFlow.notice = string.format("Live AH is +%d%% above cart price (%s -> %s ea).",
									pct, ns.FormatMoneyCompact(cur.targetUnit), ns.FormatMoneyCompact(liveUnit))
								orderFlow.noticeKind = "warning"
							else
								cur.priceAlert = "ok"
								orderFlow.notice = string.format("Live AH matches cart price (%s ea for %dx).",
									ns.FormatMoneyCompact(liveUnit), filled)
								orderFlow.noticeKind = "positive"
							end
						end
						if OrderFlow.EvaluateVendorCheaperAlert and OrderFlow.EvaluateVendorCheaperAlert(cur, liveUnit) then
							orderFlow.notice = string.format("VENDOR CHEAPER! Live AH %s ea vs Vendor %s ea (%s) - save %s/ea at NPC!",
								ns.FormatMoneyCompact(liveUnit),
								ns.FormatMoneyCompact(cur.vendorUnitPrice),
								tostring(cur.vendorDiscountLabel or "Base"),
								ns.FormatMoneyCompact(cur.vendorOverpayCopper))
							orderFlow.noticeKind = "danger"
						end
						notifyOrderFlow()
					else
						clearItemLiveAH(cur)
						orderFlow.notice = "No buyable AH listings for " .. tostring(cur.name) .. "."
						orderFlow.noticeKind = "warning"
						notifyOrderFlow()
					end
					if not bagScan.job then return true end
				end
			end
			return false
		elseif event == "ITEM_SEARCH_RESULTS_UPDATED" or event == "ITEM_SEARCH_RESULTS_ADDED" then
			if handleSellSearchResults(false, arg1) then
				return true
			end
			local chOwner = ns.AHChannel and ns.AHChannel.GetOwner and ns.AHChannel.GetOwner()
			if chOwner == "orderflow_sell" or chOwner == "ah_seller" or chOwner == "ah_sell" or chOwner == "ah_undercut" or chOwner == "ah_buy" or chOwner == "sniper"
				or (bagScan.job and bagScan.job.sniperKind == "check") then
				return false
			end
			if orderFlow.active and C_AuctionHouse and C_AuctionHouse.GetNumItemSearchResults and C_AuctionHouse.GetItemSearchResultInfo then
				local key = tableValue(arg1)
				local cur = ah.items[ah.activeIndex]
				if cur and key and safeNumber(key.itemID) == cur.itemID and cur.remaining > 0 and cur.status ~= "done" and cur.status ~= "skipped" then
					local count = safeNumber(C_AuctionHouse.GetNumItemSearchResults(key)) or 0
					local bestUnit, bestBuyout, bestQty, bestAvailQty, bestAuctionID = nil, nil, nil, nil, nil
					local mktMinUnit, mktTotalQty = nil, 0
					for i = 1, count do
						local info = C_AuctionHouse.GetItemSearchResultInfo(key, i)
						if tableValue(info) then
							local buyoutAll = safeNumber(info.buyoutAmount)
							local lotQty, qtyAll = CartBuyer._ResolveItemAuctionLotQty(cur.itemID, info)
							if buyoutAll and buyoutAll > 0 then
								mktTotalQty = mktTotalQty + qtyAll
								if not isExclusivelyOwnRow(info, false) then
									local uAll = buyoutAll / lotQty
									mktMinUnit = mktMinUnit and math.min(mktMinUnit, uAll) or uAll
								end
							end
							local isOwnAuction = (not readable(info.containsOwnerItem))
								or (not readable(info.containsAccountItem))
								or (not readable(info.numOwnerItems))
								or (info.containsOwnerItem == true)
								or (info.containsAccountItem == true)
								or ((safeNumber(info.numOwnerItems) or 0) > 0)
							if not isOwnAuction then
								local buyout = buyoutAll
								if buyout and buyout > 0 then
									local qty = lotQty
									local unitBuyout = buyout / qty
									if not bestUnit or unitBuyout < bestUnit or (unitBuyout == bestUnit and buyout < bestBuyout) then
										bestUnit = unitBuyout
										bestBuyout = math.floor(buyout)
										bestQty = qty
										bestAvailQty = qtyAll
										bestAuctionID = safeNumber(info.auctionID)
									end
								end
							end
						end
					end
					if mktMinUnit and mktMinUnit > 0 and mktTotalQty > 0 and isBaseItemKey(key) then
						MarketScan.RecordLiveItemPrice(cur.itemID, mktMinUnit, mktTotalQty, { itemWide = false })
					end
					if bestUnit and bestBuyout and bestBuyout > 0 then
						local liveUnit = math.ceil(bestUnit)
						cur.liveKind = "item"
						cur.liveAuctionID = bestAuctionID
						cur.liveBuyout = bestBuyout
						cur.liveAuctionQty = bestQty
						cur.liveAvailQty = bestAvailQty or bestQty
						cur.liveUnit = liveUnit
						cur.liveUnitExact = bestUnit
						cur.liveTotal = bestBuyout
						cur.overbuyStackWarning = (bestQty > (cur.remaining or 1))
						if cur.maxBuyUnit and cur.maxBuyUnit > 0 then
							cur.buyCapMarginCopper = cur.maxBuyUnit - liveUnit
							cur.overBuyCap = (bestUnit > cur.maxBuyUnit)
						else
							cur.buyCapMarginCopper = nil
							cur.overBuyCap = nil
						end
						if cur.targetUnit and cur.targetUnit > 0 then
							local diff = liveUnit - cur.targetUnit
							local pct = math.floor((diff / cur.targetUnit) * 100 + 0.5)
							cur.priceDeltaPct = pct
							cur.priceDiffCopper = diff
							cur.priceDiffTotalCopper = diff * (cur.remaining or 0)
							if pct >= 20 then
								cur.priceAlert = "high"
								orderFlow.notice = string.format("PRICE JUMP! Cart expected %s ea, live AH is %s ea (+%d%%).",
									ns.FormatMoneyCompact(cur.targetUnit), ns.FormatMoneyCompact(liveUnit), pct)
								orderFlow.noticeKind = "danger"
							elseif pct > 0 then
								cur.priceAlert = "up"
								orderFlow.notice = string.format("Live AH is +%d%% above cart price (%s -> %s ea).",
									pct, ns.FormatMoneyCompact(cur.targetUnit), ns.FormatMoneyCompact(liveUnit))
								orderFlow.noticeKind = "warning"
							else
								cur.priceAlert = "ok"
								orderFlow.notice = string.format("Live AH matches cart price (%s ea).", ns.FormatMoneyCompact(liveUnit))
								orderFlow.noticeKind = "positive"
							end
						end
						if OrderFlow.EvaluateVendorCheaperAlert and OrderFlow.EvaluateVendorCheaperAlert(cur, liveUnit) then
							orderFlow.notice = string.format("VENDOR CHEAPER! Live AH %s ea vs Vendor %s ea (%s) - save %s/ea at NPC!",
								ns.FormatMoneyCompact(liveUnit),
								ns.FormatMoneyCompact(cur.vendorUnitPrice),
								tostring(cur.vendorDiscountLabel or "Base"),
								ns.FormatMoneyCompact(cur.vendorOverpayCopper))
							orderFlow.noticeKind = "danger"
						elseif cur.overbuyStackWarning and orderFlow.noticeKind ~= "danger" then
							orderFlow.notice = string.format("Cheapest listing is a stack of %dx (need %dx) at %s total.",
								bestQty, cur.remaining or 1, ns.FormatMoneyCompact(bestBuyout))
							orderFlow.noticeKind = "warning"
						end
						notifyOrderFlow()
					else
						clearItemLiveAH(cur)
						orderFlow.notice = "No buyout AH listings for " .. tostring(cur.name) .. "."
						orderFlow.noticeKind = "warning"
						notifyOrderFlow()
					end
					if not bagScan.job then return true end
				end
			end
			return false
		elseif event == "AUCTION_HOUSE_AUCTION_CREATED" then
			handleSellAuctionCreated(arg1)
			return false
		elseif event == "AUCTION_MULTISELL_START" then
			local sl = orderFlow.stages.sell
			local p = sl and sl.pendingPost
			if p and (p.state == "posting" or p.state == "confirming") then
				local total = math.floor(safeNumber(arg1) or p.qty or 1)
				p.multisellActive = true
				p.multisellTotal = math.max(1, total)
				p.multisellCreated = 0
				sl.postSerial = (sl.postSerial or 0) + 1
				local serial = sl.postSerial
				p.serial = serial
				p.startedAt = nowSellMono()
				armSellPostWatchdog(serial, "Auction multisell timed out.")
				setSellNotice(string.format("Posting 0/%d %s...", p.multisellTotal, tostring(p.name or "item")), "info")
				notifyOrderFlow(true)
			end
			return false
		elseif event == "AUCTION_MULTISELL_UPDATE" then
			local sl = orderFlow.stages.sell
			local p = sl and sl.pendingPost
			if p and (p.state == "posting" or p.state == "confirming") then
				p.multisellActive = true
				local created = math.floor(safeNumber(arg1) or 0)
				local total = math.floor(safeNumber(arg2) or p.multisellTotal or 0)
				if created > (p.multisellCreated or 0) then
					p.multisellCreated = created
				end
				if total > 0 then p.multisellTotal = total end
				if total > 0 and created >= total then
					p.multisellActive = false
					completePendingSellPost(nil)
				elseif total > 0 then
					sl.postSerial = (sl.postSerial or 0) + 1
					local serial = sl.postSerial
					p.serial = serial
					p.startedAt = nowSellMono()
					armSellPostWatchdog(serial, "Auction multisell timed out.")
					setSellNotice(string.format("Posting %d/%d %s...", created, total, tostring(p.name or "item")), "info")
					notifyOrderFlow(true)
				end
			end
			return false
		elseif event == "AUCTION_MULTISELL_FAILURE" then
			clearSellSlotCache()
			local sl = orderFlow.stages.sell
			local p = sl and sl.pendingPost
			if p and (p.state == "posting" or p.state == "confirming") then
				local partial = math.floor(safeNumber(p.multisellCreated) or 0)
				local it = sl.items[p.itemIndex]
				local applied = 0
				if partial > 0 and it then
					applied = math.min(math.max(0, it.remaining or partial), math.max(0, p.qty or partial), partial)
					if applied > 0 then
						it.soldQty = math.min(it.totalQty or ((it.soldQty or 0) + applied), (it.soldQty or 0) + applied)
						it.remaining = math.max(0, (it.totalQty or 0) - it.soldQty)
						it.inBags = it.itemID and getSellableBagCount(it.itemID, it.channel == "vendor", it.itemLink, false, it.isCommodity == true) or 0
						sl.totalListedCopper = (sl.totalListedCopper or 0) + (applied * (p.unitPrice or 0))
						if it.remaining <= 0 then
							it.status = "done"
							it.postQty = 0
						else
							local newLimit = OrderFlow.GetSellPostLimit(it)
							it.postQty = (newLimit > 0) and math.min(math.max(1, it.postQty or 1), it.remaining, newLimit) or 0
						end
					end
				end
				sl.pendingPost = nil
				if sl.pendingSearch == nil and ns.AHChannel and ns.AHChannel.Release then
					ns.AHChannel.Release("orderflow_sell")
				end
				if applied > 0 then
					setSellNotice(string.format("Multisell stopped after %d/%d %s posted.",
						applied, math.floor(p.qty or applied), tostring(p.name or "item")), "warning")
				else
					setSellNotice("Multisell auction failed.", "danger")
				end
				notifyOrderFlow()
			end
			return false
		elseif event == "ITEM_KEY_ITEM_INFO_RECEIVED" then
			local sl = orderFlow.stages.sell
			local pk = sl and sl.pendingKeyPrime
			local id = safeNumber(arg1)
			if pk and (not id or pk.itemID == id) and sl.pendingSearch and sl.pendingSearch.serial == pk.serial then
				sl.pendingKeyPrime = nil
				local okDisp = dispatchSellSearchQuery(_G.C_AuctionHouse, pk.itemKey, pk.isCommodity, pk.isEquipment)
				if not okDisp then
					sl.pendingSearch = nil
					if sl.pendingPost == nil and ns.AHChannel and ns.AHChannel.Release then
						ns.AHChannel.Release("orderflow_sell")
					end
					notifyOrderFlow()
				end
			end
			return false
		elseif event == "UI_ERROR_MESSAGE" then
			local msg = (readable(arg2) and type(arg2) == "string" and arg2)
				or (readable(arg1) and type(arg1) == "string" and arg1)
				or ""
			if ah and ah.directBuy and (ah.directBuy.state == "quoting" or ah.directBuy.state == "confirming" or ah.directBuy.state == "buying") then
				if isSellAHUIError(msg) then
					CartBuyer.CancelDirectBuy(msg, ah.directBuy.kind == "commodity")
				end
			end
			local sl = orderFlow.stages.sell
			if sl and sl.pendingPost and (sl.pendingPost.state == "posting" or sl.pendingPost.state == "confirming") then
				if isSellAHUIError(msg) then
					local p = sl.pendingPost
					if p.multisellActive and C_AuctionHouse and type(C_AuctionHouse.CancelSell) == "function" then
						pcall(C_AuctionHouse.CancelSell)
					end
					local partial = math.floor(safeNumber(p.multisellCreated) or 0)
					local it = p.itemIndex and sl.items[p.itemIndex] or nil
					if partial > 0 and it then
						local applied = math.min(math.max(0, it.remaining or partial), math.max(0, p.qty or partial), partial)
						if applied > 0 then
							it.soldQty = math.min(it.totalQty or ((it.soldQty or 0) + applied), (it.soldQty or 0) + applied)
							it.remaining = math.max(0, (it.totalQty or 0) - it.soldQty)
							it.inBags = it.itemID and getSellableBagCount(it.itemID, it.channel == "vendor", it.itemLink, false, it.isCommodity == true) or 0
							sl.totalListedCopper = (sl.totalListedCopper or 0) + (applied * (p.unitPrice or 0))
							if it.remaining <= 0 then it.status = "done"; it.postQty = 0 end
						end
					end
					clearSellSlotCache()
					sl.pendingPost = nil
					if sl.pendingSearch == nil and ns.AHChannel and ns.AHChannel.Release then
						ns.AHChannel.Release("orderflow_sell")
					end
					setSellNotice(msg, "danger")
					notifyOrderFlow()
				end
			end
			return false
		elseif event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" or event == "AUCTION_HOUSE_BROWSE_FAILURE" then
			local chOwner = ns.AHChannel and ns.AHChannel.GetOwner and ns.AHChannel.GetOwner()
			if event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED"
				and (chOwner == nil or chOwner == "cart_buyer")
				and ah and ah.directBuy
				and (ah.directBuy.state == "quoting" or ah.directBuy.state == "confirming" or ah.directBuy.state == "buying") then
				CartBuyer.CancelDirectBuy("AH throttled - please click again.", ah.directBuy.kind == "commodity")
			end
			local sl = orderFlow.stages.sell
			local changed = false
			if chOwner == nil or chOwner == "orderflow_sell" then
				if sl and sl.pendingPost and (sl.pendingPost.state == "posting" or sl.pendingPost.state == "confirming") then
					local p = sl.pendingPost
					if p.multisellActive and C_AuctionHouse and type(C_AuctionHouse.CancelSell) == "function" then
						pcall(C_AuctionHouse.CancelSell)
					end
					local partial = math.floor(safeNumber(p.multisellCreated) or 0)
					local it = p.itemIndex and sl.items[p.itemIndex] or nil
					if partial > 0 and it then
						local applied = math.min(math.max(0, it.remaining or partial), math.max(0, p.qty or partial), partial)
						if applied > 0 then
							it.soldQty = math.min(it.totalQty or ((it.soldQty or 0) + applied), (it.soldQty or 0) + applied)
							it.remaining = math.max(0, (it.totalQty or 0) - it.soldQty)
							it.inBags = it.itemID and getSellableBagCount(it.itemID, it.channel == "vendor", it.itemLink, false, it.isCommodity == true) or 0
							sl.totalListedCopper = (sl.totalListedCopper or 0) + (applied * (p.unitPrice or 0))
							if it.remaining <= 0 then it.status = "done"; it.postQty = 0 end
						end
					end
					clearSellSlotCache()
					sl.pendingPost = nil
					setSellNotice("AH throttled - please click again.", "warning")
					changed = true
				end
				if sl and sl.pendingSearch then
					sl.pendingSearch = nil
					sl.pendingKeyPrime = nil
					changed = true
				end
			end
			if changed then
				if sl and sl.pendingPost == nil and sl.pendingSearch == nil and ns.AHChannel and ns.AHChannel.Release then
					ns.AHChannel.Release("orderflow_sell")
				end
				notifyOrderFlow()
			elseif ns.AHSellTab and ns.AHSellTab.IsShown and ns.AHSellTab.IsShown() then
				notifyOrderFlow(true)
			end
			return false
		elseif event == "AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED" or event == "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT" then
			local sl = orderFlow.stages.sell
			if sl and not sl.throttleBlockedAt then
				sl.throttleBlockedAt = nowSellMono()
			end
			if ns.AHSellTab and ns.AHSellTab.IsShown and ns.AHSellTab.IsShown() then
				notifyOrderFlow(true)
			end
			return false
		elseif event == "AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED" or event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
			local sl = orderFlow.stages.sell
			if sl then
				if event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY"
					or not (C_AuctionHouse and type(C_AuctionHouse.IsThrottledMessageSystemReady) == "function")
					or C_AuctionHouse.IsThrottledMessageSystemReady() ~= false then
					sl.throttleBlockedAt = nil
					local prs = sl.pendingRetryScan
					if prs and atAH() and sl.pendingPost == nil and sl.pendingSearch == nil then
						sl.pendingRetryScan = nil
						local serialOk = (prs.retrySerial == nil or sl.scanRetrySerial == prs.retrySerial)
							and (prs.baseSearchSerial == nil or (sl.searchSerial or 0) == prs.baseSearchSerial)
						local targetOk = false
						if serialOk and prs.targetItemID then
							local isPostRefresh = (prs.reason == "post_refresh" or prs.reason == "post_complete_refresh")
							if isPostRefresh then
								local cur = (prs.itemIndex ~= nil) and sl.items and sl.items[prs.itemIndex] or nil
								targetOk = (cur ~= nil and cur.itemID == prs.targetItemID)
									or (sl.lastItemInfo ~= nil and sl.lastItemInfo.itemID == prs.targetItemID)
							elseif prs.itemIndex ~= nil then
								local cur = sl.items and sl.items[sl.activeIndex]
								targetOk = (sl.activeIndex == prs.itemIndex and cur ~= nil and cur.channel == "ah"
									and cur.itemID == prs.targetItemID and (cur.remaining or 0) > 0
									and cur.status ~= "done" and cur.status ~= "skipped")
							else
								targetOk = (not (sl.items and sl.items[sl.activeIndex]))
									and (sl.lastItemInfo ~= nil and sl.lastItemInfo.itemID == prs.targetItemID)
							end
						end
						if serialOk and targetOk then
							sl.scanRetrySerial = (sl.scanRetrySerial or 0) + 1
							dispatchSellScanInternal(prs.targetInfo, prs.itemIndex, prs.reason, prs.attempt)
						end
					end
				end
			end
			if ns.AHSellTab and ns.AHSellTab.IsShown and ns.AHSellTab.IsShown() then
				notifyOrderFlow(true)
			end
			return false
		elseif event == "COMMODITY_PURCHASE_FAILED" then
			local chOwner = ns.AHChannel and ns.AHChannel.GetOwner and ns.AHChannel.GetOwner()
			if chOwner == "sniper" or chOwner == "ah_buy" then
				return false
			end
			if ah.directBuy and ah.directBuy.kind == "commodity" then
				CartBuyer.CancelDirectBuy("AH purchase failed (listings moved). Retry.", false)
			elseif orderFlow.active and ah.pendingExternal then
				ah.pendingExternal = nil
				orderFlow.notice = "AH purchase failed (listings moved). Retry in the Auction House window."
				orderFlow.noticeKind = "warning"
				notifyOrderFlow()
			end
			return false
		end
		return false
	end
end
function MarketScan.HandleEvent(event, arg1, arg2)
	local cbHandled = handleCartBuyerEvent(event, arg1, arg2)
	if event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
		local updated = event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"
		if updated then arg1 = nil end
		if marketScan.active then
			handleMarketBrowseResults(arg1)
		elseif bagScan.job then
			if updated and bagScan.job.browseToken then
				bagScan.job.answered, bagScan.job.browseRows, bagScan.job.morePending = true, nil, nil
			end
			if bagScan.job.isQuickRefreshBatch then
				bagScan.scanQuickRefreshBatch(updated, arg1)
			else
				scanBrowsed(arg1)
			end
		else
			openWanted(updated, arg1)
		end
	elseif event == "AUCTION_HOUSE_BROWSE_FAILURE" or event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then
		local chOwner = ns.AHChannel and ns.AHChannel.GetOwner and ns.AHChannel.GetOwner()
		local ownScanChannel = (chOwner == nil or chOwner == "market_scan" or chOwner == "sniper")
		if event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then
			if ownScanChannel then
				bagScan.sniperGap = math.min(bagScan.SNIPER_MAX_GAP, math.max((bagScan.sniperGap or bagScan.SNIPER_QUERY_GAP) + 0.10, 0.20))
			end
			if ownScanChannel and bagScan.job and bagScan.job.isQuickRefresh then
				local qJob = bagScan.job
				qJob.throttled = true
				if qJob.stage ~= nil then
					qJob.throttleRetries = (qJob.throttleRetries or 0) + 1
					if bagScan.timer then bagScan.timer:Cancel(); bagScan.timer = nil end
					if qJob.throttleRetries > 2 then
						finishBagJob(nil, nil, true)
					elseif qJob.isQuickRefreshBatch and qJob.morePending ~= nil and qJob.browseToken ~= nil then
						local cah = tableValue(C_AuctionHouse)
						local reqMoreFn = cah and readable(cah.RequestMoreBrowseResults)
							and type(cah.RequestMoreBrowseResults) == "function" and cah.RequestMoreBrowseResults or nil
						local token, pendingCount = qJob.browseToken, qJob.morePending
						if reqMoreFn then
							qJob.moreAttempt = (qJob.moreAttempt or 0) + 1
							local moreAttempt = qJob.moreAttempt
							bagScan.whenBagScanReady(function()
								if bagScan.job == qJob and qJob.browseToken == token and qJob.morePending == pendingCount and qJob.moreAttempt == moreAttempt then
									armBagTimeout(qJob)
									local okM = pcall(reqMoreFn)
									if not okM then
										finishBagJob(nil, nil, false, false, nil, nil, {
											results = qJob.browseRows or {},
											incomplete = true,
											truncated = not qJob.batchIncomplete,
										})
									end
								end
							end, qJob, moreAttempt)
						else
							sendBagJob(qJob)
						end
					else
						sendBagJob(qJob)
					end
				end
			elseif ownScanChannel and bagScan.job and bagScan.job.isSniper and bagScan.job.stage ~= nil then
				local sJob = bagScan.job
				sJob.throttled = true
				sJob.throttleRetries = (sJob.throttleRetries or 0) + 1
				if bagScan.timer then bagScan.timer:Cancel(); bagScan.timer = nil end
				if sJob.throttleRetries > 2 then
					finishBagJob(nil, nil, true)
				else
					sendBagJob(sJob)
				end
			end
		elseif ownScanChannel and bagScan.job and (bagScan.job.stage == "browse" or (bagScan.job.isQuickRefreshBatch and bagScan.job.browseToken)) then
			finishBagJob(nil, nil, true)
		end
		if ownScanChannel and marketScan.active and marketScan.querySent then
			app.cancelMarketScan(true)
			say(L.noAnswer)
		end
	elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
		marketScan.wedgeSince = nil
		bagScan.wedgeSince, bagScan.wedgeJob = nil, nil
		if bagScan.sniperGap and bagScan.sniperGap > bagScan.SNIPER_QUERY_GAP then
			bagScan.sniperGap = math.max(bagScan.SNIPER_QUERY_GAP, bagScan.sniperGap - 0.05)
		end
		if not marketScan.active and not bagScan.job and app.wanted and app.wanted.pendingBar then
			local b = app.wanted.pendingBar
			app.wanted.pendingBar = nil
			if AuctionHouseFrame and AuctionHouseFrame:IsShown() and AuctionHouseFrame.SearchBar == b then
				sendWantedWhenReady(app.wanted, b)
			end
		end
		if bagScan.onReady and bagScan.job and bagScan.job.sniperKind == "check" then
			local cfn = bagScan.onReady
			bagScan.onReady = nil
			cfn()
			return true
		end
		if marketScan.onReady then
			local mfn = marketScan.onReady
			marketScan.onReady = nil
			mfn()
			return true
		end
		local fn = bagScan.onReady
		bagScan.onReady = nil
		if fn then fn() end
	elseif event == "COMMODITY_SEARCH_RESULTS_RECEIVED" or event == "COMMODITY_SEARCH_RESULTS_UPDATED" or event == "COMMODITY_SEARCH_RESULTS_ADDED" then
		if not cbHandled then
			handleSearchResult(arg1, true, event == "COMMODITY_SEARCH_RESULTS_RECEIVED" or event == "COMMODITY_SEARCH_RESULTS_UPDATED")
		end
	elseif event == "ITEM_SEARCH_RESULTS_UPDATED" or event == "ITEM_SEARCH_RESULTS_ADDED" then
		if not cbHandled then
			handleSearchResult(arg1, false)
		end
	elseif event == "ITEM_KEY_ITEM_INFO_RECEIVED" then
		if bagScan.job then scanBrowsed() end
	elseif event == "GET_ITEM_INFO_RECEIVED" then
		if bagScan.job then scanBrowsed() end
		return false
	elseif event == "AUCTION_HOUSE_CLOSED" then
		if ns.AHChannel and ns.AHChannel.Reset then ns.AHChannel.Reset() end
		if MarketScan.FlushUndercutRefresh then MarketScan.FlushUndercutRefresh() end
		local canDeferClose = (C_Timer and type(C_Timer.After) == "function") and true or false
		if canDeferClose then
			marketScan._ahCloseRefreshCoalesce = true
			marketScan._ahCloseRefreshPending = false
		end
		if MarketScan.CancelQuickRefresh then MarketScan.CancelQuickRefresh() end
		invalidatePendingSearch()
		if canDeferClose and not marketScan._ahCloseRefreshScheduled then
			marketScan._ahCloseRefreshScheduled = true
			C_Timer.After(0, marketScan.flushAHCloseRefresh)
		end
		return false
	elseif cbHandled then
		return true
	else
		return false
	end
	return true
end

local function buildLiveMacroFallback(econOverride)
	local prices, econKey
	local isSentinel = (readable(econOverride) and type(econOverride) == "string"
		and (econOverride:lower() == "auto" or econOverride:lower() == "tsm_alt" or econOverride:lower() == "region"))
	local resolvedOverride = resolveQueryEconKey(econOverride)
	local db = tableValue(MerchantMasterDB)
	local pricesRoot = db and tableValue(db.ahPrices)
	if (not isSentinel) and readable(econOverride) and type(econOverride) == "string" and econOverride ~= "" and resolvedOverride then
		econKey = resolvedOverride
		prices = pricesRoot and tableValue(pricesRoot[econKey]) or nil
	elseif resolvedOverride and pricesRoot and tableValue(pricesRoot[resolvedOverride]) then
		econKey = resolvedOverride
		prices = tableValue(pricesRoot[resolvedOverride])
	else
		prices, econKey = activeEconomyPrices()
	end
	local snapSuppressed = (type(ns.IsLocalSnapshotSuppressed) == "function" and ns.IsLocalSnapshotSuppressed() == true)
	local parsedSnap = (not snapSuppressed and tableValue(ns.snapshotParsed) and econKey) and tableValue(ns.snapshotParsed[econKey]) or nil
	local econDaily = (db and tableValue(db.ahDaily) and econKey) and tableValue(db.ahDaily[econKey]) or nil
	local econLots = (db and tableValue(db.ahLots) and econKey) and tableValue(db.ahLots[econKey]) or nil
	local querySnap = (not snapSuppressed and type(ns.QueryLocalSnapshot) == "function") and ns.QueryLocalSnapshot or nil
	local segOrder = { "all", "equipment", "consumables", "bags", "herbs", "ores", "enchanting" }
	local buckets = {}
	for i = 1, #segOrder do
		buckets[segOrder[i]] = { ratioSum = 0, ratioCount = 0, lots = 0, items = 0, latestAt = 0 }
	end
	local getSeg = ns.Pricing and ns.Pricing.GetItemSegmentKey
	local fallbackNow = (time and safeNumber(time())) or 0
	local function resolveDailyPriorMean(id, refTs)
		if not econDaily then return nil end
		local bucketsD = MarketScan.ReadDaily(econDaily[id])
		if type(bucketsD) ~= "table" or #bucketsD == 0 then return nil end
		local curD = math.floor((((refTs and refTs > 0) and refTs or fallbackNow)) / 86400)
		local priorSum, priorCnt = 0, 0
		local anySum, anyCnt = 0, 0
		for j = 1, #bucketsD do
			local dbk = tableValue(bucketsD[j])
			local bp = dbk and (safeNumber(dbk.lastP) or safeNumber(dbk.minP))
			local bd = dbk and safeNumber(dbk.d)
			if bp and bp > 0 then
				anySum, anyCnt = anySum + bp, anyCnt + 1
				if bd and curD > 0 and bd < curD then
					priorSum, priorCnt = priorSum + bp, priorCnt + 1
				end
			end
		end
		if priorCnt > 0 then return priorSum / priorCnt end
		if anyCnt > 0 then return anySum / anyCnt end
		return nil
	end
	local function addItem(id, p, qty, ts, baseRef, numAuctions)
		if not p or p <= 0 or not qty or qty <= 0 then return end
		local seg = getSeg and getSeg(id) or "all"
		local bAll = buckets.all
		local bSeg = (seg ~= "all") and buckets[seg] or nil
		local ref = (baseRef and baseRef > 0) and baseRef or nil
		local snapNumAuc = nil
		if querySnap then
			local okS, snapVal, snapRec = pcall(querySnap, id, econKey)
			if okS then
				local sRec = tableValue(snapRec)
				if not ref then
					ref = (sRec and (safeNumber(sRec.historical) or safeNumber(sRec.marketValue))) or safeNumber(snapVal)
				end
				if sRec then
					snapNumAuc = safeNumber(sRec.numAuctions)
				end
			end
		end
		if not ref or ref <= 0 then
			ref = resolveDailyPriorMean(id, ts) or p
		end
		local ratio = (ref and ref > 0) and (p / ref) or 1.0
		if ratio < 0.25 then ratio = 0.25 elseif ratio > 4.0 then ratio = 4.0 end
		local lotCnt = safeNumber(numAuctions)
		if lotCnt and lotCnt > 0 then
			lotCnt = math.floor(lotCnt)
		else
			lotCnt = nil
			local lRec = econLots and tableValue(econLots[id])
			local lTbl = lRec and tableValue(lRec.lots)
			if lTbl and #lTbl > 0 then
				lotCnt = #lTbl
			elseif snapNumAuc and snapNumAuc > 0 then
				lotCnt = math.floor(snapNumAuc)
			else
				lotCnt = math.max(1, math.floor(qty))
			end
		end
		bAll.ratioSum = bAll.ratioSum + ratio
		bAll.ratioCount = bAll.ratioCount + 1
		bAll.lots = bAll.lots + lotCnt
		bAll.items = bAll.items + 1
		if ts and ts > bAll.latestAt then bAll.latestAt = ts end
		if bSeg then
			bSeg.ratioSum = bSeg.ratioSum + ratio
			bSeg.ratioCount = bSeg.ratioCount + 1
			bSeg.lots = bSeg.lots + lotCnt
			bSeg.items = bSeg.items + 1
			if ts and ts > bSeg.latestAt then bSeg.latestAt = ts end
		end
	end
	if tableValue(prices) then
		for id, rec in pairs(prices) do
			if safeNumber(id) and tableValue(rec) and not (readable(rec.absent) and rec.absent == true) then
				local p = safeNumber(rec.price) or safeNumber(rec.minBuyout) or safeNumber(rec.lastPrice) or safeNumber(rec.lastPositive)
				local q = safeNumber(rec.qty)
				if q == nil and p and p > 0 then q = 1 end
				local ts = safeNumber(rec.updatedAt) or safeNumber(rec.at) or 0
				local baseRef = safeNumber(rec.historical) or safeNumber(rec.marketValue)
				addItem(id, p, q, ts, baseRef, safeNumber(rec.numAuctions))
			end
		end
	end
	if buckets.all.items == 0 and not snapSuppressed and tableValue(parsedSnap) then
		local snapItems = tableValue(parsedSnap.items) or parsedSnap
		for id, rec in pairs(snapItems) do
			if safeNumber(id) and tableValue(rec) and not (readable(rec.absent) and rec.absent == true) then
				local p = safeNumber(rec.minBuyout) or safeNumber(rec.marketValue)
				local q = safeNumber(rec.qty) or 0
				local ts = safeNumber(rec.updatedAt) or 0
				local baseRef = safeNumber(rec.historical) or safeNumber(rec.marketValue)
				addItem(id, p, q, ts, baseRef, safeNumber(rec.numAuctions))
			end
		end
	end
	local nowTs = buckets.all.latestAt > 0 and buckets.all.latestAt or fallbackNow
	local hasAnyItems = (buckets.all.items > 0)
	local out = {
		v = 3,
		isFallback = true,
		updatedAt = nowTs,
		latestTs = nowTs,
		windowDays = 1,
		ts = hasAnyItems and { nowTs } or {},
		segs = segOrder,
		d = {},
	}
	for i = 1, #segOrder do
		local k = segOrder[i]
		local b = buckets[k]
		if b.items > 0 then
			local idx = (b.ratioCount > 0) and (100.0 * (b.ratioSum / b.ratioCount)) or 100.0
			local idx10 = math.floor(idx * 10 + 0.5)
			out.d[k] = {
				isEmpty = false,
				cur = {
					idx10 = idx10, pZH100 = 0, pZ7100 = 0, pReg = "Normal",
					lots = b.lots, sZH100 = 0, sZ7100 = 0, sReg = "Normal",
					vel = 0, vZH100 = 0, vReg = "Normal",
					act = 0, aZH100 = 0, aReg = "Normal",
					mood1000 = 0, mLbl = "Balanced", mov = 0,
					itemCount = b.items,
				},
				idx10 = { idx10 },
				bLo10 = { idx10 },
				bHi10 = { idx10 },
				lots = { b.lots },
				lLo = { b.lots },
				lHi = { b.lots },
				vel = { 0 },
				newQ = { 0 },
				sold = { 0 },
				canc = { 0 },
				exp = { 0 },
				act = { 0 },
				mood1000 = { 0 },
				mov = { 0 },
			}
		else
			out.d[k] = {
				isEmpty = true,
				cur = {
					idx10 = nil, pZH100 = 0, pZ7100 = 0, pReg = "Normal",
					lots = 0, sZH100 = 0, sZ7100 = 0, sReg = "Normal",
					vel = 0, vZH100 = 0, vReg = "Normal",
					act = 0, aZH100 = 0, aReg = "Normal",
					mood1000 = 0, mLbl = "Balanced", mov = 0,
					itemCount = 0,
				},
				idx10 = {},
				bLo10 = {},
				bHi10 = {},
				lots = {},
				lLo = {},
				lHi = {},
				vel = {},
				newQ = {},
				sold = {},
				canc = {},
				exp = {},
				act = {},
				mood1000 = {},
				mov = {},
			}
		end
	end
	return out
end

MarketScan.ScanBagCrates = scanBagCrates
MarketScan.HookBuyFrame = hookBuyFrame
MarketScan.ActiveEconomyPrices = activeEconomyPrices
MarketScan.BuildLiveMacroFallback = buildLiveMacroFallback
ns.BuildLiveMacroFallback = buildLiveMacroFallback
end

-- Safe one-shot login/idle stale-data pruning (max once per 24h, skips combat & active scans)
do
	if type(_G.CreateFrame) == "function" then
		local okF, pf = pcall(_G.CreateFrame, "Frame")
		if okF and pf and type(pf.SetScript) == "function" and type(pf.RegisterEvent) == "function" then
			local attempts = 0
			local idlePruneActive = false
			local function runIdlePrune()
				if idlePruneActive then return end
				local db = tableValue(MerchantMasterDB)
				if not db then return end
				local now = (time and safeNumber(time())) or 0
				local lastPruned = safeNumber(db._ahStalePrunedAt)
				if lastPruned and now > 0 and (now - lastPruned) < 86400 then
					return
				end
				local inCombat = (type(_G.InCombatLockdown) == "function") and _G.InCombatLockdown() == true
				local scanSt = (type(MarketScan.GetState) == "function") and MarketScan.GetState() or nil
				local scanning = type(scanSt) == "table" and scanSt.active == true
				local bagScanning = (type(MarketScan.HasActiveBagScan) == "function") and MarketScan.HasActiveBagScan() == true
				if inCombat or scanning or bagScanning then
					attempts = attempts + 1
					if attempts < 3 and _G.C_Timer and type(_G.C_Timer.After) == "function" then
						_G.C_Timer.After(15.0, runIdlePrune)
					end
					return
				end
				idlePruneActive = true
				MarketScan.PruneStaleData({
					chunked = true,
					chunkSize = 50,
					pauseIfBusy = true,
					onComplete = function()
						idlePruneActive = false
					end,
				})
			end
			MarketScan._RunIdlePrune = runIdlePrune
			pf:SetScript("OnEvent", function(self, event)
				if event == "PLAYER_LOGIN" then
					if self.UnregisterEvent then pcall(self.UnregisterEvent, self, "PLAYER_LOGIN") end
					if _G.C_Timer and type(_G.C_Timer.After) == "function" then
						_G.C_Timer.After(6.0, runIdlePrune)
					end
				end
			end)
			pcall(pf.RegisterEvent, pf, "PLAYER_LOGIN")
		end
	end
end
