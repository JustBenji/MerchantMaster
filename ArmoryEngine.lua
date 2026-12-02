-- MerchantMaster: Armory & Spell-School Optimizer Engine
-- Clean-room original MerchantMaster implementation (Lua 5.1 compatible, ASCII-only).

local _, ns = ...

local ArmoryEngine = {}
ns.ArmoryEngine = ArmoryEngine

local pairs = pairs
local ipairs = ipairs
local type = type
local tonumber = tonumber
local tostring = tostring
local pcall = pcall
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local math_huge = math.huge
local string_format = string.format
local string_lower = string.lower
local string_upper = string.upper
local string_find = string.find
local string_match = string.match
local string_gsub = string.gsub
local table_concat = table.concat
local table_sort = table.sort

---------------------------------------------------------------------------------------------------
-- Secret-Value & Numeric Safety Helpers
---------------------------------------------------------------------------------------------------

local function readable(v)
	return not (_G.issecretvalue and _G.issecretvalue(v))
		and not (type(v) == "table" and _G.issecrettable and _G.issecrettable(v))
end

local function finiteNumber(v, allowNeg)
	if not readable(v) or type(v) ~= "number" or v ~= v or v == math_huge or v == -math_huge then
		return nil
	end
	if not allowNeg and v < 0 then
		return nil
	end
	return v
end

local function statNum(stats, key)
	if type(stats) ~= "table" then return 0 end
	local v = finiteNumber(stats[key], true)
	return v or 0
end

local function roundInt(v)
	if not finiteNumber(v, true) then return 0 end
	if v >= 0 then
		return math_floor(v + 0.5)
	end
	return -math_floor(-v + 0.5)
end

local function round1(v)
	if not finiteNumber(v, true) then return 0 end
	return math_floor(v * 10 + 0.5) / 10
end

local function hasBit(mask, bitIndex)
	if not finiteNumber(mask, true) or mask <= 0 then return false end
	local divisor = 2 ^ bitIndex
	return (math_floor(mask / divisor) % 2) == 1
end

local function validIcon(v)
	return readable(v) and ((type(v) == "number" and v > 0) or (type(v) == "string" and v ~= ""))
end

local EMPTY_TABLE = {}

---------------------------------------------------------------------------------------------------
-- Schools, Ratings, Classes & Slot Constants
---------------------------------------------------------------------------------------------------

ArmoryEngine.SCHOOLS = {
	{ key = "shadow",  label = "Shadow",  short = "Shad" },
	{ key = "fire",    label = "Fire",    short = "Fire" },
	{ key = "frost",   label = "Frost",   short = "Frst" },
	{ key = "arcane",  label = "Arcane",  short = "Arc" },
	{ key = "nature",  label = "Nature",  short = "Nat" },
	{ key = "holy",    label = "Holy",    short = "Holy" },
	{ key = "healing", label = "Healing", short = "Heal" },
	{ key = "all_sp",  label = "All SP",  short = "SP" },
	{ key = "melee",   label = "Melee",   short = "Melee" },
	{ key = "ranged",  label = "Ranged",  short = "Rang" },
	{ key = "tank",    label = "Tank",    short = "Tank" },
}

ArmoryEngine.SCHOOL_BY_KEY = {}
for i = 1, #ArmoryEngine.SCHOOLS do
	local s = ArmoryEngine.SCHOOLS[i]
	ArmoryEngine.SCHOOL_BY_KEY[s.key] = s
end

-- WoW: Forever Level 60 CombatRatings divisors (rating per 1%)
ArmoryEngine.COMBAT_RATING_DIVISORS = {
	crit = 14,
	hit = 10,
	haste = 10,
	expertise = 10,
	dodge = 12,
	parry = 15,
	block = 5,
}

ArmoryEngine.STAT_SLOT_IDS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }
ArmoryEngine.COSMETIC_SLOT_IDS = { 4, 19 }

local CONST = {
	SPELL_SCHOOL_ORDER = {
		{ key = "shadow", label = "Shadow" },
		{ key = "fire",   label = "Fire" },
		{ key = "frost",  label = "Frost" },
		{ key = "arcane", label = "Arcane" },
		{ key = "nature", label = "Nature" },
		{ key = "holy",   label = "Holy" },
	},
	SPELL_SCHOOL_SET = {
		shadow = true,
		fire = true,
		frost = true,
		arcane = true,
		nature = true,
		holy = true,
	},
	DEFAULT_SCHOOL_BY_CLASS = {
		WARLOCK = "shadow",
		PRIEST = "shadow",
		MAGE = "frost",
		PALADIN = "holy",
		DRUID = "nature",
		SHAMAN = "nature",
		HUNTER = "ranged",
		ROGUE = "melee",
		WARRIOR = "melee",
	},
	CLASS_FILE_TO_ID = {
		WARRIOR = 1,
		PALADIN = 2,
		HUNTER = 3,
		ROGUE = 4,
		PRIEST = 5,
		SHAMAN = 7,
		MAGE = 8,
		WARLOCK = 9,
		DRUID = 11,
	},
	SLOT_NAMES = {
		[1]  = "Head",
		[2]  = "Neck",
		[3]  = "Shoulder",
		[4]  = "Shirt",
		[5]  = "Chest",
		[6]  = "Waist",
		[7]  = "Legs",
		[8]  = "Feet",
		[9]  = "Wrist",
		[10] = "Hands",
		[11] = "Ring 1",
		[12] = "Ring 2",
		[13] = "Trinket 1",
		[14] = "Trinket 2",
		[15] = "Back",
		[16] = "Main Hand",
		[17] = "Off Hand",
		[18] = "Ranged",
		[19] = "Tabard",
	},
	EQUIPLOC_SLOTS = {
		INVTYPE_HEAD           = { 1 },
		INVTYPE_NECK           = { 2 },
		INVTYPE_SHOULDER       = { 3 },
		INVTYPE_CHEST          = { 5 },
		INVTYPE_ROBE           = { 5 },
		INVTYPE_WAIST          = { 6 },
		INVTYPE_LEGS           = { 7 },
		INVTYPE_FEET           = { 8 },
		INVTYPE_WRIST          = { 9 },
		INVTYPE_HAND           = { 10 },
		INVTYPE_FINGER         = { 11, 12 },
		INVTYPE_TRINKET        = { 13, 14 },
		INVTYPE_CLOAK          = { 15 },
		INVTYPE_WEAPON         = { 16, 17 },
		INVTYPE_WEAPONMAINHAND = { 16 },
		INVTYPE_2HWEAPON       = { 16 },
		INVTYPE_WEAPONOFFHAND  = { 17 },
		INVTYPE_SHIELD         = { 17 },
		INVTYPE_HOLDABLE       = { 17 },
		INVTYPE_RANGED         = { 18 },
		INVTYPE_RANGEDRIGHT    = { 18 },
		INVTYPE_THROWN         = { 18 },
		INVTYPE_RELIC          = { 18 },
	},
	EQUIPLOC_LABELS = {
		INVTYPE_HEAD           = "Head",
		INVTYPE_NECK           = "Neck",
		INVTYPE_SHOULDER       = "Shoulder",
		INVTYPE_BODY           = "Shirt",
		INVTYPE_CHEST          = "Chest",
		INVTYPE_ROBE           = "Chest",
		INVTYPE_WAIST          = "Waist",
		INVTYPE_LEGS           = "Legs",
		INVTYPE_FEET           = "Feet",
		INVTYPE_WRIST          = "Wrist",
		INVTYPE_HAND           = "Hands",
		INVTYPE_FINGER         = "Ring",
		INVTYPE_TRINKET        = "Trinket",
		INVTYPE_CLOAK          = "Back",
		INVTYPE_WEAPON         = "1H",
		INVTYPE_WEAPONMAINHAND = "Main Hand",
		INVTYPE_2HWEAPON       = "2H",
		INVTYPE_WEAPONOFFHAND  = "Off Hand",
		INVTYPE_SHIELD         = "Shield",
		INVTYPE_HOLDABLE       = "Off Hand",
		INVTYPE_RANGED         = "Ranged",
		INVTYPE_RANGEDRIGHT    = "Ranged",
		INVTYPE_THROWN         = "Thrown",
		INVTYPE_RELIC          = "Relic",
		INVTYPE_TABARD         = "Tabard",
	},
	SLOT_TO_EQUIPLOC = {
		[1]  = "INVTYPE_HEAD",
		[2]  = "INVTYPE_NECK",
		[3]  = "INVTYPE_SHOULDER",
		[5]  = "INVTYPE_CHEST",
		[6]  = "INVTYPE_WAIST",
		[7]  = "INVTYPE_LEGS",
		[8]  = "INVTYPE_FEET",
		[9]  = "INVTYPE_WRIST",
		[10] = "INVTYPE_HAND",
		[11] = "INVTYPE_FINGER",
		[12] = "INVTYPE_FINGER",
		[13] = "INVTYPE_TRINKET",
		[14] = "INVTYPE_TRINKET",
		[15] = "INVTYPE_CLOAK",
		[16] = "INVTYPE_WEAPON",
		[17] = "INVTYPE_SHIELD",
		[18] = "INVTYPE_RANGED",
	},
	COSMETIC_EQUIPLOCS = {
		INVTYPE_BODY = true,
		INVTYPE_TABARD = true,
		INVTYPE_BAG = true,
		INVTYPE_AMMO = true,
		INVTYPE_QUIVER = true,
	},
	-- Weapon subclass proficiencies (classID == 2):
	-- 0:1H Axe, 1:2H Axe, 2:Bow, 3:Gun, 4:1H Mace, 5:2H Mace, 6:Polearm,
	-- 7:1H Sword, 8:2H Sword, 10:Staff, 13:Fist, 15:Dagger, 16:Thrown, 18:Crossbow, 19:Wand
	CLASS_WEAPON_SUBS = {
		WARRIOR = { [0]=1,[1]=1,[2]=1,[3]=1,[4]=1,[5]=1,[6]=1,[7]=1,[8]=1,[10]=1,[13]=1,[15]=1,[16]=1,[18]=1 },
		PALADIN = { [0]=1,[1]=1,[4]=1,[5]=1,[6]=1,[7]=1,[8]=1 },
		HUNTER  = { [0]=1,[1]=1,[2]=1,[3]=1,[6]=1,[7]=1,[8]=1,[10]=1,[13]=1,[15]=1,[16]=1,[18]=1 },
		ROGUE   = { [2]=1,[3]=1,[4]=1,[7]=1,[13]=1,[15]=1,[16]=1,[18]=1 },
		PRIEST  = { [4]=1,[10]=1,[15]=1,[19]=1 },
		SHAMAN  = { [0]=1,[1]=1,[4]=1,[5]=1,[10]=1,[13]=1,[15]=1 },
		MAGE    = { [7]=1,[10]=1,[15]=1,[19]=1 },
		WARLOCK = { [7]=1,[10]=1,[15]=1,[19]=1 },
		DRUID   = { [4]=1,[5]=1,[6]=1,[10]=1,[13]=1,[15]=1 },
	},
	SKILLLINE_TO_PROF = {
		[171] = "alchemy",
		[164] = "blacksmithing",
		[333] = "enchanting",
		[202] = "engineering",
		[165] = "leatherworking",
		[197] = "tailoring",
		[186] = "mining",
		[185] = "cooking",
		[129] = "firstaid",
		[40]  = "poisons",
	},
	PROF_KEY_TO_SKILLLINE = {
		alchemy = 171,
		blacksmithing = 164,
		enchanting = 333,
		engineering = 202,
		leatherworking = 165,
		tailoring = 197,
		mining = 186,
		cooking = 185,
		firstaid = 129,
		["first aid"] = 129,
		poisons = 40,
	},
}

ArmoryEngine.SLOT_NAMES = CONST.SLOT_NAMES
ArmoryEngine.EQUIPLOC_LABELS = CONST.EQUIPLOC_LABELS
ArmoryEngine.EQUIPLOC_SLOTS = CONST.EQUIPLOC_SLOTS

function ArmoryEngine.GetDefaultSchool(classFile)
	local cf = nil
	if readable(classFile) and type(classFile) == "string" and classFile ~= "" then
		cf = string_upper(classFile)
	elseif type(_G.UnitClass) == "function" then
		local ok, _, unitCF = pcall(_G.UnitClass, "player")
		if ok and readable(unitCF) and type(unitCF) == "string" and unitCF ~= "" then
			cf = string_upper(unitCF)
		end
	end
	return (cf and CONST.DEFAULT_SCHOOL_BY_CLASS[cf]) or "all_sp"
end

---------------------------------------------------------------------------------------------------
-- School Power Math
---------------------------------------------------------------------------------------------------

