local _, ns = ...

local M = {}
ns.RealmMarketModel = M

local SEGMENTS = {
	{ key = "all", label = "All Realm" },
	{ key = "equipment", label = "Equipment" },
	{ key = "consumables", label = "Consumables" },
	{ key = "bags", label = "Bags" },
	{ key = "herbs", label = "Herbs" },
	{ key = "ores", label = "Ores & Bars" },
	{ key = "enchanting", label = "Enchanting" },
}

local SEG_LABELS = {}
for _, seg in ipairs(SEGMENTS) do
	SEG_LABELS[seg.key] = seg.label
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
M.MAX_SLICE_POINTS = MAX_SLICE_POINTS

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

local function trimDateCaches()
	if dateCacheCount > 4096 then
		wipeTable(shortLabelCache)
		wipeTable(longLabelCache)
		wipeTable(hourOfDayCache)
		dateCacheCount = 0
	end
end

local function formatDate(fmt, ts)
	local fn = _G.date or (os and os.date)
	if type(fn) ~= "function" then return tostring(ts or "") end
	local ok, res = pcall(fn, fmt, tonumber(ts) or 0)
	return (ok and type(res) == "string") and res or tostring(ts or "")
end

local function getHourOfDay(ts)
	local t = tonumber(ts)
	if not t or t <= 0 then return nil end
	local hb = math.floor(t / 3600)
	local cached = hourOfDayCache[hb]
	if cached ~= nil then return cached end
	trimDateCaches()
	local hr = tonumber(formatDate("%H", t))
	if hr ~= nil then
		hourOfDayCache[hb] = hr
		dateCacheCount = dateCacheCount + 1
	end
	return hr
end

function M.FormatHourLabel(ts, longSpan)
	local t = tonumber(ts)
	if not t or t <= 0 then return "" end
	local hb = math.floor(t / 3600)
	if longSpan then
		local cached = longLabelCache[hb]
		if cached then return cached end
		trimDateCaches()
		local res = formatDate("%m/%d %H:00", t)
		longLabelCache[hb] = res
		dateCacheCount = dateCacheCount + 1
		return res
	end
	local cached = shortLabelCache[hb]
	if cached then return cached end
	trimDateCaches()
	local res = formatDate("%a %H:00", t)
	shortLabelCache[hb] = res
	dateCacheCount = dateCacheCount + 1
	return res
end

local function evalMacroChunk(chunkStr)
	if type(chunkStr) ~= "string" or chunkStr == "" then return nil end
	local fn, err = loadstring(chunkStr)
	if not fn then return nil end
	if setfenv then setfenv(fn, {}) end
	local ok, res = pcall(fn)
	if ok and type(res) == "table" and type(res.d) == "table" and type(res.ts) == "table" then
		return res
	end
	return nil
end

local function mergeMacroTables(parsedList)
	if #parsedList == 0 then return nil end
	if #parsedList == 1 then return parsedList[1] end
	local base = {
		v = parsedList[1].v or 3,
		updatedAt = parsedList[1].updatedAt or 0,
		latestTs = parsedList[1].latestTs or 0,
		windowDays = parsedList[1].windowDays or 30,
		ts = parsedList[1].ts,
		segs = parsedList[1].segs or { "all" },
		d = {},
	}
	for k, v in pairs(parsedList[1].d) do base.d[k] = v end
	for idx = 2, #parsedList do
		local nextTbl = parsedList[idx]
		if (tonumber(nextTbl.updatedAt) or 0) > (tonumber(base.updatedAt) or 0) then
			base.updatedAt = nextTbl.updatedAt
		end
		if (tonumber(nextTbl.latestTs) or 0) > (tonumber(base.latestTs) or 0) then
			base.latestTs = nextTbl.latestTs
		end
		for k, v in pairs(nextTbl.d or {}) do
			base.d[k] = v
		end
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

