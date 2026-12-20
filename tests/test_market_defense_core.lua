-- Comprehensive Unit, Spotlight, Bytecode & Zero-Alloc GC Suite for MarketDefenseCore.lua
-- Run with Lua 5.1:
--   lua.exe "F:\Dev\MerchantMaster\tests\test_market_defense_core.lua"

local testsDir = ((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./")
local addonDir = testsDir .. "../"

local assertions = 0
local testCount = 0

local function check(cond, msg)
	assertions = assertions + 1
	if not cond then
		error("ASSERTION FAILED [" .. assertions .. "]: " .. tostring(msg), 2)
	end
end

local function checkClose(actual, expected, tol, msg)
	assertions = assertions + 1
	if type(actual) ~= "number" or actual ~= actual or math.abs(actual - expected) > tol then
		error(string.format(
			"ASSERTION FAILED [%d]: %s (got=%s expected=%s tol=%s)",
			assertions, tostring(msg), tostring(actual), tostring(expected), tostring(tol)
		), 2)
	end
end

local function runTest(name, fn)
	testCount = testCount + 1
	fn()
end

---------------------------------------------------------------------------------------------------
-- 1. Load Module & Verify Pure ASCII + Lua 5.1 Bytecode Invariants (OP_SETGLOBAL=0, locals, ups)
---------------------------------------------------------------------------------------------------
local corePath = addonDir .. "MarketDefenseCore.lua"
local ns = {}

local function inspectLua51Bytecode(filePath)
	local fn, err = loadfile(filePath)
	check(fn ~= nil, "compile " .. filePath .. ": " .. tostring(err))
	local dump = string.dump(fn)
	check(dump:sub(1, 4) == "\27Lua" and dump:byte(5) == 0x51, "Lua 5.1 bytecode header")
	local intSize = dump:byte(8)
	local sizeT = dump:byte(9)
	local instSize = dump:byte(10)
	local numSize = dump:byte(11)
	local pos = 13

	local function readU8()
		local b = dump:byte(pos)
		pos = pos + 1
		return b
	end
	local function readInt(sz)
		local v = 0
		for i = 0, sz - 1 do
			v = v + dump:byte(pos + i) * (256 ^ i)
		end
		pos = pos + sz
		return v
	end
	local function skipStr()
		local len = readInt(sizeT)
		pos = pos + len
	end

	local OP_SETGLOBAL = 7
	local maxLocals, maxUpvalues, maxStack, protoCount = 0, 0, 0, 0
	local topLevelLocals, setGlobalCount = 0, 0

	local function readProto(isRoot)
		protoCount = protoCount + 1
		skipStr()
		readInt(intSize)
		readInt(intSize)
		local nups = readU8()
		local numparams = readU8()
		readU8()
		local stackSize = readU8()
		if nups > maxUpvalues then maxUpvalues = nups end
		if stackSize > maxStack then maxStack = stackSize end

		local codeN = readInt(intSize)
		for _ = 1, codeN do
			local inst = readInt(instSize)
			local op = inst % 64
			if op == OP_SETGLOBAL then
				setGlobalCount = setGlobalCount + 1
			end
		end

		local constN = readInt(intSize)
		for _ = 1, constN do
			local t = readU8()
			if t == 1 then
				pos = pos + 1
			elseif t == 3 then
				pos = pos + numSize
			elseif t == 4 then
				skipStr()
			end
		end
		local subN = readInt(intSize)
		for _ = 1, subN do
			readProto(false)
		end
		local lineN = readInt(intSize)
		pos = pos + lineN * intSize
		local locN = readInt(intSize)
		local events = {}
		for _ = 1, locN do
			skipStr()
			local spc = readInt(intSize)
			local epc = readInt(intSize)
			events[#events + 1] = { pc = spc, d = 1 }
			events[#events + 1] = { pc = epc + 1, d = -1 }
		end
		table.sort(events, function(a, b)
			if a.pc ~= b.pc then return a.pc < b.pc end
			return a.d < b.d
		end)
		local cur = numparams
		local protoMaxLoc = cur
		for i = 1, #events do
			cur = cur + events[i].d
			if cur > protoMaxLoc then protoMaxLoc = cur end
		end
		if protoMaxLoc > maxLocals then maxLocals = protoMaxLoc end
		if isRoot then topLevelLocals = protoMaxLoc end
		local upNameN = readInt(intSize)
		for _ = 1, upNameN do
			skipStr()
		end
	end

	readProto(true)
	return {
		protos = protoCount,
		topLevelLocals = topLevelLocals,
		maxLocals = maxLocals,
		maxUpvalues = maxUpvalues,
		maxStack = maxStack,
		setGlobalCount = setGlobalCount,
	}
end

local bcStats = nil
runTest("Bytecode, ASCII, OP_SETGLOBAL, and TOC order", function()
	local fh = assert(io.open(corePath, "rb"))
	local src = fh:read("*a")
	fh:close()
	local nonAscii = 0
	for i = 1, #src do
		if src:byte(i) >= 128 then
			nonAscii = nonAscii + 1
		end
	end
	check(nonAscii == 0, "MarketDefenseCore.lua must be pure ASCII (got " .. nonAscii .. ")")

	bcStats = inspectLua51Bytecode(corePath)
	check(bcStats.setGlobalCount == 0, "OP_SETGLOBAL must be 0 (got " .. bcStats.setGlobalCount .. ")")
	check(bcStats.topLevelLocals < 190, "top-level locals < 190 (got " .. bcStats.topLevelLocals .. ")")
	check(bcStats.maxUpvalues <= 40, "maxUpvalues <= 40 (got " .. bcStats.maxUpvalues .. ")")
	check(bcStats.maxLocals <= 150, "maxActiveLocals <= 150 (got " .. bcStats.maxLocals .. ")")

	-- Also verify this test file itself has OP_SETGLOBAL == 0 and pure ASCII
	local testPath = testsDir .. "test_market_defense_core.lua"
	local testBc = inspectLua51Bytecode(testPath)
	check(testBc.setGlobalCount == 0, "test_market_defense_core.lua OP_SETGLOBAL must be 0 (got " .. testBc.setGlobalCount .. ")")

	-- Verify MerchantMaster.toc line 19 placement (before Disenchant.lua and Pricing.lua)
	local tocFh = assert(io.open(addonDir .. "MerchantMaster.toc", "r"))
	local lineNo = 0
	local mdLine, deLine, prLine = nil, nil, nil
	for line in tocFh:lines() do
		lineNo = lineNo + 1
		local trimmed = line:gsub("\r", ""):match("^%s*(.-)%s*$")
		if trimmed == "MarketDefenseCore.lua" then mdLine = lineNo end
		if trimmed == "Disenchant.lua" then deLine = lineNo end
		if trimmed == "Pricing.lua" then prLine = lineNo end
	end
	tocFh:close()
	check(mdLine == 19, "MarketDefenseCore.lua must be on TOC line 19 (got " .. tostring(mdLine) .. ")")
	check(deLine ~= nil and mdLine < deLine, "MarketDefenseCore.lua must precede Disenchant.lua")
	check(prLine ~= nil and mdLine < prLine, "MarketDefenseCore.lua must precede Pricing.lua")

	-- Load module with WoW vararg convention
	local chunk, err = loadfile(corePath)
	check(chunk ~= nil, "loadfile MarketDefenseCore.lua: " .. tostring(err))
	chunk("MerchantMaster", ns)
	check(type(ns.MarketDefense) == "table", "ns.MarketDefense exported")
end)

local MD = ns.MarketDefense

---------------------------------------------------------------------------------------------------
-- 2. NormalizeSeriesInto: Thin-Book Guards (n=0..4), Log-IQR/MAD (n>=5), Edge Cases & Spotlights
---------------------------------------------------------------------------------------------------
runTest("NormalizeSeriesInto: n=0 and invalid inputs", function()
	local out = { n = 99, normalized = 12345, flags = 0 }
	local norm, mid, flags = MD.NormalizeSeriesInto(out, {}, 0, false, false)
	check(norm == nil and mid == nil and flags == MD.F_NO_DATA, "empty array returns nil, nil, F_NO_DATA")
	check(out.n == 0 and out.normalized == nil and out.flags == MD.F_NO_DATA, "out cleared on n=0")

	local nan = 0 / 0
	norm, mid, flags = MD.NormalizeSeriesInto(out, { nil, -5, 0, nan, math.huge, "bad" }, 6, true, true)
	check(norm == nil and mid == nil and flags == MD.F_NO_DATA, "all-invalid values filtered cleanly")

	norm, mid, flags = MD.NormalizeSeriesInto(nil, nil, nil, false, false)
	check(norm == nil and flags == MD.F_NO_DATA, "nil vals handled safely")
end)

runTest("NormalizeSeriesInto: n=1,2,3,4 thin-book guards", function()
	local out = {}

	-- n = 1
	local norm, mid, flags = MD.NormalizeSeriesInto(out, { 12345 }, 1, true, true)
	check(norm == 12345 and mid == 12345, "n=1 returns p1")
	check(MD.HasFlag(flags, MD.F_THIN_N1), "n=1 sets F_THIN_N1")
	check(out.n == 1 and out.low == 12345 and out.high == 12345, "n=1 out fields")

	-- n = 2 tight (r <= 1.50)
	norm, mid, flags = MD.NormalizeSeriesInto(out, { 309, 324 }, 2, true, true)
	check(norm == 316 and flags == 0, "n=2 tight Willow Belt post-click = 316c")

	-- n = 2 moderate spread (1.50 < r <= 2.50)
	norm, mid, flags = MD.NormalizeSeriesInto(out, { 1000, 2000 }, 2, true, true)
	check(MD.HasFlag(flags, MD.F_N2_SPREAD) and not MD.HasFlag(flags, MD.F_N2_WICK), "n=2 r=2.0 sets F_N2_SPREAD")
	check(norm == 1189, "n=2 conservativeAsk weighted geo = 1189 (got " .. tostring(norm) .. ")")

	local normSym, _, flagsSym = MD.NormalizeSeriesInto(out, { 1000, 2000 }, 2, false, false)
	check(MD.HasFlag(flagsSym, MD.F_N2_SPREAD) and normSym == 1414, "n=2 symmetric geo = 1414")

	-- n = 2 wick divergence (r > 2.5, tightened from 3.0 per mk-6 catching [2.5x, 4x))
	norm, mid, flags = MD.NormalizeSeriesInto(out, { 1000, 2600 }, 2, true, true)
	check(MD.HasFlag(flags, MD.F_N2_WICK), "n=2 r=2.6 sets F_N2_WICK")
	check(norm == 1000 and out.upperWicks == 1, "n=2 wick returns p1 under conservativeAsk")

	-- n = 3 upper wick & lower gap (> 2.5x)
	norm, mid, flags = MD.NormalizeSeriesInto(out, { 1000, 1100, 5000 }, 3, true, true)
	check(norm == 1100 and mid == 1100, "n=3 returns p2")
	check(MD.HasFlag(flags, MD.F_N3_UP_WICK) and not MD.HasFlag(flags, MD.F_N3_LO_GAP), "n=3 flags upper wick")
	check(out.bodyHigh == 1100 and out.upperWicks == 1, "n=3 bodyHigh clips upper wick")

	norm, mid, flags = MD.NormalizeSeriesInto(out, { 300, 1100, 1200 }, 3, true, true)
	check(norm == 1100 and MD.HasFlag(flags, MD.F_N3_LO_GAP), "n=3 flags lower gap")
	check(out.bodyLow == 1100 and out.lowerWicks == 1, "n=3 bodyLow clips lower gap")

	-- n = 4 clean (p3 <= 2.5 * p2)
	norm, mid, flags = MD.NormalizeSeriesInto(out, { 200, 45000, 46000, 48000 }, 4, true, true)
	check(not MD.HasFlag(flags, MD.F_N4_UPPER_SPLIT), "n=4 clean 1u downward lowball not split")
	check(norm == 45497 and out.lowerWicks == 1, "n=4 geometric center ignores 2s lowball (got " .. tostring(norm) .. ")")

	-- n = 4 bimodal split (p3 > 2.5 * p2)
	norm, mid, flags = MD.NormalizeSeriesInto(out, { 300, 300, 990000, 990000 }, 4, true, true)
	check(MD.HasFlag(flags, MD.F_N4_UPPER_SPLIT), "n=4 2-of-4 split flags F_N4_UPPER_SPLIT")
	check(norm == 300 and out.upperWicks == 2, "n=4 bimodal split anchors to p2 under conservativeAsk")
end)

runTest("NormalizeSeriesInto: n>=5 IQR=0, MAD=0, bimodal equip clamp, Winsorization & n>24 sort", function()
	local out = {}

	-- IQR == 0 and MAD == 0 (all identical)
	local norm, mid, flags = MD.NormalizeSeriesInto(out, { 20000, 20000, 20000, 20000, 20000 }, 5, false, false)
	check(norm == 20000 and mid == 20000 and flags == 0, "IQR=0 MAD=0 flat series stays exact 20000")
	check(out.lowerFence < 20000 and out.upperFence > 20000, "sigma_floor produces valid fences when IQR=MAD=0")

	-- MAD == 0 (>50% identical) + 1 extreme upward spike (exercises MeanAD fallback & sigma_floor)
	norm, mid, flags = MD.NormalizeSeriesInto(out, { 1000, 1000, 1000, 1000, 1000, 1000, 999999 }, 7, false, false)
	check(MD.HasFlag(flags, MD.F_UP_WINSOR) and out.upperWicks == 1, "MAD=0 + 1 spike winsorizes outlier")
	check(norm >= 1000 and norm <= 1050, "MAD=0 spike tightly clamped (got " .. tostring(norm) .. ")")

	-- Downward wick in n>=5 (positive log-space lower fence vs broken linear <=0 fence)
	norm, mid, flags = MD.NormalizeSeriesInto(out, { 1, 10000, 10200, 10500, 10800, 11000, 11200 }, 7, false, false)
	check(MD.HasFlag(flags, MD.F_LO_WINSOR) and out.lowerWicks == 1, "1c downward bait flagged F_LO_WINSOR")
	check(out.lowerFence > 0 and out.lowerFence > 5000, "log-space lowerFence strictly positive")
	check(norm >= 9500 and norm <= 10700, "1c bait cannot drag down Winsorized geo mean (got " .. tostring(norm) .. ")")

	-- Equip bimodal clamp (n >= 5, isEquip=true, q3 - q1 > ln(3.5) -> uFence <= q1 + ln(3.0))
	local biVals = { 300, 300, 300, 990000, 990000, 990000 }
	local normBi, _, flagsBi = MD.NormalizeSeriesInto(out, biVals, 6, true, true)
	check(MD.HasFlag(flagsBi, MD.F_BIMODAL_CLAMP), "equip bimodal clamp fires when q3-q1 > ln(3.5)")
	check(MD.HasFlag(flagsBi, MD.F_UP_WINSOR) and out.upperWicks == 3, "equip bimodal clamps all 3 high points")
	check(out.upperFence <= 901, "upperFence clamped to q1 * 3.0 = 900c (got " .. tostring(out.upperFence) .. ")")
	check(normBi <= 600, "conservativeAsk equip bimodal norm collapses from 50g to <=6s (got " .. tostring(normBi) .. ")")

	-- n > 24 path (n=30, followed by n=6, followed by n=28 to verify nil-trim tail hygiene)
	local v30 = {}
	for i = 1, 28 do v30[i] = 10000 + (i % 5) * 100 end
	v30[29] = 50        -- lower wick
	v30[30] = 5000000   -- upper wick
	local norm30, mid30, flags30 = MD.NormalizeSeriesInto(out, v30, 30, false, false)
	check(out.n == 30 and MD.HasFlag(flags30, MD.F_UP_WINSOR) and MD.HasFlag(flags30, MD.F_LO_WINSOR), "n=30 flags both wicks")
	check(norm30 >= 10000 and norm30 <= 10500 and mid30 >= 10000 and mid30 <= 10400, "n=30 Winsorized clean")

	-- Interleave small n=6 then n=26 (must nil-trim indices 27..30 before table.sort)
	MD.NormalizeSeriesInto(out, { 500, 510, 520, 530, 540, 550 }, 6, false, false)
	local v26 = {}
	for i = 1, 26 do v26[i] = 2000 + i * 10 end
	local norm26, mid26, flags26 = MD.NormalizeSeriesInto(out, v26, 26, false, false)
	check(out.n == 26 and flags26 == 0, "n=26 after n=30/n=6 has zero stale tail contamination")
	check(out.low == 2010 and out.high == 2260, "n=26 low/high exact (got " .. tostring(out.low) .. "/" .. tostring(out.high) .. ")")
	check(norm26 >= 2120 and norm26 <= 2140 and mid26 == 2135, "n=26 center exact")
end)

runTest("NormalizeSeriesInto: Spotlight items (Peace Tea, Willow Belt, Spellbinder Orb, Magnificent Greaves, Formidable Belt)", function()
	local out = {}

	-- 1. Peace Tea (#249865, n=660: body ~489c, extreme 99,999g99s99c spikes -> arithmetic mean 3,099x, Winsorized ~493c)
	local peaceTea = {}
	for i = 1, 650 do
		peaceTea[i] = 470 + (i % 40) -- body ~489c
	end
	for i = 651, 659 do
		peaceTea[i] = 520 + (i - 650) * 15
	end
	peaceTea[660] = 999999999 -- 99,999g 99s 99c spike
	local ptNorm, ptMid, ptFlags = MD.NormalizeSeriesInto(out, peaceTea, 660, false, false)
	check(out.n == 660 and MD.HasFlag(ptFlags, MD.F_UP_WINSOR), "Peace Tea winsorizes 99,999g spike")
	check(ptNorm >= 485 and ptNorm <= 505, "Peace Tea Winsorized geo stays near 4s 93c (got " .. tostring(ptNorm) .. "c)")
	check(ptMid >= 485 and ptMid <= 495, "Peace Tea bodyMid stays near 4s 89c (got " .. tostring(ptMid) .. "c)")

	-- 2. Willow Belt of Fire Protection (6539:0:14321, pre-click [309, 999955], liveBuy=300)
	local wbNorm, _, wbFlags = MD.NormalizeSeriesInto(out, { 309, 999955 }, 2, true, true, 300, false)
	check(wbNorm == 309, "Willow Belt collapses from 50g01s32c to 3s09c (got " .. tostring(wbNorm) .. ")")
	check(MD.HasFlag(wbFlags, MD.F_N2_WICK) and not MD.HasFlag(wbFlags, MD.F_LIVE_DISAGREE), "Willow Belt sets F_N2_WICK")

	-- 3. Spellbinder Orb (15926, [1150, 100000], liveBuy=1698)
	local soNorm, _, soFlags = MD.NormalizeSeriesInto(out, { 1150, 100000 }, 2, true, true, 1698, false)
	check(soNorm == 1150 and MD.HasFlag(soFlags, MD.F_N2_WICK), "Spellbinder Orb collapses from 5g05s75c to 11s50c")

	-- 4. Magnificent Greaves of the Owl (15674:0:14299, 3d [2990068, 2999000, 2999000], liveBuy=39999, no live depth)
	local mgNorm, mgMid, mgFlags = MD.NormalizeSeriesInto(out, { 2990068, 2999000, 2999000 }, 3, true, true, 39999, false)
	check(mgMid == 2999000, "Magnificent Greaves raw bodyMid = 299g90s")
	check(MD.HasFlag(mgFlags, MD.F_LIVE_DISAGREE), "Magnificent Greaves sets F_LIVE_DISAGREE")
	check(mgNorm == 39999, "Magnificent Greaves clamped to liveBuy 3g99s99c (got " .. tostring(mgNorm) .. ")")

	-- Same inputs WITH hasLiveDepth=true must NOT trigger F_LIVE_DISAGREE
	local mgDepthNorm, _, mgDepthFlags = MD.NormalizeSeriesInto(out, { 2990068, 2999000, 2999000 }, 3, true, true, 39999, true)
	check(not MD.HasFlag(mgDepthFlags, MD.F_LIVE_DISAGREE) and mgDepthNorm == 2999000, "hasLiveDepth=true suppresses F_LIVE_DISAGREE")

	-- 5. Formidable Belt of Magic (15636:0:14314, 4d [9495, 29805, 79806, 82772])
	local fbNorm, _, fbFlags = MD.NormalizeSeriesInto(out, { 9495, 29805, 79806, 82772 }, 4, true, true)
	check(MD.HasFlag(fbFlags, MD.F_N4_UPPER_SPLIT), "Formidable Belt flags F_N4_UPPER_SPLIT (p3/p2 = 2.68 > 2.5)")
	check(fbNorm == 29805, "Formidable Belt collapses from 5g48s to lower-middle 2g98s05c (got " .. tostring(fbNorm) .. ")")

	-- 6. Ancient Cloak of the Channeler (15603:0:14327, 4d [42552, 10097, 42552, 6000])
	local acNorm, _, acFlags = MD.NormalizeSeriesInto(out, { 42552, 10097, 42552, 6000 }, 4, true, true)
	check(MD.HasFlag(acFlags, MD.F_N4_UPPER_SPLIT) and acNorm == 10097, "Ancient Cloak collapses to 1g00s97c")
end)

---------------------------------------------------------------------------------------------------
-- 3. EvalDepthBodyFloor: Tip Skip, Q_eff Storage Wall, Lowball Flags, Field/Tuple Formats
---------------------------------------------------------------------------------------------------
runTest("EvalDepthBodyFloor: Rugged Leather bait, Q_eff storage walls, seller veto & formats", function()
	-- Empty / invalid
	local bf, qe, isLb, qf = MD.EvalDepthBodyFloor({}, 0)
	check(bf == nil and qe == 0 and isLb == false and qf == 0, "empty rungs returns nil")

	-- Single rung
	bf, qe, isLb, qf = MD.EvalDepthBodyFloor({ { price = 5000, qty = 10 } })
	check(bf == 5000 and qe == 10 and isLb == false and qf == 1, "single rung returns p1")

	-- Live Dec 19 Rugged Leather (#8170): 1u @ 622c vs 120u @ 1122c, 10617u @ 1150c
	local rugged = {
		{ price = 622,  qty = 1,     sellers = 1 },
		{ price = 1122, qty = 120,   sellers = 5 },
		{ price = 1150, qty = 10617, sellers = 40 },
	}
	local sIdx, skipQ
	bf, qe, isLb, qf, sIdx, skipQ = MD.EvalDepthBodyFloor(rugged)
	check(isLb == true, "Rugged Leather 1u bait flagged isLowball")
	check(sIdx == 2 and skipQ == 1, "Rugged Leather tip skip advances past 1u bait to rung 2")
	check(qe == 10738 and qf == 1074 and bf == 1150, "Rugged Leather Q_eff and bodyFloor exact")

	-- Top bank-storage wall immunity (Skinning Knife #7005: 3u @ 97c, 29u @ 99999c)
	local skinning = {
		{ p = 97,    q = 3,  s = 2 },
		{ p = 99999, q = 29, s = 1 },
	}
	bf, qe, isLb, qf = MD.EvalDepthBodyFloor(skinning)
	check(bf == 97 and qe == 3 and qf == 2 and isLb == false, "Skinning Knife Q_eff excludes 99999c storage wall")

	-- Waylaid Crate storage wall (100u @ 6c, 293u @ 7c, 7223u @ 217400c) using unitPrice/quantity/owners
	local crate = {
		{ unitPrice = 6,      quantity = 100,  owners = { "A", "B" } },
		{ unitPrice = 7,      quantity = 293,  owners = { "C", "D", "E" } },
		{ unitPrice = 217400, quantity = 7223, owners = { "BankAlt" } },
	}
	bf, qe, isLb, qf = MD.EvalDepthBodyFloor(crate)
	check(qe == 393 and qf == 40 and bf == 6 and isLb == false, "Waylaid Crate Q_eff=393 immune to 7223u storage wall")

	-- Tuple format { price, qty, sellers } + 3-rung laddered tip skip
	local ladder = {
		{ 10000, 1, 1 },
		{ 15000, 1, 0 },
		{ 20000, 1, 1 },
		{ 100000, 97, 10 },
	}
	bf, qe, isLb, qf, sIdx, skipQ = MD.EvalDepthBodyFloor(ladder, 4)
	check(sIdx == 4 and skipQ == 3 and bf == 100000 and isLb == true, "tuple format skips 3-rung laddered bait")

	-- 4-rung bait capped at <= 3 tip skips
	local ladder4 = {
		{ 10000, 1, 0 },
		{ 15000, 1, 0 },
		{ 20000, 1, 0 },
		{ 25000, 1, 0 },
		{ 100000, 100, 10 },
	}
	bf, qe, isLb, qf, sIdx, skipQ = MD.EvalDepthBodyFloor(ladder4)
	check(sIdx == 4 and skipQ == 3, "tip skip strictly capped at 3 rungs")

	-- Consensus veto: >= 3 sellers at rung 1 stops tip skip
	local threeSellers = {
		{ price = 10000, qty = 3, sellers = 3 },
		{ price = 100000, qty = 100, sellers = 10 },
	}
	bf, qe, isLb, qf, sIdx, skipQ = MD.EvalDepthBodyFloor(threeSellers)
	check(sIdx == 1 and skipQ == 0 and qe == 3 and bf == 10000 and isLb == false, "3 sellers at rung 1 vetoes tip skip")

	-- totalQ == 2 lowball edge case (p1 <= 0.70 * p2 vs p1 > 0.70 * p2)
	bf, qe, isLb, qf = MD.EvalDepthBodyFloor({ { 10000, 1 }, { 100000, 1 } })
	check(bf == 10000 and qf == 1 and isLb == true, "totalQ==2 p1<=0.70*p2 flags isLowball")
	bf, qe, isLb, qf = MD.EvalDepthBodyFloor({ { 80000, 1 }, { 100000, 1 } })
	check(bf == 80000 and qf == 1 and isLb == false, "totalQ==2 p1=0.80*p2 does not flag isLowball")

	-- opts.refHistC anti-upward-jump veto (p1 near refHistC, p2 > 1.35x refHistC -> do NOT skip p1)
	bf, qe, isLb, qf, sIdx, skipQ = MD.EvalDepthBodyFloor(
		{ { price = 10000, qty = 1 }, { price = 50000, qty = 50 } },
		2,
		{ refHistC = 11000 }
	)
	check(sIdx == 1 and skipQ == 0 and bf == 10000 and isLb == false, "refHistC vetoes skipping fair Ask #1 into high wall")
end)

---------------------------------------------------------------------------------------------------
-- 4. ComputeUndercutFreq24h & EvalCompetitionAndFill (mk-3 exact OOS logistic calibration)
---------------------------------------------------------------------------------------------------
runTest("ComputeUndercutFreq24h: all h24 shapes & cold-start prior", function()
	-- Nil -> cold-start prior
	local uc, v = MD.ComputeUndercutFreq24h(nil, 10)
	check(v == 0, "nil h24 has 0 valid transitions")
	checkClose(uc, 0.06 + 0.085 * math.log(11), 1e-6, "cold-start prior numA=10")

	-- Pricing.GetItemSnapshotHist24 real shape (startHour + prices, NO count field!)
	local h24Real = {
		startHour = 500000,
		prices = {
			[500000] = 1000,
			[500001] = 950,  -- drop 1
			[500002] = 950,  -- flat
			[500003] = 900,  -- drop 2
			[500004] = 980,  -- up
			[500005] = 920,  -- drop 3
			-- gap at 500006 breaks transition
			[500007] = 800,
			[500008] = 750,  -- drop 4
		},
	}
	uc, v = MD.ComputeUndercutFreq24h(h24Real, 20)
	check(v == 6, "h24Real counts 6 consecutive transitions (gap breaks pair), got " .. tostring(v))
	checkClose(uc, 4 / 6, 1e-6, "h24Real 4/6 drops")

	-- Explicit startHour + count
	local h24Cnt = { startHour = 10, count = 5, prices = { [10] = 100, [11] = 90, [12] = 80, [13] = 85, [14] = 70 } }
	uc, v = MD.ComputeUndercutFreq24h(h24Cnt, 5)
	check(v == 4 and math.abs(uc - 0.75) < 1e-6, "h24 with explicit count=5 -> 3/4 drops")

	-- Sparse map without startHour
	local h24Sparse = { prices = { [499010] = 100, [499011] = 99, [499012] = 98, [499013] = 97, [499014] = 96 } }
	uc, v = MD.ComputeUndercutFreq24h(h24Sparse, 5)
	check(v == 4 and math.abs(uc - 1.0) < 1e-6, "sparse map without startHour -> 4/4 drops")

	-- Dense 1-indexed array
	uc, v = MD.ComputeUndercutFreq24h({ 100, 100, 100, 100, 100, 90 }, 5)
	check(v == 5 and math.abs(uc - 0.2) < 1e-6, "dense array -> 1/5 drops")

	-- Too few transitions (< 4) falls back to cold-start prior
	uc, v = MD.ComputeUndercutFreq24h({ 100, 90, 80, 70 }, 50)
	check(v == 3, "3 transitions < 4 triggers cold-start prior")
	checkClose(uc, 0.06 + 0.085 * math.log(51), 1e-6, "cold-start prior numA=50")
end)

runTest("EvalCompetitionAndFill: exact mk-3 worked examples, 2h/8h/24h, clamps & tiers", function()
	-- Example 1 (mk-3 Table 5.4): Thin Low-Competition Craft (numA=4, sd=0.4, iqr=0.10, nr=3, uc=0.10, comm=0, dur=8)
	local pUc8, pFill, expRel, burn, compMult, rec8h, tier =
		MD.EvalCompetitionAndFill(4, 4, 10, 0.10, 3, 0.10, false, 8, 1, 0.002)
	checkClose(pUc8, 0.5284, 0.002, "Thin craft pUc8 = 52.8%")
	checkClose(pFill, 0.5010, 0.002, "Thin craft pFill8 = 50.1%")
	checkClose(expRel, 1.996, 0.01, "Thin craft expRelists = 2.00x")
	checkClose(burn, expRel - 1.0, 1e-6, "burnCycles = expRelists - 1")
	checkClose(compMult, 1.25, 1e-6, "Thin craft compMult clamped at 1.25")
	check(rec8h == false and tier == "LOW", "Thin craft LOW tier, recommend8h=false")

	-- dep8Ratio > 0.008 forces recommend8h=true even when pUc8 < 0.70
	local _, _, _, _, _, rec8hDep = MD.EvalCompetitionAndFill(4, 4, 10, 0.10, 3, 0.10, false, 8, 1, 0.009)
	check(rec8hDep == true, "dep8Ratio > 0.008 triggers recommend8h=true")

	-- Example 2 (mk-3 Table 5.4): Typical Top-20 Consumable (numA=51, sd=1.2, iqr=0.20, nr=6, uc=0.40, comm=1, dur=8)
	pUc8, pFill, expRel, burn, compMult, rec8h, tier =
		MD.EvalCompetitionAndFill(51, 12, 10, 0.20, 6, 0.40, true, 8, 2, 0.001)
	checkClose(pUc8, 0.784, 0.005, "Typical consumable pUc8 = 78.4%")
	checkClose(pFill, 0.391, 0.005, "Typical consumable pFill8 = 39.1%")
	checkClose(expRel, 2.56, 0.03, "Typical consumable expRelists = 2.56x")
	checkClose(compMult, 1.01, 0.02, "Typical consumable compMult = 1.01x")
	check(rec8h == true and tier == "CRWD", "Typical consumable CRWD tier, recommend8h=true")

	-- Example 3 (mk-3 Table 5.4): Crowded Undercut-War Consumable (numA=150, sd=3.5, iqr=0.35, nr=6, uc=0.60, comm=1)
	pUc8, pFill, expRel, burn, compMult, rec8h, tier =
		MD.EvalCompetitionAndFill(150, 35, 10, 0.35, 6, 0.60, 1, 8, 5, 0.005)
	checkClose(pUc8, 0.884, 0.005, "War consumable pUc8 = 88.4%")
	checkClose(pFill, 0.233, 0.005, "War consumable pFill8 = 23.3%")
	checkClose(expRel, 4.29, 0.05, "War consumable expRelists = 4.29x")
	checkClose(compMult, 0.58, 0.02, "War consumable compMult = 0.58x")
	check(rec8h == true and tier == "WAR", "War consumable WAR tier")

	-- Example 4 (mk-3 Table 5.4): Overstocked Glut Trap (numA=60, sd=6.8, iqr=0.40, nr=6, uc=0.50, comm=0)
	pUc8, pFill, expRel, burn, compMult, rec8h, tier =
		MD.EvalCompetitionAndFill(60, 68, 10, 0.40, 6, 0.50, 0, 8, 6, 0.01)
	checkClose(pUc8, 0.832, 0.005, "Glut trap pUc8 = 83.2%")
	checkClose(pFill, 0.183, 0.005, "Glut trap pFill8 = 18.3%")
	checkClose(expRel, 5.47, 0.10, "Glut trap expRelists = 5.47x")
	checkClose(compMult, 0.46, 0.02, "Glut trap compMult = 0.46x")
	check(tier == "WAR", "Glut trap WAR tier")

	-- 2h duration applies 0.774 * pFill8; 24h uses zFill24
	local _, pFill8 = MD.EvalCompetitionAndFill(10, 10, 10, 0.15, 4, 0.25, true, 8, 1, 0)
	local _, pFill2 = MD.EvalCompetitionAndFill(10, 10, 10, 0.15, 4, 0.25, true, 2, 1, 0)
	local _, pFill24 = MD.EvalCompetitionAndFill(10, 10, 10, 0.15, 4, 0.25, true, 24, 1, 0)
	checkClose(pFill2, pFill8 * 0.774, 1e-6, "2h fill = 0.774 * pFill8")
	check(pFill24 > 0.08 and pFill24 < 0.70 and math.abs(pFill24 - pFill8) > 1e-4, "24h uses distinct zFill24 model")

	-- tightRungs >= 4 and sd >= 2.0 promotes to WAR even when pUc8 < 0.82
	local pUcLow, _, _, _, _, _, tierTight = MD.EvalCompetitionAndFill(5, 25, 10, 0.10, 5, 0.15, false, 8, 4, 0)
	check(pUcLow < 0.82 and tierTight == "WAR", "tightRungs>=4 & sd>=2.0 promotes to WAR")

	-- Extreme clamps: expRelists in [1.4, 8.0], compMult in [0.35, 1.25]
	local _, _, relHi, _, multLo = MD.EvalCompetitionAndFill(500, 500, 1, 1.5, 1, 1.0, false, 2, 6, 0.1)
	checkClose(relHi, 8.0, 1e-6, "expRelists clamped at upper bound 8.0")
	checkClose(multLo, 0.35, 1e-6, "compMult clamped at lower bound 0.35")
end)

---------------------------------------------------------------------------------------------------
-- 5. EvaluateSellListings & Break-Even Helper (mk-7 T1..T14)
---------------------------------------------------------------------------------------------------
runTest("EvaluateSellListings: T1-T4 lowball skip, mid-bait, laddered bait, clean undercut", function()
	-- T1: 1u @ 1g bait ahead of 20u @ 10g (both 2-arg opts and 5-arg signatures)
	local t1 = {
		{ price = 10000,  quantity = 1,  owners = { "Baiter" }, totalNumberOfOwners = 1 },
		{ price = 100000, quantity = 20, owners = { "SellerA", "SellerB" }, totalNumberOfOwners = 2 },
	}
	local o = MD.EvaluateSellListings(t1, { isComm = true, totalReportedQty = 21, bodyPrice = 100000 })
	check(o.state == "lowball_wick", "T1 state == lowball_wick")
	check(o.anchorPrice == 100000 and o.anchorRowIdx == 2 and o.cleanMarketPrice == 100000, "T1 anchors to Ask #2")
	check(o.skippedTiers == 1 and o.skippedQty == 1 and o.ask1DepthPct == 5, "T1 skipped counts & depthPct")

	-- Verify 5-arg signature matches 2-arg opts signature identically
	local o5 = MD.EvaluateSellListings(t1, true, 21, 100000, nil)
	check(o5.state == "lowball_wick" and o5.anchorPrice == 100000 and o5.skippedTiers == 1, "5-arg signature parity")

	-- T2: Mid-range 60% bait (1u @ 6g vs 20u @ 10g)
	local t2 = {
		{ price = 60000,  quantity = 1,  owners = { "Baiter" }, totalNumberOfOwners = 1 },
		{ price = 100000, quantity = 20, owners = { "SellerA" }, totalNumberOfOwners = 1 },
	}
	o = MD.EvaluateSellListings(t2, { isComm = true, totalReportedQty = 21, bodyPrice = 100000 })
	check(o.state == "lowball_wick" and o.anchorPrice == 100000, "T2 mid-range 60% bait skipped")

	-- T3: Laddered 3-tier bait by same attacker (1g, 2g, 3g ahead of 50u @ 10g)
	local t3 = {
		{ price = 10000,  quantity = 1,  owners = { "Baiter" }, totalNumberOfOwners = 1 },
		{ price = 20000,  quantity = 1,  owners = { "Baiter" }, totalNumberOfOwners = 1 },
		{ price = 30000,  quantity = 1,  owners = { "Baiter" }, totalNumberOfOwners = 1 },
		{ price = 100000, quantity = 50, owners = { "SellerA", "SellerB" }, totalNumberOfOwners = 2 },
	}
	o = MD.EvaluateSellListings(t3, { isComm = true, totalReportedQty = 53, bodyPrice = 100000 })
	check(o.state == "lowball_wick" and o.skippedTiers == 3 and o.skippedQty == 3 and o.anchorPrice == 100000,
		"T3 walks 3 same-attacker bait tiers")

	-- T3b: Consensus veto when 3 distinct sellers sit at Ask #1
	local t3Consensus = {
		{ price = 10000,  quantity = 3,  owners = { "A", "B", "C" }, totalNumberOfOwners = 3 },
		{ price = 100000, quantity = 50, owners = { "SellerD" }, totalNumberOfOwners = 1 },
	}
	o = MD.EvaluateSellListings(t3Consensus, { isComm = true, totalReportedQty = 53, bodyPrice = 100000 })
	check(o.state == "deep_lowball_wall" and o.anchorPrice == 10000 and o.skippedTiers == 0,
		"3 distinct sellers veto bait skip -> deep_lowball_wall")

	-- T4: Legitimate small undercut (9g50s vs 10g -> no false positive)
	local t4 = {
		{ price = 95000,  quantity = 1,  owners = { "Rival" }, totalNumberOfOwners = 1 },
		{ price = 100000, quantity = 20, owners = { "SellerA" }, totalNumberOfOwners = 1 },
	}
	o = MD.EvaluateSellListings(t4, { isComm = true, totalReportedQty = 21, bodyPrice = 100000 })
	check(o.state == "none" and o.anchorPrice == 95000 and o.skippedTiers == 0, "T4 clean -5% undercut untouched")
end)

runTest("EvaluateSellListings: T6-T11 deep wall, solo bait, upward spike, sandwich, ambiguity & bid-only", function()
	-- T6: Deep crash wall (200u @ 2g vs 20u @ 10g, body 10g -> Mkt Drop, keep 2g)
	local t6 = {
		{ price = 20000,  quantity = 200, owners = { "Dumper" }, totalNumberOfOwners = 1 },
		{ price = 100000, quantity = 20,  owners = { "SellerA" }, totalNumberOfOwners = 1 },
	}
	local o = MD.EvaluateSellListings(t6, { isComm = true, totalReportedQty = 220, bodyPrice = 100000 })
	check(o.state == "deep_lowball_wall" and o.anchorPrice == 20000 and o.ask1DepthPct == 91 and o.ownTopPrice == 0,
		"T6 deep crash wall keeps 2g anchor with deep_lowball_wall")

	-- T6b (rev-1 P1 #4): 1u bait in front of a 200u deep wall stays lowball_wick anchored to 2g wall (not 1g bait)
	local t6BaitWall = {
		{ price = 10000,  quantity = 1,   owners = { "Baiter" }, totalNumberOfOwners = 1 },
		{ price = 20000,  quantity = 200, owners = { "Dumper" }, totalNumberOfOwners = 1 },
		{ price = 100000, quantity = 20,  owners = { "SellerA" }, totalNumberOfOwners = 1 },
	}
	o = MD.EvaluateSellListings(t6BaitWall, { isComm = true, totalReportedQty = 221, bodyPrice = 100000 })
	check(o.state == "lowball_wick" and o.skippedTiers == 1 and o.anchorPrice == 20000 and o.anchorRowIdx == 2 and o.cleanMarketPrice == 20000,
		"T6b 1u bait in front of 200u wall stays lowball_wick anchored to 20000c wall")

	-- T7: Solo 1u lowball bait (only 1u @ 1g, body 10g -> anchored to body, cleanMarketPrice=0)
	local t7 = { { price = 10000, quantity = 1, owners = { "Baiter" }, totalNumberOfOwners = 1 } }
	o = MD.EvaluateSellListings(t7, { isComm = true, totalReportedQty = 1, bodyPrice = 100000 })
	check(o.state == "lowball_wick_solo" and o.anchorPrice == 100000 and o.anchorIsSynthetic == true,
		"T7 solo lowball anchors synthetically to body")
	check(o.cleanMarketPrice == 0, "T7 solo lowball does NOT poison ahPrices")

	-- T8: Solo 1u upward spike (1u @ 99g vs 5g body -> NEVER cap Sell anchor; still flag isThinHighOutlier for ahPrices)
	local t8 = { { price = 990000, quantity = 1, owners = { "Troll" }, totalNumberOfOwners = 1 } }
	o = MD.EvaluateSellListings(t8, { isComm = true, totalReportedQty = 1, bodyPrice = 50000 })
	check(o.state == "none" and o.anchorPrice == 990000 and o.anchorIsSynthetic == false,
		"T8 upward spike keeps live 99g Sell anchor without capping (got " .. tostring(o.state) .. "/" .. tostring(o.anchorPrice) .. ")")
	check(o.isThinHighOutlier == true and o.rawSpikePrice == 990000 and o.cleanMarketPrice == 0,
		"T8 flags isThinHighOutlier, preserves rawSpikePrice, and keeps cleanMarketPrice=0")

	-- T8b: Iridescent Pearl screenshot regression (deep real market vs 9s 16c body -> never spike or thin outlier)
	local tPearl = {
		{ price = 3536, quantity = 1,  numOwnerItems = 0,  containsOwnerItem = false, totalNumberOfOwners = 1 },
		{ price = 3539, quantity = 1,  numOwnerItems = 0,  containsOwnerItem = false, totalNumberOfOwners = 1 },
		{ price = 3540, quantity = 9,  numOwnerItems = 0,  containsOwnerItem = false, totalNumberOfOwners = 2 },
		{ price = 3548, quantity = 59, numOwnerItems = 32, containsOwnerItem = true,  totalNumberOfOwners = 10 },
		{ price = 3549, quantity = 19, numOwnerItems = 5,  containsOwnerItem = true,  totalNumberOfOwners = 5 },
	}
	o = MD.EvaluateSellListings(tPearl, { isComm = true, totalReportedQty = 89, bodyPrice = 916 })
	check(o.state == "none" and o.anchorPrice == 3536 and o.anchorIsSynthetic == false
		and o.isThinHighOutlier == false and o.cleanMarketPrice == 3536,
		"T8b Iridescent Pearl deep market stays none, anchor=3536, cleanMarketPrice=3536")

	-- T8c: 1u spike + 50u bank-storage wall (1u@99g + 50u@999g vs 5g body -> still thin outlier, never capped)
	local tSpikeWall = {
		{ price = 990000,  quantity = 1,  owners = { "Troll" },  totalNumberOfOwners = 1 },
		{ price = 9990000, quantity = 50, owners = { "Banker" }, totalNumberOfOwners = 1 },
	}
	o = MD.EvaluateSellListings(tSpikeWall, { isComm = true, totalReportedQty = 51, bodyPrice = 50000 })
	check(o.state == "none" and o.anchorPrice == 990000 and o.isThinHighOutlier == true and o.cleanMarketPrice == 0,
		"T8c 1u spike ahead of 50u storage wall keeps anchor=990000, flags isThinHighOutlier, cleanMarketPrice=0")

	-- Deep market reset (50u @ 20g from 5 sellers vs 5g body -> none, NOT capped, NOT thin outlier)
	local t8Deep = { { price = 200000, quantity = 50, totalNumberOfOwners = 5 } }
	o = MD.EvaluateSellListings(t8Deep, { isComm = true, totalReportedQty = 50, bodyPrice = 50000 })
	check(o.state == "none" and o.anchorPrice == 200000 and o.anchorIsSynthetic == false
		and o.isThinHighOutlier == false and o.cleanMarketPrice == 200000,
		"Deep market reset keeps live anchor=200000 without capping or outlier flag")

	-- T9: Sandwich attack (1u @ 1g + 1u @ 99g vs 5g body -> skips 1g lowball bait, keeps live 99g anchor, flags isThinHighOutlier)
	local t9 = {
		{ price = 10000,  quantity = 1, owners = { "Attacker" }, totalNumberOfOwners = 1 },
		{ price = 990000, quantity = 1, owners = { "Attacker" }, totalNumberOfOwners = 1 },
	}
	o = MD.EvaluateSellListings(t9, { isComm = true, totalReportedQty = 2, bodyPrice = 50000 })
	check(o.state == "lowball_wick" and o.anchorPrice == 990000 and o.anchorIsSynthetic == false and o.anchorRowIdx == 2,
		"T9 sandwich skips 1g bait to live 99g anchorRowIdx=2 (got " .. tostring(o.state) .. "/" .. tostring(o.anchorPrice) .. ")")
	check(o.skippedTiers == 1 and o.isThinHighOutlier == true and o.rawSpikePrice == 990000 and o.cleanMarketPrice == 0,
		"T9 records skippedTiers=1, isThinHighOutlier=true, rawSpikePrice=990000, cleanMarketPrice=0")

	-- T10(a): 2-listing ambiguity with body confirming Ask #1 (1u @ 1g, 1u @ 10g, body 1g20s)
	local t10 = {
		{ price = 10000,  quantity = 1, owners = { "Real" }, totalNumberOfOwners = 1 },
		{ price = 100000, quantity = 1, owners = { "Troll" }, totalNumberOfOwners = 1 },
	}
	o = MD.EvaluateSellListings(t10, { isComm = false, bodyPrice = 12000 })
	check(o.state == "none" and o.anchorPrice == 10000 and o.skippedTiers == 0,
		"T10a body confirms Ask #1 is real; does not jump to 10g troll")

	-- T10(b): 2-listing ambiguity with no body history (equipment)
	o = MD.EvaluateSellListings(t10, { isComm = false, bodyPrice = nil })
	check(o.state == "thin_spread_info" and o.anchorPrice == 10000 and o.skippedTiers == 0,
		"T10b no body & unclustered Ask #2 -> thin_spread_info, keeps 1g")

	-- T11(a): Equipment without body history, but Ask #2 has 2-listing cluster (1u @ 1g, 2u @ 3g)
	local t11a = {
		{ price = 10000, quantity = 1, owners = { "Baiter" }, totalNumberOfOwners = 1 },
		{ price = 30000, quantity = 1, owners = { "S1" }, totalNumberOfOwners = 1 },
		{ price = 31000, quantity = 1, owners = { "S2" }, totalNumberOfOwners = 1 },
	}
	o = MD.EvaluateSellListings(t11a, { isComm = false, bodyPrice = nil })
	check(o.state == "lowball_wick" and o.anchorPrice == 30000 and o.skippedTiers == 1,
		"T11a clustered Ask #2 skips 1g bait without bodyPrice")

	-- T11(b): Bid-only listing (no buyout) -> never copies raw bid into Buyout
	local t11b = { { price = nil, bidPrice = 100, quantity = 1, owners = { "Bidder" } } }
	o = MD.EvaluateSellListings(t11b, { isComm = false, bodyPrice = nil })
	check(o.state == "bid_only" and o.anchorPrice == 0 and o.firstBidOnlyPrice == 100 and o.cleanMarketPrice == 0,
		"T11b bid-only without bodyPrice sets anchorPrice=0")
	o = MD.EvaluateSellListings(t11b, { isComm = false, bodyPrice = 50000 })
	check(o.state == "bid_only" and o.anchorPrice == 50000 and o.anchorIsSynthetic == true,
		"T11b bid-only with bodyPrice anchors synthetically to bodyPrice")
end)

runTest("EvaluateSellListings: T12 own, own-alt, mixed commodity tiers & self-lowball", function()
	-- T12(a): Own top 5u @ 2g80s, rival 20u @ 2g90s -> live_own
	local t12a = {
		{ price = 28000, quantity = 5,  numOwnerItems = 5, containsOwnerItem = true },
		{ price = 29000, quantity = 20, numOwnerItems = 0, containsOwnerItem = false },
	}
	local o = MD.EvaluateSellListings(t12a, { isComm = true, totalReportedQty = 25, bodyPrice = 29000 })
	check(o.state == "none" and o.anchorIsOwn == true and o.anchorPrice == 28000, "T12a preserves own top match")

	-- T12(b): Own alt 10u @ 10g (via ownAltSet, including Name-Realm suffix), rival 10u @ 10g50s
	local altSet = { mybankalt = "MyBankAlt", currentEcon = "Normal-Horde" }
	local t12b = {
		{ price = 100000, quantity = 10, owners = { "MyBankAlt-Normal" }, totalNumberOfOwners = 1 },
		{ price = 105000, quantity = 10, owners = { "Rival" }, totalNumberOfOwners = 1 },
	}
	o = MD.EvaluateSellListings(t12b, { isComm = true, totalReportedQty = 20, bodyPrice = 100000, ownAltSet = altSet })
	check(o.state == "none" and o.anchorIsOwn == true and o.anchorPrice == 100000, "T12b excludes own alt (with realm) from rival undercut")

	-- Bounded >64 tier book tracks full totalCompQty without overflowing scratch cap
	local bigBook = {}
	for i = 1, 70 do
		bigBook[i] = { price = 10000 + i * 100, quantity = 2, owners = { "Rival" }, totalNumberOfOwners = 1 }
	end
	o = MD.EvaluateSellListings(bigBook, { isComm = true, totalReportedQty = 0, bodyPrice = 10100 })
	check(o.totalCompQty == 140 and o.anchorPrice == 10100 and o.state == "none", "70-tier book tracks all 140 units safely")

	-- T12(c): Mixed commodity tier (5 own + 45 rival @ 10g), bait 1u @ 1g
	local t12c = {
		{ price = 10000,  quantity = 1,  numOwnerItems = 0, containsOwnerItem = false, owners = { "Baiter" }, totalNumberOfOwners = 1 },
		{ price = 100000, quantity = 50, numOwnerItems = 5, containsOwnerItem = true, owners = { "player", "RivalA" }, totalNumberOfOwners = 2 },
	}
	o = MD.EvaluateSellListings(t12c, { isComm = true, totalReportedQty = 51, bodyPrice = 100000 })
	check(o.state == "lowball_wick" and o.anchorPrice == 100000 and o.totalCompQty == 46 and o.ask2Qty == 45,
		"T12c mixed tier keeps compQty=45 and skips 1g bait")

	-- Self-lowball: own 1u @ 1g ahead of rival 20u @ 10g (rev-1 P1 #5: exports ownTopPrice == 10000)
	local tSelf = {
		{ price = 10000,  quantity = 1,  numOwnerItems = 1, containsOwnerItem = true },
		{ price = 100000, quantity = 20, numOwnerItems = 0, containsOwnerItem = false, owners = { "Rival" }, totalNumberOfOwners = 1 },
	}
	o = MD.EvaluateSellListings(tSelf, { isComm = true, totalReportedQty = 21, bodyPrice = 100000 })
	check(o.state == "self_lowball" and o.anchorPrice == 100000 and o.anchorIsOwn == false and o.ownTopPrice == 10000,
		"Self-lowball 1u warns, points to rival 10g, and exports ownTopPrice=10000")
end)

runTest("Break-Even helpers: ComputeBreakEvenCopper & CheckSellBreakEven (T13)", function()
	check(MD.ComputeBreakEvenCopper(95000, 0.05) == 100000, "9g50s cost -> exact 10g BE at 5% cut")
	local be8g = MD.ComputeBreakEvenCopper(80000, 0.05)
	check(be8g == 84211, "8g cost -> exact 84211c BE at 5% cut (got " .. tostring(be8g) .. ")")
	check(math.floor(be8g * 0.95 + 1e-9) >= 80000 and math.floor((be8g - 1) * 0.95 + 1e-9) < 80000,
		"BE is exact minimum copper covering cost")
	check(MD.ComputeBreakEvenCopper(0, 0.05) == 0 and MD.ComputeBreakEvenCopper(nil, 0.05) == 0, "zero/nil cost -> 0")

	-- T13(a): -1% off 10g Ask #2 (9g90s) when cost=9g50s (BE=10g) -> clamped to BE=10g
	local isBelow, costBE, clamped, wasClamped, netUnit, loss, warnShared =
		MD.CheckSellBreakEven(99000, 100000, 95000, 0.05, false, false, false, false)
	check(costBE == 100000 and clamped == 100000 and wasClamped == true and isBelow == true and warnShared == false,
		"T13a undercut-step BE clamp prevents -1% from crossing below BE")

	-- T13(b): Real deep market 6g < BE 84211c -> NOT auto-clamped (unless forceClamp), triggers below_breakeven gate
	isBelow, costBE, clamped, wasClamped, netUnit, loss, warnShared =
		MD.CheckSellBreakEven(60000, 60000, 80000, 0.05, false, false, false, false)
	check(isBelow == true and costBE == 84211 and clamped == 60000 and wasClamped == false, "T13b flags below_breakeven")
	check(netUnit == 57000 and loss == -23000, "T13b exact netUnit and negative lossPerUnit")

	-- T13(b2): Optional forceClamp=true (sellBeFloorClamp) clamps up to costBE
	isBelow, costBE, clamped, wasClamped = MD.CheckSellBreakEven(60000, 60000, 80000, 0.05, false, false, false, true)
	check(clamped == 84211 and wasClamped == true, "forceClamp clamps below-BE price up to costBE")

	-- T13(c): Shared-basis BoE warns without hard block
	isBelow, costBE, clamped, wasClamped, netUnit, loss, warnShared =
		MD.CheckSellBreakEven(60000, 60000, 80000, 0.05, false, false, true, false)
	check(isBelow == false and warnShared == true and clamped == 60000, "T13c shared-basis warns only, no hard block")

	-- T13(d): Loot / zero-cost never blocks
	isBelow, costBE, clamped, wasClamped, netUnit, loss, warnShared =
		MD.CheckSellBreakEven(60000, 60000, 80000, 0.05, true, false, false, true)
	check(isBelow == false and costBE == 0 and warnShared == false and netUnit == 57000 and loss == 0,
		"loot item never triggers BE block")
end)

---------------------------------------------------------------------------------------------------
-- 6. Zero Steady-State GC Allocation Proof (+0.00 KB across 10,000 calls per hot function)
---------------------------------------------------------------------------------------------------
local gcResults = {}

local function measureZeroGC(label, iters, fn)
	-- Warm up scratch buffers once
	fn()
	fn()
	collectgarbage("collect")
	collectgarbage("collect")
	collectgarbage("stop")
	local beforeKB = collectgarbage("count")
	for _ = 1, iters do
		fn()
	end
	local afterKB = collectgarbage("count")
	collectgarbage("restart")
	local deltaKB = afterKB - beforeKB
	gcResults[#gcResults + 1] = { label = label, deltaKB = deltaKB }
	check(deltaKB <= 0.0001, string.format("%s must allocate +0.00 KB over %d calls (got %.6f KB)", label, iters, deltaKB))
end

runTest("Zero-alloc GC proof: 10,000 calls per hot function == +0.00 KB", function()
	local N = 10000
	local out = {}
	local valsSmall = { 10000, 10200, 10500, 9900, 10100, 10400, 990000, 10300, 10250, 10150 }
	local valsLarge = {}
	for i = 1, 30 do valsLarge[i] = 10000 + (i % 7) * 200 end
	valsLarge[30] = 5000000

	local rungsNamed = {
		{ price = 622,  qty = 1,     sellers = 1 },
		{ price = 1122, qty = 120,   sellers = 5 },
		{ price = 1150, qty = 10617, sellers = 40 },
		{ price = 99999, qty = 500,  sellers = 1 },
	}
	local rungsTuple = {
		{ 10000, 1, 1 },
		{ 15000, 1, 1 },
		{ 100000, 50, 5 },
	}
	local h24Real = {
		startHour = 500000,
		prices = {
			[500000] = 1000, [500001] = 950, [500002] = 950, [500003] = 900,
			[500004] = 980,  [500005] = 920, [500006] = 910, [500007] = 890,
		},
	}
	local h24Sparse = {
		prices = { [499010] = 100, [499011] = 99, [499012] = 98, [499013] = 97, [499014] = 96 },
	}
	local sellAltSet = { MyBankAlt = "MyBankAlt", mybankalt = "MyBankAlt" }
	local sellListings = {
		{ price = 10000,  quantity = 1,  owners = { "Baiter" }, totalNumberOfOwners = 1 },
		{ price = 15000,  quantity = 1,  owners = { "Baiter" }, totalNumberOfOwners = 1 },
		{ price = 100000, quantity = 50, owners = { "MyBankAlt" }, totalNumberOfOwners = 1 },
		{ price = 105000, quantity = 40, owners = { "SellerA", "SellerB" }, totalNumberOfOwners = 2 },
		{ price = 990000, quantity = 1,  owners = { "Troll" }, totalNumberOfOwners = 1 },
	}
	local sellOpts = {
		isComm = true,
		totalReportedQty = 93,
		bodyPrice = 100000,
		ownAltSet = sellAltSet,
		costBE = 80000,
	}

	measureZeroGC("NormalizeSeriesInto(n=10)", N, function()
		MD.NormalizeSeriesInto(out, valsSmall, 10, true, true, 10000, false)
	end)
	measureZeroGC("NormalizeSeriesInto(n=30)", N, function()
		MD.NormalizeSeriesInto(out, valsLarge, 30, false, false)
	end)
	measureZeroGC("EvalDepthBodyFloor(named)", N, function()
		MD.EvalDepthBodyFloor(rungsNamed, 4)
	end)
	measureZeroGC("EvalDepthBodyFloor(tuple)", N, function()
		MD.EvalDepthBodyFloor(rungsTuple, 3)
	end)
	measureZeroGC("ComputeUndercutFreq24h(h24)", N, function()
		MD.ComputeUndercutFreq24h(h24Real, 20)
	end)
	measureZeroGC("ComputeUndercutFreq24h(sparse)", N, function()
		MD.ComputeUndercutFreq24h(h24Sparse, 20)
	end)
	measureZeroGC("EvalCompetitionAndFill", N, function()
		MD.EvalCompetitionAndFill(51, 12, 10, 0.20, 6, 0.40, true, 8, 2, 0.005)
	end)
	measureZeroGC("EvaluateSellListings", N, function()
		MD.EvaluateSellListings(sellListings, sellOpts)
	end)
	measureZeroGC("CheckSellBreakEven", N, function()
		MD.CheckSellBreakEven(99000, 100000, 95000, 0.05, false, false, false, false)
	end)
end)

local maxDeltaKB = 0
for i = 1, #gcResults do
	if gcResults[i].deltaKB > maxDeltaKB then
		maxDeltaKB = gcResults[i].deltaKB
	end
end

print(string.format(
	"MARKET_DEFENSE_CORE_OK tests=%d assertions=%d protos=%d topLocals=%d maxLocals=%d maxUpvalues=%d setGlobal=%d maxGcDeltaKB=%.6f",
	testCount, assertions, bcStats.protos, bcStats.topLevelLocals, bcStats.maxLocals, bcStats.maxUpvalues, bcStats.setGlobalCount, maxDeltaKB
))
