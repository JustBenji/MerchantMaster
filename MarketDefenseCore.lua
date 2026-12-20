-- MerchantMaster: Shared Zero-Allocation Market Defense Core (Lua 5.1, Pure ASCII)
-- Unifies Candlestick Log-IQR/MAD Normalization (mk-2/mk-6), Q_eff Depth Body Floor (mk-2),
-- Empirical Competition & Fill Odds (mk-3/mk-4), and Sell Tab Lowball/Spike Shield (mk-7).
-- Hard Invariants: +0.00 KB steady-state GC, OP_SETGLOBAL = 0, top-level locals < 190,
-- maxUpvalues <= 40, maxActiveLocals <= 150, 0 SavedVariables schema changes.

local _, ns = ...
if type(ns) ~= "table" then
	ns = {}
end

local type = type
local pairs = pairs
local mfloor = math.floor
local mceil = math.ceil
local mlog = math.log
local mexp = math.exp
local msqrt = math.sqrt
local mabs = math.abs
local mmax = math.max
local mmin = math.min
local tsort = table.sort
local strbyte = string.byte
local HUGE = math.huge

local issecretvalue = _G and _G.issecretvalue
local issecrettable = _G and _G.issecrettable

-- Bitmask reason flags for NormalizeSeriesInto (powers of 2; pure Lua 5.1, zero alloc)
local F_NO_DATA        = 1
local F_THIN_N1        = 2
local F_N2_SPREAD      = 4
local F_N2_WICK        = 8
local F_N3_UP_WICK     = 16
local F_N3_LO_GAP      = 32
local F_N4_UPPER_SPLIT = 64
local F_UP_WINSOR      = 128
local F_LO_WINSOR      = 256
local F_LIVE_DISAGREE  = 512
local F_BIMODAL_CLAMP  = 1024

-- Calibrated numerical constants (grouped in one table to keep upvalue count minimal)
local C = {
	SIGMA_FLOOR_COMMODITY = mlog(1.15), -- 0.13976194
	SIGMA_FLOOR_EQUIP     = mlog(1.25), -- 0.22314355
	MAD_C                 = 1.48260222, -- 1 / Phi^-1(0.75)
	MEANAD_C              = 1.25331414, -- sqrt(pi / 2)
	LOG_3_0               = mlog(3.0),  -- 1.09861229
	LOG_3_5               = mlog(3.5),  -- 1.25276297
	SMALL_N_WICK_RATIO    = 2.5,
	N2_SPREAD_RATIO       = 1.50,
	LIVE_DISAGREE_MULT    = 4.0,
	DEPTH_TIP_RATIO       = 0.80,
	DEPTH_BASE_CAP_MULT   = 3.0,
	DEPTH_FLOOR_SHARE     = 0.10,
	DEPTH_LOWBALL_RATIO   = 0.80,
	DEPTH_TWO_UNIT_RATIO  = 0.70,
	DEPTH_MAX_TIP_RUNGS   = 3,
	DEPTH_MAX_TIP_SELLERS = 2,
	-- mk-3 empirical 2h/8h fill ratio (0.2753 / 0.3557)
	FILL_2H_MULT          = 0.774,
	FILL_REF_AVG          = 0.3557,
	UC_REC8H_MIN          = 0.70,
	DEP8_REC8H_MIN        = 0.008,
	UC_WAR_MIN            = 0.82,
	UC_CRWD_MIN           = 0.70,
}

-- Sell Tab Lowball / Spike Shield constants (mk-7 Sec 3.2 C)
local SHIELD_CFG = {
	LOWBALL_ASK2_RATIO      = 0.80,
	LOWBALL_BODY_RATIO      = 0.75,
	DEEP_WALL_BODY_RATIO    = 0.70,
	THIN_DEPTH_SHARE        = 0.10,
	MAX_BAIT_WALK_TIERS     = 3,
	MAX_BAIT_SELLERS        = 2,
	SPIKE_BODY_MULT         = 2.00,
	SPIKE_DEEP_WARN_MULT    = 3.00,
	SPIKE_CAP_BODY_MULT     = 1.50,
	TWO_LISTING_CLUSTER_PCT = 1.35,
	COMM_NO_BODY_ASK2_MINQ  = 3,
	MAX_COMP_TIERS          = 64,
}

-- Hoisted zero-allocation scratch tables (never exposed directly except SHIELD_OUT contract)
local S = {
	log     = {},
	logCap  = 0,
	dev     = {},
	devCap  = 0,
	h24k    = {},
	h24kCap = 0,
	compP   = {},
	compQ   = {},
	compS   = {},
	compRow = {},
	out     = {},
}

local function readableVal(v)
	if issecretvalue and issecretvalue(v) then
		return false
	end
	if type(v) == "table" and issecrettable and issecrettable(v) then
		return false
	end
	return true
end

local function isFinite(v)
	if issecretvalue and issecretvalue(v) then
		return false
	end
	return type(v) == "number" and v == v and v < HUGE and v > -HUGE
end

local function clamp(x, lo, hi)
	if x < lo then
		return lo
	elseif x > hi then
		return hi
	end
	return x
end

local function roundCopper(x)
	local c = mfloor(x + 0.5)
	return (c >= 1) and c or 1
end

-- Insertion sort for n <= 24 (zero C-call overhead, zero nil-trimming);
-- nil-trimmed table.sort for n > 24 with strict tail-bound invariant.
local function sortPrefix(buf, n, prevCap)
	if n <= 24 then
		for i = 2, n do
			local key = buf[i]
			local j = i - 1
			while j >= 1 and buf[j] > key do
				buf[j + 1] = buf[j]
				j = j - 1
			end
			buf[j + 1] = key
		end
		return (n > prevCap) and n or prevCap
	end
	for i = n + 1, prevCap do
		buf[i] = nil
	end
	tsort(buf)
	return n
end

-- Hyndman-Fan Type 7 linear interpolation on sorted arr[1..n]
local function quantileSorted(arr, n, frac)
	if n <= 1 then
		return arr[1]
	end
	local idx = 1.0 + frac * (n - 1)
	local lo = mfloor(idx)
	local hi = mceil(idx)
	if lo == hi then
		return arr[lo]
	end
	return arr[lo] + (arr[hi] - arr[lo]) * (idx - lo)
end

