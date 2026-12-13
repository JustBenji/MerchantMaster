-- MerchantMaster: Armory & Spell-School Optimizer Engine
-- Clean-room original MerchantMaster implementation (Lua 5.1 compatible, ASCII-only).

local _, ns = ...

local ArmoryEngine = {}
ns.ArmoryEngine = ArmoryEngine

local pairs = pairs
local next = next
local type = type
local tonumber = tonumber
local tostring = tostring
local pcall = pcall
local error = error
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local math_abs = math.abs
local math_huge = math.huge
local string_format = string.format
local string_lower = string.lower
local string_upper = string.upper
local string_find = string.find
local string_match = string.match
local string_gsub = string.gsub
local string_sub = string.sub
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

local function fastStat(stats, key)
	local v = stats[key]
	if type(v) == "number" and v == v and v ~= math_huge and v ~= -math_huge then
		return v
	end
	return 0
end

local function roundInt(v)
	if not finiteNumber(v, true) then return 0 end
	if v >= 0 then
		return math_floor(v + 0.5)
	end
	return -math_floor(-v + 0.5)
end

local function fastRoundInt(v)
	if type(v) ~= "number" or v ~= v then return 0 end
	if v >= 0 then
		return math_floor(v + 0.5)
	end
	return -math_floor(-v + 0.5)
end

local function round1(v)
	if not finiteNumber(v, true) then return 0 end
	return math_floor(v * 10 + 0.5) / 10
end

local BIT_POW2 = {
	[0] = 1, [1] = 2, [2] = 4, [3] = 8, [4] = 16, [5] = 32,
	[6] = 64, [7] = 128, [8] = 256, [9] = 512, [10] = 1024, [11] = 2048,
	[12] = 4096, [13] = 8192, [14] = 16384, [15] = 32768,
}

local function hasBit(mask, bitIndex)
	if type(mask) ~= "number" or mask <= 0 then return false end
	local divisor = BIT_POW2[bitIndex] or (2 ^ bitIndex)
	return (math_floor(mask / divisor) % 2) == 1
end

local function validIcon(v)
	return readable(v) and ((type(v) == "number" and v > 0) or (type(v) == "string" and v ~= ""))
end

local function fastValidIcon(v)
	return (type(v) == "number" and v > 0) or (type(v) == "string" and v ~= "")
end

local EMPTY_TABLE = {}

---------------------------------------------------------------------------------------------------
-- Schools, Ratings, Classes & Slot Constants
---------------------------------------------------------------------------------------------------

ArmoryEngine.SCHOOLS = {
	{ key = "shadow",  label = "Shadow",  short = "Shadow" },
	{ key = "fire",    label = "Fire",    short = "Fire" },
	{ key = "frost",   label = "Frost",   short = "Frost" },
	{ key = "arcane",  label = "Arcane",  short = "Arcane" },
	{ key = "nature",  label = "Nature",  short = "Nature" },
	{ key = "holy",    label = "Holy",    short = "Holy" },
	{ key = "healing", label = "Healing", short = "Heal" },
	{ key = "all_sp",  label = "All SP",  short = "SP" },
	{ key = "melee",   label = "Melee",   short = "Melee" },
	{ key = "ranged",  label = "Ranged",  short = "Ranged" },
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
		ROGUE   = { [0]=1,[2]=1,[3]=1,[4]=1,[7]=1,[13]=1,[15]=1,[16]=1,[18]=1 },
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
		-- Classic profession specializations mapped to parent profession
		[20219] = "engineering",    -- Gnomish Engineering
		[20222] = "engineering",    -- Goblin Engineering
		[9788]  = "blacksmithing",  -- Armorsmithing
		[9787]  = "blacksmithing",  -- Weaponsmithing
		[10656] = "leatherworking", -- Dragonscale Leatherworking
		[10658] = "leatherworking", -- Elemental Leatherworking
		[10660] = "leatherworking", -- Tribal Leatherworking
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
	MELEE_WEAPON_EQUIPLOCS = {
		INVTYPE_WEAPON = true,
		INVTYPE_2HWEAPON = true,
		INVTYPE_WEAPONMAINHAND = true,
		INVTYPE_WEAPONOFFHAND = true,
	},
	RANGED_WEAPON_EQUIPLOCS = {
		INVTYPE_RANGED = true,
		INVTYPE_RANGEDRIGHT = true,
		INVTYPE_THROWN = true,
	},
	DUAL_WIELD_CLASSES = {
		WARRIOR = true,
		ROGUE = true,
		HUNTER = true,
	},
	DUAL_WIELD_REQ_LV = {
		ROGUE = 10,
		WARRIOR = 20,
		HUNTER = 20,
	},
	-- Armor subclass proficiencies (classID == 4):
	-- 0:Misc (all), 1:Cloth (all), 2:Leather, 3:Mail, 4:Plate, 5:Cosmetic (INVTYPE_CLOAK only),
	-- 6:Shield (Lv 1), 7:Libram (PALADIN), 8:Idol (DRUID), 9:Totem (SHAMAN)
	ARMOR_SUB_CLASSES = {
		[2] = { DRUID = true, ROGUE = true, HUNTER = true, SHAMAN = true, PALADIN = true, WARRIOR = true },
		[3] = { HUNTER = true, SHAMAN = true, PALADIN = true, WARRIOR = true },
		[4] = { WARRIOR = true, PALADIN = true },
		[6] = { WARRIOR = true, PALADIN = true, SHAMAN = true },
		[7] = { PALADIN = true },
		[8] = { DRUID = true },
		[9] = { SHAMAN = true },
	},
	CASTER_SCHOOLS = {
		shadow = true,
		fire = true,
		frost = true,
		arcane = true,
		nature = true,
		holy = true,
		healing = true,
		all_sp = true,
	},
	SLOT_LABEL_LOWER = {},
}

for _, lbl in pairs(CONST.EQUIPLOC_LABELS) do
	CONST.SLOT_LABEL_LOWER[lbl] = string_lower(lbl)
end
for _, nm in pairs(CONST.SLOT_NAMES) do
	CONST.SLOT_LABEL_LOWER[nm] = string_lower(nm)
end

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
-- Class Eligibility & Wearability Checks (Single Source of Truth)
---------------------------------------------------------------------------------------------------

local function extractProfRankValue(v)
	if type(v) == "number" then
		return finiteNumber(v) and math_floor(v) or 0
	elseif type(v) == "table" then
		local r = finiteNumber(v.rank or v.skill or v.level)
		return r and math_floor(r) or 0
	elseif v == true then
		return 1
	end
	return 0
end

local function lookupProfRank(profRanks, skillLineID, profKey)
	if type(profRanks) ~= "table" then
		return 0
	end
	local best = 0
	if skillLineID and skillLineID > 0 then
		local r = extractProfRankValue(profRanks[skillLineID])
		if r > best then best = r end
	end
	local pName = profKey
	if (not pName or pName == "") and skillLineID and skillLineID > 0 then
		pName = CONST.SKILLLINE_TO_PROF[skillLineID]
	end
	if type(pName) == "string" and pName ~= "" then
		local rRaw = extractProfRankValue(profRanks[pName])
		if rRaw > best then best = rRaw end
		local pLow = string_lower(pName)
		if pLow ~= pName then
			local rLow = extractProfRankValue(profRanks[pLow])
			if rLow > best then best = rLow end
		end
		local parentSL = CONST.PROF_KEY_TO_SKILLLINE[pLow]
		if parentSL and parentSL ~= skillLineID then
			local rPar = extractProfRankValue(profRanks[parentSL])
			if rPar > best then best = rPar end
		end
	end
	return best
end

local function effectiveReqLevel(recOrRow)
	if type(recOrRow) ~= "table" then
		return 1
	end
	local reqLv = recOrRow.reqLv
	if type(reqLv) == "number" and reqLv > 0 then
		return math_floor(reqLv)
	end
	local ilvl = recOrRow.ilvl
	if type(ilvl) ~= "number" or ilvl <= 0 then
		ilvl = recOrRow.itemLevel
	end
	if type(ilvl) == "number" and ilvl > 5 then
		local eff = math_floor(ilvl) - 5
		if eff < 1 then return 1 end
		if eff > 60 then return 60 end
		return eff
	end
	return 1
end

function ArmoryEngine.GetEffectiveReqLevel(recOrRow)
	if not readable(recOrRow) or type(recOrRow) ~= "table" then
		return 1
	end
	local reqLv = finiteNumber(recOrRow.reqLv)
	if reqLv and reqLv > 0 then
		return math_floor(reqLv)
	end
	local ilvl = finiteNumber(recOrRow.ilvl) or finiteNumber(recOrRow.itemLevel)
	if ilvl and ilvl > 5 then
		local eff = math_floor(ilvl) - 5
		if eff < 1 then return 1 end
		if eff > 60 then return 60 end
		return eff
	end
	return 1
end

local function isAttrsClassAble(cf, classID, allowClass, cid, sub, equipLoc, slotFilter)
	if not cf or not classID then
		return true
	end
	if allowClass and allowClass ~= 0 and allowClass ~= -1 then
		local mask = allowClass
		if mask < 0 then
			mask = (mask >= -65536) and (65536 + mask) or (4294967296 + mask)
		end
		if mask > 0 and not hasBit(mask, classID - 1) then
			return false
		end
	end
	if equipLoc == "INVTYPE_WEAPONOFFHAND" then
		if not CONST.DUAL_WIELD_CLASSES[cf] then
			return false
		end
	elseif slotFilter == 17 and equipLoc == "INVTYPE_WEAPON" then
		if not CONST.DUAL_WIELD_CLASSES[cf] then
			return false
		end
	end
	if cid == 4 and sub then
		if equipLoc == "INVTYPE_CLOAK" then
			return (sub == 0 or sub == 1 or sub == 5)
		end
		if sub == 0 or sub == 1 then
			return true
		elseif sub == 5 then
			return false
		else
			local allowed = CONST.ARMOR_SUB_CLASSES[sub]
			if allowed then
				return allowed[cf] == true
			end
		end
	elseif cid == 2 and sub then
		local allowed = CONST.CLASS_WEAPON_SUBS[cf]
		if allowed and not allowed[sub] then
			return false
		end
	end
	return true
end

local function isClassAbleResolved(recOrRow, cf, classID, slotFilter)
	if type(recOrRow) ~= "table" then
		return false
	end
	if not cf or not classID then
		return true
	end
	local cid = recOrRow.classID
	if cid == nil then cid = recOrRow.cid end
	local sub = recOrRow.subClassID
	if sub == nil then sub = recOrRow.sub end
	return isAttrsClassAble(cf, classID, recOrRow.allowClass, cid, sub, recOrRow.equipLoc, slotFilter)
end

function ArmoryEngine.IsClassAble(recOrRow, classFile, slotFilter)
	if not readable(recOrRow) or type(recOrRow) ~= "table" then
		return false
	end
	if not readable(classFile) or type(classFile) ~= "string" or classFile == "" then
		return true
	end
	local cf = string_upper(classFile)
	local classID = CONST.CLASS_FILE_TO_ID[cf]
	if not classID then
		return true
	end
	return isClassAbleResolved(recOrRow, cf, classID, slotFilter)
end

local function isWearableNowResolved(recOrRow, playerLv, cf, classID, profRanks, slotFilter, wornItemIDs, ownedItemIDs)
	if not isClassAbleResolved(recOrRow, cf, classID, slotFilter) then
		return false
	end
	local iid = recOrRow.itemID or recOrRow.id
	local isWornOrOwned = (wornItemIDs and iid and wornItemIDs[iid] == true)
		or (ownedItemIDs and iid and ownedItemIDs[iid] == true)
	if playerLv then
		local explicitReq = recOrRow.reqLv
		if type(explicitReq) == "number" and explicitReq > 0 then
			if explicitReq > playerLv then
				return false
			end
		elseif not isWornOrOwned then
			if effectiveReqLevel(recOrRow) > playerLv then
				return false
			end
		end
	end
	if cf and playerLv then
		local cid = recOrRow.classID
		if cid == nil then cid = recOrRow.cid end
		local sub = recOrRow.subClassID
		if sub == nil then sub = recOrRow.sub end
		if cid == 4 and type(sub) == "number" then
			if sub == 3 and (cf == "HUNTER" or cf == "SHAMAN") and playerLv < 40 then
				return false
			elseif sub == 4 and (cf == "WARRIOR" or cf == "PALADIN") and playerLv < 40 then
				return false
			end
		end
		local equipLoc = recOrRow.equipLoc
		if equipLoc == "INVTYPE_WEAPONOFFHAND" or (slotFilter == 17 and equipLoc == "INVTYPE_WEAPON") then
			local dwReq = CONST.DUAL_WIELD_REQ_LV[cf]
			if dwReq and playerLv < dwReq then
				return false
			end
		end
	end
	-- Enforce equippable profession skill requirements (e.g. Engineering goggles 10504, 280310)
	local rawReqSL = recOrRow.itemProfSkill
	if rawReqSL == nil and recOrRow.kind == nil then
		rawReqSL = recOrRow.profSkill
	end
	local reqSkillLine = (type(rawReqSL) == "number" and rawReqSL > 0) and math_floor(rawReqSL) or 0
	local reqSkillRank = (type(recOrRow.profReq) == "number" and recOrRow.profReq > 0) and math_floor(recOrRow.profReq) or 0
	if reqSkillLine > 0 then
		local needRank = (reqSkillRank > 0) and reqSkillRank or 1
		local curRank = lookupProfRank(profRanks, reqSkillLine, nil)
		if curRank < needRank then
			return false
		end
	end
	-- Exclude BoP profession-crafted items if player lacks that profession (unless worn/owned)
	if (recOrRow.isBoP == true or recOrRow.bop == true) and type(recOrRow.prof) == "string" and recOrRow.prof ~= "" then
		if not isWornOrOwned then
			local curRank = lookupProfRank(profRanks, nil, recOrRow.prof)
			if curRank <= 0 then
				return false
			end
		end
	end
	return true
end

function ArmoryEngine.IsWearableNow(recOrRow, playerLevel, classFile, playerProfs, slotFilter, wornItemIDs, ownedItemIDs)
	if not readable(recOrRow) or type(recOrRow) ~= "table" then
		return false
	end
	local pLv = finiteNumber(playerLevel) and math_floor(playerLevel) or nil
	local cf = nil
	local classID = nil
	if readable(classFile) and type(classFile) == "string" and classFile ~= "" then
		cf = string_upper(classFile)
		classID = CONST.CLASS_FILE_TO_ID[cf]
	end
	local profs = (readable(playerProfs) and type(playerProfs) == "table") and playerProfs or nil
	return isWearableNowResolved(recOrRow, pLv, cf, classID, profs, slotFilter, wornItemIDs, ownedItemIDs)
end

---------------------------------------------------------------------------------------------------
-- School Power Math
---------------------------------------------------------------------------------------------------

