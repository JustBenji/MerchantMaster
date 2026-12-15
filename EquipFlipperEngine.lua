-- MerchantMaster: Equipment Flipper Engine
-- Clean-room BoE equipment grouping, 4-tier Average Sell Price hierarchy,
-- acyclic buyer breadth / demand & WoW: Forever deposit-burn scoring,
-- 1/N crafted-glut screening, and closed-loop Market Tests reconciler.
-- Pure Lua 5.1, OP_SETGLOBAL == 0, pure ASCII, zero login decode.

local ADDON, ns = ...
if type(ns) ~= "table" then return end

local EFE = {}
ns.EquipFlipperEngine = EFE

local pairs = pairs
local next = next
local type = type
local tonumber = tonumber
local tostring = tostring
local pcall = pcall
local math_floor = math.floor
local math_ceil = math.ceil
local math_max = math.max
local math_min = math.min
local math_abs = math.abs
local math_huge = math.huge
local string_format = string.format
local string_lower = string.lower
local string_find = string.find
local string_match = string.match
local string_sub = string.sub
local table_sort = table.sort
local table_remove = table.remove
local table_concat = table.concat

---------------------------------------------------------------------------------------------------
-- Constants & Static Lookup Tables
---------------------------------------------------------------------------------------------------

local C = {
	EMPTY_TABLE = {},
	MAX_TESTS = 200,
	PERSONAL_LOOKBACK_DAYS = 21,
	T1_PRICE_LOOKBACK_DAYS = 21,
	EMP_SCORE_LOOKBACK_DAYS = 60,
	RECONCILE_LOOKBACK_DAYS = 60,
	RECONCILE_PRUNE_DAYS = 65,
	HOLD_QUEUE_TTL_SEC = 14 * 86400,
	REPRICE_WINDOW_SEC = 3600,
	COHORT_EMP_MIN_SETTLED = 5,
	PEER_MIN_COHORT = 5,
	PEER_MULT_MIN = 0.20,
	PEER_MULT_MAX = 3.5,
	PEER_MULT_MAX_COLD = 2.5,
	ASK_HAIRCUT = 0.90,
	SINGLE_SELLER_ASK_HAIRCUT = 0.75,
	PEER_COHORT1_HAIRCUT = 0.85,
	PEER_COHORT2_HAIRCUT = 0.70,
	WALL_CLAMP_MULT = 0.98,
	COMP_CEILING_MULT = 0.95,
	CRAFT_GLUT_SUPPLY_MIN = 10,
	CRAFT_GLUT_COST_RATIO = 0.70,
	DEFAULT_FACTION_CUT = 0.05,
	DEFAULT_NEUTRAL_CUT = 0.15,
	MIN_DEPOSIT_COPPER = 100,
	ASYNC_BUDGET_MS = 8.0,
	ASYNC_HEADLESS_CHUNK = 80,
	MAX_STATIC_DEMAND_CACHE = 12000,
	SWEEP_MAX_UNITS = 8,

	DEBUG_SUFFIX_IDS = {
		[14454] = true, -- DB2 debug sentinel "Test"
	},

	VALID_DURATIONS = {
		[2] = true,
		[8] = true,
		[24] = true,
	},

	VALID_LIST_OVERRIDES = {
		good = true,
		bad = true,
		unbanned = true,
	},

	LEVEL_BRACKETS = {
		{ key = "1_19",  label = "1-19",  minLv = 1,  maxLv = 19,  order = 1 },
		{ key = "20_29", label = "20-29", minLv = 20, maxLv = 29,  order = 2 },
		{ key = "30_39", label = "30-39", minLv = 30, maxLv = 39,  order = 3 },
		{ key = "40_49", label = "40-49", minLv = 40, maxLv = 49,  order = 4 },
		{ key = "50_59", label = "50-59", minLv = 50, maxLv = 59,  order = 5 },
		{ key = "60",    label = "60",    minLv = 60, maxLv = 999, order = 6 },
	},

	CATEGORIES = {
		{ key = "cloth",     label = "Cloth",              short = "Cloth",   order = 1 },
		{ key = "leather",   label = "Leather",            short = "Leather", order = 2 },
		{ key = "mail",      label = "Mail",               short = "Mail",    order = 3 },
		{ key = "plate",     label = "Plate",              short = "Plate",   order = 4 },
		{ key = "jewelry",   label = "Jewelry/Cloak/Held", short = "Jewelry", order = 5 },
		{ key = "weapon_1h", label = "1H Weapon",          short = "1H Wpn",  order = 6 },
		{ key = "weapon_2h", label = "2H Weapon",          short = "2H Wpn",  order = 7 },
		{ key = "shield",    label = "Shield",             short = "Shield",  order = 8 },
		{ key = "ranged",    label = "Ranged/Wand",        short = "Ranged",  order = 9 },
	},

	COHORT2_GROUP = {
		cloth = "caster_armor",
		leather = "agi_armor",
		mail = "agi_armor",
		plate = "plate_armor",
		jewelry = "jewelry",
		weapon_1h = "weapons",
		weapon_2h = "weapons",
		shield = "shield",
		ranged = "ranged",
	},

	ARMOR_RANK = {
		cloth = 1,
		leather = 2,
		mail = 3,
		plate = 4,
	},

	COMP_SLOT_MAP = {
		INVTYPE_HEAD = "Head",
		INVTYPE_NECK = "Neck",
		INVTYPE_SHOULDER = "Shoulder",
		INVTYPE_CHEST = "Chest",
		INVTYPE_ROBE = "Chest",
		INVTYPE_WAIST = "Waist",
		INVTYPE_LEGS = "Legs",
		INVTYPE_FEET = "Feet",
		INVTYPE_WRIST = "Wrist",
		INVTYPE_HAND = "Hands",
		INVTYPE_FINGER = "Finger",
		INVTYPE_TRINKET = "Trinket",
		INVTYPE_CLOAK = "Back",
		INVTYPE_WEAPON = "1H_MH",
		INVTYPE_WEAPONMAINHAND = "1H_MH",
		INVTYPE_WEAPONOFFHAND = "Weapon_OH",
		INVTYPE_2HWEAPON = "2H",
		INVTYPE_SHIELD = "Shield",
		INVTYPE_HOLDABLE = "Holdable",
		INVTYPE_RANGED = "Bow",
		INVTYPE_THROWN = "Thrown",
		INVTYPE_RELIC = "Relic",
	},

	RANGEDRIGHT_COMP_SLOTS = {
		[3] = "Gun",
		[18] = "Crossbow",
		[19] = "Wand",
	},

	CLASS_WEAPON_SUBS = {
		WARRIOR = { [0]=1,[1]=1,[2]=1,[3]=1,[4]=1,[5]=1,[6]=1,[7]=1,[8]=1,[10]=1,[13]=1,[15]=1,[16]=1,[18]=1 },
		PALADIN = { [0]=1,[1]=1,[4]=1,[5]=1,[6]=1,[7]=1,[8]=1 },
		HUNTER  = { [0]=1,[1]=1,[2]=1,[3]=1,[6]=1,[7]=1,[8]=1,[10]=1,[13]=1,[15]=1,[16]=1,[18]=1 },
		ROGUE   = { [0]=1,[2]=1,[3]=1,[4]=1,[7]=1,[13]=1,[15]=1,[16]=1,[18]=1 },
		PRIEST  = { [4]=1,[10]=1,[15]=1,[19]=1 },
		SHAMAN  = { [0]=1,[1]=1,[4]=1,[5]=1,[10]=1,[13]=1,[15]=1 },
		MAGE    = { [7]=1,[10]=1,[15]=1,[19]=1 },
		WARLOCK = { [7]=1,[10]=1,[15]=1,[19]=1 },
		DRUID   = { [4]=1,[5]=1,[6]=1,[10]=1,[13]=1,[15]=1 },
	},

	LEGACY_OPP_SORT_MAP = {
		avgSellCopper = "targetEvalPrice",
		expDepositBurn = "dmr",
		baseSalesPerDay = "demandScore",
		roiPct = "netProfit",
	},

	SWEEP_SORT_REMAP = {
		liveCount = "sweepQty",
		buyCopper = "totalBuyCopper",
		targetEvalPrice = "totalSellCopper",
		avgSellCopper = "totalSellCopper",
		netProfit = "sweepNetProfit",
	},

	DEFAULTS = {
		maxBuyCopper = 500000,      -- 50g
		minProfitCopper = 10000,    -- 1g
		minRoiPct = 25,             -- 25%
		hideDepositTraps = true,
		hideCraftedGlut = true,
		maxStock = 5,               -- 0 = Unlimited
		listFilter = "all",         -- "all" | "good" | "bad"
		sweepMode = false,
		durationHours = 8,          -- 2 | 8 | 24
		tierFilter = "all",         -- "all" | "proven" | "ask" | "peer" | "test"
		bracketFilter = "all",
		categoryFilter = "all",
		extensionFilter = "all",
		groupBy = "brackets",       -- "brackets" | "categories" | "extensions"
		dmrTrapThreshold = 0.35,
	},

	COSMETIC_EQUIPLOCS = {
		INVTYPE_BAG = true,
		INVTYPE_BODY = true,
		INVTYPE_TABARD = true,
		INVTYPE_AMMO = true,
		INVTYPE_QUIVER = true,
	},

	JEWELRY_EQUIPLOCS = {
		INVTYPE_NECK = true,
		INVTYPE_FINGER = true,
		INVTYPE_TRINKET = true,
		INVTYPE_CLOAK = true,
		INVTYPE_HOLDABLE = true,
	},

	RANGED_EQUIPLOCS = {
		INVTYPE_RANGED = true,
		INVTYPE_RANGEDRIGHT = true,
		INVTYPE_THROWN = true,
		INVTYPE_RELIC = true,
	},

	WEAPON_1H_EQUIPLOCS = {
		INVTYPE_WEAPON = true,
		INVTYPE_WEAPONMAINHAND = true,
		INVTYPE_WEAPONOFFHAND = true,
	},

	ARMOR_SUB_TO_CAT = {
		[1] = "cloth",
		[2] = "leather",
		[3] = "mail",
		[4] = "plate",
	},

	TANK_DEF_GUARD_CATS = {
		jewelry = true,
		weapon_1h = true,
		weapon_2h = true,
		ranged = true,
	},

	ALL_MAX_PROFS = {
		[171] = 999, [164] = 999, [333] = 999, [202] = 999, [165] = 999,
		[197] = 999, [186] = 999, [185] = 999, [129] = 999, [40] = 999,
		[20219] = 999, [20222] = 999, [9788] = 999, [9787] = 999,
		[10656] = 999, [10658] = 999, [10660] = 999,
		alchemy = 999, blacksmithing = 999, enchanting = 999, engineering = 999,
		leatherworking = 999, tailoring = 999, mining = 999, cooking = 999,
		firstaid = 999, poisons = 999,
	},

	CLASS_ORDER = {
		"WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST",
		"SHAMAN", "MAGE", "WARLOCK", "DRUID",
	},

	CLASS_BITS = {
		1, 2, 4, 8, 16, 32, 64, 128, 256,
	},

	ROLE_ORDER = {
		"caster", "healer", "physical", "tank",
	},

	CLASS_SCHOOL_ROLES = {
		WARRIOR = { { "melee", "physical" }, { "tank", "tank" } },
		PALADIN = { { "holy", "caster" }, { "healing", "healer" }, { "melee", "physical" }, { "tank", "tank" } },
		HUNTER  = { { "ranged", "physical" }, { "melee", "physical" } },
		ROGUE   = { { "melee", "physical" } },
		PRIEST  = { { "shadow", "caster" }, { "holy", "caster" }, { "healing", "healer" } },
		SHAMAN  = { { "nature", "caster" }, { "fire", "caster" }, { "healing", "healer" }, { "melee", "physical" } },
		MAGE    = { { "frost", "caster" }, { "fire", "caster" }, { "arcane", "caster" } },
		WARLOCK = { { "shadow", "caster" }, { "fire", "caster" } },
		DRUID   = { { "nature", "caster" }, { "arcane", "caster" }, { "healing", "healer" }, { "melee", "physical" }, { "tank", "tank" } },
	},

	ROLE_NORM_SCALE = {
		caster = 0.65,
		healer = 0.65,
		physical = 1.10,
		tank = 4.0,
	},

	TIER_FILTER_TO_NUM = {
		proven = 1, t1 = 1, ["1"] = 1,
		ask = 2,    t2 = 2, ["2"] = 2,
		peer = 3,   t3 = 3, ["3"] = 3,
		test = 4,   t4 = 4, ["4"] = 4,
	},

	PERSONAL_EVENT_TYPES = {
		AH_SELL = true,
		AH_EXPIRE = true,
		AH_CANCEL = true,
		AH_POST = true,
		AH_BUY = true,
		TRADE_BUY = true,
		COD_BUY = true,
	},

	PERSONAL_BUY_TYPES = {
		AH_BUY = true,
		TRADE_BUY = true,
		COD_BUY = true,
	},

	RECONCILE_EVENT_TYPES = {
		AH_POST = true,
		AH_CANCEL = true,
		AH_EXPIRE = true,
		AH_SELL = true,
	},
}

C.LEVEL_BRACKET_BY_KEY = {}
for i = 1, #C.LEVEL_BRACKETS do
	local b = C.LEVEL_BRACKETS[i]
	C.LEVEL_BRACKET_BY_KEY[b.key] = b
end

C.CATEGORY_BY_KEY = {}
for i = 1, #C.CATEGORIES do
	local cat = C.CATEGORIES[i]
	C.CATEGORY_BY_KEY[cat.key] = cat
end

EFE.LEVEL_BRACKETS = C.LEVEL_BRACKETS
EFE.LEVEL_BRACKET_BY_KEY = C.LEVEL_BRACKET_BY_KEY
EFE.CATEGORIES = C.CATEGORIES
EFE.CATEGORY_BY_KEY = C.CATEGORY_BY_KEY
EFE.DEFAULTS = C.DEFAULTS
EFE.ALL_MAX_PROFS = C.ALL_MAX_PROFS
EFE.CLASS_SCHOOL_ROLES = C.CLASS_SCHOOL_ROLES

---------------------------------------------------------------------------------------------------
-- Internal Mutable State (Never Touches ArmoryData at File Load)
---------------------------------------------------------------------------------------------------

local S = {
	datasetCache = nil,          -- { cacheKey = str, dataset = tbl }
	personalCacheByEcon = {},    -- [econKey] = { fromDay, todayDay, ledgerVer, storeDB, testRev, dayEvents, dayEids, daySigs, index, cohorts }
	testRev = 1,                 -- monotonic counter bumped on any test mutation
	listRev = 1,                 -- monotonic counter bumped on any manual Good/Bad list mutation
	nextTestSeqByEcon = {},      -- [econKey] = highest integer suffix issued
	testSeqTableRef = {},        -- [econKey] = SavedVariables list table ref last scanned
	canonicalSuffixMap = nil,    -- lazily built on demand via ArmoryData.GetCanonicalSuffixes()
	staticDemandCache = {},      -- [itemID:ilvl:suffixID] = static class/role/statPoints (preserved across Invalidate)
	staticDemandCount = 0,
	staticDemandFnRefs = { isWearable = nil, schoolPower = nil },
	craftCache = { key = nil, map = {} },
	asyncToken = 0,              -- incremented on CancelAsyncBuild / Invalidate / new BuildDatasetAsync
}

---------------------------------------------------------------------------------------------------
-- Secret-Value, Numeric, Time & DB Safety Helpers
---------------------------------------------------------------------------------------------------

local H = {}

function H.readable(v)
	local isSec = _G.issecretvalue
	if isSec and isSec(v) then return false end
	if type(v) == "table" then
		local isSecTbl = _G.issecrettable
		if isSecTbl and isSecTbl(v) then return false end
	end
	return true
end

function H.safeNum(v, allowNeg)
	if not H.readable(v) or type(v) ~= "number" then return nil end
	if v ~= v or v == math_huge or v == -math_huge then return nil end
	if not allowNeg and v < 0 then return nil end
	return v
end

function H.safeStr(v)
	if not H.readable(v) or type(v) ~= "string" then return nil end
	return v
end

function H.safeTbl(v)
	if H.readable(v) and type(v) == "table" then return v end
	return nil
end

function H.clamp(v, lo, hi)
	if v < lo then return lo end
	if v > hi then return hi end
	return v
end

function H.trim(s)
	if type(s) ~= "string" then return "" end
	return string_match(s, "^%s*(.-)%s*$") or ""
end

function H.nowTimestamp()
	local fn = _G.time
	if type(fn) == "function" then
		local ok, ts = pcall(fn)
		local n = ok and H.safeNum(ts) or nil
		if n then return math_floor(n) end
	end
	if os and type(os.time) == "function" then
		local ok, ts = pcall(os.time)
		local n = ok and H.safeNum(ts) or nil
		if n then return math_floor(n) end
	end
	return 0
end

function H.getStore()
	local an = H.safeTbl(ns.Analytics)
	local store = an and H.safeTbl(an.Store) or nil
	return store
end

function H.bitBand(a, b)
	local bitLib = _G.bit
	if bitLib and type(bitLib.band) == "function" then
		return bitLib.band(a, b)
	end
	local res = 0
	local bitVal = 1
	a = math_floor(a or 0)
	b = math_floor(b or 0)
	while a > 0 and b > 0 do
		if (a % 2 == 1) and (b % 2 == 1) then
			res = res + bitVal
		end
		a = math_floor(a / 2)
		b = math_floor(b / 2)
		bitVal = bitVal * 2
	end
	return res
end

function H.getBoECatalog()
	return H.safeTbl(ns.BoECatalog)
end

function H.resolveStaticItem(itemID, st)
	local bc = st and st.boeCat or H.getBoECatalog()
	if bc and type(bc.GetItem) == "function" then
		local rec = bc.GetItem(itemID)
		if rec then
			return rec
		end
	end
	local ad = st and st.ad or H.safeTbl(ns.ArmoryData)
	if ad and type(ad.GetItem) == "function" then
		local adLoaded = (type(ad.IsLoaded) == "function" and ad.IsLoaded() == true)
		if bc == nil or adLoaded then
			return ad.GetItem(itemID)
		end
	end
	return nil
end

function H.getDB(ensureTables)
	local db = H.safeTbl(_G.MerchantMasterDB)
	if not db then return nil end
	if ensureTables then
		if not H.safeTbl(db.equipFlipperTests) then
			db.equipFlipperTests = {}
		end
		if not H.safeTbl(db.equipFlipperReconciledEids) then
			db.equipFlipperReconciledEids = {}
		end
		if not H.safeTbl(db.equipFlipperLists) then
			db.equipFlipperLists = {}
		end
	end
	return db
end

function H.resolveEconKey(ctxOrKey)
	local tbl = H.safeTbl(ctxOrKey)
	if tbl then
		local k = H.safeStr(tbl.econKey)
		if k and k ~= "" then return k end
		local info = H.safeTbl(tbl.econInfo)
		if info then
			local ek = H.safeStr(info.effectiveKey) or H.safeStr(info.key)
			if ek and ek ~= "" then return ek end
		end
	else
		local s = H.safeStr(ctxOrKey)
		if s and s ~= "" then return s end
	end
	local adb = H.safeTbl(ns.ArmoryDB)
	if adb and type(adb.ResolveEconKey) == "function" then
		local ok, ek = pcall(adb.ResolveEconKey, ctxOrKey)
		local s = ok and H.safeStr(ek) or nil
		if s and s ~= "" then return s end
	end
	if type(ns.DetectActiveEconomy) == "function" then
		local ok, ek = pcall(ns.DetectActiveEconomy)
		local s = ok and H.safeStr(ek) or nil
		if s and s ~= "" then return s end
	end
	return nil
end

function H.resolveNeutralAndCut(econKey)
	local ek = H.safeStr(econKey)
	local se = H.safeTbl(ns.SniperEngine)
	local explicitNeutral = false
	if type(ns.IsNeutralEconKey) == "function" then
		local okN, flagN = pcall(ns.IsNeutralEconKey, ek)
		explicitNeutral = (okN and H.readable(flagN) and flagN == true)
	elseif ek and ek ~= "" then
		local low = string_lower(ek)
		explicitNeutral = (low == "neutral") or (low == "blackwater")
			or (string_find(low, ":neutral", 1, true) ~= nil)
			or (string_find(low, "-neutral", 1, true) ~= nil)
			or (string_find(low, ":blackwater", 1, true) ~= nil)
			or (string_find(low, "-blackwater", 1, true) ~= nil)
	end
	local db = (type(ns.GetDB) == "function" and H.safeTbl(ns.GetDB())) or H.getDB(false)
	local dbEcon = db and H.safeStr(db.economy) or nil
	local isAuto = (not db or dbEcon == nil or dbEcon == "" or dbEcon == "auto")
	local liveNeutral = false
	if isAuto and se and type(se.IsNeutralAH) == "function" then
		local ok, flag = pcall(se.IsNeutralAH)
		if ok and H.readable(flag) and flag == true then
			liveNeutral = true
		end
	end
	local isNeutral = explicitNeutral or liveNeutral
	local neutralCut = (se and H.safeNum(se.NEUTRAL_AH_CUT)) or C.DEFAULT_NEUTRAL_CUT
	local factionCut = (se and H.safeNum(se.FACTION_AH_CUT)) or C.DEFAULT_FACTION_CUT
	return isNeutral, isNeutral and neutralCut or factionCut
end

function H.getCompSlot(equipLoc, cid, sub)
	if not equipLoc or equipLoc == "" then return nil end
	if equipLoc == "INVTYPE_RANGEDRIGHT" then
		return (sub ~= nil and C.RANGEDRIGHT_COMP_SLOTS[sub]) or "RangedRight"
	end
	return C.COMP_SLOT_MAP[equipLoc]
end

function H.getSellPriceKind(cid, sub, equipLoc)
	if equipLoc == "INVTYPE_2HWEAPON" then
		return "weapon_2h"
	end
	if cid == 2 or equipLoc == "INVTYPE_SHIELD" or equipLoc == "INVTYPE_HOLDABLE" then
		return "weapon_1h"
	end
	if cid == 4 and (sub == 3 or sub == 4)
		and (equipLoc == "INVTYPE_HEAD" or equipLoc == "INVTYPE_CHEST"
			or equipLoc == "INVTYPE_LEGS" or equipLoc == "INVTYPE_ROBE") then
		return "armor_heavy"
	end
	if equipLoc == "INVTYPE_NECK" or equipLoc == "INVTYPE_FINGER" or equipLoc == "INVTYPE_TRINKET" then
		return "jewelry"
	end
	return "armor_std"
end

function H.normalizeDuration(hours)
	local h = H.safeNum(hours)
	if h and C.VALID_DURATIONS[h] then
		return h
	end
	return C.DEFAULTS.durationHours
end

function H.computeForeverDeposit(vendorSell, qty, durationHours, isNeutral)
	local vs = math_max(0, math_floor(H.safeNum(vendorSell) or 0))
	local cnt = math_max(1, math_floor(H.safeNum(qty) or 1))
	local hrs = H.normalizeDuration(durationHours)
	local neutral = (isNeutral == true)
	local fn = ns.GetForeverAuctionDeposit
	if type(fn) ~= "function" then
		local se = H.safeTbl(ns.SniperEngine)
		fn = se and se.GetForeverAuctionDeposit or nil
	end
	if type(fn) == "function" then
		local ok, dep = pcall(fn, vs, cnt, hrs, neutral)
		local d = ok and H.safeNum(dep) or nil
		if d and d > 0 then
			return math_max(C.MIN_DEPOSIT_COPPER, math_floor(d + 0.5))
		end
	end
	local rate = neutral and 25 or 5
	local raw = math_floor(vs * cnt * rate * hrs / 200)
	return math_max(C.MIN_DEPOSIT_COPPER, raw)
end

function H.computeFastForeverDeposit(vendorSell, qty, durationHours, isNeutral, cachedDepositFn)
	local vs = math_max(0, math_floor(H.safeNum(vendorSell) or 0))
	local cnt = math_max(1, math_floor(H.safeNum(qty) or 1))
	local hrs = (durationHours == 2 or durationHours == 8 or durationHours == 24) and durationHours or C.DEFAULTS.durationHours
	local neutral = (isNeutral == true)
	if type(cachedDepositFn) == "function" then
		local ok, dep = pcall(cachedDepositFn, vs, cnt, hrs, neutral)
		local d = ok and H.safeNum(dep) or nil
		if d and d > 0 then
			return math_max(C.MIN_DEPOSIT_COPPER, math_floor(d + 0.5))
		end
	end
	local rate = neutral and 25 or 5
	local raw = math_floor(vs * cnt * rate * hrs / 200)
	return math_max(C.MIN_DEPOSIT_COPPER, raw)
end

function H.medianInt(vals, sortInPlace)
	if not vals then return nil end
	local n = #vals
	if n == 0 then return nil end
	if n == 1 then return math_floor(vals[1]) end
	local copy
	if sortInPlace then
		copy = vals
	else
		copy = {}
		for i = 1, n do
			copy[i] = vals[i]
		end
	end
	table_sort(copy)
	if n % 2 == 1 then
		return math_floor(copy[math_floor(n / 2) + 1])
	end
	local hi = n / 2
	return math_floor((copy[hi] + copy[hi + 1]) / 2)
end

function H.medianFloat(vals, sortInPlace)
	if not vals then return nil end
	local n = #vals
	if n == 0 then return nil end
	if n == 1 then return vals[1] end
	local copy
	if sortInPlace then
		copy = vals
	else
		copy = {}
		for i = 1, n do
			copy[i] = vals[i]
		end
	end
	table_sort(copy)
	if n % 2 == 1 then
		return copy[math_floor(n / 2) + 1]
	end
	local hi = n / 2
	return (copy[hi] + copy[hi + 1]) / 2
end

function H.trimmedMedianInt(vals, sortInPlace)
	if not vals then return nil end
	local n = #vals
	if n == 0 then return nil end
	if n == 1 then return math_floor(vals[1]) end
	local copy
	if sortInPlace then
		copy = vals
	else
		copy = {}
		for i = 1, n do
			copy[i] = vals[i]
		end
	end
	table_sort(copy)
	local lo, hi = 1, n
	if n >= 5 then
		local trim = math_max(1, math_floor(n * 0.10))
		lo = trim + 1
		hi = n - trim
	end
	local m = hi - lo + 1
	if m <= 0 then
		return math_floor(copy[math_floor(n / 2) + 1])
	end
	if m % 2 == 1 then
		return math_floor(copy[lo + math_floor(m / 2)])
	end
	local mid = lo + (m / 2) - 1
	return math_floor((copy[mid] + copy[mid + 1]) / 2)
end

function H.trimmedMedianFloat(vals)
	if not vals then return nil end
	local n = #vals
	if n == 0 then return nil end
	if n == 1 then return vals[1] end
	local copy = {}
	for i = 1, n do
		copy[i] = vals[i]
	end
	table_sort(copy)
	local lo, hi = 1, n
	if n >= 5 then
		local trim = math_max(1, math_floor(n * 0.10))
		lo = trim + 1
		hi = n - trim
	end
	local m = hi - lo + 1
	if m <= 0 then
		return copy[math_floor(n / 2) + 1]
	end
	if m % 2 == 1 then
		return copy[lo + math_floor(m / 2)]
	end
	local mid = lo + (m / 2) - 1
	return (copy[mid] + copy[mid + 1]) / 2
end

function H.formatCopperShort(copper)
	local c = H.safeNum(copper, true)
	if not c then return "-" end
	local neg = c < 0
	c = math_floor(math_abs(c) + 0.5)
	local g = math_floor(c / 10000)
	local s = math_floor((c % 10000) / 100)
	local rem = c % 100
	local out
	if g > 0 then
		if s > 0 then
			out = string_format("%dg %ds", g, s)
		else
			out = string_format("%dg", g)
		end
	elseif s > 0 then
		if rem > 0 then
			out = string_format("%ds %dc", s, rem)
		else
			out = string_format("%ds", s)
		end
	else
		out = string_format("%dc", rem)
	end
	return neg and ("-" .. out) or out
end

function H.dayKeyOffset(store, nowTs, offsetDays)
	local todayKey = store.DayKey(nowTs)
	if type(store.DayKeyToDayNum) == "function" and type(store.DayNumToDayKey) == "function" then
		local todayNum = store.DayKeyToDayNum(todayKey)
		if todayNum then
			local shifted = store.DayNumToDayKey(todayNum - offsetDays)
			if shifted then
				return shifted, todayKey
			end
		end
	end
	return store.DayKey(nowTs - offsetDays * 86400), todayKey
end

---------------------------------------------------------------------------------------------------
-- Classification, Suffix Normalization & Stat Merging
---------------------------------------------------------------------------------------------------

function EFE.GetLevelBracket(effLv)
	local lv = H.safeNum(effLv, true)
	if not lv then lv = 1 end
	lv = math_floor(lv)
	if lv <= 19 then
		return "1_19", "1-19"
	elseif lv <= 29 then
		return "20_29", "20-29"
	elseif lv <= 39 then
		return "30_39", "30-39"
	elseif lv <= 49 then
		return "40_49", "40-49"
	elseif lv <= 59 then
		return "50_59", "50-59"
	end
	return "60", "60"
end

