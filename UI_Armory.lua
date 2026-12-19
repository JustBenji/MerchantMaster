-- MerchantMaster UI_Armory.lua
-- Responsive 3D Paper-Doll & Spell-School Upgrade Optimizer UI provider.
-- Clean-room MerchantMaster Baron / Apple HIG implementation:
--   - Left 3D Paper-Doll & Character Stats pane (340px at >= 980px; collapses to 56px 17-slot strip < 980px)
--   - Clickable Enchant / Armor Kit badges beside all 12 enchantable slots + Enchants quick pill & compact dropdown
--   - 4 segmented modes: Upgrades | Cheap AH | BiS & Sets | Wishlist
--   - Lazy combat-safe Cols popover (zero BuildCatalog on open/toggle/reorder, clean ESC isolation)
--   - Pure ASCII, Lua 5.1 safe, zero idle OnUpdate, zero 1px top flat highlights.

local ADDON, ns = ...
if type(ns) ~= "table" then
	ADDON = ADDON or "MerchantMaster"
	ns = (type(_G.MerchantMasterNS) == "table" and _G.MerchantMasterNS) or {}
end
if ns.ArmoryUI then return end

local A = {}
ns.ArmoryUI = A

local C, H, S = {}, {}, {}

local floor, ceil, max, min, abs = math.floor, math.ceil, math.max, math.min, math.abs
local format, tostring, tonumber, type = string.format, tostring, tonumber, type
local pcall, ipairs, pairs, tsort, tconcat = pcall, ipairs, pairs, table.sort, table.concat

local APPLE_ROOT = "Interface\\AddOns\\" .. tostring(ADDON or "MerchantMaster") .. "\\Assets\\apple\\"
local ARMORY_ROOT = "Interface\\AddOns\\" .. tostring(ADDON or "MerchantMaster") .. "\\Assets\\armory\\"

---------------------------------------------------------------------------------------------------
-- Constants: Layout, Slots, Modes, Sources, Columns
---------------------------------------------------------------------------------------------------

C.SPLIT_BREAKPOINT = 980
C.LEFT_PANE_W = 340
C.PANE_GAP = 8
C.COMPACT_STRIP_H = 56
C.ROW1_H = 34
C.ROW2_H = 32
C.TABLE_TOP = -70
C.SLOT_SIZE = 32
C.ENCHANT_BTN_SIZE = 16
C.DEFAULT_CHEAP_MAX_VALUE = 5
C.DEFAULT_CHEAP_UNIT = "gold"

C.OBSIDIAN_BG = { 0.02, 0.02, 0.03, 1.0 }
C.SLOT_EMPTY_BORDER = { 0.28, 0.20, 0.13, 0.72 }
C.ENCHANT_IDLE_BG = { 0.08, 0.05, 0.04, 0.96 }
C.ENCHANT_IDLE_RING = { 0.74, 0.58, 0.32, 0.94 }
C.ENCHANT_IDLE_TEXT = { 0.92, 0.78, 0.48, 0.96 }
C.WARDROBE_BTN_FILL = { 0.14, 0.09, 0.06, 0.96 }
C.WARDROBE_BTN_STROKE = { 0.68, 0.52, 0.28, 0.90 }
C.WARDROBE_BTN_HOVER = { 0.22, 0.15, 0.10, 0.98 }
C.WARDROBE_BTN_PRESSED = { 0.10, 0.06, 0.04, 0.98 }
C.WARDROBE_BTN_TEXT = { 0.97, 0.93, 0.84, 1.0 }
C.WARDROBE_BTN_TEXT_MUTED = { 0.88, 0.80, 0.66, 1.0 }
C.WARDROBE_TILE_HOVER = { 0.85, 0.65, 0.32, 0.10 }
C.WARDROBE_TILE_STROKE = { 0.82, 0.64, 0.32, 0.28 }
C.WARDROBE_TILE_VAL = { 0.98, 0.96, 0.90, 1.0 }
C.WARDROBE_PILL_BG = { 0.07, 0.04, 0.03, 0.95 }
C.WARDROBE_PILL_STROKE = { 0.62, 0.48, 0.26, 0.65 }
C.QUALITY_BORDER = {
	[0] = { 0.62, 0.62, 0.62, 1.0 }, -- #9D9D9D Poor
	[1] = { 1.00, 1.00, 1.00, 1.0 }, -- #FFFFFF Common
	[2] = { 0.12, 1.00, 0.00, 1.0 }, -- #1EFF00 Uncommon
	[3] = { 0.00, 0.44, 0.87, 1.0 }, -- #0070DD Rare
	[4] = { 0.64, 0.21, 0.93, 1.0 }, -- #A335EE Epic
	[5] = { 1.00, 0.50, 0.00, 1.0 }, -- #FF8000 Legendary
}
C.STAT_TILE_DEFAULTS = {
	{ key = "health",   label = "HEALTH",          iconName = "stat_heart", color = { 0.18, 0.84, 0.36 } },
	{ key = "resource", label = "MANA",            iconName = "stat_mana",  color = { 0.18, 0.55, 1.00 } },
	{ key = "str",      label = "STRENGTH",        iconName = "stat_str",   color = { 0.90, 0.24, 0.24 } },
	{ key = "int",      label = "INTELLECT",       iconName = "stat_int",   color = { 0.78, 0.42, 0.86 } },
	{ key = "agi",      label = "AGILITY",         iconName = "stat_agi",   color = { 0.96, 0.80, 0.28 } },
	{ key = "sta",      label = "STAMINA",         iconName = "stat_sta",   color = { 0.94, 0.50, 0.22 } },
	{ key = "crit",     label = "CRITICAL STRIKE", iconName = "stat_crit",  color = { 0.88, 0.20, 0.24 } },
	{ key = "spi",      label = "SPIRIT",          iconName = "stat_spi",   color = { 0.54, 0.72, 0.98 } },
}
C.STAT_EVENTS = {
	UNIT_STATS = true,
	UNIT_MAXHEALTH = true,
	UNIT_MAXPOWER = true,
	UNIT_DISPLAYPOWER = true,
	UNIT_ATTACK_POWER = true,
	SPELL_POWER_CHANGED = true,
	COMBAT_RATING_UPDATE = true,
}
C.UNIT_STAT_EVENTS = {
	UNIT_STATS = true,
	UNIT_MAXHEALTH = true,
	UNIT_MAXPOWER = true,
	UNIT_DISPLAYPOWER = true,
	UNIT_ATTACK_POWER = true,
}

C.LEFT_SLOTS = {
	{ id = 1,  key = "Head",     short = "Head",   equipLoc = "INVTYPE_HEAD",     enchantable = true,  icon = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Head" },
	{ id = 2,  key = "Neck",     short = "Neck",   equipLoc = "INVTYPE_NECK",     enchantable = true,  icon = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Neck" },
	{ id = 3,  key = "Shoulder", short = "Shldr",  equipLoc = "INVTYPE_SHOULDER", enchantable = true,  icon = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Shoulder" },
	{ id = 15, key = "Back",     short = "Back",   equipLoc = "INVTYPE_CLOAK",    enchantable = true,  icon = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Chest" },
	{ id = 5,  key = "Chest",    short = "Chest",  equipLoc = "INVTYPE_CHEST",    enchantable = true,  icon = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Chest" },
	{ id = 4,  key = "Shirt",    short = "Shirt",  equipLoc = "INVTYPE_BODY",     enchantable = false, isCosmetic = true, icon = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Shirt" },
	{ id = 19, key = "Tabard",   short = "Tabard", equipLoc = "INVTYPE_TABARD",   enchantable = false, isCosmetic = true, icon = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Tabard" },
	{ id = 9,  key = "Wrist",    short = "Wrist",  equipLoc = "INVTYPE_WRIST",    enchantable = true,  icon = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Wrists" },
}

C.RIGHT_SLOTS = {
	{ id = 10, key = "Hands",     short = "Hands",  equipLoc = "INVTYPE_HAND",    enchantable = true,  icon = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Hands" },
	{ id = 6,  key = "Waist",     short = "Waist",  equipLoc = "INVTYPE_WAIST",   enchantable = false, icon = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Waist" },
	{ id = 7,  key = "Legs",      short = "Legs",   equipLoc = "INVTYPE_LEGS",    enchantable = true,  icon = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Legs" },
	{ id = 8,  key = "Feet",      short = "Feet",   equipLoc = "INVTYPE_FEET",    enchantable = true,  icon = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Feet" },
	{ id = 11, key = "Ring 1",    short = "Ring 1", equipLoc = "INVTYPE_FINGER",  enchantable = false, icon = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Finger" },
	{ id = 12, key = "Ring 2",    short = "Ring 2", equipLoc = "INVTYPE_FINGER",  enchantable = false, icon = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Finger" },
	{ id = 13, key = "Trinket 1", short = "Trink1", equipLoc = "INVTYPE_TRINKET", enchantable = false, icon = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Trinket" },
	{ id = 14, key = "Trinket 2", short = "Trink2", equipLoc = "INVTYPE_TRINKET", enchantable = false, icon = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Trinket" },
}

C.BOTTOM_SLOTS = {
	{ id = 16, key = "Main Hand", short = "MH",     equipLoc = "INVTYPE_WEAPONMAINHAND", enchantable = true, icon = "Interface\\PaperDoll\\UI-PaperDoll-Slot-MainHand" },
	{ id = 17, key = "Off Hand",  short = "OH",     equipLoc = "INVTYPE_HOLDABLE",       enchantable = true, icon = "Interface\\PaperDoll\\UI-PaperDoll-Slot-SecondaryHand" },
	{ id = 18, key = "Ranged",    short = "Ranged", equipLoc = "INVTYPE_RANGED",         enchantable = true, icon = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Ranged" },
}

C.SLOT_BY_ID = {}
C.STAT_SLOTS = {}
C.ENCHANTABLE_SLOTS = {}
for _, list in ipairs({ C.LEFT_SLOTS, C.RIGHT_SLOTS, C.BOTTOM_SLOTS }) do
	for _, spec in ipairs(list) do
		C.SLOT_BY_ID[spec.id] = spec
		if not spec.isCosmetic then
			C.STAT_SLOTS[#C.STAT_SLOTS + 1] = spec
		end
		if spec.enchantable then
			C.ENCHANTABLE_SLOTS[#C.ENCHANTABLE_SLOTS + 1] = spec
		end
	end
end

C.EQUIPLOC_LABEL = (ns.ArmoryEngine and ns.ArmoryEngine.EQUIPLOC_LABELS) or {
	INVTYPE_HEAD = "Head",
	INVTYPE_NECK = "Neck",
	INVTYPE_SHOULDER = "Shldr",
	INVTYPE_BODY = "Shirt",
	INVTYPE_CLOAK = "Back",
	INVTYPE_CHEST = "Chest",
	INVTYPE_ROBE = "Chest",
	INVTYPE_WRIST = "Wrist",
	INVTYPE_HAND = "Hands",
	INVTYPE_WAIST = "Waist",
	INVTYPE_LEGS = "Legs",
	INVTYPE_FEET = "Feet",
	INVTYPE_FINGER = "Ring",
	INVTYPE_TRINKET = "Trinket",
	INVTYPE_WEAPON = "1H",
	INVTYPE_WEAPONMAINHAND = "MH",
	INVTYPE_WEAPONOFFHAND = "OH",
	INVTYPE_2HWEAPON = "2H",
	INVTYPE_HOLDABLE = "OH",
	INVTYPE_SHIELD = "Shield",
	INVTYPE_RANGED = "Ranged",
	INVTYPE_RANGEDRIGHT = "Ranged",
	INVTYPE_THROWN = "Thrown",
	INVTYPE_RELIC = "Relic",
	INVTYPE_TABARD = "Tabard",
}

C.MODES = {
	{ key = "upgrades", label = "Upgrades",   tip = "Compare available gear upgrades against your equipped items." },
	{ key = "cheap",    label = "Cheap AH",   tip = "Find budget Auction House upgrades under your max price cap." },
	{ key = "bis",      label = "BiS & Sets", tip = "Browse Best-in-Slot items and Forever Gear Sets regardless of current AH listings." },
	{ key = "wishlist", label = "Wishlist",   tip = "View gear, enchants, and sets saved to your character wishlist." },
}

C.SOURCES = {
	{ key = "all",     label = "All Sources",      short = "All" },
	{ key = "ah",      label = "AH Only",          short = "AH" },
	{ key = "crafted", label = "Crafted",          short = "Crafted" },
	{ key = "favor",   label = "Merchant's Favor", short = "Favor" },
	{ key = "drop",    label = "World/Drop",       short = "Drop" },
}

C.WEAR_SCOPES = {
	{ key = "able", label = "Class Able (Right Conditions)", short = "Able" },
	{ key = "now",  label = "Wearable Now",                  short = "Now"  },
	{ key = "all",  label = "All Classes",                   short = "All"  },
}

-- 9 default visible columns + 11 optional toggleable columns in lazy Cols popover
C.COLUMNS = {
	{ key = "name",             label = "Item",      popoverLabel = "Item",           width = 185, minWidth = 138, grow = 1.6,  align = "LEFT",   defaultAsc = true,  locked = true, icon = true, hasStar = true,
	  hint = "Item name, source badges, and Wishlist star. Left-click previews on 3D model; Right-click / Alt+Click opens Deep Analysis; Shift-click links in chat." },
	{ key = "slotLabel",        label = "Slot",      popoverLabel = "Slot",           width = 48,  minWidth = 46,  grow = 0,    align = "LEFT",   defaultAsc = true,
	  hint = "Equipment slot or weapon hand." },
	{ key = "reqLv",            label = "Lv",        popoverLabel = "Req Level",      width = 34,  minWidth = 33,  grow = 0,    align = "RIGHT",  defaultAsc = false,
	  hint = "Minimum character level required to equip." },
	{ key = "basePower",        label = "Base",      popoverLabel = "Base SP",        width = 58,  minWidth = 54,  grow = 0,    align = "RIGHT",  defaultAsc = false,
	  hint = "Generic Spell Power (or base Attack Power / Stamina for physical/tank schools)." },
	{ key = "schoolPower",      label = "School",    popoverLabel = "School Power",   width = 68,  minWidth = 64,  grow = 0,    align = "RIGHT",  defaultAsc = false,
	  hint = "Spell power matching your selected Spell School (or weapon DPS / avoidance rating)." },
	{ key = "totalPower",       label = "Total",     popoverLabel = "Total Power",    width = 58,  minWidth = 56,  grow = 0,    align = "RIGHT",  defaultAsc = false,
	  hint = "Combined effective power: Base SP + Matching School SP." },
	{ key = "delta",            label = "+/-",       popoverLabel = "+/- Upgrade",    width = 48,  minWidth = 44,  grow = 0,    align = "RIGHT",  defaultAsc = false,
	  hint = "Power gain or loss compared to your currently equipped gear in this slot." },
	{ key = "costCopper",       label = "Min Cost",  popoverLabel = "Min Cost / Src", width = 114, minWidth = 104, grow = 0.75, align = "RIGHT",  defaultAsc = true,  currencySection = "table_armory",
	  hint = "Lowest known acquisition cost across AH, Crafting, 1/N Roll, or Merchant's Favor." },
	{ key = "costPerPower",     label = "G / Pwr",   popoverLabel = "Gold / Pwr",     width = 76,  minWidth = 68,  grow = 0.25, align = "RIGHT",  defaultAsc = true,  currencySection = "table_armory",
	  hint = "Cost efficiency per point of Total Power." },
	-- Optional 11 toggleable columns
	{ key = "substatsText",     label = "Substats",  popoverLabel = "Substats",       width = 88,  minWidth = 68,  grow = 0.45, align = "LEFT",   defaultAsc = true,  defaultHidden = true,
	  hint = "Secondary stats summary (Int, Sta, Hit, Crit, Haste, MP5)." },
	{ key = "action",           label = "Action",    popoverLabel = "Action",         width = 68,  minWidth = 64,  grow = 0.20, align = "CENTER", defaultAsc = true,  defaultHidden = true, noSort = true, isAction = true,
	  hint = "Quick action button: Buy AH or View Recipe." },
	{ key = "favorCost",        label = "Favor",     popoverLabel = "Favor Cost",     width = 64,  minWidth = 54,  grow = 0.25, align = "RIGHT",  defaultAsc = true,  defaultHidden = true,
	  hint = "Merchant's Favor token cost for Waylaid Camp gear or recipes." },
	{ key = "otherSchoolsText", label = "Other Sch", popoverLabel = "Other Schools",  width = 78,  minWidth = 68,  grow = 0.35, align = "LEFT",   defaultAsc = true,  defaultHidden = true,
	  hint = "Off-school spell power NOT counted toward your active school (warns about off-school traps)." },
	{ key = "hitPct",           label = "Hit %",     popoverLabel = "Hit %",          width = 52,  minWidth = 50,  grow = 0.15, align = "RIGHT",  defaultAsc = false, defaultHidden = true,
	  hint = "Spell or melee Hit percentage." },
	{ key = "critPct",          label = "Crit %",    popoverLabel = "Crit %",         width = 58,  minWidth = 56,  grow = 0.15, align = "RIGHT",  defaultAsc = false, defaultHidden = true,
	  hint = "Spell or melee Critical Strike percentage." },
	{ key = "hastePct",         label = "Haste",     popoverLabel = "Haste %",        width = 56,  minWidth = 54,  grow = 0.15, align = "RIGHT",  defaultAsc = false, defaultHidden = true,
	  hint = "Spell or attack Haste percentage." },
	{ key = "sta",              label = "Sta",       popoverLabel = "Stamina",        width = 46,  minWidth = 44,  grow = 0.15, align = "RIGHT",  defaultAsc = false, defaultHidden = true,
	  hint = "Stamina attribute." },
	{ key = "int",              label = "Int",       popoverLabel = "Intellect",      width = 46,  minWidth = 44,  grow = 0.15, align = "RIGHT",  defaultAsc = false, defaultHidden = true,
	  hint = "Intellect attribute." },
	{ key = "variantCount",     label = "Vars",      popoverLabel = "Variants",       width = 52,  minWidth = 48,  grow = 0.18, align = "RIGHT",  defaultAsc = false, defaultHidden = true,
	  hint = "Number of distinct priced AH suffix/itemLevel variants seen for this base item." },
	{ key = "setName",          label = "Set",       popoverLabel = "Set",            width = 86,  minWidth = 60,  grow = 0.40, align = "LEFT",   defaultAsc = true,  defaultHidden = true,
	  hint = "Gear set name if this item belongs to a Forever ItemSet." },
}

C.DEFAULT_SORT_BY_MODE = {
	upgrades = { col = "delta",      asc = false },
	cheap    = { col = "ahPrice",    asc = true  },
	bis      = { col = "bisScore",   asc = false },
	sets     = { col = "wornCount",  asc = false },
	wishlist = { col = "delta",      asc = false },
	enchants = { col = "totalPower", asc = false },
}

C.QUALITY_HEX_DARK = {
	[0] = "9d9d9d",
	[1] = "ffffff",
	[2] = "1eff00",
	[3] = "4aa3ff",
	[4] = "c87bff",
	[5] = "ff8000",
}

C.QUALITY_HEX_LIGHT = {
	[0] = "66666e",
	[1] = "1c1c1e",
	[2] = "0e7a1f",
	[3] = "005cc2",
	[4] = "7d24c2",
	[5] = "a84700",
}

---------------------------------------------------------------------------------------------------
-- Internal State
---------------------------------------------------------------------------------------------------

S.host = nil
S.latest = nil
S.view = nil
S.tbl = nil
S.mode = "upgrades"
S.bisSubMode = "items"
S.bisWeightMode = "weighted"
S.school = nil
S.selectedSlotID = nil
S.preEnchantSlotID = nil
S.enchantSlotID = nil
S.source = "all"
S.minLv = nil
S.maxLv = nil
S.upgradesOnly = true
S.upgradesOnlyByMode = { upgrades = true, cheap = false, bis = false, wishlist = false }
S.wearScope = "able"
S.wearScopeLoaded = false
S._lastLoadedDbWearScope = nil
S.includeEnchants = true
S.includeEnchantsLoaded = false
S._lastLoadedDbIncludeEnchants = nil
S.equipDirty = false
S.wearContextDirty = false
S.cheapMaxValue = C.DEFAULT_CHEAP_MAX_VALUE
S.cheapUnit = C.DEFAULT_CHEAP_UNIT
S.sortByMode = {}
S.bisSortCustomized = false
S.selectedKey = nil
S.previewLink = nil
S.previewName = nil
S.pendingPreviewItemID = nil
S.modelUnitLoaded = false
S.modelFacing = 0
S.modelZoom = 1.0
S.catalogSig = nil
S.catalogBaseSig = nil
S.catalogResult = nil
S.catalogBuilding = false
S.catalogBuildingSig = nil
S.catalogBuildToken = 0
S.equipped = nil
S.equippedSchool = nil
S.displayedRows = {}
S.prepared = {}
S.colConfigRev = 0
S.appliedColRev = nil
S.appliedColDB = nil
S.appliedSchool = nil
S.schoolLoadedKey = nil
S.schoolUserSet = false
S.dataEpoch = 0
S.lastRightW = 748
S.lastViewH = 620
S.isCompact = false
S.itemInfoPending = false
S.liveStatRerenderPending = false
S.requestedItemIDs = {}
S.requestedLiveStatIDs = {}
S.pendingItemInfoIDs = {}
S.setRowsCache = nil
S.enchantRowsCache = nil
S.wishSet = nil
S.wishSetChar = nil
S.cachedCharKey = nil
S.cachedEconKey = nil
S.confirmClearWishlist = false
S.confirmClearToken = 0
S._tagBuf = {}
S.fallbackColConfig = { order = {}, hidden = {} }
for i, col in ipairs(C.COLUMNS) do
	S.fallbackColConfig.order[i] = col.key
	if col.defaultHidden then S.fallbackColConfig.hidden[col.key] = true end
end

---------------------------------------------------------------------------------------------------
-- Safe Helpers: Secrets, Combat, Theme, Model Guards, Formatting
---------------------------------------------------------------------------------------------------

function H.readable(v)
	if _G.issecretvalue then
		local ok, r = pcall(_G.issecretvalue, v)
		if ok and r then return false end
	end
	if type(v) == "table" and _G.issecrettable then
		local ok, r = pcall(_G.issecrettable, v)
		if ok and r then return false end
	end
	return true
end

function H.safeNum(v, fb)
	if not H.readable(v) then return fb end
	local n = tonumber(v)
	if not n or n ~= n or n == math.huge or n == -math.huge then return fb end
	return n
end

function H.shown(f)
	if not f or type(f.IsShown) ~= "function" then return false end
	local ok, v = pcall(f.IsShown, f)
	return ok and H.readable(v) and v == true
end

function H.isMouseOver(f)
	if not f or type(f.IsMouseOver) ~= "function" then return false end
	local ok, v = pcall(f.IsMouseOver, f)
	return ok and H.readable(v) and v == true
end

function H.combatLocked()
	if type(_G.InCombatLockdown) ~= "function" then return false end
	local ok, v = pcall(_G.InCombatLockdown)
	return (not ok) or (not H.readable(v)) or v == true
end

function H.isShiftDown()
	if type(_G.IsShiftKeyDown) ~= "function" then return false end
	local ok, v = pcall(_G.IsShiftKeyDown)
	return ok and H.readable(v) and v == true
end

function H.isAltOrCtrlDown()
	if type(_G.IsAltKeyDown) == "function" then
		local ok, v = pcall(_G.IsAltKeyDown)
		if ok and H.readable(v) and v == true then return true end
	end
	if type(_G.IsControlKeyDown) == "function" then
		local ok, v = pcall(_G.IsControlKeyDown)
		if ok and H.readable(v) and v == true then return true end
	end
	return false
end

function H.isActive()
	if S.latest and type(S.latest.isActive) == "function" then
		local ok, v = pcall(S.latest.isActive)
		if ok and H.readable(v) then return v == true end
	end
	if S.host and type(S.host.isActive) == "function" then
		local ok, v = pcall(S.host.isActive)
		if ok and H.readable(v) then return v == true end
	end
	return S.view ~= nil and H.shown(S.view)
end

function H.getDB(ctx)
	local c = ctx or S.latest or S.host
	return (type(c) == "table" and type(c.db) == "table" and c.db)
		or (type(_G.MerchantMasterDB) == "table" and _G.MerchantMasterDB)
		or nil
end

function H.getTheme(ctx)
	local c = ctx or S.latest or S.host
	return (type(c) == "table" and type(c.theme) == "table" and c.theme) or ns.Theme
end

function H.getPalette()
	local T = H.getTheme()
	if T and type(T.GetActivePalette) == "function" then
		local p = T.GetActivePalette()
		if type(p) == "table" then return p end
	end
	if T and type(T.PALETTE) == "table" then return T.PALETTE end
	return {
		mode = "dark",
		cardBg = { 0.14, 0.15, 0.17, 0.96 },
		cardAltBg = { 0.18, 0.19, 0.22, 0.96 },
		toolbarBg = { 0.13, 0.14, 0.16, 0.96 },
		inputBg = { 0.08, 0.09, 0.11, 0.96 },
		border = { 1, 1, 1, 0.14 },
		borderStrong = { 1, 1, 1, 0.26 },
		separator = { 0.45, 0.45, 0.50, 0.35 },
		text = { 0.96, 0.96, 0.98, 1 },
		textSecondary = { 0.78, 0.80, 0.84, 1 },
		textMuted = { 0.58, 0.60, 0.64, 1 },
		gold = { 0.98, 0.83, 0.32, 1 },
		accentBlue = { 0.20, 0.62, 1.00, 1 },
		accentGreen = { 0.22, 0.82, 0.42, 1 },
		accentRed = { 1.00, 0.38, 0.40, 1 },
		accentOrange = { 1.00, 0.60, 0.20, 1 },
		glassHover = { 1, 1, 1, 0.06 },
		rowSelect = { 0.25, 0.55, 1, 0.18 },
		hexText = "ffffff",
		hexMuted = "98989d",
		hexPositive = "30d158",
		hexDanger = "ff6165",
		hexOrange = "ff9230",
		hexBlue = "5ac8fa",
	}
end

function H.goldInk(pal)
	if pal and pal.mode == "light" then
		return { 0.48, 0.30, 0.0, 1 }
	end
	return (pal and (pal.gold or pal.text)) or { 0.98, 0.83, 0.32, 1 }
end

function H.applyFont(fs, size, weight, flags)
	if not fs then return end
	local T = H.getTheme()
	if T and type(T.ApplyFont) == "function" then
		T.ApplyFont(fs, size or 11, weight or "regular", flags)
	elseif type(fs.SetFont) == "function" then
		fs:SetFont(_G.STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", size or 11, flags or "")
	end
end

function H.makeFS(parent, size, weight, justifyH, flags)
	local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	fs:SetJustifyH(justifyH or "LEFT")
	if fs.SetJustifyV then fs:SetJustifyV("MIDDLE") end
	fs:SetWordWrap(false)
	if fs.SetMaxLines then fs:SetMaxLines(1) end
	H.applyFont(fs, size or 11, weight or "regular", flags)
	return fs
end

function H.setTextColor(fs, col, aOverride)
	if not (fs and fs.SetTextColor and type(col) == "table") then return end
	fs:SetTextColor(col[1] or 1, col[2] or 1, col[3] or 1, aOverride or col[4] or 1)
end

function H.setBtnText(btn, txt)
	if not btn then return end
	if btn.SetText then btn:SetText(txt) end
	if btn.fs and btn.fs.SetText then btn.fs:SetText(txt) end
end

function H.setBtnVariant(btn, variant)
	if not btn then return end
	if type(btn.SetVariant) == "function" then
		btn:SetVariant(variant)
	end
end

function H.setBtnActive(btn, active)
	if not btn then return end
	if type(btn.SetActive) == "function" then
		btn:SetActive(active == true)
	end
end

function H.makeBtn(parent, text, w, h, variant, onClick, opts)
	opts = opts or {}
	local T = H.getTheme()
	local btn
	if T and type(T.CreatePlateButton) == "function" then
		btn = T.CreatePlateButton(parent, text or "", w or 64, h or 22, {
			variant = variant or "secondary",
			fontSize = opts.fontSize or 11,
			pill = opts.pill,
			radius = opts.radius or 8,
			border = opts.border ~= false,
			weight = opts.weight or "semibold",
			icon = opts.icon,
			iconSize = opts.iconSize,
		})
	else
		btn = _G.CreateFrame("Button", nil, parent)
		btn:SetSize(w or 64, h or 22)
		local fs = H.makeFS(btn, opts.fontSize or 11, opts.weight or "semibold", "CENTER")
		fs:SetAllPoints()
		fs:SetText(text or "")
		btn.fs = fs
	end
	if onClick and btn.SetScript then
		btn:SetScript("OnClick", onClick)
	end
	return btn
end

function H.hookScript(frame, ev, fn)
	if not frame or type(fn) ~= "function" then return end
	if type(frame.HookScript) == "function" then
		frame:HookScript(ev, fn)
	elseif type(frame.SetScript) == "function" then
		frame:SetScript(ev, fn)
	end
end

function H.showToast(msg, level)
	if not msg or msg == "" then return end
	if ns.app and ns.app.ui and ns.app.ui.toast and type(ns.app.ui.toast.ShowToast) == "function" then
		pcall(ns.app.ui.toast.ShowToast, ns.app.ui.toast, msg, level or "info")
		return
	end
	if type(_G.print) == "function" then
		_G.print("|cffffd200MerchantMaster|r: " .. tostring(msg))
	end
end

-- Guarded 3D PlayerModel method invoker (headless tests stub PlayerModel as plain Frame)
function H.callModel(model, method, ...)
	if not model or type(model[method]) ~= "function" then return false end
	local ok, res = pcall(model[method], model, ...)
	return ok, res
end

function H.getPlayerName()
	if type(_G.UnitName) == "function" then
		local ok, name = pcall(_G.UnitName, "player")
		if ok and H.readable(name) and type(name) == "string" and name ~= "" then
			return name
		end
	end
	return "Player"
end

function H.getPlayerLevel()
	if type(_G.UnitLevel) == "function" then
		local ok, lv = pcall(_G.UnitLevel, "player")
		local n = ok and H.safeNum(lv, nil)
		if n and n > 0 then return floor(n) end
	end
	return 60
end

function H.getPlayerClass()
	if type(_G.UnitClass) == "function" then
		local ok, _, classFile = pcall(_G.UnitClass, "player")
		if ok and H.readable(classFile) and type(classFile) == "string" and classFile ~= "" then
			return classFile
		end
	end
	return "WARLOCK"
end

local function extractAuthoritativeCharKey(ctx)
	if type(ctx) ~= "table" then return nil end
	local getCk = H.readable(ctx.getCharKey) and ctx.getCharKey or nil
	if type(getCk) == "function" then
		local ok, gk = pcall(getCk)
		if ok and H.readable(gk) and type(gk) == "string" and gk ~= "" then
			return gk
		end
	end
	if H.readable(ctx.charKey) and type(ctx.charKey) == "string" and ctx.charKey ~= "" then
		return ctx.charKey
	end
	return nil
end

function H.getCharKey()
	local authKey = extractAuthoritativeCharKey(S.latest) or extractAuthoritativeCharKey(S.host)
	if not authKey and type(ns.app) == "table" and H.readable(ns.app.charKey) and type(ns.app.charKey) == "string" and ns.app.charKey ~= "" then
		authKey = ns.app.charKey
	end
	if authKey then
		S.cachedCharKey = authKey
		return authKey
	end
	if S.cachedCharKey and S.cachedCharKey ~= "" then
		return S.cachedCharKey
	end
	-- Pre-login fallback: route through ArmoryDB.ResolveCharKey and NEVER cache in S.cachedCharKey.
	if ns.ArmoryDB and type(ns.ArmoryDB.ResolveCharKey) == "function" then
		local ok, ck = pcall(ns.ArmoryDB.ResolveCharKey, S.latest or S.host)
		if ok and H.readable(ck) and type(ck) == "string" and ck ~= "" then
			return ck
		end
	end
	if type(ns.Analytics) == "table" and type(ns.Analytics.Store) == "table" and type(ns.Analytics.Store.CurrentCharAndEcon) == "function" then
		local ok, ck = pcall(ns.Analytics.Store.CurrentCharAndEcon)
		if ok and H.readable(ck) and type(ck) == "string" and ck ~= "" and ck ~= "Normal-Horde-Forever-Player" then
			return ck
		end
	end
	local fullName = nil
	if type(ns.GetPlayerFullName) == "function" then
		local ok, full = pcall(ns.GetPlayerFullName)
		if ok and H.readable(full) and type(full) == "string" and full ~= "" then
			fullName = full
		end
	end
	if not fullName then
		fullName = H.getPlayerName()
	end
	if fullName and fullName ~= "" then
		local realm = nil
		if type(_G.GetRealmName) == "function" then
			local ok, r = pcall(_G.GetRealmName)
			if ok and H.readable(r) and type(r) == "string" and r ~= "" then
				realm = r
			end
		end
		realm = realm or "Forever"
		local econ = H.getEconKey()
		if not econ or econ == "" or econ == "default" then econ = "Normal-Horde" end
		return econ .. "-" .. realm .. "-" .. fullName
	end
	return "default"
end

function H.getEconKey()
	local c = S.latest or S.host
	if ns.ArmoryDB and type(ns.ArmoryDB.ResolveEconKey) == "function" then
		local ok, ek = pcall(ns.ArmoryDB.ResolveEconKey, c)
		if ok and H.readable(ek) and type(ek) == "string" and ek ~= "" then
			S.cachedEconKey = ek
			return ek
		end
	end
	for _, cand in ipairs({ S.latest, S.host }) do
		if type(cand) == "table" and type(cand.econInfo) == "table" then
			local ek = cand.econInfo.effectiveKey or cand.econInfo.key
			if H.readable(ek) and type(ek) == "string" and ek ~= "" then
				S.cachedEconKey = ek
				return ek
			end
		end
	end
	if type(ns.CurrentEconomyInfo) == "function" then
		local ok, info = pcall(ns.CurrentEconomyInfo)
		if ok and type(info) == "table" then
			local ek = info.effectiveKey or info.key
			if H.readable(ek) and type(ek) == "string" and ek ~= "" then
				S.cachedEconKey = ek
				return ek
			end
		end
	end
	if type(ns.DetectActiveEconomy) == "function" then
		local ok, detected = pcall(ns.DetectActiveEconomy)
		if ok and H.readable(detected) and type(detected) == "string" and detected ~= "" then
			S.cachedEconKey = detected
			return detected
		end
	end
	return S.cachedEconKey or "default"
end

local PROF_SHORT_FALLBACK = {
	alchemy = "Alch", blacksmithing = "BS", cooking = "Cook", enchanting = "Ench",
	engineering = "Eng", firstaid = "FA", leatherworking = "LW", tailoring = "Tailor",
}

function H.profShortLabel(profKey)
	if not H.readable(profKey) or type(profKey) ~= "string" or profKey == "" then return nil end
	local info = ns.PROF_BY_KEY and ns.PROF_BY_KEY[profKey]
	if type(info) == "table" then
		return info.short or info.label or profKey
	end
	return PROF_SHORT_FALLBACK[profKey] or (profKey:sub(1, 1):upper() .. profKey:sub(2))
end

function H.profFullLabel(profKey)
	if not H.readable(profKey) or type(profKey) ~= "string" or profKey == "" then return nil end
	local info = ns.PROF_BY_KEY and ns.PROF_BY_KEY[profKey]
	if type(info) == "table" then
		return info.full or info.label or info.short or profKey
	end
	return profKey:sub(1, 1):upper() .. profKey:sub(2)
end

function H.getSchools()
	return (ns.ArmoryEngine and ns.ArmoryEngine.SCHOOLS) or {}
end

function H.resolveDefaultSchool(dbArg)
	local db = (type(dbArg) == "table") and dbArg or H.getDB()
	local charKey = H.getCharKey()
	if not S.schoolUserSet and type(db) == "table" and charKey and charKey ~= "" then
		if S.schoolLoadedKey ~= charKey then
			local saved = (type(db.armorySchool) == "table") and db.armorySchool[charKey] or nil
			if H.readable(saved) and type(saved) == "string" and saved ~= "" then
				S.school = saved
				S.schoolLoadedKey = charKey
				return S.school
			end
			if S.cachedCharKey ~= nil then
				S.schoolLoadedKey = charKey
			end
		end
	end
	if S.school then return S.school end
	if ns.ArmoryEngine and type(ns.ArmoryEngine.GetDefaultSchool) == "function" then
		local ok, def = pcall(ns.ArmoryEngine.GetDefaultSchool, H.getPlayerClass())
		if ok and type(def) == "string" and def ~= "" then
			S.school = def
			return S.school
		end
	end
	S.school = "shadow"
	return S.school
end

function H.getSchoolMeta(schoolKey)
	local key = schoolKey or H.resolveDefaultSchool()
	for _, sc in ipairs(H.getSchools()) do
		if sc.key == key then return sc end
	end
	return { key = key, label = tostring(key), short = tostring(key) }
end

function H.fmtMoney(copper, signed)
	local n = H.safeNum(copper, nil)
	if n == nil then return "-" end
	local T = H.getTheme()
	if T and type(T.FormatMoneyText) == "function" then
		local ok, s = pcall(T.FormatMoneyText, n, signed == true, true, nil, "table_armory", 0)
		if ok and H.readable(s) and type(s) == "string" and s ~= "" then
			return s
		end
	end
	local neg = n < 0
	local a = floor(abs(n) + 0.5)
	local g = floor(a / 10000)
	local s = floor((a % 10000) / 100)
	local c = a % 100
	local pref = neg and "-" or ((signed and a > 0) and "+" or "")
	if g > 0 then
		return format("%s%dg %02ds", pref, g, s)
	elseif s > 0 then
		return format("%s%ds %02dc", pref, s, c)
	end
	return format("%s%dc", pref, c)
end

function H.fmtAge(ts)
	local t = H.safeNum(ts, nil)
	if not t or t <= 0 then return "Never" end
	local now = (type(_G.time) == "function" and H.safeNum(_G.time(), 0)) or 0
	local diff = max(0, floor(now - t))
	if diff < 60 then return format("%ds ago", diff) end
	if diff < 3600 then return format("%dm ago", floor(diff / 60)) end
	if diff < 86400 then return format("%dh ago", floor(diff / 3600)) end
	return format("%dd ago", floor(diff / 86400))
end

function H.qualityHex(q, pal)
	local tbl = (pal and pal.mode == "light") and C.QUALITY_HEX_LIGHT or C.QUALITY_HEX_DARK
	return tbl[q] or (pal and pal.hexText) or "ffffff"
end

function H.slotLabelForRow(data)
	if not data then return "-" end
	if data.kind == "set" then
		if data.wornText and data.wornText ~= "" then return data.wornText end
		return "Set"
	end
	if data.equipLoc then
		local sub = data.subClassID
		if sub == nil then sub = data.sub end
		if ns.ArmoryEngine and type(ns.ArmoryEngine.GetSlotLabel) == "function" then
			local lbl = ns.ArmoryEngine.GetSlotLabel(data.equipLoc, sub)
			if type(lbl) == "string" and lbl ~= "" then
				return lbl
			end
		end
		if data.equipLoc == "INVTYPE_RANGEDRIGHT" then
			if sub == 19 then return "Wand"
			elseif sub == 3 then return "Gun"
			elseif sub == 18 then return "Crossbow"
			end
		end
		if C.EQUIPLOC_LABEL[data.equipLoc] then
			return C.EQUIPLOC_LABEL[data.equipLoc]
		end
	end
	if data.targetSlotID and C.SLOT_BY_ID[data.targetSlotID] then
		return C.SLOT_BY_ID[data.targetSlotID].short
	end
	if data.slotLabel and data.slotLabel ~= "" then return data.slotLabel end
	if data.kind == "enchant" or data.kind == "kit" then
		local sp = S.enchantSlotID and C.SLOT_BY_ID[S.enchantSlotID]
		return sp and sp.short or "Ench"
	end
	return "-"
end

function H.sourceTagForRow(data)
	if not data then return "" end
	local k = data.kind
	if k == "ah" then return data.isLive == false and "AH*" or "AH" end
	if k == "craft_roll" then
		if data.rollChanceText and data.rollChanceText ~= "" then
			return "Roll " .. tostring(data.rollChanceText)
		end
		return "Roll"
	end
	if k == "favor" then return "Camp" end
	if k == "crafted" then return "Craft" end
	if k == "kit" then return "Kit" end
	if k == "enchant" then return H.profShortLabel(data.prof) or "Ench" end
	if k == "set" then return "Set" end
	if data.costSource and data.costSource ~= "" then return tostring(data.costSource) end
	return "Drop"
end

function H.getCheapMaxCopper()
	local v = H.safeNum(S.cheapMaxValue, C.DEFAULT_CHEAP_MAX_VALUE) or C.DEFAULT_CHEAP_MAX_VALUE
	if v < 0 then v = 0 end
	local mult = (S.cheapUnit == "gold") and 10000 or 100
	return floor(v * mult + 0.5)
end

function H.clearCheckTemplate(cb)
	if not cb then return end
	for _, fn in ipairs({
		"GetNormalTexture", "GetPushedTexture", "GetHighlightTexture",
		"GetCheckedTexture", "GetDisabledCheckedTexture", "GetDisabledTexture",
	}) do
		local tex = cb[fn] and cb[fn](cb)
		if tex then
			if tex.SetTexture then tex:SetTexture(nil) end
			if tex.SetAlpha then tex:SetAlpha(0) end
			if tex.Hide then tex:Hide() end
		end
	end
	for _, cand in ipairs({ cb.Text, cb.text }) do
		if type(cand) == "table" then
			if cand.SetText then cand:SetText("") end
			if cand.Hide then cand:Hide() end
			if cand.SetAlpha then cand:SetAlpha(0) end
		end
	end
	if cb.GetRegions then
		for _, reg in ipairs({ cb:GetRegions() }) do
			if reg and reg.GetObjectType and reg:GetObjectType() == "FontString" then
				if reg.SetText then reg:SetText("") end
				if reg.Hide then reg:Hide() end
				if reg.SetAlpha then reg:SetAlpha(0) end
			end
		end
	end
end

function H.paintCheckBox(cb)
	if not (cb and cb._mmSkinned) then return end
	local pal = H.getPalette()
	local isLight = (pal and pal.mode == "light")
	local on = (cb.GetChecked and cb:GetChecked() == true)
	local en = (not cb.IsEnabled) or (cb:IsEnabled() ~= false)
	local alpha = en and 1.0 or 0.45

	if cb._mmFill then
		local fillCol
		if on then
			fillCol = pal.accentGreen or pal.accentBlue or { 0.22, 0.82, 0.42, 1 }
		else
			fillCol = pal.inputBg or (isLight and { 0.94, 0.95, 0.97, 0.96 } or { 0.08, 0.09, 0.11, 0.96 })
		end
		if cb._mmFill.SetColor then
			cb._mmFill:SetColor(fillCol[1], fillCol[2], fillCol[3], (fillCol[4] or 0.96) * alpha)
		elseif cb._mmFill.SetColorTexture then
			cb._mmFill:SetColorTexture(fillCol[1], fillCol[2], fillCol[3], (fillCol[4] or 0.96) * alpha)
		end
	end
	if cb._mmStroke then
		local bdCol
		if on then
			bdCol = pal.accentGreen or pal.accentBlue or { 0.22, 0.82, 0.42, 1 }
		else
			bdCol = pal.borderStrong or pal.border or { 0.55, 0.58, 0.64, 0.55 }
		end
		local bdA = on and 0.90 or max(0.35, bdCol[4] or 0.45)
		if cb._mmStroke.SetColor then
			cb._mmStroke:SetColor(bdCol[1], bdCol[2], bdCol[3], bdA * alpha)
		elseif cb._mmStroke.SetColorTexture then
			cb._mmStroke:SetColorTexture(bdCol[1], bdCol[2], bdCol[3], bdA * alpha)
		end
	end
	if cb._mmCheck then
		cb._mmCheck:SetShown(on)
		if cb._mmCheck.SetVertexColor then
			if isLight then
				cb._mmCheck:SetVertexColor(1, 1, 1, alpha)
			else
				cb._mmCheck:SetVertexColor(0.04, 0.06, 0.05, alpha)
			end
		end
	end
	H.clearCheckTemplate(cb)
end

function H.skinCheckBox(cb)
	if not cb or cb._mmSkinned then return cb end
	cb._mmSkinned = true
	cb:SetSize(18, 18)
	H.clearCheckTemplate(cb)

	local T = H.getTheme()
	local box = _G.CreateFrame("Frame", nil, cb)
	box:SetSize(16, 16)
	box:SetPoint("CENTER", cb, "CENTER", 0, 0)
	if T and type(T.RoundRect) == "function" and T.ASSETS and T.ASSETS.glass_r8_fill and T.ASSETS.glass_r8_stroke then
		cb._mmFill = T.RoundRect(cb, box, "ARTWORK", 0, 4, 0, 0.08, 0.09, 0.11, 0.95, T.ASSETS.glass_r8_fill)
		cb._mmStroke = T.RoundRect(cb, box, "ARTWORK", 1, 4, 0, 0.55, 0.58, 0.64, 0.50, T.ASSETS.glass_r8_stroke)
		cb._mmHov = T.RoundRect(cb, box, "HIGHLIGHT", 0, 4, 0, 1, 1, 1, 0.10, T.ASSETS.glass_r8_fill)
	else
		local bg = box:CreateTexture(nil, "ARTWORK")
		bg:SetAllPoints(box)
		bg:SetColorTexture(0.08, 0.09, 0.11, 0.95)
		cb._mmFill = bg
		local hov = box:CreateTexture(nil, "HIGHLIGHT")
		hov:SetAllPoints(box)
		hov:SetColorTexture(1, 1, 1, 0.10)
		cb._mmHov = hov
	end

	local chk = cb:CreateTexture(nil, "OVERLAY")
	chk:SetSize(11, 11)
	chk:SetPoint("CENTER", box, "CENTER", 0, 0)
	chk:SetTexture((T and T.ASSETS and T.ASSETS.icon_check) or (APPLE_ROOT .. "icon_check"))
	chk:Hide()
	cb._mmBox = box
	cb._mmCheck = chk

	local origSetChecked = cb.SetChecked
	if origSetChecked then
		function cb:SetChecked(val)
			origSetChecked(self, val)
			H.paintCheckBox(self)
		end
	end
	local origSetEnabled = cb.SetEnabled
	if origSetEnabled then
		function cb:SetEnabled(val)
			origSetEnabled(self, val)
			H.paintCheckBox(self)
		end
	end
	local origEnable = cb.Enable
	if origEnable then
		function cb:Enable()
			origEnable(self)
			H.paintCheckBox(self)
		end
	end
	local origDisable = cb.Disable
	if origDisable then
		function cb:Disable()
			origDisable(self)
			H.paintCheckBox(self)
		end
	end
	H.hookScript(cb, "PostClick", function(self) H.paintCheckBox(self) end)
	H.hookScript(cb, "OnShow", function(self) H.paintCheckBox(self) end)
	H.paintCheckBox(cb)
	return cb
end

function H.noteRequestedItem(itemID)
	local id = H.safeNum(itemID, nil)
	if not id or id <= 0 then return end
	S.requestedItemIDs[floor(id)] = true
end

function H.setHostStatus(msg)
	local st = (S.latest and S.latest.statusText) or (S.host and S.host.statusText) or (ns.app and ns.app.ui and ns.app.ui.statusText)
	if st and type(st.SetText) == "function" then
		pcall(st.SetText, st, tostring(msg or ""))
	end
end

function H.copyColumn(col)
	local out = {}
	for k, v in pairs(col) do out[k] = v end
	return out
end

function H.liftAndShowTooltip()
	local gt = _G.GameTooltip
	if not gt then return end
	local T = H.getTheme()
	if T and type(T.LiftTooltip) == "function" then
		pcall(T.LiftTooltip, gt)
	end
	if gt.Show then gt:Show() end
end

function H.hideTooltip()
	if type(_G.GameTooltip_Hide) == "function" then
		_G.GameTooltip_Hide()
	elseif _G.GameTooltip and type(_G.GameTooltip.Hide) == "function" then
		_G.GameTooltip:Hide()
	end
end

function H.attachTooltip(frame, title, body, anchor)
	if not frame then return end
	H.hookScript(frame, "OnEnter", function(self)
		local gt = _G.GameTooltip
		if not (gt and gt.SetOwner) then return end
		gt:SetOwner(self, anchor or "ANCHOR_TOP")
		gt:AddLine(tostring(title or ""), 1, 0.84, 0.25)
		if type(body) == "table" then
			for _, line in ipairs(body) do
				if type(line) == "string" and line ~= "" then
					gt:AddLine(line, 0.92, 0.94, 0.98, true)
				end
			end
		elseif body and body ~= "" then
			gt:AddLine(tostring(body), 0.92, 0.94, 0.98, true)
		end
		H.liftAndShowTooltip()
	end)
	H.hookScript(frame, "OnLeave", H.hideTooltip)
	H.hookScript(frame, "OnHide", H.hideTooltip)
end

---------------------------------------------------------------------------------------------------
-- Column Config Persistence (MerchantMasterDB.armoryColumns) & In-Place Reflow
---------------------------------------------------------------------------------------------------

function H.normalizeColumnConfig(db)
	local byKey = {}
	for _, col in ipairs(C.COLUMNS) do byKey[col.key] = col end
	local raw
	if type(db) == "table" then
		if type(db.armoryColumns) ~= "table" then
			db.armoryColumns = { order = {}, hidden = {} }
			for i, col in ipairs(C.COLUMNS) do
				db.armoryColumns.order[i] = col.key
				if col.defaultHidden then db.armoryColumns.hidden[col.key] = true end
			end
		end
		raw = db.armoryColumns
	else
		raw = S.fallbackColConfig
	end
	if type(raw.order) ~= "table" then raw.order = {} end
	if type(raw.hidden) ~= "table" then raw.hidden = {} end

	local seen = {}
	local clean = {}
	clean[1] = "name"
	seen.name = true
	for _, k in ipairs(raw.order) do
		if byKey[k] and not seen[k] then
			seen[k] = true
			clean[#clean + 1] = k
		end
	end
	for _, col in ipairs(C.COLUMNS) do
		if not seen[col.key] then
			seen[col.key] = true
			clean[#clean + 1] = col.key
			if col.defaultHidden and raw.hidden[col.key] == nil then
				raw.hidden[col.key] = true
			end
		end
	end
	raw.order = clean
	raw.hidden.name = nil
	return raw, byKey
end

function H.getActiveColumnDefs(db)
	local cfg, byKey = H.normalizeColumnConfig(db)
	local active = {}
	local sc = H.getSchoolMeta(H.resolveDefaultSchool())
	local baseLbl = "Base"
	local schoolLbl = sc.short or "School"
	local baseHint = "Generic Spell Power (all spell schools)."
	local schoolHint = "Spell power matching " .. tostring(sc.label or "your active school") .. "."
	if sc.key == "melee" then
		baseLbl = "AP"
		schoolLbl = "DPS"
		baseHint = "Attack Power (including Strength & Agility conversion)."
		schoolHint = "Normalized melee weapon DPS power."
	elseif sc.key == "ranged" then
		baseLbl = "RAP"
		schoolLbl = "DPS"
		baseHint = "Ranged Attack Power (including Agility conversion)."
		schoolHint = "Normalized ranged weapon DPS power."
	elseif sc.key == "tank" then
		baseLbl = "Sta"
		schoolLbl = "Def/Avd"
		baseHint = "Stamina rating contribution."
		schoolHint = "Combined Defense, Dodge, Parry, and Block avoidance rating."
	elseif sc.key == "all_sp" then
		baseLbl = "Base"
		schoolLbl = "Max Sch"
		baseHint = "Generic Spell Power (applies to all schools)."
		schoolHint = "Highest single-school Spell Power bonus on the item."
	end
	for _, key in ipairs(cfg.order) do
		local base = byKey[key]
		if base and (base.locked or cfg.hidden[key] ~= true) then
			local col = H.copyColumn(base)
			if col.key == "basePower" then
				col.label = baseLbl
				col.hint = baseHint
			elseif col.key == "schoolPower" then
				col.label = schoolLbl
				col.hint = schoolHint
			end
			active[#active + 1] = col
		end
	end
	return active, cfg
end

function H.currentSortModeKey()
	if S.enchantSlotID ~= nil then return "enchants" end
	if S.mode == "bis" and S.bisSubMode == "sets" then return "sets" end
	return S.mode or "upgrades"
end

function H.getModeSortState(modeKey)
	local mk = modeKey or H.currentSortModeKey()
	if not S.sortByMode[mk] then
		local def = C.DEFAULT_SORT_BY_MODE[mk] or { col = "delta", asc = false }
		S.sortByMode[mk] = { col = def.col, asc = def.asc == true }
	end
	return S.sortByMode[mk]
end

function H.headerSortCol(sortCol)
	if sortCol == "ahPrice" then return "costCopper" end
	if sortCol == "bisScore" then return "totalPower" end
	if sortCol == "wornCount" then return "slotLabel" end
	return sortCol
end

function H.resolveSort()
	local mk = H.currentSortModeKey()
	local st = H.getModeSortState(mk)
	if mk == "bis" and not S.bisSortCustomized then
		st.col = (S.bisWeightMode == "pure") and "totalPower" or "bisScore"
		st.asc = false
	end
	return st.col, st.asc == true
end

function H.syncHostSort()
	local sortCol, sortAsc = H.resolveSort()
	if not (S.view and H.shown(S.view)) then
		return sortCol, sortAsc
	end
	local hdrCol = H.headerSortCol(sortCol)
	local appSort = ns.app and ns.app.sortState and ns.app.sortState.armory
	if type(appSort) == "table" then
		appSort.col = hdrCol
		appSort.asc = sortAsc
	end
	return sortCol, sortAsc
end

function H.setSort(colKey, asc)
	local mk = H.currentSortModeKey()
	local st = H.getModeSortState(mk)
	st.col = colKey
	st.asc = (asc == true)
	if mk == "bis" then S.bisSortCustomized = true end
	H.syncHostSort()
end

function H.measureFSWidth(fs)
	if not fs then return nil end
	if type(fs.GetUnboundedStringWidth) == "function" then
		local ok, w = pcall(fs.GetUnboundedStringWidth, fs)
		if ok and H.readable(w) and type(w) == "number" then return w end
	end
	if type(fs.GetStringWidth) == "function" then
		local ok, w = pcall(fs.GetStringWidth, fs)
		if ok and H.readable(w) and type(w) == "number" then return w end
	end
	return nil
end

function H.utf8CharEnds(s)
	local ends = {}
	local n = 0
	local i, len = 1, #s
	while i <= len do
		local b = string.byte(s, i)
		local e = i
		if b and b >= 192 then
			while e < len do
				local nb = string.byte(s, e + 1)
				if nb and nb >= 128 and nb < 192 then
					e = e + 1
				else
					break
				end
			end
		end
		n = n + 1
		ends[n] = e
		i = e + 1
	end
	return ends, n
end

function H.truncateHeaderFS(fs, availW)
	if not (fs and fs.GetText and fs.SetText) then return end
	local curW = H.measureFSWidth(fs)
	if not curW then return end
	local txt = fs:GetText()
	if type(txt) ~= "string" or txt == "" then return end
	if curW <= availW then return end
	local iconIdx = txt:find(" |T", 1, true)
	local base = iconIdx and txt:sub(1, iconIdx - 1) or txt
	local suffix = iconIdx and txt:sub(iconIdx) or ""
	local ends, charCount = H.utf8CharEnds(base)
	local ci = charCount
	while ci > 1 do
		ci = ci - 1
		local cand = base:sub(1, ends[ci]) .. ".." .. suffix
		fs:SetText(cand)
		local w = H.measureFSWidth(fs)
		if w and w <= availW then return end
	end
	if suffix ~= "" and charCount >= 1 then
		fs:SetText(base:sub(1, ends[1]) .. suffix)
	end
end

function H.updateTableHeaders()
	local t = S.tbl
	if not t then return end
	H.syncHostSort()
	if type(t.updateHeaders) == "function" then
		pcall(t.updateHeaders)
	end
	for i, col in ipairs(t.columns or {}) do
		local btn = t.headerBtns and t.headerBtns[i]
		if btn then
			if col.noSort and btn.GetHighlightTexture then
				local okH, hl = pcall(btn.GetHighlightTexture, btn)
				if okH and hl and hl.SetAlpha then hl:SetAlpha(0) end
			elseif col.noSort and btn.GetRegions then
				for _, reg in ipairs({ btn:GetRegions() }) do
					if reg and reg.GetDrawLayer then
						local okL, layer = pcall(reg.GetDrawLayer, reg)
						if okL and layer == "HIGHLIGHT" and reg.SetAlpha then reg:SetAlpha(0) end
					end
				end
			end
			if btn.fs then
				H.truncateHeaderFS(btn.fs, max(8, (col.width or 30) - 6))
			end
		end
	end
end

function H.styleFallbackHeaders()
	local t = S.tbl
	if not (t and t.columns) then return end
	local pal = H.getPalette()
	local sortCol, sortAsc = H.resolveSort()
	local hdrCol = H.headerSortCol(sortCol)
	local activeCol = pal.text or { 0.96, 0.96, 0.98, 1 }
	local mutedCol = pal.textMuted or pal.textSecondary or { 0.62, 0.64, 0.68, 1 }
	local blueCol = pal.accentBlue or { 0.20, 0.62, 1.0, 1 }
	for i, col in ipairs(t.columns) do
		local btn = t.headerBtns and t.headerBtns[i]
		if btn and btn.fs then
			local lbl = col.label or ""
			if col.key == hdrCol and not col.noSort then
				local dir = sortAsc and " ^" or " v"
				btn.fs:SetText(lbl .. dir)
				H.setTextColor(btn.fs, activeCol)
				if btn.bg and btn.bg.SetColorTexture then
					btn.bg:SetColorTexture(blueCol[1], blueCol[2], blueCol[3], 0.10)
				end
			else
				btn.fs:SetText(lbl)
				H.setTextColor(btn.fs, mutedCol)
				if btn.bg and btn.bg.SetColorTexture then
					btn.bg:SetColorTexture(0, 0, 0, 0)
				end
			end
		end
	end
end

function H.refitRowNameCell(r, nameCol)
	if not (r and r.data and nameCol and r.cellGroup and r.cellGroup.cellsByKey and r.cellGroup.cellsByKey.name) then
		return
	end
	if r._lastNameColW == nameCol.width then return end
	r._lastNameColW = nameCol.width
	local nc = r.cellGroup.cellsByKey.name
	if nc and nc.fs then
		local pal = H.getPalette()
		local isLight = pal and pal.mode == "light"
		local mutedHex = (pal and pal.hexMuted) or (isLight and "6e6e73" or "8e8e93")
		local okHex = (pal and (pal.hexPositive or pal.hexSuccess)) or (isLight and "007a2b" or "30d158")
		local badHex = (pal and (pal.hexDanger or pal.hexNegative)) or (isLight and "b8141a" or "ff6165")
		local warnHex = (pal and pal.hexOrange) or (isLight and "b85c00" or "ff9230")
		local dash = "|cff" .. mutedHex .. "-|r"
		local text, qHex, rawName, suffixStr = H.formatCellForCol("name", r.data, pal, mutedHex, okHex, badHex, warnHex, dash)
		nc.fs:SetText(text)
		if suffixStr and suffixStr ~= "" then
			local availW = max(24, (nameCol.width or 180) - 31)
			local curW = H.measureFSWidth(nc.fs)
			if curW and curW > availW then
				H.fitNameWithTags(nc.fs, qHex, rawName, suffixStr, availW)
			end
		end
	end
end

function H.refitVisibleRowNames(t)
	if not (t and t.columns) then return end
	local nameCol = nil
	for _, col in ipairs(t.columns) do
		if col.key == "name" then nameCol = col; break end
	end
	if not nameCol then return end
	if t.scrollBox and type(t.scrollBox.ForEachFrame) == "function" then
		t.scrollBox:ForEachFrame(function(r)
			H.refitRowNameCell(r, nameCol)
		end)
	elseif type(t.pool) == "table" then
		for _, r in ipairs(t.pool) do
			if H.shown(r) then
				H.refitRowNameCell(r, nameCol)
			end
		end
	end
end

function H.clampActionButtonsForTable(t)
	if not (t and t.columns and t.scrollBox and type(t.scrollBox.ForEachFrame) == "function") then return end
	local actColW
	for _, col in ipairs(t.columns) do
		if col.isAction then actColW = col.width; break end
	end
	if not actColW then return end
	local btnW = max(20, min(64, floor(actColW - 6)))
	t.scrollBox:ForEachFrame(function(r)
		local cell = r.cellGroup and r.cellGroup.cellsByKey and r.cellGroup.cellsByKey.action
		if cell and cell.actionBtn and cell.actionBtn.SetWidth then
			cell.actionBtn:SetWidth(btnW)
		end
	end)
end

function H.snapScrollBoxHeight(insetHOverride)
	local t = S.tbl
	if not (t and t.scrollBox and t.inset) then return end
	local inset = t.inset
	local sb = t.scrollBox
	local insetH = H.safeNum(insetHOverride, nil)
	if not insetH or insetH <= 32 then
		insetH = inset.GetHeight and H.safeNum(inset:GetHeight(), 0) or 0
	end
	if not insetH or insetH <= 32 then
		local baseH = H.safeNum(S.lastViewH, 0) or 0
		if baseH > 120 then
			local topUsed = abs(S.tableTop or C.TABLE_TOP) + 27 + (S.isCompact and (C.COMPACT_STRIP_H + 6) or 0)
			insetH = max(0, baseH - topUsed)
		end
	end
	if not insetH or insetH <= 32 then return end

	local rowH = (t.rowHeight and t.rowHeight > 0) and t.rowHeight or 22
	local topPad = 5
	local minBottomPad = 6
	local availH = max(rowH, insetH - topPad - minBottomPad)
	local visibleRows = max(1, floor(availH / rowH))
	local snapH = visibleRows * rowH
	local bottomPad = max(minBottomPad, floor(insetH - topPad - snapH + 0.5))

	if sb.SetClipsChildren then sb:SetClipsChildren(true) end
	if sb._armorySnapTopPad == topPad and sb._armorySnapBottomPad == bottomPad and sb._armoryVisibleRows == visibleRows then
		return
	end
	sb._armorySnapTopPad = topPad
	sb._armorySnapBottomPad = bottomPad
	sb._armoryVisibleRows = visibleRows
	sb:ClearAllPoints()
	sb:SetPoint("TOPLEFT", inset, "TOPLEFT", 6, -topPad)
	sb:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -18, bottomPad)
end

function H.layoutTable(rightW, deferScrollRefresh)
	local t = S.tbl
	if not t then return end
	local w = max(320, H.safeNum(rightW, S.lastRightW) or 748)
	S.lastRightW = w
	local cols = t.columns or {}
	local minimum = 4
	for _, col in ipairs(cols) do
		if not col._baseMinW then col._baseMinW = col.minWidth or col.width end
		col.minWidth = col._baseMinW
		minimum = minimum + col.minWidth + 5
	end
	local tblW = max(300, w - 24)
	if t.scrollBox and type(t.scrollBox.GetWidth) == "function" then
		local sbW = H.safeNum(t.scrollBox:GetWidth(), 0) or 0
		if sbW >= 300 then tblW = min(tblW, floor(sbW)) end
	end
	if tblW < minimum and #cols > 0 then
		local gapBudget = 4 + #cols * 5
		local availW = max(#cols * 8, floor(tblW - gapBudget))
		local curW = 0
		for _, col in ipairs(cols) do curW = curW + col.minWidth end
		local scale = availW / max(1, curW)

		local floors = {}
		local floorSum = 0
		local nonFixedCount = 0
		for i, col in ipairs(cols) do
			local f
			if col.key == "name" then
				f = (tblW >= 420) and 96 or 56
			elseif col.key == "costCopper" then
				f = (tblW >= 420) and 72 or 48
			elseif col.isAction then
				f = 38
			else
				f = 16
				nonFixedCount = nonFixedCount + 1
			end
			floors[i] = f
			floorSum = floorSum + f
		end

		if floorSum > availW then
			local excess = floorSum - availW
			if nonFixedCount > 0 then
				local trimEach = ceil(excess / nonFixedCount)
				for i, col in ipairs(cols) do
					if col.key ~= "name" and col.key ~= "costCopper" and not col.isAction then
						local nextF = max(8, floors[i] - trimEach)
						floorSum = floorSum - (floors[i] - nextF)
						floors[i] = nextF
					end
				end
			end
			if floorSum > availW then
				local fScale = availW / max(1, floorSum)
				floorSum = 0
				for i = 1, #cols do
					floors[i] = max(8, floor(floors[i] * fScale))
					floorSum = floorSum + floors[i]
				end
			end
		end

		local sumW = 0
		for i, col in ipairs(cols) do
			local scaled = max(floors[i], floor(col.minWidth * scale))
			col.minWidth = scaled
			sumW = sumW + scaled
		end

		if sumW > availW then
			local surplus = 0
			for i, col in ipairs(cols) do
				surplus = surplus + max(0, col.minWidth - floors[i])
			end
			local over = sumW - availW
			if surplus > 0 then
				local keepRatio = max(0, (surplus - over) / surplus)
				sumW = 0
				for i, col in ipairs(cols) do
					local above = max(0, col.minWidth - floors[i])
					col.minWidth = floors[i] + floor(above * keepRatio)
					sumW = sumW + col.minWidth
				end
			end
			local guard = #cols * 2
			while sumW > availW and guard > 0 do
				guard = guard - 1
				local bestIdx, bestAbove = nil, 0
				for i, col in ipairs(cols) do
					local above = col.minWidth - floors[i]
					if above > bestAbove then
						bestAbove = above
						bestIdx = i
					end
				end
				if not bestIdx then break end
				cols[bestIdx].minWidth = cols[bestIdx].minWidth - 1
				sumW = sumW - 1
			end
		end
	end
	t._layoutDirty = true
	if ns.Window and type(ns.Window.LayoutTable) == "function" then
		ns.Window.LayoutTable(t, tblW, 1, deferScrollRefresh)
		local baseLayoutRow = t.layoutRow
		if type(baseLayoutRow) == "function" and baseLayoutRow ~= t._armoryLayoutRowFn then
			local wrapped
			wrapped = function(r)
				baseLayoutRow(r)
				if r then r._lastLayoutEpoch = t._layoutEpoch end
				local actCell = r.cellGroup and r.cellGroup.cellsByKey and r.cellGroup.cellsByKey.action
				if actCell and actCell.actionBtn then
					for _, col in ipairs(t.columns or {}) do
						if col.isAction then
							actCell.actionBtn:SetWidth(max(20, min(64, floor((col.width or 66) - 6))))
							break
						end
					end
				end
				if r and r.data and r.cellGroup and r.cellGroup.cellsByKey and r.cellGroup.cellsByKey.name then
					local nameCol = nil
					for _, col in ipairs(t.columns or {}) do
						if col.key == "name" then nameCol = col; break end
					end
					if nameCol then
						H.refitRowNameCell(r, nameCol)
					end
				end
			end
			t.layoutRow = wrapped
			t._armoryLayoutRowFn = wrapped
		end
		-- Window.LayoutTable runs its unwrapped layoutRow on visible rows before returning;
		-- re-apply name fitting across visible rows now so live resizes stay in sync.
		H.refitVisibleRowNames(t)
	else
		local x = 4
		for i, col in ipairs(cols) do
			t.colX[i] = x
			local hbtn = t.headerBtns and t.headerBtns[i]
			if hbtn then
				hbtn:ClearAllPoints()
				hbtn:SetPoint("LEFT", t.headerBar, "LEFT", x, 1)
				hbtn:SetWidth(col.width)
			end
			x = x + col.width + 5
		end
		t._layoutEpoch = (t._layoutEpoch or 0) + 1
		H.refitVisibleRowNames(t)
	end
	H.clampActionButtonsForTable(t)
	H.updateTableHeaders()
end

-- CRITICAL: Never calls ArmoryEngine.BuildCatalog! Only reflows existing pooled rows in place.
function H.applyColumnConfig(db)
	local effDB = db or H.getDB()
	local activeCols = H.getActiveColumnDefs(effDB)
	S.appliedColRev = S.colConfigRev
	S.appliedSchool = H.resolveDefaultSchool(effDB)
	local t = S.tbl
	if not t then return end
	S.appliedColDB = effDB
	t.columns = t.columns or {}
	for k in pairs(t.columns) do t.columns[k] = nil end
	t.baseWidths = t.baseWidths or {}
	for k in pairs(t.baseWidths) do t.baseWidths[k] = nil end
	t.growWeights = t.growWeights or {}
	for k in pairs(t.growWeights) do t.growWeights[k] = nil end
	t.colX = t.colX or {}
	for k in pairs(t.colX) do t.colX[k] = nil end
	t.headerBtns = t.headerBtns or {}
	for k in pairs(t.headerBtns) do t.headerBtns[k] = nil end

	local activeBtns = {}
	local x = 4
	for i, col in ipairs(activeCols) do
		t.columns[i] = col
		t.baseWidths[i] = col.width
		t.growWeights[i] = col.grow
		t.colX[i] = x
		x = x + col.width + 5
		local btn = t.headerBtnsByKey and t.headerBtnsByKey[col.key]
		t.headerBtns[i] = btn
		if btn then
			btn._activeCol = col
			activeBtns[btn] = true
			if btn.Show then btn:Show() end
		end
	end
	for _, btn in pairs(t.headerBtnsByKey or {}) do
		if not activeBtns[btn] and btn.Hide then btn:Hide() end
	end
	S.colConfigRev = S.colConfigRev + 1
	S.appliedColRev = S.colConfigRev
	H.layoutTable(S.lastRightW, true)
	if t.scrollBox and type(t.scrollBox.ForEachFrame) == "function" then
		t.scrollBox:ForEachFrame(function(r)
			if r.data then H.bindRow(r, r.data) end
		end)
	end
end

---------------------------------------------------------------------------------------------------
-- Lazy Combat-Safe Cols Popover
---------------------------------------------------------------------------------------------------

function H.refreshColumnPopover()
	local pop = S.view and S.view.colSettingsPopover
	if not pop then return end
	local cfg, byKey = H.normalizeColumnConfig(H.getDB())
	local pal = H.getPalette()
	local tc = pal.text or { 1, 1, 1, 1 }
	local mc = pal.textMuted or { 0.6, 0.6, 0.64, 1 }
	for idx, r in ipairs(pop.rows or {}) do
		local key = cfg.order[idx]
		local col = key and byKey[key]
		if col then
			r.colKey = key
			r:Show()
			r.lbl:SetText(col.popoverLabel or col.label or key)
			local vis = col.locked or cfg.hidden[key] ~= true
			r.cb:SetChecked(vis)
			if r.cb.Enable and r.cb.Disable then
				if col.locked then r.cb:Disable() else r.cb:Enable() end
			end
			H.setTextColor(r.lbl, vis and tc or mc)
			local canUp = (not col.locked) and (idx > 2)
			local canDn = (not col.locked) and (idx < #cfg.order)
			if r.up.SetEnabled then r.up:SetEnabled(canUp) end
			if r.dn.SetEnabled then r.dn:SetEnabled(canDn) end
			if r.up.fs then H.setTextColor(r.up.fs, canUp and tc or mc) end
			if r.dn.fs then H.setTextColor(r.dn.fs, canDn and tc or mc) end
		else
			r.colKey = nil
			r:Hide()
		end
	end
end

function H.themeColumnPopover()
	local pop = S.view and S.view.colSettingsPopover
	if not pop then return end
	local pal = H.getPalette()
	if pop.surface and pop.surface.UpdateTheme then
		pop.surface:UpdateTheme(pal.toolbarBg, pal.borderStrong)
	end
	if pop.titleFs then H.setTextColor(pop.titleFs, pal.text) end
	local gh = pal.glassHover or { 1, 1, 1, 0.06 }
	local ghR, ghG, ghB = gh[1] or 1, gh[2] or 1, gh[3] or 1
	local lblA = gh[4] or 0.06
	local btnA = min(0.22, max(lblA * 2.2, 0.10))
	for _, r in ipairs(pop.rows or {}) do
		if r.cb then H.paintCheckBox(r.cb) end
		if r.lblHov and r.lblHov.SetColorTexture then
			r.lblHov:SetColorTexture(ghR, ghG, ghB, lblA)
		end
		if r.up and r.up._hov and r.up._hov.SetColorTexture then
			r.up._hov:SetColorTexture(ghR, ghG, ghB, btnA)
		end
		if r.dn and r.dn._hov and r.dn._hov.SetColorTexture then
			r.dn._hov:SetColorTexture(ghR, ghG, ghB, btnA)
		end
	end
	H.refreshColumnPopover()
end

function H.ensureColumnPopover()
	local v = S.view
	if not v then return nil end
	if v.colSettingsPopover then return v.colSettingsPopover end
	local T = H.getTheme()

	local catcherParent = _G.UIParent or v
	local catcher = _G.CreateFrame("Button", nil, catcherParent)
	if catcher.SetAllPoints then catcher:SetAllPoints(catcherParent) end
	if catcher.SetFrameStrata then catcher:SetFrameStrata("DIALOG") end
	if v.GetFrameLevel and catcher.SetFrameLevel then catcher:SetFrameLevel((v:GetFrameLevel() or 2) + 70) end
	if catcher.RegisterForClicks then catcher:RegisterForClicks("AnyUp") end
	catcher:Hide()

	local pop = _G.CreateFrame("Frame", nil, v)
	local rowCount = #C.COLUMNS
	local rowsPerCol = ceil(rowCount / 2)
	local colW = 212
	local colGap = 10
	local popW = 12 + colW * 2 + colGap + 12
	local popH = 44 + rowsPerCol * 20
	pop:SetSize(popW, popH)
	if v.colsBtn then
		pop:SetPoint("TOPRIGHT", v.colsBtn, "BOTTOMRIGHT", 0, -6)
	else
		pop:SetPoint("TOPRIGHT", v, "TOPRIGHT", -12, -40)
	end
	if pop.SetFrameStrata then pop:SetFrameStrata("DIALOG") end
	if v.GetFrameLevel and pop.SetFrameLevel then pop:SetFrameLevel((v:GetFrameLevel() or 2) + 80) end
	if pop.SetClampedToScreen then pop:SetClampedToScreen(true) end
	pop:EnableMouse(true)
	pop:Hide()
	pop._catcher = catcher

	catcher:SetScript("OnClick", function()
		if H.isMouseOver(pop) then return end
		A.ToggleColumnSettings(false)
	end)

	local function setPopKey(self, on, resetPropagate)
		if on then
			if H.combatLocked() then return end
			self._pendingKeyDisable = false
			if self.SetPropagateKeyboardInput then pcall(self.SetPropagateKeyboardInput, self, true) end
			if self.EnableKeyboard then pcall(self.EnableKeyboard, self, true) end
		else
			if H.combatLocked() then
				self._pendingKeyDisable = true
				if self.RegisterEvent then pcall(self.RegisterEvent, self, "PLAYER_REGEN_ENABLED") end
				return
			end
			self._pendingKeyDisable = false
			if resetPropagate and self.SetPropagateKeyboardInput then
				pcall(self.SetPropagateKeyboardInput, self, true)
			end
			if self.EnableKeyboard then pcall(self.EnableKeyboard, self, false) end
		end
	end

	pop:SetScript("OnEvent", function(self, event)
		if event == "PLAYER_REGEN_DISABLED" then
			setPopKey(self, false, true)
		elseif event == "PLAYER_REGEN_ENABLED" then
			if self._pendingKeyDisable or not H.shown(self) then
				setPopKey(self, false, true)
				if not H.shown(self) and not self._pendingKeyDisable and self.UnregisterEvent then
					pcall(self.UnregisterEvent, self, "PLAYER_REGEN_ENABLED")
				end
			else
				setPopKey(self, true)
			end
		end
	end)

	pop:SetScript("OnKeyDown", function(self, key)
		if not H.readable(key) or type(key) ~= "string" then
			if not H.combatLocked() and self.SetPropagateKeyboardInput then
				pcall(self.SetPropagateKeyboardInput, self, true)
			end
			return
		end
		if key == "ESCAPE" then
			self._escConsumed = true
			if not H.combatLocked() and self.SetPropagateKeyboardInput then
				pcall(self.SetPropagateKeyboardInput, self, false)
			end
			A.ToggleColumnSettings(false)
		elseif not H.combatLocked() and self.SetPropagateKeyboardInput then
			pcall(self.SetPropagateKeyboardInput, self, true)
		end
	end)

	pop:SetScript("OnShow", function(self)
		self._pendingKeyDisable = false
		self._escConsumed = false
		if self.RegisterEvent then
			pcall(self.RegisterEvent, self, "PLAYER_REGEN_DISABLED")
			pcall(self.RegisterEvent, self, "PLAYER_REGEN_ENABLED")
		end
		setPopKey(self, true)
	end)

	pop:SetScript("OnHide", function(self)
		if self.UnregisterEvent then
			pcall(self.UnregisterEvent, self, "PLAYER_REGEN_DISABLED")
		end
		local resetProp = not self._escConsumed
		self._escConsumed = false
		setPopKey(self, false, resetProp)
		if not self._pendingKeyDisable and self.UnregisterEvent then
			pcall(self.UnregisterEvent, self, "PLAYER_REGEN_ENABLED")
		end
		if self._catcher and H.shown(self._catcher) then
			self._catcher:Hide()
		end
	end)

	if T and type(T.NineApple) == "function" then
		pop.surface = T.NineApple(pop, "glass_r12", "toolbarBg", "borderStrong", { noSpecular = true })
	else
		local bg = pop:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints(pop)
		bg:SetColorTexture(0.11, 0.12, 0.14, 0.97)
		pop._fallbackBg = bg
	end

	pop.titleFs = H.makeFS(pop, 12, "semibold", "LEFT")
	pop.titleFs:SetPoint("TOPLEFT", pop, "TOPLEFT", 12, -11)
	pop.titleFs:SetText("Armory Columns")

	pop.closeBtn = H.makeBtn(pop, "", 22, 20, "ghost", function() A.ToggleColumnSettings(false) end, {
		pill = true,
		icon = (T and T.ASSETS and T.ASSETS.icon_close) or (APPLE_ROOT .. "icon_close"),
		iconSize = 11,
	})
	pop.closeBtn:SetPoint("TOPRIGHT", pop, "TOPRIGHT", -10, -8)

	pop.resetBtn = H.makeBtn(pop, "Reset", 48, 20, "secondary", function() A.ResetColumns() end, { pill = true, fontSize = 10 })
	pop.resetBtn:SetPoint("RIGHT", pop.closeBtn, "LEFT", -6, 0)

	local function addReorderHover(btn, dirLabel)
		local hov = btn:CreateTexture(nil, "HIGHLIGHT")
		hov:SetAllPoints(btn)
		hov:SetColorTexture(1, 1, 1, 0.14)
		btn._hov = hov
		btn:SetScript("OnEnter", function(self)
			if self.IsEnabled and self:IsEnabled() == false then return end
			if self.fs then H.setTextColor(self.fs, H.goldInk(H.getPalette())) end
		end)
		btn:SetScript("OnLeave", function(self)
			local pal = H.getPalette()
			local en = (not self.IsEnabled) or (self:IsEnabled() ~= false)
			if self.fs then H.setTextColor(self.fs, en and (pal.text or { 1, 1, 1, 1 }) or (pal.textMuted or { 0.6, 0.6, 0.64, 1 })) end
		end)
		if dirLabel then btn._dirLabel = dirLabel end
	end

	pop.rows = {}
	for idx = 1, rowCount do
		local colIdx = (idx <= rowsPerCol) and 0 or 1
		local rowInCol = (idx <= rowsPerCol) and (idx - 1) or (idx - rowsPerCol - 1)
		local r = _G.CreateFrame("Frame", nil, pop)
		r:SetSize(colW, 18)
		r:SetPoint("TOPLEFT", pop, "TOPLEFT", 12 + colIdx * (colW + colGap), -36 - rowInCol * 20)

		local cb = _G.CreateFrame("CheckButton", nil, r)
		H.skinCheckBox(cb)
		cb:SetPoint("LEFT", r, "LEFT", 0, 0)
		cb:SetScript("OnClick", function(self)
			if r.colKey then
				A.SetColumnVisible(r.colKey, self:GetChecked() == true)
			end
		end)

		local lblBtn = _G.CreateFrame("Button", nil, r)
		lblBtn:SetPoint("LEFT", cb, "RIGHT", 4, 0)
		lblBtn:SetPoint("RIGHT", r, "RIGHT", -42, 0)
		lblBtn:SetHeight(18)
		local lblHov = lblBtn:CreateTexture(nil, "HIGHLIGHT")
		lblHov:SetAllPoints(lblBtn)
		lblHov:SetColorTexture(1, 1, 1, 0.06)
		lblBtn._hov = lblHov
		local lbl = H.makeFS(lblBtn, 11, "regular", "LEFT")
		lbl:SetAllPoints(lblBtn)
		lblBtn:SetScript("OnClick", function()
			if not r.colKey then return end
			if cb.IsEnabled and cb:IsEnabled() == false then return end
			local nextVis = not (cb:GetChecked() == true)
			cb:SetChecked(nextVis)
			A.SetColumnVisible(r.colKey, nextVis)
		end)

		local up = _G.CreateFrame("Button", nil, r)
		up:SetSize(18, 18)
		up:SetPoint("RIGHT", r, "RIGHT", -20, 0)
		up.fs = H.makeFS(up, 11, "semibold", "CENTER")
		up.fs:SetAllPoints()
		up.fs:SetText("^")
		addReorderHover(up, "up")
		up:SetScript("OnClick", function()
			if r.colKey then A.MoveColumn(r.colKey, -1) end
		end)

		local dn = _G.CreateFrame("Button", nil, r)
		dn:SetSize(18, 18)
		dn:SetPoint("RIGHT", r, "RIGHT", -1, 0)
		dn.fs = H.makeFS(dn, 11, "semibold", "CENTER")
		dn.fs:SetAllPoints()
		dn.fs:SetText("v")
		addReorderHover(dn, "down")
		dn:SetScript("OnClick", function()
			if r.colKey then A.MoveColumn(r.colKey, 1) end
		end)

		r.cb, r.lbl, r.lblBtn, r.lblHov, r.up, r.dn = cb, lbl, lblBtn, lblHov, up, dn
		pop.rows[idx] = r
	end

	v.colSettingsPopover = pop
	if v._test then v._test.colsPopover = pop end
	if A._test then A._test.colsPopover = pop end
	H.themeColumnPopover()
	return pop
end

---------------------------------------------------------------------------------------------------
-- 3D PlayerModel Controls & Preview Helpers
---------------------------------------------------------------------------------------------------

function H.requestItemHydration(itemID)
	local id = H.safeNum(itemID, nil)
	if not id or id <= 0 then return false end
	local fid = floor(id)
	if S.requestedLiveStatIDs[fid] then return false end
	S.requestedLiveStatIDs[fid] = true
	H.noteRequestedItem(fid)
	local cItem = _G.C_Item
	if cItem and type(cItem.RequestLoadItemDataByID) == "function" then
		pcall(cItem.RequestLoadItemDataByID, fid)
	end
	return true
end

function H.resolvePreviewLink(data)
	if not data then return nil end
	local id = H.safeNum(data.itemID, 0) or 0
	local sfx = H.safeNum(data.suffixID, 0) or 0
	if id > 0 and sfx == 0 and type(_G.GetItemInfo) == "function" then
		local okG, _, fullLink = pcall(_G.GetItemInfo, floor(id))
		if okG and H.readable(fullLink) and type(fullLink) == "string" and fullLink ~= "" then
			return fullLink
		end
	end
	return H.resolveItemString(data)
end

function H.applyActivePreview(m)
	if not m then return end
	if type(S.previewLinks) == "table" and #S.previewLinks > 0 then
		for _, lnk in ipairs(S.previewLinks) do
			H.callModel(m, "TryOn", lnk)
		end
	elseif S.previewLink and S.previewLink ~= "" then
		H.callModel(m, "TryOn", S.previewLink)
	end
end

function H.refreshModelUnit()
	local m = S.view and S.view.model
	if not m then return end
	H.callModel(m, "SetUnit", "player")
	S.modelUnitLoaded = true
	H.callModel(m, "SetFacing", S.modelFacing or 0)
	H.callModel(m, "SetCamDistanceScale", S.modelZoom or 1.0)
	if (type(S.previewLinks) == "table" and #S.previewLinks > 0) or (S.previewLink and S.previewLink ~= "") then
		local expectLinks, expectLink = S.previewLinks, S.previewLink
		local afterFn = _G.C_Timer and _G.C_Timer.After
		if type(afterFn) == "function" then
			afterFn(0, function()
				local mm = S.view and S.view.model
				if mm and S.previewLinks == expectLinks and S.previewLink == expectLink then
					H.applyActivePreview(mm)
				end
			end)
		else
			H.applyActivePreview(m)
		end
	end
end

function H.resolveItemString(data)
	if not data then return nil end
	local link = data.link
	if type(link) == "string" and link ~= "" then
		return link
	end
	local id = H.safeNum(data.itemID, 0) or 0
	if id > 0 then
		if ns.ArmoryData and type(ns.ArmoryData.BuildLink) == "function" then
			local ok, built = pcall(ns.ArmoryData.BuildLink, id, data.itemLevel or 0, data.suffixID or 0)
			if ok and type(built) == "string" and built ~= "" then
				return built
			end
		end
		return "item:" .. tostring(floor(id))
	end
	return nil
end

function H.previewItem(data)
	if not data then return end
	if data.kind == "enchant" or data.kind == "kit" then
		return
	end
	local m = S.view and S.view.model
	if data.kind == "set" and type(data.pieces) == "table" and #data.pieces > 0 then
		local links = {}
		for _, piece in ipairs(data.pieces) do
			local pLink = H.resolvePreviewLink(piece)
			if pLink and pLink ~= "" then
				links[#links + 1] = pLink
			end
		end
		if #links == 0 then return end
		S.pendingPreviewItemID = nil
		S.previewLinks = links
		S.previewLink = links[1]
		S.previewName = data.name or "Gear Set"
		S.previewData = data
		if m then
			if not S.modelUnitLoaded then
				H.refreshModelUnit()
			else
				if type(m.Dress) == "function" then
					H.callModel(m, "Dress")
				end
				H.applyActivePreview(m)
			end
		end
		if S.view and S.view.previewOverlay then S.view.previewOverlay:Show() end
		if S.view and S.view.previewAnalyzeBtn then
			local firstPiece = data.pieces and data.pieces[1]
			local canAnalyze = firstPiece and (H.safeNum(firstPiece.itemID, 0) or 0) > 0
			S.view.previewAnalyzeBtn:SetShown(canAnalyze == true)
		end
		if S.view and S.view.previewFs then
			S.view.previewFs:SetText("Preview Set: " .. tostring(S.previewName))
			S.view.previewFs:Show()
		end
		H.updateResetPreviewStyle()
		return
	end

	local link = H.resolvePreviewLink(data)
	if not link or link == "" then return end
	S.previewLinks = nil
	S.previewLink = link
	S.previewName = data.name or link
	S.previewData = data
	local id = H.safeNum(data.itemID, 0) or 0
	if id > 0 then
		local fid = floor(id)
		local cItem = _G.C_Item
		if cItem and type(cItem.IsItemDataCachedByID) == "function" then
			local okC, cached = pcall(cItem.IsItemDataCachedByID, fid)
			if okC and H.readable(cached) and cached == false then
				S.pendingPreviewItemID = fid
				H.noteRequestedItem(fid)
				if type(cItem.RequestLoadItemDataByID) == "function" then
					pcall(cItem.RequestLoadItemDataByID, fid)
				end
			else
				S.pendingPreviewItemID = nil
			end
		else
			S.pendingPreviewItemID = nil
		end
	else
		S.pendingPreviewItemID = nil
	end
	if m then
		if not S.modelUnitLoaded then
			H.refreshModelUnit()
		else
			if type(m.Dress) == "function" then
				H.callModel(m, "Dress")
			end
			H.applyActivePreview(m)
		end
	end
	if S.view and S.view.previewOverlay then S.view.previewOverlay:Show() end
	if S.view and S.view.previewAnalyzeBtn then
		local canAnalyze = ((H.safeNum(data.itemID, 0) or 0) > 0) or (data.recipe ~= nil)
		S.view.previewAnalyzeBtn:SetShown(canAnalyze == true)
	end
	if S.view and S.view.previewFs then
		S.view.previewFs:SetText("Preview: " .. tostring(S.previewName))
		S.view.previewFs:Show()
	end
	H.updateResetPreviewStyle()
end

function A.ResetPreview()
	S.pendingPreviewItemID = nil
	S.previewLinks = nil
	S.previewLink = nil
	S.previewName = nil
	S.previewData = nil
	S.modelFacing = 0
	S.modelZoom = 1.0
	local m = S.view and S.view.model
	if m then
		if S.modelUnitLoaded and type(m.Dress) == "function" then
			H.callModel(m, "Dress")
		else
			H.callModel(m, "ClearModel")
			H.callModel(m, "SetUnit", "player")
			S.modelUnitLoaded = true
		end
		H.callModel(m, "SetFacing", 0)
		H.callModel(m, "SetCamDistanceScale", 1.0)
	end
	if S.view and S.view.previewOverlay then
		S.view.previewOverlay:Hide()
	end
	if S.view and S.view.previewAnalyzeBtn then
		S.view.previewAnalyzeBtn:Hide()
	end
	if S.view and S.view.previewFs then
		S.view.previewFs:SetText("")
		S.view.previewFs:Hide()
	end
	H.updateResetPreviewStyle()
end

---------------------------------------------------------------------------------------------------
-- Wishlist Sync, Row Actions, Chat Links, Tooltips & Low-GC Row Binding
---------------------------------------------------------------------------------------------------

function H.ensureWishSet(charKey)
	local ck = charKey or H.getCharKey()
	if S.wishSet and S.wishSetChar == ck then
		return S.wishSet
	end
	local wl = nil
	if ns.ArmoryDB and type(ns.ArmoryDB.GetWishlist) == "function" then
		local ok, res = pcall(ns.ArmoryDB.GetWishlist, ck)
		if ok and type(res) == "table" then wl = res end
	end
	S.wishSet = wl or {}
	S.wishSetChar = ck
	return S.wishSet
end

function H.wishlistKeysForRow(data)
	local keys = {}
	local seen = {}
	if type(data) ~= "table" then return keys end
	local sfx = H.safeNum(data.suffixID, 0) or 0
	local vk = (H.readable(data.variantKey) and type(data.variantKey) == "string" and data.variantKey ~= "") and data.variantKey or nil
	local cands = (sfx ~= 0)
		and { data.key, vk, vk and (vk .. ":roll") or nil }
		or { data.key, vk, data.baseKey }
	for _, cand in ipairs(cands) do
		if H.readable(cand) and type(cand) == "string" and cand ~= "" and not seen[cand] then
			seen[cand] = true
			keys[#keys + 1] = cand
		end
	end
	return keys
end

function H.isWishlisted(data)
	if type(data) ~= "table" then return false end
	local ws = H.ensureWishSet()
	if H.readable(data.key) and type(data.key) == "string" and ws[data.key] == true then return true end
	local vk = (H.readable(data.variantKey) and type(data.variantKey) == "string" and data.variantKey ~= "") and data.variantKey or nil
	if vk and ws[vk] == true then return true end
	local sfx = H.safeNum(data.suffixID, 0) or 0
	if sfx ~= 0 then
		if vk and ws[vk .. ":roll"] == true then return true end
		return false
	end
	if H.readable(data.baseKey) and type(data.baseKey) == "string" and ws[data.baseKey] == true then return true end
	return false
end

function H.toggleWishlist(data)
	local keys = H.wishlistKeysForRow(data)
	if #keys == 0 then return false end
	if ns.ArmoryDB and type(ns.ArmoryDB.ToggleWishlist) == "function" then
		local ck = H.getCharKey()
		if H.isWishlisted(data) then
			for _, k in ipairs(keys) do
				local okW, isW = pcall(ns.ArmoryDB.IsWishlisted, k, ck)
				if okW and isW == true then
					pcall(ns.ArmoryDB.ToggleWishlist, k, ck)
				end
			end
		else
			pcall(ns.ArmoryDB.ToggleWishlist, keys[1], ck)
		end
	end
	S.wishSet = nil
	if S.mode == "wishlist" then
		H.applyFiltersAndRender()
	elseif S.tbl and S.tbl.scrollBox and S.tbl.scrollBox.ForEachFrame then
		S.tbl.scrollBox:ForEachFrame(function(r)
			if r.data then H.bindRow(r, r.data) end
		end)
	end
	return true
end

function H.actionKindForRow(data)
	if not data then return nil, nil end
	local k = data.kind
	local itemID = H.safeNum(data.itemID, 0) or 0
	local recipeSpellID = H.safeNum(data.recipeSpellID, 0) or 0
	local altRecipeSpellID = H.safeNum(data.altRecipeSpellID, 0) or 0
	local hasRecipe = (recipeSpellID > 0 or type(data.recipe) == "table")
	local hasAltRecipe = (altRecipeSpellID > 0 or type(data.altRecipe) == "table")
	local isBoP = (data.isBoP == true)

	if k == "set" then
		return nil, nil
	end
	if isBoP then
		if hasRecipe or hasAltRecipe then
			return "recipe", "View Recipe"
		end
		return nil, nil
	end
	if k == "ah" then
		if data.costSource == "Craft / AH" and (hasRecipe or hasAltRecipe) then
			return "recipe", "View Recipe"
		end
		if itemID > 0 then return "buy", "Buy AH" end
		return nil, nil
	end
	if k == "enchant" or k == "kit" then
		local hasAH = (H.safeNum(data.ahPrice, nil) ~= nil) or (data.costSource == "AH")
		if itemID > 0 and (hasAH or not hasRecipe) then
			return "buy", "Buy AH"
		end
		if hasRecipe then
			return "recipe", "View Recipe"
		end
		return nil, nil
	end
	if k == "crafted" or k == "craft_roll" or k == "favor" then
		return "recipe", "View Recipe"
	end
	if itemID > 0 then
		return "buy", "Buy AH"
	end
	return nil, nil
end

function H.triggerRowAction(data)
	if not data then return end
	local kind = H.actionKindForRow(data)
	if not kind then return end
	local ctx = S.latest or S.host or {}
	local openRec = ctx.openRecipeTab or (S.host and S.host.openRecipeTab)
	local searchAH = ctx.searchAH or (S.host and S.host.searchAH) or (ns.app and ns.app.searchAH)

	if kind == "recipe" then
		if type(openRec) == "function" then
			pcall(openRec, data.recipe or data.altRecipe or data)
			return
		end
		if data.isBoP == true then return end
	end
	if kind == "buy" and type(searchAH) == "function" then
		local itemID = H.safeNum(data.itemID, 0) or 0
		if itemID > 0 then
			local opts = {
				suffixID = H.safeNum(data.suffixID, 0) or 0,
				fallbackName = data.name,
				fromArmory = true,
			}
			local okCall, started, reason = pcall(searchAH, data.name or "", 1, floor(itemID), opts)
			if okCall and started == false and (reason == "ah_closed" or reason == nil) then
				H.showToast("Open the Auction House to search & buy", "warning")
			end
		end
	end
end

function H.openDeepAnalysis(data)
	if not data then return false end
	local openFn = (S.latest and S.latest.openDeepAnalysis)
		or (S.host and S.host.openDeepAnalysis)
		or (ns.app and ns.app.openDeepAnalysis)
	if type(openFn) ~= "function" then return false end
	local itemID = H.safeNum(data.itemID, 0) or 0
	if data.kind == "set" and itemID <= 0 and type(data.pieces) == "table" and data.pieces[1] then
		itemID = H.safeNum(data.pieces[1].itemID, 0) or 0
	end
	local recObj = data.recipe or ((data.costSource == "Craft / AH") and data.altRecipe or nil)
	local hasRecipe = (recObj ~= nil)
	if not hasRecipe and itemID <= 0 then return false end
	local spec = hasRecipe
		and { kind = "recipe", recipe = recObj, itemID = (itemID > 0) and floor(itemID) or nil, name = data.name, icon = data.icon }
		or { kind = "item", itemID = floor(itemID), name = data.name, icon = data.icon }
	local ok, res = pcall(openFn, spec, { tab = "armory", wasQuickLookOpen = false })
	return ok and res ~= false
end

function H.buildClickableHyperlink(rawLink, name, quality, itemID)
	if type(rawLink) == "string" and rawLink:find("|H", 1, true) then
		return rawLink
	end
	local query = (type(rawLink) == "string" and rawLink ~= "" and rawLink) or ((H.safeNum(itemID, 0) or 0) > 0 and floor(itemID) or nil)
	if query and type(_G.GetItemInfo) == "function" then
		local ok, _, fullLink = pcall(_G.GetItemInfo, query)
		if ok and H.readable(fullLink) and type(fullLink) == "string" and fullLink:find("|H", 1, true) then
			return fullLink
		end
		if (H.safeNum(itemID, 0) or 0) > 0 then
			H.noteRequestedItem(itemID)
		end
	end
	local itemStr = (type(rawLink) == "string" and rawLink ~= "" and rawLink)
		or ((H.safeNum(itemID, 0) or 0) > 0 and ("item:" .. tostring(floor(itemID))) or nil)
	if not itemStr then return nil end
	local hex = C.QUALITY_HEX_DARK[quality] or "ffffff"
	local dispName = (type(name) == "string" and name ~= "" and name) or ("Item #" .. tostring(itemID or 0))
	return format("|cff%s|H%s|h[%s]|h|r", hex, itemStr, dispName)
end

function H.insertChatLink(hyperlink)
	if not hyperlink or hyperlink == "" then return false end
	if type(_G.ChatEdit_InsertLink) == "function" then
		local ok, res = pcall(_G.ChatEdit_InsertLink, hyperlink)
		if ok and res then return true end
	end
	if type(_G.HandleModifiedItemClick) == "function" then
		pcall(_G.HandleModifiedItemClick, hyperlink)
		return true
	end
	return false
end

function H.linkItemToChat(data)
	if not data then return false end
	local itemID = H.safeNum(data.itemID, 0) or 0
	local spellID = H.safeNum(data.recipeSpellID, 0) or 0
	if itemID <= 0 and spellID > 0 and (data.kind == "enchant" or data.kind == "kit") then
		local sLink
		if type(_G.GetSpellLink) == "function" then
			local ok, res = pcall(_G.GetSpellLink, floor(spellID))
			if ok and H.readable(res) and type(res) == "string" and res ~= "" then sLink = res end
		elseif _G.C_Spell and type(_G.C_Spell.GetSpellLink) == "function" then
			local ok, res = pcall(_G.C_Spell.GetSpellLink, floor(spellID))
			if ok and H.readable(res) and type(res) == "string" and res ~= "" then sLink = res end
		end
		if not sLink then
			sLink = format("|cff71d5ff|Hspell:%d|h[%s]|h|r", floor(spellID), tostring(data.name or "Enchant"))
		end
		return H.insertChatLink(sLink)
	end
	local rawLink = H.resolveItemString(data)
	local full = H.buildClickableHyperlink(rawLink, data.name, data.quality, data.itemID)
	return H.insertChatLink(full)
end

function H.resolveOtherSchoolsText(data)
	if ns.ArmoryEngine and type(ns.ArmoryEngine.GetRowOtherSchools) == "function" then
		local ok, res = pcall(ns.ArmoryEngine.GetRowOtherSchools, data)
		if ok and type(res) == "string" then return res end
	end
	return (type(data.otherSchoolsText) == "string") and data.otherSchoolsText or ""
end

function H.resolveSubstatsText(data)
	if ns.ArmoryEngine and type(ns.ArmoryEngine.GetRowSubstats) == "function" then
		local ok, res = pcall(ns.ArmoryEngine.GetRowSubstats, data)
		if ok and type(res) == "string" then return res end
	end
	return (type(data.substatsText) == "string") and data.substatsText or ""
end

function H.showRowTooltip(owner, data)
	local gt = _G.GameTooltip
	if not (gt and owner and data) then return end
	gt:SetOwner(owner, "ANCHOR_RIGHT")

	local itemID = H.safeNum(data.itemID, 0) or 0
	local usedHyperlink = false
	if type(data.link) == "string" and data.link ~= "" and type(gt.SetHyperlink) == "function" then
		local ok = pcall(gt.SetHyperlink, gt, data.link)
		usedHyperlink = ok
	elseif itemID > 0 and type(gt.SetItemByID) == "function" then
		local ok = pcall(gt.SetItemByID, gt, floor(itemID))
		usedHyperlink = ok
	end
	if itemID > 0 and not usedHyperlink then
		H.noteRequestedItem(itemID)
	end
	if not usedHyperlink then
		gt:SetText(tostring(data.name or "Item"), 1, 0.85, 0.25)
	else
		gt:AddLine(" ")
		gt:AddLine("MerchantMaster Armory", 1, 0.84, 0.25)
	end

	local sc = H.getSchoolMeta(H.resolveDefaultSchool())
	if data.kind == "set" then
		gt:AddDoubleLine("Set Progress", format("%d / %d worn", H.safeNum(data.wornCount, 0) or 0, H.safeNum(data.totalCount, 0) or 0), 0.72, 0.74, 0.78, 1, 1, 1)
		gt:AddDoubleLine(sc.label .. " Total", tostring(H.safeNum(data.totalPower, 0) or 0), 0.72, 0.74, 0.78, 0.35, 0.90, 0.50)
		for _, piece in ipairs(data.pieces or {}) do
			local mark = (piece.worn or piece.isWorn) and "[Worn] " or "       "
			local pCost = piece.costCopper and (" - " .. H.fmtMoney(piece.costCopper)) or ""
			gt:AddLine(format("%s%s (+%d)%s", mark, tostring(piece.name or "?"), H.safeNum(piece.totalPower, 0) or 0, pCost),
				(piece.worn or piece.isWorn) and 0.30 or 0.86, (piece.worn or piece.isWorn) and 0.92 or 0.88, (piece.worn or piece.isWorn) and 0.45 or 0.92, true)
		end
		if type(data.bonuses) == "table" and #data.bonuses > 0 then
			gt:AddLine(" ")
			for _, bn in ipairs(data.bonuses) do
				gt:AddLine(format("(%d) Set: %s", H.safeNum(bn.threshold, 0) or 0, tostring(bn.text or "")), 0.25, 0.92, 0.42, true)
			end
		end
		gt:AddLine(" ")
		if not S.isCompact then
			gt:AddLine("Left-Click: Preview All Set Pieces in 3D | Star: Wishlist", 0.58, 0.84, 1.0, true)
		else
			gt:AddLine("Shift-Click: Link in Chat | Star: Toggle Wishlist", 0.40, 0.95, 0.58, true)
		end
		H.liftAndShowTooltip()
		return
	end

	if data.kind == "enchant" or data.kind == "kit" then
		if type(data.text) == "string" and data.text ~= "" then
			gt:AddLine(data.text, 0.25, 0.95, 0.45, true)
		end
		if data.isEquipped == true then
			gt:AddLine("Currently applied to this slot.", 0.30, 0.92, 0.48)
		end
	end

	local baseP = H.safeNum(data.basePower, 0) or 0
	local schP = H.safeNum(data.schoolPower, 0) or 0
	local totP = H.safeNum(data.totalPower, 0) or 0
	if sc.key == "all_sp" then
		gt:AddDoubleLine(sc.label .. " Power", format("%d Base SP%s", baseP, schP > 0 and format(" (+%d Max School)", schP) or ""), 0.72, 0.74, 0.78, 0.95, 0.97, 1.0)
	else
		gt:AddDoubleLine(sc.label .. " Power", format("%d (%d Base + %d %s)", totP, baseP, schP, sc.short or "School"), 0.72, 0.74, 0.78, 0.95, 0.97, 1.0)
	end

	local otherTxt = H.resolveOtherSchoolsText(data)
	if otherTxt ~= "" then
		gt:AddLine("Other Schools: " .. otherTxt .. " (not counted)", 1.0, 0.68, 0.28, true)
	end

	local rawReqLv = H.safeNum(data.reqLv, 0) or 0
	local rawIlvl = H.safeNum(data.ilvl, 0) or 0
	if rawReqLv <= 0 and rawIlvl > 5 then
		local effLv = (ns.ArmoryEngine and type(ns.ArmoryEngine.GetEffectiveReqLevel) == "function"
			and H.safeNum(ns.ArmoryEngine.GetEffectiveReqLevel(data), nil))
			or max(1, min(60, floor(rawIlvl) - 5))
		gt:AddDoubleLine("Effective Level", format("%d* (estimated from ilvl %d)", floor(effLv), floor(rawIlvl)), 0.72, 0.74, 0.78, 0.78, 0.80, 0.84)
	end

	if data.isBoP == true and data.kind ~= "enchant" then
		gt:AddDoubleLine("Binding", "Bind on Pickup (BoP)", 0.72, 0.74, 0.78, 0.98, 0.72, 0.32)
	end
	local profReq = H.safeNum(data.profReq, 0) or 0
	if profReq <= 0 then profReq = H.safeNum(data.profSkill, 0) or 0 end
	if (type(data.prof) == "string" and data.prof ~= "") or profReq > 0 then
		local pLabel = H.profFullLabel(data.prof) or "Profession"
		local reqTxt = profReq > 0 and format("%s (%d)", pLabel, floor(profReq)) or pLabel
		gt:AddDoubleLine("Profession", reqTxt, 0.72, 0.74, 0.78, 0.78, 0.90, 1.0)
	end
	if data.kind == "favor" or data.source == "camp" then
		gt:AddDoubleLine("Origin", "Waylaid Camp (Merchant's Favor)", 0.72, 0.74, 0.78, 0.98, 0.84, 0.36)
	end

	local delta = H.safeNum(data.delta, nil)
	if delta ~= nil then
		local dStr = (delta > 0 and format("+%d", delta)) or tostring(delta)
		local r, g, b = (delta > 0 and 0.25 or (delta < 0 and 1.0 or 0.75)), (delta > 0 and 0.90 or (delta < 0 and 0.38 or 0.75)), 0.40
		local repName = data.replacedName and tostring(data.replacedName) or nil
		local repBase = H.safeNum(data.replacedBasePower, nil)
		local repEnch = H.safeNum(data.replacedEnchantPower, 0) or 0
		if repEnch > 0 and repBase ~= nil then
			local rb = floor(repBase + 0.5)
			local re = floor(repEnch + 0.5)
			local namePart = repName and (repName .. " ") or ""
			if S.includeEnchants ~= false then
				gt:AddLine(format("Worn Comparison: %s vs Equipped: %s(Base %d + Enchant +%d = %d)", dStr, namePart, rb, re, rb + re), r, g, b, true)
			else
				gt:AddLine(format("Worn Comparison: %s vs Equipped: %s(Base %d; Enchant +%d excluded)", dStr, namePart, rb, re), r, g, b, true)
			end
		else
			local rep = repName and (" vs " .. repName) or ""
			gt:AddLine("Worn Comparison: " .. dStr .. rep, r, g, b, true)
		end
	end
	if data.enchantLoss then
		gt:AddLine("Warning: Replaces an enchanted slot (enchant bonus will be lost).", 1.0, 0.58, 0.22, true)
	end

	if H.safeNum(data.ahPrice, nil) ~= nil then
		local liveTag = (data.isLive == false) and " (cached)" or " (live)"
		gt:AddDoubleLine("AH Min Price", H.fmtMoney(data.ahPrice) .. liveTag, 0.72, 0.74, 0.78, 1, 1, 1)
	end
	if H.safeNum(data.craftCost, nil) ~= nil then
		gt:AddDoubleLine("Craft Cost (1x)", H.fmtMoney(data.craftCost), 0.72, 0.74, 0.78, 0.85, 0.94, 1.0)
	elseif H.safeNum(data.altCraftCost, nil) ~= nil then
		gt:AddDoubleLine("Alt Craft Cost", H.fmtMoney(data.altCraftCost), 0.72, 0.74, 0.78, 0.85, 0.94, 1.0)
	end
	local altSpell = H.safeNum(data.altRecipeSpellID, 0)
		or (type(data.altRecipe) == "table" and H.safeNum(data.altRecipe.spellID, 0))
		or 0
	if type(data.altRecipe) == "table" or altSpell > 0 then
		local altProf = (type(data.altRecipe) == "table" and type(data.altRecipe.prof) == "string" and data.altRecipe.prof ~= "" and H.profFullLabel(data.altRecipe.prof))
			or H.profFullLabel(data.prof) or "Craftable"
		local altLbl = altSpell > 0 and format("%s (Recipe #%d)", altProf, floor(altSpell)) or altProf
		if data.costSource == "Craft / AH" then
			altLbl = altLbl .. " - Cheaper to Craft"
		end
		gt:AddDoubleLine("Craft Alternative", altLbl, 0.72, 0.74, 0.78, 0.45, 0.92, 0.75)
	end
	if data.rollChanceText and data.rollChanceText ~= "" then
		local expC = H.safeNum(data.expectedRollCost, nil) or H.safeNum(data.costCopper, nil)
		gt:AddDoubleLine("Random Suffix Roll", format("%s (Expected: %s)", tostring(data.rollChanceText), H.fmtMoney(expC)), 0.72, 0.74, 0.78, 0.98, 0.82, 0.35)
	end
	if H.safeNum(data.favorCost, nil) ~= nil and data.favorCost > 0 then
		local est = H.safeNum(data.estFavorGold, nil)
		gt:AddDoubleLine("Favor Cost", format("%d Favor", floor(data.favorCost + 0.5)), 0.72, 0.74, 0.78, 0.98, 0.82, 0.35)
		if est and est > 0 then
			gt:AddDoubleLine("Est. Favor Gold", H.fmtMoney(est), 0.72, 0.74, 0.78, 0.98, 0.86, 0.48)
		end
	end
	if H.safeNum(data.costPerPower, nil) ~= nil then
		gt:AddDoubleLine("Gold / Power", H.fmtMoney(data.costPerPower), 0.72, 0.74, 0.78, 0.95, 0.95, 0.98)
	end

	if itemID > 0 and ns.ArmoryDB and type(ns.ArmoryDB.GetVariants) == "function" then
		local ok, variants = pcall(ns.ArmoryDB.GetVariants, floor(itemID), H.getEconKey())
		if ok and type(variants) == "table" and #variants > 1 then
			gt:AddLine(" ")
			gt:AddLine(format("Similar AH Variants (%d):", #variants), 0.65, 0.85, 1.0)
			local shownCount = 0
			for _, v in ipairs(variants) do
				if v.key ~= data.key and shownCount < 4 then
					shownCount = shownCount + 1
					local sName = ""
					if v.suffixID and v.suffixID > 0 and ns.ArmoryData and type(ns.ArmoryData.GetSuffixName) == "function" then
						local sok, sn = pcall(ns.ArmoryData.GetSuffixName, v.suffixID)
						if sok and type(sn) == "string" and sn ~= "" then sName = sn end
					end
					local label = (sName ~= "" and sName) or ("ilvl " .. tostring(v.itemLevel or 0))
					gt:AddDoubleLine("  " .. label, H.fmtMoney(v.price), 0.82, 0.84, 0.88, 1, 1, 1)
				end
			end
		end
	end

	if (H.safeNum(data.setID, 0) or 0) > 0 and itemID > 0 and ns.ArmoryData and type(ns.ArmoryData.GetSetForItem) == "function" then
		local ok, setRec = pcall(ns.ArmoryData.GetSetForItem, floor(itemID))
		if ok and type(setRec) == "table" and setRec.name then
			gt:AddLine(" ")
			gt:AddLine("Set: " .. tostring(setRec.name), 0.35, 0.90, 0.50)
		end
	end

	gt:AddLine(" ")
	local _, actLbl = H.actionKindForRow(data)
	local actHint = actLbl and ("Action: " .. actLbl) or nil
	if S.isCompact or data.kind == "enchant" or data.kind == "kit" then
		gt:AddLine("Right-Click / Alt+Click: Deep Analysis" .. (actHint and (" | " .. actHint) or ""), 0.58, 0.84, 1.0, true)
	else
		gt:AddLine("Left-Click: Preview 3D | Right-Click / Alt+Click: Deep Analysis", 0.58, 0.84, 1.0, true)
		if actHint then
			gt:AddLine(actHint .. " | Shift-Click: Link in Chat | Star: Toggle Wishlist", 0.40, 0.95, 0.58, true)
		else
			gt:AddLine("Shift-Click: Link in Chat | Star: Toggle Wishlist", 0.40, 0.95, 0.58, true)
		end
	end
	if S.isCompact or data.kind == "enchant" or data.kind == "kit" then
		gt:AddLine("Shift-Click: Link in Chat | Star: Toggle Wishlist", 0.40, 0.95, 0.58, true)
	end
	H.liftAndShowTooltip()
end

function H.fitNameWithTags(fs, qHex, rawName, suffixStr, availW)
	if not (fs and fs.SetText) then return end
	if type(fs.GetUnboundedStringWidth) ~= "function" and type(fs.GetStringWidth) ~= "function" then return end
	local name = tostring(rawName or "Unknown")
	local ends, charCount = H.utf8CharEnds(name)
	if charCount <= 1 then return end
	local lo, hi, best = 1, charCount - 1, 0
	while lo <= hi do
		local mid = floor((lo + hi) * 0.5)
		local byteEnd = ends[mid]
		local trimmed = name:sub(1, byteEnd):gsub("%s+$", "")
		if trimmed == "" then trimmed = name:sub(1, byteEnd) end
		fs:SetText("|cff" .. qHex .. trimmed .. "...|r" .. suffixStr)
		local w = H.measureFSWidth(fs)
		if w and w <= availW then
			best = mid
			lo = mid + 1
		else
			hi = mid - 1
		end
	end
	if best > 0 then
		local byteEnd = ends[best]
		local trimmed = name:sub(1, byteEnd):gsub("%s+$", "")
		if trimmed == "" then trimmed = name:sub(1, byteEnd) end
		fs:SetText("|cff" .. qHex .. trimmed .. "...|r" .. suffixStr)
	else
		fs:SetText("|cff" .. qHex .. name:sub(1, ends[1]) .. "..|r" .. suffixStr)
	end
end

function H.formatCellForCol(colKey, data, pal, mutedHex, okHex, badHex, warnHex, dash)
	if colKey == "name" then
		local qHex = H.qualityHex(data.quality, pal)
		local buf = S._tagBuf
		local n = 0
		if data.kind == "craft_roll" then
			local rollTag = (data.rollChanceText and data.rollChanceText ~= "")
				and ("Roll " .. tostring(data.rollChanceText)) or "Roll"
			n = n + 1
			buf[n] = "[" .. rollTag .. "]"
		end
		if data.isEquipped == true and (data.kind == "enchant" or data.kind == "kit") then
			n = n + 1
			buf[n] = "[Worn]"
		end
		local tagStr = (n > 0) and (" |cff" .. mutedHex .. tconcat(buf, " ", 1, n) .. "|r") or ""
		local offBadge = ""
		if data.kind ~= "set" and (H.safeNum(data.schoolPower, 0) or 0) == 0 then
			local oMax = H.safeNum(data.otherMax, 0) or 0
			local otherTxt = (oMax > 0 or data.otherSchoolsText ~= nil) and H.resolveOtherSchoolsText(data) or ""
			if otherTxt ~= "" then
				local firstOther = otherTxt:match("^([^,]+)") or otherTxt
				offBadge = " |cff" .. warnHex .. "[" .. firstOther .. "]|r"
			end
		end
		local rawName = tostring(data.name or "Unknown")
		local suffixStr = tagStr .. offBadge
		return "|cff" .. qHex .. rawName .. "|r" .. suffixStr, qHex, rawName, suffixStr
	elseif colKey == "slotLabel" then
		return H.slotLabelForRow(data)
	elseif colKey == "reqLv" then
		local rlv = H.safeNum(data.reqLv, 0) or 0
		if rlv > 0 then return tostring(floor(rlv)) end
		local ilv = H.safeNum(data.ilvl, 0) or 0
		if ilv > 5 then
			local effLv = (ns.ArmoryEngine and type(ns.ArmoryEngine.GetEffectiveReqLevel) == "function"
				and H.safeNum(ns.ArmoryEngine.GetEffectiveReqLevel(data), nil))
				or max(1, min(60, floor(ilv) - 5))
			return "|cff" .. mutedHex .. tostring(floor(effLv)) .. "*|r"
		end
		return dash
	elseif colKey == "basePower" then
		local bp = H.safeNum(data.basePower, nil)
		return (bp ~= nil and bp ~= 0) and tostring(floor(bp + 0.5)) or dash
	elseif colKey == "schoolPower" then
		local sp = H.safeNum(data.schoolPower, nil)
		return (sp ~= nil and sp ~= 0) and tostring(floor(sp + 0.5)) or dash
	elseif colKey == "totalPower" then
		local tp = H.safeNum(data.totalPower, nil)
		return (tp ~= nil) and tostring(floor(tp + 0.5)) or dash
	elseif colKey == "delta" then
		local d = H.safeNum(data.delta, nil)
		if d == nil then return dash end
		if d > 0 then
			local mark = data.enchantLoss and "*" or ""
			return "|cff" .. okHex .. format("+%d%s", floor(d + 0.5), mark) .. "|r"
		elseif d < 0 then
			local mark = data.enchantLoss and "*" or ""
			return "|cff" .. badHex .. format("%d%s", floor(d + 0.5), mark) .. "|r"
		end
		return data.enchantLoss and ("|cff" .. warnHex .. "0*|r") or ("|cff" .. mutedHex .. "0|r")
	elseif colKey == "costCopper" then
		local cost = H.safeNum(data.costCopper, nil)
		if cost ~= nil and cost > 0 then
			return H.fmtMoney(cost)
		elseif data.kind == "favor" and (H.safeNum(data.favorCost, 0) or 0) > 0 then
			return format("%d Fav", floor(data.favorCost + 0.5))
		end
		local srcTag = H.sourceTagForRow(data)
		return "|cff" .. mutedHex .. (srcTag ~= "" and srcTag or "-") .. "|r"
	elseif colKey == "costPerPower" then
		local cpp = H.safeNum(data.costPerPower, nil)
		return (cpp ~= nil and cpp > 0) and H.fmtMoney(cpp) or dash
	elseif colKey == "substatsText" then
		local st = H.resolveSubstatsText(data)
		return (st ~= "") and st or dash
	elseif colKey == "favorCost" then
		local fc = H.safeNum(data.favorCost, 0) or 0
		return fc > 0 and format("%d Fav", floor(fc + 0.5)) or dash
	elseif colKey == "otherSchoolsText" then
		local ot = H.resolveOtherSchoolsText(data)
		return (ot ~= "") and ("|cff" .. warnHex .. ot .. "|r") or dash
	elseif colKey == "hitPct" then
		local hit = H.safeNum(data.hitPct, 0) or 0
		return hit > 0 and format("%.1f%%", hit) or dash
	elseif colKey == "critPct" then
		local crit = H.safeNum(data.critPct, 0) or 0
		return crit > 0 and format("%.1f%%", crit) or dash
	elseif colKey == "hastePct" then
		local haste = H.safeNum(data.hastePct, 0) or 0
		return haste > 0 and format("%.1f%%", haste) or dash
	elseif colKey == "sta" then
		local v = H.safeNum(data.sta, 0) or 0
		return v > 0 and tostring(floor(v + 0.5)) or dash
	elseif colKey == "int" then
		local v = H.safeNum(data.int, 0) or 0
		return v > 0 and tostring(floor(v + 0.5)) or dash
	elseif colKey == "variantCount" then
		local v = H.safeNum(data.variantCount, 0) or 0
		return v > 0 and tostring(floor(v)) or dash
	elseif colKey == "setName" then
		local setName = data.setName
		local setID = H.safeNum(data.setID, 0) or 0
		local itemID = H.safeNum(data.itemID, 0) or 0
		if (not setName or setName == "") and setID > 0 and itemID > 0 and ns.ArmoryData and type(ns.ArmoryData.GetSetForItem) == "function" then
			local ok, sr = pcall(ns.ArmoryData.GetSetForItem, floor(itemID))
			if ok and type(sr) == "table" then setName = sr.name end
		end
		return (type(setName) == "string" and setName ~= "") and setName or dash
	end
	return dash
end

function H.paintRowSelection(r)
	if not r then return end
	local sel = r.data and S.selectedKey ~= nil and r.data.key == S.selectedKey
	if r.selectTex then
		if sel then
			local pal = H.getPalette()
			local c = pal.rowSelect or { 0.25, 0.55, 1, 0.18 }
			r.selectTex:SetColorTexture(c[1], c[2], c[3], c[4] or 0.18)
			r.selectTex:Show()
		else
			r.selectTex:Hide()
		end
	end
	if r.sep and r.sep.SetColorTexture then
		local pal = H.getPalette()
		local sep = pal.separator or { 0.5, 0.5, 0.54, 0.20 }
		r.sep:SetColorTexture(sep[1], sep[2], sep[3], (sep[4] or 0.35) * 0.45)
	end
end

function H.handleRowClick(row, button, colKey)
	if not H.readable(button) then return end
	if not (row and row.data) then return end
	local data = row.data
	if H.isShiftDown() and button == "LeftButton" then
		H.linkItemToChat(data)
		return
	end
	if colKey == "action" and button == "LeftButton" then
		H.triggerRowAction(data)
		return
	end
	if button == "LeftButton" and H.isAltOrCtrlDown() then
		if H.openDeepAnalysis(data) then return end
	end
	if button == "RightButton" then
		if colKey == "action" and not H.isAltOrCtrlDown() then
			H.triggerRowAction(data)
			return
		end
		if H.openDeepAnalysis(data) then return end
		H.triggerRowAction(data)
		return
	end
	if button == "LeftButton" then
		S.selectedKey = data.key
		if S.tbl and S.tbl.scrollBox and S.tbl.scrollBox.ForEachFrame then
			S.tbl.scrollBox:ForEachFrame(H.paintRowSelection)
		end
		H.previewItem(data)
	end
end

function H.prepareCells()
	local t = S.tbl
	local parent = (t and t.scrollBox) or S.view
	local T = H.getTheme()
	local rowH = (t and t.rowHeight) or 22
	local cells, byKey = {}, {}
	for i, col in ipairs(C.COLUMNS) do
		local cell = _G.CreateFrame("Button", nil, parent)
		cell:Hide()
		if cell.SetClipsChildren then cell:SetClipsChildren(true) end
		cell:SetHeight(rowH)
		cell:EnableMouse(true)
		cell:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		if col.hasStar then
			local starBtn = _G.CreateFrame("Button", nil, cell)
			starBtn:SetSize(13, 13)
			starBtn:SetPoint("LEFT", cell, "LEFT", 0, 0)
			starBtn:RegisterForClicks("LeftButtonUp")
			local stex = starBtn:CreateTexture(nil, "ARTWORK")
			stex:SetSize(11, 11)
			stex:SetPoint("CENTER", 0, 0)
			stex:SetTexture((T and T.ASSETS and T.ASSETS.icon_star) or (APPLE_ROOT .. "icon_star"))
			starBtn.tex = stex
			starBtn:SetScript("OnClick", function(self)
				local row = self._ownerCell and self._ownerCell._ownerRow
				if row and row.data then H.toggleWishlist(row.data) end
			end)
			starBtn:SetScript("OnEnter", function(self)
				local row = self._ownerCell and self._ownerCell._ownerRow
				local gt = _G.GameTooltip
				if gt and row and row.data then
					gt:SetOwner(self, "ANCHOR_RIGHT")
					gt:SetText(H.isWishlisted(row.data) and "Remove from Wishlist" or "Add to Wishlist", 1, 0.84, 0.25)
					H.liftAndShowTooltip()
				end
			end)
			starBtn:SetScript("OnLeave", H.hideTooltip)
			starBtn._ownerCell = cell
			cell.starBtn = starBtn
		end
		if col.icon then
			local icon = cell:CreateTexture(nil, "ARTWORK")
			icon:SetSize(14, 14)
			icon:SetPoint("LEFT", col.hasStar and 14 or 2, 0)
			if icon.SetTexCoord then icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
			cell.icon = icon
		end
		if col.isAction then
			local actBtn = H.makeBtn(cell, "Buy AH", 60, 18, "secondary", function(self)
				local row = self._ownerCell and self._ownerCell._ownerRow
				if row and row.data then H.triggerRowAction(row.data) end
			end, { pill = true, fontSize = 9 })
			actBtn:SetPoint("CENTER", cell, "CENTER", 0, 0)
			actBtn._ownerCell = cell
			cell.actionBtn = actBtn
		else
			local fs = H.makeFS(cell, 11, col.key == "name" and "semibold" or "regular", col.align or "LEFT")
			local leftPad, rightPad
			if col.icon then
				leftPad = col.hasStar and 30 or 19
				rightPad = (col.key == "name") and -1 or -3
			elseif col.key == "reqLv" then
				leftPad = 1
				rightPad = -2
			elseif col.key == "slotLabel" then
				leftPad = 2
				rightPad = -2
			else
				leftPad = 3
				rightPad = -4
			end
			fs:SetHeight(rowH)
			if fs.SetNonSpaceWrap then fs:SetNonSpaceWrap(false) end
			if fs.SetMaxLines then fs:SetMaxLines(1) end
			fs:SetPoint("LEFT", leftPad, 0)
			fs:SetPoint("RIGHT", rightPad, 0)
			cell.fs = fs
		end
		cell._colKey = col.key
		cell:SetScript("OnClick", function(self, button)
			H.handleRowClick(self._ownerRow, button, self._colKey)
		end)
		cell:SetScript("OnEnter", function(self)
			local row = self._ownerRow
			if row and row.data then H.showRowTooltip(row, row.data) end
		end)
		cell:SetScript("OnLeave", H.hideTooltip)
		cells[i] = cell
		byKey[col.key] = cell
	end
	return { cells = cells, cellsByKey = byKey }
end

function H.bindRow(r, data)
	if not r then return end
	if not r.cellGroup then
		if S.host and type(S.host.applyRowHighlight) == "function" then
			pcall(S.host.applyRowHighlight, r)
		end
		if r.sep and type(r.sep.ClearAllPoints) == "function" then
			r.sep:ClearAllPoints()
			r.sep:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 10, 0)
			r.sep:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -10, 0)
			if r.sep.SetHeight then r.sep:SetHeight(1) end
		end
		if #S.prepared == 0 then
			S.prepared[#S.prepared + 1] = H.prepareCells()
		end
		r.cellGroup = table.remove(S.prepared)
		r.cells = r.cellGroup.cells
		r._lastColRev = nil
		r._lastLayoutEpoch = nil
	end
	if not r.selectTex then
		r.selectTex = r:CreateTexture(nil, "BACKGROUND", nil, 2)
		r.selectTex:SetAllPoints(r)
		r.selectTex:Hide()
	end
	r.data = data
	local t = S.tbl
	local pal = H.getPalette()
	local isLight = pal and pal.mode == "light"
	local mutedHex = (pal and pal.hexMuted) or (isLight and "6e6e73" or "8e8e93")
	local okHex = (pal and (pal.hexPositive or pal.hexSuccess)) or (isLight and "007a2b" or "30d158")
	local badHex = (pal and (pal.hexDanger or pal.hexNegative)) or (isLight and "b8141a" or "ff6165")
	local warnHex = (pal and pal.hexOrange) or (isLight and "b85c00" or "ff9230")
	local dash = "|cff" .. mutedHex .. "-|r"

	if t then
		local layoutEpoch = t._layoutEpoch
		local needLayout = (r._lastColRev ~= S.colConfigRev) or (r._lastLayoutEpoch ~= layoutEpoch)
		if needLayout then
			local rowH = t.rowHeight or 22
			local activeCells = r._activeCells or {}
			r._activeCells = activeCells
			for k in pairs(activeCells) do activeCells[k] = nil end
			for _, cell in ipairs(r.cellGroup.cells) do
				cell._isActiveBind = false
			end
			for i, col in ipairs(t.columns or {}) do
				local cell = r.cellGroup.cellsByKey[col.key]
				if cell then
					cell._isActiveBind = true
					activeCells[i] = cell
					cell:SetParent(r)
					cell._ownerRow = r
					cell:ClearAllPoints()
					cell:SetPoint("LEFT", r, "LEFT", t.colX[i] or 4, 0)
					cell:SetSize(col.width, rowH)
					cell:Show()
				end
			end
			for _, cell in ipairs(r.cellGroup.cells) do
				if not cell._isActiveBind then
					cell._ownerRow = nil
					cell:Hide()
				end
			end
			r.cells = activeCells
			r._lastColRev = S.colConfigRev
			r._lastLayoutEpoch = layoutEpoch
			r._layoutEpoch = layoutEpoch
		end

		if data then
			local rowItemID = H.safeNum(data.itemID, 0) or 0
			if rowItemID > 0 and (data._needsLiveStats == true or type(data.name) ~= "string" or data.name == "" or data.name:sub(1, 6) == "Item #") then
				H.requestItemHydration(rowItemID)
			end
			for _, col in ipairs(t.columns or {}) do
				local cell = r.cellGroup.cellsByKey[col.key]
				if cell then
					if cell.starBtn and cell.starBtn.tex then
						if H.isWishlisted(data) then
							cell.starBtn.tex:SetVertexColor(1.0, 0.82, 0.18, 1.0)
						else
							local mc = pal.textMuted or { 0.58, 0.60, 0.64, 1 }
							cell.starBtn.tex:SetVertexColor(mc[1], mc[2], mc[3], 0.65)
						end
					end
					if cell.icon then
						local tex = data.icon
						if not tex and (H.safeNum(data.itemID, 0) or 0) > 0 then
							local id = floor(data.itemID)
							if _G.C_Item and type(_G.C_Item.GetItemIconByID) == "function" then
								local okI, resI = pcall(_G.C_Item.GetItemIconByID, id)
								if okI and H.readable(resI) and resI and resI ~= 0 then tex = resI end
							elseif type(_G.GetItemIcon) == "function" then
								local okI, resI = pcall(_G.GetItemIcon, id)
								if okI and H.readable(resI) and resI and resI ~= 0 then tex = resI end
							end
							if tex then
								data.icon = tex
							else
								H.noteRequestedItem(id)
							end
						end
						cell.icon:SetTexture(tex or ns.QUESTION_ICON or "Interface\\Icons\\INV_Misc_QuestionMark")
						cell.icon:Show()
					end
					if cell.actionBtn then
						local ak, al = H.actionKindForRow(data)
						if ak and al then
							local btnW = max(20, min(64, floor((col.width or 66) - 6)))
							cell.actionBtn:SetWidth(btnW)
							H.setBtnText(cell.actionBtn, al)
							cell.actionBtn:Show()
						else
							cell.actionBtn:Hide()
						end
					elseif cell.fs then
						local colInk = (col.key == "slotLabel" or col.key == "substatsText" or col.key == "setName")
							and (pal.textSecondary or pal.text) or pal.text
						H.setTextColor(cell.fs, colInk)
						local text, qHex, rawName, suffixStr = H.formatCellForCol(col.key, data, pal, mutedHex, okHex, badHex, warnHex, dash)
						cell.fs:SetText(text)
						if col.key == "name" then
							r._lastNameColW = col.width
							if suffixStr and suffixStr ~= "" then
								local availW = max(24, (col.width or 180) - 31)
								local curW = H.measureFSWidth(cell.fs)
								if curW and curW > availW then
									H.fitNameWithTags(cell.fs, qHex, rawName, suffixStr, availW)
								end
							end
						end
					end
				end
			end
		end
	end

	H.paintRowSelection(r)
	if not r._armoryHooked then
		r._armoryHooked = true
		r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		r:SetScript("OnClick", function(self, button)
			H.handleRowClick(self, button, nil)
		end)
		r:SetScript("OnEnter", function(self)
			if self.data then H.showRowTooltip(self, self.data) end
		end)
		r:SetScript("OnLeave", H.hideTooltip)
	end
end

function H.refreshMatchingItemsInPlace(idSet)
	if type(idSet) ~= "table" or next(idSet) == nil then return end
	local needDoll = false
	if S.equipped and type(S.equipped.slots) == "table" then
		for _, info in pairs(S.equipped.slots) do
			if type(info) == "table" and info.itemID and idSet[floor(info.itemID)] then
				needDoll = true
				break
			end
		end
	elseif type(_G.GetInventoryItemID) == "function" then
		for _, spec in ipairs(C.STAT_SLOTS) do
			local okI, wid = pcall(_G.GetInventoryItemID, "player", spec.id)
			if okI and H.readable(wid) and type(wid) == "number" and idSet[floor(wid)] then
				needDoll = true
				break
			end
		end
	end
	if needDoll then
		H.updatePaperDoll()
	end
	if S.pendingPreviewItemID and idSet[S.pendingPreviewItemID] then
		local pid = S.pendingPreviewItemID
		S.pendingPreviewItemID = nil
		if S.view and S.view.model and S.previewLink then
			if type(_G.GetItemInfo) == "function" then
				local okG, gName, gLink = pcall(_G.GetItemInfo, pid)
				if okG and H.readable(gLink) and type(gLink) == "string" and gLink ~= "" then
					S.previewLink = gLink
					if H.readable(gName) and type(gName) == "string" and gName ~= "" and S.previewName and S.previewName:sub(1, 6) == "Item #" then
						S.previewName = gName
						if S.view.previewFs then S.view.previewFs:SetText("Preview: " .. tostring(S.previewName)) end
					end
				end
			end
			if type(S.view.model.Dress) == "function" then
				H.callModel(S.view.model, "Dress")
			end
			H.applyActivePreview(S.view.model)
		end
	end
	local catRows = S.catalogResult and S.catalogResult.rows
	local eng = ns.ArmoryEngine
	local anyLiveChanged = false
	if type(catRows) == "table" and eng and type(eng.RefreshRowLiveStats) == "function" then
		local sk = H.resolveDefaultSchool()
		local cf = H.getPlayerClass()
		local pLv = H.getPlayerLevel()
		local liveOpts = { includeEnchants = (S.includeEnchants ~= false) }
		for i = 1, #catRows do
			local row = catRows[i]
			local rid = row and H.safeNum(row.itemID, 0) or 0
			if rid > 0 and idSet[floor(rid)] and (row._needsLiveStats == true or type(row.name) ~= "string" or row.name == "" or row.name:sub(1, 6) == "Item #") then
				if eng.RefreshRowLiveStats(row, S.equipped, sk, cf, pLv, liveOpts) then
					anyLiveChanged = true
				end
			end
		end
	end
	if S.tbl and S.tbl.scrollBox and type(S.tbl.scrollBox.ForEachFrame) == "function" then
		S.tbl.scrollBox:ForEachFrame(function(r)
			local d = r.data
			if not d then return end
			local id = H.safeNum(d.itemID, 0) or 0
			local matched = (id > 0 and idSet[floor(id)] == true)
			if not matched and d.kind == "set" and type(d.pieces) == "table" then
				for _, piece in ipairs(d.pieces) do
					local pid = H.safeNum(piece.itemID, 0) or 0
					if pid > 0 and idSet[floor(pid)] then
						matched = true
						break
					end
				end
			end
			if matched then
				if id > 0 and eng and type(eng.RefreshRowLiveStats) == "function" and (d._needsLiveStats == true or type(d.name) ~= "string" or d.name == "" or d.name:sub(1, 6) == "Item #") then
					if eng.RefreshRowLiveStats(d, S.equipped, H.resolveDefaultSchool(), H.getPlayerClass(), H.getPlayerLevel(), { includeEnchants = (S.includeEnchants ~= false) }) then
						anyLiveChanged = true
					end
				elseif id > 0 and type(_G.GetItemInfo) == "function" then
					local okG, itemName, itemLink, itemQuality, _, _, _, _, _, _, itemTex = pcall(_G.GetItemInfo, floor(id))
					if okG and H.readable(itemName) and type(itemName) == "string" and itemName ~= "" then
						if not d.name or d.name == "" or d.name:sub(1, 6) == "Item #" then
							local resolvedName = itemName
							local sfx = H.safeNum(d.suffixID, 0) or 0
							if sfx ~= 0 and ns.ArmoryData and type(ns.ArmoryData.GetSuffixName) == "function" then
								local okS, sName = pcall(ns.ArmoryData.GetSuffixName, floor(sfx))
								if okS and H.readable(sName) and type(sName) == "string" and sName ~= "" then
									if not resolvedName:find(sName, 1, true) then
										resolvedName = resolvedName .. " " .. sName
									end
								end
							end
							d.name = resolvedName
							d._nameLower = nil
							d._searchLower = nil
						end
						if not d.icon and H.readable(itemTex) and itemTex then d.icon = itemTex end
						if (not d.link or d.link == "") and H.readable(itemLink) and type(itemLink) == "string" then d.link = itemLink end
						if d.quality == nil and H.readable(itemQuality) and type(itemQuality) == "number" then d.quality = itemQuality end
					end
				end
				H.bindRow(r, d)
			end
		end)
	end
	if anyLiveChanged then
		if eng and type(eng.InvalidateFilterCache) == "function" and type(catRows) == "table" then
			eng.InvalidateFilterCache(catRows)
		end
		if not S.liveStatRerenderPending then
			local afterFn = _G.C_Timer and _G.C_Timer.After
			if type(afterFn) == "function" then
				S.liveStatRerenderPending = true
				afterFn(0.25, function()
					S.liveStatRerenderPending = false
					if H.isActive() and S.view then
						H.applyFiltersAndRender()
					end
				end)
			else
				H.applyFiltersAndRender()
			end
		end
	end
end

---------------------------------------------------------------------------------------------------
-- Paper-Doll Rendering, Character Profile/Stats & Enchant Slot Badges
---------------------------------------------------------------------------------------------------

function H.extractRGB(col, fb)
	if type(col) == "table" then
		local r = col.r or col[1]
		local g = col.g or col[2]
		local b = col.b or col[3]
		if type(r) == "number" and type(g) == "number" and type(b) == "number" then
			return r, g, b
		end
	end
	if type(fb) == "table" then
		return fb.r or fb[1] or 1, fb.g or fb[2] or 1, fb.b or fb[3] or 1
	end
	return 1, 1, 1
end

function H.resolveArmoryIconPath(iconName, fallbackName)
	local name = (type(iconName) == "string" and iconName ~= "") and iconName or fallbackName
	if not name or name == "" then
		return ARMORY_ROOT .. "stat_heart"
	end
	if name:find("\\", 1, true) or name:find("/", 1, true) then
		return name
	end
	name = name:gsub("%.tga$", "")
	if name:sub(1, 5) ~= "stat_" and name ~= "slot_border" then
		name = "stat_" .. name
	end
	return ARMORY_ROOT .. name
end

function H.getQualityBorderColor(quality)
	local q = H.safeNum(quality, nil)
	if q ~= nil then
		q = floor(q)
		local col = C.QUALITY_BORDER[q]
		if col then return col end
		local iqc = _G.ITEM_QUALITY_COLORS and _G.ITEM_QUALITY_COLORS[q]
		if type(iqc) == "table" then
			local r, g, b = H.extractRGB(iqc, C.QUALITY_BORDER[1])
			return { r, g, b, 1.0 }
		end
	end
	return C.QUALITY_BORDER[1]
end

function H.readCharacterProfile()
	local ok, prof = pcall(ns.ArmoryEngine.ReadCharacterProfile)
	return (ok and type(prof) == "table") and prof or { name = H.getPlayerName(), level = H.getPlayerLevel(), classFile = H.getPlayerClass() }
end

function H.formatCharSubtitle(profile)
	if type(profile) ~= "table" then return "" end
	local parts = {}
	local lv = H.safeNum(profile.level, nil)
	if lv and lv > 0 then parts[#parts + 1] = tostring(floor(lv)) end
	if type(profile.race) == "string" and profile.race ~= "" then parts[#parts + 1] = profile.race end
	if type(profile.className) == "string" and profile.className ~= "" then parts[#parts + 1] = profile.className end
	local sub = tconcat(parts, " ")
	if type(profile.guildName) == "string" and profile.guildName ~= "" then
		local gtag = "|cFFFFC83D<" .. profile.guildName .. ">|r"
		sub = (sub ~= "") and (sub .. " " .. gtag) or gtag
	end
	if type(profile.realmName) == "string" and profile.realmName ~= "" then
		sub = (sub ~= "") and (sub .. " - " .. profile.realmName) or profile.realmName
	end
	return sub
end

function H.readCharacterStats(schoolKey, eq)
	local ok, stats = pcall(ns.ArmoryEngine.ReadCharacterStats, schoolKey, eq)
	return (ok and type(stats) == "table") and stats or { tiles = {}, combat = {} }
end

function H.showStatTileTooltip(tile)
	local gt = _G.GameTooltip
	if not (gt and gt.SetOwner and tile) then return end
	local tip = tile._statTooltip
	if type(tip) ~= "table" then return end
	gt:SetOwner(tile, "ANCHOR_RIGHT")
	local r, g, b = H.extractRGB(tip.color, { 1, 0.84, 0.25 })
	gt:AddLine(tostring(tip.title or ""), r, g, b)
	if type(tip.lines) == "table" then
		for _, line in ipairs(tip.lines) do
			if type(line) == "string" and line ~= "" then
				gt:AddLine(line, 0.90, 0.92, 0.96, true)
			end
		end
	end
	H.liftAndShowTooltip()
end

function H.showCombatStatsTooltip(btn)
	local gt = _G.GameTooltip
	if not (gt and gt.SetOwner and btn) then return end
	local cm = btn._combatData
	if type(cm) ~= "table" then return end
	gt:SetOwner(btn, "ANCHOR_RIGHT")
	local roleTitle = (type(cm.roleLabel) == "string" and cm.roleLabel ~= "") and ("Combat Stats (" .. cm.roleLabel .. ")") or "Combat & Secondary Stats"
	gt:AddLine(roleTitle, 1, 0.84, 0.25)
	if type(cm.tooltipLines) == "table" and #cm.tooltipLines > 0 then
		for _, line in ipairs(cm.tooltipLines) do
			if type(line) == "string" and line ~= "" then
				gt:AddLine(line, 0.90, 0.92, 0.96, true)
			end
		end
		H.liftAndShowTooltip()
		return
	end
	local sp = floor((H.safeNum(cm.maxSpellPower, nil) or H.safeNum(cm.spellPower, 0) or 0) + 0.5)
	local spLabel = (type(cm.spSchoolName) == "string" and cm.spSchoolName ~= "") and ("Spell Power (" .. cm.spSchoolName .. ")") or "Spell Power"
	gt:AddDoubleLine(spLabel, tostring(sp), 0.72, 0.76, 0.82, 0.96, 0.96, 0.98)
	local heal = floor((H.safeNum(cm.healingPower, 0) or 0) + 0.5)
	gt:AddDoubleLine("Healing Power", tostring(heal), 0.72, 0.76, 0.82, 0.30, 0.92, 0.52)
	local ap = floor((H.safeNum(cm.attackPower, 0) or 0) + 0.5)
	local rap = floor((H.safeNum(cm.rangedAttackPower, 0) or 0) + 0.5)
	gt:AddDoubleLine("Attack Power (Melee / Ranged)", format("%d / %d", ap, rap), 0.72, 0.76, 0.82, 0.96, 0.96, 0.98)
	local mHit = H.safeNum(cm.meleeHit, 0) or 0
	local sHit = H.safeNum(cm.spellHit, 0) or 0
	gt:AddDoubleLine("Hit Chance (Melee / Spell)", format("+%.1f%% / +%.1f%%", mHit, sHit), 0.72, 0.76, 0.82, 0.96, 0.96, 0.98)
	local armor = floor((H.safeNum(cm.armor, 0) or 0) + 0.5)
	gt:AddDoubleLine("Armor", tostring(armor), 0.72, 0.76, 0.82, 0.96, 0.96, 0.98)
	H.liftAndShowTooltip()
end

function H.layoutStatTileText(tile, isTwoLine, isTight)
	if not (tile and tile.valFs and tile.lblFs and tile.frameTex) then return end
	local two = (isTwoLine == true)
	local tight = (isTight == true)
	if tile._layoutReady == true and tile._isTwoLine == two and tile._layoutTight == tight then
		return
	end
	tile._layoutReady = true
	tile._isTwoLine = two
	tile._layoutTight = tight

	tile.valFs:ClearAllPoints()
	if two then
		tile.valFs:SetPoint("TOPLEFT", tile.frameTex, "TOPRIGHT", 8, tight and 2 or 1)
	else
		tile.valFs:SetPoint("TOPLEFT", tile.frameTex, "TOPRIGHT", 8, tight and -2 or -3)
	end
	tile.valFs:SetPoint("RIGHT", tile, "RIGHT", -2, 0)

	tile.lblFs:ClearAllPoints()
	if two then
		tile.lblFs:SetPoint("TOPLEFT", tile.valFs, "BOTTOMLEFT", 0, -1)
		tile.lblFs:SetWidth(82)
	else
		if tile.lblFs.SetWidth then tile.lblFs:SetWidth(0) end
		tile.lblFs:SetPoint("TOPLEFT", tile.valFs, "BOTTOMLEFT", 0, tight and -1 or -2)
		tile.lblFs:SetPoint("RIGHT", tile, "RIGHT", -2, 0)
	end
end

function H.updateCharacterStats()
	local v = S.view
	if not v or not v.statTiles then return end
	local schoolKey = H.resolveDefaultSchool()
	local stats = H.readCharacterStats(schoolKey, S.equipped)
	S.lastCharacterStats = stats
	local tilesData = (type(stats) == "table" and type(stats.tiles) == "table") and stats.tiles or {}
	local isTight = (S.leftPaneTight == true)

	for i = 1, 8 do
		local tile = v.statTiles[i]
		local def = C.STAT_TILE_DEFAULTS[i]
		local td = tilesData[i]
		if tile and def then
			local label = (td and type(td.label) == "string" and td.label ~= "") and td.label or def.label
			local valText = (td and td.valueText ~= nil) and tostring(td.valueText) or "0"
			local r, g, b = H.extractRGB(td and td.color, def.color)
			local iconPath = H.resolveArmoryIconPath(td and td.iconName, def.iconName)

			if tile.frameTex then
				tile.frameTex:SetTexture(ARMORY_ROOT .. "stat_frame")
				if tile.frameTex.SetVertexColor then
					tile.frameTex:SetVertexColor(r, g, b, 1)
				end
			end
			if tile.glyphTex then
				tile.glyphTex:SetTexture(iconPath)
				if tile.glyphTex.SetVertexColor then
					tile.glyphTex:SetVertexColor(r, g, b, 1)
				end
			end
			if tile.valFs then
				tile.valFs:SetText(valText)
				tile.valFs:SetTextColor(C.WARDROBE_TILE_VAL[1], C.WARDROBE_TILE_VAL[2], C.WARDROBE_TILE_VAL[3], C.WARDROBE_TILE_VAL[4])
			end
			if tile.lblFs then
				local upperLabel = tostring(label):upper()
				tile.lblFs:SetText(upperLabel)
				tile.lblFs:SetTextColor(1, 1, 1, 1)
				local isTwoLine = (upperLabel:find(" ", 1, true) ~= nil and #upperLabel > 10)
				H.layoutStatTileText(tile, isTwoLine, isTight)
			end
			tile._statKey = (td and td.key) or def.key
			tile._statColor = { r, g, b, 1 }
			tile._statTooltip = {
				title = (td and td.tooltipTitle) or label,
				lines = (td and td.tooltipLines) or { label .. ": " .. valText },
				color = { r, g, b, 1 },
			}
		end
	end

	local cm = (type(stats) == "table" and type(stats.combat) == "table") and stats.combat or {}
	if v.combatStatsBtn then
		v.combatStatsBtn._combatData = cm
	end
	if v.combatStatsFs then
		local metrics = type(cm.summaryMetrics) == "table" and cm.summaryMetrics or nil
		local rendered = nil
		if metrics and #metrics > 0 then
			local parts = {}
			for i = 1, #metrics do
				local m = metrics[i]
				if type(m) == "table" then
					local lbl = tostring(m.shortLabel or m.label or "")
					local val = tostring(m.valueText ~= nil and m.valueText or (m.value ~= nil and m.value or "0"))
					if lbl ~= "" then
						parts[#parts + 1] = format("%s |cFFFFFFFF%s|r", lbl, val)
					end
				end
			end
			if #parts > 0 then
				rendered = table.concat(parts, "  |  ")
			end
		end
		if rendered then
			v.combatStatsFs:SetText(rendered)
		else
			local sp = floor((H.safeNum(cm.maxSpellPower, nil) or H.safeNum(cm.spellPower, 0) or 0) + 0.5)
			local ap = floor((H.safeNum(cm.attackPower, 0) or 0) + 0.5)
			local mHit = H.safeNum(cm.meleeHit, 0) or 0
			local sHit = H.safeNum(cm.spellHit, nil)
			local showHit = (schoolKey == "melee" or schoolKey == "ranged" or schoolKey == "tank") and mHit or (sHit or mHit)
			local hitStr = (abs(showHit - floor(showHit + 0.5)) < 0.05) and format("+%d%%", floor(showHit + 0.5)) or format("+%.1f%%", showHit)
			local armor = floor((H.safeNum(cm.armor, 0) or 0) + 0.5)
			v.combatStatsFs:SetText(format("SP |cFFFFFFFF%d|r  |  AP |cFFFFFFFF%d|r  |  Hit |cFFFFFFFF%s|r  |  Armor |cFFFFFFFF%d|r", sp, ap, hitStr, armor))
		end
		v.combatStatsFs:SetTextColor(0.82, 0.72, 0.54, 1)
	end
end

function H.formatPowerReadout(sc, tot, base, sch)
	local key = sc.key
	if key == "all_sp" then
		return format("All SP: |cFFFFD452%d|r (%d Base SP)", tot, base)
	elseif key == "melee" then
		return format("Melee: |cFFFFD452%d|r (%d AP + %d DPS)", tot, base, sch)
	elseif key == "ranged" then
		return format("Ranged: |cFFFFD452%d|r (%d RAP + %d DPS)", tot, base, sch)
	elseif key == "tank" then
		return format("Tank: |cFFFFD452%d|r (%d Sta + %d Def/Avd)", tot, base, sch)
	elseif key == "healing" then
		return format("Healing: |cFFFFD452%d|r (%d SP + %d Heal)", tot, base, sch)
	end
	return format("%s: |cFFFFD452%d|r (%d SP + %d %s)", sc.label, tot, base, sch, sc.label)
end

function H.updateSlotSelectionRings()
	local v = S.view
	if not v or not H.shown(v) then return end
	local pal = H.getPalette()
	local function paintRing(btn, slotID)
		if not (btn and btn.selRing) then return end
		local isSel = (S.selectedSlotID == slotID and S.enchantSlotID == nil)
		local isEnchSel = (S.enchantSlotID == slotID)
		if isSel or isEnchSel then
			local ac = isEnchSel and (pal.accentGreen or { 0.22, 0.82, 0.42, 1 }) or (pal.accentBlue or { 0.20, 0.62, 1.0, 1 })
			if btn.selRing.SetColor then
				btn.selRing:SetColor(ac[1], ac[2], ac[3], 0.98)
			end
			btn.selRing:SetShown(true)
		else
			btn.selRing:SetShown(false)
		end
	end
	for slotID, btn in pairs(v.slotButtons or {}) do
		paintRing(btn, slotID)
	end
	for slotID, btn in pairs(v.compactSlotButtons or {}) do
		paintRing(btn, slotID)
	end
	for slotID, ebtn in pairs(v.enchantBtns or {}) do
		local info = ebtn._wornInfo
		local hasEnch = info and (H.safeNum(info.enchantID, 0) or 0) > 0
		local isActiveEnch = (S.enchantSlotID == slotID)
		local bgCol, ringCol, txtCol
		if isActiveEnch then
			local c = pal.accentBlue or { 0.20, 0.62, 1.0, 1 }
			bgCol = { c[1] * 0.45, c[2] * 0.50, c[3] * 0.65, 0.96 }
			ringCol = { min(1, c[1] + 0.14), min(1, c[2] + 0.14), 1.0, 1.0 }
			txtCol = { 1, 1, 1, 1 }
		elseif hasEnch then
			bgCol = { 0.05, 0.20, 0.11, 0.96 }
			ringCol = { 0.22, 0.92, 0.48, 1.0 }
			txtCol = { 0.36, 0.98, 0.58, 1.0 }
		else
			bgCol = C.ENCHANT_IDLE_BG
			ringCol = C.ENCHANT_IDLE_RING
			txtCol = C.ENCHANT_IDLE_TEXT
		end
		if ebtn.bg then
			if ebtn.bg.SetVertexColor then
				ebtn.bg:SetVertexColor(bgCol[1], bgCol[2], bgCol[3], bgCol[4])
			elseif ebtn.bg.SetColor then
				ebtn.bg:SetColor(bgCol[1], bgCol[2], bgCol[3], bgCol[4])
			elseif ebtn.bg.SetColorTexture then
				ebtn.bg:SetColorTexture(bgCol[1], bgCol[2], bgCol[3], bgCol[4])
			end
		end
		if ebtn.ring and ebtn.ring.SetVertexColor then
			ebtn.ring:SetVertexColor(ringCol[1], ringCol[2], ringCol[3], ringCol[4])
		end
		if ebtn.fs then
			ebtn.fs:SetText(hasEnch and "E" or "+")
			H.setTextColor(ebtn.fs, txtCol)
		end
	end
	H.updateResetPreviewStyle(pal)
end

function H.updatePaperDoll()
	local v = S.view
	if not v or not H.shown(v) then return end
	S.paperDollDirty = false
	local pal = H.getPalette()
	local schoolKey = H.resolveDefaultSchool()
	local sc = H.getSchoolMeta(schoolKey)
	local profile = H.readCharacterProfile()

	if v.charHeaderFs then
		v.charHeaderFs:SetText(tostring(profile.name or H.getPlayerName()))
		local ccTbl = ns.ArmoryEngine and ns.ArmoryEngine.CLASS_COLORS
		local r, g, b = H.extractRGB(profile.classColor, ccTbl and ccTbl.WARLOCK or { 0.58, 0.51, 0.79 })
		v.charHeaderFs:SetTextColor(r, g, b, 1)
	end
	if v.charSubFs then
		v.charSubFs:SetText(H.formatCharSubtitle(profile))
		v.charSubFs:SetTextColor(0.95, 0.92, 0.86, 1)
	end
	if v.schoolBtn then
		H.setBtnText(v.schoolBtn, sc.label .. " v")
	end

	local eq = S.equipped
	if not eq and ns.ArmoryEngine and type(ns.ArmoryEngine.ReadEquippedGear) == "function" then
		local canDecode = (not ns.ArmoryData) or (type(ns.ArmoryData.IsLoaded) ~= "function") or ns.ArmoryData.IsLoaded()
		if canDecode then
			local ok, res = pcall(ns.ArmoryEngine.ReadEquippedGear, schoolKey)
			if ok and type(res) == "table" then
				eq = res
				S.equipped = res
				S.equippedSchool = schoolKey
			end
		end
	end
	local tot = floor((eq and H.safeNum(eq.totalPower, 0) or 0) + 0.5)
	local base = floor((eq and H.safeNum(eq.totalBase, 0) or 0) + 0.5)
	local sch = floor((eq and H.safeNum(eq.totalSchool, 0) or 0) + 0.5)
	local enchTot = floor((eq and H.safeNum(eq.totalEnchantPower, 0) or 0) + 0.5)
	local incEnch = (S.includeEnchants ~= false)
	local effTot = (incEnch and enchTot > 0) and floor((eq and H.safeNum(eq.totalPowerWithEnchants, nil) or (tot + enchTot)) + 0.5) or tot
	if v.powerReadoutFs then
		local readout = H.formatPowerReadout(sc, effTot, base, sch)
		if incEnch and enchTot > 0 then
			readout = readout .. format(" (+%d Ench)", enchTot)
		end
		v.powerReadoutFs:SetText(readout)
		v.powerReadoutFs:SetTextColor(0.88, 0.82, 0.72, 1)
	end
	H.updateResetPreviewStyle(pal)
	if v.compactSchoolBtn then
		H.setBtnText(v.compactSchoolBtn, sc.short .. " v")
	end
	if v.compactPowerFs then
		v.compactPowerFs:SetText(format("%s: %d", sc.short, effTot))
		H.setTextColor(v.compactPowerFs, H.goldInk(pal))
	end

	local slotsMap = (eq and type(eq.slots) == "table") and eq.slots or {}
	local function paintSlotBtn(btn, spec)
		if not btn or not spec then return end
		local info = slotsMap[spec.id]
		local itemID = info and H.safeNum(info.itemID, 0) or 0
		if itemID <= 0 and type(_G.GetInventoryItemID) == "function" then
			local okId, rawId = pcall(_G.GetInventoryItemID, "player", spec.id)
			if okId and H.readable(rawId) then itemID = H.safeNum(rawId, 0) or 0 end
		end
		local link = info and info.link
		if (not link or link == "") and type(_G.GetInventoryItemLink) == "function" then
			local okL, rawL = pcall(_G.GetInventoryItemLink, "player", spec.id)
			if okL and H.readable(rawL) and type(rawL) == "string" and rawL ~= "" then link = rawL end
		end
		local isEquipped = (itemID > 0) or (type(link) == "string" and link ~= "")

		local tex = (info and info.icon) or nil
		if not tex and type(_G.GetInventoryItemTexture) == "function" then
			local ok, it = pcall(_G.GetInventoryItemTexture, "player", spec.id)
			if ok and H.readable(it) and it then tex = it end
		end
		if not tex and itemID > 0 then
			H.noteRequestedItem(itemID)
		end
		btn.icon:SetTexture((isEquipped and tex) or spec.icon)
		btn._slotInfo = info
		btn._isEquipped = isEquipped

		if isEquipped then
			local q = info and H.safeNum(info.quality, nil)
			if q == nil and type(_G.GetInventoryItemQuality) == "function" then
				local okQ, rawQ = pcall(_G.GetInventoryItemQuality, "player", spec.id)
				if okQ and H.readable(rawQ) then q = H.safeNum(rawQ, nil) end
			end
			if q == nil and itemID > 0 and ns.ArmoryData and type(ns.ArmoryData.GetItem) == "function" then
				local canRead = (type(ns.ArmoryData.IsLoaded) ~= "function") or ns.ArmoryData.IsLoaded()
				if canRead then
					local okD, rec = pcall(ns.ArmoryData.GetItem, itemID)
					if okD and type(rec) == "table" then q = H.safeNum(rec.q ~= nil and rec.q or rec.quality, nil) end
				end
			end
			local qCol = H.getQualityBorderColor(q or 1)
			btn._quality = q or 1
			btn._borderColor = qCol
			if btn.icon.SetDesaturated then btn.icon:SetDesaturated(false) end
			if btn.icon.SetVertexColor then btn.icon:SetVertexColor(1, 1, 1, 1) end
			if btn.qualityBorder and btn.qualityBorder.SetVertexColor then
				btn.qualityBorder:SetVertexColor(qCol[1], qCol[2], qCol[3], qCol[4] or 1.0)
			end
		else
			btn._quality = nil
			btn._borderColor = C.SLOT_EMPTY_BORDER
			if btn.icon.SetDesaturated then btn.icon:SetDesaturated(true) end
			if btn.icon.SetVertexColor then btn.icon:SetVertexColor(0.44, 0.38, 0.32, 0.78) end
			if btn.qualityBorder and btn.qualityBorder.SetVertexColor then
				local ec = C.SLOT_EMPTY_BORDER
				btn.qualityBorder:SetVertexColor(ec[1], ec[2], ec[3], ec[4])
			end
		end

		if btn.SetAlpha then
			btn:SetAlpha(1.0)
		end
		if btn.pwrFs then
			local baseP = info and H.safeNum(info.totalPower, 0) or 0
			local enchP = info and H.safeNum(info.enchantPower, 0) or 0
			local p = incEnch and (H.safeNum(info and info.totalPowerWithEnchant, nil) or (baseP + enchP)) or baseP
			if not spec.isCosmetic and p > 0 then
				local pTxt = "+" .. tostring(floor(p + 0.5))
				btn.pwrFs:SetText(pTxt)
				H.setTextColor(btn.pwrFs, { 1.0, 0.94, 0.68, 1 })
				if btn.pwrBadge then
					btn.pwrBadge:SetWidth(min(C.SLOT_SIZE - 2, max(18, #pTxt * 5 + 6)))
					btn.pwrBadge:Show()
				end
			else
				btn.pwrFs:SetText("")
				if btn.pwrBadge then btn.pwrBadge:Hide() end
			end
		end
		if btn.enchDot then
			local hasEnch = info and (H.safeNum(info.enchantID, 0) or 0) > 0
			btn.enchDot:SetShown(hasEnch == true)
			if hasEnch then
				local ec = pal.accentGreen or { 0.22, 0.82, 0.42, 1 }
				if btn.enchDot.SetVertexColor then
					btn.enchDot:SetVertexColor(ec[1], ec[2], ec[3], 1)
				elseif btn.enchDot.SetColorTexture then
					btn.enchDot:SetColorTexture(ec[1], ec[2], ec[3], 1)
				end
			end
		end
	end

	for slotID, btn in pairs(v.slotButtons or {}) do
		paintSlotBtn(btn, C.SLOT_BY_ID[slotID])
	end
	for slotID, btn in pairs(v.compactSlotButtons or {}) do
		paintSlotBtn(btn, C.SLOT_BY_ID[slotID])
	end
	for slotID, ebtn in pairs(v.enchantBtns or {}) do
		ebtn._wornInfo = slotsMap[slotID]
	end
	H.updateSlotSelectionRings()
	H.updateCharacterStats()
end

function H.showSlotTooltip(btn, spec)
	local gt = _G.GameTooltip
	if not (gt and btn and spec) then return end
	gt:SetOwner(btn, "ANCHOR_RIGHT")
	local info = btn._slotInfo
	local link = info and info.link
	if (not link or link == "") and type(_G.GetInventoryItemLink) == "function" then
		local ok, l = pcall(_G.GetInventoryItemLink, "player", spec.id)
		if ok and H.readable(l) and type(l) == "string" and l ~= "" then link = l end
	end
	if link and link ~= "" and type(gt.SetHyperlink) == "function" then
		pcall(gt.SetHyperlink, gt, link)
		gt:AddLine(" ")
	else
		gt:AddLine(spec.key .. (spec.isCosmetic and " (Cosmetic)" or " (Empty)"), 1, 0.84, 0.25)
	end
	if not spec.isCosmetic then
		local sc = H.getSchoolMeta(H.resolveDefaultSchool())
		local tp = info and H.safeNum(info.totalPower, 0) or 0
		local ep = info and H.safeNum(info.enchantPower, 0) or 0
		local incEnch = (S.includeEnchants ~= false)
		local effP = incEnch and (H.safeNum(info and info.totalPowerWithEnchant, nil) or (tp + ep)) or tp
		gt:AddDoubleLine(sc.label .. " Power", tostring(floor(effP + 0.5)), 0.72, 0.74, 0.78, 1, 1, 1)
		if ep > 0 then
			local suffix = incEnch and "" or " (excluded)"
			gt:AddLine(format("Base: %d | Enchant: +%d%s", floor(tp + 0.5), floor(ep + 0.5), suffix), 0.30, 0.92, 0.50)
		end
		gt:AddLine("Left-Click: Filter upgrades | Shift-Click: Link worn item", 0.58, 0.84, 1.0)
		gt:AddLine("Right-Click: Reset 3D preview", 0.75, 0.78, 0.82)
	end
	H.liftAndShowTooltip()
end

---------------------------------------------------------------------------------------------------
-- Two-Stage Evaluation: BuildCatalog (cached) -> FilterAndSort (< 1ms)
---------------------------------------------------------------------------------------------------

function H.normalizeWearScope(val)
	if val == "able" or val == "now" or val == "all" then return val end
	return "able"
end

function H.loadPersistedWearScope(db)
	if type(db) ~= "table" then
		if not S.wearScopeLoaded then
			S.wearScope = "able"
			S.wearScopeLoaded = true
		end
		return S.wearScope
	end
	local raw = db.armoryWearScope
	if raw == "able" or raw == "now" or raw == "all" then
		S.wearScope = raw
		S._lastLoadedDbWearScope = raw
		S.wearScopeLoaded = true
		return S.wearScope
	end
	if raw == nil then
		local migrated = (db.armoryUsableOnly == true) and "now" or "able"
		S.wearScope = migrated
		db.armoryWearScope = migrated
		S._lastLoadedDbWearScope = migrated
		S.wearScopeLoaded = true
		return S.wearScope
	end
	S.wearScope = "able"
	db.armoryWearScope = "able"
	S._lastLoadedDbWearScope = "able"
	S.wearScopeLoaded = true
	return S.wearScope
end

function H.loadPersistedIncludeEnchants(db)
	if type(db) ~= "table" then
		if not S.includeEnchantsLoaded then
			S.includeEnchants = true
			S.includeEnchantsLoaded = true
		end
		return S.includeEnchants
	end
	local val = (db.armoryIncludeEnchants ~= false)
	S.includeEnchants = val
	S._lastLoadedDbIncludeEnchants = val
	S.includeEnchantsLoaded = true
	return val
end

function H.getScanMeta(econ)
	if not ns.ArmoryDB then return nil end
	if type(ns.ArmoryDB.GetScanMeta) == "function" then
		local ok, meta = pcall(ns.ArmoryDB.GetScanMeta, econ)
		if ok and type(meta) == "table" then return meta end
	end
	return nil
end

function H.getScanMetaLight(econ)
	if not ns.ArmoryDB then return nil end
	if type(ns.ArmoryDB.GetScanMetaLight) == "function" then
		local ok, meta = pcall(ns.ArmoryDB.GetScanMetaLight, econ)
		if ok and type(meta) == "table" then return meta end
	end
	return H.getScanMeta(econ)
end

function H.desiredCatalogScope()
	return (S.wearScope == "all") and "all" or "able"
end

function H.computeBaseCatalogSig()
	local school = H.resolveDefaultSchool()
	local econ = H.getEconKey()
	local rawPriceRev = (type(ns.GetPriceDataRevision) == "function" and ns.GetPriceDataRevision()) or ns.priceCacheEpoch
	local priceEpoch = H.safeNum(rawPriceRev, 0) or 0
	local scanSeq, scanAt, pricesEpoch = 0, 0, 0
	local st = H.getScanMetaLight(econ)
	if type(st) == "table" then
		scanSeq = H.safeNum(st.completeSeq, 0) or 0
		scanAt = H.safeNum(st.lastScanAt, 0) or 0
		pricesEpoch = H.safeNum(st.pricesEpoch, 0) or 0
	end
	return format("%s|%s|%d|%d|%d|%d|%d", tostring(school), tostring(econ), priceEpoch, scanSeq, scanAt, pricesEpoch, S.dataEpoch)
end

function H.computeCatalogSig()
	local baseSig = H.computeBaseCatalogSig()
	local reqScope = H.desiredCatalogScope()
	if S.catalogResult and S.catalogBaseSig == baseSig then
		local builtScope = S.catalogResult._builtWearScope or S.catalogResult.wearScope
		if builtScope == "all" then
			return baseSig .. "|all", baseSig, "all"
		end
	end
	return baseSig .. "|" .. reqScope, baseSig, reqScope
end

function H.makeEngineCtx(catalogScope)
	local school = H.resolveDefaultSchool()
	local warmEq = nil
	if not S.equipDirty and type(S.equipped) == "table" and (S.equippedSchool == nil or S.equippedSchool == school) then
		warmEq = S.equipped
	end
	return {
		school = school,
		schoolKey = school,
		econKey = H.getEconKey(),
		charKey = H.getCharKey(),
		playerLevel = H.getPlayerLevel(),
		playerClass = H.getPlayerClass(),
		wearScope = catalogScope or H.desiredCatalogScope(),
		includeEnchants = (S.includeEnchants ~= false),
		equipped = warmEq,
		syncFirstSlice = true,
		priceBank = (S.latest and S.latest.priceBank) or (S.host and S.host.priceBank),
		_syncBuild = (S.latest and S.latest._syncBuild == true) or (S.host and S.host._syncBuild == true) or nil,
	}
end

function H.recomputeEnchantDeltasInPlace()
	if not (S.catalogResult and type(S.catalogResult.rows) == "table") then return false end
	local eng = ns.ArmoryEngine
	if not eng then return false end
	local school = H.resolveDefaultSchool()
	local cf = H.getPlayerClass()
	local pLv = H.getPlayerLevel()
	local incEnch = (S.includeEnchants ~= false)
	local eq = S.equipped or S.catalogResult.equipped
	if not eq and type(eng.ReadEquippedGear) == "function" then
		local okE, resE = pcall(eng.ReadEquippedGear, school, cf)
		if okE and type(resE) == "table" then
			eq = resE
			S.equipped = resE
			S.equippedSchool = school
			S.catalogResult.equipped = resE
		end
	end
	if type(eng.RecomputeDeltas) == "function" then
		pcall(eng.RecomputeDeltas, S.catalogResult.rows, school, eq, cf, {
			includeEnchants = incEnch,
			playerLevel = pLv,
		})
	elseif type(eng.RecomputeEquippedDeltas) == "function" then
		local okR, freshEq = pcall(eng.RecomputeEquippedDeltas, S.catalogResult, school, cf, pLv, { includeEnchants = incEnch })
		if okR and type(freshEq) == "table" then
			S.equipped = freshEq
			S.equippedSchool = school
		end
	end
	if type(eng.InvalidateFilterCache) == "function" then
		pcall(eng.InvalidateFilterCache, S.catalogResult.rows)
	end
	S.catalogResult.equipDeltaEpoch = (H.safeNum(S.catalogResult.equipDeltaEpoch, 0) or 0) + 1
	S.paperDollDirty = true
	return true
end

function H.flushEquipDirty()
	if not S.equipDirty then return false end
	S.equipDirty = false
	S.setRowsCache = nil
	S.enchantRowsCache = nil
	S.equipped = nil
	S.equippedSchool = nil
	if S.catalogResult then
		if ns.ArmoryEngine and type(ns.ArmoryEngine.RecomputeEquippedDeltas) == "function" then
			local school = H.resolveDefaultSchool()
			local ok, eq = pcall(
				ns.ArmoryEngine.RecomputeEquippedDeltas,
				S.catalogResult,
				school,
				H.getPlayerClass(),
				H.getPlayerLevel(),
				{ includeEnchants = (S.includeEnchants ~= false) }
			)
			if ok then
				local freshEq = (type(eq) == "table" and type(eq.slots) == "table" and eq)
					or (type(S.catalogResult.equipped) == "table" and S.catalogResult.equipped)
					or nil
				if type(freshEq) == "table" then
					S.equipped = freshEq
					S.equippedSchool = school
					S.paperDollDirty = true
				end
				return true
			end
		else
			A.Invalidate()
		end
	end
	return false
end

function H.ensureCatalogSync(sig, engineCtx, baseSig, reqScope)
	if S.catalogResult and S.catalogSig == sig then
		return S.catalogResult
	end
	local builtScope = reqScope or (engineCtx and engineCtx.wearScope) or H.desiredCatalogScope()
	if ns.ArmoryEngine and type(ns.ArmoryEngine.BuildCatalog) == "function" then
		local ok, res = pcall(ns.ArmoryEngine.BuildCatalog, engineCtx)
		if ok and type(res) == "table" then
			res._builtWearScope = res._builtWearScope or res.wearScope or builtScope
			S.catalogResult = res
			if type(res.equipped) == "table" then
				S.equipped = res.equipped
				S.equippedSchool = engineCtx and engineCtx.school or H.resolveDefaultSchool()
				S.paperDollDirty = true
			end
			S.catalogSig = sig
			S.catalogBaseSig = baseSig or H.computeBaseCatalogSig()
			S.equipDirty = false
			S.setRowsCache = nil
			S.enchantRowsCache = nil
			return res
		end
	end
	local eq = nil
	if ns.ArmoryEngine and type(ns.ArmoryEngine.ReadEquippedGear) == "function" then
		local ok, r = pcall(ns.ArmoryEngine.ReadEquippedGear, engineCtx.school)
		if ok and type(r) == "table" then eq = r end
	end
	S.equipped = eq or { totalBase = 0, totalSchool = 0, totalPower = 0, slots = {} }
	S.equippedSchool = engineCtx and engineCtx.school or H.resolveDefaultSchool()
	S.paperDollDirty = true
	S.catalogResult = { rows = {}, equipped = S.equipped, summary = {}, _builtWearScope = builtScope }
	S.catalogSig = sig
	S.catalogBaseSig = baseSig or H.computeBaseCatalogSig()
	S.equipDirty = false
	return S.catalogResult
end

function H.cancelCatalogBuild()
	S.catalogBuildToken = (S.catalogBuildToken or 0) + 1
	S.catalogBuilding = false
	S.catalogBuildingSig = nil
	S.catalogProgressText = nil
	if ns.ArmoryEngine and type(ns.ArmoryEngine.Invalidate) == "function" then
		ns.ArmoryEngine.Invalidate()
	end
end

function H.startCatalogBuild(sig, engineCtx, baseSig, reqScope)
	local forceSync = (engineCtx and engineCtx._syncBuild == true)
	if S.catalogBuilding and S.catalogBuildingSig == sig and not forceSync then
		return
	end
	if forceSync and S.catalogBuilding then
		H.cancelCatalogBuild()
	end
	local builtScope = reqScope or (engineCtx and engineCtx.wearScope) or H.desiredCatalogScope()
	local resolvedBaseSig = baseSig or H.computeBaseCatalogSig()
	local hasTimer = (_G.C_Timer and type(_G.C_Timer.After) == "function")
	if ns.ArmoryEngine and type(ns.ArmoryEngine.BuildCatalogAsync) == "function" and hasTimer and not forceSync then
		H.cancelCatalogBuild()
		local myToken = S.catalogBuildToken
		S.catalogBuilding = true
		S.catalogBuildingSig = sig
		S.catalogProgressText = "Indexing Armory..."
		local inSyncCall = true
		local okA = pcall(ns.ArmoryEngine.BuildCatalogAsync, engineCtx, function(res)
			if myToken ~= S.catalogBuildToken then return end
			S.catalogBuilding = false
			S.catalogBuildingSig = nil
			S.catalogProgressText = nil
			if type(res) == "table" then
				res._builtWearScope = res._builtWearScope or res.wearScope or builtScope
				S.catalogResult = res
				if type(res.equipped) == "table" then
					S.equipped = res.equipped
					S.equippedSchool = engineCtx and engineCtx.school or H.resolveDefaultSchool()
					S.paperDollDirty = true
				end
				S.catalogSig = sig
				S.catalogBaseSig = resolvedBaseSig
				S.setRowsCache = nil
				S.enchantRowsCache = nil
				if S.equipDirty then
					H.flushEquipDirty()
				end
			end
			if not inSyncCall and S.view and H.shown(S.view) then
				H.applyFiltersAndRender()
			end
		end, function(pct)
			if myToken ~= S.catalogBuildToken or not S.catalogBuilding then return end
			local p = H.safeNum(pct, nil)
			local msg = (p and p > 0) and format("Indexing Armory... %d%%", min(99, floor(p * (p <= 1 and 100 or 1) + 0.5))) or "Indexing Armory..."
			S.catalogProgressText = msg
			if S.tbl and S.tbl.emptyFs and S.tbl.emptyFs.SetText and #(S.displayedRows or {}) == 0 then
				S.tbl.emptyFs:SetText(msg)
			end
			H.setHostStatus(msg)
		end)
		inSyncCall = false
		if not okA and S.catalogBuilding and myToken == S.catalogBuildToken then
			S.catalogBuilding = false
			S.catalogBuildingSig = nil
			S.catalogProgressText = nil
			H.ensureCatalogSync(sig, engineCtx, resolvedBaseSig, builtScope)
		elseif S.catalogBuilding and myToken == S.catalogBuildToken then
			H.setHostStatus(S.catalogProgressText or "Indexing Armory...")
		end
		return
	end
	if S.catalogBuilding then
		H.cancelCatalogBuild()
	end
	H.ensureCatalogSync(sig, engineCtx, resolvedBaseSig, builtScope)
end

function H.getCachedSetRows(sig, engineCtx)
	local slotID = S.selectedSlotID
	local slotKey = slotID or "all"
	local setSig = tostring(sig) .. "|" .. tostring(S.wearScope) .. "|" .. tostring(S.includeEnchants ~= false)
	if S.setRowsCache and S.setRowsCache.sig == setSig and S.setRowsCache.bySlot[slotKey] then
		return S.setRowsCache.bySlot[slotKey]
	end
	if not (ns.ArmoryEngine and type(ns.ArmoryEngine.BuildSetRows) == "function") then
		return {}
	end
	local ctxSet = {
		school = engineCtx.school,
		schoolKey = engineCtx.school,
		econKey = engineCtx.econKey,
		charKey = engineCtx.charKey,
		playerLevel = engineCtx.playerLevel,
		playerClass = engineCtx.playerClass,
		wearScope = S.wearScope,
		includeEnchants = (S.includeEnchants ~= false),
		priceBank = engineCtx.priceBank,
		slot = slotID,
		slotID = slotID,
	}
	local ok, srows = pcall(ns.ArmoryEngine.BuildSetRows, engineCtx.school, S.equipped, ctxSet)
	local out = (ok and type(srows) == "table") and srows or {}
	if slotID ~= nil and #out > 0 then
		local anyMissingFilter = false
		local filtered = {}
		for _, sr in ipairs(out) do
			local hasSlot = false
			if type(sr.pieces) == "table" then
				for _, piece in ipairs(sr.pieces) do
					local loc = piece.equipLoc
					local spec = C.SLOT_BY_ID[slotID]
					if piece.slotID == slotID or (spec and loc and (loc == spec.equipLoc or (slotID == 5 and loc == "INVTYPE_ROBE") or (slotID == 17 and (loc == "INVTYPE_SHIELD" or loc == "INVTYPE_HOLDABLE" or loc == "INVTYPE_WEAPONOFFHAND" or loc == "INVTYPE_WEAPON")) or (slotID == 16 and (loc == "INVTYPE_WEAPON" or loc == "INVTYPE_2HWEAPON")) or (slotID == 18 and (loc == "INVTYPE_RANGED" or loc == "INVTYPE_RANGEDRIGHT" or loc == "INVTYPE_THROWN" or loc == "INVTYPE_RELIC")))) then
						hasSlot = true
						break
					end
				end
			end
			if hasSlot then
				filtered[#filtered + 1] = sr
			else
				anyMissingFilter = true
			end
		end
		if anyMissingFilter then out = filtered end
	end
	if not S.setRowsCache or S.setRowsCache.sig ~= setSig then
		S.setRowsCache = { sig = setSig, bySlot = {} }
	end
	S.setRowsCache.bySlot[slotKey] = out
	return out
end

function H.getCachedEnchantRows(sig, slotID, engineCtx)
	if not slotID then return {} end
	if S.enchantRowsCache and S.enchantRowsCache.sig == sig and S.enchantRowsCache.bySlot[slotID] then
		return S.enchantRowsCache.bySlot[slotID]
	end
	if not (ns.ArmoryEngine and type(ns.ArmoryEngine.BuildEnchantRows) == "function") then
		return {}
	end
	local ok, erows = pcall(ns.ArmoryEngine.BuildEnchantRows, slotID, engineCtx.school, S.equipped, engineCtx)
	local out = (ok and type(erows) == "table") and erows or {}
	if not S.enchantRowsCache or S.enchantRowsCache.sig ~= sig then
		S.enchantRowsCache = { sig = sig, bySlot = {} }
	end
	S.enchantRowsCache.bySlot[slotID] = out
	return out
end

function H.syncScanStatus(marketState)
	local v = S.view
	if not v then return end
	local st = type(marketState) == "table" and marketState
		or (ns.MarketScan and type(ns.MarketScan.GetState) == "function" and ns.MarketScan.GetState())
		or nil
	local isScanning = (type(st) == "table" and st.active == true)
	if v.scanBtn then
		H.setBtnText(v.scanBtn, isScanning and "Scanning..." or "Scan AH")
		H.styleScanActionButton(v.scanBtn, isScanning, H.getPalette())
	end
	if v.emptyScanBtn then
		H.styleScanActionButton(v.emptyScanBtn, isScanning, H.getPalette())
	end
	local ageText = "Last scan: Never"
	local sum = H.getScanMeta(H.getEconKey())
	if type(sum) == "table" and sum.lastScanAt and sum.lastScanAt > 0 then
		ageText = "Last scan: " .. H.fmtAge(sum.lastScanAt)
	end
	if v.scanAgePill then
		if v.scanAgePill.SetVariant then
			v.scanAgePill:SetVariant("neutral", ageText)
		elseif v.scanAgePill.label and v.scanAgePill.label.SetText then
			v.scanAgePill.label:SetText(ageText)
		end
	end
	if H.isActive() then
		if S.catalogBuilding then
			H.setHostStatus(S.catalogProgressText or "Indexing Armory...")
		elseif isScanning then
			local page = H.safeNum(st and st.page, 0) or 0
			H.setHostStatus(page > 0 and format("Scanning Live AH... page %d", page) or "Scanning Live AH...")
		else
			local mLabel = "Upgrades"
			if S.enchantSlotID ~= nil then
				mLabel = "Enchants & Kits"
			elseif S.mode == "bis" and S.bisSubMode == "sets" then
				mLabel = "Gear Sets"
			else
				for _, m in ipairs(C.MODES) do
					if m.key == S.mode then mLabel = m.label; break end
				end
			end
			H.setHostStatus(format("Armory - %s (%d rows) - %s", mLabel, #(S.displayedRows or {}), ageText))
		end
	end
end

function H.layoutRow2(rightW)
	local v = S.view
	if not (v and v.row2) then return end
	local row2 = v.row2
	local effRightW = H.safeNum(rightW, nil)
		or (v.rightPane and v.rightPane.GetWidth and H.safeNum(v.rightPane:GetWidth(), nil))
		or H.safeNum(S.lastRightW, 748) or 748
	if effRightW < 300 then effRightW = H.safeNum(S.lastRightW, 748) or 748 end

	local inEnch = (S.enchantSlotID ~= nil)
	local inSets = (S.mode == "bis" and S.bisSubMode == "sets" and not inEnch)
	local showGear = (not inEnch and not inSets)
	local showCheap = (S.mode == "cheap" and not inEnch)
	local showBis = (S.mode == "bis" and not inEnch)
	local showWish = (S.mode == "wishlist" and not inEnch)

	local rightCtrl, rightCtrlW = nil, 0
	if showBis then
		rightCtrl = v.bisGroup
		rightCtrlW = (S.bisSubMode == "items") and 164 or 106
	elseif showCheap then
		rightCtrl = v.cheapGroup
		rightCtrlW = 122
	elseif showWish then
		rightCtrl = v.wishlistClearBtn
		rightCtrlW = 92
	end

	-- Single-line width of allSlotsBtn (8+76+5=89) + gearFilterGroup (~553px) + right control
	local need1Line = 642 + (rightCtrlW > 0 and (rightCtrlW + 14) or 8)
	local wrap = showGear and (effRightW < need1Line)
	S.row2Wrapped = wrap

	local row2H = wrap and 58 or C.ROW2_H
	if row2.SetHeight then row2:SetHeight(row2H) end

	if v.allSlotsBtn and v.allSlotsBtn.ClearAllPoints then
		v.allSlotsBtn:ClearAllPoints()
		if wrap then
			v.allSlotsBtn:SetPoint("TOPLEFT", row2, "TOPLEFT", 8, -5)
		else
			v.allSlotsBtn:SetPoint("LEFT", row2, "LEFT", 8, 0)
		end
	end

	if v.gearFilterGroup and v.gearFilterGroup.ClearAllPoints and v.allSlotsBtn then
		v.gearFilterGroup:ClearAllPoints()
		if wrap then
			v.gearFilterGroup:SetPoint("TOPLEFT", row2, "TOPLEFT", 8, -5)
			v.gearFilterGroup:SetPoint("BOTTOMRIGHT", row2, "BOTTOMRIGHT", -8, 4)
			if v.lvLbl and v.lvLbl.ClearAllPoints then
				v.lvLbl:ClearAllPoints()
				v.lvLbl:SetPoint("TOPLEFT", v.gearFilterGroup, "TOPLEFT", 81, -5)
			end
			if v.upgradesCheck and v.upgradesCheck.ClearAllPoints then
				v.upgradesCheck:ClearAllPoints()
				v.upgradesCheck:SetPoint("TOPLEFT", v.gearFilterGroup, "TOPLEFT", 0, -29)
			end
		else
			local rightInset = (rightCtrlW > 0) and -(rightCtrlW + 14) or -8
			v.gearFilterGroup:SetPoint("LEFT", v.allSlotsBtn, "RIGHT", 5, 0)
			v.gearFilterGroup:SetPoint("RIGHT", row2, "RIGHT", rightInset, 0)
			if v.gearFilterGroup.SetHeight then v.gearFilterGroup:SetHeight(C.ROW2_H) end
			if v.lvLbl and v.lvLbl.ClearAllPoints then
				v.lvLbl:ClearAllPoints()
				v.lvLbl:SetPoint("LEFT", v.gearFilterGroup, "LEFT", 0, 0)
			end
			if v.upgradesCheck and v.upgradesCheck.ClearAllPoints and v.sourceBtn then
				v.upgradesCheck:ClearAllPoints()
				v.upgradesCheck:SetPoint("LEFT", v.sourceBtn, "RIGHT", 5, 0)
			end
		end
	end

	local function anchorRightCtrl(ctrl, ctrlW)
		if not (ctrl and ctrl.ClearAllPoints) then return end
		ctrl:ClearAllPoints()
		if wrap then
			-- Band 1 left content ends around x=358; place right control on Band 1 if it fits, else Band 2 bottom-right
			if (358 + ctrlW + 16) <= effRightW then
				ctrl:SetPoint("TOPRIGHT", row2, "TOPRIGHT", -8, -5)
			else
				ctrl:SetPoint("BOTTOMRIGHT", row2, "BOTTOMRIGHT", -8, 5)
			end
		else
			ctrl:SetPoint("RIGHT", row2, "RIGHT", -8, 0)
		end
	end
	if rightCtrl then
		anchorRightCtrl(rightCtrl, rightCtrlW)
	else
		if v.bisGroup and v.bisGroup.ClearAllPoints then
			v.bisGroup:ClearAllPoints()
			v.bisGroup:SetPoint("RIGHT", row2, "RIGHT", -8, 0)
		end
		if v.cheapGroup and v.cheapGroup.ClearAllPoints then
			v.cheapGroup:ClearAllPoints()
			v.cheapGroup:SetPoint("RIGHT", row2, "RIGHT", -8, 0)
		end
		if v.wishlistClearBtn and v.wishlistClearBtn.ClearAllPoints then
			v.wishlistClearBtn:ClearAllPoints()
			v.wishlistClearBtn:SetPoint("RIGHT", row2, "RIGHT", -8, 0)
		end
	end

	local tableTop = -(C.ROW1_H + row2H + 4)
	if S.tableTop ~= tableTop then
		S.tableTop = tableTop
		local t = S.tbl
		if t then
			if t.headerBar and t.headerBar.ClearAllPoints then
				t.headerBar:ClearAllPoints()
				t.headerBar:SetPoint("TOPLEFT", 6, tableTop)
				t.headerBar:SetPoint("TOPRIGHT", -18, tableTop)
			end
			if t.inset and t.inset.ClearAllPoints then
				t.inset:ClearAllPoints()
				t.inset:SetPoint("TOPLEFT", 0, tableTop - 27)
				t.inset:SetPoint("BOTTOMRIGHT", 0, 0)
			end
		end
		H.snapScrollBoxHeight()
	end
end

function H.updateControlsUI()
	local v = S.view
	if not v then return end
	local pal = H.getPalette()

	for key, btn in pairs(v.modeTabs or {}) do
		local active = (S.mode == key and S.enchantSlotID == nil)
		H.setBtnVariant(btn, active and "primary" or "secondary")
		if type(btn.SetVariant) ~= "function" and btn.fs then
			H.setTextColor(btn.fs, active and H.goldInk(pal) or pal.textSecondary)
		end
	end

	local inEnch = (S.enchantSlotID ~= nil)
	local inSets = (S.mode == "bis" and S.bisSubMode == "sets" and not inEnch)
	if v.enchantsQuickBtn then
		H.setBtnVariant(v.enchantsQuickBtn, inEnch and "primary" or "secondary")
	end
	if v.compactEnchBtn then
		H.setBtnVariant(v.compactEnchBtn, inEnch and "primary" or "secondary")
	end

	if v.gearFilterGroup then
		v.gearFilterGroup:SetShown(not inEnch and not inSets)
	end
	if v.enchantBanner then
		v.enchantBanner:SetShown(inEnch)
		if inEnch then
			local sp = C.SLOT_BY_ID[S.enchantSlotID]
			local sName = sp and sp.key or tostring(S.enchantSlotID)
			local sShort = sp and sp.short or sName
			if v.enchantBannerFs then
				v.enchantBannerFs:SetText("Enchants & Kits: " .. sName)
			end
			if v.backToGearBtn then
				H.setBtnText(v.backToGearBtn, "Back to " .. sShort .. " Gear")
			end
		end
	end

	if v.allSlotsBtn then
		if inEnch then
			local sp = C.SLOT_BY_ID[S.enchantSlotID]
			H.setBtnText(v.allSlotsBtn, "Ench: " .. (sp and sp.short or tostring(S.enchantSlotID)) .. " x")
		elseif S.selectedSlotID then
			local sp = C.SLOT_BY_ID[S.selectedSlotID]
			H.setBtnText(v.allSlotsBtn, "Slot: " .. (sp and sp.short or tostring(S.selectedSlotID)) .. " x")
		else
			H.setBtnText(v.allSlotsBtn, "All Slots v")
		end
	end

	local playerLv = H.getPlayerLevel()
	local isMyLvl = (S.minLv == 1 and S.maxLv == playerLv)
	local isAllLvl = (S.minLv == nil and S.maxLv == nil)
	H.stylePresetButton(v.myLvlBtn, isMyLvl, pal)
	H.stylePresetButton(v.allLvlBtn, isAllLvl, pal)

	if v.sourceBtn then
		local sLbl = "All"
		for _, opt in ipairs(C.SOURCES) do
			if opt.key == S.source then sLbl = opt.short; break end
		end
		H.setBtnText(v.sourceBtn, "Src: " .. sLbl .. " v")
	end

	if v.upgradesCheck and v.upgradesCheck.SetChecked then
		v.upgradesCheck:SetChecked(S.upgradesOnly == true)
	end
	if v.includeEnchantsCheck and v.includeEnchantsCheck.SetChecked then
		v.includeEnchantsCheck:SetChecked(S.includeEnchants ~= false)
	end
	if v.wearScopeBtn then
		local wLbl = "Able"
		for _, opt in ipairs(C.WEAR_SCOPES) do
			if opt.key == S.wearScope then wLbl = opt.short; break end
		end
		H.setBtnText(v.wearScopeBtn, "Wear: " .. wLbl)
	end

	local showCheap = (S.mode == "cheap" and not inEnch)
	local showBis = (S.mode == "bis" and not inEnch)
	local showWish = (S.mode == "wishlist" and not inEnch)
	if v.cheapGroup then v.cheapGroup:SetShown(showCheap) end
	if v.bisGroup then
		v.bisGroup:SetShown(showBis)
		v.bisGroup:SetWidth((S.bisSubMode == "items") and 164 or 106)
	end
	if v.bisWeightBtn then
		v.bisWeightBtn:SetShown(showBis and S.bisSubMode == "items")
		H.setBtnText(v.bisWeightBtn, S.bisWeightMode == "pure" and "Pure SP" or "Rating")
		H.setBtnVariant(v.bisWeightBtn, "secondary")
	end
	if v.wishlistClearBtn then
		v.wishlistClearBtn:SetShown(showWish)
		if not showWish and S.confirmClearWishlist then
			S.confirmClearWishlist = false
		end
		H.setBtnText(v.wishlistClearBtn, S.confirmClearWishlist and "Confirm?" or "Clear Wishlist")
		H.setBtnVariant(v.wishlistClearBtn, S.confirmClearWishlist and "primary" or "secondary")
	end
	if v.cheapUnitBtn then
		H.setBtnText(v.cheapUnitBtn, S.cheapUnit == "gold" and "Gold" or "Silver")
	end
	if v.bisItemsBtn then
		H.setBtnVariant(v.bisItemsBtn, S.bisSubMode == "items" and "primary" or "secondary")
	end
	if v.bisSetsBtn then
		H.setBtnVariant(v.bisSetsBtn, S.bisSubMode == "sets" and "primary" or "secondary")
	end
	H.layoutRow2(S.lastRightW)
	H.syncScanStatus()
end

function H.updateEmptyText(pricedCount, search)
	local fs = S.tbl and S.tbl.emptyFs
	if not (fs and fs.SetText) then return end
	local v = S.view
	local showEmptyScan = false
	if S.catalogBuilding then
		fs:SetText(S.catalogProgressText or "Indexing Armory...")
	elseif S.enchantSlotID ~= nil then
		fs:SetText((search and search ~= "") and "No Enchants or Kits match your search." or "No permanent Enchants or Armor Kits found for this slot.")
	elseif S.mode == "bis" and S.bisSubMode == "sets" then
		fs:SetText("No Forever Gear Sets match your current search.")
	elseif S.mode == "cheap" then
		fs:SetText("No Auction House items found under your Max Price cap. Run Scan AH or raise Max Price.")
	elseif S.mode == "wishlist" then
		fs:SetText("Your Armory Wishlist is empty. Click the star on any item, enchant, or set to track it here.")
	elseif S.mode == "bis" then
		fs:SetText("No BiS items match your current filters. Try clearing slot or level filters.")
	else
		if (pricedCount or 0) == 0 and #(S.displayedRows or {}) == 0 then
			fs:SetText("No Auction House equipment prices scanned yet. Open the Auction House to scan for upgrades.")
			showEmptyScan = true
		else
			fs:SetText("No gear upgrades match your current filters. Click Scan AH at the Auction House or clear filters.")
		end
	end
	if v and v.emptyScanBtn then
		v.emptyScanBtn:SetShown(showEmptyScan)
	end
end

function H.sortLocalRows(rows, colKey, asc)
	local out = {}
	local n = #(rows or {})
	for i = 1, n do out[i] = rows[i] end
	if n <= 1 then return out end

	local vals = {}
	local isNum = {}
	for i = 1, n do
		local r = out[i]
		local v
		if colKey == "substatsText" then
			v = H.resolveSubstatsText(r)
		elseif colKey == "otherSchoolsText" then
			v = H.resolveOtherSchoolsText(r)
		elseif colKey == "slotLabel" or colKey == "slot" then
			v = H.slotLabelForRow(r)
		elseif colKey == "setName" or colKey == "set" then
			v = r.setName
			if (not v or v == "") and (H.safeNum(r.setID, 0) or 0) > 0 and (H.safeNum(r.itemID, 0) or 0) > 0
				and ns.ArmoryData and type(ns.ArmoryData.GetSetForItem) == "function" then
				local ok, sr = pcall(ns.ArmoryData.GetSetForItem, floor(r.itemID))
				if ok and type(sr) == "table" then v = sr.name end
			end
		elseif colKey == "favorCost" then
			local fc = H.safeNum(r.favorCost, 0) or 0
			v = (fc > 0) and fc or nil
		else
			v = r[colKey]
		end
		if v == "" then v = nil end
		if type(v) == "number" then
			if v == v and v ~= math.huge and v ~= -math.huge then
				vals[r] = v
				isNum[r] = true
			end
		elseif v ~= nil then
			local sl = tostring(v):lower()
			if sl ~= "" then
				vals[r] = sl
			end
		end
	end

	tsort(out, function(a, b)
		local av, bv = vals[a], vals[b]
		if av ~= bv then
			if av == nil then return false end
			if bv == nil then return true end
			if isNum[a] and isNum[b] then
				if asc then return av < bv else return av > bv end
			end
			local sa, sb = tostring(av), tostring(bv)
			if sa ~= sb then
				if asc then return sa < sb else return sa > sb end
			end
		end
		if colKey == "wornCount" then
			local pa, pb = H.safeNum(a.totalPower, 0) or 0, H.safeNum(b.totalPower, 0) or 0
			if pa ~= pb then return pa > pb end
		end
		local na = (type(a._nameLower) == "string" and a._nameLower) or tostring(a.name or ""):lower()
		local nb = (type(b._nameLower) == "string" and b._nameLower) or tostring(b.name or ""):lower()
		if na ~= nb then return na < nb end
		local ia, ib = H.safeNum(a.itemID, 0) or 0, H.safeNum(b.itemID, 0) or 0
		if ia ~= ib then return ia < ib end
		return tostring(a.key or "") < tostring(b.key or "")
	end)
	return out
end

function H.rowMatchesNeedle(r, needle)
	if not needle or needle == "" then return true end
	if tostring(r.name or ""):lower():find(needle, 1, true) then return true end
	if tostring(r.slotLabel or ""):lower():find(needle, 1, true) then return true end
	if tostring(r.text or ""):lower():find(needle, 1, true) then return true end
	if tostring(H.resolveSubstatsText(r)):lower():find(needle, 1, true) then return true end
	if tostring(r.bonusesText or ""):lower():find(needle, 1, true) then return true end
	if type(r.pieces) == "table" then
		for _, p in ipairs(r.pieces) do
			if tostring(p.name or ""):lower():find(needle, 1, true) then return true end
		end
	end
	return false
end

function H.collectWishlistedExtras(rows, engineCtx, search, sig, wl)
	if type(wl) ~= "table" then return rows end

	local wantSets, wantEnchs = false, false
	for k, val in pairs(wl) do
		if val == true and type(k) == "string" then
			if k:sub(1, 4) == "set:" then wantSets = true end
			if k:sub(1, 5) == "ench:" then wantEnchs = true end
		end
	end
	if not wantSets and not wantEnchs then return rows end

	local seen = {}
	local out = {}
	for _, r in ipairs(rows or {}) do
		out[#out + 1] = r
		if r.key then seen[r.key] = true end
	end
	local needle = (type(search) == "string" and search ~= "") and search:lower() or nil
	local playerLv = H.getPlayerLevel()

	if wantSets then
		local srows = H.getCachedSetRows(sig, engineCtx)
		for _, sr in ipairs(srows) do
			if sr.key and wl[sr.key] and not seen[sr.key] then
				local pass = H.rowMatchesNeedle(sr, needle)
				if pass and S.source ~= "all" and S.source ~= "drop" then
					pass = false
				end
				if pass and S.upgradesOnly and (H.safeNum(sr.totalPower, 0) or 0) <= 0 then
					pass = false
				end
				if pass then
					seen[sr.key] = true
					out[#out + 1] = sr
				end
			end
		end
	end

	if wantEnchs then
		for _, spec in ipairs(C.ENCHANTABLE_SLOTS) do
			if S.selectedSlotID == nil or S.selectedSlotID == spec.id then
				local erows = H.getCachedEnchantRows(sig, spec.id, engineCtx)
				for _, er in ipairs(erows) do
					if er.key and wl[er.key] and not seen[er.key] then
						local pass = H.rowMatchesNeedle(er, needle)
						if pass and (S.minLv or S.maxLv) then
							local rl = (H.safeNum(er.reqLv, 0) or 0)
							if rl <= 0 then rl = 1 end
							if S.minLv and rl < S.minLv then pass = false end
							if S.maxLv and rl > S.maxLv then pass = false end
						end
						if pass and S.source ~= "all" then
							local k = er.kind
							if S.source == "ah" and (H.safeNum(er.ahPrice, nil) == nil) then pass = false
							elseif S.source == "crafted" and k ~= "enchant" and k ~= "kit" then pass = false
							elseif S.source == "favor" and k ~= "favor" and er.source ~= "camp" then pass = false
							elseif S.source == "drop" and k == "enchant" then pass = false
							end
						end
						if pass and S.upgradesOnly and (H.safeNum(er.delta, 0) or 0) <= 0 then
							pass = false
						end
						if pass and S.wearScope ~= "all" and er.allowClass and ns.ArmoryEngine and type(ns.ArmoryEngine.IsClassAble) == "function" then
							local okC, able = pcall(ns.ArmoryEngine.IsClassAble, er, engineCtx.playerClass, spec.id)
							if okC and able == false then pass = false end
						end
						if pass and S.wearScope == "now" and (H.safeNum(er.reqLv, 0) or 0) > playerLv then
							pass = false
						end
						if pass then
							seen[er.key] = true
							out[#out + 1] = er
						end
					end
				end
			end
		end
	end
	return out
end

function H.resolveOwnedItemIDs(engineCtx)
	local out = nil
	local function markID(rawID, rawQty)
		if not H.readable(rawID) or not H.readable(rawQty) then return end
		local id = H.safeNum(rawID, nil)
		if not id or id <= 0 then return end
		if rawQty ~= true then
			local q = H.safeNum(rawQty, 0) or 0
			if q <= 0 then return end
		end
		if not out then out = {} end
		out[floor(id)] = true
	end
	local function addIDMap(tbl)
		if not H.readable(tbl) or type(tbl) ~= "table" then return end
		for k, v in pairs(tbl) do
			markID(k, v)
		end
	end

	-- 1. Explicit ownedItemIDs injected via context
	local ctxOwned = (S.latest and type(S.latest.ownedItemIDs) == "table" and S.latest.ownedItemIDs)
		or (S.host and type(S.host.ownedItemIDs) == "table" and S.host.ownedItemIDs)
		or nil
	if ctxOwned then
		addIDMap(ctxOwned)
	end

	-- 2. Host GetOwnedCountsByID (cached current-char bags/bank/mail)
	local api = _G.MerchantMasterAPI
	if H.readable(api) and type(api) == "table" and type(api.GetOwnedCountsByID) == "function" then
		local ok, byID = pcall(api.GetOwnedCountsByID, { includeAlts = false })
		if ok and H.readable(byID) and type(byID) == "table" then
			addIDMap(byID)
		end
	end

	-- 3. Analytics.Inventory snapshot for current character (bags, bank, mail, gear, bound)
	local an = ns.Analytics
	local charKey = (type(engineCtx) == "table" and type(engineCtx.charKey) == "string" and engineCtx.charKey ~= "" and engineCtx.charKey)
		or H.getCharKey()
	local econKey = (type(engineCtx) == "table" and type(engineCtx.econKey) == "string" and engineCtx.econKey ~= "" and engineCtx.econKey)
		or H.getEconKey()
	local usedDirectInv = false
	local ledgerRoot = (type(an) == "table" and type(an.Store) == "table" and type(an.Store.db) == "table" and an.Store.db)
		or (H.readable(_G.MerchantMasterLedgerDB) and type(_G.MerchantMasterLedgerDB) == "table" and _G.MerchantMasterLedgerDB)
		or nil
	if type(ledgerRoot) == "table" and type(ledgerRoot.inventory) == "table" and type(charKey) == "string" and charKey ~= "" then
		local inv = ledgerRoot.inventory[charKey]
		if H.readable(inv) and type(inv) == "table" then
			usedDirectInv = true
			addIDMap(inv.bags)
			addIDMap(inv.bank)
			addIDMap(inv.mail)
			addIDMap(inv.gear)
			addIDMap(inv.boundBags)
			addIDMap(inv.boundBank)
		end
	end
	if not usedDirectInv and type(an) == "table" and type(an.Inventory) == "table" and type(an.Inventory.GetAllItems) == "function" and type(charKey) == "string" and charKey ~= "" then
		local okInv, items = pcall(an.Inventory.GetAllItems, { char = charKey, econ = econKey, includeOffline = false })
		if okInv and H.readable(items) and type(items) == "table" then
			for i = 1, #items do
				local entry = items[i]
				if type(entry) == "table" and entry.itemID and (H.safeNum(entry.total, 0) or 0) > 0 then
					markID(entry.itemID, entry.total)
				end
			end
		end
	end

	-- 4. Context getOwnedCounts fallback (supports numeric itemID keys or name->qty maps)
	local getOwnedFn = (S.latest and type(S.latest.getOwnedCounts) == "function" and S.latest.getOwnedCounts)
		or (S.host and type(S.host.getOwnedCounts) == "function" and S.host.getOwnedCounts)
		or nil
	if getOwnedFn then
		local okC, rawCounts = pcall(getOwnedFn, { includeAlts = false })
		if okC and H.readable(rawCounts) and type(rawCounts) == "table" then
			local byName = (type(ns.ITEM_IDS_BY_NAME) == "table") and ns.ITEM_IDS_BY_NAME or nil
			local lookupFn = (type(ns.LookupItemID) == "function") and ns.LookupItemID or nil
			for k, qty in pairs(rawCounts) do
				if H.readable(k) and H.readable(qty) then
					local q = (qty == true) and 1 or (H.safeNum(qty, 0) or 0)
					if q > 0 then
						local numK = H.safeNum(k, nil)
						if numK and numK > 0 then
							markID(numK, q)
						elseif type(k) == "string" and k ~= "" then
							local id = (byName and byName[k]) or (lookupFn and lookupFn(k)) or nil
							if id then markID(id, q) end
						end
					end
				end
			end
		end
	end

	return out
end

function H.applyFiltersAndRender()
	local v = S.view
	local t = S.tbl
	if not (v and t) then return end

	if S.equipDirty and S.catalogResult then
		H.flushEquipDirty()
	end
	if S.wearContextDirty then
		S.wearContextDirty = false
	end

	local sig, baseSig, reqScope = H.computeCatalogSig()
	local engineCtx = H.makeEngineCtx(reqScope)
	if S.catalogResult and S.catalogSig == sig then
		if S.catalogBuilding then
			H.cancelCatalogBuild()
		end
	else
		H.startCatalogBuild(sig, engineCtx, baseSig, reqScope)
		if S.catalogBuilding and not (S.catalogResult and S.catalogSig == sig) then
			local hasPriorRows = (type(S.catalogResult) == "table" and type(S.catalogResult.rows) == "table" and #S.catalogResult.rows > 0)
				and (type(S.displayedRows) == "table" and #S.displayedRows > 0)
			if not hasPriorRows then
				S.displayedRows = {}
				H.updateEmptyText(0, "")
				if type(t.setRows) == "function" then t.setRows({}) end
			end
			if S.paperDollDirty then
				H.updatePaperDoll()
			else
				H.updateSlotSelectionRings()
			end
			H.updateControlsUI()
			H.updateTableHeaders()
			return
		end
	end

	local cat = S.catalogResult or { rows = {}, equipped = S.equipped, summary = {} }
	local sortCol, sortAsc = H.resolveSort()
	local search = (S.latest and type(S.latest.search) == "string" and S.latest.search) or ""
	local rows = {}
	local wl = H.ensureWishSet(engineCtx.charKey)

	if S.enchantSlotID ~= nil then
		rows = H.getCachedEnchantRows(sig, S.enchantSlotID, engineCtx)
		if search ~= "" then
			local needle = search:lower()
			local filt = {}
			for _, r in ipairs(rows) do
				if H.rowMatchesNeedle(r, needle) then filt[#filt + 1] = r end
			end
			rows = filt
		end
		rows = H.sortLocalRows(rows, sortCol, sortAsc)
	elseif S.mode == "bis" and S.bisSubMode == "sets" then
		rows = H.getCachedSetRows(sig, engineCtx)
		if search ~= "" then
			local needle = search:lower()
			local filt = {}
			for _, r in ipairs(rows) do
				if H.rowMatchesNeedle(r, needle) then filt[#filt + 1] = r end
			end
			rows = filt
		end
		rows = H.sortLocalRows(rows, sortCol, sortAsc)
	else
		local ownedIDs = nil
		if S.wearScope == "now" then
			ownedIDs = H.resolveOwnedItemIDs(engineCtx)
		end
		local filterOpts = {
			mode = S.mode,
			school = engineCtx.school,
			schoolKey = engineCtx.school,
			bisWeightMode = S.bisWeightMode,
			slot = S.selectedSlotID,
			minLv = S.minLv,
			maxLv = S.maxLv,
			source = S.source,
			cheapMaxCopper = H.getCheapMaxCopper(),
			upgradesOnly = S.upgradesOnly,
			includeEnchants = (S.includeEnchants ~= false),
			equipped = cat.equipped or S.equipped,
			ownedItemIDs = ownedIDs,
			wearScope = S.wearScope,
			equipDeltaEpoch = cat.equipDeltaEpoch,
			search = search,
			wishlist = wl,
			charKey = engineCtx.charKey,
			playerLevel = engineCtx.playerLevel,
			playerClass = engineCtx.playerClass,
		}
		local sortOpts = { col = sortCol, asc = sortAsc }
		if ns.ArmoryEngine and type(ns.ArmoryEngine.FilterAndSort) == "function" then
			local ok, frows = pcall(ns.ArmoryEngine.FilterAndSort, cat.rows or {}, filterOpts, sortOpts)
			if ok and type(frows) == "table" then rows = frows end
		else
			rows = H.sortLocalRows(cat.rows or {}, sortCol, sortAsc)
		end
		if S.mode == "wishlist" then
			local beforeLen = #rows
			rows = H.collectWishlistedExtras(rows, engineCtx, search, sig, wl)
			if #rows ~= beforeLen then
				rows = H.sortLocalRows(rows, sortCol, sortAsc)
			end
		end
	end

	local pricedCount = 0
	if cat.summary and type(cat.summary.pricedCount) == "number" then
		pricedCount = cat.summary.pricedCount
	else
		for _, r in ipairs(cat.rows or {}) do
			if (H.safeNum(r.ahPrice, 0) or 0) > 0 then
				pricedCount = pricedCount + 1
				break
			end
		end
	end

	S.displayedRows = rows
	local reqCount = 0
	for i = 1, min(25, #rows) do
		if reqCount >= 20 then break end
		local dr = rows[i]
		if dr and dr._needsLiveStats == true and dr.itemID then
			if H.requestItemHydration(dr.itemID) then
				reqCount = reqCount + 1
			end
		end
	end
	H.updateEmptyText(pricedCount, search)
	if type(t.setRows) == "function" then
		t.setRows(rows)
	end
	if S.paperDollDirty then
		H.updatePaperDoll()
	else
		H.updateSlotSelectionRings()
	end
	H.updateControlsUI()
	H.updateTableHeaders()
end

---------------------------------------------------------------------------------------------------
-- UI Builders: Paper-Doll Left Pane, Compact Strip, Right Workspace
---------------------------------------------------------------------------------------------------

function H.createSlotButton(parent, spec, size, isCompact)
	local T = H.getTheme()
	local btn = _G.CreateFrame("Button", nil, parent)
	btn:SetSize(size, size)
	btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")

	local slotBg = btn:CreateTexture(nil, "BORDER", nil, -1)
	if isCompact then
		slotBg:SetAllPoints(btn)
	else
		slotBg:SetPoint("TOPLEFT", btn, "TOPLEFT", -2, 2)
		slotBg:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 2, -2)
	end
	slotBg:SetTexture(ARMORY_ROOT .. "wardrobe_slot")
	if slotBg.SetTexCoord then slotBg:SetTexCoord(0, 1, 0, 1) end
	if slotBg.SetVertexColor then slotBg:SetVertexColor(1, 1, 1, 1) end
	btn.slotBg = slotBg

	local icon = btn:CreateTexture(nil, "ARTWORK", nil, 0)
	icon:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1)
	icon:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 1)
	if icon.SetTexCoord then icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
	icon:SetTexture(spec.icon)
	if icon.SetDesaturated then icon:SetDesaturated(true) end
	if icon.SetVertexColor then icon:SetVertexColor(0.44, 0.38, 0.32, 0.78) end
	btn.icon = icon

	local qBorder = btn:CreateTexture(nil, "OVERLAY", nil, 1)
	qBorder:SetAllPoints(btn)
	qBorder:SetTexture(ARMORY_ROOT .. "slot_border")
	if qBorder.SetVertexColor then
		local ec = C.SLOT_EMPTY_BORDER
		qBorder:SetVertexColor(ec[1], ec[2], ec[3], ec[4])
	end
	btn.qualityBorder = qBorder

	local ring = btn:CreateTexture(nil, "OVERLAY", nil, 3)
	ring:SetPoint("TOPLEFT", btn, "TOPLEFT", -1, 1)
	ring:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 1, -1)
	ring:SetTexture(ARMORY_ROOT .. "slot_border")
	if ring.SetVertexColor then
		ring:SetVertexColor(0.20, 0.62, 1.0, 0.98)
	end
	ring.SetColor = function(self, r, g, b, a)
		if self.SetVertexColor then
			self:SetVertexColor(r or 1, g or 1, b or 1, a or 1)
		end
	end
	ring:SetShown(false)
	btn.selRing = ring

	if isCompact and spec.enchantable then
		local dot = btn:CreateTexture(nil, "OVERLAY", nil, 4)
		dot:SetSize(6, 6)
		dot:SetPoint("TOPRIGHT", btn, "TOPRIGHT", -2, -2)
		if T and T.ASSETS and T.ASSETS.circle_fill then
			dot:SetTexture(T.ASSETS.circle_fill)
		else
			dot:SetColorTexture(0.22, 0.82, 0.42, 1)
		end
		dot:Hide()
		btn.enchDot = dot
	elseif not isCompact then
		local pwrBadge = _G.CreateFrame("Frame", nil, btn)
		pwrBadge:SetSize(22, 12)
		pwrBadge:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -2, 2)
		if btn.GetFrameLevel and pwrBadge.SetFrameLevel then
			pwrBadge:SetFrameLevel((btn:GetFrameLevel() or 2) + 2)
		end
		if pwrBadge.EnableMouse then pwrBadge:EnableMouse(false) end
		if T and type(T.RoundRect) == "function" and T.ASSETS and T.ASSETS.glass_r8_fill then
			btn.pwrBg = T.RoundRect(pwrBadge, pwrBadge, "BACKGROUND", 0, 4, 0, 0.06, 0.04, 0.03, 0.88, T.ASSETS.glass_r8_fill)
		else
			local pbg = pwrBadge:CreateTexture(nil, "BACKGROUND", nil, 0)
			pbg:SetAllPoints(pwrBadge)
			pbg:SetColorTexture(0.06, 0.04, 0.03, 0.88)
			btn.pwrBg = pbg
		end
		local pwrFs = H.makeFS(pwrBadge, 9, "semibold", "CENTER", "OUTLINE")
		pwrFs:SetPoint("CENTER", pwrBadge, "CENTER", 0, 0)
		pwrBadge:Hide()
		btn.pwrBadge = pwrBadge
		btn.pwrFs = pwrFs
	end

	btn._slotSpec = spec
	btn:SetScript("OnClick", function(self, button)
		if not H.readable(button) then return end
		if button == "RightButton" then
			A.ResetPreview()
			return
		end
		if button == "LeftButton" and H.isShiftDown() then
			local info = self._slotInfo
			local wornLink = info and info.link
			if (not wornLink or wornLink == "") and type(_G.GetInventoryItemLink) == "function" then
				local ok, l = pcall(_G.GetInventoryItemLink, "player", spec.id)
				if ok and H.readable(l) and type(l) == "string" and l ~= "" then wornLink = l end
			end
			if wornLink and wornLink ~= "" then
				local full = H.buildClickableHyperlink(wornLink, info and info.name, info and info.quality, info and info.itemID)
				H.insertChatLink(full)
			end
			return
		end
		if spec.isCosmetic then return end
		A.SelectSlot(spec.id)
	end)
	btn:SetScript("OnEnter", function(self) H.showSlotTooltip(self, spec) end)
	btn:SetScript("OnLeave", H.hideTooltip)
	return btn
end

function H.createEnchantBadge(parent, slotBtn, spec, anchorSide)
	local T = H.getTheme()
	local eb = _G.CreateFrame("Button", nil, parent)
	eb:SetSize(C.ENCHANT_BTN_SIZE, C.ENCHANT_BTN_SIZE)
	eb:RegisterForClicks("LeftButtonUp")
	if anchorSide == "RIGHT" then
		eb:SetPoint("LEFT", slotBtn, "RIGHT", 3, 0)
	elseif anchorSide == "LEFT" then
		eb:SetPoint("RIGHT", slotBtn, "LEFT", -3, 0)
	else
		eb:SetPoint("BOTTOM", slotBtn, "TOP", 0, 3)
	end
	if slotBtn.GetFrameLevel and eb.SetFrameLevel then
		eb:SetFrameLevel((slotBtn:GetFrameLevel() or 2) + 2)
	end
	local bg = eb:CreateTexture(nil, "BACKGROUND", nil, 0)
	bg:SetSize(C.ENCHANT_BTN_SIZE - 2, C.ENCHANT_BTN_SIZE - 2)
	bg:SetPoint("CENTER", eb, "CENTER", 0, 0)
	if T and T.ASSETS and T.ASSETS.circle_fill then
		bg:SetTexture(T.ASSETS.circle_fill)
		if bg.SetVertexColor then bg:SetVertexColor(C.ENCHANT_IDLE_BG[1], C.ENCHANT_IDLE_BG[2], C.ENCHANT_IDLE_BG[3], C.ENCHANT_IDLE_BG[4]) end
	else
		bg:SetColorTexture(C.ENCHANT_IDLE_BG[1], C.ENCHANT_IDLE_BG[2], C.ENCHANT_IDLE_BG[3], C.ENCHANT_IDLE_BG[4])
	end
	eb.bg = bg

	local ring = eb:CreateTexture(nil, "OVERLAY", nil, 1)
	ring:SetAllPoints(eb)
	ring:SetTexture(ARMORY_ROOT .. "enchant_socket")
	if ring.SetVertexColor then ring:SetVertexColor(C.ENCHANT_IDLE_RING[1], C.ENCHANT_IDLE_RING[2], C.ENCHANT_IDLE_RING[3], C.ENCHANT_IDLE_RING[4]) end
	eb.ring = ring

	local hov = eb:CreateTexture(nil, "HIGHLIGHT", nil, 0)
	hov:SetSize(C.ENCHANT_BTN_SIZE - 2, C.ENCHANT_BTN_SIZE - 2)
	hov:SetPoint("CENTER", eb, "CENTER", 0, 0)
	if T and T.ASSETS and T.ASSETS.circle_fill then
		hov:SetTexture(T.ASSETS.circle_fill)
		if hov.SetVertexColor then hov:SetVertexColor(1.0, 0.88, 0.58, 0.16) end
	else
		hov:SetColorTexture(1.0, 0.88, 0.58, 0.16)
	end
	eb.hoverTex = hov

	eb.fs = H.makeFS(eb, 9, "semibold", "CENTER")
	eb.fs:SetAllPoints()
	eb.fs:SetText("+")
	H.setTextColor(eb.fs, C.ENCHANT_IDLE_TEXT)
	eb._slotID = spec.id
	eb:SetScript("OnClick", function()
		A.SelectEnchantSlot(spec.id)
	end)
	eb:SetScript("OnEnter", function(self)
		local gt = _G.GameTooltip
		if not (gt and gt.SetOwner) then return end
		gt:SetOwner(self, "ANCHOR_RIGHT")
		gt:AddLine("Enchants & Kits: " .. spec.key, 1, 0.84, 0.25)
		local info = self._wornInfo
		if info and (H.safeNum(info.enchantID, 0) or 0) > 0 then
			local ename = (type(info.enchantName) == "string" and info.enchantName ~= "") and info.enchantName or ("Enchant #" .. tostring(floor(info.enchantID)))
			gt:AddLine("Equipped: " .. ename, 0.25, 0.92, 0.45, true)
		else
			gt:AddLine("No permanent enchant detected on this slot.", 0.72, 0.74, 0.78, true)
		end
		gt:AddLine("Click to browse permanent Enchants and Armor Kits for " .. spec.key .. ".", 0.92, 0.94, 0.98, true)
		H.liftAndShowTooltip()
	end)
	eb:SetScript("OnLeave", H.hideTooltip)
	eb:SetScript("OnHide", H.hideTooltip)
	return eb
end

function H.createStatTile(parent, def)
	local T = H.getTheme()
	local tile = _G.CreateFrame("Button", nil, parent)
	tile:SetSize(151, 46)
	if tile.EnableMouse then tile:EnableMouse(true) end

	local hoverPlate, hoverStroke
	if T and type(T.RoundRect) == "function" and T.ASSETS and T.ASSETS.glass_r8_fill then
		hoverPlate = T.RoundRect(tile, tile, "BACKGROUND", 0, 8, 0,
			C.WARDROBE_TILE_HOVER[1], C.WARDROBE_TILE_HOVER[2], C.WARDROBE_TILE_HOVER[3], C.WARDROBE_TILE_HOVER[4],
			T.ASSETS.glass_r8_fill)
		if hoverPlate and hoverPlate.SetShown then hoverPlate:SetShown(false) end
		if T.ASSETS.glass_r8_stroke then
			hoverStroke = T.RoundRect(tile, tile, "BORDER", 0, 8, 0,
				C.WARDROBE_TILE_STROKE[1], C.WARDROBE_TILE_STROKE[2], C.WARDROBE_TILE_STROKE[3], C.WARDROBE_TILE_STROKE[4],
				T.ASSETS.glass_r8_stroke)
			if hoverStroke and hoverStroke.SetShown then hoverStroke:SetShown(false) end
		end
	else
		hoverPlate = tile:CreateTexture(nil, "BACKGROUND", nil, 0)
		hoverPlate:SetAllPoints(tile)
		hoverPlate:SetColorTexture(C.WARDROBE_TILE_HOVER[1], C.WARDROBE_TILE_HOVER[2], C.WARDROBE_TILE_HOVER[3], C.WARDROBE_TILE_HOVER[4])
		hoverPlate:Hide()
	end
	tile.hoverPlate = hoverPlate
	tile.hoverStroke = hoverStroke
	tile.hoverBg = hoverPlate

	local frameTex = tile:CreateTexture(nil, "ARTWORK", nil, 0)
	frameTex:SetSize(38, 38)
	frameTex:SetPoint("LEFT", tile, "LEFT", 2, 0)
	frameTex:SetTexture(ARMORY_ROOT .. "stat_frame")
	if frameTex.SetVertexColor then
		local r, g, b = H.extractRGB(def.color, { 1, 1, 1 })
		frameTex:SetVertexColor(r, g, b, 1)
	end
	tile.frameTex = frameTex

	local glyphTex = tile:CreateTexture(nil, "ARTWORK", nil, 1)
	glyphTex:SetSize(24, 24)
	glyphTex:SetPoint("CENTER", frameTex, "CENTER", 0, 0)
	glyphTex:SetTexture(H.resolveArmoryIconPath(def.iconName, "stat_heart"))
	if glyphTex.SetVertexColor then
		local r, g, b = H.extractRGB(def.color, { 1, 1, 1 })
		glyphTex:SetVertexColor(r, g, b, 1)
	end
	tile.glyphTex = glyphTex

	local isTwoLine = (def.label:find(" ", 1, true) ~= nil and #def.label > 10)

	local valFs = H.makeFS(tile, 14, "semibold", "LEFT")
	valFs:SetText("0")
	valFs:SetTextColor(C.WARDROBE_TILE_VAL[1], C.WARDROBE_TILE_VAL[2], C.WARDROBE_TILE_VAL[3], C.WARDROBE_TILE_VAL[4])
	tile.valFs = valFs

	local lblFs = H.makeFS(tile, 10, "semibold", "LEFT")
	lblFs:SetWordWrap(true)
	if lblFs.SetMaxLines then lblFs:SetMaxLines(2) end
	if lblFs.SetJustifyV then lblFs:SetJustifyV("TOP") end
	lblFs:SetText(def.label)
	lblFs:SetTextColor(1, 1, 1, 1)
	tile.lblFs = lblFs
	H.layoutStatTileText(tile, isTwoLine, false)

	tile._statKey = def.key
	tile:SetScript("OnEnter", function(self)
		if self.hoverPlate then
			if self.hoverPlate.SetShown then self.hoverPlate:SetShown(true) elseif self.hoverPlate.Show then self.hoverPlate:Show() end
		end
		if self.hoverStroke then
			if self.hoverStroke.SetShown then self.hoverStroke:SetShown(true) elseif self.hoverStroke.Show then self.hoverStroke:Show() end
		end
		H.showStatTileTooltip(self)
	end)
	tile:SetScript("OnLeave", function(self)
		if self.hoverPlate then
			if self.hoverPlate.SetShown then self.hoverPlate:SetShown(false) elseif self.hoverPlate.Hide then self.hoverPlate:Hide() end
		end
		if self.hoverStroke then
			if self.hoverStroke.SetShown then self.hoverStroke:SetShown(false) elseif self.hoverStroke.Hide then self.hoverStroke:Hide() end
		end
		H.hideTooltip()
	end)
	return tile
end

function H.layoutLeftPane(paneH)
	local v = S.view
	if not (v and v.leftPane and v.modelStage and v.weaponPanel and v.statsPanel) then return end
	local h = H.safeNum(paneH, nil)
	if not h or h <= 0 then
		h = (v.leftPane.GetHeight and H.safeNum(v.leftPane:GetHeight(), 0)) or 0
	end
	if not h or h <= 0 then
		h = (v.GetHeight and H.safeNum(v:GetHeight(), 0)) or 0
	end
	if not h or h <= 0 then h = 620 end

	local headerH = 62
	local bodyH = max(420, h - headerH - 8)
	local isTight = (bodyH < 524)
	local isUltraTight = (bodyH < 485)
	S.leftPaneTight = isTight
	local tileH = isTight and 30 or 34
	local colGap = 8
	local rowGap = isTight and 2 or 3
	local statsPadTop = isTight and 19 or 20
	local combatH = isTight and 19 or 21
	local combatPadBot = isTight and 4 or 5
	local weaponH = isTight and 40 or 46
	local divY = 3
	local statsH, stageH
	if isUltraTight then
		weaponH = 38
		combatH = 18
		combatPadBot = 3
		statsPadTop = 15
		rowGap = 2
		stageH = max(262, bodyH - weaponH - 150)
		local availStatsH = max(148, bodyH - stageH - weaponH)
		tileH = max(26, floor((availStatsH - statsPadTop - (3 * rowGap) - 3 - combatH - combatPadBot) / 4))
		statsH = availStatsH
	else
		statsH = statsPadTop + (4 * tileH) + (3 * rowGap) + 4 + combatH + combatPadBot
		stageH = max(276, bodyH - statsH - weaponH)
	end

	local stage = v.modelStage
	stage:ClearAllPoints()
	stage:SetPoint("TOPLEFT", v.leftPane, "TOPLEFT", 4, -(4 + headerH))
	stage:SetPoint("TOPRIGHT", v.leftPane, "TOPRIGHT", -4, -(4 + headerH))
	stage:SetHeight(stageH)

	local innerW = C.LEFT_PANE_W - 8
	local slotGap, colSpan, topPad
	if isUltraTight then
		slotGap = max(0, min(10, floor((stageH - 6 - 8 * C.SLOT_SIZE) / 7)))
		colSpan = 8 * C.SLOT_SIZE + 7 * slotGap
		topPad = max(4, floor((stageH - colSpan) / 2))
	else
		local availSlotH = max(8 * C.SLOT_SIZE + 14, stageH - 12)
		slotGap = max(2, min(10, floor((availSlotH - 8 * C.SLOT_SIZE) / 7)))
		colSpan = 8 * C.SLOT_SIZE + 7 * slotGap
		topPad = max(isTight and 3 or 6, floor((stageH - colSpan) / 2))
	end

	for idx, spec in ipairs(C.LEFT_SLOTS) do
		local btn = v.slotButtons and v.slotButtons[spec.id]
		if btn then
			btn:ClearAllPoints()
			btn:SetPoint("TOPLEFT", stage, "TOPLEFT", 10, -(topPad + (idx - 1) * (C.SLOT_SIZE + slotGap)))
		end
	end
	for idx, spec in ipairs(C.RIGHT_SLOTS) do
		local btn = v.slotButtons and v.slotButtons[spec.id]
		if btn then
			btn:ClearAllPoints()
			btn:SetPoint("TOPRIGHT", stage, "TOPRIGHT", -10, -(topPad + (idx - 1) * (C.SLOT_SIZE + slotGap)))
		end
	end

	if v.model then
		local modelTopPad = max(22, floor(stageH * 0.13))
		local modelBottomPad = max(6, floor(stageH * 0.025))
		v.model:ClearAllPoints()
		v.model:SetPoint("TOPLEFT", stage, "TOPLEFT", 64, -modelTopPad)
		v.model:SetPoint("BOTTOMRIGHT", stage, "BOTTOMRIGHT", -64, modelBottomPad)
	end

	-- Dedicated carved-wood Weapon Shelf directly beneath the mirror stage
	local wp = v.weaponPanel
	wp:ClearAllPoints()
	wp:SetPoint("TOPLEFT", stage, "BOTTOMLEFT", 0, 0)
	wp:SetPoint("TOPRIGHT", stage, "BOTTOMRIGHT", 0, 0)
	wp:SetHeight(weaponH)

	local pairW = C.SLOT_SIZE + 3 + C.ENCHANT_BTN_SIZE
	local weapGap = 16
	local weapSpan = 3 * pairW + 2 * weapGap
	local weapStartX = floor((innerW - weapSpan) / 2)
	local weapTopY = -max(3, floor((weaponH - C.SLOT_SIZE) / 2) - 1)
	for idx, spec in ipairs(C.BOTTOM_SLOTS) do
		local btn = v.slotButtons and v.slotButtons[spec.id]
		if btn then
			btn:ClearAllPoints()
			btn:SetPoint("TOPLEFT", wp, "TOPLEFT", weapStartX + (idx - 1) * (pairW + weapGap), weapTopY)
		end
	end
	if v.weaponTray then
		v.weaponTray:ClearAllPoints()
		v.weaponTray:SetPoint("TOP", wp, "TOP", 0, -2)
		v.weaponTray:SetPoint("BOTTOM", wp, "BOTTOM", 0, 2)
		v.weaponTray:SetWidth(weapSpan + 24)
	end

	local statsPanel = v.statsPanel
	statsPanel:ClearAllPoints()
	statsPanel:SetPoint("TOPLEFT", wp, "BOTTOMLEFT", 0, 0)
	statsPanel:SetPoint("BOTTOMRIGHT", v.leftPane, "BOTTOMRIGHT", -4, 4)

	if v.wardrobeDivider then
		v.wardrobeDivider:ClearAllPoints()
		v.wardrobeDivider:SetPoint("TOPLEFT", statsPanel, "TOPLEFT", 0, divY)
		v.wardrobeDivider:SetPoint("TOPRIGHT", statsPanel, "TOPRIGHT", 0, divY)
		v.wardrobeDivider:SetHeight(22)
	end

	local sidePad = 10
	local tileW = floor((innerW - sidePad * 2 - colGap) / 2)
	local frameSz = isUltraTight and min(25, tileH - 1) or (isTight and 27 or 30)
	local glyphSz = isUltraTight and 16 or (isTight and 17 or 19)
	local valPt = isUltraTight and 11 or (isTight and 12 or 13)
	local lblPt = isUltraTight and 8 or 9
	local tightMode = isUltraTight and 2 or (isTight and 1 or 0)
	for i = 1, 8 do
		local tile = v.statTiles and v.statTiles[i]
		if tile then
			local row = floor((i - 1) / 2)
			local col = (i - 1) % 2
			tile:SetSize(tileW, tileH)
			tile:ClearAllPoints()
			tile:SetPoint("TOPLEFT", statsPanel, "TOPLEFT", sidePad + col * (tileW + colGap), -(statsPadTop + row * (tileH + rowGap)))
			if tile.frameTex then tile.frameTex:SetSize(frameSz, frameSz) end
			if tile.glyphTex then tile.glyphTex:SetSize(glyphSz, glyphSz) end
			if tile._appliedTight ~= tightMode then
				tile._appliedTight = tightMode
				if tile.valFs then H.applyFont(tile.valFs, valPt, "semibold") end
				if tile.lblFs then H.applyFont(tile.lblFs, lblPt, "semibold") end
				H.layoutStatTileText(tile, tile._isTwoLine == true, isTight)
			end
		end
	end

	if v.combatStatsBtn then
		v.combatStatsBtn:ClearAllPoints()
		v.combatStatsBtn:SetPoint("BOTTOMLEFT", statsPanel, "BOTTOMLEFT", 14, combatPadBot)
		v.combatStatsBtn:SetPoint("BOTTOMRIGHT", statsPanel, "BOTTOMRIGHT", -14, combatPadBot)
		v.combatStatsBtn:SetHeight(combatH)
	end
end

function H.buildLeftPane(v, T)
	local left = _G.CreateFrame("Frame", nil, v)
	left:SetPoint("TOPLEFT", v, "TOPLEFT", 0, 0)
	left:SetPoint("BOTTOMLEFT", v, "BOTTOMLEFT", 0, 0)
	left:SetWidth(C.LEFT_PANE_W)
	if T and type(T.NineApple) == "function" then
		left._card = T.NineApple(left, "glass_r8", "cardBg", "border", { noSpecular = true, noRegister = true })
	end
	if T and type(T.RoundRect) == "function" then
		v.obsidianBg = T.RoundRect(left, left, "BACKGROUND", 1, 8, 4,
			C.OBSIDIAN_BG[1], C.OBSIDIAN_BG[2], C.OBSIDIAN_BG[3], C.OBSIDIAN_BG[4])
	else
		local obsidianBg = left:CreateTexture(nil, "BACKGROUND", nil, 1)
		obsidianBg:SetPoint("TOPLEFT", left, "TOPLEFT", 4, -4)
		obsidianBg:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -4, 4)
		obsidianBg:SetColorTexture(C.OBSIDIAN_BG[1], C.OBSIDIAN_BG[2], C.OBSIDIAN_BG[3], C.OBSIDIAN_BG[4])
		v.obsidianBg = obsidianBg
	end
	local wardrobeBg = left:CreateTexture(nil, "BACKGROUND", nil, 2)
	wardrobeBg:SetPoint("TOPLEFT", left, "TOPLEFT", 4, -4)
	wardrobeBg:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -4, 4)
	wardrobeBg:SetTexture(ARMORY_ROOT .. "wardrobe_bg")
	if wardrobeBg.SetTexCoord then wardrobeBg:SetTexCoord(0, 1, 0, 1) end
	if wardrobeBg.SetVertexColor then wardrobeBg:SetVertexColor(1, 1, 1, 1) end
	v.wardrobeBg = wardrobeBg
	v.leftPane = left

	local hdrBg = left:CreateTexture(nil, "BACKGROUND", nil, 3)
	hdrBg:SetPoint("TOPLEFT", left, "TOPLEFT", 4, -4)
	hdrBg:SetPoint("BOTTOMRIGHT", left, "TOPRIGHT", -4, -66)
	hdrBg:SetTexture(ARMORY_ROOT .. "wardrobe_bg")
	if hdrBg.SetTexCoord then hdrBg:SetTexCoord(0, 1, 0, 104 / 1024) end
	if hdrBg.SetVertexColor then hdrBg:SetVertexColor(1, 1, 1, 1) end
	v.hdrBg = hdrBg

	local baseLvl = (left.GetFrameLevel and left:GetFrameLevel()) or 2

	-- Non-interactive Gilded Walnut Armoire Frame Overlay (transparent inner cutout)
	local frameOverlay = _G.CreateFrame("Frame", nil, left)
	frameOverlay:SetPoint("TOPLEFT", left, "TOPLEFT", 4, -4)
	frameOverlay:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -4, 4)
	if frameOverlay.SetFrameLevel then frameOverlay:SetFrameLevel(baseLvl + 5) end
	if frameOverlay.EnableMouse then frameOverlay:EnableMouse(false) end
	v.wardrobeFrameOverlay = frameOverlay

	local wardrobeFrame = frameOverlay:CreateTexture(nil, "OVERLAY", nil, 0)
	wardrobeFrame:SetPoint("TOPLEFT", left, "TOPLEFT", 4, -4)
	wardrobeFrame:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -4, 4)
	wardrobeFrame:SetTexture(ARMORY_ROOT .. "wardrobe_frame")
	if wardrobeFrame.SetTexCoord then wardrobeFrame:SetTexCoord(0, 1, 0, 1) end
	if wardrobeFrame.SetVertexColor then wardrobeFrame:SetVertexColor(1, 1, 1, 1) end
	if wardrobeFrame.EnableMouse then wardrobeFrame:EnableMouse(false) end
	v.wardrobeFrame = wardrobeFrame

	-- Tailor's Mirror Character Header (sits cleanly inside wardrobeFrame top cornice)
	local hdr = _G.CreateFrame("Frame", nil, left)
	hdr:SetPoint("TOPLEFT", left, "TOPLEFT", 12, -9)
	hdr:SetPoint("TOPRIGHT", left, "TOPRIGHT", -12, -9)
	hdr:SetHeight(57)
	if hdr.SetFrameLevel then hdr:SetFrameLevel(baseLvl + 2) end
	local hdrSep = hdr:CreateTexture(nil, "BORDER")
	hdrSep:SetPoint("BOTTOMLEFT", hdr, "BOTTOMLEFT", 0, 0)
	hdrSep:SetPoint("BOTTOMRIGHT", hdr, "BOTTOMRIGHT", 0, 0)
	hdrSep:SetHeight(1)
	hdrSep:SetColorTexture(0.42, 0.28, 0.14, 0.50)
	v.leftHdrSep = hdrSep

	v.charHeaderFs = H.makeFS(hdr, 17, "semibold", "LEFT")
	v.charHeaderFs:SetPoint("TOPLEFT", hdr, "TOPLEFT", 4, -1)
	v.charHeaderFs:SetPoint("TOPRIGHT", hdr, "TOPRIGHT", -92, -1)
	v.charHeaderFs:SetText(H.getPlayerName())
	local ccTbl = ns.ArmoryEngine and ns.ArmoryEngine.CLASS_COLORS
	local cr, cg, cb = H.extractRGB(ccTbl and (ccTbl[H.getPlayerClass()] or ccTbl.WARLOCK), { 0.58, 0.51, 0.79 })
	v.charHeaderFs:SetTextColor(cr, cg, cb, 1)

	v.schoolBtn = H.makeBtn(hdr, "Shadow v", 88, 20, "secondary", function(self)
		local T2 = H.getTheme()
		if T2 and type(T2.OpenDropDown) == "function" then
			T2.OpenDropDown(self, H.getSchools(), H.resolveDefaultSchool(), function(key)
				A.SetSchool(key)
			end, 128)
		end
	end, { pill = true, fontSize = 10 })
	v.schoolBtn:SetPoint("TOPRIGHT", hdr, "TOPRIGHT", -4, -1)
	H.attachTooltip(v.schoolBtn, "Spell School", "Select which spell school or combat role power to optimize.", "ANCHOR_BOTTOM")

	v.charSubFs = H.makeFS(hdr, 11, "regular", "LEFT")
	v.charSubFs:SetPoint("TOPLEFT", hdr, "TOPLEFT", 4, -21)
	v.charSubFs:SetPoint("TOPRIGHT", hdr, "TOPRIGHT", -4, -21)
	v.charSubFs:SetText(format("%d", H.getPlayerLevel()))
	v.charSubFs:SetTextColor(0.95, 0.92, 0.86, 1)

	v.powerReadoutFs = H.makeFS(hdr, 10, "regular", "LEFT")
	v.powerReadoutFs:SetPoint("TOPLEFT", hdr, "TOPLEFT", 4, -40)
	v.powerReadoutFs:SetPoint("TOPRIGHT", hdr, "TOPRIGHT", -54, -40)
	v.powerReadoutFs:SetText("Shadow: |cFFFFD4520|r (0 SP + 0 Shadow)")
	v.powerReadoutFs:SetTextColor(0.88, 0.82, 0.72, 1)

	v.resetPreviewBtn = H.makeBtn(hdr, "Reset", 46, 17, "secondary", function()
		A.ResetPreview()
	end, { pill = true, fontSize = 9 })
	v.resetPreviewBtn:SetPoint("BOTTOMRIGHT", hdr, "BOTTOMRIGHT", -4, 2)
	if v.resetPreviewBtn.SetFrameLevel then v.resetPreviewBtn:SetFrameLevel(baseLvl + 4) end
	H.attachTooltip(v.resetPreviewBtn, "Reset Preview", "Restore your equipped character model and clear item preview.", "ANCHOR_BOTTOM")

	-- Recessed Obsidian Tailor's Mirror 3D Paper-Doll Stage (transparent over wardrobeBg)
	local stage = _G.CreateFrame("Frame", nil, left)
	stage:SetPoint("TOPLEFT", left, "TOPLEFT", 4, -66)
	stage:SetPoint("TOPRIGHT", left, "TOPRIGHT", -4, -66)
	stage:SetHeight(310)
	if stage.SetFrameLevel then stage:SetFrameLevel(baseLvl + 1) end
	local stageBg = stage:CreateTexture(nil, "BACKGROUND", nil, 0)
	stageBg:SetAllPoints(stage)
	stageBg:SetTexture(ARMORY_ROOT .. "wardrobe_bg")
	if stageBg.SetTexCoord then stageBg:SetTexCoord(0, 1, 104 / 1024, 616 / 1024) end
	if stageBg.SetVertexColor then stageBg:SetVertexColor(1, 1, 1, 1) end
	v.stageBg = stageBg
	v.modelStage = stage

	local okM, model = pcall(_G.CreateFrame, "DressUpModel", nil, stage)
	if not okM or not model then
		okM, model = pcall(_G.CreateFrame, "PlayerModel", nil, stage)
	end
	if not okM or not model then
		model = _G.CreateFrame("Frame", nil, stage)
	end
	model:SetPoint("TOPLEFT", stage, "TOPLEFT", 64, -38)
	model:SetPoint("BOTTOMRIGHT", stage, "BOTTOMRIGHT", -64, 8)
	if model.SetFrameLevel then model:SetFrameLevel(baseLvl + 2) end
	if model.EnableMouse then model:EnableMouse(true) end
	if model.EnableMouseWheel then model:EnableMouseWheel(true) end

	model:SetScript("OnMouseDown", function(self, button)
		if not H.readable(button) then return end
		if button == "RightButton" then
			A.ResetPreview()
			return
		end
		if button ~= "LeftButton" or type(_G.GetCursorPosition) ~= "function" then return end
		local okPos, rawX = pcall(_G.GetCursorPosition)
		local sx = okPos and H.safeNum(rawX, nil) or nil
		if not sx then return end
		self._dragLastX = sx
		self:SetScript("OnUpdate", function(mf)
			if not H.shown(mf) then
				mf:SetScript("OnUpdate", nil)
				mf._dragLastX = nil
				return
			end
			if type(_G.IsMouseButtonDown) == "function" then
				local okD, down = pcall(_G.IsMouseButtonDown, "LeftButton")
				if okD and H.readable(down) and down == false then
					mf:SetScript("OnUpdate", nil)
					mf._dragLastX = nil
					return
				end
			end
			local okCur, curX = pcall(_G.GetCursorPosition)
			local cx = okCur and H.safeNum(curX, nil) or nil
			if cx and mf._dragLastX and cx ~= mf._dragLastX then
				local scale = (mf.GetEffectiveScale and H.safeNum(mf:GetEffectiveScale(), 1)) or 1
				if scale <= 0 then scale = 1 end
				S.modelFacing = (S.modelFacing or 0) + ((cx - mf._dragLastX) / scale) * 0.015
				mf._dragLastX = cx
				H.callModel(mf, "SetFacing", S.modelFacing)
			end
		end)
	end)
	model:SetScript("OnMouseUp", function(self)
		self:SetScript("OnUpdate", nil)
		self._dragLastX = nil
	end)
	model:SetScript("OnHide", function(self)
		self:SetScript("OnUpdate", nil)
		self._dragLastX = nil
	end)
	model:SetScript("OnMouseWheel", function(self, delta)
		local d = H.safeNum(delta, 0) or 0
		S.modelZoom = max(0.55, min(1.80, (S.modelZoom or 1.0) - d * 0.10))
		H.callModel(self, "SetCamDistanceScale", S.modelZoom)
	end)
	v.model = model

	local overlay = _G.CreateFrame("Frame", nil, stage)
	overlay:SetPoint("BOTTOMLEFT", model, "BOTTOMLEFT", 2, 2)
	overlay:SetPoint("BOTTOMRIGHT", model, "BOTTOMRIGHT", -2, 2)
	overlay:SetHeight(22)
	if model.GetFrameLevel and overlay.SetFrameLevel then
		overlay:SetFrameLevel((model:GetFrameLevel() or 2) + 2)
	end
	overlay:Hide()
	local scrim = overlay:CreateTexture(nil, "BACKGROUND")
	scrim:SetAllPoints(overlay)
	scrim:SetColorTexture(0.07, 0.04, 0.03, 0.88)
	v.previewOverlay = overlay
	v.previewScrim = scrim
	local previewAnalyzeBtn = H.makeBtn(overlay, "Deep Analysis", 78, 18, "primary", function()
		if S.previewData then H.openDeepAnalysis(S.previewData) end
	end, { pill = true, fontSize = 9 })
	previewAnalyzeBtn:SetPoint("RIGHT", overlay, "RIGHT", -2, 0)
	previewAnalyzeBtn:Hide()
	v.previewAnalyzeBtn = previewAnalyzeBtn
	v.previewFs = H.makeFS(overlay, 10, "semibold", "LEFT", "OUTLINE")
	v.previewFs:SetPoint("LEFT", overlay, "LEFT", 4, 0)
	v.previewFs:SetPoint("RIGHT", previewAnalyzeBtn, "LEFT", -4, 0)
	v.previewFs:Hide()

	v.slotButtons = {}
	v.enchantBtns = {}

	for _, spec in ipairs(C.LEFT_SLOTS) do
		local btn = H.createSlotButton(stage, spec, C.SLOT_SIZE, false)
		if btn.SetFrameLevel then btn:SetFrameLevel(baseLvl + 4) end
		v.slotButtons[spec.id] = btn
		if spec.enchantable then
			v.enchantBtns[spec.id] = H.createEnchantBadge(stage, btn, spec, "RIGHT")
		end
	end

	for _, spec in ipairs(C.RIGHT_SLOTS) do
		local btn = H.createSlotButton(stage, spec, C.SLOT_SIZE, false)
		if btn.SetFrameLevel then btn:SetFrameLevel(baseLvl + 4) end
		v.slotButtons[spec.id] = btn
		if spec.enchantable then
			v.enchantBtns[spec.id] = H.createEnchantBadge(stage, btn, spec, "LEFT")
		end
	end

	-- Dedicated Carved-Wood Horizontal Weapon Shelf Panel (outside the mirror arch)
	local weaponPanel = _G.CreateFrame("Frame", nil, left)
	weaponPanel:SetPoint("TOPLEFT", stage, "BOTTOMLEFT", 0, 0)
	weaponPanel:SetPoint("TOPRIGHT", stage, "BOTTOMRIGHT", 0, 0)
	weaponPanel:SetHeight(46)
	if weaponPanel.SetFrameLevel then weaponPanel:SetFrameLevel(baseLvl + 1) end
	local weaponWoodBg = weaponPanel:CreateTexture(nil, "BACKGROUND", nil, 0)
	weaponWoodBg:SetAllPoints(weaponPanel)
	weaponWoodBg:SetTexture(ARMORY_ROOT .. "wardrobe_bg")
	if weaponWoodBg.SetTexCoord then weaponWoodBg:SetTexCoord(26 / 512, 84 / 512, 160 / 1024, 560 / 1024) end
	if weaponWoodBg.SetVertexColor then weaponWoodBg:SetVertexColor(1, 1, 1, 1) end
	v.weaponWoodBg = weaponWoodBg

	local weaponCurtainL = weaponPanel:CreateTexture(nil, "BACKGROUND", nil, 1)
	weaponCurtainL:SetPoint("TOPLEFT", weaponPanel, "TOPLEFT", 0, 0)
	weaponCurtainL:SetPoint("BOTTOMLEFT", weaponPanel, "BOTTOMLEFT", 0, 0)
	weaponCurtainL:SetWidth(14)
	weaponCurtainL:SetTexture(ARMORY_ROOT .. "wardrobe_bg")
	if weaponCurtainL.SetTexCoord then weaponCurtainL:SetTexCoord(0, 22 / 512, 160 / 1024, 560 / 1024) end
	if weaponCurtainL.SetVertexColor then weaponCurtainL:SetVertexColor(1, 1, 1, 1) end
	v.weaponCurtainL = weaponCurtainL

	local weaponCurtainR = weaponPanel:CreateTexture(nil, "BACKGROUND", nil, 1)
	weaponCurtainR:SetPoint("TOPRIGHT", weaponPanel, "TOPRIGHT", 0, 0)
	weaponCurtainR:SetPoint("BOTTOMRIGHT", weaponPanel, "BOTTOMRIGHT", 0, 0)
	weaponCurtainR:SetWidth(14)
	weaponCurtainR:SetTexture(ARMORY_ROOT .. "wardrobe_bg")
	if weaponCurtainR.SetTexCoord then weaponCurtainR:SetTexCoord(490 / 512, 1, 160 / 1024, 560 / 1024) end
	if weaponCurtainR.SetVertexColor then weaponCurtainR:SetVertexColor(1, 1, 1, 1) end
	v.weaponCurtainR = weaponCurtainR

	local weaponTray = _G.CreateFrame("Frame", nil, weaponPanel)
	weaponTray:SetPoint("TOP", weaponPanel, "TOP", 0, -2)
	weaponTray:SetPoint("BOTTOM", weaponPanel, "BOTTOM", 0, 2)
	weaponTray:SetWidth(209)
	if weaponTray.SetFrameLevel then weaponTray:SetFrameLevel(baseLvl + 2) end
	if T and type(T.RoundRect) == "function" and T.ASSETS and T.ASSETS.glass_r8_fill then
		weaponTray.trayBg = T.RoundRect(weaponTray, weaponTray, "BACKGROUND", 2, 8, 0,
			C.WARDROBE_PILL_BG[1], C.WARDROBE_PILL_BG[2], C.WARDROBE_PILL_BG[3], C.WARDROBE_PILL_BG[4],
			T.ASSETS.glass_r8_fill)
		if T.ASSETS.glass_r8_stroke then
			weaponTray.trayStroke = T.RoundRect(weaponTray, weaponTray, "BORDER", 0, 8, 0,
				C.WARDROBE_PILL_STROKE[1], C.WARDROBE_PILL_STROKE[2], C.WARDROBE_PILL_STROKE[3], C.WARDROBE_PILL_STROKE[4],
				T.ASSETS.glass_r8_stroke)
		end
	else
		local tbg = weaponTray:CreateTexture(nil, "BACKGROUND", nil, 2)
		tbg:SetAllPoints(weaponTray)
		tbg:SetColorTexture(C.WARDROBE_PILL_BG[1], C.WARDROBE_PILL_BG[2], C.WARDROBE_PILL_BG[3], C.WARDROBE_PILL_BG[4])
		weaponTray.trayBg = tbg
	end
	v.weaponTray = weaponTray
	v.weaponPanel = weaponPanel

	for _, spec in ipairs(C.BOTTOM_SLOTS) do
		local btn = H.createSlotButton(weaponPanel, spec, C.SLOT_SIZE, false)
		if btn.SetFrameLevel then btn:SetFrameLevel(baseLvl + 4) end
		v.slotButtons[spec.id] = btn
		if spec.enchantable then
			v.enchantBtns[spec.id] = H.createEnchantBadge(weaponPanel, btn, spec, "RIGHT")
		end
	end

	-- Carved Tailor's Drawer Character Stats Grid (compact espresso drawer below weapon shelf)
	local statsPanel = _G.CreateFrame("Frame", nil, left)
	statsPanel:SetPoint("TOPLEFT", weaponPanel, "BOTTOMLEFT", 0, 0)
	statsPanel:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -4, 4)
	if statsPanel.SetFrameLevel then statsPanel:SetFrameLevel(baseLvl + 2) end
	local statsDrawerBg = statsPanel:CreateTexture(nil, "BACKGROUND", nil, 0)
	statsDrawerBg:SetAllPoints(statsPanel)
	statsDrawerBg:SetTexture(ARMORY_ROOT .. "wardrobe_bg")
	if statsDrawerBg.SetTexCoord then statsDrawerBg:SetTexCoord(0, 1, 622 / 1024, 1.0) end
	if statsDrawerBg.SetVertexColor then statsDrawerBg:SetVertexColor(1, 1, 1, 1) end
	v.statsDrawerBg = statsDrawerBg
	v.statsPanel = statsPanel

	local wardrobeDivider = statsPanel:CreateTexture(nil, "ARTWORK", nil, 0)
	wardrobeDivider:SetPoint("TOPLEFT", statsPanel, "TOPLEFT", 0, 3)
	wardrobeDivider:SetPoint("TOPRIGHT", statsPanel, "TOPRIGHT", 0, 3)
	wardrobeDivider:SetHeight(22)
	wardrobeDivider:SetTexture(ARMORY_ROOT .. "wardrobe_divider")
	if wardrobeDivider.SetTexCoord then wardrobeDivider:SetTexCoord(0, 1, 0, 1) end
	if wardrobeDivider.SetVertexColor then wardrobeDivider:SetVertexColor(1, 1, 1, 1) end
	v.wardrobeDivider = wardrobeDivider

	v.statTiles = {}
	for i, def in ipairs(C.STAT_TILE_DEFAULTS) do
		v.statTiles[i] = H.createStatTile(statsPanel, def)
	end

	local combatBtn = _G.CreateFrame("Button", nil, statsPanel)
	combatBtn:SetHeight(24)
	if combatBtn.EnableMouse then combatBtn:EnableMouse(true) end
	if T and type(T.RoundRect) == "function" and T.ASSETS and T.ASSETS.glass_r8_fill then
		combatBtn.pillBg = T.RoundRect(combatBtn, combatBtn, "BACKGROUND", 0, 8, 0,
			C.WARDROBE_PILL_BG[1], C.WARDROBE_PILL_BG[2], C.WARDROBE_PILL_BG[3], C.WARDROBE_PILL_BG[4],
			T.ASSETS.glass_r8_fill)
		if T.ASSETS.glass_r8_stroke then
			combatBtn.pillStroke = T.RoundRect(combatBtn, combatBtn, "BORDER", 1, 8, 0,
				C.WARDROBE_PILL_STROKE[1], C.WARDROBE_PILL_STROKE[2], C.WARDROBE_PILL_STROKE[3], C.WARDROBE_PILL_STROKE[4],
				T.ASSETS.glass_r8_stroke)
		end
		combatBtn.hoverPlate = T.RoundRect(combatBtn, combatBtn, "ARTWORK", 0, 8, 0,
			C.WARDROBE_TILE_HOVER[1], C.WARDROBE_TILE_HOVER[2], C.WARDROBE_TILE_HOVER[3], C.WARDROBE_TILE_HOVER[4],
			T.ASSETS.glass_r8_fill)
		if combatBtn.hoverPlate and combatBtn.hoverPlate.SetShown then combatBtn.hoverPlate:SetShown(false) end
	else
		local pbg = combatBtn:CreateTexture(nil, "BACKGROUND", nil, 0)
		pbg:SetAllPoints(combatBtn)
		pbg:SetColorTexture(C.WARDROBE_PILL_BG[1], C.WARDROBE_PILL_BG[2], C.WARDROBE_PILL_BG[3], C.WARDROBE_PILL_BG[4])
		combatBtn.pillBg = pbg
		local hbg = combatBtn:CreateTexture(nil, "ARTWORK", nil, 0)
		hbg:SetAllPoints(combatBtn)
		hbg:SetColorTexture(C.WARDROBE_TILE_HOVER[1], C.WARDROBE_TILE_HOVER[2], C.WARDROBE_TILE_HOVER[3], C.WARDROBE_TILE_HOVER[4])
		hbg:Hide()
		combatBtn.hoverPlate = hbg
	end
	combatBtn:SetScript("OnEnter", function(self)
		if self.hoverPlate then
			if self.hoverPlate.SetShown then self.hoverPlate:SetShown(true) elseif self.hoverPlate.Show then self.hoverPlate:Show() end
		end
		H.showCombatStatsTooltip(self)
	end)
	combatBtn:SetScript("OnLeave", function(self)
		if self.hoverPlate then
			if self.hoverPlate.SetShown then self.hoverPlate:SetShown(false) elseif self.hoverPlate.Hide then self.hoverPlate:Hide() end
		end
		H.hideTooltip()
	end)
	v.combatStatsBtn = combatBtn

	v.combatStatsFs = H.makeFS(combatBtn, 10, "regular", "CENTER")
	v.combatStatsFs:SetAllPoints(combatBtn)
	v.combatStatsFs:SetText("SP |cFFFFFFFF0|r  |  AP |cFFFFFFFF0|r  |  Hit |cFFFFFFFF+0%|r  |  Armor |cFFFFFFFF0|r")
	v.combatStatsFs:SetTextColor(0.82, 0.72, 0.54, 1)

	H.layoutLeftPane(620)
end

function H.buildCompactStrip(v, T)
	local strip = _G.CreateFrame("Frame", nil, v)
	strip:SetPoint("TOPLEFT", v, "TOPLEFT", 0, 0)
	strip:SetPoint("TOPRIGHT", v, "TOPRIGHT", 0, 0)
	strip:SetHeight(C.COMPACT_STRIP_H)
	if T and type(T.NineApple) == "function" then
		strip._card = T.NineApple(strip, "glass_r10", "cardBg", "border", { noSpecular = true })
	end
	strip:Hide()
	v.compactStrip = strip

	v.compactSchoolBtn = H.makeBtn(strip, "Shadow v", 84, 20, "secondary", function(self)
		local T2 = H.getTheme()
		if T2 and type(T2.OpenDropDown) == "function" then
			T2.OpenDropDown(self, H.getSchools(), H.resolveDefaultSchool(), function(key)
				A.SetSchool(key)
			end, 128)
		end
	end, { pill = true, fontSize = 10 })
	v.compactSchoolBtn:SetPoint("TOPLEFT", strip, "TOPLEFT", 8, -6)

	v.compactPowerFs = H.makeFS(strip, 10, "semibold", "LEFT")
	v.compactPowerFs:SetPoint("BOTTOMLEFT", strip, "BOTTOMLEFT", 10, 7)
	v.compactPowerFs:SetWidth(94)
	v.compactPowerFs:SetText("Shadow: 0")

	v.compactEnchBtn = H.makeBtn(strip, "Enchants", 66, 22, "secondary", function(self)
		local T2 = H.getTheme()
		if T2 and type(T2.OpenDropDown) == "function" then
			local opts = {}
			if S.enchantSlotID ~= nil then
				opts[#opts + 1] = { key = "__clear__", label = "Back to Gear" }
			end
			for _, sp in ipairs(C.ENCHANTABLE_SLOTS) do
				opts[#opts + 1] = { key = sp.id, label = sp.key }
			end
			T2.OpenDropDown(self, opts, S.enchantSlotID, function(slotID)
				if slotID == "__clear__" then
					S.enchantSlotID = nil
					if S.preEnchantSlotID ~= nil then
						S.selectedSlotID = S.preEnchantSlotID
						S.preEnchantSlotID = nil
					end
					H.applyFiltersAndRender()
				else
					A.SelectEnchantSlot(slotID)
				end
			end, 130)
		else
			A.SelectEnchantSlot(1)
		end
	end, { pill = true, fontSize = 10 })
	v.compactEnchBtn:SetPoint("RIGHT", strip, "RIGHT", -8, 0)
	H.attachTooltip(v.compactEnchBtn, "Enchants & Kits", "Choose an equipment slot to browse permanent Enchants and Armor Kits.", "ANCHOR_BOTTOMLEFT")

	v.compactSlotButtons = {}
	for idx, spec in ipairs(C.STAT_SLOTS) do
		local btn = H.createSlotButton(strip, spec, 28, true)
		btn:SetPoint("LEFT", strip, "LEFT", 106 + (idx - 1) * 30, 0)
		v.compactSlotButtons[spec.id] = btn
	end
end

function H.makeNumericBox(parent, w, h, defaultText, onCommit, maxLetters, placeholder)
	local T = H.getTheme()
	local eb = _G.CreateFrame("EditBox", nil, parent)
	eb:SetSize(w or 32, h or 22)
	eb:SetAutoFocus(false)
	if eb.SetFontObject then eb:SetFontObject("GameFontHighlightSmall") end
	if eb.SetNumeric then eb:SetNumeric(true) end
	if eb.SetMaxLetters then eb:SetMaxLetters(maxLetters or 4) end
	if eb.SetJustifyH then eb:SetJustifyH("CENTER") end
	if eb.SetTextInsets then eb:SetTextInsets(2, 2, 0, 0) end
	H.applyFont(eb, 11, "regular")
	H.setTextColor(eb, H.getPalette().text)
	if T and type(T.NineApple) == "function" then
		eb._bg = T.NineApple(eb, "glass_r8", "inputBg", "borderStrong", { noSpecular = true })
	else
		local bg = eb:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		bg:SetColorTexture(0.08, 0.09, 0.11, 0.95)
		eb._fallbackBg = bg
	end
	if type(placeholder) == "string" and placeholder ~= "" then
		local pfs = H.makeFS(eb, 10, "regular", "CENTER")
		pfs:SetAllPoints(eb)
		pfs:SetText(placeholder)
		local pal = H.getPalette()
		local mc = pal.textMuted or pal.textSecondary or { 0.55, 0.58, 0.64, 1 }
		pfs:SetTextColor(mc[1], mc[2], mc[3], 0.72)
		eb.placeholderFs = pfs
	end
	eb._isFocused = false
	function eb:UpdatePlaceholder()
		if not self.placeholderFs then return end
		local txt = tostring(self:GetText() or "")
		local wantShow = (txt == "" and not self._isFocused)
		if self.placeholderFs.SetShown then
			self.placeholderFs:SetShown(wantShow)
		elseif wantShow then
			self.placeholderFs:Show()
		else
			self.placeholderFs:Hide()
		end
	end
	local origSetText = eb.SetText
	if origSetText then
		function eb:SetText(val)
			origSetText(self, val)
			self:UpdatePlaceholder()
		end
	end
	eb._lastCommitted = tostring(defaultText or "")
	eb._debounceToken = 0
	eb:SetText(defaultText or "")
	local function commitOnce(self)
		local txt = tostring(self:GetText() or "")
		if txt == self._lastCommitted then return end
		self._lastCommitted = txt
		if onCommit then onCommit(txt) end
	end
	eb:SetScript("OnEditFocusGained", function(self)
		self._isFocused = true
		self:UpdatePlaceholder()
		if self.HighlightText then self:HighlightText() end
	end)
	eb:SetScript("OnTextChanged", function(self, userInput)
		self:UpdatePlaceholder()
		if userInput == false then return end
		local txt = tostring(self:GetText() or "")
		if txt == self._lastCommitted then return end
		self._debounceToken = (self._debounceToken or 0) + 1
		local tok = self._debounceToken
		local afterFn = _G.C_Timer and _G.C_Timer.After
		if txt == "" or type(afterFn) ~= "function" then
			commitOnce(self)
			return
		end
		afterFn(0.15, function()
			if self._debounceToken == tok then
				commitOnce(self)
			end
		end)
	end)
	eb:SetScript("OnTabPressed", function(self)
		self._debounceToken = (self._debounceToken or 0) + 1
		commitOnce(self)
		local target = self._tabTarget
		if target and type(target.SetFocus) == "function" then
			target:SetFocus()
		elseif self.ClearFocus then
			self:ClearFocus()
		end
	end)
	eb:SetScript("OnEnterPressed", function(self)
		self._debounceToken = (self._debounceToken or 0) + 1
		self._isFocused = false
		if self.ClearFocus then self:ClearFocus() end
		self:UpdatePlaceholder()
		commitOnce(self)
	end)
	eb:SetScript("OnEscapePressed", function(self)
		self._debounceToken = (self._debounceToken or 0) + 1
		self._isFocused = false
		if self.SetText then self:SetText(self._lastCommitted or "") end
		if self.ClearFocus then self:ClearFocus() end
		self:UpdatePlaceholder()
	end)
	eb:SetScript("OnEditFocusLost", function(self)
		self._debounceToken = (self._debounceToken or 0) + 1
		self._isFocused = false
		self:UpdatePlaceholder()
		commitOnce(self)
	end)
	return eb
end

function H.runArmoryScanClick()
	if H.combatLocked() then
		H.showToast("Cannot scan Auction House while in combat.", "warning")
		return
	end
	local ctx = S.latest or S.host or {}
	local fn = ctx.startArmoryScan or (S.host and S.host.startArmoryScan)
		or (ns.MarketScan and ns.MarketScan.StartArmoryEquipmentScan)
	if type(fn) ~= "function" then
		H.showToast("Armory scan is unavailable.", "warning")
		return
	end
	local ok, started, reason = pcall(fn)
	if not ok then
		H.showToast("Armory scan failed to start.", "warning")
	elseif started == false then
		if reason == "ah_closed" then
			H.showToast("Open the Auction House before scanning Armory gear.", "warning")
		elseif reason == "busy" then
			H.showToast("An Auction House scan is already running.", "info")
		elseif reason == "combat" then
			H.showToast("Cannot scan Auction House while in combat.", "warning")
		else
			H.showToast("Could not start Armory scan (" .. tostring(reason or "unavailable") .. ").", "warning")
		end
	elseif reason == "already_active" then
		H.showToast("An Auction House scan is already running.", "info")
	end
	H.syncScanStatus()
end

function H.buildRightPane(v, T)
	local right = _G.CreateFrame("Frame", nil, v)
	right:SetPoint("TOPLEFT", v, "TOPLEFT", C.LEFT_PANE_W + C.PANE_GAP, 0)
	right:SetPoint("BOTTOMRIGHT", v, "BOTTOMRIGHT", 0, 0)
	if T and type(T.NineApple) == "function" then
		right._card = T.NineApple(right, "glass_r12", "cardBg", "border", { noSpecular = true })
	end
	v.rightPane = right

	-- Row 1: Segmented 4-tab bar + Enchants quick pill (>= 980px) + Scan Age pill + Scan AH + Cols
	local row1 = _G.CreateFrame("Frame", nil, right)
	row1:SetPoint("TOPLEFT", right, "TOPLEFT", 0, 0)
	row1:SetPoint("TOPRIGHT", right, "TOPRIGHT", 0, 0)
	row1:SetHeight(C.ROW1_H)
	local row1Sep = row1:CreateTexture(nil, "BORDER")
	row1Sep:SetPoint("BOTTOMLEFT", row1, "BOTTOMLEFT", 6, 0)
	row1Sep:SetPoint("BOTTOMRIGHT", row1, "BOTTOMRIGHT", -6, 0)
	row1Sep:SetHeight(1)
	v.row1Sep = row1Sep

	v.modeTabs = {}
	local prevTab
	for idx, m in ipairs(C.MODES) do
		local bw = max(62, #m.label * 6 + 18)
		local btn = H.makeBtn(row1, m.label, bw, 24, (idx == 1) and "primary" or "secondary", function()
			A.SetMode(m.key)
		end, { pill = true, fontSize = 10 })
		if idx == 1 then
			btn:SetPoint("LEFT", row1, "LEFT", 8, 0)
		else
			btn:SetPoint("LEFT", prevTab, "RIGHT", 4, 0)
		end
		H.attachTooltip(btn, m.label, m.tip, "ANCHOR_BOTTOM")
		v.modeTabs[m.key] = btn
		prevTab = btn
	end

	local row1NavSep = row1:CreateTexture(nil, "BORDER")
	row1NavSep:SetSize(1, 16)
	row1NavSep:SetPoint("LEFT", prevTab, "RIGHT", 6, 0)
	row1NavSep:SetColorTexture(0.55, 0.58, 0.65, 0.45)
	v.row1NavSep = row1NavSep

	v.enchantsQuickBtn = H.makeBtn(row1, "Enchants", 64, 24, "secondary", function(self)
		local T2 = H.getTheme()
		if T2 and type(T2.OpenDropDown) == "function" then
			local opts = {}
			if S.enchantSlotID ~= nil then
				opts[#opts + 1] = { key = "__clear__", label = "Back to Gear" }
			end
			for _, sp in ipairs(C.ENCHANTABLE_SLOTS) do
				opts[#opts + 1] = { key = sp.id, label = sp.key }
			end
			T2.OpenDropDown(self, opts, S.enchantSlotID, function(slotID)
				if slotID == "__clear__" then
					S.enchantSlotID = nil
					if S.preEnchantSlotID ~= nil then
						S.selectedSlotID = S.preEnchantSlotID
						S.preEnchantSlotID = nil
					end
					H.applyFiltersAndRender()
				else
					A.SelectEnchantSlot(slotID)
				end
			end, 130)
		else
			A.SelectEnchantSlot(1)
		end
	end, { pill = true, fontSize = 10 })
	v.enchantsQuickBtn:SetPoint("LEFT", row1NavSep, "RIGHT", 6, 0)
	H.attachTooltip(v.enchantsQuickBtn, "Enchants & Kits", "Browse permanent Enchants and Armor Kits for any of the 12 enchantable slots.", "ANCHOR_BOTTOM")

	v.flipperQuickBtn = H.makeBtn(row1, "Flipper", 56, 24, "secondary", function()
		if ns.app and ns.app.setTab then
			ns.app.setTab("equip_flipper")
		end
	end, { pill = true, fontSize = 10 })
	v.flipperQuickBtn:SetPoint("LEFT", v.enchantsQuickBtn, "RIGHT", 6, 0)
	H.attachTooltip(v.flipperQuickBtn, "Equipment Flipper", "Open Equipment Flipper workspace (/mm flip)", "ANCHOR_BOTTOM")

	v.colsBtn = H.makeBtn(row1, "Cols", 46, 24, "secondary", function()
		A.ToggleColumnSettings()
	end, { pill = true, fontSize = 10 })
	v.colsBtn:SetPoint("RIGHT", row1, "RIGHT", -8, 0)
	H.attachTooltip(v.colsBtn, "Customize Columns", "Show, hide, and reorder Armory table columns.", "ANCHOR_BOTTOMLEFT")

	v.scanBtn = H.makeBtn(row1, "Scan AH", 74, 24, "primary", function()
		H.runArmoryScanClick()
	end, { pill = true, fontSize = 10 })
	v.scanBtn:SetPoint("RIGHT", v.colsBtn, "LEFT", -6, 0)
	H.attachTooltip(v.scanBtn, "Scan Equipment AH", "Run an equipment-only Auction House browse scan to update Armory min prices.", "ANCHOR_BOTTOMLEFT")

	if T and type(T.CreateBadgePill) == "function" then
		v.scanAgePill = T.CreateBadgePill(row1, "Last scan: Never", "neutral", { height = 22, fontSize = 10, padX = 10 })
		v.scanAgePill.frame:SetPoint("RIGHT", v.scanBtn, "LEFT", -6, 0)
	else
		local pill = _G.CreateFrame("Frame", nil, row1)
		pill:SetSize(102, 22)
		pill:SetPoint("RIGHT", v.scanBtn, "LEFT", -6, 0)
		pill.label = H.makeFS(pill, 10, "regular", "CENTER")
		pill.label:SetAllPoints()
		pill.label:SetText("Last scan: Never")
		v.scanAgePill = { frame = pill, label = pill.label }
	end

	-- Row 2: All Slots pill, gearFilterGroup (hidden in Sets / Enchants), Enchant banner, dynamic mode controls
	local row2 = _G.CreateFrame("Frame", nil, right)
	row2:SetPoint("TOPLEFT", right, "TOPLEFT", 0, -C.ROW1_H)
	row2:SetPoint("TOPRIGHT", right, "TOPRIGHT", 0, -C.ROW1_H)
	row2:SetHeight(C.ROW2_H)
	v.row2 = row2
	local row2Sep = row2:CreateTexture(nil, "BORDER")
	row2Sep:SetPoint("BOTTOMLEFT", row2, "BOTTOMLEFT", 6, 0)
	row2Sep:SetPoint("BOTTOMRIGHT", row2, "BOTTOMRIGHT", -6, 0)
	row2Sep:SetHeight(1)
	v.row2Sep = row2Sep

	v.allSlotsBtn = H.makeBtn(row2, "All Slots v", 76, 22, "secondary", function(self)
		if S.enchantSlotID ~= nil then
			S.enchantSlotID = nil
			if S.preEnchantSlotID ~= nil then
				S.selectedSlotID = S.preEnchantSlotID
				S.preEnchantSlotID = nil
			end
			H.applyFiltersAndRender()
			return
		end
		if S.selectedSlotID ~= nil then
			S.selectedSlotID = nil
			H.applyFiltersAndRender()
			return
		end
		local T2 = H.getTheme()
		if T2 and type(T2.OpenDropDown) == "function" then
			local opts = {}
			for _, sp in ipairs(C.STAT_SLOTS) do
				opts[#opts + 1] = { key = sp.id, label = sp.key }
			end
			T2.OpenDropDown(self, opts, S.selectedSlotID, function(slotID)
				A.SelectSlot(slotID)
			end, 130)
		end
	end, { pill = true, fontSize = 10 })
	v.allSlotsBtn:SetPoint("LEFT", row2, "LEFT", 8, 0)
	H.attachTooltip(v.allSlotsBtn, "Slot Filter", "Click to pick a slot or clear the active slot/enchant filter.", "ANCHOR_BOTTOM")

	local gearGroup = _G.CreateFrame("Frame", nil, row2)
	gearGroup:SetPoint("LEFT", v.allSlotsBtn, "RIGHT", 5, 0)
	gearGroup:SetPoint("RIGHT", row2, "RIGHT", -8, 0)
	gearGroup:SetHeight(C.ROW2_H)
	v.gearFilterGroup = gearGroup

	local lvLbl = H.makeFS(gearGroup, 10, "regular", "LEFT")
	lvLbl:SetPoint("LEFT", gearGroup, "LEFT", 0, 0)
	lvLbl:SetText("Lv")
	v.lvLbl = lvLbl

	v.minLvBox = H.makeNumericBox(gearGroup, 32, 22, "", function(txt)
		S.minLv = H.safeNum(txt, nil)
		H.applyFiltersAndRender()
	end, 2, "Min")
	v.minLvBox:SetPoint("LEFT", lvLbl, "RIGHT", 2, 0)
	H.attachTooltip(v.minLvBox, "Minimum Level", "Minimum required character level to show (leave blank for any).", "ANCHOR_BOTTOM")

	local dashFs = H.makeFS(gearGroup, 10, "regular", "CENTER")
	dashFs:SetPoint("LEFT", v.minLvBox, "RIGHT", 2, 0)
	dashFs:SetText("-")
	v.lvDashFs = dashFs

	v.maxLvBox = H.makeNumericBox(gearGroup, 32, 22, "", function(txt)
		S.maxLv = H.safeNum(txt, nil)
		H.applyFiltersAndRender()
	end, 2, "Max")
	v.maxLvBox:SetPoint("LEFT", dashFs, "RIGHT", 2, 0)
	H.attachTooltip(v.maxLvBox, "Maximum Level", "Maximum required character level to show (leave blank for any).", "ANCHOR_BOTTOM")
	v.minLvBox._tabTarget = v.maxLvBox
	v.maxLvBox._tabTarget = v.minLvBox

	v.myLvlBtn = H.makeBtn(gearGroup, "My Lvl", 48, 22, "secondary", function()
		local lv = H.getPlayerLevel()
		local lvStr = tostring(lv)
		S.minLv = 1
		S.maxLv = lv
		v.minLvBox._lastCommitted = "1"
		v.minLvBox:SetText("1")
		v.maxLvBox._lastCommitted = lvStr
		v.maxLvBox:SetText(lvStr)
		H.applyFiltersAndRender()
	end, { pill = true, fontSize = 10 })
	v.myLvlBtn:SetPoint("LEFT", v.maxLvBox, "RIGHT", 5, 0)
	H.attachTooltip(v.myLvlBtn, "My Level Range", "Filter to items equippable up to your current character level.", "ANCHOR_BOTTOM")

	v.allLvlBtn = H.makeBtn(gearGroup, "All Lv", 44, 22, "secondary", function()
		S.minLv = nil
		S.maxLv = nil
		v.minLvBox._lastCommitted = ""
		v.minLvBox:SetText("")
		v.maxLvBox._lastCommitted = ""
		v.maxLvBox:SetText("")
		H.applyFiltersAndRender()
	end, { pill = true, fontSize = 10 })
	v.allLvlBtn:SetPoint("LEFT", v.myLvlBtn, "RIGHT", 4, 0)
	H.attachTooltip(v.allLvlBtn, "Reset Level Filter", "Clear minimum and maximum level limits to show all item levels.", "ANCHOR_BOTTOM")

	v.sourceBtn = H.makeBtn(gearGroup, "Src: All v", 70, 22, "secondary", function(self)
		local T2 = H.getTheme()
		if T2 and type(T2.OpenDropDown) == "function" then
			T2.OpenDropDown(self, C.SOURCES, S.source, function(key)
				S.source = key
				H.applyFiltersAndRender()
			end, 136)
		end
	end, { pill = true, fontSize = 10 })
	v.sourceBtn:SetPoint("LEFT", v.allLvlBtn, "RIGHT", 5, 0)
	H.attachTooltip(v.sourceBtn, "Item Source", "Filter by acquisition source: All, AH Only, Crafted, Merchant's Favor, or World/Drop.", "ANCHOR_BOTTOM")

	local upCb = _G.CreateFrame("CheckButton", nil, gearGroup)
	H.skinCheckBox(upCb)
	upCb:SetPoint("LEFT", v.sourceBtn, "RIGHT", 5, 0)
	upCb:SetScript("OnClick", function(self)
		local on = self:GetChecked() == true
		S.upgradesOnly = on
		S.upgradesOnlyByMode[S.mode] = on
		H.applyFiltersAndRender()
	end)
	local upLbl = H.makeFS(gearGroup, 10, "regular", "LEFT")
	upLbl:SetPoint("LEFT", upCb, "RIGHT", 2, 0)
	upLbl:SetText("Upgrades")
	v.upgradesCheck = upCb
	v.upgradesLbl = upLbl
	H.attachTooltip(upCb, "Upgrades Only", "Hide items with power delta <= 0 vs your equipped gear.", "ANCHOR_BOTTOM")

	local incCb = _G.CreateFrame("CheckButton", nil, gearGroup)
	H.skinCheckBox(incCb)
	incCb:SetPoint("LEFT", upLbl, "RIGHT", 5, 0)
	incCb:SetChecked(S.includeEnchants ~= false)
	incCb:SetScript("OnClick", function(self)
		A.SetIncludeEnchants(self:GetChecked() == true)
	end)
	local incLbl = H.makeFS(gearGroup, 10, "regular", "LEFT")
	incLbl:SetPoint("LEFT", incCb, "RIGHT", 2, 0)
	incLbl:SetText("Incl. Enchants")
	v.includeEnchantsCheck = incCb
	v.includeEnchantsLbl = incLbl
	H.attachTooltip(incCb, "Include Equipped Enchants", "When enabled, upgrade deltas compare candidate gear against your equipped item plus its permanent enchant bonus.", "ANCHOR_BOTTOM")

	v.wearScopeBtn = H.makeBtn(gearGroup, "Wear: Able", 92, 22, "secondary", function(self)
		local T2 = H.getTheme()
		if T2 and type(T2.OpenDropDown) == "function" then
			T2.OpenDropDown(self, C.WEAR_SCOPES, S.wearScope, function(key)
				A.SetWearScope(key)
			end, 210)
		end
	end, { pill = true, fontSize = 10 })
	v.wearScopeBtn:SetPoint("LEFT", incLbl, "RIGHT", 6, 0)
	H.attachTooltip(v.wearScopeBtn, "Wear Mode", {
		"Class Able: Gear your class can wear under the right conditions (incl. Lv 40 Mail/Plate and profession crafts).",
		"Wearable Now: Gear equippable right now at your current level, dual-wield skill, and learned professions.",
		"All Classes: Show gear for every class in the database.",
	}, "ANCHOR_BOTTOM")

	-- Enchant-Mode Banner inside Row 2
	local enchBanner = _G.CreateFrame("Frame", nil, row2)
	enchBanner:SetPoint("LEFT", v.allSlotsBtn, "RIGHT", 8, 0)
	enchBanner:SetPoint("RIGHT", row2, "RIGHT", -8, 0)
	enchBanner:SetHeight(C.ROW2_H)
	enchBanner:Hide()
	v.enchantBannerFs = H.makeFS(enchBanner, 11, "semibold", "LEFT")
	v.enchantBannerFs:SetPoint("LEFT", enchBanner, "LEFT", 0, 0)
	v.enchantBannerFs:SetText("Enchants & Kits")
	v.backToGearBtn = H.makeBtn(enchBanner, "Back to Gear", 112, 22, "secondary", function()
		S.enchantSlotID = nil
		if S.preEnchantSlotID ~= nil then
			S.selectedSlotID = S.preEnchantSlotID
			S.preEnchantSlotID = nil
		end
		H.applyFiltersAndRender()
	end, { pill = true, fontSize = 10 })
	v.backToGearBtn:SetPoint("RIGHT", enchBanner, "RIGHT", 0, 0)
	v.enchantBanner = enchBanner

	-- Dynamic mode controls (right side of Row 2)
	local cheapGroup = _G.CreateFrame("Frame", nil, row2)
	cheapGroup:SetSize(122, 22)
	cheapGroup:SetPoint("RIGHT", row2, "RIGHT", -8, 0)
	cheapGroup:Hide()
	local maxLbl = H.makeFS(cheapGroup, 10, "regular", "LEFT")
	maxLbl:SetPoint("LEFT", cheapGroup, "LEFT", 0, 0)
	maxLbl:SetText("Max")
	v.cheapMaxLbl = maxLbl
	v.cheapMaxBox = H.makeNumericBox(cheapGroup, 38, 22, tostring(S.cheapMaxValue), function(txt)
		S.cheapMaxValue = H.safeNum(txt, C.DEFAULT_CHEAP_MAX_VALUE) or C.DEFAULT_CHEAP_MAX_VALUE
		local db = H.getDB()
		if type(db) == "table" then db.armoryCheapMax = S.cheapMaxValue end
		H.applyFiltersAndRender()
	end)
	v.cheapMaxBox:SetPoint("LEFT", maxLbl, "RIGHT", 4, 0)
	H.attachTooltip(v.cheapMaxBox, "Max Cheap AH Price", "Maximum Auction House buyout price shown in Cheap AH mode (default 5 Gold).", "ANCHOR_BOTTOM")
	v.cheapUnitBtn = H.makeBtn(cheapGroup, "Gold", 48, 22, "secondary", function()
		S.cheapUnit = (S.cheapUnit == "silver") and "gold" or "silver"
		local db = H.getDB()
		if type(db) == "table" then db.armoryCheapUnit = S.cheapUnit end
		H.applyFiltersAndRender()
	end, { pill = true, fontSize = 10 })
	v.cheapUnitBtn:SetPoint("LEFT", v.cheapMaxBox, "RIGHT", 4, 0)
	H.attachTooltip(v.cheapUnitBtn, "Price Unit", "Toggle Cheap AH cap between Gold and Silver.", "ANCHOR_BOTTOM")
	v.cheapGroup = cheapGroup

	local bisGroup = _G.CreateFrame("Frame", nil, row2)
	bisGroup:SetSize(164, 22)
	bisGroup:SetPoint("RIGHT", row2, "RIGHT", -8, 0)
	bisGroup:Hide()
	v.bisItemsBtn = H.makeBtn(bisGroup, "Items", 42, 22, "primary", function()
		S.bisSubMode = "items"
		H.applyFiltersAndRender()
	end, { pill = true, fontSize = 10 })
	v.bisItemsBtn:SetPoint("LEFT", bisGroup, "LEFT", 0, 0)
	H.attachTooltip(v.bisItemsBtn, "BiS Items", "Rank individual Best-in-Slot items for your active school.", "ANCHOR_BOTTOM")
	v.bisSetsBtn = H.makeBtn(bisGroup, "Gear Sets", 60, 22, "secondary", function()
		S.bisSubMode = "sets"
		H.applyFiltersAndRender()
	end, { pill = true, fontSize = 10 })
	v.bisSetsBtn:SetPoint("LEFT", v.bisItemsBtn, "RIGHT", 4, 0)
	H.attachTooltip(v.bisSetsBtn, "Forever Gear Sets", "Browse item sets and bonus thresholds (filtered by active slot if selected).", "ANCHOR_BOTTOM")
	v.bisWeightBtn = H.makeBtn(bisGroup, "Rating", 54, 22, "secondary", function()
		S.bisWeightMode = (S.bisWeightMode == "weighted") and "pure" or "weighted"
		S.bisSortCustomized = false
		H.applyFiltersAndRender()
	end, { pill = true, fontSize = 10 })
	v.bisWeightBtn:SetPoint("LEFT", v.bisSetsBtn, "RIGHT", 4, 0)
	H.attachTooltip(v.bisWeightBtn, "BiS Ranking Mode", "Rating: weights Hit, Crit, Haste, and Raid Trinket effects. Pure SP: ranks strictly by raw Spell/Attack Power.", "ANCHOR_BOTTOM")
	v.bisGroup = bisGroup

	v.wishlistClearBtn = H.makeBtn(row2, "Clear Wishlist", 92, 22, "secondary", function()
		if not S.confirmClearWishlist then
			S.confirmClearWishlist = true
			S.confirmClearAt = (type(_G.GetTime) == "function" and H.safeNum(_G.GetTime(), 0)) or 0
			S.confirmClearToken = (S.confirmClearToken or 0) + 1
			local tok = S.confirmClearToken
			H.updateControlsUI()
			if _G.C_Timer and type(_G.C_Timer.After) == "function" then
				_G.C_Timer.After(4.0, function()
					local now = (type(_G.GetTime) == "function" and H.safeNum(_G.GetTime(), 0)) or 0
					if S.confirmClearToken == tok and S.confirmClearWishlist and (now - (S.confirmClearAt or 0)) >= 3.5 then
						S.confirmClearWishlist = false
						H.updateControlsUI()
					end
				end)
			end
			return
		end
		S.confirmClearWishlist = false
		S.confirmClearToken = (S.confirmClearToken or 0) + 1
		if ns.ArmoryDB and type(ns.ArmoryDB.ClearWishlist) == "function" then
			pcall(ns.ArmoryDB.ClearWishlist, H.getCharKey())
		end
		S.wishSet = nil
		H.showToast("Armory Wishlist cleared.", "info")
		H.applyFiltersAndRender()
	end, { pill = true, fontSize = 9 })
	v.wishlistClearBtn:SetPoint("RIGHT", row2, "RIGHT", -8, 0)
	v.wishlistClearBtn:Hide()
	H.attachTooltip(v.wishlistClearBtn, "Clear Wishlist", "Click twice to clear all saved items, enchants, and sets from your character wishlist.", "ANCHOR_BOTTOMLEFT")

	-- Row 3: Sortable Table
	local cols = {}
	for i, col in ipairs(C.COLUMNS) do cols[i] = H.copyColumn(col) end
	local createTbl = (S.host and S.host.createSortableTable) or (ns.app and ns.app.ui and ns.app.ui.createSortableTable)
	if type(createTbl) == "function" then
		S.tbl = createTbl(right, C.TABLE_TOP, "armory", cols, H.bindRow, 0, {
			preserveCellColors = true,
			preparedCells = true,
			currencySection = "table_armory",
			emptyText = "No gear upgrades match your current filters. Click Scan AH at the Auction House or clear filters.",
		})
	else
		local headerBar = _G.CreateFrame("Frame", nil, right)
		headerBar:SetPoint("TOPLEFT", 6, C.TABLE_TOP)
		headerBar:SetPoint("TOPRIGHT", -18, C.TABLE_TOP)
		headerBar:SetHeight(26)
		local inset = _G.CreateFrame("Frame", nil, right)
		inset:SetPoint("TOPLEFT", 0, C.TABLE_TOP - 27)
		inset:SetPoint("BOTTOMRIGHT", 0, 0)
		local scrollBox = _G.CreateFrame("Frame", nil, inset)
		scrollBox:SetPoint("TOPLEFT", inset, "TOPLEFT", 6, -5)
		scrollBox:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -18, 6)
		if scrollBox.SetClipsChildren then scrollBox:SetClipsChildren(true) end
		scrollBox._frames = {}
		function scrollBox:ForEachFrame(fn)
			for _, fr in ipairs(self._frames) do
				if H.shown(fr) then fn(fr) end
			end
		end
		local emptyFs = scrollBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		emptyFs:SetPoint("CENTER", scrollBox, "CENTER", 0, 0)
		emptyFs:Hide()
		local tbl = {
			columns = cols,
			colX = {},
			headerBtns = {},
			headerBtnsByKey = {},
			headerBar = headerBar,
			inset = inset,
			scrollBox = scrollBox,
			emptyFs = emptyFs,
			rowHeight = 22,
			proportional = true,
			currencySection = "table_armory",
			updateHeaders = H.styleFallbackHeaders,
		}
		local x = 4
		for i, col in ipairs(cols) do
			tbl.colX[i] = x
			x = x + col.width + 5
			local btn = _G.CreateFrame("Button", nil, headerBar)
			btn:SetSize(col.width, 24)
			btn:SetPoint("LEFT", headerBar, "LEFT", tbl.colX[i], 1)
			btn.fs = H.makeFS(btn, 11, "regular", col.align or "LEFT")
			btn.fs:SetAllPoints()
			btn.fs:SetText(col.label)
			if not col.noSort then
				btn:SetScript("OnClick", function()
					local curCol, curAsc = H.resolveSort()
					if curCol == col.key then
						H.setSort(col.key, not curAsc)
					else
						H.setSort(col.key, col.defaultAsc == true)
					end
					H.applyFiltersAndRender()
				end)
			end
			tbl.headerBtns[i] = btn
			tbl.headerBtnsByKey[col.key] = btn
		end
		function tbl.setRows(list)
			list = list or {}
			if tbl.emptyFs then tbl.emptyFs:SetShown(#list == 0) end
			for idx = 1, max(#scrollBox._frames, #list) do
				local rowData = list[idx]
				local fr = scrollBox._frames[idx]
				if rowData then
					if not fr then
						fr = _G.CreateFrame("Button", nil, scrollBox)
						fr:SetSize(720, tbl.rowHeight)
						fr:SetPoint("TOPLEFT", scrollBox, "TOPLEFT", 0, -(idx - 1) * tbl.rowHeight)
						scrollBox._frames[idx] = fr
					end
					fr:Show()
					H.bindRow(fr, rowData)
				elseif fr then
					fr.data = nil
					fr:Hide()
				end
			end
		end
		S.tbl = tbl
	end

	S.tbl.currencySection = "table_armory"
	S.tbl.proportional = true
	S.tbl.headerBtnsByKey = S.tbl.headerBtnsByKey or {}
	for i, col in ipairs(S.tbl.columns or {}) do
		local hbtn = S.tbl.headerBtns and S.tbl.headerBtns[i]
		if hbtn then
			S.tbl.headerBtnsByKey[col.key] = hbtn
			hbtn._activeCol = col
			if hbtn.SetScript then
				hbtn:SetScript("OnEnter", function(self)
					local c = self._activeCol or col
					if not (c and c.hint and _G.GameTooltip) then return end
					_G.GameTooltip:SetOwner(self, "ANCHOR_TOP")
					_G.GameTooltip:AddLine(c.label or "", 1, 0.82, 0)
					_G.GameTooltip:AddLine(c.hint, 1, 1, 1, true)
					H.liftAndShowTooltip()
				end)
				hbtn:SetScript("OnLeave", H.hideTooltip)
			end
			if col.noSort and hbtn.SetScript then
				hbtn:SetScript("OnClick", nil)
			elseif hbtn.SetScript then
				hbtn:SetScript("OnClick", function()
					local curCol, curAsc = H.resolveSort()
					local modeKey = H.currentSortModeKey()
					local effKey = col.key
					if modeKey == "bis" and col.key == "totalPower" then
						effKey = (S.bisWeightMode == "pure") and "totalPower" or "bisScore"
					elseif modeKey == "cheap" and col.key == "costCopper" then
						effKey = "ahPrice"
					elseif modeKey == "sets" and col.key == "slotLabel" then
						effKey = "wornCount"
					end
					if curCol == effKey or H.headerSortCol(curCol) == col.key then
						H.setSort(effKey, not curAsc)
					else
						H.setSort(effKey, col.defaultAsc == true)
					end
					H.applyFiltersAndRender()
				end)
			end
		end
	end

	local emptyParent = (S.tbl and (S.tbl.scrollBox or S.tbl.inset)) or right
	v.emptyScanBtn = H.makeBtn(emptyParent, "Scan AH for Upgrades", 156, 26, "primary", function()
		H.runArmoryScanClick()
	end, { pill = true, fontSize = 10 })
	if S.tbl and S.tbl.emptyFs then
		v.emptyScanBtn:SetPoint("TOP", S.tbl.emptyFs, "BOTTOM", 0, -10)
	else
		v.emptyScanBtn:SetPoint("CENTER", emptyParent, "CENTER", 0, -24)
	end
	v.emptyScanBtn:Hide()
	H.attachTooltip(v.emptyScanBtn, "Scan AH for Upgrades", "Open the Auction House and scan equipment prices to find upgrades.", "ANCHOR_TOP")

	if S.tbl and S.tbl.inset then
		H.hookScript(S.tbl.inset, "OnSizeChanged", function(_, _, ih)
			if not (S.view and H.shown(S.view)) then return end
			local nh = H.safeNum(ih, 0) or 0
			if nh > 32 then
				H.snapScrollBoxHeight(nh)
			end
		end)
	end
	if S.tbl and S.tbl.scrollBox then
		H.hookScript(S.tbl.scrollBox, "OnSizeChanged", function(_, sbW)
			if not (S.view and H.shown(S.view)) then return end
			local nw = H.safeNum(sbW, 0) or 0
			if nw > 200 and abs(nw - (S.tbl._lastLayoutW or 0)) >= 2 then
				H.layoutTable(nw + 24, true)
			end
		end)
	end
	H.snapScrollBoxHeight()

	v.table = S.tbl
end

function H.applyPlateColors(btn, fillCol, strokeCol, hoverCol, pressedCol, textCol)
	if not btn then return end
	local plate = btn._mmPlate
	if type(plate) == "table" then
		-- Copy RGBA tables by value so PlateMethods:_paint() cannot mutate shared C.* constants in place
		if fillCol then
			plate._baseFill = { fillCol[1], fillCol[2], fillCol[3], fillCol[4] or 1 }
			plate.fillColor = plate._baseFill
		else
			plate._baseFill = nil
		end
		if strokeCol then
			plate._baseStroke = { strokeCol[1], strokeCol[2], strokeCol[3], strokeCol[4] or 1 }
			plate.strokeColor = plate._baseStroke
		else
			plate._baseStroke = nil
		end
		plate._hoverFill = hoverCol and { hoverCol[1], hoverCol[2], hoverCol[3], hoverCol[4] or 1 } or nil
		plate._pressedFill = pressedCol and { pressedCol[1], pressedCol[2], pressedCol[3], pressedCol[4] or 1 } or nil
		if plate.normal and plate.normal.SetColor and fillCol then
			plate.normal:SetColor(fillCol[1], fillCol[2], fillCol[3], fillCol[4] or 1)
			if plate.normal.SetShown then plate.normal:SetShown(true) end
		end
		if strokeCol then
			local st = plate.stroke or (plate._activeSurf and plate._activeSurf.stroke)
			if not st and plate._activeSurf then
				local T = H.getTheme()
				if T and type(T.RoundRect) == "function" and T.ASSETS then
					local strokeTex = (plate.shape == "pill" and T.ASSETS.pill_stroke) or T.ASSETS.glass_r8_stroke
					if strokeTex then
						st = T.RoundRect(btn, btn, "BORDER", 0, plate.cornerSize or 8, 0,
							strokeCol[1], strokeCol[2], strokeCol[3], strokeCol[4] or 1, strokeTex)
						plate._activeSurf.stroke = st
					end
				end
			end
			if st then
				plate.stroke = st
				plate.hasStroke = true
				if st.SetColor then st:SetColor(strokeCol[1], strokeCol[2], strokeCol[3], strokeCol[4] or 1) end
				if st.SetShown then st:SetShown(true) end
			end
		end
		if plate.hover and plate.hover.SetColor then
			plate.hover:SetColor(1, 1, 1, 0.10)
		end
	end
	if btn.fs and btn.fs.SetTextColor and textCol then
		btn.fs:SetTextColor(textCol[1], textCol[2], textCol[3], textCol[4] or 1)
	end
end

function H.styleScanActionButton(btn, isScanning, pal)
	if not btn then return end
	if isScanning then
		H.setBtnVariant(btn, "secondary")
		btn._isScanActionPrimary = false
		return
	end
	H.setBtnVariant(btn, "primary")
	btn._isScanActionPrimary = true
	pal = pal or H.getPalette()
	local T = H.getTheme()
	local isCustom = T and type(T.IsCustomSkin) == "function" and T.IsCustomSkin()
	local isLight = (pal and pal.mode == "light")
	if isCustom then
		local fb = (pal and pal.frameBorder) or { 0.83, 0.64, 0.24, 1 }
		H.applyPlateColors(
			btn,
			{ 0.10, 0.46, 0.26, 0.98 },
			{ fb[1], fb[2], fb[3], 0.95 },
			{ 0.14, 0.56, 0.32, 1.0 },
			{ 0.07, 0.36, 0.20, 1.0 },
			{ 0.98, 0.97, 0.92, 1 }
		)
	elseif isLight then
		H.applyPlateColors(
			btn,
			{ 0.08, 0.52, 0.28, 0.98 },
			{ 0.05, 0.38, 0.20, 0.72 },
			{ 0.11, 0.60, 0.34, 1.0 },
			{ 0.06, 0.42, 0.22, 1.0 },
			{ 1, 1, 1, 1 }
		)
	else
		H.applyPlateColors(
			btn,
			{ 0.11, 0.58, 0.34, 0.98 },
			{ 0.34, 0.90, 0.56, 0.55 },
			{ 0.15, 0.68, 0.40, 1.0 },
			{ 0.08, 0.46, 0.27, 1.0 },
			{ 1, 1, 1, 1 }
		)
	end
end

function H.stylePresetButton(btn, isActive, pal)
	if not btn then return end
	local on = (isActive == true)
	btn._isActivePreset = on
	H.setBtnActive(btn, on)
	if not on then
		H.setBtnVariant(btn, "secondary")
		return
	end
	pal = pal or H.getPalette()
	local T = H.getTheme()
	local isCustom = T and type(T.IsCustomSkin) == "function" and T.IsCustomSkin()
	local isLight = (pal and pal.mode == "light")
	local ac = (pal and pal.accentBlue) or { 0.20, 0.62, 1.0, 1 }
	if isCustom then
		local fb = (pal and pal.frameBorder) or { 0.83, 0.64, 0.24, 1 }
		local g = (pal and pal.gold) or { 0.98, 0.83, 0.32, 1 }
		H.applyPlateColors(
			btn,
			{ 0.16, 0.28, 0.22, 0.98 },
			{ fb[1], fb[2], fb[3], 0.96 },
			{ 0.20, 0.34, 0.27, 1.0 },
			{ 0.12, 0.22, 0.17, 1.0 },
			{ g[1], g[2], g[3], 1 }
		)
	elseif isLight then
		H.applyPlateColors(
			btn,
			{ ac[1], ac[2], ac[3], 0.14 },
			{ ac[1], ac[2], ac[3], 0.72 },
			{ ac[1], ac[2], ac[3], 0.22 },
			{ ac[1], ac[2], ac[3], 0.28 },
			{ 0.02, 0.34, 0.74, 1 }
		)
	else
		H.applyPlateColors(
			btn,
			{ ac[1], ac[2], ac[3], 0.22 },
			{ ac[1], ac[2], ac[3], 0.78 },
			{ ac[1], ac[2], ac[3], 0.30 },
			{ ac[1], ac[2], ac[3], 0.36 },
			{ 0.95, 0.97, 1.0, 1 }
		)
	end
end

function H.updateResetPreviewStyle(pal)
	local btn = S.view and S.view.resetPreviewBtn
	if not btn then return end
	pal = pal or H.getPalette()
	local isPreviewing = (S.previewLink ~= nil and S.previewLink ~= "")
	btn._isPreviewActive = isPreviewing
	local T = H.getTheme()
	local isCustom = T and type(T.IsCustomSkin) == "function" and T.IsCustomSkin()
	if isPreviewing then
		if isCustom then
			local fb = (pal and pal.frameBorder) or { 0.83, 0.64, 0.24, 1 }
			H.applyPlateColors(
				btn,
				{ 0.52, 0.30, 0.06, 0.98 },
				{ fb[1], fb[2], fb[3], 0.98 },
				{ 0.24, 0.22, 0.16, 0.98 },
				{ 0.16, 0.14, 0.10, 0.98 },
				{ 1.0, 0.98, 0.92, 1 }
			)
		else
			local ac = (pal and pal.accentBlue) or { 0.20, 0.62, 1.0, 1 }
			H.applyPlateColors(
				btn,
				{ ac[1], ac[2], ac[3], 0.96 },
				{ 0.68, 0.86, 1.0, 0.85 },
				{ 0.18, 0.26, 0.36, 0.98 },
				{ 0.12, 0.17, 0.24, 0.98 },
				{ 1, 1, 1, 1 }
			)
		end
	else
		H.styleObsidianButton(btn, pal, C.WARDROBE_BTN_TEXT_MUTED)
	end
end

function H.styleObsidianButton(btn, pal, textCol)
	if not btn then return end
	H.applyPlateColors(
		btn,
		C.WARDROBE_BTN_FILL,
		C.WARDROBE_BTN_STROKE,
		C.WARDROBE_BTN_HOVER,
		C.WARDROBE_BTN_PRESSED,
		textCol or C.WARDROBE_BTN_TEXT
	)
end

function H.applyTheme()
	local v = S.view
	if not v then return end
	local pal = H.getPalette()
	local T = H.getTheme()
	local isCustom = T and type(T.IsCustomSkin) == "function" and T.IsCustomSkin()
	local isLight = (pal and pal.mode == "light")
	for _, pane in ipairs({ v.leftPane, v.compactStrip, v.rightPane }) do
		if pane and pane._card and pane._card.UpdateTheme then
			pane._card:UpdateTheme()
		end
	end
	if v.leftPane and v.leftPane._card then
		local lc = v.leftPane._card
		if isCustom then
			if lc.SetFill then lc:SetFill(0.07, 0.04, 0.03, 0.98) end
			if lc.SetStroke then lc:SetStroke(0.28, 0.19, 0.10, 0.55) end
		else
			if lc.SetFill then lc:SetFill(0.10, 0.06, 0.04, 1.0) end
			if lc.SetStroke then lc:SetStroke(0.26, 0.19, 0.13, isLight and 0.65 or 0.50) end
		end
	end
	if v.obsidianBg then
		if v.obsidianBg.SetColor then
			v.obsidianBg:SetColor(C.OBSIDIAN_BG[1], C.OBSIDIAN_BG[2], C.OBSIDIAN_BG[3], C.OBSIDIAN_BG[4])
		elseif v.obsidianBg.SetColorTexture then
			v.obsidianBg:SetColorTexture(C.OBSIDIAN_BG[1], C.OBSIDIAN_BG[2], C.OBSIDIAN_BG[3], C.OBSIDIAN_BG[4])
		end
	end
	if v.wardrobeBg and v.wardrobeBg.SetVertexColor then
		v.wardrobeBg:SetVertexColor(1, 1, 1, 1)
	end
	for _, wTex in ipairs({ v.hdrBg, v.stageBg, v.weaponWoodBg, v.weaponCurtainL, v.weaponCurtainR, v.statsDrawerBg }) do
		if wTex and wTex.SetVertexColor then
			wTex:SetVertexColor(1, 1, 1, 1)
		end
	end
	if v.weaponTray then
		if v.weaponTray.trayBg then
			if v.weaponTray.trayBg.SetColor then
				v.weaponTray.trayBg:SetColor(C.WARDROBE_PILL_BG[1], C.WARDROBE_PILL_BG[2], C.WARDROBE_PILL_BG[3], C.WARDROBE_PILL_BG[4])
			elseif v.weaponTray.trayBg.SetColorTexture then
				v.weaponTray.trayBg:SetColorTexture(C.WARDROBE_PILL_BG[1], C.WARDROBE_PILL_BG[2], C.WARDROBE_PILL_BG[3], C.WARDROBE_PILL_BG[4])
			end
		end
		if v.weaponTray.trayStroke and v.weaponTray.trayStroke.SetColor then
			v.weaponTray.trayStroke:SetColor(C.WARDROBE_PILL_STROKE[1], C.WARDROBE_PILL_STROKE[2], C.WARDROBE_PILL_STROKE[3], C.WARDROBE_PILL_STROKE[4])
		end
	end
	if v.wardrobeFrame and v.wardrobeFrame.SetVertexColor then
		v.wardrobeFrame:SetVertexColor(1, 1, 1, 1)
	end
	if v.wardrobeDivider and v.wardrobeDivider.SetVertexColor then
		v.wardrobeDivider:SetVertexColor(1, 1, 1, 1)
	end
	if v.leftHdrSep and v.leftHdrSep.SetColorTexture then
		v.leftHdrSep:SetColorTexture(0.42, 0.28, 0.14, 0.50)
	end
	if v.combatStatsBtn then
		local cbtn = v.combatStatsBtn
		if cbtn.pillBg then
			if cbtn.pillBg.SetColor then
				cbtn.pillBg:SetColor(C.WARDROBE_PILL_BG[1], C.WARDROBE_PILL_BG[2], C.WARDROBE_PILL_BG[3], C.WARDROBE_PILL_BG[4])
			elseif cbtn.pillBg.SetColorTexture then
				cbtn.pillBg:SetColorTexture(C.WARDROBE_PILL_BG[1], C.WARDROBE_PILL_BG[2], C.WARDROBE_PILL_BG[3], C.WARDROBE_PILL_BG[4])
			end
		end
		if cbtn.pillStroke and cbtn.pillStroke.SetColor then
			cbtn.pillStroke:SetColor(C.WARDROBE_PILL_STROKE[1], C.WARDROBE_PILL_STROKE[2], C.WARDROBE_PILL_STROKE[3], C.WARDROBE_PILL_STROKE[4])
		end
	end
	H.styleObsidianButton(v.schoolBtn, pal)
	H.updateResetPreviewStyle(pal)
	local sep = pal.separator or { 0.45, 0.45, 0.50, 0.35 }
	for _, s in ipairs({ v.row1Sep, v.row2Sep }) do
		if s and s.SetColorTexture then
			s:SetColorTexture(sep[1], sep[2], sep[3], (sep[4] or 0.35) * 0.65)
		end
	end
	if v.row1NavSep and v.row1NavSep.SetColorTexture then
		local nsep = (isCustom and pal.frameBorder) or pal.borderStrong or sep
		v.row1NavSep:SetColorTexture(nsep[1], nsep[2], nsep[3], isLight and 0.55 or (isCustom and 0.65 or 0.42))
	end
	for _, box in ipairs({ v.minLvBox, v.maxLvBox, v.cheapMaxBox }) do
		if box then
			H.setTextColor(box, pal.text)
			if box._bg and box._bg.UpdateTheme then box._bg:UpdateTheme() end
			if isLight and not isCustom and box._bg then
				if box._bg.SetFill then box._bg:SetFill(1.0, 1.0, 1.0, 0.98) end
				if box._bg.SetStroke then box._bg:SetStroke(0.64, 0.68, 0.74, 0.95) end
			end
			if box.placeholderFs then
				local mc = pal.textMuted or pal.textSecondary or { 0.55, 0.58, 0.64, 1 }
				box.placeholderFs:SetTextColor(mc[1], mc[2], mc[3], isLight and 0.86 or 0.90)
				if box.UpdatePlaceholder then box:UpdatePlaceholder() end
			end
		end
	end
	for _, cb in ipairs({ v.upgradesCheck, v.includeEnchantsCheck }) do
		if cb then H.paintCheckBox(cb) end
	end
	local playerLv = H.getPlayerLevel()
	H.stylePresetButton(v.myLvlBtn, S.minLv == 1 and S.maxLv == playerLv, pal)
	H.stylePresetButton(v.allLvlBtn, S.minLv == nil and S.maxLv == nil, pal)
	local scanSt = ns.MarketScan and type(ns.MarketScan.GetState) == "function" and ns.MarketScan.GetState() or nil
	local isScanning = (type(scanSt) == "table" and scanSt.active == true)
	H.styleScanActionButton(v.scanBtn, isScanning, pal)
	H.styleScanActionButton(v.emptyScanBtn, isScanning, pal)
	if v.charSubFs then v.charSubFs:SetTextColor(0.95, 0.92, 0.86, 1) end
	if v.powerReadoutFs then v.powerReadoutFs:SetTextColor(0.88, 0.82, 0.72, 1) end
	if v.combatStatsFs then v.combatStatsFs:SetTextColor(0.82, 0.72, 0.54, 1) end
	if v.compactPowerFs then H.setTextColor(v.compactPowerFs, H.goldInk(pal)) end
	if v.enchantBannerFs then H.setTextColor(v.enchantBannerFs, H.goldInk(pal)) end
	if v.previewFs then H.setTextColor(v.previewFs, { 0.98, 0.88, 0.45, 1 }) end
	for _, fs in ipairs({ v.lvLbl, v.lvDashFs, v.upgradesLbl, v.includeEnchantsLbl, v.cheapMaxLbl }) do
		if fs then H.setTextColor(fs, pal.textSecondary or pal.text) end
	end
	H.themeColumnPopover()
	if H.shown(v) then
		H.updatePaperDoll()
	end
	H.updateTableHeaders()
	if S.tbl and S.tbl.scrollBox and S.tbl.scrollBox.ForEachFrame then
		S.tbl.scrollBox:ForEachFrame(function(r)
			if r.data then H.bindRow(r, r.data) end
		end)
	end
end

---------------------------------------------------------------------------------------------------
-- Public Provider Contract & Interactive Methods
---------------------------------------------------------------------------------------------------

function A.GetView()
	return S.view
end

function A.GetSidebarControls()
	return {}
end

function A.CloseModals()
	if S.view and S.view.colSettingsPopover and H.shown(S.view.colSettingsPopover) then
		S.view.colSettingsPopover:Hide()
	end
	local T = H.getTheme()
	if T and type(T.CloseDropDown) == "function" then
		pcall(T.CloseDropDown)
	end
	H.hideTooltip()
end

function A.Invalidate()
	H.cancelCatalogBuild()
	S.catalogSig = nil
	S.catalogBaseSig = nil
	S.catalogResult = nil
	S.equipped = nil
	S.equippedSchool = nil
	S.equipDirty = false
	S.wearContextDirty = false
	S.setRowsCache = nil
	S.enchantRowsCache = nil
	S.wishSet = nil
	S.paperDollDirty = true
	S.dataEpoch = S.dataEpoch + 1
end

function A.OnEquipmentChanged()
	S.setRowsCache = nil
	S.enchantRowsCache = nil
	S.equipped = nil
	S.equippedSchool = nil
	if S.view and H.shown(S.view) then
		if S.catalogResult then
			S.equipDirty = true
			H.flushEquipDirty()
			H.refreshModelUnit()
			H.updatePaperDoll()
			H.applyFiltersAndRender()
		else
			if S.catalogBuilding then
				S.equipDirty = true
			end
			H.refreshModelUnit()
			H.updatePaperDoll()
		end
	else
		S.equipDirty = true
	end
end

function A.OnWearContextChanged(kind)
	if S.view and H.shown(S.view) then
		if kind == "level" then
			H.updatePaperDoll()
		end
		if S.wearScope == "now" then
			H.applyFiltersAndRender()
		end
	else
		S.wearContextDirty = true
	end
end

function A.SetWearScope(scopeKey)
	local nextScope = H.normalizeWearScope(scopeKey)
	S.wearScope = nextScope
	local db = H.getDB()
	if type(db) == "table" then
		db.armoryWearScope = nextScope
	end
	S._lastLoadedDbWearScope = nextScope
	S.wearScopeLoaded = true
	S.setRowsCache = nil
	H.applyFiltersAndRender()
end

function A.SetIncludeEnchants(enabled)
	local nextOn = (enabled ~= false)
	S.includeEnchants = nextOn
	local db = H.getDB()
	if type(db) == "table" then
		db.armoryIncludeEnchants = nextOn
	end
	S._lastLoadedDbIncludeEnchants = nextOn
	S.includeEnchantsLoaded = true
	S.setRowsCache = nil
	S.paperDollDirty = true
	H.recomputeEnchantDeltasInPlace()
	H.applyFiltersAndRender()
end

function A.OnScanStateChanged(marketState)
	if S.view and H.shown(S.view) then
		H.syncScanStatus(marketState)
	end
end

function A.ResetFilters()
	S.selectedSlotID = nil
	S.enchantSlotID = nil
	S.preEnchantSlotID = nil
	S.minLv = nil
	S.maxLv = nil
	S.source = "all"
	S.upgradesOnlyByMode = { upgrades = true, cheap = false, bis = false, wishlist = false }
	S.upgradesOnly = (S.mode == "upgrades")
	S.wearScope = "able"
	S._lastLoadedDbWearScope = "able"
	S.wearScopeLoaded = true
	S.includeEnchants = true
	S._lastLoadedDbIncludeEnchants = true
	S.includeEnchantsLoaded = true
	S.setRowsCache = nil
	S.cheapMaxValue = C.DEFAULT_CHEAP_MAX_VALUE
	S.cheapUnit = C.DEFAULT_CHEAP_UNIT
	S.confirmClearWishlist = false
	local db = H.getDB()
	if type(db) == "table" then
		db.armoryWearScope = "able"
		db.armoryIncludeEnchants = true
		db.armoryCheapMax = nil
		db.armoryCheapUnit = nil
	end
	S.paperDollDirty = true
	H.recomputeEnchantDeltasInPlace()
	local v = S.view
	if v then
		if v.minLvBox then
			v.minLvBox._lastCommitted = ""
			v.minLvBox:SetText("")
		end
		if v.maxLvBox then
			v.maxLvBox._lastCommitted = ""
			v.maxLvBox:SetText("")
		end
		if v.cheapMaxBox then
			local cStr = tostring(S.cheapMaxValue)
			v.cheapMaxBox._lastCommitted = cStr
			v.cheapMaxBox:SetText(cStr)
		end
	end
	local ctx = S.latest or S.host
	if type(ctx) == "table" and type(ctx.clearHostSearch) == "function" then
		pcall(ctx.clearHostSearch)
	elseif S.view and H.shown(S.view) then
		H.applyFiltersAndRender()
	end
end

function A.SetSchool(schoolKey)
	if type(schoolKey) ~= "string" or schoolKey == "" then return end
	S.school = schoolKey
	S.schoolUserSet = true
	local ck = H.getCharKey()
	if ck and ck ~= "" then
		S.schoolLoadedKey = ck
	end
	local db = H.getDB()
	if type(db) == "table" then
		if type(db.armorySchool) ~= "table" then db.armorySchool = {} end
		db.armorySchool[ck] = schoolKey
	end
	A.Invalidate()
	H.applyColumnConfig(db)
	H.applyFiltersAndRender()
end

function A.SetMode(modeKey)
	if type(modeKey) ~= "string" or modeKey == "" then return end
	S.mode = modeKey
	if S.enchantSlotID ~= nil then
		S.enchantSlotID = nil
		if S.preEnchantSlotID ~= nil then
			S.selectedSlotID = S.preEnchantSlotID
			S.preEnchantSlotID = nil
		end
	end
	S.upgradesOnly = (S.upgradesOnlyByMode[modeKey] == true)
	S.confirmClearWishlist = false
	H.applyFiltersAndRender()
end

function A.SelectSlot(slotID)
	if S.enchantSlotID ~= nil then
		S.enchantSlotID = nil
		S.preEnchantSlotID = nil
	end
	if S.selectedSlotID == slotID then
		S.selectedSlotID = nil
	else
		S.selectedSlotID = slotID
	end
	H.applyFiltersAndRender()
end

function A.SelectEnchantSlot(slotID)
	if S.enchantSlotID == slotID then
		S.enchantSlotID = nil
		if S.preEnchantSlotID ~= nil then
			S.selectedSlotID = S.preEnchantSlotID
			S.preEnchantSlotID = nil
		end
	else
		if S.enchantSlotID == nil then
			S.preEnchantSlotID = S.selectedSlotID
		end
		S.enchantSlotID = slotID
	end
	H.applyFiltersAndRender()
end

function A.ToggleColumnSettings(force)
	local pop = H.ensureColumnPopover()
	if not pop then return false end
	local want = force
	if want == nil then want = not H.shown(pop) end
	if want then
		local T = H.getTheme()
		if T and type(T.CloseDropDown) == "function" then
			pcall(T.CloseDropDown)
		end
		H.refreshColumnPopover()
		H.themeColumnPopover()
		if pop._catcher and pop._catcher.Show then pop._catcher:Show() end
		pop:Show()
	else
		pop:Hide()
	end
	return H.shown(pop)
end

function A.SetColumnVisible(key, visible)
	local db = H.getDB()
	local cfg, byKey = H.normalizeColumnConfig(db)
	if not byKey[key] or byKey[key].locked then return end
	cfg.hidden[key] = (not visible) and true or nil
	S.colConfigRev = S.colConfigRev + 1
	H.applyColumnConfig(db)
	H.refreshColumnPopover()
end

function A.MoveColumn(key, delta)
	local db = H.getDB()
	local cfg, byKey = H.normalizeColumnConfig(db)
	if not byKey[key] or byKey[key].locked then return end
	local idx
	for i, k in ipairs(cfg.order) do
		if k == key then idx = i; break end
	end
	if not idx then return end
	local dst = idx + (delta or 0)
	if dst < 2 or dst > #cfg.order then return end
	cfg.order[idx], cfg.order[dst] = cfg.order[dst], cfg.order[idx]
	S.colConfigRev = S.colConfigRev + 1
	H.applyColumnConfig(db)
	H.refreshColumnPopover()
end

function A.ResetColumns()
	local db = H.getDB()
	if type(db) == "table" then
		db.armoryColumns = nil
	else
		S.fallbackColConfig = { order = {}, hidden = {} }
		for i, col in ipairs(C.COLUMNS) do
			S.fallbackColConfig.order[i] = col.key
			if col.defaultHidden then S.fallbackColConfig.hidden[col.key] = true end
		end
	end
	S.colConfigRev = S.colConfigRev + 1
	H.applyColumnConfig(db)
	H.refreshColumnPopover()
end

function A.Layout(w, h, deferScrollRefresh)
	local v = S.view
	if not v then return end
	local width = H.safeNum(w, nil) or (v.GetWidth and H.safeNum(v:GetWidth(), 0)) or 1080
	if width <= 0 then width = 1080 end
	local height = H.safeNum(h, nil) or (v.GetHeight and H.safeNum(v:GetHeight(), 0)) or 0
	if height > 120 then S.lastViewH = height end

	local compact = (width < C.SPLIT_BREAKPOINT)
	S.isCompact = compact
	if v.row1NavSep then
		v.row1NavSep:SetShown(not compact)
	end
	if v.enchantsQuickBtn then
		v.enchantsQuickBtn:SetShown(not compact)
	end
	local rightW
	if compact then
		if v.leftPane then v.leftPane:Hide() end
		if v.compactStrip then
			v.compactStrip:Show()
			local avail = max(200, width - 190)
			local step = floor(avail / #C.STAT_SLOTS)
			local btnSz = max(12, min(28, step - 2))
			for idx, spec in ipairs(C.STAT_SLOTS) do
				local sb = v.compactSlotButtons and v.compactSlotButtons[spec.id]
				if sb then
					sb:SetSize(btnSz, btnSz)
					sb:ClearAllPoints()
					sb:SetPoint("LEFT", v.compactStrip, "LEFT", 106 + (idx - 1) * step, 0)
				end
			end
		end
		if v.rightPane then
			v.rightPane:ClearAllPoints()
			v.rightPane:SetPoint("TOPLEFT", v, "TOPLEFT", 0, -(C.COMPACT_STRIP_H + 6))
			v.rightPane:SetPoint("BOTTOMRIGHT", v, "BOTTOMRIGHT", 0, 0)
		end
		rightW = width
	else
		if v.compactStrip then v.compactStrip:Hide() end
		if v.leftPane then
			v.leftPane:Show()
			v.leftPane:SetWidth(C.LEFT_PANE_W)
			H.layoutLeftPane(h)
		end
		if v.rightPane then
			v.rightPane:ClearAllPoints()
			v.rightPane:SetPoint("TOPLEFT", v, "TOPLEFT", C.LEFT_PANE_W + C.PANE_GAP, 0)
			v.rightPane:SetPoint("BOTTOMRIGHT", v, "BOTTOMRIGHT", 0, 0)
		end
		rightW = max(360, width - C.LEFT_PANE_W - C.PANE_GAP)
	end
	if v.flipperQuickBtn then
		v.flipperQuickBtn:ClearAllPoints()
		if compact then
			local anchor = (v.modeTabs and v.modeTabs.wishlist) or v.row1NavSep or v.enchantsQuickBtn
			if anchor then
				v.flipperQuickBtn:SetPoint("LEFT", anchor, "RIGHT", 6, 0)
			end
			v.flipperQuickBtn:SetShown(rightW >= 520)
		else
			if v.enchantsQuickBtn then
				v.flipperQuickBtn:SetPoint("LEFT", v.enchantsQuickBtn, "RIGHT", 6, 0)
			end
			v.flipperQuickBtn:SetShown(rightW >= 580)
		end
	end
	if v.scanAgePill and v.scanAgePill.frame and v.scanAgePill.frame.SetShown then
		v.scanAgePill.frame:SetShown(rightW >= 710)
	end
	H.layoutRow2(rightW)
	H.snapScrollBoxHeight()
	H.layoutTable(rightW, deferScrollRefresh)
end

local function syncSavedPrefsFromDB(db)
	if type(db) ~= "table" then return end
	if not S.wearScopeLoaded or db.armoryWearScope == nil or db.armoryWearScope ~= S._lastLoadedDbWearScope then
		H.loadPersistedWearScope(db)
	end
	local wantInc = (db.armoryIncludeEnchants ~= false)
	if not S.includeEnchantsLoaded or wantInc ~= S._lastLoadedDbIncludeEnchants then
		local prevInc = S.includeEnchants
		H.loadPersistedIncludeEnchants(db)
		if prevInc ~= S.includeEnchants then
			S.setRowsCache = nil
			if S.catalogResult then
				H.recomputeEnchantDeltasInPlace()
			end
		end
	end
	if H.safeNum(db.armoryCheapMax, nil) ~= nil then
		S.cheapMaxValue = H.safeNum(db.armoryCheapMax, C.DEFAULT_CHEAP_MAX_VALUE)
		if S.view and S.view.cheapMaxBox and S.view.cheapMaxBox.SetText then
			local cStr = tostring(S.cheapMaxValue)
			S.view.cheapMaxBox._lastCommitted = cStr
			S.view.cheapMaxBox:SetText(cStr)
		end
	end
	if db.armoryCheapUnit == "silver" or db.armoryCheapUnit == "gold" then
		S.cheapUnit = db.armoryCheapUnit
	end
	if S.appliedColDB ~= db then
		S.colConfigRev = S.colConfigRev + 1
	end
end

function A.ReloadSavedPrefs(dbArg, charKeyArg)
	if H.readable(charKeyArg) and type(charKeyArg) == "string" and charKeyArg ~= "" then
		S.cachedCharKey = charKeyArg
	end
	local db = (type(dbArg) == "table") and dbArg or H.getDB()
	syncSavedPrefsFromDB(db)
	local effSchool = H.resolveDefaultSchool(db)
	if S.view and (S.appliedColRev ~= S.colConfigRev or S.appliedSchool ~= effSchool) then
		H.applyColumnConfig(db)
	end
end

function A.Refresh(ctx)
	if not S.view then return end
	if type(ctx) == "table" then S.latest = ctx end
	S.wishSet = nil
	local db = H.getDB(ctx)
	syncSavedPrefsFromDB(db)
	if S.appliedColRev ~= S.colConfigRev or S.appliedSchool ~= H.resolveDefaultSchool(db) then
		H.applyColumnConfig(db)
	end
	H.applyFiltersAndRender()
end

function A.Create(parent, ctx)
	if S.view then
		if type(ctx) == "table" then
			S.host = ctx
			S.latest = ctx
		end
		return S.view
	end
	S.host = ctx or {}
	S.latest = ctx or {}
	local dbInit = H.getDB(ctx)
	H.loadPersistedWearScope(dbInit)
	H.loadPersistedIncludeEnchants(dbInit)
	if type(dbInit) == "table" then
		if H.safeNum(dbInit.armoryCheapMax, nil) ~= nil then
			S.cheapMaxValue = H.safeNum(dbInit.armoryCheapMax, C.DEFAULT_CHEAP_MAX_VALUE)
		end
		if dbInit.armoryCheapUnit == "silver" or dbInit.armoryCheapUnit == "gold" then
			S.cheapUnit = dbInit.armoryCheapUnit
		end
	end
	local T = H.getTheme(ctx)

	local v = _G.CreateFrame("Frame", nil, parent)
	v:SetAllPoints(parent)
	v:Hide()
	S.view = v

	H.buildLeftPane(v, T)
	H.buildCompactStrip(v, T)
	H.buildRightPane(v, T)

	local testHandles = {
		modeTabs = v.modeTabs,
		row1NavSep = v.row1NavSep,
		enchantsQuickBtn = v.enchantsQuickBtn,
		flipperQuickBtn = v.flipperQuickBtn,
		slotButtons = v.slotButtons,
		compactSlotButtons = v.compactSlotButtons,
		compactEnchBtn = v.compactEnchBtn,
		enchantBtns = v.enchantBtns,
		enchantBanner = v.enchantBanner,
		backToGearBtn = v.backToGearBtn,
		gearFilterGroup = v.gearFilterGroup,
		colsBtn = v.colsBtn,
		colsPopover = nil, -- built lazily on first open
		schoolBtn = v.schoolBtn,
		scanBtn = v.scanBtn,
		scanAgePill = v.scanAgePill,
		allSlotsBtn = v.allSlotsBtn,
		resetPreviewBtn = v.resetPreviewBtn,
		emptyScanBtn = v.emptyScanBtn,
		minLvBox = v.minLvBox,
		maxLvBox = v.maxLvBox,
		myLvlBtn = v.myLvlBtn,
		allLvlBtn = v.allLvlBtn,
		sourceBtn = v.sourceBtn,
		upgradesCheck = v.upgradesCheck,
		upgradesLbl = v.upgradesLbl,
		includeEnchantsCheck = v.includeEnchantsCheck,
		includeEnchantsLbl = v.includeEnchantsLbl,
		wearScopeBtn = v.wearScopeBtn,
		cheapMaxBox = v.cheapMaxBox,
		cheapUnitBtn = v.cheapUnitBtn,
		bisItemsBtn = v.bisItemsBtn,
		bisSetsBtn = v.bisSetsBtn,
		bisWeightBtn = v.bisWeightBtn,
		wishlistClearBtn = v.wishlistClearBtn,
		model = v.model,
		modelStage = v.modelStage,
		previewOverlay = v.previewOverlay,
		previewAnalyzeBtn = v.previewAnalyzeBtn,
		previewFs = v.previewFs,
		charHeaderFs = v.charHeaderFs,
		charSubFs = v.charSubFs,
		powerReadoutFs = v.powerReadoutFs,
		compactSchoolBtn = v.compactSchoolBtn,
		compactPowerFs = v.compactPowerFs,
		statsPanel = v.statsPanel,
		weaponPanel = v.weaponPanel,
		weaponTray = v.weaponTray,
		statTiles = v.statTiles,
		combatStatsBtn = v.combatStatsBtn,
		combatStatsFs = v.combatStatsFs,
		obsidianBg = v.obsidianBg,
		wardrobeBg = v.wardrobeBg,
		wardrobeFrame = v.wardrobeFrame,
		wardrobeFrameOverlay = v.wardrobeFrameOverlay,
		wardrobeDivider = v.wardrobeDivider,
		leftPane = v.leftPane,
		rightPane = v.rightPane,
		row2 = v.row2,
		compactStrip = v.compactStrip,
		table = S.tbl,
		state = S,
		sortLocalRows = H.sortLocalRows,
		slotLabelForRow = H.slotLabelForRow,
		resolveOwnedItemIDs = H.resolveOwnedItemIDs,
		fitNameWithTags = H.fitNameWithTags,
		truncateHeaderFS = H.truncateHeaderFS,
		updateSlotSelectionRings = H.updateSlotSelectionRings,
		updatePaperDoll = H.updatePaperDoll,
		actionKindForRow = H.actionKindForRow,
		isWishlisted = H.isWishlisted,
		wishlistKeysForRow = H.wishlistKeysForRow,
		showRowTooltip = H.showRowTooltip,
	}
	v._test = testHandles
	A._test = testHandles

	-- Strictly filtered GET_ITEM_INFO_RECEIVED + zero-rebuild live character stat events
	-- Registered only while the Armory view is shown (OnShow/OnHide) to avoid hidden-tab dispatch.
	local function registerLiveEvents()
		if S.liveEventsRegistered or not v.RegisterEvent then return end
		S.liveEventsRegistered = true
		pcall(v.RegisterEvent, v, "GET_ITEM_INFO_RECEIVED")
		for evName in pairs(C.STAT_EVENTS) do
			if C.UNIT_STAT_EVENTS[evName] and type(v.RegisterUnitEvent) == "function" then
				pcall(v.RegisterUnitEvent, v, evName, "player")
			else
				pcall(v.RegisterEvent, v, evName)
			end
		end
	end
	local function unregisterLiveEvents()
		if not S.liveEventsRegistered or not v.UnregisterEvent then return end
		S.liveEventsRegistered = false
		pcall(v.UnregisterEvent, v, "GET_ITEM_INFO_RECEIVED")
		for evName in pairs(C.STAT_EVENTS) do
			pcall(v.UnregisterEvent, v, evName)
		end
	end
	v:SetScript("OnEvent", function(_, event, arg1, arg2)
		if C.STAT_EVENTS[event] then
			if not H.isActive() then return end
			if C.UNIT_STAT_EVENTS[event] and arg1 ~= nil then
				if not H.readable(arg1) or arg1 ~= "player" then return end
			end
			if _G.C_Timer and type(_G.C_Timer.After) == "function" then
				if not S._statUpdatePending then
					S._statUpdatePending = true
					_G.C_Timer.After(0.15, function()
						S._statUpdatePending = nil
						if H.isActive() then
							H.updateCharacterStats()
						end
					end)
				end
			else
				H.updateCharacterStats()
			end
			return
		end
		if event ~= "GET_ITEM_INFO_RECEIVED" then return end
		local itemID, success = arg1, arg2
		if not H.readable(itemID) or not H.readable(success) then return end
		if type(itemID) ~= "number" then return end
		local id = floor(itemID)
		if success ~= true then
			S.requestedItemIDs[id] = nil
			S.requestedLiveStatIDs[id] = nil
			return
		end
		if not S.requestedItemIDs[id] then return end
		S.requestedItemIDs[id] = nil
		S.pendingItemInfoIDs[id] = true
		if not H.isActive() then return end
		if S.itemInfoPending then return end
		S.itemInfoPending = true
		local afterFn = _G.C_Timer and _G.C_Timer.After
		if type(afterFn) == "function" then
			afterFn(0.2, function()
				S.itemInfoPending = false
				if H.isActive() and S.view and H.shown(S.view) then
					local batch = S.pendingItemInfoIDs
					S.pendingItemInfoIDs = {}
					if next(batch) ~= nil then
						H.refreshMatchingItemsInPlace(batch)
					end
				end
			end)
		else
			S.itemInfoPending = false
			if H.isActive() and S.view and H.shown(S.view) then
				local batch = S.pendingItemInfoIDs
				S.pendingItemInfoIDs = {}
				if next(batch) ~= nil then
					H.refreshMatchingItemsInPlace(batch)
				end
			end
		end
	end)

	v:SetScript("OnShow", function()
		registerLiveEvents()
		local hadEquipDirty = S.equipDirty
		local hadWearDirty = S.wearContextDirty
		if hadEquipDirty and S.catalogResult then
			H.flushEquipDirty()
		end
		S.wearContextDirty = false
		H.refreshModelUnit()
		H.updatePaperDoll()
		H.syncScanStatus()
		if S.pendingItemInfoIDs and next(S.pendingItemInfoIDs) ~= nil then
			local pendingBatch = S.pendingItemInfoIDs
			S.pendingItemInfoIDs = {}
			H.refreshMatchingItemsInPlace(pendingBatch)
		end
		if (hadEquipDirty or hadWearDirty) and S.catalogResult then
			H.applyFiltersAndRender()
		end
	end)
	v:SetScript("OnHide", function()
		unregisterLiveEvents()
		-- Any still-in-flight requested IDs would miss GET_ITEM_INFO_RECEIVED while hidden;
		-- clear their live-stat request latch so re-showing can re-hydrate instead of freezing.
		for id in pairs(S.requestedItemIDs) do
			S.requestedItemIDs[id] = nil
			S.requestedLiveStatIDs[id] = nil
		end
		A.CloseModals()
	end)

	if ns.app and not ns.app._armoryScanHooked then
		ns.app._armoryScanHooked = true
		local prevOnScan = ns.app.onScanProgress
		ns.app.onScanProgress = function(...)
			if type(prevOnScan) == "function" then prevOnScan(...) end
			if S.view and H.shown(S.view) then
				H.syncScanStatus()
			end
		end
	end

	H.applyColumnConfig(dbInit)
	if T and type(T.RegisterWidget) == "function" then
		T.RegisterWidget(v, H.applyTheme)
	end
	if T and type(T.OnCurrencyChanged) == "function" then
		T.OnCurrencyChanged(function()
			if not H.shown(v) then return end
			H.layoutTable(S.lastRightW, true)
			if S.tbl and S.tbl.scrollBox and S.tbl.scrollBox.ForEachFrame then
				S.tbl.scrollBox:ForEachFrame(function(r)
					if r.data then H.bindRow(r, r.data) end
				end)
			end
		end)
	end

	H.applyTheme()
	return v
end

if _G.MerchantMasterAPI and type(_G.MerchantMasterAPI.RegisterArmory) == "function" then
	_G.MerchantMasterAPI.RegisterArmory(A)
end
