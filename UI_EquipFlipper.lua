-- MerchantMaster UI_EquipFlipper.lua
-- Equipment Flipper workspace UI provider (equip_flipper tab).
-- Features:
--   - Shared 28px Sniper Workspace Bar: [ Gap Sniper | Vendor Sniper | Disenchant Sniper | Equipment Flipper ]
--   - 3 sub-views: Market Overview (8 cols), Flip Opportunities (11 cols), Market Tests (8 cols)
--   - 3 virtualized sortable tables via ctx.createSortableTable (zero idle OnUpdate)
--   - Protected click-only Verify / Buy flow with dynamic ns.AHBuyEngine lookup
--   - Combat-safe Test creation & Sold settlement popovers with ns.ParseMoneyInput
--   - Full Apple Dark, Apple Light, and 5 Warcraft skins support (noSpecular = true)
-- Pure Lua 5.1, OP_SETGLOBAL == 0, pure ASCII, zero ArmoryData.EnsureLoaded() at file load.

local ADDON, ns = ...
if type(ns) ~= "table" then
	ADDON = ADDON or "MerchantMaster"
	ns = (type(_G.MerchantMasterNS) == "table" and _G.MerchantMasterNS) or {}
end

-- Idempotent reload guard: never recreate or double-register on reload.
if ns.EquipFlipperUI and ns.equipFlipperProvider then
	if _G.MerchantMasterAPI and type(_G.MerchantMasterAPI.RegisterEquipFlipper) == "function" then
		_G.MerchantMasterAPI.RegisterEquipFlipper(ns.equipFlipperProvider)
	end
	return
end

local EFUI = {}
ns.EquipFlipperUI = EFUI
ns.equipFlipperProvider = EFUI

local C, H, S, B = {}, {}, {}, {}

local unpack = unpack or table.unpack
local pairs, ipairs, next = pairs, ipairs, next
local type, tonumber, tostring, pcall = type, tonumber, tostring, pcall
local floor, ceil, max, min, abs = math.floor, math.ceil, math.max, math.min, math.abs
local format, lower, upper, find, match, sub = string.format, string.lower, string.upper, string.find, string.match, string.sub
local tsort, tconcat = table.sort, table.concat

---------------------------------------------------------------------------------------------------
-- Constants & Column Specs
---------------------------------------------------------------------------------------------------

C.CURRENCY_SECTION = "table_equip_flipper"
C.WORKSPACE_BAR_H = 28
C.BODY_TOP_OFFSET = -34
C.TOP_BAR_H = 32
C.KPI_STRIP_H = 54
C.COLD_BANNER_H = 24
C.FILTER_H_OVERVIEW = 30
C.FILTER_H_OPP = 58
C.FILTER_H_TESTS = 30
C.ROW_H = 24
C.COL_GAP = 5

C.WORKSPACE_TABS = {
	{ key = "sniper_gap",    label = "Gap Sniper",        w = 96,  tip = "Switch to Gap Sniper workspace." },
	{ key = "sniper_vendor", label = "Vendor Sniper",     w = 108, tip = "Switch to Vendor Sniper workspace." },
	{ key = "sniper_de",     label = "Disenchant Sniper", w = 132, tip = "Switch to Disenchant Sniper workspace." },
	{ key = "equip_flipper", label = "Equipment Flipper", w = 134, tip = "BoE Equipment Flipper workspace (/mm flip)." },
}

C.SUB_VIEWS = {
	{ key = "overview",      label = "Market Overview",    tip = "Macro BoE market overview by level bracket, category, or suffix with 1-click drill-down." },
	{ key = "opportunities", label = "Flip Opportunities", tip = "Evaluated BoE flip candidates with 4-tier pricing, demand, Forever deposit burn, and DMR." },
	{ key = "tests",         label = "Market Tests",       tip = "Tracked Test the Market positions with stop-loss caps and automatic ledger reconciliation." },
}

C.GROUP_MODES = {
	{ key = "brackets",   label = "Brackets",   tip = "Group live BoE variants by effective required level bracket." },
	{ key = "categories", label = "Categories", tip = "Group live BoE variants by armor and weapon category." },
	{ key = "extensions", label = "Extensions", tip = "Group live BoE variants by canonical random suffix (and No Suffix)." },
}

C.TEST_FILTERS = {
	{ key = "all",     label = "All",     tip = "Show all Market Tests for the active economy." },
	{ key = "active",  label = "Active",  tip = "Show currently active Market Tests." },
	{ key = "sold",    label = "Sold",    tip = "Show settled Sold Market Tests." },
	{ key = "stopped", label = "Stopped", tip = "Show manually stopped Market Tests." },
}

C.TIER_OPTIONS = {
	{ key = "all",    label = "All Tiers",              short = "All Tiers" },
	{ key = "proven", label = "T1: Personal Realized",  short = "T1 Personal" },
	{ key = "ask",    label = "T2: Variant Ask History", short = "T2 Ask Hist" },
	{ key = "peer",   label = "T3: Suffix Peer Mult",   short = "T3 Peer" },
	{ key = "test",   label = "T4: Test the Market",    short = "T4 Test" },
}

C.LIST_FILTER_OPTIONS = {
	{ key = "all",  label = "All (Hide Bad)", short = "All" },
	{ key = "good", label = "Good List Only", short = "Good" },
	{ key = "bad",  label = "Bad List Only",  short = "Bad" },
	{ key = "any",  label = "All (Show Bad)", short = "Any" },
}

C.DURATIONS = {
	{ hours = 2,  label = "2h",  tip = "2-hour auction duration (5% vendor sell faction / 25% neutral deposit)." },
	{ hours = 8,  label = "8h",  tip = "8-hour auction duration (20% vendor sell faction / 100% neutral deposit)." },
	{ hours = 24, label = "24h", tip = "24-hour auction duration (60% vendor sell faction / 300% neutral deposit)." },
}

C.TIER_SOURCE_CODE = {
	[1] = "P",
	[2] = "H",
	[3] = "M",
	[4] = "T",
}

C.TIER_FULL_LABEL = {
	[1] = "Personal Realized",
	[2] = "Variant Ask History",
	[3] = "Suffix Peer Multiplier",
	[4] = "Test the Market",
}

C.CLASS_LABEL = {
	WARRIOR = "Warrior",
	PALADIN = "Paladin",
	HUNTER = "Hunter",
	ROGUE = "Rogue",
	PRIEST = "Priest",
	SHAMAN = "Shaman",
	MAGE = "Mage",
	WARLOCK = "Warlock",
	DRUID = "Druid",
}

C.ROLE_LABEL = {
	caster = "Caster DPS",
	healer = "Healer",
	physical = "Physical DPS",
	tank = "Tank",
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
	[0] = "5e626a",
	[1] = "1c1c1e",
	[2] = "0c6e1b",
	[3] = "0052b0",
	[4] = "6d1eb0",
	[5] = "9e4200",
}

C.DEFAULT_FILTERS = {
	maxBuyCopper = 500000,   -- 50g
	minProfitCopper = 10000, -- 1g
	minRoiPct = 25,          -- 25%
	hideDepositTraps = true,
	hideCraftedGlut = true,
	maxStock = 5,            -- 0 = Unlimited
	listFilter = "all",      -- "all" | "good" | "bad" | "any"
	sweepMode = false,
	durationHours = 8,
	bracketFilter = "all",
	categoryFilter = "all",
	extensionFilter = "all",
	tierFilter = "all",
	testStatusFilter = "all",
}

C.DEFAULT_SORT = {
	overview      = { col = "goldPotential", asc = false },
	opportunities = { col = "netProfit",     asc = false },
	tests         = { col = "startedAt",     asc = false },
}

-- Sub-view 1: Market Overview (8 columns)
C.OVERVIEW_COLS = {
	{ key = "label",          label = "Group",          width = 180, minWidth = 120, grow = 1.5, align = "LEFT",  defaultAsc = true,
	  hint = "Level bracket, equipment category, or random suffix. Click any row to drill down into Flip Opportunities." },
	{ key = "activeVariants", label = "Vars",           width = 58,  minWidth = 48,  grow = 0,   align = "RIGHT", defaultAsc = false,
	  hint = "Count of live-priced BoE variants in this group." },
	{ key = "medianAsk",      label = "Med Ask",        width = 96,  minWidth = 82,  grow = 0.4, align = "RIGHT", defaultAsc = true,  currencySection = C.CURRENCY_SECTION,
	  hint = "Median lowest live AH ask price across active variants in this group." },
	{ key = "avgSellCopper",  label = "Avg Sell",       width = 96,  minWidth = 82,  grow = 0.4, align = "RIGHT", defaultAsc = false, currencySection = C.CURRENCY_SECTION,
	  hint = "Median resolved Average Sell Price across Tier 1-3 variants ('-' when all variants are Tier 4)." },
	{ key = "suffixPremium",  label = "Suffix x",       width = 68,  minWidth = 58,  grow = 0,   align = "RIGHT", defaultAsc = false,
	  hint = "Median suffix sell multiplier versus base-item anchor (1.00x for No Suffix)." },
	{ key = "trapSharePct",   label = "Trap %",         width = 64,  minWidth = 54,  grow = 0,   align = "RIGHT", defaultAsc = false,
	  hint = "Share of active variants flagged as Deposit Traps (DMR > 35% or uncached vendor sell)." },
	{ key = "readyFlips",     label = "Ready",          width = 58,  minWidth = 48,  grow = 0,   align = "RIGHT", defaultAsc = false,
	  hint = "Active variants passing Tier 1-3, profit, ROI, deposit trap, and crafted glut gates." },
	{ key = "goldPotential",  label = "Gold Potential", width = 112, minWidth = 96,  grow = 0.6, align = "RIGHT", defaultAsc = false, currencySection = C.CURRENCY_SECTION,
	  hint = "Sum of estimated net profit across Ready Flips (depth-verified multi-unit sweeps use Sweep Net; Browse-only rows count 1 unit)." },
}

-- Sub-view 2: Flip Opportunities (11 columns: 844px + 59px gaps = 903px <= 936px; min 716 + 59 = 775px <= 776px)
C.OPP_COLS = {
	{ key = "name",            label = "Item",    width = 176, minWidth = 130, grow = 1.6,  align = "LEFT",   defaultAsc = true,  icon = true,
	  hint = "BoE item and suffix name. Right-click opens actions menu; Alt+Click opens Deep Analysis; Shift-click links in chat." },
	{ key = "effLv",           label = "Lv",      width = 32,  minWidth = 28,  grow = 0,    align = "RIGHT",  defaultAsc = false,
	  hint = "Effective required level (derived from item level when reqLv is 0)." },
	{ key = "catLabel",        label = "Cat",     width = 58,  minWidth = 50,  grow = 0,    align = "LEFT",   defaultAsc = true,
	  hint = "Equipment category (Cloth, Leather, Mail, Plate, Jewelry, 1H/2H Wpn, Shield, Ranged)." },
	{ key = "liveCount",       label = "Qty",     width = 36,  minWidth = 32,  grow = 0,    align = "RIGHT",  defaultAsc = false,
	  hint = "Live AH listing count (in Sweep View shows exact multi-unit sweep quantity or ~1 for Browse-only)." },
	{ key = "buyCopper",       label = "Min Ask", width = 84,  minWidth = 72,  grow = 0.35, align = "RIGHT",  defaultAsc = true,  currencySection = C.CURRENCY_SECTION,
	  hint = "Current lowest live AH buyout price (or Total Buyout Cost across qualifying units in Sweep View)." },
	{ key = "targetEvalPrice", label = "Target",  width = 88,  minWidth = 76,  grow = 0.4,  align = "RIGHT",  defaultAsc = false, currencySection = C.CURRENCY_SECTION,
	  hint = "Resolved target sell price with tier badge (or Total Sell Value in Sweep View)." },
	{ key = "demandScore",     label = "Demand",  width = 54,  minWidth = 46,  grow = 0,    align = "RIGHT",  defaultAsc = false,
	  hint = "Acyclic Demand Score (0-100): Breadth + Stat Strength + Base-Item Liquidity + Deposit Efficiency." },
	{ key = "empScore",        label = "Score",   width = 44,  minWidth = 38,  grow = 0,    align = "RIGHT",  defaultAsc = false,
	  hint = "60-day empirical 1-10 reliability score (8/10 item history, ~7/10 cohort estimate, - insufficient history)." },
	{ key = "dmr",             label = "DMR",     width = 48,  minWidth = 42,  grow = 0,    align = "RIGHT",  defaultAsc = true,
	  hint = "Deposit-to-Margin Ratio (Expected Deposit Burn / Gross Margin). > 35% is a Deposit Trap; hover for burn & ROI details." },
	{ key = "netProfit",       label = "Net",     width = 84,  minWidth = 72,  grow = 0.4,  align = "RIGHT",  defaultAsc = false, currencySection = C.CURRENCY_SECTION,
	  hint = "Estimated net profit after AH cut and expected deposit burn (or Sweep Net in Sweep View); hover for ROI % and Base/d." },
	{ key = "actions",         label = "Actions", width = 140, minWidth = 130, grow = 0,    align = "CENTER", noSort = true, isAction = true,
	  hint = "Verify / Buy (Swp in Sweep View) at AH (click-only), start a Market Test, inspect in Armory, or open Deep Analysis." },
}

C.VALID_OPP_SORT_COLS = {}
for i = 1, #C.OPP_COLS do
	local col = C.OPP_COLS[i]
	if col and col.key and not col.noSort then
		C.VALID_OPP_SORT_COLS[col.key] = true
	end
end

-- Sub-view 3: Market Tests (8 columns)
C.TESTS_COLS = {
	{ key = "name",         label = "Item",         width = 195, minWidth = 140, grow = 1.5,  align = "LEFT",   defaultAsc = true,
	  hint = "Tracked BoE variant name." },
	{ key = "status",       label = "Status",       width = 90,  minWidth = 76,  grow = 0,    align = "CENTER", defaultAsc = true,
	  hint = "Test status: Active, STOP-LOSS (relist or deposit cap reached), Sold, or Stopped." },
	{ key = "buyCopper",    label = "Buy Cost",     width = 88,  minWidth = 76,  grow = 0.35, align = "RIGHT",  defaultAsc = true,  currencySection = C.CURRENCY_SECTION,
	  hint = "Recorded purchase price paid for this test item." },
	{ key = "targetCopper", label = "Target",       width = 88,  minWidth = 76,  grow = 0.35, align = "RIGHT",  defaultAsc = false, currencySection = C.CURRENCY_SECTION,
	  hint = "Target AH listing price." },
	{ key = "relistsText",  label = "Relists",      width = 68,  minWidth = 58,  grow = 0,    align = "RIGHT",  defaultAsc = false,
	  hint = "Total relists (auto-reconciled + manual) versus stop-loss cap." },
	{ key = "depositText",  label = "Dep / Budget", width = 104, minWidth = 88,  grow = 0.4,  align = "RIGHT",  defaultAsc = false, currencySection = C.CURRENCY_SECTION,
	  hint = "Cumulative deposit spent versus stop-loss deposit budget." },
	{ key = "netRealized",  label = "Net P/L",      width = 96,  minWidth = 82,  grow = 0.4,  align = "RIGHT",  defaultAsc = false, currencySection = C.CURRENCY_SECTION,
	  hint = "Realized net profit/loss after AH cut, buy cost, and deposit spend." },
	{ key = "actions",      label = "Actions",      width = 162, minWidth = 146, grow = 0,    align = "CENTER", noSort = true, isAction = true,
	  hint = "Mark Sold, log +Relist, Stop test, or Remove test record." },
}

---------------------------------------------------------------------------------------------------
-- Internal Mutable State
---------------------------------------------------------------------------------------------------

S.host = nil
S.latest = nil
S.view = nil
S.subView = "overview"     -- "overview" | "opportunities" | "tests"
S.groupBy = "brackets"     -- "brackets" | "categories" | "extensions"
S.filters = {}
for k, v in pairs(C.DEFAULT_FILTERS) do S.filters[k] = v end
S.sortByView = {
	overview      = { col = C.DEFAULT_SORT.overview.col,      asc = C.DEFAULT_SORT.overview.asc },
	opportunities = { col = C.DEFAULT_SORT.opportunities.col, asc = C.DEFAULT_SORT.opportunities.asc },
	tests         = { col = C.DEFAULT_SORT.tests.col,         asc = C.DEFAULT_SORT.tests.asc },
}
S.drilldown = nil          -- { groupBy, key, label } or nil
S.searchOverride = nil
S.dataset = nil
S.overviewRows = {}
S.opportunityRows = {}
S.testRows = {}
S.tables = {}
S.lastWidth = 960
S.lastHeight = 600
S.lastLoadedDB = nil
S.lastReconcileEcon = nil
S.lastReconcileSalesVer = -1
S.liveEventsRegistered = false
S.requestedItemIDs = {}
S.pendingItemInfoIDs = {}
S.itemInfoPending = false
S.dirty = true
S.buildToken = 0
S.debounceToken = 0
S.debouncePending = false
S.isBuilding = false
S.rebuildAfterBuild = false
S._lastScanBtnSig = nil
S._lastScanPillSig = nil
S._activeBuildSig = nil
S._justRefreshedOnShow = false
S.pendingPostBuildPatchIDs = {}
S._cancelListenerEng = nil

---------------------------------------------------------------------------------------------------
-- Secret-Value, Combat, Theme, Money & Formatting Helpers
---------------------------------------------------------------------------------------------------

function H.readable(v)
	local isSec = _G.issecretvalue
	if isSec then
		local ok, r = pcall(isSec, v)
		if ok and r then return false end
	end
	if type(v) == "table" then
		local isSecTbl = _G.issecrettable
		if isSecTbl then
			local ok, r = pcall(isSecTbl, v)
			if ok and r then return false end
		end
	end
	return true
end

function H.safeNum(v, fb)
	if not H.readable(v) then return fb end
	local n = tonumber(v)
	if n == nil or n ~= n or n == math.huge or n == -math.huge then return fb end
	return n
end

function H.safeStr(v, fb)
	if not H.readable(v) or type(v) ~= "string" then return fb end
	return v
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

function H.getEngine()
	local eng = ns.EquipFlipperEngine
	return (type(eng) == "table") and eng or nil
end

function H.getDB(ctx)
	local c = ctx or S.latest or S.host
	if type(c) == "table" and H.readable(c.db) and type(c.db) == "table" then
		return c.db
	end
	if H.readable(_G.MerchantMasterDB) and type(_G.MerchantMasterDB) == "table" then
		return _G.MerchantMasterDB
	end
	return nil
end

function H.getTheme(ctx)
	local c = ctx or S.latest or S.host
	if type(c) == "table" and type(c.theme) == "table" then
		return c.theme
	end
	return (type(ns.Theme) == "table") and ns.Theme or nil
end

function H.getPalette()
	local T = H.getTheme()
	if T and type(T.GetActivePalette) == "function" then
		local ok, p = pcall(T.GetActivePalette)
		if ok and type(p) == "table" then return p end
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
		textMuted = { 0.62, 0.64, 0.68, 1 },
		gold = { 0.98, 0.83, 0.32, 1 },
		accentBlue = { 0.20, 0.62, 1.00, 1 },
		textBlue = { 0.36, 0.72, 1.00, 1 },
		accentGreen = { 0.22, 0.82, 0.42, 1 },
		accentRed = { 1.00, 0.38, 0.40, 1 },
		accentOrange = { 1.00, 0.60, 0.20, 1 },
		accentPurple = { 0.85, 0.52, 1.00, 1 },
		frameBorder = { 0.75, 0.56, 0.18, 1 },
		glassHover = { 1, 1, 1, 0.06 },
		rowSelect = { 0.25, 0.55, 1.00, 0.18 },
		hexText = "ffffff",
		hexSecondary = "d2d6dc",
		hexMuted = "98989d",
		hexPositive = "30d158",
		hexDanger = "ff6165",
		hexWarning = "ff9f0a",
		hexOrange = "ff9230",
		hexBlue = "5ac8fa",
		hexPurple = "c87bff",
		hexGold = "ffd60a",
	}
end

function H.isCustomSkin()
	local T = H.getTheme()
	return T ~= nil and type(T.IsCustomSkin) == "function" and T.IsCustomSkin() == true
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
	if btn and type(btn.SetVariant) == "function" then
		btn:SetVariant(variant)
	end
end

function H.setBtnActive(btn, active)
	if btn and type(btn.SetActive) == "function" then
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
			fontSize = opts.fontSize or 10,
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
		local fs = H.makeFS(btn, opts.fontSize or 10, opts.weight or "semibold", "CENTER")
		fs:SetAllPoints()
		fs:SetText(text or "")
		btn.fs = fs
	end
	if onClick and btn.SetScript then
		btn:SetScript("OnClick", onClick)
	end
	return btn
end

function H.applyPlateColors(btn, fillCol, strokeCol, hoverCol, pressedCol, textCol)
	if not btn then return end
	local plate = btn._mmPlate
	if type(plate) == "table" then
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
		if strokeCol and plate.stroke and plate.stroke.SetColor then
			plate.stroke:SetColor(strokeCol[1], strokeCol[2], strokeCol[3], strokeCol[4] or 1)
			if plate.stroke.SetShown then plate.stroke:SetShown(true) end
		end
	end
	if btn.fs and btn.fs.SetTextColor and textCol then
		btn.fs:SetTextColor(textCol[1], textCol[2], textCol[3], textCol[4] or 1)
	end
end

function H.styleSegButton(btn, isActive, pal)
	if not btn then return end
	local on = (isActive == true)
	H.setBtnActive(btn, on)
	if not on then
		H.setBtnVariant(btn, "secondary")
		return
	end
	pal = pal or H.getPalette()
	local isCustom = H.isCustomSkin()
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
			{ 0.00, 0.38, 0.78, 0.96 },
			{ 0.00, 0.30, 0.65, 0.95 },
			{ 0.00, 0.44, 0.86, 1.0 },
			{ 0.00, 0.30, 0.66, 1.0 },
			{ 1, 1, 1, 1 }
		)
	else
		H.applyPlateColors(
			btn,
			{ ac[1], ac[2], ac[3], 0.28 },
			{ ac[1], ac[2], ac[3], 0.82 },
			{ ac[1], ac[2], ac[3], 0.36 },
			{ ac[1], ac[2], ac[3], 0.42 },
			{ 0.96, 0.98, 1.0, 1 }
		)
	end
end

function H.styleScanButton(btn, isScanning, pal)
	if not btn then return end
	if isScanning then
		H.setBtnVariant(btn, "secondary")
		return
	end
	H.setBtnVariant(btn, "primary")
	pal = pal or H.getPalette()
	local isCustom = H.isCustomSkin()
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
			{ 0.06, 0.48, 0.24, 0.98 },
			{ 0.04, 0.36, 0.18, 0.80 },
			{ 0.09, 0.56, 0.30, 1.0 },
			{ 0.04, 0.38, 0.19, 1.0 },
			{ 1, 1, 1, 1 }
		)
	else
		H.applyPlateColors(
			btn,
			{ 0.08, 0.48, 0.27, 0.98 },
			{ 0.34, 0.90, 0.56, 0.58 },
			{ 0.10, 0.52, 0.30, 1.0 },
			{ 0.06, 0.39, 0.22, 1.0 },
			{ 1, 1, 1, 1 }
		)
	end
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

function H.liftAndShowTooltip()
	local gt = _G.GameTooltip
	if not gt then return end
	local T = H.getTheme()
	if T and type(T.LiftTooltip) == "function" then
		pcall(T.LiftTooltip, gt)
	elseif ns._mmHostAnim and type(ns._mmHostAnim.LiftTooltip) == "function" then
		pcall(ns._mmHostAnim.LiftTooltip, gt)
	end
	gt:Show()
end

function H.hideTooltip()
	if type(_G.GameTooltip_Hide) == "function" then
		_G.GameTooltip_Hide()
	elseif _G.GameTooltip and type(_G.GameTooltip.Hide) == "function" then
		_G.GameTooltip:Hide()
	end
end

function H.attachTooltip(widget, title, body, anchor)
	if not widget or not widget.SetScript then return end
	H.hookScript(widget, "OnEnter", function(self)
		local gt = _G.GameTooltip
		if not gt then return end
		gt:SetOwner(self, anchor or "ANCHOR_BOTTOM")
		gt:AddLine(title or "", 1, 0.84, 0.25)
		if body and body ~= "" then
			gt:AddLine(body, 0.92, 0.92, 0.96, true)
		end
		H.liftAndShowTooltip()
	end)
	H.hookScript(widget, "OnLeave", H.hideTooltip)
end

function H.formatMoney(copper, signed)
	local val = H.safeNum(copper, nil)
	if val == nil then return "-" end
	local T = H.getTheme()
	if T and type(T.FormatMoneyText) == "function" then
		local ok, txt = pcall(T.FormatMoneyText, val, signed, true, nil, C.CURRENCY_SECTION)
		if ok and H.readable(txt) and type(txt) == "string" and txt ~= "" then
			return txt
		end
	end
	if type(ns.FormatMoneyCompact) == "function" then
		local ok, txt = pcall(ns.FormatMoneyCompact, val, signed, C.CURRENCY_SECTION)
		if ok and H.readable(txt) and type(txt) == "string" and txt ~= "" then
			return txt
		end
	end
	local neg = val < 0
	local n = floor(abs(val) + 0.5)
	local g = floor(n / 10000)
	local s = floor((n % 10000) / 100)
	local c = n % 100
	local out
	if g > 0 then
		out = (s > 0) and format("%dg %ds", g, s) or format("%dg", g)
	elseif s > 0 then
		out = (c > 0) and format("%ds %dc", s, c) or format("%ds", s)
	else
		out = format("%dc", c)
	end
	if neg then
		return "-" .. out
	elseif signed and n > 0 then
		return "+" .. out
	end
	return out
