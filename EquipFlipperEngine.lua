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
	RECONCILE_LOOKBACK_DAYS = 21,
	RECONCILE_PRUNE_DAYS = 30,
	PEER_MIN_COHORT = 5,
	PEER_MULT_MIN = 0.20,
	PEER_MULT_MAX = 12.0,
	ASK_HAIRCUT = 0.90,
	PEER_COHORT1_HAIRCUT = 0.85,
	PEER_COHORT2_HAIRCUT = 0.75,
	WALL_CLAMP_MULT = 0.98,
	CRAFT_GLUT_SUPPLY_MIN = 10,
	CRAFT_GLUT_COST_RATIO = 0.70,
	DEFAULT_FACTION_CUT = 0.05,
	DEFAULT_NEUTRAL_CUT = 0.15,
	MIN_DEPOSIT_COPPER = 100,
	ASYNC_BUDGET_MS = 6.0,
	ASYNC_HEADLESS_CHUNK = 80,
	MAX_STATIC_DEMAND_CACHE = 12000,

	DEBUG_SUFFIX_IDS = {
		[14454] = true, -- DB2 debug sentinel "Test"
	},

	VALID_DURATIONS = {
		[2] = true,
		[8] = true,
		[24] = true,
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

	DEFAULTS = {
		maxBuyCopper = 500000,      -- 50g
		minProfitCopper = 10000,    -- 1g
		minRoiPct = 25,             -- 25%
		hideDepositTraps = true,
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
	personalCacheByEcon = {},    -- [econKey] = { fromDay, todayDay, salesVer, storeDB, testRev, dayBuckets, daySigs, index }
	testRev = 1,                 -- monotonic counter bumped on any test mutation
	nextTestSeqByEcon = {},      -- [econKey] = highest integer suffix issued
	testSeqTableRef = {},        -- [econKey] = SavedVariables list table ref last scanned
	canonicalSuffixMap = nil,    -- lazily built on demand via ArmoryData.GetCanonicalSuffixes()
	staticDemandCache = {},      -- [itemID:ilvl:suffixID] = static class/role/statPoints (preserved across Invalidate)
	staticDemandCount = 0,
	staticDemandFnRefs = { isWearable = nil, schoolPower = nil },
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
	local isNeutral = false
	local ek = H.safeStr(econKey)
	local se = H.safeTbl(ns.SniperEngine)
	if ek and ek ~= "" and string_find(ek, "-", 1, true) then
		isNeutral = (string_find(ek, "Blackwater", 1, true) ~= nil)
	elseif se and type(se.IsNeutralAH) == "function" then
		local ok, flag = pcall(se.IsNeutralAH)
		if ok and H.readable(flag) and flag == true then
			isNeutral = true
		end
	end
	local neutralCut = (se and H.safeNum(se.NEUTRAL_AH_CUT)) or C.DEFAULT_NEUTRAL_CUT
	local factionCut = (se and H.safeNum(se.FACTION_AH_CUT)) or C.DEFAULT_FACTION_CUT
	return isNeutral, isNeutral and neutralCut or factionCut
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

function H.medianInt(vals)
	if not vals then return nil end
	local n = #vals
	if n == 0 then return nil end
	if n == 1 then return math_floor(vals[1]) end
	local copy = {}
	for i = 1, n do
		copy[i] = vals[i]
	end
	table_sort(copy)
	if n % 2 == 1 then
		return math_floor(copy[math_floor(n / 2) + 1])
	end
	local hi = n / 2
	return math_floor((copy[hi] + copy[hi + 1]) / 2)
end

function H.medianFloat(vals)
	if not vals then return nil end
	local n = #vals
	if n == 0 then return nil end
	if n == 1 then return vals[1] end
	local copy = {}
	for i = 1, n do
		copy[i] = vals[i]
	end
	table_sort(copy)
	if n % 2 == 1 then
		return copy[math_floor(n / 2) + 1]
	end
	local hi = n / 2
	return (copy[hi] + copy[hi + 1]) / 2
end

function H.trimmedMedianInt(vals)
	if not vals then return nil end
	local n = #vals
	if n == 0 then return nil end
	if n == 1 then return math_floor(vals[1]) end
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

	-- 1. Reject non-flippable / BoP / poor / cosmetic / tool items upfront
	if rec.bop == true or rec.isBoP == true then return nil end
	local q = H.safeNum(rec.q, true)
	if q == nil then q = H.safeNum(rec.quality, true) end
	if (q or 0) <= 0 then return nil end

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
	local rawName = H.trim(H.safeStr(extra.name) or "")
	local rawVariant = H.trim(H.safeStr(extra.variant) or "")
	local baseName = H.trim(H.safeStr(itemBaseName) or H.safeStr(extra.baseName) or "")

	if rawName == "" and rawVariant == "" then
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
-- Personal Realized History Index (Incremental 21-Day Watermark + Settled Tests Merge)
---------------------------------------------------------------------------------------------------

function H.resolveBaseItemName(itemID, ad, adLoaded)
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

function H.scanPersonalDayIntoBucket(day, rows, econKey, store)
	local bucket = {}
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
						local baseName = H.resolveBaseItemName(itemID, ad, adLoaded)
						local canonSuffix, hasName = H.extractLedgerSuffix(row, baseName)
						if hasName then
							local pKey = EFE.MakePersonalKey(itemID, canonSuffix)
							if pKey then
								local rec = bucket[pKey]
								if not rec then
									rec = {
										itemID = itemID,
										canonicalSuffixName = canonSuffix,
										soldCount = 0,
										grossSum = 0,
										netSum = 0,
										grosses = {},
										expireCount = 0,
										cancelCount = 0,
										lastSoldAt = 0,
									}
									bucket[pKey] = rec
								end
								local qty = math_max(1, math_floor(H.safeNum(row.qty) or 1))
								local extra = H.safeTbl(row.extra) or C.EMPTY_TABLE
								if typ == "AH_SELL" then
									local eid = (type(store.EventID) == "function") and store.EventID(row, day, idx) or (day .. ":" .. tostring(idx))
									if eid then seenEids[eid] = true end
									local extraGross = H.safeNum(extra.gross)
									local extraFee = H.safeNum(extra.fee) or 0
									local rowUnit = H.safeNum(row.unit)
									local rowTotal = H.safeNum(row.total, true) or 0
									local grossTotal
									if extraGross and extraGross > 0 then
										grossTotal = extraGross
									elseif rowUnit and rowUnit > 0 then
										grossTotal = rowUnit * qty
									else
										grossTotal = math_max(0, rowTotal + extraFee)
									end
									local unitGross = math_floor(grossTotal / qty + 0.5)
									local netTotal
									if extraGross and extraGross > 0 then
										netTotal = grossTotal - extraFee
									elseif rowTotal > 0 then
										netTotal = rowTotal
									else
										netTotal = math_max(0, grossTotal - extraFee)
									end
									local unitNet = math_floor(netTotal / qty + 0.5)
									local soldAt = math_floor(H.safeNum(extra.saleAt) or H.safeNum(row.time) or 0)
									rec.soldCount = rec.soldCount + qty
									rec.grossSum = rec.grossSum + (unitGross * qty)
									rec.netSum = rec.netSum + (unitNet * qty)
									local sampleCopies = math_min(qty, 20)
									for _ = 1, sampleCopies do
										rec.grosses[#rec.grosses + 1] = unitGross
									end
									if soldAt > rec.lastSoldAt then
										rec.lastSoldAt = soldAt
									end
								elseif typ == "AH_EXPIRE" then
									rec.expireCount = rec.expireCount + qty
								elseif typ == "AH_CANCEL" then
									rec.cancelCount = rec.cancelCount + qty
								end
							end
						end
					end
				end
			end
		end
	end
	return bucket, seenEids
end

function EFE.BuildPersonalHistoryIndex(econKey)
	local econ = H.resolveEconKey(econKey)
	if not econ then return {} end

	local store = H.getStore()
	local storeReady = (store ~= nil and store.initialized == true and H.safeTbl(store.db) ~= nil)
	local nowTs = H.nowTimestamp()
	local salesVer = storeReady and (H.safeNum(store.ahSalesVersion) or 0) or 0
	local storeDB = storeReady and store.db or nil
	local fromDay, todayDay
	if storeReady and type(store.DayKey) == "function" then
		fromDay, todayDay = H.dayKeyOffset(store, nowTs, C.PERSONAL_LOOKBACK_DAYS - 1)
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
		and cache.salesVer == salesVer
		and cache.testRev == S.testRev then
		return cache.index
	end

	if not cache or cache.storeDB ~= storeDB or cache.adLoaded ~= adLoaded then
		cache = {
			storeDB = storeDB,
			adLoaded = adLoaded,
			fromDay = fromDay,
			todayDay = todayDay,
			salesVer = -1,
			testRev = -1,
			dayBuckets = {},
			dayEids = {},
			daySigs = {},
			index = {},
		}
		S.personalCacheByEcon[econ] = cache
	end

	-- Prune cached days outside [fromDay, todayDay]
	for dKey in pairs(cache.dayBuckets) do
		if dKey < fromDay or dKey > todayDay then
			cache.dayBuckets[dKey] = nil
			cache.dayEids[dKey] = nil
			cache.daySigs[dKey] = nil
		end
	end

	-- Incremental scan: only unpack/read days within 21d window whose stored day ref/len changed
	if storeReady and type(store.IterDays) == "function" then
		local daysTbl = H.safeTbl(storeDB.days)
		if daysTbl then
			local dirtyDays = {}
			for dKey, dRec in pairs(daysTbl) do
				if type(dKey) == "string" and dKey >= fromDay and dKey <= todayDay and type(dRec) == "table" then
					local sig = cache.daySigs[dKey]
					local curS = dRec.s
					local curR = dRec.r
					local curLen = (type(curR) == "table") and #curR or -1
					if not sig or sig.s ~= curS or sig.r ~= curR or sig.len ~= curLen then
						dirtyDays[#dirtyDays + 1] = dKey
						cache.daySigs[dKey] = { s = curS, r = curR, len = curLen }
					end
				end
			end
			for dKey in pairs(cache.dayBuckets) do
				if daysTbl[dKey] == nil then
					cache.dayBuckets[dKey] = nil
					cache.dayEids[dKey] = nil
					cache.daySigs[dKey] = nil
				end
			end
			if #dirtyDays > 0 then
				table_sort(dirtyDays)
				for i = 1, #dirtyDays do
					local targetDay = dirtyDays[i]
					store.IterDays(targetDay, targetDay, function(day, rows)
						local b, eids = H.scanPersonalDayIntoBucket(day, rows, econ, store)
						cache.dayBuckets[day] = b
						cache.dayEids[day] = eids
					end)
				end
			end
		end
	else
		cache.dayBuckets = {}
		cache.dayEids = {}
		cache.daySigs = {}
	end

	-- Merge day buckets into aggregate per-variant map
	local merged = {}
	local ledgerEids = {}
	for _, eids in pairs(cache.dayEids) do
		for eid in pairs(eids) do
			ledgerEids[eid] = true
		end
	end
	for _, dayBucket in pairs(cache.dayBuckets) do
		for pKey, b in pairs(dayBucket) do
			local acc = merged[pKey]
			if not acc then
				acc = {
					itemID = b.itemID,
					canonicalSuffixName = b.canonicalSuffixName,
					soldCount = 0,
					grossSum = 0,
					netSum = 0,
					grosses = {},
					expireCount = 0,
					cancelCount = 0,
					lastSoldAt = 0,
				}
				merged[pKey] = acc
			end
			acc.soldCount = acc.soldCount + b.soldCount
			acc.grossSum = acc.grossSum + b.grossSum
			acc.netSum = acc.netSum + b.netSum
			for i = 1, #b.grosses do
				acc.grosses[#acc.grosses + 1] = b.grosses[i]
			end
			acc.expireCount = acc.expireCount + b.expireCount
			acc.cancelCount = acc.cancelCount + b.cancelCount
			if b.lastSoldAt > acc.lastSoldAt then
				acc.lastSoldAt = b.lastSoldAt
			end
		end
	end

	-- Merge settled Market Tests, deduplicating any test already represented by a ledger AH_SELL event ID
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
			if t and t.status == "sold" and not seenSoldTestIDs[t.id] then
				local soldC = H.safeNum(t.soldCopper)
				local itemID = H.safeNum(t.itemID)
				if soldC and soldC > 0 and itemID and itemID > 0 then
					local sufID = H.safeNum(t.suffixID, true) or 0
					local canonSuffix = (sufID ~= 0) and EFE.GetCanonicalSuffixName(sufID) or nil
					if sufID == 0 or canonSuffix ~= nil then
						local pKey = EFE.MakePersonalKey(itemID, canonSuffix)
						if pKey then
							local acc = merged[pKey]
							if not acc then
								acc = {
									itemID = math_floor(itemID),
									canonicalSuffixName = canonSuffix,
									soldCount = 0,
									grossSum = 0,
									netSum = 0,
									grosses = {},
									expireCount = 0,
									cancelCount = 0,
									lastSoldAt = 0,
								}
								merged[pKey] = acc
							end
							local gVal = math_floor(soldC)
							local nVal = math_floor(gVal * (1 - ahCutRate))
							acc.soldCount = acc.soldCount + 1
							acc.grossSum = acc.grossSum + gVal
							acc.netSum = acc.netSum + nVal
							acc.grosses[#acc.grosses + 1] = gVal
							local sAt = math_floor(H.safeNum(t.soldAt) or 0)
							if sAt > acc.lastSoldAt then
								acc.lastSoldAt = sAt
							end
						end
					end
				end
			end
		end
	end

	-- Finalize summary metrics
	local out = {}
	for pKey, acc in pairs(merged) do
		local sold = acc.soldCount
		local exp = acc.expireCount
		local can = acc.cancelCount
		local avgGross = (sold > 0) and math_floor(acc.grossSum / sold + 0.5) or 0
		local medGross = (sold > 0) and (H.trimmedMedianInt(acc.grosses) or avgGross) or 0
		local avgNet = (sold > 0) and math_floor(acc.netSum / sold + 0.5) or 0
		local relPerSale
		if sold == 0 and (exp + can) >= 3 then
			relPerSale = 12.0
		else
			relPerSale = H.clamp((sold + exp + can) / math_max(1, sold), 1.0, 12.0)
		end
		out[pKey] = {
			itemID = acc.itemID,
			canonicalSuffixName = acc.canonicalSuffixName,
			soldCount = sold,
			avgGross = avgGross,
			medianGross = medGross,
			avgNet = avgNet,
			expireCount = exp,
			cancelCount = can,
			personalRelistsPerSale = relPerSale,
			lastSoldAt = acc.lastSoldAt,
		}
	end

	cache.fromDay = fromDay
	cache.todayDay = todayDay
	cache.salesVer = salesVer
	cache.testRev = S.testRev
	cache.index = out
	return out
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
						local minC = H.safeNum(r.liveMinC) or H.safeNum(r.buyCopper) or H.safeNum(r.minC) or 0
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
					local k2 = sufName .. "|" .. bracket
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

	for k1, list in pairs(c1Vals) do
		local n = #list
		if n >= C.PEER_MIN_COHORT then
			local med = H.trimmedMedianFloat(list)
			if med then
				out.cohort1[k1] = {
					mult = H.clamp(med, C.PEER_MULT_MIN, C.PEER_MULT_MAX),
					count = n,
					t12Count = c1T12[k1] or 0,
					isColdStart = ((c1T12[k1] or 0) < C.PEER_MIN_COHORT),
				}
			end
		end
	end

	for k2, list in pairs(c2Vals) do
		local n = #list
		if n >= C.PEER_MIN_COHORT then
			local med = H.trimmedMedianFloat(list)
			if med then
				out.cohort2[k2] = {
					mult = H.clamp(med, C.PEER_MULT_MIN, C.PEER_MULT_MAX),
					count = n,
					t12Count = c2T12[k2] or 0,
					isColdStart = ((c2T12[k2] or 0) < C.PEER_MIN_COHORT),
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

function EFE.ResolveAverageSellPrice(variantCtx, peerTables, personalRec, bracketP75ByKey, minProfitCopper)
	local vc = H.safeTbl(variantCtx) or C.EMPTY_TABLE
	local pRec = H.safeTbl(personalRec)
	local peers = H.safeTbl(peerTables)
	local p75Map = H.safeTbl(bracketP75ByKey)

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

	-- Extract daily representative asks from variant history
	local rawHist = vc.historyDays or vc.history
	local histArr = nil
	if type(rawHist) == "table" then
		histArr = (type(rawHist.days) == "table") and rawHist.days or rawHist
	end
	local dailyVals = {}
	local maxDailyCount = 0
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
	local histDays = #dailyVals
	if histDays == 0 and liveCount > maxDailyCount then
		maxDailyCount = liveCount
	end
	local histMed = H.trimmedMedianInt(dailyVals)

	-- Tier 1: Personal Realized
	local pSold = (pRec and H.safeNum(pRec.soldCount)) or 0
	local pMed = (pRec and H.safeNum(pRec.medianGross)) or 0
	if pSold >= 1 and pMed > 0 then
		local rawSell
		local blendDesc
		if pSold >= 2 and histDays >= 3 and histMed and histMed > 0 then
			rawSell = 0.65 * pMed + 0.35 * histMed
			blendDesc = string_format("65%% Personal (%s, n=%d) + 35%% Ask Hist (%s, %dd)",
				H.formatCopperShort(pMed), pSold, H.formatCopperShort(histMed), histDays)
		elseif pSold == 1 and histDays >= 3 and histMed and histMed > 0 then
			rawSell = 0.40 * pMed + 0.60 * histMed
			blendDesc = string_format("40%% Personal (%s, n=1) + 60%% Ask Hist (%s, %dd)",
				H.formatCopperShort(pMed), H.formatCopperShort(histMed), histDays)
		else
			rawSell = pMed
			blendDesc = string_format("100%% Personal Realized (%s, n=%d)", H.formatCopperShort(pMed), pSold)
		end
		local avgSell = math_floor(rawSell)
		local wallClamped = false
		local wallCap = nil
		if liveCount >= 3 and liveSecondC > 0 then
			wallCap = math_floor(liveSecondC * C.WALL_CLAMP_MULT)
			if wallCap < avgSell then
				avgSell = wallCap
				wallClamped = true
			end
		end
		local maxRelists, depBudget = H.computeStopLossBudget(avgSell, buyCopper, depPerRelist, ahCutRate)
		local lines = {
			"Tier 1: Personal Realized",
			"Math: " .. blendDesc,
		}
		if wallClamped then
			lines[#lines + 1] = string_format("Live Wall Clamp: 98%% of 2nd ask %s -> %s (%d listed)",
				H.formatCopperShort(liveSecondC), H.formatCopperShort(wallCap), liveCount)
		end
		return {
			priceTier = 1,
			priceTierLabel = "Personal Realized",
			priceTierBadge = "T1",
			avgSellCopper = avgSell,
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
			tooltipLines = lines,
		}
	end

	-- Tier 2: Variant Ask History
	local hasAskHistory = (histMed ~= nil and histMed > 0)
		and (histDays >= 3 or (histDays >= 2 and (liveCount >= 2 or (liveSecondC > liveMinC))))
	if hasAskHistory then
		local rawAsk
		local rawDesc
		if liveSecondC > liveMinC and histDays < 3 then
			local depthRef = (liveMedC > 0) and liveMedC or liveSecondC
			rawAsk = math_min(depthRef, liveSecondC)
			rawDesc = string_format("Depth-confirmed ask %s (%dd, 2nd=%s)",
				H.formatCopperShort(rawAsk), histDays, H.formatCopperShort(liveSecondC))
		else
			rawAsk = histMed
			rawDesc = string_format("%d-day trimmed ask median %s", histDays, H.formatCopperShort(histMed))
		end
		local avgSell = math_floor(rawAsk * C.ASK_HAIRCUT)
		local wallClamped = false
		local wallCap = nil
		if liveCount >= 3 and liveSecondC > 0 then
			wallCap = math_floor(liveSecondC * C.WALL_CLAMP_MULT)
			if wallCap < avgSell then
				avgSell = wallCap
				wallClamped = true
			end
		end
		local singleSellerAsk = (maxDailyCount <= 1)
		local maxRelists, depBudget = H.computeStopLossBudget(avgSell, buyCopper, depPerRelist, ahCutRate)
		local lines = {
			"Tier 2: Variant Ask History (ask-only)",
			string_format("Math: %s x 0.90 haircut = %s", rawDesc, H.formatCopperShort(math_floor(rawAsk * C.ASK_HAIRCUT))),
		}
		if wallClamped then
			lines[#lines + 1] = string_format("Live Wall Clamp: 98%% of 2nd ask %s -> %s (%d listed)",
				H.formatCopperShort(liveSecondC), H.formatCopperShort(wallCap), liveCount)
		end
		if singleSellerAsk then
			lines[#lines + 1] = "Caution: Single-Seller Ask (max daily count = 1)"
		end
		return {
			priceTier = 2,
			priceTierLabel = "Variant Ask History",
			priceTierBadge = "T2",
			avgSellCopper = avgSell,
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
			tooltipLines = lines,
		}
	end

	-- Tier 3: Suffix Peer Multiplier (Cohort 1 -> Cohort 2 only, no cross-bracket fallback)
	if suffixID ~= 0 and canonSuffix and baseAnchor > 0 and peers then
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
			if c2Tbl then
				local rec2 = c2Tbl[canonSuffix .. "|" .. bracket]
				if rec2 and (rec2.count or 0) >= C.PEER_MIN_COHORT then
					peerRec = rec2
					peerCohort = 2
					haircut = C.PEER_COHORT2_HAIRCUT
				end
			end
		end
		if peerRec then
			local avgSell = math_floor(baseAnchor * peerRec.mult * haircut)
			local maxRelists, depBudget = H.computeStopLossBudget(avgSell, buyCopper, depPerRelist, ahCutRate)
			local peerTag = peerRec.isColdStart and "Peer Estimate" or "Suffix Peer Multiplier"
			local cohortDesc = (peerCohort == 1) and "Suffix + Bracket + Category" or "Suffix + Bracket"
			local lines = {
				"Tier 3: " .. peerTag,
				string_format("Math: Base anchor %s x %.2fx (%s, n=%d) x %.2f = %s",
					H.formatCopperShort(baseAnchor), peerRec.mult, cohortDesc, peerRec.count, haircut, H.formatCopperShort(avgSell)),
			}
			return {
				priceTier = 3,
				priceTierLabel = "Suffix Peer Multiplier",
				priceTierBadge = "T3",
				avgSellCopper = avgSell,
				testTargetCopper = nil,
				maxRelists = maxRelists,
				depositBudget = depBudget,
				singleSellerAsk = false,
				wallClamped = false,
				wallCap = nil,
				histDays = histDays,
				histMed = histMed,
				maxDailyCount = maxDailyCount,
				peerCohort = peerCohort,
				peerCount = peerRec.count,
				peerMult = peerRec.mult,
				peerHaircut = haircut,
				peerColdStart = (peerRec.isColdStart == true),
				peerLabel = peerTag,
				tooltipLines = lines,
			}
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

	local lines = {
		"Tier 4: Test the Market (thin/unproven variant)",
		string_format("Test Target: %s (raw %s, bracket cap %s)",
			H.formatCopperShort(testTargetCopper), H.formatCopperShort(rawTarget), H.formatCopperShort(bracketCeiling)),
		string_format("Stop-Loss Plan: max %d relists, deposit budget %s",
			maxRelists, H.formatCopperShort(depositBudget)),
	}
	return {
		priceTier = 4,
		priceTierLabel = "Test the Market",
		priceTierBadge = "T4",
		avgSellCopper = nil,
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
		tooltipLines = lines,
	}
end

---------------------------------------------------------------------------------------------------
-- Acyclic Demand Base (0-90) & Forever Deposit-Burn Metrics
---------------------------------------------------------------------------------------------------

function H.computeStaticDemand(rec, itemID, itemLevel, suffixID, mergedStats, isWearableFn, schoolPowerFn)
	if S.staticDemandFnRefs.isWearable ~= isWearableFn or S.staticDemandFnRefs.schoolPower ~= schoolPowerFn then
		S.staticDemandCache = {}
		S.staticDemandCount = 0
		S.staticDemandFnRefs.isWearable = isWearableFn
		S.staticDemandFnRefs.schoolPower = schoolPowerFn
	end

	local iid = H.safeNum(itemID) or (rec and (H.safeNum(rec.id) or H.safeNum(rec.itemID)))
	local ilv = H.safeNum(itemLevel) or (rec and H.safeNum(rec.ilvl)) or 0
	local suf = H.safeNum(suffixID, true) or 0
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

	local minPower = math_max(3, math_floor(effLv * 0.25))
	local minTankPower = math_max(20, math_floor(effLv * 1.5))

	local matchedClassSet = {}
	local matchedRoleSet = {}
	local peakRatio = 0
	local peakSchool = nil
	local peakRole = nil

	if rec and type(isWearableFn) == "function" and type(schoolPowerFn) == "function" then
		local isCloth = (cat == "cloth")
		local needsDefForTank = (cat ~= nil and C.TANK_DEF_GUARD_CATS[cat] == true)
		local schoolPowerCache = {}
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
	for ci = 1, #C.CLASS_ORDER do
		local cf = C.CLASS_ORDER[ci]
		if matchedClassSet[cf] then
			classes[#classes + 1] = cf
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
		local settled = (H.safeNum(personalRec.soldCount) or 0)
			+ (H.safeNum(personalRec.expireCount) or 0)
			+ (H.safeNum(personalRec.cancelCount) or 0)
		local pRel = H.safeNum(personalRec.personalRelistsPerSale)
		if settled >= 3 and pRel and pRel > 0 then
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

function EFE.ComputeDepositMetrics(vendorSell, buyCopper, targetPrice, durationHours, expRelists, isNeutral)
	local buyC = math_max(0, math_floor(H.safeNum(buyCopper) or 0))
	local targetC = math_max(0, math_floor(H.safeNum(targetPrice) or 0))
	local hours = H.normalizeDuration(durationHours)
	local relists = H.safeNum(expRelists)
	if not relists or relists <= 0 then relists = 1.0 end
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
		}
	end

	vs = math_floor(vs)
	local depPerRelist = H.computeForeverDeposit(vs, 1, hours, neutral)
	local expDepositBurn = math_floor(depPerRelist * relists)
	local netProfit = grossMargin - expDepositBurn
	local roiPct = (buyC > 0) and (netProfit / buyC * 100) or 0
	local dmr = (grossMargin > 0) and (expDepositBurn / grossMargin) or 9.99
	local isDepositTrap = (dmr > C.DEFAULTS.dmrTrapThreshold)
		or (grossMargin <= 0)
		or (depPerRelist > grossMargin * 0.25)

	local depositBonus
	if dmr <= 0.10 then
		depositBonus = 10
	elseif dmr >= 0.35 then
		depositBonus = 0
	else
		depositBonus = math_floor((0.35 - dmr) / 0.25 * 10 + 0.5)
	end

	return {
		vendorSell = vs,
		depPerRelist = depPerRelist,
		expRelists = relists,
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
	local baseMarketValue = (snapRec and H.safeNum(snapRec.marketValue)) or mktPrice or 0

	local info = {
		salesPerDay = salesPerDay,
		baseListed = math_floor(baseListed),
		baseMarketValue = math_floor(baseMarketValue),
	}
	cacheByItem[itemID] = info
	return info
end

function H.evaluateCraftedItem(itemID, econKey, craftCache, ad)
	local cached = craftCache[itemID]
	if cached ~= nil then
		return cached
	end
	local rbo = H.safeTbl(ns.RECIPES_BY_OUTPUT)
	local recList = rbo and H.safeTbl(rbo[itemID]) or nil
	local hasRecipe = false
	local bestCost = nil
	if recList and #recList > 0 then
		local smartFn = ns.ComputeSmartCraftCost
		for i = 1, #recList do
			local rec = H.safeTbl(recList[i])
			if rec and not rec.isEnchant then
				hasRecipe = true
				if type(smartFn) == "function" and type(rec.reagents) == "table" then
					local ok, cCost = pcall(smartFn, rec.reagents, rec.numMade, itemID, {
						subCraftMode = "buy_only",
						econKey = econKey,
					})
					local cNum = ok and H.safeNum(cCost) or nil
					if cNum and cNum > 0 then
						if not bestCost or cNum < bestCost then
							bestCost = cNum
						end
					end
				end
			end
		end
	end

	local poolCount = 1
	local expectedCost = bestCost
	if hasRecipe and ad and type(ad.GetCraftSuffixPool) == "function" then
		local ok, pool = pcall(ad.GetCraftSuffixPool, itemID)
		local pt = ok and H.safeTbl(pool) or nil
		local pc = pt and H.safeNum(pt.count) or nil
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

function H.rowPassesReadyGate(row, opts)
	if not row or row.isLive ~= true then return false end
	if (row.priceTier or 4) > 3 then return false end
	if row.depositUnknown == true then return false end
	if opts.hideDepositTraps ~= false and row.isDepositTrap == true then return false end
	if row.isCraftedGlut == true then return false end
	local maxBuy = opts.maxBuyCopper
	if maxBuy == nil then maxBuy = C.DEFAULTS.maxBuyCopper end
	if maxBuy > 0 and row.buyCopper > maxBuy then return false end
	local minProf = opts.minProfitCopper
	if minProf == nil then minProf = C.DEFAULTS.minProfitCopper end
	if row.netProfit == nil or row.netProfit < minProf then return false end
	local minRoi = opts.minRoiPct
	if minRoi == nil then minRoi = C.DEFAULTS.minRoiPct end
	if row.roiPct == nil or row.roiPct < minRoi then return false end
	return true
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

	local adb = H.safeTbl(ns.ArmoryDB)
	local ad = H.safeTbl(ns.ArmoryData)
	local store = H.getStore()

	local pricesEpoch = (adb and type(adb.GetPricesEpoch) == "function" and econKey) and adb.GetPricesEpoch(econKey) or 0
	local priceDataRev = (type(ns.GetPriceDataRevision) == "function") and ns.GetPriceDataRevision() or 0
	local salesVer = (store and H.safeNum(store.ahSalesVersion)) or 0

	local cacheKey = string_format("%s|%s|%s|%s|%d|%d|%d",
		tostring(econKey or ""),
		tostring(pricesEpoch),
		tostring(priceDataRev),
		tostring(salesVer),
		durationHours,
		S.testRev,
		minProfitCopper)

	return {
		ctx = c,
		econKey = econKey,
		durationHours = durationHours,
		minProfitCopper = minProfitCopper,
		priceBank = c.priceBank,
		adb = adb,
		ad = ad,
		pricesEpoch = pricesEpoch,
		priceDataRev = priceDataRev,
		salesVer = salesVer,
		cacheKey = cacheKey,
		stage = "loading",
	}
end

function H.initPass1State(st)
	local adb = st.adb
	local ad = st.ad
	local econKey = st.econKey
	local isNeutral, ahCutRate = H.resolveNeutralAndCut(econKey)
	local scanMeta = (adb and type(adb.GetScanMeta) == "function" and econKey) and adb.GetScanMeta(econKey) or C.EMPTY_TABLE
	local cursor = (adb and type(adb.GetRawPriceCursor) == "function" and econKey) and adb.GetRawPriceCursor(econKey) or nil
	local se = H.safeTbl(ns.SniperEngine)

	st.nowTs = H.nowTimestamp()
	st.isNeutral = isNeutral
	st.ahCutRate = ahCutRate
	st.scanMeta = scanMeta
	st.cursor = cursor
	st.personalIndex = econKey and EFE.BuildPersonalHistoryIndex(econKey) or {}
	st.getVendorSellFn = ns.GetLinkVerifiedVendorSell or (se and se.GetLinkVerifiedVendorSell)

	st.candidates = {}
	st.candByCanonKey = {}
	st.staleVariants = 0
	st.uniqueScanDaysSet = {}
	st.distinctScanDays = 0
	st.maxVariantHistDays = 0
	st.p1Idx = 1
	st.cursorHasData = (cursor ~= nil and type(cursor.prices) == "table" and type(cursor.keys) == "table"
		and ad ~= nil and type(ad.GetItem) == "function")
	st.cursorCount = st.cursorHasData and (cursor.count or #cursor.keys) or 0
	st.completeSeq = (cursor and cursor.completeSeq) or 0

	st.baseDemandCache = {}
	st.noSuffixAskByItem = {}
	st.liveVariantsByItem = {}
	st.asksByBracket = {}
	st.bracketP75ByKey = nil
	st.peerTables = nil
	st.craftCache = {}
	st.p2aIdx = 1
	st.p2bIdx = 1
	st.p3Idx = 1
	st.p4Idx = 1
	st.p5Idx = 1

	st.rows = {}
	st.rowsByKey = {}
	st.tierCounts = { [1] = 0, [2] = 0, [3] = 0, [4] = 0 }
	st.trapCount = 0
	st.depositUnknownCount = 0
	st.craftedGlutCount = 0
	st.readyFlips = 0
	st.goldPotential = 0
	st.readyGateOpts = {
		maxBuyCopper = C.DEFAULTS.maxBuyCopper,
		minProfitCopper = st.minProfitCopper,
		minRoiPct = C.DEFAULTS.minRoiPct,
		hideDepositTraps = C.DEFAULTS.hideDepositTraps,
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
	local itemRec = ad.GetItem(itemID)
	local cat = itemRec and EFE.GetCategory(itemRec) or nil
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
	local effLv = H.getEffectiveReqLevel(itemRec)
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
	local liveMinC = (liveStats and H.safeNum(liveStats.minC)) or copper
	local liveMedC = (liveStats and H.safeNum(liveStats.medC)) or 0
	local liveSecondC = (liveStats and H.safeNum(liveStats.secondC)) or 0
	local liveCount = (liveStats and H.safeNum(liveStats.count)) or 1
	local hasDepth = (liveStats and liveStats.hasDepth == true) or false

	local link = (type(ad.BuildLink) == "function") and ad.BuildLink(itemID, itemLevel or 0, suf) or ("item:" .. tostring(itemID))
	local vendorSell = nil
	if type(st.getVendorSellFn) == "function" then
		local okV, vs = pcall(st.getVendorSellFn, itemID, link, false)
		if okV then
			vendorSell = H.safeNum(vs)
		end
	end
	local depositUnknown = (vendorSell == nil)
	local depPerRelist = nil
	if not depositUnknown then
		vendorSell = math_floor(vendorSell)
		depPerRelist = H.computeForeverDeposit(vendorSell, 1, st.durationHours, st.isNeutral)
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
		equipLoc = itemRec.equipLoc or "",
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
		liveCount = math_max(1, math_floor(liveCount)),
		activeCount = math_max(1, math_floor(liveCount)),
		hasDepth = hasDepth,
		dayNum = dayNum,
		seenSeq = seenSeq,
		historyDays = histDaysArr,
		vendorSell = vendorSell,
		depositUnknown = depositUnknown,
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

function H.finalizeDatasetResult(st)
	local lastScanAt = H.safeNum(st.scanMeta.lastScanAt) or 0
	local scanAgeSec = (lastScanAt > 0 and st.nowTs >= lastScanAt) and (st.nowTs - lastScanAt) or nil

	local dataset = {
		econKey = st.econKey,
		isNeutral = st.isNeutral,
		ahCutRate = st.ahCutRate,
		durationHours = st.durationHours,
		minProfitCopper = st.minProfitCopper,
		pricesEpoch = st.pricesEpoch,
		priceDataRev = st.priceDataRev,
		salesVersion = st.salesVer,
		testRev = S.testRev,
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
		readyFlips = st.readyFlips,
		goldPotential = st.goldPotential,
		bracketP75ByKey = st.bracketP75ByKey,
		peerTables = st.peerTables,
		rows = st.rows,
		rowsByKey = st.rowsByKey,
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
		local ad = st.ad
		if ad then
			local loaded = (type(ad.IsLoaded) == "function" and ad.IsLoaded() == true)
			if not loaded then
				if allowYield and type(ad.EnsureLoadedStep) == "function" then
					local okS, done, pct = pcall(ad.EnsureLoadedStep, C.ASYNC_BUDGET_MS)
					if okS and not done then
						emitProgress(0.02 + 0.16 * (H.safeNum(pct) or 0), "loading")
						return false, nil
					elseif not okS and type(ad.EnsureLoaded) == "function" then
						pcall(ad.EnsureLoaded)
					end
				elseif type(ad.EnsureLoaded) == "function" then
					pcall(ad.EnsureLoaded)
				end
			end
		end
		H.initPass1State(st)
		st.stage = "pass1"
		if allowYield and profilerFn and (profilerFn() - startMs) >= C.ASYNC_BUDGET_MS then
			emitProgress(0.18, "loading")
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
				emitProgress(0.20 + 0.25 * (st.p1Idx / math_max(1, cursorCount)), "pass1")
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
				emitProgress(0.45 + 0.08 * (st.p2aIdx / math_max(1, nCand)), "pass2a")
				return false, nil
			end
		end

		local bracketP75ByKey = {}
		for bKey, bList in pairs(st.asksByBracket) do
			local n = #bList
			if n >= 4 then
				table_sort(bList)
				bracketP75ByKey[bKey] = bList[math_ceil(0.75 * n)]
			end
		end
		st.bracketP75ByKey = bracketP75ByKey
		st.stage = "pass2b"
	end

	if st.stage == "pass2b" then
		while st.p2bIdx <= nCand do
			local cand = candidates[st.p2bIdx]
			local iid = cand.itemID
			local anchor = st.noSuffixAskByItem[iid]
			if not anchor or anchor <= 0 then
				local siblings = st.liveVariantsByItem[iid]
				if siblings and #siblings > 1 then
					local otherAsks = {}
					for si = 1, #siblings do
						local sib = siblings[si]
						if sib.variantKey ~= cand.variantKey and sib.buyCopper > 0 then
							otherAsks[#otherAsks + 1] = sib.buyCopper
						end
					end
					if #otherAsks > 0 then
						anchor = H.medianInt(otherAsks)
					end
				end
			end
			if not anchor or anchor <= 0 then
				anchor = cand._baseInfo.baseMarketValue or 0
			end
			cand.baseAnchorCopper = anchor

			local pRec = EFE.GetPersonalRecord(st.personalIndex, iid, cand.suffixID)
			cand._personalRec = pRec
			local t12 = EFE.ResolveAverageSellPrice(cand, nil, pRec, st.bracketP75ByKey, st.minProfitCopper)
			if t12.priceTier <= 2 then
				cand._priceRes = t12
				cand.priceTier = t12.priceTier
				cand.avgSellCopper = t12.avgSellCopper
			end

			st.p2bIdx = st.p2bIdx + 1
			if budgetReached(1) then
				emitProgress(0.53 + 0.09 * (st.p2bIdx / math_max(1, nCand)), "pass2b")
				return false, nil
			end
		end
		st.stage = "pass2c"
	end

	if st.stage == "pass2c" then
		st.peerTables = EFE.ComputeSuffixPeerMultipliers(candidates)
		st.stage = "pass3"
		if budgetReached(20) then
			emitProgress(0.64, "pass2c")
			return false, nil
		end
	end

	if st.stage == "pass3" then
		while st.p3Idx <= nCand do
			local cand = candidates[st.p3Idx]
			if not cand._priceRes then
				local res = EFE.ResolveAverageSellPrice(cand, st.peerTables, cand._personalRec, st.bracketP75ByKey, st.minProfitCopper)
				cand._priceRes = res
				cand.priceTier = res.priceTier
				cand.avgSellCopper = res.avgSellCopper
			end
			st.p3Idx = st.p3Idx + 1
			if budgetReached(1) then
				emitProgress(0.64 + 0.08 * (st.p3Idx / math_max(1, nCand)), "pass3")
				return false, nil
			end
		end
		st.stage = "pass4"
	end

	if st.stage == "pass4" then
		-- BeginEval/EndEval strictly scoped inside this slice so evalDepth == 0 across yields & cancellations
		local evalStarted = false
		if type(ns.BeginEval) == "function" then
			local okB = pcall(ns.BeginEval, st.priceBank)
			evalStarted = (okB == true)
		end
		local hitBudget = false
		local okPass4 = pcall(function()
			while st.p4Idx <= nCand do
				local cand = candidates[st.p4Idx]
				local cInfo = H.evaluateCraftedItem(cand.itemID, econKey, st.craftCache, st.ad)
				cand.hasRecipe = cInfo.hasRecipe
				cand.craftCost = cInfo.craftCost
				cand.baseCraftCost = cInfo.baseCraftCost
				cand.craftPoolCount = cInfo.craftPoolCount
				local avgSell = cand.avgSellCopper
				cand.isCraftedGlut = cInfo.hasRecipe and (
					(cand._baseInfo.baseListed >= C.CRAFT_GLUT_SUPPLY_MIN)
					or (cInfo.craftCost ~= nil and cInfo.craftCost > 0
						and avgSell ~= nil and avgSell > 0
						and cInfo.craftCost < avgSell * C.CRAFT_GLUT_COST_RATIO)
				)
				st.p4Idx = st.p4Idx + 1
				if st.p4Idx <= nCand and budgetReached(2) then
					hitBudget = true
					break
				end
			end
		end)
		if evalStarted and type(ns.EndEval) == "function" then
			pcall(ns.EndEval)
		end
		if not okPass4 then
			for i = 1, nCand do
				local cand = candidates[i]
				if cand.hasRecipe == nil then
					cand.hasRecipe = false
					cand.craftPoolCount = 1
					cand.isCraftedGlut = false
				end
			end
			st.p4Idx = nCand + 1
		elseif hitBudget and st.p4Idx <= nCand then
			emitProgress(0.72 + 0.08 * (st.p4Idx / math_max(1, nCand)), "pass4")
			return false, nil
		end
		st.stage = "pass5"
	end

	if st.stage == "pass5" then
		while st.p5Idx <= nCand do
			local i = st.p5Idx
			local cand = candidates[i]
			local pRes = cand._priceRes
			local pRec = cand._personalRec
			local bInfo = cand._baseInfo
			local dRes = H.computeDemandBaseWithIlvl(cand.itemRec, cand.itemID, cand.itemLevel, cand.suffixID, bInfo.salesPerDay, cand.liveCount, cand.isCraftedGlut)
			local expRelists, expRelistsSource = H.computeExpectedRelists(dRes.demandBase, bInfo.salesPerDay, pRec)
			local targetEvalPrice = pRes.avgSellCopper or pRes.testTargetCopper or 0
			local depRes = EFE.ComputeDepositMetrics(cand.vendorSell, cand.buyCopper, targetEvalPrice, st.durationHours, expRelists, st.isNeutral)
			local demandScore = dRes.demandBase + depRes.depositBonus

			local suffixPremium = nil
			if cand.suffixID == 0 then
				suffixPremium = 1.0
			elseif pRes.avgSellCopper and pRes.avgSellCopper > 0 and cand.baseAnchorCopper and cand.baseAnchorCopper > 0 then
				suffixPremium = pRes.avgSellCopper / cand.baseAnchorCopper
			end

			local row = {
				variantKey = cand.variantKey,
				itemID = cand.itemID,
				itemLevel = cand.itemLevel,
				baseIlvl = cand.baseIlvl,
				suffixID = cand.suffixID,
				canonicalSuffixName = cand.canonicalSuffixName,
				extensionKey = cand.extensionKey,
				extensionLabel = cand.extensionLabel,
				baseName = cand.baseName,
				name = cand.name,
				quality = cand.quality,
				icon = cand.icon,
				equipLoc = cand.equipLoc,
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
				histDays = pRes.histDays or 0,
				histMed = pRes.histMed,
				maxDailyCount = pRes.maxDailyCount or 0,
				dayNum = cand.dayNum,
				seenSeq = cand.seenSeq,
				priceTier = pRes.priceTier,
				priceTierLabel = pRes.priceTierLabel,
				priceTierBadge = pRes.priceTierBadge,
				avgSellCopper = pRes.avgSellCopper,
				testTargetCopper = pRes.testTargetCopper,
				targetEvalPrice = targetEvalPrice,
				baseAnchorCopper = cand.baseAnchorCopper,
				suffixPremium = suffixPremium,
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
				personalMedianGross = pRec and pRec.medianGross or nil,
				personalExpireCount = pRec and pRec.expireCount or 0,
				personalCancelCount = pRec and pRec.cancelCount or 0,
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
				depositUnknown = depRes.depositUnknown,
				durationHours = st.durationHours,
				isNeutral = st.isNeutral,
				ahCutRate = depRes.ahCutRate,
				depPerRelist = depRes.depPerRelist,
				expRelists = expRelists,
				expRelistsSource = expRelistsSource,
				expDepositBurn = depRes.expDepositBurn,
				grossMargin = depRes.grossMargin,
				netProfit = depRes.netProfit,
				roiPct = depRes.roiPct,
				dmr = depRes.dmr,
				isDepositTrap = depRes.isDepositTrap,
				maxRelists = pRes.maxRelists,
				depositBudget = pRes.depositBudget,
			}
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
			if row.isReadyFlip then
				st.readyFlips = st.readyFlips + 1
				st.goldPotential = st.goldPotential + (row.netProfit or 0)
			end

			st.p5Idx = i + 1
			if st.p5Idx <= nCand and budgetReached(2) then
				emitProgress(0.80 + 0.18 * (st.p5Idx / math_max(1, nCand)), "pass5")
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

function EFE.BuildDatasetAsync(ctx, onDone, onProgress)
	S.asyncToken = S.asyncToken + 1
	local myToken = S.asyncToken
	local st = H.createBuildState(ctx)

	if st.ctx.forceRebuild ~= true and S.datasetCache and S.datasetCache.cacheKey == st.cacheKey then
		local cachedDs = S.datasetCache.dataset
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
		return S.datasetCache.dataset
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
	local readyGateOpts = {
		maxBuyCopper = C.DEFAULTS.maxBuyCopper,
		minProfitCopper = minProfit,
		minRoiPct = C.DEFAULTS.minRoiPct,
		hideDepositTraps = C.DEFAULTS.hideDepositTraps,
	}

	local patched = 0
	local rows = ds.rows
	for i = 1, #rows do
		local row = rows[i]
		if row and row.depositUnknown == true and row.itemID and itemIDSet[row.itemID] == true then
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
					row.testTargetCopper = testTargetCopper
					row.targetEvalPrice = testTargetCopper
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
					vs, buyCopper, row.targetEvalPrice or 0, row.durationHours, row.expRelists, row.isNeutral
				)
				row.vendorSell = depRes.vendorSell
				row.depositUnknown = false
				row.depPerRelist = depRes.depPerRelist
				row.expDepositBurn = depRes.expDepositBurn
				row.grossMargin = depRes.grossMargin
				row.netProfit = depRes.netProfit
				row.roiPct = depRes.roiPct
				row.dmr = depRes.dmr
				row.isDepositTrap = depRes.isDepositTrap
				row.depositBonus = depRes.depositBonus
				row.demandScore = (row.demandBase or 0) + (depRes.depositBonus or 0)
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
					goldPotential = goldPotential + (row.netProfit or 0)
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
	local gateOpts = {
		maxBuyCopper = maxBuy,
		minProfitCopper = minProf,
		minRoiPct = minRoi,
		hideDepositTraps = (fo.hideDepositTraps ~= false),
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
				b.goldPotential = b.goldPotential + (r.netProfit or 0)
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
			sufPrem = H.medianFloat(b.suffixRatios)
		else
			sufPrem = nil
		end
		out[i] = {
			key = b.key,
			label = b.label,
			groupBy = mode,
			order = b.order,
			activeVariants = b.activeVariants,
			medianAsk = H.medianInt(b.asks),
			avgSellCopper = H.medianInt(b.avgSells),
			suffixPremium = sufPrem,
			trapCount = b.trapCount,
			trapSharePct = (b.activeVariants > 0) and (b.trapCount / b.activeVariants * 100) or 0,
			readyFlips = b.readyFlips,
			goldPotential = b.goldPotential,
			tier4Count = b.tier4Count,
			tierCounts = b.tierCounts,
		}
	end

	local sortOpts = H.safeTbl(fo.sortOpts)
	local sortCol = (sortOpts and H.safeStr(sortOpts.col)) or "goldPotential"
	local sortAsc = (sortOpts and sortOpts.asc == true) or false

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
	local hideGlut = (fo.hideCraftedGlut == true)
	local readyOnly = (fo.readyOnly == true)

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

	local out = {}
	for i = 1, #rows do
		local r = H.safeTbl(rows[i])
		if r and r.isLive == true then
			local ok = true
			if bracketF ~= "all" and bracketF ~= "" and r.levelBracket ~= bracketF then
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
			if ok and hideTraps and (r.isDepositTrap == true or r.depositUnknown == true) then
				ok = false
			end
			if ok and hideGlut and r.isCraftedGlut == true then
				ok = false
			end
			if ok and readyOnly and not H.rowPassesReadyGate(r, {
				maxBuyCopper = maxBuy,
				minProfitCopper = minProf,
				minRoiPct = minRoi,
				hideDepositTraps = hideTraps,
			}) then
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
					if r.netProfit == nil or r.netProfit < minProf then
						ok = false
					end
					if ok and (r.roiPct == nil or r.roiPct < minRoi) then
						ok = false
					end
				end
			end
			if ok and search ~= "" then
				local hay = string_lower(table_concat({
					r.name or "",
					r.catFullLabel or "",
					r.bracketLabel or "",
					tostring(r.itemID or ""),
				}, " "))
				if not string_find(hay, search, 1, true) then
					ok = false
				end
			end
			if ok then
				out[#out + 1] = r
			end
		end
	end

	local col = H.safeStr(so.col) or "netProfit"
	local asc = (so.asc == true)
	table_sort(out, function(a, b)
		local cmp = H.compareWithNilLast(a[col], b[col], asc)
		if cmp ~= 0 then return cmp < 0 end
		return tostring(a.variantKey or "") < tostring(b.variantKey or "")
	end)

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
		local ad = H.safeTbl(ns.ArmoryData)
		local baseName = nil
		if ad and type(ad.IsLoaded) == "function" and ad.IsLoaded() and type(ad.GetItem) == "function" then
			local rec = ad.GetItem(itemID)
			baseName = rec and H.safeStr(rec.name) or nil
		end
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
	S.datasetCache = nil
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
	S.datasetCache = nil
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
	S.datasetCache = nil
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
	S.datasetCache = nil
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
	S.datasetCache = nil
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
										local gross = H.safeNum(extra.gross) or H.safeNum(row.unit) or 0
										local rowTotal = H.safeNum(row.total, true) or 0
										t.status = "sold"
										t.soldCopper = math_floor(gross)
										t.soldAt = math_floor(eventTs)
										t.netRealized = math_floor(rowTotal) - (H.safeNum(t.buyCopper) or 0) - (H.safeNum(t.depositSpent) or 0)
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
		S.datasetCache = nil
	end
	return summary
end

function EFE.Invalidate()
	S.asyncToken = S.asyncToken + 1
	S.datasetCache = nil
	S.personalCacheByEcon = {}
	S.canonicalSuffixMap = nil
	return true
end