local function buildOtherSchoolsText(stats, excludeKey)
	local parts = {}
	for i = 1, #CONST.SPELL_SCHOOL_ORDER do
		local entry = CONST.SPELL_SCHOOL_ORDER[i]
		if entry.key ~= excludeKey then
			local v = statNum(stats, entry.key)
			if v > 0 then
				parts[#parts + 1] = "+" .. tostring(roundInt(v)) .. " " .. entry.label
			end
		end
	end
	return table_concat(parts, ", ")
end

function ArmoryEngine.ComputeSchoolPower(stats, schoolKey)
	stats = (readable(stats) and type(stats) == "table") and stats or EMPTY_TABLE
	local sk = (readable(schoolKey) and type(schoolKey) == "string" and schoolKey ~= "") and schoolKey or "all_sp"

	local basePower = 0
	local schoolPower = 0
	local totalPower = 0
	local otherSchoolsText = ""
	local baseUnit = "SP"
	local schoolUnit = "School"

	if CONST.SPELL_SCHOOL_SET[sk] then
		local meta = ArmoryEngine.SCHOOL_BY_KEY[sk]
		basePower = statNum(stats, "sp")
		schoolPower = statNum(stats, sk)
		totalPower = basePower + schoolPower
		otherSchoolsText = buildOtherSchoolsText(stats, sk)
		baseUnit = "SP"
		schoolUnit = (meta and meta.label) or sk
	elseif sk == "healing" then
		basePower = statNum(stats, "sp")
		schoolPower = statNum(stats, "heal")
		totalPower = basePower + schoolPower
		otherSchoolsText = buildOtherSchoolsText(stats, nil)
		baseUnit = "SP"
		schoolUnit = "Heal"
	elseif sk == "all_sp" then
		basePower = statNum(stats, "sp")
		schoolPower = math_max(
			statNum(stats, "shadow"),
			statNum(stats, "fire"),
			statNum(stats, "frost"),
			statNum(stats, "arcane"),
			statNum(stats, "nature"),
			statNum(stats, "holy")
		)
		totalPower = basePower
		otherSchoolsText = buildOtherSchoolsText(stats, nil)
		baseUnit = "SP"
		schoolUnit = "Max School"
	elseif sk == "melee" then
		basePower = statNum(stats, "ap") + (2 * statNum(stats, "str")) + statNum(stats, "agi")
		schoolPower = math_floor(statNum(stats, "dps") * 14)
		totalPower = basePower + schoolPower
		baseUnit = "base"
		schoolUnit = "DPS"
	elseif sk == "ranged" then
		basePower = statNum(stats, "rap") + statNum(stats, "ap") + (2 * statNum(stats, "agi"))
		schoolPower = math_floor(statNum(stats, "dps") * 14)
		totalPower = basePower + schoolPower
		baseUnit = "base"
		schoolUnit = "DPS"
	elseif sk == "tank" then
		basePower = statNum(stats, "sta") * 10
		schoolPower = (statNum(stats, "def") * 3)
			+ (statNum(stats, "dodge") * 2)
			+ (statNum(stats, "parry") * 2)
			+ statNum(stats, "block")
		totalPower = basePower + schoolPower
		baseUnit = "Sta"
		schoolUnit = "Def/Avd"
	else
		basePower = statNum(stats, "sp")
		schoolPower = math_max(
			statNum(stats, "shadow"),
			statNum(stats, "fire"),
			statNum(stats, "frost"),
			statNum(stats, "arcane"),
			statNum(stats, "nature"),
			statNum(stats, "holy")
		)
		totalPower = basePower
		otherSchoolsText = buildOtherSchoolsText(stats, nil)
		baseUnit = "SP"
		schoolUnit = "Max School"
	end

	return {
		basePower = basePower,
		schoolPower = schoolPower,
		totalPower = totalPower,
		otherSchoolsText = otherSchoolsText,
		baseUnit = baseUnit,
		schoolUnit = schoolUnit,
	}
end

---------------------------------------------------------------------------------------------------
-- Link Parsing, Enchant Stripping & Stat Extraction
---------------------------------------------------------------------------------------------------

local function extractItemString(link)
	if not readable(link) or type(link) ~= "string" then return nil end
	local payload = string_match(link, "|H(item:[^|]+)|h")
	if payload then return payload end
	if string_find(link, "^item:%d+") then return link end
	return nil
end

function ArmoryEngine.ExtractItemIDFromLink(link)
	local payload = extractItemString(link)
	if not payload then return nil end
	local idStr = string_match(payload, "^item:(%d+)")
	local n = idStr and tonumber(idStr) or nil
	if n and n > 0 and n == math_floor(n) then
		return n
	end
	return nil
end

function ArmoryEngine.ExtractEnchantID(link)
	local payload = extractItemString(link)
	if not payload then return 0 end
	local enchStr = string_match(payload, "^item:%d+:(%-?%d+)")
	local n = enchStr and tonumber(enchStr) or 0
	if n and n > 0 and n == math_floor(n) then
		return n
	end
	return 0
end

function ArmoryEngine.StripEnchantFromLink(link)
	if not readable(link) or type(link) ~= "string" then return nil end
	local payload = extractItemString(link)
	if not payload then return link end
	local parts = {}
	local idx = 1
	local startPos = 1
	while true do
		local colonPos = string_find(payload, ":", startPos, true)
		if not colonPos then
			parts[idx] = payload:sub(startPos)
			break
		end
		parts[idx] = payload:sub(startPos, colonPos - 1)
		idx = idx + 1
		startPos = colonPos + 1
	end
	if #parts >= 3 then
		parts[3] = ""
	end
	local stripped = table_concat(parts, ":")
	if string_find(link, "|Hitem:", 1, true) then
		return (string_gsub(link, "|Hitem:[^|]+|h", "|H" .. stripped .. "|h", 1))
	end
	return stripped
end

local function cloneStats(src)
	local out = {}
	if type(src) == "table" then
		for k, v in pairs(src) do
			local n = finiteNumber(v, true)
			if n and n ~= 0 then
				out[k] = n
			end
		end
	end
	return out
end

local function addStatsInPlace(dst, add)
	if type(add) ~= "table" then return dst end
	for k, v in pairs(add) do
		local n = finiteNumber(v, true)
		if n and n ~= 0 then
			dst[k] = (dst[k] or 0) + n
		end
	end
	return dst
end

local function makeVariantKey(itemID, itemLevel, suffixID)
	local dbMod = ns.ArmoryDB
	if dbMod and type(dbMod.MakeKey) == "function" then
		local ok, k = pcall(dbMod.MakeKey, itemID, itemLevel or 0, suffixID or 0)
		if ok and readable(k) and type(k) == "string" and k ~= "" then
			return k
		end
	end
	local ilvl = tonumber(itemLevel) or 0
	local sfx = tonumber(suffixID) or 0
	if ilvl == 0 and sfx == 0 then
		return tostring(itemID)
	end
	return tostring(itemID) .. ":" .. tostring(ilvl) .. ":" .. tostring(sfx)
end

-- Lazily initialized hidden scan tooltip for unknown/custom item fallback only.
local scanTooltip = nil
local fallbackStatCache = {}
local fallbackCacheCount = 0
local MAX_FALLBACK_CACHE = 2048

local function getScanTooltip()
	if scanTooltip ~= nil then
		return scanTooltip or nil
	end
	if type(_G.CreateFrame) ~= "function" then
		return nil
	end
	local ok, tip = pcall(_G.CreateFrame, "GameTooltip", "MerchantMasterArmoryScanTooltip", _G.UIParent, "GameTooltipTemplate")
	if not ok or not readable(tip) or type(tip) ~= "table" then
		scanTooltip = false
		return nil
	end
	if type(tip.SetOwner) == "function" then
		pcall(tip.SetOwner, tip, _G.WorldFrame or _G.UIParent, "ANCHOR_NONE")
	end
	scanTooltip = tip
	return scanTooltip
end

local function parseGetItemStatsAPI(cleanLink)
	local fn = (_G.C_Item and _G.C_Item.GetItemStats) or _G.GetItemStats
	if type(fn) ~= "function" then
		return nil
	end
	local ok, raw = pcall(fn, cleanLink)
	if not ok or not readable(raw) or type(raw) ~= "table" then
		return nil
	end
	local out = {}
	local hasAny = false
	local function setMax(k, v)
		local n = finiteNumber(v, true)
		if n and n > 0 then
			out[k] = math_max(out[k] or 0, n)
			hasAny = true
		end
	end

	setMax("int", raw.ITEM_MOD_INTELLECT_SHORT)
	setMax("sta", raw.ITEM_MOD_STAMINA_SHORT)
	setMax("spi", raw.ITEM_MOD_SPIRIT_SHORT)
	setMax("str", raw.ITEM_MOD_STRENGTH_SHORT)
	setMax("agi", raw.ITEM_MOD_AGILITY_SHORT)
	setMax("ap", raw.ITEM_MOD_ATTACK_POWER_SHORT)
	setMax("rap", raw.ITEM_MOD_RANGED_ATTACK_POWER_SHORT)
	setMax("dps", raw.ITEM_MOD_DAMAGE_PER_SECOND_SHORT)
	setMax("armor", raw.ITEM_MOD_ARMOR_SHORT or raw.RESISTANCE0_NAME)
	setMax("def", raw.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT)
	setMax("dodge", raw.ITEM_MOD_DODGE_RATING_SHORT)
	setMax("parry", raw.ITEM_MOD_PARRY_RATING_SHORT)
	setMax("block", raw.ITEM_MOD_BLOCK_RATING_SHORT)
	setMax("exp", raw.ITEM_MOD_EXPERTISE_RATING_SHORT or raw.ITEM_MOD_EXPERTISE_RATING)
	setMax("mp5", raw.ITEM_MOD_POWER_REGEN0_SHORT or raw.ITEM_MOD_MANA_REGENERATION_SHORT)
	setMax("spPen", raw.ITEM_MOD_SPELL_PENETRATION_SHORT)

	-- Spell power & healing: avoid double counting SPELL_POWER + SPELL_DAMAGE_DONE
	local spPower = finiteNumber(raw.ITEM_MOD_SPELL_POWER_SHORT) or 0
	local spDmg = finiteNumber(raw.ITEM_MOD_SPELL_DAMAGE_DONE_SHORT) or 0
	local spHeal = finiteNumber(raw.ITEM_MOD_SPELL_HEALING_DONE_SHORT) or 0
	local effSP = math_max(spPower, spDmg)
	if effSP > 0 then
		setMax("sp", effSP)
	end
	if spHeal > effSP then
		setMax("heal", spHeal - effSP)
	end

	-- Combat ratings: prefer combined rating over specific to prevent double counting
	local hitComb = finiteNumber(raw.ITEM_MOD_HIT_RATING_SHORT) or 0
	local hitSpec = math_max(
		finiteNumber(raw.ITEM_MOD_HIT_SPELL_RATING_SHORT) or 0,
		finiteNumber(raw.ITEM_MOD_HIT_MELEE_RATING_SHORT) or 0,
		finiteNumber(raw.ITEM_MOD_HIT_RANGED_RATING_SHORT) or 0
	)
	if math_max(hitComb, hitSpec) > 0 then setMax("hit", math_max(hitComb, hitSpec)) end

	local critComb = finiteNumber(raw.ITEM_MOD_CRIT_RATING_SHORT) or 0
	local critSpec = math_max(
		finiteNumber(raw.ITEM_MOD_CRIT_SPELL_RATING_SHORT) or 0,
		finiteNumber(raw.ITEM_MOD_CRIT_MELEE_RATING_SHORT) or 0,
		finiteNumber(raw.ITEM_MOD_CRIT_RANGED_RATING_SHORT) or 0
	)
	if math_max(critComb, critSpec) > 0 then setMax("crit", math_max(critComb, critSpec)) end

	local hasteComb = finiteNumber(raw.ITEM_MOD_HASTE_RATING_SHORT) or 0
	local hasteSpec = math_max(
		finiteNumber(raw.ITEM_MOD_HASTE_SPELL_RATING_SHORT) or 0,
		finiteNumber(raw.ITEM_MOD_HASTE_MELEE_RATING_SHORT) or 0,
		finiteNumber(raw.ITEM_MOD_HASTE_RANGED_RATING_SHORT) or 0
	)
	if math_max(hasteComb, hasteSpec) > 0 then setMax("haste", math_max(hasteComb, hasteSpec)) end

	return hasAny and out or nil
end

local function isExcludedTooltipLine(lo)
	if string_find(lo, "^%(%d+%)%s*set:") then return true end
	if string_find(lo, "^set:") then return true end
	if string_find(lo, "^use:") then return true end
	if string_find(lo, "^chance on hit:") then return true end
	if string_find(lo, "chance on hit", 1, true) then return true end
	if string_find(lo, "chance on spell", 1, true) then return true end
	if string_find(lo, "when struck", 1, true) then return true end
	if string_find(lo, "for %d+ sec") then return true end
	return false
end

local function parseTooltipLine(text, out, flags)
	local lo = string_lower(text)
	if isExcludedTooltipLine(lo) then return end

	local divs = ArmoryEngine.COMBAT_RATING_DIVISORS
	local n

	-- Primary stats ("+10 Intellect", "+12 Stamina", etc.)
	n = tonumber(string_match(lo, "^%+(%d+)%s+intellect$"))
	if n then out.int = (out.int or 0) + n; return end
	n = tonumber(string_match(lo, "^%+(%d+)%s+stamina$"))
	if n then out.sta = (out.sta or 0) + n; return end
	n = tonumber(string_match(lo, "^%+(%d+)%s+spirit$"))
	if n then out.spi = (out.spi or 0) + n; return end
	n = tonumber(string_match(lo, "^%+(%d+)%s+strength$"))
	if n then out.str = (out.str or 0) + n; return end
	n = tonumber(string_match(lo, "^%+(%d+)%s+agility$"))
	if n then out.agi = (out.agi or 0) + n; return end

	-- Armor & Weapon DPS
	n = tonumber(string_match(lo, "^(%d+)%s+armor$"))
	if n then out.armor = math_max(out.armor or 0, n); return end
	n = tonumber(string_match(lo, "%((%d+%.?%d*)%s+damage per second%)"))
	if n then out.dps = math_max(out.dps or 0, n); return end

	-- Combined healing + spell damage line ("Increases healing done by up to X and damage done by up to Y ...")
	local healBoth, dmgBoth = string_match(lo, "increases healing done by up to (%d+) and damage done by up to (%d+)")
	if healBoth and dmgBoth then
		local hVal = tonumber(healBoth) or 0
		local dVal = tonumber(dmgBoth) or 0
		if dVal > 0 then
			out.sp = (out.sp or 0) + dVal
			flags.sawGenericSP = true
		end
		if hVal > dVal then
			out.heal = (out.heal or 0) + (hVal - dVal)
		end
		return
	end

	-- Generic Spell Power ("Increases damage and healing done by magical spells and effects by up to X")
	-- Also handles standalone Forever ITEM_MOD_SPELL_DAMAGE_DONE ("Increases damage done by magical spells and effects by up to X")
	n = tonumber(string_match(lo, "damage and healing done by magical spells and effects by up to (%d+)"))
	if not n then
		n = tonumber(string_match(lo, "increases damage done by magical spells and effects by up to (%d+)"))
			or tonumber(string_match(lo, "increases damage done by spells and effects by up to (%d+)"))
			or tonumber(string_match(lo, "increases spell power by (%d+)"))
			or tonumber(string_match(lo, "^%+(%d+)%s+spell power$"))
	end
	if n then
		if not flags.sawGenericSP then
			out.sp = (out.sp or 0) + n
			flags.sawGenericSP = true
		end
		return
	end

	-- Pure Healing ("Increases healing done by [magical ]spells and effects by up to X")
	n = tonumber(string_match(lo, "increases healing done by magical spells and effects by up to (%d+)"))
		or tonumber(string_match(lo, "increases healing done by spells and effects by up to (%d+)"))
		or tonumber(string_match(lo, "^%+(%d+)%s+healing spells$"))
	if n then
		out.heal = (out.heal or 0) + n
		return
	end

	-- School-specific Spell Damage
	local schoolName, schoolVal = string_match(lo, "damage done by (%a+) spells and effects by up to (%d+)")
	if not schoolName then
		schoolVal, schoolName = string_match(lo, "^%+(%d+)%s+(%a+)%s+spell damage$")
	end
	if not schoolName then
		schoolVal, schoolName = string_match(lo, "^%+(%d+)%s+(%a+)%s+damage$")
	end
	if schoolName and schoolVal and CONST.SPELL_SCHOOL_SET[schoolName] then
		out[schoolName] = (out[schoolName] or 0) + (tonumber(schoolVal) or 0)
		return
	end

	-- Attack Power & Ranged Attack Power
	n = tonumber(string_match(lo, "increases ranged attack power by (%d+)"))
		or tonumber(string_match(lo, "^%+(%d+)%s+ranged attack power$"))
	if n then out.rap = (out.rap or 0) + n; return end
	n = tonumber(string_match(lo, "increases attack power by (%d+)"))
		or tonumber(string_match(lo, "^%+(%d+)%s+attack power$"))
	if n then out.ap = (out.ap or 0) + n; return end

	-- Combined "all spells and attacks" vs specific Hit / Crit / Haste
	local isCombined = string_find(lo, "all spells and attacks", 1, true) ~= nil
	-- Hit
	n = tonumber(string_match(lo, "hit rating by (%d+)"))
		or tonumber(string_match(lo, "^%+(%d+)%s+hit rating$"))
	if n then
		if isCombined then
			out.hit = math_max(out.hit or 0, n)
			flags.sawCombinedHit = true
		elseif not flags.sawCombinedHit then
			out.hit = math_max(out.hit or 0, n)
		end
		return
	end
	n = tonumber(string_match(lo, "chance to hit.*by (%d+)%%"))
	if n then
		local rVal = n * divs.hit
		if isCombined then
			out.hit = math_max(out.hit or 0, rVal)
			flags.sawCombinedHit = true
		elseif not flags.sawCombinedHit then
			out.hit = math_max(out.hit or 0, rVal)
		end
		return
	end

	-- Crit
	n = tonumber(string_match(lo, "critical strike rating by (%d+)"))
		or tonumber(string_match(lo, "^%+(%d+)%s+critical strike rating$"))
	if n then
		if isCombined then
			out.crit = math_max(out.crit or 0, n)
			flags.sawCombinedCrit = true
		elseif not flags.sawCombinedCrit then
			out.crit = math_max(out.crit or 0, n)
		end
		return
	end
	n = tonumber(string_match(lo, "critical strike.*by (%d+)%%"))
	if n then
		local rVal = n * divs.crit
		if isCombined then
			out.crit = math_max(out.crit or 0, rVal)
			flags.sawCombinedCrit = true
		elseif not flags.sawCombinedCrit then
			out.crit = math_max(out.crit or 0, rVal)
		end
		return
	end

	-- Haste
	n = tonumber(string_match(lo, "haste rating by (%d+)"))
		or tonumber(string_match(lo, "^%+(%d+)%s+haste rating$"))
	if n then
		if isCombined then
			out.haste = math_max(out.haste or 0, n)
			flags.sawCombinedHaste = true
		elseif not flags.sawCombinedHaste then
			out.haste = math_max(out.haste or 0, n)
		end
		return
	end
	n = tonumber(string_match(lo, "haste.*by (%d+)%%"))
	if n then
		local rVal = n * divs.haste
		if isCombined then
			out.haste = math_max(out.haste or 0, rVal)
			flags.sawCombinedHaste = true
		elseif not flags.sawCombinedHaste then
			out.haste = math_max(out.haste or 0, rVal)
		end
		return
	end

	-- Defense / Dodge / Parry / Block
	n = tonumber(string_match(lo, "defense rating by (%d+)"))
		or tonumber(string_match(lo, "increased defense %+(%d+)"))
	if n then out.def = (out.def or 0) + n; return end
	n = tonumber(string_match(lo, "dodge rating by (%d+)"))
	if n then out.dodge = (out.dodge or 0) + n; return end
	n = tonumber(string_match(lo, "chance to dodge.*by (%d+)%%"))
	if n then out.dodge = (out.dodge or 0) + (n * divs.dodge); return end
	n = tonumber(string_match(lo, "parry rating by (%d+)"))
	if n then out.parry = (out.parry or 0) + n; return end
	n = tonumber(string_match(lo, "chance to parry.*by (%d+)%%"))
	if n then out.parry = (out.parry or 0) + (n * divs.parry); return end
	n = tonumber(string_match(lo, "block rating by (%d+)"))
	if n then out.block = (out.block or 0) + n; return end
	n = tonumber(string_match(lo, "chance to block.*by (%d+)%%"))
	if n then out.block = (out.block or 0) + (n * divs.block); return end

	-- MP5, Expertise & Spell Penetration
	n = tonumber(string_match(lo, "expertise rating by (%d+)"))
		or tonumber(string_match(lo, "^%+(%d+)%s+expertise rating$"))
	if n then out.exp = (out.exp or 0) + n; return end
	n = tonumber(string_match(lo, "restores (%d+) mana per 5 sec"))
	if n then out.mp5 = (out.mp5 or 0) + n; return end
	n = tonumber(string_match(lo, "magical resistances of your spell targets by (%d+)"))
		or tonumber(string_match(lo, "spell penetration by (%d+)"))
	if n then out.spPen = (out.spPen or 0) + n; return end
end

local function parseScanTooltip(cleanLink)
	local tip = getScanTooltip()
	if not tip then
		return nil, false
	end
	if type(tip.SetOwner) == "function" then
		pcall(tip.SetOwner, tip, _G.WorldFrame or _G.UIParent, "ANCHOR_NONE")
	end
	if type(tip.ClearLines) == "function" then
		pcall(tip.ClearLines, tip)
	end
	if type(tip.SetHyperlink) ~= "function" then
		return nil, false
	end
	local okSet = pcall(tip.SetHyperlink, tip, cleanLink)
	if not okSet then
		return nil, false
	end
	local okNum, numLines = pcall(tip.NumLines, tip)
	if not okNum or not finiteNumber(numLines) or numLines <= 0 then
		return nil, true
	end

	local out = {}
	local flags = {}
	local hasTitle = false
	for i = 1, numLines do
		local leftObj = _G["MerchantMasterArmoryScanTooltipTextLeft" .. tostring(i)]
		if leftObj and type(leftObj.GetText) == "function" then
			local okT, text = pcall(leftObj.GetText, leftObj)
			if okT and readable(text) and type(text) == "string" and text ~= "" then
				local lo = string_lower(text)
				if i == 1 then
					if string_find(lo, "retrieving item information", 1, true) then
						return nil, true
					end
					hasTitle = true
				else
					parseTooltipLine(text, out, flags)
				end
			end
		end
		local rightObj = _G["MerchantMasterArmoryScanTooltipTextRight" .. tostring(i)]
		if rightObj and type(rightObj.GetText) == "function" then
			local okR, rText = pcall(rightObj.GetText, rightObj)
			if okR and readable(rText) and type(rText) == "string" and rText ~= "" then
				parseTooltipLine(rText, out, flags)
			end
		end
	end

	if not hasTitle then
		return nil, true
	end
	return out, false
end

function ArmoryEngine.ParseItemStats(link, itemID, suffixID, overrideIlvl)
	if not readable(link) then link = nil end
	local id = finiteNumber(itemID) and math_floor(itemID) or nil
	local sfx = finiteNumber(suffixID, true) and math_floor(suffixID) or nil
	local ilvl = finiteNumber(overrideIlvl) and math_floor(overrideIlvl) or nil

	local dataMod = ns.ArmoryData
	if dataMod and type(dataMod.EnsureLoaded) == "function" then
		pcall(dataMod.EnsureLoaded)
	end

	if type(link) == "string" then
		if not id then
			id = ArmoryEngine.ExtractItemIDFromLink(link)
		end
		if dataMod and type(dataMod.ResolveSuffixFromLink) == "function" and (not sfx or sfx == 0 or not ilvl) then
			local okRes, resID, resIlvl, resSfx = pcall(dataMod.ResolveSuffixFromLink, link)
			if okRes then
				if not id and finiteNumber(resID) then id = math_floor(resID) end
				if (not ilvl or ilvl == 0) and finiteNumber(resIlvl) and resIlvl > 0 then ilvl = math_floor(resIlvl) end
				if (not sfx or sfx == 0) and finiteNumber(resSfx, true) and resSfx ~= 0 then sfx = math_floor(resSfx) end
			end
		end
	end

	-- Fast path: pre-baked WoW Forever DB2 stats (zero tooltips during catalog builds)
	local rec = (dataMod and type(dataMod.GetItem) == "function" and id) and dataMod.GetItem(id) or nil
	local baseFallbackStats = nil
	if readable(rec) and type(rec) == "table" then
		local stats = cloneStats(rec.stats)
		local suffixApplied = true
		if sfx and sfx ~= 0 then
			if type(dataMod.GetSuffixStats) == "function" then
				local okSfx, sfxStats = pcall(dataMod.GetSuffixStats, id, sfx, ilvl or rec.ilvl)
				if okSfx and readable(sfxStats) and type(sfxStats) == "table" then
					addStatsInPlace(stats, sfxStats)
				else
					suffixApplied = false
				end
			else
				suffixApplied = false
			end
		end
		if suffixApplied or type(link) ~= "string" then
			return {
				stats = stats,
				spellPen = stats.spPen or 0,
				armor = stats.armor or 0,
				dps = stats.dps or 0,
			}
		end
		baseFallbackStats = stats
	end

	-- Fallback path for unknown/custom items or unresolved live hover links
	local cleanLink = nil
	if type(link) == "string" and link ~= "" then
		cleanLink = ArmoryEngine.StripEnchantFromLink(link)
	elseif id and id > 0 then
		cleanLink = "item:" .. tostring(id)
	end
	if not cleanLink then
		local fb = baseFallbackStats or {}
		return { stats = fb, spellPen = fb.spPen or 0, armor = fb.armor or 0, dps = fb.dps or 0 }
	end

	local cached = fallbackStatCache[cleanLink]
	if cached then
		local cStats = cloneStats(cached.stats)
		if baseFallbackStats then
			for k, v in pairs(baseFallbackStats) do
				cStats[k] = math_max(cStats[k] or 0, v)
			end
		end
		return {
			stats = cStats,
			spellPen = cStats.spPen or 0,
			armor = cStats.armor or 0,
			dps = cStats.dps or 0,
		}
	end

	local apiStats = parseGetItemStatsAPI(cleanLink)
	local tipStats, isRetrieving = parseScanTooltip(cleanLink)

	local merged = {}
	local hasAny = false
	if type(apiStats) == "table" then
		for k, v in pairs(apiStats) do
			merged[k] = math_max(merged[k] or 0, v)
			if v > 0 then hasAny = true end
		end
	end
	if type(tipStats) == "table" then
		for k, v in pairs(tipStats) do
			merged[k] = math_max(merged[k] or 0, v)
			if v > 0 then hasAny = true end
		end
	end

	-- Never cache nil, empty, or retrieving tooltip data
	if hasAny and not isRetrieving then
		if fallbackCacheCount >= MAX_FALLBACK_CACHE then
			fallbackStatCache = {}
			fallbackCacheCount = 0
		end
		fallbackStatCache[cleanLink] = { stats = cloneStats(merged) }
		fallbackCacheCount = fallbackCacheCount + 1
	end

	-- Preserve static DB2 base stats when an unresolved negative-suffix tooltip is empty/uncached
	if baseFallbackStats then
		for k, v in pairs(baseFallbackStats) do
			merged[k] = math_max(merged[k] or 0, v)
		end
	end

	return {
		stats = merged,
		spellPen = merged.spPen or 0,
		armor = merged.armor or 0,
		dps = merged.dps or 0,
	}
end

---------------------------------------------------------------------------------------------------
-- Substats Formatter
---------------------------------------------------------------------------------------------------

local function fmtPct(v)
	local r = round1(v)
	if r == math_floor(r) then
		return tostring(math_floor(r)) .. "%"
	end
	return string_format("%.1f%%", r)
end

local function formatSubstats(stats)
	if type(stats) ~= "table" then return "" end
	local divs = ArmoryEngine.COMBAT_RATING_DIVISORS
	local parts = {}

	local hit = statNum(stats, "hit")
	if hit > 0 then parts[#parts + 1] = fmtPct(hit / divs.hit) .. " Hit" end
	local crit = statNum(stats, "crit")
	if crit > 0 then parts[#parts + 1] = fmtPct(crit / divs.crit) .. " Crit" end
	local haste = statNum(stats, "haste")
	if haste > 0 then parts[#parts + 1] = fmtPct(haste / divs.haste) .. " Haste" end
	local expVal = statNum(stats, "exp") + statNum(stats, "expertise")
	if expVal > 0 then parts[#parts + 1] = fmtPct(expVal / divs.expertise) .. " Exp" end

	local intVal = statNum(stats, "int")
	if intVal > 0 then parts[#parts + 1] = "+" .. tostring(roundInt(intVal)) .. " Int" end
	local staVal = statNum(stats, "sta")
	if staVal > 0 then parts[#parts + 1] = "+" .. tostring(roundInt(staVal)) .. " Sta" end
	local spiVal = statNum(stats, "spi")
	if spiVal > 0 then parts[#parts + 1] = "+" .. tostring(roundInt(spiVal)) .. " Spi" end
	local strVal = statNum(stats, "str")
	if strVal > 0 then parts[#parts + 1] = "+" .. tostring(roundInt(strVal)) .. " Str" end
	local agiVal = statNum(stats, "agi")
	if agiVal > 0 then parts[#parts + 1] = "+" .. tostring(roundInt(agiVal)) .. " Agi" end
	local mp5Val = statNum(stats, "mp5")
	if mp5Val > 0 then parts[#parts + 1] = "+" .. tostring(roundInt(mp5Val)) .. " MP5" end
	local penVal = statNum(stats, "spPen")
	if penVal > 0 then parts[#parts + 1] = "+" .. tostring(roundInt(penVal)) .. " Pen" end
	local defVal = statNum(stats, "def")
	if defVal > 0 then parts[#parts + 1] = "+" .. tostring(roundInt(defVal)) .. " Def" end
	local dodgeVal = statNum(stats, "dodge")
	if dodgeVal > 0 then parts[#parts + 1] = "+" .. tostring(roundInt(dodgeVal)) .. " Dodge" end
	local parryVal = statNum(stats, "parry")
	if parryVal > 0 then parts[#parts + 1] = "+" .. tostring(roundInt(parryVal)) .. " Parry" end
	local blockVal = statNum(stats, "block")
	if blockVal > 0 then parts[#parts + 1] = "+" .. tostring(roundInt(blockVal)) .. " Block" end

	return table_concat(parts, ", ")
end

---------------------------------------------------------------------------------------------------
-- Equipped Gear Inspection & Slot Delta Math
---------------------------------------------------------------------------------------------------

local function resolveItemBasicInfo(itemID, link)
	local dataMod = ns.ArmoryData
	local rec = (dataMod and type(dataMod.GetItem) == "function" and itemID) and dataMod.GetItem(itemID) or nil
	local deMeta = (ns.DE_ITEM_META and itemID) and ns.DE_ITEM_META[itemID] or nil

	local name = rec and rec.name or nil
	local quality = rec and rec.q or (deMeta and deMeta.q) or nil
	local ilvl = rec and rec.ilvl or (deMeta and deMeta.ilvl) or nil
	local reqLv = rec and rec.reqLv or nil
	local equipLoc = rec and rec.equipLoc or (deMeta and deMeta.eq) or nil
	local icon = (rec and validIcon(rec.icon)) and rec.icon or nil
	local classID = rec and rec.cid or (deMeta and deMeta.c) or nil
	local subClassID = rec and rec.sub or (deMeta and deMeta.sc) or nil
	local setID = (rec and finiteNumber(rec.setID) and rec.setID > 0) and math_floor(rec.setID) or 0
	local bop = rec and rec.bop or nil
	local allowClass = rec and rec.allowClass or nil
	local profSkill = (rec and finiteNumber(rec.profSkill) and rec.profSkill > 0) and math_floor(rec.profSkill) or 0
	local profReq = (rec and finiteNumber(rec.profReq) and rec.profReq > 0) and math_floor(rec.profReq) or 0

	if (not name or not equipLoc or not icon or not quality) and (link or itemID) then
		local getInfo = (_G.C_Item and _G.C_Item.GetItemInfo) or _G.GetItemInfo
		if type(getInfo) == "function" then
			local ok, gName, _, gQual, gIlvl, gMinLv, _, _, _, gEquipLoc, gIcon, _, gCls, gSub = pcall(getInfo, link or itemID)
			if ok then
				if not name and readable(gName) and type(gName) == "string" and gName ~= "" then name = gName end
				if not quality and finiteNumber(gQual) then quality = math_floor(gQual) end
				if not ilvl and finiteNumber(gIlvl) then ilvl = math_floor(gIlvl) end
				if not reqLv and finiteNumber(gMinLv) then reqLv = math_floor(gMinLv) end
				if (not equipLoc or equipLoc == "") and readable(gEquipLoc) and type(gEquipLoc) == "string" then equipLoc = gEquipLoc end
				if not icon and validIcon(gIcon) then icon = gIcon end
				if not classID and finiteNumber(gCls) then classID = math_floor(gCls) end
				if not subClassID and finiteNumber(gSub) then subClassID = math_floor(gSub) end
			end
		end
	end

	if (not equipLoc or equipLoc == "" or not icon or not classID) and itemID then
		local getInst = (_G.C_Item and _G.C_Item.GetItemInfoInstant) or _G.GetItemInfoInstant
		if type(getInst) == "function" then
			local ok, _, _, _, iEquipLoc, iIcon, iCls, iSub = pcall(getInst, itemID)
			if ok then
				if (not equipLoc or equipLoc == "") and readable(iEquipLoc) and type(iEquipLoc) == "string" then equipLoc = iEquipLoc end
				if not icon and validIcon(iIcon) then icon = iIcon end
				if not classID and finiteNumber(iCls) then classID = math_floor(iCls) end
				if not subClassID and finiteNumber(iSub) then subClassID = math_floor(iSub) end
			end
		end
	end

	if not name and itemID and type(ns.ItemName) == "function" then
		name = ns.ItemName(itemID)
	end
	if not icon and itemID and type(ns.ItemIcon) == "function" then
		local ic = ns.ItemIcon(itemID)
		if validIcon(ic) then icon = ic end
	end
	if not classID and itemID and type(ns.ResolveItemClassID) == "function" then
		classID = ns.ResolveItemClassID(itemID)
	end

	return {
		name = name or (itemID and ("Item #" .. tostring(itemID)) or ""),
		quality = quality or 1,
		ilvl = ilvl or 0,
		reqLv = reqLv or 0,
		equipLoc = equipLoc or "",
		icon = icon or ns.QUESTION_ICON or 134400,
		classID = classID,
		subClassID = subClassID,
		setID = setID,
		bop = (bop == true) or (itemID and ns.ITEM_BOP and ns.ITEM_BOP[itemID] == true) or false,
		allowClass = allowClass,
		profSkill = profSkill,
		profReq = profReq,
	}
end

local function inspectSingleSlot(slotID, schoolKey, isCosmetic)
	local link = nil
	if type(_G.GetInventoryItemLink) == "function" then
		local ok, l = pcall(_G.GetInventoryItemLink, "player", slotID)
		if ok and readable(l) and type(l) == "string" and l ~= "" then
			link = l
		end
	end

	local itemID = link and ArmoryEngine.ExtractItemIDFromLink(link) or nil
	if not itemID and type(_G.GetInventoryItemID) == "function" then
		local ok, invID = pcall(_G.GetInventoryItemID, "player", slotID)
		if ok and finiteNumber(invID) and invID > 0 then
			itemID = math_floor(invID)
		end
	end

	local tex = nil
	if type(_G.GetInventoryItemTexture) == "function" then
		local ok, t = pcall(_G.GetInventoryItemTexture, "player", slotID)
		if ok and readable(t) and t ~= nil then
			tex = t
		end
	end

	if not itemID and not link then
		return {
			slotID = slotID,
			slotName = CONST.SLOT_NAMES[slotID] or "",
			isCosmetic = isCosmetic == true,
			itemID = nil,
			link = nil,
			name = nil,
			icon = tex,
			quality = 0,
			equipLoc = CONST.SLOT_TO_EQUIPLOC[slotID] or "",
			ilvl = 0,
			reqLv = 0,
			suffixID = 0,
			enchantID = 0,
			enchantName = nil,
			setID = nil,
			stats = {},
			basePower = 0,
			schoolPower = 0,
			totalPower = 0,
			otherSchoolsText = "",
		}
	end

	local info = resolveItemBasicInfo(itemID, link)
	local enchantID = link and ArmoryEngine.ExtractEnchantID(link) or 0

	if isCosmetic then
		return {
			slotID = slotID,
			slotName = CONST.SLOT_NAMES[slotID] or "",
			isCosmetic = true,
			itemID = itemID,
			link = link,
			name = info.name,
			icon = tex or info.icon,
			quality = info.quality,
			equipLoc = (slotID == 4) and "INVTYPE_BODY" or "INVTYPE_TABARD",
			ilvl = info.ilvl,
			reqLv = info.reqLv,
			suffixID = 0,
			enchantID = 0,
			enchantName = nil,
			setID = nil,
			stats = {},
			basePower = 0,
			schoolPower = 0,
			totalPower = 0,
			otherSchoolsText = "",
		}
	end

	local suffixID = 0
	local resolvedIlvl = info.ilvl
	local dataMod = ns.ArmoryData
	if link and dataMod and type(dataMod.ResolveSuffixFromLink) == "function" then
		local okRes, _, rIlvl, rSfx = pcall(dataMod.ResolveSuffixFromLink, link)
		if okRes then
			if finiteNumber(rIlvl) and rIlvl > 0 then resolvedIlvl = math_floor(rIlvl) end
			if finiteNumber(rSfx, true) and rSfx ~= 0 then suffixID = math_floor(rSfx) end
		end
	end

	local parsed = ArmoryEngine.ParseItemStats(link, itemID, suffixID, resolvedIlvl)
	local pwr = ArmoryEngine.ComputeSchoolPower(parsed.stats, schoolKey)

	local enchantName = nil
	if enchantID > 0 and dataMod and type(dataMod.GetEnchantByID) == "function" then
		local okE, eRec = pcall(dataMod.GetEnchantByID, enchantID)
		if okE and readable(eRec) and type(eRec) == "table" then
			enchantName = eRec.name
		end
	end

	return {
		slotID = slotID,
		slotName = CONST.SLOT_NAMES[slotID] or "",
		isCosmetic = false,
		itemID = itemID,
		link = link,
		name = info.name,
		icon = tex or info.icon,
		quality = info.quality,
		equipLoc = (info.equipLoc ~= "" and info.equipLoc) or CONST.SLOT_TO_EQUIPLOC[slotID] or "",
		ilvl = resolvedIlvl,
		reqLv = info.reqLv,
		classID = info.classID,
		subClassID = info.subClassID,
		suffixID = suffixID,
		enchantID = enchantID,
		enchantName = enchantName,
		setID = info.setID,
		stats = parsed.stats,
		basePower = pwr.basePower,
		schoolPower = pwr.schoolPower,
		totalPower = pwr.totalPower,
		otherSchoolsText = pwr.otherSchoolsText,
	}
end

function ArmoryEngine.ReadEquippedGear(schoolKey)
	local sk = (readable(schoolKey) and type(schoolKey) == "string" and schoolKey ~= "")
		and schoolKey or ArmoryEngine.GetDefaultSchool()
	if ns.ArmoryData and type(ns.ArmoryData.EnsureLoaded) == "function" then
		pcall(ns.ArmoryData.EnsureLoaded)
	end

	local slots = {}
	local totalBase = 0
	local totalSchool = 0
	local totalPower = 0
	local wornSetCounts = {}
	local wornItemIDs = {}

	for i = 1, #ArmoryEngine.STAT_SLOT_IDS do
		local slotID = ArmoryEngine.STAT_SLOT_IDS[i]
		local entry = inspectSingleSlot(slotID, sk, false)
		slots[slotID] = entry
		totalBase = totalBase + (entry.basePower or 0)
		totalSchool = totalSchool + (entry.schoolPower or 0)
		totalPower = totalPower + (entry.totalPower or 0)
		if entry.itemID then
			wornItemIDs[entry.itemID] = true
		end
		if entry.setID and entry.setID > 0 then
			wornSetCounts[entry.setID] = (wornSetCounts[entry.setID] or 0) + 1
		end
	end

	for i = 1, #ArmoryEngine.COSMETIC_SLOT_IDS do
		local slotID = ArmoryEngine.COSMETIC_SLOT_IDS[i]
		slots[slotID] = inspectSingleSlot(slotID, sk, true)
	end

	return {
		schoolKey = sk,
		totalBase = totalBase,
		totalSchool = totalSchool,
		totalPower = totalPower,
		slots = slots,
		wornSetCounts = wornSetCounts,
		wornItemIDs = wornItemIDs,
	}
end

function ArmoryEngine.ComputeSlotDelta(equipLoc, candTotal, equippedState, candidateItemID)
	local cand = finiteNumber(candTotal, true) or 0
	if not readable(equipLoc) or type(equipLoc) ~= "string" or equipLoc == "" or CONST.COSMETIC_EQUIPLOCS[equipLoc] then
		return { delta = 0, targetSlotID = nil, replacedName = nil, enchantLoss = false }
	end

	local slots = (readable(equippedState) and type(equippedState) == "table" and type(equippedState.slots) == "table")
		and equippedState.slots or EMPTY_TABLE

	-- Dual slots: Finger (11, 12) and Trinket (13, 14) with Unique-Equipped same-item matching
	if equipLoc == "INVTYPE_FINGER" or equipLoc == "INVTYPE_TRINKET" then
		local slotA = (equipLoc == "INVTYPE_FINGER") and 11 or 13
		local slotB = slotA + 1
		local sA = slots[slotA]
		local sB = slots[slotB]
		local matchA = (candidateItemID ~= nil and sA ~= nil and sA.itemID == candidateItemID)
		local matchB = (candidateItemID ~= nil and sB ~= nil and sB.itemID == candidateItemID)
		local target, targetSlotID
		if matchA and not matchB then
			target, targetSlotID = sA, slotA
		elseif matchB and not matchA then
			target, targetSlotID = sB, slotB
		else
			-- Either neither matches OR both wear the same itemID: compare against the weaker slot
			local pA = (sA and finiteNumber(sA.totalPower, true)) or 0
			local pB = (sB and finiteNumber(sB.totalPower, true)) or 0
			if pA <= pB then
				target, targetSlotID = sA, slotA
			else
				target, targetSlotID = sB, slotB
			end
		end
		local wornPwr = (target and finiteNumber(target.totalPower, true)) or 0
		local delta = cand - wornPwr
		local hasEnch = (target and (target.enchantID or 0) > 0) and true or false
		return {
			delta = delta,
			targetSlotID = targetSlotID,
			replacedName = target and target.name or nil,
			enchantLoss = hasEnch,
		}
	end

	-- Two-Handed Weapon compares against Slot 16 + Slot 17 combined
	if equipLoc == "INVTYPE_2HWEAPON" then
		local s16 = slots[16]
		local s17 = slots[17]
		local wornTotal = ((s16 and finiteNumber(s16.totalPower, true)) or 0)
			+ ((s17 and finiteNumber(s17.totalPower, true)) or 0)
		local delta = cand - wornTotal
		local repName = nil
		if s16 and s16.name and s17 and s17.name then
			repName = s16.name .. " + " .. s17.name
		else
			repName = (s16 and s16.name) or (s17 and s17.name) or nil
		end
		local hasEnch = ((s16 and (s16.enchantID or 0) > 0) or (s17 and (s17.enchantID or 0) > 0)) and true or false
		return {
			delta = delta,
			targetSlotID = 16,
			replacedName = repName,
			enchantLoss = hasEnch,
		}
	end

	-- 1H / Main Hand compares against Slot 16
	if equipLoc == "INVTYPE_WEAPON" or equipLoc == "INVTYPE_WEAPONMAINHAND" then
		local s16 = slots[16]
		local wornPwr = (s16 and finiteNumber(s16.totalPower, true)) or 0
		local delta = cand - wornPwr
		local hasEnch = (s16 and (s16.enchantID or 0) > 0) and true or false
		return {
			delta = delta,
			targetSlotID = 16,
			replacedName = s16 and s16.name or nil,
			enchantLoss = hasEnch,
		}
	end

	-- Off-Hand / Shield / Holdable compares against Slot 17 (or Slot 16 if wearing 2H)
	if equipLoc == "INVTYPE_WEAPONOFFHAND" or equipLoc == "INVTYPE_SHIELD" or equipLoc == "INVTYPE_HOLDABLE" then
		local s16 = slots[16]
		local s17 = slots[17]
		local target, targetSlotID
		if s16 and s16.equipLoc == "INVTYPE_2HWEAPON" then
			target, targetSlotID = s16, 16
		else
			target, targetSlotID = s17, 17
		end
		local wornPwr = (target and finiteNumber(target.totalPower, true)) or 0
		local delta = cand - wornPwr
		local hasEnch = (target and (target.enchantID or 0) > 0) and true or false
		return {
			delta = delta,
			targetSlotID = targetSlotID,
			replacedName = target and target.name or nil,
			enchantLoss = hasEnch,
		}
	end

	-- Standard single slots
	local slotList = CONST.EQUIPLOC_SLOTS[equipLoc]
	local slotID = slotList and slotList[1] or nil
	local target = slotID and slots[slotID] or nil
	local wornPwr = (target and finiteNumber(target.totalPower, true)) or 0
	local delta = cand - wornPwr
	local hasEnch = (target and (target.enchantID or 0) > 0) and true or false
	return {
		delta = delta,
		targetSlotID = slotID,
		replacedName = target and target.name or nil,
		enchantLoss = hasEnch,
	}
end

---------------------------------------------------------------------------------------------------
-- Two-Stage Catalog Builder
---------------------------------------------------------------------------------------------------

local function resolveActiveEconKey(ctx)
	if ctx and readable(ctx.econKey) and type(ctx.econKey) == "string" and ctx.econKey ~= "" then
		return ctx.econKey
	end
	if ctx and readable(ctx.econInfo) and type(ctx.econInfo) == "table" then
		local ek = (readable(ctx.econInfo.effectiveKey) and type(ctx.econInfo.effectiveKey) == "string" and ctx.econInfo.effectiveKey ~= "" and ctx.econInfo.effectiveKey)
			or (readable(ctx.econInfo.key) and type(ctx.econInfo.key) == "string" and ctx.econInfo.key ~= "" and ctx.econInfo.key)
			or nil
		if ek then return ek end
	end
	if type(ns.CurrentEconomyInfo) == "function" then
		local ok, info = pcall(ns.CurrentEconomyInfo)
		if ok and readable(info) then
			if type(info) == "table" then
				local ek = (readable(info.effectiveKey) and type(info.effectiveKey) == "string" and info.effectiveKey ~= "" and info.effectiveKey)
					or (readable(info.key) and type(info.key) == "string" and info.key ~= "" and info.key)
					or nil
				if ek then return ek end
			elseif type(info) == "string" and info ~= "" then
				return info
			end
		end
	end
	if type(ns.DetectActiveEconomy) == "function" then
		local ok, k = pcall(ns.DetectActiveEconomy)
		if ok and readable(k) and type(k) == "string" and k ~= "" then
			return k
		end
	end
	return nil
end

local function resolveCharKey(ctx)
	if ctx and readable(ctx.charKey) and type(ctx.charKey) == "string" and ctx.charKey ~= "" then
		return ctx.charKey
	end
	local name = nil
	if type(ns.GetPlayerFullName) == "function" then
		local ok, fullName = pcall(ns.GetPlayerFullName)
		if ok and readable(fullName) and type(fullName) == "string" and fullName ~= "" then
			name = fullName
		end
	end
	if not name and type(_G.UnitName) == "function" then
		local ok, n = pcall(_G.UnitName, "player")
		if ok and readable(n) and type(n) == "string" and n ~= "" then name = n end
	end
	local realm = nil
	if type(_G.GetRealmName) == "function" then
		local ok, r = pcall(_G.GetRealmName)
		if ok and readable(r) and type(r) == "string" and r ~= "" then realm = r end
	end
	if name and name ~= "" then
		return (realm and realm ~= "") and (name .. "-" .. realm) or name
	end
	return "default"
end

local function computeRecipeCraftCost(recipe)
	if type(recipe) ~= "table" then return nil end
	local reagents = nil
	if type(ns.ResolveRecipeReagents) == "function" then
		local ok, r = pcall(ns.ResolveRecipeReagents, recipe)
		if ok and readable(r) and type(r) == "table" then
			reagents = r
		end
	end
	if not reagents then
		reagents = recipe.reagents
	end
	if type(reagents) ~= "table" or #reagents == 0 then
		return nil
	end
	if type(ns.ComputeCraftCost) == "function" then
		local ok, cost = pcall(ns.ComputeCraftCost, reagents, recipe.numMade or 1, recipe.outputItemID)
		if ok and finiteNumber(cost) and cost > 0 then
			return math_floor(cost + 0.5)
		end
	end
	return nil
end

local function buildCandidateRow(params)
	local stats = params.stats or EMPTY_TABLE
	local pwr = params.pwr
	local deltaInfo = params.deltaInfo
	local divs = ArmoryEngine.COMBAT_RATING_DIVISORS
	local costCopper = finiteNumber(params.costCopper) and math_floor(params.costCopper + 0.5) or nil
	local costPerPower = nil
	if costCopper and costCopper > 0 and pwr.totalPower and pwr.totalPower > 0 then
		costPerPower = math_floor((costCopper / pwr.totalPower) + 0.5)
	end

	local equipLoc = params.equipLoc or ""
	local slotIDs = CONST.EQUIPLOC_SLOTS[equipLoc] or {}
	local setRec = (params.setID and params.setID > 0 and ns.ArmoryData and type(ns.ArmoryData.GetSetForItem) == "function")
		and ns.ArmoryData.GetSetForItem(params.itemID) or nil

	return {
		key = params.key,
		variantKey = params.variantKey or params.key,
		baseKey = tostring(params.itemID),
		itemID = params.itemID,
		itemLevel = params.itemLevel or params.ilvl or 0,
		suffixID = params.suffixID or 0,
		suffixName = params.suffixName,
		name = params.name,
		link = params.link,
		icon = validIcon(params.icon) and params.icon or ns.QUESTION_ICON or 134400,
		quality = params.quality or 1,
		equipLoc = equipLoc,
		slotIDs = slotIDs,
		slotLabel = CONST.EQUIPLOC_LABELS[equipLoc] or "",
		reqLv = params.reqLv or 0,
		ilvl = params.ilvl or 0,
		kind = params.kind,
		costSource = params.costSource or "",
		isLive = params.isLive == true,
		isBoP = params.isBoP == true,
		prof = params.prof,
		profSkill = params.profSkill,
		itemProfSkill = params.itemProfSkill or 0,
		profReq = params.profReq or 0,
		favorCost = params.favorCost or 0,
		estFavorGold = params.estFavorGold,
		craftCost = params.craftCost,
		altCraftCost = params.altCraftCost,
		expectedRollCost = params.expectedRollCost,
		ahPrice = params.ahPrice,
		costCopper = costCopper,
		rollCount = params.rollCount,
		rollChanceText = params.rollChanceText,
		basePower = pwr.basePower,
		schoolPower = pwr.schoolPower,
		totalPower = pwr.totalPower,
		delta = deltaInfo.delta,
		targetSlotID = deltaInfo.targetSlotID,
		replacedName = deltaInfo.replacedName,
		enchantLoss = deltaInfo.enchantLoss == true,
		costPerPower = costPerPower,
		otherSchoolsText = pwr.otherSchoolsText or "",
		hitPct = round1(statNum(stats, "hit") / divs.hit),
		critPct = round1(statNum(stats, "crit") / divs.crit),
		hastePct = round1(statNum(stats, "haste") / divs.haste),
		sta = roundInt(statNum(stats, "sta")),
		int = roundInt(statNum(stats, "int")),
		substatsText = formatSubstats(stats),
		setID = params.setID or 0,
		setName = (setRec and setRec.name) or "",
		variantCount = params.variantCount or 0,
		allowClass = params.allowClass,
		classID = params.classID,
		subClassID = params.subClassID,
		recipe = params.recipe,
		recipeSpellID = (params.recipe and finiteNumber(params.recipe.spellID) and params.recipe.spellID > 0) and params.recipe.spellID or nil,
		altRecipe = params.altRecipe,
		stats = stats,
		isWishlisted = params.isWishlisted == true,
	}
end

local function buildDisplayName(baseName, suffixID, dataMod)
	local name = baseName or ""
	if suffixID and suffixID ~= 0 and dataMod and type(dataMod.GetSuffixName) == "function" then
		local ok, sfxName = pcall(dataMod.GetSuffixName, suffixID)
		if ok and readable(sfxName) and type(sfxName) == "string" and sfxName ~= "" then
			if not string_find(string_lower(name), string_lower(sfxName), 1, true) then
				return name .. " " .. sfxName, sfxName
			end
			return name, sfxName
		end
	end
	return name, nil
end

local function buildLinkForCandidate(itemID, itemLevel, suffixID, dataMod)
	if dataMod and type(dataMod.BuildLink) == "function" then
		local ok, lnk = pcall(dataMod.BuildLink, itemID, itemLevel or 0, suffixID or 0)
		if ok and readable(lnk) and type(lnk) == "string" and lnk ~= "" then
			return lnk
		end
	end
	return "item:" .. tostring(itemID)
end

local function indexAndCollapseAHVariants(allAH, dataMod)
	local collapsed = {}
	local collapsedOrder = {}
	local variantCountByItem = {}
	local ahByVariantKey = {}
	local ahByItemSuffix = {}
	local minAHByBaseItem = {}

	for vKey, entry in pairs(allAH) do
		if readable(entry) and type(entry) == "table" then
			local iid = finiteNumber(entry.itemID) and math_floor(entry.itemID) or nil
			local price = finiteNumber(entry.price)
			if iid and iid > 0 and price and price > 0 then
				local rawIlvl = finiteNumber(entry.itemLevel) and math_floor(entry.itemLevel) or 0
				local sfx = finiteNumber(entry.suffixID, true) and math_floor(entry.suffixID) or 0
				local rec = (dataMod and type(dataMod.GetItem) == "function") and dataMod.GetItem(iid) or nil
				local staticIlvl = (rec and finiteNumber(rec.ilvl)) and math_floor(rec.ilvl) or 0
				local canonIlvl = (rawIlvl > 0 and rawIlvl ~= staticIlvl) and rawIlvl or staticIlvl
				local normKey = tostring(iid) .. ":" .. tostring(canonIlvl) .. ":" .. tostring(sfx)

				ahByVariantKey[vKey] = entry
				local existing = collapsed[normKey]
				if not existing then
					local item = {
						key = vKey,
						entry = entry,
						itemID = iid,
						canonIlvl = canonIlvl,
						suffixID = sfx,
						price = price,
						isLive = entry.isLive == true,
					}
					collapsed[normKey] = item
					collapsedOrder[#collapsedOrder + 1] = item
					variantCountByItem[iid] = (variantCountByItem[iid] or 0) + 1
				elseif price < existing.price or (price == existing.price and entry.isLive == true and not existing.isLive) then
					existing.key = vKey
					existing.entry = entry
					existing.price = price
					existing.isLive = entry.isLive == true
				end

				local isKey = tostring(iid) .. ":" .. tostring(sfx)
				local prevIS = ahByItemSuffix[isKey]
				if not prevIS or price < prevIS.price or (price == prevIS.price and entry.isLive == true and not prevIS.isLive) then
					ahByItemSuffix[isKey] = entry
				end

				if sfx == 0 then
					local prev = minAHByBaseItem[iid]
					if not prev or price < prev.price or (price == prev.price and entry.isLive == true and not prev.isLive) then
						minAHByBaseItem[iid] = entry
					end
				end
			end
		end
	end

	return collapsedOrder, variantCountByItem, ahByVariantKey, ahByItemSuffix, minAHByBaseItem
end

local function buildCatalogImpl(ctx)
	ctx = (readable(ctx) and type(ctx) == "table") and ctx or {}
	local dataMod = ns.ArmoryData
	local dbMod = ns.ArmoryDB
	if dataMod and type(dataMod.EnsureLoaded) == "function" then
		pcall(dataMod.EnsureLoaded)
	end

	local rawSchool = (readable(ctx.schoolKey) and type(ctx.schoolKey) == "string" and ctx.schoolKey ~= "") and ctx.schoolKey
		or ((readable(ctx.school) and type(ctx.school) == "string" and ctx.school ~= "") and ctx.school or nil)
	local schoolKey = rawSchool or ArmoryEngine.GetDefaultSchool()
	local econKey = resolveActiveEconKey(ctx)
	local charKey = resolveCharKey(ctx)

	-- Safely resolve bestPricePerFavor from BuildCrateRows({ bestOnly = true })
	local bestPricePerFavor = nil
	if type(ns.BuildCrateRows) == "function" then
		local okCrate, _, bestCrate = pcall(ns.BuildCrateRows, { bestOnly = true })
		if okCrate and readable(bestCrate) and type(bestCrate) == "table" then
			local p = finiteNumber(bestCrate.pricePerToken) or finiteNumber(bestCrate.costPerFavor)
			if p and p > 0 then
				bestPricePerFavor = p
			end
		end
	end

	local equippedState = (type(ctx.equipped) == "table" and type(ctx.equipped.slots) == "table")
		and ctx.equipped or ArmoryEngine.ReadEquippedGear(schoolKey)

	local wishlist = {}
	if dbMod and type(dbMod.GetWishlist) == "function" then
		local okW, wl = pcall(dbMod.GetWishlist, charKey)
		if okW and readable(wl) and type(wl) == "table" then
			wishlist = wl
		end
	end
	local function isWished(key, baseKey)
		return (wishlist[key] == true) or (baseKey ~= nil and wishlist[baseKey] == true)
	end

	-- Index & collapse normalized AH variants from ArmoryDB.GetAllPrices(econKey)
	local allAH = {}
	if dbMod and type(dbMod.GetAllPrices) == "function" then
		local okP, prices = pcall(dbMod.GetAllPrices, econKey)
		if okP and readable(prices) and type(prices) == "table" then
			allAH = prices
		end
	end

	local ahList, variantCountByItem, ahByVariantKey, ahByItemSuffix, minAHByBaseItem =
		indexAndCollapseAHVariants(allAH, dataMod)

	local rows = {}
	local emittedAHKeys = {}
	local emittedBaseItem = {}
	local rowByBaseItem = {}
	local counts = { ah = 0, crafted = 0, craft_roll = 0, favor = 0, db_item = 0 }

	-- Stage 1A: Collapsed AH variants from ArmoryDB
	for idx = 1, #ahList do
		local item = ahList[idx]
		local iid = item.itemID
		local sfx = item.suffixID
		local vKey = item.key
		local info = resolveItemBasicInfo(iid, nil)
		local equipLoc = info.equipLoc
		if equipLoc ~= "" and CONST.EQUIPLOC_SLOTS[equipLoc] and not CONST.COSMETIC_EQUIPLOCS[equipLoc] then
			local effIlvl = (item.canonIlvl > 0) and item.canonIlvl or info.ilvl
			local lnk = buildLinkForCandidate(iid, effIlvl, sfx, dataMod)
			local parsed = ArmoryEngine.ParseItemStats(lnk, iid, sfx, effIlvl)
			local pwr = ArmoryEngine.ComputeSchoolPower(parsed.stats, schoolKey)
			local deltaInfo = ArmoryEngine.ComputeSlotDelta(equipLoc, pwr.totalPower, equippedState, iid)
			local dispName, sfxName = buildDisplayName(info.name, sfx, dataMod)
			local row = buildCandidateRow({
				key = vKey,
				variantKey = vKey,
				itemID = iid,
				itemLevel = effIlvl,
				suffixID = sfx,
				suffixName = sfxName,
				name = dispName,
				link = lnk,
				icon = info.icon,
				quality = info.quality,
				equipLoc = equipLoc,
				reqLv = info.reqLv,
				ilvl = effIlvl,
				kind = "ah",
				costSource = item.isLive and "AH" or "Saved AH",
				isLive = item.isLive,
				isBoP = info.bop,
				itemProfSkill = info.profSkill,
				profReq = info.profReq,
				ahPrice = item.price,
				costCopper = item.price,
				pwr = pwr,
				deltaInfo = deltaInfo,
				stats = parsed.stats,
				setID = info.setID,
				variantCount = variantCountByItem[iid] or 1,
				allowClass = info.allowClass,
				classID = info.classID,
				subClassID = info.subClassID,
				isWishlisted = isWished(vKey, tostring(iid)),
			})
			rows[#rows + 1] = row
			emittedAHKeys[vKey] = row
			emittedAHKeys[tostring(iid) .. ":" .. tostring(sfx)] = row
			counts.ah = counts.ah + 1
			if sfx == 0 and not rowByBaseItem[iid] then
				rowByBaseItem[iid] = row
				emittedBaseItem[iid] = true
			end
		end
	end

	-- Stage 1B: Crafted gear, Merchant's Favor ("camp") gear & 1/N Random-Suffix projections
	-- CRITICAL: iterate ns.RECIPES with pairs() (NEVER ipairs() due to t.mpOnly index gaps!)
	local seenCraftItem = {}
	if type(ns.RECIPES) == "table" then
		for _, r in pairs(ns.RECIPES) do
			if readable(r) and type(r) == "table" and not r.isEnchant then
				local outID = finiteNumber(r.outputItemID) and math_floor(r.outputItemID) or nil
				if outID and outID > 0 and not seenCraftItem[outID] then
					local rec = (dataMod and type(dataMod.GetItem) == "function") and dataMod.GetItem(outID) or nil
					local deMeta = ns.DE_ITEM_META and ns.DE_ITEM_META[outID] or nil
					local cls = (rec and rec.cid) or (deMeta and deMeta.c)
						or (type(ns.ResolveItemClassID) == "function" and ns.ResolveItemClassID(outID)) or nil
					local equipLoc = (rec and rec.equipLoc) or (deMeta and deMeta.eq) or ""
					local info = nil
					if equipLoc == "" and (cls == 2 or cls == 4) then
						info = resolveItemBasicInfo(outID, nil)
						equipLoc = info.equipLoc
					end
					if (cls == 2 or cls == 4 or (rec and equipLoc ~= "")) and equipLoc ~= ""
						and CONST.EQUIPLOC_SLOTS[equipLoc] and not CONST.COSMETIC_EQUIPLOCS[equipLoc] then
						seenCraftItem[outID] = true
						info = info or resolveItemBasicInfo(outID, nil)
						local isBoP = (ns.ITEM_BOP and ns.ITEM_BOP[outID] == true) or info.bop
						local isCamp = (r.source == "camp" or r.acqType == "camp")
						local favorCost = isCamp and (finiteNumber(r.favorCost) or 0) or 0
						local estFavorGold = (favorCost > 0 and bestPricePerFavor)
							and math_floor(favorCost * bestPricePerFavor + 0.5) or nil
						local craftCost = computeRecipeCraftCost(r)
						local baseAH = minAHByBaseItem[outID]
						local ahPrice = baseAH and baseAH.price or nil

						local pool = (dataMod and type(dataMod.GetCraftSuffixPool) == "function")
							and dataMod.GetCraftSuffixPool(outID) or nil
						local hasPool = readable(pool) and type(pool) == "table"
							and finiteNumber(pool.count) and pool.count > 0
							and type(pool.suffixes) == "table" and #pool.suffixes > 0

						-- Base item stats & power
						local baseLink = buildLinkForCandidate(outID, info.ilvl, 0, dataMod)
						local baseParsed = ArmoryEngine.ParseItemStats(baseLink, outID, 0, info.ilvl)
						local basePwr = ArmoryEngine.ComputeSchoolPower(baseParsed.stats, schoolKey)

						if hasPool then
							-- Emit projected virtual "craft_roll" rows for school-relevant suffixes
							local rollN = math_floor(pool.count)
							local rollChanceText = "1/" .. tostring(rollN)
							local expRollCost = craftCost and (rollN * craftCost) or nil
							for sIdx = 1, #pool.suffixes do
								local sfxEntry = pool.suffixes[sIdx]
								if readable(sfxEntry) and type(sfxEntry) == "table" then
									local sfxID = finiteNumber(sfxEntry.suffixID, true) and math_floor(sfxEntry.suffixID) or 0
									if sfxID ~= 0 then
										local mergedStats = cloneStats(baseParsed.stats)
										if type(sfxEntry.stats) == "table" then
											addStatsInPlace(mergedStats, sfxEntry.stats)
										elseif dataMod and type(dataMod.GetSuffixStats) == "function" then
											local okS, sS = pcall(dataMod.GetSuffixStats, outID, sfxID, info.ilvl)
											if okS and type(sS) == "table" then
												addStatsInPlace(mergedStats, sS)
											end
										end
										local sfxPwr = ArmoryEngine.ComputeSchoolPower(mergedStats, schoolKey)
										local vKey = makeVariantKey(outID, info.ilvl, sfxID)
										local isKey = tostring(outID) .. ":" .. tostring(sfxID)
										local wished = isWished(vKey, tostring(outID))
										local addsSchoolPower = (sfxPwr.totalPower > basePwr.totalPower)
											or (basePwr.totalPower == 0 and sfxPwr.totalPower > 0)
										if addsSchoolPower or wished then
											local rollKey = (emittedAHKeys[vKey] or emittedAHKeys[isKey]) and (vKey .. ":roll") or vKey
											local matchedAH = ahByVariantKey[vKey] or ahByItemSuffix[isKey]
											local rollLink = buildLinkForCandidate(outID, info.ilvl, sfxID, dataMod)
											local dispName, sfxName = buildDisplayName(info.name, sfxID, dataMod)
											local deltaInfo = ArmoryEngine.ComputeSlotDelta(equipLoc, sfxPwr.totalPower, equippedState, outID)
											local row = buildCandidateRow({
												key = rollKey,
												variantKey = vKey,
												itemID = outID,
												itemLevel = info.ilvl,
												suffixID = sfxID,
												suffixName = sfxName,
												name = dispName,
												link = rollLink,
												icon = info.icon,
												quality = info.quality,
												equipLoc = equipLoc,
												reqLv = info.reqLv,
												ilvl = info.ilvl,
												kind = "craft_roll",
												costSource = "Roll " .. rollChanceText,
												isLive = matchedAH and (matchedAH.isLive == true) or false,
												isBoP = isBoP,
												prof = r.prof,
												profSkill = r.skill,
												itemProfSkill = info.profSkill,
												profReq = info.profReq,
												favorCost = favorCost,
												estFavorGold = estFavorGold,
												craftCost = craftCost,
												expectedRollCost = expRollCost,
												ahPrice = matchedAH and matchedAH.price or nil,
												costCopper = expRollCost,
												rollCount = rollN,
												rollChanceText = rollChanceText,
												pwr = sfxPwr,
												deltaInfo = deltaInfo,
												stats = mergedStats,
												setID = info.setID,
												variantCount = variantCountByItem[outID] or 0,
												allowClass = info.allowClass,
												classID = info.classID,
												subClassID = info.subClassID,
												recipe = r,
												isWishlisted = wished,
											})
											rows[#rows + 1] = row
											counts.craft_roll = counts.craft_roll + 1
										end
									end
								end
							end
						end

						-- Emit base "favor" or "crafted" row (or annotate existing base AH row without clobbering kind="ah")
						if not hasPool or basePwr.totalPower > 0 or isCamp then
							local kind = isCamp and "favor" or "crafted"
							local totalCraftOrFavor = nil
							if isCamp then
								if estFavorGold and craftCost then
									totalCraftOrFavor = estFavorGold + craftCost
								else
									totalCraftOrFavor = estFavorGold or craftCost
								end
							else
								totalCraftOrFavor = craftCost
							end

							local existingAH = rowByBaseItem[outID]
							if existingAH and not isCamp then
								-- Keep kind == "ah" primary (Buy AH stays reachable); store craft alternative cleanly
								existingAH.prof = r.prof
								existingAH.profSkill = r.skill
								existingAH.craftCost = craftCost
								existingAH.altCraftCost = craftCost
								existingAH.altRecipe = r
								existingAH.altRecipeSpellID = (finiteNumber(r.spellID) and r.spellID > 0) and r.spellID or nil
							else
								local chosenCost = totalCraftOrFavor
								local costSrc = isCamp and "Favor" or "Craft"
								if ahPrice and not isBoP and (not chosenCost or ahPrice < chosenCost) then
									chosenCost = ahPrice
									costSrc = isCamp and "AH / Favor" or "AH / Craft"
								end
								local vKey = makeVariantKey(outID, 0, 0)
								local rowKey = (existingAH and isCamp) and (vKey .. ":favor") or vKey
								local deltaInfo = ArmoryEngine.ComputeSlotDelta(equipLoc, basePwr.totalPower, equippedState, outID)
								local row = buildCandidateRow({
									key = rowKey,
									variantKey = vKey,
									itemID = outID,
									itemLevel = info.ilvl,
									suffixID = 0,
									name = info.name,
									link = baseLink,
									icon = info.icon,
									quality = info.quality,
									equipLoc = equipLoc,
									reqLv = info.reqLv,
									ilvl = info.ilvl,
									kind = kind,
									costSource = costSrc,
									isLive = baseAH and (baseAH.isLive == true) or false,
									isBoP = isBoP,
									prof = r.prof,
									profSkill = r.skill,
									itemProfSkill = info.profSkill,
									profReq = info.profReq,
									favorCost = favorCost,
									estFavorGold = estFavorGold,
									craftCost = craftCost,
									ahPrice = ahPrice,
									costCopper = chosenCost,
									pwr = basePwr,
									deltaInfo = deltaInfo,
									stats = baseParsed.stats,
									setID = info.setID,
									variantCount = variantCountByItem[outID] or 0,
									allowClass = info.allowClass,
									classID = info.classID,
									subClassID = info.subClassID,
									recipe = r,
									isWishlisted = isWished(rowKey, tostring(outID)),
								})
								rows[#rows + 1] = row
								emittedBaseItem[outID] = true
								if isCamp then
									counts.favor = counts.favor + 1
								else
									counts.crafted = counts.crafted + 1
								end
							end
						end
					end
				end
			end
		end
	end

	-- Stage 1C: Forever DB2 non-AH / set / BiS items from ArmoryData.GetAllItems()
	if dataMod and type(dataMod.GetAllItems) == "function" then
		local okAll, allItems = pcall(dataMod.GetAllItems)
		if okAll and readable(allItems) and type(allItems) == "table" then
			for iid, rec in pairs(allItems) do
				if not emittedBaseItem[iid] and not seenCraftItem[iid] and readable(rec) and type(rec) == "table" then
					local equipLoc = rec.equipLoc or ""
					if equipLoc ~= "" and CONST.EQUIPLOC_SLOTS[equipLoc] and not CONST.COSMETIC_EQUIPLOCS[equipLoc] then
						local stats = rec.stats or EMPTY_TABLE
						local pwr = ArmoryEngine.ComputeSchoolPower(stats, schoolKey)
						local vKey = makeVariantKey(iid, 0, 0)
						local hasSet = (rec.setID and rec.setID > 0) and true or false
						local wished = isWished(vKey, tostring(iid))
						if pwr.totalPower > 0 or hasSet or wished then
							local isBoP = (rec.bop == true) or (ns.ITEM_BOP and ns.ITEM_BOP[iid] == true) or false
							local lnk = buildLinkForCandidate(iid, rec.ilvl or 0, 0, dataMod)
							local deltaInfo = ArmoryEngine.ComputeSlotDelta(equipLoc, pwr.totalPower, equippedState, iid)
							local vendorCost = nil
							if ns.ITEMS and ns.ITEMS[iid] and finiteNumber(ns.ITEMS[iid].vendorPrice) and ns.ITEMS[iid].vendorPrice > 0 then
								vendorCost = ns.ITEMS[iid].vendorPrice
							end
							local dbIcon = validIcon(rec.icon) and rec.icon
								or (type(ns.ItemIcon) == "function" and validIcon(ns.ItemIcon(iid)) and ns.ItemIcon(iid))
								or ns.QUESTION_ICON or 134400
							local row = buildCandidateRow({
								key = vKey,
								variantKey = vKey,
								itemID = iid,
								itemLevel = rec.ilvl or 0,
								suffixID = 0,
								name = rec.name or ("Item #" .. tostring(iid)),
								link = lnk,
								icon = dbIcon,
								quality = rec.q or 1,
								equipLoc = equipLoc,
								reqLv = rec.reqLv or 0,
								ilvl = rec.ilvl or 0,
								kind = "db_item",
								costSource = vendorCost and "Vendor" or (isBoP and "BoP / Drop" or "World / Drop"),
								isLive = false,
								isBoP = isBoP,
								itemProfSkill = (finiteNumber(rec.profSkill) and rec.profSkill > 0) and math_floor(rec.profSkill) or 0,
								profReq = (finiteNumber(rec.profReq) and rec.profReq > 0) and math_floor(rec.profReq) or 0,
								costCopper = vendorCost,
								pwr = pwr,
								deltaInfo = deltaInfo,
								stats = stats,
								setID = rec.setID or 0,
								variantCount = variantCountByItem[iid] or 0,
								allowClass = rec.allowClass,
								classID = rec.cid,
								subClassID = rec.sub,
								isWishlisted = wished,
							})
							rows[#rows + 1] = row
							emittedBaseItem[iid] = true
							counts.db_item = counts.db_item + 1
						end
					end
				end
			end
		end
	end

	return {
		rows = rows,
		equipped = equippedState,
		summary = {
			totalRows = #rows,
			ahCount = counts.ah,
			craftedCount = counts.crafted,
			craftRollCount = counts.craft_roll,
			favorCount = counts.favor,
			dbCount = counts.db_item,
			bestPricePerFavor = bestPricePerFavor,
			schoolKey = schoolKey,
			econKey = econKey or "",
		},
	}
end

function ArmoryEngine.BuildCatalog(ctx)
	if type(ns.BeginEval) == "function" then
		ns.BeginEval(ctx and ctx.priceBank)
	end
	local ok, result = pcall(buildCatalogImpl, ctx)
	if type(ns.EndEval) == "function" then
		ns.EndEval()
	end
	if not ok then
		error(result, 0)
	end
	return result
end

---------------------------------------------------------------------------------------------------
-- Stage 2: Pure Fast Filter & Sort (<1ms)
---------------------------------------------------------------------------------------------------

local function resolvePlayerProfRanks(filterOpts)
	local ranks = {} -- keyed by skillLineID (number) -> rank (number)
	local function addRank(keyOrID, rank)
		local r = finiteNumber(rank) and math_floor(rank) or 0
		if r <= 0 then return end
		if type(keyOrID) == "number" then
			local id = math_floor(keyOrID)
			if r > (ranks[id] or 0) then ranks[id] = r end
		elseif type(keyOrID) == "string" and keyOrID ~= "" then
			local id = CONST.PROF_KEY_TO_SKILLLINE[string_lower(keyOrID)]
			if id and r > (ranks[id] or 0) then ranks[id] = r end
		end
	end

	if filterOpts and readable(filterOpts.profMap) and type(filterOpts.profMap) == "table" then
		for k, v in pairs(filterOpts.profMap) do
			if type(v) == "number" then
				addRank(k, v)
			elseif type(v) == "table" then
				addRank(k, v.rank or v.skill or v.level)
			end
		end
		return ranks
	end

	if type(ns.GetLivePlayerProfessions) == "function" then
		local ok, pm = pcall(ns.GetLivePlayerProfessions)
		if ok and readable(pm) and type(pm) == "table" then
			for k, v in pairs(pm) do
				addRank(k, v)
			end
		end
	end

	if type(_G.GetProfessions) == "function" and type(_G.GetProfessionInfo) == "function" then
		local ok, p1, p2, arch, fish, cook, fa = pcall(_G.GetProfessions)
		if ok then
			for _, idx in pairs({ p1, p2, arch, fish, cook, fa }) do
				if finiteNumber(idx) then
					local okI, pName, _, skillLevel, _, _, _, skillLine = pcall(_G.GetProfessionInfo, idx)
					if okI then
						if finiteNumber(skillLine) then addRank(skillLine, skillLevel) end
						if readable(pName) and type(pName) == "string" then addRank(pName, skillLevel) end
					end
				end
			end
		end
	end

	if _G.C_TradeSkillUI and type(_G.C_TradeSkillUI.GetAllProfessionTradeSkillLines) == "function"
		and type(_G.C_TradeSkillUI.GetProfessionInfoBySkillLineID) == "function" then
		local okL, lines = pcall(_G.C_TradeSkillUI.GetAllProfessionTradeSkillLines)
		if okL and readable(lines) and type(lines) == "table" then
			for i = 1, #lines do
				local sl = lines[i]
				if finiteNumber(sl) then
					local okP, info = pcall(_G.C_TradeSkillUI.GetProfessionInfoBySkillLineID, sl)
					if okP and readable(info) and type(info) == "table" then
						addRank(sl, info.skillLevel)
					end
				end
			end
		end
	end

	if type(_G.GetNumSkillLines) == "function" and type(_G.GetSkillLineInfo) == "function" then
		local okN, numLines = pcall(_G.GetNumSkillLines)
		if okN and finiteNumber(numLines) and numLines > 0 then
			for i = 1, math_floor(numLines) do
				local okS, sName, isHeader, _, sRank = pcall(_G.GetSkillLineInfo, i)
				if okS and not isHeader and readable(sName) and type(sName) == "string" then
					addRank(sName, sRank)
				end
			end
		end
	end

	return ranks
end

local function resolvePlayerUsabilityContext(filterOpts)
	local playerLv = filterOpts and finiteNumber(filterOpts.playerLevel) or nil
	if not playerLv and type(_G.UnitLevel) == "function" then
		local ok, lv = pcall(_G.UnitLevel, "player")
		if ok and finiteNumber(lv) and lv > 0 then playerLv = math_floor(lv) end
	end
	local rawCF = filterOpts and (
		(readable(filterOpts.classFile) and type(filterOpts.classFile) == "string" and filterOpts.classFile ~= "" and filterOpts.classFile)
		or (readable(filterOpts.playerClass) and type(filterOpts.playerClass) == "string" and filterOpts.playerClass ~= "" and filterOpts.playerClass)
	) or nil
	local classFile = rawCF and string_upper(rawCF) or nil
	if not classFile and type(_G.UnitClass) == "function" then
		local ok, _, cf = pcall(_G.UnitClass, "player")
		if ok and readable(cf) and type(cf) == "string" and cf ~= "" then
			classFile = string_upper(cf)
		end
	end
	local classID = classFile and CONST.CLASS_FILE_TO_ID[classFile] or nil
	local profRanks = resolvePlayerProfRanks(filterOpts)
	return playerLv, classFile, classID, profRanks
end

local function isRowUsable(row, playerLv, classFile, classID, profRanks)
	if playerLv and (row.reqLv or 0) > playerLv then
		return false
	end
	if classID and finiteNumber(row.allowClass, true) and row.allowClass > 0 then
		if not hasBit(row.allowClass, classID - 1) then
			return false
		end
	end
	-- Enforce equippable profession skill requirements (e.g. Engineering goggles 10504, 280310)
	local reqSkillLine = finiteNumber(row.itemProfSkill) and math_floor(row.itemProfSkill) or 0
	local reqSkillRank = finiteNumber(row.profReq) and math_floor(row.profReq) or 0
	if reqSkillLine > 0 then
		local needRank = (reqSkillRank > 0) and reqSkillRank or 1
		local curRank = (type(profRanks) == "table" and profRanks[reqSkillLine]) or 0
		if curRank < needRank then
			return false
		end
	end
	if classFile then
		local cid = row.classID
		local sub = row.subClassID
		if cid == 4 and finiteNumber(sub) then
			-- Armor subclasses: 0=Misc, 1=Cloth, 2=Leather, 3=Mail, 4=Plate, 6=Shield, 7=Libram, 8=Idol, 9=Totem
			if sub == 2 then
				if classFile == "MAGE" or classFile == "PRIEST" or classFile == "WARLOCK" then return false end
			elseif sub == 3 then
				if classFile ~= "WARRIOR" and classFile ~= "PALADIN" and classFile ~= "HUNTER" and classFile ~= "SHAMAN" then
					return false
				end
				if (classFile == "HUNTER" or classFile == "SHAMAN") and playerLv and playerLv < 40 then
					return false
				end
			elseif sub == 4 then
				if classFile ~= "WARRIOR" and classFile ~= "PALADIN" then return false end
				if playerLv and playerLv < 40 then return false end
			elseif sub == 6 then
				if classFile ~= "WARRIOR" and classFile ~= "PALADIN" and classFile ~= "SHAMAN" then return false end
			elseif sub == 7 then
				if classFile ~= "PALADIN" then return false end
			elseif sub == 8 then
				if classFile ~= "DRUID" then return false end
			elseif sub == 9 then
				if classFile ~= "SHAMAN" then return false end
			end
		elseif cid == 2 and finiteNumber(sub) then
			local allowed = CONST.CLASS_WEAPON_SUBS[classFile]
			if allowed and not allowed[sub] then
				return false
			end
		end
	end
	return true
end

local function matchesSlotFilter(row, slotFilter)
	if slotFilter == nil or slotFilter == "" or slotFilter == "all" or slotFilter == 0 then
		return true
	end
	if type(slotFilter) == "number" then
		local ids = row.slotIDs
		if type(ids) == "table" then
			for i = 1, #ids do
				if ids[i] == slotFilter then return true end
			end
		end
		return row.targetSlotID == slotFilter
	end
	if type(slotFilter) == "string" then
		if row.equipLoc == slotFilter then return true end
		if string_lower(row.slotLabel or "") == string_lower(slotFilter) then return true end
	end
	return false
end

local function matchesSourceFilter(row, src)
	if src == nil or src == "" or src == "all" then
		return true
	end
	if src == "ah" then
		return row.kind == "ah" or (row.ahPrice ~= nil and row.ahPrice > 0)
	elseif src == "crafted" then
		return row.kind == "crafted" or row.kind == "craft_roll" or (row.craftCost ~= nil and row.kind ~= "favor")
	elseif src == "favor" then
		return row.kind == "favor" or (row.favorCost ~= nil and row.favorCost > 0)
	elseif src == "world" or src == "drop" or src == "db_item" then
		return row.kind == "db_item"
	end
	return row.kind == src
end

local SORT_STRING_COLS = {
	name = true,
	slotLabel = true,
	slot = true,
	costSource = true,
	otherSchoolsText = true,
	substatsText = true,
	setName = true,
	set = true,
}

local function resolveSortValue(row, col)
	if col == "name" then return string_lower(row.name or "") end
	if col == "slot" or col == "slotLabel" then return string_lower(row.slotLabel or "") end
	if col == "lv" or col == "reqLv" then return row.reqLv or 0 end
	if col == "ilvl" then return row.ilvl or 0 end
	if col == "basePower" then return row.basePower or 0 end
	if col == "schoolPower" then return row.schoolPower or 0 end
	if col == "totalPower" then return row.totalPower or 0 end
	if col == "delta" then return row.delta or 0 end
	if col == "cost" or col == "costCopper" then return row.costCopper end
	if col == "costPerPower" then return row.costPerPower end
	if col == "favorCost" then return (row.favorCost and row.favorCost > 0) and row.favorCost or nil end
	if col == "hitPct" then return row.hitPct or 0 end
	if col == "critPct" then return row.critPct or 0 end
	if col == "hastePct" then return row.hastePct or 0 end
	if col == "sta" then return row.sta or 0 end
	if col == "int" then return row.int or 0 end
	if col == "variantCount" then return row.variantCount or 0 end
	if col == "set" or col == "setName" then return string_lower(row.setName or "") end
	if col == "otherSchoolsText" then return string_lower(row.otherSchoolsText or "") end
	if col == "substatsText" then return string_lower(row.substatsText or "") end
	return row[col]
end

function ArmoryEngine.FilterAndSort(catalogRows, filterOpts, sortOpts)
	local srcRows = catalogRows
	if type(srcRows) == "table" and type(srcRows.rows) == "table" then
		srcRows = srcRows.rows
	end
	if type(srcRows) ~= "table" then
		return {}, { total = 0, upgradesCount = 0, pricedCount = 0, bestDelta = 0, bestPower = 0 }
	end

	local f = (readable(filterOpts) and type(filterOpts) == "table") and filterOpts or EMPTY_TABLE
	local s = (readable(sortOpts) and type(sortOpts) == "table") and sortOpts or EMPTY_TABLE

	local mode = (readable(f.mode) and type(f.mode) == "string" and f.mode ~= "") and f.mode or "upgrades"
	local slotFilter = f.slot
	local minLv = finiteNumber(f.minLv)
	local maxLv = finiteNumber(f.maxLv)
	local sourceFilter = f.source
	local cheapMax = finiteNumber(f.cheapMaxCopper) or 5000
	local upgradesOnly = f.upgradesOnly == true
	local usableOnly = f.usableOnly == true
	local needle = (readable(f.search) and type(f.search) == "string") and string_lower(f.search:match("^%s*(.-)%s*$") or "") or ""

	local playerLv, classFile, classID, profRanks
	if usableOnly then
		playerLv, classFile, classID, profRanks = resolvePlayerUsabilityContext(f)
	end
	local effSchool = (readable(f.schoolKey) and type(f.schoolKey) == "string" and f.schoolKey ~= "" and f.schoolKey)
		or (readable(f.school) and type(f.school) == "string" and f.school ~= "" and f.school)
		or nil
	local isAllSource = (sourceFilter == nil or sourceFilter == "" or sourceFilter == "all")

	local wishMap = (type(f.wishlist) == "table") and f.wishlist or nil
	local dbMod = ns.ArmoryDB
	local charKey = (mode == "wishlist") and resolveCharKey(f) or nil

	local out = {}
	local upgradesCount = 0
	local pricedCount = 0
	local bestDelta = nil
	local bestPower = 0

	for i = 1, #srcRows do
		local row = srcRows[i]
		local pass = true

		-- Mode filter
		if mode == "cheap" then
			-- Exclude virtual craft_roll rows from Cheap AH; require an AH price <= cheapMax
			if row.kind == "craft_roll" then
				pass = false
			else
				local ahP = finiteNumber(row.ahPrice)
				local effP = (ahP and ahP > 0) and ahP or ((row.kind == "ah" and finiteNumber(row.costCopper)) or nil)
				if not effP or effP <= 0 or effP > cheapMax then
					pass = false
				end
			end
		elseif mode == "bis" then
			if (row.totalPower or 0) <= 0 and (row.setID or 0) <= 0 then
				pass = false
			end
		elseif mode == "upgrades" then
			-- Separate Upgrades from BiS: hide 0-score non-matching items when source == "all" and not tank
			if isAllSource and needle == "" and effSchool ~= "tank" and (row.totalPower or 0) <= 0 then
				local hasOffSchoolWarning = (row.kind == "ah" or row.kind == "crafted")
					and type(row.otherSchoolsText) == "string" and row.otherSchoolsText ~= ""
				if not hasOffSchoolWarning then
					pass = false
				end
			end
		elseif mode == "wishlist" then
			local wished = false
			if wishMap then
				wished = (wishMap[row.key] == true)
					or (row.variantKey and wishMap[row.variantKey] == true)
					or (row.baseKey and wishMap[row.baseKey] == true)
			elseif dbMod and type(dbMod.IsWishlisted) == "function" then
				wished = dbMod.IsWishlisted(row.key, charKey)
					or (row.variantKey and dbMod.IsWishlisted(row.variantKey, charKey))
					or (row.baseKey and dbMod.IsWishlisted(row.baseKey, charKey))
			else
				wished = (row.isWishlisted == true)
			end
			if not wished then
				pass = false
			end
		end

		if pass and not matchesSlotFilter(row, slotFilter) then
			pass = false
		end

		if pass and (minLv or maxLv) then
			local rlv = (row.reqLv and row.reqLv > 0) and row.reqLv or 1
			if minLv and rlv < minLv then pass = false end
			if maxLv and rlv > maxLv then pass = false end
		end

		if pass and not matchesSourceFilter(row, sourceFilter) then
			pass = false
		end

		if pass and upgradesOnly and (row.delta or 0) <= 0 then
			pass = false
		end

		if pass and usableOnly and not isRowUsable(row, playerLv, classFile, classID, profRanks) then
			pass = false
		end

		if pass and needle ~= "" then
			local matched = string_find(string_lower(row.name or ""), needle, 1, true) ~= nil
				or string_find(string_lower(row.slotLabel or ""), needle, 1, true) ~= nil
				or string_find(string_lower(row.costSource or ""), needle, 1, true) ~= nil
				or string_find(string_lower(row.setName or ""), needle, 1, true) ~= nil
				or string_find(string_lower(row.otherSchoolsText or ""), needle, 1, true) ~= nil
				or string_find(string_lower(row.substatsText or ""), needle, 1, true) ~= nil
				or tostring(row.itemID or "") == needle
			if not matched then
				pass = false
			end
		end

		if pass then
			out[#out + 1] = row
			if (row.delta or 0) > 0 then upgradesCount = upgradesCount + 1 end
			if row.costCopper and row.costCopper > 0 then pricedCount = pricedCount + 1 end
			if bestDelta == nil or (row.delta or 0) > bestDelta then bestDelta = row.delta or 0 end
			if (row.totalPower or 0) > bestPower then bestPower = row.totalPower or 0 end
		end
	end

	-- Sort (per-mode default when sortOpts.col is omitted)
	local sortCol = (readable(s.col) and type(s.col) == "string" and s.col ~= "") and s.col or nil
	local sortAsc = s.asc
	if not sortCol then
		if mode == "cheap" then
			sortCol, sortAsc = "costPerPower", true
		elseif mode == "bis" then
			sortCol, sortAsc = "totalPower", false
		else
			sortCol, sortAsc = "delta", false
		end
	end
	sortAsc = (sortAsc == true)

	table_sort(out, function(a, b)
		local va = resolveSortValue(a, sortCol)
		local vb = resolveSortValue(b, sortCol)
		if va ~= vb then
			if va == nil then return false end
			if vb == nil then return true end
			if sortAsc then return va < vb else return va > vb end
		end
		-- Deterministic tie-breakers
		local pa, pb = a.totalPower or 0, b.totalPower or 0
		if pa ~= pb then return pa > pb end
		local da, db = a.delta or 0, b.delta or 0
		if da ~= db then return da > db end
		local ca, cb = a.costCopper, b.costCopper
		if ca ~= cb then
			if ca == nil then return false end
			if cb == nil then return true end
			return ca < cb
		end
		if (a.itemID or 0) ~= (b.itemID or 0) then
			return (a.itemID or 0) < (b.itemID or 0)
		end
		return tostring(a.key or "") < tostring(b.key or "")
	end)

	return out, {
		total = #out,
		upgradesCount = upgradesCount,
		pricedCount = pricedCount,
		bestDelta = bestDelta or 0,
		bestPower = bestPower,
	}
end

---------------------------------------------------------------------------------------------------
-- Gear Sets Overview Builder
---------------------------------------------------------------------------------------------------

local function buildSetRowsImpl(schoolKey, equippedState, ctx)
	ctx = (readable(ctx) and type(ctx) == "table") and ctx or {}
	local dataMod = ns.ArmoryData
	local dbMod = ns.ArmoryDB
	if dataMod and type(dataMod.EnsureLoaded) == "function" then
		pcall(dataMod.EnsureLoaded)
	end
	if not dataMod or type(dataMod.GetSets) ~= "function" then
		return {}
	end

	local sk = (readable(schoolKey) and type(schoolKey) == "string" and schoolKey ~= "")
		and schoolKey or ArmoryEngine.GetDefaultSchool()
	local eq = (type(equippedState) == "table" and type(equippedState.slots) == "table")
		and equippedState or ArmoryEngine.ReadEquippedGear(sk)
	local econKey = resolveActiveEconKey(ctx)

	local wornIDs = {}
	if type(eq.wornItemIDs) == "table" then
		for k, v in pairs(eq.wornItemIDs) do
			if v then wornIDs[k] = true end
		end
	end
	for _, slot in pairs(eq.slots or EMPTY_TABLE) do
		if type(slot) == "table" and slot.itemID then
			wornIDs[slot.itemID] = true
		end
	end

	-- Index craft recipes by outputItemID for piece craft cost
	local recipeByOut = {}
	if type(ns.RECIPES) == "table" then
		for _, r in pairs(ns.RECIPES) do
			if readable(r) and type(r) == "table" and not r.isEnchant and r.outputItemID and not recipeByOut[r.outputItemID] then
				recipeByOut[r.outputItemID] = r
			end
		end
	end

	local okSets, setsMap = pcall(dataMod.GetSets)
	if not okSets or not readable(setsMap) or type(setsMap) ~= "table" then
		return {}
	end

	local rows = {}
	for setID, setRec in pairs(setsMap) do
		if readable(setRec) and type(setRec) == "table" and type(setRec.items) == "table" and #setRec.items > 0 then
			local pieces = {}
			local wornCount = 0
			local totalCount = #setRec.items
			local basePowerSum = 0
			local schoolPowerSum = 0
			local totalPowerSum = 0
			local missingCostSum = 0
			local hasMissingCost = false
			local maxReqLv = 0
			local minReqLv = nil
			local maxQuality = 1
			local firstIcon = nil

			for i = 1, totalCount do
				local pid = setRec.items[i]
				local rec = (type(dataMod.GetItem) == "function") and dataMod.GetItem(pid) or nil
				local info = resolveItemBasicInfo(pid, nil)
				local stats = (rec and rec.stats) or EMPTY_TABLE
				local pwr = ArmoryEngine.ComputeSchoolPower(stats, sk)
				local deltaInfo = ArmoryEngine.ComputeSlotDelta(info.equipLoc, pwr.totalPower, eq, pid)
				local isWorn = wornIDs[pid] == true
				if isWorn then wornCount = wornCount + 1 end
				basePowerSum = basePowerSum + (pwr.basePower or 0)
				schoolPowerSum = schoolPowerSum + (pwr.schoolPower or 0)
				totalPowerSum = totalPowerSum + (pwr.totalPower or 0)
				if info.reqLv > maxReqLv then maxReqLv = info.reqLv end
				if info.reqLv > 0 and (minReqLv == nil or info.reqLv < minReqLv) then minReqLv = info.reqLv end
				if (info.quality or 1) > maxQuality then maxQuality = info.quality end
				if not firstIcon and info.icon then firstIcon = info.icon end

				local ahPrice = nil
				if dbMod and type(dbMod.GetVariants) == "function" then
					local okV, vars = pcall(dbMod.GetVariants, pid, econKey)
					if okV and type(vars) == "table" then
						for vIdx = 1, #vars do
							local vp = finiteNumber(vars[vIdx] and vars[vIdx].price)
							if vp and vp > 0 and (not ahPrice or vp < ahPrice) then
								ahPrice = vp
							end
						end
					end
				end
				local recp = recipeByOut[pid]
				local craftCost = recp and computeRecipeCraftCost(recp) or nil
				local pieceCost = nil
				if ahPrice and craftCost then
					pieceCost = math_min(ahPrice, craftCost)
				else
					pieceCost = ahPrice or craftCost
				end
				if not isWorn and pieceCost then
					missingCostSum = missingCostSum + pieceCost
					hasMissingCost = true
				end

				pieces[#pieces + 1] = {
					itemID = pid,
					name = info.name,
					icon = info.icon,
					quality = info.quality,
					equipLoc = info.equipLoc,
					slotLabel = CONST.EQUIPLOC_LABELS[info.equipLoc] or "",
					reqLv = info.reqLv,
					ilvl = info.ilvl,
					link = buildLinkForCandidate(pid, info.ilvl, 0, dataMod),
					worn = isWorn,
					isWorn = isWorn,
					isBoP = info.bop,
					basePower = pwr.basePower,
					schoolPower = pwr.schoolPower,
					totalPower = pwr.totalPower,
					delta = deltaInfo.delta,
					ahPrice = ahPrice,
					craftCost = craftCost,
					costCopper = pieceCost,
					otherSchoolsText = pwr.otherSchoolsText,
					substatsText = formatSubstats(stats),
					recipe = recp,
				}
			end

			local bonuses = {}
			local bonusParts = {}
			if type(setRec.bonuses) == "table" then
				for bIdx = 1, #setRec.bonuses do
					local b = setRec.bonuses[bIdx]
					if readable(b) and type(b) == "table" then
						local thr = finiteNumber(b.threshold) or 0
						local txt = (readable(b.text) and type(b.text) == "string") and b.text or ""
						local active = (thr > 0 and wornCount >= thr)
						bonuses[#bonuses + 1] = {
							threshold = thr,
							spellID = b.spellID,
							text = txt,
							active = active,
						}
						if thr > 0 and txt ~= "" then
							bonusParts[#bonusParts + 1] = "(" .. tostring(thr) .. ") " .. txt
						end
					end
				end
			end

			local wornText = tostring(wornCount) .. "/" .. tostring(totalCount)
			local bonusesText = table_concat(bonusParts, " | ")
			local setName = setRec.name or ("Set #" .. tostring(setID))
			rows[#rows + 1] = {
				key = "set:" .. tostring(setID),
				kind = "set",
				setID = setID,
				name = setName,
				setName = setName,
				icon = firstIcon or ns.QUESTION_ICON or 134400,
				quality = maxQuality,
				slotLabel = wornText,
				wornCount = wornCount,
				totalCount = totalCount,
				wornText = wornText,
				pieces = pieces,
				bonuses = bonuses,
				bonusesText = bonusesText,
				substatsText = bonusesText,
				basePower = basePowerSum,
				schoolPower = schoolPowerSum,
				totalPower = totalPowerSum,
				costCopper = hasMissingCost and missingCostSum or nil,
				missingCostCopper = hasMissingCost and missingCostSum or nil,
				reqLv = maxReqLv,
				minReqLv = minReqLv or 0,
			}
		end
	end

	table_sort(rows, function(a, b)
		if a.wornCount ~= b.wornCount then return a.wornCount > b.wornCount end
		if a.totalPower ~= b.totalPower then return a.totalPower > b.totalPower end
		return string_lower(a.name or "") < string_lower(b.name or "")
	end)

	return rows
end

function ArmoryEngine.BuildSetRows(schoolKey, equippedState, ctx)
	if type(ns.BeginEval) == "function" then
		ns.BeginEval(ctx and ctx.priceBank)
	end
	local ok, result = pcall(buildSetRowsImpl, schoolKey, equippedState, ctx)
	if type(ns.EndEval) == "function" then
		ns.EndEval()
	end
	if not ok then
		error(result, 0)
	end
	return result
end

---------------------------------------------------------------------------------------------------
-- Permanent Enchants & Armor Kits Builder
---------------------------------------------------------------------------------------------------

local function buildEnchantRowsImpl(slotID, schoolKey, equippedState, ctx)
	ctx = (readable(ctx) and type(ctx) == "table") and ctx or {}
	local dataMod = ns.ArmoryData
	local dbMod = ns.ArmoryDB
	if dataMod and type(dataMod.EnsureLoaded) == "function" then
		pcall(dataMod.EnsureLoaded)
	end
	if not dataMod or type(dataMod.GetEnchantsForSlot) ~= "function" then
		return {}
	end

	local sid = finiteNumber(slotID) and math_floor(slotID) or nil
	if not sid or not CONST.SLOT_TO_EQUIPLOC[sid] then
		return {}
	end

	local sk = (readable(schoolKey) and type(schoolKey) == "string" and schoolKey ~= "")
		and schoolKey or ArmoryEngine.GetDefaultSchool()
	local eq = (type(equippedState) == "table" and type(equippedState.slots) == "table")
		and equippedState or ArmoryEngine.ReadEquippedGear(sk)
	local econKey = resolveActiveEconKey(ctx)

	local wornSlot = eq.slots and eq.slots[sid] or nil
	local hasWornItem = (wornSlot ~= nil and finiteNumber(wornSlot.itemID) and wornSlot.itemID > 0) and true or false
	local equipLoc = (hasWornItem and wornSlot.equipLoc and wornSlot.equipLoc ~= "")
		and wornSlot.equipLoc or CONST.SLOT_TO_EQUIPLOC[sid]
	local classID = (hasWornItem and wornSlot.classID) or ((sid == 16 or sid == 18) and 2 or 4)
	local subClassID = hasWornItem and wornSlot.subClassID or nil

	local curEnchantID = (wornSlot and finiteNumber(wornSlot.enchantID)) and math_floor(wornSlot.enchantID) or 0
	local curEnchantPower = 0
	if curEnchantID > 0 and type(dataMod.GetEnchantByID) == "function" then
		local okCur, curRec = pcall(dataMod.GetEnchantByID, curEnchantID)
		if okCur and readable(curRec) and type(curRec) == "table" then
			curEnchantPower = ArmoryEngine.ComputeSchoolPower(curRec.stats, sk).totalPower or 0
		end
	end

	-- Query slot enchants; when Slot 16 or Slot 17 is empty, union all applicable hand/off-hand categories
	local rawEnchants = {}
	local function appendSlotEnchants(qEquipLoc, qClassID, qSubClassID)
		local okL, list = pcall(dataMod.GetEnchantsForSlot, qEquipLoc, qClassID, qSubClassID)
		if okL and readable(list) and type(list) == "table" then
			for j = 1, #list do
				rawEnchants[#rawEnchants + 1] = list[j]
			end
		end
	end

	if not hasWornItem and sid == 16 then
		appendSlotEnchants("INVTYPE_WEAPON", 2, nil)
		appendSlotEnchants("INVTYPE_2HWEAPON", 2, nil)
	elseif not hasWornItem and sid == 17 then
		appendSlotEnchants("INVTYPE_SHIELD", 4, 6)
		appendSlotEnchants("INVTYPE_HOLDABLE", 4, 0)
		appendSlotEnchants("INVTYPE_WEAPONOFFHAND", 2, nil)
	else
		appendSlotEnchants(equipLoc, classID, subClassID)
	end

	if #rawEnchants == 0 then
		return {}
	end

	-- Merge duplicate enchantID entries (e.g. Forever scroll item + Enchanting spell formula)
	local mergedByEID = {}
	local mergedOrder = {}
	for i = 1, #rawEnchants do
		local ench = rawEnchants[i]
		if readable(ench) and type(ench) == "table" then
			local eid = finiteNumber(ench.enchantID) and math_floor(ench.enchantID) or 0
			if eid > 0 then
				local eItemID = (finiteNumber(ench.itemID) and ench.itemID > 0) and math_floor(ench.itemID) or nil
				local eSpellID = (finiteNumber(ench.recipeSpellID) and ench.recipeSpellID > 0) and math_floor(ench.recipeSpellID) or nil
				local eReqSkill = (finiteNumber(ench.reqSkill) and ench.reqSkill > 0) and math_floor(ench.reqSkill) or nil
				local eProf = (readable(ench.prof) and type(ench.prof) == "string" and ench.prof ~= "") and ench.prof or nil
				local eName = (readable(ench.name) and type(ench.name) == "string" and ench.name ~= "") and ench.name or nil
				local eText = (readable(ench.text) and type(ench.text) == "string" and ench.text ~= "") and ench.text or nil
				local cur = mergedByEID[eid]
				if not cur then
					cur = {
						enchantID = eid,
						itemID = eItemID,
						recipeSpellID = eSpellID,
						reqSkill = eReqSkill,
						prof = eProf,
						name = eName,
						text = eText,
						stats = cloneStats(ench.stats),
					}
					mergedByEID[eid] = cur
					mergedOrder[#mergedOrder + 1] = cur
				else
					if not cur.itemID and eItemID then cur.itemID = eItemID end
					if not cur.recipeSpellID and eSpellID then cur.recipeSpellID = eSpellID end
					if not cur.reqSkill and eReqSkill then cur.reqSkill = eReqSkill end
					if not cur.prof and eProf then cur.prof = eProf end
					if (not cur.name or cur.name == "") and eName then cur.name = eName end
					if (not cur.text or cur.text == "") and eText then cur.text = eText end
					if type(ench.stats) == "table" then
						for k, v in pairs(ench.stats) do
							local nv = finiteNumber(v, true)
							if nv and nv ~= 0 and (cur.stats[k] == nil or nv > cur.stats[k]) then
								cur.stats[k] = nv
							end
						end
					end
				end
			end
		end
	end

	-- Index ns.RECIPES with pairs() by spellID and outputItemID for reagent craft pricing
	local recipeBySpell = {}
	local recipeByOut = {}
	if type(ns.RECIPES) == "table" then
		for _, r in pairs(ns.RECIPES) do
			if readable(r) and type(r) == "table" then
				if finiteNumber(r.spellID) and r.spellID > 0 and not recipeBySpell[r.spellID] then
					recipeBySpell[r.spellID] = r
				end
				if finiteNumber(r.outputItemID) and r.outputItemID > 0 and not r.isEnchant and not recipeByOut[r.outputItemID] then
					recipeByOut[r.outputItemID] = r
				end
			end
		end
	end

	local rows = {}
	local divs = ArmoryEngine.COMBAT_RATING_DIVISORS
	for i = 1, #mergedOrder do
		local ench = mergedOrder[i]
		local eid = ench.enchantID
		local eItemID = ench.itemID
		local eSpellID = ench.recipeSpellID
		local stats = ench.stats or EMPTY_TABLE
		local pwr = ArmoryEngine.ComputeSchoolPower(stats, sk)
		local delta = pwr.totalPower - curEnchantPower

		local matchedRecipe = (eSpellID and recipeBySpell[eSpellID])
			or (eItemID and recipeByOut[eItemID]) or nil
		local craftCost = matchedRecipe and computeRecipeCraftCost(matchedRecipe) or nil
		local ahPrice = nil
		if eItemID then
			if dbMod and type(dbMod.GetPrice) == "function" then
				local okP, p = pcall(dbMod.GetPrice, tostring(eItemID), econKey)
				if okP and finiteNumber(p) and p > 0 then ahPrice = math_floor(p + 0.5) end
			end
			if not ahPrice and type(ns.GetItemMarketPrice) == "function" then
				local okM, mp = pcall(ns.GetItemMarketPrice, eItemID)
				if okM and finiteNumber(mp) and mp > 0 then ahPrice = math_floor(mp + 0.5) end
			end
		end

		local prof = ench.prof or (matchedRecipe and readable(matchedRecipe.prof) and matchedRecipe.prof ~= "" and matchedRecipe.prof) or nil
		local reqSkill = ench.reqSkill or (matchedRecipe and finiteNumber(matchedRecipe.skill) and matchedRecipe.skill > 0 and math_floor(matchedRecipe.skill)) or nil
		local isFormula = (eSpellID ~= nil) or (prof == "enchanting")
		local kind = isFormula and "enchant" or "kit"

		local costCopper = nil
		local costSource = isFormula and (prof or "Enchant") or "Kit"
		if ahPrice and craftCost then
			if ahPrice <= craftCost then
				costCopper, costSource = ahPrice, "AH"
			else
				costCopper, costSource = craftCost, "Mats"
			end
		elseif ahPrice then
			costCopper, costSource = ahPrice, "AH"
		elseif craftCost then
			costCopper, costSource = craftCost, "Mats"
		end

		local costPerPower = nil
		if costCopper and costCopper > 0 and pwr.totalPower > 0 then
			costPerPower = math_floor((costCopper / pwr.totalPower) + 0.5)
		end

		local icon = nil
		if eItemID and type(ns.ItemIcon) == "function" then
			local ic = ns.ItemIcon(eItemID)
			if validIcon(ic) then icon = ic end
		end

		local isBoP = false
		if not eItemID then
			isBoP = true
		elseif ns.ITEM_BOP and ns.ITEM_BOP[eItemID] == true then
			isBoP = true
		end

		rows[#rows + 1] = {
			key = "ench:" .. tostring(eid),
			baseKey = eItemID and tostring(eItemID) or ("ench:" .. tostring(eid)),
			enchantID = eid,
			itemID = eItemID,
			recipeSpellID = eSpellID,
			name = ench.name or ("Enchant #" .. tostring(eid)),
			link = eItemID and ("item:" .. tostring(eItemID)) or nil,
			icon = icon or ns.QUESTION_ICON or 134400,
			quality = 2,
			equipLoc = equipLoc,
			slotID = sid,
			slotIDs = { sid },
			slotLabel = CONST.SLOT_NAMES[sid] or "",
			reqLv = 0,
			ilvl = 0,
			kind = kind,
			costSource = costSource,
			isLive = false,
			isBoP = isBoP,
			prof = prof,
			profSkill = reqSkill,
			text = ench.text or "",
			craftCost = craftCost,
			ahPrice = ahPrice,
			costCopper = costCopper,
			basePower = pwr.basePower,
			schoolPower = pwr.schoolPower,
			totalPower = pwr.totalPower,
			delta = delta,
			targetSlotID = sid,
			replacedName = wornSlot and wornSlot.enchantName or nil,
			enchantLoss = false,
			isEquipped = (curEnchantID > 0 and curEnchantID == eid),
			curEnchantID = curEnchantID,
			costPerPower = costPerPower,
			otherSchoolsText = pwr.otherSchoolsText or "",
			hitPct = round1(statNum(stats, "hit") / divs.hit),
			critPct = round1(statNum(stats, "crit") / divs.crit),
			hastePct = round1(statNum(stats, "haste") / divs.haste),
			sta = roundInt(statNum(stats, "sta")),
			int = roundInt(statNum(stats, "int")),
			substatsText = formatSubstats(stats),
			setID = 0,
			variantCount = 0,
			recipe = matchedRecipe,
			stats = stats,
		}
	end

	table_sort(rows, function(a, b)
		if a.totalPower ~= b.totalPower then return a.totalPower > b.totalPower end
		if a.delta ~= b.delta then return a.delta > b.delta end
		if a.costCopper ~= b.costCopper then
			if a.costCopper == nil then return false end
			if b.costCopper == nil then return true end
			return a.costCopper < b.costCopper
		end
		return string_lower(a.name or "") < string_lower(b.name or "")
	end)

	return rows
end

function ArmoryEngine.BuildEnchantRows(slotID, schoolKey, equippedState, ctx)
	if type(ns.BeginEval) == "function" then
		ns.BeginEval(ctx and ctx.priceBank)
	end
	local ok, result = pcall(buildEnchantRowsImpl, slotID, schoolKey, equippedState, ctx)
	if type(ns.EndEval) == "function" then
		ns.EndEval()
	end
	if not ok then
		error(result, 0)
	end
	return result
end
