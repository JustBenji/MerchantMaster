-- Comprehensive Unit, Track D (T-D01..T-D09), Bytecode & Zero-Alloc GC Suite for CraftSupplyDefense.lua
-- Also verifies Data_Recipes.lua FOREVER_VENDOR_CAP_C + 12 unlimited NPC items and Disenchant.lua normalization.
-- Run with Lua 5.1:
--   lua.exe "F:\Dev\MerchantMaster\tests\test_craft_supply_defense.lua"

local testsDir = ((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./")
local addonDir = testsDir .. "../"

local ns, _, hostEnv = dofile(testsDir .. "host_fixture.lua")
local COUNTS = hostEnv.COUNTS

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
-- 1. Pure ASCII, Lua 5.1 Bytecode Invariants, TOC Ordering & Catalog Count Integrity
---------------------------------------------------------------------------------------------------
local function inspectLua51Bytecode(filePath)
	local fh = assert(io.open(filePath, "rb"))
	local src = fh:read("*a")
	fh:close()
	local nonAscii = 0
	for i = 1, #src do
		if src:byte(i) >= 128 then nonAscii = nonAscii + 1 end
	end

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
			if (inst % 64) == OP_SETGLOBAL then
				setGlobalCount = setGlobalCount + 1
			end
		end
		local constN = readInt(intSize)
		for _ = 1, constN do
			local t = readU8()
			if t == 1 then pos = pos + 1
			elseif t == 3 then pos = pos + numSize
			elseif t == 4 then skipStr()
			end
		end
		local subN = readInt(intSize)
		for _ = 1, subN do readProto(false) end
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
		local pMax = cur
		for i = 1, #events do
			cur = cur + events[i].d
			if cur > pMax then pMax = cur end
		end
		if pMax > maxLocals then maxLocals = pMax end
		if isRoot then topLevelLocals = pMax end
		local upN = readInt(intSize)
		for _ = 1, upN do skipStr() end
	end

	readProto(true)
	return {
		protos = protoCount,
		topLevelLocals = topLevelLocals,
		maxLocals = maxLocals,
		maxUpvalues = maxUpvalues,
		maxStack = maxStack,
		setGlobalCount = setGlobalCount,
		nonAscii = nonAscii,
	}
end

local CD = ns.CraftDefense
local bcCore = nil
local bcDe = nil

runTest("Bytecode, ASCII, OP_SETGLOBAL, TOC placement & catalog counts", function()
	check(type(CD) == "table", "ns.CraftDefense exported")
	check(ns.GetRecipeMoatTier == CD.GetRecipeMoatTier, "ns.GetRecipeMoatTier alias exported")
	check(ns.GetItemMoatTier == CD.GetItemMoatTier, "ns.GetItemMoatTier alias exported")
	check(ns.ClassifyLevelingByproduct == CD.ClassifyLevelingByproduct, "ns.ClassifyLevelingByproduct alias exported")
	check(ns.GetNormalizedReagentCost == CD.GetNormalizedReagentCost, "ns.GetNormalizedReagentCost alias exported")
	check(ns.GetNormalizedCraftCost == CD.GetNormalizedCraftCost, "ns.GetNormalizedCraftCost alias exported")
	check(ns.IsVerifiedBelowMatBargain == CD.IsVerifiedBelowMatBargain, "ns.IsVerifiedBelowMatBargain alias exported")
	check(ns.ComputeHardFloorMetrics == CD.ComputeHardFloorMetrics, "ns.ComputeHardFloorMetrics alias exported")

	bcCore = inspectLua51Bytecode(addonDir .. "CraftSupplyDefense.lua")
	check(bcCore.nonAscii == 0, "CraftSupplyDefense.lua must be pure ASCII (got " .. bcCore.nonAscii .. ")")
	check(bcCore.setGlobalCount == 0, "CraftSupplyDefense.lua OP_SETGLOBAL must be 0 (got " .. bcCore.setGlobalCount .. ")")
	check(bcCore.topLevelLocals < 190, "CraftSupplyDefense.lua topLocals < 190 (got " .. bcCore.topLevelLocals .. ")")
	check(bcCore.maxUpvalues <= 40, "CraftSupplyDefense.lua maxUpvalues <= 40 (got " .. bcCore.maxUpvalues .. ")")
	check(bcCore.maxLocals <= 150, "CraftSupplyDefense.lua maxActiveLocals <= 150 (got " .. bcCore.maxLocals .. ")")

	bcDe = inspectLua51Bytecode(addonDir .. "Disenchant.lua")
	check(bcDe.nonAscii == 0, "Disenchant.lua must be pure ASCII (got " .. bcDe.nonAscii .. ")")
	check(bcDe.setGlobalCount == 0, "Disenchant.lua OP_SETGLOBAL must be 0 (got " .. bcDe.setGlobalCount .. ")")
	check(bcDe.topLevelLocals < 190, "Disenchant.lua topLocals < 190 (got " .. bcDe.topLevelLocals .. ")")
	check(bcDe.maxUpvalues <= 40, "Disenchant.lua maxUpvalues <= 40 (got " .. bcDe.maxUpvalues .. ")")
	check(bcDe.maxLocals <= 150, "Disenchant.lua maxActiveLocals <= 150 (got " .. bcDe.maxLocals .. ")")

	local bcTest = inspectLua51Bytecode(testsDir .. "test_craft_supply_defense.lua")
	check(bcTest.nonAscii == 0, "test_craft_supply_defense.lua must be pure ASCII (got " .. bcTest.nonAscii .. ")")
	check(bcTest.setGlobalCount == 0, "test_craft_supply_defense.lua OP_SETGLOBAL must be 0")

	-- TOC ordering: CraftSupplyDefense.lua right after Professor_Engine.lua and before UI_Theme.lua
	local tocFh = assert(io.open(addonDir .. "MerchantMaster.toc", "r"))
	local lineNo, profLine, csdLine, uiLine, luaCount = 0, nil, nil, nil, 0
	for line in tocFh:lines() do
		lineNo = lineNo + 1
		local trimmed = line:gsub("\r", ""):match("^%s*(.-)%s*$")
		if trimmed ~= "" and trimmed:sub(1, 1) ~= "#" and trimmed:match("%.lua$") then
			luaCount = luaCount + 1
		end
		if trimmed == "Professor_Engine.lua" then profLine = lineNo end
		if trimmed == "CraftSupplyDefense.lua" then csdLine = lineNo end
		if trimmed == "UI_Theme.lua" then uiLine = lineNo end
	end
	tocFh:close()
	check(profLine ~= nil and csdLine == profLine + 1, "CraftSupplyDefense.lua immediately follows Professor_Engine.lua")
	check(uiLine ~= nil and csdLine < uiLine, "CraftSupplyDefense.lua precedes UI_Theme.lua")
	check(COUNTS.tocFiles == 75 and luaCount == 75, "tocFiles == 75 (got " .. tostring(luaCount) .. ")")

	-- Exact catalog counts preserved (Data_Recipes.lua invariants)
	local catN = 0
	for _ in pairs(ns.ALL_CATALOG_IDS or {}) do catN = catN + 1 end
	local campN, bisN = 0, 0
	for i = 1, #(ns.RECIPES or {}) do
		local r = ns.RECIPES[i]
		if r.source == "camp" then campN = campN + 1 end
		if r.isBiS == true then bisN = bisN + 1 end
	end
	check(#ns.RECIPES == 2212, "totalRecipes == 2212 (got " .. #ns.RECIPES .. ")")
	check(campN == 314, "campRecipes == 314 (got " .. campN .. ")")
	check(bisN == 215, "bisRecipes == 215 (got " .. bisN .. ")")
	check(catN == 4391, "catalogIDs == 4391 (got " .. catN .. ")")
end)

---------------------------------------------------------------------------------------------------
-- 2. T-D01: Moat Schema Parity across all 2,212 ns.RECIPES + Named Items + Elastic Ceilings
---------------------------------------------------------------------------------------------------
runTest("T-D01: Moat Tier exact parity across 2,212 recipes & named items", function()
	local allT = { [0] = 0, [1] = 0, [2] = 0, [3] = 0 }
	local sellT = { [0] = 0, [1] = 0, [2] = 0, [3] = 0 }
	local uniqSell = {}
	for i = 1, #ns.RECIPES do
		local rec = ns.RECIPES[i]
		local t = CD.GetRecipeMoatTier(rec)
		allT[t] = allT[t] + 1
		if rec.sellable then
			sellT[t] = sellT[t] + 1
			if rec.outputItemID then
				uniqSell[rec.outputItemID] = true
			end
		end
	end
	check(allT[0] == 721, "All recipes T0 == 721 (got " .. allT[0] .. ")")
	check(allT[1] == 591, "All recipes T1 == 591 (got " .. allT[1] .. ")")
	check(allT[2] == 871, "All recipes T2 == 871 (got " .. allT[2] .. ")")
	check(allT[3] == 29, "All recipes T3 == 29 (got " .. allT[3] .. ")")
	check(sellT[0] == 631 and sellT[1] == 466 and sellT[2] == 539 and sellT[3] == 23,
		string.format("Sellable recipes expected 631/466/539/23, got %d/%d/%d/%d",
			sellT[0], sellT[1], sellT[2], sellT[3]))

	local uniqT = { [0] = 0, [1] = 0, [2] = 0, [3] = 0 }
	local uniqCnt = 0
	for itemID in pairs(uniqSell) do
		uniqCnt = uniqCnt + 1
		local t = CD.GetItemMoatTier(itemID)
		uniqT[t] = uniqT[t] + 1
	end
	check(uniqCnt == 1647, "Unique sellable outputs == 1647 (got " .. uniqCnt .. ")")
	check(uniqT[0] == 625 and uniqT[1] == 463 and uniqT[2] == 539 and uniqT[3] == 20,
		string.format("Unique sellable T0..T3 expected 625/463/539/20, got %d/%d/%d/%d",
			uniqT[0], uniqT[1], uniqT[2], uniqT[3]))

	-- Named items verifying Data_Recipes.lua:4810 mpSrc fix & min(tier) rule
	local t14136, m14136 = CD.GetItemMoatTier(14136) -- Robe of Winter Night (acq="ah", mpSrc="drop_bop")
	check(t14136 == 2 and CD.HasMoatBit(m14136, CD.MBIT_DROP_BOP), "#14136 Robe of Winter Night is T2 DROP_BOP")

	local t18262, m18262 = CD.GetItemMoatTier(18262) -- Elemental Sharpening Stone (acq="ah", mpSrc="drop_bop")
	check(t18262 == 2 and CD.HasMoatBit(m18262, CD.MBIT_DROP_BOP), "#18262 Elemental Sharpening Stone is T2 DROP_BOP")

	for _, id in ipairs({ 19049, 19050, 19047 }) do -- Timbermaw Brawlers / Mantle / Wisdom
		local t, m = CD.GetItemMoatTier(id)
		check(t == 2 and CD.HasMoatBit(m, CD.MBIT_WORLD_REP) and CD.HasMoatBit(m, CD.MBIT_DROP_BOP)
			and not CD.HasMoatBit(m, CD.MBIT_CAMP_REP),
			"#" .. id .. " Timbermaw gear is T2 WORLD_REP + DROP_BOP (not CAMP_REP)")
	end

	local t279258, m279258 = CD.GetItemMoatTier(279258) -- Wild Leather Armor Kit
	check(t279258 == 2 and CD.HasMoatBit(m279258, CD.MBIT_DROP_BOP) and CD.HasMoatBit(m279258, CD.MBIT_CAMP_STATION),
		"#279258 Wild Leather Armor Kit is T2 DROP_BOP + CAMP_STATION")

	local t252462, m252462 = CD.GetItemMoatTier(252462) -- Mystic Thick Armor Kit
	check(t252462 == 2 and CD.HasMoatBit(m252462, CD.MBIT_DROP_BOP), "#252462 Mystic Thick Armor Kit is T2 DROP_BOP")

	local t11371, m11371 = CD.GetItemMoatTier(11371) -- Dark Iron Bar (acq="trainer", mpSrc="quest")
	check(t11371 == 2 and CD.HasMoatBit(m11371, CD.MBIT_QUEST_LOCK) and CD.HasMoatBit(m11371, CD.MBIT_DUNGEON_SF),
		"#11371 Dark Iron Bar is T2 QUEST_LOCK + DUNGEON_SF")

	local t3577 = CD.GetItemMoatTier(3577) -- Gold Bar: Smelt Gold (T0) beats Transmute: Iron to Gold (1h CD)
	check(t3577 == 0, "#3577 Gold Bar resolves to T0 via min(tier) rule")

	local t14342, m14342 = CD.GetItemMoatTier(14342) -- Mooncloth
	check(t14342 == 3 and CD.HasMoatBit(m14342, CD.MBIT_CD_DAILY), "#14342 Mooncloth is T3 CD_DAILY")

	local t18258, m18258 = CD.GetItemMoatTier(18258) -- Gordok Ogre Suit (BoP Ogre Tannin)
	check(t18258 == 3 and CD.HasMoatBit(m18258, CD.MBIT_BOP_REAGENT), "#18258 Gordok Ogre Suit is T3 BOP_REAGENT")

	-- Verify Camp Rep is distinguished from World Rep
	local sawCampRep = false
	for i = 1, #ns.RECIPES do
		local r = ns.RECIPES[i]
		if r.source == "camp" and (r.rep or 0) > 0 then
			local tc, mc = CD.GetRecipeMoatTier(r)
			check(tc == 2 and CD.HasMoatBit(mc, CD.MBIT_CAMP_REP) and not CD.HasMoatBit(mc, CD.MBIT_WORLD_REP),
				"Camp rep recipe uses MBIT_CAMP_REP without MBIT_WORLD_REP")
			checkClose(CD.GetElasticCeilingMult(tc, mc, 20), 1.05, 1e-6, "Camp rep crowded na>=15 ceiling is 1.05")
			checkClose(CD.GetElasticCeilingMult(tc, mc, 5), 1.15, 1e-6, "Camp rep thin na<15 ceiling is 1.15")
			sawCampRep = true
			break
		end
	end
	check(sawCampRep, "Verified at least one camp rep recipe")
	checkClose(CD.GetElasticCeilingMult(0, CD.MBIT_OPEN_TRAINER, 1), 1.00, 1e-6, "T0 ceiling 1.00")
	checkClose(CD.GetElasticCeilingMult(1, CD.MBIT_AH_PATTERN, 1), 1.05, 1e-6, "T1 ceiling 1.05")
	checkClose(CD.GetElasticCeilingMult(2, m19049 or CD.MBIT_WORLD_REP, 30), 1.20, 1e-6, "T2 world rep ceiling 1.20")
	checkClose(CD.GetElasticCeilingMult(3, m14342, 30), 0.0, 1e-6, "T3 exempt ceiling 0")
end)

---------------------------------------------------------------------------------------------------
-- Helper for clean stubbing of Pricing / Snapshot / Live AH state across T-D02..T-D09
---------------------------------------------------------------------------------------------------
local ECON = "Normal-Horde"
local NOW_TS = 1797720000 -- epochDay = 20806, epochHour = 499366
local TODAY_DAY = math.floor(NOW_TS / 86400)
local CUR_HOUR = math.floor(NOW_TS / 3600)

local mockState = {
	snap = {},
	live = {},
	depth = {},
	lots = {},
	h7 = {},
	h24 = {},
	ds = {},
	listed = {},
	market = {},
}

local function resetMocks()
	for k in pairs(mockState.snap) do mockState.snap[k] = nil end
	for k in pairs(mockState.live) do mockState.live[k] = nil end
	for k in pairs(mockState.depth) do mockState.depth[k] = nil end
	for k in pairs(mockState.lots) do mockState.lots[k] = nil end
	for k in pairs(mockState.h7) do mockState.h7[k] = nil end
	for k in pairs(mockState.h24) do mockState.h24[k] = nil end
	for k in pairs(mockState.ds) do mockState.ds[k] = nil end
	for k in pairs(mockState.listed) do mockState.listed[k] = nil end
	for k in pairs(mockState.market) do mockState.market[k] = nil end
	if MerchantMasterDB then
		MerchantMasterDB.liveVendorBuy = {}
		MerchantMasterDB.liveVendorBuyGlobal = {}
		MerchantMasterDB.gfSentiment = nil
	end
	if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
	if ns.ClearDECache then ns.ClearDECache() end
	CD.ClearCache()
end

local function makeHist7d(pricesArr, updatedAt)
	local n = #pricesArr
	local startDay = TODAY_DAY - n
	local p = {}
	for i = 1, n do
		p[startDay + i - 1] = pricesArr[i]
	end
	return { startDay = startDay, prices = p, updatedAt = updatedAt or NOW_TS }
end

local function makeHist24(pricesArr, updatedAt)
	local n = #pricesArr
	local startHour = CUR_HOUR - n
	local p = {}
	for i = 1, n do
		p[startHour + i - 1] = pricesArr[i]
	end
	return { startHour = startHour, prices = p, updatedAt = updatedAt or NOW_TS }
end

-- Save originals and install clean test hooks
local origPricing = ns.Pricing
local origQuerySnap = ns.QueryLocalSnapshot
local origQueryLive = ns.QueryLiveAH
local origGetCanon = ns.GetCanonicalItemPrice
local origGetMkt = ns.GetItemMarketPrice
local origGetFallback = ns.GetFallbackMarketPrice
local origGetLots = ns.GetSavedItemLots
local origGetDailySold = ns.GetDailySold
local origGetNumListed = ns.GetNumListed
local origGetH7 = origPricing and origPricing.GetItemSnapshotHist7d
local origGetH24 = origPricing and origPricing.GetItemSnapshotHist24
local origGetDepthRaw = origPricing and origPricing.GetItemSnapshotDepthRaw
local origGetDepth = origPricing and origPricing.GetItemSnapshotDepth

local function installHooks()
	ns.QueryLocalSnapshot = function(id, econ, field)
		local r = mockState.snap[id]
		if not r then return nil, nil end
		local mb = (r.qty == nil or r.qty > 0) and r.minBuyout or nil
		if field == "minBuyout" then return mb, r end
		return mb or r.marketValue or r.historical, r
	end
	ns.QueryLiveAH = function(id)
		local l = mockState.live[id]
		if not l then return nil, nil, 0 end
		return l.price, l, l.at or 0
	end
	ns.GetCanonicalItemPrice = function(id)
		if mockState.market[id] == false then return {} end
		if mockState.market[id] ~= nil then
			return { price = mockState.market[id], source = "Mock" }
		end
		local l = mockState.live[id]
		local s = mockState.snap[id]
		if l and l.price and (not s or (l.at or 0) >= (s.updatedAt or 0)) then
			return { price = l.price, source = "Live AH" }
		end
		if s and s.minBuyout and s.minBuyout > 0 then
			return { price = s.minBuyout, source = "Snapshot" }
		end
		return {}
	end
	ns.GetItemMarketPrice = function(id)
		if mockState.market[id] == false then return nil, nil end
		if mockState.market[id] ~= nil then return mockState.market[id], "Mock" end
		local can = ns.GetCanonicalItemPrice(id)
		if can and can.price then return can.price, can.source end
		return nil, nil
	end
	ns.GetFallbackMarketPrice = function() return nil, nil end
	ns.GetSavedItemLots = function(id)
		local l = mockState.lots[id]
		if not l then return nil, 0 end
		return l.lots, l.at or 0
	end
	ns.GetDailySold = function(id)
		return mockState.ds[id]
	end
	ns.GetNumListed = function(id)
		if mockState.listed[id] ~= nil then return mockState.listed[id] end
		local s = mockState.snap[id]
		return s and s.qty or nil
	end
	ns.Pricing.GetItemSnapshotHist7d = function(id)
		return mockState.h7[id]
	end
	ns.Pricing.GetItemSnapshotHist24 = function(id)
		return mockState.h24[id]
	end
	ns.Pricing.GetItemSnapshotDepthRaw = function(id)
		return mockState.depth[id]
	end
	ns.Pricing.GetItemSnapshotDepth = function(id)
		return mockState.depth[id]
	end
end

local function restoreHooks()
	ns.QueryLocalSnapshot = origQuerySnap
	ns.QueryLiveAH = origQueryLive
	ns.GetCanonicalItemPrice = origGetCanon
	ns.GetItemMarketPrice = origGetMkt
	ns.GetFallbackMarketPrice = origGetFallback
	ns.GetSavedItemLots = origGetLots
	ns.GetDailySold = origGetDailySold
	ns.GetNumListed = origGetNumListed
	if origPricing then
		origPricing.GetItemSnapshotHist7d = origGetH7
		origPricing.GetItemSnapshotHist24 = origGetH24
		origPricing.GetItemSnapshotDepthRaw = origGetDepthRaw
		origPricing.GetItemSnapshotDepth = origGetDepth
	end
end

installHooks()

---------------------------------------------------------------------------------------------------
-- 3. T-D02: V5 Hybrid-TightFP Leveling-Byproduct Classifier + mpSrc Patch
---------------------------------------------------------------------------------------------------
runTest("T-D02: Leveling Classifier V5 + mpSrc patch", function()
	resetMocks()

	-- Structural blocks (O(1))
	local blkX, rsnX = CD.ClassifyLevelingByproduct(12808, ECON, NOW_TS) -- Essence of Undeath (Alchemy Transmute, cls=7)
	check(blkX == true and rsnX == "STRUCTURAL_XMUTE", "#12808 Alchemy Trade Good transmute blocked as STRUCTURAL_XMUTE")

	local blkL, rsnL = CD.ClassifyLevelingByproduct(8170, ECON, NOW_TS) -- Rugged Leather raw upcycle
	check(blkL == true and rsnL == "STRUCTURAL_RAW_UPCYCLE", "#8170 Rugged Leather blocked as STRUCTURAL_RAW_UPCYCLE")

	-- Find a crafted Quiver (cls == 11) in catalog
	local quiverID = nil
	for id, cls in pairs(ns.ITEM_CLASS or {}) do
		if cls == 11 and ns.RECIPES_BY_OUTPUT[id] and #ns.RECIPES_BY_OUTPUT[id] > 0 then
			quiverID = id
			break
		end
	end
	check(quiverID ~= nil, "Found crafted quiver in catalog")
	local blkQ, rsnQ = CD.ClassifyLevelingByproduct(quiverID, ECON, NOW_TS)
	check(blkQ == true and rsnQ == "STRUCTURAL_QUIVER", "Quiver #" .. quiverID .. " blocked as STRUCTURAL_QUIVER")

	-- Cold-start mpSrc patch: #14136 Robe of Winter Night & #11371 Dark Iron Bar must have sc=3 (MIXED) and ALLOW!
	local blk14136, rsn14136, _, _, _, sc14136 = CD.ClassifyLevelingByproduct(14136, ECON, NOW_TS)
	check(blk14136 == false and sc14136 == 3 and rsn14136 == "COLD_ALLOW",
		"#14136 Robe of Winter Night cold-start allowed with sc=3 (got blk=" .. tostring(blk14136) .. " sc=" .. tostring(sc14136) .. ")")

	local blk11371, rsn11371, _, _, _, sc11371 = CD.ClassifyLevelingByproduct(11371, ECON, NOW_TS)
	check(blk11371 == false and sc11371 == 3 and rsn11371 == "COLD_ALLOW",
		"#11371 Dark Iron Bar cold-start allowed with sc=3 (got blk=" .. tostring(blk11371) .. " sc=" .. tostring(sc11371) .. ")")

	-- Cold-start HIGH_LEVELING (sc >= 5): #2853 Copper Bracers (req=1, trainer, armor elv=2, bs, span=59 -> sc=7)
	local blk2853, rsn2853, _, _, _, sc2853 = CD.ClassifyLevelingByproduct(2853, ECON, NOW_TS)
	check(blk2853 == true and rsn2853 == "COLD_STATIC_HIGH" and sc2853 >= 5,
		"#2853 Copper Bracers cold-start blocked as COLD_STATIC_HIGH (sc=" .. tostring(sc2853) .. ")")

	-- Named healthy low-skill BoP item: #252462 Mystic Thick Armor Kit (req=185 < 275!) must NOT be chronic!
	-- Reagents: 1x Thick Armor Kit (8173), 2x Vision Dust (11137), 2x Mana Potion (3827) -> cc = 1700+1600+400 = 3700c; out = 5000c (1.35x)
	mockState.h7[8173] = makeHist7d({ 1700, 1700, 1700, 1700, 1700 })
	mockState.h7[11137] = makeHist7d({ 800, 800, 800, 800, 800 })
	mockState.h7[3827] = makeHist7d({ 200, 200, 200, 200, 200 })
	mockState.h7[252462] = makeHist7d({ 5000, 5000, 5000, 5000, 5000 })
	local blk252, rsn252, med252, _, n252, sc252 = CD.ClassifyLevelingByproduct(252462, ECON, NOW_TS)
	check(blk252 == false and rsn252 == "ALLOW" and n252 == 5 and sc252 == 2 and med252 > 1.30,
		"#252462 Mystic Thick Armor Kit (req=185) is NOT chronic (blk=" .. tostring(blk252) .. " sc=" .. tostring(sc252) .. ")")

	-- Named healthy endgame items: #279258 Wild Leather Armor Kit & Timbermaw #19049/#19050/#19047
	local blk279, _, _, _, _, sc279 = CD.ClassifyLevelingByproduct(279258, ECON, NOW_TS)
	check(blk279 == false and sc279 < 0, "#279258 Wild Leather Armor Kit is PROTECTED_MOAT (sc=" .. tostring(sc279) .. ")")
	local blk19049, _, _, _, _, sc19049 = CD.ClassifyLevelingByproduct(19049, ECON, NOW_TS)
	local blk19050, _, _, _, _, sc19050 = CD.ClassifyLevelingByproduct(19050, ECON, NOW_TS)
	local blk19047, _, _, _, _, sc19047 = CD.ClassifyLevelingByproduct(19047, ECON, NOW_TS)
	check(blk19049 == false and sc19049 < 0 and blk19050 == false and sc19050 < 0 and blk19047 == false and sc19047 <= 0,
		"Timbermaw #19049/#19050/#19047 not blocked as leveling dumps")

	-- Chronic cap-push armor: #15095 Runic Leather Pants (req=275, skill=300) & #12420 Radiant Leggings (req=280, skill=300)
	-- Runic Leather Pants: 18x Rugged Leather (8170), 12x Runecloth (14047), 2x Enchanted Leather (12810), 1x Rune Thread (14341, vend=5000)
	mockState.h7[8170] = makeHist7d({ 1200, 1200, 1200, 1200, 1200 })
	mockState.h7[14047] = makeHist7d({ 600, 600, 600, 600, 600 })
	mockState.h7[12810] = makeHist7d({ 16000, 16000, 16000, 16000, 16000 })
	mockState.h7[15095] = makeHist7d({ 22000, 22000, 22000, 22000, 22000 }) -- cc = 65800c -> ratio 0.334
	local blk15095, rsn15095, med15095 = CD.ClassifyLevelingByproduct(15095, ECON, NOW_TS)
	check(blk15095 == true and rsn15095 == "HYBRID_MIXED_HIST" and med15095 < 0.40,
		"#15095 Runic Leather Pants blocked as chronic cap-push dump")

	-- Radiant Leggings (#12420): 20x Thorium Bar (12359), 4x Heart of Fire (7077)
	mockState.h7[12359] = makeHist7d({ 2500, 2500, 2500, 2500, 2500 })
	mockState.h7[7077] = makeHist7d({ 6500, 6500, 6500, 6500, 6500 })
	mockState.h7[12420] = makeHist7d({ 30000, 30000, 30000, 30000, 30000 }) -- cc = 76000c -> ratio 0.395
	local blk12420, rsn12420 = CD.ClassifyLevelingByproduct(12420, ECON, NOW_TS)
	check(blk12420 == true and rsn12420 == "HYBRID_MIXED_HIST",
		"#12420 Radiant Leggings blocked as chronic cap-push dump")

	-- BoP-reagent output (#18258 Gordok Ogre Suit) returns NO_VALID_RECIPE (never falsely flagged)
	local blk18258, rsn18258 = CD.ClassifyLevelingByproduct(18258, ECON, NOW_TS)
	check(blk18258 == false and rsn18258 == "NO_VALID_RECIPE", "#18258 BoP-reagent craft returns NO_VALID_RECIPE")
end)

---------------------------------------------------------------------------------------------------
-- 4. T-D03: Live 1u Leather Lowball DoS Immunity & Wild Leather Cloak Healing
---------------------------------------------------------------------------------------------------
runTest("T-D03: 1u Thick/Rugged Leather lowball dust trim & craft healing", function()
	resetMocks()

	-- Rugged Leather (#8170): rung 1 = 1u @ 622c vs rung 2 = 120u @ 1122c, rung 3 = 670u @ 1195c
	mockState.snap[8170] = { minBuyout = 622, marketValue = 1199, historical = 1199, qty = 791, numAuctions = 40, updatedAt = NOW_TS - 300 }
	mockState.depth[8170] = { { price = 622, qty = 1 }, { price = 1122, qty = 120 }, { price = 1195, qty = 670 } }
	mockState.h7[8170] = makeHist7d({ 1180, 1190, 1200, 1195, 1210 })

	local normRug, rawRug, flagsRug = CD.GetNormalizedReagentCost(8170, 30, { econKey = ECON, role = "craft", nowEpoch = NOW_TS })
	check(rawRug == 622, "Rugged Leather rawSpot == 622")
	check(normRug >= 1122, "Rugged Leather dust-stripped craft cost >= 1122c (got " .. tostring(normRug) .. ")")
	check(CD.HasReagentFlag(flagsRug, CD.RFLAG_LOWBALL_TRIM), "Rugged Leather sets RFLAG_LOWBALL_TRIM")

	-- Thick Leather (#4304): rung 1 = 1u @ 100c vs rung 2 = 40u @ 472c
	mockState.snap[4304] = { minBuyout = 100, marketValue = 499, historical = 499, qty = 41, numAuctions = 12, updatedAt = NOW_TS - 300 }
	mockState.depth[4304] = { { price = 100, qty = 1 }, { price = 472, qty = 40 } }
	mockState.h7[4304] = makeHist7d({ 490, 500, 495, 505, 499 })

	local normThk, rawThk, flagsThk = CD.GetNormalizedReagentCost(4304, 16, { econKey = ECON, role = "craft", nowEpoch = NOW_TS })
	check(rawThk == 100, "Thick Leather rawSpot == 100")
	check(normThk >= 472, "Thick Leather dust-stripped craft cost >= 472c (got " .. tostring(normThk) .. ")")
	check(CD.HasReagentFlag(flagsThk, CD.RFLAG_LOWBALL_TRIM), "Thick Leather sets RFLAG_LOWBALL_TRIM")

	-- Wild Leather Cloak (#8215): 16x Thick Leather (4304) + 2x Wildvine (8153) + 2x Cured Thick Hide (8172)
	mockState.snap[8153] = { minBuyout = 31, marketValue = 31, historical = 31, qty = 500, numAuctions = 20, updatedAt = NOW_TS - 300 }
	mockState.snap[8172] = { minBuyout = 1098, marketValue = 1098, historical = 1098, qty = 200, numAuctions = 15, updatedAt = NOW_TS - 300 }
	local normCloak, baseCloak, _, wickCloak, missCloak = CD.GetNormalizedCraftCost(8215, { econKey = ECON, role = "craft", nowEpoch = NOW_TS })
	check(missCloak == 0 and wickCloak == true, "Wild Leather Cloak priced with reagent wick flagged")
	check(baseCloak <= 4000, "Raw Wild Leather Cloak base cost was crushed <= 4000c (got " .. tostring(baseCloak) .. ")")
	check(normCloak >= 9500, "Normalized Wild Leather Cloak heals >= 9500c (got " .. tostring(normCloak) .. ")")
end)

---------------------------------------------------------------------------------------------------
-- 5. T-D04: High Reagent Wick (Conflict M3!), Deadly Scope Sub-Craft Cap, & Mooncloth/Salt Preservation
---------------------------------------------------------------------------------------------------
runTest("T-D04: High reagent wick cap, Deadly Scope sub-craft & Mooncloth/Salt preservation", function()
	resetMocks()

	-- 5a. [274030] Malleable Essence of Nature: 1u @ 1000g, marketValue ALSO 1000g (Conflict M3!), historical = 76g
	mockState.snap[274030] = {
		minBuyout = 10000000,
		marketValue = 10000000,
		historical = 760000,
		qty = 1,
		numAuctions = 1,
		updatedAt = NOW_TS - 300,
	}
	mockState.h7[274030] = makeHist7d({ 750000, 760000, 770000, 760000, 755000 })
	local rgOut = {}
	local normEss, rawEss, flEss = CD.GetNormalizedReagentCost(274030, 5, {
		econKey = ECON,
		role = "floor",
		nowEpoch = NOW_TS,
		out = rgOut,
	})
	check(rawEss == 10000000, "[274030] rawSpot == 1000g")
	check(normEss <= 1140000, "[274030] floor caps at <= 1.50*76g despite marketValue=1000g (got " .. tostring(normEss) .. ")")
	check(CD.HasReagentFlag(flEss, CD.RFLAG_SPIKED) and CD.HasReagentFlag(flEss, CD.RFLAG_THIN_SUPPORT),
		"[274030] flags RFLAG_SPIKED + RFLAG_THIN_SUPPORT")
	check(rgOut.isSpiked == true and rgOut.thinSupport == true, "[274030] opts.out populated zero-alloc")

	-- 5b. [10546] Deadly Scope spoofed @ 50g (qty=1) -> [15995] Thorium Rifle caps via M0/M1 sub-craft <= 5.50g!
	-- Deadly Scope (10546): 1x Mithril Tube (10559), 2x Aquamarine (7909), 2x Thick Leather (4304)
	-- Thorium Rifle (15995): 2x Mithril Tube (10559), 2x Mithril Casing (10561), 2x Thorium Widget (15994), 4x Thorium Bar (12359), 1x Deadly Scope (10546)
	mockState.snap[10546] = { minBuyout = 500000, marketValue = 500000, historical = 500000, qty = 1, numAuctions = 1, updatedAt = NOW_TS - 300 }
	mockState.snap[10559] = { minBuyout = 5000, marketValue = 5000, historical = 5000, qty = 431, numAuctions = 25, updatedAt = NOW_TS - 300 }
	mockState.snap[7909]  = { minBuyout = 4000, marketValue = 4000, historical = 4000, qty = 300, numAuctions = 20, updatedAt = NOW_TS - 300 }
	mockState.snap[4304]  = { minBuyout = 500,  marketValue = 500,  historical = 500,  qty = 9000, numAuctions = 50, updatedAt = NOW_TS - 300 }
	mockState.snap[10561] = { minBuyout = 4000, marketValue = 4000, historical = 4000, qty = 300, numAuctions = 20, updatedAt = NOW_TS - 300 }
	mockState.snap[15994] = { minBuyout = 6000, marketValue = 6000, historical = 6000, qty = 400, numAuctions = 25, updatedAt = NOW_TS - 300 }
	mockState.snap[12359] = { minBuyout = 2100, marketValue = 2100, historical = 2100, qty = 10000, numAuctions = 60, updatedAt = NOW_TS - 300 }

	local normScope, _, flScope = CD.GetNormalizedReagentCost(10546, 1, { econKey = ECON, role = "floor", nowEpoch = NOW_TS })
	-- Sub-craft of Deadly Scope: 5000 + 2*4000 + 2*500 = 14000c; * 1.15 = 16100c
	check(normScope <= 16200 and CD.HasReagentFlag(flScope, CD.RFLAG_SUBCRAFT_CAP),
		"[10546] Deadly Scope capped via M0 sub-craft <= 16200c (got " .. tostring(normScope) .. ")")

	local normRifle, baseRifle, _, wickRifle, missRifle = CD.GetNormalizedCraftCost(15995, { econKey = ECON, role = "floor", nowEpoch = NOW_TS })
	check(missRifle == 0 and wickRifle == true, "[15995] Thorium Rifle priced and flags reagent wick")
	check(baseRifle >= 500000, "Raw Thorium Rifle was inflated >= 50g (got " .. tostring(baseRifle) .. ")")
	check(normRifle <= 55000, "[15995] Thorium Rifle normalized floor <= 5.50g (got " .. tostring(normRifle) .. ")")

	-- 5c. [19050] Mantle of the Timbermaw MUST preserve Mooncloth (#14342, cd=342000/T3) market price (~271.6g), NEVER collapse to Felcloth!
	-- Reagents: 5x Mooncloth (14342), 5x Essence of Earth (7076), 5x Living Essence (12803), 2x Ironweb Spider Silk (14227)
	mockState.snap[14342] = { minBuyout = 500000, marketValue = 500000, historical = 500000, qty = 219, numAuctions = 35, updatedAt = NOW_TS - 300 }
	mockState.snap[14256] = { minBuyout = 8000,   marketValue = 8000,   historical = 8000,   qty = 900, numAuctions = 40, updatedAt = NOW_TS - 300 }
	mockState.snap[7076]  = { minBuyout = 25000,  marketValue = 25000,  historical = 25000,  qty = 300, numAuctions = 25, updatedAt = NOW_TS - 300 }
	mockState.snap[12803] = { minBuyout = 40000,  marketValue = 40000,  historical = 40000,  qty = 250, numAuctions = 25, updatedAt = NOW_TS - 300 }
	mockState.snap[14227] = { minBuyout = 7000,   marketValue = 7000,   historical = 7000,   qty = 500, numAuctions = 30, updatedAt = NOW_TS - 300 }

	local normMoon, _, flMoon = CD.GetNormalizedReagentCost(14342, 5, { econKey = ECON, role = "floor", nowEpoch = NOW_TS })
	check(normMoon == 500000 and not CD.HasReagentFlag(flMoon, CD.RFLAG_SUBCRAFT_CAP),
		"[14342] Mooncloth (cd=342000, T3) is NOT sub-crafted to Felcloth (got " .. tostring(normMoon) .. ")")

	local normMantle, _, tierMantle, _, missMantle = CD.GetNormalizedCraftCost(19050, { econKey = ECON, role = "floor", nowEpoch = NOW_TS })
	-- 5*500000 + 5*25000 + 5*40000 + 2*7000 = 2,839,000c (283.9g)
	check(missMantle == 0 and tierMantle == 2 and normMantle == 2839000,
		"[19050] Mantle of the Timbermaw preserves full Mooncloth craft cost 2839000c (got " .. tostring(normMantle) .. ")")

	-- 5d. Cured Rugged Hide (#15407) uses Refined Deeprock Salt (#15409, cd=255600/T3): must NOT collapse to Deeprock Salt (#8150)!
	mockState.snap[15407] = { minBuyout = 190000, marketValue = 190000, historical = 190000, qty = 150, numAuctions = 20, updatedAt = NOW_TS - 300 }
	mockState.snap[15409] = { minBuyout = 370000, marketValue = 370000, historical = 370000, qty = 100, numAuctions = 20, updatedAt = NOW_TS - 300 }
	mockState.snap[8171]  = { minBuyout = 10000,  marketValue = 10000,  historical = 10000,  qty = 300, numAuctions = 20, updatedAt = NOW_TS - 300 }
	mockState.snap[8150]  = { minBuyout = 2000,   marketValue = 2000,   historical = 2000,   qty = 500, numAuctions = 20, updatedAt = NOW_TS - 300 }
	local normHide = CD.GetNormalizedReagentCost(15407, 2, { econKey = ECON, role = "floor", nowEpoch = NOW_TS })
	-- Sub-craft of Cured Rugged Hide (c=2): (10000 + 370000)/2 = 190000c -> *1.15 = 218500c > 190000c market -> keeps 190000c!
	check(normHide == 190000, "[15407] Cured Rugged Hide preserves 19g Refined Deeprock Salt floor (got " .. tostring(normHide) .. ")")
end)

---------------------------------------------------------------------------------------------------
-- 6. T-D05: Mister Graphed FOREVER_VENDOR_CAP_C, 12 Unlimited NPC Items, Limited-Stock & Live Desync
---------------------------------------------------------------------------------------------------
runTest("T-D05 & T-D07: FOREVER_VENDOR_CAP_C, 12 NPC items, limited-stock & live depth desync", function()
	resetMocks()

	-- All 4 Mister Graphed 50g caps exist and cap even on cold start with 250g AH spot
	check(type(ns.FOREVER_VENDOR_CAP_C) == "table", "ns.FOREVER_VENDOR_CAP_C table exists")
	for _, id in ipairs({ 13468, 12363, 248819, 248822 }) do
		check(ns.FOREVER_VENDOR_CAP_C[id] == 500000, "FOREVER_VENDOR_CAP_C[" .. id .. "] == 500000c")
		mockState.snap[id] = { minBuyout = 2500000, marketValue = 2500000, historical = 2500000, qty = 10, numAuctions = 4, updatedAt = NOW_TS - 300 }
		local capC, rawC, flC, vCapC = CD.GetNormalizedReagentCost(id, 1, { econKey = ECON, role = "floor", nowEpoch = NOW_TS })
		check(rawC == 2500000 and capC == 500000 and vCapC == 500000,
			"Mister Graphed item #" .. id .. " caps 250g -> 50g (got " .. tostring(capC) .. ")")
		check(CD.HasReagentFlag(flC, CD.RFLAG_VENDOR_CAP) and CD.HasReagentFlag(flC, CD.RFLAG_FOREVER_CAP),
			"Mister Graphed item #" .. id .. " sets RFLAG_VENDOR_CAP + RFLAG_FOREVER_CAP")
	end

	-- All 12 unlimited NPC items verified in ns.VENDOR_REAGENTS with exact DB2 1.60.1.71037 unit copper
	local expectedNpc = {
		[6529]  = 50,
		[17020] = 1000,
		[17028] = 700,
		[17029] = 1000,
		[17030] = 2000,
		[17031] = 1000,
		[17032] = 2000,
		[17033] = 2000,
		[17038] = 2000,
		[17194] = 2,
		[17196] = 50,
		[21177] = 150,
	}
	for id, expC in pairs(expectedNpc) do
		check(ns.VENDOR_REAGENTS[id] == expC, "VENDOR_REAGENTS[" .. id .. "] == " .. expC .. " (got " .. tostring(ns.VENDOR_REAGENTS[id]) .. ")")
	end

	-- Limited-stock fix: saved limited=true vendor entry MUST NOT spoof infinite cheap vendor supply
	MerchantMasterDB.liveVendorBuyGlobal[17020] = { basePrice = 100, limited = true }
	mockState.snap[17020] = { minBuyout = 900, marketValue = 900, historical = 900, qty = 200, numAuctions = 15, updatedAt = NOW_TS - 300 }
	local limC, _, flLim = CD.GetNormalizedReagentCost(17020, 5, { econKey = ECON, role = "craft", nowEpoch = NOW_TS })
	check(limC == 900 and CD.HasReagentFlag(flLim, CD.RFLAG_LIMITED_SKIP),
		"Limited-stock saved vendor entry is skipped instead of spoofing 100c (got " .. tostring(limC) .. ")")
	MerchantMasterDB.liveVendorBuyGlobal[17020] = nil

	-- Live-scan vs snapshot depth desync (mk-16 Vector 6 / T-D07):
	-- Stale snapshot depth @ t-600s has 1000c; newer live AH scan @ t-10s jumped 2.5x to 2500c -> invalidate stale depth!
	mockState.snap[248825] = { minBuyout = 1000, marketValue = 1000, historical = 1100, qty = 100, numAuctions = 15, updatedAt = NOW_TS - 600 }
	mockState.depth[248825] = { { price = 1000, qty = 100 } }
	mockState.live[248825] = { price = 2500, qty = 40, at = NOW_TS - 10 }
	local liveC, _, flLive = CD.GetNormalizedReagentCost(248825, 22, { econKey = ECON, role = "craft", nowEpoch = NOW_TS })
	check(CD.HasReagentFlag(flLive, CD.RFLAG_DEPTH_STALE), "Stale snapshot depth invalidated when live scan diverges >15%")
	check(liveC == 2500, "Craft role uses newer live 2500c instead of stale 1000c snapshot depth (got " .. tostring(liveC) .. ")")
end)

---------------------------------------------------------------------------------------------------
-- 7. T-D08: Strict 6-Gate IsVerifiedBelowMatBargain & Reagent-Crash Kill Switch
---------------------------------------------------------------------------------------------------
runTest("T-D08: Strict 6-gate BUY <MAT & reagent-crash kill switch", function()
	resetMocks()

	-- Target: #279258 Wild Leather Armor Kit (22x Fel Leather 248825 + 3x Rune Thread 14341 [vend=5000c])
	-- Fel Leather = 2000c -> normCraftC = 22*2000 + 3*5000 = 44000 + 15000 = 59000c (5.90g)
	-- Output Hist7d = 80000c (8.00g), ds7d = 50, vendorSell = 5000c -> dep8 = 1000c (2.26% at 44250c <= 3%)
	mockState.snap[248825] = { minBuyout = 2000, marketValue = 2000, historical = 2000, qty = 2000, numAuctions = 40, updatedAt = NOW_TS - 300 }
	mockState.depth[248825] = { { price = 2000, qty = 500 }, { price = 2050, qty = 1500 } }
	mockState.h7[248825] = makeHist7d({ 1980, 2000, 2020, 2000, 1990 })
	mockState.snap[14341] = { minBuyout = 5500, marketValue = 5500, historical = 5500, qty = 400, numAuctions = 20, updatedAt = NOW_TS - 300 }
	mockState.h7[14341] = makeHist7d({ 5000, 5000, 5000, 5000, 5000 })
	mockState.snap[279258] = { minBuyout = 80000, marketValue = 80000, historical = 80000, qty = 120, numAuctions = 20, updatedAt = NOW_TS - 300 }
	mockState.h7[279258] = makeHist7d({ 79000, 80000, 81000, 80000, 79500 })
	mockState.ds[279258] = 50.0

	-- Verify exact normalized craft cost first (note: Bartering/Honored may discount Rune Thread slightly if active; force bartering=0)
	MerchantMasterDB.barteringOverride = 0
	MerchantMasterDB.vendorHonoredDiscount = false
	local nCC = CD.GetNormalizedCraftCost(279258, { econKey = ECON, role = "floor", nowEpoch = NOW_TS })
	check(nCC == 59000, "Wild Leather Armor Kit normCraftC == 59000c (got " .. tostring(nCC) .. ")")

	-- Gate 3 fail: -15% (0.85 * 59000 = 50150c) MUST return false!
	local ok15, rsn15 = CD.IsVerifiedBelowMatBargain(279258, 50150, { econKey = ECON, nowEpoch = NOW_TS, vendorSell = 5000 })
	check(ok15 == false and rsn15 == "DISCOUNT_TOO_SHALLOW",
		"-15% below mat rejected as DISCOUNT_TOO_SHALLOW (got " .. tostring(rsn15) .. ")")

	-- All 6 gates PASS: -25% (0.75 * 59000 = 44250c)
	local ok25, rsn25, disc25, cc25, target25, netProf25 =
		CD.IsVerifiedBelowMatBargain(279258, 44250, { econKey = ECON, nowEpoch = NOW_TS, vendorSell = 5000 })
	check(ok25 == true and rsn25 == "VERIFIED_BELOW_MAT",
		"-25% clean non-chronic item passes all 6 gates (got " .. tostring(rsn25) .. ")")
	checkClose(disc25, 25.0, 0.05, "discountPct == 25%")
	check(cc25 == 59000, "normCraftC == 59000")
	check(target25 <= math.floor(59000 * 0.95 + 0.5) and target25 <= math.floor(80000 * 0.98 + 0.5),
		"targetExitC <= min(0.95*normCC, 0.98*outMed7d) (got " .. tostring(target25) .. ")")
	check(netProf25 and netProf25 > 0, "netProfitC > 0 (got " .. tostring(netProf25) .. ")")

	-- Gate 6a: -1 news sentiment on Fel Leather (248825) flips IMMEDIATELY to false!
	MerchantMasterDB.gfSentiment = { i = { [248825] = "-1:" .. tostring(NOW_TS + 86400) .. ":2x leather patch" } }
	local okSent, rsnSent = CD.IsVerifiedBelowMatBargain(279258, 44250, { econKey = ECON, nowEpoch = NOW_TS, vendorSell = 5000 })
	check(okSent == false and rsnSent == "REAGENT_CRASH",
		"-1 news sentiment on reagent kills BUY <MAT immediately (got " .. tostring(rsnSent) .. ")")
	MerchantMasterDB.gfSentiment = nil

	-- Gate 6b: <= -15% 48h reagent price crash flips IMMEDIATELY to false!
	-- 2 days ago Fel Leather was 2600c, today 2000c (-23.1% <= -15%)
	mockState.h7[248825] = makeHist7d({ 2600, 2600, 2600, 2600, 2200 })
	local okDrop, rsnDrop = CD.IsVerifiedBelowMatBargain(279258, 44250, { econKey = ECON, nowEpoch = NOW_TS, vendorSell = 5000 })
	check(okDrop == false and rsnDrop == "REAGENT_CRASH",
		"<= -15% 48h reagent crash kills BUY <MAT immediately (got " .. tostring(rsnDrop) .. ")")
	mockState.h7[248825] = makeHist7d({ 1980, 2000, 2020, 2000, 1990 })

	-- Gate 4: Low liquidity (ds7d = 2 < 5) rejected
	mockState.ds[279258] = 2.0
	local okLiq, rsnLiq = CD.IsVerifiedBelowMatBargain(279258, 44250, { econKey = ECON, nowEpoch = NOW_TS, vendorSell = 5000 })
	check(okLiq == false and rsnLiq == "LOW_LIQUIDITY", "ds7d=2 rejected as LOW_LIQUIDITY")
	mockState.ds[279258] = 50.0

	-- Gate 4: Deposit trap (> 3% without hard floor) rejected
	local okDep, rsnDep = CD.IsVerifiedBelowMatBargain(279258, 44250, { econKey = ECON, nowEpoch = NOW_TS, dep8C = 2500, vendorSell = 5000 })
	check(okDep == false and rsnDep == "DEPOSIT_TRAP", "dep8=5.6% without 50% hard floor rejected as DEPOSIT_TRAP")

	-- Gate 3 Neutral AH: requires X >= 30% (so -25% rejected, -35% passes)
	local okNeu25, rsnNeu25 = CD.IsVerifiedBelowMatBargain(279258, 44250, { econKey = "Normal-Blackwater", isNeutral = true, nowEpoch = NOW_TS, dep8C = 500 })
	check(okNeu25 == false and rsnNeu25 == "DISCOUNT_TOO_SHALLOW", "Neutral AH rejects -25% (requires >=30%)")
	local okNeu35, rsnNeu35 = CD.IsVerifiedBelowMatBargain(279258, 38000, { econKey = "Normal-Blackwater", isNeutral = true, nowEpoch = NOW_TS, dep8C = 500 })
	check(okNeu35 == true and rsnNeu35 == "VERIFIED_BELOW_MAT", "Neutral AH accepts -35.6% clean bargain")

	-- Gate 3 live Neutral AH fallback when econKey == nil (rev-3 P3-1)
	local prevNeutralFn = ns.IsNeutralAHActive
	ns.IsNeutralAHActive = function() return true end
	local okNilNeu25, rsnNilNeu25 = CD.IsVerifiedBelowMatBargain(279258, 44250, { nowEpoch = NOW_TS, dep8C = 500 })
	local okNilNeu35, rsnNilNeu35 = CD.IsVerifiedBelowMatBargain(279258, 38000, { nowEpoch = NOW_TS, dep8C = 500 })
	ns.IsNeutralAHActive = prevNeutralFn
	check(okNilNeu25 == false and rsnNilNeu25 == "DISCOUNT_TOO_SHALLOW",
		"Live Neutral AH (econKey=nil) rejects -25% as DISCOUNT_TOO_SHALLOW (got " .. tostring(rsnNilNeu25) .. ")")
	check(okNilNeu35 == true and rsnNilNeu35 == "VERIFIED_BELOW_MAT",
		"Live Neutral AH (econKey=nil) accepts -35.6% as VERIFIED_BELOW_MAT (got " .. tostring(rsnNilNeu35) .. ")")

	-- Gate 2 nowEpoch forwarding: when h7.updatedAt is omitted, opts.nowEpoch must exclude today's partial slot
	-- Add a today-only spoofed crash slot at TODAY_DAY on #279258 (ratio 0.10) while prior 5 days are healthy (80000 vs 59000)
	local h7NoTs = makeHist7d({ 79000, 80000, 81000, 80000, 79500 })
	h7NoTs.updatedAt = nil
	h7NoTs.prices[TODAY_DAY] = 5000
	mockState.h7[279258] = h7NoTs
	local okFwd, rsnFwd = CD.IsVerifiedBelowMatBargain(279258, 44250, { econKey = ECON, nowEpoch = NOW_TS, vendorSell = 5000 })
	check(okFwd == true and rsnFwd == "VERIFIED_BELOW_MAT",
		"Gate 2 forwards opts.nowEpoch even when h7.updatedAt is nil (got " .. tostring(rsnFwd) .. ")")
	mockState.h7[279258] = makeHist7d({ 79000, 80000, 81000, 80000, 79500 })

	-- Gate 2: Chronic leveling item (#12808 Essence of Undeath) rejected even at -40%
	mockState.snap[7080] = { minBuyout = 50000, marketValue = 50000, historical = 50000, qty = 300, numAuctions = 25, updatedAt = NOW_TS - 300 }
	mockState.h7[7080] = makeHist7d({ 50000, 50000, 50000, 50000, 50000 })
	mockState.h7[12808] = makeHist7d({ 40000, 40000, 40000, 40000, 40000 })
	mockState.ds[12808] = 50.0
	local okLvl, rsnLvl = CD.IsVerifiedBelowMatBargain(12808, 25000, { econKey = ECON, nowEpoch = NOW_TS, dep8C = 100 })
	check(okLvl == false and rsnLvl == "LEVELING_DUMP", "Chronic transmute rejected as LEVELING_DUMP")
end)

---------------------------------------------------------------------------------------------------
-- 8. T-D09: Disenchant Normalization, 3:1 Essence Parity & ComputeHardFloorMetrics
---------------------------------------------------------------------------------------------------
runTest("T-D09: DE mat normalization, 3:1 Essence parity & ComputeHardFloorMetrics", function()
	resetMocks()

	-- 8a. Small Glowing Shard (11138) swept 5.03x: mb=5000, mv=5647 (Conflict M3!), historical=994
	mockState.snap[11138] = { minBuyout = 5000, marketValue = 5647, historical = 994, qty = 50, numAuctions = 10, updatedAt = NOW_TS - 300 }
	mockState.h7[11138] = makeHist7d({ 970, 980, 990, 976, 985 })
	mockState.h24[11138] = makeHist24({ 980, 990, 1000, 5000, 5000 })
	ns.ClearDECache()
	local norm11138, raw11138 = ns.GetNormalizedDEMatPrice(11138, ECON)
	check(raw11138 == 5000, "11138 raw spot == 5000c")
	check(norm11138 ~= nil and norm11138 <= 990, "11138 normalized via h7d/h24/1.15*hist <= 990c (got " .. tostring(norm11138) .. ")")

	-- Even WITHOUT h7/h24, historical*1.15 caps 5000c -> 1143c (ignoring marketValue=5647!)
	mockState.h7[11138] = nil
	mockState.h24[11138] = nil
	ns.ClearDECache()
	local norm11138Hist = ns.GetNormalizedDEMatPrice(11138, ECON)
	check(norm11138Hist == 1143, "11138 caps at floor(994*1.15+0.5)=1143c ignoring marketValue=5647 (got " .. tostring(norm11138Hist) .. ")")

	-- 8b. 3:1 Lesser <-> Greater Essence parity (both directions!)
	-- Greater Mystic Essence (11135) spiked 5.49x to 13605c vs Lesser Mystic Essence (11134) = 826c -> caps at 2478c
	mockState.snap[11134] = { minBuyout = 826,   marketValue = 826,   historical = 826,   qty = 100, numAuctions = 15, updatedAt = NOW_TS - 300 }
	mockState.snap[11135] = { minBuyout = 13605, marketValue = 13605, historical = 13605, qty = 50,  numAuctions = 10, updatedAt = NOW_TS - 300 }
	-- Reverse: Lesser Magic (10938) spiked to 2000c vs Greater Magic (10939) = 1500c -> Lesser caps at 500c
	mockState.snap[10938] = { minBuyout = 2000,  marketValue = 2000,  historical = 2000,  qty = 100, numAuctions = 15, updatedAt = NOW_TS - 300 }
	mockState.snap[10939] = { minBuyout = 1500,  marketValue = 1500,  historical = 1500,  qty = 100, numAuctions = 15, updatedAt = NOW_TS - 300 }
	ns.ClearDECache()
	local pL11134 = ns.GetNormalizedDEMatPrice(11134, ECON)
	local pG11135 = ns.GetNormalizedDEMatPrice(11135, ECON)
	check(pL11134 == 826 and pG11135 == 2478,
		string.format("Mystic 3:1 parity expected 826/2478, got %s/%s", tostring(pL11134), tostring(pG11135)))
	local pL10938 = ns.GetNormalizedDEMatPrice(10938, ECON)
	local pG10939 = ns.GetNormalizedDEMatPrice(10939, ECON)
	check(pL10938 == 500 and pG10939 == 1500,
		string.format("Magic reverse 3:1 parity expected 500/1500, got %s/%s", tostring(pL10938), tostring(pG10939)))

	-- 8c. Thin-book unanchored DE mat rejection (qty <= 3, no h7, no historical) -> nil!
	mockState.snap[20725] = { minBuyout = 9999999, marketValue = 9999999, historical = 0, qty = 2, numAuctions = 1, updatedAt = NOW_TS - 300 }
	ns.ClearDECache()
	check(ns.GetNormalizedDEMatPrice(20725, ECON) == nil, "Unanchored thin qty=2 Nexus Crystal rejected as nil")

	-- 8d. Zero partial-price tolerance on GetFastNormalizedDEValue (Armor q=2 ilvl 12 needs 10940 + 10938)
	mockState.snap[10940] = nil -- Strange Dust unpriced
	ns.ClearDECache()
	local strictNil, _, missCnt = ns.GetFastNormalizedDEValue(4, 2, 12, false, true, ECON)
	check(strictNil == nil and missCnt == 1, "GetFastNormalizedDEValue returns nil when 1 of 2 DE mats unpriced")

	-- Now price Strange Dust -> both priced -> non-nil normalized DE value
	mockState.snap[10940] = { minBuyout = 100, marketValue = 100, historical = 100, qty = 500, numAuctions = 20, updatedAt = NOW_TS - 300 }
	ns.ClearDECache()
	local strictOk, _, missCntOk = ns.GetFastNormalizedDEValue(4, 2, 12, false, true, ECON)
	-- 1.2 * 100 + 0.3 * 500 = 270 gross -> 95% = 257c
	check(strictOk == 257 and missCntOk == 0, "GetFastNormalizedDEValue returns 257c when all mats priced (got " .. tostring(strictOk) .. ")")

	-- Standalone Blackwater Neutral AH fallback in Disenchant.lua (rev-3 P3-1): 270 gross -> 85% = 230c
	local prevCutFn = ns.GetDynamicAHCut
	ns.GetDynamicAHCut = nil
	ns.ClearDECache()
	local strictBw, _, missBw = ns.GetFastNormalizedDEValue(4, 2, 12, false, true, "Normal-Blackwater")
	ns.GetDynamicAHCut = prevCutFn
	ns.ClearDECache()
	check(strictBw == 230 and missBw == 0,
		"Disenchant standalone Blackwater fallback applies 15% Neutral cut -> 230c (got " .. tostring(strictBw) .. ")")

	-- 8e. ComputeHardFloorMetrics: excludes sellSource == "est" epics!
	local hfEst, srcEst, recEst, lossEst, tierEst = CD.ComputeHardFloorMetrics(
		990001, nil, 100000, "est",
		{ vendorSell = 85000, classID = 4, quality = 4, ilvl = 62, econKey = ECON, expDepositBurn = 1000 }
	)
	check(hfEst == 0 and srcEst == "none" and recEst == 0 and lossEst == 101000 and tierEst == "FLOOR_EXPOSED",
		"sellSource=='est' epic excluded from guaranteed vendor floor (got hf=" .. tostring(hfEst) .. " src=" .. tostring(srcEst) .. ")")

	-- 8f. ComputeHardFloorMetrics: bare "item:18340" with dynFlags=3 MUST NOT accept synthetic "live"!
	local hfBare, srcBare, _, _, _, hydBare = CD.ComputeHardFloorMetrics(
		18340, "item:18340", 50000, "live",
		{ dynFlags = 3, vendorSell = 42000, econKey = ECON }
	)
	check(hydBare == true and hfBare == 0 and srcBare == "none",
		"Bare item:18340 with dynFlags=3 rejects synthetic live claim & sets needsLiveHydration=true")

	-- Authentic scaled auction link with dynFlags=3 IS accepted as live-verified!
	local hfScaled, srcScaled, recScaled, lossScaled, tierScaled, hydScaled = CD.ComputeHardFloorMetrics(
		18340, "|Hitem:18340::::::::45::::1:1234|h[Eidolon Talisman]|h", 50000, "live",
		{ dynFlags = 3, vendorSell = 42000, expDepositBurn = 500, econKey = ECON }
	)
	check(hydScaled == false and hfScaled == 42000 and srcScaled == "vendor" and tierScaled == "FLOOR_SAFE"
		and lossScaled == 8500,
		"Scaled link on dynFlags=3 accepts verified live vendor floor 42000c (FLOOR_SAFE)")
	checkClose(recScaled, 84.0, 1e-6, "recoveryPct == 84.0%")

	-- 8g. DE hard floor beats lower vendor sell (DE=257c vs vendor=100c at buy=300c -> 85.7% FLOOR_SAFE)
	local hfDE, srcDE, recDE, lossDE, tierDE = CD.ComputeHardFloorMetrics(
		990002, nil, 300, "db2",
		{ vendorSell = 100, classID = 4, quality = 2, ilvl = 12, econKey = ECON }
	)
	check(hfDE == 257 and srcDE == "de_norm" and tierDE == "FLOOR_SAFE" and lossDE == 43 and recDE > 85.0,
		"Normalized DE floor 257c beats 100c vendor -> de_norm FLOOR_SAFE")

	-- 8h. ComputeHardFloorMetrics auto-resolves DE_ITEM_META.ilvl and DE_EQUIP_PACKED without explicit opts classID/quality/ilvl
	ns.DE_ITEM_META = ns.DE_ITEM_META or {}
	local prevMeta = ns.DE_ITEM_META[990003]
	ns.DE_ITEM_META[990003] = { q = 2, ilvl = 12, c = 4, sc = 1, eq = "INVTYPE_CHEST" }
	local hfMeta, srcMeta = CD.ComputeHardFloorMetrics(990003, nil, 300, "db2", { vendorSell = 100, econKey = ECON })
	ns.DE_ITEM_META[990003] = prevMeta
	check(hfMeta == 257 and srcMeta == "de_norm",
		"ComputeHardFloorMetrics auto-reads DE_ITEM_META.ilvl -> 257c (got " .. tostring(hfMeta) .. ")")

	-- Packed DE_EQUIP_PACKED: q=2, ilvl=12, cBit=1 (Armor=4), sc=1, inv=5 (CHEST)
	-- packed = 2 + 12*8 + 1*4096 + 1*8192 + 5*262144 = 1323106
	ns.DE_EQUIP_PACKED = ns.DE_EQUIP_PACKED or {}
	local prevPack = ns.DE_EQUIP_PACKED[990004]
	ns.DE_EQUIP_PACKED[990004] = 2 + 12 * 8 + 1 * 4096 + 1 * 8192 + 5 * 262144
	local hfPack, srcPack = CD.ComputeHardFloorMetrics(990004, nil, 300, "db2", { vendorSell = 100, econKey = ECON })
	ns.DE_EQUIP_PACKED[990004] = prevPack
	check(hfPack == 257 and srcPack == "de_norm",
		"ComputeHardFloorMetrics auto-decodes DE_EQUIP_PACKED zero-alloc -> 257c (got " .. tostring(hfPack) .. ")")
end)

---------------------------------------------------------------------------------------------------
-- 9. Zero-Alloc Steady-State GC Check (+0.000000 KB over 10,000 calls per hot function!)
---------------------------------------------------------------------------------------------------
local maxGcDeltaKB = 0.0
runTest("Zero-alloc steady-state GC over 10,000 calls per hot function", function()
	resetMocks()
	MerchantMasterDB.barteringOverride = 0
	MerchantMasterDB.vendorHonoredDiscount = false

	-- Warm fixture data for all hot functions
	mockState.snap[248825] = { minBuyout = 2000, marketValue = 2000, historical = 2000, qty = 2000, numAuctions = 40, updatedAt = NOW_TS - 300 }
	mockState.depth[248825] = { { price = 2000, qty = 500 }, { price = 2050, qty = 1500 } }
	mockState.h7[248825] = makeHist7d({ 1980, 2000, 2020, 2000, 1990 })
	mockState.snap[14341] = { minBuyout = 5000, marketValue = 5000, historical = 5000, qty = 400, numAuctions = 20, updatedAt = NOW_TS - 300 }
	mockState.h7[14341] = makeHist7d({ 5000, 5000, 5000, 5000, 5000 })
	mockState.snap[279258] = { minBuyout = 80000, marketValue = 80000, historical = 80000, qty = 120, numAuctions = 20, updatedAt = NOW_TS - 300 }
	mockState.h7[279258] = makeHist7d({ 79000, 80000, 81000, 80000, 79500 })
	mockState.ds[279258] = 50.0
	mockState.snap[10940] = { minBuyout = 100, marketValue = 100, historical = 100, qty = 500, numAuctions = 20, updatedAt = NOW_TS - 300 }
	mockState.snap[10938] = { minBuyout = 500, marketValue = 500, historical = 500, qty = 200, numAuctions = 20, updatedAt = NOW_TS - 300 }
	mockState.snap[10939] = { minBuyout = 1500, marketValue = 1500, historical = 1500, qty = 200, numAuctions = 20, updatedAt = NOW_TS - 300 }
	ns.ClearDECache()

	local rec279 = ns.RECIPES_BY_OUTPUT[279258][1]
	local optsReag = { econKey = ECON, role = "floor", nowEpoch = NOW_TS }
	local optsCraft = { econKey = ECON, role = "floor", nowEpoch = NOW_TS }
	local optsBm = { econKey = ECON, nowEpoch = NOW_TS, vendorSell = 5000 }
	local optsHf = { vendorSell = 100, classID = 4, quality = 2, ilvl = 12, econKey = ECON }
	local scaledLink = "|Hitem:18340::::::::45::::1:1234|h[Eidolon Talisman]|h"

	local function measure10k(label, fn)
		-- Warmup (populate lazy caches once)
		for _ = 1, 20 do fn() end
		collectgarbage("collect")
		collectgarbage("collect")
		collectgarbage("stop")
		-- Prime 1 call post-stop so Lua 5.1 VM L->stack regrows from collectgarbage shrink
		fn()
		local before = collectgarbage("count")
		for _ = 1, 10000 do
			fn()
		end
		local after = collectgarbage("count")
		collectgarbage("restart")
		local delta = after - before
		if delta > maxGcDeltaKB then maxGcDeltaKB = delta end
		check(delta == 0, string.format("%s steady GC over 10,000 calls must be 0 KB (got %.6f KB)", label, delta))
	end

	measure10k("GetRecipeMoatTier", function() CD.GetRecipeMoatTier(rec279) end)
	measure10k("GetItemMoatTier", function() CD.GetItemMoatTier(279258) end)
	measure10k("ClassifyLevelingByproduct", function() CD.ClassifyLevelingByproduct(279258, ECON, NOW_TS) end)
	measure10k("GetNormalizedReagentCost", function() CD.GetNormalizedReagentCost(248825, 22, optsReag) end)
	measure10k("GetNormalizedCraftCost", function() CD.GetNormalizedCraftCost(279258, optsCraft) end)
	measure10k("IsVerifiedBelowMatBargain", function() CD.IsVerifiedBelowMatBargain(279258, 44250, optsBm) end)
	measure10k("ComputeHardFloorMetrics", function() CD.ComputeHardFloorMetrics(18340, scaledLink, 300, "live", optsHf) end)
	measure10k("GetNormalizedDEMatPrice", function() ns.GetNormalizedDEMatPrice(10938, ECON) end)
	measure10k("GetFastNormalizedDEValue", function() ns.GetFastNormalizedDEValue(4, 2, 12, false, true, ECON) end)
end)

restoreHooks()

print(string.format(
	"CRAFT_SUPPLY_DEFENSE_OK tests=%d assertions=%d coreProtos=%d coreTopLoc=%d coreMaxLoc=%d coreMaxUp=%d deTopLoc=%d deMaxLoc=%d deMaxUp=%d setGlobal=0 nonAscii=0 maxGcDeltaKB=%.6f",
	testCount, assertions,
	bcCore.protos, bcCore.topLevelLocals, bcCore.maxLocals, bcCore.maxUpvalues,
	bcDe.topLevelLocals, bcDe.maxLocals, bcDe.maxUpvalues,
	maxGcDeltaKB
))
