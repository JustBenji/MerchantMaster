local _, ns = ...

local M = {}
ns.RealmMarketModel = M

local SEGMENTS = {
	{ key = "all", label = "All Realm" },
	{ key = "equipment", label = "Equipment", isCraftedSeg = true },
	{ key = "consumables", label = "Consumables", isCraftedSeg = true },
	{ key = "bags", label = "Bags", isCraftedSeg = true },
	{ key = "herbs", label = "Herbs" },
	{ key = "ores", label = "Ores & Bars", isMixedCraftSeg = true },
	{ key = "enchanting", label = "Enchanting" },
}

local SEG_LABELS = {}
local SEG_META = {}
for _, seg in ipairs(SEGMENTS) do
	SEG_LABELS[seg.key] = seg.label
	SEG_META[seg.key] = seg
end

local VIEWS = {
	{ key = "studio", label = "1: Studio" },
	{ key = "cycle", label = "2: Cycle & Flow" },
	{ key = "compare", label = "3: Compare" },
	{ key = "deck", label = "4: 2x2 Deck" },
	{ key = "inversion", label = "5: Shortages" },
}

local ZOOMS = {
	{ key = "24h", label = "24h", hours = 24 },
	{ key = "7d", label = "7d", hours = 168 },
	{ key = "30d", label = "30d", hours = 720 },
}

local MAX_SLICE_POINTS = 168

M.SEGMENTS = SEGMENTS
M.SEG_LABELS = SEG_LABELS
M.VIEWS = VIEWS
M.ZOOMS = ZOOMS

local cachedFallback = nil
local cachedFallbackEcon = nil
local cachedDataRef = nil
local sliceCache = {}
local compareCache = {}
local cycleCache = {}
local shortLabelCache = {}
local longLabelCache = {}
local hourOfDayCache = {}
local dateCacheCount = 0

local HOUR_STRINGS = {}
for h = 0, 23 do
	HOUR_STRINGS[h] = string.format("%02d:00", h)
end

local function wipeTable(t)
	for k in pairs(t) do t[k] = nil end
end

local function isSecret(v)
	return (_G.issecretvalue and _G.issecretvalue(v) and true)
		or (type(v) == "table" and _G.issecrettable and _G.issecrettable(v) and true)
		or false
end

local function finiteNum(v, default)
	if isSecret(v) then return default end
	local n = tonumber(v)
	if n == nil or n ~= n or n == math.huge or n == -math.huge then
		return default
	end
	return n
end

local function isPlaceholderEcon(s)
	if type(s) ~= "string" or s == "" or isSecret(s) then return true end
	local lo = s:lower()
	return lo == "auto" or lo == "tsm_alt" or lo == "region"
end

local function canonicalizeEconKey(ek)
	if isPlaceholderEcon(ek) then return nil end
	local parsed = type(ns.snapshotParsed) == "table" and not isSecret(ns.snapshotParsed) and ns.snapshotParsed or nil
	if parsed and parsed[ek] ~= nil then return ek end
	local raw = type(ns.snapshotRaw) == "table" and not isSecret(ns.snapshotRaw) and ns.snapshotRaw or nil
	if raw and raw[ek] ~= nil then return ek end
	local db = type(_G.MerchantMasterDB) == "table" and not isSecret(_G.MerchantMasterDB) and _G.MerchantMasterDB or nil
	local ahPrices = db and type(db.ahPrices) == "table" and not isSecret(db.ahPrices) and db.ahPrices or nil
	if ahPrices and ahPrices[ek] ~= nil then return ek end
	local want = ek:lower()
	if parsed then
		for k in pairs(parsed) do
			if type(k) == "string" and not isSecret(k) and k:lower() == want then return k end
		end
	end
	if raw then
		for k in pairs(raw) do
			if type(k) == "string" and not isSecret(k) and k:lower() == want then return k end
		end
	end
	if ahPrices then
		for k in pairs(ahPrices) do
			if type(k) == "string" and not isSecret(k) and k:lower() == want then return k end
		end
	end
	return ek
end

local function resolveRealmEconKey(econOverride)
	local req = econOverride
	if isSecret(req) then
		req = nil
	elseif type(req) == "string" and isPlaceholderEcon(req) then
		req = nil
	end
	if type(ns.ResolveEconKey) == "function" then
		local ok, ek = pcall(ns.ResolveEconKey, req)
		if ok and not isPlaceholderEcon(ek) then
			return canonicalizeEconKey(ek)
		end
	end
	if type(req) == "string" and not isPlaceholderEcon(req) then
		return canonicalizeEconKey(req)
	end
	if type(ns.GetCurrentEconomyKey) == "function" then
		local ok, ek = pcall(ns.GetCurrentEconomyKey)
		if ok and not isPlaceholderEcon(ek) then
			return canonicalizeEconKey(ek)
		end
	end
	if type(ns.CurrentEconomyInfo) == "function" then
		local ok, info = pcall(ns.CurrentEconomyInfo)
		if ok and type(info) == "table" and not isSecret(info) and not isPlaceholderEcon(info.effectiveKey) then
			return canonicalizeEconKey(info.effectiveKey)
		end
	end
	if type(ns.DetectActiveEconomy) == "function" then
		local ok, ek = pcall(ns.DetectActiveEconomy)
		if ok and not isPlaceholderEcon(ek) then
			return canonicalizeEconKey(ek)
		end
	end
	return "default"
end

local function trimDateCaches()
	if dateCacheCount > 4096 then
		wipeTable(shortLabelCache)
		wipeTable(longLabelCache)
		wipeTable(hourOfDayCache)
		dateCacheCount = 0
	end
end

local function resolveClockSpec(tzSpec)
	if type(tzSpec) == "string" then
		local low = tzSpec:lower()
		if low == "utc" or low == "gmt" then return true, 0 end
		return false, nil
	elseif type(tzSpec) == "table" then
		local off = finiteNum(tzSpec.tzOffsetMin, nil)
		if off ~= nil then
			return true, off
		end
		if type(tzSpec.tz) == "string" then
			local low = tzSpec.tz:lower()
			if low == "utc" or low == "gmt" then return true, 0 end
		end
	end
	return false, nil
end

local function clockCacheKey(t, useUtc, offsetMin)
	if useUtc then
		local off = offsetMin or 0
		return "u" .. tostring(off) .. ":" .. tostring(math.floor((t + off * 60) / 3600))
	end
	return "L:" .. tostring(math.floor(t / 900))
end

local function formatDate(fmt, ts)
	local fn = _G.date or (os and os.date)
	if type(fn) ~= "function" then return tostring(ts or "") end
	local ok, res = pcall(fn, fmt, tonumber(ts) or 0)
	return (ok and type(res) == "string") and res or tostring(ts or "")
end

local function getHourOfDay(ts, tzSpec)
	local t = finiteNum(ts, nil)
	if not t or t <= 0 then return nil end
	local useUtc, offsetMin = resolveClockSpec(tzSpec)
	local ck = clockCacheKey(t, useUtc, offsetMin)
	local cached = hourOfDayCache[ck]
	if cached ~= nil then return cached end
	trimDateCaches()
	local hr = nil
	local pricing = ns.Pricing
	if type(pricing) == "table" and type(pricing.ResolveDowHour) == "function" then
		local ok, _, resolvedHr = pcall(pricing.ResolveDowHour, t, tzSpec)
		if ok then hr = finiteNum(resolvedHr, nil) end
	end
	if hr == nil then
		if useUtc then
			hr = finiteNum(formatDate("!%H", t + ((offsetMin or 0) * 60)), nil)
		else
			hr = finiteNum(formatDate("%H", t), nil)
		end
	end
	if hr ~= nil then
		hourOfDayCache[ck] = hr
		dateCacheCount = dateCacheCount + 1
	end
	return hr