function M.GetData(econOverride)
	local pricing = ns.Pricing
	local suppressed = ns.IsLocalSnapshotSuppressed and ns.IsLocalSnapshotSuppressed()
	if not suppressed and pricing and pricing.GetMacroChunks then
		local chunks, econKey, rawBucket = pricing.GetMacroChunks(econOverride)
		if rawBucket and type(rawBucket.macroParsed) == "table" and not rawBucket.macroParsed.isFallback then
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
				if rawBucket then rawBucket.macroParsed = merged end
				return merged, econKey
			end
		end
	end
	local econ = (type(econOverride) == "string" and econOverride ~= "" and econOverride ~= "auto" and econOverride)
		or (type(ns.ResolveEconKey) == "function" and ns.ResolveEconKey(econOverride))
		or (ns.GetCurrentEconomyKey and ns.GetCurrentEconomyKey())
		or "default"
	if cachedFallback and cachedFallbackEcon == econ then
		return cachedFallback, econ
	end
	if ns.BuildLiveMacroFallback then
		local fb = ns.BuildLiveMacroFallback(econOverride)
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
		idx = (tonumber(cur.idx10) or 1000) / 10,
		pZH = (tonumber(cur.pZH100) or 0) / 100,
		pZ7 = (tonumber(cur.pZ7100) or 0) / 100,
		pReg = cur.pReg or "Normal",
		lots = tonumber(cur.lots) or 0,
		sZH = (tonumber(cur.sZH100) or 0) / 100,
		sZ7 = (tonumber(cur.sZ7100) or 0) / 100,
		sReg = cur.sReg or "Normal",
		vel = tonumber(cur.vel) or 0,
		vZH = (tonumber(cur.vZH100) or 0) / 100,
		vReg = cur.vReg or "Normal",
		act = tonumber(cur.act) or 0,
		mood = (tonumber(cur.mood1000) or 0) / 1000,
		mLbl = cur.mLbl or "Balanced",
		mov = tonumber(cur.mov) or 0,
	}
end

local function computeCompatMood(idx, bLo, bHi, lots, lLo, lHi, newQ, sold, canc, exp, kappa)
	local pLo = math.max(1, tonumber(bLo) or tonumber(idx) or 100)
	local pHi = math.max(pLo, tonumber(bHi) or pLo)
	local pMid = math.sqrt(pLo * pHi)
	local sp = 0.5 * math.log(pHi / pLo)
	if sp < 0.03 then sp = 0.03 end
	local zp = math.max(-4, math.min(4, math.log(math.max(1, tonumber(idx) or pMid) / pMid) / sp))

	local qLo = math.max(1, (tonumber(lLo) or 0) + 1)
	local qHi = math.max(qLo, (tonumber(lHi) or 0) + 1)
	local qMid = math.sqrt(qLo * qHi)
	local ss = 0.5 * math.log(qHi / qLo)
	if ss < 0.14 then ss = 0.14 end
	local zs = math.max(-4, math.min(4, math.log(((tonumber(lots) or 0) + 1) / qMid) / ss))

	local nq = tonumber(newQ) or 0
	local so = tonumber(sold) or 0
	local ca = tonumber(canc) or 0
	local ex = tonumber(exp) or 0
	local tot = nq + so + ca + ex
	local netDrain = tot > 0 and (((so + ca + ex) - nq) / (tot + (kappa or 10))) or 0
	local x = (zp - zs + 0.5 * netDrain) / 2.5
	local e2x = math.exp(2 * x)
	return (e2x - 1) / (e2x + 1)
end

local function compatMoodLabel(mood)
	if mood <= -0.15 then return "Buyer's Market" end
	if mood >= 0.15 then return "Seller's Market" end
	return "Balanced"
end