-- Zero-alloc rung field reader supporting named fields (price/p/unitPrice, qty/q/quantity,
-- sellers/s/totalNumberOfOwners/owners) OR numeric tuple { price, qty, sellers }.
local function readRung(r)
	if not readableVal(r) or type(r) ~= "table" then
		return 0, 0, 0
	end
	local p = r.price
	if p == nil then p = r.p end
	if p == nil then p = r.unitPrice end
	if p == nil then p = r[1] end
	if not isFinite(p) or p <= 0 then
		p = 0
	end

	local q = r.qty
	if q == nil then q = r.q end
	if q == nil then q = r.quantity end
	if q == nil then q = r[2] end
	if not isFinite(q) or q <= 0 then
		q = 0
	end

	local s = r.sellers
	if s == nil then s = r.s end
	if s == nil then s = r.totalNumberOfOwners end
	if s == nil then
		local ow = r.owners
		if readableVal(ow) then
			if type(ow) == "number" then
				s = ow
			elseif type(ow) == "table" then
				s = #ow
			end
		end
	end
	if s == nil then s = r[3] end
	if not isFinite(s) or s <= 0 then
		s = 0
	else
		s = mfloor(s)
	end

	return p, q, s
end

-- Zero-alloc default own-row detector mirroring MarketScan.lua:14647-14660
local function defaultIsExclOwn(r, isComm)
	if not readableVal(r) or type(r) ~= "table" then
		return false
	end
	local co = readableVal(r.containsOwnerItem) and (r.containsOwnerItem == true) or false
	local ca = readableVal(r.containsAccountItem) and (r.containsAccountItem == true) or false
	local isOwn = co or ca
	if isComm then
		local ownQ = isFinite(r.numOwnerItems) and mmax(0, mfloor(r.numOwnerItems)) or 0
		local rawQ = r.quantity
		if rawQ == nil then rawQ = r.qty end
		local totQ = isFinite(rawQ) and mmax(1, mfloor(rawQ)) or 1
		if (not isOwn) and ownQ > 0 and r.containsOwnerItem == nil and r.containsAccountItem == nil then
			isOwn = true
		end
		return isOwn and (ownQ >= totQ)
	end
	return isOwn
end

-- Zero-alloc ASCII case-insensitive equality (supports bare "Name" matching "Name-Realm")
local function matchAltKeyCI(ownerName, altKey)
	if type(altKey) ~= "string" then
		return false
	end
	local lo = #ownerName
	local lk = #altKey
	if lk == 0 then
		return false
	end
	if lo ~= lk then
		if not (lo > lk and strbyte(ownerName, lk + 1) == 45) then
			return false
		end
	end
	for i = 1, lk do
		local ba = strbyte(ownerName, i)
		local bb = strbyte(altKey, i)
		if ba ~= bb then
			if ba >= 65 and ba <= 90 then ba = ba + 32 end
			if bb >= 65 and bb <= 90 then bb = bb + 32 end
			if ba ~= bb then
				return false
			end
		end
	end
	return true
end

-- Check whether every owner in a complete owners list belongs to player or own alts (zero alloc)
local function isAllOwnAltRow(r, ownAltSet, isOwnAltFn)
	if readableVal(r.containsAccountItem) and r.containsAccountItem == true then
		return true
	end
	if readableVal(r.ownAltName) and type(r.ownAltName) == "string" and r.ownAltName ~= "" then
		return true
	end
	if not ownAltSet and not isOwnAltFn then
		return false
	end
	local owners = readableVal(r.owners) and type(r.owners) == "table" and r.owners or nil
	if not owners or #owners == 0 then
		return false
	end
	local nOwn = #owners
	local totOwn = isFinite(r.totalNumberOfOwners) and mfloor(r.totalNumberOfOwners) or nOwn
	if totOwn > nOwn then
		return false
	end
	for i = 1, nOwn do
		local name = owners[i]
		if not readableVal(name) or type(name) ~= "string" or name == "" then
			return false
		end
		if name ~= "player" then
			local hit = false
			if isOwnAltFn then
				hit = isOwnAltFn(name, ownAltSet) and true or false
			elseif ownAltSet then
				local direct = ownAltSet[name]
				if direct ~= nil and name ~= "currentCharKey" and name ~= "currentEcon"
					and name ~= "currentPlayerLower" and name ~= "currentFullLower" then
					hit = direct and true or false
				else
					for k, v in pairs(ownAltSet) do
						if v and k ~= "currentCharKey" and k ~= "currentEcon"
							and k ~= "currentPlayerLower" and k ~= "currentFullLower"
							and matchAltKeyCI(name, k) then
							hit = true
							break
						end
					end
				end
			end
			if not hit then
				return false
			end
		end
	end
	return true
end

-- Extract distinct seller lower-bound for a Sell Tab listing row (0 if unknown)
local function readListingSellers(r, isMixedOwn)
	local s = 0
	if isFinite(r.sellers) and r.sellers > 0 then
		s = mfloor(r.sellers)
	elseif isFinite(r.totalNumberOfOwners) and r.totalNumberOfOwners > 0 then
		s = mfloor(r.totalNumberOfOwners)
	elseif readableVal(r.owners) and type(r.owners) == "table" and #r.owners > 0 then
		s = #r.owners
	elseif isFinite(r.auctionCount) and r.auctionCount > 0 then
		s = mfloor(r.auctionCount)
	end
	if isMixedOwn and s > 1 then
		s = s - 1
	end
	return s
end

-- Public namespace table
local MD = {
	F_NO_DATA        = F_NO_DATA,
	F_THIN_N1        = F_THIN_N1,
	F_N2_SPREAD      = F_N2_SPREAD,
	F_N2_WICK        = F_N2_WICK,
	F_N3_UP_WICK     = F_N3_UP_WICK,
	F_N3_LO_GAP      = F_N3_LO_GAP,
	F_N4_UPPER_SPLIT = F_N4_UPPER_SPLIT,
	F_UP_WINSOR      = F_UP_WINSOR,
	F_LO_WINSOR      = F_LO_WINSOR,
	F_LIVE_DISAGREE  = F_LIVE_DISAGREE,
	F_BIMODAL_CLAMP  = F_BIMODAL_CLAMP,
	SHIELD_CFG       = SHIELD_CFG,
}

--- Pure Lua 5.1 bitmask membership test (zero allocation).
function MD.HasFlag(flags, bit)
	if not isFinite(flags) or not isFinite(bit) or bit <= 0 then
		return false
	end
	return (mfloor(flags / bit) % 2) == 1
end

