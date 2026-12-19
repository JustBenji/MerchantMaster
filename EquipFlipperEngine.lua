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
	PEER_COHORT1_HAIRCUT = 0.85,
	PEER_COHORT2_HAIRCUT = 0.70,
	ASK_HAIRCUT = 0.85,
	SINGLE_SELLER_ASK_HAIRCUT = 0.75,
	WALL_CLAMP_MULT = 0.97,
	COMP_CEILING_MULT = 0.95,
	CRAFT_GLUT_SUPPLY_MIN = 10,
	CRAFT_GLUT_COST_RATIO = 0.70,
	DEFAULT_FACTION_CUT = 0.05,
	DEFAULT_NEUTRAL_CUT = 0.15,
	MIN_DEPOSIT_COPPER = 100,
	ASYNC_BUDGET_MS = 8.0,
	ASYNC_HEADLESS_CHUNK = 80,
	MAX_STATIC_DEMAND_CACHE = 12000,
	SWEEP_MAX_UNITS = 4,
	SWEEP_MAX_RUNGS = 4,
	STOP_LOSS_HOURS = 48,
	STOP_LOSS_DEP_FRAC = 0.25,
	DMR_CAUTION_THRESHOLD = 0.20,
	DMR_SEVERE_THRESHOLD = 0.35,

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
		minProfitCopper = 15000,    -- 1.5g
		minRoiPct = 25,             -- 25%
		hideDepositTraps = true,
		hideCraftedGlut = true,
		maxStock = 3,               -- 0 = Unlimited
		listFilter = "all",         -- "all" | "good" | "bad"
		sweepMode = false,
		durationHours = 8,          -- 2 | 8 | 24
		tierFilter = "all",         -- "all" | "proven" | "ask" | "peer" | "test"
		bracketFilter = "all",
		categoryFilter = "all",
		extensionFilter = "all",
		groupBy = "brackets",       -- "brackets" | "categories" | "extensions"
		dmrTrapThreshold = 0.20,
	},

	-- Complete (bracketKey, sellPriceKind) vendor-sell fallback medians (copper)
	SELL_PRICE_MEDIANS = {
		["1_19"]  = { weapon_2h = 1578,  weapon_1h = 917,   armor_heavy = 512,   jewelry = 1075, armor_std = 358,   ranged = 917,   shield = 917,   cloth = 358,   leather = 358,   mail = 512,   plate = 512   },
		["20_29"] = { weapon_2h = 4963,  weapon_1h = 3450,  armor_heavy = 2634,  jewelry = 1632, armor_std = 1372,  ranged = 3450,  shield = 3450,  cloth = 1372,  leather = 1372,  mail = 2634,  plate = 2634  },
		["30_39"] = { weapon_2h = 14577, weapon_1h = 8725,  armor_heavy = 5915,  jewelry = 3675, armor_std = 3424,  ranged = 8725,  shield = 8725,  cloth = 3424,  leather = 3424,  mail = 5915,  plate = 5915  },
		["40_49"] = { weapon_2h = 31725, weapon_1h = 17892, armor_heavy = 9558,  jewelry = 6322, armor_std = 6434,  ranged = 17892, shield = 17892, cloth = 6434,  leather = 6434,  mail = 9558,  plate = 9558  },
		["50_59"] = { weapon_2h = 54578, weapon_1h = 31412, armor_heavy = 19888, jewelry = 8988, armor_std = 12813, ranged = 31412, shield = 31412, cloth = 12813, leather = 12813, mail = 19888, plate = 19888 },
		["60"]    = { weapon_2h = 96066, weapon_1h = 53222, armor_heavy = 31983, jewelry = 7735, armor_std = 21248, ranged = 53222, shield = 53222, cloth = 21248, leather = 21248, mail = 31983, plate = 31983 },
	},

	-- Calibrated demand lookup tables (zero-alloc additive integer model, base 50, clamp [0, 100])
	T_COMP = { solo = 22, thin2_3 = 8, mod4_6 = 2, crowded7 = -5 },
	T_Q = { [2] = 1, [3] = -5, [4] = -8 },
	T_ATV = { lt1_5 = 4, r1_5_3 = 0, r3_6 = -1, r6_15 = -2, r15_50 = -4, r50p = -9, novend = -7 },
	T_SLOT = {
		ring = 5, neck = 5, shield = 5, holdable = 4, cloak = 2, mail = 1,
		weapon_1h = 1, weapon_2h = 0, plate = 0, dagger = 0,
		cloth = -1, leather = -1, ranged = -3, wand = -4, trinket = -9,
	},
	T_BRK = { ["1_19"] = -1, ["20_29"] = 1, ["30_39"] = 0, ["40_49"] = 1, ["50_59"] = -1, ["60"] = -3 },
	T_SUF = { base_none = -4, S_wrath_sp = 5, A_meta_stat = 4, B_other = 6, C_dead_res = 7 },
	TWINK_LEVELS = { [19] = true, [29] = true, [39] = true, [49] = true },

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

-- Shared zero-byte read-only defaults metatable for Pass 5 rows (keeps every row <= 54 keys / 1 64-node slab)
C.ROW_DEFAULTS = {
	isDepositTrap = false,
	isUndercut = false,
	depositUnknown = false,
	isCraftedGlut = false,
	singleSellerAsk = false,
	wallClamped = false,
	suggest2hHint = false,
	needsLiveHydration = false,
	hasLadder = false,
	sweepExact = false,
	isCompCapped = false,
	isDmrCaution = false,
	isDmrSevere = false,
	needsShortDuration = false,
	hasRecipe = false,
	isPartialFresh = false,
	peerColdStart = false,
	personalSoldCount = 0,
	maxDailyCount = 0,
	extensionKey = "no_suffix",
	extensionLabel = "No Suffix",
	hasDepth = false,
	craftPoolCount = 1,
	sweepQty = 1,
}
C.ROW_DEFAULT_MT = { __index = C.ROW_DEFAULTS }

-- Fast 16x16 nibble AND lookup table (zero loops when _G.bit is nil in headless Lua 5.1)
C.NIB_BAND = {}
for a = 0, 15 do
	local row = {}
	for b = 0, 15 do
		local r, bitVal, aa, bb = 0, 1, a, b
		for _ = 1, 4 do
			if (aa % 2 == 1) and (bb % 2 == 1) then r = r + bitVal end
			aa = math_floor(aa / 2)
			bb = math_floor(bb / 2)
			bitVal = bitVal * 2
		end
		row[b] = r
	end
	C.NIB_BAND[a] = row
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
	baseNameCache = {},          -- [itemID] = baseName or false
	baseNameAdLoaded = false,
	suffixNameCache = {},        -- [suffixID] = trimmedName or false
	suffixNameAdFn = nil,        -- cached ArmoryData.GetSuffixName ref (invalidates on reload)
	suffixNameAdLoaded = false,
	suffixTierCache = {},        -- [suffixID] = "base_none" | "S_wrath_sp" | "A_meta_stat" | "B_other" | "C_dead_res"
	compLists = {},              -- reusable 9-slot list array for Pass 4b merge scan
	compCursors = {},            -- reusable 9-slot cursor array for Pass 4b merge scan
	compLens = {},               -- reusable 9-slot length array for Pass 4b merge scan
	depScratch = {},             -- reusable scratch table for Pass 5 deposit calculation
	sweepScratch = {},           -- reusable scratch table for Pass 5 sweep calculation
	hierTmp = {},                -- reusable scratch array for cohort prior calculation
	dedupedEconRef = {},         -- [econKey] = prices table ref last deduped
	p3Scratch = {},              -- reusable scratch table for Pass 2b/3 pricing (0 per-row pRes allocs)
	p2cAcc = nil,                -- sliced ComputeSuffixPeerMultipliers accumulator for async builds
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
	if a == b then return a end
	if a == 0 or b == 0 then return 0 end
	local nb = C.NIB_BAND
	-- Fast 12-bit nibble lookup (covers all 9 WoW class bits 0..511 with zero loops)
	local lo = nb[a % 16][b % 16]
	local a1 = math_floor(a / 16)
	local b1 = math_floor(b / 16)
	if a1 == 0 or b1 == 0 then return lo end
	local mid = nb[a1 % 16][b1 % 16] * 16
	local a2 = math_floor(a1 / 16)
	local b2 = math_floor(b1 / 16)
	if a2 == 0 or b2 == 0 then return lo + mid end
	return lo + mid + nb[a2 % 16][b2 % 16] * 256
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

function H.getSlotKey(equipLoc, cid, sub, category)
	if equipLoc == "INVTYPE_FINGER" then return "ring" end
	if equipLoc == "INVTYPE_NECK" then return "neck" end
	if equipLoc == "INVTYPE_SHIELD" or (cid == 4 and sub == 6) then return "shield" end
	if equipLoc == "INVTYPE_HOLDABLE" then return "holdable" end
	if equipLoc == "INVTYPE_CLOAK" then return "cloak" end
	if equipLoc == "INVTYPE_TRINKET" then return "trinket" end
	if equipLoc == "INVTYPE_2HWEAPON" then return "weapon_2h" end
	if equipLoc == "INVTYPE_RANGEDRIGHT" then
		if sub == 19 then return "wand" end
		return "ranged"
	end
	if equipLoc == "INVTYPE_RANGED" or equipLoc == "INVTYPE_THROWN" or equipLoc == "INVTYPE_RELIC" then
		return "ranged"
	end
	if cid == 2 then
		if sub == 15 then return "dagger" end
		return "weapon_1h"
	end
	if category == "cloth" or category == "leather" or category == "mail" or category == "plate" then
		return category
	end
	return "cloth"
end

function H.getSuffixTier(suffixID, canonSuffix)
	local sid = suffixID or 0
	if sid == 0 then return "base_none" end
	local cached = S.suffixTierCache[sid]
	if cached then return cached end
	local tier = "B_other"
	if type(canonSuffix) == "string" and canonSuffix ~= "" then
		local low = string_lower(canonSuffix)
		if string_find(low, "resistance", 1, true)
			or string_find(low, "protection", 1, true)
			or string_find(low, "whale", 1, true)
			or string_find(low, "boar", 1, true)
			or string_find(low, "wolf", 1, true)
			or string_find(low, "gorilla", 1, true) then
			tier = "C_dead_res"
		elseif string_find(low, "wrath", 1, true)
			or string_find(low, "spell power", 1, true)
			or string_find(low, "healing", 1, true)
			or string_find(low, "sorcery", 1, true)
			or string_find(low, "arcane", 1, true)
			or string_find(low, "shadow", 1, true)
			or string_find(low, "frost", 1, true)
			or string_find(low, "frozen", 1, true)
			or string_find(low, "fiery", 1, true)
			or string_find(low, "nature", 1, true) then
			tier = "S_wrath_sp"
		elseif string_find(low, "tiger", 1, true)
			or string_find(low, "monkey", 1, true)
			or string_find(low, "bear", 1, true)
			or string_find(low, "eagle", 1, true)
			or string_find(low, "falcon", 1, true)
			or string_find(low, "owl", 1, true)
			or string_find(low, "champion", 1, true)
			or string_find(low, "power", 1, true)
			or string_find(low, "striking", 1, true)
			or string_find(low, "marksmanship", 1, true)
			or string_find(low, "bandit", 1, true)
			or string_find(low, "knight", 1, true)
			or string_find(low, "elder", 1, true)
			or string_find(low, "invoker", 1, true) then
			tier = "A_meta_stat"
		end
	end
	S.suffixTierCache[sid] = tier
	return tier
end

function H.computeSellOddsPct(calScore)
	if calScore >= 80 then return 60 end
	if calScore >= 70 then return 54 end
	if calScore >= 50 then return 50 end
	if calScore >= 30 then return 33 end
	return 27
end

function H.computeCalibratedDemand(activeCount, quality, buyCopper, vendorSell, slotKey, bracketKey, suffixTier, effLv)
	local tc = C.T_COMP
	local cnt = activeCount or 1
	local compPts
	if cnt <= 1 then
		compPts = tc.solo
	elseif cnt <= 3 then
		compPts = tc.thin2_3
	elseif cnt <= 6 then
		compPts = tc.mod4_6
	else
		compPts = tc.crowded7
	end
	local qPts = C.T_Q[quality or 2] or 0
	local ta = C.T_ATV
	local atvPts
	if not vendorSell or vendorSell <= 0 then
		atvPts = ta.novend
	else
		local ratio = (buyCopper or 0) / vendorSell
		if ratio < 1.5 then
			atvPts = ta.lt1_5
		elseif ratio < 3.0 then
			atvPts = ta.r1_5_3
		elseif ratio < 6.0 then
			atvPts = ta.r3_6
		elseif ratio < 15.0 then
			atvPts = ta.r6_15
		elseif ratio < 50.0 then
			atvPts = ta.r15_50
		else
			atvPts = ta.r50p
		end
	end
	local slotPts = C.T_SLOT[slotKey] or 0
	local brkPts = C.T_BRK[bracketKey] or 0
	local sufPts = C.T_SUF[suffixTier] or 0
	local twinkPts = (effLv and C.TWINK_LEVELS[effLv]) and 2 or 0
	local score = 50 + compPts + qPts + atvPts + slotPts + brkPts + sufPts + twinkPts
	if score < 0 then
		score = 0
	elseif score > 100 then
		score = 100
	end
	return score, H.computeSellOddsPct(score)
end

function H.isPersonalEquipRow(row)
	if type(row) ~= "table" then return false end
	local typ = row.type
	if not typ or not C.PERSONAL_EVENT_TYPES[typ] then return false end
	local id = row.itemID
	return type(id) == "number" and id > 0
end

