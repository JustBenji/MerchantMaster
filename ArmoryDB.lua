-- MerchantMaster: Armory Minimum-Price Variant Store, 21-Day Variant History & Passive AH Ingest
-- Clean-room SavedVariables store tracking min buyout copper, scan sequence, day number,
-- and bounded 21-day per-variant daily ask/depth history (zero sellers).

local _, ns = ...

local ArmoryDB = {}
ns.ArmoryDB = ArmoryDB

local DEFAULT_PRUNE_DAYS = 14
local VARIANT_HIST_PRUNE_DAYS = 21
local VARIANT_HIST_MAX_KEYS = 50000
local VARIANT_HIST_SAMPLE_CAP = 32
local SINGLE_ITEM_DEPTH_CAP = 64
local SESSION_LADDER_MAX_RUNGS = 16
local SESSION_LADDER_LRU_CAP = 512
local SESSION_LADDER_TTL_SEC = 900
local REPLICATE_FRAME_BUDGET_MS = 4.0
local COMMIT_CHUNK_SIZE = 250
local BROWSE_COMMIT_BUDGET_MS = 6.0
local BROWSE_COMMIT_CHUNK_SIZE = 1000
local PRUNE_CHUNK_SIZE = 250
local PRUNE_DELAY_SEC = 2
local BLOB_PRICE_CHUNK = 500
local BLOB_HIST_CHUNK = 250

local EXCLUDED_EQUIPLOCS = {
	[""] = true,
	INVTYPE_BAG = true,
	INVTYPE_BODY = true,
	INVTYPE_TABARD = true,
	INVTYPE_AMMO = true,
	INVTYPE_QUIVER = true,
}

local activeDB = nil
local activeSessions = {}     -- [econKey] = { minByKey = {}, statsByKey = {}, startedAt = ts }
local byBaseCache = {}        -- [econKey] = { [itemID] = { variantRow, ... } }
local byBasePricesRef = {}    -- [econKey] = prices table ref used to build byBaseCache
local byBaseLoadSig = {}      -- [econKey] = ArmoryData/BoECatalog loaded bitmask
local byBaseCounts = {}       -- [econKey] = { uniqueItems = n, totalVariants = m }
local pricesEpochByEcon = {}  -- [econKey] = monotonic integer epoch
local pricesEpochCounter = 1
local pricesInitEpoch = 1
local changeListeners = {}    -- ordered array of callbacks

-- Passive replicate, single-item depth, async commit & deferred prune state
local replicateFrame = nil
local ahOpen = false
local ahSessionCounter = 0
local drainToken = 0
local drainActive = false
local commitToken = 0
local activeAsyncCommit = nil -- { econ, prices, hist, nextSeq, partial, prevEntries, prevHistEntries }
local pruneToken = 0
local sessionPruned = {}      -- [econKey] = true once pruned this session
local pruneActive = {}        -- [econKey] = true while chunked prune is pending/running
local activeReplicateEcon = nil
local activeReplicateMap = nil
local activeReplicateStats = nil
local lastReplicateSig = nil
local pendingItemLoadCb = nil
local ladderState = {
	byEcon = {},
	counts = {},
	lruOrder = {},
	lruMinSeq = {},
	seq = 0,
	activeEcon = nil,
	repActive = nil,
}
local flatCache = {
	byEcon = {},
	ladderEpochByEcon = {},
	ladderEpochCounter = 1,
	ladderInitEpoch = 1,
	histEpochByEcon = {},
	histEpochCounter = 1,
	histInitEpoch = 1,
	dedupedRefByEcon = {},
	dedupLoadSigByEcon = {},
}

local function bumpLadderEpoch(econKey)
	local n = flatCache.ladderEpochCounter + 1
	flatCache.ladderEpochCounter = n
	if econKey then
		flatCache.ladderEpochByEcon[econKey] = n
	else
		flatCache.ladderInitEpoch = n
		flatCache.ladderEpochByEcon = {}
	end
end

local function bumpHistEpoch(econKey)
	local n = flatCache.histEpochCounter + 1
	flatCache.histEpochCounter = n
	if econKey then
		flatCache.histEpochByEcon[econKey] = n
		if flatCache.lastEcon == econKey then
			flatCache.lastEcon = nil
			flatCache.lastFC = nil
		end
	else
		flatCache.histInitEpoch = n
		flatCache.histEpochByEcon = {}
		flatCache.lastEcon = nil
		flatCache.lastFC = nil
	end
end

---------------------------------------------------------------------------------------------------
-- Secret-Value & Type Guards (always read globals dynamically for test & runtime safety)
---------------------------------------------------------------------------------------------------
local function readable(value)
	local isSec = _G.issecretvalue
	if isSec and isSec(value) then return false end
	if type(value) == "table" then
		local isSecTbl = _G.issecrettable
		if isSecTbl and isSecTbl(value) then return false end
	end
	return true
end

local function safeNumber(value, signed)
	if not readable(value) or type(value) ~= "number" then return nil end
	if value ~= value or value == math.huge or value == -math.huge then return nil end
	if not signed and value < 0 then return nil end
	return value
end

local function safeString(value)
	if not readable(value) or type(value) ~= "string" then return nil end
	return value
end

local function detectLinkQualityHint(rawLink)
	if not rawLink then return nil end
	local hex = string.match(rawLink, "^|[cC][fF][fF](%x%x%x%x%x%x)")
	if not hex then return nil end
	local up = string.upper(hex)
	if up == "9D9D9D" then return 0 end
	if up == "FFFFFF" then return 1 end
	return nil
end

local function tableValue(value)
	if readable(value) and type(value) == "table" then return value end
	return nil
end

local function nowTimestamp()
	local fn = _G.time
	if type(fn) == "function" then
		local ok, ts = pcall(fn)
		local n = ok and safeNumber(ts) or nil
		if n then return math.floor(n) end
	end
	return 0
end

local function currentDayNum(tsOverride)
	local ts = tsOverride or nowTimestamp()
	return math.floor(ts / 86400)
end

local function unpackStringMapBlob(blobTbl, destTbl)
	if type(blobTbl) ~= "table" or type(destTbl) ~= "table" then return end
	local strFind = string.find
	local strSub = string.sub
	for i = 1, #blobTbl do
		local chunk = blobTbl[i]
		if type(chunk) == "string" then
			local len = #chunk
			local pos = 1
			while pos <= len do
				local nl = strFind(chunk, "\n", pos, true)
				local lineEnd = nl or (len + 1)
				local eq = strFind(chunk, "=", pos, true)
				if eq and eq > pos and eq < lineEnd then
					local k = strSub(chunk, pos, eq - 1)
					local v = strSub(chunk, eq + 1, lineEnd - 1)
					if destTbl[k] == nil then
						destTbl[k] = v
					end
				end
				pos = lineEnd + 1
			end
		end
	end
end

local function unpackBlobsIntoDB(db)
	if type(db) ~= "table" then return end
	local pBlob = tableValue(db.armoryMinPricesBlob)
	if pBlob then
		local root = tableValue(db.armoryMinPrices) or {}
		db.armoryMinPrices = root
		for econ, chunks in pairs(pBlob) do
			if type(econ) == "string" and type(chunks) == "table" then
				local dest = tableValue(root[econ]) or {}
				root[econ] = dest
				unpackStringMapBlob(chunks, dest)
			end
		end
		db.armoryMinPricesBlob = nil
	end
	local hBlob = tableValue(db.armoryVariantHistBlob)
	if hBlob then
		local root = tableValue(db.armoryVariantHist) or {}
		db.armoryVariantHist = root
		for econ, chunks in pairs(hBlob) do
			if type(econ) == "string" and type(chunks) == "table" then
				local dest = tableValue(root[econ]) or {}
				root[econ] = dest
				unpackStringMapBlob(chunks, dest)
			end
		end
		db.armoryVariantHistBlob = nil
	end
end