end

function H.formatMoneyPlain(copper)
	local val = H.safeNum(copper, nil)
	if not val or val <= 0 then return "" end
	if type(ns.FormatMoneyEdit) == "function" then
		local ok, txt = pcall(ns.FormatMoneyEdit, val)
		if ok and H.readable(txt) and type(txt) == "string" and txt ~= "" then
			return txt
		end
	end
	local n = floor(val + 0.5)
	local g = floor(n / 10000)
	local s = floor((n % 10000) / 100)
	local c = n % 100
	local parts = {}
	if g > 0 then parts[#parts + 1] = tostring(g) .. "g" end
	if s > 0 then parts[#parts + 1] = tostring(s) .. "s" end
	if c > 0 and g == 0 then parts[#parts + 1] = tostring(c) .. "c" end
	return tconcat(parts, " ")
end

function H.parseMoney(raw)
	if type(ns.ParseMoneyInput) == "function" then
		local ok, copper = pcall(ns.ParseMoneyInput, raw)
		if ok and H.readable(copper) and type(copper) == "number" and copper > 0 then
			return floor(copper + 0.5)
		end
		return nil
	end
	if type(raw) == "number" and raw > 0 then
		return floor(raw + 0.5)
	end
	if type(raw) ~= "string" then return nil end
	local s = lower(match(raw, "^%s*(.-)%s*$") or "")
	if s == "" then return nil end
	local g = tonumber(match(s, "(%d+%.?%d*)%s*g")) or 0
	local sv = tonumber(match(s, "(%d+%.?%d*)%s*s")) or 0
	local cp = tonumber(match(s, "(%d+%.?%d*)%s*c")) or 0
	if g > 0 or sv > 0 or cp > 0 then
		return floor(g * 10000 + sv * 100 + cp + 0.5)
	end
	local plain = tonumber(s)
	if plain and plain > 0 then
		return floor(plain * 10000 + 0.5)
	end
	return nil
end

function H.formatAge(sec)
	local s = H.safeNum(sec, nil)
	if not s or s < 0 then return "No Scan" end
	if s < 60 then return "Just now" end
	if s < 3600 then return format("%dm ago", floor(s / 60)) end
	if s < 86400 then return format("%dh ago", floor(s / 3600)) end
	return format("%dd ago", floor(s / 86400))
end

function H.qualityHex(q, pal)
	local qi = floor(H.safeNum(q, 1) or 1)
	local isLight = (pal and pal.mode == "light")
	local map = isLight and C.QUALITY_HEX_LIGHT or C.QUALITY_HEX_DARK
	return map[qi] or map[1]
end

function H.tierHex(tier, pal)
	local isLight = (pal and pal.mode == "light")
	if tier == 1 then
		return (pal and pal.hexPositive) or (isLight and "007a2b" or "30d158")
	elseif tier == 2 then
		return (pal and pal.hexBlue) or (isLight and "0052b0" or "5ac8fa")
	elseif tier == 3 then
		return (pal and pal.hexPurple) or (isLight and "6d1eb0" or "c87bff")
	end
	return (pal and (pal.hexWarning or pal.hexOrange)) or (isLight and "9e4b00" or "ff9f0a")
end

function H.resolveEconKey(ctx)
	local c = ctx or S.latest or S.host
	if type(c) == "table" then
		local ek = H.safeStr(c.econKey)
		if ek and ek ~= "" then return ek end
		if type(c.econInfo) == "table" then
			local e2 = H.safeStr(c.econInfo.effectiveKey) or H.safeStr(c.econInfo.key)
			if e2 and e2 ~= "" then return e2 end
		end
	end
	if ns.ArmoryDB and type(ns.ArmoryDB.ResolveEconKey) == "function" then
		local ok, ek = pcall(ns.ArmoryDB.ResolveEconKey, c)
		if ok and H.readable(ek) and type(ek) == "string" and ek ~= "" then
			return ek
		end
	end
	if type(ns.DetectActiveEconomy) == "function" then
		local ok, ek = pcall(ns.DetectActiveEconomy)
		if ok and H.readable(ek) and type(ek) == "string" and ek ~= "" then
			return ek
		end
	end
	return "Normal-Horde"
end

function H.resolveSearchText()
	if type(S.searchOverride) == "string" then
		return S.searchOverride
	end
	local c = S.latest or S.host
	if type(c) == "table" and H.readable(c.search) and type(c.search) == "string" then
		return c.search
	end
	return ""
end

---------------------------------------------------------------------------------------------------
-- Saved Preferences Persistence
---------------------------------------------------------------------------------------------------

function H.ensurePrefs(db)
	if type(db) ~= "table" then return nil end
	if type(db.equipFlipperPrefs) ~= "table" then
		db.equipFlipperPrefs = {}
	end
	local p = db.equipFlipperPrefs
	if type(p.sort) ~= "table" then p.sort = {} end
	return p
end

function H.normalizeOppSortCol(col)
	local eng = H.getEngine()
	local norm = col
	if eng and type(eng.NormalizeOpportunitySortCol) == "function" then
		local ok, res = pcall(eng.NormalizeOpportunitySortCol, col)
		if ok and type(res) == "string" and res ~= "" then
			norm = res
		end
	elseif type(col) == "string" then
		if col == "avgSellCopper" then
			norm = "targetEvalPrice"
		elseif col == "expDepositBurn" then
			norm = "dmr"
		elseif col == "baseSalesPerDay" then
			norm = "demandScore"
		elseif col == "roiPct" then
			norm = "netProfit"
		end
	end
	if type(norm) == "string" and C.VALID_OPP_SORT_COLS[norm] then
		return norm
	end
	return C.DEFAULT_SORT.opportunities.col
end

function H.savePrefs(dbArg)
	local db = (type(dbArg) == "table") and dbArg or H.getDB()
	local p = H.ensurePrefs(db)
	if not p then return end
	p.subView = S.subView
	p.groupBy = S.groupBy
	p.durationHours = S.filters.durationHours
	p.hideDepositTraps = S.filters.hideDepositTraps == true
	p.hideCraftedGlut = S.filters.hideCraftedGlut == true
	p.maxStock = S.filters.maxStock
	p.listFilter = S.filters.listFilter
	p.sweepMode = S.filters.sweepMode == true
	p.maxBuyCopper = S.filters.maxBuyCopper
	p.minProfitCopper = S.filters.minProfitCopper
	p.minRoiPct = S.filters.minRoiPct
	p.tierFilter = S.filters.tierFilter
	p.testStatusFilter = S.filters.testStatusFilter
	p.sort = {
		overview      = { col = S.sortByView.overview.col,      asc = S.sortByView.overview.asc == true },
		opportunities = { col = H.normalizeOppSortCol(S.sortByView.opportunities.col), asc = S.sortByView.opportunities.asc == true },
		tests         = { col = S.sortByView.tests.col,         asc = S.sortByView.tests.asc == true },
	}
end

function H.loadPrefs(dbArg)
	local db = (type(dbArg) == "table") and dbArg or H.getDB()
	if type(db) ~= "table" then return end
	S.lastLoadedDB = db
	local p = H.readable(db.equipFlipperPrefs) and type(db.equipFlipperPrefs) == "table" and db.equipFlipperPrefs or nil
	if not p then return end

	if p.subView == "overview" or p.subView == "opportunities" or p.subView == "tests" then
		S.subView = p.subView
	end
	if p.groupBy == "brackets" or p.groupBy == "categories" or p.groupBy == "extensions" then
		S.groupBy = p.groupBy
	end
	local dh = H.safeNum(p.durationHours, nil)
	if dh == 2 or dh == 8 or dh == 24 then
		S.filters.durationHours = dh
	end
	if type(p.hideDepositTraps) == "boolean" then
		S.filters.hideDepositTraps = p.hideDepositTraps
	end
	if type(p.hideCraftedGlut) == "boolean" then
		S.filters.hideCraftedGlut = p.hideCraftedGlut
	end
	local ms = H.safeNum(p.maxStock, nil)
	if ms ~= nil and ms >= 0 then
		S.filters.maxStock = floor(ms)
	end
	if p.listFilter == "all" or p.listFilter == "good" or p.listFilter == "bad" or p.listFilter == "any" or p.listFilter == "neutral" then
		S.filters.listFilter = p.listFilter
	end
	if type(p.sweepMode) == "boolean" then
		S.filters.sweepMode = p.sweepMode
	end
	local mb = H.safeNum(p.maxBuyCopper, nil)
	if mb ~= nil and mb >= 0 then S.filters.maxBuyCopper = floor(mb) end
	local mp = H.safeNum(p.minProfitCopper, nil)
	if mp ~= nil then S.filters.minProfitCopper = floor(mp) end
	local mr = H.safeNum(p.minRoiPct, nil)
	if mr ~= nil then S.filters.minRoiPct = mr end
	if type(p.tierFilter) == "string" and p.tierFilter ~= "" then
		S.filters.tierFilter = p.tierFilter
	end
	if p.testStatusFilter == "all" or p.testStatusFilter == "active" or p.testStatusFilter == "sold" or p.testStatusFilter == "stopped" then
		S.filters.testStatusFilter = p.testStatusFilter
	end
	if type(p.sort) == "table" then
		for k, def in pairs(C.DEFAULT_SORT) do
			local ps = type(p.sort[k]) == "table" and p.sort[k] or nil
			if ps and type(ps.col) == "string" and ps.col ~= "" then
				local col = (k == "opportunities") and H.normalizeOppSortCol(ps.col) or ps.col
				S.sortByView[k] = { col = col, asc = ps.asc == true }
			else
				S.sortByView[k] = { col = def.col, asc = def.asc }
			end
		end
	end
	H.syncHostSortForTable("opportunities", "equip_flipper")
end

function H.syncHostSortForTable(subKey, tabKey)
	if not (ns.app and type(ns.app.sortState) == "table" and tabKey) then return end
	local st = S.sortByView[subKey]
	if st then
		ns.app.sortState[tabKey] = { col = st.col, asc = st.asc == true }
	end
end

---------------------------------------------------------------------------------------------------
-- Protected Verify / Buy, Cross-Links & Scan Actions
---------------------------------------------------------------------------------------------------

function H.switchWorkspaceTab(tabKey)
	if not tabKey or tabKey == "equip_flipper" then return end
	if ns.app and type(ns.app.setTab) == "function" then
		ns.app.setTab(tabKey)
	elseif _G.MerchantMasterAPI and type(_G.MerchantMasterAPI.SetTab) == "function" then
		_G.MerchantMasterAPI.SetTab(tabKey)
	end
end

function H.runEquipmentScanClick()
	if H.combatLocked() then
		H.showToast("Cannot scan Auction House while in combat.", "warning")
		return false, "combat"
	end
	local mSt = ns.MarketScan and type(ns.MarketScan.GetState) == "function" and ns.MarketScan.GetState() or nil
	if type(mSt) == "table" and mSt.active == true then
		H.showToast("An Auction House scan is already running.", "info")
		H.syncScanControls(mSt)
		return false, "busy"
	end
	local ctx = S.latest or S.host or {}
	local fn = ctx.startArmoryScan or (S.host and S.host.startArmoryScan)
		or (ns.MarketScan and ns.MarketScan.StartArmoryEquipmentScan)
	if type(fn) ~= "function" then
		H.showToast("Equipment AH scan is unavailable.", "warning")
		return false, "unavailable"
	end
	local ok, started, reason = pcall(fn)
	if not ok then
		H.showToast("Equipment AH scan failed to start.", "warning")
		return false, "error"
	end
	if started == false then
		if reason == "ah_closed" then
			H.showToast("Open the Auction House before scanning equipment.", "warning")
		elseif reason == "busy" or reason == "already_active" then
			H.showToast("AH busy with another scan/purchase.", "warning")
		elseif reason == "combat" then
			H.showToast("Cannot scan Auction House while in combat.", "warning")
		else
			H.showToast("Could not start Equipment AH scan (" .. tostring(reason or "unavailable") .. ").", "warning")
		end
		H.syncScanControls()
		return false, reason or "failed"
	elseif reason == "already_active" then
		H.showToast("An Auction House scan is already running.", "info")
	end
	H.syncScanControls()
	return true, nil
end

-- Protected Verify / Buy: strictly synchronous from OnClick; dynamic ns.AHBuyEngine lookup.
function EFUI.TriggerVerifyBuy(row)
	if type(row) ~= "table" then
		return false, "invalid"
	end
	local itemID = H.safeNum(row.itemID, 0) or 0
	if itemID <= 0 then
		return false, "invalid"
	end
	if H.combatLocked() then
		H.showToast("Cannot buy at AH while in combat", "warning")
		return false, "combat"
	end
	local modernOpen = H.shown(_G.AuctionHouseFrame)
	local classicOpen = H.shown(_G.AuctionFrame)
	if not modernOpen and not classicOpen then
		H.showToast("Open the Auction House to verify & buy", "warning")
		return false, "ah_closed"
	end

	-- Dynamic lookup at click time (AHBuyEngine.lua loads later in MerchantMaster.toc)
	local buyEng = ns.AHBuyEngine
	local st = (type(buyEng) == "table" and type(buyEng.GetState) == "function") and buyEng.GetState() or nil
	local ok, res, reason
	if type(st) == "table" and st.active == true and type(buyEng.SelectItem) == "function" then
		ok, res, reason = pcall(buyEng.SelectItem, {
			itemID = floor(itemID),
			itemLevel = floor(H.safeNum(row.itemLevel, 0) or 0),
			itemSuffix = floor(H.safeNum(row.suffixID, 0) or 0),
			name = row.name,
			quality = row.quality,
			icon = row.icon,
			isCommodity = false,
		})
	else
		local ctx = S.latest or S.host or {}
		local searchFn = ctx.searchAH or (S.host and S.host.searchAH) or (ns.app and ns.app.searchAH)
		if type(searchFn) ~= "function" then
			H.showToast("Auction House search is unavailable.", "warning")
			return false, "unavailable"
		end
		ok, res, reason = pcall(searchFn, row.name, 1, floor(itemID), {
			suffixID = floor(H.safeNum(row.suffixID, 0) or 0),
			fallbackName = row.name,
			fromArmory = true,
		})
	end

	if not ok then
		H.showToast("Could not verify item at Auction House.", "error")
		return false, "error"
	end
	if res == false then
		if reason == "combat" then
			H.showToast("Cannot buy at AH while in combat", "warning")
		elseif reason == "ah_closed" then
			H.showToast("Open the Auction House to verify & buy", "warning")
		elseif reason == "busy" then
			H.showToast("AH busy with another scan/purchase", "warning")
		elseif reason == "legacy_ah" then
			H.showToast("Switch to the Auction House Buy tab to verify & buy", "warning")
		else
			H.showToast("Could not verify item at Auction House (" .. tostring(reason or "unavailable") .. ")", "warning")
		end
		return false, reason or "failed"
	end
	return true, nil
end

function H.openArmoryForRow(row)
	if type(row) ~= "table" then return false end
	local ctx = S.latest or S.host or {}
	local fn = ctx.openArmoryItem or (S.host and S.host.openArmoryItem) or (ns.app and ns.app.openArmoryItem)
	if type(fn) == "function" then
		pcall(fn, {
			itemID = row.itemID,
			name = row.baseName or row.name,
			baseName = row.baseName,
			suffixID = row.suffixID,
		})
		return true
	end
	if ns.app and type(ns.app.setTab) == "function" then
		ns.app.setTab("armory")
		return true
	end
	return false
end

function H.openDeepAnalysisForRow(row)
	if type(row) ~= "table" then return false end
	local itemID = H.safeNum(row.itemID, 0) or 0
	if itemID <= 0 then return false end
	local ctx = S.latest or S.host or {}
	local fn = ctx.openDeepAnalysis
		or (S.host and S.host.openDeepAnalysis)
		or (ns.app and ns.app.openDeepAnalysis)
		or (_G.MerchantMasterAPI and _G.MerchantMasterAPI.OpenDeepAnalysis)
	if type(fn) == "function" then
		pcall(fn, {
			kind = "item",
			itemID = floor(itemID),
			name = row.baseName or row.name,
			icon = row.icon,
		}, { tab = "equip_flipper" })
		return true
	end
	return false
end

function H.tryLinkRowToChat(row)
	if type(row) ~= "table" then return false end
	local link = H.safeStr(row.link)
	if not link or link == "" then return false end
	if type(_G.ChatEdit_InsertLink) == "function" then
		local ok, inserted = pcall(_G.ChatEdit_InsertLink, link)
		if ok and inserted then return true end
	end
	if type(_G.HandleModifiedItemClick) == "function" then
		pcall(_G.HandleModifiedItemClick, link)
		return true
	end
	return false
end

function EFUI.JumpToMMCancel()
	local modernOpen = H.shown(_G.AuctionHouseFrame)
	local classicOpen = H.shown(_G.AuctionFrame)
	if not modernOpen and not classicOpen then
		H.showToast("Open the Auction House to jump to MM Cancel.", "warning")
		return false, "ah_closed"
	end
	if ns.AHCancelTab and type(ns.AHCancelTab.SelectTab) == "function" then
		local ok, res = pcall(ns.AHCancelTab.SelectTab)
		if ok and res ~= false then
			return true, nil
		end
	end
	H.showToast("MM Cancel tab is unavailable.", "warning")
	return false, "unavailable"
end

function EFUI.SetRowListStatus(row, status)
	if type(row) ~= "table" then return false, "invalid" end
	local eng = H.getEngine()
	if not (eng and type(eng.SetListStatus) == "function") then
		return false, "unavailable"
	end
	local econ = (S.dataset and S.dataset.econKey) or H.resolveEconKey()
	local pKey = H.safeStr(row.personalKey)
	if (not pKey or pKey == "") and row.itemID and type(eng.MakePersonalKey) == "function" then
		pKey = eng.MakePersonalKey(row.itemID, row.canonicalSuffixName)
	end
	if not pKey or pKey == "" then
		return false, "invalid"
	end
	local ok, res = eng.SetListStatus(econ, pKey, status)
	if not ok then
		H.showToast("Could not update list override.", "warning")
		return false, res
	end
	local nm = tostring(row.name or "Item")
	if status == "good" then
		H.showToast("Pinned " .. nm .. " to Good List.", "success")
	elseif status == "bad" then
		H.showToast("Banned " .. nm .. " to Bad List.", "info")
	elseif status == "unbanned" then
		H.showToast("Unbanned " .. nm .. " (auto-bad suppressed).", "info")
	else
		H.showToast("Cleared list override for " .. nm .. ".", "info")
	end
	S.dataset = nil
	if S.view then
		H.refreshDataAndRender()
	end
	return true, res
end

function H.onCancelEngineChanged()
	if not S.dataset then return end
	local eng = H.getEngine()
	if not (eng and type(eng.RefreshUndercutFlags) == "function") then return end
	local econ = S.dataset.econKey or H.resolveEconKey()
	local changed = eng.RefreshUndercutFlags(S.dataset, econ)
	if (changed or 0) > 0 and S.view and H.shown(S.view) and S.subView == "opportunities" then
		H.renderActiveSubView()
	end
end

function H.ensureCancelListener()
	local ce = ns.AHCancelEngine
	if type(ce) == "table" and type(ce.RegisterListener) == "function" then
		if S._cancelListenerEng ~= ce then
			S._cancelListenerEng = ce
			pcall(ce.RegisterListener, H.onCancelEngineChanged)
		end
	end
end

function H.requestVendorSellHydration(row)
	if type(row) ~= "table" or (row.depositUnknown ~= true and row.needsLiveHydration ~= true) then return end
	local id = floor(H.safeNum(row.itemID, 0) or 0)
	if id <= 0 or S.requestedItemIDs[id] then return end
	S.requestedItemIDs[id] = true
	local fn = ns.GetLinkVerifiedVendorSell or (ns.SniperEngine and ns.SniperEngine.GetLinkVerifiedVendorSell)
	if type(fn) == "function" then
		pcall(fn, id, row.link, true)
	end
end

---------------------------------------------------------------------------------------------------
-- Tooltips: Overview Group, Opportunity Pricing/Demand/Deposit, and Market Test
---------------------------------------------------------------------------------------------------

function H.showOverviewTooltip(owner, g)
	local gt = _G.GameTooltip
	if not (gt and type(g) == "table") then return end
	local pal = H.getPalette()
	gt:SetOwner(owner, "ANCHOR_RIGHT")
	gt:AddLine(tostring(g.label or "Group"), 1, 0.84, 0.25)
	gt:AddDoubleLine("Active Variants", tostring(g.activeVariants or 0), 0.78, 0.80, 0.84, 1, 1, 1)
	gt:AddDoubleLine("Median Live Ask", H.formatMoney(g.medianAsk), 0.78, 0.80, 0.84, 1, 1, 1)
	gt:AddDoubleLine("Avg Sell (T1-T3)", g.avgSellCopper and H.formatMoney(g.avgSellCopper) or "-", 0.78, 0.80, 0.84, 1, 1, 1)
	if g.suffixPremium ~= nil then
		gt:AddDoubleLine("Suffix Multiplier", format("%.2fx", g.suffixPremium), 0.78, 0.80, 0.84, 0.65, 0.88, 1)
	end
	local tc = g.tierCounts or {}
	gt:AddDoubleLine(
		"Tier Breakdown",
		format("T1:%d  T2:%d  T3:%d  T4:%d", tc[1] or 0, tc[2] or 0, tc[3] or 0, tc[4] or 0),
		0.78, 0.80, 0.84, 0.90, 0.90, 0.95
	)
	gt:AddDoubleLine(
		"Deposit Traps",
		format("%d / %d (%.0f%%)", g.trapCount or 0, g.activeVariants or 0, g.trapSharePct or 0),
		0.78, 0.80, 0.84, 1, 0.65, 0.30
	)
	gt:AddDoubleLine("Ready Flips", tostring(g.readyFlips or 0), 0.78, 0.80, 0.84, 0.25, 0.90, 0.45)
	gt:AddDoubleLine("Gold Potential", H.formatMoney(g.goldPotential), 0.78, 0.80, 0.84, 0.25, 0.90, 0.45)
	if (g.tier4Count or 0) > 0 and g.avgSellCopper == nil then
		gt:AddLine(format("All %d variant(s) are Tier 4 (Test the Market); Avg Sell displays '-'.", g.tier4Count), 1, 0.75, 0.30, true)
	end
	local hintCol = (pal and pal.accentBlue) or { 0.36, 0.72, 1.0 }
	gt:AddLine("Click row to drill down into Flip Opportunities.", hintCol[1], hintCol[2], hintCol[3], true)
	H.liftAndShowTooltip()
end

function H.showOpportunityTooltip(owner, row)
	local gt = _G.GameTooltip
	if not (gt and type(row) == "table") then return end
	H.requestVendorSellHydration(row)

	local pal = H.getPalette()
	local qHex = H.qualityHex(row.quality, { mode = "dark" })
	local tier = row.priceTier or 4
	local srcCode = C.TIER_SOURCE_CODE[tier] or "T"
	local tierLbl = row.priceTierLabel or C.TIER_FULL_LABEL[tier] or "Test the Market"

	gt:SetOwner(owner, "ANCHOR_RIGHT")
	gt:AddLine("|cff" .. qHex .. tostring(row.name or "Unknown") .. "|r", 1, 1, 1)
	gt:AddLine(format("Lv %d  |  %s  |  Bracket %s  |  %s",
		row.effLv or 1,
		tostring(row.catFullLabel or row.catLabel or "-"),
		tostring(row.bracketLabel or "-"),
		tostring(row.extensionLabel or "No Suffix")), 0.72, 0.76, 0.84)

	-- Pricing tier & formula section
	gt:AddLine(" ", 1, 1, 1)
	gt:AddLine(format("Pricing Source: [%s] T%d - %s", srcCode, tier, tierLbl), 1, 0.84, 0.25)
	if type(row.priceTooltipLines) == "table" then
		for i = 1, #row.priceTooltipLines do
			local ln = row.priceTooltipLines[i]
			if type(ln) == "string" and ln ~= "" then
				gt:AddLine(ln, 0.92, 0.94, 0.98, true)
			end
		end
	end
	if row.peerColdStart or (S.dataset and S.dataset.isColdStart and tier >= 3) then
		gt:AddLine("Cold-Start Mode: Peer Estimate bootstrapped from live multi-listing peers; scan daily for 2-3 days to upgrade to T2/T1.", 1.0, 0.76, 0.30, true)
	end
	if row.singleSellerAsk then
		gt:AddLine("Single-Seller Ask: max daily listing count is 1; verify against inflated ask bait.", 1.0, 0.58, 0.22, true)
	end
	if row.wallClamped then
		gt:AddLine(format("wallClamped: capped at 98%% of 2nd ask %s -> %s (%d live listings).",
			H.formatMoney(row.liveSecondC), H.formatMoney(row.wallCap), row.liveCount or 0), 0.98, 0.72, 0.28, true)
	end
	if row.isCompCapped then
		local subNm = H.safeStr(row.compCeilingSubName) or H.safeStr(row.compSubstituteName) or "Comparable Gear"
		local subAsk = row.compCeilingAsk and (" (" .. H.formatMoney(row.compCeilingAsk) .. ")") or ""
		gt:AddLine(format("Comp Ceiling: capped at %s via 95%% of %s%s.",
			H.formatMoney(row.compCeilingCopper or row.targetEvalPrice), subNm, subAsk), 0.55, 0.85, 1.0, true)
		if row.rawAvgSellCopper and row.rawAvgSellCopper > (row.targetEvalPrice or 0) then
			gt:AddDoubleLine("Pre-Cap Target", H.formatMoney(row.rawAvgSellCopper), 0.75, 0.78, 0.84, 0.80, 0.84, 0.90)
		end
	end
	if row.isCraftedGlut then
		gt:AddLine(format("Crafted Glut: recipe exists (1/%d roll craft cost %s, base listed %d).",
			row.craftPoolCount or 1, H.formatMoney(row.craftCost), row.baseListed or 0), 1.0, 0.50, 0.35, true)
	end

	-- Demand breakdown section
	gt:AddLine(" ", 1, 1, 1)
	gt:AddLine(format("Demand Score: %d / 100 (Breadth %d + Stat %d + Liq %d + Dep %d)",
		row.demandScore or 0, row.breadthPts or 0, row.statPts or 0, row.liqPts or 0, row.depositBonus or 0), 0.45, 0.82, 1.0)
	local clsParts = {}
	if type(row.usableClasses) == "table" then
		for i = 1, #row.usableClasses do
			local cf = row.usableClasses[i]
			clsParts[#clsParts + 1] = C.CLASS_LABEL[cf] or cf
		end
	end
	local roleParts = {}
	if type(row.usableRoles) == "table" then
		for i = 1, #row.usableRoles do
			local rl = row.usableRoles[i]
			roleParts[#roleParts + 1] = C.ROLE_LABEL[rl] or rl
		end
	end
	gt:AddDoubleLine("Usable Classes", #clsParts > 0 and tconcat(clsParts, ", ") or "None", 0.75, 0.78, 0.84, 0.94, 0.95, 0.98)
	gt:AddDoubleLine("Matched Roles", #roleParts > 0 and tconcat(roleParts, ", ") or "None", 0.75, 0.78, 0.84, 0.94, 0.95, 0.98)
	gt:AddDoubleLine(
		"Base-Item Demand (Base/d)",
		format("%.2f/day (%d listed, pooled base #%d)", row.baseSalesPerDay or 0, row.baseListed or 0, row.itemID or 0),
		0.75, 0.78, 0.84, 0.85, 0.92, 1.0
	)

	-- Sweep & Live Stock Depth section
	gt:AddLine(" ", 1, 1, 1)
	gt:AddLine("Sweep & Stock Depth", 1, 0.84, 0.25)
	if row.hasLadder == true and row.sweepExact == true then
		gt:AddDoubleLine(
			"Live / Competitive Stock",
			format("%d listed (%d competitive <= 110%% Target)", row.liveCount or 1, row.competitiveCount or row.liveCount or 1),
			0.75, 0.78, 0.84, 0.94, 0.95, 0.98
		)
		gt:AddDoubleLine(
			"Qualifying Sweep Qty",
			format("%dx  |  Tot Buy %s  |  Tot Sell %s",
				row.sweepQty or 0, H.formatMoney(row.totalBuyCopper), H.formatMoney(row.totalSellCopper)),
			0.75, 0.78, 0.84, 0.35, 0.92, 0.55
		)
		if row.maxBuyableRung ~= nil then
			gt:AddDoubleLine(
				"Max Buyable Rung / Sweep Net",
				format("<= %s  |  %s", H.formatMoney(row.maxBuyableRung), H.formatMoney(row.sweepNetProfit, true)),
				0.75, 0.78, 0.84, 0.35, 0.92, 0.55
			)
		end
	else
		gt:AddDoubleLine(
			"Browse-Only Stock",
			format(">= %d listed (open item on AH for exact ladder)", row.liveCount or 1),
			0.75, 0.78, 0.84, 0.85, 0.88, 0.94
		)
		gt:AddLine("Sweep Note: Browse-only row counts >= 1 unit until live item depth is loaded.", 0.76, 0.80, 0.86, true)
	end

	-- Empirical 60d Score & Good/Bad List section
	gt:AddLine(" ", 1, 1, 1)
	if row.empScore ~= nil then
		local scoreStr = (row.empScoreSource == "cohort")
			and format("~%d/10 (Cohort, %.0f settled)", floor(row.empScore + 0.5), row.empCohortSettled or 0)
			or format("%d/10 (Item 60d, %.1f settled)", floor(row.empScore + 0.5), row.empEffSettled or 0)
		gt:AddDoubleLine("Empirical Score (60d)", scoreStr, 0.75, 0.78, 0.84, 0.55, 0.88, 1.0)
	else
		gt:AddDoubleLine("Empirical Score (60d)", "- (insufficient history)", 0.75, 0.78, 0.84, 0.68, 0.70, 0.74)
	end
	local pSold60 = row.personalSoldCount60 or row.personalSoldCount or 0
	local pExp60 = row.personalExpireCount or 0
	local pCan60 = row.personalCancelCount or 0
	if pSold60 > 0 or pExp60 > 0 or pCan60 > 0 then
		local ttsStr = (row.personalMedianTtsHours ~= nil) and format("%.1fh", row.personalMedianTtsHours) or "-"
		gt:AddDoubleLine(
			"60d Sold / Exp / Can",
			format("%d / %d / %d  |  TTS %s  |  Net %s",
				pSold60, pExp60, pCan60, ttsStr, H.formatMoney(row.personalRealizedNetProfit or 0, true)),
			0.75, 0.78, 0.84, 0.92, 0.94, 0.98
		)
	end
	if row.listStatus ~= nil or row.listOverride ~= nil then
		local stLbl = (row.listStatus == "good" and "Good List [+]")
			or (row.listStatus == "bad" and "Bad List [!]")
			or (row.listOverride == "unbanned" and "Unbanned (Manual)")
			or "Neutral"
		local rsn = row.listReason and (" (" .. tostring(row.listReason) .. ")") or ""
		gt:AddDoubleLine("List Status", stLbl .. rsn, 0.75, 0.78, 0.84, 1.0, 0.88, 0.45)
	end

	-- WoW: Forever deposit burn & margin section
	gt:AddLine(" ", 1, 1, 1)
	local houseLbl = row.isNeutral and "Neutral Blackwater AH (15% cut, 5x deposits)" or "Faction AH (5% cut)"
	gt:AddLine("WoW: Forever Deposit Burn - " .. houseLbl, 1, 0.84, 0.25)
	if row.depositUnknown then
		gt:AddLine("Vendor sell uncached: deposit unknown (excluded from Ready Flips until item cache hydrates).", 1.0, 0.45, 0.45, true)
		gt:AddDoubleLine("Gross Margin (pre-deposit)", H.formatMoney(row.grossMargin, true), 0.75, 0.78, 0.84, 0.95, 0.95, 0.95)
	else
		local vsTag = (row.vendorSellSource == "live" and "Live")
			or (row.vendorSellSource == "db2" and "DB2")
			or (row.vendorSellSource == "est" and "Est")
			or "Live"
		gt:AddDoubleLine(
			format("Per-Relist Deposit (%dh)", row.durationHours or 8),
			format("%s (Vendor %s, %s)", H.formatMoney(row.depPerRelist), H.formatMoney(row.vendorSell), vsTag),
			0.75, 0.78, 0.84, 1, 1, 1
		)
		gt:AddDoubleLine(
			"Exp. Deposit Burn",
			format("%s x %.2f failed (%s) = %s",
				H.formatMoney(row.depPerRelist),
				row.expFailedRelists or max(0, (row.expRelists or 1.0) - 1.0),
				tostring(row.expRelistsSource or "model"),
				H.formatMoney(row.expDepositBurn)),
			0.75, 0.78, 0.84, 1.0, 0.78, 0.45
		)
		local dmrPctStr = (row.dmr ~= nil) and format("%.1f%%", row.dmr * 100) or "-"
		gt:AddDoubleLine(
			"Gross Margin / DMR",
			format("%s  |  DMR %s", H.formatMoney(row.grossMargin, true), dmrPctStr),
			0.75, 0.78, 0.84, 0.95, 0.95, 0.98
		)
		local profR, profG, profB = 0.25, 0.90, 0.45
		if (row.netProfit or 0) <= 0 then profR, profG, profB = 1.0, 0.42, 0.42 end
		gt:AddDoubleLine(
			"Net Profit / ROI %",
			format("%s  (ROI %.1f%%)", H.formatMoney(row.netProfit, true), row.roiPct or 0),
			0.75, 0.78, 0.84, profR, profG, profB
		)
		if row.isDepositTrap then
			gt:AddLine("DEPOSIT TRAP: DMR exceeds 35% gate or single relist exceeds 25% of gross margin.", 1.0, 0.36, 0.38, true)
		end
		if row.suggest2hHint == true and type(row.hint2hText) == "string" and row.hint2hText ~= "" then
			gt:AddLine(row.hint2hText, 0.45, 0.86, 1.0, true)
		end
	end

	if row.isUndercut == true then
		gt:AddLine(" ", 1, 1, 1)
		local uci = type(row.undercutInfo) == "table" and row.undercutInfo or nil
		if uci and (uci.myBuyout or 0) > 0 then
			gt:AddLine(format("[UC] UNDERCUT ON AH: Yours %s vs Min %s (-%s). Click [UC] or Right-Click -> Jump to MM Cancel.",
				H.formatMoney(uci.myBuyout), H.formatMoney(uci.marketMin), H.formatMoney(uci.undercutBy)), 1.0, 0.42, 0.44, true)
		else
			gt:AddLine("[UC] UNDERCUT ON AH: Click [UC] or Right-Click -> Jump to MM Cancel.", 1.0, 0.42, 0.44, true)
		end
	end

	gt:AddLine(" ", 1, 1, 1)
	local ac = (pal and pal.accentBlue) or { 0.36, 0.72, 1.0 }
	gt:AddLine("Right-click: Actions Menu  |  Alt+Click: Deep Analysis  |  Shift-click: Link in chat", ac[1], ac[2], ac[3], true)
	H.liftAndShowTooltip()
end

function H.showTestTooltip(owner, t)
	local gt = _G.GameTooltip
	if not (gt and type(t) == "table") then return end
	local totalRelists = (H.safeNum(t.relistCount, 0) or 0) + (H.safeNum(t.manualRelists, 0) or 0)
	gt:SetOwner(owner, "ANCHOR_RIGHT")
	gt:AddLine(tostring(t.name or "Market Test"), 1, 0.84, 0.25)
	gt:AddDoubleLine("Variant Key", tostring(t.variantKey or "-"), 0.75, 0.78, 0.84, 0.92, 0.94, 0.98)
	gt:AddDoubleLine("Status", upper(tostring(t.status or "active")), 0.75, 0.78, 0.84, 1, 1, 1)
	gt:AddDoubleLine("Buy Cost", H.formatMoney(t.buyCopper), 0.75, 0.78, 0.84, 1, 1, 1)
	gt:AddDoubleLine("Target Price", H.formatMoney(t.targetCopper), 0.75, 0.78, 0.84, 0.45, 0.85, 1)
	gt:AddDoubleLine(
		format("Per-Relist Dep (%dh)", t.durationHours or 8),
		H.formatMoney(t.depPerRelist),
		0.75, 0.78, 0.84, 1, 1, 1
	)
	gt:AddDoubleLine(
		"Relists (Auto + Manual)",
		format("%d / %d (%d auto, %d manual, %d failed)",
			totalRelists, t.maxRelists or 0, t.relistCount or 0, t.manualRelists or 0, t.failedCycles or 0),
		0.75, 0.78, 0.84, 1, 1, 1
	)
	gt:AddDoubleLine(
		"Deposit Spent / Budget",
		format("%s / %s", H.formatMoney(t.depositSpent or 0), H.formatMoney(t.depositBudget or 0)),
		0.75, 0.78, 0.84, 1, 0.78, 0.45
	)
	if t.status == "sold" then
		gt:AddDoubleLine("Sold Price", H.formatMoney(t.soldCopper), 0.75, 0.78, 0.84, 0.25, 0.90, 0.45)
		gt:AddDoubleLine("Net Realized P/L", H.formatMoney(t.netRealized, true), 0.75, 0.78, 0.84, 0.25, 0.90, 0.45)
	end
	if t.status == "active" and t.stopLossHit then
		gt:AddLine("STOP-LOSS REACHED: Relist cap or deposit budget hit. Consider cutting price or exiting via vendor/disenchant.", 1.0, 0.36, 0.38, true)
	end
	H.liftAndShowTooltip()
end

---------------------------------------------------------------------------------------------------
-- Table Cell Initialization & Row Binders (Zero Frame Allocation After First Init)
---------------------------------------------------------------------------------------------------

function H.prepareRowBase(r, cols, rowH)
	if S.host and type(S.host.applyRowHighlight) == "function" then
		pcall(S.host.applyRowHighlight, r)
	end
	if r.sep and type(r.sep.ClearAllPoints) == "function" then
		r.sep:ClearAllPoints()
		r.sep:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 8, 0)
		r.sep:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -8, 0)
		if r.sep.SetHeight then r.sep:SetHeight(1) end
	end
	r.cells = {}
	r.cellsByKey = {}
	for i = 1, #cols do
		local col = cols[i]
		local cell = _G.CreateFrame("Frame", nil, r)
		cell:SetHeight(rowH)
		if cell.SetClipsChildren then cell:SetClipsChildren(true) end
		cell._colKey = col.key
		if col.icon then
			local icon = cell:CreateTexture(nil, "ARTWORK")
			icon:SetSize(14, 14)
			icon:SetPoint("LEFT", cell, "LEFT", 2, 0)
			if icon.SetTexCoord then icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
			cell.icon = icon
		end
		if not col.isAction then
			local fs = H.makeFS(cell, 11, (col.key == "name" or col.key == "label") and "semibold" or "regular", col.align or "LEFT")
			local lPad = col.icon and 19 or 3
			local rPad = -3
			fs:SetHeight(rowH)
			if fs.SetNonSpaceWrap then fs:SetNonSpaceWrap(false) end
			if fs.SetMaxLines then fs:SetMaxLines(1) end
			fs:SetPoint("LEFT", cell, "LEFT", lPad, 0)
			fs:SetPoint("RIGHT", cell, "RIGHT", rPad, 0)
			cell.fs = fs
		end
		r.cells[i] = cell
		r.cellsByKey[col.key] = cell
	end
end

function H.positionRowCells(r, tbl)
	if not (r and r.cells and tbl and tbl.columns) then return end
	local rowH = tbl.rowHeight or C.ROW_H
	for i = 1, #tbl.columns do
		local cell = r.cells[i]
		local col = tbl.columns[i]
		if cell and col then
			cell:ClearAllPoints()
			cell:SetPoint("LEFT", r, "LEFT", (tbl.colX and tbl.colX[i]) or 4, 0)
			cell:SetSize(col.width or 60, rowH)
		end
	end
	r._layoutEpoch = tbl._layoutEpoch
end

function H.layoutOppActionCell(cell, colW)
	if not (cell and cell.buyBtn) then return end
	local w = max(92, floor(H.safeNum(colW, 140) or 140))
	local gap = 2
	local avail = w - gap * 3 - 2
	local buyW = max(24, floor(avail * 0.26))
	local testW = max(24, floor(avail * 0.25))
	local armW = max(22, floor(avail * 0.23))
	local deepW = max(22, avail - buyW - testW - armW)
	cell.buyBtn:SetSize(buyW, 18)
	cell.testBtn:SetSize(testW, 18)
	cell.armoryBtn:SetSize(armW, 18)
	cell.deepBtn:SetSize(deepW, 18)
	cell.buyBtn:ClearAllPoints()
	cell.buyBtn:SetPoint("LEFT", cell, "LEFT", 1, 0)
	cell.testBtn:ClearAllPoints()
	cell.testBtn:SetPoint("LEFT", cell.buyBtn, "RIGHT", gap, 0)
	cell.armoryBtn:ClearAllPoints()
	cell.armoryBtn:SetPoint("LEFT", cell.testBtn, "RIGHT", gap, 0)
	cell.deepBtn:ClearAllPoints()
	cell.deepBtn:SetPoint("LEFT", cell.armoryBtn, "RIGHT", gap, 0)
end

function H.layoutTestActionCell(cell, colW)
	if not (cell and cell.soldBtn) then return end
	local w = max(112, floor(H.safeNum(colW, 160) or 160))
	local gap = 2
	local avail = w - gap * 3 - 2
	local soldW = max(26, floor(avail * 0.23))
	local relW = max(32, floor(avail * 0.29))
	local stopW = max(24, floor(avail * 0.22))
	local remW = max(28, avail - soldW - relW - stopW)
	cell.soldBtn:SetSize(soldW, 18)
	cell.relistBtn:SetSize(relW, 18)
	cell.stopBtn:SetSize(stopW, 18)
	cell.removeBtn:SetSize(remW, 18)
	cell.soldBtn:ClearAllPoints()
	cell.soldBtn:SetPoint("LEFT", cell, "LEFT", 1, 0)
	cell.relistBtn:ClearAllPoints()
	cell.relistBtn:SetPoint("LEFT", cell.soldBtn, "RIGHT", gap, 0)
	cell.stopBtn:ClearAllPoints()
	cell.stopBtn:SetPoint("LEFT", cell.relistBtn, "RIGHT", gap, 0)
	cell.removeBtn:ClearAllPoints()
	cell.removeBtn:SetPoint("LEFT", cell.stopBtn, "RIGHT", gap, 0)
end

function H.bindOverviewRow(r, data, tbl)
	if not r then return end
	local t = tbl or S.tables.overview
	if not r._efInit then
		r._efInit = true
		H.prepareRowBase(r, t and t.columns or C.OVERVIEW_COLS, (t and t.rowHeight) or C.ROW_H)
		r:RegisterForClicks("LeftButtonUp")
		r:SetScript("OnClick", function(self)
			if self.data then
				EFUI.DrilldownFromOverview(self.data)
			end
		end)
		r:SetScript("OnEnter", function(self)
			if self.data then H.showOverviewTooltip(self, self.data) end
		end)
		r:SetScript("OnLeave", H.hideTooltip)
	end
	r.data = data
	if t and r._layoutEpoch ~= t._layoutEpoch then
		H.positionRowCells(r, t)
	end
	if not data then return end

	local pal = H.getPalette()
	local isLight = (pal and pal.mode == "light")
	local mutedHex = (pal and pal.hexMuted) or (isLight and "5e626a" or "98989d")
	local okHex = (pal and pal.hexPositive) or (isLight and "007a2b" or "30d158")
	local warnHex = (pal and (pal.hexWarning or pal.hexOrange)) or (isLight and "9e4b00" or "ff9230")
	local badHex = (pal and pal.hexDanger) or (isLight and "b8141a" or "ff6165")
	local blueHex = (pal and pal.hexBlue) or (isLight and "0052b0" or "5ac8fa")
	local dash = "|cff" .. mutedHex .. "-|r"

	local c = r.cellsByKey
	if c.label and c.label.fs then
		H.setTextColor(c.label.fs, pal.text)
		c.label.fs:SetText(tostring(data.label or "-"))
	end
	if c.activeVariants and c.activeVariants.fs then
		H.setTextColor(c.activeVariants.fs, pal.textSecondary or pal.text)
		c.activeVariants.fs:SetText(tostring(data.activeVariants or 0))
	end
	if c.medianAsk and c.medianAsk.fs then
		H.setTextColor(c.medianAsk.fs, pal.text)
		c.medianAsk.fs:SetText(data.medianAsk and H.formatMoney(data.medianAsk) or dash)
	end
	if c.avgSellCopper and c.avgSellCopper.fs then
		H.setTextColor(c.avgSellCopper.fs, pal.text)
		c.avgSellCopper.fs:SetText(data.avgSellCopper and H.formatMoney(data.avgSellCopper) or dash)
	end
	if c.suffixPremium and c.suffixPremium.fs then
		H.setTextColor(c.suffixPremium.fs, pal.text)
		if data.suffixPremium ~= nil then
			local multHex = (data.suffixPremium >= 1.5) and okHex or ((data.suffixPremium < 0.85) and warnHex or blueHex)
			c.suffixPremium.fs:SetText(format("|cff%s%.2fx|r", multHex, data.suffixPremium))
		else
			c.suffixPremium.fs:SetText(dash)
		end
	end
	if c.trapSharePct and c.trapSharePct.fs then
		H.setTextColor(c.trapSharePct.fs, pal.text)
		local tp = H.safeNum(data.trapSharePct, 0) or 0
		local tHex = (tp <= 15) and okHex or ((tp <= 40) and warnHex or badHex)
		c.trapSharePct.fs:SetText(format("|cff%s%.0f%%|r", tHex, tp))
	end
	if c.readyFlips and c.readyFlips.fs then
		H.setTextColor(c.readyFlips.fs, pal.text)
		local rf = data.readyFlips or 0
		c.readyFlips.fs:SetText((rf > 0) and format("|cff%s%d|r", okHex, rf) or ("|cff" .. mutedHex .. "0|r"))
	end
	if c.goldPotential and c.goldPotential.fs then
		H.setTextColor(c.goldPotential.fs, pal.text)
		local gp = data.goldPotential or 0
		c.goldPotential.fs:SetText((gp > 0) and H.formatMoney(gp) or dash)
	end
end

function H.getColByKey(tbl, key)
	if not tbl then return nil end
	if type(tbl.colByKey) == "table" and tbl.colByKey[key] then
		return tbl.colByKey[key]
	end
	if type(tbl.columns) == "table" then
		local map = {}
		for i = 1, #tbl.columns do
			local c = tbl.columns[i]
			if c and c.key then map[c.key] = c end
		end
		tbl.colByKey = map
		return map[key]
	end
	return nil
end

function H.syncOppHeaders()
	local tbl = S.tables.opportunities
	if not (tbl and tbl.columns) then return end
	local sweepOn = (S.filters.sweepMode == true)
	local cBuy = H.getColByKey(tbl, "buyCopper")
	local cTgt = H.getColByKey(tbl, "targetEvalPrice")
	local cNet = H.getColByKey(tbl, "netProfit")
	if cBuy then cBuy.label = sweepOn and "Tot Buy" or "Min Ask" end
	if cTgt then cTgt.label = sweepOn and "Tot Sell" or "Target" end
	if cNet then cNet.label = sweepOn and "Sweep Net" or "Net" end
	if type(tbl.updateHeaders) == "function" then
		pcall(tbl.updateHeaders)
	end
end

function B.openOppRowMenu(anchor, row)
	if type(row) ~= "table" then return false end
	local opts = {
		{ key = "deep",  label = "Open Deep Analysis" },
		{ key = "good",  label = "+Good List" },
		{ key = "bad",   label = "Ban (Bad List)" },
		{ key = "clear", label = "Clear List Override" },
	}
	if row.isUndercut == true then
		opts[#opts + 1] = { key = "cancel", label = "Jump to MM Cancel" }
	end
	B.openDropdown(anchor, opts, row.listOverride, function(choice)
		if choice == "deep" then
			H.openDeepAnalysisForRow(row)
		elseif choice == "good" then
			EFUI.SetRowListStatus(row, "good")
		elseif choice == "bad" then
			EFUI.SetRowListStatus(row, "bad")
		elseif choice == "clear" then
			if row.listOverride ~= nil then
				EFUI.SetRowListStatus(row, nil)
			elseif row.listStatus == "bad" then
				EFUI.SetRowListStatus(row, "unbanned")
			else
				EFUI.SetRowListStatus(row, nil)
			end
		elseif choice == "cancel" then
			EFUI.JumpToMMCancel()
		end
	end, 185)
	return true
end

function H.bindOppRow(r, data, tbl)
	if not r then return end
	local t = tbl or S.tables.opportunities
	if not r._efInit then
		r._efInit = true
		H.prepareRowBase(r, t and t.columns or C.OPP_COLS, (t and t.rowHeight) or C.ROW_H)
		local nameCell = r.cellsByKey.name
		if nameCell then
			local ucBtn = _G.CreateFrame("Button", nil, nameCell)
			ucBtn:SetSize(28, 16)
			ucBtn:SetPoint("RIGHT", nameCell, "RIGHT", -2, 0)
			ucBtn.fs = H.makeFS(ucBtn, 9, "semibold", "RIGHT")
			ucBtn.fs:SetAllPoints()
			ucBtn.fs:SetText("[UC]")
			ucBtn._ownerRow = r
			ucBtn:RegisterForClicks("LeftButtonUp")
			ucBtn:SetScript("OnClick", function()
				EFUI.JumpToMMCancel()
			end)
			ucBtn:SetScript("OnEnter", function(self)
				local owner = self._ownerRow
				if owner and owner.data then
					H.showOpportunityTooltip(self, owner.data)
				end
			end)
			ucBtn:SetScript("OnLeave", H.hideTooltip)
			ucBtn:Hide()
			nameCell.ucBtn = ucBtn
		end
		local actCell = r.cellsByKey.actions
		if actCell then
			actCell.buyBtn = H.makeBtn(actCell, "Buy", 34, 18, "primary", function(self)
				local row = self._ownerRow
				if row and row.data then EFUI.TriggerVerifyBuy(row.data) end
			end, { pill = true, fontSize = 9 })
			actCell.buyBtn._ownerRow = r
			H.attachTooltip(actCell.buyBtn, "Verify / Buy", "Synchronous click-only AH lookup via MM Buy or standard AH Buy tab. Never auto-buys.", "ANCHOR_TOP")

			actCell.testBtn = H.makeBtn(actCell, "Test", 34, 18, "secondary", function(self)
				local row = self._ownerRow
				if row and row.data then H.openTestPopover(row.data) end
			end, { pill = true, fontSize = 9 })
			actCell.testBtn._ownerRow = r
			H.attachTooltip(actCell.testBtn, "Start Market Test", "Track buy cost, target sell price, and stop-loss deposit budget in Market Tests.", "ANCHOR_TOP")

			actCell.armoryBtn = H.makeBtn(actCell, "Arm", 30, 18, "secondary", function(self)
				local row = self._ownerRow
				if row and row.data then H.openArmoryForRow(row.data) end
			end, { pill = true, fontSize = 9 })
			actCell.armoryBtn._ownerRow = r
			H.attachTooltip(actCell.armoryBtn, "Open in Armory", "Inspect this base item in Armory.", "ANCHOR_TOP")

			actCell.deepBtn = H.makeBtn(actCell, "Deep", 34, 18, "secondary", function(self)
				local row = self._ownerRow
				if row and row.data then H.openDeepAnalysisForRow(row.data) end
			end, { pill = true, fontSize = 9 })
			actCell.deepBtn._ownerRow = r
			H.attachTooltip(actCell.deepBtn, "Deep Analysis", "Open Deep Analysis price and demand history (/mm deep).", "ANCHOR_TOP")
		end
		r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		r:SetScript("OnClick", function(self, button)
			if not self.data then return end
			if H.isShiftDown() then
				H.tryLinkRowToChat(self.data)
			elseif button == "RightButton" then
				B.openOppRowMenu(self, self.data)
			elseif H.isAltOrCtrlDown() then
				H.openDeepAnalysisForRow(self.data)
			end
		end)
		r:SetScript("OnEnter", function(self)
			if self.data then H.showOpportunityTooltip(self, self.data) end
		end)
		r:SetScript("OnLeave", H.hideTooltip)
	end
	r.data = data
	if t and r._layoutEpoch ~= t._layoutEpoch then
		H.positionRowCells(r, t)
	end
	local actCol = H.getColByKey(t, "actions")
	local actColW = (actCol and actCol.width) or 140
	if r.cellsByKey.actions and r._lastActW ~= actColW then
		r._lastActW = actColW
		H.layoutOppActionCell(r.cellsByKey.actions, actColW)
	end
	if not data then return end

	local pal = H.getPalette()
	local isLight = (pal and pal.mode == "light")
	local mutedHex = (pal and pal.hexMuted) or (isLight and "5e626a" or "98989d")
	local okHex = (pal and pal.hexPositive) or (isLight and "007a2b" or "30d158")
	local warnHex = (pal and (pal.hexWarning or pal.hexOrange)) or (isLight and "9e4b00" or "ff9230")
	local badHex = (pal and pal.hexDanger) or (isLight and "b8141a" or "ff6165")
	local blueHex = (pal and pal.hexBlue) or (isLight and "0052b0" or "5ac8fa")
	local dash = "|cff" .. mutedHex .. "-|r"
	local sweepOn = (S.filters.sweepMode == true)

	local c = r.cellsByKey
	if c.name then
		if c.name.icon then
			local tex = data.icon
			if (not tex or tex == 0) and (H.safeNum(data.itemID, 0) or 0) > 0 then
				local id = floor(data.itemID)
				if _G.C_Item and type(_G.C_Item.GetItemIconByID) == "function" then
					local okI, resI = pcall(_G.C_Item.GetItemIconByID, id)
					if okI and H.readable(resI) and resI and resI ~= 0 then tex = resI end
				elseif type(_G.GetItemIcon) == "function" then
					local okI, resI = pcall(_G.GetItemIcon, id)
					if okI and H.readable(resI) and resI and resI ~= 0 then tex = resI end
				end
				if tex and tex ~= 0 then data.icon = tex end
			end
			c.name.icon:SetTexture((tex and tex ~= 0) and tex or ns.QUESTION_ICON or "Interface\\Icons\\INV_Misc_QuestionMark")
			c.name.icon:Show()
		end
		if c.name.ucBtn then
			local showUC = (data.isUndercut == true)
			c.name.ucBtn:SetShown(showUC)
			if showUC and c.name.ucBtn.fs then
				H.setTextColor(c.name.ucBtn.fs, pal.accentRed or { 1.0, 0.38, 0.40, 1 })
				c.name.ucBtn.fs:SetText("|cff" .. badHex .. "[UC]|r")
			end
			if c.name.fs then
				c.name.fs:ClearAllPoints()
				c.name.fs:SetPoint("LEFT", c.name, "LEFT", 19, 0)
				c.name.fs:SetPoint("RIGHT", c.name, "RIGHT", showUC and -32 or -3, 0)
			end
		end
		if c.name.fs then
			H.setTextColor(c.name.fs, pal.text)
			local qHex = H.qualityHex(data.quality, pal)
			local tags = ""
			if data.listStatus == "good" then
				tags = tags .. " |cff" .. okHex .. "[+]|r"
			elseif data.listStatus == "bad" then
				tags = tags .. " |cff" .. badHex .. "[!]|r"
			end
			if data.depositUnknown then
				tags = tags .. " |cff" .. warnHex .. "[DEP?]|r"
			elseif data.isDepositTrap then
				tags = tags .. " |cff" .. badHex .. "[TRAP]|r"
			end
			if data.isCompCapped then
				tags = tags .. " |cff" .. blueHex .. "[C]|r"
			end
			if data.isCraftedGlut then
				tags = tags .. " |cff" .. mutedHex .. "[G]|r"
			end
			if data.singleSellerAsk then
				tags = tags .. " |cff" .. warnHex .. "[1-S]|r"
			end
			if data.wallClamped then
				tags = tags .. " |cff" .. warnHex .. "[WALL]|r"
			end
			c.name.fs:SetText("|cff" .. qHex .. tostring(data.name or "-") .. "|r" .. tags)
		end
	end
	if c.effLv and c.effLv.fs then
		H.setTextColor(c.effLv.fs, pal.textSecondary or pal.text)
		c.effLv.fs:SetText(tostring(data.effLv or "-"))
	end
	if c.catLabel and c.catLabel.fs then
		H.setTextColor(c.catLabel.fs, pal.textSecondary or pal.text)
		c.catLabel.fs:SetText(tostring(data.catLabel or "-"))
	end
	if c.liveCount and c.liveCount.fs then
		if sweepOn then
			if data.sweepExact == true then
				local sq = floor(H.safeNum(data.sweepQty, 0) or 0)
				if sq >= 2 then
					H.setTextColor(c.liveCount.fs, pal.text)
					c.liveCount.fs:SetText(format("|cff%s%dx|r", okHex, sq))
				else
					H.setTextColor(c.liveCount.fs, pal.textSecondary or pal.text)
					c.liveCount.fs:SetText(format("%dx", sq))
				end
			else
				H.setTextColor(c.liveCount.fs, pal.text)
				c.liveCount.fs:SetText("|cff" .. mutedHex .. "~1|r")
			end
		else
			local cnt = floor(H.safeNum(data.liveCount, 1) or 1)
			if data.sweepExact == true and (H.safeNum(data.sweepQty, 0) or 0) >= 2 then
				H.setTextColor(c.liveCount.fs, pal.text)
				c.liveCount.fs:SetText(format("|cff%s%d|r", okHex, cnt))
			else
				H.setTextColor(c.liveCount.fs, pal.textSecondary or pal.text)
				c.liveCount.fs:SetText(tostring(cnt))
			end
		end
	end
	if c.buyCopper and c.buyCopper.fs then
		H.setTextColor(c.buyCopper.fs, pal.text)
		local buyVal = sweepOn and (data.totalBuyCopper or data.buyCopper) or data.buyCopper
		c.buyCopper.fs:SetText(H.formatMoney(buyVal))
	end
	if c.targetEvalPrice and c.targetEvalPrice.fs then
		H.setTextColor(c.targetEvalPrice.fs, pal.text)
		local tier = data.priceTier or 4
		local tHex = H.tierHex(tier, pal)
		local badge = format("|cff%sT%d|r ", tHex, tier)
		local tgtVal
		if sweepOn then
			tgtVal = data.totalSellCopper
		end
		if tgtVal == nil then
			tgtVal = data.targetEvalPrice
		end
		if tgtVal == nil or tgtVal == 0 then
			tgtVal = data.avgSellCopper or data.testTargetCopper
		end
		if tgtVal ~= nil and tgtVal > 0 then
			c.targetEvalPrice.fs:SetText(badge .. H.formatMoney(tgtVal))
		else
			c.targetEvalPrice.fs:SetText(badge .. dash)
		end
	end
	if c.demandScore and c.demandScore.fs then
		H.setTextColor(c.demandScore.fs, pal.text)
		local ds = H.safeNum(data.demandScore, 0) or 0
		local dHex = (ds >= 70) and okHex or ((ds >= 45) and blueHex or mutedHex)
		c.demandScore.fs:SetText(format("|cff%s%d|r", dHex, floor(ds + 0.5)))
	end
	if c.empScore and c.empScore.fs then
		H.setTextColor(c.empScore.fs, pal.text)
		local es = H.safeNum(data.empScore, nil)
		if es ~= nil then
			local ei = floor(es + 0.5)
			local sHex = (ei >= 7) and okHex or ((ei <= 3) and badHex or ((ei >= 5) and blueHex or warnHex))
			local prefix = (data.empScoreSource == "cohort") and "~" or ""
			c.empScore.fs:SetText(format("|cff%s%s%d/10|r", sHex, prefix, ei))
		else
			c.empScore.fs:SetText(dash)
		end
	end
	if c.dmr and c.dmr.fs then
		H.setTextColor(c.dmr.fs, pal.text)
		if data.depositUnknown then
			c.dmr.fs:SetText("|cff" .. warnHex .. "?|r")
		elseif data.dmr == nil then
			c.dmr.fs:SetText(dash)
		else
			local pct = data.dmr * 100
			local dHex = (data.isDepositTrap == true) and badHex
				or ((data.dmr <= 0.15) and okHex or ((data.dmr <= 0.35) and warnHex or badHex))
			if pct > 99 then
				c.dmr.fs:SetText("|cff" .. badHex .. ">99%|r")
			else
				c.dmr.fs:SetText(format("|cff%s%.0f%%|r", dHex, pct))
			end
		end
	end
	if c.netProfit and c.netProfit.fs then
		H.setTextColor(c.netProfit.fs, pal.text)
		local netVal = sweepOn and (data.sweepNetProfit ~= nil and data.sweepNetProfit or data.netProfit) or data.netProfit
		if data.depositUnknown or netVal == nil then
			c.netProfit.fs:SetText("|cff" .. warnHex .. "?|r")
		else
			c.netProfit.fs:SetText(H.formatMoney(netVal, true))
		end
	end
	if c.actions and c.actions.buyBtn then
		local isSwpBtn = sweepOn and ((H.safeNum(data.sweepQty, 0) or 0) >= 2)
		H.setBtnText(c.actions.buyBtn, isSwpBtn and "Swp" or "Buy")
	end
end

function H.bindTestRow(r, data, tbl)
	if not r then return end
	local t = tbl or S.tables.tests
	if not r._efInit then
		r._efInit = true
		H.prepareRowBase(r, t and t.columns or C.TESTS_COLS, (t and t.rowHeight) or C.ROW_H)
		local actCell = r.cellsByKey.actions
		if actCell then
			actCell.soldBtn = H.makeBtn(actCell, "Sold", 36, 18, "primary", function(self)
				local row = self._ownerRow
				if row and row.data then H.openSoldPopover(row.data) end
			end, { pill = true, fontSize = 9 })
			actCell.soldBtn._ownerRow = r
			H.attachTooltip(actCell.soldBtn, "Mark Sold", "Record sale price and settle net realized profit/loss.", "ANCHOR_TOP")

			actCell.relistBtn = H.makeBtn(actCell, "+Relist", 46, 18, "secondary", function(self)
				local row = self._ownerRow
				if row and row.data then H.recordManualRelist(row.data) end
			end, { pill = true, fontSize = 9 })
			actCell.relistBtn._ownerRow = r
			H.attachTooltip(actCell.relistBtn, "+Relist", "Log one manual relist and add per-relist deposit to spend.", "ANCHOR_TOP")

			actCell.stopBtn = H.makeBtn(actCell, "Stop", 34, 18, "secondary", function(self)
				local row = self._ownerRow
				if row and row.data then H.stopTestRow(row.data) end
			end, { pill = true, fontSize = 9 })
			actCell.stopBtn._ownerRow = r
			H.attachTooltip(actCell.stopBtn, "Stop Test", "Mark this Market Test as Stopped.", "ANCHOR_TOP")

			actCell.removeBtn = H.makeBtn(actCell, "Remove", 42, 18, "secondary", function(self)
				local row = self._ownerRow
				if row and row.data then H.removeTestRow(row.data) end
			end, { pill = true, fontSize = 9 })
			actCell.removeBtn._ownerRow = r
			H.attachTooltip(actCell.removeBtn, "Remove", "Delete this Market Test record permanently.", "ANCHOR_TOP")
		end
		r:RegisterForClicks("LeftButtonUp")
		r:SetScript("OnEnter", function(self)
			if self.data then H.showTestTooltip(self, self.data) end
		end)
		r:SetScript("OnLeave", H.hideTooltip)
	end
	r.data = data
	if t and r._layoutEpoch ~= t._layoutEpoch then
		H.positionRowCells(r, t)
	end
	local actCol = H.getColByKey(t, "actions")
	local actColW = (actCol and actCol.width) or 160
	if r.cellsByKey.actions and r._lastActW ~= actColW then
		r._lastActW = actColW
		H.layoutTestActionCell(r.cellsByKey.actions, actColW)
	end
	if not data then return end

	local pal = H.getPalette()
	local isLight = (pal and pal.mode == "light")
	local mutedHex = (pal and pal.hexMuted) or (isLight and "5e626a" or "98989d")
	local okHex = (pal and pal.hexPositive) or (isLight and "007a2b" or "30d158")
	local warnHex = (pal and (pal.hexWarning or pal.hexOrange)) or (isLight and "9e4b00" or "ff9230")
	local badHex = (pal and pal.hexDanger) or (isLight and "b8141a" or "ff6165")
	local blueHex = (pal and pal.hexBlue) or (isLight and "0052b0" or "5ac8fa")
	local dash = "|cff" .. mutedHex .. "-|r"

	local c = r.cellsByKey
	local isActive = (data.status == "active")
	local totalRelists = (H.safeNum(data.relistCount, 0) or 0) + (H.safeNum(data.manualRelists, 0) or 0)
	local maxRel = H.safeNum(data.maxRelists, 0) or 0

	if c.name and c.name.fs then
		H.setTextColor(c.name.fs, pal.text)
		c.name.fs:SetText(tostring(data.name or "-"))
	end
	if c.status and c.status.fs then
		H.setTextColor(c.status.fs, pal.text)
		if isActive and data.stopLossHit then
			c.status.fs:SetText("|cff" .. badHex .. "STOP-LOSS|r")
		elseif isActive then
			c.status.fs:SetText("|cff" .. blueHex .. "Active|r")
		elseif data.status == "sold" then
			c.status.fs:SetText("|cff" .. okHex .. "Sold|r")
		else
			c.status.fs:SetText("|cff" .. mutedHex .. "Stopped|r")
		end
	end
	if c.buyCopper and c.buyCopper.fs then
		H.setTextColor(c.buyCopper.fs, pal.text)
		c.buyCopper.fs:SetText(H.formatMoney(data.buyCopper))
	end
	if c.targetCopper and c.targetCopper.fs then
		H.setTextColor(c.targetCopper.fs, pal.text)
		c.targetCopper.fs:SetText(H.formatMoney(data.targetCopper))
	end
	if c.relistsText and c.relistsText.fs then
		H.setTextColor(c.relistsText.fs, pal.text)
		local rHex = (data.stopLossHit or totalRelists >= maxRel) and badHex or ((totalRelists > 0) and warnHex or mutedHex)
		c.relistsText.fs:SetText(format("|cff%s%d / %d|r", rHex, totalRelists, maxRel))
	end
	if c.depositText and c.depositText.fs then
		H.setTextColor(c.depositText.fs, pal.text)
		c.depositText.fs:SetText(format("%s / %s", H.formatMoney(data.depositSpent or 0), H.formatMoney(data.depositBudget or 0)))
	end
	if c.netRealized and c.netRealized.fs then
		H.setTextColor(c.netRealized.fs, pal.text)
		if data.status == "sold" and data.netRealized ~= nil then
			c.netRealized.fs:SetText(H.formatMoney(data.netRealized, true))
		else
			c.netRealized.fs:SetText(dash)
		end
	end
	if c.actions then
		if c.actions.soldBtn then c.actions.soldBtn:SetShown(isActive) end
		if c.actions.relistBtn then c.actions.relistBtn:SetShown(isActive) end
		if c.actions.stopBtn then c.actions.stopBtn:SetShown(isActive) end
		if c.actions.removeBtn then c.actions.removeBtn:Show() end
	end
end

---------------------------------------------------------------------------------------------------
-- Table Factory Wrapper & Responsive Layout (ctx.createSortableTable + Fallback)
---------------------------------------------------------------------------------------------------

function H.copyColumns(cols)
	local out = {}
	for i = 1, #cols do
		local src = cols[i]
		local dst = {}
		for k, v in pairs(src) do dst[k] = v end
		dst._baseMinW = dst.minWidth or dst.width
		out[i] = dst
	end
	return out
end

function B.createTable(parent, topOffset, subKey, tabKey, rawCols, bindFn, emptyText)
	local cols = H.copyColumns(rawCols)
	H.syncHostSortForTable(subKey, tabKey)

	local createTbl = (S.host and S.host.createSortableTable) or (ns.app and ns.app.ui and ns.app.ui.createSortableTable)
	local tbl
	if type(createTbl) == "function" then
		tbl = createTbl(parent, topOffset, tabKey, cols, bindFn, 0, {
			preserveCellColors = true,
			preparedCells = true,
			currencySection = C.CURRENCY_SECTION,
			rowHeight = C.ROW_H,
			emptyText = emptyText,
		})
	else
		local headerBar = _G.CreateFrame("Frame", nil, parent)
		headerBar:SetPoint("TOPLEFT", 6, topOffset)
		headerBar:SetPoint("TOPRIGHT", -18, topOffset)
		headerBar:SetHeight(26)
		local inset = _G.CreateFrame("Frame", nil, parent)
		inset:SetPoint("TOPLEFT", 0, topOffset - 27)
		inset:SetPoint("BOTTOMRIGHT", 0, 0)
		local scrollBox = _G.CreateFrame("Frame", nil, inset)
		scrollBox:SetPoint("TOPLEFT", inset, "TOPLEFT", 6, -5)
		scrollBox:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -18, 5)
		if scrollBox.SetClipsChildren then scrollBox:SetClipsChildren(true) end
		scrollBox._frames = {}
		function scrollBox:ForEachFrame(fn)
			for _, fr in ipairs(self._frames) do
				if H.shown(fr) then fn(fr) end
			end
		end
		local emptyFs = H.makeFS(scrollBox, 11, "regular", "CENTER")
		emptyFs:SetPoint("CENTER", scrollBox, "CENTER", 0, 0)
		emptyFs:SetText(emptyText or "")
		emptyFs:Hide()
		tbl = {
			columns = cols,
			colX = {},
			headerBtns = {},
			headerBtnsByKey = {},
			headerBar = headerBar,
			inset = inset,
			scrollBox = scrollBox,
			emptyFs = emptyFs,
			rowHeight = C.ROW_H,
			proportional = true,
			currencySection = C.CURRENCY_SECTION,
			tabKey = tabKey,
		}
		local x = 4
		for i = 1, #cols do
			local col = cols[i]
			tbl.colX[i] = x
			x = x + col.width + C.COL_GAP
			local btn = _G.CreateFrame("Button", nil, headerBar)
			btn:SetSize(col.width, 24)
			btn:SetPoint("LEFT", headerBar, "LEFT", tbl.colX[i], 1)
			btn.fs = H.makeFS(btn, 11, "regular", col.align or "LEFT")
			btn.fs:SetAllPoints()
			btn.fs:SetText(col.label)
			tbl.headerBtns[i] = btn
			tbl.headerBtnsByKey[col.key] = btn
		end
		function tbl.setTopOffset(newTop)
			if type(newTop) ~= "number" then return end
			headerBar:ClearAllPoints()
			headerBar:SetPoint("TOPLEFT", 6, newTop)
			headerBar:SetPoint("TOPRIGHT", -18, newTop)
			inset:ClearAllPoints()
			inset:SetPoint("TOPLEFT", 0, newTop - 27)
			inset:SetPoint("BOTTOMRIGHT", 0, 0)
		end
		function tbl.updateHeaders()
			local st = S.sortByView[subKey]
			local pal = H.getPalette()
			for i = 1, #tbl.columns do
				local col = tbl.columns[i]
				local btn = tbl.headerBtns[i]
				if btn and btn.fs then
					if st and col.key == st.col and not col.noSort then
						btn.fs:SetText(col.label .. (st.asc and " ^" or " v"))
						H.setTextColor(btn.fs, pal.text)
					else
						btn.fs:SetText(col.label)
						H.setTextColor(btn.fs, pal.textMuted or pal.textSecondary)
					end
				end
			end
		end
		function tbl.setRows(list)
			list = list or {}
			tbl._cachedRows = list
			if tbl.emptyFs then tbl.emptyFs:SetShown(#list == 0) end
			for idx = 1, max(#scrollBox._frames, #list) do
				local rowData = list[idx]
				local fr = scrollBox._frames[idx]
				if rowData then
					if not fr then
						fr = _G.CreateFrame("Button", nil, scrollBox)
						fr:SetSize(820, tbl.rowHeight)
						fr:SetPoint("TOPLEFT", scrollBox, "TOPLEFT", 0, -(idx - 1) * tbl.rowHeight)
						scrollBox._frames[idx] = fr
					end
					fr:Show()
					bindFn(fr, rowData, tbl)
				elseif fr then
					fr.data = nil
					fr:Hide()
				end
			end
		end
	end

	tbl.currencySection = C.CURRENCY_SECTION
	tbl.proportional = true
	tbl._efSubKey = subKey
	tbl._efTabKey = tabKey
	tbl._defaultEmptyText = emptyText
	tbl.colByKey = {}
	for i = 1, #(tbl.columns or {}) do
		local c = tbl.columns[i]
		if c and c.key then
			tbl.colByKey[c.key] = c
		end
	end

	-- Wire custom per-sub-view sort click & header tooltips
	for i = 1, #(tbl.columns or {}) do
		local col = tbl.columns[i]
		local hbtn = tbl.headerBtns and tbl.headerBtns[i]
		if hbtn and hbtn.SetScript then
			if not col.noSort then
				hbtn:SetScript("OnClick", function()
					local st = S.sortByView[subKey]
					if st.col == col.key then
						st.asc = not st.asc
					else
						st.col = col.key
						st.asc = (col.defaultAsc == true)
					end
					H.syncHostSortForTable(subKey, tabKey)
					H.savePrefs()
					if type(tbl.updateHeaders) == "function" then pcall(tbl.updateHeaders) end
					H.renderActiveSubView()
				end)
			else
				hbtn:SetScript("OnClick", nil)
			end
		end
	end

	if type(tbl.updateHeaders) == "function" then
		pcall(tbl.updateHeaders)
	end
	return tbl
end

function H.layoutOneTable(tbl, availW, deferScrollRefresh)
	if not (tbl and tbl.columns) then return end
	local cols = tbl.columns
	local w = max(360, floor(H.safeNum(availW, S.lastWidth) or 920))
	local tblW = max(320, w - 24)
	if tbl.scrollBox and type(tbl.scrollBox.GetWidth) == "function" then
		local sbW = H.safeNum(tbl.scrollBox:GetWidth(), 0) or 0
		if sbW >= 320 then tblW = min(tblW, floor(sbW)) end
	end

	local minSum = 4
	for i = 1, #cols do
		local col = cols[i]
		if not col._baseMinW then col._baseMinW = col.minWidth or col.width end
		col.minWidth = col._baseMinW
		minSum = minSum + col.minWidth + C.COL_GAP
	end
	if tblW < minSum and #cols > 0 then
		local gapBudget = 4 + #cols * C.COL_GAP
		local usable = max(#cols * 16, tblW - gapBudget)
		local curSum = 0
		for i = 1, #cols do curSum = curSum + cols[i].minWidth end
		local scale = usable / max(1, curSum)
		for i = 1, #cols do
			local floorW = cols[i].isAction and 96 or ((cols[i].key == "name" or cols[i].key == "label") and 88 or 24)
			cols[i].minWidth = max(floorW, floor(cols[i].minWidth * scale))
		end
	end

	if ns.Window and type(ns.Window.LayoutTable) == "function" then
		tbl._layoutDirty = true
		ns.Window.LayoutTable(tbl, tblW, 1, deferScrollRefresh == true)
	else
		local x = 4
		for i = 1, #cols do
			tbl.colX[i] = x
			cols[i].width = cols[i].minWidth
			local hbtn = tbl.headerBtns and tbl.headerBtns[i]
			if hbtn then
				hbtn:ClearAllPoints()
				hbtn:SetPoint("LEFT", tbl.headerBar, "LEFT", x, 1)
				hbtn:SetWidth(cols[i].width)
			end
			x = x + cols[i].width + C.COL_GAP
		end
		tbl._layoutEpoch = (tbl._layoutEpoch or 0) + 1
		if tbl.scrollBox and type(tbl.scrollBox.ForEachFrame) == "function" then
			tbl.scrollBox:ForEachFrame(function(r)
				H.positionRowCells(r, tbl)
			end)
		end
	end

	-- Re-layout action button strips when action column width changes
	if tbl.scrollBox and type(tbl.scrollBox.ForEachFrame) == "function" then
		if tbl._efSubKey == "opportunities" then
			local actCol = H.getColByKey(tbl, "actions")
			local actW = (actCol and actCol.width) or 140
			tbl.scrollBox:ForEachFrame(function(r)
				if r.cellsByKey and r.cellsByKey.actions then
					r._lastActW = actW
					H.layoutOppActionCell(r.cellsByKey.actions, actW)
				end
			end)
		elseif tbl._efSubKey == "tests" then
			local actCol = H.getColByKey(tbl, "actions")
			local actW = (actCol and actCol.width) or 160
			tbl.scrollBox:ForEachFrame(function(r)
				if r.cellsByKey and r.cellsByKey.actions then
					r._lastActW = actW
					H.layoutTestActionCell(r.cellsByKey.actions, actW)
				end
			end)
		end
	end
end

---------------------------------------------------------------------------------------------------
-- Market Test Row Actions & Combat-Safe Popovers (Test Creation & Sold Settlement)
---------------------------------------------------------------------------------------------------

function H.recordManualRelist(testRec)
	if type(testRec) ~= "table" or not testRec.id then return end
	local eng = H.getEngine()
	if not (eng and type(eng.RecordRelist) == "function") then return end
	local econ = H.resolveEconKey()
	local updated = eng.RecordRelist(econ, testRec.id)
	if updated then
		local tot = (updated.relistCount or 0) + (updated.manualRelists or 0)
		if updated.stopLossHit then
			H.showToast(format("Relist #%d logged for %s (STOP-LOSS reached!).", tot, tostring(updated.name)), "warning")
		else
			H.showToast(format("Relist #%d logged for %s.", tot, tostring(updated.name)), "info")
		end
		S.dataset = nil
		H.refreshDataAndRender()
	end
end

function H.stopTestRow(testRec)
	if type(testRec) ~= "table" or not testRec.id then return end
	local eng = H.getEngine()
	if not (eng and type(eng.StopTest) == "function") then return end
	local econ = H.resolveEconKey()
	local updated = eng.StopTest(econ, testRec.id, "manual")
	if updated then
		H.showToast("Stopped Market Test: " .. tostring(updated.name), "info")
		S.dataset = nil
		H.refreshDataAndRender()
	end
end

function H.removeTestRow(testRec)
	if type(testRec) ~= "table" or not testRec.id then return end
	local eng = H.getEngine()
	if not (eng and type(eng.DeleteTest) == "function") then return end
	local econ = H.resolveEconKey()
	local ok = eng.DeleteTest(econ, testRec.id)
	if ok then
		H.showToast("Removed Market Test: " .. tostring(testRec.name), "info")
		S.dataset = nil
		H.refreshDataAndRender()
	end
end

function H.makeMoneyEditBox(parent, w, h, defaultText, onCommit, placeholder)
	local T = H.getTheme()
	local eb = _G.CreateFrame("EditBox", nil, parent)
	eb:SetSize(w or 72, h or 22)
	eb:SetAutoFocus(false)
	if eb.SetFontObject then eb:SetFontObject("GameFontHighlightSmall") end
	if eb.SetMaxLetters then eb:SetMaxLetters(20) end
	if eb.SetJustifyH then eb:SetJustifyH("LEFT") end
	if eb.SetTextInsets then eb:SetTextInsets(6, 6, 0, 0) end
	H.applyFont(eb, 11, "regular")
	H.setTextColor(eb, H.getPalette().text)
	if T and type(T.NineApple) == "function" then
		eb._bg = T.NineApple(eb, "glass_r8", "inputBg", "borderStrong", { noSpecular = true, noRegister = true })
	else
		local bg = eb:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		bg:SetColorTexture(0.08, 0.09, 0.11, 0.95)
		eb._fallbackBg = bg
	end
	if type(placeholder) == "string" and placeholder ~= "" then
		local pfs = H.makeFS(eb, 10, "regular", "LEFT")
		pfs:SetPoint("LEFT", eb, "LEFT", 6, 0)
		pfs:SetPoint("RIGHT", eb, "RIGHT", -6, 0)
		pfs:SetText(placeholder)
		eb.placeholderFs = pfs
	end
	eb._isFocused = false
	function eb:UpdatePlaceholder()
		if not self.placeholderFs then return end
		local txt = tostring(self:GetText() or "")
		self.placeholderFs:SetShown(txt == "" and not self._isFocused)
	end
	local origSetText = eb.SetText
	if origSetText then
		function eb:SetText(val)
			origSetText(self, val or "")
			self:UpdatePlaceholder()
		end
	end
	eb._lastCommitted = tostring(defaultText or "")
	eb:SetText(defaultText or "")
	local function commit(self)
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
	eb:SetScript("OnTextChanged", function(self)
		self:UpdatePlaceholder()
	end)
	eb:SetScript("OnEnterPressed", function(self)
		self._isFocused = false
		if self.ClearFocus then self:ClearFocus() end
		self:UpdatePlaceholder()
		commit(self)
	end)
	eb:SetScript("OnEscapePressed", function(self)
		self._isFocused = false
		self:SetText(self._lastCommitted or "")
		if self.ClearFocus then self:ClearFocus() end
		self:UpdatePlaceholder()
	end)
	eb:SetScript("OnEditFocusLost", function(self)
		self._isFocused = false
		self:UpdatePlaceholder()
		commit(self)
	end)
	return eb
end

function H.attachPopoverCombatSafeEsc(pop, onClose)
	local function setKey(self, on)
		if H.combatLocked() then return end
		if self.SetPropagateKeyboardInput then pcall(self.SetPropagateKeyboardInput, self, true) end
		if self.EnableKeyboard then pcall(self.EnableKeyboard, self, on == true) end
	end
	pop:SetScript("OnShow", function(self)
		if self._catcher and self._catcher.Show then self._catcher:Show() end
		setKey(self, true)
	end)
	pop:SetScript("OnHide", function(self)
		if self._catcher and self._catcher.Hide then self._catcher:Hide() end
		setKey(self, false)
	end)
	pop:SetScript("OnKeyDown", function(self, key)
		if H.readable(key) and key == "ESCAPE" then
			if not H.combatLocked() and self.SetPropagateKeyboardInput then
				pcall(self.SetPropagateKeyboardInput, self, false)
			end
			onClose()
			return
		end
		if not H.combatLocked() and self.SetPropagateKeyboardInput then
			pcall(self.SetPropagateKeyboardInput, self, true)
		end
	end)
end

function B.ensureTestPopover()
	local v = S.view
	if not v then return nil end
	if v.testPopover then return v.testPopover end
	local T = H.getTheme()

	local catcherParent = _G.UIParent or v
	local catcher = _G.CreateFrame("Button", nil, catcherParent)
	if catcher.SetAllPoints then catcher:SetAllPoints(catcherParent) end
	if catcher.SetFrameStrata then catcher:SetFrameStrata("DIALOG") end
	if v.GetFrameLevel and catcher.SetFrameLevel then catcher:SetFrameLevel((v:GetFrameLevel() or 2) + 70) end
	catcher:RegisterForClicks("AnyUp")
	catcher:Hide()

	local pop = _G.CreateFrame("Frame", nil, v)
	pop:SetSize(316, 226)
	pop:SetPoint("CENTER", v, "CENTER", 0, 20)
	if pop.SetFrameStrata then pop:SetFrameStrata("DIALOG") end
	if v.GetFrameLevel and pop.SetFrameLevel then pop:SetFrameLevel((v:GetFrameLevel() or 2) + 80) end
	if pop.SetClampedToScreen then pop:SetClampedToScreen(true) end
	pop:EnableMouse(true)
	pop:Hide()
	pop._catcher = catcher

	if T and type(T.NineApple) == "function" then
		pop._bg = T.NineApple(pop, "glass_r12", "toolbarBg", "borderStrong", { noSpecular = true, noRegister = true })
	else
		local bg = pop:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		bg:SetColorTexture(0.12, 0.13, 0.16, 0.98)
		pop._fallbackBg = bg
	end

	catcher:SetScript("OnClick", function()
		if H.isMouseOver(pop) then return end
		pop:Hide()
	end)
	H.attachPopoverCombatSafeEsc(pop, function() pop:Hide() end)

	pop.titleFs = H.makeFS(pop, 12, "semibold", "LEFT")
	pop.titleFs:SetPoint("TOPLEFT", pop, "TOPLEFT", 14, -12)
	pop.titleFs:SetPoint("TOPRIGHT", pop, "TOPRIGHT", -36, -12)
	pop.titleFs:SetText("Start Market Test")

	pop.itemFs = H.makeFS(pop, 11, "regular", "LEFT")
	pop.itemFs:SetPoint("TOPLEFT", pop, "TOPLEFT", 14, -30)
	pop.itemFs:SetPoint("TOPRIGHT", pop, "TOPRIGHT", -14, -30)
	pop.itemFs:SetText("")

	pop.buyLbl = H.makeFS(pop, 10, "regular", "LEFT")
	pop.buyLbl:SetPoint("TOPLEFT", pop, "TOPLEFT", 14, -58)
	pop.buyLbl:SetText("Buy Cost:")
	pop.buyBox = H.makeMoneyEditBox(pop, 120, 22, "", nil, "e.g. 5g 50s")
	pop.buyBox:SetPoint("LEFT", pop, "TOPLEFT", 104, -64)

	pop.targetLbl = H.makeFS(pop, 10, "regular", "LEFT")
	pop.targetLbl:SetPoint("TOPLEFT", pop, "TOPLEFT", 14, -88)
	pop.targetLbl:SetText("Target Sell:")
	pop.targetBox = H.makeMoneyEditBox(pop, 120, 22, "", nil, "e.g. 15g")
	pop.targetBox:SetPoint("LEFT", pop, "TOPLEFT", 104, -94)

	pop.relLbl = H.makeFS(pop, 10, "regular", "LEFT")
	pop.relLbl:SetPoint("TOPLEFT", pop, "TOPLEFT", 14, -118)
	pop.relLbl:SetText("Max Relists:")
	pop.relBox = H.makeMoneyEditBox(pop, 56, 22, "5", function()
		H.updateTestPopoverPreview(pop)
	end, "0-8")
	if pop.relBox.SetNumeric then pop.relBox:SetNumeric(true) end
	H.hookScript(pop.relBox, "OnTextChanged", function()
		if H.shown(pop) then H.updateTestPopoverPreview(pop) end
	end)
	pop.relBox:SetPoint("LEFT", pop, "TOPLEFT", 104, -124)

	pop.durLbl = H.makeFS(pop, 10, "regular", "LEFT")
	pop.durLbl:SetPoint("TOPLEFT", pop, "TOPLEFT", 14, -148)
	pop.durLbl:SetText("Duration:")
	pop.durBtns = {}
	local prevDur
	for i = 1, #C.DURATIONS do
		local dSpec = C.DURATIONS[i]
		local b = H.makeBtn(pop, dSpec.label, 38, 20, "secondary", function()
			pop._durationHours = dSpec.hours
			H.updateTestPopoverPreview(pop)
		end, { pill = true, fontSize = 10 })
		if i == 1 then
			b:SetPoint("LEFT", pop, "TOPLEFT", 104, -154)
		else
			b:SetPoint("LEFT", prevDur, "RIGHT", 4, 0)
		end
		prevDur = b
		pop.durBtns[dSpec.hours] = b
	end

	pop.previewFs = H.makeFS(pop, 10, "regular", "LEFT")
	pop.previewFs:SetPoint("TOPLEFT", pop, "TOPLEFT", 14, -176)
	pop.previewFs:SetPoint("TOPRIGHT", pop, "TOPRIGHT", -14, -176)
	pop.previewFs:SetText("")

	pop.confirmBtn = H.makeBtn(pop, "Start Test", 96, 24, "primary", function()
		H.confirmTestPopover(pop)
	end, { pill = true, fontSize = 10 })
	pop.confirmBtn:SetPoint("BOTTOMRIGHT", pop, "BOTTOMRIGHT", -14, 12)

	pop.cancelBtn = H.makeBtn(pop, "Cancel", 70, 24, "secondary", function()
		pop:Hide()
	end, { pill = true, fontSize = 10 })
	pop.cancelBtn:SetPoint("RIGHT", pop.confirmBtn, "LEFT", -6, 0)

	v.testPopover = pop
	if v._test then v._test.testPopover = pop end
	if T and type(T.RegisterWidget) == "function" then
		T.RegisterWidget(pop, H.themePopovers)
	end
	H.themePopovers()
	return pop
end

function H.updateTestPopoverPreview(pop)
	if not pop then return end
	local pal = H.getPalette()
	local hrs = pop._durationHours or S.filters.durationHours or 8
	for dh, btn in pairs(pop.durBtns or {}) do
		H.styleSegButton(btn, dh == hrs, pal)
	end
	local row = pop._row
	local maxRel = max(0, floor(H.safeNum(pop.relBox and pop.relBox:GetText(), row and row.maxRelists or 5) or 0))
	local depPer = (row and H.safeNum(row.depPerRelist, nil)) or 100
	if row and row.vendorSell ~= nil and type(ns.GetForeverAuctionDeposit) == "function" then
		local ok, d = pcall(ns.GetForeverAuctionDeposit, row.vendorSell, 1, hrs, row.isNeutral == true)
		if ok and H.readable(d) and type(d) == "number" and d > 0 then
			depPer = floor(d + 0.5)
		end
	end
	pop._depPerRelist = depPer
	if pop.previewFs then
		pop.previewFs:SetText(format("Deposit/relist (%dh): %s  |  Budget: %s",
			hrs, H.formatMoney(depPer), H.formatMoney(depPer * maxRel)))
	end
end

function H.openTestPopover(row)
	if type(row) ~= "table" then return false end
	EFUI.CloseModals()
	local pop = B.ensureTestPopover()
	if not pop then return false end
	pop._row = row
	pop._durationHours = row.durationHours or S.filters.durationHours or 8
	local targetDef = row.avgSellCopper or row.testTargetCopper or floor((row.buyCopper or 10000) * 1.5)
	local maxRelDef = H.safeNum(row.maxRelists, 5) or 5

	pop.itemFs:SetText(tostring(row.name or "BoE Item"))
	local buyTxt = H.formatMoneyPlain(row.buyCopper)
	pop.buyBox._lastCommitted = buyTxt
	pop.buyBox:SetText(buyTxt)
	local tgtTxt = H.formatMoneyPlain(targetDef)
	pop.targetBox._lastCommitted = tgtTxt
	pop.targetBox:SetText(tgtTxt)
	local relTxt = tostring(floor(maxRelDef))
	pop.relBox._lastCommitted = relTxt
	pop.relBox:SetText(relTxt)

	H.themePopovers()
	H.updateTestPopoverPreview(pop)
	pop:Show()
	return true
end

function H.confirmTestPopover(pop)
	if not (pop and pop._row) then return end
	local buyCopper = H.parseMoney(pop.buyBox:GetText())
	local targetCopper = H.parseMoney(pop.targetBox:GetText())
	if not buyCopper or buyCopper <= 0 then
		H.showToast("Enter a valid Buy Cost (e.g. 5g 50s).", "warning")
		return
	end
	if not targetCopper or targetCopper <= 0 then
		H.showToast("Enter a valid Target Sell price (e.g. 15g).", "warning")
		return
	end
	local maxRel = max(0, floor(H.safeNum(pop.relBox:GetText(), pop._row.maxRelists or 5) or 0))
	local testRec = EFUI.StartTestFromRow(pop._row, {
		buyCopper = buyCopper,
		targetCopper = targetCopper,
		maxRelists = maxRel,
		durationHours = pop._durationHours or S.filters.durationHours or 8,
		depPerRelist = pop._depPerRelist,
	})
	if testRec then
		pop:Hide()
	end
end

function B.ensureSoldPopover()
	local v = S.view
	if not v then return nil end
	if v.soldPopover then return v.soldPopover end
	local T = H.getTheme()

	local catcherParent = _G.UIParent or v
	local catcher = _G.CreateFrame("Button", nil, catcherParent)
	if catcher.SetAllPoints then catcher:SetAllPoints(catcherParent) end
	if catcher.SetFrameStrata then catcher:SetFrameStrata("DIALOG") end
	if v.GetFrameLevel and catcher.SetFrameLevel then catcher:SetFrameLevel((v:GetFrameLevel() or 2) + 70) end
	catcher:RegisterForClicks("AnyUp")
	catcher:Hide()

	local pop = _G.CreateFrame("Frame", nil, v)
	pop:SetSize(300, 162)
	pop:SetPoint("CENTER", v, "CENTER", 0, 20)
	if pop.SetFrameStrata then pop:SetFrameStrata("DIALOG") end
	if v.GetFrameLevel and pop.SetFrameLevel then pop:SetFrameLevel((v:GetFrameLevel() or 2) + 80) end
	if pop.SetClampedToScreen then pop:SetClampedToScreen(true) end
	pop:EnableMouse(true)
	pop:Hide()
	pop._catcher = catcher

	if T and type(T.NineApple) == "function" then
		pop._bg = T.NineApple(pop, "glass_r12", "toolbarBg", "borderStrong", { noSpecular = true, noRegister = true })
	else
		local bg = pop:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		bg:SetColorTexture(0.12, 0.13, 0.16, 0.98)
		pop._fallbackBg = bg
	end

	catcher:SetScript("OnClick", function()
		if H.isMouseOver(pop) then return end
		pop:Hide()
	end)
	H.attachPopoverCombatSafeEsc(pop, function() pop:Hide() end)

	pop.titleFs = H.makeFS(pop, 12, "semibold", "LEFT")
	pop.titleFs:SetPoint("TOPLEFT", pop, "TOPLEFT", 14, -12)
	pop.titleFs:SetPoint("TOPRIGHT", pop, "TOPRIGHT", -14, -12)
	pop.titleFs:SetText("Settle Sold Market Test")

	pop.itemFs = H.makeFS(pop, 11, "regular", "LEFT")
	pop.itemFs:SetPoint("TOPLEFT", pop, "TOPLEFT", 14, -32)
	pop.itemFs:SetPoint("TOPRIGHT", pop, "TOPRIGHT", -14, -32)

	pop.soldLbl = H.makeFS(pop, 10, "regular", "LEFT")
	pop.soldLbl:SetPoint("TOPLEFT", pop, "TOPLEFT", 14, -62)
	pop.soldLbl:SetText("Sold Price:")
	pop.soldBox = H.makeMoneyEditBox(pop, 130, 22, "", nil, "e.g. 18g")
	pop.soldBox:SetPoint("LEFT", pop, "TOPLEFT", 92, -68)

	pop.infoFs = H.makeFS(pop, 10, "regular", "LEFT")
	pop.infoFs:SetPoint("TOPLEFT", pop, "TOPLEFT", 14, -96)
	pop.infoFs:SetPoint("TOPRIGHT", pop, "TOPRIGHT", -14, -96)

	pop.confirmBtn = H.makeBtn(pop, "Confirm Sold", 98, 24, "primary", function()
		H.confirmSoldPopover(pop)
	end, { pill = true, fontSize = 10 })
	pop.confirmBtn:SetPoint("BOTTOMRIGHT", pop, "BOTTOMRIGHT", -14, 12)

	pop.cancelBtn = H.makeBtn(pop, "Cancel", 70, 24, "secondary", function()
		pop:Hide()
	end, { pill = true, fontSize = 10 })
	pop.cancelBtn:SetPoint("RIGHT", pop.confirmBtn, "LEFT", -6, 0)

	v.soldPopover = pop
	if v._test then v._test.soldPopover = pop end
	H.themePopovers()
	return pop
end

function H.openSoldPopover(testRec)
	if type(testRec) ~= "table" or not testRec.id then return false end
	EFUI.CloseModals()
	local pop = B.ensureSoldPopover()
	if not pop then return false end
	pop._testRec = testRec
	pop.itemFs:SetText(tostring(testRec.name or "Market Test"))
	local tgtTxt = H.formatMoneyPlain(testRec.targetCopper)
	pop.soldBox._lastCommitted = tgtTxt
	pop.soldBox:SetText(tgtTxt)
	pop.infoFs:SetText(format("Buy: %s  |  Dep Spent: %s",
		H.formatMoney(testRec.buyCopper), H.formatMoney(testRec.depositSpent or 0)))
	H.themePopovers()
	pop:Show()
	return true
end

function H.confirmSoldPopover(pop)
	if not (pop and pop._testRec) then return end
	local soldCopper = H.parseMoney(pop.soldBox:GetText())
	if not soldCopper or soldCopper <= 0 then
		H.showToast("Enter a valid Sold Price (e.g. 15g).", "warning")
		return
	end
	local eng = H.getEngine()
	if not (eng and type(eng.MarkTestSold) == "function") then return end
	local econ = H.resolveEconKey()
	local updated = eng.MarkTestSold(econ, pop._testRec.id, soldCopper)
	if updated then
		pop:Hide()
		H.showToast(format("Settled %s (Net P/L: %s).", tostring(updated.name), H.formatMoney(updated.netRealized, true)), "success")
		S.dataset = nil
		H.refreshDataAndRender()
	else
		H.showToast("Could not settle Market Test.", "warning")
	end
end

function H.themePopovers()
	local v = S.view
	if not v then return end
	local pal = H.getPalette()
	local isLight = (pal and pal.mode == "light")
	local isCustom = H.isCustomSkin()
	for _, pop in ipairs({ v.testPopover, v.soldPopover }) do
		if pop then
			if pop._bg and pop._bg.UpdateTheme then pop._bg:UpdateTheme() end
			if pop.titleFs then H.setTextColor(pop.titleFs, pal.text) end
			if pop.itemFs then
				H.setTextColor(pop.itemFs, (isLight and not isCustom) and (pal.textBlue or pal.text) or (pal.gold or pal.text))
			end
			for _, lbl in ipairs({ pop.buyLbl, pop.targetLbl, pop.relLbl, pop.durLbl, pop.soldLbl, pop.previewFs, pop.infoFs }) do
				if lbl then H.setTextColor(lbl, pal.textSecondary or pal.text) end
			end
			for _, eb in ipairs({ pop.buyBox, pop.targetBox, pop.relBox, pop.soldBox }) do
				if eb then
					H.setTextColor(eb, pal.text)
					if eb._bg and eb._bg.UpdateTheme then eb._bg:UpdateTheme() end
					if isLight and not isCustom and eb._bg then
						if eb._bg.SetFill then eb._bg:SetFill(1.0, 1.0, 1.0, 0.98) end
						if eb._bg.SetStroke then eb._bg:SetStroke(0.62, 0.66, 0.72, 0.95) end
					end
					if eb.placeholderFs then
						H.setTextColor(eb.placeholderFs, pal.textMuted or pal.textSecondary)
					end
				end
			end
		end
	end
	if v.testPopover and H.shown(v.testPopover) then
		H.updateTestPopoverPreview(v.testPopover)
	end
end

---------------------------------------------------------------------------------------------------
-- Workspace UI Construction (Shared 28px Sniper Bar, Top Bar, KPI Strip, Banners, Filters, Tables)
---------------------------------------------------------------------------------------------------

function B.buildWorkspaceBar(v, T)
	local bar = _G.CreateFrame("Frame", nil, v)
	bar:SetPoint("TOPLEFT", v, "TOPLEFT", 0, 0)
	bar:SetPoint("TOPRIGHT", v, "TOPRIGHT", 0, 0)
	bar:SetHeight(C.WORKSPACE_BAR_H)
	if T and type(T.NineApple) == "function" then
		bar._bg = T.NineApple(bar, "glass_r10", "cardBg", false, { noSpecular = true, noRegister = true })
	end
	v.workspaceBar = bar
	v.workspaceButtons = {}

	local prev
	for i = 1, #C.WORKSPACE_TABS do
		local def = C.WORKSPACE_TABS[i]
		local bw = def.w or max(92, #def.label * 6 + 22)
		local btn = H.makeBtn(bar, def.label, bw, 22, (def.key == "equip_flipper") and "primary" or "secondary", function()
			H.switchWorkspaceTab(def.key)
		end, { pill = true, fontSize = 11 })
		if i == 1 then
			btn:SetPoint("LEFT", bar, "LEFT", 6, 0)
		else
			btn:SetPoint("LEFT", prev, "RIGHT", 4, 0)
		end
		H.attachTooltip(btn, def.label, def.tip, "ANCHOR_BOTTOM")
		v.workspaceButtons[def.key] = btn
		prev = btn
	end
end

function B.buildTopBar(body, v)
	local bar = _G.CreateFrame("Frame", nil, body)
	bar:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
	bar:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, 0)
	bar:SetHeight(C.TOP_BAR_H)
	local sep = bar:CreateTexture(nil, "BORDER")
	sep:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 6, 0)
	sep:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", -6, 0)
	sep:SetHeight(1)
	v.topBar = bar
	v.topBarSep = sep

	-- Sub-view tabs
	v.subViewTabs = {}
	local prevTab
	for i = 1, #C.SUB_VIEWS do
		local def = C.SUB_VIEWS[i]
		local bw = max(84, #def.label * 6 + 20)
		local btn = H.makeBtn(bar, def.label, bw, 24, (def.key == S.subView) and "primary" or "secondary", function()
			EFUI.SetSubView(def.key)
		end, { pill = true, fontSize = 10 })
		if i == 1 then
			btn:SetPoint("LEFT", bar, "LEFT", 6, 0)
		else
			btn:SetPoint("LEFT", prevTab, "RIGHT", 4, 0)
		end
		H.attachTooltip(btn, def.label, def.tip, "ANCHOR_BOTTOM")
		v.subViewTabs[def.key] = btn
		prevTab = btn
	end

	-- Right controls: Scan Equipment AH | Scan Age Pill | Duration 2h/8h/24h | Hide Deposit Traps
	v.scanBtn = H.makeBtn(bar, "Scan Equipment AH", 122, 24, "primary", function()
		H.runEquipmentScanClick()
	end, { pill = true, fontSize = 10 })
	v.scanBtn:SetPoint("RIGHT", bar, "RIGHT", -6, 0)
	H.attachTooltip(v.scanBtn, "Scan Equipment AH", "Scan all live BoE equipment listings via Armory Equipment Browse (updates variant history).", "ANCHOR_BOTTOMLEFT")

	local T = H.getTheme()
	if T and type(T.CreateBadgePill) == "function" then
		v.scanAgePill = T.CreateBadgePill(bar, "No Scan", "neutral", { height = 20, fontSize = 10, padX = 12, minWidth = 64 })
		v.scanAgePill.frame:SetPoint("RIGHT", v.scanBtn, "LEFT", -6, 0)
	end

	v.durationBtns = {}
	local rightAnchor = (v.scanAgePill and v.scanAgePill.frame) or v.scanBtn
	for i = #C.DURATIONS, 1, -1 do
		local dSpec = C.DURATIONS[i]
		local bw = (dSpec.hours == 24) and 32 or 26
		local btn = H.makeBtn(bar, dSpec.label, bw, 22, (S.filters.durationHours == dSpec.hours) and "primary" or "secondary", function()
			EFUI.SetFilterOption("durationHours", dSpec.hours)
		end, { pill = true, fontSize = 10 })
		if i == #C.DURATIONS then
			btn:SetPoint("RIGHT", rightAnchor, "LEFT", -8, 0)
		else
			btn:SetPoint("RIGHT", v.durationBtns[C.DURATIONS[i + 1].hours], "LEFT", -2, 0)
		end
		H.attachTooltip(btn, "Duration " .. dSpec.label, dSpec.tip, "ANCHOR_BOTTOM")
		v.durationBtns[dSpec.hours] = btn
	end

	v.durationLbl = H.makeFS(bar, 10, "regular", "RIGHT")
	v.durationLbl:SetPoint("RIGHT", v.durationBtns[2], "LEFT", -4, 0)
	v.durationLbl:SetText("Dur:")

	v.hideTrapsBtn = H.makeBtn(bar, "Hide Traps: ON", 96, 22, "primary", function()
		EFUI.SetFilterOption("hideDepositTraps", not S.filters.hideDepositTraps)
	end, { pill = true, fontSize = 10 })
	v.hideTrapsBtn:SetPoint("RIGHT", v.durationLbl, "LEFT", -8, 0)
	H.attachTooltip(v.hideTrapsBtn, "Hide Deposit Traps", "Hide high-deposit traps (DMR > 35% or uncached vendor sell). Toggle OFF to inspect traps with badges.", "ANCHOR_BOTTOM")
end

function B.buildKpiStrip(body, v, T)
	local strip = _G.CreateFrame("Frame", nil, body)
	strip:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -(C.TOP_BAR_H + 4))
	strip:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, -(C.TOP_BAR_H + 4))
	strip:SetHeight(C.KPI_STRIP_H)
	v.kpiStrip = strip

	local defs = {
		{ key = "activeVariants", title = "Active Variants", tip = "Live-priced BoE variants in the active economy." },
		{ key = "readyFlips",     title = "Ready Flips",     tip = "Variants passing Tier 1-3, profit, ROI, deposit trap, and crafted glut gates." },
		{ key = "bestMargin",     title = "Best Margin",     tip = "Highest estimated net profit among Ready Flips." },
		{ key = "goldPotential",  title = "Gold Potential",  tip = "Sum of estimated net profit across Ready Flips (depth-verified multi-unit sweeps use Sweep Net; Browse-only rows count 1 unit)." },
	}
	v.kpiOrder = {}
	v.kpiCards = {}
	for i = 1, #defs do
		local d = defs[i]
		local card = _G.CreateFrame("Frame", nil, strip)
		card:SetHeight(C.KPI_STRIP_H)
		if T and type(T.NineApple) == "function" then
			card._bg = T.NineApple(card, "glass_r10", "cardAltBg", "border", { noSpecular = true, noRegister = true })
		end
		card.titleFs = H.makeFS(card, 10, "regular", "LEFT")
		card.titleFs:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -6)
		card.titleFs:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -6)
		card.titleFs:SetText(d.title)

		card.valueFs = H.makeFS(card, 15, "semibold", "LEFT")
		card.valueFs:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -20)
		card.valueFs:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -20)
		card.valueFs:SetText("-")

		card.subFs = H.makeFS(card, 9, "regular", "LEFT")
		card.subFs:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 10, 5)
		card.subFs:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -10, 5)
		card.subFs:SetText("")

		H.attachTooltip(card, d.title, d.tip, "ANCHOR_BOTTOM")
		v.kpiCards[d.key] = card
		v.kpiOrder[i] = card
	end