function H.hashOwnCounts(ownCounts)
	if not ownCounts then return "0" end
	local n = 0
	local sum = 0
	local bp = ownCounts.byPersonalKey
	if bp then
		for k, v in pairs(bp) do
			n = n + 1
			sum = (sum * 31 + #k + (v or 0)) % 2147483647
		end
	end
	local bi = ownCounts.byItemIDUnattributed
	if bi then
		for id, v in pairs(bi) do
			n = n + 1
			sum = (sum * 31 + (type(id) == "number" and id or 0) + (v or 0)) % 2147483647
		end
	end
	return tostring(n) .. ":" .. tostring(sum)
end

function H.hashUndercutMap(ucMap)
	if not ucMap or ucMap == C.EMPTY_TABLE then return "0" end
	local n = 0
	local sum = 0
	for k, v in pairs(ucMap) do
		n = n + 1
		local h = (type(k) == "string") and #k or 0
		if type(v) == "table" then
			h = h + (type(v.minCompetitor) == "number" and v.minCompetitor or 0)
			h = h + (type(v.myPrice) == "number" and v.myPrice or 0)
		end
		sum = (sum * 31 + h) % 2147483647
	end
	return tostring(n) .. ":" .. tostring(sum)
end

function H.hashListOverrides(ovMap)
	if not ovMap or ovMap == C.EMPTY_TABLE then return "0" end
	local n = 0
	local sum = 0
	for k, v in pairs(ovMap) do
		if v ~= nil then
			n = n + 1
			local h = (type(k) == "string") and #k or 0
			local vb = (v == "good" and 1) or (v == "bad" and 2) or (v == "unbanned" and 3) or 4
			sum = (sum * 31 + h * 7 + vb) % 2147483647
		end
	end
	return tostring(n) .. ":" .. tostring(sum)
end

function H.resolveHbPrior(peers, bracket, cat)
	if not peers then return nil end
	local hb1 = peers.hbL1
	if hb1 and bracket and cat then
		local v = hb1[bracket .. "|" .. cat]
		if v and v > 0 then return v end
	end
	local hb2 = peers.hbL2
	if hb2 and bracket then
		local v = hb2[bracket]
		if v and v > 0 then return v end
	end
	local g = peers.hbGlobal
	if g and g > 0 then return g end
	return nil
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
	local fn = ad and ad.GetSuffixName or nil
	if type(fn) ~= "function" then
		return nil
	end
	local adLoaded = (type(ad.IsLoaded) == "function" and ad.IsLoaded() == true) or false
	if S.suffixNameAdFn ~= fn or S.suffixNameAdLoaded ~= adLoaded then
		S.suffixNameCache = {}
		S.suffixNameAdFn = fn
		S.suffixNameAdLoaded = adLoaded
	end
	local cached = S.suffixNameCache[sid]
	if cached ~= nil then
		return cached or nil
	end
	local ok, raw = pcall(fn, sid)
	local nm = ok and H.safeStr(raw) or nil
	if nm then
		nm = H.trim(nm)
		if nm ~= "" then
			S.suffixNameCache[sid] = nm
			return nm
		end
	end
	S.suffixNameCache[sid] = false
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
	if S.baseNameAdLoaded ~= (adLoaded == true) then
		S.baseNameCache = {}
		S.baseNameAdLoaded = (adLoaded == true)
	end
	local cached = S.baseNameCache[itemID]
	if cached ~= nil then
		return cached ~= false and cached or nil
	end
	local bc = H.getBoECatalog()
	if bc and type(bc.IsLoaded) == "function" and bc.IsLoaded() and type(bc.GetItemIfLoaded) == "function" then
		local bRec = bc.GetItemIfLoaded(itemID)
		local bnm = (type(bRec) == "table") and H.safeStr(bRec.name) or nil
		if bnm and bnm ~= "" then
			S.baseNameCache[itemID] = bnm
			return bnm
		end
	end
	if adLoaded and ad and type(ad.GetItem) == "function" then
		local rec = ad.GetItem(itemID)
		local nm = (type(rec) == "table") and H.safeStr(rec.name) or nil
		if nm and nm ~= "" then
			S.baseNameCache[itemID] = nm
			return nm
		end
	end
	local an = H.safeTbl(ns.Analytics)
	local model = an and H.safeTbl(an.Model) or nil
	if model and type(model.ItemName) == "function" then
		local ok, nm = pcall(model.ItemName, itemID)
		local s = ok and H.safeStr(nm) or nil
		if s and s ~= "" and not string_match(s, "^Item #%d+$") then
			S.baseNameCache[itemID] = s
			return s
		end
	end
	S.baseNameCache[itemID] = false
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
	local hasIterPE = (storeReady and type(store.IterPersonalEquip) == "function")
	if storeReady and (hasIterPE or type(store.IterDays) == "function") then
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
	local cb = function(day, rows)
		local evs, eids = H.scanPersonalDayIntoEvents(day, rows, econ, store)
		cache.dayEvents[day] = evs
		cache.dayEids[day] = eids
	end
	if type(store.IterPersonalEquip) == "function" then
		store.IterPersonalEquip(targetDay, targetDay, cb, H.isPersonalEquipRow)
	else
		store.IterDays(targetDay, targetDay, cb)
	end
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

function H.recomputeDatasetListAndReadyKPIs(ds, gateOpts, fastOpts)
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
	local usePosOnly = (fastOpts ~= nil and fastOpts.posOnly == true and ds.posGrossRows ~= nil)
	local updateOversupplied = (fastOpts == nil or fastOpts.maxStockChanged ~= false)
	local recountInvariants = (fastOpts == nil or fastOpts.recountInvariants == true
		or ds.trapCount == nil or ds.depositUnknownCount == nil
		or ds.compCappedCount == nil or ds.goodListCount == nil
		or ds.badListCount == nil or ds.oversuppliedCount == nil)
	local readyFlips, goldPotential = 0, 0
	if usePosOnly and not updateOversupplied and not recountInvariants then
		local pRows = ds.posGrossRows
		for i = 1, #pRows do
			local row = pRows[i]
			if row then
				local ready = H.rowPassesReadyGate(row, gate)
				row.isReadyFlip = ready
				if ready then
					readyFlips = readyFlips + 1
					goldPotential = goldPotential + H.rowGoldPotential(row)
				end
			end
		end
		ds.readyFlips = readyFlips
		ds.goldPotential = goldPotential
		return
	end
	local goodCnt, badCnt, overCnt, trapCnt, unknownCnt, compCnt = 0, 0, 0, 0, 0, 0
	local rows = ds.rows
	for i = 1, #rows do
		local row = rows[i]
		if row then
			if updateOversupplied then
				local ov = H.isRowOversupplied(row, maxStock)
				row.isOversupplied = ov
				if ov then overCnt = overCnt + 1 end
			end
			local ready = H.rowPassesReadyGate(row, gate)
			row.isReadyFlip = ready
			if recountInvariants then
				if row.isDepositTrap or row.depositUnknown then trapCnt = trapCnt + 1 end
				if row.depositUnknown then unknownCnt = unknownCnt + 1 end
				if row.isCompCapped then compCnt = compCnt + 1 end
				if row.listStatus == "good" then
					goodCnt = goodCnt + 1
				elseif row.listStatus == "bad" then
					badCnt = badCnt + 1
				end
			end
			if ready then
				readyFlips = readyFlips + 1
				goldPotential = goldPotential + H.rowGoldPotential(row)
			end
		end
	end
	if recountInvariants then
		ds.trapCount = trapCnt
		ds.depositUnknownCount = unknownCnt
		ds.compCappedCount = compCnt
		ds.goodListCount = goodCnt
		ds.badListCount = badCnt
	end
	if updateOversupplied then
		ds.oversuppliedCount = overCnt
	end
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
		local oldKey = S.datasetCache.cacheKey
		if type(oldKey) == "string" then
			local listHash = H.hashListOverrides(map)
			S.datasetCache.cacheKey = string_match(oldKey, "^(.-)|L:[^|]*$") and (string_match(oldKey, "^(.-)|L:[^|]*$") .. "|L:" .. tostring(S.listRev) .. ":" .. listHash) or oldKey
		end
	else
		S.datasetCache = nil
	end
	return true, stVal
end

EFE.SetRowListStatus = EFE.SetListStatus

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
		hbL1 = {},
		hbL2 = {},
		hbGlobal = nil,
	}
	local rows = H.safeTbl(peerRows)
	if not rows then return out end

	local c1Vals, c1T12 = {}, {}
	local c2Vals, c2T12 = {}, {}
	local hb1LogSum, hb1Cnt = {}, {}
	local hb2LogSum, hb2Cnt = {}, {}
	local hbGLogSum, hbGCnt = 0, 0
	local mlog = math.log
	local mexp = math.exp

	for i = 1, #rows do
		local r = H.safeTbl(rows[i])
		if r then
			local sufName = H.safeStr(r.canonicalSuffixName) or H.safeStr(r.suffixName)
			local bracket = H.safeStr(r.levelBracket) or H.safeStr(r.bracket) or H.safeStr(r.bracketKey)
			local cat = H.safeStr(r.category) or H.safeStr(r.cat)
			local anchor = H.safeNum(r.baseAnchorCopper) or H.safeNum(r.baseAnchor) or 0
			local tier = H.safeNum(r.priceTier)
			local peerPrice = nil
			local isT12 = false
			if tier and tier <= 2 then
				local p = H.safeNum(r.fairClearPrice) or H.safeNum(r.avgSellCopper)
				if p and p > 0 then
					peerPrice = p
					isT12 = true
				end
			elseif tier == nil then
				local explicitAvg = H.safeNum(r.fairClearPrice) or H.safeNum(r.avgSellCopper)
				if explicitAvg and explicitAvg > 0 then
					peerPrice = explicitAvg
					isT12 = true
				end
			end
			if not peerPrice then
				local cnt = H.safeNum(r.liveCount) or H.safeNum(r.activeCount) or H.safeNum(r.count) or 0
				if cnt >= 2 then
					local medC = H.safeNum(r.liveMedC) or H.safeNum(r.medC) or 0
					local secC = H.safeNum(r.liveSecondC) or H.safeNum(r.secondC) or 0
					if medC > 0 then
						peerPrice = medC
					elseif secC > 0 then
						peerPrice = secC
					end
				end
			end

			-- Accumulate hierarchical cohort priors (hbL1, hbL2, hbGlobal) from T1/T2 + clean multi-listing peers
			if peerPrice and peerPrice > 0 then
				local minValid = math_max(100, (H.safeNum(r.vendorSell) or 0) * 1.15)
				if peerPrice > minValid then
					local lp = mlog(peerPrice)
					hbGLogSum = hbGLogSum + lp
					hbGCnt = hbGCnt + 1
					if bracket and bracket ~= "" then
						hb2LogSum[bracket] = (hb2LogSum[bracket] or 0) + lp
						hb2Cnt[bracket] = (hb2Cnt[bracket] or 0) + 1
						if cat and cat ~= "" then
							local hk = bracket .. "|" .. cat
							hb1LogSum[hk] = (hb1LogSum[hk] or 0) + lp
							hb1Cnt[hk] = (hb1Cnt[hk] or 0) + 1
						end
					end
				end
			end

			-- Clean-clear peer multiplier ratios (only T1/T2 or multi-listing with liveMedC > 0 or liveSecondC > 0)
			if peerPrice and peerPrice > 0 and sufName and sufName ~= "" and bracket and bracket ~= "" and anchor > 0 then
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

	for hk, cnt in pairs(hb1Cnt) do
		if cnt >= 3 then
			out.hbL1[hk] = math_floor(mexp(hb1LogSum[hk] / cnt) + 0.5)
		end
	end
	for bk, cnt in pairs(hb2Cnt) do
		if cnt >= 3 then
			out.hbL2[bk] = math_floor(mexp(hb2LogSum[bk] / cnt) + 0.5)
		end
	end
	if hbGCnt >= 3 then
		out.hbGlobal = math_floor(mexp(hbGLogSum / hbGCnt) + 0.5)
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
			lines[#lines + 1] = string_format("Live Wall Clamp: 97%% of 2nd ask %s -> %s (%d listed)",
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
			lines[#lines + 1] = string_format("Live Wall Clamp: 97%% of 2nd ask %s -> %s (%d listed)",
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
				lines[#lines + 1] = string_format("Live Wall Clamp: 97%% of 2nd ask %s -> %s (%d listed)",
					H.formatCopperShort(info.liveSecondC), H.formatCopperShort(info.wallCap), info.liveCount or 0)
			else
				lines[#lines + 1] = string_format("Browse Wall Cap: 125%% of min ask %s -> %s (%d listed)",
					H.formatCopperShort(info.buyCopper or 0), H.formatCopperShort(info.wallCap), info.liveCount or 0)
			end
		end
	else
		local testTarget = info.testTargetCopper or info.targetEvalPrice or 0
		local fairClear = info.fairClearPrice or testTarget
		local bracketCeil = info.bracketCeiling or testTarget
		lines = {
			"Tier 4: No Signal (Manual)",
			string_format("Cohort Fair Prior: %s (target %s, cap %s)",
				H.formatCopperShort(fairClear), H.formatCopperShort(testTarget), H.formatCopperShort(bracketCeil)),
			string_format("Stop-Loss Plan: max %dh / %d relists, dep budget %s",
				C.STOP_LOSS_HOURS, info.maxRelists or 0, H.formatCopperShort(info.depositBudget or 0)),
		}
	end
	if info.isCompCapped == true and info.compCeilingCopper then
		lines[#lines + 1] = string_format(
			"Safe Exit Cap: 95%% of %s (%s) -> %s",
			info.compCeilingSubName or "Comp",
			H.formatCopperShort(info.compCeilingAsk or 0),
			H.formatCopperShort(info.compCeilingCopper)
		)
	end
	return lines
end

function EFE.BuildRowLink(row)
	if not row then return nil end
	local existing = row.link
	if type(existing) == "string" and existing ~= "" then
		return existing
	end
	local iid = row.itemID
	if not iid then return nil end
	local ad = H.safeTbl(ns.ArmoryData)
	local lnk = (ad and type(ad.BuildLink) == "function")
		and ad.BuildLink(iid, row.itemLevel or 0, row.suffixID or 0)
		or ("item:" .. tostring(iid))
	row.link = lnk
	return lnk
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

	-- Extract daily representative asks from variant history (zero-alloc stride-6 flat cache preferred)
	local histDays, histMed, maxDailyCount
	if cachedSummary then
		histDays = cachedSummary.histDays or 0
		histMed = cachedSummary.histMed
		maxDailyCount = cachedSummary.maxDailyCount or 0
	elseif type(vc.histFlat) == "table" and (vc.histFlatCount or 0) > 0 then
		local flat = vc.histFlat
		local fcnt = vc.histFlatCount
		local dailyVals = S.hierTmp
		local nd = 0
		maxDailyCount = 0
		for i = 1, fcnt do
			local base = (i - 1) * 6
			local dMin = flat[base + 2] or 0
			local dMed = flat[base + 3] or 0
			local dc = flat[base + 5] or 0
			local dFlg = flat[base + 6] or 0
			local dHasDepth = (dFlg % 2 == 1)
			local repAsk = (dHasDepth and dMed > 0) and dMed or dMin
			if repAsk > 0 then
				nd = nd + 1
				dailyVals[nd] = repAsk
			end
			if dc > maxDailyCount then
				maxDailyCount = dc
			end
		end
		for j = nd + 1, #dailyVals do dailyVals[j] = nil end
		histDays = nd
		if histDays == 0 and liveCount > maxDailyCount then
			maxDailyCount = liveCount
		end
		histMed = (nd > 0) and H.trimmedMedianInt(dailyVals, true) or nil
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

	local dep24h = nil
	local vendorSell = H.safeNum(vc.vendorSell)
	if vendorSell ~= nil then
		local isNeutral = (vc.isNeutral == true)
		local rate24 = isNeutral and 25 or 5
		dep24h = math_max(C.MIN_DEPOSIT_COPPER, math_floor(vendorSell * rate24 * 24 / 200))
	end

	-- Tier 1: Personal Realized (21d) + live regime-shift shrinkage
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
		local wallClamped = false
		local wallCap = nil
		if liveCount >= 2 and liveSecondC > 0 and liveSecondC < rawSell * 0.70 then
			wallCap = math_floor(liveSecondC * C.WALL_CLAMP_MULT)
			rawSell = 0.35 * rawSell + 0.65 * wallCap
			wallClamped = true
		end
		local baseTarget = math_floor(rawSell)
		local fairClear = baseTarget
		local wallMinRatio = (pSold >= 2) and 0.70 or 0.55
		if liveCount >= 3 and liveSecondC > 0 and liveSecondC >= rawSell * wallMinRatio then
			local wCap = math_floor(liveSecondC * C.WALL_CLAMP_MULT)
			if wCap < fairClear then
				fairClear = wCap
				wallCap = wCap
				wallClamped = true
			end
		elseif wallCap and wallCap < fairClear then
			fairClear = wallCap
		end
		local confGrade = (pSold >= 2 and histDays >= 3) and "A" or "B"
		local maxRelists, depBudget = H.computeStopLossBudget(fairClear, buyCopper, depPerRelist, ahCutRate)
		local res1 = optTbl and optTbl._out or {}
		res1.priceTier = 1
		res1.priceTierLabel = "Personal Realized"
		res1.priceTierBadge = "T1"
		res1.confGrade = confGrade
		res1.fairClearPrice = fairClear
		res1.avgSellCopper = fairClear
		res1.baseTarget = baseTarget
		res1.testTargetCopper = nil
		res1.maxRelists = maxRelists
		res1.depositBudget = depBudget
		res1.singleSellerAsk = false
		res1.wallClamped = wallClamped
		res1.wallCap = wallCap
		res1.histDays = histDays
		res1.histMed = histMed
		res1.maxDailyCount = maxDailyCount
		res1.personalSoldCount = pSold
		res1.personalMedianGross = pMed
		res1.liveSecondC = liveSecondC
		res1.liveCount = liveCount
		res1.peerCohort = nil
		res1.tooltipLines = (not skipTooltip) and H.buildTierTooltipLines(res1) or nil
		return res1
	end

	-- Tier 2: Variant Ask History (0.85 multi-seller / 0.75 single-seller, 0.97 wall cap, 0.93 dep24h trim)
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
		local fairClear = baseTarget
		local wallClamped = false
		local wallCap = nil
		if liveCount >= 2 and liveSecondC > 0 then
			wallCap = math_floor(liveSecondC * C.WALL_CLAMP_MULT)
			if wallCap < fairClear then
				fairClear = wallCap
				wallClamped = true
			end
		end
		if dep24h and dep24h > 0 and fairClear > 0 then
			local estGross = math_floor(fairClear * (1 - ahCutRate)) - buyCopper
			if estGross > 0 and dep24h > 0.15 * estGross then
				fairClear = math_floor(fairClear * 0.93)
			end
		end
		local confGrade = (histDays >= 3 and maxDailyCount >= 2) and "B" or "C"
		local maxRelists, depBudget = H.computeStopLossBudget(fairClear, buyCopper, depPerRelist, ahCutRate)
		local res2 = optTbl and optTbl._out or {}
		res2.priceTier = 2
		res2.priceTierLabel = "Variant Ask History"
		res2.priceTierBadge = "T2"
		res2.confGrade = confGrade
		res2.fairClearPrice = fairClear
		res2.avgSellCopper = fairClear
		res2.baseTarget = baseTarget
		res2.testTargetCopper = nil
		res2.maxRelists = maxRelists
		res2.depositBudget = depBudget
		res2.singleSellerAsk = singleSellerAsk
		res2.wallClamped = wallClamped
		res2.wallCap = wallCap
		res2.histDays = histDays
		res2.histMed = histMed
		res2.rawAsk = rawAsk
		res2.maxDailyCount = maxDailyCount
		res2.liveSecondC = liveSecondC
		res2.liveMinC = liveMinC
		res2.liveMedC = liveMedC
		res2.liveCount = liveCount
		res2.peerCohort = nil
		res2.tooltipLines = (not skipTooltip) and H.buildTierTooltipLines(res2) or nil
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

	-- Tier 3: Clean-Clear Suffix Peer Multiplier blended with hierarchical prior hbPrior
	local hbPrior = H.resolveHbPrior(peers, bracket, cat)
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
			local peerEst = baseAnchor * peerRec.mult * haircut
			local blended = (hbPrior and hbPrior > 0) and (0.55 * peerEst + 0.45 * hbPrior) or peerEst
			local baseTarget = math_floor(blended)
			local fairClear = baseTarget
			local wallClamped = false
			local wallCap = nil
			if liveCount >= 2 and liveSecondC > 0 then
				wallCap = math_floor(liveSecondC * C.WALL_CLAMP_MULT)
				if wallCap < fairClear then
					fairClear = wallCap
					wallClamped = true
				end
			elseif (vc.hasDepth ~= true) and liveSecondC == 0 and liveCount >= 3 and buyCopper >= baseAnchor * 1.15 then
				wallCap = math_floor(buyCopper * 1.25)
				if wallCap < fairClear then
					fairClear = wallCap
					wallClamped = true
				end
			end
			local maxRelists, depBudget = H.computeStopLossBudget(fairClear, buyCopper, depPerRelist, ahCutRate)
			local peerTag = peerRec.isColdStart and "Peer Estimate" or "Suffix Peer Multiplier"
			local res3 = optTbl and optTbl._out or {}
			res3.priceTier = 3
			res3.priceTierLabel = "Suffix Peer Multiplier"
			res3.priceTierBadge = "T3"
			res3.confGrade = "C"
			res3.fairClearPrice = fairClear
			res3.avgSellCopper = fairClear
			res3.baseTarget = baseTarget
			res3.testTargetCopper = nil
			res3.maxRelists = maxRelists
			res3.depositBudget = depBudget
			res3.singleSellerAsk = false
			res3.wallClamped = wallClamped
			res3.wallCap = wallCap
			res3.histDays = histDays
			res3.histMed = histMed
			res3.maxDailyCount = maxDailyCount
			res3.peerCohort = peerCohort
			res3.peerCount = peerRec.count
			res3.peerMult = peerRec.mult
			res3.peerHaircut = haircut
			res3.peerColdStart = (peerRec.isColdStart == true)
			res3.peerLabel = peerTag
			res3.baseAnchorCopper = baseAnchor
			res3.buyCopper = buyCopper
			res3.liveSecondC = liveSecondC
			res3.liveCount = liveCount
			res3.tooltipLines = (not skipTooltip) and H.buildTierTooltipLines(res3) or nil
			return res3
		end
	end

	-- Tier 4: No Signal (Manual) - Kill cost-plus inflation!
	local p75 = p75Map and H.safeNum(p75Map[bracket]) or nil
	local bracketCeiling = p75 and math_floor(p75) or buyCopper
	local fairClear
	if hbPrior and hbPrior > 0 then
		fairClear = hbPrior
	elseif liveSecondC > 0 then
		fairClear = math_floor(liveSecondC * C.WALL_CLAMP_MULT)
	else
		fairClear = buyCopper
	end
	local wallClamped = false
	local wallCap = nil
	if liveSecondC > 0 then
		wallCap = math_floor(liveSecondC * C.WALL_CLAMP_MULT)
		if wallCap < fairClear then
			fairClear = wallCap
			wallClamped = true
		end
	end
	local depForTarget = (depPerRelist and depPerRelist > 0) and depPerRelist or C.MIN_DEPOSIT_COPPER
	local testTargetCopper = (bracketCeiling > 0) and math_min(fairClear, bracketCeiling) or fairClear
	local maxRelists, depositBudget = H.computeStopLossBudget(testTargetCopper, buyCopper, depForTarget, ahCutRate)

	local res4 = optTbl and optTbl._out or {}
	res4.priceTier = 4
	res4.priceTierLabel = "No Signal (Manual)"
	res4.priceTierBadge = "T4"
	res4.confGrade = "D"
	res4.fairClearPrice = fairClear
	res4.avgSellCopper = nil
	res4.baseTarget = testTargetCopper
	res4.testTargetCopper = testTargetCopper
	res4.bracketCeiling = bracketCeiling
	res4.rawTarget = fairClear
	res4.maxRelists = maxRelists
	res4.depositBudget = depositBudget
	res4.singleSellerAsk = false
	res4.wallClamped = wallClamped
	res4.wallCap = wallCap
	res4.histDays = histDays
	res4.histMed = histMed
	res4.maxDailyCount = maxDailyCount
	res4.peerCohort = nil
	res4.tooltipLines = (not skipTooltip) and H.buildTierTooltipLines(res4) or nil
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

function H.computeExpectedRelists(calDemandScore, salesPerDay, personalRec)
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
	local s = H.safeNum(calDemandScore) or 50
	local baseRel
	if s >= 90 then
		baseRel = 1.04
	elseif s >= 80 then
		baseRel = 1.08
	elseif s >= 70 then
		baseRel = 1.11
	elseif s >= 60 then
		baseRel = 1.21
	elseif s >= 50 then
		baseRel = 1.35
	elseif s >= 40 then
		baseRel = 1.67
	elseif s >= 30 then
		baseRel = 1.76
	else
		baseRel = 2.16
	end
	return H.clamp(baseRel, 1.0, 12.0), "model"
end

function H.computeDepositMetricsInto(out, vendorSell, buyCopper, targetPrice, durationHours, expRelists, isNeutral, expRelistsSource, personalRec, cachedDepositFn)
	local buyC = (buyCopper and buyCopper > 0) and math_floor(buyCopper) or 0
	local targetC = (targetPrice and targetPrice > 0) and math_floor(targetPrice) or 0
	local hours = (durationHours == 2 or durationHours == 8 or durationHours == 24) and durationHours or C.DEFAULTS.durationHours
	local relists = (expRelists and expRelists > 0) and expRelists or 1.0
	local relSource = (type(expRelistsSource) == "string" and expRelistsSource ~= "") and expRelistsSource or "model"
	local expFailedRelists = (relSource == "model")
		and math_max(0.25, relists - 1.0)
		or math_max(0.0, relists - 1.0)
	local neutral = (isNeutral == true)
	local ahCutRate = neutral and C.DEFAULT_NEUTRAL_CUT or C.DEFAULT_FACTION_CUT
	local grossMargin = math_floor(targetC * (1 - ahCutRate)) - buyC

	if vendorSell == nil then
		out.vendorSell = nil
		out.depPerRelist = nil
		out.expRelists = relists
		out.expFailedRelists = expFailedRelists
		out.expDepositBurn = nil
		out.grossMargin = grossMargin
		out.netProfit = nil
		out.roiPct = nil
		out.dmr = nil
		out.dmr8h = nil
		out.isDmrCaution = false
		out.isDmrSevere = false
		out.needsShortDuration = false
		out.isDepositTrap = true
		out.depositUnknown = true
		out.depositBonus = 0
		out.ahCutRate = ahCutRate
		out.isNeutral = neutral
		out.durationHours = hours
		out.suggest2hHint = false
		out.hint2hText = nil
		out.dmr2h = nil
		out.netProfit2h = nil
		out.expDepositBurn2h = nil
		out.dep2h = nil
		return out
	end

	local vs = math_floor(vendorSell)
	local rate = neutral and 25 or 5
	local depPerRelist
	if cachedDepositFn then
		local dep = cachedDepositFn(vs, 1, hours, neutral)
		depPerRelist = (type(dep) == "number" and dep > C.MIN_DEPOSIT_COPPER) and math_floor(dep + 0.5) or C.MIN_DEPOSIT_COPPER
	else
		local rawD = math_floor(vs * rate * hours / 200)
		depPerRelist = (rawD > C.MIN_DEPOSIT_COPPER) and rawD or C.MIN_DEPOSIT_COPPER
	end
	local expDepositBurn = math_floor(depPerRelist * expFailedRelists)
	local netProfit = grossMargin - expDepositBurn
	local roiPct = (buyC > 0) and (netProfit / buyC * 100) or 0
	local dmr, dmr8h, isDepositTrap, isDmrCaution, isDmrSevere, needsShortDuration, depositBonus
	local trapThresh = C.DEFAULTS.dmrTrapThreshold
	if grossMargin <= 0 then
		dmr = nil
		dmr8h = nil
		isDepositTrap = false
		isDmrCaution = false
		isDmrSevere = false
		needsShortDuration = false
		depositBonus = 0
	else
		dmr = expDepositBurn / grossMargin
		if hours == 8 then
			dmr8h = dmr
		else
			local raw8 = math_floor(vs * rate * 8 / 200)
			local dep8 = (raw8 > C.MIN_DEPOSIT_COPPER) and raw8 or C.MIN_DEPOSIT_COPPER
			dmr8h = math_floor(dep8 * expFailedRelists) / grossMargin
		end
		isDmrCaution = (dmr > C.DMR_CAUTION_THRESHOLD and dmr <= C.DMR_SEVERE_THRESHOLD)
		isDmrSevere = (dmr > C.DMR_SEVERE_THRESHOLD)
		needsShortDuration = (dmr8h ~= nil and dmr8h > C.DMR_CAUTION_THRESHOLD)
		isDepositTrap = (dmr > trapThresh)
			or (expFailedRelists > 0 and depPerRelist > C.MIN_DEPOSIT_COPPER and depPerRelist > grossMargin * 0.25)
		if dmr <= 0.10 then
			depositBonus = 10
		elseif dmr >= 0.35 then
			depositBonus = 0
		else
			depositBonus = math_floor((0.35 - dmr) / 0.25 * 10 + 0.5)
		end
	end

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
		local raw2 = math_floor(vs * rate * 2 / 200)
		dep2h = (raw2 > C.MIN_DEPOSIT_COPPER) and raw2 or C.MIN_DEPOSIT_COPPER
		local expFailed2h = passiveFailed * (hours / 2) + activeFailed
		expDepositBurn2h = math_floor(dep2h * expFailed2h)
		netProfit2h = grossMargin - expDepositBurn2h
		dmr2h = expDepositBurn2h / grossMargin
		local trap2h = (dmr2h > trapThresh)
			or (expFailed2h > 0 and dep2h > C.MIN_DEPOSIT_COPPER and dep2h > grossMargin * 0.25)
		if (not trap2h) and dmr2h <= trapThresh and netProfit2h > 0
			and (expDepositBurn2h < expDepositBurn or (depPerRelist > grossMargin * 0.25 and dep2h <= grossMargin * 0.25)) then
			suggest2hHint = true
			hint2hText = string_format("Tip: Switch to 2h duration (dep %s, DMR %.0f%%, Net %s)",
				H.formatCopperShort(dep2h), dmr2h * 100, H.formatCopperShort(netProfit2h))
		end
	end

	out.vendorSell = vs
	out.depPerRelist = depPerRelist
	out.expRelists = relists
	out.expFailedRelists = expFailedRelists
	out.expDepositBurn = expDepositBurn
	out.grossMargin = grossMargin
	out.netProfit = netProfit
	out.roiPct = roiPct
	out.dmr = dmr
	out.dmr8h = dmr8h
	out.isDmrCaution = isDmrCaution
	out.isDmrSevere = isDmrSevere
	out.needsShortDuration = needsShortDuration
	out.isDepositTrap = isDepositTrap
	out.depositUnknown = false
	out.depositBonus = depositBonus
	out.ahCutRate = ahCutRate
	out.isNeutral = neutral
	out.durationHours = hours
	out.suggest2hHint = suggest2hHint
	out.hint2hText = hint2hText
	out.dmr2h = dmr2h
	out.netProfit2h = netProfit2h
	out.expDepositBurn2h = expDepositBurn2h
	out.dep2h = dep2h
	return out
end

function EFE.ComputeDepositMetrics(vendorSell, buyCopper, targetPrice, durationHours, expRelists, isNeutral, expRelistsSource, personalRec)
	local vs = H.safeNum(vendorSell)
	local buyC = math_max(0, math_floor(H.safeNum(buyCopper) or 0))
	local targetC = math_max(0, math_floor(H.safeNum(targetPrice) or 0))
	local hours = H.normalizeDuration(durationHours)
	local out = {}
	H.computeDepositMetricsInto(out, vs, buyC, targetC, hours, H.safeNum(expRelists), isNeutral, H.safeStr(expRelistsSource), personalRec, nil)
	local se = H.safeTbl(ns.SniperEngine)
	local neutral = (isNeutral == true)
	local ahCutRate = neutral
		and ((se and H.safeNum(se.NEUTRAL_AH_CUT)) or C.DEFAULT_NEUTRAL_CUT)
		or ((se and H.safeNum(se.FACTION_AH_CUT)) or C.DEFAULT_FACTION_CUT)
	if ahCutRate ~= out.ahCutRate then
		out.ahCutRate = ahCutRate
		out.grossMargin = math_floor(targetC * (1 - ahCutRate)) - buyC
		if not out.depositUnknown then
			out.netProfit = out.grossMargin - out.expDepositBurn
			out.roiPct = (buyC > 0) and (out.netProfit / buyC * 100) or 0
			if out.grossMargin > 0 then
				out.dmr = out.expDepositBurn / out.grossMargin
				out.isDmrCaution = (out.dmr > C.DMR_CAUTION_THRESHOLD and out.dmr <= C.DMR_SEVERE_THRESHOLD)
				out.isDmrSevere = (out.dmr > C.DMR_SEVERE_THRESHOLD)
				out.isDepositTrap = (out.dmr > C.DEFAULTS.dmrTrapThreshold)
					or (out.expFailedRelists > 0 and out.depPerRelist > C.MIN_DEPOSIT_COPPER and out.depPerRelist > out.grossMargin * 0.25)
			else
				out.dmr = nil
				out.isDepositTrap = false
			end
		end
	end
	if vs ~= nil then
		local depExact = H.computeForeverDeposit(math_floor(vs), 1, hours, neutral)
		if depExact ~= out.depPerRelist then
			out.depPerRelist = depExact
			out.expDepositBurn = math_floor(depExact * out.expFailedRelists)
			out.netProfit = out.grossMargin - out.expDepositBurn
			out.roiPct = (buyC > 0) and (out.netProfit / buyC * 100) or 0
			if out.grossMargin > 0 then
				out.dmr = out.expDepositBurn / out.grossMargin
				out.isDmrCaution = (out.dmr > C.DMR_CAUTION_THRESHOLD and out.dmr <= C.DMR_SEVERE_THRESHOLD)
				out.isDmrSevere = (out.dmr > C.DMR_SEVERE_THRESHOLD)
				out.isDepositTrap = (out.dmr > C.DEFAULTS.dmrTrapThreshold)
					or (out.expFailedRelists > 0 and depExact > C.MIN_DEPOSIT_COPPER and depExact > out.grossMargin * 0.25)
			end
		end
	end
	return out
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

function H.addCompBucketCandidate(bySlotLv, sub, ownCounts)
	local sd = sub and sub._staticDemand
	if not (sub and sub.isLive == true and (sub.quality or 0) >= 2
		and sub.compSlot and sd and (sd.classMask or 0) > 0) then
		return
	end
	local buyC = sub.buyCopper or 0
	local minValid = math_max(100, (sub.vendorSell or 0) * 1.15)
	if buyC <= minValid then return end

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
	if ownQty > 0 and compLiveCount <= 0 then return end

	local secC = sub.liveSecondC or 0
	-- Fat-finger guard: when >= 2 listed and min < 45% of 2nd ask, use 2nd ask
	local effAsk = (compLiveCount >= 2 and secC > 0 and buyC < secC * 0.45) and secC or buyC
	local hasDepthCred = ((sub.hasDepth == true) or (sub.hasLadder == true)) and compLiveCount >= 2 and secC > 0
	local units = hasDepthCred and 2 or 1

	local effLv = sub.effLv or 1
	if effLv < 1 then
		effLv = 1
	elseif effLv > 60 then
		effLv = 60
	end
	local lvBin = math_floor((effLv - 1) / 5) + 1 -- 5-level bins: 1..12
	local slotTbl = bySlotLv[sub.compSlot]
	if not slotTbl then
		slotTbl = {}
		bySlotLv[sub.compSlot] = slotTbl
	end
	local list = slotTbl[lvBin]
	if not list then
		list = {}
		slotTbl[lvBin] = list
	end
	local rec = sub.itemRec
	local protFlag = ((rec and (rec.setID or 0) > 0) or (rec and type(rec.useText) == "string" and rec.useText ~= "")) and 1 or 0
	local aRank = C.ARMOR_RANK[sub.category] or 0
	-- Flat numeric tuple: {effAsk, units, effLv, classMask, classID, subClassID, armorRank, quality, protFlag, cand, sPowers}
	list[#list + 1] = {
		effAsk,
		units,
		effLv,
		sd.classMask or 0,
		sub.classID or 0,
		sub.subClassID or 0,
		aRank,
		sub.quality or 0,
		protFlag,
		sub,
		sd.schoolPowers,
	}
end

function H.compTupleLess(a, b)
	local ea, eb = a[1], b[1]
	if ea ~= eb then return ea < eb end
	return (a[10].variantKey or "") < (b[10].variantKey or "")
end

function H.buildCompBuckets(candidates, ownCounts)
	local ae = H.safeTbl(ns.ArmoryEngine)
	local aeConst = ae and H.safeTbl(ae.CONST) or nil
	local wSubsMap = (aeConst and H.safeTbl(aeConst.CLASS_WEAPON_SUBS)) or C.CLASS_WEAPON_SUBS
	local bySlotLv = {}
	for i = 1, #candidates do
		H.addCompBucketCandidate(bySlotLv, candidates[i], ownCounts)
	end
	local sortFn = H.compTupleLess
	for _, slotTbl in pairs(bySlotLv) do
		for _, list in pairs(slotTbl) do
			if #list > 1 then
				table_sort(list, sortFn)
			end
		end
	end
	return {
		bySlotLv = bySlotLv,
		_wSubsMap = wSubsMap,
		_flat = true,
	}
end

function H.isCompSubstitute(cand, sub, wSubsMap)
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
		local wsMap = wSubsMap
		if not wsMap then
			local ae = H.safeTbl(ns.ArmoryEngine)
			local aeConst = ae and H.safeTbl(ae.CONST) or nil
			wsMap = (aeConst and H.safeTbl(aeConst.CLASS_WEAPON_SUBS)) or C.CLASS_WEAPON_SUBS
		end
		local profOk = false
		for ci = 1, #C.CLASS_ORDER do
			if H.bitBand(overlapMask, C.CLASS_BITS[ci]) ~= 0 then
				local ws = wsMap[C.CLASS_ORDER[ci]]
				if ws and ws[cand.subClassID] and ws[sub.subClassID] then
					profOk = true
					break
				end
			end
		end
		if not profOk then return false end
	end

	-- Physical/tank strictArmor guard across leather | mail | plate
	local cCat = cand.category
	if (cCat == "plate" or cCat == "mail" or cCat == "leather") and cSD.isPhysicalOrTank then
		local cRank = C.ARMOR_RANK[cCat] or 0
		local sRank = C.ARMOR_RANK[sub.category] or 0
		if sRank < cRank then return false end
	end

	-- Rare/Epic vs green (quality == 2) guard ONLY on setID > 0 or useText ~= ""
	if (cand.quality or 0) >= 3 and (sub.quality or 0) == 2 then
		local rec = cand.itemRec
		local hasSet = (rec and (H.safeNum(rec.setID) or 0) > 0)
		local hasUse = (rec and H.safeStr(rec.useText) ~= nil and rec.useText ~= "")
		if hasSet or hasUse then
			return false
		end
	end

	-- One-way school power dominance: sub covers ALL matched schools of cand at >= 95%
	local cMatched = cSD.matchedSchoolPowers
	if not cMatched or next(cMatched) == nil then return false end
	local sPowers = sSD.schoolPowers
	if not sPowers then return false end
	for sk, candPwr in pairs(cMatched) do
		if (sPowers[sk] or 0) < 0.95 * candPwr then
			return false
		end
	end

	return true
end

function H.applyCompCeilingToCand(cand, compBuckets)
	if not cand or not compBuckets then return end
	if cand.priceTier == 4 and (cand.targetEvalPrice or 0) <= (cand.buyCopper or 0) and (cand.fairClearPrice or 0) <= (cand.buyCopper or 0) then
		cand.safeExitCap = cand.fairClearPrice or cand.targetEvalPrice
		return
	end
	local compSlot = cand.compSlot
	if not compSlot then return end
	local bySlotLv = compBuckets.bySlotLv
	local slotTbl = bySlotLv and bySlotLv[compSlot]
	if not slotTbl then return end

	local cLv = cand.effLv or 1
	if cLv < 1 then
		cLv = 1
	elseif cLv > 60 then
		cLv = 60
	end
	local loLv = cLv - 4
	if loLv < 1 then loLv = 1 end
	local hiLv = cLv + 4
	if hiLv > 60 then hiLv = 60 end
	local loBin = math_floor((loLv - 1) / 5) + 1
	local hiBin = math_floor((hiLv - 1) / 5) + 1

	local cSD = cand._staticDemand
	if not cSD then return end
	local cMatched = cSD.matchedSchoolPowers
	if not cMatched or next(cMatched) == nil then return end

	local cVarKey = cand.variantKey
	local cClassMask = cSD.classMask or 0
	local cCid = cand.classID or 0
	local cSub = cand.subClassID or 0
	local cIsWpn = (cCid == 2)
	local cIsDagger = (cSub == 15)
	local cCat = cand.category
	local armorRank = C.ARMOR_RANK
	local cStrictArmor = ((cCat == "plate" or cCat == "mail" or cCat == "leather") and cSD.isPhysicalOrTank == true)
	local cRank = cStrictArmor and (armorRank[cCat] or 0) or 0
	local cQual = cand.quality or 0
	local cRec = cand.itemRec
	local cProt = (cQual >= 3) and (((cRec and (cRec.setID or 0) > 0) or (cRec and type(cRec.useText) == "string" and cRec.useText ~= "")))
	local wSubsMap = compBuckets._wSubsMap or C.CLASS_WEAPON_SUBS
	local classOrder = C.CLASS_ORDER
	local classBits = C.CLASS_BITS
	local nClasses = #classOrder
	local bitLib = _G.bit
	local nativeBand = (bitLib and type(bitLib.band) == "function") and bitLib.band or nil
	local nibBand = C.NIB_BAND
	local capTarget = cand.targetEvalPrice or 0
	local ceilingMult = C.COMP_CEILING_MULT
	local maxSubAsk = (capTarget > 0) and (capTarget / ceilingMult) or math_huge

	-- Collect up to 3 active 5-level bins whose cheapest entry can undercut capTarget
	local l1, l2, l3, n1, n2, n3 = nil, nil, nil, 0, 0, 0
	local k = 0
	for b = loBin, hiBin do
		local lst = slotTbl[b]
		if lst then
			local ln = #lst
			if ln > 0 and lst[1][1] < maxSubAsk then
				k = k + 1
				if k == 1 then
					l1, n1 = lst, ln
				elseif k == 2 then
					l2, n2 = lst, ln
				else
					l3, n3 = lst, ln
				end
			end
		end
	end
	if k == 0 then
		cand.safeExitCap = cand.fairClearPrice or capTarget
		return
	end

	-- Hoist up to 2 matched schools into scalars to avoid pairs(cMatched) in inner loop
	local sk1, req1, sk2, req2 = nil, 0, nil, 0
	local hasMoreSchools = false
	for sk, cp in pairs(cMatched) do
		if sk1 == nil then
			sk1 = sk
			req1 = 0.95 * cp
		elseif sk2 == nil then
			sk2 = sk
			req2 = 0.95 * cp
		else
			hasMoreSchools = true
			break
		end
	end

	local anchorAsk = nil
	local anchorName = nil
	local i1, i2, i3 = 1, 1, 1
	local e1 = l1[1]
	local e2 = l2 and l2[1] or nil
	local e3 = l3 and l3[1] or nil
	local a1 = e1[1]
	local a2 = e2 and e2[1] or math_huge
	local a3 = e3 and e3[1] or math_huge
	local cMinLv = cLv - 4
	local cMaxLv = cLv + 4

	-- Zero-closure, zero-loop k<=3 merge (fast scalar branches for k==1 & k==2!)
	while true do
		local bestEntry, bestAsk
		if k == 1 then
			if i1 > n1 or a1 >= maxSubAsk then break end
			bestEntry, bestAsk = e1, a1
			i1 = i1 + 1
			if i1 <= n1 then e1 = l1[i1]; a1 = e1[1] else a1 = math_huge end
		elseif k == 2 then
			if a1 <= a2 then
				if a1 >= maxSubAsk then break end
				bestEntry, bestAsk = e1, a1
				i1 = i1 + 1
				if i1 <= n1 then e1 = l1[i1]; a1 = e1[1] else a1 = math_huge end
			else
				if a2 >= maxSubAsk then break end
				bestEntry, bestAsk = e2, a2
				i2 = i2 + 1
				if i2 <= n2 then e2 = l2[i2]; a2 = e2[1] else a2 = math_huge end
			end
		else
			if a1 <= a2 and a1 <= a3 then
				if a1 >= maxSubAsk then break end
				bestEntry, bestAsk = e1, a1
				i1 = i1 + 1
				if i1 <= n1 then e1 = l1[i1]; a1 = e1[1] else a1 = math_huge end
			elseif a2 <= a3 then
				if a2 >= maxSubAsk then break end
				bestEntry, bestAsk = e2, a2
				i2 = i2 + 1
				if i2 <= n2 then e2 = l2[i2]; a2 = e2[1] else a2 = math_huge end
			else
				if a3 >= maxSubAsk then break end
				bestEntry, bestAsk = e3, a3
				i3 = i3 + 1
				if i3 <= n3 then e3 = l3[i3]; a3 = e3[1] else a3 = math_huge end
			end
		end

		local sLv = bestEntry[3]
		if sLv >= cMinLv and sLv <= cMaxLv then
			local sPowers = bestEntry[11]
			if sPowers and (sPowers[sk1] or 0) >= req1 and (sk2 == nil or (sPowers[sk2] or 0) >= req2) then
				local sCand = bestEntry[10]
				if sCand.variantKey ~= cVarKey then
					local sMask = bestEntry[4]
					local overlapMask
					if cClassMask == sMask then
						overlapMask = cClassMask
					elseif nativeBand then
						overlapMask = nativeBand(cClassMask, sMask)
					else
						local lo = nibBand[cClassMask % 16][sMask % 16]
						local a_1 = math_floor(cClassMask / 16)
						local b_1 = math_floor(sMask / 16)
						local mid = (a_1 > 0 and b_1 > 0) and (nibBand[a_1 % 16][b_1 % 16] * 16) or 0
						local a_2 = math_floor(a_1 / 16)
						local b_2 = math_floor(b_1 / 16)
						local hi = (a_2 > 0 and b_2 > 0) and (nibBand[a_2 % 16][b_2 % 16] * 256) or 0
						overlapMask = lo + mid + hi
					end
					if overlapMask ~= 0 then
						local okSub = true
						if cIsWpn or bestEntry[5] == 2 then
							if (not cIsWpn) or (bestEntry[5] ~= 2) or (cIsDagger ~= (bestEntry[6] == 15)) then
								okSub = false
							else
								local profOk = false
								local sSub = bestEntry[6]
								for ci = 1, nClasses do
									local bitC = classBits[ci]
									local hit
									if nativeBand then
										hit = nativeBand(overlapMask, bitC) ~= 0
									else
										hit = (math_floor(overlapMask / bitC) % 2 == 1)
									end
									if hit then
										local ws = wSubsMap[classOrder[ci]]
										if ws and ws[cSub] and ws[sSub] then profOk = true; break end
									end
								end
								if not profOk then okSub = false end
							end
						end
						if okSub and cStrictArmor and bestEntry[7] < cRank then okSub = false end
						if okSub and cProt and bestEntry[8] == 2 then okSub = false end
						if okSub and hasMoreSchools then
							for sk, candPwr in pairs(cMatched) do
								if (sPowers[sk] or 0) < 0.95 * candPwr then okSub = false; break end
							end
						end
						if okSub then
							anchorAsk = bestAsk
							anchorName = sCand.name
							break
						end
					end
				end
			end
		end
	end

	if not anchorAsk or anchorAsk <= 0 then
		cand.safeExitCap = cand.fairClearPrice or cand.targetEvalPrice
		return
	end

	local ceiling = math_floor(anchorAsk * ceilingMult)
	cand.compCeilingCopper = ceiling
	cand.compCeilingSubName = anchorName
	cand.compCeilingAsk = anchorAsk

	if cand.baseTarget and cand.baseTarget > ceiling then
		cand.baseTarget = ceiling
	end

	local fair = cand.fairClearPrice or cand.targetEvalPrice or 0
	local safeCap = (fair > 0 and ceiling < fair) and ceiling or fair
	cand.safeExitCap = safeCap

	local pRes = cand._priceRes
	local curTarget = cand.targetEvalPrice or 0
	if ceiling < curTarget then
		cand.isCompCapped = true
		cand.targetEvalPrice = ceiling
		if (cand.priceTier or 4) <= 3 then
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
					"Safe Exit Cap: 95%% of %s (%s) -> %s",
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
				local liveCount = cand.liveCount or 1
				local highPremRare = (suffixPrem ~= nil and suffixPrem >= 1.5 and liveCount <= 2)
				local supplyFlood = (not highPremRare) and (liveCount >= C.CRAFT_GLUT_SUPPLY_MIN)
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

function H.computeSweepMetricsInto(out, liveLadder, buyCopper, liveCount, baseTarget, targetEvalPrice, depRes, maxBuyCopper, minProfitCopper, minRoiPct)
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
		local singleOk = (depRes.depositUnknown ~= true)
			and (maxBuyCopper <= 0 or buyCopper <= maxBuyCopper)
			and (depRes.netProfit ~= nil and depRes.netProfit >= minProfitCopper)
			and (depRes.roiPct ~= nil and depRes.roiPct >= minRoiPct)
		out.hasLadder = hasLadder
		out.sweepExact = false
		out.sweepQty = singleOk and 1 or 0
		out.totalBuyCopper = buyCopper
		out.totalSellCopper = targetEvalPrice
		out.sweepNetProfit = depRes.netProfit
		out.sweepRoiPct = depRes.roiPct
		out.sweepTargetUnit = targetEvalPrice
		out.sweepIsDepositTrap = (depRes.isDepositTrap == true)
		out.maxBuyableRung = nil
		out.competitiveCount = competitiveCount
		return out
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
		if maxBuyCopper > 0 and cumBuy > maxBuyCopper then
			break
		end
		local depBurnM = math_floor(depPerRelist * (expFailed + 0.25 * (m - 1)))
		cumDep = cumDep + depBurnM
		local nextWall = (m < #ladder) and math_floor(ladder[m + 1] * C.WALL_CLAMP_MULT) or nil
		local effTarget = (nextWall and nextWall < effBase) and nextWall or effBase
		local netSellUnit = math_floor(effTarget * (1 - ahCutRate))
		local minReq = (m == 1) and minProfitCopper or math_max(100, math_floor(minProfitCopper * 0.5))
		local margNetM = netSellUnit - pm - depBurnM
		if margNetM >= minReq and (pm <= 0 or (margNetM / pm * 100) >= minRoiPct) then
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
		out.hasLadder = true
		out.sweepExact = true
		out.sweepQty = bestQty
		out.totalBuyCopper = bestBuy
		out.totalSellCopper = bestSell
		out.sweepNetProfit = bestNet
		out.sweepRoiPct = sweepRoi
		out.sweepTargetUnit = bestTarget
		out.sweepIsDepositTrap = sweepTrap
		out.maxBuyableRung = ladder[bestQty]
		out.competitiveCount = competitiveCount
		return out
	end

	out.hasLadder = true
	out.sweepExact = true
	out.sweepQty = 0
	out.totalBuyCopper = buyCopper
	out.totalSellCopper = targetEvalPrice
	out.sweepNetProfit = depRes.netProfit
	out.sweepRoiPct = depRes.roiPct
	out.sweepTargetUnit = targetEvalPrice
	out.sweepIsDepositTrap = (depRes.isDepositTrap == true)
	out.maxBuyableRung = nil
	out.competitiveCount = competitiveCount
	return out
end

function H.computeSweepMetrics(liveLadder, buyCopper, liveCount, baseTarget, targetEvalPrice, depRes, maxBuyCopper, minProfitCopper, minRoiPct)
	return H.computeSweepMetricsInto({}, liveLadder, buyCopper, liveCount, baseTarget, targetEvalPrice, depRes, maxBuyCopper, minProfitCopper, minRoiPct)
end

function H.computeTier4Plan(buyCopper, depPerRelist, ahCutRate, minProfitCopper, bracketCeiling, fairClearPrior, skipTooltip)
	local depForTarget = (depPerRelist and depPerRelist > 0) and depPerRelist or C.MIN_DEPOSIT_COPPER
	local fairClear = (fairClearPrior and fairClearPrior > 0) and fairClearPrior or buyCopper
	local testTargetCopper = (bracketCeiling and bracketCeiling > 0) and math_min(fairClear, bracketCeiling) or fairClear
	local maxRelists, depositBudget = H.computeStopLossBudget(testTargetCopper, buyCopper, depForTarget, ahCutRate)
	local lines = nil
	if not skipTooltip then
		lines = {
			"Tier 4: No Signal (Manual)",
			string_format("Cohort Fair Prior: %s (target %s, cap %s)",
				H.formatCopperShort(fairClear), H.formatCopperShort(testTargetCopper), H.formatCopperShort(bracketCeiling or testTargetCopper)),
			string_format("Stop-Loss Plan: max %dh / %d relists, dep budget %s",
				C.STOP_LOSS_HOURS, maxRelists, H.formatCopperShort(depositBudget)),
		}
	end
	return testTargetCopper, fairClear, maxRelists, depositBudget, lines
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

	local pricesEpoch = 0
	local ladderEpoch = 0
	local histEpoch = 0
	if adb and econKey then
		if type(adb.GetScanMetaLight) == "function" then
			local sml = adb.GetScanMetaLight(econKey)
			if sml then
				pricesEpoch = sml.pricesEpoch or 0
				ladderEpoch = sml.ladderEpoch or 0
				histEpoch = sml.histEpoch or 0
			end
		elseif type(adb.GetPricesEpoch) == "function" then
			pricesEpoch = adb.GetPricesEpoch(econKey) or 0
		end
	end
	local priceDataRev = (type(ns.GetPriceDataRevision) == "function") and ns.GetPriceDataRevision() or 0
	local ledgerVer = (store and (H.safeNum(store.ahLedgerVersion) or H.safeNum(store.ahSalesVersion))) or 0
	local isNeutral, ahCutRate = H.resolveNeutralAndCut(econKey)

	local adMod = H.safeTbl(ns.ArmoryData)
	local bcMod = H.getBoECatalog()
	local adLoadedFlag = (adMod and type(adMod.IsLoaded) == "function" and adMod.IsLoaded() == true) and 1 or 0
	local bcLoadedFlag = (bcMod and type(bcMod.IsLoaded) == "function" and bcMod.IsLoaded() == true) and 1 or 0

	local ownCounts = H.buildOwnedActiveCounts(econKey)
	local ucMap = H.getVariantUndercutMap(econKey)
	local listOverrides = EFE.GetListOverrides(econKey)
	local ownHash = H.hashOwnCounts(ownCounts)
	local ucHash = H.hashUndercutMap(ucMap)
	local listHash = H.hashListOverrides(listOverrides)

	local cacheKey = string_format("%s|%s|%s|%s|%s|%s|%d|%d|%d|%d|O:%s|U:%s|L:%d:%s",
		tostring(econKey or ""),
		tostring(pricesEpoch),
		tostring(ladderEpoch),
		tostring(histEpoch),
		tostring(priceDataRev),
		tostring(ledgerVer),
		durationHours,
		isNeutral and 1 or 0,
		adLoadedFlag,
		bcLoadedFlag,
		ownHash,
		ucHash,
		S.listRev,
		listHash)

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
		boeCat = bcMod,
		pricesEpoch = pricesEpoch,
		ladderEpoch = ladderEpoch,
		histEpoch = histEpoch,
		priceDataRev = priceDataRev,
		ledgerVer = ledgerVer,
		salesVer = ledgerVer,
		ownCounts = ownCounts,
		undercutMap = ucMap,
		listOverrides = listOverrides,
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
	local dbPrices = H.safeTbl(_G.MerchantMasterDB)
	local pricesTbl = dbPrices and H.safeTbl(dbPrices.armoryMinPrices) and H.safeTbl(dbPrices.armoryMinPrices[econKey]) or nil
	if adb and type(adb.DeduplicateCanonicalKeys) == "function" and econKey and pricesTbl and S.dedupedEconRef[econKey] ~= pricesTbl then
		adb.DeduplicateCanonicalKeys(econKey)
		S.dedupedEconRef[econKey] = pricesTbl
	end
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
	local aeConst = ae and H.safeTbl(ae.CONST) or nil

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
	st.hasGetHistFlat = (adb ~= nil and type(adb.GetVariantHistoryFlat) == "function")
	st.hasGetLiveRaw = (adb ~= nil and type(adb.GetVariantLiveStatsRaw) == "function")
	st.hasGetHist = (adb ~= nil and type(adb.GetVariantHistory) == "function")
	st.hasGetLive = (adb ~= nil and type(adb.GetVariantLiveStats) == "function")
	st.hasGetLiveLadder = (adb ~= nil and type(adb.GetVariantLiveLadder) == "function")
	st.hasMakeKey = (adb ~= nil and type(adb.MakeKey) == "function")
	st.adBuildLink = (ad ~= nil and type(ad.BuildLink) == "function") and ad.BuildLink or nil
	st.adMedians = (ad ~= nil and type(ad.SELL_PRICE_MEDIANS) == "table") and ad.SELL_PRICE_MEDIANS or nil
	st.wSubsMap = (aeConst and H.safeTbl(aeConst.CLASS_WEAPON_SUBS)) or C.CLASS_WEAPON_SUBS
	st.isWearableFn = ae and ae.IsWearableNow or nil
	st.schoolPowerFn = ae and ae.ComputeSchoolPowerValues or nil
	st.listOverrides = st.listOverrides or EFE.GetListOverrides(econKey)
	st.undercutMap = st.undercutMap or H.getVariantUndercutMap(econKey)
	st.rawHistTbl = (dbPrices and H.safeTbl(dbPrices.armoryVariantHist) and H.safeTbl(dbPrices.armoryVariantHist[econKey])) or nil
	st.itemMetaCache = {}
	st.isSecretFn = _G.issecretvalue
	local specialItems = nil
	if st.listOverrides then
		for pk in pairs(st.listOverrides) do
			if type(pk) == "string" then
				local sep = string_find(pk, "|", 1, true)
				local id = tonumber(sep and string_sub(pk, 1, sep - 1) or pk)
				if id then
					specialItems = specialItems or {}
					specialItems[id] = true
				end
			end
		end
	end
	if st.undercutMap then
		for pk in pairs(st.undercutMap) do
			if type(pk) == "string" then
				local sep = string_find(pk, "|", 1, true)
				local id = tonumber(sep and string_sub(pk, 1, sep - 1) or pk)
				if id then
					specialItems = specialItems or {}
					specialItems[id] = true
				end
			end
		end
	end
	st.specialPass5Items = specialItems
	local cohortPairs = nil
	if st.personalCohorts then
		for ck, cRec in pairs(st.personalCohorts) do
			if type(ck) == "string" and cRec and cRec.empScore ~= nil then
				local p1 = string_find(ck, "|", 1, true)
				if p1 then
					cohortPairs = cohortPairs or {}
					cohortPairs[string_sub(ck, p1 + 1)] = true
				end
			end
		end
	end
	st.cohortBracketCats = cohortPairs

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
	st.completeSeq = (cursor and cursor.completeSeq) or (scanMeta and scanMeta.completeSeq) or 0
	local highSeq = st.completeSeq
	local db = H.safeTbl(_G.MerchantMasterDB)
	local metaTbl = db and H.safeTbl(db.armoryMeta) and H.safeTbl(db.armoryMeta[econKey]) or nil
	local metaHigh = metaTbl and H.safeNum(metaTbl.highSeq) or nil
	if metaHigh and metaHigh > highSeq then
		highSeq = metaHigh
	end
	st.highSeq = highSeq
	st.hasPartialFresh = (highSeq > st.completeSeq)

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
	st.p4bBuildBySlotLv = nil
	st.p4bBuildIdx = 1
	st.p2aIdx = 1
	st.p2bIdx = 1
	st.p3Idx = 1
	st.p4aIdx = 1
	st.p4bIdx = 1
	st.p4cIdx = 1
	st.p5Idx = 1

	st.rows = {}
	st.posGrossRows = {}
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
	st.sellOddsTmp = {}
	st.sumDepBurn = 0
	st.sumGross = 0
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
	local econKey = st.econKey
	local rawKey = cursor.keys[i]
	local rawVal = cursor.prices[rawKey]
	if type(rawVal) ~= "string" then return end
	local isSec = st.isSecretFn
	if isSec and (isSec(rawVal) or isSec(rawKey)) then return end

	-- Inline seenSeq pre-check before ParseKey/UnpackEntry (zero-alloc skip on stale variants)
	local c1 = string_find(rawVal, ":", 1, true)
	if not c1 then return end
	local c2 = string_find(rawVal, ":", c1 + 1, true)
	if not c2 then return end
	local seenSeq = tonumber(string_sub(rawVal, c1 + 1, c2 - 1))
	local completeSeq = st.completeSeq
	local highSeq = st.highSeq
	if not seenSeq or seenSeq < 0 then return end
	if seenSeq ~= completeSeq and not (highSeq > completeSeq and seenSeq >= highSeq) then
		if tonumber(string_sub(rawVal, 1, c1 - 1)) and tonumber(string_sub(rawVal, c2 + 1)) and not string_find(rawVal, ":", c2 + 1, true) then
			st.staleVariants = st.staleVariants + 1
		end
		return
	end
	if string_find(rawVal, ":", c2 + 1, true) then return end
	local copper = tonumber(string_sub(rawVal, 1, c1 - 1))
	local dayNum = tonumber(string_sub(rawVal, c2 + 1))
	if not (copper and copper > 0 and dayNum) then return end

	local itemID, itemLevel, suf
	local k1 = (type(rawKey) == "string") and string_find(rawKey, ":", 1, true) or nil
	if type(rawKey) ~= "string" then
		itemID, itemLevel, suf = adb.ParseKey(rawKey)
	elseif not k1 then
		itemID = tonumber(rawKey)
		if itemID and math_floor(itemID) == itemID then
			itemLevel, suf = 0, 0
		else
			itemID = nil
		end
	else
		local k2 = string_find(rawKey, ":", k1 + 1, true)
		if not k2 or string_find(rawKey, ":", k2 + 1, true) then
			return
		end
		itemID = tonumber(string_sub(rawKey, 1, k1 - 1))
		itemLevel = tonumber(string_sub(rawKey, k1 + 1, k2 - 1))
		suf = tonumber(string_sub(rawKey, k2 + 1))
		if not (itemID and itemLevel and suf and math_floor(itemID) == itemID and math_floor(itemLevel) == itemLevel and math_floor(suf) == suf) then
			return
		end
	end
	suf = suf or 0
	if not (itemID and itemID > 0) or (suf ~= 0 and C.DEBUG_SUFFIX_IDS[suf]) then
		return
	end

	-- Per-build static item metadata cache (eliminates redundant lookups across suffix variants)
	local imCache = st.itemMetaCache
	local im = imCache and imCache[itemID] or nil
	if im == nil then
		local itemRec = H.resolveStaticItem(itemID, st)
		local preCat = itemRec and itemRec.cat or nil
		local cat = (type(preCat) == "string" and preCat ~= "" and (itemRec.q or 0) >= 2 and not itemRec.bop) and preCat
			or (itemRec and EFE.GetCategory(itemRec) or nil)
		if not cat then
			im = false
		else
			local cid = itemRec.cid
			if cid == nil then cid = itemRec.classID end
			local sub = itemRec.sub
			if sub == nil then sub = itemRec.subClassID end
			local equipLoc = (type(itemRec.equipLoc) == "string") and itemRec.equipLoc or ""
			local effLv = (itemRec.effLv and itemRec.effLv > 0) and itemRec.effLv or H.getEffectiveReqLevel(itemRec)
			local bracketKey, bracketLabel = EFE.GetLevelBracket(effLv)
			local catMeta = C.CATEGORY_BY_KEY[cat]
			local vendorSell = nil
			local vendorSellSource = nil
			local gvFn = st.getVendorSellFn
			if gvFn then
				local baseLink = itemRec._baseLink
				if not baseLink then
					baseLink = "item:" .. tostring(itemID)
					itemRec._baseLink = baseLink
				end
				local okV, vs = pcall(gvFn, itemID, baseLink, false)
				if okV and type(vs) == "number" and vs == vs and vs >= 0 then
					vendorSell = math_floor(vs)
					vendorSellSource = "live"
				end
			end
			if vendorSell == nil then
				local db2Sell = itemRec.sellPrice
				if type(db2Sell) == "number" and db2Sell == db2Sell and db2Sell >= 0 then
					vendorSell = math_floor(db2Sell)
					vendorSellSource = (itemRec.sellSource == "est") and "est" or "db2"
				end
			end
			if vendorSell == nil and st.adMedians then
				local kind = H.getSellPriceKind(cid, sub, equipLoc)
				local bMed = st.adMedians[bracketKey]
				local est = (type(bMed) == "table") and bMed[kind] or nil
				if not (type(est) == "number" and est > 0) then
					local cMed = C.SELL_PRICE_MEDIANS[bracketKey]
					if cMed then
						est = cMed[kind] or cMed[cat] or cMed.armor_std
					end
				end
				if type(est) == "number" and est > 0 then
					vendorSell = math_floor(est)
					vendorSellSource = "est"
				end
			end
			local depPerRelist = nil
			if vendorSell ~= nil then
				local depFn = st.depositFn
				if depFn then
					local dep = depFn(vendorSell, 1, st.durationHours, st.isNeutral)
					depPerRelist = (type(dep) == "number" and dep > C.MIN_DEPOSIT_COPPER) and math_floor(dep + 0.5) or C.MIN_DEPOSIT_COPPER
				else
					local rate = st.isNeutral and 25 or 5
					local raw = math_floor(vendorSell * rate * st.durationHours / 200)
					depPerRelist = (raw > C.MIN_DEPOSIT_COPPER) and raw or C.MIN_DEPOSIT_COPPER
				end
			end
			im = {
				itemRec = itemRec,
				cat = cat,
				catLabel = catMeta and catMeta.short or cat,
				cid = cid,
				sub = sub,
				equipLoc = equipLoc,
				compSlot = H.getCompSlot(equipLoc, cid, sub),
				slotKey = H.getSlotKey(equipLoc, cid, sub, cat),
				effLv = effLv,
				brk = bracketKey,
				brkLabel = bracketLabel,
				baseName = (type(itemRec.name) == "string" and itemRec.name) or ("Item #" .. tostring(itemID)),
				q = itemRec.q or 1,
				icon = itemRec.icon or 0,
				vs = vendorSell,
				vsSrc = vendorSellSource,
				dep = depPerRelist,
			}
		end
		if imCache then imCache[itemID] = im end
	end
	if not im then return end

	local canonKey
	if suf == 0 and (itemLevel or 0) == 0 and not k1 then
		canonKey = rawKey
	elseif st.hasMakeKey then
		canonKey = adb.MakeKey(itemID, itemLevel or 0, suf)
	else
		canonKey = rawKey
	end
	local prev = st.candByCanonKey[canonKey]
	if prev then
		local prevSeq = prev.seenSeq or 0
		if seenSeq < prevSeq then return end
		if seenSeq == prevSeq and copper >= prev.buyCopper then return end
	end

	local canonSuffix = (suf ~= 0) and EFE.GetCanonicalSuffixName(suf) or nil
	local fullName, extKey, extLabel
	if suf == 0 then
		fullName = im.baseName
		extKey = "no_suffix"
		extLabel = "No Suffix"
	elseif canonSuffix then
		fullName = im.baseName .. " " .. canonSuffix
		extKey = canonSuffix
		extLabel = canonSuffix
	else
		fullName = im.baseName .. " (Suffix #" .. tostring(suf) .. ")"
		extKey = "suffix_" .. tostring(suf)
		extLabel = "Suffix #" .. tostring(suf)
	end

	-- Zero-alloc history + live stats read (stride-6 flat array preferred)
	local histFlat, histFlatCount = nil, 0
	local histDaysArr = nil
	local liveMinC = math_floor(copper)
	local liveMedC, liveSecondC, liveCount, hasDepth = 0, 0, 1, false
	local matchedLatest = false
	local scanDaysSet = st.uniqueScanDaysSet
	if st.hasGetHistFlat then
		local rawHistTbl = st.rawHistTbl
		local shouldRead = true
		if rawHistTbl ~= nil then
			local rawH = rawHistTbl[canonKey]
			shouldRead = (type(rawH) == "string" and string_sub(rawH, 1, 3) == "v1:")
		end
		if shouldRead then
			histFlat, histFlatCount = adb.GetVariantHistoryFlat(canonKey, econKey)
			if histFlat and histFlatCount > 0 then
				if histFlatCount > st.maxVariantHistDays then
					st.maxVariantHistDays = histFlatCount
				end
				for di = 1, histFlatCount do
					local dDay = histFlat[(di - 1) * 6 + 1]
					if dDay and not scanDaysSet[dDay] then
						scanDaysSet[dDay] = true
						st.distinctScanDays = st.distinctScanDays + 1
					end
				end
				local lb = (histFlatCount - 1) * 6
				if histFlat[lb + 1] == dayNum then
					liveMedC = histFlat[lb + 3] or 0
					liveSecondC = histFlat[lb + 4] or 0
					liveCount = math_max(1, math_floor(histFlat[lb + 5] or 1))
					hasDepth = ((histFlat[lb + 6] or 0) % 2 == 1)
					matchedLatest = true
				end
			end
		end
	elseif st.hasGetHist then
		local histRec = adb.GetVariantHistory(canonKey, econKey)
		histDaysArr = (histRec and type(histRec.days) == "table") and histRec.days or C.EMPTY_TABLE
		local nh = #histDaysArr
		if nh > st.maxVariantHistDays then
			st.maxVariantHistDays = nh
		end
		for di = 1, nh do
			local dDay = histDaysArr[di] and histDaysArr[di].day
			if dDay and not scanDaysSet[dDay] then
				scanDaysSet[dDay] = true
				st.distinctScanDays = st.distinctScanDays + 1
			end
		end
		if histRec and type(histRec.latest) == "table" and histRec.latest.day == dayNum then
			local ls = histRec.latest
			liveMedC = H.safeNum(ls.medC) or 0
			liveSecondC = H.safeNum(ls.secondC) or 0
			liveCount = math_max(1, math_floor(H.safeNum(ls.count) or 1))
			hasDepth = (ls.hasDepth == true)
			matchedLatest = true
		end
	end
	if histFlatCount == 0 and (not histDaysArr or #histDaysArr == 0) and dayNum and not scanDaysSet[dayNum] then
		scanDaysSet[dayNum] = true
		st.distinctScanDays = st.distinctScanDays + 1
	end
	if not matchedLatest then
		if st.hasGetLiveRaw then
			local lMin, lMed, lSec, lCnt, _, _, lDepth = adb.GetVariantLiveStatsRaw(canonKey, econKey)
			if lMin and lMin > 0 then
				liveMedC = lMed or 0
				liveSecondC = lSec or 0
				liveCount = math_max(1, math_floor(lCnt or 1))
				hasDepth = (lDepth == true)
			end
		elseif st.hasGetLive then
			local liveStats = adb.GetVariantLiveStats(canonKey, econKey)
			if liveStats then
				liveMedC = H.safeNum(liveStats.medC) or 0
				liveSecondC = H.safeNum(liveStats.secondC) or 0
				liveCount = math_max(1, math_floor(H.safeNum(liveStats.count) or 1))
				hasDepth = (liveStats.hasDepth == true)
			end
		end
	end

	-- Session-only live ladder lookup & liveSecondC fallback (direct call, no pcall overhead)
	local liveLadder = nil
	if st.hasAnyLadders and st.hasGetLiveLadder then
		local lad = adb.GetVariantLiveLadder(canonKey, econKey, liveMinC, liveCount)
		if type(lad) == "table" and type(lad.prices) == "table" and #lad.prices > 0 then
			liveLadder = lad
		end
	end
	if liveSecondC == 0 and liveLadder and #liveLadder.prices >= 2 then
		local p2 = liveLadder.prices[2]
		if type(p2) == "number" and p2 > 0 then
			liveSecondC = math_floor(p2)
		end
	end

	local cand = {
		variantKey = canonKey,
		itemID = itemID,
		itemLevel = itemLevel or 0,
		suffixID = suf,
		canonicalSuffixName = canonSuffix,
		extensionKey = (suf ~= 0) and extKey or nil,
		extensionLabel = (extLabel ~= extKey) and extLabel or nil,
		baseName = im.baseName,
		name = fullName,
		quality = im.q,
		icon = im.icon,
		classID = im.cid,
		subClassID = im.sub,
		equipLoc = im.equipLoc,
		compSlot = im.compSlot,
		slotKey = im.slotKey,
		itemRec = im.itemRec,
		effLv = im.effLv,
		levelBracket = im.brk,
		bracketLabel = im.brkLabel,
		category = im.cat,
		catLabel = im.catLabel,
		isLive = true,
		isPartialFresh = (seenSeq > completeSeq) or nil,
		buyCopper = liveMinC,
		liveMinC = liveMinC,
		liveMedC = (liveMedC > 0) and math_floor(liveMedC) or nil,
		liveSecondC = (liveSecondC > 0) and math_floor(liveSecondC) or nil,
		liveCount = liveCount,
		hasDepth = hasDepth or nil,
		hasLadder = (liveLadder ~= nil) or nil,
		liveLadder = liveLadder,
		seenSeq = seenSeq,
		histFlat = histFlat,
		histFlatCount = (histFlatCount > 0) and histFlatCount or nil,
		historyDays = (histDaysArr and #histDaysArr > 0) and histDaysArr or nil,
		vendorSell = im.vs,
		vendorSellSource = im.vsSrc,
		depositUnknown = (im.vs == nil) or nil,
		needsLiveHydration = (im.vsSrc ~= "live") or nil,
		depPerRelist = im.dep,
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
	local row = st.candidates[i]
	local safeCap = row.safeExitCap or row.targetEvalPrice or row.avgSellCopper or row.testTargetCopper or 0
	local cutMult = 1 - (st.ahCutRate or C.DEFAULT_FACTION_CUT)
	local grossQuick = math_floor(safeCap * cutMult) - (row.buyCopper or 0)
	local specialItems = st.specialPass5Items
	local cohortBC = st.cohortBracketCats
	if grossQuick <= 0 and row.vendorSell ~= nil and not row.depositUnknown
		and row._personalRec == nil and row.listStatus == nil
		and row.liveLadder == nil
		and (st.minProfitCopper or 0) > 0
		and not (specialItems and specialItems[row.itemID])
		and not (cohortBC and cohortBC[row.levelBracket .. "|" .. row.category]) then
		local dep = row.depPerRelist or C.MIN_DEPOSIT_COPPER
		local buyC = row.buyCopper or 0
		local netProfit = grossQuick - dep
		local maxStock = st.maxStock
		local compCnt = row.competitiveCount
		if compCnt == nil then compCnt = row.liveCount or 1 end
		local isOver = (maxStock ~= nil and maxStock > 0 and compCnt > maxStock) or false
		row.netProfit = netProfit
		row.grossMargin = grossQuick
		row.roiPct = (buyC > 0) and (netProfit / buyC * 100.0) or -100.0
		row.isReadyFlip = false
		row.isOversupplied = isOver
		row.historyDays = nil
		row.itemRec = nil
		row._idx = nil
		row._dailySummary = nil
		row._priceRes = nil
		row._baseInfo = nil
		row._staticDemand = nil
		st.rows[i] = row
		setmetatable(row, C.ROW_DEFAULT_MT)
		st.rowsByKey[row.variantKey] = row
		local pTier = row.priceTier or 4
		st.tierCounts[pTier] = (st.tierCounts[pTier] or 0) + 1
		if row.isCraftedGlut then st.craftedGlutCount = st.craftedGlutCount + 1 end
		if row.isCompCapped then st.compCappedCount = st.compCappedCount + 1 end
		if isOver then st.oversuppliedCount = st.oversuppliedCount + 1 end
		return
	end
	local pRec = row._personalRec
	local bInfo = row._baseInfo
	local sd = row._staticDemand
	local spd = bInfo.salesPerDay
	local liveCount = row.liveCount
	local isGlut = (row.isCraftedGlut == true)

	local suffixTier = H.getSuffixTier(row.suffixID, row.canonicalSuffixName)
	local slotKey = row.slotKey or H.getSlotKey(row.equipLoc, row.classID, row.subClassID, row.category)
	local calDemandScore, sellOddsPct = H.computeCalibratedDemand(
		liveCount, row.quality, row.buyCopper, row.vendorSell, slotKey, row.levelBracket, suffixTier, row.effLv
	)

	-- Legacy breadthPts/statPts kept strictly for substitute matching & diagnostics (decoupled from demandScore)
	local velPts
	if spd >= 5 then velPts = 12
	elseif spd >= 2 then velPts = 9
	elseif spd >= 0.5 then velPts = 6
	elseif spd > 0 then velPts = 3
	else velPts = 0 end
	local supplyPts
	if liveCount <= 3 then supplyPts = 8
	elseif liveCount <= 6 then supplyPts = 5
	elseif liveCount <= 9 then supplyPts = 2
	else supplyPts = 0 end
	local liqPts = isGlut and 0 or (velPts + supplyPts)
	local demandBase = (sd and sd.breadthPts or 0) + (sd and sd.statPts or 0) + liqPts

	local expRelists, expRelistsSource = H.computeExpectedRelists(calDemandScore, spd, pRec)
	local targetEvalPrice = safeCap
	local baseTarget = row.baseTarget or targetEvalPrice
	local depRes = S.depScratch
	H.computeDepositMetricsInto(
		depRes, row.vendorSell, row.buyCopper, targetEvalPrice, st.durationHours, expRelists, st.isNeutral, expRelistsSource, pRec, st.depositFn
	)
	local sw = S.sweepScratch
	H.computeSweepMetricsInto(
		sw, row.liveLadder, row.buyCopper, liveCount, baseTarget, targetEvalPrice, depRes,
		st.maxBuyCopper, st.minProfitCopper, st.minRoiPct
	)

	local pKey = nil
	if row.suffixID == 0 or row.canonicalSuffixName ~= nil then
		pKey = EFE.MakePersonalKey(row.itemID, row.canonicalSuffixName)
	end
	local empScore = pRec and pRec.empScore or nil
	local empScoreSource = pRec and pRec.empScoreSource or nil
	local empEffSettled = pRec and pRec.effSettled or 0
	local empCohortSettled = nil
	if empScore == nil and st.personalCohorts then
		local cKey = (row.canonicalSuffixName or "") .. "|" .. row.levelBracket .. "|" .. row.category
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

	-- Mutate cand in-place keeping <= 56 non-nil keys (stays inside a SINGLE Lua 5.1 64-node hash slab!)
	row.personalKey = pKey
	row._nameLower = string_lower(row.name or "")
	row._catLower = string_lower(row.catLabel or row.category or "")
	row.slotKey = slotKey
	row.suffixTier = suffixTier
	row.competitiveCount = sw.competitiveCount
	row.sweepQty = sw.sweepQty
	if sw.hasLadder then
		row.hasLadder = true
		row.sweepExact = sw.sweepExact
		row.totalBuyCopper = sw.totalBuyCopper
		row.totalSellCopper = sw.totalSellCopper
		row.sweepNetProfit = sw.sweepNetProfit
		row.sweepRoiPct = sw.sweepRoiPct
		row.sweepTargetUnit = sw.sweepTargetUnit
		row.sweepIsDepositTrap = sw.sweepIsDepositTrap
		if sw.maxBuyableRung ~= nil then row.maxBuyableRung = sw.maxBuyableRung end
	else
		row.sweepExact = false
	end
	row.histDays = row.histDays or 0
	row.confGrade = row.confGrade or "D"
	row.safeExitCap = safeCap
	row.targetEvalPrice = targetEvalPrice
	if baseTarget ~= targetEvalPrice then row.baseTarget = baseTarget end
	if row.isCompCapped ~= true then row.isCompCapped = false end
	if row.isCompCapped == true then
		local maxRel, depBud = H.computeStopLossBudget(safeCap, row.buyCopper, row.depPerRelist, st.ahCutRate)
		row.maxRelists = maxRel
		row.depositBudget = depBud
	end
	if row.rawAvgSellCopper == nil then row.rawAvgSellCopper = row.fairClearPrice end
	if pRec then
		row.personalSoldCount = pRec.soldCount or 0
		row.personalSoldCount60 = pRec.soldCount60 or 0
		row.personalMedianGross = pRec.medianGross
		row.personalExpireCount = pRec.expireCount or 0
		row.personalCancelCount = pRec.cancelCount or 0
		row.personalNonRepriceCancelCount = pRec.nonRepriceCancelCount or 0
		row.personalRepriceCancelCount = pRec.repriceCancelCount or 0
		row.personalCostedSales = pRec.costedSales or 0
		row.personalRealizedNetProfit = pRec.realizedNetProfit or 0
		row.personalMedianTtsHours = pRec.medianTtsHours
	else
		row._personalRec = nil
	end
	if empScore ~= nil then
		row.empScore = empScore
		row.empScoreSource = empScoreSource
		row.empEffSettled = empEffSettled
		if empCohortSettled ~= nil then row.empCohortSettled = empCohortSettled end
	end
	if listStatus ~= nil then row.listStatus = listStatus end
	if listReason ~= nil then row.listReason = listReason end
	if listOverride ~= nil then row.listOverride = listOverride end
	if ucRec ~= nil then
		row.isUndercut = true
		row.undercutInfo = ucRec
	end
	if isGlut then row.isCraftedGlut = true end
	row.baseSalesPerDay = spd
	row.baseListed = bInfo.baseListed
	row.demandBase = demandBase
	row.liqPts = liqPts
	row.depositBonus = depRes.depositBonus
	row.calDemandScore = calDemandScore
	row.demandScore = calDemandScore
	row.sellOddsPct = sellOddsPct
	row.vendorSell = depRes.vendorSell
	if depRes.depositUnknown then row.depositUnknown = true end
	row.depPerRelist = depRes.depPerRelist
	row.expRelists = expRelists
	row.expFailedRelists = depRes.expFailedRelists
	row.expRelistsSource = expRelistsSource
	row.expDepositBurn = depRes.expDepositBurn
	row.grossMargin = depRes.grossMargin
	row.netProfit = depRes.netProfit
	row.roiPct = depRes.roiPct
	if depRes.dmr ~= nil then row.dmr = depRes.dmr end
	if depRes.dmr8h ~= nil and depRes.dmr8h > C.DMR_CAUTION_THRESHOLD then
		row.dmr8h = depRes.dmr8h
		row.needsShortDuration = true
	end
	if depRes.isDmrCaution then row.isDmrCaution = true end
	if depRes.isDmrSevere then row.isDmrSevere = true end
	row.isDepositTrap = depRes.isDepositTrap
	if depRes.suggest2hHint == true then
		row.suggest2hHint = true
		row.hint2hText = depRes.hint2hText
		row.dmr2h = depRes.dmr2h
		row.netProfit2h = depRes.netProfit2h
		row.expDepositBurn2h = depRes.expDepositBurn2h
		row.dep2h = depRes.dep2h
	end
	row.isOversupplied = H.isRowOversupplied(row, st.maxStock)
	row.isReadyFlip = H.rowPassesReadyGate(row, st.readyGateOpts)

	-- Release scratch refs not needed post-build
	row.historyDays = nil
	row.itemRec = nil
	row._idx = nil
	row._dailySummary = nil
	row._priceRes = nil
	row._baseInfo = nil
	if not pRec then row._staticDemand = nil end

	st.rows[i] = row
	setmetatable(row, C.ROW_DEFAULT_MT)
	if (depRes.grossMargin and depRes.grossMargin > 0) or depRes.depositUnknown then
		local pg = st.posGrossRows
		pg[#pg + 1] = row
	end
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
		st.sellOddsTmp[#st.sellOddsTmp + 1] = sellOddsPct
		if depRes.grossMargin and depRes.grossMargin > 0 and depRes.expDepositBurn then
			st.sumGross = st.sumGross + depRes.grossMargin
			st.sumDepBurn = st.sumDepBurn + depRes.expDepositBurn
		end
	end
end

function H.finalizeDatasetResult(st)
	local lastScanAt = H.safeNum(st.scanMeta.lastScanAt) or 0
	local scanAgeSec = (lastScanAt > 0 and st.nowTs >= lastScanAt) and (st.nowTs - lastScanAt) or nil

	local rowsByIdSuffix = {}
	local rows = st.rows
	for i = 1, #rows do
		local r = rows[i]
		if r and r.itemID then
			local idSufKey = tostring(r.itemID) .. ":" .. tostring(r.suffixID or 0)
			local prev = rowsByIdSuffix[idSufKey]
			if not prev or (r.buyCopper or math_huge) < (prev.buyCopper or math_huge) then
				rowsByIdSuffix[idSufKey] = r
			end
		end
	end

	local medSellOddsPct = nil
	if st.sellOddsTmp and #st.sellOddsTmp > 0 then
		medSellOddsPct = H.medianInt(st.sellOddsTmp, true)
	end
	local estBurnPct = (st.sumGross and st.sumGross > 0) and (st.sumDepBurn / st.sumGross * 100) or 0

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
		ladderEpoch = st.ladderEpoch,
		histEpoch = st.histEpoch,
		priceDataRev = st.priceDataRev,
		ledgerVersion = st.ledgerVer,
		salesVersion = st.ledgerVer,
		testRev = S.testRev,
		listRev = S.listRev,
		builtAt = st.nowTs,
		lastScanAt = lastScanAt,
		scanAgeSec = scanAgeSec,
		isPartialScan = (st.scanMeta.isPartial == true),
		hasPartialFresh = (st.hasPartialFresh == true),
		completeSeq = st.completeSeq,
		highSeq = st.highSeq,
		scanDays = st.distinctScanDays,
		maxVariantHistDays = st.maxVariantHistDays,
		isColdStart = (st.distinctScanDays < 3),
		activeVariants = #rows,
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
		medSellOddsPct = medSellOddsPct,
		estBurnPct = estBurnPct,
		bracketP75ByKey = st.bracketP75ByKey,
		peerTables = st.peerTables,
		rows = rows,
		posGrossRows = st.posGrossRows,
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
			local p0HasIter = (st.p0StoreReady and (type(st.p0Store.IterPersonalEquip) == "function" or type(st.p0Store.IterDays) == "function"))
			if p0HasIter then
				while st.p0Idx <= nDirty do
					H.unpackOnePersonalDay(st.p0Cache, st.econKey, st.p0Store, dirtyDays[st.p0Idx])
					st.p0Idx = st.p0Idx + 1
					if st.p0Idx <= nDirty and allowYield and ((profilerFn and (profilerFn() - startMs) >= 4.0) or (not profilerFn and processed >= 4)) then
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
				_out = S.p3Scratch,
			})
			if t12.priceTier <= 2 then
				cand.priceTier = t12.priceTier
				cand.confGrade = t12.confGrade
				cand.fairClearPrice = t12.fairClearPrice or t12.avgSellCopper
				cand.avgSellCopper = t12.avgSellCopper
				cand.targetEvalPrice = t12.avgSellCopper or 0
				if (t12.baseTarget or cand.targetEvalPrice) ~= cand.targetEvalPrice then cand.baseTarget = t12.baseTarget end
				cand.histDays = t12.histDays or 0
				if t12.histMed ~= nil then cand.histMed = t12.histMed end
				if (t12.maxDailyCount or 0) > 1 then cand.maxDailyCount = t12.maxDailyCount end
				if t12.singleSellerAsk == true then cand.singleSellerAsk = true end
				if t12.wallClamped == true then
					cand.wallClamped = true
					if t12.wallCap ~= nil then cand.wallCap = t12.wallCap end
				end
				cand.maxRelists = t12.maxRelists
				cand.depositBudget = t12.depositBudget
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
		if allowYield and nCand > 800 then
			local acc = st.p2cAcc
			if not acc then
				acc = {
					idx = 1,
					c1Vals = {}, c1T12 = {},
					c2Vals = {}, c2T12 = {},
					hb1LogSum = {}, hb1Cnt = {},
					hb2LogSum = {}, hb2Cnt = {},
					hbGLogSum = 0, hbGCnt = 0,
				}
				st.p2cAcc = acc
			end
			local c2Map = C.COHORT2_GROUP
			local mlog = math.log
			local mexp = math.exp
			local c1Vals, c1T12 = acc.c1Vals, acc.c1T12
			local c2Vals, c2T12 = acc.c2Vals, acc.c2T12
			local hb1LogSum, hb1Cnt = acc.hb1LogSum, acc.hb1Cnt
			local hb2LogSum, hb2Cnt = acc.hb2LogSum, acc.hb2Cnt
			while acc.idx <= nCand do
				local r = candidates[acc.idx]
				if r then
					local sufName = r.canonicalSuffixName
					local bracket = r.levelBracket
					local cat = r.category
					local anchor = r.baseAnchorCopper or 0
					local tier = r.priceTier
					local peerPrice = nil
					local isT12 = false
					if tier and tier <= 2 then
						local p = r.fairClearPrice or r.avgSellCopper
						if p and p > 0 then peerPrice = p; isT12 = true end
					elseif (r.liveCount or 0) >= 2 then
						local medC = r.liveMedC or 0
						local secC = r.liveSecondC or 0
						if medC > 0 then peerPrice = medC elseif secC > 0 then peerPrice = secC end
					end
					if peerPrice and peerPrice > 0 then
						local minValid = math_max(100, (r.vendorSell or 0) * 1.15)
						if peerPrice > minValid then
							local lp = mlog(peerPrice)
							acc.hbGLogSum = acc.hbGLogSum + lp
							acc.hbGCnt = acc.hbGCnt + 1
							if bracket then
								hb2LogSum[bracket] = (hb2LogSum[bracket] or 0) + lp
								hb2Cnt[bracket] = (hb2Cnt[bracket] or 0) + 1
								if cat then
									local hk = bracket .. "|" .. cat
									hb1LogSum[hk] = (hb1LogSum[hk] or 0) + lp
									hb1Cnt[hk] = (hb1Cnt[hk] or 0) + 1
								end
							end
						end
						if sufName and bracket and anchor > 0 then
							local ratio = peerPrice / anchor
							if cat then
								local k1 = sufName .. "|" .. bracket .. "|" .. cat
								local l1 = c1Vals[k1]
								if not l1 then l1 = {}; c1Vals[k1] = l1; c1T12[k1] = 0 end
								l1[#l1 + 1] = ratio
								if isT12 then c1T12[k1] = c1T12[k1] + 1 end
							end
							local c2g = cat and c2Map[cat] or nil
							if c2g then
								local k2 = sufName .. "|" .. bracket .. "|" .. c2g
								local l2 = c2Vals[k2]
								if not l2 then l2 = {}; c2Vals[k2] = l2; c2T12[k2] = 0 end
								l2[#l2 + 1] = ratio
								if isT12 then c2T12[k2] = c2T12[k2] + 1 end
							end
						end
					end
				end
				acc.idx = acc.idx + 1
				if acc.idx <= nCand and budgetReached(1) then
					emitProgress(0.59 + 0.01 * (acc.idx / math_max(1, nCand)), "pass2c")
					return false, nil
				end
			end
			local out = { cohort1 = {}, cohort2 = {}, hbL1 = {}, hbL2 = {}, hbGlobal = nil }
			for hk, cnt in pairs(hb1Cnt) do
				if cnt >= 3 then out.hbL1[hk] = math_floor(mexp(hb1LogSum[hk] / cnt) + 0.5) end
			end
			for bk, cnt in pairs(hb2Cnt) do
				if cnt >= 3 then out.hbL2[bk] = math_floor(mexp(hb2LogSum[bk] / cnt) + 0.5) end
			end
			if acc.hbGCnt >= 3 then out.hbGlobal = math_floor(mexp(acc.hbGLogSum / acc.hbGCnt) + 0.5) end
			for k1, list in pairs(c1Vals) do
				local n = #list
				if n >= C.PEER_MIN_COHORT then
					local med = H.trimmedMedianFloat(list)
					if med then
						local t12N = c1T12[k1] or 0
						local isCold = (t12N < C.PEER_MIN_COHORT)
						out.cohort1[k1] = { mult = H.clamp(med, C.PEER_MULT_MIN, isCold and C.PEER_MULT_MAX_COLD or C.PEER_MULT_MAX), count = n, t12Count = t12N, isColdStart = isCold }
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
						out.cohort2[k2] = { mult = H.clamp(med, C.PEER_MULT_MIN, isCold and C.PEER_MULT_MAX_COLD or C.PEER_MULT_MAX), count = n, t12Count = t12N, isColdStart = isCold }
					end
				end
			end
			st.peerTables = out
			st.p2cAcc = nil
			st.stage = "pass3"
			if budgetReached(8) then
				emitProgress(0.60, "pass2c")
				return false, nil
			end
		else
			st.peerTables = EFE.ComputeSuffixPeerMultipliers(candidates)
			st.stage = "pass3"
			if budgetReached(20) then
				emitProgress(0.60, "pass2c")
				return false, nil
			end
		end
	end

	if st.stage == "pass3" then
		while st.p3Idx <= nCand do
			local cand = candidates[st.p3Idx]
			if not cand.priceTier then
				local res = EFE.ResolveAverageSellPrice(cand, st.peerTables, cand._personalRec, st.bracketP75ByKey, st.minProfitCopper, {
					skipTooltip = true,
					dailySummary = cand._dailySummary,
					_out = S.p3Scratch,
				})
				cand.priceTier = res.priceTier
				cand.confGrade = res.confGrade
				cand.fairClearPrice = res.fairClearPrice or res.avgSellCopper
				cand.avgSellCopper = res.avgSellCopper
				cand.targetEvalPrice = res.avgSellCopper or res.testTargetCopper or 0
				if (res.baseTarget or cand.targetEvalPrice) ~= cand.targetEvalPrice then cand.baseTarget = res.baseTarget end
				if res.testTargetCopper ~= nil then cand.testTargetCopper = res.testTargetCopper end
				if res.bracketCeiling ~= nil and res.priceTier == 4 then cand.bracketCeiling = res.bracketCeiling end
				if (res.histDays or 0) > 0 then cand.histDays = res.histDays end
				if res.histMed ~= nil then cand.histMed = res.histMed end
				if (res.maxDailyCount or 0) > 1 then cand.maxDailyCount = res.maxDailyCount end
				if res.wallClamped == true then
					cand.wallClamped = true
					if res.wallCap ~= nil then cand.wallCap = res.wallCap end
				end
				if res.peerCohort ~= nil then
					cand.peerCohort = res.peerCohort
					cand.peerCount = res.peerCount
					cand.peerMult = res.peerMult
					cand.peerHaircut = res.peerHaircut
					if res.peerColdStart == true then cand.peerColdStart = true end
					cand.peerLabel = res.peerLabel
				end
				cand.maxRelists = res.maxRelists
				cand.depositBudget = res.depositBudget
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
			if allowYield and nCand > 400 then
				if not st.p4bBuildBySlotLv then
					st.p4bBuildBySlotLv = {}
					st.p4bBuildIdx = 1
					st.ownCounts = st.ownCounts or H.buildOwnedActiveCounts(econKey)
				end
				local bySlotLv = st.p4bBuildBySlotLv
				local ownCounts = st.ownCounts
				while st.p4bBuildIdx <= nCand do
					H.addCompBucketCandidate(bySlotLv, candidates[st.p4bBuildIdx], ownCounts)
					st.p4bBuildIdx = st.p4bBuildIdx + 1
					if st.p4bBuildIdx <= nCand and budgetReached(1) then
						emitProgress(0.74 + 0.02 * (st.p4bBuildIdx / math_max(1, nCand)), "pass4b")
						return false, nil
					end
				end
				local sortFn = H.compTupleLess
				for _, slotTbl in pairs(bySlotLv) do
					for _, list in pairs(slotTbl) do
						if #list > 1 then
							table_sort(list, sortFn)
						end
					end
				end
				st.compBuckets = {
					bySlotLv = bySlotLv,
					_wSubsMap = st.wSubsMap or C.CLASS_WEAPON_SUBS,
					_flat = true,
				}
				st.p4bBuildBySlotLv = nil
				if budgetReached(16) then
					emitProgress(0.76, "pass4b")
					return false, nil
				end
			else
				st.compBuckets = H.buildCompBuckets(candidates, st.ownCounts or H.buildOwnedActiveCounts(econKey))
			end
		end
		while st.p4bIdx <= nCand do
			H.applyCompCeilingToCand(candidates[st.p4bIdx], st.compBuckets)
			st.p4bIdx = st.p4bIdx + 1
			if st.p4bIdx <= nCand and budgetReached(2) then
				emitProgress(0.76 + 0.04 * (st.p4bIdx / math_max(1, nCand)), "pass4b")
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

	local forceRebuild = (o._force == true)
	local minProfitChanged = (ds.minProfitCopper ~= minProf) or forceRebuild
	local maxStockChanged = (ds.maxStock ~= maxStock) or forceRebuild
	local sweepChanged = minProfitChanged or (ds.maxBuyCopper ~= maxBuy) or (ds.minRoiPct ~= minRoi)
	local gateOpts = {
		maxBuyCopper = maxBuy,
		minProfitCopper = minProf,
		minRoiPct = minRoi,
		hideDepositTraps = hideTraps,
		hideCraftedGlut = hideGlut,
		maxStock = maxStock,
	}

	local usePosFast = (ds.posGrossRows ~= nil and minProf >= 0 and (ds.minProfitCopper or 0) >= 0 and minRoi >= 0 and not forceRebuild)
	local rows = usePosFast and ds.posGrossRows or ds.rows
	local p75Map = ds.bracketP75ByKey
	local depScratch = S.depScratch
	local sweepScratch = S.sweepScratch
	for i = 1, #rows do
		local row = rows[i]
		if row then
			if forceRebuild and row.priceTier == 4 then
				local buyCopper = row.buyCopper or 0
				local depPerRelist = row.depPerRelist
				local ahCutRate = row.ahCutRate or ds.ahCutRate or C.DEFAULT_FACTION_CUT
				local p75 = p75Map and p75Map[row.levelBracket or "1_19"] or nil
				local bracketCeiling = (p75 and p75 > 0) and math_floor(p75) or buyCopper
				local depForTarget = (depPerRelist and depPerRelist > 0) and depPerRelist or C.MIN_DEPOSIT_COPPER
				local fairClear = row.fairClearPrice or row.rawTarget or buyCopper
				local testTargetCopper = (bracketCeiling > 0) and math_min(fairClear, bracketCeiling) or fairClear
				local ceiling = row.compCeilingCopper
				local compCapped = false
				if ceiling and ceiling > 0 and ceiling < testTargetCopper then
					testTargetCopper = math_floor(ceiling)
					compCapped = true
				end
				if testTargetCopper ~= row.testTargetCopper or compCapped ~= row.isCompCapped or o._force == true then
					local maxRelists, depositBudget = H.computeStopLossBudget(testTargetCopper, buyCopper, depForTarget, ahCutRate)
					row.isCompCapped = compCapped
					row.rawTarget = fairClear
					row.bracketCeiling = bracketCeiling
					row.testTargetCopper = testTargetCopper
					row.safeExitCap = testTargetCopper
					row.targetEvalPrice = testTargetCopper
					row.baseTarget = testTargetCopper
					row.maxRelists = maxRelists
					row.depositBudget = depositBudget
					row.priceTooltipLines = nil
					-- P1: Recompute suffixPremium & isCraftedGlut when T4 targetEvalPrice changes
					H.computePass4cCand(row)
					if not row.depositUnknown and row.vendorSell ~= nil then
						H.computeDepositMetricsInto(
							depScratch, row.vendorSell, buyCopper, testTargetCopper, row.durationHours,
							row.expRelists, row.isNeutral, row.expRelistsSource, row._personalRec, nil
						)
						row.expFailedRelists = depScratch.expFailedRelists
						row.expDepositBurn = depScratch.expDepositBurn
						row.grossMargin = depScratch.grossMargin
						row.netProfit = depScratch.netProfit
						row.roiPct = depScratch.roiPct
						row.dmr = depScratch.dmr
						row.dmr8h = depScratch.dmr8h
						row.isDmrCaution = depScratch.isDmrCaution
						row.isDmrSevere = depScratch.isDmrSevere
						row.needsShortDuration = depScratch.needsShortDuration
						row.isDepositTrap = depScratch.isDepositTrap
						row.suggest2hHint = (depScratch.suggest2hHint == true)
						row.hint2hText = depScratch.hint2hText
						row.dmr2h = depScratch.dmr2h
						row.netProfit2h = depScratch.netProfit2h
						row.expDepositBurn2h = depScratch.expDepositBurn2h
						row.dep2h = depScratch.dep2h
						row.depositBonus = depScratch.depositBonus
					end
				end
			end
			if sweepChanged and row.hasLadder == true then
				depScratch.depositUnknown = (row.depositUnknown == true)
				depScratch.netProfit = row.netProfit
				depScratch.roiPct = row.roiPct
				depScratch.isDepositTrap = (row.isDepositTrap == true)
				depScratch.ahCutRate = row.ahCutRate or ds.ahCutRate or C.DEFAULT_FACTION_CUT
				depScratch.depPerRelist = row.depPerRelist or 0
				depScratch.expFailedRelists = row.expFailedRelists or 0
				H.computeSweepMetricsInto(
					sweepScratch, row.liveLadder, row.buyCopper, row.liveCount or 1,
					row.baseTarget or row.targetEvalPrice or 0, row.targetEvalPrice or 0,
					depScratch, maxBuy, minProf, minRoi
				)
				row.hasLadder = sweepScratch.hasLadder
				row.sweepExact = sweepScratch.sweepExact
				row.sweepQty = sweepScratch.sweepQty
				row.totalBuyCopper = sweepScratch.totalBuyCopper
				row.totalSellCopper = sweepScratch.totalSellCopper
				row.sweepNetProfit = sweepScratch.sweepNetProfit
				row.sweepRoiPct = sweepScratch.sweepRoiPct
				row.sweepTargetUnit = sweepScratch.sweepTargetUnit
				row.sweepIsDepositTrap = sweepScratch.sweepIsDepositTrap
				row.maxBuyableRung = sweepScratch.maxBuyableRung
				row.competitiveCount = sweepScratch.competitiveCount
			end
		end
	end

	ds.maxBuyCopper = maxBuy
	ds.minProfitCopper = minProf
	ds.minRoiPct = minRoi
	ds.maxStock = maxStock
	ds.hideDepositTraps = hideTraps
	ds.hideCraftedGlut = hideGlut
	H.recomputeDatasetListAndReadyKPIs(ds, gateOpts, {
		posOnly = usePosFast,
		maxStockChanged = maxStockChanged,
		recountInvariants = forceRebuild,
	})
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
					local bracketCeiling = (p75 and p75 > 0) and math_floor(p75) or buyCopper
					local testTargetCopper, fairClear, maxRelists, depositBudget, lines = H.computeTier4Plan(
						buyCopper, depPerRelist, ahCutRate, minProfit, bracketCeiling, row.fairClearPrice
					)
					local ceiling = H.safeNum(row.compCeilingCopper)
					if ceiling and ceiling > 0 and ceiling < testTargetCopper then
						testTargetCopper = math_floor(ceiling)
						maxRelists, depositBudget = H.computeStopLossBudget(
							testTargetCopper, buyCopper, (depPerRelist > 0) and depPerRelist or C.MIN_DEPOSIT_COPPER, ahCutRate
						)
						lines[#lines + 1] = string_format(
							"Safe Exit Cap: 95%% of %s (%s) -> %s",
							row.compCeilingSubName or "Comp",
							H.formatCopperShort(row.compCeilingAsk or 0),
							H.formatCopperShort(testTargetCopper)
						)
						row.isCompCapped = true
					else
						row.isCompCapped = false
					end
					row.fairClearPrice = fairClear
					row.testTargetCopper = testTargetCopper
					row.safeExitCap = testTargetCopper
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
				row.dmr8h = depRes.dmr8h
				row.isDmrCaution = depRes.isDmrCaution == true
				row.isDmrSevere = depRes.isDmrSevere == true
				row.needsShortDuration = depRes.needsShortDuration == true
				row.isDepositTrap = depRes.isDepositTrap
				row.suggest2hHint = depRes.suggest2hHint == true
				row.hint2hText = depRes.hint2hText
				row.dmr2h = depRes.dmr2h
				row.netProfit2h = depRes.netProfit2h
				row.expDepositBurn2h = depRes.expDepositBurn2h
				row.dep2h = depRes.dep2h
				row.depositBonus = depRes.depositBonus
				local suffixTier = H.getSuffixTier(row.suffixID, row.canonicalSuffixName)
				local slotKey = row.slotKey or H.getSlotKey(row.equipLoc, row.classID, row.subClassID, row.category)
				local calDemandScore, sellOddsPct = H.computeCalibratedDemand(
					row.liveCount, row.quality, buyCopper, depRes.vendorSell, slotKey, row.levelBracket, suffixTier, row.effLv
				)
				row.calDemandScore = calDemandScore
				row.demandScore = calDemandScore
				row.sellOddsPct = sellOddsPct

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
				sellOdds = {},
				sumGross = 0,
				sumDepBurn = 0,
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
				if r.sellOddsPct ~= nil then
					b.sellOdds[#b.sellOdds + 1] = r.sellOddsPct
				end
				if r.grossMargin and r.grossMargin > 0 and r.expDepositBurn then
					b.sumGross = b.sumGross + r.grossMargin
					b.sumDepBurn = b.sumDepBurn + r.expDepositBurn
				end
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
			medSellOddsPct = (#b.sellOdds > 0) and H.medianInt(b.sellOdds, true) or nil,
			estBurnPct = (b.sumGross > 0) and (b.sumDepBurn / b.sumGross * 100) or 0,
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

	local usePosRows = (ds and ds.posGrossRows ~= nil and minProf >= 0 and minRoi >= 0 and listFilter ~= "bad")
	local scanRows = usePosRows and ds.posGrossRows or rows
	local out = {}
	for i = 1, #scanRows do
		local r = H.safeTbl(scanRows[i])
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
	if not out or #out <= 1 then return out or {} end
	local so = H.safeTbl(sortOpts) or C.EMPTY_TABLE
	local col = H.safeStr(so.col) or "netProfit"
	if sweepMode == true then
		col = C.SWEEP_SORT_REMAP[col] or col
	end
	local asc = (so.asc == true)
	if col == "name" then
		if asc then
			table_sort(out, function(a, b)
				local va, vb = a._nameLower, b._nameLower
				if va == nil then va = string_lower(a.name or "") a._nameLower = va end
				if vb == nil then vb = string_lower(b.name or "") b._nameLower = vb end
				if va ~= vb then return va < vb end
				return (a.variantKey or "") < (b.variantKey or "")
			end)
		else
			table_sort(out, function(a, b)
				local va, vb = a._nameLower, b._nameLower
				if va == nil then va = string_lower(a.name or "") a._nameLower = va end
				if vb == nil then vb = string_lower(b.name or "") b._nameLower = vb end
				if va ~= vb then return va > vb end
				return (a.variantKey or "") < (b.variantKey or "")
			end)
		end
	elseif col == "catLabel" or col == "category" then
		if asc then
			table_sort(out, function(a, b)
				local va, vb = a._catLower or a.catLabel or "", b._catLower or b.catLabel or ""
				if va ~= vb then return va < vb end
				return (a.variantKey or "") < (b.variantKey or "")
			end)
		else
			table_sort(out, function(a, b)
				local va, vb = a._catLower or a.catLabel or "", b._catLower or b.catLabel or ""
				if va ~= vb then return va > vb end
				return (a.variantKey or "") < (b.variantKey or "")
			end)
		end
	elseif col == "netProfit" or col == "buyCopper" or col == "dmr" or col == "targetEvalPrice"
		or col == "safeExitCap" or col == "fairClearPrice" or col == "calDemandScore"
		or col == "sellOddsPct" or col == "demandScore" or col == "effLv" or col == "liveCount"
		or col == "sweepQty" or col == "totalBuyCopper" or col == "totalSellCopper"
		or col == "sweepNetProfit" or col == "roiPct" or col == "sweepRoiPct" then
		if asc then
			table_sort(out, function(a, b)
				local va, vb = a[col], b[col]
				if va == vb then return (a.variantKey or "") < (b.variantKey or "") end
				if va == nil then return false end
				if vb == nil then return true end
				return va < vb
			end)
		else
			table_sort(out, function(a, b)
				local va, vb = a[col], b[col]
				if va == vb then return (a.variantKey or "") < (b.variantKey or "") end
				if va == nil then return false end
				if vb == nil then return true end
				return va > vb
			end)
		end
	else
		table_sort(out, function(a, b)
			local cmp = H.compareWithNilLast(a[col], b[col], asc)
			if cmp ~= 0 then return cmp < 0 end
			return (a.variantKey or "") < (b.variantKey or "")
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

function H.computeTestStopLossHit(test, nowTs)
	local totalRelists = (H.safeNum(test.relistCount) or 0) + (H.safeNum(test.manualRelists) or 0)
	local maxRel = H.safeNum(test.maxRelists) or 0
	local depSpent = H.safeNum(test.depositSpent) or 0
	local depBudget = H.safeNum(test.depositBudget) or 0
	if (totalRelists >= maxRel) or (depSpent >= depBudget) then
		return true
	end
	-- Wall-clock 48h stop-loss OR depSpent >= 25% of estGross
	local ts = nowTs or H.nowTimestamp()
	local startedAt = H.safeNum(test.startedAt) or 0
	if ts > 0 and startedAt > 0 and (ts - startedAt) >= C.STOP_LOSS_HOURS * 3600 then
		return true
	end
	local targetC = H.safeNum(test.targetCopper) or 0
	local buyC = H.safeNum(test.buyCopper) or 0
	if targetC > 0 and buyC >= 0 then
		local estGross = math_floor(targetC * (1 - C.DEFAULT_FACTION_CUT)) - buyC
		if estGross > 0 and depSpent >= C.STOP_LOSS_DEP_FRAC * estGross then
			return true
		end
	end
	return false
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
	S.baseNameCache = {}
	S.suffixNameCache = {}
	S.suffixNameAdFn = nil
	S.suffixNameAdLoaded = false
	S.suffixTierCache = {}
	S.p2cAcc = nil
	return true
end

function EFE.Invalidate()
	S.asyncToken = S.asyncToken + 1
	return EFE.InvalidateCacheOnly()
end