function EFE.GetCategory(itemRec)
	local rec = H.safeTbl(itemRec)
	if not rec then return nil end

	-- 1. Reject non-flippable / BoP / poor+common (q < 2) / cosmetic / tool items upfront
	if rec.bop == true or rec.isBoP == true then return nil end
	local q = H.safeNum(rec.q, true)
	if q == nil then q = H.safeNum(rec.quality, true) end
	if (q or 0) < 2 then return nil end

	local equipLoc = H.safeStr(rec.equipLoc) or ""
	if C.COSMETIC_EQUIPLOCS[equipLoc] then return nil end

	local cid = H.safeNum(rec.cid, true)
	if cid == nil then cid = H.safeNum(rec.classID, true) end
	local sub = H.safeNum(rec.sub, true)
	if sub == nil then sub = H.safeNum(rec.subClassID, true) end

	if cid ~= nil and cid ~= 2 and cid ~= 4 then return nil end
	if cid == 2 and (sub == 14 or sub == 20) then return nil end
	if cid == 4 and sub == 5 then return nil end

	-- 2. Map slot/weapon categories BEFORE body armor (so cid=4,sub=0 rings/necks/trinkets/held map to jewelry)
	if C.JEWELRY_EQUIPLOCS[equipLoc] then
		return "jewelry"
	end
	if equipLoc == "INVTYPE_SHIELD" or (cid == 4 and sub == 6) then
		return "shield"
	end
	if C.RANGED_EQUIPLOCS[equipLoc] or (cid == 4 and (sub == 7 or sub == 8 or sub == 9)) then
		return "ranged"
	end
	if cid == 2 and equipLoc == "INVTYPE_2HWEAPON" then
		return "weapon_2h"
	end
	if cid == 2 and C.WEAPON_1H_EQUIPLOCS[equipLoc] then
		return "weapon_1h"
	end

	-- 3. Remaining cid == 4 body armor slots
	if cid == 4 and sub ~= nil then
		return C.ARMOR_SUB_TO_CAT[sub]
	end

	-- 4. Reject remaining unmatched cid == 4, sub == 0 misc armor or unknown slots
	return nil
end

function EFE.GetCanonicalSuffixName(suffixID)
	local sid = H.safeNum(suffixID, true)
	if not sid or sid == 0 then return nil end
	sid = math_floor(sid)
	if C.DEBUG_SUFFIX_IDS[sid] then return nil end

	local ad = H.safeTbl(ns.ArmoryData)
	if ad and type(ad.GetSuffixName) == "function" then
		local ok, raw = pcall(ad.GetSuffixName, sid)
		local nm = ok and H.safeStr(raw) or nil
		if nm then
			nm = H.trim(nm)
			if nm ~= "" then
				return nm
			end
		end
	end
	return nil
end

function H.getCanonicalSuffixMap()
	if S.canonicalSuffixMap then
		return S.canonicalSuffixMap
	end
	local byExact = {}
	local byLower = {}
	local ad = H.safeTbl(ns.ArmoryData)
	if ad and type(ad.GetCanonicalSuffixes) == "function" then
		local ok, list = pcall(ad.GetCanonicalSuffixes)
		local tbl = ok and H.safeTbl(list) or nil
		if tbl then
			for i = 1, #tbl do
				local nm = H.safeStr(tbl[i])
				if nm and nm ~= "" then
					byExact[nm] = nm
					byLower[string_lower(nm)] = nm
				end
			end
		end
	end
	local map = { byExact = byExact, byLower = byLower }
	if next(byExact) ~= nil then
		S.canonicalSuffixMap = map
	end
	return map
end