local function buildOtherSchoolsText(stats, excludeKey)
	if type(stats) ~= "table" then return "" end
	local parts = nil
	for i = 1, #CONST.SPELL_SCHOOL_ORDER do
		local entry = CONST.SPELL_SCHOOL_ORDER[i]
		if entry.key ~= excludeKey then
			local v = fastStat(stats, entry.key)
			if v > 0 then
				if not parts then parts = {} end
				parts[#parts + 1] = "+" .. tostring(fastRoundInt(v)) .. " " .. entry.label
			end
		end
	end
	return parts and table_concat(parts, ", ") or ""
end

local function computeSchoolPowerFast(stats, sk, equipLoc, subClassID, isOffHand)
	if CONST.SPELL_SCHOOL_SET[sk] then
		local basePower = stats.sp or 0
		local schoolPower = stats[sk] or 0
		local totalPower = basePower + schoolPower
		local otherMax = 0
		local v
		if sk ~= "shadow" then v = stats.shadow; if v and v > otherMax then otherMax = v end end
		if sk ~= "fire"   then v = stats.fire;   if v and v > otherMax then otherMax = v end end
		if sk ~= "frost"  then v = stats.frost;  if v and v > otherMax then otherMax = v end end
		if sk ~= "arcane" then v = stats.arcane; if v and v > otherMax then otherMax = v end end
		if sk ~= "nature" then v = stats.nature; if v and v > otherMax then otherMax = v end end
		if sk ~= "holy"   then v = stats.holy;   if v and v > otherMax then otherMax = v end end
		return totalPower, basePower, schoolPower, otherMax
	elseif sk == "healing" then
		local basePower = stats.sp or 0
		local schoolPower = stats.heal or 0
		local otherMax = math_max(
			stats.shadow or 0,
			stats.fire or 0,
			stats.frost or 0,
			stats.arcane or 0,
			stats.nature or 0,
			stats.holy or 0
		)
		return basePower + schoolPower, basePower, schoolPower, otherMax
	elseif sk == "melee" then
		local basePower = (stats.ap or 0) + (2 * (stats.str or 0)) + (stats.agi or 0)
		local allowDps = (subClassID ~= 19)
			and (equipLoc == nil or equipLoc == "" or CONST.MELEE_WEAPON_EQUIPLOCS[equipLoc] == true)
		local oh = (isOffHand == true) or (equipLoc == "INVTYPE_WEAPONOFFHAND")
		local dpsMult = oh and 7 or 14
		local schoolPower = allowDps and math_floor((stats.dps or 0) * dpsMult) or 0
		return basePower + schoolPower, basePower, schoolPower, 0
	elseif sk == "ranged" then
		local basePower = (stats.rap or 0) + (stats.ap or 0) + (2 * (stats.agi or 0))
		local allowDps = (subClassID ~= 19)
			and (equipLoc == nil or equipLoc == "" or CONST.RANGED_WEAPON_EQUIPLOCS[equipLoc] == true)
		local schoolPower = allowDps and math_floor((stats.dps or 0) * 14) or 0
		return basePower + schoolPower, basePower, schoolPower, 0
	elseif sk == "tank" then
		local basePower = (stats.sta or 0) * 10
		local schoolPower = ((stats.def or 0) * 3)
			+ ((stats.dodge or 0) * 2)
			+ ((stats.parry or 0) * 2)
			+ (stats.block or 0)
		return basePower + schoolPower, basePower, schoolPower, 0
	else
		local basePower = stats.sp or 0
		local schoolPower = math_max(
			stats.shadow or 0,
			stats.fire or 0,
			stats.frost or 0,
			stats.arcane or 0,
			stats.nature or 0,
			stats.holy or 0
		)
		return basePower, basePower, schoolPower, schoolPower
	end
end

function ArmoryEngine.ComputeSchoolPowerValues(stats, schoolKey, equipLoc, subClassID, isOffHand)
	stats = (readable(stats) and type(stats) == "table") and stats or EMPTY_TABLE
	local sk = (readable(schoolKey) and type(schoolKey) == "string" and schoolKey ~= "") and schoolKey or "all_sp"
	if CONST.SPELL_SCHOOL_SET[sk] then
		local basePower = fastStat(stats, "sp")
		local schoolPower = fastStat(stats, sk)
		local totalPower = basePower + schoolPower
		local otherMax = 0
		if sk ~= "shadow" then local v = fastStat(stats, "shadow"); if v > otherMax then otherMax = v end end
		if sk ~= "fire"   then local v = fastStat(stats, "fire");   if v > otherMax then otherMax = v end end
		if sk ~= "frost"  then local v = fastStat(stats, "frost");  if v > otherMax then otherMax = v end end
		if sk ~= "arcane" then local v = fastStat(stats, "arcane"); if v > otherMax then otherMax = v end end
		if sk ~= "nature" then local v = fastStat(stats, "nature"); if v > otherMax then otherMax = v end end
		if sk ~= "holy"   then local v = fastStat(stats, "holy");   if v > otherMax then otherMax = v end end
		return totalPower, basePower, schoolPower, otherMax
	end
	return computeSchoolPowerFast(stats, sk, equipLoc, subClassID, isOffHand)
end

function ArmoryEngine.ComputeSchoolPower(stats, schoolKey, equipLoc, subClassID, isOffHand)
	stats = (readable(stats) and type(stats) == "table") and stats or EMPTY_TABLE
	local sk = (readable(schoolKey) and type(schoolKey) == "string" and schoolKey ~= "") and schoolKey or "all_sp"

	local totalPower, basePower, schoolPower, otherMax =
		ArmoryEngine.ComputeSchoolPowerValues(stats, sk, equipLoc, subClassID, isOffHand)
	local otherSchoolsText = ""
	local baseUnit = "SP"
	local schoolUnit = "Max School"

	if CONST.SPELL_SCHOOL_SET[sk] then
		local meta = ArmoryEngine.SCHOOL_BY_KEY[sk]
		if otherMax > 0 then
			otherSchoolsText = buildOtherSchoolsText(stats, sk)
		end
		schoolUnit = (meta and meta.label) or sk
	elseif sk == "healing" then
		if otherMax > 0 then
			otherSchoolsText = buildOtherSchoolsText(stats, nil)
		end
		schoolUnit = "Heal"
	elseif sk == "melee" or sk == "ranged" then
		baseUnit = "base"
		schoolUnit = "DPS"
	elseif sk == "tank" then
		baseUnit = "Sta"
		schoolUnit = "Def/Avd"
	elseif otherMax > 0 then
		otherSchoolsText = buildOtherSchoolsText(stats, nil)
	end

	return {
		basePower = basePower,
		schoolPower = schoolPower,
		totalPower = totalPower,
		otherMax = otherMax,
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
			if type(v) == "number" and v == v and v ~= 0 and v ~= math_huge and v ~= -math_huge then
				out[k] = v
			end
		end
	end
	return out
end

local function addStatsInPlace(dst, add)
	if type(add) ~= "table" then return dst end
	for k, v in pairs(add) do
		if type(v) == "number" and v == v and v ~= 0 and v ~= math_huge and v ~= -math_huge then
			dst[k] = (dst[k] or 0) + v
		end
	end
	return dst
end

local function makeVariantKey(itemID, itemLevel, suffixID)
	local ilvl = tonumber(itemLevel) or 0
	local sfx = tonumber(suffixID) or 0
	if ilvl == 0 and sfx == 0 then
		return tostring(itemID)
	end
	local dbMod = ns.ArmoryDB
	if dbMod and type(dbMod.MakeKey) == "function" then
		local k = dbMod.MakeKey(itemID, ilvl, sfx)
		if type(k) == "string" and k ~= "" then
			return k
		end
	end
	return tostring(itemID) .. ":" .. tostring(ilvl) .. ":" .. tostring(sfx)
end

-- Lazily initialized hidden scan tooltip for unknown/custom item fallback only.
local scanTooltip = nil
local fallbackStatCache = {}
local fallbackCacheCount = 0
local tooltipMissCache = {}
local tooltipMissCount = 0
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

local function isItemDataCached(itemID)
	local cItem = readable(_G.C_Item) and type(_G.C_Item) == "table" and _G.C_Item or nil
	if cItem and type(cItem.IsItemDataCachedByID) == "function" then
		local ok, cached = pcall(cItem.IsItemDataCachedByID, itemID)
		return ok and readable(cached) and cached == true
	end
	return true
end

local function parseGetItemStatsAPI(cleanLink)
	local cItem = readable(_G.C_Item) and type(_G.C_Item) == "table" and _G.C_Item or nil
	local fn = (cItem and cItem.GetItemStats) or _G.GetItemStats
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
	setMax("expertise", raw.ITEM_MOD_EXPERTISE_RATING_SHORT or raw.ITEM_MOD_EXPERTISE_RATING)
	setMax("mp5", raw.ITEM_MOD_POWER_REGEN0_SHORT or raw.ITEM_MOD_MANA_REGENERATION_SHORT)
	setMax("spPen", raw.ITEM_MOD_SPELL_PENETRATION_SHORT)

	-- Spell power & healing: avoid double counting SPELL_POWER + SPELL_DAMAGE_DONE
	local spPower = finiteNumber(raw.ITEM_MOD_SPELL_POWER_SHORT or raw.ITEM_MOD_SPELL_POWER) or 0
	local spDmg = finiteNumber(raw.ITEM_MOD_SPELL_DAMAGE_DONE_SHORT or raw.ITEM_MOD_SPELL_DAMAGE_DONE) or 0
	local spHeal = finiteNumber(raw.ITEM_MOD_SPELL_HEALING_DONE_SHORT or raw.ITEM_MOD_SPELL_HEALING_DONE) or 0
	local effSP = math_max(spPower, spDmg)
	if effSP > 0 then
		setMax("sp", effSP)
	end
	if spHeal > effSP then
		setMax("heal", spHeal - effSP)
	end

	setMax("shadow", raw.ITEM_MOD_SHADOW_DAMAGE_DONE_SHORT or raw.ITEM_MOD_SHADOW_DAMAGE_DONE)
	setMax("fire",   raw.ITEM_MOD_FIRE_DAMAGE_DONE_SHORT or raw.ITEM_MOD_FIRE_DAMAGE_DONE)
	setMax("frost",  raw.ITEM_MOD_FROST_DAMAGE_DONE_SHORT or raw.ITEM_MOD_FROST_DAMAGE_DONE)
	setMax("arcane", raw.ITEM_MOD_ARCANE_DAMAGE_DONE_SHORT or raw.ITEM_MOD_ARCANE_DAMAGE_DONE)
	setMax("nature", raw.ITEM_MOD_NATURE_DAMAGE_DONE_SHORT or raw.ITEM_MOD_NATURE_DAMAGE_DONE)
	setMax("holy",   raw.ITEM_MOD_HOLY_DAMAGE_DONE_SHORT or raw.ITEM_MOD_HOLY_DAMAGE_DONE)

	-- Combat ratings: prefer combined rating over specific to prevent double counting
	local hitComb = finiteNumber(raw.ITEM_MOD_HIT_RATING_SHORT or raw.ITEM_MOD_HIT_RATING) or 0
	local hitSpec = math_max(
		finiteNumber(raw.ITEM_MOD_HIT_SPELL_RATING_SHORT or raw.ITEM_MOD_HIT_SPELL_RATING) or 0,
		finiteNumber(raw.ITEM_MOD_HIT_MELEE_RATING_SHORT or raw.ITEM_MOD_HIT_MELEE_RATING) or 0,
		finiteNumber(raw.ITEM_MOD_HIT_RANGED_RATING_SHORT or raw.ITEM_MOD_HIT_RANGED_RATING) or 0
	)
	if math_max(hitComb, hitSpec) > 0 then setMax("hit", math_max(hitComb, hitSpec)) end

	local critComb = finiteNumber(raw.ITEM_MOD_CRIT_RATING_SHORT or raw.ITEM_MOD_CRIT_RATING) or 0
	local critSpec = math_max(
		finiteNumber(raw.ITEM_MOD_CRIT_SPELL_RATING_SHORT or raw.ITEM_MOD_CRIT_SPELL_RATING) or 0,
		finiteNumber(raw.ITEM_MOD_CRIT_MELEE_RATING_SHORT or raw.ITEM_MOD_CRIT_MELEE_RATING) or 0,
		finiteNumber(raw.ITEM_MOD_CRIT_RANGED_RATING_SHORT or raw.ITEM_MOD_CRIT_RANGED_RATING) or 0
	)
	if math_max(critComb, critSpec) > 0 then setMax("crit", math_max(critComb, critSpec)) end

	local hasteComb = finiteNumber(raw.ITEM_MOD_HASTE_RATING_SHORT or raw.ITEM_MOD_HASTE_RATING) or 0
	local hasteSpec = math_max(
		finiteNumber(raw.ITEM_MOD_HASTE_SPELL_RATING_SHORT or raw.ITEM_MOD_HASTE_SPELL_RATING) or 0,
		finiteNumber(raw.ITEM_MOD_HASTE_MELEE_RATING_SHORT or raw.ITEM_MOD_HASTE_MELEE_RATING) or 0,
		finiteNumber(raw.ITEM_MOD_HASTE_RANGED_RATING_SHORT or raw.ITEM_MOD_HASTE_RANGED_RATING) or 0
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

	-- All Stats ("+4 All Stats", "All Stats +4")
	n = tonumber(string_match(lo, "^%+(%d+)%s+all%s+stats$"))
		or tonumber(string_match(lo, "^all%s+stats%s+%+(%d+)$"))
	if n then
		out.str = (out.str or 0) + n
		out.agi = (out.agi or 0) + n
		out.sta = (out.sta or 0) + n
		out.int = (out.int or 0) + n
		out.spi = (out.spi or 0) + n
		return
	end

	-- Primary stats ("+10 Intellect", "Intellect +10", "+12 Stamina", etc.)
	n = tonumber(string_match(lo, "^%+(%d+)%s+intellect$"))
		or tonumber(string_match(lo, "^intellect%s+%+(%d+)$"))
	if n then out.int = (out.int or 0) + n; return end
	n = tonumber(string_match(lo, "^%+(%d+)%s+stamina$"))
		or tonumber(string_match(lo, "^stamina%s+%+(%d+)$"))
	if n then out.sta = (out.sta or 0) + n; return end
	n = tonumber(string_match(lo, "^%+(%d+)%s+spirit$"))
		or tonumber(string_match(lo, "^spirit%s+%+(%d+)$"))
	if n then out.spi = (out.spi or 0) + n; return end
	n = tonumber(string_match(lo, "^%+(%d+)%s+strength$"))
		or tonumber(string_match(lo, "^strength%s+%+(%d+)$"))
	if n then out.str = (out.str or 0) + n; return end
	n = tonumber(string_match(lo, "^%+(%d+)%s+agility$"))
		or tonumber(string_match(lo, "^agility%s+%+(%d+)$"))
	if n then out.agi = (out.agi or 0) + n; return end

	-- Armor, Weapon DPS & Weapon Damage / Scope enchants
	n = tonumber(string_match(lo, "^(%d+)%s+armor$"))
	if n then out.armor = math_max(out.armor or 0, n); return end
	n = tonumber(string_match(lo, "^%+(%d+)%s+armor$"))
		or tonumber(string_match(lo, "^armor%s+%+(%d+)$"))
	if n then out.armor = (out.armor or 0) + n; return end
	n = tonumber(string_match(lo, "%((%d+%.?%d*)%s+damage per second%)"))
	if n then out.dps = math_max(out.dps or 0, n); return end
	n = tonumber(string_match(lo, "^%+(%d+)%s+weapon%s+damage$"))
		or tonumber(string_match(lo, "^weapon%s+damage%s+%+(%d+)$"))
		or tonumber(string_match(lo, "^scope%s*%(%+(%d+)%s+damage%)$"))
	if n then out.dps = (out.dps or 0) + (n * 0.4); return end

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
			or tonumber(string_match(lo, "^%+(%d+)%s+spell damage$"))
			or tonumber(string_match(lo, "^%+(%d+)%s+spell damage and healing$"))
			or tonumber(string_match(lo, "^spell power%s+%+(%d+)$"))
			or tonumber(string_match(lo, "^spell damage%s+%+(%d+)$"))
			or tonumber(string_match(lo, "^healing and spell damage%s+%+(%d+)$"))
			or tonumber(string_match(lo, "^%+(%d+)%s+damage spells$"))
			or tonumber(string_match(lo, "^damage spells%s+%+(%d+)$"))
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
		or tonumber(string_match(lo, "^%+(%d+)%s+healing$"))
		or tonumber(string_match(lo, "^healing spells%s+%+(%d+)$"))
		or tonumber(string_match(lo, "^healing%s+%+(%d+)$"))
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
	if not schoolName then
		schoolVal, schoolName = string_match(lo, "^%+(%d+)%s+(%a+)%s+power$")
	end
	if not schoolName then
		schoolName, schoolVal = string_match(lo, "^(%a+)%s+spell damage%s+%+(%d+)$")
	end
	if not schoolName then
		schoolName, schoolVal = string_match(lo, "^(%a+)%s+damage%s+%+(%d+)$")
	end
	if not schoolName then
		schoolName, schoolVal = string_match(lo, "^(%a+)%s+power%s+%+(%d+)$")
	end
	if schoolName and schoolVal and CONST.SPELL_SCHOOL_SET[schoolName] then
		out[schoolName] = (out[schoolName] or 0) + (tonumber(schoolVal) or 0)
		return
	end

	-- Attack Power & Ranged Attack Power
	n = tonumber(string_match(lo, "increases ranged attack power by (%d+)"))
		or tonumber(string_match(lo, "^%+(%d+)%s+ranged attack power$"))
		or tonumber(string_match(lo, "^ranged attack power%s+%+(%d+)$"))
	if n then out.rap = (out.rap or 0) + n; return end
	n = tonumber(string_match(lo, "increases attack power by (%d+)"))
		or tonumber(string_match(lo, "^%+(%d+)%s+attack power$"))
		or tonumber(string_match(lo, "^attack power%s+%+(%d+)$"))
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
	n = tonumber(string_match(lo, "chance to hit.*by (%d+%.?%d*)%%"))
		or tonumber(string_match(lo, "^%+(%d+%.?%d*)%%%s+hit$"))
		or tonumber(string_match(lo, "^%+(%d+%.?%d*)%%%s+spell hit$"))
		or tonumber(string_match(lo, "^hit%s+%+(%d+%.?%d*)%%$"))
		or tonumber(string_match(lo, "^spell hit%s+%+(%d+%.?%d*)%%$"))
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
	n = tonumber(string_match(lo, "critical strike.*by (%d+%.?%d*)%%"))
		or tonumber(string_match(lo, "^%+(%d+%.?%d*)%%%s+critical strike$"))
		or tonumber(string_match(lo, "^%+(%d+%.?%d*)%%%s+spell critical strike$"))
		or tonumber(string_match(lo, "^%+(%d+%.?%d*)%%%s+crit$"))
		or tonumber(string_match(lo, "^crit%s+%+(%d+%.?%d*)%%$"))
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
	n = tonumber(string_match(lo, "haste.*by (%d+%.?%d*)%%"))
		or tonumber(string_match(lo, "^%+(%d+%.?%d*)%%%s+haste$"))
		or tonumber(string_match(lo, "^haste%s+%+(%d+%.?%d*)%%$"))
		or tonumber(string_match(lo, "^attack speed%s+%+(%d+%.?%d*)%%$"))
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
		or tonumber(string_match(lo, "^%+(%d+)%s+defense$"))
		or tonumber(string_match(lo, "^defense%s+%+(%d+)$"))
	if n then out.def = (out.def or 0) + n; return end
	n = tonumber(string_match(lo, "dodge rating by (%d+)"))
	if n then out.dodge = (out.dodge or 0) + n; return end
	n = tonumber(string_match(lo, "chance to dodge.*by (%d+%.?%d*)%%"))
		or tonumber(string_match(lo, "^%+(%d+%.?%d*)%%%s+dodge$"))
		or tonumber(string_match(lo, "^dodge%s+%+(%d+%.?%d*)%%$"))
	if n then out.dodge = (out.dodge or 0) + (n * divs.dodge); return end
	n = tonumber(string_match(lo, "parry rating by (%d+)"))
	if n then out.parry = (out.parry or 0) + n; return end
	n = tonumber(string_match(lo, "chance to parry.*by (%d+%.?%d*)%%"))
	if n then out.parry = (out.parry or 0) + (n * divs.parry); return end
	n = tonumber(string_match(lo, "block rating by (%d+)"))
	if n then out.block = (out.block or 0) + n; return end
	n = tonumber(string_match(lo, "chance to block.*by (%d+%.?%d*)%%"))
	if n then out.block = (out.block or 0) + (n * divs.block); return end

	-- MP5, Expertise & Spell Penetration
	n = tonumber(string_match(lo, "expertise rating by (%d+)"))
		or tonumber(string_match(lo, "^%+(%d+)%s+expertise rating$"))
	if n then out.expertise = (out.expertise or 0) + n; return end
	n = tonumber(string_match(lo, "restores (%d+) mana per 5 sec"))
	if n then out.mp5 = (out.mp5 or 0) + n; return end
	n = tonumber(string_match(lo, "magical resistances of your spell targets by (%d+)"))
		or tonumber(string_match(lo, "spell penetration by (%d+)"))
	if n then out.spPen = (out.spPen or 0) + n; return end
end

local function parseScanTooltip(cleanLink)
	local tip = (readable(_G.MerchantMasterArmoryScanTooltip) and type(_G.MerchantMasterArmoryScanTooltip) == "table"
		and type(_G.MerchantMasterArmoryScanTooltip.SetHyperlink) == "function")
		and _G.MerchantMasterArmoryScanTooltip or getScanTooltip()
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

local function parseEnchantGreenSegment(seg, out, flags)
	local trimmed = string_gsub(seg, "^%s+", "")
	trimmed = string_gsub(trimmed, "%s+$", "")
	if trimmed == "" then return end
	local before = {}
	for k, v in pairs(out) do before[k] = v end
	parseTooltipLine(trimmed, out, flags)
	local changed = false
	for k, v in pairs(out) do
		if before[k] ~= v then
			changed = true
			break
		end
	end
	if not changed then
		local lo = string_lower(trimmed)
		if string_find(lo, " and ", 1, true)
			and not string_find(lo, "damage and healing", 1, true)
			and not string_find(lo, "healing and spell damage", 1, true) then
			local startPos = 1
			while true do
				local a, b = string_find(lo, " and ", startPos, true)
				local part = a and string_sub(trimmed, startPos, a - 1) or string_sub(trimmed, startPos)
				part = string_gsub(part, "^%s+", "")
				part = string_gsub(part, "%s+$", "")
				if part ~= "" then
					parseTooltipLine(part, out, flags)
				end
				if not a then break end
				startPos = b + 1
			end
		end
	end
end

local function scanInventoryEnchantTooltip(slotID)
	if not finiteNumber(slotID) or slotID <= 0 then
		return nil, nil
	end
	local tip = (readable(_G.MerchantMasterArmoryScanTooltip) and type(_G.MerchantMasterArmoryScanTooltip) == "table"
		and type(_G.MerchantMasterArmoryScanTooltip.SetInventoryItem) == "function")
		and _G.MerchantMasterArmoryScanTooltip or getScanTooltip()
	if not tip or type(tip.SetInventoryItem) ~= "function" then
		return nil, nil
	end
	if type(tip.SetOwner) == "function" then
		pcall(tip.SetOwner, tip, _G.WorldFrame or _G.UIParent, "ANCHOR_NONE")
	end
	if type(tip.ClearLines) == "function" then
		pcall(tip.ClearLines, tip)
	end
	local okSet = pcall(tip.SetInventoryItem, tip, "player", slotID)
	if not okSet then
		return nil, nil
	end
	local okNum, numLines = pcall(tip.NumLines, tip)
	if not okNum or not finiteNumber(numLines) or numLines < 2 then
		return nil, nil
	end

	local tipName = "MerchantMasterArmoryScanTooltip"
	if type(tip.GetName) == "function" then
		local okN, tn = pcall(tip.GetName, tip)
		if okN and readable(tn) and type(tn) == "string" and tn ~= "" then
			tipName = tn
		end
	end

	local out = {}
	local flags = {}
	local enchantText = nil

	for i = 2, numLines do
		local leftObj = _G[tipName .. "TextLeft" .. tostring(i)]
		if leftObj and type(leftObj.GetText) == "function" and type(leftObj.GetTextColor) == "function" then
			local okT, text = pcall(leftObj.GetText, leftObj)
			local okC, r, g, b = pcall(leftObj.GetTextColor, leftObj)
			if okT and okC and readable(text) and type(text) == "string" and text ~= ""
				and finiteNumber(r, true) and finiteNumber(g, true) and finiteNumber(b, true)
				and r < 0.25 and g > 0.85 and b < 0.25 then
				local lo = string_lower(text)
				local isNonEnchant = (string_find(lo, "^equip:") ~= nil)
					or (string_find(lo, "^use:") ~= nil)
					or (string_find(lo, "^chance on hit:") ~= nil)
					or (string_find(lo, "^set:") ~= nil)
					or (string_find(lo, "^%(") ~= nil)
					or (string_find(lo, "%(%d+%s+min%)") ~= nil)
					or (string_find(lo, "%(%d+%s+sec%)") ~= nil)
					or (string_find(lo, "%(%d+%s+hour") ~= nil)
				if not isNonEnchant then
					local hadAnyBefore = (next(out) ~= nil)
					if string_find(text, "[/,]") then
						local pos = 1
						local segStart = 1
						while true do
							local sPos = string_find(text, "[/,]", pos)
							if sPos and string_sub(text, sPos, sPos) == ","
								and sPos > 1 and sPos < #text
								and string_find(string_sub(text, sPos - 1, sPos - 1), "%d")
								and string_find(string_sub(text, sPos + 1, sPos + 1), "%d") then
								pos = sPos + 1
							else
								local seg = sPos and string_sub(text, segStart, sPos - 1) or string_sub(text, segStart)
								parseEnchantGreenSegment(seg, out, flags)
								if not sPos then break end
								pos = sPos + 1
								segStart = pos
							end
						end
					else
						parseEnchantGreenSegment(text, out, flags)
					end
					if not enchantText and (next(out) ~= nil or not hadAnyBefore) then
						enchantText = text
					end
				end
			end
		end
	end

	if next(out) == nil then
		return nil, enchantText
	end
	return out, enchantText
end

local function refineDynItemStats(id, rec, baseStats)
	if not rec then
		return baseStats, false
	end
	local df = rec.dynFlags
	if type(df) ~= "number" or df <= 0 then
		return baseStats, false
	end
	if not id or not isItemDataCached(id) then
		return baseStats, false
	end
	local apiStats = parseGetItemStatsAPI("item:" .. tostring(id))
	if type(apiStats) ~= "table" then
		return baseStats, false
	end
	if df == 3 then
		-- Classic Era fallback item: live Forever C_Item.GetItemStats is authoritative
		local out = cloneStats(apiStats)
		if type(baseStats) == "table" then
			if (out.wandDps or 0) <= 0 and (baseStats.wandDps or 0) > 0 then
				out.wandDps = baseStats.wandDps
			end
			if (out.dps or 0) <= 0 and (baseStats.dps or 0) > 0 then
				out.dps = baseStats.dps
			end
			if (out.undeadSp or 0) <= 0 and (baseStats.undeadSp or 0) > 0 then
				out.undeadSp = baseStats.undeadSp
			end
			if (out.undeadAp or 0) <= 0 and (baseStats.undeadAp or 0) > 0 then
				out.undeadAp = baseStats.undeadAp
			end
			local hasSpellOrSchool = ((out.sp or 0) > 0) or ((out.heal or 0) > 0)
				or ((out.shadow or 0) > 0) or ((out.fire or 0) > 0) or ((out.frost or 0) > 0)
				or ((out.arcane or 0) > 0) or ((out.nature or 0) > 0) or ((out.holy or 0) > 0)
			if not hasSpellOrSchool then
				for _, sk in ipairs({ "shadow", "fire", "frost", "arcane", "nature", "holy" }) do
					if (baseStats[sk] or 0) > 0 then
						out[sk] = baseStats[sk]
					end
				end
			end
		end
		return out, true
	end
	local out = cloneStats(baseStats)
	local hasLiveSpell = ((apiStats.sp or 0) > 0) or ((apiStats.heal or 0) > 0)
	if hasLiveSpell then
		out.sp = apiStats.sp
		out.heal = apiStats.heal
	end
	for k, v in pairs(apiStats) do
		if k ~= "sp" and k ~= "heal" then
			out[k] = math_max(out[k] or 0, v)
		end
	end
	return out, true
end

local function parseItemStatsDirect(link, itemID, suffixID, overrideIlvl, allowTooltip)
	if not readable(link) then link = nil end
	local id = (type(itemID) == "number" and itemID > 0) and math_floor(itemID) or nil
	local sfx = (type(suffixID) == "number" and suffixID == suffixID) and math_floor(suffixID) or nil
	local ilvl = (type(overrideIlvl) == "number" and overrideIlvl >= 0) and math_floor(overrideIlvl) or nil

	local dataMod = ns.ArmoryData
	if dataMod and type(dataMod.EnsureLoaded) == "function" and (not dataMod.IsLoaded or not dataMod.IsLoaded()) then
		pcall(dataMod.EnsureLoaded)
	end

	if type(link) == "string" then
		if not id then
			id = ArmoryEngine.ExtractItemIDFromLink(link)
		end
		if dataMod and type(dataMod.ResolveSuffixFromLink) == "function" and (sfx == nil or ilvl == nil) then
			local okRes, resID, resIlvl, resSfx = pcall(dataMod.ResolveSuffixFromLink, link)
			if okRes then
				if not id and finiteNumber(resID) then id = math_floor(resID) end
				if (ilvl == nil or ilvl == 0) and finiteNumber(resIlvl) and resIlvl > 0 then ilvl = math_floor(resIlvl) end
				if sfx == nil and finiteNumber(resSfx, true) then sfx = math_floor(resSfx) end
			end
		end
	end

	-- Fast path: pre-baked WoW Forever DB2 stats (zero clones when sfx == 0; zero tooltips in bulk)
	local rec = (dataMod and type(dataMod.GetItem) == "function" and id) and dataMod.GetItem(id) or nil
	local baseFallbackStats = nil
	if type(rec) == "table" then
		local baseStats, didDyn = refineDynItemStats(id, rec, rec.stats)
		local hasSfx = (sfx ~= nil and sfx ~= 0)
		if not hasSfx then
			return baseStats or EMPTY_TABLE, rec
		end
		local stats = didDyn and baseStats or cloneStats(baseStats)
		local suffixApplied = true
		if type(dataMod.GetSuffixStats) == "function" then
			local sfxStats = dataMod.GetSuffixStats(id, sfx, ilvl or rec.ilvl)
			if type(sfxStats) == "table" then
				addStatsInPlace(stats, sfxStats)
			else
				suffixApplied = false
			end
		else
			suffixApplied = false
		end
		if suffixApplied or type(link) ~= "string" or allowTooltip == false then
			return stats, rec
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
		return baseFallbackStats or EMPTY_TABLE, rec
	end

	local cached = fallbackStatCache[cleanLink]
	if cached then
		local cStats = cloneStats(cached.stats)
		if baseFallbackStats then
			for k, v in pairs(baseFallbackStats) do
				cStats[k] = math_max(cStats[k] or 0, v)
			end
		end
		return cStats, rec
	end

	local canUseAPI = (id == nil or isItemDataCached(id))
	local apiStats = canUseAPI and parseGetItemStatsAPI(cleanLink) or nil
	local tipStats, isRetrieving = nil, false
	if allowTooltip ~= false and not tooltipMissCache[cleanLink] then
		tipStats, isRetrieving = parseScanTooltip(cleanLink)
	end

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

	-- Never cache nil/retrieving tooltip data; negative-cache only valid loaded empty tooltips
	if not isRetrieving then
		if hasAny then
			if fallbackCacheCount >= MAX_FALLBACK_CACHE then
				fallbackStatCache = {}
				fallbackCacheCount = 0
			end
			fallbackStatCache[cleanLink] = { stats = cloneStats(merged) }
			fallbackCacheCount = fallbackCacheCount + 1
		elseif allowTooltip ~= false and tipStats ~= nil then
			if tooltipMissCount >= MAX_FALLBACK_CACHE then
				tooltipMissCache = {}
				tooltipMissCount = 0
			end
			tooltipMissCache[cleanLink] = true
			tooltipMissCount = tooltipMissCount + 1
		end
	end

	-- Preserve static DB2 base stats when an unresolved negative-suffix tooltip is empty/uncached
	if baseFallbackStats then
		for k, v in pairs(baseFallbackStats) do
			merged[k] = math_max(merged[k] or 0, v)
		end
	end

	return merged, rec
end

function ArmoryEngine.ParseItemStats(link, itemID, suffixID, overrideIlvl, allowTooltip)
	local stats = parseItemStatsDirect(link, itemID, suffixID, overrideIlvl, allowTooltip)
	return {
		stats = stats,
		spellPen = stats.spPen or 0,
		armor = stats.armor or 0,
		dps = stats.dps or 0,
	}
end

---------------------------------------------------------------------------------------------------
-- Substats Formatter & Lazy Row Accessors
---------------------------------------------------------------------------------------------------

local function fmtPct(v)
	local r = round1(v)
	if r == math_floor(r) then
		return tostring(math_floor(r)) .. "%"
	end
	return string_format("%.1f%%", r)
end

local function fmtDec1(v)
	local r = round1(v)
	if r == math_floor(r) then
		return tostring(math_floor(r))
	end
	return string_format("%.1f", r)
end

local function formatSubstats(stats, row)
	local hasStats = (type(stats) == "table")
	local parts = {}

	if row and finiteNumber(row.wandDps) and row.wandDps > 0 then
		parts[#parts + 1] = fmtDec1(row.wandDps) .. " Wand DPS"
	elseif hasStats and statNum(stats, "wandDps") > 0 then
		parts[#parts + 1] = fmtDec1(statNum(stats, "wandDps")) .. " Wand DPS"
	end

	if hasStats then
		local divs = ArmoryEngine.COMBAT_RATING_DIVISORS
		local hit = statNum(stats, "hit")
		if hit > 0 then parts[#parts + 1] = fmtPct(hit / divs.hit) .. " Hit" end
		local crit = statNum(stats, "crit")
		if crit > 0 then parts[#parts + 1] = fmtPct(crit / divs.crit) .. " Crit" end
		local haste = statNum(stats, "haste")
		if haste > 0 then parts[#parts + 1] = fmtPct(haste / divs.haste) .. " Haste" end
		local expVal = math_max(statNum(stats, "expertise"), statNum(stats, "exp"))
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
		local hp5Val = statNum(stats, "hp5")
		if hp5Val > 0 then parts[#parts + 1] = "+" .. tostring(roundInt(hp5Val)) .. " HP5" end
		local penVal = statNum(stats, "spPen")
		if penVal > 0 then parts[#parts + 1] = "+" .. tostring(roundInt(penVal)) .. " Pen" end
		local uSp = statNum(stats, "undeadSp")
		if uSp > 0 then parts[#parts + 1] = "+" .. tostring(roundInt(uSp)) .. " Undead SP" end
		local uAp = statNum(stats, "undeadAp")
		if uAp > 0 then parts[#parts + 1] = "+" .. tostring(roundInt(uAp)) .. " Undead AP" end
		local defVal = statNum(stats, "def")
		if defVal > 0 then parts[#parts + 1] = "+" .. tostring(roundInt(defVal)) .. " Def" end
		local dodgeVal = statNum(stats, "dodge")
		if dodgeVal > 0 then parts[#parts + 1] = fmtPct(dodgeVal / divs.dodge) .. " Dodge" end
		local parryVal = statNum(stats, "parry")
		if parryVal > 0 then parts[#parts + 1] = fmtPct(parryVal / divs.parry) .. " Parry" end
		local blockVal = statNum(stats, "block")
		if blockVal > 0 then parts[#parts + 1] = fmtPct(blockVal / divs.block) .. " Block" end
		local fireRes = statNum(stats, "fireRes")
		if fireRes > 0 then parts[#parts + 1] = "+" .. tostring(roundInt(fireRes)) .. " Fire Res" end
		local frostRes = statNum(stats, "frostRes")
		if frostRes > 0 then parts[#parts + 1] = "+" .. tostring(roundInt(frostRes)) .. " Frost Res" end
		local shadowRes = statNum(stats, "shadowRes")
		if shadowRes > 0 then parts[#parts + 1] = "+" .. tostring(roundInt(shadowRes)) .. " Shadow Res" end
		local natureRes = statNum(stats, "natureRes")
		if natureRes > 0 then parts[#parts + 1] = "+" .. tostring(roundInt(natureRes)) .. " Nature Res" end
		local arcaneRes = statNum(stats, "arcaneRes")
		if arcaneRes > 0 then parts[#parts + 1] = "+" .. tostring(roundInt(arcaneRes)) .. " Arcane Res" end
	end

	if #parts == 0 and row and type(row.useText) == "string" and row.useText ~= "" then
		parts[#parts + 1] = row.useText
	end

	return table_concat(parts, ", ")
end

function ArmoryEngine.GetRowSubstats(row)
	if type(row) ~= "table" then return "" end
	if row.substatsText ~= nil then
		return row.substatsText
	end
	local txt = formatSubstats(row.stats, row)
	row.substatsText = txt
	return txt
end

function ArmoryEngine.GetRowOtherSchools(row)
	if type(row) ~= "table" then return "" end
	if row.otherSchoolsText ~= nil then
		return row.otherSchoolsText
	end
	if row.otherMax ~= nil and row.otherMax <= 0 then
		row.otherSchoolsText = ""
		return ""
	end
	local sk = row._schoolKey
	if sk == "melee" or sk == "ranged" or sk == "tank" then
		row.otherSchoolsText = ""
		return ""
	end
	local ex = (sk and CONST.SPELL_SCHOOL_SET[sk]) and sk or nil
	local txt = buildOtherSchoolsText(row.stats, ex)
	row.otherSchoolsText = txt
	return txt
end

---------------------------------------------------------------------------------------------------
-- Equipped Gear Inspection & Slot Delta Math
---------------------------------------------------------------------------------------------------

local function resolveFastIcon(itemID)
	if not itemID then return nil end
	local cItem = readable(_G.C_Item) and type(_G.C_Item) == "table" and _G.C_Item or nil
	local fn = (cItem and cItem.GetItemIconByID) or _G.GetItemIconByID
	if type(fn) == "function" then
		local ok, ic = pcall(fn, itemID)
		if ok and validIcon(ic) then
			return ic
		end
	end
	if type(ns.ItemIcon) == "function" then
		local ok, ic = pcall(ns.ItemIcon, itemID)
		if ok and validIcon(ic) then
			return ic
		end
	end
	return nil
end

local function resolveItemBasicInfo(itemID, link, noServerQuery)
	local dataMod = ns.ArmoryData
	local rec = (dataMod and type(dataMod.GetItem) == "function" and itemID) and dataMod.GetItem(itemID) or nil
	local deMeta = (ns.DE_ITEM_META and itemID) and ns.DE_ITEM_META[itemID] or nil

	local name = rec and rec.name or nil
	local quality = rec and rec.q or (deMeta and deMeta.q) or nil
	local ilvl = rec and rec.ilvl or (deMeta and deMeta.ilvl) or nil
	local reqLv = rec and rec.reqLv or nil
	local equipLoc = rec and rec.equipLoc or (deMeta and deMeta.eq) or nil
	local icon = (rec and fastValidIcon(rec.icon)) and rec.icon or nil
	local classID = rec and rec.cid or (deMeta and deMeta.c) or nil
	local subClassID = rec and rec.sub or (deMeta and deMeta.sc) or nil
	local setID = (rec and type(rec.setID) == "number" and rec.setID > 0) and math_floor(rec.setID) or 0
	local bop = rec and rec.bop or nil
	local allowClass = rec and rec.allowClass or nil
	local profSkill = (rec and type(rec.profSkill) == "number" and rec.profSkill > 0) and math_floor(rec.profSkill) or 0
	local profReq = (rec and type(rec.profReq) == "number" and rec.profReq > 0) and math_floor(rec.profReq) or 0
	local useText = (rec and type(rec.useText) == "string" and rec.useText ~= "") and rec.useText or nil
	local wandDps = (rec and type(rec.wandDps) == "number" and rec.wandDps > 0) and rec.wandDps or nil

	local needDetails = (not name or not equipLoc or equipLoc == "" or not icon or not quality or not ilvl or not reqLv)
	local cItem = nil
	if needDetails and (link or itemID) then
		cItem = readable(_G.C_Item) and type(_G.C_Item) == "table" and _G.C_Item or nil
		local allowGetInfo = (not noServerQuery)
		if not allowGetInfo and itemID and cItem and type(cItem.IsItemDataCachedByID) == "function" then
			local okC, cached = pcall(cItem.IsItemDataCachedByID, itemID)
			if okC and readable(cached) and cached == true then
				allowGetInfo = true
			end
		end
		if allowGetInfo then
			local getInfo = (cItem and cItem.GetItemInfo) or _G.GetItemInfo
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
		if not name and itemID and cItem and type(cItem.GetItemNameByID) == "function" then
			local okN, gName = pcall(cItem.GetItemNameByID, itemID)
			if okN and readable(gName) and type(gName) == "string" and gName ~= "" then
				name = gName
			end
		end
	end

	if not icon and itemID then
		icon = resolveFastIcon(itemID)
	end

	if (not equipLoc or equipLoc == "" or not icon or not classID) and itemID then
		cItem = cItem or (readable(_G.C_Item) and type(_G.C_Item) == "table" and _G.C_Item or nil)
		local getInst = (cItem and cItem.GetItemInfoInstant) or _G.GetItemInfoInstant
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

	if not name and itemID then
		if ns.ITEMS and type(ns.ITEMS[itemID]) == "table" and readable(ns.ITEMS[itemID].name) and ns.ITEMS[itemID].name ~= "" then
			name = ns.ITEMS[itemID].name
		elseif ns.ITEM_NAMES_BY_ID and readable(ns.ITEM_NAMES_BY_ID[itemID]) and ns.ITEM_NAMES_BY_ID[itemID] ~= "" then
			name = ns.ITEM_NAMES_BY_ID[itemID]
		elseif not noServerQuery and type(ns.ItemName) == "function" then
			name = ns.ItemName(itemID)
		end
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
		prof = (profSkill > 0) and CONST.SKILLLINE_TO_PROF[profSkill] or nil,
		useText = useText,
		wandDps = wandDps,
	}
end

local function resolvePlayerClassFile(explicitClass)
	if readable(explicitClass) and type(explicitClass) == "string" and explicitClass ~= "" then
		return string_upper(explicitClass)
	end
	if type(_G.UnitClass) == "function" then
		local ok, _, unitCF = pcall(_G.UnitClass, "player")
		if ok and readable(unitCF) and type(unitCF) == "string" and unitCF ~= "" then
			return string_upper(unitCF)
		end
	end
	return nil
end

local FALLBACK_ENCHANTS = {
	-- Weapons & Attributes
	[2564] = { name = "+15 Agility",        stats = { agi = 15 } },
	[2646] = { name = "+25 Agility",        stats = { agi = 25 } },
	[2563] = { name = "+15 Strength",       stats = { str = 15 } },
	[2568] = { name = "+22 Intellect",      stats = { int = 22 } },
	[2567] = { name = "+22 Spirit",         stats = { spi = 22 } },
	[2504] = { name = "+30 Spell Power",    stats = { sp = 30 } },
	[2505] = { name = "+55 Healing",        stats = { sp = 19, heal = 36 } },
	[1900] = { name = "Crusader",           stats = {} },
	[1903] = { name = "+9 Spirit",          stats = { spi = 9 } },
	[1904] = { name = "+9 Intellect",       stats = { int = 9 } },
	[2443] = { name = "+15 Frost Power",    stats = { frost = 15 } },
	-- Weapon Damage (+3 / +4 / +5 / +7 / +9)
	[943]  = { name = "+3 Weapon Damage",   stats = { dps = 1.2 } },
	[805]  = { name = "+4 Weapon Damage",   stats = { dps = 1.6 } },
	[1897] = { name = "+5 Weapon Damage",   stats = { dps = 2.0 } },
	[963]  = { name = "+7 Weapon Damage",   stats = { dps = 2.8 } },
	[1896] = { name = "+9 Weapon Damage",   stats = { dps = 3.6 } },
	-- Chest / Bracer / Gloves / Boots / Shield / Cloak Stats
	[1891] = { name = "+4 All Stats",       stats = { str = 4, agi = 4, sta = 4, int = 4, spi = 4 } },
	[928]  = { name = "+3 All Stats",       stats = { str = 3, agi = 3, sta = 3, int = 3, spi = 3 } },
	[866]  = { name = "+2 All Stats",       stats = { str = 2, agi = 2, sta = 2, int = 2, spi = 2 } },
	[847]  = { name = "+1 All Stats",       stats = { str = 1, agi = 1, sta = 1, int = 1, spi = 1 } },
	[1886] = { name = "+9 Stamina",         stats = { sta = 9 } },
	[1885] = { name = "+9 Strength",        stats = { str = 9 } },
	[1887] = { name = "+7 Agility",         stats = { agi = 7 } },
	[1883] = { name = "+7 Intellect",       stats = { int = 7 } },
	[1884] = { name = "+9 Spirit",          stats = { spi = 9 } },
	[1901] = { name = "+9 Intellect",       stats = { int = 9 } },
	[929]  = { name = "+7 Stamina",         stats = { sta = 7 } },
	[927]  = { name = "+7 Strength",        stats = { str = 7 } },
	[904]  = { name = "+5 Agility",         stats = { agi = 5 } },
	[1889] = { name = "+70 Armor",          stats = { armor = 70 } },
	[2622] = { name = "+1% Dodge",          stats = { dodge = 12 } },
	[2566] = { name = "+24 Healing",        stats = { sp = 8, heal = 16 } },
	[2565] = { name = "+4 MP5",             stats = { mp5 = 4 } },
	-- Gloves School Power (+20 Fire/Frost/Shadow, +35 Healing)
	[2614] = { name = "+20 Shadow Power",   stats = { shadow = 20 } },
	[2615] = { name = "+20 Frost Power",    stats = { frost = 20 } },
	[2616] = { name = "+20 Fire Power",     stats = { fire = 20 } },
	[2617] = { name = "+35 Healing",        stats = { sp = 12, heal = 23 } },
	-- Scopes
	[30]   = { name = "Crude Scope (+1 Damage)",    stats = { dps = 0.4 } },
	[32]   = { name = "Standard Scope (+2 Damage)", stats = { dps = 0.8 } },
	[33]   = { name = "Accurate Scope (+3 Damage)", stats = { dps = 1.2 } },
	[663]  = { name = "Deadly Scope (+5 Damage)",   stats = { dps = 2.0 } },
	[664]  = { name = "Sniper Scope (+7 Damage)",   stats = { dps = 2.8 } },
	[2523] = { name = "Biznicks Accurascope (+3% Hit)", stats = { hit = 30 } },
	-- Armor Kits
	[15]   = { name = "Light Armor Kit",    stats = { sta = 1, armor = 8 } },
	[16]   = { name = "Medium Armor Kit",   stats = { armor = 16 } },
	[17]   = { name = "Heavy Armor Kit",    stats = { armor = 24 } },
	[18]   = { name = "Thick Armor Kit",    stats = { armor = 32 } },
	[1843] = { name = "Rugged Armor Kit",   stats = { armor = 40 } },
	[2503] = { name = "Core Armor Kit (+3 Defense)", stats = { def = 3 } },
	-- Dire Maul / ZG / AQ / Naxx Head, Leg & Shoulder Enchants
	[2543] = { name = "Arcanum of Rapidity",           stats = { haste = 10 } },
	[2544] = { name = "Arcanum of Focus",              stats = { sp = 8 } },
	[2545] = { name = "Arcanum of Protection",         stats = { dodge = 12 } },
	[2583] = { name = "Presence of Might",             stats = { sta = 10, def = 7 } },
	[2584] = { name = "Syncretist's Sigil",            stats = { heal = 24, sta = 10, def = 7 } },
	[2585] = { name = "Death's Embrace",               stats = { ap = 28, dodge = 12 } },
	[2586] = { name = "Falcon's Call",                 stats = { sta = 10, hit = 10, rap = 24 } },
	[2587] = { name = "Vodouisant's Vigilant Embrace", stats = { sp = 13, int = 15 } },
	[2588] = { name = "Presence of Sight",             stats = { sp = 18, hit = 10 } },
	[2589] = { name = "Hoodoo Hex",                    stats = { sp = 18, sta = 10 } },
	[2590] = { name = "Prophetic Aura",                stats = { heal = 24, sta = 10, mp5 = 4 } },
	[2591] = { name = "Animist's Caress",              stats = { heal = 24, int = 10, sta = 10 } },
	[2604] = { name = "Zandalar Signet of Serenity",   stats = { heal = 33 } },
	[2605] = { name = "Zandalar Signet of Mojo",       stats = { sp = 18 } },
	[2606] = { name = "Zandalar Signet of Might",      stats = { ap = 30 } },
	[2715] = { name = "Resilience of the Scourge",     stats = { heal = 31, mp5 = 5 } },
	[2716] = { name = "Fortitude of the Scourge",      stats = { sta = 16, armor = 100 } },
	[2717] = { name = "Might of the Scourge",          stats = { crit = 14, ap = 26 } },
	[2721] = { name = "Power of the Scourge",          stats = { sp = 15, crit = 14 } },
}

local function resolveEquippedEnchant(slotID, enchantID, slotEquipLoc, subClassID, schoolKey, dataMod)
	local enchantName = nil
	local enchantStats = nil

	if enchantID > 0 then
		-- Tier (a): ArmoryData.GetEnchantByID
		if dataMod and type(dataMod.GetEnchantByID) == "function" then
			local okE, eRec = pcall(dataMod.GetEnchantByID, enchantID, slotEquipLoc)
			if okE and readable(eRec) and type(eRec) == "table" then
				enchantName = eRec.name
				if readable(eRec.stats) and type(eRec.stats) == "table" and next(eRec.stats) ~= nil then
					enchantStats = cloneStats(eRec.stats)
				end
			end
		end

		-- Tier (b): Classic/Forever permanent enchant fallback table
		if not enchantStats then
			local fb = FALLBACK_ENCHANTS[enchantID]
			if fb then
				if not enchantName or enchantName == "" then
					enchantName = fb.name
				end
				if type(fb.stats) == "table" and next(fb.stats) ~= nil then
					enchantStats = cloneStats(fb.stats)
				end
			end
		end

		-- Tier (c): Live worn-slot tooltip green-enchant scan
		if not enchantStats then
			local tipStats, tipName = scanInventoryEnchantTooltip(slotID)
			if type(tipStats) == "table" and next(tipStats) ~= nil then
				enchantStats = tipStats
			end
			if (not enchantName or enchantName == "") and type(tipName) == "string" and tipName ~= "" then
				enchantName = tipName
			end
		end
	end

	if not enchantStats then
		return enchantName, {}, 0, 0, 0
	end

	local ePwr = ArmoryEngine.ComputeSchoolPower(enchantStats, schoolKey, slotEquipLoc, subClassID, slotID == 17)
	return enchantName, enchantStats, ePwr.basePower or 0, ePwr.schoolPower or 0, ePwr.totalPower or 0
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
			enchantStats = {},
			enchantBasePower = 0,
			enchantSchoolPower = 0,
			enchantPower = 0,
			setID = nil,
			stats = {},
			basePower = 0,
			schoolPower = 0,
			totalPower = 0,
			totalPowerWithEnchant = 0,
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
			enchantStats = {},
			enchantBasePower = 0,
			enchantSchoolPower = 0,
			enchantPower = 0,
			setID = nil,
			stats = {},
			basePower = 0,
			schoolPower = 0,
			totalPower = 0,
			totalPowerWithEnchant = 0,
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

	local slotEquipLoc = (info.equipLoc ~= "" and info.equipLoc) or CONST.SLOT_TO_EQUIPLOC[slotID] or ""
	local parsedStats = parseItemStatsDirect(link, itemID, suffixID, resolvedIlvl, true)
	local pwr = ArmoryEngine.ComputeSchoolPower(parsedStats, schoolKey, slotEquipLoc, info.subClassID, slotID == 17)
	local enchantName, enchantStats, enchantBasePower, enchantSchoolPower, enchantPower =
		resolveEquippedEnchant(slotID, enchantID, slotEquipLoc, info.subClassID, schoolKey, dataMod)

	return {
		slotID = slotID,
		slotName = CONST.SLOT_NAMES[slotID] or "",
		isCosmetic = false,
		itemID = itemID,
		link = link,
		name = info.name,
		icon = tex or info.icon,
		quality = info.quality,
		equipLoc = slotEquipLoc,
		ilvl = resolvedIlvl,
		reqLv = info.reqLv,
		classID = info.classID,
		subClassID = info.subClassID,
		suffixID = suffixID,
		enchantID = enchantID,
		enchantName = enchantName,
		enchantStats = enchantStats,
		enchantBasePower = enchantBasePower,
		enchantSchoolPower = enchantSchoolPower,
		enchantPower = enchantPower,
		setID = info.setID,
		stats = parsedStats,
		basePower = pwr.basePower,
		schoolPower = pwr.schoolPower,
		totalPower = pwr.totalPower,
		totalPowerWithEnchant = (pwr.totalPower or 0) + (enchantPower or 0),
		otherSchoolsText = pwr.otherSchoolsText,
	}
end

function ArmoryEngine.ReadEquippedGear(schoolKey, classFile)
	local sk = (readable(schoolKey) and type(schoolKey) == "string" and schoolKey ~= "")
		and schoolKey or ArmoryEngine.GetDefaultSchool(classFile)
	if ns.ArmoryData and type(ns.ArmoryData.EnsureLoaded) == "function"
		and (not ns.ArmoryData.IsLoaded or not ns.ArmoryData.IsLoaded()) then
		pcall(ns.ArmoryData.EnsureLoaded)
	end

	local slots = {}
	local totalBase = 0
	local totalSchool = 0
	local totalPower = 0
	local totalEnchantPower = 0
	local wornSetCounts = {}
	local wornItemIDs = {}

	for i = 1, #ArmoryEngine.STAT_SLOT_IDS do
		local slotID = ArmoryEngine.STAT_SLOT_IDS[i]
		local entry = inspectSingleSlot(slotID, sk, false)
		slots[slotID] = entry
		totalBase = totalBase + (entry.basePower or 0)
		totalSchool = totalSchool + (entry.schoolPower or 0)
		totalPower = totalPower + (entry.totalPower or 0)
		totalEnchantPower = totalEnchantPower + (entry.enchantPower or 0)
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
		classFile = resolvePlayerClassFile(classFile),
		totalBase = totalBase,
		totalSchool = totalSchool,
		totalPower = totalPower,
		totalEnchantPower = totalEnchantPower,
		totalPowerWithEnchants = totalPower + totalEnchantPower,
		slots = slots,
		wornSetCounts = wornSetCounts,
		wornItemIDs = wornItemIDs,
	}
end

local filterSortCache = setmetatable({}, { __mode = "k" })

local function resolveIncludeEnchantsOpt(opts)
	if opts == true then return true end
	if readable(opts) and type(opts) == "table" then
		return opts.includeEnchants == true
	end
	return false
end

local function slotBaselinePowers(slot, includeEnchants)
	if not slot then
		return 0, 0, 0
	end
	local baseP = finiteNumber(slot.totalPower, true) or 0
	local enchP = finiteNumber(slot.enchantPower, true) or 0
	if enchP == 0 and slot.totalPowerWithEnchant ~= nil then
		local withE = finiteNumber(slot.totalPowerWithEnchant, true)
		if withE and withE > baseP then
			enchP = withE - baseP
		end
	end
	local effective = includeEnchants and (baseP + enchP) or baseP
	return effective, baseP, enchP
end

local function slotHasEnchant(slot)
	if not slot then return false end
	return ((slot.enchantID or 0) > 0) or ((finiteNumber(slot.enchantPower, true) or 0) > 0)
end

local function computeSlotDeltaFromEquipped(equipLoc, candTotal, equippedState, candidateItemID, classFile, slotID, playerLevel, opts)
	local cand = finiteNumber(candTotal, true) or 0
	if not readable(equipLoc) or type(equipLoc) ~= "string" or equipLoc == "" or CONST.COSMETIC_EQUIPLOCS[equipLoc] then
		return 0, nil, nil, false, 0, 0
	end

	local includeEnchants = resolveIncludeEnchantsOpt(opts)
	local slots = (readable(equippedState) and type(equippedState) == "table" and type(equippedState.slots) == "table")
		and equippedState.slots or EMPTY_TABLE

	-- Dual slots: Finger (11, 12) and Trinket (13, 14) with Unique-Equipped same-item matching
	if equipLoc == "INVTYPE_FINGER" or equipLoc == "INVTYPE_TRINKET" then
		local slotA = (equipLoc == "INVTYPE_FINGER") and 11 or 13
		local slotB = slotA + 1
		local sA = slots[slotA]
		local sB = slots[slotB]
		local target, targetSlotID
		if slotID == slotA then
			target, targetSlotID = sA, slotA
		elseif slotID == slotB then
			target, targetSlotID = sB, slotB
		else
			local matchA = (candidateItemID ~= nil and sA ~= nil and sA.itemID == candidateItemID)
			local matchB = (candidateItemID ~= nil and sB ~= nil and sB.itemID == candidateItemID)
			if matchA and not matchB then
				target, targetSlotID = sA, slotA
			elseif matchB and not matchA then
				target, targetSlotID = sB, slotB
			else
				local pA = slotBaselinePowers(sA, includeEnchants)
				local pB = slotBaselinePowers(sB, includeEnchants)
				if pA <= pB then
					target, targetSlotID = sA, slotA
				else
					target, targetSlotID = sB, slotB
				end
			end
		end
		local wornPwr, repBase, repEnch = slotBaselinePowers(target, includeEnchants)
		local hasEnch = slotHasEnchant(target)
		return cand - wornPwr, targetSlotID, target and target.name or nil, hasEnch, repBase, repEnch
	end

	-- Two-Handed Weapon compares against Slot 16 + Slot 17 combined
	if equipLoc == "INVTYPE_2HWEAPON" then
		local s16 = slots[16]
		local s17 = slots[17]
		local eff16, base16, ench16 = slotBaselinePowers(s16, includeEnchants)
		local eff17, base17, ench17 = slotBaselinePowers(s17, includeEnchants)
		local wornTotal = eff16 + eff17
		local repBase = base16 + base17
		local repEnch = ench16 + ench17
		local repName = nil
		if s16 and s16.name and s17 and s17.name then
			repName = s16.name .. " + " .. s17.name
		else
			repName = (s16 and s16.name) or (s17 and s17.name) or nil
		end
		local hasEnch = slotHasEnchant(s16) or slotHasEnchant(s17)
		return cand - wornTotal, 16, repName, hasEnch, repBase, repEnch
	end

	-- 1H / Main Hand: dual-wielders compare INVTYPE_WEAPON against min(slot16, slot17) when not wearing 2H
	if equipLoc == "INVTYPE_WEAPON" or equipLoc == "INVTYPE_WEAPONMAINHAND" then
		local s16 = slots[16]
		local s17 = slots[17]
		local target, targetSlotID = s16, 16
		if equipLoc == "INVTYPE_WEAPON" and not (s16 and s16.equipLoc == "INVTYPE_2HWEAPON") then
			if slotID == 17 then
				target, targetSlotID = s17, 17
			elseif slotID == nil then
				local cf = (readable(classFile) and type(classFile) == "string" and classFile ~= "" and string_upper(classFile))
					or (readable(equippedState) and type(equippedState) == "table" and equippedState.classFile)
					or nil
				if cf and CONST.DUAL_WIELD_CLASSES[cf] then
					local dwReq = CONST.DUAL_WIELD_REQ_LV[cf]
					local pLv = finiteNumber(playerLevel) and math_floor(playerLevel) or nil
					local canDW = (not pLv) or (not dwReq) or (pLv >= dwReq)
					if canDW then
						local p16 = slotBaselinePowers(s16, includeEnchants)
						local p17 = slotBaselinePowers(s17, includeEnchants)
						if p17 < p16 then
							target, targetSlotID = s17, 17
						end
					end
				end
			end
		end
		local wornPwr, repBase, repEnch = slotBaselinePowers(target, includeEnchants)
		local hasEnch = slotHasEnchant(target)
		return cand - wornPwr, targetSlotID, target and target.name or nil, hasEnch, repBase, repEnch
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
		local wornPwr, repBase, repEnch = slotBaselinePowers(target, includeEnchants)
		local hasEnch = slotHasEnchant(target)
		return cand - wornPwr, targetSlotID, target and target.name or nil, hasEnch, repBase, repEnch
	end

	-- Standard single slots
	local slotList = CONST.EQUIPLOC_SLOTS[equipLoc]
	local sid = slotList and slotList[1] or nil
	local target = sid and slots[sid] or nil
	local wornPwr, repBase, repEnch = slotBaselinePowers(target, includeEnchants)
	local hasEnch = slotHasEnchant(target)
	return cand - wornPwr, sid, target and target.name or nil, hasEnch, repBase, repEnch
end

function ArmoryEngine.ComputeSlotDelta(equipLoc, candTotal, equippedState, candidateItemID, classFile, slotID, playerLevel, opts)
	local cid, cf, sid, pLv, o = candidateItemID, classFile, slotID, playerLevel, opts
	if type(cid) == "table" then o, cid, cf, sid, pLv = cid, nil, nil, nil, nil
	elseif type(cf) == "table" then o, cf, sid, pLv = cf, nil, nil, nil
	elseif type(sid) == "table" then o, sid, pLv = sid, nil, nil
	elseif type(pLv) == "table" then o, pLv = pLv, nil end
	local delta, targetSlotID, replacedName, enchantLoss, replacedBasePower, replacedEnchantPower =
		computeSlotDeltaFromEquipped(equipLoc, candTotal, equippedState, cid, cf, sid, pLv, o)
	return {
		delta = delta,
		targetSlotID = targetSlotID,
		replacedName = replacedName,
		enchantLoss = enchantLoss,
		replacedBasePower = replacedBasePower,
		replacedEnchantPower = replacedEnchantPower,
	}
end

function ArmoryEngine.ComputeUpgradeDelta(arg1, arg2, arg3, arg4, arg5, arg6, arg7, arg8)
	if type(arg1) == "table" then
		local cand = arg1
		local equippedState = arg2
		local schoolKey = arg3
		local opts = arg4
		if type(arg3) == "table" then
			opts = arg3
			schoolKey = (type(equippedState) == "table" and equippedState.schoolKey) or nil
		end
		local sk = (readable(schoolKey) and type(schoolKey) == "string" and schoolKey ~= "")
			and schoolKey or (type(equippedState) == "table" and equippedState.schoolKey) or nil
		local eqLoc = cand.equipLoc
		local cf = (type(opts) == "table" and opts.classFile) or (type(equippedState) == "table" and equippedState.classFile) or nil
		local sid = (type(opts) == "table" and finiteNumber(opts.slotID)) and math_floor(opts.slotID) or nil
		local pLv = (type(opts) == "table" and finiteNumber(opts.playerLevel)) and math_floor(opts.playerLevel) or nil
		local candTotal = finiteNumber(cand.totalPower, true)
		if sk == "melee" and eqLoc == "INVTYPE_WEAPON" and type(cand.stats) == "table" then
			local mhTotal = candTotal or ArmoryEngine.ComputeSchoolPowerValues(cand.stats, sk, eqLoc, cand.subClassID, false)
			local ohTotal = ArmoryEngine.ComputeSchoolPowerValues(cand.stats, sk, eqLoc, cand.subClassID, true)
			if sid == 17 then
				return ArmoryEngine.ComputeSlotDelta(eqLoc, ohTotal, equippedState, cand.itemID, cf, 17, pLv, opts)
			elseif sid == nil then
				local slots = (readable(equippedState) and type(equippedState) == "table" and type(equippedState.slots) == "table")
					and equippedState.slots or EMPTY_TABLE
				local s16 = slots[16]
				local cfUp = (readable(cf) and type(cf) == "string" and cf ~= "") and string_upper(cf) or nil
				if cfUp and CONST.DUAL_WIELD_CLASSES[cfUp] and not (s16 and s16.equipLoc == "INVTYPE_2HWEAPON") then
					local dwReq = CONST.DUAL_WIELD_REQ_LV[cfUp]
					if (not pLv) or (not dwReq) or (pLv >= dwReq) then
						local inc = resolveIncludeEnchantsOpt(opts)
						local p16 = slotBaselinePowers(s16, inc)
						local p17 = slotBaselinePowers(slots[17], inc)
						if (ohTotal - p17) > (mhTotal - p16) then
							return ArmoryEngine.ComputeSlotDelta(eqLoc, ohTotal, equippedState, cand.itemID, cf, 17, pLv, opts)
						end
						return ArmoryEngine.ComputeSlotDelta(eqLoc, mhTotal, equippedState, cand.itemID, cf, 16, pLv, opts)
					end
				end
			end
			candTotal = mhTotal
		elseif candTotal == nil and type(cand.stats) == "table" then
			candTotal = ArmoryEngine.ComputeSchoolPowerValues(cand.stats, sk, eqLoc, cand.subClassID, sid == 17 or eqLoc == "INVTYPE_WEAPONOFFHAND")
		end
		candTotal = candTotal or 0
		return ArmoryEngine.ComputeSlotDelta(eqLoc, candTotal, equippedState, cand.itemID, cf, sid, pLv, opts)
	end
	return ArmoryEngine.ComputeSlotDelta(arg1, arg2, arg3, arg4, arg5, arg6, arg7, arg8)
end

local function buildEquippedDeltaSpec(eq, cf, pLv, includeEnchants)
	local inc = (includeEnchants == true)
	local slotCache = {}
	for eqLoc in pairs(CONST.EQUIPLOC_SLOTS) do
		if eqLoc ~= "INVTYPE_FINGER" and eqLoc ~= "INVTYPE_TRINKET" then
			local negWorn, tSlot, repName, hasEnch, repBase, repEnch =
				computeSlotDeltaFromEquipped(eqLoc, 0, eq, nil, cf, nil, pLv, inc)
			slotCache[eqLoc] = {
				wornPwr = -negWorn,
				basePwr = repBase or 0,
				enchPwr = repEnch or 0,
				targetSlotID = tSlot,
				replacedName = repName,
				enchantLoss = hasEnch == true,
			}
		end
	end

	local eqSlots = (type(eq) == "table" and type(eq.slots) == "table") and eq.slots or EMPTY_TABLE
	local function makeDualSpec(slotA, slotB)
		local sA = eqSlots[slotA]
		local sB = eqSlots[slotB]
		local pA, baseA, enchA = slotBaselinePowers(sA, inc)
		local pB, baseB, enchB = slotBaselinePowers(sB, inc)
		local specA = {
			itemID = sA and sA.itemID or nil,
			wornPwr = pA,
			basePwr = baseA,
			enchPwr = enchA,
			targetSlotID = slotA,
			replacedName = sA and sA.name or nil,
			enchantLoss = slotHasEnchant(sA),
		}
		local specB = {
			itemID = sB and sB.itemID or nil,
			wornPwr = pB,
			basePwr = baseB,
			enchPwr = enchB,
			targetSlotID = slotB,
			replacedName = sB and sB.name or nil,
			enchantLoss = slotHasEnchant(sB),
		}
		return specA, specB, (pA <= pB) and specA or specB
	end
	local fA, fB, fDef = makeDualSpec(11, 12)
	local tA, tB, tDef = makeDualSpec(13, 14)
	local w16, w17 = makeDualSpec(16, 17)
	local s16 = eqSlots[16]
	local cfUp = (readable(cf) and type(cf) == "string" and cf ~= "" and string_upper(cf))
		or (type(eq) == "table" and eq.classFile) or nil
	local canDW1H = false
	if cfUp and CONST.DUAL_WIELD_CLASSES[cfUp] and not (s16 and s16.equipLoc == "INVTYPE_2HWEAPON") then
		local dwReq = CONST.DUAL_WIELD_REQ_LV[cfUp]
		local lv = finiteNumber(pLv) and math_floor(pLv) or nil
		canDW1H = (not lv) or (not dwReq) or (lv >= dwReq)
	end
	return {
		includeEnchants = inc,
		schoolKey = (type(eq) == "table" and eq.schoolKey) or nil,
		canDW1H = canDW1H,
		w16 = w16,
		w17 = w17,
		slotCache = slotCache,
		fA = fA, fB = fB, fDef = fDef,
		tA = tA, tB = tB, tDef = tDef,
	}
end

local function computeDeltaFromSpec(deltaSpec, eqLoc, tp, itemID, stats, subClassID)
	if eqLoc == "INVTYPE_WEAPON" and deltaSpec.canDW1H and deltaSpec.schoolKey == "melee" and type(stats) == "table" then
		local w16, w17 = deltaSpec.w16, deltaSpec.w17
		local ohPwr = computeSchoolPowerFast(stats, "melee", "INVTYPE_WEAPON", subClassID, true)
		local d16 = tp - w16.wornPwr
		local d17 = ohPwr - w17.wornPwr
		if d17 > d16 then
			return d17, w17.targetSlotID, w17.replacedName, w17.enchantLoss, w17.basePwr, w17.enchPwr
		end
		return d16, w16.targetSlotID, w16.replacedName, w16.enchantLoss, w16.basePwr, w16.enchPwr
	end
	local spec = eqLoc and deltaSpec.slotCache[eqLoc] or nil
	if spec then
		return tp - spec.wornPwr, spec.targetSlotID, spec.replacedName, spec.enchantLoss, spec.basePwr, spec.enchPwr
	elseif eqLoc == "INVTYPE_FINGER" then
		local fA, fB = deltaSpec.fA, deltaSpec.fB
		local mA = (itemID ~= nil and itemID == fA.itemID)
		local mB = (itemID ~= nil and itemID == fB.itemID)
		local pick = (mA and not mB) and fA or ((mB and not mA) and fB or deltaSpec.fDef)
		return tp - pick.wornPwr, pick.targetSlotID, pick.replacedName, pick.enchantLoss, pick.basePwr, pick.enchPwr
	elseif eqLoc == "INVTYPE_TRINKET" then
		local tA, tB = deltaSpec.tA, deltaSpec.tB
		local mA = (itemID ~= nil and itemID == tA.itemID)
		local mB = (itemID ~= nil and itemID == tB.itemID)
		local pick = (mA and not mB) and tA or ((mB and not mA) and tB or deltaSpec.tDef)
		return tp - pick.wornPwr, pick.targetSlotID, pick.replacedName, pick.enchantLoss, pick.basePwr, pick.enchPwr
	end
	return 0, nil, nil, false, 0, 0
end

local function applyDeltaSpecToRows(rows, deltaSpec)
	if type(rows) ~= "table" then return end
	local slotCache = deltaSpec.slotCache
	local fA, fB, fDef = deltaSpec.fA, deltaSpec.fB, deltaSpec.fDef
	local tA, tB, tDef = deltaSpec.tA, deltaSpec.tB, deltaSpec.tDef
	local isMeleeDW = (deltaSpec.canDW1H == true and deltaSpec.schoolKey == "melee")
	local w16, w17 = deltaSpec.w16, deltaSpec.w17

	for i = 1, #rows do
		local row = rows[i]
		if type(row) == "table" then
			local eqLoc = row.equipLoc
			local tp = row.totalPower or 0
			if isMeleeDW and eqLoc == "INVTYPE_WEAPON" and type(row.stats) == "table" then
				local ohPwr = computeSchoolPowerFast(row.stats, "melee", "INVTYPE_WEAPON", row.subClassID, true)
				local d16 = tp - w16.wornPwr
				local d17 = ohPwr - w17.wornPwr
				local pick = (d17 > d16) and w17 or w16
				row.delta = (d17 > d16) and d17 or d16
				row.targetSlotID = pick.targetSlotID
				row.replacedName = pick.replacedName
				row.enchantLoss = pick.enchantLoss
				row.replacedBasePower = pick.basePwr
				row.replacedEnchantPower = pick.enchPwr
			else
				local spec = eqLoc and slotCache[eqLoc] or nil
				if spec then
					row.delta = tp - spec.wornPwr
					row.targetSlotID = spec.targetSlotID
					row.replacedName = spec.replacedName
					row.enchantLoss = spec.enchantLoss
					row.replacedBasePower = spec.basePwr
					row.replacedEnchantPower = spec.enchPwr
				elseif eqLoc == "INVTYPE_FINGER" then
					local rid = row.itemID
					local mA = (rid ~= nil and rid == fA.itemID)
					local mB = (rid ~= nil and rid == fB.itemID)
					local pick = (mA and not mB) and fA or ((mB and not mA) and fB or fDef)
					row.delta = tp - pick.wornPwr
					row.targetSlotID = pick.targetSlotID
					row.replacedName = pick.replacedName
					row.enchantLoss = pick.enchantLoss
					row.replacedBasePower = pick.basePwr
					row.replacedEnchantPower = pick.enchPwr
				elseif eqLoc == "INVTYPE_TRINKET" then
					local rid = row.itemID
					local mA = (rid ~= nil and rid == tA.itemID)
					local mB = (rid ~= nil and rid == tB.itemID)
					local pick = (mA and not mB) and tA or ((mB and not mA) and tB or tDef)
					row.delta = tp - pick.wornPwr
					row.targetSlotID = pick.targetSlotID
					row.replacedName = pick.replacedName
					row.enchantLoss = pick.enchantLoss
					row.replacedBasePower = pick.basePwr
					row.replacedEnchantPower = pick.enchPwr
				else
					row.delta = 0
					row.targetSlotID = nil
					row.replacedName = nil
					row.enchantLoss = false
					row.replacedBasePower = 0
					row.replacedEnchantPower = 0
				end
			end
		end
	end
	filterSortCache[rows] = nil
end

function ArmoryEngine.RecomputeDeltas(rowsOrCatalog, schoolKey, equippedState, classFile, opts)
	if not readable(rowsOrCatalog) or type(rowsOrCatalog) ~= "table" then
		return nil
	end
	local isCatalog = (type(rowsOrCatalog.rows) == "table")
	local rows = isCatalog and rowsOrCatalog.rows or rowsOrCatalog
	local catalogObj = isCatalog and rowsOrCatalog or nil

	local cf = resolvePlayerClassFile(
		classFile
		or (catalogObj and catalogObj.playerClass)
		or (readable(equippedState) and type(equippedState) == "table" and equippedState.classFile)
		or (catalogObj and catalogObj.equipped and catalogObj.equipped.classFile)
	)
	local sk = (readable(schoolKey) and type(schoolKey) == "string" and schoolKey ~= "") and schoolKey
		or (readable(equippedState) and type(equippedState) == "table" and equippedState.schoolKey)
		or (catalogObj and catalogObj.summary and catalogObj.summary.schoolKey)
		or ArmoryEngine.GetDefaultSchool(cf)

	local pLv = (type(opts) == "table" and finiteNumber(opts.playerLevel)) and math_floor(opts.playerLevel) or nil
	if not pLv and type(_G.UnitLevel) == "function" then
		local okLv, lv = pcall(_G.UnitLevel, "player")
		if okLv and finiteNumber(lv) and lv > 0 then
			pLv = math_floor(lv)
		end
	end

	local includeEnchants
	if opts ~= nil then
		includeEnchants = resolveIncludeEnchantsOpt(opts)
	elseif catalogObj and catalogObj.includeEnchants ~= nil then
		includeEnchants = (catalogObj.includeEnchants == true)
	else
		includeEnchants = false
	end

	local eq = (readable(equippedState) and type(equippedState) == "table" and type(equippedState.slots) == "table")
		and equippedState or ArmoryEngine.ReadEquippedGear(sk, cf)

	local deltaSpec = buildEquippedDeltaSpec(eq, cf, pLv, includeEnchants)
	applyDeltaSpecToRows(rows, deltaSpec)

	if catalogObj then
		catalogObj.equipped = eq
		catalogObj.includeEnchants = includeEnchants
		if type(catalogObj.summary) == "table" then
			catalogObj.summary.includeEnchants = includeEnchants
		end
		catalogObj.equipDeltaEpoch = (finiteNumber(catalogObj.equipDeltaEpoch) and math_floor(catalogObj.equipDeltaEpoch) or 0) + 1
	end
	return eq
end

function ArmoryEngine.RecomputeEquippedDeltas(catalogResult, schoolKey, classFile, playerLevel, opts)
	if not readable(catalogResult) or type(catalogResult) ~= "table" then
		return nil
	end
	local resolvedOpts = opts
	local pLvArg = playerLevel
	if type(playerLevel) == "table" and opts == nil then
		resolvedOpts = playerLevel
		pLvArg = resolvedOpts.playerLevel
	end
	local cf = resolvePlayerClassFile(
		classFile or catalogResult.playerClass or (catalogResult.equipped and catalogResult.equipped.classFile)
	)
	local sk = (readable(schoolKey) and type(schoolKey) == "string" and schoolKey ~= "") and schoolKey
		or (catalogResult.summary and catalogResult.summary.schoolKey)
		or (catalogResult.equipped and catalogResult.equipped.schoolKey)
		or ArmoryEngine.GetDefaultSchool(cf)
	local pLv = finiteNumber(pLvArg) and math_floor(pLvArg) or nil
	if not pLv and type(_G.UnitLevel) == "function" then
		local okLv, lv = pcall(_G.UnitLevel, "player")
		if okLv and finiteNumber(lv) and lv > 0 then
			pLv = math_floor(lv)
		end
	end

	local includeEnchants
	if resolvedOpts ~= nil then
		includeEnchants = resolveIncludeEnchantsOpt(resolvedOpts)
	elseif catalogResult.includeEnchants ~= nil then
		includeEnchants = (catalogResult.includeEnchants == true)
	else
		includeEnchants = false
	end

	local eq = ArmoryEngine.ReadEquippedGear(sk, cf)
	catalogResult.equipped = eq
	catalogResult.includeEnchants = includeEnchants
	if type(catalogResult.summary) == "table" then
		catalogResult.summary.includeEnchants = includeEnchants
	end
	local rows = catalogResult.rows
	if type(rows) == "table" then
		local deltaSpec = buildEquippedDeltaSpec(eq, cf, pLv, includeEnchants)
		applyDeltaSpecToRows(rows, deltaSpec)
	end
	catalogResult.equipDeltaEpoch = (finiteNumber(catalogResult.equipDeltaEpoch) and math_floor(catalogResult.equipDeltaEpoch) or 0) + 1
	return eq
end

function ArmoryEngine.InvalidateFilterCache(catalogRows)
	local rows = catalogRows
	if type(rows) == "table" and type(rows.rows) == "table" then
		rows = rows.rows
	end
	if type(rows) == "table" then
		filterSortCache[rows] = nil
	end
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
	if type(ns.ResolveEconKey) == "function" then
		local ok, ek = pcall(ns.ResolveEconKey, ctx)
		if ok and readable(ek) and type(ek) == "string" and ek ~= "" then
			return ek
		end
	end
	local dbMod = ns.ArmoryDB
	if dbMod and type(dbMod.ResolveEconKey) == "function" then
		local ok, ek = pcall(dbMod.ResolveEconKey, ctx and ctx.econKey or nil)
		if ok and readable(ek) and type(ek) == "string" and ek ~= "" then
			return ek
		end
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
	local dbMod = ns.ArmoryDB
	if dbMod and type(dbMod.ResolveCharKey) == "function" then
		local ok, ck = pcall(dbMod.ResolveCharKey, ctx)
		if ok and readable(ck) and type(ck) == "string" and ck ~= "" then
			return ck
		end
	end
	if type(ctx) == "table" then
		local getCk = readable(ctx.getCharKey) and ctx.getCharKey or nil
		if type(getCk) == "function" then
			local ok, gk = pcall(getCk)
			if ok and readable(gk) and type(gk) == "string" and gk ~= "" then
				return gk
			end
		end
		if readable(ctx.charKey) and type(ctx.charKey) == "string" and ctx.charKey ~= "" then
			return ctx.charKey
		end
	end
	if type(ns.app) == "table" and readable(ns.app.charKey) and type(ns.app.charKey) == "string" and ns.app.charKey ~= "" then
		return ns.app.charKey
	end
	local storeChar = nil
	if type(ns.Analytics) == "table" and type(ns.Analytics.Store) == "table" and type(ns.Analytics.Store.CurrentCharAndEcon) == "function" then
		local ok, ck = pcall(ns.Analytics.Store.CurrentCharAndEcon)
		if ok and readable(ck) and type(ck) == "string" and ck ~= "" then
			if ck ~= "Normal-Horde-Forever-Player" then return ck end
			storeChar = ck
		end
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
	if name and name ~= "" then
		local realm = nil
		if type(_G.GetRealmName) == "function" then
			local ok, r = pcall(_G.GetRealmName)
			if ok and readable(r) and type(r) == "string" and r ~= "" then realm = r end
		end
		realm = realm or "Forever"
		local econ = resolveEconKey(ctx) or "Normal-Horde"
		return econ .. "-" .. realm .. "-" .. name
	end
	if storeChar and storeChar ~= "" then return storeChar end
	return "default"
end

-- Lazily cached recipe indexes keyed by (ns.RECIPES reference, #ns.RECIPES, ArmoryData.IsLoaded)
local cachedRecipesRef = nil
local cachedRecipesLen = -1
local cachedRecipesLoaded = false
local cachedRecipeIndex = nil

local function getRecipeIndex()
	local recipes = ns.RECIPES
	if type(recipes) ~= "table" then
		return { bySpellID = EMPTY_TABLE, byOutputItemID = EMPTY_TABLE, craftList = EMPTY_TABLE, enchRecipes = EMPTY_TABLE }
	end
	local dataMod = ns.ArmoryData
	local isDataLoaded = (dataMod ~= nil and type(dataMod.IsLoaded) == "function" and dataMod.IsLoaded() == true)
	local curLen = #recipes
	if cachedRecipeIndex and cachedRecipesRef == recipes and cachedRecipesLen == curLen and cachedRecipesLoaded == isDataLoaded then
		return cachedRecipeIndex
	end
	local fnGetItem = (isDataLoaded and type(dataMod.GetItem) == "function") and dataMod.GetItem or nil
	local fnResolveCls = (type(ns.ResolveItemClassID) == "function") and ns.ResolveItemClassID or nil
	local deMetaTbl = ns.DE_ITEM_META
	local bySpellID = {}
	local byOutputItemID = {}
	local craftList = {}
	local enchRecipes = {}
	for _, r in pairs(recipes) do
		if type(r) == "table" then
			local spid = (type(r.spellID) == "number" and r.spellID > 0) and math_floor(r.spellID) or nil
			if spid and not bySpellID[spid] then
				bySpellID[spid] = r
			end
			if r.isEnchant then
				enchRecipes[#enchRecipes + 1] = r
			else
				local outID = (type(r.outputItemID) == "number" and r.outputItemID > 0) and math_floor(r.outputItemID) or nil
				if outID and not byOutputItemID[outID] then
					byOutputItemID[outID] = r
					local keep = true
					if fnGetItem then
						local rec = fnGetItem(outID)
						if rec then
							local eq = rec.equipLoc
							keep = (eq ~= nil and eq ~= "" and CONST.EQUIPLOC_SLOTS[eq] ~= nil and not CONST.COSMETIC_EQUIPLOCS[eq])
						else
							local dm = deMetaTbl and deMetaTbl[outID] or nil
							local cls = (dm and dm.c) or (fnResolveCls and fnResolveCls(outID)) or nil
							keep = (cls == 2 or cls == 4)
						end
					end
					if keep then
						craftList[#craftList + 1] = r
					end
				end
			end
		end
	end
	cachedRecipesRef = recipes
	cachedRecipesLen = curLen
	cachedRecipesLoaded = isDataLoaded
	cachedRecipeIndex = {
		bySpellID = bySpellID,
		byOutputItemID = byOutputItemID,
		craftList = craftList,
		enchRecipes = enchRecipes,
	}
	return cachedRecipeIndex
end

local function computeRecipeCraftCost(recipe, econKey, costCache)
	if type(recipe) ~= "table" then return nil end
	local reagents = nil
	local resolveFn = ns.ResolveRecipeReagents
	if type(resolveFn) == "function" then
		local r = resolveFn(recipe)
		if type(r) == "table" then
			reagents = r
		end
	end
	if not reagents then
		reagents = recipe.reagents
	end
	if type(reagents) ~= "table" or #reagents == 0 then
		return nil
	end
	local unitCostFn = ns.GetReagentUnitCost
	if type(unitCostFn) == "function" then
		local sum = 0
		local nm = recipe.numMade
		local numMade = (type(nm) == "number" and nm > 0) and nm or 1
		for i = 1, #reagents do
			local pair = reagents[i]
			local rid = pair and (pair[1] or pair.itemID)
			local rqty = pair and (pair[2] or pair.qty) or 0
			if not rid or rqty <= 0 then
				return nil
			end
			local unitCost
			if costCache then
				local hit = costCache[rid]
				if hit ~= nil then
					unitCost = (hit ~= false) and hit or nil
				else
					local rawUC = unitCostFn(rid, econKey)
					if type(rawUC) == "number" and rawUC == rawUC and rawUC >= 0 and rawUC ~= math_huge then
						unitCost = rawUC
						costCache[rid] = rawUC
					else
						costCache[rid] = false
					end
				end
			else
				unitCost = unitCostFn(rid, econKey)
			end
			if type(unitCost) ~= "number" or unitCost ~= unitCost or unitCost < 0 or unitCost == math_huge then
				return nil
			end
			sum = sum + (unitCost * rqty)
		end
		local cost = math_floor((sum / numMade) + 0.5)
		return (cost > 0) and cost or nil
	end
	local craftCostFn = ns.ComputeCraftCost
	if type(craftCostFn) == "function" then
		local cost = craftCostFn(reagents, recipe.numMade or 1, recipe.outputItemID, econKey)
		if type(cost) == "number" and cost == cost and cost > 0 and cost ~= math_huge then
			return math_floor(cost + 0.5)
		end
	end
	return nil
end

local function resolveWandDps(rec, stats, equipLoc, subClassID)
	if rec then
		local rwd = rec.wandDps
		if rwd and rwd > 0 then
			return rwd
		end
	end
	if stats then
		local wd = stats.wandDps
		if wd and wd > 0 then return wd end
		if equipLoc == "INVTYPE_RANGEDRIGHT" and subClassID == 19 then
			local d = stats.dps
			if d and d > 0 then return d end
		end
	end
	return nil
end

local function computeUtilityAndBiSScore(stats, schoolKey, totalPower, wandDps, useText, equipLoc, subClassID)
	local hit = stats.hit or 0
	local crit = stats.crit or 0
	local haste = stats.haste or 0
	local expVal = math_max(stats.expertise or 0, stats.exp or 0)
	local mp5 = stats.mp5 or 0
	local undeadSp = stats.undeadSp or 0
	local undeadAp = stats.undeadAp or 0

	local hitPct = hit * 0.1
	local critPct = crit / 14
	local hastePct = haste * 0.1
	local expPct = expVal * 0.1

	local score = totalPower
	local isCaster = CONST.CASTER_SCHOOLS[schoolKey] == true
	if schoolKey == "melee" or schoolKey == "ranged" then
		score = score + (hitPct * 25) + (critPct * 25) + (hastePct * 20) + (expPct * 20) + (undeadAp * 0.5)
	elseif schoolKey == "tank" then
		score = score + (hitPct * 15) + (critPct * 10) + (expPct * 15)
	elseif schoolKey == "healing" then
		score = score + (critPct * 10) + (hastePct * 10) + (mp5 * 2) + ((stats.int or 0) * 0.3)
	else
		score = score + (hitPct * 14) + (critPct * 10) + (hastePct * 10) + (mp5 * 0.5) + (undeadSp * 0.5) + ((stats.int or 0) * 0.25)
		if wandDps and wandDps > 0 and equipLoc == "INVTYPE_RANGEDRIGHT" and (subClassID == 19 or subClassID == nil) then
			score = score + (wandDps * 0.25)
		end
	end

	local hasUse = (useText ~= nil and useText ~= "")
	if hasUse and equipLoc == "INVTYPE_TRINKET" then
		score = score + 15
	end

	local isSpecialUtility = false
	if wandDps and wandDps > 0 and isCaster then
		isSpecialUtility = true
	elseif (isCaster and undeadSp > 0) or ((schoolKey == "melee" or schoolKey == "ranged") and undeadAp > 0) then
		isSpecialUtility = true
	elseif equipLoc == "INVTYPE_TRINKET" and (hasUse or hit > 0 or crit > 0 or haste > 0 or mp5 > 0 or undeadSp > 0 or undeadAp > 0) then
		isSpecialUtility = true
	end

	local bisInt = (score >= 0) and math_floor(score + 0.5) or -math_floor(-score + 0.5)
	return bisInt, isSpecialUtility,
		(hitPct > 0) and (math_floor(hitPct * 10 + 0.5) / 10) or 0,
		(critPct > 0) and (math_floor(critPct * 10 + 0.5) / 10) or 0,
		(hastePct > 0) and (math_floor(hastePct * 10 + 0.5) / 10) or 0
end

local searchParts = {}

local function buildSearchLower(name, slotLabel, costSource, setName, itemID, stats, wandDps, otherMax, useText, extraText)
	local n = 0
	if name and name ~= "" then n = n + 1; searchParts[n] = name end
	if slotLabel and slotLabel ~= "" then n = n + 1; searchParts[n] = slotLabel end
	if costSource and costSource ~= "" then n = n + 1; searchParts[n] = costSource end
	if setName and setName ~= "" then n = n + 1; searchParts[n] = setName end
	if itemID and itemID > 0 then n = n + 1; searchParts[n] = tostring(itemID) end
	if useText and useText ~= "" then n = n + 1; searchParts[n] = useText end
	if extraText and extraText ~= "" then n = n + 1; searchParts[n] = extraText end
	if wandDps and wandDps > 0 then n = n + 1; searchParts[n] = "wand dps" end
	if type(stats) == "table" then
		if (stats.hit or 0) > 0 then n = n + 1; searchParts[n] = "hit" end
		if (stats.crit or 0) > 0 then n = n + 1; searchParts[n] = "crit" end
		if (stats.haste or 0) > 0 then n = n + 1; searchParts[n] = "haste" end
		if (stats.expertise or 0) > 0 or (stats.exp or 0) > 0 then n = n + 1; searchParts[n] = "expertise" end
		if (stats.int or 0) > 0 then n = n + 1; searchParts[n] = "int" end
		if (stats.sta or 0) > 0 then n = n + 1; searchParts[n] = "sta" end
		if (stats.spi or 0) > 0 then n = n + 1; searchParts[n] = "spi" end
		if (stats.str or 0) > 0 then n = n + 1; searchParts[n] = "str" end
		if (stats.agi or 0) > 0 then n = n + 1; searchParts[n] = "agi" end
		if (stats.mp5 or 0) > 0 then n = n + 1; searchParts[n] = "mp5" end
		if (stats.hp5 or 0) > 0 then n = n + 1; searchParts[n] = "hp5" end
		if (stats.spPen or 0) > 0 then n = n + 1; searchParts[n] = "pen" end
		if (stats.def or 0) > 0 then n = n + 1; searchParts[n] = "def" end
		if (stats.dodge or 0) > 0 then n = n + 1; searchParts[n] = "dodge" end
		if (stats.parry or 0) > 0 then n = n + 1; searchParts[n] = "parry" end
		if (stats.block or 0) > 0 then n = n + 1; searchParts[n] = "block" end
		if (stats.fireRes or 0) > 0 then n = n + 1; searchParts[n] = "fire res" end
		if (stats.frostRes or 0) > 0 then n = n + 1; searchParts[n] = "frost res" end
		if (stats.shadowRes or 0) > 0 then n = n + 1; searchParts[n] = "shadow res" end
		if (stats.natureRes or 0) > 0 then n = n + 1; searchParts[n] = "nature res" end
		if (stats.arcaneRes or 0) > 0 then n = n + 1; searchParts[n] = "arcane res" end
		if (stats.undeadSp or 0) > 0 or (stats.undeadAp or 0) > 0 then n = n + 1; searchParts[n] = "undead" end
		if otherMax and otherMax > 0 then
			if (stats.shadow or 0) > 0 then n = n + 1; searchParts[n] = "shadow" end
			if (stats.fire or 0) > 0 then n = n + 1; searchParts[n] = "fire" end
			if (stats.frost or 0) > 0 then n = n + 1; searchParts[n] = "frost" end
			if (stats.arcane or 0) > 0 then n = n + 1; searchParts[n] = "arcane" end
			if (stats.nature or 0) > 0 then n = n + 1; searchParts[n] = "nature" end
			if (stats.holy or 0) > 0 then n = n + 1; searchParts[n] = "holy" end
		end
	end
	if n == 0 then return "" end
	return string_lower(table_concat(searchParts, " ", 1, n))
end

local function getRowSetName(row)
	local sn = row.setName
	if sn ~= nil then
		return sn
	end
	local sid = row.setID
	if sid and sid > 0 and row.itemID then
		local dm = ns.ArmoryData
		if dm and type(dm.GetSetForItem) == "function" then
			local sr = dm.GetSetForItem(row.itemID)
			if sr and sr.name then
				row.setName = sr.name
				return sr.name
			end
		end
	end
	row.setName = ""
	return ""
end

local function getRowSearchLower(row)
	local hay = row._searchLower
	if hay ~= nil then
		return hay
	end
	local setName = getRowSetName(row)
	hay = buildSearchLower(
		row.name, row.slotLabel, row.costSource, setName, row.itemID,
		row.stats, row.wandDps, row.otherMax, row.useText, row.text
	)
	row._searchLower = hay
	return hay
end

local function finalizeCandidateRow(row, stats, schoolKey)
	local equipLoc = row.equipLoc or ""
	local slotLabel = CONST.EQUIPLOC_LABELS[equipLoc] or ""
	row.slotIDs = CONST.EQUIPLOC_SLOTS[equipLoc] or EMPTY_TABLE
	row.slotLabel = slotLabel
	row._slotLower = CONST.SLOT_LABEL_LOWER[slotLabel] or ""
	row._schoolKey = schoolKey

	local cc = row.costCopper
	local costCopper = (type(cc) == "number" and cc == cc and cc >= 0 and cc ~= math_huge) and math_floor(cc + 0.5) or nil
	row.costCopper = costCopper
	local totalPower = row.totalPower or 0
	if costCopper and costCopper > 0 and totalPower > 0 then
		row.costPerPower = math_floor((costCopper / totalPower) + 0.5)
	end

	local bisScore, isSpecialUtility, hitPct, critPct, hastePct = computeUtilityAndBiSScore(
		stats, schoolKey, totalPower, row.wandDps, row.useText, equipLoc, row.subClassID
	)
	row.bisScore = bisScore
	row.hasSpecialUtility = isSpecialUtility
	row.hitPct = hitPct
	row.critPct = critPct
	row.hastePct = hastePct
	local staV = stats.sta or 0
	local intV = stats.int or 0
	row.sta = (staV >= 0) and math_floor(staV + 0.5) or -math_floor(-staV + 0.5)
	row.int = (intV >= 0) and math_floor(intV + 0.5) or -math_floor(-intV + 0.5)
	-- _searchLower, _nameLower, _setLower, and setName are resolved lazily on demand
	return row
end

local function buildDisplayName(baseName, suffixID, dataMod, fnGetSuffixName)
	local name = baseName or ""
	local fn = fnGetSuffixName or (dataMod and type(dataMod.GetSuffixName) == "function" and dataMod.GetSuffixName) or nil
	if suffixID and suffixID ~= 0 and fn then
		local sfxName = fn(suffixID)
		if type(sfxName) == "string" and sfxName ~= "" then
			if not string_find(string_lower(name), string_lower(sfxName), 1, true) then
				return name .. " " .. sfxName, sfxName
			end
			return name, sfxName
		end
	end
	return name, nil
end

function ArmoryEngine.RefreshRowLiveStats(row, equippedState, schoolKey, classFile, playerLevel, opts)
	if not readable(row) or type(row) ~= "table" then return false end
	local id = finiteNumber(row.itemID)
	if not id or id <= 0 then return false end
	id = math_floor(id)
	if not isItemDataCached(id) then return false end

	local prevTotal = row.totalPower
	local prevBase = row.basePower
	local prevSchool = row.schoolPower
	local prevReqLv = row.reqLv
	local prevName = row.name
	local prevBiS = row.bisScore

	local sfx = finiteNumber(row.suffixID, true) and math_floor(row.suffixID) or 0
	local cItem = readable(_G.C_Item) and type(_G.C_Item) == "table" and _G.C_Item or nil
	local getInfo = (cItem and cItem.GetItemInfo) or _G.GetItemInfo
	if type(getInfo) == "function" then
		local query = (sfx ~= 0 and type(row.link) == "string" and row.link ~= "") and row.link or id
		local okG, gName, gLink, gQual, gIlvl, gMinLv, _, _, _, gEquipLoc, gIcon, _, gCls, gSub = pcall(getInfo, query)
		if okG then
			if readable(gName) and type(gName) == "string" and gName ~= "" then
				local dispName = buildDisplayName(gName, sfx, ns.ArmoryData, nil)
				if dispName ~= "" then
					row.name = dispName
				end
			end
			if readable(gLink) and type(gLink) == "string" and gLink ~= "" and string_find(gLink, "|Hitem:", 1, true) then
				row.link = gLink
			end
			if finiteNumber(gQual) then row.quality = math_floor(gQual) end
			if finiteNumber(gIlvl) and gIlvl > 0 then row.ilvl = math_floor(gIlvl) end
			if finiteNumber(gMinLv) and gMinLv > 0 then row.reqLv = math_floor(gMinLv) end
			if (row.equipLoc == nil or row.equipLoc == "") and readable(gEquipLoc) and type(gEquipLoc) == "string" and gEquipLoc ~= "" then
				row.equipLoc = gEquipLoc
			end
			if (not row.icon or row.icon == ns.QUESTION_ICON or row.icon == 134400) and validIcon(gIcon) then
				row.icon = gIcon
			end
			if row.classID == nil and finiteNumber(gCls) then row.classID = math_floor(gCls) end
			if row.subClassID == nil and finiteNumber(gSub) then row.subClassID = math_floor(gSub) end
		end
	end

	local cf = resolvePlayerClassFile(classFile)
	local sk = (readable(schoolKey) and type(schoolKey) == "string" and schoolKey ~= "")
		and schoolKey or (row._schoolKey or ArmoryEngine.GetDefaultSchool(cf))
	local eq = (readable(equippedState) and type(equippedState) == "table" and type(equippedState.slots) == "table")
		and equippedState or ArmoryEngine.ReadEquippedGear(sk, cf)

	local stats, rec = parseItemStatsDirect(row.link, id, sfx, row.ilvl, false)
	stats = stats or EMPTY_TABLE
	local totalP, baseP, schoolP, otherMax = computeSchoolPowerFast(stats, sk, row.equipLoc or "", row.subClassID)
	local pLv = finiteNumber(playerLevel) and math_floor(playerLevel) or nil
	local delta, targetSlotID, replacedName, enchantLoss, replacedBasePower, replacedEnchantPower
	if sk == "melee" and row.equipLoc == "INVTYPE_WEAPON" and cf and CONST.DUAL_WIELD_CLASSES[cf]
		and not (eq.slots and eq.slots[16] and eq.slots[16].equipLoc == "INVTYPE_2HWEAPON")
		and ((not pLv) or (not CONST.DUAL_WIELD_REQ_LV[cf]) or (pLv >= CONST.DUAL_WIELD_REQ_LV[cf])) then
		local ohPwr = computeSchoolPowerFast(stats, "melee", "INVTYPE_WEAPON", row.subClassID, true)
		local inc = resolveIncludeEnchantsOpt(opts)
		local p16 = slotBaselinePowers(eq.slots and eq.slots[16], inc)
		local p17 = slotBaselinePowers(eq.slots and eq.slots[17], inc)
		if (ohPwr - p17) > (totalP - p16) then
			delta, targetSlotID, replacedName, enchantLoss, replacedBasePower, replacedEnchantPower =
				computeSlotDeltaFromEquipped(row.equipLoc, ohPwr, eq, id, cf, 17, pLv, opts)
		else
			delta, targetSlotID, replacedName, enchantLoss, replacedBasePower, replacedEnchantPower =
				computeSlotDeltaFromEquipped(row.equipLoc, totalP, eq, id, cf, 16, pLv, opts)
		end
	else
		delta, targetSlotID, replacedName, enchantLoss, replacedBasePower, replacedEnchantPower =
			computeSlotDeltaFromEquipped(row.equipLoc, totalP, eq, id, cf, nil, pLv, opts)
	end

	row.stats = stats
	row.wandDps = resolveWandDps(rec, stats, row.equipLoc or "", row.subClassID) or row.wandDps
	row.basePower = baseP
	row.schoolPower = schoolP
	row.totalPower = totalP
	row.otherMax = otherMax
	row.delta = delta
	row.targetSlotID = targetSlotID
	row.replacedName = replacedName
	row.enchantLoss = (enchantLoss == true)
	row.replacedBasePower = replacedBasePower or 0
	row.replacedEnchantPower = replacedEnchantPower or 0
	row.costPerPower = nil
	finalizeCandidateRow(row, stats, sk)
	row.substatsText = nil
	row.otherSchoolsText = nil
	row._searchLower = nil
	row._nameLower = nil
	row._needsLiveStats = false

	return (prevTotal ~= row.totalPower)
		or (prevBase ~= row.basePower)
		or (prevSchool ~= row.schoolPower)
		or (prevReqLv ~= row.reqLv)
		or (prevName ~= row.name)
		or (prevBiS ~= row.bisScore)
end

local function buildLinkForCandidate(itemID, itemLevel, suffixID, dataMod, fnBuildLink)
	if not suffixID or suffixID == 0 then
		return "item:" .. tostring(itemID)
	end
	local fn = fnBuildLink or (dataMod and type(dataMod.BuildLink) == "function" and dataMod.BuildLink) or nil
	if fn then
		local lnk = fn(itemID, itemLevel or 0, suffixID)
		if type(lnk) == "string" and lnk ~= "" then
			return lnk
		end
	end
	return "item:" .. tostring(itemID)
end

local function shouldSkipItemIDForBuild(idxState, iid)
	local fnGetItem = idxState.fnGetItem
	local rec = fnGetItem and fnGetItem(iid) or nil
	if type(rec) == "table" then
		local eq = rec.equipLoc
		if not eq or eq == "" or not CONST.EQUIPLOC_SLOTS[eq] or CONST.COSMETIC_EQUIPLOCS[eq] then
			return true, rec
		end
		if idxState.filterByClass and not isAttrsClassAble(idxState.classFile, idxState.classID, rec.allowClass, rec.cid, rec.sub, eq, nil) then
			return true, rec
		end
		return false, rec
	end
	local deMeta = ns.DE_ITEM_META and ns.DE_ITEM_META[iid] or nil
	if deMeta then
		local eq = deMeta.eq
		if eq and eq ~= "" then
			if not CONST.EQUIPLOC_SLOTS[eq] or CONST.COSMETIC_EQUIPLOCS[eq] then
				return true, nil
			end
			if idxState.filterByClass and not isAttrsClassAble(idxState.classFile, idxState.classID, nil, deMeta.c, deMeta.sc, eq, nil) then
				return true, nil
			end
		elseif deMeta.c and deMeta.c ~= 2 and deMeta.c ~= 4 then
			return true, nil
		end
	end
	return false, nil
end

local function collapseOneAHFields(idxState, vKey, iid, rawIlvl, sfx, price, isLive, rec)
	local recIlvl = rec and rec.ilvl or 0
	local staticIlvl = (recIlvl > 0) and math_floor(recIlvl) or 0
	local canonIlvl = (rawIlvl > 0 and rawIlvl ~= staticIlvl) and rawIlvl or staticIlvl
	local normKey
	local iidStr = nil
	local sfxStr = nil
	if sfx == 0 and canonIlvl == staticIlvl then
		normKey = iid
	else
		iidStr = tostring(iid)
		sfxStr = (sfx == 0) and "0" or tostring(sfx)
		normKey = iidStr .. ":" .. tostring(canonIlvl) .. ":" .. sfxStr
	end

	local existing = idxState.ahCollapsed[normKey]
	if not existing then
		local item = {
			key = vKey,
			itemID = iid,
			iidStr = iidStr,
			canonIlvl = canonIlvl,
			suffixID = sfx,
			sfxStr = sfxStr,
			price = price,
			isLive = isLive,
			rec = rec,
		}
		idxState.ahCollapsed[normKey] = item
		local list = idxState.ahList
		list[#list + 1] = item
		idxState.variantCountByItem[iid] = (idxState.variantCountByItem[iid] or 0) + 1
		existing = item
	elseif (isLive and not existing.isLive) or (isLive == existing.isLive and price < existing.price) then
		existing.key = vKey
		existing.price = price
		existing.isLive = isLive
	end

	idxState.ahByVariantKey[vKey] = existing

	if sfx == 0 then
		local prev = idxState.minAHByBaseItem[iid]
		if not prev or (existing.isLive and not prev.isLive) or (existing.isLive == prev.isLive and existing.price < prev.price) then
			idxState.minAHByBaseItem[iid] = existing
		end
	else
		iidStr = iidStr or tostring(iid)
		sfxStr = sfxStr or tostring(sfx)
		local isKey = iidStr .. ":" .. sfxStr
		local prevIS = idxState.ahByItemSuffix[isKey]
		if not prevIS or (existing.isLive and not prevIS.isLive) or (existing.isLive == prevIS.isLive and existing.price < prevIS.price) then
			idxState.ahByItemSuffix[isKey] = existing
		end
	end
end

local function collapseOneRawAHEntry(idxState, vKey, raw, completeSeq)
	if raw == nil or type(vKey) ~= "string" then
		return
	end
	local iid, rawIlvl, sfx
	local c1 = string_find(vKey, ":", 1, true)
	if not c1 then
		iid = tonumber(vKey)
		rawIlvl, sfx = 0, 0
	else
		iid = tonumber(vKey:sub(1, c1 - 1))
		local c2 = string_find(vKey, ":", c1 + 1, true)
		if c2 then
			rawIlvl = tonumber(vKey:sub(c1 + 1, c2 - 1)) or 0
			sfx = tonumber(vKey:sub(c2 + 1)) or 0
		else
			local fnParseKey = idxState.fnParseKey
			if fnParseKey then
				iid, rawIlvl, sfx = fnParseKey(vKey)
			end
		end
	end
	if type(iid) ~= "number" or iid <= 0 then
		return
	end
	iid = math_floor(iid)
	local skip, rec = shouldSkipItemIDForBuild(idxState, iid)
	if skip then
		return
	end
	local price, seenSeq
	if type(raw) == "string" then
		local p1 = string_find(raw, ":", 1, true)
		if p1 then
			price = tonumber(raw:sub(1, p1 - 1))
			local p2 = string_find(raw, ":", p1 + 1, true)
			seenSeq = p2 and tonumber(raw:sub(p1 + 1, p2 - 1)) or tonumber(raw:sub(p1 + 1))
		else
			price = tonumber(raw)
			seenSeq = 0
		end
	else
		local fnUnpack = idxState.fnUnpackEntry
		if fnUnpack then
			price, seenSeq = fnUnpack(raw)
		end
	end
	if type(price) ~= "number" or price ~= price or price <= 0 or price == math_huge then
		return
	end
	rawIlvl = (type(rawIlvl) == "number" and rawIlvl > 0) and math_floor(rawIlvl) or 0
	sfx = (type(sfx) == "number" and sfx == sfx) and math_floor(sfx) or 0
	local isLive = ((type(seenSeq) == "number" and seenSeq or 0) == (completeSeq or 0))
	collapseOneAHFields(idxState, vKey, iid, rawIlvl, sfx, price, isLive, rec)
end

local function collapseOneAHEntry(idxState, vKey, entry)
	if not readable(entry) or type(entry) ~= "table" then
		return
	end
	local iid = finiteNumber(entry.itemID) and math_floor(entry.itemID) or nil
	local price = finiteNumber(entry.price)
	if not iid or iid <= 0 or not price or price <= 0 then
		return
	end
	local skip, rec = shouldSkipItemIDForBuild(idxState, iid)
	if skip then
		return
	end
	local rawIlvl = finiteNumber(entry.itemLevel) and math_floor(entry.itemLevel) or 0
	local sfx = finiteNumber(entry.suffixID, true) and math_floor(entry.suffixID) or 0
	collapseOneAHFields(idxState, vKey, iid, rawIlvl, sfx, price, entry.isLive == true, rec)
end

local function isWishedKey(wishlist, key, baseKey, suffixID)
	if key and wishlist[key] == true then return true end
	if suffixID ~= nil and suffixID ~= 0 then
		if key and wishlist[key .. ":roll"] == true then return true end
		return false
	end
	return (baseKey ~= nil and wishlist[baseKey] == true)
end

local function processStage1AItem(st, item)
	local iid = item.itemID
	local sfx = item.suffixID
	local vKey = item.key
	local dataMod = st.dataMod
	local rec = item.rec
	local fromRec = (rec ~= nil)
	if not fromRec then
		local fnGetItem = st.fnGetItem
		rec = fnGetItem and fnGetItem(iid) or nil
	end
	local equipLoc, ilvl, reqLv, quality, name, icon, allowClass, classID, subClassID, setID, bop, profSkill, profReq, prof, useText, wandDps
	if rec and (rec.equipLoc or "") ~= "" then
		equipLoc = rec.equipLoc
		allowClass = rec.allowClass
		classID = rec.cid
		subClassID = rec.sub
		if not fromRec then
			if not CONST.EQUIPLOC_SLOTS[equipLoc] or CONST.COSMETIC_EQUIPLOCS[equipLoc] then
				return
			end
			if st.filterByClass and not isAttrsClassAble(st.classFile, st.classID, allowClass, classID, subClassID, equipLoc, nil) then
				return
			end
		end
		ilvl = rec.ilvl or 0
		reqLv = rec.reqLv or 0
		quality = rec.q or 1
		name = rec.name or ("Item #" .. (item.iidStr or tostring(iid)))
		icon = (fastValidIcon(rec.icon) and rec.icon) or resolveFastIcon(iid) or ns.QUESTION_ICON or 134400
		local rSet = rec.setID
		setID = (rSet and rSet > 0) and math_floor(rSet) or 0
		bop = (rec.bop == true) or (ns.ITEM_BOP and ns.ITEM_BOP[iid] == true) or false
		local rPS = rec.profSkill
		profSkill = (rPS and rPS > 0) and math_floor(rPS) or 0
		local rPR = rec.profReq
		profReq = (rPR and rPR > 0) and math_floor(rPR) or 0
		prof = (profSkill > 0) and CONST.SKILLLINE_TO_PROF[profSkill] or nil
		useText = (rec.useText and rec.useText ~= "") and rec.useText or nil
		local rWD = rec.wandDps
		wandDps = (rWD and rWD > 0) and rWD or nil
	else
		local info = resolveItemBasicInfo(iid, nil, true)
		equipLoc = info.equipLoc
		if equipLoc == "" or not CONST.EQUIPLOC_SLOTS[equipLoc] or CONST.COSMETIC_EQUIPLOCS[equipLoc] then
			return
		end
		allowClass, classID, subClassID, setID = info.allowClass, info.classID, info.subClassID, info.setID
		if st.filterByClass and not isAttrsClassAble(st.classFile, st.classID, allowClass, classID, subClassID, equipLoc, nil) then
			return
		end
		ilvl, reqLv, quality, name = info.ilvl, info.reqLv, info.quality, info.name
		icon = fastValidIcon(info.icon) and info.icon or ns.QUESTION_ICON or 134400
		bop, profSkill, profReq, prof, useText, wandDps = info.bop, info.profSkill, info.profReq, info.prof, info.useText, info.wandDps
	end
	local effIlvl = (item.canonIlvl > 0) and item.canonIlvl or ilvl
	local iidStr = item.iidStr or tostring(iid)
	local lnk = (sfx == 0) and ("item:" .. iidStr) or buildLinkForCandidate(iid, effIlvl, sfx, dataMod, st.fnBuildLink)
	local stats
	if rec and sfx == 0 then
		stats = (rec.dynFlags and rec.dynFlags > 0) and refineDynItemStats(iid, rec, rec.stats) or (rec.stats or EMPTY_TABLE)
	else
		stats, rec = parseItemStatsDirect(lnk, iid, sfx, effIlvl, false)
	end
	local totalP, baseP, schoolP, otherMax = computeSchoolPowerFast(stats, st.schoolKey, equipLoc, subClassID)
	local delta, targetSlotID, replacedName, enchantLoss, replacedBasePower, replacedEnchantPower =
		computeDeltaFromSpec(st.slotDeltaSpec, equipLoc, totalP, iid, stats, subClassID)
	local dispName, sfxName
	if sfx ~= 0 then
		dispName, sfxName = buildDisplayName(name, sfx, dataMod, st.fnGetSuffixName)
	else
		dispName, sfxName = name, nil
	end
	wandDps = resolveWandDps(rec, stats, equipLoc, subClassID) or wandDps
	local needsLive = (sfx == 0) and ((rec and rec.dynFlags == 3) or (not rec)) and (not isItemDataCached(iid))
	local row = finalizeCandidateRow({
		key = vKey,
		variantKey = vKey,
		baseKey = iidStr,
		itemID = iid,
		itemLevel = effIlvl,
		suffixID = sfx,
		suffixName = sfxName,
		name = dispName,
		link = lnk,
		icon = icon,
		quality = quality,
		equipLoc = equipLoc,
		reqLv = reqLv,
		ilvl = effIlvl or 0,
		kind = "ah",
		costSource = item.isLive and "AH" or "Saved AH",
		isLive = item.isLive == true,
		isBoP = bop == true,
		_needsLiveStats = needsLive,
		prof = prof,
		profSkill = profSkill,
		itemProfSkill = profSkill,
		profReq = profReq,
		favorCost = 0,
		ahPrice = item.price,
		costCopper = item.price,
		basePower = baseP,
		schoolPower = schoolP,
		totalPower = totalP,
		otherMax = otherMax,
		delta = delta,
		targetSlotID = targetSlotID,
		replacedName = replacedName,
		enchantLoss = enchantLoss == true,
		replacedBasePower = replacedBasePower or 0,
		replacedEnchantPower = replacedEnchantPower or 0,
		setID = setID,
		variantCount = st.variantCountByItem[iid] or 1,
		allowClass = allowClass,
		classID = classID,
		subClassID = subClassID,
		stats = stats,
		useText = useText,
		wandDps = wandDps,
		isWishlisted = st.hasWishlist and isWishedKey(st.wishlist, vKey, iidStr, sfx) or false,
	}, stats, st.schoolKey)

	local rows = st.rows
	rows[#rows + 1] = row
	st.emittedAHKeys[vKey] = row
	st.emittedAHKeys[iidStr .. ":" .. (item.sfxStr or tostring(sfx))] = row
	st.counts.ah = st.counts.ah + 1
	if sfx == 0 and not st.rowByBaseItem[iid] then
		st.rowByBaseItem[iid] = row
		st.emittedBaseItem[iid] = true
	end
end

local function processStage1BRecipe(st, r)
	local rawOut = r.outputItemID
	local outID = (type(rawOut) == "number" and rawOut > 0) and math_floor(rawOut) or nil
	if not outID or st.seenCraftItem[outID] then
		return 1
	end
	local dataMod = st.dataMod
	local fnGetItem = st.fnGetItem
	local rec = fnGetItem and fnGetItem(outID) or nil
	local deMeta = ns.DE_ITEM_META and ns.DE_ITEM_META[outID] or nil
	local cls = (rec and rec.cid) or (deMeta and deMeta.c)
		or (type(ns.ResolveItemClassID) == "function" and ns.ResolveItemClassID(outID)) or nil
	local equipLoc = (rec and rec.equipLoc) or (deMeta and deMeta.eq) or ""
	local info = nil
	if equipLoc == "" and (cls == 2 or cls == 4) then
		info = resolveItemBasicInfo(outID, nil, true)
		equipLoc = info.equipLoc
	end
	if not ((cls == 2 or cls == 4 or (rec and equipLoc ~= "")) and equipLoc ~= ""
		and CONST.EQUIPLOC_SLOTS[equipLoc] and not CONST.COSMETIC_EQUIPLOCS[equipLoc]) then
		return 1
	end

	-- Pre-filter off-class recipes BEFORE resolveItemBasicInfo / Pricing / GetCraftSuffixPool / stats cloning
	if st.filterByClass then
		if rec then
			if not isAttrsClassAble(st.classFile, st.classID, rec.allowClass, rec.cid, rec.sub, equipLoc, nil) then
				st.seenCraftItem[outID] = true
				return 1
			end
		elseif info then
			if not isAttrsClassAble(st.classFile, st.classID, info.allowClass, info.classID, info.subClassID, equipLoc, nil) then
				st.seenCraftItem[outID] = true
				return 1
			end
		elseif deMeta and not isAttrsClassAble(st.classFile, st.classID, nil, deMeta.c, deMeta.sc, equipLoc, nil) then
			st.seenCraftItem[outID] = true
			return 1
		end
	end

	st.seenCraftItem[outID] = true
	local infoName, infoIlvl, infoReqLv, infoQual, infoIcon, infoAllowClass, infoClassID, infoSubClassID
	local infoSetID, infoBoP, infoProfSkill, infoProfReq, infoProf, infoUseText, infoWandDps
	if rec and rec.name and rec.name ~= "" and (rec.equipLoc or "") ~= "" then
		infoName = rec.name
		infoIlvl = rec.ilvl or 0
		infoReqLv = rec.reqLv or 0
		infoQual = rec.q or 1
		infoIcon = (fastValidIcon(rec.icon) and rec.icon) or resolveFastIcon(outID) or ns.QUESTION_ICON or 134400
		infoAllowClass = rec.allowClass
		infoClassID = rec.cid
		infoSubClassID = rec.sub
		infoSetID = (rec.setID and rec.setID > 0) and math_floor(rec.setID) or 0
		infoBoP = (rec.bop == true)
		infoProfSkill = (rec.profSkill and rec.profSkill > 0) and math_floor(rec.profSkill) or 0
		infoProfReq = (rec.profReq and rec.profReq > 0) and math_floor(rec.profReq) or 0
		infoProf = (infoProfSkill > 0) and CONST.SKILLLINE_TO_PROF[infoProfSkill] or nil
		infoUseText = (rec.useText and rec.useText ~= "") and rec.useText or nil
		infoWandDps = (rec.wandDps and rec.wandDps > 0) and rec.wandDps or nil
	else
		info = info or resolveItemBasicInfo(outID, nil, true)
		if st.filterByClass and not rec and not isAttrsClassAble(st.classFile, st.classID, info.allowClass, info.classID, info.subClassID, equipLoc, nil) then
			return 1
		end
		infoName, infoIlvl, infoReqLv, infoQual = info.name, info.ilvl or 0, info.reqLv or 0, info.quality or 1
		infoIcon = fastValidIcon(info.icon) and info.icon or ns.QUESTION_ICON or 134400
		infoAllowClass, infoClassID, infoSubClassID = info.allowClass, info.classID, info.subClassID
		infoSetID, infoBoP, infoProfSkill, infoProfReq = info.setID or 0, info.bop, info.profSkill or 0, info.profReq or 0
		infoProf, infoUseText, infoWandDps = info.prof, info.useText, info.wandDps
	end

	local isBoP = (ns.ITEM_BOP and ns.ITEM_BOP[outID] == true) or infoBoP
	local isCamp = (r.source == "camp" or r.acqType == "camp")
	local favorCost = isCamp and (type(r.favorCost) == "number" and r.favorCost > 0 and r.favorCost or 0) or 0
	local estFavorGold = (favorCost > 0 and st.bestPricePerFavor)
		and math_floor(favorCost * st.bestPricePerFavor + 0.5) or nil
	local craftCost = computeRecipeCraftCost(r, st.econKey, st.reagentCostCache)
	local baseAH = st.minAHByBaseItem[outID]
	local ahPrice = baseAH and baseAH.price or nil
	local recipeSpellID = (type(r.spellID) == "number" and r.spellID > 0) and r.spellID or nil
	local effProf = (type(r.prof) == "string" and r.prof ~= "") and r.prof or infoProf

	local fnPool = st.fnGetCraftSuffixPool
	local pool = fnPool and fnPool(outID) or nil
	local hasPool = type(pool) == "table"
		and type(pool.count) == "number" and pool.count > 0
		and type(pool.suffixes) == "table" and #pool.suffixes > 0

	local outIDStr = tostring(outID)
	local baseLink = "item:" .. outIDStr
	local baseStats
	if rec then
		baseStats = (rec.dynFlags and rec.dynFlags > 0) and refineDynItemStats(outID, rec, rec.stats) or (rec.stats or EMPTY_TABLE)
	else
		baseStats = parseItemStatsDirect(baseLink, outID, 0, infoIlvl, false)
	end
	local baseTotalP, baseBaseP, baseSchoolP, baseOtherMax =
		computeSchoolPowerFast(baseStats, st.schoolKey, equipLoc, infoSubClassID)
	local wandDps = resolveWandDps(rec, baseStats, equipLoc, infoSubClassID) or infoWandDps
	local rows = st.rows

	if hasPool then
		local rollN = math_floor(pool.count)
		local rollChanceText = "1/" .. tostring(rollN)
		local expRollCost = craftCost and (rollN * craftCost) or nil
		local fnSfxStats = st.fnGetSuffixStats
		for sIdx = 1, #pool.suffixes do
			local sfxEntry = pool.suffixes[sIdx]
			if type(sfxEntry) == "table" then
				local rawSfx = sfxEntry.suffixID
				local sfxID = (type(rawSfx) == "number" and rawSfx == rawSfx) and math_floor(rawSfx) or 0
				if sfxID ~= 0 then
					local mergedStats = cloneStats(baseStats)
					if type(sfxEntry.stats) == "table" then
						addStatsInPlace(mergedStats, sfxEntry.stats)
					elseif fnSfxStats then
						local sS = fnSfxStats(outID, sfxID, infoIlvl)
						if type(sS) == "table" then
							addStatsInPlace(mergedStats, sS)
						end
					end
					local sfxTotalP, sfxBaseP, sfxSchoolP, sfxOtherMax =
						computeSchoolPowerFast(mergedStats, st.schoolKey, equipLoc, infoSubClassID)
					local vKey = makeVariantKey(outID, infoIlvl, sfxID)
					local isKey = outIDStr .. ":" .. tostring(sfxID)
					local wished = st.hasWishlist and isWishedKey(st.wishlist, vKey, nil, sfxID) or false
					if sfxTotalP > baseTotalP or wished then
						local hasPrimaryAH = (st.emittedAHKeys[vKey] ~= nil or st.emittedAHKeys[isKey] ~= nil)
						local rollKey = hasPrimaryAH and (vKey .. ":roll") or vKey
						local matchedAH = st.ahByVariantKey[vKey] or st.ahByItemSuffix[isKey]
						local rollLink = buildLinkForCandidate(outID, infoIlvl, sfxID, dataMod, st.fnBuildLink)
						local dispName, sfxName = buildDisplayName(infoName, sfxID, dataMod, st.fnGetSuffixName)
						local delta, targetSlotID, replacedName, enchantLoss, replacedBasePower, replacedEnchantPower =
							computeDeltaFromSpec(st.slotDeltaSpec, equipLoc, sfxTotalP, outID, mergedStats, infoSubClassID)
						local row = finalizeCandidateRow({
							key = rollKey,
							variantKey = vKey,
							baseKey = outIDStr,
							itemID = outID,
							itemLevel = infoIlvl,
							suffixID = sfxID,
							suffixName = sfxName,
							name = dispName,
							link = rollLink,
							icon = infoIcon,
							quality = infoQual,
							equipLoc = equipLoc,
							reqLv = infoReqLv,
							ilvl = infoIlvl,
							kind = "craft_roll",
							costSource = "Roll " .. rollChanceText,
							isLive = matchedAH and (matchedAH.isLive == true) or false,
							isBoP = isBoP == true,
							_hasPrimaryAHRow = hasPrimaryAH,
							prof = effProf,
							profSkill = r.skill,
							itemProfSkill = infoProfSkill,
							profReq = infoProfReq,
							favorCost = favorCost,
							estFavorGold = estFavorGold,
							craftCost = craftCost,
							expectedRollCost = expRollCost,
							ahPrice = matchedAH and matchedAH.price or nil,
							costCopper = expRollCost,
							rollCount = rollN,
							rollChanceText = rollChanceText,
							basePower = sfxBaseP,
							schoolPower = sfxSchoolP,
							totalPower = sfxTotalP,
							otherMax = sfxOtherMax,
							delta = delta,
							targetSlotID = targetSlotID,
							replacedName = replacedName,
							enchantLoss = enchantLoss == true,
							replacedBasePower = replacedBasePower or 0,
							replacedEnchantPower = replacedEnchantPower or 0,
							setID = infoSetID,
							variantCount = st.variantCountByItem[outID] or 0,
							allowClass = infoAllowClass,
							classID = infoClassID,
							subClassID = infoSubClassID,
							recipe = r,
							recipeSpellID = recipeSpellID,
							stats = mergedStats,
							useText = infoUseText,
							wandDps = wandDps,
							isWishlisted = wished,
						}, mergedStats, st.schoolKey)
						rows[#rows + 1] = row
						st.counts.craft_roll = st.counts.craft_roll + 1
					end
				end
			end
		end
	end

	-- Emit base "favor" or "crafted" row (or annotate existing base AH row without clobbering kind="ah")
	if not hasPool or baseTotalP > 0 or isCamp then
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

		local existingAH = st.rowByBaseItem[outID]
		if existingAH and not isCamp then
			existingAH.prof = effProf
			existingAH.profSkill = r.skill
			existingAH.craftCost = craftCost
			existingAH.altCraftCost = craftCost
			existingAH.altRecipe = r
			existingAH.altRecipeSpellID = recipeSpellID
			if craftCost and craftCost > 0 and (not existingAH.costCopper or craftCost < existingAH.costCopper) then
				existingAH.costCopper = math_floor(craftCost + 0.5)
				existingAH.costSource = "Craft / AH"
				local tp = existingAH.totalPower or 0
				if tp > 0 then
					existingAH.costPerPower = math_floor((existingAH.costCopper / tp) + 0.5)
				else
					existingAH.costPerPower = nil
				end
				existingAH._searchLower = nil
			end
		else
			local chosenCost = totalCraftOrFavor
			local costSrc = isCamp and "Favor" or "Craft"
			if ahPrice and not isBoP and (not chosenCost or ahPrice < chosenCost) then
				chosenCost = ahPrice
				costSrc = isCamp and "AH / Favor" or "AH / Craft"
			end
			local vKey = outIDStr
			local isDupAH = (existingAH ~= nil and isCamp)
			local rowKey = isDupAH and (vKey .. ":favor") or vKey
			local delta, targetSlotID, replacedName, enchantLoss, replacedBasePower, replacedEnchantPower =
				computeDeltaFromSpec(st.slotDeltaSpec, equipLoc, baseTotalP, outID, baseStats, infoSubClassID)
			local row = finalizeCandidateRow({
				key = rowKey,
				variantKey = vKey,
				baseKey = outIDStr,
				itemID = outID,
				itemLevel = infoIlvl,
				suffixID = 0,
				name = infoName,
				link = baseLink,
				icon = infoIcon,
				quality = infoQual,
				equipLoc = equipLoc,
				reqLv = infoReqLv,
				ilvl = infoIlvl,
				kind = kind,
				costSource = costSrc,
				isLive = baseAH and (baseAH.isLive == true) or false,
				isBoP = isBoP == true,
				_hasPrimaryAHRow = isDupAH,
				prof = effProf,
				profSkill = r.skill,
				itemProfSkill = infoProfSkill,
				profReq = infoProfReq,
				favorCost = favorCost,
				estFavorGold = estFavorGold,
				craftCost = craftCost,
				ahPrice = ahPrice,
				costCopper = chosenCost,
				basePower = baseBaseP,
				schoolPower = baseSchoolP,
				totalPower = baseTotalP,
				otherMax = baseOtherMax,
				delta = delta,
				targetSlotID = targetSlotID,
				replacedName = replacedName,
				enchantLoss = enchantLoss == true,
				replacedBasePower = replacedBasePower or 0,
				replacedEnchantPower = replacedEnchantPower or 0,
				setID = infoSetID,
				variantCount = st.variantCountByItem[outID] or 0,
				allowClass = infoAllowClass,
				classID = infoClassID,
				subClassID = infoSubClassID,
				recipe = r,
				recipeSpellID = recipeSpellID,
				stats = baseStats,
				useText = infoUseText,
				wandDps = wandDps,
				isWishlisted = st.hasWishlist and isWishedKey(st.wishlist, rowKey, outIDStr, 0) or false,
			}, baseStats, st.schoolKey)
			rows[#rows + 1] = row
			st.emittedBaseItem[outID] = true
			if isCamp then
				st.counts.favor = st.counts.favor + 1
			else
				st.counts.crafted = st.counts.crafted + 1
			end
		end
	end
	return hasPool and (1 + #pool.suffixes) or 1
end

local function processStage1CItem(st, iid, rec)
	if st.emittedBaseItem[iid] or st.seenCraftItem[iid] or type(rec) ~= "table" then
		return
	end
	local equipLoc = rec.equipLoc or ""
	if equipLoc == "" or not CONST.EQUIPLOC_SLOTS[equipLoc] or CONST.COSMETIC_EQUIPLOCS[equipLoc] then
		return
	end
	-- Pre-filter off-class DB2 items BEFORE stats/power/row creation
	if st.filterByClass and not isAttrsClassAble(st.classFile, st.classID, rec.allowClass, rec.cid, rec.sub, equipLoc, nil) then
		return
	end

	-- Pre-skip statless non-set, non-wished, non-wand, non-use-trinket items BEFORE refineDynItemStats / ComputeSchoolPowerValues
	local rawStats = rec.stats
	local hasRawStats = (type(rawStats) == "table" and next(rawStats) ~= nil)
	local hasSet = (rec.setID ~= nil and rec.setID > 0)
	local useText = (type(rec.useText) == "string" and rec.useText ~= "") and rec.useText or nil
	local rawWand = rec.wandDps
	local hasWand = (type(rawWand) == "number" and rawWand > 0)
	local hasDyn = (type(rec.dynFlags) == "number" and rec.dynFlags > 0)
	local vKey = nil
	local wished = false
	if st.hasWishlist then
		vKey = tostring(iid)
		wished = (st.wishlist[vKey] == true)
	end
	if not hasRawStats and not hasSet and not wished and not hasWand and not hasDyn
		and not (equipLoc == "INVTYPE_TRINKET" and useText ~= nil) then
		return
	end

	local stats = hasDyn and refineDynItemStats(iid, rec, rawStats or EMPTY_TABLE) or (rawStats or EMPTY_TABLE)
	local totalP, baseP, schoolP, otherMax = computeSchoolPowerFast(stats, st.schoolKey, equipLoc, rec.sub)
	local wandDps = resolveWandDps(rec, stats, equipLoc, rec.sub)
	local isCaster = st.isCasterSchool
	local isSpecialKeep = (wandDps ~= nil and wandDps > 0 and isCaster)
		or (isCaster and (stats.undeadSp or 0) > 0)
		or ((st.schoolKey == "melee" or st.schoolKey == "ranged") and (stats.undeadAp or 0) > 0)
		or (equipLoc == "INVTYPE_TRINKET" and (
			useText ~= nil or (stats.hit or 0) > 0 or (stats.crit or 0) > 0
			or (stats.haste or 0) > 0 or (stats.mp5 or 0) > 0
			or (stats.undeadSp or 0) > 0 or (stats.undeadAp or 0) > 0
		))

	if totalP <= 0 and not hasSet and not wished and not isSpecialKeep then
		return
	end

	if not vKey then
		vKey = tostring(iid)
	end
	local isBoP = (rec.bop == true) or (ns.ITEM_BOP and ns.ITEM_BOP[iid] == true) or false
	local lnk = "item:" .. vKey
	local delta, targetSlotID, replacedName, enchantLoss, replacedBasePower, replacedEnchantPower =
		computeDeltaFromSpec(st.slotDeltaSpec, equipLoc, totalP, iid, stats, rec.sub)
	local vendorCost = nil
	local nsItem = ns.ITEMS and ns.ITEMS[iid]
	if nsItem then
		local vp = nsItem.vendorPrice
		if type(vp) == "number" and vp > 0 then
			vendorCost = vp
		end
	end
	-- Companion MerchantMaster_MarketData / Live AH price fallback for fixed-stat BoEs
	local mktPrice, mktIsLive = nil, false
	local qLive = st.fnQueryLiveAH
	local qSnap = st.fnQueryLocalSnapshot
	if not isBoP and st.econKey and (qLive or qSnap) and not (st.fnGetItemSuffixPool and st.fnGetItemSuffixPool(iid)) then
		local liveVal, liveRec, snapVal, snapRec
		if qLive then
			local lv, lr = qLive(iid, st.econKey)
			liveVal = finiteNumber(lv)
			if readable(lr) and type(lr) == "table" then liveRec = lr end
		end
		if qSnap then
			local sv, sr = qSnap(iid, st.econKey)
			snapVal = finiteNumber(sv)
			if readable(sr) and type(sr) == "table" then snapRec = sr end
		end
		local liveAt = (liveRec and finiteNumber(liveRec.at)) or 0
		local snapAt = (snapRec and finiteNumber(snapRec.updatedAt)) or 0
		local liveAbsent = (liveRec and readable(liveRec.absent) and liveRec.absent == true) or false
		if liveAbsent and liveAt >= snapAt then
			mktPrice = nil
		elseif snapVal and snapVal > 0 and (not liveVal or liveVal <= 0 or snapAt > liveAt) then
			mktPrice = snapVal
		elseif liveVal and liveVal > 0 then
			mktPrice = liveVal
			mktIsLive = true
		end
	end
	local effCost, effCostSrc = vendorCost, (vendorCost and "Vendor" or (isBoP and "BoP / Drop" or "World / Drop"))
	if mktPrice and mktPrice > 0 and (not effCost or mktPrice < effCost) then
		effCost = mktPrice
		effCostSrc = mktIsLive and "Live AH" or "AH"
	end
	local dbIcon = (fastValidIcon(rec.icon) and rec.icon) or resolveFastIcon(iid) or ns.QUESTION_ICON or 134400
	local rPS = rec.profSkill
	local itemProfSkill = (type(rPS) == "number" and rPS > 0) and math_floor(rPS) or 0
	local rPR = rec.profReq
	local profReq = (type(rPR) == "number" and rPR > 0) and math_floor(rPR) or 0
	local prof = (itemProfSkill > 0) and CONST.SKILLLINE_TO_PROF[itemProfSkill] or nil
	local needsLive = (rec.dynFlags == 3) and (not isItemDataCached(iid))

	local row = finalizeCandidateRow({
		key = vKey,
		variantKey = vKey,
		baseKey = vKey,
		itemID = iid,
		itemLevel = rec.ilvl or 0,
		suffixID = 0,
		name = rec.name or ("Item #" .. vKey),
		link = lnk,
		icon = dbIcon,
		quality = rec.q or 1,
		equipLoc = equipLoc,
		reqLv = rec.reqLv or 0,
		ilvl = rec.ilvl or 0,
		kind = "db_item",
		costSource = effCostSrc,
		isLive = mktIsLive,
		isBoP = isBoP,
		_needsLiveStats = needsLive,
		prof = prof,
		itemProfSkill = itemProfSkill,
		profReq = profReq,
		favorCost = 0,
		ahPrice = mktPrice,
		costCopper = effCost,
		basePower = baseP,
		schoolPower = schoolP,
		totalPower = totalP,
		otherMax = otherMax,
		delta = delta,
		targetSlotID = targetSlotID,
		replacedName = replacedName,
		enchantLoss = enchantLoss == true,
		replacedBasePower = replacedBasePower or 0,
		replacedEnchantPower = replacedEnchantPower or 0,
		setID = rec.setID or 0,
		variantCount = st.variantCountByItem[iid] or 0,
		allowClass = rec.allowClass,
		classID = rec.cid,
		subClassID = rec.sub,
		stats = stats,
		useText = useText,
		wandDps = wandDps,
		isWishlisted = wished,
	}, stats, st.schoolKey)
	local rows = st.rows
	rows[#rows + 1] = row
	st.emittedBaseItem[iid] = true
	st.counts.db_item = st.counts.db_item + 1
end

local function createBuildState(ctx, skipCollapse)
	ctx = (readable(ctx) and type(ctx) == "table") and ctx or {}
	local dataMod = ns.ArmoryData
	local dbMod = ns.ArmoryDB

	local classFile = resolvePlayerClassFile(ctx.playerClass or ctx.classFile)
	local classID = classFile and CONST.CLASS_FILE_TO_ID[classFile] or nil
	local rawWearScope = (readable(ctx.wearScope) and type(ctx.wearScope) == "string" and ctx.wearScope ~= "")
		and string_lower(ctx.wearScope) or "all"
	local filterByClass = ((rawWearScope == "able" or rawWearScope == "now") and classFile ~= nil and classID ~= nil)
	local builtWearScope = filterByClass and "able" or "all"

	local playerLevel = finiteNumber(ctx.playerLevel) and math_floor(ctx.playerLevel) or nil
	if not playerLevel and type(_G.UnitLevel) == "function" then
		local okLv, lv = pcall(_G.UnitLevel, "player")
		if okLv and finiteNumber(lv) and lv > 0 then
			playerLevel = math_floor(lv)
		end
	end

	local rawSchool = (readable(ctx.schoolKey) and type(ctx.schoolKey) == "string" and ctx.schoolKey ~= "") and ctx.schoolKey
		or ((readable(ctx.school) and type(ctx.school) == "string" and ctx.school ~= "") and ctx.school or nil)
	local schoolKey = rawSchool or ArmoryEngine.GetDefaultSchool(classFile)
	local econKey = resolveActiveEconKey(ctx)
	local charKey = resolveCharKey(ctx)

	local bestPricePerFavor = nil
	if type(ns.BuildCrateRows) == "function" then
		local okCrate, _, bestCrate = pcall(ns.BuildCrateRows, {
			bestOnly = true,
			minimalBest = true,
			econKey = econKey,
			econOverride = econKey,
			economy = econKey,
		})
		if okCrate and readable(bestCrate) and type(bestCrate) == "table" then
			local p = finiteNumber(bestCrate.pricePerToken) or finiteNumber(bestCrate.costPerFavor)
			if p and p > 0 then
				bestPricePerFavor = p
			end
		end
	end

	-- Accept warm ctx.equipped matching schoolKey + classFile to skip redundant ReadEquippedGear
	local equippedState = nil
	if readable(ctx.equipped) and type(ctx.equipped) == "table" and type(ctx.equipped.slots) == "table" then
		local eqSchool = ctx.equipped.schoolKey
		local eqClass = ctx.equipped.classFile
		local schoolOk = (eqSchool == nil or eqSchool == schoolKey)
		local classOk = (classFile == nil or eqClass == nil or string_upper(eqClass) == classFile)
		if schoolOk and classOk then
			equippedState = ctx.equipped
		end
	end
	if not equippedState then
		equippedState = ArmoryEngine.ReadEquippedGear(schoolKey, classFile)
	end

	local wishlist = {}
	if dbMod and type(dbMod.GetWishlist) == "function" then
		local okW, wl = pcall(dbMod.GetWishlist, charKey)
		if okW and readable(wl) and type(wl) == "table" then
			wishlist = wl
		end
	end

	local fnParseKey = (dbMod and type(dbMod.ParseKey) == "function") and dbMod.ParseKey or nil
	local fnUnpackEntry = (dbMod and type(dbMod.UnpackEntry) == "function") and dbMod.UnpackEntry or nil
	local rawCursor = nil
	local allAH = nil
	if dbMod and type(dbMod.GetRawPriceCursor) == "function" and fnParseKey and fnUnpackEntry then
		local okC, cur = pcall(dbMod.GetRawPriceCursor, econKey)
		if okC and readable(cur) and type(cur) == "table" then
			rawCursor = cur
		end
	end
	if not rawCursor and dbMod and type(dbMod.GetAllPrices) == "function" then
		local okP, prices = pcall(dbMod.GetAllPrices, econKey)
		if okP and readable(prices) and type(prices) == "table" then
			allAH = prices
		end
	end

	local recipeIdx = getRecipeIndex()
	local allItems = nil
	if dataMod and type(dataMod.GetAllItems) == "function" then
		local okAll, itemsTbl = pcall(dataMod.GetAllItems)
		if okAll and readable(itemsTbl) and type(itemsTbl) == "table" then
			allItems = itemsTbl
		end
	end

	local st = {
		dataMod = dataMod,
		dbMod = dbMod,
		fnGetItem = (dataMod and type(dataMod.GetItem) == "function") and dataMod.GetItem or nil,
		fnBuildLink = (dataMod and type(dataMod.BuildLink) == "function") and dataMod.BuildLink or nil,
		fnGetSuffixName = (dataMod and type(dataMod.GetSuffixName) == "function") and dataMod.GetSuffixName or nil,
		fnGetSuffixStats = (dataMod and type(dataMod.GetSuffixStats) == "function") and dataMod.GetSuffixStats or nil,
		fnGetCraftSuffixPool = (dataMod and type(dataMod.GetCraftSuffixPool) == "function") and dataMod.GetCraftSuffixPool or nil,
		fnGetItemSuffixPool = (dataMod and type(dataMod.GetItemSuffixPool) == "function") and dataMod.GetItemSuffixPool or nil,
		fnQueryLiveAH = (type(ns.QueryLiveAH) == "function") and ns.QueryLiveAH or nil,
		fnQueryLocalSnapshot = (type(ns.QueryLocalSnapshot) == "function") and ns.QueryLocalSnapshot or nil,
		fnParseKey = fnParseKey,
		fnUnpackEntry = fnUnpackEntry,
		schoolKey = schoolKey,
		isCasterSchool = (CONST.CASTER_SCHOOLS[schoolKey] == true),
		classFile = classFile,
		classID = classID,
		playerLevel = playerLevel,
		filterByClass = filterByClass,
		builtWearScope = builtWearScope,
		econKey = econKey,
		charKey = charKey,
		bestPricePerFavor = bestPricePerFavor,
		equippedState = equippedState,
		includeEnchants = (ctx.includeEnchants == true),
		slotDeltaSpec = buildEquippedDeltaSpec(equippedState, classFile, playerLevel, ctx.includeEnchants == true),
		wishlist = wishlist,
		hasWishlist = (next(wishlist) ~= nil),
		reagentCostCache = {},
		rawCursor = rawCursor,
		rawCursorRetries = 0,
		allAH = allAH,
		ahCollapsed = {},
		ahCollapseKey = nil,
		ahList = {},
		variantCountByItem = {},
		ahByVariantKey = {},
		ahByItemSuffix = {},
		minAHByBaseItem = {},
		craftList = recipeIdx.craftList,
		allItems = allItems,
		rows = {},
		emittedAHKeys = {},
		emittedBaseItem = {},
		rowByBaseItem = {},
		seenCraftItem = {},
		counts = { ah = 0, crafted = 0, craft_roll = 0, favor = 0, db_item = 0 },
		ahIdx = 1,
		craftIdx = 1,
		stage1cKey = nil,
	}

	if not skipCollapse then
		if rawCursor and type(rawCursor.keys) == "table" and type(rawCursor.prices) == "table" then
			local keys = rawCursor.keys
			local prices = rawCursor.prices
			local totalKeys = rawCursor.count or #keys
			local completeSeq = rawCursor.completeSeq or 0
			for i = 1, totalKeys do
				local vKey = keys[i]
				local raw = vKey and prices[vKey] or nil
				if raw ~= nil then
					collapseOneRawAHEntry(st, vKey, raw, completeSeq)
				end
			end
			rawCursor.index = totalKeys + 1
			rawCursor.done = true
		elseif allAH then
			for vKey, entry in pairs(allAH) do
				collapseOneAHEntry(st, vKey, entry)
			end
		end
	end

	return st
end

local function finishBuildResult(st)
	return {
		rows = st.rows,
		equipped = st.equippedState,
		wearScope = st.builtWearScope,
		_builtWearScope = st.builtWearScope,
		playerClass = st.classFile,
		includeEnchants = st.includeEnchants == true,
		equipDeltaEpoch = 1,
		summary = {
			totalRows = #st.rows,
			ahCount = st.counts.ah,
			craftedCount = st.counts.crafted,
			craftRollCount = st.counts.craft_roll,
			favorCount = st.counts.favor,
			dbCount = st.counts.db_item,
			bestPricePerFavor = st.bestPricePerFavor,
			schoolKey = st.schoolKey,
			econKey = st.econKey or "",
			wearScope = st.builtWearScope,
			playerClass = st.classFile,
			includeEnchants = st.includeEnchants == true,
		},
	}
end

local function buildCatalogImpl(ctx)
	ctx = (readable(ctx) and type(ctx) == "table") and ctx or {}
	local dataMod = ns.ArmoryData
	if dataMod and type(dataMod.EnsureLoaded) == "function"
		and (not dataMod.IsLoaded or not dataMod.IsLoaded()) then
		pcall(dataMod.EnsureLoaded)
	end

	local st = createBuildState(ctx, false)
	local ahList = st.ahList
	for idx = 1, #ahList do
		processStage1AItem(st, ahList[idx])
	end

	local craftList = st.craftList
	for idx = 1, #craftList do
		processStage1BRecipe(st, craftList[idx])
	end

	if st.allItems then
		for iid, rec in pairs(st.allItems) do
			processStage1CItem(st, iid, rec)
		end
	end

	return finishBuildResult(st)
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

local asyncBuildGen = 0
local ASYNC_BUDGET_MS = 8.0
local ASYNC_HEADLESS_CHUNK = 80

function ArmoryEngine.Invalidate()
	asyncBuildGen = asyncBuildGen + 1
end

function ArmoryEngine.BuildCatalogAsync(ctx, onDone, onProgress)
	asyncBuildGen = asyncBuildGen + 1
	local myGen = asyncBuildGen
	ctx = (readable(ctx) and type(ctx) == "table") and ctx or {}
	local priceBank = ctx.priceBank
	local syncFirstSlice = (ctx.syncFirstSlice == true)

	local dataMod = ns.ArmoryData
	local phase = (dataMod and type(dataMod.IsLoaded) == "function" and not dataMod.IsLoaded()) and "loading" or "init"
	local st = nil
	local hasProfiler = readable(_G.debugprofilestop) and type(_G.debugprofilestop) == "function"
	local timerMod = readable(_G.C_Timer) and type(_G.C_Timer) == "table" and _G.C_Timer or nil
	local hasTimer = (timerMod ~= nil and type(timerMod.After) == "function")

	local function runSlice()
		if myGen ~= asyncBuildGen then
			return true, nil
		end

		local startMs = hasProfiler and _G.debugprofilestop() or 0
		local processed = 0
		local lastCheckProcessed = 0

		local function budgetReached(weight)
			local w = weight or 1
			processed = processed + w
			if hasProfiler then
				if w > 4 or (processed - lastCheckProcessed) >= 16 then
					lastCheckProcessed = processed
					return (_G.debugprofilestop() - startMs) >= ASYNC_BUDGET_MS
				end
				return false
			end
			return processed >= ASYNC_HEADLESS_CHUNK
		end

		if phase == "loading" then
			if dataMod and type(dataMod.EnsureLoadedStep) == "function" then
				local done, pct = dataMod.EnsureLoadedStep(ASYNC_BUDGET_MS)
				if type(onProgress) == "function" then
					pcall(onProgress, (pct or 0) * 0.2, "loading")
				end
				if not done then
					return false, nil
				end
			elseif dataMod and type(dataMod.EnsureLoaded) == "function" then
				dataMod.EnsureLoaded()
			end
			phase = "init"
			if hasProfiler then
				if (_G.debugprofilestop() - startMs) >= ASYNC_BUDGET_MS then
					return false, nil
				end
			elseif hasTimer then
				return false, nil
			end
		end

		if phase == "init" then
			st = createBuildState(ctx, true)
			phase = "init_collapse"
			if type(onProgress) == "function" then
				pcall(onProgress, 0.22, "init")
			end
			if hasProfiler then
				if (_G.debugprofilestop() - startMs) >= ASYNC_BUDGET_MS then
					return false, nil
				end
			elseif budgetReached(40) or hasTimer then
				return false, nil
			end
		end

		if phase == "init_collapse" then
			local rawCursor = st.rawCursor
			if rawCursor and type(rawCursor.keys) == "table" and type(rawCursor.prices) == "table" then
				local dbMod = st.dbMod
				if dbMod and type(dbMod.GetPricesEpoch) == "function" and rawCursor.pricesEpoch ~= nil then
					local curEpoch = dbMod.GetPricesEpoch(rawCursor.econKey or st.econKey)
					if curEpoch ~= rawCursor.pricesEpoch and (st.rawCursorRetries or 0) < 3 then
						st.rawCursorRetries = (st.rawCursorRetries or 0) + 1
						st.ahCollapsed = {}
						st.ahList = {}
						st.variantCountByItem = {}
						st.ahByVariantKey = {}
						st.ahByItemSuffix = {}
						st.minAHByBaseItem = {}
						local okC, freshCur = pcall(dbMod.GetRawPriceCursor, st.econKey)
						if okC and readable(freshCur) and type(freshCur) == "table" then
							st.rawCursor = freshCur
						end
						return false, nil
					end
				end
				local keys = rawCursor.keys
				local prices = rawCursor.prices
				local totalKeys = rawCursor.count or #keys
				local completeSeq = rawCursor.completeSeq or 0
				local idx = rawCursor.index or 1
				while idx <= totalKeys do
					local vKey = keys[idx]
					idx = idx + 1
					rawCursor.index = idx
					local raw = vKey and prices[vKey] or nil
					if raw ~= nil then
						collapseOneRawAHEntry(st, vKey, raw, completeSeq)
					end
					if idx <= totalKeys and budgetReached(1) then
						if type(onProgress) == "function" then
							pcall(onProgress, 0.22 + 0.03 * (idx / math_max(1, totalKeys)), "init")
						end
						return false, nil
					end
				end
				rawCursor.done = true
			elseif st.allAH then
				local allAH = st.allAH
				while true do
					local vKey, entry = next(allAH, st.ahCollapseKey)
					if vKey == nil then
						break
					end
					st.ahCollapseKey = vKey
					collapseOneAHEntry(st, vKey, entry)
					if budgetReached(1) then
						if type(onProgress) == "function" then
							pcall(onProgress, 0.25, "init")
						end
						return false, nil
					end
				end
			end
			phase = "ah"
			if type(onProgress) == "function" then
				pcall(onProgress, 0.25, "ah")
			end
			if hasProfiler then
				if (_G.debugprofilestop() - startMs) >= ASYNC_BUDGET_MS then
					return false, nil
				end
			elseif hasTimer then
				return false, nil
			end
		end

		if phase == "ah" then
			local ahList = st.ahList
			local totalAH = #ahList
			while st.ahIdx <= totalAH do
				processStage1AItem(st, ahList[st.ahIdx])
				st.ahIdx = st.ahIdx + 1
				if st.ahIdx <= totalAH and budgetReached(1) then
					if type(onProgress) == "function" then
						pcall(onProgress, 0.25 + 0.25 * (st.ahIdx / math_max(1, totalAH)), "ah")
					end
					return false, nil
				end
			end
			phase = "crafted"
		end

		if phase == "crafted" then
			local craftList = st.craftList
			local totalCraft = #craftList
			while st.craftIdx <= totalCraft do
				local w = processStage1BRecipe(st, craftList[st.craftIdx]) or 1
				st.craftIdx = st.craftIdx + 1
				if st.craftIdx <= totalCraft and budgetReached(w) then
					if type(onProgress) == "function" then
						pcall(onProgress, 0.50 + 0.25 * (st.craftIdx / math_max(1, totalCraft)), "crafted")
					end
					return false, nil
				end
			end
			phase = "db"
		end

		if phase == "db" then
			local allItems = st.allItems
			if allItems then
				while true do
					local k, rec = next(allItems, st.stage1cKey)
					if k == nil then
						break
					end
					st.stage1cKey = k
					processStage1CItem(st, k, rec)
					if budgetReached() then
						if type(onProgress) == "function" then
							pcall(onProgress, 0.90, "db")
						end
						return false, nil
					end
				end
			end
			phase = "done"
		end

		return true, finishBuildResult(st)
	end

	local function stepFrame()
		if myGen ~= asyncBuildGen then
			return
		end
		local didBegin = false
		if type(ns.BeginEval) == "function" then
			ns.BeginEval(priceBank)
			didBegin = true
		end
		local ok, finished, result = pcall(runSlice)
		if didBegin and type(ns.EndEval) == "function" then
			ns.EndEval()
		end
		if myGen ~= asyncBuildGen then
			return
		end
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
				if hasTimer then
					timerMod.After(0, function()
						if myGen ~= asyncBuildGen then
							return
						end
						pcall(onDone, result)
					end)
				else
					pcall(onDone, result)
				end
			end
		elseif hasTimer then
			timerMod.After(0, stepFrame)
		end
	end

	if hasTimer then
		if syncFirstSlice then
			stepFrame()
		else
			timerMod.After(0, stepFrame)
		end
	else
		-- Synchronous slice loop fallback when C_Timer.After is unavailable
		while myGen == asyncBuildGen do
			local didBegin = false
			if type(ns.BeginEval) == "function" then
				ns.BeginEval(priceBank)
				didBegin = true
			end
			local ok, finished, result = pcall(runSlice)
			if didBegin and type(ns.EndEval) == "function" then
				ns.EndEval()
			end
			if not ok then
				if type(onDone) == "function" then
					pcall(onDone, nil, finished)
				end
				break
			end
			if finished then
				if type(onProgress) == "function" then
					pcall(onProgress, 1, "done")
				end
				if type(onDone) == "function" then
					pcall(onDone, result)
				end
				break
			end
		end
	end

	return myGen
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
			local pName = CONST.SKILLLINE_TO_PROF[id]
			local parentSL = pName and CONST.PROF_KEY_TO_SKILLLINE[pName] or nil
			if parentSL and parentSL ~= id and r > (ranks[parentSL] or 0) then
				ranks[parentSL] = r
			end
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

	local cTS = readable(_G.C_TradeSkillUI) and type(_G.C_TradeSkillUI) == "table" and _G.C_TradeSkillUI or nil
	if cTS and type(cTS.GetAllProfessionTradeSkillLines) == "function"
		and type(cTS.GetProfessionInfoBySkillLineID) == "function" then
		local okL, lines = pcall(cTS.GetAllProfessionTradeSkillLines)
		if okL and readable(lines) and type(lines) == "table" then
			for i = 1, #lines do
				local sl = lines[i]
				if finiteNumber(sl) then
					local okP, info = pcall(cTS.GetProfessionInfoBySkillLineID, sl)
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
				if okS and readable(isHeader) and not isHeader and readable(sName) and type(sName) == "string" then
					addRank(sName, sRank)
				end
			end
		end
	end

	return ranks
end

local function resolveFilterClassContext(filterOpts)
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
	return classFile, classID
end

local function resolvePlayerUsabilityContext(filterOpts)
	local playerLv = filterOpts and finiteNumber(filterOpts.playerLevel) or nil
	if not playerLv and type(_G.UnitLevel) == "function" then
		local ok, lv = pcall(_G.UnitLevel, "player")
		if ok and finiteNumber(lv) and lv > 0 then playerLv = math_floor(lv) end
	end
	local classFile, classID = resolveFilterClassContext(filterOpts)
	local profRanks = resolvePlayerProfRanks(filterOpts)
	return playerLv, classFile, classID, profRanks
end

local function isRowUsable(row, playerLv, classFile, classID, profRanks, slotFilter, wornItemIDs, ownedItemIDs)
	return isWearableNowResolved(row, playerLv, classFile, classID, profRanks, slotFilter, wornItemIDs, ownedItemIDs)
end

local function buildProfRankDigest(profRanks)
	if type(profRanks) ~= "table" then return "" end
	local ids = {}
	for k, v in pairs(profRanks) do
		if type(k) == "number" and type(v) == "number" and v > 0 then
			ids[#ids + 1] = k
		end
	end
	if #ids == 0 then return "" end
	table_sort(ids)
	local parts = {}
	for i = 1, #ids do
		local id = ids[i]
		parts[i] = tostring(id) .. "=" .. tostring(profRanks[id])
	end
	return table_concat(parts, ",")
end

local function buildIDSetDigest(idMap)
	if type(idMap) ~= "table" then return "" end
	local ids = {}
	for k, v in pairs(idMap) do
		if v == true and type(k) == "number" then
			ids[#ids + 1] = k
		end
	end
	if #ids == 0 then return "" end
	table_sort(ids)
	local parts = {}
	for i = 1, #ids do
		parts[i] = tostring(ids[i])
	end
	return table_concat(parts, ",")
end

local function matchesSlotFilter(row, slotFilter, slotFilterLower)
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
		local sl = row._slotLower or string_lower(row.slotLabel or "")
		if sl == slotFilterLower then return true end
	end
	return false
end

local function matchesSourceFilter(row, src)
	if src == nil or src == "" or src == "all" then
		return true
	end
	if src == "ah" then
		if row.kind == "craft_roll" or row._hasPrimaryAHRow then
			return false
		end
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

local NUMERIC_SORT_FIELDS = {
	lv = "reqLv",
	reqLv = "reqLv",
	ilvl = "ilvl",
	basePower = "basePower",
	schoolPower = "schoolPower",
	totalPower = "totalPower",
	bisScore = "bisScore",
	delta = "delta",
	hitPct = "hitPct",
	critPct = "critPct",
	hastePct = "hastePct",
	sta = "sta",
	int = "int",
	variantCount = "variantCount",
}

local NULLABLE_NUMERIC_FIELDS = {
	cost = "costCopper",
	costCopper = "costCopper",
	costPerPower = "costPerPower",
	ahPrice = "ahPrice",
}

local function projectRowForDualSlot(row, slotFilter, equippedState, includeEnchants, effSchool)
	local eqLoc = row.equipLoc
	local isRelevant =
		((slotFilter == 11 or slotFilter == 12) and eqLoc == "INVTYPE_FINGER")
		or ((slotFilter == 13 or slotFilter == 14) and eqLoc == "INVTYPE_TRINKET")
		or (slotFilter == 16 and eqLoc == "INVTYPE_WEAPON")
		or (slotFilter == 17 and (eqLoc == "INVTYPE_WEAPON" or eqLoc == "INVTYPE_WEAPONOFFHAND" or eqLoc == "INVTYPE_SHIELD" or eqLoc == "INVTYPE_HOLDABLE"))
	if not isRelevant then
		return row
	end
	local sk = effSchool or row._schoolKey or (equippedState and equippedState.schoolKey)
	local candTotal = row.totalPower or 0
	local candBase = row.basePower
	local candSchool = row.schoolPower
	if slotFilter == 17 and sk == "melee" and eqLoc == "INVTYPE_WEAPON" and type(row.stats) == "table" then
		candTotal, candBase, candSchool = computeSchoolPowerFast(row.stats, "melee", eqLoc, row.subClassID, true)
	end
	local pDelta, pSlot, pRepName, pEnchLoss, pRepBase, pRepEnch =
		computeSlotDeltaFromEquipped(eqLoc, candTotal, equippedState, row.itemID, equippedState and equippedState.classFile or nil, slotFilter, nil, includeEnchants)
	if pDelta == row.delta and pSlot == row.targetSlotID and pRepName == row.replacedName
		and (pEnchLoss == true) == (row.enchantLoss == true)
		and pRepBase == (row.replacedBasePower or 0) and pRepEnch == (row.replacedEnchantPower or 0)
		and candTotal == (row.totalPower or 0) then
		return row
	end
	local copy = {}
	for k, v in pairs(row) do
		copy[k] = v
	end
	copy.delta = pDelta
	copy.targetSlotID = pSlot
	copy.replacedName = pRepName
	copy.enchantLoss = (pEnchLoss == true)
	copy.replacedBasePower = pRepBase or 0
	copy.replacedEnchantPower = pRepEnch or 0
	if candTotal ~= (row.totalPower or 0) then
		copy.totalPower = candTotal
		copy.basePower = candBase
		copy.schoolPower = candSchool
		if copy.costCopper and copy.costCopper > 0 and candTotal > 0 then
			copy.costPerPower = math_floor((copy.costCopper / candTotal) + 0.5)
		else
			copy.costPerPower = nil
		end
	end
	return copy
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
	local slotFilterLower = (type(slotFilter) == "string") and string_lower(slotFilter) or nil
	local minLv = finiteNumber(f.minLv)
	local maxLv = finiteNumber(f.maxLv)
	local sourceFilter = f.source
	local cheapMax = finiteNumber(f.cheapMaxCopper) or 50000
	local upgradesOnly = f.upgradesOnly == true
	local rawWS = (readable(f.wearScope) and type(f.wearScope) == "string" and f.wearScope ~= "")
		and string_lower(f.wearScope) or nil
	local wearScope
	if rawWS == "able" or rawWS == "now" or rawWS == "all" then
		wearScope = rawWS
	elseif f.usableOnly == true then
		wearScope = "now"
	else
		wearScope = "all"
	end
	local bisWeightMode = (readable(f.bisWeightMode) and type(f.bisWeightMode) == "string" and f.bisWeightMode ~= "")
		and f.bisWeightMode or "weighted"
	local needle = (readable(f.search) and type(f.search) == "string") and string_lower(f.search:match("^%s*(.-)%s*$") or "") or ""

	local playerLv, classFile, classID, profRanks
	if wearScope == "now" then
		playerLv, classFile, classID, profRanks = resolvePlayerUsabilityContext(f)
	elseif wearScope == "able" then
		classFile, classID = resolveFilterClassContext(f)
	end
	local effSchool = (readable(f.schoolKey) and type(f.schoolKey) == "string" and f.schoolKey ~= "" and f.schoolKey)
		or (readable(f.school) and type(f.school) == "string" and f.school ~= "" and f.school)
		or nil
	local isAllSource = (sourceFilter == nil or sourceFilter == "" or sourceFilter == "all")
	local equippedState = (readable(f.equipped) and type(f.equipped) == "table" and type(f.equipped.slots) == "table" and f.equipped)
		or (type(catalogRows) == "table" and type(catalogRows.equipped) == "table" and type(catalogRows.equipped.slots) == "table" and catalogRows.equipped)
		or nil
	local includeEnchants = false
	if f.includeEnchants ~= nil then
		includeEnchants = (f.includeEnchants == true)
	elseif type(catalogRows) == "table" and catalogRows.includeEnchants ~= nil then
		includeEnchants = (catalogRows.includeEnchants == true)
	end
	local wornItemIDs = (readable(f.wornItemIDs) and type(f.wornItemIDs) == "table" and f.wornItemIDs)
		or (equippedState and equippedState.wornItemIDs)
		or nil
	local ownedItemIDs = (readable(f.ownedItemIDs) and type(f.ownedItemIDs) == "table") and f.ownedItemIDs or nil

	local wishMap = (type(f.wishlist) == "table") and f.wishlist or nil
	local dbMod = ns.ArmoryDB
	if not wishMap and mode == "wishlist" and dbMod and type(dbMod.GetWishlist) == "function" then
		local charKey = resolveCharKey(f)
		local okW, wl = pcall(dbMod.GetWishlist, charKey)
		if okW and readable(wl) and type(wl) == "table" then
			wishMap = wl
		end
	end

	-- Resolve sort column early so cached pre-sorted mode supersets can skip table.sort
	local sortCol = (readable(s.col) and type(s.col) == "string" and s.col ~= "") and s.col or nil
	local sortAsc = s.asc
	if not sortCol then
		if mode == "cheap" then
			sortCol, sortAsc = "costPerPower", true
		elseif mode == "bis" then
			sortCol = (bisWeightMode == "pure") and "totalPower" or "bisScore"
			sortAsc = false
		else
			sortCol, sortAsc = "delta", false
		end
	end
	sortAsc = (sortAsc == true)

	local hasSlotFilter = (slotFilter ~= nil and slotFilter ~= "" and slotFilter ~= "all" and slotFilter ~= 0)
	local slotIsNum = (type(slotFilter) == "number")
	local hasLvFilter = (minLv ~= nil or maxLv ~= nil)
	local isCasterSchoolEff = (effSchool == nil or CONST.CASTER_SCHOOLS[effSchool] == true)
	local hasNeedle = (needle ~= "")

	-- Weak-keyed sorted superset cache for large catalogs (eliminates table.sort on subsequent filters)
	local srcCount = #srcRows
	local deltaEpoch = (type(catalogRows) == "table" and finiteNumber(catalogRows.equipDeltaEpoch))
		and math_floor(catalogRows.equipDeltaEpoch)
		or (finiteNumber(f.equipDeltaEpoch) and math_floor(f.equipDeltaEpoch) or 0)
	local cacheBucket = nil
	local modeCacheKey = nil
	local isDualSlotProjection = (equippedState ~= nil)
		and (slotFilter == 11 or slotFilter == 12 or slotFilter == 13 or slotFilter == 14 or slotFilter == 16 or slotFilter == 17)
	local canUseModeCache = (not isDualSlotProjection) and (srcCount >= 64 and (mode == "bis" or mode == "upgrades" or mode == "cheap"))
	local isUnfilteredBase = (not hasSlotFilter and isAllSource and not hasNeedle)
	local cacheHit = nil
	local exactCacheHit = false

	if canUseModeCache then
		cacheBucket = filterSortCache[srcRows]
		if not cacheBucket
			or cacheBucket.len ~= srcCount
			or cacheBucket.first ~= srcRows[1]
			or cacheBucket.last ~= srcRows[srcCount]
			or cacheBucket.equipDeltaEpoch ~= deltaEpoch then
			cacheBucket = {
				len = srcCount,
				first = srcRows[1],
				last = srcRows[srcCount],
				equipDeltaEpoch = deltaEpoch,
				count = 0,
				byKey = {},
			}
			filterSortCache[srcRows] = cacheBucket
		end
		local wearSig = "all"
		if wearScope == "able" then
			wearSig = "able:" .. tostring(classFile or "")
		elseif wearScope == "now" then
			wearSig = "now:" .. tostring(classFile or "")
				.. ":" .. tostring(playerLv or 0)
				.. ":" .. buildProfRankDigest(profRanks)
				.. ":" .. buildIDSetDigest(wornItemIDs)
				.. ":" .. buildIDSetDigest(ownedItemIDs)
		end
		local sortSig = sortCol .. ":" .. (sortAsc and "1" or "0") .. ":" .. ((mode == "bis" and bisWeightMode ~= "pure") and "w" or "p")
		local lvUpSig = (upgradesOnly and "1" or "0") .. ":" .. tostring(minLv or "") .. ":" .. tostring(maxLv or "")
		local supersetCacheKey = nil
		if mode == "bis" then
			local prefix = "bis|" .. tostring(isCasterSchoolEff) .. "|" .. wearSig .. "|"
			modeCacheKey = prefix .. lvUpSig .. "|" .. sortSig
			if upgradesOnly or hasLvFilter then
				supersetCacheKey = prefix .. "0::|" .. sortSig
			end
		elseif mode == "upgrades" and isAllSource and not hasNeedle then
			local prefix = "upg|" .. tostring(effSchool == "tank") .. "|" .. tostring(isCasterSchoolEff) .. "|" .. wearSig .. "|"
			modeCacheKey = prefix .. lvUpSig .. "|" .. sortSig
			if upgradesOnly or hasLvFilter then
				supersetCacheKey = prefix .. "0::|" .. sortSig
			end
		elseif mode == "cheap" then
			local prefix = "chp|" .. tostring(cheapMax) .. "|" .. wearSig .. "|"
			modeCacheKey = prefix .. lvUpSig .. "|" .. sortSig
			if upgradesOnly or hasLvFilter then
				supersetCacheKey = prefix .. "0::|" .. sortSig
			end
		end
		if modeCacheKey then
			cacheHit = cacheBucket.byKey[modeCacheKey]
			if cacheHit then
				exactCacheHit = true
			elseif supersetCacheKey then
				cacheHit = cacheBucket.byKey[supersetCacheKey]
			end
		end
	end

	local out = {}
	local upgradesCount = 0
	local pricedCount = 0
	local bestDelta = nil
	local bestPower = 0

	if cacheHit then
		local cRows = cacheHit.rows
		if exactCacheHit and isUnfilteredBase then
			for i = 1, #cRows do
				out[i] = cRows[i]
			end
			return out, {
				total = cacheHit.total,
				upgradesCount = cacheHit.upgradesCount,
				pricedCount = cacheHit.pricedCount,
				bestDelta = cacheHit.bestDelta,
				bestPower = cacheHit.bestPower,
			}
		end
		-- Filter already-sorted superset (zero mode checks, zero table_sort!)
		for i = 1, #cRows do
			local row = cRows[i]
			local pass = true
			if hasSlotFilter then
				if slotIsNum then
					local ids = row.slotIDs
					local hit = false
					if ids then
						for j = 1, #ids do
							if ids[j] == slotFilter then hit = true; break end
						end
					end
					if not hit and row.targetSlotID ~= slotFilter then pass = false end
				elseif not matchesSlotFilter(row, slotFilter, slotFilterLower) then
					pass = false
				end
			end
			if pass and not exactCacheHit and hasLvFilter then
				local rlv = effectiveReqLevel(row)
				if minLv and rlv < minLv then pass = false end
				if maxLv and rlv > maxLv then pass = false end
			end
			if pass and not isAllSource and not matchesSourceFilter(row, sourceFilter) then
				pass = false
			end
			if pass and not exactCacheHit and upgradesOnly and (row.delta or 0) <= 0 then
				pass = false
			end
			if pass and slotFilter == 17 then
				if wearScope == "able" and not isClassAbleResolved(row, classFile, classID, 17) then
					pass = false
				elseif wearScope == "now" and not isRowUsable(row, playerLv, classFile, classID, profRanks, 17, wornItemIDs, ownedItemIDs) then
					pass = false
				end
			end
			if pass and hasNeedle then
				local hay = getRowSearchLower(row)
				if string_find(hay, needle, 1, true) == nil then pass = false end
			end
			if pass then
				out[#out + 1] = row
				local d = row.delta or 0
				if d > 0 then upgradesCount = upgradesCount + 1 end
				local cc = row.costCopper
				if cc and cc > 0 then pricedCount = pricedCount + 1 end
				if bestDelta == nil or d > bestDelta then bestDelta = d end
				local tp = row.totalPower or 0
				if tp > bestPower then bestPower = tp end
			end
		end
		if not exactCacheHit and isUnfilteredBase and cacheBucket and modeCacheKey then
			cacheBucket.count = (cacheBucket.count or 0) + 1
			if cacheBucket.count > 24 then
				cacheBucket.byKey = {}
				cacheBucket.count = 1
			end
			local cachedCopy = {}
			for i = 1, #out do
				cachedCopy[i] = out[i]
			end
			cacheBucket.byKey[modeCacheKey] = {
				rows = cachedCopy,
				total = #out,
				upgradesCount = upgradesCount,
				pricedCount = pricedCount,
				bestDelta = bestDelta or 0,
				bestPower = bestPower,
			}
		end
		return out, {
			total = #out,
			upgradesCount = upgradesCount,
			pricedCount = pricedCount,
			bestDelta = bestDelta or 0,
			bestPower = bestPower,
		}
	end

	for i = 1, srcCount do
		local row = srcRows[i]
		local pass = true

		-- Mode filter
		if mode == "cheap" then
			if row.kind == "craft_roll" or (row.kind == "favor" and row._hasPrimaryAHRow) then
				pass = false
			else
				local ahP = row.ahPrice
				local effP = (type(ahP) == "number" and ahP > 0) and ahP
					or ((row.kind == "ah" and type(row.costCopper) == "number") and row.costCopper or nil)
				if not effP or effP <= 0 or effP > cheapMax then
					pass = false
				end
			end
		elseif mode == "bis" then
			if (row.totalPower or 0) <= 0 and (row.setID or 0) <= 0 and (row.bisScore or 0) <= 0
				and not row.hasSpecialUtility then
				if not ((row.wandDps or 0) > 0 and isCasterSchoolEff) then
					pass = false
				end
			end
		elseif mode == "upgrades" then
			if isAllSource and row.kind == "db_item" and row.ahPrice == nil and row.craftCost == nil then
				pass = false
			elseif isAllSource and not hasNeedle and effSchool ~= "tank" and (row.totalPower or 0) <= 0 then
				local wandOk = ((row.wandDps or 0) > 0) and isCasterSchoolEff
				local hasOffSchoolWarning = (row.kind == "ah" or row.kind == "crafted")
					and ((row.otherMax or 0) > 0 or (type(row.otherSchoolsText) == "string" and row.otherSchoolsText ~= ""))
				if not hasOffSchoolWarning and not row.hasSpecialUtility and not wandOk then
					pass = false
				end
			end
		elseif mode == "wishlist" then
			local wished = false
			if wishMap then
				local sfx = row.suffixID
				wished = (row.key and wishMap[row.key] == true)
					or (row.variantKey and wishMap[row.variantKey] == true)
					or ((sfx ~= nil and sfx ~= 0) and row.variantKey and wishMap[row.variantKey .. ":roll"] == true)
					or ((sfx == nil or sfx == 0) and row.baseKey and wishMap[row.baseKey] == true)
			else
				wished = (row.isWishlisted == true)
			end
			if not wished then
				pass = false
			end
		end

		if pass and hasSlotFilter then
			if slotIsNum then
				local ids = row.slotIDs
				local hit = false
				if ids then
					for j = 1, #ids do
						if ids[j] == slotFilter then hit = true; break end
					end
				end
				if not hit and row.targetSlotID ~= slotFilter then
					pass = false
				end
			elseif not matchesSlotFilter(row, slotFilter, slotFilterLower) then
				pass = false
			end
		end

		if pass and isDualSlotProjection then
			row = projectRowForDualSlot(row, slotFilter, equippedState, includeEnchants, effSchool)
		end

		if pass and hasLvFilter then
			local rlv = effectiveReqLevel(row)
			if minLv and rlv < minLv then pass = false end
			if maxLv and rlv > maxLv then pass = false end
		end

		if pass and not isAllSource and not matchesSourceFilter(row, sourceFilter) then
			pass = false
		end

		if pass and upgradesOnly and (row.delta or 0) <= 0 then
			pass = false
		end

		if pass then
			if wearScope == "able" and not isClassAbleResolved(row, classFile, classID, slotFilter) then
				pass = false
			elseif wearScope == "now" and not isRowUsable(row, playerLv, classFile, classID, profRanks, slotFilter, wornItemIDs, ownedItemIDs) then
				pass = false
			end
		end

		if pass and hasNeedle then
			local hay = getRowSearchLower(row)
			if string_find(hay, needle, 1, true) == nil then
				pass = false
			end
		end

		if pass then
			out[#out + 1] = row
			local d = row.delta or 0
			if d > 0 then upgradesCount = upgradesCount + 1 end
			local cc = row.costCopper
			if cc and cc > 0 then pricedCount = pricedCount + 1 end
			if bestDelta == nil or d > bestDelta then bestDelta = d end
			local tp = row.totalPower or 0
			if tp > bestPower then bestPower = tp end
		end
	end

	local preferBisTie = (sortCol == "bisScore") or (mode == "bis" and bisWeightMode ~= "pure")

	-- Hot-path inline comparators (no inner tieBreak call overhead)
	if sortCol == "bisScore" and not sortAsc then
		table_sort(out, function(a, b)
			local va, vb = a.bisScore or a.totalPower or 0, b.bisScore or b.totalPower or 0
			if va ~= vb then return va > vb end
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
			local ia, ib = a.itemID or 0, b.itemID or 0
			if ia ~= ib then return ia < ib end
			return (a.key or "") < (b.key or "")
		end)
	elseif sortCol == "totalPower" and not sortAsc then
		table_sort(out, function(a, b)
			local pa, pb = a.totalPower or 0, b.totalPower or 0
			if pa ~= pb then return pa > pb end
			if preferBisTie then
				local ba, bb = a.bisScore or 0, b.bisScore or 0
				if ba ~= bb then return ba > bb end
			end
			local da, db = a.delta or 0, b.delta or 0
			if da ~= db then return da > db end
			local ca, cb = a.costCopper, b.costCopper
			if ca ~= cb then
				if ca == nil then return false end
				if cb == nil then return true end
				return ca < cb
			end
			local ia, ib = a.itemID or 0, b.itemID or 0
			if ia ~= ib then return ia < ib end
			return (a.key or "") < (b.key or "")
		end)
	elseif sortCol == "delta" and not sortAsc then
		table_sort(out, function(a, b)
			local da, db = a.delta or 0, b.delta or 0
			if da ~= db then return da > db end
			local pa, pb = a.totalPower or 0, b.totalPower or 0
			if pa ~= pb then return pa > pb end
			local ca, cb = a.costCopper, b.costCopper
			if ca ~= cb then
				if ca == nil then return false end
				if cb == nil then return true end
				return ca < cb
			end
			local ia, ib = a.itemID or 0, b.itemID or 0
			if ia ~= ib then return ia < ib end
			return (a.key or "") < (b.key or "")
		end)
	elseif sortCol == "costPerPower" and sortAsc then
		table_sort(out, function(a, b)
			local va, vb = a.costPerPower, b.costPerPower
			if va ~= vb then
				if va == nil then return false end
				if vb == nil then return true end
				return va < vb
			end
			local pa, pb = a.totalPower or 0, b.totalPower or 0
			if pa ~= pb then return pa > pb end
			local ca, cb = a.costCopper, b.costCopper
			if ca ~= cb then
				if ca == nil then return false end
				if cb == nil then return true end
				return ca < cb
			end
			local ia, ib = a.itemID or 0, b.itemID or 0
			if ia ~= ib then return ia < ib end
			return (a.key or "") < (b.key or "")
		end)
	else
		local function tieBreak(a, b)
			if preferBisTie then
				local ba, bb = a.bisScore or a.totalPower or 0, b.bisScore or b.totalPower or 0
				if ba ~= bb then return ba > bb end
			end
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
			local ia, ib = a.itemID or 0, b.itemID or 0
			if ia ~= ib then return ia < ib end
			return tostring(a.key or "") < tostring(b.key or "")
		end

		local numField = NUMERIC_SORT_FIELDS[sortCol]
		local nullNumField = NULLABLE_NUMERIC_FIELDS[sortCol]
		if numField then
			table_sort(out, function(a, b)
				local va, vb = a[numField] or 0, b[numField] or 0
				if va ~= vb then
					if sortAsc then return va < vb else return va > vb end
				end
				return tieBreak(a, b)
			end)
		elseif nullNumField then
			table_sort(out, function(a, b)
				local va, vb = a[nullNumField], b[nullNumField]
				if va ~= vb then
					if va == nil then return false end
					if vb == nil then return true end
					if sortAsc then return va < vb else return va > vb end
				end
				return tieBreak(a, b)
			end)
		elseif sortCol == "favorCost" then
			table_sort(out, function(a, b)
				local va = (a.favorCost and a.favorCost > 0) and a.favorCost or nil
				local vb = (b.favorCost and b.favorCost > 0) and b.favorCost or nil
				if va ~= vb then
					if va == nil then return false end
					if vb == nil then return true end
					if sortAsc then return va < vb else return va > vb end
				end
				return tieBreak(a, b)
			end)
		elseif sortCol == "name" then
			for i = 1, #out do
				local r = out[i]
				if r._nameLower == nil then
					r._nameLower = string_lower(r.name or "")
				end
			end
			table_sort(out, function(a, b)
				local va = a._nameLower or ""
				local vb = b._nameLower or ""
				if va ~= vb then
					if sortAsc then return va < vb else return va > vb end
				end
				return tieBreak(a, b)
			end)
		elseif sortCol == "slot" or sortCol == "slotLabel" then
			table_sort(out, function(a, b)
				local va = a._slotLower or ""
				local vb = b._slotLower or ""
				if va ~= vb then
					if sortAsc then return va < vb else return va > vb end
				end
				return tieBreak(a, b)
			end)
		elseif sortCol == "set" or sortCol == "setName" then
			for i = 1, #out do
				local r = out[i]
				if r._setLower == nil then
					local sn = getRowSetName(r)
					r._setLower = (sn ~= "") and string_lower(sn) or ""
				end
			end
			table_sort(out, function(a, b)
				local va = a._setLower or ""
				local vb = b._setLower or ""
				if va == "" then va = nil end
				if vb == "" then vb = nil end
				if va ~= vb then
					if va == nil then return false end
					if vb == nil then return true end
					if sortAsc then return va < vb else return va > vb end
				end
				return tieBreak(a, b)
			end)
		elseif sortCol == "otherSchoolsText" or sortCol == "substatsText" then
			local getter = (sortCol == "otherSchoolsText") and ArmoryEngine.GetRowOtherSchools or ArmoryEngine.GetRowSubstats
			local sortVals = {}
			for i = 1, #out do
				local r = out[i]
				local txt = getter(r)
				if type(txt) == "string" and txt ~= "" then
					sortVals[r] = string_lower(txt)
				end
			end
			table_sort(out, function(a, b)
				local va, vb = sortVals[a], sortVals[b]
				if va ~= vb then
					if va == nil then return false end
					if vb == nil then return true end
					if sortAsc then return va < vb else return va > vb end
				end
				return tieBreak(a, b)
			end)
		else
			table_sort(out, function(a, b)
				local va, vb = a[sortCol], b[sortCol]
				if va ~= vb then
					if va == nil then return false end
					if vb == nil then return true end
					if sortAsc then return va < vb else return va > vb end
				end
				return tieBreak(a, b)
			end)
		end
	end

	if cacheBucket and modeCacheKey and isUnfilteredBase then
		cacheBucket.count = (cacheBucket.count or 0) + 1
		if cacheBucket.count > 24 then
			cacheBucket.byKey = {}
			cacheBucket.count = 1
		end
		local cachedCopy = {}
		for i = 1, #out do
			cachedCopy[i] = out[i]
		end
		cacheBucket.byKey[modeCacheKey] = {
			rows = cachedCopy,
			total = #out,
			upgradesCount = upgradesCount,
			pricedCount = pricedCount,
			bestDelta = bestDelta or 0,
			bestPower = bestPower,
		}
	end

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
	if dataMod and type(dataMod.EnsureLoaded) == "function"
		and (not dataMod.IsLoaded or not dataMod.IsLoaded()) then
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
	local slotFilter = finiteNumber(ctx.slotID) and math_floor(ctx.slotID)
		or (finiteNumber(ctx.slot) and math_floor(ctx.slot) or nil)
	if slotFilter and slotFilter <= 0 then slotFilter = nil end

	local classFile = resolvePlayerClassFile(ctx.playerClass or ctx.classFile or eq.classFile)
	local classID = classFile and CONST.CLASS_FILE_TO_ID[classFile] or nil
	local rawWS = (readable(ctx.wearScope) and type(ctx.wearScope) == "string" and ctx.wearScope ~= "")
		and string_lower(ctx.wearScope) or "all"
	local filterSetByClass = ((rawWS == "able" or rawWS == "now") and classFile ~= nil and classID ~= nil)
	local playerLevel = finiteNumber(ctx.playerLevel) and math_floor(ctx.playerLevel) or nil
	if not playerLevel and type(_G.UnitLevel) == "function" then
		local okLv, lv = pcall(_G.UnitLevel, "player")
		if okLv and finiteNumber(lv) and lv > 0 then playerLevel = math_floor(lv) end
	end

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

	local recipeByOut = getRecipeIndex().byOutputItemID
	local setReagentCache = {}

	local okSets, setsMap = pcall(dataMod.GetSets)
	if not okSets or not readable(setsMap) or type(setsMap) ~= "table" then
		return {}
	end

	local schoolMeta = ArmoryEngine.SCHOOL_BY_KEY[sk]
	local schoolShort = (schoolMeta and schoolMeta.short) or sk
	local rows = {}
	local getItemFn = (type(dataMod.GetItem) == "function") and dataMod.GetItem or nil

	for setID, setRec in pairs(setsMap) do
		if readable(setRec) and type(setRec) == "table" and type(setRec.items) == "table" and #setRec.items > 0 then
			local totalCount = #setRec.items
			local setAllowed = true
			if filterSetByClass and getItemFn then
				local ableCount = 0
				local checkedCount = 0
				for i = 1, totalCount do
					local rec = getItemFn(setRec.items[i])
					if readable(rec) and type(rec) == "table" then
						checkedCount = checkedCount + 1
						if isClassAbleResolved(rec, classFile, classID, nil) then
							ableCount = ableCount + 1
							break
						end
					end
				end
				if checkedCount > 0 and ableCount == 0 then
					setAllowed = false
				end
			end

			if setAllowed then
			local pieces = {}
			local wornCount = 0
			local basePowerSum = 0
			local schoolPowerSum = 0
			local totalPowerSum = 0
			local missingCostSum = 0
			local hasMissingCost = false
			local maxReqLv = 0
			local minReqLv = nil
			local maxQuality = 1
			local firstIcon = nil
			local matchesSlot = (slotFilter == nil)
			local pieceSearchParts = {}

			for i = 1, totalCount do
				local pid = setRec.items[i]
				local rec = getItemFn and getItemFn(pid) or nil
				local info = resolveItemBasicInfo(pid, nil, true)
				local stats = (rec and rec.stats) or EMPTY_TABLE
				local totalP, baseP, schoolP, otherMax =
					ArmoryEngine.ComputeSchoolPowerValues(stats, sk, info.equipLoc, info.subClassID)
				local delta = computeSlotDeltaFromEquipped(info.equipLoc, totalP, eq, pid, classFile or eq.classFile, nil, playerLevel, ctx.includeEnchants == true)
				local isWorn = wornIDs[pid] == true
				if isWorn then wornCount = wornCount + 1 end
				basePowerSum = basePowerSum + baseP
				schoolPowerSum = schoolPowerSum + schoolP
				totalPowerSum = totalPowerSum + totalP
				if info.reqLv > maxReqLv then maxReqLv = info.reqLv end
				if info.reqLv > 0 and (minReqLv == nil or info.reqLv < minReqLv) then minReqLv = info.reqLv end
				if (info.quality or 1) > maxQuality then maxQuality = info.quality end
				if not firstIcon and info.icon then firstIcon = info.icon end
				if info.name and info.name ~= "" then
					pieceSearchParts[#pieceSearchParts + 1] = info.name
				end

				if not matchesSlot and slotFilter then
					local slotList = CONST.EQUIPLOC_SLOTS[info.equipLoc]
					if slotList then
						for sIdx = 1, #slotList do
							if slotList[sIdx] == slotFilter then
								matchesSlot = true
								break
							end
						end
					end
				end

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
				local craftCost = recp and computeRecipeCraftCost(recp, econKey, setReagentCache) or nil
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
					basePower = baseP,
					schoolPower = schoolP,
					totalPower = totalP,
					otherMax = otherMax,
					delta = delta,
					ahPrice = ahPrice,
					craftCost = craftCost,
					costCopper = pieceCost,
					stats = stats,
					_schoolKey = sk,
					recipe = recp,
				}
			end

			if matchesSlot then
				local bonuses = {}
				local bonusParts = {}
				local thrParts = {}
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
							if thr > 0 then
								thrParts[#thrParts + 1] = "(" .. tostring(thr) .. ")"
								if txt ~= "" then
									bonusParts[#bonusParts + 1] = "(" .. tostring(thr) .. ") " .. txt
								end
							end
						end
					end
				end

				local wornText = tostring(wornCount) .. "/" .. tostring(totalCount)
				local bonusesText = table_concat(bonusParts, " | ")
				local conciseSummary = (#thrParts > 0) and (table_concat(thrParts, "/") .. "pc") or ""
				if totalPowerSum > 0 then
					local pwrTag = "+" .. tostring(roundInt(totalPowerSum)) .. " " .. schoolShort
					conciseSummary = (conciseSummary ~= "") and (conciseSummary .. " - " .. pwrTag) or pwrTag
				end
				local setName = setRec.name or ("Set #" .. tostring(setID))
				local extraSearch = bonusesText .. " " .. table_concat(pieceSearchParts, " ")
				rows[#rows + 1] = {
					key = "set:" .. tostring(setID),
					kind = "set",
					setID = setID,
					name = setName,
					setName = setName,
					_nameLower = string_lower(setName),
					_slotLower = string_lower(wornText),
					_setLower = string_lower(setName),
					_searchLower = string_lower(setName .. " " .. wornText .. " " .. conciseSummary .. " " .. extraSearch),
					_schoolKey = sk,
					icon = firstIcon or ns.QUESTION_ICON or 134400,
					quality = maxQuality,
					slotLabel = wornText,
					wornCount = wornCount,
					totalCount = totalCount,
					wornText = wornText,
					pieces = pieces,
					bonuses = bonuses,
					bonusesText = bonusesText,
					substatsText = conciseSummary,
					otherSchoolsText = "",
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
		end
	end

	table_sort(rows, function(a, b)
		if a.wornCount ~= b.wornCount then return a.wornCount > b.wornCount end
		if a.totalPower ~= b.totalPower then return a.totalPower > b.totalPower end
		local na, nb = a._nameLower or "", b._nameLower or ""
		if na ~= nb then return na < nb end
		local sa, sb = a.setID or 0, b.setID or 0
		if sa ~= sb then return sa < sb end
		return tostring(a.key or "") < tostring(b.key or "")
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
	if dataMod and type(dataMod.EnsureLoaded) == "function"
		and (not dataMod.IsLoaded or not dataMod.IsLoaded()) then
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
	local cf = resolvePlayerClassFile(
		ctx.playerClass or ctx.classFile
		or (type(eq) == "table" and eq.classFile or nil)
	)
	local wSubs = cf and CONST.CLASS_WEAPON_SUBS[cf] or nil

	local curEnchantID = (wornSlot and finiteNumber(wornSlot.enchantID)) and math_floor(wornSlot.enchantID) or 0
	local curEnchantPower = nil
	if wornSlot then
		if readable(wornSlot.enchantStats) and type(wornSlot.enchantStats) == "table" and next(wornSlot.enchantStats) ~= nil then
			curEnchantPower = ArmoryEngine.ComputeSchoolPowerValues(wornSlot.enchantStats, sk, equipLoc, subClassID, sid == 17)
		elseif (eq.schoolKey == nil or eq.schoolKey == sk) and finiteNumber(wornSlot.enchantPower, true) and wornSlot.enchantPower ~= 0 then
			curEnchantPower = wornSlot.enchantPower
		end
	end
	if curEnchantPower == nil and curEnchantID > 0 then
		local curStats = nil
		if type(dataMod.GetEnchantByID) == "function" then
			local okCur, curRec = pcall(dataMod.GetEnchantByID, curEnchantID, equipLoc)
			if okCur and readable(curRec) and type(curRec) == "table"
				and readable(curRec.stats) and type(curRec.stats) == "table" and next(curRec.stats) ~= nil then
				curStats = curRec.stats
			end
		end
		if not curStats then
			local fb = FALLBACK_ENCHANTS[curEnchantID]
			if fb and type(fb.stats) == "table" and next(fb.stats) ~= nil then
				curStats = fb.stats
			end
		end
		if curStats then
			curEnchantPower = ArmoryEngine.ComputeSchoolPowerValues(curStats, sk, equipLoc, subClassID, sid == 17)
		end
	end
	curEnchantPower = curEnchantPower or 0

	-- Query slot enchants; when Slot 16/17/18 is empty, gate categories by class weapon/armor/dual-wield proficiencies
	local rawEnchants = {}
	local function appendSlotEnchants(qEquipLoc, qClassID, qSubClassID)
		local okL, list = pcall(dataMod.GetEnchantsForSlot, qEquipLoc, qClassID, qSubClassID)
		if okL and readable(list) and type(list) == "table" then
			for j = 1, #list do
				rawEnchants[#rawEnchants + 1] = {
					ench = list[j],
					qEquipLoc = qEquipLoc,
					qSubClassID = qSubClassID,
				}
			end
		end
	end

	if not hasWornItem and sid == 16 then
		appendSlotEnchants("INVTYPE_WEAPON", 2, nil)
		if not wSubs or (wSubs[1] or wSubs[5] or wSubs[6] or wSubs[8] or wSubs[10]) then
			appendSlotEnchants("INVTYPE_2HWEAPON", 2, nil)
		end
	elseif not hasWornItem and sid == 17 then
		if not cf or (CONST.ARMOR_SUB_CLASSES[6] and CONST.ARMOR_SUB_CLASSES[6][cf] == true) then
			appendSlotEnchants("INVTYPE_SHIELD", 4, 6)
		end
		appendSlotEnchants("INVTYPE_HOLDABLE", 4, 0)
		if not cf or CONST.DUAL_WIELD_CLASSES[cf] == true then
			appendSlotEnchants("INVTYPE_WEAPONOFFHAND", 2, nil)
		end
	elseif not hasWornItem and sid == 18 then
		if not wSubs or (wSubs[2] or wSubs[3] or wSubs[18]) then
			appendSlotEnchants("INVTYPE_RANGED", 2, nil)
		end
	else
		appendSlotEnchants(equipLoc, classID, subClassID)
	end

	if #rawEnchants == 0 then
		return {}
	end

	-- Deduplicate by (enchantID, recipeSpellID or itemID) so shared enchantIDs stay distinct
	local mergedByKey = {}
	local mergedOrder = {}
	local seenEIDCount = {}
	for i = 1, #rawEnchants do
		local entry = rawEnchants[i]
		local ench = entry and entry.ench or nil
		local qEquipLoc = entry and entry.qEquipLoc or equipLoc
		local qSubClassID = entry and entry.qSubClassID or nil
		if readable(ench) and type(ench) == "table" then
			local eid = finiteNumber(ench.enchantID) and math_floor(ench.enchantID) or 0
			if eid > 0 then
				local eItemID = (finiteNumber(ench.itemID) and ench.itemID > 0) and math_floor(ench.itemID) or nil
				local eSpellID = (finiteNumber(ench.recipeSpellID) and ench.recipeSpellID > 0) and math_floor(ench.recipeSpellID) or nil
				local eReqSkill = (finiteNumber(ench.reqSkill) and ench.reqSkill > 0) and math_floor(ench.reqSkill) or nil
				local eProf = (readable(ench.prof) and type(ench.prof) == "string" and ench.prof ~= "") and ench.prof or nil
				local eName = (readable(ench.name) and type(ench.name) == "string" and ench.name ~= "") and ench.name or nil
				local eText = (readable(ench.text) and type(ench.text) == "string" and ench.text ~= "") and ench.text or nil
				local eBoP = (ench.bop == true)
				local targetEquipLoc = hasWornItem and equipLoc or qEquipLoc
				local targetSubClassID = hasWornItem and subClassID or qSubClassID
				local dedupKey = tostring(eid) .. ":" .. tostring(eSpellID or eItemID or 0)
				local cur = mergedByKey[dedupKey]
				if not cur then
					seenEIDCount[eid] = (seenEIDCount[eid] or 0) + 1
					cur = {
						enchantID = eid,
						dedupSuffix = (seenEIDCount[eid] > 1) and tostring(eSpellID or eItemID or seenEIDCount[eid]) or nil,
						itemID = eItemID,
						recipeSpellID = eSpellID,
						reqSkill = eReqSkill,
						prof = eProf,
						name = eName,
						text = eText,
						bop = eBoP,
						targetEquipLoc = targetEquipLoc,
						targetSubClassID = targetSubClassID,
						stats = cloneStats(ench.stats),
					}
					mergedByKey[dedupKey] = cur
					mergedOrder[#mergedOrder + 1] = cur
				else
					if not cur.itemID and eItemID then cur.itemID = eItemID end
					if not cur.recipeSpellID and eSpellID then cur.recipeSpellID = eSpellID end
					if not cur.reqSkill and eReqSkill then cur.reqSkill = eReqSkill end
					if not cur.prof and eProf then cur.prof = eProf end
					if (not cur.name or cur.name == "") and eName then cur.name = eName end
					if (not cur.text or cur.text == "") and eText then cur.text = eText end
					if eBoP then cur.bop = true end
					if not hasWornItem then
						local newIsWeapon = CONST.MELEE_WEAPON_EQUIPLOCS[targetEquipLoc] or CONST.RANGED_WEAPON_EQUIPLOCS[targetEquipLoc]
						local curIsWeapon = CONST.MELEE_WEAPON_EQUIPLOCS[cur.targetEquipLoc] or CONST.RANGED_WEAPON_EQUIPLOCS[cur.targetEquipLoc]
						if newIsWeapon and not curIsWeapon then
							cur.targetEquipLoc = targetEquipLoc
							cur.targetSubClassID = targetSubClassID
						end
					end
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

	local recipeIdx = getRecipeIndex()
	local recipeBySpell = recipeIdx.bySpellID
	local recipeByOut = recipeIdx.byOutputItemID
	local enchReagentCache = {}

	local rows = {}
	local divs = ArmoryEngine.COMBAT_RATING_DIVISORS
	local slotName = CONST.SLOT_NAMES[sid] or ""
	local slotLower = CONST.SLOT_LABEL_LOWER[slotName] or string_lower(slotName)

	for i = 1, #mergedOrder do
		local ench = mergedOrder[i]
		local eid = ench.enchantID
		local eItemID = ench.itemID
		local eSpellID = ench.recipeSpellID
		local stats = ench.stats or EMPTY_TABLE
		local evalEquipLoc = ench.targetEquipLoc or (hasWornItem and equipLoc or nil)
		local evalSubClassID = ench.targetSubClassID
		local totalP, baseP, schoolP, otherMax = ArmoryEngine.ComputeSchoolPowerValues(stats, sk, evalEquipLoc, evalSubClassID, sid == 17)
		local delta = totalP - curEnchantPower

		local matchedRecipe = (eSpellID and recipeBySpell[eSpellID])
			or (eItemID and recipeByOut[eItemID]) or nil
		local craftCost = matchedRecipe and computeRecipeCraftCost(matchedRecipe, econKey, enchReagentCache) or nil
		local ahPrice = nil
		if eItemID then
			if type(ns.GetCanonicalItemPrice) == "function" then
				local okC, can = pcall(ns.GetCanonicalItemPrice, eItemID, econKey)
				if okC and readable(can) and type(can) == "table" and finiteNumber(can.price) and can.price > 0 then
					ahPrice = math_floor(can.price + 0.5)
				end
			end
			if not ahPrice and type(ns.GetItemMarketPrice) == "function" then
				local okM, mp = pcall(ns.GetItemMarketPrice, eItemID, econKey)
				if okM and finiteNumber(mp) and mp > 0 then ahPrice = math_floor(mp + 0.5) end
			end
			if not ahPrice and dbMod and type(dbMod.GetPrice) == "function" then
				local okP, p = pcall(dbMod.GetPrice, tostring(eItemID), econKey)
				if okP and finiteNumber(p) and p > 0 then ahPrice = math_floor(p + 0.5) end
			end
		end

		local prof = ench.prof or (matchedRecipe and readable(matchedRecipe.prof) and matchedRecipe.prof ~= "" and matchedRecipe.prof) or nil
		local reqSkill = ench.reqSkill or (matchedRecipe and finiteNumber(matchedRecipe.skill) and matchedRecipe.skill > 0 and math_floor(matchedRecipe.skill)) or nil
		local isFormula = (prof == "enchanting")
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
		if costCopper and costCopper > 0 and totalP > 0 then
			costPerPower = math_floor((costCopper / totalP) + 0.5)
		end

		local icon = eItemID and resolveFastIcon(eItemID) or nil

		local isBoP = (ench.bop == true)
			or (not eItemID)
			or (ns.ITEM_BOP and ns.ITEM_BOP[eItemID] == true)
			or false

		local rowKey = ench.dedupSuffix and ("ench:" .. tostring(eid) .. ":" .. ench.dedupSuffix) or ("ench:" .. tostring(eid))
		local rowName = ench.name or ("Enchant #" .. tostring(eid))
		local enchText = ench.text or ""

		rows[#rows + 1] = {
			key = rowKey,
			baseKey = eItemID and tostring(eItemID) or rowKey,
			enchantID = eid,
			itemID = eItemID,
			recipeSpellID = eSpellID,
			name = rowName,
			_nameLower = string_lower(rowName),
			_slotLower = slotLower,
			_setLower = "",
			_searchLower = buildSearchLower(rowName, slotName, costSource, nil, eItemID, stats, nil, otherMax, nil, enchText),
			_schoolKey = sk,
			link = eItemID and ("item:" .. tostring(eItemID)) or nil,
			icon = icon or ns.QUESTION_ICON or 134400,
			quality = 2,
			equipLoc = equipLoc,
			slotID = sid,
			slotIDs = { sid },
			slotLabel = slotName,
			reqLv = 0,
			ilvl = 0,
			kind = kind,
			isFormula = isFormula,
			costSource = costSource,
			isLive = false,
			bop = isBoP,
			isBoP = isBoP,
			prof = prof,
			profSkill = reqSkill,
			text = enchText,
			craftCost = craftCost,
			ahPrice = ahPrice,
			costCopper = costCopper,
			basePower = baseP,
			schoolPower = schoolP,
			totalPower = totalP,
			otherMax = otherMax,
			delta = delta,
			targetSlotID = sid,
			replacedName = wornSlot and wornSlot.enchantName or nil,
			enchantLoss = false,
			isEquipped = (curEnchantID > 0 and curEnchantID == eid),
			curEnchantID = curEnchantID,
			costPerPower = costPerPower,
			hitPct = round1(statNum(stats, "hit") / divs.hit),
			critPct = round1(statNum(stats, "crit") / divs.crit),
			hastePct = round1(statNum(stats, "haste") / divs.haste),
			sta = roundInt(statNum(stats, "sta")),
			int = roundInt(statNum(stats, "int")),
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
		local na, nb = a._nameLower or "", b._nameLower or ""
		if na ~= nb then return na < nb end
		return tostring(a.key or "") < tostring(b.key or "")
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

---------------------------------------------------------------------------------------------------
-- Live Character Profile & Stats Readers (Combat-Safe, Headless-Safe)
---------------------------------------------------------------------------------------------------

do
	local CLASS_COLORS = {
		WARLOCK = { r = 0.58, g = 0.51, b = 0.79 },
		MAGE    = { r = 0.41, g = 0.80, b = 0.94 },
		PRIEST  = { r = 1.00, g = 1.00, b = 1.00 },
		ROGUE   = { r = 1.00, g = 0.96, b = 0.41 },
		WARRIOR = { r = 0.78, g = 0.61, b = 0.43 },
		HUNTER  = { r = 0.67, g = 0.83, b = 0.45 },
		DRUID   = { r = 1.00, g = 0.49, b = 0.04 },
		SHAMAN  = { r = 0.00, g = 0.44, b = 0.87 },
		PALADIN = { r = 0.96, g = 0.55, b = 0.73 },
	}
	local DEFAULT_CLASS_COLOR = { r = 0.92, g = 0.86, b = 0.66 }

	local CLASS_DISPLAY_NAMES = {
		WARLOCK = "Warlock",
		MAGE    = "Mage",
		PRIEST  = "Priest",
		ROGUE   = "Rogue",
		WARRIOR = "Warrior",
		HUNTER  = "Hunter",
		DRUID   = "Druid",
		SHAMAN  = "Shaman",
		PALADIN = "Paladin",
	}

	local CLASS_FILE_BY_NAME = {}
	for cf, displayName in pairs(CLASS_DISPLAY_NAMES) do
		CLASS_FILE_BY_NAME[string_lower(displayName)] = cf
	end

	local HEALER_CLASSES = {
		PRIEST  = true,
		DRUID   = true,
		SHAMAN  = true,
		PALADIN = true,
	}

	local RESOURCE_META = {
		[0] = {
			powerType = 0,
			key = "mana",
			label = "MANA",
			title = "Mana",
			iconName = "stat_mana",
			color = { r = 0.18, g = 0.55, b = 1.00 }, -- #2E8BFF
		},
		[1] = {
			powerType = 1,
			key = "rage",
			label = "RAGE",
			title = "Rage",
			iconName = "stat_rage",
			color = { r = 0.90, g = 0.22, b = 0.21 }, -- #E53935
		},
		[3] = {
			powerType = 3,
			key = "energy",
			label = "ENERGY",
			title = "Energy",
			iconName = "stat_energy",
			color = { r = 0.95, g = 0.79, b = 0.30 }, -- #F2C94C
		},
	}

	local STAT_COLORS = {
		health = { r = 0.18, g = 0.83, b = 0.31 }, -- #2FD34F
		str    = { r = 0.91, g = 0.21, b = 0.18 }, -- #E8352E
		int    = { r = 0.84, g = 0.40, b = 0.84 }, -- #D666D6
		agi    = { r = 0.96, g = 0.82, b = 0.30 }, -- #F5D24C
		sta    = { r = 0.94, g = 0.49, b = 0.17 }, -- #F07D2B
		crit   = { r = 0.85, g = 0.14, b = 0.14 }, -- #D92323
		spi    = { r = 0.54, g = 0.70, b = 0.95 }, -- #8AB2F2
	}

	local SPELL_SCHOOL_INDICES = {
		{ idx = 2, key = "holy",   label = "Holy" },
		{ idx = 3, key = "fire",   label = "Fire" },
		{ idx = 4, key = "nature", label = "Nature" },
		{ idx = 5, key = "frost",  label = "Frost" },
		{ idx = 6, key = "shadow", label = "Shadow" },
		{ idx = 7, key = "arcane", label = "Arcane" },
	}

	local ATTR_SPEC = {
		{ idx = 1, key = "str", label = "STRENGTH",  title = "Strength",  iconName = "stat_str",
		  desc = "Increases melee Attack Power and shield block value." },
		{ idx = 2, key = "agi", label = "AGILITY",   title = "Agility",   iconName = "stat_agi",
		  desc = "Increases armor, dodge, ranged Attack Power, and physical crit." },
		{ idx = 3, key = "sta", label = "STAMINA",   title = "Stamina",   iconName = "stat_sta",
		  desc = "Increases maximum Health (+10 Health per Stamina)." },
		{ idx = 4, key = "int", label = "INTELLECT", title = "Intellect", iconName = "stat_int",
		  desc = "Increases maximum Mana and spell critical strike chance." },
		{ idx = 5, key = "spi", label = "SPIRIT",    title = "Spirit",    iconName = "stat_spi",
		  desc = "Increases Health and Mana regeneration rates." },
	}

	local function copyColor(c)
		return { r = c.r, g = c.g, b = c.b }
	end

	local function round2(v)
		if not finiteNumber(v, true) then return 0 end
		return math_floor(v * 100 + 0.5) / 100
	end

	local function safeStringCall(fn, ...)
		if type(fn) ~= "function" then return nil end
		local ok, v = pcall(fn, ...)
		if ok and readable(v) and type(v) == "string" and v ~= "" then
			return v
		end
		return nil
	end

	local function resolveClassColor(classFile)
		local cf = (type(classFile) == "string" and classFile ~= "") and string_upper(classFile) or ""
		if cf ~= "" then
			local cClassColor = readable(_G.C_ClassColor) and type(_G.C_ClassColor) == "table" and _G.C_ClassColor or nil
			if cClassColor and type(cClassColor.GetClassColor) == "function" then
				local ok, cObj = pcall(cClassColor.GetClassColor, cf)
				if ok and readable(cObj) and type(cObj) == "table" then
					local r = finiteNumber(cObj.r)
					local g = finiteNumber(cObj.g)
					local b = finiteNumber(cObj.b)
					if r and g and b then
						return { r = r, g = g, b = b }
					end
					if type(cObj.GetRGB) == "function" then
						local okRgb, rr, gg, bb = pcall(cObj.GetRGB, cObj)
						if okRgb and finiteNumber(rr) and finiteNumber(gg) and finiteNumber(bb) then
							return { r = rr, g = gg, b = bb }
						end
					end
				end
			end
			local raidColors = readable(_G.RAID_CLASS_COLORS) and type(_G.RAID_CLASS_COLORS) == "table" and _G.RAID_CLASS_COLORS or nil
			if raidColors then
				local entry = raidColors[cf]
				if readable(entry) and type(entry) == "table" then
					local r = finiteNumber(entry.r) or finiteNumber(entry[1])
					local g = finiteNumber(entry.g) or finiteNumber(entry[2])
					local b = finiteNumber(entry.b) or finiteNumber(entry[3])
					if r and g and b then
						return { r = r, g = g, b = b }
					end
				end
			end
			local fallback = CLASS_COLORS[cf]
			if fallback then
				return copyColor(fallback)
			end
		end
		return copyColor(DEFAULT_CLASS_COLOR)
	end

	local function resolveResourceMeta(powerType, powerToken, classFile)
		if powerType ~= nil and RESOURCE_META[powerType] then
			return RESOURCE_META[powerType]
		end
		if type(powerToken) == "string" and powerToken ~= "" then
			local tok = string_upper(powerToken)
			if tok == "RAGE" then return RESOURCE_META[1] end
			if tok == "ENERGY" then return RESOURCE_META[3] end
			if tok == "MANA" then return RESOURCE_META[0] end
		end
		local cf = (type(classFile) == "string" and classFile ~= "") and string_upper(classFile) or nil
		if cf == "WARRIOR" then
			return RESOURCE_META[1]
		elseif cf == "ROGUE" then
			return RESOURCE_META[3]
		end
		return RESOURCE_META[0]
	end

	local function readUnitStatLive(statIdx)
		if type(_G.UnitStat) ~= "function" then
			return nil
		end
		local ok, r1, r2, r3, r4 = pcall(_G.UnitStat, "player", statIdx)
		if not ok then
			return nil
		end
		local n1 = finiteNumber(r1, true)
		if not n1 then
			return nil
		end
		local n2 = finiteNumber(r2, true)
		if n2 then
			local base = roundInt(n1)
			local total = roundInt(n2)
			local posBuff = finiteNumber(r3, true) and roundInt(r3) or math_max(0, total - base)
			local negBuff = finiteNumber(r4, true) and roundInt(r4) or math_min(0, total - base)
			return {
				total = total,
				base = base,
				posBuff = posBuff,
				negBuff = negBuff,
			}
		end
		local total = roundInt(n1)
		return {
			total = total,
			base = total,
			posBuff = 0,
			negBuff = 0,
		}
	end

	local function readAttackPowerLive(fn)
		if type(fn) ~= "function" then
			return nil
		end
		local ok, base, pos, neg = pcall(fn, "player")
		if not ok then
			return nil
		end
		local nBase = finiteNumber(base, true)
		if not nBase then
			return nil
		end
		local nPos = finiteNumber(pos, true) or 0
		local nNeg = finiteNumber(neg, true) or 0
		return math_max(0, roundInt(nBase + nPos + nNeg))
	end

	local function readArmorLive()
		if type(_G.UnitArmor) ~= "function" then
			return nil
		end
		local ok, a1, a2 = pcall(_G.UnitArmor, "player")
		if not ok then
			return nil
		end
		local eff = finiteNumber(a2, true)
		if eff then
			return math_max(0, roundInt(eff))
		end
		local base = finiteNumber(a1, true)
		if base then
			return math_max(0, roundInt(base))
		end
		return nil
	end

	local function readDefenseLive()
		if type(_G.UnitDefense) ~= "function" then
			return nil, nil
		end
		local ok, baseDef, bonusDef = pcall(_G.UnitDefense, "player")
		if not ok then
			return nil, nil
		end
		local nBase = finiteNumber(baseDef, true)
		if not nBase then
			return nil, nil
		end
		local nBonus = finiteNumber(bonusDef, true) or 0
		return math_max(0, roundInt(nBase + nBonus)), roundInt(nBonus)
	end

	local function sumEquippedGearStats(equippedState)
		local sum = {
			str = 0, agi = 0, sta = 0, int = 0, spi = 0,
			sp = 0, shadow = 0, fire = 0, frost = 0, arcane = 0, nature = 0, holy = 0, heal = 0,
			ap = 0, rap = 0, armor = 0, crit = 0, hit = 0, def = 0,
		}
		if not readable(equippedState) or type(equippedState) ~= "table" then
			return sum
		end
		local slots = equippedState.slots
		if not readable(slots) or type(slots) ~= "table" then
			return sum
		end
		for i = 1, #ArmoryEngine.STAT_SLOT_IDS do
			local slotID = ArmoryEngine.STAT_SLOT_IDS[i]
			local slot = slots[slotID]
			if readable(slot) and type(slot) == "table" and not slot.isCosmetic then
				local st = slot.stats
				if readable(st) and type(st) == "table" then
					for k in pairs(sum) do
						local v = finiteNumber(st[k], true)
						if v and v ~= 0 then
							sum[k] = sum[k] + v
						end
					end
				end
				local est = slot.enchantStats
				if readable(est) and type(est) == "table" then
					for k in pairs(sum) do
						local v = finiteNumber(est[k], true)
						if v and v ~= 0 then
							sum[k] = sum[k] + v
						end
					end
				end
			end
		end
		return sum
	end

	local function formatHitPct(v)
		local n = finiteNumber(v, true) or 0
		if math_abs(n - roundInt(n)) < 0.05 then
			local iv = roundInt(n)
			return (iv >= 0 and "+" or "") .. tostring(iv) .. "%"
		end
		return (n >= 0 and "+" or "") .. string_format("%.1f%%", n)
	end

	local function resolveCombatRole(sk)
		if sk == "tank" then
			return "tank", "Tank"
		elseif sk == "ranged" then
			return "ranged", "Ranged"
		elseif sk == "melee" then
			return "melee", "Melee"
		elseif sk == "healing" then
			return "healer", "Healer"
		end
		return "caster", "Caster"
	end

	local function pushSummaryLine(lines, label, value, colorKey)
		lines[#lines + 1] = {
			label = label,
			value = value,
			colorKey = colorKey or "default",
		}
	end

	local function buildCombatSummary(role, sk, classFile, combat, crit, attributes, hasLiveRAP, hasLiveDefense)
		local cf = (type(classFile) == "string" and classFile ~= "") and string_upper(classFile) or ""
		local isHealerClass = (HEALER_CLASSES[cf] == true)
		local spBySchool = (type(combat.spellBySchool) == "table") and combat.spellBySchool or EMPTY_TABLE
		local minSP = nil
		for i = 1, #SPELL_SCHOOL_INDICES do
			local v = finiteNumber(spBySchool[SPELL_SCHOOL_INDICES[i].key], true) or 0
			if minSP == nil or v < minSP then
				minSP = v
			end
		end
		minSP = minSP or 0

		local maxSP = finiteNumber(combat.maxSpellPower, true) or 0
		local spellPower = finiteNumber(combat.spellPower, true) or 0
		local healingPower = finiteNumber(combat.healingPower, true) or 0
		local attackPower = finiteNumber(combat.attackPower, true) or 0
		local rangedAttackPower = finiteNumber(combat.rangedAttackPower, true) or 0
		local armor = finiteNumber(combat.armor, true) or 0
		local defense = finiteNumber(combat.defense, true) or 0
		local meleeHit = finiteNumber(combat.meleeHit, true) or 0
		local spellHit = finiteNumber(combat.spellHit, true) or 0
		local spSchoolName = (type(combat.spSchoolName) == "string" and combat.spSchoolName ~= "") and combat.spSchoolName or "Spell"

		local critVal = (type(crit) == "table" and finiteNumber(crit.value, true)) or 0
		local critText = (type(crit) == "table" and type(crit.text) == "string" and crit.text ~= "")
			and crit.text or (tostring(roundInt(critVal)) .. "%")
		local critExact = (type(crit) == "table" and type(crit.exactText) == "string" and crit.exactText ~= "")
			and crit.exactText or string_format("%.2f%%", critVal)
		local critLabel = (type(crit) == "table" and type(crit.schoolLabel) == "string" and crit.schoolLabel ~= "")
			and crit.schoolLabel or "Spell"

		local staTotal = (type(attributes) == "table" and type(attributes.sta) == "table" and finiteNumber(attributes.sta.total, true)) or 0

		local metrics
		local lines = {}

		if role == "tank" then
			metrics = {
				{ key = "sta",   label = "Stamina",      shortLabel = "Sta",   value = staTotal,    valueText = tostring(staTotal) },
				{ key = "armor", label = "Armor",        shortLabel = "Armor", value = armor,       valueText = tostring(armor) },
				{ key = "def",   label = "Defense",      shortLabel = "Def",   value = defense,     valueText = tostring(defense) },
				{ key = "ap",    label = "Attack Power", shortLabel = "AP",    value = attackPower, valueText = tostring(attackPower) },
			}
			pushSummaryLine(lines, "Stamina", tostring(staTotal), "stamina")
			pushSummaryLine(lines, "Armor", tostring(armor), "armor")
			pushSummaryLine(lines, "Defense", tostring(defense), "defense")
			pushSummaryLine(lines, "Melee Attack Power", tostring(attackPower), "physical")
			if critVal > 0 then
				pushSummaryLine(lines, "Melee Crit", critExact, "crit")
			end
			if meleeHit ~= 0 then
				pushSummaryLine(lines, "Melee Hit", formatHitPct(meleeHit), "hit")
			end
			if isHealerClass and maxSP > 0 then
				pushSummaryLine(lines, "Spell Power (" .. spSchoolName .. ")", tostring(maxSP), "spell")
			end
		elseif role == "ranged" then
			local hitStr = formatHitPct(meleeHit)
			metrics = {
				{ key = "rap",   label = "Ranged AP",   shortLabel = "RAP",   value = rangedAttackPower, valueText = tostring(rangedAttackPower) },
				{ key = "crit",  label = "Ranged Crit", shortLabel = "Crit",  value = critVal,           valueText = critText },
				{ key = "hit",   label = "Ranged Hit",  shortLabel = "Hit",   value = meleeHit,          valueText = hitStr },
				{ key = "armor", label = "Armor",       shortLabel = "Armor", value = armor,             valueText = tostring(armor) },
			}
			pushSummaryLine(lines, "Ranged Attack Power", tostring(rangedAttackPower), "physical")
			pushSummaryLine(lines, "Ranged Crit", critExact, "crit")
			pushSummaryLine(lines, "Ranged Hit", hitStr, "hit")
			if attackPower > 0 then
				pushSummaryLine(lines, "Melee Attack Power", tostring(attackPower), "physical")
			end
			pushSummaryLine(lines, "Armor", tostring(armor), "armor")
		elseif role == "melee" then
			local hitStr = formatHitPct(meleeHit)
			metrics = {
				{ key = "ap",    label = "Attack Power", shortLabel = "AP",    value = attackPower, valueText = tostring(attackPower) },
				{ key = "crit",  label = "Melee Crit",   shortLabel = "Crit",  value = critVal,     valueText = critText },
				{ key = "hit",   label = "Melee Hit",    shortLabel = "Hit",   value = meleeHit,    valueText = hitStr },
				{ key = "armor", label = "Armor",        shortLabel = "Armor", value = armor,       valueText = tostring(armor) },
			}
			pushSummaryLine(lines, "Melee Attack Power", tostring(attackPower), "physical")
			pushSummaryLine(lines, "Melee Crit", critExact, "crit")
			pushSummaryLine(lines, "Melee Hit", hitStr, "hit")
			if hasLiveRAP and rangedAttackPower > 0 then
				pushSummaryLine(lines, "Ranged Attack Power", tostring(rangedAttackPower), "physical")
			end
			pushSummaryLine(lines, "Armor", tostring(armor), "armor")
			if hasLiveDefense and defense > 0 then
				pushSummaryLine(lines, "Defense", tostring(defense), "defense")
			end
			if isHealerClass and maxSP > 0 then
				pushSummaryLine(lines, "Spell Power (" .. spSchoolName .. ")", tostring(maxSP), "spell")
			end
		elseif role == "healer" then
			metrics = {
				{ key = "heal",  label = "Healing Power", shortLabel = "Heal",  value = healingPower, valueText = tostring(healingPower) },
				{ key = "sp",    label = "Spell Power",   shortLabel = "SP",    value = maxSP,        valueText = tostring(maxSP) },
				{ key = "crit",  label = "Spell Crit",    shortLabel = "Crit",  value = critVal,      valueText = critText },
				{ key = "armor", label = "Armor",         shortLabel = "Armor", value = armor,        valueText = tostring(armor) },
			}
			pushSummaryLine(lines, "Healing Power", tostring(healingPower), "heal")
			if maxSP > 0 then
				pushSummaryLine(lines, "Spell Power (" .. spSchoolName .. ")", tostring(maxSP), "spell")
			end
			pushSummaryLine(lines, "Spell Crit", critExact, "crit")
			if spellHit ~= 0 then
				pushSummaryLine(lines, "Spell Hit", formatHitPct(spellHit), "hit")
			end
			pushSummaryLine(lines, "Armor", tostring(armor), "armor")
		else
			local isSpecificSchool = (CONST.SPELL_SCHOOL_SET[sk] == true)
			local displaySP = isSpecificSchool and spellPower or maxSP
			local schoolMeta = isSpecificSchool and ArmoryEngine.SCHOOL_BY_KEY[sk] or nil
			local spTitle = (schoolMeta and schoolMeta.label) or spSchoolName
			local hitStr = formatHitPct(spellHit)
			metrics = {
				{ key = "sp",    label = spTitle .. " Power", shortLabel = "SP",    value = displaySP, valueText = tostring(displaySP) },
				{ key = "crit",  label = critLabel .. " Crit", shortLabel = "Crit", value = critVal,   valueText = critText },
				{ key = "hit",   label = "Spell Hit",         shortLabel = "Hit",   value = spellHit,  valueText = hitStr },
				{ key = "armor", label = "Armor",             shortLabel = "Armor", value = armor,     valueText = tostring(armor) },
			}
			if isSpecificSchool then
				pushSummaryLine(lines, "Spell Power (" .. spTitle .. ")", tostring(spellPower), "spell")
				if minSP > 0 and spellPower > minSP then
					pushSummaryLine(lines, "Base Spell Power", tostring(minSP), "spell")
				end
				for i = 1, #SPELL_SCHOOL_INDICES do
					local entry = SPELL_SCHOOL_INDICES[i]
					if entry.key ~= sk then
						local v = finiteNumber(spBySchool[entry.key], true) or 0
						if v > minSP then
							pushSummaryLine(lines, "Spell Power (" .. entry.label .. ")", tostring(v), "spell")
						end
					end
				end
			else
				if maxSP > 0 and minSP > 0 and minSP ~= maxSP then
					pushSummaryLine(lines, "Base Spell Power", tostring(minSP), "spell")
				end
				pushSummaryLine(lines, "Spell Power (" .. spSchoolName .. ")", tostring(maxSP), "spell")
			end
			if isHealerClass and healingPower > 0 then
				pushSummaryLine(lines, "Healing Power", tostring(healingPower), "heal")
			end
			pushSummaryLine(lines, "Spell Crit (" .. critLabel .. ")", critExact, "crit")
			pushSummaryLine(lines, "Spell Hit", hitStr, "hit")
			pushSummaryLine(lines, "Armor", tostring(armor), "armor")
			if attackPower > 0 then
				pushSummaryLine(lines, "Melee Attack Power", tostring(attackPower), "physical")
			end
		end

		local textParts = {}
		for i = 1, #metrics do
			local m = metrics[i]
			textParts[i] = m.shortLabel .. " " .. m.valueText
		end
		local summaryText = table_concat(textParts, " | ")

		local tooltipLines = {}
		for i = 1, #lines do
			tooltipLines[i] = lines[i].label .. ": " .. lines[i].value
		end

		return metrics, summaryText, lines, tooltipLines
	end

	local function buildAttrTooltipLines(attr, desc)
		local lines = {}
		local total = attr.total or 0
		local base = attr.base or total
		local pos = attr.posBuff or 0
		local neg = attr.negBuff or 0
		if pos > 0 or neg < 0 or base ~= total then
			local detail = "Total: " .. tostring(total) .. " (Base: " .. tostring(base)
			if pos > 0 then
				detail = detail .. ", Bonus: +" .. tostring(pos)
			end
			if neg < 0 then
				detail = detail .. ", Penalty: " .. tostring(neg)
			end
			detail = detail .. ")"
			lines[1] = detail
		else
			lines[1] = "Total: " .. tostring(total)
		end
		lines[2] = desc
		return lines
	end

	function ArmoryEngine.ReadCharacterProfile()
		local name = safeStringCall(_G.UnitName, "player") or "Player"

		local level = 60
		if type(_G.UnitLevel) == "function" then
			local okLv, lv = pcall(_G.UnitLevel, "player")
			if okLv and finiteNumber(lv) and lv > 0 then
				level = math_floor(lv)
			end
		end

		local race = safeStringCall(_G.UnitRace, "player") or ""

		local className = ""
		local classFile = ""
		if type(_G.UnitClass) == "function" then
			local okCl, cName, cFile = pcall(_G.UnitClass, "player")
			if okCl then
				if readable(cName) and type(cName) == "string" and cName ~= "" then
					className = cName
				end
				if readable(cFile) and type(cFile) == "string" and cFile ~= "" then
					classFile = string_upper(cFile)
				end
			end
		end
		if classFile == "" and className ~= "" then
			classFile = CLASS_FILE_BY_NAME[string_lower(className)] or ""
		end
		if className == "" and classFile ~= "" then
			className = CLASS_DISPLAY_NAMES[classFile] or ""
		end

		local guildName = safeStringCall(_G.GetGuildInfo, "player")
		local realmName = safeStringCall(_G.GetRealmName) or ""

		return {
			name = name,
			level = level,
			race = race,
			className = className,
			classFile = classFile,
			classColor = resolveClassColor(classFile),
			guildName = guildName,
			realmName = realmName,
		}
	end

	function ArmoryEngine.ReadCharacterStats(schoolKey, equippedState)
		local eq = (readable(equippedState) and type(equippedState) == "table") and equippedState or nil
		local classFile = resolvePlayerClassFile(eq and eq.classFile or nil)
		local sk = (readable(schoolKey) and type(schoolKey) == "string" and schoolKey ~= "")
			and string_lower(schoolKey) or ArmoryEngine.GetDefaultSchool(classFile)

		local hasLive = false

		-- 1. Primary attributes (UnitStat 1..5: Str, Agi, Sta, Int, Spi)
		local liveAttrs = {}
		local anyLiveAttr = false
		for i = 1, #ATTR_SPEC do
			local spec = ATTR_SPEC[i]
			local a = readUnitStatLive(spec.idx)
			if a then
				liveAttrs[spec.key] = a
				anyLiveAttr = true
				hasLive = true
			end
		end

		-- 2. Power type & max resource
		local livePowerType = nil
		local livePowerToken = nil
		if type(_G.UnitPowerType) == "function" then
			local okPT, pt, tok = pcall(_G.UnitPowerType, "player")
			if okPT and finiteNumber(pt) then
				livePowerType = math_floor(pt)
				if readable(tok) and type(tok) == "string" and tok ~= "" then
					livePowerToken = tok
				end
				hasLive = true
			end
		end
		local resMeta = resolveResourceMeta(livePowerType, livePowerToken, classFile)

		local liveResourceMax = nil
		if type(_G.UnitPowerMax) == "function" then
			local okPM, pm = pcall(_G.UnitPowerMax, "player")
			if okPM and finiteNumber(pm) then
				liveResourceMax = roundInt(pm)
				hasLive = true
			elseif livePowerType ~= nil then
				local okPM2, pm2 = pcall(_G.UnitPowerMax, "player", livePowerType)
				if okPM2 and finiteNumber(pm2) then
					liveResourceMax = roundInt(pm2)
					hasLive = true
				end
			end
		end

		-- 3. Health
		local liveHealthMax = nil
		if type(_G.UnitHealthMax) == "function" then
			local okHP, hp = pcall(_G.UnitHealthMax, "player")
			if okHP and finiteNumber(hp) then
				liveHealthMax = roundInt(hp)
				hasLive = true
			end
		end

		-- 4. Critical strike chances
		local liveMeleeCrit = nil
		if type(_G.GetCritChance) == "function" then
			local okMC, mc = pcall(_G.GetCritChance)
			if okMC and finiteNumber(mc, true) then
				liveMeleeCrit = math_max(0, round2(mc))
				hasLive = true
			end
		end

		local liveRangedCrit = nil
		if type(_G.GetRangedCritChance) == "function" then
			local okRC, rc = pcall(_G.GetRangedCritChance)
			if okRC and finiteNumber(rc, true) then
				liveRangedCrit = math_max(0, round2(rc))
				hasLive = true
			end
		end

		local liveSpellCritBySchool = {}
		local liveMaxSpellCrit = nil
		if type(_G.GetSpellCritChance) == "function" then
			for i = 1, #SPELL_SCHOOL_INDICES do
				local entry = SPELL_SCHOOL_INDICES[i]
				local okSC, sc = pcall(_G.GetSpellCritChance, entry.idx)
				if okSC and finiteNumber(sc, true) then
					local val = math_max(0, round2(sc))
					liveSpellCritBySchool[entry.key] = val
					if liveMaxSpellCrit == nil or val > liveMaxSpellCrit then
						liveMaxSpellCrit = val
					end
					hasLive = true
				end
			end
		end

		-- 5. Combat stats (spell power, healing, AP, RAP, armor, hit)
		local liveSPBySchool = {}
		local anyLiveSP = false
		if type(_G.GetSpellBonusDamage) == "function" then
			for i = 1, #SPELL_SCHOOL_INDICES do
				local entry = SPELL_SCHOOL_INDICES[i]
				local okSP, spv = pcall(_G.GetSpellBonusDamage, entry.idx)
				if okSP and finiteNumber(spv, true) then
					liveSPBySchool[entry.key] = math_max(0, roundInt(spv))
					anyLiveSP = true
					hasLive = true
				end
			end
		end

		local liveHealPower = nil
		if type(_G.GetSpellBonusHealing) == "function" then
			local okH, hv = pcall(_G.GetSpellBonusHealing)
			if okH and finiteNumber(hv, true) then
				liveHealPower = math_max(0, roundInt(hv))
				hasLive = true
			end
		end

		local liveAP = readAttackPowerLive(_G.UnitAttackPower)
		if liveAP ~= nil then hasLive = true end

		local liveRAP = readAttackPowerLive(_G.UnitRangedAttackPower)
		if liveRAP ~= nil then hasLive = true end

		local liveArmor = readArmorLive()
		if liveArmor ~= nil then hasLive = true end

		local liveDefense, liveDefenseBonus = readDefenseLive()
		if liveDefense ~= nil then hasLive = true end

		local liveMeleeHit = nil
		if type(_G.GetHitModifier) == "function" then
			local okMH, mh = pcall(_G.GetHitModifier)
			if okMH and finiteNumber(mh, true) then
				liveMeleeHit = round1(mh)
				hasLive = true
			end
		end

		local liveSpellHit = nil
		if type(_G.GetSpellHitModifier) == "function" then
			local okSH, sh = pcall(_G.GetSpellHitModifier)
			if okSH and finiteNumber(sh, true) then
				liveSpellHit = round1(sh)
				hasLive = true
			end
		end

		-- Build fallback gear totals only if any stat API is unavailable/secret (zero overhead on full live ticks)
		local gear = nil
		if not hasLive or not anyLiveAttr or liveHealthMax == nil or liveResourceMax == nil
			or not anyLiveSP or liveHealPower == nil or liveAP == nil or liveRAP == nil
			or liveArmor == nil or liveMeleeHit == nil or liveSpellHit == nil
			or (sk == "tank" and liveDefense == nil) then
			gear = sumEquippedGearStats(eq)
		end

		-- Finalize attributes
		local attributes = {}
		for i = 1, #ATTR_SPEC do
			local spec = ATTR_SPEC[i]
			local k = spec.key
			if liveAttrs[k] then
				attributes[k] = liveAttrs[k]
			else
				local bonus = gear and roundInt(gear[k] or 0) or 0
				local base = hasLive and 0 or 20
				attributes[k] = {
					total = math_max(0, base + bonus),
					base = base,
					posBuff = math_max(0, bonus),
					negBuff = math_min(0, bonus),
				}
			end
		end

		-- Finalize Health
		local healthTotal, healthBase, healthMod
		if liveHealthMax ~= nil then
			healthTotal = math_max(0, liveHealthMax)
			local staDelta = (attributes.sta.posBuff or 0) + (attributes.sta.negBuff or 0)
			healthMod = staDelta * 10
			healthBase = math_max(0, healthTotal - healthMod)
		else
			local staTotal = attributes.sta.total
			healthMod = staTotal * 10
			healthBase = 100
			healthTotal = healthBase + healthMod
		end
		local health = {
			total = healthTotal,
			base = healthBase,
			mod = healthMod,
		}

		-- Finalize Resource (preserve exact Rage/Energy max such as 100)
		local resourceTotal
		if liveResourceMax ~= nil then
			resourceTotal = math_max(0, liveResourceMax)
		elseif resMeta.key == "rage" or resMeta.key == "energy" then
			resourceTotal = 100
		else
			resourceTotal = 100 + (attributes.int.total * 15)
		end
		local resourceColor = copyColor(resMeta.color)
		local resource = {
			total = resourceTotal,
			key = resMeta.key,
			label = resMeta.label,
			color = copyColor(resourceColor),
		}

		-- Finalize Critical Strike
		local divs = ArmoryEngine.COMBAT_RATING_DIVISORS
		local fallbackCrit = 3.0 + ((gear and (gear.crit or 0) or 0) / divs.crit)
		local isPhysicalSchool = (sk == "melee" or sk == "ranged" or sk == "tank")
		local meleeCrit = liveMeleeCrit
		if meleeCrit == nil then
			meleeCrit = (not hasLive or isPhysicalSchool) and round2(fallbackCrit) or 0
		end
		local rangedCrit = liveRangedCrit
		if rangedCrit == nil then
			rangedCrit = (sk == "ranged" or not hasLive) and meleeCrit or 0
		end
		local spellCrit = liveMaxSpellCrit
		if spellCrit == nil then
			spellCrit = (not hasLive or not isPhysicalSchool) and round2(fallbackCrit) or 0
		end

		local activeCrit = spellCrit
		local critSchoolLabel = "Spell"
		if sk == "ranged" then
			activeCrit = rangedCrit
			critSchoolLabel = "Ranged"
		elseif sk == "melee" or sk == "tank" then
			activeCrit = meleeCrit
			critSchoolLabel = "Melee"
		elseif CONST.SPELL_SCHOOL_SET[sk] then
			if liveSpellCritBySchool[sk] ~= nil then
				activeCrit = liveSpellCritBySchool[sk]
			end
			local meta = ArmoryEngine.SCHOOL_BY_KEY[sk]
			critSchoolLabel = (meta and meta.label) or "Spell"
		end

		local crit = {
			value = round2(activeCrit),
			text = tostring(roundInt(activeCrit)) .. "%",
			exactText = string_format("%.2f%%", activeCrit),
			melee = round2(meleeCrit),
			ranged = round2(rangedCrit),
			spell = round2(spellCrit),
			schoolLabel = critSchoolLabel,
		}

		-- Finalize Combat Stats
		local spBySchool = {}
		local maxSP = 0
		local minSP = nil
		local maxSchoolLabel = nil
		if anyLiveSP then
			for i = 1, #SPELL_SCHOOL_INDICES do
				local entry = SPELL_SCHOOL_INDICES[i]
				local v = liveSPBySchool[entry.key] or 0
				spBySchool[entry.key] = v
				if v > maxSP then
					maxSP = v
					maxSchoolLabel = entry.label
				end
				if minSP == nil or v < minSP then
					minSP = v
				end
			end
		else
			local baseSp = gear and roundInt(gear.sp or 0) or 0
			for i = 1, #SPELL_SCHOOL_INDICES do
				local entry = SPELL_SCHOOL_INDICES[i]
				local v = math_max(0, baseSp + (gear and roundInt(gear[entry.key] or 0) or 0))
				spBySchool[entry.key] = v
				if v > maxSP then
					maxSP = v
					maxSchoolLabel = entry.label
				end
				if minSP == nil or v < minSP then
					minSP = v
				end
			end
		end
		minSP = minSP or 0

		local spSchoolName
		if maxSP > 0 then
			if CONST.SPELL_SCHOOL_SET[sk] and spBySchool[sk] == maxSP then
				local meta = ArmoryEngine.SCHOOL_BY_KEY[sk]
				spSchoolName = (meta and meta.label) or maxSchoolLabel or "Spell"
			elseif minSP == maxSP and not CONST.SPELL_SCHOOL_SET[sk] then
				spSchoolName = "All"
			else
				spSchoolName = maxSchoolLabel or "Spell"
			end
		else
			local meta = CONST.SPELL_SCHOOL_SET[sk] and ArmoryEngine.SCHOOL_BY_KEY[sk] or nil
			spSchoolName = (meta and meta.label) or "Spell"
		end

		local spellPower
		if CONST.SPELL_SCHOOL_SET[sk] then
			spellPower = spBySchool[sk] or 0
		else
			spellPower = minSP
		end

		local healingPower
		if liveHealPower ~= nil then
			healingPower = liveHealPower
		else
			healingPower = math_max(0, roundInt((gear and ((gear.sp or 0) + (gear.heal or 0)) or 0)))
		end

		local attackPower
		if liveAP ~= nil then
			attackPower = liveAP
		else
			local strMult = (classFile == "ROGUE" or classFile == "HUNTER" or classFile == "MAGE" or classFile == "PRIEST" or classFile == "WARLOCK") and 1 or 2
			local agiMult = (classFile == "ROGUE" or classFile == "HUNTER" or classFile == "DRUID") and 1 or 0
			attackPower = math_max(0, roundInt((gear and (gear.ap or 0) or 0) + (attributes.str.total * strMult) + (attributes.agi.total * agiMult)))
		end

		local rangedAttackPower
		if liveRAP ~= nil then
			rangedAttackPower = liveRAP
		else
			rangedAttackPower = math_max(0, roundInt((gear and ((gear.rap or 0) + (gear.ap or 0)) or 0) + (attributes.agi.total * 2)))
		end

		local armor
		if liveArmor ~= nil then
			armor = liveArmor
		else
			armor = math_max(0, roundInt((gear and (gear.armor or 0) or 0) + (attributes.agi.total * 2)))
		end

		local defense
		local defenseBonus
		if liveDefense ~= nil then
			defense = liveDefense
			defenseBonus = liveDefenseBonus or 0
		else
			defense = math_max(0, roundInt(gear and (gear.def or 0) or 0))
			defenseBonus = defense
		end

		local fallbackHit = gear and round1((gear.hit or 0) / divs.hit) or 0
		local meleeHit = (liveMeleeHit ~= nil) and liveMeleeHit or fallbackHit
		local spellHit = (liveSpellHit ~= nil) and liveSpellHit or fallbackHit

		local role, roleLabel = resolveCombatRole(sk)
		local activeHit = isPhysicalSchool and meleeHit or spellHit

		local combat = {
			spellPower = spellPower,
			maxSpellPower = maxSP,
			spSchoolName = spSchoolName,
			healingPower = healingPower,
			attackPower = attackPower,
			rangedAttackPower = rangedAttackPower,
			armor = armor,
			defense = defense,
			defenseBonus = defenseBonus,
			meleeHit = meleeHit,
			spellHit = spellHit,
			activeHit = activeHit,
			activeHitText = formatHitPct(activeHit),
			spellBySchool = spBySchool,
			role = role,
			roleLabel = roleLabel,
		}

		local summaryMetrics, summaryText, summaryLines, combatTooltipLines = buildCombatSummary(
			role, sk, classFile, combat, crit, attributes,
			(liveRAP ~= nil), (liveDefense ~= nil)
		)
		combat.summaryMetrics = summaryMetrics
		combat.summaryText = summaryText
		combat.summaryLines = summaryLines
		combat.tooltipLines = combatTooltipLines

		-- Build ordered 8-tile array matching Image 2 (2 cols x 4 rows):
		-- 1:Health, 2:Resource, 3:Strength, 4:Intellect, 5:Agility, 6:Stamina, 7:Critical Strike, 8:Spirit
		local healthLines = {
			"Maximum Health: " .. tostring(health.total),
		}
		if health.mod ~= 0 then
			local sign = (health.mod > 0) and "+" or ""
			healthLines[#healthLines + 1] = "Base: " .. tostring(health.base) .. " | Stamina Bonus: " .. sign .. tostring(health.mod)
		elseif attributes.sta.total > 0 then
			healthLines[#healthLines + 1] = "Stamina: " .. tostring(attributes.sta.total) .. " (+10 Health per Stamina)"
		else
			healthLines[#healthLines + 1] = "Stamina increases maximum Health (+10 per point)."
		end
		if combat.armor > 0 and combat.defense > 0 then
			healthLines[#healthLines + 1] = "Armor: " .. tostring(combat.armor) .. " | Defense: " .. tostring(combat.defense)
		elseif combat.armor > 0 then
			healthLines[#healthLines + 1] = "Armor: " .. tostring(combat.armor)
		elseif combat.defense > 0 then
			healthLines[#healthLines + 1] = "Defense: " .. tostring(combat.defense)
		end

		local resLines = {
			"Maximum " .. resMeta.title .. ": " .. tostring(resource.total),
		}
		if resMeta.key == "rage" then
			resLines[2] = "Generated by dealing and taking damage in combat."
		elseif resMeta.key == "energy" then
			resLines[2] = "Regenerates automatically over time for abilities."
		else
			if attributes.int.total > 0 then
				resLines[2] = "Intellect: " .. tostring(attributes.int.total) .. " (increases Max Mana and Spell Crit)"
			else
				resLines[2] = "Intellect increases maximum Mana and spell critical strike."
			end
			if attributes.spi.total > 0 then
				resLines[#resLines + 1] = "Spirit: " .. tostring(attributes.spi.total) .. " (increases Mana regeneration)"
			end
		end

		local critLines = {
			"Active (" .. crit.schoolLabel .. "): " .. crit.exactText,
		}
		if not isPhysicalSchool then
			if liveMaxSpellCrit ~= nil and crit.spell > 0 and math_abs(crit.spell - crit.value) >= 0.01 then
				critLines[#critLines + 1] = "Highest Spell Crit: " .. string_format("%.2f%%", crit.spell)
			end
			if liveMeleeCrit ~= nil and crit.melee > 0 then
				critLines[#critLines + 1] = "Melee Crit: " .. string_format("%.2f%%", crit.melee)
			end
			if liveRangedCrit ~= nil and crit.ranged > 0 and math_abs(crit.ranged - crit.melee) >= 0.01 then
				critLines[#critLines + 1] = "Ranged Crit: " .. string_format("%.2f%%", crit.ranged)
			end
		else
			if sk == "ranged" then
				if liveMeleeCrit ~= nil and crit.melee > 0 then
					critLines[#critLines + 1] = "Melee Crit: " .. string_format("%.2f%%", crit.melee)
				end
			else
				if liveRangedCrit ~= nil and crit.ranged > 0 then
					critLines[#critLines + 1] = "Ranged Crit: " .. string_format("%.2f%%", crit.ranged)
				end
			end
			if liveMaxSpellCrit ~= nil and crit.spell > 0 then
				critLines[#critLines + 1] = "Spell Crit: " .. string_format("%.2f%%", crit.spell)
			end
		end
		if #critLines < 2 then
			if isPhysicalSchool then
				critLines[2] = "Increases critical strike chance for " .. string_lower(crit.schoolLabel) .. " attacks."
			else
				critLines[2] = "Increases critical strike chance for " .. string_lower(crit.schoolLabel) .. " spells."
			end
		end

		local tiles = {
			{
				key = "health",
				label = "HEALTH",
				value = health.total,
				valueText = tostring(health.total),
				tooltipTitle = "Health",
				tooltipLines = healthLines,
				color = copyColor(STAT_COLORS.health),
				iconName = "stat_heart",
			},
			{
				key = resMeta.key,
				label = resMeta.label,
				value = resource.total,
				valueText = tostring(resource.total),
				tooltipTitle = resMeta.title,
				tooltipLines = resLines,
				color = copyColor(resourceColor),
				iconName = resMeta.iconName,
			},
			{
				key = "str",
				label = "STRENGTH",
				value = attributes.str.total,
				valueText = tostring(attributes.str.total),
				tooltipTitle = "Strength",
				tooltipLines = buildAttrTooltipLines(attributes.str, ATTR_SPEC[1].desc),
				color = copyColor(STAT_COLORS.str),
				iconName = "stat_str",
			},
			{
				key = "int",
				label = "INTELLECT",
				value = attributes.int.total,
				valueText = tostring(attributes.int.total),
				tooltipTitle = "Intellect",
				tooltipLines = buildAttrTooltipLines(attributes.int, ATTR_SPEC[4].desc),
				color = copyColor(STAT_COLORS.int),
				iconName = "stat_int",
			},
			{
				key = "agi",
				label = "AGILITY",
				value = attributes.agi.total,
				valueText = tostring(attributes.agi.total),
				tooltipTitle = "Agility",
				tooltipLines = buildAttrTooltipLines(attributes.agi, ATTR_SPEC[2].desc),
				color = copyColor(STAT_COLORS.agi),
				iconName = "stat_agi",
			},
			{
				key = "sta",
				label = "STAMINA",
				value = attributes.sta.total,
				valueText = tostring(attributes.sta.total),
				tooltipTitle = "Stamina",
				tooltipLines = buildAttrTooltipLines(attributes.sta, ATTR_SPEC[3].desc),
				color = copyColor(STAT_COLORS.sta),
				iconName = "stat_sta",
			},
			{
				key = "crit",
				label = "CRITICAL STRIKE",
				value = crit.value,
				valueText = crit.text,
				tooltipTitle = "Critical Strike",
				tooltipLines = critLines,
				color = copyColor(STAT_COLORS.crit),
				iconName = "stat_crit",
			},
			{
				key = "spi",
				label = "SPIRIT",
				value = attributes.spi.total,
				valueText = tostring(attributes.spi.total),
				tooltipTitle = "Spirit",
				tooltipLines = buildAttrTooltipLines(attributes.spi, ATTR_SPEC[5].desc),
				color = copyColor(STAT_COLORS.spi),
				iconName = "stat_spi",
			},
		}

		return {
			source = hasLive and "live" or "fallback",
			schoolKey = sk,
			classFile = classFile or "",
			role = role,
			roleLabel = roleLabel,
			powerType = resMeta.powerType,
			resourceKey = resMeta.key,
			resourceLabel = resMeta.label,
			resourceColor = copyColor(resourceColor),
			health = health,
			resource = resource,
			attributes = attributes,
			crit = crit,
			combat = combat,
			tiles = tiles,
		}
	end

	function ArmoryEngine.BuildCombatSummaryLines(statsOrCombat, schoolKey, classFile)
		if type(statsOrCombat) ~= "table" then
			return {}
		end
		if type(statsOrCombat.combat) == "table" then
			if type(statsOrCombat.combat.summaryLines) == "table" then
				return statsOrCombat.combat.summaryLines
			end
			local sk = (type(schoolKey) == "string" and schoolKey ~= "")
				and string_lower(schoolKey) or (statsOrCombat.schoolKey or "all_sp")
			local cf = (type(classFile) == "string" and classFile ~= "")
				and string_upper(classFile) or (statsOrCombat.classFile or "")
			local role = resolveCombatRole(sk)
			local _, _, lines = buildCombatSummary(
				role, sk, cf, statsOrCombat.combat, statsOrCombat.crit, statsOrCombat.attributes,
				(finiteNumber(statsOrCombat.combat.rangedAttackPower, true) or 0) > 0,
				(finiteNumber(statsOrCombat.combat.defense, true) or 0) > 0
			)
			return lines
		end
		if type(statsOrCombat.summaryLines) == "table" then
			return statsOrCombat.summaryLines
		end
		local sk = (type(schoolKey) == "string" and schoolKey ~= "") and string_lower(schoolKey) or "all_sp"
		local cf = (type(classFile) == "string" and classFile ~= "") and string_upper(classFile) or ""
		local role = resolveCombatRole(sk)
		local _, _, lines = buildCombatSummary(
			role, sk, cf, statsOrCombat, nil, nil,
			(finiteNumber(statsOrCombat.rangedAttackPower, true) or 0) > 0,
			(finiteNumber(statsOrCombat.defense, true) or 0) > 0
		)
		return lines
	end
end
