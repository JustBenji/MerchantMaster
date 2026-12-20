-- MerchantMaster: Shared Zero-Allocation Crafted Supply Elasticity & Arbitrage Core (Lua 5.1, Pure ASCII)
-- Unifies Recipe Moat Tier Elasticity (mk-12), Leveling-Byproduct Classifier V5 (mk-11 + mpSrc patch),
-- Role-Aware Normalized Reagent & Craft Cost (mk-16 + mk-18 CD/M2+ sub-craft guard + MarketDefenseCore),
-- Strict 6-Gate Below-Mat Bargain Predicate (mk-9/mk-10/mk-15/mk-20), and Hard Salvage Floors (mk-17 G4).
-- Hard Invariants: +0.000000 KB steady-state GC, OP_SETGLOBAL = 0, top-level locals < 190,
-- maxUpvalues <= 40, maxActiveLocals <= 150, 0 SavedVariables schema changes, pure ASCII.

local _, ns = ...
if type(ns) ~= "table" then
	ns = {}
end

local type = type
local pairs = pairs
local ipairs = ipairs
local tonumber = tonumber
local mfloor = math.floor
local mceil = math.ceil
local mlog = math.log
local mexp = math.exp
local mabs = math.abs
local mmax = math.max
local mmin = math.min
local strbyte = string.byte
local strfind = string.find
local HUGE = math.huge

local issecretvalue = _G and _G.issecretvalue
local issecrettable = _G and _G.issecrettable

-- Moat Tier additive integer bitmask constants (mk-12, pure Lua 5.1, zero bit-lib)
local MBIT_OPEN_TRAINER = 1
local MBIT_OPEN_VENDOR  = 2
local MBIT_AH_PATTERN   = 4
local MBIT_CAMP_FAVOR   = 8
local MBIT_QUEST_LOCK   = 16
local MBIT_DROP_BOP     = 32
local MBIT_CAMP_REP     = 64
local MBIT_WORLD_REP    = 128
local MBIT_BOP_REAGENT  = 256
local MBIT_CD_DAILY     = 512
local MBIT_CD_SHORT     = 1024
local MBIT_PROF_SPEC    = 2048
local MBIT_DUNGEON_SF   = 4096
local MBIT_CAMP_STATION = 8192

-- Reagent normalization bitmask flags (pure Lua 5.1 additive powers of 2, zero alloc)
local RFLAG_VENDOR_CAP   = 1
local RFLAG_FOREVER_CAP  = 2
local RFLAG_LOWBALL_TRIM = 4
local RFLAG_SPIKED       = 8
local RFLAG_THIN_SUPPORT = 16
local RFLAG_SUBCRAFT_CAP = 32
local RFLAG_DEPTH_STALE  = 64
local RFLAG_CRASH_48H    = 128
local RFLAG_LOW_TRUST    = 256
local RFLAG_LIMITED_SKIP = 512

-- Grouped calibrated constants (keeps upvalue count well below 40)
local C = {
	MOAT_CD_DAILY_SEC   = 43200, -- 12h+ daily/multiday supply cap (captures all 23h..95h CDs)
	SUBCRAFT_MAX_CD_SEC = 3600,  -- Strictly < 3600s AND moatTier <= 1 (preserves Mooncloth / Salt / Essences)
	SUBCRAFT_MAX_DEPTH  = 4,
	SUBCRAFT_FLOOR_MULT = 1.15,
	MAD_SCALE           = 1.4826,
	IQR_SCALE           = 0.7413,
	SIGMA_LO            = 0.12,
	SIGMA_HI            = 0.65,
	SIGMA_FALLBACK      = 0.25,
	STALE_DEPTH_DIFF    = 0.15,
	DUST_TRIM_SHARE     = 0.02,
	DUST_NEXT_RATIO     = 0.70,
	DUST_P25_RATIO      = 0.65,
	CRASH_48H_MULT      = 0.85,  -- <= -15% 48h reagent drop kill switch
	BM_FACTION_MULT     = 0.80,  -- X >= 20% below normCraftC (Faction AH, Conflict M5/C3)
	BM_NEUTRAL_MULT     = 0.70,  -- X >= 30% below normCraftC (Neutral AH)
	BM_OUT_BODY_MULT    = 0.92,  -- spotC <= 0.92 * outMed7d
	BM_MAX_IQR_RATIO    = 2.50,  -- q75 / q25 <= 2.50
	BM_MIN_DS7D         = 5.0,
	BM_BOE_MIN_SPD      = 0.25,
	BM_BOE_MAX_SUPPLY   = 10,
	BM_MIN_BUY_C        = 5000,  -- 0.50g minimum ticket
	BM_MAX_DEP8_RATIO   = 0.03,
	BM_FLOOR_DEP8_RATIO = 0.12,
	BM_FLOOR_REC_PCT    = 50.0,
	BM_EXIT_CRAFT_MULT  = 0.95,
	BM_EXIT_OUT_MULT    = 0.98,
	DUNGEON_SF = {
		[543]  = true, -- Black Forge (BRD)
		[623]  = true, -- Black Anvil (BRD)
		[663]  = true, -- Alchemy Lab (Scholomance / BWL)
		[1362] = true, -- Icebellow Anvil (Naxxramas)
	},
	MOAT_TIER_LABELS = {
		[0] = "M0 OPEN",
		[1] = "M1 AH",
		[2] = "M2 GATE",
		[3] = "M3 CAP",
	},
	HIGH_DUMP_PROFS = {
		tailoring = true,
		leatherworking = true,
		blacksmithing = true,
		firstaid = true,
	},
	RAW_LEATHER_UPCYCLES = {
		[2319] = true, -- Medium Leather
		[4234] = true, -- Heavy Leather
		[4304] = true, -- Thick Leather
		[8170] = true, -- Rugged Leather
	},
	DE_EXCLUDED_EQ = {
		[""] = true,
		INVTYPE_BODY = true,
		INVTYPE_TABARD = true,
		INVTYPE_TRINKET = true,
		INVTYPE_BAG = true,
		INVTYPE_AMMO = true,
		INVTYPE_QUIVER = true,
		INVTYPE_THROWN = true,
	},
	DE_EXCLUDED_INV = {
		[0] = true,  -- non-equip
		[4] = true,  -- INVTYPE_BODY
		[12] = true, -- INVTYPE_TRINKET
		[18] = true, -- INVTYPE_BAG
		[19] = true, -- INVTYPE_TABARD
		[24] = true, -- INVTYPE_AMMO
		[25] = true, -- INVTYPE_THROWN
		[27] = true, -- INVTYPE_QUIVER
	},
}