function H.extractLedgerSuffix(row, itemBaseName)
	local extra = H.safeTbl(row and row.extra) or C.EMPTY_TABLE
	local itemLink = H.safeStr(extra.itemLink)
	if itemLink and itemLink ~= "" then
		local ad = H.safeTbl(ns.ArmoryData)
		if ad and type(ad.ResolveSuffixFromLink) == "function" then
			local okR, lid, _, lsuf = pcall(ad.ResolveSuffixFromLink, itemLink)
			if okR and lid and lid > 0 then
				local sufNum = H.safeNum(lsuf, true) or 0
				if sufNum ~= 0 then
					local canon = EFE.GetCanonicalSuffixName(sufNum)
					if canon then
						return canon, true
					end
					return nil, false
				end
			end
		end
	end

	local rawName = H.trim(H.safeStr(extra.name) or "")
	local rawVariant = H.trim(H.safeStr(extra.variant) or "")
	if rawName ~= "" and string_match(rawName, "^Item #%d+$") then rawName = "" end
	if rawVariant ~= "" and string_match(rawVariant, "^Item #%d+$") then rawVariant = "" end
	local baseName = H.trim(H.safeStr(itemBaseName) or H.safeStr(extra.baseName) or "")
	if baseName ~= "" and string_match(baseName, "^Item #%d+$") then baseName = "" end

	if rawName == "" and rawVariant == "" then
		if itemLink and itemLink ~= "" then
			return nil, true
		end
		return nil, false
	end

	local smap = H.getCanonicalSuffixMap()
	if rawVariant ~= "" then
		local direct = smap.byExact[rawVariant] or smap.byLower[string_lower(rawVariant)]
		if direct then
			return direct, true
		end
	end

	local effName = (rawVariant ~= "") and rawVariant or rawName
	if baseName ~= "" then
		if effName == baseName and rawVariant == "" then
			return nil, true
		end
		local baseLen = #baseName
		if #effName > baseLen + 1 and string_sub(effName, 1, baseLen + 1) == (baseName .. " ") then
			local tail = H.trim(string_sub(effName, baseLen + 2))
			local canon = smap.byExact[tail] or smap.byLower[string_lower(tail)]
			if canon then
				return canon, true
			end
			if tail ~= "" and string_find(string_lower(tail), "^of%s+") then
				return tail, true
			end
		end
	end

	-- Scan " of " positions right-to-left against canonical DB2 suffixes (avoids misclassifying "Staff of Jordan")
	local effLower = string_lower(effName)
	local positions = nil
	local searchPos = 1
	while true do
		local p = string_find(effLower, " of ", searchPos, true)
		if not p then break end
		if not positions then positions = {} end
		positions[#positions + 1] = p
		searchPos = p + 1
	end
	if positions then
		for i = #positions, 1, -1 do
			local p = positions[i]
			local tail = H.trim(string_sub(effName, p + 1))
			local canon = smap.byExact[tail] or smap.byLower[string_lower(tail)]
			if canon then
				return canon, true
			end
		end
	end

	if rawVariant ~= "" then
		if baseName ~= "" and rawVariant == baseName then
			return nil, true
		end
		if positions then
			local lastPos = positions[#positions]
			local tail = H.trim(string_sub(effName, lastPos + 1))
			if tail ~= "" then
				return tail, true
			end
		end
	end

	return nil, true
end

function EFE.MakePersonalKey(itemID, canonicalSuffixName)
	local id = H.safeNum(itemID)
	if not id or id <= 0 then return nil end
	local suf = H.safeStr(canonicalSuffixName)
	return tostring(math_floor(id)) .. "|" .. ((suf and suf ~= "") and suf or "")
end

function EFE.GetPersonalRecord(personalIndex, itemID, suffixIDOrName)
	local idx = H.safeTbl(personalIndex)
	if not idx then return nil end
	local sufName = nil
	if type(suffixIDOrName) == "number" then
		if suffixIDOrName ~= 0 then
			sufName = EFE.GetCanonicalSuffixName(suffixIDOrName)
			if not sufName then return nil end
		end
	elseif type(suffixIDOrName) == "string" and suffixIDOrName ~= "" then
		sufName = suffixIDOrName
	end
	local key = EFE.MakePersonalKey(itemID, sufName)
	return key and idx[key] or nil
end

function H.buildMergedStats(itemRec, itemID, itemLevel, suffixID)
	local baseStats = (type(itemRec) == "table" and H.safeTbl(itemRec.stats)) or C.EMPTY_TABLE
	local suf = H.safeNum(suffixID, true)
	if not suf or suf == 0 then
		return baseStats
	end
	local merged = {}
	for k, v in pairs(baseStats) do
		local n = H.safeNum(v, true)
		if n and n ~= 0 then
			merged[k] = n
		end
	end
	local ad = H.safeTbl(ns.ArmoryData)
	local id = H.safeNum(itemID) or (type(itemRec) == "table" and (H.safeNum(itemRec.id) or H.safeNum(itemRec.itemID)))
	if ad and type(ad.GetSuffixStats) == "function" and id and id > 0 then
		local ovIlvl = H.safeNum(itemLevel)
		if not ovIlvl or ovIlvl <= 0 then
			ovIlvl = (type(itemRec) == "table" and H.safeNum(itemRec.ilvl)) or nil
		end
		local ok, sfxStats = pcall(ad.GetSuffixStats, math_floor(id), math_floor(suf), ovIlvl)
		if ok and type(sfxStats) == "table" then
			for k, v in pairs(sfxStats) do
				local n = H.safeNum(v, true)
				if n and n ~= 0 then
					merged[k] = (merged[k] or 0) + n
				end
			end
		end
	end
	return merged
end

function H.getEffectiveReqLevel(itemRec)
	local ae = H.safeTbl(ns.ArmoryEngine)
	if ae and type(ae.GetEffectiveReqLevel) == "function" then
		local ok, lv = pcall(ae.GetEffectiveReqLevel, itemRec)
		local n = ok and H.safeNum(lv) or nil
		if n and n > 0 then
			return math_floor(n)
		end
	end
	local rec = H.safeTbl(itemRec)
	if not rec then return 1 end
	local reqLv = H.safeNum(rec.reqLv)
	if reqLv and reqLv > 0 then
		return math_floor(reqLv)
	end
	local ilvl = H.safeNum(rec.ilvl) or H.safeNum(rec.itemLevel)
	if ilvl and ilvl > 5 then
		return H.clamp(math_floor(ilvl) - 5, 1, 60)
	end
	return 1
end

---------------------------------------------------------------------------------------------------
-- Personal Realized History Index (60d Empirical Score / FIFO + 21d T1 Pricing + Settled Tests)
---------------------------------------------------------------------------------------------------

function EFE.ComputeEmpScore(soldCount, expireCount, nonRepriceCancels, costedSales, realizedNetProfit, lostDeposits, medianTtsHours)
	local sold = math_max(0, H.safeNum(soldCount) or 0)
	local exp = math_max(0, H.safeNum(expireCount) or 0)
	local nonRep = math_max(0, H.safeNum(nonRepriceCancels) or 0)
	local effSettled = sold + exp + 0.25 * nonRep
	if effSettled < 1.0 then
		return nil, effSettled
	end
	local costed = math_max(0, H.safeNum(costedSales) or 0)
	local netProf = H.safeNum(realizedNetProfit, true) or 0
	local lostDep = math_max(0, H.safeNum(lostDeposits) or 0)
	local tts = H.safeNum(medianTtsHours)

	local win01 = sold / effSettled
	local repost01 = (sold > 0)
		and math_max(0, 1 - (exp + 0.5 * nonRep) / (sold * 4))
		or 0
	local speed01 = (sold > 0 and tts ~= nil)
		and (tts <= 12 and 1.0
			or (tts <= 24 and 0.8
				or (tts <= 72 and 0.4 or 0.15)))
		or 0
	local profit01
	if costed > 0 then
		profit01 = (netProf > 0) and 1.0 or ((netProf == 0) and 0.5 or 0.0)
	elseif sold > 0 then
		profit01 = 0.5
	else
		profit01 = (lostDep > 0) and 0.0 or 0.5
	end
	local raw01 = 0.45 * win01 + 0.25 * repost01 + 0.15 * speed01 + 0.15 * profit01
	local shrunk01 = (effSettled * raw01 + 2.0 * 0.50) / (effSettled + 2.0)
	local empScore = math_max(1, math_min(10, math_floor(1.5 + 9.0 * shrunk01)))
	return empScore, effSettled
end

function H.resolveBaseItemName(itemID, ad, adLoaded)
	local bc = H.getBoECatalog()
	if bc and type(bc.IsLoaded) == "function" and bc.IsLoaded() and type(bc.GetItemIfLoaded) == "function" then
		local bRec = bc.GetItemIfLoaded(itemID)
		local bnm = (type(bRec) == "table") and H.safeStr(bRec.name) or nil
		if bnm and bnm ~= "" then
			return bnm
		end
	end
	if adLoaded and ad and type(ad.GetItem) == "function" then
		local rec = ad.GetItem(itemID)
		local nm = (type(rec) == "table") and H.safeStr(rec.name) or nil
		if nm and nm ~= "" then
			return nm
		end
	end
	local an = H.safeTbl(ns.Analytics)
	local model = an and H.safeTbl(an.Model) or nil
	if model and type(model.ItemName) == "function" then
		local ok, nm = pcall(model.ItemName, itemID)
		local s = ok and H.safeStr(nm) or nil
		if s and s ~= "" and not string_match(s, "^Item #%d+$") then
			return s
		end
	end
	return nil
end

function H.scanPersonalDayIntoEvents(day, rows, econKey, store)
	local events = {}
	local seenEids = {}
	local ad = H.safeTbl(ns.ArmoryData)
	local adLoaded = (ad and type(ad.IsLoaded) == "function" and ad.IsLoaded() and type(ad.GetItem) == "function")
	for idx = 1, #(rows or C.EMPTY_TABLE) do
		local row = H.safeTbl(rows[idx])
		if row then
			local typ = H.safeStr(row.type)
			if typ and C.PERSONAL_EVENT_TYPES[typ] then
				local rEcon = H.safeStr(row.econ)
				if not rEcon and row.char and type(store.DeriveEcon) == "function" then
					rEcon = H.safeStr(store.DeriveEcon(row.char))
				end
				if rEcon == econKey then
					local itemID = H.safeNum(row.itemID)
					if itemID and itemID > 0 then
						itemID = math_floor(itemID)
						local extra = H.safeTbl(row.extra) or C.EMPTY_TABLE
						local skipRow = false
						if C.PERSONAL_BUY_TYPES[typ] then
							if extra.tsm == true or extra.serviceRole == "mat_in" or extra.est == 1 then
								skipRow = true
							end
						end
						if not skipRow then
							local baseName = H.resolveBaseItemName(itemID, ad, adLoaded)
							local canonSuffix, hasName = H.extractLedgerSuffix(row, baseName)
							if hasName then
								local pKey = EFE.MakePersonalKey(itemID, canonSuffix)
								if pKey then
									local qty = math_max(1, math_floor(H.safeNum(row.qty) or 1))
									local rowTime = math_floor(H.safeNum(row.time) or 0)
									if typ == "AH_SELL" then
										local eid = (type(store.EventID) == "function") and store.EventID(row, day, idx) or (day .. ":" .. tostring(idx))
										if eid then seenEids[eid] = true end
										local extraGross = H.safeNum(extra.gross)
										local extraFee = H.safeNum(extra.fee) or 0
										local rowUnit = H.safeNum(row.unit)
										local rowTotal = H.safeNum(row.total, true) or 0
										local depReturned = H.safeNum(extra.depositReturned) or 0
										local grossTotal
										if extraGross and extraGross > 0 then
											grossTotal = extraGross
										elseif rowUnit and rowUnit > 0 then
											grossTotal = rowUnit * qty
										else
											grossTotal = math_max(0, rowTotal + extraFee - depReturned)
										end
										local unitGross = math_floor(grossTotal / qty + 0.5)
										local netTotal
										if extraGross and extraGross > 0 then
											netTotal = grossTotal - extraFee
										elseif rowTotal > 0 then
											netTotal = math_max(0, rowTotal - depReturned)
										else
											netTotal = math_max(0, grossTotal - extraFee)
										end
										local unitNet = math_floor(netTotal / qty + 0.5)
										local soldAt = math_floor(H.safeNum(extra.saleAt) or rowTime)
										events[#events + 1] = {
											pKey = pKey,
											itemID = itemID,
											canonSuffix = canonSuffix,
											typ = "AH_SELL",
											day = day,
											ts = soldAt,
											seq = idx,
											qty = qty,
											unitGross = unitGross,
											unitNet = unitNet,
											eid = eid,
										}
									elseif C.PERSONAL_BUY_TYPES[typ] then
										local absTotal = math_abs(H.safeNum(row.total, true) or 0)
										local rowUnit = H.safeNum(row.unit) or 0
										local unitBuy = (absTotal > 0) and math_floor(absTotal / qty + 0.5) or math_floor(rowUnit + 0.5)
										if unitBuy > 0 then
											events[#events + 1] = {
												pKey = pKey,
												itemID = itemID,
												canonSuffix = canonSuffix,
												typ = typ,
												day = day,
												ts = rowTime,
												seq = idx,
												qty = qty,
												unitBuy = unitBuy,
											}
										end
									elseif typ == "AH_POST" then
										events[#events + 1] = {
											pKey = pKey,
											itemID = itemID,
											canonSuffix = canonSuffix,
											typ = "AH_POST",
											day = day,
											ts = rowTime,
											seq = idx,
											qty = qty,
										}
									elseif typ == "AH_EXPIRE" or typ == "AH_CANCEL" then
										local depLost = H.safeNum(extra.depLost) or 0
										if depLost == 0 and typ == "AH_CANCEL" then
											depLost = math_max(0, -(H.safeNum(row.total, true) or 0))
										end
										events[#events + 1] = {
											pKey = pKey,
											itemID = itemID,
											canonSuffix = canonSuffix,
											typ = typ,
											day = day,
											ts = rowTime,
											seq = idx,
											qty = qty,
											depLost = math_floor(depLost),
										}
									end
								end
							end
						end
					end
				end
			end
		end
	end
	return events, seenEids
end

function H.preparePersonalCache(econ)
	local store = H.getStore()
	local storeReady = (store ~= nil and store.initialized == true and H.safeTbl(store.db) ~= nil)
	local nowTs = H.nowTimestamp()
	local ledgerVer = storeReady and (H.safeNum(store.ahLedgerVersion) or H.safeNum(store.ahSalesVersion) or 0) or 0
	local storeDB = storeReady and store.db or nil
	local fromDay, todayDay
	if storeReady and type(store.DayKey) == "function" then
		fromDay, todayDay = H.dayKeyOffset(store, nowTs, C.EMP_SCORE_LOOKBACK_DAYS - 1)
	else
		fromDay, todayDay = "", ""
	end

	local ad = H.safeTbl(ns.ArmoryData)
	local adLoaded = (ad ~= nil and type(ad.IsLoaded) == "function" and ad.IsLoaded() == true)
	local cache = S.personalCacheByEcon[econ]
	if cache
		and cache.storeDB == storeDB
		and cache.adLoaded == adLoaded
		and cache.fromDay == fromDay
		and cache.todayDay == todayDay
		and cache.ledgerVer == ledgerVer
		and cache.testRev == S.testRev then
		return cache, true, C.EMPTY_TABLE, store, storeReady, nowTs, fromDay, todayDay, ledgerVer
	end

	if not cache or cache.storeDB ~= storeDB or cache.adLoaded ~= adLoaded then
		cache = {
			storeDB = storeDB,
			adLoaded = adLoaded,
			fromDay = fromDay,
			todayDay = todayDay,
			ledgerVer = -1,
			testRev = -1,
			dayEvents = {},
			dayEids = {},
			daySigs = {},
			index = {},
			cohorts = {},
		}
		S.personalCacheByEcon[econ] = cache
	end

	-- Prune cached days outside [fromDay, todayDay]
	for dKey in pairs(cache.dayEvents) do
		if dKey < fromDay or dKey > todayDay then
			cache.dayEvents[dKey] = nil
			cache.dayEids[dKey] = nil
			cache.daySigs[dKey] = nil
		end
	end

	local dirtyDays = {}
	if storeReady and type(store.IterDays) == "function" then
		local daysTbl = H.safeTbl(storeDB.days)
		if daysTbl then
			for dKey, dRec in pairs(daysTbl) do
				if type(dKey) == "string" and dKey >= fromDay and dKey <= todayDay and type(dRec) == "table" then
					local sig = cache.daySigs[dKey]
					local curS = dRec.s
					local curR = dRec.r
					local curLen = (type(curR) == "table") and #curR or -1
					if not sig or sig.s ~= curS or sig.r ~= curR or sig.len ~= curLen then
						dirtyDays[#dirtyDays + 1] = dKey
					end
				end
			end
			for dKey in pairs(cache.dayEvents) do
				if daysTbl[dKey] == nil then
					cache.dayEvents[dKey] = nil
					cache.dayEids[dKey] = nil
					cache.daySigs[dKey] = nil
				end
			end
			if #dirtyDays > 1 then
				table_sort(dirtyDays)
			end
		end
	else
		cache.dayEvents = {}
		cache.dayEids = {}
		cache.daySigs = {}
	end

	return cache, false, dirtyDays, store, storeReady, nowTs, fromDay, todayDay, ledgerVer
end

function H.unpackOnePersonalDay(cache, econ, store, targetDay)
	local storeDB = cache.storeDB
	local daysTbl = storeDB and H.safeTbl(storeDB.days) or nil
	local dRec = daysTbl and H.safeTbl(daysTbl[targetDay]) or nil
	store.IterDays(targetDay, targetDay, function(day, rows)
		local evs, eids = H.scanPersonalDayIntoEvents(day, rows, econ, store)
		cache.dayEvents[day] = evs
		cache.dayEids[day] = eids
	end)
	if dRec then
		local curR = dRec.r
		cache.daySigs[targetDay] = {
			s = dRec.s,
			r = curR,
			len = (type(curR) == "table") and #curR or -1,
		}
	end
end

function H.finalizePersonalHistoryIndex(econ, cache, store, storeReady, nowTs, fromDay, todayDay, ledgerVer)
	local t1CutoffDay = ""
	if storeReady and type(store.DayKey) == "function" then
		t1CutoffDay = H.dayKeyOffset(store, nowTs, C.T1_PRICE_LOOKBACK_DAYS - 1)
	end
	local t1CutoffTs = (nowTs > 0) and (nowTs - C.T1_PRICE_LOOKBACK_DAYS * 86400) or 0
	local scoreCutoffTs = (nowTs > 0) and (nowTs - C.EMP_SCORE_LOOKBACK_DAYS * 86400) or 0

	local ledgerEids = {}
	for _, eids in pairs(cache.dayEids) do
		for eid in pairs(eids) do
			ledgerEids[eid] = true
		end
	end

	-- Collect all cached day events grouped by pKey in day order
	local sortedDays = {}
	for dKey in pairs(cache.dayEvents) do
		sortedDays[#sortedDays + 1] = dKey
	end
	table_sort(sortedDays)

	local byKey = {}
	local metaByKey = {}
	for di = 1, #sortedDays do
		local evs = cache.dayEvents[sortedDays[di]]
		if evs then
			for ei = 1, #evs do
				local ev = evs[ei]
				local pk = ev.pKey
				local list = byKey[pk]
				if not list then
					list = {}
					byKey[pk] = list
					metaByKey[pk] = { itemID = ev.itemID, canonSuffix = ev.canonSuffix }
				end
				list[#list + 1] = ev
			end
		end
	end

	-- Merge Market Tests (buy cost entries into buyQueue + manually settled sells deduplicated against ledger EIDs)
	local db = H.getDB(false)
	local tests = db and H.safeTbl(db.equipFlipperTests) and H.safeTbl(db.equipFlipperTests[econ]) or nil
	local reconciled = db and H.safeTbl(db.equipFlipperReconciledEids) and H.safeTbl(db.equipFlipperReconciledEids[econ]) or nil
	if tests and #tests > 0 then
		local seenSoldTestIDs = {}
		if reconciled then
			for eid, tid in pairs(reconciled) do
				if ledgerEids[eid] then
					seenSoldTestIDs[tid] = true
				end
			end
		end
		local _, ahCutRate = H.resolveNeutralAndCut(econ)
		for i = 1, #tests do
			local t = H.safeTbl(tests[i])
			if t then
				local itemID = H.safeNum(t.itemID)
				if itemID and itemID > 0 then
					itemID = math_floor(itemID)
					local sufID = H.safeNum(t.suffixID, true) or 0
					local canonSuffix = (sufID ~= 0) and EFE.GetCanonicalSuffixName(sufID) or nil
					if sufID == 0 or canonSuffix ~= nil then
						local pKey = EFE.MakePersonalKey(itemID, canonSuffix)
						if pKey then
							local startTs = math_floor(H.safeNum(t.startedAt) or 0)
							local buyC = math_floor(H.safeNum(t.buyCopper) or 0)
							if buyC > 0 and (scoreCutoffTs <= 0 or startTs == 0 or startTs >= scoreCutoffTs) then
								local list = byKey[pKey]
								local hasLedgerBuy = false
								if list then
									for li = 1, #list do
										local lev = list[li]
										if C.PERSONAL_BUY_TYPES[lev.typ] and lev.unitBuy == buyC
											and math_abs((lev.ts or 0) - startTs) <= 300 then
											hasLedgerBuy = true
											break
										end
									end
								end
								if not hasLedgerBuy then
									if not list then
										list = {}
										byKey[pKey] = list
										metaByKey[pKey] = { itemID = itemID, canonSuffix = canonSuffix }
									end
									list[#list + 1] = {
										pKey = pKey,
										itemID = itemID,
										canonSuffix = canonSuffix,
										typ = "TEST_BUY",
										day = fromDay,
										ts = startTs,
										seq = -100000 - i,
										qty = 1,
										unitBuy = buyC,
									}
								end
							end
							if t.status == "sold" and not seenSoldTestIDs[t.id] then
								local soldC = H.safeNum(t.soldCopper)
								local sAt = math_floor(H.safeNum(t.soldAt) or startTs)
								if soldC and soldC > 0 and (scoreCutoffTs <= 0 or sAt == 0 or sAt >= scoreCutoffTs) then
									local list = byKey[pKey]
									if not list then
										list = {}
										byKey[pKey] = list
										metaByKey[pKey] = { itemID = itemID, canonSuffix = canonSuffix }
									end
									local gVal = math_floor(soldC)
									local nVal = math_floor(gVal * (1 - ahCutRate))
									local sDay = (storeReady and type(store.DayKey) == "function" and sAt > 0) and store.DayKey(sAt) or todayDay
									local depLost = math_max(0, (H.safeNum(t.depositSpent) or 0) - (H.safeNum(t.depPerRelist) or 0))
									list[#list + 1] = {
										pKey = pKey,
										itemID = itemID,
										canonSuffix = canonSuffix,
										typ = "TEST_SELL",
										day = sDay,
										ts = sAt,
										seq = 100000 + i,
										qty = 1,
										unitGross = gVal,
										unitNet = nVal,
										depLost = math_floor(depLost),
									}
								end
							end
						end
					end
				end
			end
		end
	end

	local out = {}
	local cohortAcc = {}
	local ad = H.safeTbl(ns.ArmoryData)
	local adLoaded = (ad ~= nil and type(ad.IsLoaded) == "function" and ad.IsLoaded() == true and type(ad.GetItem) == "function")

	for pKey, evs in pairs(byKey) do
		local meta = metaByKey[pKey]
		table_sort(evs, function(a, b)
			if a.ts ~= b.ts then return a.ts < b.ts end
			if a.day ~= b.day then return a.day < b.day end
			return (a.seq or 0) < (b.seq or 0)
		end)

		local nEvs = #evs
		local isReprice = {}
		for i = 1, nEvs do
			local ev = evs[i]
			if ev.typ == "AH_CANCEL" then
				for j = i + 1, nEvs do
					local nxt = evs[j]
					if (nxt.ts - ev.ts) > C.REPRICE_WINDOW_SEC then
						break
					end
					if nxt.typ == "AH_POST" then
						isReprice[i] = true
						break
					end
				end
			end
		end

		local buyQueue = {}
		local buyHead = 1
		local holdQueue = {}
		local holdHead = 1

		local t1Sold = 0
		local t1GrossSum = 0
		local t1NetSum = 0
		local t1Grosses = {}
		local lastSoldAt = 0

		local sold60 = 0
		local expire60 = 0
		local cancel60 = 0
		local nonRepCan60 = 0
		local repCan60 = 0
		local costedBuys60 = 0
		local costedSales60 = 0
		local realizedNetProfit = 0
		local lostDeposits = 0
		local ttsSamples = {}

		for i = 1, nEvs do
			local ev = evs[i]
			local typ = ev.typ
			local qty = ev.qty or 1
			local ts = ev.ts or 0

			-- Expire unmatched holds older than 14 days
			while holdHead <= #holdQueue do
				local hEntry = holdQueue[holdHead]
				if ts > 0 and hEntry.firstAt > 0 and (ts - hEntry.firstAt) > C.HOLD_QUEUE_TTL_SEC then
					holdHead = holdHead + 1
				else
					break
				end
			end

			if C.PERSONAL_BUY_TYPES[typ] or typ == "TEST_BUY" then
				costedBuys60 = costedBuys60 + qty
				buyQueue[#buyQueue + 1] = { unitBuy = ev.unitBuy, qty = qty, ts = ts }
				holdQueue[#holdQueue + 1] = { firstAt = ts, lastAt = ts, qty = qty }
			elseif typ == "AH_POST" then
				local activeHold = 0
				for hi = holdHead, #holdQueue do
					activeHold = activeHold + holdQueue[hi].qty
					holdQueue[hi].lastAt = ts
				end
				if activeHold < qty then
					holdQueue[#holdQueue + 1] = { firstAt = ts, lastAt = ts, qty = qty - activeHold }
				end
			elseif typ == "AH_EXPIRE" then
				expire60 = expire60 + qty
				local dl = ev.depLost or 0
				lostDeposits = lostDeposits + dl
				if costedBuys60 > 0 then
					realizedNetProfit = realizedNetProfit - dl
				end
				for hi = holdHead, #holdQueue do
					holdQueue[hi].lastAt = ts
				end
			elseif typ == "AH_CANCEL" then
				cancel60 = cancel60 + qty
				if isReprice[i] then
					repCan60 = repCan60 + qty
				else
					nonRepCan60 = nonRepCan60 + qty
				end
				local dl = ev.depLost or 0
				lostDeposits = lostDeposits + dl
				if costedBuys60 > 0 then
					realizedNetProfit = realizedNetProfit - dl
				end
				for hi = holdHead, #holdQueue do
					holdQueue[hi].lastAt = ts
				end
			elseif typ == "AH_SELL" or typ == "TEST_SELL" then
				sold60 = sold60 + qty
				if ts > lastSoldAt then
					lastSoldAt = ts
				end
				local inT1 = (t1CutoffDay == "" or (ev.day and ev.day >= t1CutoffDay))
					and (t1CutoffTs <= 0 or ts == 0 or ts >= t1CutoffTs)
				if inT1 then
					t1Sold = t1Sold + qty
					t1GrossSum = t1GrossSum + (ev.unitGross * qty)
					t1NetSum = t1NetSum + (ev.unitNet * qty)
					local sampleCopies = math_min(qty, 20)
					for _ = 1, sampleCopies do
						t1Grosses[#t1Grosses + 1] = ev.unitGross
					end
				end

				-- Pop holding TTS from holdQueue
				local remH = qty
				while remH > 0 and holdHead <= #holdQueue do
					local hEntry = holdQueue[holdHead]
					local take = math_min(remH, hEntry.qty)
					if ts > 0 and hEntry.firstAt > 0 and ts >= hEntry.firstAt then
						local ttsH = math_max(0.1, (ts - hEntry.firstAt) / 3600)
						local sampleT = math_min(take, 10)
						for _ = 1, sampleT do
							ttsSamples[#ttsSamples + 1] = ttsH
						end
					end
					hEntry.qty = hEntry.qty - take
					remH = remH - take
					if hEntry.qty <= 0 then
						holdHead = holdHead + 1
					end
				end

				-- Match against per-pKey FIFO buyQueue for exact realizedNetProfit
				local remB = qty
				local matchedQty = 0
				local matchedBuyCost = 0
				while remB > 0 and buyHead <= #buyQueue do
					local bEntry = buyQueue[buyHead]
					local take = math_min(remB, bEntry.qty)
					matchedQty = matchedQty + take
					matchedBuyCost = matchedBuyCost + (bEntry.unitBuy * take)
					bEntry.qty = bEntry.qty - take
					remB = remB - take
					if bEntry.qty <= 0 then
						buyHead = buyHead + 1
					end
				end
				if matchedQty > 0 then
					costedSales60 = costedSales60 + matchedQty
					local matchedNetRev = math_floor(ev.unitNet * matchedQty)
					realizedNetProfit = realizedNetProfit + (matchedNetRev - math_floor(matchedBuyCost))
					if typ == "TEST_SELL" and (ev.depLost or 0) > 0 then
						realizedNetProfit = realizedNetProfit - math_floor(ev.depLost)
					end
				end
			end
		end

		local avgGross = (t1Sold > 0) and math_floor(t1GrossSum / t1Sold + 0.5) or 0
		local medGross = (t1Sold > 0) and (H.trimmedMedianInt(t1Grosses) or avgGross) or 0
		local avgNet = (t1Sold > 0) and math_floor(t1NetSum / t1Sold + 0.5) or 0
		local failedPerSale = (sold60 > 0)
			and ((expire60 + 0.5 * nonRepCan60) / sold60)
			or (expire60 + math_min(2.0, 0.5 * nonRepCan60))
		local relPerSale = H.clamp(1.0 + failedPerSale, 1.0, 12.0)
		local medianTtsHours = (#ttsSamples > 0) and H.medianFloat(ttsSamples) or nil
		local empScore, effSettled = EFE.ComputeEmpScore(
			sold60, expire60, nonRepCan60, costedSales60, realizedNetProfit, lostDeposits, medianTtsHours
		)
		local empScoreSource = (empScore ~= nil) and "item" or nil

		out[pKey] = {
			itemID = meta.itemID,
			canonicalSuffixName = meta.canonSuffix,
			soldCount = t1Sold,
			soldCount60 = sold60,
			avgGross = avgGross,
			medianGross = medGross,
			avgNet = avgNet,
			expireCount = expire60,
			cancelCount = cancel60,
			nonRepriceCancelCount = nonRepCan60,
			repriceCancelCount = repCan60,
			effSettled = effSettled,
			costedSales = costedSales60,
			realizedNetProfit = realizedNetProfit,
			lostDeposits = lostDeposits,
			medianTtsHours = medianTtsHours,
			empScore = empScore,
			empScoreSource = empScoreSource,
			personalRelistsPerSale = relPerSale,
			lastSoldAt = lastSoldAt,
		}

		-- Accumulate cohort empirical score bucket (canonSuffix|levelBracket|category)
		if adLoaded and effSettled > 0 then
			local itemRec = ad.GetItem(meta.itemID)
			local cat = itemRec and EFE.GetCategory(itemRec) or nil
			if cat then
				local effLv = H.getEffectiveReqLevel(itemRec)
				local bracketKey = EFE.GetLevelBracket(effLv)
				local cKey = (meta.canonSuffix or "") .. "|" .. bracketKey .. "|" .. cat
				local ca = cohortAcc[cKey]
				if not ca then
					ca = {
						sold = 0, exp = 0, nonRep = 0,
						costed = 0, net = 0, lostDep = 0,
						ttsSamples = {},
					}
					cohortAcc[cKey] = ca
				end
				ca.sold = ca.sold + sold60
				ca.exp = ca.exp + expire60
				ca.nonRep = ca.nonRep + nonRepCan60
				ca.costed = ca.costed + costedSales60
				ca.net = ca.net + realizedNetProfit
				ca.lostDep = ca.lostDep + lostDeposits
				for ti = 1, #ttsSamples do
					ca.ttsSamples[#ca.ttsSamples + 1] = ttsSamples[ti]
				end
			end
		end
	end

	local cohorts = {}
	for cKey, ca in pairs(cohortAcc) do
		local cEff = ca.sold + ca.exp + 0.25 * ca.nonRep
		if cEff >= C.COHORT_EMP_MIN_SETTLED then
			local cTts = (#ca.ttsSamples > 0) and H.medianFloat(ca.ttsSamples) or nil
			local cScore = EFE.ComputeEmpScore(ca.sold, ca.exp, ca.nonRep, ca.costed, ca.net, ca.lostDep, cTts)
			if cScore then
				cohorts[cKey] = {
					empScore = cScore,
					effSettled = cEff,
					soldCount = ca.sold,
					expireCount = ca.exp,
					nonRepriceCancelCount = ca.nonRep,
				}
			end
		end
	end

	cache.fromDay = fromDay
	cache.todayDay = todayDay
	cache.ledgerVer = ledgerVer
	cache.testRev = S.testRev
	cache.index = out
	cache.cohorts = cohorts
	return out, cohorts
end

function EFE.BuildPersonalHistoryIndex(econKey)
	local econ = H.resolveEconKey(econKey)
	if not econ then return {} end

	local cache, isWarm, dirtyDays, store, storeReady, nowTs, fromDay, todayDay, ledgerVer = H.preparePersonalCache(econ)
	if isWarm then
		return cache.index
	end
	if storeReady and type(store.IterDays) == "function" and #dirtyDays > 0 then
		for i = 1, #dirtyDays do
			H.unpackOnePersonalDay(cache, econ, store, dirtyDays[i])
		end
	end
	local out = H.finalizePersonalHistoryIndex(econ, cache, store, storeReady, nowTs, fromDay, todayDay, ledgerVer)
	return out
end

function EFE.GetCohortEmpScore(econKey, canonSuffix, levelBracket, category)
	local wantEcon = H.resolveEconKey(econKey)
	local c = wantEcon and S.personalCacheByEcon and S.personalCacheByEcon[wantEcon]
	if not (c and c.cohorts) then return nil end
	local b = H.safeStr(levelBracket)
	local cat = H.safeStr(category)
	if not b or b == "" or not cat or cat == "" then return nil end
	local suf = H.safeStr(canonSuffix) or ""
	return c.cohorts[suf .. "|" .. b .. "|" .. cat]
end

function EFE.GetCachedPersonalRecord(econKey, itemID, suffixID)
	local wantEcon = H.resolveEconKey(econKey)
	local c = wantEcon and S.personalCacheByEcon and S.personalCacheByEcon[wantEcon]
	if not (c and c.index) then return nil end
	return EFE.GetPersonalRecord(c.index, itemID, suffixID)
end

function EFE.GetCachedVariantRow(econKey, itemLink, itemLevel)
	local ds = S.datasetCache and S.datasetCache.dataset
	if not ds or ds.isPartialScan == true then return nil end
	local wantEcon = H.resolveEconKey(econKey)
	if not wantEcon or ds.econKey ~= wantEcon then return nil end
	local ad = H.safeTbl(ns.ArmoryData)
	local adb = H.safeTbl(ns.ArmoryDB)
	if not (ad and adb and type(ad.ResolveSuffixFromLink) == "function" and type(adb.MakeKey) == "function") then
		return nil
	end
	if not H.readable(itemLink) or type(itemLink) ~= "string" or itemLink == "" then return nil end
	local okR, id, _, suf = pcall(ad.ResolveSuffixFromLink, itemLink)
	if not okR or not id or id <= 0 then return nil end
	local ilvl = H.safeNum(itemLevel) or 0
	if ilvl > 0 then
		local exact = ds.rowsByKey and ds.rowsByKey[adb.MakeKey(id, math_floor(ilvl), suf or 0)]
		if exact then return exact end
	end
	local baseKey = ds.rowsByKey and ds.rowsByKey[adb.MakeKey(id, 0, suf or 0)]
	if baseKey then return baseKey end
	return ds.rowsByIdSuffix and ds.rowsByIdSuffix[tostring(math_floor(id)) .. ":" .. tostring(math_floor(suf or 0))] or nil
end

---------------------------------------------------------------------------------------------------
-- 4-State Good / Bad Lists & Live Undercut Helpers
---------------------------------------------------------------------------------------------------

function H.ensureListsMap(db, econKey)
	local root = H.safeTbl(db.equipFlipperLists)
	if not root then
		root = {}
		db.equipFlipperLists = root
	end
	local map = H.safeTbl(root[econKey])
	if not map then
		map = {}
		root[econKey] = map
	end
	return map
end

function EFE.GetListOverrides(econKey)
	local econ = H.resolveEconKey(econKey)
	if not econ then return C.EMPTY_TABLE end
	local db = H.getDB(false)
	local root = db and H.safeTbl(db.equipFlipperLists) or nil
	return (root and H.safeTbl(root[econ])) or C.EMPTY_TABLE
end

function EFE.GetListOverride(econKey, pKey)
	local pk = H.safeStr(pKey)
	if not pk or pk == "" then return nil end
	local map = EFE.GetListOverrides(econKey)
	local v = H.safeStr(map[pk])
	return (v and C.VALID_LIST_OVERRIDES[v]) and v or nil
end

function H.recomputeDatasetListAndReadyKPIs(ds, gateOpts)
	if not ds or type(ds.rows) ~= "table" then return end
	local gate = gateOpts or {
		maxBuyCopper = ds.maxBuyCopper,
		minProfitCopper = ds.minProfitCopper,
		minRoiPct = ds.minRoiPct,
		hideDepositTraps = (ds.hideDepositTraps ~= false),
		hideCraftedGlut = (ds.hideCraftedGlut ~= false),
		maxStock = ds.maxStock,
	}
	local maxStock = gate.maxStock or C.DEFAULTS.maxStock
	local readyFlips, goldPotential = 0, 0
	local goodCnt, badCnt, overCnt, trapCnt, unknownCnt, compCnt = 0, 0, 0, 0, 0, 0
	local rows = ds.rows
	for i = 1, #rows do
		local row = rows[i]
		if row then
			row.isOversupplied = H.isRowOversupplied(row, maxStock)
			row.isReadyFlip = H.rowPassesReadyGate(row, gate)
			if row.isDepositTrap or row.depositUnknown then trapCnt = trapCnt + 1 end
			if row.depositUnknown then unknownCnt = unknownCnt + 1 end
			if row.isCompCapped then compCnt = compCnt + 1 end
			if row.isOversupplied then overCnt = overCnt + 1 end
			if row.listStatus == "good" then
				goodCnt = goodCnt + 1
			elseif row.listStatus == "bad" then
				badCnt = badCnt + 1
			end
			if row.isReadyFlip then
				readyFlips = readyFlips + 1
				goldPotential = goldPotential + H.rowGoldPotential(row)
			end
		end
	end
	ds.trapCount = trapCnt
	ds.depositUnknownCount = unknownCnt
	ds.compCappedCount = compCnt
	ds.oversuppliedCount = overCnt
	ds.goodListCount = goodCnt
	ds.badListCount = badCnt
	ds.readyFlips = readyFlips
	ds.goldPotential = goldPotential
end

function EFE.PatchRowListStatus(dataset, personalKey, econKey)
	local ds = H.safeTbl(dataset)
	local pk = H.safeStr(personalKey)
	if not ds or type(ds.rows) ~= "table" or not pk or pk == "" then return 0 end
	local econ = H.resolveEconKey(econKey or ds.econKey)
	local ov = econ and EFE.GetListOverride(econ, pk) or nil
	local patched = 0
	local rows = ds.rows
	for i = 1, #rows do
		local row = rows[i]
		if row and row.personalKey == pk then
			local st, reason, ovVal = H.resolveListStatus(row._personalRec, ov, row.empScoreSource)
			row.listStatus = st
			row.listReason = reason
			row.listOverride = ovVal
			patched = patched + 1
		end
	end
	if patched > 0 then
		H.recomputeDatasetListAndReadyKPIs(ds, nil)
		ds.listRev = S.listRev
	end
	return patched
end

function EFE.SetListStatus(econKey, pKey, status)
	local econ = H.resolveEconKey(econKey)
	local pk = H.safeStr(pKey)
	if not econ or not pk or pk == "" then
		return false, "invalid"
	end
	local stVal = nil
	if status ~= nil and status ~= "" and status ~= "clear" then
		local s = H.safeStr(status)
		if not s or not C.VALID_LIST_OVERRIDES[s] then
			return false, "invalid"
		end
		stVal = s
	end
	local db = H.getDB(true)
	if not db then return false, "invalid" end
	local map = H.ensureListsMap(db, econ)
	map[pk] = stVal
	S.listRev = S.listRev + 1
	local ds = S.datasetCache and S.datasetCache.dataset or nil
	if ds and ds.econKey == econ then
		EFE.PatchRowListStatus(ds, pk, econ)
	else
		S.datasetCache = nil
	end
	return true, stVal
end

function H.resolveListStatus(pRec, override, empScoreSource)
	local ov = H.safeStr(override)
	if ov == "good" then
		return "good", "manual_good", ov
	elseif ov == "bad" then
		return "bad", "manual_bad", ov
	end
	if ov == nil and pRec and empScoreSource == "item" then
		local sold = H.safeNum(pRec.soldCount60) or H.safeNum(pRec.soldCount) or 0
		local exp = H.safeNum(pRec.expireCount) or 0
		local can = H.safeNum(pRec.cancelCount) or 0
		local costed = H.safeNum(pRec.costedSales) or 0
		local score = H.safeNum(pRec.empScore)
		local net = H.safeNum(pRec.realizedNetProfit, true) or 0
		if costed >= 2 and score ~= nil and score >= 7 and net > 0 then
			return "good", "auto_good", nil
		elseif ((sold + exp) >= 3 and score ~= nil and score <= 3)
			or (sold == 0 and exp >= 3)
			or (sold >= 1 and costed >= 1 and (can / sold) >= 3.0 and net <= 0) then
			return "bad", "auto_bad", nil
		end
	end
	return nil, (ov == "unbanned") and "manual_unbanned" or nil, ov
end

function EFE.NormalizeOpportunitySortCol(col)
	local c = H.safeStr(col)
	if not c or c == "" then return "netProfit" end
	return C.LEGACY_OPP_SORT_MAP[c] or c
end

function H.getVariantUndercutMap(econKey)
	local ce = H.safeTbl(ns.AHCancelEngine)
	if ce and type(ce.GetVariantUndercutMap) == "function" then
		local ok, map = pcall(ce.GetVariantUndercutMap, econKey)
		local tbl = ok and H.safeTbl(map) or nil
		if tbl then return tbl end
	end
	return C.EMPTY_TABLE
end

function EFE.RefreshUndercutFlags(dataset, econKey)
	local ds = H.safeTbl(dataset)
	if not ds or type(ds.rows) ~= "table" then return 0 end
	local econ = H.resolveEconKey(econKey or ds.econKey)
	local ucMap = H.getVariantUndercutMap(econ)
	local changed = 0
	local rows = ds.rows
	for i = 1, #rows do
		local r = rows[i]
		if r then
			local pk = r.personalKey
			if not pk and r.itemID and ((r.suffixID or 0) == 0 or r.canonicalSuffixName ~= nil) then
				pk = EFE.MakePersonalKey(r.itemID, r.canonicalSuffixName)
				r.personalKey = pk
			end
			local ucRec = (pk and ucMap[pk]) or nil
			local nextFlag = (ucRec ~= nil)
			if r.isUndercut ~= nextFlag or r.undercutInfo ~= ucRec then
				changed = changed + 1
			end
			r.isUndercut = nextFlag
			r.undercutInfo = ucRec
		end
	end
	return changed
end

---------------------------------------------------------------------------------------------------
-- Peer Multipliers & 4-Tier Average Sell Price Resolution
---------------------------------------------------------------------------------------------------

function EFE.ComputeSuffixPeerMultipliers(peerRows)
	local out = {
		cohort1 = {},
		cohort2 = {},
	}
	local rows = H.safeTbl(peerRows)
	if not rows then return out end

	local c1Vals, c1T12 = {}, {}
	local c2Vals, c2T12 = {}, {}

	for i = 1, #rows do
		local r = H.safeTbl(rows[i])
		if r then
			local sufName = H.safeStr(r.canonicalSuffixName) or H.safeStr(r.suffixName)
			local bracket = H.safeStr(r.levelBracket) or H.safeStr(r.bracket) or H.safeStr(r.bracketKey)
			local cat = H.safeStr(r.category) or H.safeStr(r.cat)
			local anchor = H.safeNum(r.baseAnchorCopper) or H.safeNum(r.baseAnchor) or 0
			if sufName and sufName ~= "" and bracket and bracket ~= "" and anchor > 0 then
				local tier = H.safeNum(r.priceTier)
				local peerPrice = nil
				local isT12 = false
				if tier and tier <= 2 then
					local p = H.safeNum(r.avgSellCopper)
					if p and p > 0 then
						peerPrice = p
						isT12 = true
					end
				elseif tier == nil then
					local explicitAvg = H.safeNum(r.avgSellCopper)
					if explicitAvg and explicitAvg > 0 then
						peerPrice = explicitAvg
						isT12 = true
					end
				end
				if not peerPrice then
					local cnt = H.safeNum(r.liveCount) or H.safeNum(r.activeCount) or H.safeNum(r.count) or 0
					if cnt >= 2 then
						local hasD = (r.hasDepth == true)
						local medC = H.safeNum(r.liveMedC) or H.safeNum(r.medC) or 0
						local minC = H.safeNum(r.buyCopper) or H.safeNum(r.liveMinC) or H.safeNum(r.minC) or 0
						local candidate = (hasD and medC > 0) and medC or minC
						if candidate > 0 then
							peerPrice = candidate
						end
					end
				end
				if peerPrice and peerPrice > 0 then
					local ratio = peerPrice / anchor
					if cat and cat ~= "" then
						local k1 = sufName .. "|" .. bracket .. "|" .. cat
						local list1 = c1Vals[k1]
						if not list1 then
							list1 = {}
							c1Vals[k1] = list1
							c1T12[k1] = 0
						end
						list1[#list1 + 1] = ratio
						if isT12 then c1T12[k1] = c1T12[k1] + 1 end
					end
					local c2Group = cat and C.COHORT2_GROUP[cat] or nil
					if c2Group then
						local k2 = sufName .. "|" .. bracket .. "|" .. c2Group
						local list2 = c2Vals[k2]
						if not list2 then
							list2 = {}
							c2Vals[k2] = list2
							c2T12[k2] = 0
						end
						list2[#list2 + 1] = ratio
						if isT12 then c2T12[k2] = c2T12[k2] + 1 end
					end
				end
			end
		end
	end

	for k1, list in pairs(c1Vals) do
		local n = #list
		if n >= C.PEER_MIN_COHORT then
			local med = H.trimmedMedianFloat(list)
			if med then
				local t12N = c1T12[k1] or 0
				local isCold = (t12N < C.PEER_MIN_COHORT)
				local maxCap = isCold and C.PEER_MULT_MAX_COLD or C.PEER_MULT_MAX
				out.cohort1[k1] = {
					mult = H.clamp(med, C.PEER_MULT_MIN, maxCap),
					count = n,
					t12Count = t12N,
					isColdStart = isCold,
				}
			end
		end
	end

	for k2, list in pairs(c2Vals) do
		local n = #list
		if n >= C.PEER_MIN_COHORT then
			local med = H.trimmedMedianFloat(list)
			if med then
				local t12N = c2T12[k2] or 0
				local isCold = (t12N < C.PEER_MIN_COHORT)
				local maxCap = isCold and C.PEER_MULT_MAX_COLD or C.PEER_MULT_MAX
				out.cohort2[k2] = {
					mult = H.clamp(med, C.PEER_MULT_MIN, maxCap),
					count = n,
					t12Count = t12N,
					isColdStart = isCold,
				}
			end
		end
	end

	return out
end

function H.computeStopLossBudget(targetPrice, buyCopper, depPerRelist, ahCutRate)
	local depForTarget = (depPerRelist and depPerRelist > 0) and depPerRelist or C.MIN_DEPOSIT_COPPER
	local oneMinusCut = math_max(0.01, 1 - (ahCutRate or C.DEFAULT_FACTION_CUT))
	local estGross = math_floor((targetPrice or 0) * oneMinusCut) - (buyCopper or 0)
	local maxRelists
	if estGross <= 0 or depForTarget > estGross * C.DEFAULTS.dmrTrapThreshold then
		maxRelists = 0
	else
		maxRelists = H.clamp(math_floor(C.DEFAULTS.dmrTrapThreshold * estGross / math_max(1, depForTarget)), 1, 8)
	end
	return maxRelists, maxRelists * depForTarget
end

function H.buildTierTooltipLines(info)
	if type(info) ~= "table" then return nil end
	local tier = info.priceTier
	local lines
	if tier == 1 then
		local pSold = info.personalSoldCount or 0
		local pMed = info.personalMedianGross or 0
		local histDays = info.histDays or 0
		local histMed = info.histMed
		local blendDesc
		if pSold >= 2 and histDays >= 3 and histMed and histMed > 0 then
			blendDesc = string_format("65%% Personal (%s, n=%d) + 35%% Ask Hist (%s, %dd)",
				H.formatCopperShort(pMed), pSold, H.formatCopperShort(histMed), histDays)
		elseif pSold == 1 and histDays >= 3 and histMed and histMed > 0 then
			blendDesc = string_format("40%% Personal (%s, n=1) + 60%% Ask Hist (%s, %dd)",
				H.formatCopperShort(pMed), H.formatCopperShort(histMed), histDays)
		else
			blendDesc = string_format("100%% Personal Realized (%s, n=%d)", H.formatCopperShort(pMed), pSold)
		end
		lines = {
			"Tier 1: Personal Realized",
			"Math: " .. blendDesc,
		}
		if info.wallClamped and info.wallCap and (info.liveSecondC or 0) > 0 then
			lines[#lines + 1] = string_format("Live Wall Clamp: 98%% of 2nd ask %s -> %s (%d listed)",
				H.formatCopperShort(info.liveSecondC), H.formatCopperShort(info.wallCap), info.liveCount or 0)
		end
	elseif tier == 2 then
		local histDays = info.histDays or 0
		local histMed = info.histMed or 0
		local liveSecondC = info.liveSecondC or 0
		local rawAsk = info.rawAsk or histMed
		local rawDesc
		if not info.rawAsk and liveSecondC > (info.liveMinC or info.buyCopper or 0) and histDays < 3 then
			local depthRef = ((info.liveMedC or 0) > 0) and info.liveMedC or liveSecondC
			rawAsk = math_min(depthRef, liveSecondC)
		end
		if liveSecondC > (info.liveMinC or info.buyCopper or 0) and histDays < 3 then
			rawDesc = string_format("Depth-confirmed ask %s (%dd, 2nd=%s)",
				H.formatCopperShort(rawAsk), histDays, H.formatCopperShort(liveSecondC))
		else
			rawDesc = string_format("%d-day trimmed ask median %s", histDays, H.formatCopperShort(histMed))
		end
		local singleSeller = (info.singleSellerAsk == true) or ((info.maxDailyCount or 0) <= 1)
		local askHaircut = singleSeller and C.SINGLE_SELLER_ASK_HAIRCUT or C.ASK_HAIRCUT
		local preClamp = math_floor((rawAsk or 0) * askHaircut)
		lines = {
			"Tier 2: Variant Ask History (ask-only)",
			string_format("Math: %s x %.2f haircut = %s", rawDesc, askHaircut, H.formatCopperShort(preClamp)),
		}
		if info.wallClamped and info.wallCap and liveSecondC > 0 then
			lines[#lines + 1] = string_format("Live Wall Clamp: 98%% of 2nd ask %s -> %s (%d listed)",
				H.formatCopperShort(liveSecondC), H.formatCopperShort(info.wallCap), info.liveCount or 0)
		end
		if singleSeller then
			lines[#lines + 1] = "Caution: Single-Seller Ask (max daily count = 1, 0.75x haircut)"
		end
	elseif tier == 3 then
		local baseAnchor = info.baseAnchorCopper or info.baseAnchor or 0
		local peerMult = info.peerMult or 1.0
		local peerCount = info.peerCount or 0
		local haircut = info.peerHaircut or C.PEER_COHORT1_HAIRCUT
		local cohortDesc = (info.peerCohort == 1) and "Suffix + Bracket + Category" or "Suffix + Bracket + Role"
		local preClamp = math_floor(baseAnchor * peerMult * haircut)
		local peerTag = info.peerLabel or (info.peerColdStart and "Peer Estimate" or "Suffix Peer Multiplier")
		lines = {
			"Tier 3: " .. peerTag,
			string_format("Math: Base anchor %s x %.2fx (%s, n=%d) x %.2f = %s",
				H.formatCopperShort(baseAnchor), peerMult, cohortDesc, peerCount, haircut, H.formatCopperShort(preClamp)),
		}
		if info.wallClamped and info.wallCap then
			if (info.liveSecondC or 0) > 0 and (info.liveCount or 0) >= 2 then
				lines[#lines + 1] = string_format("Live Wall Clamp: 98%% of 2nd ask %s -> %s (%d listed)",
					H.formatCopperShort(info.liveSecondC), H.formatCopperShort(info.wallCap), info.liveCount or 0)
			else
				lines[#lines + 1] = string_format("Browse Wall Cap: 125%% of min ask %s -> %s (%d listed)",
					H.formatCopperShort(info.buyCopper or 0), H.formatCopperShort(info.wallCap), info.liveCount or 0)
			end
		end
	else
		local testTarget = info.testTargetCopper or info.targetEvalPrice or 0
		local rawTarget = info.rawTarget or testTarget
		local bracketCeil = info.bracketCeiling or testTarget
		lines = {
			"Tier 4: Test the Market (thin/unproven variant)",
			string_format("Test Target: %s (raw %s, bracket cap %s)",
				H.formatCopperShort(testTarget), H.formatCopperShort(rawTarget), H.formatCopperShort(bracketCeil)),
			string_format("Stop-Loss Plan: max %d relists, deposit budget %s",
				info.maxRelists or 0, H.formatCopperShort(info.depositBudget or 0)),
		}
	end
	if info.isCompCapped == true and info.compCeilingCopper then
		lines[#lines + 1] = string_format(
			"Comp Ceiling: 95%% of %s (%s) -> %s",
			info.compCeilingSubName or "Comp",
			H.formatCopperShort(info.compCeilingAsk or 0),
			H.formatCopperShort(info.compCeilingCopper)
		)
	end
	return lines
end

function EFE.GetPriceTooltipLines(row)
	local r = H.safeTbl(row)
	if not r then return nil end
	if type(r.priceTooltipLines) == "table" then
		return r.priceTooltipLines
	end
	local lines = H.buildTierTooltipLines(r)
	r.priceTooltipLines = lines
	return lines
end

function EFE.ResolveAverageSellPrice(variantCtx, peerTables, personalRec, bracketP75ByKey, minProfitCopper, opts)
	local vc = H.safeTbl(variantCtx) or C.EMPTY_TABLE
	local pRec = H.safeTbl(personalRec)
	local peers = H.safeTbl(peerTables)
	local p75Map = H.safeTbl(bracketP75ByKey)
	local optTbl = type(opts) == "table" and opts or nil
	local skipTooltip = (optTbl ~= nil and optTbl.skipTooltip == true)
	local tiers12Only = (optTbl ~= nil and optTbl.tiers12Only == true)
	local cachedSummary = optTbl and optTbl.dailySummary or nil

	local suffixID = math_floor(H.safeNum(vc.suffixID, true) or 0)
	local canonSuffix = H.safeStr(vc.canonicalSuffixName) or H.safeStr(vc.suffixName)
	if not canonSuffix and suffixID ~= 0 then
		canonSuffix = EFE.GetCanonicalSuffixName(suffixID)
	end
	local bracket = H.safeStr(vc.levelBracket) or H.safeStr(vc.bracket) or H.safeStr(vc.bracketKey) or "1_19"
	local cat = H.safeStr(vc.category) or H.safeStr(vc.cat) or ""

	local buyCopper = math_max(0, math_floor(H.safeNum(vc.buyCopper) or H.safeNum(vc.liveMinC) or H.safeNum(vc.minC) or 0))
	local liveMinC = math_max(0, math_floor(H.safeNum(vc.liveMinC) or H.safeNum(vc.minC) or buyCopper))
	local liveMedC = math_max(0, math_floor(H.safeNum(vc.liveMedC) or H.safeNum(vc.medC) or 0))
	local liveSecondC = math_max(0, math_floor(H.safeNum(vc.liveSecondC) or H.safeNum(vc.secondC) or 0))
	local liveCount = math_max(0, math_floor(H.safeNum(vc.liveCount) or H.safeNum(vc.activeCount) or H.safeNum(vc.count) or 1))
	local baseAnchor = math_max(0, math_floor(H.safeNum(vc.baseAnchorCopper) or H.safeNum(vc.baseAnchor) or 0))
	local depPerRelist = H.safeNum(vc.depPerRelist)
	local ahCutRate = H.safeNum(vc.ahCutRate) or C.DEFAULT_FACTION_CUT
	local minProf = H.safeNum(minProfitCopper) or H.safeNum(vc.minProfitCopper) or C.DEFAULTS.minProfitCopper

	-- Extract daily representative asks from variant history (reuse precomputed summary in Pass 3)
	local histDays, histMed, maxDailyCount
	if cachedSummary then
		histDays = cachedSummary.histDays or 0
		histMed = cachedSummary.histMed
		maxDailyCount = cachedSummary.maxDailyCount or 0
	else
		local rawHist = vc.historyDays or vc.history
		local histArr = nil
		if type(rawHist) == "table" then
			histArr = (type(rawHist.days) == "table") and rawHist.days or rawHist
		end
		local dailyVals = {}
		maxDailyCount = 0
		if type(histArr) == "table" then
			for i = 1, #histArr do
				local d = H.safeTbl(histArr[i])
				if d then
					local dHasDepth = (d.hasDepth == true) or ((H.safeNum(d.flags) or 0) % 2 == 1)
					local dMed = H.safeNum(d.medC) or 0
					local dMin = H.safeNum(d.minC) or 0
					local repAsk = (dHasDepth and dMed > 0) and math_floor(dMed) or math_floor(dMin)
					if repAsk > 0 then
						dailyVals[#dailyVals + 1] = repAsk
					end
					local dc = math_floor(H.safeNum(d.count) or 0)
					if dc > maxDailyCount then
						maxDailyCount = dc
					end
				end
			end
		end
		histDays = #dailyVals
		if histDays == 0 and liveCount > maxDailyCount then
			maxDailyCount = liveCount
		end
		histMed = H.trimmedMedianInt(dailyVals, true)
	end

	-- Tier 1: Personal Realized (21d)
	local pSold = (pRec and H.safeNum(pRec.soldCount)) or 0
	local pMed = (pRec and H.safeNum(pRec.medianGross)) or 0
	if pSold >= 1 and pMed > 0 then
		local rawSell
		if pSold >= 2 and histDays >= 3 and histMed and histMed > 0 then
			rawSell = 0.65 * pMed + 0.35 * histMed
		elseif pSold == 1 and histDays >= 3 and histMed and histMed > 0 then
			rawSell = 0.40 * pMed + 0.60 * histMed
		else
			rawSell = pMed
		end
		local baseTarget = math_floor(rawSell)
		local avgSell = baseTarget
		local wallClamped = false
		local wallCap = nil
		local wallMinRatio = (pSold >= 2) and 0.70 or 0.55
		if liveCount >= 3 and liveSecondC > 0 and liveSecondC >= rawSell * wallMinRatio then
			wallCap = math_floor(liveSecondC * C.WALL_CLAMP_MULT)
			if wallCap < avgSell then
				avgSell = wallCap
				wallClamped = true
			end
		end
		local maxRelists, depBudget = H.computeStopLossBudget(avgSell, buyCopper, depPerRelist, ahCutRate)
		local res1 = {
			priceTier = 1,
			priceTierLabel = "Personal Realized",
			priceTierBadge = "T1",
			avgSellCopper = avgSell,
			baseTarget = baseTarget,
			testTargetCopper = nil,
			maxRelists = maxRelists,
			depositBudget = depBudget,
			singleSellerAsk = false,
			wallClamped = wallClamped,
			wallCap = wallCap,
			histDays = histDays,
			histMed = histMed,
			maxDailyCount = maxDailyCount,
			personalSoldCount = pSold,
			personalMedianGross = pMed,
			liveSecondC = liveSecondC,
			liveCount = liveCount,
		}
		if not skipTooltip then
			res1.tooltipLines = H.buildTierTooltipLines(res1)
		end
		return res1
	end

	-- Tier 2: Variant Ask History
	local hasAskHistory = (histMed ~= nil and histMed > 0)
		and (histDays >= 3 or (histDays >= 2 and (liveCount >= 2 or (liveSecondC > liveMinC))))
	if hasAskHistory then
		local rawAsk
		if liveSecondC > liveMinC and histDays < 3 then
			local depthRef = (liveMedC > 0) and liveMedC or liveSecondC
			rawAsk = math_min(depthRef, liveSecondC)
		else
			rawAsk = histMed
		end
		local singleSellerAsk = (maxDailyCount <= 1)
		local askHaircut = singleSellerAsk and C.SINGLE_SELLER_ASK_HAIRCUT or C.ASK_HAIRCUT
		local rawT2 = rawAsk * askHaircut
		local baseTarget = math_floor(rawT2)
		local avgSell = baseTarget
		local wallClamped = false
		local wallCap = nil
		if liveCount >= 2 and liveSecondC > 0 and liveSecondC >= rawT2 * 0.70 then
			wallCap = math_floor(liveSecondC * C.WALL_CLAMP_MULT)
			if wallCap < avgSell then
				avgSell = wallCap
				wallClamped = true
			end
		end
		local maxRelists, depBudget = H.computeStopLossBudget(avgSell, buyCopper, depPerRelist, ahCutRate)
		local res2 = {
			priceTier = 2,
			priceTierLabel = "Variant Ask History",
			priceTierBadge = "T2",
			avgSellCopper = avgSell,
			baseTarget = baseTarget,
			testTargetCopper = nil,
			maxRelists = maxRelists,
			depositBudget = depBudget,
			singleSellerAsk = singleSellerAsk,
			wallClamped = wallClamped,
			wallCap = wallCap,
			histDays = histDays,
			histMed = histMed,
			rawAsk = rawAsk,
			maxDailyCount = maxDailyCount,
			liveSecondC = liveSecondC,
			liveMinC = liveMinC,
			liveMedC = liveMedC,
			liveCount = liveCount,
		}
		if not skipTooltip then
			res2.tooltipLines = H.buildTierTooltipLines(res2)
		end
		return res2
	end

	if tiers12Only then
		return {
			priceTier = 99,
			dailySummary = {
				histDays = histDays,
				histMed = histMed,
				maxDailyCount = maxDailyCount,
			},
		}
	end

	-- Tier 3: Suffix Peer Multiplier (Cohort 1 -> Cohort 2 role group, no cross-bracket fallback)
	local skipT3OffStat = false
	local sd = H.safeTbl(vc._staticDemand)
	if sd then
		if (H.safeNum(sd.matchedClasses) or 0) <= 1 and (H.safeNum(sd.statPts) or 0) < 15 then
			skipT3OffStat = true
		end
	elseif vc.matchedClasses ~= nil and vc.statPts ~= nil then
		if (H.safeNum(vc.matchedClasses) or 0) <= 1 and (H.safeNum(vc.statPts) or 0) < 15 then
			skipT3OffStat = true
		end
	end

	if not skipT3OffStat and suffixID ~= 0 and canonSuffix and baseAnchor > 0 and peers then
		local peerRec = nil
		local peerCohort = nil
		local haircut = nil
		local c1Tbl = H.safeTbl(peers.cohort1)
		if c1Tbl and cat ~= "" then
			local rec1 = c1Tbl[canonSuffix .. "|" .. bracket .. "|" .. cat]
			if rec1 and (rec1.count or 0) >= C.PEER_MIN_COHORT then
				peerRec = rec1
				peerCohort = 1
				haircut = C.PEER_COHORT1_HAIRCUT
			end
		end
		if not peerRec then
			local c2Tbl = H.safeTbl(peers.cohort2)
			local c2Group = C.COHORT2_GROUP[cat]
			if c2Tbl and c2Group then
				local rec2 = c2Tbl[canonSuffix .. "|" .. bracket .. "|" .. c2Group]
				if rec2 and (rec2.count or 0) >= C.PEER_MIN_COHORT then
					peerRec = rec2
					peerCohort = 2
					haircut = C.PEER_COHORT2_HAIRCUT
				end
			end
		end
		if peerRec then
			local baseTarget = math_floor(baseAnchor * peerRec.mult * haircut)
			local avgSell = baseTarget
			local wallClamped = false
			local wallCap = nil
			if liveCount >= 2 and liveSecondC > 0 then
				wallCap = math_floor(liveSecondC * C.WALL_CLAMP_MULT)
				if wallCap < avgSell then
					avgSell = wallCap
					wallClamped = true
				end
			elseif (vc.hasDepth ~= true) and liveSecondC == 0 and liveCount >= 3 and buyCopper >= baseAnchor * 1.15 then
				wallCap = math_floor(buyCopper * 1.25)
				if wallCap < avgSell then
					avgSell = wallCap
					wallClamped = true
				end
			end
			local maxRelists, depBudget = H.computeStopLossBudget(avgSell, buyCopper, depPerRelist, ahCutRate)
			local peerTag = peerRec.isColdStart and "Peer Estimate" or "Suffix Peer Multiplier"
			local res3 = {
				priceTier = 3,
				priceTierLabel = "Suffix Peer Multiplier",
				priceTierBadge = "T3",
				avgSellCopper = avgSell,
				baseTarget = baseTarget,
				testTargetCopper = nil,
				maxRelists = maxRelists,
				depositBudget = depBudget,
				singleSellerAsk = false,
				wallClamped = wallClamped,
				wallCap = wallCap,
				histDays = histDays,
				histMed = histMed,
				maxDailyCount = maxDailyCount,
				peerCohort = peerCohort,
				peerCount = peerRec.count,
				peerMult = peerRec.mult,
				peerHaircut = haircut,
				peerColdStart = (peerRec.isColdStart == true),
				peerLabel = peerTag,
				baseAnchorCopper = baseAnchor,
				buyCopper = buyCopper,
				liveSecondC = liveSecondC,
				liveCount = liveCount,
			}
			if not skipTooltip then
				res3.tooltipLines = H.buildTierTooltipLines(res3)
			end
			return res3
		end
	end

	-- Tier 4: Test the Market (never reports avgSellCopper)
	local p75 = p75Map and H.safeNum(p75Map[bracket]) or nil
	local buy25 = math_floor(buyCopper * 2.5)
	local bracketCeiling = math_max(buy25, p75 and math_floor(p75) or buy25)
	local depForTarget = (depPerRelist and depPerRelist > 0) and depPerRelist or C.MIN_DEPOSIT_COPPER
	local oneMinusCut = math_max(0.01, 1 - ahCutRate)
	local rawTarget = math_max(
		math_floor(buyCopper * 1.45),
		math_floor((buyCopper + 3 * depForTarget + minProf) / oneMinusCut)
	)
	local testTargetCopper = math_min(rawTarget, bracketCeiling)
	local maxRelists, depositBudget = H.computeStopLossBudget(testTargetCopper, buyCopper, depForTarget, ahCutRate)

	local res4 = {
		priceTier = 4,
		priceTierLabel = "Test the Market",
		priceTierBadge = "T4",
		avgSellCopper = nil,
		baseTarget = testTargetCopper,
		testTargetCopper = testTargetCopper,
		bracketCeiling = bracketCeiling,
		rawTarget = rawTarget,
		maxRelists = maxRelists,
		depositBudget = depositBudget,
		singleSellerAsk = false,
		wallClamped = false,
		wallCap = nil,
		histDays = histDays,
		histMed = histMed,
		maxDailyCount = maxDailyCount,
	}
	if not skipTooltip then
		res4.tooltipLines = H.buildTierTooltipLines(res4)
	end
	return res4
end

---------------------------------------------------------------------------------------------------
-- Acyclic Demand Base (0-90) & Forever Deposit-Burn Metrics
---------------------------------------------------------------------------------------------------

function H.computeStaticDemand(rec, itemID, itemLevel, suffixID, mergedStats, isWearableFn, schoolPowerFn)
	local iid = H.safeNum(itemID) or (rec and (H.safeNum(rec.id) or H.safeNum(rec.itemID)))
	local ilv = H.safeNum(itemLevel) or (rec and H.safeNum(rec.ilvl)) or 0
	local suf = H.safeNum(suffixID, true) or 0
	if mergedStats == nil and rec ~= nil and iid and iid > 0 then
		local bc = H.getBoECatalog()
		if bc and type(bc.IsLoaded) == "function" and bc.IsLoaded()
			and type(bc.GetItemIfLoaded) == "function" and type(bc.GetStaticDemand) == "function"
			and bc.GetItemIfLoaded(iid) == rec then
			local bsd = bc.GetStaticDemand(iid, ilv, suf)
			if bsd then return bsd end
		end
	end

	if S.staticDemandFnRefs.isWearable ~= isWearableFn or S.staticDemandFnRefs.schoolPower ~= schoolPowerFn then
		S.staticDemandCache = {}
		S.staticDemandCount = 0
		S.staticDemandFnRefs.isWearable = isWearableFn
		S.staticDemandFnRefs.schoolPower = schoolPowerFn
	end
	local canCacheStatic = (mergedStats == nil and rec ~= nil and iid ~= nil and iid > 0
		and type(isWearableFn) == "function" and type(schoolPowerFn) == "function")
	local cacheKey = nil
	if canCacheStatic then
		cacheKey = tostring(math_floor(iid)) .. ":" .. tostring(math_floor(ilv)) .. ":" .. tostring(math_floor(suf))
		local hit = S.staticDemandCache[cacheKey]
		if hit then
			return hit
		end
	end

	local effLv = H.getEffectiveReqLevel(rec)
	local cat = EFE.GetCategory(rec)
	local equipLoc = (rec and H.safeStr(rec.equipLoc)) or ""
	local sub = rec and H.safeNum(rec.sub, true)
	if rec and sub == nil then sub = H.safeNum(rec.subClassID, true) end
	local stats = H.safeTbl(mergedStats) or H.buildMergedStats(rec, iid, ilv > 0 and ilv or nil, suf)

	local hasDefStats = ((H.safeNum(stats.def, true) or 0)
		+ (H.safeNum(stats.dodge, true) or 0)
		+ (H.safeNum(stats.parry, true) or 0)
		+ (H.safeNum(stats.block, true) or 0)) > 0

	local hasSpecialStats = ((H.safeNum(stats.hit, true) or 0)
		+ (H.safeNum(stats.spellHit, true) or 0)
		+ (H.safeNum(stats.crit, true) or 0)
		+ (H.safeNum(stats.spellCrit, true) or 0)
		+ (H.safeNum(stats.haste, true) or 0)
		+ (H.safeNum(stats.spellHaste, true) or 0)
		+ (H.safeNum(stats.mp5, true) or 0)) > 0

	local minPower = math_max(3, math_floor(effLv * 0.25))
	local minTankPower = math_max(20, math_floor(effLv * 1.5))

	local matchedClassSet = {}
	local matchedRoleSet = {}
	local schoolPowerCache = {}
	local matchedSchoolPowers = {}
	local peakRatio = 0
	local peakSchool = nil
	local peakRole = nil

	if rec and type(isWearableFn) == "function" and type(schoolPowerFn) == "function" then
		local isCloth = (cat == "cloth")
		local needsDefForTank = (cat ~= nil and C.TANK_DEF_GUARD_CATS[cat] == true)
		for ci = 1, #C.CLASS_ORDER do
			local classFile = C.CLASS_ORDER[ci]
			if isWearableFn(rec, effLv, classFile, C.ALL_MAX_PROFS) then
				local pairsList = C.CLASS_SCHOOL_ROLES[classFile]
				for pi = 1, #pairsList do
					local pair = pairsList[pi]
					local schoolKey = pair[1]
					local role = pair[2]
					local skip = false
					if isCloth and (role == "tank" or role == "physical") then
						skip = true
					elseif needsDefForTank and role == "tank" and not hasDefStats then
						skip = true
					end
					if not skip then
						local pwr = schoolPowerCache[schoolKey]
						if pwr == nil then
							local totalPower = schoolPowerFn(stats, schoolKey, equipLoc, sub, false)
							pwr = H.safeNum(totalPower) or 0
							schoolPowerCache[schoolKey] = pwr
						end
						local thresh = (role == "tank") and minTankPower or minPower
						if pwr >= thresh then
							matchedClassSet[classFile] = true
							matchedRoleSet[role] = true
							local prevMatched = matchedSchoolPowers[schoolKey]
							if not prevMatched or pwr > prevMatched then
								matchedSchoolPowers[schoolKey] = pwr
							end
							local scale = C.ROLE_NORM_SCALE[role] or 1.0
							local ratio = pwr / math_max(1, effLv * scale)
							if ratio > peakRatio then
								peakRatio = ratio
								peakSchool = schoolKey
								peakRole = role
							end
						end
					end
				end
			end
		end
	end

	local classes = {}
	local classMask = 0
	for ci = 1, #C.CLASS_ORDER do
		local cf = C.CLASS_ORDER[ci]
		if matchedClassSet[cf] then
			classes[#classes + 1] = cf
			classMask = classMask + C.CLASS_BITS[ci]
		end
	end
	local roles = {}
	for ri = 1, #C.ROLE_ORDER do
		local rl = C.ROLE_ORDER[ri]
		if matchedRoleSet[rl] then
			roles[#roles + 1] = rl
		end
	end

	local matchedClasses = #classes
	local matchedRoles = #roles
	local breadthPts = math_min(40, matchedClasses * 5 + matchedRoles * 2)
	local statPts = math_min(30, math_floor(peakRatio * 20))

	local staticRes = {
		breadthPts = breadthPts,
		statPts = statPts,
		matchedClasses = matchedClasses,
		matchedRoles = matchedRoles,
		classes = classes,
		roles = roles,
		classMask = classMask,
		schoolPowers = schoolPowerCache,
		matchedSchoolPowers = matchedSchoolPowers,
		hasSpecialStats = hasSpecialStats,
		isPhysicalOrTank = (matchedRoleSet.physical == true or matchedRoleSet.tank == true),
		peakRatio = peakRatio,
		peakSchool = peakSchool,
		peakRole = peakRole,
		effLv = effLv,
		category = cat,
	}
	if cacheKey then
		if S.staticDemandCount >= C.MAX_STATIC_DEMAND_CACHE then
			S.staticDemandCache = {}
			S.staticDemandCount = 0
		end
		S.staticDemandCache[cacheKey] = staticRes
		S.staticDemandCount = S.staticDemandCount + 1
	end
	return staticRes
end

function H.finalizeDemandBase(staticRes, salesPerDay, activeCount, isCraftedGlut)
	local spd = H.safeNum(salesPerDay) or 0
	local cnt = H.safeNum(activeCount) or 0
	local velPts
	if spd >= 5 then
		velPts = 12
	elseif spd >= 2 then
		velPts = 9
	elseif spd >= 0.5 then
		velPts = 6
	elseif spd > 0 then
		velPts = 3
	else
		velPts = 0
	end
	local supplyPts
	if cnt <= 3 then
		supplyPts = 8
	elseif cnt <= 6 then
		supplyPts = 5
	elseif cnt <= 9 then
		supplyPts = 2
	else
		supplyPts = 0
	end
	local liqPts = (isCraftedGlut == true) and 0 or (velPts + supplyPts)
	local demandBase = staticRes.breadthPts + staticRes.statPts + liqPts

	return {
		demandBase = demandBase,
		breadthPts = staticRes.breadthPts,
		statPts = staticRes.statPts,
		liqPts = liqPts,
		velPts = velPts,
		supplyPts = supplyPts,
		matchedClasses = staticRes.matchedClasses,
		matchedRoles = staticRes.matchedRoles,
		classes = staticRes.classes,
		roles = staticRes.roles,
		peakRatio = staticRes.peakRatio,
		peakSchool = staticRes.peakSchool,
		peakRole = staticRes.peakRole,
		effLv = staticRes.effLv,
		category = staticRes.category,
	}
end

function H.computeDemandBaseWithIlvl(itemRec, itemID, itemLevel, suffixID, salesPerDay, activeCount, isCraftedGlut)
	local rec = H.safeTbl(itemRec)
	local ae = H.safeTbl(ns.ArmoryEngine)
	local isWearableFn = ae and ae.IsWearableNow or nil
	local schoolPowerFn = ae and ae.ComputeSchoolPowerValues or nil
	local staticRes = H.computeStaticDemand(rec, itemID, itemLevel, suffixID, nil, isWearableFn, schoolPowerFn)
	return H.finalizeDemandBase(staticRes, salesPerDay, activeCount, isCraftedGlut)
end

function EFE.ComputeDemandBase(itemRec, suffixID, mergedStats, salesPerDay, activeCount, isCraftedGlut)
	local rec = H.safeTbl(itemRec)
	local ae = H.safeTbl(ns.ArmoryEngine)
	local isWearableFn = ae and ae.IsWearableNow or nil
	local schoolPowerFn = ae and ae.ComputeSchoolPowerValues or nil
	local staticRes = H.computeStaticDemand(rec, nil, nil, suffixID, mergedStats, isWearableFn, schoolPowerFn)
	return H.finalizeDemandBase(staticRes, salesPerDay, activeCount, isCraftedGlut)
end

function H.computeExpectedRelists(demandBase, salesPerDay, personalRec)
	if type(personalRec) == "table" then
		local effSettled = H.safeNum(personalRec.effSettled)
		if effSettled == nil then
			local nonRep = H.safeNum(personalRec.nonRepriceCancelCount)
			if nonRep == nil then nonRep = H.safeNum(personalRec.cancelCount) or 0 end
			effSettled = (H.safeNum(personalRec.soldCount60) or H.safeNum(personalRec.soldCount) or 0)
				+ (H.safeNum(personalRec.expireCount) or 0)
				+ 0.25 * nonRep
		end
		local pRel = H.safeNum(personalRec.personalRelistsPerSale)
		if effSettled >= 3 and pRel and pRel > 0 then
			return H.clamp(pRel, 1.0, 12.0), "personal"
		end
	end
	local baseRel
	if demandBase >= 68 then
		baseRel = 1.5
	elseif demandBase >= 50 then
		baseRel = 2.5
	elseif demandBase >= 32 then
		baseRel = 4.0
	else
		baseRel = 6.5
	end
	local spd = H.safeNum(salesPerDay) or 0
	if spd < 0.5 then
		baseRel = baseRel + 1.0
	elseif spd >= 5 then
		baseRel = baseRel - 0.5
	end
	return H.clamp(baseRel, 1.0, 12.0), "model"
end

function EFE.ComputeDepositMetrics(vendorSell, buyCopper, targetPrice, durationHours, expRelists, isNeutral, expRelistsSource, personalRec)
	local buyC = math_max(0, math_floor(H.safeNum(buyCopper) or 0))
	local targetC = math_max(0, math_floor(H.safeNum(targetPrice) or 0))
	local hours = H.normalizeDuration(durationHours)
	local relists = H.safeNum(expRelists)
	if not relists or relists <= 0 then relists = 1.0 end
	local relSource = H.safeStr(expRelistsSource) or "model"
	local expFailedRelists = (relSource == "model")
		and math_max(0.25, relists - 1.0)
		or math_max(0.0, relists - 1.0)
	local neutral = (isNeutral == true)

	local se = H.safeTbl(ns.SniperEngine)
	local ahCutRate = neutral
		and ((se and H.safeNum(se.NEUTRAL_AH_CUT)) or C.DEFAULT_NEUTRAL_CUT)
		or ((se and H.safeNum(se.FACTION_AH_CUT)) or C.DEFAULT_FACTION_CUT)
	local grossMargin = math_floor(targetC * (1 - ahCutRate)) - buyC

	local vs = H.safeNum(vendorSell)
	if vs == nil then
		return {
			vendorSell = nil,
			depPerRelist = nil,
			expRelists = relists,
			expFailedRelists = expFailedRelists,
			expDepositBurn = nil,
			grossMargin = grossMargin,
			netProfit = nil,
			roiPct = nil,
			dmr = nil,
			isDepositTrap = true,
			depositUnknown = true,
			depositBonus = 0,
			ahCutRate = ahCutRate,
			isNeutral = neutral,
			durationHours = hours,
			suggest2hHint = false,
			hint2hText = nil,
		}
	end

	vs = math_floor(vs)
	local depPerRelist = H.computeForeverDeposit(vs, 1, hours, neutral)
	local expDepositBurn = math_floor(depPerRelist * expFailedRelists)
	local netProfit = grossMargin - expDepositBurn
	local roiPct = (buyC > 0) and (netProfit / buyC * 100) or 0
	local dmr, isDepositTrap, depositBonus
	if grossMargin <= 0 then
		dmr = nil
		isDepositTrap = false
		depositBonus = 0
	else
		dmr = expDepositBurn / grossMargin
		isDepositTrap = (dmr > C.DEFAULTS.dmrTrapThreshold)
			or (expFailedRelists > 0 and depPerRelist > C.MIN_DEPOSIT_COPPER and depPerRelist > grossMargin * 0.25)
		if dmr <= 0.10 then
			depositBonus = 10
		elseif dmr >= 0.35 then
			depositBonus = 0
		else
			depositBonus = math_floor((0.35 - dmr) / 0.25 * 10 + 0.5)
		end
	end

	-- Honest 2h savings tooltip hint (Forever deposits scale linearly at 2.5%/h)
	local suggest2hHint = false
	local hint2hText = nil
	local dmr2h, netProfit2h, expDepositBurn2h, dep2h = nil, nil, nil, nil
	if isDepositTrap and hours > 2 and grossMargin > 0 then
		local passiveFailed = expFailedRelists
		local activeFailed = 0
		if relSource == "personal" and type(personalRec) == "table" then
			local sold = H.safeNum(personalRec.soldCount60) or H.safeNum(personalRec.soldCount) or 0
			local exp = H.safeNum(personalRec.expireCount) or 0
			local nonRep = H.safeNum(personalRec.nonRepriceCancelCount)
			if nonRep == nil then nonRep = H.safeNum(personalRec.cancelCount) or 0 end
			local rawPass = (sold > 0) and (exp / sold) or exp
			local rawAct = (sold > 0) and ((0.5 * nonRep) / sold) or math_min(2.0, 0.5 * nonRep)
			local rawSum = rawPass + rawAct
			if rawSum > 0 then
				local scale = math_min(1.0, expFailedRelists / rawSum)
				passiveFailed = rawPass * scale
				activeFailed = rawAct * scale
			else
				passiveFailed = 0
				activeFailed = 0
			end
		end
		dep2h = H.computeForeverDeposit(vs, 1, 2, neutral)
		local expFailed2h = passiveFailed * (hours / 2) + activeFailed
		expDepositBurn2h = math_floor(dep2h * expFailed2h)
		netProfit2h = grossMargin - expDepositBurn2h
		dmr2h = expDepositBurn2h / grossMargin
		local trap2h = (dmr2h > C.DEFAULTS.dmrTrapThreshold)
			or (expFailed2h > 0 and dep2h > C.MIN_DEPOSIT_COPPER and dep2h > grossMargin * 0.25)
		if (not trap2h) and dmr2h <= C.DEFAULTS.dmrTrapThreshold and netProfit2h > 0
			and (expDepositBurn2h < expDepositBurn or (depPerRelist > grossMargin * 0.25 and dep2h <= grossMargin * 0.25)) then
			suggest2hHint = true
			hint2hText = string_format("Tip: Switch to 2h duration (dep %s, DMR %.0f%%, Net %s)",
				H.formatCopperShort(dep2h), dmr2h * 100, H.formatCopperShort(netProfit2h))
		end
	end

	return {
		vendorSell = vs,
		depPerRelist = depPerRelist,
		expRelists = relists,
		expFailedRelists = expFailedRelists,
		expDepositBurn = expDepositBurn,
		grossMargin = grossMargin,
		netProfit = netProfit,
		roiPct = roiPct,
		dmr = dmr,
		isDepositTrap = isDepositTrap,
		depositUnknown = false,
		depositBonus = depositBonus,
		ahCutRate = ahCutRate,
		isNeutral = neutral,
		durationHours = hours,
		suggest2hHint = suggest2hHint,
		hint2hText = hint2hText,
		dmr2h = dmr2h,
		netProfit2h = netProfit2h,
		expDepositBurn2h = expDepositBurn2h,
		dep2h = dep2h,
	}
end

---------------------------------------------------------------------------------------------------
-- Acyclic 5-Pass Dataset Builder
---------------------------------------------------------------------------------------------------

function H.readBaseItemDemand(itemID, econKey, cacheByItem)
	local cached = cacheByItem[itemID]
	if cached then return cached end

	local salesPerDay = nil
	if type(ns.GetMultiSourceDemand) == "function" then
		local ok, msd = pcall(ns.GetMultiSourceDemand, itemID, econKey)
		local dt = ok and H.safeTbl(msd) or nil
		if dt then
			salesPerDay = H.safeNum(dt.effectiveDailySold) or H.safeNum(dt.dailySold)
		end
	end
	if salesPerDay == nil then
		local se = H.safeTbl(ns.SniperEngine)
		if se and type(se.GetItemDemand) == "function" then
			local ok, ds = pcall(se.GetItemDemand, itemID, econKey)
			if ok then
				salesPerDay = H.safeNum(ds)
			end
		end
	end
	salesPerDay = salesPerDay or 0

	local mktPrice, mktListed = nil, nil
	if type(ns.GetItemMarketPrice) == "function" then
		local ok, p, _, listed = pcall(ns.GetItemMarketPrice, itemID, econKey)
		if ok then
			mktPrice = H.safeNum(p)
			mktListed = H.safeNum(listed)
		end
	end

	local snapRec = nil
	local pricing = H.safeTbl(ns.Pricing)
	if pricing and type(pricing.GetItemSnapshotLatest) == "function" then
		local ok, rec = pcall(pricing.GetItemSnapshotLatest, itemID, econKey)
		if ok then
			snapRec = H.safeTbl(rec)
		end
	end

	local baseListed = mktListed or (snapRec and H.safeNum(snapRec.qty)) or 0
	local snapMarketValue = (snapRec and H.safeNum(snapRec.marketValue)) or 0
	local liveMktPrice = mktPrice or 0
	local baseMarketValue = (snapMarketValue > 0) and snapMarketValue or liveMktPrice

	local info = {
		salesPerDay = salesPerDay,
		baseListed = math_floor(baseListed),
		snapMarketValue = math_floor(snapMarketValue),
		mktPrice = math_floor(liveMktPrice),
		baseMarketValue = math_floor(baseMarketValue),
	}
	cacheByItem[itemID] = info
	return info
end

function H.evaluateCraftedItem(itemID, econKey, craftCache, ad, boeCat)
	local cached = craftCache[itemID]
	if cached ~= nil then
		return cached
	end
	local rbo = H.safeTbl(ns.RECIPES_BY_OUTPUT)
	local recList = rbo and H.safeTbl(rbo[itemID]) or nil
	local hasRecipe = false
	local bestCost = nil
	local adLoaded = (ad and type(ad.IsLoaded) == "function" and ad.IsLoaded() == true and type(ad.GetItem) == "function")
	local bc = boeCat or H.getBoECatalog()
	local bcGet = (bc and type(bc.GetItem) == "function") and bc.GetItem or nil
	if recList and #recList > 0 then
		local smartFn = ns.ComputeSmartCraftCost
		local itemBopMap = H.safeTbl(ns.ITEM_BOP)
		local adGet = adLoaded and ad.GetItem or nil
		for i = 1, #recList do
			local rec = H.safeTbl(recList[i])
			if rec and not rec.isEnchant and rec.bop ~= true then
				hasRecipe = true
				local reagents = rec.reagents
				if type(smartFn) == "function" and type(reagents) == "table" and #reagents > 0 then
					local hasBoPReagent = false
					for ri = 1, #reagents do
						local rg = reagents[ri]
						local rid = rg and H.safeNum(rg[1] or rg.itemID) or nil
						if not rid or rid <= 0 then
							hasBoPReagent = true
							break
						end
						rid = math_floor(rid)
						if itemBopMap and itemBopMap[rid] == true then
							hasBoPReagent = true
							break
						end
						if adGet then
							local adRec = adGet(rid)
							if adRec and adRec.bop == true then
								hasBoPReagent = true
								break
							end
						end
					end
					if not hasBoPReagent then
						local ok, cCost, breakdown = pcall(smartFn, reagents, rec.numMade, itemID, {
							subCraftMode = "buy_only",
							econKey = econKey,
						})
						local cNum = ok and H.safeNum(cCost) or nil
						if cNum and cNum > 0 then
							local allPriced = true
							if type(breakdown) == "table" and #breakdown > 0 then
								for bi = 1, #breakdown do
									local br = breakdown[bi]
									local uc = br and H.safeNum(br.unitCost) or nil
									if not uc or uc <= 0 then
										allPriced = false
										break
									end
								end
							end
							if allPriced and (not bestCost or cNum < bestCost) then
								bestCost = cNum
							end
						end
					end
				end
			end
		end
	end

	local poolCount = 1
	local expectedCost = bestCost
	if hasRecipe then
		local bItem = bcGet and bcGet(itemID) or nil
		local pc = bItem and H.safeNum(bItem.craftPoolCount) or nil
		if pc == nil and (adLoaded or bcGet == nil) and ad and type(ad.GetCraftSuffixPool) == "function" then
			local ok, pool = pcall(ad.GetCraftSuffixPool, itemID)
			local pt = ok and H.safeTbl(pool) or nil
			pc = pt and H.safeNum(pt.count) or nil
		end
		if pc and pc > 1 then
			poolCount = math_floor(pc)
			if expectedCost and expectedCost > 0 then
				expectedCost = expectedCost * poolCount
			end
		end
	end

	local res = {
		hasRecipe = hasRecipe,
		baseCraftCost = bestCost and math_floor(bestCost + 0.5) or nil,
		craftCost = expectedCost and math_floor(expectedCost + 0.5) or nil,
		craftPoolCount = poolCount,
	}
	craftCache[itemID] = res
	return res
end

function H.isRowOversupplied(row, maxStock)
	local lim = H.safeNum(maxStock)
	if not lim or lim <= 0 then return false end
	if not row then return false end
	if row.sweepExact == true and (H.safeNum(row.sweepQty) or 0) >= 2 then
		return false
	end
	local tgt = H.safeNum(row.targetEvalPrice) or H.safeNum(row.avgSellCopper) or H.safeNum(row.testTargetCopper) or 0
	local buyC = H.safeNum(row.buyCopper) or 0
	if tgt > 0 and buyC > 0 and buyC <= tgt * 0.35 then
		return false
	end
	local compCnt = H.safeNum(row.competitiveCount)
	if compCnt == nil then
		compCnt = H.safeNum(row.liveCount) or H.safeNum(row.activeCount)
	end
	if compCnt == nil then
		return row.isOversupplied == true
	end
	return compCnt > lim
end

function H.rowGoldPotential(row)
	if not row then return 0 end
	if row.sweepExact == true and (H.safeNum(row.sweepQty) or 0) >= 2 and H.safeNum(row.sweepNetProfit, true) ~= nil then
		return row.sweepNetProfit
	end
	return H.safeNum(row.netProfit, true) or 0
end

function H.rowPassesReadyGate(row, opts)
	if not row or row.isLive ~= true then return false end
	if (row.priceTier or 4) > 3 then return false end
	if row.depositUnknown == true then return false end
	if row.listStatus == "bad" then return false end
	local useSweep = (row.sweepExact == true and (H.safeNum(row.sweepQty) or 0) >= 2 and H.safeNum(row.sweepNetProfit, true) ~= nil)
	local effTrap = useSweep and (row.sweepIsDepositTrap == true) or (row.isDepositTrap == true)
	if opts.hideDepositTraps ~= false and effTrap then return false end
	if opts.hideCraftedGlut ~= false and row.isCraftedGlut == true then return false end
	local maxStock = opts.maxStock
	if maxStock == nil then maxStock = C.DEFAULTS.maxStock end
	if maxStock > 0 and H.isRowOversupplied(row, maxStock) then return false end
	local maxBuy = opts.maxBuyCopper
	if maxBuy == nil then maxBuy = C.DEFAULTS.maxBuyCopper end
	if maxBuy > 0 and row.buyCopper > maxBuy then return false end
	local minProf = opts.minProfitCopper
	if minProf == nil then minProf = C.DEFAULTS.minProfitCopper end
	local effNet = useSweep and row.sweepNetProfit or row.netProfit
	if effNet == nil or effNet < minProf then return false end
	local minRoi = opts.minRoiPct
	if minRoi == nil then minRoi = C.DEFAULTS.minRoiPct end
	local effRoi = useSweep and row.sweepRoiPct or row.roiPct
	if effRoi == nil or effRoi < minRoi then return false end
	return true
end

function H.buildOwnedActiveCounts(econKey)
	local econ = H.resolveEconKey(econKey)
	if not econ or econ == "" then return nil end

	local byPersonalKey = {}
	local byItemIDUnattributed = {}
	local seenAID = {}
	local anyFound = false

	local function resolveSufName(row)
		if type(row) ~= "table" then return nil end
		local cs = H.safeStr(row.canonicalSuffixName)
		if cs ~= nil then return cs end
		local sid = H.safeNum(row.suffixID, true)
		if sid ~= nil then
			if sid == 0 then return "" end
			local cFromId = EFE.GetCanonicalSuffixName(sid)
			if cFromId then return cFromId end
		end
		local nm = H.safeStr(row.name)
		local lnk = H.safeStr(row.itemLink)
		if (nm and nm ~= "") or (lnk and lnk ~= "") then
			local extracted, okSuf = H.extractLedgerSuffix({
				extra = { name = nm, itemLink = lnk },
			})
			if okSuf then
				return extracted or ""
			end
		end
		return nil
	end

	local function addCount(itemID, sufName, qty)
		local id = H.safeNum(itemID)
		if not id or id <= 0 then return end
		id = math_floor(id)
		local q = math_max(1, math_floor(H.safeNum(qty) or 1))
		if sufName ~= nil then
			local pk = EFE.MakePersonalKey(id, sufName)
			if pk then
				byPersonalKey[pk] = (byPersonalKey[pk] or 0) + q
				anyFound = true
				return
			end
		end
		byItemIDUnattributed[id] = (byItemIDUnattributed[id] or 0) + q
		anyFound = true
	end

	-- Source 1: live AHCancelEngine snapshot (if loaded for this economy)
	local ce = H.safeTbl(ns.AHCancelEngine)
	if ce and type(ce.GetState) == "function" then
		local ok, ceSt = pcall(ce.GetState)
		ceSt = ok and H.safeTbl(ceSt) or nil
		if ceSt and (not ceSt.econKey or ceSt.econKey == econ) then
			local rows = H.safeTbl(ceSt.ownedRows)
			if rows then
				for i = 1, #rows do
					local row = rows[i]
					if row and (row.status == nil or row.status == 0) then
						local aid = H.safeNum(row.auctionID) or H.safeStr(row.auctionID)
						if aid then seenAID[aid] = true end
						addCount(row.itemID, resolveSufName(row), H.safeNum(row.qty) or H.safeNum(row.quantity) or 1)
					end
				end
			end
		end
	end

	-- Source 2: persisted MerchantMasterLedgerDB (ownedAuctions + active <52h lots)
	local ldb = H.safeTbl(_G.MerchantMasterLedgerDB)
	if ldb then
		local invRoot = H.safeTbl(ldb.inventory)
		local ownedRoot = H.safeTbl(ldb.ownedAuctions)
		local lotsRoot = H.safeTbl(ldb.lots)
		local econPrefix = econ .. "-"
		local prefixLen = #econPrefix

		local function charMatchesEcon(cKey)
			if type(cKey) ~= "string" or cKey == "" then return false end
			local invC = invRoot and H.safeTbl(invRoot[cKey]) or nil
			if invC and H.safeStr(invC.econ) then
				return invC.econ == econ
			end
			return string_sub(cKey, 1, prefixLen) == econPrefix
		end

		local chars = {}
		if ownedRoot then
			for cKey in pairs(ownedRoot) do
				if charMatchesEcon(cKey) then chars[cKey] = true end
			end
		end
		if lotsRoot then
			for cKey in pairs(lotsRoot) do
				if charMatchesEcon(cKey) then chars[cKey] = true end
			end
		end

		local nowTs = H.nowTimestamp()
		local lotCutoff = (nowTs > 0) and (nowTs - 52 * 3600) or 0

		for cKey in pairs(chars) do
			local cLots = lotsRoot and H.safeTbl(lotsRoot[cKey]) or nil
			local lotNameByAID = {}
			if cLots then
				for _, itemLots in pairs(cLots) do
					if type(itemLots) == "table" then
						for li = 1, #itemLots do
							local lot = itemLots[li]
							local lotAid = (type(lot) == "table") and (lot.auctionID or lot.aid) or nil
							if lotAid ~= nil and H.safeStr(lot.name) then
								local pAt = H.safeNum(lot.postedAt) or 0
								if pAt == 0 or lotCutoff == 0 or pAt >= lotCutoff then
									lotNameByAID[lotAid] = lot.name
								end
							end
						end
					end
				end
			end

			local oa = ownedRoot and H.safeTbl(ownedRoot[cKey]) or nil
			if oa and type(oa.byAuctionID) == "table" then
				for aid, e in pairs(oa.byAuctionID) do
					if type(e) == "table" and (e.status == nil or e.status == 0) and not seenAID[aid] then
						seenAID[aid] = true
						local lName = lotNameByAID[aid] or H.safeStr(e.name)
						local sufName = nil
						local sid = H.safeNum(e.suffixID, true)
						if sid ~= nil then
							if sid == 0 then
								sufName = ""
							else
								sufName = EFE.GetCanonicalSuffixName(sid)
							end
						end
						if sufName == nil and lName and lName ~= "" then
							local extracted, okSuf = H.extractLedgerSuffix({ extra = { name = lName } })
							if okSuf then sufName = extracted or "" end
						end
						addCount(e.itemID, sufName, H.safeNum(e.qty) or 1)
					end
				end
			elseif oa and type(oa.active) == "table" then
				for id, cnt in pairs(oa.active) do
					local c = H.safeNum(cnt) or 0
					if c > 0 then
						addCount(id, nil, c)
					end
				end
			elseif cLots then
				for itemID, itemLots in pairs(cLots) do
					if type(itemLots) == "table" then
						for li = 1, #itemLots do
							local lot = itemLots[li]
							if type(lot) == "table" then
								local pAt = H.safeNum(lot.postedAt) or 0
								if pAt == 0 or lotCutoff == 0 or pAt >= lotCutoff then
									local aid = lot.auctionID or lot.aid
									if not (aid and seenAID[aid]) then
										if aid then seenAID[aid] = true end
										local lName = H.safeStr(lot.name)
										local sufName = nil
										if lName and lName ~= "" then
											local extracted, okSuf = H.extractLedgerSuffix({ extra = { name = lName } })
											if okSuf then sufName = extracted or "" end
										end
										addCount(itemID, sufName, H.safeNum(lot.qty) or 1)
									end
								end
							end
						end
					end
				end
			end
		end
	end

	if not anyFound then return nil end
	return {
		byPersonalKey = byPersonalKey,
		byItemIDUnattributed = byItemIDUnattributed,
	}
end

function H.buildCompBuckets(candidates, ownCounts)
	local buckets = {}
	for i = 1, #candidates do
		local sub = candidates[i]
		local sd = sub and sub._staticDemand
		if sub and sub.isLive == true and (sub.quality or 0) >= 2
			and sub.compSlot and sub.levelBracket
			and sd and (sd.classMask or 0) > 0 then
			local minValid = math_max(100, (sub.vendorSell or 0) * 1.15)
			if (sub.buyCopper or 0) > minValid then
				local ownQty = 0
				if ownCounts then
					local pk = sub.personalKey or (EFE.MakePersonalKey and EFE.MakePersonalKey(sub.itemID, sub.canonicalSuffixName))
					if pk and ownCounts.byPersonalKey then
						ownQty = ownQty + (ownCounts.byPersonalKey[pk] or 0)
					end
					if ownCounts.byItemIDUnattributed and sub.itemID then
						ownQty = ownQty + (ownCounts.byItemIDUnattributed[sub.itemID] or 0)
					end
				end
				local rawLive = sub.liveCount or 0
				local compLiveCount = (ownQty > 0) and (rawLive - ownQty) or rawLive
				if not (ownQty > 0 and compLiveCount <= 0) then
					local hasDepthCred = ((sub.hasDepth == true) or (sub.hasLadder == true))
						and compLiveCount >= 2 and (sub.liveSecondC or 0) > 0
					local effAsk, units
					if hasDepthCred then
						effAsk = (sub.buyCopper < sub.liveSecondC * 0.50) and sub.liveSecondC or sub.buyCopper
						units = 2
					else
						effAsk = sub.buyCopper
						units = 1
					end
					local bKey = sub.compSlot .. "|" .. sub.levelBracket
					local list = buckets[bKey]
					if not list then
						list = {}
						buckets[bKey] = list
					end
					list[#list + 1] = {
						cand = sub,
						effAsk = effAsk,
						units = units,
					}
				end
			end
		end
	end
	for _, list in pairs(buckets) do
		if #list > 1 then
			table_sort(list, function(a, b)
				if a.effAsk ~= b.effAsk then return a.effAsk < b.effAsk end
				return tostring(a.cand.variantKey or "") < tostring(b.cand.variantKey or "")
			end)
		end
	end
	return buckets
end

function H.isCompSubstitute(cand, sub)
	if sub.variantKey == cand.variantKey then return false end
	if (sub.quality or 0) < 2 then return false end
	if math_abs((sub.effLv or 0) - (cand.effLv or 0)) > 4 then return false end

	local cSD = cand._staticDemand
	local sSD = sub._staticDemand
	if not (cSD and sSD) then return false end

	local overlapMask = H.bitBand(cSD.classMask or 0, sSD.classMask or 0)
	if overlapMask == 0 then return false end

	-- Weapon Dagger split & CLASS_WEAPON_SUBS proficiency overlap
	if cand.classID == 2 or sub.classID == 2 then
		if cand.classID ~= 2 or sub.classID ~= 2 then return false end
		if (cand.subClassID == 15) ~= (sub.subClassID == 15) then return false end
		local ae = H.safeTbl(ns.ArmoryEngine)
		local aeConst = ae and H.safeTbl(ae.CONST) or nil
		local wSubsMap = (aeConst and H.safeTbl(aeConst.CLASS_WEAPON_SUBS)) or C.CLASS_WEAPON_SUBS
		local profOk = false
		for ci = 1, #C.CLASS_ORDER do
			if H.bitBand(overlapMask, C.CLASS_BITS[ci]) ~= 0 then
				local ws = wSubsMap[C.CLASS_ORDER[ci]]
				if ws and ws[cand.subClassID] and ws[sub.subClassID] then
					profOk = true
					break
				end
			end
		end
		if not profOk then return false end
	end

	-- Physical/tank plate & mail armor category guard
	if (cand.category == "plate" or cand.category == "mail") and cSD.isPhysicalOrTank then
		local cRank = C.ARMOR_RANK[cand.category] or 0
		local sRank = C.ARMOR_RANK[sub.category] or 0
		if sRank < cRank then return false end
	end

	-- Rare/Epic special-stat guard vs green (quality == 2) substitutes
	if (cand.quality or 0) >= 3 and (sub.quality or 0) == 2 then
		local rec = cand.itemRec
		local hasSet = (rec and (H.safeNum(rec.setID) or 0) > 0)
		local hasUse = (rec and H.safeStr(rec.useText) ~= nil and rec.useText ~= "")
		if hasSet or hasUse or cSD.hasSpecialStats then
			return false
		end
	end

	-- One-way school power dominance: sub covers ALL matched schools of cand at >= 90%
	local cMatched = cSD.matchedSchoolPowers
	if not cMatched or next(cMatched) == nil then return false end
	local sPowers = sSD.schoolPowers
	if not sPowers then return false end
	for sk, candPwr in pairs(cMatched) do
		if (sPowers[sk] or 0) < 0.90 * candPwr then
			return false
		end
	end

	return true
end

function H.applyCompCeilingToCand(cand, compBuckets)
	if not cand or (cand.priceTier or 4) < 2 then return end
	if not cand.compSlot or not cand.levelBracket then return end
	local bucketA = compBuckets[cand.compSlot .. "|" .. cand.levelBracket]
	local effLv = H.safeNum(cand.effLv, true)
	local bucketB = nil
	if effLv and effLv > 0 then
		local bLo = EFE.GetLevelBracket(math_max(1, effLv - 4))
		local bHi = EFE.GetLevelBracket(effLv + 4)
		local adjBracket = (bLo ~= cand.levelBracket and bLo) or (bHi ~= cand.levelBracket and bHi) or nil
		if adjBracket then
			bucketB = compBuckets[cand.compSlot .. "|" .. adjBracket]
		end
	end
	local nA = bucketA and #bucketA or 0
	local nB = bucketB and #bucketB or 0
	if nA == 0 and nB == 0 then return end

	local cumUnits = 0
	local anchorAsk = nil
	local anchorName = nil
	local capTarget = cand.targetEvalPrice or 0
	local canEarlyBreak = ((cand.priceTier or 4) < 4) and capTarget > 0

	local function stepEntry(entry)
		if canEarlyBreak and math_floor(entry.effAsk * C.COMP_CEILING_MULT) >= capTarget then
			return true
		end
		if H.isCompSubstitute(cand, entry.cand) then
			cumUnits = cumUnits + entry.units
			if cumUnits >= 2 then
				anchorAsk = entry.effAsk
				anchorName = entry.cand.name
				return true
			end
		end
		return false
	end

	if nB == 0 then
		for i = 1, nA do
			if stepEntry(bucketA[i]) then break end
		end
	elseif nA == 0 then
		for i = 1, nB do
			if stepEntry(bucketB[i]) then break end
		end
	else
		local ia, ib = 1, 1
		while ia <= nA or ib <= nB do
			local pickA
			if ia <= nA and ib <= nB then
				local ea, eb = bucketA[ia], bucketB[ib]
				if ea.effAsk ~= eb.effAsk then
					pickA = (ea.effAsk < eb.effAsk)
				else
					pickA = (tostring(ea.cand.variantKey or "") < tostring(eb.cand.variantKey or ""))
				end
			else
				pickA = (ia <= nA)
			end
			local entry
			if pickA then
				entry = bucketA[ia]
				ia = ia + 1
			else
				entry = bucketB[ib]
				ib = ib + 1
			end
			if stepEntry(entry) then break end
		end
	end
	if not anchorAsk or anchorAsk <= 0 then return end

	local ceiling = math_floor(anchorAsk * C.COMP_CEILING_MULT)
	cand.compCeilingCopper = ceiling
	cand.compCeilingSubName = anchorName
	cand.compCeilingAsk = anchorAsk

	if cand.baseTarget and cand.baseTarget > ceiling then
		cand.baseTarget = ceiling
	end

	local pRes = cand._priceRes
	local curTarget = cand.targetEvalPrice or 0
	if ceiling < curTarget then
		cand.isCompCapped = true
		cand.targetEvalPrice = ceiling
		if cand.priceTier == 2 or cand.priceTier == 3 then
			cand.avgSellCopper = ceiling
			if pRes then pRes.avgSellCopper = ceiling end
		else
			cand.avgSellCopper = nil
			if pRes then
				pRes.avgSellCopper = nil
				pRes.testTargetCopper = ceiling
			end
		end
		if pRes then
			local maxRel, depBud = H.computeStopLossBudget(ceiling, cand.buyCopper, cand.depPerRelist, cand.ahCutRate)
			pRes.maxRelists = maxRel
			pRes.depositBudget = depBud
			if type(pRes.tooltipLines) == "table" then
				pRes.tooltipLines[#pRes.tooltipLines + 1] = string_format(
					"Comp Ceiling: 95%% of %s (%s) -> %s",
					anchorName or "Comp",
					H.formatCopperShort(anchorAsk),
					H.formatCopperShort(ceiling)
				)
			end
		end
	end
end

function H.computePass4cCand(cand)
	local targetEvalPrice = cand.targetEvalPrice or 0
	local baseAnchorCopper = cand.baseAnchorCopper or 0
	local suffixPrem = (cand.suffixID == 0) and 1.0
		or ((targetEvalPrice > 0 and baseAnchorCopper > 0) and (targetEvalPrice / baseAnchorCopper) or nil)
	cand.suffixPremium = suffixPrem

	local isCraftedGlut = false
	if cand.hasRecipe then
		local baseCraftCost = cand.baseCraftCost
		local craftCost = cand.craftCost
		local buyCopper = cand.buyCopper or 0
		local baseListed = (cand._baseInfo and cand._baseInfo.baseListed) or 0
		if (cand.craftPoolCount or 1) <= 1 then
			local isSteal = (baseCraftCost and baseCraftCost > 0 and buyCopper < baseCraftCost * 0.95)
			if not isSteal then
				isCraftedGlut = (baseCraftCost and baseCraftCost > 0 and baseCraftCost <= buyCopper * 0.95)
					or (baseListed >= C.CRAFT_GLUT_SUPPLY_MIN)
					or (baseCraftCost and baseCraftCost > 0 and targetEvalPrice > 0 and baseCraftCost < targetEvalPrice * 0.50)
			end
		else
			local isSteal = (baseCraftCost and baseCraftCost > 0 and buyCopper < baseCraftCost * 0.85)
			if not isSteal then
				local supplyFlood = (baseListed >= C.CRAFT_GLUT_SUPPLY_MIN)
				local fullRollCheap = (craftCost and craftCost > 0 and targetEvalPrice > 0 and craftCost < targetEvalPrice * C.CRAFT_GLUT_COST_RATIO)
				local byproductOrSpamProfitable = (baseCraftCost and baseCraftCost > 0 and baseCraftCost <= buyCopper * 0.95)
					and ((suffixPrem == nil or suffixPrem <= 1.35)
						or (baseAnchorCopper > 0 and baseCraftCost <= baseAnchorCopper * 0.55))
				isCraftedGlut = supplyFlood or fullRollCheap or byproductOrSpamProfitable
			end
		end
	end
	cand.isCraftedGlut = (isCraftedGlut == true)
end

function H.computeSweepMetrics(liveLadder, buyCopper, liveCount, baseTarget, targetEvalPrice, depRes, maxBuyCopper, minProfitCopper, minRoiPct)
	local hasLadder = (type(liveLadder) == "table" and type(liveLadder.prices) == "table" and #liveLadder.prices > 0)
	local competitiveCount = math_max(1, math_floor(liveCount or 1))
	if hasLadder and targetEvalPrice and targetEvalPrice > 0 then
		local prices = liveLadder.prices
		local maxScanned = H.safeNum(liveLadder.maxScannedPrice) or prices[#prices] or 0
		if liveLadder.isComplete == true or maxScanned > targetEvalPrice * 1.10 then
			local cnt = 0
			local cutoff = targetEvalPrice * 1.10
			for li = 1, #prices do
				if prices[li] <= cutoff then
					cnt = cnt + 1
				else
					break
				end
			end
			competitiveCount = cnt
		end
	end

	if not hasLadder or depRes.depositUnknown == true then
		return {
			hasLadder = hasLadder,
			sweepExact = false,
			sweepQty = 1,
			totalBuyCopper = buyCopper,
			totalSellCopper = targetEvalPrice,
			sweepNetProfit = depRes.netProfit,
			sweepRoiPct = depRes.roiPct,
			sweepTargetUnit = targetEvalPrice,
			sweepIsDepositTrap = (depRes.isDepositTrap == true),
			maxBuyableRung = nil,
			competitiveCount = competitiveCount,
		}
	end

	local ladder = liveLadder.prices
	local ahCutRate = depRes.ahCutRate or C.DEFAULT_FACTION_CUT
	local depPerRelist = depRes.depPerRelist or 0
	local expFailed = depRes.expFailedRelists or 0
	local effBase = (baseTarget and baseTarget > 0) and baseTarget or targetEvalPrice
	local maxNetAtBase = math_floor(effBase * (1 - ahCutRate))
	local maxM = math_min(#ladder, C.SWEEP_MAX_UNITS)
	local bestQty, bestBuy, bestSell, bestNet, bestTarget, bestDep = 0, 0, 0, -math_huge, targetEvalPrice, 0
	local cumBuy, cumDep = 0, 0

	for m = 1, maxM do
		local pm = ladder[m]
		if pm >= maxNetAtBase then
			break
		end
		cumBuy = cumBuy + pm
		local depBurnM = math_floor(depPerRelist * (expFailed + 0.25 * (m - 1)))
		cumDep = cumDep + depBurnM
		local nextWall = (m < #ladder) and math_floor(ladder[m + 1] * C.WALL_CLAMP_MULT) or nil
		local effTarget = (nextWall and nextWall < effBase) and nextWall or effBase
		local netSellUnit = math_floor(effTarget * (1 - ahCutRate))
		local minReq = (m == 1) and minProfitCopper or math_max(100, math_floor(minProfitCopper * 0.5))
		local margNetM = netSellUnit - pm - depBurnM
		if (maxBuyCopper <= 0 or pm <= maxBuyCopper)
			and margNetM >= minReq
			and (pm <= 0 or (margNetM / pm * 100) >= minRoiPct) then
			local totNet = (netSellUnit * m) - cumBuy - cumDep
			if totNet > bestNet then
				bestQty = m
				bestBuy = cumBuy
				bestSell = effTarget * m
				bestNet = totNet
				bestTarget = effTarget
				bestDep = cumDep
			end
		end
	end

	if bestQty >= 1 then
		local sweepRoi = (bestBuy > 0) and (bestNet / bestBuy * 100) or 0
		local sweepGross = bestNet + bestDep
		local sweepTrap = (sweepGross > 0) and ((bestDep / sweepGross) > C.DEFAULTS.dmrTrapThreshold) or false
		return {
			hasLadder = true,
			sweepExact = true,
			sweepQty = bestQty,
			totalBuyCopper = bestBuy,
			totalSellCopper = bestSell,
			sweepNetProfit = bestNet,
			sweepRoiPct = sweepRoi,
			sweepTargetUnit = bestTarget,
			sweepIsDepositTrap = sweepTrap,
			maxBuyableRung = ladder[bestQty],
			competitiveCount = competitiveCount,
		}
	end

	return {
		hasLadder = true,
		sweepExact = true,
		sweepQty = 0,
		totalBuyCopper = buyCopper,
		totalSellCopper = targetEvalPrice,
		sweepNetProfit = depRes.netProfit,
		sweepRoiPct = depRes.roiPct,
		sweepTargetUnit = targetEvalPrice,
		sweepIsDepositTrap = (depRes.isDepositTrap == true),
		maxBuyableRung = nil,
		competitiveCount = competitiveCount,
	}
end

function H.computeTier4Plan(buyCopper, depPerRelist, ahCutRate, minProfitCopper, bracketCeiling)
	local depForTarget = (depPerRelist and depPerRelist > 0) and depPerRelist or C.MIN_DEPOSIT_COPPER
	local oneMinusCut = math_max(0.01, 1 - ahCutRate)
	local rawTarget = math_max(
		math_floor(buyCopper * 1.45),
		math_floor((buyCopper + 3 * depForTarget + minProfitCopper) / oneMinusCut)
	)
	local testTargetCopper = math_min(rawTarget, bracketCeiling)
	local maxRelists, depositBudget = H.computeStopLossBudget(testTargetCopper, buyCopper, depForTarget, ahCutRate)
	local lines = {
		"Tier 4: Test the Market (thin/unproven variant)",
		string_format("Test Target: %s (raw %s, bracket cap %s)",
			H.formatCopperShort(testTargetCopper), H.formatCopperShort(rawTarget), H.formatCopperShort(bracketCeiling)),
		string_format("Stop-Loss Plan: max %d relists, deposit budget %s",
			maxRelists, H.formatCopperShort(depositBudget)),
	}
	return testTargetCopper, rawTarget, maxRelists, depositBudget, lines
end

function H.createBuildState(ctx)
	local c = H.safeTbl(ctx) or C.EMPTY_TABLE
	local econKey = H.resolveEconKey(c)
	local durationHours = H.normalizeDuration(c.durationHours)
	local minProfitCopper = H.safeNum(c.minProfitCopper, true)
	if minProfitCopper == nil then minProfitCopper = C.DEFAULTS.minProfitCopper end
	minProfitCopper = math_floor(minProfitCopper)
	local maxBuyCopper = H.safeNum(c.maxBuyCopper)
	if maxBuyCopper == nil then maxBuyCopper = C.DEFAULTS.maxBuyCopper end
	maxBuyCopper = math_floor(maxBuyCopper)
	local minRoiPct = H.safeNum(c.minRoiPct, true)
	if minRoiPct == nil then minRoiPct = C.DEFAULTS.minRoiPct end
	local maxStock = H.safeNum(c.maxStock)
	if maxStock == nil then maxStock = C.DEFAULTS.maxStock end
	maxStock = math_floor(maxStock)
	local hideDepositTraps = (c.hideDepositTraps ~= false)
	local hideCraftedGlut = (c.hideCraftedGlut ~= false)

	local adb = H.safeTbl(ns.ArmoryDB)
	local ad = H.safeTbl(ns.ArmoryData)
	local store = H.getStore()

	local pricesEpoch = (adb and type(adb.GetPricesEpoch) == "function" and econKey) and adb.GetPricesEpoch(econKey) or 0
	local priceDataRev = (type(ns.GetPriceDataRevision) == "function") and ns.GetPriceDataRevision() or 0
	local ledgerVer = (store and (H.safeNum(store.ahLedgerVersion) or H.safeNum(store.ahSalesVersion))) or 0
	local isNeutral, ahCutRate = H.resolveNeutralAndCut(econKey)

	local adMod = H.safeTbl(ns.ArmoryData)
	local bcMod = H.getBoECatalog()
	local adLoadedFlag = (adMod and type(adMod.IsLoaded) == "function" and adMod.IsLoaded() == true) and 1 or 0
	local bcLoadedFlag = (bcMod and type(bcMod.IsLoaded) == "function" and bcMod.IsLoaded() == true) and 1 or 0
	local cacheKey = string_format("%s|%s|%s|%s|%d|%d|%d|%d",
		tostring(econKey or ""),
		tostring(pricesEpoch),
		tostring(priceDataRev),
		tostring(ledgerVer),
		durationHours,
		isNeutral and 1 or 0,
		adLoadedFlag,
		bcLoadedFlag)

	return {
		ctx = c,
		econKey = econKey,
		isNeutral = isNeutral,
		ahCutRate = ahCutRate,
		durationHours = durationHours,
		minProfitCopper = minProfitCopper,
		maxBuyCopper = maxBuyCopper,
		minRoiPct = minRoiPct,
		maxStock = maxStock,
		hideDepositTraps = hideDepositTraps,
		hideCraftedGlut = hideCraftedGlut,
		priceBank = c.priceBank,
		adb = adb,
		ad = ad,
		boeCat = H.getBoECatalog(),
		pricesEpoch = pricesEpoch,
		priceDataRev = priceDataRev,
		ledgerVer = ledgerVer,
		salesVer = ledgerVer,
		cacheKey = cacheKey,
		stage = "loading",
	}
end

function H.initPass0State(st)
	local econKey = st.econKey
	if econKey then
		local cache, isWarm, dirtyDays, store, storeReady, nowTs, fromDay, todayDay, ledgerVer = H.preparePersonalCache(econKey)
		st.p0Cache = cache
		st.p0IsWarm = isWarm
		st.p0DirtyDays = dirtyDays
		st.p0Store = store
		st.p0StoreReady = storeReady
		st.p0NowTs = nowTs
		st.p0FromDay = fromDay
		st.p0TodayDay = todayDay
		st.p0LedgerVer = ledgerVer
		st.p0Idx = 1
	else
		st.p0IsWarm = true
		st.p0DirtyDays = C.EMPTY_TABLE
		st.p0Idx = 1
		st.personalIndex = {}
		st.personalCohorts = {}
	end
end

function H.initPass1State(st)
	local adb = st.adb
	local ad = st.ad
	local boeCat = st.boeCat
	local econKey = st.econKey
	local isNeutral, ahCutRate = H.resolveNeutralAndCut(econKey)
	local scanMeta = C.EMPTY_TABLE
	if adb and econKey then
		if type(adb.GetScanMetaLight) == "function" then
			scanMeta = adb.GetScanMetaLight(econKey)
		elseif type(adb.GetScanMeta) == "function" then
			scanMeta = adb.GetScanMeta(econKey)
		end
	end
	local cursor = (adb and type(adb.GetRawPriceCursor) == "function" and econKey) and adb.GetRawPriceCursor(econKey) or nil
	local se = H.safeTbl(ns.SniperEngine)
	local ae = H.safeTbl(ns.ArmoryEngine)

	st.nowTs = st.p0NowTs or H.nowTimestamp()
	st.isNeutral = isNeutral
	st.ahCutRate = ahCutRate
	st.scanMeta = scanMeta
	st.cursor = cursor
	st.personalIndex = st.personalIndex or {}
	st.personalCohorts = st.personalCohorts or {}
	st.getVendorSellFn = ns.GetLinkVerifiedVendorSell or (se and se.GetLinkVerifiedVendorSell)
	st.depositFn = (type(ns.GetForeverAuctionDeposit) == "function") and ns.GetForeverAuctionDeposit
		or (se and type(se.GetForeverAuctionDeposit) == "function" and se.GetForeverAuctionDeposit or nil)
	if adb and type(adb.HasSessionLadders) == "function" and econKey then
		st.hasAnyLadders = (adb.HasSessionLadders(econKey) == true)
	else
		st.hasAnyLadders = true
	end
	st.isWearableFn = ae and ae.IsWearableNow or nil
	st.schoolPowerFn = ae and ae.ComputeSchoolPowerValues or nil
	st.listOverrides = EFE.GetListOverrides(econKey)
	st.undercutMap = nil

	st.candidates = {}
	st.candByCanonKey = {}
	st.staleVariants = 0
	st.uniqueScanDaysSet = {}
	st.distinctScanDays = 0
	st.maxVariantHistDays = 0
	st.p1Idx = 1
	st.cursorHasData = (cursor ~= nil and type(cursor.prices) == "table" and type(cursor.keys) == "table"
		and ((boeCat ~= nil and type(boeCat.GetItem) == "function")
			or (ad ~= nil and type(ad.GetItem) == "function")))
	st.cursorCount = st.cursorHasData and (cursor.count or #cursor.keys) or 0
	st.completeSeq = (cursor and cursor.completeSeq) or 0

	st.baseDemandCache = {}
	st.noSuffixAskByItem = {}
	st.liveVariantsByItem = {}
	st.itemP25ByItem = nil
	st.asksByBracket = {}
	st.bracketP75ByKey = nil
	st.peerTables = nil
	local craftCacheKey = tostring(econKey or "") .. "|" .. tostring(st.priceDataRev or 0)
	if S.craftCache.key ~= craftCacheKey then
		S.craftCache = { key = craftCacheKey, map = {} }
	end
	st.craftCache = S.craftCache.map
	st.compBuckets = nil
	st.p2aIdx = 1
	st.p2bIdx = 1
	st.p3Idx = 1
	st.p4aIdx = 1
	st.p4bIdx = 1
	st.p4cIdx = 1
	st.p5Idx = 1

	st.rows = {}
	st.rowsByKey = {}
	st.tierCounts = { [1] = 0, [2] = 0, [3] = 0, [4] = 0 }
	st.trapCount = 0
	st.depositUnknownCount = 0
	st.craftedGlutCount = 0
	st.compCappedCount = 0
	st.oversuppliedCount = 0
	st.badListCount = 0
	st.goodListCount = 0
	st.readyFlips = 0
	st.goldPotential = 0
	st.readyGateOpts = {
		maxBuyCopper = st.maxBuyCopper,
		minProfitCopper = st.minProfitCopper,
		minRoiPct = st.minRoiPct,
		hideDepositTraps = st.hideDepositTraps,
		hideCraftedGlut = st.hideCraftedGlut,
		maxStock = st.maxStock,
	}
end

function H.processOneCursorEntry(st, i)
	local cursor = st.cursor
	local adb = st.adb
	local ad = st.ad
	local econKey = st.econKey
	local rawKey = cursor.keys[i]
	local rawVal = cursor.prices[rawKey]
	local copper, seenSeq, dayNum = adb.UnpackEntry(rawVal)
	local itemID, itemLevel, suffixID = adb.ParseKey(rawKey)
	if not (copper and copper > 0 and itemID and itemID > 0) then
		return
	end
	if seenSeq ~= st.completeSeq then
		st.staleVariants = st.staleVariants + 1
		return
	end
	local itemRec = H.resolveStaticItem(itemID, st)
	local preCat = itemRec and H.safeStr(itemRec.cat) or nil
	local cat = (preCat and preCat ~= "" and (itemRec.q or 0) >= 2 and not itemRec.bop) and preCat
		or (itemRec and EFE.GetCategory(itemRec) or nil)
	local suf = suffixID or 0
	if not cat or (suf ~= 0 and C.DEBUG_SUFFIX_IDS[suf]) then
		return
	end
	local canonKey = (type(adb.MakeKey) == "function" and adb.MakeKey(itemID, itemLevel or 0, suf)) or rawKey
	local prev = st.candByCanonKey[canonKey]
	if prev and copper >= prev.buyCopper then
		return
	end

	local canonSuffix = (suf ~= 0) and EFE.GetCanonicalSuffixName(suf) or nil
	local effLv = (itemRec.effLv and itemRec.effLv > 0) and itemRec.effLv or H.getEffectiveReqLevel(itemRec)
	local bracketKey, bracketLabel = EFE.GetLevelBracket(effLv)
	local catMeta = C.CATEGORY_BY_KEY[cat]
	local baseName = H.safeStr(itemRec.name) or ("Item #" .. tostring(itemID))
	local fullName, extKey, extLabel
	if suf == 0 then
		fullName = baseName
		extKey = "no_suffix"
		extLabel = "No Suffix"
	elseif canonSuffix then
		fullName = baseName .. " " .. canonSuffix
		extKey = canonSuffix
		extLabel = canonSuffix
	else
		fullName = baseName .. " (Suffix #" .. tostring(suf) .. ")"
		extKey = "suffix_" .. tostring(suf)
		extLabel = "Suffix #" .. tostring(suf)
	end

	local histRec = (type(adb.GetVariantHistory) == "function") and adb.GetVariantHistory(canonKey, econKey) or nil
	local histDaysArr = (histRec and type(histRec.days) == "table") and histRec.days or C.EMPTY_TABLE
	if #histDaysArr > st.maxVariantHistDays then
		st.maxVariantHistDays = #histDaysArr
	end
	for di = 1, #histDaysArr do
		local dDay = histDaysArr[di] and histDaysArr[di].day
		if dDay and not st.uniqueScanDaysSet[dDay] then
			st.uniqueScanDaysSet[dDay] = true
			st.distinctScanDays = st.distinctScanDays + 1
		end
	end
	if #histDaysArr == 0 and dayNum and not st.uniqueScanDaysSet[dayNum] then
		st.uniqueScanDaysSet[dayNum] = true
		st.distinctScanDays = st.distinctScanDays + 1
	end

	-- Reuse histRec.latest when it matches live dayNum to avoid a second GetVariantLiveStats unpack
	local liveStats = nil
	if histRec and type(histRec.latest) == "table" and histRec.latest.day == dayNum then
		liveStats = histRec.latest
	elseif type(adb.GetVariantLiveStats) == "function" then
		liveStats = adb.GetVariantLiveStats(canonKey, econKey)
	end
	local liveMinC = (copper and copper > 0) and copper or (liveStats and H.safeNum(liveStats.minC)) or 0
	local liveMedC = (liveStats and H.safeNum(liveStats.medC)) or 0
	local liveSecondC = (liveStats and H.safeNum(liveStats.secondC)) or 0
	local liveCount = math_max(1, math_floor((liveStats and H.safeNum(liveStats.count)) or 1))
	local hasDepth = (liveStats and liveStats.hasDepth == true) or false

	-- Session-only live ladder lookup & liveSecondC fallback
	local liveLadder = nil
	if st.hasAnyLadders and type(adb.GetVariantLiveLadder) == "function" then
		local okL, lad = pcall(adb.GetVariantLiveLadder, canonKey, econKey, liveMinC, liveCount)
		if okL and H.safeTbl(lad) and type(lad.prices) == "table" and #lad.prices > 0 then
			liveLadder = lad
		end
	end
	if liveSecondC == 0 and liveLadder and #liveLadder.prices >= 2 then
		local p2 = H.safeNum(liveLadder.prices[2])
		if p2 and p2 > 0 then
			liveSecondC = math_floor(p2)
		end
	end

	local cid = H.safeNum(itemRec.cid, true)
	if cid == nil then cid = H.safeNum(itemRec.classID, true) end
	local sub = H.safeNum(itemRec.sub, true)
	if sub == nil then sub = H.safeNum(itemRec.subClassID, true) end
	local equipLoc = H.safeStr(itemRec.equipLoc) or ""

	-- 3-Tier Vendor Sell waterfall: "live" -> "db2" (itemRec.sellPrice) -> "est" (SELL_PRICE_MEDIANS)
	local link = (ad and type(ad.BuildLink) == "function") and ad.BuildLink(itemID, itemLevel or 0, suf) or ("item:" .. tostring(itemID))
	local vendorSell = nil
	local vendorSellSource = nil
	if type(st.getVendorSellFn) == "function" then
		local okV, vs = pcall(st.getVendorSellFn, itemID, link, false)
		if okV then
			local vsNum = H.safeNum(vs)
			if vsNum ~= nil then
				vendorSell = math_floor(vsNum)
				vendorSellSource = "live"
			end
		end
	end
	if vendorSell == nil then
		local db2Sell = H.safeNum(itemRec.sellPrice)
		if db2Sell ~= nil then
			vendorSell = math_floor(db2Sell)
			vendorSellSource = (itemRec.sellSource == "est") and "est" or "db2"
		end
	end
	if vendorSell == nil and ad and type(ad.SELL_PRICE_MEDIANS) == "table" then
		local bMed = ad.SELL_PRICE_MEDIANS[bracketKey]
		if type(bMed) == "table" then
			local kind = H.getSellPriceKind(cid, sub, equipLoc)
			local est = H.safeNum(bMed[kind])
			if est and est > 0 then
				vendorSell = math_floor(est)
				vendorSellSource = "est"
			end
		end
	end
	local depositUnknown = (vendorSell == nil)
	local needsLiveHydration = (vendorSellSource ~= "live")
	local depPerRelist = nil
	if not depositUnknown then
		depPerRelist = H.computeFastForeverDeposit(vendorSell, 1, st.durationHours, st.isNeutral, st.depositFn)
	end

	local cand = {
		variantKey = canonKey,
		rawKey = rawKey,
		itemID = itemID,
		itemLevel = itemLevel or 0,
		baseIlvl = itemRec.ilvl or 0,
		suffixID = suf,
		canonicalSuffixName = canonSuffix,
		extensionKey = extKey,
		extensionLabel = extLabel,
		baseName = baseName,
		name = fullName,
		quality = itemRec.q or 1,
		icon = itemRec.icon or 0,
		classID = cid,
		subClassID = sub,
		equipLoc = equipLoc,
		compSlot = H.getCompSlot(equipLoc, cid, sub),
		link = link,
		itemRec = itemRec,
		effLv = effLv,
		levelBracket = bracketKey,
		bracketLabel = bracketLabel,
		category = cat,
		catLabel = catMeta and catMeta.short or cat,
		catFullLabel = catMeta and catMeta.label or cat,
		isLive = true,
		buyCopper = math_floor(copper),
		liveMinC = math_floor(liveMinC),
		liveMedC = math_floor(liveMedC),
		liveSecondC = math_floor(liveSecondC),
		liveCount = liveCount,
		activeCount = liveCount,
		hasDepth = hasDepth,
		hasLadder = (liveLadder ~= nil),
		liveLadder = liveLadder,
		dayNum = dayNum,
		seenSeq = seenSeq,
		historyDays = histDaysArr,
		vendorSell = vendorSell,
		vendorSellSource = vendorSellSource,
		depositUnknown = depositUnknown,
		needsLiveHydration = needsLiveHydration,
		depPerRelist = depPerRelist,
		ahCutRate = st.ahCutRate,
		isNeutral = st.isNeutral,
		durationHours = st.durationHours,
	}
	if prev then
		st.candByCanonKey[canonKey] = cand
		st.candidates[prev._idx] = cand
		cand._idx = prev._idx
	else
		local idxPos = #st.candidates + 1
		cand._idx = idxPos
		st.candidates[idxPos] = cand
		st.candByCanonKey[canonKey] = cand
	end
end

function H.finalizePass2a(st)
	local bracketP75ByKey = {}
	for bKey, bList in pairs(st.asksByBracket) do
		local n = #bList
		if n >= 4 then
			table_sort(bList)
			bracketP75ByKey[bKey] = bList[math_ceil(0.75 * n)]
		end
	end
	st.bracketP75ByKey = bracketP75ByKey

	-- Precompute item-wide P25 baseAnchorCopper once per itemID across all valid live siblings (zero leave-one-out)
	local itemP25ByItem = {}
	for iid, siblings in pairs(st.liveVariantsByItem) do
		local allAsks = {}
		for si = 1, #siblings do
			local sib = siblings[si]
			local minValid = math_max(100, (sib.vendorSell or 0) * 1.15)
			if sib.buyCopper > minValid then
				allAsks[#allAsks + 1] = sib.buyCopper
			end
		end
		local n = #allAsks
		if n >= 2 then
			table_sort(allAsks)
			local idx = (n >= 4) and (math_floor(n * 0.25) + 1) or 1
			local anchor = allAsks[idx]
			local bInfo = st.baseDemandCache[iid]
			local snapMV = (bInfo and bInfo.snapMarketValue) or 0
			if snapMV > 0 and snapMV < anchor then
				anchor = snapMV
			end
			itemP25ByItem[iid] = anchor
		end
	end
	st.itemP25ByItem = itemP25ByItem
end

function H.buildPass5Row(st, i)
	local cand = st.candidates[i]
	local pRes = cand._priceRes
	local pRec = cand._personalRec
	local bInfo = cand._baseInfo
	local dRes = H.finalizeDemandBase(cand._staticDemand, bInfo.salesPerDay, cand.liveCount, cand.isCraftedGlut)
	local expRelists, expRelistsSource = H.computeExpectedRelists(dRes.demandBase, bInfo.salesPerDay, pRec)
	local targetEvalPrice = cand.targetEvalPrice or pRes.avgSellCopper or pRes.testTargetCopper or 0
	local baseTarget = cand.baseTarget or targetEvalPrice
	local depRes = EFE.ComputeDepositMetrics(
		cand.vendorSell, cand.buyCopper, targetEvalPrice, st.durationHours, expRelists, st.isNeutral, expRelistsSource, pRec
	)
	local demandScore = dRes.demandBase + depRes.depositBonus

	local sw = H.computeSweepMetrics(
		cand.liveLadder, cand.buyCopper, cand.liveCount, baseTarget, targetEvalPrice, depRes,
		st.maxBuyCopper, st.minProfitCopper, st.minRoiPct
	)

	-- Personal Key, Empirical Score (Item -> Cohort fallback), 4-State Lists & [UC]
	local pKey = nil
	if cand.suffixID == 0 or cand.canonicalSuffixName ~= nil then
		pKey = EFE.MakePersonalKey(cand.itemID, cand.canonicalSuffixName)
	end
	local empScore = pRec and pRec.empScore or nil
	local empScoreSource = pRec and pRec.empScoreSource or nil
	local empEffSettled = pRec and pRec.effSettled or 0
	local empCohortSettled = nil
	if empScore == nil and st.personalCohorts then
		local cKey = (cand.canonicalSuffixName or "") .. "|" .. cand.levelBracket .. "|" .. cand.category
		local cRec = st.personalCohorts[cKey]
		if cRec and cRec.empScore ~= nil then
			empScore = cRec.empScore
			empScoreSource = "cohort"
			empCohortSettled = cRec.effSettled
		end
	end
	local override = (pKey and st.listOverrides) and st.listOverrides[pKey] or nil
	local listStatus, listReason, listOverride = H.resolveListStatus(pRec, override, empScoreSource)
	local ucRec = (pKey and st.undercutMap) and st.undercutMap[pKey] or nil

	local row = {
		variantKey = cand.variantKey,
		personalKey = pKey,
		itemID = cand.itemID,
		itemLevel = cand.itemLevel,
		baseIlvl = cand.baseIlvl,
		suffixID = cand.suffixID,
		canonicalSuffixName = cand.canonicalSuffixName,
		extensionKey = cand.extensionKey,
		extensionLabel = cand.extensionLabel,
		baseName = cand.baseName,
		name = cand.name,
		_nameLower = string_lower(cand.name or ""),
		quality = cand.quality,
		icon = cand.icon,
		classID = cand.classID,
		subClassID = cand.subClassID,
		equipLoc = cand.equipLoc,
		compSlot = cand.compSlot,
		link = cand.link,
		effLv = cand.effLv,
		levelBracket = cand.levelBracket,
		bracketLabel = cand.bracketLabel,
		category = cand.category,
		catLabel = cand.catLabel,
		catFullLabel = cand.catFullLabel,
		isLive = true,
		buyCopper = cand.buyCopper,
		liveMinC = cand.liveMinC,
		liveMedC = cand.liveMedC,
		liveSecondC = cand.liveSecondC,
		liveCount = cand.liveCount,
		activeCount = cand.liveCount,
		hasDepth = cand.hasDepth,
		hasLadder = sw.hasLadder,
		liveLadder = cand.liveLadder,
		competitiveCount = sw.competitiveCount,
		sweepExact = sw.sweepExact,
		sweepQty = sw.sweepQty,
		totalBuyCopper = sw.totalBuyCopper,
		totalSellCopper = sw.totalSellCopper,
		sweepNetProfit = sw.sweepNetProfit,
		sweepRoiPct = sw.sweepRoiPct,
		sweepTargetUnit = sw.sweepTargetUnit,
		sweepIsDepositTrap = sw.sweepIsDepositTrap,
		maxBuyableRung = sw.maxBuyableRung,
		histDays = pRes.histDays or 0,
		histMed = pRes.histMed,
		maxDailyCount = pRes.maxDailyCount or 0,
		dayNum = cand.dayNum,
		seenSeq = cand.seenSeq,
		priceTier = pRes.priceTier,
		priceTierLabel = pRes.priceTierLabel,
		priceTierBadge = pRes.priceTierBadge,
		rawAvgSellCopper = cand.rawAvgSellCopper,
		avgSellCopper = pRes.avgSellCopper,
		rawAsk = pRes.rawAsk,
		testTargetCopper = pRes.testTargetCopper,
		rawTarget = pRes.rawTarget,
		bracketCeiling = pRes.bracketCeiling,
		targetEvalPrice = targetEvalPrice,
		baseTarget = baseTarget,
		isCompCapped = (cand.isCompCapped == true),
		compCeilingCopper = cand.compCeilingCopper,
		compCeilingSubName = cand.compCeilingSubName,
		compCeilingAsk = cand.compCeilingAsk,
		baseAnchorCopper = cand.baseAnchorCopper,
		suffixPremium = cand.suffixPremium,
		singleSellerAsk = pRes.singleSellerAsk == true,
		wallClamped = pRes.wallClamped == true,
		wallCap = pRes.wallCap,
		peerCohort = pRes.peerCohort,
		peerCount = pRes.peerCount,
		peerMult = pRes.peerMult,
		peerHaircut = pRes.peerHaircut,
		peerColdStart = pRes.peerColdStart == true,
		peerLabel = pRes.peerLabel,
		personalSoldCount = pRec and pRec.soldCount or 0,
		personalSoldCount60 = pRec and pRec.soldCount60 or 0,
		personalMedianGross = pRec and pRec.medianGross or nil,
		personalExpireCount = pRec and pRec.expireCount or 0,
		personalCancelCount = pRec and pRec.cancelCount or 0,
		personalNonRepriceCancelCount = pRec and pRec.nonRepriceCancelCount or 0,
		personalRepriceCancelCount = pRec and pRec.repriceCancelCount or 0,
		personalCostedSales = pRec and pRec.costedSales or 0,
		personalRealizedNetProfit = pRec and pRec.realizedNetProfit or 0,
		personalMedianTtsHours = pRec and pRec.medianTtsHours or nil,
		_personalRec = pRec,
		empScore = empScore,
		empScoreSource = empScoreSource,
		empEffSettled = empEffSettled,
		empCohortSettled = empCohortSettled,
		listStatus = listStatus,
		listReason = listReason,
		listOverride = listOverride,
		isUndercut = (ucRec ~= nil),
		undercutInfo = ucRec,
		priceTooltipLines = pRes.tooltipLines,
		hasRecipe = cand.hasRecipe == true,
		craftCost = cand.craftCost,
		baseCraftCost = cand.baseCraftCost,
		craftPoolCount = cand.craftPoolCount or 1,
		isCraftedGlut = cand.isCraftedGlut == true,
		baseSalesPerDay = bInfo.salesPerDay,
		baseListed = bInfo.baseListed,
		baseMarketValue = bInfo.baseMarketValue,
		demandBase = dRes.demandBase,
		breadthPts = dRes.breadthPts,
		statPts = dRes.statPts,
		liqPts = dRes.liqPts,
		depositBonus = depRes.depositBonus,
		demandScore = demandScore,
		matchedClasses = dRes.matchedClasses,
		matchedRoles = dRes.matchedRoles,
		usableClasses = dRes.classes,
		usableRoles = dRes.roles,
		peakRatio = dRes.peakRatio,
		vendorSell = depRes.vendorSell,
		vendorSellSource = cand.vendorSellSource,
		depositUnknown = depRes.depositUnknown,
		needsLiveHydration = cand.needsLiveHydration == true,
		durationHours = st.durationHours,
		isNeutral = st.isNeutral,
		ahCutRate = depRes.ahCutRate,
		depPerRelist = depRes.depPerRelist,
		expRelists = expRelists,
		expFailedRelists = depRes.expFailedRelists,
		expRelistsSource = expRelistsSource,
		expDepositBurn = depRes.expDepositBurn,
		grossMargin = depRes.grossMargin,
		netProfit = depRes.netProfit,
		roiPct = depRes.roiPct,
		dmr = depRes.dmr,
		isDepositTrap = depRes.isDepositTrap,
		suggest2hHint = depRes.suggest2hHint == true,
		hint2hText = depRes.hint2hText,
		dmr2h = depRes.dmr2h,
		netProfit2h = depRes.netProfit2h,
		expDepositBurn2h = depRes.expDepositBurn2h,
		dep2h = depRes.dep2h,
		maxRelists = pRes.maxRelists,
		depositBudget = pRes.depositBudget,
	}
	row.isOversupplied = H.isRowOversupplied(row, st.maxStock)
	row.isReadyFlip = H.rowPassesReadyGate(row, st.readyGateOpts)

	st.rows[i] = row
	st.rowsByKey[row.variantKey] = row

	st.tierCounts[row.priceTier] = (st.tierCounts[row.priceTier] or 0) + 1
	if row.isDepositTrap or row.depositUnknown then
		st.trapCount = st.trapCount + 1
	end
	if row.depositUnknown then
		st.depositUnknownCount = st.depositUnknownCount + 1
	end
	if row.isCraftedGlut then
		st.craftedGlutCount = st.craftedGlutCount + 1
	end
	if row.isCompCapped then
		st.compCappedCount = st.compCappedCount + 1
	end
	if row.isOversupplied then
		st.oversuppliedCount = st.oversuppliedCount + 1
	end
	if row.listStatus == "bad" then
		st.badListCount = st.badListCount + 1
	elseif row.listStatus == "good" then
		st.goodListCount = st.goodListCount + 1
	end
	if row.isReadyFlip then
		st.readyFlips = st.readyFlips + 1
		st.goldPotential = st.goldPotential + H.rowGoldPotential(row)
	end
end

function H.finalizeDatasetResult(st)
	local lastScanAt = H.safeNum(st.scanMeta.lastScanAt) or 0
	local scanAgeSec = (lastScanAt > 0 and st.nowTs >= lastScanAt) and (st.nowTs - lastScanAt) or nil

	local rowsByIdSuffix = {}
	for i = 1, #st.rows do
		local r = st.rows[i]
		if r and r.itemID then
			local idSufKey = tostring(r.itemID) .. ":" .. tostring(r.suffixID or 0)
			local prev = rowsByIdSuffix[idSufKey]
			if not prev or (r.buyCopper or math_huge) < (prev.buyCopper or math_huge) then
				rowsByIdSuffix[idSufKey] = r
			end
		end
	end

	local dataset = {
		econKey = st.econKey,
		isNeutral = st.isNeutral,
		ahCutRate = st.ahCutRate,
		durationHours = st.durationHours,
		minProfitCopper = st.minProfitCopper,
		maxBuyCopper = st.maxBuyCopper,
		minRoiPct = st.minRoiPct,
		maxStock = st.maxStock,
		hideDepositTraps = st.hideDepositTraps,
		hideCraftedGlut = st.hideCraftedGlut,
		pricesEpoch = st.pricesEpoch,
		priceDataRev = st.priceDataRev,
		ledgerVersion = st.ledgerVer,
		salesVersion = st.ledgerVer,
		testRev = S.testRev,
		listRev = S.listRev,
		builtAt = st.nowTs,
		lastScanAt = lastScanAt,
		scanAgeSec = scanAgeSec,
		isPartialScan = (st.scanMeta.isPartial == true),
		completeSeq = st.completeSeq,
		scanDays = st.distinctScanDays,
		maxVariantHistDays = st.maxVariantHistDays,
		isColdStart = (st.distinctScanDays < 3),
		activeVariants = #st.rows,
		staleVariants = st.staleVariants,
		tierCounts = st.tierCounts,
		trapCount = st.trapCount,
		depositUnknownCount = st.depositUnknownCount,
		craftedGlutCount = st.craftedGlutCount,
		compCappedCount = st.compCappedCount,
		oversuppliedCount = st.oversuppliedCount,
		badListCount = st.badListCount,
		goodListCount = st.goodListCount,
		readyFlips = st.readyFlips,
		goldPotential = st.goldPotential,
		bracketP75ByKey = st.bracketP75ByKey,
		peerTables = st.peerTables,
		rows = st.rows,
		rowsByKey = st.rowsByKey,
		rowsByIdSuffix = rowsByIdSuffix,
	}

	S.datasetCache = {
		cacheKey = st.cacheKey,
		dataset = dataset,
	}
	return dataset
end

function H.runDatasetSlice(st, allowYield, onProgress)
	local profilerFn = H.readable(_G.debugprofilestop) and type(_G.debugprofilestop) == "function" and _G.debugprofilestop or nil
	local startMs = (allowYield and profilerFn) and profilerFn() or 0
	local processed = 0
	local lastCheckProcessed = 0

	local function budgetReached(weight)
		if not allowYield then
			return false
		end
		local w = weight or 1
		processed = processed + w
		if profilerFn then
			if w > 4 or (processed - lastCheckProcessed) >= 16 then
				lastCheckProcessed = processed
				return (profilerFn() - startMs) >= C.ASYNC_BUDGET_MS
			end
			return false
		end
		return processed >= C.ASYNC_HEADLESS_CHUNK
	end

	local function emitProgress(pct, stageName)
		if allowYield and type(onProgress) == "function" then
			pcall(onProgress, pct, stageName)
		end
	end

	if st.stage == "loading" then
		local loaderMod = st.boeCat or st.ad
		if loaderMod then
			local loaded = (type(loaderMod.IsLoaded) == "function" and loaderMod.IsLoaded() == true)
			if not loaded then
				if allowYield and type(loaderMod.EnsureLoadedStep) == "function" then
					local okS, done, pct = pcall(loaderMod.EnsureLoadedStep, C.ASYNC_BUDGET_MS)
					if okS and not done then
						emitProgress(0.02 + 0.12 * (H.safeNum(pct) or 0), "loading")
						return false, nil
					elseif not okS and type(loaderMod.EnsureLoaded) == "function" then
						pcall(loaderMod.EnsureLoaded)
					end
				elseif type(loaderMod.EnsureLoaded) == "function" then
					pcall(loaderMod.EnsureLoaded)
				end
			end
		end
		H.initPass0State(st)
		st.stage = "pass0_ledger"
		if allowYield and profilerFn and (profilerFn() - startMs) >= C.ASYNC_BUDGET_MS then
			emitProgress(0.14, "loading")
			return false, nil
		end
	end

	if st.stage == "pass0_ledger" then
		if not st.p0IsWarm and st.econKey then
			local dirtyDays = st.p0DirtyDays
			local nDirty = #dirtyDays
			if st.p0StoreReady and type(st.p0Store.IterDays) == "function" then
				while st.p0Idx <= nDirty do
					H.unpackOnePersonalDay(st.p0Cache, st.econKey, st.p0Store, dirtyDays[st.p0Idx])
					st.p0Idx = st.p0Idx + 1
					if st.p0Idx <= nDirty and budgetReached(6) then
						emitProgress(0.14 + 0.06 * (st.p0Idx / math_max(1, nDirty)), "pass0_ledger")
						return false, nil
					end
				end
			end
			local idxOut, cohOut = H.finalizePersonalHistoryIndex(
				st.econKey, st.p0Cache, st.p0Store, st.p0StoreReady,
				st.p0NowTs, st.p0FromDay, st.p0TodayDay, st.p0LedgerVer
			)
			st.personalIndex = idxOut
			st.personalCohorts = cohOut
		elseif st.p0Cache then
			st.personalIndex = st.p0Cache.index or {}
			st.personalCohorts = st.p0Cache.cohorts or {}
		end
		H.initPass1State(st)
		st.stage = "pass1"
		if allowYield and profilerFn and (profilerFn() - startMs) >= C.ASYNC_BUDGET_MS then
			emitProgress(0.20, "pass0_ledger")
			return false, nil
		end
	end

	local candidates = st.candidates
	local econKey = st.econKey

	if st.stage == "pass1" then
		local cursorCount = st.cursorCount
		while st.p1Idx <= cursorCount do
			H.processOneCursorEntry(st, st.p1Idx)
			st.p1Idx = st.p1Idx + 1
			if budgetReached(1) then
				emitProgress(0.20 + 0.22 * (st.p1Idx / math_max(1, cursorCount)), "pass1")
				return false, nil
			end
		end
		st.stage = "pass2a"
	end

	local nCand = #candidates

	if st.stage == "pass2a" then
		while st.p2aIdx <= nCand do
			local cand = candidates[st.p2aIdx]
			local iid = cand.itemID
			cand._baseInfo = H.readBaseItemDemand(iid, econKey, st.baseDemandCache)
			if cand.suffixID == 0 then
				local prev = st.noSuffixAskByItem[iid]
				if not prev or cand.buyCopper < prev then
					st.noSuffixAskByItem[iid] = cand.buyCopper
				end
			end
			local list = st.liveVariantsByItem[iid]
			if not list then
				list = {}
				st.liveVariantsByItem[iid] = list
			end
			list[#list + 1] = cand

			local bList = st.asksByBracket[cand.levelBracket]
			if not bList then
				bList = {}
				st.asksByBracket[cand.levelBracket] = bList
			end
			bList[#bList + 1] = cand.buyCopper

			st.p2aIdx = st.p2aIdx + 1
			if budgetReached(1) then
				emitProgress(0.42 + 0.08 * (st.p2aIdx / math_max(1, nCand)), "pass2a")
				return false, nil
			end
		end
		H.finalizePass2a(st)
		st.stage = "pass2b"
	end

	if st.stage == "pass2b" then
		while st.p2bIdx <= nCand do
			local cand = candidates[st.p2bIdx]
			local iid = cand.itemID
			cand._staticDemand = H.computeStaticDemand(
				cand.itemRec, iid, cand.itemLevel, cand.suffixID, nil, st.isWearableFn, st.schoolPowerFn
			)

			local anchor = st.noSuffixAskByItem[iid]
			if not anchor or anchor <= 0 then
				anchor = st.itemP25ByItem and st.itemP25ByItem[iid] or nil
			end
			if not anchor or anchor <= 0 then
				local bInfo = cand._baseInfo
				local snapMV = (bInfo and bInfo.snapMarketValue) or 0
				anchor = (snapMV > 0) and snapMV or (bInfo and bInfo.baseMarketValue) or 0
			end
			cand.baseAnchorCopper = anchor

			local pRec = EFE.GetPersonalRecord(st.personalIndex, iid, cand.suffixID)
			cand._personalRec = pRec
			local t12 = EFE.ResolveAverageSellPrice(cand, nil, pRec, st.bracketP75ByKey, st.minProfitCopper, {
				skipTooltip = true,
				tiers12Only = true,
			})
			if t12.priceTier <= 2 then
				cand._priceRes = t12
				cand.priceTier = t12.priceTier
				cand.rawAvgSellCopper = t12.avgSellCopper
				cand.avgSellCopper = t12.avgSellCopper
				cand.targetEvalPrice = t12.avgSellCopper or 0
				cand.baseTarget = t12.baseTarget or cand.targetEvalPrice
			elseif t12.dailySummary then
				cand._dailySummary = t12.dailySummary
			end

			st.p2bIdx = st.p2bIdx + 1
			if budgetReached(1) then
				emitProgress(0.50 + 0.09 * (st.p2bIdx / math_max(1, nCand)), "pass2b")
				return false, nil
			end
		end
		st.stage = "pass2c"
	end

	if st.stage == "pass2c" then
		st.peerTables = EFE.ComputeSuffixPeerMultipliers(candidates)
		st.stage = "pass3"
		if budgetReached(20) then
			emitProgress(0.60, "pass2c")
			return false, nil
		end
	end

	if st.stage == "pass3" then
		while st.p3Idx <= nCand do
			local cand = candidates[st.p3Idx]
			if not cand._priceRes then
				local res = EFE.ResolveAverageSellPrice(cand, st.peerTables, cand._personalRec, st.bracketP75ByKey, st.minProfitCopper, {
					skipTooltip = true,
					dailySummary = cand._dailySummary,
				})
				cand._priceRes = res
				cand.priceTier = res.priceTier
				cand.rawAvgSellCopper = res.avgSellCopper
				cand.avgSellCopper = res.avgSellCopper
				cand.targetEvalPrice = res.avgSellCopper or res.testTargetCopper or 0
				cand.baseTarget = res.baseTarget or cand.targetEvalPrice
			end
			cand._dailySummary = nil
			st.p3Idx = st.p3Idx + 1
			if budgetReached(1) then
				emitProgress(0.60 + 0.07 * (st.p3Idx / math_max(1, nCand)), "pass3")
				return false, nil
			end
		end
		st.stage = "pass4a"
	end

	if st.stage == "pass4a" then
		-- BeginEval/EndEval strictly scoped inside this slice so evalDepth == 0 across yields & cancellations
		local evalStarted = false
		if type(ns.BeginEval) == "function" then
			local okB = pcall(ns.BeginEval, st.priceBank)
			evalStarted = (okB == true)
		end
		local hitBudget = false
		local okPass4a = pcall(function()
			while st.p4aIdx <= nCand do
				local cand = candidates[st.p4aIdx]
				local cInfo = H.evaluateCraftedItem(cand.itemID, econKey, st.craftCache, st.ad, st.boeCat)
				cand.hasRecipe = cInfo.hasRecipe
				cand.craftCost = cInfo.craftCost
				cand.baseCraftCost = cInfo.baseCraftCost
				cand.craftPoolCount = cInfo.craftPoolCount
				st.p4aIdx = st.p4aIdx + 1
				if st.p4aIdx <= nCand and budgetReached(2) then
					hitBudget = true
					break
				end
			end
		end)
		if evalStarted and type(ns.EndEval) == "function" then
			pcall(ns.EndEval)
		end
		if not okPass4a then
			for i = 1, nCand do
				local cand = candidates[i]
				if cand.hasRecipe == nil then
					cand.hasRecipe = false
					cand.craftPoolCount = 1
				end
			end
			st.p4aIdx = nCand + 1
		elseif hitBudget and st.p4aIdx <= nCand then
			emitProgress(0.67 + 0.07 * (st.p4aIdx / math_max(1, nCand)), "pass4a")
			return false, nil
		end
		st.stage = "pass4b"
	end

	if st.stage == "pass4b" then
		if not st.compBuckets then
			st.compBuckets = H.buildCompBuckets(candidates, H.buildOwnedActiveCounts(econKey))
		end
		while st.p4bIdx <= nCand do
			H.applyCompCeilingToCand(candidates[st.p4bIdx], st.compBuckets)
			st.p4bIdx = st.p4bIdx + 1
			if st.p4bIdx <= nCand and budgetReached(2) then
				emitProgress(0.74 + 0.06 * (st.p4bIdx / math_max(1, nCand)), "pass4b")
				return false, nil
			end
		end
		st.stage = "pass4c"
	end

	if st.stage == "pass4c" then
		while st.p4cIdx <= nCand do
			H.computePass4cCand(candidates[st.p4cIdx])
			st.p4cIdx = st.p4cIdx + 1
			if st.p4cIdx <= nCand and budgetReached(1) then
				emitProgress(0.80 + 0.04 * (st.p4cIdx / math_max(1, nCand)), "pass4c")
				return false, nil
			end
		end
		st.stage = "pass5"
	end

	if st.stage == "pass5" then
		if st.undercutMap == nil then
			st.undercutMap = H.getVariantUndercutMap(econKey)
		end
		while st.p5Idx <= nCand do
			local i = st.p5Idx
			H.buildPass5Row(st, i)
			st.p5Idx = i + 1
			if st.p5Idx <= nCand and budgetReached(2) then
				emitProgress(0.84 + 0.14 * (st.p5Idx / math_max(1, nCand)), "pass5")
				return false, nil
			end
		end
		st.stage = "done"
	end

	return true, H.finalizeDatasetResult(st)
end

function EFE.CancelAsyncBuild()
	S.asyncToken = S.asyncToken + 1
	return S.asyncToken
end

function EFE.ApplyViewFilters(dataset, opts)
	local ds = H.safeTbl(dataset)
	if not ds or type(ds.rows) ~= "table" then return ds end
	local o = H.safeTbl(opts) or C.EMPTY_TABLE

	local maxBuy = H.safeNum(o.maxBuyCopper)
	if maxBuy == nil then maxBuy = H.safeNum(ds.maxBuyCopper) end
	if maxBuy == nil then maxBuy = C.DEFAULTS.maxBuyCopper end
	maxBuy = math_floor(maxBuy)

	local minProf = H.safeNum(o.minProfitCopper, true)
	if minProf == nil then minProf = H.safeNum(ds.minProfitCopper, true) end
	if minProf == nil then minProf = C.DEFAULTS.minProfitCopper end
	minProf = math_floor(minProf)

	local minRoi = H.safeNum(o.minRoiPct, true)
	if minRoi == nil then minRoi = H.safeNum(ds.minRoiPct, true) end
	if minRoi == nil then minRoi = C.DEFAULTS.minRoiPct end

	local maxStock = H.safeNum(o.maxStock)
	if maxStock == nil then maxStock = H.safeNum(ds.maxStock) end
	if maxStock == nil then maxStock = C.DEFAULTS.maxStock end
	maxStock = math_floor(maxStock)

	local hideTraps
	if o.hideDepositTraps ~= nil then
		hideTraps = (o.hideDepositTraps == true)
	else
		hideTraps = (ds.hideDepositTraps ~= false)
	end
	local hideGlut
	if o.hideCraftedGlut ~= nil then
		hideGlut = (o.hideCraftedGlut == true)
	else
		hideGlut = (ds.hideCraftedGlut ~= false)
	end

	if ds.maxBuyCopper == maxBuy
		and ds.minProfitCopper == minProf
		and ds.minRoiPct == minRoi
		and ds.maxStock == maxStock
		and ds.hideDepositTraps == hideTraps
		and ds.hideCraftedGlut == hideGlut
		and o._force ~= true then
		return ds
	end

	local minProfitChanged = (ds.minProfitCopper ~= minProf) or (o._force == true)
	local sweepChanged = minProfitChanged or (ds.maxBuyCopper ~= maxBuy) or (ds.minRoiPct ~= minRoi)
	local gateOpts = {
		maxBuyCopper = maxBuy,
		minProfitCopper = minProf,
		minRoiPct = minRoi,
		hideDepositTraps = hideTraps,
		hideCraftedGlut = hideGlut,
		maxStock = maxStock,
	}

	local rows = ds.rows
	local p75Map = ds.bracketP75ByKey
	for i = 1, #rows do
		local row = rows[i]
		if row then
			if minProfitChanged and row.priceTier == 4 then
				local buyCopper = row.buyCopper or 0
				local depPerRelist = row.depPerRelist
				local ahCutRate = row.ahCutRate or ds.ahCutRate or C.DEFAULT_FACTION_CUT
				local p75 = p75Map and H.safeNum(p75Map[row.levelBracket or "1_19"]) or nil
				local buy25 = math_floor(buyCopper * 2.5)
				local bracketCeiling = math_max(buy25, p75 and math_floor(p75) or buy25)
				local depForTarget = (depPerRelist and depPerRelist > 0) and depPerRelist or C.MIN_DEPOSIT_COPPER
				local oneMinusCut = math_max(0.01, 1 - ahCutRate)
				local rawTarget = math_max(
					math_floor(buyCopper * 1.45),
					math_floor((buyCopper + 3 * depForTarget + minProf) / oneMinusCut)
				)
				local testTargetCopper = math_min(rawTarget, bracketCeiling)
				local maxRelists, depositBudget = H.computeStopLossBudget(testTargetCopper, buyCopper, depForTarget, ahCutRate)
				local ceiling = H.safeNum(row.compCeilingCopper)
				if ceiling and ceiling > 0 and ceiling < testTargetCopper then
					testTargetCopper = math_floor(ceiling)
					maxRelists, depositBudget = H.computeStopLossBudget(testTargetCopper, buyCopper, depForTarget, ahCutRate)
					row.isCompCapped = true
				else
					row.isCompCapped = false
				end
				row.rawTarget = rawTarget
				row.bracketCeiling = bracketCeiling
				row.testTargetCopper = testTargetCopper
				row.targetEvalPrice = testTargetCopper
				row.baseTarget = testTargetCopper
				row.maxRelists = maxRelists
				row.depositBudget = depositBudget
				row.priceTooltipLines = nil
				if not row.depositUnknown and row.vendorSell ~= nil then
					local depRes = EFE.ComputeDepositMetrics(
						row.vendorSell, buyCopper, testTargetCopper, row.durationHours,
						row.expRelists, row.isNeutral, row.expRelistsSource, row._personalRec
					)
					row.expFailedRelists = depRes.expFailedRelists
					row.expDepositBurn = depRes.expDepositBurn
					row.grossMargin = depRes.grossMargin
					row.netProfit = depRes.netProfit
					row.roiPct = depRes.roiPct
					row.dmr = depRes.dmr
					row.isDepositTrap = depRes.isDepositTrap
					row.suggest2hHint = depRes.suggest2hHint == true
					row.hint2hText = depRes.hint2hText
					row.dmr2h = depRes.dmr2h
					row.netProfit2h = depRes.netProfit2h
					row.expDepositBurn2h = depRes.expDepositBurn2h
					row.dep2h = depRes.dep2h
					row.depositBonus = depRes.depositBonus
					row.demandScore = (row.demandBase or 0) + (depRes.depositBonus or 0)
				end
			end
			if sweepChanged and row.hasLadder == true then
				local depView = {
					depositUnknown = (row.depositUnknown == true),
					netProfit = row.netProfit,
					roiPct = row.roiPct,
					isDepositTrap = (row.isDepositTrap == true),
					ahCutRate = row.ahCutRate or ds.ahCutRate or C.DEFAULT_FACTION_CUT,
					depPerRelist = row.depPerRelist or 0,
					expFailedRelists = row.expFailedRelists or 0,
				}
				local sw = H.computeSweepMetrics(
					row.liveLadder, row.buyCopper, row.liveCount or 1,
					row.baseTarget or row.targetEvalPrice or 0, row.targetEvalPrice or 0,
					depView, maxBuy, minProf, minRoi
				)
				row.hasLadder = sw.hasLadder
				row.sweepExact = sw.sweepExact
				row.sweepQty = sw.sweepQty
				row.totalBuyCopper = sw.totalBuyCopper
				row.totalSellCopper = sw.totalSellCopper
				row.sweepNetProfit = sw.sweepNetProfit
				row.sweepRoiPct = sw.sweepRoiPct
				row.sweepTargetUnit = sw.sweepTargetUnit
				row.sweepIsDepositTrap = sw.sweepIsDepositTrap
				row.maxBuyableRung = sw.maxBuyableRung
				row.competitiveCount = sw.competitiveCount
			end
		end
	end

	ds.maxBuyCopper = maxBuy
	ds.minProfitCopper = minProf
	ds.minRoiPct = minRoi
	ds.maxStock = maxStock
	ds.hideDepositTraps = hideTraps
	ds.hideCraftedGlut = hideGlut
	H.recomputeDatasetListAndReadyKPIs(ds, gateOpts)
	return ds
end

function EFE.BuildDatasetAsync(ctx, onDone, onProgress)
	S.asyncToken = S.asyncToken + 1
	local myToken = S.asyncToken
	local st = H.createBuildState(ctx)

	if st.ctx.forceRebuild ~= true and S.datasetCache and S.datasetCache.cacheKey == st.cacheKey then
		local cachedDs = EFE.ApplyViewFilters(S.datasetCache.dataset, st.ctx)
		if type(onProgress) == "function" then
			pcall(onProgress, 1, "done")
		end
		if type(onDone) == "function" then
			pcall(onDone, cachedDs)
		end
		return cachedDs, true
	end

	local timerMod = H.readable(_G.C_Timer) and type(_G.C_Timer) == "table" and _G.C_Timer or nil
	local afterFn = (timerMod and type(timerMod.After) == "function") and timerMod.After or nil

	local function guardedProgress(pct, stageName)
		if myToken ~= S.asyncToken then return end
		if type(onProgress) == "function" then
			pcall(onProgress, pct, stageName)
		end
	end

	if not afterFn then
		local finished, dataset = H.runDatasetSlice(st, false, nil)
		if myToken ~= S.asyncToken then return nil, false end
		if finished then
			if type(onProgress) == "function" then
				pcall(onProgress, 1, "done")
			end
			if type(onDone) == "function" then
				pcall(onDone, dataset)
			end
		end
		return dataset, finished == true
	end

	local function step()
		if myToken ~= S.asyncToken then return end
		local ok, finished, dataset = pcall(H.runDatasetSlice, st, true, guardedProgress)
		if myToken ~= S.asyncToken then return end
		if not ok then
			if type(onDone) == "function" then
				pcall(onDone, nil, finished)
			end
			return
		end
		if finished then
			if type(onProgress) == "function" then
				pcall(onProgress, 1, "done")
			end
			if type(onDone) == "function" then
				pcall(onDone, dataset)
			end
		else
			afterFn(0, step)
		end
	end

	-- Execute Slice 1 synchronously so small/warm/headless builds finish cleanly while large live scans yield
	local ok1, finished1, dataset1 = pcall(H.runDatasetSlice, st, true, guardedProgress)
	if myToken ~= S.asyncToken then return nil, false end
	if not ok1 then
		if type(onDone) == "function" then
			pcall(onDone, nil, finished1)
		end
		return nil, false
	end
	if finished1 then
		if type(onProgress) == "function" then
			pcall(onProgress, 1, "done")
		end
		if type(onDone) == "function" then
			pcall(onDone, dataset1)
		end
		return dataset1, true
	end

	afterFn(0, step)
	return nil, false
end

function EFE.BuildDataset(ctx)
	local st = H.createBuildState(ctx)
	if st.ctx.forceRebuild ~= true and S.datasetCache and S.datasetCache.cacheKey == st.cacheKey then
		return EFE.ApplyViewFilters(S.datasetCache.dataset, st.ctx)
	end
	local _, dataset = H.runDatasetSlice(st, false, nil)
	return dataset
end

function EFE.PatchHydratedVendorSell(dataset, itemIDSet)
	local ds = H.safeTbl(dataset)
	if not ds or type(ds.rows) ~= "table" or type(itemIDSet) ~= "table" or next(itemIDSet) == nil then
		return 0
	end
	local se = H.safeTbl(ns.SniperEngine)
	local getVendorSellFn = ns.GetLinkVerifiedVendorSell or (se and se.GetLinkVerifiedVendorSell)
	if type(getVendorSellFn) ~= "function" then
		return 0
	end

	local minProfit = H.safeNum(ds.minProfitCopper, true)
	if minProfit == nil then minProfit = C.DEFAULTS.minProfitCopper end
	local maxBuy = H.safeNum(ds.maxBuyCopper)
	if maxBuy == nil then maxBuy = C.DEFAULTS.maxBuyCopper end
	local minRoi = H.safeNum(ds.minRoiPct, true)
	if minRoi == nil then minRoi = C.DEFAULTS.minRoiPct end
	local maxStock = H.safeNum(ds.maxStock)
	if maxStock == nil then maxStock = C.DEFAULTS.maxStock end
	local readyGateOpts = {
		maxBuyCopper = maxBuy,
		minProfitCopper = minProfit,
		minRoiPct = minRoi,
		hideDepositTraps = (ds.hideDepositTraps ~= false),
		hideCraftedGlut = (ds.hideCraftedGlut ~= false),
		maxStock = maxStock,
	}

	local patched = 0
	local rows = ds.rows
	for i = 1, #rows do
		local row = rows[i]
		if row and (row.depositUnknown == true or row.needsLiveHydration == true) and row.itemID and itemIDSet[row.itemID] == true then
			local okV, vsRaw = pcall(getVendorSellFn, row.itemID, row.link, false)
			local vs = okV and H.safeNum(vsRaw) or nil
			if vs ~= nil then
				vs = math_floor(vs)
				local depPerRelist = H.computeForeverDeposit(vs, 1, row.durationHours, row.isNeutral)
				local buyCopper = row.buyCopper or 0
				local ahCutRate = row.ahCutRate or C.DEFAULT_FACTION_CUT
				if row.priceTier == 4 then
					local p75 = ds.bracketP75ByKey and H.safeNum(ds.bracketP75ByKey[row.levelBracket or "1_19"]) or nil
					local buy25 = math_floor(buyCopper * 2.5)
					local bracketCeiling = math_max(buy25, p75 and math_floor(p75) or buy25)
					local testTargetCopper, _, maxRelists, depositBudget, lines = H.computeTier4Plan(
						buyCopper, depPerRelist, ahCutRate, minProfit, bracketCeiling
					)
					local ceiling = H.safeNum(row.compCeilingCopper)
					if ceiling and ceiling > 0 and ceiling < testTargetCopper then
						testTargetCopper = math_floor(ceiling)
						maxRelists, depositBudget = H.computeStopLossBudget(
							testTargetCopper, buyCopper, (depPerRelist > 0) and depPerRelist or C.MIN_DEPOSIT_COPPER, ahCutRate
						)
						lines[#lines + 1] = string_format(
							"Comp Ceiling: 95%% of %s (%s) -> %s",
							row.compCeilingSubName or "Comp",
							H.formatCopperShort(row.compCeilingAsk or 0),
							H.formatCopperShort(testTargetCopper)
						)
						row.isCompCapped = true
					else
						row.isCompCapped = false
					end
					row.testTargetCopper = testTargetCopper
					row.targetEvalPrice = testTargetCopper
					row.baseTarget = testTargetCopper
					row.maxRelists = maxRelists
					row.depositBudget = depositBudget
					row.priceTooltipLines = lines
				else
					local targetPrice = row.avgSellCopper or row.targetEvalPrice or 0
					local maxRelists, depositBudget = H.computeStopLossBudget(
						targetPrice, buyCopper, (depPerRelist > 0) and depPerRelist or C.MIN_DEPOSIT_COPPER, ahCutRate
					)
					row.maxRelists = maxRelists
					row.depositBudget = depositBudget
				end

				local depRes = EFE.ComputeDepositMetrics(
					vs, buyCopper, row.targetEvalPrice or 0, row.durationHours, row.expRelists, row.isNeutral, row.expRelistsSource, row._personalRec
				)
				row.vendorSell = depRes.vendorSell
				row.vendorSellSource = "live"
				row.depositUnknown = false
				row.needsLiveHydration = false
				row.depPerRelist = depRes.depPerRelist
				row.expFailedRelists = depRes.expFailedRelists
				row.expDepositBurn = depRes.expDepositBurn
				row.grossMargin = depRes.grossMargin
				row.netProfit = depRes.netProfit
				row.roiPct = depRes.roiPct
				row.dmr = depRes.dmr
				row.isDepositTrap = depRes.isDepositTrap
				row.suggest2hHint = depRes.suggest2hHint == true
				row.hint2hText = depRes.hint2hText
				row.dmr2h = depRes.dmr2h
				row.netProfit2h = depRes.netProfit2h
				row.expDepositBurn2h = depRes.expDepositBurn2h
				row.dep2h = depRes.dep2h
				row.depositBonus = depRes.depositBonus
				row.demandScore = (row.demandBase or 0) + (depRes.depositBonus or 0)

				local sw = H.computeSweepMetrics(
					row.liveLadder, buyCopper, row.liveCount or 1, row.baseTarget or row.targetEvalPrice or 0,
					row.targetEvalPrice or 0, depRes, maxBuy, minProfit, minRoi
				)
				row.hasLadder = sw.hasLadder
				row.sweepExact = sw.sweepExact
				row.sweepQty = sw.sweepQty
				row.totalBuyCopper = sw.totalBuyCopper
				row.totalSellCopper = sw.totalSellCopper
				row.sweepNetProfit = sw.sweepNetProfit
				row.sweepRoiPct = sw.sweepRoiPct
				row.sweepTargetUnit = sw.sweepTargetUnit
				row.sweepIsDepositTrap = sw.sweepIsDepositTrap
				row.maxBuyableRung = sw.maxBuyableRung
				row.competitiveCount = sw.competitiveCount
				row.isOversupplied = H.isRowOversupplied(row, maxStock)
				row.isReadyFlip = H.rowPassesReadyGate(row, readyGateOpts)
				patched = patched + 1
			end
		end
	end

	if patched > 0 then
		local trapCount = 0
		local depositUnknownCount = 0
		local readyFlips = 0
		local goldPotential = 0
		for i = 1, #rows do
			local row = rows[i]
			if row then
				if row.isDepositTrap or row.depositUnknown then
					trapCount = trapCount + 1
				end
				if row.depositUnknown then
					depositUnknownCount = depositUnknownCount + 1
				end
				if row.isReadyFlip then
					readyFlips = readyFlips + 1
					goldPotential = goldPotential + H.rowGoldPotential(row)
				end
			end
		end
		ds.trapCount = trapCount
		ds.depositUnknownCount = depositUnknownCount
		ds.readyFlips = readyFlips
		ds.goldPotential = goldPotential
	end

	return patched
end

---------------------------------------------------------------------------------------------------
-- Macro Market Overview Grouping & Opportunity Filtering / Sorting
---------------------------------------------------------------------------------------------------

function H.compareWithNilLast(va, vb, asc)
	if va == nil and vb == nil then return 0 end
	if va == nil then return 1 end
	if vb == nil then return -1 end
	if type(va) == "string" and type(vb) == "string" then
		local la, lb = string_lower(va), string_lower(vb)
		if la == lb then return 0 end
		if asc then return (la < lb) and -1 or 1 end
		return (la > lb) and -1 or 1
	end
	if va == vb then return 0 end
	if asc then return (va < vb) and -1 or 1 end
	return (va > vb) and -1 or 1
end

function EFE.BuildOverviewGroups(dataset, groupBy, filterOpts)
	local ds = H.safeTbl(dataset)
	local rows = (ds and H.safeTbl(ds.rows)) or C.EMPTY_TABLE
	local mode = H.safeStr(groupBy) or C.DEFAULTS.groupBy
	if mode ~= "brackets" and mode ~= "categories" and mode ~= "extensions" then
		mode = "brackets"
	end

	local fo = H.safeTbl(filterOpts) or C.EMPTY_TABLE
	local maxBuy = H.safeNum(fo.maxBuyCopper)
	if maxBuy == nil then maxBuy = C.DEFAULTS.maxBuyCopper end
	local minProf = H.safeNum(fo.minProfitCopper, true)
	if minProf == nil then minProf = C.DEFAULTS.minProfitCopper end
	local minRoi = H.safeNum(fo.minRoiPct, true)
	if minRoi == nil then minRoi = C.DEFAULTS.minRoiPct end
	local maxStock = H.safeNum(fo.maxStock)
	if maxStock == nil then maxStock = C.DEFAULTS.maxStock end
	local gateOpts = {
		maxBuyCopper = maxBuy,
		minProfitCopper = minProf,
		minRoiPct = minRoi,
		hideDepositTraps = (fo.hideDepositTraps ~= false),
		hideCraftedGlut = (fo.hideCraftedGlut ~= false),
		maxStock = maxStock,
	}

	local buckets = {}
	local orderList = {}

	local function ensureBucket(key, label, ord)
		local b = buckets[key]
		if not b then
			b = {
				key = key,
				label = label,
				order = ord or 999,
				asks = {},
				avgSells = {},
				suffixRatios = {},
				activeVariants = 0,
				trapCount = 0,
				readyFlips = 0,
				goldPotential = 0,
				tier4Count = 0,
				tierCounts = { [1] = 0, [2] = 0, [3] = 0, [4] = 0 },
			}
			buckets[key] = b
			orderList[#orderList + 1] = b
		end
		return b
	end

	if mode == "brackets" then
		for i = 1, #C.LEVEL_BRACKETS do
			local br = C.LEVEL_BRACKETS[i]
			ensureBucket(br.key, br.label, br.order)
		end
	elseif mode == "categories" then
		for i = 1, #C.CATEGORIES do
			local cat = C.CATEGORIES[i]
			ensureBucket(cat.key, cat.label, cat.order)
		end
	end

	for i = 1, #rows do
		local r = H.safeTbl(rows[i])
		if r and r.isLive == true then
			local gKey, gLabel, gOrd
			if mode == "brackets" then
				gKey = r.levelBracket or "1_19"
				local bm = C.LEVEL_BRACKET_BY_KEY[gKey]
				gLabel = bm and bm.label or gKey
				gOrd = bm and bm.order or 99
			elseif mode == "categories" then
				gKey = r.category or "cloth"
				local cm = C.CATEGORY_BY_KEY[gKey]
				gLabel = cm and cm.label or gKey
				gOrd = cm and cm.order or 99
			else
				gKey = r.extensionKey or "no_suffix"
				gLabel = r.extensionLabel or "No Suffix"
				gOrd = (gKey == "no_suffix") and 0 or 100
			end

			local b = ensureBucket(gKey, gLabel, gOrd)
			b.activeVariants = b.activeVariants + 1
			if r.buyCopper and r.buyCopper > 0 then
				b.asks[#b.asks + 1] = r.buyCopper
			end
			local tier = r.priceTier or 4
			b.tierCounts[tier] = (b.tierCounts[tier] or 0) + 1
			if tier <= 3 and r.avgSellCopper and r.avgSellCopper > 0 then
				b.avgSells[#b.avgSells + 1] = r.avgSellCopper
				if (r.suffixID or 0) ~= 0 and r.suffixPremium and r.suffixPremium > 0 then
					b.suffixRatios[#b.suffixRatios + 1] = r.suffixPremium
				end
			elseif tier == 4 then
				b.tier4Count = b.tier4Count + 1
			end
			if r.isDepositTrap == true or r.depositUnknown == true then
				b.trapCount = b.trapCount + 1
			end
			if H.rowPassesReadyGate(r, gateOpts) then
				b.readyFlips = b.readyFlips + 1
				b.goldPotential = b.goldPotential + H.rowGoldPotential(r)
			end
		end
	end

	local out = {}
	for i = 1, #orderList do
		local b = orderList[i]
		local sufPrem
		if mode == "extensions" and b.key == "no_suffix" then
			sufPrem = 1.0
		elseif #b.suffixRatios > 0 then
			sufPrem = H.medianFloat(b.suffixRatios, true)
		else
			sufPrem = nil
		end
		out[i] = {
			key = b.key,
			label = b.label,
			groupBy = mode,
			order = b.order,
			activeVariants = b.activeVariants,
			medianAsk = H.medianInt(b.asks, true),
			avgSellCopper = H.medianInt(b.avgSells, true),
			suffixPremium = sufPrem,
			trapCount = b.trapCount,
			trapSharePct = (b.activeVariants > 0) and (b.trapCount / b.activeVariants * 100) or 0,
			readyFlips = b.readyFlips,
			goldPotential = b.goldPotential,
			tier4Count = b.tier4Count,
			tierCounts = b.tierCounts,
		}
	end

	return EFE.SortOverviewGroups(out, H.safeTbl(fo.sortOpts))
end

function EFE.SortOverviewGroups(groups, sortOpts)
	local out = H.safeTbl(groups)
	if not out then return {} end
	local so = H.safeTbl(sortOpts)
	local sortCol = (so and H.safeStr(so.col)) or "goldPotential"
	local sortAsc = (so and so.asc == true) or false

	table_sort(out, function(a, b)
		local cmp = H.compareWithNilLast(a[sortCol], b[sortCol], sortAsc)
		if cmp ~= 0 then return cmp < 0 end
		if a.order ~= b.order then return a.order < b.order end
		return tostring(a.label) < tostring(b.label)
	end)

	return out
end

function EFE.FilterAndSortOpportunities(dataset, filterOpts, sortOpts)
	local ds = H.safeTbl(dataset)
	local rows = (ds and H.safeTbl(ds.rows)) or C.EMPTY_TABLE
	local fo = H.safeTbl(filterOpts) or C.EMPTY_TABLE
	local so = H.safeTbl(sortOpts) or C.EMPTY_TABLE

	local maxBuy = H.safeNum(fo.maxBuyCopper)
	if maxBuy == nil then maxBuy = C.DEFAULTS.maxBuyCopper end
	local minProf = H.safeNum(fo.minProfitCopper, true)
	if minProf == nil then minProf = C.DEFAULTS.minProfitCopper end
	local minRoi = H.safeNum(fo.minRoiPct, true)
	if minRoi == nil then minRoi = C.DEFAULTS.minRoiPct end
	local hideTraps = (fo.hideDepositTraps ~= false)
	local hideGlut = (fo.hideCraftedGlut ~= false)
	local readyOnly = (fo.readyOnly == true)
	local maxStock = H.safeNum(fo.maxStock)
	if maxStock == nil then maxStock = C.DEFAULTS.maxStock end
	local listFilter = string_lower(H.safeStr(fo.listFilter) or "all")
	local includeBadList = (fo.includeBadList == true)
	local sweepMode = (fo.sweepMode == true)

	local bracketF = H.safeStr(fo.bracketFilter) or "all"
	local catF = H.safeStr(fo.categoryFilter) or "all"
	local extF = H.safeStr(fo.extensionFilter) or "all"
	local extFLower = string_lower(extF)

	local tierNum = nil
	if type(fo.tierFilter) == "number" then
		tierNum = math_floor(fo.tierFilter)
	else
		local tf = string_lower(H.safeStr(fo.tierFilter) or "all")
		if tf ~= "all" and tf ~= "" then
			tierNum = C.TIER_FILTER_TO_NUM[tf]
		end
	end

	local search = H.trim(string_lower(H.safeStr(fo.search) or ""))
	local readyOpts = readyOnly and {
		maxBuyCopper = maxBuy,
		minProfitCopper = minProf,
		minRoiPct = minRoi,
		hideDepositTraps = hideTraps,
		hideCraftedGlut = hideGlut,
		maxStock = maxStock,
	} or nil

	local out = {}
	for i = 1, #rows do
		local r = H.safeTbl(rows[i])
		if r and r.isLive == true then
			local ok = true
			if listFilter == "good" then
				if r.listStatus ~= "good" then ok = false end
			elseif listFilter == "bad" then
				if r.listStatus ~= "bad" then ok = false end
			elseif listFilter == "neutral" then
				if r.listStatus == "good" or r.listStatus == "bad" then ok = false end
			elseif listFilter ~= "any" and not includeBadList then
				if r.listStatus == "bad" then ok = false end
			end
			if ok and bracketF ~= "all" and bracketF ~= "" and r.levelBracket ~= bracketF then
				ok = false
			end
			if ok and catF ~= "all" and catF ~= "" and r.category ~= catF then
				ok = false
			end
			if ok and extF ~= "all" and extF ~= "" then
				local rExt = r.extensionKey or "no_suffix"
				if rExt ~= extF and string_lower(rExt) ~= extFLower then
					ok = false
				end
			end
			if ok and tierNum ~= nil and r.priceTier ~= tierNum then
				ok = false
			end
			local useSweep = (r.sweepExact == true and (H.safeNum(r.sweepQty) or 0) >= 2 and H.safeNum(r.sweepNetProfit, true) ~= nil)
			local effTrap = useSweep and (r.sweepIsDepositTrap == true) or (r.isDepositTrap == true)
			if ok and hideTraps and (effTrap or r.depositUnknown == true) then
				ok = false
			end
			if ok and hideGlut and r.isCraftedGlut == true then
				ok = false
			end
			if ok and maxStock > 0 and H.isRowOversupplied(r, maxStock) then
				ok = false
			end
			if ok and readyOnly and not H.rowPassesReadyGate(r, readyOpts) then
				ok = false
			end
			if ok and maxBuy > 0 and (r.buyCopper or 0) > maxBuy then
				ok = false
			end
			if ok and not readyOnly then
				if r.depositUnknown == true then
					-- Revealed when hideDepositTraps == false; screen by gross margin if available
					if (r.grossMargin or 0) < minProf then
						ok = false
					end
				else
					local effNet = (useSweep or sweepMode) and (r.sweepNetProfit ~= nil and r.sweepNetProfit or r.netProfit) or r.netProfit
					local effRoi = (useSweep or sweepMode) and (r.sweepRoiPct ~= nil and r.sweepRoiPct or r.roiPct) or r.roiPct
					if effNet == nil or effNet < minProf then
						ok = false
					end
					if ok and (effRoi == nil or effRoi < minRoi) then
						ok = false
					end
				end
			end
			if ok and search ~= "" then
				local hay = r._searchHay
				if not hay then
					hay = string_lower(table_concat({
						r.name or "",
						r.catFullLabel or "",
						r.bracketLabel or "",
						tostring(r.itemID or ""),
					}, " "))
					r._searchHay = hay
				end
				if not string_find(hay, search, 1, true) then
					ok = false
				end
			end
			if ok then
				out[#out + 1] = r
			end
		end
	end

	return EFE.SortOpportunityRows(out, so, sweepMode)
end

function EFE.SortOpportunityRows(rows, sortOpts, sweepMode)
	local out = H.safeTbl(rows)
	if not out then return {} end
	local so = H.safeTbl(sortOpts) or C.EMPTY_TABLE
	local col = H.safeStr(so.col) or "netProfit"
	if sweepMode == true then
		col = C.SWEEP_SORT_REMAP[col] or col
	end
	local asc = (so.asc == true)
	if col == "name" then
		table_sort(out, function(a, b)
			local cmp = H.compareWithNilLast(a._nameLower or a.name, b._nameLower or b.name, asc)
			if cmp ~= 0 then return cmp < 0 end
			return tostring(a.variantKey or "") < tostring(b.variantKey or "")
		end)
	else
		table_sort(out, function(a, b)
			local cmp = H.compareWithNilLast(a[col], b[col], asc)
			if cmp ~= 0 then return cmp < 0 end
			return tostring(a.variantKey or "") < tostring(b.variantKey or "")
		end)
	end
	return out
end

---------------------------------------------------------------------------------------------------
-- Market Tests Persistence, CRUD & Deterministic Ledger Reconciliation
---------------------------------------------------------------------------------------------------

function H.ensureTestsList(db, econKey)
	local testsRoot = H.safeTbl(db.equipFlipperTests)
	if not testsRoot then
		testsRoot = {}
		db.equipFlipperTests = testsRoot
	end
	local list = H.safeTbl(testsRoot[econKey])
	if not list then
		list = {}
		testsRoot[econKey] = list
	end
	return list
end

function H.ensureReconciledMap(db, econKey)
	local recRoot = H.safeTbl(db.equipFlipperReconciledEids)
	if not recRoot then
		recRoot = {}
		db.equipFlipperReconciledEids = recRoot
	end
	local map = H.safeTbl(recRoot[econKey])
	if not map then
		map = {}
		recRoot[econKey] = map
	end
	return map
end

function H.nextTestID(econKey, list, ts)
	if S.testSeqTableRef[econKey] ~= list then
		local maxSeq = 0
		for i = 1, #list do
			local t = H.safeTbl(list[i])
			if t and type(t.id) == "string" then
				local n = tonumber(string_match(t.id, "_(%d+)$"))
				if n and n > maxSeq then
					maxSeq = n
				end
			end
		end
		S.nextTestSeqByEcon[econKey] = maxSeq
		S.testSeqTableRef[econKey] = list
	end
	local seq = (S.nextTestSeqByEcon[econKey] or 0) + 1
	S.nextTestSeqByEcon[econKey] = seq
	return string_format("ef_%d_%d", math_floor(ts or H.nowTimestamp()), seq)
end

function H.findTest(list, testID)
	if not list or not testID then return nil, nil end
	for i = 1, #list do
		local t = H.safeTbl(list[i])
		if t and t.id == testID then
			return t, i
		end
	end
	return nil, nil
end

function H.pruneReconciledForTest(db, econKey, removedTestID)
	if not db or not econKey or not removedTestID then return end
	local recRoot = H.safeTbl(db.equipFlipperReconciledEids)
	local map = recRoot and H.safeTbl(recRoot[econKey]) or nil
	if not map then return end
	for eid, tid in pairs(map) do
		if tid == removedTestID then
			map[eid] = nil
		end
	end
end

function H.computeTestStopLossHit(test)
	local totalRelists = (H.safeNum(test.relistCount) or 0) + (H.safeNum(test.manualRelists) or 0)
	local maxRel = H.safeNum(test.maxRelists) or 0
	local depSpent = H.safeNum(test.depositSpent) or 0
	local depBudget = H.safeNum(test.depositBudget) or 0
	return (totalRelists >= maxRel) or (depSpent >= depBudget)
end

function EFE.GetTests(econKey, statusFilter)
	local econ = H.resolveEconKey(econKey)
	if not econ then return {} end
	local db = H.getDB(false)
	local root = db and H.safeTbl(db.equipFlipperTests) or nil
	local list = root and H.safeTbl(root[econ]) or nil
	if not list then return {} end

	local sf = H.safeStr(statusFilter)
	local wantAll = (sf == nil or sf == "" or sf == "all")
	local out = {}
	for i = 1, #list do
		local t = H.safeTbl(list[i])
		if t and (wantAll or t.status == sf) then
			out[#out + 1] = t
		end
	end
	return out
end

function EFE.StartTest(econKey, spec)
	local econ = H.resolveEconKey(econKey)
	local sp = H.safeTbl(spec)
	if not econ or not sp then return nil, "invalid" end

	local itemID = H.safeNum(sp.itemID)
	local itemLevel = H.safeNum(sp.itemLevel) or 0
	local suffixID = H.safeNum(sp.suffixID, true) or 0
	local variantKey = H.safeStr(sp.variantKey)

	local adb = H.safeTbl(ns.ArmoryDB)
	if (not itemID or itemID <= 0) and variantKey and adb and type(adb.ParseKey) == "function" then
		local pid, pilvl, psuf = adb.ParseKey(variantKey)
		if pid and pid > 0 then
			itemID = pid
			itemLevel = pilvl or 0
			suffixID = psuf or 0
		end
	end
	if not itemID or itemID <= 0 then
		return nil, "invalid"
	end
	itemID = math_floor(itemID)
	itemLevel = math_max(0, math_floor(itemLevel))
	suffixID = math_floor(suffixID)

	local buyCopper = H.safeNum(sp.buyCopper)
	local targetCopper = H.safeNum(sp.targetCopper)
	if not buyCopper or buyCopper <= 0 or not targetCopper or targetCopper <= 0 then
		return nil, "invalid"
	end
	buyCopper = math_floor(buyCopper)
	targetCopper = math_floor(targetCopper)

	local db = H.getDB(true)
	if not db then return nil, "invalid" end
	local list = H.ensureTestsList(db, econ)

	-- Enforce 200-test cap per economy: evict oldest non-active first; reject if all 200 are active
	if #list >= C.MAX_TESTS then
		local evictIdx = nil
		local evictTime = nil
		for i = 1, #list do
			local t = H.safeTbl(list[i])
			if t and t.status ~= "active" then
				local ts = H.safeNum(t.soldAt) or H.safeNum(t.stoppedAt) or H.safeNum(t.startedAt) or 0
				if evictIdx == nil or ts < evictTime then
					evictIdx = i
					evictTime = ts
				end
			end
		end
		if not evictIdx then
			return nil, "cap_reached"
		end
		local removed = table_remove(list, evictIdx)
		if removed and removed.id then
			H.pruneReconciledForTest(db, econ, removed.id)
		end
	end

	if not variantKey or variantKey == "" then
		if adb and type(adb.MakeKey) == "function" then
			variantKey = adb.MakeKey(itemID, itemLevel, suffixID)
		end
		if not variantKey or variantKey == "" then
			if itemLevel == 0 and suffixID == 0 then
				variantKey = tostring(itemID)
			else
				variantKey = string_format("%d:%d:%d", itemID, itemLevel, suffixID)
			end
		end
	end

	local name = H.safeStr(sp.name)
	if not name or name == "" then
		local rec = H.resolveStaticItem(itemID, nil)
		local baseName = rec and H.safeStr(rec.name) or nil
		baseName = baseName or ("Item #" .. tostring(itemID))
		local sufName = (suffixID ~= 0) and EFE.GetCanonicalSuffixName(suffixID) or nil
		name = sufName and (baseName .. " " .. sufName) or baseName
	end

	local startedAt = math_floor(H.safeNum(sp.startedAt) or H.nowTimestamp())
	local durationHours = H.normalizeDuration(sp.durationHours)
	local isNeutral, ahCutRate = H.resolveNeutralAndCut(econ)

	local depPerRelist = H.safeNum(sp.depPerRelist)
	if depPerRelist == nil then
		local vs = H.safeNum(sp.vendorSell)
		if vs ~= nil then
			depPerRelist = H.computeForeverDeposit(vs, 1, durationHours, isNeutral)
		else
			depPerRelist = C.MIN_DEPOSIT_COPPER
		end
	end
	depPerRelist = math_max(0, math_floor(depPerRelist))

	local defaultMaxRel, defaultBudget = H.computeStopLossBudget(targetCopper, buyCopper, depPerRelist, ahCutRate)
	local maxRelists = H.safeNum(sp.maxRelists)
	maxRelists = (maxRelists ~= nil) and math_max(0, math_floor(maxRelists)) or defaultMaxRel
	local depositBudget = H.safeNum(sp.depositBudget)
	depositBudget = (depositBudget ~= nil) and math_max(0, math_floor(depositBudget)) or (maxRelists * depPerRelist)
	if depositBudget == 0 and sp.depositBudget == nil and sp.maxRelists == nil then
		depositBudget = defaultBudget
	end

	local testRec = {
		id = H.nextTestID(econ, list, startedAt),
		econKey = econ,
		variantKey = variantKey,
		itemID = itemID,
		itemLevel = itemLevel,
		suffixID = suffixID,
		name = name,
		startedAt = startedAt,
		buyCopper = buyCopper,
		targetCopper = targetCopper,
		durationHours = durationHours,
		depPerRelist = depPerRelist,
		relistCount = 0,
		manualRelists = 0,
		failedCycles = 0,
		depositSpent = 0,
		maxRelists = maxRelists,
		depositBudget = depositBudget,
		status = "active",
		stopLossHit = false,
		soldCopper = nil,
		soldAt = nil,
		netRealized = nil,
		postedAuctionIDs = {},
	}

	list[#list + 1] = testRec
	S.testRev = S.testRev + 1
	return testRec, nil
end

function EFE.RecordRelist(econKey, testID, depOverride)
	local econ = H.resolveEconKey(econKey)
	local tid = H.safeStr(testID)
	if not econ or not tid then return nil end
	local db = H.getDB(false)
	local root = db and H.safeTbl(db.equipFlipperTests) or nil
	local list = root and H.safeTbl(root[econ]) or nil
	local test = H.findTest(list, tid)
	if not test then return nil end

	local dep = H.safeNum(depOverride)
	if dep == nil then
		dep = H.safeNum(test.depPerRelist) or 0
	end
	dep = math_max(0, math_floor(dep))

	test.manualRelists = (H.safeNum(test.manualRelists) or 0) + 1
	test.depositSpent = (H.safeNum(test.depositSpent) or 0) + dep
	test.stopLossHit = H.computeTestStopLossHit(test)

	S.testRev = S.testRev + 1
	return test
end

function EFE.MarkTestSold(econKey, testID, soldCopper, soldAt)
	local econ = H.resolveEconKey(econKey)
	local tid = H.safeStr(testID)
	local soldC = H.safeNum(soldCopper)
	if not econ or not tid or not soldC or soldC <= 0 then return nil end
	soldC = math_floor(soldC)

	local db = H.getDB(false)
	local root = db and H.safeTbl(db.equipFlipperTests) or nil
	local list = root and H.safeTbl(root[econ]) or nil
	local test = H.findTest(list, tid)
	if not test then return nil end

	local _, ahCutRate = H.resolveNeutralAndCut(econ)
	local buyC = H.safeNum(test.buyCopper) or 0
	local depSpent = H.safeNum(test.depositSpent) or 0
	local depPerRel = H.safeNum(test.depPerRelist) or 0
	local depNet = math_max(0, depSpent - depPerRel)

	test.status = "sold"
	test.soldCopper = soldC
	test.soldAt = math_floor(H.safeNum(soldAt) or H.nowTimestamp())
	test.netRealized = math_floor(soldC * (1 - ahCutRate)) - buyC - depNet

	S.testRev = S.testRev + 1
	return test
end

function EFE.StopTest(econKey, testID, reason)
	local econ = H.resolveEconKey(econKey)
	local tid = H.safeStr(testID)
	if not econ or not tid then return nil end

	local db = H.getDB(false)
	local root = db and H.safeTbl(db.equipFlipperTests) or nil
	local list = root and H.safeTbl(root[econ]) or nil
	local test = H.findTest(list, tid)
	if not test then return nil end

	test.status = "stopped"
	test.stoppedAt = H.nowTimestamp()
	local rStr = H.safeStr(reason)
	if rStr and rStr ~= "" then
		test.stopReason = rStr
	end

	S.testRev = S.testRev + 1
	return test
end

function EFE.DeleteTest(econKey, testID)
	local econ = H.resolveEconKey(econKey)
	local tid = H.safeStr(testID)
	if not econ or not tid then return false end

	local db = H.getDB(false)
	local root = db and H.safeTbl(db.equipFlipperTests) or nil
	local list = root and H.safeTbl(root[econ]) or nil
	local _, idx = H.findTest(list, tid)
	if not idx then return false end

	table_remove(list, idx)
	H.pruneReconciledForTest(db, econ, tid)

	S.testRev = S.testRev + 1
	return true
end

function EFE.ReconcileTests(econKey)
	local summary = {
		updatedCount = 0,
		soldCount = 0,
		stoppedWarnCount = 0,
	}
	local econ = H.resolveEconKey(econKey)
	if not econ then return summary end

	local store = H.getStore()
	if not (store and store.initialized == true and H.safeTbl(store.db) and type(store.IterDays) == "function") then
		return summary
	end
	local db = H.getDB(true)
	if not db then return summary end

	local tests = H.safeTbl(db.equipFlipperTests[econ])
	local reconciled = H.ensureReconciledMap(db, econ)
	local nowTs = H.nowTimestamp()

	-- Prune reconciled event IDs referencing deleted tests or older than 30 days
	local validTestIDs = {}
	if tests then
		for i = 1, #tests do
			local t = H.safeTbl(tests[i])
			if t and t.id then
				validTestIDs[t.id] = true
			end
		end
	end
	local pruneCutoffDay = H.dayKeyOffset(store, nowTs, C.RECONCILE_PRUNE_DAYS)
	for eid, tid in pairs(reconciled) do
		local eidDay = type(eid) == "string" and string_match(eid, "^(%d%d%d%d%-%d%d%-%d%d):") or nil
		if not validTestIDs[tid] or (eidDay and eidDay < pruneCutoffDay) then
			reconciled[eid] = nil
		end
	end

	if not tests or #tests == 0 then
		return summary
	end

	-- Collect active tests sorted in oldest-active-test FIFO order
	local active = {}
	for i = 1, #tests do
		local t = H.safeTbl(tests[i])
		if t and t.status == "active" then
			if not H.safeTbl(t.postedAuctionIDs) then
				t.postedAuctionIDs = {}
			end
			local sufID = math_floor(H.safeNum(t.suffixID, true) or 0)
			active[#active + 1] = {
				test = t,
				idx = i,
				startedAt = H.safeNum(t.startedAt) or 0,
				itemID = math_floor(H.safeNum(t.itemID) or 0),
				suffixID = sufID,
				canonSuffix = (sufID ~= 0) and EFE.GetCanonicalSuffixName(sufID) or nil,
			}
		end
	end
	if #active == 0 then
		return summary
	end

	table_sort(active, function(a, b)
		if a.startedAt ~= b.startedAt then
			return a.startedAt < b.startedAt
		end
		return a.idx < b.idx
	end)

	local fromDay, toDay = H.dayKeyOffset(store, nowTs, C.RECONCILE_LOOKBACK_DAYS - 1)
	local ad = H.safeTbl(ns.ArmoryData)
	local adLoaded = (ad and type(ad.IsLoaded) == "function" and ad.IsLoaded() and type(ad.GetItem) == "function")

	store.IterDays(fromDay, toDay, function(day, rows)
		for idx = 1, #(rows or C.EMPTY_TABLE) do
			local row = H.safeTbl(rows[idx])
			if row then
				local typ = H.safeStr(row.type)
				if typ and C.RECONCILE_EVENT_TYPES[typ] then
					local rEcon = H.safeStr(row.econ)
					if not rEcon and row.char and type(store.DeriveEcon) == "function" then
						rEcon = H.safeStr(store.DeriveEcon(row.char))
					end
					if rEcon == econ then
						local eid = (type(store.EventID) == "function") and store.EventID(row, day, idx) or (day .. ":" .. tostring(idx))
						if eid and reconciled[eid] == nil then
							local itemID = H.safeNum(row.itemID)
							if itemID and itemID > 0 then
								itemID = math_floor(itemID)
								local extra = H.safeTbl(row.extra) or C.EMPTY_TABLE
								local rowTime = H.safeNum(row.time) or 0
								local eventTs = (typ == "AH_SELL") and (H.safeNum(extra.saleAt) or rowTime) or rowTime
								local auctionID = H.safeNum(extra.auctionID) or H.safeStr(extra.auctionID)
								if auctionID == "" then auctionID = nil end

								local baseName = H.resolveBaseItemName(itemID, ad, adLoaded)
								local rowSuffix, hasRecordedName = H.extractLedgerSuffix(row, baseName)
								local rawRowName = H.trim(H.safeStr(extra.name) or "")
								local rawRowVariant = H.trim(H.safeStr(extra.variant) or "")

								local matched = nil
								-- For AH_CANCEL (and AH_EXPIRE if auctionID is present), match postedAuctionIDs first
								if (typ == "AH_CANCEL" or typ == "AH_EXPIRE") and auctionID ~= nil then
									for ai = 1, #active do
										local entry = active[ai]
										local t = entry.test
										if t.status == "active"
											and entry.itemID == itemID
											and t.postedAuctionIDs[auctionID] == true
											and eventTs >= entry.startedAt then
											matched = entry
											break
										end
									end
								end

								-- Fallback / primary match by oldest active test for (itemID, canonicalSuffixName)
								if not matched then
									for ai = 1, #active do
										local entry = active[ai]
										local t = entry.test
										if t.status == "active"
											and entry.itemID == itemID
											and eventTs >= entry.startedAt then
											local sufMatch = false
											if entry.suffixID == 0 then
												if hasRecordedName then
													sufMatch = (rowSuffix == nil)
														or (rawRowVariant == "" and rawRowName ~= "" and rawRowName == t.name)
												end
											else
												sufMatch = (entry.canonSuffix ~= nil and rowSuffix == entry.canonSuffix)
											end
											if sufMatch then
												matched = entry
												break
											end
										end
									end
								end

								if matched then
									local t = matched.test
									local wasStopLoss = (t.stopLossHit == true)
									if typ == "AH_POST" then
										if auctionID ~= nil then
											t.postedAuctionIDs[auctionID] = true
										end
										t.relistCount = (H.safeNum(t.relistCount) or 0) + 1
										t.depositSpent = (H.safeNum(t.depositSpent) or 0) + math_abs(H.safeNum(row.total, true) or 0)
									elseif typ == "AH_CANCEL" or typ == "AH_EXPIRE" then
										t.failedCycles = (H.safeNum(t.failedCycles) or 0) + 1
										t.stopLossHit = H.computeTestStopLossHit(t)
										if t.stopLossHit and not wasStopLoss then
											summary.stoppedWarnCount = summary.stoppedWarnCount + 1
										end
									elseif typ == "AH_SELL" then
										local extraGross = H.safeNum(extra.gross)
										local gross = extraGross or H.safeNum(row.unit) or 0
										local fee = H.safeNum(extra.fee) or 0
										local depReturned = H.safeNum(extra.depositReturned) or 0
										local rowTotal = H.safeNum(row.total, true) or 0
										local netProceeds = (extraGross and extraGross > 0)
											and (extraGross - fee)
											or math_max(0, math_floor(rowTotal) - math_floor(depReturned))
										local depSpent = H.safeNum(t.depositSpent) or 0
										local hasTrackedPost = ((H.safeNum(t.relistCount) or 0) > 0)
										local lostDep = math_max(0, depSpent - (hasTrackedPost and depReturned or 0))
										t.status = "sold"
										t.soldCopper = math_floor(gross)
										t.soldAt = math_floor(eventTs)
										t.netRealized = math_floor(netProceeds) - (H.safeNum(t.buyCopper) or 0) - math_floor(lostDep)
										summary.soldCount = summary.soldCount + 1
									end
									reconciled[eid] = t.id
									summary.updatedCount = summary.updatedCount + 1
								end
							end
						end
					end
				end
			end
		end
	end)

	if summary.updatedCount > 0 then
		S.testRev = S.testRev + 1
	end
	return summary
end

function EFE.InvalidateCacheOnly()
	S.datasetCache = nil
	S.personalCacheByEcon = {}
	S.canonicalSuffixMap = nil
	S.craftCache = { key = nil, map = {} }
	return true
end

function EFE.Invalidate()
	S.asyncToken = S.asyncToken + 1
	return EFE.InvalidateCacheOnly()
end