end

function B.buildColdStartBanner(body, v, T)
	local banner = _G.CreateFrame("Frame", nil, body)
	banner:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -(C.TOP_BAR_H + C.KPI_STRIP_H + 8))
	banner:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, -(C.TOP_BAR_H + C.KPI_STRIP_H + 8))
	banner:SetHeight(C.COLD_BANNER_H)
	if T and type(T.NineApple) == "function" then
		banner._bg = T.NineApple(banner, "glass_r8", "cardAltBg", "borderStrong", { noSpecular = true, noRegister = true })
	end
	banner.fs = H.makeFS(banner, 10, "semibold", "LEFT")
	banner.fs:SetPoint("LEFT", banner, "LEFT", 10, 0)
	banner.fs:SetPoint("RIGHT", banner, "RIGHT", -10, 0)
	banner.fs:SetText("")
	banner:Hide()
	v.coldStartBanner = banner
end

function B.openDropdown(owner, options, curKey, onPick, minW)
	local T = H.getTheme()
	if T and type(T.OpenDropDown) == "function" then
		T.OpenDropDown(owner, options, curKey, onPick, minW or 150)
	elseif #options > 0 then
		-- Deterministic cycle fallback when dropdown menu is unavailable
		local nextIdx = 1
		for i = 1, #options do
			if options[i].key == curKey then
				nextIdx = (i % #options) + 1
				break
			end
		end
		if onPick then onPick(options[nextIdx].key, options[nextIdx]) end
	end
end

function B.buildSubViewPanes(body, v)
	-- Pane 1: Market Overview
	local ovPane = _G.CreateFrame("Frame", nil, body)
	ovPane:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -(C.TOP_BAR_H + C.KPI_STRIP_H + 8))
	ovPane:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)
	v.overviewPane = ovPane

	local ovBar = _G.CreateFrame("Frame", nil, ovPane)
	ovBar:SetPoint("TOPLEFT", ovPane, "TOPLEFT", 0, 0)
	ovBar:SetPoint("TOPRIGHT", ovPane, "TOPRIGHT", 0, 0)
	ovBar:SetHeight(C.FILTER_H_OVERVIEW)
	v.overviewBar = ovBar

	v.overviewGroupLbl = H.makeFS(ovBar, 10, "regular", "LEFT")
	v.overviewGroupLbl:SetPoint("LEFT", ovBar, "LEFT", 6, 0)
	v.overviewGroupLbl:SetText("Group By:")

	v.overviewGroupBtns = {}
	local prevG
	for i = 1, #C.GROUP_MODES do
		local gm = C.GROUP_MODES[i]
		local bw = max(70, #gm.label * 6 + 18)
		local btn = H.makeBtn(ovBar, gm.label, bw, 22, (gm.key == S.groupBy) and "primary" or "secondary", function()
			EFUI.SetOverviewGroupBy(gm.key)
		end, { pill = true, fontSize = 10 })
		if i == 1 then
			btn:SetPoint("LEFT", v.overviewGroupLbl, "RIGHT", 6, 0)
		else
			btn:SetPoint("LEFT", prevG, "RIGHT", 4, 0)
		end
		H.attachTooltip(btn, gm.label, gm.tip, "ANCHOR_BOTTOM")
		v.overviewGroupBtns[gm.key] = btn
		prevG = btn
	end

	v.overviewResetBtn = H.makeBtn(ovBar, "Reset", 54, 22, "secondary", function()
		EFUI.ResetFilters()
	end, { pill = true, fontSize = 10 })
	v.overviewResetBtn:SetPoint("RIGHT", ovBar, "RIGHT", -6, 0)

	v.overviewHintFs = H.makeFS(ovBar, 10, "regular", "RIGHT")
	v.overviewHintFs:SetPoint("RIGHT", v.overviewResetBtn, "LEFT", -10, 0)
	v.overviewHintFs:SetText("Click any group row to drill down into Flip Opportunities")

	S.tables.overview = B.createTable(
		ovPane,
		-(C.FILTER_H_OVERVIEW + 2),
		"overview",
		"equip_flipper_overview",
		C.OVERVIEW_COLS,
		H.bindOverviewRow,
		"No live BoE equipment scan data yet. Open the Auction House and click Scan Equipment AH."
	)

	-- Pane 2: Flip Opportunities
	local oppPane = _G.CreateFrame("Frame", nil, body)
	oppPane:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -(C.TOP_BAR_H + C.KPI_STRIP_H + 8))
	oppPane:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)
	oppPane:Hide()
	v.oppPane = oppPane

	local oppBar = _G.CreateFrame("Frame", nil, oppPane)
	oppBar:SetPoint("TOPLEFT", oppPane, "TOPLEFT", 0, 0)
	oppBar:SetPoint("TOPRIGHT", oppPane, "TOPRIGHT", 0, 0)
	oppBar:SetHeight(C.FILTER_H_OPP)
	v.oppBar = oppBar

	-- Filter Row A: Bracket | Category | Suffix | Price Tier | Drill-down pill | Reset
	v.bracketBtn = H.makeBtn(oppBar, "Bracket: All", 96, 22, "secondary", function(self)
		local eng = H.getEngine()
		local opts = { { key = "all", label = "All Brackets" } }
		local list = (eng and eng.LEVEL_BRACKETS) or {}
		for i = 1, #list do
			opts[#opts + 1] = { key = list[i].key, label = "Level " .. list[i].label }
		end
		B.openDropdown(self, opts, S.filters.bracketFilter, function(k)
			EFUI.SetFilterOption("bracketFilter", k)
		end, 140)
	end, { pill = true, fontSize = 10 })
	v.bracketBtn:SetPoint("TOPLEFT", oppBar, "TOPLEFT", 6, -3)

	v.categoryBtn = H.makeBtn(oppBar, "Cat: All", 98, 22, "secondary", function(self)
		local eng = H.getEngine()
		local opts = { { key = "all", label = "All Categories" } }
		local list = (eng and eng.CATEGORIES) or {}
		for i = 1, #list do
			opts[#opts + 1] = { key = list[i].key, label = list[i].label }
		end
		B.openDropdown(self, opts, S.filters.categoryFilter, function(k)
			EFUI.SetFilterOption("categoryFilter", k)
		end, 165)
	end, { pill = true, fontSize = 10 })
	v.categoryBtn:SetPoint("LEFT", v.bracketBtn, "RIGHT", 4, 0)

	v.extensionBtn = H.makeBtn(oppBar, "Suffix: All", 104, 22, "secondary", function(self)
		local opts = {
			{ key = "all", label = "All Suffixes" },
			{ key = "no_suffix", label = "No Suffix" },
		}
		local seen = { no_suffix = true }
		local names = {}
		if S.dataset and type(S.dataset.rows) == "table" then
			for i = 1, #S.dataset.rows do
				local r = S.dataset.rows[i]
				if r and r.extensionKey and not seen[r.extensionKey] then
					seen[r.extensionKey] = true
					names[#names + 1] = { key = r.extensionKey, label = r.extensionLabel or r.extensionKey }
				end
			end
		end
		tsort(names, function(a, b) return lower(a.label) < lower(b.label) end)
		for i = 1, #names do
			opts[#opts + 1] = names[i]
		end
		B.openDropdown(self, opts, S.filters.extensionFilter, function(k)
			EFUI.SetFilterOption("extensionFilter", k)
		end, 185)
	end, { pill = true, fontSize = 10 })
	v.extensionBtn:SetPoint("LEFT", v.categoryBtn, "RIGHT", 4, 0)

	v.tierBtn = H.makeBtn(oppBar, "Tier: All", 98, 22, "secondary", function(self)
		B.openDropdown(self, C.TIER_OPTIONS, S.filters.tierFilter, function(k)
			EFUI.SetFilterOption("tierFilter", k)
		end, 175)
	end, { pill = true, fontSize = 10 })
	v.tierBtn:SetPoint("LEFT", v.extensionBtn, "RIGHT", 4, 0)

	v.drilldownPill = H.makeBtn(oppBar, "", 100, 22, "primary", function()
		S.drilldown = nil
		S.filters.bracketFilter = "all"
		S.filters.categoryFilter = "all"
		S.filters.extensionFilter = "all"
		H.syncFilterControls()
		H.renderActiveSubView()
	end, { pill = true, fontSize = 10 })
	v.drilldownPill:SetPoint("LEFT", v.tierBtn, "RIGHT", 6, 0)
	v.drilldownPill:Hide()
	H.attachTooltip(v.drilldownPill, "Clear Drill-Down Filter", "Click to clear the active Market Overview drill-down filter.", "ANCHOR_BOTTOM")

	v.listFilterBtn = H.makeBtn(oppBar, "List: All", 88, 22, "secondary", function(self)
		B.openDropdown(self, C.LIST_FILTER_OPTIONS, S.filters.listFilter, function(k)
			EFUI.SetFilterOption("listFilter", k)
		end, 160)
	end, { pill = true, fontSize = 10 })
	v.listFilterBtn:SetPoint("LEFT", v.tierBtn, "RIGHT", 6, 0)
	H.attachTooltip(v.listFilterBtn, "Good / Bad List Filter", "Filter opportunities by empirical Good/Bad list status (default hides Bad List items).", "ANCHOR_BOTTOM")

	v.sweepViewBtn = H.makeBtn(oppBar, "Sweep: OFF", 86, 22, "secondary", function()
		EFUI.SetFilterOption("sweepMode", not S.filters.sweepMode)
	end, { pill = true, fontSize = 10 })
	v.sweepViewBtn:SetPoint("LEFT", v.listFilterBtn, "RIGHT", 4, 0)
	H.attachTooltip(v.sweepViewBtn, "Sweep View", "Toggle multi-unit Sweep View (Tot Buy, Tot Sell, Sweep Net, Swp action) for depth-verified ladders.", "ANCHOR_BOTTOM")

	v.oppResetBtn = H.makeBtn(oppBar, "Reset", 54, 22, "secondary", function()
		EFUI.ResetFilters()
	end, { pill = true, fontSize = 10 })
	v.oppResetBtn:SetPoint("TOPRIGHT", oppBar, "TOPRIGHT", -6, -3)

	-- Filter Row B: Max Buy | Min Profit | Min ROI % | Hide Craft Glut | Max Stock | Count
	v.maxBuyLbl = H.makeFS(oppBar, 10, "regular", "LEFT")
	v.maxBuyLbl:SetPoint("TOPLEFT", oppBar, "TOPLEFT", 6, -35)
	v.maxBuyLbl:SetText("Max Buy:")

	v.maxBuyBox = H.makeMoneyEditBox(oppBar, 68, 22, H.formatMoneyPlain(S.filters.maxBuyCopper), function(txt)
		local trimmed = lower(match(tostring(txt or ""), "^%s*(.-)%s*$") or "")
		if trimmed == "" or trimmed == "0" or trimmed == "0g" or trimmed == "0s" or trimmed == "0c" then
			EFUI.SetFilterOption("maxBuyCopper", 0)
			return
		end
		local val = H.parseMoney(trimmed)
		if val then
			EFUI.SetFilterOption("maxBuyCopper", val)
		else
			H.showToast("Invalid Max Buy amount (use e.g. 50g or 5g 50s).", "warning")
			H.syncFilterControls()
		end
	end, "50g")
	v.maxBuyBox:SetPoint("LEFT", v.maxBuyLbl, "RIGHT", 4, 0)

	v.minProfitLbl = H.makeFS(oppBar, 10, "regular", "LEFT")
	v.minProfitLbl:SetPoint("LEFT", v.maxBuyBox, "RIGHT", 10, 0)
	v.minProfitLbl:SetText("Min Profit:")

	v.minProfitBox = H.makeMoneyEditBox(oppBar, 68, 22, H.formatMoneyPlain(S.filters.minProfitCopper), function(txt)
		local trimmed = lower(match(tostring(txt or ""), "^%s*(.-)%s*$") or "")
		if trimmed == "" or trimmed == "0" or trimmed == "0g" or trimmed == "0s" or trimmed == "0c" then
			EFUI.SetFilterOption("minProfitCopper", 0)
			return
		end
		local val = H.parseMoney(trimmed)
		if val then
			EFUI.SetFilterOption("minProfitCopper", val)
		else
			H.showToast("Invalid Min Profit amount (use e.g. 1g or 50s).", "warning")
			H.syncFilterControls()
		end
	end, "1g")
	v.minProfitBox:SetPoint("LEFT", v.minProfitLbl, "RIGHT", 4, 0)

	v.minRoiLbl = H.makeFS(oppBar, 10, "regular", "LEFT")
	v.minRoiLbl:SetPoint("LEFT", v.minProfitBox, "RIGHT", 10, 0)
	v.minRoiLbl:SetText("Min ROI %:")

	v.minRoiBox = H.makeMoneyEditBox(oppBar, 44, 22, tostring(S.filters.minRoiPct), function(txt)
		local trimmed = match(tostring(txt or ""), "^%s*(.-)%s*$") or ""
		if trimmed == "" then
			EFUI.SetFilterOption("minRoiPct", 0)
			return
		end
		local n = H.safeNum(trimmed, nil)
		if n ~= nil then
			EFUI.SetFilterOption("minRoiPct", floor(n))
		else
			H.syncFilterControls()
		end
	end, "25")
	if v.minRoiBox.SetNumeric then v.minRoiBox:SetNumeric(true) end
	v.minRoiBox:SetPoint("LEFT", v.minRoiLbl, "RIGHT", 4, 0)

	v.hideGlutBtn = H.makeBtn(oppBar, "Hide Glut: ON", 92, 22, "primary", function()
		EFUI.SetFilterOption("hideCraftedGlut", not S.filters.hideCraftedGlut)
	end, { pill = true, fontSize = 10 })
	v.hideGlutBtn:SetPoint("LEFT", v.minRoiBox, "RIGHT", 10, 0)
	H.attachTooltip(v.hideGlutBtn, "Hide Crafted Gluts", "Hide craftable items with heavy supply or cheap craft traps (keeps true steals and rare 1/N rolls).", "ANCHOR_BOTTOM")

	v.maxStockLbl = H.makeFS(oppBar, 10, "regular", "LEFT")
	v.maxStockLbl:SetWidth(54)
	v.maxStockLbl:SetPoint("LEFT", v.hideGlutBtn, "RIGHT", 8, 0)
	v.maxStockLbl:SetText("Max Stock:")

	v.maxStockBox = H.makeMoneyEditBox(oppBar, 36, 22, tostring(S.filters.maxStock), function(txt)
		local trimmed = match(tostring(txt or ""), "^%s*(.-)%s*$") or ""
		if trimmed == "" then
			EFUI.SetFilterOption("maxStock", 0)
			return
		end
		local n = H.safeNum(trimmed, nil)
		if n ~= nil and n >= 0 then
			EFUI.SetFilterOption("maxStock", floor(n))
		else
			H.syncFilterControls()
		end
	end, "5")
	if v.maxStockBox.SetNumeric then v.maxStockBox:SetNumeric(true) end
	v.maxStockBox:SetPoint("LEFT", v.maxStockLbl, "RIGHT", 4, 0)
	H.attachTooltip(v.maxStockBox, "Max Competitive Stock", "Max competitive listings (<= 110% Target) before hiding as oversupplied. 0 = Unlimited. Multi-unit sweeps and deep <= 0.35x snipes are exempt.", "ANCHOR_BOTTOM")

	v.oppCountFs = H.makeFS(oppBar, 10, "regular", "RIGHT")
	v.oppCountFs:SetPoint("BOTTOMRIGHT", oppBar, "BOTTOMRIGHT", -6, 6)
	v.oppCountFs:SetText("")

	S.tables.opportunities = B.createTable(
		oppPane,
		-(C.FILTER_H_OPP + 2),
		"opportunities",
		"equip_flipper",
		C.OPP_COLS,
		H.bindOppRow,
		"No BoE flip opportunities match your current filters. Adjust thresholds, toggle Hide Deposit Traps, or click Scan Equipment AH."
	)

	-- Pane 3: Market Tests
	local testsPane = _G.CreateFrame("Frame", nil, body)
	testsPane:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -(C.TOP_BAR_H + C.KPI_STRIP_H + 8))
	testsPane:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)
	testsPane:Hide()
	v.testsPane = testsPane

	local testsBar = _G.CreateFrame("Frame", nil, testsPane)
	testsBar:SetPoint("TOPLEFT", testsPane, "TOPLEFT", 0, 0)
	testsBar:SetPoint("TOPRIGHT", testsPane, "TOPRIGHT", 0, 0)
	testsBar:SetHeight(C.FILTER_H_TESTS)
	v.testsBar = testsBar

	v.testFilterBtns = {}
	local prevTF
	for i = 1, #C.TEST_FILTERS do
		local tf = C.TEST_FILTERS[i]
		local bw = max(54, #tf.label * 6 + 18)
		local btn = H.makeBtn(testsBar, tf.label, bw, 22, (tf.key == S.filters.testStatusFilter) and "primary" or "secondary", function()
			EFUI.SetFilterOption("testStatusFilter", tf.key)
		end, { pill = true, fontSize = 10 })
		if i == 1 then
			btn:SetPoint("LEFT", testsBar, "LEFT", 6, 0)
		else
			btn:SetPoint("LEFT", prevTF, "RIGHT", 4, 0)
		end
		H.attachTooltip(btn, tf.label, tf.tip, "ANCHOR_BOTTOM")
		v.testFilterBtns[tf.key] = btn
		prevTF = btn
	end

	v.reconcileBtn = H.makeBtn(testsBar, "Reconcile Now", 96, 22, "secondary", function()
		local eng = H.getEngine()
		if not (eng and type(eng.ReconcileTests) == "function") then return end
		local econ = H.resolveEconKey()
		local res = eng.ReconcileTests(econ)
		S.lastReconcileEcon = econ
		local store = ns.Analytics and ns.Analytics.Store
		S.lastReconcileSalesVer = (type(store) == "table" and (H.safeNum(store.ahLedgerVersion, nil) or H.safeNum(store.ahSalesVersion, 0))) or 0
		if type(res) == "table" and (res.updatedCount or 0) > 0 then
			H.showToast(format("Reconciled %d ledger events (%d sold, %d stop-loss warnings).",
				res.updatedCount or 0, res.soldCount or 0, res.stoppedWarnCount or 0), "success")
			S.dataset = nil
			H.refreshDataAndRender()
		else
			H.showToast("Market Tests are up to date with personal AH ledger.", "info")
		end
	end, { pill = true, fontSize = 10 })
	v.reconcileBtn:SetPoint("RIGHT", testsBar, "RIGHT", -6, 0)
	H.attachTooltip(v.reconcileBtn, "Reconcile Now", "Scan the last 60 days of personal AH_POST, AH_EXPIRE, AH_CANCEL, and AH_SELL ledger events idempotently.", "ANCHOR_BOTTOMLEFT")

	v.testsSummaryFs = H.makeFS(testsBar, 10, "regular", "RIGHT")
	v.testsSummaryFs:SetPoint("RIGHT", v.reconcileBtn, "LEFT", -10, 0)
	v.testsSummaryFs:SetText("")

	S.tables.tests = B.createTable(
		testsPane,
		-(C.FILTER_H_TESTS + 2),
		"tests",
		"equip_flipper_tests",
		C.TESTS_COLS,
		H.bindTestRow,
		"No Market Tests recorded for this economy. Click Test on any Flip Opportunity row to start tracking a position."
	)
end

---------------------------------------------------------------------------------------------------
-- UI State Synchronization, KPI Updates, Cold-Start Banner & Theme Painting
---------------------------------------------------------------------------------------------------

function H.isScanOrCommitBusy()
	if ns.MarketScan and type(ns.MarketScan.GetState) == "function" then
		local ok, mSt = pcall(ns.MarketScan.GetState)
		if ok and type(mSt) == "table" and mSt.active == true then
			return true
		end
	end
	if ns.ArmoryDB and type(ns.ArmoryDB.IsAsyncCommitActive) == "function" then
		local okC, committing = pcall(ns.ArmoryDB.IsAsyncCommitActive)
		if okC and committing == true then
			return true
		end
	end
	return false
end

function H.syncScanControls(marketState)
	local v = S.view
	if not v then return end
	local st = marketState
	if type(st) ~= "table" and ns.MarketScan and type(ns.MarketScan.GetState) == "function" then
		local ok, res = pcall(ns.MarketScan.GetState)
		if ok and type(res) == "table" then st = res end
	end
	local isScanning = (type(st) == "table" and st.active == true)
	if v.scanBtn then
		local btnTxt
		if isScanning then
			local pct = H.safeNum(st.progressPct, nil)
			if pct and pct > 0 then
				btnTxt = format("Scanning %d%%...", floor(pct))
			else
				btnTxt = "Scanning AH..."
			end
		else
			btnTxt = "Scan Equipment AH"
		end
		local btnSig = tostring(isScanning) .. "|" .. btnTxt
		if S._lastScanBtnSig ~= btnSig then
			S._lastScanBtnSig = btnSig
			H.setBtnText(v.scanBtn, btnTxt)
			H.styleScanButton(v.scanBtn, isScanning, H.getPalette())
		end
	end
	if v.scanAgePill and type(v.scanAgePill.SetVariant) == "function" then
		local ds = S.dataset
		local var, ageTxt
		if ds and ds.lastScanAt and ds.lastScanAt > 0 then
			ageTxt = "Scan: " .. H.formatAge(ds.scanAgeSec)
			var = (ds.scanAgeSec and ds.scanAgeSec <= 3600) and "positive"
				or ((ds.scanAgeSec and ds.scanAgeSec <= 86400) and "info" or "warning")
		else
			var = "neutral"
			ageTxt = "No Scan"
		end
		local pillSig = tostring(var) .. "|" .. tostring(ageTxt)
		if S._lastScanPillSig ~= pillSig then
			S._lastScanPillSig = pillSig
			v.scanAgePill:SetVariant(var, ageTxt)
		end
	end
end

function H.syncFilterControls()
	local v = S.view
	if not v then return end
	local pal = H.getPalette()

	for k, btn in pairs(v.subViewTabs or {}) do
		H.styleSegButton(btn, k == S.subView, pal)
	end
	for k, btn in pairs(v.overviewGroupBtns or {}) do
		H.styleSegButton(btn, k == S.groupBy, pal)
	end
	for k, btn in pairs(v.testFilterBtns or {}) do
		H.styleSegButton(btn, k == S.filters.testStatusFilter, pal)
	end
	for dh, btn in pairs(v.durationBtns or {}) do
		H.styleSegButton(btn, dh == S.filters.durationHours, pal)
	end
	if v.hideTrapsBtn then
		H.setBtnText(v.hideTrapsBtn, S.filters.hideDepositTraps and "Hide Traps: ON" or "Hide Traps: OFF")
		H.styleSegButton(v.hideTrapsBtn, S.filters.hideDepositTraps, pal)
	end
	if v.hideGlutBtn then
		H.setBtnText(v.hideGlutBtn, S.filters.hideCraftedGlut and "Hide Glut: ON" or "Hide Glut: OFF")
		H.styleSegButton(v.hideGlutBtn, S.filters.hideCraftedGlut, pal)
	end

	local eng = H.getEngine()
	if v.bracketBtn then
		local bf = S.filters.bracketFilter or "all"
		local lbl = "Bracket: All"
		if bf ~= "all" then
			local bm = eng and eng.LEVEL_BRACKET_BY_KEY and eng.LEVEL_BRACKET_BY_KEY[bf]
			lbl = "Bracket: " .. (bm and bm.label or bf)
		end
		H.setBtnText(v.bracketBtn, lbl)
		H.styleSegButton(v.bracketBtn, bf ~= "all", pal)
	end
	if v.categoryBtn then
		local cf = S.filters.categoryFilter or "all"
		local lbl = "Cat: All"
		if cf ~= "all" then
			local cm = eng and eng.CATEGORY_BY_KEY and eng.CATEGORY_BY_KEY[cf]
			lbl = "Cat: " .. (cm and cm.short or cf)
		end
		H.setBtnText(v.categoryBtn, lbl)
		H.styleSegButton(v.categoryBtn, cf ~= "all", pal)
	end
	if v.extensionBtn then
		local ef = S.filters.extensionFilter or "all"
		local lbl = "Suffix: All"
		if ef == "no_suffix" then
			lbl = "Suffix: None"
		elseif ef ~= "all" then
			local short = (#ef > 10) and (sub(ef, 1, 9) .. ".") or ef
			lbl = "Suffix: " .. short
		end
		H.setBtnText(v.extensionBtn, lbl)
		H.styleSegButton(v.extensionBtn, ef ~= "all", pal)
	end
	if v.tierBtn then
		local tf = S.filters.tierFilter or "all"
		local lbl = "Tier: All"
		for i = 1, #C.TIER_OPTIONS do
			if C.TIER_OPTIONS[i].key == tf then
				lbl = (tf == "all") and "Tier: All" or ("Tier: " .. C.TIER_OPTIONS[i].short)
				break
			end
		end
		H.setBtnText(v.tierBtn, lbl)
		H.styleSegButton(v.tierBtn, tf ~= "all", pal)
	end
	local showDrill = (S.drilldown ~= nil and S.drilldown.label ~= nil)
	if v.drilldownPill then
		if showDrill then
			local rawLbl = tostring(S.drilldown.label)
			local shortLbl = (#rawLbl > 10) and (sub(rawLbl, 1, 9) .. ".") or rawLbl
			local lbl = "[x] " .. shortLbl
			H.setBtnText(v.drilldownPill, lbl)
			v.drilldownPill:SetWidth(max(72, min(100, #lbl * 6 + 14)))
			v.drilldownPill:Show()
		else
			v.drilldownPill:Hide()
		end
	end
	if v.listFilterBtn then
		local lf = S.filters.listFilter or "all"
		local lbl = "List: All"
		for i = 1, #C.LIST_FILTER_OPTIONS do
			if C.LIST_FILTER_OPTIONS[i].key == lf then
				lbl = "List: " .. C.LIST_FILTER_OPTIONS[i].short
				break
			end
		end
		H.setBtnText(v.listFilterBtn, lbl)
		H.styleSegButton(v.listFilterBtn, lf ~= "all", pal)
		v.listFilterBtn:ClearAllPoints()
		if showDrill and v.drilldownPill then
			v.listFilterBtn:SetPoint("LEFT", v.drilldownPill, "RIGHT", 6, 0)
		elseif v.tierBtn then
			v.listFilterBtn:SetPoint("LEFT", v.tierBtn, "RIGHT", 6, 0)
		end
	end
	if v.sweepViewBtn then
		local swOn = (S.filters.sweepMode == true)
		H.setBtnText(v.sweepViewBtn, swOn and "Sweep: ON" or "Sweep: OFF")
		H.styleSegButton(v.sweepViewBtn, swOn, pal)
	end
	if v.maxBuyBox then
		local txt = (S.filters.maxBuyCopper and S.filters.maxBuyCopper > 0) and H.formatMoneyPlain(S.filters.maxBuyCopper) or ""
		if v.maxBuyBox._lastCommitted ~= txt then
			v.maxBuyBox._lastCommitted = txt
			v.maxBuyBox:SetText(txt)
		end
	end
	if v.minProfitBox then
		local txt = (S.filters.minProfitCopper and S.filters.minProfitCopper > 0) and H.formatMoneyPlain(S.filters.minProfitCopper) or ""
		if v.minProfitBox._lastCommitted ~= txt then
			v.minProfitBox._lastCommitted = txt
			v.minProfitBox:SetText(txt)
		end
	end
	if v.minRoiBox then
		local txt = tostring(S.filters.minRoiPct or 0)
		if v.minRoiBox._lastCommitted ~= txt then
			v.minRoiBox._lastCommitted = txt
			v.minRoiBox:SetText(txt)
		end
	end
	if v.maxStockBox then
		local txt = tostring(S.filters.maxStock or 0)
		if v.maxStockBox._lastCommitted ~= txt then
			v.maxStockBox._lastCommitted = txt
			v.maxStockBox:SetText(txt)
		end
	end
	H.syncOppHeaders()
end

function H.updateColdStartBanner()
	local v = S.view
	if not (v and v.coldStartBanner) then return end
	local ds = S.dataset
	local showBanner = false
	local txt = ""
	if ds and (ds.activeVariants or 0) == 0 then
		showBanner = true
		txt = "No live BoE scan for this economy yet. Open the Auction House and click Scan Equipment AH to populate prices."
	elseif ds and ds.isColdStart == true then
		showBanner = true
		local days = max(0, floor(H.safeNum(ds.scanDays, 0) or 0))
		txt = format("Days 0-2 Cold-Start (%d/3 scan days): Tier 3 uses live multi-listing Peer Estimates. Scan daily for 2-3 days to unlock Tier 2/1 pricing.", days)
	end
	v.coldStartBanner.fs:SetText(txt)
	v.coldStartBanner:SetShown(showBanner)

	local paneTop = -(C.TOP_BAR_H + C.KPI_STRIP_H + 8 + (showBanner and (C.COLD_BANNER_H + 4) or 0))
	for _, pane in ipairs({ v.overviewPane, v.oppPane, v.testsPane }) do
		if pane then
			pane:ClearAllPoints()
			pane:SetPoint("TOPLEFT", v.body, "TOPLEFT", 0, paneTop)
			pane:SetPoint("BOTTOMRIGHT", v.body, "BOTTOMRIGHT", 0, 0)
		end
	end
end

function H.updateKPIs()
	local v = S.view
	if not (v and v.kpiCards) then return end
	local ds = S.dataset
	local eng = H.getEngine()
	local econ = (ds and ds.econKey) or H.resolveEconKey()
	local activeTests = (eng and type(eng.GetTests) == "function") and eng.GetTests(econ, "active") or {}
	local allTests = (eng and type(eng.GetTests) == "function") and eng.GetTests(econ, "all") or {}

	local bestProfit = nil
	local bestRoi = nil
	if ds and type(ds.rows) == "table" then
		for i = 1, #ds.rows do
			local r = ds.rows[i]
			if r and r.isReadyFlip then
				local effNet = (r.sweepExact == true and (r.sweepQty or 0) >= 2 and r.sweepNetProfit ~= nil) and r.sweepNetProfit or r.netProfit
				local effRoi = (r.sweepExact == true and (r.sweepQty or 0) >= 2 and r.sweepRoiPct ~= nil) and r.sweepRoiPct or r.roiPct
				if effNet ~= nil and (bestProfit == nil or effNet > bestProfit) then
					bestProfit = effNet
					bestRoi = effRoi
				end
			end
		end
	end

	local cVars = v.kpiCards.activeVariants
	if cVars then
		local tc = (ds and ds.tierCounts) or {}
		local t13 = (tc[1] or 0) + (tc[2] or 0) + (tc[3] or 0)
		cVars.valueFs:SetText(tostring((ds and ds.activeVariants) or 0))
		cVars.subFs:SetText(format("T1-3: %d  |  Traps: %d", t13, (ds and ds.trapCount) or 0))
	end

	local cReady = v.kpiCards.readyFlips
	if cReady then
		cReady.valueFs:SetText(tostring((ds and ds.readyFlips) or 0))
		cReady.subFs:SetText(format("Active Tests: %d (%d total)", #activeTests, #allTests))
	end

	local cBest = v.kpiCards.bestMargin
	if cBest then
		cBest.valueFs:SetText(bestProfit and H.formatMoney(bestProfit, true) or "-")
		cBest.subFs:SetText(bestRoi and format("Top Ready ROI: %.0f%%", bestRoi) or "No ready flips")
	end

	local cPot = v.kpiCards.goldPotential
	if cPot then
		local pot = (ds and ds.goldPotential) or 0
		cPot.valueFs:SetText((pot > 0) and H.formatMoney(pot) or "-")
		local houseTag = (ds and ds.isNeutral) and "Neutral 15%" or "Faction 5%"
		cPot.subFs:SetText(format("%dh  |  %s", S.filters.durationHours or 8, houseTag))
	end
end

function H.applyTheme()
	local v = S.view
	if not v then return end
	S._lastScanBtnSig = nil
	S._lastScanPillSig = nil
	local pal = H.getPalette()
	local isLight = (pal and pal.mode == "light")
	local isCustom = H.isCustomSkin()

	if v.workspaceBar and v.workspaceBar._bg and v.workspaceBar._bg.UpdateTheme then
		v.workspaceBar._bg:UpdateTheme()
	end
	for k, btn in pairs(v.workspaceButtons or {}) do
		H.styleSegButton(btn, k == "equip_flipper", pal)
	end
	if v.body and v.body._bg and v.body._bg.UpdateTheme then
		v.body._bg:UpdateTheme()
	end
	local sep = pal.separator or { 0.45, 0.45, 0.50, 0.35 }
	if v.topBarSep and v.topBarSep.SetColorTexture then
		v.topBarSep:SetColorTexture(sep[1], sep[2], sep[3], (sep[4] or 0.35) * 0.65)
	end

	for _, card in ipairs(v.kpiOrder or {}) do
		if card._bg and card._bg.UpdateTheme then card._bg:UpdateTheme() end
		H.setTextColor(card.titleFs, pal.textSecondary or pal.textMuted or pal.text)
		H.setTextColor(card.valueFs, pal.text)
		H.setTextColor(card.subFs, pal.textMuted or pal.textSecondary or pal.text)
	end
	if v.kpiCards and v.kpiCards.goldPotential and v.kpiCards.goldPotential.valueFs then
		H.setTextColor(v.kpiCards.goldPotential.valueFs, pal.accentGreen or pal.gold or pal.text)
	end
	if v.kpiCards and v.kpiCards.bestMargin and v.kpiCards.bestMargin.valueFs then
		H.setTextColor(v.kpiCards.bestMargin.valueFs, pal.accentGreen or pal.text)
	end

	if v.coldStartBanner then
		if v.coldStartBanner._bg then
			if isLight and not isCustom then
				v.coldStartBanner._bg:SetFill(0.98, 0.94, 0.84, 0.98)
				v.coldStartBanner._bg:SetStroke(0.76, 0.52, 0.14, 0.72)
				H.setTextColor(v.coldStartBanner.fs, { 0.50, 0.26, 0.00, 1 })
			else
				v.coldStartBanner._bg:SetFill(0.24, 0.18, 0.08, 0.92)
				v.coldStartBanner._bg:SetStroke(0.82, 0.62, 0.24, 0.68)
				H.setTextColor(v.coldStartBanner.fs, { 0.98, 0.85, 0.48, 1 })
			end
		else
			H.setTextColor(v.coldStartBanner.fs, pal.accentOrange or pal.gold or pal.text)
		end
	end

	for _, fs in ipairs({
		v.durationLbl, v.overviewGroupLbl, v.overviewHintFs,
		v.maxBuyLbl, v.minProfitLbl, v.minRoiLbl, v.maxStockLbl, v.oppCountFs, v.testsSummaryFs,
	}) do
		if fs then H.setTextColor(fs, pal.textSecondary or pal.text) end
	end

	for _, eb in ipairs({ v.maxBuyBox, v.minProfitBox, v.minRoiBox, v.maxStockBox }) do
		if eb then
			H.setTextColor(eb, pal.text)
			if eb._bg and eb._bg.UpdateTheme then eb._bg:UpdateTheme() end
			if isLight and not isCustom and eb._bg then
				if eb._bg.SetFill then eb._bg:SetFill(1.0, 1.0, 1.0, 0.98) end
				if eb._bg.SetStroke then eb._bg:SetStroke(0.62, 0.66, 0.72, 0.95) end
			end
			if eb.placeholderFs then
				H.setTextColor(eb.placeholderFs, pal.textMuted or pal.textSecondary)
			end
		end
	end

	H.syncFilterControls()
	H.syncScanControls()
	H.themePopovers()

	for subKey, tbl in pairs(S.tables) do
		H.syncHostSortForTable(subKey, tbl._efTabKey)
		if type(tbl.updateHeaders) == "function" then
			pcall(tbl.updateHeaders)
		end
		if tbl.scrollBox and type(tbl.scrollBox.ForEachFrame) == "function" then
			local bindFn = (subKey == "overview" and H.bindOverviewRow)
				or (subKey == "tests" and H.bindTestRow)
				or H.bindOppRow
			tbl.scrollBox:ForEachFrame(function(r)
				if r.data then bindFn(r, r.data, tbl) end
			end)
		end
	end
end

---------------------------------------------------------------------------------------------------
-- Data Pipeline & Sub-View Rendering
---------------------------------------------------------------------------------------------------

function H.sortTestRows(list, sortOpts)
	local col = (sortOpts and sortOpts.col) or "startedAt"
	local asc = (sortOpts and sortOpts.asc == true) or false
	local out = {}
	for i = 1, #list do out[i] = list[i] end

	local function valFor(t)
		if col == "relistsText" then
			return (H.safeNum(t.relistCount, 0) or 0) + (H.safeNum(t.manualRelists, 0) or 0)
		elseif col == "depositText" then
			return H.safeNum(t.depositSpent, 0) or 0
		elseif col == "status" then
			if t.status == "active" and t.stopLossHit then return "0_stoploss" end
			if t.status == "active" then return "1_active" end
			if t.status == "sold" then return "2_sold" end
			return "3_stopped"
		end
		return t[col]
	end

	tsort(out, function(a, b)
		local va, vb = valFor(a), valFor(b)
		if va == nil and vb == nil then
			return tostring(a.id or "") < tostring(b.id or "")
		end
		if va == nil then return false end
		if vb == nil then return true end
		if type(va) == "string" and type(vb) == "string" then
			local la, lb = lower(va), lower(vb)
			if la ~= lb then
				return asc and (la < lb) or (la > lb)
			end
		elseif va ~= vb then
			return asc and (va < vb) or (va > vb)
		end
		return tostring(a.id or "") < tostring(b.id or "")
	end)
	return out
end

function H.maybeAutoReconcile(econ)
	local eng = H.getEngine()
	if not (eng and type(eng.ReconcileTests) == "function") then return end
	local store = ns.Analytics and ns.Analytics.Store
	local salesVer = (type(store) == "table" and (H.safeNum(store.ahLedgerVersion, nil) or H.safeNum(store.ahSalesVersion, 0))) or 0
	if S.lastReconcileEcon == econ and S.lastReconcileSalesVer == salesVer then
		return
	end
	S.lastReconcileEcon = econ
	S.lastReconcileSalesVer = salesVer
	local res = eng.ReconcileTests(econ)
	if type(res) == "table" and (res.updatedCount or 0) > 0 then
		S.dataset = nil
	end
end

function H.syncSubViewContainers(v)
	if not v then return end
	if v.overviewPane then v.overviewPane:SetShown(S.subView == "overview") end
	if v.oppPane then v.oppPane:SetShown(S.subView == "opportunities") end
	if v.testsPane then v.testsPane:SetShown(S.subView == "tests") end
	v.table = S.tables[S.subView]
end

function H.renderActiveSubView()
	local v = S.view
	if not v then return end
	local eng = H.getEngine()
	local ds = S.dataset
	local econ = (ds and ds.econKey) or H.resolveEconKey()

	H.syncSubViewContainers(v)

	if S.subView == "overview" then
		local groups = {}
		if eng and type(eng.BuildOverviewGroups) == "function" then
			groups = eng.BuildOverviewGroups(ds, S.groupBy, {
				maxBuyCopper = S.filters.maxBuyCopper,
				minProfitCopper = S.filters.minProfitCopper,
				minRoiPct = S.filters.minRoiPct,
				hideDepositTraps = S.filters.hideDepositTraps,
				hideCraftedGlut = S.filters.hideCraftedGlut,
				maxStock = S.filters.maxStock,
				sortOpts = S.sortByView.overview,
			})
		end
		S.overviewRows = groups
		if S.tables.overview and S.tables.overview.setRows then
			S.tables.overview.setRows(groups)
		end
	elseif S.subView == "opportunities" then
		S.sortByView.opportunities.col = H.normalizeOppSortCol(S.sortByView.opportunities.col)
		H.syncHostSortForTable("opportunities", "equip_flipper")
		local rows = {}
		if eng and type(eng.FilterAndSortOpportunities) == "function" then
			rows = eng.FilterAndSortOpportunities(ds, {
				maxBuyCopper = S.filters.maxBuyCopper,
				minProfitCopper = S.filters.minProfitCopper,
				minRoiPct = S.filters.minRoiPct,
				hideDepositTraps = S.filters.hideDepositTraps,
				hideCraftedGlut = S.filters.hideCraftedGlut,
				maxStock = S.filters.maxStock,
				listFilter = S.filters.listFilter,
				sweepMode = S.filters.sweepMode,
				bracketFilter = S.filters.bracketFilter,
				categoryFilter = S.filters.categoryFilter,
				extensionFilter = S.filters.extensionFilter,
				tierFilter = S.filters.tierFilter,
				search = H.resolveSearchText(),
			}, S.sortByView.opportunities)
		end
		S.opportunityRows = rows
		if v.oppCountFs then
			local totVars = (ds and ds.activeVariants) or 0
			if S.lastWidth and S.lastWidth < 900 then
				v.oppCountFs:SetText(format("%d/%d vars", #rows, totVars))
			else
				v.oppCountFs:SetText(format("Showing %d of %d live variants", #rows, totVars))
			end
		end
		H.syncOppHeaders()
		if S.tables.opportunities and S.tables.opportunities.setRows then
			S.tables.opportunities.setRows(rows)
		end
	else
		local rawTests = (eng and type(eng.GetTests) == "function") and eng.GetTests(econ, S.filters.testStatusFilter) or {}
		local sorted = H.sortTestRows(rawTests, S.sortByView.tests)
		S.testRows = sorted
		-- Portfolio summary across all tests in economy
		local allTests = (eng and type(eng.GetTests) == "function") and eng.GetTests(econ, "all") or rawTests
		local activeCap, depSpent, realizedPL = 0, 0, 0
		for i = 1, #allTests do
			local t = allTests[i]
			if type(t) == "table" then
				depSpent = depSpent + (H.safeNum(t.depositSpent, 0) or 0)
				if t.status == "active" then
					activeCap = activeCap + (H.safeNum(t.buyCopper, 0) or 0)
				elseif t.status == "sold" then
					realizedPL = realizedPL + (H.safeNum(t.netRealized, 0) or 0)
				end
			end
		end
		if v.testsSummaryFs then
			v.testsSummaryFs:SetText(format("Active Cap: %s  |  Dep Spent: %s  |  Realized P/L: %s",
				H.formatMoney(activeCap), H.formatMoney(depSpent), H.formatMoney(realizedPL, true)))
		end
		if S.tables.tests and S.tables.tests.setRows then
			S.tables.tests.setRows(sorted)
		end
	end

	H.syncFilterControls()
	H.layoutOneTable(S.tables[S.subView], S.lastWidth, true)
end

function H.restoreTableEmptyTexts()
	for _, k in ipairs({ "overview", "opportunities", "tests" }) do
		local tbl = S.tables[k]
		if tbl and tbl.emptyFs and tbl.emptyFs.SetText and tbl._defaultEmptyText ~= nil then
			tbl.emptyFs:SetText(tbl._defaultEmptyText)
		end
	end
end

function H.setPendingStatus(msg)
	local v = S.view
	if not v then return end
	local text = tostring(msg or "")
	if v.oppCountFs and v.oppCountFs.SetText then
		v.oppCountFs:SetText(text)
	end
	if S.dataset == nil and S.subView ~= "tests" then
		local tbl = S.tables[S.subView]
		if tbl and tbl.emptyFs and tbl.emptyFs.SetText then
			tbl.emptyFs:SetText(text)
			if tbl.emptyFs.Show then tbl.emptyFs:Show() end
		end
	end
end

function H.applyBuiltDataset(ds)
	S.isBuilding = false
	S.dataset = ds
	S.dirty = false
	H.restoreTableEmptyTexts()
	if ds ~= nil and next(S.pendingPostBuildPatchIDs) ~= nil then
		local ids = S.pendingPostBuildPatchIDs
		S.pendingPostBuildPatchIDs = {}
		local eng = H.getEngine()
		if eng and type(eng.PatchHydratedVendorSell) == "function" then
			eng.PatchHydratedVendorSell(ds, ids)
		end
	end
	H.updateKPIs()
	H.updateColdStartBanner()
	H.syncScanControls()
	H.renderActiveSubView()
	if S.rebuildAfterBuild then
		S.rebuildAfterBuild = false
		if S.view and H.shown(S.view) and not H.isScanOrCommitBusy() then
			local afterFn = _G.C_Timer and _G.C_Timer.After
			if type(afterFn) == "function" then
				S.debounceToken = S.debounceToken + 1
				local myDeb = S.debounceToken
				S.debouncePending = true
				afterFn(0.50, function()
					if myDeb ~= S.debounceToken then return end
					S.debouncePending = false
					if not S.view or not H.shown(S.view) or H.isScanOrCommitBusy() then
						S.dirty = true
						H.syncScanControls()
						return
					end
					H.refreshDataAndRender()
				end)
			else
				S.dirty = true
			end
		else
			S.dirty = true
		end
	end
end

function H.makeBuildSig(econ)
	return tostring(econ or "")
		.. "|" .. tostring(S.filters.durationHours)
		.. "|" .. tostring(S.filters.minProfitCopper)
		.. "|" .. tostring(S.filters.maxBuyCopper)
		.. "|" .. tostring(S.filters.minRoiPct)
		.. "|" .. tostring(S.filters.maxStock)
		.. "|" .. tostring(S.filters.hideDepositTraps == true)
		.. "|" .. tostring(S.filters.hideCraftedGlut == true)
end

function H.refreshDataAndRender(opts)
	S.debounceToken = S.debounceToken + 1
	S.debouncePending = false
	S._justRefreshedOnShow = false
	S.buildToken = S.buildToken + 1
	local myToken = S.buildToken
	S.isBuilding = false
	S.rebuildAfterBuild = false

	local eng = H.getEngine()
	if eng and type(eng.CancelAsyncBuild) == "function" then
		eng.CancelAsyncBuild()
	end

	local forceSync = (type(opts) == "table" and opts.forceSync == true)
	if not forceSync and H.isScanOrCommitBusy() then
		S.dirty = true
		H.syncScanControls()
		if S.dataset == nil then
			H.setPendingStatus("Updating after AH scan completes...")
		end
		return
	end

	local econ = H.resolveEconKey()
	H.ensureCancelListener()
	S._activeBuildSig = H.makeBuildSig(econ)
	if S.subView == "tests" then
		H.maybeAutoReconcile(econ)
	end

	local ctx = S.latest or S.host or {}
	local buildCtx = {
		econKey = econ,
		econInfo = ctx.econInfo,
		priceBank = ctx.priceBank,
		durationHours = S.filters.durationHours,
		minProfitCopper = S.filters.minProfitCopper,
		maxBuyCopper = S.filters.maxBuyCopper,
		minRoiPct = S.filters.minRoiPct,
		maxStock = S.filters.maxStock,
		hideDepositTraps = S.filters.hideDepositTraps,
		hideCraftedGlut = S.filters.hideCraftedGlut,
	}

	if not forceSync and eng and type(eng.BuildDatasetAsync) == "function" then
		local doneSync = false
		local inSyncCall = true
		local syncDs = nil
		local syncErr = nil
		local sawProgress = false
		local function handleAsyncError(err)
			S.isBuilding = false
			S.dirty = true
			H.syncScanControls()
			local msg = "Equipment Flipper load error: " .. tostring(err)
			H.setPendingStatus(msg)
			H.showToast(msg, "warning")
		end
		local function applyDatasetSafe(ds)
			local okApply, applyErr = pcall(H.applyBuiltDataset, ds)
			if not okApply then
				S.dataset = nil
				handleAsyncError(applyErr)
			end
		end
		local function onDone(ds, err)
			if myToken ~= S.buildToken then return end
			if inSyncCall then
				doneSync = true
				syncDs = ds
				syncErr = err
				return
			end
			if ds == nil and err ~= nil then
				handleAsyncError(err)
				return
			end
			applyDatasetSafe(ds)
		end
		local function onProgress(pct)
			if myToken ~= S.buildToken then return end
			sawProgress = true
			H.setPendingStatus(format("Indexing Equipment Flipper... %d%%", floor((pct or 0) * 100 + 0.5)))
		end
		local resDs, finished = eng.BuildDatasetAsync(buildCtx, onDone, onProgress)
		inSyncCall = false
		if doneSync or (finished and resDs ~= nil) then
			if myToken == S.buildToken then
				local finalDs = doneSync and syncDs or resDs
				if finalDs == nil and syncErr ~= nil then
					handleAsyncError(syncErr)
				else
					applyDatasetSafe(finalDs)
				end
			end
		elseif myToken == S.buildToken then
			S.isBuilding = true
			H.syncScanControls()
			if S.dataset == nil and not sawProgress then
				H.setPendingStatus("Indexing Equipment Flipper... 0%")
			end
		end
		return
	end

	local builtDs = nil
	if eng and type(eng.BuildDataset) == "function" then
		builtDs = eng.BuildDataset(buildCtx)
	end
	H.applyBuiltDataset(builtDs)
end

---------------------------------------------------------------------------------------------------
-- Public Provider Contract & Deterministic Test Hooks
---------------------------------------------------------------------------------------------------

function EFUI.GetView()
	return S.view
end

function EFUI.GetSidebarControls()
	return {}
end

function EFUI.CloseModals()
	local v = S.view
	if v then
		if v.testPopover and H.shown(v.testPopover) then v.testPopover:Hide() end
		if v.soldPopover and H.shown(v.soldPopover) then v.soldPopover:Hide() end
	end
	local T = H.getTheme()
	if T and type(T.CloseDropDown) == "function" then
		pcall(T.CloseDropDown)
	end
	H.hideTooltip()
end

function EFUI.NeedsRefresh()
	return (S.dirty == true) or (S.dataset == nil)
end

function EFUI.Invalidate(reason)
	local isSoftBg = (reason == "item_prices" or reason == "armory_db")
	local isBgRefresh = isSoftBg or (reason == "prices" or reason == "snapshot")
	if S.isBuilding and S.dataset == nil and isBgRefresh and S.view and H.shown(S.view) and not H.isScanOrCommitBusy() then
		S.dirty = true
		S.rebuildAfterBuild = true
		local eng = H.getEngine()
		if eng and type(eng.InvalidateCacheOnly) == "function" then
			eng.InvalidateCacheOnly()
		end
		return
	end
	S.buildToken = S.buildToken + 1
	S.debounceToken = S.debounceToken + 1
	S.debouncePending = false
	S.isBuilding = false
	S.rebuildAfterBuild = false
	S._justRefreshedOnShow = false
	S.dirty = true
	if not isSoftBg then
		S.dataset = nil
	end
	if S.dataset == nil then
		H.restoreTableEmptyTexts()
	end
	local eng = H.getEngine()
	if reason ~= "ui_only" then
		if eng and type(eng.Invalidate) == "function" then
			eng.Invalidate()
		end
	elseif eng and type(eng.CancelAsyncBuild) == "function" then
		eng.CancelAsyncBuild()
	end
end

function EFUI.OnScanStateChanged(marketState)
	if S.view and H.shown(S.view) then
		H.syncScanControls(marketState)
		if type(marketState) == "table" and marketState.active == false and S.dirty and not S.isBuilding and not H.isScanOrCommitBusy() then
			H.refreshDataAndRender()
		end
	end
end

function EFUI.ReloadSavedPrefs(dbArg)
	H.loadPrefs(dbArg)
	if S.view then
		H.syncFilterControls()
		if H.shown(S.view) then
			H.refreshDataAndRender()
		end
	end
end

function EFUI.ResetFilters()
	for k, val in pairs(C.DEFAULT_FILTERS) do
		S.filters[k] = val
	end
	S.drilldown = nil
	S.searchOverride = nil
	H.savePrefs()
	if S.view then
		H.syncFilterControls()
		H.refreshDataAndRender()
	end
end

function EFUI.SetSubView(subViewKey)
	if subViewKey ~= "overview" and subViewKey ~= "opportunities" and subViewKey ~= "tests" then
		return S.subView
	end
	if S.subView ~= subViewKey then
		S.subView = subViewKey
		H.savePrefs()
	end
	if S.view then
		if subViewKey == "tests" then
			H.maybeAutoReconcile(H.resolveEconKey())
		end
		if not S.dataset then
			if S.isBuilding then
				H.syncSubViewContainers(S.view)
				H.syncFilterControls()
				H.setPendingStatus("Indexing Equipment Flipper...")
			else
				H.refreshDataAndRender()
			end
		else
			H.updateKPIs()
			H.renderActiveSubView()
		end
	end
	return S.subView
end

function EFUI.SetOverviewGroupBy(groupByKey)
	if groupByKey ~= "brackets" and groupByKey ~= "categories" and groupByKey ~= "extensions" then
		return S.groupBy
	end
	S.groupBy = groupByKey
	H.savePrefs()
	if S.view and S.subView == "overview" then
		H.renderActiveSubView()
	elseif S.view then
		H.syncFilterControls()
	end
	return S.groupBy
end

function EFUI.DrilldownFromOverview(groupRowOrMode, maybeKey, maybeLabel)
	local mode, key, label
	if type(groupRowOrMode) == "table" then
		mode = groupRowOrMode.groupBy or S.groupBy
		key = groupRowOrMode.key
		label = groupRowOrMode.label or key
	else
		mode = groupRowOrMode or S.groupBy
		key = maybeKey
		label = maybeLabel or maybeKey
	end
	if type(key) ~= "string" or key == "" then return false end

	S.filters.bracketFilter = "all"
	S.filters.categoryFilter = "all"
	S.filters.extensionFilter = "all"
	if mode == "brackets" then
		S.filters.bracketFilter = key
	elseif mode == "categories" then
		S.filters.categoryFilter = key
	elseif mode == "extensions" then
		S.filters.extensionFilter = key
	else
		return false
	end
	S.drilldown = { groupBy = mode, key = key, label = tostring(label or key) }
	S.subView = "opportunities"
	H.savePrefs()
	if S.view then
		if not S.dataset then
			H.refreshDataAndRender()
		else
			H.renderActiveSubView()
		end
	end
	return true
end

function EFUI.SetFilterOption(key, value)
	if type(key) ~= "string" then return false end
	local needRebuild = false
	if key == "durationHours" then
		local dh = H.safeNum(value, nil)
		if dh ~= 2 and dh ~= 8 and dh ~= 24 then return false end
		if S.filters.durationHours ~= dh then
			S.filters.durationHours = dh
			needRebuild = true
		end
	elseif key == "maxBuyCopper" then
		local vNum = H.safeNum(value, nil)
		if vNum == nil or vNum < 0 then return false end
		local nextVal = floor(vNum)
		if S.filters.maxBuyCopper ~= nextVal then
			S.filters.maxBuyCopper = nextVal
			needRebuild = true
		end
	elseif key == "minProfitCopper" then
		local vNum = H.safeNum(value, nil)
		if vNum == nil then return false end
		if S.filters.minProfitCopper ~= floor(vNum) then
			S.filters.minProfitCopper = floor(vNum)
			needRebuild = true
		end
	elseif key == "minRoiPct" then
		local vNum = H.safeNum(value, nil)
		if vNum == nil then return false end
		if S.filters.minRoiPct ~= vNum then
			S.filters.minRoiPct = vNum
			needRebuild = true
		end
	elseif key == "hideDepositTraps" then
		local nextVal = (value == true)
		if S.filters.hideDepositTraps ~= nextVal then
			S.filters.hideDepositTraps = nextVal
			needRebuild = true
		end
	elseif key == "hideCraftedGlut" then
		local nextVal = (value == true)
		if S.filters.hideCraftedGlut ~= nextVal then
			S.filters.hideCraftedGlut = nextVal
			needRebuild = true
		end
	elseif key == "maxStock" then
		local vNum = H.safeNum(value, nil)
		if vNum == nil or vNum < 0 then return false end
		local nextVal = floor(vNum)
		if S.filters.maxStock ~= nextVal then
			S.filters.maxStock = nextVal
			needRebuild = true
		end
	elseif key == "listFilter" then
		if value == "all" or value == "good" or value == "bad" or value == "any" or value == "neutral" then
			S.filters.listFilter = value
		else
			return false
		end
	elseif key == "sweepMode" then
		S.filters.sweepMode = (value == true)
	elseif key == "bracketFilter" then
		S.filters.bracketFilter = H.safeStr(value, "all") or "all"
		if S.drilldown and S.drilldown.groupBy == "brackets" and S.filters.bracketFilter == "all" then
			S.drilldown = nil
		end
	elseif key == "categoryFilter" then
		S.filters.categoryFilter = H.safeStr(value, "all") or "all"
		if S.drilldown and S.drilldown.groupBy == "categories" and S.filters.categoryFilter == "all" then
			S.drilldown = nil
		end
	elseif key == "extensionFilter" then
		S.filters.extensionFilter = H.safeStr(value, "all") or "all"
		if S.drilldown and S.drilldown.groupBy == "extensions" and S.filters.extensionFilter == "all" then
			S.drilldown = nil
		end
	elseif key == "tierFilter" then
		S.filters.tierFilter = H.safeStr(value, "all") or "all"
	elseif key == "testStatusFilter" then
		if value == "all" or value == "active" or value == "sold" or value == "stopped" then
			S.filters.testStatusFilter = value
		else
			return false
		end
	elseif key == "search" then
		S.searchOverride = H.safeStr(value, "") or ""
	else
		return false
	end

	H.savePrefs()
	if S.view then
		H.syncFilterControls()
		if needRebuild or not S.dataset then
			S.dataset = nil
			H.refreshDataAndRender()
		else
			H.renderActiveSubView()
		end
	end
	return true
end

function EFUI.GetDisplayedRows(subViewKey)
	local k = subViewKey or S.subView
	if k == "overview" then return S.overviewRows end
	if k == "opportunities" then return S.opportunityRows end
	if k == "tests" then return S.testRows end
	return {}
end

function EFUI.StartTestFromRow(row, overrides)
	if type(row) ~= "table" then return nil, "invalid" end
	local eng = H.getEngine()
	if not (eng and type(eng.StartTest) == "function") then
		return nil, "unavailable"
	end
	local ov = (type(overrides) == "table") and overrides or {}
	local econ = H.resolveEconKey()
	local spec = {
		variantKey = row.variantKey,
		itemID = row.itemID,
		itemLevel = row.itemLevel or 0,
		suffixID = row.suffixID or 0,
		name = row.name,
		buyCopper = ov.buyCopper or row.buyCopper,
		targetCopper = ov.targetCopper or row.avgSellCopper or row.testTargetCopper,
		durationHours = ov.durationHours or row.durationHours or S.filters.durationHours or 8,
		depPerRelist = ov.depPerRelist or row.depPerRelist,
		vendorSell = row.vendorSell,
		maxRelists = (ov.maxRelists ~= nil) and ov.maxRelists or row.maxRelists,
		depositBudget = ov.depositBudget,
		startedAt = ov.startedAt,
	}
	local testRec, err = eng.StartTest(econ, spec)
	if not testRec then
		if err == "cap_reached" then
			H.showToast("Market Test limit reached (200 active tests). Stop or remove an existing test first.", "warning")
		else
			H.showToast("Could not start Market Test (" .. tostring(err or "invalid") .. ").", "warning")
		end
		return nil, err
	end
	H.showToast("Started Market Test for " .. tostring(testRec.name) .. ".", "success")
	S.dataset = nil
	if S.view then
		H.refreshDataAndRender()
	end
	return testRec, nil
end

function EFUI.Layout(w, h, deferScrollRefresh)
	local v = S.view
	if not v then return end
	local width = H.safeNum(w, nil) or (v.GetWidth and H.safeNum(v:GetWidth(), 0)) or 960
	if width <= 0 then width = 960 end
	local height = H.safeNum(h, nil) or (v.GetHeight and H.safeNum(v:GetHeight(), 0)) or 600
	if height <= 0 then height = 600 end
	S.lastWidth = width
	S.lastHeight = height

	-- Layout 4 KPI cards proportionally across available width
	if v.kpiStrip and v.kpiOrder and #v.kpiOrder > 0 then
		local count = #v.kpiOrder
		local gap = 8
		local cardW = max(120, floor((width - gap * (count - 1)) / count))
		for i = 1, count do
			local card = v.kpiOrder[i]
			card:ClearAllPoints()
			card:SetWidth(cardW)
			card:SetPoint("TOPLEFT", v.kpiStrip, "TOPLEFT", (i - 1) * (cardW + gap), 0)
		end
	end

	-- Hide scan age pill at narrow widths to prevent top-bar collisions
	if v.scanAgePill and v.scanAgePill.frame and v.scanAgePill.frame.SetShown then
		local showPill = (width >= 860)
		v.scanAgePill.frame:SetShown(showPill)
		local rightAnchor = showPill and v.scanAgePill.frame or v.scanBtn
		local btn24 = v.durationBtns and v.durationBtns[24]
		if btn24 and rightAnchor then
			btn24:ClearAllPoints()
			btn24:SetPoint("RIGHT", rightAnchor, "LEFT", -8, 0)
		end
	end

	-- Hide right-side hints when narrow to prevent collisions
	if v.overviewHintFs and v.overviewHintFs.SetShown then
		v.overviewHintFs:SetShown(width >= 760)
	end
	if v.oppCountFs and v.oppCountFs.SetShown then
		v.oppCountFs:SetShown(width >= 760)
		if S.subView == "opportunities" and S.dataset then
			local totVars = S.dataset.activeVariants or 0
			local shownCnt = #(S.opportunityRows or {})
			if width < 900 then
				v.oppCountFs:SetText(format("%d/%d vars", shownCnt, totVars))
			else
				v.oppCountFs:SetText(format("Showing %d of %d live variants", shownCnt, totVars))
			end
		end
	end

	-- Layout active table cleanly
	local activeTbl = S.tables[S.subView]
	if activeTbl then
		H.layoutOneTable(activeTbl, width, deferScrollRefresh)
	end
end

function EFUI.Refresh(ctx)
	if not S.view then return end
	local reason = nil
	if type(ctx) == "table" then
		S.latest = ctx
		reason = ctx.reason
		if ctx.search ~= nil then
			S.searchOverride = nil
		end
	end
	local db = H.getDB(ctx)
	if db and db ~= S.lastLoadedDB then
		H.loadPrefs(db)
	end
	local buildSig = H.makeBuildSig(H.resolveEconKey())
	if reason ~= "item_prices" and reason ~= "armory_db" then
		if S._justRefreshedOnShow and S._activeBuildSig == buildSig then
			S._justRefreshedOnShow = false
			H.syncScanControls()
			return
		end
		S._justRefreshedOnShow = false
		if S.isBuilding and S._activeBuildSig == buildSig and not H.isScanOrCommitBusy() then
			H.syncScanControls()
			return
		end
	end
	if reason == "item_prices" or reason == "armory_db" then
		S._justRefreshedOnShow = false
		if H.isScanOrCommitBusy() then
			S.dirty = true
			H.syncScanControls()
			return
		end
		if S.isBuilding and S.dataset == nil then
			S.dirty = true
			S.rebuildAfterBuild = true
			return
		end
		local afterFn = _G.C_Timer and _G.C_Timer.After
		if (S.dataset ~= nil or S.isBuilding) and type(afterFn) == "function" then
			S.debounceToken = S.debounceToken + 1
			local myDeb = S.debounceToken
			S.debouncePending = true
			afterFn(0.35, function()
				if myDeb ~= S.debounceToken then return end
				S.debouncePending = false
				if not S.view or not H.shown(S.view) then
					S.dirty = true
					return
				end
				if H.isScanOrCommitBusy() then
					S.dirty = true
					H.syncScanControls()
					return
				end
				H.refreshDataAndRender()
			end)
			return
		end
	end
	H.refreshDataAndRender()
end

function EFUI.Create(parent, ctx)
	if S.view then
		if type(ctx) == "table" then
			S.host = ctx
			S.latest = ctx
		end
		return S.view
	end
	S.host = ctx or {}
	S.latest = ctx or {}
	H.loadPrefs(H.getDB(ctx))
	local T = H.getTheme(ctx)

	local v = _G.CreateFrame("Frame", nil, parent)
	v:SetAllPoints(parent)
	v:Hide()
	S.view = v

	-- Shared 28px Sniper Workspace Bar at TOPLEFT (0, 0) -> TOPRIGHT (0, 0)
	B.buildWorkspaceBar(v, T)

	-- Body anchored below at TOPLEFT (0, -34) -> BOTTOMRIGHT (0, 0)
	local body = _G.CreateFrame("Frame", nil, v)
	body:SetPoint("TOPLEFT", v, "TOPLEFT", 0, C.BODY_TOP_OFFSET)
	body:SetPoint("BOTTOMRIGHT", v, "BOTTOMRIGHT", 0, 0)
	if T and type(T.NineApple) == "function" then
		body._bg = T.NineApple(body, "glass_r12", "cardBg", "border", { noSpecular = true, noRegister = true })
	end
	v.body = body

	B.buildTopBar(body, v)
	B.buildKpiStrip(body, v, T)
	B.buildColdStartBanner(body, v, T)
	B.buildSubViewPanes(body, v)

	v.table = S.tables[S.subView]

	-- Strictly filtered GET_ITEM_INFO_RECEIVED: registered only while shown, zero event-storm refresh/allocs
	local function registerLiveEvents()
		if S.liveEventsRegistered or not v.RegisterEvent then return end
		S.liveEventsRegistered = true
		pcall(v.RegisterEvent, v, "GET_ITEM_INFO_RECEIVED")
	end
	local function unregisterLiveEvents()
		if not S.liveEventsRegistered or not v.UnregisterEvent then return end
		S.liveEventsRegistered = false
		pcall(v.UnregisterEvent, v, "GET_ITEM_INFO_RECEIVED")
	end

	v:SetScript("OnEvent", function(_, event, arg1, arg2)
		if event ~= "GET_ITEM_INFO_RECEIVED" then return end
		if not H.readable(arg1) or not H.readable(arg2) or type(arg1) ~= "number" then return end
		local id = floor(arg1)
		if not S.requestedItemIDs[id] then return end
		S.requestedItemIDs[id] = nil
		if arg2 ~= true then return end
		S.pendingItemInfoIDs[id] = true
		if not H.isActive() or not S.view or not H.shown(S.view) then
			S.pendingItemInfoIDs = {}
			EFUI.Invalidate()
			return
		end
		if S.itemInfoPending then return end
		S.itemInfoPending = true
		local afterFn = _G.C_Timer and _G.C_Timer.After
		local function flush()
			S.itemInfoPending = false
			if next(S.pendingItemInfoIDs) == nil then return end
			local ids = S.pendingItemInfoIDs
			S.pendingItemInfoIDs = {}
			local eng = H.getEngine()
			if H.isActive() and S.view and H.shown(S.view) then
				if S.dataset ~= nil and eng and type(eng.PatchHydratedVendorSell) == "function" then
					local patched = eng.PatchHydratedVendorSell(S.dataset, ids)
					if (patched or 0) > 0 then
						H.updateKPIs()
						H.updateColdStartBanner()
						H.renderActiveSubView()
					end
					return
				elseif S.isBuilding then
					for iid, flag in pairs(ids) do
						if flag then S.pendingPostBuildPatchIDs[iid] = true end
					end
					return
				end
			end
			EFUI.Invalidate()
			if H.isActive() and S.view and H.shown(S.view) then
				H.refreshDataAndRender()
			end
		end
		if type(afterFn) == "function" then
			afterFn(0.2, flush)
		else
			flush()
		end
	end)

	v:SetScript("OnShow", function()
		registerLiveEvents()
		H.ensureCancelListener()
		H.syncScanControls()
		if S.latest and S.latest.econInfo ~= nil and (S.dirty or not S.dataset) then
			H.refreshDataAndRender()
			S._justRefreshedOnShow = (not S.dirty or S.isBuilding)
			return
		end
		if S.dataset ~= nil and type(S.dataset.rows) == "table" and #S.dataset.rows > 0 then
			local eng = H.getEngine()
			local needsRender = false
			if eng and type(eng.RefreshUndercutFlags) == "function" then
				local ucChanged = eng.RefreshUndercutFlags(S.dataset, S.dataset.econKey or H.resolveEconKey())
				if (ucChanged or 0) > 0 then needsRender = true end
			end
			if eng and type(eng.PatchHydratedVendorSell) == "function" then
				local hydrateIDs = {}
				local rows = S.dataset.rows
				for i = 1, #rows do
					local r = rows[i]
					if r and (r.depositUnknown == true or r.needsLiveHydration == true) and r.itemID then
						hydrateIDs[r.itemID] = true
					end
				end
				if next(hydrateIDs) ~= nil and (eng.PatchHydratedVendorSell(S.dataset, hydrateIDs) or 0) > 0 then
					needsRender = true
				end
			end
			if needsRender then
				H.updateKPIs()
				H.updateColdStartBanner()
				H.renderActiveSubView()
			end
		end
	end)

	v:SetScript("OnHide", function()
		unregisterLiveEvents()
		if S.isBuilding or S.debouncePending then
			S.dirty = true
		end
		S.buildToken = S.buildToken + 1
		S.debounceToken = S.debounceToken + 1
		S.debouncePending = false
		S.isBuilding = false
		S.rebuildAfterBuild = false
		if S.dataset == nil then
			H.restoreTableEmptyTexts()
		end
		local eng = H.getEngine()
		if eng and type(eng.CancelAsyncBuild) == "function" then
			eng.CancelAsyncBuild()
		end
		for id in pairs(S.requestedItemIDs) do
			S.requestedItemIDs[id] = nil
		end
		EFUI.CloseModals()
	end)

	if T and type(T.RegisterWidget) == "function" then
		T.RegisterWidget(v, H.applyTheme)
	end
	if T and type(T.OnCurrencyChanged) == "function" then
		T.OnCurrencyChanged(function()
			if not H.shown(v) then return end
			H.updateKPIs()
			H.renderActiveSubView()
		end)
	end

	local handles = {
		workspaceBar = v.workspaceBar,
		workspaceButtons = v.workspaceButtons,
		body = v.body,
		topBar = v.topBar,
		subViewTabs = v.subViewTabs,
		scanBtn = v.scanBtn,
		scanAgePill = v.scanAgePill,
		durationBtns = v.durationBtns,
		hideTrapsBtn = v.hideTrapsBtn,
		hideGlutBtn = v.hideGlutBtn,
		kpiStrip = v.kpiStrip,
		kpiCards = v.kpiCards,
		coldStartBanner = v.coldStartBanner,
		overviewGroupBtns = v.overviewGroupBtns,
		bracketBtn = v.bracketBtn,
		categoryBtn = v.categoryBtn,
		extensionBtn = v.extensionBtn,
		tierBtn = v.tierBtn,
		drilldownPill = v.drilldownPill,
		listFilterBtn = v.listFilterBtn,
		sweepViewBtn = v.sweepViewBtn,
		oppResetBtn = v.oppResetBtn,
		oppBar = v.oppBar,
		maxBuyBox = v.maxBuyBox,
		minProfitBox = v.minProfitBox,
		minRoiBox = v.minRoiBox,
		maxStockLbl = v.maxStockLbl,
		maxStockBox = v.maxStockBox,
		oppCountFs = v.oppCountFs,
		testFilterBtns = v.testFilterBtns,
		reconcileBtn = v.reconcileBtn,
		overviewTable = S.tables.overview,
		oppTable = S.tables.opportunities,
		testsTable = S.tables.tests,
		testPopover = nil,
		soldPopover = nil,
		openTestPopover = H.openTestPopover,
		openSoldPopover = H.openSoldPopover,
		openOppRowMenu = B.openOppRowMenu,
		syncOppHeaders = H.syncOppHeaders,
		onCancelEngineChanged = H.onCancelEngineChanged,
		showOverviewTooltip = H.showOverviewTooltip,
		showOpportunityTooltip = H.showOpportunityTooltip,
		showTestTooltip = H.showTestTooltip,
		applyTheme = H.applyTheme,
		state = S,
	}
	v._test = handles
	EFUI._test = handles

	H.ensureCancelListener()
	H.applyTheme()
	EFUI.Layout(S.lastWidth, S.lastHeight, true)
	return v
end

if _G.MerchantMasterAPI and type(_G.MerchantMasterAPI.RegisterEquipFlipper) == "function" then
	_G.MerchantMasterAPI.RegisterEquipFlipper(EFUI)
end