-- Pre-allocated module-level scratch & lazy-cache tables (+0.000000 KB steady GC)
local S = {
	ratios     = { 0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0 },
	rg         = { 0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0 },
	h7         = { 0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0 },
	dev        = { 0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0 },
	subVisited = {},
	normOut    = {},
	outNorm    = {},
	bmCraftOut = {},
	staticScore = {},
	staticBlock = {},
	staticRec   = {},
	fallbackByOut = nil,
	lastEconRaw = nil,
	lastEconNeutral = false,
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
	if x < lo then return lo end
	if x > hi then return hi end
	return x
end

local function roundCopper(x)
	local c = mfloor(x + 0.5)
	return (c >= 1) and c or 1
end

local function hasBit(mask, bit)
	if not isFinite(mask) or not isFinite(bit) or bit <= 0 then
		return false
	end
	return (mfloor(mask / bit) % 2) == 1
end

local function insertionSort(buf, n)
	for i = 2, n do
		local v = buf[i]
		local j = i - 1
		while j >= 1 and buf[j] > v do
			buf[j + 1] = buf[j]
			j = j - 1
		end
		buf[j + 1] = v
	end
end

local function insertionSortAndMedian(buf, n)
	insertionSort(buf, n)
	local mid = mfloor((n + 1) * 0.5)
	if (n % 2) == 1 then
		return buf[mid]
	end
	return (buf[mid] + buf[mid + 1]) * 0.5
end

-- Hyndman-Fan Type 7 linear interpolation on sorted buf[1..n]
local function quantileSorted(buf, n, frac)
	if n <= 1 then return buf[1] end
	local idx = 1.0 + frac * (n - 1)
	local lo = mfloor(idx)
	local hi = mceil(idx)
	if lo == hi then return buf[lo] end
	return buf[lo] + (buf[hi] - buf[lo]) * (idx - lo)
end

-- Lazily resolves ns.RECIPES_BY_OUTPUT (builds a compatible index if Calculators.lua was not loaded)
local function getRecipesByOutput()
	local rbo = ns.RECIPES_BY_OUTPUT
	if type(rbo) == "table" then
		return rbo
	end
	if S.fallbackByOut ~= nil then
		return S.fallbackByOut
	end
	local recs = ns.RECIPES
	if type(recs) ~= "table" then
		return nil
	end
	local idx = {}
	for i = 1, #recs do
		local rec = recs[i]
		if rec and rec.outputItemID and rec.outputItemID > 0 and not rec.isEnchant then
			local list = idx[rec.outputItemID]
			if not list then
				list = {}
				idx[rec.outputItemID] = list
			end
			list[#list + 1] = rec
		end
	end
	S.fallbackByOut = idx
	return idx
end

local function readRungPQ(r)
	if not readableVal(r) or type(r) ~= "table" then
		return 0, 0
	end
	local p = r.price
	if p == nil then p = r.p end
	if p == nil then p = r.unitPrice end
	if p == nil then p = r[1] end
	if not isFinite(p) or p <= 0 then p = 0 end

	local q = r.qty
	if q == nil then q = r.q end
	if q == nil then q = r.quantity end
	if q == nil then q = r[2] end
	if not isFinite(q) or q <= 0 then q = 0 end
	return p, q
end

local function hasBoPOrSelfReagent(rec, itemID, itemBop)
	local rgs = rec.reagents or rec.r
	if type(rgs) ~= "table" or #rgs == 0 then
		return true
	end
	for i = 1, #rgs do
		local rg = rgs[i]
		local rgID = rg and (rg[1] or rg.itemID or rg.id) or nil
		if not rgID or rgID == itemID or (itemBop and itemBop[rgID] == true) then
			return true
		end
	end
	return false
end

local function currentEpoch(explicitNow)
	if isFinite(explicitNow) and explicitNow > 0 then
		return mfloor(explicitNow)
	end
	if _G and type(_G.time) == "function" then
		local t = _G.time()
		if isFinite(t) and t > 0 then return mfloor(t) end
	end
	if _G and type(_G.os) == "table" and type(_G.os.time) == "function" then
		local t = _G.os.time()
		if isFinite(t) and t > 0 then return mfloor(t) end
	end
	return 0
end

local function getActiveDB()
	if type(ns.GetDB) == "function" then
		local db = ns.GetDB()
		if readableVal(db) and type(db) == "table" then
			return db
		end
	end
	local gdb = _G and _G.MerchantMasterDB
	if readableVal(gdb) and type(gdb) == "table" then
		return gdb
	end
	return nil
end

-- Zero-alloc detector for bare "item:<id>" or "|Hitem:<id>|h..." links lacking suffix/bonus/scaling fields
local function isBareItemLink(link)
	if not readableVal(link) or type(link) ~= "string" then
		return true
	end
	local len = #link
	if len < 6 then
		return true
	end
	local startPos = nil
	if strbyte(link, 1) == 105 and strbyte(link, 2) == 116 and strbyte(link, 3) == 101
		and strbyte(link, 4) == 109 and strbyte(link, 5) == 58 then
		startPos = 6
	else
		local sPos = strfind(link, "item:", 1, true)
		if not sPos then
			return true
		end
		startPos = sPos + 5
	end
	local sawDigit = false
	local i = startPos
	while i <= len do
		local b = strbyte(link, i)
		if b >= 48 and b <= 57 then
			sawDigit = true
			i = i + 1
		elseif b == 124 then -- '|' immediately after item:<digits>
			return true
		elseif b == 58 then -- ':' check if any non-zero scaling/suffix/bonus field follows before '|'
			i = i + 1
			while i <= len do
				local c = strbyte(link, i)
				if c == 124 then
					return true
				elseif c ~= 58 and c ~= 48 then -- non-colon, non-'0' byte means scaled/suffixed/bonused link
					return false
				end
				i = i + 1
			end
			return true
		else
			return not sawDigit
		end
	end
	return true
end

-- Zero-alloc detector for active -1 news sentiment on itemID (supports opts override, GoblinFinanceTop20, and raw db.gfSentiment)
local function hasBearishSentiment(itemID, econKey, nowEpoch, optTbl)
	if optTbl ~= nil then
		if optTbl.reagentCrash == true then
			return true
		end
		local sMap = optTbl.reagentSentiment
		if readableVal(sMap) and type(sMap) == "table" then
			local sv = sMap[itemID]
			if isFinite(sv) and sv <= -1 then
				return true
			end
		end
		local sFn = optTbl.sentimentFn
		if type(sFn) == "function" then
			local sv = sFn(itemID, econKey, nowEpoch)
			if isFinite(sv) and sv <= -1 then
				return true
			end
		end
	end

	local gft = ns.GoblinFinanceTop20
	if readableVal(gft) and type(gft) == "table" and type(gft.GetEffectiveSentiment) == "function" then
		local rec = gft.GetEffectiveSentiment(itemID, econKey, (nowEpoch > 0) and nowEpoch or nil)
		if readableVal(rec) and type(rec) == "table" and isFinite(rec.sign) and rec.sign <= -1 then
			return true
		end
	end

	local db = getActiveDB()
	local root = db and readableVal(db.gfSentiment) and type(db.gfSentiment) == "table" and db.gfSentiment or nil
	local iMap = root and readableVal(root.i) and type(root.i) == "table" and root.i or nil
	local raw = iMap and iMap[itemID] or nil
	if raw ~= nil and readableVal(raw) then
		if isFinite(raw) then
			return raw <= -1
		elseif type(raw) == "string" then
			local len = #raw
			-- Parse "-1:<expEpoch>..." zero-alloc via byte scan
			if len >= 4 and strbyte(raw, 1) == 45 and strbyte(raw, 2) == 49 and strbyte(raw, 3) == 58 then
				local exp = 0
				local i = 4
				while i <= len do
					local b = strbyte(raw, i)
					if b >= 48 and b <= 57 then
						exp = exp * 10 + (b - 48)
						i = i + 1
					else
						break
					end
				end
				if exp > 0 and (nowEpoch <= 0 or exp > nowEpoch) then
					return true
				end
			end
		end
	end
	return false
end

-- Check whether a saved live vendor buy entry explicitly tagged itemID as limited stock (mk-16 Gap 5C)
local function isSavedVendorLimited(itemID)
	local db = getActiveDB()
	if not db then return false end
	local glob = readableVal(db.liveVendorBuyGlobal) and type(db.liveVendorBuyGlobal) == "table" and db.liveVendorBuyGlobal[itemID] or nil
	if readableVal(glob) and type(glob) == "table" and glob.limited == true then
		return true
	end
	local charMap = nil
	if readableVal(db.liveVendorBuy) and type(db.liveVendorBuy) == "table" then
		local cKey = (ns.app and readableVal(ns.app.charKey) and type(ns.app.charKey) == "string") and ns.app.charKey or nil
		if cKey then
			charMap = db.liveVendorBuy[cKey]
		end
	end
	local ce = (readableVal(charMap) and type(charMap) == "table") and charMap[itemID] or nil
	if readableVal(ce) and type(ce) == "table" and ce.limited == true then
		return true
	end
	return false
end

-- Resolve effective unlimited NPC vendor cap (in copper), respecting FOREVER_VENDOR_CAP_C and limited-stock hygiene.
-- Returns: vendorCapC (num|nil), isForeverCap (bool), skippedLimited (bool)
local function resolveVendorCapC(itemID, allowLimited)
	local foreverCap = nil
	local fvTbl = ns.FOREVER_VENDOR_CAP_C
	if readableVal(fvTbl) and type(fvTbl) == "table" then
		local fc = fvTbl[itemID]
		if isFinite(fc) and fc > 0 then
			foreverCap = mfloor(fc + 0.5)
		end
	end

	local skippedLimited = false
	local regCap = nil
	if (not allowLimited) and isSavedVendorLimited(itemID) then
		skippedLimited = true
	else
		local staticV = (readableVal(ns.VENDOR_REAGENTS) and type(ns.VENDOR_REAGENTS) == "table") and ns.VENDOR_REAGENTS[itemID] or nil
		if type(ns.GetVendorBuyPrice) == "function" then
			local vp = ns.GetVendorBuyPrice(itemID, staticV, allowLimited == true)
			if isFinite(vp) and vp > 0 then
				regCap = mfloor(vp + 0.5)
			end
		elseif isFinite(staticV) and staticV > 0 then
			regCap = mfloor(staticV + 0.5)
		end
	end

	if foreverCap and regCap then
		if foreverCap <= regCap then
			return foreverCap, true, skippedLimited
		end
		return regCap, false, skippedLimited
	elseif foreverCap then
		return foreverCap, true, skippedLimited
	elseif regCap then
		return regCap, false, skippedLimited
	end
	return nil, false, skippedLimited
end

-- Public namespace table
local CD = {
	MBIT_OPEN_TRAINER = MBIT_OPEN_TRAINER,
	MBIT_OPEN_VENDOR  = MBIT_OPEN_VENDOR,
	MBIT_AH_PATTERN   = MBIT_AH_PATTERN,
	MBIT_CAMP_FAVOR   = MBIT_CAMP_FAVOR,
	MBIT_QUEST_LOCK   = MBIT_QUEST_LOCK,
	MBIT_DROP_BOP     = MBIT_DROP_BOP,
	MBIT_CAMP_REP     = MBIT_CAMP_REP,
	MBIT_WORLD_REP    = MBIT_WORLD_REP,
	MBIT_BOP_REAGENT  = MBIT_BOP_REAGENT,
	MBIT_CD_DAILY     = MBIT_CD_DAILY,
	MBIT_CD_SHORT     = MBIT_CD_SHORT,
	MBIT_PROF_SPEC    = MBIT_PROF_SPEC,
	MBIT_DUNGEON_SF   = MBIT_DUNGEON_SF,
	MBIT_CAMP_STATION = MBIT_CAMP_STATION,
	MOAT_TIER_LABELS  = C.MOAT_TIER_LABELS,

	RFLAG_VENDOR_CAP   = RFLAG_VENDOR_CAP,
	RFLAG_FOREVER_CAP  = RFLAG_FOREVER_CAP,
	RFLAG_LOWBALL_TRIM = RFLAG_LOWBALL_TRIM,
	RFLAG_SPIKED       = RFLAG_SPIKED,
	RFLAG_THIN_SUPPORT = RFLAG_THIN_SUPPORT,
	RFLAG_SUBCRAFT_CAP = RFLAG_SUBCRAFT_CAP,
	RFLAG_DEPTH_STALE  = RFLAG_DEPTH_STALE,
	RFLAG_CRASH_48H    = RFLAG_CRASH_48H,
	RFLAG_LOW_TRUST    = RFLAG_LOW_TRUST,
	RFLAG_LIMITED_SKIP = RFLAG_LIMITED_SKIP,
}

function CD.HasMoatBit(mask, bit)
	return hasBit(mask, bit)
end

function CD.HasReagentFlag(flags, bit)
	return hasBit(flags, bit)
end

function CD.ClearCache()
	for k in pairs(S.staticScore) do S.staticScore[k] = nil end
	for k in pairs(S.staticBlock) do S.staticBlock[k] = nil end
	for k in pairs(S.staticRec) do S.staticRec[k] = nil end
	S.fallbackByOut = nil
end

---------------------------------------------------------------------------------------------------
-- 1. Authoritative Recipe Supply-Elasticity & Moat Tier Scorer (mk-12)
---------------------------------------------------------------------------------------------------

--- Score a recipe's supply-elasticity moat tier using Data_Recipes.lua tables only (+0.000000 KB GC).
-- Fixes Data_Recipes.lua:4810 dropping t.mpSrc on 137 recipes by checking MP.RECIPES_BY_SPELL[s].src
-- and ns.ITEM_BOP[recipeItemID]. Explicitly splits MBIT_WORLD_REP (128) from MBIT_CAMP_REP (64).
-- @param rec table  Entry from ns.RECIPES or MP.RECIPES
-- @return tier (0..3), reasonMask (integer additive bitmask)
function CD.GetRecipeMoatTier(rec)
	if not readableVal(rec) or type(rec) ~= "table" then
		return 0, 0
	end

	local itemBoP = ns.ITEM_BOP
	local mpBySpell = ns.MP and ns.MP.RECIPES_BY_SPELL
	local focusInfo = ns.SPELL_FOCUS_INFO

	local mask = 0
	local isT3 = false

	-- 1. Direct cooldown gate (supports both ns.RECIPES.cd and rec.cooldown)
	local cd = rec.cd or rec.cooldown or 0
	if isFinite(cd) then
		if cd >= C.MOAT_CD_DAILY_SEC then
			mask = mask + MBIT_CD_DAILY
			isT3 = true
		elseif cd >= 60 then
			mask = mask + MBIT_CD_SHORT
		end
	end

	-- 2. BoP reagent gate (zero-alloc numeric loop)
	local rgs = rec.reagents or rec.r
	if rgs and itemBoP then
		for i = 1, #rgs do
			local rg = rgs[i]
			if rg and itemBoP[rg[1]] then
				mask = mask + MBIT_BOP_REAGENT
				isT3 = true
				break
			end
		end
	end

	-- 3. Crafting station & profession specialization modifiers (informational bits)
	local sf = rec.spellFocusID or rec.sf
	if sf then
		if C.DUNGEON_SF[sf] then
			mask = mask + MBIT_DUNGEON_SF
		elseif focusInfo and focusInfo[sf] and focusInfo[sf].camp then
			mask = mask + MBIT_CAMP_STATION
		end
	end
	if rec.spec ~= nil then
		mask = mask + MBIT_PROF_SPEC
	end

	-- 4. Authoritative acquisition resolution (recovers t.mpSrc dropped on ns.RECIPES)
	local src = rec.source
	local acq = rec.acqType or rec.acq or rec.src
	local spellID = rec.spellID or rec.s
	local mpRec = (spellID and mpBySpell) and mpBySpell[spellID] or nil
	local mpSrc = mpRec and mpRec.src or nil
	local rep = rec.rep or 0
	local repFacID = rec.repFactionID or rec.repFacID
	local repFac = rec.repFaction or rec.repFac
	local fav = rec.favorCost or rec.fav or 0
	local ri = rec.recipeItemID or rec.ri
	local riBoP = (ri ~= nil and itemBoP ~= nil and itemBoP[ri] == true)

	local isCamp = (src == "camp") or (acq == "camp") or (fav > 0)
	local isWorldRep = (repFacID ~= nil) or (repFac ~= nil) or ((rep > 0) and not isCamp)
	local isCampRep = isCamp and (rep > 0)
	local isDropBoP = (acq == "drop_bop") or (mpSrc == "drop_bop") or ((acq == "ah") and riBoP)
	local isQuestLock = (acq == "quest") or ((mpSrc == "quest") and (acq ~= "ah"))

	if isWorldRep then mask = mask + MBIT_WORLD_REP end
	if isCampRep then mask = mask + MBIT_CAMP_REP end
	if isDropBoP then mask = mask + MBIT_DROP_BOP end
	if isQuestLock then mask = mask + MBIT_QUEST_LOCK end
	if isCamp and not isCampRep then mask = mask + MBIT_CAMP_FAVOR end

	-- Tier 3: Hard daily/multiday cooldown OR BoP reagent
	if isT3 then
		return 3, mask
	end

	-- Tier 2: Reputation-Gated, BoP-Drop Pattern, Quest-Locked, or Camp Favor-Gated
	if isWorldRep or isCampRep or isDropBoP or isQuestLock or isCamp then
		return 2, mask
	end

	-- Tier 1: World / AH Tradeable Pattern (excludes 2 First Aid trainer bandages)
	if (acq == "ah" and mpSrc ~= "trainer") or (mpSrc == "ah" and acq ~= "trainer") then
		return 1, mask + MBIT_AH_PATTERN
	end

	-- Tier 0: Open Trainer / Easy Vendor
	if acq == "vendor" or acq == "vendor_ah" then
		return 0, mask + MBIT_OPEN_VENDOR
	end
	return 0, mask + MBIT_OPEN_TRAINER
end

--- Item-level effective moat tier: governed by the lowest-tier (most elastic) recipe producing itemID.
-- @param itemID number
-- @return tier (0..3 or nil), reasonMask, matchedRec
function CD.GetItemMoatTier(itemID)
	if not isFinite(itemID) or itemID <= 0 then
		return nil, 0, nil
	end
	local rbo = getRecipesByOutput()
	local list = rbo and rbo[itemID]
	if not list then
		return nil, 0, nil
	end
	local n = #list
	if n == 0 then
		return nil, 0, nil
	end
	if n == 1 then
		local r = list[1]
		local t, m = CD.GetRecipeMoatTier(r)
		return t, m, r
	end
	local bestTier, bestMask, bestRec = 99, 0, nil
	for i = 1, n do
		local r = list[i]
		if r and not r.isEnchant then
			local t, m = CD.GetRecipeMoatTier(r)
			if t < bestTier then
				bestTier, bestMask, bestRec = t, m, r
			end
		end
	end
	if bestRec == nil then
		return nil, 0, nil
	end
	return bestTier, bestMask, bestRec
end

--- Elastic resale ceiling multiplier by Moat Tier and live auction count (Track D Sec 5.1.1).
-- Returns 0 when exempt (Tier 3 or non-crafted).
function CD.GetElasticCeilingMult(tier, mask, numAuctions)
	if tier == 0 then
		return 1.00
	elseif tier == 1 then
		return 1.05
	elseif tier == 2 then
		local m = isFinite(mask) and mask or 0
		if hasBit(m, MBIT_WORLD_REP) or hasBit(m, MBIT_DROP_BOP) then
			return 1.20
		end
		local na = isFinite(numAuctions) and numAuctions or 0
		return (na >= 15) and 1.05 or 1.15
	end
	return 0
end

---------------------------------------------------------------------------------------------------
-- 2. Leveling-Byproduct & Chronic-Below-Mat Classifier (mk-11 V5 Hybrid-TightFP + mk-12 mpSrc fix)
---------------------------------------------------------------------------------------------------

local function computeStaticLevelingMeta(itemID, rec)
	local cls = (ns.ITEM_CLASS and ns.ITEM_CLASS[itemID]) or -1
	local isXmute = (rec.prof == "alchemy") and (type(rec.name) == "string")
		and (strfind(rec.name, "Transmute:", 1, true) == 1)
	local structBlk = false
	if isXmute and cls == 7 then
		structBlk = "STRUCTURAL_XMUTE"
	elseif cls == 11 then
		structBlk = "STRUCTURAL_QUIVER"
	elseif C.RAW_LEATHER_UPCYCLES[itemID] then
		structBlk = "STRUCTURAL_RAW_UPCYCLE"
	end

	local mpBySp = ns.MP and ns.MP.RECIPES_BY_SPELL
	local spellID = rec.spellID or rec.s
	local mp = (mpBySp and spellID) and mpBySp[spellID] or nil
	local req = (mp and mp.req) or rec.skill or 0
	local span = (mp and mp.gr and (mp.gr - req)) or 0
	local acq = rec.acqType or rec.acq
	local rep = rec.rep or 0
	local elv = rec.equipLevel or rec.elv or 0

	-- Apply mk-12 mpSrc / ITEM_BOP[ri] resolution (fixes #14136 Robe of Winter Night & #11371 Dark Iron Bar)
	local _, moatMask = CD.GetRecipeMoatTier(rec)
	local isDropBoP = hasBit(moatMask, MBIT_DROP_BOP)
	local isQuestLock = hasBit(moatMask, MBIT_QUEST_LOCK)

	local score = 0
	if req < 275 then
		score = score + 2
	elseif req < 290 and (cls == 2 or cls == 4) then
		score = score + 1
	elseif req >= 300 then
		score = score - 2
	end

	if acq == "trainer" and not isQuestLock then
		score = score + 2
	elseif (acq == "vendor" or acq == "vendor_ah") and rep == 0 and not isDropBoP then
		score = score + 1
	end

	if span >= 20 then score = score + 1 end
	if (cls == 2 or cls == 4) and elv < 56 then score = score + 1 end
	if C.HIGH_DUMP_PROFS[rec.prof] then score = score + 1 end
	if rep > 0 then score = score - 3 end
	if isDropBoP then score = score - 2 end
	if cls == 0 and elv >= 45 then score = score - 2 end
	if rec.isBiS == true then score = score - 1 end

	return score, structBlk
end

local function ensureStaticLevelingMeta(itemID)
	local sc = S.staticScore[itemID]
	if sc ~= nil then
		return sc, S.staticBlock[itemID], S.staticRec[itemID]
	end
	local rbo = getRecipesByOutput()
	local list = rbo and rbo[itemID]
	if type(list) ~= "table" or #list == 0 then
		S.staticScore[itemID], S.staticBlock[itemID], S.staticRec[itemID] = 0, false, false
		return 0, false, false
	end
	local itemBop = ns.ITEM_BOP
	local rec = nil
	for i = 1, #list do
		local cand = list[i]
		if cand and not cand.isEnchant and not cand.bop and not hasBoPOrSelfReagent(cand, itemID, itemBop) then
			rec = cand
			break
		end
	end
	if not rec then
		S.staticScore[itemID], S.staticBlock[itemID], S.staticRec[itemID] = 0, false, false
		return 0, false, false
	end
	local score, structBlk = computeStaticLevelingMeta(itemID, rec)
	S.staticScore[itemID] = score
	S.staticBlock[itemID] = structBlk
	S.staticRec[itemID] = rec
	return score, structBlk, rec
end

local function classifyLevelingCore(itemID, recOverride, econKey, nowEpoch)
	local sc, structBlk, rec
	if recOverride ~= nil then
		if recOverride.isEnchant or recOverride.bop or hasBoPOrSelfReagent(recOverride, itemID, ns.ITEM_BOP) then
			return false, "NO_VALID_RECIPE", nil, nil, 0, 0
		end
		rec = recOverride
		sc, structBlk = computeStaticLevelingMeta(itemID, rec)
	else
		sc, structBlk, rec = ensureStaticLevelingMeta(itemID)
	end
	if not rec then
		return false, "NO_VALID_RECIPE", nil, nil, 0, 0
	end
	if structBlk then
		return true, structBlk, nil, nil, 0, sc
	end

	local Pricing = ns.Pricing
	local vendTbl = ns.VENDOR_REAGENTS
	local fvTbl = ns.FOREVER_VENDOR_CAP_C
	local rgs = rec.reagents or rec.r
	local rgCount = rgs and #rgs or 0
	if rgCount == 0 then
		return false, "NO_VALID_RECIPE", nil, nil, 0, sc
	end
	local numMade = (isFinite(rec.numMade) and rec.numMade > 1) and rec.numMade or 1
	local sRatios = S.ratios
	local sRg = S.rg
	local n, below85 = 0, 0

	-- Layer 1: Strictly past completed UTC days from GetItemSnapshotHist7d (max 7 past days)
	local h7 = (Pricing and type(Pricing.GetItemSnapshotHist7d) == "function")
		and Pricing.GetItemSnapshotHist7d(itemID, econKey) or nil
	if readableVal(h7) and type(h7) == "table" and readableVal(h7.prices) and type(h7.prices) == "table" and isFinite(h7.startDay) then
		local refTs = (isFinite(nowEpoch) and nowEpoch > 0) and nowEpoch
			or (isFinite(h7.updatedAt) and h7.updatedAt or 0)
		local todayDay = (refTs > 0) and mfloor(refTs / 86400) or (mfloor(h7.startDay) + 8)
		local startD = mfloor(h7.startDay)
		for offset = 0, 7 do
			local d = startD + offset
			if d < todayDay then
				local outP = h7.prices[d]
				if isFinite(outP) and outP > 0 then
					local sumC, ok = 0, true
					for i = 1, rgCount do
						local rg = rgs[i]
						local rgID, rgQty = rg[1], rg[2] or 1
						local vP = (vendTbl and vendTbl[rgID]) or nil
						local fP = (fvTbl and fvTbl[rgID]) or nil
						if fP and fP > 0 and (not vP or fP < vP) then vP = fP end
						local rgH7 = Pricing.GetItemSnapshotHist7d(rgID, econKey)
						local aP = (readableVal(rgH7) and type(rgH7) == "table" and readableVal(rgH7.prices) and type(rgH7.prices) == "table")
							and rgH7.prices[d] or nil
						if not isFinite(aP) or aP <= 0 then aP = nil end
						local uP
						if vP and vP > 0 and aP then
							uP = (vP < aP) and vP or aP
						elseif vP and vP > 0 then
							uP = vP
						else
							uP = aP
						end
						if not uP or uP <= 0 then
							ok = false
							break
						end
						sumC = sumC + uP * rgQty
					end
					if ok and sumC > 0 and n < 24 then
						local ratio = outP / (sumC / numMade)
						n = n + 1
						sRatios[n] = ratio
						if ratio < 0.85 then below85 = below85 + 1 end
					end
				end
			end
		end
	end

	-- Layer 1b: Fallback to strictly past hourly slots (Hist24) with 24h-median normalized reagents if n < 4
	if n < 4 and Pricing and type(Pricing.GetItemSnapshotHist24) == "function" then
		local h24 = Pricing.GetItemSnapshotHist24(itemID, econKey)
		if readableVal(h24) and type(h24) == "table" and readableVal(h24.prices) and type(h24.prices) == "table" and isFinite(h24.startHour) then
			local refTs = (isFinite(nowEpoch) and nowEpoch > 0) and nowEpoch
				or (isFinite(h24.updatedAt) and h24.updatedAt or 0)
			local curHour = (refTs > 0) and mfloor(refTs / 3600) or (mfloor(h24.startHour) + 24)
			local normSumC, okNorm = 0, true
			for i = 1, rgCount do
				local rg = rgs[i]
				local rgID, rgQty = rg[1], rg[2] or 1
				local vP = (vendTbl and vendTbl[rgID]) or nil
				local fP = (fvTbl and fvTbl[rgID]) or nil
				if fP and fP > 0 and (not vP or fP < vP) then vP = fP end
				local rgH24 = Pricing.GetItemSnapshotHist24(rgID, econKey)
				local rn = 0
				if readableVal(rgH24) and type(rgH24) == "table" and readableVal(rgH24.prices) and type(rgH24.prices) == "table" and isFinite(rgH24.startHour) then
					local rStart = mfloor(rgH24.startHour)
					for ho = 0, 23 do
						local h = rStart + ho
						if h < curHour then
							local p = rgH24.prices[h]
							if isFinite(p) and p > 0 and rn < 24 then
								rn = rn + 1
								sRg[rn] = p
							end
						end
					end
				end
				local aMed = (rn > 0) and insertionSortAndMedian(sRg, rn) or nil
				local uP
				if vP and vP > 0 and aMed and aMed > 0 then
					uP = (vP < aMed) and vP or aMed
				elseif vP and vP > 0 then
					uP = vP
				else
					uP = aMed
				end
				if not uP or uP <= 0 then
					okNorm = false
					break
				end
				normSumC = normSumC + uP * rgQty
			end
			if okNorm and normSumC > 0 then
				local normCC = normSumC / numMade
				local oStart = mfloor(h24.startHour)
				for ho = 0, 23 do
					local h = oStart + ho
					if h < curHour and n < 24 then
						local outP = h24.prices[h]
						if isFinite(outP) and outP > 0 then
							local ratio = outP / normCC
							n = n + 1
							sRatios[n] = ratio
							if ratio < 0.85 then below85 = below85 + 1 end
						end
					end
				end
			end
		end
	end

	-- Layer 2: Static-prior-adaptive decision gate (Warm vs Cold-Start)
	if n >= 3 then
		local medRatio = insertionSortAndMedian(sRatios, n)
		local belowFrac = below85 / n
		if sc >= 5 then
			if medRatio < 0.85 or belowFrac >= 0.55 then
				return true, "HYBRID_HIGH_LEVELING", medRatio, belowFrac, n, sc
			end
		elseif sc >= 0 then
			if medRatio < 0.82 or belowFrac >= 0.60 then
				return true, "HYBRID_MIXED_HIST", medRatio, belowFrac, n, sc
			end
		else
			if medRatio < 0.75 and belowFrac >= 0.70 then
				return true, "HYBRID_MOAT_OVERRIDE", medRatio, belowFrac, n, sc
			end
		end
		return false, "ALLOW", medRatio, belowFrac, n, sc
	end

	if sc >= 5 then
		return true, "COLD_STATIC_HIGH", nil, nil, n, sc
	end
	return false, "COLD_ALLOW", nil, nil, n, sc
end

--- V5 Hybrid-TightFP Leveling-Byproduct / Chronic-Below-Mat Classifier (zero steady-state alloc).
-- Supports BOTH signatures:
--   ClassifyLevelingByproduct(itemID, rec, opts)
--   ClassifyLevelingByproduct(itemID, econKey, nowEpoch)
-- @return isChronicTrash (bool), reasonCode (string), medRatio (num|nil), belowFrac (num|nil), nSamples (int), staticScore (int)
function CD.ClassifyLevelingByproduct(itemID, recOrEcon, optsOrNow)
	if not isFinite(itemID) or itemID <= 0 then
		return false, "NO_VALID_RECIPE", nil, nil, 0, 0
	end
	local recOverride, econKey, nowEpoch, optTbl = nil, nil, nil, nil
	if readableVal(recOrEcon) then
		local t2 = type(recOrEcon)
		if t2 == "table" then
			if recOrEcon.reagents ~= nil or recOrEcon.r ~= nil or recOrEcon.spellID ~= nil or recOrEcon.s ~= nil then
				recOverride = recOrEcon
			else
				optTbl = recOrEcon
			end
		elseif t2 == "string" then
			econKey = recOrEcon
		end
	end
	if readableVal(optsOrNow) then
		local t3 = type(optsOrNow)
		if t3 == "table" then
			optTbl = optsOrNow
		elseif t3 == "number" then
			nowEpoch = optsOrNow
		elseif t3 == "string" and econKey == nil then
			econKey = optsOrNow
		end
	end
	if optTbl ~= nil then
		if econKey == nil then econKey = optTbl.econKey or optTbl.economy or optTbl.econOverride end
		if nowEpoch == nil then nowEpoch = optTbl.nowEpoch or optTbl.now end
		if recOverride == nil and readableVal(optTbl.rec) and type(optTbl.rec) == "table" then
			recOverride = optTbl.rec
		end
	end
	return classifyLevelingCore(itemID, recOverride, econKey, nowEpoch)
end

---------------------------------------------------------------------------------------------------
-- 3. Role-Aware Normalized Reagent & Craft Cost (mk-16 + mk-18 CD/M2+ Guard + MarketDefenseCore)
---------------------------------------------------------------------------------------------------

-- Populate S.h7[1..n] strictly from prior completed UTC days (Hist7d + optional ahDaily fallback).
-- Returns: nH7, price48hAgo (nil if unavailable)
local function collectPriorDailySeries(itemID, econKey, nowEpoch)
	local buf = S.h7
	local n = 0
	local price48h = nil
	local todayDay = (nowEpoch > 0) and mfloor(nowEpoch / 86400) or 0

	local Pricing = ns.Pricing
	if Pricing and type(Pricing.GetItemSnapshotHist7d) == "function" then
		local h7 = Pricing.GetItemSnapshotHist7d(itemID, econKey)
		if readableVal(h7) and type(h7) == "table" and readableVal(h7.prices) and type(h7.prices) == "table" and isFinite(h7.startDay) then
			local refTs = (nowEpoch > 0) and nowEpoch or (isFinite(h7.updatedAt) and h7.updatedAt or 0)
			local refDay = (refTs > 0) and mfloor(refTs / 86400) or 0
			local sd = mfloor(h7.startDay)
			local maxValidD = 0
			for d = sd, sd + 7 do
				if refDay <= 0 or d < refDay then
					local pv = h7.prices[d]
					if isFinite(pv) and pv > 0 and n < 16 then
						n = n + 1
						buf[n] = pv
						if d > maxValidD then maxValidD = d end
					end
				end
			end
			if refDay > 0 then
				local p2 = h7.prices[refDay - 2]
				if isFinite(p2) and p2 > 0 then
					price48h = p2
				else
					local p1 = h7.prices[refDay - 1]
					if isFinite(p1) and p1 > 0 then price48h = p1 end
				end
			elseif maxValidD > 0 then
				local p2 = h7.prices[maxValidD - 1]
				if isFinite(p2) and p2 > 0 then
					price48h = p2
				else
					local p1 = h7.prices[maxValidD]
					if isFinite(p1) and p1 > 0 then price48h = p1 end
				end
			end
		end
	end

	-- Supplement from local ahDaily strictly prior completed days if Hist7d has < 3 points
	if n < 3 and todayDay > 0 then
		local db = getActiveDB()
		local dailyRoot = db and readableVal(db.ahDaily) and type(db.ahDaily) == "table" and db.ahDaily or nil
		local econDaily = (dailyRoot and econKey and readableVal(dailyRoot[econKey]) and type(dailyRoot[econKey]) == "table")
			and dailyRoot[econKey] or nil
		local buckets = econDaily and econDaily[itemID] or nil
		if readableVal(buckets) and type(buckets) == "table" and #buckets > 0 then
			for i = 1, #buckets do
				local b = buckets[i]
				if readableVal(b) and type(b) == "table" and isFinite(b.d) and b.d < todayDay then
					local p = b.medP or b.lastP or b.price or b.obsP
					if isFinite(p) and p > 0 and n < 16 then
						n = n + 1
						buf[n] = p
					end
				end
			end
		end
	end

	return n, price48h
end

-- Compute log-space median M, robust log-dispersion sigmaLog (clamped [0.12, 0.65]),
-- and q75/q25 ratio from S.h7[1..n] using MarketDefenseCore.NormalizeSeriesInto + zero-alloc log-IQR/MAD.
local function evalHistoricalEnvelope(nH7, snapHistC, isEquip)
	local md = ns.MarketDefense
	if nH7 >= 3 then
		-- Delegate to MarketDefenseCore.NormalizeSeriesInto for consistent candlestick body & wicks
		if md and type(md.NormalizeSeriesInto) == "function" then
			md.NormalizeSeriesInto(S.normOut, S.h7, nH7, isEquip == true, false)
		end
		-- Compute exact mk-16 Step 3 log-space median m and sigmaLog = clamp(max(1.4826*MAD, 0.7413*IQR), 0.12, 0.65)
		local logBuf = S.rg
		for i = 1, nH7 do
			logBuf[i] = mlog(S.h7[i])
		end
		insertionSort(logBuf, nH7)
		local q1 = quantileSorted(logBuf, nH7, 0.25)
		local med = quantileSorted(logBuf, nH7, 0.50)
		local q3 = quantileSorted(logBuf, nH7, 0.75)
		local iqr = q3 - q1
		local devBuf = S.dev
		for i = 1, nH7 do
			devBuf[i] = mabs(logBuf[i] - med)
		end
		local mad = insertionSortAndMedian(devBuf, nH7)
		local sigmaLog = clamp(mmax(C.MAD_SCALE * mad, C.IQR_SCALE * iqr), C.SIGMA_LO, C.SIGMA_HI)
		local M = mexp(med)
		local qRatio = mexp(iqr)
		return true, med, M, sigmaLog, qRatio, false
	end

	if isFinite(snapHistC) and snapHistC > 0 then
		return true, mlog(snapHistC), snapHistC, C.SIGMA_FALLBACK, 1.0, true
	end
	if nH7 >= 1 then
		local normP = nil
		if md and type(md.NormalizeSeriesInto) == "function" then
			normP = md.NormalizeSeriesInto(S.normOut, S.h7, nH7, isEquip == true, false)
		else
			normP = insertionSortAndMedian(S.h7, nH7)
		end
		if isFinite(normP) and normP > 0 then
			return true, mlog(normP), normP, C.SIGMA_FALLBACK, 1.0, true
		end
	end
	return false, 0, nil, C.SIGMA_FALLBACK, 1.0, true
end

-- Check 24h intraday crash (<= -15% from earliest valid hour >=12h ago to latest hour & current price)
local function isHist24Crashing(itemID, econKey, curPrice)
	local Pricing = ns.Pricing
	if not (Pricing and type(Pricing.GetItemSnapshotHist24) == "function" and isFinite(curPrice) and curPrice > 0) then
		return false
	end
	local h24 = Pricing.GetItemSnapshotHist24(itemID, econKey)
	if not (readableVal(h24) and type(h24) == "table" and readableVal(h24.prices) and type(h24.prices) == "table" and isFinite(h24.startHour)) then
		return false
	end
	local sH = mfloor(h24.startHour)
	local firstH, firstP, lastH, lastP = nil, nil, nil, nil
	for ho = 0, 23 do
		local h = sH + ho
		local p = h24.prices[h]
		if isFinite(p) and p > 0 then
			if firstH == nil then
				firstH, firstP = h, p
			end
			lastH, lastP = h, p
		end
	end
	if firstH ~= nil and lastH ~= nil and (lastH - firstH) >= 12 and firstP > 0 then
		if curPrice <= firstP * C.CRASH_48H_MULT and lastP <= firstP * C.CRASH_48H_MULT then
			return true
		end
	end
	return false
end

-- Dust-rung body trim & post-trim VWAP using ns.MarketDefense.EvalDepthBodyFloor + mk-16 Step 2 dust rule.
-- Returns: bodyVwapC, totalQ, q1, lowballTrimmed
local function evalDepthBodyVwap(depth, needQty, dailySold)
	local n = #depth
	if n <= 0 then
		return nil, 0, 0, false
	end
	local totalQ = 0
	local firstP, firstQ = 0, 0
	for j = 1, n do
		local pj, qj = readRungPQ(depth[j])
		if pj > 0 and qj > 0 then
			if totalQ == 0 then
				firstP, firstQ = pj, qj
			end
			totalQ = totalQ + qj
		end
	end
	if totalQ <= 0 or firstP <= 0 then
		return nil, 0, 0, false
	end
	if n == 1 then
		return roundCopper(firstP), totalQ, firstQ, false
	end

	-- Volume-weighted 25th-percentile ask P25 (zero alloc)
	local target25 = mceil(0.25 * totalQ)
	local cum25 = 0
	local p25 = firstP
	for j = 1, n do
		local pj, qj = readRungPQ(depth[j])
		if pj > 0 and qj > 0 then
			cum25 = cum25 + qj
			if cum25 >= target25 then
				p25 = pj
				break
			end
		end
	end

	-- mk-16 Step 2 explicit dust/bait prefix trim:
	-- skip while Q_skip < max(2, ceil(0.02 * totalQ)) AND (p_k < 0.70 * p_{k+1} or p_k < 0.65 * P25)
	local skipMax = mmax(2, mceil(C.DUST_TRIM_SHARE * totalQ))
	local trimStart = 1
	local cumSkip = 0
	while trimStart < n do
		local pk, qk = readRungPQ(depth[trimStart])
		local nextIdx = trimStart + 1
		local pNext, qNext = 0, 0
		while nextIdx <= n do
			pNext, qNext = readRungPQ(depth[nextIdx])
			if pNext > 0 and qNext > 0 then break end
			nextIdx = nextIdx + 1
		end
		if pk <= 0 or qk <= 0 or nextIdx > n or pNext <= 0 then
			break
		end
		local nextSkip = cumSkip + qk
		if nextSkip < skipMax and (pk < pNext * C.DUST_NEXT_RATIO or pk < p25 * C.DUST_P25_RATIO) then
			cumSkip = nextSkip
			trimStart = nextIdx
		else
			break
		end
	end

	-- Also consult MarketDefenseCore.EvalDepthBodyFloor for unified Q_eff lowball tip skipping
	local mdStart = 1
	local mdLowball = false
	local md = ns.MarketDefense
	if md and type(md.EvalDepthBodyFloor) == "function" then
		local _, _, isLow, _, rStart = md.EvalDepthBodyFloor(depth, n)
		if isFinite(rStart) and rStart > 1 then
			mdStart = rStart
		end
		mdLowball = (isLow == true)
	end

	local effStart = (mdStart > trimStart) and mdStart or trimStart
	local lowballTrimmed = (effStart > 1) or mdLowball

	local minBodyQ = 1
	if needQty <= 1 then
		local dsQ = (isFinite(dailySold) and dailySold > 0) and mceil(0.05 * dailySold) or 0
		minBodyQ = mmax(3, dsQ)
	end
	local targetQ = mmax(needQty, minBodyQ)
	local rem = targetQ
	local costSum = 0.0
	local filled = 0
	for j = effStart, n do
		local pj, qj = readRungPQ(depth[j])
		if pj > 0 and qj > 0 then
			local take = (rem < qj) and rem or qj
			costSum = costSum + pj * take
			filled = filled + take
			rem = rem - take
			if rem <= 0 then break end
		end
	end
	if filled <= 0 then
		return roundCopper(firstP), totalQ, firstQ, lowballTrimmed
	end
	return roundCopper(costSum / filled), totalQ, firstQ, lowballTrimmed
end

-- Forward declaration for cycle-safe sub-craft recursion (zero table allocations)
local evalReagentCost

-- Evaluate minimum M0/M1 non-CD sub-craft cost for itemID (mk-16 Step 4 + mk-18 CD/M2+ guard).
-- Strictly restricts recursion to depth < 4, cd < 3600s, AND moatTier <= 1 (protects Mooncloth/Salt/Essences).
local function evalSubCraftCost(itemID, econKey, role, nowEpoch, allowLimited, depth, optTbl)
	if depth >= C.SUBCRAFT_MAX_DEPTH or S.subVisited[itemID] then
		return nil
	end
	local rbo = getRecipesByOutput()
	local list = rbo and rbo[itemID]
	if type(list) ~= "table" or #list == 0 then
		return nil
	end
	local itemBoP = ns.ITEM_BOP
	S.subVisited[itemID] = true

	local bestUnitC = nil
	for i = 1, #list do
		local cand = list[i]
		if cand and not cand.isEnchant and not cand.bop and not hasBoPOrSelfReagent(cand, itemID, itemBoP) then
			local candCd = cand.cd or cand.cooldown or 0
			local candTier = CD.GetRecipeMoatTier(cand)
			if isFinite(candCd) and candCd < C.SUBCRAFT_MAX_CD_SEC and candTier <= 1 then
				local rgs = cand.reagents or cand.r
				local rgN = rgs and #rgs or 0
				if rgN > 0 then
					local sumC = 0.0
					local allOk = true
					for k = 1, rgN do
						local rg = rgs[k]
						local rgID, rgQty = rg[1], rg[2] or 1
						local uC = evalReagentCost(rgID, rgQty, econKey, role, nowEpoch, true, allowLimited, depth + 1, optTbl)
						if not uC or uC <= 0 then
							allOk = false
							break
						end
						sumC = sumC + uC * rgQty
					end
					if allOk and sumC > 0 then
						local numMade = (isFinite(cand.numMade) and cand.numMade > 1) and cand.numMade or 1
						local unitC = roundCopper(sumC / numMade)
						if bestUnitC == nil or unitC < bestUnitC then
							bestUnitC = unitC
						end
					end
				end
			end
		end
	end

	S.subVisited[itemID] = nil
	return bestUnitC
end

-- Core zero-alloc reagent cost normalizer (flat scalar args & returns).
-- Returns: normC, rawSpotC, flags, vendorCapC, histMedC, qRatio
evalReagentCost = function(itemID, needQty, econKey, role, nowEpoch, allowSubCraft, allowLimited, depth, optTbl)
	if not isFinite(itemID) or itemID <= 0 then
		return nil, nil, 0, nil, nil, 1.0
	end
	local nQty = (isFinite(needQty) and needQty > 0) and mceil(needQty) or 1
	local flags = 0

	-- Step 1: Hard vendor cap (FOREVER_VENDOR_CAP_C + unlimited VENDOR_REAGENTS with limited-stock guard)
	local vendorCapC, isForeverCap, skippedLimited = resolveVendorCapC(itemID, allowLimited)
	if skippedLimited then
		flags = flags + RFLAG_LIMITED_SKIP
	end

	-- Read live AH & snapshot records (never trust snapRec.marketValue alone as upward cap: Conflict M3)
	local liveVal, liveRec, livePoolAt = nil, nil, 0
	if type(ns.QueryLiveAH) == "function" then
		liveVal, liveRec, livePoolAt = ns.QueryLiveAH(itemID, econKey)
		if not isFinite(liveVal) or liveVal <= 0 then liveVal = nil end
	end
	local snapVal, snapRec = nil, nil
	if type(ns.QueryLocalSnapshot) == "function" then
		snapVal, snapRec = ns.QueryLocalSnapshot(itemID, econKey, "minBuyout")
		if not isFinite(snapVal) or snapVal <= 0 then snapVal = nil end
		if not readableVal(snapRec) or type(snapRec) ~= "table" then snapRec = nil end
	end

	local liveAt = 0
	if readableVal(liveRec) and type(liveRec) == "table" then
		if isFinite(liveRec.at) and liveRec.at > 0 then liveAt = liveRec.at
		elseif isFinite(liveRec.updatedAt) and liveRec.updatedAt > 0 then liveAt = liveRec.updatedAt
		elseif isFinite(livePoolAt) and livePoolAt > 0 then liveAt = livePoolAt end
	elseif isFinite(livePoolAt) and livePoolAt > 0 then
		liveAt = livePoolAt
	end
	local snapAt = (snapRec and isFinite(snapRec.updatedAt) and snapRec.updatedAt > 0) and snapRec.updatedAt or 0

	-- Optional top-level caller overrides (depth == 0 only, so sub-craft reagents read real market data)
	local depthTiers = nil
	local rawSpotC = nil
	local useDepthOpt = (depth == 0 and optTbl ~= nil)
	if useDepthOpt then
		if isFinite(optTbl.liveAt) and optTbl.liveAt > 0 then liveAt = optTbl.liveAt end
		if isFinite(optTbl.snapAt) and optTbl.snapAt > 0 then snapAt = optTbl.snapAt end
		if isFinite(optTbl.liveP) and optTbl.liveP > 0 then liveVal = optTbl.liveP end
		if isFinite(optTbl.spotC) and optTbl.spotC > 0 then rawSpotC = optTbl.spotC end
		local optD = optTbl.depth or optTbl.rungs
		if readableVal(optD) and type(optD) == "table" and #optD > 0 then
			depthTiers = optD
		end
	end

	if rawSpotC == nil then
		if liveVal and (snapVal == nil or liveAt >= snapAt) then
			rawSpotC = liveVal
		elseif snapVal then
			rawSpotC = snapVal
		elseif type(ns.GetCanonicalItemPrice) == "function" then
			local can = ns.GetCanonicalItemPrice(itemID, econKey)
			if readableVal(can) and type(can) == "table" and isFinite(can.price) and can.price > 0 then
				rawSpotC = can.price
			end
		elseif type(ns.GetItemMarketPrice) == "function" then
			local mp = ns.GetItemMarketPrice(itemID, econKey)
			if isFinite(mp) and mp > 0 then rawSpotC = mp end
		end
	end

	-- Step 2: Live-Synced Depth-Body Floor (prefer GetSavedItemLots when newer; invalidate stale snapshot depth!)
	if depthTiers == nil then
		local savedLots, lotAt = nil, 0
		if type(ns.GetSavedItemLots) == "function" then
			savedLots, lotAt = ns.GetSavedItemLots(itemID, econKey)
			if not readableVal(savedLots) or type(savedLots) ~= "table" or #savedLots == 0 then
				savedLots = nil
			end
			lotAt = isFinite(lotAt) and lotAt or 0
		end
		local snapDepth = nil
		if ns.Pricing and type(ns.Pricing.GetItemSnapshotDepthRaw) == "function" then
			snapDepth = ns.Pricing.GetItemSnapshotDepthRaw(itemID, econKey)
			if not readableVal(snapDepth) or type(snapDepth) ~= "table" or #snapDepth == 0 then
				snapDepth = nil
			end
		end
		if savedLots and lotAt >= snapAt then
			depthTiers = savedLots
		elseif snapDepth then
			-- mk-16 Vector 6: invalidate stale snapshot depth when newer live scan diverges >15%
			local d1p = readRungPQ(snapDepth[1])
			if liveVal and liveAt > snapAt and d1p > 0 and (mabs(liveVal - d1p) / d1p) > C.STALE_DEPTH_DIFF then
				flags = flags + RFLAG_DEPTH_STALE
				depthTiers = nil
			else
				depthTiers = snapDepth
			end
		end
	elseif liveVal and liveAt > snapAt then
		local d1p = readRungPQ(depthTiers[1])
		if d1p > 0 and (mabs(liveVal - d1p) / d1p) > C.STALE_DEPTH_DIFF then
			flags = flags + RFLAG_DEPTH_STALE
			depthTiers = nil
		end
	end

	local dailySold = nil
	if type(ns.GetDailySold) == "function" then
		local ds = ns.GetDailySold(itemID, econKey)
		if isFinite(ds) and ds > 0 then dailySold = ds end
	end

	local bodyVwapC = rawSpotC
	local depthTotalQ, q1 = 0, 0
	local lowballTrimmed = false
	if depthTiers and #depthTiers > 0 then
		bodyVwapC, depthTotalQ, q1, lowballTrimmed = evalDepthBodyVwap(depthTiers, nQty, dailySold)
		if rawSpotC == nil then
			local d1p = readRungPQ(depthTiers[1])
			if d1p > 0 then rawSpotC = d1p end
		end
	end

	local snapQty = (snapRec and isFinite(snapRec.qty)) and snapRec.qty or nil
	local liveQty = (readableVal(liveRec) and type(liveRec) == "table" and isFinite(liveRec.qty)) and liveRec.qty or nil
	local visQty = (depthTotalQ > 0) and depthTotalQ or (snapQty or liveQty or 0)
	local numAuctions = (snapRec and isFinite(snapRec.numAuctions)) and snapRec.numAuctions or 0
	local hasSupplyMeta = (depthTotalQ > 0) or (snapRec ~= nil) or (liveQty ~= nil)

	-- Step 3: Historical Log-IQR / Log-MAD Envelope (strictly prior completed days + historical; NEVER marketValue alone!)
	local snapHistC = (snapRec and isFinite(snapRec.historical) and snapRec.historical > 0) and snapRec.historical or nil
	if snapHistC == nil and type(ns.IsTSMAvailable) == "function" and ns.IsTSMAvailable()
		and type(ns.QueryTSMMarketBundle) == "function" then
		local b = ns.QueryTSMMarketBundle(itemID)
		if readableVal(b) and type(b) == "table" and isFinite(b.historical) and b.historical > 0 then
			snapHistC = b.historical
		end
	end

	local nH7, price48h = collectPriorDailySeries(itemID, econKey, nowEpoch)
	local hasHist, mLog, histMedC, sigmaLog, qRatio, isLowTrust = evalHistoricalEnvelope(nH7, snapHistC, false)
	if isLowTrust then
		flags = flags + RFLAG_LOW_TRUST
	end

	-- Role-specific clamping (mk-16 Step 3)
	local normC = bodyVwapC
	local isSpiked = false
	local isLowWick = lowballTrimmed
	local thinSupport = false

	if hasSupplyMeta then
		local minSupQ = mmax(3, 2 * nQty)
		if (visQty > 0 and visQty < minSupQ) or (snapRec ~= nil and snapQty == 0)
			or (snapRec ~= nil and numAuctions > 0 and numAuctions < 2) then
			thinSupport = true
		end
	end

	if role == "floor" then
		if hasHist then
			local isThinBook = (hasSupplyMeta and visQty <= 5) or (snapRec ~= nil and numAuctions > 0 and numAuctions <= 2)
			local uHi
			if isThinBook then
				uHi = roundCopper(mmin(mexp(mLog + 2.0 * sigmaLog), 1.50 * histMedC))
			else
				uHi = roundCopper(mexp(mLog + 2.5 * sigmaLog))
			end
			if rawSpotC and rawSpotC > uHi then
				isSpiked = true
			end
			if normC and normC > 0 then
				if normC > uHi then normC = uHi end
			else
				normC = uHi
			end
		end
	elseif role == "craft" then
		if hasHist then
			local thinFront = (q1 > 0 and q1 < mmax(2, nQty)) or lowballTrimmed
			local lLo
			if thinFront then
				lLo = roundCopper(mmax(mexp(mLog - 1.5 * sigmaLog), 0.75 * histMedC))
			else
				lLo = roundCopper(mexp(mLog - 2.0 * sigmaLog))
			end
			if rawSpotC and rawSpotC < lLo then
				isLowWick = true
			end
			if normC and normC > 0 then
				if normC < lLo then normC = lLo end
			else
				normC = lLo
			end
		end
	else
		-- role == "mid": symmetric envelope clamping
		if hasHist then
			local lLo = roundCopper(mexp(mLog - 2.0 * sigmaLog))
			local uHi = roundCopper(mexp(mLog + 2.5 * sigmaLog))
			if rawSpotC and rawSpotC > uHi then isSpiked = true end
			if rawSpotC and rawSpotC < lLo then isLowWick = true end
			if normC and normC > 0 then
				normC = clamp(normC, lLo, uHi)
			else
				normC = roundCopper(histMedC)
			end
		end
	end

	-- Apply hard vendor ceiling (FOREVER_VENDOR_CAP_C or unlimited VENDOR_REAGENTS)
	local cappedByVendor = false
	if vendorCapC and vendorCapC > 0 then
		if normC == nil or normC <= 0 or normC >= vendorCapC then
			normC = vendorCapC
			cappedByVendor = true
			flags = flags + RFLAG_VENDOR_CAP
			if isForeverCap then
				flags = flags + RFLAG_FOREVER_CAP
			end
		end
	end

	-- Compute crash kill-switch flag BEFORE sub-craft recursion overwrites scratch buffers
	local isPureNpcVendor = cappedByVendor and (not isForeverCap)
	local isCrashing = false
	if not isPureNpcVendor then
		local checkP = (bodyVwapC and bodyVwapC > 0) and bodyVwapC or normC
		if checkP and checkP > 0 then
			if price48h and price48h > 0 and checkP <= price48h * C.CRASH_48H_MULT then
				isCrashing = true
			elseif isHist24Crashing(itemID, econKey, checkP) then
				isCrashing = true
			end
		end
		if (not isCrashing) and hasBearishSentiment(itemID, econKey, nowEpoch, optTbl) then
			isCrashing = true
		end
	end

	-- Save scalar state before potential sub-craft recursion (which reuses S.h7 / S.rg / S.normOut)
	local histMedRound = (histMedC and histMedC > 0) and roundCopper(histMedC) or nil

	-- Step 4: Cycle-safe sub-craft floor WITH strict CD (<3600s) & Moat (<=1) guard (mk-16 + mk-18 C5)
	if allowSubCraft and (not isPureNpcVendor) and depth < C.SUBCRAFT_MAX_DEPTH then
		local subC = evalSubCraftCost(itemID, econKey, role, nowEpoch, allowLimited, depth, optTbl)
		if subC and subC > 0 then
			local subCap = (role == "floor") and roundCopper(subC * C.SUBCRAFT_FLOOR_MULT) or subC
			if normC == nil or normC <= 0 or subCap < normC then
				normC = subCap
				flags = flags + RFLAG_SUBCRAFT_CAP
				if rawSpotC and rawSpotC > subCap * 1.50 then
					isSpiked = true
				end
			end
		end
	end

	if isLowWick then flags = flags + RFLAG_LOWBALL_TRIM end
	if isSpiked then flags = flags + RFLAG_SPIKED end
	if thinSupport and (not isPureNpcVendor) then flags = flags + RFLAG_THIN_SUPPORT end
	if isCrashing then flags = flags + RFLAG_CRASH_48H end

	if normC and normC > 0 then
		normC = roundCopper(normC)
	else
		normC = nil
	end
	return normC, rawSpotC, flags, vendorCapC, histMedRound, qRatio
end

--- Public role-aware normalized reagent cost resolver (+0.000000 KB steady GC).
-- Supports BOTH signatures:
--   GetNormalizedReagentCost(itemID, needQty, opts)
--   GetNormalizedReagentCost(itemID, needQty, econKey, role)
-- @return normCostC, rawSpotC, flags, vendorCapC, histMedC, qRatio
function CD.GetNormalizedReagentCost(itemID, needQty, optsOrEcon, roleArg)
	local econKey, role, nowEpoch, allowSub, allowLimited, optTbl, outTbl = nil, nil, 0, nil, false, nil, nil
	if readableVal(optsOrEcon) then
		local t = type(optsOrEcon)
		if t == "table" then
			optTbl = optsOrEcon
			econKey = optTbl.econKey or optTbl.economy or optTbl.econOverride
			role = optTbl.role
			nowEpoch = currentEpoch(optTbl.nowEpoch or optTbl.now)
			if optTbl.allowSubCraft ~= nil then
				allowSub = (optTbl.allowSubCraft == true)
			elseif optTbl.subCraftMode == "smart" or optTbl.subCraftMode == "all_sub" then
				allowSub = true
			elseif optTbl.subCraftMode == "buy_only" then
				allowSub = false
			end
			allowLimited = (optTbl.allowLimited == true)
			if readableVal(optTbl.out) and type(optTbl.out) == "table" then
				outTbl = optTbl.out
			end
		elseif t == "string" then
			econKey = optsOrEcon
			role = (type(roleArg) == "string") and roleArg or nil
			nowEpoch = currentEpoch(nil)
		end
	else
		role = (type(roleArg) == "string") and roleArg or nil
		nowEpoch = currentEpoch(nil)
	end

	if role ~= "floor" and role ~= "craft" and role ~= "mid" then
		role = "mid"
	end
	if allowSub == nil then
		allowSub = (role == "floor")
	end

	local normC, rawSpotC, flags, vendorCapC, histMedC, qRatio =
		evalReagentCost(itemID, needQty, econKey, role, nowEpoch, allowSub, allowLimited, 0, optTbl)

	if outTbl ~= nil then
		outTbl.normCostC    = normC
		outTbl.rawSpotC     = rawSpotC
		outTbl.flags        = flags
		outTbl.vendorCapC   = vendorCapC
		outTbl.histMedC     = histMedC
		outTbl.qRatio       = qRatio
		outTbl.isSpiked     = hasBit(flags, RFLAG_SPIKED)
		outTbl.isLowWick    = hasBit(flags, RFLAG_LOWBALL_TRIM)
		outTbl.thinSupport  = hasBit(flags, RFLAG_THIN_SUPPORT)
		outTbl.usedSubCraft = hasBit(flags, RFLAG_SUBCRAFT_CAP)
		outTbl.isCrashing   = hasBit(flags, RFLAG_CRASH_48H)
		outTbl.depthStale   = hasBit(flags, RFLAG_DEPTH_STALE)
	end
	return normC, rawSpotC, flags, vendorCapC, histMedC, qRatio
end

-- Internal zero-alloc craft cost evaluator across a recipe or all valid recipes for itemID
local function evalCraftCost(itemID, econKey, role, craftQty, nowEpoch, allowSubCraft, allowBoPReagents, allowLimited, recOverride, outTbl, optTbl)
	if not isFinite(itemID) or itemID <= 0 then
		return nil, nil, nil, false, 0, nil
	end
	local itemBoP = ns.ITEM_BOP
	local list = nil
	local singleRec = nil
	if recOverride ~= nil then
		singleRec = recOverride
	else
		local rbo = getRecipesByOutput()
		list = rbo and rbo[itemID] or nil
		if type(list) ~= "table" or #list == 0 then
			return nil, nil, nil, false, 0, nil
		end
	end

	local count = singleRec and 1 or #list
	local bestNormC, bestBaseC, bestRec = nil, nil, nil
	local bestWick, bestHighWick, bestLowWick, bestThinMaj, bestCrash = false, false, false, false, false
	local bestMaxQRatio, bestRgFlags = 1.0, 0
	local bestMissing = 0
	local bestCd = HUGE
	local fallbackRec, fallbackMissing = nil, 0

	for idx = 1, count do
		local cand = singleRec or list[idx]
		if cand and not cand.isEnchant then
			local skipBoP = (not allowBoPReagents) and hasBoPOrSelfReagent(cand, itemID, itemBoP)
			if not skipBoP then
				local rgs = cand.reagents or cand.r
				local rgN = rgs and #rgs or 0
				if rgN > 0 then
					local numMade = (isFinite(cand.numMade) and cand.numMade > 1) and cand.numMade or 1
					local batches = mceil(craftQty / numMade)
					if batches < 1 then batches = 1 end

					local sumNorm, sumBase = 0.0, 0.0
					local missing = 0
					local anyHigh, anyLow, anyCrash = false, false, false
					local spikedCost, thinCost = 0.0, 0.0
					local maxQRatio = 1.0
					local hasV, hasFV, hasLT, hasSp, hasTh, hasSub, hasSt, hasCr, hasLoT, hasLim =
						false, false, false, false, false, false, false, false, false, false

					for k = 1, rgN do
						local rg = rgs[k]
						local rgID = rg and (rg[1] or rg.itemID or rg.id) or nil
						local rgQty = (rg and isFinite(rg[2] or rg.qty) and (rg[2] or rg.qty) > 0) and (rg[2] or rg.qty) or 1
						if rgID and rgID ~= itemID then
							if allowBoPReagents and itemBoP and itemBoP[rgID] == true then
								-- BoP reagent contributes 0 tradeable copper when explicitly allowed
							else
								local needQ = rgQty * batches
								local uNorm, uRaw, uFlags, _, _, uQR =
									evalReagentCost(rgID, needQ, econKey, role, nowEpoch, allowSubCraft, allowLimited, 0, optTbl)
								if uNorm and uNorm > 0 then
									local lineNorm = uNorm * rgQty
									local lineBase = ((uRaw and uRaw > 0) and uRaw or uNorm) * rgQty
									sumNorm = sumNorm + lineNorm
									sumBase = sumBase + lineBase
									if isFinite(uQR) and uQR > maxQRatio then maxQRatio = uQR end
									if hasBit(uFlags, RFLAG_VENDOR_CAP) then hasV = true end
									if hasBit(uFlags, RFLAG_FOREVER_CAP) then hasFV = true end
									if hasBit(uFlags, RFLAG_LOWBALL_TRIM) then hasLT = true; anyLow = true end
									if hasBit(uFlags, RFLAG_SPIKED) then hasSp = true; anyHigh = true; spikedCost = spikedCost + lineNorm end
									if hasBit(uFlags, RFLAG_THIN_SUPPORT) then hasTh = true; thinCost = thinCost + lineNorm end
									if hasBit(uFlags, RFLAG_SUBCRAFT_CAP) then hasSub = true end
									if hasBit(uFlags, RFLAG_DEPTH_STALE) then hasSt = true end
									if hasBit(uFlags, RFLAG_CRASH_48H) then hasCr = true; anyCrash = true end
									if hasBit(uFlags, RFLAG_LOW_TRUST) then hasLoT = true end
									if hasBit(uFlags, RFLAG_LIMITED_SKIP) then hasLim = true end
								else
									missing = missing + 1
								end
							end
						end
					end

					if missing == 0 and sumNorm > 0 then
						local unitNorm = roundCopper(sumNorm / numMade)
						local unitBase = roundCopper(sumBase / numMade)
						local candCd = (isFinite(cand.cd or cand.cooldown) and (cand.cd or cand.cooldown) or 0)
						local better = false
						if bestNormC == nil then
							better = true
						elseif unitNorm < bestNormC then
							better = true
						elseif unitNorm == bestNormC and candCd < bestCd then
							better = true
						end
						if better then
							bestNormC = unitNorm
							bestBaseC = unitBase
							bestRec = cand
							bestCd = candCd
							bestMissing = 0
							bestHighWick = anyHigh
							bestLowWick = anyLow
							bestWick = anyHigh or anyLow
							bestThinMaj = (thinCost > sumNorm * 0.25)
							bestCrash = anyCrash
							bestMaxQRatio = maxQRatio
							bestRgFlags = (hasV and RFLAG_VENDOR_CAP or 0)
								+ (hasFV and RFLAG_FOREVER_CAP or 0)
								+ (hasLT and RFLAG_LOWBALL_TRIM or 0)
								+ (hasSp and RFLAG_SPIKED or 0)
								+ (hasTh and RFLAG_THIN_SUPPORT or 0)
								+ (hasSub and RFLAG_SUBCRAFT_CAP or 0)
								+ (hasSt and RFLAG_DEPTH_STALE or 0)
								+ (hasCr and RFLAG_CRASH_48H or 0)
								+ (hasLoT and RFLAG_LOW_TRUST or 0)
								+ (hasLim and RFLAG_LIMITED_SKIP or 0)
						end
					elseif fallbackRec == nil or missing < fallbackMissing then
						fallbackRec = cand
						fallbackMissing = missing
					end
				end
			end
		end
	end

	local matched = bestRec or fallbackRec
	if matched == nil then
		if outTbl ~= nil then
			outTbl.normCraftC = nil
			outTbl.baseCraftC = nil
			outTbl.moatTier = nil
			outTbl.moatMask = 0
			outTbl.reagentWick = false
			outTbl.missingPriceCount = 0
			outTbl.matchedRec = nil
		end
		return nil, nil, nil, false, 0, nil
	end

	local moatTier, moatMask = CD.GetRecipeMoatTier(matched)
	if recOverride == nil then
		local itemTier, itemMask = CD.GetItemMoatTier(itemID)
		if itemTier ~= nil and itemTier < moatTier then
			moatTier = itemTier
			moatMask = itemMask
		end
	end
	local finalMissing = (bestRec ~= nil) and bestMissing or fallbackMissing

	if outTbl ~= nil then
		outTbl.normCraftC        = bestNormC
		outTbl.baseCraftC        = bestBaseC
		outTbl.moatTier          = moatTier
		outTbl.moatMask          = moatMask
		outTbl.reagentWick       = bestWick
		outTbl.hasHighWick       = bestHighWick
		outTbl.hasLowWick        = bestLowWick
		outTbl.hasThinMajor      = bestThinMaj
		outTbl.hasCrashReagent   = bestCrash
		outTbl.maxRgQRatio       = bestMaxQRatio
		outTbl.reagentFlags      = bestRgFlags
		outTbl.missingPriceCount = finalMissing
		outTbl.matchedRec        = matched
	end
	return bestNormC, bestBaseC, moatTier, bestWick, finalMissing, matched
end

--- Public normalized craft cost evaluator (+0.000000 KB steady GC).
-- Supports GetNormalizedCraftCost(itemID, opts) or GetNormalizedCraftCost(itemID, econKey, opts).
-- @return normCraftC, baseCraftC, moatTier, reagentWickFlag, missingPriceCount, matchedRec
function CD.GetNormalizedCraftCost(itemID, optsOrEcon, optsArg)
	local econKey, role, craftQty, nowEpoch, allowSub, allowBoP, allowLimited, recOv, outTbl, optTbl =
		nil, "craft", 1, 0, nil, false, false, nil, nil, nil
	if readableVal(optsOrEcon) then
		if type(optsOrEcon) == "table" then
			optTbl = optsOrEcon
		elseif type(optsOrEcon) == "string" then
			econKey = optsOrEcon
			if readableVal(optsArg) and type(optsArg) == "table" then
				optTbl = optsArg
			end
		end
	elseif readableVal(optsArg) and type(optsArg) == "table" then
		optTbl = optsArg
	end

	if optTbl ~= nil then
		if econKey == nil then econKey = optTbl.econKey or optTbl.economy or optTbl.econOverride end
		if optTbl.role == "floor" or optTbl.role == "craft" or optTbl.role == "mid" then
			role = optTbl.role
		end
		local q = optTbl.qty or optTbl.craftQty
		if isFinite(q) and q > 0 then craftQty = mceil(q) end
		nowEpoch = currentEpoch(optTbl.nowEpoch or optTbl.now)
		if optTbl.allowSubCraft ~= nil then
			allowSub = (optTbl.allowSubCraft == true)
		elseif optTbl.subCraftMode == "smart" or optTbl.subCraftMode == "all_sub" then
			allowSub = true
		elseif optTbl.subCraftMode == "buy_only" then
			allowSub = false
		end
		allowBoP = (optTbl.allowBoPReagents == true)
		allowLimited = (optTbl.allowLimited == true)
		if readableVal(optTbl.rec) and type(optTbl.rec) == "table" then recOv = optTbl.rec end
		if readableVal(optTbl.out) and type(optTbl.out) == "table" then outTbl = optTbl.out end
	else
		nowEpoch = currentEpoch(nil)
	end
	if allowSub == nil then
		allowSub = (role == "floor")
	end

	return evalCraftCost(itemID, econKey, role, craftQty, nowEpoch, allowSub, allowBoP, allowLimited, recOv, outTbl, optTbl)
end

---------------------------------------------------------------------------------------------------
-- 4. Strict 6-Gate Below-Mat Arbitrage Predicate (mk-9 / mk-10 / mk-15 / mk-20 T-D08)
---------------------------------------------------------------------------------------------------

local function populateBmOut(outTbl, ok, reason, discPct, normCC, targetC, netProfC, moatTier)
	if outTbl ~= nil then
		outTbl.isBargain    = ok
		outTbl.reasonCode   = reason
		outTbl.discountPct  = discPct
		outTbl.normCraftC   = normCC
		outTbl.targetExitC  = targetC
		outTbl.netProfitC   = netProfC
		outTbl.moatTier     = moatTier
	end
end

--- Strict 6-gate BUY <MAT predicate (X >= 20% Faction / 30% Neutral, dual Log-IQR clean,
--- not leveling dump, liquid + deposit capped, conservative target, zero reagent-crash kill switch).
-- Supports IsVerifiedBelowMatBargain(itemID, buyC, opts) or IsVerifiedBelowMatBargain(itemID, buyC, econKey, opts).
-- @return isBargain (bool), reasonCode (string), discountPct (num), normCraftC (num|nil), targetExitC (num|nil), netProfitC (num|nil)
function CD.IsVerifiedBelowMatBargain(itemID, buyC, optsOrEcon, optsArg)
	if not isFinite(itemID) or itemID <= 0 or not isFinite(buyC) or buyC <= 0 then
		return false, "INVALID_INPUT", 0, nil, nil, nil
	end
	local econKey, optTbl, outTbl = nil, nil, nil
	if readableVal(optsOrEcon) then
		if type(optsOrEcon) == "table" then
			optTbl = optsOrEcon
		elseif type(optsOrEcon) == "string" then
			econKey = optsOrEcon
			if readableVal(optsArg) and type(optsArg) == "table" then
				optTbl = optsArg
			end
		end
	elseif readableVal(optsArg) and type(optsArg) == "table" then
		optTbl = optsArg
	end
	if optTbl ~= nil then
		if econKey == nil then econKey = optTbl.econKey or optTbl.economy or optTbl.econOverride end
		if readableVal(optTbl.out) and type(optTbl.out) == "table" then outTbl = optTbl.out end
	end

	local nowEpoch = currentEpoch(optTbl and (optTbl.nowEpoch or optTbl.now) or nil)
	local allowLimited = (optTbl and optTbl.allowLimited == true) or false
	local recOv = (optTbl and readableVal(optTbl.rec) and type(optTbl.rec) == "table") and optTbl.rec or nil

	-- Gate 1a: Normalized reagent craft cost (role = "floor", sub-craft CD/M2+ guarded)
	local cOut = S.bmCraftOut
	local normCC, _, moatTier, _, missingCnt, matchedRec =
		evalCraftCost(itemID, econKey, "floor", 1, nowEpoch, true, false, allowLimited, recOv, cOut, optTbl)
	if not normCC or normCC <= 0 or missingCnt > 0 or not matchedRec then
		populateBmOut(outTbl, false, "NO_RECIPE", 0, normCC, nil, nil, moatTier)
		return false, "NO_RECIPE", 0, normCC, nil, nil
	end
	local discPct = (1.0 - (buyC / normCC)) * 100.0
	local hasHighWick = (cOut.hasHighWick == true)
	local hasThinMajor = (cOut.hasThinMajor == true)
	local hasCrashRg = (cOut.hasCrashReagent == true)
	local maxRgQRatio = cOut.maxRgQRatio or 1.0

	-- Gate 6 (checked early when crash signal present): Reagent-crash kill switch (-1 news or <= -15% 48h drop)
	if hasCrashRg or (optTbl and optTbl.reagentCrash == true) then
		populateBmOut(outTbl, false, "REAGENT_CRASH", discPct, normCC, nil, nil, moatTier)
		return false, "REAGENT_CRASH", discPct, normCC, nil, nil
	end
	if hasHighWick then
		populateBmOut(outTbl, false, "REAGENT_WICK", discPct, normCC, nil, nil, moatTier)
		return false, "REAGENT_WICK", discPct, normCC, nil, nil
	end
	if hasThinMajor then
		populateBmOut(outTbl, false, "REAGENT_THIN", discPct, normCC, nil, nil, moatTier)
		return false, "REAGENT_THIN", discPct, normCC, nil, nil
	end
	if maxRgQRatio > C.BM_MAX_IQR_RATIO then
		populateBmOut(outTbl, false, "REAGENT_VOLATILE", discPct, normCC, nil, nil, moatTier)
		return false, "REAGENT_VOLATILE", discPct, normCC, nil, nil
	end

	-- Gate 1b: Output Log-IQR candlestick body cleanliness (buyC <= 0.92 * outMed7d, q75/q25 <= 2.50)
	local cls = (ns.ITEM_CLASS and ns.ITEM_CLASS[itemID]) or -1
	local isEquip = (cls == 2 or cls == 4)
	local outMed7d = (optTbl and isFinite(optTbl.outMed7d) and optTbl.outMed7d > 0) and optTbl.outMed7d or nil
	local outQRatio = (optTbl and isFinite(optTbl.outQRatio) and optTbl.outQRatio > 0) and optTbl.outQRatio or nil
	if outMed7d == nil or outQRatio == nil then
		local nOut = collectPriorDailySeries(itemID, econKey, nowEpoch)
		local snapHist = nil
		if type(ns.QueryLocalSnapshot) == "function" then
			local _, sr = ns.QueryLocalSnapshot(itemID, econKey)
			if readableVal(sr) and type(sr) == "table" and isFinite(sr.historical) and sr.historical > 0 then
				snapHist = sr.historical
			end
		end
		local hasOut, _, oM, _, oQR = evalHistoricalEnvelope(nOut, snapHist, isEquip)
		if outMed7d == nil and hasOut and oM and oM > 0 then
			outMed7d = roundCopper(oM)
		end
		if outQRatio == nil then
			outQRatio = oQR
		end
	end
	if not outMed7d or outMed7d <= 0 then
		populateBmOut(outTbl, false, "OUTPUT_UNANCHORED", discPct, normCC, nil, nil, moatTier)
		return false, "OUTPUT_UNANCHORED", discPct, normCC, nil, nil
	end
	if outQRatio > C.BM_MAX_IQR_RATIO then
		populateBmOut(outTbl, false, "OUTPUT_VOLATILE", discPct, normCC, nil, nil, moatTier)
		return false, "OUTPUT_VOLATILE", discPct, normCC, nil, nil
	end
	if buyC > mfloor(outMed7d * C.BM_OUT_BODY_MULT + 0.5) then
		populateBmOut(outTbl, false, "NOT_BELOW_OUTPUT_BODY", discPct, normCC, nil, nil, moatTier)
		return false, "NOT_BELOW_OUTPUT_BODY", discPct, normCC, nil, nil
	end

	-- Gate 2: Not a chronic leveling-byproduct dump (mk-11 V5 + mk-12 mpSrc)
	local isLvl = classifyLevelingCore(itemID, matchedRec, econKey, nowEpoch)
	if isLvl then
		populateBmOut(outTbl, false, "LEVELING_DUMP", discPct, normCC, nil, nil, moatTier)
		return false, "LEVELING_DUMP", discPct, normCC, nil, nil
	end

	-- Gate 3: Discount floor X >= 20% Faction AH (<= 0.80 * normCC) or X >= 30% Neutral AH (<= 0.70 * normCC)
	local isNeutral = false
	if optTbl and optTbl.isNeutral ~= nil then
		isNeutral = (optTbl.isNeutral == true)
	elseif econKey ~= nil and type(econKey) == "string" then
		if econKey == S.lastEconRaw then
			isNeutral = S.lastEconNeutral
		else
			isNeutral = (type(ns.IsNeutralEconKey) == "function" and ns.IsNeutralEconKey(econKey) == true) or false
			S.lastEconRaw = econKey
			S.lastEconNeutral = isNeutral
		end
	elseif optTbl and isFinite(optTbl.ahCutRate) and optTbl.ahCutRate >= 0.149 then
		isNeutral = true
	elseif type(ns.IsNeutralAHActive) == "function" and ns.IsNeutralAHActive(nil) == true then
		isNeutral = true
	end
	local maxBuyMult = isNeutral and C.BM_NEUTRAL_MULT or C.BM_FACTION_MULT
	if buyC > mfloor(normCC * maxBuyMult + 1e-9) then
		populateBmOut(outTbl, false, "DISCOUNT_TOO_SHALLOW", discPct, normCC, nil, nil, moatTier)
		return false, "DISCOUNT_TOO_SHALLOW", discPct, normCC, nil, nil
	end

	-- Gate 4: Minimum ticket (>= 0.50g), liquidity (ds7d >= 5 or BoE spd >= 0.25 & effSupply < 10), 8h deposit cap
	local minBuyC = (optTbl and isFinite(optTbl.minBuyC) and optTbl.minBuyC >= 0) and optTbl.minBuyC or C.BM_MIN_BUY_C
	if buyC < minBuyC then
		populateBmOut(outTbl, false, "BELOW_MIN_TICKET", discPct, normCC, nil, nil, moatTier)
		return false, "BELOW_MIN_TICKET", discPct, normCC, nil, nil
	end

	local ds7d = (optTbl and isFinite(optTbl.ds7d)) and optTbl.ds7d or nil
	if ds7d == nil and type(ns.GetDailySold) == "function" then
		local ds = ns.GetDailySold(itemID, econKey)
		if isFinite(ds) then ds7d = ds end
	end
	local liqOk = (ds7d ~= nil and ds7d >= C.BM_MIN_DS7D)
	if (not liqOk) and isEquip then
		local spd = (optTbl and isFinite(optTbl.spd)) and optTbl.spd or (ds7d or 0)
		local effSup = (optTbl and isFinite(optTbl.effSupply)) and optTbl.effSupply or nil
		if effSup == nil and type(ns.GetNumListed) == "function" then
			local nl = ns.GetNumListed(itemID, econKey)
			if isFinite(nl) then effSup = nl end
		end
		if spd >= C.BM_BOE_MIN_SPD and effSup ~= nil and effSup < C.BM_BOE_MAX_SUPPLY then
			liqOk = true
		end
	end
	if not liqOk then
		populateBmOut(outTbl, false, "LOW_LIQUIDITY", discPct, normCC, nil, nil, moatTier)
		return false, "LOW_LIQUIDITY", discPct, normCC, nil, nil
	end

	local dep8C = (optTbl and isFinite(optTbl.dep8C) and optTbl.dep8C >= 0) and optTbl.dep8C or nil
	if dep8C == nil then
		local vSell = (optTbl and isFinite(optTbl.vendorSell) and optTbl.vendorSell >= 0) and optTbl.vendorSell or nil
		if vSell == nil and type(ns.GetVendorSellPrice) == "function" then
			vSell = ns.GetVendorSellPrice(itemID)
		end
		if vSell == nil and ns.ITEM_VENDOR_SELL then
			vSell = ns.ITEM_VENDOR_SELL[itemID]
		end
		if isFinite(vSell) and vSell >= 0 then
			local rate = isNeutral and 25 or 5
			dep8C = mmax(100, mfloor(vSell * rate * 8 / 200))
		elseif type(ns.GetAHListingDeposit) == "function" then
			local d = ns.GetAHListingDeposit(itemID, 2, 1, nil, econKey)
			dep8C = (isFinite(d) and d > 0) and d or 100
		else
			dep8C = 100
		end
	end
	local dep8Ratio = dep8C / buyC
	if dep8Ratio > C.BM_MAX_DEP8_RATIO then
		local floorRelaxed = false
		if dep8Ratio <= C.BM_FLOOR_DEP8_RATIO then
			local _, _, recPct = CD.ComputeHardFloorMetrics(itemID, nil, buyC, optTbl and optTbl.sellSource or nil, optTbl)
			if isFinite(recPct) and recPct >= C.BM_FLOOR_REC_PCT then
				floorRelaxed = true
			end
		end
		if not floorRelaxed then
			populateBmOut(outTbl, false, "DEPOSIT_TRAP", discPct, normCC, nil, nil, moatTier)
			return false, "DEPOSIT_TRAP", discPct, normCC, nil, nil
		end
	end

	-- Gate 5: Conservative target exit <= min(0.95 * normCraftC, 0.98 * outMed7d) with positive net profit
	local targetExitC = mfloor(mmin(normCC * C.BM_EXIT_CRAFT_MULT, outMed7d * C.BM_EXIT_OUT_MULT) + 0.5)
	local ahCut = (optTbl and isFinite(optTbl.ahCutRate) and optTbl.ahCutRate >= 0 and optTbl.ahCutRate < 0.99)
		and optTbl.ahCutRate or (isNeutral and 0.15 or 0.05)
	local netExitC = mfloor(targetExitC * (1.0 - ahCut) + 0.5) - dep8C
	local netProfitC = netExitC - buyC
	if targetExitC <= buyC or netProfitC <= 0 then
		populateBmOut(outTbl, false, "NEGATIVE_NET_EXIT", discPct, normCC, targetExitC, netProfitC, moatTier)
		return false, "NEGATIVE_NET_EXIT", discPct, normCC, targetExitC, netProfitC
	end

	populateBmOut(outTbl, true, "VERIFIED_BELOW_MAT", discPct, normCC, targetExitC, netProfitC, moatTier)
	return true, "VERIFIED_BELOW_MAT", discPct, normCC, targetExitC, netProfitC
end

---------------------------------------------------------------------------------------------------
-- 5. Unified Non-Manipulable Hard Salvage Floor (mk-17 Rule G4 + EF-02 / EF-03 Guards)
---------------------------------------------------------------------------------------------------

--- Compute non-manipulable downside salvage hard floor: max(verifiedVendorSell, normDE_net).
-- Excludes sellSource == "est" (68 BoECatalog epics) and protects dynamically scaled BoEs
-- (dynFlags > 0) against synthetic bare "item:<id>" link mis-tagging (mk-17 EF-02 / EF-03).
-- @return hardFloor, floorSource, recoveryPct, maxLossCopper, tier, needsLiveHydration
function CD.ComputeHardFloorMetrics(itemID, itemLink, buyC, sellSource, opts)
	local optTbl = (readableVal(opts) and type(opts) == "table") and opts or nil
	local econKey = optTbl and (optTbl.econKey or optTbl.economy or optTbl.econOverride) or nil
	local ahCutRate = optTbl and optTbl.ahCutRate or nil
	local expDepBurn = (optTbl and isFinite(optTbl.expDepositBurn) and optTbl.expDepositBurn > 0)
		and mfloor(optTbl.expDepositBurn) or 0

	local vendorSell = (optTbl and isFinite(optTbl.vendorSell) and optTbl.vendorSell > 0) and optTbl.vendorSell or nil
	local db2Sell = (optTbl and isFinite(optTbl.db2SellPrice) and optTbl.db2SellPrice > 0) and optTbl.db2SellPrice or nil
	local dynFlags = (optTbl and isFinite(optTbl.dynFlags)) and mfloor(optTbl.dynFlags) or nil
	if dynFlags == nil and isFinite(itemID) and itemID > 0 then
		local ad = ns.ArmoryData
		if readableVal(ad) and type(ad) == "table" and type(ad.GetSellPriceIfLoaded) == "function" then
			local adSell, adDyn = ad.GetSellPriceIfLoaded(itemID)
			if isFinite(adDyn) then dynFlags = mfloor(adDyn) end
			if db2Sell == nil and isFinite(adSell) and adSell > 0 then db2Sell = adSell end
		end
	end
	dynFlags = dynFlags or 0

	local effSource = (readableVal(sellSource) and type(sellSource) == "string") and sellSource or nil
	if effSource == nil and optTbl and readableVal(optTbl.vendorSellSource) and type(optTbl.vendorSellSource) == "string" then
		effSource = optTbl.vendorSellSource
	end

	-- mk-17 EF-02: Never trust bare "item:ID" link as live-verified on dynamically scaled BoEs (dynFlags > 0)
	local bareLink = isBareItemLink(itemLink)
	local needsLiveHydration = false
	if dynFlags > 0 and bareLink then
		needsLiveHydration = true
		if effSource == "live" then
			-- Downgrade synthetic bare-link "live" claim; keep exact db2 base floor only if explicitly supplied
			if db2Sell ~= nil then
				vendorSell = db2Sell
				effSource = "db2"
			else
				vendorSell = 0
				effSource = "unverified_scaled"
			end
		elseif vendorSell == nil and db2Sell ~= nil and effSource ~= "est" then
			vendorSell = db2Sell
			effSource = "db2"
		end
	elseif vendorSell == nil and effSource ~= "est" and isFinite(itemID) and itemID > 0 then
		local getItemInfo = (_G and _G.C_Item and _G.C_Item.GetItemInfo) or (_G and _G.GetItemInfo)
		if (not bareLink) and type(getItemInfo) == "function" then
			local _, _, _, _, _, _, _, _, _, _, liveS = getItemInfo(itemLink)
			if isFinite(liveS) and liveS > 0 then
				vendorSell = liveS
				effSource = "live"
			end
		elseif dynFlags == 0 then
			if type(ns.GetVendorSellPrice) == "function" then
				local vs = ns.GetVendorSellPrice(itemID)
				if isFinite(vs) and vs > 0 then
					vendorSell = vs
					effSource = effSource or "catalog"
				end
			elseif ns.ITEM_VENDOR_SELL and isFinite(ns.ITEM_VENDOR_SELL[itemID]) and ns.ITEM_VENDOR_SELL[itemID] > 0 then
				vendorSell = ns.ITEM_VENDOR_SELL[itemID]
				effSource = effSource or "catalog"
			end
		end
	end

	-- mk-17 EF-03: Never credit estimated ('est') vendor sell (e.g., 68 BoECatalog epics) as a guaranteed floor
	local verifiedVendor = 0
	if effSource ~= "est" and effSource ~= "unverified_scaled" and isFinite(vendorSell) and vendorSell > 0 then
		verifiedVendor = mfloor(vendorSell)
	end

	-- Normalized DE hard floor (uses Disenchant.lua zero-alloc normalized + zero-partial-price memo)
	local normDE = 0
	if isFinite(itemID) and itemID > 0
		and not (ns.DE_NON_DISENCHANTABLE and ns.DE_NON_DISENCHANTABLE[itemID]) then
		local classID = (optTbl and isFinite(optTbl.classID)) and mfloor(optTbl.classID) or nil
		local quality = (optTbl and isFinite(optTbl.quality)) and mfloor(optTbl.quality) or nil
		local ilvl = (optTbl and isFinite(optTbl.ilvl)) and mfloor(optTbl.ilvl) or nil
		local deEligible = true
		if classID == nil or quality == nil or ilvl == nil then
			local dm = ns.DE_ITEM_META and ns.DE_ITEM_META[itemID] or nil
			if readableVal(dm) and type(dm) == "table" then
				local dIlvl = dm.ilvl or dm.i
				if classID == nil and isFinite(dm.c) then classID = mfloor(dm.c) end
				if quality == nil and isFinite(dm.q) then quality = mfloor(dm.q) end
				if ilvl == nil and isFinite(dIlvl) then ilvl = mfloor(dIlvl) end
				if (classID == 4 and dm.sc == 5) or (classID == 2 and (dm.sc == 20 or dm.sc == 16))
					or (type(dm.eq) == "string" and C.DE_EXCLUDED_EQ[dm.eq]) then
					deEligible = false
				end
			else
				local packed = ns.DE_EQUIP_PACKED and ns.DE_EQUIP_PACKED[itemID] or nil
				if isFinite(packed) and packed > 0 then
					local pq = packed % 8
					local pIlvl = mfloor(packed / 8) % 512
					local pClass = ((mfloor(packed / 4096) % 2) == 0) and 2 or 4
					local pSc = mfloor(packed / 8192) % 32
					local pInv = mfloor(packed / 262144) % 64
					if classID == nil then classID = pClass end
					if quality == nil then quality = pq end
					if ilvl == nil then ilvl = pIlvl end
					if (pClass == 4 and pSc == 5) or (pClass == 2 and (pSc == 20 or pSc == 16))
						or C.DE_EXCLUDED_INV[pInv] then
						deEligible = false
					end
				end
			end
		end
		local fastDE = ns.GetFastNormalizedDEValue or ns.GetFastDEExpectedValue
		if deEligible and type(fastDE) == "function" and classID ~= nil and quality ~= nil and ilvl ~= nil
			and (classID == 2 or classID == 4) and quality >= 2 and quality <= 4 and ilvl >= 5 then
			local deNet = fastDE(classID, quality, ilvl, false, true, econKey, ahCutRate)
			if isFinite(deNet) and deNet > 0 then
				normDE = mfloor(deNet)
			end
		end
	end

	local hardFloor = (verifiedVendor >= normDE) and verifiedVendor or normDE
	local floorSource = (hardFloor <= 0) and "none" or ((verifiedVendor >= normDE) and "vendor" or "de_norm")
	local buyCopper = (isFinite(buyC) and buyC > 0) and mfloor(buyC) or 0
	local recoveryPct = (buyCopper > 0) and ((hardFloor / buyCopper) * 100.0) or 0.0
	local maxLossCopper = mmax(0, buyCopper - hardFloor) + expDepBurn
	local tier = (recoveryPct >= 80.0) and "FLOOR_SAFE"
		or ((recoveryPct >= 50.0) and "FLOOR_CUSHION" or "FLOOR_EXPOSED")

	if optTbl and readableVal(optTbl.out) and type(optTbl.out) == "table" then
		local o = optTbl.out
		o.hardFloor          = hardFloor
		o.floorSource        = floorSource
		o.recoveryPct        = recoveryPct
		o.maxLossCopper      = maxLossCopper
		o.tier               = tier
		o.verifiedVendor     = verifiedVendor
		o.normDE             = normDE
		o.needsLiveHydration = needsLiveHydration
	end

	return hardFloor, floorSource, recoveryPct, maxLossCopper, tier, needsLiveHydration
end

-- Export namespace & top-level convenience aliases (matching Track D / mk-11 / mk-12 / mk-16 / mk-17)
ns.CraftDefense = CD
ns.GetRecipeMoatTier = CD.GetRecipeMoatTier
ns.GetItemMoatTier = CD.GetItemMoatTier
ns.MOAT_TIER_LABELS = C.MOAT_TIER_LABELS
ns.ClassifyLevelingByproduct = CD.ClassifyLevelingByproduct
ns.GetNormalizedReagentCost = CD.GetNormalizedReagentCost
ns.GetNormalizedCraftCost = CD.GetNormalizedCraftCost
ns.IsVerifiedBelowMatBargain = CD.IsVerifiedBelowMatBargain
ns.ComputeHardFloorMetrics = CD.ComputeHardFloorMetrics

return CD
