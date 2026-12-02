-- MerchantMaster UI_Armory.lua
-- Responsive 3D Paper-Doll & Spell-School Upgrade Optimizer UI provider.
-- Clean-room MerchantMaster Baron / Apple HIG implementation:
--   - Left 3D Paper-Doll pane (320px at >= 980px; collapses to 56px 17-slot strip < 980px)
--   - Clickable Enchant / Armor Kit badges beside all 10 enchantable slots + compact Enchants entry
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

---------------------------------------------------------------------------------------------------
-- Constants: Layout, Slots, Modes, Sources, Columns
---------------------------------------------------------------------------------------------------

C.SPLIT_BREAKPOINT = 980
C.LEFT_PANE_W = 320
C.PANE_GAP = 12
C.COMPACT_STRIP_H = 56
C.ROW1_H = 34
C.ROW2_H = 32
C.TABLE_TOP = -70
C.SLOT_SIZE = 34
C.ENCHANT_BTN_SIZE = 16
C.DEFAULT_CHEAP_MAX_COPPER = 5000

C.FALLBACK_SCHOOLS = {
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

C.LEFT_SLOTS = {
	{ id = 1,  key = "Head",     short = "Head",   equipLoc = "INVTYPE_HEAD",     enchantable = true,  icon = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Head" },
	{ id = 2,  key = "Neck",     short = "Neck",   equipLoc = "INVTYPE_NECK",     enchantable = false, icon = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Neck" },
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
	{ id = 16, key = "Main Hand", short = "MH",     equipLoc = "INVTYPE_WEAPONMAINHAND", enchantable = true,  icon = "Interface\\PaperDoll\\UI-PaperDoll-Slot-MainHand" },
	{ id = 17, key = "Off Hand",  short = "OH",     equipLoc = "INVTYPE_HOLDABLE",       enchantable = true,  icon = "Interface\\PaperDoll\\UI-PaperDoll-Slot-SecondaryHand" },
	{ id = 18, key = "Ranged",    short = "Ranged", equipLoc = "INVTYPE_RANGED",         enchantable = false, icon = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Ranged" },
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

C.EQUIPLOC_LABEL = {
	INVTYPE_HEAD = "Head",
	INVTYPE_NECK = "Neck",
	INVTYPE_SHOULDER = "Shldr",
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
	INVTYPE_RANGEDRIGHT = "Wand",
	INVTYPE_THROWN = "Thrown",
	INVTYPE_RELIC = "Relic",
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

-- 9 default visible columns + 11 optional toggleable columns in lazy Cols popover
C.COLUMNS = {
	{ key = "name",             label = "Item",           popoverLabel = "Item",           width = 152, minWidth = 110, grow = 1.60, align = "LEFT",   defaultAsc = true,  locked = true, icon = true, hasStar = true,
	  hint = "Item name, source badges, and Wishlist star. Left-click previews on 3D model; Right-click opens AH or Recipe; Shift-click links in chat." },
	{ key = "slotLabel",        label = "Slot",           popoverLabel = "Slot",           width = 54,  minWidth = 50,  grow = 0.20, align = "LEFT",   defaultAsc = true,
	  hint = "Equipment slot or weapon hand." },
	{ key = "reqLv",            label = "Lv",             popoverLabel = "Req Level",      width = 28,  minWidth = 28,  grow = 0.08, align = "RIGHT",  defaultAsc = false,
	  hint = "Minimum character level required to equip." },
	{ key = "basePower",        label = "Base SP",        popoverLabel = "Base SP",        width = 54,  minWidth = 54,  grow = 0.18, align = "RIGHT",  defaultAsc = false,
	  hint = "Generic Spell Power (or base Attack Power / Stamina for physical/tank schools)." },
	{ key = "schoolPower",      label = "School",         popoverLabel = "School Power",   width = 52,  minWidth = 44,  grow = 0.20, align = "RIGHT",  defaultAsc = false,
	  hint = "Spell power matching your selected Spell School (or weapon DPS / avoidance rating)." },
	{ key = "totalPower",       label = "Total",          popoverLabel = "Total Power",    width = 50,  minWidth = 50,  grow = 0.18, align = "RIGHT",  defaultAsc = false,
	  hint = "Combined effective power: Base SP + Matching School SP." },
	{ key = "delta",            label = "+/-",            popoverLabel = "+/- Upgrade",    width = 48,  minWidth = 38,  grow = 0.18, align = "RIGHT",  defaultAsc = false,
	  hint = "Power gain or loss compared to your currently equipped gear in this slot." },
	{ key = "costCopper",       label = "Min Cost / Src", popoverLabel = "Min Cost / Src", width = 84,  minWidth = 68,  grow = 0.40, align = "RIGHT",  defaultAsc = true,  money = true, currencySection = "table_armory",
	  hint = "Lowest known acquisition cost across AH, Crafting, 1/N Roll, or Merchant's Favor." },
	{ key = "costPerPower",     label = "Gold / Pwr",     popoverLabel = "Gold / Pwr",     width = 64,  minWidth = 52,  grow = 0.30, align = "RIGHT",  defaultAsc = true,  money = true, currencySection = "table_armory",
	  hint = "Cost efficiency per point of Total Power." },
	-- Optional 11 toggleable columns
	{ key = "substatsText",     label = "Substats",       popoverLabel = "Substats",       width = 88,  minWidth = 64,  grow = 0.45, align = "LEFT",   defaultAsc = true,  defaultHidden = true,
	  hint = "Secondary stats summary (Int, Sta, Hit, Crit, Haste, MP5)." },
	{ key = "action",           label = "Action",         popoverLabel = "Action",         width = 66,  minWidth = 62,  grow = 0.20, align = "CENTER", defaultAsc = true,  defaultHidden = true, noSort = true, isAction = true,
	  hint = "Quick action button: Buy AH or View Recipe." },
	{ key = "favorCost",        label = "Favor Cost",     popoverLabel = "Favor Cost",     width = 66,  minWidth = 52,  grow = 0.25, align = "RIGHT",  defaultAsc = true,  defaultHidden = true,
	  hint = "Merchant's Favor token cost for Waylaid Camp gear or recipes." },
	{ key = "otherSchoolsText", label = "Other Schools",  popoverLabel = "Other Schools",  width = 78,  minWidth = 58,  grow = 0.35, align = "LEFT",   defaultAsc = true,  defaultHidden = true,
	  hint = "Off-school spell power NOT counted toward your active school (warns about off-school traps)." },
	{ key = "hitPct",           label = "Hit %",          popoverLabel = "Hit %",          width = 44,  minWidth = 34,  grow = 0.15, align = "RIGHT",  defaultAsc = false, defaultHidden = true,
	  hint = "Spell or melee Hit percentage." },
	{ key = "critPct",          label = "Crit %",         popoverLabel = "Crit %",         width = 46,  minWidth = 36,  grow = 0.15, align = "RIGHT",  defaultAsc = false, defaultHidden = true,
	  hint = "Spell or melee Critical Strike percentage." },
	{ key = "hastePct",         label = "Haste %",        popoverLabel = "Haste %",        width = 48,  minWidth = 38,  grow = 0.15, align = "RIGHT",  defaultAsc = false, defaultHidden = true,
	  hint = "Spell or attack Haste percentage." },
	{ key = "sta",              label = "Stamina",        popoverLabel = "Stamina",        width = 50,  minWidth = 38,  grow = 0.15, align = "RIGHT",  defaultAsc = false, defaultHidden = true,
	  hint = "Stamina attribute." },
	{ key = "int",              label = "Intellect",      popoverLabel = "Intellect",      width = 52,  minWidth = 40,  grow = 0.15, align = "RIGHT",  defaultAsc = false, defaultHidden = true,
	  hint = "Intellect attribute." },
	{ key = "variantCount",     label = "Variants",       popoverLabel = "Variants",       width = 54,  minWidth = 42,  grow = 0.18, align = "RIGHT",  defaultAsc = false, defaultHidden = true,
	  hint = "Number of distinct priced AH suffix/itemLevel variants seen for this base item." },
	{ key = "setName",          label = "Set",            popoverLabel = "Set",            width = 86,  minWidth = 60,  grow = 0.40, align = "LEFT",   defaultAsc = true,  defaultHidden = true,
	  hint = "Gear set name if this item belongs to a Forever ItemSet." },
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
S.usingHostTable = false
S.mode = "upgrades"
S.bisSubMode = "items"
S.school = nil
S.selectedSlotID = nil
S.enchantSlotID = nil
S.source = "all"
S.minLv = nil
S.maxLv = nil
S.upgradesOnly = false
S.usableOnly = false
S.cheapMaxValue = 50
S.cheapUnit = "silver"
S.localSort = { col = "totalPower", asc = false }
S.selectedKey = nil
S.previewLink = nil
S.previewName = nil
S.modelFacing = 0
S.modelZoom = 1.0
S.catalogSig = nil
S.catalogResult = nil
S.equipped = nil
S.displayedRows = {}
S.prepared = {}
S.appliedColSig = nil
S.colEpoch = 0
S.dataEpoch = 0
S.lastWidth = 0
S.lastHeight = 0
S.lastRightW = 748
S.isCompact = false
S.itemInfoPending = false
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

function H.getCharKey()
	if type(ns.GetPlayerFullName) == "function" then
		local ok, full = pcall(ns.GetPlayerFullName)
		if ok and H.readable(full) and type(full) == "string" and full ~= "" then
			return full
		end
	end
	local name = H.getPlayerName()
	local realm = nil
	if type(_G.GetRealmName) == "function" then
		local ok, r = pcall(_G.GetRealmName)
		if ok and H.readable(r) and type(r) == "string" and r ~= "" then
			realm = r
		end
	end
	if name and name ~= "" then
		return (realm and realm ~= "") and (name .. "-" .. realm) or name
	end
	return "default"
end

function H.getEconKey()
	for _, c in ipairs({ S.latest, S.host }) do
		if type(c) == "table" and type(c.econInfo) == "table" then
			local ek = c.econInfo.effectiveKey or c.econInfo.key
			if H.readable(ek) and type(ek) == "string" and ek ~= "" then
				return ek
			end
		end
	end
	if type(ns.CurrentEconomyInfo) == "function" then
		local ok, info = pcall(ns.CurrentEconomyInfo)
		if ok and type(info) == "table" then
			local ek = info.effectiveKey or info.key
			if H.readable(ek) and type(ek) == "string" and ek ~= "" then
				return ek
			end
		end
	end
	if type(ns.DetectActiveEconomy) == "function" then
		local ok, detected = pcall(ns.DetectActiveEconomy)
		if ok and H.readable(detected) and type(detected) == "string" and detected ~= "" then
			return detected
		end
	end
	return "default"
end

function H.getSchools()
	if ns.ArmoryEngine and type(ns.ArmoryEngine.SCHOOLS) == "table" and #ns.ArmoryEngine.SCHOOLS > 0 then
		return ns.ArmoryEngine.SCHOOLS
	end
	return C.FALLBACK_SCHOOLS
end

function H.resolveDefaultSchool()
	if S.school then return S.school end
	local db = H.getDB()
	local charKey = H.getCharKey()
	if type(db) == "table" and type(db.armorySchool) == "table" and type(db.armorySchool[charKey]) == "string" then
		S.school = db.armorySchool[charKey]
		return S.school
	end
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
	if data.equipLoc and C.EQUIPLOC_LABEL[data.equipLoc] then
		return C.EQUIPLOC_LABEL[data.equipLoc]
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
	if k == "craft_roll" then return data.rollChanceText or "Roll" end
	if k == "favor" then return "Camp" end
	if k == "crafted" then return "Craft" end
	if k == "kit" then return "Kit" end
	if k == "enchant" then return data.prof or "Ench" end
	if k == "set" then return "Set" end
	if data.costSource and data.costSource ~= "" then return tostring(data.costSource) end
	return "Drop"
end

function H.getCheapMaxCopper()
	local v = H.safeNum(S.cheapMaxValue, 50) or 50
	if v < 0 then v = 0 end
	local mult = (S.cheapUnit == "gold") and 10000 or 100
	return floor(v * mult + 0.5)
end

function H.fingerprint(tbl)
	if type(tbl) ~= "table" then return tostring(tbl) end
	local keys = {}
	for k in pairs(tbl) do keys[#keys + 1] = k end
	tsort(keys, function(a, b) return tostring(a) < tostring(b) end)
	local parts = {}
	for i = 1, #keys do
		local k = keys[i]
		local v = tbl[k]
		parts[#parts + 1] = tostring(k) .. "=" .. (type(v) == "table" and ("{" .. H.fingerprint(v) .. "}") or tostring(v))
	end
	return tconcat(parts, ";")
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
		if body and body ~= "" then
			gt:AddLine(tostring(body), 0.92, 0.94, 0.98, true)
		end
		H.liftAndShowTooltip()
	end)
	H.hookScript(frame, "OnLeave", H.hideTooltip)
	H.hookScript(frame, "OnHide", H.hideTooltip)
end

function H.isSpecialSubMode()
	return (S.enchantSlotID ~= nil) or (S.mode == "bis" and S.bisSubMode == "sets")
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
	local baseLbl = "Base SP"
	local schoolLbl = sc.short or "School"
	if sc.key == "melee" then
		baseLbl = "AP"
		schoolLbl = "DPS"
	elseif sc.key == "ranged" then
		baseLbl = "RAP"
		schoolLbl = "DPS"
	elseif sc.key == "tank" then
		baseLbl = "Sta"
		schoolLbl = "Def/Avd"
	elseif sc.key == "all_sp" then
		baseLbl = "Base SP"
		schoolLbl = "Max Sch"
	end
	for _, key in ipairs(cfg.order) do
		local base = byKey[key]
		if base and (base.locked or cfg.hidden[key] ~= true) then
			local col = H.copyColumn(base)
			if col.key == "basePower" then col.label = baseLbl end
			if col.key == "schoolPower" then col.label = schoolLbl end
			active[#active + 1] = col
		end
	end
	return active, cfg
end

function H.resolveSort()
	local appSort = ns.app and ns.app.sortState and ns.app.sortState.armory
	if type(appSort) == "table" and type(appSort.col) == "string" and appSort.col ~= "" then
		return appSort.col, appSort.asc == true
	end
	return S.localSort.col, S.localSort.asc == true
end

function H.setSort(colKey, asc)
	local appSort = ns.app and ns.app.sortState and ns.app.sortState.armory
	if type(appSort) == "table" then
		appSort.col = colKey
		appSort.asc = asc == true
	end
	S.localSort.col = colKey
	S.localSort.asc = asc == true
	local db = H.getDB()
	if type(db) == "table" and type(db.sort) == "table" then
		db.sort.armory = { col = colKey, asc = asc == true }
	end
end

function H.updateTableHeaders()
	local t = S.tbl
	if not t then return end
	if type(t.updateHeaders) == "function" then
		pcall(t.updateHeaders)
	end
end

function H.styleFallbackHeaders()
	local t = S.tbl
	if not (t and t.columns) then return end
	local pal = H.getPalette()
	local sortCol, sortAsc = H.resolveSort()
	local activeCol = pal.text or { 0.96, 0.96, 0.98, 1 }
	local mutedCol = pal.textMuted or pal.textSecondary or { 0.62, 0.64, 0.68, 1 }
	local blueCol = pal.accentBlue or { 0.20, 0.62, 1.0, 1 }
	for i, col in ipairs(t.columns) do
		local btn = t.headerBtns and t.headerBtns[i]
		if btn and btn.fs then
			local lbl = col.label or ""
			if col.key == sortCol and not col.noSort then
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
	if tblW < minimum and #cols > 0 then
		local gapBudget = 4 + #cols * 5
		local targetW = max(#cols * 18, floor(tblW - gapBudget))
		local curW = 0
		for _, col in ipairs(cols) do curW = curW + col.minWidth end
		local scale = targetW / max(1, curW)
		for _, col in ipairs(cols) do
			col.minWidth = max(18, floor(col.minWidth * scale))
		end
	end
	if t.scrollBox and type(t.scrollBox.SetWidth) == "function" then
		t.scrollBox:SetWidth(tblW)
	end
	t._layoutDirty = true
	if ns.Window and type(ns.Window.LayoutTable) == "function" then
		ns.Window.LayoutTable(t, tblW, 1, deferScrollRefresh)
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
	end
	H.updateTableHeaders()
end

-- CRITICAL: Never calls ArmoryEngine.BuildCatalog! Only reflows existing pooled rows in place.
function H.applyColumnConfig(db)
	local activeCols, cfg = H.getActiveColumnDefs(db or H.getDB())
	S.appliedColSig = H.fingerprint(cfg) .. "|" .. tostring(H.resolveDefaultSchool())
	local t = S.tbl
	if not t then return end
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
			activeBtns[btn] = true
			if btn.Show then btn:Show() end
		end
	end
	for _, btn in pairs(t.headerBtnsByKey or {}) do
		if not activeBtns[btn] and btn.Hide then btn:Hide() end
	end
	S.colEpoch = S.colEpoch + 1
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

	pop.closeBtn = H.makeBtn(pop, "X", 22, 20, "ghost", function() A.ToggleColumnSettings(false) end, { pill = true, fontSize = 10 })
	pop.closeBtn:SetPoint("TOPRIGHT", pop, "TOPRIGHT", -10, -8)

	pop.resetBtn = H.makeBtn(pop, "Reset", 48, 20, "secondary", function() A.ResetColumns() end, { pill = true, fontSize = 10 })
	pop.resetBtn:SetPoint("RIGHT", pop.closeBtn, "LEFT", -6, 0)

	pop.rows = {}
	for idx = 1, rowCount do
		local colIdx = (idx <= rowsPerCol) and 0 or 1
		local rowInCol = (idx <= rowsPerCol) and (idx - 1) or (idx - rowsPerCol - 1)
		local r = _G.CreateFrame("Frame", nil, pop)
		r:SetSize(colW, 18)
		r:SetPoint("TOPLEFT", pop, "TOPLEFT", 12 + colIdx * (colW + colGap), -36 - rowInCol * 20)

		local cb = _G.CreateFrame("CheckButton", nil, r, "UICheckButtonTemplate")
		cb:SetSize(18, 18)
		cb:SetPoint("LEFT", r, "LEFT", 0, 0)
		cb:SetScript("OnClick", function(self)
			if r.colKey then
				A.SetColumnVisible(r.colKey, self:GetChecked() == true)
			end
		end)

		local lbl = H.makeFS(r, 11, "regular", "LEFT")
		lbl:SetPoint("LEFT", cb, "RIGHT", 4, 0)
		lbl:SetPoint("RIGHT", r, "RIGHT", -42, 0)

		local up = _G.CreateFrame("Button", nil, r)
		up:SetSize(18, 18)
		up:SetPoint("RIGHT", r, "RIGHT", -20, 0)
		up.fs = H.makeFS(up, 11, "semibold", "CENTER")
		up.fs:SetAllPoints()
		up.fs:SetText("^")
		up:SetScript("OnClick", function()
			if r.colKey then A.MoveColumn(r.colKey, -1) end
		end)

		local dn = _G.CreateFrame("Button", nil, r)
		dn:SetSize(18, 18)
		dn:SetPoint("RIGHT", r, "RIGHT", -1, 0)
		dn.fs = H.makeFS(dn, 11, "semibold", "CENTER")
		dn.fs:SetAllPoints()
		dn.fs:SetText("v")
		dn:SetScript("OnClick", function()
			if r.colKey then A.MoveColumn(r.colKey, 1) end
		end)

		r.cb, r.lbl, r.up, r.dn = cb, lbl, up, dn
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

function H.refreshModelUnit()
	local m = S.view and S.view.model
	if not m then return end
	H.callModel(m, "SetUnit", "player")
	H.callModel(m, "SetFacing", S.modelFacing or 0)
	H.callModel(m, "SetCamDistanceScale", S.modelZoom or 1.0)
	if type(S.previewLinks) == "table" and #S.previewLinks > 0 then
		for _, lnk in ipairs(S.previewLinks) do
			H.callModel(m, "TryOn", lnk)
		end
	elseif S.previewLink and S.previewLink ~= "" then
		H.callModel(m, "TryOn", S.previewLink)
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
	local m = S.view and S.view.model
	if data.kind == "set" and type(data.pieces) == "table" and #data.pieces > 0 then
		local links = {}
		if m then
			H.callModel(m, "SetUnit", "player")
		end
		for _, piece in ipairs(data.pieces) do
			local pLink = H.resolveItemString(piece)
			if pLink and pLink ~= "" then
				links[#links + 1] = pLink
				if m then H.callModel(m, "TryOn", pLink) end
			end
		end
		S.previewLinks = links
		S.previewLink = links[1]
		S.previewName = data.name or "Gear Set"
		if S.view and S.view.previewFs then
			S.view.previewFs:SetText("Preview Set: " .. tostring(S.previewName))
			S.view.previewFs:Show()
		end
		return
	end

	local link = H.resolveItemString(data)
	if not link or link == "" then return end
	S.previewLinks = nil
	S.previewLink = link
	S.previewName = data.name or link
	if m then
		H.callModel(m, "TryOn", link)
	end
	if S.view and S.view.previewFs then
		S.view.previewFs:SetText("Preview: " .. tostring(S.previewName))
		S.view.previewFs:Show()
	end
end

function A.ResetPreview()
	S.previewLinks = nil
	S.previewLink = nil
	S.previewName = nil
	S.modelFacing = 0
	S.modelZoom = 1.0
	local m = S.view and S.view.model
	if m then
		H.callModel(m, "ClearModel")
		H.callModel(m, "SetUnit", "player")
		H.callModel(m, "SetFacing", 0)
		H.callModel(m, "SetCamDistanceScale", 1.0)
	end
	if S.view and S.view.previewFs then
		S.view.previewFs:SetText("")
		S.view.previewFs:Hide()
	end
end

---------------------------------------------------------------------------------------------------
-- Wishlist Sync, Row Actions, Chat Links, Tooltips & Binding
---------------------------------------------------------------------------------------------------

function H.wishlistKeysForRow(data)
	local keys = {}
	local seen = {}
	if type(data) ~= "table" then return keys end
	for _, cand in ipairs({ data.key, data.variantKey, data.baseKey }) do
		if H.readable(cand) and type(cand) == "string" and cand ~= "" and not seen[cand] then
			seen[cand] = true
			keys[#keys + 1] = cand
		end
	end
	return keys
end

function H.isWishlisted(data)
	local keys = H.wishlistKeysForRow(data)
	if #keys == 0 then return false end
	if ns.ArmoryDB and type(ns.ArmoryDB.IsWishlisted) == "function" then
		local ck = H.getCharKey()
		for _, k in ipairs(keys) do
			local ok, v = pcall(ns.ArmoryDB.IsWishlisted, k, ck)
			if ok and v == true then return true end
		end
	end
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
	local isBoP = (data.isBoP == true)

	if k == "ah" then
		return "buy", "Buy AH"
	end
	if k == "enchant" or k == "kit" then
		if recipeSpellID > 0 or type(data.recipe) == "table" then
			return "recipe", "View Recipe"
		end
		if (not isBoP) and itemID > 0 then
			return "buy", "Buy AH"
		end
		return nil, nil
	end
	if k == "crafted" or k == "craft_roll" or k == "favor" then
		return "recipe", "View Recipe"
	end
	if k == "set" then
		return nil, nil
	end
	if isBoP then
		if recipeSpellID > 0 or type(data.recipe) == "table" then
			return "recipe", "View Recipe"
		end
		return nil, nil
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
			pcall(openRec, data.recipe or data)
			return
		end
		if data.isBoP == true then return end
	end
	if kind == "buy" and type(searchAH) == "function" then
		local itemID = H.safeNum(data.itemID, 0) or 0
		if itemID > 0 then
			pcall(searchAH, data.name or "", 1, floor(itemID))
		end
	end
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
	local rawLink = H.resolveItemString(data)
	local full = H.buildClickableHyperlink(rawLink, data.name, data.quality, data.itemID)
	return H.insertChatLink(full)
end

function H.showRowTooltip(owner, data)
	local gt = _G.GameTooltip
	if not (gt and owner and data) then return end
	gt:SetOwner(owner, "ANCHOR_RIGHT")

	local usedHyperlink = false
	if type(data.link) == "string" and data.link ~= "" and type(gt.SetHyperlink) == "function" then
		local ok = pcall(gt.SetHyperlink, gt, data.link)
		usedHyperlink = ok
	elseif (H.safeNum(data.itemID, 0) or 0) > 0 and type(gt.SetItemByID) == "function" then
		local ok = pcall(gt.SetItemByID, gt, floor(data.itemID))
		usedHyperlink = ok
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
				(piece.worn or piece.isWorn) and 0.30 or 0.86, (piece.worn or piece.isWorn) and 0.92 or 0.88, (piece.worn or piece.isWorn) and 0.45 or 0.92)
		end
		if type(data.bonuses) == "table" and #data.bonuses > 0 then
			gt:AddLine(" ")
			for _, bn in ipairs(data.bonuses) do
				gt:AddLine(format("(%d) Set: %s", H.safeNum(bn.threshold, 0) or 0, tostring(bn.text or "")), 0.25, 0.92, 0.42, true)
			end
		end
		gt:AddLine(" ")
		gt:AddLine("Left-Click: Preview All Set Pieces in 3D | Star: Wishlist", 0.58, 0.84, 1.0, true)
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
	gt:AddDoubleLine(sc.label .. " Power", format("%d (%d Base + %d %s)", totP, baseP, schP, sc.short or "School"), 0.72, 0.74, 0.78, 0.95, 0.97, 1.0)

	if type(data.otherSchoolsText) == "string" and data.otherSchoolsText ~= "" then
		gt:AddDoubleLine("Other Schools", data.otherSchoolsText .. " (not counted)", 1.0, 0.62, 0.22, 1.0, 0.70, 0.30)
	end

	if data.isBoP == true and data.kind ~= "enchant" then
		gt:AddDoubleLine("Binding", "Bind on Pickup (BoP)", 0.72, 0.74, 0.78, 0.98, 0.72, 0.32)
	end
	local profReq = H.safeNum(data.profReq, 0) or H.safeNum(data.profSkill, 0) or 0
	if (type(data.prof) == "string" and data.prof ~= "") or profReq > 0 then
		local pLabel = (type(data.prof) == "string" and data.prof ~= "") and data.prof or "Profession"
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
		local rep = data.replacedName and (" vs " .. tostring(data.replacedName)) or ""
		gt:AddDoubleLine("Worn Comparison", dStr .. rep, 0.72, 0.74, 0.78, r, g, b)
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

	local itemID = H.safeNum(data.itemID, 0) or 0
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
	local rHint = actLbl and (" | Right-Click: " .. actLbl) or ""
	gt:AddLine("Left-Click: Preview 3D" .. rHint, 0.58, 0.84, 1.0, true)
	gt:AddLine("Shift-Click: Link in Chat | Star: Toggle Wishlist", 0.40, 0.95, 0.58, true)
	H.liftAndShowTooltip()
end

function H.formatCellValues(data, pal)
	local isLight = pal and pal.mode == "light"
	local mutedHex = (pal and pal.hexMuted) or (isLight and "6e6e73" or "8e8e93")
	local okHex = (pal and (pal.hexPositive or pal.hexSuccess)) or (isLight and "007a2b" or "30d158")
	local badHex = (pal and (pal.hexDanger or pal.hexNegative)) or (isLight and "b8141a" or "ff6165")
	local warnHex = (pal and pal.hexOrange) or (isLight and "b85c00" or "ff9230")
	local dash = "|cff" .. mutedHex .. "-|r"

	local vals = {}
	local qHex = H.qualityHex(data.quality, pal)
	local badges = {}
	local srcTag = H.sourceTagForRow(data)
	if srcTag ~= "" then badges[#badges + 1] = "[" .. srcTag .. "]" end
	if data.isBoP == true and data.kind ~= "enchant" and data.kind ~= "set" then
		badges[#badges + 1] = "[BoP]"
	end
	local pReq = H.safeNum(data.profReq, 0) or 0
	if pReq > 0 and type(data.prof) == "string" and data.prof ~= "" then
		badges[#badges + 1] = "[" .. data.prof:sub(1, 3) .. " " .. tostring(floor(pReq)) .. "]"
	end
	if data.isEquipped == true and (data.kind == "enchant" or data.kind == "kit") then
		badges[#badges + 1] = "[Worn]"
	end
	local tagStr = (#badges > 0) and (" |cff" .. mutedHex .. tconcat(badges, " ") .. "|r") or ""
	vals.name = "|cff" .. qHex .. tostring(data.name or "Unknown") .. "|r" .. tagStr
	vals.slotLabel = H.slotLabelForRow(data)
	vals.reqLv = (H.safeNum(data.reqLv, 0) or 0) > 0 and tostring(floor(data.reqLv)) or dash

	local bp = H.safeNum(data.basePower, nil)
	local sp = H.safeNum(data.schoolPower, nil)
	local tp = H.safeNum(data.totalPower, nil)
	vals.basePower = (bp ~= nil and bp ~= 0) and tostring(floor(bp + 0.5)) or dash
	vals.schoolPower = (sp ~= nil and sp ~= 0) and tostring(floor(sp + 0.5)) or dash
	vals.totalPower = (tp ~= nil) and tostring(floor(tp + 0.5)) or dash

	local d = H.safeNum(data.delta, nil)
	if d == nil then
		vals.delta = dash
	elseif d > 0 then
		local mark = data.enchantLoss and "*" or ""
		vals.delta = "|cff" .. okHex .. format("+%d%s", floor(d + 0.5), mark) .. "|r"
	elseif d < 0 then
		local mark = data.enchantLoss and "*" or ""
		vals.delta = "|cff" .. badHex .. format("%d%s", floor(d + 0.5), mark) .. "|r"
	else
		vals.delta = data.enchantLoss and ("|cff" .. warnHex .. "0*|r") or ("|cff" .. mutedHex .. "0|r")
	end

	local cost = H.safeNum(data.costCopper, nil)
	if cost ~= nil and cost > 0 then
		vals.costCopper = H.fmtMoney(cost)
	elseif data.kind == "favor" and (H.safeNum(data.favorCost, 0) or 0) > 0 then
		vals.costCopper = format("%d Fav", floor(data.favorCost + 0.5))
	else
		vals.costCopper = "|cff" .. mutedHex .. (srcTag ~= "" and srcTag or "-") .. "|r"
	end

	local cpp = H.safeNum(data.costPerPower, nil)
	vals.costPerPower = (cpp ~= nil and cpp > 0) and H.fmtMoney(cpp) or dash

	vals.substatsText = (type(data.substatsText) == "string" and data.substatsText ~= "") and data.substatsText or dash
	local _, actLabel = H.actionKindForRow(data)
	vals.action = actLabel or "-"
	vals.favorCost = (H.safeNum(data.favorCost, 0) or 0) > 0 and format("%d Fav", floor(data.favorCost + 0.5)) or dash
	if type(data.otherSchoolsText) == "string" and data.otherSchoolsText ~= "" then
		vals.otherSchoolsText = "|cff" .. warnHex .. data.otherSchoolsText .. "|r"
	else
		vals.otherSchoolsText = dash
	end
	local hit = H.safeNum(data.hitPct, 0) or 0
	local crit = H.safeNum(data.critPct, 0) or 0
	local haste = H.safeNum(data.hastePct, 0) or 0
	vals.hitPct = hit > 0 and format("%.1f%%", hit) or dash
	vals.critPct = crit > 0 and format("%.1f%%", crit) or dash
	vals.hastePct = haste > 0 and format("%.1f%%", haste) or dash
	vals.sta = (H.safeNum(data.sta, 0) or 0) > 0 and tostring(floor(data.sta + 0.5)) or dash
	vals.int = (H.safeNum(data.int, 0) or 0) > 0 and tostring(floor(data.int + 0.5)) or dash
	vals.variantCount = (H.safeNum(data.variantCount, 0) or 0) > 0 and tostring(floor(data.variantCount)) or dash
	local setName = data.setName
	local setID = H.safeNum(data.setID, 0) or 0
	local itemID = H.safeNum(data.itemID, 0) or 0
	if (not setName or setName == "") and setID > 0 and itemID > 0 and ns.ArmoryData and type(ns.ArmoryData.GetSetForItem) == "function" then
		local ok, sr = pcall(ns.ArmoryData.GetSetForItem, floor(itemID))
		if ok and type(sr) == "table" then setName = sr.name end
	end
	vals.setName = (type(setName) == "string" and setName ~= "") and setName or dash
	return vals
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
	if button == "RightButton" then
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
		cell:SetHeight(rowH)
		cell:EnableMouse(true)
		cell:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		if col.hasStar then
			local starBtn = _G.CreateFrame("Button", nil, cell)
			starBtn:SetSize(14, 14)
			starBtn:SetPoint("LEFT", cell, "LEFT", 1, 0)
			starBtn:RegisterForClicks("LeftButtonUp")
			local stex = starBtn:CreateTexture(nil, "ARTWORK")
			stex:SetSize(12, 12)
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
			icon:SetSize(16, 16)
			icon:SetPoint("LEFT", col.hasStar and 17 or 2, 0)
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
			local leftPad = col.icon and (col.hasStar and 36 or 22) or 3
			fs:SetPoint("LEFT", leftPad, 0)
			fs:SetPoint("RIGHT", -3, 0)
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
	end
	if not r.selectTex then
		r.selectTex = r:CreateTexture(nil, "BACKGROUND", nil, 2)
		r.selectTex:SetAllPoints(r)
		r.selectTex:Hide()
	end
	r.data = data
	local t = S.tbl
	local pal = H.getPalette()
	local rowH = (t and t.rowHeight) or 22
	local active = {}
	local activeCells = r._activeCells or {}
	r._activeCells = activeCells
	for k in pairs(activeCells) do activeCells[k] = nil end

	local vals = data and H.formatCellValues(data, pal) or nil
	if t then
		for i, col in ipairs(t.columns or {}) do
			local cell = r.cellGroup.cellsByKey[col.key]
			if cell then
				active[cell] = true
				activeCells[i] = cell
				cell:SetParent(r)
				cell._ownerRow = r
				cell:ClearAllPoints()
				cell:SetPoint("LEFT", r, "LEFT", t.colX[i] or 4, 0)
				cell:SetSize(col.width, rowH)
				cell:Show()
				if data and vals then
					if cell.starBtn and cell.starBtn.tex then
						if H.isWishlisted(data) then
							cell.starBtn.tex:SetVertexColor(1.0, 0.82, 0.18, 1.0)
						else
							local mc = pal.textMuted or { 0.58, 0.60, 0.64, 1 }
							cell.starBtn.tex:SetVertexColor(mc[1], mc[2], mc[3], 0.65)
						end
					end
					if cell.icon then
						cell.icon:SetTexture(data.icon or ns.QUESTION_ICON or "Interface\\Icons\\INV_Misc_QuestionMark")
						cell.icon:Show()
					end
					if cell.actionBtn then
						local ak, al = H.actionKindForRow(data)
						if ak and al then
							local btnW = max(44, min(62, (col.width or 66) - 4))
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
						cell.fs:SetText(vals[col.key] or "-")
					end
				end
			end
		end
	end
	r.cells = activeCells
	for _, cell in ipairs(r.cellGroup.cells) do
		if not active[cell] then
			cell._ownerRow = nil
			cell:Hide()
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

---------------------------------------------------------------------------------------------------
-- Paper-Doll Rendering & Enchant Slot Badges
---------------------------------------------------------------------------------------------------

function H.formatPowerReadout(sc, tot, base, sch)
	local key = sc.key
	if key == "all_sp" then
		return format("All SP: %d (%d Base SP)", tot, base)
	elseif key == "melee" then
		return format("Melee: %d (%d AP + %d DPS)", tot, base, sch)
	elseif key == "ranged" then
		return format("Ranged: %d (%d RAP + %d DPS)", tot, base, sch)
	elseif key == "tank" then
		return format("Tank: %d (%d Sta + %d Def/Avd)", tot, base, sch)
	elseif key == "healing" then
		return format("Healing: %d (%d SP + %d Heal)", tot, base, sch)
	end
	return format("%s: %d (%d SP + %d %s)", sc.label, tot, base, sch, sc.label)
end

function H.updatePaperDoll()
	local v = S.view
	if not v then return end
	local pal = H.getPalette()
	local isLight = (pal and pal.mode == "light")
	local schoolKey = H.resolveDefaultSchool()
	local sc = H.getSchoolMeta(schoolKey)

	if v.charHeaderFs then
		v.charHeaderFs:SetText(format("%s - Lv %d", H.getPlayerName(), H.getPlayerLevel()))
		H.setTextColor(v.charHeaderFs, H.goldInk(pal))
	end
	if v.schoolBtn then
		H.setBtnText(v.schoolBtn, sc.label .. " v")
	end

	local eq = S.equipped
	if not eq and ns.ArmoryEngine and type(ns.ArmoryEngine.ReadEquippedGear) == "function" then
		local ok, res = pcall(ns.ArmoryEngine.ReadEquippedGear, schoolKey)
		if ok and type(res) == "table" then eq = res; S.equipped = res end
	end
	local tot = floor((eq and H.safeNum(eq.totalPower, 0) or 0) + 0.5)
	local base = floor((eq and H.safeNum(eq.totalBase, 0) or 0) + 0.5)
	local sch = floor((eq and H.safeNum(eq.totalSchool, 0) or 0) + 0.5)
	if v.powerReadoutFs then
		v.powerReadoutFs:SetText(H.formatPowerReadout(sc, tot, base, sch))
		H.setTextColor(v.powerReadoutFs, pal.textSecondary or pal.text)
	end
	if v.compactSchoolBtn then
		H.setBtnText(v.compactSchoolBtn, sc.short .. " v")
	end
	if v.compactPowerFs then
		v.compactPowerFs:SetText(format("%s: %d", sc.short, tot))
		H.setTextColor(v.compactPowerFs, H.goldInk(pal))
	end

	local slotsMap = (eq and type(eq.slots) == "table") and eq.slots or {}
	local function paintSlotBtn(btn, spec)
		if not btn or not spec then return end
		local info = slotsMap[spec.id]
		local tex = (info and info.icon) or nil
		if not tex and type(_G.GetInventoryItemTexture) == "function" then
			local ok, it = pcall(_G.GetInventoryItemTexture, "player", spec.id)
			if ok and H.readable(it) and it then tex = it end
		end
		btn.icon:SetTexture(tex or spec.icon)
		btn._slotInfo = info
		local isSel = (S.selectedSlotID == spec.id and S.enchantSlotID == nil)
		local isEnchSel = (S.enchantSlotID == spec.id)
		if btn.selRing then
			if isSel or isEnchSel then
				local ac = isEnchSel and (pal.accentGreen or { 0.22, 0.82, 0.42, 1 }) or (pal.accentBlue or { 0.20, 0.62, 1.0, 1 })
				if btn.selRing.SetColor then
					btn.selRing:SetColor(ac[1], ac[2], ac[3], 0.95)
				end
				btn.selRing:SetShown(true)
			else
				btn.selRing:SetShown(false)
			end
		end
		if btn.SetAlpha then
			btn:SetAlpha(spec.isCosmetic and 0.42 or 1.0)
		end
		if btn.pwrFs then
			local p = info and H.safeNum(info.totalPower, 0) or 0
			btn.pwrFs:SetText((not spec.isCosmetic and p > 0) and tostring(floor(p + 0.5)) or "")
			H.setTextColor(btn.pwrFs, { 1, 1, 1, 1 })
		end
	end

	for slotID, btn in pairs(v.slotButtons or {}) do
		paintSlotBtn(btn, C.SLOT_BY_ID[slotID])
	end
	for slotID, btn in pairs(v.compactSlotButtons or {}) do
		paintSlotBtn(btn, C.SLOT_BY_ID[slotID])
	end
	for slotID, ebtn in pairs(v.enchantBtns or {}) do
		local info = slotsMap[slotID]
		local hasEnch = info and (H.safeNum(info.enchantID, 0) or 0) > 0
		local isActiveEnch = (S.enchantSlotID == slotID)
		if ebtn.bg and ebtn.bg.SetColor then
			if isActiveEnch then
				local c = isLight and { 0.00, 0.42, 0.85, 1.0 } or (pal.accentBlue or { 0.20, 0.62, 1.0, 1 })
				ebtn.bg:SetColor(c[1], c[2], c[3], 0.96)
			elseif hasEnch then
				local c = isLight and { 0.08, 0.50, 0.20, 1.0 } or (pal.accentGreen or { 0.22, 0.82, 0.42, 1 })
				ebtn.bg:SetColor(c[1], c[2], c[3], 0.92)
			else
				local c = isLight and { 0.84, 0.86, 0.90, 0.96 } or (pal.cardAltBg or { 0.22, 0.24, 0.28, 0.92 })
				ebtn.bg:SetColor(c[1], c[2], c[3], 0.95)
			end
		end
		if ebtn.fs then
			ebtn.fs:SetText(hasEnch and "E" or "+")
			if isActiveEnch or hasEnch then
				H.setTextColor(ebtn.fs, isLight and { 1, 1, 1, 1 } or { 0.04, 0.07, 0.05, 1 })
			else
				H.setTextColor(ebtn.fs, isLight and { 0.14, 0.16, 0.20, 1 } or H.goldInk(pal))
			end
		end
	end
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
		gt:AddDoubleLine(sc.label .. " Power", tostring(floor(tp + 0.5)), 0.72, 0.74, 0.78, 1, 1, 1)
		gt:AddLine("Left-Click: Filter upgrades | Shift-Click: Link worn item", 0.58, 0.84, 1.0)
		gt:AddLine("Right-Click: Reset 3D preview", 0.75, 0.78, 0.82)
	end
	H.liftAndShowTooltip()
end

---------------------------------------------------------------------------------------------------
-- Two-Stage Evaluation: BuildCatalog (cached) -> FilterAndSort (< 1ms)
---------------------------------------------------------------------------------------------------

function H.computeCatalogSig()
	local school = H.resolveDefaultSchool()
	local econ = H.getEconKey()
	local priceRev = (ns.GetPriceDataRevision and ns.GetPriceDataRevision()) or ns.priceCacheEpoch or 0
	local scanSeq, scanAt = 0, 0
	if ns.ArmoryDB and type(ns.ArmoryDB.GetStatsSummary) == "function" then
		local ok, st = pcall(ns.ArmoryDB.GetStatsSummary, econ)
		if ok and type(st) == "table" then
			scanSeq = H.safeNum(st.completeSeq, 0) or 0
			scanAt = H.safeNum(st.lastScanAt, 0) or 0
		end
	end
	return format("%s|%s|%s|%d|%d|%d", tostring(school), tostring(econ), tostring(priceRev), scanSeq, scanAt, S.dataEpoch)
end

function H.ensureCatalog()
	local sig = H.computeCatalogSig()
	if S.catalogResult and S.catalogSig == sig then
		return S.catalogResult
	end
	local school = H.resolveDefaultSchool()
	local engineCtx = {
		school = school,
		econKey = H.getEconKey(),
		charKey = H.getCharKey(),
		playerLevel = H.getPlayerLevel(),
		playerClass = H.getPlayerClass(),
		priceBank = (S.latest and S.latest.priceBank) or (S.host and S.host.priceBank),
	}
	if ns.ArmoryEngine and type(ns.ArmoryEngine.BuildCatalog) == "function" then
		local ok, res = pcall(ns.ArmoryEngine.BuildCatalog, engineCtx)
		if ok and type(res) == "table" then
			S.catalogResult = res
			S.equipped = res.equipped or S.equipped
			S.catalogSig = sig
			return res
		end
	end
	local eq = nil
	if ns.ArmoryEngine and type(ns.ArmoryEngine.ReadEquippedGear) == "function" then
		local ok, r = pcall(ns.ArmoryEngine.ReadEquippedGear, school)
		if ok and type(r) == "table" then eq = r end
	end
	S.equipped = eq or { totalBase = 0, totalSchool = 0, totalPower = 0, slots = {} }
	S.catalogResult = { rows = {}, equipped = S.equipped, summary = {} }
	S.catalogSig = sig
	return S.catalogResult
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
			H.setBtnText(v.allSlotsBtn, "All Slots")
		end
	end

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
	if v.usableCheck and v.usableCheck.SetChecked then
		v.usableCheck:SetChecked(S.usableOnly == true)
	end

	local showCheap = (S.mode == "cheap" and not inEnch)
	local showBis = (S.mode == "bis" and not inEnch)
	local showWish = (S.mode == "wishlist" and not inEnch)
	if v.cheapGroup then v.cheapGroup:SetShown(showCheap) end
	if v.bisGroup then v.bisGroup:SetShown(showBis) end
	if v.wishlistClearBtn then v.wishlistClearBtn:SetShown(showWish) end
	if v.cheapUnitBtn then
		H.setBtnText(v.cheapUnitBtn, S.cheapUnit == "gold" and "Gold" or "Silver")
	end
	if v.bisItemsBtn then
		H.setBtnVariant(v.bisItemsBtn, S.bisSubMode == "items" and "primary" or "secondary")
	end
	if v.bisSetsBtn then
		H.setBtnVariant(v.bisSetsBtn, S.bisSubMode == "sets" and "primary" or "secondary")
	end

	if v.scanAgePill then
		local ageText = "Last scan: Never"
		if ns.ArmoryDB and type(ns.ArmoryDB.GetStatsSummary) == "function" then
			local ok, st = pcall(ns.ArmoryDB.GetStatsSummary, H.getEconKey())
			if ok and type(st) == "table" and st.lastScanAt and st.lastScanAt > 0 then
				ageText = "Last scan: " .. H.fmtAge(st.lastScanAt)
			end
		end
		if v.scanAgePill.SetVariant then
			v.scanAgePill:SetVariant("neutral", ageText)
		elseif v.scanAgePill.label and v.scanAgePill.label.SetText then
			v.scanAgePill.label:SetText(ageText)
		end
	end
end

function H.updateEmptyText()
	local fs = S.tbl and S.tbl.emptyFs
	if not (fs and fs.SetText) then return end
	if S.enchantSlotID ~= nil then
		fs:SetText("No permanent Enchants or Armor Kits found for this slot.")
	elseif S.mode == "bis" and S.bisSubMode == "sets" then
		fs:SetText("No Forever Gear Sets match your current search.")
	elseif S.mode == "cheap" then
		fs:SetText("No Auction House items found under your Max Price cap. Run Scan AH or raise Max Price.")
	elseif S.mode == "wishlist" then
		fs:SetText("Your Armory Wishlist is empty. Click the star on any item, enchant, or set to track it here.")
	elseif S.mode == "bis" then
		fs:SetText("No BiS items match your current filters. Try clearing slot or level filters.")
	else
		fs:SetText("No gear upgrades match your current filters. Click Scan AH at the Auction House or clear filters.")
	end
end

function H.sortLocalRows(rows, colKey, asc)
	local out = {}
	for i = 1, #(rows or {}) do out[i] = rows[i] end
	tsort(out, function(a, b)
		local av, bv = a[colKey], b[colKey]
		if av == bv then
			return tostring(a.name or "") < tostring(b.name or "")
		end
		if av == nil then return false end
		if bv == nil then return true end
		if type(av) == "number" and type(bv) == "number" then
			if asc then return av < bv else return av > bv end
		end
		local sa, sb = tostring(av), tostring(bv)
		if asc then return sa < sb else return sa > sb end
	end)
	return out
end

function H.collectWishlistedExtras(rows, engineCtx, search)
	if not (ns.ArmoryDB and type(ns.ArmoryDB.GetWishlist) == "function") then return rows end
	local okW, wl = pcall(ns.ArmoryDB.GetWishlist, engineCtx.charKey)
	if not okW or type(wl) ~= "table" then return rows end

	local wantSets, wantEnchs = false, false
	for k, v in pairs(wl) do
		if v == true and type(k) == "string" then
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

	if wantSets and ns.ArmoryEngine and type(ns.ArmoryEngine.BuildSetRows) == "function" then
		local okS, srows = pcall(ns.ArmoryEngine.BuildSetRows, engineCtx.school, S.equipped, engineCtx)
		if okS and type(srows) == "table" then
			for _, sr in ipairs(srows) do
				if sr.key and wl[sr.key] and not seen[sr.key] then
					if not needle or tostring(sr.name or ""):lower():find(needle, 1, true) then
						seen[sr.key] = true
						out[#out + 1] = sr
					end
				end
			end
		end
	end

	if wantEnchs and ns.ArmoryEngine and type(ns.ArmoryEngine.BuildEnchantRows) == "function" then
		for _, spec in ipairs(C.ENCHANTABLE_SLOTS) do
			local okE, erows = pcall(ns.ArmoryEngine.BuildEnchantRows, spec.id, engineCtx.school, S.equipped, engineCtx)
			if okE and type(erows) == "table" then
				for _, er in ipairs(erows) do
					if er.key and wl[er.key] and not seen[er.key] then
						if not needle or tostring(er.name or ""):lower():find(needle, 1, true) then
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

function H.applyFiltersAndRender()
	local v = S.view
	local t = S.tbl
	if not (v and t) then return end

	local cat = H.ensureCatalog()
	local sortCol, sortAsc = H.resolveSort()
	local search = (S.latest and type(S.latest.search) == "string" and S.latest.search) or ""
	local rows = {}
	local engineCtx = {
		school = H.resolveDefaultSchool(),
		econKey = H.getEconKey(),
		charKey = H.getCharKey(),
		priceBank = (S.latest and S.latest.priceBank) or (S.host and S.host.priceBank),
	}

	if S.enchantSlotID ~= nil then
		if ns.ArmoryEngine and type(ns.ArmoryEngine.BuildEnchantRows) == "function" then
			local ok, erows = pcall(ns.ArmoryEngine.BuildEnchantRows, S.enchantSlotID, engineCtx.school, S.equipped, engineCtx)
			if ok and type(erows) == "table" then rows = erows end
		end
		if search ~= "" then
			local needle = search:lower()
			local filt = {}
			for _, r in ipairs(rows) do
				if tostring(r.name or ""):lower():find(needle, 1, true) then filt[#filt + 1] = r end
			end
			rows = filt
		end
		rows = H.sortLocalRows(rows, sortCol, sortAsc)
	elseif S.mode == "bis" and S.bisSubMode == "sets" then
		if ns.ArmoryEngine and type(ns.ArmoryEngine.BuildSetRows) == "function" then
			local ok, srows = pcall(ns.ArmoryEngine.BuildSetRows, engineCtx.school, S.equipped, engineCtx)
			if ok and type(srows) == "table" then rows = srows end
		end
		if search ~= "" then
			local needle = search:lower()
			local filt = {}
			for _, r in ipairs(rows) do
				if tostring(r.name or ""):lower():find(needle, 1, true) then filt[#filt + 1] = r end
			end
			rows = filt
		end
		rows = H.sortLocalRows(rows, sortCol, sortAsc)
	else
		local filterOpts = {
			mode = S.mode,
			slot = S.selectedSlotID,
			minLv = S.minLv,
			maxLv = S.maxLv,
			source = S.source,
			cheapMaxCopper = H.getCheapMaxCopper(),
			upgradesOnly = S.upgradesOnly,
			usableOnly = S.usableOnly,
			search = search,
			charKey = engineCtx.charKey,
			playerLevel = H.getPlayerLevel(),
			playerClass = H.getPlayerClass(),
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
			rows = H.collectWishlistedExtras(rows, engineCtx, search)
			if #rows ~= beforeLen then
				rows = H.sortLocalRows(rows, sortCol, sortAsc)
			end
		end
	end

	S.displayedRows = rows
	H.updateEmptyText()
	if type(t.setRows) == "function" then
		t.setRows(rows)
	end
	H.updatePaperDoll()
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

	if T and type(T.NineApple) == "function" then
		btn._card = T.NineApple(btn, "glass_r8", "cardAltBg", "border", { noSpecular = true })
	end

	local icon = btn:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", 2, -2)
	icon:SetPoint("BOTTOMRIGHT", -2, 2)
	if icon.SetTexCoord then icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
	icon:SetTexture(spec.icon)
	btn.icon = icon

	if T and type(T.RoundRect) == "function" and T.ASSETS and T.ASSETS.glass_r8_stroke then
		local ring = T.RoundRect(btn, btn, "OVERLAY", 2, 6, 0, 0.20, 0.62, 1.0, 0.95, T.ASSETS.glass_r8_stroke)
		ring:SetShown(false)
		btn.selRing = ring
	end

	if not isCompact then
		local pwrFs = H.makeFS(btn, 9, "semibold", "RIGHT", "OUTLINE")
		pwrFs:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -2, 2)
		btn.pwrFs = pwrFs
	end

	btn._slotSpec = spec
	btn:SetScript("OnClick", function(self, button)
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
		eb:SetPoint("LEFT", slotBtn, "RIGHT", 2, 0)
	elseif anchorSide == "LEFT" then
		eb:SetPoint("RIGHT", slotBtn, "LEFT", -2, 0)
	else
		eb:SetPoint("BOTTOMRIGHT", slotBtn, "TOPRIGHT", 3, -4)
	end
	if slotBtn.GetFrameLevel and eb.SetFrameLevel then
		eb:SetFrameLevel((slotBtn:GetFrameLevel() or 2) + 4)
	end
	if T and type(T.RoundRect) == "function" and T.ASSETS and T.ASSETS.circle_fill then
		eb.bg = T.RoundRect(eb, eb, "BACKGROUND", 0, 8, 0, 0.22, 0.24, 0.28, 0.95, T.ASSETS.circle_fill)
	else
		local bg = eb:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		bg:SetColorTexture(0.22, 0.24, 0.28, 0.95)
		eb._fallbackBg = bg
	end
	eb.fs = H.makeFS(eb, 10, "semibold", "CENTER")
	eb.fs:SetAllPoints()
	eb.fs:SetText("+")
	eb._slotID = spec.id
	eb:SetScript("OnClick", function()
		A.SelectEnchantSlot(spec.id)
	end)
	H.attachTooltip(eb, "Enchants & Kits: " .. spec.key, "Click to view permanent Enchants and Armor Kits for " .. spec.key .. ".", "ANCHOR_RIGHT")
	return eb
end

function H.buildLeftPane(v, T)
	local left = _G.CreateFrame("Frame", nil, v)
	left:SetPoint("TOPLEFT", v, "TOPLEFT", 0, 0)
	left:SetPoint("BOTTOMLEFT", v, "BOTTOMLEFT", 0, 0)
	left:SetWidth(C.LEFT_PANE_W)
	if T and type(T.NineApple) == "function" then
		left._card = T.NineApple(left, "glass_r12", "cardBg", "border", { noSpecular = true })
	end
	v.leftPane = left

	-- Header: Character Name + Lv, Spell School dropdown, Live Equipped Power readout
	local hdr = _G.CreateFrame("Frame", nil, left)
	hdr:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -8)
	hdr:SetPoint("TOPRIGHT", left, "TOPRIGHT", -8, -8)
	hdr:SetHeight(52)
	local hdrSep = hdr:CreateTexture(nil, "BORDER")
	hdrSep:SetPoint("BOTTOMLEFT", hdr, "BOTTOMLEFT", 0, 0)
	hdrSep:SetPoint("BOTTOMRIGHT", hdr, "BOTTOMRIGHT", 0, 0)
	hdrSep:SetHeight(1)
	v.leftHdrSep = hdrSep

	v.charHeaderFs = H.makeFS(hdr, 12, "semibold", "LEFT")
	v.charHeaderFs:SetPoint("TOPLEFT", hdr, "TOPLEFT", 2, -2)
	v.charHeaderFs:SetPoint("TOPRIGHT", hdr, "TOPRIGHT", -104, -2)
	v.charHeaderFs:SetText(format("%s - Lv %d", H.getPlayerName(), H.getPlayerLevel()))

	v.schoolBtn = H.makeBtn(hdr, "Shadow v", 96, 22, "secondary", function(self)
		local T2 = H.getTheme()
		if T2 and type(T2.OpenDropDown) == "function" then
			T2.OpenDropDown(self, H.getSchools(), H.resolveDefaultSchool(), function(key)
				A.SetSchool(key)
			end, 128)
		end
	end, { pill = true, fontSize = 10 })
	v.schoolBtn:SetPoint("TOPRIGHT", hdr, "TOPRIGHT", 0, 0)
	H.attachTooltip(v.schoolBtn, "Spell School", "Select which spell school or combat role power to optimize.", "ANCHOR_BOTTOM")

	v.powerReadoutFs = H.makeFS(hdr, 11, "regular", "LEFT")
	v.powerReadoutFs:SetPoint("BOTTOMLEFT", hdr, "BOTTOMLEFT", 2, 6)
	v.powerReadoutFs:SetPoint("BOTTOMRIGHT", hdr, "BOTTOMRIGHT", -2, 6)
	v.powerReadoutFs:SetText("Shadow: 0 (0 SP + 0 Shadow)")

	-- 3D PlayerModel Stage (bottom 60px clears MH/OH enchant badges cleanly)
	local stage = _G.CreateFrame("Frame", nil, left)
	stage:SetPoint("TOPLEFT", left, "TOPLEFT", 62, -66)
	stage:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -62, 60)
	if T and type(T.NineApple) == "function" then
		stage._card = T.NineApple(stage, "glass_r10", "cardAltBg", "border", { noSpecular = true })
	end
	v.modelStage = stage

	local okM, model = pcall(_G.CreateFrame, "PlayerModel", nil, stage)
	if not okM or not model then
		model = _G.CreateFrame("Frame", nil, stage)
	end
	model:SetPoint("TOPLEFT", stage, "TOPLEFT", 2, -2)
	model:SetPoint("BOTTOMRIGHT", stage, "BOTTOMRIGHT", -2, 2)
	if model.EnableMouse then model:EnableMouse(true) end
	if model.EnableMouseWheel then model:EnableMouseWheel(true) end

	model:SetScript("OnMouseDown", function(self, button)
		if button == "RightButton" then
			A.ResetPreview()
			return
		end
		if button ~= "LeftButton" or type(_G.GetCursorPosition) ~= "function" then return end
		local sx = H.safeNum(select(1, _G.GetCursorPosition()), nil)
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
			local cx = H.safeNum(select(1, _G.GetCursorPosition()), nil)
			if cx and mf._dragLastX and cx ~= mf._dragLastX then
				S.modelFacing = (S.modelFacing or 0) + (cx - mf._dragLastX) * 0.015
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

	v.previewFs = H.makeFS(stage, 10, "semibold", "CENTER")
	v.previewFs:SetPoint("BOTTOMLEFT", stage, "BOTTOMLEFT", 4, 4)
	v.previewFs:SetPoint("BOTTOMRIGHT", stage, "BOTTOMRIGHT", -4, 4)
	v.previewFs:Hide()

	v.slotButtons = {}
	v.enchantBtns = {}

	local slotGap = 4
	local topStart = -66
	for idx, spec in ipairs(C.LEFT_SLOTS) do
		local btn = H.createSlotButton(left, spec, C.SLOT_SIZE, false)
		btn:SetPoint("TOPLEFT", left, "TOPLEFT", 8, topStart - (idx - 1) * (C.SLOT_SIZE + slotGap))
		v.slotButtons[spec.id] = btn
		if spec.enchantable then
			v.enchantBtns[spec.id] = H.createEnchantBadge(left, btn, spec, "RIGHT")
		end
	end

	for idx, spec in ipairs(C.RIGHT_SLOTS) do
		local btn = H.createSlotButton(left, spec, C.SLOT_SIZE, false)
		btn:SetPoint("TOPRIGHT", left, "TOPRIGHT", -8, topStart - (idx - 1) * (C.SLOT_SIZE + slotGap))
		v.slotButtons[spec.id] = btn
		if spec.enchantable then
			v.enchantBtns[spec.id] = H.createEnchantBadge(left, btn, spec, "LEFT")
		end
	end

	local bottomBar = _G.CreateFrame("Frame", nil, left)
	bottomBar:SetPoint("BOTTOMLEFT", left, "BOTTOMLEFT", 8, 8)
	bottomBar:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -8, 8)
	bottomBar:SetHeight(40)
	v.bottomBar = bottomBar

	for idx, spec in ipairs(C.BOTTOM_SLOTS) do
		local btn = H.createSlotButton(bottomBar, spec, C.SLOT_SIZE, false)
		btn:SetPoint("LEFT", bottomBar, "LEFT", 44 + (idx - 1) * (C.SLOT_SIZE + 14), 0)
		v.slotButtons[spec.id] = btn
		if spec.enchantable then
			v.enchantBtns[spec.id] = H.createEnchantBadge(bottomBar, btn, spec, "TOP")
		end
	end

	v.resetPreviewBtn = H.makeBtn(bottomBar, "Reset", 54, 24, "secondary", function()
		A.ResetPreview()
	end, { pill = true, fontSize = 10 })
	v.resetPreviewBtn:SetPoint("RIGHT", bottomBar, "RIGHT", -2, 0)
	H.attachTooltip(v.resetPreviewBtn, "Reset Preview", "Restore your equipped character model and clear item preview.", "ANCHOR_TOP")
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
		if S.selectedSlotID and C.SLOT_BY_ID[S.selectedSlotID] and C.SLOT_BY_ID[S.selectedSlotID].enchantable then
			A.SelectEnchantSlot(S.selectedSlotID)
			return
		end
		local T2 = H.getTheme()
		if T2 and type(T2.OpenDropDown) == "function" then
			local opts = {}
			for _, sp in ipairs(C.ENCHANTABLE_SLOTS) do
				opts[#opts + 1] = { key = sp.id, label = sp.key }
			end
			T2.OpenDropDown(self, opts, S.enchantSlotID, function(slotID)
				A.SelectEnchantSlot(slotID)
			end, 120)
		else
			A.SelectEnchantSlot(1)
		end
	end, { pill = true, fontSize = 10 })
	v.compactEnchBtn:SetPoint("RIGHT", strip, "RIGHT", -8, 0)
	H.attachTooltip(v.compactEnchBtn, "Enchants & Kits", "Browse permanent Enchants and Armor Kits for an equipment slot.", "ANCHOR_BOTTOMLEFT")

	v.compactSlotButtons = {}
	for idx, spec in ipairs(C.STAT_SLOTS) do
		local btn = H.createSlotButton(strip, spec, 28, true)
		btn:SetPoint("LEFT", strip, "LEFT", 106 + (idx - 1) * 30, 0)
		v.compactSlotButtons[spec.id] = btn
	end
end

function H.makeNumericBox(parent, w, h, defaultText, onCommit)
	local T = H.getTheme()
	local eb = _G.CreateFrame("EditBox", nil, parent)
	eb:SetSize(w or 30, h or 20)
	eb:SetAutoFocus(false)
	if eb.SetNumeric then eb:SetNumeric(true) end
	if eb.SetMaxLetters then eb:SetMaxLetters(4) end
	if eb.SetJustifyH then eb:SetJustifyH("CENTER") end
	if eb.SetTextInsets then eb:SetTextInsets(3, 3, 0, 0) end
	H.applyFont(eb, 11, "regular")
	H.setTextColor(eb, H.getPalette().text)
	if T and type(T.NineApple) == "function" then
		eb._bg = T.NineApple(eb, "glass_r8", "inputBg", "border", { noSpecular = true })
	else
		local bg = eb:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		bg:SetColorTexture(0.08, 0.09, 0.11, 0.95)
		eb._fallbackBg = bg
	end
	eb:SetText(defaultText or "")
	eb._lastCommitted = tostring(defaultText or "")
	local function commitOnce(self)
		local txt = tostring(self:GetText() or "")
		if txt == self._lastCommitted then return end
		self._lastCommitted = txt
		if onCommit then onCommit(txt) end
	end
	eb:SetScript("OnEnterPressed", function(self)
		if self.ClearFocus then self:ClearFocus() end
		commitOnce(self)
	end)
	eb:SetScript("OnEscapePressed", function(self)
		if self.ClearFocus then self:ClearFocus() end
	end)
	eb:SetScript("OnEditFocusLost", function(self)
		commitOnce(self)
	end)
	return eb
end

function H.buildRightPane(v, T)
	local right = _G.CreateFrame("Frame", nil, v)
	right:SetPoint("TOPLEFT", v, "TOPLEFT", C.LEFT_PANE_W + C.PANE_GAP, 0)
	right:SetPoint("BOTTOMRIGHT", v, "BOTTOMRIGHT", 0, 0)
	if T and type(T.NineApple) == "function" then
		right._card = T.NineApple(right, "glass_r12", "cardBg", "border", { noSpecular = true })
	end
	v.rightPane = right

	-- Row 1: Segmented 4-tab bar + Scan Age pill + Scan AH + Cols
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

	v.colsBtn = H.makeBtn(row1, "Cols", 46, 24, "secondary", function()
		A.ToggleColumnSettings()
	end, { pill = true, fontSize = 10 })
	v.colsBtn:SetPoint("RIGHT", row1, "RIGHT", -8, 0)
	H.attachTooltip(v.colsBtn, "Customize Columns", "Show, hide, and reorder Armory table columns.", "ANCHOR_BOTTOMLEFT")

	v.scanBtn = H.makeBtn(row1, "Scan AH", 66, 24, "primary", function()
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
		end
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
	local row2Sep = row2:CreateTexture(nil, "BORDER")
	row2Sep:SetPoint("BOTTOMLEFT", row2, "BOTTOMLEFT", 6, 0)
	row2Sep:SetPoint("BOTTOMRIGHT", row2, "BOTTOMRIGHT", -6, 0)
	row2Sep:SetHeight(1)
	v.row2Sep = row2Sep

	v.allSlotsBtn = H.makeBtn(row2, "All Slots", 88, 22, "secondary", function()
		S.selectedSlotID = nil
		S.enchantSlotID = nil
		H.applyFiltersAndRender()
	end, { pill = true, fontSize = 10 })
	v.allSlotsBtn:SetPoint("LEFT", row2, "LEFT", 8, 0)
	H.attachTooltip(v.allSlotsBtn, "Slot Filter", "Click to clear the active slot or enchant filter and show All Slots.", "ANCHOR_BOTTOM")

	local gearGroup = _G.CreateFrame("Frame", nil, row2)
	gearGroup:SetPoint("LEFT", v.allSlotsBtn, "RIGHT", 6, 0)
	gearGroup:SetPoint("RIGHT", row2, "RIGHT", -124, 0)
	gearGroup:SetHeight(C.ROW2_H)
	v.gearFilterGroup = gearGroup

	local lvLbl = H.makeFS(gearGroup, 10, "regular", "LEFT")
	lvLbl:SetPoint("LEFT", gearGroup, "LEFT", 0, 0)
	lvLbl:SetText("Lv")
	v.lvLbl = lvLbl

	v.minLvBox = H.makeNumericBox(gearGroup, 28, 20, "", function(txt)
		S.minLv = H.safeNum(txt, nil)
		H.applyFiltersAndRender()
	end)
	v.minLvBox:SetPoint("LEFT", lvLbl, "RIGHT", 3, 0)

	local dashFs = H.makeFS(gearGroup, 10, "regular", "CENTER")
	dashFs:SetPoint("LEFT", v.minLvBox, "RIGHT", 2, 0)
	dashFs:SetText("-")
	v.lvDashFs = dashFs

	v.maxLvBox = H.makeNumericBox(gearGroup, 28, 20, "", function(txt)
		S.maxLv = H.safeNum(txt, nil)
		H.applyFiltersAndRender()
	end)
	v.maxLvBox:SetPoint("LEFT", dashFs, "RIGHT", 2, 0)

	v.myLvlBtn = H.makeBtn(gearGroup, "My Lvl", 44, 20, "secondary", function()
		local lv = H.getPlayerLevel()
		S.minLv = 1
		S.maxLv = lv
		v.minLvBox:SetText("1")
		v.minLvBox._lastCommitted = "1"
		v.maxLvBox:SetText(tostring(lv))
		v.maxLvBox._lastCommitted = tostring(lv)
		H.applyFiltersAndRender()
	end, { pill = true, fontSize = 9 })
	v.myLvlBtn:SetPoint("LEFT", v.maxLvBox, "RIGHT", 3, 0)

	v.allLvlBtn = H.makeBtn(gearGroup, "All", 26, 20, "secondary", function()
		S.minLv = nil
		S.maxLv = nil
		v.minLvBox:SetText("")
		v.minLvBox._lastCommitted = ""
		v.maxLvBox:SetText("")
		v.maxLvBox._lastCommitted = ""
		H.applyFiltersAndRender()
	end, { pill = true, fontSize = 9 })
	v.allLvlBtn:SetPoint("LEFT", v.myLvlBtn, "RIGHT", 2, 0)

	v.sourceBtn = H.makeBtn(gearGroup, "Src: All v", 86, 22, "secondary", function(self)
		local T2 = H.getTheme()
		if T2 and type(T2.OpenDropDown) == "function" then
			T2.OpenDropDown(self, C.SOURCES, S.source, function(key)
				S.source = key
				H.applyFiltersAndRender()
			end, 136)
		end
	end, { pill = true, fontSize = 10 })
	v.sourceBtn:SetPoint("LEFT", v.allLvlBtn, "RIGHT", 5, 0)

	local upCb = _G.CreateFrame("CheckButton", nil, gearGroup, "UICheckButtonTemplate")
	upCb:SetSize(18, 18)
	upCb:SetPoint("LEFT", v.sourceBtn, "RIGHT", 5, 0)
	upCb:SetScript("OnClick", function(self)
		S.upgradesOnly = self:GetChecked() == true
		H.applyFiltersAndRender()
	end)
	local upLbl = H.makeFS(gearGroup, 10, "regular", "LEFT")
	upLbl:SetPoint("LEFT", upCb, "RIGHT", 1, 0)
	upLbl:SetText("Upgr")
	v.upgradesCheck = upCb
	v.upgradesLbl = upLbl
	H.attachTooltip(upCb, "Upgrades Only", "Hide items with power delta <= 0 vs your equipped gear.", "ANCHOR_BOTTOM")

	local usCb = _G.CreateFrame("CheckButton", nil, gearGroup, "UICheckButtonTemplate")
	usCb:SetSize(18, 18)
	usCb:SetPoint("LEFT", upLbl, "RIGHT", 5, 0)
	usCb:SetScript("OnClick", function(self)
		S.usableOnly = self:GetChecked() == true
		H.applyFiltersAndRender()
	end)
	local usLbl = H.makeFS(gearGroup, 10, "regular", "LEFT")
	usLbl:SetPoint("LEFT", usCb, "RIGHT", 1, 0)
	usLbl:SetText("Usable")
	v.usableCheck = usCb
	v.usableLbl = usLbl
	H.attachTooltip(usCb, "Usable Only", "Show only items usable by your class, level, and professions.", "ANCHOR_BOTTOM")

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
		H.applyFiltersAndRender()
	end, { pill = true, fontSize = 10 })
	v.backToGearBtn:SetPoint("RIGHT", enchBanner, "RIGHT", 0, 0)
	v.enchantBanner = enchBanner

	-- Dynamic mode controls (right side of Row 2)
	local cheapGroup = _G.CreateFrame("Frame", nil, row2)
	cheapGroup:SetSize(116, 22)
	cheapGroup:SetPoint("RIGHT", row2, "RIGHT", -8, 0)
	cheapGroup:Hide()
	local maxLbl = H.makeFS(cheapGroup, 10, "regular", "LEFT")
	maxLbl:SetPoint("LEFT", cheapGroup, "LEFT", 0, 0)
	maxLbl:SetText("Max")
	v.cheapMaxLbl = maxLbl
	v.cheapMaxBox = H.makeNumericBox(cheapGroup, 36, 20, tostring(S.cheapMaxValue), function(txt)
		S.cheapMaxValue = H.safeNum(txt, 50) or 50
		H.applyFiltersAndRender()
	end)
	v.cheapMaxBox:SetPoint("LEFT", maxLbl, "RIGHT", 3, 0)
	v.cheapUnitBtn = H.makeBtn(cheapGroup, "Silver", 46, 20, "secondary", function()
		S.cheapUnit = (S.cheapUnit == "silver") and "gold" or "silver"
		H.applyFiltersAndRender()
	end, { pill = true, fontSize = 9 })
	v.cheapUnitBtn:SetPoint("LEFT", v.cheapMaxBox, "RIGHT", 3, 0)
	v.cheapGroup = cheapGroup

	local bisGroup = _G.CreateFrame("Frame", nil, row2)
	bisGroup:SetSize(114, 22)
	bisGroup:SetPoint("RIGHT", row2, "RIGHT", -8, 0)
	bisGroup:Hide()
	v.bisItemsBtn = H.makeBtn(bisGroup, "Items", 44, 20, "primary", function()
		S.bisSubMode = "items"
		H.applyFiltersAndRender()
	end, { pill = true, fontSize = 9 })
	v.bisItemsBtn:SetPoint("LEFT", bisGroup, "LEFT", 0, 0)
	v.bisSetsBtn = H.makeBtn(bisGroup, "Gear Sets", 64, 20, "secondary", function()
		S.bisSubMode = "sets"
		H.applyFiltersAndRender()
	end, { pill = true, fontSize = 9 })
	v.bisSetsBtn:SetPoint("LEFT", v.bisItemsBtn, "RIGHT", 4, 0)
	v.bisGroup = bisGroup

	v.wishlistClearBtn = H.makeBtn(row2, "Clear", 48, 20, "secondary", function()
		if ns.ArmoryDB and type(ns.ArmoryDB.ClearWishlist) == "function" then
			pcall(ns.ArmoryDB.ClearWishlist, H.getCharKey())
		end
		H.applyFiltersAndRender()
	end, { pill = true, fontSize = 9 })
	v.wishlistClearBtn:SetPoint("RIGHT", row2, "RIGHT", -8, 0)
	v.wishlistClearBtn:Hide()

	-- Row 3: Sortable Table
	local cols = {}
	for i, col in ipairs(C.COLUMNS) do cols[i] = H.copyColumn(col) end
	local createTbl = (S.host and S.host.createSortableTable) or (ns.app and ns.app.ui and ns.app.ui.createSortableTable)
	if type(createTbl) == "function" then
		S.usingHostTable = true
		S.tbl = createTbl(right, C.TABLE_TOP, "armory", cols, H.bindRow, 0, {
			preserveCellColors = true,
			preparedCells = true,
			currencySection = "table_armory",
			emptyText = "No gear upgrades match your current filters. Click Scan AH at the Auction House or clear filters.",
		})
	else
		S.usingHostTable = false
		local headerBar = _G.CreateFrame("Frame", nil, right)
		headerBar:SetPoint("TOPLEFT", 6, C.TABLE_TOP)
		headerBar:SetPoint("TOPRIGHT", -18, C.TABLE_TOP)
		headerBar:SetHeight(26)
		local inset = _G.CreateFrame("Frame", nil, right)
		inset:SetPoint("TOPLEFT", 0, C.TABLE_TOP - 27)
		inset:SetPoint("BOTTOMRIGHT", 0, 0)
		local scrollBox = _G.CreateFrame("Frame", nil, inset)
		scrollBox:SetAllPoints()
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
			if col.noSort and hbtn.SetScript then
				hbtn:SetScript("OnClick", nil)
			elseif hbtn.SetScript then
				hbtn:SetScript("OnClick", function()
					local curCol, curAsc = H.resolveSort()
					if curCol == col.key then
						H.setSort(col.key, not curAsc)
					else
						H.setSort(col.key, col.defaultAsc == true)
					end
					H.applyFiltersAndRender()
				end)
			end
		end
	end
	v.table = S.tbl
end

function H.applyTheme()
	local v = S.view
	if not v then return end
	local pal = H.getPalette()
	for _, pane in ipairs({ v.leftPane, v.compactStrip, v.rightPane, v.modelStage }) do
		if pane and pane._card and pane._card.UpdateTheme then
			pane._card:UpdateTheme()
		end
	end
	local sep = pal.separator or { 0.45, 0.45, 0.50, 0.35 }
	for _, s in ipairs({ v.leftHdrSep, v.row1Sep, v.row2Sep }) do
		if s and s.SetColorTexture then
			s:SetColorTexture(sep[1], sep[2], sep[3], (sep[4] or 0.35) * 0.65)
		end
	end
	for _, box in ipairs({ v.minLvBox, v.maxLvBox, v.cheapMaxBox }) do
		if box then
			H.setTextColor(box, pal.text)
			if box._bg and box._bg.UpdateTheme then box._bg:UpdateTheme() end
		end
	end
	if v.charHeaderFs then H.setTextColor(v.charHeaderFs, H.goldInk(pal)) end
	if v.powerReadoutFs then H.setTextColor(v.powerReadoutFs, pal.textSecondary or pal.text) end
	if v.compactPowerFs then H.setTextColor(v.compactPowerFs, H.goldInk(pal)) end
	if v.enchantBannerFs then H.setTextColor(v.enchantBannerFs, H.goldInk(pal)) end
	if v.previewFs then H.setTextColor(v.previewFs, pal.accentBlue or H.goldInk(pal)) end
	for _, fs in ipairs({ v.lvLbl, v.lvDashFs, v.upgradesLbl, v.usableLbl, v.cheapMaxLbl }) do
		if fs then H.setTextColor(fs, pal.textSecondary or pal.text) end
	end
	H.themeColumnPopover()
	H.updatePaperDoll()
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
	S.catalogSig = nil
	S.catalogResult = nil
	S.equipped = nil
	S.dataEpoch = S.dataEpoch + 1
end

function A.SetSchool(schoolKey)
	if type(schoolKey) ~= "string" or schoolKey == "" then return end
	S.school = schoolKey
	local db = H.getDB()
	if type(db) == "table" then
		if type(db.armorySchool) ~= "table" then db.armorySchool = {} end
		db.armorySchool[H.getCharKey()] = schoolKey
	end
	A.Invalidate()
	H.applyColumnConfig(db)
	H.applyFiltersAndRender()
end

function A.SetMode(modeKey)
	if type(modeKey) ~= "string" or modeKey == "" then return end
	S.mode = modeKey
	S.enchantSlotID = nil
	H.applyFiltersAndRender()
end

function A.SelectSlot(slotID)
	S.enchantSlotID = nil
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
	else
		S.enchantSlotID = slotID
		S.selectedSlotID = slotID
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
	H.applyColumnConfig(db)
	H.refreshColumnPopover()
end

function A.Layout(w, h, deferScrollRefresh)
	local v = S.view
	if not v then return end
	local width = H.safeNum(w, nil) or (v.GetWidth and H.safeNum(v:GetWidth(), 0)) or 1080
	local height = H.safeNum(h, nil) or (v.GetHeight and H.safeNum(v:GetHeight(), 0)) or 640
	if width <= 0 then width = 1080 end
	S.lastWidth = width
	S.lastHeight = height

	local compact = (width < C.SPLIT_BREAKPOINT)
	S.isCompact = compact
	local rightW
	if compact then
		if v.leftPane then v.leftPane:Hide() end
		if v.compactStrip then
			v.compactStrip:Show()
			local avail = max(200, width - 190)
			local step = floor(avail / #C.STAT_SLOTS)
			local btnSz = max(18, min(28, step - 3))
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
		end
		if v.rightPane then
			v.rightPane:ClearAllPoints()
			v.rightPane:SetPoint("TOPLEFT", v, "TOPLEFT", C.LEFT_PANE_W + C.PANE_GAP, 0)
			v.rightPane:SetPoint("BOTTOMRIGHT", v, "BOTTOMRIGHT", 0, 0)
		end
		rightW = max(360, width - C.LEFT_PANE_W - C.PANE_GAP)
	end
	H.layoutTable(rightW, deferScrollRefresh)
end

function A.Refresh(ctx)
	if not S.view then return end
	if type(ctx) == "table" then S.latest = ctx end
	local db = H.getDB(ctx)
	local _, cfg = H.getActiveColumnDefs(db)
	local wantSig = H.fingerprint(cfg) .. "|" .. tostring(H.resolveDefaultSchool())
	if S.appliedColSig ~= wantSig then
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
		minLvBox = v.minLvBox,
		maxLvBox = v.maxLvBox,
		myLvlBtn = v.myLvlBtn,
		allLvlBtn = v.allLvlBtn,
		sourceBtn = v.sourceBtn,
		upgradesCheck = v.upgradesCheck,
		usableCheck = v.usableCheck,
		cheapMaxBox = v.cheapMaxBox,
		cheapUnitBtn = v.cheapUnitBtn,
		bisItemsBtn = v.bisItemsBtn,
		bisSetsBtn = v.bisSetsBtn,
		wishlistClearBtn = v.wishlistClearBtn,
		model = v.model,
		leftPane = v.leftPane,
		rightPane = v.rightPane,
		compactStrip = v.compactStrip,
		table = S.tbl,
		state = S,
	}
	v._test = testHandles
	A._test = testHandles

	-- Coalesced GET_ITEM_INFO_RECEIVED listener (active only)
	if v.RegisterEvent then
		pcall(v.RegisterEvent, v, "GET_ITEM_INFO_RECEIVED")
	end
	v:SetScript("OnEvent", function(_, event)
		if event ~= "GET_ITEM_INFO_RECEIVED" then return end
		if not H.isActive() then return end
		if S.itemInfoPending then return end
		S.itemInfoPending = true
		local afterFn = _G.C_Timer and _G.C_Timer.After
		if type(afterFn) == "function" then
			afterFn(0.2, function()
				S.itemInfoPending = false
				if H.isActive() and S.view then
					H.updatePaperDoll()
					if S.tbl and S.tbl.scrollBox and S.tbl.scrollBox.ForEachFrame then
						S.tbl.scrollBox:ForEachFrame(function(r)
							if r.data then H.bindRow(r, r.data) end
						end)
					end
				end
			end)
		else
			S.itemInfoPending = false
		end
	end)

	v:SetScript("OnShow", function()
		H.refreshModelUnit()
		H.updatePaperDoll()
	end)
	v:SetScript("OnHide", function()
		A.CloseModals()
	end)

	H.applyColumnConfig(H.getDB(ctx))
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