end

function M.FormatHourLabel(ts, longSpan, tzSpec)
	local t = finiteNum(ts, nil)
	if not t or t <= 0 then return "" end
	local useUtc, offsetMin = resolveClockSpec(tzSpec)
	local ck = clockCacheKey(t, useUtc, offsetMin)
	local effTs = useUtc and (t + ((offsetMin or 0) * 60)) or t
	if longSpan then
		local cached = longLabelCache[ck]
		if cached then return cached end
		trimDateCaches()
		local res = formatDate(useUtc and "!%m/%d %H:00" or "%m/%d %H:00", effTs)
		longLabelCache[ck] = res
		dateCacheCount = dateCacheCount + 1
		return res
	end
	local cached = shortLabelCache[ck]
	if cached then return cached end
	trimDateCaches()
	local res = formatDate(useUtc and "!%a %H:00" or "%a %H:00", effTs)
	shortLabelCache[ck] = res
	dateCacheCount = dateCacheCount + 1
	return res
end

local function evalMacroChunk(chunkStr)
	if type(chunkStr) ~= "string" or chunkStr == "" or isSecret(chunkStr) then return nil end
	if string.byte(chunkStr, 1) == 27 then return nil end
	local pricing = ns.Pricing
	local pureEval = type(pricing) == "table" and (pricing.EvalSnapshotLuaTable or pricing.evalSnapshotLuaTable) or nil
	if type(pureEval) == "function" then
		local okE, resE = pcall(pureEval, chunkStr, { maxBytes = 2097152, maxEntries = 200000 })
		if okE and type(resE) == "table" and type(resE.d) == "table" and type(resE.ts) == "table" then
			return resE
		end
	end
	local fn = nil
	if type(setfenv) == "function" and type(loadstring) == "function" then
		fn = loadstring(chunkStr)
		if not fn then return nil end
		local okEnv = pcall(setfenv, fn, {})
		if not okEnv then return nil end
	elseif type(load) == "function" then
		local env = {}
		local okLoad, compiled = pcall(load, chunkStr, "macro", "t", env)
		if not okLoad or type(compiled) ~= "function" then return nil end
		if type(getfenv) == "function" then
			local okG, curEnv = pcall(getfenv, compiled)
			if not okG or curEnv ~= env then return nil end
		end
		fn = compiled
	else
		return nil
	end
	local ok, res = pcall(fn)
	if ok and type(res) == "table" and type(res.d) == "table" and type(res.ts) == "table" then
		return res
	end
	return nil
end

local function tsGridMatches(tsA, tsB)
	if type(tsA) ~= "table" or type(tsB) ~= "table" then return false end
	local nA, nB = #tsA, #tsB
	if nA ~= nB then return false end
	if nA == 0 then return true end
	local a1, b1 = finiteNum(tsA[1], nil), finiteNum(tsB[1], nil)
	local aN, bN = finiteNum(tsA[nA], nil), finiteNum(tsB[nB], nil)
	if a1 == nil or b1 == nil or aN == nil or bN == nil then return false end
	if a1 ~= b1 or aN ~= bN then return false end
	if nA >= 3 then
		local mid = math.floor((nA + 1) * 0.5)
		local aM, bM = finiteNum(tsA[mid], nil), finiteNum(tsB[mid], nil)
		if aM == nil or bM == nil or aM ~= bM then return false end
	end
	return true
end