local function packStringMapToBlob(srcTbl, chunkSize)
	if type(srcTbl) ~= "table" then return nil, nil end
	local strFind = string.find
	local tConcat = table.concat
	local chunks = {}
	local buf = {}
	local bLen = 0
	local rem = {}
	local hasRem = false
	for k, v in pairs(srcTbl) do
		if type(k) == "string" and type(v) == "string" and k ~= ""
			and not strFind(k, "=", 1, true)
			and not strFind(k, "\n", 1, true)
			and not strFind(v, "\n", 1, true) then
			bLen = bLen + 1
			buf[bLen] = k .. "=" .. v .. "\n"
			if bLen >= chunkSize then
				chunks[#chunks + 1] = tConcat(buf)
				for i = 1, bLen do buf[i] = nil end
				bLen = 0
			end
		else
			rem[k] = v
			hasRem = true
		end
	end
	if bLen > 0 then
		chunks[#chunks + 1] = tConcat(buf)
	end
	return (#chunks > 0) and chunks or nil, hasRem and rem or nil
end

local function getDB()
	local db = tableValue(activeDB) or tableValue(_G.MerchantMasterDB)
	if not db then return nil end
	if db.armoryMinPricesBlob ~= nil or db.armoryVariantHistBlob ~= nil then
		unpackBlobsIntoDB(db)
	end
	if not tableValue(db.armoryMinPrices) then db.armoryMinPrices = {} end
	if not tableValue(db.armoryVariantHist) then db.armoryVariantHist = {} end
	if not tableValue(db.armoryMeta) then db.armoryMeta = {} end
	if not tableValue(db.armoryWishlist) then db.armoryWishlist = {} end
	return db
end

function ArmoryDB.ResolveEconKey(ctx)
	local tbl = tableValue(ctx)
	if tbl then
		local k = safeString(tbl.econKey)
		if k and k ~= "" then return k end
		local info = tableValue(tbl.econInfo)
		if info then
			local ek = safeString(info.effectiveKey) or safeString(info.key)
			if ek and ek ~= "" then return ek end
		end
	else
		local s = safeString(ctx)
		if s and s ~= "" then return s end
	end
	if ns.DetectActiveEconomy and type(ns.DetectActiveEconomy) == "function" then
		local ok, detected = pcall(ns.DetectActiveEconomy)
		local d = ok and safeString(detected) or nil
		if d and d ~= "" then return d end
	end
	return nil
end

local function resolveEconKey(econKey)
	return ArmoryDB.ResolveEconKey(econKey)
end

local function inCombat()
	local fn = _G.InCombatLockdown
	if type(fn) ~= "function" then return false end
	local ok, flag = pcall(fn)
	return ok and readable(flag) and flag == true or false
end

function ArmoryDB.ResolveCharKey(ctx)
	local tbl = tableValue(ctx)
	if tbl then
		local getCk = readable(tbl.getCharKey) and tbl.getCharKey or nil
		if type(getCk) == "function" then
			local ok, gk = pcall(getCk)
			local gs = ok and safeString(gk) or nil
			if gs and gs ~= "" then return gs end
		end
		local k = safeString(tbl.charKey)
		if k and k ~= "" then return k end
	else
		local s = safeString(ctx)
		if s and s ~= "" then return s end
	end
	local appTbl = tableValue(ns.app)
	if appTbl then
		local ak = safeString(appTbl.charKey)
		if ak and ak ~= "" then return ak end
	end
	local storeChar = nil
	local an = tableValue(ns.Analytics)
	local store = an and tableValue(an.Store) or nil
	if store and type(store.CurrentCharAndEcon) == "function" then
		local ok, ck = pcall(store.CurrentCharAndEcon)
		local cs = ok and safeString(ck) or nil
		if cs and cs ~= "" then
			if cs ~= "Normal-Horde-Forever-Player" then
				return cs
			end
			storeChar = cs
		end
	end
	local fullName = nil
	if ns.GetPlayerFullName and type(ns.GetPlayerFullName) == "function" then
		local ok, full = pcall(ns.GetPlayerFullName)
		local fs = ok and safeString(full) or nil
		if fs and fs ~= "" then fullName = fs end
	end
	if not fullName and type(_G.UnitName) == "function" then
		local ok, n = pcall(_G.UnitName, "player")
		local nsName = ok and safeString(n) or nil
		if nsName and nsName ~= "" then fullName = nsName end
	end
	if fullName and fullName ~= "" then
		local realm = nil
		if type(_G.GetRealmName) == "function" then
			local ok, r = pcall(_G.GetRealmName)
			local rs = ok and safeString(r) or nil
			if rs and rs ~= "" then realm = rs end
		end
		realm = realm or "Forever"
		local econ = resolveEconKey(tbl and tbl.econKey or nil) or "Normal-Horde"
		return econ .. "-" .. realm .. "-" .. fullName
	end
	if storeChar and storeChar ~= "" then return storeChar end
	return "default"
end

local function resolveCharKey(charKey)
	return ArmoryDB.ResolveCharKey(charKey)
end

local function fireOnChange(econKey, reason)
	for i = 1, #changeListeners do
		local fn = changeListeners[i]
		if type(fn) == "function" then
			pcall(fn, econKey, reason)
		end
	end
end

---------------------------------------------------------------------------------------------------
-- Compact Entry Serialization: "<copper>:<seenSeq>:<dayNum>"
---------------------------------------------------------------------------------------------------
local function packEntry(copper, seenSeq, dayNum)
	return string.format("%d:%d:%d", math.floor(copper), math.floor(seenSeq), math.floor(dayNum))
end

local function unpackEntry(raw)
	local s = safeString(raw)
	if not s then return nil, nil, nil end
	local c1 = string.find(s, ":", 1, true)
	if not c1 then return nil, nil, nil end
	local c2 = string.find(s, ":", c1 + 1, true)
	if not c2 then return nil, nil, nil end
	if string.find(s, ":", c2 + 1, true) then return nil, nil, nil end
	local cop = tonumber(string.sub(s, 1, c1 - 1))
	local seq = tonumber(string.sub(s, c1 + 1, c2 - 1))
	local day = tonumber(string.sub(s, c2 + 1))
	if not cop or cop < 0 or not seq or seq < 0 or not day then
		return nil, nil, nil
	end
	return cop, seq, day
end

function ArmoryDB.UnpackEntry(raw)
	return unpackEntry(raw)
end

---------------------------------------------------------------------------------------------------
-- Bounded 21-Day Variant History Serialization: "v1:<day>,<minC>,<medC>,<secondC>,<count>,<flags>;..."
-- flags bitmask: bit 0 (1) = multi-listing depth observed, bit 1 (2) = complete scan
---------------------------------------------------------------------------------------------------
local function unpackVariantHistory(raw)
	local s = safeString(raw)
	if not s then return nil end
	local len = #s
	if len <= 3 or string.sub(s, 1, 3) ~= "v1:" then return nil end

	local out = nil
	local n = 0
	local pos = 4
	local prevDay = nil
	local sorted = true

	while pos <= len do
		local semi = string.find(s, ";", pos, true)
		local segEnd = semi and (semi - 1) or len
		if segEnd >= pos then
			local c1 = string.find(s, ",", pos, true)
			if c1 and c1 <= segEnd then
				local c2 = string.find(s, ",", c1 + 1, true)
				if c2 and c2 <= segEnd then
					local c3 = string.find(s, ",", c2 + 1, true)
					if c3 and c3 <= segEnd then
						local c4 = string.find(s, ",", c3 + 1, true)
						if c4 and c4 <= segEnd then
							local c5 = string.find(s, ",", c4 + 1, true)
							local hasFlags = (c5 ~= nil and c5 <= segEnd)
							local dayN = tonumber(string.sub(s, pos, c1 - 1))
							local minN = tonumber(string.sub(s, c1 + 1, c2 - 1))
							local medN = tonumber(string.sub(s, c2 + 1, c3 - 1))
							local secN = tonumber(string.sub(s, c3 + 1, c4 - 1))
							local cntN = tonumber(string.sub(s, c4 + 1, hasFlags and (c5 - 1) or segEnd))
							local flgN = hasFlags and tonumber(string.sub(s, c5 + 1, segEnd)) or 0
							if dayN and dayN == dayN and dayN ~= math.huge and dayN ~= -math.huge
								and minN and minN == minN and minN ~= math.huge and minN > 0
								and medN and medN == medN and medN ~= math.huge and medN >= 0
								and secN and secN == secN and secN ~= math.huge and secN >= 0
								and cntN and cntN == cntN and cntN ~= math.huge and cntN >= 0
								and flgN and flgN == flgN and flgN ~= math.huge and flgN >= 0 then
								local dVal = math.floor(dayN)
								local fVal = math.floor(flgN)
								if prevDay ~= nil and dVal < prevDay then
									sorted = false
								end
								prevDay = dVal
								if not out then out = {} end
								n = n + 1
								out[n] = {
									day = dVal,
									minC = math.floor(minN),
									medC = math.floor(medN),
									secondC = math.floor(secN),
									count = math.floor(cntN),
									flags = fVal,
									hasDepth = (fVal % 2 == 1),
								}
							end
						end
					end
				end
			end
		end
		if not semi then break end
		pos = semi + 1
	end

	if not out or n == 0 then return nil end
	if not sorted and n > 1 then
		table.sort(out, function(a, b) return a.day < b.day end)
	end
	return out
end

function ArmoryDB.UnpackVariantHistory(raw)
	return unpackVariantHistory(raw)
end

local function packVariantHistory(days)
	if not days then return nil end
	local n = #days
	if n == 0 then return nil end
	local startIdx = 1
	if n > VARIANT_HIST_PRUNE_DAYS then
		startIdx = n - VARIANT_HIST_PRUNE_DAYS + 1
	end
	local parts = {}
	local p = 0
	for i = startIdx, n do
		local d = days[i]
		if d and d.minC and d.minC > 0 then
			p = p + 1
			parts[p] = string.format("%d,%d,%d,%d,%d,%d",
				math.floor(d.day),
				math.floor(d.minC),
				math.floor(d.medC or 0),
				math.floor(d.secondC or 0),
				math.floor(d.count or 0),
				math.floor(d.flags or 0))
		end
	end
	if p == 0 then return nil end
	return "v1:" .. table.concat(parts, ";")
end

local function recordVariantSample(statsMap, vKey, copper, qty, isMultiListing)
	if not statsMap or not vKey then return nil end
	local c = safeNumber(copper)
	if not c or c <= 0 then return nil end
	c = math.floor(c)
	local q = safeNumber(qty)
	q = (q and q >= 1) and math.floor(q) or 1
	local multi = (isMultiListing == true)

	local st = statsMap[vKey]
	if not st then
		st = {
			minC = c,
			secondC = 0,
			count = q,
			obsCount = 1,
			seenSamples = 0,
			samples = nil,
			hasDepth = false,
		}
		if multi then
			st.seenSamples = 1
			st.samples = { c }
		end
		statsMap[vKey] = st
		return st
	end

	st.count = st.count + q
	if multi then
		local prevMin = st.minC
		if st.obsCount >= 1 then
			if c < st.minC then
				st.secondC = st.minC
				st.minC = c
			elseif st.secondC == 0 or c < st.secondC then
				st.secondC = c
			end
			st.hasDepth = true
		elseif c < st.minC then
			st.minC = c
		end
		st.obsCount = st.obsCount + 1
		if not st.samples then
			st.samples = { prevMin }
			st.seenSamples = 1
		end
		st.seenSamples = st.seenSamples + 1
		local seen = st.seenSamples
		if seen <= VARIANT_HIST_SAMPLE_CAP then
			st.samples[seen] = c
		else
			local stride = math.max(2, math.floor(seen / 16))
			if (seen % stride) == 0 then
				local slot = ((seen - 1) % VARIANT_HIST_SAMPLE_CAP) + 1
				st.samples[slot] = c
			end
		end
	else
		if c < st.minC then
			st.minC = c
		end
		st.obsCount = st.obsCount + 1
	end
	return st
end

local function computeSampleMedian(samples)
	if not samples then return 0 end
	local n = #samples
	if n == 0 then return 0 end
	local md = ns.MarketDefense
	if md and type(md.NormalizeSeriesInto) == "function" then
		local norm = md.NormalizeSeriesInto(nil, samples, n, true, true)
		if norm and norm > 0 then
			return norm
		end
	end
	if n == 1 then return math.floor(samples[1] + 0.5) end
	table.sort(samples)
	if n == 2 then
		local p1, p2 = samples[1], samples[2]
		if p1 <= 0 then return math.floor(p2 + 0.5) end
		local r = p2 / p1
		if r <= 1.50 then
			return math.floor(math.sqrt(p1 * p2) + 0.5)
		elseif r <= 2.50 then
			return math.floor(math.exp(0.75 * math.log(p1) + 0.25 * math.log(p2)) + 0.5)
		end
		return math.floor(p1 + 0.5)
	end
	if n == 3 then
		return math.floor(samples[2] + 0.5)
	end
	if n == 4 then
		local p2, p3 = samples[2], samples[3]
		if p2 > 0 and p3 > p2 * 2.50 then
			return math.floor(p2 + 0.5)
		end
		return math.floor(math.sqrt(math.max(1, p2) * math.max(1, p3)) + 0.5)
	end
	-- Fallback for n >= 5 when MarketDefenseCore is not loaded (mirrors NormalizeSeriesInto)
	local logVals = {}
	local lnCount = 0
	for i = 1, n do
		local v = samples[i]
		if v and v > 0 then
			lnCount = lnCount + 1
			logVals[lnCount] = math.log(v)
		end
	end
	if lnCount == 0 then return 0 end
	local function qLog(arr, m, p)
		if m <= 1 then return arr[1] end
		local idx = 1 + (m - 1) * p
		local lo = math.floor(idx)
		local hi = math.ceil(idx)
		if lo == hi then return arr[lo] end
		return arr[lo] + (arr[hi] - arr[lo]) * (idx - lo)
	end
	local sigmaFl = math.log(1.25)
	local q1 = qLog(logVals, lnCount, 0.25)
	local med = qLog(logVals, lnCount, 0.50)
	local q3 = qLog(logVals, lnCount, 0.75)
	local iqr = q3 - q1
	local iqrEff = math.max(iqr, sigmaFl)
	local devs = {}
	local sumAbs = 0
	for i = 1, lnCount do
		local d = math.abs(logVals[i] - med)
		devs[i] = d
		sumAbs = sumAbs + d
	end
	table.sort(devs)
	local sigmaMad = 1.4826 * qLog(devs, lnCount, 0.50)
	if sigmaMad < 1e-9 then
		sigmaMad = 1.2533 * (sumAbs / lnCount)
	end
	if sigmaMad < sigmaFl then
		sigmaMad = sigmaFl
	end
	local uFence = math.min(q3 + 1.5 * iqrEff, med + 3.5 * sigmaMad)
	local lFence = math.max(q1 - 1.5 * iqrEff, med - 3.5 * sigmaMad)
	if iqr > math.log(3.5) then
		local biCap = q1 + math.log(3.0)
		if biCap < uFence then uFence = biCap end
	end
	if lFence > uFence then lFence = uFence end
	local sumW = 0
	for i = 1, lnCount do
		local x = logVals[i]
		if x > uFence then
			sumW = sumW + uFence
		elseif x < lFence then
			sumW = sumW + lFence
		else
			sumW = sumW + x
		end
	end
	local bodyMid = math.floor(math.exp(med) + 0.5)
	local winGeo = math.floor(math.exp(sumW / lnCount) + 0.5)
	local subN = lnCount - math.max(1, math.floor(lnCount * 0.20))
	local asymMed = math.floor(math.exp(qLog(logVals, subN, 0.50)) + 0.5)
	return math.max(1, math.min(bodyMid, math.min(winGeo, asymMed)))
end

local function computeMergedDayFields(oldMinC, oldMedC, oldSecC, oldCnt, oldFlg, minC, medC, secondC, count, flags, unverifiedBrowse)
	local oldHasDepth = (oldFlg % 2 == 1)
	local oldComplete = (math.floor(oldFlg / 2) % 2 == 1)
	local newHasDepth = (flags % 2 == 1)
	local newComplete = (math.floor(flags / 2) % 2 == 1)

	local mMin
	local mCnt
	local healedLowball = false
	if unverifiedBrowse and oldHasDepth and (oldSecC or 0) > 0 and minC < oldMinC * 0.25 then
		-- Reject unverified Browse <0.25x ONLY when prior entry had verified depth; never graft count onto oldMinC.
		mMin = oldMinC
		mCnt = oldCnt or 0
	elseif newComplete and (not oldHasDepth) and oldMinC > 0 and oldMinC < minC * 0.25 and (oldCnt or 0) <= (count + 1) then
		-- Intraday downward-lowball self-healing on next complete scan.
		mMin = minC
		mCnt = count
		healedLowball = true
	else
		mMin = (minC < oldMinC) and minC or oldMinC
		mCnt = newComplete and count or math.max(oldCnt or 0, count)
	end

	local mMed = oldMedC
	local mSec = oldSecC
	local mergedHasDepth
	local depthSpike = false
	if newHasDepth and medC > 0 then
		if oldHasDepth and (oldMedC or 0) > 0 and medC > oldMedC * 3 then
			depthSpike = true
		elseif (not oldHasDepth) and (not healedLowball) and oldMinC > 0 and medC > oldMinC * 3 and count <= 2 then
			depthSpike = true
		end
	end
	if newHasDepth and (not depthSpike) and not (unverifiedBrowse and oldHasDepth and (oldSecC or 0) > 0) then
		mMed = medC
		mSec = secondC
		mergedHasDepth = true
	else
		mergedHasDepth = oldHasDepth
	end
	local mergedComplete = oldComplete or newComplete
	local mFlg = (mergedHasDepth and 1 or 0) + (mergedComplete and 2 or 0)
	return mMin, mMed, mSec, mCnt, mFlg
end

local function mergeVariantDayIntoHist(hist, vKey, dayNum, newMinC, newMedC, newSecondC, newCount, newFlags, unverifiedBrowse)
	if not hist or not vKey then return nil end
	local minC = safeNumber(newMinC)
	if not minC or minC <= 0 then return nil end
	minC = math.floor(minC)
	local day = math.floor(safeNumber(dayNum, true) or 0)
	local medC = math.floor(safeNumber(newMedC) or 0)
	local secondC = math.floor(safeNumber(newSecondC) or 0)
	local count = math.max(1, math.floor(safeNumber(newCount) or 1))
	local flags = math.max(0, math.floor(safeNumber(newFlags) or 0))

	local raw = hist[vKey]
	if type(raw) == "string" and string.sub(raw, 1, 3) == "v1:" then
		local body = string.sub(raw, 4)
		if body ~= "" then
			local prefix, tail = string.match(body, "^(.*);([^;]+)$")
			if not tail then
				prefix = nil
				tail = body
			end
			local ldS, lmS, lmedS, lsecS, lcS, lfS = string.match(tail, "^(%-?%d+),(%d+),(%d+),(%d+),(%d+),(%d+)$")
			local ld = ldS and tonumber(ldS) or nil
			local lmin = lmS and tonumber(lmS) or nil
			if ld and lmin and lmin > 0 then
				local _, semiCount = string.gsub(body, ";", "")
				if semiCount < VARIANT_HIST_PRUNE_DAYS then
					if day == ld then
						local mMin, mMed, mSec, mCnt, mFlg = computeMergedDayFields(
							lmin, tonumber(lmedS) or 0, tonumber(lsecS) or 0, tonumber(lcS) or 0, tonumber(lfS) or 0,
							minC, medC, secondC, count, flags, unverifiedBrowse
						)
						local newTail = string.format("%d,%d,%d,%d,%d,%d", day, mMin, mMed, mSec, mCnt, mFlg)
						local packedFast = prefix and ("v1:" .. prefix .. ";" .. newTail) or ("v1:" .. newTail)
						hist[vKey] = packedFast
						return packedFast
					elseif day > ld then
						local newTail = string.format("%d,%d,%d,%d,%d,%d", day, minC, medC, secondC, count, flags)
						local packedFast
						if semiCount < (VARIANT_HIST_PRUNE_DAYS - 1) then
							packedFast = raw .. ";" .. newTail
						else
							local firstSemi = string.find(body, ";", 1, true)
							packedFast = firstSemi and ("v1:" .. string.sub(body, firstSemi + 1) .. ";" .. newTail) or ("v1:" .. newTail)
						end
						hist[vKey] = packedFast
						return packedFast
					end
				end
			end
		end
	end

	local days = unpackVariantHistory(raw)
	if not days then
		days = {
			{
				day = day,
				minC = minC,
				medC = medC,
				secondC = secondC,
				count = count,
				flags = flags,
			},
		}
	else
		local found = nil
		for i = #days, 1, -1 do
			if days[i].day == day then
				found = days[i]
				break
			end
		end
		if found then
			found.minC, found.medC, found.secondC, found.count, found.flags = computeMergedDayFields(
				found.minC, found.medC or 0, found.secondC or 0, found.count or 0, found.flags or 0,
				minC, medC, secondC, count, flags, unverifiedBrowse
			)
		else
			local entry = {
				day = day,
				minC = minC,
				medC = medC,
				secondC = secondC,
				count = count,
				flags = flags,
			}
			local n = #days
			if day > days[n].day then
				days[n + 1] = entry
			else
				days[n + 1] = entry
				table.sort(days, function(a, b) return a.day < b.day end)
			end
		end
	end

	local packed = packVariantHistory(days)
	hist[vKey] = packed
	return packed
end

local function mergeStatsIntoHist(hist, vKey, st, fallbackCopper, isPartial, dayNum)
	local completeBit = (isPartial == true) and 0 or 2
	if st then
		local minC = st.minC
		local fb = safeNumber(fallbackCopper)
		if fb and fb > 0 and math.floor(fb) < minC then
			minC = math.floor(fb)
		end
		local count = math.max(1, st.count or 1)
		local hasDepth = (st.hasDepth == true and st.secondC and st.secondC > 0)
		local medC = hasDepth and computeSampleMedian(st.samples) or 0
		local secondC = hasDepth and st.secondC or 0
		local flags = (hasDepth and 1 or 0) + completeBit
		return mergeVariantDayIntoHist(hist, vKey, dayNum, minC, medC, secondC, count, flags, st.unverifiedBrowse)
	end
	local minC = safeNumber(fallbackCopper)
	if not minC or minC <= 0 then return nil end
	return mergeVariantDayIntoHist(hist, vKey, dayNum, math.floor(minC), 0, 0, 1, completeBit, false)
end

local function pruneVariantHistoryEntry(raw, cutoffDay)
	local days = unpackVariantHistory(raw)
	if not days or #days == 0 then
		return nil, true, nil
	end
	local n = #days
	if days[1].day >= cutoffDay and n <= VARIANT_HIST_PRUNE_DAYS then
		return raw, false, days[n].day
	end
	local kept = {}
	local k = 0
	for i = 1, n do
		local d = days[i]
		if d.day >= cutoffDay then
			k = k + 1
			kept[k] = d
		end
	end
	if k == 0 then
		return nil, true, nil
	end
	local newRaw = packVariantHistory(kept)
	return newRaw, (newRaw ~= raw), kept[k].day
end

---------------------------------------------------------------------------------------------------
-- Ephemeral In-Memory Session Ladders (Max 16 Ascending Unit Buyouts, LRU 512, Zero SavedVariables)
---------------------------------------------------------------------------------------------------
local function clearSessionLadders(econKey)
	if econKey then
		ladderState.byEcon[econKey] = nil
		ladderState.counts[econKey] = nil
		ladderState.lruOrder[econKey] = nil
		ladderState.lruMinSeq[econKey] = nil
		if ladderState.activeEcon == econKey then
			ladderState.activeEcon = nil
		end
	else
		ladderState.byEcon = {}
		ladderState.counts = {}
		ladderState.lruOrder = {}
		ladderState.lruMinSeq = {}
		ladderState.seq = 0
		ladderState.activeEcon = nil
	end
	bumpLadderEpoch(econKey)
end

local function ensureLadderEcon(econ)
	if not econ then return end
	if ladderState.activeEcon and ladderState.activeEcon ~= econ then
		clearSessionLadders(nil)
	end
	ladderState.activeEcon = econ
end

local function removeSessionLadder(econ, vKey)
	local econMap = econ and ladderState.byEcon[econ] or nil
	if not econMap then return false end
	local existing = econMap[vKey]
	if not existing then return false end
	local orderMap = ladderState.lruOrder[econ]
	if orderMap and existing._lruSeq then
		orderMap[existing._lruSeq] = nil
	end
	econMap[vKey] = nil
	local cnt = (ladderState.counts[econ] or 1) - 1
	ladderState.counts[econ] = cnt > 0 and cnt or 0
	return true
end

local function laddersEqual(a, b)
	if not a or not b then return false end
	if a.minC ~= b.minC or a.totalCount ~= b.totalCount
		or a.isComplete ~= b.isComplete or a.capped ~= b.capped
		or a.maxScannedPrice ~= b.maxScannedPrice then
		return false
	end
	local pa, pb = a.prices, b.prices
	if not pa or not pb or #pa ~= #pb then return false end
	for i = 1, #pa do
		if pa[i] ~= pb[i] then return false end
	end
	return true
end

local function storeSessionLadder(econ, vKey, rawPrices, totalCount, isComplete, capped, maxScannedPrice, fetchedAt)
	if not econ or not vKey or not rawPrices or #rawPrices == 0 then
		return false
	end
	table.sort(rawPrices)
	local nOut = math.min(#rawPrices, SESSION_LADDER_MAX_RUNGS)
	local prices = {}
	for i = 1, nOut do
		prices[i] = rawPrices[i]
	end
	local minC = prices[1]
	if not minC or minC <= 0 then
		return false
	end
	local maxP = math.max(prices[nOut], math.floor(safeNumber(maxScannedPrice) or 0))
	local entry = {
		prices = prices,
		minC = minC,
		totalCount = math.max(nOut, math.floor(safeNumber(totalCount) or nOut)),
		isComplete = (isComplete == true),
		capped = (capped == true),
		maxScannedPrice = maxP,
		fetchedAt = math.floor(safeNumber(fetchedAt) or nowTimestamp()),
		_lruSeq = 0,
	}

	local econMap = ladderState.byEcon[econ]
	if not econMap then
		econMap = {}
		ladderState.byEcon[econ] = econMap
		ladderState.counts[econ] = 0
		ladderState.lruOrder[econ] = {}
		ladderState.lruMinSeq[econ] = ladderState.seq + 1
	end
	local orderMap = ladderState.lruOrder[econ]
	local prev = econMap[vKey]

	ladderState.seq = ladderState.seq + 1
	local seq = ladderState.seq
	if prev then
		if prev._lruSeq then
			orderMap[prev._lruSeq] = nil
		end
		if laddersEqual(prev, entry) then
			prev.fetchedAt = entry.fetchedAt
			prev._lruSeq = seq
			orderMap[seq] = vKey
			return false
		end
		entry._lruSeq = seq
		econMap[vKey] = entry
		orderMap[seq] = vKey
		return true
	end

	entry._lruSeq = seq
	econMap[vKey] = entry
	orderMap[seq] = vKey
	local cnt = (ladderState.counts[econ] or 0) + 1
	if cnt > SESSION_LADDER_LRU_CAP then
		local minSeq = ladderState.lruMinSeq[econ] or 1
		while minSeq < seq and orderMap[minSeq] == nil do
			minSeq = minSeq + 1
		end
		local oldestKey = orderMap[minSeq]
		if oldestKey then
			orderMap[minSeq] = nil
			if econMap[oldestKey] ~= nil then
				econMap[oldestKey] = nil
				cnt = cnt - 1
			end
		end
		ladderState.lruMinSeq[econ] = minSeq + 1
	end
	ladderState.counts[econ] = cnt
	return true
end

local function recordReplicateLadderPrice(laddersMap, vKey, copper, qty)
	if not laddersMap or not vKey then return end
	local c = safeNumber(copper)
	if not c or c <= 0 then return end
	c = math.floor(c)
	local q = safeNumber(qty)
	q = (q and q >= 1) and math.floor(q) or 1
	local acc = laddersMap[vKey]
	if not acc then
		acc = { rawPrices = {}, totalCount = 0, maxScannedPrice = 0 }
		laddersMap[vKey] = acc
	end
	acc.totalCount = acc.totalCount + q
	if c > acc.maxScannedPrice then
		acc.maxScannedPrice = c
	end
	local rp = acc.rawPrices
	local n = #rp
	local addN = math.min(q, SESSION_LADDER_MAX_RUNGS)
	for _ = 1, addN do
		if n < SESSION_LADDER_MAX_RUNGS then
			n = n + 1
			rp[n] = c
			if not acc.maxVal or c > acc.maxVal then
				acc.maxVal = c
				acc.maxIdx = n
			end
		else
			local maxVal = acc.maxVal
			local maxIdx = acc.maxIdx
			if not maxVal or not maxIdx then
				maxIdx, maxVal = 1, rp[1]
				for j = 2, n do
					if rp[j] > maxVal then
						maxVal = rp[j]
						maxIdx = j
					end
				end
				acc.maxIdx = maxIdx
				acc.maxVal = maxVal
			end
			if c < maxVal then
				rp[maxIdx] = c
				maxIdx, maxVal = 1, rp[1]
				for j = 2, n do
					if rp[j] > maxVal then
						maxVal = rp[j]
						maxIdx = j
					end
				end
				acc.maxIdx = maxIdx
				acc.maxVal = maxVal
			else
				break
			end
		end
	end
end

local function commitReplicateLadders(econ, laddersMap, isComplete, fetchedAt)
	if not econ or not laddersMap then return end
	ensureLadderEcon(econ)
	local ts = fetchedAt or nowTimestamp()
	local changed = false
	for vKey, acc in pairs(laddersMap) do
		if acc and acc.rawPrices and #acc.rawPrices > 0 and (acc.totalCount or 0) >= 2 then
			local capped = (not isComplete) or (acc.totalCount > SESSION_LADDER_MAX_RUNGS)
			if storeSessionLadder(econ, vKey, acc.rawPrices, acc.totalCount, isComplete, capped, acc.maxScannedPrice, ts) then
				changed = true
			end
		end
	end
	if changed then
		bumpLadderEpoch(econ)
	end
end

local defaultGetVariantLiveLadder = nil

function ArmoryDB.HasSessionLadders(econKey)
	if defaultGetVariantLiveLadder and ArmoryDB.GetVariantLiveLadder ~= defaultGetVariantLiveLadder then
		return true
	end
	local econ = resolveEconKey(econKey)
	local econMap = econ and ladderState.byEcon[econ] or nil
	return econMap ~= nil and next(econMap) ~= nil
end

function ArmoryDB.ClearSessionLadders(econKey)
	if econKey ~= nil then
		local econ = resolveEconKey(econKey)
		if econ then
			clearSessionLadders(econ)
		end
	else
		clearSessionLadders(nil)
	end
end

function ArmoryDB.GetVariantLiveLadder(variantKey, econKey, browseMinC, browseCount)
	local vKey = safeString(variantKey)
	local econ = resolveEconKey(econKey)
	if not vKey or vKey == "" or not econ then return nil end
	local econMap = ladderState.byEcon[econ]
	if not econMap then return nil end

	local lookupKey = vKey
	local entry = econMap[lookupKey]
	if not entry then
		local id, ilvl, suf = ArmoryDB.ParseKey(vKey)
		if id then
			local canonKey = ArmoryDB.MakeKey(id, ilvl or 0, suf or 0)
			if canonKey and econMap[canonKey] then
				lookupKey = canonKey
				entry = econMap[canonKey]
			end
		end
	end
	if not entry then return nil end

	local nowTs = nowTimestamp()
	if (nowTs - (entry.fetchedAt or 0)) > SESSION_LADDER_TTL_SEC then
		removeSessionLadder(econ, lookupKey)
		return nil
	end

	local bMin = safeNumber(browseMinC)
	if bMin and bMin > 0 then
		local tol = math.max(1, math.floor(entry.minC * 0.02))
		if math.abs(bMin - entry.minC) > tol then
			return nil
		end
	end

	local bCnt = safeNumber(browseCount)
	if bCnt and not entry.capped and math.floor(bCnt) ~= entry.totalCount then
		return nil
	end

	local orderMap = ladderState.lruOrder[econ]
	if orderMap then
		if entry._lruSeq then
			orderMap[entry._lruSeq] = nil
		end
		ladderState.seq = ladderState.seq + 1
		entry._lruSeq = ladderState.seq
		orderMap[entry._lruSeq] = lookupKey
	end
	return entry
end
defaultGetVariantLiveLadder = ArmoryDB.GetVariantLiveLadder

---------------------------------------------------------------------------------------------------
-- O(1) Equipment Filter (Zero Tooltips, Zero Full ArmoryData Decode During AH Scans)
---------------------------------------------------------------------------------------------------
local function isTrackableEquipment(itemID, qualityHint)
	local id = safeNumber(itemID)
	if not id or id <= 0 then return false end
	id = math.floor(id)

	local armoryData = ns.ArmoryData
	if armoryData and type(armoryData.IsLoaded) == "function" and armoryData.IsLoaded()
		and type(armoryData.GetItem) == "function" then
		local rec = armoryData.GetItem(id)
		if rec then
			return (safeNumber(rec.q) or 0) >= 2
		end
	end

	local boeCat = ns.BoECatalog
	if boeCat and type(boeCat.IsLoaded) == "function" and boeCat.IsLoaded()
		and type(boeCat.GetItemIfLoaded) == "function" then
		local bRec = boeCat.GetItemIfLoaded(id)
		if bRec then
			return (safeNumber(bRec.q) or 0) >= 2
		end
	end

	local qHint = safeNumber(qualityHint)
	if qHint ~= nil and qHint < 2 then
		return false
	end

	local deMeta = tableValue(ns.DE_ITEM_META)
	local meta = deMeta and tableValue(deMeta[id]) or nil
	if meta then
		local mq = safeNumber(meta.q)
		if mq ~= nil and mq < 2 then
			return false
		end
		local c = safeNumber(meta.c)
		local eq = safeString(meta.eq) or ""
		return (c == 2 or c == 4) and not EXCLUDED_EQUIPLOCS[eq]
	end

	local dePacked = tableValue(ns.DE_EQUIP_PACKED)
	if dePacked and safeNumber(dePacked[id]) then
		return true
	end

	if qHint == nil then
		local cItem = tableValue(_G.C_Item)
		local getQual = cItem and readable(cItem.GetItemQualityByID) and cItem.GetItemQualityByID or nil
		if type(getQual) == "function" then
			local okQ, liveQ = pcall(getQual, id)
			local ql = okQ and safeNumber(liveQ) or nil
			if ql ~= nil and ql < 2 then
				return false
			end
		end
	end

	local getInstant = _G.GetItemInfoInstant
	if not getInstant and tableValue(_G.C_Item) then
		getInstant = _G.C_Item.GetItemInfoInstant
	end
	if type(getInstant) == "function" then
		local ok, _, _, _, equipLoc, _, classID = pcall(getInstant, id)
		if ok then
			local c = safeNumber(classID)
			local eq = safeString(equipLoc) or ""
			if c ~= nil then
				return (c == 2 or c == 4) and not EXCLUDED_EQUIPLOCS[eq]
			end
		end
	end

	return false
end

local function getBaseItemLevelFast(itemID)
	local armoryData = ns.ArmoryData
	if armoryData and type(armoryData.GetBaseItemLevel) == "function" then
		local baseIlvl = armoryData.GetBaseItemLevel(itemID)
		if baseIlvl and baseIlvl > 0 then
			return baseIlvl
		end
	end
	local boeCat = ns.BoECatalog
	if boeCat and type(boeCat.GetBaseItemLevel) == "function" then
		local baseIlvl = boeCat.GetBaseItemLevel(itemID)
		if baseIlvl and baseIlvl > 0 then
			return baseIlvl
		end
	end
	return nil
end

local function normalizeItemLevel(itemID, itemLevel)
	local ilvl = math.floor(safeNumber(itemLevel) or 0)
	if ilvl <= 0 then return 0 end
	local baseIlvl = getBaseItemLevelFast(itemID)
	if baseIlvl and baseIlvl > 0 and ilvl == baseIlvl then
		return 0
	end
	return ilvl
end

---------------------------------------------------------------------------------------------------
-- Variant Keys
---------------------------------------------------------------------------------------------------
function ArmoryDB.MakeKey(itemID, itemLevel, suffixID)
	local id = safeNumber(itemID)
	if not id or id <= 0 then return nil end
	id = math.floor(id)
	local ilvl = normalizeItemLevel(id, itemLevel)
	local suf = math.floor(safeNumber(suffixID, true) or 0)
	if ilvl == 0 and suf == 0 then
		return tostring(id)
	end
	if suf == 0 then
		return id .. ":" .. ilvl .. ":0"
	end
	return id .. ":" .. ilvl .. ":" .. suf
end

function ArmoryDB.ParseKey(key)
	local s = safeString(key)
	if not s or s == "" then return nil, nil, nil end
	local c1 = string.find(s, ":", 1, true)
	if not c1 then
		local id = tonumber(s)
		if id and id >= 0 and math.floor(id) == id then
			return id, 0, 0
		end
		return nil, nil, nil
	end
	local c2 = string.find(s, ":", c1 + 1, true)
	if not c2 then return nil, nil, nil end
	if string.find(s, ":", c2 + 1, true) then return nil, nil, nil end
	local id = tonumber(string.sub(s, 1, c1 - 1))
	local ilvl = tonumber(string.sub(s, c1 + 1, c2 - 1))
	local suf = tonumber(string.sub(s, c2 + 1))
	if not id or id < 0 or not ilvl or ilvl < 0 or not suf then
		return nil, nil, nil
	end
	if math.floor(id) ~= id or math.floor(ilvl) ~= ilvl or math.floor(suf) ~= suf then
		return nil, nil, nil
	end
	return id, ilvl, suf
end

local function parseLinkFallback(link)
	local payload = string.match(link, "|Hitem:([^|]+)|h") or string.match(link, "^item:(.+)$")
	if not payload then return nil, nil, nil end
	local pos = 1
	local len = #payload
	local fieldIdx = 0
	local id = nil
	local suf = 0
	while pos <= len + 1 do
		local sep = string.find(payload, ":", pos, true)
		local fStart = pos
		local fEnd
		if sep then
			fEnd = sep - 1
			pos = sep + 1
		else
			fEnd = len
			pos = len + 2
		end
		fieldIdx = fieldIdx + 1
		if fieldIdx == 1 then
			id = tonumber(string.sub(payload, fStart, fEnd))
			if not id or id <= 0 then return nil, nil, nil end
		elseif fieldIdx == 7 then
			suf = tonumber(string.sub(payload, fStart, fEnd)) or 0
			break
		end
	end
	if not id or id <= 0 then return nil, nil, nil end
	return id, 0, suf
end

function ArmoryDB.KeyFromLink(link)
	local s = safeString(link)
	if not s or s == "" then return nil end
	local armoryData = ns.ArmoryData
	local id, ilvl, suf
	if armoryData and type(armoryData.ResolveSuffixFromLink) == "function" then
		id, ilvl, suf = armoryData.ResolveSuffixFromLink(s)
	else
		id, ilvl, suf = parseLinkFallback(s)
	end
	if not id or id <= 0 then return nil end
	return ArmoryDB.MakeKey(id, ilvl or 0, suf or 0)
end

---------------------------------------------------------------------------------------------------
-- Initialization & Economy Table Access
---------------------------------------------------------------------------------------------------
local function stopPendingItemLoads()
	pendingItemLoadCb = nil
	if replicateFrame and type(replicateFrame.UnregisterEvent) == "function" then
		pcall(replicateFrame.UnregisterEvent, replicateFrame, "GET_ITEM_INFO_RECEIVED")
	end
end

local bumpPricesEpoch
local invalidateEconCache

local function rollbackActiveCommit()
	local ac = activeAsyncCommit
	activeAsyncCommit = nil
	if not ac or ac.partial or not ac.prices or not ac.prevEntries then return end
	local changed = false
	for vKey, prevRaw in pairs(ac.prevEntries) do
		local _, curSeq = unpackEntry(ac.prices[vKey])
		if curSeq == ac.nextSeq then
			if prevRaw == false then
				ac.prices[vKey] = nil
			else
				ac.prices[vKey] = prevRaw
			end
			if ac.hist and ac.prevHistEntries and ac.prevHistEntries[vKey] ~= nil then
				local prevHist = ac.prevHistEntries[vKey]
				if prevHist == false then
					ac.hist[vKey] = nil
				else
					ac.hist[vKey] = prevHist
				end
			end
			changed = true
		end
	end
	if changed then
		if bumpPricesEpoch then bumpPricesEpoch(ac.econ) end
		bumpHistEpoch(ac.econ)
		if invalidateEconCache then invalidateEconCache(ac.econ) end
	end
end

local function cancelAsyncWork()
	local abortedEcon = activeAsyncCommit and activeAsyncCommit.econ or nil
	drainToken = drainToken + 1
	drainActive = false
	activeReplicateEcon = nil
	activeReplicateMap = nil
	activeReplicateStats = nil
	ladderState.repActive = nil
	stopPendingItemLoads()
	commitToken = commitToken + 1
	rollbackActiveCommit()
	pruneToken = pruneToken + 1
	pruneActive = {}
	if abortedEcon then
		fireOnChange(abortedEcon, "commit_cancelled")
	end
end

bumpPricesEpoch = function(econKey)
	pricesEpochCounter = pricesEpochCounter + 1
	if econKey then
		pricesEpochByEcon[econKey] = pricesEpochCounter
		if flatCache.lastEcon == econKey then
			flatCache.lastEcon = nil
			flatCache.lastFC = nil
		end
	else
		pricesInitEpoch = pricesEpochCounter
		pricesEpochByEcon = {}
		flatCache.lastEcon = nil
		flatCache.lastFC = nil
	end
end

function ArmoryDB.GetPricesEpoch(econKey)
	local econ = resolveEconKey(econKey)
	if not econ then return pricesInitEpoch end
	return pricesEpochByEcon[econ] or pricesInitEpoch
end

function ArmoryDB.GetLadderEpoch(econKey)
	local econ = resolveEconKey(econKey)
	if not econ then return flatCache.ladderInitEpoch end
	return flatCache.ladderEpochByEcon[econ] or flatCache.ladderInitEpoch
end

function ArmoryDB.GetHistEpoch(econKey)
	local econ = resolveEconKey(econKey)
	if not econ then return flatCache.histInitEpoch end
	return flatCache.histEpochByEcon[econ] or flatCache.histInitEpoch
end

function ArmoryDB.Init(db)
	cancelAsyncWork()
	activeDB = tableValue(db) or tableValue(_G.MerchantMasterDB) or activeDB
	local store = getDB()
	byBaseCache = {}
	byBasePricesRef = {}
	byBaseLoadSig = {}
	byBaseCounts = {}
	flatCache.byEcon = {}
	flatCache.dedupedRefByEcon = {}
	flatCache.dedupLoadSigByEcon = {}
	flatCache.lastEcon = nil
	flatCache.lastFC = nil
	activeSessions = {}
	sessionPruned = {}
	clearSessionLadders(nil)
	bumpPricesEpoch(nil)
	bumpHistEpoch(nil)
	return store ~= nil
end

local function ensureEconTables(econKey)
	local db = getDB()
	if not db or not econKey then return nil, nil, nil end
	local prices = tableValue(db.armoryMinPrices[econKey])
	if not prices then
		prices = {}
		db.armoryMinPrices[econKey] = prices
	end
	local meta = tableValue(db.armoryMeta[econKey])
	if not meta then
		meta = { lastScanAt = 0, isPartial = false, completeSeq = 0 }
		db.armoryMeta[econKey] = meta
	end
	local hist = tableValue(db.armoryVariantHist[econKey])
	if not hist then
		hist = {}
		db.armoryVariantHist[econKey] = hist
	end
	return prices, meta, hist
end

invalidateEconCache = function(econKey)
	if econKey then
		byBaseCache[econKey] = nil
		byBasePricesRef[econKey] = nil
		byBaseLoadSig[econKey] = nil
		byBaseCounts[econKey] = nil
		local fc = flatCache.byEcon[econKey]
		if fc then
			fc.pricesBuilt = false
		end
		if flatCache.lastEcon == econKey then
			flatCache.lastEcon = nil
			flatCache.lastFC = nil
		end
	end
end

---------------------------------------------------------------------------------------------------
-- Browse Scan Ingestion
---------------------------------------------------------------------------------------------------
function ArmoryDB.BeginScanSession(econKey)
	local econ = resolveEconKey(econKey)
	if not econ then return false end
	activeSessions[econ] = {
		minByKey = {},
		statsByKey = {},
		startedAt = nowTimestamp(),
		keyCount = 0,
	}
	return true
end

function ArmoryDB.IngestBrowseBatch(batchRows, econKey)
	local econ = resolveEconKey(econKey)
	local rows = tableValue(batchRows)
	if not econ or not rows then return 0 end

	local session = activeSessions[econ]
	local directPrices, directMeta, directHist, directSeq, directDay, directStats
	if not session then
		directPrices, directMeta, directHist = ensureEconTables(econ)
		if not directPrices then return 0 end
		directSeq = safeNumber(directMeta.completeSeq) or 0
		directDay = currentDayNum()
		directStats = {}
	end

	local ingested = 0
	local ladderInvalidated = false
	for i = 1, #rows do
		local row = tableValue(rows[i])
		if row then
			local itemKey = tableValue(row.itemKey)
			local itemID = safeNumber(row.itemID) or (itemKey and safeNumber(itemKey.itemID))
			local rawBuyout = safeNumber(row.buyoutAmount)
			local rawUnit = safeNumber(row.unitPrice)
			local isBidOnly = (rawBuyout == 0 and (not rawUnit or rawUnit <= 0))
			local minPrice = nil
			local unverifiedBrowse = false
			if not isBidOnly then
				minPrice = safeNumber(row.minPrice)
				if minPrice and minPrice > 0 then
					if rawBuyout == nil and (not rawUnit or rawUnit <= 0) then
						unverifiedBrowse = true
					end
				elseif rawBuyout and rawBuyout > 0 then
					minPrice = rawBuyout
				elseif rawUnit and rawUnit > 0 then
					minPrice = rawUnit
				end
			end
			local rowQuality = safeNumber(row.quality)
			if rowQuality == nil then
				rowQuality = detectLinkQualityHint(safeString(row.itemLink))
			end
			if itemID and itemID > 0 and minPrice and minPrice > 0 and isTrackableEquipment(itemID, rowQuality) then
				local ilvl = (itemKey and safeNumber(itemKey.itemLevel)) or safeNumber(row.itemLevel) or 0
				if ilvl > 0 then
					local baseIlvl = getBaseItemLevelFast(itemID)
					if not baseIlvl or ilvl == baseIlvl then
						ilvl = 0
					end
				end
				local suf = (itemKey and safeNumber(itemKey.itemSuffix, true))
					or safeNumber(row.itemSuffix, true)
					or safeNumber(row.suffixID, true)
					or 0
				if suf == 0 then
					local rowLink = safeString(row.itemLink)
					if rowLink and ns.ArmoryData and type(ns.ArmoryData.ResolveSuffixFromLink) == "function" then
						local _, _, linkSuf = ns.ArmoryData.ResolveSuffixFromLink(rowLink)
						if linkSuf and linkSuf ~= 0 then
							suf = linkSuf
						end
					end
				end

				local vKey = ArmoryDB.MakeKey(itemID, ilvl, suf)
				if vKey then
					local copper = math.floor(minPrice)
					local rawQty = safeNumber(row.totalQuantity)
					local qty = rawQty or 1
					local econLadders = ladderState.byEcon[econ]
					local cachedLadder = econLadders and econLadders[vKey] or nil
					if cachedLadder then
						local qtyInt = rawQty and math.floor(rawQty) or nil
						local minChanged = (copper ~= cachedLadder.minC)
						local countChanged = (qtyInt ~= nil) and (
							(not cachedLadder.capped and qtyInt ~= cachedLadder.totalCount)
							or (cachedLadder.capped and cachedLadder._browseCount ~= nil and qtyInt ~= cachedLadder._browseCount)
						)
						if minChanged or countChanged then
							if removeSessionLadder(econ, vKey) then
								ladderInvalidated = true
							end
						elseif cachedLadder.capped and qtyInt ~= nil then
							cachedLadder._browseCount = qtyInt
						end
					end
					if session then
						local prev = session.minByKey[vKey]
						if not prev then
							session.minByKey[vKey] = copper
							session.keyCount = (session.keyCount or 0) + 1
						elseif copper < prev then
							session.minByKey[vKey] = copper
						end
						local st = recordVariantSample(session.statsByKey, vKey, copper, qty, false)
						if st then
							if unverifiedBrowse and st.unverifiedBrowse == nil then
								st.unverifiedBrowse = true
							elseif not unverifiedBrowse then
								st.unverifiedBrowse = false
							end
						end
					else
						local oldC, oldSeq, oldDay = unpackEntry(directPrices[vKey])
						local finalCopper = copper
						if oldC and oldSeq == directSeq and oldDay == directDay then
							if oldC < finalCopper then
								finalCopper = oldC
							elseif unverifiedBrowse and finalCopper < oldC * 0.25 and directHist then
								local hRaw = directHist[vKey]
								if type(hRaw) == "string" then
									local dList = unpackVariantHistory(hRaw)
									local last = dList and dList[#dList]
									if last and last.day == directDay and ((last.flags or 0) % 2 == 1) and (last.secondC or 0) > 0 then
										finalCopper = oldC
									end
								end
							end
						end
						directPrices[vKey] = packEntry(finalCopper, directSeq, directDay)
						local st = recordVariantSample(directStats, vKey, copper, qty, false)
						if st then
							if unverifiedBrowse and st.unverifiedBrowse == nil then
								st.unverifiedBrowse = true
							elseif not unverifiedBrowse then
								st.unverifiedBrowse = false
							end
						end
					end
					ingested = ingested + 1
				end
			end
		end
	end

	if ladderInvalidated then
		bumpLadderEpoch(econ)
	end
	if not session and ingested > 0 then
		if directHist and directStats then
			for vKey, st in pairs(directStats) do
				mergeStatsIntoHist(directHist, vKey, st, st.minC, true, directDay)
			end
			bumpHistEpoch(econ)
		end
		bumpPricesEpoch(econ)
		invalidateEconCache(econ)
		fireOnChange(econ, "prices")
	end
	return ingested
end

local function scheduleDeferredPrune(econ)
	if not econ or sessionPruned[econ] or pruneActive[econ] then return end
	local timer = tableValue(_G.C_Timer)
	if not (timer and type(timer.After) == "function") then return end
	pruneActive[econ] = true
	local myPruneToken = pruneToken

	local function startPrune()
		if myPruneToken ~= pruneToken or sessionPruned[econ] then
			pruneActive[econ] = nil
			return
		end
		if inCombat() then
			pruneActive[econ] = nil
			return
		end
		local db = getDB()
		local prices = db and tableValue(db.armoryMinPrices[econ]) or nil
		local hist = db and tableValue(db.armoryVariantHist[econ]) or nil
		if not prices and not hist then
			sessionPruned[econ] = true
			pruneActive[econ] = nil
			return
		end
		local today = currentDayNum()
		local cutoffDay = today - DEFAULT_PRUNE_DAYS
		local histCutoff = today - VARIANT_HIST_PRUNE_DAYS
		local pricePruned = 0
		local histPruned = 0

		local function finishAllPrune()
			sessionPruned[econ] = true
			pruneActive[econ] = nil
			if pricePruned > 0 then
				bumpPricesEpoch(econ)
				invalidateEconCache(econ)
			end
			if histPruned > 0 then
				bumpHistEpoch(econ)
			end
			if pricePruned > 0 or histPruned > 0 then
				fireOnChange(econ, "prune")
			end
		end

		local function startHistPrune()
			if myPruneToken ~= pruneToken or sessionPruned[econ] then
				pruneActive[econ] = nil
				return
			end
			if inCombat() then
				pruneActive[econ] = nil
				return
			end
			if not hist or next(hist) == nil then
				finishAllPrune()
				return
			end

			local histCursor = nil
			local pendingHistDel = nil
			local ageBuckets = {}
			local survivingCount = 0

			local function startHistEvict()
				local toEvict = survivingCount - VARIANT_HIST_MAX_KEYS
				local evictAge = VARIANT_HIST_PRUNE_DAYS
				local evictIdx = 1

				local function stepHistEvict()
					if myPruneToken ~= pruneToken then
						pruneActive[econ] = nil
						return
					end
					if inCombat() then
						pruneActive[econ] = nil
						return
					end
					local profStop = _G.debugprofilestop
					local t0 = (type(profStop) == "function") and profStop() or 0
					local count = 0

					while count < PRUNE_CHUNK_SIZE and toEvict > 0 and evictAge >= 0 do
						local bucket = ageBuckets[evictAge]
						if not bucket or evictIdx > #bucket then
							evictAge = evictAge - 1
							evictIdx = 1
						else
							local k = bucket[evictIdx]
							evictIdx = evictIdx + 1
							if hist[k] ~= nil then
								hist[k] = nil
								toEvict = toEvict - 1
								histPruned = histPruned + 1
							end
							count = count + 1
							if type(profStop) == "function" and (profStop() - t0) >= REPLICATE_FRAME_BUDGET_MS then
								break
							end
						end
					end

					if toEvict <= 0 or evictAge < 0 then
						finishAllPrune()
						return
					end

					local t = tableValue(_G.C_Timer)
					if t and type(t.After) == "function" then
						t.After(0, stepHistEvict)
					else
						return stepHistEvict()
					end
				end

				stepHistEvict()
			end

			local function stepHistPrune()
				if myPruneToken ~= pruneToken then
					if pendingHistDel ~= nil then
						hist[pendingHistDel] = nil
						pendingHistDel = nil
					end
					pruneActive[econ] = nil
					return
				end
				if inCombat() then
					if pendingHistDel ~= nil then
						hist[pendingHistDel] = nil
						pendingHistDel = nil
					end
					pruneActive[econ] = nil
					return
				end
				local profStop = _G.debugprofilestop
				local t0 = (type(profStop) == "function") and profStop() or 0
				local count = 0

				while count < PRUNE_CHUNK_SIZE do
					if histCursor ~= nil and hist[histCursor] == nil then
						histCursor = nil
					end
					local k, raw = next(hist, histCursor)
					if pendingHistDel ~= nil then
						hist[pendingHistDel] = nil
						pendingHistDel = nil
					end
					if k == nil then
						if survivingCount > VARIANT_HIST_MAX_KEYS then
							local tEv = tableValue(_G.C_Timer)
							if tEv and type(tEv.After) == "function" then
								tEv.After(0, startHistEvict)
							else
								startHistEvict()
							end
							return
						end
						finishAllPrune()
						return
					end
					histCursor = k
					if raw ~= nil then
						local newRaw, changed, latestDay = pruneVariantHistoryEntry(raw, histCutoff)
						if newRaw == nil then
							pendingHistDel = k
							histPruned = histPruned + 1
						else
							if changed then
								hist[k] = newRaw
								histPruned = histPruned + 1
							end
							local age = today - latestDay
							if age < 0 then
								age = 0
							elseif age > VARIANT_HIST_PRUNE_DAYS then
								age = VARIANT_HIST_PRUNE_DAYS
							end
							local b = ageBuckets[age]
							if not b then
								b = {}
								ageBuckets[age] = b
							end
							b[#b + 1] = k
							survivingCount = survivingCount + 1
						end
					end
					count = count + 1
					if type(profStop) == "function" and (profStop() - t0) >= REPLICATE_FRAME_BUDGET_MS then
						break
					end
				end

				local t = tableValue(_G.C_Timer)
				if t and type(t.After) == "function" then
					t.After(0, stepHistPrune)
				else
					return stepHistPrune()
				end
			end

			stepHistPrune()
		end

		if not prices then
			startHistPrune()
			return
		end

		local priceCursor = nil
		local pendingPriceDel = nil

		local function stepPrune()
			if myPruneToken ~= pruneToken then
				if pendingPriceDel ~= nil then
					prices[pendingPriceDel] = nil
					pendingPriceDel = nil
				end
				pruneActive[econ] = nil
				return
			end
			if inCombat() then
				if pendingPriceDel ~= nil then
					prices[pendingPriceDel] = nil
					pendingPriceDel = nil
				end
				pruneActive[econ] = nil
				return
			end
			local profStop = _G.debugprofilestop
			local t0 = (type(profStop) == "function") and profStop() or 0
			local count = 0

			while count < PRUNE_CHUNK_SIZE do
				if priceCursor ~= nil and prices[priceCursor] == nil then
					priceCursor = nil
				end
				local k, raw = next(prices, priceCursor)
				if pendingPriceDel ~= nil then
					prices[pendingPriceDel] = nil
					pendingPriceDel = nil
				end
				if k == nil then
					if hist and next(hist) ~= nil then
						local tH = tableValue(_G.C_Timer)
						if tH and type(tH.After) == "function" then
							tH.After(0, startHistPrune)
						else
							startHistPrune()
						end
					else
						finishAllPrune()
					end
					return
				end
				priceCursor = k
				if raw ~= nil then
					local _, _, dayNum = unpackEntry(raw)
					if not dayNum or dayNum < cutoffDay then
						pendingPriceDel = k
						pricePruned = pricePruned + 1
					end
				end
				count = count + 1
				if type(profStop) == "function" and (profStop() - t0) >= REPLICATE_FRAME_BUDGET_MS then
					break
				end
			end

			local t = tableValue(_G.C_Timer)
			if t and type(t.After) == "function" then
				t.After(0, stepPrune)
			else
				return stepPrune()
			end
		end

		stepPrune()
	end

	timer.After(PRUNE_DELAY_SEC, startPrune)
end

local function writeCommitEntry(prices, vKey, copper, partial, nextSeq, dayNum)
	if type(copper) ~= "number" or copper <= 0 then return false end
	local finalCopper = math.floor(copper)
	if partial then
		local oldC, oldSeq, oldDay = unpackEntry(prices[vKey])
		if oldC and oldSeq == nextSeq and oldDay == dayNum and oldC < finalCopper then
			finalCopper = oldC
		end
	end
	prices[vKey] = packEntry(finalCopper, nextSeq, dayNum)
	return true
end

local function finalizeCommit(econ, meta, nowTs, partial, nextSeq, unresolvedCount, histMutated, laddersMutated)
	local unres = (unresolvedCount ~= nil) and math.max(0, math.floor(tonumber(unresolvedCount) or 0)) or 0
	local effPartial = (partial == true) or (unres > 0)
	meta.lastScanAt = nowTs
	meta.isPartial = effPartial
	if not effPartial then
		meta.completeSeq = nextSeq
	end
	if unresolvedCount ~= nil then
		meta.unresolvedCount = unres
	elseif not effPartial then
		meta.unresolvedCount = 0
	end
	bumpPricesEpoch(econ)
	if histMutated then
		bumpHistEpoch(econ)
	end
	if laddersMutated then
		bumpLadderEpoch(econ)
	end
	invalidateEconCache(econ)
	scheduleDeferredPrune(econ)
	fireOnChange(econ, "prices")
end

local function commitMinMap(econ, minByKey, isPartial, unresolvedCount, statsByKey, laddersByKey)
	commitToken = commitToken + 1
	rollbackActiveCommit()
	local prices, meta, hist = ensureEconTables(econ)
	if not prices then return 0 end

	local nowTs = nowTimestamp()
	local dayNum = currentDayNum(nowTs)
	local prevSeq = safeNumber(meta.completeSeq) or 0
	local highSeq = math.max(prevSeq, safeNumber(meta.highSeq) or 0)
	local unres = math.max(0, math.floor(tonumber(unresolvedCount) or 0))
	local partial = (isPartial == true) or (unres > 0)
	local nextSeq = partial and prevSeq or (highSeq + 1)
	if not partial then meta.highSeq = nextSeq end

	local written = 0
	local histMutated = false
	if minByKey then
		for vKey, copper in pairs(minByKey) do
			if writeCommitEntry(prices, vKey, copper, partial, nextSeq, dayNum) then
				if hist then
					mergeStatsIntoHist(hist, vKey, statsByKey and statsByKey[vKey] or nil, copper, partial, dayNum)
					histMutated = true
				end
				written = written + 1
			end
		end
	end

	if laddersByKey then
		commitReplicateLadders(econ, laddersByKey, (not partial), nowTs)
	end
	finalizeCommit(econ, meta, nowTs, partial, nextSeq, unresolvedCount, histMutated, false)
	return written
end

local function commitMinMapAsync(econ, minByKey, isPartial, sig, unresolvedCount, statsByKey, laddersByKey, isBrowse, totalHint)
	local unres = math.max(0, math.floor(tonumber(unresolvedCount) or 0))
	local partial = (isPartial == true) or (unres > 0)
	local timer = tableValue(_G.C_Timer)
	if not (timer and type(timer.After) == "function") then
		local w = commitMinMap(econ, minByKey, partial, unresolvedCount, statsByKey, laddersByKey)
		if not partial then lastReplicateSig = sig end
		return w
	end

	local prices, meta, hist = ensureEconTables(econ)
	if not prices then return 0 end

	local nowTs = nowTimestamp()
	local dayNum = currentDayNum(nowTs)
	local prevSeq = safeNumber(meta.completeSeq) or 0
	local highSeq = math.max(prevSeq, safeNumber(meta.highSeq) or 0)
	local nextSeq = partial and prevSeq or (highSeq + 1)
	if not partial then meta.highSeq = nextSeq end

	local totalCount = 0
	if type(totalHint) == "number" and totalHint > 0 then
		totalCount = math.floor(totalHint)
	elseif type(minByKey) == "table" then
		for _ in pairs(minByKey) do
			totalCount = totalCount + 1
		end
	end

	commitToken = commitToken + 1
	local myCommitToken = commitToken
	rollbackActiveCommit()
	local commitRec = {
		econ = econ,
		prices = prices,
		hist = hist,
		nextSeq = nextSeq,
		partial = partial,
		isBrowse = (isBrowse == true),
		doneCount = 0,
		totalCount = totalCount,
		prevEntries = (not partial) and {} or nil,
		prevHistEntries = (not partial) and {} or nil,
	}
	activeAsyncCommit = commitRec
	local cursor = nil
	local phase = minByKey and "prices" or (laddersByKey and "ladders" or "done")
	local ladderCursor = nil
	local histMutated = false
	local laddersMutated = false
	if phase == "ladders" then
		ensureLadderEcon(econ)
	end

	local function runStepBody()
		local profStop = _G.debugprofilestop
		local t0 = (type(profStop) == "function") and profStop() or 0
		local count = 0
		local wroteThisTick = 0
		local chunkCap = (commitRec.isBrowse and (commitRec.totalCount or 0) > BROWSE_COMMIT_CHUNK_SIZE) and BROWSE_COMMIT_CHUNK_SIZE or COMMIT_CHUNK_SIZE
		local budgetMs = commitRec.isBrowse and BROWSE_COMMIT_BUDGET_MS or (REPLICATE_FRAME_BUDGET_MS - 0.5)

		if phase == "prices" then
			while minByKey and count < chunkCap do
				local vKey, copper = next(minByKey, cursor)
				cursor = vKey
				if vKey == nil then
					commitRec.doneCount = commitRec.totalCount
					if activeAsyncCommit == commitRec then
						activeAsyncCommit = nil
					end
					if not partial and sig and ahOpen then
						lastReplicateSig = sig
					end
					if laddersByKey then
						phase = "ladders"
						ensureLadderEcon(econ)
						break
					else
						finalizeCommit(econ, meta, nowTs, partial, nextSeq, unresolvedCount, histMutated, laddersMutated)
						return true
					end
				end
				if commitRec and commitRec.prevEntries and commitRec.prevEntries[vKey] == nil then
					local oldRaw = prices[vKey]
					commitRec.prevEntries[vKey] = (oldRaw ~= nil) and oldRaw or false
				end
				if commitRec and hist and commitRec.prevHistEntries and commitRec.prevHistEntries[vKey] == nil then
					local oldHistRaw = hist[vKey]
					commitRec.prevHistEntries[vKey] = (oldHistRaw ~= nil) and oldHistRaw or false
				end
				if writeCommitEntry(prices, vKey, copper, partial, nextSeq, dayNum) then
					if hist then
						mergeStatsIntoHist(hist, vKey, statsByKey and statsByKey[vKey] or nil, copper, partial, dayNum)
						histMutated = true
					end
					wroteThisTick = wroteThisTick + 1
				end
				count = count + 1
				if type(profStop) == "function" and (profStop() - t0) >= budgetMs then
					break
				end
			end
			if count > 0 and phase == "prices" then
				commitRec.doneCount = commitRec.doneCount + count
			end

			if partial and wroteThisTick > 0 then
				bumpPricesEpoch(econ)
				bumpHistEpoch(econ)
				invalidateEconCache(econ)
			end
		end

		if phase == "ladders" then
			if type(profStop) ~= "function" or (profStop() - t0) < budgetMs then
				local lCount = 0
				while laddersByKey and lCount < chunkCap do
					local vKey, acc = next(laddersByKey, ladderCursor)
					ladderCursor = vKey
					if vKey == nil then
						finalizeCommit(econ, meta, nowTs, partial, nextSeq, unresolvedCount, histMutated, laddersMutated)
						return true
					end
					if acc and acc.rawPrices and #acc.rawPrices > 0 and (acc.totalCount or 0) >= 2 then
						local capped = partial or (acc.totalCount > SESSION_LADDER_MAX_RUNGS)
						if storeSessionLadder(econ, vKey, acc.rawPrices, acc.totalCount, not partial, capped, acc.maxScannedPrice, nowTs) then
							laddersMutated = true
						end
					end
					lCount = lCount + 1
					if type(profStop) == "function" and (profStop() - t0) >= budgetMs then
						break
					end
				end
			end
		end

		if phase == "done" then
			if activeAsyncCommit == commitRec then
				activeAsyncCommit = nil
			end
			if not partial and sig and ahOpen then
				lastReplicateSig = sig
			end
			finalizeCommit(econ, meta, nowTs, partial, nextSeq, unresolvedCount, histMutated, laddersMutated)
			return true
		end

		return false
	end

	local function stepCommit()
		if myCommitToken ~= commitToken then return end
		if inCombat() or resolveEconKey(nil) ~= econ then
			cancelAsyncWork()
			return
		end
		local okStep, done = pcall(runStepBody)
		if not okStep then
			if myCommitToken == commitToken then
				commitToken = commitToken + 1
				rollbackActiveCommit()
				fireOnChange(econ, "commit_error")
			end
			return
		end
		if done then return end
		if myCommitToken ~= commitToken then return end

		local t = tableValue(_G.C_Timer)
		if t and type(t.After) == "function" then
			t.After(0, stepCommit)
		else
			return stepCommit()
		end
	end

	timer.After(0, stepCommit)
end

function ArmoryDB.IsAsyncCommitActive()
	return activeAsyncCommit ~= nil
end

function ArmoryDB.GetAsyncCommitProgress()
	local ac = activeAsyncCommit
	if not ac then
		return false, 0, 0, 0, false
	end
	local tot = ac.totalCount or 0
	local done = ac.doneCount or 0
	local pct = 0
	if tot > 0 then
		pct = math.min(99, math.max(0, math.floor((done / tot) * 100 + 0.5)))
	end
	return true, pct, done, tot, (ac.isBrowse == true)
end

function ArmoryDB.FinishBrowseScan(econKey, isPartial, opts)
	local econ = resolveEconKey(econKey)
	if not econ then return 0 end
	local session = activeSessions[econ]
	activeSessions[econ] = nil
	local minByKey = session and session.minByKey or nil
	local statsByKey = session and session.statsByKey or nil
	local totalHint = session and session.keyCount or nil
	if type(opts) == "table" and opts.async == true and type(minByKey) == "table" then
		local timer = tableValue(_G.C_Timer)
		if timer and type(timer.After) == "function" then
			local n = 0
			for _ in pairs(minByKey) do
				n = n + 1
				if n > 250 then break end
			end
			if n > 250 then
				commitMinMapAsync(econ, minByKey, isPartial, nil, nil, statsByKey, nil, true, totalHint)
				return 0
			end
		end
	end
	return commitMinMap(econ, minByKey, isPartial, nil, statsByKey)
end

---------------------------------------------------------------------------------------------------
-- Replicate Row Ingestion & Passive Chunked Listener
---------------------------------------------------------------------------------------------------
local function ingestReplicateRowInternal(link, buyout, _owner, econKey, qualityHint, preVerifiedID)
	-- Intentionally drop _owner immediately (never read, compare, or persist sellers).
	local safeLink = safeString(link)
	local copper = safeNumber(buyout)
	if not safeLink or safeLink == "" or not copper or copper <= 0 then
		return false
	end

	local armoryData = ns.ArmoryData
	local itemID, ilvl, suf
	if armoryData and type(armoryData.ResolveSuffixFromLink) == "function" then
		itemID, ilvl, suf = armoryData.ResolveSuffixFromLink(safeLink)
	else
		itemID, ilvl, suf = parseLinkFallback(safeLink)
	end
	if not preVerifiedID then
		local effQuality = safeNumber(qualityHint)
		if effQuality == nil then
			effQuality = detectLinkQualityHint(safeLink)
		end
		if not itemID or itemID <= 0 or not isTrackableEquipment(itemID, effQuality) then
			return false
		end
	elseif not itemID or itemID <= 0 then
		itemID = preVerifiedID
	end

	local vKey = ArmoryDB.MakeKey(itemID, ilvl or 0, suf or 0)
	if not vKey then return false end
	copper = math.floor(copper)

	local econ = (activeReplicateEcon and activeReplicateEcon == econKey) and econKey or resolveEconKey(econKey)
	if not econ then return false end

	if activeReplicateMap and activeReplicateEcon == econ then
		local prev = activeReplicateMap[vKey]
		if not prev or copper < prev then
			activeReplicateMap[vKey] = copper
		end
		if activeReplicateStats then
			recordVariantSample(activeReplicateStats, vKey, copper, 1, true)
		end
		if ladderState.repActive then
			recordReplicateLadderPrice(ladderState.repActive, vKey, copper, 1)
		end
		return true
	end

	local prices, meta, hist = ensureEconTables(econ)
	if not prices then return false end
	local curSeq = safeNumber(meta.completeSeq) or 0
	local dayNum = currentDayNum()
	local oldC, oldSeq, oldDay = unpackEntry(prices[vKey])
	local finalCopper = copper
	if oldC and oldSeq == curSeq and oldDay == dayNum and oldC < finalCopper then
		finalCopper = oldC
	end
	prices[vKey] = packEntry(finalCopper, curSeq, dayNum)
	if hist then
		mergeVariantDayIntoHist(hist, vKey, dayNum, copper, 0, 0, 1, 0)
		bumpHistEpoch(econ)
	end
	bumpPricesEpoch(econ)
	invalidateEconCache(econ)
	return true
end

function ArmoryDB.IngestReplicateRow(link, buyout, _owner, econKey, qualityHint)
	return ingestReplicateRowInternal(link, buyout, _owner, econKey, qualityHint, nil)
end

local function cancelReplicateDrain()
	drainToken = drainToken + 1
	drainActive = false
	activeReplicateEcon = nil
	activeReplicateMap = nil
	activeReplicateStats = nil
	ladderState.repActive = nil
	stopPendingItemLoads()
end

local function hasRandomSuffixPool(itemID)
	local ad = tableValue(ns.ArmoryData)
	if not ad or type(ad.GetItemSuffixPool) ~= "function" then
		return true
	end
	local ok, pool = pcall(ad.GetItemSuffixPool, itemID)
	if not ok then
		return true
	end
	return pool ~= nil
end

local function recordDirectBasePrice(itemID, copper)
	local vKey = ArmoryDB.MakeKey(itemID, 0, 0)
	if not vKey or not activeReplicateMap then return false end
	copper = math.floor(copper)
	local prev = activeReplicateMap[vKey]
	if not prev or copper < prev then
		activeReplicateMap[vKey] = copper
	end
	if activeReplicateStats then
		recordVariantSample(activeReplicateStats, vKey, copper, 1, true)
	end
	if ladderState.repActive then
		recordReplicateLadderPrice(ladderState.repActive, vKey, copper, 1)
	end
	return true
end

local function computeReplicateSampleHash(cah, numItems)
	local getInfo = tableValue(cah) and readable(cah.GetReplicateItemInfo) and cah.GetReplicateItemInfo or nil
	if type(getInfo) ~= "function" then return "0" end
	local samples = math.min(numItems, 32)
	local parts = {}
	local p = 0
	local lastIdx = -1
	local denom = (samples > 1) and (samples - 1) or 1
	for i = 0, samples - 1 do
		local idx = math.floor((i * (numItems - 1)) / denom)
		if idx ~= lastIdx and idx >= 0 and idx < numItems then
			lastIdx = idx
			local ok, _, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, itemID = pcall(getInfo, idx)
			if ok then
				local iid = safeNumber(itemID) or 0
				local bp = safeNumber(buyout) or 0
				local cnt = safeNumber(count) or 0
				p = p + 1
				parts[p] = iid .. ":" .. bp .. ":" .. cnt
			end
		end
	end
	return table.concat(parts, ",")
end

local function startReplicateDrain()
	if inCombat() then return end
	local cah = tableValue(_G.C_AuctionHouse)
	if not cah then return end
	local getNum = readable(cah.GetNumReplicateItems) and cah.GetNumReplicateItems or nil
	local getInfo = readable(cah.GetReplicateItemInfo) and cah.GetReplicateItemInfo or nil
	local getLink = readable(cah.GetReplicateItemLink) and cah.GetReplicateItemLink or nil
	if type(getNum) ~= "function" or type(getInfo) ~= "function" or type(getLink) ~= "function" then
		return
	end

	local okN, rawNum = pcall(getNum)
	local numItems = okN and safeNumber(rawNum) or nil
	if not numItems or numItems <= 0 then return end
	numItems = math.floor(numItems)

	local econ = resolveEconKey(nil)
	if not econ then return end

	local sampleHash = computeReplicateSampleHash(cah, numItems)
	local sig = string.format("%s|%d|%d|%s", econ, ahSessionCounter, numItems, sampleHash)
	if sig == lastReplicateSig then
		return
	end
	if activeAsyncCommit and activeAsyncCommit.isBrowse == true then
		return
	end

	cancelAsyncWork()
	local myToken = drainToken
	drainActive = true
	activeReplicateEcon = econ
	activeReplicateMap = {}
	activeReplicateStats = {}
	ladderState.repActive = {}

	local idx = 0
	local pendingLinks = {}
	local requestedIDs = {}
	local pendingFinished = false
	local LOAD_DEADLINE_SEC = 5.0
	local linkKeyCache = {}
	local trackCache = {}
	local suffixCache = {}
	local repMap = activeReplicateMap
	local repStats = activeReplicateStats
	local repLadders = ladderState.repActive
	local adRef = ns.ArmoryData
	local resolveLinkFn = adRef and type(adRef.ResolveSuffixFromLink) == "function" and adRef.ResolveSuffixFromLink or nil
	local makeKeyFn = ArmoryDB.MakeKey
	local cItemRef = tableValue(_G.C_Item)
	local reqLoadFn = cItemRef and readable(cItemRef.RequestLoadItemDataByID) and cItemRef.RequestLoadItemDataByID or nil

	local function finalizeDrain(unresolvedCount)
		if pendingFinished or myToken ~= drainToken or not drainActive then return end
		pendingFinished = true
		local collected = activeReplicateMap
		local collectedStats = activeReplicateStats
		local collectedLadders = ladderState.repActive
		cancelReplicateDrain()
		local unres = math.max(0, math.floor(tonumber(unresolvedCount) or 0))
		if collected and next(collected) ~= nil then
			-- Replicate drain scanned the full AH (idx >= numItems); advance completeSeq &
			-- save lastReplicateSig without downgrading to partial-browse merge mode.
			commitMinMapAsync(econ, collected, false, sig, unres, collectedStats, collectedLadders)
		elseif unres == 0 and sig then
			lastReplicateSig = sig
		end
	end

	local function awaitPendingLinks()
		local timer = tableValue(_G.C_Timer)
		if not (timer and type(timer.After) == "function") then
			finalizeDrain(#pendingLinks)
			return
		end
		local getTimeFn = readable(_G.GetTime) and _G.GetTime or nil
		local startWait = (type(getTimeFn) == "function") and safeNumber(select(2, pcall(getTimeFn))) or nil
		local resolveQueued = false

		local function resolvePending(fromDeadline)
			if pendingFinished or myToken ~= drainToken or not drainActive then return end
			if inCombat() or resolveEconKey(nil) ~= econ then
				cancelReplicateDrain()
				return
			end
			local left = {}
			for i = 1, #pendingLinks do
				local entry = pendingLinks[i]
				local okL, rawLink = pcall(getLink, entry.idx)
				local safeLink = okL and safeString(rawLink) or nil
				if safeLink and safeLink ~= "" then
					ingestReplicateRowInternal(safeLink, entry.bp, nil, econ, entry.q, entry.iid)
				else
					left[#left + 1] = entry
				end
			end
			pendingLinks = left
			local nowT = (type(getTimeFn) == "function") and safeNumber(select(2, pcall(getTimeFn))) or nil
			local expired = (fromDeadline == true)
				or (nowT ~= nil and startWait ~= nil and (nowT - startWait) >= LOAD_DEADLINE_SEC)
			if #pendingLinks == 0 or expired then
				finalizeDrain(#pendingLinks)
			end
		end

		if replicateFrame and type(replicateFrame.RegisterEvent) == "function" then
			pcall(replicateFrame.RegisterEvent, replicateFrame, "GET_ITEM_INFO_RECEIVED")
			pendingItemLoadCb = function(itemID)
				if pendingFinished or myToken ~= drainToken or not drainActive then return end
				local id = safeNumber(itemID)
				if not id or not requestedIDs[math.floor(id)] then return end
				if resolveQueued then return end
				resolveQueued = true
				timer.After(0.2, function()
					resolveQueued = false
					resolvePending(false)
				end)
			end
		end
		timer.After(0.5, function() resolvePending(false) end)
		timer.After(LOAD_DEADLINE_SEC + 0.05, function() resolvePending(true) end)
	end

	local function step()
		if myToken ~= drainToken or not drainActive then return end
		if inCombat() or resolveEconKey(nil) ~= econ then
			cancelReplicateDrain()
			return
		end

		local profStop = _G.debugprofilestop
		local t0 = (type(profStop) == "function") and profStop() or 0
		local processedThisTick = 0
		local isSecVal = _G.issecretvalue
		local mfloor = math.floor
		local mceil = math.ceil

		while idx < numItems do
			local _, _, repCount, qualityID, _, _, _, _, _, buyout, _, _, _, _, _, _, itemID = getInfo(idx)
			local bp = (buyout ~= nil and (not isSecVal or not isSecVal(buyout)) and type(buyout) == "number" and buyout > 0) and buyout or nil
			local iid = (bp and itemID ~= nil and (not isSecVal or not isSecVal(itemID)) and type(itemID) == "number" and itemID > 0) and itemID or nil
			if iid then
				local cleanID = mfloor(iid)
				local cachedTrack = trackCache[cleanID]
				local trackable
				if cachedTrack ~= nil then
					trackable = cachedTrack
				else
					trackable = isTrackableEquipment(cleanID, qualityID)
					if qualityID == nil or (not isSecVal or not isSecVal(qualityID)) then
						trackCache[cleanID] = trackable
					end
				end
				if trackable then
					local qty = (repCount ~= nil and (not isSecVal or not isSecVal(repCount)) and type(repCount) == "number" and repCount > 1) and mfloor(repCount) or 1
					local unitBp = (qty > 1) and mceil(bp / qty) or mfloor(bp)
					local rawLink = getLink(idx)
					local safeLink = (rawLink ~= nil and (not isSecVal or not isSecVal(rawLink)) and type(rawLink) == "string" and rawLink ~= "") and rawLink or nil
					if safeLink then
						local vKey = linkKeyCache[safeLink]
						if vKey == nil then
							local lId, lIlvl, lSuf
							if resolveLinkFn then
								lId, lIlvl, lSuf = resolveLinkFn(safeLink)
							else
								lId, lIlvl, lSuf = parseLinkFallback(safeLink)
							end
							if not lId or lId <= 0 then
								lId = cleanID
							end
							vKey = makeKeyFn(lId, lIlvl or 0, lSuf or 0) or false
							linkKeyCache[safeLink] = vKey
						end
						if vKey then
							local prev = repMap[vKey]
							if not prev or unitBp < prev then
								repMap[vKey] = unitBp
							end
							recordVariantSample(repStats, vKey, unitBp, 1, true)
							recordReplicateLadderPrice(repLadders, vKey, unitBp, 1)
						end
					else
						local hasPool = suffixCache[cleanID]
						if hasPool == nil then
							hasPool = hasRandomSuffixPool(cleanID)
							suffixCache[cleanID] = hasPool
						end
						if hasPool then
							pendingLinks[#pendingLinks + 1] = { idx = idx, iid = cleanID, bp = unitBp, q = qualityID }
							if not requestedIDs[cleanID] then
								requestedIDs[cleanID] = true
								if type(reqLoadFn) == "function" then
									pcall(reqLoadFn, cleanID)
								end
							end
						else
							recordDirectBasePrice(cleanID, unitBp)
						end
					end
				end
			end

			idx = idx + 1
			processedThisTick = processedThisTick + 1

			if type(profStop) == "function" then
				if (profStop() - t0) >= (REPLICATE_FRAME_BUDGET_MS - 0.5) then
					break
				end
			elseif processedThisTick >= 200 then
				break
			end
		end

		if idx < numItems then
			local timer = tableValue(_G.C_Timer)
			if timer and type(timer.After) == "function" then
				timer.After(0, step)
			else
				return step()
			end
		elseif #pendingLinks > 0 then
			awaitPendingLinks()
		else
			finalizeDrain(0)
		end
	end

	local timer = tableValue(_G.C_Timer)
	if timer and type(timer.After) == "function" then
		timer.After(0, step)
	else
		step()
	end
end

local function handleItemSearchResultsUpdated(itemKey)
	if not ahOpen or inCombat() then return end
	local key = tableValue(itemKey)
	if not key then return end
	local itemID = safeNumber(key.itemID)
	if not itemID or itemID <= 0 then return end
	itemID = math.floor(itemID)
	if not isTrackableEquipment(itemID) then return end

	local cah = tableValue(_G.C_AuctionHouse)
	if not cah then return end
	local getNum = readable(cah.GetNumItemSearchResults) and cah.GetNumItemSearchResults or nil
	local getInfo = readable(cah.GetItemSearchResultInfo) and cah.GetItemSearchResultInfo or nil
	if type(getNum) ~= "function" or type(getInfo) ~= "function" then return end

	local okN, rawNum = pcall(getNum, key)
	local numResults = okN and safeNumber(rawNum) or nil
	if not numResults or numResults <= 0 then return end

	local econ = resolveEconKey(nil)
	if not econ then return end
	ensureLadderEcon(econ)

	local hasFullFn = readable(cah.HasFullItemSearchResults) and cah.HasFullItemSearchResults or nil
	local isFull = (type(hasFullFn) ~= "function") or (select(2, pcall(hasFullFn, key)) == true)

	local cap = math.min(math.floor(numResults), SINGLE_ITEM_DEPTH_CAP)
	local statsByKey = {}
	local laddersByKey = isFull and {} or nil
	local searchMaxScanned = 0
	local armoryData = ns.ArmoryData
	local resolveLinkFn = armoryData and type(armoryData.ResolveSuffixFromLink) == "function"
		and armoryData.ResolveSuffixFromLink or nil

	for i = 1, cap do
		local okR, rawInfo = pcall(getInfo, key, i)
		local info = okR and tableValue(rawInfo) or nil
		if info then
			local buyout = safeNumber(info.buyoutAmount)
			if buyout and buyout > 0 then
				local rk = tableValue(info.itemKey) or key
				local rItemID = safeNumber(rk.itemID) or itemID
				rItemID = math.floor(rItemID)
				if rItemID > 0 and (rItemID == itemID or isTrackableEquipment(rItemID)) then
					local rIlvl = safeNumber(rk.itemLevel) or 0
					if rIlvl > 0 then
						local baseIlvl = getBaseItemLevelFast(rItemID)
						if not baseIlvl or rIlvl == baseIlvl then
							rIlvl = 0
						end
					end
					local rSuf = safeNumber(rk.itemSuffix, true) or 0
					if rSuf == 0 then
						local rowLink = safeString(info.itemLink)
						if rowLink and resolveLinkFn then
							local _, _, linkSuf = resolveLinkFn(rowLink)
							if linkSuf and linkSuf ~= 0 then
								rSuf = linkSuf
							end
						end
					end
					local rowVKey = ArmoryDB.MakeKey(rItemID, rIlvl, rSuf)
					if rowVKey then
						local qty = math.max(1, math.floor(safeNumber(info.quantity) or 1))
						local unitBuyout = math.ceil(buyout / qty)
						if unitBuyout > searchMaxScanned then
							searchMaxScanned = unitBuyout
						end
						local isOwn = (info.containsOwnerItem == true) or (info.containsAccountItem == true)
						if not isOwn then
							recordVariantSample(statsByKey, rowVKey, unitBuyout, qty, true)
						end
						if laddersByKey then
							local acc = laddersByKey[rowVKey]
							if not acc then
								acc = { rawPrices = {}, totalCount = 0, nonOwnerCount = 0, maxScannedPrice = 0 }
								laddersByKey[rowVKey] = acc
							end
							acc.totalCount = acc.totalCount + qty
							if unitBuyout > acc.maxScannedPrice then
								acc.maxScannedPrice = unitBuyout
							end
							if not isOwn then
								acc.nonOwnerCount = acc.nonOwnerCount + qty
								local addN = math.min(qty, SESSION_LADDER_MAX_RUNGS)
								local rp = acc.rawPrices
								local rpLen = #rp
								for _ = 1, addN do
									rpLen = rpLen + 1
									rp[rpLen] = unitBuyout
								end
							end
						end
					end
				end
			end
		end
	end

	if next(statsByKey) == nil and (not laddersByKey or next(laddersByKey) == nil) then return end

	local prices, meta, hist = ensureEconTables(econ)
	if not prices or not hist then return end

	local nowTs = nowTimestamp()
	local dayNum = currentDayNum(nowTs)
	local curSeq = safeNumber(meta.completeSeq) or 0
	local histChanged = false
	local priceChanged = false
	local ladderChanged = false
	local isComplete = isFull and (numResults <= SINGLE_ITEM_DEPTH_CAP)

	for rowVKey, st in pairs(statsByKey) do
		local oldHistRaw = hist[rowVKey]
		local newHistRaw = mergeStatsIntoHist(hist, rowVKey, st, st.minC, true, dayNum)
		if newHistRaw ~= oldHistRaw then
			histChanged = true
		end

		local oldPriceRaw = prices[rowVKey]
		local oldC, oldSeq, oldDay = unpackEntry(oldPriceRaw)
		local oldSeqNum = oldSeq or 0
		local shouldUpdate = (not oldC)
			or (oldSeqNum < curSeq)
			or (oldSeqNum == curSeq and (oldDay ~= dayNum or st.minC < oldC))
			or (st.minC < oldC)
		if shouldUpdate then
			local writeSeq = (oldSeqNum > curSeq) and oldSeqNum or curSeq
			local writeDay = (oldSeqNum > curSeq and oldDay and oldDay > dayNum) and oldDay or dayNum
			local newPriceRaw = packEntry(st.minC, writeSeq, writeDay)
			if newPriceRaw ~= oldPriceRaw then
				prices[rowVKey] = newPriceRaw
				priceChanged = true
			end
		end

		if laddersByKey then
			local acc = laddersByKey[rowVKey]
			if acc and acc.nonOwnerCount > 0 then
				local maxP = math.max(acc.maxScannedPrice, searchMaxScanned)
				local capped = (not isComplete) or (acc.nonOwnerCount > SESSION_LADDER_MAX_RUNGS)
				if storeSessionLadder(econ, rowVKey, acc.rawPrices, acc.totalCount, isComplete, capped, maxP, nowTs) then
					ladderChanged = true
				end
			elseif acc then
				if removeSessionLadder(econ, rowVKey) then
					ladderChanged = true
				end
			end
		end
	end

	if laddersByKey then
		for rowVKey, acc in pairs(laddersByKey) do
			if not statsByKey[rowVKey] and acc and acc.nonOwnerCount == 0 then
				if removeSessionLadder(econ, rowVKey) then
					ladderChanged = true
				end
			end
		end
	end

	if priceChanged then
		invalidateEconCache(econ)
		bumpPricesEpoch(econ)
	end
	if histChanged then
		bumpHistEpoch(econ)
	end
	if ladderChanged then
		bumpLadderEpoch(econ)
	end
	if priceChanged then
		fireOnChange(econ, "prices")
	elseif ladderChanged then
		fireOnChange(econ, "ladder")
	elseif histChanged then
		fireOnChange(econ, "hist")
	end
end

function ArmoryDB.InstallPassiveReplicateListener()
	if replicateFrame then return true end
	if type(_G.CreateFrame) ~= "function" then return false end

	local ok, frame = pcall(_G.CreateFrame, "Frame")
	if not ok or not frame then return false end
	replicateFrame = frame

	pcall(frame.RegisterEvent, frame, "REPLICATE_ITEM_LIST_UPDATE")
	pcall(frame.RegisterEvent, frame, "ITEM_SEARCH_RESULTS_UPDATED")
	pcall(frame.RegisterEvent, frame, "AUCTION_HOUSE_CLOSED")
	pcall(frame.RegisterEvent, frame, "AUCTION_HOUSE_SHOW")
	pcall(frame.RegisterEvent, frame, "PLAYER_REGEN_DISABLED")

	frame:SetScript("OnEvent", function(_, event, arg1, arg2)
		if event == "AUCTION_HOUSE_SHOW" then
			ahOpen = true
			ahSessionCounter = ahSessionCounter + 1
			lastReplicateSig = nil
			ensureLadderEcon(resolveEconKey(nil))
		elseif event == "AUCTION_HOUSE_CLOSED" then
			ahOpen = false
			cancelReplicateDrain()
			ahSessionCounter = ahSessionCounter + 1
			lastReplicateSig = nil
		elseif event == "PLAYER_REGEN_DISABLED" then
			cancelAsyncWork()
		elseif event == "REPLICATE_ITEM_LIST_UPDATE" then
			startReplicateDrain()
		elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
			if ahOpen then
				handleItemSearchResultsUpdated(arg1)
			end
		elseif event == "GET_ITEM_INFO_RECEIVED" then
			local cb = pendingItemLoadCb
			if cb then cb(arg1, arg2) end
		end
	end)
	return true
end

---------------------------------------------------------------------------------------------------
-- Queries, Variant Grouping Cache & Pruning
---------------------------------------------------------------------------------------------------
local ensureBaseIndex

local function getCatalogLoadSig()
	local ad = ns.ArmoryData
	local bc = ns.BoECatalog
	return ((ad and type(ad.IsLoaded) == "function" and ad.IsLoaded() == true) and 1 or 0)
		+ ((bc and type(bc.IsLoaded) == "function" and bc.IsLoaded() == true) and 2 or 0)
end

local function getFlatEcon(econ, db)
	local fc = flatCache.byEcon[econ]
	if not fc then
		fc = {
			pricesRef = nil,
			pricesEpoch = -1,
			completeSeq = -1,
			loadSig = -1,
			pricesBuilt = false,
			priceC = {},
			priceLive = {},
			priceSeq = {},
			priceDay = {},
			histRef = nil,
			histEpoch = -1,
			histFlat = {},
			histFlatCount = {},
			histRecs = {},
			aliasMap = {},
		}
		flatCache.byEcon[econ] = fc
	end
	local prices = db and tableValue(db.armoryMinPrices[econ]) or nil
	local hist = db and tableValue(db.armoryVariantHist[econ]) or nil
	local curHistEpoch = flatCache.histEpochByEcon[econ] or flatCache.histInitEpoch
	if fc.histRef ~= hist or fc.histEpoch ~= curHistEpoch then
		fc.histRef = hist
		fc.histEpoch = curHistEpoch
		fc.histFlat = {}
		fc.histFlatCount = {}
		fc.histRecs = {}
	end
	if fc.pricesRef ~= prices then
		fc.pricesRef = prices
		fc.pricesBuilt = false
		fc.aliasMap = {}
	end
	return fc, prices, hist
end

local function ensurePriceFlat(econ, db)
	local loadSig = getCatalogLoadSig()
	local fc, prices = getFlatEcon(econ, db)
	if loadSig > 0 and prices and (flatCache.dedupedRefByEcon[econ] ~= prices or flatCache.dedupLoadSigByEcon[econ] ~= loadSig) then
		ArmoryDB.DeduplicateCanonicalKeys(econ)
		fc, prices = getFlatEcon(econ, db)
	end
	local meta = db and tableValue(db.armoryMeta[econ]) or nil
	local completeSeq = (meta and safeNumber(meta.completeSeq)) or 0
	local curPricesEpoch = pricesEpochByEcon[econ] or pricesInitEpoch
	if fc.pricesBuilt and fc.pricesRef == prices and fc.pricesEpoch == curPricesEpoch and fc.completeSeq == completeSeq and fc.loadSig == loadSig then
		return fc
	end
	local priceC = {}
	local priceLive = {}
	local priceSeq = {}
	local priceDay = {}
	local aliasMap = fc.aliasMap
	if prices then
		local mfloor = math.floor
		for vKey, raw in pairs(prices) do
			if type(raw) == "string" then
				local c1 = string.find(raw, ":", 1, true)
				if c1 then
					local c2 = string.find(raw, ":", c1 + 1, true)
					if c2 and not string.find(raw, ":", c2 + 1, true) then
						local cop = tonumber(string.sub(raw, 1, c1 - 1))
						local seq = tonumber(string.sub(raw, c1 + 1, c2 - 1))
						local day = tonumber(string.sub(raw, c2 + 1))
						if cop and cop >= 0 and seq and seq >= 0 and day then
							local isLive = (seq == completeSeq)
							priceC[vKey] = cop
							priceLive[vKey] = isLive
							priceSeq[vKey] = seq
							priceDay[vKey] = day
							-- Pre-populate canonical alias lookup on live reads if non-canonical key coexists
							local k1 = string.find(vKey, ":", 1, true)
							if k1 then
								local k2 = string.find(vKey, ":", k1 + 1, true)
								if k2 and not string.find(vKey, ":", k2 + 1, true) then
									local id = tonumber(string.sub(vKey, 1, k1 - 1))
									local ilvl = tonumber(string.sub(vKey, k1 + 1, k2 - 1))
									local suf = tonumber(string.sub(vKey, k2 + 1))
									if id and ilvl and ilvl > 0 and suf then
										local baseIlvl = getBaseItemLevelFast(id)
										if baseIlvl and ilvl == baseIlvl then
											local ck = (suf == 0) and tostring(mfloor(id)) or (mfloor(id) .. ":0:" .. mfloor(suf))
											aliasMap[vKey] = ck
											if not priceC[ck] or (isLive and not priceLive[ck])
												or (isLive == priceLive[ck] and (seq > priceSeq[ck] or (seq == priceSeq[ck] and cop < priceC[ck]))) then
												priceC[ck] = cop
												priceLive[ck] = isLive
												priceSeq[ck] = seq
												priceDay[ck] = day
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
	end
	fc.priceC = priceC
	fc.priceLive = priceLive
	fc.priceSeq = priceSeq
	fc.priceDay = priceDay
	fc.pricesRef = prices
	fc.pricesEpoch = curPricesEpoch
	fc.completeSeq = completeSeq
	fc.loadSig = loadSig
	fc.pricesBuilt = true
	flatCache.lastEcon = econ
	flatCache.lastFC = fc
	flatCache.lastPricesEpoch = curPricesEpoch
	flatCache.lastHistEpoch = flatCache.histEpochByEcon[econ] or flatCache.histInitEpoch
	flatCache.lastDB = db
	flatCache.lastCompleteSeq = completeSeq
	return fc
end

local function fastUnpackHistFlat(raw)
	if type(raw) ~= "string" then return nil, 0 end
	local len = #raw
	if len <= 3 or string.sub(raw, 1, 3) ~= "v1:" then return nil, 0 end
	local arr = {}
	local n = 0
	local pos = 4
	local prevDay = nil
	local sorted = true
	local mfloor = math.floor
	local sfind = string.find
	local ssub = string.sub
	while pos <= len do
		local semi = sfind(raw, ";", pos, true)
		local segEnd = semi and (semi - 1) or len
		if segEnd >= pos then
			local c1 = sfind(raw, ",", pos, true)
			if c1 and c1 <= segEnd then
				local c2 = sfind(raw, ",", c1 + 1, true)
				if c2 and c2 <= segEnd then
					local c3 = sfind(raw, ",", c2 + 1, true)
					if c3 and c3 <= segEnd then
						local c4 = sfind(raw, ",", c3 + 1, true)
						if c4 and c4 <= segEnd then
							local c5 = sfind(raw, ",", c4 + 1, true)
							local hasFlags = (c5 ~= nil and c5 <= segEnd)
							local dayN = tonumber(ssub(raw, pos, c1 - 1))
							local minN = tonumber(ssub(raw, c1 + 1, c2 - 1))
							local medN = tonumber(ssub(raw, c2 + 1, c3 - 1))
							local secN = tonumber(ssub(raw, c3 + 1, c4 - 1))
							local cntN = tonumber(ssub(raw, c4 + 1, hasFlags and (c5 - 1) or segEnd))
							local flgN = hasFlags and tonumber(ssub(raw, c5 + 1, segEnd)) or 0
							if dayN and minN and minN > 0 and medN and medN >= 0 and secN and secN >= 0 and cntN and cntN >= 0 and flgN and flgN >= 0 then
								local dVal = mfloor(dayN)
								if prevDay ~= nil and dVal < prevDay then
									sorted = false
								end
								prevDay = dVal
								local base = n * 6
								arr[base + 1] = dVal
								arr[base + 2] = mfloor(minN)
								arr[base + 3] = mfloor(medN)
								arr[base + 4] = mfloor(secN)
								arr[base + 5] = mfloor(cntN)
								arr[base + 6] = mfloor(flgN)
								n = n + 1
							end
						end
					end
				end
			end
		end
		if not semi then break end
		pos = semi + 1
	end
	if n == 0 then return nil, 0 end
	if not sorted and n > 1 then
		-- Rare out-of-order fallback: sort via unpackVariantHistory
		local days = unpackVariantHistory(raw)
		if not days then return nil, 0 end
		n = #days
		for i = 1, n do
			local d = days[i]
			local base = (i - 1) * 6
			arr[base + 1] = d.day
			arr[base + 2] = d.minC
			arr[base + 3] = d.medC
			arr[base + 4] = d.secondC
			arr[base + 5] = d.count
			arr[base + 6] = d.flags
		end
	end
	return arr, n
end

local function mergeTwoHistRaws(rawA, rawB)
	local dA = unpackVariantHistory(rawA)
	local dB = unpackVariantHistory(rawB)
	if not dA then return rawB end
	if not dB then return rawA end
	local byDay = {}
	for i = 1, #dA do
		local d = dA[i]
		byDay[d.day] = {
			day = d.day,
			minC = d.minC,
			medC = d.medC or 0,
			secondC = d.secondC or 0,
			count = d.count or 0,
			flags = d.flags or 0,
		}
	end
	for i = 1, #dB do
		local d = dB[i]
		local e = byDay[d.day]
		if not e then
			byDay[d.day] = {
				day = d.day,
				minC = d.minC,
				medC = d.medC or 0,
				secondC = d.secondC or 0,
				count = d.count or 0,
				flags = d.flags or 0,
			}
		else
			e.minC, e.medC, e.secondC, e.count, e.flags = computeMergedDayFields(
				e.minC, e.medC, e.secondC, e.count, e.flags,
				d.minC, d.medC or 0, d.secondC or 0, d.count or 0, d.flags or 0
			)
		end
	end
	local merged = {}
	local n = 0
	for _, entry in pairs(byDay) do
		n = n + 1
		merged[n] = entry
	end
	if n > 1 then
		table.sort(merged, function(a, b) return a.day < b.day end)
	end
	return packVariantHistory(merged)
end

function ArmoryDB.DeduplicateCanonicalKeys(econKey)
	local econ = resolveEconKey(econKey)
	if not econ then return 0, 0 end
	local db = getDB()
	if not db then return 0, 0 end
	local prices = tableValue(db.armoryMinPrices[econ])
	local hist = tableValue(db.armoryVariantHist[econ])
	local loadSig = getCatalogLoadSig()
	if not prices and not hist then
		flatCache.dedupedRefByEcon[econ] = prices
		flatCache.dedupLoadSigByEcon[econ] = loadSig
		return 0, 0
	end

	local fc = getFlatEcon(econ, db)
	local aliasMap = fc.aliasMap
	local collapsePairs = {}
	local nCollapse = 0
	local mfloor = math.floor

	if prices then
		for vKey in pairs(prices) do
			if type(vKey) == "string" and string.find(vKey, ":", 1, true) then
				local id, ilvl, suf = ArmoryDB.ParseKey(vKey)
				if id and suf ~= nil then
					local cleanID = mfloor(id)
					local cleanIlvl = ilvl and mfloor(ilvl) or 0
					local cleanSuf = mfloor(suf)
					local canonKey = (cleanSuf == 0) and tostring(cleanID) or (cleanID .. ":0:" .. cleanSuf)
					if vKey ~= canonKey then
						if cleanIlvl == 0 then
							-- Collapse legacy id:0:0 into bare id
							nCollapse = nCollapse + 1
							collapsePairs[nCollapse] = { vKey, canonKey }
						else
							local baseIlvl = getBaseItemLevelFast(cleanID)
							if (baseIlvl and cleanIlvl == baseIlvl) or prices[canonKey] ~= nil
								or (cleanSuf == 0 and prices[cleanID .. ":0:0"] ~= nil) then
								nCollapse = nCollapse + 1
								collapsePairs[nCollapse] = { vKey, canonKey }
							end
						end
					end
				end
			end
		end
	end

	local collapsedPrices = 0
	local collapsedHist = 0
	if nCollapse > 0 and prices then
		for i = 1, nCollapse do
			local pair = collapsePairs[i]
			local dupKey = pair[1]
			local canonKey = pair[2]
			local dupRaw = prices[dupKey]
			if dupRaw ~= nil then
				local canonRaw = prices[canonKey]
				if canonRaw == nil then
					prices[canonKey] = dupRaw
				else
					local oldC, oldSeq = unpackEntry(canonRaw)
					local newC, newSeq = unpackEntry(dupRaw)
					local takeNew = false
					if newC and not oldC then
						takeNew = true
					elseif newC and oldC then
						if (newSeq or 0) > (oldSeq or 0) then
							takeNew = true
						elseif (newSeq or 0) == (oldSeq or 0) and newC < oldC then
							takeNew = true
						end
					end
					if takeNew then
						prices[canonKey] = dupRaw
					end
				end
				prices[dupKey] = nil
				aliasMap[dupKey] = canonKey
				collapsedPrices = collapsedPrices + 1
			end
			if hist and hist[dupKey] ~= nil then
				if hist[canonKey] == nil then
					hist[canonKey] = hist[dupKey]
				else
					hist[canonKey] = mergeTwoHistRaws(hist[canonKey], hist[dupKey])
				end
				hist[dupKey] = nil
				collapsedHist = collapsedHist + 1
			end
		end
	end

	-- Also collapse any orphaned non-canonical keys in hist that weren't in prices
	if hist then
		local histCollapse = {}
		local nHC = 0
		for vKey in pairs(hist) do
			if type(vKey) == "string" and string.find(vKey, ":", 1, true) then
				local id, ilvl, suf = ArmoryDB.ParseKey(vKey)
				if id and suf ~= nil then
					local cleanID = mfloor(id)
					local cleanIlvl = ilvl and mfloor(ilvl) or 0
					local cleanSuf = mfloor(suf)
					local canonKey = (cleanSuf == 0) and tostring(cleanID) or (cleanID .. ":0:" .. cleanSuf)
					if vKey ~= canonKey then
						if cleanIlvl == 0 then
							nHC = nHC + 1
							histCollapse[nHC] = { vKey, canonKey }
						else
							local baseIlvl = getBaseItemLevelFast(cleanID)
							if (baseIlvl and cleanIlvl == baseIlvl) or hist[canonKey] ~= nil then
								nHC = nHC + 1
								histCollapse[nHC] = { vKey, canonKey }
							end
						end
					end
				end
			end
		end
		for i = 1, nHC do
			local pair = histCollapse[i]
			local dupKey = pair[1]
			local canonKey = pair[2]
			local dupRaw = hist[dupKey]
			if dupRaw ~= nil then
				if hist[canonKey] == nil then
					hist[canonKey] = dupRaw
				else
					hist[canonKey] = mergeTwoHistRaws(hist[canonKey], dupRaw)
				end
				hist[dupKey] = nil
				aliasMap[dupKey] = canonKey
				collapsedHist = collapsedHist + 1
			end
		end
	end

	flatCache.dedupedRefByEcon[econ] = prices
	flatCache.dedupLoadSigByEcon[econ] = loadSig

	if collapsedPrices > 0 then
		bumpPricesEpoch(econ)
		invalidateEconCache(econ)
	end
	if collapsedHist > 0 then
		bumpHistEpoch(econ)
	end
	return collapsedPrices, collapsedHist
end

local function getFastCachedFC(econKey)
	if econKey == nil or econKey ~= flatCache.lastEcon then return nil end
	if _G.issecretvalue or _G.issecrettable then return nil end
	local fc = flatCache.lastFC
	if not fc or not fc.pricesBuilt then return nil end
	local db = activeDB or _G.MerchantMasterDB
	if db ~= flatCache.lastDB then return nil end
	local meta = db and db.armoryMeta and db.armoryMeta[econKey]
	if ((meta and meta.completeSeq) or 0) ~= fc.completeSeq then return nil end
	if getCatalogLoadSig() ~= fc.loadSig then return nil end
	return fc
end

local function lookupPriceFlat(vKey, econ)
	local db = getDB()
	if not db then return nil, nil, nil, nil end
	local prices = tableValue(db.armoryMinPrices[econ])
	if not prices then return nil, nil, nil, nil end
	local fc = ensurePriceFlat(econ, db)
	local priceC = fc.priceC
	local c = priceC[vKey]
	if c ~= nil then
		return c, fc.priceLive[vKey], fc.priceSeq[vKey], fc.priceDay[vKey]
	end
	local alias = fc.aliasMap[vKey]
	if alias then
		c = priceC[alias]
		if c ~= nil then
			return c, fc.priceLive[alias], fc.priceSeq[alias], fc.priceDay[alias]
		end
	end
	local id, ilvl, suf = ArmoryDB.ParseKey(vKey)
	if id then
		local wantIlvl = normalizeItemLevel(id, ilvl or 0)
		local wantSuf = suf or 0
		local ck = (wantIlvl == 0 and wantSuf == 0) and tostring(id) or (id .. ":" .. wantIlvl .. ":" .. wantSuf)
		if ck ~= vKey then
			c = priceC[ck]
			if c ~= nil then
				return c, fc.priceLive[ck], fc.priceSeq[ck], fc.priceDay[ck]
			end
		end
		-- Fallback when non-zero ilvl differs or pre-catalog key exists in bucket
		local idx = ensureBaseIndex(econ)
		local bucket = idx and idx[id]
		if bucket then
			local exactBest = nil
			local fallbackBest = nil
			for i = 1, #bucket do
				local b = bucket[i]
				if b and (b.suffixID or 0) == wantSuf then
					if b.itemLevel == wantIlvl then
						exactBest = b
						break
					elseif not fallbackBest
						or (b.isLive and not fallbackBest.isLive)
						or (b.isLive == fallbackBest.isLive and b.price < fallbackBest.price) then
						fallbackBest = b
					end
				end
			end
			local best = exactBest or fallbackBest
			if best then
				return best.price, best.isLive, best.seenSeq, best.dayNum
			end
		end
	end
	return nil, nil, nil, nil
end

function ArmoryDB.GetPriceRaw(variantKey, econKey)
	if type(variantKey) == "string" then
		local ffc = getFastCachedFC(econKey)
		if ffc then
			local c = ffc.priceC[variantKey]
			if c ~= nil then
				return c, ffc.priceLive[variantKey], ffc.priceSeq[variantKey], ffc.priceDay[variantKey]
			end
			local alias = ffc.aliasMap[variantKey]
			if alias then
				c = ffc.priceC[alias]
				if c ~= nil then
					return c, ffc.priceLive[alias], ffc.priceSeq[alias], ffc.priceDay[alias]
				end
			end
		end
	end
	local vKey = safeString(variantKey)
	local econ = resolveEconKey(econKey)
	if not vKey or not econ then return nil, nil, nil, nil end
	return lookupPriceFlat(vKey, econ)
end

function ArmoryDB.GetPrice(variantKey, econKey)
	if type(variantKey) == "string" then
		local ffc = getFastCachedFC(econKey)
		if ffc then
			local c = ffc.priceC[variantKey]
			if c ~= nil then
				return c, ffc.priceLive[variantKey], ffc.priceSeq[variantKey], ffc.priceDay[variantKey]
			end
			local alias = ffc.aliasMap[variantKey]
			if alias then
				c = ffc.priceC[alias]
				if c ~= nil then
					return c, ffc.priceLive[alias], ffc.priceSeq[alias], ffc.priceDay[alias]
				end
			end
		end
	end
	local vKey = safeString(variantKey)
	local econ = resolveEconKey(econKey)
	if not vKey or not econ then return nil, nil, nil, nil end
	return lookupPriceFlat(vKey, econ)
end

ensureBaseIndex = function(econ)
	local db = getDB()
	local prices = db and tableValue(db.armoryMinPrices[econ]) or nil
	local loadSig = getCatalogLoadSig()
	if loadSig > 0 and prices and (flatCache.dedupedRefByEcon[econ] ~= prices or flatCache.dedupLoadSigByEcon[econ] ~= loadSig) then
		ArmoryDB.DeduplicateCanonicalKeys(econ)
		prices = db and tableValue(db.armoryMinPrices[econ]) or nil
	end
	local cached = byBaseCache[econ]
	if cached and byBasePricesRef[econ] == prices and byBaseLoadSig[econ] == loadSig then return cached end
	local idx = {}
	local meta = db and tableValue(db.armoryMeta[econ]) or nil
	local completeSeq = (meta and safeNumber(meta.completeSeq)) or 0
	if prices then
		local byCanon = {}
		local mfloor = math.floor
		for vKey, raw in pairs(prices) do
			if type(raw) == "string" then
				local c1 = string.find(raw, ":", 1, true)
				if c1 then
					local c2 = string.find(raw, ":", c1 + 1, true)
					if c2 and not string.find(raw, ":", c2 + 1, true) then
						local copper = tonumber(string.sub(raw, 1, c1 - 1))
						local seenSeq = tonumber(string.sub(raw, c1 + 1, c2 - 1))
						local dayNum = tonumber(string.sub(raw, c2 + 1))
						local id, ilvl, suf = ArmoryDB.ParseKey(vKey)
						if copper and copper >= 0 and seenSeq and seenSeq >= 0 and dayNum and id then
							local cleanID = mfloor(id)
							local cleanSuf = suf and mfloor(suf) or 0
							local canonIlvl = ilvl and mfloor(ilvl) or 0
							if canonIlvl > 0 then
								local baseIlvl = getBaseItemLevelFast(cleanID)
								if baseIlvl and canonIlvl == baseIlvl then
									canonIlvl = 0
								end
							end
							local canonKey = (canonIlvl == 0 and cleanSuf == 0) and tostring(cleanID)
								or (cleanID .. ":" .. canonIlvl .. ":" .. cleanSuf)
							local live = (seenSeq == completeSeq)
							local prev = byCanon[canonKey]
							if not prev then
								byCanon[canonKey] = {
									key = vKey,
									itemID = cleanID,
									itemLevel = canonIlvl,
									suffixID = cleanSuf,
									price = copper,
									isLive = live,
									seenSeq = seenSeq,
									dayNum = dayNum,
								}
							else
								local takeNew = false
								if live and not prev.isLive then
									takeNew = true
								elseif (not live) and (not prev.isLive) and (dayNum ~= (prev.dayNum or 0)) then
									takeNew = dayNum > (prev.dayNum or 0)
								elseif live == prev.isLive and copper < prev.price then
									takeNew = true
								end
								if takeNew then
									prev.key = vKey
									prev.price = copper
									prev.isLive = live
									prev.seenSeq = seenSeq
									prev.dayNum = dayNum
								end
							end
						end
					end
				end
			end
		end
		for _, row in pairs(byCanon) do
			local bucket = idx[row.itemID]
			if not bucket then
				bucket = {}
				idx[row.itemID] = bucket
			end
			bucket[#bucket + 1] = row
		end
		local uniqueI, totalV = 0, 0
		for _, bucket in pairs(idx) do
			uniqueI = uniqueI + 1
			totalV = totalV + #bucket
			if #bucket > 1 then
				table.sort(bucket, function(a, b)
					if a.price ~= b.price then return a.price < b.price end
					return a.key < b.key
				end)
			end
		end
		byBaseCounts[econ] = { uniqueItems = uniqueI, totalVariants = totalV }
	else
		byBaseCounts[econ] = { uniqueItems = 0, totalVariants = 0 }
	end
	byBaseCache[econ] = idx
	byBasePricesRef[econ] = prices
	byBaseLoadSig[econ] = loadSig
	return idx
end

function ArmoryDB.GetVariants(itemID, econKey)
	local id = safeNumber(itemID)
	local econ = resolveEconKey(econKey)
	if not id or id <= 0 or not econ then return {} end
	local idx = ensureBaseIndex(econ)
	return idx[math.floor(id)] or {}
end

function ArmoryDB.GetScanMetaLight(econKey)
	local econ = resolveEconKey(econKey)
	local out = {
		completeSeq = 0,
		lastScanAt = 0,
		isPartial = false,
		unresolvedCount = 0,
		uniqueItems = 0,
		totalVariants = 0,
		pricesEpoch = pricesInitEpoch,
		ladderEpoch = flatCache.ladderInitEpoch,
		histEpoch = flatCache.histInitEpoch,
	}
	if not econ then return out end
	out.pricesEpoch = pricesEpochByEcon[econ] or pricesInitEpoch
	out.ladderEpoch = flatCache.ladderEpochByEcon[econ] or flatCache.ladderInitEpoch
	out.histEpoch = flatCache.histEpochByEcon[econ] or flatCache.histInitEpoch
	local db = getDB()
	if not db then return out end
	local meta = tableValue(db.armoryMeta[econ])
	if meta then
		out.completeSeq = safeNumber(meta.completeSeq) or 0
		out.lastScanAt = safeNumber(meta.lastScanAt) or 0
		out.isPartial = (meta.isPartial == true)
		out.unresolvedCount = safeNumber(meta.unresolvedCount) or 0
		out.uniqueItems = safeNumber(meta.uniqueItems) or 0
		out.totalVariants = safeNumber(meta.totalVariants) or 0
	end
	return out
end

function ArmoryDB.GetScanMeta(econKey)
	local econ = resolveEconKey(econKey)
	local out = ArmoryDB.GetScanMetaLight(econKey)
	if not econ then return out end
	ensureBaseIndex(econ)
	local cachedCounts = byBaseCounts[econ]
	if cachedCounts then
		out.uniqueItems = cachedCounts.uniqueItems
		out.totalVariants = cachedCounts.totalVariants
	end
	return out
end

function ArmoryDB.GetRawPriceCursor(econKey)
	local econ = resolveEconKey(econKey)
	local epoch = econ and (pricesEpochByEcon[econ] or pricesInitEpoch) or pricesInitEpoch
	local cursor = {
		econKey = econ,
		prices = nil,
		keys = {},
		count = 0,
		index = 1,
		completeSeq = 0,
		pricesEpoch = epoch,
		done = true,
	}
	if not econ then return cursor end
	local db = getDB()
	if not db then return cursor end
	local meta = tableValue(db.armoryMeta[econ])
	if meta then
		cursor.completeSeq = safeNumber(meta.completeSeq) or 0
	end
	local prices = tableValue(db.armoryMinPrices[econ])
	if not prices then return cursor end
	local keys = cursor.keys
	local n = 0
	local isSec = _G.issecretvalue
	for vKey in pairs(prices) do
		if type(vKey) == "string" and (not isSec or not isSec(vKey)) then
			n = n + 1
			keys[n] = vKey
		end
	end
	cursor.prices = prices
	cursor.count = n
	cursor.done = (n == 0)
	return cursor
end

function ArmoryDB.GetStatsSummary(econKey)
	local econ = resolveEconKey(econKey)
	local summary = {
		totalVariants = 0,
		uniqueItems = 0,
		lastScanAt = 0,
		isPartial = false,
		completeSeq = 0,
	}
	if not econ then return summary end
	local db = getDB()
	if not db then return summary end
	local meta = tableValue(db.armoryMeta[econ])
	if meta then
		summary.lastScanAt = safeNumber(meta.lastScanAt) or 0
		summary.isPartial = (meta.isPartial == true)
		summary.completeSeq = safeNumber(meta.completeSeq) or 0
	end
	ensureBaseIndex(econ)
	local counts = byBaseCounts[econ]
	if counts then
		summary.totalVariants = counts.totalVariants
		summary.uniqueItems = counts.uniqueItems
	end
	return summary
end

local function lookupHistRaw(hist, vKey)
	local id, ilvl, suf = ArmoryDB.ParseKey(vKey)
	if id then
		local canonIlvl = normalizeItemLevel(id, ilvl or 0)
		local canonKey = ArmoryDB.MakeKey(id, canonIlvl, suf or 0)
		if canonKey and hist[canonKey] ~= nil then
			return hist[canonKey]
		end
		if hist[vKey] ~= nil then
			return hist[vKey]
		end
		if canonIlvl == 0 then
			local baseIlvl = getBaseItemLevelFast(id)
			if baseIlvl and baseIlvl > 0 then
				local rawBaseKey = string.format("%d:%d:%d", id, baseIlvl, suf or 0)
				if hist[rawBaseKey] ~= nil then
					return hist[rawBaseKey]
				end
			end
			if (suf or 0) == 0 then
				local zeroKey = string.format("%d:0:0", id)
				if hist[zeroKey] ~= nil then
					return hist[zeroKey]
				end
			end
		end
		return nil
	end
	return hist[vKey]
end

local function lookupMergedHistDays(hist, vKey)
	local id, ilvl, suf = ArmoryDB.ParseKey(vKey)
	if not id then
		return unpackVariantHistory(hist[vKey])
	end
	local wantSuf = suf or 0
	local canonIlvl = normalizeItemLevel(id, ilvl or 0)
	local canonKey = ArmoryDB.MakeKey(id, canonIlvl, wantSuf)

	local seenKeys = {}
	local rawList = {}
	local rawCount = 0
	local function addCandidate(k)
		if k and not seenKeys[k] then
			seenKeys[k] = true
			local raw = hist[k]
			if raw ~= nil then
				rawCount = rawCount + 1
				rawList[rawCount] = raw
			end
		end
	end

	addCandidate(canonKey)
	addCandidate(vKey)
	if canonIlvl == 0 then
		local baseIlvl = getBaseItemLevelFast(id)
		if baseIlvl and baseIlvl > 0 then
			addCandidate(string.format("%d:%d:%d", id, baseIlvl, wantSuf))
		end
		if wantSuf == 0 then
			addCandidate(string.format("%d:0:0", id))
		end
	end

	if rawCount == 0 then return nil end
	if rawCount == 1 then
		return unpackVariantHistory(rawList[1])
	end

	local byDay = {}
	for i = 1, rawCount do
		local dList = unpackVariantHistory(rawList[i])
		if dList then
			for j = 1, #dList do
				local d = dList[j]
				if d and d.day then
					local e = byDay[d.day]
					if not e then
						byDay[d.day] = {
							day = d.day,
							minC = d.minC,
							medC = d.medC,
							secondC = d.secondC,
							count = d.count,
							flags = d.flags,
							hasDepth = d.hasDepth,
						}
					else
						e.minC, e.medC, e.secondC, e.count, e.flags = computeMergedDayFields(
							e.minC, e.medC, e.secondC, e.count, e.flags,
							d.minC, d.medC, d.secondC, d.count, d.flags
						)
						e.hasDepth = (e.flags % 2 == 1)
					end
				end
			end
		end
	end

	local merged = {}
	local n = 0
	for _, entry in pairs(byDay) do
		n = n + 1
		merged[n] = entry
	end
	if n == 0 then return nil end
	if n > 1 then
		table.sort(merged, function(a, b) return a.day < b.day end)
	end
	if n > VARIANT_HIST_PRUNE_DAYS then
		local sliced = {}
		local startIdx = n - VARIANT_HIST_PRUNE_DAYS + 1
		local k = 0
		for i = startIdx, n do
			k = k + 1
			sliced[k] = merged[i]
		end
		return sliced
	end
	return merged
end

local function resolveSingleHistKey(fc, hist, vKey)
	if hist[vKey] ~= nil then return vKey end
	local alias = fc.aliasMap[vKey]
	if alias and hist[alias] ~= nil then return alias end
	local id, ilvl, suf = ArmoryDB.ParseKey(vKey)
	if id then
		local wantSuf = suf or 0
		local canonIlvl = normalizeItemLevel(id, ilvl or 0)
		local ck = (canonIlvl == 0 and wantSuf == 0) and tostring(id) or (id .. ":" .. canonIlvl .. ":" .. wantSuf)
		if ck ~= vKey and hist[ck] ~= nil then return ck end
		local baseCk = (wantSuf == 0) and tostring(id) or (id .. ":0:" .. wantSuf)
		if baseCk ~= vKey and baseCk ~= ck and hist[baseCk] ~= nil then return baseCk end
	end
	return nil
end

function ArmoryDB.GetVariantHistoryFlat(variantKey, econKey)
	if type(variantKey) == "string" then
		local ffc = getFastCachedFC(econKey)
		if ffc then
			local flat = ffc.histFlat[variantKey]
			if flat ~= nil then
				if flat == false then return nil, 0 end
				return flat, ffc.histFlatCount[variantKey]
			end
		end
	end
	local vKey = safeString(variantKey)
	local econ = resolveEconKey(econKey)
	if not vKey or vKey == "" or not econ then return nil, 0 end
	local db = getDB()
	if not db then return nil, 0 end
	local fc, prices, hist = getFlatEcon(econ, db)
	if not hist then return nil, 0 end
	local loadSig = getCatalogLoadSig()
	if loadSig > 0 and prices and (flatCache.dedupedRefByEcon[econ] ~= prices or flatCache.dedupLoadSigByEcon[econ] ~= loadSig) then
		ArmoryDB.DeduplicateCanonicalKeys(econ)
		fc, prices, hist = getFlatEcon(econ, db)
	end
	flatCache.lastEcon = econ
	flatCache.lastFC = fc
	flatCache.lastDB = db

	local flat = fc.histFlat[vKey]
	if flat ~= nil then
		if flat == false then return nil, 0 end
		return flat, fc.histFlatCount[vKey]
	end

	local directKey = resolveSingleHistKey(fc, hist, vKey)
	if directKey then
		local cached = fc.histFlat[directKey]
		if cached ~= nil then
			fc.histFlat[vKey] = cached
			local cnt = fc.histFlatCount[directKey] or 0
			fc.histFlatCount[vKey] = cnt
			if cached == false then return nil, 0 end
			return cached, cnt
		end
		local arr, cnt = fastUnpackHistFlat(hist[directKey])
		if arr and cnt > 0 then
			fc.histFlat[directKey] = arr
			fc.histFlatCount[directKey] = cnt
			if vKey ~= directKey then
				fc.histFlat[vKey] = arr
				fc.histFlatCount[vKey] = cnt
			end
			return arr, cnt
		end
	end

	if loadSig > 0 and flatCache.dedupedRefByEcon[econ] == prices and flatCache.dedupLoadSigByEcon[econ] == loadSig then
		fc.histFlat[vKey] = false
		fc.histFlatCount[vKey] = 0
		return nil, 0
	end

	local days = lookupMergedHistDays(hist, vKey)
	if not days or #days == 0 then
		fc.histFlat[vKey] = false
		fc.histFlatCount[vKey] = 0
		return nil, 0
	end
	local n = #days
	local arr = {}
	for i = 1, n do
		local d = days[i]
		local base = (i - 1) * 6
		arr[base + 1] = d.day
		arr[base + 2] = d.minC
		arr[base + 3] = d.medC or 0
		arr[base + 4] = d.secondC or 0
		arr[base + 5] = d.count or 0
		arr[base + 6] = d.flags or 0
	end
	fc.histFlat[vKey] = arr
	fc.histFlatCount[vKey] = n
	return arr, n
end

function ArmoryDB.GetVariantHistory(variantKey, econKey)
	if type(variantKey) == "string" then
		local ffc = getFastCachedFC(econKey)
		if ffc then
			local rec = ffc.histRecs[variantKey]
			if rec ~= nil then
				if rec == false then return nil end
				return rec
			end
		end
	end
	local vKey = safeString(variantKey)
	local econ = resolveEconKey(econKey)
	if not vKey or vKey == "" or not econ then return nil end
	local db = getDB()
	if not db then return nil end
	local fc, prices, hist = getFlatEcon(econ, db)
	if not hist then return nil end
	local loadSig = getCatalogLoadSig()
	if loadSig > 0 and prices and (flatCache.dedupedRefByEcon[econ] ~= prices or flatCache.dedupLoadSigByEcon[econ] ~= loadSig) then
		ArmoryDB.DeduplicateCanonicalKeys(econ)
		fc, prices, hist = getFlatEcon(econ, db)
	end
	flatCache.lastEcon = econ
	flatCache.lastFC = fc
	flatCache.lastDB = db

	local rec = fc.histRecs[vKey]
	if rec ~= nil then
		if rec == false then return nil end
		return rec
	end

	local directKey = resolveSingleHistKey(fc, hist, vKey)
	if directKey then
		local dRec = fc.histRecs[directKey]
		if dRec ~= nil then
			fc.histRecs[vKey] = dRec
			if dRec == false then return nil end
			return dRec
		end
		-- Fast path: if only directKey exists and no alias candidate is present in hist, skip seenKeys/rawList alloc
		local hasMulti = false
		local id, ilvl, suf = ArmoryDB.ParseKey(directKey)
		if id then
			local wantSuf = suf or 0
			local canonIlvl = normalizeItemLevel(id, ilvl or 0)
			local ck = (canonIlvl == 0 and wantSuf == 0) and tostring(id) or (id .. ":" .. canonIlvl .. ":" .. wantSuf)
			if ck ~= directKey and hist[ck] ~= nil then
				hasMulti = true
			elseif canonIlvl == 0 then
				local baseIlvl = getBaseItemLevelFast(id)
				if baseIlvl and baseIlvl > 0 then
					local bk = id .. ":" .. baseIlvl .. ":" .. wantSuf
					if bk ~= directKey and hist[bk] ~= nil then
						hasMulti = true
					end
				end
				if not hasMulti and wantSuf == 0 then
					local zk = id .. ":0:0"
					if zk ~= directKey and hist[zk] ~= nil then
						hasMulti = true
					end
				end
			end
		end
		if not hasMulti then
			local days = unpackVariantHistory(hist[directKey])
			if days and #days > 0 then
				local out = {
					days = days,
					latest = days[#days],
					dayCount = #days,
				}
				fc.histRecs[directKey] = out
				if vKey ~= directKey then
					fc.histRecs[vKey] = out
				end
				return out
			end
			fc.histRecs[directKey] = false
			if vKey ~= directKey then
				fc.histRecs[vKey] = false
			end
			return nil
		end
	else
		if loadSig > 0 and flatCache.dedupedRefByEcon[econ] == prices and flatCache.dedupLoadSigByEcon[econ] == loadSig then
			fc.histRecs[vKey] = false
			return nil
		end
	end

	local days = lookupMergedHistDays(hist, vKey)
	if not days or #days == 0 then
		fc.histRecs[vKey] = false
		return nil
	end
	local out = {
		days = days,
		latest = days[#days],
		dayCount = #days,
	}
	fc.histRecs[vKey] = out
	return out
end

function ArmoryDB.GetVariantLiveStatsRaw(variantKey, econKey)
	if type(variantKey) == "string" then
		local ffc = getFastCachedFC(econKey)
		if ffc then
			local price = ffc.priceC[variantKey]
			local lk = variantKey
			if price == nil then
				local alias = ffc.aliasMap[variantKey]
				if alias then
					price = ffc.priceC[alias]
					lk = alias
				end
			end
			if price ~= nil then
				local isLive = ffc.priceLive[lk]
				local seenSeq = ffc.priceSeq[lk]
				local priceDay = ffc.priceDay[lk]
				local arr = ffc.histFlat[variantKey]
				if arr ~= nil then
					if arr ~= false then
						local cnt = ffc.histFlatCount[variantKey]
						if cnt > 0 then
							local base = (cnt - 1) * 6
							if arr[base + 1] == priceDay then
								local flg = arr[base + 6] or 0
								return price, arr[base + 3] or 0, arr[base + 4] or 0, arr[base + 5] or 1,
									priceDay, isLive, (flg % 2 == 1), seenSeq
							end
						end
					end
					return price, 0, 0, 1, priceDay, isLive, false, seenSeq
				end
			end
		end
	end
	local vKey = safeString(variantKey)
	local econ = resolveEconKey(econKey)
	if not vKey or vKey == "" or not econ then return nil end
	local price, isLive, seenSeq, priceDay = lookupPriceFlat(vKey, econ)
	if not price then return nil end
	local arr, cnt = ArmoryDB.GetVariantHistoryFlat(vKey, econ)
	if arr and cnt > 0 then
		local base = (cnt - 1) * 6
		if arr[base + 1] == priceDay then
			local flg = arr[base + 6] or 0
			return price, arr[base + 3] or 0, arr[base + 4] or 0, arr[base + 5] or 1,
				priceDay, isLive, (flg % 2 == 1), seenSeq
		end
	end
	return price, 0, 0, 1, priceDay, isLive, false, seenSeq
end

function ArmoryDB.GetVariantLiveStats(variantKey, econKey)
	if type(variantKey) == "string" then
		local ffc = getFastCachedFC(econKey)
		if ffc then
			local price = ffc.priceC[variantKey]
			local lk = variantKey
			if price == nil then
				local alias = ffc.aliasMap[variantKey]
				if alias then
					price = ffc.priceC[alias]
					lk = alias
				end
			end
			if price ~= nil then
				local isLive = ffc.priceLive[lk]
				local priceDay = ffc.priceDay[lk]
				local arr = ffc.histFlat[variantKey]
				if arr ~= nil then
					if arr ~= false then
						local cnt = ffc.histFlatCount[variantKey]
						if cnt > 0 then
							local base = (cnt - 1) * 6
							if arr[base + 1] == priceDay then
								local flg = arr[base + 6] or 0
								return {
									minC = price,
									medC = arr[base + 3] or 0,
									secondC = arr[base + 4] or 0,
									count = arr[base + 5] or 1,
									dayNum = priceDay,
									isLive = isLive,
									hasDepth = (flg % 2 == 1),
									flags = flg,
								}
							end
						end
					end
					return {
						minC = price,
						medC = 0,
						secondC = 0,
						count = 1,
						dayNum = priceDay,
						isLive = isLive,
						hasDepth = false,
						flags = 0,
					}
				end
			end
		end
	end
	local vKey = safeString(variantKey)
	local econ = resolveEconKey(econKey)
	if not vKey or vKey == "" or not econ then return nil end
	local price, isLive, _, priceDay = lookupPriceFlat(vKey, econ)
	if not price then return nil end

	local arr, cnt = ArmoryDB.GetVariantHistoryFlat(vKey, econ)
	if arr and cnt > 0 then
		local base = (cnt - 1) * 6
		if arr[base + 1] == priceDay then
			local flg = arr[base + 6] or 0
			return {
				minC = price,
				medC = arr[base + 3] or 0,
				secondC = arr[base + 4] or 0,
				count = arr[base + 5] or 1,
				dayNum = priceDay,
				isLive = isLive,
				hasDepth = (flg % 2 == 1),
				flags = flg,
			}
		end
	end
	return {
		minC = price,
		medC = 0,
		secondC = 0,
		count = 1,
		dayNum = priceDay,
		isLive = isLive,
		hasDepth = false,
		flags = 0,
	}
end

function ArmoryDB.GetAllVariantHistory(econKey)
	local econ = resolveEconKey(econKey)
	if not econ then return nil end
	local db = getDB()
	if not db then return nil end
	return tableValue(db.armoryVariantHist[econ])
end

function ArmoryDB.PruneStale(econKey, maxAgeDays, histMaxKeysOverride)
	local econ = resolveEconKey(econKey)
	if not econ then return 0, 0 end
	local db = getDB()
	if not db then return 0, 0 end
	local prices = tableValue(db.armoryMinPrices[econ])
	local hist = tableValue(db.armoryVariantHist[econ])
	if not prices and not hist then return 0, 0 end

	local priceAge = safeNumber(maxAgeDays) or DEFAULT_PRUNE_DAYS
	local histAge = math.max(priceAge, VARIANT_HIST_PRUNE_DAYS)
	local overrideN = safeNumber(histMaxKeysOverride)
	local maxHistKeys = (overrideN and overrideN > 0) and math.floor(overrideN) or VARIANT_HIST_MAX_KEYS
	local today = currentDayNum()
	local priceCutoff = today - priceAge
	local histCutoff = today - histAge

	local pricePruned = 0
	if prices then
		for vKey, raw in pairs(prices) do
			local _, _, dayNum = unpackEntry(raw)
			if not dayNum or dayNum < priceCutoff then
				prices[vKey] = nil
				pricePruned = pricePruned + 1
			end
		end
	end

	local histPruned = 0
	if hist then
		local maxBucket = math.min(math.floor(histAge), 365)
		if maxBucket < VARIANT_HIST_PRUNE_DAYS then
			maxBucket = VARIANT_HIST_PRUNE_DAYS
		end
		local ageBuckets = {}
		local survivingCount = 0
		for vKey, raw in pairs(hist) do
			local newRaw, changed, latestDay = pruneVariantHistoryEntry(raw, histCutoff)
			if newRaw == nil then
				hist[vKey] = nil
				histPruned = histPruned + 1
			else
				if changed then
					hist[vKey] = newRaw
					histPruned = histPruned + 1
				end
				local age = today - latestDay
				if age < 0 then
					age = 0
				elseif age > maxBucket then
					age = maxBucket
				end
				local b = ageBuckets[age]
				if not b then
					b = {}
					ageBuckets[age] = b
				end
				b[#b + 1] = vKey
				survivingCount = survivingCount + 1
			end
		end

		if survivingCount > maxHistKeys then
			local toEvict = survivingCount - maxHistKeys
			for age = maxBucket, 0, -1 do
				local b = ageBuckets[age]
				if b then
					for i = 1, #b do
						if toEvict <= 0 then break end
						local k = b[i]
						if hist[k] ~= nil then
							hist[k] = nil
							toEvict = toEvict - 1
							histPruned = histPruned + 1
						end
					end
					if toEvict <= 0 then break end
				end
			end
		end
	end

	if pricePruned > 0 then
		bumpPricesEpoch(econ)
		invalidateEconCache(econ)
	end
	if histPruned > 0 then
		bumpHistEpoch(econ)
	end
	return pricePruned, histPruned
end

---------------------------------------------------------------------------------------------------
-- Wishlist & Change Listeners
---------------------------------------------------------------------------------------------------
function ArmoryDB.IsWishlisted(key, charKey)
	local k = safeString(key)
	if not k or k == "" then return false end
	local db = getDB()
	if not db then return false end
	local ck = resolveCharKey(charKey)
	local wl = tableValue(db.armoryWishlist[ck])
	return (wl and wl[k] == true) and true or false
end

function ArmoryDB.ToggleWishlist(key, charKey)
	local k = safeString(key)
	if not k or k == "" then return false end
	local db = getDB()
	if not db then return false end
	local ck = resolveCharKey(charKey)
	local wl = tableValue(db.armoryWishlist[ck])
	if not wl then
		wl = {}
		db.armoryWishlist[ck] = wl
	end
	local added
	if wl[k] then
		wl[k] = nil
		added = false
	else
		wl[k] = true
		added = true
	end
	fireOnChange("wishlist")
	return added
end

function ArmoryDB.ClearWishlist(charKey)
	local db = getDB()
	if not db then return false end
	local ck = resolveCharKey(charKey)
	db.armoryWishlist[ck] = {}
	fireOnChange("wishlist")
	return true
end

function ArmoryDB.GetWishlist(charKey)
	local out = {}
	local db = getDB()
	if not db then return out end
	local ck = resolveCharKey(charKey)
	local wl = tableValue(db.armoryWishlist[ck])
	if wl then
		for k, v in pairs(wl) do
			if v == true then
				out[k] = true
			end
		end
	end
	return out
end

function ArmoryDB.PackForSave(dbArg)
	local db = tableValue(dbArg) or tableValue(activeDB) or tableValue(_G.MerchantMasterDB)
	if not db then return 0 end
	if activeAsyncCommit ~= nil then
		commitToken = commitToken + 1
		rollbackActiveCommit()
	end
	if db.armoryMinPricesBlob ~= nil or db.armoryVariantHistBlob ~= nil then
		unpackBlobsIntoDB(db)
	end
	local totalChunks = 0
	local function packField(srcKey, blobKey, chunkSize)
		local root = tableValue(db[srcKey])
		if not root then return end
		local blobRoot = tableValue(db[blobKey]) or {}
		local wrote = false
		for econ, tbl in pairs(root) do
			if type(econ) == "string" and type(tbl) == "table" then
				local chunks, rem = packStringMapToBlob(tbl, chunkSize)
				if chunks then
					blobRoot[econ] = chunks
					totalChunks = totalChunks + #chunks
					wrote = true
					root[econ] = rem
				end
			end
		end
		if wrote or next(blobRoot) ~= nil then
			db[blobKey] = blobRoot
		end
		if next(root) == nil then
			db[srcKey] = nil
		end
	end
	packField("armoryMinPrices", "armoryMinPricesBlob", BLOB_PRICE_CHUNK)
	packField("armoryVariantHist", "armoryVariantHistBlob", BLOB_HIST_CHUNK)
	return totalChunks
end

function ArmoryDB.RegisterOnChange(fn)
	if type(fn) ~= "function" then return nil end
	for i = 1, #changeListeners do
		if changeListeners[i] == fn then
			return function()
				for j = 1, #changeListeners do
					if changeListeners[j] == fn then
						table.remove(changeListeners, j)
						break
					end
				end
			end
		end
	end
	changeListeners[#changeListeners + 1] = fn
	return function()
		for j = 1, #changeListeners do
			if changeListeners[j] == fn then
				table.remove(changeListeners, j)
				break
			end
		end
	end
end