--- Candlestick Log-IQR/MAD price-series normalizer (zero steady-state allocation).
-- @param out table|nil           Optional caller scratch struct populated in place
-- @param vals table              Array of positive copper prices vals[1..count]
-- @param count number|nil        Optional prefix length (defaults to #vals)
-- @param isEquip boolean|nil     True for equipment/BoE (sigma_floor=ln(1.25) + bimodal clamp)
-- @param conservativeAsk bool    True for ask-only exit valuation (min(bodyMid, winGeo, asym20Med))
-- @param liveBuyC number|nil     Optional current live buy price for disagreement check
-- @param hasLiveDepth bool|nil   True when liveBuyC is depth-verified
-- @return norm (number|nil), bodyMid (number|nil), flags (number)
function MD.NormalizeSeriesInto(out, vals, count, isEquip, conservativeAsk, liveBuyC, hasLiveDepth)
	local sLog = S.log
	local n = 0
	if readableVal(vals) and type(vals) == "table" then
		local srcN = isFinite(count) and mfloor(count) or #vals
		if srcN > 0 then
			for i = 1, srcN do
				local v = vals[i]
				if isFinite(v) and v > 0 then
					n = n + 1
					sLog[n] = v
				end
			end
		end
	end

	if n == 0 then
		if type(out) == "table" then
			out.n = 0
			out.low = nil
			out.bodyLow = nil
			out.bodyMid = nil
			out.bodyHigh = nil
			out.high = nil
			out.winsorGeoMean = nil
			out.normalized = nil
			out.upperWicks = 0
			out.lowerWicks = 0
			out.lowerFence = nil
			out.upperFence = nil
			out.flags = F_NO_DATA
		end
		return nil, nil, F_NO_DATA
	end

	S.logCap = sortPrefix(sLog, n, S.logCap)
	local lowP = roundCopper(sLog[1])
	local highP = roundCopper(sLog[n])
	local flags = 0
	local bodyLow, bodyMid, bodyHigh = lowP, lowP, highP
	local winGeo, norm = lowP, lowP
	local lowerFence, upperFence = lowP, highP
	local upW, loW = 0, 0
	local wickRatio = C.SMALL_N_WICK_RATIO

	if n == 1 then
		flags = flags + F_THIN_N1
		bodyLow, bodyMid, bodyHigh, winGeo, norm = lowP, lowP, lowP, lowP, lowP
		lowerFence, upperFence = lowP, lowP
	elseif n == 2 then
		local p1, p2 = sLog[1], sLog[2]
		local p1i, p2i = roundCopper(p1), roundCopper(p2)
		local r = p2 / p1
		if r <= C.N2_SPREAD_RATIO then
			norm = roundCopper(msqrt(p1 * p2))
			bodyHigh = p2i
			upperFence = p2i
		elseif r <= wickRatio then
			flags = flags + F_N2_SPREAD
			if conservativeAsk then
				norm = roundCopper(mexp(0.75 * mlog(p1) + 0.25 * mlog(p2)))
			else
				norm = roundCopper(msqrt(p1 * p2))
			end
			bodyHigh = p2i
			upperFence = p2i
		else
			flags = flags + F_N2_WICK
			norm = conservativeAsk and p1i or roundCopper(msqrt(p1 * p2))
			bodyHigh = p1i
			upperFence = roundCopper(p1 * wickRatio)
			upW = 1
		end
		bodyLow, bodyMid, winGeo = p1i, norm, norm
		lowerFence = p1i
	elseif n == 3 then
		local p1, p2, p3 = sLog[1], sLog[2], sLog[3]
		local p1i, p2i, p3i = roundCopper(p1), roundCopper(p2), roundCopper(p3)
		if p3 > p2 * wickRatio then
			flags = flags + F_N3_UP_WICK
			upW = 1
		end
		if p2 > p1 * wickRatio then
			flags = flags + F_N3_LO_GAP
			loW = 1
		end
		bodyLow = (loW == 0) and p1i or p2i
		bodyHigh = (upW == 0) and p3i or p2i
		bodyMid, winGeo, norm = p2i, p2i, p2i
		lowerFence = roundCopper(p2 / wickRatio)
		upperFence = roundCopper(p2 * wickRatio)
	elseif n == 4 then
		local p1, p2, p3, p4 = sLog[1], sLog[2], sLog[3], sLog[4]
		local p2i, p3i = roundCopper(p2), roundCopper(p3)
		if p3 > p2 * wickRatio then
			flags = flags + F_N4_UPPER_SPLIT
			norm = conservativeAsk and p2i or roundCopper(msqrt(p2 * p3))
			bodyHigh = p2i
			if conservativeAsk then
				upW = 2
			else
				if p4 > norm * wickRatio then upW = upW + 1 end
				if p3 > norm * wickRatio then upW = upW + 1 end
			end
		else
			norm = roundCopper(msqrt(p2 * p3))
			bodyHigh = p3i
			if p4 > norm * wickRatio then upW = 1 end
		end
		if p1 * wickRatio < norm then
			loW = 1
		end
		bodyLow, bodyMid, winGeo = p2i, norm, norm
		lowerFence = roundCopper(p2 / wickRatio)
		upperFence = roundCopper(bodyHigh * wickRatio)
	else
		-- n >= 5: in-place monotone log transform (preserves ascending order)
		for i = 1, n do
			sLog[i] = mlog(sLog[i])
		end
		local sigmaFl = isEquip and C.SIGMA_FLOOR_EQUIP or C.SIGMA_FLOOR_COMMODITY
		local q1 = quantileSorted(sLog, n, 0.25)
		local med = quantileSorted(sLog, n, 0.50)
		local q3 = quantileSorted(sLog, n, 0.75)
		local iqr = q3 - q1
		local iqrEff = mmax(iqr, sigmaFl)

		local sDev = S.dev
		local sumAbs = 0.0
		for i = 1, n do
			local d = mabs(sLog[i] - med)
			sDev[i] = d
			sumAbs = sumAbs + d
		end
		S.devCap = sortPrefix(sDev, n, S.devCap)
		local mad = quantileSorted(sDev, n, 0.50)
		local sigmaMad = C.MAD_C * mad
		if sigmaMad < 1e-9 then
			sigmaMad = C.MEANAD_C * (sumAbs / n)
		end
		if sigmaMad < sigmaFl then
			sigmaMad = sigmaFl
		end

		local uFence = mmin(q3 + 1.5 * iqrEff, med + 3.5 * sigmaMad)
		local lFence = mmax(q1 - 1.5 * iqrEff, med - 3.5 * sigmaMad)
		if isEquip and iqr > C.LOG_3_5 then
			local biCap = q1 + C.LOG_3_0
			if biCap < uFence then
				uFence = biCap
				flags = flags + F_BIMODAL_CLAMP
			end
		end
		if lFence > uFence then
			lFence = uFence
		end

		local sumW = 0.0
		for i = 1, n do
			local x = sLog[i]
			if x > uFence then
				upW = upW + 1
				sumW = sumW + uFence
			elseif x < lFence then
				loW = loW + 1
				sumW = sumW + lFence
			else
				sumW = sumW + x
			end
		end

		bodyLow = roundCopper(mexp(q1))
		bodyMid = roundCopper(mexp(med))
		bodyHigh = roundCopper(mexp(q3))
		winGeo = roundCopper(mexp(sumW / n))
		lowerFence = roundCopper(mexp(lFence))
		upperFence = roundCopper(mexp(uFence))
		if upW > 0 then
			flags = flags + F_UP_WINSOR
		end
		if loW > 0 then
			flags = flags + F_LO_WINSOR
		end
		if conservativeAsk then
			local subN = n - mmax(1, mfloor(n * 0.20))
			local asymMed = roundCopper(mexp(quantileSorted(sLog, subN, 0.50)))
			norm = mmin(bodyMid, mmin(winGeo, asymMed))
		else
			norm = winGeo
		end
	end

	if isFinite(liveBuyC) and liveBuyC > 0 and (not hasLiveDepth) and norm > liveBuyC * C.LIVE_DISAGREE_MULT then
		flags = flags + F_LIVE_DISAGREE
		if conservativeAsk then
			norm = mmax(1, mfloor(liveBuyC))
		end
	end

	if type(out) == "table" then
		out.n             = n
		out.low           = lowP
		out.bodyLow       = bodyLow
		out.bodyMid       = bodyMid
		out.bodyHigh      = bodyHigh
		out.high          = highP
		out.winsorGeoMean = winGeo
		out.normalized    = norm
		out.upperWicks    = upW
		out.lowerWicks    = loW
		out.lowerFence    = lowerFence
		out.upperFence    = upperFence
		out.flags         = flags
	end
	return norm, bodyMid, flags
end

--- O(k) zero-alloc Q_eff-capped order-book BodyFloor & Ask #1 lowball detector.
-- Supports rung fields (price/p/unitPrice, qty/q/quantity, sellers/s/totalNumberOfOwners/owners)
-- or numeric tuple { price, qty, sellers }.
-- @param rungs table        Ascending rungs array
-- @param k number|nil       Optional prefix length (defaults to #rungs)
-- @param opts table|nil     Optional config: { listedQty, maxTipQty, maxTipRungs, maxTipSellers, refHistC }
-- @return bodyFloor, qEff, isLowball, qFloor, startIdx, skippedTipQty
function MD.EvalDepthBodyFloor(rungs, k, opts)
	if not readableVal(rungs) or type(rungs) ~= "table" then
		return nil, 0, false, 0, 0, 0
	end
	local n = isFinite(k) and mfloor(k) or #rungs
	if n <= 0 then
		return nil, 0, false, 0, 0, 0
	end

	local totalQ = 0
	local validCount = 0
	local firstIdx, secondIdx = 0, 0
	local p1, q1 = 0, 0
	local p2 = 0
	local lastValidP = 0
	for j = 1, n do
		local pj, qj = readRung(rungs[j])
		if pj > 0 and qj > 0 then
			totalQ = totalQ + qj
			validCount = validCount + 1
			if firstIdx == 0 then
				firstIdx = j
				p1, q1 = pj, qj
			elseif secondIdx == 0 then
				secondIdx = j
				p2 = pj
			end
			lastValidP = pj
		end
	end
	if totalQ <= 0 or firstIdx == 0 then
		return nil, 0, false, 0, 0, 0
	end
	if validCount == 1 then
		return p1, totalQ, false, 1, firstIdx, 0
	end

	local optTbl = (readableVal(opts) and type(opts) == "table") and opts or nil
	local refQ = totalQ
	if optTbl and isFinite(optTbl.listedQty) and optTbl.listedQty > refQ then
		refQ = mfloor(optTbl.listedQty)
	end
	local tipMaxQty = mmax(2, mfloor(0.05 * refQ))
	if optTbl and isFinite(optTbl.maxTipQty) and optTbl.maxTipQty > 0 then
		tipMaxQty = mmin(tipMaxQty, mfloor(optTbl.maxTipQty))
	end
	local maxTipRungs = (optTbl and isFinite(optTbl.maxTipRungs) and optTbl.maxTipRungs >= 0)
		and mfloor(optTbl.maxTipRungs) or C.DEPTH_MAX_TIP_RUNGS
	local maxTipSellers = (optTbl and isFinite(optTbl.maxTipSellers) and optTbl.maxTipSellers >= 0)
		and mfloor(optTbl.maxTipSellers) or C.DEPTH_MAX_TIP_SELLERS
	local refHistC = (optTbl and isFinite(optTbl.refHistC) and optTbl.refHistC > 0)
		and optTbl.refHistC or nil

	-- Step A: Advance past thin lowball tip (<= max(2, floor(0.05*Q)), <=3 rungs, <=2 sellers, p_r <= 0.80*p_{r+1})
	local rStart = firstIdx
	local cumTip = 0
	local cumSellers = 0
	local skippedRungs = 0
	while rStart < n and skippedRungs < maxTipRungs do
		local pCur, qCur, sCur = readRung(rungs[rStart])
		local nextIdx = rStart + 1
		local pNxt, qNxt = 0, 0
		while nextIdx <= n do
			pNxt, qNxt = readRung(rungs[nextIdx])
			if pNxt > 0 and qNxt > 0 then
				break
			end
			nextIdx = nextIdx + 1
		end
		if pCur <= 0 or qCur <= 0 or nextIdx > n or pNxt <= 0 then
			break
		end
		local nextTip = cumTip + qCur
		local nextSellers = cumSellers + sCur
		if totalQ >= 3
			and nextTip <= tipMaxQty
			and nextSellers <= maxTipSellers
			and pCur <= pNxt * C.DEPTH_TIP_RATIO
			and not (refHistC and pNxt > refHistC * 1.35 and pCur >= refHistC * 0.70) then
			cumTip = nextTip
			cumSellers = nextSellers
			skippedRungs = skippedRungs + 1
			rStart = nextIdx
		else
			break
		end
	end

	-- Step B: Compute Q_eff capped at 3.0 * p_base (immune to top bank-storage walls)
	local pBase = readRung(rungs[rStart])
	local pBaseCap = pBase * C.DEPTH_BASE_CAP_MULT
	local qEff = 0
	for j = firstIdx, n do
		local pj, qj = readRung(rungs[j])
		if pj > 0 and qj > 0 then
			if pj <= pBaseCap then
				qEff = qEff + qj
			else
				break
			end
		end
	end
	if qEff <= 0 then
		qEff = totalQ
	end

	-- Step C & D: Effective depth floor and Ask #1 lowball flag
	local qFloor = (totalQ <= 2) and 1 or mmax(2, mceil(C.DEPTH_FLOOR_SHARE * qEff))
	local targetQ = mmin(qFloor, qEff)
	local cum = 0
	local bodyFloor = lastValidP
	for j = firstIdx, n do
		local pj, qj = readRung(rungs[j])
		if pj > 0 and qj > 0 then
			cum = cum + qj
			if cum >= targetQ then
				bodyFloor = pj
				break
			end
		end
	end

	local isLowball = (totalQ >= 3 and q1 < qFloor and p1 <= bodyFloor * C.DEPTH_LOWBALL_RATIO)
		or (totalQ == 2 and q1 == 1 and p2 > 0 and p1 <= p2 * C.DEPTH_TWO_UNIT_RATIO)
	return bodyFloor, qEff, isLowball, qFloor, rStart, cumTip
end

-- Helper to scan a sparse [hour] = price map with zero allocation via hoisted S.h24k
local function scanSparseHourlyMap(tbl)
	local keys = S.h24k
	local m = 0
	for k, v in pairs(tbl) do
		if isFinite(k) and k > 0 and isFinite(v) and v > 0 then
			m = m + 1
			keys[m] = mfloor(k)
		end
	end
	if m < 2 then
		return 0, 0
	end
	S.h24kCap = sortPrefix(keys, m, S.h24kCap)
	local drops, valid = 0, 0
	local prevK = keys[1]
	local prevP = tbl[prevK]
	for i = 2, m do
		local curK = keys[i]
		local curP = tbl[curK]
		if curK == prevK + 1 and isFinite(curP) and curP > 0 and isFinite(prevP) and prevP > 0 then
			valid = valid + 1
			if curP < prevP then
				drops = drops + 1
			end
		end
		prevK = curK
		prevP = curP
	end
	return drops, valid
end

--- Compute causal 24h hourly undercut frequency from Pricing.GetItemSnapshotHist24(id)
--- or any hourly price array/map (nil-safe, zero steady-state allocation).
-- @param h24 table|nil       { startHour, [count], prices = { [hr]=p } } or dense/sparse price table
-- @param numAuctions num|nil Cold-start fallback competitor auction count
-- @return ucFreq24h (number), validTransitions (number)
function MD.ComputeUndercutFreq24h(h24, numAuctions)
	local drops, valid = 0, 0
	if readableVal(h24) and type(h24) == "table" then
		local prices = (readableVal(h24.prices) and type(h24.prices) == "table") and h24.prices or nil
		if prices then
			if isFinite(h24.startHour) then
				local startH = mfloor(h24.startHour)
				local cnt = (isFinite(h24.count) and h24.count > 0) and mfloor(h24.count) or 24
				local prevP = nil
				for hr = startH, startH + cnt - 1 do
					local p = prices[hr]
					if isFinite(p) and p > 0 then
						if prevP ~= nil then
							valid = valid + 1
							if p < prevP then
								drops = drops + 1
							end
						end
						prevP = p
					else
						prevP = nil
					end
				end
			elseif #prices >= 2 then
				local prevP = nil
				for i = 1, #prices do
					local p = prices[i]
					if isFinite(p) and p > 0 then
						if prevP ~= nil then
							valid = valid + 1
							if p < prevP then
								drops = drops + 1
							end
						end
						prevP = p
					else
						prevP = nil
					end
				end
			else
				drops, valid = scanSparseHourlyMap(prices)
			end
		elseif #h24 >= 2 then
			local prevP = nil
			for i = 1, #h24 do
				local p = h24[i]
				if isFinite(p) and p > 0 then
					if prevP ~= nil then
						valid = valid + 1
						if p < prevP then
							drops = drops + 1
						end
					end
					prevP = p
				else
					prevP = nil
				end
			end
		else
			drops, valid = scanSparseHourlyMap(h24)
		end
	end

	if valid >= 4 then
		return drops / valid, valid
	end
	local na = isFinite(numAuctions) and mmax(0, numAuctions) or 1
	return clamp(0.06 + 0.085 * mlog(1.0 + na), 0.06, 0.55), valid
end

--- Calibrated OOS logistic competition, undercut risk, entering-lot fill odds & Smart 8h/24h selector (mk-3/mk-4).
-- @return pUc8, pFill, expRelists, burnCycles, compMult, recommend8h, compTier
function MD.EvalCompetitionAndFill(numAuctions, qty, dailySold, iqrCv, nRungs, uc24, isComm, durHours, tightRungs, dep8Ratio)
	local na = isFinite(numAuctions) and mmax(1, numAuctions) or 1
	local qVal = isFinite(qty) and mmax(0, qty) or 1
	local sd = (isFinite(dailySold) and dailySold > 0.1) and clamp(qVal / dailySold, 0.0, 30.0) or 14.0
	local iqr = isFinite(iqrCv) and clamp(iqrCv, 0.0, 1.5) or 0.15
	local nr = isFinite(nRungs) and clamp(nRungs, 1, 6) or 1
	local uc = isFinite(uc24) and clamp(uc24, 0.0, 1.0) or 0.25
	local comm = (isComm == true or (isFinite(isComm) and isComm > 0)) and 1.0 or 0.0
	local dur = isFinite(durHours) and durHours or 8
	local tr = isFinite(tightRungs) and tightRungs or 0
	local d8r = isFinite(dep8Ratio) and dep8Ratio or 0.0

	local lnNa = mlog(1.0 + na)
	local lnSd = mlog(1.0 + sd)

	-- 1. Out-of-sample 8h undercut probability (mk-3 Table 5.2: AUC=0.7133, BrierR2=+0.1206)
	local zUc8 = -0.4368 + 0.1523 * lnNa - 0.2154 * lnSd + 0.3303 * iqr + 3.4475 * uc - 0.1536 * comm
	local pUc8 = 1.0 / (1.0 + mexp(-clamp(zUc8, -12.0, 12.0)))

	-- 2. Out-of-sample entering-lot fill probability (mk-3 Table 5.2: AUC=0.5963)
	local zFill
	if dur >= 24 then
		zFill = 0.1152 + 0.0190 * lnNa - 0.5940 * lnSd + 0.0231 * iqr + 0.0554 * nr - 1.4519 * uc + 0.0860 * comm
	else
		zFill = 0.1680 - 0.6884 * lnSd - 0.0682 * iqr + 0.0661 * nr - 1.2392 * uc + 0.0458 * comm
	end
	local pFill = clamp(1.0 / (1.0 + mexp(-clamp(zFill, -12.0, 12.0))), 0.08, 0.70)
	if dur <= 2 then
		pFill = pFill * C.FILL_2H_MULT
	end

	-- 3. Expected relist cycles & wasted deposit burn cycles
	local expRelists = clamp(1.0 / pFill, 1.4, 8.0)
	local burnCycles = mmax(0.0, expRelists - 1.0)

	-- 4. Competition EV multiplier (normalized to 1.00 at market-average pFill=0.3557, pUc8=0.67)
	local compMult = clamp((pFill / C.FILL_REF_AVG) * (1.0 - 0.30 * mmax(0.0, pUc8 - 0.50)), 0.35, 1.25)

	-- 5. Smart 8h vs 24h duration recommendation & competition tier
	local recommend8h = (pUc8 >= C.UC_REC8H_MIN) or (d8r > C.DEP8_REC8H_MIN)
	local compTier
	if pUc8 >= C.UC_WAR_MIN or (tr >= 4 and sd >= 2.0) then
		compTier = "WAR"
	elseif pUc8 >= C.UC_CRWD_MIN or sd >= 2.5 then
		compTier = "CRWD"
	else
		compTier = "LOW"
	end

	return pUc8, pFill, expRelists, burnCycles, compMult, recommend8h, compTier
end

--- Compute exact integer copper break-even buyout price for a given unit cost and AH cut rate.
-- Smallest integer p such that floor(p * (1 - cutRate) + 1e-9) >= unitCost.
function MD.ComputeBreakEvenCopper(unitCost, cutRate)
	if not isFinite(unitCost) or unitCost <= 0 then
		return 0
	end
	local cost = mfloor(unitCost + 0.5)
	if cost <= 0 then
		return 0
	end
	local cut = (isFinite(cutRate) and cutRate >= 0 and cutRate < 1) and cutRate or 0.05
	local netMult = 1.0 - cut
	local be = mceil(cost / netMult)
	if be < 1 then
		be = 1
	end
	while mfloor(be * netMult + 1e-9) < cost do
		be = be + 1
	end
	while be > 1 and mfloor((be - 1) * netMult + 1e-9) >= cost do
		be = be - 1
	end
	return be
end

--- Zero-alloc Sell Tab Break-Even check & undercut-step clamp helper (mk-7 Sec 3.2 D.5 / T13).
-- @param unitPrice number       Candidate unit buyout price (after undercut rule)
-- @param anchorPrice number|nil Clean anchor price before undercut rule
-- @param unitCost number|nil    Item cost basis per unit in copper
-- @param cutRate number|nil     AH cut fraction (default 0.05)
-- @param isLoot boolean|nil     True if cost basis is looted/free
-- @param isZeroCost bool|nil    True if cost basis is explicitly zero-cost
-- @param isSharedBasis bool|nil True for multi-suffix shared-basis BoEs (warn only, no hard block)
-- @param forceClamp bool|nil    True when MerchantMasterDB.sellBeFloorClamp is enabled
-- @return isBelowBE, costBE, clampedPrice, wasClamped, netUnit, lossPerUnit, warnOnlyShared
function MD.CheckSellBreakEven(unitPrice, anchorPrice, unitCost, cutRate, isLoot, isZeroCost, isSharedBasis, forceClamp)
	local p = isFinite(unitPrice) and mfloor(unitPrice) or 0
	local cost = (isFinite(unitCost) and unitCost > 0) and mfloor(unitCost + 0.5) or 0
	local cut = (isFinite(cutRate) and cutRate >= 0 and cutRate < 1) and cutRate or 0.05
	local netUnit = (p > 0) and mfloor(p * (1.0 - cut) + 1e-9) or 0
	if cost <= 0 or isLoot == true or isZeroCost == true then
		return false, 0, p, false, netUnit, 0, false
	end

	local costBE = MD.ComputeBreakEvenCopper(cost, cut)
	local lossPerUnit = (p > 0) and (netUnit - cost) or 0
	if isSharedBasis == true then
		local warnShared = (p > 0 and netUnit < cost)
		return false, costBE, p, false, netUnit, lossPerUnit, warnShared
	end

	local clamped = p
	local wasClamped = false
	if p > 0 and p < costBE then
		if forceClamp == true then
			clamped = costBE
			wasClamped = true
		elseif isFinite(anchorPrice) and anchorPrice >= costBE then
			clamped = costBE
			wasClamped = true
		end
	end
	local isBelowBE = (p > 0 and netUnit < cost)
	return isBelowBE, costBE, clamped, wasClamped, netUnit, lossPerUnit, false
end

-- Helper: reset hoisted SHIELD_OUT struct so no stale fields persist across calls
local function resetShieldOut(bodyP)
	local o = S.out
	o.state             = "none"
	o.anchorPrice       = 0
	o.anchorIsOwn       = false
	o.anchorIsSynthetic = false
	o.anchorRowIdx      = 0
	o.cleanMarketPrice  = 0
	o.rawAsk1           = 0
	o.ask1Qty           = 0
	o.ask1Sellers       = 0
	o.ask1DepthPct      = 0
	o.ask2Price         = 0
	o.ask2Qty           = 0
	o.ask2Sellers       = 0
	o.skippedTiers      = 0
	o.skippedQty        = 0
	o.totalCompQty      = 0
	o.totalCompSellers  = 0
	o.bodyPrice         = bodyP
	o.rawSpikePrice     = 0
	o.firstBidOnlyPrice = 0
	o.ownTopPrice       = 0
	return o
end

-- Helper: cluster quantity at/near COMP_P[startIdx] within TWO_LISTING_CLUSTER_PCT
local function clusterQtyNear(compP, compQ, startIdx, compTierCount)
	local pBase = compP[startIdx]
	local cap = pBase * SHIELD_CFG.TWO_LISTING_CLUSTER_PCT
	local sum = 0
	for j = startIdx, compTierCount do
		if compP[j] <= cap then
			sum = sum + compQ[j]
		else
			break
		end
	end
	return sum
end

--- Evaluates sorted Sell Tab listings for lowball bait, deep crash walls, upward spikes,
--- sandwich attacks, own/alt exclusion, solo/2-listing ambiguity, and bid-only protection (mk-7).
-- Supports BOTH signatures:
--   EvaluateSellListings(listings, opts)
--   EvaluateSellListings(listings, isComm, totalReportedQty, bodyPrice, opts)
-- Returns module-level hoisted SHIELD_OUT (zero alloc; copy flat fields, do not retain reference).
function MD.EvaluateSellListings(listings, isCommOrOpts, totalReportedQty, bodyPrice, opts)
	local isComm, repQty, rawBodyP, optTbl
	if readableVal(isCommOrOpts) and type(isCommOrOpts) == "table" then
		optTbl = isCommOrOpts
		if optTbl.isComm ~= nil then
			isComm = (optTbl.isComm == true)
		elseif optTbl.isCommodity ~= nil then
			isComm = (optTbl.isCommodity == true)
		elseif readableVal(listings) and type(listings) == "table" and type(listings[1]) == "table" then
			isComm = (listings[1].isCommodity == true)
		else
			isComm = false
		end
		repQty = isFinite(optTbl.totalReportedQty) and mfloor(optTbl.totalReportedQty) or 0
		rawBodyP = optTbl.bodyPrice
	else
		optTbl = (readableVal(opts) and type(opts) == "table") and opts or nil
		if isCommOrOpts ~= nil then
			isComm = (isCommOrOpts == true)
		elseif optTbl and optTbl.isComm ~= nil then
			isComm = (optTbl.isComm == true)
		elseif optTbl and optTbl.isCommodity ~= nil then
			isComm = (optTbl.isCommodity == true)
		elseif readableVal(listings) and type(listings) == "table" and type(listings[1]) == "table" then
			isComm = (listings[1].isCommodity == true)
		else
			isComm = false
		end
		local rq = (totalReportedQty ~= nil) and totalReportedQty or (optTbl and optTbl.totalReportedQty)
		repQty = isFinite(rq) and mfloor(rq) or 0
		rawBodyP = (bodyPrice ~= nil) and bodyPrice or (optTbl and optTbl.bodyPrice)
	end

	local bodyP = (isFinite(rawBodyP) and rawBodyP > 0) and roundCopper(rawBodyP) or 0
	local out = resetShieldOut(bodyP)
	if not readableVal(listings) or type(listings) ~= "table" or #listings == 0 then
		return out
	end

	local ownAltSet = (optTbl and readableVal(optTbl.ownAltSet) and type(optTbl.ownAltSet) == "table") and optTbl.ownAltSet or nil
	local isOwnAltFn = (optTbl and type(optTbl.isOwnAltFn) == "function") and optTbl.isOwnAltFn or nil
	local isExclOwnFn = (optTbl and type(optTbl.isExclOwnFn) == "function") and optTbl.isExclOwnFn or defaultIsExclOwn
	local safeExitCap = (optTbl and isFinite(optTbl.safeExitCap) and optTbl.safeExitCap > 0) and optTbl.safeExitCap or 0
	local costBE = (optTbl and isFinite(optTbl.costBE) and optTbl.costBE > 0) and optTbl.costBE or 0
	local isSharedBasis = (optTbl and optTbl.isSharedBasis == true) or false

	local compP = S.compP
	local compQ = S.compQ
	local compS = S.compS
	local compRow = S.compRow
	local maxTiers = SHIELD_CFG.MAX_COMP_TIERS

	-- Pre-pass: separate own/own-alt, mixed-commodity, bid-only, and competitor buyout tiers
	local compTierCount = 0
	local sumCompQty = 0
	local ownObservedQty = 0
	local ownTopPrice, ownTopQty, ownTopRowIdx = 0, 0, 0
	local firstBidOnlyPrice = 0

	for i = 1, #listings do
		local r = listings[i]
		if readableVal(r) and type(r) == "table" then
			local rawP = r.price
			if rawP == nil then rawP = r.unitPrice end
			local p = (isFinite(rawP) and rawP > 0) and mfloor(rawP) or 0
			local rawBid = r.bidPrice
			if rawBid == nil then rawBid = r.minBid end
			local bidP = (isFinite(rawBid) and rawBid > 0) and mfloor(rawBid) or 0
			local rawQ = r.quantity
			if rawQ == nil then rawQ = r.qty end
			local qty = isFinite(rawQ) and mmax(1, mfloor(rawQ)) or 1
			local ownQ = isFinite(r.numOwnerItems) and mmax(0, mfloor(r.numOwnerItems)) or 0
			local exclOwn = isExclOwnFn(r, isComm) == true
			local exclAlt = (not exclOwn) and isAllOwnAltRow(r, ownAltSet, isOwnAltFn)

			if p <= 0 then
				if bidP > 0 and (not exclOwn) and (not exclAlt) then
					if firstBidOnlyPrice == 0 or bidP < firstBidOnlyPrice then
						firstBidOnlyPrice = bidP
					end
				end
			elseif exclOwn or exclAlt then
				ownObservedQty = ownObservedQty + qty
				if ownTopPrice == 0 or p < ownTopPrice then
					ownTopPrice = p
					ownTopQty = qty
					ownTopRowIdx = i
				elseif p == ownTopPrice then
					ownTopQty = ownTopQty + qty
				end
			else
				local isMixedOwn = false
				local compQty = qty
				if isComm and (readableVal(r.containsOwnerItem) and r.containsOwnerItem == true or ownQ > 0) then
					local clampedOwnQ = mmin(qty, ownQ)
					if clampedOwnQ > 0 and clampedOwnQ < qty then
						isMixedOwn = true
						ownObservedQty = ownObservedQty + clampedOwnQ
						compQty = qty - clampedOwnQ
						local rOwners = readableVal(r.owners) and type(r.owners) == "table" and r.owners or nil
						if rOwners and rOwners[1] == "player" then
							if ownTopPrice == 0 or p < ownTopPrice then
								ownTopPrice = p
								ownTopQty = clampedOwnQ
								ownTopRowIdx = i
							end
						end
					end
				end
				if compQty > 0 then
					sumCompQty = sumCompQty + compQty
					local rowSellers = readListingSellers(r, isMixedOwn)
					if compTierCount > 0 and compP[compTierCount] == p then
						compQ[compTierCount] = compQ[compTierCount] + compQty
						compS[compTierCount] = compS[compTierCount] + rowSellers
					elseif compTierCount < maxTiers then
						compTierCount = compTierCount + 1
						compP[compTierCount] = p
						compQ[compTierCount] = compQty
						compS[compTierCount] = rowSellers
						compRow[compTierCount] = i
					end
				end
			end
		end
	end

	out.firstBidOnlyPrice = firstBidOnlyPrice
	out.ownTopPrice = ownTopPrice

	-- Step 1: No competitor buyout rows
	if compTierCount == 0 then
		if ownTopPrice > 0 then
			out.state = "none"
			out.anchorPrice = ownTopPrice
			out.anchorIsOwn = true
			out.anchorRowIdx = ownTopRowIdx
			out.cleanMarketPrice = ownTopPrice
		elseif firstBidOnlyPrice > 0 then
			out.state = "bid_only"
			out.anchorPrice = bodyP
			out.anchorIsSynthetic = (bodyP > 0)
			out.anchorRowIdx = 0
			out.cleanMarketPrice = 0
		end
		return out
	end

	local totalCompQty = isComm and mmax(sumCompQty, mmax(0, repQty - ownObservedQty)) or sumCompQty
	local totalCompSellers = 0
	for t = 1, compTierCount do
		totalCompSellers = totalCompSellers + compS[t]
	end

	local p1, q1, s1 = compP[1], compQ[1], compS[1]
	out.rawAsk1 = p1
	out.ask1Qty = q1
	out.ask1Sellers = s1
	out.ask1DepthPct = (totalCompQty > 0) and mfloor(q1 * 100 / totalCompQty + 0.5) or 0
	out.totalCompQty = totalCompQty
	out.totalCompSellers = totalCompSellers
	if compTierCount >= 2 then
		out.ask2Price = compP[2]
		out.ask2Qty = compQ[2]
		out.ask2Sellers = compS[2]
	end

	local state = "none"
	local anchorIdx = 1
	local anchorPrice = p1
	local anchorRowIdx = compRow[1]
	local anchorIsBody = false
	local anchorIsBodyCap = false
	local skippedTiers = 0
	local skippedQty = 0
	local rawSpikePrice = 0
	local isSelfLowball = false

	-- Step 2: Player already holds top buyout (ownTopPrice <= p1)
	if ownTopPrice > 0 and ownTopPrice <= p1 then
		if ownTopQty == 1 and (ownTopPrice <= p1 * SHIELD_CFG.LOWBALL_BODY_RATIO
			or (bodyP > 0 and ownTopPrice <= bodyP * SHIELD_CFG.LOWBALL_BODY_RATIO)) then
			state = "self_lowball"
			isSelfLowball = true
			anchorIdx = 1
			anchorPrice = p1
			anchorRowIdx = compRow[1]
		else
			out.state = "none"
			out.anchorPrice = ownTopPrice
			out.anchorIsOwn = true
			out.anchorRowIdx = ownTopRowIdx
			out.cleanMarketPrice = ownTopPrice
			return out
		end
	end

	-- Step 3: Lowball Wick Walk (when competitor p1 is lowest)
	if not isSelfLowball then
		if compTierCount >= 2 then
			local maxWalk = mmin(SHIELD_CFG.MAX_BAIT_WALK_TIERS, compTierCount - 1)
			local cumQty = 0
			local cumSellers = 0
			local seenO1, seenO2 = nil, nil
			for k = 1, maxWalk do
				local pk = compP[k]
				local qk = compQ[k]
				local sk = compS[k]
				local pNext = compP[k + 1]
				local qNext = compQ[k + 1]
				cumQty = cumQty + qk

				-- Deduplicate single-owner laddered bait rows (zero alloc)
				local rRow = listings[compRow[k]]
				local rOwners = (rRow and readableVal(rRow.owners) and type(rRow.owners) == "table") and rRow.owners or nil
				if sk == 1 and rOwners and #rOwners == 1 and readableVal(rOwners[1]) and type(rOwners[1]) == "string" then
					local oname = rOwners[1]
					if oname ~= seenO1 and oname ~= seenO2 then
						cumSellers = cumSellers + 1
						if seenO1 == nil then
							seenO1 = oname
						elseif seenO2 == nil then
							seenO2 = oname
						end
					end
				else
					cumSellers = cumSellers + sk
				end

				local isThin = (cumQty == 1 and totalCompQty >= 2)
					or (totalCompQty > 0 and (cumQty / totalCompQty) < SHIELD_CFG.THIN_DEPTH_SHARE)
				if cumSellers > SHIELD_CFG.MAX_BAIT_SELLERS then
					isThin = false
				end

				local dropVsNext = (pNext > 0 and pk <= pNext * SHIELD_CFG.LOWBALL_ASK2_RATIO)
				local dropVsBody = (bodyP > 0 and pk <= bodyP * SHIELD_CFG.LOWBALL_BODY_RATIO)
				local guardOk = true
				if bodyP <= 0 then
					if isComm then
						if not (qNext >= SHIELD_CFG.COMM_NO_BODY_ASK2_MINQ and qNext >= 2 * cumQty) then
							guardOk = false
						end
					else
						if clusterQtyNear(compP, compQ, k + 1, compTierCount) < 2 then
							guardOk = false
							if skippedTiers == 0 and isThin and dropVsNext then
								state = "thin_spread_info"
							end
						end
					end
				else
					-- Veto false skip when pk is near bodyP and pNext is an upward outlier
					if (not dropVsBody) and pk >= bodyP * SHIELD_CFG.LOWBALL_BODY_RATIO
						and pNext >= bodyP * SHIELD_CFG.SPIKE_BODY_MULT then
						guardOk = false
					end
				end

				if isThin and (dropVsNext or dropVsBody) and guardOk then
					skippedTiers = k
					skippedQty = cumQty
					anchorIdx = k + 1
					anchorPrice = pNext
					anchorRowIdx = compRow[k + 1]
				else
					break
				end
			end
			if skippedTiers > 0 then
				state = "lowball_wick"
				out.ask2Price = compP[anchorIdx]
				out.ask2Qty = compQ[anchorIdx]
				out.ask2Sellers = compS[anchorIdx]
			end
		end

		-- Subcase 3b: Solo-tier lowball bait vs deep lowball crash wall
		if bodyP > 0 and anchorPrice > 0 and anchorPrice <= bodyP * SHIELD_CFG.LOWBALL_BODY_RATIO then
			local aQty = compQ[anchorIdx] or 1
			local aSellers = compS[anchorIdx] or 0
			local isAtEnd = (anchorIdx >= compTierCount)
			if isAtEnd and ((aQty == 1) or ((not isComm) and totalCompQty == 1)) and aSellers <= SHIELD_CFG.MAX_BAIT_SELLERS then
				state = "lowball_wick_solo"
				anchorPrice = bodyP
				anchorIsBody = true
				anchorRowIdx = 0
				skippedTiers = compTierCount
				skippedQty = totalCompQty
			elseif anchorPrice <= bodyP * SHIELD_CFG.DEEP_WALL_BODY_RATIO and skippedTiers == 0 then
				state = "deep_lowball_wall"
			end
		end
	end

	-- Step 4: Upward Spike Guard (runs after Step 2/3; also defeats sandwich attacks)
	if bodyP > 0 and anchorPrice > 0 and (not anchorIsBody) then
		local aQty = compQ[anchorIdx] or 1
		local aSellers = compS[anchorIdx] or 0
		local isThinSpike = (aQty <= 2)
			or (totalCompQty <= 3)
			or ((aQty / mmax(1, totalCompQty)) < 0.25)
			or (aSellers <= 1 and totalCompQty <= 5)
		if anchorPrice >= bodyP * SHIELD_CFG.SPIKE_BODY_MULT and isThinSpike then
			local cap = roundCopper(bodyP * SHIELD_CFG.SPIKE_CAP_BODY_MULT)
			if safeExitCap > 0 and safeExitCap < cap then
				cap = roundCopper(safeExitCap)
			end
			if costBE > 0 and (not isSharedBasis) and cap < costBE and anchorPrice >= costBE then
				cap = mmin(anchorPrice, roundCopper(costBE))
			end
			rawSpikePrice = anchorPrice
			anchorPrice = mmin(anchorPrice, cap)
			anchorIsBodyCap = true
			anchorRowIdx = 0
			state = (skippedTiers > 0) and "sandwich_clamped" or "upward_spike"
		elseif anchorPrice >= bodyP * SHIELD_CFG.SPIKE_DEEP_WARN_MULT and (not isThinSpike) then
			state = "deep_spike_warn"
		end
	end

	out.state = state
	out.anchorPrice = anchorPrice
	out.anchorIsOwn = false
	out.anchorIsSynthetic = anchorIsBody or anchorIsBodyCap
	out.anchorRowIdx = anchorRowIdx
	out.skippedTiers = skippedTiers
	out.skippedQty = skippedQty
	out.rawSpikePrice = rawSpikePrice
	if state == "lowball_wick_solo" or state == "upward_spike" or state == "sandwich_clamped" or state == "bid_only" then
		out.cleanMarketPrice = 0
	else
		out.cleanMarketPrice = anchorPrice
	end
	return out
end

ns.MarketDefense = MD
return MD