local function computeScarcity(lots, lLo, lHi, fallbackMean)
	local normLots
	if (tonumber(lLo) or 0) > 0 and (tonumber(lHi) or 0) > 0 then
		normLots = math.max(0, math.sqrt(((tonumber(lLo) or 0) + 1) * ((tonumber(lHi) or 0) + 1)) - 1)
	else
		normLots = math.max(0, tonumber(fallbackMean) or 0)
	end
	local curLots = math.max(0, tonumber(lots) or 0)
	local ratio = 100.0 * ((normLots + 1.0) / (curLots + 1.0))
	if ratio < 25.0 then ratio = 25.0 elseif ratio > 250.0 then ratio = 250.0 end
	local pctVsNorm = normLots > 0 and (((curLots - normLots) / normLots) * 100.0) or 0.0
	return ratio, pctVsNorm, normLots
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
	local anchorTs = tonumber(tsArr[n]) or tonumber(latestTs) or 0
	local cutoff = anchorTs - (hours * 3600)
	local startIdx = n
	for i = 1, n do
		if (tonumber(tsArr[i]) or 0) > cutoff then
			startIdx = i
			break
		end
	end
	if (n - startIdx + 1) < 2 and n >= 2 then
		startIdx = math.max(1, n - math.min(n, hours) + 1)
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
	local fallbackToAll = false
	if type(segData) ~= "table" and key ~= "all" and type(data.d.all) == "table" then
		segData = data.d.all
		fallbackToAll = true
	end
	local tsArr = (type(data.ts) == "table") and data.ts or {}
	local idx10Arr = (type(segData) == "table" and type(segData.idx10) == "table") and segData.idx10 or nil
	local n = idx10Arr and math.min(#tsArr, #idx10Arr) or 0
	if type(segData) ~= "table" or n == 0 then
		local emptySlice = {
			hasData = false,
			isFallback = (data.isFallback == true),
			fallbackToAll = fallbackToAll,
			econKey = econ,
			updatedAt = tonumber(data.updatedAt) or 0,
			latestTs = tonumber(data.latestTs) or tonumber(data.updatedAt) or 0,
			windowDays = tonumber(data.windowDays) or 30,
			segKey = key,
			segLabel = SEG_LABELS[key] or "All Realm",
			zoomKey = zKey,
			cur = unpackCur(type(segData) == "table" and segData.cur or nil),
			points = {},
			band = { upper = {}, lower = {} },
			lotBand = { upper = {}, lower = {} },
			zones = {},
		}
		sliceCache[cacheKey] = emptySlice
		return emptySlice
	end
	local latestTs = tonumber(data.latestTs) or (n > 0 and tonumber(tsArr[n])) or tonumber(data.updatedAt) or 0
	local startIdx = resolveZoomStartIndex(tsArr, latestTs, zKey, n)
	local longSpan = (zKey ~= "24h")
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
	local flowSum, flowCnt = 0, 0
	for i = startIdx, n do
		local lv = tonumber(lotsArr[i]) or 0
		if lv > 0 then
			lotsBaseSum = lotsBaseSum + lv
			lotsBaseCnt = lotsBaseCnt + 1
		end
		local fv = (tonumber(newQArr[i]) or 0) + (tonumber(soldArr[i]) or 0) + (tonumber(cancArr[i]) or 0) + (tonumber(expArr[i]) or 0)
		if fv > 0 then
			flowSum = flowSum + fv
			flowCnt = flowCnt + 1
		end
	end
	local lotsMean = lotsBaseCnt > 0 and (lotsBaseSum / lotsBaseCnt) or 0
	local compatKappa = math.max(10.0, flowCnt > 0 and (0.1 * (flowSum / flowCnt)) or 10.0)
	local macroVer = tonumber(data.v) or 3
	local useCompatMood = (macroVer <= 3) and not (data.isFallback == true)

	local span = n - startIdx + 1
	if span <= MAX_SLICE_POINTS then
		for i = startIdx, n do
			local ts = tonumber(tsArr[i]) or 0
			local idx = (tonumber(idx10Arr[i]) or 1000) / 10
			local bLo = (tonumber(bLo10Arr[i]) or tonumber(idx10Arr[i]) or 1000) / 10
			local bHi = (tonumber(bHi10Arr[i]) or tonumber(idx10Arr[i]) or 1000) / 10
			local lots = tonumber(lotsArr[i]) or 0
			local lLo = tonumber(lLoArr[i]) or lots
			local lHi = tonumber(lHiArr[i]) or lots
			local vel = tonumber(velArr[i]) or 0
			local newQ = tonumber(newQArr[i]) or 0
			local sold = tonumber(soldArr[i]) or 0
			local canc = tonumber(cancArr[i]) or 0
			local exp = tonumber(expArr[i]) or 0
			local act = tonumber(actArr[i]) or 0
			local mood = useCompatMood
				and computeCompatMood(idx, bLo, bHi, lots, lLo, lHi, newQ, sold, canc, exp, compatKappa)
				or ((tonumber(mood1000Arr[i]) or 0) / 1000)
			local mov = tonumber(movArr[i]) or 0
			local lbl = M.FormatHourLabel(ts, longSpan)
			local pIdx = #points + 1
			local invIdx, invPctVsNorm, normLots = computeScarcity(lots, lLo, lHi, lotsMean)

			local zoneKind = nil
			if idx < bLo and lots > lHi and lHi > 0 then
				zoneKind = "buy"
				zones[#zones + 1] = { index = pIdx, ts = ts, key = lbl, value = idx, kind = "buy", color = { 0.14, 0.84, 0.46, 1.0 }, size = 7 }
			elseif idx > bHi and lHi > 0 and ((lLo > 0 and lots < lLo) or (lLo == 0 and lots <= 1)) then
				zoneKind = "sell"
				zones[#zones + 1] = { index = pIdx, ts = ts, key = lbl, value = idx, kind = "sell", color = { 0.96, 0.30, 0.28, 1.0 }, size = 7 }
			end

			points[pIdx] = {
				day = lbl,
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
				invPctVsNorm = invPctVsNorm,
				normLots = normLots,
				zone = zoneKind,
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
				local rawIdx = tonumber(idx10Arr[i]) or 1000
				local idx = rawIdx / 10
				local bLo = (tonumber(bLo10Arr[i]) or rawIdx) / 10
				local bHi = (tonumber(bHi10Arr[i]) or rawIdx) / 10
				local lots = tonumber(lotsArr[i]) or 0
				local lLo = tonumber(lLoArr[i]) or lots
				local lHi = tonumber(lHiArr[i]) or lots
				local nqv = tonumber(newQArr[i]) or 0
				local sov = tonumber(soldArr[i]) or 0
				local cav = tonumber(cancArr[i]) or 0
				local exv = tonumber(expArr[i]) or 0
				sumIdx = sumIdx + idx
				sumBLo = sumBLo + bLo
				sumBHi = sumBHi + bHi
				sumLots = sumLots + lots
				sumLLo = sumLLo + lLo
				sumLHi = sumLHi + lHi
				sumVel = sumVel + (tonumber(velArr[i]) or 0)
				sumNewQ = sumNewQ + nqv
				sumSold = sumSold + sov
				sumCanc = sumCanc + cav
				sumExp = sumExp + exv
				sumAct = sumAct + (tonumber(actArr[i]) or 0)
				local mv = useCompatMood
					and computeCompatMood(idx, bLo, bHi, lots, lLo, lHi, nqv, sov, cav, exv, compatKappa)
					or ((tonumber(mood1000Arr[i]) or 0) / 1000)
				sumMood = sumMood + mv
				sumMov = sumMov + (tonumber(movArr[i]) or 0)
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
			local ts = tonumber(tsArr[repI]) or 0
			local invC = 1.0 / cnt
			local idx = sumIdx * invC
			local bLo = sumBLo * invC
			local bHi = sumBHi * invC
			local lots = sumLots * invC
			local lLo = sumLLo * invC
			local lHi = sumLHi * invC
			local lbl = M.FormatHourLabel(ts, longSpan)
			local pIdx = #points + 1
			local invIdx, invPctVsNorm, normLots = computeScarcity(lots, lLo, lHi, lotsMean)
			if bestZoneKind == "buy" then
				local zTs = tonumber(tsArr[bestZoneI]) or ts
				local zLbl = M.FormatHourLabel(zTs, longSpan)
				zones[#zones + 1] = { index = pIdx, ts = zTs, key = zLbl, value = bestZoneIdx, kind = "buy", color = { 0.14, 0.84, 0.46, 1.0 }, size = 7 }
			elseif bestZoneKind == "sell" then
				local zTs = tonumber(tsArr[bestZoneI]) or ts
				local zLbl = M.FormatHourLabel(zTs, longSpan)
				zones[#zones + 1] = { index = pIdx, ts = zTs, key = zLbl, value = bestZoneIdx, kind = "sell", color = { 0.96, 0.30, 0.28, 1.0 }, size = 7 }
			end
			points[pIdx] = {
				day = lbl,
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
				invPctVsNorm = invPctVsNorm,
				normLots = normLots,
				zone = bestZoneKind,
			}
			bandUpper[pIdx] = bHi
			bandLower[pIdx] = bLo
			lotUpper[pIdx] = lHi
			lotLower[pIdx] = lLo
		end
	end

	local curOut = unpackCur(segData.cur)
	if useCompatMood and #points > 0 then
		local lastPt = points[#points]
		curOut.mood = lastPt.mood
		curOut.mLbl = compatMoodLabel(lastPt.mood)
	end

	local slice = {
		hasData = (#points > 0),
		isFallback = (data.isFallback == true),
		fallbackToAll = fallbackToAll,
		econKey = econ,
		updatedAt = tonumber(data.updatedAt) or latestTs,
		latestTs = latestTs,
		windowDays = tonumber(data.windowDays) or 30,
		rawPointCount = span,
		segKey = key,
		segLabel = SEG_LABELS[key] or "All Realm",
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
		local latestTs = tonumber(data.latestTs) or tonumber(tsArr[#tsArr]) or tonumber(data.updatedAt) or 0
		local longSpan = (zKey ~= "24h")
		-- Cache shared timestamp/label buckets keyed by series length n so all 7 segments share labels with 0 duplicate os.date calls.
		local bucketMetaByN = {}
		local function getBucketMeta(n)
			local meta = bucketMetaByN[n]
			if meta then return meta end
			local startIdx = resolveZoomStartIndex(tsArr, latestTs, zKey, n)
			local span = n - startIdx + 1
			local bStarts, bEnds, bTs, bLbls = {}, {}, {}, {}
			local outCount
			if span <= MAX_SLICE_POINTS then
				outCount = span
				for k = 1, span do
					local rawI = startIdx + k - 1
					local ts = tonumber(tsArr[rawI]) or 0
					bStarts[k] = rawI
					bEnds[k] = rawI
					bTs[k] = ts
					bLbls[k] = M.FormatHourLabel(ts, longSpan)
				end
			else
				outCount = MAX_SLICE_POINTS
				for b = 1, MAX_SLICE_POINTS do
					local bStart = startIdx + math.floor((b - 1) * span / MAX_SLICE_POINTS)
					local bEnd = (b == MAX_SLICE_POINTS) and n or (startIdx + math.floor(b * span / MAX_SLICE_POINTS) - 1)
					if bEnd < bStart then bEnd = bStart end
					local repI = (b == 1) and bStart or ((b == MAX_SLICE_POINTS) and bEnd or math.floor((bStart + bEnd) * 0.5))
					local ts = tonumber(tsArr[repI]) or 0
					bStarts[b] = bStart
					bEnds[b] = bEnd
					bTs[b] = ts
					bLbls[b] = M.FormatHourLabel(ts, longSpan)
				end
			end
			meta = { count = outCount, starts = bStarts, ends = bEnds, ts = bTs, labels = bLbls }
			bucketMetaByN[n] = meta
			return meta
		end

		local useCompatMood = ((tonumber(data.v) or 3) <= 3) and not (data.isFallback == true)
		for _, seg in ipairs(SEGMENTS) do
			local segData = dMap[seg.key]
			local idx10Arr = (type(segData) == "table" and type(segData.idx10) == "table") and segData.idx10 or nil
			local n = idx10Arr and math.min(#tsArr, #idx10Arr) or 0
			local cur = unpackCur(type(segData) == "table" and segData.cur or nil)
			if useCompatMood and n > 0 and type(segData) == "table" then
				local bLoV = ((segData.bLo10 and tonumber(segData.bLo10[n])) or tonumber(idx10Arr[n]) or 1000) / 10
				local bHiV = ((segData.bHi10 and tonumber(segData.bHi10[n])) or tonumber(idx10Arr[n]) or 1000) / 10
				local lotsV = (segData.lots and tonumber(segData.lots[n])) or 0
				local lLoV = (segData.lLo and tonumber(segData.lLo[n])) or lotsV
				local lHiV = (segData.lHi and tonumber(segData.lHi[n])) or lotsV
				local nqV = (segData.newQ and tonumber(segData.newQ[n])) or 0
				local soV = (segData.sold and tonumber(segData.sold[n])) or 0
				local caV = (segData.canc and tonumber(segData.canc[n])) or 0
				local exV = (segData.exp and tonumber(segData.exp[n])) or 0
				cur.mood = computeCompatMood(cur.idx, bLoV, bHiV, lotsV, lLoV, lHiV, nqV, soV, caV, exV, 10)
				cur.mLbl = compatMoodLabel(cur.mood)
			end
			local normPts = {}
			if n > 0 then
				local meta = getBucketMeta(n)
				local bStarts, bEnds, bTs, bLbls = meta.starts, meta.ends, meta.ts, meta.labels
				local baseIdx = nil
				for k = 1, meta.count do
					local sI, eI = bStarts[k], bEnds[k]
					local rawIdx
					if sI == eI then
						rawIdx = (tonumber(idx10Arr[sI]) or 1000) / 10
					else
						local sum = 0
						for j = sI, eI do
							sum = sum + ((tonumber(idx10Arr[j]) or 1000) / 10)
						end
						rawIdx = sum / (eI - sI + 1)
					end
					if not baseIdx then
						baseIdx = (rawIdx > 0) and rawIdx or ((cur.idx and cur.idx > 0) and cur.idx or 100)
					end
					local lbl = bLbls[k]
					local ts = bTs[k]
					normPts[k] = {
						day = lbl,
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
			local sl = M.GetSlice(seg.key, zKey, econOverride)
			local baseIdx = sl.points[1] and sl.points[1].idx or sl.cur.idx
			if not baseIdx or baseIdx <= 0 then baseIdx = 100 end
			local normPts = {}
			for i, pt in ipairs(sl.points) do
				normPts[i] = {
					day = pt.day,
					label = pt.label,
					sortKey = pt.sortKey,
					ts = pt.ts,
					value = 100.0 * (pt.idx / baseIdx),
					rawIdx = pt.idx,
				}
			end
			local winChgPct = (#normPts >= 2 and normPts[#normPts].value) and (normPts[#normPts].value - 100.0) or nil
			rows[#rows + 1] = {
				segKey = seg.key,
				segLabel = seg.label,
				hasData = sl.hasData and not sl.fallbackToAll,
				cur = sl.cur,
				normPoints = normPts,
				windowChgPct = winChgPct,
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
	local segData = data and type(data.d) == "table" and (data.d[key] or (key ~= "all" and data.d.all)) or nil
	local tsArr = data and type(data.ts) == "table" and data.ts or nil
	local idx10Arr = (type(segData) == "table" and type(segData.idx10) == "table") and segData.idx10 or nil
	local rawN = (tsArr and idx10Arr) and math.min(#tsArr, #idx10Arr) or 0
	if rawN > 0 then
		local latestTs = tonumber(data.latestTs) or tonumber(tsArr[rawN]) or tonumber(data.updatedAt) or 0
		local startIdx = resolveZoomStartIndex(tsArr, latestTs, zKey, rawN)
		local lotsArr = segData.lots or {}
		local velArr = segData.vel or {}
		local newQArr = segData.newQ or {}
		local soldArr = segData.sold or {}
		local cancArr = segData.canc or {}
		local expArr = segData.exp or {}
		local actArr = segData.act or {}
		local mood1000Arr = segData.mood1000 or {}
		for i = startIdx, rawN do
			local hr = getHourOfDay(tsArr[i])
			local b = hr and buckets[hr]
			if b then
				b.count = b.count + 1
				b.idx = b.idx + ((tonumber(idx10Arr[i]) or 1000) / 10)
				b.lots = b.lots + (tonumber(lotsArr[i]) or 0)
				b.vel = b.vel + (tonumber(velArr[i]) or 0)
				b.newQ = b.newQ + (tonumber(newQArr[i]) or 0)
				b.sold = b.sold + (tonumber(soldArr[i]) or 0)
				b.canc = b.canc + (tonumber(cancArr[i]) or 0)
				b.exp = b.exp + (tonumber(expArr[i]) or 0)
				b.act = b.act + (tonumber(actArr[i]) or 0)
				b.mood = b.mood + ((tonumber(mood1000Arr[i]) or 0) / 1000)
			end
		end
	else
		for _, pt in ipairs(sl.points) do
			local hr = getHourOfDay(pt.ts)
			local b = hr and buckets[hr]
			if b then
				b.count = b.count + 1
				b.idx = b.idx + pt.idx
				b.lots = b.lots + pt.lots
				b.vel = b.vel + pt.vel
				b.newQ = b.newQ + pt.newQ
				b.sold = b.sold + pt.sold
				b.canc = b.canc + pt.canc
				b.exp = b.exp + pt.exp
				b.act = b.act + pt.act
				b.mood = b.mood + pt.mood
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
			segKey = segKey,
			segLabel = SEG_LABELS[segKey] or "All Realm",
		}
	end
	local segData = data.d[segKey]
	if type(segData) ~= "table" and segKey ~= "all" and type(data.d.all) == "table" then
		segData = data.d.all
	end
	local tsArr = (type(data.ts) == "table") and data.ts or {}
	local idx10Arr = (type(segData) == "table" and type(segData.idx10) == "table") and segData.idx10 or nil
	local n = idx10Arr and math.min(#tsArr, #idx10Arr) or 0
	if type(segData) ~= "table" or n == 0 then
		return {
			hasData = false,
			isFallback = (data.isFallback == true),
			segKey = segKey,
			segLabel = SEG_LABELS[segKey] or "All Realm",
		}
	end
	local cur = unpackCur(segData.cur)
	if (tonumber(data.v) or 3) <= 3 and not (data.isFallback == true) and n > 0 then
		local bLoV = ((segData.bLo10 and tonumber(segData.bLo10[n])) or tonumber(idx10Arr[n]) or 1000) / 10
		local bHiV = ((segData.bHi10 and tonumber(segData.bHi10[n])) or tonumber(idx10Arr[n]) or 1000) / 10
		local lotsV = (segData.lots and tonumber(segData.lots[n])) or 0
		local lLoV = (segData.lLo and tonumber(segData.lLo[n])) or lotsV
		local lHiV = (segData.lHi and tonumber(segData.lHi[n])) or lotsV
		local nqV = (segData.newQ and tonumber(segData.newQ[n])) or 0
		local soV = (segData.sold and tonumber(segData.sold[n])) or 0
		local caV = (segData.canc and tonumber(segData.canc[n])) or 0
		local exV = (segData.exp and tonumber(segData.exp[n])) or 0
		cur.mood = computeCompatMood(cur.idx, bLoV, bHiV, lotsV, lLoV, lHiV, nqV, soV, caV, exV, 10)
		cur.mLbl = compatMoodLabel(cur.mood)
	end
	return {
		hasData = true,
		isFallback = (data.isFallback == true),
		segKey = segKey,
		segLabel = SEG_LABELS[segKey] or "All Realm",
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
				text = "Prices are LOW and the AH is flooded with cheap listings. Best move: buy raw materials and restock bargains. Harder to flip for big profit because sellers are undercutting each other.",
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
				text = "Price dropped below the Usual Price Range while AH stock piled way up. Classic bargain window to buy mats cheap.",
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