local function mergeMacroTables(parsedList)
	if #parsedList == 0 then return nil end
	if #parsedList == 1 then return parsedList[1] end
	local first = parsedList[1]
	local segsOut = {}
	local segSeen = {}
	local function addSegs(list)
		if type(list) ~= "table" then return end
		for i = 1, #list do
			local sk = list[i]
			if type(sk) == "string" and sk ~= "" and not segSeen[sk] then
				segSeen[sk] = true
				segsOut[#segsOut + 1] = sk
			end
		end
	end
	addSegs(type(first.segs) == "table" and first.segs or { "all" })
	local base = {
		v = finiteNum(first.v, 3),
		updatedAt = finiteNum(first.updatedAt, 0),
		latestTs = finiteNum(first.latestTs, 0),
		windowDays = finiteNum(first.windowDays, 30),
		tz = (type(first.tz) == "string" and first.tz ~= "") and first.tz or nil,
		tzOffsetMin = finiteNum(first.tzOffsetMin, nil),
		ts = first.ts,
		segs = segsOut,
		d = {},
	}
	for k, v in pairs(first.d) do base.d[k] = v end
	for idx = 2, #parsedList do
		local nextTbl = parsedList[idx]
		if type(nextTbl) == "table" and tsGridMatches(base.ts, nextTbl.ts) then
			local nv = finiteNum(nextTbl.v, 3)
			if nv > base.v then base.v = nv end
			local nu = finiteNum(nextTbl.updatedAt, 0)
			if nu > base.updatedAt then base.updatedAt = nu end
			local nl = finiteNum(nextTbl.latestTs, 0)
			if nl > base.latestTs then base.latestTs = nl end
			local nw = finiteNum(nextTbl.windowDays, 0)
			if nw > base.windowDays then base.windowDays = nw end
			if base.tz == nil and type(nextTbl.tz) == "string" and nextTbl.tz ~= "" then base.tz = nextTbl.tz end
			if base.tzOffsetMin == nil then
				local noff = finiteNum(nextTbl.tzOffsetMin, nil)
				if noff ~= nil then base.tzOffsetMin = noff end
			end
			addSegs(nextTbl.segs)
			for k, v in pairs(nextTbl.d or {}) do
				base.d[k] = v
			end
		end
	end
	if #base.segs == 0 then
		base.segs[1] = "all"
	end
	return base
end

function M.InvalidateCache()
	cachedFallback = nil
	cachedFallbackEcon = nil
	cachedDataRef = nil
	wipeTable(sliceCache)
	wipeTable(compareCache)
	wipeTable(cycleCache)
	if type(ns.snapshotRaw) == "table" then
		for _, raw in pairs(ns.snapshotRaw) do
			if type(raw) == "table" then
				raw.macroParsed = nil
			end
		end
	end
end

local function attachMetaTz(tbl, rawBucket)
	local meta = (type(rawBucket) == "table" and type(rawBucket.meta) == "table") and rawBucket.meta or nil
	if not meta or type(tbl) ~= "table" then return false end
	local changed = false
	if tbl.tz == nil and type(meta.tz) == "string" and meta.tz ~= "" then
		tbl.tz = meta.tz
		changed = true
	end
	if tbl.tzOffsetMin == nil then
		local off = finiteNum(meta.tzOffsetMin, nil)
		if off ~= nil then
			tbl.tzOffsetMin = off
			changed = true
		end
	end
	return changed
end

function M.GetData(econOverride)
	local pricing = ns.Pricing
	local suppressed = ns.IsLocalSnapshotSuppressed and ns.IsLocalSnapshotSuppressed()
	if not suppressed and pricing and pricing.GetMacroChunks then
		local chunkReq = econOverride
		if isSecret(chunkReq) or (type(chunkReq) == "string" and isPlaceholderEcon(chunkReq)) then
			chunkReq = nil
		elseif type(chunkReq) == "string" then
			chunkReq = canonicalizeEconKey(chunkReq)
		end
		local chunks, econKey, rawBucket = pricing.GetMacroChunks(chunkReq)
		if rawBucket and type(rawBucket.macroParsed) == "table" and not rawBucket.macroParsed.isFallback then
			if attachMetaTz(rawBucket.macroParsed, rawBucket) then
				wipeTable(sliceCache)
				wipeTable(compareCache)
				wipeTable(cycleCache)
			end
			return rawBucket.macroParsed, econKey
		end
		if type(chunks) == "table" and #chunks > 0 then
			local list = {}
			for i = 1, #chunks do
				local parsed = evalMacroChunk(chunks[i])
				if parsed then list[#list + 1] = parsed end
			end
			local merged = mergeMacroTables(list)
			if merged then
				attachMetaTz(merged, rawBucket)
				if rawBucket then rawBucket.macroParsed = merged end
				return merged, econKey
			end
		end
	end
	local econ = resolveRealmEconKey(econOverride)
	if cachedFallback and cachedFallbackEcon == econ then
		return cachedFallback, econ
	end
	if ns.BuildLiveMacroFallback then
		local fb = ns.BuildLiveMacroFallback(econ)
		if type(fb) == "table" then
			cachedFallback = fb
			cachedFallbackEcon = econ
			return fb, econ
		end
	end
	return nil, econ
end

local function unpackCur(cur)
	cur = type(cur) == "table" and cur or {}
	return {
		idx = finiteNum(cur.idx10, 1000) / 10,
		pZH = finiteNum(cur.pZH100, 0) / 100,
		pZ7 = finiteNum(cur.pZ7100, 0) / 100,
		pReg = type(cur.pReg) == "string" and cur.pReg or "Normal",
		lots = math.max(0, finiteNum(cur.lots, 0)),
		sZH = finiteNum(cur.sZH100, 0) / 100,
		sZ7 = finiteNum(cur.sZ7100, 0) / 100,
		sReg = type(cur.sReg) == "string" and cur.sReg or "Normal",
		vel = math.max(0, finiteNum(cur.vel, 0)),
		vZH = finiteNum(cur.vZH100, 0) / 100,
		vReg = type(cur.vReg) == "string" and cur.vReg or "Normal",
		act = math.max(0, finiteNum(cur.act, 0)),
		mood = finiteNum(cur.mood1000, 0) / 1000,
		mLbl = type(cur.mLbl) == "string" and cur.mLbl or "Balanced",
		mov = math.max(0, finiteNum(cur.mov, 0)),
	}
end

local function computeCompatMood(idx, bLo, bHi, lots, lLo, lHi, newQ, sold, canc, exp, kappa)
	local idxN = finiteNum(idx, 100)
	local pLo = math.max(1, finiteNum(bLo, idxN))
	local pHi = math.max(pLo, finiteNum(bHi, pLo))
	local pMid = math.sqrt(pLo * pHi)
	local sp = 0.5 * math.log(pHi / pLo)
	if sp < 0.03 then sp = 0.03 end
	local zp = math.max(-4, math.min(4, math.log(math.max(1, finiteNum(idx, pMid)) / pMid) / sp))

	local qLo = math.max(1, math.max(0, finiteNum(lLo, 0)) + 1)
	local qHi = math.max(qLo, math.max(0, finiteNum(lHi, 0)) + 1)
	local qMid = math.sqrt(qLo * qHi)
	local ss = 0.5 * math.log(qHi / qLo)
	if ss < 0.14 then ss = 0.14 end
	local curLots = math.max(0, finiteNum(lots, 0))
	local zs = math.max(-4, math.min(4, math.log((curLots + 1) / qMid) / ss))

	local nq = math.max(0, finiteNum(newQ, 0))
	local so = math.max(0, finiteNum(sold, 0))
	local ca = math.max(0, finiteNum(canc, 0))
	local ex = math.max(0, finiteNum(exp, 0))
	local tot = nq + so + ca + ex
	local kVal = math.max(1, finiteNum(kappa, 10))
	local netDrain = tot > 0 and (((so + ca + ex) - nq) / (tot + kVal)) or 0
	local x = (zp - zs + 0.5 * netDrain) / 2.5
	local e2x = math.exp(2 * x)
	return finiteNum((e2x - 1) / (e2x + 1), 0)
end

local function compatMoodLabel(mood)
	local m = finiteNum(mood, 0)
	if m <= -0.15 then return "Buyer's Market" end
	if m >= 0.15 then return "Seller's Market" end
	return "Balanced"
end

local function isFallbackSegEmpty(data, segData)
	if type(segData) ~= "table" then return true end
	if segData.isEmpty == true then return true end
	if data and data.isFallback == true then
		local cnt = finiteNum(segData.cur and segData.cur.itemCount, 0)
		if cnt <= 0 then return true end
	end
	return false
end

local function computeCompatKappa(segData, n)
	if type(segData) ~= "table" or not n or n <= 0 then return 10.0 end
	local newQArr = segData.newQ or {}
	local soldArr = segData.sold or {}
	local cancArr = segData.canc or {}
	local expArr = segData.exp or {}
	local flowSum, flowCnt = 0, 0
	for i = 1, n do
		local fv = math.max(0, finiteNum(newQArr[i], 0))
			+ math.max(0, finiteNum(soldArr[i], 0))
			+ math.max(0, finiteNum(cancArr[i], 0))
			+ math.max(0, finiteNum(expArr[i], 0))
		if fv > 0 then
			flowSum = flowSum + fv
			flowCnt = flowCnt + 1
		end
	end
	return math.max(10.0, flowCnt > 0 and (0.1 * (flowSum / flowCnt)) or 10.0)
end

local function computeLatestCompatMood(segData, n, kappa)
	if type(segData) ~= "table" or not n or n <= 0 then return 0, "Balanced" end
	local idx10Arr = type(segData.idx10) == "table" and segData.idx10 or nil
	local rawLastIdx = idx10Arr and finiteNum(idx10Arr[n], 1000) or 1000
	local idxV = rawLastIdx / 10
	local bLoV = ((segData.bLo10 and finiteNum(segData.bLo10[n], nil)) or rawLastIdx) / 10
	local bHiV = ((segData.bHi10 and finiteNum(segData.bHi10[n], nil)) or rawLastIdx) / 10
	local lotsV = math.max(0, (segData.lots and finiteNum(segData.lots[n], 0)) or 0)
	local lLoV = math.max(0, (segData.lLo and finiteNum(segData.lLo[n], lotsV)) or lotsV)
	local lHiV = math.max(0, (segData.lHi and finiteNum(segData.lHi[n], lotsV)) or lotsV)
	local nqV = math.max(0, (segData.newQ and finiteNum(segData.newQ[n], 0)) or 0)
	local soV = math.max(0, (segData.sold and finiteNum(segData.sold[n], 0)) or 0)
	local caV = math.max(0, (segData.canc and finiteNum(segData.canc[n], 0)) or 0)
	local exV = math.max(0, (segData.exp and finiteNum(segData.exp[n], 0)) or 0)
	local kVal = kappa or computeCompatKappa(segData, n)
	local mood = computeCompatMood(idxV, bLoV, bHiV, lotsV, lLoV, lHiV, nqV, soV, caV, exV, kVal)
	return mood, compatMoodLabel(mood)
end

local function applyLatestCompatMood(cur, data, segData, n, kappa)
	if type(cur) ~= "table" or type(data) ~= "table" or type(segData) ~= "table" then return cur end
	if finiteNum(data.v, 3) <= 3 and not (data.isFallback == true) and (n or 0) > 0 then
		cur.mood, cur.mLbl = computeLatestCompatMood(segData, n, kappa)
	end
	return cur
end
M.ApplyLatestCompatMood = applyLatestCompatMood

function M.PlainMoodText(moodNum, rawLabel)
	local n = finiteNum(moodNum, nil)
	if n ~= nil then
		if n <= -0.15 then return "Good to Buy" end
		if n >= 0.15 then return "Good to Sell" end
		return "Balanced"
	end
	local s = tostring(rawLabel or ""):lower()
	if s:find("buyer") or s:find("flood") or s:find("cheap") or s:find("buy") then return "Good to Buy" end
	if s:find("seller") or s:find("drain") or s:find("spike") or s:find("sell") then return "Good to Sell" end
	return "Balanced"
end

function M.FormatInt(v)
	local shared = ns._uiHelpers and ns._uiHelpers.formatInt
	if type(shared) == "function" then
		return shared(v)
	end
	local n = math.floor(finiteNum(v, 0) + 0.5)
	local neg = n < 0
	if neg then n = -n end
	local s = string.format("%.0f", n)
	local len = #s
	if len <= 3 then
		return neg and ("-" .. s) or s
	end
	local rem = len % 3
	local out
	if rem == 0 then
		out = s:gsub("(%d%d%d)", "%1,"):sub(1, -2)
	else
		out = s:sub(1, rem) .. s:sub(rem + 1):gsub("(%d%d%d)", ",%1")
	end
	return neg and ("-" .. out) or out
end

local function makeUniqueDayKey(seenKeys, ts, seqIdx)
	local baseKey = tostring(ts)
	if not seenKeys[baseKey] then
		seenKeys[baseKey] = true
		return baseKey
	end
	local uniq = baseKey .. "#" .. tostring(seqIdx)
	seenKeys[uniq] = true
	return uniq
end

local function computeScarcity(lots, lLo, lHi, fallbackMean)
	local lLoN = finiteNum(lLo, 0)
	local lHiN = finiteNum(lHi, 0)
	local normLots
	if lLoN > 0 and lHiN > 0 then
		normLots = math.max(0, math.sqrt((lLoN + 1) * (lHiN + 1)) - 1)
	else
		normLots = math.max(0, finiteNum(fallbackMean, 0))
	end
	local curLots = math.max(0, finiteNum(lots, 0))
	local rawRatio = finiteNum(100.0 * ((normLots + 1.0) / (curLots + 1.0)), 100.0)
	local ratio = rawRatio
	if ratio < 25.0 then ratio = 25.0 elseif ratio > 250.0 then ratio = 250.0 end
	local pctVsNorm = normLots > 0 and (((curLots - normLots) / normLots) * 100.0) or 0.0
	pctVsNorm = finiteNum(pctVsNorm, 0.0)
	return ratio, pctVsNorm, normLots, rawRatio
end

local function resolveZoomStartIndex(tsArr, latestTs, zoomKey, maxN)
	local n = maxN and math.min(#tsArr, maxN) or #tsArr
	if n <= 1 then return 1 end
	local hours = 168
	for _, z in ipairs(ZOOMS) do
		if z.key == zoomKey then
			hours = z.hours
			break
		end
	end
	local anchorTs = finiteNum(tsArr[n], finiteNum(latestTs, 0))
	local cutoff = anchorTs - (hours * 3600)
	local startIdx = n
	for i = 1, n do
		if finiteNum(tsArr[i], 0) > cutoff then
			startIdx = i
			break
		end
	end
	return startIdx
end

local function ensureDataCache(data)
	if data ~= cachedDataRef then
		wipeTable(sliceCache)
		wipeTable(compareCache)
		wipeTable(cycleCache)
		cachedDataRef = data
	end
end

function M.GetSlice(segKey, zoomKey, econOverride)
	local key = SEG_LABELS[segKey] and segKey or "all"
	local zKey = zoomKey or "7d"
	local data, econ = M.GetData(econOverride)
	if not data or type(data.d) ~= "table" then
		return {
			hasData = false,
			isFallback = true,
			fallbackToAll = false,
			segKey = key,
			segLabel = SEG_LABELS[key] or "All Realm",
			zoomKey = zKey,
			cur = unpackCur(nil),
			points = {},
			band = { upper = {}, lower = {} },
			lotBand = { upper = {}, lower = {} },
			zones = {},
		}
	end
	ensureDataCache(data)
	local cacheKey = tostring(econ or "") .. "|" .. key .. "|" .. zKey
	if sliceCache[cacheKey] then
		return sliceCache[cacheKey]
	end
	local segData = data.d[key]
	local segUsable = (type(segData) == "table") and not isFallbackSegEmpty(data, segData)
	local fallbackToAll = false
	if not segUsable and key ~= "all" and type(data.d.all) == "table" and not isFallbackSegEmpty(data, data.d.all) then
		segData = data.d.all
		segUsable = true
		fallbackToAll = true
	end
	local tsArr = (type(data.ts) == "table") and data.ts or {}
	local idx10Arr = (segUsable and type(segData.idx10) == "table") and segData.idx10 or nil
	local n = idx10Arr and math.min(#tsArr, #idx10Arr) or 0
	if not segUsable or n == 0 then
		local emptySlice = {
			hasData = false,
			isFallback = (data.isFallback == true),
			fallbackToAll = fallbackToAll,
			econKey = econ,
			updatedAt = finiteNum(data.updatedAt, 0),
			latestTs = finiteNum(data.latestTs, finiteNum(data.updatedAt, 0)),
			windowDays = finiteNum(data.windowDays, 30),
			segKey = key,
			segLabel = SEG_LABELS[key] or "All Realm",
			zoomKey = zKey,
			cur = unpackCur(segUsable and segData.cur or nil),
			points = {},
			band = { upper = {}, lower = {} },
			lotBand = { upper = {}, lower = {} },
			zones = {},
		}
		sliceCache[cacheKey] = emptySlice
		return emptySlice
	end
	local latestTs = finiteNum(data.latestTs, (n > 0 and finiteNum(tsArr[n], nil)) or finiteNum(data.updatedAt, 0))
	local startIdx = resolveZoomStartIndex(tsArr, latestTs, zKey, n)
	local elapsedSpan = math.max(0, finiteNum(tsArr[n], 0) - finiteNum(tsArr[startIdx], 0))
	local longSpan = (zKey ~= "24h") or (elapsedSpan >= 86400)
	local bLo10Arr = segData.bLo10 or {}
	local bHi10Arr = segData.bHi10 or {}
	local lotsArr = segData.lots or {}
	local lLoArr = segData.lLo or {}
	local lHiArr = segData.lHi or {}
	local velArr = segData.vel or {}
	local newQArr = segData.newQ or {}
	local soldArr = segData.sold or {}
	local cancArr = segData.canc or {}
	local expArr = segData.exp or {}
	local actArr = segData.act or {}
	local mood1000Arr = segData.mood1000 or {}
	local movArr = segData.mov or {}

	local points, bandUpper, bandLower, lotUpper, lotLower, zones = {}, {}, {}, {}, {}, {}
	local lotsBaseSum, lotsBaseCnt = 0, 0
	for i = startIdx, n do
		local lv = math.max(0, finiteNum(lotsArr[i], 0))
		if lv > 0 then
			lotsBaseSum = lotsBaseSum + lv
			lotsBaseCnt = lotsBaseCnt + 1
		end
	end
	local lotsMean = lotsBaseCnt > 0 and (lotsBaseSum / lotsBaseCnt) or 0
	local useCompatMood = (finiteNum(data.v, 3) <= 3) and not (data.isFallback == true)
	local compatKappa = useCompatMood and computeCompatKappa(segData, n) or 10.0
	local seenDayKeys = {}

	local span = n - startIdx + 1
	if span <= MAX_SLICE_POINTS then
		for i = startIdx, n do
			local ts = finiteNum(tsArr[i], 0)
			local rawIdx = finiteNum(idx10Arr[i], 1000)
			local idx = rawIdx / 10
			local bLo = finiteNum(bLo10Arr[i], rawIdx) / 10
			local bHi = finiteNum(bHi10Arr[i], rawIdx) / 10
			local lots = math.max(0, finiteNum(lotsArr[i], 0))
			local lLo = math.max(0, finiteNum(lLoArr[i], lots))
			local lHi = math.max(0, finiteNum(lHiArr[i], lots))
			local vel = math.max(0, finiteNum(velArr[i], 0))
			local newQ = math.max(0, finiteNum(newQArr[i], 0))
			local sold = math.max(0, finiteNum(soldArr[i], 0))
			local canc = math.max(0, finiteNum(cancArr[i], 0))
			local exp = math.max(0, finiteNum(expArr[i], 0))
			local act = math.max(0, finiteNum(actArr[i], 0))
			local mood = useCompatMood
				and computeCompatMood(idx, bLo, bHi, lots, lLo, lHi, newQ, sold, canc, exp, compatKappa)
				or (finiteNum(mood1000Arr[i], 0) / 1000)
			local mov = math.max(0, finiteNum(movArr[i], 0))
			local lbl = M.FormatHourLabel(ts, longSpan, data)
			local pIdx = #points + 1
			local dayKey = makeUniqueDayKey(seenDayKeys, ts, pIdx)
			local invIdx, invPctVsNorm, normLots, rawInvIdx = computeScarcity(lots, lLo, lHi, lotsMean)

			local segMetaCur = SEG_META[key]
			local segCraftFloodRisk = (segMetaCur ~= nil and (segMetaCur.isCraftedSeg == true or segMetaCur.isMixedCraftSeg == true))
			local zoneKind = nil
			local ptCraftFlood = false
			if idx < bLo and lots > lHi and lHi > 0 then
				zoneKind = "buy"
				ptCraftFlood = segCraftFloodRisk
				zones[#zones + 1] = {
					index = pIdx,
					ts = ts,
					key = dayKey,
					label = lbl,
					value = idx,
					kind = "buy",
					size = 7,
					craftFloodWarning = segCraftFloodRisk,
				}
			elseif idx > bHi and lHi > 0 and ((lLo > 0 and lots < lLo) or (lLo == 0 and lots <= 1)) then
				zoneKind = "sell"
				zones[#zones + 1] = { index = pIdx, ts = ts, key = dayKey, label = lbl, value = idx, kind = "sell", size = 7 }
			end

			points[pIdx] = {
				day = dayKey,
				label = lbl,
				sortKey = ts,
				ts = ts,
				value = idx,
				idx = idx,
				bLo = bLo,
				bHi = bHi,
				lots = lots,
				lLo = lLo,
				lHi = lHi,
				vel = vel,
				newQ = newQ,
				sold = sold,
				canc = canc,
				exp = exp,
				act = act,
				mood = mood,
				mov = mov,
				invSup = invIdx,
				rawInvSup = rawInvIdx,
				invPctVsNorm = invPctVsNorm,
				normLots = normLots,
				zone = zoneKind,
				craftFloodWarning = ptCraftFlood,
			}
			bandUpper[pIdx] = bHi
			bandLower[pIdx] = bLo
			lotUpper[pIdx] = lHi
			lotLower[pIdx] = lLo
		end
	else
		-- Downsample long-window (30d / >168pt) series into <= 168 buckets while preserving Buy/Sell markers cleanly.
		for b = 1, MAX_SLICE_POINTS do
			local bStart = startIdx + math.floor((b - 1) * span / MAX_SLICE_POINTS)
			local bEnd = (b == MAX_SLICE_POINTS) and n or (startIdx + math.floor(b * span / MAX_SLICE_POINTS) - 1)
			if bEnd < bStart then bEnd = bStart end
			local cnt = bEnd - bStart + 1
			local sumIdx, sumBLo, sumBHi, sumLots, sumLLo, sumLHi = 0, 0, 0, 0, 0, 0
			local sumVel, sumNewQ, sumSold, sumCanc, sumExp, sumAct, sumMood, sumMov = 0, 0, 0, 0, 0, 0, 0, 0
			local bestZoneKind, bestZoneScore, bestZoneIdx, bestZoneI = nil, -1, nil, nil
			for i = bStart, bEnd do
				local rawIdx = finiteNum(idx10Arr[i], 1000)
				local idx = rawIdx / 10
				local bLo = finiteNum(bLo10Arr[i], rawIdx) / 10
				local bHi = finiteNum(bHi10Arr[i], rawIdx) / 10
				local lots = math.max(0, finiteNum(lotsArr[i], 0))
				local lLo = math.max(0, finiteNum(lLoArr[i], lots))
				local lHi = math.max(0, finiteNum(lHiArr[i], lots))
				local nqv = math.max(0, finiteNum(newQArr[i], 0))
				local sov = math.max(0, finiteNum(soldArr[i], 0))
				local cav = math.max(0, finiteNum(cancArr[i], 0))
				local exv = math.max(0, finiteNum(expArr[i], 0))
				sumIdx = sumIdx + idx
				sumBLo = sumBLo + bLo
				sumBHi = sumBHi + bHi
				sumLots = sumLots + lots
				sumLLo = sumLLo + lLo
				sumLHi = sumLHi + lHi
				sumVel = sumVel + math.max(0, finiteNum(velArr[i], 0))
				sumNewQ = sumNewQ + nqv
				sumSold = sumSold + sov
				sumCanc = sumCanc + cav
				sumExp = sumExp + exv
				sumAct = sumAct + math.max(0, finiteNum(actArr[i], 0))
				local mv = useCompatMood
					and computeCompatMood(idx, bLo, bHi, lots, lLo, lHi, nqv, sov, cav, exv, compatKappa)
					or (finiteNum(mood1000Arr[i], 0) / 1000)
				sumMood = sumMood + mv
				sumMov = sumMov + math.max(0, finiteNum(movArr[i], 0))
				if idx < bLo and lots > lHi and lHi > 0 then
					local sc = bLo - idx
					if sc > bestZoneScore then
						bestZoneKind, bestZoneScore, bestZoneIdx, bestZoneI = "buy", sc, idx, i
					end
				elseif idx > bHi and lHi > 0 and ((lLo > 0 and lots < lLo) or (lLo == 0 and lots <= 1)) then
					local sc = idx - bHi
					if sc > bestZoneScore then
						bestZoneKind, bestZoneScore, bestZoneIdx, bestZoneI = "sell", sc, idx, i
					end
				end
			end
			local repI = (b == 1) and bStart or ((b == MAX_SLICE_POINTS) and bEnd or math.floor((bStart + bEnd) * 0.5))
			local ts = finiteNum(tsArr[repI], 0)
			local invC = 1.0 / cnt
			local idx = sumIdx * invC
			local bLo = sumBLo * invC
			local bHi = sumBHi * invC
			local lots = sumLots * invC
			local lLo = sumLLo * invC
			local lHi = sumLHi * invC
			local lbl = M.FormatHourLabel(ts, longSpan, data)
			local pIdx = #points + 1
			local dayKey = makeUniqueDayKey(seenDayKeys, ts, pIdx)
			local invIdx, invPctVsNorm, normLots, rawInvIdx = computeScarcity(lots, lLo, lHi, lotsMean)
			local segMetaCur = SEG_META[key]
			local segCraftFloodRisk = (segMetaCur ~= nil and (segMetaCur.isCraftedSeg == true or segMetaCur.isMixedCraftSeg == true))
			local zTs, zLbl = nil, nil
			local ptCraftFlood = (bestZoneKind == "buy" and segCraftFloodRisk)
			if bestZoneKind then
				zTs = finiteNum(tsArr[bestZoneI], ts)
				zLbl = M.FormatHourLabel(zTs, longSpan, data)
				zones[#zones + 1] = {
					index = pIdx,
					ts = zTs,
					key = dayKey,
					label = zLbl,
					value = bestZoneIdx,
					kind = bestZoneKind,
					size = 7,
					craftFloodWarning = ptCraftFlood or nil,
				}
			end
			points[pIdx] = {
				day = dayKey,
				label = lbl,
				sortKey = ts,
				ts = ts,
				value = idx,
				idx = idx,
				bLo = bLo,
				bHi = bHi,
				lots = lots,
				lLo = lLo,
				lHi = lHi,
				vel = sumVel * invC,
				newQ = sumNewQ * invC,
				sold = sumSold * invC,
				canc = sumCanc * invC,
				exp = sumExp * invC,
				act = sumAct * invC,
				mood = sumMood * invC,
				mov = sumMov * invC,
				invSup = invIdx,
				rawInvSup = rawInvIdx,
				invPctVsNorm = invPctVsNorm,
				normLots = normLots,
				zone = bestZoneKind,
				zoneIdx = bestZoneIdx,
				zoneTs = zTs,
				zoneLabel = zLbl,
				bucketCount = cnt,
				craftFloodWarning = ptCraftFlood,
			}
			bandUpper[pIdx] = bHi
			bandLower[pIdx] = bLo
			lotUpper[pIdx] = lHi
			lotLower[pIdx] = lLo
		end
	end

	local curOut = unpackCur(segData.cur)
	applyLatestCompatMood(curOut, data, segData, n, compatKappa)

	local segMeta = SEG_META[key]
	local isCraftedSeg = (segMeta ~= nil and segMeta.isCraftedSeg == true)
	local isMixedCraftSeg = (segMeta ~= nil and segMeta.isMixedCraftSeg == true)
	local hasBuyZone = false
	for zi = 1, #zones do
		if zones[zi] and zones[zi].kind == "buy" then
			hasBuyZone = true
			break
		end
	end
	local sliceCraftFlood = (isCraftedSeg or isMixedCraftSeg)
		and (hasBuyZone or (curOut ~= nil and type(curOut.mood) == "number" and curOut.mood < -0.20))
	local sliceBuyCaveat = sliceCraftFlood
		and "Segment buy zones may reflect rival crafter floods -- verify price vs mat cost before buying finished goods."
		or nil

	local slice = {
		hasData = (#points > 0),
		isFallback = (data.isFallback == true),
		fallbackToAll = fallbackToAll,
		econKey = econ,
		updatedAt = finiteNum(data.updatedAt, latestTs),
		latestTs = latestTs,
		windowDays = finiteNum(data.windowDays, 30),
		rawPointCount = span,
		segKey = key,
		segLabel = SEG_LABELS[key] or "All Realm",
		isCraftedSeg = isCraftedSeg,
		isMixedCraftSeg = isMixedCraftSeg,
		craftFloodWarning = sliceCraftFlood,
		buyZoneCaveat = sliceBuyCaveat,
		zoomKey = zKey,
		cur = curOut,
		points = points,
		band = { upper = bandUpper, lower = bandLower },
		lotBand = { upper = lotUpper, lower = lotLower },
		zones = zones,
	}
	sliceCache[cacheKey] = slice
	return slice
end

function M.GetCompareRows(zoomKey, econOverride)
	local zKey = zoomKey or "7d"
	local data, econ = M.GetData(econOverride)
	if data then
		ensureDataCache(data)
		local cmpKey = tostring(econ or "") .. "|" .. zKey
		if compareCache[cmpKey] then
			return compareCache[cmpKey]
		end
	end
	local rows = {}
	local tsArr = (data and type(data.ts) == "table") and data.ts or nil
	local dMap = (data and type(data.d) == "table") and data.d or nil
	if tsArr and dMap and #tsArr > 0 then
		local latestTs = finiteNum(data.latestTs, finiteNum(tsArr[#tsArr], finiteNum(data.updatedAt, 0)))
		-- Cache shared timestamp/label buckets keyed by series length n so all 7 segments share labels with 0 duplicate os.date calls.
		local bucketMetaByN = {}
		local function getBucketMeta(n)
			local meta = bucketMetaByN[n]
			if meta then return meta end
			local startIdx = resolveZoomStartIndex(tsArr, latestTs, zKey, n)
			local span = n - startIdx + 1
			local bucketLongSpan = (zKey ~= "24h") or (math.max(0, finiteNum(tsArr[n], 0) - finiteNum(tsArr[startIdx], 0)) >= 86400)
			local bStarts, bEnds, bTs, bLbls, bDays = {}, {}, {}, {}, {}
			local seenDays = {}
			local outCount
			if span <= MAX_SLICE_POINTS then
				outCount = span
				for k = 1, span do
					local rawI = startIdx + k - 1
					local ts = finiteNum(tsArr[rawI], 0)
					bStarts[k] = rawI
					bEnds[k] = rawI
					bTs[k] = ts
					bDays[k] = makeUniqueDayKey(seenDays, ts, k)
					bLbls[k] = M.FormatHourLabel(ts, bucketLongSpan, data)
				end
			else
				outCount = MAX_SLICE_POINTS
				for b = 1, MAX_SLICE_POINTS do
					local bStart = startIdx + math.floor((b - 1) * span / MAX_SLICE_POINTS)
					local bEnd = (b == MAX_SLICE_POINTS) and n or (startIdx + math.floor(b * span / MAX_SLICE_POINTS) - 1)
					if bEnd < bStart then bEnd = bStart end
					local repI = (b == 1) and bStart or ((b == MAX_SLICE_POINTS) and bEnd or math.floor((bStart + bEnd) * 0.5))
					local ts = finiteNum(tsArr[repI], 0)
					bStarts[b] = bStart
					bEnds[b] = bEnd
					bTs[b] = ts
					bDays[b] = makeUniqueDayKey(seenDays, ts, b)
					bLbls[b] = M.FormatHourLabel(ts, bucketLongSpan, data)
				end
			end
			meta = { count = outCount, starts = bStarts, ends = bEnds, ts = bTs, days = bDays, labels = bLbls }
			bucketMetaByN[n] = meta
			return meta
		end

		for _, seg in ipairs(SEGMENTS) do
			local segData = dMap[seg.key]
			local segUsable = (type(segData) == "table") and not isFallbackSegEmpty(data, segData)
			local idx10Arr = (segUsable and type(segData.idx10) == "table") and segData.idx10 or nil
			local n = idx10Arr and math.min(#tsArr, #idx10Arr) or 0
			local cur = unpackCur(segUsable and segData.cur or nil)
			if segUsable then
				applyLatestCompatMood(cur, data, segData, n)
			end
			local normPts = {}
			if n > 0 then
				local meta = getBucketMeta(n)
				local bStarts, bEnds, bTs, bDays, bLbls = meta.starts, meta.ends, meta.ts, meta.days, meta.labels
				local baseIdx = nil
				for k = 1, meta.count do
					local sI, eI = bStarts[k], bEnds[k]
					local rawIdx
					if sI == eI then
						rawIdx = finiteNum(idx10Arr[sI], 1000) / 10
					else
						local sum = 0
						for j = sI, eI do
							sum = sum + (finiteNum(idx10Arr[j], 1000) / 10)
						end
						rawIdx = sum / (eI - sI + 1)
					end
					if not baseIdx then
						baseIdx = (rawIdx > 0) and rawIdx or ((cur.idx and cur.idx > 0) and cur.idx or 100)
					end
					local dayKey = bDays[k]
					local lbl = bLbls[k]
					local ts = bTs[k]
					normPts[k] = {
						day = dayKey,
						label = lbl,
						sortKey = ts,
						ts = ts,
						value = 100.0 * (rawIdx / baseIdx),
						rawIdx = rawIdx,
					}
				end
			end
			local winChgPct = (#normPts >= 2 and normPts[#normPts].value) and (normPts[#normPts].value - 100.0) or nil
			rows[#rows + 1] = {
				segKey = seg.key,
				segLabel = seg.label,
				hasData = (n > 0),
				cur = cur,
				normPoints = normPts,
				windowChgPct = winChgPct,
			}
		end
	else
		for _, seg in ipairs(SEGMENTS) do
			local segData = dMap and dMap[seg.key] or nil
			local segUsable = (data and type(segData) == "table") and not isFallbackSegEmpty(data, segData)
			rows[#rows + 1] = {
				segKey = seg.key,
				segLabel = seg.label,
				hasData = false,
				cur = unpackCur(segUsable and segData.cur or nil),
				normPoints = {},
				windowChgPct = nil,
			}
		end
	end
	if data then
		compareCache[tostring(econ or "") .. "|" .. zKey] = rows
	end
	return rows
end

function M.GetHourlyCycleProfile(segKey, econOverride, zoomKey)
	local key = SEG_LABELS[segKey] and segKey or "all"
	local zKey = zoomKey or "30d"
	local data, econ = M.GetData(econOverride)
	if data then
		ensureDataCache(data)
		local cycKey = tostring(econ or "") .. "|" .. key .. "|" .. zKey
		local cached = cycleCache[cycKey]
		if cached then
			return cached.profile, cached.slice
		end
	end
	local sl = M.GetSlice(key, zKey, econOverride)
	if not sl.hasData or #(sl.points or {}) == 0 then
		local emptyProfile = {}
		if data then
			cycleCache[tostring(econ or "") .. "|" .. key .. "|" .. zKey] = { profile = emptyProfile, slice = sl }
		end
		return emptyProfile, sl
	end
	local buckets = {}
	for h = 0, 23 do
		buckets[h] = { count = 0, idx = 0, lots = 0, vel = 0, newQ = 0, sold = 0, canc = 0, exp = 0, act = 0, mood = 0 }
	end
	local segData = (data and type(data.d) == "table") and data.d[key] or nil
	local segUsable = (type(segData) == "table") and not isFallbackSegEmpty(data, segData)
	if not segUsable and key ~= "all" and data and type(data.d) == "table" and type(data.d.all) == "table" and not isFallbackSegEmpty(data, data.d.all) then
		segData = data.d.all
		segUsable = true
	end
	local tsArr = data and type(data.ts) == "table" and data.ts or nil
	local idx10Arr = (segUsable and type(segData.idx10) == "table") and segData.idx10 or nil
	local rawN = (tsArr and idx10Arr) and math.min(#tsArr, #idx10Arr) or 0
	if rawN > 0 then
		local latestTs = finiteNum(data.latestTs, finiteNum(tsArr[rawN], finiteNum(data.updatedAt, 0)))
		local startIdx = resolveZoomStartIndex(tsArr, latestTs, zKey, rawN)
		local useCompatMood = (finiteNum(data.v, 3) <= 3) and not (data.isFallback == true)
		local compatKappa = useCompatMood and computeCompatKappa(segData, rawN) or 10.0
		local bLo10Arr = segData.bLo10 or {}
		local bHi10Arr = segData.bHi10 or {}
		local lotsArr = segData.lots or {}
		local lLoArr = segData.lLo or {}
		local lHiArr = segData.lHi or {}
		local velArr = segData.vel or {}
		local newQArr = segData.newQ or {}
		local soldArr = segData.sold or {}
		local cancArr = segData.canc or {}
		local expArr = segData.exp or {}
		local actArr = segData.act or {}
		local mood1000Arr = segData.mood1000 or {}
		for i = startIdx, rawN do
			local hr = getHourOfDay(tsArr[i], data)
			local b = hr and buckets[hr]
			if b then
				local rawIdx = finiteNum(idx10Arr[i], 1000)
				local idxV = rawIdx / 10
				local lotsV = math.max(0, finiteNum(lotsArr[i], 0))
				local nqV = math.max(0, finiteNum(newQArr[i], 0))
				local soV = math.max(0, finiteNum(soldArr[i], 0))
				local caV = math.max(0, finiteNum(cancArr[i], 0))
				local exV = math.max(0, finiteNum(expArr[i], 0))
				local moodV
				if useCompatMood then
					local bLoV = finiteNum(bLo10Arr[i], rawIdx) / 10
					local bHiV = finiteNum(bHi10Arr[i], rawIdx) / 10
					local lLoV = math.max(0, finiteNum(lLoArr[i], lotsV))
					local lHiV = math.max(0, finiteNum(lHiArr[i], lotsV))
					moodV = computeCompatMood(idxV, bLoV, bHiV, lotsV, lLoV, lHiV, nqV, soV, caV, exV, compatKappa)
				else
					moodV = finiteNum(mood1000Arr[i], 0) / 1000
				end
				b.count = b.count + 1
				b.idx = b.idx + idxV
				b.lots = b.lots + lotsV
				b.vel = b.vel + math.max(0, finiteNum(velArr[i], 0))
				b.newQ = b.newQ + nqV
				b.sold = b.sold + soV
				b.canc = b.canc + caV
				b.exp = b.exp + exV
				b.act = b.act + math.max(0, finiteNum(actArr[i], 0))
				b.mood = b.mood + moodV
			end
		end
	end
	local profile = {}
	for h = 0, 23 do
		local b = buckets[h]
		local c = b.count > 0 and b.count or 1
		local lbl = HOUR_STRINGS[h]
		profile[#profile + 1] = {
			hour = h,
			day = lbl,
			label = lbl,
			sortKey = h,
			count = b.count,
			value = b.count > 0 and (b.idx / c) or nil,
			idx = b.count > 0 and (b.idx / c) or nil,
			lots = b.count > 0 and (b.lots / c) or 0,
			vel = b.count > 0 and (b.vel / c) or 0,
			newQ = b.count > 0 and (b.newQ / c) or 0,
			sold = b.count > 0 and (b.sold / c) or 0,
			canc = b.count > 0 and (b.canc / c) or 0,
			exp = b.count > 0 and (b.exp / c) or 0,
			act = b.count > 0 and (b.act / c) or 0,
			mood = b.count > 0 and (b.mood / c) or 0,
		}
	end
	if data then
		cycleCache[tostring(econ or "") .. "|" .. key .. "|" .. zKey] = { profile = profile, slice = sl }
	end
	return profile, sl
end

function M.GetDeepAnalysisMacroSummary(itemID, econOverride)
	local pricing = ns.Pricing
	local segKey = (pricing and pricing.GetItemSegmentKey and itemID) and pricing.GetItemSegmentKey(itemID) or "all"
	local data = M.GetData(econOverride)
	if not data or type(data.d) ~= "table" then
		return {
			hasData = false,
			isFallback = true,
			fallbackToAll = false,
			segKey = segKey,
			segLabel = SEG_LABELS[segKey] or "All Realm",
		}
	end
	local segData = data.d[segKey]
	local segUsable = (type(segData) == "table") and not isFallbackSegEmpty(data, segData)
	local fallbackToAll = false
	if not segUsable and segKey ~= "all" and type(data.d.all) == "table" and not isFallbackSegEmpty(data, data.d.all) then
		segData = data.d.all
		segUsable = true
		fallbackToAll = true
	end
	local tsArr = (type(data.ts) == "table") and data.ts or {}
	local idx10Arr = (segUsable and type(segData.idx10) == "table") and segData.idx10 or nil
	local n = idx10Arr and math.min(#tsArr, #idx10Arr) or 0
	if not segUsable or n == 0 then
		return {
			hasData = false,
			isFallback = (data.isFallback == true),
			fallbackToAll = fallbackToAll,
			segKey = segKey,
			segLabel = SEG_LABELS[segKey] or "All Realm",
		}
	end
	local cur = unpackCur(segData.cur)
	applyLatestCompatMood(cur, data, segData, n)
	local segMeta = SEG_META[segKey]
	local isCraftedSeg = (segMeta ~= nil and segMeta.isCraftedSeg == true)
	local isMixedCraftSeg = (segMeta ~= nil and segMeta.isMixedCraftSeg == true)
	local itemIsCrafted, itemMoatTier, itemMoatLabel, itemIsLvl = false, nil, nil, false
	local cd = ns.CraftDefense
	if itemID and cd and type(cd.GetItemMoatTier) == "function"
		and not (type(ns.DE_MAT_INFO) == "table" and ns.DE_MAT_INFO[itemID] ~= nil) then
		local mt = cd.GetItemMoatTier(itemID)
		if mt ~= nil then
			local isLvl, lvlReason = false, nil
			if type(cd.ClassifyLevelingByproduct) == "function" then
				isLvl, lvlReason = cd.ClassifyLevelingByproduct(itemID, econOverride)
			end
			if lvlReason ~= "STRUCTURAL_RAW_UPCYCLE" then
				itemIsCrafted = true
				itemMoatTier = mt
				itemMoatLabel = (cd.MOAT_TIER_LABELS and cd.MOAT_TIER_LABELS[mt]) or ("M" .. tostring(mt))
				itemIsLvl = (mt < 3) and (isLvl == true)
					and lvlReason ~= "STRUCTURAL_RAW_UPCYCLE"
					and lvlReason ~= "STRUCTURAL_XMUTE"
					and lvlReason ~= "HYBRID_MOAT_OVERRIDE"
			end
		end
	end
	local moodLow = (type(cur.mood) == "number" and cur.mood < -0.20)
	local craftFloodWarning = moodLow and ((itemIsCrafted and itemMoatTier ~= nil and itemMoatTier <= 1)
		or (not itemID and (isCraftedSeg or isMixedCraftSeg))
		or (itemIsCrafted and (isCraftedSeg or isMixedCraftSeg)))
	local buyZoneCaveat = craftFloodWarning
		and "Segment dip may reflect crafter flood -- verify vs mat cost before buying finished goods."
		or nil
	return {
		hasData = true,
		isFallback = (data.isFallback == true),
		fallbackToAll = fallbackToAll,
		segKey = segKey,
		segLabel = SEG_LABELS[segKey] or "All Realm",
		isCraftedSeg = isCraftedSeg,
		isMixedCraftSeg = isMixedCraftSeg,
		itemIsCrafted = itemIsCrafted,
		itemMoatTier = itemMoatTier,
		itemMoatLabel = itemMoatLabel,
		itemIsLevelingRisk = itemIsLvl,
		craftFloodWarning = craftFloodWarning,
		buyZoneCaveat = buyZoneCaveat,
		idx = cur.idx,
		pZ7 = cur.pZ7,
		pZH = cur.pZH,
		pReg = cur.pReg,
		lots = cur.lots,
		sZ7 = cur.sZ7,
		sReg = cur.sReg,
		vel = cur.vel,
		vReg = cur.vReg,
		act = cur.act,
		mood = cur.mood,
		mLbl = cur.mLbl,
		mov = cur.mov,
	}
end

local GUIDE_SECTIONS = {
	{
		title = "1. BUYER'S MARKET VS SELLER'S MARKET (WHAT TO DO WITH YOUR GOLD)",
		accent = "gold",
		rows = {
			{
				badge = "green",
				term = "Buyer's Market (Good to Buy)",
				text = "Prices are LOW and the AH is flooded with cheap listings. Best move: buy raw materials and restock bargains. On Consumables/Bags/Equipment, Green Dots can mean rival crafters flooded the AH -- check craft cost before buying finished goods.",
			},
			{
				badge = "red",
				term = "Seller's Market (Good to Sell)",
				text = "Prices are HIGH and very little stock is left on the AH. Best move: craft and sell for top gold! Note: 'Seller's Market' does NOT mean everyone is selling -- it means sellers hold the advantage because stock is scarce. Red just means prices are running hot, NOT 'do not sell'.",
			},
			{
				badge = "blue",
				term = "Balanced Market",
				text = "Both prices and available stock are sitting near normal 7-day levels. Normal day-to-day margins with no extreme shortage or flood.",
			},
		},
	},
	{
		title = "2. HOW TO READ THE LINES, SHADING, DOTS & NUMBERS",
		accent = "blue",
		rows = {
			{
				badge = "blue",
				term = "Price Index (100 = Normal)",
				text = "100 is today's category price compared to its usual 7-day average. 115 means roughly 15% pricier than usual; 85 means roughly 15% cheaper than usual.",
			},
			{
				badge = "band",
				term = "Usual Price Range (Shaded Band)",
				text = "The normal day-to-day comfort zone. Inside the shaded area = normal price swings. Above it = unusually pricey; below it = unusually cheap.",
			},
			{
				badge = "dot_green",
				term = "Green Dot (Cheap Buy Spot)",
				text = "Price dropped below the Usual Price Range while AH stock piled way up. Classic bargain window to buy mats cheap. On Consumables/Bags/Equipment, Green Dots can mean rival crafters flooded the AH -- check craft cost before buying finished goods.",
			},
			{
				badge = "dot_red",
				term = "Red Dot (High Sell Spot)",
				text = "Price climbed above the Usual Price Range while AH stock ran thin. Classic cash-out window to list your goods high.",
			},
			{
				badge = "orange",
				term = "Active Lots (Orange Line - AH Stock)",
				text = "Total active auction listings (lots) currently posted on the AH in that category (shows crowded vs empty shelves -- NOT the number of online players).",
			},
			{
				badge = "green",
				term = "Est. Sold / Hr & Total AH Action",
				text = "Est. Sold / Hr counts partial stack shrinks and filters out cancel-repost walls and natural 30m/2h expiries. Total AH Action adds New + Sold + Cancelled + Expired units per hour so you can tell real sales apart from cancel-scan repost wars.",
			},
		},
	},
	{
		title = "3. ALL 5 VIEWS IN ONE SENTENCE EACH",
		accent = "green",
		rows = {
			{
				badge = "blue",
				term = "1: Studio",
				text = "All-in-one overview: Price, Usual Price Range, scaled Stock, and Buy/Sell dots on top, paired with hourly AH action and Mood colors below.",
			},
			{
				badge = "green",
				term = "2: Cycle & Flow",
				text = "Combines up to 30 days into one 24-hour clock (00:00 - 23:00) so you can spot the cheapest hours to buy and highest-demand hours to sell.",
			},
			{
				badge = "orange",
				term = "3: Compare",
				text = "Resets every category to 100 at the start of your zoom window so you can see which markets are heating up or cooling down fastest side-by-side.",
			},
			{
				badge = "blue",
				term = "4: 2x2 Deck",
				text = "Splits Price, Active Lots, Est. Sold/hr, and AH Action into four separate charts -- hovering any hour highlights all four together.",
			},
			{
				badge = "purple",
				term = "5: Shortages",
				text = "Flips the stock line upside down so shortages spike UP right alongside rising prices, with a -1 (Good to Buy) to +1 (Good to Sell) meter below.",
			},
		},
	},
}

function M.GetGuideSections()
	return GUIDE_SECTIONS
end
